// Read-only folder listing of the game's Saved logs and crashes, and the Saved/Desktop paths (core story 67; Mod Manager
// v2 story 15's problem report; api-contract.md "C++ natives"). Names come from CORE_NAME. Neither native touches a UObject,
// so any thread may call them. Lua never gives a path; the helpers are in listdir/dir.hpp.
//   <Core>_ListDir(kind [, sub])  kind "saved-logs" | "saved-crashes"; sub one name from a listing of the same kind (a folder,
//                                 one level in) -> a string, one "name\tdir|file\tsize\tmtime\n" row per entry (at most 64,
//                                 newest first; a malformed kind or sub is a Lua error), or nil, reason ("saved folder unknown" | "sub not in listing" |
//                                 "sub is not a folder" | "folder is a link" | "cannot read folder")
//   <Core>_Path(kind)             kind "saved" | "saved-logs" | "saved-crashes" | "desktop" -> an absolute path (UTF-8), or
//                                 nil, "saved folder unknown" | "desktop unknown"
#pragma once

#include <string>

#include "core_shared.hpp"

namespace core_native::listdir
{
    extern const std::string g_fn_list; // <Core>_ListDir
    extern const std::string g_fn_path; // <Core>_Path

    int l_list(const Lua& lua);
    int l_path(const Lua& lua);
} // namespace core_native::listdir
