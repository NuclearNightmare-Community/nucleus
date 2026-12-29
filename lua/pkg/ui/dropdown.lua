-- UI design system story 9 (CAP-1, feature ui.dropdown): the drop-down. Exposed as core.ui.dropdown:
--   create{ id = <string>, options = { <option>, ... }, selected = <index|nil>, onChange = <function>, place = <intent|nil>,
--           enabled = <boolean|nil>, tooltip = <tooltip|nil>, width = <integer|nil> } -> handle
--   get(handle) -> index, text, count       set(handle, index)                 setOptions(handle, options[, selected])
--   setEnabled(handle, enabled)             setVisible(handle, visible)        remove(handle)
--   isShown(handle) -> boolean              isOpen(handle) -> boolean          close(handle)
--
-- An option is a string or { text = <string>, count = <integer 0..999999 | nil> }: 1 to 64 options, each text 1 to 64
-- characters of plain UTF-8 on one line. selected defaults to 1; width is an integer from 96 to 1024 canvas units (default
-- theme.dropdown.width). onChange(handle, index, text) runs once per real change (a choice in the open list that differs
-- from the current one), on the game thread through C.callDependent (a throw logs one WARN per drop-down and it keeps
-- working); set and setOptions never call it. setOptions keeps the selection while it is still in range, else 1 (or
-- takes selected); while the list is open it is refreshed in place. enabled = false keeps it visible in its disabled
-- state and ignores clicks and keys (an open list closes). place: a host with a cursor or a container there, as a choice.
--
-- The closed control is WBP_<Core>Dropdown (common.lua): the current option's text, its count (when it has one) and a
-- chevron, in the theme's dropdown table (theme.lua): nightmare the game's worn strip with the selection material on
-- hover, focus and while open (StyleBox), the selector's arrow_right turned down; Polar Night story 8's flat face with the
-- 2-unit accent frame on hover, focus and while open (StyleFlat), core's chevron (up while open).
--
-- The open list is core's internal window "#dd" (one per Lua state: one list open at a time): a list of internal option
-- elements "#dd:o<n>" (kind ddoption, WBP_<Core>Option) in "#dd:list", placed under the control (above it when it would
-- leave the screen) from the control's ViewportBox, as wide as the control, at most theme.dropdown.list.visible options
-- high (it scrolls past that), on a card in the theme's list look, with a transparent backdrop that closes it on a click
-- outside (dismiss = "outside", as the tab reset confirm). Behaviour:
--   mouse   a click on the control opens it; a click on an option chooses it and closes; a click outside closes it
--   keys    A or Enter on the focused control opens it, focus on the current option; Up / Down (D-pad, arrows) move;
--           A or Enter chooses and closes; B or Escape closes; focus goes back to the control (the window's remembered
--           element)
-- An empty option (count 0) is dimmed and can still be chosen. The current option shows the tick (and, nightmare, an
-- outline; Polar Night, the plate behind it); the focused one the theme's focus look (nightmare the selection material,
-- Polar Night the rowFocus band with an accent bar at its left).
--
-- Dispatch: each Lua state post-hooks <Core>_OnDropdownClicked and <Core>_OnOptionClicked once, by full path, from the UI
-- poll (story 15's pattern). A click is this mod's own (its tag), on the element's live widget, enabled and visible, not a
-- repeat within 250 ms; the open and the choice run with C.inDispatch raised (cached classes and assets only).
local BASE = (...):gsub("%.ui%.dropdown$", "")
local C = require(BASE .. ".ui.common")
local H = require(BASE .. ".ui.hud")
local P = require(BASE .. ".ui.place")
local X = require(BASE .. ".ui.text")
local A = require(BASE .. ".ui.assets")
local St = require(BASE .. ".ui.strings")
local SC = require(BASE .. ".ui.screen")
local N = require(BASE .. ".native")
local theme = require(BASE .. ".ui.theme")

---@class Nucleus.Ui.DropdownOpts
---@field id string unique per mod
---@field options (string|{ text: string, count: integer? })[] 1 to 64 options; text 1 to 64 characters, count 0..999999
---@field selected integer? initial index (default 1)
---@field onChange fun(handle: table, index: integer, text: string) called when the player picks a different option, inside pcall
---@field place table? placement intent (see core.ui.place); default top-right
---@field enabled boolean? false: visible, dimmed, ignores input (default true)
---@field tooltip (string|table<string,string>)? tooltip text or texts by language
---@field width integer? 96..1024 canvas units (default: the theme's)

---@class Nucleus.Ui.Dropdown
local DD = {}
DD.MAX_OPTIONS, DD.MAX_TEXT, DD.MAX_COUNT = 64, 64, 999999
DD.WIDTH_MIN, DD.WIDTH_MAX = 96, 1024
DD.LIST_ID = "#dd"
local DEBOUNCE_US = 250000
local CREATE_KEYS = { id = true, options = true, selected = true, onChange = true, place = true, enabled = true, tooltip = true, width = true }
local OPTION_KEYS = { text = true, count = true }
local S = { opens = 0, closes = 0, chooses = 0, changes = 0, throws = 0, ignored = 0, dropped = 0, debounced = 0, hooked = false,
    optionHooked = false, placed = 0, flipped = 0 }
local VIS = C.VIS

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
local function pre(fn) return C.UI .. ".dropdown." .. fn end
local function keyList(t)
    local out = {}
    for k in pairs(t) do out[#out + 1] = k end
    table.sort(out)
    return table.concat(out, ", ")
end
local function rgba(c) return { R = c.r, G = c.g, B = c.b, A = c.a } end
local function slate(c) return { SpecifiedColor = rgba(c), ColorUseRule = 0 } end
local function colourKey(c) return string.format("%.4f,%.4f,%.4f,%.4f", c.r, c.g, c.b, c.a) end

-- ---------------------------------------------------------------- validation (pure)

local function validText(v, p, what)
    C.charText(v, p, what, DD.MAX_TEXT)
    if v:find("[%z\1-\31\127]") then C.fail("%s: %s has a control byte (one line of plain text)", p, what) end
    return v
end
-- options -> a copy { { text, count }, ... }. Raises.
function DD._validOptions(v, p)
    if type(v) ~= "table" then C.fail("%s: options must be a list of 1 to %d options, got %s", p, DD.MAX_OPTIONS, C.describe(v)) end
    local n = 0
    for k in pairs(v) do
        n = n + 1
        if math.type(k) ~= "integer" or k < 1 then C.fail("%s: options must be a list (keys 1..n), got the key %s", p, C.describe(k)) end
        if n > DD.MAX_OPTIONS then break end
    end
    if n == 0 then C.fail("%s: options is empty (1 to %d options)", p, DD.MAX_OPTIONS) end
    if n > DD.MAX_OPTIONS then C.fail("%s: options has more than %d entries", p, DD.MAX_OPTIONS) end
    local out = {}
    for i = 1, n do
        local o = v[i]
        if o == nil then C.fail("%s: options must be a list (keys 1..n), it has a hole at %d", p, i) end
        local what = "options[" .. i .. "]"
        if type(o) == "string" then
            out[i] = { text = validText(o, p, what) }
        elseif type(o) == "table" then
            for k in pairs(o) do
                if not OPTION_KEYS[k] then C.fail("%s: unknown key %s in %s (valid: count, text)", p, C.describe(k), what) end
            end
            local c = o.count
            if c ~= nil and (math.type(c) ~= "integer" or c < 0 or c > DD.MAX_COUNT) then
                C.fail("%s: %s.count must be an integer from 0 to %d or nil, got %s", p, what, DD.MAX_COUNT, C.describe(c))
            end
            out[i] = { text = validText(o.text, p, what .. ".text"), count = c }
        else
            C.fail("%s: %s must be a string or a table { text, count }, got %s", p, what, C.describe(o))
        end
    end
    return out
end
function DD._validIndex(v, n, p, what)
    if math.type(v) ~= "integer" or v < 1 or v > n then C.fail("%s: %s must be an integer from 1 to %d, got %s", p, what, n, C.describe(v)) end
    return v
end
function DD._validWidth(v, p)
    if v == nil then return nil end
    if math.type(v) ~= "integer" or v < DD.WIDTH_MIN or v > DD.WIDTH_MAX then
        C.fail("%s: width must be an integer from %d to %d or nil, got %s", p, DD.WIDTH_MIN, DD.WIDTH_MAX, C.describe(v))
    end
    return v
end
local function validBool(v, p, what, default)
    if v == nil then return default end
    if type(v) ~= "boolean" then C.fail("%s: %s must be a boolean or nil, got %s", p, what, C.describe(v)) end
    return v
end
-- The count shown beside a text ("" without one).
function DD._countText(o) return o.count ~= nil and string.format("%d", o.count) or "" end

-- Where the open list goes (pure, viewport units): the control's box { l, t, r, b }, the list card's height, the
-- viewport's height and the theme's gap and window margin. Under the control; above it when it would reach past the
-- viewport's bottom less the margin (and fits above); never above the margin. Returns x, y, flipped.
function DD._listPlace(box, cardH, vh, gap, margin)
    local x, y = box.l, box.b + gap
    if vh and y + cardH > vh - margin then
        local above = box.t - gap - cardH
        if above >= margin then return x, above, true end
        y = math.max(margin, vh - margin - cardH)
    end
    return x, y, false
end
-- The list's size (pure): its inner width (the control's width less the card's padding) and height (visible options).
function DD._listSize(n, ctrlW, lt)
    local shown = math.min(n, lt.visible)
    return math.max(ctrlW - 2 * lt.pad, 1), shown * lt.optionH
end

-- ---------------------------------------------------------------- drawing helpers

local function setText(tb, s) C.count(); tb:SetText(FText(s)) end
local function setRole(tb, r, color)
    local f = A.get("font:" .. r.font)
    if f then C.count(); tb:SetFont({ FontObject = f, Size = r.size, TypefaceFontName = FName("Default"), LetterSpacing = r.tracking }) end
    C.count(); tb:SetColorAndOpacity(slate(color or r.color))
    return f ~= nil
end

-- The control's face in its theme: nightmare the strip / selection material (StyleBox; focused or open: the selection
-- material as its normal face), Polar Night StyleFlat in buttonStyle.standard's states (focused or open: the focused
-- state). False while a material isn't cached (the next UI tick draws it).
local laterFace -- below
local function face(el, w, hot)
    local th = X._themeOf(el)
    local bs = th.buttonStyle.standard
    local btn = w.Btn
    if th.dropdown.face == "flat" then
        local args = theme.flatArgs(bs, hot)
        return X._setter("StyleFlat", function() C.count(); w:StyleFlat(btn, table.unpack(args)) end)
    end
    local strip, whyS = A.get("mat:strip")
    local sel, whyL = A.get("mat:selection")
    if not (strip and sel) then
        if whyS == "uncached" or whyL == "uncached" then X._laterAlso(el, laterFace) end
        return false
    end
    local b = th.brush.strip
    local n = hot and bs.focused or bs.normal
    local nf, hf, pf, df = n.face, bs.hover.face, bs.pressed.face, bs.disabled.face
    return X._setter("StyleBox", function()
        C.count(); w:StyleBox(btn, hot and sel or strip, sel, nf.r, nf.g, nf.b, nf.a, hf.r, hf.g, hf.b, hf.a, pf.r, pf.g, pf.b, pf.a,
            df.r, df.g, df.b, df.a, b.w, b.h, b.margin, bs.pressed.shift)
    end)
end
-- The chevron: its texture (the game's arrow_right or core's chevron), size, tint (hot: hovered, focused or open) and
-- angle (turned 180 more while open).
local function chevron(el, w, hot)
    local th = X._themeOf(el)
    local cv = th.dropdown.chevron
    local key = cv.art == "arrow" and "tex:arrow-right" or ("art:" .. cv.art)
    local tex, why = A.get(key)
    local img = w.Chevron
    if not tex then
        if why == "uncached" then X._laterAlso(el, laterFace) end
        C.count(); img:SetVisibility(VIS.Hidden)
        return
    end
    local tint = (hot or el.open) and cv.hot or cv.tint
    local k = th.name .. "|" .. tostring(el.open) .. "|" .. colourKey(tint)
    if el.chevKey == k then return end
    C.count(); img:SetBrushFromTexture(tex, false)
    C.count(); img:SetDesiredSizeOverride({ X = cv.size.w, Y = cv.size.h })
    C.count(); img:SetColorAndOpacity(rgba(tint))
    C.count(); img:SetRenderTransformAngle(cv.angle + (el.open and 180 or 0))
    C.count(); img:SetVisibility(VIS.HitTestInvisible)
    el.chevKey = k
end
local function hotOf(el) return el.focused == true or el.open == true end
local function drawFace(el, w)
    local hot = hotOf(el)
    local k = X._themeOf(el).name .. "|" .. tostring(hot)
    if el.faceKey ~= k then
        if face(el, w, hot) then el.faceKey = k end
    end
    chevron(el, w, hot)
end
laterFace = function(el, w)
    el.faceKey, el.chevKey = nil, nil
    drawFace(el, w)
end

local function content(el, w, fresh)
    if fresh then el.shown, el.enabledOn, el.faceKey, el.chevKey = nil, nil, nil, nil end
    local o = el.options[el.index]
    local key = o.text .. "\0" .. DD._countText(o)
    if el.shown ~= key then
        setText(w.Value, o.text)
        setText(w.Count, DD._countText(o))
        C.count(); w.Count:SetVisibility(o.count ~= nil and VIS.HitTestInvisible or VIS.Collapsed)
        el.shown = key
    end
    if el.enabledOn ~= el.enabled then
        C.count(); w.Btn:SetIsEnabled(el.enabled)
        el.enabledOn = el.enabled
        el.lookKey = nil -- the value's colour follows enabled
    end
    X._applyTooltip(el, w, fresh)
end

local function look(el, w, fresh)
    if fresh then el.lookKey, el.faceKey, el.chevKey, el.soundKey = nil, nil, nil, nil end
    local th = X._themeOf(el)
    local d = th.dropdown
    local key = th.name .. "|" .. tostring(el.width) .. "|" .. tostring(el.enabled)
    if el.lookKey ~= key then
        C.count(); w.Box:SetWidthOverride(el.width or d.width)
        C.count(); w.Box:SetHeightOverride(d.height)
        C.count(); w.Content.Slot:SetPadding({ Left = d.padX, Top = 0, Right = d.padX, Bottom = 0 })
        local okV = setRole(w.Value, d.value, el.enabled and d.value.color or th.color.disabled)
        setRole(w.Count, d.count)
        pcall(function() C.count(); w.Count.Slot:SetPadding({ Left = d.gap, Top = 0, Right = 0, Bottom = 0 }) end)
        pcall(function() C.count(); w.Chevron.Slot:SetPadding({ Left = d.chevronGap, Top = 0, Right = 0, Bottom = 0 }) end)
        if okV then el.lookKey = key else X._laterAlso(el, function(e, ww) e.lookKey = nil look(e, ww, false) end) end
    end
    drawFace(el, w)
    X._applySounds(el, w, th, laterFace)
end

local function drawStyle(el, w, fresh)
    local ok, err = pcall(look, el, w, fresh)
    if not ok then C.warnOnce("dropdown look:" .. el.id, "drop-down '%s': its look was not applied (is %s's pak current?): %s", el.id, C.NAME, firstLine(err)) end
end

X.KIND.dropdown = {
    pkg = C.DROPDOWN_PKG, short = C.DROPDOWN_SHORT, cls = C.DROPDOWN_CLASS,
    content = function(el, w, fresh)
        local ok, err = pcall(content, el, w, fresh)
        if not ok then C.warnOnce("dropdown:" .. el.id, "drop-down '%s': drawing it failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(err)) end
    end,
    style = drawStyle,
    -- focus.lua: keyboard and pad focus is its own hot face (no chip, no band)
    focusLook = function(el, w, on)
        el.focused = on or nil
        local ok, err = pcall(drawFace, el, w)
        if not ok then C.warnOnce("dropdown focus:" .. el.id, "drop-down '%s': its focus look failed: %s", el.id, firstLine(err)) end
        return true
    end,
    removed = function(el) if el.open then DD._closeList("removed") end end,
}

local function refresh(el)
    local w = X._liveWidget(el)
    if not w then return end
    X.KIND.dropdown.content(el, w, false)
    drawStyle(el, w, false)
end

-- ---------------------------------------------------------------- the options of the open list (kind ddoption)

local function optEl(i) return C.els[DD.LIST_ID .. ":o" .. i] end
local function optionLook(o, w, fresh)
    if fresh then o.optKey = nil end
    local el = C.els[o.ddId or ""]
    local opt = el and el.options[o.idx]
    if not opt then return end
    local th = X._themeOf(o)
    local lt = th.dropdown.list
    local cur = el.index == o.idx
    local empty = opt.count == 0
    local foc = o.focused == true
    local key = table.concat({ th.name, opt.text, DD._countText(opt), tostring(cur), tostring(empty), tostring(foc) }, "|")
    if o.optKey == key then return end
    C.count(); w.Box:SetHeightOverride(lt.optionH)
    C.count(); w.Content.Slot:SetPadding({ Left = lt.optionPadX, Top = 0, Right = lt.optionPadX, Bottom = 0 })
    setText(w.Label, opt.text)
    setText(w.Count, DD._countText(opt))
    C.count(); w.Count:SetVisibility(opt.count ~= nil and VIS.HitTestInvisible or VIS.Collapsed)
    local ink = empty and lt.empty or (cur and lt.current.ink or lt.label.color)
    setRole(w.Label, lt.label, ink)
    setRole(w.Count, lt.count, empty and lt.empty or lt.count.color)
    -- the tick: core's art, kept in place (Hidden) off the current option so the labels line up
    local tick = A.get("art:tick")
    local img = w.TickMark
    if tick then
        C.count(); img:SetBrushFromTexture(tick, false)
        C.count(); img:SetDesiredSizeOverride({ X = lt.tickSize, Y = lt.tickSize })
        C.count(); img:SetColorAndOpacity(rgba(lt.tick))
    end
    C.count(); img:SetVisibility(cur and tick and VIS.HitTestInvisible or VIS.Hidden)
    pcall(function() C.count(); w.Label.Slot:SetPadding({ Left = lt.tickGap, Top = 0, Right = 0, Bottom = 0 }) end)
    -- the band: the focus band when focused (Polar Night), else the current option's band; the accent bar when focused
    local band = (foc and lt.focus.band.a > 0) and lt.focus.band or (cur and lt.current.band or lt.focus.band)
    if not (foc or cur) then band = { r = band.r, g = band.g, b = band.b, a = 0 } end
    C.count(); w.Band:SetColorAndOpacity(rgba(band))
    local bar = lt.focus.bar
    C.count(); w.Bar:SetDesiredSizeOverride({ X = lt.focus.barW, Y = lt.optionH })
    C.count(); w.Bar:SetColorAndOpacity({ R = bar.r, G = bar.g, B = bar.b, A = foc and bar.a or 0 })
    -- the current option's outline (nightmare)
    local ol = lt.current.outline
    X._setter("SetOutline", function()
        C.count(); w:SetOutline(ol.r, ol.g, ol.b, 0, ol.r, ol.g, ol.b, cur and ol.a or 0, lt.current.outlineW)
    end)
    -- the face: nightmare's focused option is the selection material, else no face; Polar Night no face (the band draws it)
    local sel = lt.focus.face == "selection" and A.get("mat:selection") or nil
    local bs = th.buttonStyle.standard
    local clear = { r = th.white.r, g = th.white.g, b = th.white.b, a = 0 }
    if sel then
        local b = th.brush.selection
        local n = foc and bs.focused.face or clear
        local hf, pf = bs.hover.face, bs.pressed.face
        X._setter("StyleBox", function()
            C.count(); w:StyleBox(w.Btn, sel, sel, n.r, n.g, n.b, n.a, hf.r, hf.g, hf.b, hf.a, pf.r, pf.g, pf.b, pf.a, clear.r, clear.g, clear.b, clear.a,
                b.w, b.h, b.margin, 0)
        end)
    else
        -- no face of its own: hovered and pressed show the focus band's colour (the band draws focus); no frame
        local fb = lt.focus.band
        local function st(f) return { face = f, outline = clear, outlineW = 0, label = th.white, shift = 0 } end
        local args = theme.flatArgs({ normal = st(clear), hover = st(fb), pressed = st(fb), disabled = st(clear), focused = st(clear) }, false)
        X._setter("StyleFlat", function() C.count(); w:StyleFlat(w.Btn, table.unpack(args)) end)
    end
    o.optKey = key
end
local function optionDraw(o, w, fresh)
    local ok, err = pcall(optionLook, o, w, fresh)
    if not ok then C.warnOnce("dropdown option look", "a drop-down option's look failed (is %s's pak current?): %s", C.NAME, firstLine(err)) end
    X._applySounds(o, w, X._themeOf(o))
end
X.KIND.ddoption = {
    pkg = C.OPTION_PKG, short = C.OPTION_SHORT, cls = C.OPTION_CLASS,
    content = function(o, w, fresh) optionDraw(o, w, fresh) end,
    style = function() end, -- content draws it (its look follows its state)
    focusLook = function(o, w, on)
        o.focused = on or nil
        optionDraw(o, w, false)
        return true
    end,
}

-- The list element and the options (made once per Lua state, enough for n; they attach when "#dd" opens).
local function listRec() return SC._recFor(DD.LIST_ID) end
local function ensureList(n)
    local rec = listRec()
    rec.internal = true
    local list = C.els[DD.LIST_ID .. ":list"]
    if not list then
        list = X._new("list", DD.LIST_ID .. ":list", { style = X.resolveStyle({ background = "none", padding = "none" }, "list"), layout = "vertical",
            gapUnits = 0, size = { w = 1, h = 1 }, children = {} }, P.validate({ screen = rec.handle, absolute = { anchor = "top-left", x = 0, y = 0 } }))
    end
    for i = 1, n do
        if not optEl(i) then
            X._new("ddoption", DD.LIST_ID .. ":o" .. i, { idx = i, enabled = true, style = X.resolveStyle(nil) }, { panelEl = list })
        end
    end
    return rec, list
end

-- ---------------------------------------------------------------- open, choose, close

local function openOf()
    local rec = C.windows[DD.LIST_ID]
    if not (rec and rec.open and SC._widgetOf(rec)) then return nil end
    return rec, rec.ddId and C.els[rec.ddId] or nil
end

-- The options bound to el, the list sized, the card placed (open or about to open).
local function bind(el, rec, list)
    local n = #el.options
    for i = 1, DD.MAX_OPTIONS do
        local o = optEl(i)
        if not o then break end
        o.ddId, o.idx, o.optKey = el.id, i, nil
        local want = i <= n
        if o.visible ~= want then X._setVisible(o, want) end
        local w = X._liveWidget(o)
        if w and want then optionDraw(o, w, false) end
    end
    local th = X._themeOf(el)
    local lt = th.dropdown.list
    local cw = X._liveWidget(el)
    local box = nil
    if cw then
        -- each point's numbers copied at once (a returned struct value can be overwritten by the next call)
        local function point(fx, fy)
            C.count()
            local v = cw:ViewportBox({ X = fx, Y = fy })
            return { x = tonumber(v.X), y = tonumber(v.Y) }
        end
        local ok, tl, br = pcall(function() return point(0, 0), point(1, 1) end)
        if ok and tl and br and tl.x and tl.y and br.x and br.y and br.x > tl.x then box = { l = tl.x, t = tl.y, r = br.x, b = br.y }
        else C.warnOnce("dropdown box", "drop-down '%s': its place on screen could not be read (is %s's pak current?); its list opens centred", el.id, C.NAME) end
    end
    local width = box and (box.r - box.l) or (el.width or th.dropdown.width)
    local lw, lh = DD._listSize(n, width, lt)
    list.size = { w = lw, h = lh }
    local lwid = X._liveWidget(list)
    if lwid then pcall(X.KIND.list.content, list, lwid, false); X._resized(list) end
    rec.cardSpec = { material = lt.material, tint = th.white, fill = lt.fill, outline = lt.outline, outlineW = lt.outlineW, padX = lt.pad, padY = lt.pad }
    rec.backdropColor = lt.backdrop
    rec.at = nil
    if box then
        local _, vh = SC._viewportOf(cw)
        local x, y, flipped = DD._listPlace(box, lh + 2 * lt.pad, vh, lt.gap, th.window.margin)
        rec.at = { x = x, y = y }
        S.placed = S.placed + 1
        if flipped then S.flipped = S.flipped + 1 end
    end
end

-- Closes the open list (reason: "close" by B / Escape / outside / a choice, "api", "removed", ...). Never raises.
function DD._closeList(reason)
    local rec = openOf()
    if not rec then return end
    local ok, err = pcall(SC._closeById, DD.LIST_ID, reason == "api" and "api" or "close")
    if not ok then C.warnOnce("dropdown close", "closing a drop-down's list failed: %s", firstLine(err)) end
end

function DD._open(el)
    if not el.enabled or el.open then return false end
    local rec, list = ensureList(#el.options)
    SC._closeStale(rec) -- a list record whose widget went: its old onClosed runs before the new one is set
    local cur = openOf()
    if cur then DD._closeList("close") end -- another drop-down's list (one at a time)
    rec.ddId = el.id
    bind(el, rec, list)
    local host = C.hostOf(el)
    local onScreen = C.gameScreen(host)
    local win = C.windowOfHost(host)
    -- in a window: the list opens over whatever that window is over (match, a game screen, or nothing: the title menu)
    local over = onScreen and host or (win and win.over) or nil
    -- directly on a game screen: focus goes back to the control (its live widget), not the screen, after any close; in a
    -- window the window hands focus back to it
    local returnTo = nil
    if onScreen then
        local w = X._liveWidget(el)
        if w then returnTo = w end
    end
    rec.onClosed = function()
        rec.ddId = nil
        S.closes = S.closes + 1
        local e = C.els[el.id]
        if e == el and not el.removed then
            el.open = nil
            local w = X._liveWidget(el)
            if w then pcall(drawFace, el, w) end
        end
    end
    el.open = true
    local curOpt = optEl(el.index)
    local ok, err = pcall(SC._openWindow, DD.LIST_ID, { close = true, dismiss = "outside", over = over, returnTo = returnTo, internal = true,
        exactTheme = C.themeNameOf(el), focus = curOpt and curOpt.id or nil }, pre("open")) -- focus (and the input mode) on the current option
    if not ok then
        el.open, rec.onClosed, rec.ddId = nil, nil, nil
        C.warnOnce("dropdown open:" .. el.id, "drop-down '%s': its list could not open: %s", el.id, firstLine(err))
        return false
    end
    S.opens = S.opens + 1
    local w = X._liveWidget(el)
    if w then pcall(drawFace, el, w) end
    return true
end

-- A choice of option o: the list closes (focus goes back to the control), then onChange once if it changed.
local function choose(o)
    local el = C.els[o.ddId or ""]
    if not (el and not el.removed and el.kind == "dropdown") then return end
    local idx = o.idx
    S.chooses = S.chooses + 1
    DD._closeList("close")
    if idx == el.index or not el.options[idx] then return end
    el.index = idx
    refresh(el)
    S.changes = S.changes + 1
    if C.debugOn() then C.log.debug("ui dropdown '%s' -> %d", el.id, idx) end
    local ok, err = C.callDependent(el.onChange, el.handle, idx, el.options[idx].text)
    if not ok then
        S.throws = S.throws + 1
        if not el.warnedChange then
            el.warnedChange = true
            C.log.warn("dropdown '%s' onChange: %s", el.id, firstLine(err))
        end
    end
end
DD._choose = choose

-- ---------------------------------------------------------------- the click hooks (one each per Lua state)

local function chainVisible(el)
    local n = 0
    while el and n < 4 do
        if not el.visible then return false end
        el, n = el.panel, n + 1
    end
    return true
end
local function clicked(ctx, kind)
    local w = ctx:get()
    if not C.valid(w) then return end
    local tag = X._readTag(w, kind)
    local mine = C.LOWER .. ":" .. C.modTag .. ":"
    if not tag or tag:sub(1, #mine) ~= mine then S.ignored = S.ignored + 1 return end -- another mod's
    local el = C.els[tag:sub(#mine + 1)]
    if not el or el.removed or el.kind ~= kind then S.ignored = S.ignored + 1 return end
    local cur = el.ref and C.deref(el.ref)
    if not cur or cur:GetAddress() ~= w:GetAddress() then S.ignored = S.ignored + 1 return end -- not its live widget
    if el.enabled == false or not chainVisible(el) then S.dropped = S.dropped + 1 return end
    local now = C.micros()
    if el.lastClick and now - el.lastClick < DEBOUNCE_US then S.debounced = S.debounced + 1 return end
    el.lastClick = now
    C.used(el) -- core story 27: a window's focus follows the mouse (and the Accept key's own click)
    C.inDispatch = C.inDispatch + 1
    local ok, err = pcall(kind == "dropdown" and DD._open or choose, el)
    C.inDispatch = C.inDispatch - 1
    if not ok then C.warnOnce("dropdown click " .. kind, "drop-down click handling failed: %s", firstLine(err)) end
end
local function onDropdown(ctx)
    local ok, err = pcall(clicked, ctx, "dropdown")
    if not ok then C.warnOnce("dropdown dispatch", "drop-down click handling failed: %s (further failures not logged)", firstLine(err)) end
end
local function onOption(ctx)
    local ok, err = pcall(clicked, ctx, "ddoption")
    if not ok then C.warnOnce("dropdown dispatch", "drop-down click handling failed: %s (further failures not logged)", firstLine(err)) end
end
DD._onDropdown, DD._onOption = onDropdown, onOption

-- ---------------------------------------------------------------- what the open list draws stays loaded
-- A garbage collection unloads whatever only weak handles hold, and the click hook may load nothing: the screen, list and
-- option classes and every asset the open list (and its control, open) draws, in every built theme, are referenced by
-- the game instance (<Core>_Keep). Kept once, the weak handles in text.lua and assets.lua stay good.
local KEEP_CLASSES = { "screen", "list", "ddoption" }
local KEEP_TRIES = 20 -- UI ticks an item that can't be loaded is tried again

function DD._drawnAssets()
    local seen, out = {}, {}
    local function add(key)
        if key and not seen[key] then seen[key] = true; out[#out + 1] = key end
    end
    local names = {}
    for name in pairs(theme.themes) do names[#names + 1] = name end
    table.sort(names)
    add("font:Engine")
    for _, name in ipairs(names) do
        local th = theme.themes[name]
        local d = th.dropdown
        local lt = d.list
        for _, r in ipairs({ d.value, d.count, lt.label, lt.count }) do add("font:" .. r.font) end
        if d.face ~= "flat" then add("mat:strip"); add("mat:selection") end
        if lt.focus.face == "selection" then add("mat:selection") end
        if lt.material and lt.material ~= "none" then add("mat:" .. lt.material) end
        add(d.chevron.art == "arrow" and "tex:arrow-right" or ("art:" .. d.chevron.art))
        add("art:tick")
        for _, s in pairs({ th.sound.pressed, th.sound.hovered }) do
            if type(s) == "string" then add("snd:" .. s) end
        end
    end
    return out
end

local keep = { done = false, held = {}, tries = {}, warned = false }

local function keepWarn(fmt, ...)
    if keep.warned then return end
    keep.warned = true
    C.log.warn("drop-downs: their lists' classes and assets can't be kept loaded (a list may open late after a garbage collection): " .. fmt, ...)
end

-- One pass, outside any hook. keep.done: nothing left to try in this Lua state.
local function keepDrawn()
    if keep.done or X._inHook() or A.hooked() then return end
    local name = C.NAME .. "_Keep"
    if type(_G[name]) ~= "function" then
        keep.done = true
        keepWarn("%s is missing", name)
        return
    end
    local okG, gi = pcall(FindFirstOf, "GameInstance")
    if not (okG and C.valid(gi)) then
        keep.tries.gi = (keep.tries.gi or 0) + 1
        if keep.tries.gi >= KEEP_TRIES then keep.done = true; keepWarn("no game instance") end
        return
    end
    local okH, giRef = pcall(C.ref, gi)
    if not okH then
        keep.done = true
        keepWarn("%s", firstLine(giRef))
        return
    end
    local pending = false
    local function one(key, get)
        if keep.held[key] then return end
        local tries = keep.tries[key] or 0
        if tries >= KEEP_TRIES then return end
        local okO, o = pcall(get)
        if not (okO and o) then
            keep.tries[key] = tries + 1
            pending = true
            if tries + 1 >= KEEP_TRIES then keepWarn("%s could not be loaded", key) end
            return
        end
        local okR, h = pcall(C.ref, o)
        local okK, got = false, h
        if okR then
            okK, got = N.call(name, h, giRef)
            pcall(C.free, h)
        end
        if okK and got == true then keep.held[key] = true
        else
            keep.tries[key] = KEEP_TRIES -- refused: not tried again
            keepWarn("%s: %s", key, okK and "refused" or firstLine(got))
        end
    end
    for _, kind in ipairs(KEEP_CLASSES) do one("class:" .. kind, function() return X._classOf(kind) end) end
    for _, key in ipairs(DD._drawnAssets()) do one(key, function() return (A.get(key)) end) end
    pcall(C.free, giRef)
    keep.done = not pending
end
DD._keep, DD._keepDrawn = keep, keepDrawn

-- From the UI poll (never inside a hook), once a drop-down exists and the classes are loaded: both hooks, and the
-- option class loaded beforehand (the list opens inside the click hook, where only the cache is read).
local function ensureHooks()
    if X._inHook() then return end
    if not S.hooked and X._classOf("dropdown") then
        S.hooked = true -- once only (a retry could double the hook)
        local ok, err = pcall(RegisterHook, C.DROPDOWN_CLICK_FN, onDropdown)
        if not ok then C.warnOnce("dropdown hook", "drop-downs: RegisterHook(%s) failed (is %s's pak current?): %s", C.DROPDOWN_CLICK_FN, C.NAME, firstLine(err)) end
    end
    if not S.optionHooked and X._classOf("ddoption") then
        S.optionHooked = true
        local ok, err = pcall(RegisterHook, C.OPTION_CLICK_FN, onOption)
        if not ok then C.warnOnce("dropdown option hook", "drop-down options: RegisterHook(%s) failed (is %s's pak current?): %s", C.OPTION_CLICK_FN, C.NAME, firstLine(err)) end
    end
    X._classOf("screen")
    A.get("art:tick")
    A.get("art:chevron")
    keepDrawn()
end
H._host{ poll = function() end, reset = function() end, dispatch = function()
    if S.hooked and S.optionHooked and keep.done then return nil end
    for _, el in ipairs(C.order) do
        if el.kind == "dropdown" and not el.removed then ensureHooks() return nil end
    end
    return nil
end }

-- ---------------------------------------------------------------- public

local function dd(h, fn) return C.element(h, "dropdown." .. fn, "dropdown") end
local function argc(fn, want, n, what)
    if n ~= want then C.fail("%s: expected %d argument%s (%s), got %d", pre(fn), want, want == 1 and "" or "s", what, n) end
end

---Creates a drop-down, or updates the one with the same id.
---@param opts Nucleus.Ui.DropdownOpts
---@param ... any no further arguments (extra ones raise)
---@return table handle drop-down handle
---@since 0.41.0
function DD.create(opts, ...)
    C.enter("dropdown.create")
    local p = pre("create")
    if type(opts) ~= "table" then C.fail("%s: expected a table { id, options, selected, onChange, place, enabled, tooltip, width }, got %s", p, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", p, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not CREATE_KEYS[k] then C.fail("%s: unknown key %s (valid: %s)", p, C.describe(k), keyList(CREATE_KEYS)) end
    end
    local id = X._validId(opts.id, "dropdown.create")
    local options = DD._validOptions(opts.options, p)
    local index = opts.selected == nil and 1 or DD._validIndex(opts.selected, #options, p, "selected")
    if type(opts.onChange) ~= "function" then C.fail("%s: onChange must be a function, got %s", p, C.describe(opts.onChange)) end
    local enabled = validBool(opts.enabled, p, "enabled", true)
    local tooltip = St.validateTooltip(opts.tooltip, p)
    local width = DD._validWidth(opts.width, p)
    if opts.place ~= nil and type(opts.place) ~= "table" then C.fail("%s: place must be a table or nil, got %s", p, C.describe(opts.place)) end
    local intent = opts.place or { corner = "top-right" }
    local place = P.validate(intent)
    if not place.panelEl then X.checkHost("dropdown", place.host, "dropdown.create") end
    X._checkTipHost("dropdown", place.panelEl and C.hostOf(place.panelEl) or place.host, tooltip ~= nil)
    local el = X._existing(id, "dropdown", "dropdown.create")
    if el then
        if el.open then DD._closeList("api") end
        el.options, el.index, el.onChange, el.enabled, el.tooltip, el.width = options, index, opts.onChange, enabled, tooltip, width
        el.lookKey = nil
        refresh(el)
        ensureList(#options) -- more options than before: their elements now, not inside the click hook
        P.place(el.handle, intent)
        X._resized(el)
        return el.handle
    end
    if place.panelEl then X._checkJoin(place.panelEl, "dropdown", "dropdown.create", nil, tooltip ~= nil) end
    A.ensureLoadMapHook()
    el = X._new("dropdown", id, { options = options, index = index, onChange = opts.onChange, enabled = enabled, tooltip = tooltip,
        width = width, style = X.resolveStyle(nil) }, place)
    ensureList(#options) -- the list's elements before any click (they attach when it opens)
    return el.handle
end

---The selected option.
---@param h table drop-down handle
---@param ... any no further arguments (extra ones raise)
---@return integer index
---@return string text
---@return integer? count the option's count, if it has one
---@since 0.41.0
function DD.get(h, ...)
    C.enter("dropdown.get")
    argc("get", 1, 1 + select("#", ...), "handle")
    local el = dd(h, "get")
    local o = el.options[el.index]
    return el.index, o.text, o.count
end

---Selects an option; never calls `onChange`.
---@param h table drop-down handle
---@param ... any one argument: the index (1 to the option count)
---@overload fun(h: table, index: integer)
---@since 0.41.0
function DD.set(h, ...)
    C.enter("dropdown.set")
    argc("set", 2, 1 + select("#", ...), "handle, index")
    local el = dd(h, "set")
    local index = DD._validIndex((...), #el.options, pre("set"), "index")
    if index == el.index then return end
    el.index = index
    refresh(el)
    local rec, open = openOf()
    if open == el then bind(el, rec, C.els[DD.LIST_ID .. ":list"]) end
end

---Replaces the options; the selection stays while in range, else 1 (or `selected`).
---@param h table drop-down handle
---@param ... any options (as in create), then an optional selected index
---@overload fun(h: table, options: (string|{ text: string, count: integer? })[], selected?: integer)
---@since 0.41.0
function DD.setOptions(h, ...)
    C.enter("dropdown.setOptions")
    local n = 1 + select("#", ...)
    if n ~= 2 and n ~= 3 then C.fail("%s: expected 2 or 3 arguments (handle, options[, selected]), got %d", pre("setOptions"), n) end
    local el = dd(h, "setOptions")
    local options = DD._validOptions((...), pre("setOptions"))
    local sel = select(2, ...)
    local index
    if sel ~= nil then index = DD._validIndex(sel, #options, pre("setOptions"), "selected")
    else index = el.index <= #options and el.index or 1 end
    el.options, el.index = options, index
    refresh(el)
    local rec, list = ensureList(#options)
    local _, open = openOf()
    if open == el then
        bind(el, rec, list)
        SC._placeCard(rec)
        X._hostChanged(C.windowHost(DD.LIST_ID))
    end
end

---Enables or disables the drop-down (disabling closes an open list).
---@param h table drop-down handle
---@param ... any one argument: enabled (boolean)
---@overload fun(h: table, enabled: boolean)
---@since 0.41.0
function DD.setEnabled(h, ...)
    C.enter("dropdown.setEnabled")
    argc("setEnabled", 2, 1 + select("#", ...), "handle, enabled")
    local el = dd(h, "setEnabled")
    local v = (...)
    if type(v) ~= "boolean" then C.fail("%s: enabled must be a boolean, got %s", pre("setEnabled"), C.describe(v)) end
    if v == el.enabled then return end
    el.enabled = v
    if not v and el.open then DD._closeList("api") end
    refresh(el)
    X._hostChanged(C.hostOf(el)) -- core story 27: a disabled focused element hands keyboard focus on
end

---Shows or hides the drop-down (hiding closes an open list).
---@param h table drop-down handle
---@param ... any one argument: visible (boolean)
---@overload fun(h: table, visible: boolean)
---@since 0.41.0
function DD.setVisible(h, ...)
    C.enter("dropdown.setVisible")
    argc("setVisible", 2, 1 + select("#", ...), "handle, visible")
    local el = dd(h, "setVisible")
    local v = (...)
    if type(v) ~= "boolean" then C.fail("%s: visible must be a boolean, got %s", pre("setVisible"), C.describe(v)) end
    if not v and el.open then DD._closeList("api") end
    X._setVisible(el, v)
end

---Removes the drop-down (idempotent).
---@param h table drop-down handle
---@param ... any no further arguments (extra ones raise)
---@since 0.41.0
function DD.remove(h, ...)
    C.enter("dropdown.remove")
    argc("remove", 1, 1 + select("#", ...), "handle")
    if type(h) == "table" and C.removedHandle[h] then return end -- idempotent
    local el = dd(h, "remove")
    X._remove(el)
end

---Whether the drop-down is drawn now.
---@param h table drop-down handle
---@param ... any no further arguments (extra ones raise)
---@return boolean
---@since 0.41.0
function DD.isShown(h, ...)
    C.enter("dropdown.isShown")
    argc("isShown", 1, 1 + select("#", ...), "handle")
    local el = dd(h, "isShown")
    return X._shown(el)
end

---Whether its option list is open.
---@param h table drop-down handle
---@param ... any no further arguments (extra ones raise)
---@return boolean
---@since 0.41.0
function DD.isOpen(h, ...)
    C.enter("dropdown.isOpen")
    argc("isOpen", 1, 1 + select("#", ...), "handle")
    local el = dd(h, "isOpen")
    local _, open = openOf()
    return open == el and el.open == true
end

---Closes its option list if open.
---@param h table drop-down handle
---@param ... any no further arguments (extra ones raise)
---@since 0.41.0
function DD.close(h, ...)
    C.enter("dropdown.close")
    argc("close", 1, 1 + select("#", ...), "handle")
    local el = dd(h, "close")
    local _, open = openOf()
    if open == el then DD._closeList("api") end
end

function DD.stats()
    local out = {}
    for k, v in pairs(S) do out[k] = v end
    return out
end
DD._S, DD._open, DD._bind, DD._optEl = S, DD._open, bind, optEl

-- ---------------------------------------------------------------- UI design system story 15: a choice drawn as a drop-down
-- choice.lua swaps a choice's element to kind "dropdown" (el.fromChoice = true; el.sopts keeps the choice's canonical
-- strings) in a Polar Night window. The element keeps the choice's handle, and these internal entry points (never public,
-- so no bad-input cases) run on a validated element: the options as { text } tables, a redraw after a create with the
-- same id, a set, a setEnabled, and a pad / key step.
function DD._optionsOf(sopts)
    local out = {}
    for i, t in ipairs(sopts) do out[i] = { text = t } end
    return out
end
-- A same-id create or a setOptions of a fromChoice element: its list closes, it is drawn again, the list's elements exist.
function DD._refit(el)
    if el.open then DD._closeList("api") end
    el.lookKey = nil
    refresh(el)
    ensureList(#el.options)
end
DD._ensureList = ensureList
function DD._applyIndex(el)
    refresh(el)
    local rec, open = openOf()
    if open == el then bind(el, rec, C.els[DD.LIST_ID .. ":list"]) end
end
function DD._applyEnabled(el)
    if not el.enabled and el.open then DD._closeList("api") end
    refresh(el)
end
-- One step of a focused drop-down made from a choice (Left / Right on the pad or keys): the choice's rules (enabled and
-- visible, a 250 ms debounce per direction, no wrap), then onChange(handle, index, option) once. w: its live widget.
function DD._stepEl(el, w, delta)
    -- story 46: el.gamePicker is core's drop-down in place of a game picker's arrows (ui/game/look.lua). Reached only from a core
    -- window's Left / Right (F.nav); a game screen has no such key path, so on Create World this branch is idle
    if not (el.kind == "dropdown" and (el.fromChoice or el.gamePicker)) or el.removed then return end
    if not el.enabled or not chainVisible(el) then S.dropped = S.dropped + 1 return end
    local now = C.micros()
    el.lastStep = el.lastStep or {}
    local last = el.lastStep[delta]
    if last and now - last < DEBOUNCE_US then S.debounced = S.debounced + 1 return end
    local new = el.index + delta
    if new < 1 or new > #el.options then S.dropped = S.dropped + 1 return end
    el.lastStep[delta] = now
    el.index = new
    S.changes = S.changes + 1
    C.inDispatch = C.inDispatch + 1
    local okA, errA = pcall(DD._applyIndex, el)
    C.inDispatch = C.inDispatch - 1
    if not okA then C.warnOnce("dropdown step:" .. el.id, "drop-down '%s': showing its option failed: %s", el.id, firstLine(errA)) end
    if C.debugOn() then C.log.debug("ui dropdown '%s' -> %d (pad)", el.id, new) end
    local ok, err = C.callDependent(el.onChange, el.handle, new, el.options[new].text)
    if not ok then
        S.throws = S.throws + 1
        if not el.warnedChange then
            el.warnedChange = true
            C.log.warn("choice '%s' onChange: %s", el.id, firstLine(err))
        end
    end
end
return DD
