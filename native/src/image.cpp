// <Core>_ImageFile (image.hpp has the contract; image/file.hpp and image/png.hpp the rules).
#include "image.hpp"

#include <format>
#include <memory>
#include <mutex>
#include <vector>

#include "core_config.hpp"
#include "image/file.hpp"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <Windows.h>

namespace core_native::image
{
    const std::string g_fn_file = std::string{CORE_NAME} + "_ImageFile";

    namespace
    {
        // ue4ss\ from this DLL's path ue4ss\Mods\<Core>\dlls\main.dll; empty when the layout differs.
        std::wstring ue4ss_dir()
        {
            HMODULE self = nullptr;
            if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, reinterpret_cast<LPCWSTR>(&ue4ss_dir), &self))
                return {};
            std::vector<wchar_t> buf(MAX_PATH);
            std::wstring dll;
            while (buf.size() <= 32768)
            {
                const DWORD n = GetModuleFileNameW(self, buf.data(), static_cast<DWORD>(buf.size()));
                if (n == 0) return {};
                if (n < buf.size())
                {
                    dll.assign(buf.data(), n);
                    break;
                }
                buf.resize(buf.size() * 2);
            }
            auto up = [](std::wstring& p, const wchar_t* want) {
                const size_t i = p.find_last_of(L'\\');
                if (i == std::wstring::npos) return false;
                const std::wstring leaf = p.substr(i + 1);
                p.resize(i);
                if (!want) return true;
                const std::wstring w{want};
                return CompareStringOrdinal(leaf.c_str(), static_cast<int>(leaf.size()), w.c_str(), static_cast<int>(w.size()), TRUE) == CSTR_EQUAL;
            };
            const std::wstring core = core_image::widen(CORE_NAME);
            std::wstring p = dll;
            if (!up(p, nullptr) || !up(p, L"dlls") || !up(p, core.c_str()) || !up(p, L"Mods") || p.empty()) return {};
            return p;
        }

        std::once_flag g_once;
        std::wstring g_ue4ss;
        std::unique_ptr<core_image::Stager> g_stager;

        void init()
        {
            std::call_once(g_once, [] {
                g_ue4ss = ue4ss_dir();
                if (!g_ue4ss.empty()) g_stager = std::make_unique<core_image::Stager>(g_ue4ss + L"\\" + core_image::widen(std::string{CORE_NAME} + "Data") + L"\\images");
            });
        }

        int64_t int_arg(const Lua& lua, const std::string& fn, int index, const char* name, int64_t lo, int64_t hi)
        {
            if (!lua.is_integer(1)) throw ArgError(std::format("{}: argument {} ({}) must be an integer from {} to {}, got {}", fn, index, name, lo, hi, describe_first_arg(lua)));
            const int64_t v = lua.get_integer(1);
            if (v < lo || v > hi) throw ArgError(std::format("{}: argument {} ({}) must be an integer from {} to {}, got {}", fn, index, name, lo, hi, v));
            return v;
        }
    } // namespace

    core_image::Stager* shared_stager()
    {
        init();
        return g_stager.get();
    }

    int l_file(const Lua& lua)
    {
        return guarded(lua, g_fn_file, [&] {
            const std::string& fn = g_fn_file;
            require_args(lua, fn, 5, " (where, name, maxBytes, minPx, maxPx)");
            // Arguments are taken from the bottom of the stack: each read removes argument 1.
            if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 1 (where) must be a string, got {}", fn, describe_first_arg(lua)));
            const std::string where{lua.get_string(1)};
            if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 2 (name) must be a string, got {}", fn, describe_first_arg(lua)));
            const std::string name{lua.get_string(1)};
            const int64_t max_bytes = int_arg(lua, fn, 3, "maxBytes", 1, static_cast<int64_t>(core_image::k_max_bytes_limit));
            const int64_t min_px = int_arg(lua, fn, 4, "minPx", 1, core_image::k_max_px_limit);
            const int64_t max_px = int_arg(lua, fn, 5, "maxPx", 1, core_image::k_max_px_limit);
            const bool cache = where == ":cache";
            if (!cache && !core_image::valid_where(where))
                throw ArgError(std::format("{}: argument 1 (where) must be a mod folder name ([A-Za-z0-9_-], 1 to 64) or ':cache'", fn));
            if (min_px > max_px) throw ArgError(std::format("{}: minPx ({}) is above maxPx ({})", fn, min_px, max_px));
            Result r;
            init();
            if (g_ue4ss.empty() || !g_stager)
            {
                r.kind = Result::Kind::NilText;
                r.text = "core's data folder unknown";
                return r;
            }
            core_image::Request req;
            req.root = cache ? g_ue4ss + L"\\" + core_image::widen(std::string{CORE_NAME} + "Data") + L"\\downloads" : g_ue4ss + L"\\Mods\\" + core_image::widen(where);
            req.name = name;
            req.cache = cache;
            req.max_bytes = static_cast<uint64_t>(max_bytes);
            req.bounds.min_px = static_cast<uint32_t>(min_px);
            req.bounds.max_px = static_cast<uint32_t>(max_px);
            const core_image::Taken t = core_image::take(req, *g_stager);
            if (!t.ok)
            {
                r.kind = Result::Kind::NilText;
                r.text = t.reason;
                return r;
            }
            r.kind = Result::Kind::TrueTextInts;
            r.text = core_image::narrow(t.staged);
            r.integer = t.width;
            r.integer2 = t.height;
            return r;
        });
    }
} // namespace core_native::image
