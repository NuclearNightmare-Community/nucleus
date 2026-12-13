-- Custom Game Settings story 22 (feature ui.game.grid): a game screen's HorizontalBox laid out as rows. Exposed as
-- core.ui.game.grid:
--   create{ id, host, container, rows, gap, marker } -> handle
--   remove(handle)              every game child back in the box in the game's order, with its slot values
--   setMarker(handle, pos, on)  CGS story 23 (core 0.41.0, feature ui.game.grid.marker): item pos's dot shown or not
--   marker(handle, pos) -> bool
--
-- host is a game screen ("createServer"); container names a HorizontalBox of it (by widget name; another class raises
-- when the screen's class is loaded, else it is checked at the open, one WARN); rows is an integer 1 to 8; gap 0 to 32
-- canvas units (default 4): the space between rows and between the items of a row (keep one: with gap 0, items scaled
-- to fractional pixels overlap by a rounded pixel and Slate's navigation skips the next one; VM, story 22). One grid per container per mod: a
-- second create with the same id replaces the first (its new rows and gap apply at once on an open screen), another id
-- on the same container raises.
--
-- At every open, after the insert pass has attached this mod's elements placed in the container, core takes the box's
-- game children in their order (read at the first open of the screen) and then this mod's elements placed there (in
-- creation order), and puts them in rows HorizontalBoxes inside one VerticalBox, which becomes the box's first child
-- (another mod's core widgets in the box stay after it). Each row holds ceil(n / rows) items, the last row the rest
-- (rows that would be empty are not made). An element sits in a frame (a SizeBox) the size of the first game child's
-- desired size (128 x 128 for an enemy card), filling it, so a button tile is a card's size with its label centred.
-- Game children keep their own slot values (size, alignment) in the rows; the gap is their padding. A pass that finds
-- the grid already as wanted (a reopen of the same screen, a queued pass) changes nothing.
--
-- Focus: each row has the navigation rule Stop for Left and Right (set on core's own row boxes, never on a game
-- widget), so Left on a row's first item and Right on its last keep focus where it is; Up and Down are Slate's own.
-- The rule is set again after every pass and after every game tab switch (Slate makes a moved row box again, without
-- it).
-- Core never writes a game child's Visibility or IsEnabled and never changes a game handler. The boxes live in the
-- screen's WidgetTree and are held by a weak handle per open (no StaticFindObject per open). With fewer than 2 items,
-- a container that isn't a HorizontalBox, or a container missing on the open screen, the box is left as it is (this
-- mod's elements at its end), with one WARN per container per Lua state.
--
-- It works under core.ui.game.tabs: a group entry naming the container's ancestor (Overlay_738 for ENEMYSLOTBOX)
-- moves the whole grid with it.
--
-- CGS story 23 (core 0.41.0, feature ui.game.grid.marker): custom-value dots on the items. marker = true | nil (a
-- boolean; false is none). With marker, every item (a game child, or this mod's element in its frame) sits in a core
-- Overlay with a dot above it: a SizeBox of theme.marker.gridDot units at the item's top-right corner (gridDotPad in
-- from the edges) holding an Image of core's T_Dot in theme.marker.color, HitTestInvisible, collapsed until set. The
-- item's click, tooltip and focus stay its own (the dot takes no input). setMarker(h, pos, on) and marker(h, pos):
-- pos is the 1-based position in grid order (the game children in their game order, then this mod's elements in
-- creation order), an integer 1 to 64; on a boolean. The state is kept per position and drawn at every pass and every
-- open (a position past the items is kept, and drawn once an item is there). Both raise on a grid made without marker
-- and on a removed grid. The game children are never changed (the overlay is core's); remove and a fallback take them
-- out of the overlays. The dots shown on drawn items count in a game tab bar's reset confirm (ui/tabs.lua T.count).
--
-- UI design system story 5 (CAP-6; feature ui.game.grid.align): align = "left" | "center" | nil (default "left", the
-- grid at the box's start as before): "center" centres the grid block in its box (the grid's slot fills the box and
-- centres its rows; core's own slot, no game widget changes). frame = true | nil (a boolean; false is none): each of
-- this mod's elements in the grid sits in the first game child's frame at that child's size: a core Border inside its
-- SizeBox drawing the first card's own Border brush (the game card's Button_48 WidgetStyle.Normal, read at each open),
-- so a text tile reads as one more card. A first card without that brush leaves the elements unframed, with one WARN per
-- container per Lua state.
local BASE = (...):gsub("%.ui%.game%.grid$", "")
local C = require(BASE .. ".ui.common")
local X = require(BASE .. ".ui.text")
local G = require(BASE .. ".ui.game")
local H = require(BASE .. ".ui.hud")      -- CGS story 23: the UI tick (a dot whose texture waited for the cache)
local A = require(BASE .. ".ui.assets")   -- CGS story 23: the dot's texture (core's T_Dot)
local T = require(BASE .. ".ui.tabs")     -- CGS story 23: the reset confirm's count (T._extraCount, T._drawnWidget)
local theme = require(BASE .. ".ui.theme")

---@class Nucleus.Ui.GameGridCreateOpts
---@field id string the grid's id (the same id again replaces it)
---@field host string a game screen name ("createServer")
---@field container string widget name of a HorizontalBox of that screen
---@field rows integer 1 to 8
---@field gap? integer 0 to 32 canvas units between items (default 4)
---@field marker? boolean every item gets a custom-value dot
---@field align? "left"|"center" where the grid block sits in its box (default "left")
---@field frame? boolean this mod's elements sit in the first game card's frame

---@class Nucleus.Ui.GameGrid
local GR = {}
local CREATE_KEYS = { id = true, host = true, container = true, rows = true, gap = true, marker = true,
    align = true, frame = true } -- UI design system story 5
local KEY_LIST = "align, container, frame, gap, host, id, marker, rows"
local ALIGNS = { left = 0, center = 2 } -- EHorizontalAlignment of the grid's slot in its box (story 5)
local CARD_BUTTON = "Button_48" -- the game card's button whose Normal brush is the card's frame (story 5)
local POS_MAX = 64 -- CGS story 23: a marker position's range
local DOT_KEY = "mark:dot"
-- EHorizontalAlignment Right, EVerticalAlignment Top (SlateCore_enums)
local HA_RIGHT, VA_TOP = 3, 1
local NAME_MAX = 64
local ROWS_MAX, GAP_MAX = 8, 32 -- validation bounds (the default gap is the theme's gridGap)
-- EUINavigation Left / Right, EUINavigationRule Stop (SlateCore_enums, V8.2.3 dumps)
local NAV_LEFT, NAV_RIGHT, NAV_STOP = 0, 1, 3
local FILL = 0 -- EHorizontalAlignment / EVerticalAlignment Fill

local recs = {}     -- id -> rec
local byBox = {}    -- host .. "|" .. container -> rec
GR.handleOf = setmetatable({}, { __mode = "k" })
local seq = 0
local S = { arranges = 0, builds = 0, skips = 0, restores = 0, few = 0, missing = 0, rules = 0,
    marks = 0, dotsShown = 0, dotWaits = 0 } -- CGS story 23

local function pre(fn) return C.UI .. ".game.grid." .. fn end
local function firstLine(e) return (tostring(e):match("^[^\n]*")) end

-- ---------------------------------------------------------------- pure

-- The row sizes for n items in at most rows rows: each ceil(n / rows), the last the rest; no empty row.
function GR._split(n, rows)
    local out = {}
    if n <= 0 then return out end
    local per = math.ceil(n / rows)
    local left = n
    while left > 0 do
        local k = math.min(per, left)
        out[#out + 1] = k
        left = left - k
    end
    return out
end

local function widgetName(v, what, p)
    if type(v) ~= "string" or v == "" or #v > NAME_MAX or not v:match("^[A-Za-z_][A-Za-z0-9_]*$") then
        C.fail("%s: %s must be a game widget's name (letters, digits and _, 1 to %d, not starting with a digit), got %s", p, what, NAME_MAX, C.describe(v))
    end
    return v
end

-- The container's class from the screen class's widget tree template, when that class is loaded: a class name, false
-- (not a widget of the screen), or nil (can't tell now). One StaticFindObject (create only).
local function templateClass(host, container)
    local spec = C.GAME_SCREENS[host]
    if not spec then return nil end
    local cls = C.found(spec.class)
    if not cls then return nil end
    local okT, w = pcall(StaticFindObject, spec.class .. ":WidgetTree." .. container)
    if not (okT and C.valid(w)) then return false end
    local okN, n = pcall(function() return w:GetClass():GetFName():ToString() end)
    return okN and n or nil
end
GR._templateClass = templateClass

-- ---------------------------------------------------------------- the box (game thread)

local function nameOf(w)
    local ok, n = pcall(function() return w:GetFName():ToString() end)
    return ok and type(n) == "string" and n or nil
end
local function classNameOf(w)
    local ok, n = pcall(function() return w:GetClass():GetFName():ToString() end)
    return ok and type(n) == "string" and n or nil
end
local function addrOf(w)
    local ok, a = pcall(function() return w:GetAddress() end)
    return ok and a or nil
end
local function children(w)
    local out = {}
    if not w then return out end
    local okN, n = pcall(function() return w:GetChildrenCount() end)
    for i = 0, (okN and tonumber(n) or 0) - 1 do
        local okC, c = pcall(function() return w:GetChildAt(i) end)
        if okC and C.valid(c) then out[#out + 1] = c end
    end
    return out
end
local function parentOf(w)
    local ok, p = pcall(function() return w:GetParent() end)
    return ok and C.valid(p) and p or nil
end

local FRAME = C.NAME .. "GridFrame_"
local function isFrame(w)
    local n = nameOf(w)
    return n ~= nil and n:sub(1, #FRAME) == FRAME
end
-- UI design system story 5: the card frame (a Border) between a frame and its element.
local CARD = C.NAME .. "GridCard_"
local function isCard(w)
    local n = nameOf(w)
    return n ~= nil and n:sub(1, #CARD) == CARD
end
-- A frame's element (through its card Border when framed), and the Border or nil.
local function frameContent(f)
    local t = children(f)[1]
    if t and isCard(t) then return children(t)[1], t end
    return t, nil
end
GR._isCard, GR._frameContent = isCard, frameContent
-- CGS story 23: an item's marker Overlay (its first child the item or the item's frame, its second the dot's SizeBox).
local MARK = C.NAME .. "GridMark_"
local function isMark(w)
    local n = nameOf(w)
    return n ~= nil and n:sub(1, #MARK) == MARK
end
local DOT = C.NAME .. "GridDot_"
local function isDot(w)
    local n = nameOf(w)
    return n ~= nil and n:sub(1, #DOT) == DOT
end
-- A grid row's child as (item or frame or nil, its marker overlay or nil).
local function unmark(c)
    if isMark(c) then
        local first = children(c)[1]
        if first and isDot(first) then first = nil end -- the item went: only the dot is left
        return first, c
    end
    return c, nil
end
GR._isMark, GR._unmark = isMark, unmark

-- Whether el is this mod's element placed in rec's container.
local function ofRec(rec, el)
    return el and not el.removed and not el.panel and el.place and el.place.host == rec.host and el.place.container == rec.container
end

-- The grid VerticalBox of this open (a weak handle), if it is still the box's child; else nil (handle freed).
local function gridOf(rec, box)
    if not rec.gridRef then return nil end
    local okD, g = pcall(C.deref, rec.gridRef)
    local p = okD and g and parentOf(g)
    if p and addrOf(p) == addrOf(box) then return g end
    pcall(C.free, rec.gridRef)
    rec.gridRef = nil
    return nil
end

-- Everything in the box now: game children by name (w, parent), this mod's elements of the container by id (w,
-- parent; frame when in one), and other widgets in the box (another mod's), in box order. grid: this open's grid.
local function collect(rec, box, grid)
    local game, mine, others, boxNames = {}, {}, {}, {}
    local gridAddr = grid and addrOf(grid)
    local function sort(c, parent, inBox, frame)
        local tag = X._coreTagOf(c)
        if tag then
            local el = X._elOfTag(tag)
            if ofRec(rec, el) then
                if not mine[el.id] then mine[el.id] = { el = el, w = c, parent = parent, frame = frame } end
            elseif inBox then
                others[#others + 1] = c
            end
            return
        end
        local n = nameOf(c)
        if n and not game[n] then
            game[n] = { w = c, parent = parent }
            if inBox then boxNames[#boxNames + 1] = n end
        end
    end
    for _, c in ipairs(children(box)) do
        if not (gridAddr and addrOf(c) == gridAddr) then sort(c, box, true, nil) end
    end
    local rows = grid and children(grid) or {}
    for _, row in ipairs(rows) do
        for _, c0 in ipairs(children(row)) do
            local c, mark = unmark(c0) -- CGS story 23: through a marker overlay
            if c == nil then
                -- an overlay whose item went: nothing to sort
            elseif isFrame(c) then
                local t, card = frameContent(c) -- story 5: through the card Border
                if t then sort(t, card or c, false, c) end
            else
                sort(c, mark or row, false, nil)
            end
        end
    end
    -- this mod's elements of the container attached somewhere else (a fresh widget the insert pass did not add)
    for _, el in ipairs(C.order) do
        if ofRec(rec, el) and not mine[el.id] then
            local w = X._liveWidget(el)
            if w then mine[el.id] = { el = el, w = w, parent = parentOf(w) } end
        end
    end
    return game, mine, others, boxNames, rows
end

-- The items in grid order: the game children in the game's order, then this mod's elements in creation order.
local function itemsOf(rec, game, mine, boxNames)
    if not rec.orig then
        rec.orig = {}
        for _, n in ipairs(boxNames) do rec.orig[#rec.orig + 1] = n end
    else
        local known = {}
        for _, n in ipairs(rec.orig) do known[n] = true end
        for _, n in ipairs(boxNames) do if not known[n] then rec.orig[#rec.orig + 1] = n end end
    end
    for _, n in ipairs(boxNames) do
        if not rec.slots[n] then rec.slots[n] = X._saveSlot(game[n].w) end
    end
    local items = {}
    for _, n in ipairs(rec.orig) do
        local g = game[n]
        if g then items[#items + 1] = { name = n, w = g.w, parent = g.parent } end
    end
    local els = {}
    for _, m in pairs(mine) do els[#els + 1] = m end
    table.sort(els, function(a, b) return a.el.seq < b.el.seq end)
    for _, m in ipairs(els) do items[#items + 1] = { el = m.el, w = m.w, parent = m.parent, frame = m.frame } end
    return items
end

-- Whether the grid already holds items as split wants (and the box holds the grid first, then others).
local function asWanted(rec, box, grid, rows, items, split, others)
    if not grid or rec.dirty then return false end
    local direct = children(box)
    if #direct ~= 1 + #others or addrOf(direct[1]) ~= addrOf(grid) then return false end
    if #rows ~= #split then return false end
    local k = 0
    for i, row in ipairs(rows) do
        local cs = children(row)
        if #cs ~= split[i] then return false end
        for _, c0 in ipairs(cs) do
            k = k + 1
            local it = items[k]
            if not it then return false end
            -- CGS story 23: with marker every item sits in a marker overlay, without it none does
            local c, mark = unmark(c0)
            if (mark ~= nil) ~= (rec.marker == true) or c == nil then return false end
            if it.el then
                if not isFrame(c) then return false end
                local t, card = frameContent(c)
                if not t or addrOf(t) ~= addrOf(it.w) then return false end
                if (card ~= nil) ~= (rec.cardFrame == true and rec.cardBrush == true) then return false end -- story 5
            elseif addrOf(c) ~= addrOf(it.w) then
                return false
            end
        end
    end
    return k == #items
end

local function takeOut(w, parent)
    if parent then
        local ok = pcall(function() C.count(); parent:RemoveChild(w) end)
        if ok then return end
    end
    pcall(function() C.count(); w:RemoveFromParent() end)
end

-- The first game child's desired size (canvas units), read once per open; nil when it can't be read yet.
local function frameSize(rec, items)
    if rec.frame then return rec.frame end
    local first
    for _, it in ipairs(items) do if it.name then first = it.w break end end
    if not first then return nil end
    pcall(function() C.count(); first:ForceLayoutPrepass() end)
    local ok, v = pcall(function() C.count(); local d = first:GetDesiredSize() return { tonumber(d.X), tonumber(d.Y) } end)
    if ok and v[1] and v[2] and v[1] > 0 and v[2] > 0 and v[1] < 4096 and v[2] < 4096 then
        rec.frame = { w = v[1], h = v[2] }
        return rec.frame
    end
    C.warnOnce("game grid frame " .. rec.host .. "|" .. rec.container, "game grid '%s': the size of %s's first game child in '%s' could not be read; this mod's elements there are not framed to it", rec.id, rec.host, rec.container)
    return nil
end
GR._frameSize = frameSize

local classes = {} -- path -> class (/Script classes: never unloaded)
local function construct(s, path, name)
    local cls = classes[path]
    if not (cls and C.valid(cls)) then cls = C.found(path) classes[path] = cls end
    if not cls then error("class " .. path .. " not found", 0) end
    seq = seq + 1
    C.count()
    local w = StaticConstructObject(cls, s.WidgetTree, FName(C.NAME .. name .. tostring(C.modTag) .. "_" .. seq))
    if not C.valid(w) then error("making a " .. path:match("[^.]+$") .. " failed", 0) end
    return w
end

local function pad(slot, left, top)
    if slot == nil then return end
    pcall(function() C.count(); slot:SetPadding({ Left = left, Top = top, Right = 0, Bottom = 0 }) end)
end

-- A game child's own slot values on its new slot (size and alignment; its padding is the gap).
local function gameSlot(rec, it, slot, left)
    local v = rec.slots[it.name]
    if v and slot ~= nil then
        if v.size then pcall(function() C.count(); slot:SetSize(v.size) end) end
        if v.ha then pcall(function() C.count(); slot:SetHorizontalAlignment(v.ha) end) end
        if v.va then pcall(function() C.count(); slot:SetVerticalAlignment(v.va) end) end
    end
    pad(slot, left, 0)
end

-- Every item back in the box: the game children in the game's order with their slot values, the other widgets,
-- then this mod's elements; the grid (if any) taken out.
local function restore(rec, box, grid, items, others)
    S.restores = S.restores + 1
    for _, it in ipairs(items) do takeOut(it.w, it.parent) end
    if grid then pcall(function() C.count(); grid:RemoveFromParent() end) end
    for _, c in ipairs(others) do takeOut(c, box) end
    for _, it in ipairs(items) do
        if it.name then
            local ok, slot = pcall(function() C.count(); return box:AddChild(it.w) end)
            if ok and rec.slots[it.name] then X._restoreSlot(it.w, rec.slots[it.name], rec.container) end
            if not ok then C.warnOnce("game grid restore " .. rec.id, "game grid '%s': putting a game child back into '%s' failed: %s", rec.id, rec.container, firstLine(slot)) end
        end
    end
    for _, c in ipairs(others) do pcall(function() C.count(); box:AddChild(c) end) end
    for _, it in ipairs(items) do
        if it.el then pcall(function() C.count(); box:AddChild(it.w) end) end
    end
    if rec.gridRef then pcall(C.free, rec.gridRef) rec.gridRef = nil end
end

-- This mod's elements not in the box yet (a fresh widget, or one left in a frame) at its end: the box as the insert
-- pass would have it without a grid.
local function plain(rec, s, box, mine)
    local els = {}
    for _, m in pairs(mine) do els[#els + 1] = m end
    table.sort(els, function(a, b) return a.el.seq < b.el.seq end)
    local boxAddr = addrOf(box)
    for _, m in ipairs(els) do
        local p = parentOf(m.w)
        if not (p and addrOf(p) == boxAddr) then
            takeOut(m.w, p)
            pcall(function() C.count(); box:AddChild(m.w) end)
        end
        X._afterInsert(m.el, m.w, s)
    end
end

-- Left / Right stop at the row's ends. UMG applies a navigation rule to the row's Slate widget only when it is set
-- (BuildNavigation) or when the owning UserWidget is rebuilt; a row box made again by Slate (an ancestor taken out of
-- the tree and put back: a game tab switch moves Overlay_738) loses it, so it is set again after every such move
-- (VM, story 22: Right on row 1 left the grid after a tab switch).
local function rowRules(hb)
    pcall(function() C.count(); hb:SetNavigationRuleBase(NAV_LEFT, NAV_STOP) end)
    pcall(function() C.count(); hb:SetNavigationRuleBase(NAV_RIGHT, NAV_STOP) end)
end

-- The rules on every row of rec's grid on this open (after a pass that kept it, or a move of an ancestor).
local function applyRules(rec)
    if rec.removed or not rec.gridRef then return 0 end
    local okD, g = pcall(C.deref, rec.gridRef)
    if not (okD and g) then return 0 end
    local n = 0
    -- UI design system story 5: Up from the first row to the selected tab of a game tab bar over the grid's screen, when
    -- that bar asks for it (centred tabs: ui/game/tabs.lua X._gameUpTarget)
    local upFn = X._gameUpTarget and X._gameUpTarget[rec.host]
    local okU, up = false, nil
    if upFn then okU, up = pcall(upFn) end
    for i, row in ipairs(children(g)) do
        rowRules(row)
        if i == 1 then
            -- no target (nightmare now, the bar removed): an earlier explicit Up goes back to Escape
            if okU and up then pcall(function() C.count(); row:SetNavigationRuleExplicit(2, up) end)
            elseif upFn then pcall(function() C.count(); row:SetNavigationRuleBase(2, 0) end) end
        end
        n = n + 1
    end
    S.rules = S.rules + 1
    return n
end
GR._applyRules = applyRules

-- CGS story 23: an item (a game child or a frame) in a marker overlay with its dot (collapsed); returns the overlay.
local function wrapMark(s, content)
    local mk = theme.marker
    local ov = construct(s, "/Script/UMG.Overlay", "GridMark_")
    pcall(function() C.count(); ov:SetVisibility(C.VIS.SelfHitTestInvisible) end)
    C.count(); ov:AddChild(content)
    local db = construct(s, "/Script/UMG.SizeBox", "GridDot_")
    pcall(function() C.count(); db:SetWidthOverride(mk.gridDot) end)
    pcall(function() C.count(); db:SetHeightOverride(mk.gridDot) end)
    pcall(function() C.count(); db:SetVisibility(C.VIS.Collapsed) end)
    local img = construct(s, "/Script/UMG.Image", "GridDotImg_")
    pcall(function() C.count(); img:SetVisibility(C.VIS.HitTestInvisible) end)
    C.count(); db:AddChild(img)
    C.count()
    local ds = ov:AddChild(db)
    if ds ~= nil then
        pcall(function() C.count(); ds:SetHorizontalAlignment(HA_RIGHT) end)
        pcall(function() C.count(); ds:SetVerticalAlignment(VA_TOP) end)
        pcall(function() C.count(); ds:SetPadding({ Left = 0, Top = mk.gridDotPad, Right = mk.gridDotPad, Bottom = 0 }) end)
    end
    return ov
end

-- UI design system story 5: the first game child's card brush (its Button_48's WidgetStyle.Normal; valid only in this
-- call), or nil with one WARN per container when it has none.
local function cardBrushOf(rec, items)
    local first
    for _, it in ipairs(items) do if it.name then first = it.w break end end
    local ok, br = false, nil
    if first then ok, br = pcall(function() return first[CARD_BUTTON].WidgetStyle.Normal end) end
    if ok and br ~= nil then return br end
    C.warnOnce("game grid card " .. rec.host .. "|" .. rec.container, "game grid '%s': %s's first game child in '%s' has no card frame (%s's brush); this mod's elements there are not framed", rec.id, rec.host, rec.container, CARD_BUTTON)
    return nil
end
GR._cardBrushOf = cardBrushOf

local function build(rec, s, box, grid, items, split, others)
    S.builds = S.builds + 1
    local fr = frameSize(rec, items)
    local brush = rec.cardFrame and cardBrushOf(rec, items) or nil -- story 5
    rec.cardBrush = brush ~= nil
    -- everything out first (the game children keep living: each is re-added below in this call)
    for _, it in ipairs(items) do takeOut(it.w, it.parent) end
    if grid then pcall(function() C.count(); grid:RemoveFromParent() end) end
    if rec.gridRef then pcall(C.free, rec.gridRef) rec.gridRef = nil end
    for _, c in ipairs(others) do takeOut(c, box) end
    local vb = construct(s, "/Script/UMG.VerticalBox", "Grid_")
    local hbs = {}
    local k = 0
    for i, n in ipairs(split) do
        local hb = construct(s, "/Script/UMG.HorizontalBox", "GridRow_")
        hbs[i] = hb
        C.count()
        local rs = vb:AddChild(hb)
        pad(rs, 0, i > 1 and rec.gap or 0)
        for j = 1, n do
            k = k + 1
            local it = items[k]
            local left = j > 1 and rec.gap or 0
            if it.el then
                local f = construct(s, "/Script/UMG.SizeBox", "GridFrame_")
                if fr then
                    pcall(function() C.count(); f:SetWidthOverride(fr.w) end)
                    pcall(function() C.count(); f:SetHeightOverride(fr.h) end)
                end
                local inner = f
                if brush then -- story 5: the card's frame between the SizeBox and the element
                    local cb = construct(s, "/Script/UMG.Border", "GridCard_")
                    C.count(); cb:SetBrush(brush)
                    pcall(function() C.count(); cb:SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = 0 }) end)
                    pcall(function() C.count(); cb:SetVisibility(C.VIS.SelfHitTestInvisible) end)
                    C.count()
                    local bs = f:AddChild(cb)
                    if bs ~= nil then
                        pcall(function() C.count(); bs:SetHorizontalAlignment(FILL) end)
                        pcall(function() C.count(); bs:SetVerticalAlignment(FILL) end)
                    end
                    pcall(function() C.count(); cb:SetHorizontalAlignment(FILL) end)
                    pcall(function() C.count(); cb:SetVerticalAlignment(FILL) end)
                    inner = cb
                end
                C.count()
                local fs = inner:AddChild(it.w)
                if fs ~= nil and inner == f then
                    pcall(function() C.count(); fs:SetHorizontalAlignment(FILL) end)
                    pcall(function() C.count(); fs:SetVerticalAlignment(FILL) end)
                end
                local put = rec.marker and wrapMark(s, f) or f -- CGS story 23
                C.count()
                pad(hb:AddChild(put), left, 0)
            else
                local put = rec.marker and wrapMark(s, it.w) or it.w -- CGS story 23
                C.count()
                gameSlot(rec, it, hb:AddChild(put), left)
            end
        end
    end
    -- the handle first: a failure after the grid joined the box must still let the rollback find and take it out
    rec.gridRef = C.ref(vb)
    C.count()
    local gs = box:AddChild(vb)
    if gs ~= nil and rec.align == "center" then -- story 5: the block centred in its box
        pcall(function() C.count(); gs:SetSize({ SizeRule = 1, Value = 1.0 }) end)
        pcall(function() C.count(); gs:SetHorizontalAlignment(ALIGNS.center) end)
    end
    for _, c in ipairs(others) do pcall(function() C.count(); box:AddChild(c) end) end
    -- after the grid joined the live box (its Slate widgets exist): Left / Right stop at a row's ends
    for _, hb in ipairs(hbs) do rowRules(hb) end
    rec.dirty = false
end

-- ---------------------------------------------------------------- CGS story 23: the dots

-- One dot (its SizeBox, valid during the call) shown or collapsed. Returns false when it should show but the texture
-- is not in the cache yet (inside a hook or core's dispatch): the UI tick tries again.
local function setDot(db, on)
    if not on then
        pcall(function() C.count(); db:SetVisibility(C.VIS.Collapsed) end)
        return true
    end
    local tex = A.get(DOT_KEY)
    if not tex then
        pcall(function() C.count(); db:SetVisibility(C.VIS.Collapsed) end)
        return false
    end
    local img = children(db)[1]
    if img then
        local col = theme.marker.color
        pcall(function() C.count(); img:SetBrushFromTexture(tex, false) end)
        local wh = theme.WHITE -- the brush untinted; the marker colour is the image's
        pcall(function() C.count(); img:SetBrushTintColor({ SpecifiedColor = { R = wh.r, G = wh.g, B = wh.b, A = wh.a }, ColorUseRule = 0 }) end)
        pcall(function() C.count(); img:SetColorAndOpacity({ R = col.r, G = col.g, B = col.b, A = col.a }) end)
    end
    pcall(function() C.count(); db:SetVisibility(C.VIS.HitTestInvisible) end)
    S.dotsShown = S.dotsShown + 1
    return true
end

-- Each position of rec's grid on this open: fn(pos, item or frame, marker overlay or nil). Returns the count.
local function eachPos(rec, fn)
    if rec.removed or not rec.gridRef then return 0 end
    local okD, g = pcall(C.deref, rec.gridRef)
    if not (okD and g) then return 0 end
    local pos = 0
    for _, row in ipairs(children(g)) do
        for _, c0 in ipairs(children(row)) do
            pos = pos + 1
            local c, mark = unmark(c0)
            fn(pos, c, mark, g)
        end
    end
    return pos
end

-- Every dot of rec's grid on this open as rec.marks says (a pass, an open, setMarker, the UI tick).
local function applyMarks(rec)
    if not rec.marker then return end
    S.marks = S.marks + 1
    local wait = false
    eachPos(rec, function(pos, _, mark)
        local db = mark and children(mark)[2]
        if db and isDot(db) then
            if not setDot(db, rec.marks[pos] == true) then wait = true end
        end
    end)
    if wait and not rec.dotWait then S.dotWaits = S.dotWaits + 1 end
    rec.dotWait = wait or nil
end
GR._applyMarks = applyMarks

local function guardedMarks(rec)
    local ok, err = pcall(applyMarks, rec)
    if not ok then C.warnOnce("game grid marks " .. rec.id, "game grid '%s': drawing its dots failed: %s", rec.id, firstLine(err)) end
end

-- ui/tabs.lua's count for a game tab bar on host: the dots shown on drawn items of host's grids.
local function countHost(host)
    local n = 0
    for _, rec in pairs(recs) do
        if rec.host == host and rec.marker and not rec.removed and rec.gridRef and next(rec.marks) ~= nil then
            local okD, g = pcall(C.deref, rec.gridRef)
            if okD and g and T._drawnWidget(g) then
                eachPos(rec, function(pos, c, mark)
                    if rec.marks[pos] and c and mark then
                        local db = children(mark)[2]
                        local okI, vi = pcall(function() return c:GetVisibility() end)
                        local okM, vm = pcall(function() return mark:GetVisibility() end)
                        local okB, vb = pcall(function() return db and db:GetVisibility() end)
                        if okI and okM and okB and db and C.drawn(tonumber(vi) or 1) and C.drawn(tonumber(vm) or 1)
                            and C.drawn(tonumber(vb) or 1) then
                            n = n + 1
                        end
                    end
                end)
            end
        end
    end
    return n
end
GR._countHost = countHost
T._extraCount[#T._extraCount + 1] = countHost

local function newOpen(rec, sp)
    rec.screenPath, rec.orig, rec.slots, rec.frame = sp, nil, {}, nil
    if rec.gridRef then pcall(C.free, rec.gridRef) rec.gridRef = nil end
end

-- The box in rec's grid (s: the open screen, box: the container; valid only in this call). Returns "built", "kept",
-- "few", "class" or "removed".
local function arrange(rec, s, box)
    if rec.removed then return "removed" end
    S.arranges = S.arranges + 1
    rec.marks = rec.marks or {} -- CGS story 23
    local sp = C.pathOf(s)
    if rec.screenPath ~= sp then newOpen(rec, sp) end
    local cls = classNameOf(box)
    local grid = gridOf(rec, box)
    local game, mine, others, boxNames, rows = collect(rec, box, grid)
    if cls ~= "HorizontalBox" then
        C.warnOnce("game grid class " .. rec.host .. "|" .. rec.container, "game grid '%s': %s's '%s' is a %s, not a HorizontalBox; it is left as it is", rec.id, rec.host, rec.container, tostring(cls))
        plain(rec, s, box, mine)
        return "class"
    end
    local items = itemsOf(rec, game, mine, boxNames)
    if #items < 2 then
        S.few = S.few + 1
        C.warnOnce("game grid few " .. rec.host .. "|" .. rec.container, "game grid '%s': %s's '%s' holds %d item(s); a grid needs 2 or more, so the box is left as it is", rec.id, rec.host, rec.container, #items)
        if grid then restore(rec, box, grid, items, others) end
        plain(rec, s, box, mine)
        return "few"
    end
    local split = GR._split(#items, rec.rows)
    if asWanted(rec, box, grid, rows, items, split, others) then
        S.skips = S.skips + 1
        applyRules(rec)
        guardedMarks(rec) -- CGS story 23: the dots as the state says (a reopen of the same screen too)
        for _, it in ipairs(items) do if it.el then X._afterInsert(it.el, it.w, s) end end
        return "kept"
    end
    local ok, err = pcall(build, rec, s, box, grid, items, split, others)
    if not ok then
        C.warnOnce("game grid build " .. rec.id, "game grid '%s': building the grid in '%s' failed (the box is put back as it was): %s", rec.id, rec.container, firstLine(err))
        -- every item back in the box (wherever the half-built grid left it), in the game's order
        for _, it in ipairs(items) do it.parent = parentOf(it.w) end
        pcall(restore, rec, box, gridOf(rec, box), items, others)
        plain(rec, s, box, mine)
        return "failed"
    end
    guardedMarks(rec) -- CGS story 23: the new dots as the state says
    for _, it in ipairs(items) do if it.el then X._afterInsert(it.el, it.w, s) end end
    return "built"
end
GR._arrange = arrange

-- text.lua's insert pass for a managed container (s, box: valid only in this call).
local function manager(rec)
    return {
        -- where this mod's widgets wait besides the box itself: the rows and frames of this open's grid
        stash = function(s)
            if not (s and rec.screenPath == C.pathOf(s)) or not rec.gridRef then return nil end
            local okD, g = pcall(C.deref, rec.gridRef)
            if not (okD and g) then return nil end
            local out = {}
            for _, row in ipairs(children(g)) do
                out[#out + 1] = row
                for _, c0 in ipairs(children(row)) do
                    -- CGS story 23: a marker overlay, and the frame in it
                    local c, mark = unmark(c0)
                    if mark then out[#out + 1] = mark end
                    if c and isFrame(c) then
                        out[#out + 1] = c
                        local _, card = frameContent(c) -- story 5: the card Border holds the element
                        if card then out[#out + 1] = card end
                    end
                end
            end
            return out
        end,
        arrange = function(s, box)
            local ok, res = pcall(arrange, rec, s, box)
            if not ok then C.warnOnce("game grid arrange " .. rec.id, "game grid '%s': arranging '%s' failed: %s", rec.id, rec.container, firstLine(res)) end
        end,
        missing = function(why)
            S.missing = S.missing + 1
            local what = why and why.notBox and ("it is a " .. why.notBox .. ", not a HorizontalBox") or "no widget of that name is in the open screen"
            C.warnOnce("game grid missing " .. rec.host .. "|" .. rec.container, "game grid '%s': %s's '%s' is missing (%s); nothing changes until an open that has it", rec.id, rec.host, rec.container, what)
        end,
    }
end
GR._manager = manager

-- ui/game/tabs.lua, after it moved rows of host's screen (a switch, an open): every grid of that host sets its rows'
-- rules again (the moved rows' Slate widgets are new).
local function afterMove(host)
    for _, rec in pairs(recs) do
        if rec.host == host and not rec.removed then
            local ok, err = pcall(applyRules, rec)
            if not ok then C.warnOnce("game grid rules " .. rec.id, "game grid '%s': setting the rows' Left / Right rules failed: %s", rec.id, firstLine(err)) end
        end
    end
end
GR._afterMove = afterMove
X._movedHooks[#X._movedHooks + 1] = afterMove

-- ---------------------------------------------------------------- public

local function newHandle(id)
    return setmetatable({}, {
        __index = { id = id },
        __newindex = function() error(C.UI .. ".game.grid: handles are read-only", 2) end,
        __metatable = "game grid handle",
        __tostring = function() return "game grid '" .. id .. "'" end,
    })
end

local function validRows(v, p)
    local n = type(v) == "number" and math.tointeger(v) or nil
    if not n or n < 1 or n > ROWS_MAX then C.fail("%s: rows must be an integer 1 to %d, got %s", p, ROWS_MAX, C.describe(v)) end
    return n
end
local function validGap(v, p, host)
    if v == nil then return C.themeOfHost(host).gridGap end -- the host screen's theme (story 14: rowGap)
    if type(v) ~= "number" or v ~= v or v < 0 or v > GAP_MAX then C.fail("%s: gap must be a number 0 to %d (canvas units) or nil, got %s", p, GAP_MAX, C.describe(v)) end
    return v
end

-- UI design system story 5: align -> "left" | "center" (nil: "left"). Raises.
function GR._validAlign(v, p)
    if v == nil then return "left" end
    if type(v) ~= "string" or not ALIGNS[v] then C.fail("%s: align must be 'left', 'center' or nil, got %s", p, C.describe(v)) end
    return v
end

-- The box on the open screen back as the game made it (rec's open only).
local function restoreNow(rec)
    local s = G._poll(rec.host)
    local box = s and X._gameBox(rec.host, s, rec.container)
    if not (s and box and rec.screenPath == C.pathOf(s) and rec.orig) then return end
    local grid = gridOf(rec, box)
    local game, mine, others, boxNames = collect(rec, box, grid)
    local items = itemsOf(rec, game, mine, boxNames)
    restore(rec, box, grid, items, others)
end

local function drop(rec)
    local ok, err = pcall(restoreNow, rec)
    if not ok then C.warnOnce("game grid restore " .. rec.id, "game grid '%s': putting '%s' back failed: %s", rec.id, rec.container, firstLine(err)) end
    rec.removed = true
    if recs[rec.id] == rec then recs[rec.id] = nil end
    if byBox[rec.host .. "|" .. rec.container] == rec then byBox[rec.host .. "|" .. rec.container] = nil end
    X._setBoxManager(rec.host, rec.container, nil)
    if rec.gridRef then pcall(C.free, rec.gridRef) rec.gridRef = nil end
    X._queueInsert(rec.host, rec.container) -- this mod's elements back in their own places
end

---Lays a game screen's HorizontalBox out as rows (core.ui.game.grid.create).
---@param opts Nucleus.Ui.GameGridCreateOpts
---@param ... any ignored; extra arguments raise
---@return table handle
---@since 0.39.0
function GR.create(opts, ...)
    C.enter("game.grid.create")
    local p = pre("create")
    if type(opts) ~= "table" then C.fail("%s: expected a table { %s }, got %s", p, KEY_LIST, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", p, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not CREATE_KEYS[k] then C.fail("%s: unknown key %s (valid: %s)", p, C.describe(k), KEY_LIST) end
    end
    local id = X._validId(opts.id, "game.grid.create")
    local host = opts.host
    if not C.gameScreen(host) then C.fail("%s: host must be a game screen (%s), got %s", p, C.GAME_SCREEN_NAMES, C.describe(host)) end
    local container = widgetName(opts.container, "container", p)
    local rows = validRows(opts.rows, p)
    local gap = validGap(opts.gap, p, host)
    -- CGS story 23: marker = true | nil (false: none)
    if opts.marker ~= nil and type(opts.marker) ~= "boolean" then C.fail("%s: marker must be a boolean or nil, got %s", p, C.describe(opts.marker)) end
    local marker = opts.marker == true
    -- UI design system story 5: align = "left" | "center" | nil, frame = boolean | nil
    local align = GR._validAlign(opts.align, p)
    if opts.frame ~= nil and type(opts.frame) ~= "boolean" then C.fail("%s: frame must be a boolean or nil, got %s", p, C.describe(opts.frame)) end
    local cardFrame = opts.frame == true
    local key = host .. "|" .. container
    local other = byBox[key]
    if other and other.id ~= id and not other.removed then C.fail("%s: %s's '%s' already has game grid '%s' (one per container)", p, host, container, other.id) end
    if X._boxManagers[key] and not other then C.fail("%s: %s's '%s' is already managed by a game tab bar", p, host, container) end
    local tc = templateClass(host, container)
    if tc == false then C.fail("%s: container '%s' is not a widget of the %s screen", p, container, host) end
    if tc ~= nil and tc ~= "HorizontalBox" then C.fail("%s: container '%s' is a %s, not a HorizontalBox", p, container, tc) end
    local existing = recs[id]
    if existing and existing.removed then existing = nil end
    local keepHandle
    if existing and (existing.host ~= host or existing.container ~= container) then
        drop(existing) -- the same id on another container: the first grid goes, its box back as the game made it
        keepHandle = existing.handle -- the id's handle now names the new grid
        existing = nil
    end
    local rec = existing or { id = id, host = host, container = container, slots = {}, handle = keepHandle }
    if keepHandle then GR.handleOf[keepHandle] = rec end
    rec.rows, rec.gap = rows, gap
    rec.align, rec.cardFrame = align, cardFrame -- UI design system story 5
    rec.marker = marker -- CGS story 23: the per-position state stays across a create again with marker
    if not marker or not rec.marks then rec.marks = {} end
    if marker then pcall(A.get, DOT_KEY) end -- the dot's texture cached (and preloaded on every map from now on)
    if existing then rec.dirty = true end
    recs[id] = rec
    byBox[key] = rec
    X._setBoxManager(host, container, manager(rec))
    if not rec.handle then
        rec.handle = newHandle(id)
        GR.handleOf[rec.handle] = rec
    end
    X._ensureGame(host)
    X._queueInsert(host, container) -- an open screen gets the grid on the host's next tick
    return rec.handle
end

---Puts every game child back in the box in the game's order (core.ui.game.grid.remove); removing it again does nothing.
---@param h table the grid handle
---@param ... any ignored; extra arguments raise
---@since 0.39.0
function GR.remove(h, ...)
    C.enter("game.grid.remove")
    local n = 1 + select("#", ...)
    if n ~= 1 then C.fail("%s: expected 1 argument (handle), got %d", pre("remove"), n) end
    if type(h) ~= "table" then C.fail("%s: expected a game grid handle, got %s", pre("remove"), C.describe(h)) end
    local rec = GR.handleOf[h]
    if not rec then C.fail("%s: not a game grid handle (use the handle that game.grid.create returned)", pre("remove")) end
    if rec.removed then return end -- idempotent
    drop(rec)
end

-- ---------------------------------------------------------------- CGS story 23: setMarker, marker

local function recOf(h, fn)
    if type(h) ~= "table" then C.fail("%s: expected a game grid handle, got %s", pre(fn), C.describe(h)) end
    local rec = GR.handleOf[h]
    if not rec then C.fail("%s: not a game grid handle (use the handle that game.grid.create returned)", pre(fn)) end
    if rec.removed then C.fail("%s: game grid '%s' was removed", pre(fn), rec.id) end
    return rec
end
local function validPos(v, p)
    local n = math.type(v) == "integer" and v or nil
    if not n or n < 1 or n > POS_MAX then C.fail("%s: pos must be an integer 1 to %d, got %s", p, POS_MAX, C.describe(v)) end
    return n
end
local function needMarker(rec, p)
    if not rec.marker then C.fail("%s: game grid '%s' was created without marker (create it with marker = true)", p, rec.id) end
end

---Shows or hides item pos's custom-value dot (core.ui.game.grid.setMarker); the grid needs marker = true.
---@param h table the grid handle
---@param pos integer 1 to 64, in grid order (game children first, then this mod's elements)
---@param on boolean
---@param ... any ignored; extra arguments raise
---@since 0.41.0
function GR.setMarker(h, ...)
    C.enter("game.grid.setMarker")
    local p = pre("setMarker")
    local n = 1 + select("#", ...)
    if n ~= 3 then C.fail("%s: expected 3 arguments (handle, pos, on), got %d", p, n) end
    local rec = recOf(h, "setMarker")
    local pos, on = ...
    pos = validPos(pos, p)
    if type(on) ~= "boolean" then C.fail("%s: on must be a boolean, got %s", p, C.describe(on)) end
    needMarker(rec, p)
    rec.marks = rec.marks or {}
    if (rec.marks[pos] == true) == on then return end
    rec.marks[pos] = on or nil
    guardedMarks(rec) -- an open screen shows it now (else at the next open)
end

---Whether item pos's dot is set (core.ui.game.grid.marker); the grid needs marker = true.
---@param h table the grid handle
---@param pos integer 1 to 64, in grid order
---@param ... any ignored; extra arguments raise
---@return boolean on
---@since 0.41.0
function GR.marker(h, ...)
    C.enter("game.grid.marker")
    local p = pre("marker")
    local n = 1 + select("#", ...)
    if n ~= 2 then C.fail("%s: expected 2 arguments (handle, pos), got %d", p, n) end
    local rec = recOf(h, "marker")
    local pos = validPos((...), p)
    needMarker(rec, p)
    return (rec.marks or {})[pos] == true
end

-- The UI tick (never inside a hook): a dot that waited for its texture (asked inside a hook or core's dispatch).
H._host{ poll = function() end, reset = function() end, dispatch = function()
    if X._inHook() then return nil end
    for _, rec in pairs(recs) do
        if rec.dotWait and not rec.removed then guardedMarks(rec) end
    end
    return nil
end }

function GR.stats()
    local out = {}
    for k, v in pairs(S) do out[k] = v end
    return out
end
GR._S, GR._recs = S, recs
function GR._reset()
    for k in pairs(recs) do recs[k] = nil end
    for k in pairs(byBox) do byBox[k] = nil end
end
return GR
