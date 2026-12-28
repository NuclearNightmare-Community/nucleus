// The map guard (mapguard.hpp).
#include <excpt.h>

#include <atomic>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

#include <Unreal/FString.hpp>

#include "core_config.hpp"
#include "mapguard.hpp"

using namespace RC;
using namespace RC::Unreal;

namespace core_native::mapguard
{
    const std::string g_fn_set = std::string{CORE_NAME} + "_MapGuard";
    const std::string g_fn_take = std::string{CORE_NAME} + "_MapGuardTake";

    namespace
    {
        constexpr int32_t k_max_levels = 64;
        constexpr size_t k_max_level = 200;
        constexpr int32_t k_max_url = 1024;

        struct Level
        {
            std::string given; // as Lua gave it (Take answers with it)
            std::string key;   // lower case
        };
        std::mutex g_mutex;
        std::vector<Level> g_levels;
        std::string g_stopped;
        std::atomic<bool> g_armed{false};
        std::atomic<bool> g_fault_logged{false};

        char lower(char c) { return (c >= 'A' && c <= 'Z') ? static_cast<char>(c + 32) : c; }

        // "/Game/Mods/<segment>/<segment>..." with 1+ of A-Z a-z 0-9 _ - per segment, at least two segments after Mods.
        bool level_path(const std::string& s)
        {
            constexpr std::string_view prefix = "/Game/Mods/";
            if (s.size() <= prefix.size() || s.compare(0, prefix.size(), prefix) != 0) return false;
            size_t segments = 0, length = 0;
            for (size_t i = prefix.size(); i < s.size(); ++i)
            {
                const char c = s[i];
                if (c == '/')
                {
                    if (length == 0) return false;
                    ++segments;
                    length = 0;
                    continue;
                }
                if (!((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-')) return false;
                ++length;
            }
            return length > 0 && segments >= 1;
        }

        // The engine's string under SEH: a plain copy of at most k_max_url characters. 0 = copied, else the fault code.
        unsigned long copy_chars_raw(const wchar_t* from, int32_t count, wchar_t* to)
        {
            __try
            {
                std::memcpy(to, from, static_cast<size_t>(count) * sizeof(wchar_t));
                return 0;
            }
            __except (seh_filter(GetExceptionCode()))
            {
                return GetExceptionCode();
            }
        }

        // The URL's map as a lower-case ASCII package path ("" when it can't be one of ours): an object suffix
        // (".L_Name") is cut.
        std::string url_key(const FURL& url)
        {
            const int32_t len = url.Map.Len();
            if (len <= 0 || len > k_max_url) return {};
            const auto* chars = *url.Map;
            if (!chars) return {};
            wchar_t copy[k_max_url];
            const unsigned long fault = copy_chars_raw(reinterpret_cast<const wchar_t*>(chars), len, copy);
            if (fault)
            {
                if (!g_fault_logged.exchange(true)) log_fault("mapguard", "reading a travel URL's map", fault, static_cast<uint64_t>(len));
                return {};
            }
            std::string key;
            key.reserve(static_cast<size_t>(len));
            for (int32_t i = 0; i < len && copy[i]; ++i)
            {
                if (copy[i] > 0x7E || copy[i] < 0x20) return {};
                key += lower(static_cast<char>(copy[i]));
            }
            const size_t slash = key.find_last_of('/');
            const size_t dot = key.find('.', slash == std::string::npos ? 0 : slash);
            if (dot != std::string::npos) key.resize(dot);
            return key;
        }
    } // namespace

    int l_set(const Lua& lua)
    {
        return guarded(lua, g_fn_set, [&] {
            const std::string& fn = g_fn_set;
            require_game_thread(fn);
            require_args(lua, fn, 1, " (levels)");
            if (!lua.is_table(1)) throw ArgError(std::format("{}: argument 1 (levels) must be a table, got {}", fn, describe_first_arg(lua)));
            // LuaMadeSimple's for_each_in_table can't be left by a C++ exception: record the problem, stop, raise after.
            std::vector<Level> levels;
            std::string problem;
            int32_t entries = 0;
            lua.for_each_in_table([&](LuaMadeSimple::LuaTableReference t) -> bool {
                if (++entries > k_max_levels) problem = std::format("more than {} levels", k_max_levels);
                else if (!t.key.is_integer() || t.key.get_integer() < 1 || t.key.get_integer() > k_max_levels) problem = "levels must be a list";
                else if (!t.value.is_string()) problem = "every level must be a string";
                else
                {
                    std::string s{t.value.get_string()};
                    if (s.size() > k_max_level) problem = std::format("a level is over {} bytes", k_max_level);
                    else if (!level_path(s)) problem = "a level is not a package path under /Game/Mods/<folder>/";
                    else
                    {
                        std::string key = s;
                        for (char& c : key) c = lower(c);
                        levels.push_back({std::move(s), std::move(key)});
                    }
                }
                return !problem.empty();
            });
            if (!problem.empty()) throw ArgError(std::format("{}: {}; the guarded levels are unchanged", fn, problem));
            {
                std::lock_guard guard{g_mutex};
                g_levels = std::move(levels);
                g_armed = !g_levels.empty();
            }
            return Result{};
        });
    }

    int l_take(const Lua& lua)
    {
        return guarded(lua, g_fn_take, [&] {
            require_game_thread(g_fn_take);
            require_args(lua, g_fn_take, 0, "");
            Result r;
            r.kind = Result::Kind::Nil;
            std::lock_guard guard{g_mutex};
            if (!g_stopped.empty())
            {
                r.kind = Result::Kind::String;
                r.text = std::move(g_stopped);
                g_stopped.clear();
            }
            return r;
        });
    }

    void load_map_pre(Hook::TCallbackIterationData<bool>& data, UEngine*, FWorldContext&, FURL url, UPendingNetGame*, FString& error)
    {
        // UE4SS removes a hook whose callback throws: catch everything.
        try
        {
            if (!g_armed.load()) return;
            std::string level;
            {
                const std::string key = url_key(url);
                if (key.empty()) return;
                std::lock_guard guard{g_mutex};
                for (const Level& l : g_levels)
                {
                    if (l.key == key)
                    {
                        level = l.given;
                        break;
                    }
                }
                if (level.empty()) return;
                g_stopped = level;
            }
            data.PreventOriginalFunctionCall();
            data.TrySetReturnValue(false);
            logf("mapguard: {} not loaded: its map was built for another {} version", level, CORE_NAME);
            error = FString(STR("This map was built for another version and was not loaded."));
        }
        catch (const std::exception& e)
        {
            if (!g_fault_logged.exchange(true)) logf("ERROR mapguard: {}", e.what());
        }
        catch (...)
        {
            if (!g_fault_logged.exchange(true)) logf("ERROR mapguard: unknown C++ exception");
        }
    }

    void clear()
    {
        try
        {
            std::lock_guard guard{g_mutex};
            g_levels.clear();
            g_stopped.clear();
            g_armed = false;
        }
        catch (...)
        {
            logf("ERROR mapguard: clear failed");
        }
    }
} // namespace core_native::mapguard
