// <Core>ListDirTest.exe (core story 67; native/test/listdir.tests.ps1, never packaged): listdir/dir.hpp from a command line,
// without the game.
//   sub <name> [<name> ...]                   one line per name: "ok" or "bad" (is_sub_name)
//   kind <list|path> <text> [<text> ...]      one line per text: the kind's name or "bad"
//   saved <localappdata> <command line>       the Saved folder derived, or "none"
//   list <folder>                             "<n> entries" then one "name|dir|size|mtime" line per entry (the native's rows)
//   kindlist <saved> <logs|crashes> [<sub>]   list_kind: the rows as above, or "error <why>"
//   desktop                                   the Desktop folder
// Exit 0 when the arguments were usable, 2 otherwise ("usage: <why>").
#include <cstdio>
#include <string>
#include <vector>

#include "listdir/dir.hpp"

namespace
{
    using namespace core_listdir;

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
    void rows(const std::vector<Entry>& v)
    {
        out(std::to_string(v.size()) + " entries");
        for (const auto& e : v) out(e.name + "|" + (e.is_dir ? "dir" : "file") + "|" + std::to_string(e.size) + "|" + std::to_string(e.mtime));
    }
} // namespace

int wmain(int argc, wchar_t** argv)
{
    if (argc < 2) return usage("sub | kind | saved | list | kindlist | desktop");
    const std::wstring cmd = argv[1];
    if (cmd == L"sub")
    {
        for (int i = 2; i < argc; ++i) out(is_sub_name(to_utf8(argv[i])) ? "ok" : "bad");
        return 0;
    }
    if (cmd == L"kind")
    {
        if (argc < 4) return usage("kind <list|path> <text>...");
        const bool list_kind = std::wstring(argv[2]) == L"list";
        for (int i = 3; i < argc; ++i)
        {
            const std::string t = to_utf8(argv[i]);
            Kind k;
            int p;
            if (list_kind) out(parse_list_kind(t, k) ? (k == Kind::SavedLogs ? "saved-logs" : "saved-crashes") : "bad");
            else out(parse_path_kind(t, p) ? "path " + std::to_string(p) : "bad");
        }
        return 0;
    }
    if (cmd == L"saved")
    {
        if (argc != 4) return usage("saved <localappdata> <command line>");
        const std::wstring s = saved_from(argv[3], argv[2]);
        out(s.empty() ? "none" : to_utf8(s));
        return 0;
    }
    if (cmd == L"list")
    {
        if (argc != 3) return usage("list <folder>");
        std::vector<Entry> v;
        std::string why;
        if (!list(argv[2], v, why)) return out("error " + why), 0;
        rows(v);
        return 0;
    }
    if (cmd == L"kindlist")
    {
        if (argc < 4 || argc > 5) return usage("kindlist <saved> <logs|crashes> [<sub>]");
        const Kind k = std::wstring(argv[3]) == L"logs" ? Kind::SavedLogs : Kind::SavedCrashes;
        const std::string sub = argc == 5 ? to_utf8(argv[4]) : std::string{};
        std::vector<Entry> v;
        std::string why;
        if (!list_kind(argv[2], k, argc == 5 ? &sub : nullptr, v, why)) return out("error " + why), 0;
        rows(v);
        return 0;
    }
    if (cmd == L"desktop")
    {
        out(to_utf8(desktop_dir()));
        return 0;
    }
    return usage("unknown command");
}
