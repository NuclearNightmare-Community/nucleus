-- Unit tests for the join check for map-mod lobbies (map mods v1 story 3, CAP-3), outside the game: lua/pkg/map/join.lua
-- (the pure rules, the host's list entry, the client's check, the failed-join message) over fakes of core's services.
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  texlua test/unit/map_join_test.lua
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
local VERSION = { name = "Nucleus", version = "0.57.0", floor = "0.1.0" }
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

local pass, fail = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else fail = fail + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function eq(got, want, name) ok(got == want, name, "got " .. tostring(got) .. ", want " .. tostring(want)) end

local J = require("nucleus.map.join")
local HM = require("nucleus.net.hostmods")

local LEVEL = "/Game/Mods/DemoMap/Maps/L_DemoMap"
local ID = "nuclearnightmare-community.demomap"
local function maps(version) return { { folder = "DemoMap", level = LEVEL, name = "Demo Map", version = version or "1.0.0", id = ID } } end
local function list(version, id) return { { id = id or ID, version = version, scope = "both" } } end

-- ---------------------------------------------------------------- world package
eq(J.worldPackage("World " .. LEVEL .. ".L_DemoMap"), LEVEL, "worldPackage reads the package")
eq(J.worldPackage("World /Game/Maps/SmallMap.SmallMap"), "/Game/Maps/SmallMap", "worldPackage of a stock map")
eq(J.worldPackage(nil), nil, "worldPackage(nil)")
eq(J.worldPackage(5), nil, "worldPackage(5)")
eq(J.worldPackage(string.rep("x", 500)), nil, "worldPackage(500 bytes)")
eq(J.worldPackage("World /Engine/X.X"), nil, "worldPackage outside /Game")
eq(J.worldPackage("World /Game/Mods/a b/L.L"), nil, "worldPackage with a space")

-- ---------------------------------------------------------------- host entry
do
    local payload, e = J.hostEntry(maps(), LEVEL)
    eq(payload, ID .. "=1.0.0;both", "host entry payload")
    eq(e and e.folder, "DemoMap", "host entry's map")
    local p2, why = J.hostEntry(maps(), "/Game/Maps/SmallMap")
    ok(p2 == nil and type(why) == "string", "a stock map makes no host entry")
    eq((J.hostEntry(maps("1.0.0-beta"), LEVEL)), nil, "a non-strict version makes no host entry")
    local m = maps(); m[1].id = nil
    eq((J.hostEntry(m, LEVEL)), nil, "no id, no host entry")
    local m2 = maps(); m2[1].id = "Bad Id"
    eq((J.hostEntry(m2, LEVEL)), nil, "a bad id, no host entry")
    eq((J.hostEntry(nil, LEVEL)), nil, "hostEntry(nil)")
    eq((J.hostEntry(maps(), nil)), nil, "hostEntry(maps, nil)")
    eq((J.hostEntry(maps(), 5)), nil, "hostEntry(maps, 5)")
    -- the payload is what net-mod accepts
    local PL = require("nucleus.net.players")
    eq(PL.op("net-mod", payload), "ok:registered", "players accepts the payload")
    eq(HM.encode(PL.localList()), ID .. "=1.0.0@both", "the host list carries the map mod")
    eq(PL.op("net-mod-off", ID), "ok:removed", "and removes it")
end

-- ---------------------------------------------------------------- judge (the matrix)
do
    eq(J.judge(maps(), LEVEL, list("1.0.0"), "host").kind, "ok", "same map, same version: ok")
    eq(J.judge(maps(), LEVEL, list("1.2.0"), "host").kind, "ok", "a compatible newer host version: ok")
    local v = J.judge(maps("0.9.0"), LEVEL, list("1.0.0"), "host")
    eq(v.kind, "mismatch", "host 1.0.0, client 0.9.0: mismatch")
    eq(v.hostVersion, "1.0.0", "mismatch names the host's version")
    eq(v.ownVersion, "0.9.0", "and the client's")
    eq(v.name, "Demo Map", "and the map")
    eq(J.judge(maps(), LEVEL, {}, "host").kind, "absent", "no map entry in the host's list: absent")
    eq(J.judge(maps(), LEVEL, list("1.0.0", "other.mod"), "host").kind, "absent", "another id: absent")
    eq(J.judge(maps(), LEVEL, nil, "host").kind, "absent", "no list: absent")
    eq(J.judge(maps(), LEVEL, nil, "waiting").kind, "wait", "waiting: wait")
    eq(J.judge(maps(), LEVEL, nil, "rejected").kind, "absent", "rejected list: absent")
    eq(J.judge(maps(), LEVEL, nil, "version").kind, "absent", "core version mismatch: absent")
    eq(J.judge(maps(), "/Game/Maps/SmallMap", list("1.0.0"), "host").kind, "none", "a stock map: none")
    eq(J.judge(maps(), nil, list("1.0.0"), "host").kind, "none", "no world package: none")
    eq(J.judge(nil, LEVEL, list("1.0.0"), "host").kind, "none", "no local maps: none")
    eq(J.judge({}, LEVEL, list("1.0.0"), "host").kind, "none", "an empty local list: none")
    eq(J.judge(maps("1.0.0-beta"), LEVEL, list("1.0.0"), "host").kind, "none", "an unparsable local version: none")
    eq(J.judge(maps(), LEVEL, { 5, "x", {} }, "host").kind, "absent", "a junk list: absent")
    eq(J.judge(maps(), LEVEL, list("x.y"), "host").kind, "none", "a junk host version: nothing acted on")
    eq(J.judge(maps(), LEVEL, list("1.0.0"), 5).kind, "absent", "a non-string status: absent")
    -- hostile decode: 33 entries, bad ids, oversize are dropped by HostMods.decode before judge ever sees them
    local many = {}
    for i = 1, 33 do many[i] = ("a.mod%d=1.0.0@both"):format(i) end
    eq((HM.decode(table.concat(many, ","))), nil, "33 entries: the whole list is refused")
    local l = HM.decode("../x=1.0.0@both," .. ID .. "=1.0.0@both")
    eq(#l, 1, "a bad id is dropped, the rest kept")
    eq(J.judge(maps(), LEVEL, l, "host").kind, "ok", "and the check goes on with the valid entry")
end

-- ---------------------------------------------------------------- texts
do
    local t, x = J.text("mismatch", { name = "Demo Map", hostVersion = "1.0.0", ownVersion = "0.9.0" })
    ok(t and x:find("Demo Map", 1, true) and x:find("1.0.0", 1, true) and x:find("0.9.0", 1, true), "the mismatch text names map and both versions")
    ok(#t <= 64 and #x <= 400, "the mismatch text fits confirm's caps")
    eq((J.text("mismatch", { name = "Demo Map", hostVersion = "1.0.0\n<b>", ownVersion = "0.9.0" })), nil, "a bad version builds no text")
    eq((J.text("mismatch", { name = "a\7b", hostVersion = "1.0.0", ownVersion = "0.9.0" })), nil, "a bad name builds no text")
    eq((J.text("mismatch", nil)), nil, "mismatch without info")
    local _, m = J.text("missing", { folder = "DemoMap" })
    ok(m and m:find("DemoMap", 1, true), "missing names a valid folder")
    local t3, m3 = J.text("missing", { folder = "../etc" })
    ok(t3 and not m3:find("etc", 1, true), "an invalid folder is left out")
    local t4, m4 = J.text("missing", {})
    ok(t4 and not m4:find("\"", 1, true), "missing without a folder names nothing")
    eq((J.text("nonsense", {})), nil, "unknown kind")
    eq((J.text(5, 5)), nil, "junk kind")
end

-- ---------------------------------------------------------------- refused maps' texts (map service story 29)
do
    local function rt(maps, extra)
        local info = { maps = maps, own = "0.57.0" }
        for k, v in pairs(extra or {}) do info[k] = v end
        return J.text("refused", info)
    end
    local t, x = rt({ { name = "Bunker", kind = "old", need = "0.54.0" } })
    ok(t == "Map needs an update" and x:find('"Bunker"', 1, true) and x:find("isn't listed", 1, true), "old map: needs an update, named", t)
    local _, x2 = rt({ { name = "Bunker", kind = "old" } }, { loading = true })
    ok(x2:find("wasn't loaded", 1, true), "after a stopped load: wasn't loaded")
    local t3, x3 = rt({ { name = "Bunker", kind = "newer", need = "9.0.0" } })
    ok(t3 == "Nucleus needs an update" and x3:find("Update Nucleus to 9.0.0", 1, true) and x3:find("you have 0.57.0", 1, true), "newer: update Nucleus to 9.0.0", x3)
    local t4, x4 = rt({ { name = "A", kind = "old" }, { name = "B", kind = "old" } })
    ok(t4 == "Maps need an update" and x4:find('"A", "B"', 1, true), "two old maps", x4)
    local _, x5 = rt({ { name = "A", kind = "newer", need = "1.2.0" }, { name = "B", kind = "newer", need = "1.10.0" } })
    ok(x5:find("Update Nucleus to 1.10.0", 1, true), "the highest need is asked for", x5)
    local long = {}
    for i = 1, 16 do long[i] = { name = string.rep("n", 62) .. ("%02d"):format(i), kind = (i % 2 == 0) and "old" or "newer", need = "999999999.999999999.999999999" } end
    local t6, x6 = rt(long, { own = "999999999.999999999.999999999", loading = true })
    ok(t6 and #t6 <= 64 and utf8.len(x6) <= 400, "16 long names, both kinds: within confirm's caps", x6 and utf8.len(x6))
    for n = 1, 6 do
        local some = {}
        for i = 1, n do some[i] = { name = string.rep("m", 40) .. i, kind = i == 1 and "newer" or "old", need = "1.0.0" } end
        local _, y = rt(some)
        ok(y and utf8.len(y) <= 400, "mixed, " .. n .. " maps: within 400", y and utf8.len(y))
    end
    eq((rt({})), nil, "no maps: no text")
    eq((rt(nil)), nil, "no list: no text")
    eq((rt({ 5, "x", { name = "a<b", kind = "old" } })), nil, "only junk: no text")
    local _, x7 = rt({ { name = "Bunker", kind = "newer", need = "1.0<b>" } })
    ok(x7 and not x7:find("<b>", 1, true), "a bad need is not shown", x7)
end

-- ---------------------------------------------------------------- the service over fakes
local function harness(role, world, shared)
    local h = { clock = 100, logs = {}, calls = {}, loops = {}, shown = {}, menuOpen = false, world = world, shared = shared or "waiting||", role = role, host = {} }
    local log = {}
    for _, l in ipairs({ "info", "warn", "error", "debug" }) do log[l] = function(fmt, ...) h.logs[#h.logs + 1] = l .. " " .. string.format(fmt, ...) end end
    h.env = {
        log = log, maps = maps(), key = "nucleus.net.hostMods", now = function() return h.clock end,
        role = function() return h.role end, worldName = function() return h.world end,
        getShared = function() return h.shared end,
        addHost = function(p) h.host[#h.host + 1] = "add " .. p return "ok:registered" end,
        removeHost = function(id) h.host[#h.host + 1] = "off " .. id return "ok:removed" end,
        leave = function() h.calls[#h.calls + 1] = "leave" end,
        loop = function(_, fn) h.loops[#h.loops + 1] = { fn = fn, live = true } return #h.loops end,
        cancel = function(id) if h.loops[id] then h.loops[id].live = false end end,
        ui = { menuOpen = function() return h.menuOpen end, show = function(t, x) if not h.menuOpen then error("the title menu is not open") end h.shown[#h.shown + 1] = { t, x } end },
    }
    function h.run() -- five ticks of every live loop (the message waits about 2 s on the menu)
        for _ = 1, 5 do for _, l in ipairs(h.loops) do
            if l.live and l.fn() then l.live = false end end
        end
    end
    function h.logHas(pat) for _, l in ipairs(h.logs) do if l:find(pat) then return true end end return false end
    return h
end
local WORLD = "World " .. LEVEL .. ".L_DemoMap"
local MENU = "World /Game/Maps/NewMainMenu.NewMainMenu"

-- the host lists the running map mod, and takes it out on the next load
do
    J.stop()
    local h = harness("host", WORLD)
    ok(J.start(h.env), "start")
    J.onLoadMap(WORLD)
    eq(h.host[1], "add " .. ID .. "=1.0.0;both", "host: the map mod is listed")
    J.onLoadMap(MENU)
    eq(h.host[2], "off " .. ID, "host: removed on the next load")
    J.onLoadMap("World /Game/Maps/SmallMap.SmallMap")
    eq(#h.host, 2, "host on a stock map: nothing listed")
    J.stop()
end
-- a solo player, a failed add
do
    local h = harness("standalone", WORLD)
    J.start(h.env) J.onLoadMap(WORLD)
    eq(#h.host, 0, "standalone: nothing listed")
    J.stop()
    h = harness("host", WORLD)
    h.env.addHost = function() return "err:cap 32 entries, cap 32" end
    J.start(h.env) J.onLoadMap(WORLD)
    ok(h.logHas("could not list"), "a refused add is logged")
    J.onLoadMap(MENU)
    eq(#h.host, 0, "and nothing is removed later")
    J.stop()
end
-- client, same version: stays, no message
do
    local h = harness("client", WORLD, "waiting||")
    J.start(h.env) J.onLoadMap(WORLD)
    h.run()
    eq(#h.calls, 0, "client waiting: no action")
    h.shared = "host|0.55.0|" .. ID .. "=1.0.0@both"
    h.run()
    eq(#h.calls, 0, "client same version: no leave")
    eq(#h.shown, 0, "client same version: no message")
    ok(h.logHas("matches the host"), "one log line")
    J.stop()
end
-- client, other version: leaves, message on the menu
do
    local h = harness("client", WORLD, "host|0.55.0|" .. ID .. "=2.0.0@both")
    h.env.maps[1].version = "0.9.0"
    J.start(h.env) J.onLoadMap(WORLD)
    h.run()
    eq(h.calls[1], "leave", "client other version: leaves to the menu")
    eq(#h.shown, 0, "not shown before the menu is up")
    h.world, h.menuOpen = MENU, true
    J.onLoadMap(MENU)
    h.run()
    eq(#h.shown, 1, "message shown on the menu")
    local text = h.shown[1] and h.shown[1][2] or ""
    ok(text:find("Demo Map", 1, true) and text:find("2.0.0", 1, true) and text:find("0.9.0", 1, true), "names map, host version and own")
    h.run()
    eq(#h.shown, 1, "shown once")
    J.stop()
end
-- client, host list absent, unreadable, or never arriving: stays
do
    local h = harness("client", WORLD, "host|0.55.0|")
    J.start(h.env) J.onLoadMap(WORLD)
    h.run()
    eq(#h.calls + #h.shown, 0, "empty host list: stays")
    ok(h.logHas("no map check"), "empty host list: one log line")
    J.stop()
    h = harness("client", WORLD, "garbage")
    J.start(h.env) J.onLoadMap(WORLD)
    h.run()
    eq(#h.calls + #h.shown, 0, "unreadable list: stays")
    ok(h.logHas("unreadable"), "unreadable list: one log line")
    J.stop()
    h = harness("client", WORLD, "waiting||")
    J.start(h.env) J.onLoadMap(WORLD)
    h.run()
    h.clock = h.clock + 16
    h.run()
    eq(#h.calls + #h.shown, 0, "waiting over 15 s: stays")
    ok(h.logHas("no host mod list within"), "waiting over 15 s: one log line")
    J.stop()
end
-- client on a stock map: no check at all
do
    local h = harness("client", "World /Game/Maps/SmallMap.SmallMap", "host|0.55.0|" .. ID .. "=2.0.0@both")
    J.start(h.env) J.onLoadMap("World /Game/Maps/SmallMap.SmallMap")
    eq(#h.loops, 0, "stock map: no loop")
    eq(#h.logs, 0, "stock map: no log")
    J.stop()
end
-- a map change cancels the check; a stale tick does nothing
do
    local h = harness("client", WORLD, "waiting||")
    J.start(h.env) J.onLoadMap(WORLD)
    J.onLoadMap(MENU)
    h.shared = "host|0.55.0|" .. ID .. "=9.0.0@both"
    h.run()
    eq(#h.calls, 0, "after a map change the old check doesn't act")
    J.stop()
end
-- client without the map: the failed join on the menu
do
    local h = harness("none", MENU)
    J.start(h.env)
    eq(J.note({}), true, "failure on the menu: a message is queued")
    h.run()
    eq(#h.shown, 0, "not before the menu is up")
    h.menuOpen = true
    h.run()
    eq(#h.shown, 1, "shown on the menu")
    eq(J.note({}), false, "a second failure right after is the same failure")
    J.stop()
    h = harness("none", WORLD)
    J.start(h.env)
    eq(J.note({}), false, "a failure inside a map is not a failed join")
    J.stop()
    h = harness("none", MENU)
    J.start(h.env)
    J.note({ folder = "DemoMap" })
    h.menuOpen = true
    h.run()
    ok(h.shown[1] and h.shown[1][2]:find("DemoMap", 1, true), "a known folder is named")
    J.stop()
    h = harness("none", MENU)
    J.start(h.env)
    J.note({})
    J.onLoadMap(WORLD) -- the join worked after all
    h.menuOpen = true
    h.run()
    eq(#h.shown, 0, "a world load drops the pending message")
    J.stop()
    h = harness("none", MENU)
    J.start(h.env)
    J.note({})
    h.clock = h.clock + 25
    h.run()
    eq(#h.shown, 0, "an expired message isn't shown")
    J.stop()
end
-- a failed join without the map: the engine lands in the default map as a client, coming from the menu
do
    local WARM = "World /Game/Maps/Startup/GraphicsWarmup.GraphicsWarmup"
    local h = harness("client", MENU)
    J.start(h.env)
    J.onLoadMap(MENU)
    J.onLoadMap(WARM)
    h.role = "standalone" -- the engine loads the default map a second time, as a standalone
    J.onLoadMap(WARM)
    h.world = MENU
    J.onLoadMap(MENU)
    h.menuOpen = true
    h.run()
    eq(#h.shown, 1, "default map as a client after the menu: the message is shown on the menu")
    ok(h.logHas("default map as a client"), "and one log line says why")
    J.stop()
    h = harness("client", WORLD)
    J.start(h.env)
    J.onLoadMap(WORLD) -- a map before it: not a join from the menu
    J.onLoadMap(WARM)
    J.onLoadMap(MENU)
    h.menuOpen = true
    h.run()
    eq(#h.shown, 0, "default map after a match: no message")
    J.stop()
    h = harness("none", MENU)
    J.start(h.env)
    J.onLoadMap(MENU)
    J.onLoadMap(WARM)
    J.onLoadMap(MENU)
    h.menuOpen = true
    h.run()
    eq(#h.shown, 0, "default map as a standalone (the game's start): no message")
    J.stop()
end
-- hostile input to every entry point never raises
do
    ok(not J.start(nil) and not J.start(5) and not J.start({}), "start refuses nonsense")
    ok(not J.start({ maps = {}, log = {} }), "start refuses a half-made environment")
    local h = harness("host", WORLD)
    J.start(h.env)
    for _, v in ipairs({ 5, {}, "x", string.rep("y", 9999), false }) do
        ok(pcall(J.onLoadMap, v), "onLoadMap(junk) doesn't raise")
        ok(pcall(J.note, v), "note(junk) doesn't raise")
        ok(pcall(J.judge, v, v, v, v), "judge(junk) doesn't raise")
        ok(pcall(J.text, v, v), "text(junk) doesn't raise")
        ok(pcall(J.hostEntry, v, v), "hostEntry(junk) doesn't raise")
        ok(pcall(J.worldPackage, v), "worldPackage(junk) doesn't raise")
    end
    J.stop()
    ok(pcall(J.stop), "stop twice")
    eq(J.onLoadMap(WORLD), false, "onLoadMap before start does nothing")
end

-- refused maps (map service story 29): the start notice, the message after a stopped load, and no "missing" on top of it
do
    local WARM = "World /Game/Maps/Startup/GraphicsWarmup.GraphicsWarmup"
    local function refused(on) return { { folder = "DemoMap", level = LEVEL, name = "Demo Map", kind = "old", need = "0.54.0", on = on } } end
    J.stop()
    local h = harness("standalone", WARM)
    h.env.maps, h.env.refused = {}, refused(true)
    J.start(h.env)
    eq(J.notice(), true, "a refused map that is on: the start notice is queued")
    J.onLoadMap(WARM)
    h.clock = h.clock + 300 -- the startup screen waits for a key
    h.world = MENU
    J.onLoadMap(MENU)
    h.menuOpen = true
    h.run()
    ok(#h.shown == 1 and h.shown[1][1] == "Map needs an update" and h.shown[1][2]:find("Demo Map", 1, true), "shown once on the title menu, naming the map")
    h.run()
    eq(#h.shown, 1, "once")
    J.stop()
    h = harness("standalone", MENU)
    h.env.maps, h.env.refused = {}, refused(false)
    J.start(h.env)
    eq(J.notice(), false, "a refused map that is off: no start notice")
    eq(J.refused(LEVEL), true, "but a stopped load says why")
    h.menuOpen = true
    h.run()
    ok(h.shown[1] and h.shown[1][2]:find("wasn't loaded", 1, true), "after a stopped load: wasn't loaded")
    eq(J.note({}), false, "the game's travel failure right after adds no second message")
    eq(J.refused("/Game/Mods/Other/L"), false, "an unknown level: nothing")
    eq(J.refused(nil), false, "refused(nil)")
    J.stop()
    -- a joining client: the engine lands in the default map as a client from the menu; the refused message wins
    h = harness("client", MENU)
    h.env.maps, h.env.refused = {}, refused(true)
    J.start(h.env)
    J.onLoadMap(MENU)
    J.note({}) -- nothing queued before: the failure hook may run first
    J.refused(LEVEL)
    J.onLoadMap(WARM)
    J.onLoadMap(MENU)
    h.menuOpen = true
    h.run()
    ok(#h.shown == 1 and h.shown[1][1] == "Map needs an update", "client: the refused message, not 'Map mod missing'", h.shown[1] and h.shown[1][1])
    J.stop()
    -- shown before the default map loads: still no second message
    h = harness("client", MENU)
    h.env.maps, h.env.refused = {}, refused(true)
    J.start(h.env)
    J.onLoadMap(MENU)
    J.refused(LEVEL)
    h.menuOpen = true
    h.run()
    J.onLoadMap(WARM)
    J.onLoadMap(MENU)
    h.run()
    eq(#h.shown, 1, "client: shown first, then the default map: nothing more")
    -- later, another join fails on a map that isn't installed: that message comes back
    h.clock = h.clock + J.FAIL_QUIET_S + 1
    J.onLoadMap(WARM)
    J.onLoadMap(MENU)
    h.run()
    ok(#h.shown == 2 and h.shown[2][1] == "Couldn't join", "client: long after a stopped load, 'Couldn't join' again", h.shown[2] and h.shown[2][1])
    J.stop()
    -- the start notice not yet shown says nothing about a join: a failed join's message replaces it
    h = harness("client", MENU)
    h.env.maps, h.env.refused = {}, refused(true)
    J.start(h.env)
    J.onLoadMap(MENU)
    J.notice()
    J.onLoadMap(WARM)
    J.onLoadMap(MENU)
    h.menuOpen = true
    h.run()
    ok(#h.shown == 1 and h.shown[1][1] == "Couldn't join", "a pending start notice doesn't hide a failed join", h.shown[1] and h.shown[1][1])
    J.stop()
    -- nor does one just shown
    h = harness("standalone", MENU)
    h.env.maps, h.env.refused = {}, refused(true)
    J.start(h.env)
    J.notice()
    h.menuOpen = true
    h.run()
    eq(J.note({}), true, "a failed join right after the start notice still says why")
    J.stop()
end

print(("map_join_test: %d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
