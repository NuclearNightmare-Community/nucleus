-- Feature names for core.has(name) and core.features() (story 18), and the shape of the api table connect hands to
-- onReady, so core's own READY line (main.lua, which builds no api table) lists exactly what a dependent's core.has
-- answers for.
--
-- Names are API paths, generated from the api table by one rule (fromApi): every function directly on the api table
-- (call, ref, ...), every table on it, and inside a table that holds other tables (a namespace, like ui) every
-- table and function, recursively; a table holding only functions (a module, like ui.text) is listed by its own path
-- and its functions are not. Plus HAND: changes inside an existing API that the path can't show ("ui.panel.reorder"
-- style), each added by the story that makes the change, with a changelog entry (README, "Versioning").
-- Constants (keys in capitals, like net.SCOPE) are data, not features: the rule skips them, so they never make a
-- module a namespace; the story that adds one names its feature by hand.
-- The minimum version stays the normal way to depend on a feature; core.has is for features a mod can do without.
local M = {}

M.MAX_NAME = 64 -- longest name core.has looks up; longer names are simply not features

-- Fields of the api table that aren't features: data, the mod's own logger, and the feature calls themselves.
local SKIP = { name = true, version = true, log = true, has = true, features = true }

-- Hand-named features. Add-only: a name, once shipped, stays (story 18: core only ever adds).
M.HAND = {
    -- core story 79: every function of a module the rule lists only by its own path (settings, apply, pause, fs, ui.button, ...),
    -- generated once from the real api table; the unit test (versioning_test.lua) fails on any function path left out here
    "apply.ack", "apply.start", "apply.status", "catalog.download", "catalog.poll", "catalog.refresh", "catalog.stage",
    "catalog.unstage", "clock.micros", "fn.list", "fn.release", "fn.runOriginal", "fs.list", "fs.path", "input.list",
    "input.release", "input.state", "pause.enable", "pause.stage", "pause.status", "pause.switch", "restart.mode",
    "restart.start", "settings.describe", "settings.get", "settings.getAll", "settings.set", "settings.setFor",
    "settings.unwatch", "settings.watch", "ui.button.create", "ui.button.isShown", "ui.button.remove",
    "ui.button.setEnabled", "ui.button.setLabel", "ui.button.setVisible", "ui.button.stats", "ui.debug.device",
    "ui.debug.overlaps", "ui.game.grid.create", "ui.game.grid.remove", "ui.game.grid.setMarker", "ui.game.tabs.askReset",
    "ui.game.tabs.create", "ui.game.tabs.remove", "ui.game.tabs.select", "ui.game.tabs.selected", "ui.game.tabs.setBadge",
    "ui.game.tabs.setKeys", "ui.game.worldTabs.askReset", "ui.game.worldTabs.create", "ui.game.worldTabs.remove",
    "ui.game.worldTabs.select", "ui.game.worldTabs.selected", "ui.game.worldTabs.setBadge", "ui.game.worldTabs.setKeys",
    "ui.game.worldTabs.setMarker", "ui.game.worldTabs.stats", "ui.hints.create", "ui.hints.remove", "ui.hints.set",
    "ui.hud.find", "ui.hud.isVisible", "ui.hud.stats", "ui.hud.unwatch", "ui.hud.watch", "ui.journal.find",
    "ui.journal.isOpen", "ui.journal.stats", "ui.journal.unwatch", "ui.journal.watch", "ui.list.create",
    "ui.list.isShown", "ui.list.remove", "ui.list.setStyle", "ui.list.setVisible", "ui.menu.entry", "ui.menu.isOpen",
    "ui.menu.removeEntry", "ui.menu.unwatch", "ui.menu.watch", "ui.notice.create", "ui.notice.isShown",
    "ui.notice.remove", "ui.notice.set", "ui.notice.setVisible", "ui.panel.create", "ui.panel.isShown", "ui.panel.move",
    "ui.panel.order", "ui.panel.remove", "ui.panel.setOrder", "ui.panel.setStyle", "ui.panel.setVisible", "ui.row.create",
    "ui.row.isShown", "ui.row.remove", "ui.row.resetFocused", "ui.row.setLabelAlign", "ui.row.setMarker",
    "ui.row.setStyle", "ui.row.setVisible", "ui.screen.close", "ui.screen.isOpen", "ui.screen.open", "ui.screen.top",
    "ui.screen.unwatch", "ui.screen.watch", "ui.tabs.create", "ui.tabs.remove", "ui.tabs.select", "ui.tabs.selected",
    "ui.tabs.setBadge", "ui.tabs.setDisabled", "ui.tabs.setKeys", "ui.text.create", "ui.text.isShown", "ui.text.remove",
    "ui.text.set", "ui.text.setStyle", "ui.text.setVisible", "ui.text.stats", "ui.text.tagOf", "ui.theme.get",
    "ui.theme.names",
    "map.join", -- map mods v1 story 3 (0.55.0): the join check for map-mod lobbies (the host lists the running map mod in core.net.hostMods; a client with another version or without the map is taken to the menu with a message)
    "map.title", -- map mods v1 story 6 (0.57.0): a map mod's own name (map.name) on the lobby countdown's title and the touchdown line, replacing the game's "Low Island"
    "map.mods", -- map mods v1 story 2 (0.53.0): installed map mods (mod.json "map" block) listed in Create World's MAP choice, opened with listen
    "map.setup", -- map service (0.5.0): the nucleus.map.setup shared variable, outside the api table (user 2026-11-08)
    "ui.journal.regions", -- story 19 (0.6.0): named Journal regions in core.ui.place (region, inset, near = <region>) and elements("journal")
    "ui.look", -- story 21 (0.7.0): style.look = "game" | "plain" and a text's style.font; buttons, lists and rows on the menu and screen hosts
    -- story 24 (0.8.0): a text's style.overflow; icon, iconSize and dimmed on buttons; and the path of every new
    -- function (ui.image is a module, so the rule lists only "ui.image"; setTooltip is new inside ui.text and ui.button)
    "ui.overflow", "ui.button.icon",
    "ui.image.create", "ui.image.set", "ui.image.setVisible", "ui.image.remove", "ui.image.isShown", "ui.image.setTooltip",
    "ui.text.setTooltip", "ui.button.setTooltip",
    -- Mod Manager story 4 (core story 26, UI-11): the controls, each a module, so every function's path by hand
    "ui.checkbox.create", "ui.checkbox.get", "ui.checkbox.set", "ui.checkbox.setEnabled", "ui.checkbox.setVisible",
    "ui.checkbox.remove", "ui.checkbox.isShown", "ui.checkbox.setTooltip",
    "ui.choice.create", "ui.choice.get", "ui.choice.set", "ui.choice.range", "ui.choice.setEnabled", "ui.choice.setVisible",
    "ui.choice.remove", "ui.choice.isShown", "ui.choice.setTooltip",
    "ui.slider.create", "ui.slider.get", "ui.slider.set", "ui.slider.setDefault", "ui.slider.setEnabled", "ui.slider.setVisible",
    "ui.slider.remove", "ui.slider.isShown", "ui.slider.setTooltip",
    -- core story 22 (0.11.0, Net-1): core.net is a module, so every function's path by hand
    "net.publish", "net.read", "net.watch", "net.unwatch", "net.role",
    -- core story 23 (Net-2): player presence and the netCompat rule, new functions of the core.net module
    "net.presence", "net.watchPresence", "net.compatible", "net.versionsCompatible",
    -- core story 27 (UI-12): a window's content on a hugging card (corner and absolute intents inside it), BACK, keyboard
    -- and gamepad focus with Escape / B closing the top window, and the list and row gap "compact"
    "ui.screen.panel", "ui.screen.focus", "ui.gap.compact",
    -- core story 31 (0.13.0, UI-13): the game screens as hosts; createServer is the first (ui.game itself, a new
    -- module, is listed by the rule; this names the host, so a later screen adds its own name)
    "ui.game.createServer",
    -- core story 62: the pause menu as the second game screen, and a window over it (no title-screen menu there)
    "ui.game.pauseMenu", "ui.screen.overPause",
    -- core story 64: a free-standing window over the HUD in the lobby and in a match (over = "match")
    "ui.screen.overMatch",
    -- core story 32 (0.14.0, UI-14): an intent inside a game container (container, after, before, index, at)
    "ui.place.container",
    -- core story 33 (0.15.0, UI-15): game-style rows (row.create's like, label, help, control; ui.row is a module, so
    -- its new functions by hand) and the game's own picker (choice.create's widget = "game")
    "ui.row.like", "ui.row.setLabel", "ui.row.setHelp", "ui.choice.game",
    -- core story 38 (0.16.0, UI-16): drag to reorder rows in a list (list.create's reorderable and onReorder, row.create's
    -- locked; ui.row is a module, so its new setLocked by hand)
    "ui.list.reorderable", "ui.row.setLocked",
    -- core story 43 (0.18.0, CAP-13): function interception (core.fn is a module, so its entry point by hand)
    "fn.intercept",
    -- core story 48 (0.31.0, CAP-13): the game's enemy tooltip panel as a replacement value (core.fn.enemyTooltip)
    "fn.enemyTooltip",
    -- core story 44 (0.22.0, CAP-14): mod controls in the game's Controls menu (core.input is a module, so its entry
    -- point by hand)
    "input.control",
    -- Mod Manager v2 story 4 (0.25.0): the single-line text box (core.ui.textbox is a module, so every function's path
    -- by hand; the rule lists "ui.textbox" itself)
    "ui.textbox.create", "ui.textbox.set", "ui.textbox.get", "ui.textbox.setEnabled", "ui.textbox.setVisible",
    "ui.textbox.remove", "ui.textbox.isShown", "ui.textbox.setTooltip",
    -- Mod Manager v2 story 9 (0.28.0, UI-18): a list's onFocus and side, a window's actions, a button's selected look
    -- (and button.setSelected: ui.button is a module), a text's style.minWidth and style.align, a vertical panel in a row
    -- (ui.focus, a function on ui, is listed by the rule)
    "ui.list.onFocus", "ui.list.side", "ui.screen.actions", "ui.button.selected", "ui.button.setSelected",
    "ui.text.minWidth", "ui.text.align", "ui.panel.row",
    -- core story 46 (0.29.0): screen.open{ over, returnTo }, a window over a game screen
    "ui.screen.over",
    -- core story 47 (0.30.0): text.create{ wrap = <width> }, a wrapped text of up to 1,024 characters
    "ui.text.wrap",
    -- core story 50 (0.33.0, UI-19, CAP-15): image sources { file = ... } and { cache = ... } (PNG), and image.status
    -- (ui.image is a module, so its new function by hand)
    "ui.image.file", "ui.image.status",
    -- Mod Manager v2 story 12 (0.33.0): core.catalog.icon (core.catalog is a module, so by hand)
    "catalog.icon",
    -- catalogs-by-url story 3 (0.57.0): core.catalog.list, preview, accept and remove (refresh takes an optional id)
    "catalog.list", "catalog.preview", "catalog.accept", "catalog.remove",
    -- catalogs-by-url story 4 (0.57.0): core.catalog.installed and resolve
    "catalog.installed", "catalog.resolve",
    -- catalogs-by-url story 6 (0.57.0): core.catalog.lobbyLookup (the host's mod entries also carry a catalog field)
    "catalog.lobbyLookup",
    -- core story 55 (0.36.0): screen.open{ size } (a fixed card) and { dismiss = "outside" } (a click outside closes);
    -- ui.tabs, ui.hints (modules) and ui.device (a function on ui) are listed by the rule
    "ui.screen.size", "ui.screen.dismiss",
    -- core story 59 (0.37.0): row.create{ marker, onReset } with row.setMarker / row.marker, and tabs.create{ onReset }
    -- with tabs.reset (ui.row and ui.tabs are modules, so by hand); ui.notice (a module) is listed by the rule
    "ui.row.marker", "ui.tabs.reset",
    -- core story 60 (0.38.0, CGS story 21): core.ui.game.tabs (a module inside ui.game, which is now a namespace: the
    -- rule lists ui.game.tabs and ui.game's own functions), its LB/RB/Q/E and focus look on a game screen, a hint bar
    -- in a game container (hints.create's place = { host, container, at }), and enemyTooltip without a STATUS line
    "ui.game.keys", "ui.hints.game", "fn.enemyTooltip.optionalStatus",
    -- lobby sync story 1 (core 0.40.0, Net-3): the host's mod list, new functions of the core.net module (and its
    -- constant net.SCOPE, data the rule skips)
    "net.hostMods", "net.watchHostMods",
    -- CGS story 23 (core 0.41.0): game.tabs.create{ onReset } (X on the screen opens core 59's confirm; its count is what
    -- is drawn) and game.grid.create{ marker } with game.grid.setMarker / game.grid.marker (ui.game.tabs and
    -- ui.game.grid are modules, so by hand)
    "ui.game.tabs.reset", "ui.game.grid.marker",
    -- UI design system story 1: screen.open{ theme } and any element's style.theme (nightmare | Polar Night; look stays its alias)
    "ui.screen.theme", "ui.style.theme",
    -- UI design system story 3: screen.open{ title, eyebrow } (the standard panel), place's area (tabs, banner) and tab (a
    -- named game tab), game.tabs.create's othersTab, ESC / B running a game hint bar's back, and debug.audit (ui.debug
    -- is a module, so by hand)
    "ui.screen.title", "ui.place.area", "ui.place.tab", "ui.game.tabs.othersTab", "ui.hints.gameBack", "ui.debug.audit",
    -- game-update V8.3.3 story 50: hints.create{ back = { gameButton } } on a game screen presses the game's own button
    "ui.hints.gameButton",
    -- core story 65: core.debug.stats (core.debug is a module, so its function's path by hand)
    "debug.stats",
    -- core story 84 (0.58.0): core.world (a module, so every function's path by hand); core.alive is listed by the rule
    "world.get", "world.watch", "world.unwatch",
    -- core story 58 (0.45.0): core.ui.device()'s second value (the pad family; debug.device("gamepad:<family>")) and
    -- Steam's own glyphs for that pad in key-hint bars (Kenney's stay the fallback)
    "ui.device.family", "ui.hints.steamglyphs",
    -- UI design system story 50: screen.open{ helpLine } and hints.create{ helpLine } on a game screen (a row's help shows in
    -- the help line), row.create{ help } on a plain row, row.create{ questionMark }
    "ui.helpLine",
    -- UI design system story 5: game.tabs.create's theme (the screen restyled in place from core's host table, the
    -- player's Theme setting on game screens) and game.grid.create's align and frame
    "ui.game.tabs.theme", "ui.game.grid.align",
    -- UI design system story 8: button.create{ variant = "standard" | "primary" } (every state of a button and a text box
    -- from theme tokens; core restyles Create World's own buttons and preset box under Polar Night)
    "ui.button.variant",
    -- UI design system story 9: the new kinds (each a module: the rule lists ui.dropdown ... ui.confirm themselves, so
    -- every function's path by hand) and every element's tooltip in its theme's tooltip widget (ui.tooltip.themed)
    "ui.dropdown.create", "ui.dropdown.get", "ui.dropdown.set", "ui.dropdown.setOptions", "ui.dropdown.setEnabled",
    "ui.dropdown.setVisible", "ui.dropdown.remove", "ui.dropdown.isShown", "ui.dropdown.isOpen", "ui.dropdown.close",
    "ui.filterline.create", "ui.filterline.set", "ui.filterline.setVisible", "ui.filterline.remove", "ui.filterline.isShown",
    "ui.badge.create", "ui.badge.set", "ui.badge.setVisible", "ui.badge.remove", "ui.badge.isShown",
    "ui.progress.create", "ui.progress.set", "ui.progress.setVisible", "ui.progress.remove", "ui.progress.isShown",
    "ui.spinner.create", "ui.spinner.setVisible", "ui.spinner.remove", "ui.spinner.isShown",
    "ui.confirm.open", "ui.confirm.close", "ui.confirm.isOpen",
    "ui.tooltip.themed",
    -- UI design system story 25 (0.52.0, CAP-3, CAP-9): bound actions (button, checkbox and row.create's target and check:
    -- the handler gets the target, a click on a target that failed its check is refused) and a list's freeze
    -- (list.setFrozen, list.isFrozen, list.create's freezeWhenCovered; ui.list is a module, so by hand)
    "ui.bound", "ui.list.freeze", "ui.list.setFrozen", "ui.list.isFrozen",
    -- game update V8.3.3 story 13: core.ui.game.worldTabs, the game's own World Settings tab bar adopted (ui.game.worldTabs is
    -- a module, listed by the rule; its parts by hand: badges on the game's tab labels, the X reset confirm with its count, Q/E
    -- and LB/RB, an owner theme without a drawn bar)
    "ui.game.worldTabs.badge", "ui.game.worldTabs.marker", "ui.game.worldTabs.reset", "ui.game.worldTabs.keys", "ui.game.worldTabs.theme",
    -- design language ticket 54: style.shadow on a text and an image (a dark shadow, drawn in the Nightmare theme only)
    "ui.text.shadow", "ui.image.shadow",
}

-- The UI part of the api table: path -> { module, function } (client.lua builds api.ui from this).
M.UI = {
    { "hud.find", "hud", "find" }, { "hud.watch", "hud", "watch" }, { "hud.unwatch", "hud", "unwatch" },
    { "hud.isVisible", "hud", "isVisible" }, { "hud.stats", "hud", "stats" },
    -- story 13 (core 0.3.0): the Journal's map page as a host
    { "journal.find", "journal", "find" }, { "journal.watch", "journal", "watch" }, { "journal.unwatch", "journal", "unwatch" },
    { "journal.isOpen", "journal", "isOpen" }, { "journal.stats", "journal", "stats" },
    { "text.create", "text", "create" }, { "text.set", "text", "set" }, { "text.setStyle", "text", "setStyle" },
    { "text.setVisible", "text", "setVisible" }, { "text.remove", "text", "remove" }, { "text.isShown", "text", "isShown" },
    { "text.stats", "text", "stats" }, { "text.tagOf", "text", "tagOf" },
    { "text.setTooltip", "text", "setTooltip" }, -- story 24
    -- story 14 (core 0.3.0): panels, with reordering
    { "panel.create", "panel", "create" }, { "panel.setStyle", "panel", "setStyle" }, { "panel.setVisible", "panel", "setVisible" },
    { "panel.remove", "panel", "remove" }, { "panel.isShown", "panel", "isShown" }, { "panel.order", "panel", "order" },
    { "panel.setOrder", "panel", "setOrder" }, { "panel.move", "panel", "move" },
    -- story 15 (core 0.3.0): buttons with click callbacks (on hosts with a cursor: the Journal)
    { "button.create", "button", "create" }, { "button.setLabel", "button", "setLabel" }, { "button.setEnabled", "button", "setEnabled" },
    { "button.setVisible", "button", "setVisible" }, { "button.remove", "button", "remove" }, { "button.isShown", "button", "isShown" },
    { "button.stats", "button", "stats" },
    { "button.setTooltip", "button", "setTooltip" }, -- story 24
    { "button.setSelected", "button", "setSelected" }, -- Mod Manager v2 story 9 (UI-18)
    -- story 21 (core 0.7.0, Mod Manager story 2): the title-screen menu (host and entry), windows, lists and rows
    { "menu.entry", "entry", "entry" }, { "menu.removeEntry", "entry", "removeEntry" },
    { "menu.isOpen", "menu", "isOpen" }, { "menu.watch", "menu", "watch" }, { "menu.unwatch", "menu", "unwatch" },
    { "screen.open", "screen", "open" }, { "screen.close", "screen", "close" }, { "screen.isOpen", "screen", "isOpen" },
    { "screen.top", "screen", "top" }, { "screen.watch", "screen", "watch" }, { "screen.unwatch", "screen", "unwatch" },
    { "focus", "screen", "focus" }, -- Mod Manager v2 story 9 (UI-18): core.ui.focus
    { "list.create", "list", "create" }, { "list.setStyle", "list", "setStyle" }, { "list.setVisible", "list", "setVisible" },
    { "list.remove", "list", "remove" }, { "list.isShown", "list", "isShown" },
    { "list.setFrozen", "list", "setFrozen" }, { "list.isFrozen", "list", "isFrozen" }, -- UI design system story 25 (0.52.0)
    { "row.create", "row", "create" }, { "row.setStyle", "row", "setStyle" }, { "row.setVisible", "row", "setVisible" },
    { "row.remove", "row", "remove" }, { "row.isShown", "row", "isShown" },
    { "row.setLabel", "row", "setLabel" }, { "row.setHelp", "row", "setHelp" }, -- core story 33 (0.15.0): game-style rows
    { "row.setLocked", "row", "setLocked" }, -- core story 38 (0.16.0): a row that can't be dragged in a reorderable list
    { "row.setLabelAlign", "row", "setLabelAlign" }, -- UI design system story 19 (0.50.0), left out of the table until story 25
    -- story 24 (core 0.8.0, Mod Manager CAP-2): images and icons
    { "image.create", "image", "create" }, { "image.set", "image", "set" }, { "image.setVisible", "image", "setVisible" },
    { "image.remove", "image", "remove" }, { "image.isShown", "image", "isShown" }, { "image.setTooltip", "image", "setTooltip" },
    { "image.status", "image", "status" }, -- core story 50
    -- Mod Manager story 4 (core story 26, UI-11): checkbox, choice and slider-with-number controls
    { "checkbox.create", "checkbox", "create" }, { "checkbox.get", "checkbox", "get" }, { "checkbox.set", "checkbox", "set" },
    { "checkbox.setEnabled", "checkbox", "setEnabled" }, { "checkbox.setVisible", "checkbox", "setVisible" },
    { "checkbox.remove", "checkbox", "remove" }, { "checkbox.isShown", "checkbox", "isShown" }, { "checkbox.setTooltip", "checkbox", "setTooltip" },
    { "choice.create", "choice", "create" }, { "choice.get", "choice", "get" }, { "choice.set", "choice", "set" },
    { "choice.range", "choice", "range" }, { "choice.setEnabled", "choice", "setEnabled" }, { "choice.setVisible", "choice", "setVisible" },
    { "choice.remove", "choice", "remove" }, { "choice.isShown", "choice", "isShown" }, { "choice.setTooltip", "choice", "setTooltip" },
    { "slider.create", "slider", "create" }, { "slider.get", "slider", "get" }, { "slider.set", "slider", "set" },
    { "slider.setDefault", "slider", "setDefault" }, { "slider.setEnabled", "slider", "setEnabled" }, { "slider.setVisible", "slider", "setVisible" },
    { "slider.remove", "slider", "remove" }, { "slider.isShown", "slider", "isShown" }, { "slider.setTooltip", "slider", "setTooltip" },
    -- Mod Manager v2 story 4 (core 0.25.0): the single-line text box
    { "textbox.create", "textbox", "create" }, { "textbox.set", "textbox", "set" }, { "textbox.get", "textbox", "get" },
    { "textbox.setEnabled", "textbox", "setEnabled" }, { "textbox.setVisible", "textbox", "setVisible" },
    { "textbox.remove", "textbox", "remove" }, { "textbox.isShown", "textbox", "isShown" }, { "textbox.setTooltip", "textbox", "setTooltip" },
    -- core story 31 (core 0.13.0, UI-13): the game screens as hosts (createServer)
    { "game.watch", "game", "watch" }, { "game.unwatch", "game", "unwatch" }, { "game.isOpen", "game", "isOpen" },
    -- core story 60 (core 0.38.0): a tab bar over a game screen's own rows
    { "game.tabs.create", "game.tabs", "create" }, { "game.tabs.select", "game.tabs", "select" },
    { "game.tabs.selected", "game.tabs", "selected" }, { "game.tabs.setBadge", "game.tabs", "setBadge" },
    { "game.tabs.setKeys", "game.tabs", "setKeys" }, { "game.tabs.remove", "game.tabs", "remove" },
    -- Custom Game Settings story 22 (core 0.39.0): a game screen's HorizontalBox laid out as rows (ui.game.grid, a
    -- module, is listed by the rule)
    { "game.grid.create", "game.grid", "create" }, { "game.grid.remove", "game.grid", "remove" },
    -- CGS story 23 (core 0.41.0): the grid items' custom-value dots
    { "game.grid.setMarker", "game.grid", "setMarker" }, { "game.grid.marker", "game.grid", "marker" },
    -- core story 55 (core 0.36.0): tab bars, key-hint bars, the last-used device and its test override
    { "tabs.create", "tabs", "create" }, { "tabs.select", "tabs", "select" }, { "tabs.selected", "tabs", "selected" },
    { "tabs.setBadge", "tabs", "setBadge" }, { "tabs.setDisabled", "tabs", "setDisabled" }, { "tabs.setKeys", "tabs", "setKeys" },
    { "tabs.remove", "tabs", "remove" },
    { "hints.create", "hints", "create" }, { "hints.set", "hints", "set" }, { "hints.remove", "hints", "remove" },
    -- core story 59 (core 0.37.0): notice bars, row markers and tab reset
    { "notice.create", "notice", "create" }, { "notice.set", "notice", "set" }, { "notice.setVisible", "notice", "setVisible" },
    { "notice.remove", "notice", "remove" }, { "notice.isShown", "notice", "isShown" },
    { "row.setMarker", "row", "setMarker" }, { "row.marker", "row", "marker" }, { "tabs.reset", "tabs", "reset" },
    -- UI design system story 39 (core 0.56.0): a hint bar's RESET ROW and RESET TAB clicks
    { "row.resetFocused", "row", "resetFocused" }, { "game.tabs.askReset", "game.tabs", "askReset" },
    -- game update V8.3.3 story 13: the game's own World Settings tab bar on Create World, adopted
    { "game.worldTabs.create", "game.worldtabs", "create" }, { "game.worldTabs.select", "game.worldtabs", "select" },
    { "game.worldTabs.selected", "game.worldtabs", "selected" }, { "game.worldTabs.setBadge", "game.worldtabs", "setBadge" }, { "game.worldTabs.setMarker", "game.worldtabs", "setMarker" },
    { "game.worldTabs.setKeys", "game.worldtabs", "setKeys" }, { "game.worldTabs.askReset", "game.worldtabs", "askReset" },
    { "game.worldTabs.remove", "game.worldtabs", "remove" }, { "game.worldTabs.stats", "game.worldtabs", "stats" },
    { "device", "screen", "device" }, { "debug.device", "screen", "debugDevice" },
    { "place", "place", "place" },
    { "elements", "place", "elements" },
    { "debug.overlaps", "debug", "overlaps" }, -- story 12: a diagnostic for testing a mod's UI
    { "debug.audit", "debug", "audit" }, -- UI design system story 3: the UI audit
    -- UI design system story 1: the themes' tokens, read-only (ui.theme is a module: the rule lists "ui.theme")
    { "theme.get", "themes", "get" }, { "theme.names", "themes", "names" },
    -- UI design system story 9: the drop-down, the active-filter line, badges, progress, the spinner, the confirm dialog
    { "dropdown.create", "dropdown", "create" }, { "dropdown.get", "dropdown", "get" }, { "dropdown.set", "dropdown", "set" },
    { "dropdown.setOptions", "dropdown", "setOptions" }, { "dropdown.setEnabled", "dropdown", "setEnabled" },
    { "dropdown.setVisible", "dropdown", "setVisible" }, { "dropdown.remove", "dropdown", "remove" },
    { "dropdown.isShown", "dropdown", "isShown" }, { "dropdown.isOpen", "dropdown", "isOpen" }, { "dropdown.close", "dropdown", "close" },
    { "filterline.create", "filterline", "create" }, { "filterline.set", "filterline", "set" },
    { "filterline.setVisible", "filterline", "setVisible" }, { "filterline.remove", "filterline", "remove" },
    { "filterline.isShown", "filterline", "isShown" },
    { "badge.create", "badge", "create" }, { "badge.set", "badge", "set" }, { "badge.setVisible", "badge", "setVisible" },
    { "badge.remove", "badge", "remove" }, { "badge.isShown", "badge", "isShown" },
    { "progress.create", "progress", "create" }, { "progress.set", "progress", "set" }, { "progress.setVisible", "progress", "setVisible" },
    { "progress.remove", "progress", "remove" }, { "progress.isShown", "progress", "isShown" },
    { "spinner.create", "spinner", "create" }, { "spinner.setVisible", "spinner", "setVisible" },
    { "spinner.remove", "spinner", "remove" }, { "spinner.isShown", "spinner", "isShown" },
    { "confirm.open", "confirm", "open" }, { "confirm.close", "confirm", "close" }, { "confirm.isOpen", "confirm", "isOpen" },
}

-- The rest of the api table (client.lua sets these by hand): name -> "function" | "module".
-- settings: Mod Manager story 5 (core.settings, a module: get, getAll, set, setFor, describe, watch, unwatch).
-- net: core story 22 (core.net, a module: publish, read, watch, unwatch, role; story 23 adds presence, watchPresence,
-- compatible, versionsCompatible; lobby sync story 1 hostMods, watchHostMods and the constant SCOPE).
-- fn: core story 43 (core.fn, a module: intercept, release, runOriginal, list).
-- restart: core story 45 (core.restart, a module: mode, start; Mod Manager story 8's RESTART NOW).
-- input: core story 44 (core.input, a module: control, release, list, state).
-- catalog: Mod Manager v2 story 2 (core.catalog, a module: refresh, download, poll; v2 story 5 adds stage, story 6 unstage,
-- story 12 icon, hand-named "catalog.icon"; catalogs-by-url story 3 list, preview, accept and remove, hand-named too).
-- apply: Mod Manager v2 story 3 (core.apply, a module: status, start, ack).
-- pause: Mod Manager v2 story 11 (core.pause, a module: stage, enable, status).
-- fs: core story 67 (core.fs, a module: list, path).
-- debug: core story 65 (core.debug, a module: stats, hand-named "debug.stats").
-- world: core story 84 (core.world, a module: get, watch, unwatch); alive: core story 84 (core.alive).
M.BASE = { call = "function", ref = "function", deref = "function", free = "function", alive = "function", clock = "module", settings = "module", net = "module", world = "module", fn = "module",
    restart = "module", input = "module", catalog = "module", apply = "module", pause = "module", fs = "module", debug = "module" }

-- Core story 83: a core.ui function refuses extra arguments. A function without `...` can't see them, so it is wrapped
-- here, its own signature the limit; one with `...` checks itself (its messages stay as they are). An explicit nil counts.
-- path is e.g. "button.create"; C is nucleus.ui.common (C.enter: before connect or off the game thread says so first).
function M.exact(path, f, C)
    local info = debug.getinfo(f, "u")
    if info.isvararg then return f end
    local max, names = info.nparams, {}
    for k = 1, max do names[k] = debug.getlocal(f, k) end
    local want = string.format("%d argument%s", max, max == 1 and "" or "s")
    if max > 0 then want = want .. " (" .. table.concat(names, ", ") .. ")" end
    return function(...)
        local n = select("#", ...)
        if n > max then
            C.enter(path)
            C.fail("%s.%s: expected %s, got %d", C.UI, path, want, n)
        end
        return f(...)
    end
end

-- buildUi(U) -> ui table, missing: U maps module names to loaded modules. A function missing from its module is left
-- out (and named in missing), so the generated feature list never claims it. Every function goes through M.exact when U
-- has `common` (client.lua's does; the stubs of declared() don't, and nothing calls those).
function M.buildUi(U)
    local ui, missing = {}, {}
    for _, e in ipairs(M.UI) do
        local path, mod, fn = e[1], e[2], e[3]
        local f = type(U[mod]) == "table" and U[mod][fn] or nil
        if type(f) == "function" then
            local t, last = ui, nil
            for part in path:gmatch("[^.]+") do
                if last then t[last] = t[last] or {}; t = t[last] end
                last = part
            end
            t[last] = U.common and M.exact(path, f, U.common) or f
        else
            missing[#missing + 1] = path
        end
    end
    return ui, missing
end

-- A constant: a capital key whose value isn't a function (a capital-named function is still a feature).
local function isConstant(k, v) return type(v) ~= "function" and type(k) == "string" and k:match("^[A-Z][A-Z0-9_]*$") ~= nil end

local function isModule(t)
    for k, v in pairs(t) do if type(v) == "table" and not isConstant(k, v) then return false end end
    return true
end

local function walk(t, prefix, out)
    for k, v in pairs(t) do
        if type(k) == "string" and not (prefix == "" and SKIP[k]) and not isConstant(k, v) then
            local path = prefix == "" and k or (prefix .. "." .. k)
            if type(v) == "function" then out[#out + 1] = path
            elseif type(v) == "table" then
                out[#out + 1] = path
                if not isModule(v) then walk(v, path, out) end
            end
        end
    end
end

-- fromApi(api) -> sorted list of feature names (the rule above, plus HAND).
function M.fromApi(api)
    local out = {}
    if type(api) == "table" then walk(api, "", out) end
    for _, h in ipairs(M.HAND) do out[#out + 1] = h end
    table.sort(out)
    return out
end

-- declared() -> sorted list: what fromApi gives for a complete api table (every UI function present). main.lua's
-- READY line; the unit test checks it against a real client api.
function M.declared()
    local stub = function() end
    local api = {}
    for k, kind in pairs(M.BASE) do api[k] = kind == "module" and { fn = stub } or stub end
    local U = {}
    for _, e in ipairs(M.UI) do U[e[2]] = U[e[2]] or {}; U[e[2]][e[3]] = stub end
    api.ui = M.buildUi(U)
    return M.fromApi(api)
end

-- set(list) -> name -> true
function M.set(list)
    local s = {}
    for _, n in ipairs(list) do s[n] = true end
    return s
end

return M
