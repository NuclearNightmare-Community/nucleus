# Core's key-hint glyphs (Kenney Input Prompts)

The fourteen PNGs here are a subset of **Kenney's Input Prompts**, the key-hint glyphs core's `core.ui.hints` bar draws (core story 55). They are not our own art: they are Kenney's, released under **CC0 1.0** (public domain dedication), so shipping them is allowed. Kenney's own licence file is kept next to them, unchanged, as `License.txt`.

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

The full pack is not in this repo; only these fourteen files are. `build.ps1` passes this folder to CoreGen (`-GlyphDir`), which imports each PNG as `/Game/Mods/<name>/Glyphs/T_<file>` (UserInterface2D, no mips, UI group, never streamed, like core's icons) and fails if one is missing or isn't 128x128. `lua/pkg/ui/theme.lua` (`theme.glyphs`) maps a hint key and the device to these names.

To refresh them from a newer Kenney release: download the archive from the source page, record its version, SHA-256 and the date here, copy the same fourteen files from the `Double` folders, replace `License.txt` with the archive's, then run `build.ps1` and the menu scenario (its `HINTDEV` checks). Valve's Steam Input glyphs and the game's own glyph textures are never shipped (core story 58 reads Steam's at runtime).
