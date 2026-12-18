// Pausing mods in core's DLL (Mod Manager v2 story 11; api-contract.md "C++ natives", README "Pausing mods"): DISABLE
// MODS and ENABLE MODS stage one switch plan each (stage/pause.hpp builds it; story 3's helper applies it after the game
// exits), and the pause's status. Names come from CORE_NAME. None of the natives touches a UObject, so any thread may
// call them.
//   <Core>_PauseStage(name, ...)  1-256 mod names -> "<n>" (mods paused at the next restart) | nil, reason
//   <Core>_PauseEnable()          -> "<n>", "<missing>" | nil, reason
//   <Core>_PauseSwitch(name, on)  one mod name, a boolean -> "<n>" (operations staged) | nil, reason (story 68: one mod off
//                                    or on at the next restart, apart from the global pause)
//   <Core>_PauseStatus()          -> paused ("true" | "false"), count, mods (names joined by ","), staged
//                                    ("none" | "pause" | "enable" | "mod" | "other")
#pragma once

#include <string>

#include "core_shared.hpp"

namespace core_native::pause
{
    extern const std::string g_fn_stage;  // <Core>_PauseStage
    extern const std::string g_fn_enable; // <Core>_PauseEnable
    extern const std::string g_fn_status; // <Core>_PauseStatus
    extern const std::string g_fn_switch; // <Core>_PauseSwitch (story 68)

    int l_stage(const Lua& lua);
    int l_enable(const Lua& lua);
    int l_status(const Lua& lua);
    int l_switch(const Lua& lua);
} // namespace core_native::pause
