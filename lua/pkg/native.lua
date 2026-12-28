-- The one place Lua calls core's natives (<Core>_<Name> globals registered by the DLL) and reads their answers
-- (architecture review 2026-12-20, story 7; core v0 story 80). Pure: no UE4SS API, never raises.
--
--   call(key, ...) -> true, ...results  |  false, "native part missing" | "error: <first line>"
--       The native is looked up on every call (never cached): a hot reload registers a new one.
--   count(s [, maxDigits]) -> integer, or nil: a natives' answer field that must be 1..maxDigits (default 9) decimal digits.
--   reason(r, why) -> the reason string a native gave with a nil result (at most 1024 bytes), else "bad answer".
--   offGameThread(name) -> true when <name>_Deref refuses a never-issued handle because the caller is off the game
--       thread (the refusal text of native/src/core_shared.cpp require_game_thread is known only here).
local M = {}

-- core_shared.cpp: "<fn> refused: called off the game thread"
M.OFF_THREAD_TEXT = "off the game thread"
local PROBE = (1 << 53) - 1 -- a handle never issued: <Core>_Deref refuses it off the game thread, returns nil on it

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end

function M.call(key, ...)
    local fn = _G[key]
    if type(fn) ~= "function" then return false, "native part missing" end
    local res = table.pack(pcall(fn, ...))
    if not res[1] then return false, "error: " .. (firstLine(res[2]) or "?") end
    return true, table.unpack(res, 2, res.n)
end

function M.count(s, maxDigits)
    if type(s) ~= "string" or not s:match("^%d+$") or #s > (maxDigits or 9) then return nil end
    return math.tointeger(tonumber(s))
end

function M.reason(r, why)
    if r == nil and type(why) == "string" and #why <= 1024 then return why end
    return "bad answer"
end

function M.offGameThread(name)
    local deref = rawget(_G, tostring(name) .. "_Deref")
    if type(deref) ~= "function" then return false end
    local ok, err = pcall(deref, PROBE)
    return not ok and tostring(err):find(M.OFF_THREAD_TEXT, 1, true) ~= nil
end

-- Map service story 29: the levels <name>_MapGuard stops from loading (replaces the whole list). true | false, why.
function M.mapGuard(name, levels) return M.call(tostring(name) .. "_MapGuard", levels) end

-- The level the guard last stopped (then forgotten), or nil. A missing or broken native is nil.
function M.mapGuardTake(name)
    local ok, level = M.call(tostring(name) .. "_MapGuardTake")
    if ok and type(level) == "string" and #level <= 200 then return level end
    return nil
end

return M
