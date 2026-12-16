-- Unit tests for Custom Game Settings story 22's game grid (ui/game/grid.lua), no engine: the row split for 1 to 16
-- items over 1 to 8 rows, the build against a fake widget tree (order: the game children, then this mod's elements in
-- creation order; the frame of the first game child's size; the gap; Left / Right Stop on every row and nothing set on
-- a game widget), a pass that finds the grid as wanted changing nothing, remove restoring the game's order and slot
-- values, the fewer-than-2 and missing-container WARNs (once each), a container of another class, and create's
-- validation with the nucleus.ui.game.grid.create prefix. The live paths (real cards, clicks, pad focus) are the VM's:
-- Custom Game Settings' screen scenario (GRIDOPEN, GRIDREOPEN, GRIDCLICK, GRIDTIP, GRIDNAV).
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/game_grid_test.lua  (here: MiKTeX's texlua)
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.39.0", floor = "0.1.0" } end
table.insert(package.searchers, 2, function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local f = io.open(path, "r")
    if not f then return "\n\tno file " .. path end
    f:close()
    return assert(loadfile(path)), path
end)
function NotifyOnNewObject() end
function RegisterHook() return 1, 1 end
function RegisterLoadMapPostHook() end
local TEMPLATE = {} -- path -> class name (the screen class's widget tree template)

-- ---------------------------------------------------------------- a fake widget tree
local addrN = 0
local Wm = {}
Wm.__index = Wm
local function W(cls, name, tag)
    addrN = addrN + 1
    return setmetatable({ ok = true, cls = cls, name = name, kids = {}, addr = addrN, nav = {}, tag = tag }, Wm)
end
function Wm:GetClass() local c = self.cls return { GetFName = function() return { ToString = function() return c end } end } end
function Wm:GetFName() local n = self.name return { ToString = function() return n end } end
function Wm:GetAddress() return self.addr end
function Wm:GetFullName() return "X " .. (self.path or self.name) end
function Wm:GetChildrenCount() return #self.kids end
function Wm:GetChildAt(i) return self.kids[i + 1] end
function Wm:GetParent() return self.parent end
function Wm:RemoveChild(c)
    for i, k in ipairs(self.kids) do if k == c then table.remove(self.kids, i) c.parent, c.Slot = nil, nil return true end end
    return false
end
function Wm:RemoveFromParent() if self.parent then self.parent:RemoveChild(self) end end
local Sm = {}
Sm.__index = Sm
function Sm:SetPadding(p) self.pad = p end
function Sm:SetSize(v) self.size = v end
function Sm:SetHorizontalAlignment(v) self.ha = v end
function Sm:SetVerticalAlignment(v) self.va = v end
local failAdd -- n: the n-th AddChild into a grid row raises (a build that fails partway)
function Wm:AddChild(c)
    if failAdd and self.cls == "HorizontalBox" and tostring(self.name):find("GridRow_", 1, true) then
        failAdd = failAdd - 1
        if failAdd == 0 then failAdd = nil error("fake AddChild failure", 0) end
    end
    if c.parent then c.parent:RemoveChild(c) end
    self.kids[#self.kids + 1] = c
    c.parent = self
    c.Slot = setmetatable({}, Sm)
    return c.Slot
end
function Wm:SetNavigationRuleBase(d, r) self.nav[d] = r end
function Wm:SetWidthOverride(v) self.wo = v end
function Wm:SetHeightOverride(v) self.ho = v end
function Wm:ForceLayoutPrepass() end
function Wm:GetDesiredSize() return { X = self.dw or 0, Y = self.dh or 0 } end
-- CGS story 23: visibility (a fresh widget reads Visible, 0) and the dot image's brush
function Wm:SetVisibility(v) self.vis = v end
function Wm:GetVisibility() return self.vis or 0 end
function Wm:SetBrushFromTexture(t) self.tex = t end
function Wm:SetBrushTintColor(c) self.brushTint = c end
function Wm:SetColorAndOpacity(c) self.color = c end

local CLASSES = { ["/Script/UMG.VerticalBox"] = "VerticalBox", ["/Script/UMG.HorizontalBox"] = "HorizontalBox", ["/Script/UMG.SizeBox"] = "SizeBox",
    ["/Script/UMG.Overlay"] = "Overlay", ["/Script/UMG.Image"] = "Image" }
function StaticFindObject(path)
    if CLASSES[path] then return { ok = true, clsName = CLASSES[path] } end
    if TEMPLATE[path] then return W(TEMPLATE[path], "t") end
    if path == "/Game/Graphics/MainMenu/CreateServer.CreateServer_C" and TEMPLATE.loaded then return W("WidgetBlueprintGeneratedClass", "c") end
    return { ok = false }
end
function StaticConstructObject(cls, _, fname) return W(cls.clsName, fname) end
function FindAllOf() return {} end
function LoopInGameThreadWithDelay() return 1 end
function FName(s) return s end
ModRef = { GetSharedVariable = function() return nil end, SetSharedVariable = function() end }

local C = require("nucleus.ui.common")
local X = require("nucleus.ui.text")
local G = require("nucleus.ui.game")
-- CGS story 23: the grid's UI-tick dispatch (H._host), captured while the grid module loads (the last host it registers)
local Hud = require("nucleus.ui.hud")
local hostReg, gridDispatch = Hud._host, nil
Hud._host = function(h) gridDispatch = h.dispatch return hostReg(h) end
local GR = require("nucleus.ui.game.grid")
Hud._host = hostReg
C.valid = function(o) return type(o) == "table" and o.ok == true end
C.bound, C.mod, C.modTag = true, "Test", "Test"
local warns = {}
C.log = { warn = function(fmt, ...) warns[#warns + 1] = string.format(fmt, ...) end, info = function() end, debug = function() end }
-- weak handles: the object itself behind a number
local refs, refN = {}, 0
C.ref = function(o) refN = refN + 1 refs[refN] = o return refN end
C.deref = function(h) return refs[h] end
C.free = function(h) refs[h] = nil end
-- the insert pass pieces the grid uses
local tagged = {}
X._coreTagOf = function(c) return c.tag end
X._elOfTag = function(t) return tagged[t] end
X._saveSlot = function(w) local s = w.Slot or {} return { pad = s.pad, size = s.size, ha = s.ha, va = s.va } end
X._restoreSlot = function(w, v) if v.pad then w.Slot:SetPadding(v.pad) end if v.ha then w.Slot:SetHorizontalAlignment(v.ha) end end
X._liveWidget = function(el) return el.w end
local afterInserts = 0
X._afterInsert = function() afterInserts = afterInserts + 1 end
X._ensureGame = function() end
local queued = {}
X._queueInsert = function(host, name) queued[#queued + 1] = host .. "|" .. name end

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function raises(f, text, name)
    local r, e = pcall(f)
    ok(not r and tostring(e):find(text, 1, true) ~= nil, name, r and "no error" or e)
end

-- ---------------------------------------------------------------- the split
for n = 1, 16 do
    for rows = 1, 8 do
        local sp = GR._split(n, rows)
        local per, sum, good = math.ceil(n / rows), 0, #sp >= 1 and #sp <= rows
        for i, k in ipairs(sp) do
            sum = sum + k
            if i < #sp and k ~= per then good = false end
            if k < 1 or k > per then good = false end
        end
        ok(good and sum == n, string.format("split %d over %d rows: rows of ceil(n/rows), the last the rest, none empty", n, rows), table.concat(sp, ","))
    end
end
ok(table.concat(GR._split(14, 2), ",") == "7,7", "split: 14 in 2 rows is 7 + 7")
ok(table.concat(GR._split(10, 3), ",") == "4,4,2", "split: 10 in 3 rows is 4 + 4 + 2")
ok(table.concat(GR._split(3, 2), ",") == "2,1", "split: 3 in 2 rows is 2 + 1")
ok(table.concat(GR._split(14, 8), ",") == "2,2,2,2,2,2,2", "split: 14 in 8 rows is 7 rows of 2 (no empty row)")
ok(#GR._split(0, 2) == 0, "split: nothing for 0 items")

-- ---------------------------------------------------------------- the build (a fake ENEMYSLOTBOX)
local HOST, BOX = "createServer", "ENEMYSLOTBOX"
local function screen(path)
    local s = W("CreateServer_C", "CreateServer_C_1")
    s.path = path
    s.WidgetTree = {}
    return s
end
local function cards(box, n)
    local out = {}
    for i = 1, n do
        local name = i == n and "BatSlot_Button1_C_0" or ("EnemySlot_Button_C_" .. (i - 1))
        local c = W(i == n and "BatSlot_Button1_C" or "EnemySlot_Button_C", name)
        c.dw, c.dh = 128, 128
        box:AddChild(c)
        out[i] = c
    end
    return out
end
local function tile(id, s)
    local el = { id = id, seq = #C.order + 1, kind = "button", place = { host = HOST, container = BOX, at = "end" } }
    el.w = W("WBP_NucleusButton_C", "Btn_" .. id, "core:Test:" .. id)
    tagged["core:Test:" .. id] = el
    C.order[#C.order + 1] = el
    C.els[id] = el
    return el
end
local function gridOfBox(box) return box.kids[1] end
local function rowNames(box)
    local out = {}
    for _, row in ipairs(gridOfBox(box).kids) do
        local names = {}
        for _, c in ipairs(row.kids) do
            if c.cls == "SizeBox" then names[#names + 1] = c.kids[1] and c.kids[1].name or "?" else names[#names + 1] = c.name end
        end
        out[#out + 1] = table.concat(names, " ")
    end
    return out
end

local s1 = screen("/Engine/Transient.CreateServer_C_1")
local box = W("HorizontalBox", BOX)
local cs = cards(box, 10)
cs[3].Slot:SetPadding({ Left = 1, Top = 2, Right = 3, Bottom = 4 }) -- a game slot value that must come back
local tl = { tile("b-leech", s1), tile("b-infectedDog", s1), tile("b-infectedPlayer", s1), tile("b-monster", s1) }
local rec = { id = "grid", host = HOST, container = BOX, rows = 2, gap = 4, slots = {} }
local res = GR._arrange(rec, s1, box)
ok(res == "built", "build: built", res)
ok(#box.kids == 1 and box.kids[1].cls == "VerticalBox", "build: the box's only child is one VerticalBox")
local g = gridOfBox(box)
ok(#g.kids == 2 and #g.kids[1].kids == 7 and #g.kids[2].kids == 7, "build: 2 rows of 7")
local rn = rowNames(box)
ok(rn[1] == "EnemySlot_Button_C_0 EnemySlot_Button_C_1 EnemySlot_Button_C_2 EnemySlot_Button_C_3 EnemySlot_Button_C_4 EnemySlot_Button_C_5 EnemySlot_Button_C_6",
    "build: row 1 the first 7 cards in the game's order", rn[1])
ok(rn[2] == "EnemySlot_Button_C_7 EnemySlot_Button_C_8 BatSlot_Button1_C_0 Btn_b-leech Btn_b-infectedDog Btn_b-infectedPlayer Btn_b-monster",
    "build: row 2 the rest of the cards, then the tiles in creation order", rn[2])
local fr = g.kids[2].kids[4]
ok(fr.cls == "SizeBox" and fr.wo == 128 and fr.ho == 128, "build: a tile's frame is the first card's size (128 x 128)")
ok(tl[1].w.Slot.ha == 0 and tl[1].w.Slot.va == 0, "build: the tile fills its frame")
ok(g.kids[1].nav[0] == 3 and g.kids[1].nav[1] == 3 and g.kids[2].nav[0] == 3 and g.kids[2].nav[1] == 3, "build: Left and Right Stop on every row")
ok(g.kids[1].nav[2] == nil and g.kids[1].nav[3] == nil, "build: Up and Down left to Slate")
local navOnGame = false
for _, c in ipairs(cs) do if next(c.nav) then navOnGame = true end end
ok(not navOnGame, "build: no navigation rule set on a game card")
ok(g.kids[2].Slot.pad.Top == 4 and g.kids[1].Slot.pad.Top == 0, "build: the gap between rows")
ok(cs[2].Slot.pad.Left == 4 and cs[1].Slot.pad.Left == 0 and fr.Slot.pad.Left == 4, "build: the gap between items, none before a row's first")
ok(afterInserts == 4, "build: each tile gets the insert pass's after-insert (visibility)", afterInserts)

-- a pass that finds the grid as wanted changes nothing
local builds = GR._S.builds
local gridBefore = gridOfBox(box)
for _ = 1, 10 do res = GR._arrange(rec, s1, box) end
ok(res == "kept" and GR._S.builds == builds and gridOfBox(box) == gridBefore, "reopen x10 on the same screen: kept, no rebuild", res)
ok(#box.kids == 1 and #rowNames(box) == 2, "reopen: still one grid, 2 rows, no duplicates")

-- Slate makes a moved row box again without its rule (a game tab switch): the kept pass and the tabs' moved hook set
-- it again (VM, story 22: Right on row 1 left the grid after a tab switch)
do
    local gr = gridOfBox(box)
    for _, row in ipairs(gr.kids) do row.nav = {} end
    res = GR._arrange(rec, s1, box)
    ok(res == "kept" and gr.kids[1].nav[0] == 3 and gr.kids[1].nav[1] == 3 and gr.kids[2].nav[0] == 3 and gr.kids[2].nav[1] == 3,
        "kept pass: Left and Right Stop set again on every row", res)
    for _, row in ipairs(gr.kids) do row.nav = {} end
    local hooked = false
    for _, f in ipairs(X._movedHooks) do if f == GR._afterMove then hooked = true end end
    ok(hooked, "the grid's after-move hook is in the text module's moved hooks")
    GR._recs[rec.id] = rec
    for _, f in ipairs(X._movedHooks) do f(HOST) end
    ok(gr.kids[1].nav[0] == 3 and gr.kids[2].nav[1] == 3, "after a tab move: Left and Right Stop set again on every row")
    for _, row in ipairs(gr.kids) do row.nav = {} end
    for _, f in ipairs(X._movedHooks) do f("otherHost") end
    ok(next(gr.kids[1].nav) == nil, "after a move on another host: nothing set")
    GR._recs[rec.id] = nil
    local navOnCard = false
    for _, c in ipairs(cs) do if next(c.nav) then navOnCard = true end end
    ok(not navOnCard, "the rules again: still none on a game card")
end

-- the insert pass's manager: the rows and frames scanned for this mod's widgets
do
    local m = GR._manager(rec)
    local list = m.stash(s1)
    ok(type(list) == "table" and #list == 2 + 4, "manager.stash: the 2 rows and the 4 frames", list and #list)
    ok(m.stash(screen("/Engine/Transient.Other")) == nil, "manager.stash: nothing for another open")
end

-- a tile removed: the grid is rebuilt with 13
tl[4].removed = true
res = GR._arrange(rec, s1, box)
ok(res == "built" and #gridOfBox(box).kids[1].kids == 7 and #gridOfBox(box).kids[2].kids == 6, "a tile gone: rebuilt as 7 + 6", res)
tl[4].removed = nil
res = GR._arrange(rec, s1, box)
ok(res == "built" and #gridOfBox(box).kids[2].kids == 7, "the tile back: 7 + 7 again")

-- new rows and gap (a second create with the same id): rebuilt now
rec.rows, rec.gap, rec.dirty = 3, 8, true
res = GR._arrange(rec, s1, box)
local g3 = gridOfBox(box)
ok(res == "built" and #g3.kids == 3 and #g3.kids[1].kids == 5 and #g3.kids[3].kids == 4 and g3.kids[2].Slot.pad.Top == 8, "rows 3, gap 8: 5 + 5 + 4", res)
rec.rows, rec.gap, rec.dirty = 2, 4, true
GR._arrange(rec, s1, box)

-- remove: every game child back in the game's order with its slot values, then the tiles
do
    local items = {}
    local gg = gridOfBox(box)
    for _, row in ipairs(gg.kids) do for _, c in ipairs(row.kids) do items[#items + 1] = c end end
    -- the grid's restore, as remove() runs it on the open screen
    G._poll = function() return s1 end
    X._gameBox = function() return box end
    rec.handle = setmetatable({}, {})
    GR.handleOf[rec.handle] = rec
    GR._recs[rec.id] = rec
    GR.remove(rec.handle)
    local names = {}
    for _, c in ipairs(box.kids) do names[#names + 1] = c.name end
    ok(table.concat(names, " ") == "EnemySlot_Button_C_0 EnemySlot_Button_C_1 EnemySlot_Button_C_2 EnemySlot_Button_C_3 EnemySlot_Button_C_4 EnemySlot_Button_C_5 EnemySlot_Button_C_6 EnemySlot_Button_C_7 EnemySlot_Button_C_8 BatSlot_Button1_C_0 Btn_b-leech Btn_b-infectedDog Btn_b-infectedPlayer Btn_b-monster",
        "remove: the cards in the game's order, then the tiles", table.concat(names, " "))
    ok(cs[3].Slot.pad and cs[3].Slot.pad.Left == 1 and cs[3].Slot.pad.Bottom == 4, "remove: a card's own slot values back")
    ok(gg.parent == nil, "remove: the grid taken out")
    ok(rec.removed and GR._recs.grid == nil and queued[#queued] == HOST .. "|" .. BOX, "remove: dropped, and an insert pass queued for the tiles' own places")
    GR.remove(rec.handle) -- idempotent
    ok(true, "remove: a second remove is a no-op")
end

-- a new open (another screen path): the game's order and slots read again
do
    local s2 = screen("/Engine/Transient.CreateServer_C_2")
    local b2 = W("HorizontalBox", BOX)
    cards(b2, 10)
    local r2 = { id = "grid2", host = HOST, container = BOX, rows = 2, gap = 4, slots = {}, screenPath = "old", orig = { "gone" }, gridRef = C.ref(W("VerticalBox", "old")) }
    ok(GR._arrange(r2, s2, b2) == "built" and r2.orig[1] == "EnemySlot_Button_C_0" and #r2.orig == 10, "new open: the game's order read again")
end

-- a build that fails partway (an AddChild into row 1 raises): the box back as the game made it, one WARN
do
    local s5 = screen("/Engine/Transient.CreateServer_C_5")
    local b5 = W("HorizontalBox", BOX)
    local c5 = cards(b5, 10)
    c5[2].Slot:SetPadding({ Left = 5, Top = 6, Right = 7, Bottom = 8 })
    c5[2].Slot:SetHorizontalAlignment(2)
    local r5 = { id = "gfail", host = HOST, container = BOX, rows = 2, gap = 4, slots = {} }
    local n0 = #warns
    failAdd = 4
    local res5 = GR._arrange(r5, s5, b5)
    failAdd = nil
    ok(res5 == "failed", "build fails partway: returns failed", res5)
    local names = {}
    for _, c in ipairs(b5.kids) do names[#names + 1] = c.name end
    ok(table.concat(names, " ") == "EnemySlot_Button_C_0 EnemySlot_Button_C_1 EnemySlot_Button_C_2 EnemySlot_Button_C_3 EnemySlot_Button_C_4 EnemySlot_Button_C_5 EnemySlot_Button_C_6 EnemySlot_Button_C_7 EnemySlot_Button_C_8 BatSlot_Button1_C_0 Btn_b-leech Btn_b-infectedDog Btn_b-infectedPlayer Btn_b-monster",
        "build fails partway: the cards back in the game's order, then the tiles", table.concat(names, " "))
    local p2 = c5[2].Slot.pad
    ok(p2 and p2.Left == 5 and p2.Top == 6 and p2.Right == 7 and p2.Bottom == 8 and c5[2].Slot.ha == 2, "build fails partway: a card's own slot values back")
    ok(#warns == n0 + 1 and warns[#warns]:find("building the grid in '" .. BOX .. "' failed", 1, true) ~= nil and warns[#warns]:find("fake AddChild failure", 1, true) ~= nil,
        "build fails partway: exactly one WARN naming the failure", warns[#warns])
    ok(r5.gridRef == nil, "build fails partway: no grid held")
end

-- fewer than 2 items: the box as it is, one WARN per container
for _, el in ipairs(tl) do el.removed = true end
do
    local s3 = screen("/Engine/Transient.CreateServer_C_3")
    local b3 = W("HorizontalBox", BOX)
    cards(b3, 1)
    local r3 = { id = "few", host = HOST, container = BOX, rows = 2, gap = 4, slots = {} }
    local n0 = #warns
    ok(GR._arrange(r3, s3, b3) == "few" and #b3.kids == 1 and b3.kids[1].cls == "BatSlot_Button1_C", "1 item: the box as it is")
    GR._arrange(r3, s3, b3)
    ok(#warns == n0 + 1 and warns[#warns]:find("holds 1 item(s); a grid needs 2 or more", 1, true) ~= nil, "1 item: one WARN, not repeated", warns[#warns])
end
-- a container of another class: left as it is, one WARN
do
    local s4 = screen("/Engine/Transient.CreateServer_C_4")
    local b4 = W("VerticalBox", "VB")
    cards(b4, 3)
    local r4 = { id = "cls", host = HOST, container = "VB", rows = 2, gap = 4, slots = {} }
    local n0 = #warns
    ok(GR._arrange(r4, s4, b4) == "class" and #b4.kids == 3, "a VerticalBox: left as it is")
    ok(#warns == n0 + 1 and warns[#warns]:find("is a VerticalBox, not a HorizontalBox", 1, true) ~= nil, "a VerticalBox: one WARN", warns[#warns])
end
-- the container missing on the open screen: one WARN naming it
do
    local m = GR._manager({ id = "gm", host = HOST, container = "Nowhere_1" })
    local n0 = #warns
    m.missing({ why = "no widget of that name is in the open screen" })
    m.missing({ why = "no widget of that name is in the open screen" })
    ok(#warns == n0 + 1 and warns[#warns] == "game grid 'gm': createServer's 'Nowhere_1' is missing (no widget of that name is in the open screen); nothing changes until an open that has it",
        "missing: one WARN naming the container", warns[#warns])
end

-- ---------------------------------------------------------------- CGS story 23: the items' dots (marker)
-- With marker every item sits in a core Overlay (GridMark_) with a 10-unit dot box (GridDot_, top-right, collapsed) over
-- it; setMarker shows a position's dot (core's T_Dot in the marker colour), the state is drawn at every pass and every
-- open; nothing is written on a game card; the dots shown on drawn items are the game tab bar's extra count; remove
-- unwraps the cards; setMarker / marker validate.
do
    local A = require("nucleus.ui.assets")
    local T = require("nucleus.ui.tabs")
    local theme = require("nucleus.ui.theme")
    local TEX = { ok = true, name = "T_Dot" }
    local texOn = true
    local getOrig = A.get
    A.get = function(k) if k == "mark:dot" then return texOn and TEX or nil, "uncached" end return getOrig(k) end
    local sm = screen("/Engine/Transient.CreateServer_C_M")
    local bm = W("HorizontalBox", BOX)
    local outer = W("Overlay", "Overlay_738") -- the tab's group entry above the box
    outer:AddChild(bm)
    local cm = cards(bm, 10)
    local tm = { tile("m-leech", sm), tile("m-dog", sm), tile("m-player", sm), tile("m-monster", sm) }
    local rm = { id = "mgrid", host = HOST, container = BOX, rows = 2, gap = 2, slots = {}, marker = true, marks = {} }
    rm.handle = setmetatable({}, {})
    GR.handleOf[rm.handle] = rm
    GR._recs[rm.id] = rm
    local res = GR._arrange(rm, sm, bm)
    ok(res == "built", "marker: built", res)
    local g = gridOfBox(bm)
    local function cell(pos)
        local row = g.kids[pos <= 7 and 1 or 2]
        return row.kids[pos <= 7 and pos or pos - 7]
    end
    local allMarks, dotsOk = true, true
    for pos = 1, 14 do
        local c = cell(pos)
        if not (c and c.cls == "Overlay" and tostring(c.name):find("GridMark_", 1, true)) then allMarks = false end
        local db = c and c.kids[2]
        if not (db and db.cls == "SizeBox" and db.wo == theme.marker.gridDot and db.ho == theme.marker.gridDot and db.vis == 1
            and db.Slot.ha == 3 and db.Slot.va == 1 and db.kids[1] and db.kids[1].cls == "Image" and db.kids[1].vis == 3) then dotsOk = false end
    end
    ok(allMarks, "marker: every item of the 2 x 7 in a marker overlay")
    ok(dotsOk, "marker: each overlay's second child a 10-unit dot box at the top-right, collapsed, its image hit-test invisible")
    ok(cell(1).kids[1] == cm[1] and cell(10).kids[1] == cm[10], "marker: a card is the overlay's first child (under the dot)")
    ok(cell(11).kids[1].cls == "SizeBox" and cell(11).kids[1].kids[1] == tm[1].w and cell(11).kids[1].wo == 128,
        "marker: a tile's frame (the card's size) is the overlay's first child")
    ok(theme.marker.gridDot == 10, "theme: a grid dot is 10 units")
    local touched = false
    for _, c in ipairs(cm) do if c.vis ~= nil or next(c.nav) or c.tex then touched = true end end
    ok(not touched, "marker: nothing written on a game card (visibility, navigation, brush)")
    ok(GR._isMark(cell(3)) and not GR._isMark(cm[3]), "isMark: core's overlay, not a card")

    -- setMarker / marker: position 2 (a card) and 11 (the first tile)
    GR.setMarker(rm.handle, 2, true)
    GR.setMarker(rm.handle, 11, true)
    local d2, d11 = cell(2).kids[2], cell(11).kids[2]
    ok(d2.vis == 3 and d2.kids[1].tex == TEX and d11.vis == 3 and cell(1).kids[2].vis == 1, "setMarker: positions 2 and 11 show their dot, the others not")
    local col = d2.kids[1].color
    ok(col and math.abs(col.R - theme.marker.color.r) < 1e-6 and math.abs(col.G - theme.marker.color.g) < 1e-6, "setMarker: the dot in the marker colour")
    ok(GR.marker(rm.handle, 2) == true and GR.marker(rm.handle, 11) == true and GR.marker(rm.handle, 3) == false, "marker: the state per position")
    local n2 = GR._countHost(HOST)
    ok(n2 == 2 and GR._countHost("otherHost") == 0, "count: 2 dots shown on drawn items of createServer", n2)
    cm[2].vis = 1
    local n1 = GR._countHost(HOST)
    ok(n1 == 1, "count: a card the game collapsed doesn't count", n1)
    cm[2].vis = nil
    outer.vis = 1
    ok(GR._countHost(HOST) == 0, "count: the grid in a collapsed ancestor (another tab's, the stash) counts nothing")
    outer.vis = nil
    local found = false
    for _, f in ipairs(T._extraCount) do if f == GR._countHost then found = true end end
    ok(found, "count: the grid's count is in the tabs' extra counts")

    -- a kept pass (a reopen of the same screen) draws the state again; a dot hidden by hand comes back
    d2.vis = 1
    for _ = 1, 3 do res = GR._arrange(rm, sm, bm) end
    ok(res == "kept" and gridOfBox(bm) == g and cell(2).kids[2].vis == 3, "kept pass: no rebuild, the dots drawn from the state", res)
    GR.setMarker(rm.handle, 2, false)
    ok(cell(2).kids[2].vis == 1 and GR.marker(rm.handle, 2) == false and GR._countHost(HOST) == 1, "setMarker false: the dot collapsed")
    GR.setMarker(rm.handle, 2, true)

    -- the texture not cached (inside a hook): collapsed and waiting; the next draw shows it
    texOn = false
    GR.setMarker(rm.handle, 5, true)
    ok(cell(5).kids[2].vis == 1 and rm.dotWait == true, "texture uncached: the dot waits (collapsed), the UI tick retries")
    texOn = true
    -- the UI tick's retry: inside a hook it waits; outside it redraws the waiting grid
    local inHookOrig = X._inHook
    local shown0 = GR.stats().dotsShown
    X._inHook = function() return true end
    gridDispatch()
    ok(cell(5).kids[2].vis == 1 and rm.dotWait == true, "UI tick inside a hook: the dot still waits")
    X._inHook = function() return false end
    gridDispatch()
    ok(cell(5).kids[2].vis == 3 and rm.dotWait == nil, "UI tick outside a hook: the waiting dot shows")
    ok(GR.stats().dotsShown > shown0, "stats: dotsShown counts the dots shown", GR.stats().dotsShown)
    -- a removed grid is skipped
    cell(5).kids[2].vis = 1
    rm.dotWait, rm.removed = true, true
    local marks0 = GR._S.marks
    gridDispatch()
    ok(GR._S.marks == marks0 and cell(5).kids[2].vis == 1, "UI tick: a removed grid is not redrawn")
    rm.dotWait, rm.removed = nil, nil
    X._inHook = inHookOrig
    GR._applyMarks(rm)
    ok(cell(5).kids[2].vis == 3 and rm.dotWait == nil, "texture cached: the waiting dot shows")
    GR.setMarker(rm.handle, 5, false)

    -- a new open (another screen): rebuilt in new overlays, the dots drawn from the state
    local sm2 = screen("/Engine/Transient.CreateServer_C_M2")
    local bm2 = W("HorizontalBox", BOX)
    local cm2 = cards(bm2, 10)
    res = GR._arrange(rm, sm2, bm2)
    g = gridOfBox(bm2)
    ok(res == "built" and cell(2).kids[1] == cm2[2] and cell(2).kids[2].vis == 3 and cell(11).kids[2].vis == 3 and cell(1).kids[2].vis == 1,
        "new open: the dots of positions 2 and 11 drawn again", res)
    -- the stash list sees the overlays and the frames in them
    local list = GR._manager(rm).stash(sm2)
    ok(type(list) == "table" and #list == 2 + 14 + 4, "manager.stash: the rows, the 14 overlays and the 4 frames", list and #list)

    -- marker off by a create again (dirty): rebuilt without overlays
    rm.marker, rm.marks, rm.dirty = false, {}, true
    res = GR._arrange(rm, sm2, bm2)
    g = gridOfBox(bm2)
    ok(res == "built" and g.kids[1].kids[1] == cm2[1] and g.kids[2].kids[4].cls == "SizeBox", "marker off: items straight in the rows again", res)
    rm.marker, rm.dirty = true, true
    res = GR._arrange(rm, sm2, bm2)
    g = gridOfBox(bm2)
    ok(res == "built" and GR._isMark(g.kids[1].kids[1]), "marker on again: wrapped again", res)

    -- remove: the cards back in the box in the game's order, no overlay left
    G._poll = function() return sm2 end
    X._gameBox = function() return bm2 end
    GR.remove(rm.handle)
    local names = {}
    for _, c in ipairs(bm2.kids) do names[#names + 1] = c.name end
    ok(table.concat(names, " ") == "EnemySlot_Button_C_0 EnemySlot_Button_C_1 EnemySlot_Button_C_2 EnemySlot_Button_C_3 EnemySlot_Button_C_4 EnemySlot_Button_C_5 EnemySlot_Button_C_6 EnemySlot_Button_C_7 EnemySlot_Button_C_8 BatSlot_Button1_C_0 Btn_m-leech Btn_m-dog Btn_m-player Btn_m-monster",
        "remove: the cards unwrapped in the game's order, then the tiles", table.concat(names, " "))
    ok(GR._countHost(HOST) == 0, "remove: nothing counts any more")
    G._poll = function() return nil end

    -- setMarker / marker validation
    local PS, PM = "nucleus.ui.game.grid.setMarker", "nucleus.ui.game.grid.marker"
    raises(function() GR.setMarker(rm.handle, 1, true) end, PS .. ": game grid 'mgrid' was removed", "setMarker: a removed grid")
    raises(function() GR.marker(rm.handle, 1) end, PM .. ": game grid 'mgrid' was removed", "marker: a removed grid")
    local rp = { id = "plain", host = HOST, container = "HB_9", rows = 2, gap = 4, slots = {}, marks = {} }
    rp.handle = setmetatable({}, {})
    GR.handleOf[rp.handle] = rp
    local rk = { id = "marked", host = HOST, container = "HB_8", rows = 2, gap = 4, slots = {}, marks = {}, marker = true }
    rk.handle = setmetatable({}, {})
    GR.handleOf[rk.handle] = rk
    raises(function() GR.setMarker(rp.handle, 1, true) end, PS .. ": game grid 'plain' was created without marker (create it with marker = true)", "setMarker: a grid without marker")
    raises(function() GR.marker(rp.handle, 1) end, PM .. ": game grid 'plain' was created without marker", "marker: a grid without marker")
    raises(function() GR.setMarker(rk.handle, 0, true) end, PS .. ": pos must be an integer 1 to 64, got 0", "setMarker: pos 0")
    raises(function() GR.setMarker(rk.handle, 65, true) end, PS .. ": pos must be an integer 1 to 64, got 65", "setMarker: pos 65")
    raises(function() GR.setMarker(rk.handle, 1.5, true) end, PS .. ": pos must be an integer 1 to 64, got 1.5", "setMarker: pos 1.5")
    raises(function() GR.setMarker(rk.handle, "1", true) end, PS .. ": pos must be an integer 1 to 64, got '1'", "setMarker: pos a string")
    raises(function() GR.setMarker(rk.handle, 1, "yes") end, PS .. ": on must be a boolean, got 'yes'", "setMarker: on not a boolean")
    raises(function() GR.setMarker(rk.handle, 1) end, PS .. ": expected 3 arguments (handle, pos, on), got 2", "setMarker: 2 arguments")
    raises(function() GR.setMarker({}, 1, true) end, PS .. ": not a game grid handle", "setMarker({})")
    raises(function() GR.setMarker(nil, 1, true) end, PS .. ": expected a game grid handle, got nil", "setMarker(nil)")
    raises(function() GR.marker(rk.handle, 0) end, PM .. ": pos must be an integer 1 to 64, got 0", "marker: pos 0")
    raises(function() GR.marker(rk.handle) end, PM .. ": expected 2 arguments (handle, pos), got 1", "marker: 1 argument")
    ok(next(rk.marks) == nil, "setMarker: the refused calls changed nothing")
    GR.setMarker(rk.handle, 64, true)
    ok(GR.marker(rk.handle, 64) == true, "setMarker: pos 64 kept with no grid on screen (drawn at the next open)")
    GR.handleOf[rp.handle], GR.handleOf[rk.handle] = nil, nil
    for _, el in ipairs(tm) do el.removed = true end
    A.get = getOrig
end

-- ---------------------------------------------------------------- create's validation
local P = "nucleus.ui.game.grid.create"
local function create(o) return function() return GR.create(o) end end
local function base(o)
    local t = { id = "g", host = HOST, container = BOX, rows = 2 }
    for k, v in pairs(o or {}) do t[k] = v end
    return t
end
raises(create(5), P .. ": expected a table { align, container, frame, gap, host, id, marker, rows }, got 5", "create(5)")
raises(function() GR.create(base(), 1) end, P .. ": expected 1 argument (a table), got 2", "create: two arguments")
raises(create(base({ bogus = 1 })), P .. ": unknown key 'bogus' (valid: align, container, frame, gap, host, id, marker, rows)", "create: an unknown key")
raises(create(base({ marker = "yes" })), P .. ": marker must be a boolean or nil, got 'yes'", "create: marker not a boolean (CGS story 23)")
raises(create(base({ marker = 1 })), P .. ": marker must be a boolean or nil, got 1", "create: marker a number (CGS story 23)")
raises(create(base({ id = 5 })), "nucleus.ui.game.grid.create: id must be a string, got 5", "create: id not a string")
raises(create(base({ host = "hud" })), P .. ": host must be a game screen (createServer, pauseMenu), got 'hud'", "create: host hud")
raises(create(base({ container = "bad name" })), P .. ": container must be a game widget's name", "create: a bad container name")
raises(create(base({ rows = 0 })), P .. ": rows must be an integer 1 to 8, got 0", "create: rows 0")
raises(create(base({ rows = 9 })), P .. ": rows must be an integer 1 to 8, got 9", "create: rows 9")
raises(create(base({ rows = 1.5 })), P .. ": rows must be an integer 1 to 8, got 1.5", "create: rows 1.5")
raises(create(base({ rows = "2" })), P .. ": rows must be an integer 1 to 8, got '2'", "create: rows a string")
raises(create({ id = "g", host = HOST, container = BOX }), P .. ": rows must be an integer 1 to 8, got nil", "create: rows missing")
raises(create(base({ gap = -1 })), P .. ": gap must be a number 0 to 32 (canvas units) or nil, got -1", "create: gap -1")
raises(create(base({ gap = 33 })), P .. ": gap must be a number 0 to 32 (canvas units) or nil, got 33", "create: gap 33")
raises(create(base({ gap = 0 / 0 })), P .. ": gap must be a number 0 to 32 (canvas units) or nil, got NaN", "create: gap NaN")
-- UI design system story 5: align and frame
raises(create(base({ align = "middle" })), P .. ": align must be 'left', 'center' or nil, got 'middle'", "create: align not a known name")
raises(create(base({ align = 2 })), P .. ": align must be 'left', 'center' or nil, got 2", "create: align a number")
raises(create(base({ frame = "yes" })), P .. ": frame must be a boolean or nil, got 'yes'", "create: frame not a boolean")
raises(create(base({ frame = {} })), P .. ": frame must be a boolean or nil, got table", "create: frame a table")
ok(GR._validAlign(nil, P) == "left" and GR._validAlign("center", P) == "center" and GR._validAlign("left", P) == "left", "align: nil is left (today's)")
TEMPLATE.loaded = true
TEMPLATE["/Game/Graphics/MainMenu/CreateServer.CreateServer_C:WidgetTree.VerticalBox_202"] = "VerticalBox"
TEMPLATE["/Game/Graphics/MainMenu/CreateServer.CreateServer_C:WidgetTree.ENEMYSLOTBOX"] = "HorizontalBox"
raises(create(base({ container = "VerticalBox_202" })), P .. ": container 'VerticalBox_202' is a VerticalBox, not a HorizontalBox", "create: a non-HorizontalBox container")
raises(create(base({ container = "Nowhere_1" })), P .. ": container 'Nowhere_1' is not a widget of the createServer screen", "create: a container the screen doesn't have")
ok(next(GR._recs) == nil, "create: nothing registered after the refused creates")
-- a valid create, a replace with the same id, another id on the same container
local h = GR.create(base({ gap = 6 }))
ok(GR._recs.g and GR._recs.g.rows == 2 and GR._recs.g.gap == 6 and X._boxManagers[HOST .. "|" .. BOX] ~= nil, "create: registered as the box's manager")
ok(queued[#queued] == HOST .. "|" .. BOX, "create: an insert pass queued (an open screen gets the grid on the next tick)")
ok(GR._recs.g.align == "left" and GR._recs.g.cardFrame == false, "create: align left and no frame by default (story 5)")
local h2 = GR.create(base({ rows = 3, align = "center", frame = true }))
ok(GR._recs.g.align == "center" and GR._recs.g.cardFrame == true, "create again with align center and frame (story 5)")
ok(h2 == h and GR._recs.g.rows == 3 and GR._recs.g.gap == 4 and GR._recs.g.dirty == true, "create again, same id: the same handle, new rows and gap, rebuilt")
-- story 14: the default gap (gap = nil) is the host screen's theme gridGap (polar-night 3, nightmare 4)
do
    local prevHT = C.hostThemes[HOST]
    C.hostThemes[HOST] = { forced = "polar-night" }
    GR.create(base())
    ok(GR._recs.g.gap == 3, "create: gap nil on a polar-night host is the polar-night gridGap (3)", GR._recs.g.gap)
    C.hostThemes[HOST] = { forced = "nightmare" }
    GR.create(base())
    ok(GR._recs.g.gap == 4, "create: gap nil on a nightmare host is the nightmare gridGap (4)", GR._recs.g.gap)
    C.hostThemes[HOST] = prevHT
end
raises(create(base({ id = "other" })), P .. ": createServer's 'ENEMYSLOTBOX' already has game grid 'g' (one per container)", "create: another id on the same container")
G._poll = function() return nil end
TEMPLATE["/Game/Graphics/MainMenu/CreateServer.CreateServer_C:WidgetTree.HB_2"] = "HorizontalBox"
local h3 = GR.create(base({ container = "HB_2" }))
ok(h3 == h and GR._recs.g.container == "HB_2" and X._boxManagers[HOST .. "|" .. BOX] == nil, "create, same id on another container: the first grid replaced")
raises(function() GR.create(base({ id = "t", container = "VerticalBox_202", rows = 2 })) end, "is a VerticalBox", "create: a tab bar's VerticalBox")
X._setBoxManager(HOST, "ENEMYSLOTBOX", { stash = function() end, arrange = function() end })
raises(create(base({ id = "u" })), P .. ": createServer's 'ENEMYSLOTBOX' is already managed by a game tab bar", "create: a box a tab bar manages")
X._setBoxManager(HOST, "ENEMYSLOTBOX", nil)
GR.remove(h3)
ok(X._boxManagers[HOST .. "|HB_2"] == nil, "remove: the manager unregistered")

-- remove's validation
raises(function() GR.remove({}) end, "nucleus.ui.game.grid.remove: not a game grid handle", "remove({})")
raises(function() GR.remove(nil) end, "nucleus.ui.game.grid.remove: expected a game grid handle, got nil", "remove(nil)")
raises(function() GR.remove(h3, 1) end, "nucleus.ui.game.grid.remove: expected 1 argument (handle), got 2", "remove(h, 1)")

-- UI design system story 5: frame = true over a first card with no frame brush: no frame, one WARN per container
do
    local rec = { id = "gf", host = HOST, container = BOX }
    local brush = {}
    local items = { { el = true, w = {} }, { name = "EnemySlot_Button_C_1", w = { Button_48 = { WidgetStyle = { Normal = brush } } } } }
    ok(GR._cardBrushOf(rec, items) == brush, "frame: the first game child's Button_48 Normal brush")
    local n0 = #warns
    local bare = { { name = "EnemySlot_Button_C_1", w = {} } }
    ok(GR._cardBrushOf(rec, bare) == nil, "frame: a first card without Button_48 gives no brush (the elements unframed)")
    ok(#warns == n0 + 1 and warns[#warns]:find("has no card frame (Button_48's brush)", 1, true) ~= nil, "frame: one WARN naming the missing brush", warns[#warns])
    ok(GR._cardBrushOf(rec, bare) == nil and #warns == n0 + 1, "frame: the WARN once per container")
end

print(string.format("game_grid_test: %d passed, %d failed", pass, failN))
if failN > 0 then os.exit(1) end
