-- Shared state and helpers of core's UI helpers (internal; not public API). One copy per Lua state: every dependent
-- requires its own, so elements, HUD paths and counters are per mod. Holds no UObject between calls: only strings,
-- numbers, weak-handle integers and plain tables (AGENTS.md, "Blueprint mods").
local BASE = (...):gsub("%.ui%.common$", "")
local V = require(BASE .. ".version")

local C = {}
C.NAME = V.name
C.LOWER = V.name:lower()
C.UI = C.LOWER .. ".ui"                -- "nucleus.ui": the prefix of every error message
C.TEXT_PKG = "/Game/Mods/" .. C.NAME .. "/WBP_" .. C.NAME .. "Text"
C.TEXT_SHORT = "WBP_" .. C.NAME .. "Text_C"
C.TEXT_CLASS = C.TEXT_PKG .. "." .. C.TEXT_SHORT
C.HUD_CLASS = "/Game/Graphics/Inventory/InventoryUI.InventoryUI_C"
C.HUD_SHORT = "InventoryUI_C"
-- Story 14: WBP_<Core>Panel (Border "Background" -> Overlay -> VerticalBox "VBox" / HorizontalBox "HBox").
C.PANEL_PKG = "/Game/Mods/" .. C.NAME .. "/WBP_" .. C.NAME .. "Panel"
C.PANEL_SHORT = "WBP_" .. C.NAME .. "Panel_C"
C.PANEL_CLASS = C.PANEL_PKG .. "." .. C.PANEL_SHORT
-- Story 15: WBP_<Core>Button (Button "Btn" -> TextBlock "Label"); its OnClicked calls <Core>_OnClicked on itself.
C.BUTTON_PKG = "/Game/Mods/" .. C.NAME .. "/WBP_" .. C.NAME .. "Button"
C.BUTTON_SHORT = "WBP_" .. C.NAME .. "Button_C"
C.BUTTON_CLASS = C.BUTTON_PKG .. "." .. C.BUTTON_SHORT
C.CLICK_FN = C.BUTTON_CLASS .. ":" .. C.NAME .. "_OnClicked"
-- UI design system story 33: the button's Btn OnUnhovered bound event (event 1 is OnHovered; confirm in a VM object dump);
-- focus.lua drops the hover look on it in mouse mode.
C.UNHOVER_FN = C.BUTTON_CLASS .. ":BndEvt__WBP_" .. C.NAME .. "Button_Btn_K2Node_ComponentBoundEvent_2_OnButtonHoverEvent__DelegateSignature"
C.JOURNAL_PKG = "/Game/Graphics/Journal/Journal"
C.JOURNAL_SHORT = "Journal_C"
C.JOURNAL_CLASS = C.JOURNAL_PKG .. "." .. C.JOURNAL_SHORT
-- Story 21 (Mod Manager story 2): the title-screen menu, the game's own column button class, and core's list, row and
-- window widgets (WBP_<Core>List: SizeBox "Box" -> Border "Background" -> ScrollBox "Scroll" -> VerticalBox "VBox";
-- WBP_<Core>Row: Border "Background" -> HorizontalBox "HBox"; WBP_<Core>Screen: Overlay "Root" -> Border "Backdrop"
-- (hit-testable) + CanvasPanel "Canvas").
C.MENU_PKG = "/Game/Graphics/MainMenu/MainMenu"
C.MENU_SHORT = "MainMenu_C"
C.MENU_CLASS = C.MENU_PKG .. "." .. C.MENU_SHORT
C.GAME_BUTTON_PKG = "/Game/Hyper/UI/Widgets/Generic_Elements/Buttons/UI_Button_Master"
C.GAME_BUTTON_SHORT = "UI_Button_Master_C"
C.GAME_BUTTON_CLASS = C.GAME_BUTTON_PKG .. "." .. C.GAME_BUTTON_SHORT
C.LIST_PKG = "/Game/Mods/" .. C.NAME .. "/WBP_" .. C.NAME .. "List"
C.LIST_SHORT = "WBP_" .. C.NAME .. "List_C"
C.LIST_CLASS = C.LIST_PKG .. "." .. C.LIST_SHORT
C.ROW_PKG = "/Game/Mods/" .. C.NAME .. "/WBP_" .. C.NAME .. "Row"
C.ROW_SHORT = "WBP_" .. C.NAME .. "Row_C"
C.ROW_CLASS = C.ROW_PKG .. "." .. C.ROW_SHORT
-- Core story 36 (0.15.1): the row's OnMouseEnter override calls <Core>_OnHover on itself (focus.lua hooks it).
C.HOVER_FN = C.ROW_CLASS .. ":" .. C.NAME .. "_OnHover"
-- Design language story 41: the row's OnMouseButtonUp override (left button) calls <Core>_OnRowClick on itself (focus.lua hooks it).
C.ROWCLICK_FN = C.ROW_CLASS .. ":" .. C.NAME .. "_OnRowClick"
-- Core story 38 (0.16.0): drag to reorder. The row's OnDragDetected override calls <Core>_OnDragStart and its
-- OnDragCancelled <Core>_OnDragCancel; the list's OnDrop override calls <Core>_OnDrop (reorder.lua hooks all three); the
-- window's OnKeyUp override calls <Core>_OnNavUp (focus.lua: releasing A / Enter drops a held row). WBP_<Core>Lift is a
-- dragged row's lifted copy (SizeBox "Box" -> Border "Background" -> HorizontalBox "HBox").
C.DRAGSTART_FN = C.ROW_CLASS .. ":" .. C.NAME .. "_OnDragStart"
C.DRAGCANCEL_FN = C.ROW_CLASS .. ":" .. C.NAME .. "_OnDragCancel"
C.DROP_FN = C.LIST_CLASS .. ":" .. C.NAME .. "_OnDrop"
C.LIFT_PKG = "/Game/Mods/" .. C.NAME .. "/WBP_" .. C.NAME .. "Lift"
C.LIFT_SHORT = "WBP_" .. C.NAME .. "Lift_C"
C.LIFT_CLASS = C.LIFT_PKG .. "." .. C.LIFT_SHORT
C.SCREEN_PKG = "/Game/Mods/" .. C.NAME .. "/WBP_" .. C.NAME .. "Screen"
C.SCREEN_SHORT = "WBP_" .. C.NAME .. "Screen_C"
C.SCREEN_CLASS = C.SCREEN_PKG .. "." .. C.SCREEN_SHORT
C.NAVUP_FN = C.SCREEN_CLASS .. ":" .. C.NAME .. "_OnNavUp" -- core story 38
-- Story 24 (core 0.8.0): WBP_<Core>Image (SizeBox "Box" -> Image "Img") and core's icon textures (Icons/T_<Key>).
C.IMAGE_PKG = "/Game/Mods/" .. C.NAME .. "/WBP_" .. C.NAME .. "Image"
C.IMAGE_SHORT = "WBP_" .. C.NAME .. "Image_C"
C.IMAGE_CLASS = C.IMAGE_PKG .. "." .. C.IMAGE_SHORT
C.ICON_DIR = "/Game/Mods/" .. C.NAME .. "/Icons"
-- Mod Manager story 4 (core 0.10.0): the controls. A checkbox is an icon-only WBP_<Core>Button (its click hook routes by
-- element kind); WBP_<Core>Choice (prev/next arrows calling <Core>_OnPrev / <Core>_OnNext) and WBP_<Core>Slider (Slider
-- "Bar" synced to EditableText "Box" inside the Blueprint; <Core>_OnSliderEnd at the end of a drag, <Core>_OnSliderCommit
-- when the box commits).
C.CHOICE_PKG = "/Game/Mods/" .. C.NAME .. "/WBP_" .. C.NAME .. "Choice"
C.CHOICE_SHORT = "WBP_" .. C.NAME .. "Choice_C"
C.CHOICE_CLASS = C.CHOICE_PKG .. "." .. C.CHOICE_SHORT
C.PREV_FN = C.CHOICE_CLASS .. ":" .. C.NAME .. "_OnPrev"
C.NEXT_FN = C.CHOICE_CLASS .. ":" .. C.NAME .. "_OnNext"
C.SLIDER_PKG = "/Game/Mods/" .. C.NAME .. "/WBP_" .. C.NAME .. "Slider"
C.SLIDER_SHORT = "WBP_" .. C.NAME .. "Slider_C"
C.SLIDER_CLASS = C.SLIDER_PKG .. "." .. C.SLIDER_SHORT
C.SLIDER_END_FN = C.SLIDER_CLASS .. ":" .. C.NAME .. "_OnSliderEnd"
C.SLIDER_COMMIT_FN = C.SLIDER_CLASS .. ":" .. C.NAME .. "_OnSliderCommit"
-- Mod Manager v2 story 4 (core 0.25.0): WBP_<Core>Textbox (SizeBox "Frame" -> Border "Background" -> EditableText
-- "Box"); <Core>_OnTextboxChanged on every change of the box's text, <Core>_OnTextboxCommit on Enter or focus lost.
C.TEXTBOX_PKG = "/Game/Mods/" .. C.NAME .. "/WBP_" .. C.NAME .. "Textbox"
C.TEXTBOX_SHORT = "WBP_" .. C.NAME .. "Textbox_C"
C.TEXTBOX_CLASS = C.TEXTBOX_PKG .. "." .. C.TEXTBOX_SHORT
C.TEXTBOX_CHANGED_FN = C.TEXTBOX_CLASS .. ":" .. C.NAME .. "_OnTextboxChanged"
C.TEXTBOX_COMMIT_FN = C.TEXTBOX_CLASS .. ":" .. C.NAME .. "_OnTextboxCommit"
-- Core story 55 (core 0.36.0): WBP_<Core>Tab, one tab of a tab bar (SizeBox "Box" -> Button "Btn" -> Overlay ->
-- [Border "Plate" -> [TextBlock "Label", TextBlock "Badge"], Image "Underline"]); its Btn.OnClicked calls
-- <Core>_OnTabClicked and OnHovered / OnUnhovered set Hovered and call <Core>_OnTabHover. The window's backdrop click
-- (WBP_<Core>Screen's OnMouseButtonDown, outside the card) calls <Core>_OnBackdrop. The key-hint glyphs are textures in
-- Glyphs/T_<name>.
C.TAB_PKG = "/Game/Mods/" .. C.NAME .. "/WBP_" .. C.NAME .. "Tab"
C.TAB_SHORT = "WBP_" .. C.NAME .. "Tab_C"
C.TAB_CLASS = C.TAB_PKG .. "." .. C.TAB_SHORT
C.TAB_CLICK_FN = C.TAB_CLASS .. ":" .. C.NAME .. "_OnTabClicked"
C.TAB_HOVER_FN = C.TAB_CLASS .. ":" .. C.NAME .. "_OnTabHover"
C.BACKDROP_FN = C.SCREEN_CLASS .. ":" .. C.NAME .. "_OnBackdrop"
C.GLYPH_DIR = "/Game/Mods/" .. C.NAME .. "/Glyphs"
-- Core story 59 (core 0.37.0): WBP_<Core>Notice, the notice bar (SizeBox "Frame" -> Border "Background" -> HorizontalBox
-- "Box" -> [Image "Icon", TextBlock "Text", HorizontalBox "Action"]); and the row's marker column (WBP_<Core>Row's
-- Button "MarkBtn" -> SizeBox -> Image "Dot", beside HBox), whose OnClicked calls <Core>_OnMarker on the row.
C.NOTICE_PKG = "/Game/Mods/" .. C.NAME .. "/WBP_" .. C.NAME .. "Notice"
C.NOTICE_SHORT = "WBP_" .. C.NAME .. "Notice_C"
C.NOTICE_CLASS = C.NOTICE_PKG .. "." .. C.NOTICE_SHORT
C.MARKER_FN = C.ROW_CLASS .. ":" .. C.NAME .. "_OnMarker"
-- UI design system story 9 (CAP-1): the new kinds' widgets (CoreGen). WBP_<Core>Dropdown (SizeBox "Box" -> Button "Btn" ->
-- HorizontalBox "Content" -> [TextBlock "Value", TextBlock "Count", Image "Chevron"]; Btn.OnClicked calls
-- <Core>_OnDropdownClicked; ViewportBox(Frac) its point in viewport units) and WBP_<Core>Option (an open list's option:
-- SizeBox "Box" -> Button "Btn" -> Overlay -> [Image "Band", Image "Bar", Border "Outline", HorizontalBox "Content" ->
-- [Image "TickMark", TextBlock "Label", TextBlock "Count"]]; <Core>_OnOptionClicked), WBP_<Core>FilterLine (Border
-- "Background" -> HorizontalBox "Box" -> [the SHOWING texts, HorizontalBox "Plates" (8 plates and "More"), HorizontalBox
-- "Action" (core's CLEAR button)]), WBP_<Core>Badge (Border "Background" -> TextBlock "Text"), WBP_<Core>Progress (SizeBox
-- "Frame" -> Overlay -> [ProgressBar "Bar", HorizontalBox "Steps" -> 10 Images "Seg0".."Seg9"]), WBP_<Core>Spinner (SizeBox
-- "Frame" -> CircularThrobber "Throbber") and WBP_<Core>Tooltip (the Polar Night tooltip: SizeBox "Frame" -> Border
-- "Background" -> TextBlock "Text").
local function coreClass(name)
    local pkg = "/Game/Mods/" .. C.NAME .. "/WBP_" .. C.NAME .. name
    local short = "WBP_" .. C.NAME .. name .. "_C"
    return pkg, short, pkg .. "." .. short
end
C.DROPDOWN_PKG, C.DROPDOWN_SHORT, C.DROPDOWN_CLASS = coreClass("Dropdown")
C.DROPDOWN_CLICK_FN = C.DROPDOWN_CLASS .. ":" .. C.NAME .. "_OnDropdownClicked"
C.OPTION_PKG, C.OPTION_SHORT, C.OPTION_CLASS = coreClass("Option")
C.OPTION_CLICK_FN = C.OPTION_CLASS .. ":" .. C.NAME .. "_OnOptionClicked"
C.FILTERLINE_PKG, C.FILTERLINE_SHORT, C.FILTERLINE_CLASS = coreClass("FilterLine")
C.BADGE_PKG, C.BADGE_SHORT, C.BADGE_CLASS = coreClass("Badge")
C.PROGRESS_PKG, C.PROGRESS_SHORT, C.PROGRESS_CLASS = coreClass("Progress")
C.SPINNER_PKG, C.SPINNER_SHORT, C.SPINNER_CLASS = coreClass("Spinner")
C.TOOLTIP_PKG, C.TOOLTIP_SHORT, C.TOOLTIP_CLASS = coreClass("Tooltip")
-- Core story 31 (UI-13, core 0.13.0): the game's own menu screens as hosts (game.lua), keyed by host name. The first
-- and only one is the create-server screen, built new on every open from the menu's START GAME; its elements go in its
-- root CanvasPanel (CanvasPanel_21). A later screen is one entry here plus its checks.
C.CREATESERVER_PKG = "/Game/Graphics/MainMenu/CreateServer"
C.CREATESERVER_SHORT = "CreateServer_C"
C.CREATESERVER_CLASS = C.CREATESERVER_PKG .. "." .. C.CREATESERVER_SHORT
-- UI design system story 5 (CAP-6, CAP-8): the host table of a game screen restyled in place (ui/game/look.lua). Core
-- owns which of the game's widgets a theme restyles and their roles; mods name only a theme (game.tabs.create's theme).
-- Every name is a widget of the screen's widget tree (V8.2.3, the screen's cooked tree; each on the workspace's
-- tools/diff-dumps.watch.json, whose widgetTree compare catches a rename); a name missing on an open screen is skipped
-- with one WARN, the rest is styled. Story 7: every key is optional, so a look can be texts, panels and rules only (the
-- title menu, the HUD, the Journal):
--   inner       a nested user widget of the screen (its name) whose own tree holds the names below; each is kept as
--               "<inner>/<name>", like a picker's parts
--   texts       { widget, role }: texts drawn in the theme's type role (any th.type key)
--   panels      Images drawn flat in gameScreen.panel (their material off)
--   rules       Images drawn flat in the divider colour (gameScreen.rule)
-- Create World's own keys (story 5):
--   titleMove   true: the eyebrow and windowTitle texts placed as the standard panel's title block
--   panel       the CONFIGURE panel (its box is the audit's card); background its worn panel Image
--   scroll      the ScrollBox of the panel's rows; body the VerticalBox inside it (the game tab bar's container)
--   footer      the VerticalBox at the panel's bottom (CONFIRM, the presets, the key-hint bar); save the SAVE WORLD
--               PRESET button in it (the scrolling body's visible bottom stays above it)
--   texts       { widget, role }: the screen's own texts outside the rows (eyebrow, title)
--   rows        { row, label, strip, control }: each option row (an Overlay), its title TextBlock (role rowTitle), its
--               worn strip Image (the row's background and focus band) and its control (a MultipleSelectBox_C, whose
--               value TextBlock_55 takes the value role and whose arrows Button_60 / Button the arrow look, or a
--               CheckBox)
--   picker      the MultipleSelectBox_C parts: { value = "TextBlock_55", scale = "ScaleBox_0", arrows = { "Button_60",
--               "Button" } } (the ScaleBox stops scaling the value up, so a value is never drawn larger than its title)
-- UI design system story 8 (CAP-1): the screen's own buttons and text boxes, drawn as core.ui's under a frame theme
-- (the same CoreGen functions draw both), each restored from its archetype (<class>:WidgetTree.<name>):
--   buttons     { button, label, variant = "standard" | "primary" | nil }: a plain UButton (its own image size and
--               padding kept) and its label TextBlock (role button, its colour the button style's foreground): SAVE
--               WORLD PRESET (Create_1), the preset row's UPDATE and DELETE (Create_2, Create_4; on the preset switcher's
--               page 1, styled while hidden) and CONFIRM WORLD SETTINGS (Create_3, primary). Never the outer CONFIRM
--               (Create: its hover handlers colour its label), Back, Button_216, the session name (Button_136 /
--               EditableText_0) or anything outside CreateServer_C
--   boxes       { frame, text, border, hint }: a text box: its frame Button (drawn as the text box's frame; no hover look) and its
--               EditableText (the text box's text, caret and selection colours; hintInk while empty)
-- texts also holds the preset name (TextBlock_34, on page 1) in the value role.
-- UI design system story 37: the screen's first page (Overlay_2, the START GAME page: session type, game mode, map, preset,
-- the CONFIGURE button, the session name box, BACK and CONFIRM) the same way:
--   page      { panel, background, body }: the page's Overlay, its worn panel Image (flat in gameScreen.panel) and the
--             VerticalBox holding its rows (the arrows' accent tick looks at its children, as at the CONFIGURE body's)
--   pageRows  rows as in rows (control nil for the CONFIGURE row, which holds a button, styled below)
-- and, in buttons and boxes, CONFIGURE (Button_216), BACK and CONFIRM (Back, Create) and the session name (Button_136 /
-- EditableText_0). BACK and CONFIRM have hover handlers that recolour their label, so the focus tick puts the label's
-- foreground rule back on each change of their hover state (relabel). CONFIGURE's label lies under its button in the row's
-- Overlay (VM, story 37: a filled face hid it), so that button is drawn as a text box's frame (frame = true).
local function csRow(row, label, strip, control) return { row = row, label = label, strip = strip, control = control } end
local function csChoice(btn, label, control) return { row = btn, label = label, control = control, choice = btn } end
C.CREATESERVER_LOOK = {
    panel = "Overlay_0", background = "Image_264", scroll = "ScrollBox_54", body = "VerticalBox_202", footer = "VerticalBox_1",
    save = "Create_1", titleMove = true,
    texts = { { "NN_ScreenEyebrow", "eyebrow" }, { "TextBlock_74", "windowTitle" }, { "TextBlock_34", "value" } },
    buttons = { { "Create_1", "TextBlock_32" }, { "Create_2", "TextBlock_35" }, { "Create_4", "TextBlock_36" },
        { "Create_3", "TextBlock_12", variant = "primary" }, { "Button_216", "TextBlock_219", frame = true }, { "Back", "TextBlock_1", relabel = true },
        { "Create", "TextBlock", variant = "primary", relabel = true }, byClass = true },
    -- release 15 polish story 10: border names the game's own thin border around each box (V8.3.8: a Border, RoundedBox with an
    -- outline, around the preset box's Button and inside the session name Button_136); under a frame theme core's frame is the
    -- only one, so that Border is drawn as nothing (NoDrawType) and drawn again by the restore
    -- release 15 polish story 11: hint names the TextBlock that shows the box's hint while it is empty (V8.3.8: a sibling of the
    -- frame Button in the Overlay, over the frame's whole width, so its text sat at the frame's edge while the typed text sits
    -- inside the frame); under a frame theme its slot is padded by the typed text's inset (look.lua textInset), and restored
    boxes = { { frame = "Button", text = "EditableText", border = "NNWorldPresetNameField", hint = "NNWorldPresetNameHint" },
        { frame = "Button_136", text = "EditableText_0", border = "NNStartNameField" } },
    -- game-update V8.3.3 story 14: the page is rebuilt (UNNStartGameFrame NNStartSurface holds the panel Border; each choice is
    -- a UNNStartGameChoice button, its own worn strip the button's brush), so a row is the choice button (choice), its title
    -- and its picker; the panel Border has no stable name (Border_2147476556 was ...557 a build before), it is NNStartSurface's content
    page = { panel = "Overlay_2", surface = "NNStartSurface" },
    pageRows = {
        csChoice("NNStartSessionType", "TextBlock_3", "MultipleSelectBox_4"), csChoice("NNStartMode", "TextBlock_72", "MultipleSelectBox_13"),
        csChoice("NNStartMap", "TextBlock_37", "MultipleSelectBox_12"), csChoice("NNStartPreset", "TextBlock_31", "MultipleSelectBox_11"),
        csRow("Button_216", "TextBlock_6", nil, nil),
    },
    rows = {
        csRow("Overlay_28", "TextBlock_8", "Image_23", "MultipleSelectBox_6"), csRow("Overlay_27", "TextBlock_7", "Image_22", "MultipleSelectBox_5"),
        csRow("Overlay_29", "TextBlock_14", "Image_24", "MultipleSelectBox"), csRow("Overlay_30", "TextBlock_9", "Image_25", "MultipleSelectBox_1"),
        csRow("Overlay_32", "TextBlock_11", "Image_27", "MultipleSelectBox_3"), csRow("Overlay_9", "TextBlock_5", "Image", "CheckBox"),
        csRow("Overlay_11", "TextBlock_28", "Image_6", "CheckBox_12"), csRow("Overlay_12", "TextBlock_13", "Image_7", "CheckBox_3"),
        csRow("Overlay_13", "TextBlock_15", "Image_8", "CheckBox_2"), csRow("Overlay_33", "TextBlock_24", "Image_28", "MultipleSelectBox_7"),
        csRow("Overlay", "TextBlock_33", "Image_16", "MultipleSelectBox_14"), csRow("Overlay_14", "TextBlock_4", "Image_9", "CheckBox_1"),
        csRow("Overlay_21", "TextBlock_51", "Image_20", "CheckBox_7"), csRow("Overlay_25", "TextBlock_70", "Image_21", "MultipleSelectBox_15"),
        csRow("Overlay_17", "TextBlock_16", "Image_12", "CheckBox_4"), csRow("Overlay_15", "TextBlock_18", "Image_10", "CheckBox_6"),
        csRow("Overlay_22", "TextBlock_23", "Image_17", "CheckBox_11"), csRow("Overlay_16", "TextBlock_22", "Image_11", "CheckBox_10"),
        csRow("Overlay_18", "TextBlock_17", "Image_13", "CheckBox_5"), csRow("Overlay_19", "TextBlock_19", "Image_14", "CheckBox_9"),
        csRow("Overlay_20", "TextBlock_21", "Image_15", "CheckBox_8"), csRow("Overlay_23", "TextBlock_29", "Image_18", "CheckBox_13"),
        csRow("Overlay_24", "TextBlock_30", "Image_19", "CheckBox_14"), csRow("Overlay_31", "TextBlock_10", "Image_26", "MultipleSelectBox_2"),
        csRow("Overlay_34", "TextBlock_25", "Image_29", "MultipleSelectBox_8"), csRow("Overlay_35", "TextBlock_26", "Image_30", "MultipleSelectBox_9"),
        csRow("Overlay_36", "TextBlock_27", "Image_31", "MultipleSelectBox_10"),
    },
    -- UI design system story 41: the ENEMIES tab's cards (user widgets of these classes anywhere under the screen), each with
    -- its button part: under a frame theme the button's Hovered and Pressed brushes become an outline-only accent frame
    cards = { classes = { "EnemySlot_Button_C", "BatSlot_Button1_C" }, button = "Button_48" },
    picker = { class = "MultipleSelectBox_C", value = "TextBlock_55", scale = "ScaleBox_0", arrows = { "Button_60", "Button" } },
}
-- Core story 62 (feature ui.game.pauseMenu): the pause menu (UI_NuclearPauseMenu_C: Escape or the pad's Start,
-- in the lobby and in a match), the second game screen. The game builds it new on every open
-- (BP_NNFirstPersonPlayerController_C: removes the old one, creates one, AddToViewport(0), UI-only input, keyboard focus on
-- RESUME after a 0.2 s Delay), so every open is a fresh opened. Its elements go in its root CanvasPanel_21; containers
-- worth inserting into: VerticalBox_74 (the CONNECTED PERSONNEL list, filled once in Construct) and Overlay_30 (the empty
-- side panel INVITE FRIENDS fills and clears). It has no look table (restyling its own widgets is the design system's job,
-- story 7). Its own keys stay the game's (OnKeyDown closes on Escape, BackSpace and Start, and handles every key), so:
--   menuless  windows over it open where there is no title-screen menu (the base is the pause menu itself)
--   keys      false: a host that binds keys refuses it (game.tabs.create, a game hint bar), and core's tab-bar and marker
--             keys (LB / RB / Q / E / Y) never act on it
--   resume    the widget (a property of the screen) that gets keyboard focus when the last window over it closes
C.PAUSEMENU_PKG = "/Game/Graphics/MainMenu/UI_NuclearPauseMenu"
C.PAUSEMENU_SHORT = "UI_NuclearPauseMenu_C"
C.PAUSEMENU_CLASS = C.PAUSEMENU_PKG .. "." .. C.PAUSEMENU_SHORT
C.GAME_SCREENS = { createServer = { pkg = C.CREATESERVER_PKG, short = C.CREATESERVER_SHORT, class = C.CREATESERVER_CLASS,
    look = C.CREATESERVER_LOOK },
    pauseMenu = { pkg = C.PAUSEMENU_PKG, short = C.PAUSEMENU_SHORT, class = C.PAUSEMENU_CLASS, menuless = true, keys = false,
        resume = "UI_Button_Master" } }
C.GAME_SCREEN_NAMES = "createServer, pauseMenu" -- the game screens game.watch / game.isOpen take
-- Core story 64 (feature ui.screen.overMatch): screen.open's over also takes "match": a window whose base is the local
-- player controller (the lobby and a match, where no title-screen menu exists). It is not a game screen: game.watch,
-- isOpen, place hosts, game.tabs and hints do not take it.
C.MATCH_OVER = "match"
C.OVER_NAMES = C.GAME_SCREEN_NAMES .. ", " .. C.MATCH_OVER -- the names screen.open's over takes
C.KEYED_SCREEN_NAMES = "createServer"          -- the game screens that take a tab bar or a hint bar (core story 62)
-- Core story 44 (core 0.22.0): screens game.lua watches for core itself, never public hosts (no placement, no
-- game.watch): the Settings overlay (SettingsMenu_draggable_C, the widget the title screen's OPTIONS and the pause menu
-- add to the viewport; its SettingsMenu_C holds the Controls page), for core's input service (input/screen.lua). Keyed
-- like GAME_SCREENS; game.lua polls the union (WATCHED_SCREENS).
C.SETTINGS_PKG = "/Game/Graphics/MainMenu/SettingsMenu_draggable"
C.SETTINGS_SHORT = "SettingsMenu_draggable_C"
C.SETTINGS_CLASS = C.SETTINGS_PKG .. "." .. C.SETTINGS_SHORT
C.CORE_SCREENS = { settings = { pkg = C.SETTINGS_PKG, short = C.SETTINGS_SHORT, class = C.SETTINGS_CLASS } }
C.WATCHED_SCREENS = {}
for k, v in pairs(C.GAME_SCREENS) do C.WATCHED_SCREENS[k] = v end
for k, v in pairs(C.CORE_SCREENS) do C.WATCHED_SCREENS[k] = v end
C.HOST_NAMES = "createServer, hud, journal, menu, pauseMenu, screen" -- the hosts an intent can name (place.lua)
-- UI design system story 7 (CAP-8): the game screens without an owner that the player's Theme setting reaches, each
-- with its host table (the shape above). Fonts and sizes there are the game's (V8.2.3 cooked trees). The game's art (the
-- logo, gradients, crosshairs, progress bars, the Journal's binder, paper, rings and map, the imposter panel) is never in
-- a table. Story 10: the game's own menu buttons (UI_Button_Master_C, a CommonUI button that puts its look back from its
-- style class on every hover) are, under Polar Night only, by their style class (below), never by their hover:
--   buttons     the menu's UI_Button_Master_C widgets by name (strings; Create World's table buttons are tables) and
--               byClass (story 11, CAP-9): every other UI_Button_Master_C found by class anywhere in the screen's tree
--               (core's menu entries, which mods add through core.ui.menu.entry and never name, V8.3's lobby buttons,
--               whatever a patch adds) is styled too; looked at again on a change of the tree (look.lua). Each takes core's CommonUI style class for
--               its game style class's slot (C.MENU_STYLE_SLOTS), and its original class back at the restore
--   menu     the title menu (MainMenu.json, page CanvasPanel_17): its texts, panels and rules (story 7), and (story 10) its
--            eleven buttons: START GAME and JOIN GAME (Primary), OPTIONS, QUIT, CUSTOMIZE, PERKS, BACK, EMOTES and SKINS
--            (Secondary), ONLINE and LAN (Tab), plus core's entries in VerticalBox_104
--   hud      the match HUD (InventoryUI.json): the ammo texts and the drop hints; texts only
--   journal  the Journal's map page (MapWidget.json, the MapWidget inside Journal_C): its headings and meta; texts only
--            (flat panels over a paper binder would look broken)
C.MENU_LOOK = {
    texts = { { "NN_PolarStatus", "eyebrow" }, { "NN_MenuContext", "eyebrow" }, { "NN_MainFooter", "caption" },
        { "NN_ModeHeader", "windowTitle" }, { "NN_ModeSubline", "meta" } },
    panels = { "NN_FieldNavigationBacking" },
    rules = { "NN_MenuDivider" },
    buttons = { "UI_Button_Master", "UI_Button_Master_1", "UI_Button_Master_2", "UI_Button_Master_3", "UI_Button_Master_4",
        "UI_Button_Master_5", "UI_Button_Master_6", "UI_Button_Master_7", "UI_Button_Master_8", "UI_Button_Master_89",
        "UI_Button_Master_104", byClass = true },
}
-- UI design system story 10: the game's CommonUI style classes of its menu buttons (MainMenu.json's Style per instance)
-- -> core's slot that mirrors each. Per slot F core has (CoreGen, /Game/Mods/<Core>/UI/MenuButton/) BP_<Core>MenuStyle_F,
-- its focus variant BP_<Core>MenuStyle_F_Focus (normal = the hover look: CommonUI draws nothing on key focus) and the text
-- styles BP_<Core>MenuText_F_{Normal,Active,Disabled}; core's native <Core>_MenuStyle fills their default objects from
-- the game's BP_NNRemasterMenu<F> and BP_NNRemaster<F>Text<State> (layout, sounds, font) with the theme's colours.
C.MENU_STYLE_SLOTS = { BP_NNRemasterMenuPrimary_C = "Primary", BP_NNRemasterMenuSecondary_C = "Secondary", BP_NNRemasterMenuTab_C = "Tab" }
C.MENU_STYLE_SLOT_NAMES = { "Primary", "Secondary", "Tab" }
C.MENU_TEXT_STATES = { "Normal", "Active", "Disabled" }
C.MENU_STYLE_GAME_DIR = "/Game/Graphics/MainMenu/Styles/Remaster/"
C.MENU_STYLE_DIR = "/Game/Mods/" .. C.NAME .. "/UI/MenuButton/"
local function assetClass(dir, name) return dir .. name, name .. "_C", dir .. name .. "." .. name .. "_C" end
-- core's style class of slot (focus: its focus variant): package, short class name, class path
function C.menuStyleClass(slot, focus) return assetClass(C.MENU_STYLE_DIR, "BP_" .. C.NAME .. "MenuStyle_" .. slot .. (focus and "_Focus" or "")) end
function C.menuTextClass(slot, state) return assetClass(C.MENU_STYLE_DIR, "BP_" .. C.NAME .. "MenuText_" .. slot .. "_" .. state) end
-- the game's classes the slot mirrors (package, short class name, class path)
function C.gameMenuStyleClass(slot) return assetClass(C.MENU_STYLE_GAME_DIR, "BP_NNRemasterMenu" .. slot) end
function C.gameMenuTextClass(slot, state) return assetClass(C.MENU_STYLE_GAME_DIR, "BP_NNRemaster" .. slot .. "Text" .. state) end
-- The slot of a style class's short name (the game's or core's own) and whether it is core's: slot, ours, focus.
function C.menuSlotOf(short)
    if type(short) ~= "string" then return nil end
    local g = C.MENU_STYLE_SLOTS[short]
    if g then return g, false, false end
    local pre = "^BP_" .. C.NAME:gsub("%p", "%%%0") .. "MenuStyle_"
    local slot, focus = short:match(pre .. "(%a+)_Focus_C$"), true
    if not slot then slot, focus = short:match(pre .. "(%a+)_C$"), false end
    for _, s in ipairs(C.MENU_STYLE_SLOT_NAMES) do if s == slot then return slot, true, focus end end
    return nil
end
C.HUD_LOOK = {
    texts = { { "TextBlock_3", "value" }, { "TextBlock_2", "value" }, { "TextBlock_1", "caption" }, { "TextBlock", "caption" },
        { "TextBlock_0", "caption" } },
}
-- Release 15 polish story 8 (Polar Night only, like every frame look): a text's optional third entry names its paper ink
-- (gameScreen.paper: "ink" titles and values, "quiet" meta lines such as DAY 0): the role's font and size in that colour,
-- because the screen roles are made for dark panels and the Journal's paper is light. TextBlock_9 (AMMO) has none: its heading sits
-- on the dark ammo panel, not on paper, so it keeps the screen role's light ink (VM shot, story 8: paper-ink made it vanish). nativeButtons: buttons the game's own
-- code makes at run time (so no tree name, no archetype), read as properties of the inner user widget; they draw C9.
C.JOURNAL_LOOK = {
    inner = "MapWidget",
    texts = { { "TextBlock_2", "tab", "ink" }, { "TextBlock_3", "tab", "ink" }, { "TextBlock_9", "tab" }, { "TextBlock_91", "tab", "ink" },
        { "TextBlock_41", "tab", "ink" }, { "TextBlock_4", "meta", "quiet" }, { "TextBlock_86", "meta", "quiet" }, { "TextBlock", "meta", "quiet" } },
    nativeButtons = { "FieldMinimapButton" },
}
-- Every game screen with a host table: host -> { class, look }. Core's own state restyles each (ui/game/look.lua).
-- The pause menu (pauseMenu, core story 62) has no table yet (a later story adds one; story 10: with
-- buttons = { "UI_Button_Master", "UI_Button_Master_1", "UI_Button_Master_2", byClass = true }, RESUME, OPTIONS and LEAVE, all
-- Tab; story 11: byClass finds any other UI_Button_Master_C on it, so a patch's new button needs no code change).
C.LOOK_SCREENS = {}
for host, spec in pairs(C.GAME_SCREENS) do
    if spec.look then C.LOOK_SCREENS[host] = { class = spec.class, look = spec.look } end
end
C.LOOK_SCREENS.menu = { class = C.MENU_CLASS, look = C.MENU_LOOK }
C.LOOK_SCREENS.hud = { class = C.HUD_CLASS, look = C.HUD_LOOK }
C.LOOK_SCREENS.journal = { class = C.JOURNAL_CLASS, look = C.JOURNAL_LOOK }
-- Release 15 polish story 2: a screen core only fixes (no host table, so the general restyler still styles it): host -> { class }
-- (look.lua startCore watches it; its fix function is look.lua's FIXES).
C.FIX_SCREENS = { pauseMenu = { class = C.PAUSEMENU_CLASS } }
C.LOOK_SCREEN_NAMES = "createServer, hud, journal, menu" -- the hosts debug.audit takes
function C.lookOf(host)
    local s = type(host) == "string" and rawget(C.LOOK_SCREENS, host) or nil
    return s and s.look or nil
end
-- Story 37: every option row of a look (its rows, then its first page's pageRows), cached per look table.
local ROWS_OF = setmetatable({}, { __mode = "k" })
function C.lookRows(look)
    if type(look) ~= "table" then return {} end
    local all = ROWS_OF[look]
    if not all then
        all = {}
        for _, r in ipairs(look.rows or {}) do all[#all + 1] = r end
        for _, r in ipairs(look.pageRows or {}) do all[#all + 1] = r end
        ROWS_OF[look] = all
    end
    return all
end
-- Hosts with a cursor: buttons, lists and rows go there. createServer has one too (X.checkHost refuses only hud); this
-- text is kept as it was, since it appears in error texts that stay unchanged (story 31: add-only).
C.CURSOR_HOSTS = "journal, menu, screen"

-- An element's host key is "hud", "journal", "menu", or "screen#<window id>" for a window of the screen host: each
-- window is a host of its own (its own canvas, corner stacks and settling), all of kind "screen".
function C.hostKind(host)
    if type(host) == "string" and host:sub(1, 7) == "screen#" then return "screen" end
    return host
end
function C.windowHost(id) return "screen#" .. id end
-- Hosts whose elements default to the game's look (story 21) and that have a cursor; story 31: the game screens too.
function C.gameHost(host) local k = C.hostKind(host) return k == "menu" or k == "screen" or C.gameScreen(k) end
-- Core story 31: whether a host is one of the game's own screens (createServer).
function C.gameScreen(host) return type(host) == "string" and rawget(C.GAME_SCREENS, host) ~= nil end
-- Core story 62: a game screen that opens where no title-screen menu exists (the pause menu); windows over it take it as
-- their base instead of the menu.
function C.menulessScreen(host)
    local s = type(host) == "string" and rawget(C.GAME_SCREENS, host) or nil
    return s ~= nil and s.menuless == true
end
-- Core story 62: whether core's key handling (tab bars, marker rows, hint bars) may act on a game screen; the pause menu's
-- keys stay the game's.
function C.keyedScreen(host)
    local s = type(host) == "string" and rawget(C.GAME_SCREENS, host) or nil
    return s ~= nil and s.keys ~= false
end

-- Story 21: the windows of the screen host in this Lua state (screen.lua fills them; place.lua reads them to validate
-- an intent's screen = <window handle>). id -> { id, handle, open, ref (the window widget's weak handle), z, ... }.
C.windows = {}
C.windowOf = setmetatable({}, { __mode = "k" }) -- window handle table -> its record
-- Hosts whose elements are collapsed now (story 21: the menu while its opacity is 0 or another page shows).
C.hostHidden = {}

-- ESlateVisibility
C.VIS = { Visible = 0, Collapsed = 1, Hidden = 2, HitTestInvisible = 3, SelfHitTestInvisible = 4 }
C.VIS_NAME = { [0] = "Visible", [1] = "Collapsed", [2] = "Hidden", [3] = "HitTestInvisible", [4] = "SelfHitTestInvisible" }
function C.drawn(vis) return vis ~= 1 and vis ~= 2 end

-- Set by bind() when connect succeeds (client.lua, before onReady). Until then every public function refuses.
C.bound = false
C.mod = nil      -- the dependent's name as passed to connect{ mod = ... }
C.modTag = nil   -- the same, restricted to tag-safe characters
C.log = nil      -- the dependent's logger (log.new(mod)), shared with core.log
C.ref, C.deref, C.free, C.micros = nil, nil, nil, nil
C.coreCall = nil -- core story 65: the channel call, for the slow-tick report (hud.lua)
C.folder = nil   -- core story 50: the dependent's folder under Mods/ (its { file = ... } images), nil when unknown

-- Counters for tests and diagnostics (stats() in hud and text return copies).
-- overlapScheduled, overlapChecks: story 12's automatic checks scheduled (debug only) and overlap checks run.
C.stats = { uobjectCalls = 0, findAllCalls = 0, attachCreated = 0, attachReused = 0, handlesFreed = 0,
    overlapScheduled = 0, overlapChecks = 0 }

function C.bind(api)
    C.mod = tostring(api.mod)
    C.modTag = (C.mod:gsub("[^%w_%.%-]", "_"))
    C.log = api.log
    C.ref, C.deref, C.free, C.micros = api.ref, api.deref, api.free, api.micros
    C.coreCall = type(api.call) == "function" and api.call or nil
    -- Core story 50: Mods/<folder>, found at connect (net.client findOwn); only a plain folder name is kept.
    local f = api.folder
    C.folder = (type(f) == "string" and #f <= 64 and f:find("^[A-Za-z0-9_%-]+$")) and f or nil
    C.bound = true
end

-- Whether the dependent's logger writes DEBUG lines (core.log.debugEnabled; it can change at any time). Lines that
-- only matter when debugging (the per-attach report) are not even built when it is off.
function C.debugOn() return C.log ~= nil and C.log.debugEnabled == true end

-- Raises a clean error: no position prefix, so the first line is exactly the message.
function C.fail(fmt, ...)
    local ok, msg = pcall(string.format, fmt, ...)
    error(ok and msg or tostring(fmt), 0)
end

-- Off the game thread? The natives know the game thread (after the first engine tick); Lua doesn't. <Core>_Deref of
-- a handle that is in range but never issued is the cheapest call that refuses off the game thread and returns nil on
-- it, touching no UObject.
local PROBE = (1 << 53) - 1
local function offGameThread()
    local deref = _G[C.NAME .. "_Deref"]
    if type(deref) ~= "function" then return false end
    local ok, err = pcall(deref, PROBE)
    return not ok and tostring(err):find("off the game thread", 1, true) ~= nil
end
C.offGameThread = offGameThread

-- The boundary check of every public function: connected, and on the game thread. fn is e.g. "text.create".
function C.enter(fn)
    if not C.bound then C.fail("%s: %s called before connect", C.UI, fn) end
    if offGameThread() then C.fail("%s.%s called off the game thread", C.UI, fn) end
end

-- Describes a value for an error message without echoing much of it.
function C.describe(v)
    local t = type(v)
    if t == "string" then
        local s = v:sub(1, 32):gsub("[^%w%p ]", "?")
        return string.format("'%s'%s", s, #v > 32 and "..." or "")
    end
    if t == "number" then
        if v ~= v then return "NaN" end
        return tostring(v)
    end
    return t
end

-- UI design system story 9: a text field of 1 to max characters (UTF-8 code points). Bounded before it is decoded: more
-- than 4 * max bytes is refused unread; then valid UTF-8, then the count. Control bytes are the caller's. Raises.
function C.charText(v, p, what, max)
    if type(v) ~= "string" then C.fail("%s: %s must be a string of 1 to %d characters, got %s", p, what, max, C.describe(v)) end
    if #v > 4 * max then C.fail("%s: %s must be a string of 1 to %d characters, got %d bytes (at most %d)", p, what, max, #v, 4 * max) end
    local n = utf8.len(v)
    if not n then C.fail("%s: %s is not valid UTF-8", p, what) end
    if n < 1 or n > max then C.fail("%s: %s must be a string of 1 to %d characters, got %d characters", p, what, max, n) end
    return v
end

-- ---- UObject helpers (call only inside the game-thread callback that found the object)
-- Hot-path helpers take their object as an argument instead of capturing it in a closure: a tick allocates as
-- little as possible, because every allocation brings the Lua collector closer to a step inside the tick.
local function isValidOf(o) return o:IsValid() end
function C.valid(o)
    if o == nil or type(o) ~= "userdata" then return false end
    local ok, yes = pcall(isValidOf, o)
    return ok and yes == true
end
-- Core story 46: whether v is a UObject value (UE4SS userdata); unit tests replace it for their table fakes.
function C.isUObject(v) return type(v) == "userdata" end
function C.call0(o, name) return o[name](o) end   -- pcall(C.call0, o, "Fn") calls o:Fn() without a closure
function C.prop(o, name) return o[name] end
function C.found(path)
    if type(path) ~= "string" then return nil end
    local o = StaticFindObject(path)
    return C.valid(o) and o or nil
end
-- Whether o is of the class at path (a subclass counts). The class is a hash hit, never kept.
function C.isA(o, path)
    local cls = C.found(path)
    if not cls then return false end
    local ok, yes = pcall(function() return o:IsA(cls) end)
    return ok and yes == true
end
-- UI design system story 6: whether o is a live object, for an object re-found by path (StaticFindObject keeps returning
-- an object the game destroyed until the next GC, and UE4SS's obj:IsValid() checks only the address). Map service
-- story 17's gate first (a userdata whose UE4SS type() names a UObject wrapper and whose own IsValid() holds: a
-- TrivialObject, a struct or a parameter value never reaches the UFunction), then KismetSystemLibrary:IsValid called as
-- a UFunction, which checks the garbage flag. Its function and class default object are looked up once per Lua state
-- and again when gone. A refusal is false with no log; a raise is false and one WARN. Unit tests replace it.
local UOBJECT_WRAPPERS = {
    UObject = true, AActor = true, UClass = true, UFunction = true, UStruct = true,
    UEnum = true, UWorld = true, UInterface = true, UDataTable = true,
}
local KSL_ISVALID, KSL_CDO = "/Script/Engine.KismetSystemLibrary:IsValid", "/Script/Engine.Default__KismetSystemLibrary"
local ksl = { fn = nil, cdo = nil }
local function typeOf(o) return o:type() end
local function kslIsValid(o)
    if not C.valid(ksl.fn) then ksl.fn = StaticFindObject(KSL_ISVALID) end
    if not C.valid(ksl.cdo) then ksl.cdo = StaticFindObject(KSL_CDO) end
    return ksl.fn(ksl.cdo, o)
end
function C.alive(o)
    if not C.isUObject(o) then return false end
    local okT, t = pcall(typeOf, o)
    if not (okT and type(t) == "string" and UOBJECT_WRAPPERS[t]) then return false end
    if not C.valid(o) then return false end
    local ok, r = pcall(kslIsValid, o)
    if not ok then
        C.warnOnce("alive", "KismetSystemLibrary:IsValid raised for a %s (%s); answered not alive", t, (tostring(r):match("^[^\n]*")))
        return false
    end
    return r == true
end
-- UI design system story 30 (the crash opening MANAGE MODS after the lobby buttons, 2026-11-29: a member read on a freed
-- game widget): the gate before every styling, focus or text call on a game widget drawn on screen. w is attached when
-- it is alive (C.alive) and its parent chain reaches a user widget in the viewport: up through GetParent, and at a widget
-- tree's root (no parent) on to the user widget that owns the tree (root -> its WidgetTree outer -> that tree's outer),
-- but only when that tree's RootWidget is the root itself (same address); at most C.ATTACH_MAX steps. With top (a live
-- user widget: the record's own screen), reaching top is enough, so a screen the game shows some other way than
-- AddToViewport counts too. A widget taken out with RemoveFromParent (no parent, and its outer not a WidgetTree, or a
-- WidgetTree whose RootWidget is another widget: a designer widget keeps its tree as its outer after the removal) or a
-- tree whose user widget left the viewport is not attached. Every read is guarded; a raise is false and one WARN.
-- UFunctions only (GetParent, IsInViewport, GetClass) plus the tree's RootWidget property; GetOuter is UE4SS's.
-- V8.3's dump has no reflected GetCachedWidget, so "has a live Slate widget" is read as "in the viewport's tree".
C.ATTACH_MAX = 64
local function parentRaw(w) return w:GetParent() end
local function outerRaw(o) return o:GetOuter() end
local function inViewportRaw(w) return w:IsInViewport() end
local function classShortRaw(o) return o:GetClass():GetFName():ToString() end
local function sameAddr(a, b) return a:GetAddress() == b:GetAddress() end
local function rootWidgetRaw(tree) return tree.RootWidget end
local function attachedBody(w, top)
    local cur = w
    for _ = 1, C.ATTACH_MAX do
        if top ~= nil then
            local okS, same = pcall(sameAddr, cur, top)
            if okS and same then return true end
        end
        local okP, p = pcall(parentRaw, cur)
        if okP and C.valid(p) then
            cur = p
        else
            -- a top-level widget: in the viewport (no top asked), or a tree's root whose user widget goes on up
            if top == nil then
                local okV, inVp = pcall(inViewportRaw, cur)
                if okV and inVp == true then return true end
            end
            local okT, tree = pcall(outerRaw, cur)
            if not (okT and C.valid(tree)) then return false end
            local okC, cls = pcall(classShortRaw, tree)
            if not (okC and cls == "WidgetTree") then return false end
            local okR, root = pcall(rootWidgetRaw, tree)
            if not (okR and C.valid(root)) then return false end
            local okA, isRoot = pcall(sameAddr, root, cur)
            if not (okA and isRoot) then return false end
            local okU, uw = pcall(outerRaw, tree)
            if not (okU and C.valid(uw)) then return false end
            cur = uw
        end
    end
    return false
end
function C.attached(w, top)
    if not C.alive(w) then return false end
    if top ~= nil and not C.alive(top) then return false end
    local ok, yes = pcall(attachedBody, w, top)
    if not ok then
        C.warnOnce("attached", "the attached check raised (%s); answered not attached", (tostring(yes):match("^[^\n]*")))
        return false
    end
    return yes == true
end
-- w when it is alive and attached (C.attached), else nil: the one gate a game-widget call site goes through.
function C.liveWidget(w, top)
    if C.attached(w, top) then return w end
    return nil
end
function C.pathOf(o) return (o:GetFullName():gsub("^%S+ ", "")) end
-- The widget named name under root (breadth first, at most max widgets looked at), or nil.
function C.namedUnder(root, name, max)
    local queue, head = { root }, 1
    while queue[head] and head <= (max or 256) do
        local w = queue[head]
        head = head + 1
        local okN, n = pcall(function() return w:GetFName():ToString() end)
        if okN and n == name then return w end
        local okC, count = pcall(function() return w:GetChildrenCount() end)
        for i = 0, (okC and tonumber(count) or 0) - 1 do
            local ok, c = pcall(function() return w:GetChildAt(i) end)
            if ok and C.valid(c) then queue[#queue + 1] = c end
        end
    end
    return nil
end
function C.addr(o) return o:GetAddress() end
function C.count() C.stats.uobjectCalls = C.stats.uobjectCalls + 1 end

-- ---- the title menu's button column (game update V8.3 story 6). V8.2.3: the buttons are children of VerticalBox_104.
-- V8.3: the menu's native parent groups them at runtime, VerticalBox_104 > Border > VerticalBox (NN_PlayActions with
-- START GAME, JOIN GAME, CREATE LOBBY; NN_SecondaryActions with CUSTOMIZE, OPTIONS, QUIT) > buttons. One rule for both:
-- a button "in the column" is a child of the column, or of a VerticalBox at most MENU_NEST panels inside it. Every object
-- is checked valid before a method, every call is guarded.
C.MENU_NEST = 2
local function parentOf(w)
    if not C.valid(w) then return nil end
    local ok, p = pcall(C.call0, w, "GetParent")
    return ok and C.valid(p) and p or nil
end
local function shortClassOf(w)
    if not C.valid(w) then return nil end
    local ok, n = pcall(function() return w:GetClass():GetFName():ToString() end)
    return ok and n or nil
end
local function sameObj(a, b)
    if not (C.valid(a) and C.valid(b)) then return false end
    local ok, yes = pcall(function() return a:GetAddress() == b:GetAddress() end)
    return ok and yes == true
end
-- The box that holds button w in column: w's parent when that is the column (V8.2.3) or a VerticalBox whose ancestors
-- reach the column within MENU_NEST steps (V8.3); else nil. Second value: w's parent (for a WARN), or nil.
function C.buttonBox(w, column)
    local p = parentOf(w)
    if not (p and C.valid(column)) then return nil, p end
    if sameObj(p, column) then return p, p end
    if shortClassOf(p) ~= "VerticalBox" then return nil, p end
    local a = p
    for _ = 1, C.MENU_NEST do
        a = parentOf(a)
        if not a then return nil, p end
        if sameObj(a, column) then return p, p end
    end
    return nil, p
end
-- The column's UI_Button_Master_C widgets in display order: its children, and through at most MENU_NEST nested panels
-- (buttons are never entered). An invalid column gives {}.
function C.columnButtons(column)
    local out = {}
    local function walk(w, depth)
        local okN, n = pcall(C.call0, w, "GetChildrenCount")
        n = okN and math.tointeger(tonumber(n)) or 0
        for i = 0, math.min(n, 64) - 1 do
            local okC, c = pcall(function() return w:GetChildAt(i) end)
            if okC and C.valid(c) then
                if shortClassOf(c) == C.GAME_BUTTON_SHORT then out[#out + 1] = c
                elseif depth < C.MENU_NEST then walk(c, depth + 1) end
            end
        end
    end
    if C.valid(column) then walk(column, 0) end
    return out
end
C._parentOf, C._shortClassOf, C._sameObj = parentOf, shortClassOf, sameObj

-- ---- tick profiler (diagnostic; off unless hud._profile(true)). Times named phases of one HUD tick with the
-- microsecond clock. Every probe is `local t = C.pt()` ... `C.pa("phase", t)`; with the profiler off C.pt() returns nil
-- and C.pa does nothing, so the cost when off is two function calls per probe.
C.prof = nil                     -- nil, or { cur = { phase -> us }, calls = { phase -> n } } while a tick runs
C.profOn = false
function C.pt() if C.prof then return C.micros() end end
function C.pa(key, t0)
    local p = C.prof
    if p and t0 then
        local dt = C.micros() - t0
        p.cur[key] = (p.cur[key] or 0) + dt
        p.calls[key] = (p.calls[key] or 0) + 1
        return dt
    end
end

-- Mod Manager story 4: > 0 while core's own click and control dispatch runs (inside a UE4SS script hook). Hooks are not
-- registered then (the poll does it) and core's own asset reads there use the cache only.
C.inDispatch = 0

-- Core story 37: a dependent's callback from a control's hook (checkbox, choice and slider onChange, button onClick),
-- under pcall with C.inDispatch raised, so whatever it does there reads cached assets and classes only and registers no
-- hook (X._inHook honours the flag; a miss is applied or attached on the next UI tick). Lowered in every case (a
-- throw included); returns pcall's ok, err.
function C.callDependent(fn, ...)
    C.inDispatch = C.inDispatch + 1
    local ok, err = pcall(fn, ...)
    C.inDispatch = C.inDispatch - 1
    return ok, err
end

-- Core story 27: fn(el, noClick) run (under pcall) when a click, a drag end or a commit reached one of this mod's elements, so a
-- window's keyboard focus model follows the mouse (focus.lua sets it). noClick (core story 39: a slider box's commit,
-- which Enter makes too): not a click input. nil: nothing.
C.onUse = nil
function C.used(el, noClick)
    local f = C.onUse
    if not f then return end
    local ok, err = pcall(f, el, noClick)
    if not ok then C.warnOnce("focus use", "moving the focus to a clicked element failed: %s", (tostring(err):match("^[^\n]*"))) end
end

-- Core story 39: a click on one of this mod's widgets that isn't an element (the menu entry, a window's BACK): the
-- input mode becomes "mouse" (focus.lua sets C.onClickInput). Never raises.
C.onClickInput = nil
function C.clickInput(id)
    local f = C.onClickInput
    if not f then return end
    local ok, err = pcall(f, id)
    if not ok then C.warnOnce("focus input", "the input mode after a click was not set: %s", (tostring(err):match("^[^\n]*"))) end
end

-- Core story 38: fn(list) run first by every change a dependent makes to a list (its order, a child added, removed,
-- shown or hidden, a row's lock, its reorderable flag, its removal): a drag or a carry in that list is cancelled before
-- the change (reorder.lua sets it). Never raises.
C.onListChange = nil
function C.listChanged(el)
    local f = C.onListChange
    if not f or not el then return end
    local ok, err = pcall(f, el)
    if not ok then C.warnOnce("reorder interrupt", "cancelling a reorder after a list change failed: %s", (tostring(err):match("^[^\n]*"))) end
end

-- One log line per key for the life of this Lua state.
local warned = {}
function C.warnOnce(key, fmt, ...)
    if warned[key] then return end
    warned[key] = true
    if C.log then C.log.warn(fmt, ...) end
end
function C.forgetWarning(key) warned[key] = nil end

-- UI design system story 25: bound actions. A button, checkbox or row made with a target (a string of 1-128 bytes or an
-- integer) and an optional check(target) -> boolean hands the target to its handler, and a click on a target that no
-- longer passes the check is refused with one WARN. The target is the dependent's data: bounded, never a path or code.
C.TARGET_MAX = 128
local LOG_TARGET_MAX = 64
-- Validates opts.target and opts.check (raises). hasHandler: the element has the handler the target goes to (a row
-- needs onReset). Returns target, check (nil, nil without a target).
function C.validBinding(opts, pre, hasHandler)
    local target, check = opts.target, opts.check
    if target == nil then
        if check ~= nil then C.fail("%s: check needs a target", pre) end
        return nil, nil
    end
    local t = type(target)
    if t == "string" then
        if #target < 1 or #target > C.TARGET_MAX then
            C.fail("%s: target must be a string of 1 to %d bytes or an integer, got a string of %d bytes", pre, C.TARGET_MAX, #target)
        end
    elseif t == "number" then
        if math.type(target) ~= "integer" then C.fail("%s: target must be a string of 1 to %d bytes or an integer, got %s", pre, C.TARGET_MAX, C.describe(target)) end
    else
        C.fail("%s: target must be a string of 1 to %d bytes or an integer, got %s", pre, C.TARGET_MAX, C.describe(target))
    end
    if check ~= nil and type(check) ~= "function" then C.fail("%s: check must be a function or nil, got %s", pre, C.describe(check)) end
    if not hasHandler then C.fail("%s: target needs the handler it is passed to (onReset on a row)", pre) end
    return target, check
end

local function logText(s, max)
    s = tostring(s):gsub("[^%w%p ]", "?")
    if #s > max then s = s:sub(1, max) .. "..." end
    return s
end

-- The click gate of a bound element (el.target set): false, after one WARN, when check(target) is false, throws or
-- returns a non-boolean; true otherwise (also without a target or a check). Never raises.
function C.bindingGate(el)
    if el.target == nil or el.check == nil then return true end
    local target = el.target
    local ok, res = C.callDependent(el.check, target)
    local reason
    if el.removed or el.target ~= target then reason = "the element changed while its check ran" -- the handler never runs on it
    elseif not ok then reason = "check raised: " .. logText((tostring(res):match("^[^\n]*")), 160)
    elseif type(res) ~= "boolean" then reason = "check raised: returned " .. type(res) .. ", not a boolean"
    elseif not res then reason = "target is gone" end
    if not reason then return true end
    if C.log then
        C.log.warn("%s '%s': action refused for target '%s' (%s)", tostring(el.kind), tostring(el.id), logText(el.target, LOG_TARGET_MAX), reason)
    end
    return false
end

-- ---- element registry (filled by text.lua, panel.lua, button.lua; read by place.lua)
-- An element is a plain table: kind ("text", "panel", "button"), id, place, style, visible, ref/path of its live
-- widget. A panel's children (story 14) have el.panel = the panel element and el.place = { inPanel = true } (no host:
-- every per-host loop skips them; their panel attaches and places them).
C.els = {}                                  -- id -> element (removed ones are dropped); ids are unique across kinds
C.order = {}                                -- elements in creation order (for corner stacking)
C.handleOf = setmetatable({}, { __mode = "k" })  -- handle table -> element
C.removedHandle = setmetatable({}, { __mode = "k" }) -- handle table -> id, after remove
C.removedKind = setmetatable({}, { __mode = "k" })   -- handle table -> kind, after remove
C.seq = 0

-- The host an element is drawn on: its own, or its container's (story 21: a row in a list holds texts two levels down).
-- el.panel is the element's container: a panel, a list or a row (story 21); containers have el.children.
function C.hostOf(el)
    local n = 0
    while el.panel and n < 4 do el = el.panel; n = n + 1 end
    return el.place.host
end
function C.isContainer(el) return el.children ~= nil end

-- ---- themes (UI design system story 1): which token set an element draws with.
-- Resolution in a window: the player's Theme setting (CAP-8, a window's forcedTheme, read once when it opened), then
-- the element's own style.theme (or its container's: a row in a Polar Night panel is Polar Night), then its window's theme
-- (screen.open's theme), then the default (nightmare). UI design system story 5 (CAP-8, amended 2026-11-25: the setting
-- applies everywhere): on a game screen (createServer) the player setting (not Auto, read when the screen opened), then
-- the element's style.theme, then the screen's owner theme (the theme the mod that created its game tab bar named:
-- C.hostThemes), then the default. Story 7: the same on the title menu, the HUD and the Journal (C.LOOK_SCREENS), which
-- never have an owner: the setting as of the host's open, else style.theme, else the default. Never raises.
local TH = require(BASE .. ".ui.theme")
C.TH = TH
function C.windowOfHost(host)
    if type(host) == "string" and host:sub(1, 7) == "screen#" then return C.windows[host:sub(8)] end
    return nil
end

-- UI design system story 5: a game screen's themes. Each mod's core.ui runs in its own Lua state, so the owner's theme
-- is published in the shared variable <core>.ui.hosttheme.<host> as "<theme> <owner's mod tag>" (theme: a theme name,
-- or "none" when the owner named none), set by the owner's game.tabs.create and cleared by its remove and its unload
-- (ui/game/look.lua). C.ownTheme[host]: the theme this state's own bar named (this state is the owner). C.hostThemes[host]
-- = { forced = <setting or nil>, owner = <theme or nil>, owned = <a bar of this state owns it> }: read when the screen
-- opens (game.lua's opened), so a change applies at the next open, as in windows.
C.HOST_THEME_PREFIX = C.LOWER .. ".ui.hosttheme."
function C.hostThemeKey(host) return C.HOST_THEME_PREFIX .. tostring(host) end
C.ownTheme = {}      -- host -> theme name | false (this state's bar named none); nil: this state owns no bar there
C.hostThemes = {}    -- host -> { forced, owner, owned }
-- The shared value v parsed (pure): theme (a theme name or nil for "none"), owner tag; nil when malformed or empty.
function C.parseHostTheme(v)
    if type(v) ~= "string" or v == "" or #v > 100 then return nil end
    local th, tag = v:match("^([%w_%-]+) ([%w_.%-]+)$")
    if not th then return nil end
    if th == "none" then return false, tag end
    if not TH.themes[th] then return nil end
    return th, tag
end
-- -> theme | false (an owner with no theme) | nil (no owner), owner tag. Never raises.
function C.readHostTheme(host)
    if C.ownTheme[host] ~= nil then return C.ownTheme[host], C.modTag end
    local ok, v = pcall(function() return ModRef:GetSharedVariable(C.hostThemeKey(host)) end)
    if not ok then return nil end
    return C.parseHostTheme(v)
end
-- Read again at a game screen's open (and by a bar's create or remove while it is open). Never raises.
function C.refreshHostTheme(host)
    local owner, tag = C.readHostTheme(host)
    local rec = { forced = C.playerTheme(), owner = owner or nil, owned = C.ownTheme[host] ~= nil, hasOwner = owner ~= nil, tag = tag }
    C.hostThemes[host] = rec
    return rec
end
function C.hostThemeOf(host)
    return C.hostThemes[host] or C.refreshHostTheme(host)
end
-- The theme name a game screen's own pieces draw in (its bar, hint bar, the game's widgets): the setting, else the
-- owner's, else the default.
function C.themeNameOfHost(host)
    local ht = C.hostThemeOf(host)
    return ht.forced or ht.owner or TH.DEFAULT
end
function C.themeOfHost(host) return TH.themes[C.themeNameOfHost(host)] or TH.themes[TH.DEFAULT] end

function C.themeNameOf(el)
    if type(el) ~= "table" then return TH.DEFAULT end
    local okH, host = pcall(C.hostOf, el)
    local rec = okH and C.windowOfHost(host) or nil
    if rec and rec.forcedTheme then return rec.forcedTheme end
    -- story 7: the screens with a host table and no owner (menu, hud, journal; pauseMenu with core story 62) take the
    -- setting as of their open too, over a pinned style.theme
    local game = okH and (C.gameScreen(host) or C.lookOf(host) ~= nil)
    local ht = game and C.hostThemeOf(host) or nil
    if ht then
        -- Design language ticket 54: an element that asked for a shadow takes the setting as it is now, so a live change
        -- adds and removes its shadow (text.lua draws it again); every other element keeps its screen's open.
        local forced = ht.forced
        if el.shadow or (type(el.style) == "table" and el.style.shadow) then forced = C.playerTheme() end
        if forced then return forced end
    end
    local e, n = el, 0
    while e and n < 6 do
        local s = e.style
        if type(s) == "table" and s.theme then return s.theme end
        e = e.panel
        n = n + 1
    end
    if rec and rec.theme then return rec.theme end
    if ht and ht.owner then return ht.owner end
    return TH.DEFAULT
end
function C.themeOf(el)
    if #TH.problems > 0 and not C._themeProblemsLogged then
        C._themeProblemsLogged = true
        for _, p in ipairs(TH.problems) do C.warnOnce("theme:" .. p, "%s", p) end
    end
    return TH.themes[C.themeNameOf(el)] or TH.themes[TH.DEFAULT]
end
-- A window's own theme (its card, backdrop and key-hint bar): the player setting it opened with, else its theme, else
-- the default. nil rec: the default (a game screen's pieces).
function C.themeOfWindow(rec)
    local n = rec and (rec.forcedTheme or rec.theme) or TH.DEFAULT
    return TH.themes[n] or TH.themes[TH.DEFAULT]
end

-- CAP-8: the player's Theme setting, as core's own Lua state publishes it in the shared variable <core>.ui.theme
-- ("auto" | "nightmare" | "polar-night"; main.lua). -> a theme name, or nil for auto. Anything else (a missing variable
-- before core publishes, a bad value) is auto, with one WARN for a bad value. Read at every window open.
C.THEME_KEY = C.LOWER .. ".ui.theme"
function C.playerTheme()
    local ok, v = pcall(function() return ModRef:GetSharedVariable(C.THEME_KEY) end)
    if not ok or v == nil or v == "auto" or v == "" then return nil end
    if type(v) == "string" and TH.themes[v] then return v end
    C.warnOnce("theme setting", "the Theme setting %s is not one of auto, nightmare, polar-night; using auto", C.describe(v))
    return nil
end

-- UI design system story 11 (CAP-8, 2026-11-28: a change applies live): each state polls the setting from its own tickers
-- (the open windows' tick, a game screen's tick) and calls the listeners once per change, with the new setting (a theme
-- name, nil for auto). A listener's fault is caught and logged once; the first poll only records the setting.
C.themeListeners = {}
C._settingSeen = nil
function C.onThemeSetting(fn)
    if type(fn) ~= "function" then error("core.ui: onThemeSetting expects a function, got " .. C.describe(fn), 2) end
    C.themeListeners[#C.themeListeners + 1] = fn
end
function C.pollThemeSetting()
    local now = C.playerTheme()
    local key = now or "auto"
    if C._settingSeen == nil then C._settingSeen = key return false end
    if C._settingSeen == key then return false end
    C._settingSeen = key
    for i, fn in ipairs(C.themeListeners) do
        local ok, err = pcall(fn, now)
        if not ok then C.warnOnce("theme listener " .. i, "applying the Theme setting live failed: %s", (tostring(err):match("^[^\n]*"))) end
    end
    return true
end

local ARTICLE = { text = "a text element", panel = "a panel", button = "a button", list = "a list", row = "a row", image = "an image",
    checkbox = "a checkbox", choice = "a choice", slider = "a slider", -- Mod Manager story 4: the controls
    textbox = "a text box", -- Mod Manager v2 story 4
    tabs = "a tab bar", tab = "a tab", -- core story 55 (tab: one tab of a bar, internal)
    notice = "a notice", -- core story 59
    hintbar = "a hint bar", -- core story 60: a key-hint bar in a game container (internal; hints.lua)
    -- UI design system story 9 (ddoption: one option of a drop-down's open list, internal)
    dropdown = "a drop-down", ddoption = "a drop-down option", filterline = "a filter line", badge = "a badge",
    progress = "a progress bar", spinner = "a spinner",
    gchoice = "a choice" } -- core story 33: a choice with widget = "game" (an internal kind; public functions call it a choice)
C.ARTICLE = ARTICLE
-- Core story 33 (0.15.0): the kind a public function and an error name for an element's kind (internal kinds by the
-- public one they belong to).
local PUBLIC_KIND = { gchoice = "choice" }
function C.publicKind(kind) return PUBLIC_KIND[kind] or kind end
-- Core story 33: the game's picker (MultipleSelectBox_C) a game choice holds, and its two arrow handlers (next, prev).
C.MSB_CLASS = "/Game/Graphics/MainMenu/Components/MultipleSelectBox.MultipleSelectBox_C"
C.MSB_SHORT = "MultipleSelectBox_C"
C.MSB_NEXT_FN = C.MSB_CLASS .. ":BndEvt__MultipleSelectBox_Button_K2Node_ComponentBoundEvent_0_OnButtonClickedEvent__DelegateSignature"
C.MSB_PREV_FN = C.MSB_CLASS .. ":BndEvt__MultipleSelectBox_Button_60_K2Node_ComponentBoundEvent_1_OnButtonClickedEvent__DelegateSignature"
-- Story 21: functions that take a panel also take a list or a row (setStyle, setVisible, remove, isShown).
local CONTAINER = { panel = true, list = true, row = true }

-- The element behind a handle, or a clean error. fn is e.g. "text.set"; kind, when given, is the kind the function
-- takes ("text", "panel", "button", "list", "row", "image"); nil takes any element. "panel" also takes a list or a row.
function C.element(h, fn, kind)
    if type(h) ~= "table" then
        C.fail("%s.%s: expected %s handle, got %s", C.UI, fn, (kind == nil or kind == "text") and "an element" or ARTICLE[kind], C.describe(h))
    end
    local id = C.removedHandle[h]
    if id then C.fail("%s.%s: handle '%s' was removed", C.UI, C.removedKind[h] or "text", id) end
    local el = C.handleOf[h]
    if not el then
        if kind == nil or kind == "text" then C.fail("%s.%s: not an element handle (use the handle that text.create returned)", C.UI, fn) end
        C.fail("%s.%s: not %s handle (use the handle that %s.create returned)", C.UI, fn, ARTICLE[kind], kind)
    end
    -- UI design system story 15: a choice drawn as a drop-down (fromChoice) is a choice to every public function, and
    -- never a drop-down to the dropdown functions.
    local ek = el.fromChoice and "choice" or el.kind
    if kind and ek ~= kind and not (kind == "panel" and CONTAINER[ek]) and not (kind == "choice" and ek == "gchoice") then
        C.fail("%s.%s: not %s handle ('%s' is %s)", C.UI, fn, ARTICLE[kind], el.id, ARTICLE[ek])
    end
    return el
end

return C
