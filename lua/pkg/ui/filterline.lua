-- UI design system story 9 (CAP-1, feature ui.filterline): the active-filter line. Exposed as core.ui.filterline:
--   create{ id = <string>, place = <intent|nil>, shown = <integer>, total = <integer>, filters = { <string>, ... } | nil,
--           onClear = <function|nil> } -> handle
--   set(handle, { shown?, total?, filters? })   only the keys given change; {} raises
--   setVisible(handle, visible)     remove(handle)     isShown(handle) -> boolean
--
-- shown and total are integers from 0 to 999999 with shown <= total; filters is a list of 0 to 64 strings, each 1 to 64
-- characters of plain UTF-8 on one line: the first 8 show as plates, the rest as one "+N" plate. It reads "SHOWING {shown} OF
-- {total}" (core's string, the numbers in the theme's number face), the plates, then CLEAR while at least one filter is
-- set. CLEAR is a core button ("#clear:<id>", the line's only child; story 8's button in the line's theme) with the
-- right stick's glyph on a pad (none on the keyboard; story 39): a click on it, or the right stick pressed (the R key is
-- no action since story 38) in its
-- window (focus.lua NavKey 5: the window's first visible filter line showing CLEAR), runs onClear(handle) through
-- C.callDependent (a throw logs one WARN per line). In a window CLEAR is a focus line of its own. onClear nil: CLEAR
-- still shows (while a filter is set) and does nothing but count. Core never clears the line itself: after onClear the
-- plates, the counts and CLEAR stay as they were until the dependent clears its filters and calls set(h, { filters = {},
-- shown = ..., total = ... }).
--
-- Look (theme.filterline): nightmare Medium 20 in the game's text colour with ExtraBold numbers, worn-strip plates (0.72)
-- and the game's button; Polar Night 16 with white numbers, #2c3034 plates and the flat button with its accent frame.
-- The widget is WBP_<Core>FilterLine (common.lua); Lua draws its texts and plates through the UMG widgets' own functions
-- and the plates' brush through SetPlates.
local BASE = (...):gsub("%.ui%.filterline$", "")
local C = require(BASE .. ".ui.common")
local P = require(BASE .. ".ui.place")
local X = require(BASE .. ".ui.text")
local A = require(BASE .. ".ui.assets")
local B = require(BASE .. ".ui.button")
local F = require(BASE .. ".ui.focus")
local St = require(BASE .. ".ui.strings")

---@class Nucleus.Ui.FilterlineOpts
---@field id string unique per mod
---@field place table? placement intent on a host or in a panel; default top-left
---@field shown integer items shown, 0..999999 (not above total)
---@field total integer items in all, 0..999999
---@field filters string[]? active filters, up to 64, each 1 to 64 characters (first 8 as plates, the rest as +N)
---@field onClear fun(handle: table)? called when the player presses CLEAR

---@class Nucleus.Ui.FilterlineChanges
---@field shown integer?
---@field total integer?
---@field filters string[]?

---@class Nucleus.Ui.Filterline
local FL = {}
FL.MAX_NUMBER, FL.MAX_FILTERS, FL.PLATES, FL.MAX_TEXT = 999999, 64, 8, 64
local CREATE_KEYS = { id = true, place = true, shown = true, total = true, filters = true, onClear = true }
local SET_KEYS = { shown = true, total = true, filters = true }
local S = { clears = 0, keyClears = 0, throws = 0, applies = 0 }
local VIS = C.VIS

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
local function pre(fn) return C.UI .. ".filterline." .. fn end
local function rgba(c) return { R = c.r, G = c.g, B = c.b, A = c.a } end
local function slate(c) return { SpecifiedColor = rgba(c), ColorUseRule = 0 } end

-- ---------------------------------------------------------------- validation (pure)

function FL._validNumber(v, p, what)
    if math.type(v) ~= "integer" or v < 0 or v > FL.MAX_NUMBER then
        C.fail("%s: %s must be an integer from 0 to %d, got %s", p, what, FL.MAX_NUMBER, C.describe(v))
    end
    return v
end
function FL._validFilters(v, p)
    if v == nil then return {} end
    if type(v) ~= "table" then C.fail("%s: filters must be a list of strings or nil, got %s", p, C.describe(v)) end
    local n = 0
    for k in pairs(v) do
        n = n + 1
        if math.type(k) ~= "integer" or k < 1 then C.fail("%s: filters must be a list (keys 1..n), got the key %s", p, C.describe(k)) end
        if n > FL.MAX_FILTERS then C.fail("%s: filters has more than %d entries", p, FL.MAX_FILTERS) end
    end
    local out = {}
    for i = 1, n do
        local f = v[i]
        if f == nil then C.fail("%s: filters must be a list (keys 1..n), it has a hole at %d", p, i) end
        C.charText(f, p, "filters[" .. i .. "]", FL.MAX_TEXT)
        if f:find("[%z\1-\31\127]") then C.fail("%s: filters[%d] has a control byte (one line of plain text)", p, i) end
        out[i] = f
    end
    return out
end
function FL._checkCounts(shown, total, p)
    if shown > total then C.fail("%s: shown (%d) is greater than total (%d)", p, shown, total) end
end
-- What the line shows (pure): the SHOWING parts { pre, n, mid, total, post }, the plates (at most 8), the "+N" text ("":
-- none) and whether CLEAR shows.
function FL._parts(shown, total, filters)
    local t = St.core("showing")
    local a, b = t:find("{n}", 1, true)
    local c, d = t:find("{total}", 1, true)
    local parts
    if a and c and c > b then
        parts = { pre = t:sub(1, a - 1), n = string.format("%d", shown), mid = t:sub(b + 1, c - 1), total = string.format("%d", total), post = t:sub(d + 1) }
    else
        parts = { pre = t .. " ", n = string.format("%d", shown), mid = " / ", total = string.format("%d", total), post = "" }
    end
    local plates = {}
    for i = 1, math.min(#filters, FL.PLATES) do plates[i] = filters[i] end
    local more = #filters > FL.PLATES and string.format("+%d", #filters - FL.PLATES) or ""
    return parts, plates, more, #filters > 0
end
function FL._clears(el) return el.kind == "filterline" and #(el.filters or {}) > 0 end
X._filterClears = FL._clears

-- ---------------------------------------------------------------- the widget

local function font(r)
    local f = A.get("font:" .. r.font)
    return f and { FontObject = f, Size = r.size, TypefaceFontName = FName("Default"), LetterSpacing = r.tracking } or nil
end
local function cased(r, s) return r.case == "upper" and s:upper() or s end

local function apply(el, w, fresh)
    if fresh then el.drawn = {} end
    local d = el.drawn or {}
    el.drawn = d
    local th = X._themeOf(el)
    local fl = th.filterline
    S.applies = S.applies + 1
    local parts, plates, more = FL._parts(el.shown, el.total, el.filters)
    -- the look per theme: fonts, colours, gaps, the plates' brush
    if d.theme ~= th.name then
        local tf, nf = font(fl.font), font(fl.number)
        for _, k in ipairs({ "Pre", "Mid", "Post" }) do
            if tf then C.count(); w[k]:SetFont(tf) end
            C.count(); w[k]:SetColorAndOpacity(slate(fl.font.color))
        end
        for _, k in ipairs({ "Shown", "Total" }) do
            if nf then C.count(); w[k]:SetFont(nf) end
            C.count(); w[k]:SetColorAndOpacity(slate(fl.number.color))
        end
        local pf = font(fl.plate.font)
        local pl = fl.plate
        local mat = pl.material ~= "none" and A.get("mat:" .. pl.material) or nil
        local b = th.brush[pl.material ~= "none" and pl.material or "strip"]
        local fc = pl.fill
        X._setter("SetPlates", function() C.count(); w:SetPlates(mat, fc.r, fc.g, fc.b, fc.a, b.w, b.h, b.margin) end)
        for i = 0, FL.PLATES do
            local plate = i < FL.PLATES and w["Plate" .. i] or w.More
            local text = i < FL.PLATES and w["PlateText" .. i] or w.MoreText
            if pf then C.count(); text:SetFont(pf) end
            C.count(); text:SetColorAndOpacity(slate(pl.font.color))
            C.count(); plate:SetPadding({ Left = pl.padX, Top = pl.padY, Right = pl.padX, Bottom = pl.padY })
            pcall(function() C.count(); plate.Slot:SetPadding({ Left = i == 0 and fl.gap or pl.gap, Top = 0, Right = 0, Bottom = 0 }) end)
        end
        pcall(function() C.count(); w.Action.Slot:SetPadding({ Left = fl.clearGap, Top = 0, Right = 0, Bottom = 0 }) end)
        if tf and nf and pf then d.theme = th.name else X._laterAlso(el, function(e, ww) if e.drawn then e.drawn.theme = nil end apply(e, ww, false) end) end
        d.texts, d.plates = nil, nil
    end
    local key = table.concat({ parts.pre, parts.n, parts.mid, parts.total, parts.post }, "\0")
    if d.texts ~= key then
        local r = fl.font
        C.count(); w.Pre:SetText(FText(cased(r, parts.pre)))
        C.count(); w.Shown:SetText(FText(parts.n))
        C.count(); w.Mid:SetText(FText(cased(r, parts.mid)))
        C.count(); w.Total:SetText(FText(parts.total))
        C.count(); w.Post:SetText(FText(cased(r, parts.post)))
        d.texts = key
    end
    local pkey = table.concat(plates, "\0") .. "\0" .. more
    if d.plates ~= pkey then
        for i = 0, FL.PLATES - 1 do
            local s = plates[i + 1]
            local plate = w["Plate" .. i]
            if s then
                C.count(); w["PlateText" .. i]:SetText(FText(cased(fl.plate.font, s)))
                C.count(); plate:SetVisibility(VIS.HitTestInvisible)
            else
                C.count(); plate:SetVisibility(VIS.Collapsed)
            end
        end
        C.count(); w.MoreText:SetText(FText(more))
        C.count(); w.More:SetVisibility(more ~= "" and VIS.HitTestInvisible or VIS.Collapsed)
        d.plates = pkey
    end
    local act = FL._clears(el)
    if d.act ~= act then
        C.count(); w.Action:SetVisibility(act and VIS.SelfHitTestInvisible or VIS.Collapsed)
        d.act = act
    end
end

local function draw(el)
    local w = X._liveWidget(el)
    if not w then return end
    local ok, err = pcall(apply, el, w, false)
    if not ok then C.warnOnce("filterline draw:" .. el.id, "filter line '%s': drawing it failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(err)) end
end

X.KIND.filterline = {
    pkg = C.FILTERLINE_PKG, short = C.FILTERLINE_SHORT, cls = C.FILTERLINE_CLASS,
    content = function(el, w, fresh)
        local ok, err = pcall(apply, el, w, fresh)
        if not ok then C.warnOnce("filterline draw:" .. el.id, "filter line '%s': drawing it failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(err)) end
    end,
    style = function() end, -- the look is the theme's (content)
    removed = function(el) B._internal["#clear:" .. el.id] = nil end,
}

-- ---------------------------------------------------------------- CLEAR (an internal button element)

local function btnOf(el) return el.btnId and C.els[el.btnId] or nil end
-- onClear(handle) once (by "click" or "keys"), one WARN per line on a throw.
local function clear(el, how)
    local cur = C.els[el.id]
    if cur ~= el or el.removed or not FL._clears(el) then return false end
    S.clears = S.clears + 1
    if how == "keys" then S.keyClears = S.keyClears + 1 end
    el.clears = (el.clears or 0) + 1
    if not el.onClear then return true end
    local ok, err = C.callDependent(el.onClear, el.handle)
    if not ok then
        S.throws = S.throws + 1
        if not el.warnedClear then
            el.warnedClear = true
            C.log.warn("filter line '%s' onClear: %s", el.id, firstLine(err))
        end
    end
    return true
end
X._filterClear = clear
-- The glyph of the device now: the right stick pressed on a pad. UI design system story 39: the R key is no action any
-- more (no printable key but Q / E acts), so the keyboard shows CLEAR without a key glyph (nil).
local function glyph() return F.device() == "gamepad" and { art = "glyph-rs" } or nil end
local function syncButton(el)
    local btn = btnOf(el)
    local th = X._themeOf(el)
    local size = { w = th.filterline.glyph, h = th.filterline.glyph }
    if not btn then
        local bid = "#clear:" .. el.id
        btn = X._new("button", bid, { label = St.core("clear"), style = X.resolveStyle(nil, "button"), onClick = function() end,
            enabled = true, icon = glyph(), iconSize = size, dimmed = false, variant = "standard" }, { panelEl = el })
        el.btnId = bid
        B._internal[bid] = function() clear(el, "click") end
        B._ensureHook()
    end
    local want = FL._clears(el)
    if btn.visible ~= want then X._setVisible(btn, want) end
end
-- The glyph follows the device (focus.lua's listeners: a change of device or pad family).
F.onDevice(function()
    for _, el in ipairs(C.order) do
        if el.kind == "filterline" and not el.removed then
            local btn = btnOf(el)
            local g = glyph()
            if btn and not ((btn.icon and g and btn.icon.art == g.art) or (btn.icon == nil and g == nil)) then
                btn.icon = g
                local w = X._liveWidget(btn)
                if w then pcall(X.KIND.button.content, btn, w, false) end
            end
        end
    end
end)

-- ---------------------------------------------------------------- public

local function line(h, fn) return C.element(h, "filterline." .. fn, "filterline") end
local function argc(fn, want, n, what)
    if n ~= want then C.fail("%s: expected %d argument%s (%s), got %d", pre(fn), want, want == 1 and "" or "s", what, n) end
end

---Creates the active-filter line (SHOWING n OF m, filter plates, CLEAR), or updates the one with the same id.
---@param opts Nucleus.Ui.FilterlineOpts
---@param ... any no further arguments (extra ones raise)
---@return table handle filter line handle
---@since 0.41.0
function FL.create(opts, ...)
    C.enter("filterline.create")
    local p = pre("create")
    if type(opts) ~= "table" then C.fail("%s: expected a table { id, place, shown, total, filters, onClear }, got %s", p, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", p, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not CREATE_KEYS[k] then C.fail("%s: unknown key %s (valid: filters, id, onClear, place, shown, total)", p, C.describe(k)) end
    end
    local id = X._validId(opts.id, "filterline.create")
    local shown = FL._validNumber(opts.shown, p, "shown")
    local total = FL._validNumber(opts.total, p, "total")
    FL._checkCounts(shown, total, p)
    local filters = FL._validFilters(opts.filters, p)
    if opts.onClear ~= nil and type(opts.onClear) ~= "function" then C.fail("%s: onClear must be a function or nil, got %s", p, C.describe(opts.onClear)) end
    if opts.place ~= nil and type(opts.place) ~= "table" then C.fail("%s: place must be a table or nil, got %s", p, C.describe(opts.place)) end
    local intent = opts.place or { corner = "top-left" }
    local place = P.validate(intent)
    if place.panelEl and place.panelEl.kind ~= "panel" then
        C.fail("%s: a filter line goes on a host or in a panel, not in %s", p, C.ARTICLE[place.panelEl.kind] or place.panelEl.kind)
    end
    local el = X._existing(id, "filterline", "filterline.create")
    if place.panelEl then
        if not (el and el.panel == place.panelEl) then X._checkJoin(place.panelEl, "filterline", "filterline.create") end
    else X.checkHost("filterline", place.host, "filterline.create") end
    A.ensureLoadMapHook()
    if el then
        el.shown, el.total, el.filters, el.onClear = shown, total, filters, opts.onClear
        syncButton(el)
        draw(el)
        P.place(el.handle, intent)
        X._resized(el)
        return el.handle
    end
    el = X._new("filterline", id, { shown = shown, total = total, filters = filters, onClear = opts.onClear, children = {},
        layout = "horizontal", gapUnits = 0, style = X.resolveStyle(nil) }, place)
    syncButton(el)
    return el.handle
end

---Changes shown, total and/or filters (only the keys given; an empty table raises).
---@param h table filter line handle
---@param ... any one argument: the changes
---@overload fun(h: table, changes: Nucleus.Ui.FilterlineChanges)
---@since 0.41.0
function FL.set(h, ...)
    C.enter("filterline.set")
    argc("set", 2, 1 + select("#", ...), "handle, changes")
    local el = line(h, "set")
    local ch = (...)
    local p = pre("set")
    if type(ch) ~= "table" then C.fail("%s: changes must be a table { shown, total, filters }, got %s", p, C.describe(ch)) end
    if next(ch) == nil then C.fail("%s: changes is empty (give shown, total or filters)", p) end
    for k in pairs(ch) do
        if not SET_KEYS[k] then C.fail("%s: unknown key %s (valid: filters, shown, total)", p, C.describe(k)) end
    end
    local shown = ch.shown ~= nil and FL._validNumber(ch.shown, p, "shown") or el.shown
    local total = ch.total ~= nil and FL._validNumber(ch.total, p, "total") or el.total
    FL._checkCounts(shown, total, p)
    local filters = ch.filters ~= nil and FL._validFilters(ch.filters, p) or el.filters
    el.shown, el.total, el.filters = shown, total, filters
    syncButton(el)
    draw(el)
    X._resized(el)
end

---Shows or hides the line.
---@param h table filter line handle
---@param ... any one argument: visible (boolean)
---@overload fun(h: table, visible: boolean)
---@since 0.41.0
function FL.setVisible(h, ...)
    C.enter("filterline.setVisible")
    argc("setVisible", 2, 1 + select("#", ...), "handle, visible")
    local el = line(h, "setVisible")
    local v = (...)
    if type(v) ~= "boolean" then C.fail("%s: visible must be a boolean, got %s", pre("setVisible"), C.describe(v)) end
    X._setVisible(el, v)
end

---Removes the line (idempotent).
---@param h table filter line handle
---@param ... any no further arguments (extra ones raise)
---@since 0.41.0
function FL.remove(h, ...)
    C.enter("filterline.remove")
    argc("remove", 1, 1 + select("#", ...), "handle")
    if type(h) == "table" and C.removedHandle[h] then return end -- idempotent
    local el = line(h, "remove")
    X._remove(el)
end

---Whether the line is drawn now.
---@param h table filter line handle
---@param ... any no further arguments (extra ones raise)
---@return boolean
---@since 0.41.0
function FL.isShown(h, ...)
    C.enter("filterline.isShown")
    argc("isShown", 1, 1 + select("#", ...), "handle")
    local el = line(h, "isShown")
    return X._shown(el)
end

function FL.stats()
    local out = {}
    for k, v in pairs(S) do out[k] = v end
    return out
end
FL._S, FL._apply, FL._clear = S, apply, clear
return FL
