-- Core's themes (UI design system story 1): every look value core.ui draws with, as named token sets, so a window's
-- theme switches every element's sizes, colours and backgrounds with no per-screen code. Two themes ship:
--   nightmare  the game's own UI, from the game measurements in the workspace's docs/game-ui-components.md (3.3-3.16
--              and the gap table); the default for any window or element that names no theme
--   polar-night  the approved Mod UI Mockups (board DS_Tokens): flat panels, Alumni Sans, one cyan accent (red is only for errors)
-- Every component reads only the resolved theme of its element (common.lua C.themeOf). Values are plain numbers:
-- sizes in canvas units on a 1080-tall canvas, colours linear { r, g, b, a } (sRGB hex goes through M.srgb, the one
-- conversion). Read-only for callers: core.ui.theme.get(name) returns a deep copy; nothing registers or changes a
-- theme at runtime (no theme files in v1).
--
-- Each theme has the same keys (theme_test checks it):
--   name, flat (true: solid colours, no game materials)
--   font     { ExtraBold, SemiBold, Medium, Regular }: asset paths (package and asset name, AssetRegistryHelpers:GetAsset)
--   type     roles { windowTitle, eyebrow, tab, rowTitle, value, body, meta, caption, button, keyHint }, each
--            { font, size, color, case ("upper" | "none"), tracking (Slate letter spacing, 1/1000 em) }; tab and button
--            also hot (hover / focus) and tab selected
--   color    { text, strong, hot, dim, placeholder, accent, accentInk, divider, separator, ["control-frame"], panel, surface, plate,
--            rowFocus, custom, ok, error, banner = { info, warn, error, paused } = { bg, border, ink }; story 8: sunken,
--            disabled, primary, primaryHover, primaryPressed, and the derived primaryInk and hintInk }
--   space    { xs, s, m, l, xl, xxl }; gap and padding names map to it (gapUnits, padUnits)
--   focus    { underline, chipPad }; hover, pressed: the hover and pressed looks
--   and the component tables every module reads (window, tabs, hints, notice, marker, reorder, icons, checkbox,
--   controls, button faces, the focus chip and band, ...), derived from the tokens above; story 2 (CAP-7): scroll,
--   window.material, brush, choice and sound (see build()); story 3 (CAP-2, CAP-3): panel (the standard panel's
--   geometry) and textbox (the focus underline); story 5 (CAP-6): gameScreen (a game screen restyled in place);
--   story 8 (CAP-1): buttonStyle, textboxStyle and controlFrames (every state of a button and a text box; build()).
-- Nucleus additions the game doesn't have (the focused-row band, the focus chip, the tab underline, the drag line) keep
-- their code paths in nightmare but are alpha 0, and its keyboard and pad focus is the game's selection material.
local M = {}

-- ---------------------------------------------------------------- colour helpers

local function lin(c)
    c = c / 255
    if c <= 0.04045 then return c / 12.92 end
    return ((c + 0.055) / 1.055) ^ 2.4
end
local function round4(x) return math.floor(x * 10000 + 0.5) / 10000 end
-- srgb("#rrggbb"[, a]) -> the linear colour { r, g, b, a } (a default 1): ((c/255 + 0.055) / 1.055)^2.4, the one
-- conversion every mockup hex goes through. Raises on a malformed hex (theme data only, never caller input).
function M.srgb(hex, a)
    local r, g, b = tostring(hex):match("^#(%x%x)(%x%x)(%x%x)$")
    if not r then error("theme.srgb: not a #rrggbb colour: " .. tostring(hex), 2) end
    return { r = round4(lin(tonumber(r, 16))), g = round4(lin(tonumber(g, 16))), b = round4(lin(tonumber(b, 16))), a = a or 1 }
end
local srgb = M.srgb
local function enc(v) -- lin's inverse: a linear channel as drawn, 0..1
    if v <= 0.0031308 then return v * 12.92 end
    return 1.055 * v ^ (1 / 2.4) - 0.055
end
-- Design language story 49: Slate draws the text and images of a disabled widget at this share of their alpha
-- (SlateElementPixelShader.usf, DrawDisabledEffect); a button's Disabled face brush is drawn as it is.
M.SLATE_DISABLED_ALPHA = 0.45
-- The foreground to give Slate so that a disabled label is drawn as want on the opaque face (Slate blends the drawn,
-- sRGB values); each channel clamped to what a colour can hold.
function M.disabledForeground(want, face)
    local function ch(w, f)
        local d = enc(f) + (enc(w) - enc(f)) / M.SLATE_DISABLED_ALPHA
        return round4(lin(math.max(0, math.min(1, d)) * 255))
    end
    return { r = ch(want.r, face.r), g = ch(want.g, face.g), b = ch(want.b, face.b), a = want.a }
end
local function rgba(r, g, b, a) return { r = r, g = g, b = b, a = a == nil and 1 or a } end -- an already linear colour
local function copy(c) return { r = c.r, g = c.g, b = c.b, a = c.a } end
local function alpha(c, a) return { r = c.r, g = c.g, b = c.b, a = a } end
M.WHITE = rgba(1, 1, 1, 1)
M.INK_DARK = srgb("#101418") -- the dark ink candidate (the panel as drawn in the VM shot of core story 41)
-- Release 15 polish story 8: the Journal's paper as drawn in the game (V8.3.8 shots at 1920x1080, pixel readings): its lightest
-- area and the darkest worn area under printed text. The paper-ink roles are checked against both.
M.paper = { lightest = srgb("#e7ebef"), worn = srgb("#b5b6bd") }

-- WCAG relative luminance of a linear colour, and the contrast ratio of two.
local function luminance(c) return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b end
function M.contrast(a, b)
    local la, lb = luminance(a), luminance(b)
    if la < lb then la, lb = lb, la end
    return (la + 0.05) / (lb + 0.05)
end
-- ink(accent) -> ink, ratio, ok: whichever of white or #101418 contrasts more with the accent (white on a tie); ok when
-- the ratio is at least 4.5:1 (when neither reaches it the theme is built anyway and M.problems names it; core.ui logs
-- one WARN).
M.MIN_CONTRAST = 4.5
function M.ink(accent)
    local w, d = M.contrast(accent, M.WHITE), M.contrast(accent, M.INK_DARK)
    local ink, ratio = M.WHITE, w
    if d > w then ink, ratio = M.INK_DARK, d end
    return copy(ink), ratio, ratio >= M.MIN_CONTRAST
end
M.problems = {} -- strings: a theme whose accent ink is under 4.5:1 (core.ui logs each once)
-- UI design system story 8: the engine draws an EditableText's hint in the text's own colour at a fixed alpha of 0.35
-- (UE 5.6 Slate/Private/Widgets/Text/SlateEditableTextLayout.cpp:3579, SEditableTextLayout::OnPaint). A text box shows
-- its placeholder in color.placeholder by drawing its text in hintInk while it is empty: the colour that, at this alpha
-- over the panel, gives the placeholder.
M.HINT_ALPHA = 0.35
-- hintOf(placeholder, under) -> ink, ok: per channel (p - (1 - 0.35) * u) / 0.35; ok false when a channel falls outside
-- 0..1 (then clamped: the placeholder can't be reached over that colour).
function M.hintOf(p, u)
    local a, good = M.HINT_ALPHA, true
    local function ch(x, y)
        local v = (x - (1 - a) * y) / a
        if v < 0 or v > 1 then good = false end
        return math.max(0, math.min(1, round4(v)))
    end
    return { r = ch(p.r, u.r), g = ch(p.g, u.g), b = ch(p.b, u.b), a = 1 }, good
end

-- ---------------------------------------------------------------- shared data (not look values)

local FONT_DIR = "/Game/Fonts/Remaster/AlumniSans-"
local function fontPath(face) return { pkg = FONT_DIR .. face .. "_Font", name = "AlumniSans-" .. face .. "_Font" } end
local FONTS = { ExtraBold = fontPath("ExtraBold"), SemiBold = fontPath("SemiBold"), Medium = fontPath("Medium"),
    Regular = fontPath("Regular"),
    Bold = fontPath("Bold") } -- UI design system story 9: the Polar Night confirm dialog's title
local MATERIALS = {
    strip     = { pkg = "/Game/Graphics/MainMenu/Styles/Remaster/M_NN_WornStrip", name = "M_NN_WornStrip" },
    selection = { pkg = "/Game/Graphics/MainMenu/Styles/Remaster/M_NN_CinematicSelection", name = "M_NN_CinematicSelection" },
    -- UI design system story 2: the worn panel of the game's Settings pane, a nightmare window's card (loaded lazily)
    panel     = { pkg = "/Game/Graphics/MainMenu/Styles/Remaster/M_NN_WornPanel1", name = "M_NN_WornPanel1" },
    -- UI design system story 9: the worn panel of the game's tooltips and dialogs (W_ToolTip3_C, W_MainFrame_C), a
    -- nightmare drop-down's open list and confirm dialog card (loaded lazily)
    wornPanel = { pkg = "/Game/Graphics/MainMenu/Styles/Remaster/M_NN_WornPanel", name = "M_NN_WornPanel" },
}
-- UI design system story 9: the HUD's health bar textures, a nightmare progress bar's track and fill (3.14; by path at
-- runtime, never shipped, each on the workspace's tools/diff-dumps.watch.json; loaded lazily)
local BARS = {
    track = { pkg = "/Game/Graphics/ForstbiteSystem/Textures/hp_bar", name = "hp_bar" },
    fill  = { pkg = "/Game/Graphics/ForstbiteSystem/Textures/hp_bar_fill", name = "hp_bar_fill" },
}
M.WORN_PANEL, M.HP_BAR, M.HP_BAR_FILL = MATERIALS.wornPanel, BARS.track, BARS.fill
M.bars = BARS
-- UI design system story 2: the game's UI sounds (3.3, 3.18) and the selector's arrow textures (3.9), by path at
-- runtime and never shipped (each in the workspace's tools/diff-dumps.watch.json). Loaded lazily (assets.lua).
local SOUNDS = {
    pressed = { pkg = "/Game/Hyper/ResourcePack/Sounds/UI_Sounds/mouse_click_pressed", name = "mouse_click_pressed" },
}
local ARROWS = {
    left  = { pkg = "/Game/Graphics/MainMenu/Components/textures/arrow_left", name = "arrow_left" },
    right = { pkg = "/Game/Graphics/MainMenu/Components/textures/arrow_right", name = "arrow_right" },
}
M.sounds, M.arrows = SOUNDS, ARROWS
M.roleNames = { "body", "button", "caption", "eyebrow", "keyHint", "meta", "rowTitle", "tab", "value", "windowTitle" }
-- style.font's names before the type scale (story 21), mapped to roles.
M.fontAlias = { title = "windowTitle", heading = "rowTitle", body = "body", small = "meta" }
M.textFontNames = { "title", "heading", "body", "small" }
M.spaceNames = { "xs", "s", "m", "l", "xl", "xxl" }
-- Gap and padding names on the space scale (story 9's tight 8 / normal 16 / loose 32 and core story 27's compact 4 are
-- nightmare's s / l / xxl / xs; padding none / tight / normal / loose are 0 / xs / s / m).
M.gapSpace = { compact = "xs", tight = "s", normal = "l", loose = "xxl" }
M.padSpace = { none = false, tight = "xs", normal = "s", loose = "m" }

-- Story 24: images and icons. Core's own icons are white on transparent 128x128 textures in core's pak
-- (/Game/Mods/<Core>/Icons/T_<Key in CamelCase>), tinted at runtime; key -> asset name.
local ICONS = {
    gear = "T_Gear", ["checkbox-on"] = "T_CheckboxOn", ["checkbox-off"] = "T_CheckboxOff",
    lock = "T_Lock", warning = "T_Warning", restart = "T_Restart",
    -- Mod Manager story 12 (core 0.21.0): where a mod runs (mod.json scope), and unknown.
    ["scope-host"] = "T_ScopeHost", ["scope-client"] = "T_ScopeClient", ["scope-host-plus"] = "T_ScopeHostPlus",
    ["scope-both"] = "T_ScopeBoth", ["scope-unknown"] = "T_ScopeUnknown",
    -- Core story 59 (core 0.37.0): the notice bar's info and error icons (warn uses warning). The row marker's dot
    -- (Icons/T_Dot) is no icon key: CoreGen puts it into WBP_<Core>Row itself.
    info = "T_Info", error = "T_Error",
}
M.iconNames = { "checkbox-off", "checkbox-on", "error", "gear", "info", "lock", "restart", "scope-both", "scope-client",
    "scope-host", "scope-host-plus", "scope-unknown", "warning" }
-- UI design system story 9: core's own art the new kinds draw, in core's pak beside the icons (Icons/T_<Name>) but no
-- icon key (an image or a button can't name them): the drop-down's chevron and tick (nightmare's chevron is the game's
-- arrow_right turned down) and the filter line's CLEAR glyphs (the R key; the right stick pressed). assets.lua "art:<key>".
M.coreArt = { chevron = "T_Chevron", tick = "T_Tick", ["glyph-r"] = "T_GlyphR", ["glyph-rs"] = "T_GlyphRs" }
-- The game's textures an image may name ({ game = <path> }), loaded by path at runtime and never shipped (each one is in
-- the workspace's tools/diff-dumps.watch.json). Path -> core's icon for the same meaning (shown when the texture can't
-- be loaded), or false when core has none.
M.gameTextures = {
    ["/Game/Graphics/MainMenu/Textures/checkbox_ticked.checkbox_ticked"] = "checkbox-on",
    ["/Game/Graphics/MainMenu/Textures/checkbox_unticked.checkbox_unticked"] = "checkbox-off",
    ["/Game/AntizeVOIPSystem/Widgets/Settings/T_Settings.T_Settings"] = "gear",
    ["/Game/HexTree/Widgets/reset-icon.reset-icon"] = "restart",
    ["/Game/HexTree/Textures/T_Question.T_Question"] = false,
}
M.gameTextureNames = {
    "/Game/Graphics/MainMenu/Textures/checkbox_ticked.checkbox_ticked",
    "/Game/Graphics/MainMenu/Textures/checkbox_unticked.checkbox_unticked",
    "/Game/AntizeVOIPSystem/Widgets/Settings/T_Settings.T_Settings",
    "/Game/HexTree/Widgets/reset-icon.reset-icon",
    "/Game/HexTree/Textures/T_Question.T_Question",
}
-- Core story 55: the glyphs, a subset of Kenney's Input Prompts 1.5A (CC0, art/glyphs/README.md), in core's pak as
-- /Game/Mods/<Core>/Glyphs/T_<name>. glyphs[device][key] -> the texture names a hint key shows (lbrb: two; b is
-- BACK's own: core's nav keys, Escape on the keyboard).
M.glyphs = {
    gamepad = { a = { "xbox_button_a" }, b = { "xbox_button_b" }, x = { "xbox_button_x" }, y = { "xbox_button_y" },
        lb = { "xbox_lb" }, rb = { "xbox_rb" }, lbrb = { "xbox_lb", "xbox_rb" }, dpad = { "xbox_dpad" } },
    -- UI design system story 39: no X and Y on the keyboard (no printable key but Q / E acts): an item's `kb` chip shows there
    keyboard = { a = { "keyboard_enter" }, b = { "keyboard_escape" },
        lb = { "keyboard_q" }, rb = { "keyboard_e" }, lbrb = { "keyboard_q", "keyboard_e" }, dpad = { "keyboard_arrows" } },
}
M.glyphNames = { "keyboard_arrows", "keyboard_e", "keyboard_enter", "keyboard_escape", "keyboard_q", "keyboard_x", "keyboard_y",
    "xbox_button_a", "xbox_button_b", "xbox_button_x", "xbox_button_y", "xbox_dpad", "xbox_lb", "xbox_rb" }
M.hintKeys = { "a", "dpad", "kb", "lb", "lbrb", "rb", "x", "y" } -- the keys a hint item names (b is BACK's own)
-- UI design system story 49: every keyboard key a hint item's `kb` may name, drawn as Kenney's CC0 key glyphs
-- (art/glyphs/keyboard_<texture>.png, core's pak): keyGlyphs[name] -> the texture name; keyLabels[name] -> the text a chip
-- shows when that glyph can't load. Names are lowercase words (the "+" joins keys, so the + key is "plus"). Kenney's own
-- names are the canonical ones; keyAliases are the short forms (story 39's del, f1 and f2 are plain keys now; its shiftdel
-- and ctrlf are combos, kbCombos).
M.keyGlyphs, M.keyLabels = {}, {}
do
    local function add(name, tex, label) M.keyGlyphs[name] = "keyboard_" .. tex M.keyLabels[name] = label end
    for c in ("abcdefghijklmnopqrstuvwxyz"):gmatch(".") do add(c, c, c:upper()) end
    for c in ("0123456789"):gmatch(".") do add(c, c, c) end
    for i = 1, 12 do add("f" .. i, "f" .. i, "F" .. i) end
    for _, d in ipairs({ "up", "down", "left", "right" }) do add("arrow_" .. d, "arrow_" .. d, d:sub(1, 1):upper() .. d:sub(2)) end
    for _, k in ipairs({ { "alt", "Alt" }, { "ctrl", "Ctrl" }, { "shift", "Shift" }, { "tab", "Tab" }, { "space", "Space" },
        { "enter", "Enter" }, { "return", "Return" }, { "escape", "Esc" }, { "backspace", "Backspace" }, { "delete", "Del" },
        { "insert", "Ins" }, { "home", "Home" }, { "end", "End" }, { "page_up", "PgUp" }, { "page_down", "PgDn" },
        { "capslock", "Caps" }, { "numlock", "NumLk" }, { "scroll_lock", "ScrLk" }, { "pause", "Pause" },
        { "printscreen", "PrtSc" }, { "function", "Fn" }, { "win", "Win" }, { "command", "Cmd" }, { "option", "Opt" },
        { "numpad_enter", "NumEnter" }, { "numpad_plus", "Num+" }, { "apostrophe", "'" }, { "asterisk", "*" },
        { "bracket_close", "]" }, { "bracket_open", "[" }, { "bracket_greater", ">" }, { "bracket_less", "<" },
        { "caret", "^" }, { "colon", ":" }, { "comma", "," }, { "equals", "=" }, { "exclamation", "!" }, { "minus", "-" },
        { "period", "." }, { "plus", "+" }, { "question", "?" }, { "quote", "\"" }, { "semicolon", ";" },
        { "slash_back", "\\" }, { "slash_forward", "/" }, { "tilde", "~" }, { "underscore", "_" } }) do
        add(k[1], k[1], k[2])
    end
end
-- Short names for a key (the glyph and the chip label are the canonical key's).
M.keyAliases = { del = "delete", ins = "insert", esc = "escape", pgup = "page_up", pgdn = "page_down",
    up = "arrow_up", down = "arrow_down", left = "arrow_left", right = "arrow_right", caps = "capslock",
    scrolllock = "scroll_lock", prtsc = "printscreen", fn = "function", windows = "win", cmd = "command", opt = "option" }
-- Story 39's combined names (a hint item's `kb` before it took any combo).
M.kbCombos = { shiftdel = { "shift", "delete" }, ctrlf = { "ctrl", "f" } }
M.kbMaxKeys = 3
M.kbMaxBytes = 40 -- a longer kb string is refused unread
-- The keys of a kb value (lowercased, aliases and legacy names resolved) or nil and why. Pure.
function M.parseKb(v)
    if type(v) ~= "string" then return nil, "not a string" end
    if #v < 1 or #v > M.kbMaxBytes then return nil, "1 to " .. M.kbMaxBytes .. " bytes" end
    local s = v:lower()
    if M.kbCombos[s] then return { table.unpack(M.kbCombos[s]) } end
    local keys, seen = {}, {}
    for part in (s .. "+"):gmatch("([^+]*)%+") do
        if part == "" then return nil, "empty key name (keys are joined by '+', the + key is 'plus')" end
        local k = M.keyAliases[part] or part
        if not M.keyGlyphs[k] then
            return nil, "unknown key '" .. (#part <= 20 and (part:gsub("[^%w_]", "?")) or "?") .. "'"
        end
        if seen[k] then return nil, "key '" .. part .. "' twice" end
        seen[k] = true
        keys[#keys + 1] = k
    end
    if #keys > M.kbMaxKeys then return nil, "at most " .. M.kbMaxKeys .. " keys" end
    return keys
end
-- The sorted canonical key names (error text and docs).
M.kbKeyNames = {}
for k in pairs(M.keyGlyphs) do M.kbKeyNames[#M.kbKeyNames + 1] = k end
table.sort(M.kbKeyNames)
-- Every glyph texture core's pak holds (the preloaded core set above and the key set): assets.lua's SPEC, build.ps1's pak check.
-- Only glyphNames is preloaded; a key glyph is loaded once a hint bar needs it (hints.lua).
M.allGlyphNames = {}
do
    local seen = {}
    for _, n in ipairs(M.glyphNames) do seen[n] = true M.allGlyphNames[#M.allGlyphNames + 1] = n end
    for _, n in pairs(M.keyGlyphs) do
        if not seen[n] then seen[n] = true M.allGlyphNames[#M.allGlyphNames + 1] = n end
    end
    table.sort(M.allGlyphNames)
end
-- Mod Manager story 4 (core 0.10.0): a checkbox shows the game's checkbox textures (falling back to core's
-- checkbox-on / checkbox-off icons when they can't be loaded).
M.checkboxOn = { game = "/Game/Graphics/MainMenu/Textures/checkbox_ticked.checkbox_ticked" }
M.checkboxOff = { game = "/Game/Graphics/MainMenu/Textures/checkbox_unticked.checkbox_unticked" }
-- Background preset names (story 8) and padding names, in their error-text order.
M.backgroundNames = { "none", "dim", "dark" }
M.paddingNames = { "none", "tight", "normal", "loose" }
M.paddingWithBackground = "normal" -- a style with a background but no padding never hugs its text
M.buttonPadding = "tight"         -- a plain-face button's padding name
M.panelDefault = { background = "dim", padding = "normal" } -- story 14: an unstyled panel is a visible box
M.listDefault = { background = "dim", padding = "normal" }  -- story 21: an unstyled list too
-- Core story 51 and the others: the game's widgets core reads live (by path at runtime, never shipped).
local WIDGETS = {
    sliderTemplate = { pkg = "/Game/Graphics/MainMenu/SettingsMenu", name = "SettingsMenu_C", sub = "WidgetTree.Slider" },
    tooltipWidget = { pkg = "/Game/HexTree/Widgets/Elements/W_ToolTip3", name = "W_ToolTip3_C" },
    enemyTooltipWidget = { pkg = "/Game/HexTree/Widgets/Elements/W_ToolTip_EnemySelect", name = "W_ToolTip_EnemySelect_C" },
    pickerWidget = { pkg = "/Game/Graphics/MainMenu/Components/MultipleSelectBox", name = "MultipleSelectBox_C" },
}

-- What the CoreGen widgets bake in (CoreGenCommandlet.cpp; story 55 kept the generator's defaults): core.ui sets a
-- theme's value through the child widget's own engine function only where it differs from these. boxText: the slider's
-- and the text box's EditableText colour (their Background's content tint draws a theme's colour from it);
-- focusTint: SetFocusLook's content tint on those; arrowHover / arrowPressed: a choice's arrow brushes (a Button's
-- background colour multiplies them); choiceMinWidth: the choice's Frame; boxPad / textboxPad: the EditableText's
-- slot padding; sliderGap: the space before the slider's number box; tabUnderline: WBP_<Core>Tab's underline height.
M.coreGen = {
    boxText = rgba(0.82, 0.85, 0.84, 1), focusTint = rgba(1.170732, 1.141176, 1.119048, 1),
    arrowHover = rgba(1, 1, 1, 0.10), arrowPressed = rgba(1, 1, 1, 0.18),
    choiceMinWidth = 160, boxPad = { x = 4, y = 2 }, textboxPad = { x = 8, y = 4 }, sliderGap = 8, tabUnderline = 2,
    sliderBoxW = 112, -- WBP_<Core>Slider's BoxSize before SetBoxWidth
    tabUnderlineW = 8, -- WBP_<Core>Tab's underline brush width (it fills the tab)
    -- UI design system story 2: what the choice draws before its story 2 setters (glyph arrows dimmed at the ends, no
    -- value padding). choice.lua sets its theme's arrows (SetArrowTextures or SetArrowGlyphs), end mode (SetEndMode)
    -- and value padding (SetValuePadding) on every fresh widget and every theme change, whatever these say.
    choiceArrows = "glyph", choiceEnds = "dim", choiceValuePad = { l = 0, t = 0, r = 0, b = 0 },
}

-- ---------------------------------------------------------------- the token sets

-- A role: { font, size, color, case, tracking } (plus hot / selected where the role has them).
local function role(font, size, color, case, tracking, extra)
    local r = { font = font, size = size, color = color, case = case or "none", tracking = tracking or 0 }
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end

-- nightmare: the game's own UI (docs/game-ui-components.md). Game colours are linear already (the exported json).
local GAME_TEXT, GAME_HOT, GAME_STRONG = rgba(0.82, 0.85, 0.84), rgba(0.96, 0.97, 0.94), rgba(0.91, 0.94, 0.94)
local GAME_DIM, GAME_CAPTION = rgba(0.36, 0.41, 0.43, 0.55), rgba(0.49, 0.58, 0.61)
-- Polar Night's one accent (cyan, design language v1 CAP-2; the approved mockups' panels): every use derives from it, in both themes (nightmare carries it only in
-- the focus chip's material colours, which it never draws: Mod Manager's driver reads theme.game.focusChipColors)
local N_ACCENT = srgb("#6dd5ed")
local NIGHTMARE = {
    name = "nightmare",
    flat = false,
    type = {
        windowTitle = role("ExtraBold", 40, GAME_TEXT, "upper"),                 -- 3.6: screen title ExtraBold 40-44
        eyebrow     = role("SemiBold", 18, GAME_CAPTION, "upper"),               -- 3.6: captions above titles
        tab         = role("Regular", 22, GAME_TEXT, "none", 0, { hot = GAME_HOT, selected = GAME_HOT }), -- 3.4 Tab style
        rowTitle    = role("Medium", 22, GAME_TEXT),                             -- 3.2 / 3.6: row label Medium 22
        value       = role("Medium", 22, GAME_TEXT),                             -- 3.9: selector value Medium 22
        body        = role("Medium", 22, GAME_TEXT),                             -- 3.6: body Medium 22
        meta        = role("Medium", 16, GAME_TEXT),                             -- 3.2: friends status Medium 16
        caption     = role("SemiBold", 16, GAME_CAPTION, "upper"),               -- 3.6: SemiBold 16-18, dim
        button      = role("ExtraBold", 22, GAME_TEXT, "none", 0, { hot = GAME_HOT }), -- 3.3: screen buttons ExtraBold 22
        keyHint     = role("SemiBold", 20, GAME_TEXT),                           -- 3.6: secondary label SemiBold 20
    },
    color = {
        text = GAME_TEXT, strong = GAME_STRONG, hot = GAME_HOT, dim = GAME_DIM, placeholder = GAME_CAPTION,
        accent = rgba(0.96, 0.97, 0.94, 0), -- no accent: the game's own looks (alpha 0, nothing drawn in it)
        divider = rgba(1, 1, 1, 0.18), separator = rgba(1, 1, 1, 0.08),
        zone = rgba(1, 1, 1, 0.08), -- design language story 2: a fixed zone's face, the game's separator tint (not the near-black sunken)
        ["paper-ink"] = srgb("#1b2226"), ["paper-ink-quiet"] = srgb("#3a454b"), -- story 8: the paper is the same in every theme (never drawn under nightmare)
        ["control-frame"] = rgba(1, 1, 1, 0.18), -- no frame is drawn in nightmare (its frames are "none"); the key keeps both themes alike
        panel = rgba(0.012, 0.016, 0.020, 0.92),   -- the card when M_NN_WornPanel1 can't be loaded (window.material)
        surface = rgba(0.10, 0.10, 0.10, 0.85),    -- a control's flat face when the strip can't be loaded
        plate = srgb("#2c3034"),                   -- a selected tab (drawn as the selection material since UI design system story 2)
        rowFocus = rgba(0.10, 0.012, 0.006, 0),    -- the focused-row band: a Nucleus addition, alpha 0
        custom = srgb("#e8b84a"), ok = srgb("#6fd06f"), error = rgba(1, 0.083, 0.083), -- 3.2: INVITE's failure red
        -- story 8: the game's equivalents (no game button draws them: its faces are the strip and the selection material)
        sunken = rgba(0.01, 0.01, 0.01, 0.96),     -- 3.3: the dialogs' near-black button face
        disabled = rgba(0.36, 0.41, 0.43, 1),     -- 3.10: the search box's read-only text
        primary = GAME_TEXT, primaryHover = GAME_HOT, primaryPressed = GAME_TEXT, -- no primary in the game: its text colours
        banner = {
            info  = { bg = srgb("#14283b"), border = srgb("#2f5a85"), ink = srgb("#b8d8f3") },
            warn  = { bg = srgb("#3b2f14"), border = srgb("#7a6124"), ink = srgb("#f3dfa8") },
            error = { bg = srgb("#3b1614"), border = srgb("#8a3b33"), ink = srgb("#f3b4aa") },
            paused = { bg = srgb("#3b2f14"), border = srgb("#7a6124"), ink = srgb("#f3dfa8") },
        },
        -- UI design system story 9: badges (derived: no fill, the outline in the ink; neutral the game's dim caption grey,
        -- info / warn / error the banner inks, off the dim text) and the progress bar's track and fill (3.14: hp_bar's
        -- tint; the fill the light text colour, decision 1)
        badge = {
            neutral = { ink = rgba(0.36, 0.41, 0.43), border = rgba(0.36, 0.41, 0.43), fill = rgba(0, 0, 0, 0) },
            info    = { ink = srgb("#b8d8f3"), border = srgb("#b8d8f3"), fill = rgba(0, 0, 0, 0) },
            warn    = { ink = srgb("#f3dfa8"), border = srgb("#f3dfa8"), fill = rgba(0, 0, 0, 0) },
            error   = { ink = srgb("#f3b4aa"), border = srgb("#f3b4aa"), fill = rgba(0, 0, 0, 0) },
            off     = { ink = GAME_DIM, border = GAME_DIM, fill = rgba(0, 0, 0, 0) },
        },
        track = rgba(0.026241, 0.026241, 0.026241, 0.501961), fill = GAME_TEXT,
    },
    space = { xs = 4, s = 8, m = 12, l = 16, xl = 22, xxl = 32 },
    -- row spacing (story 14): a list row's extra padding above and below, and the game grid's default gap
    rowPadY = 4, rowGap = 4,
    focus = { underline = 2, chipPad = 0 },
    -- 3.3 / 3.16: hover, pressed, selected and keyboard / pad focus are M_NN_CinematicSelection at 1.0 / 0.82 / 1.0 / 1.0
    hover = { material = "selection", color = rgba(1, 1, 1, 1.0) },
    pressed = { material = "selection", color = rgba(1, 1, 1, 0.82) },
    stripAlpha = 0.72,       -- 3.3: M_NN_WornStrip at 0.72 on screen buttons and rows
    controlAlpha = 0.52,     -- story 26: the strip behind a slider's number box and a text box (a choice: choice.valueTint)
    checkboxSize = 22,       -- 3.7: Settings' checkboxes
    checkboxOn = M.checkboxOn, checkboxOff = M.checkboxOff, -- story 16: the game's own ticked / unticked textures
    -- 3.7: Settings' six tints (checked / hovered / pressed; unchecked / hovered / pressed)
    checkboxTints = { on = rgba(0.88, 0.95, 0.93, 1), onHover = rgba(1, 1, 0.97, 1), onPressed = rgba(0.70, 0.78, 0.77, 1),
        off = rgba(0.55, 0.62, 0.62, 0.8), offHover = rgba(0.88, 0.95, 0.93, 1), offPressed = rgba(0.70, 0.78, 0.77, 1) },
    buttonPad = { l = 12, t = 4, r = 12, b = 4 }, buttonMinHeight = 44, -- 3.3: 128x44 boxes, padding 12/4
    -- story 15: a plain-face button's colours (a style with its own background; the strip missing); a disabled control's
    -- opacity (not a button's: story 8 draws a disabled button as its buttonStyle says); the text box's width and padding
    plainButton = { face = rgba(0.10, 0.10, 0.10, 0.85), hover = rgba(0.24, 0.24, 0.24, 0.90), pressed = rgba(0.04, 0.04, 0.04, 0.95) },
    disabledOpacity = 0.45, textboxWidth = 320, textboxPad = { x = 8, y = 4 },
    -- UI design system story 8 (CAP-1): 3.3's screen buttons, every state (primary is standard: the game has none). A
    -- state: { material ("strip" | "selection": that game face in the face tint; "none": a flat face), face, outline
    -- (colours: a color key or a value), outlineW, label, shift (the pressed content's shift down: 3.3's padding 0/5/0/3
    -- against 0/4/0/4) }.
    buttonStyle = (function()
        local function st(material, a, label, shift)
            return { material = material, face = rgba(1, 1, 1, a), outline = "none", outlineW = 0, label = label, shift = shift or 0 }
        end
        local s = { normal = st("strip", 0.72, GAME_TEXT), hover = st("selection", 1.0, GAME_HOT), pressed = st("selection", 0.82, GAME_HOT, 1),
            focused = st("selection", 1.0, GAME_HOT), disabled = st("strip", 0.20, GAME_TEXT) }
        return { standard = s, primary = s }
    end)(),
    -- the text box as built (story 26's number box look on the strip; its focus the selection material); hint "text": the
    -- engine's own hint (the text colour at 0.35), so hintInk is the value colour. 3.10: the search box's selection.
    textboxStyle = { frame = { fill = "none", outline = "none", outlineW = 0 }, frameOnBand = { fill = "none", outline = "none", outlineW = 0 }, frameFocused = { fill = "none", outline = "none", outlineW = 0 },
        frameDisabled = { fill = "none", outline = "none", outlineW = 0 }, text = "value", caret = GAME_TEXT,
        selection = { color = rgba(0.07, 0.105, 0.12, 1), alpha = 1 }, disabled = GAME_TEXT, hint = "text" },
    -- UI design system story 2 (CAP-7): the looks no colour can reach, from the game.
    -- 3.1: the Settings menu's GraphicsScroll: a faint RoundedBox track, a 5-unit RoundedBox thumb, no texture, the
    -- outline colour on both (its width unset, as the game's); slotA: the track's end images (UMG's default, which the
    -- game keeps: 1)
    scroll = { track = rgba(0.05, 0.07, 0.075, 0.35), thumb = rgba(0.35, 0.43, 0.44, 0.70), thumbHover = rgba(0.63, 0.74, 0.73, 0.90),
        thumbDrag = rgba(0.82, 0.91, 0.88, 1.0), outline = rgba(0.48, 0.56, 0.57, 0.15), size = 4, thickness = 5, slotA = 1 },
    -- 3.13: the card is M_NN_WornPanel1 drawn as a Box, white at alpha 1, over the backdrop
    windowMaterial = { on = true, key = "panel", tint = rgba(1, 1, 1, 1) },
    -- 3.3 / 3.13: every worn strip and selection face is a 9-slice Box 128x44, margin 0.24; the panel 128x128, 0.22
    brush = { strip = { on = true, w = 128, h = 44, margin = 0.24 }, selection = { on = true, w = 128, h = 44, margin = 0.24 },
        panel = { on = true, w = 128, h = 128, margin = 0.22 }, wornPanel = { on = true, w = 128, h = 128, margin = 0.22 } }, -- 3.13
    -- 3.9: MultipleSelectBox_C: texture arrows 14 x 27.57 in (0.88, 0.94, 0.94) at 0.72 / 1.0 / 0.9, padding 6/4/6/4
    -- (pressed 6/5/6/3), collapsed at the ends; the value (type.value, Medium 22) padded 12/0/12/0 on no background
    choice = { arrows = "texture", ends = "collapse", arrowSize = { w = 14, h = 27.57 }, arrowTint = rgba(0.88, 0.94, 0.94, 1),
        arrowAlpha = { normal = 0.72, hovered = 1.0, pressed = 0.9 }, arrowPad = { l = 6, t = 4, r = 6, b = 4 },
        arrowPressedPad = { l = 6, t = 5, r = 6, b = 3 }, valuePad = { l = 12, t = 0, r = 12, b = 0 }, valueTint = rgba(1, 1, 1, 0) },
    -- 3.3 / 3.18: the screen buttons' pressed sound; no hovered sound (only the game's key selectors have one)
    sound = { pressed = "pressed", hovered = false },
    -- UI design system story 9 (CAP-1, board DS_NewKindsThemes; the story's Design Notes): the new kinds, the game's look
    -- where the game has the kind (tooltip W_ToolTip3_C, progress hp_bar, the menus' CircularThrobber, W_MainFrame_C's
    -- confirm) and derived from its pieces where it doesn't (the drop-down from its selector and worn strip, badges from
    -- the banner inks). Game units; colours linear as measured. build() turns them into t.dropdown ... t.confirm.
    kinds = {
        dropdown = {
            height = 44, width = 260, padX = 12, gap = 8, chevronGap = 10,
            -- the closed control: the screen buttons' worn strip and selection material (3.3) as its face
            face = "strip", value = role("Medium", 22, GAME_TEXT), count = role("Medium", 20, GAME_DIM),
            -- the selector's arrow (3.9) turned 90 degrees down, at 0.72 idle and 1.0 hovered, focused or open
            chevron = { art = "arrow", angle = 90, size = { w = 10, h = 19.7 }, tint = rgba(0.88, 0.94, 0.94, 0.72), hot = rgba(0.88, 0.94, 0.94, 1.0) },
            -- the open list: M_NN_WornPanel as a Box (margin 0.22), 44-high options in Medium 22, the focused one the
            -- selection material, the current one a tick and an outline, an empty one dimmed; no scrim
            list = { material = "wornPanel", fill = "none", outline = "none", outlineW = 0, pad = 6, gap = 2, visible = 12,
                optionH = 44, optionPadX = 12, tickSize = 16, tickGap = 8, label = role("Medium", 22, GAME_TEXT), count = role("Medium", 20, GAME_DIM),
                current = { band = "none", ink = GAME_HOT, outline = rgba(0.89, 0.94, 0.94, 1), outlineW = 1 },
                focus = { face = "selection", band = "none", bar = "none", barW = 0 }, empty = GAME_DIM, tick = GAME_TEXT,
                backdrop = rgba(0, 0, 0, 0) },
        },
        filterline = { font = role("Medium", 20, GAME_TEXT), number = role("ExtraBold", 20, GAME_TEXT), gap = 8,
            plate = { material = "strip", fill = rgba(1, 1, 1, 0.72), font = role("Medium", 18, GAME_TEXT), padX = 10, padY = 2, gap = 6 },
            clearGap = 12, glyph = 24 },
        -- the game has no badge: outline-only caption plates in the banner inks (Design Notes decision 3)
        badge = { font = role("SemiBold", 18, GAME_TEXT, "upper"), padX = 8, padY = 1, outlineW = 1 },
        -- W_ToolTip3_C as it is (3.12): its values here only describe it (the game's widget draws them)
        tooltip = { widget = "game", fill = rgba(1, 1, 1, 1), outline = "none", outlineW = 0, padX = 22, padY = 18, maxWidth = 400,
            font = role("Medium", 20, rgba(0.67, 0.73, 0.76)) },
        -- 3.14: the HUD's hp_bar track; the fill in the light text colour (Design Notes decision 1). hp_bar_fill itself is
        -- red (the VM's th-kinds-nightmare shot drew a pink fill through the tint), so the fill is drawn flat in that
        -- colour (fillTexture false); turning it on draws hp_bar_fill under the tint
        progress = { height = 12, width = 320, segGap = 4, trackTexture = true, fillTexture = false, track = "track", fill = "fill" },
        -- 3.15: the menus' CircularThrobber (25 pieces, period 5.946, black RoundedBox pieces outlined 1 white, corner 3)
        spinner = { pieces = 25, period = 5.946234, radius = 16, pieceSize = 8, round = false, tint = rgba(0, 0, 0, 1),
            outline = rgba(1, 1, 1, 1), outlineW = 1 },
        -- W_MainFrame_C's confirm: its scrim, the worn panel card (padding 32), title ExtraBold 36 and body SemiBold 22
        -- centred (wrap 600), a centred row of the screen buttons; no key hints
        confirm = { scrim = rgba(0.0015, 0.002, 0.0025, 0.8), material = "wornPanel", fill = "none", outline = "none", outlineW = 0,
            padX = 32, padY = 32, title = role("ExtraBold", 36, GAME_STRONG, "upper"), body = role("SemiBold", 22, GAME_TEXT),
            wrap = 600, align = "center", buttons = "center", gap = 16, buttonGap = 16, hints = false },
    },
}

-- polar-night: the approved mockups (board DS_Tokens): game size = mockup px x 1.125, spacing mockup px x 1.5.
local N_STRONG, N_TEXT, N_DIM = srgb("#eaeeed"), srgb("#cfd6dc"), srgb("#9aa3ab")
local POLAR_NIGHT = {
    name = "polar-night",
    flat = true,
    type = {
        windowTitle = role("ExtraBold", 40, N_STRONG, "none", 28),
        eyebrow     = role("Regular", 15, srgb("#b9c6d6"), "upper"),
        tab         = role("SemiBold", 22, N_DIM, "none", 0, { hot = N_STRONG, selected = srgb("#ffffff") }),
        rowTitle    = role("SemiBold", 22, N_STRONG),
        value       = role("Medium", 22, srgb("#ffffff")),
        body        = role("Regular", 18, N_TEXT),
        meta        = role("Regular", 16, N_DIM),
        caption     = role("Regular", 15, N_DIM, "none"),
        button      = role("SemiBold", 20, N_TEXT, "none", 0, { hot = srgb("#ffffff") }),
        keyHint     = role("SemiBold", 16, N_TEXT),
    },
    color = {
        text = N_TEXT, strong = N_STRONG, hot = srgb("#ffffff"), dim = N_DIM, placeholder = srgb("#858d95"),
        accent = N_ACCENT,
        divider = srgb("#3a3f44"), separator = srgb("#23262a"),
        ["control-frame"] = srgb("#666d74"), -- design language CAP-2: the frame that identifies an input (3.36:1 on panel; on plate or the focus band an input uses strong)
        panel = srgb("#17191b"), surface = srgb("#1d2023"), plate = srgb("#2c3034"), rowFocus = srgb("#22262a"),
        custom = srgb("#e8b84a"), ok = srgb("#6fd06f"), error = srgb("#f08070"),
        -- story 8 (board DS_ButtonsTextbox): a pressed or disabled face, disabled text, the primary button's faces
        sunken = srgb("#141618"), disabled = srgb("#6b737a"),
        zone = srgb("#141618"), -- design language story 2: a fixed zone's face (the tab bar and the footer): sunken
        -- release 15 polish story 8: the inks of text printed on the Journal's paper (never the screen roles above, made for dark
        -- panels). Both reach 4.5:1 on the paper as measured in the game (V8.3.8, 1920x1080 shots): its lightest area and its
        -- darkest worn area under text (M.paper below).
        ["paper-ink"] = srgb("#1b2226"), ["paper-ink-quiet"] = srgb("#3a454b"),
        primary = srgb("#eaeeed"), primaryHover = srgb("#ffffff"), primaryPressed = srgb("#cfd6dc"),
        banner = {
            info  = { bg = srgb("#1d3550"), border = srgb("#2f5a85"), ink = srgb("#cfe2f6") },
            warn  = { bg = srgb("#3b2f14"), border = srgb("#7a6124"), ink = srgb("#f3dfa8") },
            error = { bg = srgb("#3d1a17"), border = srgb("#8a3b33"), ink = srgb("#f6c7c0") },
            paused = { bg = srgb("#3b2f14"), border = srgb("#7a6124"), ink = srgb("#f3dfa8") },
        },
        -- UI design system story 9 (board DS_NewKinds): the badge table (ink / border / fill; off has no fill) and the
        -- progress bar's track and fill
        badge = {
            neutral = { ink = srgb("#cfd6dc"), border = srgb("#5a6168"), fill = srgb("#1d2023") },
            info    = { ink = srgb("#cfe2f6"), border = srgb("#2f5a85"), fill = srgb("#1d3550") },
            warn    = { ink = srgb("#f3dfa8"), border = srgb("#7a6124"), fill = srgb("#3b2f14") },
            error   = { ink = srgb("#f6c7c0"), border = srgb("#8a3b33"), fill = srgb("#3d1a17") },
            off     = { ink = srgb("#9aa3ab"), border = srgb("#3a3f44"), fill = srgb("#17191b", 0) },
        },
        track = srgb("#2a2d30"), fill = srgb("#eaeeed"),
    },
    space = { xs = 6, s = 12, m = 18, l = 24, xl = 33, xxl = 48 },
    -- row spacing (story 14): tighter than the game's (nightmare 4 / 4)
    rowPadY = 2, rowGap = 3,
    focus = { underline = 2, chipPad = 4 },
    -- the accent covers hover, keyboard and pad focus, selection marks and on states
    hover = { material = "none", color = "accent" },
    pressed = { material = "none", color = "accent" },
    stripAlpha = 0, controlAlpha = 0,
    checkboxSize = 28,
    checkboxOn = { icon = "checkbox-on" }, checkboxOff = { icon = "checkbox-off" }, -- story 16: core's flat icons, tinted by checkboxTints
    -- on and onHover: "accent" (an on state; build() puts the accent in, so a swap recolours them)
    -- design language CAP-2: hover and pressed faces are the accent, so the icon there is the accent's ink (white on cyan is 1.69:1)
    -- design language ticket 56: an unticked box is `dim` (DESIGN C16), 3:1 or more on every face, the focused row's band too
    -- (control-frame is 2.9:1 there)
    checkboxTints = { on = "accent", onHover = "accent", onPressed = "accentInk",
        off = "dim", offHover = "accentInk", offPressed = "accentInk" },
    buttonPad = { l = 18, t = 6, r = 18, b = 6 }, buttonMinHeight = 44,
    -- story 15's plain face (a dimmed, selected or explicitly styled button), the accent on hover and press
    plainButton = { face = "surface", hover = "accent", pressed = "accent" },
    disabledOpacity = 0.45, textboxWidth = 320, textboxPad = { x = 8, y = 4 },
    -- UI design system story 8 (CAP-1, board DS_ButtonsTextbox; the story's Design Notes): flat faces in a 1-unit divider
    -- frame, the 2-unit accent frame on hover and on keyboard or pad focus (focused is hover), pressed sunken and 1 unit
    -- lower; primary a light face with primaryInk (derived, at least 4.5:1). "none": no outline.
    buttonStyle = (function()
        local function st(face, outline, w, label, shift)
            return { material = "none", face = face, outline = outline, outlineW = w, label = label, shift = shift or 0 }
        end
        return {
            standard = { normal = st("surface", "control-frame", 1, "text"), hover = st("plate", "accent", 2, "hot"),
                pressed = st("sunken", "accent", 2, "hot", 1), focused = st("plate", "accent", 2, "hot"),
                disabled = st("sunken", "separator", 1, "disabled") },
            primary = { normal = st("primary", "none", 0, "primaryInk"), hover = st("primaryHover", "accent", 2, "primaryInk"),
                pressed = st("primaryPressed", "accent", 2, "primaryInk", 1), focused = st("primaryHover", "accent", 2, "primaryInk"),
                disabled = st("divider", "none", 0, "placeholder") },
        }
    end)(),
    -- the text box: no fill, a 1-unit divider frame (focused the 2-unit accent, disabled the separator); its text the value
    -- role's colour, the placeholder through hintInk ("derived"), a white caret, the selection the accent at 0.40
    textboxStyle = { frame = { fill = "none", outline = "control-frame", outlineW = 1 },
        frameOnBand = { fill = "none", outline = "strong", outlineW = 1 }, frameFocused = { fill = "none", outline = "accent", outlineW = 1 },
        frameDisabled = { fill = "none", outline = "separator", outlineW = 1 }, text = "value", caret = "hot",
        selection = { color = "accent", alpha = 0.40 }, disabled = "disabled", hint = "derived" },
    -- UI design system story 2: the flat look keeps its flat card, strips and glyph arrows dimmed at the ends; its own
    -- scrollbar is a flat 4-unit thumb in the divider colour (hovered dim, dragged the accent), no track, no outline;
    -- the game's pressed sound (silent clicks next to the game's would be a defect), no hovered sound.
    scroll = { track = "none", thumb = "divider", thumbHover = "dim", thumbDrag = "accent", outline = rgba(0, 0, 0, 0),
        size = 4, thickness = 4, slotA = 0 },
    windowMaterial = { on = false, key = "panel", tint = rgba(1, 1, 1, 1) },
    brush = { strip = { on = false, w = 128, h = 44, margin = 0.24 }, selection = { on = false, w = 128, h = 44, margin = 0.24 },
        panel = { on = false, w = 128, h = 128, margin = 0.22 }, wornPanel = { on = false, w = 128, h = 128, margin = 0.22 } },
    -- story 1's glyphs (the generator's arrow style: padding 10/2) dimmed at the ends; the value on its flat face
    choice = { arrows = "glyph", ends = "dim", arrowSize = { w = 14, h = 27.57 }, arrowTint = rgba(1, 1, 1, 1),
        arrowAlpha = { normal = 1, hovered = 1, pressed = 1 }, arrowPad = { l = 10, t = 2, r = 10, b = 2 },
        arrowPressedPad = { l = 10, t = 2, r = 10, b = 2 }, valuePad = { l = 0, t = 0, r = 0, b = 0 }, valueTint = rgba(1, 1, 1, 0) },
    sound = { pressed = "pressed", hovered = false },
    -- UI design system story 9 (CAP-1, boards MM_FiltersDropdowns and DS_NewKinds; the story's Design Notes): game units =
    -- mockup px x 1.125. The closed drop-down and CLEAR take story 8's accent frame on hover, focus and open.
    kinds = {
        dropdown = {
            height = 34, width = 260, padX = 11, gap = 8, chevronGap = 10,
            face = "flat", value = role("Medium", 18, N_STRONG), count = role("Regular", 16, N_DIM),
            chevron = { art = "chevron", angle = 0, size = { w = 14, h = 14 }, tint = N_TEXT, hot = N_TEXT },
            -- the open list: #1d2023 in a 1-unit divider frame, 28-high options in 17, the current one a tick and white text
            -- on the plate, the focused one the rowFocus band with a 2-unit accent bar at its left, an empty one dimmed
            list = { material = "none", fill = "surface", outline = "divider", outlineW = 1, pad = 1, gap = 2, visible = 12,
                optionH = 28, optionPadX = 9, tickSize = 12, tickGap = 6, label = role("Regular", 17, N_TEXT), count = role("Regular", 15, N_DIM),
                current = { band = "plate", ink = srgb("#ffffff"), outline = "none", outlineW = 0 },
                focus = { face = "none", band = "rowFocus", bar = "accent", barW = 2 }, empty = srgb("#6b737a"), tick = srgb("#ffffff"),
                backdrop = rgba(0, 0, 0, 0) },
        },
        filterline = { font = role("Regular", 16, N_TEXT), number = role("Regular", 16, srgb("#ffffff")), gap = 8,
            plate = { material = "none", fill = srgb("#2c3034"), font = role("Regular", 15, N_TEXT), padX = 8, padY = 2, gap = 6 },
            clearGap = 12, glyph = 20 },
        badge = { font = role("SemiBold", 15, N_TEXT, "upper"), padX = 7, padY = 1, outlineW = 1 },
        tooltip = { widget = "core", fill = srgb("#1d2023"), outline = "divider", outlineW = 1, padX = 11, padY = 9, maxWidth = 281,
            font = role("Regular", 17, N_TEXT) },
        progress = { height = 7, width = 320, segGap = 3, trackTexture = false, fillTexture = false, track = "track", fill = "fill" },
        -- a CircularThrobber of flat dots (decision 2: UMG draws no arc without a material core would ship), 25 across
        spinner = { pieces = 8, period = 1.2, radius = 12.5, pieceSize = 5, round = true, tint = srgb("#eaeeed"),
            outline = rgba(0, 0, 0, 0), outlineW = 0 },
        -- the card #17191b in a 1-unit divider frame (padding 18/16), title Bold 25 left, body 18, story 8's standard
        -- buttons right-aligned, then the key hints ENTER CHOOSE, ESC CANCEL
        confirm = { scrim = "backdrop", material = "none", fill = "panel", outline = "divider", outlineW = 1,
            padX = 18, padY = 16, title = role("Bold", 25, N_STRONG), body = role("Regular", 18, N_TEXT),
            wrap = 540, align = "left", buttons = "right", gap = 12, buttonGap = 12, hints = true },
    },
}

-- UI design system story 3: the standard panel (Mod UI Mockups, board DS_Panel at 1280x720: px x 1.5), one set for both
-- themes (the frame's geometry is the same; its colours and fonts are each theme's).
local PANEL = { titleLeft = 72, titleTop = 42, titleGap = 30, w = 1500, h = 876, tabBar = 78, rule = 1, bottomMargin = 36 }

-- build(def) -> a full theme: the tokens plus the component tables, every one derived from the tokens.
local function build(d)
    local t = { name = d.name, flat = d.flat, type = d.type, space = d.space, focus = d.focus, rowPadY = d.rowPadY, rowGap = d.rowGap }
    local col = d.color
    t.color = col
    col.accentInk = (function()
        local ink, ratio, ok = M.ink(col.accent)
        if col.accent.a > 0 and not ok then
            M.problems[#M.problems + 1] = string.format("theme %s: no ink reaches %.1f:1 on its accent (best %.2f:1)", d.name, M.MIN_CONTRAST, ratio)
        end
        return ink
    end)()
    t.font = FONTS
    t.fonts = FONTS                 -- assets.lua's name (story 21)
    t.materials = MATERIALS
    t.case = {}                     -- role -> "upper" | "none" (readers that only need the case)
    for k, r in pairs(d.type) do t.case[k] = r.case end
    local hoverC = d.hover.color == "accent" and col.accent or d.hover.color
    local pressedC = d.pressed.color == "accent" and col.accent or d.pressed.color
    t.hover = { material = d.hover.material, color = copy(hoverC) }
    t.pressed = { material = d.pressed.material, color = copy(pressedC) }
    local sp = d.space
    -- story 8's background presets and padding names, on the space scale
    -- the preset names in the theme's colours: nightmare story 8's 35% and 70% black, Polar Night its surface and panel
    t.background = d.flat and { none = rgba(0, 0, 0, 0), dim = copy(col.surface), dark = copy(col.panel) }
        or { none = rgba(0, 0, 0, 0), dim = rgba(0, 0, 0, 0.35), dark = rgba(0, 0, 0, 0.70) }
    t.padding = { none = 0, tight = sp.xs, normal = sp.s, loose = sp.m }
    t.gap = { compact = sp.xs, tight = sp.s, normal = sp.l, loose = sp.xxl }
    -- a colour token: a color key ("none": the divider at alpha 0, nothing drawn; "value": the value role's colour) or a
    -- colour value (copied). Raises on an unknown key (theme data only).
    local function named(v)
        if v == "none" then return alpha(col.divider, 0) end
        if v == "value" then return copy(d.type.value.color) end
        if type(v) == "string" then
            if not col[v] then error("theme " .. d.name .. ": no colour " .. v, 0) end
            return copy(col[v])
        end
        return copy(v)
    end
    -- UI design system story 8: the primary face's ink (white or #101418, whichever contrasts more; under 4.5:1 a
    -- problem, as the accent's) and the text box's hint ink (M.hintOf over the panel; hint "text": the value colour,
    -- which the engine draws at 0.35 itself)
    col.primaryInk = (function()
        local ink, ratio, good = M.ink(col.primary)
        if not good then
            M.problems[#M.problems + 1] = string.format("theme %s: no ink reaches %.1f:1 on its primary face (best %.2f:1)", d.name, M.MIN_CONTRAST, ratio)
        end
        return ink
    end)()
    if d.textboxStyle.hint == "derived" then
        local ink, good = M.hintOf(col.placeholder, col.panel)
        if not good then
            M.problems[#M.problems + 1] = string.format("theme %s: its placeholder can't be drawn at the engine's hint alpha %.2f over its panel (hintInk clamped)", d.name, M.HINT_ALPHA)
        end
        col.hintInk = ink
    else
        col.hintInk = copy(d.type.value.color)
    end
    -- Story 15: a plain button's face, hover and pressed colours (the theme's plainButton); a disabled control is drawn
    -- at disabledOpacity (UI design system story 8: a button as its buttonStyle's disabled state instead).
    t.button, t.buttonHover, t.buttonPressed = named(d.plainButton.face), named(d.plainButton.hover), named(d.plainButton.pressed)
    t.disabledOpacity = d.disabledOpacity
    t.listInset = 4                 -- core story 27: a list's children keep clear of its right edge (not a look: room)
    t.listRowPadY = d.rowPadY           -- core story 39: a row in a list is a little taller (the focus chip's room)
    t.listRowPadX = sp.xs
    t.backdrop = rgba(0, 0, 0, 0.85)
    -- Core story 27: the card a window's content sits on (margin: the least space to each viewport edge).
    t.window = { background = copy(col.panel), padding = d.flat and sp.l or 24, margin = 32, stackGap = sp.l }
    t.dimmed = copy(col.dim)        -- dimmed = true: the theme's disabled colour
    t.white = copy(M.WHITE)
    t.imageTint = copy(M.WHITE)     -- an image's default tint: the texture as it is
    t.imageNoTint = alpha(M.WHITE, 0) -- an image without a texture draws nothing
    t.imageSize, t.iconSize, t.iconGap = 32, 24, 8
    t.checkboxSize = d.checkboxSize
    t.checkboxOn, t.checkboxOff = d.checkboxOn, d.checkboxOff
    t.checkboxTints = {}
    for k, c in pairs(d.checkboxTints) do
        if type(c) == "string" and not col[c] then error("theme " .. d.name .. ": checkboxTints." .. k .. " names no colour '" .. c .. "'", 0) end
        t.checkboxTints[k] = type(c) == "string" and copy(col[c]) or copy(c)
    end
    -- the game look's (non-flat) and the flat look's control colours
    local ty = d.type
    t.textFonts = {}
    for alias, r in pairs(M.fontAlias) do t.textFonts[alias] = ty[r] end
    t.textFontNames = M.textFontNames
    t.text = copy(col.text)
    t.textHover = copy(col.hot)
    t.textDisabled = copy(col.dim)
    t.shadowA = 0                   -- the game's texts and the mockups' have no shadow
    -- Design language ticket 54: a text or image asked for style.shadow is drawn with a dark one (Nightmare only; a flat
    -- theme draws none).
    t.optShadowA = d.flat and 0 or 0.85
    t.buttonFont = ty.button
    t.buttonTint = rgba(1, 1, 1, d.stripAlpha)  -- M_NN_WornStrip on a button
    t.rowTint = rgba(1, 1, 1, d.stripAlpha)     -- M_NN_WornStrip behind a row
    t.selectionTint = copy(t.hover.color)       -- M_NN_CinematicSelection as a face or a row's selection
    t.buttonPadding = d.buttonPad
    t.buttonMinHeight = d.buttonMinHeight
    t.controlFont = ty.value
    t.controlTint = rgba(1, 1, 1, d.controlAlpha)
    t.plainControl = copy(col.surface)          -- a flat choice's, number box's and text box's background
    t.plainControlFont = ty.value.size
    t.controlText = copy(ty.value.color)        -- a control's value / number / typed text
    t.arrowHover = d.flat and alpha(col.accent, 0.35) or rgba(1, 1, 1, 0.10) -- a choice's arrows (CoreGen's 0.10 / 0.18)
    t.arrowPressed = d.flat and alpha(col.accent, 0.6) or rgba(1, 1, 1, 0.18)
    t.arrowPad = { x = 10, y = 2 }
    t.choiceMinWidth = 160
    t.sliderBox = { w = 112, hintW = 200, framePad = { x = 4, y = 2 }, gap = 8 } -- story 26: the number box (16-character hint)
    t.textboxWidth = d.textboxWidth -- Mod Manager v2 story 4: a text box's default width
    t.textboxPad = { x = d.textboxPad.x, y = d.textboxPad.y }
    -- Core story 30: the focused row's band (a Nucleus addition): an instance of the selection material in the game
    -- look, a solid rowFocus in a flat one; alpha 0 in nightmare (the row keeps its own background).
    t.focusRowStrong = true
    t.focusRowColors = { CinematicBaseColor = copy(col.rowFocus), CinematicWearColor = copy(col.rowFocus) }
    t.focusRowTint = rgba(1, 1, 1, col.rowFocus.a)
    t.focusRowSolid = copy(col.rowFocus)
    -- Design language story 33 (CAP-17): the hover light of a row in a list with a side panel, never the band. Story 38 (C24):
    -- clearly lighter than the band (rowFocus #22262a): the `plate` in a flat theme (its `surface` was one step from the
    -- band); nightmare, whose band is the selection material, keeps its grey `surface`.
    t.rowHoverSolid = copy(d.flat and col.plate or col.surface)
    -- Story 38 (C24): the selected row of a list with a side panel where the band is alpha 0 (nightmare): a solid fill, a
    -- dark red like the game's selection and clearly not the grey hover light; a flat theme keeps its band (rowFocus), the key just matches.
    t.rowSelectSolid = d.flat and copy(col.rowFocus) or rgba(0.16, 0.03, 0.02, 0.9)
    -- Story 39 (C24): the 2-unit accent bar at the left of a selected list row in a flat theme (the row's SelBar image); nightmare
    -- draws none (width 0; its selection is the solid dark red).
    t.rowSelectBar = d.flat and { color = copy(col.accent), w = 2 } or { color = alpha(col.hot, 0), w = 0 }
    -- Core story 38: the drag line (a Nucleus addition; alpha 0 in nightmare) and a row picked up with keys or a pad.
    t.accent = d.flat and copy(col.accent) or alpha(col.hot, 0)
    -- UI design system story 2: no red in nightmare (it has no accent): the strong text colour; its carried row is drawn
    -- as the plain selection material at selectionTint (focus.lua carryLook), these are the carry instance's colours
    -- for a game-look theme with an accent; Polar Night's the plate.
    local carryC = d.flat and col.plate or col.strong
    t.carryRowColors = { CinematicBaseColor = copy(carryC), CinematicWearColor = copy(carryC) }
    t.carrySolid = copy(carryC)
    -- Core story 39 / 41: the focus chip (a Nucleus addition): the accent, with the ink derived from it; alpha 0 in
    -- nightmare, whose keyboard and pad focus is the selection material (the control's own focus look).
    local chipC = d.flat and col.accent or N_ACCENT
    local chip = alpha(chipC, d.flat and 1 or 0)
    t.focusChipColor = copy(chipC)
    t.focusChipColors = { CinematicBaseColor = copy(chipC), CinematicWearColor = copy(chipC) }
    t.focusChipTint = rgba(1, 1, 1, chip.a)
    t.focusChipSolid = chip
    t.focusChipPad = d.focus.chipPad
    t.focusChipInk = copy(col.accentInk)
    t.focusChipBack = d.flat and copy(col.panel) or rgba(0.0052, 0.0070, 0.0091, 1) -- story 42: a chipped checkbox's inside
    t.sliderTemplate, t.tooltipWidget = WIDGETS.sliderTemplate, WIDGETS.tooltipWidget
    t.enemyTooltipWidget, t.pickerWidget = WIDGETS.enemyTooltipWidget, WIDGETS.pickerWidget
    -- Core story 33: a game-style row's fallback slots (HorizontalBoxSlot padding).
    t.likeFallback = { labelPad = { l = 12, t = 4, r = 12, b = 4 }, helpPad = { l = 8, t = 0, r = 12, b = 0 } }
    -- Core story 55: a tab bar. hover or focus: the underline (a Nucleus addition; alpha 0 in nightmare) and hot text;
    -- selected: the plate and the selected text; badge: custom; disabled: dim, no hover.
    t.tabs = {
        idle = copy(ty.tab.color), hot = copy(ty.tab.hot), selected = copy(ty.tab.selected),
        underline = alpha(col.accent, d.flat and 1 or 0), underlineH = d.focus.underline,
        plate = copy(col.plate), badge = copy(col.custom), none = rgba(0, 0, 0, 0),
        font = ty.tab, padX = sp.l, padY = sp.xs + 2, gap = sp.xs,
    }
    -- Core story 55: the key-hint bar (fixed 40 high, 28-unit glyphs: story 55's sizing rules stay).
    t.hints = {
        height = 40, gap = sp.s, glyph = 28, itemGap = sp.l, rule = copy(col.divider), font = ty.keyHint,
        ink = copy(ty.keyHint.color), none = rgba(0, 0, 0, 0),
        -- UI design system story 19: a disabled hint's label colour and its glyph's opacity
        disabledInk = copy(col.dim), disabledGlyphA = 0.4,
        hover = d.flat and alpha(col.accent, 0.35) or rgba(1, 1, 1, 0.10),
        pressed = d.flat and alpha(col.accent, 0.6) or rgba(1, 1, 1, 0.18), itemPad = 2,
        -- core story 58: records the style of Steam's glyph PNGs that the native uses (light, medium; hard-coded there). Not
        -- read by anything: changing it has no effect
        steamStyle = "light",
    }
    -- Core story 59: the notice bar (fixed 40 high, a 24-unit icon: story 59's sizing rules stay). Per level the
    -- background and the text and icon tint (col.banner) and core's icon.
    local b = col.banner
    t.notice = {
        height = 40, minWidth = 320, icon = 24, padX = sp.m, gap = sp.m - 2, font = d.flat and ty.body or ty.keyHint,
        levels = {
            info  = { bg = copy(b.info.bg), ink = copy(b.info.ink), border = copy(b.info.border), icon = "info" },
            warn  = { bg = copy(b.warn.bg), ink = copy(b.warn.ink), border = copy(b.warn.border), icon = "warning" },
            error = { bg = copy(b.error.bg), ink = copy(b.error.ink), border = copy(b.error.border), icon = "error" },
        },
        levelNames = { "error", "info", "warn" },
    }
    -- Core story 59 / CGS story 23: the custom-value marker (16-unit column and 8-unit dot: story 59's sizing rules).
    t.marker = { column = 16, dot = 8, color = copy(col.custom), gridDot = 10, gridDotPad = 4 }
    -- Core story 38: drag to reorder (edge: the auto-scroll zone; speed: units per second at the edge; lineH: the
    -- insertion line; lift: a carried row's shift right; sourceOpacity: a dragged row's; holdMs: the hold that picks a
    -- row up; loopMs: the drag loop's period).
    t.reorder = { edge = 32, speed = 600, lineH = d.focus.underline, lift = sp.s, sourceOpacity = 0.4, holdMs = 400, loopMs = 16 }
    t.icons = ICONS
    -- the game grid's default gap (CGS story 22: 0..32, 4) and a game tab bar's underline height
    t.gridGap = d.rowGap
    t.gameBarGap = sp.xs           -- CGS story 22: below a game tab bar (ENEMIES with its 2 x 7 grid fits at 720p)
    -- UI design system story 2 (CAP-7): the scrollbar, the card's material, the 9-slice brushes, the choice's arrows and
    -- value, the UI sounds (theme.coreGen: what the widgets draw before these setters).
    --   scroll        { track, thumb, thumbHover, thumbDrag, outline: colours; size: the RoundedBox image size;
    --                 thickness: the thumb's; slotA: the track's end images, 1 keeps UMG's as the game does, 0 hides them }
    --   window.material { on, key (a theme.materials key), tint }: the card's material, drawn as brush[key]
    --   brush[key]    { on, w, h, margin }: on, that material is a 9-slice Box of that size; off, the stretched Image
    --   choice        { arrows "texture" | "glyph", ends "collapse" | "dim", arrowSize, arrowTint, arrowAlpha (normal,
    --                 hovered, pressed), arrowPad, arrowPressedPad, valuePad, valueTint (the strip behind the value) }
    --   sound         { pressed, hovered }: theme.sounds keys, or false (silent)
    local sc = d.scroll
    t.scroll = { track = named(sc.track), thumb = named(sc.thumb), thumbHover = named(sc.thumbHover), thumbDrag = named(sc.thumbDrag),
        outline = named(sc.outline), size = sc.size, thickness = sc.thickness, slotA = sc.slotA }
    t.window.material = { on = d.windowMaterial.on, key = d.windowMaterial.key, tint = copy(d.windowMaterial.tint) }
    t.brush = {}
    for k, b in pairs(d.brush) do t.brush[k] = { on = b.on, w = b.w, h = b.h, margin = b.margin } end
    local ch = d.choice
    local function pad4(p) return { l = p.l, t = p.t, r = p.r, b = p.b } end
    t.choice = { arrows = ch.arrows, ends = ch.ends, arrowSize = { w = ch.arrowSize.w, h = ch.arrowSize.h },
        arrowTint = copy(ch.arrowTint),
        arrowAlpha = { normal = ch.arrowAlpha.normal, hovered = ch.arrowAlpha.hovered, pressed = ch.arrowAlpha.pressed },
        arrowPad = pad4(ch.arrowPad), arrowPressedPad = pad4(ch.arrowPressedPad), valuePad = pad4(ch.valuePad),
        valueTint = copy(ch.valueTint) }
    t.sound = { pressed = d.sound.pressed, hovered = d.sound.hovered }
    t.sounds, t.arrows = SOUNDS, ARROWS
    -- UI design system story 3 (CAP-2): the standard panel's geometry, canvas units on a 1080-tall canvas (the approved
    -- mockup DS_Panel's px x 1.5), the same in both themes:
    --   titleLeft, titleTop  the title block's top-left corner (eyebrow above the title, outside the card)
    --   titleGap             the least space between the title block's bottom and the card's top (CAP-2: at least 30)
    --   w, h                 the default card size (outer, as screen.open's size)
    --   tabBar               the top bar's height (the tab bar centred in it); rule the dividers' height (color.divider)
    --   bottomMargin         the least space under the card (a short screen shrinks the card, never moves it up)
    t.panel = { titleLeft = PANEL.titleLeft, titleTop = PANEL.titleTop, titleGap = PANEL.titleGap, w = PANEL.w, h = PANEL.h,
        tabBar = PANEL.tabBar, rule = PANEL.rule, bottomMargin = PANEL.bottomMargin, eyebrowGap = sp.xs }
    -- UI design system story 3 (CAP-3): a text box shows keyboard focus as an underline on its bottom edge and never
    -- fills: the accent, focus.underline units high, in Polar Night; alpha 0 in nightmare (its focus is the game's selection).
    -- UI design system story 8: Polar Night shows a text box's focus as its accent frame now (textboxStyle.frameFocused), so
    -- the underline is alpha 0 in both themes (SetUnderline keeps it hidden)
    t.textbox = { underline = alpha(col.accent, 0), underlineH = d.focus.underline }
    -- UI design system story 8 (CAP-1): every state of a button and a text box, each value a token resolved here (an
    -- accent swap recolours the frames and the selection).
    --   buttonStyle[variant][state]  variant standard | primary; state normal | hover | pressed | focused | disabled:
    --                 { material ("strip" | "selection": that game face tinted face; "none": a flat face), face, outline
    --                 (colours), outlineW (units, 0: none), label (the label's colour), shift (the pressed content's
    --                 shift down, units) }
    --   textboxStyle  { frame, frameFocused, frameDisabled = { fill, outline, outlineW }, text, caret, disabled (colours),
    --                 selection (the selected text's back: the colour at its alpha), hint ("derived": its text is hintInk
    --                 while the box is empty; "text": the engine's own hint), hintInk }
    --   controlFrames true where the focused button draws a visible frame (Polar Night): core's buttons and text boxes show
    --                 keyboard and pad focus as their own focused state (focus.lua), never the chip or the underline
    t.buttonStyle = {}
    for v, states in pairs(d.buttonStyle) do
        local out = {}
        for k, s in pairs(states) do
            out[k] = { material = s.material, face = named(s.face), outline = named(s.outline), outlineW = s.outlineW,
                label = named(s.label), shift = s.shift }
            -- story 49: label is what is drawn; foreground is what Slate is given to draw it, known on an opaque face
            if k == "disabled" then
                local o = out[k]
                o.foreground = o.face.a == 1 and M.disabledForeground(o.label, o.face) or copy(o.label)
            end
        end
        t.buttonStyle[v] = out
    end
    local tbs = d.textboxStyle
    local function frame(f) return { fill = named(f.fill), outline = named(f.outline), outlineW = f.outlineW } end
    local sel = named(tbs.selection.color)
    t.textboxStyle = { frame = frame(tbs.frame), frameOnBand = frame(tbs.frameOnBand), frameFocused = frame(tbs.frameFocused), frameDisabled = frame(tbs.frameDisabled),
        text = named(tbs.text), caret = named(tbs.caret), selection = alpha(sel, sel.a * tbs.selection.alpha),
        disabled = named(tbs.disabled), hint = tbs.hint, hintInk = copy(col.hintInk) }
    local fo = t.buttonStyle.standard.focused
    t.controlFrames = fo.outline.a > 0 and fo.outlineW > 0
    -- UI design system story 5 (CAP-6, CAP-8): a game screen restyled in place (ui/game/look.lua). frame: whether the
    -- theme restyles the game's own widgets at all (nightmare keeps today's look: false, nothing below is drawn);
    --   panel     the CONFIGURE panel's flat background (color.panel; the worn panel material comes off)
    --   rule, ruleH  the rules under the game tab bar and above the key-hint footer (color.divider, panel.rule)
    --   tabBar    the game tab bar's height (the tabs centred in it), as the standard panel's top bar
    --   strip     a game row's background (the worn strip at this alpha: 0, none) and rowFocus the band of the row
    --             holding keyboard or pad focus (solid, as Mod Manager's rows show it)
    --   arrow, arrowHot  a game picker's arrows (MultipleSelectBox_C) idle and hovered or focused (the accent)
    --   footerGap the space between the scrolling body's visible bottom and the footer's top
    --   accent, frameW  story 41: the hover frame of a game card (outline only): the accent colour and the 2-unit frame width
    t.gameScreen = { frame = d.flat == true, panel = copy(col.panel), rule = copy(col.divider), ruleH = PANEL.rule,
        tabBar = PANEL.tabBar, strip = rgba(1, 1, 1, d.stripAlpha), rowFocus = alpha(col.rowFocus, d.flat and 1 or col.rowFocus.a),
        arrow = copy(col.text), arrowHot = d.flat and copy(col.accent) or copy(col.hot), footerGap = sp.s,
        -- story 41: a game card's hover frame (outline only): the accent and the width of buttonStyle.standard's hover frame
        accent = copy(col.accent), frameW = t.buttonStyle.standard.hover.outlineW,
        -- release 15 polish story 8: the inks of text printed on the Journal's paper (nil in a theme without the roles)
        paper = { ink = copy(col["paper-ink"]), quiet = copy(col["paper-ink-quiet"]) },
        -- story 47: the game's World Settings tabs (UNNWorldSettingsTab, a UButton) drawn flat as Mod Manager's tabs: hover and
        -- pressed face tints (a button brush cannot draw a bottom line, so the plate stands for hover), the label inks of the
        -- tab role (idle, hot, selected) and the underline of the shown tab (the game's own marker image, accent, underlineH high)
        tab = { hover = alpha(col.plate, 0.6), pressed = copy(col.plate), idle = copy(ty.tab.color), hot = copy(ty.tab.hot),
            selected = copy(ty.tab.selected), underline = copy(col.accent), underlineH = d.focus.underline, font = ty.tab } }
    -- UI design system story 9 (CAP-1): the new kinds' tables, every value a token of d.kinds resolved here (colours by
    -- name through named(), so an accent swap recolours the drop-down's frame and the option's focus bar). Each ink drawn
    -- on a fill is checked for 4.5:1 (M.problems names a miss; core.ui logs one WARN each).
    M.buildKinds(t, d, named, copy)
    -- entry.lua scales relative to the game's own label (the menu column's button), not to a theme: see entry.lua.
    return t
end

-- UI design system story 9: the new kinds' component tables (build() calls it with its own colour resolver).
--   dropdown   { height, width (default), padX, gap (value to count), chevronGap, face ("strip": the game's strip and
--              selection material as buttonStyle.standard draws them; "flat": StyleFlat in buttonStyle.standard's states,
--              focused and open = the focused state), value, count (roles), chevron { art ("arrow": the game's
--              arrow_right; else a theme.coreArt key), angle, size { w, h }, tint, hot (hovered, focused, open) },
--              list { material (a theme.materials key drawn as brush[key], or "none"), fill, outline, outlineW, pad (the
--              card's padding), gap (from the control), visible (options shown before it scrolls), optionH, optionPadX,
--              tickSize, tickGap, label, count (roles), current { band, ink, outline, outlineW }, focus { face
--              ("selection": the selection material; "none"), band, bar, barW }, empty, tick (colours), backdrop } }
--   filterline { font, number (roles), gap, plate { material, fill, font, padX, padY, gap }, clearGap, glyph }
--   badge      { font, padX, padY, outlineW, levels[level] = { ink, border, fill } }, levelNames
--   tooltip    { widget ("game": W_ToolTip3_C; "core": WBP_<Core>Tooltip), fill, outline, outlineW, padX, padY, maxWidth, font }
--   progress   { height, width, segGap, trackTexture (hp_bar under the track colour), fillTexture (hp_bar_fill under the
--              fill colour), track, fill }
--   spinner    { pieces, period, radius, pieceSize, round, tint, outline, outlineW }
--   confirm    { scrim, material, fill, outline, outlineW, padX, padY, title, body (roles), wrap, align (the texts),
--              buttons ("center" | "right"), gap, buttonGap, hints (the key-hint bar ENTER CHOOSE, ESC CANCEL) }
function M.buildKinds(t, d, named, copy)
    local k, col = d.kinds, d.color
    local function roleCopy(r) return { font = r.font, size = r.size, color = named(r.color), case = r.case, tracking = r.tracking } end
    local function check(what, ink, under)
        if under.a <= 0 then under = col.panel end
        local ratio = M.contrast(ink, under)
        if ratio < M.MIN_CONTRAST then
            M.problems[#M.problems + 1] = string.format("theme %s: %s reaches only %.2f:1 (at least %.1f:1 wanted)", d.name, what, ratio, M.MIN_CONTRAST)
        end
    end
    local dd = k.dropdown
    local l = dd.list
    t.dropdown = { height = dd.height, width = dd.width, padX = dd.padX, gap = dd.gap, chevronGap = dd.chevronGap, face = dd.face,
        value = roleCopy(dd.value), count = roleCopy(dd.count),
        chevron = { art = dd.chevron.art, angle = dd.chevron.angle, size = { w = dd.chevron.size.w, h = dd.chevron.size.h },
            tint = named(dd.chevron.tint), hot = named(dd.chevron.hot) },
        list = { material = l.material, fill = named(l.fill), outline = named(l.outline), outlineW = l.outlineW, pad = l.pad, gap = l.gap,
            visible = l.visible, optionH = l.optionH, optionPadX = l.optionPadX, tickSize = l.tickSize, tickGap = l.tickGap,
            label = roleCopy(l.label), count = roleCopy(l.count),
            current = { band = named(l.current.band), ink = named(l.current.ink), outline = named(l.current.outline), outlineW = l.current.outlineW },
            focus = { face = l.focus.face, band = named(l.focus.band), bar = named(l.focus.bar), barW = l.focus.barW },
            empty = named(l.empty), tick = named(l.tick), backdrop = named(l.backdrop) } }
    local face = dd.face == "flat" and named(t.buttonStyle.standard.normal.face) or col.panel
    check("the drop-down's value", t.dropdown.value.color, face)
    check("the open list's options", t.dropdown.list.label.color, t.dropdown.list.fill)
    check("the open list's current option", t.dropdown.list.current.ink, t.dropdown.list.current.band)
    local fl = k.filterline
    t.filterline = { font = roleCopy(fl.font), number = roleCopy(fl.number), gap = fl.gap, clearGap = fl.clearGap, glyph = fl.glyph,
        plate = { material = fl.plate.material, fill = named(fl.plate.fill), font = roleCopy(fl.plate.font), padX = fl.plate.padX,
            padY = fl.plate.padY, gap = fl.plate.gap } }
    check("the filter line's text", t.filterline.font.color, col.panel)
    check("a filter plate's text", t.filterline.plate.font.color, fl.plate.material == "none" and t.filterline.plate.fill or col.panel)
    local b = k.badge
    t.badge = { font = roleCopy(b.font), padX = b.padX, padY = b.padY, outlineW = b.outlineW, levels = {},
        levelNames = { "error", "info", "neutral", "off", "warn" } }
    for _, n in ipairs(t.badge.levelNames) do
        local lv = col.badge[n]
        t.badge.levels[n] = { ink = copy(lv.ink), border = copy(lv.border), fill = copy(lv.fill) }
        if n ~= "off" then check("the " .. n .. " badge's ink", lv.ink, lv.fill) end -- off is dimmed on purpose
    end
    local tp = k.tooltip
    t.tooltip = { widget = tp.widget, fill = named(tp.fill), outline = named(tp.outline), outlineW = tp.outlineW, padX = tp.padX,
        padY = tp.padY, maxWidth = tp.maxWidth, font = roleCopy(tp.font) }
    if tp.widget == "core" then check("the tooltip's text", t.tooltip.font.color, t.tooltip.fill) end
    local pg = k.progress
    t.progress = { height = pg.height, width = pg.width, segGap = pg.segGap, trackTexture = pg.trackTexture, fillTexture = pg.fillTexture,
        track = named(pg.track), fill = named(pg.fill) }
    local sp = k.spinner
    t.spinner = { pieces = sp.pieces, period = sp.period, radius = sp.radius, pieceSize = sp.pieceSize, round = sp.round,
        tint = named(sp.tint), outline = named(sp.outline), outlineW = sp.outlineW }
    local cf = k.confirm
    t.confirm = { scrim = cf.scrim == "backdrop" and copy(t.backdrop) or named(cf.scrim), material = cf.material, fill = named(cf.fill),
        outline = named(cf.outline), outlineW = cf.outlineW, padX = cf.padX, padY = cf.padY, title = roleCopy(cf.title),
        body = roleCopy(cf.body), wrap = cf.wrap, align = cf.align, buttons = cf.buttons, gap = cf.gap, buttonGap = cf.buttonGap,
        hints = cf.hints }
    check("the confirm's body", t.confirm.body.color, cf.material == "none" and t.confirm.fill or col.panel)
    -- UI design system story 50: the help line (a window's or a game screen's, above the key-hint bar): one line of the
    -- meta role's font in a fixed-height slot (design language story 2: lineH plus padY each side), gap units above it. The text
    -- never changes the slot.
    local hm = d.type.meta
    local hLineH = math.ceil(hm.size * 1.3)
    -- Design language story 2 (user, 2026-12-18): exactly one line (DESIGN C36, help-lines: 1), padY above and below it in
    -- the slot; padX is its inset from the zone face's edge.
    local hPadY = d.space.xs
    t.help = { lines = 1, lineH = hLineH, padY = hPadY, padX = d.space.s, height = hLineH + 2 * hPadY, gap = d.space.s, font = roleCopy(hm) }
    t.help.font.color = copy(col.text) -- DESIGN C36: the body is `text`, not the meta role's colour (dim in Polar Night)
    check("the help line's text", t.help.font.color, col.panel)
    for _, role in ipairs({ "paper-ink", "paper-ink-quiet" }) do
        check("the " .. role .. " role on the lightest paper", col[role], M.paper.lightest)
        check("the " .. role .. " role on worn paper", col[role], M.paper.worn)
    end
    -- the zone face composited over the panel (Nightmare's is a translucent tint)
    local za = col.zone.a
    local zoneOver = { r = col.zone.r * za + col.panel.r * (1 - za), g = col.zone.g * za + col.panel.g * (1 - za),
        b = col.zone.b * za + col.panel.b * (1 - za), a = 1 }
    check("the help line's text on a zone face", t.help.font.color, zoneOver)
    -- Design language story 2 (CAP-16): the fixed zones. face: the colour a zone sits on (color.zone); bannerLines: how many
    -- lines the banner shows before bannerMore; bannerH: its fixed height (that many lines of the notice's text plus
    -- bannerPadY above and below); bodyPad: scroll padding under the body's last row (it clears the footer divider);
    -- hintPadX: the hint bar's inset from the face's edge.
    local nf = t.notice.font
    local nLineH = math.ceil(nf.size * 1.3)
    t.zone = { face = copy(col.zone), bannerLines = 3, bannerMore = "\u{2026}more", bannerPadY = d.space.xs,
        bannerH = 3 * nLineH + 2 * d.space.xs, bodyPad = d.space.s, hintPadX = d.space.s }
end

M.themes = { nightmare = build(NIGHTMARE), ["polar-night"] = build(POLAR_NIGHT) }
M.names = { "nightmare", "polar-night" }
M.DEFAULT = "nightmare"
-- the legacy look names (style.look = "game" | "plain"): public (style.look is an alias of style.theme), so they stay
M.lookAlias = { game = "nightmare", plain = "polar-night" }

-- UI design system story 8: WBP_<Core>Button StyleFlat's arguments after its Target (pure; button.lua for core's own
-- buttons and game/look.lua for the game's, so both draw from one list): per state normal (focused: the focused state
-- instead, the focus look), hover, pressed, disabled { face, outline, outlineW, label (the foreground) }, then the
-- pressed shift. bs: a theme's buttonStyle[variant]. A state's foreground, when it has one, is given instead of label.
local function stateArgs(out, s, face, outline, w, label)
    for _, v in ipairs({ face.r, face.g, face.b, face.a, outline.r, outline.g, outline.b, outline.a, w, label.r, label.g, label.b, label.a }) do
        out[#out + 1] = v
    end
end
-- Release 15 polish story 5: the look of the Journal's own Hide minimap button (V8.3.8 reading, 2026-12-18), the fallback
-- of journalbtn.lua when that button can't be read (a map without a minimap, an unreadable property): flat slate faces
-- (linear colours), its label in Alumni Sans SemiBold 16, 14 / 5 padding in all (its style's 10 / 3 and the label slot's 4 / 2). The live reading wins; this is never the first choice.
M.journalButton = {
    face = { normal = { r = 0.038, g = 0.063, b = 0.068, a = 1 }, hover = { r = 0.095, g = 0.135, b = 0.140, a = 1 },
        pressed = { r = 0.023, g = 0.039, b = 0.040, a = 1 } },
    label = { r = 0.90, g = 0.88, b = 0.79, a = 1 }, font = "SemiBold", size = 16, pad = { l = 14, t = 5, r = 14, b = 5 },
}
function M.flatArgs(bs, focused)
    local out = {}
    for _, s in ipairs({ focused and bs.focused or bs.normal, bs.hover, bs.pressed, bs.disabled }) do
        stateArgs(out, s, s.face, s.outline, s.outlineW, s.foreground or s.label)
    end
    out[#out + 1] = bs.pressed.shift
    return out
end
-- StyleFlat's arguments for a game text box's frame Button (ts: a theme's textboxStyle): normal, hover and pressed the
-- frame (focused: frameFocused; a text box has no hover look), disabled frameDisabled; the foregrounds the text and
-- disabled colours; no shift.
function M.frameArgs(ts, focused)
    local out = {}
    local n = focused and ts.frameFocused or ts.frame
    for _, f in ipairs({ n, n, n }) do stateArgs(out, f, f.fill, f.outline, f.outlineW, ts.text) end
    local d = ts.frameDisabled
    stateArgs(out, d, d.fill, d.outline, d.outlineW, ts.disabled)
    out[#out + 1] = 0
    return out
end

-- resolve(name) -> the theme table (nil: the default). Raises on an unknown name (callers validate first).
function M.resolve(name)
    if name == nil then return M.themes[M.DEFAULT] end
    local t = M.themes[name]
    if not t then error("theme.resolve: unknown theme " .. tostring(name), 2) end
    return t
end
-- A role of a theme (a style.font alias or a role name); nil when it is neither.
function M.roleOf(th, name)
    if type(name) ~= "string" then return nil end
    return th.type[M.fontAlias[name] or name]
end
-- Space units of a gap / padding name in a theme (nil for an unknown name).
function M.gapUnits(th, name) return th.gap[name] end
function M.padUnits(th, name) return th.padding[name] end

-- deep copy (core.ui.theme.get): a caller's changes never reach the theme
local function deep(v, seen)
    if type(v) ~= "table" then return v end
    seen = seen or {}
    if seen[v] then return seen[v] end
    local out = {}
    seen[v] = out
    for k, x in pairs(v) do out[deep(k, seen)] = deep(x, seen) end
    return out
end
M.deepCopy = deep

-- ---------------------------------------------------------------- compatibility (every name a reader used before)
-- M.game: an internal alias of themes.nightmare (story 21's game look), for readers in old tests; core's own code reads
-- themes.nightmare and no public doc names it. The top-level tables are nightmare's. theme.focusChipColors keeps
-- story 39's shape (Mod Manager's screen driver reads CinematicBaseColor) and takes the Polar Night accent.
local N = M.themes.nightmare
M.game = N
M.focusChipColors = M.themes["polar-night"].focusChipColors
M.textFonts = N.textFonts
for _, k in ipairs({ "background", "padding", "button", "buttonHover", "buttonPressed", "disabledOpacity", "listInset",
    "listRowPadY", "listRowPadX", "backdrop", "window", "reorder", "icons", "imageSize", "iconSize", "iconGap", "imageTint",
    "dimmed", "white", "tabs", "hints", "notice", "marker", "checkboxSize", "plainControl", "plainControlFont" }) do
    M[k] = N[k]
end

return M
