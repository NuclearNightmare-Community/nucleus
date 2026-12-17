-- Unit tests for UI design system story 1 (core's themes, lua/pkg/ui/theme.lua), no engine:
--   * both themes (nightmare, polar-night) have identical key sets, every level deep
--   * polar-night matches the approved mockups' tokens (Design Notes), nightmare the game measurements, and nightmare's
--     Nucleus additions (the focused-row band, the focus chip, the tab underline, the drag line) are alpha 0
--   * the resolution order: the player setting (CAP-8), an element's style.theme, its window's, the default; the game
--     screens' rows ignore the setting; a bad shared setting is auto with one WARN
--   * the accent's ink reaches 4.5:1, and changing only nucleus.color.accent in theme.lua recolours every derived use
--   * core.ui.theme.get / names: deep copies, clean errors
--   * a lint: no font-size, colour or padding literal in lua/pkg/ui/**/*.lua outside theme.lua (validation bounds and
--     the allow-list below excepted)
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/theme_test.lua  (here: MiKTeX's texlua)
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.41.0", floor = "0.1.0" } end
table.insert(package.searchers, 2, function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local f = io.open(path, "r")
    if not f then return "\n\tno file " .. path end
    f:close()
    return assert(loadfile(path)), path
end)
function NotifyOnNewObject() end
function RegisterHook() return 1, 1 end
function RegisterLoadMapPostHook() end
function StaticFindObject() return { IsValid = function() return false end } end
function FindAllOf() return {} end
function LoopInGameThreadWithDelay() return 1 end
function FName(s) return s end
local SHARED = {}
ModRef = { GetSharedVariable = function(_, k) return SHARED[k] end, SetSharedVariable = function(_, k, v) SHARED[k] = v end }

local TH = require("nucleus.ui.theme")
local C = require("nucleus.ui.common")

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function raises(f, text, name)
    local r, e = pcall(f)
    ok(not r and tostring(e):find(text, 1, true) ~= nil, name, r and "no error" or e)
end
local function near(a, b) return math.abs(a - b) < 0.0006 end
local function lin(c) c = c / 255; return c <= 0.04045 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4 end
local function hexIs(col, hex, a)
    local r, g, b = hex:match("^#(%x%x)(%x%x)(%x%x)$")
    return col ~= nil and near(col.r, lin(tonumber(r, 16))) and near(col.g, lin(tonumber(g, 16))) and near(col.b, lin(tonumber(b, 16)))
        and near(col.a, a or 1)
end
local function rgbIs(col, r, g, b, a) return col ~= nil and near(col.r, r) and near(col.g, g) and near(col.b, b) and near(col.a, a or 1) end

local NM, NU = TH.themes.nightmare, TH.themes["polar-night"]

-- ---------------------------------------------------------------- identical key sets
local function keysOf(t, prefix, out, stack)
    stack = stack or {}
    if stack[t] then return out end -- a cycle only (shared tables are walked at every path)
    stack[t] = true
    for k, v in pairs(t) do
        local p = prefix .. "." .. tostring(k)
        out[p] = type(v)
        -- story 16: a checkbox's source is { game = ... } in one theme and { icon = ... } in the other, by design
        if type(v) == "table" and k ~= "checkboxOn" and k ~= "checkboxOff" then keysOf(v, p, out, stack) end
    end
    stack[t] = nil
    return out
end
do
    local a, b = keysOf(NM, "", {}), keysOf(NU, "", {})
    local missing = {}
    for k, ty in pairs(a) do if b[k] ~= ty then missing[#missing + 1] = "polar-night" .. k end end
    for k, ty in pairs(b) do if a[k] ~= ty then missing[#missing + 1] = "nightmare" .. k end end
    table.sort(missing)
    ok(#missing == 0, "keys: both themes have identical key sets (and value types) at every level", table.concat(missing, ", "))
    for _, k in ipairs({ "font", "type", "color", "space", "focus", "hover", "pressed", "tabs", "hints", "notice", "marker", "window",
        "reorder", "icons" }) do
        ok(type(NM[k]) == "table" and type(NU[k]) == "table", "keys: both themes have " .. k)
    end
    for _, r in ipairs(TH.roleNames) do
        local x = NU.type[r]
        ok(x and type(x.font) == "string" and type(x.size) == "number" and type(x.color) == "table" and (x.case == "upper" or x.case == "none")
            and type(x.tracking) == "number", "type." .. r .. ": { font, size, color, case, tracking }")
    end
    for _, k in ipairs({ "text", "strong", "dim", "placeholder", "accent", "accentInk", "divider", "separator", "panel", "surface",
        "plate", "rowFocus", "custom", "ok", "error" }) do
        ok(type(NU.color[k]) == "table" and type(NU.color[k].r) == "number", "color." .. k)
    end
    for _, k in ipairs({ "info", "warn", "error", "paused" }) do
        local bn = NU.color.banner[k]
        ok(bn and bn.bg and bn.border and bn.ink, "color.banner." .. k .. " = { bg, border, ink }")
    end
    for _, f in ipairs({ "ExtraBold", "SemiBold", "Medium", "Regular" }) do
        ok(NU.font[f].pkg == "/Game/Fonts/Remaster/AlumniSans-" .. f .. "_Font" and NM.font[f].pkg == NU.font[f].pkg,
            "font." .. f .. ": the game's Alumni Sans by path, both themes")
    end
end

-- ---------------------------------------------------------------- polar-night: the mockups (Design Notes)
do
    local T = NU.type
    local function roleIs(r, font, size, hex, case)
        local x = T[r]
        return x.font == font and x.size == size and hexIs(x.color, hex) and x.case == (case or "none")
    end
    ok(roleIs("windowTitle", "ExtraBold", 40, "#eaeeed", "none") and T.windowTitle.tracking > 0, "polar-night windowTitle: ExtraBold 40 #eaeeed, as written (Title Case, story 18), tracked")
    ok(roleIs("eyebrow", "Regular", 15, "#b9c6d6", "upper"), "polar-night eyebrow: Regular 15 #b9c6d6, upper")
    ok(roleIs("tab", "SemiBold", 22, "#9aa3ab") and hexIs(T.tab.hot, "#eaeeed") and hexIs(T.tab.selected, "#ffffff"), "polar-night tab: SemiBold 22, idle / hot / selected")
    ok(roleIs("rowTitle", "SemiBold", 22, "#eaeeed"), "polar-night rowTitle: SemiBold 22 #eaeeed")
    ok(roleIs("value", "Medium", 22, "#ffffff"), "polar-night value: Medium 22 #ffffff")
    ok(roleIs("body", "Regular", 18, "#cfd6dc"), "polar-night body: Regular 18 #cfd6dc")
    ok(roleIs("meta", "Regular", 16, "#9aa3ab"), "polar-night meta: Regular 16 #9aa3ab")
    ok(roleIs("caption", "Regular", 15, "#9aa3ab", "none"), "polar-night caption: Regular 15 #9aa3ab, as written (Title Case, story 18)")
    ok(roleIs("button", "SemiBold", 20, "#cfd6dc") and hexIs(T.button.hot, "#ffffff"), "polar-night button: SemiBold 20 #cfd6dc, focused #ffffff (the drawn 20, not the stale 16)")
    ok(roleIs("keyHint", "SemiBold", 16, "#cfd6dc"), "polar-night keyHint: SemiBold 16 #cfd6dc")
    local c = NU.color
    ok(hexIs(c.panel, "#17191b") and hexIs(c.surface, "#1d2023") and hexIs(c.plate, "#2c3034") and hexIs(c.rowFocus, "#22262a"),
        "polar-night colours: panel (opaque), surface, plate, rowFocus")
    ok(hexIs(c.divider, "#3a3f44") and hexIs(c.separator, "#23262a") and hexIs(c.placeholder, "#858d95"), "polar-night colours: divider, separator, placeholder")
    ok(hexIs(c.custom, "#e8b84a") and hexIs(c.ok, "#6fd06f") and hexIs(c.error, "#f08070"), "polar-night colours: custom, ok, error")
    ok(hexIs(c.accent, "#6dd5ed") and hexIs(c.accentInk, "#101418"), "polar-night accent #6dd5ed (cyan), its ink #101418")
    ok(hexIs(c["control-frame"], "#666d74") and not hexIs(c.accent, "#d0443a"), "polar-night control-frame #666d74; no red accent")
    local b = c.banner
    ok(hexIs(b.info.bg, "#1d3550") and hexIs(b.info.border, "#2f5a85") and hexIs(b.info.ink, "#cfe2f6"), "polar-night banner info")
    ok(hexIs(b.warn.bg, "#3b2f14") and hexIs(b.warn.border, "#7a6124") and hexIs(b.warn.ink, "#f3dfa8"), "polar-night banner warn")
    ok(hexIs(b.paused.bg, "#3b2f14") and hexIs(b.paused.border, "#7a6124") and hexIs(b.paused.ink, "#f3dfa8"), "polar-night banner paused (as warn)")
    ok(hexIs(b.error.bg, "#3d1a17") and hexIs(b.error.border, "#8a3b33") and hexIs(b.error.ink, "#f6c7c0"), "polar-night banner error")
    -- story 14: row spacing tokens; nightmare keeps the game's values (4 / 4), polar-night is tighter
    ok(NM.rowPadY == 4 and NM.rowGap == 4 and NM.listRowPadY == 4 and NM.listRowPadX == 4 and NM.gridGap == 4 and NM.gameBarGap == 4,
        "rows: nightmare's row padding and gaps are the old values (4 each)")
    ok(NU.rowPadY < NM.rowPadY * 1.5 and NU.rowPadY < NU.space.xs and NU.rowGap < NU.space.xs and NU.listRowPadY == NU.rowPadY and NU.gridGap == NU.rowGap,
        "rows: polar-night's row padding and gap are smaller than its xs and feed listRowPadY / gridGap", NU.rowPadY .. "/" .. NU.rowGap)
    ok(NU.textboxStyle.frame.outlineW == NU.textboxStyle.frameFocused.outlineW and NU.textboxStyle.frame.outlineW == NU.textboxStyle.frameDisabled.outlineW,
        "text box: the frame is one width in normal, focused (hover) and disabled")
    local s = NU.space
    ok(s.xs == 6 and s.s == 12 and s.m == 18 and s.l == 24 and s.xl == 33 and s.xxl == 48, "polar-night space: mockup 4 8 12 16 22 32 x 1.5")
    ok(NU.focus.underline == 2 and NU.tabs.underlineH == 2 and NU.flat == true, "polar-night focus: a 2-unit underline; flat")
    -- every use of the accent
    ok(hexIs(NU.tabs.underline, "#6dd5ed") and hexIs(NU.focusChipSolid, "#6dd5ed") and hexIs(NU.focusChipColors.CinematicBaseColor, "#6dd5ed")
        and hexIs(NU.accent, "#6dd5ed") and hexIs(NU.buttonHover, "#6dd5ed") and hexIs(NU.hover.color, "#6dd5ed"),
        "polar-night: the tab underline, the focus chip, the drag line and hover are the accent")
    ok(hexIs(NU.focusChipInk, "#101418"), "polar-night: what is drawn on the accent is #101418")
    ok(hexIs(NU.checkboxTints.on, "#6dd5ed") and hexIs(NU.checkboxTints.onHover, "#6dd5ed") and NU.checkboxTints.on ~= NU.color.accent,
        "polar-night: a ticked checkbox (an on state) is the accent (its own copy)")
    ok(hexIs(NU.checkboxTints.off, "#666d74") and hexIs(NU.checkboxTints.onPressed, "#101418") and hexIs(NU.checkboxTints.offHover, "#101418") and hexIs(NU.checkboxTints.offPressed, "#101418"),
        "polar-night: an unticked box is the control frame, its hover and pressed icons the accent's ink")
    ok(near(NU.arrowPressed.r, NU.color.accent.r) and NU.arrowPressed.a == 0.6 and NU.arrowHover.a == 0.35, "polar-night: the choice arrows' hover 0.35 and pressed 0.6 accent")
    ok(NU.window.background.a == 1 and hexIs(NU.window.background, "#17191b"), "polar-night window: a flat opaque #17191b panel")
end

-- ---------------------------------------------------------------- nightmare: the game measurements
do
    local T = NM.type
    ok(T.body.font == "Medium" and T.body.size == 22 and rgbIs(T.body.color, 0.82, 0.85, 0.84), "nightmare body: Medium 22 (0.82, 0.85, 0.84) (3.6)")
    ok(T.windowTitle.font == "ExtraBold" and T.windowTitle.size >= 40 and T.windowTitle.size <= 44, "nightmare windowTitle: ExtraBold 40-44 (3.6)")
    ok(T.caption.font == "SemiBold" and T.caption.size >= 16 and T.caption.size <= 18
        and (rgbIs(T.caption.color, 0.49, 0.58, 0.61) or rgbIs(T.caption.color, 0.36, 0.41, 0.43)), "nightmare caption: SemiBold 16-18 in the dim colours (3.6)")
    ok(T.button.font == "ExtraBold" and T.button.size == 22 and rgbIs(T.button.hot, 0.96, 0.97, 0.94), "nightmare button: ExtraBold 22, hover (0.96, 0.97, 0.94) (3.3)")
    ok(near(NM.buttonTint.a, 0.72) and near(NM.rowTint.a, 0.72), "nightmare: M_NN_WornStrip at 0.72 on buttons and rows (3.3)")
    ok(NM.checkboxSize == 22 and rgbIs(NM.checkboxTints.on, 0.88, 0.95, 0.93) and rgbIs(NM.checkboxTints.offHover, 0.88, 0.95, 0.93)
        and rgbIs(NM.checkboxTints.off, 0.55, 0.62, 0.62, 0.8), "nightmare checkbox: 22 with the Settings menu's tints (3.7)")
    -- story 16: the checkbox look is two theme tokens: nightmare the game's textures, polar-night core's flat icons
    ok(NM.checkboxOn.game and NM.checkboxOff.game and not NM.checkboxOn.icon and TH.checkboxOn == NM.checkboxOn and TH.checkboxOff == NM.checkboxOff,
        "story 16 nightmare checkbox: the game's ticked / unticked textures (M.checkboxOn / Off stay nightmare's)")
    ok(NU.checkboxOn.icon == "checkbox-on" and NU.checkboxOff.icon == "checkbox-off" and not NU.checkboxOn.game
        and TH.icons["checkbox-on"] and TH.icons["checkbox-off"], "story 16 polar-night checkbox: core's flat checkbox-on / checkbox-off icons")
    ok(NM.hover.material == "selection" and near(NM.hover.color.a, 1.0) and near(NM.pressed.color.a, 0.82),
        "nightmare hover / pressed: M_NN_CinematicSelection at 1.0 / 0.82 (3.3)")
    ok(NM.flat == false, "nightmare: the game look (materials)")
    -- the Nucleus additions: alpha 0
    ok(NM.focusRowTint.a == 0 and NM.color.rowFocus.a == 0, "nightmare: the focused-row band is alpha 0")
    ok(NM.focusChipSolid.a == 0 and NM.focusChipTint.a == 0 and NM.focusChipPad == 0, "nightmare: the focus chip is alpha 0, focusChipPad 0")
    ok(NM.tabs.underline.a == 0, "nightmare: the tab underline is alpha 0")
    ok(NM.accent.a == 0 and NM.color.accent.a == 0, "nightmare: the drag line is alpha 0; no accent")
    ok(NM.space.xs == 4 and NM.space.s == 8 and NM.space.l == 16 and NM.space.xxl == 32 and NM.gap.tight == 8 and NM.gap.normal == 16
        and NM.gap.loose == 32 and NM.gap.compact == 4, "nightmare space: story 9's gaps (tight 8, normal 16, loose 32, compact 4)")
end

-- ---------------------------------------------------------------- UI design system story 2 (CAP-7): the fidelity looks
do
    -- nightmare: the game's values (docs/game-ui-components.md 3.1, 3.3, 3.9, 3.13, 3.18)
    local s = NM.scroll
    ok(rgbIs(s.track, 0.05, 0.07, 0.075, 0.35) and rgbIs(s.thumb, 0.35, 0.43, 0.44, 0.70) and rgbIs(s.thumbHover, 0.63, 0.74, 0.73, 0.90)
        and rgbIs(s.thumbDrag, 0.82, 0.91, 0.88, 1.0) and rgbIs(s.outline, 0.48, 0.56, 0.57, 0.15) and s.size == 4 and s.thickness == 5
        and s.slotA == 1, "nightmare scroll: Settings' GraphicsScroll (track, thumb 0.70 / 0.90 / 1.0, outline, RoundedBox 4, thickness 5) (3.1)")
    local m = NM.window.material
    ok(m.on == true and m.key == "panel" and rgbIs(m.tint, 1, 1, 1, 1) and NM.materials.panel.pkg == "/Game/Graphics/MainMenu/Styles/Remaster/M_NN_WornPanel1"
        and NM.brush.panel.on and NM.brush.panel.w == 128 and NM.brush.panel.h == 128 and near(NM.brush.panel.margin, 0.22),
        "nightmare window.material: M_NN_WornPanel1, a Box 128 x 128, margin 0.22, white (3.13)")
    for _, k in ipairs({ "strip", "selection" }) do
        local b = NM.brush[k]
        ok(b.on and b.w == 128 and b.h == 44 and near(b.margin, 0.24), "nightmare brush." .. k .. ": a Box 128 x 44, margin 0.24 (3.3)")
    end
    local c = NM.choice
    ok(c.arrows == "texture" and c.ends == "collapse" and c.arrowSize.w == 14 and near(c.arrowSize.h, 27.57) and rgbIs(c.arrowTint, 0.88, 0.94, 0.94)
        and near(c.arrowAlpha.normal, 0.72) and near(c.arrowAlpha.hovered, 1.0) and near(c.arrowAlpha.pressed, 0.9)
        and c.arrowPad.l == 6 and c.arrowPad.t == 4 and c.arrowPad.r == 6 and c.arrowPad.b == 4 and c.arrowPressedPad.t == 5 and c.arrowPressedPad.b == 3
        and c.valuePad.l == 12 and c.valuePad.t == 0 and c.valuePad.r == 12 and c.valuePad.b == 0 and c.valueTint.a == 0
        and NM.controlFont == NM.type.value and NM.type.value.font == "Medium" and NM.type.value.size == 22,
        "nightmare choice: arrow_left / arrow_right 14 x 27.57 at 0.72 / 1.0 / 0.9, padding 6/4 (pressed 6/5/6/3), collapsed ends, the value Medium 22 padded 12 on no background (3.9)")
    ok(TH.arrows.left.pkg == "/Game/Graphics/MainMenu/Components/textures/arrow_left" and TH.arrows.right.name == "arrow_right",
        "the arrow textures by path")
    ok(NM.sound.pressed == "pressed" and NM.sound.hovered == false and TH.sounds.pressed.pkg == "/Game/Hyper/ResourcePack/Sounds/UI_Sounds/mouse_click_pressed",
        "nightmare sound: mouse_click_pressed on press, no hovered sound (3.3, 3.18)")
    -- the carry look: no red (story 1's deferred item): the strong text colour
    for _, cc in ipairs({ NM.carrySolid, NM.carryRowColors.CinematicBaseColor, NM.carryRowColors.CinematicWearColor }) do
        ok(rgbIs(cc, 0.91, 0.94, 0.94, 1) and math.abs(cc.r - cc.g) < 0.05, "nightmare carry: the game's strong text colour (0.91, 0.94, 0.94), no red")
    end
    -- polar-night: the flat look, its own scrollbar, the same pressed sound
    local u = NU.scroll
    ok(u.track.a == 0 and hexIs(u.thumb, "#3a3f44") and u.thumbHover.r == NU.color.dim.r and u.thumbDrag.r == NU.color.accent.r
        and u.thumbDrag.g == NU.color.accent.g and u.outline.a == 0 and u.thickness == 4 and u.slotA == 0,
        "polar-night scroll: no track, a flat 4-unit thumb in divider / dim / accent, no outline, no end images")
    ok(NU.window.material.on == false and NU.brush.strip.on == false and NU.brush.selection.on == false and NU.brush.panel.on == false,
        "polar-night: the flat card and flat strips (no Box)")
    ok(NU.choice.arrows == "glyph" and NU.choice.ends == "dim" and NU.choice.valuePad.l == 0 and NU.choice.valuePad.r == 0,
        "polar-night choice: the < > glyphs dimmed at the ends, no value padding (story 1's look)")
    ok(NU.sound.pressed == "pressed" and NU.sound.hovered == false, "polar-night sound: the same pressed sound, no hovered sound")
    ok(hexIs(NU.carrySolid, "#2c3034"), "polar-night carry: the plate, as story 1")
    -- what the widgets draw before the story 2 setters
    local g = TH.coreGen
    ok(g.choiceArrows == "glyph" and g.choiceEnds == "dim" and g.choiceValuePad.l == 0, "coreGen: the choice's glyphs, dimmed ends, no value padding")
    -- an accent swap recolours the dragged thumb (it names the accent)
    ok(NU.scroll.thumbDrag.r == NU.color.accent.r, "polar-night scroll: the dragged thumb is the accent")
end

-- ---------------------------------------------------------------- the fixed sizes stay (stories 55 and 59)
for _, th in ipairs({ NM, NU }) do
    ok(th.hints.height == 40 and th.notice.height == 40 and th.hints.glyph == 28 and th.notice.icon == 24 and th.marker.column == 16,
        th.name .. ": the 40-unit hint bar and notice, the 28-unit glyph, the 24-unit notice icon, the 16-unit marker column")
end

-- ---------------------------------------------------------------- compatibility
ok(TH.game == NM and TH.textFonts == NM.textFonts and TH.tabs == NM.tabs, "compat: theme.game is nightmare (story 21's game look)")
ok(TH.textFonts.title == NM.type.windowTitle and TH.textFonts.heading == NM.type.rowTitle and TH.textFonts.body == NM.type.body
    and TH.textFonts.small == NM.type.meta, "compat: style.font's names map to roles")
do
    local b = TH.focusChipColors.CinematicBaseColor
    ok(b and hexIs(b, "#6dd5ed") and b.a == 1 and type(b.r) == "number", "compat: theme.focusChipColors.CinematicBaseColor is the polar-night accent { r, g, b, a }")
    local g = TH.game.focusChipColors.CinematicBaseColor
    ok(g and hexIs(g, "#6dd5ed"), "compat: theme.game.focusChipColors.CinematicBaseColor (Mod Manager's driver) is the accent too")
end
ok(TH.lookAlias.game == "nightmare" and TH.lookAlias.plain == "polar-night", "compat: look game = nightmare, plain = polar-night")

-- ---------------------------------------------------------------- the accent's ink
do
    local ink, ratio, good = TH.ink(TH.srgb("#d0443a"))
    ok(rgbIs(ink, 1, 1, 1) and ratio >= 4.5 and good, "ink(#d0443a, the old red): white, at least 4.5:1", string.format("%.2f", ratio))
    ink, ratio, good = TH.ink(TH.srgb("#6dd5ed"))
    ok(hexIs(ink, "#101418") and ratio >= 4.5 and good, "ink(#6dd5ed): #101418 (white reads poorly on the light blue)", string.format("%.2f", ratio))
    ink, ratio, good = TH.ink(TH.srgb("#777777"))
    ok(not good and ratio < 4.5, "ink(#777777): neither reaches 4.5:1 (core logs one WARN for such a theme)", string.format("%.2f", ratio))
    ok(#TH.problems == 0, "the shipped themes have no ink problem", table.concat(TH.problems, "; "))
end

-- Changing only nucleus.color.accent in theme.lua (here: its source with the one hex swapped) recolours every use.
do
    local path = ROOT .. "/lua/pkg/ui/theme.lua"
    local f = assert(io.open(path, "rb"))
    local src = f:read("a")
    f:close()
    local n
    src, n = src:gsub('local N_ACCENT = srgb%("#6dd5ed"%)', 'local N_ACCENT = srgb("#d0443a")')
    ok(n == 1, "swap: polar-night's accent is one value in theme.lua (N_ACCENT)", n)
    local T2 = assert(load(src, "=theme-swapped"))()
    local U = T2.themes["polar-night"]
    ok(hexIs(U.color.accent, "#d0443a"), "swap: the accent token")
    ok(hexIs(U.focusChipColors.CinematicBaseColor, "#d0443a") and hexIs(U.focusChipColors.CinematicWearColor, "#d0443a")
        and hexIs(U.focusChipSolid, "#d0443a") and hexIs(U.focusChipColor, "#d0443a"), "swap: the focus chip (focusChipColors, solid) recoloured")
    ok(hexIs(T2.focusChipColors.CinematicBaseColor, "#d0443a") and hexIs(T2.game.focusChipColors.CinematicBaseColor, "#d0443a"),
        "swap: theme.focusChipColors (Mod Manager's driver) recoloured")
    ok(hexIs(U.tabs.underline, "#d0443a"), "swap: the tab underline recoloured")
    ok(hexIs(U.accent, "#d0443a") and hexIs(U.buttonHover, "#d0443a") and hexIs(U.buttonPressed, "#d0443a") and hexIs(U.hover.color, "#d0443a"),
        "swap: the drag line, hover and pressed recoloured")
    ok(near(U.arrowHover.r, U.color.accent.r) and near(U.hints.hover.r, U.color.accent.r), "swap: the choice arrows' and the key hints' hover recoloured")
    ok(near(U.arrowPressed.r, U.color.accent.r) and hexIs(U.checkboxTints.on, "#d0443a") and hexIs(U.checkboxTints.onHover, "#d0443a"),
        "swap: the arrows' pressed brush and a ticked checkbox recoloured")
    ok(rgbIs(U.focusChipInk, 1, 1, 1) and rgbIs(U.color.accentInk, 1, 1, 1), "swap: the ink follows (white on red #d0443a)")
    ok(not hexIs(U.color.rowFocus, "#d0443a") and hexIs(U.color.rowFocus, "#22262a"), "swap: rowFocus is its own token (the focused row's band, #22262a)")
end

-- ---------------------------------------------------------------- srgb and resolve
ok(hexIs(TH.srgb("#d0443a"), "#d0443a") and near(TH.srgb("#d0443a").r, 0.6308), "srgb: #d0443a -> (0.6308, 0.0578, 0.0423)")
raises(function() TH.srgb("d0443a") end, "theme.srgb: not a #rrggbb colour", "srgb: a malformed hex raises")
ok(TH.resolve(nil) == NM and TH.resolve("polar-night") == NU, "resolve: nil is the default (nightmare)")
raises(function() TH.resolve("dark") end, "unknown theme dark", "resolve: an unknown name raises")
ok(TH.roleOf(NU, "title") == NU.type.windowTitle and TH.roleOf(NU, "value") == NU.type.value and TH.roleOf(NU, "huge") == nil, "roleOf: an alias, a role, nothing")

-- ---------------------------------------------------------------- resolution order (common.lua)
local L = { lines = {} }
for _, lv in ipairs({ "info", "warn", "error", "debug" }) do
    L[lv] = function(fmt, ...) L.lines[#L.lines + 1] = lv:upper() .. " " .. string.format(fmt, ...) end
end
C.bind{ mod = "TestMod", log = L, ref = function() return 1 end, deref = function() return nil end, free = function() end, micros = function() return 0 end }
local function warns(p) local n = 0 for _, l in ipairs(L.lines) do if l:find(p, 1, true) then n = n + 1 end end return n end
C.windows.W = { id = "W", theme = "nightmare" }
C.windows.N = { id = "N" }
local inW = { kind = "text", style = {}, place = { host = "screen#W" } }
local inN = { kind = "text", style = {}, place = { host = "screen#N" } }
local hud = { kind = "text", style = {}, place = { host = "hud" } }
local game = { kind = "row", style = {}, place = { host = "createServer" } }
local own = { kind = "text", style = { theme = "polar-night" }, place = { host = "screen#W" } }
local row = { kind = "row", style = { theme = "polar-night" }, place = { host = "screen#W" }, children = {} }
local inRow = { kind = "text", style = {}, panel = row, place = { inPanel = true } }
local sib = { kind = "text", style = {}, place = { host = "screen#W" } }
ok(C.themeNameOf(inN) == "nightmare" and C.themeNameOf(hud) == "nightmare" and C.themeNameOf(game) == "nightmare",
    "resolve: no theme anywhere is nightmare, on every host")
ok(C.themeNameOf(inW) == "nightmare", "resolve: the window's theme")
C.windows.W.theme = "polar-night"
ok(C.themeNameOf(inW) == "polar-night" and C.themeOf(inW) == NU, "resolve: screen.open{ theme = 'polar-night' }: its elements are polar-night")
C.windows.W.theme = "nightmare"
ok(C.themeNameOf(own) == "polar-night" and C.themeNameOf(sib) == "nightmare", "resolve: an element's style.theme in a nightmare window; its sibling stays")
ok(C.themeNameOf(inRow) == "polar-night", "resolve: a container's style.theme reaches what it holds")
-- the player setting (CAP-8): read at each window's open (screen.lua stores it as the window's forcedTheme)
SHARED["nucleus.ui.theme"] = "polar-night"
ok(C.playerTheme() == "polar-night", "setting: polar-night")
C.windows.W.forcedTheme = C.playerTheme()
ok(C.themeNameOf(inW) == "polar-night" and C.themeNameOf(sib) == "polar-night", "setting polar-night: a window asking for nightmare opens as polar-night")
C.windows.W.forcedTheme = "nightmare"
ok(C.themeNameOf(own) == "nightmare", "setting nightmare: it beats an element's own style.theme too (player setting first)")
-- CAP-8 (amended 2026-11-25): the setting applies on game screens too, read when the screen opens
C.hostThemes = {}
C.refreshHostTheme("createServer") -- the open, with the setting on polar-night
ok(C.themeNameOf(game) == "polar-night", "setting polar-night: a game screen's row takes it (read at the screen's open)")
SHARED["nucleus.ui.theme"] = "auto"
C.hostThemes = {}
C.refreshHostTheme("createServer")
ok(C.themeNameOf(game) == "nightmare", "setting auto, no owner: a game screen's row keeps the game's look")
SHARED["nucleus.ui.theme"] = "polar-night"
C.hostThemes = {}
-- UI design system story 7: the HUD, the Journal and the title menu take it too (read at the host's open), over a pin
ok(C.themeNameOf(hud) == "polar-night", "setting polar-night: a HUD element takes it (story 7)")
local pinnedHud = { kind = "text", style = { theme = "nightmare" }, place = { host = "hud" } }
ok(C.themeNameOf(pinnedHud) == "polar-night", "setting polar-night: it beats a HUD element's pinned style.theme (story 7)")
SHARED["nucleus.ui.theme"] = "auto"
C.refreshHostTheme("hud")
ok(C.themeNameOf(hud) == "nightmare" and C.themeNameOf(pinnedHud) == "nightmare", "setting auto at the HUD's open: elements resolve as before")
local pinnedNucleus = { kind = "text", style = { theme = "polar-night" }, place = { host = "hud" } }
ok(C.themeNameOf(pinnedNucleus) == "polar-night", "setting auto: a pinned polar-night HUD element keeps its pin")
SHARED["nucleus.ui.theme"] = "polar-night"
C.hostThemes = {}
-- a change while open: the window keeps what it opened with
C.windows.W.forcedTheme = "polar-night"
SHARED["nucleus.ui.theme"] = "nightmare"
ok(C.themeNameOf(inW) == "polar-night", "setting changed while open: the open window keeps its look until reopened")
ok(C.playerTheme() == "nightmare", "setting changed: the next open reads the new value")
SHARED["nucleus.ui.theme"] = "auto"
ok(C.playerTheme() == nil, "setting auto: no override")
SHARED["nucleus.ui.theme"] = nil
ok(C.playerTheme() == nil, "setting not published yet: auto")
SHARED["nucleus.ui.theme"] = "dark"
ok(C.playerTheme() == nil and warns("the Theme setting 'dark' is not one of auto, nightmare, polar-night; using auto") == 1, "setting 'dark': auto, one WARN")
-- design language CAP-1: the old id is no theme (no alias): a saved Theme of nucleus falls back to Auto with the one WARN
C.forgetWarning("theme setting")
SHARED["nucleus.ui.theme"] = "nucleus"
ok(C.playerTheme() == nil and warns("the Theme setting 'nucleus' is not one of auto, nightmare, polar-night; using auto") == 1, "setting 'nucleus' (the old id): auto, one WARN")
SHARED["nucleus.ui.theme"] = 7
ok(C.playerTheme() == nil and C.playerTheme() == nil and warns("the Theme setting 7") == 0 and warns("the Theme setting") == 2, "setting 7 (not a string): auto, no second WARN")
SHARED["nucleus.ui.theme"] = nil
C.windows.W, C.windows.N = nil, nil

-- The accent's ink (continued): a failing accent (#777777: neither ink reaches 4.5:1) is named once in problems, and a
-- core.ui bound to that theme module logs it as exactly one WARN across two themeOf calls.
do
    local path = ROOT .. "/lua/pkg/ui/theme.lua"
    local f = assert(io.open(path, "rb"))
    local src = f:read("a")
    f:close()
    local n
    src, n = src:gsub('local N_ACCENT = srgb%("#6dd5ed"%)', 'local N_ACCENT = srgb("#777777")')
    local T3 = assert(load(src, "=theme-grey"))()
    local hits = 0
    for _, p in ipairs(T3.problems) do if p:find("theme polar-night: no ink reaches 4.5:1", 1, true) then hits = hits + 1 end end
    ok(n == 1 and #T3.problems == 1 and hits == 1, "grey accent: one 'theme polar-night: no ink reaches 4.5:1' problem", table.concat(T3.problems, "; "))
    local savedTH, savedC = package.loaded["nucleus.ui.theme"], package.loaded["nucleus.ui.common"]
    package.loaded["nucleus.ui.theme"], package.loaded["nucleus.ui.common"] = T3, nil
    local C3 = require("nucleus.ui.common")
    package.loaded["nucleus.ui.theme"], package.loaded["nucleus.ui.common"] = savedTH, savedC
    local L3 = { lines = {} }
    for _, lv in ipairs({ "info", "warn", "error", "debug" }) do
        L3[lv] = function(fmt, ...) L3.lines[#L3.lines + 1] = lv:upper() .. " " .. string.format(fmt, ...) end
    end
    C3.bind{ mod = "TestMod", log = L3, ref = function() return 1 end, deref = function() return nil end, free = function() end, micros = function() return 0 end }
    local el = { kind = "text", style = {}, place = { host = "hud" } }
    local a, b = C3.themeOf(el), C3.themeOf(el)
    local w = 0
    for _, l in ipairs(L3.lines) do if l:find("^WARN ") and l:find("theme polar-night: no ink reaches 4.5:1", 1, true) then w = w + 1 end end
    ok(C3 ~= C and a == T3.themes.nightmare and b == a and w == 1, "grey accent: themeOf logs it as exactly one WARN across two calls", w)
end
ok(C.themeOfWindow(nil) == NM and C.themeOfWindow({ theme = "polar-night" }) == NU and C.themeOfWindow({ theme = "nightmare", forcedTheme = "polar-night" }) == NU,
    "themeOfWindow: the default, its theme, the setting first")

-- ---------------------------------------------------------------- style.theme and look (text.lua's resolveStyle)
local X = require("nucleus.ui.text")
do
    local s = X.resolveStyle({ theme = "polar-night" })
    ok(s.theme == "polar-night", "style.theme: kept")
    s = X.resolveStyle({ look = "plain" })
    ok(s.theme == "polar-night" and s.look == "plain", "style.look plain: the same as theme = 'polar-night'")
    s = X.resolveStyle({ look = "game" })
    ok(s.theme == "nightmare", "style.look game: nightmare")
    raises(function() X.resolveStyle({ theme = "nightmare", look = "plain" }) end, "nucleus.ui.text: style.theme and style.look are exclusive", "style: both keys refused")
    raises(function() X.resolveStyle({ theme = "dark" }) end, "nucleus.ui.text: theme must be one of nightmare, polar-night, got 'dark'", "style.theme: unknown")
    raises(function() X.resolveStyle({ theme = "nucleus" }) end, "nucleus.ui.text: theme must be one of nightmare, polar-night, got 'nucleus'", "style.theme: the old id nucleus is unknown")
    raises(function() X.resolveStyle({ theme = 5 }) end, "nucleus.ui.text: theme must be one of nightmare, polar-night, got 5", "style.theme: a number")
    raises(function() X.resolveStyle({ theme = {} }) end, "nucleus.ui.text: theme must be one of nightmare, polar-night, got table", "style.theme: a table")
    raises(function() X.resolveStyle({ theme = true }) end, "nucleus.ui.text: theme must be one of nightmare, polar-night, got boolean", "style.theme: a boolean")
    raises(function() X.resolveStyle({ theme = string.rep("x", 300) }) end, "got '" .. string.rep("x", 32) .. "'...", "style.theme: a 300-character string, cut in the message")
end
ok(pcall(X.resolveStyle, { theme = "polar-night" }, "button") and pcall(X.resolveStyle, { theme = "nightmare" }, "panel"), "style.theme: on any kind")
ok(pcall(X.resolveStyle, { font = "windowTitle" }) and pcall(X.resolveStyle, { font = "eyebrow", theme = "polar-night" }), "style.font: a role name")
ok(pcall(X.resolveStyle, { look = "plain", font = "title" }), "style.font with look plain: allowed (both themes have the type scale)")

-- ---------------------------------------------------------------- core.ui.theme
local TS = require("nucleus.ui.themes")
do
    local copy = TS.get("polar-night")
    ok(copy ~= NU and copy.color ~= NU.color and hexIs(copy.color.accent, "#6dd5ed"), "theme.get: a deep copy")
    copy.color.accent.r = 0
    copy.type.body.size = 99
    ok(hexIs(NU.color.accent, "#6dd5ed") and NU.type.body.size == 18, "theme.get: changing the copy changes nothing")
    ok(TS.get("nightmare").name == "nightmare", "theme.get: nightmare")
    local names = TS.names()
    ok(#names == 2 and names[1] == "nightmare" and names[2] == "polar-night", "theme.names: nightmare, polar-night")
    names[1] = "x"
    ok(TS.names()[1] == "nightmare", "theme.names: a new list each call")
    local G = "nucleus.ui.theme.get: name must be one of nightmare, polar-night, got "
    raises(function() TS.get(nil) end, G .. "nil", "theme.get(nil)")
    raises(function() TS.get(7) end, G .. "7", "theme.get(7)")
    raises(function() TS.get("x") end, G .. "'x'", "theme.get('x')")
    raises(function() TS.get("nucleus") end, G .. "'nucleus'", "theme.get('nucleus'): the old id is unknown")
    raises(function() TH.resolve("nucleus") end, "unknown theme nucleus", "resolve: the old id raises")
    ok(TH.themes.nucleus == nil and TH.names[1] == "nightmare" and TH.names[2] == "polar-night" and #TH.names == 2, "no theme named nucleus (no alias)")
    raises(function() TS.get("polar-night", 1) end, "nucleus.ui.theme.get: expected 1 argument (name), got 2", "theme.get: two arguments")
    raises(function() TS.names(1) end, "nucleus.ui.theme.names: expected 0 arguments, got 1", "theme.names: an argument")
end

-- ---------------------------------------------------------------- the lint: look values only in theme.lua
-- Every lua/pkg/ui/**/*.lua but theme.lua, comments and strings stripped, is searched for look literals: a colour
-- table or struct with a number (r = 0.5, R = 1), a font size (Size = 18, SetFontObject(f, 18)), a non-zero padding
-- (Left = 4, SetPadding(8), SetBackgroundPadding(8)) and number arguments to the colour setters (SetColors,
-- SetBackground, SetLabelLook, SetContentColors, SetTextColor, SetArrows, SetValueLook, SetBoxLook, SetTabFont).
-- Validation bounds (SIZE_MIN / MAX, SIZE_W / H, GAP_MAX, ...) never match these shapes. ALLOW: file:line text that
-- is not a look value, with the reason.
local ALLOW = {
}
local function strip(src)
    local out, i, n = {}, 1, #src
    while i <= n do
        local c = src:sub(i, i)
        if c == "-" and src:sub(i, i + 1) == "--" then
            local lvl = src:match("^%-%-%[(=*)%[", i)
            if lvl then
                local _, e = src:find("%]" .. lvl .. "%]", i)
                local body = src:sub(i, e or n)
                out[#out + 1] = (body:gsub("[^\n]", ""))
                i = (e or n) + 1
            else
                local e = src:find("\n", i, true) or (n + 1)
                i = e
            end
        elseif c == '"' or c == "'" then
            local j = i + 1
            while j <= n do
                local d = src:sub(j, j)
                if d == "\\" then j = j + 2
                elseif d == c then break
                else j = j + 1 end
            end
            out[#out + 1] = c .. c
            i = j + 1
        elseif c == "[" and src:match("^%[=*%[", i) then
            local lvl = src:match("^%[(=*)%[", i)
            local _, e = src:find("%]" .. lvl .. "%]", i)
            local body = src:sub(i, e or n)
            out[#out + 1] = '""' .. (body:gsub("[^\n]", ""))
            i = (e or n) + 1
        else
            out[#out + 1] = c
            i = i + 1
        end
    end
    return table.concat(out)
end
local PATTERNS = {
    { "%f[%w_]r%s*=%s*%-?[%d%.]+%s*,%s*g%s*=", "a colour literal" }, { "%f[%w_]R%s*=%s*%-?[%d%.]+%s*,%s*G%s*=", "a colour literal" },
    { "%f[%w_][gbaGBA]%s*=%s*%-?[%d%.]+%s*[,}]%s*[gbaGBA]%s*=%s*%-?[%d%.]", "a colour literal" },
    { "%f[%w_]Size%s*=%s*%d", "a font size literal" },
    { "%f[%w_]LetterSpacing%s*=%s*[1-9]", "a tracking literal" },
    { "%f[%w_]Left%s*=%s*[1-9]", "a padding literal" }, { "%f[%w_]Top%s*=%s*[1-9]", "a padding literal" },
    { "%f[%w_]Right%s*=%s*[1-9]", "a padding literal" }, { "%f[%w_]Bottom%s*=%s*[1-9]", "a padding literal" },
    { "SetPadding%(%s*[1-9]", "a padding literal" }, { "SetBackgroundPadding%(%s*[1-9]", "a padding literal" },
    { "%f[%w_]tight%s*=%s*[1-9]", "a spacing literal" }, { "%f[%w_]normal%s*=%s*[1-9]", "a spacing literal" },
    { "%f[%w_]loose%s*=%s*[1-9]", "a spacing literal" }, { "%f[%w_]compact%s*=%s*[1-9]", "a spacing literal" },
    { "%f[%w_][gG]ap%s*=%s*[1-9]", "a spacing literal" }, { "%f[%w_][pP]ad%a*%s*=%s*[1-9]", "a padding literal" },
    { "SetFontObject%([^,%)]+,%s*%d", "a font size literal" }, { "SetTabFont%([^,%)]+,%s*%d", "a font size literal" },
    { "SetValueLook%([^,%)]+,%s*%d", "a font size literal" }, { "SetBoxLook%([^,%)]+,%s*%d", "a font size literal" },
    { "SetLabelLook%([^%)]-,%s*[1-9%.][%d%.]*%s*[,%)]", "a colour or size literal" },
    { "SetColors%([^%)]-[,%(]%s*[1-9%.][%d%.]*%s*[,%)]", "a colour literal" },
    { "SetContentColors%([^%)]-[,%(]%s*[1-9%.][%d%.]*%s*[,%)]", "a colour literal" },
    { "SetTextColor%([^%)]-[,%(]%s*[1-9%.][%d%.]*%s*[,%)]", "a colour literal" },
    { "SetArrows%([^%)]-[,%(]%s*[1-9%.][%d%.]*%s*[,%)]", "a colour literal" },
    { "SetBackground%([^%)]-[,%(]%s*[1-9%.][%d%.]*%s*[,%)]", "a colour literal" },
    { "SetImageTint%([^%)]-[,%(]%s*[1-9%.][%d%.]*%s*[,%)]", "a colour literal" },
    { "SetBackdrop%([^%)]-[,%(]%s*[1-9%.][%d%.]*%s*[,%)]", "a colour literal" },
    -- UI design system story 2's setters: every number they take is a theme token (any non-zero literal, 0.35 too,
    -- as the first argument or a later one; added below)
}
for _, n in ipairs({ "SetBackgroundBox", "SetMaterialsBox", "SetScrollLook", "SetCardBox", "SetCardSolid", "SetArrowTextures",
    "SetValuePadding", "SetArrowTints",
    "SetTitleBlock", "SetCardTop", "SetTabBar", "SetUnderline", -- UI design system story 3's setters too
    -- UI design system story 8: its setters, and story 1's and 2's button setters the list missed
    "StyleFlat", "SetFrame", "StyleBoxText", "SetFaceTints", "SetPressedColor", "SetIconBack", "SetMaterials",
    -- UI design system story 9: the new kinds' setters (and the UMG calls they make with look values)
    "StyleBox", "SetOutline", "SetPlates", "SetBadgeLook", "SetBarLook", "SetThrobberLook", "SetTipLook", "SetCardFlat",
    "SetDesiredSizeOverride", "SetWidthOverride", "SetHeightOverride", "SetMaxDesiredWidth", "SetRenderTransformAngle",
    "SetNumberOfPieces", "SetPeriod", "SetRadius" }) do
    local NUM = "%d*%.?%d*[1-9][%d%.]*%s*[,%)]"
    PATTERNS[#PATTERNS + 1] = { n .. "%(%s*" .. NUM, "a look literal (" .. n .. ")" }
    PATTERNS[#PATTERNS + 1] = { n .. "%([^%)]-,%s*" .. NUM, "a look literal (" .. n .. ")" }
end
local function uiFiles()
    local list = {}
    local p = io.popen((package.config:sub(1, 1) == "\\" and 'dir /b /s "' .. ROOT:gsub("/", "\\") .. '\\lua\\pkg\\ui\\*.lua"')
        or ('find "' .. ROOT .. '/lua/pkg/ui" -name "*.lua"'))
    if p then
        for line in p:lines() do
            line = line:gsub("%c+$", "")
            if line ~= "" then list[#list + 1] = (line:gsub("\\", "/")) end
        end
        p:close()
    end
    return list
end
do
    local files = uiFiles()
    ok(#files >= 25, "lint: the ui modules were found", #files)
    local found = {}
    for _, path in ipairs(files) do
        local rel = path:match("lua/pkg/ui/.+$") or path
        if not rel:match("/theme%.lua$") then
            local f = io.open(path, "rb")
            local code = strip(f:read("a"))
            f:close()
            local ln = 0
            for line in (code .. "\n"):gmatch("([^\n]*)\n") do
                ln = ln + 1
                for _, pat in ipairs(PATTERNS) do
                    if line:find(pat[1]) then
                        local key = rel .. ":" .. ln
                        if not ALLOW[key] then found[#found + 1] = key .. " " .. pat[2] .. ": " .. line:gsub("^%s+", ""):sub(1, 100) end
                        break
                    end
                end
            end
        end
    end
    ok(#found == 0, "lint: no font-size, colour or padding literal in lua/pkg/ui outside theme.lua", "\n  " .. table.concat(found, "\n  "))
    -- the lint finds what it looks for
    local probe = strip('local c = { r = 0.5, g = 1, b = 1, a = 1 } -- r = 9\nw:SetFontObject(font, 18)\nlocal s = "Left = 4"\nx:SetPadding({ Left = 8 })')
    local hits = 0
    for line in (probe .. "\n"):gmatch("([^\n]*)\n") do
        for _, pat in ipairs(PATTERNS) do if line:find(pat[1]) then hits = hits + 1 break end end
    end
    ok(hits == 3, "lint: a probe's colour, size and padding literals are found; comments and strings are not", hits)
    -- UI design system story 2: a literal in each new setter is found; token arguments are not
    local probes = {
        "w:SetBackgroundBox(m, t.r, t.g, t.b, t.a, 0, 128, b.h, b.margin)", "w:SetMaterialsBox(n, h, t.r, t.g, t.b, t.a, l, tp, r, b, mh, bx.w, 44, bx.margin)",
        "w:SetScrollLook(tr.r, tr.g, tr.b, 0.35, n.r)", "w:SetCardBox(mat, t.r, t.g, t.b, t.a, 128, b.h, b.margin)", "w:SetCardSolid(0.012, bg.g, bg.b, bg.a)",
        "w:SetArrowTextures(l, r, 14, s.h, t.r)", "w:SetValuePadding(12, vp.t, vp.r, vp.b)", "w:SetValuePadding(vp.l, vp.t, 12, vp.b)",
        "w:SetArrowTints(h.r, h.g, h.b, 0.1, q.r)",
    }
    local clean = { "w:SetBackgroundBox(mat, t.r, t.g, t.b, t.a, pad, b.w, b.h, b.margin)", "w:SetValuePadding(vp.l, vp.t, vp.r, vp.b)",
        "w:SetEndMode(ch.ends == \"collapse\")", "w:SetSounds(p, h)" }
    local function hit(line) for _, pat in ipairs(PATTERNS) do if line:find(pat[1]) then return true end end return false end
    local miss = {}
    for _, l in ipairs(probes) do if not hit(l) then miss[#miss + 1] = l end end
    for _, l in ipairs(clean) do if hit(l) then miss[#miss + 1] = "(clean) " .. l end end
    ok(#miss == 0, "lint: each story 2 setter's literal is found, its token arguments are not", table.concat(miss, " | "))
    -- UI design system story 3: the panel's and the text box's setters likewise
    local probes3 = { "w:SetTitleBlock(et, tt, ef, 15, ec.r, ec.g, ec.b, ec.a, tf, tr.size, tc.r, tc.g, tc.b, tc.a, pt.titleLeft, pt.titleTop, gap)",
        "w:SetTitleBlock(et, tt, ef, er.size, ec.r, ec.g, ec.b, ec.a, tf, tr.size, tc.r, tc.g, tc.b, tc.a, 72, pt.titleTop, gap)",
        "w:SetCardTop(168, bodyH)", "w:SetTabBar(78, d.r, d.g, d.b, d.a, pt.rule)", "w:SetTabBar(pt.tabBar, d.r, d.g, d.b, d.a, 1)",
        "w:SetUnderline(c.r, c.g, c.b, 0.5, tb.underlineH)" }
    local clean3 = { "w:SetTitleBlock(et, tt, ef, er.size, ec.r, ec.g, ec.b, ec.a, tf, tr.size, tc.r, tc.g, tc.b, tc.a, pt.titleLeft, pt.titleTop, gap)",
        "w:SetCardTop(L.card.t, bodyH)", "w:SetTabBar(pt.tabBar, d.r, d.g, d.b, d.a, pt.rule)", "w:SetUnderline(c.r, c.g, c.b, want and c.a or 0, tb.underlineH)" }
    local miss3 = {}
    for _, l in ipairs(probes3) do if not hit(l) then miss3[#miss3 + 1] = l end end
    for _, l in ipairs(clean3) do if hit(l) then miss3[#miss3 + 1] = "(clean) " .. l end end
    ok(#miss3 == 0, "lint: each story 3 setter's literal is found, its token arguments are not", table.concat(miss3, " | "))
    -- UI design system story 8: the new setters and the button setters the list missed
    local probes8 = { "w:StyleFlat(btn, 0.5, f.g)", "w:StyleFlat(btn, f.r, f.g, 2)", "w:SetFrame(fi.r, fi.g, fi.b, fi.a, o.r, o.g, o.b, o.a, 2)",
        "w:StyleBoxText(box, 1, c.g, c.b)", "w:SetFaceTints(n.r, n.g, n.b, 0.72, h.r)", "w:SetPressedColor(true, 0.7, c.g, c.b, c.a)",
        "w:SetIconBack(show, 0.01, c.g, c.b, c.a)", "w:SetMaterials(n, h, t.r, t.g, t.b, 0.52, l, tp, r, b, mh)" }
    local clean8 = { "w:StyleFlat(btn, table.unpack(args))", "w:SetFrame(fi.r, fi.g, fi.b, fi.a, o.r, o.g, o.b, o.a, f.outlineW)",
        "w:StyleBoxText(box, c.r, c.g, c.b, c.a, k.r, k.g, k.b, k.a, q.r, q.g, q.b, q.a)", "w:SetFaceTints(n.r, n.g, n.b, n.a, h.r, h.g, h.b, h.a, p.r, p.g, p.b, p.a)",
        "w:SetIconBack(show, c.r, c.g, c.b, c.a)", "w:SetPressedColor(true, c.r, c.g, c.b, c.a)" }
    local miss8 = {}
    for _, l in ipairs(probes8) do if not hit(l) then miss8[#miss8 + 1] = l end end
    for _, l in ipairs(clean8) do if hit(l) then miss8[#miss8 + 1] = "(clean) " .. l end end
    ok(#miss8 == 0, "lint: each story 8 setter's literal is found (and SetFaceTints, SetPressedColor, SetIconBack, SetMaterials), its token arguments are not", table.concat(miss8, " | "))
end

-- ---------------------------------------------------------------- UI design system story 3: the panel and text box tokens
do
    local NM, NU = TH.themes.nightmare, TH.themes["polar-night"]
    for _, th in ipairs({ NM, NU }) do
        local p = th.panel
        ok(p.titleLeft == 72 and p.titleTop == 42 and p.titleGap == 30 and p.w == 1500 and p.h == 876 and p.tabBar == 78 and p.rule == 1
            and p.bottomMargin == 36 and p.eyebrowGap == th.space.xs, th.name .. ": panel pins (DS_Panel x 1.5; titleGap at least 30)")
        ok(th.textbox.underlineH == th.focus.underline and th.textbox.underlineH == 2, th.name .. ": the text box underline is 2 units (focus.underline)")
    end
    local keys = {}
    for k in pairs(NM.panel) do keys[#keys + 1] = k end
    table.sort(keys)
    local keysU = {}
    for k in pairs(NU.panel) do keysU[#keysU + 1] = k end
    table.sort(keysU)
    ok(table.concat(keys, ",") == table.concat(keysU, ",") and table.concat(keys, ",") == "bottomMargin,eyebrowGap,h,rule,tabBar,titleGap,titleLeft,titleTop,w",
        "panel: the same keys in both themes", table.concat(keys, ","))
    for _, k in ipairs({ "titleLeft", "titleTop", "titleGap", "w", "h", "tabBar", "rule", "bottomMargin" }) do
        ok(NM.panel[k] == NU.panel[k], "panel: " .. k .. " is the same in both themes")
    end
    -- UI design system story 8: polar-night's text box focus is its accent frame, so its underline is alpha 0 too
    ok(NU.textbox.underline.r == NU.color.accent.r and NU.textbox.underline.a == 0, "story 8 polar-night: the text box underline is alpha 0 (the frame is its focus)")
    ok(NM.textbox.underline.a == 0, "nightmare: no underline (alpha 0: its focus is the game's selection material)")
end

-- ---------------------------------------------------------------- UI design system story 8: button and text box styles
do
    local NM, NU = TH.themes.nightmare, TH.themes["polar-night"]
    local STATES = { "normal", "hover", "pressed", "focused", "disabled" }
    for _, th in ipairs({ NM, NU }) do
        for _, v in ipairs({ "standard", "primary" }) do
            for _, st in ipairs(STATES) do
                local s = th.buttonStyle[v][st]
                ok(s and type(s.material) == "string" and type(s.face) == "table" and type(s.outline) == "table" and type(s.outlineW) == "number"
                    and type(s.label) == "table" and type(s.shift) == "number", th.name .. " buttonStyle." .. v .. "." .. st .. " = { material, face, outline, outlineW, label, shift }")
            end
        end
        for _, k in ipairs({ "frame", "frameFocused", "frameDisabled" }) do
            local f = th.textboxStyle[k]
            ok(f and type(f.fill) == "table" and type(f.outline) == "table" and type(f.outlineW) == "number", th.name .. " textboxStyle." .. k)
        end
        for _, k in ipairs({ "text", "caret", "selection", "disabled", "hintInk" }) do
            ok(type(th.textboxStyle[k]) == "table" and type(th.textboxStyle[k].r) == "number", th.name .. " textboxStyle." .. k)
        end
        for _, k in ipairs({ "sunken", "disabled", "primary", "primaryHover", "primaryPressed", "primaryInk", "hintInk" }) do
            ok(type(th.color[k]) == "table" and type(th.color[k].r) == "number", th.name .. " color." .. k)
        end
    end
    -- polar-night: the Design Notes' table (board DS_ButtonsTextbox)
    local S, P = NU.buttonStyle.standard, NU.buttonStyle.primary
    local function st(s, face, outlineHex, w, labelHex, shift)
        return hexIs(s.face, face) and (outlineHex and hexIs(s.outline, outlineHex) or s.outline.a == 0) and s.outlineW == w
            and hexIs(s.label, labelHex) and s.shift == (shift or 0) and s.material == "none"
    end
    ok(st(S.normal, "#1d2023", "#666d74", 1, "#cfd6dc"), "polar-night standard normal: surface, control-frame 1, #cfd6dc")
    ok(st(S.hover, "#2c3034", "#6dd5ed", 2, "#ffffff") and st(S.focused, "#2c3034", "#6dd5ed", 2, "#ffffff"), "polar-night standard hover = focused: plate, accent 2, #ffffff")
    ok(st(S.pressed, "#141618", "#6dd5ed", 2, "#ffffff", 1), "polar-night standard pressed: sunken, accent 2, 1 unit lower")
    ok(st(S.disabled, "#141618", "#23262a", 1, "#6b737a"), "polar-night standard disabled: sunken, separator 1, #6b737a")
    ok(st(P.normal, "#eaeeed", nil, 0, "#101418"), "polar-night primary normal: #eaeeed, no outline, primaryInk #101418")
    ok(st(P.hover, "#ffffff", "#6dd5ed", 2, "#101418") and st(P.focused, "#ffffff", "#6dd5ed", 2, "#101418"), "polar-night primary hover = focused: #ffffff, accent 2")
    ok(st(P.pressed, "#cfd6dc", "#6dd5ed", 2, "#101418", 1), "polar-night primary pressed: #cfd6dc, accent 2, 1 lower")
    ok(st(P.disabled, "#3a3f44", nil, 0, "#858d95"), "polar-night primary disabled: divider, no outline, placeholder")
    ok(NU.controlFrames == true and NM.controlFrames == false, "controlFrames: polar-night on (the focused frame shows), nightmare off")
    -- primaryInk: at least 4.5:1 on the primary face, the token round trips through TH.ink
    local ink, ratio = TH.ink(NU.color.primary)
    ok(hexIs(NU.color.primaryInk, "#101418") and ratio >= 4.5 and TH.contrast(NU.color.primaryInk, NU.color.primary) >= 4.5,
        "polar-night primaryInk: #101418, at least 4.5:1 on #eaeeed", string.format("%.2f", ratio))
    ok(hexIs(ink, "#101418"), "primaryInk round trip: TH.ink(primary) is the token")
    for _, k in ipairs({ "hover", "pressed" }) do
        ok(TH.contrast(P[k].label, P[k].face) >= 4.5, "polar-night primary " .. k .. ": its ink at least 4.5:1 on its face")
    end
    -- hintInk: at the engine's 0.35 over the panel it draws the placeholder
    ok(TH.HINT_ALPHA == 0.35, "HINT_ALPHA: the engine's hint alpha (SlateEditableTextLayout.cpp:3579)")
    local h, pn, ph = NU.color.hintInk, NU.color.panel, NU.color.placeholder
    local back = { r = h.r * 0.35 + pn.r * 0.65, g = h.g * 0.35 + pn.g * 0.65, b = h.b * 0.35 + pn.b * 0.65 }
    ok(math.abs(back.r - ph.r) < 0.001 and math.abs(back.g - ph.g) < 0.001 and math.abs(back.b - ph.b) < 0.001,
        "polar-night hintInk round trip: hintInk at 0.35 over the panel is the placeholder #858d95")
    ok(NU.textboxStyle.hint == "derived" and NM.textboxStyle.hint == "text" and rgbIs(NM.textboxStyle.hintInk, 0.82, 0.85, 0.84),
        "hint: polar-night derived; nightmare the engine's own (hintInk is its text colour)")
    local clamped, good = TH.hintOf(TH.srgb("#ffffff"), TH.srgb("#000000"))
    ok(good == false and clamped.r == 1, "hintOf: a placeholder out of reach is clamped and reported")
    -- the text box tokens (Design Notes)
    local T = NU.textboxStyle
    ok(T.frame.fill.a == 0 and hexIs(T.frame.outline, "#666d74") and T.frame.outlineW == 1, "polar-night text box frame: no fill, control-frame 1")
    ok(T.frameOnBand.fill.a == 0 and hexIs(T.frameOnBand.outline, "#eaeeed") and T.frameOnBand.outlineW == 1, "polar-night text box frame on plate or the focused row band: strong (control-frame is 2.54:1 there)")
    ok(T.frameFocused.fill.a == 0 and hexIs(T.frameFocused.outline, "#6dd5ed") and T.frameFocused.outlineW == 1 and T.frame.outlineW == T.frameFocused.outlineW and T.frameDisabled.outlineW == T.frame.outlineW, "polar-night text box focused: accent, the same 1-unit width as normal and disabled (story 14: hover changes colour only)")
    ok(hexIs(T.frameDisabled.outline, "#23262a") and T.frameDisabled.outlineW == 1, "polar-night text box disabled: separator 1")
    ok(hexIs(T.text, "#ffffff") and hexIs(T.caret, "#ffffff") and hexIs(T.disabled, "#6b737a") and hexIs(T.selection, "#6dd5ed", 0.40),
        "polar-night text box: value #ffffff, caret #ffffff, disabled #6b737a, selection the accent at 0.40")
    -- nightmare: the game's measured values (3.3), primary = standard; the text box as built
    local N = NM.buttonStyle.standard
    ok(N.normal.material == "strip" and near(N.normal.face.a, 0.72) and N.hover.material == "selection" and near(N.hover.face.a, 1.0)
        and N.focused.material == "selection" and near(N.focused.face.a, 1.0) and N.pressed.material == "selection" and near(N.pressed.face.a, 0.82)
        and N.disabled.material == "strip" and near(N.disabled.face.a, 0.20) and N.pressed.shift == 1,
        "nightmare buttons: the strip 0.72, selection 1.0 hovered or focused, 0.82 pressed, the strip 0.20 disabled")
    ok(NM.type.button.font == "ExtraBold" and NM.type.button.size == 22, "nightmare: ExtraBold 22 labels")
    local same = true
    for _, k in ipairs(STATES) do
        local a, b = NM.buttonStyle.standard[k], NM.buttonStyle.primary[k]
        if a.material ~= b.material or not rgbIs(a.face, b.face.r, b.face.g, b.face.b, b.face.a) then same = false end
    end
    ok(same, "nightmare: primary equals standard")
    ok(NM.textboxWidth == 320 and NM.textboxPad.x == 8 and NM.textboxPad.y == 4 and NU.textboxWidth == 320 and NM.disabledOpacity == 0.45,
        "story 8: the moved literals (textboxWidth, textboxPad, disabledOpacity) keep their values")
    ok(rgbIs(NM.button, 0.10, 0.10, 0.10, 0.85) and rgbIs(NM.buttonHover, 0.24, 0.24, 0.24, 0.90) and rgbIs(NM.buttonPressed, 0.04, 0.04, 0.04, 0.95),
        "story 8: nightmare's plain faces moved into its tokens, unchanged")
    ok(hexIs(NU.button, "#1d2023") and hexIs(NU.buttonHover, "#6dd5ed") and hexIs(NU.buttonPressed, "#6dd5ed"), "story 8: polar-night's plain faces unchanged")
end
-- an accent swap recolours the frames and the selection (the theme's source with the one hex swapped)
do
    local f = io.open(ROOT .. "/lua/pkg/ui/theme.lua", "rb")
    local src = f:read("a")
    f:close()
    src = src:gsub('local N_ACCENT = srgb%("#6dd5ed"%)', 'local N_ACCENT = srgb("#d0443a")')
    local U = assert(load(src, "=theme-swapped8"))().themes["polar-night"]
    ok(hexIs(U.buttonStyle.standard.hover.outline, "#d0443a") and hexIs(U.buttonStyle.standard.focused.outline, "#d0443a")
        and hexIs(U.buttonStyle.primary.pressed.outline, "#d0443a"), "story 8 swap: the buttons' hover, focus and pressed frames recoloured")
    ok(hexIs(U.textboxStyle.frameFocused.outline, "#d0443a") and hexIs(U.textboxStyle.selection, "#d0443a", 0.40),
        "story 8 swap: the text box's focused frame and its selection (at 0.40) recoloured")
end

-- ---------------------------------------------------------------- UI design system story 9: the new kinds' tokens
do
    for _, k in ipairs({ "dropdown", "filterline", "badge", "tooltip", "progress", "spinner", "confirm" }) do
        ok(type(NM[k]) == "table" and type(NU[k]) == "table", "story 9: both themes have " .. k)
    end
    for _, lv in ipairs({ "neutral", "info", "warn", "error", "off" }) do
        for _, part in ipairs({ "ink", "border", "fill" }) do
            ok(type(NM.color.badge[lv][part]) == "table" and type(NU.color.badge[lv][part]) == "table", "story 9: color.badge." .. lv .. "." .. part .. " in both themes")
        end
    end
    ok(type(NM.color.track) == "table" and type(NU.color.fill) == "table", "story 9: color.track and color.fill")
    ok(TH.WORN_PANEL.name == "M_NN_WornPanel" and TH.HP_BAR.name == "hp_bar" and TH.HP_BAR_FILL.name == "hp_bar_fill"
        and NM.materials.wornPanel.pkg == "/Game/Graphics/MainMenu/Styles/Remaster/M_NN_WornPanel", "story 9: the game's assets by path (worn panel, hp_bar, hp_bar_fill)")
    ok(NU.font.Bold.pkg == "/Game/Fonts/Remaster/AlumniSans-Bold_Font", "story 9: the Bold face (the polar-night confirm's title)")
    -- polar-night: the Design Notes table (game units = mockup px x 1.125; hex)
    local d, l = NU.dropdown, NU.dropdown.list
    ok(d.height == 34 and d.value.size == 18 and hexIs(d.value.color, "#eaeeed") and hexIs(d.count.color, "#9aa3ab") and hexIs(d.chevron.tint, "#cfd6dc")
        and d.face == "flat" and d.chevron.art == "chevron", "story 9 polar-night drop-down: 34 high, value 18 #eaeeed, count #9aa3ab, core's chevron #cfd6dc, story 8's flat face")
    ok(hexIs(l.fill, "#1d2023") and hexIs(l.outline, "#3a3f44") and l.outlineW == 1 and l.optionH == 28 and l.label.size == 17
        and hexIs(l.current.band, "#2c3034") and hexIs(l.current.ink, "#ffffff") and hexIs(l.focus.band, "#22262a") and hexIs(l.focus.bar, "#6dd5ed")
        and l.focus.barW == 2 and hexIs(l.empty, "#6b737a") and l.visible == 12 and l.backdrop.a == 0,
        "story 9 polar-night list: #1d2023 in a 1-unit divider, 28-high options in 17, current on #2c3034, focus #22262a + 2-unit accent bar, empty #6b737a, 12 shown, no scrim")
    ok(NU.filterline.font.size == 16 and hexIs(NU.filterline.font.color, "#cfd6dc") and hexIs(NU.filterline.number.color, "#ffffff")
        and hexIs(NU.filterline.plate.fill, "#2c3034"), "story 9 polar-night filter line: 16 #cfd6dc, white numbers, #2c3034 plates")
    local B = NU.badge.levels
    ok(hexIs(B.neutral.ink, "#cfd6dc") and hexIs(B.neutral.border, "#5a6168") and hexIs(B.neutral.fill, "#1d2023")
        and hexIs(B.warn.ink, "#f3dfa8") and hexIs(B.warn.border, "#7a6124") and hexIs(B.warn.fill, "#3b2f14")
        and hexIs(B.error.ink, "#f6c7c0") and hexIs(B.error.border, "#8a3b33") and hexIs(B.error.fill, "#3d1a17")
        and hexIs(B.info.ink, "#cfe2f6") and hexIs(B.info.border, "#2f5a85") and hexIs(B.info.fill, "#1d3550")
        and hexIs(B.off.ink, "#9aa3ab") and hexIs(B.off.border, "#3a3f44") and B.off.fill.a == 0, "story 9 polar-night badges: the draft table")
    ok(NU.tooltip.widget == "core" and hexIs(NU.tooltip.fill, "#1d2023") and hexIs(NU.tooltip.outline, "#3a3f44") and NU.tooltip.padX == 11 and NU.tooltip.padY == 9
        and NU.tooltip.maxWidth == 281 and NU.tooltip.font.size == 17 and hexIs(NU.tooltip.font.color, "#cfd6dc"), "story 9 polar-night tooltip: #1d2023, divider 1, 11/9, max 281, 17 #cfd6dc")
    ok(NU.progress.height == 7 and hexIs(NU.progress.track, "#2a2d30") and hexIs(NU.progress.fill, "#eaeeed") and NU.progress.segGap == 3 and not NU.progress.trackTexture
        and not NU.progress.fillTexture,
        "story 9 polar-night progress: 7 high, #2a2d30 under #eaeeed, segments 3 apart")
    ok(NU.spinner.pieces == 8 and near(NU.spinner.period, 1.2) and hexIs(NU.spinner.tint, "#eaeeed") and NU.spinner.radius * 2 == 25 and NU.spinner.round,
        "story 9 polar-night spinner: 8 flat dots, period 1.2, #eaeeed, 25 across")
    local cf = NU.confirm
    ok(hexIs(cf.fill, "#17191b") and hexIs(cf.outline, "#3a3f44") and cf.padX == 18 and cf.padY == 16 and cf.title.font == "Bold" and cf.title.size == 25
        and cf.align == "left" and cf.body.size == 18 and hexIs(cf.body.color, "#cfd6dc") and cf.buttons == "right" and cf.hints,
        "story 9 polar-night confirm: #17191b in a divider frame, 18/16, title Bold 25 left, body 18 #cfd6dc, buttons right, key hints")
    -- nightmare: the game's looks (docs/game-ui-components.md), derived where the game has none
    local nd, nl = NM.dropdown, NM.dropdown.list
    ok(nd.face == "strip" and nd.value.font == "Medium" and nd.value.size == 22 and rgbIs(nd.value.color, 0.82, 0.85, 0.84) and nd.count.size == 20
        and nd.chevron.art == "arrow" and nd.chevron.angle == 90 and near(nd.chevron.tint.a, 0.72) and near(nd.chevron.hot.a, 1.0),
        "story 9 nightmare drop-down: the strip face, Medium 22, count Medium 20, arrow_right turned down at 0.72 / 1.0")
    ok(nl.material == "wornPanel" and nl.optionH == 44 and nl.label.size == 22 and nl.focus.face == "selection" and rgbIs(nl.current.outline, 0.89, 0.94, 0.94)
        and NM.brush.wornPanel.on and near(NM.brush.wornPanel.margin, 0.22), "story 9 nightmare list: M_NN_WornPanel Box .22, 44-high Medium 22 options, focus the selection, current outlined")
    ok(NM.tooltip.widget == "game" and NM.tooltipWidget.name == "W_ToolTip3_C", "story 9 nightmare tooltip: the game's W_ToolTip3_C")
    ok(NM.progress.trackTexture and not NM.progress.fillTexture and NM.progress.height == 12 and rgbIs(NM.progress.track, 0.026241, 0.026241, 0.026241, 0.501961) and rgbIs(NM.progress.fill, 0.82, 0.85, 0.84)
        and NM.progress.segGap == 4, "story 9 nightmare progress: hp_bar under its tint, the fill flat in the light text colour (decision 1; hp_bar_fill is red), 12 high")
    ok(NM.spinner.pieces == 25 and near(NM.spinner.period, 5.946) and rgbIs(NM.spinner.tint, 0, 0, 0) and rgbIs(NM.spinner.outline, 1, 1, 1) and NM.spinner.outlineW == 1
        and not NM.spinner.round, "story 9 nightmare spinner: the menus' throbber (25, 5.946, black, outline 1 white, corner 3)")
    ok(rgbIs(NM.confirm.scrim, 0.0015, 0.002, 0.0025, 0.8) and NM.confirm.material == "wornPanel" and NM.confirm.padX == 32 and NM.confirm.title.font == "ExtraBold"
        and NM.confirm.title.size == 36 and NM.confirm.body.font == "SemiBold" and NM.confirm.body.size == 22 and NM.confirm.wrap == 600 and NM.confirm.align == "center"
        and NM.confirm.buttons == "center" and not NM.confirm.hints, "story 9 nightmare confirm: W_MainFrame_C's scrim, worn panel 32, ExtraBold 36 / SemiBold 22 centred, wrap 600")
    ok(NM.badge.levels.neutral.fill.a == 0 and NM.badge.outlineW == 1 and NM.badge.font.case == "upper" and NM.badge.font.size == 18
        and rgbIs(NM.badge.levels.warn.ink, NM.color.banner.warn.ink.r, NM.color.banner.warn.ink.g, NM.color.banner.warn.ink.b),
        "story 9 nightmare badges: derived (decision 3): no fill, a 1-unit outline, SemiBold 18 caps, the banner inks")
    -- inks on fills reach 4.5:1 (build() names a miss in TH.problems)
    local miss = {}
    for _, p in ipairs(TH.problems) do miss[#miss + 1] = p end
    ok(#miss == 0, "story 9: every ink on its fill reaches 4.5:1", table.concat(miss, "; "))
    for _, lv in ipairs({ "neutral", "info", "warn", "error" }) do
        local b = NU.badge.levels[lv]
        ok(TH.contrast(b.ink, b.fill) >= 4.5, "story 9: the polar-night " .. lv .. " badge's ink on its fill >= 4.5:1", string.format("%.2f", TH.contrast(b.ink, b.fill)))
    end
    ok(TH.contrast(NU.dropdown.list.current.ink, NU.dropdown.list.current.band) >= 4.5 and TH.contrast(NU.tooltip.font.color, NU.tooltip.fill) >= 4.5,
        "story 9: the current option's ink on its plate and the tooltip's text on its card >= 4.5:1")
end
-- story 9: an accent swap recolours the drop-down's focus frame and the option's focus bar
do
    local f = io.open(ROOT .. "/lua/pkg/ui/theme.lua", "rb")
    local src = f:read("a")
    f:close()
    src = src:gsub('local N_ACCENT = srgb%("#6dd5ed"%)', 'local N_ACCENT = srgb("#d0443a")')
    local T2 = assert(load(src, "=theme-swapped9"))()
    local U = T2.themes["polar-night"]
    ok(hexIs(U.dropdown.list.focus.bar, "#d0443a"), "story 9 swap: the open list's focus bar recoloured")
    local args = T2.flatArgs(U.buttonStyle.standard, true)
    -- the focused normal state's outline is args 5..8 (face 1..4, outline 5..8, width 9)
    ok(hexIs({ r = args[5], g = args[6], b = args[7], a = args[8] }, "#d0443a") and args[9] == 2, "story 9 swap: the drop-down's focus (and open) frame recoloured, 2 units")
end

-- story 47: the game's World Settings tabs' look
do
    local nt, mt = TH.themes["polar-night"].gameScreen.tab, TH.themes.nightmare.gameScreen
    ok(type(nt) == "table" and nt.hover and nt.pressed and nt.idle and nt.hot and nt.selected and nt.underline and nt.underlineH > 0 and nt.font and nt.font.font and nt.font.size,
        "story 47: polar-night's gameScreen.tab has the faces, inks, underline and font")
    ok(nt.hover.a > 0 and nt.hover.a < 1 and nt.pressed.a == 1 and mt.frame == false, "story 47: hover is a translucent plate, pressed the plate; nightmare has no frame (tabs not written)")
end

print(string.format("theme_test: %d passed, %d failed", pass, failN))
if failN > 0 then os.exit(1) end
