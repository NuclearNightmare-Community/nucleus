// Images from files in core's DLL (core story 50, CAP-15; api-contract.md "C++ natives"). One native, registered into
// every Lua state; it touches no UObject, so any thread may call it:
//   <Core>_ImageFile(where, name, maxBytes, minPx, maxPx) -> true, stagedPath, width, height | nil, reason
//     where: a mod folder name ([A-Za-z0-9_-]{1,64}: the file is ue4ss/Mods/<where>/<name>) or ":cache" (the file is
//     ue4ss/<Core>Data/downloads/<name>.png, name 64 hex digits). maxBytes an integer 1..2097152, minPx and maxPx
//     integers 1..2048 with minPx <= maxPx. Wrong types or ranges raise "<Core>_ImageFile: ..."; every file outcome
//     (path rule, links, size, PNG check, staging) is nil, reason (image/file.hpp, image/png.hpp).
//     The checked canonical copy is ue4ss/<Core>Data/images/<sha256>.png, the only file the engine is given.
// Folders come from main.dll's own path (Mods/<Core>/dlls/main.dll), never from Lua.
#pragma once

#include <string>

#include "core_shared.hpp"

namespace core_image
{
    class Stager;
}

namespace core_native::image
{
    extern const std::string g_fn_file; // <Core>_ImageFile

    int l_file(const Lua& lua);
    // Core story 58: this process's one staging folder (ue4ss\<Core>Data\images), shared with <Core>_PadGlyph; nullptr
    // when core's data folder is unknown (the DLL isn't at Mods\<Core>\dlls\main.dll).
    core_image::Stager* shared_stager();
} // namespace core_native::image
