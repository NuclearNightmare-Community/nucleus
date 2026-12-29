-- Story 21 (Mod Manager story 2): scrolling lists. Exposed as core.ui.list on the connect API:
--   create{ id = <string>, place = <intent>, size = { w = 32..4096, h = 32..4096 } (or { w, h }),
--           style = <style|nil>, gap = "compact" | "tight" | "normal" | "loose" | nil } -> handle
-- Core story 27: gap "compact" (4 units) is the default between a list's children (it was "tight", 8).
--   setStyle(handle, style)    setVisible(handle, visible)    remove(handle)    isShown(handle) -> boolean
-- (panel.setStyle, setVisible, remove and isShown take a list too, and core.ui.place moves it.)
--
-- A list is WBP_<Core>List: SizeBox "Box" (the list's size, in canvas units) -> Border "Background" -> ScrollBox
-- "Scroll" -> VerticalBox "VBox". Its children go in with place = { list = <handle> }, in creation order, at most 256:
-- text, buttons and rows (a row fills the list's width, so its fill weights line up as columns across rows). The
-- mouse wheel scrolls it natively. A list sits on a host with a cursor (journal, menu, screen) and inside nothing.
-- Removing a child closes the gap; reordering rebuilds the box like a panel (panel.setOrder / move take a list).
--
-- Core story 38 (0.16.0, UI-16): create{ ..., reorderable = <boolean|nil>, onReorder = <function(list, ids)|nil> } lets
-- the player reorder the list's rows: with the mouse (drag a row by its own area; a press on a control stays the
-- control's) and with the keyboard or a gamepad (hold A or Enter on a row about 0.4 s to pick it up, Up / Down move it
-- while held, releasing drops it, B or Escape puts it back; a short press is the control's own action). Only visible,
-- unlocked rows move (row.create's locked, row.setLocked); a locked row and any child that isn't a row stay where they
-- are, and a move never crosses them. Core moves the rows and calls onReorder(list, ids) once per finished move that
-- changed the order (ids: a new array of every child's id in the new order), inside a dependent callback (cached assets
-- only); the dependent decides what the order means and saves it. panel.setOrder / move never call it. reorderable
-- works only while the list sits in the mod's top open window (a screen host); elsewhere it has no effect.
-- onReorder needs reorderable = true.
--
-- Mod Manager v2 story 9 (0.28.0, UI-18): create{ ..., onFocus = <function(list, row)|nil>, side = <panel handle|nil> }.
-- onFocus runs once each time the window's focus moves into a different row of the list (keys, hover, core.ui.focus,
-- a click, a fresh window open), never for a move within the row (a window returning to the row it left is no move)
-- and never re-entrantly, through C.callDependent (a throw is logged once per list), under the hook constraints as a
-- control's onChange (cached assets and widget classes only, no hook registered). side names a panel on the same window, inside nothing: Right on the
-- last focusable of one of the list's rows moves to the panel's first visible focusable line, and Left on the first
-- element of a line in the panel returns to the row that last held focus (else the first row) (focus.lua). Re-creating
-- the list with the same id replaces or clears both.
--
-- Design language story 33 (UI-28, CAP-17): a list created with side keeps ONE selection for every input: a click, or
-- pad / keys focus, selects a row (onFocus and the focused-row band follow focus); hover only lights a row with the
-- theme's rowHoverSolid (a surface fill, never the band) and moves neither the selection nor the panel; the light hides
-- when the pad or keys move focus until the mouse moves. create{ ..., entry = <control handle on the side panel|nil>,
-- rowHeight = <16..200|nil> }: A, Enter or Right on a row moves focus to entry, B or Escape in the panel returns to the
-- same row; rowHeight makes each row that many units tall. A list without side keeps hover-focuses.
local BASE = (...):gsub("%.ui%.list$", "")
local C = require(BASE .. ".ui.common")
local P = require(BASE .. ".ui.place")
local X = require(BASE .. ".ui.text")

---@class Nucleus.Ui.ListOpts
---@field id string unique per mod
---@field place table? placement intent on a host with a cursor; default top-right
---@field size { w: number, h: number }|number[] width and height in canvas units, each 32..4096
---@field style Nucleus.Ui.ElementStyle? look of the list
---@field gap "compact"|"tight"|"normal"|"loose"? space between children; default compact
---@field reorderable boolean? the player can reorder the rows (in a window)
---@field onReorder fun(list: table, ids: string[])? called after a finished move with every child's id in the new order (needs `reorderable`)
---@field onFocus fun(list: table, row: table)? called when focus moves into a different row
---@field side table? handle of a panel on the same window, for Right/Left navigation
---@field entry table? handle of a control on the side panel (needs `side`): A, Enter or Right on a row moves focus to it, B or Escape returns to the row
---@field rowHeight number? height of a row in units (16..200); the row's padding makes up the difference
---@field freezeWhenCovered boolean? hold back `onFocus` while another window is above this one

---@class Nucleus.Ui.List
local L = {}
local SIZE_MIN, SIZE_MAX = 32, 4096
local CREATE_KEYS = { id = true, place = true, size = true, style = true, gap = true, reorderable = true, onReorder = true,
    onFocus = true, side = true, -- UI-18
    entry = true, rowHeight = true, -- design language story 33 (UI-28)
    freezeWhenCovered = true } -- story 25
local VALID_KEYS = "entry, freezeWhenCovered, gap, id, onFocus, onReorder, place, reorderable, rowHeight, side, size, style"
local ROWH_MIN, ROWH_MAX = 16, 200

-- UI-18: side is a live panel handle of this mod, on host (the list's), inside nothing. Returns the panel element.
local function validSide(h, host, pre)
    if type(h) ~= "table" then C.fail("%s: side must be a panel handle or nil, got %s", pre, C.describe(h)) end
    local rid = C.removedHandle[h]
    if rid then C.fail("%s: side handle '%s' was removed", pre, rid) end
    local el = C.handleOf[h]
    if not el then C.fail("%s: side is not an element handle of this mod (use the handle that panel.create returned)", pre) end
    if el.kind ~= "panel" then C.fail("%s: side '%s' is %s, not a panel", pre, el.id, C.ARTICLE[el.kind] or el.kind) end
    if el.panel then C.fail("%s: side panel '%s' sits inside %s '%s' (it must sit on the window, inside nothing)", pre, el.id, el.panel.kind, el.panel.id) end
    if C.hostKind(host) ~= "screen" then
        C.fail("%s: side needs the list on a window (a screen host), got '%s'", pre, tostring(host))
    end
    if el.place.host ~= host then
        C.fail("%s: side panel '%s' is on host '%s', not on the list's ('%s')", pre, el.id, tostring(el.place.host), tostring(host))
    end
    return el
end

-- UI-28: entry is a live element handle of this mod on the side panel (the panel itself or inside it), and needs side.
local function validEntry(h, side, pre)
    if side == nil then C.fail("%s: entry needs side (the panel the entry control sits on)", pre) end
    if type(h) ~= "table" then C.fail("%s: entry must be an element handle on the side panel or nil, got %s", pre, C.describe(h)) end
    local rid = C.removedHandle[h]
    if rid then C.fail("%s: entry handle '%s' was removed", pre, rid) end
    local el = C.handleOf[h]
    if not el then C.fail("%s: entry is not an element handle of this mod (use the handle its create call returned)", pre) end
    if el == side or el.kind == "panel" or el.kind == "list" or el.kind == "row" then
        C.fail("%s: entry '%s' is %s, not a control on the side panel", pre, el.id, C.ARTICLE[el.kind] or el.kind)
    end
    local up, n, inside = el.panel, 0, false
    while up and n < 3 do
        if up == side then inside = true break end
        up, n = up.panel, n + 1
    end
    if not inside then C.fail("%s: entry '%s' is not on the side panel '%s'", pre, el.id, side.id) end
    return el
end

local function validRowHeight(v, side, pre)
    if type(v) ~= "number" or v ~= v or v < ROWH_MIN or v > ROWH_MAX then
        C.fail("%s: rowHeight must be a number from %d to %d (units), got %s", pre, ROWH_MIN, ROWH_MAX, C.describe(v))
    end
    return v + 0.0
end

local function validSize(v)
    local pre = C.UI .. ".list.create"
    if type(v) ~= "table" then C.fail("%s: size must be a table { w = 32..4096, h = 32..4096 }, got %s", pre, C.describe(v)) end
    local w, h
    if v[1] ~= nil or v[2] ~= nil then w, h = v[1], v[2] else w, h = v.w, v.h end
    for k in pairs(v) do
        if k ~= 1 and k ~= 2 and k ~= "w" and k ~= "h" then C.fail("%s: unknown key %s in size (valid: w, h)", pre, C.describe(k)) end
    end
    for _, d in ipairs({ { "w", w }, { "h", h } }) do
        local x = d[2]
        if type(x) ~= "number" or x ~= x or x < SIZE_MIN or x > SIZE_MAX then
            C.fail("%s: size.%s must be a number from %d to %d, got %s", pre, d[1], SIZE_MIN, SIZE_MAX, C.describe(x))
        end
    end
    return { w = w + 0.0, h = h + 0.0 }
end

local function validGap(v)
    if v == nil then return "compact" end
    if type(v) ~= "string" or not P._LIST_GAP[v] then C.fail("%s.list.create: unknown gap %s (valid: %s)", C.UI, C.describe(v), P._LIST_GAP_NAMES) end
    return v
end

---Creates a scrolling list, or updates the one with the same id.
---@param opts Nucleus.Ui.ListOpts
---@param ... any no further arguments (extra ones raise)
---@return table handle list handle
---@since 0.7.0
function L.create(opts, ...)
    C.enter("list.create")
    local pre = C.UI .. ".list.create"
    if type(opts) ~= "table" then C.fail("%s: expected a table { id = ..., place = ..., size = { w, h }, style = ..., gap = ... }, got %s", pre, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", pre, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not CREATE_KEYS[k] then C.fail("%s: unknown key %s (valid: %s)", pre, C.describe(k), VALID_KEYS) end
    end
    -- Core story 38: reorderable and onReorder.
    if opts.reorderable ~= nil and type(opts.reorderable) ~= "boolean" then
        C.fail("%s: reorderable must be a boolean or nil, got %s", pre, C.describe(opts.reorderable))
    end
    if opts.onReorder ~= nil and type(opts.onReorder) ~= "function" then
        C.fail("%s: onReorder must be a function or nil, got %s", pre, C.describe(opts.onReorder))
    end
    if opts.onReorder ~= nil and opts.reorderable ~= true then C.fail("%s: onReorder needs reorderable = true", pre) end
    -- UI-18: onFocus.
    if opts.onFocus ~= nil and type(opts.onFocus) ~= "function" then
        C.fail("%s: onFocus must be a function or nil, got %s", pre, C.describe(opts.onFocus))
    end
    if opts.freezeWhenCovered ~= nil and type(opts.freezeWhenCovered) ~= "boolean" then
        C.fail("%s: freezeWhenCovered must be a boolean or nil, got %s", pre, C.describe(opts.freezeWhenCovered))
    end
    local freezeWhenCovered = opts.freezeWhenCovered == true
    local reorderable = opts.reorderable == true
    local id = X._validId(opts.id, "list.create")
    if opts.place ~= nil and type(opts.place) ~= "table" then C.fail("%s: place must be a table or nil, got %s", pre, C.describe(opts.place)) end
    local size = validSize(opts.size)
    local intent = opts.place or { corner = "top-right" }
    local place = P.validate(intent)
    if place.panelEl then X._checkJoin(place.panelEl, "list", "list.create") end -- raises: a list goes inside nothing
    X.checkHost("list", place.host, "list.create")
    local side = opts.side ~= nil and validSide(opts.side, place.host, pre) or nil -- UI-18
    local entry = opts.entry ~= nil and validEntry(opts.entry, side, pre) or nil -- UI-28
    local rowHeight = opts.rowHeight ~= nil and validRowHeight(opts.rowHeight, side, pre) or nil -- UI-28
    local style = X.resolveStyle(opts.style, "list")
    local gap = validGap(opts.gap)
    local el = X._existing(id, "list", "list.create")
    if el then
        -- Same id: the new size, style, gap and intent; children, order and visibility unchanged. Core story 38: the new
        -- reorderable and onReorder (a change of reorderable cancels a drag or a carry in it).
        if el.reorderable ~= reorderable then C.listChanged(el) end
        el.reorderable, el.onReorder = reorderable, opts.onReorder
        el.onFocus, el.sideId = opts.onFocus, side and side.id or nil -- UI-18: replaced or cleared
        el.entryId = entry and entry.id or nil -- UI-28: replaced or cleared
        local rhChanged = el.rowHeight ~= rowHeight
        el.rowHeight = rowHeight
        el.freezeWhenCovered = freezeWhenCovered -- story 25: replaced (the frozen flag stays)
        el.size = size
        local w = X._liveWidget(el)
        if w then pcall(X.KIND.list.content, el, w, false); X._resized(el) end
        X._setStyle(el, style)
        if rhChanged then
            for _, ch in ipairs(el.children) do
                if ch.kind == "row" then
                    ch.contentH = nil
                    local cw = X._liveWidget(ch)
                    if cw then pcall(X._applyRowPad, ch, cw) end
                end
            end
            X._resized(el)
        end
        if el.gap ~= gap then el.gap, el.gapUnits = gap, P._LIST_GAP[gap]; X._applyGaps(el); X._resized(el) end
        P.place(el.handle, intent)
        return el.handle
    end
    el = X._new("list", id, { style = style, layout = "vertical", gap = gap, gapUnits = P._LIST_GAP[gap], size = size, children = {},
        reorderable = reorderable, onReorder = opts.onReorder, onFocus = opts.onFocus, sideId = side and side.id or nil,
        entryId = entry and entry.id or nil, rowHeight = rowHeight,
        freezeWhenCovered = freezeWhenCovered }, place)
    return el.handle
end

-- Story 25: setFrozen(handle, frozen) holds back the list's onFocus (focus moves are recorded); thawing runs one catch-up
-- onFocus for the current row when it differs from the last one fired. isFrozen(handle) -> boolean: frozen by
-- setFrozen, or by freezeWhenCovered while another window is above the list's.
---Holds back (or releases) the list's `onFocus`; releasing runs one catch-up call.
---@param h table list handle
---@param frozen boolean
---@param ... any no further arguments (extra ones raise)
---@since 0.52.0
function L.setFrozen(h, frozen, ...)
    C.enter("list.setFrozen")
    if select("#", ...) > 0 then C.fail("%s.list.setFrozen: expected 2 arguments (handle, frozen), got %d", C.UI, 2 + select("#", ...)) end
    local el = C.element(h, "list.setFrozen", "list")
    if type(frozen) ~= "boolean" then C.fail("%s.list.setFrozen: frozen must be a boolean, got %s", C.UI, C.describe(frozen)) end
    local was = el.frozen == true
    el.frozen = frozen
    if was and not frozen then
        local F = require(BASE .. ".ui.focus")
        pcall(F.thaw)
    end
end

---Whether `onFocus` is held back (by setFrozen or freezeWhenCovered).
---@param h table list handle
---@param ... any no further arguments (extra ones raise)
---@return boolean frozen
---@since 0.52.0
function L.isFrozen(h, ...)
    C.enter("list.isFrozen")
    if select("#", ...) > 0 then C.fail("%s.list.isFrozen: expected 1 argument (handle), got %d", C.UI, 1 + select("#", ...)) end
    local el = C.element(h, "list.isFrozen", "list")
    local F = require(BASE .. ".ui.focus")
    return F.listFrozen(el) == true
end

---Replaces the list's style.
---@param h table list handle
---@param style Nucleus.Ui.ElementStyle? new style
---@since 0.7.0
function L.setStyle(h, style)
    C.enter("list.setStyle")
    local el = C.element(h, "list.setStyle", "list")
    X._setStyle(el, X.resolveStyle(style, "list"))
end

---Shows or hides the list.
---@param h table list handle
---@param visible boolean
---@since 0.7.0
function L.setVisible(h, visible)
    C.enter("list.setVisible")
    local el = C.element(h, "list.setVisible", "list")
    if type(visible) ~= "boolean" then C.fail("%s.list.setVisible: visible must be a boolean, got %s", C.UI, type(visible)) end
    X._setVisible(el, visible)
end

---Removes the list (idempotent).
---@param h table list handle
---@since 0.7.0
function L.remove(h)
    C.enter("list.remove")
    if type(h) == "table" and C.removedHandle[h] then return end -- idempotent
    local el = C.element(h, "list.remove", "list")
    X._remove(el)
end

---Whether the list is drawn now.
---@param h table list handle
---@return boolean
---@since 0.7.0
function L.isShown(h)
    C.enter("list.isShown")
    local el = C.element(h, "list.isShown", "list")
    return X._shown(el)
end

return L
