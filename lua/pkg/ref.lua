-- Weak handles over core's natives (api-contract.md, "C++ natives"). Dependents keep handles, never UObjects.
-- The natives validate everything themselves; these wrappers only turn a non-object into a clean error.
local BASE = (...):gsub("%.ref$", "")
local V = require(BASE .. ".version")
local U = require(BASE .. ".util")

---@class Nucleus.Ref
local M = {}
local NAME = V.name

local function native(suffix)
    local fn = _G[NAME .. suffix]
    if type(fn) ~= "function" then error(NAME .. "'s native part is not loaded (" .. NAME .. suffix .. " missing)", 3) end
    return fn
end

-- ref(obj) -> handle. obj must be live now (just found or created); game thread only after load.
---Makes a weak handle for a live UObject; keep the handle, never the object.
---@param obj userdata a UObject that is alive now (just found or created)
---@return integer handle the weak handle; raises when obj is not a UObject
---@since 0.1.0
function M.ref(obj)
    if type(obj) ~= "userdata" then error("ref: expected a UObject, got " .. type(obj), 2) end
    local ok, addr = pcall(function() return obj:GetAddress() end)
    if not ok or math.type(addr) ~= "integer" then error("ref: expected a UObject (it has no GetAddress)", 2) end
    return native("_Ref")(addr)
end

-- deref(handle) -> obj or nil. nil once the object is gone, its slot reused, or the handle freed.
---Turns a weak handle back into its object while it is still alive.
---@param handle integer|nil a handle from ref (nil gives nil)
---@return userdata|nil obj the object, or nil once it is gone, its slot reused or the handle freed
---@since 0.1.0
function M.deref(handle)
    if handle == nil then return nil end
    return native("_Deref")(handle)
end

---Releases a weak handle (nil does nothing).
---@param handle integer|nil a handle from ref
---@since 0.1.0
function M.free(handle)
    if handle ~= nil then native("_RefFree")(handle) end
end

local offThreadWarned = false

-- alive(value) -> boolean: util.alive (type gate, address, garbage flag) behind a thread guard. Never raises.
---Tells whether a value is a live UObject (core.alive). Never raises; false for anything else, and off the game thread.
---@param value any
---@return boolean alive false for a non-object, a destroyed object, or a call off the game thread
---@since 0.58.0
function M.alive(value)
    if not U.isUObject(value) then return false end
    if U.offGameThread() then
        if not offThreadWarned then
            offThreadWarned = true
            local msg = NAME .. ".alive: called off the game thread; answered false (further calls not logged)"
            if U.log and U.log.warn then pcall(U.log.warn, "%s", msg) else print("[" .. NAME .. "] WARN " .. msg .. "\n") end
        end
        return false
    end
    return U.alive(value) == true
end

return M
