// Taking a PNG from a mod's folder or the download cache and staging its canonical copy (file.hpp has the rules).
#include "file.hpp"

#include <vector>

#include "../stage/plan.hpp"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <Windows.h>

namespace core_image
{
    namespace
    {
        char lower(char c) { return (c >= 'A' && c <= 'Z') ? static_cast<char>(c - 'A' + 'a') : c; }
        bool eq_nocase(std::string_view a, std::string_view b)
        {
            if (a.size() != b.size()) return false;
            for (size_t i = 0; i < a.size(); ++i)
                if (lower(a[i]) != lower(b[i])) return false;
            return true;
        }
        bool reserved(std::string_view seg)
        {
            std::string_view base = seg.substr(0, seg.find('.'));
            while (!base.empty() && base.back() == ' ') base.remove_suffix(1);
            for (const char* r : {"CON", "PRN", "AUX", "NUL"})
                if (eq_nocase(base, r)) return true;
            if (base.size() == 4 && base[3] >= '1' && base[3] <= '9' && (eq_nocase(base.substr(0, 3), "COM") || eq_nocase(base.substr(0, 3), "LPT"))) return true;
            return false;
        }
        bool seg_char(char c)
        {
            return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == ' ' || c == '_' || c == '-' || c == '.';
        }

        struct Handle
        {
            HANDLE h = INVALID_HANDLE_VALUE;
            ~Handle()
            {
                if (h != INVALID_HANDLE_VALUE) CloseHandle(h);
            }
        };

        // The final path of an open handle ("\\?\C:\..."), empty on failure.
        std::wstring final_path(HANDLE h)
        {
            std::vector<wchar_t> buf(512);
            for (int i = 0; i < 4; ++i)
            {
                const DWORD n = GetFinalPathNameByHandleW(h, buf.data(), static_cast<DWORD>(buf.size()), FILE_NAME_NORMALIZED | VOLUME_NAME_DOS);
                if (n == 0) return {};
                if (n < buf.size()) return std::wstring(buf.data(), n);
                buf.resize(static_cast<size_t>(n) + 1);
            }
            return {};
        }
        bool under(const std::wstring& path, const std::wstring& root)
        {
            if (root.empty() || path.size() <= root.size() + 1) return false;
            if (CompareStringOrdinal(path.c_str(), static_cast<int>(root.size()), root.c_str(), static_cast<int>(root.size()), TRUE) != CSTR_EQUAL) return false;
            return path[root.size()] == L'\\' || (root.back() == L'\\');
        }

        Taken failed(std::string why)
        {
            Taken t;
            t.reason = std::move(why);
            return t;
        }
        std::string code(DWORD e) { return "error " + std::to_string(e); }
    } // namespace

    std::wstring widen(std::string_view s) { return core_stage::widen(s); }
    std::string narrow(std::wstring_view w) { return core_stage::narrow(w); }
    std::wstring long_path(const std::wstring& abs)
    {
        if (abs.rfind(L"\\\\?\\", 0) == 0) return abs;
        if (abs.rfind(L"\\\\", 0) == 0) return L"\\\\?\\UNC\\" + abs.substr(2);
        return L"\\\\?\\" + abs;
    }

    bool valid_rel_path(std::string_view name, std::string* joined)
    {
        if (name.empty() || name.size() > k_max_name) return false;
        std::string out;
        size_t segs = 0, start = 0;
        std::string_view last;
        while (true)
        {
            size_t i = start;
            while (i < name.size() && name[i] != '/' && name[i] != '\\') ++i;
            const std::string_view seg = name.substr(start, i - start);
            if (seg.empty() || seg == "." || seg == ".." || seg.back() == '.' || seg.back() == ' ' || reserved(seg)) return false;
            for (const char c : seg)
                if (!seg_char(c)) return false;
            if (++segs > k_max_segments) return false;
            if (!out.empty()) out += '\\';
            out.append(seg);
            last = seg;
            if (i >= name.size()) break;
            start = i + 1;
        }
        if (last.size() < 5 || !eq_nocase(last.substr(last.size() - 4), ".png")) return false;
        if (joined) *joined = std::move(out);
        return true;
    }

    bool valid_cache_name(std::string_view name)
    {
        if (name.size() != 64) return false;
        for (const char c : name)
            if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'))) return false;
        return true;
    }

    bool valid_where(std::string_view where)
    {
        if (where.empty() || where.size() > 64) return false;
        for (const char c : where)
            if (!((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-')) return false;
        return true;
    }

    bool valid_abs_png(std::string_view p, std::wstring* wide)
    {
        if (p.size() < 8 || p.size() > k_max_abs) return false; // "C:\a.png" at least
        const char d = p[0];
        if (!((d >= 'A' && d <= 'Z') || (d >= 'a' && d <= 'z')) || p[1] != ':' || (p[2] != '\\' && p[2] != '/')) return false;
        std::string norm{p};
        for (size_t i = 0; i < norm.size(); ++i)
        {
            const unsigned char c = static_cast<unsigned char>(norm[i]);
            if (c < 0x20 || c == 0x7F) return false;
            if (c == '?' || c == '*' || c == '"' || c == '<' || c == '>' || c == '|') return false;
            if (c == ':' && i != 1) return false;
            if (c == '/') norm[i] = '\\';
        }
        size_t start = 3;
        while (true)
        {
            const size_t i = norm.find('\\', start);
            const std::string_view seg = std::string_view{norm}.substr(start, (i == std::string::npos ? norm.size() : i) - start);
            if (seg.empty() || seg == "." || seg == "..") return false;
            if (i == std::string::npos) break;
            start = i + 1;
        }
        if (!eq_nocase(std::string_view{norm}.substr(norm.size() - 4), ".png")) return false;
        if (wide) *wide = widen(norm);
        return true;
    }

    void Stager::empty_once()
    {
        if (m_emptied) return;
        m_emptied = true;
        const std::wstring dir = long_path(m_dir);
        WIN32_FIND_DATAW fd{};
        const HANDLE f = FindFirstFileW((dir + L"\\*").c_str(), &fd);
        if (f == INVALID_HANDLE_VALUE) return;
        do
        {
            // Plain files only: never a folder, never a link.
            if ((fd.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) != 0) continue;
            DeleteFileW((dir + L"\\" + fd.cFileName).c_str());
        } while (FindNextFileW(f, &fd));
        FindClose(f);
    }

    bool Stager::stage(const std::string& data, std::wstring& path, std::string& reason)
    {
        std::lock_guard g{m_mu};
        empty_once();
        core_stage::Sha256 h;
        h.update(data.data(), data.size());
        const std::string sha = h.hex();
        if (sha.empty()) return reason = "could not be hashed", false;
        const std::wstring leaf = widen(sha) + L".png";
        path = m_dir + L"\\" + leaf;
        if (m_names.count(sha)) return true;
        if (m_names.size() + 1 > m_max_files || m_bytes + data.size() > m_max_bytes) return reason = "too many images this session", false;
        // The folder: <Core>Data\images (made once; its parent may not exist yet).
        const std::wstring dir = long_path(m_dir);
        if (!CreateDirectoryW(dir.c_str(), nullptr) && GetLastError() != ERROR_ALREADY_EXISTS)
        {
            const size_t cut = m_dir.find_last_of(L'\\');
            if (cut != std::wstring::npos) CreateDirectoryW(long_path(m_dir.substr(0, cut)).c_str(), nullptr);
            if (!CreateDirectoryW(dir.c_str(), nullptr) && GetLastError() != ERROR_ALREADY_EXISTS) return reason = "could not be staged (" + code(GetLastError()) + ")", false;
        }
        const std::wstring tmp = dir + L"\\" + widen(sha) + L".tmp";
        const std::wstring dest = dir + L"\\" + leaf;
        {
            Handle out;
            out.h = CreateFileW(tmp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
            if (out.h == INVALID_HANDLE_VALUE) return reason = "could not be staged (" + code(GetLastError()) + ")", false;
            DWORD wrote = 0;
            if (!WriteFile(out.h, data.data(), static_cast<DWORD>(data.size()), &wrote, nullptr) || wrote != data.size())
            {
                const DWORD e = GetLastError();
                CloseHandle(out.h);
                out.h = INVALID_HANDLE_VALUE;
                DeleteFileW(tmp.c_str());
                return reason = "could not be staged (" + code(e) + ")", false;
            }
        }
        if (!MoveFileExW(tmp.c_str(), dest.c_str(), MOVEFILE_REPLACE_EXISTING))
        {
            const DWORD e = GetLastError();
            DeleteFileW(tmp.c_str());
            return reason = "could not be staged (" + code(e) + ")", false;
        }
        m_names.insert(sha);
        m_bytes += data.size();
        return true;
    }

    Taken take(const Request& req, Stager& stager)
    {
        try
        {
            std::wstring rel, abs;
            if (req.absolute)
            {
                // Core story 58: an absolute path, lexically under root first (its final path is checked below).
                if (!valid_abs_png(req.name, &abs)) return failed("not an absolute .png path");
                std::wstring r = req.root;
                for (auto& c : r)
                    if (c == L'/') c = L'\\';
                while (!r.empty() && r.back() == L'\\') r.pop_back();
                if (!under(abs, r)) return failed("outside its folder");
            }
            else if (req.cache)
            {
                if (!valid_cache_name(req.name)) return failed("not a cache name (64 hex digits)");
                std::string lower_name = req.name;
                for (char& c : lower_name) c = lower(c);
                rel = widen(lower_name) + L".png";
            }
            else
            {
                std::string joined;
                if (!valid_rel_path(req.name, &joined)) return failed("not a relative path inside your mod folder");
                rel = widen(joined);
            }
            // The root's final path (it may itself be a link: the file must end up under where it leads).
            Handle root;
            root.h = CreateFileW(long_path(req.root).c_str(), 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING,
                                 FILE_FLAG_BACKUP_SEMANTICS, nullptr);
            if (root.h == INVALID_HANDLE_VALUE) return failed("not found (its folder is missing)");
            const std::wstring root_final = final_path(root.h);
            if (root_final.empty()) return failed("its folder could not be resolved (" + code(GetLastError()) + ")");

            Handle f;
            f.h = CreateFileW(long_path(req.absolute ? abs : req.root + L"\\" + rel).c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
                              FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
            if (f.h == INVALID_HANDLE_VALUE)
            {
                const DWORD e = GetLastError();
                if (e == ERROR_FILE_NOT_FOUND || e == ERROR_PATH_NOT_FOUND) return failed("not found");
                return failed("could not be opened (" + code(e) + ")");
            }
            const std::wstring fin = final_path(f.h);
            if (fin.empty()) return failed("could not be resolved (" + code(GetLastError()) + ")");
            if (!under(fin, root_final)) return failed("outside its folder (a link?)");
            BY_HANDLE_FILE_INFORMATION info{};
            if (!GetFileInformationByHandle(f.h, &info)) return failed("could not be read (" + code(GetLastError()) + ")");
            if (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) return failed("a folder, not a file");
            if (GetFileType(f.h) != FILE_TYPE_DISK) return failed("not a file");
            if (info.nNumberOfLinks > 1) return failed("a file with more than one hard link");
            const uint64_t size = (static_cast<uint64_t>(info.nFileSizeHigh) << 32) | info.nFileSizeLow;
            if (size > req.max_bytes) return failed("larger than " + std::to_string(req.max_bytes) + " bytes");
            std::string bytes(static_cast<size_t>(size), '\0');
            size_t got = 0;
            while (got < bytes.size())
            {
                DWORD n = 0;
                if (!ReadFile(f.h, bytes.data() + got, static_cast<DWORD>(bytes.size() - got), &n, nullptr)) return failed("could not be read (" + code(GetLastError()) + ")");
                if (n == 0) break;
                got += n;
            }
            if (got != bytes.size()) return failed("could not be read (it changed while read)");
            char extra = 0;
            DWORD more = 0;
            if (ReadFile(f.h, &extra, 1, &more, nullptr) && more != 0) return failed("could not be read (it changed while read)");
            if (req.cache)
            {
                core_stage::Sha256 h;
                h.update(bytes.data(), bytes.size());
                const std::string sha = h.hex();
                std::string want = req.name;
                for (char& c : want) c = lower(c);
                if (sha.empty() || sha != want) return failed("not the file its name says");
            }
            PngInfo pi;
            std::string canonical, why;
            if (!check_png(reinterpret_cast<const uint8_t*>(bytes.data()), bytes.size(), req.bounds, pi, canonical, why)) return failed(why);
            Taken t;
            if (!stager.stage(canonical, t.staged, t.reason)) return t;
            t.ok = true;
            t.width = pi.width;
            t.height = pi.height;
            return t;
        }
        catch (const std::bad_alloc&)
        {
            return failed("not enough memory to read it");
        }
    }
} // namespace core_image
