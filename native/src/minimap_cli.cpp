// <Core>MinimapTest.exe (game update V8.3.6 story 14; native/test/minimap.tests.ps1, never packaged): the minimap
// lookup's signature scan (minimap/scan.hpp) and the registration's checks (minimap/row.hpp), from a command line.
//   scan <exe>
//       reads the PE file's .text from disk and scans it: "ok lookup=0x<VA> table=0x<VA> end=0x<VA> rows=<n> outer=0x<VA>"
//       (VAs at the header's ImageBase) or "fail matches=<n> <why>"
//   level <text>              "ok" or "bad <problem>"
//   picture <text> <level>    "ok" or "bad <problem>"
//   unload <inflight> <releaseAfterMs>   (story 77) the shutdown's wait with <inflight> calls inside the hook, released after
//       <releaseAfterMs> sleeps (-1 never): "free" or "leak remaining=<n> <error line>"
//   rect <minX> <minY> <maxX> <maxY>    "ok" or "bad <problem>" (nan and inf are read as such)
// Exit 0 when the arguments were usable, 2 otherwise ("usage: <why>"), 3 when the exe can't be read.
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "minimap/row.hpp"
#include "minimap/scan.hpp"
#include "minimap/unload.hpp"

namespace
{
    using namespace core_native::minimap;

    int usage(const char* why)
    {
        std::printf("usage: %s\n", why);
        return 2;
    }

    bool read_at(std::FILE* f, uint64_t pos, void* out, size_t n)
    {
        return _fseeki64(f, static_cast<long long>(pos), SEEK_SET) == 0 && std::fread(out, 1, n, f) == n;
    }

    int do_scan(const char* path)
    {
        std::FILE* f = nullptr;
        if (fopen_s(&f, path, "rb") != 0 || !f)
        {
            std::printf("unreadable %s\n", path);
            return 3;
        }
        struct Close
        {
            std::FILE* f;
            ~Close() { std::fclose(f); }
        } close{f};
        // Just enough PE: DOS header -> NT headers -> sections (64-bit images only).
        unsigned char dos[64];
        if (!read_at(f, 0, dos, sizeof dos) || dos[0] != 'M' || dos[1] != 'Z')
        {
            std::printf("unreadable not a PE file\n");
            return 3;
        }
        uint32_t lfanew;
        std::memcpy(&lfanew, dos + 0x3C, 4);
        unsigned char nt[24 + 240];
        if (!read_at(f, lfanew, nt, sizeof nt) || std::memcmp(nt, "PE\0\0", 4) != 0)
        {
            std::printf("unreadable no NT headers\n");
            return 3;
        }
        uint16_t sections, optSize, magic;
        std::memcpy(&sections, nt + 6, 2);
        std::memcpy(&optSize, nt + 20, 2);
        std::memcpy(&magic, nt + 24, 2);
        uint64_t imageBase;
        std::memcpy(&imageBase, nt + 24 + 24, 8);
        if (magic != 0x20B)
        {
            std::printf("unreadable not a 64-bit PE\n");
            return 3;
        }
        for (uint16_t i = 0; i < sections && i < 96; ++i)
        {
            unsigned char sh[40];
            if (!read_at(f, static_cast<uint64_t>(lfanew) + 24 + optSize + static_cast<uint64_t>(i) * 40, sh, sizeof sh)) break;
            if (std::memcmp(sh, ".text\0\0\0", 8) != 0) continue;
            uint32_t vsize, va, rawSize, rawPtr;
            std::memcpy(&vsize, sh + 8, 4);
            std::memcpy(&va, sh + 12, 4);
            std::memcpy(&rawSize, sh + 16, 4);
            std::memcpy(&rawPtr, sh + 20, 4);
            const uint32_t n = vsize < rawSize ? vsize : rawSize;
            std::vector<uint8_t> text(n);
            if (!read_at(f, rawPtr, text.data(), n))
            {
                std::printf("unreadable .text\n");
                return 3;
            }
            const ScanResult r = scan(text.data(), text.size(), va);
            if (!r.ok)
            {
                std::printf("fail matches=%u %s\n", r.matches, r.why.c_str());
                return 0;
            }
            std::printf("ok lookup=0x%llX table=0x%llX end=0x%llX rows=%u outer=0x%llX\n", static_cast<unsigned long long>(imageBase + r.fn_rva),
                        static_cast<unsigned long long>(imageBase + r.table_rva), static_cast<unsigned long long>(imageBase + r.table_end_rva), r.rows,
                        static_cast<unsigned long long>(imageBase + r.outer_rva));
            return 0;
        }
        std::printf("unreadable no .text section\n");
        return 3;
    }

    bool num(const char* s, double& v)
    {
        char* end = nullptr;
        v = std::strtod(s, &end);
        return end && end != s && *end == '\0';
    }

    int do_unload(const char* inflight, const char* releaseAfter)
    {
        double n = 0, rel = 0;
        if (!num(inflight, n) || !num(releaseAfter, rel) || !(n >= 0 && n <= 1e6) || !(rel >= -1 && rel <= 1e6)) return usage("unload takes <inflight> <releaseAfterMs>");
        std::atomic<int> g{static_cast<int>(n)};
        int sleeps = 0;
        const auto w = wait_inflight(g, 500, [&] {
            ++sleeps;
            if (rel >= 0 && sleeps >= static_cast<int>(rel)) g.store(0);
        });
        if (w.free_detour) std::printf("free sleeps=%d\n", sleeps);
        else std::printf("leak remaining=%d sleeps=%d %s\n", w.remaining, sleeps, w.error.c_str());
        return 0;
    }

    int report(const std::string& why)
    {
        if (why.empty()) std::printf("ok\n");
        else std::printf("bad %s\n", why.c_str());
        return 0;
    }
} // namespace

int main(int argc, char** argv)
{
    if (argc < 2) return usage("scan <exe> | level <text> | picture <text> <level> | unload <inflight> <releaseAfterMs> | rect <minX> <minY> <maxX> <maxY>");
    const std::string cmd = argv[1];
    if (cmd == "scan")
    {
        if (argc != 3) return usage("scan takes one path");
        return do_scan(argv[2]);
    }
    if (cmd == "unload")
    {
        if (argc != 4) return usage("unload takes <inflight> <releaseAfterMs>");
        return do_unload(argv[2], argv[3]);
    }
    if (cmd == "level")
    {
        if (argc != 3) return usage("level takes one text");
        return report(check_level(argv[2]));
    }
    if (cmd == "picture")
    {
        if (argc != 4) return usage("picture takes the picture and the level");
        return report(check_picture(argv[2], argv[3]));
    }
    if (cmd == "rect")
    {
        double v[4];
        if (argc != 6 || !num(argv[2], v[0]) || !num(argv[3], v[1]) || !num(argv[4], v[2]) || !num(argv[5], v[3])) return usage("rect takes four numbers");
        return report(check_rect(v[0], v[1], v[2], v[3]));
    }
    return usage("unknown command (scan, level, picture, rect)");
}
