-- UI design system story 9 (CAP-1, feature ui.spinner): a busy spinner. Exposed as core.ui.spinner:
--   create{ id = <string>, place = <intent|nil> } -> handle
--   setVisible(handle, visible)     remove(handle)     isShown(handle) -> boolean
--
-- A CircularThrobber (WBP_<Core>Spinner: SizeBox "Frame" -> CircularThrobber "Throbber") in the theme's spinner table:
-- nightmare the menus' (docs/game-ui-components.md 3.15: 25 pieces, period 5.946 s, black RoundedBox pieces outlined 1
-- white, corner radius 3), Polar Night 8 flat #eaeeed dots, period 1.2 s, 25 across (Design Notes decision 2). Its size is
-- the throbber's: twice its radius. place: any host or container, as text. It spins while shown (Slate animates it).
local BASE = (...):gsub("%.ui%.spinner$", "")
local C = require(BASE .. ".ui.common")
local P = require(BASE .. ".ui.place")
local X = require(BASE .. ".ui.text")
local A = require(BASE .. ".ui.assets")

---@class Nucleus.Ui.SpinnerOpts
---@field id string unique per mod
---@field place table? placement intent (see core.ui.place); default top-right

---@class Nucleus.Ui.Spinner
local SP = {}
local CREATE_KEYS = { id = true, place = true }
local S = { applies = 0 }

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
local function pre(fn) return C.UI .. ".spinner." .. fn end

local function apply(el, w, fresh)
    if fresh then el.drawn = nil end
    local th = X._themeOf(el)
    if el.drawn == th.name then return end
    local sp = th.spinner
    S.applies = S.applies + 1
    local t = w.Throbber
    C.count(); t:SetNumberOfPieces(sp.pieces)
    C.count(); t:SetPeriod(sp.period)
    C.count(); t:SetRadius(sp.radius)
    local c, o = sp.tint, sp.outline
    X._setter("SetThrobberLook", function() C.count(); w:SetThrobberLook(c.r, c.g, c.b, c.a, o.r, o.g, o.b, o.a, sp.outlineW, sp.pieceSize, sp.round) end)
    C.count(); w.Frame:SetWidthOverride(2 * sp.radius)
    C.count(); w.Frame:SetHeightOverride(2 * sp.radius)
    el.drawn = th.name
end

X.KIND.spinner = {
    pkg = C.SPINNER_PKG, short = C.SPINNER_SHORT, cls = C.SPINNER_CLASS,
    content = function(el, w, fresh)
        local ok, err = pcall(apply, el, w, fresh)
        if not ok then C.warnOnce("spinner draw:" .. el.id, "spinner '%s': drawing it failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(err)) end
    end,
    style = function() end,
}

local function spin(h, fn) return C.element(h, "spinner." .. fn, "spinner") end

---Creates a busy spinner, or updates the one with the same id.
---@param opts Nucleus.Ui.SpinnerOpts
---@param ... any no further arguments (extra ones raise)
---@return table handle spinner handle
---@since 0.41.0
function SP.create(opts, ...)
    C.enter("spinner.create")
    local p = pre("create")
    if type(opts) ~= "table" then C.fail("%s: expected a table { id, place }, got %s", p, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", p, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not CREATE_KEYS[k] then C.fail("%s: unknown key %s (valid: id, place)", p, C.describe(k)) end
    end
    local id = X._validId(opts.id, "spinner.create")
    if opts.place ~= nil and type(opts.place) ~= "table" then C.fail("%s: place must be a table or nil, got %s", p, C.describe(opts.place)) end
    local intent = opts.place or { corner = "top-right" }
    local place = P.validate(intent)
    local el = X._existing(id, "spinner", "spinner.create")
    if place.panelEl then
        if not (el and el.panel == place.panelEl) then X._checkJoin(place.panelEl, "spinner", "spinner.create") end
    end
    A.ensureLoadMapHook()
    if el then
        P.place(el.handle, intent)
        return el.handle
    end
    el = X._new("spinner", id, { style = X.resolveStyle(nil) }, place)
    return el.handle
end

---Shows or hides the spinner.
---@param h table spinner handle
---@param ... any one argument: visible (boolean)
---@overload fun(h: table, visible: boolean)
---@since 0.41.0
function SP.setVisible(h, ...)
    C.enter("spinner.setVisible")
    local el = spin(h, "setVisible")
    if select("#", ...) ~= 1 then C.fail("%s: expected 2 arguments (handle, visible), got %d", pre("setVisible"), 1 + select("#", ...)) end
    local v = (...)
    if type(v) ~= "boolean" then C.fail("%s: visible must be a boolean, got %s", pre("setVisible"), C.describe(v)) end
    X._setVisible(el, v)
end

---Removes the spinner (idempotent).
---@param h table spinner handle
---@param ... any no further arguments (extra ones raise)
---@since 0.41.0
function SP.remove(h, ...)
    C.enter("spinner.remove")
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (handle), got %d", pre("remove"), 1 + select("#", ...)) end
    if type(h) == "table" and C.removedHandle[h] then return end -- idempotent
    X._remove(spin(h, "remove"))
end

---Whether the spinner is drawn now.
---@param h table spinner handle
---@param ... any no further arguments (extra ones raise)
---@return boolean
---@since 0.41.0
function SP.isShown(h, ...)
    C.enter("spinner.isShown")
    local el = spin(h, "isShown")
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (handle), got %d", pre("isShown"), 1 + select("#", ...)) end
    return X._shown(el)
end

function SP.stats() return { applies = S.applies } end
SP._apply = apply
return SP
