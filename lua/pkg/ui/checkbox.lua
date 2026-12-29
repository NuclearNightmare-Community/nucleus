-- UI-11 (Mod Manager story 4, core 0.10.0, core story 26): checkboxes. Exposed as core.ui.checkbox on the connect API:
--   create{ id = <string>, checked = <boolean|nil>, onChange = <function>, place = <intent|nil>, enabled = <boolean|nil>,
--           tooltip = <tooltip|nil>, size = 16..64 | nil, focusable = <boolean|nil> } -> handle
--   get(handle) -> boolean          set(handle, checked)            setEnabled(handle, enabled)
--   setVisible(handle, visible)     remove(handle)                  isShown(handle) -> boolean
--   setTooltip(handle, <tooltip> | nil)
--
-- A checkbox is an icon-only WBP_<Core>Button (button.lua). Its look is two theme tokens (story 16): nightmare draws the
-- game's checkbox_ticked / checkbox_unticked textures (the allow-listed game textures, loaded by path at runtime and never
-- shipped; core's checkbox-on / checkbox-off icons when they can't be loaded), Polar Night core's own flat icons tinted by the
-- theme's accent (on) and dim (off); a live theme change draws it again, the state kept, size x size canvas units (default: the theme's checkboxSize, 22 nightmare, 28 Polar Night), lit on hover like an icon-only button. It keeps its
-- size in panels, lists and rows. A real click toggles it and runs onChange(handle, checked) on the game thread inside
-- pcall, exactly once per click (the button hook's 250 ms repeat rule applies); set never calls back. A throwing
-- onChange is logged once per checkbox and the checkbox keeps working. enabled = false keeps it visible, dimmed (the
-- disabled opacity, like a disabled button) and ignores clicks: read-only settings use it.
-- focusable = false (UI design system story 23, core 0.51.1) makes it a mouse-only control: keys and the pad skip it
-- (focus.lua) and a click still toggles it; default true. Creating the same id again sets it again.
--
-- The click arrives through the button widget's one click hook per Lua state (button.lua), registered from the UI poll
-- once a checkbox exists, never inside a hook; the dispatch routes by element kind. Inside that hook the new texture
-- comes from the asset cache only (both textures are loaded when the checkbox is created and preloaded after every map
-- load); a miss is applied on the next 500 ms tick. Only on hosts with a cursor (journal, menu, screen).
local BASE = (...):gsub("%.ui%.checkbox$", "")
local C = require(BASE .. ".ui.common")
local H = require(BASE .. ".ui.hud")
local P = require(BASE .. ".ui.place")
local X = require(BASE .. ".ui.text")
local A = require(BASE .. ".ui.assets")
local I = require(BASE .. ".ui.image")
local B = require(BASE .. ".ui.button")
local St = require(BASE .. ".ui.strings")
local theme = require(BASE .. ".ui.theme")

---@class Nucleus.Ui.CheckboxOpts
---@field id string unique per mod
---@field checked boolean? initial state (default false)
---@field onChange fun(handle: table, checked: boolean, target: string|integer|nil) called on a click, on the game thread, inside pcall
---@field place table? placement intent (see core.ui.place); default top-right
---@field enabled boolean? false: visible, dimmed, ignores clicks (default true)
---@field tooltip (string|table<string,string>)? tooltip text or texts by language
---@field size number? side in canvas units, 16..64 (default: the theme's)
---@field focusable boolean? false: mouse-only, keys and the pad skip it (default true)
---@field target (string|integer)? bound action: handed to `onChange` as a third argument
---@field check (fun(target: string|integer): boolean)? refuses a click whose target no longer passes (needs `target`)

---@class Nucleus.Ui.Checkbox
local K = {}
local SIZE_MIN, SIZE_MAX = 16, 64
local CREATE_KEYS = { id = true, checked = true, onChange = true, place = true, enabled = true, tooltip = true, size = true, focusable = true,
    target = true, check = true } -- story 25: bound actions
local S = { toggles = 0, throws = 0 }

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
-- Story 16: the source comes from the element's theme (nightmare: the game's textures; Polar Night: core's flat icons).
local function sourceFor(checked, th)
    th = th or theme
    return checked and th.checkboxOn or th.checkboxOff
end

-- ---------------------------------------------------------------- the kind (the button widget, icon only)

local function sync(el)
    local okT, th = pcall(C.themeOf, el)
    el.icon = sourceFor(el.checked, okT and th or nil)
    el.label = ""
end

local applyState
X.KIND.checkbox = {
    pkg = C.BUTTON_PKG, short = C.BUTTON_SHORT, cls = C.BUTTON_CLASS,
    content = function(el, w, fresh)
        sync(el)
        B._content(el, w, fresh)
    end,
    style = function(el, w, fresh)
        B._style(el, w, fresh)
        if not fresh then
            -- story 16: a live theme change draws the new theme's icon source and tints, the state kept
            local ok, err = pcall(applyState, el, w)
            if not ok then C.warnOnce("checkbox:" .. el.id, "checkbox '%s': drawing the theme failed: %s", el.id, firstLine(err)) end
        end
    end,
}

-- The icon for the current state on the live widget (set, and a click).
function applyState(el, w)
    sync(el)
    B._applyIcon(el, w, false)
    if el.colorKey ~= "focus" then B._applyColors(el, w) -- UI design system story 1: the ticked / unticked tints
    elseif el.chipOn then
        -- the chip is on: its content keeps the checkbox's own colours (button.lua B._chip), so a toggle shows the new
        -- ticked or unticked tint at once (colorKey stays "focus": its own style puts its key back on unfocus)
        local _, n, h = B._ownColors(el)
        C.count(); w:SetContentColors(n.r, n.g, n.b, n.a, h.r, h.g, h.b, h.a)
        B._pressedColor(el, w)
    end
end

-- A click that passed the button hook's checks (its own tag and live widget, enabled, visible, not a repeat).
B._kindDispatch.checkbox = function(el, w)
    if not C.bindingGate(el) then return end -- story 25: a refused click leaves the state as it was
    el.checked = not el.checked
    S.toggles = S.toggles + 1
    C.inDispatch = C.inDispatch + 1
    local okA, errA = pcall(applyState, el, w)
    C.inDispatch = C.inDispatch - 1
    if not okA then C.warnOnce("checkbox:" .. el.id, "checkbox '%s': showing its state failed: %s", el.id, firstLine(errA)) end
    if C.debugOn() then C.log.debug("ui checkbox '%s' clicked: %s", el.id, tostring(el.checked)) end
    local ok, err
    if el.target ~= nil then ok, err = C.callDependent(el.onChange, el.handle, el.checked, el.target) -- story 25
    else ok, err = C.callDependent(el.onChange, el.handle, el.checked) end -- core story 37: no load inside the hook
    if not ok then
        S.throws = S.throws + 1
        if not el.warnedChange then
            el.warnedChange = true
            C.log.warn("checkbox '%s' onChange: %s", el.id, firstLine(err))
        end
    end
end

-- The button widget's click hook, from the UI poll (never inside a hook) once a checkbox exists.
local hookDone = false
H._host{ poll = function() end, reset = function() end, dispatch = function()
    if hookDone then return nil end
    for _, el in ipairs(C.order) do
        if el.kind == "checkbox" and not el.removed then
            if not X._inHook() then hookDone = B._ensureHook() end
            return nil
        end
    end
    return nil
end }

-- ---------------------------------------------------------------- validation

local function validSize(v, pre)
    if v == nil then return theme.checkboxSize + 0.0 end
    if type(v) ~= "number" or v ~= v or v < SIZE_MIN or v > SIZE_MAX then
        C.fail("%s: size must be a number from %d to %d, got %s", pre, SIZE_MIN, SIZE_MAX, C.describe(v))
    end
    return v + 0.0
end

local function validBool(v, pre, what, default)
    if v == nil then return default end
    if type(v) ~= "boolean" then C.fail("%s: %s must be a boolean or nil, got %s", pre, what, C.describe(v)) end
    return v
end

local function keyList(t)
    local out = {}
    for k in pairs(t) do out[#out + 1] = k end
    table.sort(out)
    return table.concat(out, ", ")
end
K._keyList = keyList

-- ---------------------------------------------------------------- public

---Creates a checkbox, or updates the one with the same id.
---@param opts Nucleus.Ui.CheckboxOpts
---@param ... any no further arguments (extra ones raise)
---@return table handle checkbox handle
---@since 0.10.0
function K.create(opts, ...)
    C.enter("checkbox.create")
    local pre = C.UI .. ".checkbox.create"
    if type(opts) ~= "table" then C.fail("%s: expected a table { id = ..., checked = ..., onChange = ..., place = ... }, got %s", pre, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", pre, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not CREATE_KEYS[k] then C.fail("%s: unknown key %s (valid: %s)", pre, C.describe(k), keyList(CREATE_KEYS)) end
    end
    local id = X._validId(opts.id, "checkbox.create")
    local checked = validBool(opts.checked, pre, "checked", false)
    if type(opts.onChange) ~= "function" then C.fail("%s: onChange must be a function, got %s", pre, C.describe(opts.onChange)) end
    local target, check = C.validBinding(opts, pre, true) -- story 25
    local enabled = validBool(opts.enabled, pre, "enabled", true)
    local focusable = validBool(opts.focusable, pre, "focusable", true)
    local size = validSize(opts.size, pre)
    local tooltip = St.validateTooltip(opts.tooltip, pre)
    if opts.place ~= nil and type(opts.place) ~= "table" then C.fail("%s: place must be a table or nil, got %s", pre, C.describe(opts.place)) end
    local intent = opts.place or { corner = "top-right" }
    local place = P.validate(intent)
    if not place.panelEl then X.checkHost("checkbox", place.host, "checkbox.create") end
    X._checkTipHost("checkbox", place.panelEl and C.hostOf(place.panelEl) or place.host, tooltip ~= nil)
    -- Both textures are loaded now (outside any hook) and preloaded after every map load, so a click finds them cached.
    A.ensureLoadMapHook()
    local srcs = {}
    for _, name in ipairs(theme.names) do
        local th = theme.themes[name]
        srcs[#srcs + 1] = th.checkboxOn; srcs[#srcs + 1] = th.checkboxOff
    end
    for _, src in ipairs(srcs) do
        local okR, errR = pcall(I._resolve, src)
        if not okR then C.warnOnce("checkbox textures", "checkbox: loading %s failed: %s; a click shows it on the next tick", tostring(src.game or src.icon), firstLine(errR)) end
    end
    local el = X._existing(id, "checkbox", "checkbox.create")
    if el then
        -- Same id: the new state, callback, size, tooltip, enabled state and intent; visibility unchanged.
        el.onChange, el.target, el.check = opts.onChange, target, check
        local oldSize = el.iconSize.w
        el.checked, el.iconSize, el.tooltip, el.sizeAuto = checked, { w = size, h = size }, tooltip, opts.size == nil
        X._respace(el) -- the theme's default size
        local resize = el.iconSize.w ~= oldSize -- after _respace: the size the widget will have, against the one it has
        local w = X._liveWidget(el)
        if w then
            local ok, err = pcall(function()
                applyState(el, w)
                X._applyTooltip(el, w, false)
            end)
            if not ok then C.warnOnce("checkbox:" .. el.id, "checkbox '%s': update failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(err)) end
            if resize then
                if el.panel then X._applyGaps(el.panel) end
                X._resized(el)
            end
        end
        local wasFocusable = el.focusable ~= false
        el.focusable = focusable
        if wasFocusable ~= focusable then X._hostChanged(C.hostOf(el)) end
        K.setEnabled(el.handle, enabled)
        P.place(el.handle, intent)
        return el.handle
    end
    if place.panelEl then X._checkJoin(place.panelEl, "checkbox", "checkbox.create", nil, tooltip ~= nil) end
    el = X._new("checkbox", id, { checked = checked, onChange = opts.onChange, target = target, check = check, enabled = enabled, tooltip = tooltip, focusable = focusable,
        icon = sourceFor(checked), label = "", iconSize = { w = size, h = size }, dimmed = false,
        style = X.resolveStyle(nil, "button"), sizeAuto = opts.size == nil }, place)
    return el.handle
end

---Whether the checkbox is ticked.
---@param h table checkbox handle
---@param ... any no further arguments (extra ones raise)
---@return boolean checked
---@since 0.10.0
function K.get(h, ...)
    C.enter("checkbox.get")
    if select("#", ...) > 0 then C.fail("%s.checkbox.get: expected 1 argument (handle), got %d", C.UI, 1 + select("#", ...)) end
    local el = C.element(h, "checkbox.get", "checkbox")
    return el.checked
end

---Ticks or unticks the checkbox; never calls `onChange`.
---@param h table checkbox handle
---@param checked boolean
---@param ... any no further arguments (extra ones raise)
---@since 0.10.0
function K.set(h, checked, ...)
    C.enter("checkbox.set")
    if select("#", ...) > 0 then C.fail("%s.checkbox.set: expected 2 arguments (handle, checked), got %d", C.UI, 2 + select("#", ...)) end
    local el = C.element(h, "checkbox.set", "checkbox")
    if type(checked) ~= "boolean" then C.fail("%s.checkbox.set: checked must be a boolean, got %s", C.UI, C.describe(checked)) end
    if checked == el.checked then return end -- no UObject call
    el.checked = checked
    local w = X._liveWidget(el)
    if w then
        local ok, err = pcall(applyState, el, w)
        if not ok then C.warnOnce("checkbox:" .. el.id, "checkbox '%s': showing its state failed: %s", el.id, firstLine(err)) end
    end
end

---Enables or disables the checkbox.
---@param h table checkbox handle
---@param enabled boolean
---@since 0.10.0
function K.setEnabled(h, enabled)
    C.enter("checkbox.setEnabled")
    local el = C.element(h, "checkbox.setEnabled", "checkbox")
    if type(enabled) ~= "boolean" then C.fail("%s.checkbox.setEnabled: enabled must be a boolean, got %s", C.UI, C.describe(enabled)) end
    if enabled == el.enabled then return end
    el.enabled = enabled
    local w = X._liveWidget(el)
    if w then
        local ok, err = pcall(function()
            C.count(); w:SetEnabledState(enabled)
            C.count(); w:SetRenderOpacity(enabled and 1 or X._themeOf(el).disabledOpacity)
            el.appliedEnabled = enabled
        end)
        if not ok then C.warnOnce("enabled:" .. el.id, "checkbox '%s': SetEnabledState failed: %s", el.id, firstLine(err)) end
    end
    X._hostChanged(C.hostOf(el)) -- core story 27: a disabled focused element hands keyboard focus on
end

---Shows or hides the checkbox.
---@param h table checkbox handle
---@param visible boolean
---@since 0.10.0
function K.setVisible(h, visible)
    C.enter("checkbox.setVisible")
    local el = C.element(h, "checkbox.setVisible", "checkbox")
    if type(visible) ~= "boolean" then C.fail("%s.checkbox.setVisible: visible must be a boolean, got %s", C.UI, type(visible)) end
    X._setVisible(el, visible)
end

---Removes the checkbox (idempotent).
---@param h table checkbox handle
---@since 0.10.0
function K.remove(h)
    C.enter("checkbox.remove")
    if type(h) == "table" and C.removedHandle[h] then return end -- idempotent
    local el = C.element(h, "checkbox.remove", "checkbox")
    X._remove(el)
end

---Whether the checkbox is drawn now.
---@param h table checkbox handle
---@return boolean
---@since 0.10.0
function K.isShown(h)
    C.enter("checkbox.isShown")
    local el = C.element(h, "checkbox.isShown", "checkbox")
    return X._shown(el)
end

---Sets or clears the checkbox's tooltip.
---@param h table checkbox handle
---@param ... any the tooltip, one argument: string|table<string,string>|nil
---@overload fun(h: table, tooltip: string|table<string,string>|nil)
---@since 0.10.0
function K.setTooltip(h, ...) return X._setTooltipOf("checkbox", h, (...), 1 + select("#", ...)) end

function K.stats() return { toggles = S.toggles, throws = S.throws, hooked = hookDone } end
K._S = S -- unit tests
return K
