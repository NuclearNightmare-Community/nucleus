-- Unit tests for story 18 (versioning), outside the game: nucleus.semver (minimum-version needs, the caret read as a
-- minimum, the floor), nucleus.features (the feature list and the api shape), nucleus.deprecate, and nucleus.client's
-- connect (need validation, the refusal messages, core.has and core.features on a real api table) with UE4SS's
-- globals stubbed. The in-game proof is run.ps1 -Scenario bad-input (versioning cases) and ui (the deprecated op with
-- two dependents).
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/versioning_test.lua
-- (on this workspace's machine: MiKTeX's texlua.exe, which is Lua 5.3).
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."

local VERSION = { name = "Nucleus", version = "0.6.0", floor = "0.1.0" }
package.preload["nucleus.version"] = function() return VERSION end
table.insert(package.searchers, 2, function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local f = io.open(path, "r")
    if not f then return "\n\tno file " .. path end
    f:close()
    return assert(loadfile(path)), path
end)

-- Captured output (print is what nucleus.log writes through); results go to the real print.
local LINES = {}
local realPrint = print
print = function(s) LINES[#LINES + 1] = (tostring(s):gsub("\n$", "")) end
local function linesMatching(pat)
    local n = 0
    for _, l in ipairs(LINES) do if l:find(pat) then n = n + 1 end end
    return n
end

local pass, fail = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else fail = fail + 1; realPrint("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function eq(got, want, name) ok(got == want, name, "got " .. tostring(got) .. ", want " .. tostring(want)) end

-- ---------------------------------------------------------------- semver
local S = require("nucleus.semver")

-- parseNeed: the accepted forms
for _, c in ipairs({ { ">=0.3.0", 0, 3, 0 }, { "^0.2.0", 0, 2, 0 }, { "0.2.0", 0, 2, 0 }, { ">=1.20.300", 1, 20, 300 }, { ">=0.0.0", 0, 0, 0 },
                     { ">=123456789.0.1", 123456789, 0, 1 } }) do
    local n = S.parseNeed(c[1])
    ok(n and n.major == c[2] and n.minor == c[3] and n.patch == c[4], "parseNeed('" .. c[1] .. "')", n and (n.major .. "." .. n.minor .. "." .. n.patch) or "nil")
end
-- parseNeed: refused, never raising (AC 5's list and more)
local refusedNeeds = { { nil, "got nil" }, { "", "is empty" }, { ">=", "is not a minimum" }, { ">=x", "is not a minimum" }, { ">=1.2", "is not a minimum" },
    { "<0.3.0", "is not a minimum" }, { "~0.3.0", "is not a minimum" }, { string.rep("1", 300), "is 300 bytes, cap 64" }, { 3, "got number" },
    { {}, "got table" }, { true, "got boolean" }, { ">= 0.3.0", "is not a minimum" }, { ">=0.3.0 ", "is not a minimum" }, { " >=0.3.0", "is not a minimum" },
    { ">=0.3", "is not a minimum" }, { ">=0.3.0.1", "is not a minimum" }, { ">=0.3.0-beta", "is not a minimum" }, { ">=-1.0.0", "is not a minimum" },
    { ">=1234567890.0.0", "is not a minimum" }, { "^^0.3.0", "is not a minimum" }, { ">=^0.3.0", "is not a minimum" }, { "=0.3.0", "is not a minimum" },
    { ">0.3.0", "is not a minimum" }, { ">=0.3.x", "is not a minimum" }, { "0.3.0\0", "is not a minimum" }, { "v0.3.0", "is not a minimum" } }
for i, c in ipairs(refusedNeeds) do
    local okP, n, why = pcall(S.parseNeed, c[1])
    ok(okP and n == nil and type(why) == "string" and why:find(c[2], 1, true), "parseNeed refuses case " .. i .. " (" .. tostring(c[1]):sub(1, 20) .. ")", tostring(why))
end
eq(select(2, S.parseNeed(">=" .. string.rep("9", 62))), "is not a minimum version (want '>=X.Y.Z')", "parseNeed: exactly 64 bytes is checked, not capped")
ok(select(2, S.parseNeed(">=" .. string.rep("9", 63))):find("is 65 bytes, cap 64", 1, true), "parseNeed: 65 bytes is over the cap")

-- compare
eq(S.compare("0.4.0", "0.3.9"), 1, "compare: minor beats patch")
eq(S.compare("0.4.0", "0.4.0"), 0, "compare: equal")
eq(S.compare("0.10.0", "0.9.0"), 1, "compare: numeric, not lexical")
eq(S.compare("1.0.0", "0.99.99"), 1, "compare: major first")
eq(S.compare("x", "0.1.0"), nil, "compare: unparsable is nil")

-- AC 1: core 0.4.0 accepts older needs, caret and bare included
for _, need in ipairs({ ">=0.1.0", ">=0.2.0", ">=0.3.0", ">=0.4.0", "^0.2.0", "^0.3.0", "0.2.0", "0.3.0", "^0.4.0" }) do
    ok(S.check("0.4.0", need, "0.1.0") == true, "AC 1: 0.4.0 accepts " .. need)
    ok(S.satisfies("0.4.0", need), "AC 1: satisfies(0.4.0, " .. need .. ")")
end
-- newer cores keep accepting (core only ever adds)
for _, have in ipairs({ "0.4.1", "0.5.0", "0.99.0", "1.0.0", "2.3.4" }) do
    ok(S.check(have, ">=0.2.0", "0.1.0") == true, "a newer core " .. have .. " accepts >=0.2.0")
end
-- AC 2: too old a core
for _, need in ipairs({ ">=0.5.0", "^0.5.0", "0.5.0", ">=0.4.1", ">=1.0.0" }) do
    local r, kind = S.check("0.4.0", need, "0.1.0")
    ok(r == false and kind == "core-too-old", "AC 2: 0.4.0 refuses " .. need .. " as core-too-old", kind)
end
-- AC 3: below the floor (a test build with floor 0.3.0)
do
    local r, kind = S.check("0.4.0", ">=0.2.0", "0.3.0")
    ok(r == false and kind == "mod-too-old", "AC 3: floor 0.3.0 refuses >=0.2.0 as mod-too-old", kind)
    ok(S.check("0.4.0", ">=0.3.0", "0.3.0") == true, "AC 3: the floor itself is served")
    ok(S.check("0.4.0", "^0.2.0", "0.3.0") == false, "AC 3: a caret need below the floor is refused too")
    ok(S.check("0.4.0", ">=0.2.0", nil) == true, "no floor: no floor check")
    ok(S.check("0.4.0", ">=0.2.0", "junk") == true, "an unparsable floor is no floor")
    ok(not S.satisfies("0.4.0", ">=0.2.0", "0.3.0"), "satisfies with a floor")
end
do
    local r, kind = S.check("0.4.0", ">=x", "0.1.0"); ok(r == false and kind == "bad-need", "check: bad need", kind)
    r, kind = S.check(nil, ">=0.1.0", "0.1.0"); ok(r == false and kind == "bad-have", "check: bad have (nil)", kind)
    r, kind = S.check("0.4", ">=0.1.0", "0.1.0"); ok(r == false and kind == "bad-have", "check: bad have (0.4)", kind)
    ok(pcall(S.check, {}, {}, {}), "check never raises")
end
-- parse is unchanged (public since 0.1.0)
ok(S.parse("1.2.3").major == 1 and S.parse(">=1.2.3") == nil and S.parse(5) == nil, "parse: plain X.Y.Z only, as before")

-- ---------------------------------------------------------------- features
local F = require("nucleus.features")
local declared = F.declared()
local want = {
    "alive", -- core story 84 (0.58.0): core.alive
    -- Mod Manager v2 story 3 (0.24.0): core.apply, a module (status, start, ack)
    "apply",
    "call",
    -- Mod Manager v2 story 2 (0.23.0): core.catalog, a module (refresh, download, poll)
    "catalog",
    "catalog.accept", -- catalogs-by-url story 3 (0.57.0): accept, list, preview and remove
    "catalog.icon", -- Mod Manager v2 story 12 (0.33.0)
    "catalog.installed", -- catalogs-by-url story 4 (0.57.0): installed and resolve
    "catalog.list", "catalog.lobbyLookup", "catalog.preview", "catalog.remove", "catalog.resolve",
    "clock",
    -- core story 65: core.debug, a module, and debug.stats by hand
    "debug", "debug.stats", "deref",
    -- core story 43 (0.18.0): core.fn, a module, its entry point hand-named
    "fn", "fn.enemyTooltip",
    "fn.enemyTooltip.optionalStatus", -- core story 60 (0.38.0)
    "fn.intercept", -- fn.enemyTooltip: core story 48 (0.31.0)
    "free",
    "fs", -- core story 67: core.fs, a module, by the rule
    -- core story 44 (0.22.0): core.input, a module, its entry point hand-named
    "input", "input.control",
    "map.join", -- map mods v1 story 3 (0.55.0)
    "map.mods", -- map mods v1 story 2 (0.53.0)
    "map.setup",
    "map.title", -- map mods v1 story 6 (0.57.0)
    -- core story 22 (0.11.0): core.net, a module, its functions hand-named; core story 23 (0.12.0): presence, netCompat
    "net", "net.compatible",
    "net.hostMods", -- lobby sync story 1 (0.40.0): the host's mod list (net.SCOPE, a constant, is not a feature)
    "net.presence", "net.publish", "net.read", "net.role", "net.unwatch", "net.versionsCompatible", "net.watch",
    "net.watchHostMods", -- lobby sync story 1
    "net.watchPresence",
    -- Mod Manager v2 story 11 (0.34.0): core.pause, a module (stage, enable, status)
    "pause",
    "ref",
    -- core story 45 (0.20.0): core.restart, a module (mode, start)
    "restart",
    "settings", "ui",
    -- UI design system story 9: the new kinds (modules: every function hand-named)
    "ui.badge", "ui.badge.create", "ui.badge.isShown", "ui.badge.remove", "ui.badge.set", "ui.badge.setVisible",
    "ui.bound", -- UI design system story 25 (0.52.0): bound actions
    "ui.button", "ui.button.icon",
    "ui.button.selected", "ui.button.setSelected", -- Mod Manager v2 story 9 (0.28.0)
    "ui.button.setTooltip",
    "ui.button.variant", -- UI design system story 8: button.create{ variant }, by hand
    -- Mod Manager story 4 (0.10.0): the controls, every function hand-named
    "ui.checkbox", "ui.checkbox.create", "ui.checkbox.get", "ui.checkbox.isShown", "ui.checkbox.remove", "ui.checkbox.set", "ui.checkbox.setEnabled",
    "ui.checkbox.setTooltip", "ui.checkbox.setVisible",
    "ui.choice", "ui.choice.create", "ui.choice.game", "ui.choice.get", "ui.choice.isShown", "ui.choice.range", "ui.choice.remove", "ui.choice.set", "ui.choice.setEnabled",
    "ui.choice.setTooltip", "ui.choice.setVisible",
    "ui.confirm", "ui.confirm.close", "ui.confirm.isOpen", "ui.confirm.open", -- UI design system story 9
    "ui.debug",
    "ui.debug.audit", -- UI design system story 3 (0.41.0): debug.audit, by hand (ui.debug is a module)
    "ui.device", -- core story 55 (0.36.0): core.ui.device, by the rule
    "ui.device.family", -- core story 58 (0.45.0): device()'s second value, by hand
    "ui.dropdown", "ui.dropdown.close", "ui.dropdown.create", "ui.dropdown.get", "ui.dropdown.isOpen", "ui.dropdown.isShown", -- story 9
    "ui.dropdown.remove", "ui.dropdown.set", "ui.dropdown.setEnabled", "ui.dropdown.setOptions", "ui.dropdown.setVisible",
    "ui.elements",
    "ui.filterline", "ui.filterline.create", "ui.filterline.isShown", "ui.filterline.remove", "ui.filterline.set", -- story 9
    "ui.filterline.setVisible",
    "ui.focus", -- Mod Manager v2 story 9 (0.28.0): core.ui.focus, by the rule
    -- core story 31 (0.13.0): the game screens as hosts (ui.game by the rule, its first host hand-named)
    "ui.game", "ui.game.createServer",
    -- core story 60 (0.38.0): ui.game.tabs (a module) makes ui.game a namespace: its functions and ui.game.tabs by the
    -- rule; ui.game.keys hand-named
    "ui.game.grid", -- CGS story 22 (0.39.0): a module, by the rule
    "ui.game.grid.align", -- UI design system story 5: game.grid.create{ align, frame }
    "ui.game.grid.marker", -- CGS story 23 (0.41.0)
    "ui.game.isOpen", "ui.game.keys",
    "ui.game.pauseMenu", -- core story 62: the pause menu as a game screen, by hand
    "ui.game.tabs",
    "ui.game.tabs.othersTab", -- UI design system story 3: game.tabs.create{ othersTab }
    "ui.game.tabs.reset", -- CGS story 23 (0.41.0)
    "ui.game.tabs.theme", -- UI design system story 5: game.tabs.create{ theme }
    "ui.game.unwatch", "ui.game.watch",
    "ui.game.worldTabs", -- game update V8.3.3 story 13: a module, by the rule
    "ui.game.worldTabs.badge", "ui.game.worldTabs.keys", "ui.game.worldTabs.marker", "ui.game.worldTabs.reset", "ui.game.worldTabs.theme", -- by hand
    "ui.gap.compact",
    "ui.helpLine", -- UI design system story 50
    "ui.hints", -- core story 55: a module, by the rule
    "ui.hints.game", -- core story 60
    "ui.hints.gameBack", -- UI design system story 3: ESC and B run a game hint bar's back
    "ui.hints.gameButton", -- game-update V8.3.3 story 50: back = { gameButton }
    "ui.hints.steamglyphs", -- core story 58: Steam's glyphs for the pad
    "ui.hud",
    "ui.image", "ui.image.create", "ui.image.file", "ui.image.isShown", "ui.image.remove", "ui.image.set", "ui.image.setTooltip", "ui.image.setVisible",
    "ui.image.status", -- core story 50 (0.33.0): ui.image.file, ui.image.status
    "ui.journal", "ui.journal.regions", "ui.list",
    "ui.list.freeze", "ui.list.isFrozen", -- UI design system story 25 (0.52.0)
    -- core story 38 (0.16.0): drag to reorder rows in a list
    "ui.list.onFocus", -- Mod Manager v2 story 9 (0.28.0)
    "ui.list.reorderable",
    "ui.list.setFrozen",
    "ui.list.side", -- Mod Manager v2 story 9
    "ui.look", "ui.menu",
    "ui.notice", -- core story 59 (0.37.0): a module, by the rule
    "ui.overflow", "ui.panel",
    "ui.panel.row", -- Mod Manager v2 story 9
    "ui.place",
    -- core story 32 (0.14.0): game containers
    "ui.place.area", -- UI design system story 3: place = { screen, area = tabs | banner }
    "ui.place.container",
    "ui.place.tab", -- UI design system story 3: place = { host, container, ..., tab } (a named game tab)
    "ui.progress", "ui.progress.create", "ui.progress.isShown", "ui.progress.remove", "ui.progress.set", "ui.progress.setVisible", -- story 9
    "ui.row",
    -- core story 33 (0.15.0): game-style rows and the game's picker (ui.choice.game above)
    "ui.row.like",
    "ui.row.marker", -- core story 59
    "ui.row.setHelp", "ui.row.setLabel",
    "ui.row.setLocked", -- core story 38
    "ui.screen",
    "ui.screen.actions", -- Mod Manager v2 story 9
    "ui.screen.dismiss", -- core story 55
    -- core story 27 (0.12.0): the window card, keys and focus
    "ui.screen.focus",
    "ui.screen.over", -- core story 46
    "ui.screen.overMatch", -- core story 64: a window over the HUD in the lobby and in a match, by hand
    "ui.screen.overPause", -- core story 62: a window over the pause menu, by hand
    "ui.screen.panel",
    "ui.screen.size", -- core story 55
    "ui.screen.theme", -- UI design system story 1 (0.41.0): screen.open{ theme }, by hand
    "ui.screen.title", -- UI design system story 3: screen.open{ title, eyebrow } (the standard panel)
    "ui.slider", "ui.slider.create", "ui.slider.get", "ui.slider.isShown", "ui.slider.remove", "ui.slider.set", "ui.slider.setDefault", "ui.slider.setEnabled",
    "ui.slider.setTooltip", "ui.slider.setVisible",
    "ui.spinner", "ui.spinner.create", "ui.spinner.isShown", "ui.spinner.remove", "ui.spinner.setVisible", -- story 9
    "ui.style.theme", -- UI design system story 1: style.theme on any element, by hand
    "ui.tabs", -- core story 55: a module, by the rule
    "ui.tabs.reset", -- core story 59
    "ui.text",
    "ui.image.shadow", "ui.text.shadow", -- design language ticket 54: style.shadow, by hand
    "ui.text.align", "ui.text.minWidth", -- Mod Manager v2 story 9
    "ui.text.setTooltip",
    "ui.text.wrap", -- core story 47
    -- Mod Manager v2 story 4 (0.25.0): the text box, every function hand-named
    "ui.textbox", "ui.textbox.create", "ui.textbox.get", "ui.textbox.isShown", "ui.textbox.remove", "ui.textbox.set",
    "ui.textbox.setEnabled", "ui.textbox.setTooltip", "ui.textbox.setVisible",
    "ui.theme", -- UI design system story 1: core.ui.theme (get, names), a module, by the rule
    "ui.tooltip.themed", -- UI design system story 9: every element's tooltip in its theme's widget
    "world", "world.get", "world.unwatch", "world.watch" } -- core story 84 (0.58.0): core.world, a module, by hand
-- core story 79: the functions of the modules the rule lists only by their path, hand-named (the unit test below checks the list against the api table)
for n in ([[apply.ack apply.start apply.status catalog.download catalog.poll catalog.refresh catalog.stage catalog.unstage clock.micros fn.list fn.release fn.runOriginal fs.list fs.path input.list input.release input.state pause.enable pause.stage pause.status pause.switch restart.mode restart.start settings.describe settings.get settings.getAll settings.set settings.setFor settings.unwatch settings.watch ui.button.create ui.button.isShown ui.button.remove ui.button.setEnabled ui.button.setLabel ui.button.setVisible ui.button.stats ui.debug.device ui.debug.overlaps ui.game.grid.create ui.game.grid.remove ui.game.grid.setMarker ui.game.tabs.askReset ui.game.tabs.create ui.game.tabs.remove ui.game.tabs.select ui.game.tabs.selected ui.game.tabs.setBadge ui.game.tabs.setKeys ui.game.worldTabs.askReset ui.game.worldTabs.create ui.game.worldTabs.remove ui.game.worldTabs.select ui.game.worldTabs.selected ui.game.worldTabs.setBadge ui.game.worldTabs.setKeys ui.game.worldTabs.setMarker ui.game.worldTabs.stats ui.hints.create ui.hints.remove ui.hints.set ui.hud.find ui.hud.isVisible ui.hud.stats ui.hud.unwatch ui.hud.watch ui.journal.find ui.journal.isOpen ui.journal.stats ui.journal.unwatch ui.journal.watch ui.list.create ui.list.isShown ui.list.remove ui.list.setStyle ui.list.setVisible ui.menu.entry ui.menu.isOpen ui.menu.removeEntry ui.menu.unwatch ui.menu.watch ui.notice.create ui.notice.isShown ui.notice.remove ui.notice.set ui.notice.setVisible ui.panel.create ui.panel.isShown ui.panel.move ui.panel.order ui.panel.remove ui.panel.setOrder ui.panel.setStyle ui.panel.setVisible ui.row.create ui.row.isShown ui.row.remove ui.row.resetFocused ui.row.setLabelAlign ui.row.setMarker ui.row.setStyle ui.row.setVisible ui.screen.close ui.screen.isOpen ui.screen.open ui.screen.top ui.screen.unwatch ui.screen.watch ui.tabs.create ui.tabs.remove ui.tabs.select ui.tabs.selected ui.tabs.setBadge ui.tabs.setDisabled ui.tabs.setKeys ui.text.create ui.text.isShown ui.text.remove ui.text.set ui.text.setStyle ui.text.setVisible ui.text.stats ui.text.tagOf ui.theme.get ui.theme.names]]):gmatch("%S+") do want[#want + 1] = n end
table.sort(want)
eq(table.concat(declared, ","), table.concat(want, ","), "declared(): the 0.45.0 feature list (UI design system story 25's ui.bound, ui.list.freeze, ui.list.isFrozen and ui.list.setFrozen hand-named; UI design system story 9's new kinds and ui.tooltip.themed hand-named; UI design system story 8's ui.button.variant hand-named; UI design system story 5's ui.game.tabs.theme and ui.game.grid.align hand-named; story 58's ui.device.family and ui.hints.steamglyphs hand-named; UI design system story 3's ui.screen.title, ui.place.area, ui.place.tab, ui.game.tabs.othersTab, ui.hints.gameBack and ui.debug.audit hand-named; UI design system story 1's ui.screen.theme and ui.style.theme hand-named and ui.theme by the rule; CGS story 23's ui.game.tabs.reset and ui.game.grid.marker hand-named; lobby sync story 1's net.hostMods and net.watchHostMods hand-named; CGS story 22's ui.game.grid by the rule; story 60's ui.game.keys, ui.hints.game and fn.enemyTooltip.optionalStatus, ui.game.tabs and ui.game's functions by the rule; story 59's ui.row.marker and ui.tabs.reset, map.setup, ui.journal.regions, ui.look, story 24's, story 50's, story 4's, story 22's, story 23's, story 27's, story 31's, story 32's, story 33's, story 38's, story 43's, story 44's, story 46's, story 47's, story 48's, story 55's, v2 story 4's, v2 story 9's and v2 story 12's names hand-named; settings, net, fn, restart, input, catalog, apply, pause, ui.focus, ui.device, ui.tabs, ui.hints), sorted")
-- UI design system story 1: a core before it answers false for ui.theme, ui.screen.theme and ui.style.theme; this one true.
do
    local new = { ["ui.theme"] = true, ["ui.screen.theme"] = true, ["ui.style.theme"] = true }
    local old = {}
    for _, n in ipairs(want) do if not new[n] then old[#old + 1] = n end end
    local o, d = F.set(old), F.set(declared)
    for n in pairs(new) do ok(o[n] == nil and d[n] == true, "0.41.0 themes: core.has('" .. n .. "') is true, an older core's false") end
end
-- CGS story 23: a 0.40.0 core's list answers false for ui.game.tabs.reset and ui.game.grid.marker; this one true.
do
    local new = { ["ui.game.tabs.reset"] = true, ["ui.game.grid.marker"] = true }
    local old = {}
    for _, n in ipairs(want) do if not new[n] then old[#old + 1] = n end end
    local o, d = F.set(old), F.set(declared)
    for n in pairs(new) do ok(o[n] == nil and d[n] == true, "0.41.0: core.has('" .. n .. "') is true, a 0.40.0 core's false") end
end
-- Lobby sync story 1: a 0.39.0 core's list answers false for net.hostMods and net.watchHostMods; this one true. The
-- constant net.SCOPE is data: never a feature, and it leaves core.net a module.
do
    local new = { ["net.hostMods"] = true, ["net.watchHostMods"] = true }
    local old = {}
    for _, n in ipairs(want) do if not new[n] then old[#old + 1] = n end end
    local o, d = F.set(old), F.set(declared)
    for n in pairs(new) do ok(o[n] == nil and d[n] == true, "0.40.0: core.has('" .. n .. "') is true, a 0.39.0 core's false") end
    local got = F.set(F.fromApi({ net = { hostMods = function() end, SCOPE = { BOTH = "both" } } }))
    ok(got["net"] == true and got["net.SCOPE"] == nil and got["net.SCOPE.BOTH"] == nil,
        "a constant (net.SCOPE) is not a feature and keeps net a module")
end
-- CGS story 22: a 0.38.0 core's list answers false for ui.game.grid; this one true.
do
    local old = {}
    for _, n in ipairs(want) do if n ~= "ui.game.grid" then old[#old + 1] = n end end
    local o, d = F.set(old), F.set(declared)
    ok(o["ui.game.grid"] == nil and d["ui.game.grid"] == true, "0.39.0: core.has('ui.game.grid') is true, a 0.38.0 core's false")
end
-- Core story 60: a 0.37.0 core's list answers false for its four names; this one true.
do
    local new = { ["ui.game.tabs"] = true, ["ui.game.keys"] = true, ["ui.hints.game"] = true, ["fn.enemyTooltip.optionalStatus"] = true }
    local old = {}
    for _, n in ipairs(want) do if not new[n] then old[#old + 1] = n end end
    local o, d = F.set(old), F.set(declared)
    for n in pairs(new) do ok(o[n] == nil and d[n] == true, "0.38.0: core.has('" .. n .. "') is true, a 0.37.0 core's false") end
end
-- Core story 59: a 0.36.0 core's list answers false for its three names; this one true.
do
    local new = { ["ui.notice"] = true, ["ui.row.marker"] = true, ["ui.tabs.reset"] = true }
    local old = {}
    for _, n in ipairs(want) do if not new[n] then old[#old + 1] = n end end
    local o, d = F.set(old), F.set(declared)
    for n in pairs(new) do ok(o[n] == nil and d[n] == true, "0.37.0: core.has('" .. n .. "') is true, a 0.36.0 core's false") end
end
-- Core story 55: a 0.35.0 core's list answers false for its five names; this one true.
do
    local new = { ["ui.screen.size"] = true, ["ui.screen.dismiss"] = true, ["ui.tabs"] = true, ["ui.hints"] = true, ["ui.device"] = true }
    local old = {}
    for _, n in ipairs(want) do if not new[n] then old[#old + 1] = n end end
    local o, d = F.set(old), F.set(declared)
    for n in pairs(new) do ok(o[n] == nil and d[n] == true, "0.36.0: core.has('" .. n .. "') is true, a 0.35.0 core's false") end
end
-- Mod Manager v2 story 11: a 0.33.0 core's list answers false for pause; this one true.
do
    local old = {}
    for _, n in ipairs(want) do if n ~= "pause" then old[#old + 1] = n end end
    ok(F.set(old)["pause"] == nil and F.set(declared)["pause"] == true, "0.34.0: pause is a feature, a 0.33.0 core's list has none")
end
-- Mod Manager v2 story 12: a 0.32.0 core's list answers false for catalog.icon; this one true.
do
    local old = {}
    for _, n in ipairs(want) do if n ~= "catalog.icon" then old[#old + 1] = n end end
    ok(F.set(old)["catalog.icon"] == nil and F.set(declared)["catalog.icon"] == true, "0.33.0: core.has('catalog.icon') is true, a 0.32.0 core's false")
end
-- Core story 50: a 0.32.0 core's list answers false for ui.image.file and ui.image.status; this one true.
do
    local old = {}
    for _, n in ipairs(want) do if n ~= "ui.image.file" and n ~= "ui.image.status" then old[#old + 1] = n end end
    local o, d = F.set(old), F.set(declared)
    ok(o["ui.image.file"] == nil and o["ui.image.status"] == nil and d["ui.image.file"] == true and d["ui.image.status"] == true, "0.33.0: core.has('ui.image.file') and core.has('ui.image.status') are true, a 0.32.0 core's false")
end
-- Core story 48: a 0.30.0 core's list answers false for fn.enemyTooltip; this one true.
do
    local old = {}
    for _, n in ipairs(want) do if n ~= "fn.enemyTooltip" then old[#old + 1] = n end end
    ok(F.set(old)["fn.enemyTooltip"] == nil and F.set(declared)["fn.enemyTooltip"] == true, "0.31.0: core.has('fn.enemyTooltip') is true, a 0.30.0 core's false")
end
-- Core story 47: a 0.29.0 core's list answers false for ui.text.wrap; this one true.
do
    local old = {}
    for _, n in ipairs(want) do if n ~= "ui.text.wrap" then old[#old + 1] = n end end
    ok(F.set(old)["ui.text.wrap"] == nil and F.set(declared)["ui.text.wrap"] == true, "0.30.0: core.has('ui.text.wrap') is true, a 0.29.0 core's false")
end
-- Core story 46: a 0.28.0 core's list answers false for ui.screen.over; this one true.
do
    local old = {}
    for _, n in ipairs(want) do if n ~= "ui.screen.over" then old[#old + 1] = n end end
    ok(F.set(old)["ui.screen.over"] == nil and F.set(declared)["ui.screen.over"] == true, "0.29.0: core.has('ui.screen.over') is true, a 0.28.0 core's false")
end
-- Mod Manager v2 story 9 (UI-18): a 0.27.x core's list answers false for the new names; this one true.
do
    local new = { ["ui.focus"] = true, ["ui.list.onFocus"] = true, ["ui.list.side"] = true, ["ui.screen.actions"] = true,
        ["ui.button.selected"] = true, ["ui.button.setSelected"] = true, ["ui.text.minWidth"] = true, ["ui.text.align"] = true,
        ["ui.panel.row"] = true }
    local old = {}
    for _, n in ipairs(want) do if not new[n] then old[#old + 1] = n end end
    for n in pairs(new) do
        ok(F.set(old)[n] == nil and F.set(declared)[n] == true, "0.28.0: core.has('" .. n .. "') is true, a 0.27.x core's false")
    end
end
-- Mod Manager v2 story 4: a 0.24.x core's list answers false for ui.textbox and its functions; this one true.
do
    local old = {}
    for _, n in ipairs(want) do if not n:find("^ui%.textbox") then old[#old + 1] = n end end
    ok(F.set(old)["ui.textbox.create"] == nil and F.set(declared)["ui.textbox"] == true and F.set(declared)["ui.textbox.create"] == true,
        "0.25.0: ui.textbox and ui.textbox.create are features, a 0.24.x core's list has neither")
end
-- Mod Manager v2 story 3: a 0.23.x core's list answers false for apply; this one true.
do
    local old = {}
    for _, n in ipairs(want) do if n ~= "apply" then old[#old + 1] = n end end
    ok(F.set(old)["apply"] == nil and F.set(declared)["apply"] == true, "0.24.0: apply is a feature, a 0.23.x core's list has none")
end
-- Mod Manager v2 story 2: a 0.22.x core's list answers false for catalog; this one true.
do
    local old = {}
    for _, n in ipairs(want) do if n ~= "catalog" then old[#old + 1] = n end end
    ok(F.set(old)["catalog"] == nil and F.set(declared)["catalog"] == true, "0.23.0: catalog is a feature, a 0.22.x core's list has none")
end
-- Core story 44: a 0.21.x core's list answers false for input and input.control; this one true.
do
    local old = {}
    for _, n in ipairs(want) do if n ~= "input" and n ~= "input.control" then old[#old + 1] = n end end
    ok(F.set(old)["input.control"] == nil and F.set(declared)["input"] == true and F.set(declared)["input.control"] == true,
        "0.22.0: input and input.control are features, a 0.21.x core's list has neither")
end
-- Core story 45: a 0.19.x core's list answers false for restart; this one true.
do
    local old = {}
    for _, n in ipairs(want) do if n ~= "restart" then old[#old + 1] = n end end
    ok(F.set(old)["restart"] == nil and F.set(declared)["restart"] == true, "0.20.0: restart is a feature, a 0.19.x core's list has none")
end
-- Core story 43: a 0.17.x core's list answers false for fn and fn.intercept; this one true.
do
    local old = {}
    for _, n in ipairs(want) do if not n:match("^fn") then old[#old + 1] = n end end
    ok(F.set(old)["fn"] == nil and F.set(old)["fn.intercept"] == nil, "a 0.17.x core: core.has('fn.intercept') is false")
    ok(F.set(declared)["fn"] == true and F.set(declared)["fn.intercept"] == true, "0.18.0: fn and fn.intercept are features")
end
-- Core story 38: a 0.15.x core's list answers false for reorderable lists and row.setLocked; this one true.
do
    local new = { ["ui.list.reorderable"] = true, ["ui.row.setLocked"] = true }
    local old = {}
    for _, n in ipairs(want) do if not new[n] then old[#old + 1] = n end end
    for n in pairs(new) do
        ok(F.set(old)[n] == nil, "a 0.15.x core: core.has('" .. n .. "') is false")
        ok(F.set(declared)[n] == true, "0.16.0: " .. n .. " is a feature")
    end
end
-- Core story 33: a 0.14.x core's list answers false for the game-style rows and the game picker; this one true.
do
    local new = { ["ui.row.like"] = true, ["ui.row.setLabel"] = true, ["ui.row.setHelp"] = true, ["ui.choice.game"] = true }
    local later = { ["ui.list.reorderable"] = true, ["ui.row.setLocked"] = true } -- core story 38 (0.16.0)
    local old = {}
    for _, n in ipairs(want) do if not new[n] and not later[n] then old[#old + 1] = n end end
    for n in pairs(new) do
        ok(F.set(old)[n] == nil, "a 0.14.x core: core.has('" .. n .. "') is false")
        ok(F.set(declared)[n] == true, "0.15.0: " .. n .. " is a feature")
    end
end
-- Core story 32: a 0.13.x core's list answers false for ui.place.container; this one true.
do
    local old = {}
    for _, n in ipairs(want) do if n ~= "ui.place.container" then old[#old + 1] = n end end
    ok(F.set(old)["ui.place.container"] == nil, "a 0.13.x core: core.has('ui.place.container') is false")
    ok(F.set(declared)["ui.place.container"] == true, "0.14.0: ui.place.container is a feature")
end
-- Core story 31: a 0.12.x core's list answers false for ui.game and ui.game.createServer; this one true.
do
    local old = {}
    for _, n in ipairs(want) do if not n:match("^ui%.game") then old[#old + 1] = n end end
    ok(F.set(old)["ui.game.createServer"] == nil and F.set(old)["ui.game"] == nil, "a 0.12.x core: core.has('ui.game.createServer') is false")
    ok(F.set(declared)["ui.game"] == true and F.set(declared)["ui.game.createServer"] == true, "0.13.0: ui.game and ui.game.createServer are features")
end
-- Core story 27 (AC 5): a 0.11.0 core's list answers false for ui.screen.focus; this one true.
do
    local old = {}
    for _, n in ipairs(want) do if n ~= "ui.screen.focus" and n ~= "ui.screen.panel" and n ~= "ui.gap.compact" then old[#old + 1] = n end end
    ok(F.set(old)["ui.screen.focus"] == nil, "a 0.11.0 core: core.has('ui.screen.focus') is false")
    ok(F.set(declared)["ui.screen.focus"] == true and F.set(declared)["ui.screen.panel"] == true and F.set(declared)["ui.gap.compact"] == true,
        "0.12.0: ui.screen.focus, ui.screen.panel and ui.gap.compact are features")
end
-- Mod Manager story 4 (AC 4): a 0.9.0 core's list answers false for ui.slider.create; this one true.
do
    local old = {}
    for _, n in ipairs(want) do if not n:match("^ui%.checkbox") and not n:match("^ui%.choice") and not n:match("^ui%.slider") then old[#old + 1] = n end end
    ok(F.set(old)["ui.slider.create"] == nil, "a 0.9.0 core: core.has('ui.slider.create') is false")
    ok(F.set(declared)["ui.slider.create"] and F.set(declared)["ui.choice.range"] and F.set(declared)["ui.checkbox.create"], "this core: core.has('ui.slider.create'), 'ui.choice.range', 'ui.checkbox.create' are true")
end
-- Story 24: what a dependent asks core.has for (AC 5).
do
    local set = F.set(declared)
    for _, n in ipairs({ "ui.image.create", "ui.overflow", "ui.button.icon", "ui.image", "ui.text.setTooltip", "ui.button.setTooltip", "ui.image.set" }) do
        ok(set[n] == true, "story 24: core.has('" .. n .. "') is true")
    end
end
for i = 2, #declared do ok(declared[i - 1] < declared[i], "declared() is sorted and unique at " .. i) end
-- the rule
do
    local f = function() end
    local savedHand = F.HAND; F.HAND = {}
    local got = F.fromApi({ name = "N", version = "1", log = { info = f }, has = f, features = f, call = f,
        mod = { a = f, b = f }, ns = { leaf = f, sub = { x = f }, deep = { m = { y = f } } } })
    eq(table.concat(got, ","), "call,mod,ns,ns.deep,ns.deep.m,ns.leaf,ns.sub", "fromApi: the naming rule (modules not expanded, data skipped)")
    F.HAND = savedHand
    eq(#F.fromApi(nil), #F.HAND, "fromApi(nil): only the hand-named list")
    local saved = F.HAND
    F.HAND = { "ui.panel.reorder" }
    ok(table.concat(F.declared(), ","):find("ui.panel.reorder", 1, true), "HAND entries are listed")
    F.HAND = saved
end
do
    local ui, missing = F.buildUi({ hud = { find = function() end } })
    ok(type(ui.hud) == "table" and type(ui.hud.find) == "function" and ui.text == nil, "buildUi: only what exists")
    ok(#missing == #F.UI - 1, "buildUi: the rest is named missing", #missing)
end

-- ---------------------------------------------------------------- deprecate
local D = require("nucleus.deprecate")
do
    local logged = {}
    local log = { warn = function(fmt, ...) logged[#logged + 1] = string.format(fmt, ...) end }
    ok(D.warn(log, "x()", "y()") == true and D.warn(log, "x()", "y()") == false, "deprecate.warn: once per name")
    eq(#logged, 1, "deprecate.warn: one line")
    ok(logged[1]:find("^DEPRECATED x%(%); use y%(%) instead%.") ~= nil, "deprecate.warn: names the replacement", logged[1])
    D.warn(log, "z()", "w()"); eq(#logged, 2, "deprecate.warn: another name logs its own line")
    local calls = 0
    local w = D.wrap(function() return log end, "old()", "new()", function(a, b) calls = calls + 1 return a + b end)
    eq(w(1, 2), 3, "deprecate.wrap: still works"); eq(w(2, 2), 4, "deprecate.wrap: still works twice")
    eq(calls, 2, "deprecate.wrap: calls through"); eq(#logged, 3, "deprecate.wrap: logs once")
    ok(pcall(D.warn, { warn = function() error("boom") end }, "q", "r"), "deprecate.warn: a throwing logger doesn't escape")
    D._reset()
    eq(D.OPS["deprecated-test"], "version", "the test-only deprecated op maps to version")
end

-- ---------------------------------------------------------------- client (UE4SS stubbed)
local shared = {}
ModRef = { GetSharedVariable = function(_, k) return shared[k] end, SetSharedVariable = function(_, k, v) shared[k] = v end }
local loops = {}
function LoopInGameThreadWithDelay(_, fn) loops[#loops + 1] = fn return #loops end
function CancelDelayedAction(h) loops[h] = function() end return true end
function RegisterHook() return 1, 1 end
function NotifyOnNewObject() end
function FindAllOf() return nil end
function FName(s) return s end
function FText(s) return { s = s } end
function LoopAsync() end
function ExecuteInGameThread() end
function ExecuteInGameThreadWithDelay() end
local CALLS = {}
local cdo = { IsValid = function() return true end,
    Nucleus_Call = function(_, req)
        CALLS[#CALLS + 1] = req
        if req == "ping" then return "ok:pong " .. tostring(shared["nucleus.version"]) .. " boot=1" end
        if req == "version" or req == "deprecated-test" then return "ok:" .. tostring(shared["nucleus.version"]) end
        return "err:unknown-op " .. req
    end }
local cls = { IsValid = function() return true end }
local INVALID = { IsValid = function() return false end }
function StaticFindObject(path)
    if path == "/Game/Mods/Nucleus/ModActor.Default__ModActor_C" then return cdo end
    if path == "/Game/Mods/Nucleus/ModActor.ModActor_C" then return cls end
    return INVALID
end
Nucleus_NativeVersion = function() return "0.6.0", "v3.0.1-1181-g83330635" end
Nucleus_ClockMicros = function() return 0 end

local Cl = require("nucleus.client")
local function runLoops() for i = 1, #loops do loops[i]() end end

-- every UI function features.UI names exists in the real modules
for _, e in ipairs(F.UI) do
    local okM, m = pcall(require, "nucleus.ui." .. e[2])
    ok(okM and type(m[e[3]]) == "function", "features.UI: ui." .. e[2] .. "." .. e[3] .. " exists", okM and type(m[e[3]]) or m)
end

-- AC 5: connect's bad needs: false, the message, onFail once, one line, no loop, no raise
local function probe(need, setNeed)
    local before, loopsBefore, calls, got = #LINES, #loops, 0, nil
    local opts = { mod = "Probe", onFail = function(m) calls = calls + 1; got = m end }
    if setNeed then opts.need = need end
    local okC, r, msg = pcall(Cl.connect, opts)
    return okC, r, msg, calls, got, #LINES - before, #loops - loopsBefore
end
for i, c in ipairs(refusedNeeds) do
    local okC, r, msg, calls, got, nLines, nLoops = probe(c[1], true)
    ok(okC and r == false and type(msg) == "string" and msg:find("connect: need ", 1, true) and msg:find(c[2], 1, true)
        and msg:find(" Probe will not run.", 1, true) and calls == 1 and got and msg:sub(1, #got) == got and nLines == 1 and nLoops == 0,
        "AC 5: connect refuses bad need " .. i .. " (" .. tostring(c[1]):sub(1, 20) .. ")", tostring(msg) .. " calls=" .. calls .. " lines=" .. nLines .. " loops=" .. nLoops)
end
do
    local okC, r, msg, calls = probe(nil, false)
    ok(okC and r == false and msg:find("must be a string like '>=0.5.0', got nil", 1, true) and calls == 1, "AC 5: connect with no need", msg)
    ok(LINES[#LINES]:find("^%[Probe%] ERROR connect: need must be a string") ~= nil, "AC 5: the line is the mod's, at ERROR", LINES[#LINES])
    local _, _, m300 = probe(string.rep("a", 300), true)
    ok(#m300 < 400 and m300:find(string.rep("a", 64) .. "' is 300 bytes", 1, true), "AC 5: a 300-char need is echoed capped at 64", #m300)
    local _, _, mctl = probe("\1\2>=", true)
    ok(not mctl:find("[%c]"), "AC 5: control bytes in a need aren't echoed", mctl)
end
do
    local okC, r, msg = pcall(Cl.connect, nil)
    ok(okC and r == false and msg:find("needs a table with a string mod, got nil", 1, true), "connect(nil): false, message, no raise", msg)
    local calls = 0
    okC, r, msg = pcall(Cl.connect, { mod = 5, need = ">=0.1.0", onFail = function() calls = calls + 1 end })
    ok(okC and r == false and msg:find("got table with mod number", 1, true) and calls == 1, "connect{ mod = 5 }: false, onFail once", msg)
    ok(LINES[#LINES]:find("^%[Nucleus client%] ERROR ") ~= nil, "connect{ mod = 5 }: one line, tagged by the client", LINES[#LINES])
    okC, r = pcall(Cl.connect, "x")
    ok(okC and r == false, "connect('x'): false, no raise")
end

-- Game update V8.3.3 story 44: core's answer to the unverified-version check, as connect reads it
do
    local function pol(okCall, reply) local v, w = Cl._policy(okCall, reply) return v .. "|" .. tostring(w) end
    eq(pol(true, "hold setting: only mods verified for this game run"), "hold|setting: only mods verified for this game run", "story 44: hold")
    eq(pol(true, "wait not asked yet"), "wait|not asked yet", "story 44: wait")
    eq(pol(true, "run verified for this game"), "run|verified for this game", "story 44: run")
    eq(pol(true, "run"), "run|", "story 44: a bare run")
    eq(pol(true, "hold"), "hold|", "story 44: a bare hold")
    eq(pol(false, "err:unknown-op unverified-check"), "run|no answer", "story 44: an old core (unknown op) runs")
    eq(pol(false, nil), "run|no answer", "story 44: no answer runs")
    eq(pol(true, nil), "run|no answer", "story 44: a nil reply runs")
    eq(pol(true, 5), "run|no answer", "story 44: a non-string reply runs")
    eq(pol(true, "maybe later"), "run|later", "story 44: an unknown verdict runs")
    eq(pol(true, "held back"), "run|back", "story 44: a near miss ('held') runs")
    eq(pol(true, ""), "run|", "story 44: an empty reply runs")
    eq(select(2, Cl._policy(true, "hold " .. string.rep("x", 300))):len(), 160, "story 44: the reason is capped at 160 bytes")
end

-- AC 1-3: the refusal messages, exactly
eq(Cl._compatMessage("0.4.0", ">=0.3.0", "Clock", "0.1.0"), nil, "compatible: nil")
eq(Cl._compatMessage("0.4.0", "^0.2.0", "Clock", "0.1.0"), nil, "compatible: an old caret need")
eq(Cl._compatMessage("0.4.0", ">=0.5.0", "Clock", "0.1.0"), "Nucleus 0.4.0 is older than Clock needs (>=0.5.0). Update Nucleus.", "AC 2: the 'Update Nucleus' message")
eq(Cl._compatMessage("0.4.0", "^0.5.0", "Clock", "0.1.0"), "Nucleus 0.4.0 is older than Clock needs (^0.5.0). Update Nucleus.", "AC 2: caret, 'Update Nucleus'")
eq(Cl._compatMessage("0.4.0", ">=0.2.0", "Clock", "0.3.0"),
    "Clock was made for Nucleus >=0.2.0, which this Nucleus 0.4.0 no longer supports (oldest: 0.3.0). Update Clock.", "AC 3: the 'Update <mod>' message")
eq(Cl._compatMessage("junk\1", ">=0.2.0", "Clock", "0.1.0"), "Nucleus reports version 'junk?', which isn't X.Y.Z; reinstall Nucleus.", "an unparsable core version")

-- A full connect: a too-old core, through the loop (the attempt reads the published version)
local function connectWith(version, need)
    shared["nucleus.state"], shared["nucleus.version"] = "ready", version
    local res = { ready = nil, failed = nil }
    local r = Cl.connect{ mod = "Dep", need = need, onReady = function(core) res.ready = core end, onFail = function(m) res.failed = m end }
    runLoops()
    return r, res
end
do
    local r, res = connectWith("0.4.0", ">=0.5.0")
    ok(r == true and res.ready == nil and res.failed == "Nucleus 0.4.0 is older than Dep needs (>=0.5.0). Update Nucleus.", "AC 2 via connect: refused in the loop", res.failed)
    ok(LINES[#LINES] == "[Dep] ERROR Nucleus 0.4.0 is older than Dep needs (>=0.5.0). Update Nucleus. Dep will not run.", "AC 2 via connect: the one line", LINES[#LINES])
end

-- The real connect: core.has and core.features over a real api table (AC 4)
local core
do
    local r, res = connectWith("0.5.0", "^0.3.0")
    core = res.ready
    ok(r == true and type(core) == "table", "connect with an old caret need on 0.5.0: onReady", res.failed)
end
if core then
    eq(table.concat(core.features(), ","), table.concat(declared, ","), "AC 4: core.features() equals declared() (the READY line)")
    for _, n in ipairs(core.features()) do ok(core.has(n) == true, "AC 4: core.has('" .. n .. "')") end
    for _, n in ipairs({ "ui.text", "ui.panel", "ui.button", "ui.journal" }) do ok(core.has(n) == true, "AC 4: the story's names: " .. n) end
    for i, bad in ipairs({ "ui.nosuch", "ui.text.nosuch", "version", "name", "log", "has", "features", "", string.rep("u", 300), 42, {}, true, false }) do
        local okH, v = pcall(core.has, bad)
        ok(okH and v == false, "AC 4/5: core.has(bad " .. i .. ") is false without error", tostring(v))
    end
    local okN, vN = pcall(core.has); ok(okN and vN == false, "AC 5: core.has() is false")
    local okN2, vN2 = pcall(core.has, nil); ok(okN2 and vN2 == false, "AC 5: core.has(nil) is false")
    local a = core.features(); a[1] = "x"; a[#a + 1] = "y"
    eq(table.concat(core.features(), ","), table.concat(declared, ","), "core.features() returns a fresh copy")
    ok(core.has("x") == false and core.has("y") == false, "changing the copy changes nothing")
    -- AC 8: the deprecated op works and logs one DEPRECATED line for this dependent
    local before = linesMatching("DEPRECATED")
    local ok1, v1 = core.call("deprecated-test")
    local ok2, v2 = core.call("deprecated-test")
    ok(ok1 and v1 == "0.5.0" and ok2 and v2 == "0.5.0", "AC 8: the deprecated op still works", tostring(v1) .. " " .. tostring(v2))
    eq(linesMatching("DEPRECATED") - before, 1, "AC 8: one DEPRECATED line for two calls")
    ok(LINES[#LINES]:find("^%[Dep%] WARN DEPRECATED channel op 'deprecated%-test'; use 'version' instead%.") ~= nil, "AC 8: tagged with the dependent, names the replacement", LINES[#LINES])
    local ok3 = core.call("version"); ok(ok3, "the replacement works")
    eq(linesMatching("DEPRECATED") - before, 1, "AC 8: the replacement logs nothing")
    -- story 79: every function on the real api table answers true from core.has (HAND had lagged: pause.switch, ...)
    do
        local skip = { name = true, version = true, log = true, has = true, features = true }
        local paths = {}
        local function walk(t, prefix)
            for k, v in pairs(t) do
                if type(k) == "string" and not (prefix == "" and skip[k]) then
                    local path = prefix == "" and k or (prefix .. "." .. k)
                    if type(v) == "function" then paths[#paths + 1] = path
                    elseif type(v) == "table" then walk(v, path) end
                end
            end
        end
        walk(core, "")
        table.sort(paths)
        ok(#paths > 0, "story 79: the api table has function paths")
        local missing = {}
        for _, p in ipairs(paths) do if core.has(p) ~= true then missing[#missing + 1] = p end end
        ok(#missing == 0, "story 79: core.has knows every function on the api table", table.concat(missing, ", "))
        ok(core.has("pause.switch") == true, "story 79: core.has('pause.switch') is true")
    end
    -- the old surface is all still there (guard: core only ever adds)
    for _, k in ipairs({ "name", "version", "log", "call", "ref", "deref", "free", "clock" }) do ok(core[k] ~= nil, "api keeps " .. k) end
end

-- ---------------------------------------------------------------- the host gate (distribution story 14)
eq(Cl._dormant("host", nil, false), true, "_dormant: host scope, no role yet: dormant")
eq(Cl._dormant("host", "none", false), true, "_dormant: host scope at the title (role none): dormant")
eq(Cl._dormant("host", "client", false), true, "_dormant: host scope on a client: dormant")
eq(Cl._dormant("host", "standalone", false), true, "_dormant: host scope, standalone: dormant")
eq(Cl._dormant("host", "host", false), false, "_dormant: host scope while hosting: ready")
eq(Cl._dormant("host", "client", true), false, "_dormant: dormant = false opts out")
for _, sc in ipairs({ "client", "host-plus", "both", "all", "Host", "", "either" }) do
    eq(Cl._dormant(sc, "client", false), false, "_dormant: scope '" .. sc .. "' never waits")
end
eq(Cl._dormant(nil, "client", false), false, "_dormant: a missing scope never waits")
eq(Cl._dormant(42, "client", false), false, "_dormant: a non-string scope never waits")

-- The gate through connect: mod.json read through core.net's ownManifest (stubbed here), the role from the shared variable.
do
    local NetC = require("nucleus.net.client")
    local realFind, realMan = NetC.findOwn, NetC.ownManifest
    local scopeNow
    NetC.findOwn = function() return "D", "Dep" end
    NetC.ownManifest = function() return { id = "a.dep", version = "0.1.0", scope = scopeNow, notes = {} } end
    local function gated(scope, role, extra)
        scopeNow = scope
        shared["nucleus.state"], shared["nucleus.version"], shared["nucleus.net.role"] = "ready", "0.6.0", role
        local res = { ready = 0, failed = nil }
        local o = { mod = "Gate", need = ">=0.1.0", onReady = function() res.ready = res.ready + 1 end, onFail = function(m) res.failed = m end }
        for k, v in pairs(extra or {}) do o[k] = v end
        local r = Cl.connect(o)
        return r, res
    end
    local pings = function() local n = 0 for _, c in ipairs(CALLS) do if c == "ping" then n = n + 1 end end return n end

    local before = linesMatching("CONNECT dormant")
    local r, res = gated("host", "none")
    runLoops(); runLoops(); runLoops()
    ok(r == true and res.ready == 0 and res.failed == nil, "gate: a host mod at the title gets no onReady", res.failed)
    eq(linesMatching("CONNECT dormant") - before, 1, "gate: one dormant line for three attempts")
    ok(linesMatching("^%[Gate%] CONNECT dormant Gate: scope host, waiting until this machine hosts$") >= 1, "gate: the dormant line's text", LINES[#LINES])
    local p0 = pings(); runLoops(); eq(pings() - p0, 0, "gate: a dormant attempt doesn't call core")
    shared["nucleus.net.role"] = "client"; runLoops()
    ok(res.ready == 0 and res.failed == nil, "gate: still dormant on a client")
    local okBefore = linesMatching("CONNECT ok")
    shared["nucleus.net.role"] = "host"; runLoops()
    eq(res.ready, 1, "gate: onReady once this machine hosts")
    eq(linesMatching("CONNECT ok") - okBefore, 1, "gate: CONNECT ok after hosting")
    shared["nucleus.net.role"] = "client"; runLoops(); shared["nucleus.net.role"] = "host"; runLoops()
    eq(res.ready, 1, "gate: onReady exactly once (per machine, not per world)")

    r, res = gated("host", "none", { dormant = false })
    runLoops()
    eq(res.ready, 1, "gate: dormant = false gets onReady at once")
    for _, sc in ipairs({ "client", "host-plus", "both", "all" }) do
        r, res = gated(sc, "none")
        runLoops()
        eq(res.ready, 1, "gate: scope '" .. sc .. "' gets onReady at the title")
    end
    r, res = gated(nil, "client")
    runLoops()
    eq(res.ready, 1, "gate: a missing scope gets onReady")
    local warnBefore = linesMatching("dormant must be false or left out")
    r, res = gated("host", "none", { dormant = "no" })
    runLoops()
    ok(res.ready == 0 and linesMatching("dormant must be false or left out") - warnBefore == 1, "gate: a non-boolean dormant is reported once and ignored")
    shared["nucleus.net.role"] = "host"; runLoops()
    eq(res.ready, 1, "gate: ... and the gate still applies")
    NetC.findOwn, NetC.ownManifest = realFind, realMan
    shared["nucleus.net.role"] = nil
end

print = realPrint
print(string.format("versioning_test: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
