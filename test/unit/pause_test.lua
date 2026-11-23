-- Unit tests for Mod Manager v2 story 11 (core.pause, lua/pkg/pause.lua), outside the game: what stage(), enable() and
-- status() return for every answer of the natives (ok, nil + reason, a raised error, a missing native, garbage), that
-- they never raise, check the names before anything reaches the native, and look the native up on every call.
-- The natives and the builders: native/test/apply.tests.ps1 (pause.cases.ps1) and run.ps1 -Scenario bad-input (in game).
-- Run from the repo root with any standalone Lua 5.3 or 5.4 (MiKTeX's texlua is one):  lua test/unit/pause_test.lua
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."

package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.34.0", floor = "0.1.0" } end
table.insert(package.searchers, 2, function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local f = io.open(path, "r")
    if not f then return "\n\tno file " .. path end
    f:close()
    return assert(loadfile(path)), path
end)

local pass, fail = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else fail = fail + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function same(name, want, ...)
    local got = table.pack(...)
    local okS = got.n == want.n
    for i = 1, math.max(got.n, want.n) do if got[i] ~= want[i] then okS = false end end
    local parts = {}
    for i = 1, got.n do parts[i] = tostring(got[i]) end
    ok(okS, name, "got (" .. table.concat(parts, ", ") .. ")")
end
local function P(...) return table.pack(...) end

local M = require("nucleus.pause")
ok(type(M.stage) == "function" and type(M.enable) == "function" and type(M.status) == "function", "the module has stage, enable and status")

-- No natives (an old or missing native part).
_G.Nucleus_PauseStage, _G.Nucleus_PauseEnable, _G.Nucleus_PauseStatus = nil, nil, nil
same("stage: native part missing", P(nil, "native part missing"), M.stage({ "HudClock" }))
same("enable: native part missing", P(nil, "native part missing"), M.enable())
same("status: native part missing", P(nil, "native part missing"), M.status())

-- stage(): the names are checked here, before the native sees anything.
local args, calls = nil, 0
_G.Nucleus_PauseStage = function(...) calls = calls + 1; args = table.pack(...) return "3" end
local r = M.stage({ "HudClock", "WhistleMute", "Waypoints" })
ok(type(r) == "table" and r.mods == 3 and math.type(r.mods) == "integer", "stage: { mods = 3 }")
ok(args.n == 3 and args[1] == "HudClock" and args[2] == "WhistleMute" and args[3] == "Waypoints", "stage: the names reach the native in order, one argument each")
calls = 0
for _, c in ipairs({
    { "nil", nil }, { "a string", "HudClock" }, { "a number", 5 }, { "true", true }, { "a function", print },
    { "empty", {} }, { "257 names", (function() local t = {} for i = 1, 257 do t[i] = "M" .. i end return t end)() },
    { "a hole", { "A", nil, "C" } }, { "a key", { "A", x = "B" } }, { "sparse", { [2] = "B" } },
    { "a number name", { 1 } }, { "an empty name", { "" } }, { "a path", { "..\\x" } }, { "a slash", { "a/b" } },
    { "a leading digit", { "1Mod" } }, { "a space", { "Hud Clock" } }, { "65 bytes", { ("a"):rep(65) } }, { "NUL", { "A\0" } },
    { "twice (case)", { "HudClock", "hudclock" } }, { "a table name", { {} } },
}) do
    local okC, a, b = pcall(M.stage, c[2])
    ok(okC and a == nil and type(b) == "string" and b:find("^bad names: ") ~= nil, "stage(" .. c[1] .. "): nil, bad names ...", tostring(a) .. " " .. tostring(b))
end
ok(calls == 0, "stage: no bad list reaches the native", calls)
do
    local t = {}
    for i = 1, 256 do t[i] = "M" .. i end
    local okC, a = pcall(M.stage, t)
    ok(okC and a and a.mods == 3 and args.n == 256 and args[256] == "M256", "stage: 256 names pass (the cap)")
    t = { ("a"):rep(64) }
    ok(M.stage(t) ~= nil, "stage: a 64-byte name passes")
end
for _, why in ipairs({ "changes staged", "switch staged", "applying", "interrupted", "already paused", "nothing to pause", "file conflict", "too many", "data folder unknown", "error: x" }) do
    _G.Nucleus_PauseStage = function() return nil, why end
    same("stage: nil, " .. why, P(nil, why), M.stage({ "HudClock" }))
end
_G.Nucleus_PauseStage = function() error("Nucleus_PauseStage: argument 1 (Keybinds) is a stock UE4SS mod\nstack", 0) end
same("stage: a raised error becomes nil, error: <first line>", P(nil, "error: Nucleus_PauseStage: argument 1 (Keybinds) is a stock UE4SS mod"), M.stage({ "Keybinds" }))
for _, g in ipairs({ { "a number", function() return 3 end }, { "a negative", function() return "-1" end }, { "a word", function() return "x" end },
    { "nothing", function() end }, { "a table", function() return {} end }, { "nil, a number", function() return nil, 5 end } }) do
    _G.Nucleus_PauseStage = g[2]
    same("stage: garbage (" .. g[1] .. ") is a bad answer", P(nil, "bad answer"), M.stage({ "HudClock" }))
end
-- Looked up on every call.
_G.Nucleus_PauseStage = function() return "1" end
ok(M.stage({ "A" }).mods == 1, "stage: the native is looked up again (hot reload)")

-- enable()
_G.Nucleus_PauseEnable = function(...) args = table.pack(...) return "3", "1" end
r = M.enable("ignored")
ok(args.n == 0, "enable: no argument reaches the native", args.n)
ok(type(r) == "table" and r.mods == 3 and r.missing == 1, "enable: { mods = 3, missing = 1 }")
for _, why in ipairs({ "not paused", "record unreadable", "changes staged", "switch staged", "applying", "interrupted", "error: y" }) do
    _G.Nucleus_PauseEnable = function() return nil, why end
    same("enable: nil, " .. why, P(nil, why), M.enable())
end
_G.Nucleus_PauseEnable = function() error("boom", 0) end
same("enable: a raised error", P(nil, "error: boom"), M.enable())
_G.Nucleus_PauseEnable = function() return "3" end
same("enable: one count is a bad answer", P(nil, "bad answer"), M.enable())

-- status()
_G.Nucleus_PauseStatus = function(...) args = table.pack(...) return "false", "0", "", "none" end
local s = M.status("ignored")
ok(args.n == 0, "status: no argument reaches the native", args.n)
ok(type(s) == "table" and s.paused == false and s.count == 0 and #s.mods == 0 and s.staged == "none", "status: not paused")
_G.Nucleus_PauseStatus = function() return "true", "3", "HudClock,WhistleMute,Waypoints", "enable" end
s = M.status()
ok(s and s.paused == true and s.count == 3 and s.mods[1] == "HudClock" and s.mods[3] == "Waypoints" and s.staged == "enable", "status: paused, 3 names, enable staged")
for _, st in ipairs({ "pause", "other" }) do
    _G.Nucleus_PauseStatus = function() return "false", "0", "", st end
    ok(M.status().staged == st, "status: staged " .. st)
end
for _, g in ipairs({
    { "paused yes", { "yes", "0", "", "none" } }, { "count word", { "false", "x", "", "none" } }, { "count mismatch", { "true", "2", "A", "none" } },
    { "bad name", { "true", "1", "a/b", "none" } }, { "bad staged", { "false", "0", "", "later" } }, { "mods nil", { "false", "0", nil, "none" } },
    { "too few", { "false", "0" } } }) do
    _G.Nucleus_PauseStatus = function() return table.unpack(g[2], 1, 4) end
    same("status: garbage (" .. g[1] .. ") is a bad answer", P(nil, "bad answer"), M.status())
end
_G.Nucleus_PauseStatus = function() error("bad\nmore", 0) end
same("status: a raised error", P(nil, "error: bad"), M.status())

-- Never raises, whatever the natives do.
_G.Nucleus_PauseStage, _G.Nucleus_PauseEnable, _G.Nucleus_PauseStatus = 1, {}, "x"
ok(pcall(M.stage, { "A" }) and pcall(M.enable) and pcall(M.status), "never raises with non-function natives")
same("a non-function native is missing", P(nil, "native part missing"), M.stage({ "A" }))

print(string.format("pause_test: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
