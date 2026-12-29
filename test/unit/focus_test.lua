-- Unit tests for core story 27 (core 0.12.0, UI-12): a window's card (the hug rule at 1280x720, 1920x1080 and
-- 3440x1440, the clamp), BACK, the "compact" gap, and keyboard and gamepad focus (lines, Up/Down/Left/Right, a choice's
-- and a slider's adjust, Accept, Back, removal and return, the UI tick, hook noise), outside the game. The fake engine
-- is controls_test.lua's (a live title-screen menu with a window over it, core's controls), plus keyboard focus, the
-- card's parts and the window's key variables. The in-game proof is run.ps1 -Scenario menu (the kb-* cases, KFOCUS).
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/focus_test.lua  (here: MiKTeX's texlua)
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."

package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.12.0", floor = "0.1.0" } end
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
    function w:SetBackgroundMaterial(m, r, g, b, a, p) self.mat = m; self.matTint = { r, g, b, a }; self.pad = p; self.box = nil end
    function w:SetBackgroundSolid() self.mat = nil; self.box = nil end
    -- UI design system story 2's setters (CoreGen): recorded; the Box ones draw like the Image ones they replace
    -- (the Image and solid setters clear the recorded Box; the Box ones forward, then record it)
    function w:SetBackgroundBox(m, r, g, b, a, p, sx, sy, mg) local x = self:SetBackgroundMaterial(m, r, g, b, a, p); self.box = { sx, sy, mg }; return x end
    function w:SetMaterialsBox(n, h, r, g, b, a, l, t, rr, bb, mh, sx, sy, mg) local x = self:SetMaterials(n, h, r, g, b, a, l, t, rr, bb, mh); self.matBox = { sx, sy, mg }; return x end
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
    function w:SetColors(...) self.colors = { ... }; self.matBox = nil end
    function w:SetMaterials(n, h, ...) self.mats = { n, h, ... }; self.matBox = nil end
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
    if c == "WBP_NucleusRow_C" and not F.noSelBar then -- story 39: the row Blueprint's SelBar image (hidden)
        local b = obj({ vis = 2, calls = 0 }, w.__path .. ".WidgetTree.SelBar")
        function b:SetVisibility(v) self.vis = v; self.calls = self.calls + 1 end
        function b:GetVisibility() return self.vis end
        function b:SetColorAndOpacity(col) self.col = col end
        function b:SetDesiredSizeOverride(sz) self.size = sz end
        w.SelBar = b
    end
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
-- Core story 30: the material library; an instance records its parent and vector parameters. F.midFail: "create"
-- (throws), "nil" (returns nothing) or "set" (SetVectorParameterValue throws).
F.mids = {}
obj({ CreateDynamicMaterialInstance = function(_, wc, parent, name, flags)
    if F.midFail == "create" then error("CreateDynamicMaterialInstance: boom") end
    if F.midFail == "nil" then return INVALID end
    local mi = obj({ __class = "MaterialInstanceDynamic", Parent = parent, params = {}, wc = wc, name = name, flags = flags,
        SetVectorParameterValue = function(self, n, c)
            if F.midFail == "set" then error("SetVectorParameterValue: boom") end
            self.params[n] = c
        end })
    F.mids[#F.mids + 1] = mi
    return mi
end }, "/Script/Engine.Default__KismetMaterialLibrary")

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
-- UI design system story 1: nightmare (the default) draws none of the Nucleus additions (the focused-row band and the
-- focus chip are alpha 0, the chip pad 0). The blocks of core stories 28-42 below prove those code paths in the game
-- look, so they run with nightmare's additions visible: the band as before, the chip in the polar-night accent with its
-- derived ink (the token values). The theme blocks at the end put nightmare back and prove each theme.
T.NM = theme.themes.nightmare
T.saved = {}
for k, v in pairs(T.NM) do T.saved[k] = v end
do
    local NU = theme.themes["polar-night"]
    local function cp(c) return { r = c.r, g = c.g, b = c.b, a = c.a } end
    T.NM.focusRowTint = { r = 1, g = 1, b = 1, a = 1 }
    T.NM.focusRowColors = { CinematicBaseColor = { r = 0.10, g = 0.012, b = 0.006, a = 1 }, CinematicWearColor = { r = 0.16, g = 0.02, b = 0.01, a = 1 } }
    T.NM.focusChipTint = { r = 1, g = 1, b = 1, a = 1 }
    T.NM.focusChipColor = cp(NU.color.accent)
    T.NM.focusChipColors = { CinematicBaseColor = cp(NU.color.accent), CinematicWearColor = cp(NU.color.accent) }
    T.NM.focusChipSolid = cp(NU.color.accent)
    T.NM.focusChipInk = cp(NU.color.accentInk)
    T.NM.focusChipPad = 4
    T.NM.selectionTint = { r = 1, g = 1, b = 1, a = 0.52 } -- the selection face in the strip's tint, as these blocks measured
    T.NM.checkboxSize = 28      -- the checkbox before story 1 (nightmare's is the Settings menu's 22)
    T.NM.checkboxTints = false  -- its colours the game's text / text hover (nightmare's are the Settings menu's six tints)
end
function T.restoreNightmare() for k, v in pairs(T.saved) do T.NM[k] = v end end
T.IMAGECLASS = cls("/Game/Mods/Nucleus/WBP_NucleusImage.WBP_NucleusImage_C")
-- An inner widget (a text's Text and Background, a button's Btn, Box, Label, IconGap, an image's Img).
function T.inner(vis)
    local i = { vis = vis, tip = "", calls = 0 }
    function i:SetVisibility(v) self.vis = v; self.calls = self.calls + 1 end
    function i:SetToolTipText(t) self.tip = t.s; self.calls = self.calls + 1 end
    function i:SetTextOverflowPolicy(p) self.policy = p; self.calls = self.calls + 1 end
    function i:SetClipping(c) self.clip = c; self.calls = self.calls + 1 end
    -- Mod Manager v2 story 9 (UI-18): a text's minimum width and justification
    function i:SetMinDesiredWidth(v) self.minW = v; self.calls = self.calls + 1 end
    function i:SetJustification(j) self.just = j; self.calls = self.calls + 1 end
    function i:SetWidthOverride(v) self.wo = v end
    function i:SetHeightOverride(v) self.ho = v end
    function i:ClearWidthOverride() self.wo = nil end
    function i:ClearHeightOverride() self.ho = nil end
    -- core story 39: a render scale (a button's Btn and Content); throwScale makes it raise
    function i:SetRenderScale(v)
        if self.throwScale then error("SetRenderScale: boom") end
        self.scale = { v.X, v.Y }; self.scaleCalls = (self.scaleCalls or 0) + 1
    end
    return i
end
function T.decorate(w)
    if w.__class == "WBP_NucleusText_C" then
        w.Text, w.Background = T.inner(4), T.inner(3) -- the generator's: Background HitTestInvisible, Text SelfHitTestInvisible
        w.Text.policy, w.Text.clip = 0, 0
    elseif w.__class == "WBP_NucleusButton_C" then
        w.Btn, w.Box, w.Label, w.IconGap, w.Content = T.inner(0), T.inner(4), T.inner(3), T.inner(1), T.inner(3)
        function w:SetIcon(t, W, H) self.icon = { t, W, H } end
        function w:ClearIcon() self.icon = nil; self.cleared = (self.cleared or 0) + 1 end
        function w:SetContentColors(...) self.content = { ... } end
        -- core story 42: the box behind the icon (show, r, g, b, a), its calls counted
        function w:SetIconBack(...) self.back = { ... }; self.backCalls = (self.backCalls or 0) + 1 end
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


-- ---------------------------------------------------------------- story 4: the controls' widgets, the template, the modules
local CK = require("nucleus.ui.checkbox")
local CH = require("nucleus.ui.choice")
local SL = require("nucleus.ui.slider")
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
function T.fire(sub, w) clock = clock + 300000; fireHook(sub, w) end
T.CLICK, T.PREV, T.NEXT = "WBP_NucleusButton_C:Nucleus_OnClicked", "WBP_NucleusChoice_C:Nucleus_OnPrev", "WBP_NucleusChoice_C:Nucleus_OnNext"
T.END, T.COMMIT = "WBP_NucleusSlider_C:Nucleus_OnSliderEnd", "WBP_NucleusSlider_C:Nucleus_OnSliderCommit"
T.TICKED = "/Game/Graphics/MainMenu/Textures/checkbox_ticked.checkbox_ticked"
T.UNTICKED = "/Game/Graphics/MainMenu/Textures/checkbox_unticked.checkbox_unticked"
function T.iconPath(w) return w.icon and w.icon[1] and w.icon[1].__path end
T.log = {} -- onChange calls: { id, h, a, b }
function T.rec(id) return function(h, a, b) T.log[#T.log + 1] = { id = id, h = h, a = a, b = b } end end
function T.ncalls(id) local n = 0 for _, e in ipairs(T.log) do if e.id == id then n = n + 1 end end return n end
function T.last(id) for i = #T.log, 1, -1 do if T.log[i].id == id then return T.log[i] end end end
function T.count() local n = 0 for _ in pairs(C.els) do n = n + 1 end return n end
function T.bad(fn, text, name)
    local before = T.count()
    raises(fn, text, name)
    ok(T.count() == before, name .. ": nothing created")
end

-- ---------------------------------------------------------------- a live title-screen menu and a window
local mt = X.create{ id = "mt", text = "menu", place = { host = "menu", corner = "top-right" } }
build(1)
tick(); tick()
ok(M.isOpen() and X.isShown(mt), "setup: the menu is open")
T.W = SC.open{ id = "W" }
T.list = LS.create{ id = "lst", place = { screen = T.W, absolute = { anchor = "center", x = 0, y = 0 } }, size = { 700, 500 } }
T.row = RS.create{ id = "row", place = { list = T.list } }

-- ---------------------------------------------------------------- core story 27: the focus fakes
-- Keyboard focus: one widget at a time (F.focus). A button's inner Btn, a choice's and a slider's own widget, and the
-- window take it; SetFocusLook is recorded; the window's card parts (Card, Inner) record their calls; the viewport is
-- the VM's 1280x720 at scale 1 unless a test changes it.
local FO = require("nucleus.ui.focus")
FO._noChip = true -- core story 39: the blocks before story 39's prove their looks without the focus chip
local theme27 = require("nucleus.ui.theme")
T.vp = { w = 1280, h = 720, scale = 1 }
obj({ GetViewportSize = function() return vec(T.vp.w, T.vp.h) end, GetViewportScale = function() return T.vp.scale end },
    "/Script/UMG.Default__WidgetLayoutLibrary")
local function focusable(o)
    o.__alive = o.__alive == nil and true or o.__alive
    function o:SetKeyboardFocus() F.focus = self end
    function o:HasKeyboardFocus() return F.focus == self end
    return o
end
do
    local WBL = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
    local base = WBL.Create
    WBL.Create = function(self, world, c, owner)
        local w = base(self, world, c, owner)
        if w.__class == "WBP_NucleusButton_C" then
            focusable(w.Btn)
            w.Btn.__addr = w.__addr + 1
            function w:SetFocusLook(on) self.focusLook = on; self.looks = (self.looks or 0) + 1 end
        elseif w.__class == "WBP_NucleusChoice_C" or w.__class == "WBP_NucleusSlider_C" then
            focusable(w)
            function w:SetFocusLook(on) self.focusLook = on; self.looks = (self.looks or 0) + 1 end
        elseif w.__class == "WBP_NucleusScreen_C" then
            focusable(w)
            w.Card = { SetBrushColor = function(s, col) s.color = col end, SetPadding = function(s, m) s.padding = m end }
            w.Inner = { SetWidthOverride = function(s, v) s.w = v; s.calls = (s.calls or 0) + 1 end, SetHeightOverride = function(s, v) s.h = v end }
            w.NavDir, w.NavAction, w.NavHandled = 7, 3, false
            function w:HasFocusedDescendants()
                local f = F.focus
                local n = 0
                while f and n < 8 do
                    if f == self then return true end
                    f = f.parent or (f.owner and f.owner.parent) or nil
                    n = n + 1
                end
                return false
            end
        elseif w.__class == "WBP_NucleusList_C" then
            w.Scroll.into = {}
            function w.Scroll:ScrollWidgetIntoView(target, anim, dest, pad) self.into[#self.into + 1] = { target = target, anim = anim, dest = dest, pad = pad } end
        end
        if w.Btn then w.Btn.owner = w end
        return w
    end
end
local NAV = "WBP_NucleusScreen_C:Nucleus_OnNav"
-- Presses a key on the window: the Blueprint sets NavDir / NavAction, NavHandled false, calls <Core>_OnNav (the hooks
-- run), then returns Handled iff NavHandled.
function T.key(w, dir, act)
    w.NavDir, w.NavAction, w.NavHandled = dir, act, false
    fireHook(NAV, w)
    return w.NavHandled
end
local D, A = FO.DIR, FO.ACT
local INV_DIR, INV_ACT = 7, 3
function T.screenOf(id)
    for _, o in pairs(handles) do if type(o) == "table" and o.__class == "WBP_NucleusScreen_C" and o.tag:find("#screen:" .. id, 1, true) and o.__alive then return o end end
    return nil
end
function T.focusedId(w) return SC.stats().focus end
function T.btn(id) local w = T.tagged(id) return w and w.Btn end
function T.agree(id)
    local el = C.els[id]
    local t = el and FO._targetOf(el)
    return SC.stats().focus == id and t ~= nil and F.focus == t
end

-- ---------------------------------------------------------------- pure: the hug rule at the three viewports
do
    local SG = theme27.window.stackGap
    -- a title (top-left), a list (top-left, below it), BACK (bottom-left), two buttons (bottom-right)
    local items = {
        { corner = "top-left", inset = 16, gap = 16, offset = { x = 0, y = 0 }, w = 300, h = 40 },
        { corner = "top-left", inset = 16, gap = 16, offset = { x = 0, y = 0 }, w = 700, h = 420 },
        { corner = "bottom-left", inset = 16, gap = 16, offset = { x = 0, y = 0 }, w = 90, h = 44 },
        { corner = "bottom-right", inset = 16, gap = 16, offset = { x = 0, y = 0 }, w = 120, h = 44 },
        { corner = "bottom-right", inset = 16, gap = 16, offset = { x = 0, y = 0 }, w = 120, h = 44 },
    }
    local W, H = SC._hug(items, SG)
    -- the list spans the width, so the bottom-right buttons (diagonal to it) go below it, not over its lower right
    ok(W == 716 and H == (16 + 40 + 16 + 420) + SG + (16 + 44 + 16 + 44), "hug: width from the widest stack, height from the list plus the gap plus the bottom-right stack", W .. "x" .. H)
    local W2 = SC._hug({ { absolute = { anchor = "top-left", x = 360, y = 40 }, w = 560, h = 30 } }, SG)
    ok(W2 == 920, "hug: an absolute element at top-left needs x + w", W2)
    local W3, H3 = SC._hug({ { absolute = { anchor = "center", x = -20, y = 10 }, w = 600, h = 400 } }, SG)
    ok(W3 == 640 and H3 == 420, "hug: a centred absolute element needs w + 2|x|", W3 .. "x" .. H3)
    local W4 = SC._hug({ { corner = "top-left", inset = 16, gap = 16, offset = { x = 0, y = 0 }, w = 100, h = 10 },
        { corner = "top-right", inset = 16, gap = 16, offset = { x = 0, y = 0 }, w = 100, h = 10 } }, SG)
    ok(W4 == 116 + SG + 116, "hug: two stacks side by side add up, a gap between", W4)
    ok(select(1, SC._hug({}, SG)) == 0, "hug: nothing, nothing")
    -- diagonal stacks that fit neither side by side nor one above the other: one goes above the other (BACK under a
    -- top-right list, not over it)
    local W5, H5 = SC._hug({ { corner = "top-right", inset = 16, gap = 16, offset = { x = 0, y = 0 }, w = 600, h = 300 },
        { corner = "bottom-left", inset = 16, gap = 16, offset = { x = 0, y = 0 }, w = 90, h = 44 } }, SG)
    ok(W5 == 616 and H5 == 316 + SG + 60, "hug: a top-right list and BACK bottom-left: BACK below the list", W5 .. "x" .. H5)
    local W6, H6 = SC._hug({ { corner = "top-left", inset = 16, gap = 16, offset = { x = 0, y = 0 }, w = 600, h = 300 },
        { corner = "bottom-right", inset = 16, gap = 16, offset = { x = 0, y = 0 }, w = 90, h = 44 } }, SG)
    ok(W6 == 616 and H6 == 316 + SG + 60, "hug: a top-left list and a bottom-right button: the button below the list", W6 .. "x" .. H6)
    local W7, H7 = SC._hug({ { corner = "top-left", inset = 16, gap = 16, offset = { x = 0, y = 0 }, w = 100, h = 300 },
        { corner = "top-right", inset = 16, gap = 16, offset = { x = 0, y = 0 }, w = 500, h = 400 },
        { corner = "bottom-right", inset = 16, gap = 16, offset = { x = 0, y = 0 }, w = 90, h = 44 } }, SG)
    ok(W7 == 116 + SG + 516 and H7 == 416 + SG + 60, "hug: diagonal stacks side by side already: the height only from the column sums", W7 .. "x" .. H7)
    for _, vp in ipairs({ { 1280, 720, 1 }, { 1920, 1080, 1 }, { 3440, 1440, 1440 / 1080 } }) do
        local vw, vh = vp[1] / vp[3], vp[2] / vp[3]
        local w, h, clamped = SC._clamp(W, H, vw, vh, theme27.window.padding, theme27.window.margin)
        local fits = W + 2 * 24 <= vw - 64 and H + 2 * 24 <= vh - 64
        ok(clamped == not fits and w <= vw - 64 - 48 and h <= vh - 64 - 48 and (fits and w == W and h == H or not fits),
            string.format("hug at %dx%d: %s", vp[1], vp[2], fits and "fits unclamped" or "clamped to the viewport less 64"), w .. "x" .. h)
        local cw, ch, c2 = SC._clamp(4000, 300, vw, vh, 24, 32)
        ok(c2 and cw == vw - 64 - 48 and ch == 300, string.format("oversized at %dx%d: a 4000-wide list clamps to the viewport - 64", vp[1], vp[2]), cw)
    end
end

-- ---------------------------------------------------------------- pure: moves and recovery
do
    local a, b, c, d, e = { id = "a" }, { id = "b" }, { id = "c" }, { id = "d" }, { id = "back" }
    local lines = { { els = { a, b }, owner = "r1" }, { els = { c }, owner = nil }, { els = { d, a, b }, owner = "r3" }, { els = { e }, owner = "#back" } }
    ok(select(1, FO.move(lines, 1, 2, D.down)) == 2 and select(2, FO.move(lines, 1, 2, D.down)) == 1, "move: Down to a shorter line clamps the column")
    ok(select(2, FO.move(lines, 2, 1, D.down)) == 1, "move: Down keeps the nearest column")
    ok(select(1, FO.move(lines, 4, 1, D.down)) == 4, "move: Down at Back stays (no wrap)")
    ok(select(1, FO.move(lines, 1, 1, D.up)) == 1, "move: Up at the first line stays")
    ok(select(2, FO.move(lines, 3, 3, D.right)) == 3 and select(2, FO.move(lines, 3, 1, D.left)) == 1, "move: Left / Right stop at the line's ends")
    ok(select(1, FO.move(lines, 2, 1, D.next)) == 3 and select(1, FO.move(lines, 2, 1, D.previous)) == 1, "move: Next / Previous are Down / Up")
    ok(FO.recover(lines, { li = 1, ci = 3, owner = "r3" }) == b and FO.recover(lines, { li = 1, ci = 9, owner = "r1" }) == b, "recover: its row is still there: the nearest in it")
    ok(FO.recover(lines, { li = 2, ci = 1 }) == c, "recover: a lone button gone: the line now at its index (the next)")
    ok(FO.recover(lines, { li = 9, ci = 1 }) == e, "recover: past the end: the previous line (Back)")
    ok(FO.recover({}, { li = 1, ci = 1 }) == nil, "recover: nothing focusable: nil")
end

-- ---------------------------------------------------------------- a live window: lines, keys, adjust, Back
T.W2 = SC.open{ id = "K" }
local wk = T.screenOf("K")
tick() -- the poll registers the key hook
ok(hookCount("Nucleus_OnNav") == 1, "keys: one hook on <Core>_OnNav, registered from the poll", hookCount("Nucleus_OnNav"))
-- UI design system story 2 (G2): nightmare's card is M_NN_WornPanel1 as a Box 128 x 128, margin 0.22, white at alpha 1
ok(wk.cardBox and wk.cardBox[1] == F.assets["/Game/Graphics/MainMenu/Styles/Remaster/M_NN_WornPanel1.M_NN_WornPanel1"]
    and wk.cardBox[2] == 1 and wk.cardBox[5] == 1 and wk.cardBox[6] == 128 and wk.cardBox[7] == 128 and T.near(wk.cardBox[8], 0.22)
    and wk.Card.color == nil and wk.Card.padding.Left == 24, "card: the game look's worn panel (a 9-slice Box), padding 24")
local L1 = LS.create{ id = "kl", place = { screen = T.W2, corner = "top-left" }, size = { 600, 300 } }
local rowsK, toggles, gears = {}, {}, {}
for i = 1, 3 do
    rowsK[i] = RS.create{ id = "kr" .. i, place = { list = L1 } }
    toggles[i] = B.create{ id = "kt" .. i, label = "T" .. i, place = { row = rowsK[i] }, onClick = T.rec("kt" .. i) }
    X.create{ id = "kx" .. i, text = "name", place = { row = rowsK[i], fill = 4 } }
    gears[i] = B.create{ id = "kg" .. i, label = "G" .. i, place = { row = rowsK[i] }, onClick = T.rec("kg" .. i) }
end
local kch = CH.create{ id = "kch", options = { "LOW", "MID", "HIGH" }, selected = 1, place = { screen = T.W2, corner = "top-right" }, onChange = T.rec("kch") }
local ksl = SL.create{ id = "ksl", min = 0, max = 10, step = 1, defaultValue = 5, place = { screen = T.W2, corner = "top-right" }, onChange = T.rec("ksl") }
local lines = FO.lines(C.windowHost("K"), "#close:K")
local function ids(l) local o = {} for _, e in ipairs(l.els) do o[#o + 1] = e.id end return table.concat(o, "|") end
ok(#lines == 6 and ids(lines[1]) == "kt1|kg1" and ids(lines[3]) == "kt3|kg3" and ids(lines[4]) == "kch" and ids(lines[5]) == "ksl" and ids(lines[6]) == "#close:K",
    "lines: one per row (focusables left to right, text skipped), then the window's own, then Back", #lines)
ok(wk.Inner.w and wk.Inner.w >= 600 and wk.Inner.h > 300, "card: re-fitted as elements joined", wk.Inner.w)
-- re-open so the first line gets focus on open
SC.close(T.W2)
T.W2 = SC.open{ id = "K" }
wk = T.screenOf("K")
ok(T.agree("kt1") and T.tagged("kt1").focusLook == true, "open: focus on the first row's first focusable, highlighted", SC.stats().focus)
ok(T.key(wk, D.down, INV_ACT) and T.agree("kt2"), "Down: the next line, same column")
ok(T.key(wk, D.right, INV_ACT) and T.agree("kg2") and T.tagged("kt2").focusLook == false and T.tagged("kg2").focusLook == true, "Right: the gear; the text is skipped; the look moves")
ok(T.key(wk, D.right, INV_ACT) and T.agree("kg2"), "Right at the line's end: stays")
ok(T.key(wk, D.left, INV_ACT) and T.agree("kt2"), "Left: back to the toggle")
ok(T.key(wk, D.up, INV_ACT) and T.key(wk, D.up, INV_ACT) and T.agree("kt1"), "Up twice: the first line, stays there")
local lw = T.tagged("kl")
ok(#lw.Scroll.into >= 1 and lw.Scroll.into[#lw.Scroll.into].target == T.tagged("kr1") and lw.Scroll.into[#lw.Scroll.into].anim == false, "scroll: the focused row is scrolled into view, no animation")
-- down to the choice
T.key(wk, D.down, INV_ACT); T.key(wk, D.down, INV_ACT); T.key(wk, D.down, INV_ACT)
ok(T.agree("kch") and T.tagged("kch").focusLook == true, "Down: from the last row to the choice (its own widget)")
clock = clock + 300000
ok(T.key(wk, D.right, INV_ACT) and CH.get(kch) == 2 and T.ncalls("kch") == 1 and T.agree("kch"), "Right on a choice: the next option, onChange once, focus stays")
clock = clock + 300000
T.key(wk, D.right, INV_ACT); clock = clock + 300000
ok(T.key(wk, D.right, INV_ACT) and CH.get(kch) == 3 and T.ncalls("kch") == 2, "Right on a choice at its end: inert, no onChange")
ok(T.key(wk, INV_DIR, A.accept) and CH.get(kch) == 3 and T.agree("kch"), "Accept on a choice: Handled, nothing changes")
T.key(wk, D.down, INV_ACT)
ok(T.agree("ksl"), "Down: the slider")
ok(T.key(wk, D.right, INV_ACT) and SL.get(ksl) == 6 and T.ncalls("ksl") == 1, "Right on a Default slider: defaultValue + step, onChange once", SL.get(ksl))
ok(T.key(wk, D.left, INV_ACT) and T.key(wk, D.left, INV_ACT) and SL.get(ksl) == 4 and T.ncalls("ksl") == 3, "Left twice: value - step each, onChange each")
SL.set(ksl, 10)
ok(T.key(wk, D.right, INV_ACT) and SL.get(ksl) == 10 and T.ncalls("ksl") == 3, "Right at max: clamped, no onChange")
T.key(wk, D.down, INV_ACT)
ok(T.agree("#close:K"), "Down: Back is the last line")
ok(T.key(wk, D.down, INV_ACT) and T.agree("#close:K"), "Down at Back: stays (Handled)")
-- Accept on a focused Button is the Button's own click (the hook): onClick once
T.key(wk, D.up, INV_ACT); T.key(wk, D.up, INV_ACT); T.key(wk, D.up, INV_ACT)
ok(T.agree("kt3"), "Up from Back: the last row, nearest column")
T.fire(T.CLICK, T.tagged("kt3"))
ok(T.ncalls("kt3") == 1, "Enter / A on a focused button (its Button clicks): onClick once")
-- a mouse click moves the model's focus
T.fire(T.CLICK, T.tagged("kg1"))
ok(SC.stats().focus == "kg1" and T.tagged("kg1").focusLook == true and T.tagged("kt3").focusLook == false, "a mouse click moves the model's focus there")
F.focus = T.tagged("kg1").Btn
-- a click on a choice's arrow or a slider's drag end moves the focus there, keyboard focus included (their arrows and
-- bar aren't focusable, so Slate's focus would stay on the button)
tick() -- the poll registers the choice's and the slider's hooks
T.fire(T.PREV, T.tagged("kch"))
ok(T.agree("kch") and T.tagged("kch").focusLook == true and T.tagged("kg1").focusLook == false, "a click on a choice's arrow: the focus (model and keyboard) on the choice", SC.stats().focus)
ok(T.key(wk, D.down, INV_ACT) and T.agree("ksl"), "Down after that click: from the choice to the slider", SC.stats().focus)
T.fire(T.CLICK, T.tagged("kg1"))
T.fire(T.END, T.tagged("ksl"))
ok(T.agree("ksl") and T.tagged("kg1").focusLook == false, "a slider's drag end: the focus on the slider", SC.stats().focus)
-- a focused choice or slider disabled: focus handed on at once (before any tick)
SL.setEnabled(ksl, false)
ok(T.agree("#close:K"), "a focused slider disabled: the line now at its index (Back)", SC.stats().focus)
SL.setEnabled(ksl, true)
T.fire(T.NEXT, T.tagged("kch"))
CH.setEnabled(kch, false)
ok(T.agree("ksl"), "a focused choice disabled: the line now at its index (the slider)", SC.stats().focus)
CH.setEnabled(kch, true)
T.fire(T.CLICK, T.tagged("kg1"))
F.focus = T.tagged("kg1").Btn
-- the focused element removed, hidden, disabled
B.setEnabled(gears[1], false)
ok(T.agree("kt1"), "disabled: focus to the nearest in its line", SC.stats().focus)
B.setVisible(toggles[1], false)
ok(T.agree("kt2"), "hidden (its line now empty): the line at its index (the next)", SC.stats().focus)
B.remove(toggles[2])
ok(T.agree("kg2"), "removed: the nearest in its row", SC.stats().focus)
B.setEnabled(gears[1], true); B.setVisible(toggles[1], true)

-- ---------------------------------------------------------------- Escape / B, stacked windows, focus return
T.key(wk, D.down, INV_ACT)
local remembered = SC.stats().focus
local W3 = SC.open{ id = "K2" }
local wk2 = T.screenOf("K2")
ok(T.agree("#close:K2"), "a second window: focus on its only focusable (Back)")
ok(T.key(wk, D.down, INV_ACT) and T.agree("#close:K2"), "a key on the window below: Handled, focus back to the top window")
local closedWith = nil
local tok = SC.watch(function(_, info) if info.event == "closed" then closedWith = info.id .. ":" .. tostring(info.reason) end end)
ok(T.key(wk2, INV_DIR, A.back) and closedWith == "K2:close", "Escape / B: the top window closes, reason close", closedWith)
ok(SC.top() == T.W2 and T.agree(remembered), "after the close: the window below gets its last-focused element back", SC.stats().focus)
local W4 = SC.open{ id = "K3", close = false }
local wk3 = T.screenOf("K3")
ok(F.focus == wk3, "no focusables (close = false, only text): the window widget itself is focused")
X.create{ id = "k3t", text = "only text", place = { screen = W4, corner = "top-left" } }
closedWith = nil
ok(T.key(wk3, INV_DIR, A.back) and closedWith == nil and SC.isOpen(W4), "Escape on a close = false window: Handled, nothing closes")
ok(T.key(wk3, D.down, INV_ACT) and F.focus == wk3, "keys on a window with nothing focusable: Handled, nothing moves")
SC.close(W4)
SC.unwatch(tok)

-- ---------------------------------------------------------------- hook noise
do
    local before = SC.stats().focus
    ok(T.key(wk, 99, INV_ACT) == false and SC.stats().focus == before, "NavDir 99: Unhandled, ignored")
    ok(T.key(wk, INV_DIR, -1) == false, "NavAction -1: Unhandled, ignored")
    ok(T.key(wk, "x", nil) == false, "a non-number: Unhandled")
    local other = T.screenOf("K")
    local fake = setmetatable({}, { __index = other })
    local foreign = { __alive = true, __addr = 0x77, tag = "nucleus:OtherMod:#screen:K", NavDir = D.down, NavAction = INV_ACT, NavHandled = false }
    foreign.CoreTag = { ToString = function() return foreign.tag end }
    foreign.GetAddress = function(self) return self.__addr end
    foreign.IsValid = function() return true end
    fireHook(NAV, foreign)
    ok(foreign.NavHandled == false and SC.stats().focus == before, "another mod's window: ignored in silence")
    local stale = { __alive = true, __addr = 0x78, tag = wk.tag, NavDir = D.down, NavAction = INV_ACT, NavHandled = false }
    stale.CoreTag = { ToString = function() return stale.tag end }
    stale.GetAddress = function(self) return self.__addr end
    fireHook(NAV, stale)
    ok(stale.NavHandled == false and SC.stats().focus == before, "a stale window widget: ignored")
    local dead = { __alive = false }
    fireHook(NAV, dead)
    ok(true, "a dead widget: no error")
    local n0 = countLogs("window key handling failed")
    fireHook(NAV, { __alive = true, CoreTag = { ToString = function() error("boom") end } })
    ok(countLogs("window key handling failed") == n0, "a throwing tag read: ignored in silence")
    -- a window closed mid-event: the record is not open
    local W5 = SC.open{ id = "K5" }
    local w5 = T.screenOf("K5")
    SC.close(W5)
    w5.__alive = true
    ok(T.key(w5, D.down, INV_ACT) == false, "a window closed mid-event: ignored")
    -- off the game thread: ignored
    _G.Nucleus_Deref = function() error("Nucleus_Deref called off the game thread") end
    ok(T.key(wk, D.down, INV_ACT) == false, "an off-thread call: ignored")
    _G.Nucleus_Deref = function() return nil end
    ok(FO.stats().faults == 0, "no fault logged for noise")
end

-- ---------------------------------------------------------------- compact gap, placement texts
do
    local lc = LS.create{ id = "kgap", place = { screen = T.W2, corner = "top-left" }, size = { 200, 100 } }
    ok(C.els["kgap"].gapUnits == 4 and C.els["kgap"].gap == "compact", "list: the default gap is compact (4)")
    LS.remove(lc)
    raises(function() LS.create{ id = "kgap2", place = { screen = T.W2, corner = "top-left" }, size = { 200, 100 }, gap = "tiny" } end,
        "nucleus.ui.list.create: unknown gap 'tiny' (valid: compact, tight, normal, loose)", "list: gap 'tiny' raises with the new list")
    raises(function() RS.create{ id = "kgap3", place = { list = L1 }, gap = "tiny" } end,
        "nucleus.ui.row.create: unknown gap 'tiny' (valid: compact, tight, normal, loose)", "row: gap 'tiny' raises with the new list")
    raises(function() X.create{ id = "kgap4", text = "x", place = { screen = T.W2, corner = "top-left", gap = "compact" } } end,
        "nucleus.ui.place: unknown gap 'compact' (valid: tight, normal, loose)", "placement: compact raises with the unchanged list")
    local r = RS.create{ id = "kgap5", place = { list = L1 }, gap = "compact" }
    ok(C.els["kgap5"].gapUnits == 4, "row: gap compact is 4")
    ok(C.els["kr1"].gap == "tight", "row: the default stays tight")
    RS.remove(r)
end

-- ---------------------------------------------------------------- oversized content: one WARN per window id
do
    local n0 = countLogs("is larger than the viewport allows")
    local big = LS.create{ id = "kbig", place = { screen = T.W2, corner = "top-left" }, size = { 4000, 100 } }
    ok(countLogs("is larger than the viewport allows") == n0 + 1 and wk.Inner.w == 1280 - 64 - 48, "oversized: the card clamps to the viewport - 64, one WARN", wk.Inner.w)
    LS.create{ id = "kbig", place = { screen = T.W2, corner = "top-left" }, size = { 4096, 100 } }
    ok(countLogs("is larger than the viewport allows") == n0 + 1, "oversized again: no second WARN for the window")
    LS.remove(big)
end

-- ---------------------------------------------------------------- the tick: focus taken away comes back
F.focus = nil
tick()
ok(F.focus ~= nil and SC.stats().focus ~= nil and T.agree(SC.stats().focus), "tick: keyboard focus left the window: back to the remembered element", SC.stats().focus)

-- ---------------------------------------------------------------- preview keys: what is left to the focused widget
do
    local W6 = SC.open{ id = "K6" }
    local w6 = T.screenOf("K6")
    -- built after the open: focus follows the first element until the next tick
    local L6 = LS.create{ id = "k6l", place = { screen = W6, corner = "top-left" }, size = { 300, 200 } }
    local r6 = RS.create{ id = "k6r", place = { list = L6 } }
    B.create{ id = "k6b", label = "B", place = { row = r6 }, onClick = T.rec("k6b") }
    local cb6 = CK.create{ id = "k6c", place = { row = r6 }, onChange = T.rec("k6c") }
    ok(T.agree("k6b"), "open then build: focus follows the window's first element", SC.stats().focus)
    ok(T.key(w6, INV_DIR, A.accept) == false, "Accept on a focused button: left to the Button (Unhandled)")
    T.key(w6, D.right, INV_ACT)
    ok(T.agree("k6c") and T.key(w6, INV_DIR, A.accept) == false, "Accept on a focused checkbox: left to its Button too")
    local box = { __alive = true }
    F.focus = box -- a text box inside the window holds focus
    ok(T.key(w6, D.down, INV_ACT) == false and T.key(w6, INV_DIR, A.back) == false and SC.isOpen(W6), "a text box holds focus: every key is left to it (Escape doesn't close)")
    F.focus = T.tagged("k6b").Btn
    T.key(w6, D.right, INV_ACT)
    CK.setEnabled(cb6, false)
    ok(T.agree("k6b"), "a focused checkbox disabled: focus to the nearest in its line", SC.stats().focus)
    CK.setEnabled(cb6, true)
    -- the gap split for a fixed-size child in a row, the list inset
    local rw = T.tagged("k6r")
    local cw = T.tagged("k6c")
    ok(cw.Slot.Padding.Left == 6 and cw.Slot.Padding.Right == 2 and cw.Slot.HorizontalAlignment == 2,
        "a fixed-size row child: its gap split 3/4 left, 1/4 right (centred inside its slot less the gap)", cw.Slot.Padding.Left .. "/" .. cw.Slot.Padding.Right)
    ok(T.tagged("k6b").Slot.Padding.Left == 0 and rw.Slot.Padding.Right == 4, "a list's children keep 4 units clear of its right edge")
    SC.close(W6)
end

-- ---------------------------------------------------------------- review fixes
-- (1) A reopened window with unchanged content: its new widget's Inner gets the hug size again.
do
    local W7 = SC.open{ id = "K7" }
    X.create{ id = "k7t", text = "SAME", place = { screen = W7, corner = "top-left" } }
    local w7 = T.screenOf("K7")
    local hugW, hugH = w7.Inner.w, w7.Inner.h
    SC.close(W7)
    SC.open{ id = "K7" }
    local w7b = T.screenOf("K7")
    ok(w7b ~= w7 and hugW and w7b.Inner.w == hugW and w7b.Inner.h == hugH, "reopen with unchanged content: the new widget's Inner gets the hug size again", tostring(w7b.Inner.w))
    SC.close(W7)
end

-- (2) Slate moved focus to another element (the analog stick): the model adopts it on the next key, the look follows.
do
    local W8 = SC.open{ id = "K8" }
    local L8 = LS.create{ id = "k8l", place = { screen = W8, corner = "top-left" }, size = { 300, 200 } }
    for i = 1, 3 do
        local r = RS.create{ id = "k8r" .. i, place = { list = L8 } }
        B.create{ id = "k8b" .. i, label = "B" .. i, place = { row = r }, onClick = T.rec("k8b" .. i) }
    end
    local w8 = T.screenOf("K8")
    ok(T.agree("k8b1"), "stick: the model starts on row 1")
    F.focus = T.tagged("k8b2").Btn -- Slate's own navigation moved focus to row 2
    ok(T.key(w8, D.down, INV_ACT) and T.agree("k8b3"), "stick: the model adopted row 2 and Down moved on from there (row 3)", SC.stats().focus)
    ok(T.tagged("k8b1").focusLook == false and T.tagged("k8b3").focusLook == true, "stick: the focus look left row 1 and followed the model")
    SC.close(W8)
end

-- (3) Interleaved windows of two mods (shared Z): a close gives focus to this mod's next window only when it is the
-- global top; a lost top window leaves the next one the global top.
do
    local function setShared(k, v) ModRef:SetSharedVariable(k, v) end
    local ZK = SC._OPEN_Z_KEY
    local A1 = SC.open{ id = "ZA1" }
    local za1 = T.screenOf("ZA1")
    local zA1 = za1.z
    -- another mod opens its window above (z + 1): the shared registry and counter say so
    local other = zA1 + 1
    setShared(ZK, (ModRef:GetSharedVariable(ZK) or "") .. "," .. other)
    setShared("nucleus.ui.screenZ", other)
    local A3 = SC.open{ id = "ZA3" }
    ok(T.screenOf("ZA3").z == other + 1, "interleaved: this mod's second window above the other mod's")
    F.focus = "other mod's window" -- focus sits in the other mod's window under ours
    SC.close(A3)
    ok(F.focus == "other mod's window", "interleaved: closing our top window doesn't focus our lower one under the other mod's")
    tick()
    ok(F.focus == "other mod's window", "interleaved: our lower window's tick doesn't take focus from the other mod's")
    -- the other mod closes its window: ours is the global top again and its tick takes focus back
    local list = {}
    for _, z in ipairs(SC._openZs()) do if z ~= other then list[#list + 1] = tostring(z) end end
    setShared(ZK, table.concat(list, ","))
    tick()
    ok(SC.stats().focus ~= nil and T.agree(SC.stats().focus), "interleaved: once the other mod's window closed, our window takes focus back", SC.stats().focus)
    -- the lost path: our top window's widget dies; the one below is the global top and focused
    local A4 = SC.open{ id = "ZA4" }
    local za4 = T.screenOf("ZA4")
    za4.__alive = false
    tick()
    local zs = SC._openZs()
    local has4 = false
    for _, z in ipairs(zs) do if z == za4.z then has4 = true end end
    ok(not has4 and SC.top() == A1 and SC.stats().focus ~= nil and T.agree(SC.stats().focus), "lost: the dead window left the registry; the one below is the global top and focused", SC.stats().focus)
    SC.close(A1)
    local left = false
    for _, z in ipairs(SC._openZs()) do if z == zA1 then left = true end end
    ok(not left, "closed: its Z left the registry")
    _ = A4
end

-- (4) Building into an open window: one prepass and re-fit per frame, not one per element.
do
    local queue = {}
    ExecuteInGameThreadWithDelay = function(_, fn) queue[#queue + 1] = fn end
    local W9 = SC.open{ id = "K9" }
    local w9 = T.screenOf("K9")
    local n = 0
    w9.ForceLayoutPrepass = function() n = n + 1 end
    local L9 = LS.create{ id = "k9l", place = { screen = W9, corner = "top-left" }, size = { 300, 200 } }
    for i = 1, 20 do
        local r = RS.create{ id = "k9r" .. i, place = { list = L9 } }
        X.create{ id = "k9t" .. i, text = "ROW " .. i, place = { row = r, fill = 1 } }
    end
    ok(n == 0 and #queue == 1, "burst: 41 creates schedule one re-fit, none run yet", n .. " prepasses, " .. #queue .. " scheduled")
    local before = w9.Inner.calls or 0
    for _, fn in ipairs(queue) do fn() end
    queue = {}
    ok(n == 1 and (w9.Inner.calls or 0) == before + 1, "burst: the frame runs one prepass and one re-fit", n)
    X.create{ id = "k9x", text = "ONE MORE", place = { screen = W9, corner = "top-right" } }
    ok(#queue == 1, "after the frame: the next change schedules again")
    for _, fn in ipairs(queue) do fn() end
    ExecuteInGameThreadWithDelay = nil
    SC.close(W9)
end

-- ---------------------------------------------------------------- core story 28: the focused row and the focus face
-- Fakes as the Blueprint: SetColors and SetMaterials (a fresh style) turn FocusLook off; calls are counted per widget.
do
    local WBL = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
    local base = WBL.Create
    WBL.Create = function(self, world, c, owner)
        local w = base(self, world, c, owner)
        if w.__class == "WBP_NucleusButton_C" then
            local sc, sm = w.SetColors, w.SetMaterials
            function w:SetColors(...) self.focusLook = false; self.colorCalls = (self.colorCalls or 0) + 1; self.lastFace = "colors"; return sc(self, ...) end
            function w:SetMaterials(...) self.focusLook = false; self.matCalls = (self.matCalls or 0) + 1; self.lastFace = "mats"; return sm(self, ...) end
        end
        if w.SetBackgroundMaterial then
            local sbm = w.SetBackgroundMaterial
            function w:SetBackgroundMaterial(...)
                self.bgMatCalls = (self.bgMatCalls or 0) + 1
                if self.throwBg then error("SetBackgroundMaterial: boom") end
                return sbm(self, ...)
            end
        end
        return w
    end
end
T.SEL = F.assets["/Game/Graphics/MainMenu/Styles/Remaster/M_NN_CinematicSelection.M_NN_CinematicSelection"]
T.STRIP = F.assets["/Game/Graphics/MainMenu/Styles/Remaster/M_NN_WornStrip.M_NN_WornStrip"]
function T.matOf(id) local w = T.tagged(id) return w and w.mat end
function T.selected(id) return T.matOf(id) == T.SEL end
function T.strip(id) return T.matOf(id) == T.STRIP end
function T.gearFaced(id)
    local w = T.tagged(id)
    local g = theme.game
    return w ~= nil and w.mats ~= nil and w.mats[1] == T.SEL and w.mats[2] == T.SEL and w.mats[11] == 0 and w.focusLook == true
        and T.near(w.content[1], g.text.r) and T.near(w.content[5], g.textHover.r)
end
function T.gearOwn(id)
    local w = T.tagged(id)
    return w ~= nil and w.colors ~= nil and w.colors[4] == 0 and w.colors[13] == 0 and T.near(w.content[1], T.DIM.r) and T.near(w.content[5], T.DIM.r)
        and w.focusLook == false
end
theme.game.focusRowStrong = false -- core story 30: story 28's block proves 0.12.1's look (the switch off)
T.mids28 = #F.mids
do
    local R = SC.open{ id = "R28" }
    local wr = T.screenOf("R28")
    local rec = C.windows["R28"]
    local L = LS.create{ id = "r28l", place = { screen = R, corner = "top-left" }, size = { 600, 400 } }
    local rows, gears = {}, {}
    for i = 1, 3 do
        rows[i] = RS.create{ id = "r28r" .. i, place = { list = L } }
        IM.create{ id = "r28i" .. i, place = { row = rows[i] }, image = { icon = "checkbox-on" }, size = 28 }
        X.create{ id = "r28n" .. i, text = "MOD " .. i, place = { row = rows[i], fill = 4 } }
        gears[i] = B.create{ id = "r28g" .. i, place = { row = rows[i] }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r28g" .. i) }
    end
    -- row 4: a gear and a checkbox (two focusables in a row); row 5: an explicit background; row 6: the plain look
    rows[4] = RS.create{ id = "r28r4", place = { list = L } }
    gears[4] = B.create{ id = "r28g4", place = { row = rows[4] }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r28g4") }
    local cb4 = CK.create{ id = "r28c4", place = { row = rows[4] }, onChange = T.rec("r28c4") }
    rows[5] = RS.create{ id = "r28r5", place = { list = L }, style = { background = { r = 0.2, g = 0.3, b = 0.4, a = 0.5 } } }
    gears[5] = B.create{ id = "r28g5", label = "TOGGLE", place = { row = rows[5] }, onClick = T.rec("r28g5") }
    rows[6] = RS.create{ id = "r28r6", place = { list = L }, style = { look = "plain" } }
    gears[6] = B.create{ id = "r28g6", label = "PLAIN", place = { row = rows[6] }, onClick = T.rec("r28g6") }
    tick() -- open then build: the tick settles focus on the first element
    -- Row focus: r1 highlighted, the others their worn strip; the dimmed icon-only gear has a face
    ok(T.agree("r28g1") and T.selected("r28r1") and T.strip("r28r2") and T.strip("r28r3") and rec.lookRowId == "r28r1",
        "story 28 open: the focused element's row shows the selection, the others the worn strip", tostring(T.matOf("r28r1")))
    local r1w = T.tagged("r28r1")
    ok(T.tintIs(r1w.matTint, theme.game.rowTint), "story 28 open: the highlight in the row tint")
    ok(T.gearFaced("r28g1"), "story 28 open: the dimmed icon-only gear gets a face (selection, no padding, the undimmed colours) and the focus look")
    ok(T.gearOwn("r28g2"), "story 28 open: the other gears keep their own look (no face, dimmed)")
    -- Down: r2 highlighted, r1 back to the worn strip in the same tint and padding
    local padBefore = T.tagged("r28r2").pad
    ok(T.key(wr, D.down, INV_ACT) and T.agree("r28g2") and T.selected("r28r2") and T.strip("r28r1") and rec.lookRowId == "r28r2",
        "story 28 Down: the highlight moves to row 2, row 1 shows its worn strip again")
    ok(T.tintIs(r1w.matTint, theme.game.rowTint) and r1w.pad == padBefore, "story 28 Down: row 1's strip in its own tint and padding")
    ok(T.gearOwn("r28g1") and T.gearFaced("r28g2"), "story 28 Down: the old gear's own look back, the new one faced")
    -- Same row: Left / Right inside one row keeps the highlight; the face follows the element
    T.key(wr, D.down, INV_ACT); T.key(wr, D.down, INV_ACT)
    ok(T.agree("r28g4") and T.selected("r28r4"), "story 28 same row: on row 4's gear")
    local n4 = T.tagged("r28r4").bgMatCalls or 0
    local cw = T.tagged("r28c4")
    ok(T.key(wr, D.right, INV_ACT) and T.agree("r28c4") and T.selected("r28r4") and (T.tagged("r28r4").bgMatCalls or 0) == n4,
        "story 28 same row: Right to the checkbox, the row stays highlighted (no call)")
    ok(T.gearOwn("r28g4") and cw.mats and cw.mats[1] == T.SEL and cw.focusLook == true, "story 28 same row: the gear's own look back, the checkbox (faceless) faced")
    local g4 = T.tagged("r28g4")
    local gc = g4.colorCalls
    ok(T.key(wr, D.left, INV_ACT) and T.agree("r28g4") and cw.colors and cw.colors[4] == 0 and cw.focusLook == false and g4.colorCalls == gc and T.gearFaced("r28g4"),
        "story 28 same row: Left back: the checkbox's own (faceless) look, the gear faced again")
    -- Explicit row: selection while focused, its own colour (SetBackgroundSolid + colour) after
    T.key(wr, D.down, INV_ACT)
    local t5 = T.tagged("r28g5")
    ok(T.agree("r28g5") and T.selected("r28r5"), "story 28 explicit row: the selection while focused")
    ok(t5.matCalls == 1 and t5.focusLook == true and FO.stats().faces > 0, "story 28 labelled TOGGLE: no face call, the story 27 look", t5.matCalls)
    T.key(wr, D.down, INV_ACT)
    local r5 = T.tagged("r28r5")
    ok(r5.mat == nil and r5.bg and T.near(r5.bg[1], 0.2) and T.near(r5.bg[4], 0.5), "story 28 explicit row: its own colour after (solid + colour)")
    ok(T.agree("r28g6") and C.els["r28r6"].selBg == "solid", "story 28 plain (polar-night) row: its solid rowFocus band while focused")
    -- To BACK: no row highlighted; BACK has its own look
    local facesBefore = FO.stats().faces
    T.key(wr, D.down, INV_ACT)
    local r6 = T.tagged("r28r6")
    ok(T.agree("#close:R28") and rec.lookRowId == nil and r6.mat == nil and r6.bg ~= nil, "story 28 to BACK: no row highlighted, the plain row its own colour")
    local nsel = 0
    for i = 1, 6 do if T.selected("r28r" .. i) then nsel = nsel + 1 end end
    ok(nsel == 0 and FO.stats().faces == facesBefore and T.tagged("#close:R28").focusLook == true, "story 28 to BACK: no row selected, BACK's own focus look (no face)")
    -- Re-style while focused: the next tick shows the highlight and the face again
    T.key(wr, D.up, INV_ACT); T.key(wr, D.up, INV_ACT); T.key(wr, D.up, INV_ACT); T.key(wr, D.up, INV_ACT); T.key(wr, D.up, INV_ACT)
    ok(T.agree("r28g2") and T.selected("r28r2"), "story 28 re-style: on row 2's gear")
    RS.setStyle(rows[2], { padding = "tight" })
    B.create{ id = "r28g2", place = { row = rows[2] }, icon = { icon = "gear" }, iconSize = 28, dimmed = false, onClick = T.rec("r28g2") }
    B.create{ id = "r28g2", place = { row = rows[2] }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r28g2") }
    ok(T.strip("r28r2") and not T.gearFaced("r28g2"), "story 28 re-style: the row and the gear show their own style at once")
    tick()
    ok(T.selected("r28r2") and T.gearFaced("r28g2") and rec.lookRowId == "r28r2", "story 28 re-style: the tick puts the highlight and the face back")
    local calls = T.tagged("r28r2").bgMatCalls
    tick()
    ok(T.tagged("r28r2").bgMatCalls == calls, "story 28 tick: nothing re-styled, no widget call for the row")
    -- ... and with focus inside the window (as in the game): the tick's own branch, not a refocus
    local hfd = wr.HasFocusedDescendants
    wr.HasFocusedDescendants = function() return true end
    local refocus = FO.stats().refocus
    RS.setStyle(rows[2], {})
    ok(T.strip("r28r2"), "story 28 re-style inside: the row shows its own strip at once")
    tick()
    ok(T.selected("r28r2") and rec.lookRowId == "r28r2" and FO.stats().refocus == refocus, "story 28 re-style inside: the tick puts the highlight back without a refocus")
    wr.HasFocusedDescendants = hfd
    -- Focused element removed while its row stays: the recovered element is in another row, the highlight follows
    B.remove(gears[2])
    ok(T.agree("r28g3") and T.selected("r28r3") and T.strip("r28r2") and rec.lookRowId == "r28r3", "story 28 removed: focus to the next row, the old row loses the highlight", SC.stats().focus)
    -- ... and the recovered element in the same row: the highlight stays
    T.key(wr, D.down, INV_ACT); T.key(wr, D.right, INV_ACT)
    ok(T.agree("r28c4"), "story 28 removed (same row): on the checkbox")
    CK.remove(cb4)
    ok(T.agree("r28g4") and T.selected("r28r4") and rec.lookRowId == "r28r4", "story 28 removed (same row): the gear, its row still highlighted")
    -- Row removed: no call on the dead row, nothing recorded for it
    local deadW = T.tagged("r28r4")
    local deadCalls = deadW.bgMatCalls
    RS.remove(rows[4])
    ok(rec.lookRowId ~= "r28r4" and deadW.bgMatCalls == deadCalls, "story 28 row removed: no call on it, not recorded", tostring(rec.lookRowId))
    -- A covering window: the lower one shows no highlight or face; back on return
    T.key(wr, D.up, INV_ACT)
    ok(T.agree("r28g3") and T.selected("r28r3"), "story 28 cover: on row 3")
    local R2 = SC.open{ id = "R28b" }
    ok(T.strip("r28r3") and T.gearOwn("r28g3") and rec.lookRowId == nil, "story 28 cover: the covered window's row and gear show their own look")
    SC.close(R2)
    ok(T.agree("r28g3") and T.selected("r28r3") and T.gearFaced("r28g3"), "story 28 cover: after the close, the highlight and the face come back")
    -- Widget call fails: one WARN, focus keeps working
    local w1 = T.tagged("r28r1")
    w1.throwBg = true
    local n0 = countLogs("the focus highlight failed")
    T.key(wr, D.up, INV_ACT)
    ok(T.agree("r28g1") and countLogs("the focus highlight failed") == n0 + 1 and rec.lookRowId == nil, "story 28 throwing setter: one WARN, focus moved")
    tick(); T.key(wr, D.down, INV_ACT); T.key(wr, D.up, INV_ACT)
    ok(T.agree("r28g1") and countLogs("the focus highlight failed") == n0 + 1, "story 28 throwing setter: logged once only")
    w1.throwBg = false
    -- UI design system story 2: the throwing widget also failed SetBackgroundBox (X._setter gives it up for this Lua
    -- state, as an old pak); the later blocks check the Box again
    X._resetSetters()
    C.forgetWarning("theme setters")
    tick()
    ok(T.selected("r28r1"), "story 28 throwing setter fixed: the tick highlights the row")
    local b28 = T.tagged("r28r1").box
    ok(b28 and b28[1] == 128 and b28[2] == 44 and T.near(b28[3], 0.24), "UI design system story 2: the focused row's band (rowLook) is a Box 128 x 44, margin 0.24")
    -- Dimmed labelled buttons: a game-look one gets its undimmed game face, a plain-look one its hover colours
    local r7 = RS.create{ id = "r28r7", place = { list = L } }
    B.create{ id = "r28d7", label = "DIM", dimmed = true, place = { row = r7 }, onClick = T.rec("r28d7") }
    local r8 = RS.create{ id = "r28r8", place = { list = L } }
    B.create{ id = "r28p8", label = "PLAIN DIM", dimmed = true, style = { look = "plain" }, place = { row = r8 }, onClick = T.rec("r28p8") }
    local d7, p8 = T.tagged("r28d7"), T.tagged("r28p8")
    local g = theme.game
    local function same4(t, a, b) return T.near(t[a], t[b]) and T.near(t[a + 1], t[b + 1]) and T.near(t[a + 2], t[b + 2]) and T.near(t[a + 3], t[b + 3]) end
    ok(d7.mats and d7.mats[2] == T.STRIP and T.near(d7.content[1], T.DIM.r) and T.near(d7.content[5], T.DIM.r), "story 28 dimmed game button: its own look first (strip on hover, dim colours)")
    T.fire(T.CLICK, d7)
    ok(T.agree("r28d7") and d7.mats[1] == T.STRIP and d7.mats[2] == T.SEL and d7.focusLook == true
        and T.near(d7.content[1], g.text.r) and T.near(d7.content[5], g.textHover.r), "story 28 dimmed game button focused: the undimmed face (selection on hover, game text / hover colours)")
    T.fire(T.CLICK, p8)
    ok(T.agree("r28p8") and p8.colors and not same4(p8.colors, 1, 5) and p8.focusLook == true
        and T.near(p8.content[1], theme.themes["polar-night"].buttonFont.color.r) and T.near(p8.content[5], theme.themes["polar-night"].color.accentInk.r) and T.near(p8.content[8], 1),
        "story 28 dimmed plain (polar-night) button focused: its hover colour, its button role's colour and the accent's ink")
    ok(d7.mats[2] == T.STRIP and d7.focusLook == false and T.near(d7.content[1], T.DIM.r) and T.near(d7.content[5], T.DIM.r),
        "story 28 dimmed game button unfocused: its own dimmed look back (hover = normal, dim colours)")
    T.fire(T.CLICK, T.tagged("r28g1"))
    ok(T.agree("r28g1") and same4(p8.colors, 1, 5) and p8.focusLook == false and T.near(p8.content[1], theme.themes["polar-night"].dimmed.r) and T.near(p8.content[5], theme.themes["polar-night"].dimmed.r),
        "story 28 dimmed plain button unfocused: its own dimmed look back (hover = normal, dim colours)")
    -- Another mod's window on top (the shared Z registry): this window's tick clears its look; back once it is gone
    F.focus = T.tagged("r28g1").Btn
    tick()
    ok(T.selected("r28r1") and T.gearFaced("r28g1"), "story 28 interleaved: highlighted before")
    local ZK = SC._OPEN_Z_KEY
    local other = T.screenOf("R28").z + 100
    local before = ModRef:GetSharedVariable(ZK) or ""
    ModRef:SetSharedVariable(ZK, before .. "," .. other)
    tick()
    ok(T.strip("r28r1") and T.gearOwn("r28g1") and rec.lookRowId == nil, "story 28 interleaved: another mod's window on top: the row's strip, the gear's own look, nothing recorded")
    ModRef:SetSharedVariable(ZK, before)
    tick()
    ok(T.selected("r28r1") and T.gearFaced("r28g1") and rec.lookRowId == "r28r1", "story 28 interleaved: the other window gone: the highlight and the face are back")
    -- Window closed: nothing stays recorded
    SC.close(R)
    ok(rec.lookRowId == nil and rec.lookId == nil, "story 28 window closed: nothing recorded")
    -- The last focusable removed (close = false: no BACK): the window widget takes focus, the row loses the highlight
    local K2 = SC.open{ id = "R28k", close = false }
    local Lk = LS.create{ id = "r28kl", place = { screen = K2, corner = "top-left" }, size = { 300, 200 } }
    local rk = RS.create{ id = "r28kr", place = { list = Lk } }
    local gk = B.create{ id = "r28kg", place = { row = rk }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r28kg") }
    tick()
    local reck = C.windows["R28k"]
    ok(T.agree("r28kg") and T.selected("r28kr") and reck.lookRowId == "r28kr", "story 28 window widget: the gear focused, its row highlighted")
    B.remove(gk)
    ok(F.focus == T.screenOf("R28k") and T.strip("r28kr") and reck.lookRowId == nil, "story 28 window widget: the row's own strip, nothing recorded")
    tick()
    ok(T.strip("r28kr") and reck.lookRowId == nil, "story 28 window widget: still after a tick")
    SC.close(K2)
    -- Material missing: no highlight or face; assets.lua's one WARN; focus still moves
    require("nucleus.ui.assets")._reset()
    local SELP = "/Game/Graphics/MainMenu/Styles/Remaster/M_NN_CinematicSelection.M_NN_CinematicSelection"
    F.missing[SELP] = true
    local nW = countLogs("could not be loaded")
    local M2 = SC.open{ id = "R28m" }
    local wm = T.screenOf("R28m")
    local Lm = LS.create{ id = "r28ml", place = { screen = M2, corner = "top-left" }, size = { 300, 200 } }
    for i = 1, 2 do
        local r = RS.create{ id = "r28mr" .. i, place = { list = Lm } }
        B.create{ id = "r28mg" .. i, place = { row = r }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r28mg" .. i) }
    end
    tick()
    ok(T.agree("r28mg1") and not T.selected("r28mr1") and T.tagged("r28mg1").mats == nil and C.windows["R28m"].lookRowId == nil,
        "story 28 material missing: no row highlight, no face")
    ok(T.key(wm, D.down, INV_ACT) and T.agree("r28mg2"), "story 28 material missing: focus still moves")
    tick()
    ok(countLogs("could not be loaded") == nW + 1, "story 28 material missing: assets.lua's one WARN", countLogs("could not be loaded") - nW)
    SC.close(M2)
    F.missing[SELP] = nil
    require("nucleus.ui.assets")._reset()
    ok(FO.stats().faults == 0, "story 28: no fault in the focus path")
end
ok(#F.mids == T.mids28, "story 28 (switch off): no instance created", #F.mids - T.mids28)
theme.game.focusRowStrong = true

-- ---------------------------------------------------------------- core story 30: the strong full-row look
function T.strong(id) local m = T.matOf(id) return m ~= nil and m.__class == "MaterialInstanceDynamic" and m.Parent == T.SEL end
do
    local AS = require("nucleus.ui.assets")
    AS._reset()
    for k in pairs(F.mids) do F.mids[k] = nil end
    local g = theme.game
    local R = SC.open{ id = "R30" }
    local wr = T.screenOf("R30")
    local rec = C.windows["R30"]
    local L = LS.create{ id = "r30l", place = { screen = R, corner = "top-left" }, size = { 600, 400 } }
    local rows = {}
    for i = 1, 3 do
        rows[i] = RS.create{ id = "r30r" .. i, place = { list = L } }
        X.create{ id = "r30n" .. i, text = "MOD " .. i, place = { row = rows[i], fill = 4 } }
        B.create{ id = "r30g" .. i, place = { row = rows[i] }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r30g" .. i) }
    end
    tick()
    -- Strong on (default): r1 shows the instance (parent the selection, theme fill colours, focusRowTint), others the strip
    local mi = T.matOf("r30r1")
    ok(T.agree("r30g1") and T.strong("r30r1") and T.strip("r30r2") and T.strip("r30r3") and rec.lookRowId == "r30r1",
        "story 30 open: the focused row shows the strong instance, the others the worn strip", tostring(mi and mi.__class))
    local function colourIs(c, t) return c ~= nil and T.near(c.R, t.r) and T.near(c.G, t.g) and T.near(c.B, t.b) and T.near(c.A, t.a) end
    ok(mi and colourIs(mi.params.CinematicBaseColor, g.focusRowColors.CinematicBaseColor) and colourIs(mi.params.CinematicWearColor, g.focusRowColors.CinematicWearColor),
        "story 30 open: the instance's fill colours are the theme's")
    ok(mi and mi.name == "None" and mi.flags == 1 and mi.wc == T.tagged("r30r1"), "story 30 open: unnamed, transient, the row as world context")
    ok(T.tintIs(T.tagged("r30r1").matTint, g.focusRowTint) and T.gearFaced("r30g1"), "story 30 open: in focusRowTint; the gear's face unchanged")
    -- DOWN: r2 strong, r1 its own worn strip (same tint, padding); the instance reused
    local r1w = T.tagged("r30r1")
    local pad = r1w.pad
    ok(T.key(wr, D.down, INV_ACT) and T.agree("r30g2") and T.strong("r30r2") and T.strip("r30r1") and rec.lookRowId == "r30r2",
        "story 30 Down: row 2 strong, row 1 its worn strip")
    ok(T.tintIs(r1w.matTint, g.rowTint) and r1w.pad == pad, "story 30 Down: row 1's strip in its own tint and padding")
    T.key(wr, D.down, INV_ACT); T.key(wr, D.up, INV_ACT); T.key(wr, D.up, INV_ACT)
    ok(T.agree("r30g1") and T.strong("r30r1") and #F.mids == 1 and T.matOf("r30r1") == mi, "story 30 reused: one instance across moves", #F.mids)
    -- Re-style while focused: the tick puts the strong look back (same instance)
    RS.setStyle(rows[1], { padding = "tight" })
    ok(T.strip("r30r1"), "story 30 re-style: the row's own strip at once")
    tick()
    ok(T.strong("r30r1") and #F.mids == 1, "story 30 re-style: the tick puts the strong look back")
    -- Instance collected (map change, GC): inside the OnNav hook the plain selection; the tick makes a new one
    kill(mi)
    T.key(wr, D.down, INV_ACT)
    ok(T.agree("r30g2") and T.selected("r30r2") and T.tintIs(T.tagged("r30r2").matTint, g.rowTint) and #F.mids == 1,
        "story 30 in a hook, no instance: the plain selection in rowTint, nothing created", #F.mids)
    tick()
    ok(T.strong("r30r2") and #F.mids == 2 and T.matOf("r30r2") == F.mids[2] and T.tintIs(T.tagged("r30r2").matTint, g.focusRowTint),
        "story 30 collected: the tick makes a new instance and upgrades the row", #F.mids)
    local n2 = T.tagged("r30r2").bgMatCalls or 0
    tick()
    ok((T.tagged("r30r2").bgMatCalls or 0) == n2, "story 30 tick: strong already, no widget call")
    -- A click (a script hook) on another row with none alive: plain now, strong on the tick
    kill(F.mids[2])
    T.fire(T.CLICK, T.tagged("r30g3"))
    ok(T.agree("r30g3") and T.selected("r30r3") and T.strip("r30r2") and #F.mids == 2, "story 30 click, no instance: the plain selection, nothing created in the hook", #F.mids)
    tick()
    ok(T.strong("r30r3") and #F.mids == 3, "story 30 click: the tick upgrades it", #F.mids)
    -- Unfocus / close: the row's own background, no call on a dead row
    local r3w = T.tagged("r30r3")
    T.key(wr, D.down, INV_ACT)
    ok(T.agree("#close:R30") and T.strip("r30r3") and rec.lookRowId == nil, "story 30 to BACK: the row's own strip")
    T.key(wr, D.up, INV_ACT)
    ok(T.agree("r30g3") and T.strong("r30r3"), "story 30 back up: strong again")
    local calls = r3w.bgMatCalls
    RS.remove(rows[3])
    ok(rec.lookRowId ~= "r30r3" and r3w.bgMatCalls == calls, "story 30 row removed: no call on it", tostring(rec.lookRowId))
    SC.close(R)
    ok(rec.lookRowId == nil, "story 30 window closed: nothing recorded")
    -- Creation fails (throws, returns nothing, a parameter setter throws): the plain selection, one WARN, not retried
    for _, mode in ipairs({ "create", "nil", "set" }) do
        AS._reset()
        C.forgetWarning("asset:focus row")
        F.midFail = mode
        local nW = countLogs("strong look")
        local made = #F.mids
        local W = SC.open{ id = "R30" .. mode }
        local Lf = LS.create{ id = "r30fl" .. mode, place = { screen = W, corner = "top-left" }, size = { 300, 200 } }
        for i = 1, 2 do
            local r = RS.create{ id = "r30f" .. mode .. i, place = { list = Lf } }
            B.create{ id = "r30fg" .. mode .. i, place = { row = r }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r30fg" .. mode .. i) }
        end
        tick()
        ok(T.agree("r30fg" .. mode .. "1") and T.selected("r30f" .. mode .. "1") and T.tintIs(T.tagged("r30f" .. mode .. "1").matTint, g.rowTint),
            "story 30 creation fails (" .. mode .. "): the plain selection")
        tick(); T.key(T.screenOf("R30" .. mode), D.down, INV_ACT); tick()
        ok(T.agree("r30fg" .. mode .. "2") and T.selected("r30f" .. mode .. "2") and countLogs("strong look") == nW + 1
            and #F.mids - made == (mode == "set" and 1 or 0), "story 30 creation fails (" .. mode .. "): one WARN, not tried again", countLogs("strong look") - nW)
        SC.close(W)
    end
    F.midFail = nil
    -- Inside core's control dispatch (C.inDispatch), outside onNav / F.used, with none alive: the plain selection, nothing
    -- made; outside it the tick makes one
    AS._reset()
    do
        local W = SC.open{ id = "R30d" }
        local Ld = LS.create{ id = "r30dl", place = { screen = W, corner = "top-left" }, size = { 300, 200 } }
        local gd = {}
        for i = 1, 2 do
            local r = RS.create{ id = "r30dr" .. i, place = { list = Ld } }
            gd[i] = B.create{ id = "r30dg" .. i, place = { row = r }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r30dg" .. i) }
        end
        tick()
        ok(T.agree("r30dg1") and T.strong("r30dr1"), "story 30 dispatch: row 1 strong first")
        kill(T.matOf("r30dr1"))
        local made = #F.mids
        C.inDispatch = 1
        B.remove(gd[1])
        C.inDispatch = 0
        ok(T.agree("r30dg2") and T.selected("r30dr2") and T.tintIs(T.tagged("r30dr2").matTint, g.rowTint) and #F.mids == made,
            "story 30 dispatch, no instance: the recovered row gets the plain selection, nothing made", #F.mids - made)
        tick()
        ok(T.strong("r30dr2") and #F.mids == made + 1, "story 30 dispatch: the tick makes one and upgrades the row", #F.mids - made)
        SC.close(W)
    end
    -- Material missing: no row highlight (0.12.1 behaviour), assets.lua's WARN, no instance
    AS._reset()
    local SELP = "/Game/Graphics/MainMenu/Styles/Remaster/M_NN_CinematicSelection.M_NN_CinematicSelection"
    F.missing[SELP] = true
    C.forgetWarning("asset:mat:selection")
    local nW = countLogs("could not be loaded")
    local made = #F.mids
    local M2 = SC.open{ id = "R30m" }
    local Lm = LS.create{ id = "r30ml", place = { screen = M2, corner = "top-left" }, size = { 300, 200 } }
    local rm = RS.create{ id = "r30mr", place = { list = Lm } }
    B.create{ id = "r30mg", place = { row = rm }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r30mg") }
    tick()
    ok(T.agree("r30mg") and T.strip("r30mr") and C.windows["R30m"].lookRowId == nil and #F.mids == made, "story 30 material missing: no row highlight, no instance")
    ok(countLogs("could not be loaded") == nW + 1, "story 30 material missing: assets.lua's one WARN", countLogs("could not be loaded") - nW)
    SC.close(M2)
    F.missing[SELP] = nil
    AS._reset()
    ok(FO.stats().faults == 0, "story 30: no fault in the focus path")
end

-- ---------------------------------------------------------------- core story 36: the focus band follows the mouse
-- The platform cursor (WidgetLayoutLibrary:GetMousePositionOnPlatform): F.mouse = { x, y }; F.mouseFail "throw" or
-- "nil". T.hover(w) moves nothing: it is the row's OnMouseEnter calling <Core>_OnHover (the hooks run).
F.mouse = { x = 10, y = 10 }
F.objects["/Script/UMG.Default__WidgetLayoutLibrary"].GetMousePositionOnPlatform = function()
    if F.mouseFail == "throw" then error("GetMousePositionOnPlatform: boom") end
    if F.mouseFail == "nil" then return nil end
    return vec(F.mouse.x, F.mouse.y)
end
T.HOVER = "WBP_NucleusRow_C:Nucleus_OnHover"
function T.hover(w) fireHook(T.HOVER, w) end
function T.move(dx, dy) F.mouse = { x = F.mouse.x + (dx or 37), y = F.mouse.y + (dy or 41) } end
function T.ign() return FO.stats().hoverIgnored end
do
    local AS = require("nucleus.ui.assets")
    AS._reset()
    local R = SC.open{ id = "R36" }
    local wr = T.screenOf("R36")
    local rec = C.windows["R36"]
    local L = LS.create{ id = "r36l", place = { screen = R, corner = "top-left" }, size = { 600, 400 } }
    local rows = {}
    for i = 1, 6 do
        rows[i] = RS.create{ id = "r36r" .. i, place = { list = L } }
        X.create{ id = "r36n" .. i, text = "MOD " .. i, place = { row = rows[i], fill = 4 } }
        B.create{ id = "r36g" .. i, place = { row = rows[i] }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r36g" .. i) }
    end
    -- row 7: two focusables (a gear, a checkbox); row 8: text only (no focusable)
    rows[7] = RS.create{ id = "r36r7", place = { list = L } }
    B.create{ id = "r36g7", place = { row = rows[7] }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r36g7") }
    CK.create{ id = "r36c7", place = { row = rows[7] }, onChange = T.rec("r36c7") }
    rows[8] = RS.create{ id = "r36r8", place = { list = L } }
    X.create{ id = "r36n8", text = "NO CONTROL", place = { row = rows[8], fill = 4 } }
    tick()
    ok(hookCount("Nucleus_OnHover") == 1 and FO.stats().hoverHooked == true, "story 36: one hook on the row's <Core>_OnHover, registered from the poll", hookCount("Nucleus_OnHover"))
    ok(T.agree("r36g1") and T.strong("r36r1"), "story 36 setup: r1's gear focused, r1 strong")
    -- Hover a row: r4's gear takes keyboard focus and the focus look, r4 the band, r1 its own strip; no scroll, no load
    local lw = T.tagged("r36l")
    local scrolls, loads, gets, hovers = #lw.Scroll.into, AS.stats.loads, F.getAssets, FO.stats().hovers
    T.move()
    T.hover(T.tagged("r36r4"))
    ok(T.agree("r36g4") and rec.focusId == "r36g4" and T.strong("r36r4") and T.strip("r36r1") and rec.lookRowId == "r36r4",
        "story 36 hover: r4's gear holds focus, r4 the band, r1 its own strip", SC.stats().focus)
    ok(T.gearFaced("r36g4") and T.gearOwn("r36g1"), "story 36 hover: the focus look moved with it")
    ok(#lw.Scroll.into == scrolls and FO.stats().hovers == hovers + 1, "story 36 hover: the list is not scrolled", #lw.Scroll.into - scrolls)
    ok(AS.stats.loads == loads and F.getAssets == gets, "story 36 hover: no asset load inside the hook", AS.stats.loads - loads)
    ok(C.inDispatch == 0, "story 36 hover: the dispatch depth is back to 0", C.inDispatch)
    -- Keys continue from there (the pointer moved a little inside r4 first: no enter)
    T.move(3, 2)
    ok(T.key(wr, D.down, INV_ACT) and T.agree("r36g5") and T.strong("r36r5") and T.strip("r36r4"), "story 36 keys continue: DOWN after the hover goes to r5")
    -- Pointer still: an enter at the position of the last key (the list scrolled under the pointer) is ignored
    local ign = T.ign()
    T.hover(T.tagged("r36r2"))
    ok(T.agree("r36g5") and T.strong("r36r5") and T.ign() == ign + 1, "story 36 pointer still: an enter at the key's pointer position is ignored")
    -- Same row: nothing changes
    local n5 = T.tagged("r36r5").bgMatCalls or 0
    local moves = FO.stats().moves
    T.move()
    T.hover(T.tagged("r36r5"))
    ok(T.agree("r36g5") and (T.tagged("r36r5").bgMatCalls or 0) == n5 and FO.stats().moves == moves and T.ign() == ign + 2,
        "story 36 same row: nothing changes")
    -- Typing: the slider's text box (not a model element) holds keyboard focus: the box keeps it
    local box = { __alive = true }
    local before = F.focus
    F.focus = box
    T.move()
    T.hover(T.tagged("r36r2"))
    ok(F.focus == box and rec.focusId == "r36g5" and T.strong("r36r5") and T.ign() == ign + 3, "story 36 typing: a text box keeps focus, nothing changes")
    -- ... and keyboard focus outside the window: the same
    F.focus = PC
    T.move()
    T.hover(T.tagged("r36r2"))
    ok(rec.focusId == "r36g5" and T.ign() == ign + 4, "story 36 focus outside the window: nothing changes")
    F.focus = before
    ok(T.agree("r36g5"), "story 36 typing: focus back on r5's gear")
    -- Not ours: another mod's row, a stale widget, a widget that isn't the row's live one, a row without a focusable,
    -- a row of a non-screen host, a covered window's row, off the game thread
    ign = T.ign()
    T.move()
    local other = tagged(widget("WBP_NucleusRow_C", "/Engine/Transient.WBP_NucleusRow_C_other"))
    other.tag = "nucleus:OtherMod:r36r2"
    T.hover(other)
    local copy = tagged(widget("WBP_NucleusRow_C", "/Engine/Transient.WBP_NucleusRow_C_copy"))
    copy.tag = "nucleus:TestMod:r36r2"
    T.hover(copy)
    kill(copy)
    T.hover(copy)
    local untagged = widget("WBP_NucleusRow_C", "/Engine/Transient.WBP_NucleusRow_C_untagged")
    T.hover(untagged)
    T.hover(T.tagged("r36r8"))
    T.hover(T.tagged("r36n2")) -- a text's tag, not a row
    local LM = LS.create{ id = "r36ml", place = { host = "menu", corner = "top-left" }, size = { 300, 200 } }
    local rmenu = RS.create{ id = "r36mr", place = { list = LM } }
    B.create{ id = "r36mg", label = "MENU", place = { row = rmenu }, onClick = T.rec("r36mg") }
    tick()
    T.hover(T.tagged("r36mr"))
    ok(T.agree("r36g5") and T.strong("r36r5") and T.ign() == ign + 7 and FO.stats().faults == 0, "story 36 not ours: another mod's row, a copy, a stale or untagged widget, a row without a focusable, a text, a menu row: ignored", T.ign() - ign)
    LS.remove(LM)
    -- Another mod's window on top (the shared Z registry) while keyboard focus is still here: ignored
    T.move()
    local ZK = SC._OPEN_Z_KEY
    local zBefore = ModRef:GetSharedVariable(ZK) or ""
    ModRef:SetSharedVariable(ZK, zBefore .. "," .. (T.screenOf("R36").z + 100))
    local ignZ = T.ign()
    F.focus = T.btn("r36g5")
    T.hover(T.tagged("r36r2"))
    ok(rec.focusId == "r36g5" and F.focus == T.btn("r36g5") and T.ign() == ignZ + 1, "story 36 another mod's window on top: ignored")
    ModRef:SetSharedVariable(ZK, zBefore)
    tick()
    ok(T.agree("r36g5"), "story 36 another mod's window gone: still on r5")
    T.move()
    local R2 = SC.open{ id = "R36b" }
    local L2 = LS.create{ id = "r36bl", place = { screen = R2, corner = "top-left" }, size = { 300, 200 } }
    local rb = RS.create{ id = "r36br", place = { list = L2 } }
    B.create{ id = "r36bg", place = { row = rb }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r36bg") }
    local rb2 = RS.create{ id = "r36br2", place = { list = L2 } }
    B.create{ id = "r36bg2", place = { row = rb2 }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r36bg2") }
    tick()
    ok(T.agree("r36bg"), "story 36 covered: the top window holds focus")
    -- the window opened under a still pointer: an enter on its second row at that position is ignored too
    local ign2 = T.ign()
    T.hover(T.tagged("r36br2"))
    ok(T.ign() == ign2 + 1 and T.agree("r36bg"), "story 36 pointer still: a window opened under the pointer ignores the enter")
    T.move()
    T.hover(T.tagged("r36r2"))
    ok(T.agree("r36bg") and rec.focusId == "r36g5" and T.ign() == ign2 + 2, "story 36 covered: a covered window's row is ignored")
    local deref = Nucleus_Deref
    Nucleus_Deref = function() error("Nucleus_Deref: called off the game thread") end
    T.hover(T.tagged("r36br"))
    Nucleus_Deref = deref
    ok(T.agree("r36bg") and T.ign() == ign2 + 3, "story 36 off the game thread: ignored")
    SC.close(R2)
    ok(T.agree("r36g5") and T.strong("r36r5"), "story 36 covered: back on r5 after the close")
    -- Column: focus in column 2 of a 2-focusable row; hover a 1-focusable row: its only focusable
    T.move()
    T.hover(T.tagged("r36r7"))
    ok(T.agree("r36g7") and T.strong("r36r7"), "story 36 column: a hover lands on column 1 from column 1")
    ok(T.key(wr, D.right, INV_ACT) and T.agree("r36c7"), "story 36 column: RIGHT to the checkbox (column 2)")
    T.move()
    T.hover(T.tagged("r36r6"))
    ok(T.agree("r36g6") and T.strong("r36r6") and T.strip("r36r7"), "story 36 column: from column 2, a 1-focusable row gives its only focusable")
    -- Inside the hook, no instance alive: the plain band now (the material is cached), no load; strong on the tick
    kill(T.matOf("r36r6"))
    loads, gets = AS.stats.loads, F.getAssets
    local made = #F.mids
    T.move()
    T.hover(T.tagged("r36r3"))
    ok(T.agree("r36g3") and T.selected("r36r3") and T.tintIs(T.tagged("r36r3").matTint, theme.game.rowTint) and #F.mids == made
        and AS.stats.loads == loads and F.getAssets == gets, "story 36 in the hook, no instance: the plain band, nothing made or loaded", #F.mids - made)
    tick()
    ok(T.strong("r36r3") and #F.mids == made + 1, "story 36 in the hook: the tick makes the strong band", #F.mids - made)
    -- ... and nothing cached at all (assets reset): no load in the hook, no band yet (r3 loses its band; its strip needs
    -- the material too: a plain colour until it is re-styled); the tick completes the band and the face
    AS._reset()
    gets = F.getAssets
    T.move()
    T.hover(T.tagged("r36r4"))
    ok(T.agree("r36g4") and F.getAssets == gets and not T.selected("r36r4") and not T.strong("r36r4") and not T.strong("r36r3") and not T.selected("r36r3"),
        "story 36 in the hook, nothing cached: focus moves, no GetAsset, no band yet", F.getAssets - gets)
    tick()
    ok(T.strong("r36r4") and T.gearFaced("r36g4") and rec.lookRowId == "r36r4", "story 36 nothing cached: the tick completes the band and the face")
    T.key(wr, D.up, INV_ACT)
    -- Position unreadable (throws / returns nothing), now or at the key: the hover applies, even without a move
    local steps = { throw = { "r36g2", "r36r4", "r36g3", "r36r5" }, ["nil"] = { "r36g4", "r36r6", "r36g5", "r36r1" } }
    for _, mode in ipairs({ "throw", "nil" }) do
        local s = steps[mode]
        F.mouseFail = nil
        T.key(wr, D.up, INV_ACT)
        F.mouseFail = mode
        T.hover(T.tagged(s[2]))
        ok(SC.stats().focus == s[2]:gsub("r36r", "r36g") and T.strong(s[2]), "story 36 position unreadable now (" .. mode .. "): the hover applies", SC.stats().focus)
        T.key(wr, D.up, INV_ACT)
        ok(T.agree(s[3]), "story 36 position unreadable (" .. mode .. "): UP", SC.stats().focus)
        T.hover(T.tagged(s[4]))
        ok(SC.stats().focus == s[4]:gsub("r36r", "r36g") and T.strong(s[4]), "story 36 position unreadable at the key (" .. mode .. "): the hover applies", SC.stats().focus)
    end
    F.mouseFail = nil
    -- Body fails: one WARN, counted, the depth counters back
    local faults = FO.stats().faults
    local nW = countLogs("hover handling failed")
    FO._onHover({ get = function() error("ctx: boom") end })
    FO._onHover({ get = function() error("ctx: boom") end })
    ok(FO.stats().faults == faults + 2 and countLogs("hover handling failed") == nW + 1 and C.inDispatch == 0, "story 36 body fails: one WARN, each counted", FO.stats().faults - faults)
    T.move()
    T.hover(T.tagged("r36r5"))
    ok(T.agree("r36g5") and T.strong("r36r5"), "story 36 body fails: the next hover works")
    -- Old pak: no <Core>_OnHover on the row class: one WARN from RegisterHook, keys and clicks unchanged
    local S36 = FO._S
    local rh = RegisterHook
    RegisterHook = function(p, f) if p:find("_OnHover", 1, true) then error("RegisterHook: function not found") end return rh(p, f) end
    S36.hoverHooked = false
    local nH, nWarn = hookCount("Nucleus_OnHover"), countLogs("window rows: RegisterHook")
    tick(); tick()
    RegisterHook = rh
    ok(S36.hoverHooked == true and hookCount("Nucleus_OnHover") == nH and countLogs("window rows: RegisterHook") == nWarn + 1,
        "story 36 old pak: one WARN, tried once", countLogs("window rows: RegisterHook") - nWarn)
    ok(T.key(wr, D.down, INV_ACT) and T.agree("r36g6"), "story 36 old pak: keys unchanged")
    T.fire(T.CLICK, T.tagged("r36g2"))
    ok(T.agree("r36g2") and T.strong("r36r2"), "story 36 old pak: clicks unchanged")
    -- A click records the pointer: an enter at that position (the clicked row scrolled into view) is ignored
    T.move()
    T.fire(T.CLICK, T.tagged("r36g6"))
    local ignC = T.ign()
    T.hover(T.tagged("r36r3"))
    ok(T.agree("r36g6") and T.strong("r36r6") and T.ign() == ignC + 1, "story 36 click: an enter at the click's pointer position is ignored", SC.stats().focus)
    -- An enter into the focused row records the pointer: a following enter at that position is ignored
    T.move()
    T.hover(T.tagged("r36r6"))
    T.hover(T.tagged("r36r2"))
    ok(T.agree("r36g6") and T.strong("r36r6") and T.ign() == ignC + 3, "story 36 same row: the pointer is recorded, a following enter at it is ignored", SC.stats().focus)
    -- The window widget itself holds focus: the hover moves focus to the hovered row's focusable
    F.focus = T.screenOf("R36")
    T.move()
    T.hover(T.tagged("r36r4"))
    ok(T.agree("r36g4") and T.strong("r36r4") and T.strip("r36r6") and rec.lookRowId == "r36r4", "story 36 window holds focus: the hover moves it to the row's focusable", SC.stats().focus)
    SC.close(R)
    ok(rec.lookRowId == nil, "story 36 window closed: nothing recorded")
end

-- ---------------------------------------------------------------- core story 39: a focus chip on the focused control
-- A chip is a button's (a checkbox's) face from an instance of the selection material in the chip colours (normal and
-- hover brush), its content in the ink (story 41), an icon-only one's Btn scaled by s and its Content by 1 / s; a choice's or a
-- slider's Background from that instance (a slider's number in the ink through its box's content tint). One input mode per
-- Lua state (FO._mode): keys from a navigation key, mouse from a real pointer move into a row and from every click.
-- T.chipMid(id): the instance a control shows, or nil.
function T.isChipMid(m)
    if not (m and m.__class == "MaterialInstanceDynamic" and m.Parent == T.SEL) then return false end
    local c, t = m.params.CinematicBaseColor, theme.game.focusChipColors.CinematicBaseColor
    return c ~= nil and T.near(c.R, t.r) and T.near(c.G, t.g) and T.near(c.B, t.b)
end
function T.chipMid(id)
    local w = T.tagged(id)
    if not w then return nil end
    if w.Btn then return (w.lastFace == "mats" and w.mats and T.isChipMid(w.mats[1]) and w.mats[2] == w.mats[1]) and w.mats[1] or nil end
    return T.isChipMid(w.mat) and w.mat or nil
end
function T.scaleIs(i, sx, sy) return i.scale ~= nil and T.near(i.scale[1], sx) and T.near(i.scale[2], sy or sx) end
-- A chipped button: the instance as both brushes, the focus look on, content in the chip's ink (story 41:
-- theme.game.focusChipInk), scale s (1: none set or 1).
function T.inkIs(c, i) local k = theme.game.focusChipInk; return T.near(c[i], k.r) and T.near(c[i + 1], k.g) and T.near(c[i + 2], k.b) and T.near(c[i + 3], k.a) end
-- Core story 42: a checkbox's content keeps its own colours on the chip (dimmed, the game's text / text hover, or white).
function T.colIs(c, i, k) return T.near(c[i], k.r) and T.near(c[i + 1], k.g) and T.near(c[i + 2], k.b) and T.near(c[i + 3], k.a) end
function T.ownIs(el, c)
    local n, h = theme.white, theme.white
    if el.dimmed then n, h = theme.dimmed, theme.dimmed elseif el.gameFace then n, h = theme.game.text, theme.game.textHover end
    return T.colIs(c, 1, n) and T.colIs(c, 5, h)
end
function T.contentOk(id, c)
    if C.els[id].kind == "checkbox" then return T.ownIs(C.els[id], c) end
    return T.inkIs(c, 1) and T.inkIs(c, 5)
end
-- Core story 42: a checkbox's IconBack shown in theme.game.focusChipBack (true), hidden or never shown (false).
function T.backShown(w)
    local b, k = w.back, theme.game.focusChipBack
    return b ~= nil and b[1] == true and T.near(b[2], k.r) and T.near(b[3], k.g) and T.near(b[4], k.b) and T.near(b[5], k.a)
end
function T.backHidden(w) return w.back == nil or w.back[1] == false end
function T.chipped(id, s)
    local w = T.tagged(id)
    if not (w and T.chipMid(id) and w.focusLook == true and w.content) then return false end
    if not T.contentOk(id, w.content) then return false end
    if C.els[id].kind == "checkbox" and not (T.noBackOk or T.backShown(w)) then return false end
    if C.els[id].kind ~= "checkbox" and w.back ~= nil then return false end -- only a checkbox ever shows it
    if s and s ~= 1 then return T.scaleIs(w.Btn, s) and T.scaleIs(w.Content, 1 / s) end
    return w.Btn.scale == nil or T.scaleIs(w.Btn, 1)
end
-- A button without the chip: no chip brush, render scales 1 (or never set).
function T.plainScale(w) return (w.Btn.scale == nil or T.scaleIs(w.Btn, 1)) and (w.Content.scale == nil or T.scaleIs(w.Content, 1)) end
function T.noChip(id)
    local w = T.tagged(id)
    return w ~= nil and T.chipMid(id) == nil and (not w.Btn or T.plainScale(w)) and (C.els[id] and C.els[id].chipOn == nil) and T.backHidden(w)
end
-- An element whose live widget shows a chip (a closed window's elements keep no widget: a new one starts without it).
function T.anyChip() for _, el in pairs(C.els) do if el.chipOn and T.tagged(el.id) then return el.id end end return nil end
-- The checkbox's own look (game look, icon only: no face, the game's text colours) after a chip.
function T.cbOwn(id)
    local w = T.tagged(id)
    return w ~= nil and w.colors ~= nil and w.colors[4] == 0 and w.focusLook == false and T.plainScale(w)
        and T.near(w.content[1], theme.game.text.r) and C.els[id].chipOn == nil and T.backHidden(w)
end
-- A slider's number box content tint: the chip's ink (theme.game.focusChipInk) over the game's text colour, or nil.
function T.inkNumber(id)
    local w = T.tagged(id)
    local t, c, k = w and w.Background and w.Background.tint, theme.game.text, theme.game.focusChipInk
    return t ~= nil and T.near(t.R * c.r, k.r) and T.near(t.G * c.g, k.g) and T.near(t.B * c.b, k.b) and T.near(t.A, k.a)
end
T.S39 = 36 / 28 -- iconSize 28, p = 4 (listRowPadX / Y 4, tight gap 8): (28 + 2 * 4) / 28
do
    -- Story 39's fakes: a row's Background Border (SetPadding) and a slider's (SetContentColorAndOpacity).
    local WBL = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
    local base = WBL.Create
    WBL.Create = function(self, world, c, owner)
        local w = base(self, world, c, owner)
        if w.__class == "WBP_NucleusRow_C" then
            w.Background = { SetPadding = function(s, m) s.pad = { m.Left, m.Top, m.Right, m.Bottom }; s.calls = (s.calls or 0) + 1 end }
            -- as the Blueprint: the background functions set the same padding all round
            local sbm, sbp = w.SetBackgroundMaterial, w.SetBackgroundPadding
            function w:SetBackgroundMaterial(m, r, g, b, a, p) self.Background.pad = { p, p, p, p }; return sbm(self, m, r, g, b, a, p) end
            function w:SetBackgroundPadding(p) self.Background.pad = { p, p, p, p }; return sbp(self, p) end
        elseif w.__class == "WBP_NucleusSlider_C" then
            w.Background = { SetContentColorAndOpacity = function(s, col)
                if s.throw then error("SetContentColorAndOpacity: boom") end
                s.tint = col
            end }
            local sfl = w.SetFocusLook
            function w:SetFocusLook(on) self.Background.tint = nil; return sfl(self, on) end -- the generated tint replaces ours
        end
        return w
    end
end
do
    local AS = require("nucleus.ui.assets")
    AS._reset()
    FO._noChip = false
    local faults0 = FO.stats().faults
    C.forgetWarning("focus chip")
    local g = theme.game
    FO._input("keys")
    local R = SC.open{ id = "R39" }
    local wr = T.screenOf("R39")
    local rec = C.windows["R39"]
    local L = LS.create{ id = "r39l", place = { screen = R, corner = "top-left" }, size = { 600, 500 } }
    local rows = {}
    for i = 1, 4 do -- a checkbox and a gear in an unstyled list row (listRowPad 4) with a tight gap (8): p = 4
        rows[i] = RS.create{ id = "r39r" .. i, place = { list = L } }
        CK.create{ id = "r39c" .. i, place = { row = rows[i] }, onChange = T.rec("r39c" .. i) }
        X.create{ id = "r39n" .. i, text = "MOD " .. i, place = { row = rows[i], fill = 4 } }
        B.create{ id = "r39g" .. i, place = { row = rows[i] }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r39g" .. i) }
    end
    rows[5] = RS.create{ id = "r39r5", place = { list = L } }
    CH.create{ id = "r39ch", options = { "LOW", "MID", "HIGH" }, selected = 1, place = { row = rows[5] }, onChange = T.rec("r39ch") }
    rows[6] = RS.create{ id = "r39r6", place = { list = L } }
    SL.create{ id = "r39sl", min = 0, max = 10, step = 1, defaultValue = 5, place = { row = rows[6] }, onChange = T.rec("r39sl") }
    rows[7] = RS.create{ id = "r39r7", place = { list = L }, gap = "compact" }
    B.create{ id = "r39g7", place = { row = rows[7] }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r39g7") }
    rows[8] = RS.create{ id = "r39r8", place = { list = L } }
    B.create{ id = "r39b8", label = "TOGGLE", place = { row = rows[8] }, onClick = T.rec("r39b8") }
    B.create{ id = "r39lone", place = { screen = R, corner = "bottom-right" }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r39lone") }
    local rowOff = RS.create{ id = "r39off", place = { screen = R, corner = "top-right" } } -- a row outside a list
    X.create{ id = "r39offt", text = "NOT IN A LIST", place = { row = rowOff } }
    -- Plain-look list rows (the solid background branch): unstyled (padding 0) and padded (tight 4)
    local rp0 = RS.create{ id = "r39p0", place = { list = L }, style = { look = "plain" } }
    X.create{ id = "r39p0t", text = "PLAIN", place = { row = rp0 } }
    local rp4 = RS.create{ id = "r39p4", place = { list = L }, style = { look = "plain", padding = "tight" } }
    X.create{ id = "r39p4t", text = "PLAIN 4", place = { row = rp4 } }
    tick()
    -- Taller list rows: the row's Background padding is its style's (0) plus listRowPadX / listRowPadY; not outside a list
    local rb = T.tagged("r39r2").Background
    ok(theme.listRowPadX == 4 and theme.listRowPadY == 4 and rb.pad and rb.pad[1] == 4 and rb.pad[2] == 4 and rb.pad[3] == 4 and rb.pad[4] == 4,
        "story 39 list row: its padding grows by listRowPadX / listRowPadY", rb.pad and table.concat(rb.pad, ","))
    local op = T.tagged("r39off").Background.pad
    ok((op == nil or (op[1] == 0 and op[2] == 0)) and select(2, X._rowPad(C.els["r39off"])) == 0, "story 39 a row outside a list: no extra padding")
    local function padIs(id, p, py) py = py or p local q = T.tagged(id).Background.pad return q ~= nil and q[1] == p and q[2] == py and q[3] == p and q[4] == py end
    T.NUX = theme.themes["polar-night"].listRowPadX -- UI design system story 1: plain is polar-night, on its own space scale
    T.NUY = theme.themes["polar-night"].listRowPadY -- story 14: polar-night rows are tighter in Y (rowPadY)
    ok(padIs("r39p0", T.NUX, T.NUY) and padIs("r39p4", T.NUX + theme.themes["polar-night"].padding.tight, T.NUY + theme.themes["polar-night"].padding.tight), "story 39 plain (polar-night) list rows: style padding plus listRowPadX / Y on the first build",
        table.concat(T.tagged("r39p0").Background.pad or {}, ",") .. " / " .. table.concat(T.tagged("r39p4").Background.pad or {}, ","))
    X._backgroundStyle(C.els["r39p0"], T.tagged("r39p0"), false)
    X._backgroundStyle(C.els["r39p4"], T.tagged("r39p4"), false)
    ok(padIs("r39p0", T.NUX, T.NUY) and padIs("r39p4", T.NUX + theme.themes["polar-night"].padding.tight, T.NUY + theme.themes["polar-night"].padding.tight) and T.tagged("r39p4").mat == nil, "story 39 plain (polar-night) list rows: the same after a re-style (solid background)")
    -- Keys on a row: the window opens (keys mode) on r1's checkbox: the chip (its own instance, not the band's), the ink, scaled
    local cw = T.tagged("r39c1")
    local mid = T.chipMid("r39c1")
    ok(FO._mode() == "keys" and T.agree("r39c1") and T.chipped("r39c1", T.S39) and T.strong("r39r1"), "story 39 open in keys mode: r1's checkbox has the chip (scale s, content 1 / s), r1 the band")
    ok(T.tagged("r39r1").Background.pad[2] == 4, "story 39 band: the focused list row keeps its taller padding")
    ok(mid and mid ~= T.matOf("r39r1") and mid.name == "None" and mid.flags == 1 and T.tintIs({ cw.mats[3], cw.mats[4], cw.mats[5], cw.mats[6] }, g.focusChipTint),
        "story 39 open: an unnamed transient instance of its own, in focusChipTint")
    local cbase = mid and mid.params.CinematicWearColor
    ok(cbase and T.near(cbase.R, g.focusChipColors.CinematicWearColor.r), "story 39 open: the chip's wear colour is the theme's")
    -- Story 41, UI design system story 1: one chip colour, the polar-night accent #6dd5ed in linear, drives the instance's
    -- base and wear and the solid chip
    do
        local function lin(c) c = c / 255; return c <= 0.04045 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4 end
        local function isCol(c, k) return c ~= nil and T.near(c.R or c.r, k.r) and T.near(c.G or c.g, k.g) and T.near(c.B or c.b, k.b) and T.near(c.A or c.a, k.a) end
        local k = g.focusChipColor
        ok(math.abs(k.r - lin(0x6d)) < 1e-3 and math.abs(k.g - lin(0xd5)) < 1e-3 and math.abs(k.b - lin(0xed)) < 1e-3 and k.a == 1,
            "story 41 focusChipColor is the accent #6dd5ed in linear", string.format("%.4f %.4f %.4f", k.r, k.g, k.b))
        ok(mid and isCol(mid.params.CinematicBaseColor, k) and isCol(mid.params.CinematicWearColor, k), "story 41 the chip instance's base and wear are focusChipColor")
        ok(isCol(g.focusChipColors.CinematicBaseColor, k) and isCol(g.focusChipColors.CinematicWearColor, k) and isCol(g.focusChipSolid, k),
            "story 41 the theme's chip colours and solid chip derive from focusChipColor")
        ok(g.focusChipColors.CinematicBaseColor ~= k and g.focusChipSolid ~= k, "story 41 the derived colours are copies (no shared table)")
    end
    ok(cw.mats[7] == 0 and cw.mats[8] == 0 and cw.mats[9] == 0 and cw.mats[10] == 0 and cw.mats[11] == 0, "story 39 open: the icon-only face keeps its own padding and minimum height (0)")
    ok(T.noChip("r39g1") and T.tagged("r39g1").mats == nil, "story 39 open: r1's gear keeps its own look")
    ok(FO._chipPad(C.els["r39c1"]) == 4, "story 39 p = min(4, gap 8 / 2, row pad 0 + 4)", FO._chipPad(C.els["r39c1"]))
    -- Right / Left
    ok(T.key(wr, D.right, INV_ACT) and T.agree("r39g1") and T.chipped("r39g1", T.S39) and T.cbOwn("r39c1"), "story 39 RIGHT: the gear gets the chip, the checkbox its own look and scale 1")
    ok(T.chipMid("r39g1") == mid, "story 39 RIGHT: the same instance")
    ok(T.key(wr, D.left, INV_ACT) and T.agree("r39c1") and T.chipped("r39c1", T.S39) and T.noChip("r39g1") and T.gearOwn("r39g1"), "story 39 LEFT: back on the checkbox; the gear's own dimmed look")
    -- Up / Down: r2's control in the same column; r1's control and row restored
    ok(T.key(wr, D.down, INV_ACT) and T.agree("r39c2") and T.chipped("r39c2", T.S39) and T.cbOwn("r39c1") and T.strong("r39r2") and T.strip("r39r1"),
        "story 39 DOWN: r2's checkbox gets the chip, r1's checkbox and row their own look")
    ok(T.tagged("r39r1").Background.pad[2] == 4, "story 39 DOWN: the unfocused row keeps its taller padding")
    -- Hover: focus and band on r4, no chip anywhere (mouse mode)
    T.move()
    T.hover(T.tagged("r39r4"))
    ok(T.agree("r39c4") and T.strong("r39r4") and FO._mode() == "mouse" and T.anyChip() == nil and T.cbOwn("r39c2"), "story 39 hover: focus and band on r4, no chip anywhere", T.anyChip())
    local c4 = T.tagged("r39c4")
    ok(c4.mats and c4.mats[1] == T.SEL and c4.focusLook == true and T.plainScale(c4), "story 39 hover: r4's checkbox shows story 28's face (selection, no scale)")
    -- A key at a line end (LEFT from column 1): nothing moves, the chip comes back at once
    ok(T.key(wr, D.left, INV_ACT) and T.agree("r39c4") and FO._mode() == "keys" and T.chipped("r39c4", T.S39), "story 39 key at a line end after a hover: the chip on the same element at once")
    -- Hover into the row already holding focus: mouse mode, the chip goes
    T.move()
    T.hover(T.tagged("r39r4"))
    ok(T.agree("r39c4") and FO._mode() == "mouse" and T.noChip("r39c4") and c4.focusLook == true, "story 39 same-row hover: the chip goes, the focus look stays")
    -- An enter under a still pointer (content moving) is no input: the mode stays
    T.key(wr, D.left, INV_ACT)
    T.hover(T.tagged("r39r3"))
    ok(T.agree("r39c4") and FO._mode() == "keys" and T.chipped("r39c4", T.S39), "story 39 still pointer: an enter is no input, the chip stays")
    -- Key after hover: DOWN brings the chip on the new element
    T.move()
    T.hover(T.tagged("r39r3"))
    ok(T.agree("r39c3") and T.noChip("r39c3"), "story 39 hover r3: no chip")
    ok(T.key(wr, D.down, INV_ACT) and T.agree("r39c4") and T.chipped("r39c4", T.S39) and T.noChip("r39c3"), "story 39 DOWN after a hover: the chip on the new element at once")
    -- Click with a pointer move on r3's gear: focus there, no chip
    T.move()
    T.fire(T.CLICK, T.tagged("r39g3"))
    ok(T.agree("r39g3") and FO._mode() == "mouse" and T.anyChip() == nil and T.cbOwn("r39c4"), "story 39 click with a move: focus on r3's gear, no chip", T.anyChip())
    -- A click always counts as mouse: also with the pointer still, after a key
    T.key(wr, D.left, INV_ACT)
    ok(T.agree("r39c3") and FO._mode() == "keys" and T.chipped("r39c3", T.S39), "story 39 key: r3's checkbox chipped")
    T.fire(T.CLICK, T.tagged("r39g3"))
    ok(T.agree("r39g3") and FO._mode() == "mouse" and T.anyChip() == nil, "story 39 click with the pointer still: mouse, no chip", T.anyChip())
    -- Clicking the already-focused control after a key: mouse, its chip goes at once
    T.key(wr, D.left, INV_ACT); T.key(wr, D.right, INV_ACT)
    ok(T.agree("r39g3") and T.chipped("r39g3", T.S39), "story 39 keys back on r3's gear: chipped")
    T.fire(T.CLICK, T.tagged("r39g3"))
    ok(T.agree("r39g3") and FO._mode() == "mouse" and T.noChip("r39g3"), "story 39 click on the focused control: mouse, its chip goes")
    -- Accept (Enter / gamepad A): left to the Button, whose click is the key's: onChange once, the chip stays
    T.key(wr, D.left, INV_ACT)
    local nch = T.ncalls("r39c3")
    ok(T.key(wr, INV_DIR, A.accept) == false and FO._mode() == "keys", "story 39 accept: left to the Button, keys mode")
    T.fire(T.CLICK, T.tagged("r39c3"))
    ok(T.ncalls("r39c3") == nch + 1 and T.agree("r39c3") and FO._mode() == "keys" and T.chipped("r39c3", T.S39), "story 39 accept's click: onChange once, the chip stays")
    -- The accept counts once: the next click is the mouse's
    T.fire(T.CLICK, T.tagged("r39c3"))
    ok(FO._mode() == "mouse" and T.noChip("r39c3"), "story 39 accept counts once: the next click is the mouse's")
    -- A click on another element after an accept, or a late one, is the mouse's
    T.key(wr, INV_DIR, A.accept)
    T.fire(T.CLICK, T.tagged("r39g3"))
    ok(FO._mode() == "mouse" and T.agree("r39g3"), "story 39 accept, then a click elsewhere: mouse")
    T.key(wr, D.left, INV_ACT)
    T.key(wr, INV_DIR, A.accept)
    clock = clock + 2000000
    T.fire(T.CLICK, T.tagged("r39c3"))
    ok(FO._mode() == "mouse" and T.noChip("r39c3"), "story 39 accept, a click 2 s later: mouse")
    -- Another key after an accept cancels it: a click on that element then is the mouse's
    T.key(wr, D.left, INV_ACT)
    T.key(wr, INV_DIR, A.accept)
    T.key(wr, D.right, INV_ACT); T.key(wr, D.left, INV_ACT)
    T.fire(T.CLICK, T.tagged("r39c3"))
    ok(FO._mode() == "mouse" and T.noChip("r39c3"), "story 39 accept, another key, then a click: mouse")
    -- A key left to a text box (keyboard focus on something else in the window) is still an input of the keys
    local keep = F.focus
    F.focus = { HasKeyboardFocus = function() return true end }
    ok(T.key(wr, D.down, INV_ACT) == false and FO._mode() == "keys", "story 39 a key left to a text box: keys mode")
    F.focus = keep
    T.key(wr, D.left, INV_ACT)
    ok(T.agree("r39c3") and T.chipped("r39c3", T.S39), "story 39 keys again: r3's checkbox chipped")
    -- Choice and slider in a row (keys): their Background is the chip, no scale, text in the ink
    T.key(wr, D.down, INV_ACT)
    ok(T.key(wr, D.down, INV_ACT) and T.agree("r39ch") and T.chipMid("r39ch") == mid and T.tagged("r39ch").pad == 0 and T.tintIs(T.tagged("r39ch").matTint, g.focusChipTint),
        "story 39 keys, choice in a row: its Background is the chip")
    local chw = T.tagged("r39ch")
    ok(chw.look and T.inkIs(chw.look, 3) and chw.focusLook == true, "story 39 keys, choice: its value in the chip's ink, its focus look on")
    ok(T.key(wr, D.right, INV_ACT) and T.agree("r39ch") and T.chipMid("r39ch") == mid and T.last("r39ch") ~= nil and FO._mode() == "keys", "story 39 keys, choice: RIGHT steps it, the chip stays")
    -- UI design system story 28: a chipped choice drawn with its font uncached is "solid" with a redraw queued; the next
    -- UI tick (outside hooks) loads the font and completes the chip; an unloadable font stops after three tries
    do
        local fkey = "font:" .. C.themeOf(C.els["r39ch"]).controlFont.font
        local fs = AS.SPEC[fkey]
        local fpath = fs.pkg .. "." .. fs.name
        local fo = F.objects[fpath]
        local eo, epath = F.objects["/Engine/EngineFonts/Roboto.Roboto"], "/Engine/EngineFonts/Roboto.Roboto" -- the chip falls back to it
        local function refocus() T.key(wr, D.up, INV_ACT) T.key(wr, D.down, INV_ACT) end
        local function uncache() fo.__alive, eo.__alive, F.missing[fpath], F.missing[epath] = false, false, true, true end
        local function restore() fo.__alive, eo.__alive, F.missing[fpath], F.missing[epath] = true, true, nil, nil end
        uncache()
        refocus()
        local el = C.els["r39ch"]
        ok(T.agree("r39ch") and el.chipOn == "solid" and IM._laterKeep() ~= nil, "story 28 chip, font uncached: solid, a redraw queued", tostring(el.chipOn))
        restore()
        IM._flushLater()
        ok(el.chipOn == "strong" and el.chipTries == nil, "story 28 chip: the next tick completes it and clears the tries", tostring(el.chipOn) .. "/" .. tostring(el.chipTries))
        uncache()
        refocus()
        for _ = 1, 6 do IM._flushLater() end
        ok(el.chipOn == "solid" and el.chipTries == 3 and IM._laterKeep() == nil, "story 28 chip, unloadable font: three redraws, then it stops", tostring(el.chipTries))
        restore()
        AS.get(fkey)
        refocus()
        ok(T.agree("r39ch") and el.chipOn == "strong" and el.chipTries == nil, "story 28 chip: healed by the next focus, tries cleared", tostring(el.chipOn))
    end
    ok(T.key(wr, D.down, INV_ACT) and T.agree("r39sl") and T.chipMid("r39sl") == mid and T.tagged("r39sl").pad == 0 and T.inkNumber("r39sl") and T.tagged("r39sl").focusLook == true,
        "story 39 keys, slider in a row: its Background is the chip, its number in the ink")
    ok(T.matOf("r39ch") == T.STRIP and C.els["r39ch"].chipOn == nil and chw.look and T.near(chw.look[3], g.text.r), "story 39 choice unfocused: its own strip and text colour")
    ok(T.key(wr, D.right, INV_ACT) and T.agree("r39sl") and T.inkNumber("r39sl") and T.chipMid("r39sl") == mid, "story 39 keys, slider: RIGHT nudges it, the chip and the ink number stay")
    -- A hover while a text box of the window holds keyboard focus (typing in the slider's number box) changes nothing:
    -- the mode stays keys, the chip stays
    local keepF = F.focus
    F.focus = { HasKeyboardFocus = function() return true end }
    T.move()
    T.hover(T.tagged("r39r5"))
    ok(FO._mode() == "keys" and C.els["r39sl"].chipOn == "strong" and T.inkNumber("r39sl"), "story 39 hover while a text box holds focus: mode keys, the chip stays")
    F.focus = keepF
    -- A commit of the number box (Enter) is no click: keys mode, the chip stays
    T.tagged("r39sl").text = "7"
    T.fire(T.COMMIT, T.tagged("r39sl"))
    ok(T.agree("r39sl") and FO._mode() == "keys" and C.els["r39sl"].chipOn == "strong" and T.chipMid("r39sl") == mid, "story 39 slider commit: keys mode, the chip stays")
    -- The same controls in mouse mode: no chip, their own look with the focus look (story 27)
    T.move()
    T.hover(T.tagged("r39r5"))
    ok(T.agree("r39ch") and FO._mode() == "mouse" and T.matOf("r39ch") == T.STRIP and chw.focusLook == true and C.els["r39ch"].chipOn == nil and T.near(chw.look[3], g.text.r),
        "story 39 mouse, choice: no chip, its own strip and the focus look")
    ok(T.matOf("r39sl") == T.STRIP and C.els["r39sl"].chipOn == nil and not T.inkNumber("r39sl") and T.tagged("r39sl").focusLook == false, "story 39 slider unfocused: its own strip, its number its own")
    T.move()
    T.hover(T.tagged("r39r6"))
    ok(T.agree("r39sl") and T.matOf("r39sl") == T.STRIP and C.els["r39sl"].chipOn == nil and T.tagged("r39sl").focusLook == true and not T.inkNumber("r39sl"),
        "story 39 mouse, slider: no chip, its own strip and the focus look")
    T.move()
    T.hover(T.tagged("r39r8"))
    local bw = T.tagged("r39b8")
    ok(T.agree("r39b8") and C.els["r39b8"].chipOn == nil and bw.focusLook == true and T.chipMid("r39b8") == nil, "story 39 mouse, labelled button: no chip, its focus look")
    -- Every control kind in both modes, through the one decision (lookOf)
    local kinds = { { "r39c1", "chip", "face" }, { "r39g1", "chip", "face" }, { "r39ch", "chip", "hover" }, { "r39sl", "chip", "hover" },
        { "r39b8", "chip", "hover" }, { "r39lone", "face", "face" }, { "#close:R39", "hover", "hover" } }
    for _, m in ipairs({ "keys", "mouse" }) do
        FO._input(m)
        for _, k in ipairs(kinds) do
            local want = m == "keys" and k[2] or k[3]
            ok(FO._lookOf(C.els[k[1]], true) == want and FO._lookOf(C.els[k[1]], false) == "off", "story 39 lookOf " .. m .. " " .. k[1] .. ": " .. want, FO._lookOf(C.els[k[1]], true))
        end
    end
    ok(FO._lookOf({ kind = "gchoice", panel = C.els["r39r5"] }, true) == "hover", "story 39 lookOf: the game picker never gets a chip")
    -- A mode change re-applies the current look at once: keys gives the chip on the hovered labelled button
    FO._input("keys")
    ok(T.agree("r39b8") and T.chipped("r39b8"), "story 39 mode change to keys: the focused labelled button chipped at once")
    ok(bw.mats[7] == g.buttonPadding.l and bw.mats[8] == g.buttonPadding.t and bw.mats[11] == g.buttonMinHeight and bw.Btn.scale == nil, "story 39 labelled button: its own padding and minimum height, no scale")
    -- Narrow gap: a compact row (gap 4): p = 2
    ok(T.key(wr, D.up, INV_ACT) and T.agree("r39g7") and FO._chipPad(C.els["r39g7"]) == 2 and T.chipped("r39g7", 32 / 28), "story 39 narrow gap: p = 2", FO._chipPad(C.els["r39g7"]))
    ok(C.els["r39b8"].chipOn == nil and bw.focusLook == false and T.chipMid("r39b8") == nil, "story 39 labelled button unfocused: its own look")
    -- Lone control and BACK: no chip (story 28's looks)
    T.key(wr, D.down, INV_ACT)
    ok(T.key(wr, D.down, INV_ACT) and T.agree("r39lone") and T.noChip("r39lone") and T.gearFaced("r39lone"), "story 39 lone control: no chip, story 28's face")
    ok(T.key(wr, D.down, INV_ACT) and T.agree("#close:R39") and T.anyChip() == nil and T.tagged("#close:R39").focusLook == true, "story 39 BACK: no chip, its own focus look")
    -- Switch off: the plain band, the chip unchanged
    for _ = 1, 12 do T.key(wr, D.up, INV_ACT) end
    ok(T.agree("r39c1") and FO._mode() == "keys", "story 39 back on r1's checkbox")
    -- BACK of a window over this one, clicked for real (its internal button): after the Accept key, the key's (the chip
    -- below stays); without it, the mouse's (no chip on the window below)
    SC.open{ id = "R39x" }
    ok(T.agree("#close:R39x") and FO._mode() == "keys", "story 39 upper window: its BACK holds focus")
    T.key(T.screenOf("R39x"), INV_DIR, A.accept)
    T.fire(T.CLICK, T.tagged("#close:R39x"))
    ok(C.windows["R39x"] == nil or not C.windows["R39x"].open, "story 39 accept on BACK, its real click: the upper window closed")
    ok(FO._mode() == "keys" and T.agree("r39c1") and T.chipped("r39c1", T.S39), "story 39 accept on BACK, its real click: keys mode, the chip below")
    SC.open{ id = "R39x" }
    T.fire(T.CLICK, T.tagged("#close:R39x"))
    ok(FO._mode() == "mouse" and T.agree("r39c1") and T.noChip("r39c1") and T.anyChip() == nil, "story 39 a real click on BACK: mouse mode, no chip on the window below", T.anyChip())
    T.key(wr, D.left, INV_ACT)
    ok(FO._mode() == "keys" and T.chipped("r39c1", T.S39), "story 39 a key after: the chip back")
    g.focusRowStrong = false
    T.key(wr, D.down, INV_ACT)
    ok(T.agree("r39c2") and T.selected("r39r2") and T.chipped("r39c2", T.S39) and T.chipMid("r39c2") == mid, "story 39 switch off: the plain band, the chip unchanged")
    g.focusRowStrong = true
    T.key(wr, D.up, INV_ACT)
    -- Re-style while focused: its own look at once, scale 1; the tick puts the chip back
    B.create{ id = "r39g1", place = { row = rows[1] }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r39g1") }
    T.key(wr, D.right, INV_ACT)
    ok(T.agree("r39g1") and T.chipped("r39g1", T.S39), "story 39 re-style: on r1's gear, chipped")
    B.create{ id = "r39g1", place = { row = rows[1] }, icon = { icon = "gear" }, iconSize = 28, dimmed = false, onClick = T.rec("r39g1") }
    local g1 = T.tagged("r39g1")
    ok(C.els["r39g1"].chipOn == nil and T.plainScale(g1) and T.chipMid("r39g1") == nil, "story 39 re-style: its own look at once, scale 1")
    tick()
    ok(T.chipped("r39g1", T.S39), "story 39 re-style: the tick puts the chip back")
    local mc = g1.matCalls
    tick()
    ok(g1.matCalls == mc, "story 39 tick: chipped already, no widget call")
    -- Re-style of a focused choice and slider: their own look at once, the tick puts the chip back
    for _ = 1, 4 do T.key(wr, D.down, INV_ACT) end
    ok(T.agree("r39ch") and T.chipMid("r39ch") == mid, "story 39 re-style: on the choice, chipped")
    X.KIND.choice.style(C.els["r39ch"], T.tagged("r39ch"), false) -- a re-style (as text.lua's restyle pass)
    ok(C.els["r39ch"].chipOn == nil and T.chipMid("r39ch") == nil, "story 39 re-style: the choice's own look at once")
    tick()
    ok(T.chipMid("r39ch") == mid and C.els["r39ch"].chipOn ~= nil, "story 39 re-style: the tick puts the choice's chip back")
    T.key(wr, D.down, INV_ACT)
    X.KIND.slider.style(C.els["r39sl"], T.tagged("r39sl"), false)
    ok(C.els["r39sl"].chipOn == nil and T.chipMid("r39sl") == nil, "story 39 re-style: the slider's own look at once")
    tick()
    ok(T.chipMid("r39sl") == mid and T.inkNumber("r39sl"), "story 39 re-style: the tick puts the slider's chip and ink number back")
    for _ = 1, 5 do T.key(wr, D.up, INV_ACT) end
    ok(T.agree("r39c1"), "story 39 back on r1's checkbox", SC.stats().focus)
    -- No instance in a hook: a solid chip now, no asset load; the instance chip after the tick
    T.key(wr, D.left, INV_ACT)
    kill(mid)
    local loads, gets, made = AS.stats.loads, F.getAssets, #F.mids
    T.key(wr, D.down, INV_ACT)
    local c2 = T.tagged("r39c2")
    local sol = g.focusChipSolid
    ok(T.agree("r39c2") and C.els["r39c2"].chipOn == "solid" and c2.colors and T.near(c2.colors[1], sol.r) and T.near(c2.colors[4], sol.a) and c2.colors[13] == 0
        and T.scaleIs(c2.Btn, T.S39) and T.contentOk("r39c2", c2.content), "story 39 in a hook, no instance: a solid chip now (a checkbox: its own colours, story 42; scaled)")
    ok(AS.stats.loads == loads and F.getAssets == gets and #F.mids == made, "story 39 in a hook: no asset load, nothing made", AS.stats.loads - loads)
    tick()
    ok(T.chipped("r39c2", T.S39) and C.els["r39c2"].chipOn == "strong" and #F.mids >= made + 1, "story 39 in a hook: the tick upgrades it to the instance chip")
    mid = T.chipMid("r39c2")
    -- Element gone: the recovered element gets the chip; a dead widget is skipped without a call
    local c2calls = c2.matCalls
    CK.remove(C.els["r39c2"].handle)
    ok(T.agree("r39g2") and T.chipped("r39g2", T.S39) and c2.matCalls == c2calls, "story 39 element removed: the chip on the recovered element, none on the dead one")
    -- Cover: the covered window's control loses the chip; back on return
    local R2 = SC.open{ id = "R39b" }
    local g2 = T.tagged("r39g2")
    ok(T.noChip("r39g2") and T.gearOwn("r39g2") and T.plainScale(g2), "story 39 cover: the covered control's own look, scale 1")
    SC.close(R2)
    ok(T.agree("r39g2") and T.chipped("r39g2", T.S39), "story 39 cover: the chip back after the close")
    -- Widget call fails: SetRenderScale throws: one WARN, the chip's face on, focus unchanged; the tick retries
    local nW = countLogs("the focus chip failed")
    local faults = FO.stats().chipFaults
    T.tagged("r39g3").Btn.throwScale = true
    T.key(wr, D.down, INV_ACT) -- r2 has one control left: r3's first column
    T.key(wr, D.right, INV_ACT)
    T.key(wr, D.left, INV_ACT); T.key(wr, D.right, INV_ACT)
    ok(T.agree("r39g3") and T.chipMid("r39g3") ~= nil and C.els["r39g3"].chipOn == "pending" and countLogs("the focus chip failed") == nW + 1 and FO.stats().chipFaults > faults,
        "story 39 SetRenderScale throws: the chip's face, one WARN, focus moved", countLogs("the focus chip failed") - nW)
    T.tagged("r39g3").Btn.throwScale = false
    tick()
    ok(T.agree("r39g3") and T.chipped("r39g3", T.S39) and C.els["r39g3"].chipOn == "strong", "story 39 SetRenderScale fixed: the tick completes the chip")
    T.tagged("r39g3").Btn.throwScale = true
    C.forgetWarning("focus chip scale")
    local nS = countLogs("focus chip")
    T.key(wr, D.up, INV_ACT)
    ok(T.agree("r39g2") and C.els["r39g3"].chipOn == nil and T.chipMid("r39g3") == nil and T.gearOwn("r39g3") and countLogs("focus chip") == nS + 1,
        "story 39 a scale that can't be reset: its own look, one WARN", countLogs("focus chip") - nS)
    T.tagged("r39g3").Btn.throwScale = false
    -- Close: own look, scale 1
    SC.close(R)
    ok(rec.lookId == nil and rec.lookRowId == nil and C.els["r39g2"].ref == nil, "story 39 window closed: its widgets went with it, nothing recorded")
    -- Reopened by the keys: the new widgets start without a chip; the keys put it on the first control
    R = SC.open{ id = "R39" }
    tick()
    local first = SC.stats().focus
    ok(first ~= nil and C.els[first].chipOn == "strong" and T.chipped(first, T.S39) and #T.tagged(first).Btn.scale == 2, "story 39 reopened in keys mode: the first control chipped on its new widget", first)
    SC.close(R)
    -- A window opened by a mouse click: no chip until a key
    local Rm = SC.open{ id = "R39m" }
    local nl, Rn
    B.create{ id = "r39open", label = "OPEN", place = { screen = Rm, corner = "top-left" }, onClick = function()
        Rn = SC.open{ id = "R39n" }
        nl = LS.create{ id = "r39nl", place = { screen = Rn, corner = "top-left" }, size = { 300, 200 } }
        for i = 1, 2 do
            local r = RS.create{ id = "r39nr" .. i, place = { list = nl } }
            B.create{ id = "r39ng" .. i, place = { row = r }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = function() end }
        end
    end }
    tick()
    T.key(T.screenOf("R39m"), D.up, INV_ACT)
    ok(FO._mode() == "keys" and T.agree("r39open"), "story 39 mouse open: keys first")
    T.fire(T.CLICK, T.tagged("r39open"))
    tick()
    ok(nl ~= nil and FO._mode() == "mouse" and T.agree("r39ng1") and T.noChip("r39ng1") and T.gearFaced("r39ng1") and T.anyChip() == nil,
        "story 39 a window opened by a mouse click: the first control without a chip (story 28's face)", T.anyChip())
    ok(T.key(T.screenOf("R39n"), D.down, INV_ACT) and T.agree("r39ng2") and T.chipped("r39ng2", T.S39), "story 39 then a key: the chip")
    SC.close(Rn)
    SC.close(Rm)
    -- The menu entry's click (C.clickInput without an element): mouse
    FO._input("keys")
    C.clickInput()
    ok(FO._mode() == "mouse", "story 39 the menu entry's click: mouse mode")
    FO._input("keys")
    -- Creation fails: a solid chip for the session, one WARN
    AS._reset()
    C.forgetWarning("asset:focus chip")
    C.forgetWarning("asset:focus row")
    F.midFail = "create"
    local nC = countLogs("focus chip (an instance")
    local W = SC.open{ id = "R39f" }
    local Lf = LS.create{ id = "r39fl", place = { screen = W, corner = "top-left" }, size = { 300, 200 } }
    for i = 1, 2 do
        local r = RS.create{ id = "r39fr" .. i, place = { list = Lf } }
        B.create{ id = "r39fg" .. i, place = { row = r }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r39fg" .. i) }
    end
    tick(); T.key(T.screenOf("R39f"), D.down, INV_ACT); tick()
    local fw = T.tagged("r39fg2")
    ok(T.agree("r39fg2") and C.els["r39fg2"].chipOn == "solid" and fw.colors and T.near(fw.colors[1], g.focusChipSolid.r) and countLogs("focus chip (an instance") == nC + 1,
        "story 39 creation fails: a solid chip, one WARN", countLogs("focus chip (an instance") - nC)
    F.midFail = nil
    tick()
    ok(C.els["r39fg2"].chipOn == "solid", "story 39 creation fails: solid for the session")
    -- Mutation check (the mode rule): mouse mode takes every chip off at once, keys puts it back at once
    FO._input("mouse")
    ok(T.anyChip() == nil and T.noChip("r39fg2"), "story 39 mouse mode: no chip anywhere, at once", T.anyChip())
    tick()
    ok(T.anyChip() == nil, "story 39 mouse mode: the tick adds none")
    FO._input("keys")
    ok(C.els["r39fg2"].chipOn == "solid", "story 39 keys mode: the chip back at once")
    SC.close(W)
    AS._reset()
    ok(FO.stats().faults == faults0 and C.inDispatch == 0, "story 39: no fault in the focus path", FO.stats().faults - faults0)
    ok(FO.stats().chips > 0, "story 39: chips counted", FO.stats().chips)
end

-- ---------------------------------------------------------------- core story 42: the tick readable, the chip after a gamepad press
-- A chipped checkbox draws its icon in its own colours (only the chip behind it changes); a hover or a click switches to
-- mouse mode only when the gamepad is not the current input (the game's CommonInputSubsystem). Fakes:
-- SubsystemBlueprintLibrary:GetLocalPlayerSubsystem(pc, class) -> F.ciSub (F.ciFail "throw" | "nil"), the native class
-- /Script/CommonInput.CommonInputSubsystem (T.CI_CLASS), StaticFindObject lookups of it counted (F.ciLookups).
T.CI_CLASS = "/Script/CommonInput.CommonInputSubsystem"
F.ciLookups, F.ciPcs = 0, {}
do
    local sfo = StaticFindObject
    StaticFindObject = function(p)
        if p == T.CI_CLASS then F.ciLookups = F.ciLookups + 1 end
        return sfo(p)
    end
    obj({ GetLocalPlayerSubsystem = function(_, pc, c)
        F.ciPcs[#F.ciPcs + 1] = pc
        if F.ciFail == "throw" then error("GetLocalPlayerSubsystem: boom") end
        if F.ciFail == "nil" or c ~= F.objects[T.CI_CLASS] then return nil end
        return F.ciSub
    end }, "/Script/Engine.Default__SubsystemBlueprintLibrary")
    F.ciSub = obj({ type = 0, bIsGamepadSimulatedClick = false,
        GetCurrentInputType = function(self) if self.throw then error("GetCurrentInputType: boom") end return self.type end })
end
-- The checkbox's own colours on its content and not the ink (a dark ink must not tint the ticked / unticked texture).
function T.cbChipOwn(id)
    local w = T.tagged(id)
    return T.chipped(id, T.S39) and T.ownIs(C.els[id], w.content) and not T.inkIs(w.content, 1)
end
do
    local AS = require("nucleus.ui.assets")
    AS._reset()
    FO._noChip = false
    FO._resetGamepadInput()
    local faults0 = FO.stats().faults
    local CI = F.objects[T.CI_CLASS] or obj({}, T.CI_CLASS)
    local sub = F.ciSub
    sub.type, sub.bIsGamepadSimulatedClick, F.ciFail = 0, false, nil
    FO._input("keys")
    local R = SC.open{ id = "R42" }
    local wr = T.screenOf("R42")
    local L = LS.create{ id = "r42l", place = { screen = R, corner = "top-left" }, size = { 600, 400 } }
    for i = 1, 3 do -- r1 unticked, r2 ticked, r3 unticked; each with a gear
        local r = RS.create{ id = "r42r" .. i, place = { list = L } }
        CK.create{ id = "r42c" .. i, checked = i == 2, place = { row = r }, onChange = T.rec("r42c" .. i) }
        X.create{ id = "r42n" .. i, text = "MOD " .. i, place = { row = r, fill = 4 } }
        B.create{ id = "r42g" .. i, place = { row = r }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r42g" .. i) }
    end
    tick()
    -- (1) Chipped checkbox: its own colours, ticked or unticked; a chipped gear keeps the ink
    ok(T.agree("r42c1") and C.els["r42c1"].checked == false and T.cbChipOwn("r42c1"), "story 42 chipped unticked checkbox: the chip, content in its own colours (not the ink)")
    local cw = T.tagged("r42c1")
    ok(T.colIs(cw.content, 1, theme.game.text) and T.colIs(cw.content, 5, theme.game.textHover), "story 42 chipped checkbox: the game's text / text hover colours, as unfocused")
    ok(T.key(wr, D.down, INV_ACT) and T.agree("r42c2") and C.els["r42c2"].checked == true and T.cbChipOwn("r42c2"), "story 42 chipped ticked checkbox: content in its own colours")
    ok(T.cbOwn("r42c1"), "story 42 unfocused checkbox: its own look back")
    ok(T.key(wr, D.right, INV_ACT) and T.agree("r42g2") and T.chipped("r42g2", T.S39) and T.inkIs(T.tagged("r42g2").content, 1), "story 42 chipped gear: content in focusChipInk (unchanged)")
    ok(T.key(wr, D.left, INV_ACT) and T.agree("r42c2") and T.cbChipOwn("r42c2"), "story 42 back on the ticked checkbox")
    -- IconBack (option A): shown in focusChipBack behind a chipped checkbox, ticked or unticked; hidden when the chip
    -- leaves; never on any other kind
    ok(T.backShown(T.tagged("r42c2")) and T.backHidden(T.tagged("r42c1")) and T.tagged("r42c1").backCalls == 2,
        "story 42 IconBack: shown behind the chipped ticked box, hidden again on the unticked one it left", T.tagged("r42c1").backCalls)
    ok(T.tagged("r42g2").back == nil and T.tagged("r42g1").back == nil, "story 42 IconBack: a chipped gear never shows it")
    local bc = T.tagged("r42c2").backCalls
    tick()
    ok(T.tagged("r42c2").backCalls == bc and T.backShown(T.tagged("r42c2")), "story 42 IconBack: the tick doesn't call it again while it shows")
    -- (2) Enter / A on a checkbox: onChange once, keys, the chip stays (the box's state in its own colours)
    local n2 = T.ncalls("r42c2")
    T.key(wr, INV_DIR, A.accept)
    T.fire(T.CLICK, T.tagged("r42c2"))
    ok(T.ncalls("r42c2") == n2 + 1 and C.els["r42c2"].checked == false and FO._mode() == "keys" and T.cbChipOwn("r42c2"), "story 42 accept and its click: onChange once, keys, the chip stays")
    T.key(wr, INV_DIR, A.accept)
    T.fire(T.CLICK, T.tagged("r42c2"))
    ok(T.ncalls("r42c2") == n2 + 2 and C.els["r42c2"].checked == true and FO._mode() == "keys" and T.cbChipOwn("r42c2"), "story 42 accept again: ticked, the chip stays")
    -- Every valid key records the pointer, also one left to the Button: content moving under it after is no hover
    local ign = T.ign()
    T.move()
    T.key(wr, INV_DIR, A.accept) -- left to the Button (not handled): the pointer recorded all the same
    T.hover(T.tagged("r42r3")) -- before the Button's click (on the key's release)
    ok(T.agree("r42c2") and FO._mode() == "keys" and T.cbChipOwn("r42c2") and T.ign() == ign + 1, "story 42 accept: the pointer recorded, a still enter after is ignored")
    T.fire(T.CLICK, T.tagged("r42c2"))
    ok(FO._mode() == "keys" and T.cbChipOwn("r42c2") and C.els["r42c2"].checked == false, "story 42 accept: its click after, keys, the chip stays")
    -- (3) Gamepad click: CommonInput says Gamepad: keys, the chip stays (on the clicked control)
    sub.type = 1
    F.ciPcs = {}
    T.move()
    T.fire(T.CLICK, T.tagged("r42g2"))
    ok(T.agree("r42g2") and FO._mode() == "keys" and T.chipped("r42g2", T.S39), "story 42 gamepad click: keys, the chip on the clicked control")
    ok(F.ciPcs[1] == PC, "story 42 gamepad: the subsystem asked with the window's player controller (the owner's)")
    -- A simulated click (CommonUI's Accept as a click) while the type already reads MouseAndKeyboard
    sub.type, sub.bIsGamepadSimulatedClick = 0, true
    T.move()
    T.fire(T.CLICK, T.tagged("r42c2"))
    ok(T.agree("r42c2") and FO._mode() == "keys" and T.cbChipOwn("r42c2"), "story 42 gamepad-simulated click: keys, the chip stays")
    -- A stale flag (still set, type MouseAndKeyboard) never blocks a real mouse hover: the flag is read on clicks only
    ok(FO._gamepadInput() == false and FO._gamepadInput(true) == true, "story 42 the simulated-click flag counts for a click only")
    T.move()
    T.hover(T.tagged("r42r3"))
    ok(T.agree("r42c3") and FO._mode() == "mouse" and T.anyChip() == nil, "story 42 stale flag on a moved hover: mouse mode (a real mouse), no chip", T.anyChip())
    T.key(wr, D.up, INV_ACT)
    ok(FO._mode() == "keys" and T.agree("r42c2") and T.cbChipOwn("r42c2"), "story 42 stale flag: a key brings keys and the chip back")
    -- The flag alone still keeps keys on a click
    T.move()
    T.fire(T.CLICK, T.tagged("r42c2"))
    ok(T.agree("r42c2") and FO._mode() == "keys" and T.cbChipOwn("r42c2"), "story 42 the flag alone on a click: keys, the chip stays")
    sub.bIsGamepadSimulatedClick = false
    -- (4) Gamepad cursor move: a hover is ignored (focus, mode, chip unchanged), the pointer re-recorded
    sub.type = 1
    ign = T.ign()
    local hv = FO.stats().hovers
    T.move()
    T.hover(T.tagged("r42r3"))
    ok(T.agree("r42c2") and FO._mode() == "keys" and T.cbChipOwn("r42c2") and T.ign() == ign + 1 and FO.stats().hovers == hv, "story 42 gamepad hover: ignored, focus and chip unchanged")
    sub.type = 0
    T.hover(T.tagged("r42r3"))
    ok(T.agree("r42c2") and FO._mode() == "keys" and T.ign() == ign + 2, "story 42 gamepad hover: the pointer re-recorded (a still enter after is content moving)")
    -- (5) Real mouse: CommonInput says MouseAndKeyboard: a moved hover and a click switch to mouse (story 39)
    T.move()
    T.hover(T.tagged("r42r3"))
    ok(T.agree("r42c3") and FO._mode() == "mouse" and T.anyChip() == nil, "story 42 real mouse hover: mouse mode, no chip", T.anyChip())
    ok(T.backHidden(T.tagged("r42c2")) and T.backHidden(T.tagged("r42c3")), "story 42 IconBack: mouse mode hides it (no chip, no dark box)")
    T.key(wr, D.up, INV_ACT)
    ok(FO._mode() == "keys" and T.agree("r42c2") and T.cbChipOwn("r42c2"), "story 42 a key: keys again, the chip")
    T.move()
    T.fire(T.CLICK, T.tagged("r42g2"))
    ok(T.agree("r42g2") and FO._mode() == "mouse" and T.noChip("r42g2"), "story 42 real mouse click: mouse mode, no chip")
    -- The menu entry's click (no element) under gamepad input: keys stay
    FO._input("keys")
    sub.type = 1
    C.clickInput()
    ok(FO._mode() == "keys", "story 42 the menu entry's click under gamepad input: keys stay")
    sub.type = 0
    C.clickInput()
    ok(FO._mode() == "mouse", "story 42 the menu entry's click under mouse input: mouse")
    -- (6) No CommonInput: no subsystem, a throwing call: story 39's rules (a click is the mouse's)
    for _, case in ipairs({ { "nil", false }, { "throw", false }, { nil, true } }) do
        FO._input("keys")
        F.ciFail, sub.throw = case[1], case[2]
        sub.type = 1
        C.clickInput()
        ok(FO._mode() == "mouse", "story 42 no CommonInput (" .. tostring(case[1] or "GetCurrentInputType throws") .. "): a click is the mouse's")
    end
    F.ciFail, sub.throw, sub.type = nil, false, 0
    ok(FO._gamepadInput() == false, "story 42 MouseAndKeyboard: not gamepad")
    -- A failing call is logged: GetLocalPlayerSubsystem throws: false and one WARN naming the focus chip
    C.forgetWarning("focus chip gamepad")
    local nG = countLogs("focus chip's gamepad check")
    F.ciFail, sub.type = "throw", 1
    ok(FO._gamepadInput() == false and FO._gamepadInput() == false and countLogs("focus chip's gamepad check") == nG + 1
        and countLogs("GetLocalPlayerSubsystem: boom") >= 1, "story 42 GetLocalPlayerSubsystem throws: false, one WARN naming the call", countLogs("focus chip's gamepad check") - nG)
    F.ciFail, sub.type = nil, 0
    local nS = countLogs("focus chip's gamepad check")
    F.ciFail = "nil"
    ok(FO._gamepadInput() == false and countLogs("focus chip's gamepad check") == nS, "story 42 no subsystem: false, silent")
    F.ciFail = nil
    -- The class missing: false, looked up once in this Lua state (a miss is a full scan)
    F.objects[T.CI_CLASS] = nil
    FO._resetGamepadInput()
    sub.type = 1
    local lk = F.ciLookups
    FO._input("keys")
    C.clickInput()
    ok(FO._mode() == "mouse" and F.ciLookups == lk + 1, "story 42 class missing: a click is the mouse's, the class looked up once", F.ciLookups - lk)
    FO._input("keys")
    C.clickInput()
    T.key(wr, D.down, INV_ACT)
    T.move()
    T.hover(T.tagged("r42r1"))
    ok(FO._mode() == "mouse" and F.ciLookups == lk + 1, "story 42 class missing: not looked up again", F.ciLookups - lk)
    F.objects[T.CI_CLASS] = CI
    FO._resetGamepadInput()
    sub.type = 0
    -- (7) An old pak (no SetIconBack on the widget): the chip and the box's own colours, one WARN naming the focus
    -- chip, and it is not shown again in this Lua state (on any checkbox); a hide still runs. Mouse mode here.
    local w1, w2, w3 = T.tagged("r42c1"), T.tagged("r42c2"), T.tagged("r42c3")
    ok(FO._mode() == "mouse" and T.backHidden(w1) and T.backHidden(w2) and T.backHidden(w3), "story 42 old pak: starts with no IconBack shown")
    FO._input("keys")
    T.key(wr, D.up, INV_ACT); T.key(wr, D.up, INV_ACT); T.key(wr, D.up, INV_ACT); T.key(wr, D.left, INV_ACT); T.key(wr, D.down, INV_ACT)
    ok(T.agree("r42c2") and T.backShown(w2), "story 42 old pak: r2's checkbox chipped, IconBack shown")
    -- the latch set while r2's IconBack shows: r1's widget has no SetIconBack and gets a chip
    w1.SetIconBack = nil
    C.forgetWarning("focus chip back")
    local nB = countLogs("the focus chip's dark inside")
    -- the call's own error (the WARN's text names SetIconBack itself, so match the error, not the name)
    local nE = countLogs("attempt to call")
    B._chip(C.els["r42c1"], w1, nil, 0)
    B._style(C.els["r42c1"], w1, false)
    ok(countLogs("the focus chip's dark inside") == nB + 1 and countLogs("attempt to call") == nE + 1, "story 42 old pak: one WARN with the call's error", countLogs("the focus chip's dark inside") - nB)
    local b2 = w2.backCalls
    T.key(wr, D.right, INV_ACT)
    ok(T.agree("r42g2") and w2.backCalls == b2 + 1 and T.backHidden(w2) and C.els["r42c2"].backOn == nil, "story 42 old pak: the latch set, a shown IconBack is still hidden when its chip leaves")
    T.noBackOk = true
    local b3 = w3.backCalls or 0
    b2 = w2.backCalls
    T.key(wr, D.left, INV_ACT)
    ok(T.agree("r42c2") and T.cbChipOwn("r42c2") and w2.backCalls == b2, "story 42 old pak: not shown again (r2), the chip in its own colours")
    T.key(wr, D.down, INV_ACT)
    ok(T.agree("r42c3") and T.cbChipOwn("r42c3") and (w3.backCalls or 0) == b3 and countLogs("the focus chip's dark inside") == nB + 1,
        "story 42 old pak: not shown again (another checkbox), no second WARN", (w3.backCalls or 0) - b3)
    T.noBackOk = nil
    B._resetIconBack()
    SC.close(R)
    FO._input("keys")
    AS._reset()
    ok(FO.stats().faults == faults0 and C.inDispatch == 0, "story 42: no fault in the focus path", FO.stats().faults - faults0)
end

-- ---------------------------------------------------------------- core story 38: drag to reorder rows in a list
-- Fakes: a row widget takes keyboard focus (SetIsFocusable / SetKeyboardFocus) and records its render translation and
-- opacity and the Blueprint's Draggable / DragOp / DragOk; a list has its insertion line (Line), DropOp / DropLeft and a
-- scrollable Scroll; WBP_NucleusLift; WidgetBlueprintLibrary's IsDragDropping / CancelDragDrop (F.dragging); core's
-- ModActor CDO with the geometry functions. Geometry (layout units = absolute): a list's visible area is at (100, 100)
-- with its size, its rows stacked from there (their height, the slot's top padding as the gap) less the scroll offset,
-- a row's texts at x = row + 10 + 150 * (index - 1), 140 wide.
T.LIFTCLASS = cls("/Game/Mods/Nucleus/WBP_NucleusLift.WBP_NucleusLift_C")
F.dragging, F.dragCancels, F.ops = false, 0, 0
do
    local WBL = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
    WBL.IsDragDropping = function() return F.dragging end
    WBL.CancelDragDrop = function() F.dragCancels = F.dragCancels + 1; F.dragging = false end
    local base = WBL.Create
    WBL.Create = function(self, world, c, owner)
        if c == T.LIFTCLASS then
            local w = widget("WBP_NucleusLift_C", "/Engine/Transient.WBP_NucleusLift_C_" .. (F.addr + 0x100))
            w.HBox = newBox("HorizontalBox", w.__path .. ".WidgetTree.HBox", true)
            w.Background = { SetPadding = function(s, m) s.pad = { m.Left, m.Top, m.Right, m.Bottom } end }
            function w:SetLiftSize(W, H) self.size = { W, H } end
            function w:SetBackgroundMaterial(m, r, g, b, a, p) self.mat = m; self.pad = p; self.box = nil end
            function w:SetBackgroundBox(m, r, g, b, a, p, sx, sy, mg) self:SetBackgroundMaterial(m, r, g, b, a, p); self.box = { sx, sy, mg } end
            function w:SetBackground(r, g, b, a) self.bg = { r, g, b, a } end
            function w:SetBackgroundPadding(p) self.pad = p end
            F.lifts = (F.lifts or 0) + 1
            return w
        end
        local w = base(self, world, c, owner)
        if w.__class == "WBP_NucleusRow_C" then
            w.Draggable, w.DragOk = false, false
            function w:SetKeyboardFocus() if self.bIsFocusable then F.focus = self end end
            function w:HasKeyboardFocus() return F.focus == self end
            function w:SetRenderTranslation(v) self.shift = { v.X, v.Y } end
            function w:SetRenderOpacity(o) self.opacity = o end
        elseif w.__class == "WBP_NucleusList_C" then
            w.VBox.owner, w.Scroll.owner = w, w
            w.Scroll.kind = "scroll"
            function w.Scroll:SetScrollOffset(v) self.offset = v; self.sets = (self.sets or 0) + 1 end
            function w.Scroll:GetScrollOffsetOfEnd()
                local H = 0
                for _, c in ipairs(w.VBox.children) do if c.vis ~= 1 then H = H + c.h + c.Slot.Padding.Top end end
                return math.max(H - w.h, 0)
            end
            w.Line = { vis = 1, sets = 0 }
            w.Line.Slot = { SetPadding = function(s, m) s.top = m.Top; w.Line.sets = w.Line.sets + 1 end }
            function w.Line:SetVisibility(v) self.vis = v end
            function w.Line:SetColorAndOpacity(c) self.color = c end
        end
        return w
    end
end
-- Absolute rectangle of a fake widget: x, y, w, h.
function T.geo(o)
    if o.kind == "scroll" then local lw = o.owner return 100, 100, lw.wd, lw.h end
    if o.owner and o.owner.VBox == o then return 100, 100 - o.owner.Scroll.offset, o.owner.wd, 1000 end
    local p = o.parent
    if p and p.owner and p.owner.VBox == p then
        local x, y = T.geo(p)
        for _, c in ipairs(p.children) do
            if c.vis ~= 1 then
                y = y + c.Slot.Padding.Top
                if c == o then return x, y, p.owner.wd, c.h end
                y = y + c.h
            end
        end
    end
    if p and p.horiz then -- a text in a row's HBox
        for _, cand in pairs(handles) do
            if type(cand) == "table" and cand.HBox == p and cand.__class == "WBP_NucleusRow_C" then
                local x, y, _, h = T.geo(cand)
                for i, c in ipairs(p.children) do if c == o then return x + 10 + 150 * (i - 1), y, 140, h end end
            end
        end
    end
    return 0, 0, o.wd or 100, o.h or 30
end
obj({
    Nucleus_AbsTopLeft = function(_, w)
        local x, y = T.geo(w)
        -- F.stale: a row out of the list's view was never painted (its cached geometry at the origin)
        if F.stale and w.__class == "WBP_NucleusRow_C" and w.parent and w.parent.owner and (y < 100 or y >= 100 + w.parent.owner.h) then return vec(0, 0) end
        return vec(x, y)
    end,
    Nucleus_AbsBottomRight = function(_, w) local x, y, wd, h = T.geo(w) return vec(x + wd, y + h) end,
    Nucleus_AbsToLocal = function(_, w, a) local x, y = T.geo(w) return vec(a.X - x, a.Y - y) end,
}, "/Game/Mods/Nucleus/ModActor.Default__ModActor_C")
T.NAVUP, T.DSTART, T.DCANCEL, T.DROP = "WBP_NucleusScreen_C:Nucleus_OnNavUp", "WBP_NucleusRow_C:Nucleus_OnDragStart",
    "WBP_NucleusRow_C:Nucleus_OnDragCancel", "WBP_NucleusList_C:Nucleus_OnDrop"
-- A hook by its exact path's end (<Core>_OnNav is a prefix of <Core>_OnNavUp).
function T.fireExact(sub, w)
    for _, h in ipairs(F.hooks) do if h.path:sub(-#sub) == sub then h.fn({ get = function() return w end }) end end
end
function T.key(w, dir, act)
    w.NavDir, w.NavAction, w.NavHandled = dir, act, false
    T.fireExact(NAV, w)
    return w.NavHandled
end
-- The window's OnKeyUp: NavAction from the key, NavHandled false, <Core>_OnNavUp, Handled iff NavHandled.
function T.keyUp(w, act)
    w.NavDir, w.NavAction, w.NavHandled = INV_DIR, act, false
    fireHook(T.NAVUP, w)
    return w.NavHandled
end
-- The row's OnDragDetected: a new operation, DragOk false, <Core>_OnDragStart; returns DragOk and the operation.
function T.dragStart(id)
    local w = T.tagged(id)
    F.ops = F.ops + 1
    w.DragOp = obj({ __class = "DragDropOperation", Tag = "", Pivot = 5 })
    w.DragOk = false
    F.dragging = true
    fireHook(T.DSTART, w)
    if not w.DragOk then F.dragging = false end
    return w.DragOk, w.DragOp
end
function T.drop(listId, op, left)
    local lw = T.tagged(listId)
    lw.DropOp, lw.DropLeft = op, left ~= false
    fireHook(T.DROP, lw)
    F.dragging = false
end
function T.dragCancel(id) fireHook(T.DCANCEL, T.tagged(id)); F.dragging = false end
-- The pointer over the list (local y in its visible area), x 50 units in.
function T.at(listId, y, x) local lw = T.tagged(listId) F.mouse = { x = 100 + (x or 50), y = 100 + y }; return lw end
-- The local y of row id's top (or its middle with mid) in its list's visible area.
function T.rowY(id, mid) local w = T.tagged(id) local _, y, _, h = T.geo(w) return y - 100 + (mid and h / 2 or 0) end
function T.ids(listId) local out = {} for i, ch in ipairs(C.els[listId].children) do out[i] = ch.id end return table.concat(out, " ") end
function T.box(listId) local out = {} for i, w in ipairs(T.tagged(listId).VBox.children) do out[i] = w.tag:match("[^:]+$") end return table.concat(out, " ") end
function T.roTick() local RO = require("nucleus.ui.reorder") local f = RO._loop.handle and F.loops[RO._loop.handle] if f then f() end end
T.cbs = {}

do
    local RO = require("nucleus.ui.reorder")
    local AS = require("nucleus.ui.assets")
    AS._reset()
    FO._noChip = true
    FO._input("keys")
    local faults0, roFaults0 = FO.stats().faults, RO.stats().faults
    -- Old pak first: the row has no <Core>_OnDragStart (its RegisterHook fails): one WARN, no mouse drag; keys work.
    local realRegister = RegisterHook
    RegisterHook = function(p, f)
        if p:find("Nucleus_OnDragStart", 1, true) then error("UFunction not found: " .. p) end
        return realRegister(p, f)
    end
    local nWarn = countLogs("rows can't be dragged with the mouse")
    local R = SC.open{ id = "R38" }
    local wr = T.screenOf("R38")
    local rec = C.windows["R38"]
    local cbIn = {}
    local L = LS.create{ id = "r38l", place = { screen = R, corner = "top-left" }, size = { 600, 200 }, reorderable = true,
        onReorder = function(h, ids)
            T.cbs[#T.cbs + 1] = { h = h, ids = table.concat(ids, " ") }
            cbIn[#cbIn + 1] = C.inDispatch
            if T.cbThrow then error("boom in onReorder") end
        end }
    local rows = {}
    for i = 1, 8 do
        rows[i] = RS.create{ id = "r38r" .. i, place = { list = L }, locked = (i == 1) or nil }
        X.create{ id = "r38n" .. i, text = "MOD " .. i, place = { row = rows[i], fill = 4 } }
        if i % 2 == 0 then CK.create{ id = "r38c" .. i, place = { row = rows[i] }, onChange = T.rec("r38c" .. i) } end
    end
    rows[9] = RS.create{ id = "r38r9", place = { list = L } }
    CH.create{ id = "r38ch", options = { "LOW", "MID", "HIGH" }, selected = 1, place = { row = rows[9] }, onChange = T.rec("r38ch") }
    rows[10] = RS.create{ id = "r38r10", place = { list = L } }
    SL.create{ id = "r38sl", min = 0, max = 10, step = 1, defaultValue = 5, place = { row = rows[10] }, onChange = T.rec("r38sl") }
    tick(); tick()
    RegisterHook = realRegister
    ok(countLogs("rows can't be dragged with the mouse") == nWarn + 1 and RO.stats().dragHookOk == false, "story 38 old pak: one WARN, no mouse drag")
    ok(T.tagged("r38r3").Draggable == false, "story 38 old pak: rows stay undraggable")
    ok(hookCount("Nucleus_OnNavUp") == 1 and FO.stats().upOk == true, "story 38: one hook on the window's <Core>_OnNavUp, registered from the poll", hookCount("Nucleus_OnNavUp"))
    -- the keys still carry with the old pak: hold Enter on r4's checkbox
    FO._input("keys")
    ok(T.agree("r38c2"), "story 38 setup: focus on r2's checkbox (r1 is locked and text-only: no stop)", SC.stats().focus)
    ok(T.key(wr, D.down, INV_ACT) and T.agree("r38r3"), "story 38 a text-only movable row is a focus stop itself", SC.stats().focus)
    ok(T.tagged("r38r3").bIsFocusable == true and F.focus == T.tagged("r38r3"), "story 38 grip row: its own widget focusable and focused")
    ok(T.strong("r38r3") or T.selected("r38r3"), "story 38 grip row: the band on it")
    ok(T.key(wr, D.down, INV_ACT) and T.agree("r38c4"), "story 38 Down to r4's checkbox")
    T.key(wr, INV_DIR, A.accept)
    ok(FO._hold() ~= nil and FO._hold().id == "r38c4", "story 38 old pak: the hold starts on r4's checkbox")
    clock = clock + 500000
    T.roTick()
    ok(FO._carry() ~= nil and FO._carry().rowId == "r38r4", "story 38 old pak: the keyboard carry works", FO._carry() and FO._carry().rowId)
    T.keyUp(wr, A.accept)
    ok(FO._carry() == nil and #T.cbs == 0, "story 38 old pak: release drops; unchanged order, no callback")
    -- An older pak without <Core>_OnNavUp (follow-up review): one WARN, and a held Accept never picks a row up
    local US = FO._S
    local wasHooked, wasOk = US.upHooked, US.upOk
    local nUp = countLogs("rows can't be picked up with A or Enter")
    RegisterHook = function(p, f)
        if p:find("Nucleus_OnNavUp", 1, true) then error("UFunction not found: " .. p) end
        return realRegister(p, f)
    end
    US.upHooked = false
    tick()
    RegisterHook = realRegister
    ok(countLogs("rows can't be picked up with A or Enter") == nUp + 1 and FO.stats().upOk == false, "story 38 no OnNavUp: one WARN, upOk false")
    ok(T.key(wr, D.up, INV_ACT) and T.agree("r38r3"), "story 38 no OnNavUp: on r3's own stop")
    T.key(wr, INV_DIR, A.accept); clock = clock + 500000; T.roTick()
    ok(FO._hold() == nil and FO._carry() == nil, "story 38 no OnNavUp: a held Accept picks nothing up")
    T.keyUp(wr, A.accept)
    US.upHooked, US.upOk = wasHooked, wasOk
    ok(T.key(wr, D.down, INV_ACT) and T.agree("r38c4"), "story 38 no OnNavUp: back on r4's checkbox")
    -- the real pak's hooks (a fresh registration, as on a new pak)
    RO._S.hooked = false
    tick(); tick()
    ok(hookCount("Nucleus_OnDragStart") == 1 and hookCount("Nucleus_OnDragCancel") == 1 and hookCount("Nucleus_OnDrop") >= 1 and RO.stats().dragHookOk,
        "story 38: one hook each on the row's and the list's drag counters", hookCount("Nucleus_OnDragStart") .. hookCount("Nucleus_OnDragCancel") .. hookCount("Nucleus_OnDrop"))
    ok(T.tagged("r38r3").Draggable == true and T.tagged("r38r1").Draggable == false, "story 38 sync: movable rows Draggable, the locked r1 not")
    RO._S.dropHookOk = false -- follow-up review: no drop hook, no drag (a drop could never land)
    RO.sync()
    ok(T.tagged("r38r3").Draggable == false, "story 38 sync: without the drop hook no row is Draggable")
    RO._S.dropHookOk = true
    RO.sync()
    ok(T.tagged("r38r3").Draggable == true, "story 38 sync: Draggable again with the drop hook")

    -- Pure: segments and slots
    do
        local function r(id, o) local e = { id = id, kind = "row", visible = true, removed = false } for k, v in pairs(o or {}) do e[k] = v end return e end
        local a, b, cl, d, e = r("a"), r("b"), r("c", { locked = true }), r("d"), r("e")
        local t = { id = "t", kind = "text", visible = true, removed = false }
        local h = r("h", { visible = false })
        local ch = { a, b, cl, d, h, e, t }
        local lo, hi = RO.segment(ch, 1)
        ok(lo == 1 and hi == 2, "story 38 segment: a locked row bounds it", lo .. "," .. hi)
        lo, hi = RO.segment(ch, 4)
        ok(lo == 4 and hi == 6, "story 38 segment: a hidden row inside, a text bounds it", lo .. "," .. hi)
        local V, p = RO.slots(ch, 4)
        ok(#V == 2 and V[1] == d and V[2] == e and p == 1, "story 38 slots: hidden rows are never a target")
        ok(RO.moved(ch, d, 0) == nil and RO.moved(ch, d, 1) == nil, "story 38 moved: just above or below itself changes nothing")
        local m = RO.moved(ch, d, 2)
        ok(m and m[4] == h and m[5] == e and m[6] == d and m[3] == cl and m[7] == t, "story 38 moved: d after e; the hidden row keeps its place, the fixed ones their index")
        ok(RO.step(ch, a, -1) == nil and RO.step(ch, b, 1) == nil and RO.step(ch, b, -1) == 0, "story 38 step: the segment's edges")
        ok(RO.slotAt({ 0, 34, 68 }, { 30, 30, 30 }, 40) == 1 and RO.slotAt({ 0, 34, 68 }, { 30, 30, 30 }, 60) == 2, "story 38 slotAt: by row middles")
        ok(RO.slotY({ 0, 34 }, { 30, 30 }, 1, 4) == 32 and RO.slotY({ 0, 34 }, { 30, 30 }, 2, 4) == 66, "story 38 slotY: in the gap, and after the last row")
    end

    -- Keyboard: tap vs hold on every control kind (a checkbox, a choice, a slider, a grip row)
    T.log = {}
    local nck = T.ncalls("r38c4")
    ok(T.key(wr, INV_DIR, A.accept) == false and FO._hold() ~= nil, "story 38 tap checkbox: Accept left to the Button, a hold starts")
    T.fire(T.CLICK, T.tagged("r38c4")) -- the Button's own click on the key's release
    ok(FO._hold() == nil and T.ncalls("r38c4") == nck + 1, "story 38 tap checkbox: it toggles once, the hold ends")
    clock = clock + 500000
    T.roTick()
    ok(FO._carry() == nil and #T.cbs == 0, "story 38 tap checkbox: no pickup")
    -- a grip row tap
    T.key(wr, D.up, INV_ACT)
    ok(T.agree("r38r3"), "story 38 Up: back on the grip row r3")
    ok(T.key(wr, INV_DIR, A.accept) == true and FO._hold() ~= nil, "story 38 tap grip row: handled, a hold starts")
    ok(T.keyUp(wr, A.accept) == false and FO._hold() == nil and FO.stats().taps >= 1, "story 38 tap grip row: the release ends the hold, unhandled")
    -- the choice and the slider: tap (nothing), hold (pickup) and back
    for _, k in ipairs({ { "r38ch", "r38r9" }, { "r38sl", "r38r10" } }) do
        FO._input("keys")
        local lines = FO.lines(C.windowHost("R38"), "#close:R38")
        local el = C.els[k[1]]
        -- move to it with Down
        for _ = 1, 12 do if T.agree(k[1]) then break end T.key(wr, D.down, INV_ACT) end
        ok(T.agree(k[1]), "story 38 setup: " .. k[1] .. " focused")
        local nk = T.ncalls(k[1])
        ok(T.key(wr, INV_DIR, A.accept) == true and T.keyUp(wr, A.accept) == false and T.ncalls(k[1]) == nk, "story 38 tap " .. k[1] .. ": handled, nothing changes")
        T.key(wr, INV_DIR, A.accept)
        clock = clock + 500000
        T.roTick()
        ok(FO._carry() and FO._carry().rowId == k[2] and F.focus == T.tagged(k[2]), "story 38 hold " .. k[1] .. ": its row is picked up, focus on the row")
        ok(T.keyUp(wr, A.accept) == true and FO._carry() == nil and T.agree(k[1]) and T.ncalls(k[1]) == nk, "story 38 hold " .. k[1] .. ": release drops, focus back, no change")
    end
    ok(#T.cbs == 0, "story 38: no callback without an order change", #T.cbs)
    -- A plain button (a gear in r6): a tap clicks once; a hold picks the row up and the release drops it without a click
    B.create{ id = "r38g6", place = { row = rows[6] }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("r38g6") }
    tick()
    FO.used(C.els["r38g6"], true)
    FO._input("keys")
    ok(T.agree("r38g6"), "story 38 setup: r6's gear focused", SC.stats().focus)
    local ng = T.ncalls("r38g6")
    ok(T.key(wr, INV_DIR, A.accept) == false and FO._hold() ~= nil, "story 38 tap button: Accept left to the Button, a hold starts")
    T.fire(T.CLICK, T.tagged("r38g6")) -- the Button's own click on the key's release
    clock = clock + 500000
    T.roTick()
    ok(T.ncalls("r38g6") == ng + 1 and FO._hold() == nil and FO._carry() == nil, "story 38 tap button: it clicks once, no pickup")
    T.key(wr, INV_DIR, A.accept)
    clock = clock + 500000
    T.roTick()
    ok(FO._carry() and FO._carry().rowId == "r38r6" and F.focus == T.tagged("r38r6"), "story 38 hold button: its row is picked up, focus on the row")
    ok(T.keyUp(wr, A.accept) == true and FO._carry() == nil and T.ncalls("r38g6") == ng + 1 and T.agree("r38g6"),
        "story 38 hold button: the release drops it, no click, focus back on the gear")
    -- A checkbox: a hold picks up and drops without toggling
    FO.used(C.els["r38c4"], true)
    FO._input("keys")
    local nc4, was4 = T.ncalls("r38c4"), C.els["r38c4"].checked
    T.key(wr, INV_DIR, A.accept)
    clock = clock + 500000
    T.roTick()
    ok(FO._carry() and FO._carry().rowId == "r38r4", "story 38 hold checkbox: its row is picked up")
    ok(T.keyUp(wr, A.accept) == true and FO._carry() == nil and T.ncalls("r38c4") == nc4 and C.els["r38c4"].checked == was4 and T.agree("r38c4"),
        "story 38 hold checkbox: the release drops it without toggling")
    ok(#T.cbs == 0, "story 38 tap and hold on a button and a checkbox: no callback", #T.cbs)

    -- Carry: grip focused (r3); Enter, Down, Down, Enter -> moved 2 down live, one onReorder at the drop
    for _ = 1, 12 do if T.agree("r38r3") then break end T.key(wr, D.up, INV_ACT) end
    ok(T.agree("r38r3"), "story 38 carry setup: r3 focused")
    local loads, gets = AS.stats.loads, F.getAssets
    AS._reset() -- cold: no carry instance, no strong one either
    T.key(wr, INV_DIR, A.accept)
    clock = clock + 300000
    T.roTick()
    ok(FO._carry() == nil and FO._hold() ~= nil, "story 38 hold: not yet at 0.3 s")
    clock = clock + 150000
    T.roTick()
    local rw = T.tagged("r38r3")
    ok(FO._carry() and FO.stats().pickups >= 1 and rw.shift and rw.shift[1] == theme.reorder.lift, "story 38 pickup: the row lifted by theme.reorder.lift", rw.shift and rw.shift[1])
    ok(C.els["r38r3"].carryBg ~= "carry", "story 38 cold: no carry instance inside the key path", C.els["r38r3"].carryBg)
    ok(F.getAssets == gets, "story 38 pickup: no GetAsset inside the key path", F.getAssets - gets)
    ok(T.key(wr, D.down, INV_ACT) and T.ids("r38l") == "r38r1 r38r2 r38r4 r38r3 r38r5 r38r6 r38r7 r38r8 r38r9 r38r10", "story 38 carry Down: r3 one slot down, live", T.ids("r38l"))
    ok(T.box("r38l") == T.ids("r38l") and F.focus == rw, "story 38 carry Down: the box rebuilt, focus kept on the row")
    ok(T.key(wr, D.down, INV_ACT) and T.ids("r38l") == "r38r1 r38r2 r38r4 r38r5 r38r3 r38r6 r38r7 r38r8 r38r9 r38r10", "story 38 carry Down again", T.ids("r38l"))
    ok(#T.cbs == 0, "story 38 carry: no callback while held")
    ok(T.key(wr, D.left, INV_ACT) and T.key(wr, D.right, INV_ACT) and T.ids("r38l"):find("r38r5 r38r3", 1, true), "story 38 carry Left / Right: handled, nothing")
    ok(T.key(wr, INV_DIR, A.accept) and FO._carry() ~= nil, "story 38 carry: the held key's repeat is handled")
    tick() -- the UI tick puts the carry look on
    -- UI design system story 2: nightmare (no accent) carries in the game's own selection look: the plain
    -- M_NN_CinematicSelection at selectionTint, a 9-slice Box (no carry instance: no red, no white band)
    local cw3 = T.tagged("r38r3")
    ok(C.els["r38r3"].carryBg == "plain" and C.els["r38r3"].selBg == "carry" and T.selected("r38r3") and cw3.matTint
        and T.near(cw3.matTint[4], theme.game.selectionTint.a) and cw3.box and cw3.box[1] == 128 and cw3.box[2] == 44 and T.near(cw3.box[3], 0.24),
        "story 38 tick: the carried row shows the selection material at selectionTint, a Box 128 x 44, margin 0.24 (UI design system story 2)", C.els["r38r3"].carryBg)
    loads, gets = AS.stats.loads, F.getAssets
    ok(T.keyUp(wr, A.accept) == true and #T.cbs == 1 and T.cbs[1].ids == "r38r1 r38r2 r38r4 r38r5 r38r3 r38r6 r38r7 r38r8 r38r9 r38r10" and T.cbs[1].h == L,
        "story 38 drop: one onReorder(list, ids) with the new order", T.cbs[1] and T.cbs[1].ids)
    ok(cbIn[1] and cbIn[1] > 0, "story 38 onReorder runs with C.inDispatch raised", cbIn[1])
    ok(rw.shift[1] == 0 and T.agree("r38r3") and (T.strong("r38r3") or T.selected("r38r3")), "story 38 drop: the lift goes, focus and the band on r3")
    ok(AS.stats.loads == loads and F.getAssets == gets and C.inDispatch == 0, "story 38 drop: no asset load in the release hook, the dispatch depth back to 0", F.getAssets - gets)
    -- Carry cancel: Enter, Down, Escape -> the pickup order back, the window open, no callback
    T.key(wr, INV_DIR, A.accept); clock = clock + 500000; T.roTick()
    ok(T.key(wr, D.down, INV_ACT) and T.ids("r38l"):find("r38r6 r38r3", 1, true), "story 38 cancel: moved first", T.ids("r38l"))
    ok(T.key(wr, INV_DIR, A.back) and FO._carry() == nil and T.ids("r38l") == T.cbs[1].ids and rec.open and #T.cbs == 1, "story 38 carry cancel: Escape restores, the window stays, no callback", T.ids("r38l"))
    ok(T.box("r38l") == T.ids("r38l") and T.agree("r38r3"), "story 38 carry cancel: the box rebuilt, focus on r3")
    ok(T.keyUp(wr, A.accept) == false, "story 38 the release after a cancel: nothing")
    -- Edge: Up at the segment top (r2 is the first movable row: r1 locked)
    for _ = 1, 12 do if T.agree("r38c2") then break end T.key(wr, D.up, INV_ACT) end
    T.key(wr, INV_DIR, A.accept); clock = clock + 500000; T.roTick()
    local before = T.ids("r38l")
    local edges = FO.stats().carryEdges
    ok(FO._carry() and FO._carry().rowId == "r38r2" and T.key(wr, D.up, INV_ACT) and T.ids("r38l") == before and FO.stats().carryEdges == edges + 1,
        "story 38 carry edge: Up at the segment top is handled, nothing moves")
    ok(T.keyUp(wr, A.accept) and #T.cbs == 1, "story 38 carry edge: the drop changes nothing, no callback")
    -- Hover during a carry: ignored
    T.key(wr, INV_DIR, A.accept); clock = clock + 500000; T.roTick()
    local ign = FO.stats().hoverIgnored
    T.move(); T.hover(T.tagged("r38r6"))
    ok(FO._carry() ~= nil and FO.stats().hoverIgnored == ign + 1 and F.focus == T.tagged("r38r2"), "story 38 a hover during a carry is ignored")
    -- Interrupted: a click cancels (pickup order back, no callback)
    T.key(wr, D.down, INV_ACT)
    T.fire(T.CLICK, T.tagged("r38c6"))
    ok(FO._carry() == nil and T.ids("r38l") == before and #T.cbs == 1, "story 38 interrupted: a click cancels, the order back", T.ids("r38l"))
    -- Interrupted: an API setOrder during a carry (carry restored first, then the new order; no callback)
    for _ = 1, 12 do if T.agree("r38c2") then break end T.key(wr, D.up, INV_ACT) end
    T.key(wr, INV_DIR, A.accept); clock = clock + 500000; T.roTick()
    T.key(wr, D.down, INV_ACT)
    local PNL = require("nucleus.ui.panel")
    local order = PNL.order(L)
    order[4], order[5] = order[5], order[4] -- the order the dependent read during the carry, two rows swapped
    local want = {}
    for i, h in ipairs(order) do want[i] = h.id end
    PNL.setOrder(L, order)
    ok(FO._carry() == nil and T.ids("r38l") == table.concat(want, " ") and #T.cbs == 1 and C.els["r38r2"].carryBg == nil,
        "story 38 interrupted: setOrder cancels the carry first, its own order applies, no callback", T.ids("r38l"))
    ok(T.keyUp(wr, A.accept) == false and #T.cbs == 1, "story 38 interrupted: setOrder never calls onReorder")
    -- Interrupted: panel.move during a carry: the pickup order back first, then that one move
    for _ = 1, 12 do if T.agree("r38c2") then break end T.key(wr, D.up, INV_ACT) end
    T.key(wr, INV_DIR, A.accept); clock = clock + 500000; T.roTick()
    local pick = {}
    for i, ch in ipairs(C.els["r38l"].children) do pick[i] = ch.id end
    T.key(wr, D.down, INV_ACT)
    ok(FO._carry() ~= nil and T.ids("r38l") ~= table.concat(pick, " "), "story 38 move setup: carried one slot down")
    for i, id in ipairs(pick) do if id == "r38r9" then table.remove(pick, i) break end end
    table.insert(pick, 2, "r38r9")
    PNL.move(L, C.els["r38r9"].handle, 2)
    ok(FO._carry() == nil and T.ids("r38l") == table.concat(pick, " ") and #T.cbs == 1,
        "story 38 interrupted: panel.move cancels the carry first, then only its own move applies, no callback", T.ids("r38l"))
    T.keyUp(wr, A.accept)
    -- Interrupted: a child removed; a row locked; a hover-free focus change
    for _, how in ipairs({ "remove", "lock", "focus" }) do
        for _ = 1, 12 do if T.agree("r38c2") then break end T.key(wr, D.up, INV_ACT) end
        T.key(wr, INV_DIR, A.accept); clock = clock + 500000; T.roTick()
        T.key(wr, D.down, INV_ACT)
        local was = T.ids("r38l")
        ok(FO._carry() ~= nil, "story 38 interrupted " .. how .. ": carrying")
        if how == "remove" then
            local tmp = RS.create{ id = "r38tmp", place = { list = L } }
            ok(FO._carry() == nil, "story 38 interrupted: a child added cancels")
            RS.remove(tmp)
        elseif how == "lock" then
            RS.setLocked(rows[8], true)
            ok(FO._carry() == nil and T.tagged("r38r2").shift[1] == 0, "story 38 interrupted: a lock cancels")
            RS.setLocked(rows[8], false)
        else
            F.focus = T.btn("r38c6")
            T.roTick()
        end
        ok(FO._carry() == nil and #T.cbs == 1, "story 38 interrupted " .. how .. ": cancelled, no callback")
        T.keyUp(wr, A.accept)
    end
    -- Interrupted (follow-up review): a sibling removed, a same-id row.create that locks, a same-id list.create that
    -- turns reorderable off; each cancels the carry, the pickup order comes back (minus a removed row), no callback
    T.tmp38 = RS.create{ id = "r38tmp", place = { list = L } }
    tick()
    for _, how in ipairs({ "sibling", "relock", "unreorderable" }) do
        for _ = 1, 12 do if T.agree("r38c2") then break end T.key(wr, D.up, INV_ACT) end
        T.key(wr, INV_DIR, A.accept); clock = clock + 500000; T.roTick()
        local pick = {}
        for _, ch in ipairs(C.els["r38l"].children) do if not (how == "sibling" and ch.id == "r38tmp") then pick[#pick + 1] = ch.id end end
        T.key(wr, D.down, INV_ACT)
        ok(FO._carry() ~= nil, "story 38 interrupted " .. how .. ": carrying")
        if how == "sibling" then
            RS.remove(T.tmp38)
        elseif how == "relock" then
            RS.create{ id = "r38r8", place = { list = L }, locked = true }
        else
            LS.create{ id = "r38l", place = { screen = R, corner = "top-left" }, size = { 600, 200 }, reorderable = false }
        end
        ok(FO._carry() == nil and T.ids("r38l") == table.concat(pick, " ") and #T.cbs == 1,
            "story 38 interrupted " .. how .. ": cancelled, the pickup order back, no callback", T.ids("r38l"))
        ok(T.keyUp(wr, A.accept) == false and #T.cbs == 1, "story 38 interrupted " .. how .. ": the release drops nothing")
        if how == "relock" then
            RS.create{ id = "r38r8", place = { list = L }, locked = false }
        elseif how == "unreorderable" then
            LS.create{ id = "r38l", place = { screen = R, corner = "top-left" }, size = { 600, 200 }, reorderable = true,
                onReorder = function(h, ids)
                    T.cbs[#T.cbs + 1] = { h = h, ids = table.concat(ids, " ") }
                    cbIn[#cbIn + 1] = C.inDispatch
                    if T.cbThrow then error("boom in onReorder") end
                end }
        end
        tick()
    end
    T.tmp38 = nil
    -- Interrupted: a covered window
    for _ = 1, 12 do if T.agree("r38c2") then break end T.key(wr, D.up, INV_ACT) end
    T.key(wr, INV_DIR, A.accept); clock = clock + 500000; T.roTick()
    local W2 = SC.open{ id = "R38top" }
    ok(FO._carry() == nil and C.els["r38r2"].carryBg == nil and T.tagged("r38r2").shift[1] == 0, "story 38 interrupted: a covered window cancels")
    SC.close(W2)
    tick()
    -- Callback throws: the order stays, one WARN per list
    T.cbThrow = true
    local nW = countLogs("list 'r38l' onReorder")
    for _ = 1, 2 do
        for _ = 1, 12 do if T.agree("r38c2") then break end T.key(wr, D.up, INV_ACT) end
        T.key(wr, INV_DIR, A.accept); clock = clock + 500000; T.roTick()
        local was = T.ids("r38l")
        T.key(wr, D.down, INV_ACT)
        local moved = T.ids("r38l")
        T.keyUp(wr, A.accept)
        ok(T.ids("r38l") == moved and moved ~= was, "story 38 callback throws: the order stays")
    end
    ok(countLogs("list 'r38l' onReorder") == nW + 1 and C.inDispatch == 0, "story 38 callback throws: one WARN per list", countLogs("list 'r38l' onReorder") - nW)
    T.cbThrow = nil
    T.cbs = {}

    -- Mouse: r3 dragged between r5 and r6 -> r1 r2 r4 r5 r3 r6...; one onReorder; focus on r3's line
    LS.create{ id = "r38l", place = { screen = R, corner = "top-left" }, size = { 600, 200 }, reorderable = true,
        onReorder = function(h, ids) T.cbs[#T.cbs + 1] = { h = h, ids = table.concat(ids, " ") } end }
    local base = { "r38r1", "r38r2", "r38r3", "r38r4", "r38r5", "r38r6", "r38r7", "r38r8", "r38r9", "r38r10" }
    local hs = {}
    for i, id in ipairs(base) do hs[i] = C.els[id].handle end
    PNL.setOrder(L, hs)
    tick()
    loads, gets = AS.stats.loads, F.getAssets
    local lifts = F.lifts or 0
    F.stale = true -- VM run 1: rows out of view have no painted geometry; the drag must not depend on it
    local okD, op = T.dragStart("r38r3")
    rw = T.tagged("r38r3")
    ok(okD == true and op.DefaultDragVisual and op.DefaultDragVisual.__class == "WBP_NucleusLift_C" and op.Pivot == 0 and op.Tag == rw.tag,
        "story 38 drag start: DragOk, the lift as the visual from the grab point, the row's tag")
    local lift = op.DefaultDragVisual
    ok(rw.opacity == theme.reorder.sourceOpacity and RO.stats().dragging, "story 38 drag: the source at 40%", rw.opacity)
    ok(#lift.HBox.children == 1 and lift.HBox.children[1].text == "MOD 3" and lift.HBox.children[1].Slot.Size.SizeRule == 1 and lift.HBox.children[1].Slot.Size.Value == 4,
        "story 38 lift: a copy of the row's text, its fill weight")
    ok(lift.size and lift.size[2] == rw.h and lift.mat ~= nil, "story 38 lift: the row's size, the band's look", lift.size and table.concat(lift.size, "x"))
    ok(lift.box and lift.box[1] == 128 and lift.box[2] == 44 and T.near(lift.box[3], 0.24), "UI design system story 2: the lifted copy's band is a Box 128 x 44, margin 0.24")
    ok(AS.stats.loads == loads and F.getAssets == gets, "story 38 drag start: no asset load in the hook", F.getAssets - gets)
    ok(T.agree("r38r3") and C.inDispatch == 0, "story 38 drag: focus and the band on r3")
    T.at("r38l", (T.rowY("r38r5", true) + T.rowY("r38r6", true)) / 2)
    T.roTick()
    local lw = T.tagged("r38l")
    ok(lw.Line.vis == 3 and lw.Line.color and lw.Line.color.R == theme.game.accent.r and math.abs(lw.Line.Slot.top - (T.rowY("r38r6") - 2 - 1)) <= 1,
        "story 38 drag: the accent line at the slot between r5 and r6", lw.Line.Slot.top)
    loads, gets = AS.stats.loads, F.getAssets
    T.drop("r38l", op, true)
    ok(AS.stats.loads == loads and F.getAssets == gets, "story 38 mouse drop: no asset load in the hook", F.getAssets - gets)
    ok(T.ids("r38l") == "r38r1 r38r2 r38r4 r38r5 r38r3 r38r6 r38r7 r38r8 r38r9 r38r10" and #T.cbs == 1 and T.cbs[1].ids == T.ids("r38l"),
        "story 38 mouse drop: r3 between r5 and r6, one onReorder with the same ids", T.ids("r38l"))
    ok(rw.opacity == 1 and lw.Line.vis == 1 and not RO.stats().dragging and T.agree("r38r3"), "story 38 mouse drop: opacity back, the line hidden, focus on r3")
    -- Same slot: directly above itself -> no rebuild, no callback
    local rebuilds = C.stats.panelRebuilds
    okD, op = T.dragStart("r38r3")
    T.at("r38l", T.rowY("r38r3") - 1)
    T.roTick()
    T.drop("r38l", op, true)
    ok(#T.cbs == 1 and C.stats.panelRebuilds == rebuilds, "story 38 same slot: no rebuild, no callback")
    -- Locked barrier: drag r3 above r1 -> the line below r1; the drop puts r3 at index 2
    okD, op = T.dragStart("r38r3")
    T.at("r38l", 2)
    T.roTick()
    ok(lw.Line.Slot.top >= T.rowY("r38r2") - 4, "story 38 locked barrier: the line clamps below r1", lw.Line.Slot.top)
    T.drop("r38l", op, true)
    ok(T.ids("r38l"):sub(1, 17) == "r38r1 r38r3 r38r2" and #T.cbs == 2, "story 38 locked barrier: r3 at index 2", T.ids("r38l"))
    -- Cancel: Escape (the row's OnDragCancelled), a right release, a release outside, B
    local cancels = RO.stats().dragCancels
    for _, how in ipairs({ "escape", "right", "outside", "b" }) do
        local was = T.ids("r38l")
        okD, op = T.dragStart("r38r4")
        T.at("r38l", T.rowY("r38r7", true))
        T.roTick()
        if how == "escape" then T.dragCancel("r38r4")
        elseif how == "right" then T.drop("r38l", op, false)
        elseif how == "outside" then T.at("r38l", 400); T.drop("r38l", op, true)
        else
            ok(T.key(wr, INV_DIR, A.back) and rec.open, "story 38 B during a drag: handled, the window stays")
            ok(F.dragCancels > 0 and not F.dragging, "story 38 B: Slate's drag cancelled")
            T.dragCancel("r38r4")
        end
        ok(okD and T.ids("r38l") == was and #T.cbs == 2 and T.tagged("r38r4").opacity == 1 and lw.Line.vis == 1 and not RO.stats().dragging,
            "story 38 cancel (" .. how .. "): order unchanged, no callback, opacity back, line hidden", T.ids("r38l"))
    end
    ok(RO.stats().dragCancels == cancels + 4, "story 38 cancel: four counted", RO.stats().dragCancels - cancels)
    ok(rec.open, "story 38 cancel: the window stays open")
    -- Auto-scroll: the pointer held in the bottom 32 units scrolls to the end; the drop lands at a later slot
    okD, op = T.dragStart("r38r2")
    T.at("r38l", 200 - 8)
    local o0 = lw.Scroll.offset
    for _ = 1, 40 do clock = clock + 16000; T.roTick() end
    ok(lw.Scroll.offset > o0 and math.abs(lw.Scroll.offset - lw.Scroll:GetScrollOffsetOfEnd()) < 1e-6, "story 38 auto-scroll: the offset grows to the end", lw.Scroll.offset)
    T.at("r38l", T.rowY("r38r9", true) + 1)
    T.drop("r38l", op, true)
    ok(T.ids("r38l"):find("r38r9 r38r2 r38r10", 1, true) and #T.cbs == 3, "story 38 auto-scroll: the drop lands at a slot that was off-screen", T.ids("r38l"))
    lw.Scroll.offset = 0
    -- Interrupted drag: an API change cancels it (Slate's drag too)
    okD, op = T.dragStart("r38r4")
    local dc = F.dragCancels
    RS.setVisible(rows[7], false)
    ok(not RO.stats().dragging and F.dragCancels == dc + 1 and T.tagged("r38r4").opacity == 1, "story 38 interrupted drag: an API change cancels it")
    T.dragCancel("r38r4")
    RS.setVisible(rows[7], true)
    -- IsDragDropping turns false without an end this state saw: the loop cancels
    okD, op = T.dragStart("r38r4")
    F.dragging = false
    T.roTick()
    ok(not RO.stats().dragging and #T.cbs == 3, "story 38 loop: IsDragDropping false ends the drag, no callback")
    -- Cold lift class: the drag runs without a copy, no GetAsset in the hook
    kill(T.LIFTCLASS)
    gets = F.getAssets
    okD, op = T.dragStart("r38r4")
    ok(okD and op.DefaultDragVisual == nil and op.Tag == "" and F.getAssets == gets, "story 38 cold lift class: no copy, no GetAsset", F.getAssets - gets)
    T.dragCancel("r38r4")
    T.LIFTCLASS = cls("/Game/Mods/Nucleus/WBP_NucleusLift.WBP_NucleusLift_C")
    tick()
    -- Foreign or stale: another mod's row, a stale widget, an off-thread hook, another mod's list, an operation not ours
    local ign0 = RO.stats().ignored
    local other = tagged(widget("WBP_NucleusRow_C", "/Engine/Transient.WBP_NucleusRow_C_o38"))
    other.tag = "nucleus:OtherMod:r38r3"
    other.DragOp, other.DragOk = obj({}), false
    fireHook(T.DSTART, other)
    ok(other.DragOk == false, "story 38 foreign row: DragOk stays false")
    local copy = tagged(widget("WBP_NucleusRow_C", "/Engine/Transient.WBP_NucleusRow_C_c38"))
    copy.tag = "nucleus:TestMod:r38r3"
    copy.DragOp, copy.DragOk = obj({}), false
    fireHook(T.DSTART, copy)
    ok(copy.DragOk == false, "story 38 stale widget: DragOk stays false")
    local realDeref = _G.Nucleus_Deref
    _G.Nucleus_Deref = function() error("off the game thread") end
    local rw4 = T.tagged("r38r4")
    rw4.DragOp, rw4.DragOk = obj({}), false
    fireHook(T.DSTART, rw4)
    _G.Nucleus_Deref = realDeref
    ok(rw4.DragOk == false, "story 38 off-thread: DragOk stays false")
    okD, op = T.dragStart("r38r4")
    local olw = tagged(widget("WBP_NucleusList_C", "/Engine/Transient.WBP_NucleusList_C_o38"))
    olw.tag = "nucleus:OtherMod:r38l"
    olw.DropOp, olw.DropLeft = op, true
    fireHook(T.DROP, olw)
    ok(RO.stats().dragging, "story 38 another mod's list: ignored (its own state decides)")
    lw.DropOp, lw.DropLeft = obj({}), true
    fireHook(T.DROP, lw)
    ok(RO.stats().dragging and #T.cbs == 3, "story 38 an operation not this state's: ignored")
    T.dragCancel("r38r4")
    ok(RO.stats().ignored >= ign0 + 5, "story 38 foreign or stale: counted", RO.stats().ignored - ign0)
    -- Hover during a drag: ignored
    okD, op = T.dragStart("r38r4")
    ign = FO.stats().hoverIgnored
    T.move(); T.hover(T.tagged("r38r6"))
    ok(FO.stats().hoverIgnored == ign + 1, "story 38 a hover during a drag is ignored")
    T.dragCancel("r38r4")
    -- Elsewhere: not the top window -> no flag, a drag start refused
    local Wc = SC.open{ id = "R38c" }
    tick()
    ok(T.tagged("r38r4").Draggable == false, "story 38 covered: Draggable off")
    okD = T.dragStart("r38r4")
    ok(okD == false, "story 38 covered: a drag start is refused")
    SC.close(Wc)
    tick()
    ok(T.tagged("r38r4").Draggable == true, "story 38 top again: Draggable on")
    -- reorderable off (same-id create): flags off; a list on another host: no effect
    LS.create{ id = "r38l", place = { screen = R, corner = "top-left" }, size = { 600, 200 } }
    tick()
    ok(T.tagged("r38r4").Draggable == false and C.els["r38l"].onReorder == nil, "story 38 same-id create: reorderable off, the flags follow")
    ok(not FO._gripRow(C.els["r38r3"]), "story 38 reorderable off: no grip stop")
    LS.create{ id = "r38l", place = { screen = R, corner = "top-left" }, size = { 600, 200 }, reorderable = true }
    tick()
    ok(T.tagged("r38r4").Draggable == true, "story 38 same-id create: reorderable on again")
    -- A row's widget replaced by a new one at the same address: its flags are written again (the live widget decides)
    do
        local WBL = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
        for _, id in ipairs({ "r38r3", "r38r5" }) do
            local el = C.els[id]
            local old = handles[el.ref]
            local nw = WBL:Create(nil, ROWCLASS)
            nw.__addr, nw.tag, nw.parent, nw.Slot = old.__addr, old.tag, old.parent, old.Slot
            handles[el.ref] = nw
            if id == "r38r3" then
                ok(FO._targetOf(el) == nw and nw.bIsFocusable == true, "story 38 reused address: a grip row's new widget is made focusable")
            else
                RO.sync()
                ok(nw.Draggable == true, "story 38 reused address: a movable row's new widget gets Draggable")
            end
            handles[el.ref] = old
        end
    end
    SC.close(R)
    ok(FO.stats().faults == faults0 and RO.stats().faults == roFaults0 and C.inDispatch == 0, "story 38: no fault", RO.stats().faults - roFaults0)
end

-- ---------------------------------------------------------------- Mod Manager v2 story 4: the text box and the focus model
do
    local TBm = require("nucleus.ui.textbox")
    local TBCLASS = cls("/Game/Mods/Nucleus/WBP_NucleusTextbox.WBP_NucleusTextbox_C")
    local function newTextboxW()
        local w = widget("WBP_NucleusTextbox_C", "/Engine/Transient.WBP_NucleusTextbox_C_" .. (F.addr + 0x100), 40)
        tagged(w)
        w.Frame = T.inner(4)
        w.text, w.hint = "", ""
        local box = focusable({ __alive = true })
        box.parent = w
        function box:GetText() return { ToString = function() return w.text end } end
        w.Box = box
        function w:SetBoxText(t) self.text = t end
        function w:SetHint(h) self.hint = h end
        function w:SetWidth(v) self.width = v end
        function w:SetEnabledState(e) self.enabled = e end
        function w:SetBoxLook(f, size) self.look = { f, size } end
        function w:SetRenderOpacity(o) self.opacity = o end
        focusable(w)
        function w:SetFocusLook(on) self.focusLook = on; self.looks = (self.looks or 0) + 1 end
        return w
    end
    local WBL = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
    local base = WBL.Create
    WBL.Create = function(self, world, c, owner)
        if c == TBCLASS then return newTextboxW() end
        return base(self, world, c, owner)
    end
    local CHG, COM = "WBP_NucleusTextbox_C:Nucleus_OnTextboxChanged", "WBP_NucleusTextbox_C:Nucleus_OnTextboxCommit"
    local faults0 = FO.stats().faults
    local queue = {}
    ExecuteInGameThreadWithDelay = function(_, fn) queue[#queue + 1] = fn end
    local function runQueue() local q = queue; queue = {}; for _, f in ipairs(q) do f() end end
    local commits = {}
    local W = SC.open{ id = "TBW" }
    local wk = T.screenOf("TBW")
    local lst = LS.create{ id = "tbl", place = { screen = W, corner = "top-left" }, size = { 600, 300 } }
    local r1 = RS.create{ id = "tbr1", place = { list = lst } }
    local tb = TBm.create{ id = "ftb", place = { row = r1, fill = 1 }, hint = "SEARCH", onChange = T.rec("ftb"),
        onCommit = function(_, t) commits[#commits + 1] = t end }
    local r2 = RS.create{ id = "tbr2", place = { list = lst } }
    local bt = B.create{ id = "fbt", label = "DETAILS", place = { row = r2 }, onClick = function() end }
    tick()
    local w = T.tagged("ftb")
    ok(w ~= nil and C.els["ftb"] and FO.focusable(C.els["ftb"]), "v2 story 4: a text box is focusable")
    ok(T.agree("ftb"), "v2 story 4: the text box (the first line) holds focus on open", SC.stats().focus)
    -- Accept: the EditableText takes keyboard focus (typing)
    local types0 = FO.stats().types
    ok(T.key(wk, INV_DIR, A.accept) == true and F.focus == w.Box and FO.stats().types == types0 + 1, "v2 story 4: Accept on the field gives the box keyboard focus")
    ok(FO._typingIn(FO.lines(C.windowHost("TBW"), "#close:TBW")) == C.els["ftb"], "v2 story 4: the model sees the box being typed in")
    -- while typing every key but Escape is the box's
    ok(T.key(wk, D.down, INV_ACT) == false and F.focus == w.Box, "v2 story 4 typing: Down is left to the box")
    ok(T.key(wk, INV_DIR, A.accept) == false and F.focus == w.Box, "v2 story 4 typing: Accept (Enter, Space) is left to the box")
    ok(T.key(wk, D.left, INV_ACT) == false and F.focus == w.Box, "v2 story 4 typing: Left is left to the box (the caret)")
    -- typing reports through the change hook: onChange, focus stays in the box
    w.text = "clo"; fireHook(CHG, w)
    ok(TBm.get(tb) == "clo" and T.ncalls("ftb") == 1 and F.focus == w.Box, "v2 story 4 typing: onChange('clo'), keyboard focus stays in the box")
    -- Escape while typing: back to the field, the text kept, the window open
    local leaves0 = FO.stats().leaves
    ok(T.key(wk, INV_DIR, A.back) == true and F.focus == w and SC.isOpen(W) and FO.stats().leaves == leaves0 + 1 and TBm.get(tb) == "clo",
        "v2 story 4: Escape while typing leaves the box for the field, keeps the text, the window stays open")
    ok(T.agree("ftb"), "v2 story 4: the model is on the field after Escape")
    -- Down from the field: the next line (the button)
    ok(T.key(wk, D.down, INV_ACT) and T.agree("fbt"), "v2 story 4: Down from the field reaches the next row's button")
    -- A mouse click into the box while the model is elsewhere: typing moves the model there without stealing keyboard focus
    F.focus = w.Box
    w.text = "clock"; fireHook(CHG, w)
    ok(SC.stats().focus == "ftb" and F.focus == w.Box and T.ncalls("ftb") == 2, "v2 story 4: typing after a click moves the model to the field, the box keeps focus")
    ok(w.focusLook == true and T.tagged("fbt").focusLook == false, "v2 story 4: the field shows the focus look, the button lost it")
    -- Enter commits; the box's focus is cleared; focus goes back to the field
    clock = clock + 300000
    fireHook(COM, w)
    F.focus = nil -- ClearKeyboardFocusOnCommit
    local hb0 = FO.stats().handBacks
    ok(#commits == 1 and commits[1] == "clock" and #queue >= 1, "v2 story 4: Enter commits 'clock' and schedules the hand-back", #commits .. "/" .. tostring(commits[1]) .. "/" .. #queue)
    runQueue()
    ok(F.focus == w and T.agree("ftb") and FO.stats().handBacks == hb0 + 1, "v2 story 4: after the commit keyboard focus is back on the field")
    -- The focus clear's own commit (same text, at once) is the same commit
    fireHook(COM, w)
    ok(#commits == 1, "v2 story 4: the focus clear's second commit of the same text is not another onCommit")
    runQueue()
    -- A commit because a click moved focus to a button: focus stays on the button
    F.focus = w.Box
    w.text = "hud"; fireHook(CHG, w)
    F.focus = T.btn("fbt")
    clock = clock + 300000
    fireHook(COM, w)
    runQueue()
    ok(F.focus == T.btn("fbt") and commits[#commits] == "hud", "v2 story 4: a commit by a click elsewhere leaves keyboard focus where the click put it")
    -- Back on the field, Escape (not typing) closes the window
    F.focus = w
    ok(T.key(wk, INV_DIR, A.back) == true and not SC.isOpen(W), "v2 story 4: Escape on the field (not typing) closes the window")
    -- after the window went, a scheduled hand-back does nothing
    local hbClosed, focusClosed = FO.stats().handBacks, F.focus
    clock = clock + 300000
    fireHook(COM, w)
    runQueue()
    ok(SC.isOpen(W) == false and FO.stats().handBacks == hbClosed and F.focus == focusClosed,
        "v2 story 4: a hand-back after the window closed does nothing (no hand-back, keyboard focus unchanged)")
    -- The focus chip on a text box in a row (keys mode): its Background is the chip, its text in the ink through the
    -- Background's content tint; focus leaving it puts its own look back.
    do
        local savedNoChip = FO._noChip
        FO._noChip = false
        FO._input("keys")
        local W2 = SC.open{ id = "TBC" }
        local wk2 = T.screenOf("TBC")
        local l2 = LS.create{ id = "tbcl", place = { screen = W2, corner = "top-left" }, size = { 600, 300 } }
        local rr1 = RS.create{ id = "tbcr1", place = { list = l2 } }
        TBm.create{ id = "ctb", place = { row = rr1, fill = 1 } }
        local rr2 = RS.create{ id = "tbcr2", place = { list = l2 } }
        B.create{ id = "cbt", label = "GO", place = { row = rr2 }, onClick = function() end }
        tick()
        local cw = T.tagged("ctb")
        cw.Background = { SetContentColorAndOpacity = function(bg, col) bg.tint = col end }
        local cf0 = FO.stats().chipFaults
        ok(T.key(wk2, D.down, INV_ACT) and T.agree("cbt"), "v2 story 4 chip: Down to the button")
        local own = cw.mat -- the box's own look (the chip it had on open is off)
        ok(own ~= nil and C.els["ctb"].chipOn == nil, "v2 story 4 chip: unfocused, the box's own look")
        ok(T.key(wk2, D.up, INV_ACT) and T.agree("ctb"), "v2 story 4 chip: Up back to the text box")
        local el = C.els["ctb"]
        ok(el.chipOn ~= nil and FO._lookOf(el, true) == "chip", "v2 story 4 chip: the text box in a row shows the chip", tostring(el.chipOn))
        ok(cw.mat ~= own or cw.bg ~= nil, "v2 story 4 chip: its Background is the chip's", tostring(own) .. "|" .. tostring(cw.mat) .. "|" .. tostring(cw.bg) .. "|" .. tostring(el.chipOn))
        ok(T.inkNumber("ctb"), "v2 story 4 chip: its text in the ink (the Background's content tint)")
        ok(FO.stats().chipFaults == cf0, "v2 story 4 chip: no chip fault")
        ok(T.key(wk2, D.down, INV_ACT) and T.agree("cbt"), "v2 story 4 chip: Down again")
        ok(el.chipOn == nil and el.lookKey ~= "chip" and cw.mat == own, "v2 story 4 chip: focus gone, the box's own look is back", tostring(el.chipOn) .. "|" .. tostring(el.lookKey) .. "|" .. tostring(cw.mat))
        ok(FO.stats().chipFaults == cf0, "v2 story 4 chip: still no chip fault")
        SC.close(W2)
        FO._noChip = savedNoChip
    end
    ExecuteInGameThreadWithDelay = nil
    ok(FO.stats().faults == faults0 and C.inDispatch == 0, "v2 story 4: no fault")
end

-- ---------------------------------------------------------------- Mod Manager v2 story 9 (0.28.0, UI-18)
-- A list's onFocus and side, a window's actions (NavKey), core.ui.focus, a button's selected look, a text's minWidth and
-- align, a vertical panel inside a row: every core row of the story's I/O matrix on the fake engine.
do
    local PN = require("nucleus.ui.panel")
    local TBm = require("nucleus.ui.textbox")
    local faults0 = FO.stats().faults
    -- A window action key: the Blueprint sets NavDir 7, NavAction 3, NavKey 1..4 (X, Y, LB, RB and their twins).
    local function akey(w, k)
        w.NavDir, w.NavAction, w.NavKey, w.NavHandled = INV_DIR, INV_ACT, k, false
        fireHook(NAV, w)
        w.NavKey = 0
        return w.NavHandled
    end
    local acts = {}
    local function act(name) return function(win) acts[#acts + 1] = { name = name, win = win } end end
    local W = SC.open{ id = "U18", actions = { x = act("x"), lb = act("lb") } }
    local wk = T.screenOf("U18")
    local seen = {}
    local function onF(list, row) seen[#seen + 1] = { list = list, row = row.id } end
    local dp = PN.create{ id = "u18dp", place = { screen = W, corner = "top-right" }, layout = "vertical" }
    X.create{ id = "u18dpt", text = "TITLE", place = { panel = dp }, style = { font = "heading", minWidth = 520 } }
    local acts1 = RS.create{ id = "u18dpa", place = { panel = dp } }
    B.create{ id = "u18in", label = "INSTALL", place = { row = acts1 }, onClick = T.rec("u18in") }
    B.create{ id = "u18un", label = "UNINSTALL", place = { row = acts1 }, onClick = T.rec("u18un") }
    local L = LS.create{ id = "u18l", place = { screen = W, corner = "top-left" }, size = { 600, 400 }, onFocus = onF, side = dp }
    local rows = {}
    for i = 1, 4 do
        rows[i] = RS.create{ id = "u18r" .. i, place = { list = L } }
        X.create{ id = "u18ic" .. i, text = "M", place = { row = rows[i] }, style = { font = "heading", minWidth = 56, align = "center", background = { r = 0.2, g = 0.1, b = 0.1 } } }
        local tx = PN.create{ id = "u18tx" .. i, place = { row = rows[i], fill = 1 }, layout = "vertical", style = { background = "none", padding = "none" } }
        X.create{ id = "u18nm" .. i, text = "MOD " .. i, place = { panel = tx } }
        X.create{ id = "u18ds" .. i, text = "desc", place = { panel = tx }, style = { font = "small", overflow = "ellipsis" } }
        B.create{ id = "u18a" .. i, label = "INSTALL", place = { row = rows[i] }, onClick = T.rec("u18a" .. i) }
    end
    -- row 2 has a second focusable (a gear) so Right / Left move inside a row
    B.create{ id = "u18g2", label = "G", place = { row = rows[2] }, onClick = T.rec("u18g2") }
    tick()
    local lines = FO.lines(C.windowHost("U18"), "#close:U18")
    ok(ids(lines[1]) == "u18a1" and ids(lines[2]) == "u18a2|u18g2" and ids(lines[5]) == "u18in|u18un",
        "UI-18 panel in a row: focus never walks into it (one stop per row), then the side panel's row", ids(lines[1]) .. " / " .. ids(lines[5]))
    -- the row's panel and its texts are attached inside the row
    local txw, rw = T.tagged("u18tx1"), T.tagged("u18r1")
    ok(txw ~= nil and txw.parent == rw.HBox and T.tagged("u18nm1").parent == txw.VBox and T.tagged("u18ds1").parent == txw.VBox,
        "UI-18 panel in a row: the panel sits in the row's box, its texts in the panel's vertical box")
    ok(txw.Slot and txw.Slot.Size.SizeRule == 1 and txw.Slot.Size.Value == 1, "UI-18 panel in a row: fill gives it a Fill slot", txw.Slot and txw.Slot.Size.SizeRule)
    -- minWidth and align
    local ic = T.tagged("u18ic1")
    ok(ic.Text.minW == 56 and ic.Text.just == 1, "UI-18 text: minWidth 56 (SetMinDesiredWidth) and align center (SetJustification 1)", tostring(ic.Text.minW) .. "/" .. tostring(ic.Text.just))
    ok(T.tagged("u18nm1").Text.minW == nil, "UI-18 text: no minWidth, no call")
    local c0 = T.calls()
    X.setStyle(C.els["u18ic1"].handle, { font = "heading", minWidth = 56, align = "center", background = { r = 0.2, g = 0.1, b = 0.1 } })
    ok(T.calls() == c0, "UI-18 text: the same style again makes no UObject call", T.calls() - c0)
    X.setStyle(C.els["u18ic1"].handle, { font = "heading", minWidth = 60, align = "right", background = { r = 0.2, g = 0.1, b = 0.1 } })
    ok(ic.Text.minW == 60 and ic.Text.just == 2, "UI-18 text: a new minWidth and align are applied")
    -- onFocus on open: the first row
    ok(T.agree("u18a1") and #seen == 1 and seen[1].row == "u18r1" and seen[1].list == L, "UI-18 onFocus: opening the window focuses row 1, onFocus(list, row 1) once", #seen)
    -- DOWN: once
    ok(T.key(wk, D.down, INV_ACT) and T.agree("u18a2") and #seen == 2 and seen[2].row == "u18r2", "UI-18 onFocus: DOWN into row 2, onFocus once", #seen)
    -- Right / Left within the row: none
    ok(T.key(wk, D.right, INV_ACT) and T.agree("u18g2") and T.key(wk, D.left, INV_ACT) and T.agree("u18a2") and #seen == 2,
        "UI-18 onFocus: Right / Left within the row: no onFocus", #seen)
    -- side: Right on the row's last focusable goes to the panel's first visible focusable line; Left comes back
    T.key(wk, D.right, INV_ACT)
    local sides0 = FO.stats().sides
    ok(T.key(wk, D.right, INV_ACT) and T.agree("u18in") and FO.stats().sides == sides0 + 1 and #seen == 2,
        "UI-18 side: RIGHT on the row's last focusable reaches the panel's first action; no onFocus", SC.stats().focus)
    ok(C.windows["U18"].lookRowId == "u18r2" and T.strong("u18r2"), "story 38 (C24): focus in the side panel, row 2 still holds the band", tostring(C.windows["U18"].lookRowId))
    ok(T.key(wk, D.right, INV_ACT) and T.agree("u18un"), "UI-18 side: Right inside the panel's row as before")
    ok(T.key(wk, D.left, INV_ACT) and T.agree("u18in"), "UI-18 side: Left inside the panel's row as before")
    ok(T.key(wk, D.left, INV_ACT) and T.agree("u18a2") and #seen == 2, "UI-18 side: LEFT on the panel's first action returns to row 2 (the row that last held focus), no onFocus", SC.stats().focus)
    -- the panel hidden: Right stays (no visible focusable there)
    PN.setVisible(dp, false)
    T.key(wk, D.right, INV_ACT)
    ok(T.key(wk, D.right, INV_ACT) and T.agree("u18g2"), "UI-18 side: the panel hidden, RIGHT at the row's end stays")
    PN.setVisible(dp, true)
    T.key(wk, D.left, INV_ACT)
    -- Design language story 33 (CAP-17): a list with side is select-only on hover. Hover into row 4: only the light; hover
    -- again: none; a click selects it, onFocus once.
    local hov = C.themeOf(C.els["u18r4"]).rowHoverSolid
    local function lit(id) local b = T.tagged(id).bg return b ~= nil and T.tintIs(b, hov) and C.els[id].selBg == "hover" end
    local moves33, hovers33 = FO.stats().moves, FO.stats().hovers
    T.move()
    T.hover(T.tagged("u18r4"))
    ok(T.agree("u18a2") and #seen == 2 and FO.stats().moves == moves33 and lit("u18r4") and C.els["u18r4"].selBg == "hover" and C.windows["U18"].lookRowId == "u18r2",
        "story 33 hover: a side list's row 4 is only lit; selection, focus, onFocus and the band stay", #seen)
    T.move()
    T.hover(T.tagged("u18r3"))
    ok(lit("u18r3") and not lit("u18r4") and C.els["u18r4"].selBg == nil and T.agree("u18a2") and #seen == 2,
        "story 33 hover: sweeping on moves the light, one row at a time, nothing selected")
    T.move()
    T.hover(T.tagged("u18r2"))
    ok(not lit("u18r3") and C.els["u18r2"].selBg ~= "hover" and T.strong("u18r2") and #seen == 2, "story 33 hover: the selected row keeps its band, no light on it")
    T.move()
    T.hover(T.tagged("u18r4"))
    FO.used(C.els["u18a4"])
    ok(T.agree("u18a4") and #seen == 3 and seen[3].row == "u18r4" and C.els["u18r4"].selBg ~= "hover" and C.windows["U18"].lookRowId == "u18r4",
        "story 33 click: the row is selected once (onFocus once), the band replaces the light", #seen)
    -- keys hide the light until the mouse moves
    T.move()
    T.hover(T.tagged("u18r3"))
    ok(lit("u18r3"), "story 33 keys: row 3 lit by the pointer")
    ok(T.key(wk, D.up, INV_ACT) and T.agree("u18a3") and #seen == 4 and not lit("u18r3") and C.windows["U18"].hoverHidden == true and C.els["u18r3"].selBg ~= "hover",
        "story 33 keys: UP selects row 3 (onFocus once) and hides the light", #seen)
    T.move()
    T.hover(T.tagged("u18r1"))
    ok(lit("u18r1") and C.windows["U18"].hoverHidden == nil and T.agree("u18a3") and #seen == 4, "story 33 keys: the mouse moving into a row lights it again")
    local nOld = #seen
    SC.focus(rows[4])
    ok(T.agree("u18a4") and #seen == nOld + 1, "story 33 setup: row 4 selected by core.ui.focus")
    local n4 = #seen - 1 -- the counts below expect the pre-story-33 numbering
    -- core.ui.focus: a row moves focus to its first focusable; onFocus once
    ok(SC.focus(rows[3]) == true and T.agree("u18a3") and #seen == n4 + 2 and seen[n4 + 2].row == "u18r3", "UI-18 focus(row): its first focusable, onFocus once", SC.stats().focus)
    ok(SC.focus(C.els["u18a3"].handle) == true and #seen == n4 + 2, "UI-18 focus: the same row again: no onFocus")
    ok(SC.focus(C.els["u18un"].handle) == true and T.agree("u18un") and #seen == n4 + 2, "UI-18 focus: a panel button (not a list row): no onFocus")
    ok(T.key(wk, D.left, INV_ACT) and T.key(wk, D.left, INV_ACT) and T.agree("u18a3"), "UI-18 side: after focus() into the panel, LEFT twice returns to row 3")
    -- focus refused
    B.setVisible(C.els["u18a4"].handle, false)
    local r1, why1 = SC.focus(C.els["u18a4"].handle)
    local r2, why2 = SC.focus(rows[4])
    ok(r1 == nil and why1 == "not focusable" and r2 == nil and why2 == "not focusable", "UI-18 focus: a hidden button, a row with nothing focusable: nil, 'not focusable'", tostring(why1) .. "/" .. tostring(why2))
    B.setVisible(C.els["u18a4"].handle, true)
    B.setEnabled(C.els["u18a4"].handle, false)
    ok(select(2, SC.focus(C.els["u18a4"].handle)) == "not focusable", "UI-18 focus: a disabled button: 'not focusable'")
    B.setEnabled(C.els["u18a4"].handle, true)
    ok(select(2, SC.focus(C.els["u18nm1"].handle)) == "not focusable", "UI-18 focus: a text: 'not focusable'")
    ok(select(2, SC.focus(mt)) == "not on top window", "UI-18 focus: an element on the menu: 'not on top window'")
    -- onFocus is never re-entrant: a focus() inside the callback is reported after it returns
    local depth, maxDepth, order = 0, 0, {}
    LS.create{ id = "u18l", place = { screen = W, corner = "top-left" }, size = { 600, 400 }, side = dp,
        onFocus = function(_, row)
            depth = depth + 1
            maxDepth = math.max(maxDepth, depth)
            order[#order + 1] = row.id
            if row.id == "u18r1" then SC.focus(rows[2]) end
            depth = depth - 1
        end }
    SC.focus(rows[1])
    ok(maxDepth == 1 and table.concat(order, ",") == "u18r1,u18r2" and T.agree("u18a2"), "UI-18 onFocus: never re-entrant; a move inside it is reported after it returns", table.concat(order, ","))
    -- a throwing callback: logged once, focus still moves
    local w0 = countLogs("list 'u18l' onFocus")
    LS.create{ id = "u18l", place = { screen = W, corner = "top-left" }, size = { 600, 400 }, side = dp, onFocus = function() error("boom") end }
    SC.focus(rows[3]); SC.focus(rows[4])
    ok(T.agree("u18a4") and countLogs("list 'u18l' onFocus") == w0 + 1 and C.inDispatch == 0, "UI-18 onFocus: a throw is logged once per list; focus still moves")
    -- re-created without onFocus: cleared
    LS.create{ id = "u18l", place = { screen = W, corner = "top-left" }, size = { 600, 400 }, side = dp }
    local n0 = #seen
    SC.focus(rows[1])
    ok(#seen == n0 and T.agree("u18a1"), "UI-18 onFocus: re-created without it: cleared")
    LS.create{ id = "u18l", place = { screen = W, corner = "top-left" }, size = { 600, 400 }, side = dp, onFocus = onF }
    -- Design language story 33 (CAP-17): the entry control and the row height
    do
        local function mk(extra)
            local o = { id = "u18l", place = { screen = W, corner = "top-left" }, size = { 600, 400 }, side = dp, onFocus = onF }
            for k, v in pairs(extra or {}) do o[k] = v end
            return LS.create(o)
        end
        SC.focus(rows[3])
        local nSeen = #seen
        ok(T.key(wk, INV_DIR, A.accept) == false and T.agree("u18a3"), "story 33 A without an entry: no focus move (left to the button)")
        mk{ entry = C.els["u18in"].handle }
        ok(C.els["u18l"].entryId == "u18in", "story 33 entry: stored on the list")
        ok(T.key(wk, INV_DIR, A.accept) == true and T.agree("u18in") and #seen == nSeen, "story 33 A on a row with an entry: focus moves to the entry control, no onFocus")
        ok(T.key(wk, INV_DIR, A.back) == true and T.agree("u18a3") and C.windows["U18"].lookRowId == "u18r3" and #seen == nSeen, "story 33 B in the panel: focus returns to the same row, which keeps its band")
        ok(T.key(wk, D.right, INV_ACT) and T.agree("u18in"), "story 33 Right on a row's last control: the entry control")
        ok(T.key(wk, D.right, INV_ACT) and T.agree("u18un") and T.key(wk, INV_DIR, A.back) == true and T.agree("u18a3"), "story 33 B anywhere on the side panel returns to the row")
        mk{}
        ok(C.els["u18l"].entryId == nil, "story 33 re-created without entry: cleared")
        -- rowHeight: padding makes the row that tall from the measured content
        mk{ rowHeight = 38 }
        local rw, rel = T.tagged("u18r3"), C.els["u18r3"]
        local hb0 = rw.HBox
        rw.HBox = { ForceLayoutPrepass = function() end, GetDesiredSize = function() return { X = 100, Y = 26 } end }
        X._applyRowPad(rel, rw)
        ok(rel.contentH == 26 and rw.Background.pad and rw.Background.pad[2] == 6 and rw.Background.pad[4] == 6, "story 33 rowHeight 38 over content 26: 6 units above and below",
            rw.Background.pad and table.concat(rw.Background.pad, ","))
        rw.HBox = { ForceLayoutPrepass = function() end, GetDesiredSize = function() return { X = 100, Y = 50 } end }
        X._applyRowPad(rel, rw)
        ok(rw.Background.pad[2] == 0, "story 33 rowHeight below the content: no padding (never negative)")
        rw.HBox = hb0
        mk{}
        ok(C.els["u18l"].rowHeight == nil and select(2, X._rowPad(rel)) == theme.themes.nightmare.listRowPadY, "story 33 re-created without rowHeight: the theme's padding again")
        -- bad values
        local pre = "nucleus.ui.list.create: "
        local function bad(extra, msg, name) raises(function() mk(extra) end, pre .. msg, name) end
        bad({ entry = "x" }, "entry must be an element handle on the side panel or nil, got 'x'", "story 33 entry: a string")
        bad({ entry = C.els["u18a1"].handle }, "entry 'u18a1' is not on the side panel 'u18dp'", "story 33 entry: a button of a list row")
        bad({ entry = dp }, "entry 'u18dp' is a panel, not a control on the side panel", "story 33 entry: the panel itself")
        bad({ entry = { id = "u18in" } }, "entry is not an element handle of this mod (use the handle its create call returned)", "story 33 entry: a forged handle")
        bad({ rowHeight = "38" }, "rowHeight must be a number from 16 to 200 (units), got '38'", "story 33 rowHeight: a string")
        bad({ rowHeight = 15 }, "rowHeight must be a number from 16 to 200 (units), got 15", "story 33 rowHeight: too small")
        bad({ rowHeight = 201 }, "rowHeight must be a number from 16 to 200 (units), got 201", "story 33 rowHeight: too large")
        bad({ rowHeight = 0 / 0 }, "rowHeight must be a number from 16 to 200 (units), got NaN", "story 33 rowHeight: NaN")
        raises(function() LS.create{ id = "u18nl", place = { screen = W, corner = "bottom-left" }, size = { 100, 100 }, entry = C.els["u18in"].handle } end,
            pre .. "entry needs side (the panel the entry control sits on)", "story 33 entry: no side")
        -- Review fixes: the light follows the pointer off the row, the tick re-lights after the keys, rows are measured again
        do
            local rec33 = C.windows["U18"]
            SC.focus(rows[1])
            local function lit33(id) return C.els[id].selBg == "hover" end
            T.move()
            T.hover(T.tagged("u18r3"))
            ok(rec33.hoverRowId == "u18r3" and lit33("u18r3"), "story 33 tick: row 3 lit by a hover")
            T.tagged("u18r3").IsHovered = function() return false end
            tick()
            ok(rec33.hoverRowId == nil and not lit33("u18r3") and not lit33("u18r1") and not lit33("u18r2") and not lit33("u18r4"),
                "story 33 tick: the pointer left the row: no row is lit, hoverRowId nil")
            -- keys hide the light; the pointer then rests on row 4's control and moves: the tick lights row 4 without a hover event
            ok(T.key(wk, D.down, INV_ACT) and rec33.hoverHidden == true, "story 33 tick: a key hides the light")
            T.move()
            T.tagged("u18r4").IsHovered = function() return true end
            T.btn("u18a4").IsHovered = function() return true end
            local hfd33 = wk.HasFocusedDescendants
            wk.HasFocusedDescendants = function() return true end -- focus is inside the window (the fake's chain stops short)
            tick()
            wk.HasFocusedDescendants = hfd33
            ok(rec33.hoverHidden == nil and lit33("u18r4") and rec33.hoverRowId == "u18r4", "story 33 tick backstop: the pointer moved over row 4's control: the light is back, no hover event")
            T.tagged("u18r4").IsHovered = function() return false end
            T.btn("u18a4").IsHovered = function() return false end
            tick()
            ok(rec33.hoverRowId == nil, "story 33 tick: and off again")
            -- rowHeight: the tick measures rows again
            mk{ rowHeight = 38 }
            local rw2, hb2 = T.tagged("u18r4"), T.tagged("u18r4").HBox
            local function stub(y) rw2.HBox = { ForceLayoutPrepass = function() end, GetDesiredSize = function() return { X = 100, Y = y } end } end
            stub(26)
            local f0 = FO.stats().rowFits or 0
            tick()
            ok(rw2.Background.pad and rw2.Background.pad[2] == 6 and (FO.stats().rowFits or 0) > f0, "story 33 tick: a row's content measured 26: padding 6, counted")
            stub(30)
            local f1 = FO.stats().rowFits
            tick()
            ok(rw2.Background.pad[2] == 4 and FO.stats().rowFits > f1, "story 33 tick: the content grew to 30: padding 4, counted")
            local f2 = FO.stats().rowFits
            tick()
            ok(FO.stats().rowFits == f2, "story 33 tick: nothing changed: no new count")
            LS.setVisible(C.els["u18l"].handle, false)
            stub(40)
            tick()
            ok(rw2.Background.pad[2] == 4 and FO.stats().rowFits == f2, "story 33 tick: a hidden list is not measured")
            LS.setVisible(C.els["u18l"].handle, true)
            rw2.HBox = hb2
            -- a reorderable list with an entry: A starts the hold (no move to the entry), Right still reaches it
            mk{ reorderable = true, entry = C.els["u18in"].handle }
            tick(); tick()
            SC.focus(rows[3])
            T.key(wk, INV_DIR, A.accept)
            ok(T.agree("u18a3") and FO._hold() ~= nil, "story 33 reorderable with entry: A starts the hold, focus does not go to the entry")
            FO._testHoldCarry(nil, nil)
            ok(T.key(wk, D.right, INV_ACT) and T.agree("u18in"), "story 33 reorderable with entry: Right still reaches the entry")
            mk{}
        end
        SC.focus(rows[1])
    end
    -- actions: X runs x(window), Handled; Y has no action: unhandled; each open replaces them
    acts = {}
    ok(akey(wk, 1) == true and #acts == 1 and acts[1].name == "x" and acts[1].win == W, "UI-18 actions: X runs x(window), Handled", #acts)
    ok(akey(wk, 3) == true and acts[2].name == "lb", "UI-18 actions: Q / LB runs lb")
    ok(akey(wk, 2) == false and #acts == 2, "UI-18 actions: Y without an action: unhandled, as before")
    ok(akey(wk, 9) == false and #acts == 2, "UI-18 actions: an out-of-range NavKey: ignored")
    SC.open{ id = "U18", actions = { y = act("y") } }
    ok(akey(wk, 1) == false and akey(wk, 2) == true and acts[#acts].name == "y", "UI-18 actions: open again replaces them (x gone, y set)")
    SC.open{ id = "U18", actions = { x = function() error("act boom") end, y = act("y") } }
    ok(akey(wk, 1) == true and FO.stats().actionThrows >= 1 and countLogs("action x") == 1 and C.inDispatch == 0, "UI-18 actions: a throwing action is logged once, still Handled")
    -- an open without actions clears them
    local nClr = #acts
    SC.open{ id = "U18" }
    ok(akey(wk, 1) == false and #acts == nClr and C.windows["U18"].actions == nil, "UI-18 actions: an open without actions clears them (X unhandled, nothing run)", #acts - nClr)
    SC.open{ id = "U18", actions = { x = act("x"), y = act("y"), lb = act("lb"), rb = act("rb") } }
    -- a fresh open forgets the list's row: focus on row 1, close, open again: onFocus once more for row 1
    ok(T.agree("u18a1"), "UI-18 onFocus: focus on row 1 before the close")
    local nOpen = #seen
    SC.close(W)
    W = SC.open{ id = "U18", actions = { x = act("x"), y = act("y"), lb = act("lb"), rb = act("rb") } }
    wk = T.screenOf("U18")
    tick()
    ok(T.agree("u18a1") and #seen == nOpen + 1 and seen[#seen].row == "u18r1", "UI-18 onFocus: a fresh open fires onFocus once more for row 1 (the rows forgotten)", #seen - nOpen)
    -- Slate moved focus straight to row 3's button (the analog stick, a click): the next key adopts it, onFocus once
    local nSlate = #seen
    F.focus = T.tagged("u18a3").Btn
    ok(akey(wk, 2) == true and T.agree("u18a3") and #seen == nSlate + 1 and seen[#seen].row == "u18r3", "UI-18 onFocus: focus moved by Slate to row 3, the next key (Y): onFocus once with row 3", #seen - nSlate)
    akey(wk, 2)
    ok(#seen == nSlate + 1, "UI-18 onFocus: the key after it: no second onFocus")
    -- a text box typing: the key is the box's
    local tb = TBm.create{ id = "u18q", place = { screen = W, corner = "top-left" }, hint = "SEARCH" }
    tick()
    local tw = T.tagged("u18q")
    ok(SC.focus(tb) == true and T.agree("u18q"), "UI-18 focus: a text box's field")
    local na = #acts
    ok(akey(wk, 1) == true and #acts == na + 1, "UI-18 actions: X on the text box's field (not typing): the action")
    ok(T.key(wk, INV_DIR, A.accept) == true and F.focus == tw.Box, "UI-18 actions: Accept starts typing")
    ok(akey(wk, 1) == false and #acts == na + 1, "UI-18 actions: X while typing is left to the box (the letter goes in)")
    ok(T.key(wk, INV_DIR, A.back) == true and F.focus == tw, "UI-18 actions: Escape leaves the box")
    -- another window on top: focus refused, its keys are its own
    local W2 = SC.open{ id = "U18b" }
    ok(select(2, SC.focus(rows[1])) == "not on top window", "UI-18 focus: another window on top: 'not on top window'")
    SC.close(W2)
    -- selected: a tab keeps the selection face
    local tabs = RS.create{ id = "u18tabs", place = { screen = W, corner = "top-left" } }
    local t1 = B.create{ id = "u18t1", label = "INSTALLED", place = { row = tabs }, selected = true, onClick = function() end }
    local t2 = B.create{ id = "u18t2", label = "BROWSE", place = { row = tabs }, onClick = function() end }
    tick()
    local w1, w2 = T.tagged("u18t1"), T.tagged("u18t2")
    ok(w1.mats and w1.mats[1] == T.SEL and w1.mats[2] == T.SEL, "UI-18 selected: a selected game-look button shows the selection material", w1.mats and tostring(w1.mats[1]))
    ok(w2.mats and w2.mats[1] == T.STRIP, "UI-18 selected: an unselected one its own strip")
    B.setSelected(t2, true); B.setSelected(t1, false)
    ok(w2.mats[1] == T.SEL and w1.mats[1] == T.STRIP and C.els["u18t2"].selected == true, "UI-18 setSelected: the look moves")
    local c1 = T.calls()
    B.setSelected(t2, true)
    ok(T.calls() == c1, "UI-18 setSelected: unchanged, no UObject call")
    ok(SC.focus(t2) == true and T.agree("u18t2"), "UI-18 selected: still focusable")
    SC.focus(t1)
    ok(w2.mats[1] == T.SEL, "UI-18 selected: focus leaving keeps the selected face")
    B.create{ id = "u18t2", label = "BROWSE", place = { row = tabs }, onClick = function() end }
    ok(w2.mats[1] == T.STRIP and C.els["u18t2"].selected == false, "UI-18 selected: re-created without it: its own look")
    -- bad input: raises <Core>.ui.<fn>: ..., nothing created or changed
    local LC, PC, BC2, SO, ST = "nucleus.ui.list.create: ", "nucleus.ui.panel.create: ", "nucleus.ui.button.", "nucleus.ui.screen.open: ", "nucleus.ui.text: "
    local function lc(extra)
        return function()
            local o = { id = "u18bad", place = { screen = W, corner = "top-left" }, size = { 100, 100 } }
            for k, v in pairs(extra) do o[k] = v end
            return LS.create(o)
        end
    end
    T.bad(lc({ onFocus = 1 }), LC .. "onFocus must be a function or nil, got 1", "UI-18 bad: onFocus = 1")
    T.bad(lc({ side = L }), LC .. "side 'u18l' is a list, not a panel", "UI-18 bad: side = a list")
    T.bad(lc({ side = 5 }), LC .. "side must be a panel handle or nil, got 5", "UI-18 bad: side = 5")
    local other = PN.create{ id = "u18other", place = { host = "menu", corner = "top-left" } }
    T.bad(lc({ side = other }), LC .. "side panel 'u18other' is on host 'menu'", "UI-18 bad: side = another host's panel")
    PN.remove(other)
    T.bad(lc({ side = other }), LC .. "side handle 'u18other' was removed", "UI-18 bad: side = a removed panel")
    T.bad(lc({ side = C.els["u18tx1"].handle }), LC .. "side panel 'u18tx1' sits inside row 'u18r1'", "UI-18 bad: side = a panel inside a row")
    local L0 = C.els["u18l"]
    local onF0, side0 = L0.onFocus, L0.sideId
    raises(function() LS.create{ id = "u18l", place = { screen = W, corner = "top-left" }, size = { 600, 400 }, onFocus = "x" } end, LC .. "onFocus must be a function", "UI-18 bad: re-create with onFocus = 'x'")
    ok(L0.onFocus == onF0 and L0.sideId == side0, "UI-18 bad: a refused re-create changes nothing")
    local function so(extra) return function() local o = { id = "U18" } for k, v in pairs(extra) do o[k] = v end return SC.open(o) end end
    local acts0 = C.windows["U18"].actions
    raises(so({ actions = { z = function() end } }), SO .. "unknown action 'z' (valid: details, fulltext, lb, rb, resetRow, resetTab, search, x, y)", "UI-18 bad: actions = { z = fn }")
    raises(so({ actions = { x = 1 } }), SO .. "actions.x must be a function, got 1", "UI-18 bad: actions = { x = 1 }")
    raises(so({ actions = 5 }), SO .. "actions must be a table", "UI-18 bad: actions = 5")
    raises(so({ actions = { [1] = function() end } }), SO .. "unknown action 1", "UI-18 bad: actions = { fn }")
    ok(C.windows["U18"].actions == acts0, "UI-18 bad: a refused open keeps the window's actions")
    raises(function() SC.focus("x") end, "nucleus.ui.focus: expected an element handle, got 'x'", "UI-18 bad: focus('x')")
    raises(function() SC.focus({}) end, "nucleus.ui.focus: not an element handle", "UI-18 bad: focus({})")
    raises(function() SC.focus(W) end, "nucleus.ui.focus: not an element handle", "UI-18 bad: focus(window)")
    raises(function() SC.focus(rows[1], 2) end, "nucleus.ui.focus: expected 1 argument (handle), got 2", "UI-18 bad: focus(h, 2)")
    raises(function() SC.focus(other) end, "nucleus.ui.panel: handle 'u18other' was removed", "UI-18 bad: focus(removed)")
    T.bad(function() B.create{ id = "u18bb", label = "X", place = { row = tabs }, onClick = function() end, selected = 1 } end, BC2 .. "create: selected must be a boolean or nil, got 1", "UI-18 bad: selected = 1")
    raises(function() B.setSelected(t1, 1) end, BC2 .. "setSelected: selected must be a boolean, got 1", "UI-18 bad: setSelected(h, 1)")
    raises(function() B.setSelected(t1) end, BC2 .. "setSelected: expected 2 arguments (handle, selected), got 1", "UI-18 bad: setSelected(h)")
    raises(function() B.setSelected(rows[1], true) end, BC2 .. "setSelected: not a button handle", "UI-18 bad: setSelected(row, true)")
    local function tc(st) return function() return X.create{ id = "u18bt", text = "x", place = { screen = W, corner = "top-left" }, style = st } end end
    T.bad(tc({ minWidth = -1 }), ST .. "minWidth must be an integer from 0 to 1024, got -1", "UI-18 bad: minWidth = -1")
    T.bad(tc({ minWidth = 2000 }), ST .. "minWidth must be an integer from 0 to 1024, got 2000", "UI-18 bad: minWidth = 2000")
    T.bad(tc({ minWidth = 1.5 }), ST .. "minWidth must be an integer from 0 to 1024, got 1.5", "UI-18 bad: minWidth = 1.5")
    T.bad(tc({ align = "up" }), ST .. "unknown align 'up' (valid: left, center, right)", "UI-18 bad: align = 'up'")
    T.bad(function() PN.create{ id = "u18bp", place = { screen = W, corner = "top-left" }, style = { minWidth = 5 } } end, "nucleus.ui.panel: style key minWidth is available on text only", "UI-18 bad: minWidth on a panel")
    local tx1 = C.els["u18tx1"].handle
    T.bad(function() B.create{ id = "u18bb", label = "X", place = { panel = tx1 }, onClick = function() end } end, "panel 'u18tx1' sits in a row and holds only text and images, not a button", "UI-18 bad: a button in a row's panel")
    T.bad(function() RS.create{ id = "u18br", place = { panel = tx1 } } end, "holds only text and images, not a row", "UI-18 bad: a row in a row's panel")
    T.bad(function() PN.create{ id = "u18bp", place = { row = rows[1] }, layout = "horizontal" } end, PC .. "a panel inside a row must have layout = 'vertical'", "UI-18 bad: a horizontal panel in a row")
    T.bad(function() PN.create{ id = "u18bp", place = { list = L } } end, PC .. "a panel can't go inside a list (only a vertical one inside a row)", "UI-18 bad: a panel in a list")
    raises(function() PN.create{ id = "u18tx1", place = { row = rows[1], fill = 1 }, layout = "horizontal" } end, PC .. "a panel inside a row must have layout = 'vertical'", "UI-18 bad: re-create a row's panel horizontal")
    ok(C.els["u18tx1"].layout == "vertical", "UI-18 bad: the refused re-create kept it vertical")
    for i = 3, 8 do X.create{ id = "u18f" .. i, text = "f", place = { panel = tx1 } } end
    T.bad(function() X.create{ id = "u18f9", text = "f", place = { panel = tx1 } } end, "already has 8 children (at most 8)", "UI-18 bad: a 9th child in a row's panel")
    -- off the game thread: each new entry point raises
    local savedDeref = _G.Nucleus_Deref
    _G.Nucleus_Deref = function() error("Nucleus_Deref refused: called off the game thread") end
    raises(function() SC.focus(rows[1]) end, "nucleus.ui.focus called off the game thread", "UI-18 bad: focus off the thread")
    raises(function() B.setSelected(t1, true) end, "nucleus.ui.button.setSelected called off the game thread", "UI-18 bad: setSelected off the thread")
    raises(lc({ onFocus = onF }), "nucleus.ui.list.create called off the game thread", "UI-18 bad: list.create{ onFocus } off the thread")
    _G.Nucleus_Deref = savedDeref
    ok(FO.stats().faults == faults0 and C.inDispatch == 0, "UI-18: no fault", FO.stats().faults - faults0)
    SC.close(W)
end

-- ---------------------------------------------------------------- UI-18 review: more refusals, keys during a carry and a drag,
-- the selected look's other branches, the input mode for an action key
do
    local PN = require("nucleus.ui.panel")
    local TBm = require("nucleus.ui.textbox")
    local function akey(w, k)
        w.NavDir, w.NavAction, w.NavKey, w.NavHandled = INV_DIR, INV_ACT, k, false
        T.fireExact(NAV, w)
        w.NavKey = 0
        return w.NavHandled
    end
    local runs = 0
    local W = SC.open{ id = "U18c", actions = { x = function() runs = runs + 1 end, lb = function() runs = runs + 1 end } }
    local wk = T.screenOf("U18c")
    local PC, ST, LC = "nucleus.ui.panel.create: ", "nucleus.ui.text: ", "nucleus.ui.list.create: "
    -- side on a list that isn't on a window
    local mp = PN.create{ id = "u18cmp", place = { host = "menu", corner = "top-left" } }
    T.bad(function() LS.create{ id = "u18cml", place = { host = "menu", corner = "top-left" }, size = { 100, 100 }, side = mp } end,
        LC .. "side needs the list on a window (a screen host), got 'menu'", "UI-18 bad: side on a menu list")
    PN.remove(mp)
    -- align on a non-text, align not a string
    T.bad(function() PN.create{ id = "u18cbp", place = { screen = W, corner = "top-left" }, style = { align = "left" } } end,
        "nucleus.ui.panel: style key align is available on text only", "UI-18 bad: align on a panel")
    T.bad(function() X.create{ id = "u18cbt", text = "x", place = { screen = W, corner = "top-left" }, style = { align = 5 } } end,
        ST .. "unknown align 5 (valid: left, center, right)", "UI-18 bad: align = 5")
    -- a panel into a game-style row (the like flag set by hand: game rows need a game screen)
    local L = LS.create{ id = "u18cl", place = { screen = W, corner = "top-left" }, size = { 600, 300 }, reorderable = true }
    local rows = {}
    for i = 1, 3 do
        rows[i] = RS.create{ id = "u18cr" .. i, place = { list = L } }
        B.create{ id = "u18cb" .. i, label = "GO", place = { row = rows[i] }, onClick = T.rec("u18cb" .. i) }
    end
    C.els["u18cr1"].like = "Overlay_28"
    T.bad(function() PN.create{ id = "u18cbp", place = { row = rows[1] }, layout = "vertical" } end,
        PC .. "a panel can't go inside a game-style row", "UI-18 bad: a panel into a game-style row")
    C.els["u18cr1"].like = nil
    -- an existing top-level panel holding a button, and one holding 9 texts, re-created into a row
    local pb = PN.create{ id = "u18cpb", place = { screen = W, corner = "top-right" }, layout = "vertical" }
    B.create{ id = "u18cpbb", label = "X", place = { panel = pb }, onClick = function() end }
    raises(function() PN.create{ id = "u18cpb", place = { row = rows[2] }, layout = "vertical" } end,
        PC .. "panel 'u18cpb' holds a button; a panel inside a row holds only text and images", "UI-18 bad: a panel holding a button re-created into a row")
    ok(C.els["u18cpb"].panel == nil and C.els["u18cpb"].layout == "vertical", "UI-18 bad: it stays where it was")
    local p9 = PN.create{ id = "u18cp9", place = { screen = W, corner = "top-right" }, layout = "horizontal" }
    for i = 1, 9 do X.create{ id = "u18cp9t" .. i, text = "t", place = { panel = p9 } } end
    raises(function() PN.create{ id = "u18cp9", place = { row = rows[2] }, layout = "vertical" } end,
        PC .. "panel 'u18cp9' holds 9 children; a panel inside a row holds at most 8", "UI-18 bad: a panel holding 9 texts re-created into a row")
    ok(C.els["u18cp9"].panel == nil and C.els["u18cp9"].layout == "horizontal", "UI-18 bad: it stays where it was, horizontal")
    tick(); tick()
    -- an action key during a carry and during a drag: no action, the carry / drag goes on
    local RO = require("nucleus.ui.reorder")
    for _ = 1, 8 do if T.agree("u18cb2") then break end T.key(wk, D.down, INV_ACT) end
    T.key(wk, INV_DIR, A.accept)
    clock = clock + 450000
    T.roTick()
    ok(FO._carry() ~= nil, "UI-18 carry setup: a row is picked up")
    local r0 = runs
    akey(wk, 1)
    ok(runs == r0 and FO._carry() ~= nil, "UI-18 actions: X during a carry runs no action, the carry goes on")
    T.keyUp(wk, A.accept)
    ok(FO._carry() == nil, "UI-18 carry: dropped")
    local okD = T.dragStart("u18cr3")
    ok(okD and RO.dragging(), "UI-18 drag setup: a drag runs")
    akey(wk, 3)
    ok(runs == r0 and RO.dragging(), "UI-18 actions: LB during a drag runs no action, the drag goes on")
    T.dragCancel("u18cr3")
    -- the input mode: a letter typed into a clicked text box, and a key without an action, leave it unchanged
    local tb = TBm.create{ id = "u18cq", place = { screen = W, corner = "bottom-right" }, hint = "SEARCH" }
    tick()
    local tw = T.tagged("u18cq")
    FO._input("mouse")
    F.focus = tw.Box -- a click into the box: it types
    ok(akey(wk, 3) == false and FO._mode() == "mouse" and runs == r0, "UI-18 mode: typing q into a clicked text box leaves the mode (and runs nothing)", FO._mode())
    F.focus = T.btn("u18cb1")
    ok(akey(wk, 2) == false and FO._mode() == "mouse", "UI-18 mode: Y without an action leaves the mode", FO._mode())
    ok(akey(wk, 1) == true and FO._mode() == "keys" and runs == r0 + 1, "UI-18 mode: X with an action is the keys' input")
    TBm.remove(tb)
    -- the selected look: a plain button (hover colours, then its own), an icon-only game one (no padding)
    local pl = B.create{ id = "u18cpl", label = "TAB", place = { screen = W, corner = "bottom-left" }, style = { look = "plain" }, selected = true, onClick = function() end }
    local io = B.create{ id = "u18cio", place = { screen = W, corner = "bottom-left" }, icon = { icon = "gear" }, selected = true, onClick = function() end }
    tick()
    local plw, iow, ple = T.tagged("u18cpl"), T.tagged("u18cio"), C.els["u18cpl"]
    local h, s = ple.style.hover, ple.style
    ok(plw.colors and T.near(plw.colors[1], h.r) and T.near(plw.colors[2], h.g) and T.near(plw.colors[3], h.b) and T.near(plw.colors[4], h.a),
        "UI-18 selected plain: its normal colour is the hover colour")
    B.setSelected(pl, false)
    ok(T.near(plw.colors[1], s.r) and T.near(plw.colors[2], s.g) and T.near(plw.colors[3], s.b) and T.near(plw.colors[4], s.a),
        "UI-18 selected plain: setSelected(false) brings its own colour back")
    local m = iow.mats
    ok(m and m[1] == T.SEL and m[2] == T.SEL and m[7] == 0 and m[8] == 0 and m[9] == 0 and m[10] == 0 and m[11] == 0,
        "UI-18 selected icon-only game button: the selection material with no padding and no minimum height")
    SC.close(W)
end

-- ---------------------------------------------------------------- core story 55: fixed windows, tabs, key hints, popups
-- The I/O matrix on the fake engine: a fixed card (content grows, too big), tab bars (looks, keys, Typing, keys off,
-- focus vs select, a click, a hover), key-hint bars (glyphs per device, BACK replaces core's), the backdrop click
-- (dismiss, the card, no dismiss, commit first) and every bad shape. The in-game proof is the menu scenario's pieces.
do
    local TABS = require("nucleus.ui.tabs")
    local HI = require("nucleus.ui.hints")
    local TBm = require("nucleus.ui.textbox")
    FO._noChip = false
    local faults55 = FO.stats().faults
    T.TABCLASS = cls("/Game/Mods/Nucleus/WBP_NucleusTab.WBP_NucleusTab_C")
    for _, n in ipairs(theme.allGlyphNames) do -- story 49: the key glyphs too
        local p = "/Game/Mods/Nucleus/Glyphs/T_" .. n .. ".T_" .. n
        F.assets[p] = obj({ __asset = "T_" .. n, glyph = n }, p)
    end
    local function clearable(b)
        function b:ClearChildren() for _, c in ipairs(self.children) do c.parent = nil end self.children = {} end
        return b
    end
    function T.newTabW()
        local w = widget("WBP_NucleusTab_C", "/Engine/Transient.WBP_NucleusTab_C_" .. (F.addr + 0x100), 36)
        tagged(w)
        w.Btn = focusable(T.inner(0))
        w.Btn.owner = w
        w.Badge = T.inner(3)
        w.Plate = { SetPadding = function(p, m) p.pad = m end }
        w.Hovered = false
        function w:SetTabLook(...) self.look = { ... }; self.lookCalls = (self.lookCalls or 0) + 1 end
        function w:SetTabText(l, b) self.label, self.badge = l, b end
        function w:SetTabEnabled(e) self.enabled = e end
        function w:SetTabFont(f, s) self.font = { f, s } end
        return w
    end
    local WBL = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
    local base = WBL.Create
    WBL.Create = function(self, world, c, owner)
        if c == T.TABCLASS then return T.newTabW() end
        local w = base(self, world, c, owner)
        if w.__class == "WBP_NucleusPanel_C" then
            clearable(w.HBox)
            function w:GetWorld() return WORLD end
        elseif w.__class == "WBP_NucleusScreen_C" then
            w.HintBox = T.inner(1)
            w.HintBox.__alive = true
            w.HintLeft = clearable(newBox("HorizontalBox", w.__path .. ".WidgetTree.HintLeft", true))
            w.HintRight = clearable(newBox("HorizontalBox", w.__path .. ".WidgetTree.HintRight", true))
            function w.HintBox:GetDesiredSize() return vec(120 * (#w.HintLeft.children + #w.HintRight.children), 40) end
            w.HintRule = { SetColorAndOpacity = function(s, col) s.color = col end }
            w.Inner.ClearWidthOverride = function(s) s.w = nil end
        end
        return w
    end
    -- the look of a tab widget: plate shown, underline shown, the text colour
    function T.tabLook(id)
        local w = T.tagged(id)
        local l = w and w.look
        if not l then return nil end
        return { plate = l[4] > 0, line = l[8] > 0, text = { r = l[9], g = l[10], b = l[11], a = l[12] } }
    end
    function T.colorIs(c, k) return c ~= nil and T.near(c.r, k.r) and T.near(c.g, k.g) and T.near(c.b, k.b) and T.near(c.a, k.a) end
    local function akey(w, k)
        w.NavDir, w.NavAction, w.NavKey, w.NavHandled = INV_DIR, INV_ACT, k, false
        T.fireExact(NAV, w)
        w.NavKey = 0
        return w.NavHandled
    end
    local closed = {}
    local wt = SC.watch(function(_, info) if info.event == "closed" then closed[#closed + 1] = info.id .. ":" .. tostring(info.reason) end end)
    local events = {}

    -- fixed card: 1000 x 580 at 1280x720; the content grows 1 -> 20 lines; the card stays; one clip WARN
    T.vp = { w = 1280, h = 720, scale = 1 }
    local W = SC.open{ id = "S55", size = { w = 1000, h = 580 } }
    local sw = T.screenOf("S55")
    local pad = theme.window.padding
    ok(sw.Inner.w == 1000 - 2 * pad and sw.Inner.h == 580 - 2 * pad, "55 size: Inner is the outer size less the padding", tostring(sw.Inner.w) .. "x" .. tostring(sw.Inner.h))
    local before = sw.Inner.w .. "x" .. sw.Inner.h
    local clip0 = countLogs("reaches past the card's inner box")
    local grow = {}
    for i = 1, 20 do
        grow[i] = X.create{ id = "s55t" .. i, text = "line " .. i, place = { screen = W, corner = "top-left" } }
    end
    tick()
    ok(sw.Inner.w .. "x" .. sw.Inner.h == before and SC.stats().card.fixed == true, "55 size: the content grew to 20 lines, Inner kept its size", sw.Inner.w .. "x" .. sw.Inner.h)
    ok(countLogs("reaches past the card's inner box") == clip0 + 1 and countLogs("'s55t") >= 1, "55 size: the content past the inner box: one WARN naming an element", logs[#logs])
    X.create{ id = "s55t21", text = "line 21", place = { screen = W, corner = "top-left" } }
    tick()
    ok(countLogs("reaches past the card's inner box") == clip0 + 1, "55 size: one clip WARN per window open")
    for i = 1, 20 do X.remove(grow[i]) end
    X.remove(C.els["s55t21"].handle)
    SC.close(W)
    -- too big: clamped to the viewport less the margin, one WARN per window id
    local big0 = countLogs("is larger than the viewport allows; the card is clamped")
    local WB = SC.open{ id = "S55B", size = { w = 3840, h = 2160 } }
    local bw = T.screenOf("S55B")
    local m = theme.window.margin
    ok(bw.Inner.w == 1280 - 2 * m - 2 * pad and bw.Inner.h == 720 - 2 * m - 2 * pad, "55 size: 3840x2160 at 1280x720 clamps to the viewport less the margin",
        tostring(bw.Inner.w) .. "x" .. tostring(bw.Inner.h))
    ok(countLogs("is larger than the viewport allows; the card is clamped") == big0 + 1, "55 size: one clamp WARN")
    SC.close(WB)
    WB = SC.open{ id = "S55B", size = { w = 3840, h = 2160 } }
    ok(countLogs("is larger than the viewport allows; the card is clamped") == big0 + 1, "55 size: no second WARN for the same window id")
    SC.close(WB)
    -- pure: the fixed card's math and the overflowing element
    local iw, ih, cl, ow, oh = SC._fixed({ w = 1000, h = 580 }, 1280, 720, 24, 32, 48)
    ok(iw == 952 and ih == 484 and cl == false and ow == 1000 and oh == 580, "55 _fixed: a hint bar takes its height from Inner", iw .. "x" .. ih)
    iw, ih, cl = SC._fixed({ w = 1000, h = 580 }, nil, nil, 24, 32, 0)
    ok(iw == 952 and ih == 532 and cl == false, "55 _fixed: an unknown viewport doesn't clamp")
    local over = SC._overflowing({ { id = "a", corner = "top-left", w = 10, h = 100 }, { id = "b", corner = "top-left", w = 10, h = 100 } }, 16, 500, 150)
    ok(over and over.id == "b", "55 _overflowing: the element whose arrival overflows", over and over.id)

    -- bad shapes: nothing changes
    local SO = "nucleus.ui.screen.open: "
    local n0 = #SC._order()
    T.bad(function() SC.open{ id = "S55X", size = { w = 10 } } end, SO .. "size.w must be an integer from 320 to 3840, got 10", "55 bad size.w")
    T.bad(function() SC.open{ id = "S55X", size = { w = 1000 } } end, SO .. "size.h must be an integer from 240 to 2160, got nil", "55 bad size.h missing")
    T.bad(function() SC.open{ id = "S55X", size = { w = 1000.5, h = 500 } } end, SO .. "size.w must be an integer from 320 to 3840, got 1000.5", "55 bad size.w float")
    T.bad(function() SC.open{ id = "S55X", size = { w = 1000, h = 500, d = 1 } } end, SO .. "unknown key 'd' in size (valid: h, w)", "55 bad size key")
    T.bad(function() SC.open{ id = "S55X", size = "big" } end, SO .. "size must be a table", "55 bad size type")
    T.bad(function() SC.open{ id = "S55X", dismiss = "x" } end, SO .. "dismiss must be 'outside' or nil, got 'x'", "55 bad dismiss")
    T.bad(function() SC.open{ id = "S55X", dismiss = "outside", close = false } end, SO .. "dismiss = 'outside' needs close = true", "55 dismiss without close")
    T.bad(function() SC.open{ id = "S55X", nope = 1 } end, SO .. "unknown key 'nope' (valid: actions, close, dismiss, eyebrow, helpLine, id, over, returnTo, size, theme, title)", "55 unknown key lists size and dismiss")
    ok(#SC._order() == n0 and C.windows["S55X"] == nil, "55 bad shapes: no window opened")

    -- tabs: three, the middle disabled, in a window with a list row
    -- UI design system story 1: in polar-night (the tab underline is a Nucleus addition, alpha 0 in nightmare)
    T.TT = theme.themes["polar-night"].tabs
    local WT = SC.open{ id = "T55", theme = "polar-night" }
    local tw = T.screenOf("T55")
    local sel = {}
    local tabs = TABS.create{ id = "t55", place = { screen = WT, corner = "top-left" },
        tabs = { { id = "one", label = "ONE" }, { id = "two", label = "TWO", disabled = true }, { id = "three", label = "THREE", badge = "(2)" } },
        selected = "one", onSelect = function(id, how) sel[#sel + 1] = id .. ":" .. how end }
    local L = LS.create{ id = "t55l", place = { screen = WT, corner = "bottom-left" }, size = { 500, 200 } }
    local r1 = RS.create{ id = "t55r1", place = { list = L } }
    B.create{ id = "t55b1", label = "ROW", place = { row = r1 }, onClick = function() end }
    tick()
    local pw = T.tagged("t55")
    ok(pw and #pw.HBox.children == 3 and pw.HBox.children[1].tag == "nucleus:TestMod:#tab:t55:one", "55 tabs: three tab widgets in the bar's box, tagged",
        pw and #pw.HBox.children)
    local l1, l2, l3 = T.tabLook("#tab:t55:one"), T.tabLook("#tab:t55:two"), T.tabLook("#tab:t55:three")
    ok(l1 and l1.plate and T.colorIs(l1.text, T.TT.selected), "55 tabs: the selected tab has the plate and white text")
    ok(l2 and not l2.plate and not l2.line and T.colorIs(l2.text, theme.themes["polar-night"].dimmed) and T.tagged("#tab:t55:two").enabled == false, "55 tabs: the disabled tab is dim and disabled")
    ok(l3 and not l3.plate and not l3.line and T.colorIs(l3.text, T.TT.idle) and T.tagged("#tab:t55:three").badge == "(2)", "55 tabs: the idle tab is dim text, its badge set")
    ok(T.tagged("#tab:t55:one").Plate.pad and T.tagged("#tab:t55:one").Plate.pad.Left == T.TT.padX and T.tagged("#tab:t55:three").Slot.Padding.Left == T.TT.gap
        and T.tagged("#tab:t55:one").Slot.Padding.Left == 0, "55 tabs: the plate padding and the gap between tabs")
    ok(T.tagged("#tab:t55:three").Badge.vis == C.VIS.HitTestInvisible and T.tagged("#tab:t55:one").Badge.vis == C.VIS.Collapsed, "55 tabs: an empty badge is collapsed")
    local lines = FO.lines(C.windowHost("T55"), "#close:T55")
    ok(ids(lines[1]) == "#tab:t55:one|#tab:t55:three", "55 tabs: one focus line of the enabled tabs", ids(lines[1]))
    -- keys from a list row: E E Q -> three, one (wrap), three
    SC.focus(C.els["t55b1"].handle)
    ok(T.agree("t55b1"), "55 tabs: focus on the list row")
    akey(tw, 4); akey(tw, 4); akey(tw, 3)
    ok(table.concat(sel, ",") == "three:keys,one:keys,three:keys" and TABS.selected(tabs) == "three", "55 TABKEY: E E Q from a list row selects 3, 1 (wrap), 3; the disabled tab skipped",
        table.concat(sel, ","))
    ok(T.agree("t55b1"), "55 TABKEY: focus stays on the row")
    local lk = T.tabLook("#tab:t55:three")
    ok(lk.plate and T.colorIs(lk.text, T.TT.selected) and not T.tabLook("#tab:t55:one").plate, "55 TABKEY: the plate moved to the selected tab")
    -- nothing of the window holds focus: the keys still switch
    F.focus = nil
    ok(akey(tw, 4) == true and TABS.selected(tabs) == "one", "55 TABKEY: with no focus in the window E still switches", TABS.selected(tabs))
    -- typing: Q / RB go to the box
    local tb = TBm.create{ id = "t55tb", place = { screen = WT, corner = "top-right" } }
    tick()
    local tbw = T.tagged("t55tb")
    F.focus = tbw.Box
    local n1 = #sel
    ok(akey(tw, 3) == false and akey(tw, 4) == false and #sel == n1, "55 TABTYPE: a typing text box keeps Q and RB (no switch)")
    TBm.remove(tb)
    -- keys off
    TABS.setKeys(tabs, false)
    SC.focus(C.els["t55b1"].handle)
    ok(akey(tw, 4) == false and #sel == n1, "55 TABOFF: setKeys(false), RB: no switch")
    TABS.setKeys(tabs, true)
    -- focus vs select: Up to the tabs, Right: the underline moves, the selection stays until A
    TABS.select(tabs, "one")
    ok(#sel == n1, "55 tabs: select() runs no onSelect")
    SC.focus(C.els["t55b1"].handle)
    T.key(tw, D.up, INV_ACT)
    ok(T.agree("#tab:t55:one") and T.tabLook("#tab:t55:one").line and T.tabLook("#tab:t55:one").plate, "55 TABFOCUS: Up reaches the tabs; the selected focused tab shows plate and underline")
    T.key(tw, D.right, INV_ACT)
    local f3 = T.tabLook("#tab:t55:three")
    ok(T.agree("#tab:t55:three") and f3.line and not f3.plate and T.colorIs(f3.text, T.TT.hot) and TABS.selected(tabs) == "one" and #sel == n1,
        "55 TABFOCUS: Right moves the underline to tab 3 (tab 2 skipped); the selection stays")
    ok(not T.tabLook("#tab:t55:one").line, "55 TABFOCUS: the underline left tab 1")
    ok(T.key(tw, D.right, INV_ACT) and T.agree("#tab:t55:three"), "55 TABFOCUS: Right at the end: no wrap")
    ok(T.key(tw, INV_DIR, A.accept) == true and TABS.selected(tabs) == "three" and sel[#sel] == "three:keys", "55 TABFOCUS: A selects the focused tab (how keys)", sel[#sel])
    -- LB/RB with focus on the bar: focus follows the selection
    akey(tw, 3)
    ok(TABS.selected(tabs) == "one" and T.agree("#tab:t55:one"), "55 TABKEY: focus on the bar follows the selection")
    -- a click (how "click") and a hover
    T.fire("Nucleus_OnTabClicked", T.tagged("#tab:t55:three"))
    ok(TABS.selected(tabs) == "three" and sel[#sel] == "three:click" and T.agree("#tab:t55:three"), "55 tabs: a click selects (how click) and moves focus", sel[#sel])
    local tw1 = T.tagged("#tab:t55:one")
    tw1.Hovered = true
    fireHook("Nucleus_OnTabHover", tw1)
    ok(T.tabLook("#tab:t55:one").line, "55 tabs: a hover draws the underline")
    tw1.Hovered = false
    fireHook("Nucleus_OnTabHover", tw1)
    ok(not T.tabLook("#tab:t55:one").line, "55 tabs: unhovered, no underline")
    local tw2 = T.tagged("#tab:t55:two")
    tw2.Hovered = true
    fireHook("Nucleus_OnTabHover", tw2)
    ok(not T.tabLook("#tab:t55:two").line, "55 tabs: a disabled tab has no hover look")
    local nc = #sel
    T.fire("Nucleus_OnTabClicked", tw2)
    ok(#sel == nc and TABS.selected(tabs) == "three", "55 tabs: a click on a disabled tab does nothing")
    -- setBadge, setDisabled
    TABS.setBadge(tabs, "one", "(5)")
    ok(T.tagged("#tab:t55:one").badge == "(5)", "55 tabs: setBadge")
    TABS.setBadge(tabs, "one", nil)
    ok(T.tagged("#tab:t55:one").badge == "" and T.tagged("#tab:t55:one").Badge.vis == C.VIS.Collapsed, "55 tabs: setBadge(nil) clears it")
    raises(function() TABS.setDisabled(tabs, "three", true) end, "nucleus.ui.tabs.setDisabled: tab 'three' is selected", "55 tabs: disabling the selected tab raises")
    TABS.setDisabled(tabs, "two", false)
    ok(ids(FO.lines(C.windowHost("T55"), "#close:T55")[1]) == "#tab:t55:one|#tab:t55:two|#tab:t55:three", "55 tabs: setDisabled(false) puts it back in the line")
    TABS.setDisabled(tabs, "two", true)
    -- the bad shapes: nothing made
    local TC = "nucleus.ui.tabs.create: "
    local function tcr(o) return function() o.id = o.id or "t55x"; o.place = o.place or { screen = WT, corner = "top-right" }
        o.onSelect = o.onSelect or function() end; return TABS.create(o) end end
    local nine = {}
    for i = 1, 9 do nine[i] = { id = "k" .. i, label = "K" } end
    T.bad(tcr{ tabs = nine, selected = "k1" }, TC .. "tabs has 9 entries, 1 to 8 allowed", "55 tabs bad: 9 tabs")
    T.bad(tcr{ tabs = {}, selected = "k1" }, TC .. "tabs has 0 entries, 1 to 8 allowed", "55 tabs bad: none")
    T.bad(tcr{ tabs = { { id = "a", label = "A" }, { id = "a", label = "B" } }, selected = "a" }, TC .. "tabs[2].id 'a' is used twice", "55 tabs bad: duplicate id")
    T.bad(tcr{ tabs = { { id = "a", label = "A" }, { id = "b", label = "B", disabled = true } }, selected = "b" }, TC .. "selected 'b' is disabled", "55 tabs bad: selected disabled")
    T.bad(tcr{ tabs = { { id = "a", label = "A" } }, selected = "z" }, TC .. "selected 'z' is not one of the tabs", "55 tabs bad: selected unknown")
    T.bad(tcr{ tabs = { { id = "a b", label = "A" } }, selected = "a b" }, TC .. "tabs[1].id must be a string of 1 to 32", "55 tabs bad: id chars")
    T.bad(tcr{ tabs = { { id = "a", label = "" } }, selected = "a" }, TC .. "tabs[1].label is 0 bytes, 1 to 32 allowed", "55 tabs bad: empty label")
    T.bad(tcr{ tabs = { { id = "a", label = "A", badge = "123456789" } }, selected = "a" }, TC .. "tabs[1].badge is 9 bytes, 0 to 8 allowed", "55 tabs bad: long badge")
    T.bad(tcr{ tabs = { { id = "a", label = "A", icon = 1 } }, selected = "a" }, TC .. "unknown key 'icon' in tabs[1] (valid: badge, disabled, id, label)", "55 tabs bad: tab key")
    T.bad(tcr{ tabs = { { id = "a", label = "A" } }, selected = "a", keys = 1 }, TC .. "keys must be a boolean or nil", "55 tabs bad: keys type")
    T.bad(function() return TABS.create{ id = "t55x", tabs = { { id = "a", label = "A" } }, selected = "a", onSelect = 5 } end, TC .. "onSelect must be a function", "55 tabs bad: onSelect")
    T.bad(function() return TABS.create{ id = "t55x", tab = {} } end, TC .. "unknown key 'tab' (valid: id, keys, onReset, onSelect, place, selected, tabs)", "55 tabs bad: unknown key")
    T.bad(tcr{ tabs = { { id = "a", label = "A" } }, selected = "a" }, TC .. "window 'T55' already has a keyed tab bar 't55'", "55 tabs bad: a second keyed bar")
    T.bad(tcr{ tabs = { { id = "a", label = "A" } }, selected = "a", place = { list = L } }, TC .. "a tab bar goes on a host or in a panel, not in a list", "55 tabs bad: in a list")
    local WA = SC.open{ id = "T55A", actions = { lb = function() end } }
    T.bad(tcr{ tabs = { { id = "a", label = "A" } }, selected = "a", place = { screen = WA, corner = "top-left" } }, TC .. "keys = true needs a window without actions.lb and actions.rb", "55 tabs bad: keys with actions.lb")
    local kb = TABS.create{ id = "t55k", place = { screen = WA, corner = "top-left" }, tabs = { { id = "a", label = "A" } }, selected = "a", keys = false, onSelect = function() end }
    ok(kb ~= nil, "55 tabs: keys = false is fine with actions.lb")
    SC.close(WA)
    raises(function() SC.open{ id = "T55", actions = { rb = function() end } } end, SO .. "actions.lb and actions.rb can't be used while window 'T55' has a keyed tab bar 't55'", "55 open: actions.rb refused with a keyed bar")
    X._setVisible(C.els["t55"], false)
    ok(TABS.keyed(C.windowHost("T55")) == nil, "55 tabs: a hidden bar takes no keys")
    raises(function() SC.open{ id = "T55", actions = { lb = function() end } } end, SO .. "actions.lb and actions.rb can't be used while window 'T55' has a keyed tab bar 't55'", "55 open: actions.lb refused with a hidden keyed bar too")
    X._setVisible(C.els["t55"], true)
    ok(pcall(TABS.setBadge, tabs, "one"), "55 tabs: setBadge(h, id) [2 arguments] is accepted")
    raises(function() TABS.setBadge(tabs, "one", nil, 1) end, "nucleus.ui.tabs.setBadge: expected 2 or 3 arguments (handle, id, text or nil), got 4", "55 tabs: setBadge with 4 arguments")
    raises(function() TABS.select(tabs, "two") end, "nucleus.ui.tabs.select: tab 'two' is disabled", "55 tabs: select of a disabled tab raises")
    raises(function() TABS.select(tabs, "zzz") end, "nucleus.ui.tabs.select: 'zzz' is not a tab of tab bar 't55'", "55 tabs: select of an unknown tab raises")
    raises(function() TABS.selected({}) end, "nucleus.ui.tabs.selected: not a tab bar handle", "55 tabs: a bad handle raises")
    -- pure step
    local tl = { { id = "a" }, { id = "b", disabled = true }, { id = "c" } }
    ok(TABS._step(tl, "a", 1) == "c" and TABS._step(tl, "c", 1) == "a" and TABS._step(tl, "a", -1) == "c" and TABS._step(tl, "x", 1) == "a",
        "55 _step: next / previous with wrap, the disabled one skipped, an unknown current gives the first")
    ok(TABS._step({ { id = "a" }, { id = "b", disabled = true } }, "a", 1) == "a" and TABS._step({ { id = "a", disabled = true } }, "a", 1) == nil,
        "55 _step: the only enabled tab stays; none enabled gives nil")

    -- key hints: A SELECT, LB/RB TABS (two glyphs), B BACK at the right; core's BACK hidden
    local hb = HI.create{ id = "h55", place = { screen = WT }, items = { { key = "a", label = "SELECT" }, { key = "lbrb", label = "TABS" } } }
    tick()
    ok(tw.HintBox.vis == C.VIS.SelfHitTestInvisible and tw.HintBox.ho == theme.hints.height, "55 hints: the bar shows, 40 high")
    ok(#tw.HintLeft.children == 3 and #tw.HintRight.children == 1, "55 hints: three hint widgets left (a, lb, rb), BACK right", #tw.HintLeft.children .. "/" .. #tw.HintRight.children)
    local function glyphs()
        local out = {}
        for _, side in ipairs({ tw.HintLeft, tw.HintRight }) do
            for _, c in ipairs(side.children) do out[#out + 1] = c.icon and c.icon[1] and c.icon[1].glyph or "?" end
        end
        return table.concat(out, ",")
    end
    ok(glyphs() == "keyboard_enter,keyboard_q,keyboard_e,keyboard_escape", "55 HINTDEV keyboard: Kenney keyboard glyphs", glyphs())
    ok(tw.HintLeft.children[1].label == "SELECT" and tw.HintLeft.children[2].label == "" and tw.HintLeft.children[3].label == "TABS" and tw.HintRight.children[1].label == "BACK",
        "55 hints: labels (lbrb's first glyph has none)")
    ok(tw.HintLeft.children[1].vis == C.VIS.HitTestInvisible and tw.HintRight.children[1].vis ~= C.VIS.HitTestInvisible, "55 hints: an item without onClick isn't clickable; BACK is")
    ok(C.els["#close:T55"].visible == false, "55 hints: core's own BACK is hidden while the bar shows B BACK")
    SC.debugDevice("gamepad")
    ok(glyphs() == "xbox_button_a,xbox_lb,xbox_rb,xbox_button_b" and SC.device() == "gamepad", "55 HINTDEV gamepad: the override swaps to Xbox glyphs at once", glyphs())
    SC.debugDevice(nil)
    ok(glyphs() == "keyboard_enter,keyboard_q,keyboard_e,keyboard_escape" and SC.device() == "keyboard", "55 HINTDEV: nil swaps back to keyboard", glyphs())
    ok(SC.debugDevice("gamepad") == "gamepad" and SC.debugDevice(nil) == "keyboard", "55 debug.device returns the device now")
    -- UI design system story 28: a hint bar built with its label font uncached keeps the plain colours and sets fontMiss; the
    -- UI tick loads the font and builds it again with the label look; a build that finds the font cached clears the flag
    do
        local hf = theme.themes["polar-night"].hints.font.font
        local fs = require("nucleus.ui.assets").SPEC["font:" .. hf]
        local fpath = fs.pkg .. "." .. fs.name
        local fo = F.objects[fpath]
        local function labels() local n = 0 for _, c in ipairs(tw.HintLeft.children) do if c.labelLook then n = n + 1 end end return n end
        ok(labels() >= 1, "story 28 hints: with the font cached the labels have the label look", labels())
        fo.__alive, F.missing[fpath] = false, true
        HI.create{ id = "h55", place = { screen = WT }, items = { { key = "a", label = "SELECT" }, { key = "lbrb", label = "TABS" } } }
        ok(labels() == 0 and tw.HintLeft.children[1].content ~= nil, "story 28 hints: font uncached: the plain content colours, no label look", labels())
        fo.__alive, F.missing[fpath] = true, nil
        tick()
        ok(labels() >= 1, "story 28 hints: the next UI tick draws the label look", labels())
        local n = labels()
        HI.create{ id = "h55", place = { screen = WT }, items = { { key = "a", label = "SELECT" }, { key = "lbrb", label = "TABS" } } }
        ok(labels() == n and HI._fontMissOf("h55") == false, "story 28 hints: a build that finds the font cached leaves no fontMiss", tostring(HI._fontMissOf("h55")))
    end
    -- the real read (no override): CommonInput's current input type; the UI tick and a navigation key read it again
    FO._resetGamepadInput()
    F.ciSub.type, F.ciSub.throw, F.ciFail = 1, nil, nil
    tick()
    ok(SC.device() == "gamepad" and glyphs() == "xbox_button_a,xbox_lb,xbox_rb,xbox_button_b", "55 device: input type 1 (Gamepad), a UI tick: Xbox glyphs", glyphs())
    F.ciSub.type = 0
    T.key(tw, D.down, INV_ACT)
    ok(SC.device() == "keyboard" and glyphs() == "keyboard_enter,keyboard_q,keyboard_e,keyboard_escape", "55 device: input type 0, a navigation key: keyboard glyphs again", glyphs())

    -- Core story 58: Steam's glyphs for the connected pad. Fakes: <Core>_PadFamily (T.pg.family, or nil + T.pg.why),
    -- <Core>_PadGlyph (a staged path per family and key, or nil + T.pg.fail[key]) and the engine's import (a texture
    -- named steam_<family>_<key>; T.pg.noImport[key]: nil).
    do
        local FT = require("nucleus.ui.filetex")
        T.pg = { family = "xbox", why = "no controller", fail = {}, noImport = {}, fam = 0, glyph = 0, keys = {} }
        _G.Nucleus_PadFamily = function()
            T.pg.fam = T.pg.fam + 1
            if T.pg.family then return T.pg.family end
            return nil, T.pg.why
        end
        _G.Nucleus_PadGlyph = function(key)
            T.pg.glyph = T.pg.glyph + 1
            T.pg.keys[#T.pg.keys + 1] = key
            if C.inDispatch > 0 then error("PadGlyph inside a hook") end
            if T.pg.fail[key] then return nil, T.pg.fail[key] end
            local f = T.pg.glyphFamily or T.pg.family or "xbox"
            return true, "C:\\ue4ss\\NucleusData\\images\\" .. f .. "_" .. key .. ".png", 128, 128, f
        end
        local imports = 0
        obj({ ImportFileAsTexture2D = function(_, world, path)
            imports = imports + 1
            local f, k = path:match("\\(%w+)_(%w+)%.png$")
            if T.pg.noImport[k] then return nil end
            return obj({ __asset = "steam", glyph = "steam_" .. f .. "_" .. k }, "/Engine/Transient.Steam_" .. f .. "_" .. k .. "_" .. imports)
        end }, "/Script/Engine.Default__KismetRenderingLibrary")
        local function pads() local n = 0 for _, e in ipairs(FT.list()) do if e.key:find("^pad|") then n = n + 1 end end return n end
        local function fresh() FO._resetFamily() HI._padReset() end

        -- the override "gamepad:<family>": both values; Steam's glyphs for every hint (lbrb: lb and rb), BACK's b too
        fresh()
        local d, fm = SC.debugDevice("gamepad:xbox")
        ok(d == "gamepad" and fm == "xbox", "58 debug.device('gamepad:xbox') returns gamepad, xbox", tostring(d) .. "/" .. tostring(fm))
        local d2, f2 = SC.device()
        ok(d2 == "gamepad" and f2 == "xbox", "58 device(): 'gamepad', 'xbox' (the family is the second value)", tostring(f2))
        ok(glyphs() == "steam_xbox_a,steam_xbox_lb,steam_xbox_rb,steam_xbox_b", "58 HINTSTEAM: Steam's glyphs at once (outside a hook)", glyphs())
        ok(T.pg.fam == 0, "58 the override names the family: PadFamily isn't asked", T.pg.fam)
        ok(table.concat(T.pg.keys, ",") == "a,lb,rb,b", "58 PadGlyph asked once per key (lbrb: lb and rb)", table.concat(T.pg.keys, ","))
        local shown, dev = HI._shown("h55")
        ok(dev == "gamepad" and shown[1] == "steam:xbox:a", "58 _shown names Steam's glyph", shown[1])
        ok(pads() == 4, "58 one pad texture entry per staged path", pads())
        -- the same family again: no new native call
        local g0 = T.pg.glyph
        tick()
        ok(T.pg.glyph == g0 and glyphs() == "steam_xbox_a,steam_xbox_lb,steam_xbox_rb,steam_xbox_b", "58 a tick with the same family asks nothing", T.pg.glyph - g0)
        -- a path problem for one key: Kenney's glyph for that key only
        T.pg.glyphFamily = "playstation" -- what Steam's paths would name for the overridden family
        T.pg.fail.rb = "outside its folder"
        SC.debugDevice("gamepad:playstation")
        ok(glyphs() == "steam_playstation_a,steam_playstation_lb,xbox_rb,steam_playstation_b", "58 bad path: Kenney for that key, Steam for the others", glyphs())
        T.pg.fail.rb = nil
        -- an import the engine can't decode: Kenney for that key
        T.pg.glyphFamily = "switch"
        T.pg.noImport.a = true
        SC.debugDevice("gamepad:switch")
        ok(glyphs() == "xbox_button_a,steam_switch_lb,steam_switch_rb,steam_switch_b", "58 import failure: Kenney for that key", glyphs())
        T.pg.noImport.a = nil
        -- Steam unavailable for every key: Kenney's Xbox glyphs
        for _, k in ipairs({ "a", "b", "lb", "rb" }) do T.pg.fail[k] = "steam input unavailable: Init returned false" end
        SC.debugDevice("gamepad:generic")
        ok(glyphs() == "xbox_button_a,xbox_lb,xbox_rb,xbox_button_b", "58 no Steam API: Kenney's Xbox glyphs", glyphs())
        T.pg.fail = {}
        T.pg.glyphFamily = nil
        -- plain "gamepad": no family, Kenney; keyboard: Kenney keyboard and every pad texture released
        SC.debugDevice("gamepad:xbox")
        SC.debugDevice("gamepad")
        local d3, f3 = SC.device()
        ok(d3 == "gamepad" and f3 == nil and glyphs() == "xbox_button_a,xbox_lb,xbox_rb,xbox_button_b", "58 debug.device('gamepad'): no family, Kenney's Xbox glyphs", glyphs())
        ok(pads() == 0, "58 Kenney again: the pad textures are released", pads())
        SC.debugDevice("gamepad:xbox")
        SC.debugDevice("keyboard")
        ok(glyphs() == "keyboard_enter,keyboard_q,keyboard_e,keyboard_escape" and select(2, SC.device()) == nil and pads() == 0,
            "58 keyboard: Kenney keyboard glyphs, no family, no pad texture", glyphs())
        raises(function() SC.debugDevice("gamepad:zz") end, "nucleus.ui.debug.device: device must be nil, 'gamepad' or 'keyboard', got 'gamepad:zz' (or 'gamepad:<family>', family one of generic, playstation, steam, steamdeck, switch, xbox)",
            "58 debug.device: an unknown family raises")
        raises(function() SC.debugDevice("gamepad:") end, "device must be nil, 'gamepad' or 'keyboard', got 'gamepad:'", "58 debug.device: an empty family raises")
        SC.debugDevice(nil)

        -- the real read: CommonInput says gamepad, PadFamily names the family (the UI tick asks, outside hooks)
        fresh()
        T.pg.keys, T.pg.fam = {}, 0
        T.pg.family = "xbox"
        F.ciSub.type = 1
        tick()
        local d4, f4 = SC.device()
        ok(d4 == "gamepad" and f4 == "xbox" and glyphs() == "steam_xbox_a,steam_xbox_lb,steam_xbox_rb,steam_xbox_b", "58 Xbox pad (Steam Input on): 'gamepad', 'xbox'; Steam's glyphs", glyphs())
        ok(T.pg.fam >= 1, "58 PadFamily asked while the gamepad is current", T.pg.fam)
        -- pad swap: within the next tick (well inside 1 s) the family and glyphs change
        T.pg.family = "playstation"
        FO._resetFamily() -- the 250 ms throttle passed
        tick()
        ok(select(2, SC.device()) == "playstation" and glyphs() == "steam_playstation_a,steam_playstation_lb,steam_playstation_rb,steam_playstation_b",
            "58 pad swap: Xbox unplugged, DualSense plugged: family and glyphs change on the tick", glyphs())
        -- no pad (or Steam's default settings for an Xbox pad): no family, Kenney's Xbox glyphs
        T.pg.family = nil
        FO._resetFamily()
        tick()
        local d5, f5 = SC.device()
        ok(d5 == "gamepad" and f5 == nil and glyphs() == "xbox_button_a,xbox_lb,xbox_rb,xbox_button_b", "58 no controller: 'gamepad', nil; Kenney's Xbox glyphs", glyphs())
        -- throttled: within 250 ms PadFamily isn't asked again
        local fc = T.pg.fam
        SC.device(); SC.device(); SC.device()
        ok(T.pg.fam - fc <= 1, "58 PadFamily is asked at most once per 250 ms", T.pg.fam - fc)
        -- inside a hook: never PadFamily or PadGlyph; the last answer stands
        FO._resetFamily()
        HI._padReset()
        T.pg.family = "steamdeck"
        local fc2, gc2 = T.pg.fam, T.pg.glyph
        C.inDispatch = C.inDispatch + 1
        local okH, hd, hf = pcall(SC.device)
        local sg = HI._steamGlyph("a", "steamdeck")
        C.inDispatch = C.inDispatch - 1
        ok(okH and hd == "gamepad" and hf == nil and T.pg.fam == fc2, "58 inside a hook: device() doesn't ask Steam (the last family)", T.pg.fam - fc2)
        ok(sg == false and T.pg.glyph == gc2, "58 inside a hook: no PadGlyph call, the glyph is pending", tostring(sg))
        tick()
        ok(select(2, SC.device()) == "steamdeck" and glyphs() == "steam_steamdeck_a,steam_steamdeck_lb,steam_steamdeck_rb,steam_steamdeck_b",
            "58 the next tick (outside hooks) asks and swaps", glyphs())
        -- the keyboard never asks Steam
        F.ciSub.type = 0
        FO._resetFamily()
        local fc3 = T.pg.fam
        T.key(tw, D.down, INV_ACT)
        tick()
        ok(SC.device() == "keyboard" and T.pg.fam == fc3 and glyphs() == "keyboard_enter,keyboard_q,keyboard_e,keyboard_escape",
            "58 keyboard: PadFamily never asked, Kenney keyboard glyphs", T.pg.fam - fc3)
        -- a native that raises or is missing: no family, Kenney
        F.ciSub.type = 1
        FO._resetFamily()
        _G.Nucleus_PadFamily = function() error("Nucleus_PadFamily refused: called off the game thread") end
        local d6, f6 = SC.device()
        ok(d6 == "gamepad" and f6 == nil, "58 PadFamily raising: 'gamepad', nil", tostring(f6))
        FO._resetFamily()
        _G.Nucleus_PadFamily = nil
        local d7, f7 = SC.device()
        ok(d7 == "gamepad" and f7 == nil, "58 PadFamily missing: 'gamepad', nil", tostring(f7))
        HI._padReset()
        _G.Nucleus_PadGlyph = nil
        ok(HI._steamGlyph("a", "xbox") == nil and HI._padAnswers().a == "Nucleus's native part has no pad glyphs", "58 PadGlyph missing: Kenney", HI._padAnswers().a)
        F.ciSub.type = 0
        FO._resetFamily()
        HI._padReset()
        T.key(tw, D.down, INV_ACT)
        ok(glyphs() == "keyboard_enter,keyboard_q,keyboard_e,keyboard_escape" and pads() == 0, "58 back to the keyboard: no pad texture left", pads())
        ok(HI._padKey("lbrb", 1) == "lb" and HI._padKey("lbrb", 2) == "rb" and HI._padKey("dpad", 1) == "dpad", "58 _padKey: lbrb is lb then rb")
    end
    -- set: a clickable X
    local xs = 0
    HI.set(hb, { { key = "x", label = "DETAILS", onClick = function() xs = xs + 1 end } })
    ok(#tw.HintLeft.children == 1 and tw.HintLeft.children[1].vis ~= C.VIS.HitTestInvisible, "55 hints: set() rebuilds; an onClick item is clickable")
    T.fire("Nucleus_OnClicked", tw.HintLeft.children[1])
    ok(xs == 1, "55 hints: a click on an item runs its onClick")
    -- UI design system story 19: a disabled item is dimmed and not clickable; its onClick never runs
    local ds = 0
    HI.set(hb, { { key = "y", label = "RESET ROW", onClick = function() ds = ds + 1 end, disabled = true },
                 { key = "x", label = "RESET TAB", onClick = function() ds = ds + 1 end, disabled = false } })
    local dw, ew = tw.HintLeft.children[1], tw.HintLeft.children[2]
    ok(dw.vis == C.VIS.HitTestInvisible and ew.vis ~= C.VIS.HitTestInvisible, "19 hints: a disabled item is hit-test invisible, an enabled one is not")
    local function inkOf(x) local l = x.labelLook or x.content; local o = x.labelLook and 3 or 1; return l and l[o], l and l[o + 1], l and l[o + 2] end
    local dr, dg, db = inkOf(dw)
    local dim = C.themeOfWindow(C.windows["T55"]).hints.disabledInk
    local er = inkOf(ew)
    ok(dr == dim.r and dg == dim.g and db == dim.b and er ~= dim.r, "19 hints: a disabled item's label is in the theme's disabledInk, an enabled one's is not", dr)
    T.fire("Nucleus_OnClicked", dw)
    ok(ds == 0, "19 hints: a click on a disabled item runs nothing")
    T.fire("Nucleus_OnClicked", ew)
    ok(ds == 1, "19 hints: disabled = false stays clickable")
    HI.set(hb, { { key = "y", label = "RESET ROW", onClick = function() ds = ds + 1 end, disabled = true } })
    HI.set(hb, { { key = "y", label = "RESET ROW", onClick = function() ds = ds + 1 end } })
    T.fire("Nucleus_OnClicked", tw.HintLeft.children[1])
    ok(ds == 2, "19 hints: set again without disabled makes it clickable")
    -- bad shapes
    local HC = "nucleus.ui.hints.create: "
    raises(function() HI.create{ id = "h55x", items = {} } end, HC .. "hints need a window", "55 hints bad: no place")
    raises(function() HI.create{ id = "h55x", place = { host = "menu", corner = "top-left" }, items = {} } end, HC .. "hints need a window", "55 hints bad: outside a window")
    raises(function() HI.create{ id = "h55x", place = { screen = WT, corner = "top-left" }, items = {} } end, HC .. "hints need a window", "55 hints bad: a corner with the window")
    raises(function() HI.create{ id = "h55", place = { screen = WT }, items = { { key = "z", label = "Z" } } } end, HC .. "items[1].key must be one of a, dpad, kb, lb, lbrb, rb, x, y, got 'z'", "55 hints bad: key z")
    raises(function() HI.create{ id = "h55x", place = { screen = WT }, items = {} } end, HC .. "window 'T55' already has hint bar 'h55' (one per window)", "55 hints bad: a second bar")
    raises(function() HI.create{ id = "h55", place = { screen = WT }, items = { { key = "a", label = "" } } } end, HC .. "items[1].label is 0 bytes, 1 to 32 allowed", "55 hints bad: empty label")
    raises(function() HI.create{ id = "h55", place = { screen = WT }, items = { { key = "a", label = "A", on = 1 } } } end, HC .. "unknown key 'on' in items[1] (valid: disabled, kb, key, label, onClick)", "55 hints bad: item key")
    raises(function() HI.create{ id = "h55", place = { screen = WT }, item = {} } end, HC .. "unknown key 'item' (valid: back, helpLine, id, items, place)", "55 hints bad: unknown key")
    raises(function() HI.create{ id = "h55", place = { screen = WT }, items = { { key = "a", label = "A", disabled = 1 } } } end, HC .. "items[1].disabled must be a boolean or nil, got 1", "19 hints bad: disabled a number")
    raises(function() HI.create{ id = "h55", place = { screen = WT }, items = { { key = "a", label = "A", disabled = "yes" } } } end, HC .. "items[1].disabled must be a boolean or nil, got 'yes'", "19 hints bad: disabled a string")
    raises(function() HI.set(hb, { { key = "a", label = "A", disabled = {} } }) end, "nucleus.ui.hints.set: items[1].disabled must be a boolean or nil, got table", "19 hints bad: set with disabled a table")
    local nine2 = {}
    for i = 1, 9 do nine2[i] = { key = "a", label = "A" } end
    raises(function() HI.create{ id = "h55", place = { screen = WT }, items = nine2 } end, HC .. "items has 9 entries, at most 8", "55 hints bad: 9 items")
    local WN = SC.open{ id = "T55N", close = false }
    raises(function() HI.create{ id = "h55n", place = { screen = WN }, items = {} } end, HC .. "back needs a window opened with close = true", "55 hints bad: back without close")
    local hn = HI.create{ id = "h55n", place = { screen = WN }, items = {}, back = false }
    ok(hn ~= nil, "55 hints: back = false on a close = false window")
    HI.remove(hn)
    SC.close(WN)
    -- BACK hint: closes with reason close
    HI.set(hb, { { key = "a", label = "SELECT" } })
    local backW = tw.HintRight.children[1]
    T.fire("Nucleus_OnClicked", backW)
    ok(closed[#closed] == "T55:close" and not SC.isOpen(WT), "55 HINTBACK: a click on B BACK closes the window, reason close", closed[#closed])
    -- reopen: the bar is built again into the new widget
    WT = SC.open{ id = "T55", theme = "polar-night" }
    tw = T.screenOf("T55")
    ok(#tw.HintLeft.children == 1 and #tw.HintRight.children == 1 and C.els["#close:T55"].visible == false, "55 hints: a reopened window gets its bar again")
    HI.remove(hb)
    ok(tw.HintBox.vis == C.VIS.Collapsed and C.els["#close:T55"].visible == true, "55 hints: removed, core's BACK is back")
    TABS.remove(tabs)
    ok(C.els["#tab:t55:one"] == nil, "55 tabs: remove drops the tabs")
    ok(pcall(TABS.remove, tabs) and pcall(HI.remove, hb), "55 remove: a second remove of a removed handle is fine")
    raises(function() TABS.remove(tabs, 1) end, "nucleus.ui.tabs.remove: expected 1 arguments (handle), got 2", "55 tabs: remove of a removed handle still checks its arguments")
    raises(function() HI.remove(hb, 1) end, "nucleus.ui.hints.remove: expected 1 argument (handle), got 2", "55 hints: remove of a removed handle still checks its arguments")
    SC.close(WT)

    -- the backdrop: dismiss closes the top window (reason close); no dismiss: stays; commit first
    local BDF = "Nucleus_OnBackdrop"
    ok(hookCount(BDF) == 1 and SC._backdropHooked(), "75 dismiss: the UI tick registered the backdrop hook before a window uses dismiss", hookCount(BDF))
    local WP = SC.open{ id = "P55", dismiss = "outside" }
    local pw2 = T.screenOf("P55")
    ok(hookCount(BDF) == 1, "55 dismiss: the backdrop hook registered once")
    pw2.BackdropHandled = false
    fireHook(BDF, pw2)
    ok(not SC.isOpen(WP) and closed[#closed] == "P55:close" and pw2.BackdropHandled == true and SC.stats().dismissed >= 1, "55 DISMISS: a backdrop click closes it (reason close)", closed[#closed])
    local WQ = SC.open{ id = "Q55" }
    local qw = T.screenOf("Q55")
    qw.BackdropHandled = false
    fireHook(BDF, qw)
    ok(SC.isOpen(WQ) and qw.BackdropHandled == false, "55 NODISMISS: without dismiss the backdrop click changes nothing")
    -- a popup over another window: only the top one closes
    WP = SC.open{ id = "P55", dismiss = "outside" }
    pw2 = T.screenOf("P55")
    fireHook(BDF, qw) -- the covered window's backdrop (in game it isn't hit-testable): ignored
    ok(SC.isOpen(WP) and SC.isOpen(WQ), "55 DISMISS: a click reaching a covered window closes nothing")
    -- commit first
    local order55 = {}
    local tbp = TBm.create{ id = "p55tb", place = { screen = WP, corner = "top-left" }, onCommit = function(_, t) order55[#order55 + 1] = "commit:" .. t end }
    tick()
    local wtk = SC.watch(function(_, info) if info.event == "closed" and info.id == "P55" then order55[#order55 + 1] = "closed" end end)
    local pbw = T.tagged("p55tb")
    pbw.text = "hello"
    F.focus = pbw.Box
    fireHook(BDF, pw2)
    ok(table.concat(order55, ",") == "commit:hello,closed", "55 DISMISSCOMMIT: the typing text box commits before closed", table.concat(order55, ","))
    SC.unwatch(wtk)
    TBm.remove(tbp)
    SC.close(WQ)
    -- the hint and device checks used no faults
    ok(FO.stats().faults == faults55, "55: no fault in the focus path", FO.stats().faults - faults55)
    SC.unwatch(wt)
    FO._noChip = true
end

-- ---------------------------------------------------------------- core story 59: notice bar, markers, tab reset
-- The I/O matrix on the fake engine: the notice's fixed slot (every state, the empty slot, a long text), its action
-- (click, keys, a throw), the marker column and dot (click shown / hidden), Y on a marker row, Y elsewhere (actions.y),
-- Y typing, X and the reset confirm (title, body, RESET TAB, CANCEL / B / outside), nothing custom, and every bad shape.
-- The game-screen keys are in tabs_test.lua; the in-game proof is the menu scenario's marks steps.
do
    local NO = require("nucleus.ui.notice")
    local TABS = require("nucleus.ui.tabs")
    local TBm = require("nucleus.ui.textbox")
    FO._noChip = false
    local faults59 = FO.stats().faults
    local function clearable(b)
        function b:ClearChildren() for _, c in ipairs(self.children) do c.parent = nil end self.children = {} end
        return b
    end
    T.NOTICECLASS = cls("/Game/Mods/Nucleus/WBP_NucleusNotice.WBP_NucleusNotice_C")
    function T.newNoticeW()
        local w = widget("WBP_NucleusNotice_C", "/Engine/Transient.WBP_NucleusNotice_C_" .. (F.addr + 0x100), 40)
        tagged(w)
        w.Frame = T.inner(4)
        w.Background = { SetBrushColor = function(s, c) s.color = c; s.calls = (s.calls or 0) + 1 end, SetPadding = function(s, m) s.pad = m end }
        w.Icon = T.inner(2)
        w.Icon.Slot = { SetPadding = function(s, m) s.pad = m end }
        function w.Icon:SetBrushFromTexture(t) self.tex = t end
        function w.Icon:SetBrushTintColor(c) self.brushTint = c end
        function w.Icon:SetColorAndOpacity(c) self.tint = c end
        w.Text = T.inner(3)
        function w.Text:SetText(t) self.text = t.s end
        function w.Text:SetColorAndOpacity(c) self.color = c end
        function w.Text:SetFont(f) self.font = f end
        w.Action = clearable(newBox("HorizontalBox", w.__path .. ".WidgetTree.Action", true))
        w.Action.vis = 1
        w.Action.Slot = { SetPadding = function(s, m) s.pad = m end }
        return w
    end
    local WBL = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
    local base = WBL.Create
    WBL.Create = function(self, world, c, owner)
        if c == T.NOTICECLASS then return T.newNoticeW() end
        local w = base(self, world, c, owner)
        if w.__class == "WBP_NucleusRow_C" then
            w.MarkBtn = T.inner(1) -- the generator's: collapsed
            w.Dot = T.inner(2)     -- hidden
            function w.Dot:SetColorAndOpacity(col) self.tint = col; self.calls = self.calls + 1 end
        end
        return w
    end
    local function akey(w, k)
        w.NavDir, w.NavAction, w.NavKey, w.NavHandled = INV_DIR, INV_ACT, k, false
        T.fireExact(NAV, w)
        w.NavKey = 0
        return w.NavHandled
    end
    local log59 = {}
    local function rec59(id) return function(h, a) log59[#log59 + 1] = id .. ":" .. tostring(a) end end
    local function n59(id) local n = 0 for _, e in ipairs(log59) do if e:sub(1, #id + 1) == id .. ":" then n = n + 1 end end return n end

    -- ---------------- the notice: a fixed slot in every state
    local WN = SC.open{ id = "N59", size = { w = 1000, h = 560 } }
    local nw0 = T.screenOf("N59")
    local resumes, throwN = 0, false
    local nh = NO.create{ id = "n59", place = { screen = WN, corner = "top-left" }, level = "warn", width = 940,
        text = "MODS PAUSED: ONLY NUCLEUS AND MOD MANAGER RUN.", action = { label = "RESUME MODS", onClick = function(h)
            resumes = resumes + 1
            if throwN then error("boom in onClick") end
            ok(h == nh, "59 notice: onClick gets the notice's handle")
        end } }
    tick()
    local nw = T.tagged("n59")
    local lw = theme.notice.levels
    ok(nw and nw.Frame.ho == 40 and nw.Frame.wo == 940, "59 NOTICESIZE create: 40 high, the given width", nw and (tostring(nw.Frame.ho) .. "x" .. tostring(nw.Frame.wo)))
    ok(nw.Background.color and T.near(nw.Background.color.R, lw.warn.bg.r) and T.near(nw.Background.color.A, 1), "59 notice: the warn background")
    ok(nw.Icon.tex and nw.Icon.tex.__asset == "T_Warning" and nw.Icon.vis == C.VIS.HitTestInvisible and T.near(nw.Icon.tint.R, lw.warn.ink.r)
        and nw.Icon.brushTint and nw.Icon.brushTint.SpecifiedColor.A == 1, "59 notice: the warning icon in the warn tint (its brush tint white)")
    ok(nw.Text.text == "MODS PAUSED: ONLY NUCLEUS AND MOD MANAGER RUN." and T.near(nw.Text.color.SpecifiedColor.G, lw.warn.ink.g), "59 notice: the text in the warn tint")
    ok(#nw.Action.children == 1 and nw.Action.children[1].label == "RESUME MODS" and nw.Action.vis == C.VIS.SelfHitTestInvisible, "59 notice: the action button in Action")
    NO.set(nh, { text = "", action = false })
    ok(nw.Frame.ho == 40 and nw.Frame.wo == 940, "59 NOTICESIZE empty: the same slot")
    ok(T.near(nw.Background.color.A, 0) and nw.Icon.vis == C.VIS.Hidden and nw.Text.text == "" and nw.Action.vis == C.VIS.Collapsed,
        "59 notice: the empty slot draws nothing (no background, no icon, no button)")
    ok(C.els["#notice:n59"].visible == false and NO.isShown(nh) == true, "59 notice: the hidden button; the slot still shows")
    local long = ("A LONG LINE OF STATUS TEXT "):rep(6):sub(1, 160)
    NO.set(nh, { level = "error", text = long })
    ok(nw.Frame.ho == 40 and nw.Frame.wo == 940 and nw.Text.text == long and nw.Icon.tex.__asset == "T_Error" and T.near(nw.Background.color.R, lw.error.bg.r),
        "59 NOTICESIZE error, 160 bytes: the same slot, the error look")
    NO.set(nh, { level = "info" })
    ok(nw.Icon.tex.__asset == "T_Info" and nw.Text.text == long, "59 notice: set{ level } changes only the level")
    local fh = NO.create{ id = "n59h", place = { screen = WN, corner = "top-left" }, text = "HUG" }
    tick()
    local fw = T.tagged("n59h")
    ok(fw.Frame.ho == 40 and fw.Frame.wo == nil and fw.Frame.minW == theme.notice.minWidth, "59 notice: without width it hugs, at least 320")
    NO.setVisible(fh, false)
    ok(fw.vis == C.VIS.Collapsed and NO.isShown(fh) == false, "59 notice: setVisible(false) collapses it")
    NO.remove(fh)
    ok(pcall(NO.remove, fh), "59 notice: a second remove is fine")
    -- the action: a click, then keys
    NO.set(nh, { action = { label = "RESUME MODS", onClick = function(h) resumes = resumes + 1 if throwN then error("boom in onClick") end end } })
    local bw = nw.Action.children[1]
    ok(C.els["#notice:n59"].visible == true and bw.label == "RESUME MODS", "59 notice: the button is back (the same element)")
    T.fire("Nucleus_OnClicked", bw)
    ok(resumes == 1, "59 NOTICEACT a click runs onClick once", resumes)
    local nlines = FO.lines(C.windowHost("N59"), "#close:N59")
    local nl = nil
    for i, l in ipairs(nlines) do if ids(l) == "#notice:n59" then nl = i end end
    ok(nl ~= nil, "59 notice: its button is a focus line of its own")
    ok(FO.focusOn(C.els["#notice:n59"]) == true and T.agree("#notice:n59"), "59 notice: the button takes focus")
    ok(T.key(nw0, INV_DIR, A.accept) == false, "59 notice: A on it is left to its Button (its own click)")
    T.fire("Nucleus_OnClicked", bw) -- the Button's click that A makes
    ok(resumes == 2, "59 NOTICEACT keys: onClick once more (2)", resumes)
    throwN = true
    local w0 = countLogs("notice 'n59' onClick")
    T.fire("Nucleus_OnClicked", bw); T.fire("Nucleus_OnClicked", bw)
    ok(countLogs("notice 'n59' onClick") == w0 + 1 and countLogs("boom in onClick") >= 1, "59 notice: a throwing onClick: one WARN")
    throwN = false
    -- bad shapes: nothing changes
    local NC = "nucleus.ui.notice.create: "
    T.bad(function() return NO.create{ id = "n59x", level = "x" } end, NC .. "unknown level 'x' (valid: error, info, warn)", "59 notice bad: level")
    T.bad(function() return NO.create{ id = "n59x", text = ("x"):rep(161) } end, NC .. "text is 161 bytes, at most 160", "59 notice bad: 161 bytes")
    T.bad(function() return NO.create{ id = "n59x", text = "a\nb" } end, NC .. "text has a control byte", "59 notice bad: a newline")
    T.bad(function() return NO.create{ id = "n59x", width = 10 } end, NC .. "width must be an integer from 160 to 3840 or nil, got 10", "59 notice bad: width 10")
    T.bad(function() return NO.create{ id = "n59x", width = 300.5 } end, NC .. "width must be an integer from 160 to 3840 or nil, got 300.5", "59 notice bad: a float width")
    T.bad(function() return NO.create{ id = "n59x", action = {} } end, NC .. "action.label must be a string, got nil", "59 notice bad: action = {}")
    T.bad(function() return NO.create{ id = "n59x", action = { label = "GO" } } end, NC .. "action.onClick must be a function, got nil", "59 notice bad: action without onClick")
    T.bad(function() return NO.create{ id = "n59x", action = { label = ("L"):rep(33), onClick = print } } end, NC .. "action.label is 33 bytes, 1 to 32 allowed", "59 notice bad: a long label")
    T.bad(function() return NO.create{ id = "n59x", action = false } end, NC .. "action must be a table { label, onClick } or nil, got boolean", "59 notice bad: action = false at create")
    T.bad(function() return NO.create{ id = "n59x", nope = 1 } end, NC .. "unknown key 'nope' (valid: action, id, level, place, text, width)", "59 notice bad: unknown key")
    T.bad(function() return NO.create{ id = "n59x", place = { corner = "top-left" } } end, NC .. "notices need a host with a cursor", "59 notice bad: on the HUD")
    local Ln = LS.create{ id = "n59l", place = { screen = WN, corner = "bottom-right" }, size = { 300, 100 } }
    local Rn = RS.create{ id = "n59r", place = { list = Ln } }
    T.bad(function() return NO.create{ id = "n59x", place = { row = Rn } } end, NC .. "a notice goes on a host or in a panel, not in a row", "59 NOTICEROW: a notice in a row")
    T.bad(function() return NO.create{ id = "n59x", place = { list = Ln } } end, NC .. "a notice goes on a host or in a panel, not in a list", "59 notice bad: in a list")
    raises(function() P.place(nh, { row = Rn }) end, "a notice goes on a host or in a panel, not in a row", "59 notice: place into a row raises")
    raises(function() NO.set(nh, {}) end, "nucleus.ui.notice.set: changes is empty", "59 notice: set{} raises")
    raises(function() NO.set(nh, { width = 300 }) end, "nucleus.ui.notice.set: unknown key 'width' (valid: action, level, text)", "59 notice: set{ width } raises")
    raises(function() NO.set(nh) end, "nucleus.ui.notice.set: expected 2 arguments (handle, changes), got 1", "59 notice: set without changes")
    raises(function() NO.set(nh, { level = "loud" }) end, "nucleus.ui.notice.set: unknown level 'loud'", "59 notice: set a bad level")
    ok(nw.Icon.tex.__asset == "T_Info" and nw.Text.text == long, "59 notice: a refused set changed nothing")
    raises(function() NO.setVisible(nh, 1) end, "nucleus.ui.notice.setVisible: visible must be a boolean, got 1", "59 notice: setVisible(1)")
    raises(function() NO.isShown({}) end, "nucleus.ui.notice.isShown: not a notice handle", "59 notice: a forged handle")
    NO.remove(nh)
    raises(function() NO.set(nh, { text = "x" }) end, "nucleus.ui.notice: handle 'n59' was removed", "59 notice: set on a removed notice")
    ok(C.els["#notice:n59"] == nil, "59 notice: remove takes its button too")
    -- a notice with an action inside a panel: its button is a focus line of its own (focus.lua's panel branch)
    local PNn = require("nucleus.ui.panel").create{ id = "n59p", place = { screen = WN, corner = "bottom-left" } }
    local np = NO.create{ id = "n59pn", place = { panel = PNn }, text = "IN A PANEL", action = { label = "GO", onClick = function() end } }
    tick()
    local inLine = false
    for _, l in ipairs(FO.lines(C.windowHost("N59"), "#close:N59")) do if ids(l) == "#notice:n59pn" then inLine = true end end
    ok(inLine, "59 notice: in a panel, its button has a focus line of its own")
    NO.remove(np)
    require("nucleus.ui.panel").remove(PNn)
    LS.remove(Ln)
    SC.close(WN)

    -- ---------------- markers and Y, in a window with a list
    local WM = SC.open{ id = "M59", actions = { y = rec59("acty") } }
    local mw = T.screenOf("M59")
    local LM = LS.create{ id = "m59l", place = { screen = WM, corner = "top-left" }, size = { 600, 300 } }
    local rA = RS.create{ id = "m59a", place = { list = LM }, marker = true, onReset = rec59("ra") }
    local sA = SL.create{ id = "m59as", min = 0, max = 10, step = 1, defaultValue = 5, place = { row = rA }, onChange = function() end }
    local rB = RS.create{ id = "m59b", place = { list = LM }, marker = true, onReset = rec59("rb") }
    B.create{ id = "m59bb", label = "B", place = { row = rB }, onClick = function() end }
    local rC = RS.create{ id = "m59c", place = { list = LM } }
    B.create{ id = "m59cb", label = "C", place = { row = rC }, onClick = function() end }
    local tbm = TBm.create{ id = "m59tb", place = { row = rC } }
    tick()
    local aw, cw = T.tagged("m59a"), T.tagged("m59c")
    ok(aw.MarkBtn.vis == C.VIS.Visible and aw.Dot.vis == C.VIS.Hidden and cw.MarkBtn.calls == 0 and cw.Dot.calls == 0,
        "59 marker: a marker row shows its column with the dot hidden; a plain row is untouched")
    ok(aw.Dot.tint and T.near(aw.Dot.tint.R, theme.marker.color.r) and RS.marker(rA) == false, "59 marker: the dot's colour; it starts hidden")
    RS.setMarker(rA, true)
    ok(aw.Dot.vis == C.VIS.HitTestInvisible and RS.marker(rA) == true, "59 marker: setMarker(true) shows the dot")
    -- the click: the dot shown runs onReset(h, "click") once; hidden, nothing
    T.fire("Nucleus_OnMarker", aw)
    ok(n59("ra") == 1 and log59[#log59] == "ra:click", "59 MARKCLICK click: onReset(h, 'click') once", log59[#log59])
    RS.setMarker(rA, false)
    T.fire("Nucleus_OnMarker", aw)
    ok(n59("ra") == 1, "59 MARKCLICK hidden: a click does nothing")
    ok(hookCount("Nucleus_OnMarker") == 1, "59 marker: one click hook", hookCount("Nucleus_OnMarker"))
    -- survives a re-attach
    RS.setMarker(rA, true)
    X._detachHost(C.windowHost("M59"))
    X._attachHost(C.windowHost("M59"), mw, mw.Canvas, "test")
    local aw2 = T.tagged("m59a")
    ok(aw2 and aw2.Dot.vis == C.VIS.HitTestInvisible and RS.marker(rA) == true, "59 marker: the dot's state survives a re-attach")
    -- Y on a slider in the shown-marker row: onReset(h, "keys"), actions.y not run
    SC.focus(sA)
    ok(T.agree("m59as"), "59 marker: focus on the slider of row A")
    ok(akey(mw, 2) == true and log59[#log59] == "ra:keys" and n59("acty") == 0, "59 MARKY keys noaction", table.concat(log59, ","))
    -- Y on a row without a shown dot: actions.y as before
    SC.focus(C.els["m59bb"].handle)
    local before = n59("acty")
    ok(akey(mw, 2) == true and n59("acty") == before + 1 and n59("rb") == 0, "59 MARKYELSE action (row B's dot is hidden)")
    SC.focus(C.els["m59cb"].handle)
    ok(akey(mw, 2) == true and n59("acty") == before + 2, "59 MARKYELSE action (a row without marker)")
    -- Y while a text box types: the box's y
    F.focus = T.tagged("m59tb").Box
    local nr = #log59
    ok(akey(mw, 2) == false and #log59 == nr, "59 MARKTYPE nochange (Y while a text box types)")
    -- a throwing onReset: one WARN
    local rT = RS.create{ id = "m59t", place = { list = LM }, marker = true, onReset = function() error("boom in onReset") end }
    tick()
    RS.setMarker(rT, true)
    local wr0 = countLogs("row 'm59t' onReset")
    T.fire("Nucleus_OnMarker", T.tagged("m59t")); T.fire("Nucleus_OnMarker", T.tagged("m59t"))
    ok(countLogs("row 'm59t' onReset") == wr0 + 1, "59 marker: a throwing onReset: one WARN")
    -- a re-create without marker: the column goes
    RS.create{ id = "m59t", place = { list = LM } }
    ok(T.tagged("m59t").MarkBtn.vis == C.VIS.Collapsed and C.els["m59t"].markerOn == false, "59 marker: re-created without marker, the column collapses")
    -- bad shapes
    local RC = "nucleus.ui.row.create: "
    T.bad(function() return RS.create{ id = "m59x", place = { list = LM }, onReset = print } end, RC .. "onReset needs marker = true", "59 marker bad: onReset without marker")
    T.bad(function() return RS.create{ id = "m59x", place = { list = LM }, marker = 1 } end, RC .. "marker must be a boolean or nil, got 1", "59 marker bad: marker = 1")
    T.bad(function() return RS.create{ id = "m59x", place = { list = LM }, marker = true, onReset = 5 } end, RC .. "onReset must be a function or nil, got 5", "59 marker bad: onReset = 5")
    raises(function() RS.setMarker(rC, true) end, "nucleus.ui.row.setMarker: row 'm59c' has no marker (create it with marker = true)", "59 MARKPLAIN setMarker on a plain row raises")
    raises(function() RS.marker(rC) end, "nucleus.ui.row.marker: row 'm59c' has no marker", "59 marker: marker() on a plain row raises")
    raises(function() RS.setMarker(rA, "yes") end, "nucleus.ui.row.setMarker: shown must be a boolean, got 'yes'", "59 marker: setMarker('yes')")
    raises(function() RS.setMarker(rA) end, "nucleus.ui.row.setMarker: expected 2 arguments (handle, shown), got 1", "59 marker: setMarker(h)")
    raises(function() RS.marker(rA, 1) end, "nucleus.ui.row.marker: expected 1 argument (handle), got 2", "59 marker: marker(h, 1)")
    raises(function() RS.setMarker(sA, true) end, "nucleus.ui.row.setMarker: not a row handle", "59 marker: a slider handle")
    TBm.remove(tbm)
    SC.close(WM)

    -- ---------------- tab reset: X, the confirm, RESET TAB, CANCEL / B / outside, nothing custom
    local WR = SC.open{ id = "R59" }
    local rw = T.screenOf("R59")
    local resets = {}
    local bar = TABS.create{ id = "r59t", place = { screen = WR, corner = "top-left" },
        tabs = { { id = "match", label = "MATCH" }, { id = "enemies", label = "ENEMIES" } }, selected = "enemies",
        onSelect = function() end, onReset = function(h, tab) resets[#resets + 1] = tab .. ":" .. tostring(SC.isOpen(SC.top() or WR) and SC.top() == WR) end }
    local LR = LS.create{ id = "r59l", place = { screen = WR, corner = "top-left" }, size = { 600, 300 } }
    local rows = {}
    for i = 1, 3 do
        rows[i] = RS.create{ id = "r59r" .. i, place = { list = LR }, marker = true, onReset = function() end }
        B.create{ id = "r59b" .. i, label = "V" .. i, place = { row = rows[i] }, onClick = function() end }
    end
    tick()
    -- nothing custom: X and reset() open nothing
    ok(TABS.reset(bar) == false and C.windows["#reset"] == nil, "59 TABRESET0 false (no dot shows: no confirm)")
    SC.focus(C.els["r59b1"].handle)
    ok(akey(rw, 1) == true and not (C.windows["#reset"] and C.windows["#reset"].open), "59 tab reset: X with nothing custom opens nothing")
    RS.setMarker(rows[1], true); RS.setMarker(rows[3], true)
    ok(TABS.count(C.els["r59t"]) == 2, "59 tab reset: the count is the shown dots of the window", TABS.count(C.els["r59t"]))
    -- X: the confirm with its texts, RESET TAB focused
    ok(akey(rw, 1) == true and C.windows["#reset"] and C.windows["#reset"].open, "59 tab reset: X opens the confirm")
    ok(C.themeOfWindow(C.windows["#reset"]).name == "nightmare",
        "UI design system story 1: a bar in a window with no theme opens its confirm in nightmare (story 9: exactly that theme)")
    local cw2 = T.screenOf("#reset")
    ok(C.els["#reset:title"].text == "Reset Every ENEMIES Setting to Default?" and C.els["#reset:body"].text == "2 custom values in this tab go back to default.",
        "59 TABRESET the confirm's title and body", C.els["#reset:title"].text .. " / " .. C.els["#reset:body"].text)
    ok(C.els["#reset:ok"].label == "RESET TAB" and C.els["#reset:cancel"].label == "CANCEL" and T.agree("#reset:ok"), "59 tab reset: RESET TAB (focused) and CANCEL")
    ok(C.els["#close:#reset"] == nil and C.windows["#reset"].dismiss == "outside" and C.windows["#reset"].close == true, "59 tab reset: no BACK button; dismiss outside")
    ok(SC.top() == C.windows["#reset"].handle, "59 tab reset: the confirm is over the bar's window")
    T.fire("Nucleus_OnClicked", T.tagged("#reset:ok"))
    ok(#resets == 1 and resets[1] == "enemies:true" and not C.windows["#reset"].open, "59 TABRESET 2 reset: onReset(h, 'enemies') after the close", resets[1])
    -- cancel paths: CANCEL, B, a click outside: no callback
    local function openC() SC.focus(C.els["r59b1"].handle) akey(rw, 1) return T.screenOf("#reset") end
    openC()
    T.fire("Nucleus_OnClicked", T.tagged("#reset:cancel"))
    local c1 = not C.windows["#reset"].open and #resets == 1
    local cw3 = openC()
    T.key(cw3, INV_DIR, A.back)
    local c2 = not C.windows["#reset"].open and #resets == 1
    local cw4 = openC()
    fireHook("Nucleus_OnBackdrop", cw4)
    local c3 = not C.windows["#reset"].open and #resets == 1
    ok(c1 and c2 and c3, "59 TABCANCEL none none none (CANCEL, B, a click outside)", tostring(c1) .. tostring(c2) .. tostring(c3))
    -- one count: 1 CUSTOM VALUE ...
    RS.setMarker(rows[1], false)
    ok(TABS.reset(bar) == true and C.els["#reset:body"].text == "1 custom value in this tab goes back to default.", "59 tab reset: reset() opens it; one value", C.els["#reset:body"].text)
    SC.close(C.windows["#reset"].handle)
    -- a confirm whose widget is gone (still open): the next one's spec survives the old record's onCancel
    RS.setMarker(rows[1], true)
    local goneW = openC()
    kill(goneW)
    local nRes = #resets
    ok(TABS.reset(bar) == true and SC._RC.spec ~= nil, "UI design system story 9: a reset confirm over a record whose widget is gone keeps its spec")
    T.fire("Nucleus_OnClicked", T.tagged("#reset:ok"))
    ok(#resets == nRes + 1, "UI design system story 9: and RESET TAB on it still runs onReset", #resets - nRes)
    -- the watchers never see core's own window
    local seen = {}
    local wt59 = SC.watch(function(_, info) seen[#seen + 1] = info.id end)
    TABS.reset(bar); SC.close(C.windows["#reset"].handle)
    ok(#seen == 0, "59 tab reset: screen.watch never sees the confirm", table.concat(seen, ","))
    SC.unwatch(wt59)
    -- the X key is the box's while a text box types
    local tbr = TBm.create{ id = "r59tb", place = { screen = WR, corner = "top-right" } }
    tick()
    F.focus = T.tagged("r59tb").Box
    ok(akey(rw, 1) == false and not C.windows["#reset"].open, "59 tab reset: X while a text box types opens nothing")
    TBm.remove(tbr)
    -- keys off: X doesn't reach the bar; reset() still works
    TABS.setKeys(bar, false)
    SC.focus(C.els["r59b1"].handle)
    akey(rw, 1)
    ok(not C.windows["#reset"].open, "59 tab reset: keys off, X opens nothing")
    TABS.setKeys(bar, true)
    -- bad shapes
    local TC = "nucleus.ui.tabs.create: "
    T.bad(function() return TABS.create{ id = "r59x", place = { screen = WR, corner = "top-right" }, tabs = { { id = "a", label = "A" } }, selected = "a",
        onSelect = function() end, onReset = 5, keys = false } end, TC .. "onReset must be a function or nil, got 5", "59 tabs bad: onReset = 5")
    T.bad(function() return TABS.create{ id = "r59x", place = { screen = WR, corner = "top-right" }, tabs = { { id = "a", label = "A" } }, selected = "a",
        onSelect = function() end, onReset = print, keys = false } end, TC .. "window 'R59' already has a tab bar with onReset 'r59t' (at most one)", "59 tabs bad: a second reset bar")
    local WX = SC.open{ id = "X59", actions = { x = function() end } }
    T.bad(function() return TABS.create{ id = "r59x", place = { screen = WX, corner = "top-right" }, tabs = { { id = "a", label = "A" } }, selected = "a",
        onSelect = function() end, onReset = print } end, TC .. "onReset needs a window without actions.x", "59 TABRESETX onReset with actions.x raises")
    SC.close(WX)
    raises(function() SC.open{ id = "R59", actions = { x = function() end } } end, "nucleus.ui.screen.open: actions.x can't be used while window 'R59' has a tab bar with onReset 'r59t'",
        "59 tab reset: screen.open{ actions.x } on its window raises")
    raises(function() TABS.reset(bar, 1) end, "nucleus.ui.tabs.reset: expected 1 arguments (handle), got 2", "59 tabs.reset(h, 1)")
    local plain = TABS.create{ id = "r59p", place = { screen = WR, corner = "top-right" }, tabs = { { id = "a", label = "A" } }, selected = "a", onSelect = function() end, keys = false }
    raises(function() TABS.reset(plain) end, "nucleus.ui.tabs.reset: tab bar 'r59p' has no onReset", "59 tabs.reset on a bar without onReset")
    TABS.remove(plain)
    TABS.remove(bar)
    raises(function() TABS.reset(bar) end, "was removed", "59 TABRESETGONE reset on a removed bar raises")
    LS.remove(LR)
    SC.close(WR)
    -- a throwing onReset (one WARN per bar) and the confirm opened again while open
    local WT9 = SC.open{ id = "R59T" }
    local thrown, runs = true, 0
    local tbar = TABS.create{ id = "r59w", place = { screen = WT9, corner = "top-left" }, tabs = { { id = "a", label = "A" } }, selected = "a",
        onSelect = function() end, onReset = function() runs = runs + 1 if thrown then error("boom in tab onReset") end end }
    local LT = LS.create{ id = "r59wl", place = { screen = WT9, corner = "top-left" }, size = { 400, 200 } }
    local trows = {}
    for i = 1, 2 do
        trows[i] = RS.create{ id = "r59wr" .. i, place = { list = LT }, marker = true, onReset = function() end }
        B.create{ id = "r59wb" .. i, label = "W" .. i, place = { row = trows[i] }, onClick = function() end }
    end
    tick()
    RS.setMarker(trows[1], true); RS.setMarker(trows[2], true)
    local warn0, throws0 = countLogs("tab bar 'r59w' onReset"), TABS.stats().resetThrows
    TABS.reset(tbar)
    T.fire("Nucleus_OnClicked", T.tagged("#reset:ok"))
    TABS.reset(tbar)
    T.fire("Nucleus_OnClicked", T.tagged("#reset:ok"))
    ok(countLogs("tab bar 'r59w' onReset") == warn0 + 1 and TABS.stats().resetThrows == throws0 + 2 and runs == 2,
        "59 tab reset: a throwing onReset, confirmed twice: one WARN, two throws", (TABS.stats().resetThrows - throws0) .. " throws")
    -- opened again while open: one #reset window, the new count, one onReset
    thrown, runs = false, 0
    ok(TABS.reset(tbar) == true and C.els["#reset:body"].text == "2 custom values in this tab go back to default.", "59 tab reset: the confirm with 2")
    RS.setMarker(trows[2], false)
    ok(TABS.reset(tbar) == true, "59 tab reset: reset() again while the confirm is open")
    local nOpen = 0
    for _, id in ipairs(SC._order()) do if id == "#reset" then nOpen = nOpen + 1 end end
    ok(nOpen == 1 and C.windows["#reset"].open and C.els["#reset:body"].text == "1 custom value in this tab goes back to default.",
        "59 tab reset: reopened while open: one confirm, the new count", C.els["#reset:body"].text)
    T.fire("Nucleus_OnClicked", T.tagged("#reset:ok"))
    ok(runs == 1 and not C.windows["#reset"].open, "59 tab reset: RESET TAB then runs onReset once", runs)
    TABS.remove(tbar)
    LS.remove(LT)
    SC.close(WT9)
    -- pure: the texts
    local t1, b1 = SC._confirmTexts("Enemies", 2)
    ok(t1 == "Reset Every ENEMIES Setting to Default?" and b1 == "2 custom values in this tab go back to default.", "59 texts: the tab label as shown (upper case); n values")
    local t2 = SC._confirmTexts("100% %d", 1)
    ok(t2 == "Reset Every 100% %D Setting to Default?", "59 texts: a label with % is shown as it is", t2)
    ok(FO.stats().faults == faults59, "59: no fault in the focus path", FO.stats().faults - faults59)
    FO._noChip = true
end

-- ---------------------------------------------------------------- UI design system story 1: the focus looks per theme
-- nightmare (the default): keyboard and pad focus is the control's own focus look (the game's selection material on a
-- game button), no band, no chip, no underline, no red. polar-night: the solid accent chip with its ink, the solid
-- rowFocus band. The window's theme reaches every element; the player setting beats it.
do
    T.restoreNightmare()
    FO._noChip = false
    local NU, NMt = theme.themes["polar-night"], theme.themes.nightmare
    local function build(id, th)
        local W = SC.open{ id = id, theme = th }
        local L = LS.create{ id = id .. "l", place = { screen = W, corner = "top-left" }, size = { 600, 300 } }
        local r = RS.create{ id = id .. "r", place = { list = L } }
        B.create{ id = id .. "b", label = "GO", place = { row = r }, onClick = T.rec(id .. "b") }
        CK.create{ id = id .. "c", place = { row = r }, onChange = T.rec(id .. "c") }
        tick()
        return W
    end
    FO._input("keys")
    local W1 = build("TH1")
    local b1 = T.tagged("TH1b")
    ok(T.agree("TH1b") and C.els["TH1b"].chipOn == nil and C.windows["TH1"].lookRowId == nil and C.els["TH1r"].selBg == nil,
        "theme nightmare, keys: no chip, no band on the focused row")
    ok(b1.focusLook == true and b1.mats and b1.mats[2] == T.SEL, "theme nightmare, keys: the button's own focus look, the game's selection material")
    ok(b1.labelLook and b1.labelLook[1].__asset == "AlumniSans-ExtraBold_Font" and b1.labelLook[2] == 22 and T.near(b1.mats[6], 0.72),
        "theme nightmare: the screen button's ExtraBold 22 label on the strip at 0.72")
    -- review loop 1: SetFaceTints gives each state its own alpha (the strip 0.72, the selection 1.0 hovered, 0.82 pressed)
    ok(b1.faceTints and T.near(b1.faceTints[4], 0.72) and T.near(b1.faceTints[8], 1.0) and T.near(b1.faceTints[12], 0.82),
        "theme nightmare: the button's faces per state: normal 0.72, hover 1.0, pressed 0.82 (SetFaceTints)")
    SC.close(W1)
    local W2 = build("TH2", "polar-night")
    local b2, r2 = T.tagged("TH2b"), T.tagged("TH2r")
    local a, ink = NU.color.accent, NU.color.accentInk
    -- UI design system story 8: no chip on a flat button: its focused state (StyleFlat with the focused state as normal)
    local fs = NU.buttonStyle.standard.focused
    ok(T.agree("TH2b") and C.els["TH2b"].chipOn == nil and C.els["TH2b"].frameOn == true and FO._lookOf(C.els["TH2b"], true) == "frame"
        and b2.flat and T.near(b2.flat[1], fs.face.r) and T.near(b2.flat[5], a.r) and b2.flat[9] == 2 and T.near(b2.flat[10], fs.label.r),
        "story 8 theme polar-night, keys: the focused button shows its focused state (plate, the 2-unit accent frame), no chip")
    ok(b2.labelFg == true and b2.focusLook ~= true and ink ~= nil, "story 8 theme polar-night: its label in the style's foreground; no SetFocusLook")
    ok(C.els["TH2r"].selBg == "solid" and r2.bg and T.near(r2.bg[1], NU.color.rowFocus.r), "theme polar-night, keys: the focused row's solid rowFocus band")
    ok(b2.labelLook and b2.labelLook[1].__asset == "AlumniSans-SemiBold_Font" and b2.labelLook[2] == 20, "theme polar-night: the button role's SemiBold 20 label")
    ok(T.tagged("TH2c").icon and T.tagged("TH2c").icon[2] == NU.checkboxSize, "theme polar-night: the checkbox at the theme's size")
    SC.close(W2)
    -- UI design system story 28: a button's label and a text's font and size at the first draw (fonts preloaded when the
    -- window opens) equal the ones after a restyle, in both themes. Buttons and texts have no cached-only font lookup
    -- (button.lua and text.lua call A.get without cachedOnly: outside a hook the first draw loads the font itself, inside
    -- one the existing retries draw it), which the source check below asserts.
    for _, file in ipairs({ "button", "text" }) do
        local f = io.open(ROOT .. "/lua/pkg/ui/" .. file .. ".lua", "r")
        local src = f and f:read("a") or ""
        if f then f:close() end
        ok(src ~= "" and not src:find("font:[^%)]-, true%)"),
            "story 28: " .. file .. ".lua has no cached-only font lookup")
    end
    for _, th in ipairs({ "nightmare", "polar-night" }) do
        local id = "F28" .. th
        local W = SC.open{ id = th == "nightmare" and "TH1" or "TH2", theme = th } -- the ids of the blocks above (a mod has at most 64)
        local L = LS.create{ id = id .. "l", place = { screen = W, corner = "top-left" }, size = { 600, 300 } }
        local r = RS.create{ id = id .. "r", place = { list = L } }
        B.create{ id = id .. "b", label = "GO", place = { row = r }, onClick = function() end }
        X.create{ id = id .. "t", text = "HELLO", place = { row = r } }
        tick()
        local bw, tw = T.tagged(id .. "b"), T.tagged(id .. "t")
        local bl = bw and bw.labelLook
        local tf, ts = tw and tw.font, tw and tw.size
        ok(bl ~= nil and bl[1] ~= nil and bl[2] ~= nil, "story 28 " .. th .. ": the button's first draw has its label font and size")
        ok(tf ~= nil and ts ~= nil, "story 28 " .. th .. ": the text's first draw has its font and size", tostring(tf) .. "/" .. tostring(ts))
        for _, e in ipairs({ id .. "b", id .. "t" }) do pcall(X._rethemeEl, C.els[e]) end
        tick()
        local bl2 = bw.labelLook
        ok(bl2 and bl and bl2[1] == bl[1] and bl2[2] == bl[2], "story 28 " .. th .. ": the button's label font and size equal after a restyle")
        ok(tw.font == tf and tw.size == ts, "story 28 " .. th .. ": the text's font and size equal after a restyle")
        SC.close(W)
    end
    -- the player setting: polar-night beats a window asking for nightmare
    local shared = ModRef.GetSharedVariable
    ModRef.GetSharedVariable = function(self, k) if k == "nucleus.ui.theme" then return "polar-night" end return shared(self, k) end
    local W3 = build("TH3", "nightmare")
    ok(C.windows["TH3"].forcedTheme == "polar-night" and C.els["TH3b"].frameOn == true and C.els["TH3r"].selBg == "solid",
        "theme setting polar-night: a window asking for nightmare opens as polar-night")
    do -- story 16: polar-night draws core's flat icons (dim unticked, accent ticked); a click keeps working
        local w = T.tagged("TH3c")
        ok(w.icon and w.icon[1] and w.icon[1].__asset == "T_CheckboxOff" and T.near(w.content[1], NU.checkboxTints.off.r),
            "story 16 polar-night checkbox: core's flat unticked icon, the dim tint", w.icon and w.icon[1] and w.icon[1].__asset)
        T.fire(T.CLICK, w)
        ok(C.els["TH3c"].checked == true and w.icon[1].__asset == "T_CheckboxOn" and T.near(w.content[3], NU.checkboxTints.on.b),
            "story 16 polar-night checkbox click: core's flat ticked icon in the accent")
    end
    ModRef.GetSharedVariable = function(self, k) if k == "nucleus.ui.theme" then return "nightmare" end return shared(self, k) end
    tick()
    -- story 11 (CAP-8, 2026-11-28): the setting is re-read while the window is open; the window and its elements follow
    local rethemed = SC.stats().rethemed
    ok(C.windows["TH3"].forcedTheme == "nightmare" and X._themeOf(C.els["TH3b"]).name == "nightmare" and SC.stats().rethemed == rethemed,
        "story 11 theme setting changed while open: the window and its elements follow (nightmare), once", C.windows["TH3"].forcedTheme)
    ok(C.els["TH3b"].frameOn == nil and C.els["TH3r"].selBg ~= "solid", "story 11 theme setting changed while open: its button and row are drawn again in nightmare")
    do
        local w = T.tagged("TH3c")
        ok(T.iconPath(w) == T.TICKED and T.near(w.content[1], theme.themes.nightmare.checkboxTints.on.r) and C.els["TH3c"].checked == true,
            "story 16 checkbox, theme changed live to nightmare: the game's ticked texture and tints, still ticked", T.iconPath(w))
    end
    ModRef.GetSharedVariable = function(self, k) if k == "nucleus.ui.theme" then return "auto" end return shared(self, k) end
    tick()
    ok(C.windows["TH3"].forcedTheme == nil and X._themeOf(C.els["TH3b"]).name == "nightmare", "story 11 theme setting back to Auto: the window's own theme (nightmare)")
    ModRef.GetSharedVariable = function(self, k) if k == "nucleus.ui.theme" then return "polar-night" end return shared(self, k) end
    tick()
    ok(C.windows["TH3"].forcedTheme == "polar-night" and X._themeOf(C.els["TH3b"]).name == "polar-night", "story 11 theme setting to polar-night again: the window follows")
    do
        local w = T.tagged("TH3c")
        ok(w.icon[1].__asset == "T_CheckboxOn" and T.near(w.content[1], NU.checkboxTints.on.r) and C.els["TH3c"].checked == true,
            "story 16 checkbox, theme changed live back to polar-night: core's ticked icon again, state kept", w.icon[1].__asset)
    end
    SC.close(W3)
    ModRef.GetSharedVariable = shared
    ok(NMt.focusChipSolid.a == 0, "theme: nightmare put back")
    FO._noChip = true
end

-- ---------------------------------------------------------------- UI design system story 1, attempt 2 review
-- nightmare (band alpha 0): a grip row focused itself with keys shows the game's selection material at selectionTint
-- as its background, restored on unfocus; a row that only holds the focused control keeps no band.
do
    T.restoreNightmare()
    FO._noChip = false
    local NMt = theme.themes.nightmare
    local W = SC.open{ id = "GRN" }
    local wr = T.screenOf("GRN")
    local L = LS.create{ id = "grnl", place = { screen = W, corner = "top-left" }, size = { 600, 200 }, reorderable = true,
        onReorder = function() end }
    local r1 = RS.create{ id = "grnr1", place = { list = L } }
    X.create{ id = "grnn1", text = "MOD 1", place = { row = r1, fill = 4 } }
    local r2 = RS.create{ id = "grnr2", place = { list = L } }
    X.create{ id = "grnn2", text = "MOD 2", place = { row = r2, fill = 4 } }
    CK.create{ id = "grnc2", place = { row = r2 }, onChange = T.rec("grnc2") }
    tick(); tick()
    FO._input("keys")
    ok(T.agree("grnr1"), "nightmare grip row: focused itself with keys", SC.stats().focus)
    local g1 = T.tagged("grnr1")
    ok(T.selected("grnr1") and g1.matTint and T.near(g1.matTint[4], NMt.selectionTint.a) and C.els["grnr1"].selBg == "plain",
        "nightmare grip row: the game's selection material at selectionTint as its background")
    ok(T.key(wr, D.down, INV_ACT) and T.agree("grnc2"), "nightmare grip row: Down to row 2's checkbox", SC.stats().focus)
    ok(not T.selected("grnr1") and C.els["grnr1"].selBg == nil, "nightmare grip row: its own background again on unfocus")
    ok(not T.selected("grnr2") and C.els["grnr2"].selBg == nil and C.windows["GRN"].lookRowId == nil,
        "nightmare: a row that only holds the focused control keeps no band")
    SC.close(W)
    FO._noChip = true
end
-- polar-night (next to TH2c): a checkbox re-created with the same id, first size = 40 then no size, goes back to the
-- theme's checkboxSize 28 (icon and box) with a resize
do
    T.restoreNightmare()
    local NU = theme.themes["polar-night"]
    local W = SC.open{ id = "CKR", theme = "polar-night" }
    local L = LS.create{ id = "ckrl", place = { screen = W, corner = "top-left" }, size = { 600, 200 } }
    local r = RS.create{ id = "ckrr", place = { list = L } }
    CK.create{ id = "ckrc", size = 40, place = { row = r }, onChange = T.rec("ckrc") }
    tick()
    local w = T.tagged("ckrc")
    ok(w.icon and w.icon[2] == 40 and w.icon[3] == 40 and w.Box.wo == 40, "polar-night checkbox size = 40: icon and box 40")
    local resized, real = 0, X._resized
    X._resized = function(el, ...) if el.id == "ckrc" then resized = resized + 1 end return real(el, ...) end
    CK.create{ id = "ckrc", place = { row = r }, onChange = T.rec("ckrc") }
    X._resized = real
    tick()
    w = T.tagged("ckrc")
    ok(NU.checkboxSize == 28 and w.icon[2] == 28 and w.icon[3] == 28 and w.Box.wo == 28 and w.Box.ho == 28,
        "polar-night checkbox re-created with no size: back to the theme's 28 (icon and box)", w.icon[2], w.Box.wo)
    ok(resized == 1 and C.els["ckrc"].iconSize.w == 28, "polar-night checkbox re-created with no size: one resize", resized)
    SC.close(W)
end
-- polar-night: a selected (UI-18) button's face is the accent, so its label is the accent's ink while selected (4.5:1);
-- unselected, its own colours again
do
    T.restoreNightmare()
    local NU = theme.themes["polar-night"]
    local W = SC.open{ id = "SLN", theme = "polar-night" }
    local L = LS.create{ id = "slnl", place = { screen = W, corner = "top-left" }, size = { 600, 200 } }
    local r = RS.create{ id = "slnr", place = { list = L } }
    local b = B.create{ id = "slnb", label = "TAB", place = { row = r }, selected = true, onClick = function() end }
    tick()
    local w, k, a = T.tagged("slnb"), NU.color.accentInk, NU.color.accent
    ok(w.colors and T.near(w.colors[1], a.r) and T.near(w.colors[2], a.g), "polar-night selected button: the accent face")
    ok(w.content and T.near(w.content[1], k.r) and T.near(w.content[2], k.g) and T.near(w.content[3], k.b) and T.near(w.content[5], k.r),
        "polar-night selected button: its label in the accent's ink")
    ok(theme.contrast(a, k) >= 4.5, "polar-night selected button: ink on the accent at least 4.5:1", theme.contrast(a, k))
    B.setSelected(b, false)
    local n = NU.buttonFont.color
    ok(T.near(w.content[1], n.r) and T.near(w.content[2], n.g), "polar-night selected button: unselected, its own label colour again")
    SC.close(W)
end

-- ---------------------------------------------------------------- UI design system story 1, review loop 1
-- A polar-night slider's and text box's typed text (unfocused, focused) and its reset in nightmare; a polar-night choice's
-- arrows (SetArrowTints, an old pak's fallback) on both switches; gap names on each theme's space scale; nightmare's
-- keyboard and pad focus on a choice, slider or text box: the game's selection material at selectionTint, no chip.
do
    T.restoreNightmare()
    FO._noChip = false
    X._resetSetters()
    C.forgetWarning("theme setters")
    local NU, NMt = theme.themes["polar-night"], theme.themes.nightmare
    local TBm = require("nucleus.ui.textbox")
    local base = theme.coreGen.boxText
    local function tintIs(t, c)
        return t ~= nil and T.near(t.R * base.r, c.r) and T.near(t.G * base.g, c.g) and T.near(t.B * base.b, c.b) and T.near(t.A, c.a)
    end
    local function arrowsAre(at, h, p)
        return at ~= nil and T.near(at[1], h.r) and T.near(at[2], h.g) and T.near(at[3], h.b) and T.near(at[4], h.a)
            and T.near(at[5], p.r) and T.near(at[6], p.g) and T.near(at[7], p.b) and T.near(at[8], p.a)
    end
    -- the fakes: a text box's Background (its content tint, which SetFocusLook replaces, as the generated one), a
    -- choice's arrows (SetBackgroundColor, an old pak's path); noArrowTints makes a new choice an old pak's
    local noArrowTints = false
    local WBL = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
    local baseCreate = WBL.Create
    WBL.Create = function(self, world, c, owner)
        local w = baseCreate(self, world, c, owner)
        if w.__class == "WBP_NucleusTextbox_C" then
            w.Background = { SetContentColorAndOpacity = function(s, col) s.tint = col end }
            local sfl = w.SetFocusLook
            function w:SetFocusLook(on) self.Background.tint = nil; return sfl(self, on) end
        elseif w.__class == "WBP_NucleusChoice_C" then
            local function arrow() return { SetBackgroundColor = function(s, col) s.bgc = col end } end
            w.Prev, w.Next = arrow(), arrow()
            if noArrowTints then w.SetArrowTints = nil end
        end
        return w
    end
    local function build(id)
        local W = SC.open{ id = id, theme = "polar-night" }
        local L = LS.create{ id = id .. "l", place = { screen = W, corner = "top-left" }, size = { 600, 400 } }
        X.create{ id = id .. "pg", text = "corner", place = { screen = W, corner = "bottom-right", gap = "normal" } }
        local r1 = RS.create{ id = id .. "r1", place = { list = L }, gap = "normal" }
        CH.create{ id = id .. "ch", options = { "A", "B" }, selected = 1, place = { row = r1 }, onChange = T.rec(id .. "ch") }
        local r2 = RS.create{ id = id .. "r2", place = { list = L } }
        SL.create{ id = id .. "sl", min = 0, max = 10, step = 1, defaultValue = 5, place = { row = r2 }, onChange = T.rec(id .. "sl") }
        local r3 = RS.create{ id = id .. "r3", place = { list = L } }
        TBm.create{ id = id .. "tb", place = { row = r3, fill = 1 } }
        B.create{ id = id .. "b", label = "GO", place = { row = r3 }, onClick = T.rec(id .. "b") }
        tick()
        return W
    end
    FO._input("mouse")
    local W = build("TV")
    local sw, tw, cw = T.tagged("TVsl"), T.tagged("TVtb"), T.tagged("TVch")
    -- UI design system story 8: a polar-night text box's text is coloured by its style (StyleBoxText; empty: hintInk), its
    -- content tint white
    local function white(t) return t ~= nil and T.near(t.R, 1) and T.near(t.G, 1) and T.near(t.B, 1) and T.near(t.A, 1) end
    local hi = NU.textboxStyle.hintInk
    ok(tintIs(sw.Background.tint, NU.controlText) and white(tw.Background.tint) and tw.boxText and T.near(tw.boxText[1], hi.r) and T.near(tw.boxText[3], hi.b),
        "review 1 polar-night: a slider's typed text in the value colour; story 8: an empty text box's text in hintInk, its tint white")
    ok(arrowsAre(cw.arrowTints, NU.arrowHover, NU.arrowPressed) and cw.Prev.bgc == nil,
        "review 1 polar-night: the choice's arrows through SetArrowTints, hover and pressed each its own (accent 0.35 / 0.6)")
    ok(C.els["TVr1"].gapUnits == 24, "review 1 polar-night: gap normal is 24 units (space l)", tostring(C.els["TVr1"].gapUnits))
    ok(C.els["TVpg"].place.gapUnits == 24,
        "review 3 polar-night: a corner placement's gap normal is 24 units", tostring(C.els["TVpg"].place.gapUnits))
    ok(FO.focusOn(C.els["TVsl"]) and tintIs(sw.Background.tint, NU.textHover), "review 1 polar-night, mouse: the focused slider's number in the hover colour")
    local ff = NU.textboxStyle.frameFocused
    ok(FO.focusOn(C.els["TVtb"]) and C.els["TVtb"].frameOn == true and tw.frame and T.near(tw.frame[5], ff.outline.r) and tw.frame[9] == ff.outlineW
        and tintIs(sw.Background.tint, NU.controlText),
        "review 1 polar-night, mouse: story 8: the focused text box shows its focused frame; the slider's back to the value colour")
    FO._input("keys")
    FO.focusOn(C.els["TVsl"])
    tick()
    local ink = NU.focusChipInk
    ok(C.els["TVsl"].chipOn ~= nil and tintIs(sw.Background.tint, ink), "review 1 polar-night, keys: the chipped slider's number in the chip's ink")
    FO.focusOn(C.els["TVb"])
    SC.close(W)
    -- the same window in nightmare: the generator's own tints (white off), the arrows back to 0.10 / 0.18, gap 16
    SC.open{ id = "TV", theme = "nightmare" }
    tick()
    sw, tw, cw = T.tagged("TVsl"), T.tagged("TVtb"), T.tagged("TVch")
    local g = theme.coreGen
    ok(not tintIs(sw.Background.tint or { R = 0, G = 0, B = 0, A = 0 }, NU.controlText) and not tintIs(tw.Background.tint or { R = 0, G = 0, B = 0, A = 0 }, NU.controlText),
        "review 1 nightmare reopen: the typed text is no longer polar-night's value colour")
    ok(arrowsAre(cw.arrowTints, g.arrowHover, g.arrowPressed) or cw.arrowTints == nil, "review 1 nightmare reopen: the arrows at the generator's 0.10 / 0.18 (or untouched on a fresh widget)")
    ok(C.els["TVr1"].gapUnits == 16, "review 1 nightmare reopen: gap normal is 16 units", tostring(C.els["TVr1"].gapUnits))
    ok(C.els["TVpg"].place.gapUnits == 16,
        "review 3 nightmare reopen: a corner placement's gap normal is 16 units", tostring(C.els["TVpg"].place.gapUnits))
    -- nightmare, keys: a focused choice, slider and text box show the game's selection material at selectionTint, no chip
    local sel = NMt.selectionTint
    for _, k in ipairs({ "TVch", "TVsl", "TVtb" }) do
        ok(FO.focusOn(C.els[k]), "review 1 nightmare, keys: focus " .. k)
        tick()
        local w = T.tagged(k)
        ok(C.els[k].chipOn == "sel" and FO._lookOf(C.els[k], true) == "sel" and w.mat == T.SEL and w.matTint
            and T.near(w.matTint[1], sel.r) and T.near(w.matTint[4], sel.a) and w.pad == 0
            and w.box and w.box[1] == 128 and w.box[2] == 44 and T.near(w.box[3], 0.24), -- UI design system story 2: a Box
            "review 1 nightmare, keys: " .. k .. "'s background is M_NN_CinematicSelection at selectionTint, padding 0", tostring(C.els[k].chipOn))
        ok(w.focusLook == true, "review 1 nightmare, keys: " .. k .. " also shows its own focus look")
    end
    ok(FO.focusOn(C.els["TVb"]) and C.els["TVtb"].chipOn == nil and T.tagged("TVtb").mat == T.STRIP,
        "review 1 nightmare: leaving focus puts the text box's own look back (the strip)")
    FO._input("mouse")
    FO.focusOn(C.els["TVsl"])
    tick()
    ok(C.els["TVsl"].chipOn == nil and FO._lookOf(C.els["TVsl"], true) == "hover", "review 1 nightmare, mouse: no selection background, its focus look only")
    SC.close(C.windows["TV"].handle)
    -- an old pak (no SetArrowTints): one WARN for the theme setters, the arrows' background colour instead
    noArrowTints = true
    X._resetSetters()
    C.forgetWarning("theme setters")
    local w0 = countLogs("theme setter SetArrowTints failed")
    local W2 = SC.open{ id = "TV2", theme = "polar-night" }
    CH.create{ id = "TV2ch", options = { "A", "B" }, selected = 1, place = { screen = W2, corner = "top-left" }, onChange = T.rec("TV2ch") }
    CH.create{ id = "TV2ch2", options = { "A", "B" }, selected = 1, place = { screen = W2, corner = "top-right" }, onChange = T.rec("TV2ch2") }
    tick()
    local c2 = T.tagged("TV2ch")
    ok(countLogs("theme setter SetArrowTints failed") == w0 + 1 and c2.Prev.bgc and T.near(c2.Prev.bgc.A, NU.arrowHover.a / g.arrowHover.a),
        "review 1 old pak: one WARN, the arrows' background colour scales both brushes (today's one tint)")
    SC.close(W2)
    noArrowTints = false
    -- review loop 1: a nightmare button with its own background hovers in the button role's hot colour (not the
    -- alpha-0 accent's near-black ink); a polar-night one in the accent's ink
    local W3 = SC.open{ id = "TV3" }
    B.create{ id = "TV3b", label = "GO", style = { background = "dark" }, place = { screen = W3, corner = "top-left" }, onClick = T.rec("TV3b") }
    tick()
    local b3 = T.tagged("TV3b")
    ok(b3.content and T.near(b3.content[5], NMt.buttonFont.hot.r) and T.near(b3.content[6], NMt.buttonFont.hot.g),
        "review 1 nightmare: a button with its own background hovers in buttonFont.hot")
    ok(b3.labelLook and T.near(b3.labelLook[7], NMt.buttonFont.hot.r), "review 1 nightmare: its flat label's hover colour is buttonFont.hot too")
    SC.close(W3)
    -- review loop 1: a chipped checkbox (polar-night, keys) toggled shows its new tint at once (on: the accent)
    FO._input("keys")
    local W4 = SC.open{ id = "TV4", theme = "polar-night" }
    local L4 = LS.create{ id = "TV4l", place = { screen = W4, corner = "top-left" }, size = { 600, 300 } }
    local r4 = RS.create{ id = "TV4r", place = { list = L4 } }
    CK.create{ id = "TV4c", place = { row = r4 }, onChange = T.rec("TV4c") }
    tick()
    FO.focusOn(C.els["TV4c"])
    tick()
    local c4 = T.tagged("TV4c")
    ok(C.els["TV4c"].chipOn ~= nil and C.els["TV4c"].colorKey == "focus", "review 1 polar-night checkbox: chipped")
    T.fire(T.CLICK, c4)
    ok(CK.get(C.els["TV4c"].handle) == true and c4.content and T.near(c4.content[1], NU.color.accent.r) and T.near(c4.content[2], NU.color.accent.g),
        "review 1 polar-night checkbox: ticked while chipped, its icon at once in the on tint (the accent)")
    SC.close(W4)
    FO._input("mouse")
    WBL.Create = baseCreate
    X._resetSetters()
    FO._noChip = true
end

-- ---------------------------------------------------------------- UI design system story 1, review loop 2
-- An identical setStyle in a polar-night window is no change (its theme units compared, not nightmare's); an upper-case
-- role's text (title) shows upper case, body its own case; a tab bar's reset confirm in a polar-night window is Polar Night.
do
    T.restoreNightmare()
    local TABS = require("nucleus.ui.tabs")
    local W = SC.open{ id = "RL2", theme = "polar-night" }
    local h = X.create{ id = "rl2t", text = "hello There", place = { screen = W, corner = "top-left" }, style = { background = "dim", padding = "normal" } }
    tick()
    local el = C.els["rl2t"]
    ok(el.style.pad == theme.themes["polar-night"].padding.normal, "review 2: the text's padding in polar-night units", tostring(el.style.pad))
    X.setStyle(h, { background = "dim", padding = "normal" })
    local n0 = C.stats.uobjectCalls
    X.setStyle(h, { background = "dim", padding = "normal" })
    ok(C.stats.uobjectCalls == n0, "review 2: the same setStyle again in a polar-night window makes no UObject call (no restyle)")
    -- X._cased: the eyebrow role draws upper case, body its own case (story 18: polar-night's title and caption roles draw as written)
    X.setStyle(h, { font = "eyebrow" })
    tick()
    local w = T.tagged("rl2t")
    ok(w and w.text == "HELLO THERE", "review 2: style.font eyebrow shows the text upper case", tostring(w and w.text))
    X.setStyle(h, { font = "title" })
    tick()
    ok(w.text == "hello There", "story 18: style.font title in a polar-night window shows the text as written", tostring(w.text))
    X.setStyle(h, { font = "body" })
    tick()
    ok(w.text == "hello There", "review 2: back to body, the text in its own case", tostring(w.text))
    -- the #reset confirm in the bar's window's theme
    local bar = TABS.create{ id = "rl2b", place = { screen = W, corner = "top-right" }, tabs = { { id = "a", label = "A" }, { id = "b", label = "B" } },
        selected = "a", onSelect = function() end, onReset = function() end }
    local L = LS.create{ id = "rl2l", place = { screen = W, corner = "bottom-left" }, size = { 400, 200 } }
    local r = RS.create{ id = "rl2r", place = { list = L }, marker = true, onReset = function() end }
    B.create{ id = "rl2rb", label = "V", place = { row = r }, onClick = function() end }
    tick()
    RS.setMarker(r, true)
    TABS.reset(bar)
    ok(C.windows["#reset"] and C.windows["#reset"].open and C.windows["#reset"].theme == "polar-night",
        "review 2: a bar in a polar-night window opens its #reset confirm in polar-night", tostring(C.windows["#reset"] and C.windows["#reset"].theme))
    if C.windows["#reset"] and C.windows["#reset"].open then SC.close(C.windows["#reset"].handle) end
    SC.close(W)
    -- a polar-night window's key-hint bar: HI.heightOf is the bar (40) plus polar-night's gap (12), and the HintBox slot's top
    -- padding is that gap (CoreGen bakes 8)
    local HI = require("nucleus.ui.hints")
    local WBL = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
    local baseCreate = WBL.Create
    WBL.Create = function(self, world, c, owner)
        local w = baseCreate(self, world, c, owner)
        if w.__class == "WBP_NucleusScreen_C" and w.HintBox then
            w.HintBox.Slot = { SetPadding = function(sl, m) sl.pad = { m.Left, m.Top, m.Right, m.Bottom } end }
        end
        return w
    end
    local WH = SC.open{ id = "RL2H", theme = "polar-night" }
    HI.create{ id = "rl2h", place = { screen = WH }, items = { { key = "a", label = "SELECT" } } }
    tick()
    local NUh = theme.themes["polar-night"].hints
    local sw = T.screenOf("RL2H")
    ok(NUh.height == 40 and NUh.gap == 12 and HI.heightOf(C.windows["RL2H"]) == 52, "review 2: a polar-night window's hint bar takes 40 + 12", tostring(HI.heightOf(C.windows["RL2H"])))
    ok(sw and sw.HintBox.Slot.pad and sw.HintBox.Slot.pad[2] == 12, "review 2: the HintBox slot's top padding is polar-night's 12",
        tostring(sw and sw.HintBox.Slot.pad and sw.HintBox.Slot.pad[2]))
    SC.close(WH)
    WBL.Create = baseCreate
end

-- ---------------------------------------------------------------- UI design system story 50: the help line
-- A window opened with helpLine = true: a slot between Inner and HintBox, fixed height, showing the help of the row holding
-- focus (keys) or under the pointer (mouse); an empty line for a row without help; a long text cut with "..." in the same
-- slot; setHelp live; the bad shapes. The game-screen side (a hint bar's line, the rows' "?") is likerow_test's. The
-- in-game proof is the help scenario.
do
    local HL = require("nucleus.ui.help")
    local HI = require("nucleus.ui.hints")
    local WBL = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
    local baseCreate = WBL.Create
    local cardBox
    local HL50failAdd = false
    WBL.Create = function(self, world, c, owner)
        local w = baseCreate(self, world, c, owner)
        if w.__class == "WBP_NucleusScreen_C" and w.HintBox then
            cardBox = newBox("VerticalBox", w.__path .. ".WidgetTree.CardBox")
            function cardBox:RemoveChild(c2)
                for i, x in ipairs(self.children) do if x == c2 then table.remove(self.children, i) break end end
                c2.parent = nil
            end
            local baseAdd = cardBox.AddChild
            function cardBox:AddChild(c2) if HL50failAdd and tostring(c2.__path):find("HelpBox_", 1, true) then error("boom", 0) end return baseAdd(self, c2) end
            w.CardBox = cardBox
            w.HintBox.Slot = boxSlot()
            w.HintBox.parent = cardBox
            table.insert(cardBox.children, w.HintBox)
        end
        return w
    end
    local made = {}
    local oldSCO = StaticConstructObject
    cls("/Script/UMG.SizeBox", "SizeBox")
    cls("/Script/UMG.TextBlock", "TextBlock")
    function StaticConstructObject(c, outer, name)
        local kind = c.__isClass
        local w = widget(kind, "/Engine/Transient." .. tostring(name))
        w.children = {}
        function w:AddChild(x) x.parent = self; x.Slot = boxSlot(); table.insert(self.children, x); return x.Slot end
        function w:SetHeightOverride(v) self.ho = v end
        function w:SetWidthOverride(v) self.wo = v end
        function w:SetClipping(v) self.clip = v end
        function w:SetMaxDesiredWidth(v) self.maxW = v end
        function w:SetFont(f) self.font = f end
        function w:SetColorAndOpacity(col) self.color = col end
        function w:SetJustification(j) self.just = j end
        function w:SetAutoWrapText(v) self.wrap = v end
        function w:SetText(t) self.text = t.s end
        made[kind] = w
        return w
    end
    local thN = theme.themes.nightmare.help
    local thP = theme.themes["polar-night"].help
    ok(thN.lines == 1 and thP.lines == 1 and thN.height == thN.lineH + 2 * thN.padY and thP.height == thP.lineH + 2 * thP.padY and thN.padY > 0,
        "50 theme: both themes have a help slot of one line plus padding (design language story 2, DESIGN C36)")

    FO._input("keys")
    local W = SC.open{ id = "HL50", helpLine = true }
    local rec = C.windows["HL50"]
    local sw = T.screenOf("HL50")
    local box, text = made.SizeBox, made.TextBlock
    ok(rec.helpLine == true and box and text and box.ho == thN.height and text.wrap == true and box.clip == 1,
        "50 window: the slot is a SizeBox of the theme's height holding one wrapping TextBlock", tostring(box and box.ho))
    ok(cardBox.children[#cardBox.children] == sw.HintBox and cardBox.children[#cardBox.children - 1] == box,
        "50 window: the slot sits between the content and the hint bar")
    ok(HL.heightOf(rec) == thN.height + thN.gap, "50 window: it reserves the slot and its gap", tostring(HL.heightOf(rec)))
    local r1 = RS.create{ id = "hl50r1", place = { screen = W, corner = "top-left" }, help = "First help" }
    B.create{ id = "hl50b1", label = "A", place = { row = r1 }, onClick = function() end }
    local r2 = RS.create{ id = "hl50r2", place = { screen = W, corner = "top-left" }, help = { en = "Help two", de = "Hilfe zwei" } }
    B.create{ id = "hl50b2", label = "B", place = { row = r2 }, onClick = function() end }
    local r3 = RS.create{ id = "hl50r3", place = { screen = W, corner = "top-left" } }
    local b3 = B.create{ id = "hl50b3", label = "C", place = { row = r3 }, onClick = function() end }
    tick()
    ok(SC.focus(C.els["hl50b1"].handle) == true and text.text == "First help", "50 focus: the focused row's help shows", tostring(text.text))
    ok(SC.focus(C.els["hl50b2"].handle) == true and text.text == "Help two", "50 focus: moving focus changes the text", tostring(text.text))
    ok(SC.focus(b3) == true and text.text == "", "50 none: a row without help empties the line", tostring(text.text))
    ok(box.ho == thN.height, "50 none: the slot keeps its height")
    SC.focus(C.els["hl50b1"].handle)
    ok(text.text == "First help", "50 focus: back on the first row")
    FO._input("mouse")
    ok(text.text == "", "50 mouse mode: nothing under the pointer, an empty line (the focused row alone doesn't show)", tostring(text.text))
    FO._input("keys")
    ok(text.text == "First help", "50 keys mode: the focused row shows again", tostring(text.text))
    RS.setHelp(r1, "Live edit")
    ok(text.text == "Live edit", "50 setHelp: a plain row's help updates the line", tostring(text.text))
    RS.setHelp(r1, nil)
    ok(text.text == "", "50 setHelp(nil): the line empties")
    local long = string.rep("word ", 100):sub(1, 500)
    RS.setHelp(r1, long)
    local lines = 1
    for _ in tostring(text.text):gmatch("\n") do lines = lines + 1 end
    ok(lines == 1 and tostring(text.text):sub(-7) == "\u{2026}more" and box.ho == thN.height,
        "50 long: one line, ending in \u{2026}more, the slot's height unchanged", tostring(text.text))
    SC.close(W)
    ok(made.TextBlock ~= nil and rec.helpParts == nil, "50 close: the line's handles are freed")
    C.windowOf[rec.handle] = nil; C.windows["HL50"] = nil -- the window ids count toward the cap of 64

    -- only the top window's line is live: a covered window's line is not updated
    do
        -- the file is at the cap of 64 window ids: two closed records are set aside for this block and put back after it
        local aside = {}
        for id, r in pairs(C.windows) do
            if #aside < 2 and not r.open and not r.internal and id ~= "HL50y" then aside[#aside + 1] = { id, r }; end
        end
        for _, a in ipairs(aside) do C.windows[a[1]] = nil end
        local WA = SC.open{ id = "HL50a", helpLine = true }
        local ra = C.windows["HL50a"]
        local rA = RS.create{ id = "hl50ar", place = { screen = WA, corner = "top-left" }, help = "A help" }
        B.create{ id = "hl50ab", label = "A", place = { row = rA }, onClick = function() end }
        tick()
        SC.focus(C.els["hl50ab"].handle)
        local ta = C.deref(ra.helpParts.text)
        ok(ta.text == "A help", "50 top: the only window's line shows its row's help", tostring(ta.text))
        local WB = SC.open{ id = "HL50b", helpLine = true }
        tick()
        RS.setHelp(rA, "A changed")
        ok(ta.text == "A help", "50 top: a covered window's line is not updated", tostring(ta.text))
        SC.close(WB)
        tick()
        FO._helpUpdate(ra)
        ok(ta.text == "A changed", "50 top: uncovered again, its line follows", tostring(ta.text))
        SC.close(WA)
        for _, id in ipairs({ "HL50a", "HL50b" }) do
            local r = C.windows[id]
            if r then C.windowOf[r.handle] = nil; C.windows[id] = nil end
        end
        -- a failure while the slot is added puts the key-hint bar back and leaves no parts
        HL50failAdd = true
        local WF = SC.open{ id = "HL50f", helpLine = true }
        local rf = C.windows["HL50f"]
        local swf = T.screenOf("HL50f")
        ok(rf.helpParts == nil and swf.HintBox.parent == cardBox and cardBox.children[#cardBox.children] == swf.HintBox,
            "50 attach: a failure after the hint bar was taken out puts it back and leaves no help parts")
        HL50failAdd = false
        SC.close(WF)
        do local r = C.windows["HL50f"] if r then C.windowOf[r.handle] = nil; C.windows["HL50f"] = nil end end
        for _, a in ipairs(aside) do C.windows[a[1]] = a[2] end
    end

    -- a game bar's line (the panel's Layers overlay, its HBox and VBox slots padded to make room)
    local layers = newBox("Overlay", "/Engine/Transient.Layers50")
    local hb, vb = newBox("HorizontalBox", "/Engine/Transient.HB50", true), newBox("VerticalBox", "/Engine/Transient.VB50")
    layers:AddChild(hb); layers:AddChild(vb)
    local pw = widget("WBP_NucleusPanel_C", "/Engine/Transient.Panel50")
    pw.HBox, pw.VBox = hb, vb
    local bar = { id = "g50", game = true }
    local thg = theme.themes.nightmare
    HL.attachGame(bar, pw, thg, 0)
    local gbox, gtext = made.SizeBox, made.TextBlock
    ok(#layers.children == 3 and layers.children[3] == gbox and gbox.ho == thN.height and gbox.maxW == HL.GAME_MAX_DESIRED and gbox.Slot.VerticalAlignment == 1,
        "50 game: the slot is added to the panel's overlay, top aligned, fixed height", tostring(#layers.children))
    ok(hb.Slot.Padding.Top == 0 and vb.Slot.Padding.Top == 0 and gbox.Slot.Padding.Top == -(thN.height + thN.gap),
        "52 game: the hints and the rule layer keep their padding (the panel's size never grows), the line sits above the panel (negative top padding)")
    HL.attachGame(bar, pw, thg, 20)
    ok(#layers.children == 3 and hb.Slot.Padding.Top == 20 and vb.Slot.Padding.Top == 0 and gbox.Slot.Padding.Top == -(thN.height + thN.gap),
        "52 game: built again: one slot, the rule's own padding kept (ruleExtra), no extra room made")
    HL.gameShow(bar, thg, "game help")
    ok(gtext.text == "game help" and gbox.ho == thN.height, "50 game: the text shows, the slot unchanged")
    HL.gameShow(bar, thg, string.rep("long ", 200))
    ok(gtext.text:sub(-7) == "\u{2026}more" and gbox.ho == thN.height, "50 game: a long text is cut to one line", gtext.text)
    HL.gameShow(bar, thg, nil)
    ok(gtext.text == "", "50 game: no text empties the line")
    -- design language story 47: a theme change keeps the box, and the text takes the new theme's colour
    do
        local thp = theme.themes["polar-night"]
        HL.attachGame(bar, pw, thp, 0)
        local got, want = gtext.color and gtext.color.SpecifiedColor, thp.color.text
        ok(made.TextBlock == gtext and got and got.R == want.r and got.G == want.g and got.B == want.b,
            "47 game: built again in another theme: the same text, in that theme's text colour")
        HL.attachGame(bar, pw, thg, 0)
    end
    -- story 71: the bar outlives the panel; a box that still resolves but hangs in another panel's layers is not reused
    do
        local oldBox = bar.helpParts.box
        local layers2 = newBox("Overlay", "/Engine/Transient.Layers71")
        local hb2, vb2 = newBox("HorizontalBox", "/Engine/Transient.HB71", true), newBox("VerticalBox", "/Engine/Transient.VB71")
        layers2:AddChild(hb2); layers2:AddChild(vb2)
        local pw2 = widget("WBP_NucleusPanel_C", "/Engine/Transient.Panel71")
        pw2.HBox, pw2.VBox = hb2, vb2
        HL.attachGame(bar, pw2, thg, 0)
        local nbox = made.SizeBox
        ok(nbox ~= gbox and #layers2.children == 3 and layers2.children[3] == nbox and bar.helpParts.box ~= oldBox,
            "71 game: a box left in the old panel's layers is not reused: new parts in the new layers", tostring(#layers2.children))
        HL.attachGame(bar, pw2, thg, 0)
        ok(made.SizeBox == nbox and #layers2.children == 3, "71 game: the box in this panel's layers is reused (one slot)", tostring(#layers2.children))
        local was = bar.helpParts.box
        local boom = widget("SizeBox", "/Engine/Transient.Boom71")
        function boom:GetParent() error("0x18: parent read", 0) end
        local okS = HL._inLayers(boom, layers2)
        ok(okS == false, "71 game: a parent that cannot be read is not this panel's layers")
        ok(HL._inLayers(nbox, layers2) and not HL._inLayers(nbox, layers) and bar.helpParts.box == was, "71 game: _inLayers tells the layers apart")
    end
    HL.freeGame(bar)
    ok(bar.helpParts == nil, "50 game: freed")
    HL.gameShow(bar, thg, "x")
    ok(true, "50 game: showing without parts does nothing")
    HL.lines["createServer"] = true
    ok(HL.hostHasLine("createServer") and not HL.hostHasLine("menu") and not HL.hostHasLine(5), "50 game: hostHasLine")
    HL.lines["createServer"] = nil

    -- the bad shapes
    local SO = "nucleus.ui.screen.open: "
    raises(function() SC.open{ id = "HL50x", helpLine = 1 } end, SO .. "helpLine must be a boolean or nil, got 1", "50 bad: helpLine a number")
    raises(function() SC.open{ id = "HL50x", helpLine = "yes" } end, SO .. "helpLine must be a boolean or nil, got 'yes'", "50 bad: helpLine a string")
    local W2 = SC.open{ id = "HL50y" }
    raises(function() HI.create{ id = "hl50h", place = { screen = W2 }, helpLine = true } end,
        "nucleus.ui.hints.create: helpLine is for a game screen's bar (a window's line is screen.open's helpLine = true)", "50 bad: helpLine on a window's bar")
    raises(function() HI.create{ id = "hl50h", place = { host = "createServer", container = "VerticalBox_202", at = "end" }, items = {}, back = function() end, helpLine = 1 } end,
        "nucleus.ui.hints.create: helpLine must be a boolean or nil, got 1", "50 bad: helpLine a number on a game bar")
    raises(function() RS.create{ id = "hl50q", place = { screen = W2, corner = "top-left" }, questionMark = true } end,
        "nucleus.ui.row.create: questionMark needs like = <game row name> (a game-style row)", "50 bad: questionMark without like")
    raises(function() RS.create{ id = "hl50q", place = { screen = W2, corner = "top-left" }, like = "Overlay_28", questionMark = 1 } end,
        "nucleus.ui.row.create: questionMark must be a boolean or nil, got 1", "50 bad: questionMark a number")
    raises(function() RS.create{ id = "hl50q", place = { screen = W2, corner = "top-left" }, help = 5 } end,
        "nucleus.ui.row.create: help must be a string or a table of strings by language", "50 bad: help a number on a plain row")
    ok(C.els["hl50q"] == nil, "50 bad: nothing created")
    SC.close(W2)
    for _, id in ipairs({ "HL50", "HL50y" }) do -- the window ids count toward the cap of 64
        local r = C.windows[id]
        if r then C.windowOf[r.handle] = nil; C.windows[id] = nil end
    end
    WBL.Create = baseCreate
    StaticConstructObject = oldSCO
end

-- pure: the pick, the cut, the game input mode
do
    local HL = require("nucleus.ui.help")
    local A1, B1 = { id = "a" }, { id = "b" }
    ok(HL.pick("keys", A1, B1) == A1, "50 pick: keys mode, focus wins over the pointer")
    ok(HL.pick("keys", nil, B1) == B1, "50 pick: keys mode, no focused row: the pointer's")
    ok(HL.pick("mouse", A1, B1) == B1, "50 pick: mouse mode follows the pointer")
    ok(HL.pick("mouse", A1, nil) == nil and HL.pick("keys", nil, nil) == nil, "50 pick: neither: none")
    ok(HL.text(nil) == "" and HL.text({}) == "" and HL.text({ help = { en = "x" } }) == "x", "50 text: none is empty")
    ok(HL.fit("short text", 2, 400, 16) == "short text", "50 fit: a short text is unchanged")
    local long = string.rep("lorem ipsum ", 60)
    local cut = HL.fit(long, 2, 400, 16)
    local n = 1 for _ in cut:gmatch("\n") do n = n + 1 end
    ok(n == 2 and cut:sub(-3) == "..." and #cut < #long, "50 fit: over two lines: two lines, an ellipsis", cut)
    ok(HL.fit("a\nb\nc\nd", 2, 400, 16) == "a\nb...", "50 fit: explicit line breaks count", HL.fit("a\nb\nc\nd", 2, 400, 16))
    ok(HL.fit(string.rep("x", 400), 2, 400, 16):sub(-3) == "...", "50 fit: one very long word is cut")
    ok(HL.fit(string.rep("\u{00e9}", 400), 2, 400, 16):sub(-3) == "..." and utf8.len(HL.fit(string.rep("\u{00e9}", 400), 2, 400, 16)) ~= nil, "50 fit: UTF-8 stays valid")
    ok(HL.fit("a\nb\n", 2, 400, 16) == "a\nb" and HL.fit("a\nb\n\n\n", 2, 400, 16) == "a\nb" and HL.fit("\n\n", 2, 400, 16) == "",
        "50 fit: trailing newlines are no extra lines")
    ok(HL.fit(nil, 2, 400, 16) == "" and HL.fit(5, 2, 400, 16) == "" and HL.fit("", 2, 400, 16) == "", "50 fit: no text is empty")
    ok(HL.fit("ok", nil, nil, nil) == "ok" and HL.fit("ok", -3, 0, 0) == "ok", "50 fit: bad numbers don't raise")
    local st = {}
    ok(HL.gameMode(st, A1, nil, "keys") == "keys", "50 game mode: keys at the start")
    ok(HL.gameMode(st, A1, B1, "keys") == "mouse", "50 game mode: a pointer that arrives on a row means the mouse")
    ok(HL.gameMode(st, A1, B1, "keys") == "mouse", "50 game mode: and stays")
    ok(HL.gameMode(st, B1, B1, "keys") == "keys", "50 game mode: focus changing (a click or a key) means keys again")
end

-- ---------------------------------------------------------------- UI design system story 2 (CAP-7)
-- One window with a list (a row with a button, a checkbox and a choice), a tab bar: in nightmare the Settings
-- scrollbar, the worn-panel card, 9-slice strips, the texture arrows collapsed at the ends, the click sound; reopened
-- in polar-night: the flat card (SetCardSolid), the glyphs (SetArrowGlyphs) dimmed at the ends, its own scrollbar, the same
-- sound; an old pak without the story 2 setters keeps today's look with one WARN.
do
    T.restoreNightmare()
    FO._noChip = false
    X._resetSetters()
    C.forgetWarning("theme setters")
    local CB = require("nucleus.ui.checkbox")
    local TABS = require("nucleus.ui.tabs")
    local NM, NU = theme.themes.nightmare, theme.themes["polar-night"]
    local PANEL = F.assets["/Game/Graphics/MainMenu/Styles/Remaster/M_NN_WornPanel1.M_NN_WornPanel1"]
    local LEFT = F.assets["/Game/Graphics/MainMenu/Components/textures/arrow_left.arrow_left"]
    local RIGHT = F.assets["/Game/Graphics/MainMenu/Components/textures/arrow_right.arrow_right"]
    local CLICK = F.assets["/Game/Hyper/ResourcePack/Sounds/UI_Sounds/mouse_click_pressed.mouse_click_pressed"]
    -- the fakes: a choice's SetArrows collapses an off arrow while SetEndMode(true) (as the Blueprint); old = an old pak
    local old = false
    local WBL = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
    local baseCreate = WBL.Create
    WBL.Create = function(self, world, c, owner)
        local w = baseCreate(self, world, c, owner)
        if w.__class == "WBP_NucleusChoice_C" then
            local sa = w.SetArrows
            function w:SetArrows(p, n, ...)
                self.prevVis = (p or not self.endMode) and "Visible" or "Collapsed"
                self.nextVis = (n or not self.endMode) and "Visible" or "Collapsed"
                return sa(self, p, n, ...)
            end
        end
        if old then
            for _, k in ipairs({ "SetBackgroundBox", "SetMaterialsBox", "SetScrollLook", "SetSounds", "SetArrowTextures", "SetArrowGlyphs",
                "SetEndMode", "SetValuePadding", "SetCardBox", "SetCardSolid" }) do w[k] = nil end
        end
        return w
    end
    -- window ids of earlier blocks (a mod has at most 64): S2 = TV, S3 = TV2, S4 = TV3
    local WIN = { S2 = "TV", S3 = "TV2", S4 = "TV3" }
    local function build(id, th)
        local W = SC.open{ id = WIN[id], theme = th }
        local L = LS.create{ id = id .. "l", place = { screen = W, corner = "top-left" }, size = { 600, 200 } }
        local r = RS.create{ id = id .. "r", place = { list = L } }
        B.create{ id = id .. "b", label = "GO", place = { row = r }, onClick = T.rec(id .. "b") }
        CB.create{ id = id .. "cb", checked = false, place = { row = r }, onChange = T.rec(id .. "cb") }
        local chh = CH.create{ id = id .. "ch", options = { "A", "B", "C" }, selected = 1, place = { row = r }, onChange = T.rec(id .. "ch") }
        TABS.create{ id = id .. "t", place = { screen = W, corner = "top-right" }, tabs = { { id = "a", label = "A" }, { id = "b", label = "B" } },
            selected = "a", onSelect = function() end }
        tick()
        tick()
        return W, chh
    end
    local W, chh = build("S2", "nightmare")
    local sw = T.screenOf("TV")
    local lw, rw, bw, cbw, cw = T.tagged("S2l"), T.tagged("S2r"), T.tagged("S2b"), T.tagged("S2cb"), T.tagged("S2ch")
    -- G2: the worn panel as a Box 128 x 128, margin 0.22, white
    ok(sw and sw.cardBox and sw.cardBox[1] == PANEL and sw.cardBox[6] == 128 and sw.cardBox[7] == 128 and T.near(sw.cardBox[8], 0.22)
        and C.windows["TV"].cardLook == "box", "story 2 nightmare: the card is M_NN_WornPanel1, a Box 128 x 128, margin 0.22")
    -- G1: the Settings scrollbar
    local s, sl = NM.scroll, lw.scrollLook
    ok(sl and T.near(sl[1], s.track.r) and T.near(sl[4], 0.35) and T.near(sl[8], 0.70) and T.near(sl[12], 0.90) and T.near(sl[16], 1.0)
        and T.near(sl[20], 0.15) and sl[21] == 4 and sl[22] == 5 and sl[23] == 1,
        "story 2 nightmare: the list's scrollbar is Settings' (faint track, thumb 0.70 / 0.90 / 1.0, outline 0.15, thickness 5)")
    -- G3: the row's strip, the button's faces and the checkbox are 9-slice Boxes 128 x 44, margin 0.24
    ok(rw.box and rw.box[1] == 128 and rw.box[2] == 44 and T.near(rw.box[3], 0.24) and rw.mat == T.STRIP,
        "story 2 nightmare: the row's worn strip is a Box 128 x 44, margin 0.24")
    ok(bw.matBox and bw.matBox[1] == 128 and bw.matBox[2] == 44 and T.near(bw.matBox[3], 0.24) and bw.mats[1] == T.STRIP and bw.mats[2] == T.SEL,
        "story 2 nightmare: the button's strip and selection are Boxes 128 x 44, margin 0.24")
    -- G4: texture arrows, collapsed at index 1; the value padded 12/0/12/0 on no background
    local ch = NM.choice
    ok(cw.arrowTex and cw.arrowTex[1] == LEFT and cw.arrowTex[2] == RIGHT and cw.arrowTex[3] == 14 and T.near(cw.arrowTex[4], 27.57)
        and T.near(cw.arrowTex[8], 0.72) and T.near(cw.arrowTex[9], 1.0) and T.near(cw.arrowTex[10], 0.9) and cw.arrowTex[11] == 6
        and cw.arrowTex[12] == 4 and cw.arrowTex[15] == 5 and cw.arrowTex[16] == 3 and C.els["S2ch"].arrowsDrawn == "texture",
        "story 2 nightmare: the choice's arrows are arrow_left / arrow_right, 14 x 27.57, alpha 0.72 / 1.0 / 0.9, padding 6/4 (pressed 6/5/6/3)")
    ok(cw.endMode == true and cw.arrows[1] == false and cw.prevVis == "Collapsed" and cw.nextVis == "Visible",
        "story 2 nightmare: at index 1 SetEndMode(true) and the left arrow is Collapsed, the right one shown")
    ok(cw.valuePad and cw.valuePad[1] == 12 and cw.valuePad[2] == 0 and cw.valuePad[3] == 12 and cw.matTint and cw.matTint[4] == ch.valueTint.a,
        "story 2 nightmare: the value padded 12/0/12/0 on no background (valueTint alpha 0)")
    ok(cw.arrowTints == nil, "story 2 nightmare: no SetArrowTints over the texture arrows")
    CH.set(chh, 2)
    ok(cw.prevVis == "Visible" and cw.nextVis == "Visible", "story 2 nightmare: in the middle both arrows are shown")
    CH.set(chh, 1)
    CH.setEnabled(chh, false)
    ok(cw.endMode == false and cw.prevVis == "Visible" and cw.nextVis == "Visible",
        "story 2 nightmare: a disabled choice keeps both arrows in place, not collapsed (they draw nothing: no Disabled texture, as the game's), SetEndMode(false)")
    CH.setEnabled(chh, true)
    ok(cw.endMode == true and cw.prevVis == "Collapsed" and cw.nextVis == "Visible", "story 2 nightmare: enabled again, the end arrow collapses again")
    CH.set(chh, 2)
    -- G13: the pressed sound on the button, the checkbox, the choice's arrows and the tabs; no hovered sound
    local tw = nil
    for _, it in ipairs(C.els["S2t"].items or {}) do if it.ref then local okD, o = pcall(C.deref, it.ref) if okD then tw = o end end end
    ok(bw.sounds and bw.sounds[1] == CLICK and bw.sounds[2] == nil and cbw.sounds and cbw.sounds[1] == CLICK and cw.sounds and cw.sounds[1] == CLICK
        and tw and tw.sounds and tw.sounds[1] == CLICK,
        "story 2 nightmare: mouse_click_pressed on the button, the checkbox, the choice's arrows and a tab; no hovered sound")
    local n0 = bw.soundCalls
    X.KIND.button.style(C.els["S2b"], bw, false)
    ok(bw.soundCalls == n0, "story 2: a re-style in the same theme sets no sound again (SetSounds keeps it through every face)")
    SC.close(W)
    -- the same window reopened in polar-night: every look its own
    SC.open{ id = "TV", theme = "polar-night" }
    tick()
    tick()
    sw = T.screenOf("TV")
    lw, rw, bw, cw = T.tagged("S2l"), T.tagged("S2r"), T.tagged("S2b"), T.tagged("S2ch")
    local pc = NU.color.panel
    ok(sw.cardSolid and T.near(sw.cardSolid[1], pc.r) and T.near(sw.cardSolid[4], pc.a) and sw.cardBox == nil and C.windows["TV"].cardLook == "solid",
        "story 2 polar-night reopen: SetCardSolid, the flat panel colour")
    ok(cw.arrowsDrawn == "glyph" and (cw.glyphCalls or 0) >= 1 and cw.endMode == false and C.els["S2ch"].arrowsDrawn == "glyph",
        "story 2 polar-night reopen: SetArrowGlyphs, SetEndMode(false)")
    CH.set(chh, 1)
    ok(cw.arrows[1] == false and cw.prevVis == "Visible", "story 2 polar-night: at index 1 the left arrow is dimmed, not collapsed")
    local u = NU.scroll
    sl = lw.scrollLook
    ok(sl and sl[4] == 0 and T.near(sl[5], u.thumb.r) and T.near(sl[13], NU.color.accent.r) and sl[20] == 0 and sl[22] == 4 and sl[23] == 0,
        "story 2 polar-night: a flat 4-unit thumb (divider, dragged the accent), no track, no outline, no end images")
    ok(rw.box == nil, "story 2 polar-night reopen: no Box (the flat row)")
    ok(bw.sounds and bw.sounds[1] == CLICK, "story 2 polar-night: the same pressed sound")
    SC.close(C.windows["TV"].handle)
    -- an old pak: one WARN for the theme setters, today's look (SetBackgroundMaterial, SetMaterials, the card's colour)
    old = true
    X._resetSetters()
    C.forgetWarning("theme setters")
    local w0 = countLogs("theme setter ")
    local W3 = build("S3", "nightmare")
    local s3, r3, b3 = T.screenOf("TV2"), T.tagged("S3r"), T.tagged("S3b")
    ok(countLogs("theme setter ") == w0 + 1, "story 2 old pak: one theme setters WARN", countLogs("theme setter ") - w0)
    ok(r3.mat == T.STRIP and r3.box == nil and b3.mats and b3.mats[1] == T.STRIP and b3.matBox == nil,
        "story 2 old pak: SetBackgroundMaterial and SetMaterials keep the stretched strip")
    ok(s3.Card.color and T.near(s3.Card.color.A, NM.color.panel.a) and C.windows["TV2"].cardLook == "color",
        "story 2 old pak: the card keeps its flat colour (SetBrushColor)")
    ok(T.tagged("S3ch").arrowTex == nil and C.els["S3ch"].arrowsDrawn == "glyph", "story 2 old pak: the choice keeps its < > arrows")
    SC.close(W3)
    old = false
    X._resetSetters()
    C.forgetWarning("theme setters")
    -- an arrow texture that can't be loaded: that choice keeps the glyphs, one WARN for the asset
    F.missing["/Game/Graphics/MainMenu/Components/textures/arrow_left.arrow_left"] = true
    require("nucleus.ui.assets")._reset() -- the cache forgets the texture (as after a map change)
    local wa = countLogs("arrow_left")
    local W4 = build("S4", "nightmare")
    ok(T.tagged("S4ch").endMode ~= true and T.tagged("S4ch").prevVis ~= "Collapsed",
        "story 2: arrow_left missing: the glyphs stay dimmed at the ends (no SetEndMode(true), not collapsed)")
    ok(T.tagged("S4ch").arrowTex == nil and C.els["S4ch"].arrowsDrawn == "glyph" and countLogs("arrow_left") == wa + 1,
        "story 2: arrow_left missing: the choice keeps the < > glyphs, one WARN for the asset", countLogs("arrow_left") - wa)
    SC.close(W4)
    F.missing["/Game/Graphics/MainMenu/Components/textures/arrow_left.arrow_left"] = nil
    -- the worn panel that can't be loaded: the flat card in color.panel (SetCardSolid), one WARN for the asset
    F.missing["/Game/Graphics/MainMenu/Styles/Remaster/M_NN_WornPanel1.M_NN_WornPanel1"] = true
    require("nucleus.ui.assets")._reset()
    local wp = countLogs("M_NN_WornPanel1")
    local W5 = SC.open{ id = "TV", theme = "nightmare" }
    tick()
    local s5 = T.screenOf("TV")
    ok(s5.cardSolid and T.near(s5.cardSolid[4], NM.color.panel.a) and s5.cardBox == nil and countLogs("M_NN_WornPanel1") == wp + 1,
        "story 2: M_NN_WornPanel1 missing: the flat card in color.panel, one WARN for the asset", countLogs("M_NN_WornPanel1") - wp)
    SC.close(W5)
    F.missing["/Game/Graphics/MainMenu/Styles/Remaster/M_NN_WornPanel1.M_NN_WornPanel1"] = nil
    -- Inside core's dispatch (as a dependent's click) with nothing cached: the flat card, the glyph arrows and no sound
    -- now; the next UI tick puts the worn panel, the arrow textures and the click sound on, and the button's icon retry
    -- queued with its sound still runs (I._laterAlso keeps both)
    require("nucleus.ui.assets")._reset()
    C.inDispatch = 1
    local W6 = SC.open{ id = "TV", theme = "nightmare" }
    local h6 = CH.create{ id = "S6ch", options = { "A", "B" }, selected = 1, place = { screen = W6, corner = "top-left" }, onChange = T.rec("S6ch") }
    B.create{ id = "S6b", label = "GO", icon = { icon = "gear" }, iconSize = 28, place = { screen = W6, corner = "top-right" }, onClick = T.rec("S6b") }
    tick()
    C.inDispatch = 0
    local s6, c6, b6 = T.screenOf("TV"), T.tagged("S6ch"), T.tagged("S6b")
    ok(s6 and s6.cardBox == nil and s6.cardSolid ~= nil and c6 and c6.arrowTex == nil and C.els["S6ch"].arrowsDrawn == "glyph"
        and b6 and b6.sounds == nil and b6.icon == nil and c6.sounds == nil,
        "story 2 in a hook, nothing cached: the flat card, the glyph arrows, no sound and no icon yet")
    tick()
    ok(s6.cardBox and s6.cardBox[1] == PANEL, "story 2 the next UI tick: the worn panel (cardLater)")
    ok(c6.arrowTex and c6.arrowTex[1] == LEFT and C.els["S6ch"].arrowsDrawn == "texture" and c6.sounds and c6.sounds[1] == CLICK,
        "story 2 the next UI tick: the choice's arrow textures and click sound (fidelityLater)")
    ok(b6.sounds and b6.sounds[1] == CLICK and b6.icon ~= nil, "story 2 the next UI tick: the button's click sound and its icon (both queued, I._laterAlso)")
    CH.remove(h6)
    SC.close(W6)
    WBL.Create = baseCreate
end

-- ---------------------------------------------------------------- UI design system story 3 (CAP-2, CAP-3)
-- The standard panel on the fake engine (title block, card top, body sizes and overflow, the areas, the default
-- footer, ESC), and the component rules: the band only on list and grip rows, no strip on a layout row, the hover
-- redirect, the text box underline, the icon-only hint's box, focus scrolled into the panel body, and bad input.
do
    T.restoreNightmare()
    FO._noChip = false
    X._resetSetters()
    C.forgetWarning("theme setters")
    local TABS = require("nucleus.ui.tabs")
    local HI = require("nucleus.ui.hints")
    local NO = require("nucleus.ui.notice")
    local TBm = require("nucleus.ui.textbox")
    local NU = theme.themes["polar-night"]
    local WBL = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
    local baseCreate = WBL.Create
    WBL.Create = function(self, world, c, owner)
        local w = baseCreate(self, world, c, owner)
        if w.__class == "WBP_NucleusScreen_C" then
            w.panelCalls = {}
            function w:SetPanelMode(on) self.panelMode = on; self.panelCalls[#self.panelCalls + 1] = "mode" end
            function w:SetTitleBlock(...) self.titleBlock = { ... } end
            function w:SetCardTop(top, h) self.cardTop = { top, h } end
            function w:SetTabBar(...) self.tabBar = { ... } end
            function w:ScrollIntoView(x) self.scrolled = (self.scrolled or 0) + 1; self.scrolledTo = x end
            w.TitleBlock = T.inner(1)
            w.TitleBlock.__alive = true
            function w.TitleBlock:GetDesiredSize() return vec(300, 96) end
            w.Eyebrow, w.Title = T.inner(1), T.inner(1)
            function w.Eyebrow:SetFont(f) self.font = f end
            function w.Title:SetFont(f) self.font = f end
            w.TabArea, w.TabRule = T.inner(1), T.inner(1)
            -- design language story 2: the zone faces and rules
            for _, n in ipairs({ "TabFace", "FooterBox", "FooterFace", "FooterRule", "HintRule" }) do
                w[n] = T.inner(1)
                w[n].__name = n
                w[n].SetColorAndOpacity = function(self, c) self.color = c end
            end
            w.HintRow = { Slot = { SetPadding = function(s, p) s.pad = p end } }
            w.TabRow = newBox("HorizontalBox", w.__path .. ".WidgetTree.TabRow", true)
            w.TabRow.__name = "TabRow"
            w.BannerArea = newBox("VerticalBox", w.__path .. ".WidgetTree.BannerArea", false)
            w.BannerArea.__name = "BannerArea"
            w.BannerArea.vis = 1
            local sv = w.BannerArea.SetVisibility
            function w.BannerArea:SetVisibility(v) sv(self, v) end
            w.BodyBox = T.inner(1)
            w.Body = { SetAlwaysShowScrollbar = function(s, v) s.always = v end }
            w.Inner.SetWidthOverride = function(s, v) s.w = v; s.calls = (s.calls or 0) + 1 end
        end
        return w
    end
    local closed = {}
    local wt = SC.watch(function(_, info) if info.event == "closed" then closed[#closed + 1] = info.id .. ":" .. tostring(info.reason) end end)
    T.vp = { w = 1920, h = 1080, scale = 1 }
    -- a polar-night panel with an eyebrow
    local W = SC.open{ id = "TV", theme = "polar-night", title = "Mods", eyebrow = "Nucleus" }
    tick()
    local sw = T.screenOf("TV")
    local rec = C.windows["TV"]
    ok(sw.panelMode == true and rec.panelOn == true, "story 3 panel: SetPanelMode(true) on a window opened with a title")
    local tb = sw.titleBlock or {}
    ok(tb[1] == "NUCLEUS" and tb[2] == "Mods" and tb[4] == NU.type.eyebrow.size and tb[10] == NU.type.windowTitle.size
        and tb[15] == 72 and tb[16] == 42 and tb[17] == NU.panel.eyebrowGap, "story 3 panel: the title block in the eyebrow and windowTitle roles at 72,42 (eyebrow upper case, title as written)",
        table.concat({ tostring(tb[1]), tostring(tb[2]), tostring(tb[15]), tostring(tb[16]) }, ","))
    ok(sw.Title.font and sw.Title.font.LetterSpacing == NU.type.windowTitle.tracking, "story 3 panel: the title's tracking through its own SetFont")
    ok(sw.tabBar and sw.tabBar[1] == 78 and T.near(sw.tabBar[2], NU.color.divider.r) and sw.tabBar[6] == 1, "story 3 panel: the top bar 78 high, its rule 1 unit in color.divider")
    ok(sw.cardTop and sw.cardTop[1] == 42 + 96 + 30, "story 3 panel: the card's top = the title block's bottom + 30", sw.cardTop and sw.cardTop[1])
    local card = SC.stats().card
    ok(card.panel and card.innerW == 1500 - 2 * NU.window.padding, "story 3 panel: the card 1500 wide (its inner width less the padding)", card.innerW)
    local hintH = NU.hints.height + NU.hints.gap
    ok(card.bodyH == 876 - 2 * NU.window.padding - hintH and sw.BodyBox.vis == 1, "story 3 panel: no tab bar yet: the body is the card less the padding and the footer; the top bar collapsed", card.bodyH)
    ok(HI._byWindow["TV"] and HI._byWindow["TV"].default and HI.showsBack(rec), "story 3 panel: core's default footer with B BACK")
    ok(C.els["#close:TV"] and C.els["#close:TV"].visible == false, "story 3 panel: no BACK button of core's own (the footer's B BACK)")
    ok(#sw.HintRight.children == 1 and #sw.HintLeft.children == 0, "story 3 panel: the footer holds BACK alone, at the right")
    -- overflow: 40 lines of text scroll, never clip, never the clip WARN
    local clip0 = countLogs("reaches past the card's inner box")
    local lines = {}
    for i = 1, 40 do lines[i] = X.create{ id = "p3t" .. i, text = "line " .. i, place = { screen = W, corner = "top-left" } } end
    tick()
    card = SC.stats().card
    ok(card.overflow == true and sw.Inner.h > card.bodyH and (sw.Inner.h - card.contentH == theme.themes.nightmare.zone.bodyPad or sw.Inner.h - card.contentH == NU.zone.bodyPad), "story 3 overflow: Inner is the content's height plus the scroll padding, taller than the body", tostring(sw.Inner.h) .. " / " .. tostring(card.bodyH))
    ok(sw.Inner.w < card.innerW, "story 3 overflow: Inner leaves room for the scrollbar", sw.Inner.w)
    ok(countLogs("reaches past the card's inner box") == clip0, "story 3 overflow: no clip WARN on a panel")
    for i = 1, 40 do X.remove(lines[i]) end
    tick()
    card = SC.stats().card
    ok(card.overflow == false and sw.Inner.h == math.floor(card.bodyH) - 1 and sw.Inner.w == card.innerW, "story 3 no overflow: Inner a whole unit under the body (no bar)", sw.Inner.h)
    -- the tabs area: the bar in TabRow, the top bar shown, the body shorter by tabBar + rule
    local bodyNoTabs = card.bodyH
    local bar = TABS.create{ id = "p3tabs", place = { screen = W, area = "tabs" }, tabs = { { id = "a", label = "INSTALLED" }, { id = "b", label = "BROWSE" } },
        selected = "a", onSelect = function() end, keys = false }
    tick()
    local bw = T.tagged("p3tabs")
    ok(bw and bw.parent == sw.TabRow and bw.Slot.VerticalAlignment == 2, "story 3 tabs area: the bar sits in TabRow, centred")
    ok(sw.TabArea.vis == 4 and sw.TabRule.vis == 3, "story 3 tabs area: the top bar and its rule shown")
    -- design language story 2 (CAP-16): the zone faces from the theme, the footer face sized to the footer, the hint bar's
    -- rule only under a help line
    do
        local z, zc = NU.zone.face, sw.TabFace.color
        ok(zc and zc.R == z.r and zc.G == z.g and zc.B == z.b and zc.A == z.a and sw.FooterFace.color and sw.FooterFace.color.R == z.r,
            "zones: the tab bar's and the footer's faces are color.zone")
        local dv = NU.color.divider
        ok(sw.FooterRule.color and sw.FooterRule.color.R == dv.r and sw.FooterRule.color.A == dv.a, "zones: the footer's rule is color.divider")
        local sp = NU.color.separator
        ok(sw.HintRule.color and sw.HintRule.color.R == sp.r, "zones: the hint bar's rule is color.separator (a panel)")
        local hh = SC.stats().card.hintH
        ok(hh > 0 and sw.FooterBox.ho == hh and sw.FooterBox.vis == 3, "zones: the footer's face spans the footer's space", tostring(sw.FooterBox.ho) .. " / " .. tostring(hh))
        ok(sw.HintRule.vis == 1, "zones: no help line, no separator (the hint bar alone under the divider)", tostring(sw.HintRule.vis))
        ok(sw.HintRow.Slot.pad and sw.HintRow.Slot.pad.Left == NU.zone.hintPadX, "zones: the hint bar is inset from the face's edge")
        -- a panel window with a help line: the hint bar's rule is shown in the separator colour; flipping helpLine refits the footer
        local sh, rh = sw, C.windows["TV"] -- (the window id limit is 64: this window's record is flipped instead of a new one)
        local k0 = rh.cardKey
        rh.helpLine = true
        SC._refit(rh, true)
        ok(sh.HintRule.vis == 3 and sh.HintRule.color and sh.HintRule.color.R == sp.r and sh.HintRule.color.A == sp.a,
            "zones: with a help line the hint bar's rule shows, as the separator", tostring(sh.HintRule.vis))
        ok(sh.FooterBox.ho == SC.stats().card.hintH and sh.FooterBox.ho > hh, "zones: the footer's face also spans the help line's space", tostring(sh.FooterBox.ho) .. " vs " .. tostring(hh))
        local k1 = rh.cardKey
        ok(k1 ~= k0, "zones: helpLine on changes the card key", tostring(k0) .. " / " .. tostring(k1))
        rh.helpLine = false
        SC._refit(rh, true)
        ok(rh.cardKey ~= k1 and sh.HintRule.vis == 1, "zones: helpLine off changes the card key and collapses the separator again", tostring(k1) .. " / " .. tostring(rh.cardKey))
    end
    ok(SC.stats().card.bodyH == bodyNoTabs - 78 - 1, "story 3 tabs area: the body under the bar and its rule", SC.stats().card.bodyH)
    -- the banner: a notice at the card's inner width (its own width doesn't apply there)
    local nb = NO.create{ id = "p3n", place = { screen = W, area = "banner" }, level = "warn", text = "MODS PAUSED", width = 320 }
    tick()
    local nw = T.tagged("p3n")
    ok(nw and nw.parent == sw.BannerArea and nw.Slot.HorizontalAlignment == 0 and nw.Frame.wo == nil and nw.Frame.minW == 0,
        "story 3 banner: the notice in BannerArea, filling it (no width override, no minimum)")
    ok(sw.BannerArea.vis == 4 and SC.stats().card.bodyH < bodyNoTabs - 79, "story 3 banner: shown, the body shorter by its height")
    ok(NO.isShown(nb) == true, "story 3 banner: isShown in its area")
    -- the band only on list rows; no strip on a layout row
    local lrow = RS.create{ id = "p3lr", place = { screen = W, corner = "top-left" } }
    local b1 = B.create{ id = "p3b1", label = "CONFIGURE", place = { row = lrow }, onClick = function() end }
    local b2 = B.create{ id = "p3b2", label = "TURN OFF", place = { row = lrow }, onClick = function() end }
    local lst = LS.create{ id = "p3l", place = { screen = W, corner = "top-left" }, size = { 600, 200 } }
    local listRow = RS.create{ id = "p3lsr", place = { list = lst } }
    B.create{ id = "p3b3", label = "ONE", place = { row = listRow }, onClick = function() end }
    tick()
    ok(not X._rowStrip(C.els["p3lr"]) and X._rowStrip(C.els["p3lsr"]), "story 3 strip: a layout row has none, a list row keeps it")
    ok(FO.focusOn(C.els["p3b1"]) and rec.lookRowId == nil, "story 3 band: a button in a layout row focused: no band on the row", rec.lookRowId)
    ok(FO.focusOn(C.els["p3b3"]) and rec.lookRowId == "p3lsr", "story 3 band: a list row's control focused: its row's band")
    -- the hover redirect: the control under the pointer, never the column
    ok(FO._hoveredIn(FO.lines(C.windowHost("TV"), "#close:TV")[1].els) == nil, "story 3 hover: nothing hovered: none")
    local b2w = T.tagged("p3b2")
    b2w.Btn.IsHovered = function() return true end
    local l = nil
    for _, ln in ipairs(FO.lines(C.windowHost("TV"), "#close:TV")) do if ln.owner == "p3lr" then l = ln end end
    ok(l and FO._hoveredIn(l.els) == C.els["p3b2"], "story 3 hover: the button whose Btn IsHovered")
    FO.focusOn(C.els["p3b1"])
    T.move()
    T.hover(T.tagged("p3lr"))
    ok(rec.focusId == "p3b2", "story 3 hover: a pointer into the layout row focuses TURN OFF under it, not the column's CONFIGURE", rec.focusId)
    -- the UI tick in mouse mode: focus follows the pointer to another control of the focused line
    local RO = require("nucleus.ui.reorder")
    local function follow(setup)
        FO.focusOn(C.els["p3b1"])
        FO._input("mouse")
        b2w.Btn.IsHovered = function() return true end
        local undo = setup and setup() or nil
        local n0 = FO.stats().hoverFollows or 0
        local hfd = sw.HasFocusedDescendants
        sw.HasFocusedDescendants = function() return true end -- focus is inside the window (the fake's chain stops short)
        FO.tick(rec, sw)
        sw.HasFocusedDescendants = hfd
        if undo then undo() end
        b2w.Btn.IsHovered = nil
        return rec.focusId, (FO.stats().hoverFollows or 0) - n0
    end
    local fid, nf = follow()
    ok(fid == "p3b2" and nf == 1, "story 3 tick: in mouse mode focus follows the pointer to TURN OFF (hoverFollows +1)", tostring(fid) .. " " .. nf)
    fid, nf = follow(function() FO._testHoldCarry({ recId = "TV" }, nil) return function() FO._testHoldCarry(nil, nil) end end)
    ok(fid == "p3b1" and nf == 0, "story 3 tick: a hold: nothing moves", tostring(fid))
    fid, nf = follow(function() FO._testHoldCarry(nil, { recId = "other" }) return function() FO._testHoldCarry(nil, nil) end end)
    ok(fid == "p3b1" and nf == 0, "story 3 tick: a carry: nothing moves", tostring(fid))
    local dragging = RO.dragging
    fid, nf = follow(function() RO.dragging = function() return true end return function() RO.dragging = dragging end end)
    ok(fid == "p3b1" and nf == 0, "story 3 tick: a drag: nothing moves", tostring(fid))
    -- UI design system story 33: the hover look clears when the pointer leaves (unhover hook, tick backstop)
    do
        local b1el, b1w = C.els["p3b1"], T.tagged("p3b1")
        local UNH = "WBP_NucleusButton_C:BndEvt__WBP_NucleusButton_Btn_K2Node_ComponentBoundEvent_2_OnButtonHoverEvent__DelegateSignature"
        local function setHov(on) b2w.Btn.IsHovered = function() return false end b1w.Btn.IsHovered = function() return on == true end end
        local function unhover(w) fireHook(UNH, w) end
        local function ticks() local hfd = sw.HasFocusedDescendants sw.HasFocusedDescendants = function() return true end FO.tick(rec, sw) sw.HasFocusedDescendants = hfd end
        ok(hookCount(UNH) == 1 and FO.stats().unhoverHooked == true, "story 33: one hook on the button's Btn OnUnhovered, registered from the poll", hookCount(UNH))
        FO.focusOn(b1el); FO._input("mouse"); setHov(true); ticks()
        ok(b1el.frameOn == true and rec.focusId == "p3b1", "story 33: focused by hover, the frame look is on")
        local ig, faults33 = FO.stats().unhoverIgnored, FO.stats().faults
        setHov(false); unhover(b1w)
        ok(b1el.frameOn == nil and rec.focusId == "p3b1" and rec.lookDropped == "p3b1", "story 33: unhover to an empty area: look off at once, focusId kept", tostring(b1el.frameOn))
        ticks()
        ok(b1el.frameOn == nil and rec.focusId == "p3b1", "story 33: the tick doesn't put the look back while the pointer is away")
        setHov(true); ticks()
        ok(b1el.frameOn == true and rec.lookDropped == nil, "story 33: re-hover (tick): the look is on again")
        setHov(false); unhover(b1w)
        T.move(); T.hover(T.tagged("p3lr"))
        ok(b1el.frameOn == nil, "story 33: a row enter with the pointer on no control keeps it off")
        setHov(true); T.move(); T.hover(T.tagged("p3lr"))
        ok(b1el.frameOn == true and rec.lookDropped == nil, "story 33: re-hover (row enter on the same button): the look is on again")
        -- ignored: a pointer still on it, keys mode, stale widget, another mod's button, a covered window
        unhover(b1w)
        ok(b1el.frameOn == true and FO.stats().unhoverIgnored == ig + 1, "story 33: unhover while IsHovered is true: ignored (counted)")
        setHov(false); FO._input("keys"); unhover(b1w)
        ok(b1el.frameOn == true and rec.lookDropped == nil, "story 33: keys mode: the look stays")
        FO._input("mouse")
        unhover(T.tagged("p3b2"))
        ok(b1el.frameOn == true and rec.lookDropped == nil, "story 33: unhover of a button that isn't the focus: ignored")
        unhover({ Btn = b1w.Btn, GetAddress = function() return -1 end, CoreTag = b1w.CoreTag })
        ok(b1el.frameOn == true, "story 33: a stale widget is ignored")
        local wasOpen = rec.open; rec.open = false
        local drops33 = FO.stats().unhoverDrops
        unhover(b1w)
        ok(rec.lookDropped == nil and FO.stats().unhoverDrops == drops33, "story 33: a closed window's button: ignored")
        rec.open = wasOpen
        -- review: the pointer goes straight onto another control: focus follows it (no gap), and the tick leaves a pointer on another line's control alone
        FO.focusOn(b1el); FO._input("mouse"); setHov(true); ticks()
        b1w.Btn.IsHovered = function() return false end; b2w.Btn.IsHovered = function() return true end
        unhover(b1w)
        ok(rec.focusId == "p3b2" and rec.lookDropped == nil, "story 33: unhover onto another control: focus follows it", tostring(rec.focusId))
        FO.focusOn(b1el); FO._input("mouse"); ticks()
        ok(rec.lookDropped == nil, "story 33: the tick doesn't drop the look while another line's control is hovered")
        setHov(true); FO.focusOn(b1el)
        -- a checkbox is dropped too
        local kind0 = b1el.kind
        b1el.kind = "checkbox"; setHov(false); FO._input("mouse"); ticks()
        ok(rec.lookDropped == "p3b1", "story 33: a checkbox's look is dropped by the tick backstop too")
        b1el.kind = kind0; setHov(true); ticks()
        -- backstop: no hook event, the tick drops the look when no control of the window is hovered
        setHov(false); FO.focusOn(b1el); FO._input("mouse"); ticks()
        ok(b1el.frameOn == nil and rec.focusId == "p3b1" and rec.lookDropped == "p3b1", "story 33 backstop: the tick drops the look of an unhovered focus")
        setHov(true); ticks()
        ok(b1el.frameOn == true, "story 33 backstop: back when hovered")
        -- keys mode: the tick keeps the look with the pointer elsewhere
        FO._input("keys"); setHov(false); ticks()
        ok(b1el.frameOn == true and rec.lookDropped == nil, "story 33 keys: the tick keeps the look")
        -- old pak: hook registration fails: one WARN, the backstop still works
        local S33, rh33 = FO._S, RegisterHook
        RegisterHook = function(p, f) if p:find("OnButtonHoverEvent", 1, true) then error("RegisterHook: function not found") end return rh33(p, f) end
        S33.unhoverHooked = false
        local nUW = countLogs("button hover: RegisterHook")
        tick(); tick()
        RegisterHook = rh33
        ok(S33.unhoverHooked == true and countLogs("button hover: RegisterHook") == nUW + 1, "story 33 old pak: one WARN, tried once", countLogs("button hover: RegisterHook") - nUW)
        FO._input("mouse"); FO.focusOn(b1el); FO._input("mouse"); ticks()
        ok(b1el.frameOn == nil, "story 33 old pak: the backstop clears the look")
        setHov(false); b1w.Btn.IsHovered = nil; b2w.Btn.IsHovered = nil
        FO.focusOn(b1el)
        ok(FO.stats().faults == faults33 and C.inDispatch == 0, "story 33: no fault, dispatch depth back to 0")
    end
    -- focus moved by keys scrolls the element into the body's view
    local sc0 = sw.scrolled or 0
    local f0 = rec.focusId
    T.key(sw, D.up, INV_ACT)
    ok(rec.focusId ~= f0 and (sw.scrolled or 0) > sc0, "story 3 scroll: a key's focus move scrolls the panel body (ScrollIntoView)")
    -- the text box: story 3's underline is gone in story 8 (alpha 0): the focused frame (the 2-unit accent), never a
    -- chip or an underline; the normal frame again on unfocus
    local tbox = TBm.create{ id = "p3tb", place = { screen = W, corner = "top-right" }, hint = "TYPE TO SEARCH" }
    tick()
    local tw = T.tagged("p3tb")
    function tw:SetUnderline(r, g, b, a, h) self.under = { r, g, b, a, h } end
    local TS = NU.textboxStyle
    ok(FO.focusOn(C.els["p3tb"]) and tw.under == nil and tw.frame and T.near(tw.frame[5], TS.frameFocused.outline.r) and tw.frame[9] == 1
        and C.els["p3tb"].chipOn == nil and FO._lookOf(C.els["p3tb"], true) == "frame",
        "story 8 text box: focused, the accent frame, same width, no chip and no underline")
    FO.focusOn(C.els["p3b1"])
    ok(tw.under == nil and tw.frame and T.near(tw.frame[5], TS.frame.outline.r) and tw.frame[9] == 1 and C.els["p3tb"].frameOn == nil,
        "story 8 text box: unfocused, the 1-unit divider frame again")
    TBm.remove(tbox)
    -- the icon-only hint: its box holds the glyph and the button's padding (Q = E)
    local hb = HI.create{ id = "p3h", place = { screen = W }, items = { { key = "lbrb", label = "TABS" } } }
    tick()
    local q = T.tagged("#hint:p3h:1:1")
    local e = T.tagged("#hint:p3h:1:2")
    ok(q and q.Box.wo == NU.hints.glyph + 2 * NU.hints.itemPad and q.Box.ho == q.Box.wo and e and e.Box.wo == nil,
        "story 3 hints: the icon-only Q's box is glyph + 2 x itemPad, E's (labelled) unchanged", q and q.Box.wo)
    ok(HI._byWindow["TV"] and HI._byWindow["TV"].id == "p3h", "story 3 hints: the dependent's bar replaces core's footer")
    HI.remove(hb)
    ok(HI._byWindow["TV"] and HI._byWindow["TV"].default, "story 3 hints: removed, the panel's footer is core's again")
    -- ESC / B: Back closes the panel with reason close; reopen and BACK clicks once
    closed = {}
    ok(T.key(sw, INV_DIR, A.back) and #closed == 1 and closed[1] == "TV:close", "story 3 ESC: Back closes the panel (reason close)", table.concat(closed, ","))
    -- close = false: no B BACK and Escape does nothing
    local W2 = SC.open{ id = "TV2", theme = "polar-night", title = "Mods", close = false }
    tick()
    local sw2 = T.screenOf("TV2")
    closed = {}
    ok(not HI.showsBack(C.windows["TV2"]) and #sw2.HintRight.children == 0, "story 3 close=false: the footer without BACK")
    T.key(sw2, INV_DIR, A.back)
    ok(#closed == 0 and SC.isOpen(W2), "story 3 close=false: Escape does nothing")
    SC.close(W2)
    -- a window without a title is as before
    local W3 = SC.open{ id = "TV3" }
    tick()
    local sw3 = T.screenOf("TV3")
    ok(sw3.panelMode == nil and sw3.titleBlock == nil and C.windows["TV3"].panelOn == false and not (HI._byWindow["TV3"] and HI._byWindow["TV3"].default),
        "story 3: a window without title: no panel mode, no title block, no default footer")
    -- bad input
    local SO = "nucleus.ui.screen.open: "
    T.bad(function() SC.open{ id = "TVX", title = 5 } end, SO .. "title must be a string of 1 to 64 bytes or a table of them by language, like { en = \"MODS\" }, got 5", "story 3 bad title: a number")
    T.bad(function() SC.open{ id = "TVX", title = "" } end, SO .. "title must be a string of 1 to 64 bytes, got 0 bytes", "story 3 bad title: empty")
    T.bad(function() SC.open{ id = "TVX", title = string.rep("a", 65) } end, SO .. "title must be a string of 1 to 64 bytes, got 65 bytes", "story 3 bad title: 65 bytes")
    T.bad(function() SC.open{ id = "TVX", eyebrow = "X" } end, SO .. "eyebrow needs title (the eyebrow sits above a panel's title)", "story 3 bad: eyebrow without title")
    T.bad(function() SC.open{ id = "TVX", title = { de = "X" } } end, SO .. "title needs an en string (the fallback)", "story 3 bad title: no en")
    local PL = "nucleus.ui.place: "
    T.bad(function() P.place(C.els["p3lr"] and C.els["p3lr"].handle or lrow, { screen = W3, area = "side" }) end, PL .. "area must be one of tabs, banner, got 'side'", "story 3 bad area: side")
    T.bad(function() P.place(lrow, { screen = W3, area = "tabs" }) end, PL .. "area needs a panel window (window 'TV3' was opened without a title)", "story 3 bad area: not a panel")
    T.bad(function() P.place(lrow, { screen = W3, area = "tabs", corner = "top-left" }) end, PL .. "area and corner are exclusive", "story 3 bad area: with corner")
    T.bad(function() P.place(lrow, { area = "tabs" }) end, PL .. "area needs a panel window (place = { screen = <window>, area = 'tabs' })", "story 3 bad area: no screen")
    T.bad(function() P.place(lrow, { screen = W3, corner = "top-left", tab = "world" }) end, PL .. "tab needs a game host (place = { host = <game screen>, container = <name>, at = 'end', tab = <tab id> })", "story 3 bad tab: no game host")
    T.bad(function() P.place(lrow, { host = "createServer", container = "VerticalBox_0", at = "end", tab = 7 }) end, PL .. "tab must be a tab id (1 to 32 bytes of letters, digits, _ . -), got 7", "story 3 bad tab: a number")
    T.bad(function() P.place(lrow, { host = "createServer", container = "VerticalBox_0", at = "end", tab = "" }) end, PL .. "tab must be a tab id (1 to 32 bytes of letters, digits, _ . -), got ''", "story 3 bad tab: empty")
    T.bad(function() P.place(lrow, { host = "createServer", container = "VerticalBox_0", at = "end", tab = string.rep("t", 33) }) end,
        PL .. "tab must be a tab id (1 to 32 bytes of letters, digits, _ . -), got '" .. string.rep("t", 32) .. "'...", "story 3 bad tab: 33 bytes")
    SC.close(W3)
    -- named tabs: placing with tab publishes <core>.ui.gametab.<mod>.<id>, removing clears it
    local gt = X.create{ id = "p3gt", text = "TIME", place = { host = "createServer", container = "VerticalBox_0", at = "end", tab = "world" } }
    ok(F.shared and F.shared[X._gameTabKey("TestMod", "p3gt")] == "world" or ModRef:GetSharedVariable(X._gameTabKey("TestMod", "p3gt")) == "world",
        "story 3 named tab: published at place time")
    P.place(gt, { host = "createServer", container = "VerticalBox_0", at = "end", tab = "match" })
    ok(ModRef:GetSharedVariable(X._gameTabKey("TestMod", "p3gt")) == "match", "story 3 named tab: a re-place with only another tab republishes it")
    X.remove(gt)
    ok(ModRef:GetSharedVariable(X._gameTabKey("TestMod", "p3gt")) == "", "story 3 named tab: cleared at remove")
    -- UI design system story 4: a window above a panel collapses the panel's title block; on top again, it shows
    local VIS = C.VIS
    local WM = SC.open{ id = "TV", theme = "polar-night", title = "Mod Manager", eyebrow = "Field" }
    tick()
    local swm, recm = T.screenOf("TV"), C.windows["TV"]
    local top0 = swm.cardTop and swm.cardTop[1]
    ok(swm.TitleBlock.vis == VIS.HitTestInvisible and not recm.titleHidden, "story 4 title: the panel alone shows its title block")
    local WC = SC.open{ id = "TV2", theme = "polar-night", title = "Waypoints", eyebrow = "Configure", size = { w = 900, h = 660 } }
    tick()
    local swc = T.screenOf("TV2")
    ok(swm.TitleBlock.vis == VIS.Collapsed and recm.titleHidden == true, "story 4 title: a panel opened above collapses the lower panel's title block")
    ok(swc.TitleBlock.vis == VIS.HitTestInvisible, "story 4 title: the upper panel's title block shows")
    swm.TitleBlock.GetDesiredSize = function() return vec(0, 0) end -- collapsed: Slate measures nothing
    recm.cardKey = nil
    SC._refit(recm, true)
    ok(swm.cardTop and swm.cardTop[1] == top0, "story 4 title: the lower card keeps its place while its title is collapsed", swm.cardTop and swm.cardTop[1])
    recm.cardLater = nil
    SC._flushCards() -- a restyle (SetTitleBlock shows the block) keeps it collapsed
    ok(swm.TitleBlock.vis == VIS.Collapsed, "story 4 title: still collapsed after a restyle")
    swm.TitleBlock.GetDesiredSize = function() return vec(300, 96) end
    SC.close(WC)
    tick()
    ok(swm.TitleBlock.vis == VIS.HitTestInvisible and not recm.titleHidden, "story 4 title: the upper panel closed, the lower title block shows again")
    -- a plain window above (a confirm) hides it too; closing that window by Back shows it again
    local WP = SC.open{ id = "TV3", theme = "polar-night" }
    tick()
    ok(swm.TitleBlock.vis == VIS.Collapsed, "story 4 title: a plain window above collapses it too")
    T.key(T.screenOf("TV3"), INV_DIR, A.back)
    tick()
    ok(not SC.isOpen(WP) and swm.TitleBlock.vis == VIS.HitTestInvisible, "story 4 title: Back closes the plain window; the title shows again")
    -- closing the panel and opening it again: shown and measured afresh
    SC.close(WM)
    ok(recm.titleHidden == nil and recm.titleSize == nil, "story 4 title: a close clears the title state")
    SC.unwatch(wt)
    WBL.Create = baseCreate
end

-- UI design system story 4: the audit's collector skips a list row outside its list's box (scrolled out of view: a
-- stale box) and audits one inside it (debug.lua collectEl's clip, through D._auditWindow on the fake engine).
do
    local D = require("nucleus.ui.debug")
    local W = SC.open{ id = "TV", theme = "polar-night" }
    local lst = LS.create{ id = "clipL", place = { screen = W, corner = "top-left" }, size = { 600, 50 } }
    local r1 = RS.create{ id = "clipIn", place = { list = lst } }
    local r2 = RS.create{ id = "clipOut", place = { list = lst } }
    B.create{ id = "clipInB", label = "ONE", place = { row = r1 }, onClick = function() end }
    B.create{ id = "clipOutB", label = "TWO", place = { row = r2 }, onClick = function() end }
    tick()
    local lw = T.tagged("clipL")
    local geo = T.geo
    T.geo = function(o) if o == lw then return 100, 100, lw.wd, lw.h end return geo(o) end -- the list's box where its rows are drawn
    local n0 = #logs
    local okA, res = pcall(D._auditWindow, C.windows["TV"], "clip")
    T.geo = geo

    local seen = {}
    for i = n0 + 1, #logs do local id = logs[i]:match("^AUDIT clip el=(%S+)") if id then seen[id] = true end end
    ok(okA and res and seen.clipL, "story 4 clip: the audit ran over the list", tostring(res))
    ok(seen.clipIn, "story 4 clip: the row inside the list's box is audited")
    ok(not seen.clipOut and not seen["clipOutB.label"], "story 4 clip: the row outside the list's box is skipped (and its children)")
    LS.remove(lst)
    SC.close(W)
end

-- ---------------------------------------------------------------- UI design system story 8: core's button and text box states
-- polar-night: every button state through StyleFlat (standard and primary; disabled its own state, no fade), focus its
-- focused state (no chip), the label in the style's foreground; the text box's frames (normal, focused, disabled), its
-- text in hintInk while empty and the value colour with text, never a chip or an underline. nightmare: the strip at
-- 0.20 when disabled, no fade; primary is standard.
do
    local TBm = require("nucleus.ui.textbox")
    T.restoreNightmare()
    FO._noChip = false
    FO._input("keys")
    local NU, NMt = theme.themes["polar-night"], theme.themes.nightmare
    local CHG8 = "WBP_NucleusTextbox_C:Nucleus_OnTextboxChanged"
    local function build8(id, th)
        local W = SC.open{ id = "TV", theme = th }
        local L = LS.create{ id = id .. "l", place = { screen = W, corner = "top-left" }, size = { 600, 400 } }
        local r1 = RS.create{ id = id .. "r1", place = { list = L } }
        B.create{ id = id .. "s", label = "SAVE", place = { row = r1 }, onClick = T.rec(id .. "s") }
        B.create{ id = id .. "p", label = "CONFIRM", variant = "primary", place = { row = r1 }, onClick = T.rec(id .. "p") }
        B.create{ id = id .. "d", label = "OFF", enabled = false, place = { row = r1 }, onClick = T.rec(id .. "d") }
        local r2 = RS.create{ id = id .. "r2", place = { list = L } }
        TBm.create{ id = id .. "t", place = { row = r2, fill = 1 }, hint = "TYPE" }
        TBm.create{ id = id .. "x", place = { row = r2 }, enabled = false }
        tick()
        return W
    end
    local W = build8("S8", "polar-night")
    local ws, wp, wd, wt, wx = T.tagged("S8s"), T.tagged("S8p"), T.tagged("S8d"), T.tagged("S8t"), T.tagged("S8x")
    local S, P = NU.buttonStyle.standard, NU.buttonStyle.primary
    local n = T.near
    ok(C.els.S8s.flatOn and ws.flat and #ws.flat == 53 and n(ws.flat[1], S.normal.face.r) and n(ws.flat[5], S.normal.outline.r) and ws.flat[9] == 1
        and n(ws.flat[10], S.normal.label.r) and n(ws.flat[14], S.hover.face.r) and n(ws.flat[18], S.hover.outline.r) and ws.flat[22] == 2
        and n(ws.flat[27], S.pressed.face.r) and ws.flat[35] == 2 and n(ws.flat[40], S.disabled.face.r) and n(ws.flat[44], S.disabled.outline.r)
        and n(ws.flat[49], S.disabled.foreground.r) and ws.flat[53] == 1,
        "story 8 polar-night button: every state from the token table (normal, hover, pressed 1 lower, disabled)")
    ok(ws.labelFg == true and ws.labelLook and ws.labelLook[2] == NU.type.button.size, "story 8 polar-night button: the button role's label in the style's foreground")
    ok(wp.flat and n(wp.flat[1], P.normal.face.r) and wp.flat[8] == 0 and n(wp.flat[10], NU.color.primaryInk.r) and n(wp.flat[14], P.hover.face.r),
        "story 8 polar-night primary: the light face, primaryInk, no outline until hovered")
    ok(wd.enabled == false and (wd.opacity == nil or wd.opacity == 1) and wd.flat and n(wd.flat[40], S.disabled.face.r),
        "story 8 polar-night disabled: its own disabled state, no fade", tostring(wd.opacity))
    -- key focus: the focused state, no chip; back to normal when focus moves on
    ok(FO.focusOn(C.els.S8s) and C.els.S8s.frameOn == true and C.els.S8s.chipOn == nil and n(ws.flat[1], S.focused.face.r) and ws.flat[9] == 2,
        "story 8 polar-night, keys: the focused button shows its focused state (= hover), no chip")
    ok(FO.focusOn(C.els.S8p) and C.els.S8s.frameOn == nil and n(ws.flat[1], S.normal.face.r) and n(wp.flat[1], P.focused.face.r) and wp.flat[9] == 2,
        "story 8 polar-night, keys: focus moves on, SAVE's normal state back, CONFIRM's focused state")
    FO._input("mouse")
    ok(FO.focusOn(C.els.S8s) and C.els.S8s.frameOn == true and ws.focusLook ~= true, "story 8 polar-night, mouse: the focused state too, no SetFocusLook")
    FO._input("keys")
    -- the text box: empty (hintInk), focused (accent frame), typed (value colour), unfocused, disabled
    local TS = NU.textboxStyle
    ok(wt.frame and n(wt.frame[5], TS.frame.outline.r) and wt.frame[9] == 1 and wt.frame[4] == 0 and wt.boxText and n(wt.boxText[1], TS.hintInk.r)
        and n(wt.boxText[5], TS.caret.r) and n(wt.boxText[9], TS.selection.r) and n(wt.boxText[12], TS.selection.a),
        "story 8 polar-night text box, empty: the divider frame, no fill, its text in hintInk, a white caret, the accent selection at 0.40")
    ok(FO.focusOn(C.els.S8t) and C.els.S8t.chipOn == nil and C.els.S8t.underOn == nil and n(wt.frame[5], TS.frameFocused.outline.r) and wt.frame[9] == 1,
        "story 8 polar-night text box, focused: the accent frame (1 unit, as idle), no chip, no underline")
    wt.text = "ABC"; fireHook(CHG8, wt)
    ok(TBm.get(C.els.S8t.handle) == "ABC" and n(wt.boxText[1], TS.text.r) and n(wt.boxText[2], TS.text.g), "story 8 polar-night text box, typed: its text in the value colour")
    wt.text = ""; fireHook(CHG8, wt)
    ok(n(wt.boxText[1], TS.hintInk.r), "story 8 polar-night text box, emptied: hintInk again (the placeholder colour)")
    TBm.set(C.els.S8t.handle, "SET")
    ok(n(wt.boxText[1], TS.text.r), "story 8 polar-night text box, set: the value colour")
    FO.focusOn(C.els.S8s)
    ok(C.els.S8t.frameOn == nil and n(wt.frame[5], TS.frame.outline.r) and wt.frame[9] == 1, "story 8 polar-night text box, unfocused: the divider frame back")
    ok(wx.frame and n(wx.frame[5], TS.frameDisabled.outline.r) and wx.boxText and n(wx.boxText[1], TS.disabled.r) and (wx.opacity == nil or wx.opacity == 1),
        "story 8 polar-night text box, disabled: the separator frame, the disabled text colour, no fade")
    TBm.setEnabled(C.els.S8x.handle, true)
    ok(n(wx.frame[5], TS.frame.outline.r) and n(wx.boxText[1], TS.hintInk.r), "story 8 polar-night text box, enabled again: the normal frame, hintInk")
    -- (a) a flat button selected: story 15's selected face, its label out of the foreground rule, in the accent's ink
    B.setSelected(C.els.S8s.handle, true)
    local ink = NU.color.accentInk
    ok(ws.labelFg == false and C.els.S8s.flatOn == nil and C.els.S8s.fgOn == nil and ws.content and n(ws.content[1], ink.r) and n(ws.content[2], ink.g),
        "story 8 (a) a flat button selected: off the foreground rule (SetLabelForeground(false)), not flat, its content in the accent's ink")
    B.setSelected(C.els.S8s.handle, false)
    ok(C.els.S8s.flatOn == true and ws.labelFg == true, "story 8 (a) unselected: drawn flat again, its label in the foreground rule")
    -- (b) a framed text box re-styled to nightmare (its own style.theme): its EditableText style from the generated
    -- template (CopyBoxStyle from WidgetTree.Box), no longer framed
    local tmpl = obj({}, "/Game/Mods/Nucleus/WBP_NucleusTextbox.WBP_NucleusTextbox_C:WidgetTree.Box")
    local et = C.els.S8t
    et.style.theme = "nightmare"
    X.KIND.textbox.style(et, wt)
    ok(wt.boxCopied == tmpl and et.framed == nil and et.lookKey ~= "frame", "story 8 (b) re-styled to nightmare: CopyBoxStyle from WidgetTree.Box, unframed")
    et.style.theme = nil
    X.KIND.textbox.style(et, wt)
    ok(et.framed == true, "story 8 (b) back to polar-night: framed again")
    -- (c) the same id again, standard -> primary: StyleFlat's arguments carry primary's faces
    B.create{ id = "S8s", label = "SAVE", variant = "primary", place = { row = C.els.S8r1.handle }, onClick = T.rec("S8s") }
    ok(C.els.S8s.variant == "primary" and n(ws.flat[1], P.normal.face.r) and n(ws.flat[10], NU.color.primaryInk.r),
        "story 8 (c) button.create again with variant primary: StyleFlat with primary's normal face and primaryInk")
    SC.close(W)
    -- (d) an old pak: no StyleFlat / SetLabelForeground on the button, no SetFrame / StyleBoxText on the text box: story
    -- 15's face and story 1's look, not flat or framed, one theme-setters WARN; the focused unframed box keeps a visible
    -- focus look (SetFocusLook)
    local WBL8 = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
    local create8 = WBL8.Create
    WBL8.Create = function(self, world, c, owner)
        local w = create8(self, world, c, owner)
        w.StyleFlat, w.SetLabelForeground, w.SetFrame, w.StyleBoxText = nil, nil, nil, nil
        return w
    end
    X._resetSetters()
    C.forgetWarning("theme setters")
    local w0 = countLogs("the theme setter ")
    local W3 = SC.open{ id = "TV", theme = "polar-night" }
    B.create{ id = "S8o", label = "OLD", place = { screen = W3, corner = "top-left" }, onClick = T.rec("S8o") }
    TBm.create{ id = "S8ot", place = { screen = W3, corner = "top-right" } }
    tick()
    local ow, otw = T.tagged("S8o"), T.tagged("S8ot")
    local face = NU.button
    ok(C.els.S8o.flatOn == nil and ow.colors and n(ow.colors[1], face.r) and ow.flat == nil, "story 8 (d) old pak: the button keeps story 15's face (SetColors), not flat")
    ok(C.els.S8ot.framed == nil and C.els.S8ot.lookKey == "plain" and otw.frame == nil, "story 8 (d) old pak: the text box keeps story 1's flat look, not framed")
    ok(countLogs("the theme setter ") == w0 + 1, "story 8 (d) old pak: one theme-setters WARN", countLogs("the theme setter ") - w0)
    otw.looks = 0
    ok(FO.focusOn(C.els.S8ot) and FO._lookOf(C.els.S8ot, true) ~= "frame" and otw.focusLook == true,
        "story 8 (d) old pak: the focused unframed text box still shows a focus look (SetFocusLook), not the frame")
    SC.close(W3)
    WBL8.Create = create8
    X._resetSetters()
    C.forgetWarning("theme setters")
    -- nightmare: the materials path, the disabled strip at 0.20 (no fade), primary as standard, the text box as built
    local W2 = build8("S8n", "nightmare")
    local ns, np, nd, nt = T.tagged("S8ns"), T.tagged("S8np"), T.tagged("S8nd"), T.tagged("S8nt")
    local NS = NMt.buttonStyle.standard
    ok(ns.flat == nil and ns.mats and ns.mats[2] == T.SEL and ns.faceTints and n(ns.faceTints[4], NS.normal.face.a) and C.els.S8ns.flatOn == nil,
        "story 8 nightmare button: the game's strip and selection (no StyleFlat)")
    ok(nd.faceTints and n(nd.faceTints[4], NS.disabled.face.a) and (nd.opacity == nil or nd.opacity == 1), "story 8 nightmare disabled: the strip at 0.20, no fade", tostring(nd.opacity))
    ok(np.faceTints and n(np.faceTints[4], ns.faceTints[4]) and n(np.faceTints[8], ns.faceTints[8]), "story 8 nightmare primary: equals standard")
    B.setEnabled(C.els.S8nd.handle, true)
    ok(n(nd.faceTints[4], NS.normal.face.a), "story 8 nightmare enabled again: the strip at 0.72")
    ok(nt.frame == nil and nt.boxText == nil and C.els.S8nt.framed == nil, "story 8 nightmare text box: as built (no frame, no box text style)")
    SC.close(W2)
    FO._noChip = true
end

-- ---------------------------------------------------------------- UI design system story 9: the new kinds on the fake engine
-- The drop-down's I/O matrix (mouse, pad, outside, setOptions while open, the list's place and flip), the filter line and
-- NavKey 5 (R / the right stick pressed), the confirm dialog (theme, focus on CANCEL, one at a time, onCancel after the
-- close) and the themed tooltip (nightmare W_ToolTip3_C, polar-night core's widget, a missing class: plain text, one WARN).
-- The in-game proof is the menu scenario's kinds steps (test/SkelTest/Scripts/kinds.lua).
do
    local DD = require("nucleus.ui.dropdown")
    local FL = require("nucleus.ui.filterline")
    local CF = require("nucleus.ui.confirm")
    local TT = require("nucleus.ui.tooltip")
    local NU9 = theme.themes["polar-night"]
    FO._noChip = false
    local function text9(o)
        o = o or T.inner(3)
        function o:SetText(t) self.text = t.s end
        function o:SetFont(f) self.font = f end
        function o:SetColorAndOpacity(c) self.color = c end
        function o:GetText() local s = self.text return { ToString = function() return s end } end
        o.Slot = { SetPadding = function(s, m) s.pad = m end }
        return o
    end
    local function img9(vis)
        local o = T.inner(vis or 3)
        function o:SetBrushFromTexture(t) self.tex = t end
        function o:SetDesiredSizeOverride(v) self.size = { v.X, v.Y } end
        function o:SetColorAndOpacity(c) self.tint = c end
        function o:SetRenderTransformAngle(a) self.angle = a end
        o.Slot = { SetPadding = function(s, m) s.pad = m end }
        return o
    end
    local function btn9(w)
        local b = T.inner(0)
        focusable(b)
        b.__addr = w.__addr + 1
        b.owner = w
        function b:SetIsEnabled(e) self.enabled = e end
        function b:SetToolTip(t) self.tipWidget = t end
        b.Slot = { SetPadding = function(s, m) s.pad = m end }
        return b
    end
    T.DDCLASS = cls("/Game/Mods/Nucleus/WBP_NucleusDropdown.WBP_NucleusDropdown_C")
    T.OPTCLASS = cls("/Game/Mods/Nucleus/WBP_NucleusOption.WBP_NucleusOption_C")
    T.FLCLASS = cls("/Game/Mods/Nucleus/WBP_NucleusFilterLine.WBP_NucleusFilterLine_C")
    T.TIPCLASS = cls("/Game/Mods/Nucleus/WBP_NucleusTooltip.WBP_NucleusTooltip_C")
    T.TIP3CLASS = cls("/Game/HexTree/Widgets/Elements/W_ToolTip3.W_ToolTip3_C")
    F.assets["/Game/HexTree/Widgets/Elements/W_ToolTip3.W_ToolTip3_C"] = T.TIP3CLASS
    for key, name in pairs(theme.coreArt) do
        local p = "/Game/Mods/Nucleus/Icons/" .. name .. "." .. name
        F.assets[p] = obj({ __asset = name, key = key }, p)
    end
    for _, a in ipairs({ "/Game/Graphics/MainMenu/Styles/Remaster/M_NN_WornPanel.M_NN_WornPanel", "/Game/Fonts/Remaster/AlumniSans-Bold_Font.AlumniSans-Bold_Font" }) do
        F.assets[a] = obj({ __asset = a:match("[^.]+$") }, a)
    end
    T.ddBox = { l = 100, t = 100, r = 360, b = 134 } -- the control's ViewportBox (viewport units)
    local WBL9 = F.objects["/Script/UMG.Default__WidgetBlueprintLibrary"]
    local create9 = WBL9.Create
    WBL9.Create = function(self, world, c, owner)
        if c == T.DDCLASS then
            local w = widget("WBP_NucleusDropdown_C", "/Engine/Transient.WBP_NucleusDropdown_C_" .. (F.addr + 0x100), 34)
            tagged(w)
            w.Box, w.Btn, w.Content = T.inner(4), btn9(w), T.inner(3)
            w.Content.Slot = { SetPadding = function(s, m) s.pad = m end }
            w.Value, w.Count, w.Chevron = text9(), text9(), img9(2)
            function w:StyleBox(btn, ...) self.boxStyle = { ... }; self.boxCalls = (self.boxCalls or 0) + 1 end
            function w:ViewportBox(f) local b = T.ddBox return vec(b.l + (b.r - b.l) * f.X, b.t + (b.b - b.t) * f.Y) end
            return w
        elseif c == T.OPTCLASS then
            if T.holdOpt then return nil end -- a slow open: the options' widgets not made yet
            local w = widget("WBP_NucleusOption_C", "/Engine/Transient.WBP_NucleusOption_C_" .. (F.addr + 0x100), 28)
            tagged(w)
            w.Box, w.Btn, w.Content = T.inner(4), btn9(w), T.inner(3)
            w.Content.Slot = { SetPadding = function(s, m) s.pad = m end }
            w.Band, w.Bar, w.TickMark = img9(3), img9(3), img9(2)
            w.Label, w.Count = text9(), text9()
            function w:StyleBox(btn, ...) self.boxStyle = { ... } end
            function w:SetOutline(...) self.outline = { ... } end
            return w
        elseif c == T.FLCLASS then
            local w = widget("WBP_NucleusFilterLine_C", "/Engine/Transient.WBP_NucleusFilterLine_C_" .. (F.addr + 0x100), 30)
            tagged(w)
            for _, k in ipairs({ "Pre", "Shown", "Mid", "Total", "Post", "MoreText" }) do w[k] = text9() end
            for i = 0, 7 do w["Plate" .. i] = T.inner(1); w["PlateText" .. i] = text9() end
            w.More = T.inner(1)
            for i = 0, 8 do
                local p = i < 8 and w["Plate" .. i] or w.More
                function p:SetPadding(m) self.pad = m end
                p.Slot = { SetPadding = function(s, m) s.pad = m end }
            end
            function w:SetPlates(...) self.plates = { ... } end
            w.Action = newBox("HorizontalBox", w.__path .. ".WidgetTree.Action", true)
            w.Action.vis = 1
            function w.Action:ClearChildren() for _, ch in ipairs(self.children) do ch.parent = nil end self.children = {} end
            w.Action.Slot = { SetPadding = function(s, m) s.pad = m end }
            return w
        elseif c == T.TIPCLASS or c == T.TIP3CLASS then
            local w = widget(c == T.TIPCLASS and "WBP_NucleusTooltip_C" or "W_ToolTip3_C", "/Engine/Transient.Tip_" .. (F.addr + 0x100), 20)
            w.Frame = { SetMaxDesiredWidth = function(s, v) s.max = v end }
            w.Background = { SetPadding = function(s, m) s.pad = m end }
            w.Text = text9()
            function w:SetTipLook(...) self.look = { ... } end
            return w
        end
        local w = create9(self, world, c, owner)
        if w.__class == "WBP_NucleusScreen_C" then
            w.Card.Slot = { SetHorizontalAlignment = function(s, v) s.h = v end, SetVerticalAlignment = function(s, v) s.v = v end,
                SetPadding = function(s, m) s.pad = m end }
            function w:SetCardFlat(...) self.cardFlat = { ... }; self.cardBox = nil end
        end
        if w.Btn and not w.Btn.SetToolTip then function w.Btn:SetToolTip(t) self.tipWidget = t end end
        return w
    end
    obj({ SetTextPropertyByName = function(_, t, n, v) t[n] = v end }, "/Script/Engine.Default__KismetSystemLibrary")
    local DDCLICK, OPTCLICK = "WBP_NucleusDropdown_C:Nucleus_OnDropdownClicked", "WBP_NucleusOption_C:Nucleus_OnOptionClicked"
    local changes = {}
    local W = SC.open{ id = "D9", theme = "polar-night" }
    local ws = T.screenOf("D9")
    local opts = {}
    for i = 1, 15 do opts[i] = { text = "OPTION " .. i, count = i == 4 and 0 or i * 3 } end
    local dd = DD.create{ id = "d9", options = opts, selected = 1, place = { screen = W, corner = "top-left" },
        onChange = function(h, i, t) changes[#changes + 1] = { h = h, i = i, t = t } end }
    tick(); tick()
    ok(hookCount(DDCLICK) == 1 and hookCount(OPTCLICK) == 1, "story 9 dd: one hook each on the drop-down's and the option's click, from the poll")
    local dw = T.tagged("d9")
    ok(dw and dw.Value.text == "OPTION 1" and dw.Count.text == "3" and dw.Box.wo == NU9.dropdown.width and dw.Box.ho == NU9.dropdown.height
        and dw.flat ~= nil and dw.Chevron.tex and dw.Chevron.tex.__asset == "T_Chevron" and dw.Chevron.angle == 0,
        "story 9 dd closed (polar-night): the current text and count, its size, StyleFlat, core's chevron")
    ok(#C.els["#dd:list"].children >= 15, "story 9 dd: the list's options made at create (they attach when it opens)", #C.els["#dd:list"].children)
    -- DDMOUSE: a click opens the list under the control; a click on option 6 chooses it, onChange once
    T.fire(DDCLICK, dw)
    local rec = C.windows["#dd"]
    local lw = T.screenOf("#dd")
    ok(rec and rec.open and DD.isOpen(dd) and C.themeOfWindow(rec).name == "polar-night", "story 9 DDMOUSE: a click opens the list (polar-night, its control's theme)")
    ok(rec.at and rec.at.x == 100 and rec.at.y == 134 + NU9.dropdown.list.gap and lw.Card.Slot.h == 1 and lw.Card.Slot.v == 1
        and lw.Card.Slot.pad.Left == 100, "story 9 dd: the list's card placed under the control (top left aligned, padding at its place)", rec.at and (rec.at.x .. "," .. rec.at.y))
    ok(lw.cardFlat and T.near(lw.cardFlat[1], NU9.dropdown.list.fill.r) and T.near(lw.cardFlat[5], NU9.dropdown.list.outline.r) and lw.cardFlat[9] == 1
        and lw.backdrop and lw.backdrop[4] == 0, "story 9 dd: the polar-night list card (#1d2023 in a 1-unit divider frame), no scrim")
    local lst = C.els["#dd:list"]
    ok(lst.size.h == 12 * NU9.dropdown.list.optionH and lst.size.w == 260 - 2 * NU9.dropdown.list.pad, "story 9 dd: 12 options shown, it scrolls past (the control's width)", lst.size.h)
    ok(SC.stats().focus == "#dd:o1" and dw.flat ~= nil, "story 9 dd: focus on the current option", SC.stats().focus)
    local o1, o4, o6 = T.tagged("#dd:o1"), T.tagged("#dd:o4"), T.tagged("#dd:o6")
    ok(o1 and o1.TickMark.vis == C.VIS.HitTestInvisible and o6.TickMark.vis == C.VIS.Hidden and o1.Label.text == "OPTION 1"
        and T.near(o1.Bar.tint.A, NU9.dropdown.list.focus.bar.a) and T.near(o6.Bar.tint.A, 0), "story 9 dd: the current option's tick, the focused option's accent bar")
    ok(o4 and T.near(o4.Label.color.SpecifiedColor.R, NU9.dropdown.list.empty.r), "story 9 dd: an empty option (count 0) dimmed")
    T.fire(OPTCLICK, o6)
    local i, t, c = DD.get(dd)
    ok(not DD.isOpen(dd) and not rec.open and i == 6 and t == "OPTION 6" and c == 18 and #changes == 1 and changes[1].i == 6 and changes[1].t == "OPTION 6"
        and changes[1].h == dd and dw.Value.text == "OPTION 6", "story 9 DDMOUSE: option 6 chosen, the list closed, the control shows it, onChange once")
    ok(SC.stats().focus == "d9", "story 9 dd: focus back on the control", SC.stats().focus)
    -- DDPAD: Accept is the Button's (its click opens), Down twice, Accept chooses; Accept, Back: no change
    ok(FO.focusOn(C.els.d9) and T.key(ws, INV_DIR, A.accept) == false, "story 9 DDPAD: Accept on the drop-down is left to its Button")
    T.fire(DDCLICK, dw)
    lw = T.screenOf("#dd")
    ok(SC.stats().focus == "#dd:o6" and F.focus == T.tagged("#dd:o6").Btn and F.inputModes[#F.inputModes].w == T.tagged("#dd:o6").Btn,
        "story 9 DDPAD: the list opens with keyboard focus and the input mode on the current option", SC.stats().focus)
    ok(T.key(lw, D.down, INV_ACT) and T.key(lw, D.down, INV_ACT) and SC.stats().focus == "#dd:o8", "story 9 DDPAD: Down twice moves two options", SC.stats().focus)
    ok(T.key(lw, INV_DIR, A.accept) == false, "story 9 DDPAD: Accept on an option is left to its Button")
    T.fire(OPTCLICK, T.tagged("#dd:o8"))
    ok(DD.get(dd) == 8 and #changes == 2 and not DD.isOpen(dd) and SC.stats().focus == "d9", "story 9 DDPAD: two below chosen, closed, focus on the control")
    T.fire(DDCLICK, dw)
    lw = T.screenOf("#dd")
    ok(DD.isOpen(dd) and T.key(lw, INV_DIR, A.back) and not DD.isOpen(dd) and DD.get(dd) == 8 and #changes == 2 and SC.stats().focus == "d9",
        "story 9 DDPAD: Back closes with no change, focus back on the control")
    -- DDOUTSIDE: a click outside closes, no change
    T.fire(DDCLICK, dw)
    lw = T.screenOf("#dd")
    lw.BackdropHandled = false
    fireHook("Nucleus_OnBackdrop", lw)
    ok(not DD.isOpen(dd) and DD.get(dd) == 8 and #changes == 2 and lw.BackdropHandled == true, "story 9 DDOUTSIDE: a click outside closes it, no change")
    -- a slow open: the current option not attached on the list's first UI tick keeps the open's preferred focus, so focus
    -- lands on it (not option 1) once it attaches
    do
        T.holdOpt = true
        T.fire(DDCLICK, dw)
        local lr = C.windows["#dd"]
        local before = SC.stats().focus
        tick()
        local kept = lr.openFresh == true and lr.preferFocus == "#dd:o8"
        T.holdOpt = false
        for k = 1, 16 do
            local o = C.els["#dd:o" .. k]
            if o and not X._liveWidget(o) then X._attachNow(o, "test: attached late") end
        end
        tick()
        ok(DD.isOpen(dd) and before ~= "#dd:o8" and kept and SC.stats().focus == "#dd:o8" and lr.preferFocus == nil,
            "story 9 dd slow open: focus ends on the current option once it attaches", tostring(before) .. " -> " .. tostring(SC.stats().focus))
        DD.close(dd)
    end
    -- setOptions while open: refreshed in place; the selection kept while in range, else 1
    T.fire(DDCLICK, dw)
    DD.setOptions(dd, { "ALPHA", { text = "BETA", count = 2 }, "GAMMA" })
    ok(DD.isOpen(dd) and DD.get(dd) == 1 and C.els["#dd:o4"].visible == false and C.els["#dd:o3"].visible == true
        and T.tagged("#dd:o2").Label.text == "BETA" and lst.size.h == 3 * NU9.dropdown.list.optionH and #changes == 2,
        "story 9 dd update: setOptions while open refreshes the list in place (8 out of range: 1), no onChange")
    DD.setOptions(dd, { "ALPHA", "BETA", "GAMMA", "DELTA" }, 3)
    ok(DD.get(dd) == 3 and dw.Value.text == "GAMMA", "story 9 dd update: setOptions with selected")
    DD.close(dd)
    ok(not DD.isOpen(dd) and #changes == 2, "story 9 dd: close() closes with no change")
    -- the flip: a control near the viewport's bottom opens its list above it
    T.ddBox = { l = 100, t = 640, r = 360, b = 674 }
    T.vp = { w = 1280, h = 720, scale = 1 }
    T.fire(DDCLICK, dw)
    rec = C.windows["#dd"]
    local cardH = 4 * NU9.dropdown.list.optionH + 2 * NU9.dropdown.list.pad
    ok(rec.at and rec.at.y == 640 - NU9.dropdown.list.gap - cardH, "story 9 dd: near the bottom the list opens above the control", rec.at and rec.at.y)
    DD.close(dd)
    T.ddBox = { l = 100, t = 100, r = 360, b = 134 }
    -- pure: the place rule
    local x, y, fl = DD._listPlace({ l = 10, t = 300, r = 200, b = 330 }, 200, 720, 2, 32)
    ok(x == 10 and y == 332 and not fl, "story 9 dd place: under the control")
    x, y, fl = DD._listPlace({ l = 10, t = 100, r = 200, b = 130 }, 700, 720, 2, 32)
    ok(fl == false and y == 32, "story 9 dd place: a list too tall for both sides stays on screen (at the margin)", y)
    -- disabled: a click opens nothing; enabled again
    DD.setEnabled(dd, false)
    T.fire(DDCLICK, dw)
    ok(not DD.isOpen(dd) and dw.Btn.enabled == false, "story 9 dd: a disabled drop-down ignores clicks")
    DD.setEnabled(dd, true)
    -- an open list closes on remove, setVisible(false), setEnabled(false)
    local function ddB(id, onChange)
        local h = DD.create{ id = id, options = { "ONE", "TWO", "THREE" }, place = { screen = W, corner = "bottom-left" }, onChange = onChange or function() end }
        tick()
        return h, T.tagged(id)
    end
    local hb, wb = ddB("d9b")
    T.fire(DDCLICK, wb)
    ok(DD.isOpen(hb), "story 9 dd b: open")
    DD.setVisible(hb, false)
    ok(not DD.isOpen(hb) and not C.windows["#dd"].open and C.els.d9b.open == nil, "story 9 dd: setVisible(false) closes its open list")
    DD.setVisible(hb, true)
    T.fire(DDCLICK, wb)
    DD.setEnabled(hb, false)
    ok(not DD.isOpen(hb) and not C.windows["#dd"].open, "story 9 dd: setEnabled(false) closes its open list")
    DD.setEnabled(hb, true)
    -- set while open: the tick moves to the new current option
    T.fire(DDCLICK, wb)
    ok(T.tagged("#dd:o1").TickMark.vis == C.VIS.HitTestInvisible, "story 9 dd set open: the tick on option 1")
    DD.set(hb, 3)
    ok(DD.isOpen(hb) and T.tagged("#dd:o3").TickMark.vis == C.VIS.HitTestInvisible and T.tagged("#dd:o1").TickMark.vis == C.VIS.Hidden,
        "story 9 dd: set(h, 3) while open moves the tick to option 3")
    -- opening B closes A's list
    T.fire(DDCLICK, dw)
    ok(DD.isOpen(dd) and not DD.isOpen(hb) and C.els.d9b.open == nil and C.windows["#dd"].ddId == "d9", "story 9 dd: opening another drop-down closes the first's list")
    DD.close(dd)
    -- a list record still open whose widget went: the next open closes it first (its old onClosed), then binds the new one
    T.fire(DDCLICK, dw)
    kill(T.screenOf("#dd"))
    T.fire(DDCLICK, wb)
    ok(C.els.d9.open == nil and C.els.d9b.open == true and DD.isOpen(hb) and C.windows["#dd"].ddId == "d9b",
        "story 9 dd stale list: A's open state cleared, B's list open and bound to B")
    DD.close(hb)
    ok(C.els.d9b.open == nil and C.windows["#dd"].ddId == nil, "story 9 dd stale list: B closes cleanly after")
    DD.remove(hb)
    hb, wb = ddB("d9b")
    T.fire(DDCLICK, wb)
    DD.remove(hb)
    ok(not C.windows["#dd"].open and DD.isOpen(dd) == false, "story 9 dd: remove closes its open list")
    -- a throwing onChange: one WARN, it keeps working
    local throws = 0
    hb, wb = ddB("d9t", function() throws = throws + 1; error("boom") end)
    local wc = countLogs("dropdown 'd9t' onChange")
    T.fire(DDCLICK, wb)
    T.fire(OPTCLICK, T.tagged("#dd:o2"))
    T.fire(DDCLICK, wb)
    T.fire(OPTCLICK, T.tagged("#dd:o3"))
    ok(throws == 2 and countLogs("dropdown 'd9t' onChange") == wc + 1 and DD.get(hb) == 3 and not DD.isOpen(hb),
        "story 9 dd: a throwing onChange logs one WARN and the drop-down keeps working", throws)
    DD.remove(hb)
    do
        -- re-create with more options than before: the extra option elements are made at once, not inside the click hook
        hb, wb = ddB("d9r")
        local nBefore = #C.els["#dd:list"].children
        local twenty = {}
        for k = 1, 20 do twenty[k] = "R" .. k end
        DD.create{ id = "d9r", options = twenty, place = { screen = W, corner = "bottom-left" }, onChange = function() end }
        ok(nBefore < 20 and #C.els["#dd:list"].children >= 20, "story 9 dd re-create: 20 options make the list's elements at create", #C.els["#dd:list"].children)
        DD.remove(hb)
    end
    -- over a game screen (host createServer): the list opens over it with returnTo the drop-down's live widget, so the
    -- hand-back after a choice, B / Escape or a click outside focuses the control, not the screen (the hand-back itself is
    -- game_test's T.overTests); in a window: no returnTo (the window's own focus goes back)
    do
        local el, lr = C.els.d9, C.windows["#dd"]
        local savedHost, savedOpen = el.place.host, SC._openWindow
        local seen
        local function openWith(host)
            el.place.host = host
            SC._openWindow = function(id, o) seen = o; return { id = id } end
            local okO = DD._open(el)
            SC._openWindow = savedOpen
            el.place.host = savedHost
            el.open, lr.onClosed, lr.ddId = nil, nil, nil
            return okO
        end
        ok(openWith("createServer") and seen.over == "createServer" and seen.returnTo ~= nil and seen.returnTo == T.tagged("d9")
            and seen.internal == true and seen.dismiss == "outside", "story 9 dd over a game screen: returnTo is the drop-down's widget (focus back on the control)")
        ok(openWith(savedHost) and seen.over == nil and seen.returnTo == nil, "story 9 dd in a window: no over, no returnTo")
        -- design language ticket 55: a window over something passes its over on to the list; returnTo stays unset (the
        -- window hands focus back to the control itself)
        local wr = C.windowOfHost(savedHost)
        local savedOver = wr.over
        for _, over in ipairs({ "match", "pauseMenu", "createServer" }) do
            wr.over = over
            seen = nil
            ok(openWith(savedHost) and seen.over == over and seen.returnTo == nil,
                "design language 55: in a window over " .. over .. " the list opens over it, no returnTo", seen and tostring(seen.over))
        end
        wr.over = savedOver
        ok(openWith("pauseMenu") and seen.over == "pauseMenu" and seen.returnTo == T.tagged("d9"),
            "design language 55: directly on the pause menu: over it, returnTo the control")
        DD.setEnabled(dd, false); DD.setEnabled(dd, true)
    end

    -- ---------------- the filter line and NavKey 5
    local clears = 0
    local fl9 = FL.create{ id = "f9", place = { screen = W, corner = "top-right" }, shown = 2, total = 6, filters = { "CATEGORY: UI" },
        onClear = function(h) clears = clears + 1; ok(h ~= nil, "story 9 filter line: onClear gets its handle") end }
    tick()
    local fw = T.tagged("f9")
    ok(fw and fw.Pre.text .. fw.Shown.text .. fw.Mid.text .. fw.Total.text == "Showing 2 of 6" and fw.Plate0.vis == C.VIS.HitTestInvisible and fw.Plate1.vis == 1
        and fw.PlateText0.text == "CATEGORY: UI" and fw.Action.vis == C.VIS.SelfHitTestInvisible and C.els["#clear:f9"].visible == true,
        "story 9 FILTERLINE: Showing 2 of 6, one plate, CLEAR")
    local cb = T.tagged("#clear:f9")
    local function noIcon(b) return b.icon == nil or b.icon[1] == nil end
    ok(cb and cb.label == "CLEAR" and noIcon(cb), "story 9 filter line: CLEAR without a key glyph on the keyboard (story 39: R is no key)")
    FO._setDeviceOverride("gamepad")
    ok(cb.icon and cb.icon[1] and cb.icon[1].__asset == "T_GlyphRs", "story 9 filter line: on a gamepad CLEAR shows the right-stick glyph (onDevice)")
    FO._setDeviceOverride("keyboard")
    ok(noIcon(cb), "story 9 filter line: back on the keyboard, no glyph again")
    FO._setDeviceOverride(nil)
    local function akey9(w, k)
        w.NavDir, w.NavAction, w.NavKey, w.NavHandled = INV_DIR, INV_ACT, k, false
        T.fireExact(NAV, w)
        w.NavKey = 0
        return w.NavHandled
    end
    FO.focusOn(C.els.d9)
    ok(akey9(ws, 5) == true and clears == 1, "story 9 FILTERLINE: R (NavKey 5) runs onClear once")
    T.fire(T.CLICK, cb)
    ok(clears == 2, "story 9 filter line: a click on CLEAR runs onClear")
    FL.set(fl9, { shown = 6, filters = {} })
    ok(fw.Shown.text == "6" and fw.Plate0.vis == 1 and fw.Action.vis == 1 and C.els["#clear:f9"].visible == false, "story 9 FILTERLINE none: no plate, no CLEAR")
    ok(akey9(ws, 5) == false and clears == 2, "story 9 FILTERLINE none: R does nothing")
    -- R while a text box of the window types: left to the box, nothing cleared
    FL.set(fl9, { filters = { "CATEGORY: UI" } })
    local tb9 = require("nucleus.ui.textbox").create{ id = "t9", place = { screen = W, corner = "bottom-right" } }
    tick()
    local savedFocus = F.focus
    F.focus = T.tagged("t9").Box
    ok(akey9(ws, 5) == false and clears == 2, "story 9 filter line: R with focus in a text box returns false, nothing cleared")
    F.focus = savedFocus
    require("nucleus.ui.textbox").remove(tb9)
    do
        -- CLEAR is a focus line of its own: a direction key reaches #clear:f9; Accept there is its Button's (Slate clicks it),
        -- and that click runs onClear
        FO.focusOn(C.els.d9)
        local reached = false
        for _ = 1, 10 do
            if SC.stats().focus == "#clear:f9" then reached = true break end
            T.key(ws, D.down, INV_ACT)
        end
        ok(reached, "story 9 filter line: a direction key reaches CLEAR (#clear:f9)", SC.stats().focus)
        local c0 = clears
        ok(T.key(ws, INV_DIR, A.accept) == false, "story 9 filter line: Accept on CLEAR is left to its Button")
        T.fire(T.CLICK, cb)
        ok(clears == c0 + 1, "story 9 filter line: CLEAR's click (Accept) runs onClear once")
        -- a filter line inside a panel: NavKey 5 finds it (the window's own line shows no CLEAR)
        FL.set(fl9, { filters = {} })
        local pclears = 0
        local PN9 = require("nucleus.ui.panel").create{ id = "f9p", place = { screen = W, corner = "bottom-right" } }
        local flp = FL.create{ id = "f9pl", place = { panel = PN9 }, shown = 1, total = 3, filters = { "SCOPE: HOST" }, onClear = function() pclears = pclears + 1 end }
        tick()
        ok(akey9(ws, 5) == true and pclears == 1 and clears == c0 + 1, "story 9 filter line in a panel: NavKey 5 runs its onClear once")
        FL.remove(flp)
        require("nucleus.ui.panel").remove(PN9)
    end
    -- a throwing onClear: one WARN, it keeps working
    local fthrows = 0
    local flt = FL.create{ id = "f9t", place = { screen = W, corner = "bottom-left" }, shown = 1, total = 2, filters = { "X" },
        onClear = function() fthrows = fthrows + 1; error("boom") end }
    tick()
    local wcl = countLogs("filter line 'f9t' onClear")
    T.fire(T.CLICK, T.tagged("#clear:f9t"))
    T.fire(T.CLICK, T.tagged("#clear:f9t"))
    ok(fthrows == 2 and countLogs("filter line 'f9t' onClear") == wcl + 1, "story 9 filter line: a throwing onClear logs one WARN and keeps working", fthrows)
    FL.remove(flt)
    local nine = {}
    for k = 1, 9 do nine[k] = "F" .. k end
    FL.set(fl9, { filters = nine })
    ok(fw.Plate7.vis == C.VIS.HitTestInvisible and fw.More.vis == C.VIS.HitTestInvisible and fw.MoreText.text == "+1", "story 9 filter line: 9 filters are 8 plates and +1")
    FL.remove(fl9)

    -- ---------------- the confirm dialog
    local got = {}
    ok(CF.open{ title = "DELETE THIS PRESET?", text = "IT GOES FOR GOOD.", confirm = "DELETE", screen = W,
        onConfirm = function() got[#got + 1] = "confirm" end, onCancel = function() got[#got + 1] = "cancel:" .. tostring(CF.isOpen()) end } == true,
        "story 9 CONFIRM: open")
    local crec = C.windows["#confirm"]
    local cw9 = T.screenOf("#confirm")
    ok(crec.open and C.themeOfWindow(crec).name == "polar-night" and SC.stats().focus == "#confirm:cancel" and F.focus == T.tagged("#confirm:cancel").Btn,
        "story 9 CONFIRM: in the window's theme, CANCEL focused (keyboard focus too)", SC.stats().focus)
    ok(C.els["#confirm:title"].text == "DELETE THIS PRESET?" and T.tagged("#confirm:ok").label == "DELETE" and T.tagged("#confirm:cancel").label == "CANCEL"
        and cw9.cardFlat and T.near(cw9.cardFlat[1], NU9.confirm.fill.r) and C.els["#confirm:btns"].place.corner == "bottom-right"
        and C.els["#confirm:title"].panel == nil, "story 9 confirm: its texts and row on the window (as the reset confirm's), labels, card, the row at the right")
    do
        local HI9 = require("nucleus.ui.hints")
        local cbar = HI9._byWindow["#confirm"]
        ok(cbar and cbar.core and cbar.items[1].key == "a" and cbar.items[1].label == "CHOOSE" and cbar.back == true and cbar.backKey == "cancel"
            and require("nucleus.ui.strings").core("cancel") == "CANCEL", "story 9 confirm polar-night: its key hints A CHOOSE, B CANCEL")
    end
    raises(function() CF.open{ title = "AGAIN", text = "TWO.", onConfirm = function() end } end, "nucleus.ui.confirm.open: a confirm is already open", "story 9 confirm twice: refused")
    ok(C.els["#confirm:title"].text == "DELETE THIS PRESET?", "story 9 confirm twice: the first unchanged")
    T.fire(T.CLICK, T.tagged("#confirm:cancel"))
    ok(#got == 1 and got[1] == "cancel:false" and not CF.isOpen() and SC.stats().focus == "d9", "story 9 CONFIRM: CANCEL: onCancel once, after the close; focus back", table.concat(got, ","))
    CF.open{ title = "T", text = "B", onConfirm = function() got[#got + 1] = "confirm" end, screen = W }
    T.fire(T.CLICK, T.tagged("#confirm:ok"))
    ok(got[2] == "confirm" and #got == 2, "story 9 confirm: the confirm button runs onConfirm once")
    CF.open{ title = "T", text = "B", onConfirm = function() got[#got + 1] = "confirm" end, onCancel = function() got[#got + 1] = "esc" end, screen = W }
    ok(T.key(T.screenOf("#confirm"), INV_DIR, A.back) and got[3] == "esc" and not CF.isOpen(), "story 9 confirm: B / Escape cancels")
    -- a confirm record still open whose widget went: the next open runs the old onCancel once, the new one works
    CF.open{ title = "OLD", text = "B", onConfirm = function() got[#got + 1] = "old-ok" end, onCancel = function() got[#got + 1] = "old-cancel" end, screen = W }
    kill(T.screenOf("#confirm"))
    local nGot = #got
    CF.open{ title = "NEW", text = "B", onConfirm = function() got[#got + 1] = "new-ok" end, onCancel = function() got[#got + 1] = "new-cancel" end, screen = W }
    ok(#got == nGot + 1 and got[#got] == "old-cancel" and CF.isOpen() and SC._DLG["#confirm"] ~= nil, "story 9 confirm stale: the old onCancel once, the new confirm open",
        table.concat(got, ","))
    T.fire(T.CLICK, T.tagged("#confirm:ok"))
    ok(#got == nGot + 2 and got[#got] == "new-ok" and not CF.isOpen(), "story 9 confirm stale: the new confirm's button runs its onConfirm", table.concat(got, ","))
    SC.close(W)

    -- nightmare: the centred row (bottom left, moved by half the card's spare width), no key hints
    local Wn9 = SC.open{ id = "D9", theme = "nightmare" }
    CF.open{ title = "T", text = "B", onConfirm = function() end, screen = Wn9 }
    local row9, rec9 = C.els["#confirm:btns"], C.windows["#confirm"]
    local rw9 = T.tagged("#confirm:btns")
    ok(C.themeOfWindow(rec9).name == "nightmare" and row9.place.corner == "bottom-left" and rec9.card and rw9
        and math.abs(row9.place.offset.x - math.max(0, (rec9.card.w - rw9.wd) / 2)) < 1e-6 and T.screenOf("#confirm").cardBox ~= nil,
        "story 9 confirm nightmare: the worn panel card, the button row centred", row9.place.offset.x)
    ok(require("nucleus.ui.hints")._byWindow["#confirm"] == nil, "story 9 confirm nightmare: no key hints (the polar-night confirm's bar dropped at this reopen)")
    CF.close()
    SC.close(Wn9)

    do
        -- M_NN_WornPanel missing: a nightmare drop-down list and confirm draw the flat card in the theme's panel colour
        local WP9 = "/Game/Graphics/MainMenu/Styles/Remaster/M_NN_WornPanel.M_NN_WornPanel"
        F.missing[WP9] = true
        require("nucleus.ui.assets")._reset()
        local Wf9 = SC.open{ id = "D9", theme = "nightmare" }
        local hf9 = DD.create{ id = "d9f", options = { "ONE", "TWO" }, place = { screen = Wf9, corner = "top-left" }, onChange = function() end }
        tick()
        T.fire(DDCLICK, T.tagged("d9f"))
        local flw, flr = T.screenOf("#dd"), C.windows["#dd"]
        ok(DD.isOpen(hf9) and flr.cardLook == "flat" and flw.cardFlat and flw.cardFlat[4] > 0,
            "story 9 dd nightmare, worn panel missing: the flat card in a visible colour", flr.cardLook)
        DD.close(hf9)
        DD.remove(hf9)
        CF.open{ title = "T", text = "B", onConfirm = function() end, screen = Wf9 }
        local fcw, fcr = T.screenOf("#confirm"), C.windows["#confirm"]
        ok(fcr.cardLook == "flat" and fcw.cardFlat and fcw.cardFlat[4] > 0, "story 9 confirm nightmare, worn panel missing: the flat card in a visible colour", fcr.cardLook)
        CF.close()
        SC.close(Wf9)
        F.missing[WP9] = nil
        require("nucleus.ui.assets")._reset()
    end
    do
        -- no screen: the player setting's theme, else nightmare; a click outside cancels (onCancel once, after the close)
        local shared9 = ModRef.GetSharedVariable
        ModRef.GetSharedVariable = function(self, k) if k == "nucleus.ui.theme" then return "polar-night" end return shared9(self, k) end
        ok(CF.open{ title = "T", text = "B", onConfirm = function() end } == true and C.themeOfWindow(C.windows["#confirm"]).name == "polar-night",
            "story 9 confirm without screen, setting polar-night: a polar-night confirm")
        CF.close()
        ModRef.GetSharedVariable = function(self, k) if k == "nucleus.ui.theme" then return "auto" end return shared9(self, k) end
        local outs = {}
        ok(CF.open{ title = "T", text = "B", onConfirm = function() outs[#outs + 1] = "ok" end, onCancel = function() outs[#outs + 1] = "cancel:" .. tostring(CF.isOpen()) end } == true
            and C.themeOfWindow(C.windows["#confirm"]).name == "nightmare", "story 9 confirm without screen, setting auto: a nightmare confirm")
        ModRef.GetSharedVariable = shared9
        local ocw = T.screenOf("#confirm")
        ocw.BackdropHandled = false
        fireHook("Nucleus_OnBackdrop", ocw)
        ok(#outs == 1 and outs[1] == "cancel:false" and not CF.isOpen() and ocw.BackdropHandled == true,
            "story 9 confirm: a click outside cancels, onCancel once after the close", table.concat(outs, ","))
    end
    -- ---------------- themed tooltips
    local function tipBtn(id, th)
        local Wt = SC.open{ id = "D9", theme = th } -- one window id (the test's process is near the 64 ids)
        T.btnHandle9 = B.create{ id = id .. ".b", label = "HOVER", tooltip = "A TIP.", place = { screen = Wt, corner = "top-left" }, onClick = function() end }
        tick()
        return Wt, T.tagged(id .. ".b")
    end
    local Wn, bn = tipBtn("TP9n", "polar-night")
    ok(bn.Btn.tipWidget and bn.Btn.tipWidget.__class == "WBP_NucleusTooltip_C" and bn.Btn.tipWidget.Text.text == "A TIP."
        and bn.Btn.tipWidget.Frame.max == NU9.tooltip.maxWidth, "story 9 TIPLOOK polar-night: core's tooltip widget, the text, its max width")
    local firstTip = bn.Btn.tipWidget
    B.setTooltip(T.btnHandle9, nil)
    ok(bn.Btn.tipWidget == nil and bn.Btn.tip == "", "story 9 tooltip: setTooltip(h, nil) clears the themed widget and the text")
    B.setTooltip(T.btnHandle9, "OTHER")
    ok(bn.Btn.tipWidget and bn.Btn.tipWidget ~= firstTip and bn.Btn.tipWidget.Text.text == "OTHER", "story 9 tooltip: setTooltip(h, 'OTHER') makes a new widget")
    SC.close(Wn)
    local Wg, bg9 = tipBtn("TP9g", "nightmare")
    ok(bg9.Btn.tipWidget and bg9.Btn.tipWidget.__class == "W_ToolTip3_C" and bg9.Btn.tipWidget.Description and bg9.Btn.tipWidget.Description.s == "A TIP.",
        "story 9 TIPLOOK nightmare: the game's W_ToolTip3_C with its Description")
    SC.close(Wg)
    F.missing["/Game/HexTree/Widgets/Elements/W_ToolTip3.W_ToolTip3_C"] = true
    require("nucleus.ui.assets")._reset()
    local w9 = countLogs("tooltips show as plain text")
    local Wm, bm = tipBtn("TP9m", "nightmare")
    ok(bm.Btn.tipWidget == nil and bm.Btn.tip == "A TIP." and countLogs("tooltips show as plain text") == w9 + 1,
        "story 9 tooltip: the class missing: plain text, one WARN")
    SC.close(Wm)
    F.missing["/Game/HexTree/Widgets/Elements/W_ToolTip3.W_ToolTip3_C"] = nil

    -- ---------------- badges and progress
    local BG9 = require("nucleus.ui.badge")
    local PG9 = require("nucleus.ui.progress")
    T.BADGECLASS = cls("/Game/Mods/Nucleus/WBP_NucleusBadge.WBP_NucleusBadge_C")
    T.PROGCLASS = cls("/Game/Mods/Nucleus/WBP_NucleusProgress.WBP_NucleusProgress_C")
    F.assets["/Game/Graphics/ForstbiteSystem/Textures/hp_bar.hp_bar"] = obj({ __asset = "hp_bar" }, "/Game/Graphics/ForstbiteSystem/Textures/hp_bar.hp_bar")
    F.assets["/Game/Graphics/ForstbiteSystem/Textures/hp_bar_fill.hp_bar_fill"] = obj({ __asset = "hp_bar_fill" }, "/Game/Graphics/ForstbiteSystem/Textures/hp_bar_fill.hp_bar_fill")
    local create9b = WBL9.Create
    WBL9.Create = function(self, world, c, owner)
        if c == T.BADGECLASS then
            local w = widget("WBP_NucleusBadge_C", "/Engine/Transient.WBP_NucleusBadge_C_" .. (F.addr + 0x100), 20)
            tagged(w)
            w.Background, w.Text = { SetPadding = function(s9, m) s9.pad = m end }, text9()
            function w:SetBadgeLook(...) self.look = { ... }; self.looks = (self.looks or 0) + 1 end
            return w
        elseif c == T.PROGCLASS then
            local w = widget("WBP_NucleusProgress_C", "/Engine/Transient.WBP_NucleusProgress_C_" .. (F.addr + 0x100), 12)
            tagged(w)
            w.Frame, w.Bar, w.Steps = T.inner(3), T.inner(3), T.inner(1)
            function w.Bar:SetPercent(v) self.percent = v end
            for k = 0, 9 do w["Seg" .. k] = img9(1) end
            function w:SetBarLook(...) self.look = { ... } end
            return w
        end
        return create9b(self, world, c, owner)
    end
    for _, th in ipairs({ "polar-night", "nightmare" }) do
        local TH = theme.themes[th]
        local Wk = SC.open{ id = "D9", theme = th }
        local bh = BG9.create{ id = "b9", text = "LIVE", level = "info", place = { screen = Wk, corner = "top-left" } }
        tick()
        local bw = T.tagged("b9")
        BG9.set(bh, "OFF", "off")
        local off = TH.badge.levels.off
        ok(bw and C.els.b9.level == "off" and bw.Text.text == "OFF" and T.near(bw.look[1], off.fill.r) and T.near(bw.look[5], off.border.r)
            and T.near(bw.Text.color.SpecifiedColor.R, off.ink.r), "story 9 badge " .. th .. ": set(h, 'OFF', 'off') redraws in the off look")
        BG9.set(bh, "X")
        ok(C.els.b9.level == "off" and bw.Text.text == "X" and T.near(bw.Text.color.SpecifiedColor.R, off.ink.r), "story 9 badge " .. th .. ": set(h, 'X') keeps the level")
        BG9.remove(bh)
        local ph = PG9.create{ id = "p9", value = 0.5, place = { screen = Wk, corner = "top-left" } }
        tick()
        local pw = T.tagged("p9")
        PG9.set(ph, 0.3)
        ok(pw and T.near(pw.Bar.percent, 0.3) and pw.Bar.vis == C.VIS.HitTestInvisible and pw.Steps.vis == C.VIS.Collapsed, "story 9 progress " .. th .. ": set(h, 0.3) sets the bar's percent")
        PG9.remove(ph)
        local sh = PG9.create{ id = "p9s", value = 2, steps = 3, place = { screen = Wk, corner = "top-left" } }
        tick()
        local sw = T.tagged("p9s")
        local pg = TH.progress
        local function segIs(k, c) local t = sw["Seg" .. k].tint return t and T.near(t.R, c.r) and T.near(t.G, c.g) and T.near(t.B, c.b) end
        local collapsed = true
        for k = 3, 9 do if sw["Seg" .. k].vis ~= C.VIS.Collapsed then collapsed = false end end
        ok(sw and sw.Steps.vis == C.VIS.HitTestInvisible and segIs(0, pg.fill) and segIs(1, pg.fill) and segIs(2, pg.track) and collapsed,
            "story 9 progress " .. th .. ": steps 3, value 2: segments 0-1 fill, 2 track, 3-9 collapsed")
        local trackTex = sw.Seg2.tex
        PG9.set(sh, 3)
        local fillTex = pg.fillTexture and sw.Seg0.tex or nil
        ok(segIs(2, pg.fill) and sw.Seg2.tex == fillTex and sw.Seg2.tex == sw.Seg0.tex, "story 9 progress " .. th .. ": set(h, 3): segment 2 done, drawn like the ones done from the start",
            tostring(sw.Seg2.tex and sw.Seg2.tex.__asset))
        if pg.trackTexture then ok(trackTex and trackTex.__asset == "hp_bar", "story 9 progress " .. th .. ": the undone segment had the track texture") end
        PG9.remove(sh)
        SC.close(Wk)
    end
    ok(TT.stats().made >= 2, "story 9 tooltip: widgets made", TT.stats().made)
    FO._noChip = true
end

-- ---------------------------------------------------------------- UI design system story 15: choices as drop-downs
-- The matrix rows with fake widgets: a choice in a polar-night window draws as a drop-down (get / set / onChange as before),
-- 13 options and a nightmare window stay arrows, the Theme setting flips the widget both ways (index, enabled, visibility
-- and the place in a panel kept), a re-create with more options swaps back, Left / Right steps (no wrap, once, debounced),
-- a choice handle is refused by dropdown.* and a drop-down's id by dropdown.create. No new public entry point (no
-- bad-input cases: choice.create / get / set keep their checks). The screenshot in the Mod Manager popup is deferred.
do
    local DD = require("nucleus.ui.dropdown")
    local PN = require("nucleus.ui.panel")
    local shared = ModRef.GetSharedVariable
    local function setting(v) ModRef.GetSharedVariable = function(self, k) if k == "nucleus.ui.theme" then return v end return shared(self, k) end end
    FO._noChip = false
    local got = {}
    local function rec(id) return function(h, i, t) got[#got + 1] = { id = id, h = h, i = i, t = t } end end
    local function n(id) local c = 0 for _, e in ipairs(got) do if e.id == id then c = c + 1 end end return c end
    local function kindOf(id) return C.els[id].kind end
    local function cls(id) local w = T.tagged(id) return w and w.__class end
    local five = { "ONE", "TWO", "THREE", "FOUR", "FIVE" }
    local many = {}
    for i = 1, 13 do many[i] = "M" .. i end
    local Wn = SC.open{ id = "D9", theme = "polar-night" }
    local win = T.screenOf("D9")
    local pan = PN.create{ id = "c15p", place = { screen = Wn, corner = "top-left" }, layout = "vertical" }
    local ch1 = CH.create{ id = "c15a", options = five, selected = 2, place = { panel = pan }, onChange = rec("a") }
    local ch2 = CH.create{ id = "c15b", options = five, place = { panel = pan }, onChange = rec("b") }
    local ch3 = CH.create{ id = "c15c", options = five, place = { panel = pan }, onChange = rec("c") }
    tick(); tick()
    ok(kindOf("c15a") == "dropdown" and C.els["c15a"].fromChoice == true and cls("c15a") == "WBP_NucleusDropdown_C",
        "story 15 create: 5 options in a polar-night window draw as a drop-down")
    local i, t = CH.get(ch1)
    ok(i == 2 and t == "TWO" and type(t) == "string" and T.tagged("c15a").Value.text == "TWO", "story 15 get: index and the option string, as a choice returns them")
    CH.set(ch1, 4)
    local i2, t2 = CH.get(ch1)
    ok(i2 == 4 and t2 == "FOUR" and T.tagged("c15a").Value.text == "FOUR" and n("a") == 0, "story 15 set: the drop-down shows it, onChange is not called")
    ok(tostring(ch1) == "choice 'c15a'", "story 15: the handle is still a choice's", tostring(ch1))
    -- handles and ids
    T.bad(function() DD.get(ch1) end, "nucleus.ui.dropdown.get: not a drop-down handle ('c15a' is a choice)", "story 15 dropdown.get on a choice handle: refused")
    T.bad(function() DD.set(ch1, 1) end, "not a drop-down handle ('c15a' is a choice)", "story 15 dropdown.set on a choice handle: refused")
    T.bad(function() DD.create{ id = "c15a", options = { "X" }, onChange = function() end, place = { screen = Wn, corner = "top-left" } } end,
        "id 'c15a' is already a choice of this mod", "story 15 dropdown.create with a choice's id: refused")
    local dh = DD.create{ id = "c15d", options = { "X" }, onChange = function() end, place = { screen = Wn, corner = "top-left" } }
    T.bad(function() CH.get(dh) end, "nucleus.ui.choice.get: not a choice handle ('c15d' is a drop-down)", "story 15 choice.get on a real drop-down handle: refused")
    DD.remove(dh)
    -- pad / keys: Left / Right on the focused drop-down
    tick()
    SC.focus(ch1)
    ok(T.agree("c15a"), "story 15 pad: the drop-down is the focus", SC.stats().focus)
    clock = clock + 300000
    ok(T.key(win, D.right, INV_ACT) and CH.get(ch1) == 5 and n("a") == 1 and got[#got].i == 5 and got[#got].t == "FIVE" and got[#got].h == ch1,
        "story 15 pad: Right steps one option, onChange(handle, index, option) once")
    clock = clock + 300000
    ok(T.key(win, D.right, INV_ACT) and CH.get(ch1) == 5 and n("a") == 1, "story 15 pad: Right at the end is ignored (no wrap, no onChange)")
    clock = clock + 300000
    T.key(win, D.left, INV_ACT)
    ok(CH.get(ch1) == 4 and n("a") == 2 and T.tagged("c15a").Value.text == "FOUR", "story 15 pad: Left steps back")
    T.key(win, D.left, INV_ACT)
    ok(CH.get(ch1) == 4 and n("a") == 2, "story 15 pad: a repeat inside 250 ms is one step")
    -- story 46: a drop-down standing in for a game picker (gamePicker, not fromChoice) steps the same way
    do
        local gp = DD.create{ id = "c46g", options = { "A", "B", "C" }, selected = 2, place = { panel = pan }, onChange = rec("g") }
        C.els["c46g"].gamePicker = true
        tick()
        SC.focus(gp)
        clock = clock + 300000
        T.key(win, D.right, INV_ACT)
        ok(n("g") == 1 and got[#got].i == 3 and got[#got].t == "C" and select(1, DD.get(gp)) == 3, "story 46 pad: Right on a game picker's drop-down fires onChange with index 3")
        clock = clock + 300000
        T.key(win, D.right, INV_ACT)
        ok(n("g") == 1 and select(1, DD.get(gp)) == 3, "story 46 pad: Right at the end is ignored (no wrap)")
        clock = clock + 300000
        T.key(win, D.left, INV_ACT)
        ok(n("g") == 2 and got[#got].i == 2 and select(1, DD.get(gp)) == 2, "story 46 pad: Left steps back, onChange with index 2")
        clock = clock + 300000
        T.key(win, D.left, INV_ACT)
        clock = clock + 300000
        T.key(win, D.left, INV_ACT)
        ok(n("g") == 3 and select(1, DD.get(gp)) == 1, "story 46 pad: Left at the first option is ignored (no wrap)")
        DD.remove(gp)
        tick()
        SC.focus(ch1)
    end
    -- live: the setting flips both ways; index, enabled, visibility and the place in the panel stay
    CH.setEnabled(ch2, false)
    CH.set(ch2, 3)
    CH.setVisible(ch3, false)
    local function order() local o = {} for _, e in ipairs(C.els["c15p"].children) do o[#o + 1] = e.id end return table.concat(o, "|") end
    local function boxOrder()
        local pw = T.tagged("c15p")
        local o = {}
        for _, c in ipairs(pw.VBox.children) do o[#o + 1] = tostring(c.tag) end
        return table.concat(o, "|")
    end
    local before = boxOrder()
    setting("nightmare")
    tick()
    ok(kindOf("c15a") == "choice" and C.els["c15a"].fromChoice == nil and cls("c15a") == "WBP_NucleusChoice_C" and CH.get(ch1) == 4,
        "story 15 live (nightmare): the arrows again, the index kept")
    ok(C.els["c15b"].enabled == false and CH.get(ch2) == 3 and C.els["c15c"].visible == false and order() == "c15a|c15b|c15c",
        "story 15 live (nightmare): enabled, visibility and the order in the panel kept", order())
    setting("polar-night")
    tick()
    ok(kindOf("c15a") == "dropdown" and cls("c15a") == "WBP_NucleusDropdown_C" and CH.get(ch1) == 4 and T.tagged("c15a").Value.text == "FOUR",
        "story 15 live (polar-night): the drop-down again, the index kept and shown")
    ok(C.els["c15b"].enabled == false and T.tagged("c15b").Btn.enabled == false and C.els["c15c"].visible == false and order() == "c15a|c15b|c15c",
        "story 15 live (polar-night): a disabled one stays disabled, a hidden one hidden, the order kept")
    ok(boxOrder() == before and n("a") == 2 and n("b") == 0, "story 15 live: the panel's widgets in their order, no onChange from a swap", boxOrder() .. " vs " .. before)
    -- a re-created choice with the same id and more options swaps back
    local ch1b = CH.create{ id = "c15a", options = many, selected = 13, place = { panel = pan }, onChange = rec("a2") }
    tick()
    ok(ch1b == ch1 and kindOf("c15a") == "choice" and cls("c15a") == "WBP_NucleusChoice_C" and CH.get(ch1) == 13 and select(2, CH.get(ch1)) == "M13",
        "story 15 re-create: 13 options swap back to arrows, same handle")
    ok(order() == "c15a|c15b|c15c" and boxOrder() == before, "story 15 re-create: its place in the panel kept", order())
    CH.create{ id = "c15a", options = { "P", "Q" }, selected = 2, place = { panel = pan }, onChange = rec("a3") }
    tick()
    ok(kindOf("c15a") == "dropdown" and select(2, CH.get(ch1)) == "Q" and T.tagged("c15a").Value.text == "Q" and order() == "c15a|c15b|c15c",
        "story 15 re-create: fewer options swap to a drop-down again")
    -- a choice with 13 options made new in a polar-night window stays arrows; 12 is a drop-down
    local twelve = {}
    for k = 1, 12 do twelve[k] = "T" .. k end
    CH.create{ id = "c15m", options = many, place = { screen = Wn, corner = "top-left" }, onChange = rec("m") }
    CH.create{ id = "c15t", options = twelve, place = { screen = Wn, corner = "top-left" }, onChange = rec("t") }
    tick()
    ok(kindOf("c15m") == "choice" and kindOf("c15t") == "dropdown", "story 15 limit: 13 options stay arrows, 12 draw as a drop-down")
    -- a nightmare window: arrows, and its arrow still steps
    local Wm = SC.open{ id = "TH1", theme = "nightmare" }
    setting("auto")
    tick()
    local cn = CH.create{ id = "c15n", options = five, place = { screen = Wm, corner = "top-left" }, onChange = rec("n") }
    tick()
    ok(kindOf("c15n") == "choice" and cls("c15n") == "WBP_NucleusChoice_C", "story 15 nightmare window: arrows")
    T.fire(T.NEXT, T.tagged("c15n"))
    ok(CH.get(cn) == 2 and n("n") == 1, "story 15 nightmare window: the arrow still steps, onChange once")
    -- removing a swapped choice: its handle was a choice's
    CH.remove(ch3)
    T.bad(function() CH.get(ch3) end, "was removed", "story 15: a removed choice's handle raises as removed")
    SC.close(Wm)
    SC.close(Wn)
    ModRef.GetSharedVariable = shared
    FO._noChip = true
end


-- ---------------------------------------------------------------- UI design system story 23: a mouse-only checkbox
-- checkbox.create{ focusable = false }: keys and the pad skip it (the row's first focusable is its other control), a
-- click still toggles it; creating the same id again sets the flag again.
do
    local W23 = SC.open{ id = "R36" }
    local L23 = LS.create{ id = "f23l", place = { screen = W23, corner = "top-left" }, size = { 600, 400 } }
    local r23 = RS.create{ id = "f23r", place = { list = L23 } }
    local cbn, cbv = 0, nil
    local h23 = CK.create{ id = "f23c", place = { row = r23 }, onChange = function(_, v) cbn, cbv = cbn + 1, v end, focusable = false }
    B.create{ id = "f23b", place = { row = r23 }, icon = { icon = "gear" }, iconSize = 28, dimmed = true, onClick = T.rec("f23b") }
    tick()
    ok(FO.focusable(C.els["f23c"]) == false and FO.focusable(C.els["f23b"]) == true, "story 23: a checkbox made with focusable = false is no focus stop")
    local before23 = SC.stats().focus
    F.focus = T.tagged("f23c").Btn -- Slate gives the clicked button the keyboard focus
    T.fire(T.CLICK, T.tagged("f23c"))
    ok(cbn == 1 and cbv == true and CK.get(h23) == true, "story 23: a mouse-only checkbox still toggles on a click")
    ok(F.focus ~= T.tagged("f23c").Btn and SC.stats().focus == before23 and T.agree(before23), "story 23: the click hands keyboard focus back to the model's element (no unknown focus holder)")
    CK.create{ id = "f23c", place = { row = r23 }, onChange = function() end }
    tick()
    ok(FO.focusable(C.els["f23c"]) == true, "story 23: the same id made again without the key is a focus stop again")
    CK.create{ id = "f23c", place = { row = r23 }, onChange = function() end, focusable = false }
    tick()
    ok(FO.focusable(C.els["f23c"]) == false, "story 23: and focusable = false again takes it out")
    SC.close(W23)
end

-- ---------------------------------------------------------------- UI design system story 29: a mouse-only checkbox is never chipped
-- With the chip on and in the keys input mode, a clicked focusable = false checkbox never gets the focus chip (chipOn
-- stays nil through the click, the ticks after it and key presses), while a focusable one in the same list does.
do
    local savedNoChip = FO._noChip
    FO._noChip = false
    FO._input("keys")
    local W29 = SC.open{ id = "CKR", theme = "polar-night" } -- the chip is drawn in polar-night (alpha 0 in nightmare)
    local wk29 = T.screenOf("CKR")
    local L29 = LS.create{ id = "k29l", place = { screen = W29, corner = "top-left" }, size = { 600, 400 } }
    local r29a = RS.create{ id = "k29ra", place = { list = L29 } }
    local n29 = 0
    local h29 = CK.create{ id = "k29m", place = { row = r29a }, onChange = function() n29 = n29 + 1 end, focusable = false }
    local r29b = RS.create{ id = "k29rb", place = { list = L29 } }
    CK.create{ id = "k29f", place = { row = r29b }, onChange = function() end }
    tick()
    ok(C.els["k29m"].chipOn == nil, "story 29: a mouse-only checkbox isn't chipped on open")
    F.focus = T.tagged("k29m").Btn -- Slate gives the clicked button the keyboard focus
    T.fire(T.CLICK, T.tagged("k29m"))
    ok(n29 == 1 and CK.get(h29) == true, "story 29: the mouse-only checkbox toggles on a click")
    ok(C.els["k29m"].chipOn == nil, "story 29: the click doesn't chip it")
    tick(); tick()
    ok(C.els["k29m"].chipOn == nil, "story 29: nor do the ticks after it")
    FO._input("keys")
    T.key(wk29, D.down, INV_ACT); tick()
    T.key(wk29, D.up, INV_ACT); tick()
    ok(C.els["k29m"].chipOn == nil, "story 29: nor key presses (keys skip it)")
    T.fire(T.CLICK, T.tagged("k29m")); tick()
    ok(n29 == 2 and CK.get(h29) == false and C.els["k29m"].chipOn == nil, "story 29: unticked by a second click, still not chipped")
    FO._input("keys"); tick()
    -- the window id is shared with earlier blocks (the mod's 64 are used up), so walk to the focusable box by keys
    for _ = 1, 12 do
        if SC.stats().focus == "k29f" then break end
        T.key(wk29, D.down, INV_ACT); tick()
        ok(C.els["k29m"].chipOn == nil, "story 29: walking the window by keys never chips the mouse-only checkbox")
    end
    ok(SC.stats().focus == "k29f" and C.els["k29f"].chipOn ~= nil and C.els["k29m"].chipOn == nil,
        "story 29: in keys mode the focusable checkbox in the same list holds focus and is chipped (the chip is on)",
        tostring(SC.stats().focus) .. "|" .. tostring(FO._mode()) .. "|" .. tostring(C.els["k29f"].chipOn))
    SC.close(W29)
    FO._noChip = savedNoChip
end

-- ---------------------------------------------------------------- UI design system story 25: bound actions, list freeze
do
    local W25 = SC.open{ id = "R36" }
    local L25 = LS.create{ id = "b25l", place = { screen = W25, corner = "top-left" }, size = { 600, 400 } }
    local r25 = RS.create{ id = "b25r", place = { list = L25 } }
    local function lastLog() return logs[#logs] end
    local function wcount() return countLogs("action refused") end
    -- button: bound click, refused click (one WARN), check raises, non-boolean, no target, re-create
    local alive, checks = true, 0
    local function chk(t) checks = checks + 1 return alive end
    B.create{ id = "b25b", label = "GO", place = { row = r25 }, onClick = T.rec("b25b"), target = "modA", check = chk }
    B.create{ id = "b25p", label = "PLAIN", place = { row = r25 }, onClick = T.rec("b25p") }
    tick()
    T.fire(T.CLICK, T.tagged("b25b"))
    local e = T.last("b25b")
    ok(e and e.a == "modA" and T.ncalls("b25b") == 1 and checks == 1, "25 bound click: onClick(handle, target) when check is true")
    alive = false
    local w0 = wcount()
    T.fire(T.CLICK, T.tagged("b25b"))
    ok(T.ncalls("b25b") == 1 and wcount() == w0 + 1, "25 target gone: handler not run, exactly one WARN", wcount() - w0)
    ok(lastLog():find("button 'b25b'", 1, true) and lastLog():find("modA", 1, true) and lastLog():find("target is gone", 1, true), "25 the WARN names the element, the target and the reason", lastLog())
    B.create{ id = "b25b", label = "GO", place = { row = r25 }, onClick = T.rec("b25b"), target = "modB", check = function() error("nope\nsecond line") end }
    w0 = wcount()
    T.fire(T.CLICK, T.tagged("b25b"))
    ok(T.ncalls("b25b") == 1 and wcount() == w0 + 1 and lastLog():find("check raised: ", 1, true) and lastLog():find("nope", 1, true) and not lastLog():find("second line", 1, true) and C.inDispatch == 0,
        "25 check raises: refused, one WARN with the first error line", lastLog())
    B.create{ id = "b25b", label = "GO", place = { row = r25 }, onClick = T.rec("b25b"), target = 7, check = function() return "yes" end }
    w0 = wcount()
    T.fire(T.CLICK, T.tagged("b25b"))
    ok(T.ncalls("b25b") == 1 and wcount() == w0 + 1, "25 check returns a non-boolean: refused, one WARN")
    B.create{ id = "b25b", label = "GO", place = { row = r25 }, onClick = T.rec("b25b"), target = string.rep("x", 100), check = function() return false end }
    T.fire(T.CLICK, T.tagged("b25b"))
    ok(lastLog():find(string.rep("x", 64) .. "...", 1, true) and not lastLog():find(string.rep("x", 65), 1, true), "25 the logged target is capped at 64 bytes", lastLog())
    B.create{ id = "b25b", label = "GO", place = { row = r25 }, onClick = T.rec("b25b"), target = "modC" } -- no check: always passes
    T.fire(T.CLICK, T.tagged("b25b"))
    ok(T.ncalls("b25b") == 2 and T.last("b25b").a == "modC", "25 re-create: the new target is used at the next click (no check: passes)")
    T.fire(T.CLICK, T.tagged("b25p"))
    local ep = T.last("b25p")
    ok(ep and ep.a == nil and ep.h ~= nil, "25 no target: onClick(handle) as before")
    B.create{ id = "b25b", label = "GO", place = { row = r25 }, onClick = T.rec("b25b") }
    T.fire(T.CLICK, T.tagged("b25b"))
    ok(T.last("b25b").a == nil, "25 re-created without a target: unbound again")
    -- checkbox: handler gets (checked, target); a refused click leaves the state
    local calls, ok25 = {}, true
    local ch = CK.create{ id = "b25c", place = { row = r25 }, onChange = function(h, v, t) calls[#calls + 1] = { v, t } end, target = "modK", check = function() return ok25 end }
    tick()
    T.fire(T.CLICK, T.tagged("b25c"))
    ok(#calls == 1 and calls[1][1] == true and calls[1][2] == "modK" and CK.get(ch) == true, "25 checkbox: onChange(handle, checked, target)")
    ok25 = false
    w0 = wcount()
    T.fire(T.CLICK, T.tagged("b25c"))
    ok(#calls == 1 and CK.get(ch) == true and wcount() == w0 + 1, "25 checkbox: a refused click leaves the state as it was, one WARN")
    CK.create{ id = "b25c2", place = { row = r25 }, onChange = function(h, v, t) calls[#calls + 1] = { v, t, "plain" } end }
    tick()
    T.fire(T.CLICK, T.tagged("b25c2"))
    ok(calls[#calls][3] == "plain" and calls[#calls][2] == nil, "25 checkbox without target: unchanged arguments")
    -- row marker: onReset(handle, how, target)
    local resets, ok2 = {}, true
    local rm = RS.create{ id = "b25m", place = { list = L25 }, marker = true, onReset = function(h, how, t) resets[#resets + 1] = { how, t } end, target = "modR", check = function() return ok2 end }
    B.create{ id = "b25mb", label = "M", place = { row = rm }, onClick = function() end }
    tick()
    RS.setMarker(rm, true)
    T.fire("Nucleus_OnMarker", T.tagged("b25m"))
    ok(#resets == 1 and resets[1][1] == "click" and resets[1][2] == "modR", "25 row: onReset(handle, how, target)")
    ok2 = false
    w0 = wcount()
    T.fire("Nucleus_OnMarker", T.tagged("b25m"))
    ok(#resets == 1 and wcount() == w0 + 1, "25 row: a refused reset does not run onReset, one WARN")
    -- re-create (same id) replaces or clears the binding on a checkbox and a row (review of story 25)
    CK.create{ id = "b25c", place = { row = r25 }, onChange = function(h, v, t) calls[#calls + 1] = { v, t, "re" } end, target = "modK2", check = function() return false end }
    w0 = wcount()
    T.fire(T.CLICK, T.tagged("b25c"))
    ok(calls[#calls][3] ~= "re" and wcount() == w0 + 1, "25 checkbox re-create: the new check gates")
    CK.create{ id = "b25c", place = { row = r25 }, onChange = function(h, v, t) calls[#calls + 1] = { v, t, "re" } end }
    T.fire(T.CLICK, T.tagged("b25c"))
    ok(calls[#calls][3] == "re" and calls[#calls][2] == nil, "25 checkbox re-created without a target: unbound again")
    RS.create{ id = "b25m", place = { list = L25 }, marker = true, onReset = function(h, how, t) resets[#resets + 1] = { how, t, "re" } end, target = "modR2" }
    T.fire("Nucleus_OnMarker", T.tagged("b25m"))
    ok(resets[#resets][3] == "re" and resets[#resets][2] == "modR2", "25 row re-create: the new target is used")
    RS.create{ id = "b25m", place = { list = L25 }, marker = true, onReset = function(h, how, t) resets[#resets + 1] = { how, t, "re2" } end }
    T.fire("Nucleus_OnMarker", T.tagged("b25m"))
    ok(resets[#resets][3] == "re2" and resets[#resets][2] == nil, "25 row re-created without a target: unbound again")
    -- a check that removes its own element: the action is refused (the handler never runs on a removed element)
    local gone = {}
    local bg
    bg = B.create{ id = "b25g", label = "G", place = { row = r25 }, onClick = function() gone[#gone + 1] = true end, target = "modG", check = function() B.remove(bg) return true end }
    tick()
    w0 = wcount()
    T.fire(T.CLICK, T.tagged("b25g"))
    ok(#gone == 0 and wcount() == w0 + 1, "25 a check that removes its element: refused, one WARN")
    -- bad input
    local BC, KC, RC, LC = "nucleus.ui.button.create: ", "nucleus.ui.checkbox.create: ", "nucleus.ui.row.create: ", "nucleus.ui.list."
    local function bb(o) o.id, o.label, o.place, o.onClick = "b25x", "X", { row = r25 }, function() end return function() return B.create(o) end end
    T.bad(bb{ target = "" }, BC .. "target must be a string of 1 to 128 bytes or an integer, got a string of 0 bytes", "25 bad: empty target")
    T.bad(bb{ target = string.rep("a", 129) }, BC .. "target must be a string of 1 to 128 bytes or an integer, got a string of 129 bytes", "25 bad: 129-byte target")
    T.bad(bb{ target = 1.5 }, BC .. "target must be a string of 1 to 128 bytes or an integer, got 1.5", "25 bad: float target")
    T.bad(bb{ target = {} }, BC .. "target must be a string of 1 to 128 bytes or an integer, got table", "25 bad: table target")
    T.bad(bb{ check = function() end }, BC .. "check needs a target", "25 bad: check without target")
    T.bad(bb{ target = "a", check = 5 }, BC .. "check must be a function or nil, got 5", "25 bad: check not a function")
    ok(C.els["b25x"] == nil, "25 bad: nothing created")
    T.bad(function() return CK.create{ id = "b25y", place = { row = r25 }, onChange = function() end, target = false } end, KC .. "target must be a string of 1 to 128 bytes or an integer, got boolean", "25 bad: checkbox target = false")
    T.bad(function() return RS.create{ id = "b25z", place = { list = L25 }, target = "a" } end, RC .. "target needs the handler it is passed to (onReset on a row)", "25 bad: target on a row without onReset")
    T.bad(function() return RS.create{ id = "b25z", place = { list = L25 }, marker = true, onReset = function() end, check = print } end, RC .. "check needs a target", "25 bad: row check without target")
    -- freeze
    local seen = {}
    local function onF(l, row) seen[#seen + 1] = row.id end
    local LF = LS.create{ id = "b25f", place = { screen = W25, corner = "top-right" }, size = { 300, 200 }, onFocus = onF }
    local fr = {}
    for i = 1, 3 do
        fr[i] = RS.create{ id = "b25fr" .. i, place = { list = LF } }
        B.create{ id = "b25fb" .. i, label = "B", place = { row = fr[i] }, onClick = function() end }
    end
    tick()
    local function mv(i) FO._noteRow(C.els["b25fb" .. i]) end
    mv(1)
    ok(#seen == 1 and seen[1] == "b25fr1" and LS.isFrozen(LF) == false, "25 freeze: unfrozen list fires onFocus", #seen)
    LS.setFrozen(LF, true)
    ok(LS.isFrozen(LF) == true, "25 freeze: isFrozen after setFrozen(true)")
    mv(2); mv(3)
    ok(#seen == 1, "25 freeze: focus moves while frozen make no onFocus", #seen)
    LS.setFrozen(LF, false)
    ok(#seen == 2 and seen[2] == "b25fr3" and LS.isFrozen(LF) == false, "25 thaw: one catch-up onFocus for the current row", #seen)
    LS.setFrozen(LF, true); mv(2); mv(3); LS.setFrozen(LF, false)
    ok(#seen == 2, "25 thaw: none when the focus returned to the last fired row", #seen)
    LS.setFrozen(LF, true); mv(1)
    LS.setFrozen(LF, true); LS.setFrozen(LF, false)
    ok(#seen == 3 and seen[3] == "b25fr1", "25 thaw: setFrozen(true) twice then false: one catch-up", #seen)
    LS.setFrozen(LF, false)
    ok(#seen == 3, "25 thaw: setFrozen(false) on a thawed list: nothing", #seen)
    -- freezeWhenCovered
    LS.create{ id = "b25f", place = { screen = W25, corner = "top-right" }, size = { 300, 200 }, freezeWhenCovered = true, onFocus = onF }
    ok(LS.isFrozen(LF) == false, "25 covered: on top the list is not frozen")
    local W25b = SC.open{ id = "U18" }
    tick()
    ok(LS.isFrozen(LF) == true, "25 covered: a window above freezes the list")
    mv(2)
    ok(#seen == 3, "25 covered: no onFocus while covered", #seen)
    SC.close(W25b)
    tick()
    ok(LS.isFrozen(LF) == false and #seen == 4 and seen[4] == "b25fr2", "25 covered: closing that window thaws it with one catch-up on the UI tick", #seen)
    LS.create{ id = "b25f", place = { screen = W25, corner = "top-right" }, size = { 300, 200 }, onFocus = onF }
    local W25c = SC.open{ id = "U18" }
    tick()
    ok(LS.isFrozen(LF) == false, "25 covered: re-created without the key: not frozen when covered")
    SC.close(W25c)
    -- bad input
    T.bad(function() return LS.setFrozen(LF, 1) end, LC .. "setFrozen: frozen must be a boolean, got 1", "25 bad: setFrozen(h, 1)")
    T.bad(function() return LS.setFrozen(LF) end, LC .. "setFrozen: frozen must be a boolean, got nil", "25 bad: setFrozen(h)")
    raises(function() LS.setFrozen(nil, true) end, "nucleus.ui.list.setFrozen", "25 bad: setFrozen(nil, true)")
    raises(function() LS.isFrozen("x") end, "nucleus.ui.list.isFrozen", "25 bad: isFrozen('x')")
    T.bad(function() return LS.create{ id = "b25f", place = { screen = W25, corner = "top-right" }, size = { 300, 200 }, freezeWhenCovered = "yes" } end, LC .. "create: freezeWhenCovered must be a boolean or nil, got 'yes'", "25 bad: freezeWhenCovered = 'yes'")
    SC.close(W25)
end
-- ---------------------------------------------------------------- UI design system story 24: only the top window takes input
-- Every open window is Visible only when it is the global top (the largest Z in the shared registry) and HitTestInvisible
-- otherwise, read from the real widget; repaired with one WARN naming the window and the path; across two states (a fake
-- foreign Z); never raising.
do
    local VIS = require("nucleus.ui.common").VIS
    local ZK = SC._OPEN_Z_KEY
    -- the earlier blocks used up the 64 window ids: forget the closed windows' records
    for id, wrec in pairs(C.windows) do if not wrec.open and not wrec.internal then C.windows[id] = nil end end
    local function vis(id) local w = T.screenOf(id) return w and w.vis end
    local function onlyTop(top, others, what)
        ok(vis(top) == VIS.Visible, what .. ": " .. top .. " is Visible", vis(top))
        for _, o in ipairs(others) do ok(vis(o) == VIS.HitTestInvisible, what .. ": " .. o .. " is HitTestInvisible", vis(o)) end
    end
    local function warns(text) return countLogs(text) end

    -- open, open, open; close the top; close a middle one
    local A = SC.open{ id = "TI1" }
    onlyTop("TI1", {}, "one window")
    local B = SC.open{ id = "TI2" }
    onlyTop("TI2", { "TI1" }, "two windows")
    local Cw = SC.open{ id = "TI3" }
    onlyTop("TI3", { "TI1", "TI2" }, "three windows")
    SC.close(Cw)
    onlyTop("TI2", { "TI1" }, "the top closed")
    local D = SC.open{ id = "TI4" }
    SC.close(B) -- a middle window closes: closing a window closes those above it too ("parent")
    onlyTop("TI1", {}, "a middle one closed (the ones above go with it)")
    ok(not SC.isOpen(D), "a middle close takes the window above with it")
    SC.close(A)

    -- a lower window found Visible (drifted): repaired with exactly one WARN naming the window and the path
    local L = SC.open{ id = "TIL" }
    local U = SC.open{ id = "TIU" }
    local lw = T.screenOf("TIL")
    local n0 = warns("only the top window takes input")
    lw.vis = VIS.Visible -- something else changed it
    SC._enforceTop("test path")
    ok(lw.vis == VIS.HitTestInvisible, "drift: the lower window is HitTestInvisible again")
    ok(warns("only the top window takes input") == n0 + 1 and countLogs("window 'TIL'") >= 1 and countLogs("path: test path") >= 1, "drift: one WARN naming the window and the path")
    local writes = 0
    local sv = lw.SetVisibility
    function lw:SetVisibility(v) writes = writes + 1 return sv(self, v) end
    SC._enforceTop("test path")
    SC._enforceTop("tick")
    ok(writes == 0 and warns("only the top window takes input") == n0 + 1, "a second check: no write, no WARN")
    lw.vis = VIS.Visible
    SC._enforceTop("test path")
    ok(lw.vis == VIS.HitTestInvisible and warns("only the top window takes input") == n0 + 1, "the same drift on the same path again: repaired, no second WARN")
    lw.vis = VIS.Visible
    SC._enforceTop("another path")
    ok(lw.vis == VIS.HitTestInvisible and warns("only the top window takes input") == n0 + 2, "a drift on another path: one more WARN")
    lw.SetVisibility = sv
    -- the top found HitTestInvisible: repaired too
    local uw = T.screenOf("TIU")
    uw.vis = VIS.HitTestInvisible
    SC._enforceTop("top path")
    ok(uw.vis == VIS.Visible, "the top window found HitTestInvisible is Visible again")

    -- retheme while two windows are open (SC._liveTheme through the player's setting): visibility unchanged
    local th = require("nucleus.ui.common")
    local prevPlayer = th.playerTheme
    th.playerTheme = function() return "nightmare" end
    SC._liveTheme()
    th.playerTheme = prevPlayer
    onlyTop("TIU", { "TIL" }, "after a live retheme")
    -- a retheme while a third window (a popup) is above both, the player's setting changing back
    local P3 = SC.open{ id = "TIP" }
    th.playerTheme = function() return "polar-night" end
    SC._liveTheme()
    th.playerTheme = prevPlayer
    onlyTop("TIP", { "TIL", "TIU" }, "a live retheme with a popup above")
    SC.close(P3)
    onlyTop("TIU", { "TIL" }, "the popup closed")
    -- a re-fit and an element change in the lower window
    local rl = T.screenOf("TIL")
    rl.vis = VIS.Visible
    X.create{ id = "ti.el", text = "x", place = { screen = L, corner = "top-left" } }
    tick()
    ok(rl.vis == VIS.HitTestInvisible, "an element added to the lower window: it stays off input (repaired by the change or the tick)")
    X.remove(C.els["ti.el"].handle)
    rl.vis = VIS.Visible
    SC._refit(T and require("nucleus.ui.common").windows["TIL"], false)
    ok(rl.vis == VIS.HitTestInvisible, "a re-fit of the lower window leaves it off input")

    -- two states: another state's window above ours (the shared registry), then below
    local other = T.screenOf("TIU").z + 50
    local before = ModRef:GetSharedVariable(ZK) or ""
    ModRef:SetSharedVariable(ZK, before .. "," .. other)
    tick()
    ok(vis("TIL") == VIS.HitTestInvisible and vis("TIU") == VIS.HitTestInvisible, "two states: another state's window on top: ours are both off input (a tick)")
    SC.close(U) -- our top closes: the one below is still under the other state's window
    ok(vis("TIL") == VIS.HitTestInvisible, "two states: a close of ours doesn't give input to the window under the other state's")
    local base = SC._openZs()
    for i, z in ipairs(base) do if z == other then table.remove(base, i) break end end
    local baseStr = table.concat((function() local t = {} for i, z in ipairs(base) do t[i] = tostring(z) end return t end)(), ",")
    ModRef:SetSharedVariable(ZK, baseStr)
    tick()
    ok(vis("TIL") == VIS.Visible, "two states: the other window gone: ours is the top again (a tick)")
    -- a window of ours between two foreign ones is off input as well
    local zl = T.screenOf("TIL").z
    ModRef:SetSharedVariable(ZK, (ModRef:GetSharedVariable(ZK) or "") .. "," .. (zl + 1))
    tick()
    ok(vis("TIL") == VIS.HitTestInvisible, "two states: a window of another state above ours (z + 1)")
    ModRef:SetSharedVariable(ZK, baseStr)

    -- never raises: a widget whose GetVisibility / SetVisibility throw; a window that is closed; a dead widget
    local tw = T.screenOf("TIL")
    local gv, sv2 = tw.GetVisibility, tw.SetVisibility
    tw.GetVisibility = function() error("boom") end
    tw.SetVisibility = function() error("boom") end
    ok(pcall(SC._enforceTop, "boom"), "a throwing widget: the check doesn't raise")
    tw.GetVisibility, tw.SetVisibility = gv, sv2
    tick()
    ok(vis("TIL") == VIS.Visible, "the widget answering again: it is right again")
    ok(pcall(SC._enforceTop, nil), "a nil reason doesn't raise")
    SC.close(L)
    ok(pcall(SC._enforceTop, "nothing open") and not SC.isOpen(L), "no window open: nothing to do")
    -- loseAll
    local M1, M2 = SC.open{ id = "TIM1" }, SC.open{ id = "TIM2" }
    SC._loseAll("test")
    ok(not SC.isOpen(M1) and not SC.isOpen(M2) and pcall(SC._enforceTop, "after lost"), "loseAll: both closed, the check is a no-op")
end

-- ---------------------------------------------------------------- UI design system story 38: one keyboard map
-- NavKey 6 Delete (row reset), 7 Shift+Delete (tab reset), 8 Ctrl+F (actions.search), 9 F2 (actions.details), 10 F1
-- (actions.fulltext); X, Y and R (NavKey 1, 2, 5 on a pad only) and Q / E typing.
do
    local TABS = require("nucleus.ui.tabs")
    local TBm = require("nucleus.ui.textbox")
    local HI = require("nucleus.ui.hints")
    FO._noChip = false
    local log32 = {}
    local function rec32(id) return function(h, a) log32[#log32 + 1] = id .. ":" .. tostring(a == nil and h or a) end end
    local function n32(id) local n = 0 for _, e in ipairs(log32) do if e:sub(1, #id + 1) == id .. ":" then n = n + 1 end end return n end
    local function key32(w, k)
        w.NavDir, w.NavAction, w.NavKey, w.NavHandled = INV_DIR, INV_ACT, k, false
        fireHook(NAV, w)
        w.NavKey = 0
        return w.NavHandled
    end
    local faults0 = FO.stats().faults
    -- a window with marker rows, a search box and every keyboard action
    local W = SC.open{ id = "K32", actions = { search = rec32("search"), details = rec32("details"), fulltext = rec32("fulltext"), x = rec32("padx"),
        y = rec32("pady") } }
    local kw = T.screenOf("K32")
    local LK = LS.create{ id = "k32l", place = { screen = W, corner = "top-left" }, size = { 600, 300 } }
    local rA = RS.create{ id = "k32a", place = { list = LK }, marker = true, onReset = rec32("rowA") }
    B.create{ id = "k32ab", label = "A", place = { row = rA }, onClick = function() end }
    local rB = RS.create{ id = "k32b", place = { list = LK }, marker = true, onReset = rec32("rowB") }
    B.create{ id = "k32bb", label = "B", place = { row = rB }, onClick = function() end }
    local rC = RS.create{ id = "k32c", place = { list = LK } }
    B.create{ id = "k32cb", label = "C", place = { row = rC }, onClick = function() end }
    local tb = TBm.create{ id = "k32tb", place = { row = rC } }
    tick()
    RS.setMarker(rA, true)
    -- Delete: the focused row's reset, with its dot shown
    SC.focus(C.els["k32ab"].handle)
    ok(key32(kw, FO.KEY_ROW_RESET) == true and log32[#log32] == "rowA:keys", "38 DEL: the focused row with its dot resets (onReset 'keys')", table.concat(log32, ","))
    -- Delete on a row whose dot is hidden, and on a plain row: no-op, not handled
    SC.focus(C.els["k32bb"].handle)
    local nl = #log32
    ok(key32(kw, FO.KEY_ROW_RESET) == false and #log32 == nl, "38 DEL: a row with no custom value does nothing")
    SC.focus(C.els["k32cb"].handle)
    ok(key32(kw, FO.KEY_ROW_RESET) == false and #log32 == nl, "38 DEL: a row without a marker does nothing")
    -- Ctrl+F, F2, F1: the window's actions
    ok(key32(kw, FO.KEY_SEARCH) == true and log32[#log32] == "search:" .. tostring(W), "38 CTRLF: actions.search runs with the window", log32[#log32])
    ok(key32(kw, FO.KEY_DETAILS) == true and n32("details") == 1, "38 F2: actions.details runs")
    ok(key32(kw, FO.KEY_FULLTEXT) == true and n32("fulltext") == 1, "38 F1: actions.fulltext runs")
    -- the pad's X and Y (NavKey 1 and 2) run actions.x and actions.y exactly as before
    SC.focus(C.els["k32cb"].handle)
    ok(key32(kw, 1) == true and n32("padx") == 1 and key32(kw, 2) == true and n32("pady") == 1, "38 PAD: X and Y (NavKey 1, 2) run actions.x and actions.y as before")
    -- a text box that types takes every keyboard key: nothing acts
    F.focus = T.tagged("k32tb").Box
    local before = #log32
    local handled = false
    for k = 6, 10 do handled = key32(kw, k) or handled end
    ok(not handled and #log32 == before, "38 TYPING: Delete, Shift+Delete, Ctrl+F, F2 and F1 are the box's while it types", #log32 - before)
    -- NavKeys beyond the map never act
    F.focus = nil
    SC.focus(C.els["k32cb"].handle)
    ok(key32(kw, 11) == false and key32(kw, 0) == false and key32(kw, -1) == false and #log32 == before, "38 NONE: unknown NavKeys are ignored")
    TBm.remove(tb)
    SC.close(W)

    -- a window without actions: the keys do nothing and are not handled
    local W2 = SC.open{ id = "K32B" }
    local kw2 = T.screenOf("K32B")
    local ign0 = FO.stats().ignored
    local any = false
    for k = 6, 10 do any = key32(kw2, k) or any end
    ok(not any and FO.stats().ignored == ign0 + 5, "38 UNBOUND: every keyboard key without a target is ignored", FO.stats().ignored - ign0)
    SC.close(W2)

    -- Shift+Delete: the tab bar's reset confirm (as X on the pad); Q / E step the keyed bar and type in a box
    local W3 = SC.open{ id = "K32C", actions = { resetRow = rec32("resetRow") } }
    local kw3 = T.screenOf("K32C")
    local picked, resets = {}, {}
    TABS.create{ id = "k32t", place = { screen = W3, corner = "top-left" },
        tabs = { { id = "one", label = "ONE" }, { id = "two", label = "TWO" } }, selected = "one",
        onSelect = function(id) picked[#picked + 1] = id end, onReset = function(h, tab) resets[#resets + 1] = tab end }
    local L3 = LS.create{ id = "k32l3", place = { screen = W3, corner = "top-left" }, size = { 600, 300 } }
    local rows = {}
    for i = 1, 2 do
        rows[i] = RS.create{ id = "k32r" .. i, place = { list = L3 }, marker = true, onReset = function() end }
        B.create{ id = "k32rb" .. i, label = "V" .. i, place = { row = rows[i] }, onClick = function() end }
    end
    local tb3 = TBm.create{ id = "k32tb3", place = { screen = W3, corner = "bottom-left" } }
    tick()
    SC.focus(C.els["k32rb1"].handle)
    ok(key32(kw3, FO.KEY_TAB_RESET) == true and not (C.windows["#reset"] and C.windows["#reset"].open),
        "38 SHIFTDEL: nothing custom: the confirm does not open")
    RS.setMarker(rows[1], true)
    ok(key32(kw3, FO.KEY_TAB_RESET) == true and C.windows["#reset"] and C.windows["#reset"].open, "38 SHIFTDEL: the tab reset confirm opens")
    SC.close(C.windows["#reset"].handle)
    -- Q / E: the previous / next tab (wrap) outside a text box ...
    SC.focus(C.els["k32rb1"].handle)
    ok(key32(kw3, 4) == true and picked[#picked] == "two" and key32(kw3, 3) == true and picked[#picked] == "one", "38 QE: E and Q step the tabs", table.concat(picked, ","))
    -- ... and type in a text box that has typing focus
    F.focus = T.tagged("k32tb3").Box
    local np = #picked
    ok(key32(kw3, 4) == false and key32(kw3, 3) == false and #picked == np, "38 QE TYPING: Q and E type into the box, no tab changes")
    ok(key32(kw3, 0) == false, "38 PRINTABLE: NavKey 0 (X, Y, R on the keyboard) does nothing")
    F.focus = nil
    -- a row whose dot is hidden: Delete falls to actions.resetRow
    SC.focus(C.els["k32rb2"].handle)
    ok(key32(kw3, FO.KEY_ROW_RESET) == true and n32("resetRow") == 1, "38 DEL: the row has no dot: actions.resetRow runs")
    TBm.remove(tb3)
    SC.close(W3)

    -- actions.* bad shapes
    for _, nm in ipairs({ "search", "details", "fulltext", "resetRow", "resetTab" }) do
        raises(function() SC.open{ id = "K32E", actions = { [nm] = 1 } } end, "nucleus.ui.screen.open: actions." .. nm .. " must be a function, got 1", "38 actions." .. nm .. " = 1")
    end
    ok(FO.stats().faults == faults0, "32: no fault in the focus path", FO.stats().faults - faults0)
end

-- ---------------------------------------------------------------- UI design system story 39: clickable hints with keyboard chips
-- kb chips on the keyboard, the pad's glyphs on a pad, clicks on enabled items, greyed (never hidden) disabled ones,
-- core.ui.row.resetFocused and the bad kb values.
do
    local HI = require("nucleus.ui.hints")
    local log39 = {}
    local function rec39(id) return function(h) log39[#log39 + 1] = id .. ":" .. tostring(h) end end
    local faults0 = FO.stats().faults
    -- core.ui.row.resetFocused(window): the row that last held focus resets (a hint click moved focus away from it)
    local W = SC.open{ id = "K39" }
    local LK = LS.create{ id = "k39l", place = { screen = W, corner = "top-left" }, size = { 600, 300 } }
    local rA = RS.create{ id = "k39a", place = { list = LK }, marker = true, onReset = rec39("rowA") }
    B.create{ id = "k39ab", label = "A", place = { row = rA }, onClick = function() end }
    local rB = RS.create{ id = "k39b", place = { list = LK }, marker = true, onReset = rec39("rowB") }
    B.create{ id = "k39bb", label = "B", place = { row = rB }, onClick = function() end }
    tick()
    RS.setMarker(rA, true)
    SC.focus(C.els["k39ab"].handle)
    ok(RS.resetFocused(W) == true and log39[#log39]:sub(1, 5) == "rowA:", "39 resetFocused: the focused row with its dot resets", log39[#log39])
    SC.focus(C.els["k39bb"].handle)
    local nl = #log39
    ok(RS.resetFocused(W) == false and #log39 == nl, "39 resetFocused: a row without a custom value: false, nothing runs")
    raises(function() RS.resetFocused(5) end, "nucleus.ui.row.resetFocused: expected a window handle or a game screen name", "39 resetFocused bad: 5")
    raises(function() RS.resetFocused(nil) end, "nucleus.ui.row.resetFocused: expected a window handle or a game screen name", "39 resetFocused bad: nil")
    raises(function() RS.resetFocused("menu") end, "nucleus.ui.row.resetFocused: expected a window handle or a game screen name", "39 resetFocused bad: the menu")
    raises(function() RS.resetFocused({}) end, "nucleus.ui.row.resetFocused: expected a window handle or a game screen name", "39 resetFocused bad: a forged handle")
    raises(function() RS.resetFocused(W, 1) end, "nucleus.ui.row.resetFocused: expected 1 argument", "39 resetFocused bad: two arguments")
    ok(RS.resetFocused("createServer") == false, "39 resetFocused: a game screen with no remembered row: false")
    SC.close(W)
    ok(RS.resetFocused(W) == false, "39 resetFocused: a closed window: false")

    -- the hint bar: kb chips, the pad glyphs, clicks and disabled items
    local W4 = SC.open{ id = "K39D", close = true }
    local clicked = {}
    local hb = HI.create{ id = "k39h", place = { screen = W4 }, items = {
        { key = "a", label = "SELECT" },
        { key = "y", label = "RESET ROW", kb = "del", onClick = function() clicked[#clicked + 1] = "row" end },
        { key = "x", label = "RESET TAB", kb = "shiftdel", disabled = true, onClick = function() clicked[#clicked + 1] = "tab" end },
        { key = "lbrb", label = "TABS" },
        { key = "kb", kb = "f1", label = "FULL TEXT", onClick = function() clicked[#clicked + 1] = "full" end } } }
    tick()
    FO._setDeviceOverride("keyboard")
    tick()
    local shown, dev = HI._shown("k39h")
    ok(dev == "keyboard" and table.concat(shown, ",") == "keyboard_enter,keyboard_delete,keyboard_shift,keyboard_delete,keyboard_q,keyboard_e,keyboard_f1,keyboard_escape",
        "39 HINTS keyboard (story 49): the kb keys are glyphs, no chip", table.concat(shown or {}, ","))
    local hw = T.tagged("#hint:k39h:2:1")
    ok(hw and hw.label == "RESET ROW", "39 HINTS: no chip in the label (story 49)", hw and hw.label)
    local hd = T.tagged("#hint:k39h:3:2")
    ok(hd and hd.label == "RESET TAB" and hd.vis == C.VIS.HitTestInvisible and T.tagged("#hint:k39h:3:1").label == "", "39 HINTS: a disabled item stays, greyed and not clickable", hd and hd.vis)
    FO._setDeviceOverride("gamepad")
    tick()
    shown, dev = HI._shown("k39h")
    ok(dev == "gamepad" and table.concat(shown, ",") == "xbox_button_a,xbox_button_y,xbox_button_x,xbox_lb,xbox_rb,xbox_button_b",
        "39 HINTS gamepad: the pad glyphs again, the keyboard-only item gone", table.concat(shown or {}, ","))
    FO._setDeviceOverride("keyboard")
    tick()
    -- a click on an enabled item runs its action; on a disabled one nothing
    T.fire("Nucleus_OnClicked", T.tagged("#hint:k39h:2:1"))
    ok(clicked[#clicked] == "row" and #clicked == 1, "39 HINTS: a click on an enabled item runs it", table.concat(clicked, ","))
    T.fire("Nucleus_OnClicked", T.tagged("#hint:k39h:3:1"))
    ok(#clicked == 1, "39 HINTS: a click on a disabled item runs nothing")
    T.fire("Nucleus_OnClicked", T.tagged("#hint:k39h:5:1"))
    ok(clicked[#clicked] == "full" and #clicked == 2, "39 HINTS: the keyboard-only item is a button on the keyboard", table.concat(clicked, ","))
    -- a throwing action is caught, the bar stays
    HI.set(hb, { { key = "x", label = "RESET TAB", kb = "shiftdel", onClick = function() error("boom") end } })
    tick()
    ok(pcall(T.fire, "Nucleus_OnClicked", T.tagged("#hint:k39h:1:1")), "39 HINTS: a throwing action does not escape")
    -- the same item enabled again
    HI.set(hb, { { key = "x", label = "RESET TAB", kb = "shiftdel", onClick = function() clicked[#clicked + 1] = "tab" end } })
    tick()
    T.fire("Nucleus_OnClicked", T.tagged("#hint:k39h:1:1"))
    ok(clicked[#clicked] == "tab", "39 HINTS: enabled again: its click runs")
    -- an x item without kb has no keyboard glyph: it is built again on a device change, so the pad X glyph comes and goes
    HI.set(hb, { { key = "x", label = "NO KB", onClick = function() end } })
    tick()
    shown = HI._shown("k39h")
    ok(table.concat(shown or {}, ",") == "?,keyboard_escape", "39 HINTS: an x item without kb shows no glyph on the keyboard (icon collapsed)", table.concat(shown or {}, ","))
    FO._setDeviceOverride("gamepad")
    tick()
    shown = HI._shown("k39h")
    ok(table.concat(shown or {}, ",") == "xbox_button_x,xbox_button_b", "39 HINTS: ... and the pad X again on the pad", table.concat(shown or {}, ","))
    FO._setDeviceOverride("keyboard")
    tick()
    shown = HI._shown("k39h")
    ok(table.concat(shown or {}, ",") == "?,keyboard_escape", "39 HINTS: ... gone again on the keyboard", table.concat(shown or {}, ","))
    FO._setDeviceOverride(nil)
    -- bad items are refused with a message, the bar is unchanged
    raises(function() HI.set(hb, { { key = "x", label = "X", kb = "nope" } }) end, "nucleus.ui.hints.set: items[1].kb must be a key name or up to 3 keys joined by '+' (for example 'del', 'f5', 'shift+del') or nil (unknown key 'nope'), got 'nope'", "39 HINTS bad: kb = 'nope'")
    raises(function() HI.set(hb, { { key = "x", label = "X", kb = 5 } }) end, "nucleus.ui.hints.set: items[1].kb must be a key name or up to 3 keys joined by '+' (for example 'del', 'f5', 'shift+del') or nil (not a string), got 5", "39 HINTS bad: kb = 5")
    raises(function() HI.set(hb, { { key = "x" } }) end, "items[1].label must be a string", "39 HINTS bad: no label")
    raises(function() HI.set(hb, { { key = "x", label = "X", onClick = "go" } }) end, "items[1].onClick must be a function or nil", "39 HINTS bad: onClick not a function")
    -- UI design system story 49: any key or combo, case-insensitive; the legacy names; refusals; the chip only as a fallback
    HI.set(hb, { { key = "a", label = "ONE", kb = "F5" }, { key = "y", label = "COMBO", kb = "Ctrl+Shift+K" },
        { key = "x", label = "OLD", kb = "ctrlf" }, { key = "x", label = "PLUS", kb = "shift+plus" } })
    tick()
    shown = HI._shown("k39h")
    ok(table.concat(shown or {}, ",") == "keyboard_f5,keyboard_ctrl,keyboard_shift,keyboard_k,keyboard_ctrl,keyboard_f,keyboard_shift,keyboard_plus,keyboard_escape",
        "49 HINTS: one key, a three-key combo, a legacy name and the plus key draw as glyphs side by side", table.concat(shown or {}, ","))
    ok(T.tagged("#hint:k39h:2:3").label == "COMBO" and T.tagged("#hint:k39h:2:1").label == "" and T.tagged("#hint:k39h:2:2").label == "",
        "49 HINTS: the label sits after the last glyph of a combo")
    for _, bad in ipairs({ "", "+", "a+", "+a", "a++b", "a+b+c+d", "a+a", "shift+shift", "nope", "shiftdel+a", "del ", "a b", string.rep("a", 41), "a b" }) do
        local okB = pcall(HI.set, hb, { { key = "x", label = "X", kb = bad } })
        ok(not okB, "49 HINTS bad kb refused: " .. string.format("%q", bad):sub(1, 30))
    end
    for _, bad in ipairs({ {}, true, function() end, 3.5 }) do
        ok(not pcall(HI.set, hb, { { key = "x", label = "X", kb = bad } }), "49 HINTS bad kb refused: type " .. type(bad))
    end
    for _, good in ipairs({ "del", "DEL", "Shift+Del", "ctrl+f", "a", "9", "f12", "page_up", "pgup", "esc", "numpad_plus", "slash_back" }) do
        ok(pcall(HI.set, hb, { { key = "x", label = "X", kb = good } }), "49 HINTS kb accepted: " .. good)
    end
    -- a key glyph that can't load: the item shows its text chip (one WARN), the others keep their glyphs
    F.missing["/Game/Mods/Nucleus/Glyphs/T_keyboard_f9.T_keyboard_f9"] = true
    HI.set(hb, { { key = "a", label = "NINE", kb = "f9" }, { key = "y", label = "FIVE", kb = "shift+f5" } })
    tick() tick()
    shown = HI._shown("k39h")
    ok(table.concat(shown or {}, ",") == "chip:F9,keyboard_shift,keyboard_f5,keyboard_escape", "49 HINTS: a key glyph that can't load falls back to a chip", table.concat(shown or {}, ","))
    ok(T.tagged("#hint:k39h:1:1").label == "[F9] NINE", "49 HINTS: the fallback chip's label", T.tagged("#hint:k39h:1:1").label)
    -- one glyph of a combo can't load: the whole combo is one chip, the other items keep their glyphs
    HI.set(hb, { { key = "a", label = "COMBO", kb = "shift+f9" }, { key = "y", label = "OK", kb = "ctrl+f5" } })
    tick() tick()
    shown = HI._shown("k39h")
    ok(table.concat(shown or {}, ",") == "chip:Shift+F9,keyboard_ctrl,keyboard_f5,keyboard_escape", "49 HINTS: one missing glyph in a combo turns that combo into one chip", table.concat(shown or {}, ","))
    ok(T.tagged("#hint:k39h:1:1").label == "[Shift+F9] COMBO", "49 HINTS: the combo chip's label", T.tagged("#hint:k39h:1:1").label)
    F.missing["/Game/Mods/Nucleus/Glyphs/T_keyboard_f9.T_keyboard_f9"] = nil
    SC.close(W4)
    ok(FO.stats().faults == faults0, "39: no fault in the focus path", FO.stats().faults - faults0)
end
-- design language v1 story 1: B._chip on a polar-night checkbox. Hover is the accent's ink on the accent face, which the chip's
-- dark IconBack is not, so the chipped icon keeps its normal colour hovered, and its pressed colour is the on / off tint.
do
    local NU = theme.themes["polar-night"]
    for _, checked in ipairs({ true, false }) do
        local style = X.resolveStyle(nil, "button")
        style.theme = "polar-night"
        X._respaceStyle(NU, style)
        local el = { kind = "checkbox", id = "chipcb", label = "", style = style, enabled = true, dimmed = false, checked = checked, icon = NU.checkboxOn }
        local rec = {}
        local w = { Btn = {}, Content = {} }
        function w:SetColors(...) rec.colors = { ... } end
        function w:SetContentColors(...) rec.content = { ... } end
        function w:SetPressedColor(use, r, g, b, a) rec.pressed = { use, r, g, b, a } end
        function w:SetIconBack(...) rec.back = { ... } end
        local okC, errC = pcall(B._chip, el, w, nil, 0)
        local tag = checked and "ticked" or "unticked"
        ok(okC and el.chipOn == "solid", "story 1 chip (" .. tag .. " polar-night checkbox): drawn", tostring(errC))
        local n = checked and NU.checkboxTints.on or NU.checkboxTints.off
        local c = rec.content or {}
        ok(T.colIs(c, 1, n) and T.colIs(c, 5, n), "story 1 chip (" .. tag .. "): SetContentColors hover equals normal (the box's own colour)")
        local pr = rec.pressed or {}
        ok(pr[1] == true and T.colIs(pr, 2, n), "story 1 chip (" .. tag .. "): SetPressedColor gets the " .. (checked and "on" or "off") .. " tint, not the accent ink")
    end
end

-- ---------------------------------------------------------------- design language story 39 (C24): the accent bar
-- A selected list row in a flat theme (look "plain" here) shows its SelBar image tinted by the theme's rowSelectBar (accent,
-- 2 units), while focus is on the row or in the side panel; hover, a row in nightmare and a row that lost the selection show none.
do
    local PN = require("nucleus.ui.panel")
    local faults0 = FO.stats().faults
    local V = C.VIS
    local function shown(id) local b = T.tagged(id).SelBar return b ~= nil and b.vis == V.HitTestInvisible end
    local function hidden(id) local b = T.tagged(id).SelBar return b ~= nil and b.vis ~= V.HitTestInvisible end
    local W = SC.open{ id = "B39" }
    local wk = T.screenOf("B39")
    local dp = PN.create{ id = "b39dp", place = { screen = W, corner = "top-right" }, layout = "vertical" }
    local acts = RS.create{ id = "b39acts", place = { panel = dp } }
    B.create{ id = "b39in", label = "INSTALL", place = { row = acts }, onClick = T.rec("b39in") }
    local L = LS.create{ id = "b39l", place = { screen = W, corner = "top-left" }, size = { 600, 400 }, side = dp }
    local rows = {}
    for i = 1, 4 do
        rows[i] = RS.create{ id = "b39r" .. i, place = { list = L }, style = i < 4 and { look = "plain" } or nil }
        B.create{ id = "b39b" .. i, label = "GO", place = { row = rows[i] }, onClick = T.rec("b39b" .. i) }
    end
    tick()
    local tok = C.themeOf(C.els["b39r1"]).rowSelectBar
    ok(tok ~= nil and tok.w == 2 and T.near(tok.color.r, C.themeOf(C.els["b39r1"]).color.accent.r) and C.themeOf(C.els["b39r4"]).rowSelectBar.w == 0,
        "story 39 theme: a flat theme's rowSelectBar is the accent at width 2, nightmare's width is 0")
    ok(T.agree("b39b1") and C.els["b39r1"].selBg == "solid" and shown("b39r1"), "story 39: the selected flat row shows SelBar over its band")
    local sb = T.tagged("b39r1").SelBar
    ok(sb.col and T.near(sb.col.R, tok.color.r) and T.near(sb.col.G, tok.color.g) and T.near(sb.col.B, tok.color.b) and sb.size and sb.size.X == 2,
        "story 39: SelBar is tinted by the theme's accent, 2 units wide")
    ok(hidden("b39r2") and hidden("b39r3") and hidden("b39r4"), "story 39: the other rows show no bar")
    RS.setStyle(C.els["b39r1"].handle, { look = "plain" })
    tick()
    ok((shown("b39r1") and C.els["b39r1"].selBg == "solid") or (hidden("b39r1") and C.els["b39r1"].selBg == nil), "story 39: after a re-style the bar follows the band (never a bar without it)")
    ok(T.key(wk, D.down, INV_ACT) and T.agree("b39b2") and hidden("b39r1") and shown("b39r2") and C.els["b39r1"].barOn == nil,
        "story 39: the selection moves, the old row's bar is hidden, the new row's shown")
    -- focus into the side panel: the row keeps band and bar
    ok(T.key(wk, D.right, INV_ACT) and T.agree("b39in") and shown("b39r2") and C.els["b39r2"].selBg == "solid", "story 39: focus in the side panel, the row keeps its bar")
    ok(T.key(wk, D.left, INV_ACT) and T.agree("b39b2") and shown("b39r2"), "story 39: back on the row, the bar stays")
    -- hover never shows it
    T.move()
    T.hover(T.tagged("b39r3"))
    ok(C.els["b39r3"].selBg == "hover" and hidden("b39r3") and shown("b39r2"), "story 39: a hovered row shows its light and no bar; the selected row keeps its bar")
    T.move()
    T.hover(T.tagged("b39r2"))
    ok(hidden("b39r3") and shown("b39r2"), "story 39: hover over the selected row changes nothing")
    -- the selection leaves a flat row for a nightmare one
    ok(T.key(wk, D.down, INV_ACT) and T.agree("b39b3") and shown("b39r3") and hidden("b39r2"), "story 39: Down to row 3, its bar shown, row 2's hidden")
    ok(T.key(wk, D.down, INV_ACT) and T.agree("b39b4") and hidden("b39r3") and hidden("b39r4") and C.els["b39r4"].selBg == "solid",
        "story 39 nightmare: the selected row is a solid fill with no bar, row 3's bar is hidden")
    -- re-style of a selected row drops the bar (the band is redrawn by the next focus step)
    ok(T.key(wk, D.up, INV_ACT) and T.agree("b39b3") and shown("b39r3"), "story 39: Up to row 3, shown again")
    RS.setStyle(C.els["b39r3"].handle, { look = "plain", background = { r = 0.2, g = 0.1, b = 0.1 } })
    ok(hidden("b39r3") and C.els["b39r3"].barOn == nil, "story 39: a re-style of the row hides the bar with the band")
    -- a row whose widget went with its host forgets the bar
    C.els["b39r3"].barOn = true
    ok(FO.stats().rowBars >= 3, "story 39: the bar counter counts", FO.stats().rowBars)
    SC.close(W)
    -- an old pak (no SelBar): one WARN, the band only
    F.noSelBar = true
    local n0 = countLogs("the selection bar was not drawn")
    local W2 = SC.open{ id = "B39B" }
    local L2 = LS.create{ id = "b39l2", place = { screen = W2, corner = "top-left" }, size = { 600, 400 } }
    local r = RS.create{ id = "b39o1", place = { list = L2 }, style = { look = "plain" } }
    B.create{ id = "b39ob1", label = "GO", place = { row = r }, onClick = T.rec("b39ob1") }
    local r2 = RS.create{ id = "b39o2", place = { list = L2 }, style = { look = "plain" } }
    B.create{ id = "b39ob2", label = "GO", place = { row = r2 }, onClick = T.rec("b39ob2") }
    tick()
    local wk2 = T.screenOf("B39B")
    ok(T.agree("b39ob1") and C.els["b39o1"].selBg == "solid" and T.tagged("b39o1").SelBar == nil, "story 39 old pak: the band is drawn without SelBar")
    ok(T.key(wk2, D.down, INV_ACT) and T.agree("b39ob2") and C.els["b39o2"].selBg == "solid" and countLogs("the selection bar was not drawn") == n0 + 1, "story 39 old pak: one WARN, the band only")
    F.noSelBar = nil
    X._noSelBar = nil
    SC.close(W2)
    ok(FO.stats().faults == faults0, "story 39: no fault")
end


-- ---------------------------------------------------------------- design language story 41: a click anywhere on a side list's row
do
    local PN = require("nucleus.ui.panel")
    local RC = "WBP_NucleusRow_C:Nucleus_OnRowClick"
    local function click(id) fireHook(RC, T.tagged(id)) end
    local function clicked(id) local n = 0 for _, e in ipairs(T.log) do if e.id == id then n = n + 1 end end return n end
    local faults41 = FO.stats().faults
    local W = SC.open{ id = "D41", theme = "polar-night" }
    local seen = {}
    local dp = PN.create{ id = "d41dp", place = { screen = W, corner = "top-right" }, layout = "vertical" }
    X.create{ id = "d41dpt", text = "DETAILS", place = { panel = dp }, style = { font = "heading", minWidth = 300 } }
    local L = LS.create{ id = "d41l", place = { screen = W, corner = "top-left" }, size = { 600, 400 }, side = dp,
        onFocus = function(_, row) seen[#seen + 1] = row.id end }
    for i = 1, 3 do
        local r = RS.create{ id = "d41r" .. i, place = { list = L } }
        X.create{ id = "d41t" .. i, text = "MOD " .. i, place = { row = r, fill = 1 } }
        B.create{ id = "d41b" .. i, label = "GO", place = { row = r }, onClick = T.rec("d41b" .. i) }
    end
    -- a list without side, in the same window
    local L2 = LS.create{ id = "d41l2", place = { screen = W, corner = "bottom-left" }, size = { 600, 200 } }
    local r2a = RS.create{ id = "d41o1", place = { list = L2 } }
    B.create{ id = "d41ob1", label = "GO", place = { row = r2a }, onClick = T.rec("d41ob1") }
    local r2b = RS.create{ id = "d41o2", place = { list = L2 } }
    B.create{ id = "d41ob2", label = "GO", place = { row = r2b }, onClick = T.rec("d41ob2") }
    tick()
    ok(hookCount("Nucleus_OnRowClick") == 1 and FO.stats().rowClickHooked == true, "story 41: one hook on the row's <Core>_OnRowClick, registered from the poll", hookCount("Nucleus_OnRowClick"))
    ok(T.agree("d41b1") and #seen == 1, "story 41 setup: row 1 selected on open", #seen)
    local S0 = FO.stats()
    -- a click on row 3's own area: selected once, onFocus once, the band follows, its button is not clicked
    click("d41r3")
    ok(T.agree("d41b3") and #seen == 2 and seen[2] == "d41r3" and C.windows["D41"].lookRowId == "d41r3" and FO.stats().rowClicks == S0.rowClicks + 1 and clicked("d41b3") == 0,
        "story 41: a click on row 3's own area selects it once (onFocus once), the band follows, its button is not clicked", #seen)
    -- the same row again: nothing (its line already holds focus)
    local ig = FO.stats().rowClickIgnored
    click("d41r3")
    ok(#seen == 2 and FO.stats().rowClickIgnored == ig + 1 and T.agree("d41b3"), "story 41: a click on the selected row again changes nothing (counted)")
    -- a list without side keeps today's behaviour: nothing
    ig = FO.stats().rowClickIgnored
    local foc = SC.stats().focus
    click("d41o2")
    ok(SC.stats().focus == foc and FO.stats().rowClickIgnored == ig + 1, "story 41: a row of a list without side is not selected by a row click", tostring(SC.stats().focus))
    -- a frozen list: nothing
    LS.setFrozen(L, true)
    ig = FO.stats().rowClickIgnored
    click("d41r1")
    ok(T.agree("d41b3") and #seen == 2 and FO.stats().rowClickIgnored == ig + 1, "story 41: a frozen list's row is not selected by a click")
    LS.setFrozen(L, false)
    -- a removed row's widget: nothing
    local rm = RS.create{ id = "d41gone", place = { list = L } }
    B.create{ id = "d41gb", label = "GO", place = { row = rm }, onClick = T.rec("d41gb") }
    tick()
    local gw = T.tagged("d41gone")
    RS.remove(rm)
    ig = FO.stats().rowClickIgnored
    fireHook(RC, gw)
    ok(FO.stats().rowClickIgnored == ig + 1 and #seen == 2, "story 41: a removed row's widget is ignored (counted)")
    -- another mod's row
    ig = FO.stats().rowClickIgnored
    fireHook(RC, { IsValid = function() return true end, GetAddress = function() return 9 end, CoreTag = { ToString = function() return "nucleus:OtherMod:d41r1" end } })
    ok(FO.stats().rowClickIgnored == ig + 1 and #seen == 2, "story 41: another mod's row is ignored (counted)")
    -- review patches: a recycled widget (a real row's tag, another address), a window that is not on top, a drag in progress,
    -- and a call off the game thread are each ignored and counted, and select nothing
    local function ignored(label, fn)
        local before, n0, f0 = FO.stats().rowClickIgnored, #seen, SC.stats().focus
        fn()
        ok(FO.stats().rowClickIgnored == before + 1 and #seen == n0 and SC.stats().focus == f0, "story 41: " .. label .. " is ignored (counted)", FO.stats().rowClickIgnored - before)
    end
    click("d41r2") -- row 2 is not the selected row (row 3 is)
    ok(#seen == 3 and seen[3] == "d41r2", "story 41 setup: row 2 selected by a click", #seen)
    click("d41r3")
    ok(#seen == 4, "story 41 setup: row 3 again", #seen)
    ignored("a recycled widget (a real row's tag, another address)", function()
        fireHook(RC, { IsValid = function() return true end, GetAddress = function() return 987654 end,
            CoreTag = { ToString = function() return "nucleus:TestMod:d41r1" end } })
    end)
    ignored("a drag in progress", function()
        local RO41 = require("nucleus.ui.reorder")
        local dragging = RO41.dragging
        RO41.dragging = function() return true end
        click("d41r1")
        RO41.dragging = dragging
    end)
    ignored("a call off the game thread", function()
        local off = C.offGameThread
        C.offGameThread = function() return true end
        click("d41r1")
        C.offGameThread = off
    end)
    local W41b = SC.open{ id = "D41b", theme = "polar-night" }
    ignored("a row of a window that is not on top", function() click("d41r1") end)
    SC.close(W41b)
    -- the inset: 8 units clear of the bar on a side list in Polar Night, none on a list without side
    local th = C.themeOf(C.els["d41r1"])
    ok(X._rowInset(C.els["d41r1"]) == math.max(0, 8 - (th.listRowPadX or 0)) and X._rowInset(C.els["d41o1"]) == 0 and X._rowInset(C.els["d41dpt"]) == 0,
        "story 41: a side list's row has the 8-unit inset (minus listRowPadX), a list without side none", tostring(X._rowInset(C.els["d41r1"])))
    ok(FO.stats().faults == faults41, "story 41: no fault")
    SC.close(W)
end
-- an old pak (no <Core>_OnRowClick): one WARN, tried once
do
    local rh = RegisterHook
    RegisterHook = function(p, f) if p:find("_OnRowClick", 1, true) then error("RegisterHook: function not found") end return rh(p, f) end
    local S41 = FO._S
    S41.rowClickHooked = false
    local nT, nW = S41.rowClickTries, countLogs("OnRowClick")
    FO._ensureRowClickHook()
    FO._ensureRowClickHook()
    RegisterHook = rh
    ok(S41.rowClickHooked == true and S41.rowClickTries == nT + 1 and countLogs("OnRowClick") == nW + 1, "story 41 old pak: one WARN, tried once", countLogs("OnRowClick") - nW)
end
-- Release 15 polish story 17: what an open drop-down list draws is kept by the game instance (<Core>_Keep), so a garbage
-- collection between the drop-down's setup and a click takes none of it and the list is drawn in the click hook. The fake
-- collection unloads every listed class and asset that Keep was not given (and drops the weak handles to them); GetAsset
-- loads it again.
do
    local DD = require("nucleus.ui.dropdown")
    local CLICK = "WBP_NucleusDropdown_C:Nucleus_OnDropdownClicked"
    local classes = { LISTCLASS, SCREENCLASS, T.OPTCLASS }
    local gi = obj({ __class = "GameInstance" }, "/Engine/Transient.GameInstance_0")
    local kept, entries, calls, refuse = {}, 0, 0, false
    local realGetAsset = F.objects["/Script/AssetRegistry.Default__AssetRegistryHelpers"].GetAsset
    local unloaded = {}
    F.objects["/Script/AssetRegistry.Default__AssetRegistryHelpers"].GetAsset = function(self, a)
        local p = a.PackageName .. "." .. a.AssetName
        local o = unloaded[p]
        if o then unloaded[p] = nil; o.__alive = true; F.objects[p] = o end
        return realGetAsset(self, a)
    end
    local function collect()
        -- the closed list's widgets go with their window
        for id, el in pairs(C.els) do
            if id:sub(1, 4) == "#dd:" then local w = X._liveWidget(el) if w then w.__alive = false end end
        end
        local all = {}
        for _, c in ipairs(classes) do all[#all + 1] = c end
        for _, a in pairs(F.assets) do all[#all + 1] = a end
        local n = 0
        for _, o in ipairs(all) do
            if o.__alive and not kept[o] then
                n = n + 1
                unloaded[o.__path] = o
                kill(o)
                for h, v in pairs(handles) do if v == o then handles[h] = nil end end
            end
        end
        return n
    end
    local function reload()
        for p, o in pairs(unloaded) do o.__alive = true; F.objects[p] = o; unloaded[p] = nil end
    end
    local function keepFake(h, g)
        calls = calls + 1
        if refuse then error("Nucleus_Keep: refused by the test", 0) end
        assert(handles[g] == gi, "Keep: not the game instance")
        local o = assert(handles[h], "Keep: unknown handle")
        if not kept[o] then kept[o] = true; entries = entries + 1 end
        return true
    end
    local function resetKeep()
        local k = DD._keep or {} -- (absent without the fix)
        k.done, k.warned, k.held, k.tries = false, false, {}, {}
    end
    local function ticks(n) for _ = 1, n do tick() end end
    local dw
    local function click() clock = clock + 300000; T.fire(CLICK, dw) end -- past the 250 ms repeat window
    local W = SC.open{ id = "K17", theme = "polar-night" }
    local function options(n) local t = {} for i = 1, n do t[i] = "K" .. i end return t end
    local function drawn(n)
        if not X._liveWidget(C.els["#dd:list"]) then return false, "no list" end
        for i = 1, n do if not X._liveWidget(C.els["#dd:o" .. i]) then return false, "no option " .. i end end
        return true
    end
    ok(countLogs("can't be kept loaded") <= 1, "r15-17 keep unavailable: at most one WARN so far (no Nucleus_Keep)", countLogs("can't be kept loaded"))
    resetKeep()
    local warned = countLogs("can't be kept loaded")
    local h = DD.create{ id = "k17", options = options(8), selected = 3, onChange = function() end, place = { screen = W, corner = "top-left" } }
    ticks(3)
    dw = T.tagged("k17")
    ok(countLogs("can't be kept loaded") == warned + 1 and (DD._keep or {}).done == true, "r15-17 keep unavailable: one WARN, not tried again")
    click()
    ok(DD.isOpen(h) and drawn(8), "r15-17 keep unavailable: the drop-down still opens", select(2, drawn(8)))
    DD.close(h)
    ticks(1)
    -- the control: without Keep the fake collection leaves the click with nothing to draw
    collect()
    ticks(1) -- as in the game: the UI tick reloads the window class (flushDeferred), never the list class
    click()
    ok(DD.isOpen(h) and not drawn(8), "r15-17 control: after a collection with nothing kept, the click draws no list")
    ticks(2)
    DD.close(h)
    reload()
    ticks(2)
    -- with Keep
    Nucleus_Keep, FindFirstOf = keepFake, function(c) return c == "GameInstance" and gi or nil end
    resetKeep()
    ticks(25)
    ok((DD._keep or {}).done == true and kept[LISTCLASS] and kept[SCREENCLASS] and kept[T.OPTCLASS], "r15-17 keep: the screen, list and option classes are kept")
    local n0, e0 = calls, entries
    local h2 = DD.create{ id = "k17b", options = options(3), onChange = function() end, place = { screen = W, corner = "bottom-left" } }
    ticks(5)
    ok(calls == n0 and entries == e0 and entries == calls, "r15-17 kept once: several drop-downs and ticks, one entry per object", calls .. "/" .. entries)
    resetKeep() -- another Lua state (or a hot reload): it asks again, the native adds nothing
    ticks(25)
    ok(calls > n0 and entries == e0, "r15-17 kept once: another state adds no entry", entries - e0)
    for round = 1, 3 do
        collect()
        local gets = F.getAssets
        click()
        ok(DD.isOpen(h) and drawn(8), "r15-17 R1: after a collection the click draws the list and all 8 options, round " .. round, select(2, drawn(8)))
        ok(F.getAssets == gets and SC.stats().focus == "#dd:o3", "r15-17 R1: nothing loaded in the hook, focus on the current option, round " .. round,
            (F.getAssets - gets) .. " " .. tostring(SC.stats().focus))
        local o = T.tagged("#dd:o3")
        ok(o and o.TickMark.tex and o.Label.font, "r15-17 R1: the first frame has the tick and the font, round " .. round)
        DD.close(h)
        ticks(1)
    end
    -- refused: one WARN, the drop-down works as before
    reload()
    refuse = true
    resetKeep()
    local w0 = countLogs("can't be kept loaded")
    ticks(3)
    ok(countLogs("can't be kept loaded") == w0 + 1 and (DD._keep or {}).done == true, "r15-17 keep refused: one WARN, not tried again", countLogs("can't be kept loaded") - w0)
    click()
    ok(DD.isOpen(h) and drawn(8), "r15-17 keep refused: the drop-down still opens")
    DD.close(h)
    -- a class that never loads: one WARN after the last try
    Nucleus_Keep, refuse = keepFake, false
    local realClassOf = X._classOf
    X._classOf = function(kind) if kind == "list" then return nil end return realClassOf(kind) end
    resetKeep()
    local w1 = countLogs("can't be kept loaded")
    ticks(25)
    X._classOf = realClassOf
    ok(countLogs("can't be kept loaded") == w1 + 1 and (DD._keep or {}).done == true, "r15-17 keep, a class never loads: one WARN, not tried again",
        countLogs("can't be kept loaded") - w1)
    Nucleus_Keep, FindFirstOf = nil, nil
    F.objects["/Script/AssetRegistry.Default__AssetRegistryHelpers"].GetAsset = realGetAsset
    DD.remove(h); DD.remove(h2)
    SC.close(W)
end
-- ---------------------------------------------------------------- core story 75: the backdrop hook warmed up on a UI tick
-- Each case starts as a fresh Lua state would for screen.lua: no hook, the warm-up not done, only the case's elements.
do
    local BDF = "Nucleus_OnBackdrop"
    local A = require("nucleus.ui.assets") -- (the file's A is something else by here)
    local realOrder, realHook, realClassOf, realGet = C.order, RegisterHook, X._classOf, A.get
    local mats = {}
    A.get = function(key, ...) if key == "mat:wornPanel" then mats[#mats + 1] = key return {} end return realGet(key, ...) end
    local function fresh(els)
        for i = #F.hooks, 1, -1 do if F.hooks[i].path:find(BDF, 1, true) then table.remove(F.hooks, i) end end
        SC._resetBackdrop()
        for k in pairs(mats) do mats[k] = nil end
        C.order = els
    end
    local function ticks(n) for _ = 1, n do tick() end end
    for _, kind in ipairs({ "dropdown", "button", "checkbox", "choice", "row", "slider", "textbox", "notice", "filterline" }) do
        fresh({ { kind = kind, place = { host = "nowhere" }, removed = false } })
        ok(not SC._backdropHooked(), "75 " .. kind .. ": nothing registered before a UI tick")
        ticks(1)
        ok(hookCount(BDF) == 1 and SC._backdropHooked() and #mats == 1, "75 " .. kind .. ": the first UI tick registers the hook and loads the card's material", hookCount(BDF) .. "/" .. #mats)
        ticks(5)
        ok(hookCount(BDF) == 1 and #mats == 1, "75 " .. kind .. ": registered and loaded once, then idle", hookCount(BDF) .. "/" .. #mats)
        local w = SC.open{ id = "B75", dismiss = "outside" }
        ticks(2)
        ok(hookCount(BDF) == 1, "75 " .. kind .. ": a later window with dismiss adds no second hook", hookCount(BDF))
        C.order = realOrder
        SC.close(w)
    end
    fresh({ { kind = "text", place = { host = "nowhere" } }, { kind = "image", place = { host = "nowhere" } }, { kind = "button", removed = true, place = { host = "nowhere" } } })
    ticks(3)
    ok(hookCount(BDF) == 0 and #mats == 0, "75 no opener (text, image, a removed button): no hook, no material", hookCount(BDF))
    fresh({ { kind = "dropdown", place = { host = "nowhere" } } })
    C.inDispatch = C.inDispatch + 1
    ticks(3)
    ok(hookCount(BDF) == 0 and #mats == 0, "75 a tick inside core's dispatch: nothing registered or loaded", hookCount(BDF))
    C.inDispatch = C.inDispatch - 1
    ticks(1)
    ok(hookCount(BDF) == 1 and #mats == 1, "75 the next tick outside does it", hookCount(BDF))
    -- the window class can't be loaded: a bounded number of tries
    fresh({ { kind = "dropdown", place = { host = "nowhere" } } })
    local asked = 0
    X._classOf = function(kind) if kind == "screen" then asked = asked + 1 return nil end return realClassOf(kind) end
    ticks(60)
    ok(hookCount(BDF) == 0 and asked >= 1 and asked <= 20, "75 no window class: at most 20 tries", asked)
    X._classOf = realClassOf
    -- RegisterHook throws: one WARN, not tried again
    fresh({ { kind = "button", place = { host = "nowhere" } } })
    local calls, warns = 0, countLogs("windows: RegisterHook(")
    RegisterHook = function(p, f) if p:find(BDF, 1, true) then calls = calls + 1 error("boom") end return realHook(p, f) end
    ticks(5)
    ok(calls == 1 and countLogs("windows: RegisterHook(") == warns + 1, "75 RegisterHook throws: tried once, one WARN", calls)
    RegisterHook, C.order, A.get = realHook, realOrder, realGet
    SC._resetBackdrop()
end
-- ---------------------------------------------------------------- core story 53: no solid chip in a Polar Night row
-- A labelled button StyleFlat doesn't draw: dimmed or selected the frame over its face (accent-ink on the accent face);
-- faceless nothing extra under a band, else the frame. Everything else keeps its chip; nightmare and mouse mode unchanged.
do
    T.restoreNightmare()
    FO._noChip = false
    local NU = theme.themes["polar-night"]
    local fo, ink = NU.buttonStyle.standard.focused, NU.color.accentInk
    local BARE = { background = "none", hover = "none", padding = "none" }
    local function build(id, th)
        local W = SC.open{ id = id, theme = th }
        local L = LS.create{ id = id .. "l", place = { screen = W, corner = "top-left" }, size = { 700, 300 } }
        local r = RS.create{ id = id .. "r", place = { list = L } }
        local function btn(k, spec)
            spec.id, spec.place, spec.onClick = id .. k, spec.place or { row = r }, function() end
            return B.create(spec)
        end
        btn("n", { label = "NAME", style = BARE })
        CK.create{ id = id .. "c", place = { row = r }, onChange = function() end }
        btn("d", { label = "DIM", dimmed = true })
        btn("s", { label = "SEL", selected = true })
        btn("o", { label = "OWN", style = { background = { r = 0.2, g = 0.1, b = 0.1, a = 1 } } })
        btn("g", { icon = { icon = "gear" }, iconSize = 28, dimmed = true })
        btn("t", { label = "GO" })
        local lr = RS.create{ id = id .. "p", place = { screen = W, corner = "bottom-right" } }
        btn("pn", { label = "PANEL NAME", style = BARE, place = { row = lr } })
        tick()
        return W
    end
    local function focus(id) SC.focus(C.els[id].handle) return T.agree(id) end
    local function frameIs(w, face, outline)
        local f = w.flat
        if not f then return false end
        for _, at in ipairs({ 0, 13, 26, 39 }) do -- normal, hover, pressed, disabled
            if not (T.near(f[at + 1], face.r) and T.near(f[at + 4], face.a) and T.near(f[at + 5], outline.r) and T.near(f[at + 8], outline.a) and f[at + 9] == fo.outlineW) then return false end
        end
        return f[53] == 0
    end
    FO._input("keys")
    local W = build("S53", "polar-night")
    local function want(id, look) ok(FO._lookOf(C.els["S53" .. id], true) == look, "53 polar-night keys " .. id .. ": " .. look, FO._lookOf(C.els["S53" .. id], true)) end
    want("n", "hover") want("pn", "frame") want("d", "frame") want("s", "frame") want("t", "frame")
    want("o", "chip") want("g", "chip") want("c", "chip")
    -- R-1: the faceless name under the band: nothing drawn behind or around it
    local n = T.tagged("S53n")
    n.flat, n.colors = nil, nil
    ok(focus("S53n") and C.els["S53n"].chipOn == nil and C.els["S53n"].frameOn == nil and n.flat == nil and n.colors == nil
        and C.els["S53r"].selBg == "solid" and T.tagged("S53r").bg and T.near(T.tagged("S53r").bg[1], NU.color.rowFocus.r), "53 R-1 faceless name in a list row: no chip, no frame, the row's band")
    -- R-2: the same in a layout row (no band)
    local pn = T.tagged("S53pn")
    ok(focus("S53pn") and C.els["S53pn"].chipOn == nil and C.els["S53pn"].frameOn == true and C.els["S53p"].selBg == nil
        and pn.flat and pn.flat[4] == 0 and T.near(pn.flat[5], fo.outline.r) and pn.flat[9] == 2, "53 R-2 faceless name in a layout row: a transparent face, the accent frame")
    -- R-3: dimmed, over its own face; unfocused its look again
    local d, ds = T.tagged("S53d"), C.els["S53d"].style
    ok(focus("S53d") and C.els["S53d"].frameOn == true and C.els["S53d"].chipOn == nil and frameIs(d, ds, fo.outline), "53 R-3 dimmed: the frame over its dimmed face, no chip")
    d.colors = nil
    ok(focus("S53n") and C.els["S53d"].frameOn == nil and d.colors and T.near(d.colors[1], ds.r) and T.near(d.colors[4], ds.a), "53 R-3 dimmed unfocused: its own style again")
    ok(C.els["S53pn"].frameOn == nil, "53 R-2 unfocused: no frame left")
    -- R-4: selected, the accent face with an accent-ink outline
    local sw, ss = T.tagged("S53s"), C.els["S53s"].style
    ok(focus("S53s") and C.els["S53s"].frameOn == true and frameIs(sw, ss.hover, ink), "53 R-4 selected: the frame over the accent face, outline accent-ink")
    ok(sw.content and T.near(sw.content[1], ink.r), "53 R-4 selected: the label stays the accent's ink")
    sw.colors = nil
    ok(focus("S53n") and C.els["S53s"].frameOn == nil and sw.colors and T.near(sw.colors[1], ss.hover.r), "53 R-4 selected unfocused: the selected face again")
    -- a re-style while focused: its own look at once, the tick puts the frame back
    ok(focus("S53d"), "53 re-style: on the dimmed button")
    X.KIND.button.style(C.els["S53d"], d, false)
    ok(C.els["S53d"].frameOn == nil, "53 re-style: the frame's record cleared")
    d.flat = nil
    tick()
    ok(C.els["S53d"].frameOn == true and frameIs(d, ds, fo.outline), "53 re-style: the tick puts the frame back")
    local calls = d.flatCalls
    tick()
    ok(d.flatCalls == calls, "53 tick: framed already, no widget call")
    -- R-7: mouse mode: the frame goes, story 28's face on the dimmed one, no chip; keys again: the frame, not wiped
    FO._input("mouse")
    want("n", "hover") want("pn", "hover") want("d", "face") want("s", "hover") want("t", "frame") want("o", "hover")
    ok(C.els["S53d"].frameOn == nil and C.els["S53d"].faceOn == true, "53 R-7 mouse: the dimmed button's focus face, no frame")
    FO._input("keys")
    ok(C.els["S53d"].frameOn == true and C.els["S53d"].faceOn == nil and frameIs(d, ds, fo.outline), "53 keys again: the face gone first, the frame stays")
    tick()
    ok(C.els["S53d"].frameOn == true, "53 keys again: the frame still on after a tick")
    -- R-5 / R-6 drawn
    ok(focus("S53t") and C.els["S53t"].frameOn == true, "53 R-5 theme-face button: its focused state")
    ok(focus("S53o") and C.els["S53o"].chipOn ~= nil and C.els["S53o"].frameOn == nil, "53 R-6 own background: the chip", tostring(C.els["S53o"].chipOn))
    ok(focus("S53c") and C.els["S53c"].chipOn ~= nil and C.els["S53c"].frameOn == nil, "53 R-6 checkbox: the chip")
    SC.close(W)
    -- R-7: nightmare, keys: as before
    local N = build("N53")
    for id, look in pairs({ n = "hover", pn = "hover", d = "face", s = "hover", t = "hover", o = "hover", g = "face" }) do
        ok(FO._lookOf(C.els["N53" .. id], true) == look, "53 R-7 nightmare keys " .. id .. ": " .. look, FO._lookOf(C.els["N53" .. id], true))
    end
    SC.close(N)
    -- R-3 error: a pak without StyleFlat: one WARN, nothing drawn, focus moves
    local W2 = build("E53", "polar-night")
    local e = T.tagged("E53d")
    e.StyleFlat = nil
    X._resetSetters()
    C.forgetWarning("theme setters")
    local nW = countLogs("the theme setter StyleFlat failed")
    ok(focus("E53d") and C.els["E53d"].frameOn == nil and C.els["E53d"].chipOn == nil, "53 no StyleFlat: nothing drawn, focus moved")
    tick()
    ok(countLogs("the theme setter StyleFlat failed") == nW + 1, "53 no StyleFlat: one WARN", countLogs("the theme setter StyleFlat failed") - nW)
    SC.close(W2)
    X._resetSetters()
end

print(string.format("focus_test: %d passed, %d failed", pass, failN))
if failN > 0 then os.exit(1) end
