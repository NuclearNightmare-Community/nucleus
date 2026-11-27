// UI design system story 10: <Core>_MenuStyle, the writer of core's own CommonUI style classes (core-internal: only core's
// Lua state calls it, from ui/game/look.lua; no dependent has a reason to). Registered into every Lua state like the other
// natives; game thread only.
//   <Core>_MenuStyle(target, source, spec) -> true
//     target  exactly one of core's 15 generated class paths under /Game/Mods/<Core>/UI/MenuButton/ (CoreGen): per slot F
//             (Primary, Secondary, Tab) BP_<Core>MenuStyle_F and BP_<Core>MenuStyle_F_Focus (UCommonButtonStyle) and
//             BP_<Core>MenuText_F_{Normal,Active,Disabled} (UCommonTextStyle), each "<package>.<name>_C". Never a game
//             class: the game's default objects are never written. It must be loaded (core's Lua loads it first).
//     source  the path of a loaded class of the same kind (a UCommonButtonStyle subclass for a style target, a
//             UCommonTextStyle subclass for a text target; never the abstract base itself) that isn't one of core's (no class under /Game/Mods/<Core>/):
//             the game's style class the slot mirrors.
//     spec    a style target: { normal, hover, pressed, disabled, selected, selectedHover, selectedPressed } (all seven),
//             each { face = {r,g,b,a}, outline = {r,g,b,a}, width = n }; a text target: { color = {r,g,b,a} }. A colour is
//             four numbers in 0..1 (keys 1..4), a width a number in 0..8; no other key.
//   A style target gets every UCommonButtonStyle property of the source's default object except the eight brushes, the
//   five text-style references and bSingleMaterial (CoreGen's false stays) (so padding, min and max sizes and sounds),
//   then per state its brush's
//   tint (face), outline colour and width from spec, its ImageSize and Margin from the source's brush (the draw type,
//   RoundedBox with radius 0, and the text-style references are CoreGen's baked defaults). A text target gets every
//   UCommonTextStyle property of the source's default object, then Color from spec.color and bUsesDropShadow false.
//   Copies go through the engine's own properties (FProperty::CopyCompleteValue). Everything is validated before
//   anything is written; a refusal raises "<Core>_MenuStyle: <problem>" and writes nothing. Engine memory is touched
//   under SEH (a fault raises an internal error, logged).
#pragma once

#include <string>

#include "core_shared.hpp"

namespace core_native::menustyle
{
    extern const std::string g_fn; // <Core>_MenuStyle

    int l_menu_style(const Lua& lua);
} // namespace core_native::menustyle
