// Core story 58: Steam Input glyphs for the connected pad (api-contract.md "C++ natives"). Two natives, registered into
// every Lua state; both game thread only (they call Steam), and before the first engine tick they answer nil, reason
// without starting anything:
//   <Core>_PadGlyph(key) -> true, stagedPath, width, height, family | nil, reason
//     key: one of a b x y lb rb dpad (anything else raises "<Core>_PadGlyph: argument 1 (key) must be one of a b x y lb rb
//     dpad, got ..."; UE4SS hands the native a string up to its first NUL, so "a\0x" reads as "a"). The first connected pad's glyph for that key: the key's EXboxOrigin (dpad = DPad_North), Steam's
//     action origin for it on that pad, Steam's PNG path for the origin (medium size, light style). The path is checked
//     like a file from an untrusted source (core_image::take's absolute variant: absolute, .png, under
//     <Steam root>\controller_base\images\api\ lexically and by its final path, where Steam root is the folder of the
//     loaded steamclient64.dll; then links, 262144 bytes, the strict PNG check at 1..256 px) and staged as a canonical
//     copy in ue4ss\<Core>Data\images (image.cpp's one Stager): the staged path is what Lua imports. Answers are cached
//     per (pad handle, key), failures too.
//   <Core>_PadFamily() -> family | nil, reason
//     The first connected pad's family: xbox, playstation, switch, steamdeck, steam or generic (steam_input.hpp).
// Reasons: "no controller" (one INFO line per session), "steam input unavailable: <cause>" (steam_api64.dll not loaded,
// an export missing, SteamAPI_SteamInput_v006() null, Init false, a fault: one WARN per cause per session), "steam input
// not started (before the first engine tick)", and for PadGlyph a path or file problem (one WARN per key per session).
// Steam Input starts lazily on the first call (Lua calls only while CommonInput reports a gamepad): Init(true) once per
// process; RunFrame at most once per 100 ms, from these natives only. shutdown() (the destructor) calls Shutdown only if
// core called Init.
#pragma once

#include <string>

#include "core_shared.hpp"

namespace core_native::padglyph
{
    extern const std::string g_fn_glyph;  // <Core>_PadGlyph
    extern const std::string g_fn_family; // <Core>_PadFamily

    int l_glyph(const Lua& lua);
    int l_family(const Lua& lua);
    // The DLL unloads: Shutdown if core started Steam Input. Never throws.
    void shutdown();
} // namespace core_native::padglyph
