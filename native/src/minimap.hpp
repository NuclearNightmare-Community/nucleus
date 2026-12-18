// Game update V8.3.6 story 14: a HUD minimap row for map mods. The game's minimap lookup (V8.3.6 Shipping exe 0x1450e78c0)
// matches the world's outermost package name against a hard-coded 5-row table (0x149a260e0, stride 0x38) and returns null
// for any other map, so a map mod gets no field minimap (InitializeFieldMapView false, the five Field* members null,
// IsJournalMinimapVisible false). Core's native part finds the lookup by signature (minimap/scan.hpp: the function's own
// code, with the table and its helper read from its operands), detours it, and answers with a row of its own for the one
// level a map mod registered: same layout, wide strings owned here. V8.3.8 (story 2) inlined one caller of the lookup, so the
// registered row is also lent to the table's TutorialMap row while it is registered (put back by clear, a world change and
// shutdown); no other stock row is written.
//
// Native (registered into every Lua state; core's map service is the only caller; game thread only):
//   <Core>_MinimapRow(level, picture, minX, minY, maxX, maxY [, flag]) -> installed
//       level    the map's package path /Game/Mods/<Mod>/<package> (the world's package; no object suffix)
//       picture  the minimap picture's object path /Game/Mods/<Mod>/<package>.<name>, in the level's own mod folder
//       min/max  the world rectangle the picture covers, in cm (finite, under 1e9, at least 1 m on each axis)
//       flag     the row's flag byte, 0 or 1 (default 1: four of the five stock rows; story 14 settled it in game)
//     One row at a time: a call replaces the previous one. Everything is checked before anything is stored; a refusal
//     raises "<Core>_MinimapRow: <problem>" and changes nothing. Returns true when the lookup is hooked (or will be at the
//     next tick), false when it isn't (the pattern didn't match: the game stays stock, one log line at start).
//   <Core>_MinimapClear() -> cleared    drops the row (true if there was one); the hook then returns the game's answer.
//   <Core>_MinimapStatus() -> text      "hook=<state> row=<level|none> hits=<n> ..." for the logs and the scenarios.
//
// Boundary (AGENTS.md "C++ mods" and "Nucleus (core)"): the row never comes from the network (Lua passes values it read
// from the level's own Map marker, validated again here); the hook calls the game's own function first and returns a
// non-null answer untouched (every stock map), and only for a null answer, with a row registered, compares the world's
// package with the registered level; every raw read is under SEH, every C++ exception is caught, the hook never throws
// into the game; the detour is removed in the destructor and the hook waited out (hot reload unloads this code).
#pragma once

#include <string>

#include "core_shared.hpp"

namespace core_native::minimap
{
    extern const std::string g_fn_row;    // <Core>_MinimapRow
    extern const std::string g_fn_clear;  // <Core>_MinimapClear
    extern const std::string g_fn_status; // <Core>_MinimapStatus

    int l_row(const Lua& lua);
    int l_clear(const Lua& lua);
    int l_status(const Lua& lua);

    // Scans the game's code for the lookup (once; unreal init). Logs the result either way. Never throws.
    void init();
    // Engine tick pre-callback: installs the detour on the first tick (the game thread, so it can't be inside the
    // lookup); after that one atomic load. Catches everything.
    void tick_pre(RC::Unreal::Hook::TCallbackIterationData<void>&, RC::Unreal::UEngine*, float, bool);
    // Drops the row, removes the detour and waits for a call inside the hook (the DLL unloading). Never throws.
    void shutdown();
} // namespace core_native::minimap
