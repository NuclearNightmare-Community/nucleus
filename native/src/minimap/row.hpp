// Core's HUD minimap row for map mods (game update V8.3.6 story 14): the pure validation of what a map mod registers
// (<Core>_MinimapRow). Header-only, no UE4SS, shared by core's DLL and the test exe (minimap_cli.cpp). Each check returns
// "" when fine, else the problem as one clause for "<Core>_MinimapRow: <problem>".
#pragma once

#include <cmath>
#include <cstddef>
#include <cstdint>
#include <format>
#include <string>
#include <string_view>

namespace core_native::minimap
{
    constexpr size_t k_max_path = 256;  // the longest level or picture path (journalmap.lua's M.LIMIT.picture)
    constexpr double k_max_coord = 1e9; // |coordinate| under this (journalmap.lua's M.LIMIT.coord)
    constexpr double k_min_size = 100;  // width and height at least this, in cm (journalmap.lua's M.LIMIT.minSize)

    namespace row_detail
    {
        inline bool pathChar(unsigned char c)
        {
            return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-';
        }
        // "/Game/Mods/<Mod>/" at the start: the length of that prefix, or 0.
        inline size_t modFolder(std::string_view s)
        {
            constexpr std::string_view k = "/Game/Mods/";
            if (s.substr(0, k.size()) != k) return 0;
            size_t i = k.size(), n = 0;
            while (i < s.size() && pathChar(static_cast<unsigned char>(s[i]))) ++i, ++n;
            if (n == 0 || i >= s.size() || s[i] != '/') return 0;
            return i + 1;
        }
        // A package path below the mod's folder: '/'-separated names of path characters, none empty, at least one.
        inline bool packageBelow(std::string_view pkg, size_t folder)
        {
            if (pkg.size() <= folder) return false;
            bool segment = false;
            for (size_t i = folder; i < pkg.size(); ++i)
            {
                const unsigned char c = static_cast<unsigned char>(pkg[i]);
                if (c == '/')
                {
                    if (!segment) return false;
                    segment = false;
                }
                else if (pathChar(c)) segment = true;
                else return false;
            }
            return segment;
        }
    } // namespace row_detail

    // The level: its package path /Game/Mods/<Mod>/<...> (no object suffix).
    inline std::string check_level(std::string_view level)
    {
        using namespace row_detail;
        if (level.empty()) return "level is empty";
        if (level.size() > k_max_path) return std::format("level is {} characters, cap {}", level.size(), k_max_path);
        const size_t folder = modFolder(level);
        if (!folder) return "level isn't a package path under /Game/Mods/<Mod>/";
        if (!packageBelow(level, folder)) return "level isn't a package path /Game/Mods/<Mod>/<package> (letters, digits, _ and - between single /)";
        return "";
    }

    // The picture: an object path /Game/Mods/<Mod>/<package>.<name> in the level's own mod folder.
    inline std::string check_picture(std::string_view picture, std::string_view level)
    {
        using namespace row_detail;
        if (picture.empty()) return "picture is empty";
        if (picture.size() > k_max_path) return std::format("picture is {} characters, cap {}", picture.size(), k_max_path);
        const size_t folder = modFolder(picture);
        const size_t levelFolder = modFolder(level);
        if (!folder) return "picture isn't an object path under /Game/Mods/<Mod>/";
        if (!levelFolder || picture.substr(0, folder) != level.substr(0, levelFolder)) return "picture isn't in the level's own folder /Game/Mods/<Mod>/";
        const size_t dot = picture.find('.');
        if (dot == std::string_view::npos || picture.find('.', dot + 1) != std::string_view::npos) return "picture isn't an object path /Game/<package>.<name>";
        if (!packageBelow(picture.substr(0, dot), folder)) return "picture's package isn't /Game/Mods/<Mod>/<package> (letters, digits, _ and - between single /)";
        const std::string_view name = picture.substr(dot + 1);
        if (name.empty()) return "picture's object name is empty";
        for (unsigned char c : name)
            if (!pathChar(c) || c == '-') return "picture's object name has a character other than letters, digits and _";
        return "";
    }

    // The world rectangle in cm: four finite numbers under 1e9, at least 1 m wide and high, min below max.
    inline std::string check_rect(double min_x, double min_y, double max_x, double max_y)
    {
        for (double v : {min_x, min_y, max_x, max_y})
            if (!std::isfinite(v) || std::fabs(v) >= k_max_coord) return "rectangle isn't four finite numbers under 1e9";
        if (max_x - min_x < k_min_size || max_y - min_y < k_min_size) return "rectangle isn't at least 1 m on each axis with min below max";
        return "";
    }
} // namespace core_native::minimap
