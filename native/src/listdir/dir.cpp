// Read-only folder listing (dir.hpp).
#include "dir.hpp"

#include <algorithm>
#include <cwctype>

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <Windows.h>
#include <ShlObj.h>
#include <KnownFolders.h>

namespace core_listdir
{
    bool parse_list_kind(std::string_view s, Kind& out)
    {
        if (s == "saved-logs") return out = Kind::SavedLogs, true;
        if (s == "saved-crashes") return out = Kind::SavedCrashes, true;
        return false;
    }

    bool parse_path_kind(std::string_view s, int& out)
    {
        static constexpr const char* names[] = {"saved", "saved-logs", "saved-crashes", "desktop"};
        for (int i = 0; i < 4; ++i)
            if (s == names[i]) return out = i, true;
        return false;
    }

    bool is_sub_name(std::string_view s)
    {
        if (s.empty() || s.size() > k_max_sub) return false;
        for (const char c : s)
        {
            const bool ok = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == ' ' || c == '.' || c == '_' || c == '-';
            if (!ok) return false;
        }
        if (s == "." || s == "..") return false;
        return s.back() != '.' && s.back() != ' ';
    }

    namespace
    {
        bool ieq_prefix(const std::wstring& s, size_t at, const wchar_t* lit)
        {
            for (size_t i = 0; lit[i]; ++i)
            {
                if (at + i >= s.size() || std::towlower(s[at + i]) != std::towlower(lit[i])) return false;
            }
            return true;
        }
        bool is_drive_path(const std::wstring& p)
        {
            return p.size() >= 3 && ((p[0] >= L'A' && p[0] <= L'Z') || (p[0] >= L'a' && p[0] <= L'z')) && p[1] == L':' && (p[2] == L'\\' || p[2] == L'/');
        }
        std::wstring trim_seps(std::wstring p)
        {
            for (auto& c : p)
                if (c == L'/') c = L'\\';
            while (p.size() > 3 && p.back() == L'\\') p.pop_back();
            if (p.size() == 3 && p.back() == L'\\') p.pop_back(); // "C:\" -> "C:" so "<p>\Saved" has one separator
            return p;
        }
    } // namespace

    std::wstring saved_from(const std::wstring& cmd, const std::wstring& local_app_data)
    {
        // The last "-userdir=" that starts an argument.
        size_t found = std::wstring::npos;
        bool whole_quoted = false; // "-userdir=<dir>": the quote opens before the dash
        auto blank = [](wchar_t c) { return c == L' ' || c == L'\t'; };
        for (size_t i = 0; i + 9 <= cmd.size(); ++i)
        {
            if (!ieq_prefix(cmd, i, L"-userdir=")) continue;
            if (i == 0 || blank(cmd[i - 1])) found = i + 9, whole_quoted = false;
            else if (cmd[i - 1] == L'"' && (i == 1 || blank(cmd[i - 2]))) found = i + 9, whole_quoted = true;
        }
        if (found != std::wstring::npos)
        {
            std::wstring v;
            if (whole_quoted)
            {
                const size_t end = cmd.find(L'"', found);
                if (end == std::wstring::npos) return {};
                v = cmd.substr(found, end - found);
            }
            else if (found < cmd.size() && cmd[found] == L'"')
            {
                const size_t end = cmd.find(L'"', found + 1);
                if (end == std::wstring::npos) return {};
                v = cmd.substr(found + 1, end - found - 1);
            }
            else
            {
                size_t end = found;
                while (end < cmd.size() && !blank(cmd[end]) && cmd[end] != L'"') ++end;
                v = cmd.substr(found, end - found);
            }
            if (!is_drive_path(v)) return {};
            return trim_seps(v) + L"\\Saved";
        }
        if (!is_drive_path(local_app_data)) return {};
        return trim_seps(local_app_data) + L"\\NuclearNightmare\\Saved";
    }

    std::wstring kind_folder(const std::wstring& saved, Kind k)
    {
        return saved + (k == Kind::SavedLogs ? L"\\Logs" : L"\\Crashes");
    }

    std::string to_utf8(const std::wstring& w)
    {
        if (w.empty()) return {};
        const int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), nullptr, 0, nullptr, nullptr);
        if (n <= 0) return {};
        std::string s(static_cast<size_t>(n), '\0');
        WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), s.data(), n, nullptr, nullptr);
        return s;
    }
    std::wstring from_utf8(std::string_view s)
    {
        if (s.empty()) return {};
        const int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
        if (n <= 0) return {};
        std::wstring w(static_cast<size_t>(n), L'\0');
        MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), w.data(), n);
        return w;
    }

    namespace
    {
        int64_t unix_seconds(const FILETIME& ft)
        {
            const uint64_t t = (static_cast<uint64_t>(ft.dwHighDateTime) << 32) | ft.dwLowDateTime;
            constexpr uint64_t epoch = 116444736000000000ull; // 1601 -> 1970 in 100 ns
            return t < epoch ? 0 : static_cast<int64_t>((t - epoch) / 10000000ull);
        }
        bool newer_first(const Entry& a, const Entry& b)
        {
            if (a.mtime != b.mtime) return a.mtime > b.mtime;
            return a.name < b.name;
        }
    } // namespace

    bool list(const std::wstring& dir, std::vector<Entry>& out, std::string& why)
    {
        out.clear();
        const DWORD attrs = GetFileAttributesW(dir.c_str());
        if (attrs == INVALID_FILE_ATTRIBUTES)
        {
            const DWORD e = GetLastError();
            if (e == ERROR_FILE_NOT_FOUND || e == ERROR_PATH_NOT_FOUND) return true; // missing: empty
            why = "cannot read folder";
            return false;
        }
        if (!(attrs & FILE_ATTRIBUTE_DIRECTORY)) return why = "not a folder", false;
        if (attrs & FILE_ATTRIBUTE_REPARSE_POINT) return why = "folder is a link", false;
        WIN32_FIND_DATAW fd{};
        const HANDLE h = FindFirstFileExW((dir + L"\\*").c_str(), FindExInfoBasic, &fd, FindExSearchNameMatch, nullptr, FIND_FIRST_EX_LARGE_FETCH);
        if (h == INVALID_HANDLE_VALUE) return why = "cannot read folder", false;
        do
        {
            const std::wstring n = fd.cFileName;
            if (n == L"." || n == L"..") continue;
            if (fd.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) continue; // never follow, never list
            Entry e;
            e.name = to_utf8(n);
            // A name the Lua decoder couldn't take (empty after conversion, or a control character) is left out.
            if (e.name.empty() || std::any_of(e.name.begin(), e.name.end(), [](unsigned char c) { return c < 0x20 || c == 0x7F; })) continue;
            e.is_dir = (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0;
            e.size = e.is_dir ? 0 : ((static_cast<uint64_t>(fd.nFileSizeHigh) << 32) | fd.nFileSizeLow);
            e.mtime = unix_seconds(fd.ftLastWriteTime);
            out.push_back(std::move(e));
            // Keep only the newest entries, so a huge folder can't grow the list.
            if (out.size() >= 4 * k_max_entries)
            {
                std::sort(out.begin(), out.end(), newer_first);
                out.resize(k_max_entries);
            }
        } while (FindNextFileW(h, &fd));
        const DWORD last = GetLastError();
        FindClose(h);
        if (last != ERROR_NO_MORE_FILES) return out.clear(), why = "cannot read folder", false;
        std::sort(out.begin(), out.end(), newer_first);
        if (out.size() > k_max_entries) out.resize(k_max_entries);
        return true;
    }

    bool list_kind(const std::wstring& saved, Kind k, const std::string* sub, std::vector<Entry>& out, std::string& why)
    {
        out.clear();
        const std::wstring folder = kind_folder(saved, k);
        if (!sub) return list(folder, out, why);
        if (!is_sub_name(*sub)) return why = "bad sub", false;
        std::vector<Entry> top;
        if (!list(folder, top, why)) return false;
        const Entry* hit = nullptr;
        for (const auto& e : top)
            if (e.name == *sub) hit = &e;
        if (!hit) return why = "sub not in listing", false;
        if (!hit->is_dir) return why = "sub is not a folder", false;
        return list(folder + L"\\" + from_utf8(*sub), out, why);
    }

    std::string encode(const std::vector<Entry>& entries)
    {
        std::string s;
        for (const auto& e : entries)
        {
            s += e.name;
            s += '\t';
            s += e.is_dir ? "dir" : "file";
            s += '\t';
            s += std::to_string(e.size);
            s += '\t';
            s += std::to_string(e.mtime);
            s += '\n';
        }
        return s;
    }

    std::wstring desktop_dir()
    {
        PWSTR p = nullptr;
        std::wstring out;
        if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_Desktop, KF_FLAG_DEFAULT, nullptr, &p)) && p) out = p;
        if (p) CoTaskMemFree(p);
        return out;
    }
} // namespace core_listdir
