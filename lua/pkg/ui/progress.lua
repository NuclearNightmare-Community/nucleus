-- UI design system story 9 (CAP-1, feature ui.progress): a progress bar and step progress. Exposed as core.ui.progress:
--   create{ id = <string>, value = <number>, steps = <integer|nil>, place = <intent|nil>, width = <integer|nil> } -> handle
--   set(handle, value)     setVisible(handle, visible)     remove(handle)     isShown(handle) -> boolean
--
-- Without steps it is a bar: value a number from 0 to 1, the fill that share of the width. With steps (an integer from 2
-- to 10) it is that many segments: value the integer number of done steps (0 to steps), each done segment filled. width
-- is an integer from 32 to 2048 canvas units (default theme.progress.width); the height is the theme's. Look
-- (theme.progress): nightmare the HUD's hp_bar track (its tint) and the fill flat in the game's light text colour (Design
-- Notes decision 1; hp_bar_fill is red, so it is off), 12 high, segments 4 apart; Polar Night flat, 7 high, #2a2d30 under #eaeeed, segments 3 apart. A texture
-- that can't be loaded: the flat colours (assets.lua's one WARN). place: any host or container, as text. The widget is
-- WBP_<Core>Progress (SizeBox "Frame" -> [ProgressBar "Bar", HorizontalBox "Steps" -> Image "Seg0".."Seg9"]).
local BASE = (...):gsub("%.ui%.progress$", "")
local C = require(BASE .. ".ui.common")
local P = require(BASE .. ".ui.place")
local X = require(BASE .. ".ui.text")
local A = require(BASE .. ".ui.assets")

---@class Nucleus.Ui.ProgressOpts
---@field id string unique per mod
---@field value number a bar: 0..1; with `steps`: the integer number of steps done, 0..steps
---@field steps integer? 2..10: draw that many segments instead of a bar
---@field place table? placement intent (see core.ui.place); default top-right
---@field width integer? 32..2048 canvas units (default: the theme's)

---@class Nucleus.Ui.Progress
local PG = {}
PG.STEPS_MIN, PG.STEPS_MAX, PG.WIDTH_MIN, PG.WIDTH_MAX = 2, 10, 32, 2048
local CREATE_KEYS = { id = true, value = true, steps = true, place = true, width = true }
local S = { applies = 0 }
local VIS = C.VIS

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
local function pre(fn) return C.UI .. ".progress." .. fn end

function PG._validSteps(v, p)
    if v == nil then return nil end
    if math.type(v) ~= "integer" or v < PG.STEPS_MIN or v > PG.STEPS_MAX then
        C.fail("%s: steps must be an integer from %d to %d or nil, got %s", p, PG.STEPS_MIN, PG.STEPS_MAX, C.describe(v))
    end
    return v
end
-- value against steps (nil: a bar). Raises.
function PG._validValue(v, steps, p)
    if steps then
        if math.type(v) ~= "integer" or v < 0 or v > steps then
            C.fail("%s: value must be an integer from 0 to %d (the steps done), got %s", p, steps, C.describe(v))
        end
        return v
    end
    if type(v) ~= "number" or v ~= v or v < 0 or v > 1 then C.fail("%s: value must be a number from 0 to 1, got %s", p, C.describe(v)) end
    return v + 0.0
end
function PG._validWidth(v, p)
    if v == nil then return nil end
    if math.type(v) ~= "integer" or v < PG.WIDTH_MIN or v > PG.WIDTH_MAX then
        C.fail("%s: width must be an integer from %d to %d or nil, got %s", p, PG.WIDTH_MIN, PG.WIDTH_MAX, C.describe(v))
    end
    return v
end
-- The segments drawn (pure): { done = <boolean> } per step, nil for a bar.
function PG._segments(el)
    if not el.steps then return nil end
    local out = {}
    for i = 1, el.steps do out[i] = { done = i <= el.value } end
    return out
end

local function apply(el, w, fresh)
    if fresh then el.drawn = {} end
    local d = el.drawn or {}
    el.drawn = d
    local th = X._themeOf(el)
    local pg = th.progress
    S.applies = S.applies + 1
    local tr, fl = pg.track, pg.fill
    local trackTex, fillTex, pending = nil, nil, false
    if pg.trackTexture then
        local why
        trackTex, why = A.get("bar:track")
        pending = why == "uncached"
    end
    if pg.fillTexture then
        local why
        fillTex, why = A.get("bar:fill")
        pending = pending or why == "uncached"
    end
    local lk = th.name .. "|" .. tostring(el.width) .. "|" .. tostring(trackTex ~= nil) .. "|" .. tostring(fillTex ~= nil)
    if d.look ~= lk then
        C.count(); w.Frame:SetWidthOverride(el.width or pg.width)
        C.count(); w.Frame:SetHeightOverride(pg.height)
        X._setter("SetBarLook", function() C.count(); w:SetBarLook(trackTex, fillTex, tr.r, tr.g, tr.b, tr.a, fl.r, fl.g, fl.b, fl.a) end)
        d.look, d.segs = lk, nil
        if pending then X._laterAlso(el, function(e, ww) if e.drawn then e.drawn.look = nil end apply(e, ww, false) end) end
    end
    local mode = el.steps and "steps" or "bar"
    if d.mode ~= mode then
        C.count(); w.Bar:SetVisibility(mode == "bar" and VIS.HitTestInvisible or VIS.Collapsed)
        C.count(); w.Steps:SetVisibility(mode == "steps" and VIS.HitTestInvisible or VIS.Collapsed)
        d.mode, d.segs = mode, nil
    end
    if mode == "bar" then
        if d.value ~= el.value then
            C.count(); w.Bar:SetPercent(el.value)
            d.value = el.value
        end
        return
    end
    local segs = PG._segments(el)
    local key = lk .. "|" .. el.steps .. "|" .. el.value
    if d.segs == key then return end
    for i = 0, PG.STEPS_MAX - 1 do
        local img = w["Seg" .. i]
        local s = segs[i + 1]
        if s then
            local tex = trackTex -- (not "s.done and fillTex or trackTex": a nil fillTex would fall through to the track)
            if s.done then tex = fillTex end
            local c = s.done and fl or tr
            -- no texture for this state: the brush's texture cleared (a flat box), so a segment that turned done draws like
            -- one done from the start
            C.count(); img:SetBrushFromTexture(tex, false)
            C.count(); img:SetColorAndOpacity({ R = c.r, G = c.g, B = c.b, A = c.a })
            pcall(function() C.count(); img.Slot:SetPadding({ Left = i == 0 and 0 or pg.segGap, Top = 0, Right = 0, Bottom = 0 }) end)
            C.count(); img:SetVisibility(VIS.HitTestInvisible)
        else
            C.count(); img:SetVisibility(VIS.Collapsed)
        end
    end
    d.segs = key
end
local function draw(el)
    local w = X._liveWidget(el)
    if not w then return end
    local ok, err = pcall(apply, el, w, false)
    if not ok then C.warnOnce("progress draw:" .. el.id, "progress '%s': drawing it failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(err)) end
end

X.KIND.progress = {
    pkg = C.PROGRESS_PKG, short = C.PROGRESS_SHORT, cls = C.PROGRESS_CLASS,
    content = function(el, w, fresh)
        local ok, err = pcall(apply, el, w, fresh)
        if not ok then C.warnOnce("progress draw:" .. el.id, "progress '%s': drawing it failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(err)) end
    end,
    style = function() end,
}

local function prog(h, fn) return C.element(h, "progress." .. fn, "progress") end

---Creates a progress bar or step progress, or updates the one with the same id.
---@param opts Nucleus.Ui.ProgressOpts
---@param ... any no further arguments (extra ones raise)
---@return table handle progress handle
---@since 0.41.0
function PG.create(opts, ...)
    C.enter("progress.create")
    local p = pre("create")
    if type(opts) ~= "table" then C.fail("%s: expected a table { id, value, steps, place, width }, got %s", p, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", p, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not CREATE_KEYS[k] then C.fail("%s: unknown key %s (valid: id, place, steps, value, width)", p, C.describe(k)) end
    end
    local id = X._validId(opts.id, "progress.create")
    local steps = PG._validSteps(opts.steps, p)
    local value = PG._validValue(opts.value, steps, p)
    local width = PG._validWidth(opts.width, p)
    if opts.place ~= nil and type(opts.place) ~= "table" then C.fail("%s: place must be a table or nil, got %s", p, C.describe(opts.place)) end
    local intent = opts.place or { corner = "top-right" }
    local place = P.validate(intent)
    local el = X._existing(id, "progress", "progress.create")
    if place.panelEl then
        if not (el and el.panel == place.panelEl) then X._checkJoin(place.panelEl, "progress", "progress.create") end
    end
    A.ensureLoadMapHook()
    if el then
        el.steps, el.value, el.width = steps, value, width
        draw(el)
        P.place(el.handle, intent)
        X._resized(el)
        return el.handle
    end
    el = X._new("progress", id, { steps = steps, value = value, width = width, style = X.resolveStyle(nil) }, place)
    return el.handle
end

---Sets the progress (0..1 for a bar, steps done for step progress).
---@param h table progress handle
---@param ... any one argument: the value
---@overload fun(h: table, value: number)
---@since 0.41.0
function PG.set(h, ...)
    C.enter("progress.set")
    local el = prog(h, "set")
    if select("#", ...) ~= 1 then C.fail("%s: expected 2 arguments (handle, value), got %d", pre("set"), 1 + select("#", ...)) end
    local value = PG._validValue((...), el.steps, pre("set"))
    if value == el.value then return end
    el.value = value
    draw(el)
end

---Shows or hides the progress.
---@param h table progress handle
---@param ... any one argument: visible (boolean)
---@overload fun(h: table, visible: boolean)
---@since 0.41.0
function PG.setVisible(h, ...)
    C.enter("progress.setVisible")
    local el = prog(h, "setVisible")
    if select("#", ...) ~= 1 then C.fail("%s: expected 2 arguments (handle, visible), got %d", pre("setVisible"), 1 + select("#", ...)) end
    local v = (...)
    if type(v) ~= "boolean" then C.fail("%s: visible must be a boolean, got %s", pre("setVisible"), C.describe(v)) end
    X._setVisible(el, v)
end

---Removes the progress (idempotent).
---@param h table progress handle
---@param ... any no further arguments (extra ones raise)
---@since 0.41.0
function PG.remove(h, ...)
    C.enter("progress.remove")
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (handle), got %d", pre("remove"), 1 + select("#", ...)) end
    if type(h) == "table" and C.removedHandle[h] then return end -- idempotent
    X._remove(prog(h, "remove"))
end

---Whether the progress is drawn now.
---@param h table progress handle
---@param ... any no further arguments (extra ones raise)
---@return boolean
---@since 0.41.0
function PG.isShown(h, ...)
    C.enter("progress.isShown")
    local el = prog(h, "isShown")
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (handle), got %d", pre("isShown"), 1 + select("#", ...)) end
    return X._shown(el)
end

function PG.stats() return { applies = S.applies } end
PG._apply = apply
return PG
