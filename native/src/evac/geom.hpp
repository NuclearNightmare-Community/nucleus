// Core story 57: the evac's pure geometry (evac.hpp has the contract), header-only and free of UE4SS, so core's DLL
// (evac.cpp) and its console test build (<Core>EvacTest.exe, evac_cli.cpp; native/test/evac.tests.ps1) run the same
// code.
//   nearest(pairs, at)   the pair whose computer is nearest to at (3D distance) within k_match (exactly k_match
//                        matches); the first of equal distances wins; -1 when none is within k_match.
//   start(landing, from) the helicopter's start: landing + u * k_back + (0, 0, k_up), u the horizontal unit vector from
//                        the landing to from; (1, 0, 0) when that horizontal distance is under 1 uu.
#pragma once

#include <cmath>
#include <cstddef>
#include <vector>

namespace core_native::evac::geom
{
    constexpr double k_match = 100.0; // a radio belongs to the nearest registered computer within this distance
    constexpr double k_back = 5000.0; // the start: this far from the Landing, horizontally, on the game's side
    constexpr double k_up = 25000.0;  // and this far above it (the stock spawn's offsets)
    constexpr double k_min_dir = 1.0; // a horizontal offset under this has no usable direction

    struct Vec
    {
        double x{}, y{}, z{};
    };
    struct Pair
    {
        Vec computer;
        Vec landing;
    };

    inline double dist(const Vec& a, const Vec& b)
    {
        return std::sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y) + (a.z - b.z) * (a.z - b.z));
    }

    // The index of the matched pair, or -1; *out_dist gets its distance when matched.
    inline long long nearest(const std::vector<Pair>& pairs, const Vec& at, double* out_dist = nullptr)
    {
        long long best = -1;
        double bd = 0;
        for (size_t i = 0; i < pairs.size(); ++i)
        {
            const double d = dist(pairs[i].computer, at);
            if (d <= k_match && (best < 0 || d < bd))
            {
                best = static_cast<long long>(i);
                bd = d;
            }
        }
        if (best >= 0 && out_dist) *out_dist = bd;
        return best;
    }

    inline Vec start(const Vec& landing, const Vec& from)
    {
        double ux = from.x - landing.x, uy = from.y - landing.y;
        const double len = std::sqrt(ux * ux + uy * uy);
        if (len < k_min_dir)
        {
            ux = 1.0;
            uy = 0.0;
        }
        else
        {
            ux /= len;
            uy /= len;
        }
        return {landing.x + ux * k_back, landing.y + uy * k_back, landing.z + k_up};
    }
} // namespace core_native::evac::geom
