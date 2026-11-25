-- Core's theme (story 8, "Style"): the presets every mod's elements share, so mods using presets look the same and a
-- later setting can restyle them all at once. Values are plain numbers: colours 0..1, padding in canvas units.
-- Explicit colours in a style override the theme. Read-only for callers; core may change the values in a minor version.
local M = {}

M.background = {
    none = { r = 0, g = 0, b = 0, a = 0 },     -- no box (the default: exactly the unstyled widget)
    dim  = { r = 0, g = 0, b = 0, a = 0.35 },  -- black at 35%
    dark = { r = 0, g = 0, b = 0, a = 0.70 },  -- black at 70%
}
M.backgroundNames = { "none", "dim", "dark" }

M.padding = { none = 0, tight = 4, normal = 8, loose = 12 }
M.paddingNames = { "none", "tight", "normal", "loose" }

-- Padding when a style has a background but names no padding, so a box never hugs the text.
M.paddingWithBackground = "normal"

-- Story 14: a panel with no style is still a visible box.
M.panelDefault = { background = "dim", padding = "normal" }

-- Story 15: buttons. The background is the button's face (a style's background replaces it); hover and pressed are
-- the theme's, whatever the face. A disabled button keeps its face and is drawn at disabledOpacity.
M.button        = { r = 0.10, g = 0.10, b = 0.10, a = 0.85 }
M.buttonHover   = { r = 0.24, g = 0.24, b = 0.24, a = 0.90 }
M.buttonPressed = { r = 0.04, g = 0.04, b = 0.04, a = 0.95 }
M.buttonPadding = "tight"
M.disabledOpacity = 0.45

-- Story 21 (Mod Manager story 2): lists, rows and windows.
M.listDefault = { background = "dim", padding = "normal" } -- an unstyled list is a visible box, like a panel
M.listInset = 4 -- core story 27: a list's children keep 4 units clear of its right edge (nothing cut at the scrollbar side)
-- Core story 39 (0.15.4, the user's answer 2026-11-18): a row in a list is a little taller, so a 28-unit icon no longer
-- fills it: listRowPadY more padding above and below its content than its style gives, and listRowPadX on each side
-- (the list's scroll area clips at its edge, so the focus chip on a row's first control needs room there too). The
-- focus chip uses that room.
M.listRowPadY = 4
M.listRowPadX = 4
M.backdrop = { r = 0, g = 0, b = 0, a = 0.85 }               -- a window's backdrop over the whole viewport
-- Core story 27 (core 0.12.0): the card a window's content sits on, centred and hugging the content plus padding.
-- Internal: dependents can't set it. background.game in the game look, background.plain when the game look's assets
-- can't be loaded; margin: the least space left between the card and each viewport edge (larger content is clamped).
M.window = {
    background = { game = { r = 0.012, g = 0.016, b = 0.020, a = 0.92 }, plain = { r = 0.05, g = 0.05, b = 0.05, a = 0.90 } },
    padding = 24,
    margin = 32,
    stackGap = 16,   -- between two non-empty corner stacks side by side or one above the other (the hug rule)
}

-- Story 21: the game's own look (style.look = "game", the default on the menu and screen hosts), copied from the
-- title screen's Remaster styles (docs/mod-manager-research.md 1.4). The game's assets are referenced by path and
-- loaded at runtime; nothing of the game's is shipped. An asset that fails to load leaves that element in the plain
-- look (one WARN per asset).
M.game = {
    fonts = {   -- asset paths: package and asset name (AssetRegistryHelpers:GetAsset)
        ExtraBold = { pkg = "/Game/Fonts/Remaster/AlumniSans-ExtraBold_Font", name = "AlumniSans-ExtraBold_Font" },
        SemiBold  = { pkg = "/Game/Fonts/Remaster/AlumniSans-SemiBold_Font", name = "AlumniSans-SemiBold_Font" },
        Regular   = { pkg = "/Game/Fonts/Remaster/AlumniSans-Regular_Font", name = "AlumniSans-Regular_Font" },
    },
    materials = {
        strip     = { pkg = "/Game/Graphics/MainMenu/Styles/Remaster/M_NN_WornStrip", name = "M_NN_WornStrip" },
        selection = { pkg = "/Game/Graphics/MainMenu/Styles/Remaster/M_NN_CinematicSelection", name = "M_NN_CinematicSelection" },
    },
    -- text styles: style.font on a game-look text (default body)
    textFonts = {
        title   = { font = "ExtraBold", size = 34 },
        heading = { font = "SemiBold", size = 26 },
        body    = { font = "Regular", size = 22 },
        small   = { font = "Regular", size = 18 },
    },
    textFontNames = { "title", "heading", "body", "small" },
    buttonFont = { font = "SemiBold", size = 22 },         -- the menu's secondary buttons (OPTIONS, QUIT)
    text         = { r = 0.82, g = 0.85, b = 0.84, a = 1 },
    textHover    = { r = 0.96, g = 0.97, b = 0.94, a = 1 },
    textDisabled = { r = 0.36, g = 0.41, b = 0.43, a = 0.55 },
    shadowA = 0,                                           -- the game's texts have no shadow
    buttonTint = { r = 1, g = 1, b = 1, a = 0.52 },        -- M_NN_WornStrip on a button
    rowTint = { r = 1, g = 1, b = 1, a = 0.72 },           -- M_NN_WornStrip behind a row
    -- Core story 30 (0.12.2): the focused row's strong look, a full-row band. On: a dynamic instance of the selection
    -- material (M_NN_CinematicSelection, whose own fill is near-black) with these fill colours, in focusRowTint.
    -- false: 0.12.1's look (the selection material itself, in rowTint). The colours are the story's start values,
    -- chosen for a visible dark red band under light text.
    focusRowStrong = true,
    focusRowColors = {                                     -- the material's vector parameters, set on the instance
        CinematicBaseColor = { r = 0.10, g = 0.012, b = 0.006, a = 1 },
        CinematicWearColor = { r = 0.16, g = 0.02, b = 0.01, a = 1 },
    },
    focusRowTint = { r = 1, g = 1, b = 1, a = 1 },         -- the workspace's docs/game-ui-components.md 3.3: hovered M_NN_CinematicSelection, tint alpha 1.0
    -- Core story 38 (0.16.0): drag to reorder. accent: the insertion line; carryRowColors: a row picked up with the
    -- keyboard or gamepad (a third instance of the selection material, hotter than the band, in focusRowTint).
    accent = { r = 0.96, g = 0.97, b = 0.94, a = 1 },
    carryRowColors = {
        CinematicBaseColor = { r = 0.30, g = 0.06, b = 0.02, a = 1 },
        CinematicWearColor = { r = 0.45, g = 0.10, b = 0.03, a = 1 },
    },
    -- Core story 39 (0.15.4): the focus chip. While the keyboard or gamepad owns the focus, the focused control inside a
    -- row draws its own face (button, checkbox) or background (choice, slider) with a second instance of the selection
    -- material, its fill clearly brighter than the band (focusChipColors, in focusChipTint), its icon or text in
    -- focusChipInk (story 41).
    -- Without an instance (none alive inside core's key and click handling, or creating it failed) the chip is the solid
    -- focusChipSolid (a brush colour, no asset). An icon-only control's chip reaches focusChipPad units beyond its icon
    -- (at most half the row's gap and the row's own padding, listRowPadX / listRowPadY included). The colours were
    -- retuned from the first VM shots (2026-11-18) to a light red; core story 41 (0.15.5) made it light blue, because the
    -- red was hard to tell from the game's red tick behind a ticked checkbox. Shown only while the input mode is keys
    -- (focus.lua).
    -- focusChipColor is the one chip colour: #6dd5ed, linear (the material's vector parameters and Slate brush colours
    -- are FLinearColor): sRGB c/255 -> ((c/255 + 0.055) / 1.055)^2.4 = 109 -> 0.1529, 213 -> 0.6654, 237 -> 0.8469.
    -- focusChipColors (base and wear) and focusChipSolid are derived from it below; focusChipInk (the chip's icon, label,
    -- choice value and slider number) is set with the derived values below.
    focusChipColor = { r = 0.1529, g = 0.6654, b = 0.8469, a = 1 },
    focusChipTint = { r = 1, g = 1, b = 1, a = 1 },
    focusChipPad = 4,
    buttonPadding = { l = 12, t = 4, r = 12, b = 4 },
    buttonMinHeight = 44,
    -- Mod Manager story 4: the controls. A choice's value and arrows and a slider's number box in AlumniSans (the
    -- Settings menu's body font) in the menu's text colours, on the worn strip; the slider's bar and handle copied from
    -- the Settings menu's own slider (its widget-tree template, read live), else WBP_<Core>Slider's generated copy of it
    -- (bar 2 px (0.44, 0.51, 0.52, 0.8), hover (0.7, 0.79, 0.79, 1); handle 8x20 (0.86, 0.92, 0.89, 1), hover (1, 1, 0.97, 1)).
    controlFont = { font = "Regular", size = 22 },
    controlTint = { r = 1, g = 1, b = 1, a = 0.52 },       -- M_NN_WornStrip behind a choice and a slider's number box
    sliderTemplate = { pkg = "/Game/Graphics/MainMenu/SettingsMenu", name = "SettingsMenu_C", sub = "WidgetTree.Slider" },
    -- Core story 33 (0.15.0): game-style rows. The game's tooltip widget (the create-server screen's "?" tooltips; its
    -- Description FText is shown, wrapped at 400) and the game's picker (choice widget = "game"); and the look a
    -- game-style row falls back to when its like row isn't a game row: the worn strip (rowTint), the body font in the
    -- menu's text colour, these slots (HorizontalBoxSlot padding l, t, r, b; size Fill 1 for the label, Auto otherwise;
    -- vertical alignment Center).
    tooltipWidget = { pkg = "/Game/HexTree/Widgets/Elements/W_ToolTip3", name = "W_ToolTip3_C" },
    -- Core story 48: the game's enemy tooltip panel (the create-world cards' GetToolTipWidget makes one; its labels are
    -- bindings on its fields Name, Diffculty, Description and Status, read on every paint), made by core.fn for a tip.
    enemyTooltipWidget = { pkg = "/Game/HexTree/Widgets/Elements/W_ToolTip_EnemySelect", name = "W_ToolTip_EnemySelect_C" },
    pickerWidget = { pkg = "/Game/Graphics/MainMenu/Components/MultipleSelectBox", name = "MultipleSelectBox_C" },
    likeFallback = { labelPad = { l = 12, t = 4, r = 12, b = 4 }, helpPad = { l = 8, t = 0, r = 12, b = 0 } },
}

-- Core story 38 (0.16.0): drag to reorder rows in a list. edge: the auto-scroll zone at a list's top and bottom (units);
-- speed: the auto-scroll speed at the edge itself (units per second, proportional to the pointer's depth in the zone);
-- lineH: the insertion line's height; lift: a carried row's render translation to the right; sourceOpacity: a dragged
-- row's opacity while its copy follows the pointer; holdMs: how long A or Enter is held on a row to pick it up (a
-- shorter press is a tap: the control's own action); loopMs: the drag and hold loop's period.
M.reorder = { edge = 32, speed = 600, lineH = 2, lift = 8, sourceOpacity = 0.4, holdMs = 400, loopMs = 16 }

-- Story 24 (core 0.8.0, Mod Manager CAP-2): images and icons. Core's own icons are white on transparent 128x128
-- textures in core's pak (/Game/Mods/<Core>/Icons/T_<Key in CamelCase>), tinted at runtime; key -> asset name.
M.icons = {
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
M.imageSize = 32                                   -- an image's default size (square), canvas units
M.iconSize = 24                                    -- a button icon's default size
M.iconGap = 8                                      -- between a button's icon and its label (core's widget, fixed)
M.imageTint = { r = 1, g = 1, b = 1, a = 1 }       -- an image's default tint: the texture as it is
M.dimmed = M.game.textDisabled                     -- dimmed = true: the game's disabled colour
M.white = { r = 1, g = 1, b = 1, a = 1 }           -- a plain button's label and icon (the generator's)
-- Core story 41 (0.15.5): the focus chip's derived values (theme.game.focusChipColor above). Readers such as Mod
-- Manager's screen driver read focusChipColors.CinematicBaseColor: the table keeps story 39's shape.
do
    local g = M.game
    local function copy(c) return { r = c.r, g = c.g, b = c.b, a = c.a } end
    g.focusChipColors = {                          -- the material's vector parameters, set on the chip instance
        CinematicBaseColor = copy(g.focusChipColor),
        CinematicWearColor = copy(g.focusChipColor),
    }
    g.focusChipSolid = copy(g.focusChipColor)      -- the chip without an instance (a brush colour)
    -- the content on the chip (story 41): near-black, sRGB #101418 (the panel as drawn in the VM shot), linear, because
    -- white read poorly on the light blue in the first VM shot (sp-mm-chip-cfg.png: white gear on #6dd5ed, contrast about
    -- 1.7:1)
    g.focusChipInk = { r = 0.0052, g = 0.0070, b = 0.0091, a = 1 }
    -- Core story 42 (0.17.1): behind a chipped checkbox's icon (WBP_<Core>Button's IconBack), so its transparent inside
    -- stays as dark as unfocused instead of showing the light chip: the panel as an unfocused checkbox shows it through
    -- its inside (the card, theme.window's game background, over the row), measured in the VM shot as sRGB #101418,
    -- linear; opaque. Its own value: a later change to focusChipInk's contrast must not change the checkbox's inside.
    g.focusChipBack = { r = 0.0052, g = 0.0070, b = 0.0091, a = 1 }
end

-- Core story 55 (the approved mockups, "Shared Nucleus pieces"): a tab bar (tabs.lua). Colours from the mockup's sRGB
-- hex, linear as story 41 converts them ((c/255 + 0.055) / 1.055)^2.4: idle text #9aa3ab; hover or focus: a 2-unit
-- underline #d0443a and text #eaeeed; selected: plate #2c3034 and text #ffffff (focused too: plate and underline); a
-- badge after the label #e8b84a; disabled: text at theme.dimmed, no hover look. The label in the game's button font.
M.tabs = {
    idle      = { r = 0.3231, g = 0.3663, b = 0.4072, a = 1 },
    hot       = { r = 0.8228, g = 0.8550, b = 0.8469, a = 1 },
    underline = { r = 0.6308, g = 0.0578, b = 0.0423, a = 1 },
    plate     = { r = 0.0252, g = 0.0296, b = 0.0343, a = 1 },
    selected  = { r = 1, g = 1, b = 1, a = 1 },
    badge     = { r = 0.8070, g = 0.4793, b = 0.0685, a = 1 },
    none      = { r = 0, g = 0, b = 0, a = 0 },
    font      = { font = "SemiBold", size = 22 },
    padX = 16, padY = 6, gap = 4, -- the plate's padding around the label; the space between two tabs
}
-- Core story 55: the key-hint bar (hints.lua), full width at the bottom of a window's card under a 1-unit rule.
-- height: the bar's fixed height (WBP_<Core>Screen's HintBox); gap: the space above it (CoreGen's, fixed); glyph: each
-- glyph's size (at least 18 px at 1080p, XAG 101); itemGap: between two hints. Glyphs are drawn untinted (white).
M.hints = {
    height = 40,
    gap = 8,
    glyph = 28,
    itemGap = 16,
    rule = { r = 1, g = 1, b = 1, a = 0.18 },
    font = { font = "SemiBold", size = 20 },
}
-- Core story 55: the glyphs, a subset of Kenney's Input Prompts 1.5A (CC0, art/glyphs/README.md), in core's pak as
-- /Game/Mods/<Core>/Glyphs/T_<name>. glyphs[device][key] -> the texture names a hint key shows (lbrb: two; b is
-- BACK's own: core's nav keys, Escape on the keyboard).
M.glyphs = {
    gamepad = { a = { "xbox_button_a" }, b = { "xbox_button_b" }, x = { "xbox_button_x" }, y = { "xbox_button_y" },
        lb = { "xbox_lb" }, rb = { "xbox_rb" }, lbrb = { "xbox_lb", "xbox_rb" }, dpad = { "xbox_dpad" } },
    keyboard = { a = { "keyboard_enter" }, b = { "keyboard_escape" }, x = { "keyboard_x" }, y = { "keyboard_y" },
        lb = { "keyboard_q" }, rb = { "keyboard_e" }, lbrb = { "keyboard_q", "keyboard_e" }, dpad = { "keyboard_arrows" } },
}
M.glyphNames = { "keyboard_arrows", "keyboard_e", "keyboard_enter", "keyboard_escape", "keyboard_q", "keyboard_x", "keyboard_y",
    "xbox_button_a", "xbox_button_b", "xbox_button_x", "xbox_button_y", "xbox_dpad", "xbox_lb", "xbox_rb" }
M.hintKeys = { "a", "dpad", "lb", "lbrb", "rb", "x", "y" } -- the keys a hint item names (b is BACK's own)

-- Core story 59 (core 0.37.0, the approved mockups' States board): the notice bar (notice.lua). A fixed height whatever
-- its content; minWidth: a hugging notice's least width; per level the background and the text and icon tint (sRGB from
-- the mockup, linear as story 41 converts them: info #14283b / #b8d8f3, warn #3b2f14 / #f3dfa8, error #3b1614 /
-- #f3b4aa) and core's icon (24 units, so colour isn't the only signal, XAG 102). padX: the space at both ends; gap:
-- between the icon, the text and the action. The text in the game's button font.
M.notice = {
    height = 40,
    minWidth = 320,
    icon = 24,
    padX = 12,
    gap = 10,
    font = { font = "SemiBold", size = 20 },
    levels = {
        info  = { bg = { r = 0.0070, g = 0.0212, b = 0.0437, a = 1 }, ink = { r = 0.4793, g = 0.6867, b = 0.8963, a = 1 }, icon = "info" },
        warn  = { bg = { r = 0.0437, g = 0.0284, b = 0.0070, a = 1 }, ink = { r = 0.8963, g = 0.7379, b = 0.3916, a = 1 }, icon = "warning" },
        error = { bg = { r = 0.0437, g = 0.0080, b = 0.0070, a = 1 }, ink = { r = 0.8963, g = 0.4564, b = 0.4020, a = 1 }, icon = "error" },
    },
    levelNames = { "error", "info", "warn" },
}
-- Core story 59: a row's custom-value marker (row.lua): a column this wide at the row's left edge, and the dot (an
-- 8-unit circle, WBP_<Core>Row's Dot showing Icons/T_Dot) in the tab badge's colour #e8b84a.
-- CGS story 23 (core 0.41.0): a game grid item's dot (ui/game/grid.lua's marker): gridDot units, at the item's top-right
-- corner gridDotPad units in from its top and right edges, in the same colour (Icons/T_Dot on a core Image).
M.marker = {
    column = 16,
    dot = 8,
    color = { r = 0.8070, g = 0.4793, b = 0.0685, a = 1 },
    gridDot = 10,
    gridDotPad = 4,
}

-- Mod Manager story 4 (core 0.10.0): the controls. A checkbox shows the game's checkbox textures (falling back to core's
-- checkbox-on / checkbox-off icons when they can't be loaded), sizes 16-64 (default 28).
M.checkboxOn = { game = "/Game/Graphics/MainMenu/Textures/checkbox_ticked.checkbox_ticked" }
M.checkboxOff = { game = "/Game/Graphics/MainMenu/Textures/checkbox_unticked.checkbox_unticked" }
M.checkboxSize = 28
M.plainControl = { r = 0.10, g = 0.10, b = 0.10, a = 0.85 } -- a plain-look choice's and number box's background (a button's face)
M.plainControlFont = 18                                      -- the engine font's size in the plain look (the generator's)

return M
