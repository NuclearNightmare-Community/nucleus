-- Unit tests for UI design system story 13 (CAP-9): the general restyler (ui/game/restyle.lua). No engine: the pure
-- classifiers with bad input, a fake window (worn borders, images, a strip button, AlumniSans texts) styled and restored,
-- the keep list, /Game/Mods/ and WidgetComponent exclusions, host-table screens, the theme live both ways, a gone widget,
-- a late child, the cap, and a button without an archetype.
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/game_restyle_test.lua  (here: MiKTeX's texlua)
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.41.0", floor = "0.1.0" } end
table.insert(package.searchers, 2, function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local f = io.open(path, "r")
    if not f then return "\n\tno file " .. path end
    f:close()
    return assert(loadfile(path)), path
end)
local notifyCb
function NotifyOnNewObject(cls, cb) notifyCb = cb end
function RegisterHook() return 1, 1 end
function RegisterLoadMapPostHook() end
local FONTS = {}
local OBJ = {}
local helpers = { ok = true, GetAsset = function(_, spec)
    local n = spec.AssetName
    FONTS[n] = FONTS[n] or { ok = true, name = n, GetFName = function(self) return { ToString = function() return self.name end } end }
    FONTS[n].GetCDO = function() return StaticFindObject(spec.PackageName .. ".Default__" .. n) end
    return FONTS[n]
end }
function StaticFindObject(path)
    if path == "/Script/AssetRegistry.Default__AssetRegistryHelpers" then return helpers end
    return OBJ[path] or { ok = false }
end
local ALL = {}
function FindAllOf() return ALL end
function LoopInGameThreadWithDelay() return 1 end
function FName(s) return s end
local shared = {}
ModRef = { GetSharedVariable = function(_, k) return shared[k] end, SetSharedVariable = function(_, k, v) shared[k] = v end }

local C = require("nucleus.ui.common")
local TH = require("nucleus.ui.theme")
local GL = require("nucleus.ui.game.look")
local RS = require("nucleus.ui.game.restyle")
C.valid = function(o) return type(o) == "table" and o.ok == true end
C.alive = function(o) return C.valid(o) and not o.dead end
C.bound, C.mod, C.modTag = true, "Test", "Test"
local warns = {}
C.log = { warn = function(f, ...) warns[#warns + 1] = string.format(f, ...) end, info = function() end, debug = function() end }
C.ref = function(o) return o end
C.deref = function(r) if type(r) == "table" and r.ok then return r end return nil end
C.free = function() end

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function setting(v) shared[C.THEME_KEY] = v end
local NT = TH.themes["polar-night"]

-- ---------------------------------------------------------------- pure classifiers
ok(RS._isWorn("/Game/M/M_NN_WornPanel.M_NN_WornPanel") and RS._isWorn("/Game/M/M_NN_WornStrip_Inst.X") and not RS._isWorn("/Game/T/Some_Texture.X"), "isWorn: the worn materials only")
ok(RS._isWorn(nil) == false and RS._isWorn(5) == false and RS._isWorn({}) == false, "isWorn: bad input is false")
ok(RS._isKept("/Game/Mods/Waypoints/ModActor.ModActor_C") and RS._isKept("/Game/Graphics/Journal/MapWidget.MapWidget_C"), "isKept: /Game/Mods/ and the Journal")
ok(RS._isKept("/Game/Graphics/Interact/SnowcatFuel.SnowcatFuel_C") and RS._isKept("/Game/Graphics/Fade.X", "FadeIn_C") and RS._isKept("/Game/X/Y.Y", "WBP_Nameplate_C"), "isKept: the keep list (by short class too)")
ok(RS._isKept("/Game/Graphics/MainMenu/CreateServer.CreateServer_C") and RS._isKept(C.HUD_CLASS) and RS._isKept(C.MENU_CLASS), "isKept: host-table screens")
ok(not RS._isKept("/Game/Graphics/Clothing/UI_Emote_Menu.UI_Emote_Menu_C"), "isKept: the emotes page is not kept")
ok(RS._isKept("/Game/Graphics/MainMenu/EnemySelect/EnemySlot_Button.EnemySlot_Button_C") and RS._isKept("/Game/Graphics/MainMenu/EnemySelect/BatSlot_Button1.BatSlot_Button1_C"), "isKept: the create-world enemy cards (story 36)")
ok(RS._isKept(nil) and RS._isKept(5) and RS._isKept("") and RS._isKept({}), "isKept: bad input is kept (the safe answer)")
ok(RS._roleFor(40, NT.type) == "windowTitle" and RS._roleFor(22, NT.type) == "rowTitle" and RS._roleFor(16, NT.type) == "meta" and RS._roleFor(28, NT.type) == "rowTitle", "roleFor: the nearest size, the first on a tie")
ok(RS._roleFor("22", NT.type) == nil and RS._roleFor(nil, NT.type) == nil and RS._roleFor(-4, NT.type) == nil and RS._roleFor(0 / 0, NT.type) == nil
    and RS._roleFor(22, nil) == nil and RS._roleFor(22, {}) == nil, "roleFor: bad input is nil")
ok(RS._imageKind(200, 6) == "rule" and RS._imageKind(6, 300) == "rule" and RS._imageKind(7, 300) == "panel" and RS._imageKind(nil, 5) == "panel" and RS._imageKind("a", {}) == "panel", "imageKind: 6 or less is a rule")
ok(RS._notice(nil) == false and RS._notice(5) == false and RS._notice("") == false and RS._notice("/x/Default__Y") == false, "notice: bad input refused")
ok(RS._process(nil, NT) == false and RS._process(5, NT) == false and RS._process("/x", nil) == false and RS._process("/nowhere", NT) == false, "process: bad input and a missing widget refused")
RS._reset()

-- ---------------------------------------------------------------- fakes
local seqW = 0
local function W(name, cls, kids, extra)
    seqW = seqW + 1
    local w = { ok = true, name = name, cls = cls, kids = kids or {}, calls = 0 }
    local path = "/Engine/Transient.T_" .. seqW .. "." .. name
    OBJ[path] = w
    w.GetFullName = function() return cls .. " " .. path end
    w.GetFName = function(self) return { ToString = function() return self.name end } end
    w.GetClass = function(self) return { GetFName = function() return { ToString = function() return self.cls end } end, GetFullName = function() return "Class " .. (self.classPath or "/Game/Foo/Bar.Bar_C") end } end
    w.GetChildrenCount = function(self) return #self.kids end
    w.GetChildAt = function(self, i) return self.kids[i + 1] end
    w.IsValid = function() return true end
    for k, v in pairs(extra or {}) do w[k] = v end
    return w
end
local function mat(name) return W(name, "MaterialInstanceConstant") end
local function BORDER(name, material)
    local b = W(name, "Border")
    b.res = material
    b.Background = { ResourceObject = material }
    b.BrushColor = { R = 1, G = 1, B = 1, A = 1 }
    b.SetBrushFromMaterial = function(self, m) self.res = m self.Background = { ResourceObject = m } end
    b.SetBrushColor = function(self, c) self.BrushColor = c end
    return b
end
local function IMG(name, material, size)
    local i = W(name, "Image")
    i.ColorAndOpacity = { R = 1, G = 1, B = 1, A = 1 }
    i.Brush = { ResourceObject = material, ImageSize = { X = size[1], Y = size[2] } }
    i.SetColorAndOpacity = function(self, c) self.ColorAndOpacity = c end
    i.SetBrushResourceObject = function(self, o) self.Brush.ResourceObject = o end
    return i
end
local function BTN(name, material)
    local b = W(name, "Button")
    b.WidgetStyle = { Normal = { ResourceObject = material } }
    return b
end
local function TB(name, face, size, col)
    local t = W(name, "TextBlock")
    t.Font = { Size = size, LetterSpacing = 0, FontObject = { GetFName = function() return { ToString = function() return face .. "_Font" end } end } }
    t.ColorAndOpacity = { SpecifiedColor = { R = col, G = col, B = col, A = 1 } }
    t.SetColorAndOpacity = function(self, c) self.ColorAndOpacity = c end
    t.SetFont = function() error("the font must never be set") end
    return t
end
-- core's button class default object
local BCDO = { ok = true, flats = {} }
function BCDO.StyleFlat(_, btn, ...) btn.flat = { ... } BCDO.flats[#BCDO.flats + 1] = btn.name end
function BCDO.CopyButtonStyle(_, from, to) to.copiedFrom = from to.flat = nil end
OBJ[C.BUTTON_PKG .. ".Default__" .. C.BUTTON_SHORT] = BCDO

local nWindow = 0
-- a user widget: a worn-panel border, a flat image art, a worn strip rule, a strip button with a label, texts
local function window(class, opts)
    opts = opts or {}
    nWindow = nWindow + 1
    local panelM, stripM, artM = mat("M_NN_WornPanel_" .. nWindow), mat("M_NN_WornStrip_" .. nWindow), mat("M_Art_" .. nWindow)
    local label = TB("Label", "AlumniSans-Medium", 22, 0.8)
    local btn = BTN("Button_0", stripM)
    btn.kids = { label }
    local parts = {
        border = BORDER("Border_0", panelM), art = BORDER("Border_Art", artM), rule = IMG("Image_Rule", stripM, { 400, 4 }),
        fill = IMG("Image_Fill", panelM, { 400, 300 }), artImg = IMG("Image_Art", artM, { 64, 64 }), btn = btn, label = label,
        title = TB("Title", "AlumniSans-ExtraBold", 40, 0.9), body = TB("Body", "AlumniSans-Medium", 16, 0.7), legacy = TB("Legacy", "ARIAL", 16, 0.5),
        panelM = panelM, stripM = stripM, artM = artM,
    }
    local kids = { parts.border, parts.art, parts.rule, parts.fill, parts.artImg, btn, parts.title, parts.body, parts.legacy }
    if opts.empty then kids = { TB("Hud1", "AlumniSans-Medium", 22, 0.8) } end
    local root = W("Root", "CanvasPanel", kids)
    local classPath = class or ("/Game/Graphics/Clothing/UI_Emote_Menu.UI_Emote_Menu_C")
    local w = W("UI_Window_" .. nWindow, (classPath:match("([^%.]+)$")), {}, { WidgetTree = { ok = true, RootWidget = root }, classPath = classPath })
    -- the archetype of the strip button (the class's untouched template)
    if not opts.noArch then OBJ[classPath .. ":WidgetTree.Button_0"] = W("Button_0_arch", "Button") end
    return w, parts, root
end
local function isFlat(c, col) return c and math.abs(c.R - col.r) < 1e-6 and math.abs(c.G - col.g) < 1e-6 and math.abs(c.B - col.b) < 1e-6 end

-- ---------------------------------------------------------------- the emotes page under Nucleus
setting("polar-night")
RS._reset()
local started = RS.start()
ok(started == true and type(notifyCb) == "function", "start: notices every user widget")
local w1, p1 = window()
notifyCb(w1)
ok(RS._S.known[C.pathOf(w1)] == true, "noticed: the path is kept")
RS.tick()
ok(p1.border.res == nil and isFlat(p1.border.BrushColor, NT.gameScreen.panel), "polar-night: a worn border flat in the panel colour")
ok(p1.art.res == p1.artM and p1.art.BrushColor.R == 1, "polar-night: a border with another material is left (art)")
ok(p1.rule.Brush.ResourceObject == nil and isFlat(p1.rule.ColorAndOpacity, NT.gameScreen.rule), "polar-night: a thin worn image is a rule")
ok(p1.fill.Brush.ResourceObject == nil and isFlat(p1.fill.ColorAndOpacity, NT.gameScreen.panel), "polar-night: a big worn image is a panel fill")
ok(p1.artImg.Brush.ResourceObject == p1.artM and p1.artImg.ColorAndOpacity.R == 1, "polar-night: an art image is left")
ok(p1.btn.flat ~= nil and #p1.btn.flat == 53, "polar-night: a strip button in core's button style (StyleFlat's 53 arguments)", p1.btn.flat and #p1.btn.flat)
local function textRole(size) return NT.type[RS._roleFor(size, NT.type)].color end
ok(isFlat(p1.title.ColorAndOpacity.SpecifiedColor, textRole(40)) and isFlat(p1.body.ColorAndOpacity.SpecifiedColor, textRole(16)) and isFlat(p1.label.ColorAndOpacity.SpecifiedColor, textRole(22)), "polar-night: AlumniSans text in its role's colour")
ok(p1.title.Font.Size == 40 and p1.legacy.ColorAndOpacity.SpecifiedColor.R == 0.5, "polar-night: size untouched; a non-AlumniSans font keeps its colour")

-- Auto: everything back
setting("auto")
RS.tick()
ok(p1.border.res == p1.panelM and p1.border.BrushColor.R == 1 and p1.border.BrushColor.A == 1, "auto: the border's material and colour back")
ok(p1.rule.Brush.ResourceObject == p1.stripM and p1.rule.ColorAndOpacity.R == 1 and p1.fill.Brush.ResourceObject == p1.panelM, "auto: the images' materials back")
ok(p1.btn.copiedFrom ~= nil and p1.btn.flat == nil, "auto: the button's style copied back from its archetype")
ok(p1.title.ColorAndOpacity.SpecifiedColor.R == 0.9 and p1.body.ColorAndOpacity.SpecifiedColor.R == 0.7 and p1.label.ColorAndOpacity.SpecifiedColor.R == 0.8, "auto: the text colours back")
-- back to Nucleus: seeded again from FindAllOf, styled again
ALL = { w1 }
setting("polar-night")
RS.tick()
ok(p1.border.res == nil and p1.btn.flat ~= nil, "polar-night again: seeded and restyled live")
-- Nightmare: nothing walked, everything back
setting("nightmare")
RS.tick()
ok(p1.border.res == p1.panelM and p1.title.ColorAndOpacity.SpecifiedColor.R == 0.9, "nightmare: restored")
-- a new window under Nightmare is not touched
local wN, pN = window()
notifyCb(wN)
RS.tick()
ok(pN.border.res == pN.panelM and pN.btn.flat == nil, "nightmare: a new window is left alone")
setting("polar-night")
RS.tick()
ok(pN.border.res == nil, "polar-night: that window is styled once the theme turns")
RS.stop()
ok(pN.border.res == pN.panelM and p1.border.res == p1.panelM, "stop: every window back at unload")

-- ---------------------------------------------------------------- exclusions
RS._reset() ALL = {} setting("polar-night")
RS.start()
local kept = {}
for _, cp in ipairs({ "/Game/Mods/Waypoints/ModActor.ModActor_C", "/Game/Graphics/Journal/MapWidget.MapWidget_C", "/Game/Graphics/Interact/SnowcatFuel.SnowcatFuel_C",
    "/Game/Graphics/MainMenu/CreateServer.CreateServer_C", "/Game/Graphics/Fade/FadeIn.FadeIn_C" }) do
    local w, p = window(cp)
    kept[#kept + 1] = p
    notifyCb(w)
end
local wc, pc = window("/Game/Graphics/Clothing/UI_ClothingMenu.UI_ClothingMenu_C")
wc.GetOuter = function() return W("WidgetComponent_0", "WidgetComponent") end
kept[#kept + 1] = pc
notifyCb(wc)
for _ = 1, 3 do RS.tick() end
local touched = false
for _, p in ipairs(kept) do if p.border.res == nil or p.btn.flat ~= nil or p.title.ColorAndOpacity.SpecifiedColor.R ~= 0.9 then touched = true end end
ok(not touched, "keep: mods, the Journal, the keep list, host-table screens and a WidgetComponent's widget are untouched")
-- not a window: no worn element
local we, pe = window("/Game/Graphics/Inventory/Toast.Toast_C", { empty = true })
notifyCb(we)
RS.tick()
ok(RS._S.styled[C.pathOf(we)] == nil and RS._S.known[C.pathOf(we)] == nil, "no worn element: not a window, dropped from the list")
RS.stop()

-- ---------------------------------------------------------------- a gone widget, a late child, no archetype, the cap, a fault
RS._reset() ALL = {} setting("polar-night")
RS.start()
local wg, pg = window()
notifyCb(wg)
wg.dead = true
RS.tick()
ok(pg.border.res == pg.panelM and pg.btn.flat == nil, "gone widget: nothing set")
-- late child
local wl, pl, rootL = window()
notifyCb(wl)
RS.tick()
local late = BORDER("Border_Late", pl.panelM)
rootL.kids[#rootL.kids + 1] = late
for _ = 1, 12 do RS.tick() end
ok(late.res == nil and isFlat(late.BrushColor, NT.gameScreen.panel), "late child: found by the walk about once a second and styled")
-- restore with a widget gone: skipped, no raise
wl.dead = true
late.dead = true
setting("auto")
local okR = pcall(RS.tick)
ok(okR and late.res == nil, "restore of a gone window: skipped, no raise")
-- no archetype
RS._reset() ALL = {} setting("polar-night") RS.start()
warns = {}
C.forgetWarning("game restyle archetype /Game/Graphics/Clothing/UI_Emote_Menu.UI_Emote_Menu_C|Button_0")
local wa, pa = window(nil, { noArch = true })
OBJ["/Game/Graphics/Clothing/UI_Emote_Menu.UI_Emote_Menu_C:WidgetTree.Button_0"] = nil
notifyCb(wa)
RS.tick() RS.tick()
local archWarns = 0
for _, m in ipairs(warns) do if m:find("has no archetype", 1, true) then archWarns = archWarns + 1 end end
ok(pa.btn.flat == nil and archWarns == 1 and pa.border.res == nil, "no archetype: the button unstyled with one WARN, the rest styled", table.concat(warns, " | "))
RS.stop()
-- a fault in a set: restored what was recorded, never raises
RS._reset() ALL = {} setting("polar-night") RS.start()
warns = {}
local wf, pf = window()
pf.border.SetBrushColor = function() error("boom") end
notifyCb(wf)
local okF = pcall(RS.tick)
ok(okF and pf.rule.Brush.ResourceObject == nil, "a fault in one set: the tick doesn't raise, the rest styled")
RS.stop()
-- the cap: oldest unstyled dropped first
RS._reset() ALL = {} setting("auto") RS.start()
for i = 1, 4200 do RS._notice("/Engine/Transient.Cap_" .. i) end
ok(#RS._S.order == 4096 and RS._S.known["/Engine/Transient.Cap_4200"] and not RS._S.known["/Engine/Transient.Cap_1"], "cap: 4096 paths, the oldest dropped")
-- a styled one is restored before it is dropped
RS._reset() ALL = {} setting("polar-night") RS.start()
local wk, pk = window()
notifyCb(wk)
RS.tick()
ok(pk.border.res == nil, "cap setup: a styled window")
for i = 1, 4200 do RS._notice("/Engine/Transient.Cap2_" .. i) end
ok(RS._S.styled[C.pathOf(wk)] ~= nil and pk.border.res == nil, "cap: unstyled paths go first, the styled window stays")
RS.stop()
RS._reset()

-- ---------------------------------------------------------------- review patches (story 13)
-- an Image with an unset size (0 x 0) is a panel, not a rule
ok(RS._imageKind(0, 0) == "panel" and RS._imageKind(-1, 4) == "panel" and RS._imageKind(0, 300) == "panel", "imageKind: an unset or negative size is a panel")
-- under Auto nothing drains the queue, so nothing is queued; a switch to polar-night seeds the live widgets again
RS._reset() ALL = {} setting("auto") RS.start()
local wq, pq = window()
ALL[1] = wq
for i = 1, 40 do RS._notice("/Engine/Transient.Q_" .. i) end
RS.tick()
ok(#RS._S.queue == 0, "auto: nothing is queued", #RS._S.queue)
setting("polar-night")
for _ = 1, 15 do RS.tick() end -- four paths a tick
ok(pq.border.res == nil, "switch to polar-night: the live widget is seeded and styled")
-- the wiring in look.lua: core's tick, the restore at stopCore
RS._reset() ALL = {} setting("polar-night")
local startedOk = GL.startCore({ log = C.log, ref = C.ref, deref = C.deref, free = C.free, micros = function() return 0 end })
local wc, pc = window()
RS._notice(C.pathOf(wc)) -- (startCore's host screens replaced notifyCb)
GL._coreTick()
ok(startedOk and pc.border.res == nil, "core's tick runs the restyler")
local nBack = GL.stopCore()
ok(pc.border.res == pc.panelM and (tonumber(nBack) or 0) > 0, "stopCore: the window back, its properties counted", nBack)
-- a border whose material is gone stays flat with one WARN; the other recorded properties still come back
RS._reset() ALL = {} setting("polar-night") RS.start()
local wg, pg = window()
notifyCb(wg)
RS.tick()
OBJ[C.pathOf(pg.panelM)] = nil
warns = {}
setting("auto")
RS.tick()
ok(pg.rule.Brush.ResourceObject == pg.stripM and pg.border.res == nil and #warns >= 1, "restore: a missing material warns, the other pieces are back", table.concat(warns, " | "))
RS.stop()
-- a window with a UI_Button_Master_C found by class (story 11's rule): a foreign style class is skipped with one WARN
RS._reset() ALL = {} setting("polar-night") RS.start()
local wm, pm, rootM = window()
local master = W("UI_Button_Master_C_1", "UI_Button_Master_C", {}, { Style = { GetFName = function() return { ToString = function() return "Some_Foreign_Style_C" end } end, ok = true }, HasFocusedDescendants = function() return false end })
rootM.kids[#rootM.kids + 1] = master
notifyCb(wm)
local okM = pcall(RS.tick)
ok(okM and pm.border.res == nil, "a master button of a foreign style: the tick goes on, the rest is styled")
local fw = 0
for _, m in ipairs(warns) do if m:find("Some_Foreign_Style_C", 1, true) then fw = fw + 1 end end
ok(fw == 1, "a master button of a foreign style: one WARN", table.concat(warns, " | "))
RS.stop()
RS._reset()

-- ---------------------------------------------------------------- story 35: the player's path (a saved theme at launch)
-- The title menu's classes bring hundreds of template objects (a class's WidgetTree archetypes, under /Game/) the engine
-- loads with them; none is a window anyone sees. They are refused, so they can't push the menu's live pages out of the list.
ok(RS._notice("/Game/Graphics/Clothing/UI_Emote_Menu.UI_Emote_Menu_C:WidgetTree.MultipleSelectBox") == false
    and RS._notice("/Game/Graphics/MainMenu/MainMenu.MainMenu_C:WidgetTree.UI_Emote_Menu") == false, "story 35 notice: a class's archetype object (under /Game/) is refused")
RS._reset() ALL = {} setting("polar-night") RS.start()
local nBefore = RS._S.noticed
RS._notice("/Game/Graphics/MainMenu/ClothingMenuNew.ClothingMenuNew_C:WidgetTree.WB_ColorWheel_Example_3")
ok(RS._S.noticed == nBefore and #RS._S.order == 0 and #RS._S.queue == 0, "story 35 notice: a refused archetype is not recorded or queued")
RS.stop() RS._reset()
-- the menu's page is made first, then a flood of widgets (the colour wheels and the templates) before the theme's first
-- tick; every flood path is a live-looking one here (the worst case: 800 of them), and the page still takes the theme
RS._reset() ALL = {} setting("auto") RS.start()
local wp, pp = window()
notifyCb(wp)
for i = 1, 800 do RS._notice("/Engine/Transient.Flood_" .. i) end
for i = 1, 400 do RS._notice("/Game/Graphics/MainMenu/Tmpl.Tmpl_C:WidgetTree.Flood_" .. i) end
ok(RS._S.known[C.pathOf(wp)] == true, "story 35 flood: the page made first is still on the list after 1200 more paths")
setting("polar-night") -- the saved setting arrives after the menu is built
for _ = 1, 30 do RS.tick() end
ok(pp.border.res == nil and isFlat(pp.border.BrushColor, NT.gameScreen.panel) and pp.btn.flat ~= nil, "story 35 flood: the page takes the theme within 30 ticks")
-- the tick works at least four paths and goes on within a time budget (5 ms): with a clock that moves 1 ms per read the
-- first tick handles a few, and the whole backlog is gone after a few ticks; a real clock (about no time) takes all
RS.stop() RS._reset() ALL = {} setting("polar-night") RS.start()
RS.tick()
for i = 1, 120 do RS._notice("/Engine/Transient.Back_" .. i) end
local realClock, nowT = os.clock, 0
os.clock = function() nowT = nowT + 0.001 return nowT end
RS.tick()
local left1 = #RS._S.queue
os.clock = realClock
ok(left1 < 120 and left1 >= 120 - 12 and 120 - left1 >= 4, "story 35 backlog: a slow tick handles at least four paths and stops at its time budget", 120 - left1)
RS.tick()
ok(#RS._S.queue == 0, "story 35 backlog: a fast tick works the whole backlog off", #RS._S.queue)
RS.stop()
-- release 15 polish story 2: a window made while a backlog is pending goes in front of it (the Public dialog of Create World),
-- a flood made in one tick stays first come, first served after its first few paths
RS.stop() RS._reset() ALL = {} setting("polar-night") RS.start()
RS.tick()
for i = 1, 120 do RS._notice("/Engine/Transient.Flood2_" .. i) end
ok(RS._S.queue[9] == "/Engine/Transient.Flood2_9" and RS._S.queue[#RS._S.queue] == "/Engine/Transient.Flood2_120", "story 2: a flood in one tick keeps its order after the first eight (queue 9 and last)")
nowT = 0
os.clock = function() nowT = nowT + 0.001 return nowT end
RS.tick()
os.clock = realClock
ok(#RS._S.queue > 50, "story 2: a slow tick leaves most of the backlog queued", #RS._S.queue)
RS._notice("/Engine/Transient.PublicDialog_1")
ok(RS._S.queue[1] == "/Engine/Transient.PublicDialog_1", "story 2: a window noticed on a later tick is first in the queue")
RS.stop()
-- a class whose instances are not windows (no worn piece) three times is skipped unseen: its fourth instance is not even
-- walked, and the seed doesn't keep its widgets
RS._reset() ALL = {} setting("polar-night") RS.start()
local emptyCls = "/Game/Graphics/Notice/W_Notice.W_Notice_C"
local ws = {}
for i = 1, 5 do ws[i] = window(emptyCls, { empty = true }) end
for i = 1, 3 do notifyCb(ws[i]) end
RS.tick()
ok(RS._S.skip[emptyCls] == true, "story 35 class skip: the class is skipped after three instances with no worn piece")
local walked = 0
local rootEmpty = ws[4].WidgetTree.RootWidget
local oldCount = rootEmpty.GetChildrenCount
rootEmpty.GetChildrenCount = function(self) walked = walked + 1 return oldCount(self) end
notifyCb(ws[4])
RS.tick()
ok(walked == 0 and RS._S.known[C.pathOf(ws[4])] == nil, "story 35 class skip: a fourth instance is dropped unwalked", walked)
ALL = { ws[5] }
local before = #RS._S.order
setting("auto") RS.tick() setting("polar-night") RS.tick()
ok(RS._S.known[C.pathOf(ws[5])] == nil, "story 35 class skip: the seed leaves a skipped class's widget out")
-- a window of another class is still handled
local wOk, pOk = window()
notifyCb(wOk)
RS.tick()
ok(pOk.border.res == nil, "story 35 class skip: another class is styled as before")
RS.stop()
RS._reset()

-- ---------------------------------------------------------------- design language ticket 46: check boxes
function BCDO.StyleCheckBox(_, box, off, on, ...) box.styled = { off = off, on = on, c = { ... } } end
function BCDO.CopyCheckBoxStyle(_, from, to) to.copiedFrom = from to.styled = nil end
local function checkWindow(opts)
    local w, p, root = window(nil, opts)
    p.check = W("CheckBox_0", "CheckBox")
    root.kids[#root.kids + 1] = p.check
    local arch = W("CheckBox_0_arch", "CheckBox")
    OBJ["/Game/Graphics/Clothing/UI_Emote_Menu.UI_Emote_Menu_C:WidgetTree.CheckBox_0"] = arch
    return w, p, arch
end
RS._reset() ALL = {} setting("polar-night") RS.start()
local wx, px, ax = checkWindow()
notifyCb(wx)
RS.tick()
ok(px.check.styled and px.check.styled.on.name == "T_CheckboxOn" and px.check.styled.off.name == "T_CheckboxOff", "ticket 46: a window's check box takes core's icons")
setting("nightmare")
RS.tick()
ok(px.check.styled == nil and px.check.copiedFrom == ax, "ticket 46: Nightmare puts the archetype's style back")
RS.stop()
-- a row widget holding only a check box and a label: the box styled, the label's colour left
RS._reset() ALL = {} setting("polar-night") RS.start()
local wr, pr = checkWindow({ empty = true })
local rowText = wr.WidgetTree.RootWidget.kids[1]
notifyCb(wr)
for _ = 1, 12 do RS.tick() end
ok(pr.check.styled ~= nil and rowText.ColorAndOpacity.SpecifiedColor.R == 0.8, "ticket 46: a check box alone is styled; it doesn't make its widget's texts a window's")
setting("auto")
RS.tick()
ok(pr.check.styled == nil, "ticket 46: and goes back")
RS.stop()
-- a stale pak: one WARN, the rest of the window styled
local styleFn = BCDO.StyleCheckBox
BCDO.StyleCheckBox = nil
RS._reset() ALL = {} setting("polar-night") RS.start()
C.forgetWarning("game look restyle|styling the game's check boxes")
warns = {}
local ws46, ps46 = checkWindow()
notifyCb(ws46)
local okT = pcall(RS.tick)
local k = 0
for _, m in ipairs(warns) do if m:find("styling the game's check boxes failed", 1, true) then k = k + 1 end end
ok(okT and k == 1 and ps46.check.styled == nil and ps46.border.res == nil, "ticket 46: a pak without StyleCheckBox: one WARN, the rest styled", table.concat(warns, " | "))
RS.stop()
BCDO.StyleCheckBox = styleFn
-- check boxes the game adds at runtime (no archetype): another box's archetype stands in only when the nine brushes equal
local function checkStyle(tex, size)
    local ws = {}
    for _, k in ipairs({ "UncheckedImage", "UncheckedHoveredImage", "UncheckedPressedImage", "CheckedImage", "CheckedHoveredImage",
        "CheckedPressedImage", "UndeterminedImage", "UndeterminedHoveredImage", "UndeterminedPressedImage" }) do
        ws[k] = { ResourceObject = tex, TintColor = { SpecifiedColor = { R = 1, G = 1, B = 1, A = 1 } }, ImageSize = { X = size, Y = size } }
    end
    return ws
end
RS._reset() ALL = {} setting("polar-night") RS.start()
warns = {}
local wa, pa, aa = checkWindow()
local tex = mat("checkbox_ticked")
pa.check.WidgetStyle, aa.WidgetStyle = checkStyle(tex, 25), checkStyle(tex, 25)
local same, differs = W("NN_Same", "CheckBox"), W("NN_Differs", "CheckBox")
same.WidgetStyle, differs.WidgetStyle = checkStyle(tex, 25), checkStyle(tex, 25)
differs.WidgetStyle.CheckedPressedImage.ImageSize.X = 30
local kids = wa.WidgetTree.RootWidget.kids
kids[#kids + 1] = same
kids[#kids + 1] = differs
notifyCb(wa)
RS.tick()
ok(same.styled and same.styled.on.name == "T_CheckboxOn", "ticket 46: a box without an archetype, brushes equal another box's: styled")
local na = 0
for _, m in ipairs(warns) do if m:find("has no archetype", 1, true) then na = na + 1 end end
ok(differs.styled == nil and na == 1 and table.concat(warns, " "):find("NN_Differs", 1, true) ~= nil, "ticket 46: brushes unlike every archetype: left alone, one WARN", table.concat(warns, " | "))
setting("nightmare")
RS.tick()
ok(same.styled == nil and same.copiedFrom == aa and differs.copiedFrom == nil, "ticket 46: the runtime box is restored from the stand-in archetype")
RS.stop()
RS._reset()
print(string.format("game_restyle_test: %d passed, %d failed", pass, failN))
os.exit(failN == 0 and 0 or 1)
