-- Story 21 (Mod Manager story 2): rows. Exposed as core.ui.row on the connect API:
--   create{ id = <string>, place = <intent>, style = <style|nil>, gap = "compact" | "tight" | "normal" | "loose" | nil,
--           like = <game row name|nil>, label = <label|nil>, help = <help|nil>, control = <control handle|nil> } -> handle
-- (core story 27: "compact" is 4 units; a row's default stays "tight")
--   setStyle(handle, style)    setVisible(handle, visible)    remove(handle)    isShown(handle) -> boolean
--   setLabel(handle, label)    setHelp(handle, help | nil)     (core story 33: game-style rows only)
--   setLabelAlign(handle, "left" | "center" | "right" | nil)   (UI design system story 19: game-style rows only; create's
--   labelAlign too. The label's justification and its slot's horizontal alignment; nil keeps what was copied from the like row)
--   setLocked(handle, locked)  (core story 38; create's locked = <boolean|nil> too)
-- (panel.setStyle, setVisible, remove and isShown take a row too, and core.ui.place moves it.)
--
-- A row is WBP_<Core>Row: Border "Background" -> HorizontalBox "HBox". It is placed { list = h }, { panel = h } or by
-- any host intent (a host with a cursor: journal, menu, screen). Its children, text and buttons, go in with
-- place = { row = <handle>, fill = 0.1..16 | nil }, at most 16: fill gives the child a Fill slot with that weight
-- (equal weights across the rows of one list line up as columns, since every row has the list's width); no fill is
-- Auto (the child's own width). No list or row inside a row. In the game look (the default on menu and screen) a list's
-- row has the menu's worn-strip background. UI design system story 3 (CAP-3): a layout row (not in a list, not
-- game-style) has no default strip: with no explicit style.background it draws nothing behind its children, and the
-- focused-row band is never drawn on it (focus.lua); a text in a row keeps its own height, vertically centred.
--
-- Core story 33 (0.15.0): a game-style row. like names one of the game's own rows on a game screen (createServer's
-- Overlay_28, the Difficulty row); the row must sit directly on that game screen (its canvas or a game container, never
-- inside a core panel, list or row). It is still core's tagged row widget, but at every attach core reads the named game
-- row and copies its look onto native widgets it builds in the row: the background, the label's and the "?"'s font,
-- colour and justification, every inner slot, and the row's own slot in the game box (text.lua). label (a string or a
-- table of strings by language, 1-64 bytes each) is the row's label; help (a tooltip: a string or a language table,
-- 1-512 bytes, at most 8 lines each) shows on hovering the "?" in the game's own tooltip widget; control (a checkbox,
-- choice, slider or button handle of this mod) is placed into the row, where the game row's control sits: the same as
-- place(control, { row = h }), so the row's children (at most 16) all go there, before the "?". label, help and control
-- need like. A like name that isn't a game row on the open screen gives core's game look and one WARN.
-- style and setStyle have no effect on a game-style row while its like row is a game row (its look is copied; they
-- apply to the fallback look), and gap spaces the children inside its holder.
--
-- UI design system story 50 (feature ui.helpLine): help is any row's, not only a game-style row's: a plain row's help feeds
-- the help line of its window (help.lua; screen.open's helpLine), and setHelp takes a plain row too. On a screen with a help
-- line (hints.create's helpLine on a game screen) a game-style row's "?" is hidden and its popup never made unless the row
-- was made with questionMark = true (game-style rows only).
--
-- Core story 38 (0.16.0): locked = true (or setLocked(h, true)) keeps a row in place in a reorderable list (list.lua):
-- it can't be dragged or picked up, and no other row moves past it. Any row takes it; it means something only in a
-- reorderable list.
--
-- Core story 59 (0.37.0, feature ui.row.marker): a custom-value marker. create's marker = true (plain and game-style
-- rows) reserves a column of theme.marker.column units at the row's left edge, before the first child (or a game-style
-- row's label), whether or not the dot shows; onReset = fn(handle, how) needs marker = true. Rows without marker are
-- unchanged (their column stays collapsed and core makes no call for it).
--   setMarker(handle, shown)   the dot (an 8-unit circle in theme.marker.color) on or off; a row starts with it off
--   marker(handle) -> boolean  whether it shows now
-- Both raise on a row made without marker = true. The dot's state is kept on the element and survives every re-attach.
-- A left click on the column of a row whose dot shows and that has onReset runs onReset(handle, "click") (WBP_<Core>Row's
-- non-focusable Button "MarkBtn" calls <Core>_OnMarker, post-hooked once per Lua state from the UI poll); the column is
-- never a focus stop, and a click on it while the dot is hidden does nothing. Y on a window (focus.lua) or on a game
-- screen (tabs.lua's game-screen keys) runs onReset(handle, "keys"). Core changes nothing itself: the dependent sets the
-- values back and calls setMarker(handle, false). onReset runs through C.callDependent; a throw logs one WARN per row.
local BASE = (...):gsub("%.ui%.row$", "")
local C = require(BASE .. ".ui.common")
local H = require(BASE .. ".ui.hud")
local P = require(BASE .. ".ui.place")
local HL = require(BASE .. ".ui.help") -- UI design system story 50
local X = require(BASE .. ".ui.text")
local St = require(BASE .. ".ui.strings")

---@class Nucleus.Ui.RowOpts
---@field id string unique per mod
---@field place table? placement intent: `{ list = h }`, `{ panel = h }` or a host intent; default top-right
---@field style Nucleus.Ui.ElementStyle? look of the row
---@field gap "compact"|"tight"|"normal"|"loose"? space between children; default tight
---@field like string? name of a game row on the open game screen: makes a game-style row
---@field label (string|table<string,string>)? game-style row's label (needs `like`)
---@field help (string|table<string,string>)? help text shown on the "?" or in the window's help line
---@field control table? checkbox, choice, slider or button handle placed into the row (needs `like`)
---@field labelAlign "left"|"center"|"right"? label justification (needs `like`)
---@field questionMark boolean? keep a game-style row's "?" popup where a help line shows (needs `like`)
---@field locked boolean? can't be dragged in a reorderable list
---@field marker boolean? reserve a column for the custom-value dot
---@field onReset fun(handle: table, how: "click"|"keys", target: string|integer|nil)? called when the dot is clicked or reset by key (needs `marker`)
---@field target (string|integer)? bound action: handed to `onReset` as a third argument (needs `onReset`)
---@field check (fun(target: string|integer): boolean)? refuses a reset whose target no longer passes (needs `target`)

---@class Nucleus.Ui.Row
local R = {}
local CREATE_KEYS = { id = true, place = true, style = true, gap = true, like = true, label = true, help = true, control = true, locked = true,
    marker = true, onReset = true, labelAlign = true, questionMark = true,
    target = true, check = true } -- core story 59; UI design system story 19, story 50 (questionMark)
local DEBOUNCE_US = 250000
local MS = { resets = 0, clicks = 0, keys = 0, throws = 0, ignored = 0, hooked = false, hookTries = 0, applies = 0 } -- core story 59
local LIKE_MAX = 64
local CONTROL_KINDS = { checkbox = true, choice = true, gchoice = true, slider = true, button = true, textbox = true,
    dropdown = true } -- UI design system story 15: only a choice drawn as a drop-down (el.fromChoice), see validControl

local function validGap(v)
    if v == nil then return "tight" end
    if type(v) ~= "string" or not P._LIST_GAP[v] then C.fail("%s.row.create: unknown gap %s (valid: %s)", C.UI, C.describe(v), P._LIST_GAP_NAMES) end
    return v
end

-- Core story 33: like is a game widget's name (as a container intent's names).
local function validLike(v, pre)
    if type(v) ~= "string" then C.fail("%s: like must be a game widget's name (a string), got %s", pre, C.describe(v)) end
    if v == "" then C.fail("%s: like must not be empty", pre) end
    if #v > LIKE_MAX then C.fail("%s: like is %d characters, at most %d", pre, #v, LIKE_MAX) end
    if not v:match("^[A-Za-z_][A-Za-z0-9_]*$") then
        C.fail("%s: like %s is not a widget name (letters, digits and _, not starting with a digit)", pre, C.describe(v))
    end
    return v
end

-- Core story 33: control is a live checkbox, choice, slider, text box or button handle of this mod.
local function validControl(h, pre)
    if type(h) ~= "table" then C.fail("%s: control must be a checkbox, choice, slider, text box or button handle, got %s", pre, C.describe(h)) end
    local rid = C.removedHandle[h]
    if rid then C.fail("%s: control handle '%s' was removed", pre, rid) end
    local el = C.handleOf[h]
    if not el then C.fail("%s: control is not an element handle of this mod (use the handle that checkbox, choice, slider, textbox or button.create returned)", pre) end
    if not CONTROL_KINDS[el.kind] or (el.kind == "dropdown" and not el.fromChoice) then
        C.fail("%s: control '%s' is %s, not a checkbox, choice, slider, text box or button", pre, el.id, C.ARTICLE[el.kind] or el.kind)
    end
    return el
end

---Creates a row (a horizontal container), or updates the one with the same id.
---@param opts Nucleus.Ui.RowOpts
---@param ... any no further arguments (extra ones raise)
---@return table handle row handle
---@since 0.7.0
function R.create(opts, ...)
    C.enter("row.create")
    local pre = C.UI .. ".row.create"
    if type(opts) ~= "table" then C.fail("%s: expected a table { id = ..., place = ..., style = ..., gap = ... }, got %s", pre, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", pre, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not CREATE_KEYS[k] then C.fail("%s: unknown key %s (valid: check, control, gap, help, id, label, labelAlign, like, locked, marker, onReset, place, questionMark, style, target)", pre, C.describe(k)) end
    end
    -- Core story 59: marker and onReset.
    if opts.marker ~= nil and type(opts.marker) ~= "boolean" then C.fail("%s: marker must be a boolean or nil, got %s", pre, C.describe(opts.marker)) end
    local marker = opts.marker == true
    if opts.onReset ~= nil and type(opts.onReset) ~= "function" then C.fail("%s: onReset must be a function or nil, got %s", pre, C.describe(opts.onReset)) end
    if opts.onReset ~= nil and not marker then C.fail("%s: onReset needs marker = true", pre) end
    local target, check = C.validBinding(opts, pre, opts.onReset ~= nil) -- story 25
    -- Core story 38: locked.
    if opts.locked ~= nil and type(opts.locked) ~= "boolean" then C.fail("%s: locked must be a boolean or nil, got %s", pre, C.describe(opts.locked)) end
    local locked = opts.locked == true
    local id = X._validId(opts.id, "row.create")
    if opts.place ~= nil and type(opts.place) ~= "table" then C.fail("%s: place must be a table or nil, got %s", pre, C.describe(opts.place)) end
    -- Core story 33: like, label, help, control.
    local like, label, help, ctl, labelAlign
    -- UI design system story 50: help is any row's (a plain row's feeds its window's help line); questionMark keeps a
    -- game-style row's "?" popup on a screen with a help line
    local questionMark = HL.validFlag(opts.questionMark, pre, "questionMark")
    help = St.validateHelp(opts.help, pre)
    if opts.like == nil then
        local got = {}
        for _, k in ipairs({ "label", "labelAlign", "control", "questionMark" }) do if opts[k] ~= nil then got[#got + 1] = k end end
        if #got > 0 then C.fail("%s: %s %s like = <game row name> (a game-style row)", pre, table.concat(got, " and "), #got == 1 and "needs" or "need") end
    else
        like = validLike(opts.like, pre)
        if opts.label ~= nil then label = St.validateRowLabel(opts.label, pre) end
        if opts.control ~= nil then ctl = validControl(opts.control, pre) end
        labelAlign = R._validAlign(opts.labelAlign, pre) -- UI design system story 19
    end
    local intent = opts.place or { corner = "top-right" }
    local place = P.validate(intent)
    if like then X._checkGameOnly(nil, place, "row.create", true) end
    if place.panelEl then X._checkJoin(place.panelEl, "row", "row.create")
    else X.checkHost("row", place.host, "row.create") end
    local style = X.resolveStyle(opts.style, "row")
    local gap = validGap(opts.gap)
    local el = X._existing(id, "row", "row.create")
    if el then
        if (el.like ~= nil) ~= (like ~= nil) then
            C.fail("%s: id '%s' is already a row %s like; remove it first to change that", pre, id, el.like and "with" or "without")
        end
        local helpChanged = el.help ~= help or el.questionMark ~= questionMark
        el.help = help
        el.questionMark = questionMark or nil
        if like then
            el.like, el.label = like, label
            el.labelAlign = labelAlign
        end
        -- Core story 59: the marker and its callback (the dot's state stays; no marker any more: the column goes)
        el.target, el.check = target, check -- story 25: a re-create replaces the binding
        if el.marker ~= marker or el.onReset ~= opts.onReset then
            el.marker, el.onReset = marker, opts.onReset
            if not marker then el.markerOn = false end
            R._markerRefresh(el)
        end
        if (el.locked == true) ~= locked then
            if el.panel and el.panel.kind == "list" then C.listChanged(el.panel) end
            el.locked = locked
        end
        X._setStyle(el, style)
        if el.gap ~= gap then el.gap, el.gapUnits = gap, P._LIST_GAP[gap]; X._applyGaps(el); X._resized(el) end
        P.place(el.handle, intent)
        if like then
            X._likeRefresh(el)
            if ctl and ctl.panel ~= el then P.place(ctl.handle, { row = el.handle }) end
        end
        if helpChanged then HL.rowChanged(el) end
        return el.handle
    end
    el = X._new("row", id, { style = style, layout = "horizontal", gap = gap, gapUnits = P._LIST_GAP[gap], children = {},
        like = like, label = label, help = help, questionMark = questionMark or nil, labelAlign = labelAlign, locked = locked, marker = marker, onReset = opts.onReset, target = target, check = check, markerOn = false }, place)
    if ctl and ctl.panel ~= el then P.place(ctl.handle, { row = el.handle }) end
    return el.handle
end

---Replaces the row's style.
---@param h table row handle
---@param style Nucleus.Ui.ElementStyle? new style
---@since 0.7.0
function R.setStyle(h, style)
    C.enter("row.setStyle")
    local el = C.element(h, "row.setStyle", "row")
    X._setStyle(el, X.resolveStyle(style, "row"))
end

---Shows or hides the row and its children.
---@param h table row handle
---@param visible boolean
---@since 0.7.0
function R.setVisible(h, visible)
    C.enter("row.setVisible")
    local el = C.element(h, "row.setVisible", "row")
    if type(visible) ~= "boolean" then C.fail("%s.row.setVisible: visible must be a boolean, got %s", C.UI, type(visible)) end
    X._setVisible(el, visible)
end

---Removes the row (idempotent).
---@param h table row handle
---@since 0.7.0
function R.remove(h)
    C.enter("row.remove")
    if type(h) == "table" and C.removedHandle[h] then return end -- idempotent
    local el = C.element(h, "row.remove", "row")
    X._remove(el)
end

---Whether the row is drawn now.
---@param h table row handle
---@return boolean
---@since 0.7.0
function R.isShown(h)
    C.enter("row.isShown")
    local el = C.element(h, "row.isShown", "row")
    return X._shown(el)
end

-- Core story 33: a game-style row's label and help, applied at once when it is live (else at its next attach).
local function likeRow(h, fn, nargs, want)
    C.enter("row." .. fn)
    if nargs ~= want then C.fail("%s.row.%s: expected %d arguments (handle, %s), got %d", C.UI, fn, want, fn == "setLabel" and "label" or fn == "setLabelAlign" and "labelAlign" or "help", nargs) end
    local el = C.element(h, "row." .. fn, "row")
    if not el.like and fn ~= "setHelp" then C.fail("%s.row.%s: row '%s' is not a game-style row (made without like)", C.UI, fn, el.id) end -- story 50: setHelp is any row's
    return el
end

---Changes a game-style row's label.
---@param h table row handle
---@param ... any one argument: the label
---@overload fun(h: table, label: string|table<string,string>)
---@since 0.15.0
function R.setLabel(h, ...)
    local el = likeRow(h, "setLabel", 1 + select("#", ...), 2)
    el.label = St.validateRowLabel((...), C.UI .. ".row.setLabel")
    X._likeRefresh(el)
end

-- UI design system story 19: the label's alignment ("left", "center" or "right"; nil: the like row's own, as copied), for a
-- game-style row (create's labelAlign too). Raises on anything else.
function R._validAlign(v, pre)
    if v == nil then return nil end
    if v ~= "left" and v ~= "center" and v ~= "right" then
        C.fail("%s: labelAlign must be 'left', 'center' or 'right' (or nil), got %s", pre, C.describe(v))
    end
    return v
end

---Changes a game-style row's label justification (nil: the game row's own).
---@param h table row handle
---@param ... any one argument: the alignment
---@overload fun(h: table, align: "left"|"center"|"right"|nil)
---@since 0.50.0
function R.setLabelAlign(h, ...)
    local el = likeRow(h, "setLabelAlign", 1 + select("#", ...), 2)
    el.labelAlign = R._validAlign((...), C.UI .. ".row.setLabelAlign")
    X._likeRefresh(el)
end

---Changes the row's help text (nil clears it).
---@param h table row handle
---@param ... any one argument: the help
---@overload fun(h: table, help: string|table<string,string>|nil)
---@since 0.15.0
function R.setHelp(h, ...)
    local el = likeRow(h, "setHelp", 1 + select("#", ...), 2)
    el.help = St.validateHelp((...), C.UI .. ".row.setHelp")
    if el.like then X._likeRefresh(el) end
    HL.rowChanged(el) -- UI design system story 50: a help line showing this row reads it again
end

-- Core story 38: a row that stays in place in a reorderable list. A change cancels a drag or a carry in its list.
---Locks a row in place in a reorderable list, or unlocks it.
---@param h table row handle
---@param ... any one argument: locked (boolean)
---@overload fun(h: table, locked: boolean)
---@since 0.16.0
function R.setLocked(h, ...)
    C.enter("row.setLocked")
    local n = 1 + select("#", ...)
    if n ~= 2 then C.fail("%s.row.setLocked: expected 2 arguments (handle, locked), got %d", C.UI, n) end
    local el = C.element(h, "row.setLocked", "row")
    local locked = (...)
    if type(locked) ~= "boolean" then C.fail("%s.row.setLocked: locked must be a boolean, got %s", C.UI, C.describe(locked)) end
    if (el.locked == true) == locked then return end
    if el.panel and el.panel.kind == "list" then C.listChanged(el.panel) end
    el.locked = locked
end

-- ---------------------------------------------------------------- core story 59: the marker

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end

-- The marker column and the dot on a row's live widget w (only what changed on this widget). A row made without marker
-- reaches here only after a re-create took its marker away: its column collapses again.
local function applyMarker(el, w, fresh)
    local addr = w:GetAddress()
    if fresh or not el.markDrawn or el.markDrawn.addr ~= addr then el.markDrawn = { addr = addr } end
    local d = el.markDrawn
    local col = el.marker == true
    local dot = col and el.markerOn == true
    if d.col == col and d.dot == dot then return end
    MS.applies = MS.applies + 1
    local V = C.VIS
    if d.col ~= col then
        C.count(); w.MarkBtn:SetVisibility(col and V.Visible or V.Collapsed)
        d.col = col
    end
    local mt = X._themeOf(el) -- UI design system story 1: the row's theme's custom colour
    if col and d.tint ~= mt.name then
        local c = mt.marker.color
        C.count(); w.Dot:SetColorAndOpacity({ R = c.r, G = c.g, B = c.b, A = c.a })
        d.tint = mt.name
    end
    if d.dot ~= dot then
        C.count(); w.Dot:SetVisibility(dot and V.HitTestInvisible or V.Hidden)
        d.dot = dot
    end
end
R._applyMarker = applyMarker
X._markerApply = function(el, w, fresh)
    local ok, err = pcall(applyMarker, el, w, fresh)
    if not ok then C.warnOnce("marker:" .. el.id, "row '%s': its marker column was not drawn (is %s's pak current?): %s", el.id, C.NAME, firstLine(err)) end
end
-- A change on a live row: drawn at once (else at its next attach).
function R._markerRefresh(el)
    local w = X._liveWidget(el)
    if w then X._markerApply(el, w, false) end
end

local function chainVisible(el)
    local n = 0
    while el and n < 4 do
        if not el.visible then return false end
        el, n = el.panel, n + 1
    end
    return true
end
-- Whether a row's dot shows (marker on, the dot on, attached and visible down its chain).
function R._dotShown(el)
    return el ~= nil and el.kind == "row" and not el.removed and el.marker == true and el.markerOn == true
        and el.attached == true and chainVisible(el)
end
-- Whether a reset applies to a row: its dot shows and it has onReset.
function R._resettable(el) return R._dotShown(el) and type(el.onReset) == "function" end
-- Runs a row's onReset(handle, how) ("click" or "keys") when it applies. Returns whether it ran.
function R._fire(el, how)
    if not R._resettable(el) then return false end
    if not C.bindingGate(el) then return false end -- story 25: a refused reset
    MS.resets = MS.resets + 1
    if how == "click" then MS.clicks = MS.clicks + 1 else MS.keys = MS.keys + 1 end
    local ok, err
    if el.target ~= nil then ok, err = C.callDependent(el.onReset, el.handle, how, el.target)
    else ok, err = C.callDependent(el.onReset, el.handle, how) end
    if not ok then
        MS.throws = MS.throws + 1
        if not el.warnedReset then
            el.warnedReset = true
            C.log.warn("row '%s' onReset: %s", el.id, firstLine(err))
        end
    end
    return true
end

-- The click hook (one per Lua state): the row's tag and live widget, then R._fire(el, "click"). Silent for another
-- mod's row, a stale widget and a row whose dot is hidden.
local lastClick = {}
local function markerBody(ctx)
    local w = ctx:get()
    if not C.valid(w) then MS.ignored = MS.ignored + 1 return end
    local okT, tag = pcall(function() return w.CoreTag:ToString() end)
    if not (okT and type(tag) == "string") then MS.ignored = MS.ignored + 1 return end
    local mine = C.LOWER .. ":" .. C.modTag .. ":"
    if tag:sub(1, #mine) ~= mine then MS.ignored = MS.ignored + 1 return end -- another mod's row
    local el = C.els[tag:sub(#mine + 1)]
    if not (el and el.kind == "row" and not el.removed) then MS.ignored = MS.ignored + 1 return end
    local cur = X._liveWidget(el)
    if not cur or cur:GetAddress() ~= w:GetAddress() then MS.ignored = MS.ignored + 1 return end -- not its live widget
    if not R._resettable(el) then MS.ignored = MS.ignored + 1 return end -- the dot is hidden (or no onReset): nothing
    local now = C.micros and C.micros() or 0
    if lastClick[el.id] and now - lastClick[el.id] < DEBOUNCE_US then return end
    lastClick[el.id] = now
    C.clickInput("#marker:" .. el.id) -- the mouse's input
    R._fire(el, "click")
end
local function onMarker(ctx)
    C.inDispatch = C.inDispatch + 1 -- cached assets only, no hook registration (story 37's rule)
    local ok, err = pcall(markerBody, ctx)
    C.inDispatch = C.inDispatch - 1
    if not ok then C.warnOnce("marker dispatch", "row marker click handling failed: %s (further failures not logged)", firstLine(err)) end
end
R._onMarker = onMarker

local function ensureMarkerHook()
    if MS.hooked or X._inHook() then return MS.hooked end
    if not X._classOf("row") then return false end
    MS.hookTries = MS.hookTries + 1
    local ok, err = pcall(RegisterHook, C.MARKER_FN, onMarker)
    MS.hooked = true -- once only (a retry could double the hook)
    if ok then C.log.debug("ui row marker hook registered on %s", C.MARKER_FN)
    else C.warnOnce("marker hook", "row markers: RegisterHook(%s) failed (is %s's pak current?): %s; a click on a dot does nothing (Y still resets)", C.MARKER_FN, C.NAME, firstLine(err)) end
    return true
end
R._ensureMarkerHook = ensureMarkerHook
H._host{ poll = function() end, reset = function() end, dispatch = function()
    if MS.hooked or X._inHook() then return nil end
    for _, el in ipairs(C.order) do
        if el.kind == "row" and not el.removed and el.marker then ensureMarkerHook() break end
    end
    return nil
end }

local function markerRow(h, fn, nargs, want)
    C.enter("row." .. fn)
    if nargs ~= want then C.fail("%s.row.%s: expected %d argument%s (%s), got %d", C.UI, fn, want, want == 1 and "" or "s", want == 1 and "handle" or "handle, shown", nargs) end
    local el = C.element(h, "row." .. fn, "row")
    if el.kind ~= "row" then C.fail("%s.row.%s: not a row handle ('%s' is %s)", C.UI, fn, el.id, C.ARTICLE[el.kind]) end
    if not el.marker then C.fail("%s.row.%s: row '%s' has no marker (create it with marker = true)", C.UI, fn, el.id) end
    return el
end

---Shows or hides the custom-value dot (the row needs `marker = true`).
---@param h table row handle
---@param ... any one argument: shown (boolean)
---@overload fun(h: table, shown: boolean)
---@since 0.37.0
function R.setMarker(h, ...)
    local el = markerRow(h, "setMarker", 1 + select("#", ...), 2)
    local on = (...)
    if type(on) ~= "boolean" then C.fail("%s.row.setMarker: shown must be a boolean, got %s", C.UI, C.describe(on)) end
    if el.markerOn == on then return end
    el.markerOn = on
    R._markerRefresh(el)
end

---Whether the custom-value dot shows (the row needs `marker = true`).
---@param h table row handle
---@param ... any no further arguments (extra ones raise)
---@return boolean shown
---@since 0.37.0
function R.marker(h, ...)
    local el = markerRow(h, "marker", 1 + select("#", ...), 1)
    return el.markerOn == true
end

function R.stats()
    local out = {}
    for k, v in pairs(MS) do out[k] = v end
    return out
end
R._MS = MS
return R
