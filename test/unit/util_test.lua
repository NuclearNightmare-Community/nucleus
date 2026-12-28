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

-- worldPackage: a world's full name to its package path
ok(U.worldPackage("World /Game/Maps/SmallLoweIsland/SmallMap.SmallMap") == "/Game/Maps/SmallLoweIsland/SmallMap", "worldPackage: a stock map")
ok(U.worldPackage("World /Game/Mods/DemoMap/Maps/L_DemoMap.L_DemoMap") == "/Game/Mods/DemoMap/Maps/L_DemoMap", "worldPackage: a map mod")
ok(U.worldPackage("World /Engine/Maps/Entry.Entry") == nil, "worldPackage: outside /Game/")
ok(U.worldPackage(nil) == nil and U.worldPackage(5) == nil and U.worldPackage("") == nil and U.worldPackage("x") == nil, "worldPackage: junk")
ok(U.worldPackage("World /Game/" .. ("a"):rep(U.MAX_WORLD) .. ".a") == nil, "worldPackage: over the cap")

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


-- atomicWrite / recover / readFile on real files (build/unit-util/).
do
    local dir = ROOT .. "/build/unit-util"
    os.execute((package.config:sub(1, 1) == "\\" and 'if not exist "' .. dir:gsub("/", "\\") .. '" mkdir "' .. dir:gsub("/", "\\") .. '"') or ('mkdir -p "' .. dir .. '"'))
    local function put(p, t) local f = assert(io.open(p, "wb")); f:write(t); f:close() end
    local function exists(p) local f = io.open(p, "rb"); if f then f:close() end return f ~= nil end
    local target = dir .. "/a.json"
    local function clean() for _, e in ipairs({ "", ".tmp", ".bak" }) do os.remove(target .. e) end end
    local realRename, realRemove, realOpen = os.rename, os.remove, io.open

    clean()
    ok(U.readFile(target, 100) == nil and select(2, U.readFile(target, 100)) == "missing", "readFile: missing")
    put(target, ("x"):rep(10))
    ok(select(2, U.readFile(target, 5)):find("^larger than 5"), "readFile: over the cap")
    clean()

    ok(U.atomicWrite(target, "one", 100) == true and U.readFile(target, 100) == "one", "atomicWrite: first write")
    ok(U.atomicWrite(target, "two", 100) == true and U.readFile(target, 100) == "two", "atomicWrite: replace")
    ok(not exists(target .. ".tmp") and not exists(target .. ".bak"), "atomicWrite: no .tmp or .bak left")
    ok(U.atomicWrite(nil, "x") == nil and U.atomicWrite(target, 5) == nil, "atomicWrite: bad arguments")

    -- the read-back mismatch: the file the write produced differs from the text (a short write): old file stays, no tmp
    local why
    io.open = function(p, m) -- (the read of the tmp returns another text)
        local f, e = realOpen(p, m)
        if f and m == "rb" and p == target .. ".tmp" then f:close(); put(p, "CORRUPT"); return realOpen(p, m) end
        return f, e
    end
    local okW; okW, why = U.atomicWrite(target, "three", 100)
    io.open = realOpen
    ok(okW == nil and why == "tmp read back differs", "atomicWrite: read-back mismatch", why)
    ok(U.readFile(target, 100) == "two" and not exists(target .. ".tmp"), "atomicWrite: mismatch leaves the old file, no tmp")

    -- a failed rename to .bak / of the tmp: the old file stays
    os.rename = function(a, b) if b:find("%.bak$") then return nil, "Access denied" end return realRename(a, b) end
    okW, why = U.atomicWrite(target, "three", 100)
    os.rename = realRename
    ok(okW == nil and why:find("^rename to %.bak") and U.readFile(target, 100) == "two" and not exists(target .. ".tmp"), "atomicWrite: .bak rename fails", why)
    os.rename = function(a, b) if a:find("%.tmp$") then return nil, "Access denied" end return realRename(a, b) end
    okW, why = U.atomicWrite(target, "three", 100)
    os.rename = realRename
    ok(okW == nil and why:find("^rename tmp") and U.readFile(target, 100) == "two" and not exists(target .. ".bak") and not exists(target .. ".tmp"), "atomicWrite: tmp rename fails, the target is put back", why)

    -- a leftover tmp (killed after writing it) is overwritten by the next write; a stale .bak is replaced
    put(target .. ".tmp", "stale tmp"); put(target .. ".bak", "stale bak")
    ok(U.atomicWrite(target, "four", 100) == true and U.readFile(target, 100) == "four" and not exists(target .. ".tmp") and not exists(target .. ".bak"), "atomicWrite: leftover tmp and stale .bak")

    -- recover: target missing + .bak -> restored; both present -> the target wins; neither -> missing
    clean(); put(target .. ".bak", "old")
    local t, w, how = U.recover(target, 100)
    ok(t == "old" and w == nil and how == "restored" and U.readFile(target, 100) == "old" and not exists(target .. ".bak"), "recover: .bak restored", how)
    put(target .. ".bak", "newer?")
    t, w, how = U.recover(target, 100)
    ok(t == "old" and how == nil, "recover: both present, the target wins")
    clean(); t, w = U.recover(target, 100)
    ok(t == nil and w == "missing", "recover: nothing there")
    clean(); put(target .. ".bak", "old")
    os.rename = function() return nil, "Access denied" end
    t, w, how = U.recover(target, 100)
    os.rename = realRename
    ok(t == "old" and how == "read" and not exists(target), "recover: rename fails, the .bak is read")

    -- text over the cap is refused by name, not as a read-back mismatch; recover refuses bad arguments
    local capOk, capWhy = U.atomicWrite(target, ("x"):rep(11), 10)
    ok(capOk == nil and capWhy == "larger than 10 bytes" and not exists(target .. ".tmp"), "atomicWrite: over the cap", capWhy)
    ok(U.recover(nil, 10) == nil and U.recover(target) == nil, "recover: bad arguments")
    -- from the killed state (target missing, .bak present) a new write wins over the stale .bak on the next read
    clean(); put(target .. ".bak", "old")
    ok(U.atomicWrite(target, "new", 100) == true and U.recover(target, 100) == "new", "atomicWrite: after a kill, the new text wins over the stale .bak")
    clean()

    -- a kill at every step of a replace: the next read finds the old or the new text, never none
    local KILL = {}
    local function step(n, counter) counter.n = counter.n + 1 if counter.n == n then error(KILL, 0) end end
    local killedAt = 0
    for n = 1, 9 do
        clean(); put(target, "old")
        local c = { n = 0 }
        os.rename = function(a, b) step(n, c); local r, e = realRename(a, b); step(n, c); return r, e end
        os.remove = function(p) step(n, c); local r, e = realRemove(p); step(n, c); return r, e end
        local okP, e = pcall(U.atomicWrite, target, "new", 100)
        os.rename, os.remove = realRename, realRemove
        if not okP then
            ok(e == KILL, "kill " .. n .. ": only the simulated kill raised", e)
            killedAt = killedAt + 1
            local got = U.recover(target, 100)
            ok(got == "old" or got == "new", "kill " .. n .. ": the next read finds the old or the new text", got)
        else
            ok(U.readFile(target, 100) == "new", "kill " .. n .. ": no kill reached, the new text is there")
        end
    end
    ok(killedAt >= 4, "the kill test reached the renames and removes", killedAt)
    clean()
end

print(("util_test: %d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
