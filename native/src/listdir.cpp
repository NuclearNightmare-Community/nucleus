// Read-only listing of Saved logs and crashes, and the Saved/Desktop paths (listdir.hpp; core story 67).
//
// Saved is what the running engine uses: with -userdir=<dir> on the command line it is <dir>\Saved, else
// %LOCALAPPDATA%\NuclearNightmare\Saved (listdir/dir.hpp). It must exist as a folder (the engine writes its log there), else
// the answer is nil, "saved folder unknown". Lua gives only a kind and, for a listing, one name that the same kind's listing
// returned; wrong types, counts, kinds and names are Lua errors ("<fn>: ..."), never a fault. Nothing is written, deleted or
// read from a file, and no link is followed.
#include <format>
#include <string>

#include "core_config.hpp"
#include "core_shared.hpp"
#include "listdir.hpp"
#include "listdir/dir.hpp"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <Windows.h>

namespace core_native::listdir
{
    const std::string g_fn_list = std::string{CORE_NAME} + "_ListDir";
    const std::string g_fn_path = std::string{CORE_NAME} + "_Path";

    namespace
    {
        Result nil_reason(std::string why)
        {
            Result r;
            r.kind = Result::Kind::NilText;
            r.text = std::move(why);
            return r;
        }
        Result text(std::string t)
        {
            Result r;
            r.kind = Result::Kind::String;
            r.text = std::move(t);
            return r;
        }
        // At most 64 printable bytes of a caller's value.
        std::string echo(std::string_view s)
        {
            std::string out;
            for (const unsigned char c : s.substr(0, 64)) out += (c >= 0x20 && c <= 0x7E) ? static_cast<char>(c) : '?';
            if (s.size() > 64) out += "...";
            return out;
        }
        // The engine's Saved folder, "" when it can't be derived or isn't a folder.
        std::wstring saved_dir()
        {
            const wchar_t* cmd = GetCommandLineW();
            wchar_t local[1024];
            const DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", local, 1024);
            const std::wstring la = (n > 0 && n < 1024) ? std::wstring{local, n} : std::wstring{};
            const std::wstring saved = core_listdir::saved_from(cmd ? cmd : L"", la);
            if (saved.empty()) return {};
            const DWORD a = GetFileAttributesW(saved.c_str());
            if (a == INVALID_FILE_ATTRIBUTES || !(a & FILE_ATTRIBUTE_DIRECTORY)) return {};
            return saved;
        }
    } // namespace

    int l_list(const Lua& lua)
    {
        return guarded(lua, g_fn_list, [&] {
            const std::string& fn = g_fn_list;
            const int n = lua.get_stack_size();
            if (n < 1 || n > 2) throw ArgError(std::format("{}: expected 1 or 2 arguments (kind, sub), got {}", fn, n));
            // Arguments are taken from the bottom of the stack: each read removes argument 1.
            if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 1 (kind) must be a string, got {}", fn, describe_first_arg(lua)));
            const std::string kind_text{lua.get_string(1)};
            core_listdir::Kind kind;
            if (!core_listdir::parse_list_kind(kind_text, kind)) throw ArgError(std::format("{}: argument 1 is not a listable kind: '{}'", fn, echo(kind_text)));
            std::string sub;
            if (n == 2)
            {
                if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 2 (sub) must be a string, got {}", fn, describe_first_arg(lua)));
                sub = std::string{lua.get_string(1)};
                if (!core_listdir::is_sub_name(sub)) throw ArgError(std::format("{}: argument 2 is not a name from a listing: '{}'", fn, echo(sub)));
            }
            const std::wstring saved = saved_dir();
            if (saved.empty()) return nil_reason("saved folder unknown");
            std::vector<core_listdir::Entry> entries;
            std::string why;
            if (!core_listdir::list_kind(saved, kind, n == 2 ? &sub : nullptr, entries, why)) return nil_reason(why);
            return text(core_listdir::encode(entries));
        });
    }

    int l_path(const Lua& lua)
    {
        return guarded(lua, g_fn_path, [&] {
            const std::string& fn = g_fn_path;
            const int n = lua.get_stack_size();
            if (n != 1) throw ArgError(std::format("{}: expected 1 argument (kind), got {}", fn, n));
            if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 1 (kind) must be a string, got {}", fn, describe_first_arg(lua)));
            const std::string kind_text{lua.get_string(1)};
            int kind;
            if (!core_listdir::parse_path_kind(kind_text, kind)) throw ArgError(std::format("{}: argument 1 is not a path kind: '{}'", fn, echo(kind_text)));
            if (kind == 3)
            {
                const std::wstring d = core_listdir::desktop_dir();
                if (d.empty()) return nil_reason("desktop unknown");
                return text(core_listdir::to_utf8(d));
            }
            const std::wstring saved = saved_dir();
            if (saved.empty()) return nil_reason("saved folder unknown");
            if (kind == 0) return text(core_listdir::to_utf8(saved));
            return text(core_listdir::to_utf8(core_listdir::kind_folder(saved, kind == 1 ? core_listdir::Kind::SavedLogs : core_listdir::Kind::SavedCrashes)));
        });
    }
} // namespace core_native::listdir
