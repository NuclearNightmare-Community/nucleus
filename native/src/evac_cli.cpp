// <Core>EvacTest.exe (core story 57; native/test/evac.tests.ps1, never packaged): evac/geom.hpp, the geometry core's
// evac callbacks run, from a command line. Numbers are plain decimals.
//   start <lx> <ly> <lz> <fx> <fy> <fz> [<up> <back>]
//       the helicopter's start for Landing L and the game's spawn point F, with the Landing's own height and distance
//       (uu; both or neither; the stock 25000 and 5000 without): "start <x> <y> <z>" (%.3f each), or "badstart" when up
//       or back is outside geom::valid_up / valid_back
//   match <ax> <ay> <az> <cx1> <cy1> <cz1> [<cx2> <cy2> <cz2> ...]
//       the radio at A against computers C1, C2, ... (their Landings don't matter here): "match <index from 1> <distance>"
//       (%.3f) or "nomatch"
// Exit 0 when the arguments were usable, 2 otherwise ("usage: <why>").
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>

#include "evac/geom.hpp"

namespace
{
    using namespace core_native::evac;

    int usage(const char* why)
    {
        std::printf("usage: %s\n", why);
        return 2;
    }

    bool num(const char* s, double& v)
    {
        char* end = nullptr;
        v = std::strtod(s, &end);
        return end && end != s && *end == '\0' && std::isfinite(v);
    }
} // namespace

int main(int argc, char** argv)
{
    if (argc < 2) return usage("start <lx> <ly> <lz> <fx> <fy> <fz> [<up> <back>] | match <ax> <ay> <az> <cx> <cy> <cz> [...]");
    const std::string cmd = argv[1];
    std::vector<double> v;
    for (int i = 2; i < argc; ++i)
    {
        double d{};
        if (!num(argv[i], d)) return usage("every argument after the command must be a finite number");
        v.push_back(d);
    }
    if (cmd == "start")
    {
        if (v.size() != 6 && v.size() != 8) return usage("start takes 6 numbers, or 8 with the Landing's height and distance");
        double up = geom::k_up, back = geom::k_back;
        if (v.size() == 8)
        {
            up = v[6];
            back = v[7];
            if (!geom::valid_up(up) || !geom::valid_back(back))
            {
                std::printf("badstart\n");
                return 0;
            }
        }
        const geom::Vec s = geom::start({v[0], v[1], v[2]}, {v[3], v[4], v[5]}, up, back);
        std::printf("start %.3f %.3f %.3f\n", s.x, s.y, s.z);
        return 0;
    }
    if (cmd == "match")
    {
        if (v.size() < 6 || v.size() % 3 != 0) return usage("match takes the radio and at least one computer (3 numbers each)");
        std::vector<geom::Pair> pairs;
        for (size_t i = 3; i + 2 < v.size(); i += 3) pairs.push_back({{v[i], v[i + 1], v[i + 2]}, {}});
        double d{};
        const long long i = geom::nearest(pairs, {v[0], v[1], v[2]}, &d);
        if (i < 0) std::printf("nomatch\n");
        else std::printf("match %lld %.3f\n", i + 1, d);
        return 0;
    }
    return usage("unknown command (start, match)");
}
