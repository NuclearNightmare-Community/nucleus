// Core story 58: <Core>_PadGlyph and <Core>_PadFamily (padglyph.hpp has the contract; padglyph/steam_input.hpp the Steam
// side; image/file.hpp the path and PNG rules).
#include "padglyph.hpp"

#include <format>
#include <map>
#include <mutex>
#include <set>
#include <utility>

#include "core_config.hpp"
#include "image.hpp"
#include "image/file.hpp"
#include "padglyph/steam_input.hpp"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <Windows.h>

namespace core_native::padglyph
{
    const std::string g_fn_glyph = std::string{CORE_NAME} + "_PadGlyph";
    const std::string g_fn_family = std::string{CORE_NAME} + "_PadFamily";

    namespace
    {
        core_padglyph::SteamInput g_steam;

        struct Entry
        {
            bool ok = false;
            std::string staged, reason;
            uint32_t w = 0, h = 0;
        };
        constexpr size_t k_cache_max = 256; // (pad, key) answers kept; beyond it the cache starts over
        std::mutex g_mu;                    // the cache and the logged set (game thread; the lock is cheap)
        std::map<std::pair<uint64_t, int>, Entry> g_cache;
        std::set<std::string> g_logged;

        const char* const k_unavailable = "steam input unavailable: ";
        const char* const k_not_started = "steam input not started (before the first engine tick)";

        // One log line per text per session.
        void log_once(const std::string& line)
        {
            {
                std::lock_guard g{g_mu};
                if (!g_logged.insert(line).second) return;
            }
            logf("{}", line);
        }

        // Steam Input started (lazily) and one RunFrame due; false: r is the nil, reason answer.
        bool ready(Result& r)
        {
            if (!g_game_thread_known.load())
            {
                r.kind = Result::Kind::NilText;
                r.text = k_not_started;
                return false;
            }
            std::string cause;
            if (!g_steam.start(cause))
            {
                log_once(std::format("padglyph: WARN {}{}; Kenney's glyphs show", k_unavailable, cause));
                r.kind = Result::Kind::NilText;
                r.text = k_unavailable + cause;
                return false;
            }
            g_steam.run_frame(GetTickCount64());
            return true;
        }

        // The first pad, or r set to the nil, reason answer.
        bool pad(Result& r, core_padglyph::InputHandle_t& h, int& type)
        {
            std::string cause;
            if (g_steam.first_pad(h, type, cause)) return true;
            r.kind = Result::Kind::NilText;
            if (cause == "no controller")
            {
                log_once("padglyph: no controller (Kenney's glyphs show)");
                r.text = cause;
            }
            else
            {
                log_once(std::format("padglyph: WARN {}{}; Kenney's glyphs show", k_unavailable, cause));
                r.text = k_unavailable + cause;
            }
            return false;
        }

        // A key that isn't one: short printable strings quoted, other strings by length, other types by type.
        std::string shown_key(const std::string& what, const std::string& s)
        {
            if (what != "a string") return what;
            bool plain = s.size() <= 8;
            for (const char c : s)
                if (c < 0x21 || c > 0x7E || c == '\'') plain = false;
            return plain ? std::format("'{}'", s) : std::format("a string of {} bytes", s.size());
        }

        Entry fetch(core_padglyph::InputHandle_t h, int origin)
        {
            Entry e;
            std::string path, cause;
            if (!g_steam.glyph_path(h, origin, path, cause))
            {
                e.reason = cause;
                return e;
            }
            const std::wstring root = g_steam.glyph_root();
            if (root.empty())
            {
                e.reason = "steam's folder is unknown (steamclient64.dll is not loaded)";
                return e;
            }
            core_image::Stager* stager = image::shared_stager();
            if (!stager)
            {
                e.reason = "core's data folder unknown";
                return e;
            }
            core_image::Request req;
            req.root = root;
            req.name = path;
            req.absolute = true;
            req.max_bytes = core_padglyph::k_glyph_max_bytes;
            req.bounds.min_px = core_padglyph::k_glyph_min_px;
            req.bounds.max_px = core_padglyph::k_glyph_max_px;
            const core_image::Taken t = core_image::take(req, *stager);
            if (!t.ok)
            {
                e.reason = t.reason;
                return e;
            }
            e.ok = true;
            e.staged = core_image::narrow(t.staged);
            e.w = t.width;
            e.h = t.height;
            return e;
        }
    } // namespace

    int l_glyph(const Lua& lua)
    {
        return guarded(lua, g_fn_glyph, [&] {
            const std::string& fn = g_fn_glyph;
            require_game_thread(fn);
            require_args(lua, fn, 1, " (key)");
            // The argument is read once (a read removes it from the stack).
            const std::string what = describe_first_arg(lua);
            std::string key;
            if (what == "a string") key = std::string{lua.get_string(1)};
            const int origin = what == "a string" ? core_padglyph::xbox_origin(key) : -1;
            if (origin < 0) throw ArgError(std::format("{}: argument 1 (key) must be one of {}, got {}", fn, core_padglyph::k_keys, shown_key(what, key)));
            Result r;
            if (!ready(r)) return r;
            core_padglyph::InputHandle_t h = 0;
            int type = 0;
            if (!pad(r, h, type)) return r;
            Entry e;
            bool hit = false;
            {
                std::lock_guard g{g_mu};
                auto it = g_cache.find({h, origin});
                if (it != g_cache.end())
                {
                    e = it->second;
                    hit = true;
                }
            }
            if (!hit)
            {
                e = fetch(h, origin);
                std::lock_guard g{g_mu};
                if (g_cache.size() >= k_cache_max) g_cache.clear();
                g_cache[{h, origin}] = e;
            }
            if (!e.ok)
            {
                log_once(std::format("padglyph: WARN key '{}': Steam's glyph can't be used ({}); Kenney's shows", key, e.reason));
                r.kind = Result::Kind::NilText;
                r.text = e.reason;
                return r;
            }
            r.kind = Result::Kind::TrueTextIntsText;
            r.text = e.staged;
            r.integer = e.w;
            r.integer2 = e.h;
            r.s1 = core_padglyph::family_of(type);
            return r;
        });
    }

    int l_family(const Lua& lua)
    {
        return guarded(lua, g_fn_family, [&] {
            const std::string& fn = g_fn_family;
            require_game_thread(fn);
            require_args(lua, fn, 0, "");
            Result r;
            if (!ready(r)) return r;
            core_padglyph::InputHandle_t h = 0;
            int type = 0;
            if (!pad(r, h, type)) return r;
            r.kind = Result::Kind::String;
            r.text = core_padglyph::family_of(type);
            return r;
        });
    }

    void shutdown()
    {
        try
        {
            const bool was = g_steam.started();
            g_steam.shutdown();
            if (was) logf("padglyph: steam input shut down");
        }
        catch (...)
        {
        }
    }
} // namespace core_native::padglyph
