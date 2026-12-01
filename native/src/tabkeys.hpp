// Core story 55 (Spec Change Log 2026-11-23): LB/RB and Q/E for a keyed tab bar on a game screen (createServer). A
// Slate input preprocessor in core's DLL: the game runs CommonUI, whose UCommonInputSubsystem already registers an
// IInputProcessor (FCommonInputPreprocessor) with FSlateApplication. FSlateApplication itself isn't reachable from a
// UE4SS mod in the shipping game (no exported symbols), so core takes that registered preprocessor and gives its object
// a copy of its own vtable in which HandleKeyDownEvent is core's: core's function counts the key (a first press of Q,
// E, Gamepad_LeftShoulder or Gamepad_RightShoulder; core story 59: Y, X, Gamepad_FaceButton_Top or
// Gamepad_FaceButton_Left too; UI design system story 3: Escape or Gamepad_FaceButton_Right; repeats are not counted) and then calls the original, whose answer
// it returns unchanged. Nothing is consumed and no other slot changes. The object's own vtable is put back when the DLL
// unloads (hot reload), when the object still carries core's copy.
//
// Natives (registered into every Lua state; tabs.lua is the only caller):
//   <Core>_TabKeysArm(handle) -> "armed" | "already" | nil, reason
//       handle: a <Core>_Ref handle of the local player's CommonInputSubsystem. Game thread only. Validates the handle
//       (an integer 1..2^53-1, a live object, of class CommonInputSubsystem), then the preprocessor under SEH guards:
//       the TSharedPtr at the subsystem's CommonInputPreprocessor member (0x48 in UE 5.6, from the header and the
//       dumped offsets: OnInputMethodChanged at 0x68 = 0x30 base + 0x18 event + 0x10 TSharedPtr + 0x10 ticker handle),
//       its vtable inside the game's image, and its GetDebugName() returning "CommonInput". Any mismatch is nil, reason
//       and nothing is changed (a game patch that moves the member makes the keys stay in-window only).
//   <Core>_TabKeysCount() -> prev, next, armed, seen, y, x, back, del, shiftdel, ctrlf, f2, f1 (twelve strings: two counts,
//       "true" | "false", four counts, and (UI design system story 32, core 0.53.0, appended last) the first presses of Delete with
//       Shift up, Delete with Shift down, F with Control down, F2 and F1; the keyboard's X and Y keys are no longer counted as y and
//       x: only Gamepad_FaceButton_Top and Gamepad_FaceButton_Left are; the modifiers come from the event's FModifierKeysState at
//       offset 8, a uint16 of bit flags: 0x3 Shift, 0xC Control)
//       the total first presses seen since the DLL loaded (prev: Q or LB; next: E or RB), whether it is armed, how
//       many first presses of any key the preprocessor saw (repeats aren't counted; a diagnostic: it runs), and (core
//       story 59, appended so the first four stay as they were) the first presses of Y or Gamepad_FaceButton_Top and
//       of X or Gamepad_FaceButton_Left, and (UI design system story 3, appended after them) the first presses of Escape or
//       Gamepad_FaceButton_Right (a game screen hint bar's BACK). Each Lua state keeps its own last totals (no reset, so dependents never take
//       each other's presses). Touches no UObject: any thread.
// Lua decides what a press does (a keyed bar on an open createServer, no text box typing, no Settings overlay, no
// core window over it; core story 59: Y resets the focused marker row, X opens a reset bar's confirm): the preprocessor
// only counts.
#pragma once

#include <string>

#include "core_shared.hpp"

namespace core_native::tabkeys
{
    extern const std::string g_fn_arm;   // <Core>_TabKeysArm
    extern const std::string g_fn_count; // <Core>_TabKeysCount

    int l_arm(const Lua& lua);
    int l_count(const Lua& lua);
    // The DLL unloads: the preprocessor's own vtable back (when it still carries core's). Never throws.
    void disarm();
} // namespace core_native::tabkeys
