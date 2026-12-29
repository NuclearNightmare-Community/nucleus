-- core.debug (core story 65, Dev Tools D2a): read-only counts of what core has seen since it started. Counts only: no
-- object, name, path or request content ever appears in them. Over core's channel op debug-stats (core's Lua state owns
-- the fault, call and slow-tick counters; its native part owns the live weak-handle count). Never raises.
local N = require((...):gsub("%.debugstats$", "") .. ".native")
---@class Nucleus.DebugStats
local M = {}

local bound = { call = nil, log = nil }
local warned = false

-- Called once by connect (client.lua): the channel call and the dependent's logger.
function M.bind(opts)
    bound.call, bound.log = opts and opts.call or nil, opts and opts.log or nil
end

local function refuse(why)
    if not warned and bound.log then
        warned = true
        bound.log.warn("debug.stats refused: %s", why)
    end
    return nil, why
end


---@class Nucleus.DebugStatsResult
---@field faults integer faults caught: channel handlers that threw plus the native part's caught faults
---@field handles integer weak handles alive now (made by Nucleus_Ref, not yet freed)
---@field calls integer channel requests core has answered (the HUD's slow-tick reports excluded; this read counts)
---@field slowTicks integer HUD ticks over the 1000 us limit, every one (the warning is rate-limited, this is not)
---@field nativeMissing? boolean true when the native part lacks the handle count (handles is then 0)

---Reads core's debug counts: a fresh table of non-negative integers each call. Takes no arguments; never raises.
---Unsupported: read-only counts for diagnostic tools (Dev Tools); the counted things are internal. It may change in any release.
---@param ... any no argument is accepted; any argument returns nil, "takes no arguments"
---@return Nucleus.DebugStatsResult|nil stats the counts, or nil with a reason
---@return string? reason when nil: "takes no arguments", "core is not connected", the channel's reply, or "bad answer"
---@since 0.55.0
function M.stats(...)
    if select("#", ...) ~= 0 then return refuse("takes no arguments") end
    if type(bound.call) ~= "function" then return nil, "core is not connected" end
    local okC, ok, reply = pcall(bound.call, "debug-stats")
    if not okC then return nil, "call failed" end
    if not ok then return nil, type(reply) == "string" and reply:sub(1, 160) or "bad answer" end
    if type(reply) ~= "string" or #reply > 256 then return nil, "bad answer" end
    local f, h, c, s, rest = reply:match("^faults=(%d+) handles=(%d+) calls=(%d+) slowTicks=(%d+)(.*)$")
    f, h, c, s = N.count(f, 16), N.count(h, 16), N.count(c, 16), N.count(s, 16)
    if not (f and h and c and s) or (rest ~= "" and rest ~= " nativeMissing=1") then return nil, "bad answer" end
    local out = { faults = f, handles = h, calls = c, slowTicks = s }
    if rest ~= "" then out.nativeMissing = true end
    return out
end

return M