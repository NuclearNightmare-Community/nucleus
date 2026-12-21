-- Shared small helpers for core's Lua (architecture review 2026-12-20, story 7; core v0 story 80). One copy of what used
-- to be pasted into 36 files. Never raises. UObjects are never kept here (AGENTS.md): alive caches only the two
-- KismetSystemLibrary objects and re-finds them when they go stale.
--
--   firstLine(e)           first line of tostring(e) (an error message in one log line)
--   quote(s)               at most 64 printable bytes of untrusted text, the rest "?"
--   alive(o)               true when o is a live UObject: a UE4SS wrapper type, a valid address, and not marked garbage
--                          (KismetSystemLibrary:IsValid as a UFunction; UE4SS's own o:IsValid() only checks the address,
--                          and FindAllOf keeps returning destroyed actors until the next GC). Logs one warning if it raises.
--   isUObject(v)           userdata check alive uses (unit tests replace it for table fakes)
--   bind(log)              the logger alive's warning goes to (print before that)
--   offGameThread()        true when called off the game thread (native.offGameThread of core's name)
--   try(f, ...)            pcall; the first return value, or nil on a raise
--   tryOnce(key, log, f, ...)  as try, and logs the first failure per key once (log.warn)
--   loop(ms, st, fn)       a gen-counted LoopInGameThreadWithDelay: st = { gen, running, handle }
--   stopLoop(st)           retire the loop's generation (its next tick cancels itself)
local M = {}
local BASE = (...):gsub("%.util$", "")
local native = require(BASE .. ".native")

function M.firstLine(e) return (tostring(e):match("^[^\n]*")) end
local firstLine = M.firstLine

function M.quote(s) return (tostring(s):sub(1, 64):gsub("[^%w%p ]", "?")) end

-- ---------------------------------------------------------------- alive
local KSL_ISVALID, KSL_CDO = "/Script/Engine.KismetSystemLibrary:IsValid", "/Script/Engine.Default__KismetSystemLibrary"
local ksl = { fn = nil, cdo = nil }
local warned = {}
local aliveWarned = false -- (its own flag: a tryOnce key can never suppress alive's one warning)
-- The wrapper types UE4SS gives a UObject (ui/common.lua's gate): anything else is not an object at all.
local WRAPPERS = {
    UObject = true, AActor = true, UClass = true, UFunction = true, UStruct = true,
    UEnum = true, UWorld = true, UInterface = true, UDataTable = true,
}
M.log = nil

function M.bind(log) M.log = log end

function M.isUObject(v) return type(v) == "userdata" end

local function valid(o)
    if not M.isUObject(o) then return false end
    local ok, v = pcall(function() return o:IsValid() end)
    return ok and v == true
end

local function find(path)
    local ok, o = pcall(StaticFindObject, path)
    if ok and o ~= nil and valid(o) then return o end
    return nil
end

local function kslIsValid(o)
    if not valid(ksl.fn) then ksl.fn = find(KSL_ISVALID) end
    if not valid(ksl.cdo) then ksl.cdo = find(KSL_CDO) end
    if not ksl.fn or not ksl.cdo then return false end
    return ksl.fn(ksl.cdo, o) -- (ksl:IsValid(o) would reach UE4SS's own method and test ksl, not o)
end

function M.alive(o)
    if not M.isUObject(o) then return false end
    local okT, t = pcall(function() return o:type() end)
    if not (okT and type(t) == "string" and WRAPPERS[t]) then return false end
    if not valid(o) then return false end
    local ok, r = pcall(kslIsValid, o)
    if not ok then
        if not aliveWarned then
            aliveWarned = true
            local msg = ("KismetSystemLibrary:IsValid raised for a %s (%s); answered not alive"):format(t, firstLine(r))
            if M.log and M.log.warn then pcall(M.log.warn, "%s", msg) else print("[util] " .. msg .. "\n") end
        end
        return false
    end
    return r == true
end

-- ---------------------------------------------------------------- the game thread
local coreName
function M.offGameThread()
    if not coreName then
        local ok, v = pcall(require, BASE .. ".version")
        coreName = ok and type(v) == "table" and type(v.name) == "string" and v.name or nil
        if not coreName then return false end
    end
    return native.offGameThread(coreName)
end

-- ---------------------------------------------------------------- try
function M.try(f, ...)
    local ok, v = pcall(f, ...)
    if ok then return v end
    return nil
end

function M.tryOnce(key, log, f, ...)
    local ok, v = pcall(f, ...)
    if ok then return v end
    if not warned[key] then
        warned[key] = true
        if log and log.warn then pcall(log.warn, "%s failed: %s (further failures not logged)", tostring(key), firstLine(v)) end
    end
    return nil
end

-- ---------------------------------------------------------------- loop
-- loop(ms, st, fn, strict): starts fn on the game thread every ms; a tick of a retired generation cancels its own loop.
-- st is any table ({ gen, running, handle } are made when missing). Restarting retires the previous generation first.
-- strict: a registration that returns no integer handle can't be cancelled, so it counts as a failure (its generation is
-- retired and it never works). Returns true, or false, reason (st.running false).
function M.loop(ms, st, fn, strict)
    st.gen = (st.gen or 0) + 1
    local mine, handle = st.gen, nil
    local ok, res = pcall(LoopInGameThreadWithDelay, ms, function()
        if mine ~= st.gen then
            if handle then pcall(CancelDelayedAction, handle) end
            return
        end
        fn() -- (the result is dropped: a tick can't stop its loop by returning true; use stopLoop)
    end)
    if not ok then
        st.running = false
        return false, firstLine(res)
    end
    if math.type(res) == "integer" then
        handle, st.handle = res, res
    elseif strict then
        st.gen, st.running = st.gen + 1, false
        return false, "LoopInGameThreadWithDelay returned " .. tostring(res)
    end
    st.running = true
    return true
end

function M.stopLoop(st)
    st.gen = (st.gen or 0) + 1
    st.running = false
    if st.handle then pcall(CancelDelayedAction, st.handle) st.handle = nil end
end

return M
