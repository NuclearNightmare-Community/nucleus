-- Unit tests for core story 31 (UI-13, core 0.13.0): the game's own screens as hosts (core.ui.game, the createServer
-- host), outside the game. The fake engine is controls_test.lua's (a live title-screen menu, core's widgets, the
-- textures), plus the game's CreateServer_C (root CanvasPanel_21) built new on every open. This checks core's own logic
-- for every row of the story's I/O matrix (the event state machine, late and never-opened watchers, forged tokens, a
-- throwing watcher, MAX_PATHS, elements following every open, the bad-input errors), not the engine; the in-game proof
-- is run.ps1 -Scenario createserver.
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/game_test.lua  (here: MiKTeX's texlua)
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."

package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.13.0", floor = "0.1.0" } end
table.insert(package.searchers, 2, function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local f = io.open(path, "r")
    if not f then return "\n\tno file " .. path end
    f:close()
    return assert(loadfile(path)), path
end)

-- ---------------------------------------------------------------- fake engine
local F = {}                     -- the fake engine's state
F.addr, F.objects, F.hooks, F.notify, F.loadMap, F.loops = 0x1000, {}, {}, {}, {}, {}
F.getAssets, F.findAll, F.inputModes, F.missing, F.lang = 0, 0, {}, {}, "en"
F.nullCalls = 0                  -- methods called on a null object read from a property (the 0x18 crash)

local function obj(o, path)
    F.addr = F.addr + 0x100
    o.__alive, o.__addr, o.__path = true, F.addr, path or ("/Engine/Transient.Obj_" .. F.addr)
    o.GetAddress = function(self) return self.__addr end
    o.GetFullName = function(self) return (self.__class or "Object") .. " " .. self.__path end
    o.IsValid = function(self) return self.__alive end
    F.objects[o.__path] = o
    return o
end
local function kill(o) o.__alive = false; F.objects[o.__path] = nil end
local function vec(x, y) return { X = x, Y = y } end
local function fn(s) return { ToString = function() return s end } end
local function classOf(name) return { GetFName = function() return fn(name) end } end

-- A null object property (OPTIONS's Text Style): not valid; any other method crashes the game (counted here).
local NULLOBJ = setmetatable({ IsValid = function() return false end }, {
    __index = function() F.nullCalls = F.nullCalls + 1; return function() error("0x18: method on a null object", 0) end end,
})

-- Generic widget: parent, slot, visibility, a desired size.
local function widget(cls, path, h)
    local w = { __class = cls, vis = 0, h = h or 30, wd = 100 }
    obj(w, path)
    function w:GetParent() return self.parent end
    function w:RemoveFromParent()
        local p = self.parent
        if p then for i, c in ipairs(p.children) do if c == self then table.remove(p.children, i) break end end end
        self.parent = nil
    end
    function w:SetVisibility(v) self.vis = v end
    function w:GetVisibility() return self.vis end
    function w:ForceLayoutPrepass() end
    function w:GetDesiredSize() if self.vis == 1 or F.unmeasured then return vec(0, 0) end return vec(self.wd, self.h) end
    function w:GetClass() return classOf(self.__class) end
    function w:GetFName() return fn(self.__name or self.__path:match("[^.:]+$")) end
    function w:IsA(c) return c and c.__isClass == self.__class end
    function w:GetRenderOpacity() return self.opacity or 1 end
    return w
end

local function canvasSlot(x, y, wd, h)
    local s = { anchors = { Minimum = vec(0, 0), Maximum = vec(0, 0) }, alignment = vec(0, 0), position = vec(x or 0, y or 0), auto = false, size = vec(wd or 100, h or 30), z = 0 }
    function s:SetAutoSize(v) self.auto = v end
    function s:GetAutoSize() return self.auto end
    function s:SetAnchors(a) self.anchors = { Minimum = vec(a.Minimum.X, a.Minimum.Y), Maximum = vec(a.Maximum.X, a.Maximum.Y) } end
    function s:SetAlignment(a) self.alignment = vec(a.X, a.Y) end
    function s:SetPosition(p) self.position = vec(p.X, p.Y) end
    function s:SetZOrder(z) self.z = z end
    function s:GetAnchors() return self.anchors end
    function s:GetAlignment() return self.alignment end
    function s:GetPosition() return self.position end
    function s:GetSize() return self.size end
    function s:SetSize(v) self.size = vec(v.X, v.Y) end
    function s:GetClass() return classOf("CanvasPanelSlot") end
    s.__alive = true
    s.IsValid = function() return true end
    return s
end
local function newCanvas(path)
    local c = widget("CanvasPanel", path)
    c.children = {}
    function c:GetChildrenCount() return #self.children end
    function c:GetChildAt(i) return self.children[i + 1] end
    function c:AddChildToCanvas(w) w.parent = self; w.Slot = canvasSlot(); table.insert(self.children, w); return w.Slot end
    return c
end
local function boxSlot()
    local s = { Padding = { Left = 0, Top = 0, Right = 0, Bottom = 0 }, HorizontalAlignment = 0, VerticalAlignment = 0, Size = { SizeRule = 0, Value = 1 } }
    function s:SetPadding(m) self.Padding = { Left = m.Left, Top = m.Top, Right = m.Right, Bottom = m.Bottom } end
    function s:SetHorizontalAlignment(v) self.HorizontalAlignment = v end
    function s:SetVerticalAlignment(v) self.VerticalAlignment = v end
    function s:SetSize(v) self.Size = { SizeRule = v.SizeRule, Value = v.Value } end
    function s:GetClass() return classOf("VerticalBoxSlot") end
    s.__alive = true
    s.IsValid = function() return true end
    return s
end
local function newBox(cls, path, horiz)
    local b = widget(cls, path)
    b.children, b.horiz = {}, horiz
    function b:GetChildrenCount() return #self.children end
    function b:GetChildAt(i) return self.children[i + 1] end
    function b:AddChild(w) w.parent = self; w.Slot = boxSlot(); table.insert(self.children, w); return w.Slot end
    b.AddChildToVerticalBox = b.AddChild
    function b:GetDesiredSize()
        if F.unmeasured then return vec(0, 0) end
        local H = 0
        for _, c in ipairs(self.children) do
            local d = c:GetDesiredSize()
            H = H + d.Y + c.Slot.Padding.Top + c.Slot.Padding.Bottom
        end
        return vec(344, H)
    end
    return b
end

-- Classes (StaticFindObject / GetAsset targets) and UMG classes for IsA.
local function cls(path, isClass) local c = obj({ __isClass = isClass }, path) return c end
cls("/Script/UMG.WidgetSwitcher", "WidgetSwitcher")
cls("/Script/UMG.CanvasPanel", "CanvasPanel")
local GAMEBTN = cls("/Game/Hyper/UI/Widgets/Generic_Elements/Buttons/UI_Button_Master.UI_Button_Master_C")
local MENUCLASS = cls("/Game/Graphics/MainMenu/MainMenu.MainMenu_C")
obj({}, "/Game/Graphics/MainMenu/MainMenu.MainMenu_C:Construct")
local TEXTCLASS = cls("/Game/Mods/Nucleus/WBP_NucleusText.WBP_NucleusText_C")
local BUTTONCLASS = cls("/Game/Mods/Nucleus/WBP_NucleusButton.WBP_NucleusButton_C")
local PANELCLASS = cls("/Game/Mods/Nucleus/WBP_NucleusPanel.WBP_NucleusPanel_C")
local LISTCLASS = cls("/Game/Mods/Nucleus/WBP_NucleusList.WBP_NucleusList_C")
local ROWCLASS = cls("/Game/Mods/Nucleus/WBP_NucleusRow.WBP_NucleusRow_C")
local SCREENCLASS = cls("/Game/Mods/Nucleus/WBP_NucleusScreen.WBP_NucleusScreen_C")
F.assets = {}
for _, a in ipairs({ "/Game/Fonts/Remaster/AlumniSans-ExtraBold_Font.AlumniSans-ExtraBold_Font", "/Game/Fonts/Remaster/AlumniSans-SemiBold_Font.AlumniSans-SemiBold_Font",
    "/Game/Fonts/Remaster/AlumniSans-Regular_Font.AlumniSans-Regular_Font", "/Game/Fonts/Remaster/AlumniSans-Medium_Font.AlumniSans-Medium_Font", "/Engine/EngineFonts/Roboto.Roboto",
    "/Game/Graphics/MainMenu/Styles/Remaster/M_NN_WornStrip.M_NN_WornStrip", "/Game/Graphics/MainMenu/Styles/Remaster/M_NN_CinematicSelection.M_NN_CinematicSelection" }) do
    F.assets[a] = obj({ __asset = a:match("[^.]+$") }, a)
end

-- UI design system story 2: the worn panel, the selector's arrow textures and the pressed sound (loaded by path)
for _, a in ipairs({ "/Game/Graphics/MainMenu/Styles/Remaster/M_NN_WornPanel1.M_NN_WornPanel1",
    "/Game/Graphics/MainMenu/Components/textures/arrow_left.arrow_left", "/Game/Graphics/MainMenu/Components/textures/arrow_right.arrow_right",
    "/Game/Hyper/ResourcePack/Sounds/UI_Sounds/mouse_click_pressed.mouse_click_pressed" }) do
    F.assets[a] = obj({ __asset = a:match("[^.]+$") }, a)
end
-- Core's widgets
local function tagged(w)
    w.tag = ""
    function w:SetTag(t) self.tag = t end
    w.CoreTag = setmetatable({}, { __index = function(_, k) if k == "ToString" then return function() return w.tag end end end })
    function w:SetBackground(r, g, b, a) self.bg = { r, g, b, a } end
    function w:SetBackgroundPadding(p) self.pad = p end
    function w:SetBackgroundMaterial(m, r, g, b, a, p) self.mat = m; self.matTint = { r, g, b, a }; self.pad = p end
    function w:SetBackgroundSolid() self.mat = nil end
    -- UI design system story 2's setters (CoreGen): recorded; the Box ones draw like the Image ones they replace
    function w:SetBackgroundBox(m, r, g, b, a, p, sx, sy, mg) self.box = { sx, sy, mg }; return self:SetBackgroundMaterial(m, r, g, b, a, p) end
    function w:SetMaterialsBox(n, h, r, g, b, a, l, t, rr, bb, mh, sx, sy, mg) self.matBox = { sx, sy, mg }; return self:SetMaterials(n, h, r, g, b, a, l, t, rr, bb, mh) end
    function w:SetScrollLook(...) self.scrollLook = { ... } end
    function w:SetSounds(p, h) self.sounds = { p, h }; self.soundCalls = (self.soundCalls or 0) + 1 end
    function w:SetArrowTextures(...) self.arrowTex = { ... }; self.arrowsDrawn = "texture" end
    function w:SetArrowGlyphs() self.arrowTex = nil; self.arrowsDrawn = "glyph"; self.glyphCalls = (self.glyphCalls or 0) + 1 end
    function w:SetEndMode(c) self.endMode = c end
    function w:SetValuePadding(...) self.valuePad = { ... } end
    function w:SetCardBox(m, ...) self.cardBox = { m, ... }; self.cardSolid = nil end
    function w:SetCardSolid(...) self.cardSolid = { ... }; self.cardBox = nil end
    -- UI design system story 8's setters (CoreGen): recorded
    function w:StyleFlat(btn, ...) self.flat = { ... }; self.flatCalls = (self.flatCalls or 0) + 1 end
    function w:SetLabelForeground(on) self.labelFg = on end
    function w:StyleBoxText(box, ...) self.boxText = { ... } end
    function w:SetFrame(...) self.frame = { ... } end
    function w:CopyBoxStyle(from, to) self.boxCopied = from end
    return w
end
local function newText()
    local w = widget("WBP_NucleusText_C", "/Engine/Transient.WBP_NucleusText_C_" .. (F.addr + 0x100), 24)
    w.text, w.tip = "", ""
    tagged(w)
    function w:SetText(t) self.text = t end
    function w:SetToolTipText(t) self.tip = t.s end
    w.ToolTipText = setmetatable({}, { __index = function(_, k) if k == "ToString" then return function() return w.tip end end end })
    function w:SetFontObject(f, size) self.font, self.size = f, size end
    function w:SetTextColor(r, g, b, a, sa) self.color = { r, g, b, a, sa } end
    return w
end
local function newButtonW()
    local w = widget("WBP_NucleusButton_C", "/Engine/Transient.WBP_NucleusButton_C_" .. (F.addr + 0x100), 44)
    tagged(w)
    function w:SetLabel(t) self.label = t end
    function w:SetEnabledState(e) self.enabled = e end
    function w:SetRenderOpacity(o) self.opacity = o end
    function w:SetColors(...) self.colors = { ... } end
    function w:SetMaterials(n, h, ...) self.mats = { n, h, ... } end
    function w:SetFaceTints(...) self.faceTints = { ... } end
    function w:SetPressedColor(...) self.pressedColor = { ... } end
    function w:SetLabelLook(f, ...) self.labelLook = { f, ... } end
    return w
end
local function newContainerW(c, boxName, horiz)
    local w = widget(c, "/Engine/Transient." .. c .. "_" .. (F.addr + 0x100))
    tagged(w)
    w[boxName] = newBox(horiz and "HorizontalBox" or "VerticalBox", w.__path .. ".WidgetTree." .. boxName, horiz)
    if c == "WBP_NucleusPanel_C" then w.HBox = newBox("HorizontalBox", w.__path .. ".WidgetTree.HBox", true) end
    function w:SetListSize(W, H) self.listSize = { W, H }; self.wd, self.h = W, H end
    w.Scroll = { offset = 0, GetScrollOffset = function(s) return s.offset end }
    return w
end
local function newScreenW()
    local w = widget("WBP_NucleusScreen_C", "/Engine/Transient.WBP_NucleusScreen_C_" .. (F.addr + 0x100))
    tagged(w)
    w.Canvas = newCanvas(w.__path .. ".WidgetTree.Canvas")
    function w:SetIsFocusable(v) self.focusable = v end
    function w:GetWorld() return F.objects["/Game/Maps/NewMainMenu.NewMainMenu"] end
    function w:GetOwningPlayer() return nil end
    function w:SetBackdrop(...) self.backdrop = { ... } end
    function w:AddToViewport(z) self.z, self.inViewport = z, true end
    function w:IsInViewport() return self.inViewport end
    function w:SetKeyboardFocus() F.focus = self end
    local rm = w.RemoveFromParent
    function w:RemoveFromParent() self.inViewport = false; rm(self) end
    return w
end

-- The game's column button: the template's instance properties, a text with style and colour.
local PROPS = { "Button Type Selection", "Transform Policy", "In Height Override", "In Width Override", "Do not ovverride with sizebox",
    "In Horizontal Alignment", "Icon Type Selection", "Use Icon instead of text", "Show_NumberText", "Show input action widget",
    "MinWidth", "MinHeight", "MaxWidth", "MaxHeight" }
local STYLE_SECONDARY = obj({ __class = "BP_NNRemasterMenuSecondary_C" }, "/Game/Graphics/MainMenu/Styles/Remaster/BP_NNRemasterMenuSecondary.BP_NNRemasterMenuSecondary_C")
local function newGameButton(name, label, path)
    local b = widget("UI_Button_Master_C", path or ("/Engine/Transient.UI_Button_Master_C_" .. (F.addr + 0x100)), 44)
    b.__name = name
    for i, k in ipairs(PROPS) do b[k] = name and i or 0 end
    b.Style = name and STYLE_SECONDARY or nil
    b["Text Style"] = NULLOBJ
    b["Button Text"] = label
    b.ButtonText = obj({ ColorAndOpacity = { SpecifiedColor = { R = 0.82, G = 0.85, B = 0.84, A = 1 } },
        Font = { FontObject = F.assets["/Game/Fonts/Remaster/AlumniSans-SemiBold_Font.AlumniSans-SemiBold_Font"], Size = 22, TypefaceFontName = fn("Default"), LetterSpacing = 0 } })
    function b.ButtonText:SetColorAndOpacity(c) self.ColorAndOpacity = c end
    function b.ButtonText:SetFont(f) self.Font = f end
    function b:SetStyle(s) self.styleSet = s end
    function b:BP_OnUnhovered() self.unhovered = (self.unhovered or 0) + 1 end
    function b:OnUnhovered() self.ButtonText.ColorAndOpacity = { SpecifiedColor = { R = 1, G = 1, B = 1, A = 1 } } end -- the spike's white
    return b
end

-- The title-screen menu: WidgetSwitcher_1 -> page 0 CanvasPanel_17 holding Overlay_0 (-> VerticalBox_104) and the
-- column's backing.
F.menus = {}
local PC = obj({ IsLocalController = function() return true end }, "/Game/Maps/NewMainMenu.NewMainMenu:PersistentLevel.PC_1")
local WORLD = obj({}, "/Game/Maps/NewMainMenu.NewMainMenu")
local function newMenu(n, opts)
    opts = opts or {}
    local path = "/Engine/Transient.GameEngine_1:GameInstance_1.MainMenu_C_" .. n
    local m = widget("MainMenu_C", path)
    m.__name = "MainMenu_C_" .. n
    m.inViewport, m.opacity = true, 1
    local sw = widget(opts.rootClass or "WidgetSwitcher", path .. ".WidgetTree.WidgetSwitcher_1")
    sw.active = 0
    local page = opts.pageClass and widget(opts.pageClass, path .. ".WidgetTree.CanvasPanel_17") or newCanvas(path .. ".WidgetTree.CanvasPanel_17")
    function sw:GetWidgetAtIndex(i) if i == 0 then return page end return nil end
    function sw:GetActiveWidgetIndex() return self.active end
    m.WidgetTree = { RootWidget = sw }
    m.switcher, m.page = sw, page
    local vb = newBox("VerticalBox", path .. ".WidgetTree.VerticalBox_104", false)
    m.VerticalBox_104 = vb
    local names = { { "UI_Button_Master", "START GAME" }, { "UI_Button_Master_1", "JOIN GAME" }, { "UI_Button_Master_6", "CUSTOMIZE" },
        { "UI_Button_Master_2", "OPTIONS" }, { "UI_Button_Master_3", "QUIT" } }
    for _, nm in ipairs(names) do
        local b = newGameButton(nm[1], nm[2], path .. ".WidgetTree." .. nm[1])
        m[nm[1]] = b
        local s = vb:AddChild(b)
        s.Padding = { Left = 0, Top = 3, Right = 0, Bottom = 3 }
        s.VerticalAlignment = 2
    end
    for _, nm in ipairs({ { "Overlay_0", 344, 250 }, { "NN_FieldNavigationBacking", 376, 282 } }) do
        local w = widget("Image", path .. ".WidgetTree." .. nm[1])
        w.Slot = canvasSlot(64, 350, nm[2], nm[3])
        m[nm[1]] = w
    end
    function m:IsInViewport() return self.inViewport end
    function m:GetOwningPlayer() return opts.owner end
    function m:GetWorld() return WORLD end
    function m:SetKeyboardFocus() F.focus = self end
    F.menus[#F.menus + 1] = m
    return m
end
-- A menu built by the game: the creation callback (NotifyOnNewObject) sees it.
local function build(n, opts)
    local m = newMenu(n, opts)
    for _, nt in ipairs(F.notify) do if nt.cls:find("MainMenu_C", 1, true) then nt.fn(m) end end
    return m
end
local function column(m)
    local out = {}
    for _, c in ipairs(m.VerticalBox_104.children) do out[#out + 1] = c["Button Text"] and (type(c["Button Text"]) == "table" and c["Button Text"].s or c["Button Text"]) or "?" end
    return table.concat(out, ",")
end

-- UE4SS globals
function NotifyOnNewObject(c, f) F.notify[#F.notify + 1] = { cls = c, fn = f } end
function RegisterHook(p, f) F.hooks[#F.hooks + 1] = { path = p, fn = f } return #F.hooks, #F.hooks end
function RegisterLoadMapPostHook(f) F.loadMap[#F.loadMap + 1] = f end
function FindAllOf(c)
    F.findAll = F.findAll + 1
    if c == "MainMenu_C" then local out = {} for _, m in ipairs(F.menus) do if m.__alive then out[#out + 1] = m end end return out end
    return {}
end
local INVALID = { IsValid = function() return false end }
function StaticFindObject(p) return F.objects[p] or INVALID end
function FName(s) return s end
function FText(s) return { s = s } end
function LoopInGameThreadWithDelay(_, f) F.loops[#F.loops + 1] = f return #F.loops end
function CancelDelayedAction() return true end
function LoopAsync() error("LoopAsync used") end
function ExecuteInGameThread() error("ExecuteInGameThread used") end
local shared = {}
ModRef = { GetSharedVariable = function(_, k) return shared[k] end, SetSharedVariable = function(_, k, v) shared[k] = v end }
function Nucleus_Deref() return nil end
obj({ GetPlayerController = function() return PC end }, "/Script/Engine.Default__GameplayStatics")
obj({ GetCurrentLanguage = function() return fn(F.lang) end }, "/Script/Engine.Default__KismetInternationalizationLibrary")
obj({ GetAsset = function(_, a)
    F.getAssets = F.getAssets + 1
    local p = a.PackageName .. "." .. a.AssetName
    if F.missing[p] then return INVALID end
    return F.objects[p] or INVALID
end }, "/Script/AssetRegistry.Default__AssetRegistryHelpers")
obj({
    Create = function(_, _, c)
        if c == PANELCLASS then return newContainerW("WBP_NucleusPanel_C", "VBox", false) end
        if c == LISTCLASS then return newContainerW("WBP_NucleusList_C", "VBox", false) end
        if c == ROWCLASS then return newContainerW("WBP_NucleusRow_C", "HBox", true) end
        if c == BUTTONCLASS then return newButtonW() end
        if c == SCREENCLASS then return newScreenW() end
        if c == GAMEBTN then return newGameButton(nil, nil) end
        return newText()
    end,
    SetInputMode_UIOnlyEx = function(_, pc, w, lock, flush) F.inputModes[#F.inputModes + 1] = { w = w, lock = lock, flush = flush } end,
}, "/Script/UMG.Default__WidgetBlueprintLibrary")

-- ---------------------------------------------------------------- the modules under test
local C = require("nucleus.ui.common")
C.valid = function(o) return type(o) == "table" and o.__alive == true end
local M = require("nucleus.ui.menu")
local E = require("nucleus.ui.entry")
local SC = require("nucleus.ui.screen")
local X = require("nucleus.ui.text")
local LS = require("nucleus.ui.list")
local RS = require("nucleus.ui.row")
local P = require("nucleus.ui.place")
local S = require("nucleus.ui.strings")
local A = require("nucleus.ui.assets")
local B = require("nucleus.ui.button")

local logs = {}
local L = { debugEnabled = false }
function L.info(f, ...) logs[#logs + 1] = string.format(f, ...) end
function L.warn(f, ...) logs[#logs + 1] = "WARN " .. string.format(f, ...) end
function L.error(f, ...) logs[#logs + 1] = "ERROR " .. string.format(f, ...) end
function L.debug(f, ...) if L.debugEnabled then logs[#logs + 1] = "DEBUG " .. string.format(f, ...) end end
local handles, nh = {}, 0
local function ref(o) nh = nh + 1; handles[nh] = o; return nh end
local function deref(h) local o = handles[h] return (o and o.__alive) and o or nil end
local function free(h) handles[h] = nil end
local clock = 0
local function micros() clock = clock + 1000 return clock end

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function raises(f, text, name)
    local r, e = pcall(f)
    ok(not r and tostring(e):find(text, 1, true) ~= nil, name, r and "no error" or e)
end
local function countLogs(pat) local n = 0 for _, l in ipairs(logs) do if l:find(pat, 1, true) then n = n + 1 end end return n end
local function tick() for _, f in ipairs(F.loops) do f() end end
local function hookCount(sub) local n = 0 for _, h in ipairs(F.hooks) do if h.path:find(sub, 1, true) then n = n + 1 end end return n end
local function fireHook(sub, w)
    for _, h in ipairs(F.hooks) do if h.path:find(sub, 1, true) then h.fn({ get = function() return w end }) end end
end

C.bind{ mod = "TestMod", log = L, ref = ref, deref = deref, free = free, micros = micros }

-- ---------------------------------------------------------------- story 24: core's widgets with their new parts
local IM = require("nucleus.ui.image")
local theme = require("nucleus.ui.theme")
local T = {}                     -- this file's own helpers and state (the main chunk is near Lua's 200-locals limit)
T.IMAGECLASS = cls("/Game/Mods/Nucleus/WBP_NucleusImage.WBP_NucleusImage_C")
-- An inner widget (a text's Text and Background, a button's Btn, Box, Label, IconGap, an image's Img).
function T.inner(vis)
    local i = { vis = vis, tip = "", calls = 0 }
    function i:SetVisibility(v) self.vis = v; self.calls = self.calls + 1 end
    function i:SetToolTipText(t) self.tip = t.s; self.calls = self.calls + 1 end
    function i:SetTextOverflowPolicy(p) self.policy = p; self.calls = self.calls + 1 end
    function i:SetClipping(c) self.clip = c; self.calls = self.calls + 1 end
    function i:SetWidthOverride(v) self.wo = v end
    function i:SetHeightOverride(v) self.ho = v end
    function i:ClearWidthOverride() self.wo = nil end
    function i:ClearHeightOverride() self.ho = nil end
    return i
end
function T.decorate(w)
    if w.__class == "WBP_NucleusText_C" then
        w.Text, w.Background = T.inner(4), T.inner(3) -- the generator's: Background HitTestInvisible, Text SelfHitTestInvisible
        w.Text.policy, w.Text.clip = 0, 0
    elseif w.__class == "WBP_NucleusButton_C" then
        w.Btn, w.Box, w.Label, w.IconGap = T.inner(0), T.inner(4), T.inner(3), T.inner(1)
        function w:SetIcon(t, W, H) self.icon = { t, W, H } end
        function w:ClearIcon() self.icon = nil; self.cleared = (self.cleared or 0) + 1 end
        function w:SetContentColors(...) self.content = { ... } end
    end
    return w
end
function T.newImageW()
    local w = widget("WBP_NucleusImage_C", "/Engine/Transient.WBP_NucleusImage_C_" .. (F.addr + 0x100), 32)
    tagged(w)
    w.Img = T.inner(3)
    w.size = { 32, 32 }
    function w:SetImageTexture(t) self.tex = t; self.texCalls = (self.texCalls or 0) + 1 end
    function w:ClearImageTexture() self.tex = nil; self.clears = (self.clears or 0) + 1 end
    function w:SetImageSize(W, H) self.size = { W, H } end
    function w:SetImageTint(r, g, b, a) self.tint = { r, g, b, a } end
    return w
end
do
    local WBL = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
    local base = WBL.Create
    WBL.Create = function(self, world, c, owner)
        if c == T.IMAGECLASS then return T.newImageW() end
        return T.decorate(base(self, world, c, owner))
    end
end
-- Textures: core's icons in its pak, and the game's allow-listed ones.
for key, name in pairs(theme.icons) do
    local p = "/Game/Mods/Nucleus/Icons/" .. name .. "." .. name
    F.assets[p] = obj({ __asset = name, key = key }, p)
end
for _, p in ipairs(theme.gameTextureNames) do F.assets[p] = obj({ __asset = p:match("[^.]+$") }, p) end
T.GAME = {
    ticked = "/Game/Graphics/MainMenu/Textures/checkbox_ticked.checkbox_ticked",
    unticked = "/Game/Graphics/MainMenu/Textures/checkbox_unticked.checkbox_unticked",
    settings = "/Game/AntizeVOIPSystem/Widgets/Settings/T_Settings.T_Settings",
    reset = "/Game/HexTree/Widgets/reset-icon.reset-icon",
    question = "/Game/HexTree/Textures/T_Question.T_Question",
}
function T.tagged(id)
    local want = "nucleus:TestMod:" .. id
    for _, o in pairs(handles) do
        if type(o) == "table" and o.__alive and (o.tag == want or o.tip == want) then return o end
    end
    return nil
end
function T.near(a, b) return math.abs(a - b) < 1e-6 end
function T.tintIs(t, c) return t and T.near(t[1], c.r) and T.near(t[2], c.g) and T.near(t[3], c.b) and T.near(t[4], c.a) end
T.DIM = theme.game.textDisabled
T.calls = function() return C.stats.uobjectCalls end


-- ---------------------------------------------------------------- story 31: the create-server screen and the modules
local CK = require("nucleus.ui.checkbox")
local G = require("nucleus.ui.game")
-- the controls' widgets (controls_test.lua's fakes): a slider on the screen
T.SL = require("nucleus.ui.slider")
T.BN = require("nucleus.ui.button")
T.CHOICECLASS = cls("/Game/Mods/Nucleus/WBP_NucleusChoice.WBP_NucleusChoice_C")
T.SLIDERCLASS = cls("/Game/Mods/Nucleus/WBP_NucleusSlider.WBP_NucleusSlider_C")
F.assets["/Game/Graphics/MainMenu/SettingsMenu.SettingsMenu_C"] = obj({ __asset = "SettingsMenu_C" }, "/Game/Graphics/MainMenu/SettingsMenu.SettingsMenu_C")
T.TPATH = "/Game/Graphics/MainMenu/SettingsMenu.SettingsMenu_C:WidgetTree.Slider"
T.TEMPLATE = obj({ __asset = "Slider" }, T.TPATH)
function T.newChoiceW()
    local w = widget("WBP_NucleusChoice_C", "/Engine/Transient.WBP_NucleusChoice_C_" .. (F.addr + 0x100), 40)
    tagged(w)
    w.Frame, w.Background = T.inner(4), T.inner(4)
    w.valueSets = 0
    function w:SetValueText(t) self.value = t; self.valueSets = self.valueSets + 1 end
    function w:SetArrows(p, n, ...) self.arrows = { p, n, ... } end
    function w:SetArrowTints(...) self.arrowTints = { ... } end
    function w:SetValueLook(f, size, ...) self.look = { f, size, ... } end
    function w:SetRenderOpacity(o) self.opacity = o end
    return w
end
function T.newSliderW()
    local w = widget("WBP_NucleusSlider_C", "/Engine/Transient.WBP_NucleusSlider_C_" .. (F.addr + 0x100), 40)
    tagged(w)
    w.Frame = T.inner(4)
    w.barValue, w.text, w.hint, w.sets = 0, "", "", 0
    w.Bar = { GetValue = function() return w.barValue end }
    w.Box = { GetText = function() return { ToString = function() return w.text end } end }
    function w:SetRange(a, b, s, d) self.range = { a, b, s, d } end
    function w:SetSliderValue(v)
        self.barValue = v; self.sets = self.sets + 1
        local d = self.range and self.range[4] or 0
        self.text = string.format("%." .. d .. "f", v)
    end
    function w:SetSliderEmpty(v) self.barValue = v; self.text = ""; self.sets = self.sets + 1 end
    function w:SetHint(h) self.hint = h end
    function w:SetBoxWidth(v) self.boxW = v end
    function w:SetEnabledState(e) self.enabled = e end
    function w:SetBoxLook(f, size) self.look = { f, size } end
    function w:CopySliderStyle(t) self.copied = t; self.copies = (self.copies or 0) + 1 end
    function w:SetRenderOpacity(o) self.opacity = o end
    return w
end
do
    local WBL = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
    local base = WBL.Create
    WBL.Create = function(self, world, c, owner)
        if c == T.CHOICECLASS then return T.newChoiceW() end
        if c == T.SLIDERCLASS then return T.newSliderW() end
        return base(self, world, c, owner)
    end
end
T.CLICK = "WBP_NucleusButton_C:Nucleus_OnClicked"
function T.fire(sub, w) clock = clock + 300000; fireHook(sub, w) end
cls("/Game/Graphics/MainMenu/CreateServer.CreateServer_C")
F.screens = {}
-- CreateServer_C: root CanvasPanel_21; Back is RemoveFromParent (out of the viewport, still alive until a GC).
function T.newCS(n, opts)
    opts = opts or {}
    local path = "/Engine/Transient.GameEngine_1:GameInstance_1.CreateServer_C_" .. n
    local s = widget("CreateServer_C", path)
    s.__name = "CreateServer_C_" .. n
    s.inViewport = true
    local root = opts.rootClass and widget(opts.rootClass, path .. ".WidgetTree.Overlay_9") or newCanvas(path .. ".WidgetTree.CanvasPanel_21")
    s.WidgetTree = { RootWidget = root }
    s.canvas = root
    function s:IsInViewport() return self.inViewport end
    function s:GetOwningPlayer() return opts.owner end
    function s:GetWorld() return WORLD end
    function s:RemoveFromParent() self.inViewport = false end
    F.screens[#F.screens + 1] = s
    return s
end
-- A screen built by the game (START GAME): the creation callback sees it.
function T.notify(s)
    for _, nt in ipairs(F.notify) do if nt.cls:find("CreateServer_C", 1, true) then nt.fn(s) end end
    return s
end
function T.open(n, opts) return T.notify(T.newCS(n, opts)) end
do
    local base = FindAllOf
    FindAllOf = function(c)
        if c == "CreateServer_C" then
            F.findAll = F.findAll + 1
            local out = {}
            for _, s in ipairs(F.screens) do if s.__alive then out[#out + 1] = s end end
            return out
        end
        return base(c)
    end
end
-- Our widget of one id in a screen's canvas (by its tag), or nil; and how many there are.
function T.inCanvas(s, id)
    local want = "nucleus:TestMod:" .. id
    for _, c in ipairs(s.canvas.children or {}) do if c.__alive and (c.tag == want or c.tip == want) then return c end end
    return nil
end
function T.countIn(s, id)
    local want, n = "nucleus:TestMod:" .. id, 0
    for _, c in ipairs(s.canvas.children or {}) do if c.tag == want or c.tip == want then n = n + 1 end end
    return n
end
T.ev = {}                        -- events per watcher name: { event, path, reason, host, screen }
function T.watcher(name)
    T.ev[name] = {}
    return function(s, info) table.insert(T.ev[name], { event = info.event, path = info.path, reason = info.reason, host = info.host, screen = s }) end
end
function T.evs(name) local t = {} for _, e in ipairs(T.ev[name] or {}) do t[#t + 1] = e.event end return table.concat(t, ",") end
function T.lastEv(name) local l = T.ev[name] return l[#l] end
local GP = "nucleus.ui.game."
local CSH = "createServer"

-- ---- before connect and off the game thread: the C.enter texts
C.bound = false
raises(function() G.watch(CSH, function() end) end, "nucleus.ui: game.watch called before connect", "before connect: watch")
raises(function() G.unwatch(1) end, "nucleus.ui: game.unwatch called before connect", "before connect: unwatch")
raises(function() G.isOpen(CSH) end, "nucleus.ui: game.isOpen called before connect", "before connect: isOpen")
C.bound = true
do
    local saved = Nucleus_Deref
    Nucleus_Deref = function() error("Nucleus_Deref refused: called off the game thread", 0) end
    raises(function() G.watch(CSH, function() end) end, "nucleus.ui.game.watch called off the game thread", "off thread: watch")
    raises(function() G.unwatch(1) end, "nucleus.ui.game.unwatch called off the game thread", "off thread: unwatch")
    raises(function() G.isOpen(CSH) end, "nucleus.ui.game.isOpen called off the game thread", "off thread: isOpen")
    Nucleus_Deref = saved
end

-- ---- bad input (the I/O matrix's error rows)
raises(function() G.watch("nope", function() end) end, GP .. "watch: unknown game screen 'nope' (valid: createServer, pauseMenu)", "watch: unknown host")
raises(function() G.watch(1, function() end) end, GP .. "watch: unknown game screen 1 (valid: createServer, pauseMenu)", "watch: a number host")
raises(function() G.watch(nil, function() end) end, GP .. "watch: unknown game screen nil (valid: createServer, pauseMenu)", "watch: nil host")
raises(function() G.watch("CreateServer", function() end) end, GP .. "watch: unknown game screen 'CreateServer'", "watch: host names are case-sensitive")
raises(function() G.watch("menu", function() end) end, GP .. "watch: unknown game screen 'menu'", "watch: menu is not a game screen")
raises(function() G.isOpen("menu") end, GP .. "isOpen: unknown game screen 'menu' (valid: createServer, pauseMenu)", "isOpen: menu")
raises(function() G.isOpen() end, GP .. "isOpen: unknown game screen nil", "isOpen: no host")
-- core story 44: core's internal Settings host is no public game screen
raises(function() G.watch("settings", function() end) end, GP .. "watch: unknown game screen 'settings' (valid: createServer, pauseMenu)", "watch: settings is core's own host")
raises(function() G.isOpen("settings") end, GP .. "isOpen: unknown game screen 'settings' (valid: createServer, pauseMenu)", "isOpen: settings is core's own host")
raises(function() G.isOpen(CSH, 1) end, GP .. "isOpen: expected 1 argument (host), got 2", "isOpen: two arguments")
raises(function() G.watch(CSH, 5) end, GP .. "watch: fn must be a function, got 5", "watch: fn 5")
raises(function() G.watch(CSH) end, GP .. "watch: fn must be a function, got nil", "watch: no fn")
raises(function() G.watch(CSH, function() end, 1) end, GP .. "watch: expected 2 arguments (host, fn), got 3", "watch: extra argument")
raises(function() G.unwatch(99999) end, GP .. "unwatch: unknown token 99999 (not one game.watch returned)", "unwatch: forged token")
raises(function() G.unwatch(M.watch(function() end)) end, "(not one game.watch returned)", "unwatch: a menu.watch token")
raises(function() G.unwatch(1.5) end, GP .. "unwatch: token must be an integer, got 1.5", "unwatch: 1.5")
raises(function() G.unwatch("1") end, GP .. "unwatch: token must be an integer, got '1'", "unwatch: a string")
raises(function() G.unwatch(nil) end, GP .. "unwatch: token must be an integer, got nil", "unwatch: nil")
raises(function() G.unwatch(1, 2) end, GP .. "unwatch: expected 1 argument (token), got 2", "unwatch: two arguments")
-- placement: near is refused like on menu/screen; elements("createServer") names nothing
raises(function() X.create{ id = "bad", place = { host = CSH, near = "crosshair" } } end, "nucleus.ui.place: near is not available on host 'createServer' (corner or absolute)", "place: near on createServer")
raises(function() X.create{ id = "bad", place = { host = CSH, corner = "top-left", region = "map" } } end, "region is not available on host 'createServer'", "place: region on createServer")
raises(function() X.create{ id = "bad", place = { host = "moon", corner = "top-left" } } end, "unknown host 'moon' (valid: createServer, hud, journal, menu, pauseMenu, screen)", "place: unknown host names createServer")
ok(next(P.elements(CSH)) == nil, "elements('createServer'): no named elements")
ok(C.els.bad == nil, "the refused calls created nothing")

-- ---- nothing open yet: isOpen false; no hook on the screen's class, ever
ok(G.isOpen(CSH) == false, "isOpen: false with no screen")
-- the first game.watch keeps the shared loop running by itself (a dependent that only watches gets its events)
local H = require("nucleus.ui.hud")
local keeps = 0
do
    local keep = H._keep
    H._keep = function(...) keeps = keeps + 1 return keep(...) end
end
local w1 = G.watch(CSH, T.watcher("A"))
ok(keeps == 1, "watch: the first game.watch keeps the shared loop running (H._keep)", keeps)
-- a dependent watcher registered before the elements hears opened after they are attached (internal watchers first)
local seenAtOpen = nil
local tx
local w0 = G.watch(CSH, function(s, info)
    if info.event == "opened" and seenAtOpen == nil then seenAtOpen = X.isShown(tx) == true and T.inCanvas(s, "cst") ~= nil end
end)
ok(math.type(w1) == "integer", "watch: an integer token")
-- a menu.watch token never names a game watcher, even once game tokens exist (they come from their own range)
do
    local mt
    for _ = 1, 3 do mt = M.watch(function() end) end
    raises(function() G.unwatch(mt) end, "(not one game.watch returned)", "unwatch: a menu.watch token after a game.watch")
    ok(w1 > 1 << 20 and w1 ~= mt, "game tokens: their own range", w1)
end
-- elements on the host before any open: a text and a checkbox (story 26's control), in a corner
tx = X.create{ id = "cst", text = "SKEL CS", place = { host = CSH, corner = "bottom-right" } }
T.log = {}
local cb = CK.create{ id = "csc", place = { host = CSH, corner = "bottom-right" }, onChange = function(h, v) T.log[#T.log + 1] = { h = h, v = v } end }
ok(X.isShown(tx) == false and CK.isShown(cb) == false, "elements: not shown while no screen is open")
tick(); tick()
ok(T.evs("A") == "", "no screen: no event", T.evs("A"))

-- ---- open: opened with the path and the screen; the elements in its canvas
local s1 = T.open(1)
ok(G.isOpen(CSH) == true, "isOpen: true once a screen is in the viewport (before the tick)")
tick()
ok(T.evs("A") == "opened" and T.ev.A[1].path == s1.__path and T.ev.A[1].host == CSH and rawequal(T.ev.A[1].screen, s1), "open: opened with the path, host and screen", T.evs("A"))
ok(type(T.ev.A[1].reason) == "string", "open: a reason")
ok(seenAtOpen == true, "open: a dependent watcher registered before the elements finds them attached at opened")
G.unwatch(w0)
local t1, c1 = T.inCanvas(s1, "cst"), T.inCanvas(s1, "csc")
ok(t1 ~= nil and c1 ~= nil, "open: the text and the checkbox are in the screen's CanvasPanel_21")
ok(X.isShown(tx) == true and CK.isShown(cb) == true, "open: isShown true")
ok(t1 and t1.Slot.anchors.Minimum.X == 1 and t1.Slot.anchors.Minimum.Y == 1, "open: the text sits in the bottom-right corner")
ok(t1 and t1.font ~= nil, "open: the game look (a game font) by default")
ok(hookCount("CreateServer") == 0, "no hook is ever registered on CreateServer_C")
tick(); tick()
ok(T.evs("A") == "opened", "open: no repeat event on later ticks", T.evs("A"))
ok(#s1.canvas.children == 2, "open: later ticks add no widget", #s1.canvas.children)

-- the checkbox works on the screen (its click hook is registered from the poll)
ok(hookCount(T.CLICK) >= 1, "checkbox: the button click hook is registered from the poll")
T.fire(T.CLICK, c1)
ok(CK.get(cb) == true and #T.log == 1 and T.log[1].v == true and T.log[1].h == cb, "checkbox click on the screen: onChange(h, true) once")

-- ---- a late watcher: a synthetic opened next tick, to it only
local w2 = G.watch(CSH, T.watcher("B"))
ok(T.evs("B") == "", "late watcher: nothing at once")
tick()
ok(T.evs("B") == "opened" and rawequal(T.ev.B[1].screen, s1) and T.ev.B[1].reason:find("late watcher", 1, true) ~= nil, "late watcher: a synthetic opened next tick", T.evs("B"))
ok(T.evs("A") == "opened", "late watcher: the first watcher hears nothing new", T.evs("A"))

-- ---- Back: closed (the screen still exists); the elements' handles are freed
s1:RemoveFromParent()
ok(G.isOpen(CSH) == false, "isOpen: false after Back")
tick()
ok(T.evs("A") == "opened,closed" and T.ev.A[2].path == s1.__path and T.ev.A[2].screen == nil, "Back: closed, no screen", T.evs("A"))
ok(T.evs("B") == "opened,closed", "Back: the late watcher hears closed too", T.evs("B"))
ok(X.isShown(tx) == false and CK.isShown(cb) == false and C.els.cst.ref == nil and C.els.csc.ref == nil, "Back: handles freed, isShown false")
tick()
ok(T.evs("A") == "opened,closed", "Back: one closed only")

-- ---- ten opens: ten opened, ten closed, ten distinct paths, a new widget every open, no lost
do
    local paths, widgets, okNew = {}, {}, true
    for i = 2, 11 do
        local s = T.open(i)
        tick()
        local w = T.inCanvas(s, "cst")
        if not w or widgets[w] or w == t1 then okNew = false end
        if w then widgets[w] = true end
        paths[T.lastEv("A").path] = true
        s:RemoveFromParent()
        tick()
    end
    local n = 0
    for _ in pairs(paths) do n = n + 1 end
    local o, c, l = 0, 0, 0
    for _, e in ipairs(T.ev.A) do if e.event == "opened" then o = o + 1 elseif e.event == "closed" then c = c + 1 else l = l + 1 end end
    ok(o == 11 and c == 11 and l == 0, "ten more opens: opened 11, closed 11, lost 0", string.format("%d/%d/%d", o, c, l))
    ok(n == 10 and okNew, "ten more opens: ten distinct paths, a new text widget each time", n)
end
ok(#G._ST.createServer.paths <= G._MAX_PATHS, "MAX_PATHS: at most 8 screens tracked", #G._ST.createServer.paths)
ok(C.stats.gameFindAllCalls == 1, "seed: one FindAllOf(CreateServer_C) per Lua state, however many opens", C.stats.gameFindAllCalls)

-- ---- an element made while a screen is in the viewport but before the poll decided opened waits for opened; a Back
-- before that tick leaves nothing attached (no handle that a closed would have to free)
do
    local s = T.open(60)
    local pre = X.create{ id = "cspre", text = "EARLY", place = { host = CSH, corner = "top-left" } }
    ok(X.isShown(pre) == false and T.inCanvas(s, "cspre") == nil, "before opened: an element made now is not attached")
    s:RemoveFromParent()
    tick()
    ok(X.isShown(pre) == false and C.els.cspre.ref == nil and T.inCanvas(s, "cspre") == nil, "Back before opened: nothing attached, no handle")
    local s2 = T.open(61)
    tick()
    ok(X.isShown(pre) == true and T.inCanvas(s2, "cspre") ~= nil, "the next open: the element attached at opened")
    s2:RemoveFromParent()
    tick()
    ok(X.isShown(pre) == false and C.els.cspre.ref == nil, "its closed: the handle freed")
    X.remove(pre)
end

-- ---- corner stacking settles on the screen's ticks: two elements in one corner, attached unmeasured (height 0)
do
    local a = X.create{ id = "csa", text = "A", place = { host = CSH, corner = "top-left" } }
    local b = X.create{ id = "csb", text = "B", place = { host = CSH, corner = "top-left" } }
    F.unmeasured = true
    local s = T.open(62)
    tick()
    local wa, wb = T.inCanvas(s, "csa"), T.inCanvas(s, "csb")
    ok(wa ~= nil and wb ~= nil and wb.Slot.position.Y == wa.Slot.position.Y + P._GAP.normal, "stack unmeasured: the second one gap below the first (height 0)",
        wb and wa and (wa.Slot.position.Y .. "/" .. wb.Slot.position.Y))
    F.unmeasured = false
    for _ = 1, 4 do tick() end
    local gap = P._GAP.normal
    ok(wa and wb and wb.Slot.position.Y == wa.Slot.position.Y + wa.h + gap, "stack settles on the screen's ticks: the second below the first by its height plus the gap",
        wb and wa and (wa.Slot.position.Y .. "/" .. wb.Slot.position.Y))
    s:RemoveFromParent()
    tick()
    X.remove(a); X.remove(b)
end

-- ---- an absolute text, a button and a slider on createServer: a new widget each in the screen's canvas on every open
do
    local at = X.create{ id = "csabs", text = "ABS", place = { host = CSH, absolute = { anchor = "center", x = 0, y = 100 } } }
    local bt = T.BN.create{ id = "csbtn", label = "GO", place = { host = CSH, corner = "bottom-left" }, onClick = function() end }
    local sl = T.SL.create{ id = "cssl", place = { host = CSH, corner = "bottom-right" }, min = 0, max = 10, step = 1, onChange = function() end }
    local prev = {}
    for i = 1, 2 do
        local s = T.open(62 + i * 2)
        tick()
        for _, id in ipairs({ "csabs", "csbtn", "cssl" }) do
            local w = T.inCanvas(s, id)
            ok(w ~= nil and w ~= prev[id] and T.countIn(s, id) == 1, "open " .. i .. ": '" .. id .. "' has a new widget in the screen's canvas")
            prev[id] = w
        end
        ok(prev.csabs and prev.csabs.Slot.anchors.Minimum.X == 0.5 and prev.csabs.Slot.anchors.Minimum.Y == 0.5, "open " .. i .. ": the absolute text anchored at the centre")
        s:RemoveFromParent()
        tick()
    end
    X.remove(at); T.BN.remove(bt); T.SL.remove(sl)
end

-- ---- NotifyOnNewObject failing: one WARN naming the host and the error
do
    local st, saved = G._ST.createServer, NotifyOnNewObject
    local savedN, savedOk, savedErr = st.notified, st.okNotify, st.errNotify
    st.notified = false
    NotifyOnNewObject = function() error("no such class", 0) end
    G.watch(CSH, function() end)
    G.watch(CSH, function() end)
    ok(countLogs("WARN game createServer: NotifyOnNewObject(/Game/Graphics/MainMenu/CreateServer.CreateServer_C) failed: no such class") == 1,
        "notify failure: one WARN naming the host and the error")
    NotifyOnNewObject = saved
    st.notified, st.okNotify, st.errNotify = savedN, savedOk, savedErr
end

-- ---- a screen replaced by a newer one: lost now, opened next tick (one event per tick)
local s20 = T.open(20)
tick()
ok(T.lastEv("A").event == "opened" and T.lastEv("A").path == s20.__path, "replace: s20 opened")
local nA = #T.ev.A
local s21 = T.open(21)
-- an element made while the newer screen is up but not yet opened waits for its opened (never attached to it early)
local rp = X.create{ id = "csrep", text = "REP", place = { host = CSH, corner = "top-left" } }
ok(T.inCanvas(s21, "csrep") == nil and C.els.csrep.ref == nil, "replace: an element made before the newer screen's opened is not attached")
tick()
ok(#T.ev.A == nA + 1 and T.lastEv("A").event == "lost" and T.lastEv("A").path == s20.__path and T.lastEv("A").reason:find("replaced", 1, true) ~= nil,
    "replace: lost for the old one, one event this tick", T.evs("A"))
tick()
ok(#T.ev.A == nA + 2 and T.lastEv("A").event == "opened" and T.lastEv("A").path == s21.__path and T.inCanvas(s21, "cst") ~= nil,
    "replace: opened for the newer one next tick, its elements attached")
ok(X.isShown(rp) == true and T.inCanvas(s21, "csrep") ~= nil, "replace: that element attached at the newer screen's opened")
X.remove(rp)

-- ---- lost: the object is gone (a map change destroyed it)
s20:RemoveFromParent() -- (the replaced one left the viewport too)
kill(s21)
tick()
ok(T.lastEv("A").event == "lost" and T.lastEv("A").path == s21.__path and T.lastEv("A").reason:find("gone", 1, true) ~= nil, "map change: lost when the object is gone")
ok(C.els.cst.ref == nil, "map change: the handles freed")
local nA1 = #T.ev.A
tick()
ok(#T.ev.A == nA1, "map change: nothing after lost")
tick()

-- ---- a watcher that never heard opened hears no closed / lost
local s30 = T.open(30)
tick()
local w3 = G.watch(CSH, T.watcher("C"))
s30:RemoveFromParent() -- closes before the tick that would give the late watcher its opened
tick()
ok(T.evs("C") == "" and T.lastEv("A").event == "closed", "never-opened watcher: no closed (the others hear it)", T.evs("C"))

-- ---- a throwing watcher: the others still run; one WARN
local w4 = G.watch(CSH, function() error("boom") end)
local nB = #T.ev.B
local s31 = T.open(31)
tick()
s31:RemoveFromParent()
tick()
ok(#T.ev.B == nB + 2, "throwing watcher: the other watchers still hear opened and closed")
ok(countLogs("WARN game watcher " .. w4 .. " (createServer): ") == 1 and countLogs("boom") == 1, "throwing watcher: one WARN for two failures")

-- ---- unwatch: the dependent's token removed; again is nothing
G.unwatch(w2)
local nB2 = #T.ev.B
local s32 = T.open(32)
tick()
ok(#T.ev.B == nB2, "unwatch: the watcher hears nothing more")
ok(pcall(G.unwatch, w2), "unwatch: the same token again is nothing")
G.unwatch(w3); G.unwatch(w4)
s32:RemoveFromParent()
tick()
-- a remote player's screen is not ours
local REMOTE = obj({ IsLocalController = function() return false end })
local nA2 = #T.ev.A
local s33 = T.open(33, { owner = REMOTE })
tick()
ok(#T.ev.A == nA2 and G.isOpen(CSH) == false, "remote owner: no opened, isOpen false")
s33:RemoveFromParent()
-- a screen whose root isn't a CanvasPanel: opened still, the elements stay pending, one WARN
local s34 = T.open(34, { rootClass = "Overlay" })
tick()
ok(T.lastEv("A").event == "opened" and T.lastEv("A").path == s34.__path, "root not a canvas: opened still")
ok(X.isShown(tx) == false and countLogs("WARN the createServer screen's root is Overlay, not a CanvasPanel") == 1, "root not a canvas: elements pending, one WARN")
s34:RemoveFromParent()
tick()
-- an element made while a screen is open attaches at once (no duplicate on the next tick)
local s35 = T.open(35)
tick()
local tx2 = X.create{ id = "cst2", text = "LATE", place = { host = CSH, corner = "top-left" } }
ok(X.isShown(tx2) == true and T.inCanvas(s35, "cst2") ~= nil, "element made while open: attached at once")
tick(); tick()
ok(T.countIn(s35, "cst2") == 1, "element made while open: exactly one widget", T.countIn(s35, "cst2"))
-- MAX_PATHS: many screens created without a tick; the open one is never dropped
for i = 40, 52 do T.notify(T.newCS(i)) end
ok(#G._ST.createServer.paths == G._MAX_PATHS and G._ST.createServer.rec[s35.__path] ~= nil, "MAX_PATHS: 8 tracked, the open screen kept", #G._ST.createServer.paths)
-- the decide state machine on its own: one event per call
do
    local st = G._ST.createServer
    local saved = st.path
    st.path = nil
    local e = G._decide(CSH, s35, s35.__path)
    ok(e and e.event == "opened" and e.host == CSH, "decide: opened")
    ok(G._decide(CSH, s35, s35.__path) == nil, "decide: the same screen again: nothing")
    st.path = "/x/gone"
    e = G._decide(CSH, nil, nil)
    ok(e and e.event == "lost" and st.path == nil, "decide: an untracked path that left: lost")
    st.path = saved
end
-- the feature list names the module and the host
local FE = require("nucleus.features")
ok(FE.set(FE.declared())["ui.game"] and FE.set(FE.declared())["ui.game.createServer"], "features: ui.game and ui.game.createServer")

-- ---------------------------------------------------------------- core story 46: windows over a game screen
-- screen.open{ over = "createServer", returnTo = <widget> }: the I/O matrix without the game. A function of its own
-- (this chunk is near Lua's 200-locals limit). The in-game proof is run.ps1 -Scenario createserver (the OV* steps).
function T.overTests()
    local SW = "nucleus.ui.screen.open: "
    -- every screen so far leaves the viewport; a live title-screen menu
    for _, s in ipairs(F.screens) do s.inViewport = false end
    tick(); tick()
    local menu = build(46)
    tick(); tick()
    ok(M.isOpen() == true and G.isOpen(CSH) == false, "over: setup: the menu is open, no create-server screen")
    -- UMG classes for IsA, and the fakes core checks returnTo with
    local WIDGET = cls("/Script/UMG.Widget", "Widget")
    local USERW = cls("/Script/UMG.UserWidget", "UserWidget")
    local BUTTON = cls("/Script/UMG.Button", "Button")
    local isUObject, cref = C.isUObject, C.ref
    C.isUObject = function(v) return type(v) == "table" and v.__addr ~= nil end
    C.ref = function(o) if type(o) ~= "table" or not o.__alive then error("ref: address is not a live UObject", 0) end return ref(o) end
    local function focusable(o, is)
        function o:IsA(c) return c ~= nil and is[c.__isClass] == true end
        function o:SetKeyboardFocus() if self.takesFocus ~= false then F.focus = self end end
        function o:HasKeyboardFocus() return F.focus == self end
        return o
    end
    -- An enemy card: a UserWidget whose own focus may fail (takesFocus = false), its WidgetTree an overlay holding an
    -- image and the focusable inner Button_48.
    local function card(n)
        local c = focusable(obj({ __class = "EnemySlot_Button_C" }, "/Engine/Transient.CreateServer_C.EnemySlot_Button_C_" .. n), { Widget = true, UserWidget = true })
        local btn = focusable(obj({ __class = "Button", IsFocusable = true }, c.__path .. ".WidgetTree.Button_48"), { Widget = true, Button = true })
        local img = focusable(obj({ __class = "Image" }, c.__path .. ".WidgetTree.Image_1"), { Widget = true })
        img.takesFocus = false
        local ov = focusable(obj({ __class = "Overlay" }, c.__path .. ".WidgetTree.Overlay_0"), { Widget = true })
        ov.kids = { img, btn }
        function ov:GetChildrenCount() return #self.kids end
        function ov:GetChildAt(i) return self.kids[i + 1] end
        c.WidgetTree = { RootWidget = ov }
        c.btn = btn
        function c:HasFocusedDescendants() return F.focus == self.btn end
        return c
    end
    local cdo = obj({ __class = "GameplayStatics", IsA = function() return false end }, "/Script/Engine.Default__GameplayStatics_46")
    local dead = card(0)
    kill(dead)
    local c1 = card(1)
    local function count() local n = 0 for _ in pairs(C.windows) do n = n + 1 end return n end
    local nWin = count()

    -- ---- bad input at the title menu (no create-server screen): the texts, in the contract's order, nothing made
    raises(function() SC.open{ id = "ov", modal = true } end, SW .. "unknown key 'modal' (valid: actions, close, dismiss, eyebrow, helpLine, id, over, returnTo, size, theme, title)", "over: unknown key lists over and returnTo")
    for _, bad in ipairs({ { 1, "1" }, { "menu", "'menu'" }, { "pause", "'pause'" }, { "settings", "'settings'" } }) do
        raises(function() SC.open{ id = "ov", over = bad[1] } end, SW .. "over must be a game screen name or nil (valid: createServer, pauseMenu, match), got " .. bad[2], "over: bad over " .. bad[2])
    end
    raises(function() SC.open{ id = "ov", over = CSH } end, SW .. "the createServer screen is not open (a window over it opens only while it is)", "over: host not open")
    raises(function() SC.open{ id = "ov", returnTo = c1 } end, SW .. "returnTo needs over (a window over a game screen)", "returnTo: no over")
    raises(function() SC.open{ id = "ov", over = CSH, returnTo = {} } end, SW .. "returnTo must be a widget or nil, got table", "returnTo: a table")
    raises(function() SC.open{ id = "ov", over = CSH, returnTo = 5 } end, SW .. "returnTo must be a widget or nil, got 5", "returnTo: a number")
    raises(function() SC.open{ id = "ov", over = CSH, returnTo = dead } end, SW .. "returnTo is not a live object", "returnTo: a dead object")
    raises(function() SC.open{ id = "ov", over = CSH, returnTo = cdo } end, SW .. "returnTo is not a widget", "returnTo: a non-widget CDO")
    -- order: a bad over wins over a bad returnTo; a bad returnTo over the closed host
    raises(function() SC.open{ id = "ov", over = "pause", returnTo = 5 } end, "over must be a game screen name", "order: over before returnTo")
    raises(function() SC.open{ id = "ov", over = CSH, returnTo = 5 } end, "returnTo must be a widget", "order: returnTo before the host check")
    ok(count() == nWin and C.windows.ov == nil and #SC._order() == 0, "bad input: no record and no window made")

    -- ---- a no-over window while nothing is over: closes to the menu, as 0.28.0
    local s = T.open(4600)
    tick()
    ok(G.isOpen(CSH) == true, "over: the create-server screen is open")
    local P = SC.open{ id = "plain" }
    F.focus = nil
    SC.close(P)
    ok(F.focus == menu and SC.stats().returned == "menu" and F.inputModes[#F.inputModes].w == menu, "no over (createServer open): focus to the menu, as before",
        tostring(SC.stats().returned))

    -- ---- open over with returnTo: a weak handle on the record; Escape / B / BACK (reason close): focus on the card
    local events = {}
    local wt = SC.watch(function(h, info) events[#events + 1] = { id = info.id, event = info.event, reason = info.reason } end)
    local function lastEvent() return events[#events] or {} end
    local OV = SC.open{ id = "ov", over = CSH, returnTo = c1 }
    local rec = C.windows.ov
    ok(SC.isOpen(OV) and rec.over == CSH and rec.returnRef ~= nil and handles[rec.returnRef] == c1, "open over: the window open, over and a weak handle to returnTo")
    local h1 = rec.returnRef
    -- already open: the same handle; returnTo unchanged
    local c2 = card(2)
    ok(rawequal(SC.open{ id = "ov", over = CSH, returnTo = c2 }, OV) and rec.returnRef == h1 and handles[h1] == c1, "already open: same handle, returnTo unchanged")
    raises(function() SC.open{ id = "ov", over = CSH, returnTo = cdo } end, "returnTo is not a widget", "already open: still validated")
    local modes = #F.inputModes
    F.focus = nil; SC._closeById("ov", "close")
    ok(lastEvent().event == "closed" and lastEvent().reason == "close", "Escape / B / BACK: closed, reason close")
    ok(F.focus == c1 and SC.stats().returned == "returnTo", "Escape: keyboard focus on the card (returnTo)", tostring(SC.stats().returned))
    ok(#F.inputModes == modes + 1 and F.inputModes[#F.inputModes].w == s, "Escape: input mode UI-only on the create-server screen")
    ok(rec.returnRef == nil and handles[h1] == nil, "Escape: the returnTo handle freed")

    -- ---- the UserWidget can't take focus: its first focusable Button does (returnTo-button)
    c1.takesFocus = false
    OV = SC.open{ id = "ov", over = CSH, returnTo = c1 }
    local h2 = C.windows.ov.returnRef
    F.focus = nil; SC.close(OV)
    ok(lastEvent().reason == "api" and F.focus == c1.btn and SC.stats().returned == "returnTo-button", "screen.close: reason api, focus on the card's Button (returnTo-button)",
        tostring(SC.stats().returned))
    ok(handles[h2] == nil and C.windows.ov.returnRef == nil, "screen.close: the handle freed")
    -- a non-focusable Button is skipped: nothing takes focus -> the screen, one WARN
    c1.btn.IsFocusable = false
    s.SetKeyboardFocus = function(self) F.focus = self end
    OV = SC.open{ id = "ov", over = CSH, returnTo = c1 }
    F.focus = nil; SC.close(OV)
    ok(F.focus == s and SC.stats().returned == "screen", "returnTo and its Buttons can't take focus: the screen", tostring(SC.stats().returned))
    ok(countLogs("WARN window 'ov': returnTo did not take focus; focus went to the createServer screen") == 1, "returnTo didn't take focus: one WARN")
    c1.btn.IsFocusable, c1.takesFocus = true, nil

    -- ---- no returnTo: focus on the screen, no WARN
    local O3 = SC.open{ id = "ov3", over = CSH }
    SC.close(O3)
    ok(F.focus == s and SC.stats().returned == "screen" and countLogs("window 'ov3': returnTo") == 0, "no returnTo: focus on the screen, no WARN", tostring(SC.stats().returned))

    -- ---- returnTo gone (the card destroyed before the close): the screen, one WARN per window id
    for i = 1, 2 do
        local cg = card(10 + i)
        local O4 = SC.open{ id = "ov4", over = CSH, returnTo = cg }
        kill(cg)
        SC.close(O4)
        ok(F.focus == s and SC.stats().returned == "screen", "returnTo gone (" .. i .. "): focus on the screen")
    end
    ok(countLogs("WARN window 'ov4': returnTo did not take focus; focus went to the createServer screen") == 1, "returnTo gone: one WARN per window id")

    -- ---- two windows: ov2 over ov; closing ov2 focuses ov (window); closing ov gives the card
    OV = SC.open{ id = "ov", over = CSH, returnTo = c1 }
    local O2 = SC.open{ id = "ov2", over = CSH, returnTo = c2 }
    local h22 = C.windows.ov2.returnRef
    SC._closeById("ov2", "close")
    ok(SC.stats().returned == "window" and SC.isOpen(OV) and handles[h22] == nil, "two windows: closing the top one focuses the one below (window), its handle freed",
        tostring(SC.stats().returned))
    F.focus = nil; SC._closeById("ov", "close")
    ok(F.focus == c1 and SC.stats().returned == "returnTo", "two windows: closing the last one focuses its card")
    -- closing the lower one closes the upper with reason parent; focus to the lower one's returnTo
    OV = SC.open{ id = "ov", over = CSH, returnTo = c1 }
    O2 = SC.open{ id = "ov2", over = CSH, returnTo = c2 }
    h22 = C.windows.ov2.returnRef
    local nE = #events
    F.focus = nil; SC.close(OV)
    ok(#events == nE + 2 and events[nE + 1].id == "ov2" and events[nE + 1].reason == "parent" and events[nE + 2].id == "ov" and events[nE + 2].reason == "api",
        "close the lower: the upper closes first (parent), then it (api)")
    ok(handles[h22] == nil and F.focus == c1 and SC.stats().returned == "returnTo", "close the lower: both handles freed, focus to its card")

    -- ---- the screen's Back: windows over it close (parent), lowest first; a no-over window below stays; focus
    P = SC.open{ id = "plain" }
    OV = SC.open{ id = "ov", over = CSH, returnTo = c1 }
    O2 = SC.open{ id = "ov2", over = CSH, returnTo = c2 }
    local hA, hB = C.windows.ov.returnRef, C.windows.ov2.returnRef
    nE = #events
    s:RemoveFromParent()
    tick()
    ok(not SC.isOpen(OV) and not SC.isOpen(O2) and SC.isOpen(P), "screen Back: the windows over it closed, the plain one stays")
    ok(#events == nE + 2 and events[nE + 1].id == "ov2" and events[nE + 1].reason == "parent" and events[nE + 1].event == "closed"
        and events[nE + 2].id == "ov" and events[nE + 2].reason == "parent", "screen Back: closed with reason parent, the upper one first")
    ok(handles[hA] == nil and handles[hB] == nil, "screen Back: the returnTo handles freed")
    ok(SC.stats().returned == "window", "screen Back: focus to this mod's next window down (window)", tostring(SC.stats().returned))
    SC.close(P)
    -- alone over the screen: focus to the menu
    s = T.open(4601)
    tick()
    OV = SC.open{ id = "ov", over = CSH, returnTo = c1 }
    s:RemoveFromParent()
    tick()
    ok(not SC.isOpen(OV) and lastEvent().reason == "parent" and SC.stats().returned == "menu" and F.focus == menu, "screen Back alone: parent, focus to the menu (menu)",
        tostring(SC.stats().returned))
    tick()
    ok(lastEvent().reason == "parent" and #SC._order() == 0, "screen Back: nothing more on the next tick")
    -- the screen object gone (lost) while the menu stays: parent too
    s = T.open(4602)
    tick()
    OV = SC.open{ id = "ov", over = CSH }
    kill(s)
    tick()
    ok(not SC.isOpen(OV) and lastEvent().event == "closed" and lastEvent().reason == "parent", "screen lost (menu still there): closed, parent")
    -- another mod's window on top (a z in the shared list): focus unchanged (its tick takes it)
    s = T.open(4603)
    tick()
    OV = SC.open{ id = "ov", over = CSH, returnTo = c1 }
    local zs = ModRef:GetSharedVariable(SC._OPEN_Z_KEY)
    ModRef:SetSharedVariable(SC._OPEN_Z_KEY, zs .. ",999999")
    F.focus = nil
    F.focus = nil; SC.close(OV)
    ok(F.focus == nil and SC.stats().returned == nil and C.windows.ov.returnRef == nil, "another mod's window open: focus unchanged (nil), the handle freed")
    ModRef:SetSharedVariable(SC._OPEN_Z_KEY, "")

    -- ---- a failing hand-back: one WARN, the window closed anyway, focus to the menu
    local savedPoll = G._poll
    OV = SC.open{ id = "ov5", over = CSH, returnTo = c1 }
    local h5 = C.windows.ov5.returnRef
    G._poll = function() error("boom poll", 0) end
    F.focus = nil; SC.close(OV)
    G._poll = savedPoll
    ok(not SC.isOpen(OV) and handles[h5] == nil and SC.stats().returned == "menu" and countLogs("WARN window 'ov5': handing focus back failed: boom poll") == 1,
        "a failing hand-back: closed, handle freed, focus to the menu, one WARN")

    -- ---- the window widget gone (another mod removed it): lost, the handle freed, the hand-back runs
    OV = SC.open{ id = "ov", over = CSH, returnTo = c1 }
    local h6 = C.windows.ov.returnRef
    kill(T.screenW("ov"))
    tick()
    ok(lastEvent().event == "lost" and handles[h6] == nil and F.focus == c1 and SC.stats().returned == "returnTo", "widget gone: lost, handle freed, focus to the card",
        tostring(SC.stats().returned))

    -- ---- with the game-thread scheduler: the input mode now, the focus on a later frame; a window opened before that
    -- frame keeps it (no hand-back), and the handle is freed either way
    do
        local later = {}
        ExecuteInGameThreadWithDelay = function(ms, fn) if ms == 100 then later[#later + 1] = { ms = ms, fn = fn } else fn() end end
        OV = SC.open{ id = "ov", over = CSH, returnTo = c1 }
        local hd = C.windows.ov.returnRef
        local modes0 = #F.inputModes
        F.focus = nil; SC.close(OV)
        ok(#later == 1 and later[1].ms == 100 and #F.inputModes == modes0 + 1 and F.inputModes[#F.inputModes].w == s and F.focus == c1
            and SC.stats().returned == nil and handles[hd] == c1, "scheduled: input mode and the focus request now, the outcome pending, handle held", tostring(SC.stats().returned))
        later[1].fn()
        ok(F.focus == c1 and SC.stats().returned == "returnTo" and handles[hd] == nil, "scheduled: the later frame reads the card's focus (returnTo) and frees the handle")
        OV = SC.open{ id = "ov", over = CSH, returnTo = c1 }
        hd = C.windows.ov.returnRef
        SC.close(OV)
        local other = SC.open{ id = "other" }
        local fo = F.focus
        later[2].fn()
        ok(#later == 2 and F.focus == fo and handles[hd] == nil and SC.isOpen(other), "scheduled: a window opened before the frame keeps focus; the handle freed")
        SC.close(other)
        -- the card itself takes no focus: its Button is asked on the next frame and read on the one after
        c1.takesFocus = false
        OV = SC.open{ id = "ov", over = CSH, returnTo = c1 }
        hd = C.windows.ov.returnRef
        F.focus = nil; SC.close(OV)
        later[3].fn()
        ok(#later == 4 and SC.stats().returned == nil and F.focus == c1.btn and handles[hd] == c1, "scheduled: no focus on the card; its Button asked, read a frame later")
        later[4].fn()
        ok(SC.stats().returned == "returnTo-button" and handles[hd] == nil, "scheduled: the Button holds focus (returnTo-button), the handle freed")
        c1.takesFocus = nil
        -- the screen closes between the close and the later frame: the menu, the handle freed
        OV = SC.open{ id = "ov", over = CSH, returnTo = c1 }
        hd = C.windows.ov.returnRef
        F.focus = nil; SC.close(OV)
        s:RemoveFromParent()
        later[5].fn()
        ok(#later == 5 and F.focus == menu and SC.stats().returned == "menu" and handles[hd] == nil, "scheduled: the screen gone before the frame: focus to the menu, handle freed",
            tostring(SC.stats().returned))
        s = T.open(4604)
        tick()
        s.SetKeyboardFocus = function(self) F.focus = self end
        -- the card dies between the close and the later frame: the screen, the handle freed, one WARN
        local cd = card(20)
        OV = SC.open{ id = "ovd", over = CSH, returnTo = cd }
        hd = C.windows.ovd.returnRef
        F.focus = nil; SC.close(OV)
        kill(cd)
        later[6].fn()
        ok(#later == 6 and F.focus == s and SC.stats().returned == "screen" and handles[hd] == nil
            and countLogs("WARN window 'ovd': returnTo did not take focus; focus went to the createServer screen") == 1,
            "scheduled: the card gone before the frame: focus to the screen, handle freed, one WARN", tostring(SC.stats().returned))
        ExecuteInGameThreadWithDelay = nil
    end

    -- ---- a card wider than MAX_WALK whose Button lies past the limit: never reached, the screen (and few calls)
    do
        local cw = card(30)
        cw.takesFocus = false
        local root = cw.WidgetTree.RootWidget
        local calls = 0
        root.kids = {}
        for i = 1, 70 do
            local im = obj({ __class = "Image", IsA = function(_, c) return c ~= nil and c.__isClass == "Widget" end }, cw.__path .. ".WidgetTree.Img_" .. i)
            root.kids[i] = im
        end
        root.kids[71] = cw.btn
        local get = root.GetChildAt
        root.GetChildAt = function(self, i) calls = calls + 1 return get(self, i) end
        OV = SC.open{ id = "ovw", over = CSH, returnTo = cw }
        F.focus = nil; SC.close(OV)
        ok(F.focus == s and SC.stats().returned == "screen" and calls < 64, "a card wider than 64 with its Button past the limit: the screen, under 64 GetChildAt calls",
            tostring(SC.stats().returned) .. "/" .. calls)
    end

    -- ---- an id opened over the screen, then reopened without over: not over any more (stays at the screen's Back),
    -- its own close gives the menu focus
    do
        local X1 = SC.open{ id = "x", over = CSH }
        SC.close(X1)
        X1 = SC.open{ id = "x" }
        s:RemoveFromParent()
        tick()
        ok(SC.isOpen(X1) and C.windows.x.over == nil, "reopened without over: stays open at the screen's Back")
        F.focus = nil; SC.close(X1)
        ok(F.focus == menu and SC.stats().returned == "menu", "reopened without over: its close focuses the menu", tostring(SC.stats().returned))
        s = T.open(4605)
        tick()
    end

    -- ---- a map change: the menu's loss closes them (lost), not the screen's (parent)
    OV = SC.open{ id = "ov", over = CSH, returnTo = c1 }
    local h7 = C.windows.ov.returnRef
    kill(menu); kill(s)
    tick(); tick()
    ok(not SC.isOpen(OV) and lastEvent().event == "lost" and handles[h7] == nil, "map change: lost (the menu's loss), the handle freed", lastEvent().event .. "/" .. tostring(lastEvent().reason))
    local nLost = 0
    for _, e in ipairs(events) do if e.id == "ov" and e.event == "lost" then nLost = nLost + 1 end end
    ok(nLost == 2, "lost events for the window: the widget gone and the map change", nLost)
    SC.unwatch(wt)
    C.isUObject, C.ref = isUObject, cref
end
-- The window widget of a window id (its tag), or nil.
function T.screenW(id)
    for _, o in pairs(handles) do
        if type(o) == "table" and o.__class == "WBP_NucleusScreen_C" and o.__alive and o.tag:find("#screen:" .. id, 1, true) then return o end
    end
    return nil
end
T.overTests()

-- ---------------------------------------------------------------- core story 62: the pause menu as a game screen
-- UI_NuclearPauseMenu_C: root CanvasPanel_21, RESUME (UI_Button_Master) a property, no title-screen menu around (a lobby or a
-- match). The checks: the registry, the refusals, the watcher, a window over it (owner, tick, focus hand-back, the delayed
-- RESUME focus) and its closed or lost. The in-game proof is run.ps1 -Scenario pausemenu.
cls("/Game/Graphics/MainMenu/UI_NuclearPauseMenu.UI_NuclearPauseMenu_C")
F.pms = {}
function T.newPM(n)
    local path = "/Engine/Transient.GameEngine_1:GameInstance_1.UI_NuclearPauseMenu_C_" .. n
    local s = widget("UI_NuclearPauseMenu_C", path)
    s.__name = "UI_NuclearPauseMenu_C_" .. n
    s.inViewport = true
    local root = newCanvas(path .. ".WidgetTree.CanvasPanel_21")
    s.WidgetTree = { RootWidget = root }
    s.canvas = root
    s.VerticalBox_74 = newBox("VerticalBox", path .. ".WidgetTree.VerticalBox_74", false)
    local rs = widget("UI_Button_Master_C", path .. ".WidgetTree.UI_Button_Master", 44)
    s.UI_Button_Master = rs
    function rs:SetKeyboardFocus() if self.takesFocus ~= false then F.focus = self end end
    function rs:HasKeyboardFocus() return F.focus == self end
    function s:IsInViewport() return self.inViewport end
    function s:GetOwningPlayer() return nil end
    function s:GetWorld() return WORLD end
    function s:RemoveFromParent() self.inViewport = false end
    function s:SetKeyboardFocus() F.focus = self end
    F.pms[#F.pms + 1] = s
    for _, nt in ipairs(F.notify) do if nt.cls:find("UI_NuclearPauseMenu_C", 1, true) then nt.fn(s) end end
    return s
end
do
    local base = FindAllOf
    FindAllOf = function(c)
        if c == "UI_NuclearPauseMenu_C" then
            F.findAll = F.findAll + 1
            local out = {}
            for _, s in ipairs(F.pms) do if s.__alive then out[#out + 1] = s end end
            return out
        end
        return base(c)
    end
end
function T.pauseTests()

-- ---------------------------------------------------------------- core story 64: windows over the match
-- over = "match": the base is the local player controller (no title-screen menu, no game screen). The checks: the clean
-- errors, the cursor and input mode while a window is open and their restore, the map change (the LoadMap hook and the
-- tick's backstop), the pause menu under it, windows of another dependent. The in-game proof is run.ps1 -Scenario winmatch.
function T.matchTests()
    local SW = "nucleus.ui.screen.open: "
    local FE = require("nucleus.features")
    local realAlive = C.alive
    C.alive = function(o) return type(o) == "table" and o.__alive == true end
    local isUObject, cref = C.isUObject, C.ref
    C.isUObject = function(v) return type(v) == "table" and v.__addr ~= nil end
    C.ref = function(o) if type(o) ~= "table" or not o.__alive then error("ref: address is not a live UObject", 0) end return ref(o) end
    local WBL = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
    F.gameOnly = {}
    WBL.SetInputMode_GameOnly = function(_, pc, consume) F.gameOnly[#F.gameOnly + 1] = { pc = pc, consume = consume } end
    local worldA = obj({}, "/Game/Maps/Lobby.Lobby")
    local worldB = obj({}, "/Game/Maps/Tower.Tower")
    local mpc = obj({ bShowMouseCursor = false, world = worldA }, "/Game/Maps/Lobby.Lobby:PersistentLevel.PC_9")
    function mpc:IsLocalController() return true end
    function mpc:GetWorld() return self.world end
    local noPc = false
    local baseFind = FindAllOf
    FindAllOf = function(c)
        if c == "PlayerController" then return (noPc or not mpc.__alive) and {} or { mpc } end
        return baseFind(c)
    end
    -- the registry and the names
    ok(C.MATCH_OVER == "match" and C.OVER_NAMES == "createServer, pauseMenu, match", "match: the names")
    ok(not C.gameScreen("match") and C.GAME_SCREEN_NAMES == "createServer, pauseMenu", "match: not a game screen, the game screens' valid-name text is unchanged")
    ok(FE.set(FE.declared())["ui.screen.overMatch"] == true, "match: feature ui.screen.overMatch")
    raises(function() G.watch("match", function() end) end, "unknown game screen 'match' (valid: createServer, pauseMenu)", "match: game.watch refuses it")
    raises(function() G.isOpen("match") end, "unknown game screen 'match' (valid: createServer, pauseMenu)", "match: game.isOpen refuses it")
    raises(function() X.create{ id = "mt", text = "x", place = { host = "match", corner = "top-left" } } end, "unknown host 'match' (valid: createServer, hud, journal, menu, pauseMenu, screen)", "match: place hosts refuse it")
    -- no menu, no pause menu
    for _, m in ipairs(F.menus) do m.inViewport = false end
    for _, s in ipairs(F.screens) do s.inViewport = false end
    for _, s in ipairs(F.pms) do s.inViewport = false end
    tick(); tick()
    ok(M.isOpen() == false and G.isOpen("pauseMenu") == false, "match: setup: no menu, no pause menu")
    -- bad values
    local VALID = "(valid: createServer, pauseMenu, match), got "
    raises(function() SC.open{ id = "mw", over = "Match" } end, SW .. "over must be a game screen name or nil " .. VALID .. "'Match'", "match: over = 'Match'")
    raises(function() SC.open{ id = "mw", over = 5 } end, SW .. "over must be a game screen name or nil " .. VALID .. "5", "match: over = 5")
    raises(function() SC.open{ id = "mw", over = "pause" } end, SW .. "over must be a game screen name or nil " .. VALID .. "'pause'", "match: over = 'pause'")
    raises(function() SC.open{ id = "mw", returnTo = {} } end, SW .. "returnTo needs over", "match: returnTo needs over")
    raises(function() SC.open{ id = "mw", over = "match", returnTo = 5 } end, SW .. "returnTo must be a widget or nil, got 5", "match: a non-widget returnTo still raises")
    -- not open: no local player, then a title-screen menu
    local NOTOPEN = SW .. "the match is not open (a window over it opens only in the lobby or in a match: no title-screen menu, a local player)"
    noPc = true
    raises(function() SC.open{ id = "mw", over = "match" } end, NOTOPEN, "match: no local player controller")
    noPc = false
    local menu = build(90)
    tick()
    raises(function() SC.open{ id = "mw", over = "match" } end, NOTOPEN, "match: a title-screen menu is up")
    menu.inViewport = false
    tick(); tick()
    ok(C.windows.mw == nil and #SC._order() == 0 and mpc.bShowMouseCursor == false, "match: refused opens made no record and no cursor change")
    -- events
    local events = {}
    local wsc = SC.watch(function(h, info) events[#events + 1] = { id = info.id, event = info.event, reason = info.reason } end)
    local function lastEvent() return events[#events] or {} end
    -- ---- open: cursor on, UI-only input, hook and tick registered once
    local loadMaps0, modes0, loops0 = #F.loadMap, #F.inputModes, #F.loops
    local W = SC.open{ id = "mw", over = "match" }
    local rec = C.windows.mw
    ok(SC.isOpen(W) and rec.over == "match" and rec.returnRef == nil, "match: a window opens with no title menu, no pause menu and no returnTo")
    ok(mpc.bShowMouseCursor == true, "match: the cursor is on while a window is open")
    ok(#F.inputModes > modes0, "match: the window took the UI-only input mode through the focus path")
    ok(#F.loadMap == loadMaps0 + 1 and #F.loops == loops0 + 1, "match: one LoadMap hook and one ticker", (#F.loadMap - loadMaps0) .. "/" .. (#F.loops - loops0))
    ok(rawequal(SC.open{ id = "mw", over = "match" }, W), "match: an open id returns its handle")
    local W2 = SC.open{ id = "mw2", over = "match" }
    ok(#F.loadMap == loadMaps0 + 1 and #F.loops == loops0 + 1, "match: a second window adds no hook and no ticker")
    ok(#F.gameOnly == 0, "match: nothing set game-only while open")
    -- ---- returnTo is accepted and ignored at close
    local rt = widget("Widget", "/Engine/Transient.Obj_rt")
    cls("/Script/UMG.Widget", "Widget")
    function rt:IsA(c) return c ~= nil and c.__isClass == "Widget" end
    local nF = 0
    function rt:SetKeyboardFocus() nF = nF + 1 end
    SC.close(W2)
    ok(not SC.isOpen(W2) and lastEvent().reason == "api" and mpc.bShowMouseCursor == true and #F.gameOnly == 0, "match: the lower window still open: the cursor stays, nothing restored")
    local W3 = SC.open{ id = "mw3", over = "match", returnTo = rt }
    ok(C.windows.mw3.returnRef ~= nil, "match: returnTo accepted (a weak handle)")
    SC.close(W3)
    ok(nF == 0 and C.windows.mw3.returnRef == nil, "match: returnTo ignored at close (no screen to hand back to), the handle freed")
    -- ---- Escape closes the last window: cursor and input back
    SC._closeById("mw", "close")
    ok(lastEvent().event == "closed" and lastEvent().id == "mw" and lastEvent().reason == "close", "match: the last window closes with reason close", lastEvent().reason)
    ok(mpc.bShowMouseCursor == false, "match: the cursor is restored to what it was before (off)")
    ok(#F.gameOnly == 1 and F.gameOnly[1].pc == mpc, "match: game-only input restored once")
    ok(#SC._openZs() == 0 and #SC._order() == 0, "match: Z and order empty")
    -- the ticker ends once no window is open
    ok(F.loops[loops0 + 1]() == true, "match: the ticker ends when no window is open here")
    -- ---- a cursor that was on stays on
    mpc.bShowMouseCursor = true
    local Wc = SC.open{ id = "mwc", over = "match" }
    SC.close(Wc)
    ok(mpc.bShowMouseCursor == true and #F.gameOnly == 2, "match: a cursor that was on before is restored on")
    -- ---- the tick runs the window tick without a menu: a window whose widget is gone is lost
    mpc.bShowMouseCursor = false
    local W5 = SC.open{ id = "mw5", over = "match" }
    kill(T.screenW("mw5"))
    tick(); tick()
    ok(not SC.isOpen(W5) and lastEvent().id == "mw5" and lastEvent().event == "lost", "match: the match tick runs the window tick (a gone widget is lost)", lastEvent().event)
    ok(mpc.bShowMouseCursor == false and #F.gameOnly == 3, "match: a lost last window gives the cursor and input back")
    -- ---- map change: the LoadMap hook closes every window (parent), touching neither input mode nor cursor
    local W6 = SC.open{ id = "mw6", over = "match" }
    local W7 = SC.open{ id = "mw7", over = "match" }
    ok(mpc.bShowMouseCursor == true, "match: setup: cursor on")
    local modes1, go1 = #F.inputModes, #F.gameOnly
    mpc.bShowMouseCursor = false -- the game set the new map's state
    mpc.world = worldB
    F.loadMap[#F.loadMap](nil, worldB)
    ok(not SC.isOpen(W6) and not SC.isOpen(W7) and lastEvent().event == "closed" and lastEvent().reason == "parent", "match: a map change closes the windows with reason parent", lastEvent().reason)
    ok(#F.inputModes == modes1 and #F.gameOnly == go1 and mpc.bShowMouseCursor == false, "match: the map change touches neither input mode nor cursor")
    ok(#SC._openZs() == 0 and #SC._order() == 0 and C.windows.mw6.returnRef == nil, "match: Z, order and handles freed")
    -- the next open on the new map starts a fresh state (the cursor value read again)
    local W8 = SC.open{ id = "mw8", over = "match" }
    SC.close(W8)
    ok(mpc.bShowMouseCursor == false and #F.gameOnly == go1 + 1, "match: a new map: opened and closed as the first time")
    -- ---- the backstop: no hook run, the controller's world changed under an open window
    local W9 = SC.open{ id = "mw9", over = "match" }
    local go2 = #F.gameOnly
    mpc.world = worldA
    mpc.bShowMouseCursor = false
    tick(); tick()
    ok(not SC.isOpen(W9) and lastEvent().reason == "parent", "match: the tick closes a window whose controller's world changed (parent)", lastEvent().reason)
    ok(#F.gameOnly == go2 and mpc.bShowMouseCursor == false, "match: and restores nothing")
    -- the controller gone
    local W10 = SC.open{ id = "mw10", over = "match" }
    local go3 = #F.gameOnly
    kill(mpc)
    tick(); tick()
    ok(not SC.isOpen(W10) and lastEvent().reason == "parent" and #F.gameOnly == go3, "match: a gone controller closes the window (parent), nothing restored")
    mpc.__alive, F.objects[mpc.__path] = true, mpc
    -- a controller replaced under the same world name (the same map reloaded) closes it too
    local W12 = SC.open{ id = "mw12", over = "match" }
    kill(mpc)
    mpc = obj({ bShowMouseCursor = false, world = worldA }, "/Game/Maps/Lobby.Lobby:PersistentLevel.PC_10")
    function mpc:IsLocalController() return true end
    function mpc:GetWorld() return self.world end
    local go4 = #F.gameOnly
    tick(); tick()
    ok(not SC.isOpen(W12) and lastEvent().reason == "parent" and #F.gameOnly == go4, "match: a replaced controller under the same world name closes the window (parent), nothing restored", lastEvent().reason)
    -- a title-screen menu appearing closes it too
    local W11 = SC.open{ id = "mw11", over = "match" }
    local menu2 = build(91)
    tick(); tick()
    ok(not SC.isOpen(W11) and lastEvent().reason == "parent", "match: a title-screen menu coming up closes the window (parent)", lastEvent().reason)
    menu2.inViewport = false
    tick(); tick()
    mpc.bShowMouseCursor = false
    -- ---- the pause menu under it: closing the last window leaves the pause menu's input as the game set it
    local pm = T.newPM(50)
    tick(); tick()
    local Wp = SC.open{ id = "mwp", over = "match" }
    ok(SC.isOpen(Wp) and C.windows.mwp.over == "match", "match: a window opens with the pause menu open (its parent is the map)")
    local goP, modesP = #F.gameOnly, #F.inputModes
    F.focus = nil
    SC.close(Wp)
    ok(#F.gameOnly == goP and G.isOpen("pauseMenu") == true, "match: the last close with the pause menu open sets no game-only input")
    ok(#F.inputModes == modesP + 1 and F.inputModes[#F.inputModes].w == pm and F.focus == pm.UI_Button_Master, "match: the pause menu gets UI-only input and RESUME's focus back (its own Escape works again)")
    pm:RemoveFromParent()
    tick(); tick()
    -- the pause menu closing does not close a match window
    local Wq = SC.open{ id = "mwq", over = "match" }
    local pm2 = T.newPM(51)
    tick(); tick()
    pm2:RemoveFromParent()
    tick(); tick()
    ok(SC.isOpen(Wq), "match: the pause menu closing does not close a window over the match")
    SC.close(Wq)
    -- a refused open registers nothing
    local lm = #F.loadMap
    raises(function() SC.open{ id = "mwz", over = "match", returnTo = 5 } end, SW .. "returnTo must be a widget or nil, got 5", "match: a refused open")
    ok(#F.loadMap == lm, "match: a refused open registers no hook")
    -- ---- windows without over, or over a game screen, are unchanged
    raises(function() SC.open{ id = "mwx" } end, SW .. "the title-screen menu is not open (windows open only over it)", "match: a plain window outside the title screen still refuses")
    raises(function() SC.open{ id = "mwx", over = "createServer" } end, SW .. "the title-screen menu is not open (windows open only over it)", "match: over createServer without a menu still refuses")
    SC.unwatch(wsc)
    FindAllOf = baseFind
    C.alive, C.isUObject, C.ref = realAlive, isUObject, cref
end
T.matchTests()
    local PM = "pauseMenu"
    local SW = "nucleus.ui.screen.open: "
    local HI = require("nucleus.ui.hints")
    local FE = require("nucleus.features")
    -- ---- the registry
    ok(C.gameScreen(PM) and C.menulessScreen(PM) and not C.keyedScreen(PM), "pause: registry: a game screen, menuless, no core keys")
    ok(not C.menulessScreen("createServer") and C.keyedScreen("createServer") and not C.menulessScreen("menu") and not C.menulessScreen(nil), "pause: registry: createServer is not menuless")
    ok(C.GAME_SCREEN_NAMES == "createServer, pauseMenu" and C.KEYED_SCREEN_NAMES == "createServer", "pause: the valid-name texts")
    ok(FE.set(FE.declared())["ui.game.pauseMenu"] and FE.set(FE.declared())["ui.screen.overPause"], "pause: features ui.game.pauseMenu and ui.screen.overPause")
    -- the title-screen menu is gone (a lobby or a match): nothing to open over
    for _, m in ipairs(F.menus) do m.inViewport = false end
    for _, s in ipairs(F.screens) do s.inViewport = false end
    tick(); tick()
    ok(M.isOpen() == false and G.isOpen(PM) == false, "pause: setup: no menu, no pause menu")
    -- ---- closed: the clean errors
    raises(function() SC.open{ id = "pw", over = PM } end, SW .. "the pauseMenu screen is not open (a window over it opens only while it is)", "pause: over while closed")
    raises(function() SC.open{ id = "pw", over = PM, returnTo = 5 } end, SW .. "returnTo must be a widget or nil, got 5", "pause: returnTo not a widget (closed)")
    raises(function() SC.open{ id = "pw", over = PM, returnTo = {} } end, SW .. "returnTo must be a widget or nil, got table", "pause: returnTo a table (closed)")
    raises(function() SC.open{ id = "pw" } end, SW .. "the title-screen menu is not open (windows open only over it)", "pause: a plain window outside the title screen still refuses")
    raises(function() SC.open{ id = "pw", over = "createServer" } end, SW .. "the title-screen menu is not open (windows open only over it)", "pause: over createServer without a menu still refuses")
    ok(C.windows.pw == nil and #SC._order() == 0, "pause: bad input made no record")
    -- ---- the hosts that bind keys refuse it
    raises(function() HI.create{ id = "hp", place = { host = PM, container = "VerticalBox_74", at = "end" }, items = { { key = "a", label = "X" } }, back = function() end } end,
        "nucleus.ui.hints.create: place.host 'pauseMenu' can't hold a hint bar (its back would meet the game's own Escape and Start close; use a window over it for key-driven UI; screens that take one: createServer)", "pause: a game hint bar refuses pauseMenu")
    -- ---- the watcher and the elements
    local wt = G.watch(PM, T.watcher("PM"))
    local tx = X.create{ id = "pmt", text = "ON PAUSE", place = { host = PM, corner = "top-right" } }
    local pm = T.newPM(1)
    ok(G.isOpen(PM) == true, "pause: isOpen once the pause menu is in the viewport")
    tick(); tick()
    ok(T.evs("PM") == "opened" and T.ev.PM[1].host == PM and rawequal(T.ev.PM[1].screen, pm), "pause: opened once, with the screen", T.evs("PM"))
    ok(T.inCanvas(pm, "pmt") ~= nil and T.countIn(pm, "pmt") == 1, "pause: the element is in its root canvas, once")
    ok(hookCount("UI_NuclearPause") == 0, "pause: no hook on the pause menu's class")
    -- ---- a window over it, with returnTo
    local events = {}
    local wsc = SC.watch(function(h, info) events[#events + 1] = { id = info.id, event = info.event, reason = info.reason } end)
    local function lastEvent() return events[#events] or {} end
    local resume = pm.UI_Button_Master
    local isUObject, cref = C.isUObject, C.ref
    C.isUObject = function(v) return type(v) == "table" and v.__addr ~= nil end
    C.ref = function(o) if type(o) ~= "table" or not o.__alive then error("ref: address is not a live UObject", 0) end return ref(o) end
    cls("/Script/UMG.Widget", "Widget"); cls("/Script/UMG.UserWidget", "UserWidget")
    function resume:IsA(c) return c ~= nil and (c.__isClass == "Widget" or c.__isClass == "UserWidget") end
    -- the window ticker: not registered by a refused open, and a raising G._ticker leaves no flag (the next open tries again)
    do
        local realTicker, regs, boom = G._ticker, 0, true
        G._ticker = function(h, f) if boom then error("ticker boom", 0) end regs = regs + 1 return realTicker(h, f) end
        raises(function() SC.open{ id = "pwv", over = PM, returnTo = 5 } end, SW .. "returnTo must be a widget or nil, got 5", "pause: a refused open")
        ok(regs == 0, "pause: a refused open registers no ticker")
        local Wb = SC.open{ id = "pwb", over = PM }
        ok(SC.isOpen(Wb) and regs == 0 and countLogs("WARN ticking the windows over the pauseMenu screen failed: ticker boom") == 1, "pause: a raising G._ticker: the open still works, one WARN, nothing registered")
        SC.close(Wb)
        boom = false
        local Wc = SC.open{ id = "pwb", over = PM }
        ok(regs == 1, "pause: the next open registers the ticker (the flag was not set by the failure)", regs)
        SC.close(Wc)
        Wc = SC.open{ id = "pwb", over = PM }
        ok(regs == 1, "pause: and only once", regs)
        SC.close(Wc)
        G._ticker = realTicker
    end
    local modes = #F.inputModes
    local W = SC.open{ id = "pw", over = PM, returnTo = resume }
    local rec = C.windows.pw
    ok(SC.isOpen(W) and rec.over == PM and rec.returnRef ~= nil and handles[rec.returnRef] == resume, "pause: a window opens over it with no title menu; returnTo is a weak handle")
    ok(M.isOpen() == false, "pause: still no title menu")
    local top = F.inputModes[#F.inputModes]
    ok(#F.inputModes > modes and top and top.w ~= nil, "pause: the window took the input mode (UI-only) while the pause menu is live")
    ok(rawequal(SC.open{ id = "pw", over = PM }, W), "pause: an open id returns its handle")
    -- Escape / B / BACK: reason close, the pause menu stays open, focus on returnTo
    F.focus = nil
    SC._closeById("pw", "close")
    ok(lastEvent().event == "closed" and lastEvent().reason == "close" and G.isOpen(PM) == true, "pause: Escape closes the window (reason close), the pause menu stays")
    ok(F.focus == resume and SC.stats().returned == "returnTo", "pause: focus on returnTo", tostring(SC.stats().returned))
    ok(F.inputModes[#F.inputModes].w == pm, "pause: input mode UI-only on the pause menu itself")
    -- no returnTo: RESUME
    local W2 = SC.open{ id = "pw2", over = PM }
    F.focus = nil
    SC.close(W2)
    ok(lastEvent().reason == "api" and F.focus == resume and SC.stats().returned == "resume", "pause: no returnTo: focus on RESUME", tostring(SC.stats().returned))
    ok(countLogs("window 'pw2': returnTo") == 0, "pause: no returnTo, no WARN")
    -- RESUME can't take focus: the pause menu itself
    resume.takesFocus = false
    local W3 = SC.open{ id = "pw3", over = PM }
    F.focus = nil
    SC.close(W3)
    ok(F.focus == pm and SC.stats().returned == "screen", "pause: RESUME can't take focus: the pause menu", tostring(SC.stats().returned))
    resume.takesFocus = nil
    -- returnTo that can't take focus: RESUME, one WARN
    local oth = obj({ __class = "Widget" }, "/Engine/Transient.Other_62")
    function oth:IsA(c) return c ~= nil and c.__isClass == "Widget" end
    function oth:SetKeyboardFocus() end
    function oth:HasKeyboardFocus() return false end
    local W4 = SC.open{ id = "pw4", over = PM, returnTo = oth }
    F.focus = nil
    SC.close(W4)
    ok(F.focus == resume and SC.stats().returned == "resume" and countLogs("WARN window 'pw4': returnTo did not take focus; focus went to the pauseMenu screen") == 1,
        "pause: returnTo without focus: RESUME and one WARN", tostring(SC.stats().returned))
    -- ---- the tick runs without the title menu: a window whose widget is gone is lost
    local W5 = SC.open{ id = "pw5", over = PM }
    local w5 = T.screenW("pw5")
    kill(w5)
    tick(); tick()
    ok(not SC.isOpen(W5) and lastEvent().id == "pw5" and lastEvent().event == "lost", "pause: the window tick runs on the pause menu's ticker (no title menu)", lastEvent().event)
    -- ---- the pause menu closing closes the windows over it (parent); core touches no input mode and no focus
    local W6 = SC.open{ id = "pw6", over = PM, returnTo = resume }
    local W7 = SC.open{ id = "pw7", over = PM }
    local nModes = #F.inputModes
    F.focus = "game"
    pm:RemoveFromParent()
    tick(); tick()
    ok(not SC.isOpen(W6) and not SC.isOpen(W7) and lastEvent().event == "closed" and lastEvent().reason == "parent", "pause: the pause menu closing closes the windows (parent)", lastEvent().reason)
    ok(#F.inputModes == nModes and F.focus == "game", "pause: no input mode and no focus set once the pause menu is gone", #F.inputModes - nModes)
    ok(C.windows.pw6.returnRef == nil and #SC._openZs() == 0, "pause: the handles and Z freed")
    ok(T.evs("PM") == "opened,closed", "pause: watcher: closed", T.evs("PM"))
    -- ---- reopen: a fresh opened with new widgets, the element again; a lost closes the windows too
    local pm2 = T.newPM(2)
    tick(); tick()
    ok(T.evs("PM") == "opened,closed,opened" and T.countIn(pm2, "pmt") == 1, "pause: reopen: opened again, a new widget in the new screen, no duplicates", T.evs("PM"))
    local W8 = SC.open{ id = "pw8", over = PM }
    kill(pm2)
    tick(); tick()
    ok(not SC.isOpen(W8) and lastEvent().reason == "parent", "pause: a lost pause menu closes the window (parent)", lastEvent().reason)
    -- ---- the delayed RESUME focus: the window takes focus back at 250 ms and 700 ms while it is the top one
    local pm3 = T.newPM(3)
    tick(); tick()
    local sched = {}
    local oldSched = ExecuteInGameThreadWithDelay
    ExecuteInGameThreadWithDelay = function(ms, f) sched[#sched + 1] = { ms = ms, f = f } end
    local W9 = SC.open{ id = "pw9", over = PM }
    local run = {}
    for _, e in ipairs(sched) do if e.ms == 250 or e.ms == 700 then run[#run + 1] = e end end
    ok(#run == 2, "pause: two focus checks scheduled (250 ms, 700 ms)", #run)
    local w9 = T.screenW("pw9")
    w9.HasKeyboardFocus = function() return false end -- the game's RESUME focus took it
    local n1 = #F.inputModes
    for _, e in ipairs(run) do e.f() end
    ok(#F.inputModes > n1, "pause: the window took focus back after the game's delayed RESUME focus")
    w9.HasKeyboardFocus = function() return true end
    local n2 = #F.inputModes
    for _, e in ipairs(run) do e.f() end
    ok(#F.inputModes == n2, "pause: a window that holds focus is left alone")
    SC.close(W9)
    local n3 = #F.inputModes
    for _, e in ipairs(run) do e.f() end
    ok(#F.inputModes == n3, "pause: a closed window's checks do nothing")
    ExecuteInGameThreadWithDelay = oldSched
    -- ---- a window over createServer is unchanged: it still needs the title menu
    raises(function() SC.open{ id = "pwx", over = "createServer" } end, SW .. "the title-screen menu is not open (windows open only over it)", "pause: createServer windows unchanged")
    SC.unwatch(wsc)
    G.unwatch(wt)
    C.isUObject, C.ref = isUObject, cref
end
T.pauseTests()

print(string.format("game_test: %d passed, %d failed", pass, failN))
if failN > 0 then os.exit(1) end
