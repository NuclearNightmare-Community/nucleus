-- UI design system story 1: core.ui.theme, the read-only view of core's themes (theme.lua), so another mod can match a
-- theme's sizes and colours without reaching into core's internals.
--   get(name) -> a deep copy of the theme's tokens (name: "nightmare" | "polar-night"); changing it changes nothing in core
--   names()   -> { "nightmare", "polar-night" } (a new list each call)
-- Game thread only, after connect, like every core.ui call. A bad name raises
-- "<core>.ui.theme.get: name must be one of nightmare, polar-night, got <value>". Nothing registers or changes a theme.
local BASE = (...):gsub("%.ui%.themes$", "")
local C = require(BASE .. ".ui.common")
local TH = require(BASE .. ".ui.theme")

---@class Nucleus.Ui.Theme
local T = {}
local LIST = table.concat(TH.names, ", ")

---A deep copy of a theme's tokens (core.ui.theme.get); changing it changes nothing in core.
---@param name "nightmare"|"polar-night" the theme
---@param ... any ignored; extra arguments raise
---@return table tokens
---@since 0.41.0
function T.get(name, ...)
    C.enter("theme.get")
    local pre = C.UI .. ".theme.get"
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (name), got %d", pre, 1 + select("#", ...)) end
    if type(name) ~= "string" or TH.themes[name] == nil then
        C.fail("%s: name must be one of %s, got %s", pre, LIST, C.describe(name))
    end
    return TH.deepCopy(TH.themes[name])
end

---The theme names (core.ui.theme.names), a new list each call.
---@param ... any ignored; extra arguments raise
---@return string[] names
---@since 0.41.0
function T.names(...)
    C.enter("theme.names")
    if select("#", ...) > 0 then C.fail("%s.theme.names: expected 0 arguments, got %d", C.UI, select("#", ...)) end
    return { table.unpack(TH.names) }
end

return T
