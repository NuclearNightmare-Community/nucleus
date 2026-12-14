-- One-line, mod-tagged logging for core and its dependents (api-contract.md, "<core>.log").
-- UE4SS.log shows only the first line of a multi-line print, so every message is flattened to one line.
---@class Nucleus.Log
local M = {}

local function render(fmt, ...)
    local ok, msg = pcall(string.format, fmt, ...)
    if not ok then msg = tostring(fmt) .. " [log format error: " .. tostring(msg) .. "]" end
    return (msg:gsub("\r?\n", " | "))
end

---@class Nucleus.LogOpts
---@field debug? boolean true to print debug lines (default false)

-- log.new(tag, { debug = false }) -> logger with info, warn, error, debug.
---Makes a logger whose lines are tagged "[tag]" and flattened to one line.
---@param tag string the tag shown in brackets before every line (usually the mod's name)
---@param opts? Nucleus.LogOpts options; debug = true turns debug lines on
---@return Nucleus.Logger logger the logger
---@since 0.1.0
function M.new(tag, opts)
    local prefix = "[" .. tostring(tag) .. "] "
    ---@class Nucleus.Logger
    local L = { debugEnabled = (opts and opts.debug) == true }
    local function emit(level, fmt, ...)
        print(prefix .. level .. render(fmt, ...) .. "\n")
    end
    ---Prints an info line (string.format rules; a bad format is printed as is, never raises).
    ---@param fmt string format string
    ---@param ... any format arguments
    ---@since 0.1.0
    function L.info(fmt, ...) emit("", fmt, ...) end
    ---Prints a line marked WARN.
    ---@param fmt string format string
    ---@param ... any format arguments
    ---@since 0.1.0
    function L.warn(fmt, ...) emit("WARN ", fmt, ...) end
    ---Prints a line marked ERROR.
    ---@param fmt string format string
    ---@param ... any format arguments
    ---@since 0.1.0
    function L.error(fmt, ...) emit("ERROR ", fmt, ...) end
    ---Prints a line marked DEBUG, only when the logger was made with debug = true.
    ---@param fmt string format string
    ---@param ... any format arguments
    ---@since 0.1.0
    function L.debug(fmt, ...) if L.debugEnabled then emit("DEBUG ", fmt, ...) end end
    return L
end

return M
