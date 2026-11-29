-- Unit tests for UI design system story 30: the gate before every call on a game widget (ui/common.lua): C.alive (the
-- UE4SS type gate, the address check, then KismetSystemLibrary:IsValid called as a UFunction), C.attached (alive, and
-- its parent chain through each widget tree reaches a user widget in the viewport, or the given top) and C.liveWidget.
-- No engine: fake widgets with GetParent, GetOuter, IsInViewport, GetClass and GetAddress; C.isUObject accepts them.
-- Cases (the story's matrix): live, destroyed but not yet collected (the garbage flag), detached (RemoveFromParent),
-- a tree whose user widget left the viewport, not a UObject (nil, a table, a TrivialObject), the gate raising (one WARN).
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/attach_test.lua  (here: MiKTeX's texlua)
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.51.1", floor = "0.1.0" } end
table.insert(package.searchers, 2, function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local f = io.open(path, "r")
    if not f then return "\n\tno file " .. path end
    f:close()
    return assert(loadfile(path)), path
end)
function RegisterHook() return 1, 1 end
function NotifyOnNewObject() end
function FName(s) return s end
function FText(s) return s end
local garbage = {}            -- objects the game destroyed (KismetSystemLibrary:IsValid false)
local kslCalls, kslRaise = 0, false
local KSL_FN = setmetatable({ fake = true }, { __call = function(_, cdo, o)
    kslCalls = kslCalls + 1
    if kslRaise then error("boom ksl\nsecond line") end
    return not garbage[o]
end })
function KSL_FN:IsValid() return true end
function KSL_FN:type() return "UFunction" end
local KSL_CDO = { fake = true }
function KSL_CDO:IsValid() return true end
function KSL_CDO:type() return "UObject" end
function StaticFindObject(p)
    if p == "/Script/Engine.KismetSystemLibrary:IsValid" then return KSL_FN end
    if p == "/Script/Engine.Default__KismetSystemLibrary" then return KSL_CDO end
    return nil
end

local C = require("nucleus.ui.common")
C.isUObject = function(v) return type(v) == "table" and v.fake == true end
C.valid = function(o) return type(o) == "table" and o.fake == true and o.freed ~= true end
C.bound, C.mod, C.modTag = true, "Test", "Test"
local warns = {}
C.log = { warn = function(f, ...) warns[#warns + 1] = string.format(f, ...) end, info = function() end, debug = function() end }

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end

-- ---- fakes: a user widget (in the viewport or not) whose WidgetTree's root panel holds a VerticalBox with a button
local NIL = { fake = true, freed = true } -- UE4SS's invalid wrapper for a null return
local function obj(name, class, wrapper)
    local o = { fake = true, name = name, class = class, wrapper = wrapper or "UObject" }
    function o:type() return o.wrapper end
    function o:IsValid() return o.freed ~= true end
    function o:GetAddress() return o end
    function o:GetClass() return { GetFName = function() return { ToString = function() return o.class end } end } end
    function o:GetFName() return { ToString = function() return o.name end } end
    function o:GetParent() return o.parent or NIL end
    function o:GetOuter() return o.outer or NIL end
    function o:IsInViewport() return o.inViewport == true end
    return o
end
local function tree(name)
    local menu = obj(name, "MainMenu_C")
    menu.inViewport = true
    local wt = obj("WidgetTree_0", "WidgetTree")
    wt.outer = menu
    local root = obj("CanvasPanel_17", "CanvasPanel")
    root.outer = wt
    wt.RootWidget = root
    local box = obj("VerticalBox_104", "VerticalBox")
    box.parent, box.outer = root, wt
    local btn = obj("UI_Button_Master_C_1", "UI_Button_Master_C")
    btn.parent = box
    btn.outer = obj("BP_GameInstance_C_0", "BP_GameInstance_C") -- created by WidgetBlueprintLibrary:Create: the game instance
    -- a button user widget's own tree (its label inside it)
    local bwt = obj("WidgetTree_1", "WidgetTree")
    bwt.outer = btn
    local label = obj("ButtonText", "CommonTextBlock")
    label.outer = bwt
    local inner = obj("Overlay_0", "Overlay")
    inner.outer = bwt
    bwt.RootWidget = inner
    label.parent = inner
    return { menu = menu, root = root, box = box, btn = btn, label = label, wt = wt, inner = inner, bwt = bwt }
end

-- live: alive, and up the chain to the menu in the viewport
local t = tree("MainMenu_C_1")
ok(C.alive(t.btn) == true, "live: alive")
ok(C.attached(t.btn) == true, "live: a button in the menu's box is attached (viewport)")
ok(C.attached(t.label) == true, "live: a label inside the button's own tree is attached (tree root -> its user widget -> on up)")
ok(C.attached(t.btn, t.menu) == true, "live: attached up to the given top")
ok(C.liveWidget(t.btn) == t.btn and C.liveWidget(t.btn, t.menu) == t.btn, "live: liveWidget gives the widget back")
ok(C.attached(t.menu) == true, "live: the menu itself (no parent, in the viewport)")

-- destroyed, not yet collected: UE4SS's IsValid still true, the garbage flag set
garbage[t.btn] = true
local before = kslCalls
ok(C.alive(t.btn) == false and kslCalls > before, "destroyed: KismetSystemLibrary:IsValid (the UFunction) says not alive")
ok(C.attached(t.btn) == false and C.liveWidget(t.btn) == nil, "destroyed: not attached, liveWidget nil")
garbage[t.btn] = nil
garbage[t.menu] = true
ok(C.attached(t.btn, t.menu) == false, "destroyed top: a button under a dead top is not attached")
garbage[t.menu] = nil
-- the address freed: UE4SS's own IsValid false, the UFunction never called
t.btn.freed = true
before = kslCalls
ok(C.alive(t.btn) == false and kslCalls == before, "freed address: not alive, no UFunction call")
t.btn.freed = nil

-- detached (RemoveFromParent): alive, no parent, its outer the game instance (not a WidgetTree)
t.btn.parent = nil
ok(C.alive(t.btn) == true and C.attached(t.btn) == false, "detached: alive but not attached")
ok(C.attached(t.btn, t.menu) == false, "detached: not attached to the menu either")
ok(C.liveWidget(t.btn) == nil, "detached: liveWidget nil")
t.btn.parent = t.box
-- (h) a designer widget taken out with RemoveFromParent: no parent, and its outer is still the menu's WidgetTree,
-- whose RootWidget is another widget (the canvas): not attached, and nothing under it either
t.box.parent = nil
ok(C.alive(t.box) == true and C.attached(t.box) == false, "removed designer widget (outer the tree, not its root): not attached")
ok(C.attached(t.btn) == false and C.attached(t.btn, t.menu) == false, "removed designer widget: a button under it is not attached")
t.box.parent = t.root
ok(C.attached(t.btn) == true, "the designer widget put back: attached again")
-- a tree whose RootWidget reads as null: not attached
t.wt.RootWidget = NIL
ok(C.attached(t.btn) == false, "a tree with no RootWidget: not attached")
t.wt.RootWidget = t.root
-- the button's own tree has another RootWidget now: its old root (and the label under it) is not attached
local otherRoot = obj("Overlay_1", "Overlay")
otherRoot.outer = t.bwt
t.bwt.RootWidget = otherRoot
ok(C.attached(t.label) == false, "a tree root that is no longer its tree's RootWidget: not attached")
t.bwt.RootWidget = t.inner
ok(C.attached(t.label) == true, "the tree's RootWidget back: the label is attached again")
-- the menu out of the viewport: attached only when its own top is given
t.menu.inViewport = false
ok(C.attached(t.btn) == false, "menu out of the viewport: not attached to the viewport")
ok(C.attached(t.btn, t.menu) == true, "menu out of the viewport: still under the given top (the record's screen)")
t.menu.inViewport = true
-- another top: the chain never reaches it
local other = tree("MainMenu_C_2")
ok(C.attached(t.btn, other.menu) == false, "another top: not attached to it")
-- a chain longer than the bound (a cycle): false, no hang
local a, b = obj("A", "Border"), obj("B", "Border")
a.parent, b.parent = b, a
ok(C.attached(a) == false, "a parent cycle: bounded, not attached")

-- not a UObject: nil, a table, a TrivialObject (UE4SS wrapper type not a UObject's), a number
ok(C.alive(nil) == false and C.attached(nil) == false and C.liveWidget(nil) == nil, "nil: false")
ok(C.attached({}) == false, "a plain table: false")
local triv = obj("x", "x", "TrivialObject")
before = kslCalls
ok(C.alive(triv) == false and C.attached(triv) == false and kslCalls == before, "a TrivialObject: false, the UFunction never reached")
ok(C.attached(42) == false, "a number: false")

-- the gate raises: false and one WARN (first line only)
kslRaise = true
warns = {}
ok(C.alive(t.btn) == false and C.attached(t.btn) == false and C.liveWidget(t.btn) == nil, "raise: false")
C.alive(t.btn)
local n = 0
for _, w in ipairs(warns) do if w:find("KismetSystemLibrary:IsValid raised", 1, true) then n = n + 1 end end
ok(n == 1 and not warns[1]:find("second line", 1, true), "raise: one WARN, first line only", table.concat(warns, " | "))
kslRaise = false
-- a raise inside the walk itself (a GetParent that throws past its own guard is caught; one WARN for the walk)
local realValid = C.valid
local calls = 0
C.valid = function(o) calls = calls + 1 if calls > 3 and o ~= t.btn then error("walk boom") end return realValid(o) end
warns = {}
ok(C.attached(t.btn) == false, "a raise in the walk: false")
C.attached(t.btn)
n = 0
for _, w in ipairs(warns) do if w:find("attached check raised", 1, true) then n = n + 1 end end
ok(n == 1, "a raise in the walk: one WARN", table.concat(warns, " | "))
C.valid = realValid

print(string.format("attach_test: %d passed, %d failed", pass, failN))
os.exit(failN == 0 and 0 or 1)
