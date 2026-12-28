-- Unit tests for core.world and core.alive (core story 84): the record (lua/pkg/world.lua encode and decode), core's side
-- (open, load, close) and a dependent's side (bind, get, watch, unwatch) in a second instance of the module, joined by a
-- fake shared-variable table; the LoadMap hook and the 250 ms loop are stubs the test fires by hand. core.alive is
-- ref.alive over util.alive with table fakes. Every row of the story's I/O matrix.
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/world_test.lua
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."

package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.58.0", floor = "0.1.0" } end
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
local function eq(got, want, name) ok(got == want, name, "got " .. tostring(got) .. ", want " .. tostring(want)) end
local function raises(fn, want, name)
    local okC, err = pcall(fn)
    ok(not okC and tostring(err) == want, name, okC and "did not raise" or tostring(err))
end

-- ---------------------------------------------------------------- UE4SS stubs
local shared = {}
ModRef = { GetSharedVariable = function(_, k) return shared[k] end, SetSharedVariable = function(_, k, v) shared[k] = v end }
local hooks, loops, nextHandle = {}, {}, 0
function RegisterLoadMapPostHook(fn) hooks[#hooks + 1] = fn end
function LoopInGameThreadWithDelay(_, fn) nextHandle = nextHandle + 1 loops[nextHandle] = fn return nextHandle end
function CancelDelayedAction(h) loops[h] = nil return true end
local function poll() for h = 1, nextHandle do if loops[h] then loops[h]() end end end
local function running() local n = 0 for _ in pairs(loops) do n = n + 1 end return n end

local KEY = "nucleus.world"
local MENU, TOWER = "/Game/Maps/NewMainMenu", "/Game/Maps/SmallLoweIsland/SmallMap"
local function full(pkg) return "World " .. pkg .. "." .. pkg:match("[^/]+$") end
local function worldParam(fullName) return { get = function() return { GetFullName = function() return fullName end } end } end

local function newLog()
    local L = { warns = {}, errors = {} }
    L.info = function() end
    L.warn = function(fmt, ...) L.warns[#L.warns + 1] = fmt:format(...) end
    L.error = function(fmt, ...) L.errors[#L.errors + 1] = fmt:format(...) end
    return L
end
local function instance() package.loaded["nucleus.world"] = nil return require("nucleus.world") end

local CORE, coreLog, DEP, depLog, netRole
local function newCore()
    CORE, coreLog = instance(), newLog()
    CORE.open({ log = coreLog, get = function(k) return shared[k] end, set = function(k, v) shared[k] = v end })
end
local function newDep(noRole)
    DEP, depLog = instance(), newLog()
    DEP._offGameThread = function() return false end
    DEP.bind({ log = depLog, role = not noRole and function() return netRole end or nil })
end
-- A map load as main.lua does it, then every mod's LoadMap post-hook in registration order (core's first).
local function load_(role, pkg)
    netRole = role
    CORE.load(role, pkg and full(pkg) or nil)
    for _, h in ipairs(hooks) do h(nil, worldParam(pkg and full(pkg) or nil)) end
end
local function reset()
    shared, hooks, loops, nextHandle, netRole = {}, {}, {}, 0, "none"
end
local function recorder(into, tag)
    return function(role, map) into[#into + 1] = (tag and tag .. ":" or "") .. role .. " " .. map end
end
local function joined(t) return table.concat(t, ",") end

-- ---------------------------------------------------------------- the record
do
    local W = instance()
    eq(W.encode(4, "host", TOWER), "4|host|" .. TOWER, "encode")
    eq(W.encode(0, "none", nil), "0|none|", "encode: no world")
    eq(W.encode(1, "boss", "/Engine/x"), "1|none|", "encode: a bad role and map are dropped")
    local r = W.decode("4|host|" .. TOWER)
    ok(r.n == 4 and math.type(r.n) == "integer" and r.role == "host" and r.map == TOWER, "decode")
    r = W.decode("9|client|")
    ok(r.n == 9 and r.map == nil, "decode: no world")
    local bad = { { nil, "missing" }, { 5, "not a string" }, { {}, "not a string" }, { ("1"):rep(513), "over 512 bytes" }, { "", "malformed" },
        { "x|host|/Game/a", "malformed" }, { "1|boss|/Game/a", "malformed" }, { "1|host", "malformed" }, { "1|host|/Engine/a", "malformed" },
        { "1|host|/Game/a b", "malformed" }, { "1|host|/Game/a|x", "malformed" }, { "1234567890123456|host|", "malformed" },
        { "1|host|/Game/" .. ("a"):rep(400), "malformed" }, { "-1|host|", "malformed" }, { "1.5|host|", "malformed" } }
    for i, c in ipairs(bad) do
        local okD, v, why = pcall(W.decode, c[1])
        ok(okD and v == nil and why == c[2], "decode: bad record " .. i, tostring(why))
    end
end

-- ---------------------------------------------------------------- caller mistakes (R16)
do
    reset()
    local W = instance()
    raises(function() W.get() end, "nucleus.world.get: called before connect", "get before connect")
    raises(function() W.watch(print) end, "nucleus.world.watch: called before connect", "watch before connect")
    raises(function() W.unwatch(1) end, "nucleus.world.unwatch: called before connect", "unwatch before connect")
    newCore()
    newDep()
    DEP._offGameThread = function() return true end
    raises(function() DEP.get() end, "nucleus.world.get: called off the game thread", "get off thread")
    raises(function() DEP.watch(print) end, "nucleus.world.watch: called off the game thread", "watch off thread")
    raises(function() DEP.unwatch(1) end, "nucleus.world.unwatch: called off the game thread", "unwatch off thread")
    DEP._offGameThread = function() return false end
    raises(function() DEP.get(1) end, "nucleus.world.get: takes no arguments", "get(1)")
    raises(function() DEP.get(nil) end, "nucleus.world.get: takes no arguments", "get(nil)")
    raises(function() DEP.watch() end, "nucleus.world.watch: fn must be a function, got nil", "watch()")
    raises(function() DEP.watch("fn") end, "nucleus.world.watch: fn must be a function, got string", "watch('fn')")
    raises(function() DEP.watch(print, 2) end, "nucleus.world.watch: takes 1 argument (fn)", "watch(fn, 2)")
    raises(function() DEP.unwatch("1") end, "nucleus.world.unwatch: id must be a number, got string", "unwatch('1')")
    raises(function() DEP.unwatch() end, "nucleus.world.unwatch: id must be a number, got nil", "unwatch()")
    raises(function() DEP.unwatch(1, 2) end, "nucleus.world.unwatch: takes 1 argument (id)", "unwatch(1, 2)")
    eq(DEP.unwatch(1.5), false, "unwatch(1.5)")
    eq(DEP.unwatch(99), false, "unwatch of an unknown id")
    eq(running(), 0, "a refused call starts no poll")
    for _ = 1, DEP.MAX_WATCHES do DEP.watch(function() end) end
    raises(function() DEP.watch(function() end) end, "nucleus.world.watch: 64 watches in this mod, cap 64", "the 65th watch")
end

-- ---------------------------------------------------------------- read; no world (R16)
do
    reset()
    newCore()
    newDep()
    local role, map = DEP.get()
    ok(role == "none" and map == nil, "no world yet: none, nil")
    local seen = {}
    DEP.watch(recorder(seen))
    poll()
    eq(#seen, 0, "no world yet: watchers not called")
    load_("host", TOWER)
    role, map = DEP.get()
    ok(role == "host" and map == TOWER, "a hosted Tower Island match: host and its package path")
    eq(joined(seen), "host " .. TOWER, "called by the hook, in the same frame")
    netRole = "client"
    eq((DEP.get()), "client", "the role is core.net.role()'s at that moment, not the record's")
    netRole = "host"
    load_("none", nil)
    role, map = DEP.get()
    ok(role == "none" and map == nil, "a load that gave no world: none, nil")
    eq(#seen, 1, "a load that gave no world: not called")
    load_("host", TOWER)
    CORE.close()
    netRole = "none"
    role, map = DEP.get()
    ok(role == "none" and map == nil, "core stopped: none, nil")
    poll()
    eq(#seen, 2, "core stopped: not called again")
    newDep(true)
    load_("host", TOWER)
    eq((DEP.get()), "host", "without core.net the record's role")
end

-- ---------------------------------------------------------------- watch (R16)
do
    reset()
    newCore()
    newDep()
    load_("standalone", MENU)
    local seen = {}
    DEP.watch(recorder(seen, "a"))
    DEP.watch(recorder(seen, "b"))
    eq(#seen, 0, "never inside watch")
    eq(running(), 1, "one poll while a watch exists")
    poll()
    eq(joined(seen), "a:standalone " .. MENU .. ",b:standalone " .. MENU, "the current world: once each, in the order added")
    poll() poll()
    eq(#seen, 2, "the same world is not reported twice")
    for i = #seen, 1, -1 do seen[i] = nil end
    for _, l in ipairs({ { "host", TOWER }, { "standalone", MENU }, { "host", TOWER }, { "host", TOWER } }) do
        load_(l[1], l[2])
        poll()
    end
    eq(#seen, 8, "menu, map, menu, same map, the map into itself: one call per load")
    eq(seen[7], "a:host " .. TOWER, "the map straight into itself")
    for i = #seen, 1, -1 do seen[i] = nil end
    load_("standalone", MENU)
    load_("host", TOWER)
    eq(#seen, 4, "two loads between two polls: the hook gives each")
end

-- a watch added before a load and not yet polled: the new world only
do
    reset()
    newCore()
    newDep()
    load_("standalone", MENU)
    local seen = {}
    DEP.watch(recorder(seen))
    load_("host", TOWER)
    poll()
    eq(joined(seen), "host " .. TOWER, "the world changes before the first call: one call, the new world")
end

-- the dependent's hook runs before core's (core was reloaded)
do
    reset()
    newCore()
    newDep()
    load_("standalone", MENU)
    local seen = {}
    DEP.watch(recorder(seen))
    poll()
    local before = DEP.get and shared[KEY]
    newCore() -- core reloads: a new state, the same shared variables
    ok(before == "1|standalone|" .. MENU and shared[KEY] == "1|none|", "a reload keeps the number and clears the world", shared[KEY])
    local function reloadedLoad(role, pkg)
        netRole = role
        for _, h in ipairs(hooks) do h(nil, worldParam(full(pkg))) end -- the dependent's hook first
        CORE.load(role, full(pkg))
    end
    reloadedLoad("host", TOWER)
    eq(#seen, 1, "core's record not there yet: nothing")
    poll()
    eq(joined(seen), "standalone " .. MENU .. ",host " .. TOWER, "the poll delivers it")
    eq(shared[KEY], "2|host|" .. TOWER, "the number rose over the reload")
    reloadedLoad("standalone", MENU)
    eq(#seen, 2, "the old record is not delivered again")
    poll()
    eq(seen[3], "standalone " .. MENU, "then the new one")
    -- a fresh watch, then a load before its first poll: not the previous world
    local late = {}
    DEP.watch(recorder(late))
    reloadedLoad("host", TOWER)
    eq(#late, 0, "the hook never delivers the previous level's record")
    poll()
    eq(joined(late), "host " .. TOWER, "only the new world")
end

-- faulty watchers, unwatch, watch from inside a watcher
do
    reset()
    newCore()
    newDep()
    local good, bad = 0, 0
    DEP.watch(function() bad = bad + 1 error("boom\ntrace", 0) end)
    DEP.watch(function() good = good + 1 end)
    load_("standalone", MENU)
    load_("host", TOWER)
    ok(good == 2 and bad == 2, "a faulty watcher doesn't stop the good one", good .. " " .. bad)
    ok(#depLog.errors == 1 and depLog.errors[1]:find("boom", 1, true) and not depLog.errors[1]:find("trace", 1, true),
        "one ERROR line per faulty watcher, first failure only", #depLog.errors)
    DEP.watch(function() error("other") end)
    poll()
    eq(#depLog.errors, 2, "a second faulty watcher gets its own line")

    reset()
    newCore()
    newDep()
    local calls, a, b, c = {}, nil, nil, nil
    a = DEP.watch(function() calls[#calls + 1] = "a" eq(DEP.unwatch(a), true, "unwatch itself from inside") eq(DEP.unwatch(b), true, "unwatch the next one") end)
    b = DEP.watch(function() calls[#calls + 1] = "b" end)
    c = DEP.watch(function() calls[#calls + 1] = "c" end)
    load_("host", TOWER)
    load_("standalone", MENU)
    eq(joined(calls), "a,c,c", "an unwatched watcher gets no later call")
    eq(DEP.unwatch(a), false, "false for the same id")
    eq(DEP.unwatch(c), true, "true")
    eq(running(), 0, "no watch, no poll")
    local inner = {}
    local outer
    outer = DEP.watch(function() DEP.unwatch(outer) DEP.watch(recorder(inner)) end)
    load_("host", TOWER)
    eq(#inner, 0, "a watch made inside a watcher is not called in that pass")
    eq(running(), 1, "its poll runs")
    poll()
    eq(joined(inner), "host " .. TOWER, "it gets the current world on the next poll")
end

-- a watcher called from the LoadMap hook runs through inHook (core.ui's callDependent); the poll's calls don't
do
    reset()
    newCore()
    newDep()
    local depth, seen = 0, {}
    DEP.bind({ log = depLog, role = function() return netRole end, inHook = function(fn, ...)
        depth = depth + 1
        local r = table.pack(pcall(fn, ...))
        depth = depth - 1
        return table.unpack(r, 1, r.n)
    end })
    load_("standalone", MENU)
    DEP.watch(function() seen[#seen + 1] = depth error("in hook boom", 0) end)
    poll()
    load_("host", TOWER)
    eq(joined(seen), "0,1", "the poll's call plain, the hook's call inside inHook")
    ok(#depLog.errors == 1 and depLog.errors[1]:find("in hook boom", 1, true), "an error through inHook is still logged once", #depLog.errors)
end

-- ---------------------------------------------------------------- bad record (R16)
do
    for i, v in ipairs({ false, 5, ("x"):rep(600), "nonsense" }) do
        reset()
        newCore()
        newDep()
        netRole = "host"
        local seen = 0
        DEP.watch(function() seen = seen + 1 end)
        shared[KEY] = v or nil
        local okG, role, map = pcall(DEP.get)
        ok(okG and role == "host" and map == nil, "bad record " .. i .. " reads as no world", tostring(role))
        poll() poll()
        DEP.get()
        ok(seen == 0 and #depLog.warns == 1, "bad record " .. i .. ": not called, one WARN", #depLog.warns)
    end
end

-- ---------------------------------------------------------------- core's side
do
    reset()
    shared[KEY] = "41|host|" .. TOWER
    newCore()
    eq(shared[KEY], "41|none|", "open continues the stored number")
    CORE.load("standalone", full(MENU))
    eq(shared[KEY], "42|standalone|" .. MENU, "load: one more")
    CORE.load("standalone", full(MENU))
    eq(shared[KEY], "43|standalone|" .. MENU, "the same map: one more")
    CORE.load("standalone", "World /Engine/Maps/Entry.Entry")
    CORE.load("standalone", "World /Engine/Maps/Entry.Entry")
    eq(shared[KEY], "45|standalone|", "outside /Game/: no map")
    eq(#coreLog.warns, 1, "outside /Game/: one WARN")
    CORE.load("none", nil)
    eq(#coreLog.warns, 1, "no world: no WARN")
    shared[KEY] = "junk"
    newCore()
    eq(shared[KEY], "0|none|", "a bad stored value starts over")
    local W = instance()
    ok(pcall(W.load, "host", full(MENU)) and shared[KEY] == "0|none|", "load before open does nothing")
end

-- ---------------------------------------------------------------- core.alive (R17)
do
    reset()
    package.loaded["nucleus.util"], package.loaded["nucleus.ref"] = nil, nil
    local U = require("nucleus.util")
    local R = require("nucleus.ref")
    local realIsUObject = U.isUObject
    U.isUObject = function(v) return type(v) == "table" and v.type ~= nil end
    local garbage, touched = {}, 0
    local function obj(ty)
        return { type = function() touched = touched + 1 return ty end, IsValid = function() touched = touched + 1 return true end }
    end
    local cdo, fn = obj("UObject"), obj("UFunction")
    setmetatable(fn, { __call = function(_, _, o) return not garbage[o] end })
    _G.StaticFindObject = function(p)
        if p == "/Script/Engine.KismetSystemLibrary:IsValid" then return fn end
        if p == "/Script/Engine.Default__KismetSystemLibrary" then return cdo end
    end
    local actor = obj("AActor")
    eq(R.alive(actor), true, "alive: a live actor")
    garbage[actor] = true
    eq(R.alive(actor), false, "alive: destroyed")
    garbage[actor] = nil
    U.isUObject = realIsUObject
    local n = 0
    for i, v in ipairs({ 5, "x", {}, print, 1.5, true }) do
        if R.alive(v) == false then n = n + 1 end
    end
    ok(n == 6 and R.alive() == false and R.alive(nil) == false, "alive: non-objects are false")
    U.isUObject = function(v) return type(v) == "table" and v.type ~= nil end
    local log = newLog()
    U.bind(log)
    _G.Nucleus_Deref = function() error("Nucleus_Deref refused: called off the game thread") end
    local before = touched
    ok(R.alive(actor) == false and R.alive(actor) == false, "alive off the game thread: false")
    eq(touched, before, "alive off the game thread: the object isn't touched")
    eq(#log.warns, 1, "alive off the game thread: one WARN")
    _G.Nucleus_Deref = function() return nil end
    eq(R.alive(actor), true, "alive back on the game thread")
    _G.Nucleus_Deref = nil
end

print(("world_test: %d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
