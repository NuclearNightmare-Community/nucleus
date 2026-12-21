-- Unit tests for lua/pkg/util.lua (core v0 story 80): firstLine, quote, alive (the type gate), offGameThread, try, tryOnce
-- and the gen-counted loop, against stubbed UE4SS globals.
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/util_test.lua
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

local U = require("nucleus.util")

ok(U.firstLine("a\nb") == "a" and U.firstLine(12) == "12" and U.firstLine(nil) == "nil" and U.firstLine("") == "", "firstLine")
ok(U.quote(("x"):rep(100)) == ("x"):rep(64), "quote: 64 byte cap")
ok(U.quote("a\1b\255c") == "a?b?c", "quote: unprintable bytes", U.quote("a\1b\255c"))
ok(U.quote(nil) == "nil" and U.quote({}):sub(1, 6) == "table:", "quote: any value")

-- alive: tables stand in for userdata (isUObject replaced).
local function obj(ty, valid) return { type = function() return ty end, IsValid = function() return valid end } end
U.isUObject = function(v) return type(v) == "table" and v.type ~= nil end
local garbage = {}
local ksl_cdo = obj("UObject", true)
local ksl_fn = obj("UFunction", true)
local calls = 0
local callImpl = function(_, cdo, o) calls = calls + 1; if cdo ~= ksl_cdo then return "wrong cdo" end return not garbage[o] end
setmetatable(ksl_fn, { __call = function(...) return callImpl(...) end })
local findAny = true
_G.StaticFindObject = function(p)
    if not findAny then return nil end
    if p == "/Script/Engine.KismetSystemLibrary:IsValid" then return ksl_fn end
    if p == "/Script/Engine.Default__KismetSystemLibrary" then return ksl_cdo end
end
local a = obj("AActor", true)
ok(U.alive(a) == true, "alive: a live actor")
ok(U.alive(nil) == false and U.alive(5) == false and U.alive("x") == false, "alive: not an object")
ok(U.alive(obj("RemoteUnrealParam", true)) == false, "alive: the type gate refuses an unknown wrapper type")
ok(U.alive(obj("AActor", false)) == false, "alive: an invalid address")
garbage[a] = true
ok(U.alive(a) == false, "alive: marked garbage (the UFunction check)")
garbage[a] = nil
local before = calls
U.alive(a); U.alive(a)
ok(calls == before + 2, "alive: one UFunction call each, the KSL objects cached")
local warns = {}
U.bind({ warn = function(fmt, ...) warns[#warns + 1] = fmt:format(...) end })
callImpl = function() error("kaboom\nmore", 0) end
ok(U.alive(a) == false and U.alive(a) == false, "alive: a raise answers not alive")
ok(#warns == 1 and warns[1]:find("kaboom", 1, true) and not warns[1]:find("more", 1, true), "alive: logged once, first line only", #warns)
findAny = false
ksl_fn.IsValid = function() return false end
ksl_cdo.IsValid = function() return false end
ok(U.alive(a) == false, "alive: the KSL objects gone -> not alive, no raise")

-- offGameThread
ok(U.offGameThread() == false, "offGameThread: no native")
_G.Nucleus_Deref = function() error("Nucleus_Deref refused: called off the game thread") end
ok(U.offGameThread() == true, "offGameThread: refused")
_G.Nucleus_Deref = nil

-- try, tryOnce
ok(U.try(function(x) return x * 2 end, 4) == 8, "try: returns the first value")
ok(U.try(function() error("x") end) == nil, "try: nil on a raise")
local lw = {}
local log = { warn = function(fmt, ...) lw[#lw + 1] = fmt:format(...) end }
ok(U.tryOnce("k", log, function() error("one\ntwo", 0) end) == nil and U.tryOnce("k", log, function() error("again") end) == nil, "tryOnce: nil on a raise")
ok(#lw == 1 and lw[1]:find("one", 1, true) and not lw[1]:find("two", 1, true), "tryOnce: one warning per key", #lw .. " " .. tostring(lw[1]))
ok(U.tryOnce("k2", nil, function() return 7 end) == 7, "tryOnce: the value")

-- loop
local registered, cancelled = {}, {}
_G.LoopInGameThreadWithDelay = function(ms, fn) registered[#registered + 1] = { ms = ms, fn = fn }; return #registered end
_G.CancelDelayedAction = function(h) cancelled[#cancelled + 1] = h end
local st, ticks = {}, 0
ok(U.loop(500, st, function() ticks = ticks + 1 end) == true and st.running and registered[1].ms == 500, "loop: starts")
registered[1].fn()
ok(ticks == 1, "loop: ticks")
ok(U.loop(500, st, function() ticks = ticks + 10 end) == true, "loop: restart")
registered[1].fn()
ok(ticks == 1 and cancelled[1] == 1, "loop: the old generation cancels itself and does not tick", ticks)
registered[2].fn()
ok(ticks == 11, "loop: the new generation ticks")
U.stopLoop(st)
ok(st.running == false and cancelled[#cancelled] == 2, "stopLoop: cancels the handle")
registered[2].fn()
ok(ticks == 11, "stopLoop: a late tick does nothing")
_G.LoopInGameThreadWithDelay = function() error("no loop\nhere", 0) end
local okL, why = U.loop(1, st, function() end)
ok(okL == false and why == "no loop" and st.running == false, "loop: a failed registration reports its first line", why)

-- strict: a registration without an integer handle is a failure and never works
local calls2 = 0
_G.LoopInGameThreadWithDelay = function(ms, fn) registered[#registered + 1] = { ms = ms, fn = fn } return true end
local st2 = {}
local okS, whyS = U.loop(5, st2, function() calls2 = calls2 + 1 end, true)
ok(okS == false and st2.running == false and whyS == "LoopInGameThreadWithDelay returned true", "loop strict: no handle is a failure", whyS)
registered[#registered].fn()
ok(calls2 == 0, "loop strict: the failed registration never ticks")
ok(U.loop(5, {}, function() end) == true, "loop lenient: no handle still runs")

print(("util_test: %d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
