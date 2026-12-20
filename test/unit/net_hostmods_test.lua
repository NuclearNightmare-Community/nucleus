-- Unit tests for core.net's host mod list (lobby sync story 1, Net-3), outside the game: the pure module
-- (lua/pkg/net/hostmods.lua: the HostMods encode and bounded decode, scopes, the shared value), presence's net-mod
-- ";<scope>" (lua/pkg/net/players.lua), core's owner (lua/pkg/net/host.lua: the host's HostMods write on spawn and on a
-- local-list change, the client's read behind the CoreVersion gate: waiting, version, rejected, partly bad, a map
-- change) over fake UObjects, and the dependent's API (lua/pkg/net/client.lua: hostMods, watchHostMods, SCOPE and their
-- argument errors) wired to that owner through fake shared variables. Every row of the story's I/O matrix that doesn't
-- need a second machine.
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  texlua test/unit/net_hostmods_test.lua
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
local VERSION = { name = "Nucleus", version = "0.40.0", floor = "0.1.0" }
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

local LINES = {}
local function lines(pat) local n = 0 for _, l in ipairs(LINES) do if l:find(pat) then n = n + 1 end end return n end
local function clearLines() LINES = {} end
local log = { info = function(f, ...) LINES[#LINES + 1] = string.format(f, ...) end,
              warn = function(f, ...) LINES[#LINES + 1] = "WARN " .. string.format(f, ...) end,
              error = function(f, ...) LINES[#LINES + 1] = "ERROR " .. string.format(f, ...) end, debug = function() end }

local pass, fail = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else fail = fail + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function eq(got, want, name) ok(got == want, name, "got " .. tostring(got) .. ", want " .. tostring(want)) end
local function raises(fn, text, name)
    local okC, err = pcall(fn)
    ok(not okC and tostring(err):find(text, 1, true) ~= nil, name, okC and "did not raise" or tostring(err))
end

local HM = require("nucleus.net.hostmods")
local V0 = VERSION.version

-- ---------------------------------------------------------------- the pure module
do
    eq(HM.SCOPE.BOTH, "both", "SCOPE.BOTH")
    eq(HM.SCOPE.HOST_PLUS, "host-plus", "SCOPE.HOST_PLUS")
    for _, s in ipairs({ "client", "host", "host-plus", "both" }) do ok(HM.checkScope(s) == true, "checkScope: " .. s) end
    for _, s in ipairs({ "all", "BOTH", "", "both;x", " both", "host_plus", "hostplus" }) do ok(HM.checkScope(s) == nil, "checkScope refuses '" .. s .. "'") end
    ok(HM.checkScope(nil) == nil and HM.checkScope(1) == nil, "checkScope refuses non-strings")

    -- encode: only both and host-plus, in list order; core's own entry (no scope) never
    local list = {
        { id = "nucleus", version = V0 },
        { id = "a-both", version = "1.0.0", scope = "both" },
        { id = "b-client", version = "1.0.0", scope = "client" },
        { id = "c-hp", version = "0.3.0", netCompat = "0.1.0", scope = "host-plus" },
        { id = "d-host", version = "1.0.0", scope = "host" },
        { id = "e-none", version = "1.0.0" },
    }
    eq(HM.encode(list), "a-both=1.0.0@both,c-hp=0.3.0/0.1.0@host-plus", "encode: both and host-plus only, in order")
    eq(HM.encode({}), "", "encode: an empty list")
    eq(HM.encode(nil), "", "encode: nil")

    -- decode
    local l, rej = HM.decode("a-both=1.0.0@both,nuclearnightmare-community.c-hp=0.3.0/0.1.0@host-plus")
    ok(l and #l == 2 and #rej == 0, "decode: two good entries")
    ok(l[1].id == "a-both" and l[1].version == "1.0.0" and l[1].netCompat == nil and l[1].scope == "both", "decode: first item")
    ok(l[2].id == "nuclearnightmare-community.c-hp" and l[2].version == "0.3.0" and l[2].netCompat == "0.1.0" and l[2].scope == "host-plus", "decode: second item")
    eq(HM.encode(l), "a-both=1.0.0@both,nuclearnightmare-community.c-hp=0.3.0/0.1.0@host-plus", "decode/encode round trip")
    l, rej = HM.decode("")
    ok(l and #l == 0 and #rej == 0, "decode: empty string is an empty list")
    -- partly bad: dropped, the rest kept; the first duplicate wins
    l, rej = HM.decode("ok-a=1.0.0@both,no-scope=1.0.0,bad-scope=1.0.0@BOTH,client=1.0.0@client,all=1.0.0@all,empty=1.0.0@,Bad_Id=1.0.0@both,"
        .. "bad-ver=1.0@both,nc-above=1.0.0/1.1.0@both,two@at=1.0.0@both,ok-a=9.9.9@host-plus,ok-b=2.0.0@host-plus")
    eq(HM.encode(l), "ok-a=1.0.0@both,ok-b=2.0.0@host-plus", "decode: bad entries and a duplicate dropped, the rest kept")
    eq(#rej, 10, "decode: ten rejects")
    ok(rej[#rej] and rej[10].why:find("duplicate", 1, true), "decode: the duplicate is a reject", rej[10] and rej[10].why)
    -- whole rejects
    local parts = {}
    for i = 1, 33 do parts[i] = "m" .. i .. "=1.0.0@both" end
    local w, why = HM.decode(table.concat(parts, ","))
    ok(w == nil and why:find("33 entries, cap 32", 1, true), "decode: 33 entries rejects the whole list", why)
    w = HM.decode(table.concat(parts, ",", 1, 32))
    ok(w and #w == 32, "decode: 32 entries are fine")
    w, why = HM.decode(string.rep("a", 8193))
    ok(w == nil and why:find("8193 bytes, cap 8192", 1, true), "decode: 8193 bytes rejects the whole list", why)
    w, why = HM.decode(nil)
    ok(w == nil and why:find("not a string", 1, true), "decode: a non-string is rejected")
    -- the largest legal list fits
    parts = {}
    for i = 1, 31 do parts[i] = string.rep("a", 97) .. string.format("%02d", i) .. "." .. string.rep("b", 100) .. "=999.999.999/999.999.999@host-plus" end
    local big = table.concat(parts, ",")
    w = HM.decode(big)
    ok(w and #w == 31 and #big <= HM.MAX_BYTES, "31 longest entries (a full local list) fit in 8192 bytes", #big)

    -- the host's core version as shared
    eq(HM.coreVersion("0.39.0"), "0.39.0", "coreVersion: a version as is")
    eq(HM.coreVersion(string.rep("9", 33)), "<33 characters>", "coreVersion: over 32 characters is a marker")
    eq(HM.coreVersion(nil, 9000), "<9000 characters>", "coreVersion: a length only (never copied)")
    eq(HM.coreVersion("1.0|x\n"), "1.0?x?", "coreVersion: unsafe characters replaced")

    -- the shared value
    local v = HM.decodeShared("host|0.40.0|a=1.0.0@both")
    ok(v and v.status == "host" and v.coreVersion == "0.40.0" and #v.list == 1, "decodeShared: host")
    v = HM.decodeShared("")
    ok(v and v.status == "no-world" and v.list == nil, "decodeShared: empty is no-world")
    v = HM.decodeShared("version|<40 characters>|")
    ok(v and v.status == "version" and v.coreVersion == "<40 characters>", "decodeShared: a marker version")
    ok(HM.decodeShared("bogus|0.1.0|") == nil, "decodeShared: unknown status refused")
    ok(HM.decodeShared("host|" .. string.rep("1", 40) .. "|") == nil, "decodeShared: a long version refused")
    ok(HM.decodeShared("host|0.1.0|" .. table.concat(parts, ",") .. "," .. table.concat(parts, ",")) == nil, "decodeShared: an oversized list refused")
    v = HM.decodeShared("self|0.40.0|a=1.0.0@both,bad@both")
    ok(v and #v.list == 1, "decodeShared: bad entries dropped again")
end

-- ---------------------------------------------------------------- fakes (as net_test.lua)
local function fname(s) return { ToString = function() return s end } end
local HOST = require("nucleus.net.host")
local PL = require("nucleus.net.players")
local CL = require("nucleus.net.client")
local CLASS_FULL = "BlueprintGeneratedClass " .. HOST.CLASS
local objects, nextHandle = {}, 0
local REF = {
    ref = function(o) nextHandle = nextHandle + 1; objects[nextHandle] = o; return nextHandle end,
    deref = function(h) local o = objects[h] if o and not o.dead then return o end return nil end,
    free = function(h) objects[h] = nil end,
}
HOST.REF, PL.REF = REF, REF
local function alive(o) return type(o) == "table" and o.isObject == true and not o.dead end
HOST.alive, PL.alive = alive, alive

local SHARED = {}
ModRef = { SetSharedVariable = function(_, k, v) SHARED[k] = v end, GetSharedVariable = function(_, k) return SHARED[k] end }
FName = function(s) return s end
local loops, nextLoop = {}, 0
LoopInGameThreadWithDelay = function(ms, fn) nextLoop = nextLoop + 1; loops[nextLoop] = { ms = ms, fn = fn } return nextLoop end
CancelDelayedAction = function(h) loops[h] = nil end

local NET = { server = true, standalone = false }
local classObj = { isObject = true }
local spawned = {}
local function newActor(world, authority)
    local a = { isObject = true, State = "", CoreVersion = "", HostMods = "", bReplicates = true, bAlwaysRelevant = true, auth = authority, worldObj = world, hmSets = {} }
    a.GetFName = function() return fname("NucleusNet_C_" .. (#spawned + 1)) end
    a.GetFullName = function() return "NucleusNet_C " .. world.path .. ":PersistentLevel.NucleusNet_C_1" end
    a.GetClass = function() return { GetFullName = function() return CLASS_FULL end } end
    a.HasAuthority = function() return a.auth end
    a.GetWorld = function() return world end
    a.GetOwner = function() return nil end
    a.Nucleus_NetSetState = function(self, s) self.State = s end
    a.Nucleus_NetSetVersion = function(self, v) self.CoreVersion = v end
    a.Nucleus_NetSetHostMods = function(self, s) self.HostMods = s; self.hmSets[#self.hmSets + 1] = s end
    return a
end
local function newWorld(path)
    local w = { isObject = true, path = path }
    w.GetFullName = function() return "World " .. path end
    w.SpawnActor = function(self) local a = newActor(self, true) spawned[#spawned + 1] = a return a end
    return w
end
local WORLDS = {}
local FOUND = {}
StaticFindObject = function(path)
    if path == "/Script/Engine.Default__KismetSystemLibrary" then
        return { IsServer = function() return NET.server end, IsStandalone = function() return NET.standalone end }
    end
    if path == "/Script/AssetRegistry.Default__AssetRegistryHelpers" then return { GetAsset = function() return classObj end } end
    if path == "/Script/Engine.Default__GameplayStatics" then return { GetPlayerController = function() return nil end } end
    return WORLDS[path]
end
FindAllOf = function(short) if short == HOST.SHORT then return FOUND end return nil end

local clockT = 0
local now = function() return clockT end
HOST.init({ log = log, setShared = function(k, v) SHARED[k] = v end, getShared = function(k) return SHARED[k] end, now = now,
            tick = function() PL.tick() end, hostMods = function() return PL.localList() end })
PL.init({ log = log, setShared = function(k, v) SHARED[k] = v end, getShared = function(k) return SHARED[k] end, now = now,
          role = function() return HOST.role() end, onLocalChange = function() HOST.localChanged() end })
local function loadMap(w) HOST.onLoadMap(w) PL.onLoadMap(w) end

CL.bind({ call = function() return false, "err:unknown-op" end, log = log, id = "skeltest", micros = now })
local net = CL.API

-- ---------------------------------------------------------------- the API's shape and bad calls
do
    ok(type(net.hostMods) == "function" and type(net.watchHostMods) == "function", "core.net.hostMods and watchHostMods exist")
    ok(type(net.SCOPE) == "table" and net.SCOPE.BOTH == "both" and net.SCOPE.HOST_PLUS == "host-plus", "core.net.SCOPE.BOTH / HOST_PLUS")
    raises(function() net.hostMods(1) end, "nucleus.net.hostMods: takes no arguments", "hostMods(1) raises")
    raises(function() net.watchHostMods("x") end, "nucleus.net.watchHostMods: fn must be a function, got string", "watchHostMods('x') raises")
    raises(function() net.watchHostMods() end, "nucleus.net.watchHostMods: fn must be a function, got nil", "watchHostMods() raises")
    raises(function() net.watchHostMods(function() end, 1) end, "nucleus.net.watchHostMods: takes 1 argument (fn)", "watchHostMods with an extra argument raises")
    local real = CL._offGameThread
    CL._offGameThread = function() return true end
    raises(function() net.hostMods() end, "nucleus.net.hostMods: called off the game thread", "hostMods off the game thread raises")
    raises(function() net.watchHostMods(function() end) end, "nucleus.net.watchHostMods: called off the game thread", "watchHostMods off the game thread raises")
    CL._offGameThread = real
    local ids = {}
    for i = 1, CL.MAX_WATCHES do ids[i] = net.watchHostMods(function() end) end
    raises(function() net.watchHostMods(function() end) end, "nucleus.net.watchHostMods: 64 host mods watches in this mod, cap 64", "the 65th watch raises")
    for _, id in ipairs(ids) do ok(net.unwatch(id) == true, "unwatch a host mods watch") end
    eq(net.unwatch(ids[1]), false, "unwatch again: false")
end

-- ---------------------------------------------------------------- before a world
do
    local l, why = net.hostMods()
    ok(l == nil and why == "no-world", "before the first LoadMap: nil, no-world", why)
end

-- ---------------------------------------------------------------- net-mod ;scope
do
    eq(PL.op("net-mod", "skeltest-both=1.0.0;both"), "ok:registered", "net-mod ;both registers")
    eq(PL.localList()[2].scope, "both", "the scope is kept on the entry")
    eq(PL.op("net-mod", "skeltest-both=1.0.0;both"), "ok:unchanged", "net-mod ;both again: unchanged")
    eq(PL.op("net-mod", "skeltest-both=1.0.0;host-plus"), "ok:registered", "a scope change replaces the entry")
    eq(PL.localList()[2].scope, "host-plus", "the new scope")
    eq(PL.op("net-mod", "skeltest-both=1.0.0"), "ok:registered", "re-registered without a scope")
    eq(PL.localList()[2].scope, nil, "no scope when left out")
    eq(PL.op("net-mod", "skeltest-both=1.0.0;both"), "ok:registered", "and back to both")
    local before = HM.encode(PL.localList()) .. "|" .. #PL.localList()
    for _, bad in ipairs({ "id-x=1.0.0;all", "id-x=1.0.0;BOTH", "id-x=1.0.0;", "id-x=1.0.0;both;x", "skeltest-both=1.0.0;all", ";both", "id-x;both",
                           "Bad_Id=1.0.0;both", "id-x=1.0;both", "id-x=1.0.0/1.1.0;both", "nucleus=9.9.9;both", string.rep("a", 230) .. "=1.0.0;both" }) do
        ok(PL.op("net-mod", bad):find("^err:bad%-request") ~= nil, "net-mod refuses '" .. bad:sub(1, 40) .. "'", PL.op("net-mod", bad))
    end
    eq(HM.encode(PL.localList()) .. "|" .. #PL.localList(), before, "refused payloads leave the local list unchanged")
    local okR = PL.op("net-mod", "id-x=1.0.0;all")
    ok(okR:find("scope 'all' must be client, host, host-plus or both", 1, true) ~= nil, "the reject names the scope rule", okR)
    eq(PL.op("net-mod-off", "skeltest-both"), "ok:removed", "net-mod-off still removes a scoped entry")
    -- the old payload (no scope) stays valid
    eq(PL.op("net-mod", "old-mod=1.0.0"), "ok:registered", "an old payload without a scope is valid")
    eq(PL.op("net-mod-off", "old-mod"), "ok:removed", "and removed")
end

-- ---------------------------------------------------------------- standalone (the menu): self
NET.server, NET.standalone = true, true
local menu = newWorld("/Game/Maps/NewMainMenu.NewMainMenu")
WORLDS[menu.path] = menu
loadMap(menu)
do
    local l, why = net.hostMods()
    ok(l and #l == 0 and why == "self", "standalone, nothing registered: {}, self", why)
    PL.op("net-mod", "skeltest-both=1.0.0;both")
    PL.op("net-mod", "skeltest-cl=1.0.0;client")
    PL.op("net-mod", "nuclearnightmare-community.skeltest-hp=0.3.0/0.1.0;host-plus")
    local v3
    l, why, v3 = net.hostMods()
    ok(l and why == "self" and v3 == nil, "standalone: list, self (at once after the op)", why)
    eq(#l, 2, "standalone: the both and host-plus entries only (no core, no client)")
    ok(l[1].id == "skeltest-both" and l[1].version == "1.0.0" and l[1].netCompat == nil and l[1].scope == net.SCOPE.BOTH, "item 1: skeltest-both, both")
    ok(l[2].id == "nuclearnightmare-community.skeltest-hp" and l[2].netCompat == "0.1.0" and l[2].scope == net.SCOPE.HOST_PLUS, "item 2: host-plus with netCompat")
    l[1].id = "changed"
    eq(net.hostMods()[1].id, "skeltest-both", "items are fresh copies")
    eq(#spawned, 0, "standalone: no actor")
end

-- ---------------------------------------------------------------- the host: written on spawn and on each change
NET.server, NET.standalone = true, false
local match = newWorld("/Game/Maps/Tower/Tower.Tower")
WORLDS[match.path] = match
clearLines()
loadMap(match)
local hostActor = spawned[1]
do
    ok(hostActor ~= nil, "host: the actor spawned")
    eq(hostActor.HostMods, "skeltest-both=1.0.0@both,nuclearnightmare-community.skeltest-hp=0.3.0/0.1.0@host-plus", "host: HostMods written through the setter at spawn")
    eq(hostActor.CoreVersion, V0, "host: CoreVersion as before")
    eq(hostActor.State, "", "host: State as before")
    local l, why = net.hostMods()
    ok(l and #l == 2 and why == "self", "host: list, self")
    local n = #hostActor.hmSets
    PL.op("net-mod", "skeltest-late=2.0.0;both")
    eq(hostActor.HostMods, "skeltest-both=1.0.0@both,nuclearnightmare-community.skeltest-hp=0.3.0/0.1.0@host-plus,skeltest-late=2.0.0@both", "host: a local-list change is written at once")
    eq(#hostActor.hmSets, n + 1, "host: one write for the change")
    HOST.tick()
    eq(#hostActor.hmSets, n + 1, "host: no write without a change")
    PL.op("net-mod", "skeltest-cl2=1.0.0;client")
    eq(#hostActor.hmSets, n + 1, "host: a client-scope mod changes nothing on the wire")
    PL.op("net-mod-off", "skeltest-late")
    PL.op("net-mod-off", "skeltest-cl2")
    eq(hostActor.HostMods, "skeltest-both=1.0.0@both,nuclearnightmare-community.skeltest-hp=0.3.0/0.1.0@host-plus", "host: a removal is written")
    -- a setter that fails: one line per minute, State still written
    local realSet = hostActor.Nucleus_NetSetHostMods
    hostActor.Nucleus_NetSetHostMods = function() error("no such function") end
    clearLines()
    PL.op("net-mod", "skeltest-late=2.0.0;both")
    HOST.tick(); HOST.tick()
    eq(lines("^WARN NET could not set HostMods"), 1, "host: a failing setter logs once")
    hostActor.Nucleus_NetSetHostMods = realSet
    HOST.tick()
    ok(hostActor.HostMods:find("skeltest-late", 1, true) ~= nil, "host: written once the setter works again")
    PL.op("net-mod-off", "skeltest-late")
end

-- ---------------------------------------------------------------- the client
NET.server, NET.standalone = false, false
local cworld = newWorld("/Game/Maps/SmallLoweIsland/SmallMap.SmallMap")
WORLDS[cworld.path] = cworld
clearLines()
loadMap(cworld)
local seen = {}
local wid = net.watchHostMods(function(l, src, ver) seen[#seen + 1] = (l and #l or "nil") .. "/" .. tostring(src) .. "/" .. tostring(ver) end)
do
    local l, why = net.hostMods()
    ok(l == nil and why == "waiting", "client, no actor: nil, waiting", why)
    CL._tick()
    eq(seen[1], "nil/waiting/nil", "watch: fires at the first poll")
    CL._tick()
    eq(#seen, 1, "watch: no call without a change")
    HOST.tick()
    l, why = net.hostMods()
    ok(l == nil and why == "waiting", "client, still no actor: waiting")
end
local remote = newActor(cworld, false)
do
    remote.HostMods = "skeltest-both=1.0.0@both,nuclearnightmare-community.skeltest-hp=0.3.0/0.1.0@host-plus"
    HOST.onNewObject(remote)
    HOST.tick()
    local l, why = net.hostMods()
    ok(l == nil and why == "waiting", "client, empty CoreVersion: waiting")
    remote.CoreVersion = V0
    HOST.tick()
    local v3
    l, why, v3 = net.hostMods()
    ok(l and #l == 2 and why == "host" and v3 == V0, "client: list, host, the host's core version", tostring(why) .. " " .. tostring(v3))
    ok(l[1].id == "skeltest-both" and l[1].scope == "both" and l[2].scope == "host-plus" and l[2].netCompat == "0.1.0", "client: the items")
    CL._tick()
    eq(seen[#seen], "2/host/" .. V0, "watch: fires with the list")
    local n = #seen
    HOST.tick(); CL._tick()
    eq(#seen, n, "watch: unchanged list, no call")
    -- partly bad: valid only, one WARN per minute
    clearLines()
    remote.HostMods = "skeltest-both=1.0.0@both,bad=1.0.0@all,skeltest-both=9.9.9@both,Bad_Id=1.0.0@both"
    HOST.tick()
    l, why = net.hostMods()
    ok(l and #l == 1 and l[1].version == "1.0.0" and why == "host", "client, partly bad: the valid entry only")
    eq(lines("^WARN NET dropped 3 entries from the host's HostMods"), 1, "client, partly bad: one WARN")
    remote.HostMods = "skeltest-both=1.0.0@both,bad=1.0.0@BOTH"
    HOST.tick()
    eq(lines("^WARN NET dropped"), 1, "client, partly bad again within the minute: no second WARN")
    CL._tick()
    -- rejected: 33 entries
    clearLines()
    local parts = {}
    for i = 1, 33 do parts[i] = "m" .. i .. "=1.0.0@both" end
    remote.HostMods = table.concat(parts, ",")
    HOST.tick()
    l, why = net.hostMods()
    ok(l == nil and why == "rejected", "client, 33 entries: nil, rejected", why)
    eq(lines("^WARN NET rejected the host's HostMods"), 1, "client, rejected: one WARN")
    CL._tick()
    eq(seen[#seen], "nil/rejected/nil", "watch: fires with rejected")
    -- an oversized FString: refused by its length, never converted
    local converted = false
    remote.HostMods = { Len = function() return 9000 end, ToString = function() converted = true return string.rep("z", 9000) end }
    HOST.tick()
    l, why = net.hostMods()
    ok(l == nil and why == "rejected" and not converted, "client, 9000 characters: rejected, never copied")
    eq(lines("^WARN NET rejected the host's HostMods"), 1, "client, rejected again within the minute: still one WARN")
    clockT = clockT + 61000000
    remote.HostMods = { Len = function() return 8193 end, ToString = function() converted = true return string.rep("z", 8193) end }
    HOST.tick()
    eq(lines("^WARN NET rejected the host's HostMods"), 2, "client, a minute later: another WARN")
    ok(not converted, "client, 8193 characters: never copied")
    -- back to good
    remote.HostMods = "skeltest-both=1.0.0@both"
    HOST.tick()
    l, why = net.hostMods()
    ok(l and #l == 1 and why == "host", "client: a good list again")
    -- an empty HostMods is an empty list from the host
    remote.HostMods = ""
    HOST.tick()
    l, why = net.hostMods()
    ok(l and #l == 0 and why == "host", "client: the host lists nothing: {}, host")
end
-- the core version differs: nil, version, the host's version; one WARN per world
do
    clearLines()
    remote.CoreVersion = "0.39.0"
    remote.HostMods = "skeltest-both=1.0.0@both"
    HOST.tick(); HOST.tick()
    local l, why, v3 = net.hostMods()
    ok(l == nil and why == "version" and v3 == "0.39.0", "client, core differs: nil, version, 0.39.0", tostring(why) .. " " .. tostring(v3))
    eq(lines("^WARN NET ignoring the host's"), 1, "client, core differs: one WARN in the world")
    remote.CoreVersion = string.rep("9", 40)
    HOST.tick()
    l, why, v3 = net.hostMods()
    ok(l == nil and why == "version" and v3 == "<40 characters>", "client, a 40-character core version: '<40 characters>'", v3)
    local copied = false
    remote.CoreVersion = { Len = function() return 9000 end, ToString = function() copied = true return string.rep("9", 9000) end }
    HOST.tick()
    l, why, v3 = net.hostMods()
    ok(l == nil and why == "version" and v3 == "<9000 characters>" and not copied, "client, a 9000-character core version: never copied", v3)
    eq(lines("^WARN NET ignoring the host's"), 1, "client: still one WARN in the world")
    remote.CoreVersion = "0.1|x"
    HOST.tick()
    l, why, v3 = net.hostMods()
    ok(why == "version" and v3 == "0.1?x", "client: unsafe characters in the host's core version are replaced", v3)
end
-- a map change: waiting, then the list again
do
    local cworld2 = newWorld("/Game/Maps/Tower/Tower.Tower")
    WORLDS[cworld2.path] = cworld2
    clearLines()
    loadMap(cworld2)
    local l, why = net.hostMods()
    ok(l == nil and why == "waiting", "client, after a map change: waiting")
    local remote2 = newActor(cworld2, false)
    remote2.CoreVersion = V0
    remote2.HostMods = "skeltest-both=1.0.0@both,skeltest-hp=1.0.0@host-plus"
    FOUND = { remote2 }
    clockT = clockT + 3000000
    HOST.tick() -- the FindAllOf fallback holds it
    HOST.tick()
    l, why = net.hostMods()
    ok(l and #l == 2 and why == "host", "client, after a map change: the new world's list")
    FOUND = {}
    -- the actor goes away: waiting
    remote2.dead = true
    HOST.tick()
    l, why = net.hostMods()
    ok(l == nil and why == "waiting", "client, the actor went away: waiting")
end
-- a throwing watch is logged once; unwatch is clean
local hostGen = SHARED["nucleus.net.hostMods.gen"] -- the gen core shared last (the case below bumps it by hand)
do
    clearLines()
    local bad = net.watchHostMods(function() error("boom") end)
    CL._tick()
    SHARED["nucleus.net.hostMods"] = "host|" .. V0 .. "|a=1.0.0@both"
    SHARED["nucleus.net.hostMods.gen"] = SHARED["nucleus.net.hostMods.gen"] + 1
    CL._tick()
    eq(lines("^WARN Nucleus.net host mods watch " .. bad .. " failed"), 1, "a throwing watch is logged once")
    ok(net.unwatch(bad) == true and net.unwatch(wid) == true, "unwatch both watches")
    -- a broken shared value reads as no-world, with a line
    SHARED["nucleus.net.hostMods"] = "bogus"
    SHARED["nucleus.net.hostMods.gen"] = SHARED["nucleus.net.hostMods.gen"] + 1
    local l, why = net.hostMods()
    ok(l == nil and why == "no-world", "an unreadable shared value: nil, no-world")
    eq(lines("host mod list is unreadable"), 1, "an unreadable shared value: one line")
end
-- the shared 250 ms poll keeps running for a host mods watch after an ordinary watch is unwatched
do
    for h in pairs(loops) do loops[h] = nil end
    local got = {}
    local w1 = net.watch("skeltest.x", 0, 1, function() end)
    local w2 = net.watchHostMods(function(l, src) got[#got + 1] = (l and #l or "nil") .. "/" .. tostring(src) end)
    ok(net.unwatch(w1) == true, "poll: the ordinary watch unwatched")
    local live = {}
    for _, l in pairs(loops) do live[#live + 1] = l end
    eq(#live, 1, "poll: the loop is still registered for the host mods watch")
    live[1].fn()
    local n = #got
    SHARED["nucleus.net.hostMods"] = "host|" .. V0 .. "|z=1.0.0@both,y=2.0.0@host-plus"
    SHARED["nucleus.net.hostMods.gen"] = SHARED["nucleus.net.hostMods.gen"] + 1
    live[1].fn()
    eq(got[n + 1], "2/host", "poll: the host mods watch received the change")
    net.unwatch(w2)
end
-- unload and a hot reload
do
    HOST.unload()
    local l, why = net.hostMods()
    ok(SHARED["nucleus.net.hostMods"] == "no-world||" and SHARED["nucleus.net.hostMods.gen"] > hostGen, "unload: no-world with a new gen", SHARED["nucleus.net.hostMods"])
    ok(l == nil and why == "no-world", "unload: hostMods() is nil, no-world")
    local g2 = SHARED["nucleus.net.hostMods.gen"]
    HOST.init({ log = log, setShared = function(k, v) SHARED[k] = v end, getShared = function(k) return SHARED[k] end, now = now })
    ok(SHARED["nucleus.net.hostMods.gen"] >= g2, "init after unload: the gen doesn't go back")
end

-- ---------------------------------------------------------------- catalogs-by-url story 6: the #KEYID catalog tag
do
    local K1, K2 = "FCB058D4CEA6B37E", "0123456789ABCDEF"
    ok(HM.isTag(K1) and HM.isTag(K2), "tag: 16 upper-case hex digits")
    for _, bad in ipairs({ "", "abc", K1:lower(), K1 .. "0", K1:sub(1, 15), "official", "FCB058D4CEA6B37G", " " .. K1 }) do ok(not HM.isTag(bad), "tag: refuses '" .. bad .. "'") end
    ok(not HM.isTag(nil) and not HM.isTag(5) and not HM.isTag({}), "tag: refuses non-strings")
    -- encode: only a key id writes a tag
    eq(HM.encode({ { id = "a-x", version = "1.0.0", scope = "both", catalog = K1 }, { id = "b-x", version = "1.0.0", scope = "host-plus", catalog = "official" },
        { id = "c-x", version = "1.0.0", scope = "both", catalog = K1:lower() }, { id = "d-x", version = "1.0.0", scope = "both" } }),
        "a-x=1.0.0@both#" .. K1 .. ",b-x=1.0.0@host-plus,c-x=1.0.0@both,d-x=1.0.0@both", "encode: #KEYID only for a key id")
    -- decode: a tagged entry keeps its catalog; the round trip is exact
    local l, rej = HM.decode("a-x=1.0.0@both#" .. K1 .. ",b-x=2.0.0/1.0.0@host-plus#" .. K2 .. ",c-x=1.0.0@both")
    ok(l and #l == 3 and #rej == 0, "decode: tagged and untagged entries")
    ok(l[1].catalog == K1 and l[2].catalog == K2 and l[2].scope == "host-plus" and l[2].netCompat == "1.0.0" and l[3].catalog == nil, "decode: the catalog of each entry")
    eq(HM.encode(l), "a-x=1.0.0@both#" .. K1 .. ",b-x=2.0.0/1.0.0@host-plus#" .. K2 .. ",c-x=1.0.0@both", "decode/encode round trip with tags")
    -- bad tags drop the entry only, one reject each
    l, rej = HM.decode("ok-a=1.0.0@both,b1=1.0.0@both#abc,b2=1.0.0@both#" .. K1:lower() .. ",b3=1.0.0@both#" .. K1 .. "0,b4=1.0.0@both#official,"
        .. "b5=1.0.0@both#,b6=1.0.0@both#" .. K1 .. "#" .. K1 .. ",b7=1.0.0@#" .. K1 .. ",b8=1.0.0@bad#" .. K1 .. ",ok-b=1.0.0@host-plus#" .. K1)
    eq(HM.encode(l), "ok-a=1.0.0@both,ok-b=1.0.0@host-plus#" .. K1, "decode: bad tags drop their entries, the rest kept")
    eq(#rej, 8, "decode: one reject per bad entry")
    -- the largest legal list, tags included, fits in 8192 bytes
    ok(HM.MAX_ENTRY == 251, "MAX_ENTRY is 251", HM.MAX_ENTRY)
    local parts = {}
    for i = 1, 32 do parts[i] = string.rep("a", 97) .. string.format("%02d", i) .. "." .. string.rep("b", 100) .. "=999.999.999/999.999.999@host-plus#" .. K1 end
    ok(#parts[1] == HM.MAX_ENTRY, "the longest tagged entry is MAX_ENTRY bytes", #parts[1])
    local big = table.concat(parts, ",")
    local w = HM.decode(big)
    ok(w and #w == 32 and #big == 8063 and #big <= HM.MAX_BYTES, "32 longest tagged entries fit in 8192 bytes", #big)
    ok(w and w[32].catalog == K1, "the longest list keeps its tags")
    ok(HM.parseEntry(parts[1] .. "0") == nil, "an entry over MAX_ENTRY is refused")
    -- copyList keeps the catalog, as a fresh item
    local src = { { id = "a-x", version = "1.0.0", scope = "both", catalog = K1 } }
    local cp = HM.copyList(src)
    ok(cp[1] ~= src[1] and cp[1].catalog == K1, "copyList: fresh items with the catalog")
    -- withCatalogs: tags from the map, never mutates, official or bad values write nothing
    local base = { { id = "a-x", version = "1.0.0", scope = "both" }, { id = "b-x", version = "1.0.0", scope = "both" } }
    local t = HM.withCatalogs(base, { ["a-x"] = K1, ["b-x"] = "official" })
    ok(t ~= base and t[1].catalog == K1 and t[2].catalog == nil and base[1].catalog == nil, "withCatalogs: tags a fresh copy, the original untouched")
    ok(HM.withCatalogs(base, { ["b-x"] = "official", ["a-x"] = "zz" }) == base, "withCatalogs: no tag, the same list")
    ok(HM.withCatalogs(base, nil) == base and HM.withCatalogs(nil, {}) == nil, "withCatalogs: bad arguments return the list")
    -- catalogMap skips junk rows
    local m = HM.catalogMap({ { id = "a-x", catalog = K1 }, { id = "b-x", catalog = "official" }, { id = 5, catalog = K1 }, "junk", { id = "c-x", catalog = K1:lower() } })
    ok(m["a-x"] == K1 and m["b-x"] == nil and m["c-x"] == nil and next(m, next(m)) == nil, "catalogMap: key ids of valid rows only")
    ok(next(HM.catalogMap(nil)) == nil and next(HM.catalogMap("x")) == nil, "catalogMap: non-tables are empty")
    -- tagger: reads the record once, again only for an unseen id; a failure leaves entries untagged
    local reads = 0
    local tag = HM.tagger(function() reads = reads + 1 return { { id = "a-x", catalog = K1 } } end)
    local out = tag(base)
    ok(out[1].catalog == K1 and out[2].catalog == nil and reads == 1, "tagger: the host's record tags the entry", reads)
    tag(base); tag(base)
    eq(reads, 1, "tagger: the record is cached while no new id appears")
    tag({ { id = "z-x", version = "1.0.0", scope = "both" } })
    eq(reads, 2, "tagger: a new id rescans once")
    tag({ { id = "z-x", version = "1.0.0", scope = "both" } })
    eq(reads, 2, "tagger: ...and is then known")
    ok(HM.tagger(function() error("boom") end)(base) == base, "tagger: a raising installed() leaves entries untagged")
    ok(HM.tagger(function() return nil, "data folder unknown" end)(base) == base, "tagger: a failed installed() leaves entries untagged")
    ok(HM.tagger(function() return {} end)(base) == base, "tagger: an empty record leaves entries untagged")
    ok(HM.tagger(function() return {} end)("junk") == "junk", "tagger: a non-list passes through")
    -- tagger: a failed read marks nothing seen, is retried only every 20th call, and a later failure keeps the old tags
    do
        local calls, mode = 0, "fail"
        local tg = HM.tagger(function()
            calls = calls + 1
            if mode == "fail" then return nil, "data folder unknown" end
            if mode == "raise" then error("boom") end
            return { { id = "a-x", catalog = K1 } }
        end)
        local L = { { id = "a-x", version = "1.0.0", scope = "both" } }
        ok(tg(L) == L and calls == 1, "tagger: the first read fails, untagged", calls)
        for _ = 1, 19 do tg(L) end
        eq(calls, 1, "tagger: no read during the next 19 calls")
        mode = "ok"
        local t = tg(L)
        ok(calls == 2 and t[1].catalog == K1, "tagger: the 20th call retries and the tag appears", calls)
        tg(L); tg(L)
        eq(calls, 2, "tagger: known ids are not read again")
        mode = "raise"
        local L2 = { { id = "a-x", version = "1.0.0", scope = "both" }, { id = "b-x", version = "1.0.0", scope = "both" } }
        local t2 = tg(L2)
        ok(calls == 3 and t2[1].catalog == K1 and t2[2].catalog == nil, "tagger: a later failure keeps the old tags", calls)
        for _ = 1, 19 do tg(L2) end
        eq(calls, 3, "tagger: the failure is throttled too")
    end
    -- over the shared value, the tag survives and a bad one is dropped
    local v = HM.decodeShared("host|0.57.0|a-x=1.0.0@both#" .. K1 .. ",b-x=1.0.0@both#nope")
    ok(v and #v.list == 1 and v.list[1].catalog == K1, "decodeShared: a tagged entry kept, a bad tag dropped")
end

-- ---------------------------------------------------------------- features
do
    local F = require("nucleus.features")
    local set = F.set(F.declared())
    ok(set["net.hostMods"] == true and set["net.watchHostMods"] == true, "features: net.hostMods, net.watchHostMods")
    ok(set["net.SCOPE"] == nil, "features: the constant net.SCOPE is not a feature")
end

print(("net_hostmods_test: %d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
