-- core.world (core story 84): which world this machine is in, one record per loaded world. A world is one loaded copy of
-- a level: hosting the same map twice gives two worlds. Core's state owns the record (main.lua calls open, load after
-- the net role is decided, and close) and shares it in one string, so a reader never sees half a change:
--   <core>.world = "<n>|<role>|<map>"      "4|host|/Game/Maps/SmallLoweIsland/SmallMap"
-- n rises by one on every map load and continues from the stored value after a core reload; it stays internal. An empty
-- map means no loaded world. This module in a dependent's state reads the record and calls watchers once per n.
--
--   get() -> role, map|nil          role is what core.net.role() gives now; map is the level's package path
--   watch(fn) -> id                 fn(role, map), once per world, the current one included (never inside watch)
--   unwatch(id) -> true | false
--
-- Game thread only, after connect. Caller bugs raise one clean error "<core>.world.<fn>: <problem>". Watchers run under
-- pcall on the game thread: from this state's LoadMap post-hook (core registered its own first, so the record is already
-- published; all mods' LoadMap post-hooks run in registration order), and from a 250 ms poll that runs only while a watch
-- exists (the first call, and a reloaded core, whose hook then runs last). From the hook a watcher runs through core.ui's
-- callDependent: core.ui called there registers no hook (unsafe while the hooks run) and attaches on a later tick.
-- No watcher gets a game object.
local BASE = (...):gsub("%.world$", "")
local V = require(BASE .. ".version")
local U = require(BASE .. ".util")

local NAME, LOWER = V.name, V.name:lower()
local FN = LOWER .. ".world."
local KEY = LOWER .. ".world"
local POLL_MS = 250
local MAX_WATCHES = 64
local MAX_RECORD = 512
local MAX_N = 999999999999999
local ROLES = { none = true, standalone = true, host = true, client = true }

---@class Nucleus.World
---@field MAX_WATCHES integer most watches one mod can hold
local M = {}
M.MAX_WATCHES = MAX_WATCHES
M.MAX_RECORD = MAX_RECORD
M.KEY = KEY

-- ---------------------------------------------------------------- the record
local function validMap(map)
    return #map <= U.MAX_WORLD and map:sub(1, 6) == "/Game/" and map:find("^/[%w_/%-]+$") ~= nil
end

-- encode(n, role, map|nil) -> the record string
function M.encode(n, role, map)
    return string.format("%d|%s|%s", n, ROLES[role] and role or "none", type(map) == "string" and validMap(map) and map or "")
end

-- decode(s) -> { n, role, map|nil } | nil, why. Never raises.
function M.decode(s)
    if s == nil then return nil, "missing" end
    if type(s) ~= "string" then return nil, "not a string" end
    if #s > MAX_RECORD then return nil, "over " .. MAX_RECORD .. " bytes" end
    local digits, role, map = s:match("^(%d+)|(%a+)|([^|]*)$")
    if not digits or #digits > 15 or not ROLES[role] or (map ~= "" and not validMap(map)) then return nil, "malformed" end
    return { n = math.tointeger(tonumber(digits)), role = role, map = map ~= "" and map or nil }
end

-- ---------------------------------------------------------------- core's side
local core = { env = nil, n = 0 }
local outsideWarned = false

local function publish(role, map)
    local env = core.env
    if not env then return end
    env.set(KEY, M.encode(core.n, role, map))
end

-- open{ log, get(key), set(key, value) }: continues the stored number and publishes "no world".
function M.open(env)
    core.env, core.n, outsideWarned = env, 0, false
    local ok, stored = pcall(env.get, KEY)
    local prev = ok and M.decode(stored) or nil
    if prev then core.n = prev.n end
    publish("none", nil)
end

-- load(role, fullName|nil): one more world. fullName is the loaded UWorld's full name, nil when the load gave none.
function M.load(role, fullName)
    if not core.env then return end
    core.n = core.n < MAX_N and core.n + 1 or 0
    local map = U.worldPackage(fullName)
    if type(fullName) == "string" and not map and not outsideWarned then
        outsideWarned = true
        pcall(core.env.log.warn, "WORLD '%s' is not a level under /Game/; core.world gives it no map and calls no watcher (further ones not logged)", U.quote(fullName))
    end
    publish(role, map)
end

-- close(): core is stopping; no world from here on.
function M.close()
    publish("none", nil)
end

-- ---------------------------------------------------------------- the dependent's side
local B = { bound = false } -- log, role, getShared, inHook
local watches, order, nextId = {}, {}, 0
local poll = { gen = 0, running = false, handle = nil }
local hooked = false
local warned = {}

local function fail(fn, fmt, ...)
    local ok, msg = pcall(string.format, fmt, ...)
    error(FN .. fn .. ": " .. (ok and msg or tostring(fmt)), 0)
end

-- Off the game thread? (util.offGameThread; tests replace M._offGameThread)
M._offGameThread = U.offGameThread

local function enter(fn)
    if not B.bound then fail(fn, "called before connect") end
    if M._offGameThread() then fail(fn, "called off the game thread") end
end

local function warnOnce(key, fmt, ...)
    if warned[key] then return end
    warned[key] = true
    if B.log and B.log.warn then pcall(B.log.warn, fmt, ...) end
end

-- The current record, or nil (read as no world; one WARN).
local function read()
    local ok, raw = pcall(B.getShared, KEY)
    if not ok then raw = nil end
    local r, why = M.decode(raw)
    if not r then warnOnce("record", "%s.world: the shared value %s is %s; read as no world", NAME, KEY, tostring(why)) end
    return r
end

-- The role core.net.role() gives now; the record's when this state has no core.net.
local function roleNow(r)
    if B.role then
        local ok, role = pcall(B.role)
        if ok and ROLES[role] then return role end
    end
    return r and r.role or "none"
end

-- Calls every watcher that hasn't had this world. A copy of the ids: a watch made by a watcher waits for the next call.
local function dispatch(r, run)
    if not r or not r.map then return end
    local ids = { table.unpack(order) }
    for _, id in ipairs(ids) do
        local w = watches[id]
        if w and w.n ~= r.n then
            w.n = r.n
            local ok, err = (run or pcall)(w.fn, roleNow(r), r.map)
            if not ok and not w.faulted then
                w.faulted = true
                if B.log and B.log.error then
                    pcall(B.log.error, "%s.world watch %d failed: %s (further failures of this watch not logged)", NAME, w.id, U.firstLine(err))
                end
            end
        end
    end
end

local function tick()
    if #order > 0 then dispatch(read()) end
end
M._tick = tick

-- This state's LoadMap post-hook. A reloaded core's hook runs after this one: its record is then still the previous
-- world's, so it must name the level just loaded (the poll delivers it otherwise).
local function onLoadMap(world)
    if #order == 0 then return end
    local r = read()
    if r and r.map and r.map == U.worldPackage(world:get():GetFullName()) then dispatch(r, B.inHook) end
end

local function stopPoll()
    if poll.running then U.stopLoop(poll) end
end

local function startPoll()
    if poll.running then return end
    local ok, why = U.loop(POLL_MS, poll, function()
        local okT, err = pcall(tick)
        if not okT then warnOnce("poll", "%s.world poll failed: %s (further failures not logged)", NAME, U.firstLine(err)) end
    end, true)
    if not ok then warnOnce("start", "%s.world poll could not start: %s", NAME, tostring(why)) end
end

---Tells this machine's part and the level it is in. Game thread, after connect.
---@return "none"|"standalone"|"host"|"client" role what core.net.role() gives now
---@return string|nil map the level's package path ("/Game/..."), or nil with no loaded world
---@since 0.58.0
---@param ... any ignored; extra arguments raise
function M.get(...)
    enter("get")
    if select("#", ...) > 0 then fail("get", "takes no arguments") end
    local r = read()
    return roleNow(r), r and r.map or nil
end

---Watches worlds: fn(role, map) runs once per loaded world, the current one included (never inside watch; under pcall, on the game thread).
---@param fn fun(role: "none"|"standalone"|"host"|"client", map: string) the watcher
---@return integer id the id for unwatch (at most MAX_WATCHES watches)
---@since 0.58.0
---@param ... any ignored; extra arguments raise
function M.watch(fn, ...)
    enter("watch")
    if select("#", ...) > 0 then fail("watch", "takes 1 argument (fn)") end
    if type(fn) ~= "function" then fail("watch", "fn must be a function, got %s", type(fn)) end
    if #order >= MAX_WATCHES then fail("watch", "%d watches in this mod, cap %d", #order, MAX_WATCHES) end
    nextId = nextId + 1
    watches[nextId] = { id = nextId, fn = fn }
    order[#order + 1] = nextId
    startPoll()
    return nextId
end

---Removes a watch.
---@param id integer the id watch returned
---@return boolean removed false when there was no such watch
---@since 0.58.0
---@param ... any ignored; extra arguments raise
function M.unwatch(id, ...)
    enter("unwatch")
    if type(id) ~= "number" then fail("unwatch", "id must be a number, got %s", type(id)) end
    if select("#", ...) > 0 then fail("unwatch", "takes 1 argument (id)") end
    local i = math.tointeger(id)
    if i == nil or not watches[i] then return false end
    watches[i] = nil
    for k, t in ipairs(order) do if t == i then table.remove(order, k) break end end
    if #order == 0 then stopPoll() end
    return true
end

-- The api table connect hands out (core.world).
M.API = { get = M.get, watch = M.watch, unwatch = M.unwatch }

-- bind{ log, role, getShared, inHook }: inHook(fn, ...) runs a watcher from the hook and returns as pcall does. Called by connect (from its game-thread loop, so never while LoadMap hooks are running).
function M.bind(b)
    B = {
        bound = true, log = b.log, role = b.role, inHook = b.inHook,
        getShared = b.getShared or function(k) return ModRef:GetSharedVariable(k) end,
    }
    if not hooked then
        local ok, err = pcall(RegisterLoadMapPostHook, function(_, world)
            local okH, errH = pcall(onLoadMap, world)
            if not okH then warnOnce("hook", "%s.world LoadMap hook failed: %s (further failures not logged)", NAME, U.firstLine(errH)) end
        end)
        if ok then hooked = true
        else warnOnce("register", "%s.world LoadMap hook could not be registered (%s); watchers are called by the poll only", NAME, U.firstLine(err)) end
    end
end

-- Test hook: back to the unconnected state.
function M._reset()
    stopPoll()
    B = { bound = false }
    watches, order, nextId = {}, {}, 0
    poll = { gen = 0, running = false, handle = nil }
    hooked, warned = false, {}
    core, outsideWarned = { env = nil, n = 0 }, false
end

return M
