# Core's key-hint glyphs (Kenney Input Prompts)

The PNGs here are a subset of **Kenney's Input Prompts**, the key-hint glyphs core's `core.ui.hints` bar draws: the fourteen of core story 55 and, since UI design system story 49, Kenney's whole keyboard set (the plain, non-outline keys) so any mod's hint item can name any key (`item.kb`). They are not our own art: they are Kenney's, released under **CC0 1.0** (public domain dedication), so shipping them is allowed. Kenney's own licence file is kept next to them, unchanged, as `License.txt`.

| What | Value |
|---|---|
| Source | https://kenney.nl/assets/input-prompts |
| Version | 1.5A (`License.txt`: "Input Prompts (1.5A)") |
| Archive | `kenney_input-prompts_1.5.zip`, SHA-256 `ac2fcf599080b0f3ba2d174c9474db6df1a0e96ff0662580e2da79a122ab78a1` (5,070,075 bytes) |
| Retrieved | 2026-11-23, from the page's download link |
| Licence | Creative Commons Zero, CC0 1.0 (http://creativecommons.org/publicdomain/zero/1.0/) |
| Credit (optional) | Kenney (www.kenney.nl) |

Only these files were taken from the archive, unchanged (the `Double` folders: 128x128, white and dark shapes, drawn untinted):

| File | From the archive | Shown for |
|---|---|---|
| `xbox_button_a.png` | `Xbox Series/Double/xbox_button_a.png` | `a` on a pad |
| `xbox_button_b.png` | `Xbox Series/Double/xbox_button_b.png` | B BACK on a pad |
| `xbox_button_x.png` | `Xbox Series/Double/xbox_button_x.png` | `x` on a pad |
| `xbox_button_y.png` | `Xbox Series/Double/xbox_button_y.png` | `y` on a pad |
| `xbox_lb.png` | `Xbox Series/Double/xbox_lb.png` | `lb` (and `lbrb`'s first) on a pad |
| `xbox_rb.png` | `Xbox Series/Double/xbox_rb.png` | `rb` (and `lbrb`'s second) on a pad |
| `xbox_dpad.png` | `Xbox Series/Double/xbox_dpad.png` | `dpad` on a pad |
| `keyboard_enter.png` | `Keyboard & Mouse/Double/keyboard_enter.png` | `a` on the keyboard (core's Accept) |
| `keyboard_escape.png` | `Keyboard & Mouse/Double/keyboard_escape.png` | B BACK on the keyboard |
| `keyboard_x.png` | `Keyboard & Mouse/Double/keyboard_x.png` | `x` on the keyboard |
| `keyboard_y.png` | `Keyboard & Mouse/Double/keyboard_y.png` | `y` on the keyboard |
| `keyboard_q.png` | `Keyboard & Mouse/Double/keyboard_q.png` | `lb` (and `lbrb`'s first) on the keyboard |
| `keyboard_e.png` | `Keyboard & Mouse/Double/keyboard_e.png` | `rb` (and `lbrb`'s second) on the keyboard |
| `keyboard_arrows.png` | `Keyboard & Mouse/Double/keyboard_arrows.png` | `dpad` on the keyboard |

### The keyboard set (UI design system story 49)

Retrieved 2026-12-12 from the same page and archive (same SHA-256 as above), the same way: the `Keyboard & Mouse/Double/keyboard_<name>.png` files named below, unchanged (128x128, white on transparent, drawn untinted), none of the `_outline`, `_icon` or `_alternative` variants:

| Group | Files (`keyboard_<name>.png`) |
|---|---|
| Letters, digits | `a` to `z`, `0` to `9` |
| Function keys | `f1` to `f12` |
| Arrows | `arrow_up`, `arrow_down`, `arrow_left`, `arrow_right` (and the already shipped `arrows`) |
| Modifiers and editing | `alt`, `ctrl`, `shift`, `tab`, `space`, `enter`, `return`, `escape`, `backspace`, `delete`, `insert`, `home`, `end`, `page_up`, `page_down`, `capslock`, `numlock`, `scroll_lock`, `pause`, `printscreen`, `function`, `win`, `command`, `option` |
| Numpad | `numpad_enter`, `numpad_plus` |
| Punctuation | `apostrophe`, `asterisk`, `bracket_close`, `bracket_open`, `bracket_greater`, `bracket_less`, `caret`, `colon`, `comma`, `equals`, `exclamation`, `minus`, `period`, `plus`, `question`, `quote`, `semicolon`, `slash_back`, `slash_forward`, `tilde`, `underscore` |

`lua/pkg/ui/theme.lua` (`theme.keyGlyphs`) maps a key name a mod writes (`item.kb = "shift+del"`) to these files; `test/unit/hints_keys_test.lua` checks that every name has its PNG (128x128). `build.ps1` and CoreGen take every PNG in this folder. A key glyph is loaded only once a hint bar names it (core preloads just the fourteen first ones).

The full pack is not in this repo; only the files named above are. `build.ps1` passes this folder to CoreGen (`-GlyphDir`), which imports every PNG in it as `/Game/Mods/<name>/Glyphs/T_<file>` (UserInterface2D, no mips, UI group, never streamed, like core's icons) and fails if one is missing or isn't 128x128. `lua/pkg/ui/theme.lua` (`theme.glyphs`) maps a hint key and the device to these names.

To refresh them from a newer Kenney release: download the archive from the source page, record its version, SHA-256 and the date here, copy the same files from the `Double` folders, replace `License.txt` with the archive's, then run `build.ps1` and the menu scenario (its `HINTDEV` checks). Valve's Steam Input glyphs and the game's own glyph textures are never shipped (core story 58 reads Steam's at runtime).
