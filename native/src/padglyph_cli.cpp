// <Core>PadGlyphTest.exe (core story 58; native/test/padglyph.tests.ps1, never packaged): the pad glyph code that needs no
// Steam, from a command line:
//   key <k> [<k> ...]       one line per key: "origin <EXboxOrigin>" or "bad"
//   family <n> [<n> ...]    one line per ESteamInputType: its family
//   root <steamclient path> one line: the glyph root derived from it, or "none"
//   take --root <glyph root> --stage <folder> --path <absolute path> [--path ...]
//                           one session (one Stager), one line per path: "ok <w> <h> <staged file name>" or "fail <reason>",
//                           with Steam's bounds (1..256 px, 262144 bytes)
// Exit 0 when the arguments were usable, 2 otherwise.
#include <cstdio>
#include <string>
#include <vector>

#include "image/file.hpp"
#include "padglyph/steam_input.hpp"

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
        bool neg = s[0] == L'-';
        v = 0;
        for (size_t i = neg ? 1 : 0; i < s.size(); ++i)
        {
            const wchar_t c = s[i];
            if (c < L'0' || c > L'9') return false;
            v = v * 10 + (c - L'0');
        }
        if (neg) v = -v;
        return !(neg && s.size() == 1);
    }
} // namespace

int wmain(int argc, wchar_t** argv)
{
    if (argc < 2) return usage("key | family | root | take");
    const std::wstring cmd = argv[1];
    if (cmd == L"key")
    {
        for (int i = 2; i < argc; ++i)
        {
            const int o = core_padglyph::xbox_origin(core_image::narrow(argv[i]));
            out(o < 0 ? std::string{"bad"} : "origin " + std::to_string(o));
        }
        return 0;
    }
    if (cmd == L"family")
    {
        for (int i = 2; i < argc; ++i)
        {
            long long v = 0;
            if (!to_int(argv[i], v)) return usage("family takes integers");
            out(core_padglyph::family_of(static_cast<int>(v)));
        }
        return 0;
    }
    if (cmd == L"root")
    {
        if (argc != 3) return usage("root <steamclient path>");
        const std::wstring r = core_padglyph::glyph_root_of(argv[2]);
        out(r.empty() ? std::string{"none"} : core_image::narrow(r));
        return 0;
    }
    if (cmd != L"take") return usage("unknown command");
    std::wstring root, stage;
    std::vector<std::string> paths;
    for (int i = 2; i < argc; ++i)
    {
        const std::wstring a = argv[i];
        if (i + 1 >= argc) return usage("missing value after an option");
        const std::wstring v = argv[++i];
        if (a == L"--root") root = v;
        else if (a == L"--stage") stage = v;
        else if (a == L"--path") paths.push_back(core_image::narrow(v));
        else return usage("unknown option");
    }
    if (root.empty() || stage.empty() || paths.empty()) return usage("--root, --stage and --path are required");
    core_image::Stager stager{stage};
    for (const auto& p : paths)
    {
        core_image::Request req;
        req.root = root;
        req.name = p;
        req.absolute = true;
        req.max_bytes = core_padglyph::k_glyph_max_bytes;
        req.bounds.min_px = core_padglyph::k_glyph_min_px;
        req.bounds.max_px = core_padglyph::k_glyph_max_px;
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
