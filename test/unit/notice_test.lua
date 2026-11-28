-- Unit tests for core story 59's notice bar (notice.lua), no engine: the validation of level, text, action and width
-- (every rule and its text), the look per level and the empty slot, and the theme's tokens (the mockup's colours, linear
-- as story 41 converts them). The live paths (the fixed slot in every state, the action by click and keys, placement)
-- are in focus_test.lua's story 59 block; the in-game proof is run.ps1 -Scenario menu (marks.lua).
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/notice_test.lua  (here: MiKTeX's texlua)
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

local N = require("nucleus.ui.notice")
local theme = require("nucleus.ui.theme")
local S = require("nucleus.ui.strings")

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function raises(f, text, name)
    local r, e = pcall(f)
    ok(not r and tostring(e):find(text, 1, true) ~= nil, name, r and "no error" or e)
end
local P = "nucleus.ui.notice.create"

-- ---------------------------------------------------------------- level
ok(N._validLevel(nil, P) == "info", "level: nil is info")
for _, l in ipairs({ "info", "warn", "error" }) do ok(N._validLevel(l, P) == l, "level: " .. l) end
raises(function() N._validLevel("x", P) end, P .. ": unknown level 'x' (valid: error, info, warn)", "level: x")
raises(function() N._validLevel(1, P) end, P .. ": unknown level 1 (valid: error, info, warn)", "level: a number")

-- ---------------------------------------------------------------- text
ok(N._validText(nil, P) == "", "text: nil is ''")
ok(N._validText("", P) == "", "text: '' is fine (the empty slot)")
ok(N._validText(("x"):rep(160), P) == ("x"):rep(160), "text: 160 bytes")
ok(N._validText("ÜBER", P) == "ÜBER", "text: UTF-8")
raises(function() N._validText(("x"):rep(161), P) end, P .. ": text is 161 bytes, at most 160", "text: 161 bytes")
raises(function() N._validText(5, P) end, P .. ": text must be a string or nil, got 5", "text: a number")
raises(function() N._validText("a\nb", P) end, P .. ": text has a control byte (one line of plain text)", "text: a newline")
raises(function() N._validText("a\tb", P) end, P .. ": text has a control byte", "text: a tab")
raises(function() N._validText("a\0b", P) end, P .. ": text has a control byte", "text: a NUL")
raises(function() N._validText("a\127", P) end, P .. ": text has a control byte", "text: DEL")
raises(function() N._validText("\xff", P) end, P .. ": text is not valid UTF-8", "text: bad UTF-8")

-- ---------------------------------------------------------------- action
local fn = function() end
ok(N._validAction(nil, P, false) == nil, "action: nil")
local a = N._validAction({ label = "RESUME MODS", onClick = fn }, P, false)
ok(a and a.label == "RESUME MODS" and a.onClick == fn, "action: a copy")
ok(N._validAction(false, P, true) == false, "action: false removes the button (set)")
raises(function() N._validAction(false, P, false) end, P .. ": action must be a table { label, onClick } or nil, got boolean", "action: false at create")
raises(function() N._validAction({}, P, false) end, P .. ": action.label must be a string, got nil", "action: {}")
raises(function() N._validAction({ label = "", onClick = fn }, P, false) end, P .. ": action.label is 0 bytes, 1 to 32 allowed", "action: an empty label")
raises(function() N._validAction({ label = ("L"):rep(33), onClick = fn }, P, false) end, P .. ": action.label is 33 bytes, 1 to 32 allowed", "action: 33 bytes")
raises(function() N._validAction({ label = "GO\n", onClick = fn }, P, false) end, P .. ": action.label has a control byte", "action: a control byte")
raises(function() N._validAction({ label = "GO" }, P, false) end, P .. ": action.onClick must be a function, got nil", "action: no onClick")
raises(function() N._validAction({ label = "GO", onClick = fn, x = 1 }, P, false) end, P .. ": unknown key 'x' in action (valid: label, onClick)", "action: an unknown key")

-- ---------------------------------------------------------------- width
ok(N._validWidth(nil, P) == nil and N._validWidth(160, P) == 160 and N._validWidth(3840, P) == 3840, "width: nil, 160, 3840")
raises(function() N._validWidth(10, P) end, P .. ": width must be an integer from 160 to 3840 or nil, got 10", "width: 10")
raises(function() N._validWidth(3841, P) end, P .. ": width must be an integer from 160 to 3840 or nil, got 3841", "width: 3841")
raises(function() N._validWidth(400.5, P) end, P .. ": width must be an integer from 160 to 3840 or nil, got 400.5", "width: a float")
raises(function() N._validWidth("400", P) end, P .. ": width must be an integer from 160 to 3840 or nil, got '400'", "width: a string")

-- ---------------------------------------------------------------- the look
local function look(level, text, action)
    local bg, ink, icon, empty = N._lookOf({ level = level, text = text, action = action })
    return bg, ink, icon, empty
end
local L = theme.notice.levels
for _, lv in ipairs({ "info", "warn", "error" }) do
    local bg, ink, icon, empty = look(lv, "TEXT", nil)
    ok(bg == L[lv].bg and ink == L[lv].ink and icon == L[lv].icon and empty == false, "look: " .. lv .. "'s background, tint and icon")
end
local bg, _, icon, empty = look("warn", "", nil)
ok(bg.a == 0 and icon == nil and empty == true, "look: '' with no action: the empty slot (nothing drawn)")
_, _, icon, empty = look("warn", "", { label = "GO" })
ok(icon == "warning" and empty == false, "look: '' with an action: drawn (the button needs its slot)")
ok(L.info.icon == "info" and L.warn.icon == "warning" and L.error.icon == "error" and theme.icons.info == "T_Info" and theme.icons.error == "T_Error",
    "look: the icons are core's (info, warning, error)")
-- the mockup's sRGB, linear as story 41 converts it
local function lin(c) return ((c / 255 + 0.055) / 1.055) ^ 2.4 end
local function near(x, hex) return math.abs(x - lin(hex)) < 0.0002 end
ok(near(L.info.bg.r, 0x14) and near(L.info.bg.g, 0x28) and near(L.info.bg.b, 0x3b) and near(L.info.ink.r, 0xb8) and near(L.info.ink.b, 0xf3), "theme: info #14283b / #b8d8f3")
ok(near(L.warn.bg.r, 0x3b) and near(L.warn.bg.g, 0x2f) and near(L.warn.ink.g, 0xdf) and near(L.warn.ink.b, 0xa8), "theme: warn #3b2f14 / #f3dfa8")
ok(near(L.error.bg.g, 0x16) and near(L.error.bg.b, 0x14) and near(L.error.ink.g, 0xb4) and near(L.error.ink.b, 0xaa), "theme: error #3b1614 / #f3b4aa")
ok(near(theme.marker.color.r, 0xe8) and near(theme.marker.color.g, 0xb8) and near(theme.marker.color.b, 0x4a) and theme.marker.color.r == theme.tabs.badge.r,
    "theme: the marker dot #e8b84a, the tab badge's colour")
ok(theme.notice.height == 40 and theme.notice.minWidth == 320 and theme.notice.icon == 24 and theme.marker.column == 16 and theme.marker.dot == 8,
    "theme: notice 40 high, at least 320 wide, a 24-unit icon; the marker column 16, the dot 8")

-- ---------------------------------------------------------------- the confirm's strings (core strings, the capitalization rule)
-- UI design system story 18: buttons and key hints are upper case, a window title is Title Case, a body is sentence case.
for _, k in ipairs({ "resetTab", "cancel", "close", "back", "choose", "confirm", "clear" }) do
    local v = S.CORE.en[k]
    ok(type(v) == "string" and v == v:upper(), "strings: " .. k .. " (a button or hint) is an upper-case core string", v)
end
local function bare(k) return (S.CORE.en[k]:gsub("{%a+}", "")) end -- the {label} / {n} places aside
ok(bare("resetTabTitle") == "Reset Every  Setting to Default?", "strings: resetTabTitle (a window title) is Title Case", S.CORE.en.resetTabTitle)
for _, k in ipairs({ "resetTabBody1", "resetTabBodyN", "showing" }) do
    local v = bare(k)
    ok(v ~= v:upper() and not v:find("%u%u%u"), "strings: " .. k .. " (a body or notice) is sentence case, not upper case", S.CORE.en[k])
end

print(string.format("notice_test: %d passed, %d failed", pass, failN))
if failN > 0 then os.exit(1) end
