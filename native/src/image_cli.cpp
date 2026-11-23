// <Core>ImageTest.exe (core story 50; native/test/image.tests.ps1, never packaged): the code <Core>_ImageFile runs, from
// a command line, over a temp folder laid out like ue4ss\:
//   --root <ue4ss folder>   files: <root>\Mods\<where>\<name>; cache: <root>\<Core>Data\downloads\<name>.png;
//                           staging: <root>\<Core>Data\images
//   --where <folder|:cache> --name <n> (repeatable: one session, in order) --max-bytes --min-px --max-px
//   --max-files <n>         a lower staging file cap (default 512), to reach "too many images this session"
//   --max-stage-bytes <n>   a lower staging byte cap (default 64 MiB), likewise
// Prints one line per name: "ok <w> <h> <staged file name>" or "fail <reason>". Exit 0 when the arguments were usable, 2
// otherwise.
#include <cstdio>
#include <string>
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

namespace
{
    void out(const std::string& s)
    {
        std::fwrite(s.data(), 1, s.size(), stdout);
        std::fputc('\n', stdout);
        std::fflush(stdout);
    }
    int usage(const std::string& why)
    {
        out("usage: " + why);
        return 2;
    }
    bool to_int(const std::wstring& s, long long& v)
    {
        if (s.empty() || s.size() > 18) return false;
        v = 0;
        for (wchar_t c : s)
        {
            if (c < L'0' || c > L'9') return false;
            v = v * 10 + (c - L'0');
        }
        return true;
    }
} // namespace

int wmain(int argc, wchar_t** argv)
{
    std::wstring root, where;
    std::vector<std::string> names;
    long long max_bytes = 262144, min_px = 64, max_px = 512, max_files = static_cast<long long>(core_image::k_stage_files);
    long long max_stage_bytes = static_cast<long long>(core_image::k_stage_bytes);
    for (int i = 1; i < argc; ++i)
    {
        const std::wstring a = argv[i];
        if (i + 1 >= argc) return usage("missing value after an option");
        const std::wstring v = argv[++i];
        if (a == L"--root") root = v;
        else if (a == L"--where") where = v;
        else if (a == L"--name") names.push_back(core_image::narrow(v));
        else if (a == L"--max-bytes") { if (!to_int(v, max_bytes)) return usage("--max-bytes"); }
        else if (a == L"--min-px") { if (!to_int(v, min_px)) return usage("--min-px"); }
        else if (a == L"--max-px") { if (!to_int(v, max_px)) return usage("--max-px"); }
        else if (a == L"--max-files") { if (!to_int(v, max_files)) return usage("--max-files"); }
        else if (a == L"--max-stage-bytes") { if (!to_int(v, max_stage_bytes)) return usage("--max-stage-bytes"); }
        else return usage("unknown option");
    }
    if (root.empty() || where.empty() || names.empty()) return usage("--root, --where and --name are required");
    if (max_bytes < 1 || max_bytes > static_cast<long long>(core_image::k_max_bytes_limit) || min_px < 1 || max_px > core_image::k_max_px_limit || min_px > max_px)
        return usage("bounds out of range");
    const bool cache = where == L":cache";
    if (!cache && !core_image::valid_where(core_image::narrow(where))) return usage("--where is not a folder name");
    const std::wstring data = root + L"\\" + core_image::widen(std::string{CORE_NAME} + "Data");
    core_image::Stager stager{data + L"\\images", static_cast<size_t>(max_files), static_cast<uint64_t>(max_stage_bytes)};
    for (const auto& n : names)
    {
        core_image::Request req;
        req.root = cache ? data + L"\\downloads" : root + L"\\Mods\\" + where;
        req.name = n;
        req.cache = cache;
        req.max_bytes = static_cast<uint64_t>(max_bytes);
        req.bounds.min_px = static_cast<uint32_t>(min_px);
        req.bounds.max_px = static_cast<uint32_t>(max_px);
        const auto t = core_image::take(req, stager);
        if (t.ok)
        {
            const size_t cut = t.staged.find_last_of(L'\\');
            out("ok " + std::to_string(t.width) + " " + std::to_string(t.height) + " " + core_image::narrow(cut == std::wstring::npos ? t.staged : t.staged.substr(cut + 1)));
        }
        else
        {
            out("fail " + t.reason);
        }
    }
    return 0;
}
