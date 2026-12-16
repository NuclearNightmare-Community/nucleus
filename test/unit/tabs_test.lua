-- Unit tests for core story 55's pure parts of the tab bar and the key-hint bar (tabs.lua, hints.lua), no engine: the
-- step with wrap that skips disabled tabs, the tab list's validation (every rule and its text), the looks per state, the
-- hint items' validation and the glyphs per device and key. The live paths (keys, focus, clicks, the device swap, the
-- backdrop) are in focus_test.lua's story 55 block; the in-game proof is run.ps1 -Scenario menu (pieces.lua).
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/tabs_test.lua  (here: MiKTeX's texlua)
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.37.0", floor = "0.1.0" } end
table.insert(package.searchers, 2, function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local f = io.open(path, "r")
    if not f then return "\n\tno file " .. path end
    f:close()
    return assert(loadfile(path)), path
end)
-- the UE4SS globals the modules touch while loading
function NotifyOnNewObject() end
function RegisterHook() return 1, 1 end
function RegisterLoadMapPostHook() end
function StaticFindObject() return { IsValid = function() return false end } end
function FindAllOf() return {} end
function LoopInGameThreadWithDelay() return 1 end
function FName(s) return s end
ModRef = { GetSharedVariable = function() return nil end, SetSharedVariable = function() end }

local T = require("nucleus.ui.tabs")
local HI = require("nucleus.ui.hints")
local theme = require("nucleus.ui.theme")

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function raises(f, text, name)
    local r, e = pcall(f)
    ok(not r and tostring(e):find(text, 1, true) ~= nil, name, r and "no error" or e)
end

-- ---------------------------------------------------------------- the step
local three = { { id = "a" }, { id = "b", disabled = true }, { id = "c" } }
ok(T._step(three, "c", 1) == "a" and T._step(three, "a", 1) == "c" and T._step(three, "c", -1) == "a", "step: E E Q from 'one': 3, 1 (wrap), 3; the disabled one skipped")
ok(T._step(three, "a", -1) == "c", "step: previous from the first wraps to the last enabled")
ok(T._step({ { id = "a" } }, "a", 1) == "a", "step: one tab: itself")
ok(T._step({ { id = "a", disabled = true }, { id = "b", disabled = true } }, "a", 1) == nil, "step: none enabled: nil")
ok(T._step(three, "zz", 1) == "a", "step: an unknown current: the first enabled")
ok(T._step({}, "a", 1) == nil, "step: no tabs: nil")
local eight = {}
for i = 1, 8 do eight[i] = { id = "t" .. i, disabled = (i % 2 == 0) } end
ok(T._step(eight, "t7", 1) == "t1" and T._step(eight, "t1", -1) == "t7" and T._step(eight, "t3", 1) == "t5", "step: eight tabs, every second disabled")

-- ---------------------------------------------------------------- the tab list
local P = "nucleus.ui.tabs.create"
local good = T._validTabs({ { id = "installed", label = "INSTALLED", badge = "(3)" }, { id = "browse", label = "BROWSE", disabled = true } }, P)
ok(#good == 2 and good[1].badge == "(3)" and good[2].badge == "" and good[2].disabled == true and good[1].disabled == false, "tabs: a copy with defaults")
raises(function() T._validTabs(nil, P) end, P .. ": tabs must be a list of 1 to 8 tabs", "tabs: nil")
raises(function() T._validTabs({}, P) end, P .. ": tabs has 0 entries, 1 to 8 allowed", "tabs: empty")
local nine = {}
for i = 1, 9 do nine[i] = { id = "k" .. i, label = "K" } end
raises(function() T._validTabs(nine, P) end, P .. ": tabs has 9 entries, 1 to 8 allowed", "tabs: nine")
raises(function() T._validTabs({ [1] = { id = "a", label = "A" }, [3] = { id = "c", label = "C" } }, P) end, P .. ": tabs must be a sequence (keys 1 to 2 without gaps), tabs[2] is missing", "tabs: a gap")
raises(function() T._validTabs({ a = 1 }, P) end, P .. ": tabs must be a list (keys 1 to n), got key 'a'", "tabs: a map")
raises(function() T._validTabs({ "x" }, P) end, P .. ": tabs[1] must be a table { id, label, badge, disabled }, got 'x'", "tabs: a string entry")
raises(function() T._validTabs({ { id = "a", label = "A" }, { id = "a", label = "B" } }, P) end, P .. ": tabs[2].id 'a' is used twice", "tabs: a duplicate id")
raises(function() T._validTabs({ { id = ("x"):rep(33), label = "A" } }, P) end, P .. ": tabs[1].id must be a string of 1 to 32", "tabs: a 33-byte id")
raises(function() T._validTabs({ { id = "", label = "A" } }, P) end, P .. ": tabs[1].id must be a string of 1 to 32", "tabs: an empty id")
raises(function() T._validTabs({ { id = "a/b", label = "A" } }, P) end, P .. ": tabs[1].id must be a string of 1 to 32", "tabs: an id with '/'")
ok(#T._validTabs({ { id = "a_b.c-1", label = "A" } }, P) == 1, "tabs: letters, digits, _ . - in an id")
raises(function() T._validTabs({ { id = "a", label = 5 } }, P) end, P .. ": tabs[1].label must be a string, got 5", "tabs: a number label")
raises(function() T._validTabs({ { id = "a", label = ("L"):rep(33) } }, P) end, P .. ": tabs[1].label is 33 bytes, 1 to 32 allowed", "tabs: a long label")
raises(function() T._validTabs({ { id = "a", label = "A", badge = 3 } }, P) end, P .. ": tabs[1].badge must be a string, got 3", "tabs: a number badge")
raises(function() T._validTabs({ { id = "a", label = "A", disabled = "yes" } }, P) end, P .. ": tabs[1].disabled must be a boolean or nil, got 'yes'", "tabs: disabled not a boolean")
raises(function() T._validTabs({ { id = "a", label = "A", x = 1 } }, P) end, P .. ": unknown key 'x' in tabs[1] (valid: badge, disabled, id, label)", "tabs: an unknown key")
raises(function() T._validTabs({ { id = "a", label = "\xff" } }, P) end, P .. ": tabs[1].label is not valid UTF-8", "tabs: bad UTF-8")

-- ---------------------------------------------------------------- the looks
local bar = { selected = "a" }
local function look(t, it)
    local p, u, tx, b = T._lookOf(t, it)
    return p.a > 0, u.a > 0, tx, b
end
local pl, ul, tx = look({ id = "a" }, { bar = bar })
ok(pl and not ul and tx == theme.tabs.selected, "look: selected: plate, white text, no underline")
pl, ul, tx = look({ id = "a" }, { bar = bar, focused = true })
ok(pl and not ul and tx == theme.tabs.selected, "look: selected and focused (nightmare): plate, no underline (alpha 0, a Nucleus addition)")
pl, ul, tx = look({ id = "c" }, { bar = bar })
ok(not pl and not ul and tx == theme.tabs.idle, "look: idle: dim text")
pl, ul, tx = look({ id = "c" }, { bar = bar, hovered = true })
ok(not pl and not ul and tx == theme.tabs.hot, "look: hover (nightmare): bright text, no underline")
pl, ul, tx = look({ id = "c" }, { bar = bar, focused = true })
ok(not pl and not ul and tx == theme.tabs.hot, "look: focus (nightmare): bright text, no underline")
-- UI design system story 1: in polar-night (the bar's style.theme) the hover and focus underline is the accent
local NT = theme.themes["polar-night"].tabs
local nbar = { selected = "a", style = { theme = "polar-night" } }
pl, ul, tx = look({ id = "a" }, { bar = nbar, focused = true })
ok(pl and ul and tx == NT.selected and T._lookOf({ id = "a" }, { bar = nbar, focused = true }) == NT.plate, "look (polar-night): selected and focused: plate and underline")
pl, ul, tx = look({ id = "c" }, { bar = nbar, hovered = true })
ok(not pl and ul and tx == NT.hot and select(2, T._lookOf({ id = "c" }, { bar = nbar, hovered = true })) == NT.underline, "look (polar-night): hover: the accent underline and bright text")
pl, ul, tx = look({ id = "c", disabled = true }, { bar = bar, hovered = true, focused = true })
ok(not pl and not ul and tx == theme.dimmed, "look: disabled: dimmed text, no hover look")
local _, _, _, bc = look({ id = "c" }, { bar = bar })
ok(bc == theme.tabs.badge, "look: the badge colour")
-- the theme's sRGB conversions (story 41's formula)
local function lin(c) return ((c / 255 + 0.055) / 1.055) ^ 2.4 end
local function near(a, b) return math.abs(a - b) < 0.0005 end
ok(near(NT.idle.r, lin(0x9a)) and near(NT.underline.r, lin(0x6d)) and near(NT.plate.b, lin(0x34)) and near(NT.badge.g, lin(0xb8)),
    "theme: #9aa3ab, #6dd5ed, #2c3034, #e8b84a converted to linear")

-- ---------------------------------------------------------------- hint items and glyphs
local H = "nucleus.ui.hints.create"
local items = HI._validItems({ { key = "a", label = "SELECT" }, { key = "lbrb", label = "TABS", onClick = function() end } }, H)
ok(#items == 2 and items[1].onClick == nil and type(items[2].onClick) == "function", "hints: a copy")
ok(#HI._validItems(nil, H) == 0 and #HI._validItems({}, H) == 0, "hints: none (nil or {})")
raises(function() HI._validItems({ { key = "z", label = "Z" } }, H) end, H .. ": items[1].key must be one of a, dpad, kb, lb, lbrb, rb, x, y, got 'z'", "hints: key z")
raises(function() HI._validItems({ { key = "b", label = "B" } }, H) end, H .. ": items[1].key must be one of", "hints: b is BACK's own")
raises(function() HI._validItems({ { key = "a" } }, H) end, H .. ": items[1].label must be a string, got nil", "hints: no label")
raises(function() HI._validItems({ { key = "a", label = ("L"):rep(33) } }, H) end, H .. ": items[1].label is 33 bytes, 1 to 32 allowed", "hints: a long label")
raises(function() HI._validItems({ { key = "a", label = "A", onClick = 1 } }, H) end, H .. ": items[1].onClick must be a function or nil, got 1", "hints: onClick not a function")
raises(function() HI._validItems({ { key = "a", label = "A", x = 1 } }, H) end, H .. ": unknown key 'x' in items[1] (valid: disabled, kb, key, label, onClick)", "hints: an unknown key")
local nine2 = {}
for i = 1, 9 do nine2[i] = { key = "a", label = "A" } end
raises(function() HI._validItems({ [1] = { key = "a", label = "A" }, [3] = { key = "x", label = "X" } }, H) end, H .. ": items must be a sequence (keys 1 to 2 without gaps), items[2] is missing", "hints: a gap")
raises(function() HI._validItems(nine2, H) end, H .. ": items has 9 entries, at most 8", "hints: nine items")
raises(function() HI._validItems("x", H) end, H .. ": items must be a list of 0 to 8 items", "hints: a string")
local function names(d, k) return table.concat(HI._glyphNames(d, k), ",") end
ok(names("gamepad", "a") == "xbox_button_a" and names("gamepad", "b") == "xbox_button_b" and names("gamepad", "x") == "xbox_button_x"
    and names("gamepad", "y") == "xbox_button_y" and names("gamepad", "lbrb") == "xbox_lb,xbox_rb" and names("gamepad", "dpad") == "xbox_dpad",
    "glyphs: the pad's (Kenney Xbox Series)")
ok(names("keyboard", "a") == "keyboard_enter" and names("keyboard", "b") == "keyboard_escape" and names("keyboard", "x") == ""
    and names("keyboard", "y") == "" and names("keyboard", "lb") == "keyboard_q" and names("keyboard", "rb") == "keyboard_e"
    and names("keyboard", "lbrb") == "keyboard_q,keyboard_e" and names("keyboard", "dpad") == "keyboard_arrows", "glyphs: core's nav keys on the keyboard")
local set = {}
for _, d in ipairs({ "gamepad", "keyboard" }) do for _, list in pairs(theme.glyphs[d]) do for _, n in ipairs(list) do set[n] = true end end end
local n = 0
for k in pairs(set) do n = n + 1; ok(require("nucleus.ui.assets").SPEC["glyph:" .. k] ~= nil, "glyphs: '" .. k .. "' is an asset key") end
ok(n == 12 and #theme.glyphNames == 14, "glyphs: 12 in use (no keyboard x / y since story 39), 14 PNGs named", n)

-- ---------------------------------------------------------------- the game-screen keys (native preprocessor counts)
do
    local C = require("nucleus.ui.common")
    local G = require("nucleus.ui.game")
    local logs = {}
    C.bind{ mod = "TestMod", log = { warn = function(f, ...) logs[#logs + 1] = string.format(f, ...) end, debug = function() end, info = function() end },
        ref = function() return 7 end, deref = function() return nil end, free = function() end, micros = function() return 10 ^ 9 end }
    local sel = {}
    local el = { kind = "tabs", id = "gk", keys = true, visible = true, removed = false, items = {}, selected = "a",
        tabs = { { id = "a" }, { id = "b", disabled = true }, { id = "c" } }, place = { host = "createServer" },
        onSelect = function(id, how) sel[#sel + 1] = id .. ":" .. how end }
    C.order[#C.order + 1] = el
    local counts = { p = 0, n = 0, armed = "true" }
    _G.Nucleus_TabKeysCount = function() return tostring(counts.p), tostring(counts.n), counts.armed, "0" end
    local screenOpen, typing, settings, zs = true, false, false, nil
    local poll = G._poll
    G._poll = function(host) if host == "settings" then return settings and {} or nil end return screenOpen and {} or nil end
    ModRef = { GetSharedVariable = function() return zs end, SetSharedVariable = function() end }
    FindAllOf = function(cls) if typing and cls == "EditableText" then return { { __alive = true, IsValid = function() return true end, HasKeyboardFocus = function() return true end } } end return {} end
    local okV = C.valid
    C.valid = function(o) return type(o) == "table" and o.__alive == true end
    ok(T._keyedGame() == el, "game keys: a keyed bar on createServer is found")
    -- core story 62: a keyed bar (or a marker row with onReset) placed on the pause menu never takes LB / RB / Q / E / Y there
    do
        local pmEl = { kind = "tabs", id = "gkpm", keys = true, visible = true, removed = false, items = {}, selected = "a",
            tabs = { { id = "a" } }, place = { host = "pauseMenu" } }
        el.keys = false
        C.order[#C.order + 1] = pmEl
        ok(T._keyedGame() == nil, "game keys: a keyed bar on the pause menu is not found (its keys stay the game's)")
        local mrow = { kind = "row", id = "gkmr", marker = true, onReset = function() end, removed = false, place = { host = "pauseMenu" } }
        C.order[#C.order + 1] = mrow
        ok(T._markerGame() == nil, "game keys: a marker row on the pause menu is not found")
        table.remove(C.order); table.remove(C.order)
        el.keys = true
    end
    T._gkTick() -- the baseline
    counts.n = 2; T._gkTick()
    ok(table.concat(sel, ",") == "c:keys,a:keys" and el.selected == "a", "game keys: two E presses: c, then a (wrap; the disabled b skipped)", table.concat(sel, ","))
    counts.p = 1; T._gkTick()
    ok(sel[#sel] == "c:keys", "game keys: Q: the previous enabled tab with wrap")
    local n0 = #sel
    typing = true; counts.n = 3; T._gkTick(); typing = false
    ok(#sel == n0 and T._S.gameDropWhy == "a text box is typing (EditableText)", "game keys: no switch while a text box types", T._S.gameDropWhy)
    settings = true; counts.n = 4; T._gkTick(); settings = false
    ok(#sel == n0 and T._S.gameDropWhy:find("Settings", 1, true) ~= nil, "game keys: no switch while the Settings overlay (key rebinding) is open")
    zs = "105"; counts.n = 5; T._gkTick(); zs = nil
    ok(#sel == n0 and T._S.gameDropWhy:find("window", 1, true) ~= nil, "game keys: no switch while a core window is open")
    screenOpen = false; counts.n = 6; T._gkTick(); screenOpen = true
    ok(#sel == n0, "game keys: no switch while the screen is closed")
    el.keys = false; counts.n = 7; T._gkTick()
    ok(#sel == n0 and T._keyedGame() == nil, "game keys: setKeys(false): no keyed bar, nothing happens")
    el.keys = true; T._gkTick(); counts.n = 8; T._gkTick()
    ok(sel[#sel] == "a:keys", "game keys: keys back on, a fresh baseline, E switches again", sel[#sel])
    -- a fresh baseline never steps, however high the totals already are; a burst steps at most 8 per direction a tick
    el.keys = false; T._gkTick(); el.keys = true -- no keyed bar: the baseline is dropped
    local n1 = #sel
    counts.p, counts.n = 40, 50; T._gkTick()
    ok(#sel == n1, "game keys: the first tick after (re)arming is a baseline: totals of 40 / 50 step nothing", #sel - n1)
    counts.n = 61; T._gkTick()
    ok(#sel == n1 + 8, "game keys: 11 E presses in one tick step at most 8 times", #sel - n1)
    -- arming fails (here: the subsystem class isn't found): one WARN however often it is tried, the bar stays click-only
    counts.armed = "false"
    local now = 10 ^ 9
    local micros = C.micros
    C.micros = function() return now end
    _G.Nucleus_TabKeysArm = function() return "armed" end
    local tries0, warn0 = T._S.gameArmTries, #logs
    T._gkTick(); now = now + 3000000; T._gkTick(); now = now + 3000000; T._gkTick()
    local warns = 0
    for i = warn0 + 1, #logs do if logs[i]:find("it stays click-only", 1, true) then warns = warns + 1 end end
    ok(T._S.gameArmTries == tries0 + 3 and warns == 1 and T._S.gameArmed == false, "game keys: a failed arm is tried again every 2 s, one WARN, not armed",
        (T._S.gameArmTries - tries0) .. " tries, " .. warns .. " WARN")
    local n2 = #sel
    T._gkTick()
    ok(#sel == n2, "game keys: not armed, no press counted: click-only")
    C.micros, counts.armed = micros, "true"
    -- the loop: started while a keyed bar is on a game screen, cancelled by the first tick after the bar is gone
    local loopFn, cancelled = nil, {}
    LoopInGameThreadWithDelay = function(_, fn) loopFn = fn return 42 end
    CancelDelayedAction = function(h) cancelled[#cancelled + 1] = h end
    T._ensureGameKeys()
    ok(type(loopFn) == "function", "game keys: the 33 ms loop starts for a keyed bar on createServer")
    el.removed = true
    loopFn()
    ok(cancelled[1] == 42, "game keys: the bar removed, the loop's next tick cancels it", tostring(cancelled[1]))
    loopFn = nil
    T._ensureGameKeys()
    ok(loopFn == nil, "game keys: no bar left: no loop starts again")
    G._poll, C.valid = poll, okV
end

-- ---------------------------------------------------------------- core story 59: Y and X on a game screen
-- Count's fifth and sixth values (Y, X) with 55's drop rules: Y resets the createServer marker row whose widget has a
-- focused descendant ("keys"), none: nothing; X with a reset bar asks for the confirm, which opens on the next UI tick
-- (T._uiDispatch), over the screen with returnTo the selected tab; 0 shown dots: nothing. The loop also runs for a marker
-- row alone (no tab bar).
do
    local C = require("nucleus.ui.common")
    local G = require("nucleus.ui.game")
    local X = require("nucleus.ui.text")
    C.bind{ mod = "TestMod", log = { warn = function() end, debug = function() end, info = function() end },
        ref = function() return 7 end, deref = function(h) return h end, free = function() end, micros = function() return 10 ^ 9 end }
    for i = #C.order, 1, -1 do C.order[i] = nil end
    local okV, inHook = C.valid, X._inHook
    C.valid = function(o) return type(o) == "table" and o.__alive == true end
    X._inHook = function() return false end
    local resets = {}
    local function rowW(focused) return { __alive = true, IsValid = function() return true end, GetAddress = function() return 1 end,
        HasFocusedDescendants = function(self) return self.focused == true end, focused = focused } end
    local wA, wB = rowW(false), rowW(true)
    local function row(id, w, on)
        return { kind = "row", id = id, marker = true, markerOn = on, attached = true, visible = true, removed = false, place = { host = "createServer" },
            ref = w, handle = { id = id }, onReset = function(h, how) resets[#resets + 1] = h.id .. ":" .. how end }
    end
    local rA, rB = row("ga", wA, true), row("gb", wB, true)
    C.order[#C.order + 1] = rA
    C.order[#C.order + 1] = rB
    local counts = { p = 0, n = 0, y = 0, x = 0 }
    counts.del, counts.sdel = 0, 0
    _G.Nucleus_TabKeysCount = function() return tostring(counts.p), tostring(counts.n), "true", "0", tostring(counts.y), tostring(counts.x), "0",
        tostring(counts.del), tostring(counts.sdel) end
    local screenOpen, zs = true, nil
    local poll = G._poll
    G._poll = function(host) if host == "settings" then return nil end return screenOpen and {} or nil end
    ModRef = { GetSharedVariable = function() return zs end, SetSharedVariable = function() end }
    FindAllOf = function() return {} end
    T._GK.last = nil
    ok(T._keyedGame() == nil and T._markerGame() == rA, "59 game keys: a marker row with onReset on createServer is found without a bar")
    local loopFn = nil
    LoopInGameThreadWithDelay = function(_, fn) loopFn = fn return 43 end
    T._ensureGameKeys()
    ok(type(loopFn) == "function", "59 game keys: the loop starts for a marker row alone")
    T._gkTick() -- the baseline
    counts.y = 1; T._gkTick()
    ok(table.concat(resets, ",") == "gb:keys", "59 GAMEMARKY keys: Y resets the row whose widget has a focused descendant", table.concat(resets, ","))
    wB.focused = false
    counts.y = 2; T._gkTick()
    ok(#resets == 1 and T._S.gameYNone >= 1, "59 game keys: no focused marker row: Y resets nothing")
    wB.focused = true
    rB.markerOn = false
    counts.y = 3; T._gkTick()
    ok(#resets == 1, "59 game keys: the focused row's dot is hidden: nothing")
    rB.markerOn = true
    zs = "105"; counts.y = 4; T._gkTick(); zs = nil
    ok(#resets == 1 and T._S.gameDropWhy:find("window", 1, true) ~= nil, "59 game keys: Y dropped while a core window is open")
    -- X with a reset bar on the screen: the confirm on the next UI tick, over createServer, returnTo the selected tab
    local confirms = {}
    T._confirm = function(spec) confirms[#confirms + 1] = spec end
    local tabW = { __alive = true }
    local bar = { kind = "tabs", id = "gr", keys = true, visible = true, removed = false, selected = "enemies", place = { host = "createServer" },
        tabs = { { id = "match", label = "MATCH" }, { id = "enemies", label = "ENEMIES" } }, handle = {},
        items = { { tabId = "match" }, { tabId = "enemies", ref = tabW } }, onSelect = function() end,
        onReset = function(_, tab) resets[#resets + 1] = "bar:" .. tab end }
    table.insert(C.order, 1, bar)
    T._GK.last = nil
    T._gkTick() -- a fresh baseline with the bar
    counts.x = 1; T._gkTick()
    ok(#confirms == 0 and T._GK.pendingReset == bar, "59 game keys: X asks for the confirm (not opened inside the key loop)")
    T._uiDispatch()
    local sp = confirms[1]
    ok(sp and sp.n == 2 and sp.tabId == "enemies" and sp.label == "ENEMIES" and sp.host == "createServer" and sp.item and sp.item.ref == tabW,
        "59 GAMETABRESET 2: the confirm opens on the UI tick, over createServer, the selected tab to return to", sp and sp.n)
    sp.onReset()
    ok(resets[#resets] == "bar:enemies", "59 game keys: RESET TAB runs the bar's onReset(h, tab)")
    rA.markerOn, rB.markerOn = false, false
    counts.x = 2; T._gkTick(); T._uiDispatch()
    ok(#confirms == 1 and T._GK.pendingReset == nil, "59 game keys: X with no dot shown opens nothing")
    rA.markerOn = true
    screenOpen = false; counts.x = 3; T._gkTick(); screenOpen = true; T._uiDispatch()
    ok(#confirms == 1, "59 game keys: X dropped while the screen is closed")
    counts.x = 4; T._gkTick(); T._uiDispatch()
    ok(#confirms == 2 and confirms[2].n == 1, "59 game keys: X with one dot: the confirm says 1", confirms[2] and confirms[2].n)
    -- UI design system story 38: Delete resets the focused marker row (as Y), Shift+Delete asks for the confirm (as X)
    rA.markerOn, rB.markerOn = true, true
    wB.focused = true
    local nr = #resets
    counts.del = 1; T._gkTick()
    ok(#resets == nr + 1 and resets[#resets] == "gb:keys", "38 game keys: Delete resets the focused marker row", resets[#resets])
    zs = "105"; counts.del = 2; T._gkTick(); zs = nil
    ok(#resets == nr + 1, "38 game keys: Delete dropped while a core window is open")
    local nc = #confirms
    counts.sdel = 1; T._gkTick(); T._uiDispatch()
    ok(#confirms == nc + 1 and confirms[#confirms].tabId == "enemies", "38 game keys: Shift+Delete opens the tab reset confirm", #confirms - nc)
    counts.sdel = 2; screenOpen = false; T._gkTick(); screenOpen = true; T._uiDispatch()
    ok(#confirms == nc + 1, "38 game keys: Shift+Delete dropped while the screen is closed")
    -- the key loop remembers the focused marker row, so a hint click (focus moved to the hint) still resets it
    C.els = C.els or {}
    C.els["ga"], C.els["gb"] = rA, rB
    rA.markerOn, rB.markerOn = true, true
    wB.focused = true
    T._gkTick()
    wB.focused = false
    local nl = #resets
    ok(T._resetLastRow("createServer") == true and resets[#resets] == "gb:keys" and #resets == nl + 1, "39 resetLastRow: the remembered row resets", resets[#resets])
    ok(T._resetLastRow("menu") == false, "39 resetLastRow: another host: false")
    rB.markerOn = false
    ok(T._resetLastRow("createServer") == false and #resets == nl + 1, "39 resetLastRow: its dot hidden: false")
    rB.markerOn = true
    zs = "105"
    ok(T._resetLastRow("createServer") == false and #resets == nl + 1, "39 resetLastRow: dropped while a core window is open")
    zs = nil
    rB.removed = true
    ok(T._resetLastRow("createServer") == false, "39 resetLastRow: a removed row: false")
    rB.removed = false
    -- askReset: the confirm asked for, opened on the next UI tick
    T._GK.pendingReset = nil
    ok(T._askReset(bar) == true and T._GK.pendingReset == bar, "39 askReset: asks for the confirm")
    T._GK.pendingReset = nil
    zs = "105"
    ok(T._askReset(bar) == false and T._GK.pendingReset == nil, "39 askReset: dropped while a core window is open")
    zs = nil
    rA.markerOn, rB.markerOn = false, false
    ok(T._askReset(bar) == false, "39 askReset: no dot shown: false")
    rA.markerOn, rB.markerOn = true, true
    local plain = { kind = "tabs", id = "plain", visible = true, removed = false, place = { host = "createServer" } }
    ok(T._askReset(plain) == false and T._askReset(nil) == false, "39 askReset: a bar without onReset, nil: false")
    -- an older DLL (seven values): no Delete counts, nothing breaks
    _G.Nucleus_TabKeysCount = function() return tostring(counts.p), tostring(counts.n), "true", "0", tostring(counts.y), tostring(counts.x), "0" end
    T._GK.last = nil; T._gkTick()
    local okOld = pcall(T._gkTick)
    ok(okOld, "38 game keys: a DLL without the Delete counts: no raise")
    _G.Nucleus_TabKeysCount = function() return tostring(counts.p), tostring(counts.n), "true", "0", tostring(counts.y), tostring(counts.x), "0",
        tostring(counts.del), tostring(counts.sdel) end
    T._GK.last = nil; T._gkTick()
    -- LB/RB still step the bar as in story 55
    counts.n = 1; T._gkTick()
    ok(bar.selected == "match", "59 game keys: E still steps the bar (55's behaviour)", bar.selected)
    for i = #C.order, 1, -1 do C.order[i] = nil end
    G._poll, C.valid, X._inHook, T._confirm = poll, okV, inHook, nil
end

-- Core story 59: a marker row alone (no tab bar) starts the loop from the UI poll; LB/RB presses then do nothing.
do
    local C = require("nucleus.ui.common")
    local G = require("nucleus.ui.game")
    local X = require("nucleus.ui.text")
    for i = #C.order, 1, -1 do C.order[i] = nil end
    local okV, inHook, poll = C.valid, X._inHook, G._poll
    C.valid = function(o) return type(o) == "table" and o.__alive == true end
    X._inHook = function() return false end
    G._poll = function(host) if host == "settings" then return nil end return {} end
    ModRef = { GetSharedVariable = function() return nil end, SetSharedVariable = function() end }
    FindAllOf = function() return {} end
    local w = { __alive = true, IsValid = function() return true end, HasFocusedDescendants = function() return false end }
    C.order[1] = { kind = "row", id = "mo", marker = true, markerOn = true, attached = true, visible = true, removed = false,
        place = { host = "createServer" }, ref = w, handle = { id = "mo" }, onReset = function() end }
    local counts = { p = 0, n = 0 }
    _G.Nucleus_TabKeysCount = function() return tostring(counts.p), tostring(counts.n), "true", "0", "0", "0" end
    T._GK.loop, T._GK.last, T._GK.pendingReset = nil, nil, nil
    local started = 0
    LoopInGameThreadWithDelay = function() started = started + 1 return 44 end
    T._uiDispatch()
    ok(started == 1 and T._GK.loop == 44, "59 game keys: the UI poll starts the loop for a marker row alone (no tab bar)", started)
    local keys0 = T._S.gameKeys
    T._gkTick() -- the baseline
    counts.p, counts.n = 3, 5
    local okT, err = pcall(T._gkTick)
    ok(okT and T._S.gameKeys == keys0, "59 game keys: no bar: LB/RB presses step nothing and don't raise", okT and (T._S.gameKeys - keys0) or err)
    for i = #C.order, 1, -1 do C.order[i] = nil end
    T._GK.loop, T._GK.last = nil, nil
    C.valid, X._inHook, G._poll = okV, inHook, poll
end

-- CGS story 23 (core 0.41.0): a game tab bar's count is what is drawn: a marker row whose widget chain is drawn counts,
-- a row in core's collapsed stash (another tab's) doesn't, and T._extraCount adds the host's grid dots; a window bar
-- counts as before (no drawn check, no extra).
do
    local C = require("nucleus.ui.common")
    local X = require("nucleus.ui.text")
    C.bind{ mod = "TestMod", log = { warn = function() end, debug = function() end, info = function() end },
        ref = function() return 7 end, deref = function(h) return h end, free = function() end, micros = function() return 10 ^ 9 end }
    for i = #C.order, 1, -1 do C.order[i] = nil end
    local okV = C.valid
    C.valid = function(o) return type(o) == "table" and o.__alive == true end
    local function W(vis, parent)
        return { __alive = true, vis = vis, parent = parent, IsValid = function() return true end,
            GetVisibility = function(self) return self.vis end, GetParent = function(self) return self.parent end }
    end
    local box = W(0, W(3, nil))              -- VerticalBox_202 in the panel, drawn
    local stash = W(1, W(0, nil))            -- core's collapsed stash on the root canvas
    local function row(id, parent, host)
        return { kind = "row", id = id, marker = true, markerOn = true, attached = true, visible = true, removed = false,
            place = { host = host or "createServer" }, ref = W(0, parent), handle = { id = id }, onReset = function() end }
    end
    local shown, stashed = row("r-cold", box), row("r-enemyDamage", stash)
    C.order[1], C.order[2] = shown, stashed
    local gbar = { kind = "tabs", id = "tabs", removed = false, place = { host = "createServer" }, gameTabs = {} }
    local wbar = { kind = "tabs", id = "wtabs", removed = false, place = { host = "createServer" } }
    ok(T.count(gbar) == 1, "23 TABCOUNT: a game bar counts the drawn row only (the stashed one is another tab's)", T.count(gbar))
    ok(T.count(wbar) == 2, "23: a bar without gameTabs counts as before (no drawn check)", T.count(wbar))
    stashed.ref = W(0, box)
    ok(T.count(gbar) == 2, "23: the row back in the box counts again", T.count(gbar))
    local hosts = {}
    T._extraCount[#T._extraCount + 1] = function(host) hosts[#hosts + 1] = host return 3 end
    local n5 = T.count(gbar)
    ok(n5 == 5 and hosts[1] == "createServer" and #hosts == 1, "23: a game bar adds T._extraCount's grid dots of its host", n5)
    local n2 = T.count(wbar)
    ok(n2 == 2 and #hosts == 1, "23: a window bar asks no extra count", n2)
    T._extraCount[#T._extraCount] = function() error("boom") end
    ok(T.count(gbar) == 2, "23: an extra count that throws adds nothing", T.count(gbar))
    T._extraCount[#T._extraCount] = nil
    ok(T._drawnWidget(nil) == false and T._drawnWidget(W(2, nil)) == false and T._drawnWidget(W(4, W(3, nil))) == true,
        "23: drawnWidget: nil, Hidden, a drawn chain")
    for i = #C.order, 1, -1 do C.order[i] = nil end
    C.valid = okV
    local _ = X
end

-- UI design system story 3 (CW 1): Escape / the gamepad's B on a game screen runs its hint bar's back once per press,
-- never while a text box types (now or on the tick before), a core window is (or was just) open, the bar isn't drawn
-- or the screen is closed; a DLL without the back count changes nothing.
do
    local C = require("nucleus.ui.common")
    local G = require("nucleus.ui.game")
    local X = require("nucleus.ui.text")
    C.bind{ mod = "TestMod", log = { warn = function() end, debug = function() end, info = function() end },
        ref = function(o) return o end, deref = function(h) return h end, free = function() end, micros = function() return 10 ^ 9 end }
    for i = #C.order, 1, -1 do C.order[i] = nil end
    local okV, inHook, poll = C.valid, X._inHook, G._poll
    C.valid = function(o) return type(o) == "table" and o.__alive == true end
    X._inHook = function() return false end
    local screenOpen, zs, drawn, settingsOpen = true, nil, true, false
    G._poll = function(host) if host == "settings" then return settingsOpen and {} or nil end return screenOpen and { GetFullName = function() return "CreateServer_C /Engine/Transient.CS_1" end } or nil end
    ModRef = { GetSharedVariable = function() return zs end, SetSharedVariable = function() end }
    -- the game's preset name box: an EditableTextBox instance; focused = typing
    local nameBox = { __alive = true, focused = false, GetFullName = function() return "EditableTextBox /Engine/Transient.CS_1.WidgetTree.NameBox" end,
        HasKeyboardFocus = function(self) return self.focused end }
    local template = { __alive = true, GetFullName = function() return "EditableTextBox /Game/Graphics/MainMenu/CreateServer.CreateServer_C:WidgetTree.NameBox" end,
        HasKeyboardFocus = function() error("never asked: a template isn't an instance") end }
    FindAllOf = function(cls) if cls == "EditableTextBox" then return { template, nameBox } end return {} end
    local backs = 0
    local bar = { id = "cgs-hints", back = function() backs = backs + 1 end }
    T._gameBack = {
        any = function() return "createServer" end,
        bar = function() return drawn and bar or nil end,
        fire = function(b) b.back() return true end,
    }
    local counts = { back = 0 }
    _G.Nucleus_TabKeysCount = function() return "0", "0", "true", "0", "0", "0", tostring(counts.back) end
    T._GK.loop, T._GK.last, T._GK.pendingReset = nil, nil, nil
    T._GK.winNow, T._GK.winPrev, T._GK.typNow, T._GK.typPrev = nil, nil, nil, nil
    local started = 0
    LoopInGameThreadWithDelay = function() started = started + 1 return 45 end
    T._uiDispatch()
    ok(started == 1, "story 3 game back: the UI poll starts the key loop for a game hint bar with back alone", started)
    T._gkTick() -- the baseline
    counts.back = 1; T._gkTick()
    ok(backs == 1, "story 3 GAMEESC: one Escape (or B) runs back once", backs)
    counts.back = 3; T._gkTick()
    ok(backs == 2, "story 3 game back: two presses in one tick are one back", backs)
    T._gkTick()
    ok(backs == 2, "story 3 game back: no new press, no back")
    -- typing: the name box holds focus on the tick before the press (Escape took it away before this tick)
    nameBox.focused = true
    T._gkTick()
    nameBox.focused = false
    counts.back = 4; T._gkTick()
    ok(backs == 2 and T._S.gameBackDropWhy:find("typing", 1, true), "story 3 typing: Escape in the preset name box: back not called", T._S.gameBackDropWhy)
    T._gkTick()
    counts.back = 5; T._gkTick()
    ok(backs == 3, "story 3 game back: after typing, the next press runs back")
    -- a core window open (or closed by this very press)
    zs = "101"; T._gkTick(); zs = nil
    counts.back = 6; T._gkTick()
    ok(backs == 3 and T._S.gameBackDropWhy:find("window", 1, true), "story 3 game back: a press that closed a core window doesn't also go back", T._S.gameBackDropWhy)
    T._gkTick()
    -- the bar not drawn (CONFIGURE closed), the screen closed
    drawn = false
    counts.back = 7; T._gkTick()
    ok(backs == 3 and T._S.gameBackDropWhy:find("not shown", 1, true), "story 3 game back: the bar not drawn: nothing")
    drawn = true
    screenOpen = false
    counts.back = 8; T._gkTick()
    screenOpen = true
    ok(backs == 3, "story 3 game back: the screen closed: nothing")
    -- the Settings overlay open (key rebinding): dropped, named
    T._gkTick()
    local b0 = T._S.gameBacks
    settingsOpen = true
    counts.back = 9; T._gkTick()
    settingsOpen = false
    ok(backs == 3 and T._S.gameBacks == b0 and T._S.gameBackDropWhy:find("Settings", 1, true), "story 3 game back: the Settings overlay open: dropped", T._S.gameBackDropWhy)
    -- a core window open now (<core>.ui.screenOpenZ holds a z): dropped, named
    T._gkTick()
    zs = "107"
    counts.back = 10; T._gkTick()
    zs = nil
    ok(backs == 3 and T._S.gameBacks == b0 and T._S.gameBackDropWhy:find("window", 1, true), "story 3 game back: a core window open: dropped", T._S.gameBackDropWhy)
    T._gkTick(); T._gkTick()
    -- story 50: a bar whose back is the game's button: Escape and B are dropped with a named reason, and logged
    local dbg = {}
    local okLog = C.log
    C.log = { warn = function() end, info = function() end, debug = function(f, ...) dbg[#dbg + 1] = string.format(f, ...) end }
    bar.gameButton = "Create_3"
    local b1 = backs
    counts.back = 11; T._gkTick()
    ok(backs == b1 and T._S.gameBackDropWhy:find("game's own button", 1, true) and dbg[#dbg] and dbg[#dbg]:find("game back dropped", 1, true),
        "story 50 game back: Escape with a gameButton bar is dropped and the debug line names why", dbg[#dbg])
    bar.gameButton = nil
    counts.back = 12; T._gkTick()
    ok(backs == b1 + 1 and dbg[#dbg]:find("game back fired", 1, true), "story 50 game back: a function bar fires and logs it", dbg[#dbg])
    C.log = okLog
    -- a DLL without the back count (six values): nothing, never an error
    _G.Nucleus_TabKeysCount = function() return "0", "0", "true", "0", "0", "0" end
    T._GK.last = nil
    T._gkTick()
    local okT = pcall(T._gkTick)
    ok(okT and backs == b1 + 1, "story 3 game back: an older DLL (no back count): Escape stays the game's")
    -- the pure drop rules
    ok(T._backDropWhy({ screenOpen = true, drawn = true }) == nil, "back drop: nothing in the way: runs")
    ok(T._backDropWhy({ screenOpen = true, drawn = true, typPrev = true }) ~= nil and T._backDropWhy({ screenOpen = true, drawn = true, winPrev = true }) ~= nil
        and T._backDropWhy({ screenOpen = true, drawn = true, settings = true }) ~= nil, "back drop: typing before, a window before, the Settings overlay: dropped")
    T._gameBack = nil
    T._GK.loop, T._GK.last = nil, nil
    for i = #C.order, 1, -1 do C.order[i] = nil end
    C.valid, X._inHook, G._poll = okV, inHook, poll
end

-- ---------------------------------------------------------------- story 50: back = { gameButton }
do
    local C = require("nucleus.ui.common")
    local G = require("nucleus.ui.game")
    local HP = "nucleus.ui.hints.create"
    local fn = function() end
    local f1, g1, k1 = HI._validGameBack(fn, HP)
    ok(f1 == fn and g1 == nil and k1 == nil, "story 50: a function back is as before")
    local f2, g2, k2 = HI._validGameBack({ gameButton = "Create_3", fallback = fn }, HP)
    ok(f2 == nil and g2 == "Create_3" and k2 == fn, "story 50: a name and a fallback")
    ok(select(2, HI._validGameBack({ gameButton = fn }, HP)) == fn, "story 50: a resolver")
    raises(function() HI._validGameBack(true, HP) end, "back must be a function on a game screen (a click on BACK calls it), got boolean", "story 50 bad: true")
    raises(function() HI._validGameBack(nil, HP) end, "back must be a function on a game screen", "story 50 bad: nil")
    raises(function() HI._validGameBack({}, HP) end, "back.gameButton must be a property name", "story 50 bad: empty table")
    raises(function() HI._validGameBack({ gameButton = "" }, HP) end, "back.gameButton is 0 bytes, 1 to 64 allowed", "story 50 bad: empty name")
    raises(function() HI._validGameBack({ gameButton = ("x"):rep(65) }, HP) end, "back.gameButton is 65 bytes", "story 50 bad: long name")
    raises(function() HI._validGameBack({ gameButton = 5 }, HP) end, "back.gameButton must be a property name (string) or a resolver", "story 50 bad: number")
    raises(function() HI._validGameBack({ gameButton = "A", fallback = "x" }, HP) end, "back.fallback must be a function or nil, got 'x'", "story 50 bad: fallback")
    raises(function() HI._validGameBack({ gameButton = "A", other = 1 }, HP) end, "unknown key 'other' in back (valid: fallback, gameButton)", "story 50 bad: unknown key")

    local warns, debugs = {}, 0
    C.bind{ mod = "TestMod", log = { warn = function(f, ...) warns[#warns + 1] = string.format(f, ...) end, debug = function() debugs = debugs + 1 end, info = function() end },
        ref = function(o) return o end, deref = function(h) return h end, free = function() end, micros = function() return 10 ^ 9 end }
    local poll, alive, drawn = G._poll, C.alive, T._drawnWidget
    local screen, shown, clicks = nil, true, 0
    local btn = { OnClicked = { Broadcast = function() clicks = clicks + 1 end } }
    G._poll = function() return screen end
    C.alive = function(o) return o ~= nil and o.__dead ~= true end
    T._drawnWidget = function() return shown end
    local fb = 0
    local function mk(gb, withFallback) return { id = "b50", host = "createServer", handle = {}, gameButton = gb, fallback = withFallback and function() fb = fb + 1 end or nil } end
    screen = { Create_3 = btn, Dead = { __dead = true, OnClicked = btn.OnClicked }, Plain = {} }
    local bar = mk("Create_3", true)
    ok(HI._gameBackFire(bar) and clicks == 1 and fb == 0 and #warns == 0, "story 50: the named button is pressed, no fallback", clicks)
    local rb = mk(function(s) return s.Create_3 end)
    HI._gameBackFire(rb)
    ok(clicks == 2, "story 50: a resolver's widget is pressed")
    local missing = mk("Nope", true)
    HI._gameBackFire(missing); HI._gameBackFire(missing)
    ok(clicks == 2 and fb == 2 and #warns == 1, "story 50: a missing button: one WARN, the fallback each time", #warns)
    local dead = mk("Dead", false)
    HI._gameBackFire(dead)
    ok(clicks == 2 and #warns == 2 and warns[2]:find("not a live object", 1, true), "story 50: a dead button: WARN, no fallback, nothing escapes", warns[2])
    shown = false
    HI._gameBackFire(mk("Create_3", true))
    ok(clicks == 2 and fb == 3 and warns[3]:find("not shown", 1, true), "story 50: a hidden button is not pressed", warns[3])
    shown = true
    HI._gameBackFire(mk(function() error("boom") end, true))
    ok(fb == 4 and warns[4]:find("resolver raised", 1, true), "story 50: a throwing resolver", warns[4])
    HI._gameBackFire(mk(function() return nil end, true))
    ok(fb == 5, "story 50: a resolver answering nil")
    HI._gameBackFire(mk("Plain", true)) -- a widget with no OnClicked: the broadcast raises, caught
    ok(fb == 6, "story 50: a non-button widget (no OnClicked)")
    screen = nil
    HI._gameBackFire(mk("Create_3", true))
    ok(fb == 7 and clicks == 2, "story 50: the screen closed")
    local okT = pcall(HI._gameBackFire, mk("Create_3", true) )
    ok(okT, "story 50: nothing escapes")
    local plain, called = mk(nil), 0
    plain.back = function() called = called + 1 end
    HI._gameBackFire(plain)
    ok(called == 1, "story 50: a function back runs as before")
    G._poll, C.alive, T._drawnWidget = poll, alive, drawn
end

print(string.format("tabs_test: %d passed, %d failed", pass, failN))
if failN > 0 then os.exit(1) end
