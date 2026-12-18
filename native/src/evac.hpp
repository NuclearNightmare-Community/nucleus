// Core story 57: the evac helicopter arrives over its landing point (README "Map service", docs/custom-maps.md "The evac
// helicopter"). When a computer (BP_Radio_C) calls the evac, its HeliEventALL multicast spawns the showcase helicopter
// (BP_West_Heli_UH60A_Showcase_C) 50 m in front of the calling player and 250 m up and flies it to the radio's
// HelicopterLocation, which isn't replicated (a client's stays (0,0,0)). On a kit level, core's map service tells this
// part which computer belongs to which Landing marker, and two ProcessLocalScriptFunction pre-callbacks (read-only:
// they never prevent the original) make the game's own code use the Landing on every machine:
//   - BP_Radio_C:HeliEventALL, before its body runs: the radio's HelicopterLocation = the Landing of the nearest
//     registered computer within 100 uu of the radio (the host spawns each radio at its marker's transform), and an arm
//     {Landing, frame}. No match: the game's own behaviour.
//   - BP_West_Heli_UH60A_Showcase_C:ReceiveBeginPlay, armed in the same game frame (the radio spawns it inside the
//     multicast's body): the helicopter moves to L + u * back + (0, 0, up) (5000 and 25000 uu unless the Landing marker sets its own, story 26), u the horizontal unit vector from the
//     Landing L to where the game spawned it ((1, 0, 0) when that is under 1 uu), through K2_SetActorLocation (no sweep,
//     teleport), before its first tick or render; its rotation stays the game's. One "OK EVAC heli" line, then disarmed.
//     Any other copy (lobby, menu, the win camera's) is never armed; a stale arm is dropped silently.
//
// Native (registered into every Lua state; core-internal: only core's map service calls it):
//   <Core>_MapEvac(x1, y1, z1, lx1, ly1, lz1, up1, back1, ...) -> n | nil, reason
//       Pairs of (computer location, its Landing's location, the start's height and horizontal distance from the Landing
//       in uu): plain numbers, never object references. Game thread only. Validates the count (a multiple of 8, at
//       most 64 pairs), up in 1000..100000 and back in 0..100000 (evac/geom.hpp), each argument's type (a Lua number), finiteness
//       and range (|v| <= 1e7) before anything else. No arguments clears the table (-> 0). Otherwise the two functions,
//       the radio's HelicopterLocation (a Vector struct property) and Actor's K2_GetActorLocation / K2_SetActorLocation
//       are resolved with StaticFindObject (hits only) and type-checked; a missing one is nil, "<path> is not loaded"
//       and a wrong type nil, "<what> <why>", with the table cleared (the game's behaviour unchanged).
//
// Boundary (AGENTS.md "Nucleus (core)"): paths are fixed here, never taken from Lua; the callbacks return after one
// atomic load while no pair is registered (stock maps), and off the game thread; a matched call re-checks the
// function's weak pointer and the object's class before any write; every engine read and write runs under SEH, and
// everything inside try/catch; a fault is logged once and the game's function runs as it would.
#pragma once

#include <cstddef>
#include <string>

#include "core_shared.hpp"

namespace core_native::evac
{
    extern const std::string g_fn_map_evac; // <Core>_MapEvac

    int l_map_evac(const Lua& lua);

    // The ProcessLocalScriptFunction pre-callback (registered once, read-only). Catches everything.
    void plsf_pre(RC::Unreal::Hook::TCallbackIterationData<void>& data, RC::Unreal::UObject* context, RC::Unreal::FFrame& stack, void* result);
    // Engine tick pre-callback (every tick, read-only): the frame counter the arm is matched against. Catches everything.
    void tick_pre(RC::Unreal::Hook::TCallbackIterationData<void>&, RC::Unreal::UEngine*, float, bool);

    // Drops every pair and the arm (core's Lua stopping, the DLL unloading); returns how many pairs. Never throws.
    size_t clear();
} // namespace core_native::evac
