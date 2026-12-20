-- Unit tests for UI design system story 9's new kinds, no engine: every validation rule and its exact text (the I/O
-- matrix's "Bad ..." rows), the drop-down list's place and size, the filter line's parts and plates, the progress
-- segments, the badge looks per level and theme, the confirm's rules (one at a time) and every new entry point off the
-- game thread. The live paths (the drop-down by mouse and keys, R, the confirm, the themed tooltip) are in
-- focus_test.lua's story 9 block; the in-game proof is run.ps1 -Scenario menu (kinds.lua) and -Scenario bad-input.
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/kinds_test.lua  (here: MiKTeX's texlua)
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
-- the UE4SS globals the modules touch while loading
function NotifyOnNewObject() end
function RegisterHook() return 1, 1 end
function RegisterLoadMapPostHook() end
function StaticFindObject() return { IsValid = function() return false end } end
function FindAllOf() return {} end
function LoopInGameThreadWithDelay() return 1 end
function FName(s) return s end
function FText(s) return { s = s } end
ModRef = { GetSharedVariable = function() return nil end, SetSharedVariable = function() end }

local C = require("nucleus.ui.common")
local DD = require("nucleus.ui.dropdown")
local FL = require("nucleus.ui.filterline")
local BG = require("nucleus.ui.badge")
local PG = require("nucleus.ui.progress")
local SP = require("nucleus.ui.spinner")
local CF = require("nucleus.ui.confirm")
local SC = require("nucleus.ui.screen")
local theme = require("nucleus.ui.theme")

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function raises(f, text, name)
    local r, e = pcall(f)
    ok(not r and tostring(e):find(text, 1, true) ~= nil, name, r and "no error" or e)
end
local logs = {}
local L = { debugEnabled = false }
function L.info() end
function L.debug() end
function L.warn(f, ...) logs[#logs + 1] = string.format(f, ...) end
function L.error(f, ...) logs[#logs + 1] = string.format(f, ...) end
C.bind{ mod = "TestMod", log = L, ref = function() return 1 end, deref = function() return nil end, free = function() end, micros = function() return 0 end }
local function count() local n = 0 for _ in pairs(C.els) do n = n + 1 end return n end
local function bad(f, text, name)
    local before = count()
    raises(f, text, name)
    ok(count() == before, name .. ": nothing created")
end
local fn = function() end

-- ---------------------------------------------------------------- drop-down: Bad drop-down
local DC = "nucleus.ui.dropdown.create: "
local many = {}
for i = 1, 65 do many[i] = "O" .. i end
bad(function() DD.create(5) end, DC .. "expected a table", "dd: not a table")
bad(function() DD.create{ id = "d", options = {}, onChange = fn } end, DC .. "options is empty (1 to 64 options)", "dd: options = {}")
bad(function() DD.create{ id = "d", options = many, onChange = fn } end, DC .. "options has more than 64 entries", "dd: 65 options")
bad(function() DD.create{ id = "d", options = { { text = "A", count = -1 } }, onChange = fn } end, DC .. "options[1].count must be an integer from 0 to 999999 or nil, got -1", "dd: count = -1")
bad(function() DD.create{ id = "d", options = { { text = "A", count = 1000000 } }, onChange = fn } end, DC .. "options[1].count must be an integer from 0 to 999999 or nil, got 1000000", "dd: count too big")
bad(function() DD.create{ id = "d", options = { "A", "B" }, selected = 99, onChange = fn } end, DC .. "selected must be an integer from 1 to 2, got 99", "dd: selected = 99")
bad(function() DD.create{ id = "d", options = { "A" }, onChange = 5 } end, DC .. "onChange must be a function, got 5", "dd: onChange = 5")
bad(function() DD.create{ id = "d", options = { ("x"):rep(300) }, onChange = fn } end, DC .. "options[1] must be a string of 1 to 64 characters, got 300 bytes (at most 256)", "dd: a 300-character text (over the byte bound)")
bad(function() DD.create{ id = "d", options = { { text = ("x"):rep(300) } }, onChange = fn } end, DC .. "options[1].text must be a string of 1 to 64 characters, got 300 bytes (at most 256)", "dd: a 300-character option text")
bad(function() DD.create{ id = "d", options = { { text = "A", z = 1 } }, onChange = fn } end, DC .. "unknown key 'z' in options[1] (valid: count, text)", "dd: an option's unknown key")
bad(function() DD.create{ id = "d", options = { "A" }, onChange = fn, size = 1 } end, DC .. "unknown key 'size' (valid: enabled, id, onChange, options, place, selected, tooltip, width)", "dd: unknown key")
bad(function() DD.create{ id = "d", options = { "A" }, onChange = fn, width = 95 } end, DC .. "width must be an integer from 96 to 1024 or nil, got 95", "dd: width 95")
bad(function() DD.create{ id = "d", options = { "A\tB" }, onChange = fn } end, DC .. "options[1] has a control byte", "dd: a tab")
bad(function() DD.create{ id = "d", options = { "\xff" }, onChange = fn } end, DC .. "options[1] is not valid UTF-8", "dd: bad UTF-8")
-- characters, not bytes: 64 Cyrillic letters (128 bytes) pass validation (refused only for the HUD), 65 don't
local CYR = "\xd0\x96" -- Zhe, 2 bytes
bad(function() DD.create{ id = "d", options = { CYR:rep(64) }, onChange = fn } end, DC .. "drop-downs need a host with a cursor", "dd: 64 Cyrillic characters accepted")
bad(function() DD.create{ id = "d", options = { CYR:rep(65) }, onChange = fn } end, DC .. "options[1] must be a string of 1 to 64 characters, got 65 characters", "dd: 65 Cyrillic characters")
bad(function() DD.create{ id = "d", options = { ("\xe6\x97\xa5"):rep(64) }, onChange = fn } end, DC .. "drop-downs need a host with a cursor", "dd: 64 CJK characters (192 bytes) accepted")
bad(function() DD.create{ id = "d", options = { "A" }, onChange = fn } end, DC .. "drop-downs need a host with a cursor", "dd: on the HUD (no cursor)")
local o = DD._validOptions({ "A", { text = "B", count = 0 }, { text = "C" } }, "p")
ok(#o == 3 and o[1].text == "A" and o[1].count == nil and o[2].count == 0 and o[3].text == "C", "dd: options normalized to { text, count }")
ok(DD._countText({ count = 14 }) == "14" and DD._countText({}) == "", "dd: the count shown")
-- the list: under the control, above near the bottom, 12 shown (it scrolls past)
local lt = theme.themes["polar-night"].dropdown.list
local w, h = DD._listSize(15, 260, lt)
ok(w == 260 - 2 * lt.pad and h == 12 * lt.optionH, "dd: 15 options show 12 (the list scrolls past), the control's width", w .. "x" .. h)
w, h = DD._listSize(3, 260, lt)
ok(h == 3 * lt.optionH, "dd: 3 options show 3")
local x, y, flipped = DD._listPlace({ l = 40, t = 100, r = 300, b = 134 }, 200, 720, 2, 32)
ok(x == 40 and y == 136 and not flipped, "dd: the list under the control")
x, y, flipped = DD._listPlace({ l = 40, t = 600, r = 300, b = 634 }, 200, 720, 2, 32)
ok(y == 600 - 2 - 200 and flipped, "dd: above it when it would leave the screen", y)
x, y, flipped = DD._listPlace({ l = 40, t = 600, r = 300, b = 634 }, 200, nil, 2, 32)
ok(y == 636 and not flipped, "dd: an unknown viewport: under it")

-- ---------------------------------------------------------------- story 15: a choice drawn as a drop-down (pure parts)
-- No new public entry point (choice.create / get / set keep their own bad-input cases); the live swap is focus_test.lua's.
local opts15 = DD._optionsOf({ "A", "B" })
ok(#opts15 == 2 and opts15[1].text == "A" and opts15[2].text == "B" and opts15[1].count == nil, "story 15: a choice's strings as the drop-down's options")
do
    local h15 = setmetatable({}, { __metatable = "element handle" })
    local el15 = { kind = "dropdown", fromChoice = true, id = "k15", handle = h15 }
    C.handleOf[h15] = el15
    ok(C.element(h15, "choice.get", "choice") == el15, "story 15: a drop-down made from a choice is a choice to choice.*")
    raises(function() C.element(h15, "dropdown.get", "dropdown") end, "not a drop-down handle ('k15' is a choice)", "story 15: and never a drop-down to dropdown.*")
    C.handleOf[h15] = nil
    local h15b = setmetatable({}, { __metatable = "element handle" })
    C.handleOf[h15b] = { kind = "dropdown", id = "k15b", handle = h15b }
    raises(function() C.element(h15b, "choice.get", "choice") end, "not a choice handle ('k15b' is a drop-down)", "story 15: a real drop-down is not a choice")
    C.handleOf[h15b] = nil
end

-- ---------------------------------------------------------------- filter line
local FC = "nucleus.ui.filterline.create: "
bad(function() FL.create{ id = "f", shown = 7, total = 6 } end, FC .. "shown (7) is greater than total (6)", "fl: shown 7 of 6")
bad(function() FL.create{ id = "f", shown = 9.5, total = 10 } end, FC .. "shown must be an integer from 0 to 999999, got 9.5", "fl: 9.5")
bad(function() FL.create{ id = "f", shown = 1, total = 2, filters = { ("f"):rep(65) } } end, FC .. "filters[1] must be a string of 1 to 64 characters, got 65 characters", "fl: a 65-character filter")
bad(function() FL.create{ id = "f", shown = 1, total = 2, filters = 5 } end, FC .. "filters must be a list of strings or nil, got 5", "fl: filters = 5")
bad(function() FL.create{ id = "f", shown = 1, total = 2, onClear = 5 } end, FC .. "onClear must be a function or nil, got 5", "fl: onClear = 5")
bad(function() FL.create{ id = "f", shown = -1, total = 2 } end, FC .. "shown must be an integer from 0 to 999999, got -1", "fl: shown -1")
bad(function() FL.create{ id = "f", shown = 1, total = 2, filter = {} } end, FC .. "unknown key 'filter' (valid: filters, id, onClear, place, shown, total)", "fl: unknown key")
local nine = {}
for i = 1, 9 do nine[i] = "F" .. i end
ok(#FL._validFilters(nine, "p") == 9, "fl: 9 filters accepted")
local sixtyfive = {}
for i = 1, 65 do sixtyfive[i] = "F" end
raises(function() FL._validFilters(sixtyfive, "p") end, "p: filters has more than 64 entries", "fl: 65 filters (bounded)")
local parts, plates, more, clears = FL._parts(2, 6, { "CATEGORY: UI" })
ok(parts.pre .. parts.n .. parts.mid .. parts.total .. parts.post == "Showing 2 of 6" and #plates == 1 and more == "" and clears, "fl: Showing 2 of 6, one plate, CLEAR")
parts, plates, more, clears = FL._parts(6, 6, {})
ok(parts.n == "6" and parts.total == "6" and #plates == 0 and not clears, "fl none: Showing 6 of 6, no plates, no CLEAR")
parts, plates, more = FL._parts(1, 9, nine)
ok(#plates == 8 and more == "+1", "fl: 9 filters are 8 plates and +1")
ok(FL._validFilters({ CYR:rep(64) }, "p")[1] == CYR:rep(64), "fl: 64 Cyrillic characters accepted")
bad(function() FL.create{ id = "f", shown = 1, total = 2, filters = { "A", "\xff" } } end, FC .. "filters[2] is not valid UTF-8", "fl: bad UTF-8")
ok(FL._clears({ kind = "filterline", filters = { "A" } }) and not FL._clears({ kind = "filterline", filters = {} }), "fl: CLEAR only with a filter")

-- ---------------------------------------------------------------- badge
local BC = "nucleus.ui.badge.create: "
bad(function() BG.create{ id = "b", text = "A", level = "loud" } end, BC .. "unknown level 'loud' (valid: error, info, neutral, off, warn)", "badge: level")
bad(function() BG.create{ id = "b", text = ("B"):rep(33) } end, BC .. "text must be a string of 1 to 32 characters, got 33 characters", "badge: 33 characters")
bad(function() BG.create{ id = "b", text = "A\nB" } end, BC .. "text has a control byte", "badge: a newline")
ok(BG._validText(CYR:rep(32), "p") == CYR:rep(32), "badge: 32 Cyrillic characters (64 bytes) accepted")
bad(function() BG.create{ id = "b", text = ("B"):rep(129) } end, BC .. "text must be a string of 1 to 32 characters, got 129 bytes (at most 128)", "badge: over the byte bound")
ok(BG._validLevel(nil, "p") == "neutral", "badge: the default level is neutral")
for _, th in ipairs({ "nightmare", "polar-night" }) do
    for _, lv in ipairs({ "neutral", "info", "warn", "error", "off" }) do
        local el = { text = "ok", level = lv, style = { theme = th } }
        local b, look, t = BG._lookOf(el)
        local want = theme.themes[th].badge.levels[lv]
        ok(look.ink == want.ink and look.border == want.border and look.fill == want.fill and t == (b.font.case == "upper" and "OK" or "ok"),
            "badge " .. th .. " " .. lv .. ": the level's colours from tokens, the text in its role's case")
    end
end

-- ---------------------------------------------------------------- progress
local PC = "nucleus.ui.progress.create: "
bad(function() PG.create{ id = "p", value = 1.5 } end, PC .. "value must be a number from 0 to 1, got 1.5", "progress: 1.5")
bad(function() PG.create{ id = "p", value = 0 / 0 } end, PC .. "value must be a number from 0 to 1, got NaN", "progress: NaN")
bad(function() PG.create{ id = "p", value = 1, steps = 11 } end, PC .. "steps must be an integer from 2 to 10 or nil, got 11", "progress: steps 11")
bad(function() PG.create{ id = "p", value = 1, steps = 1 } end, PC .. "steps must be an integer from 2 to 10 or nil, got 1", "progress: steps 1")
bad(function() PG.create{ id = "p", value = 2.5, steps = 3 } end, PC .. "value must be an integer from 0 to 3 (the steps done), got 2.5", "progress: steps 3, value 2.5")
bad(function() PG.create{ id = "p", value = 4, steps = 3 } end, PC .. "value must be an integer from 0 to 3 (the steps done), got 4", "progress: steps 3, value 4")
bad(function() PG.create{ id = "p", value = "0.5" } end, PC .. "value must be a number from 0 to 1, got '0.5'", "progress: a string")
ok(PG._validValue(0.62, nil, "p") == 0.62, "progress: 0.62 is a bar's value")
local segs = PG._segments({ steps = 3, value = 2 })
ok(#segs == 3 and segs[1].done and segs[2].done and not segs[3].done, "progress: steps 3, value 2: two of three segments done")
ok(PG._segments({ value = 0.5 }) == nil, "progress: a bar has no segments")

-- ---------------------------------------------------------------- spinner
bad(function() SP.create{ id = "s", size = 3 } end, "nucleus.ui.spinner.create: unknown key 'size' (valid: id, place)", "spinner: unknown key")

-- ---------------------------------------------------------------- confirm
local CC = "nucleus.ui.confirm.open: "
raises(function() CF.open{ title = ("T"):rep(65), text = "B", onConfirm = fn } end, CC .. "title must be a string of 1 to 64 characters, got 65 characters", "confirm: a 65-character title")
raises(function() CF.open{ title = "T", text = ("b"):rep(401), onConfirm = fn } end, CC .. "text must be a string of 1 to 400 characters, got 401 characters", "confirm: a 401-character text")
raises(function() CF.open{ title = "T", text = "B", cancel = "", onConfirm = fn } end, CC .. "cancel must be a string of 1 to 64 characters, got 0 characters", "confirm: an empty cancel")
raises(function() CF.open{ title = "T", text = "B" } end, CC .. "onConfirm must be a function, got nil", "confirm: no onConfirm")
raises(function() CF.open{ title = "T\tX", text = "B", onConfirm = fn } end, CC .. "title has a control byte", "confirm: a tab in the title")
ok(CF._validText(("\xe6\x97\xa5"):rep(400), "p", "text", 400, true) ~= nil, "confirm: a 400-character CJK text (1200 bytes) accepted")
raises(function() CF.open{ title = "T", text = ("b"):rep(1601), onConfirm = fn } end, CC .. "text must be a string of 1 to 400 characters, got 1601 bytes (at most 1600)", "confirm: over the byte bound")
ok(CF._validText("LINE 1\nLINE 2", "p", "text", 400, true) == "LINE 1\nLINE 2", "confirm: the text may hold newlines")
raises(function() CF.open{ title = "T", text = "B", onConfirm = fn, screen = {} } end, CC .. "screen must be a window handle (screen.open's) or nil, got table", "confirm: a forged screen")
-- design language v1 story 42: the one-button form (cancel = false)
raises(function() CF.open{ title = "T", text = "B", cancel = 5, onConfirm = fn } end, CC .. "cancel must be a string of 1 to 64 characters, nil or false, got 5", "confirm: cancel of a number")
raises(function() CF.open{ title = "T", text = "B", cancel = true, onConfirm = fn } end, CC .. "cancel must be a string of 1 to 64 characters, nil or false, got boolean", "confirm: cancel = true")
raises(function() CF.open{ title = "T", text = "B", cancel = {}, onConfirm = fn } end, CC .. "cancel must be a string of 1 to 64 characters, nil or false, got table", "confirm: cancel of a table")
raises(function() CF.open{ title = "T", text = "B", cancel = "NO" } end, CC .. "onConfirm must be a function, got nil", "confirm: a cancel button and no onConfirm")
raises(function() CF.open{ title = "T", text = "B", cancel = false, onConfirm = 5 } end, CC .. "onConfirm must be a function, got 5", "confirm: one button, onConfirm of a wrong type")
raises(function() CF.open{ title = "T", text = "B", cancel = false, onCancel = fn } end, CC .. "onCancel can't be used with cancel = false (there is no cancel to run it)", "confirm: one button and onCancel")
do
    local seen
    local saved = SC._dialog
    SC._dialog = function(id, spec) seen = spec end
    CF.open{ title = "T", text = "B", confirm = "CLOSE", cancel = false }
    ok(seen and seen.cancel == false and seen.focus == "ok" and seen.ok == "CLOSE", "confirm: cancel = false opens the one-button dialog focused on the button, no onConfirm needed")
    CF.open{ title = "T", text = "B", onConfirm = fn }
    ok(seen and seen.cancel == "CANCEL" and seen.focus == "cancel", "confirm: without cancel = false it is the two-button dialog, CANCEL focused")
    SC._dialog = saved
end
do
    local saved = SC._dialogOpen
    SC._dialogOpen = function() return true end
    raises(function() CF.open{ title = "T", text = "B", onConfirm = fn } end, CC .. "a confirm is already open", "confirm twice: refused")
    SC._dialogOpen = saved
end

-- ---------------------------------------------------------------- off the game thread: every new entry point
_G.Nucleus_Deref = function() error("Nucleus_Deref refused: called off the game thread") end
for _, c in ipairs({ { DD.create, "dropdown.create" }, { DD.get, "dropdown.get" }, { DD.set, "dropdown.set" }, { DD.setOptions, "dropdown.setOptions" },
    { DD.setEnabled, "dropdown.setEnabled" }, { DD.setVisible, "dropdown.setVisible" }, { DD.remove, "dropdown.remove" }, { DD.isShown, "dropdown.isShown" },
    { DD.isOpen, "dropdown.isOpen" }, { DD.close, "dropdown.close" }, { FL.create, "filterline.create" }, { FL.set, "filterline.set" },
    { FL.setVisible, "filterline.setVisible" }, { FL.remove, "filterline.remove" }, { FL.isShown, "filterline.isShown" }, { BG.create, "badge.create" },
    { BG.set, "badge.set" }, { BG.setVisible, "badge.setVisible" }, { BG.remove, "badge.remove" }, { BG.isShown, "badge.isShown" },
    { PG.create, "progress.create" }, { PG.set, "progress.set" }, { PG.setVisible, "progress.setVisible" }, { PG.remove, "progress.remove" },
    { PG.isShown, "progress.isShown" }, { SP.create, "spinner.create" }, { SP.setVisible, "spinner.setVisible" }, { SP.remove, "spinner.remove" },
    { SP.isShown, "spinner.isShown" }, { CF.open, "confirm.open" }, { CF.close, "confirm.close" }, { CF.isOpen, "confirm.isOpen" } }) do
    raises(function() c[1]({}) end, "nucleus.ui." .. c[2] .. " called off the game thread", "off thread: " .. c[2])
end
_G.Nucleus_Deref = nil

print(string.format("kinds_test: %d passed, %d failed", pass, failN))
if failN > 0 then os.exit(1) end
