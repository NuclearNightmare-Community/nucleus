// The map guard (map service story 29): a map cooked on older marker classes closes the game while its level loads, so
// core's map scan (lua/pkg/map/mods.lua) refuses such a map and hands its level here; a LoadMap pre-callback then stops
// the engine from loading it, whatever travels there through LoadMap (a hosted map, OpenLevel, joining a host; a seamless travel doesn't call it,
// and the game uses none). LoadMap returns false,
// the old world stays, and the engine reports a failed travel.
//
// Natives (core's own, registered into every Lua state; only core's main.lua calls them):
//   <Core>_MapGuard(levels)  replaces the guarded list: a table of at most 64 strings, each at most 200 bytes, a package
//                            path "/Game/Mods/<folder>/..." of A-Z a-z 0-9 _ - segments. Anything else, or a call off
//                            the game thread, is a Lua error and the list stays as it was. {} clears it.
//   <Core>_MapGuardTake()    the level stopped last (then forgotten), or nil. Game thread.
//
// Boundary (AGENTS.md "Nucleus (core)"): the URL is compared, never used; its characters are copied under SEH; with no
// level guarded the callback returns after one atomic load; a fault inside it loads the level as before and is logged
// once.
#pragma once

#include <Unreal/FURL.hpp>

#include "core_shared.hpp"

namespace RC::Unreal
{
    class UEngine;
    struct FWorldContext;
    class UPendingNetGame;
}

namespace core_native::mapguard
{
    extern const std::string g_fn_set;  // <Core>_MapGuard
    extern const std::string g_fn_take; // <Core>_MapGuardTake

    int l_set(const Lua& lua);
    int l_take(const Lua& lua);

    // The LoadMap pre-callback (registered once, not read-only: it may prevent the original). Catches everything.
    void load_map_pre(RC::Unreal::Hook::TCallbackIterationData<bool>& data, RC::Unreal::UEngine* engine, RC::Unreal::FWorldContext& context,
                      RC::Unreal::FURL url, RC::Unreal::UPendingNetGame* pending, RC::Unreal::FString& error);

    // Drops the list and the pending refusal (the DLL unloading). Never throws.
    void clear();
} // namespace core_native::mapguard
