-- Unit tests for UI design system story 21 (DW-222): the title menu's native lobby buttons stood in for under a frame
-- theme (ui/game/lobby.lua). No engine: the pure plan (which buttons the party state shows), the install on a fake menu
-- (host collapsed, three stand-ins in the host's box), a click run on the next tick through the subsystem, the party
-- state shown live, removal (host visibility back), a refused layout (one WARN, host untouched), a faulting call.
-- The live look and the real click mapping are the VM's (story 21's game run).
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/lobby_test.lua  (here: MiKTeX's texlua)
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
local hooks = {}
function RegisterHook(fn, cb) hooks[fn] = cb return 1, 1 end
function NotifyOnNewObject() end
function RegisterLoadMapPostHook() end
function FName(s) return s end
function FText(s) return s end
local OBJ = {}
local lib
function StaticFindObject(path) return OBJ[path] or { ok = false } end
local shared = {}
ModRef = { GetSharedVariable = function(_, k) return shared[k] end, SetSharedVariable = function(_, k, v) shared[k] = v end }

local C = require("nucleus.ui.common")
local L = require("nucleus.ui.game.lobby")
REAL_ATTACHED, REAL_LIVE = C.attached, C.liveWidget
C.valid = function(o) return type(o) == "table" and o.ok == true end
C.alive = function(o) return C.valid(o) and not o.dead end
C.bound, C.mod, C.modTag = true, "Test", "Test"
local warns, infos = {}, {}
C.log = { warn = function(f, ...) warns[#warns + 1] = string.format(f, ...) end, info = function(f, ...) infos[#infos + 1] = string.format(f, ...) end, debug = function() end }
local clock = 0
C.micros = function() clock = clock + 1000000 return clock end

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end

-- ---- pure plan
local p = L.plan({ has = false, can = true })
ok(p.create.show and p.create.enabled and not p.invite.show and not p.close.show, "plan: no party shows CREATE only")
p = L.plan({ has = false, can = false })
ok(p.create.show and not p.create.enabled, "plan: create disabled when the game says no")
p = L.plan({ has = true, host = true })
ok(not p.create.show and p.invite.show and p.close.show and not p.close.leave, "plan: the host sees INVITE and CLOSE")
p = L.plan({ has = true, host = false })
ok(not p.invite.show and p.close.show and p.close.leave, "plan: a member sees LEAVE only")
p = L.plan({ has = true, host = true, busy = true })
ok(not p.invite.enabled and not p.close.enabled, "plan: busy disables both")
p = L.plan("bad")
ok(p.create.show and not p.create.enabled, "plan: a bad state is the empty state")

-- ---- fakes
local function widget(name, class)
    local w = { ok = true, name = name, class = class or "UserWidget", kids = {}, vis = 0, enabled = true }
    function w:GetFName() return { ToString = function() return name end } end
    function w:GetClass() return { GetFName = function() return { ToString = function() return w.class end } end } end
    function w:GetAddress() return w end
    function w:GetParent() return w.parent end
    function w:GetOuter() return w.outer end -- story 30: C.attached walks root -> WidgetTree -> its user widget
    function w:IsInViewport() return w.inViewport == true end
    function w:GetChildrenCount() return #w.kids end
    function w:GetChildAt(i) return w.kids[i + 1] end
    function w:GetVisibility() return w.vis end
    function w:SetVisibility(v) w.vis = v end
    function w:SetIsEnabled(v) w.enabled = v end
    function w:SetStyle() end
    function w:BP_OnUnhovered() end
    function w:RemoveFromParent()
        if w.parent then for i, k in ipairs(w.parent.kids) do if k == w then table.remove(w.parent.kids, i) break end end w.parent = nil end
    end
    function w:AddChildToVerticalBox(c)
        c.parent = w
        w.kids[#w.kids + 1] = c
        c.Slot = { SetPadding = function() end, SetHorizontalAlignment = function() end, SetVerticalAlignment = function() end, SetSize = function() end }
        return c.Slot
    end
    return w
end
local box, host, start, menu, sub, created
local function build(boxClass)
    box = widget("NN_PlayActions", boxClass or "VerticalBox")
    host = widget("NN_PartyActions", "NativeWidgetHost")
    start = widget("UI_Button_Master", "UI_Button_Master_C")
    start.Slot = { Padding = { Left = 0, Top = 0, Right = 0, Bottom = 8 }, HorizontalAlignment = 0, VerticalAlignment = 0, Size = { SizeRule = 0, Value = 1 } }
    box:AddChildToVerticalBox(start)
    box:AddChildToVerticalBox(host)
    start.Slot = { Padding = { Left = 0, Top = 0, Right = 0, Bottom = 8 }, HorizontalAlignment = 0, VerticalAlignment = 0, Size = { SizeRule = 0, Value = 1 } }
    menu = widget("MainMenu_C_0")
    menu.inViewport = true
    local tree = widget("WidgetTree_0", "WidgetTree")
    tree.outer = menu
    tree.RootWidget = box -- story 30 loop 1: the real C.attached goes up from a tree's root only when it is RootWidget
    menu.WidgetTree = tree
    box.outer = tree
    menu.UI_Button_Master = start
    function menu:GetOwningPlayer() return { ok = true } end
    created = 0
    lib = { ok = true, Create = function()
        created = created + 1
        return widget("UI_Button_Master_C_" .. created, "UI_Button_Master_C")
    end }
    OBJ["/Script/UMG.Default__WidgetBlueprintLibrary"] = lib
    OBJ[C.GAME_BUTTON_CLASS] = { ok = true }
    sub = { ok = true, st = { has = false, host = false, busy = false, can = true }, called = {} }
    for k, fn in pairs({ has = "HasParty", host = "IsPartyHost", busy = "IsPartyBusy", can = "CanCreateMenuParty" }) do
        sub[fn] = function(s) return s.st[k] end
    end
    for _, fn in ipairs({ "CreateMenuParty", "InviteFriends", "LeaveParty" }) do
        sub[fn] = function(s) s.called[#s.called + 1] = fn return true end
    end
    function sub:GetMenuError() return 0 end
    function FindFirstOf() return sub end
    L._reset()
    warns, infos = {}, {}
end
local function findNamed(root, want)
    local out = {}
    local function walk(w)
        if want[w.name] then out[w.name] = w end
        for _, k in ipairs(w.kids) do walk(k) end
    end
    walk(root)
    return out
end
local function tick(wanted)
    return L.sync({ menu = menu, path = "P", root = menu.WidgetTree.RootWidget, wanted = wanted, findNamed = findNamed })
end

-- ---- install, state, click, remove
build()
ok(tick(false) == false and host.vis == 0, "nightmare: nothing touched")
ok(tick(true) == true, "polar-night: the first tick installs and reports a change")
ok(host.vis == L.COLLAPSED, "install: the native host is collapsed")
ok(#box.kids == 5, "install: three stand-ins joined the box", #box.kids)
local names = L._rec().names
ok(names.create and names.invite and names.close, "install: a name for each key")
local function btn(k)
    for _, c in ipairs(box.kids) do if c.name == names[k] then return c end end
end
ok(btn("create").vis == 0 and btn("invite").vis == L.COLLAPSED and btn("close").vis == L.COLLAPSED, "state none: CREATE shown only")
ok(btn("create").enabled == true, "state none: CREATE enabled")
sub.st.has, sub.st.host = true, true
for _ = 1, 6 do tick(true) end
ok(btn("create").vis == L.COLLAPSED and btn("invite").vis == 0 and btn("close").vis == 0, "state party host: INVITE and CLOSE shown")
local hook = hooks["/Script/CommonUI.CommonButtonBase:HandleButtonClicked"]
ok(hook ~= nil, "the click hook is registered")
hook({ get = function() return btn("invite") end })
tick(true)
ok(sub.called[1] == "InviteFriends", "a click on INVITE calls InviteFriends", sub.called[1])
hook({ get = function() return btn("close") end })
tick(true)
ok(sub.called[2] == "LeaveParty", "a click on CLOSE calls LeaveParty", sub.called[2])
hook({ get = function() return widget("Other", "UI_Button_Master_C") end })
tick(true)
ok(#sub.called == 2, "a click on another button calls nothing")
host.vis = 0
tick(true)
ok(host.vis == L.COLLAPSED, "the host is kept collapsed")
ok(tick(false) == true, "back to nightmare reports a change")
ok(host.vis == 0 and #box.kids == 2, "remove: host visibility back, stand-ins gone", #box.kids)
ok(L._rec() == nil, "remove: no record")

-- a faulting call is one WARN and the buttons stay
build()
tick(true)
names = L._rec().names
sub.st.has, sub.st.host = true, true
sub.LeaveParty = function() error("boom\nsecond line") end
for _ = 1, 6 do tick(true) end
hook({ get = function() return btn("close") end })
tick(true)
ok(#warns == 1 and warns[1]:find("boom", 1, true) and not warns[1]:find("second", 1, true), "a faulting call is one WARN, first line only", warns[1])
ok(host.vis == L.COLLAPSED and #box.kids == 5, "a faulting call leaves the stand-ins")

-- a layout that does not match: host untouched, one WARN
build("Overlay")
ok(tick(true) == false and host.vis == 0 and #box.kids == 2, "a parent that is no VerticalBox: nothing built")
tick(true)
ok(#warns == 1 and warns[1]:find("not a VerticalBox", 1, true), "a refused layout is one WARN", #warns)

-- a failing build puts everything back
build()
lib.Create = function()
    created = created + 1
    if created > 1 then error("no more") end
    return widget("G" .. created, "UI_Button_Master_C")
end
tick(true)
ok(host.vis == 0 and #box.kids == 2 and L._rec() == nil, "a failed build removes what it added and leaves the host")
ok(#warns >= 1, "a failed build is a WARN")

-- the menu goes away: the record goes, nothing is touched
build()
tick(true)
ok(L.sync({ wanted = false }) == true and L._rec() == nil, "a gone menu drops the record")

-- unload with the menu alive
build()
tick(true)
L.sync({ menu = menu, wanted = false, findNamed = findNamed })
ok(host.vis == 0 and #box.kids == 2, "unload: the game's host is back")

-- UI design system story 30: the names that left are handed to look.lua (L.takeDropped), once each
build()
tick(true)
names = L._rec().names
L.takeDropped()
tick(false)
local d = L.takeDropped()
local set = {}
for _, nm in ipairs(d) do set[nm] = true end
ok(#d == 3 and set[names.create] and set[names.invite] and set[names.close], "story 30 remove: the three stand-in names are dropped for look.lua", #d)
ok(#L.takeDropped() == 0, "story 30 remove: handed over once")

-- a stand-in that left the box (the game rebuilt it on a party change): the rest removed, every name dropped, the rec
-- gone; the next tick builds new ones and the host's own visibility (from before core collapsed it) is kept
build()
host.vis = 4
tick(true)
names = L._rec().names
L.takeDropped()
btn("invite"):RemoveFromParent()
local changedAt = nil
for i = 1, 6 do if tick(true) and not changedAt then changedAt = i end if L._rec() == nil then break end end
ok(changedAt ~= nil and L._rec() == nil, "story 30 rebuild: a missing stand-in drops the record and reports a change", changedAt)
ok(#box.kids == 2, "story 30 rebuild: the stand-ins left in the box are removed", #box.kids)
d = L.takeDropped()
ok(#d == 3, "story 30 rebuild: all three names dropped", #d)
ok(host.vis == L.COLLAPSED, "story 30 rebuild: the host stays collapsed meanwhile")
tick(true)
ok(L._rec() ~= nil and L._rec().hostVis == 4 and #box.kids == 5, "story 30 rebuild: new stand-ins, the host's own visibility kept", L._rec() and L._rec().hostVis)
tick(false)
ok(host.vis == 4, "story 30 rebuild: nightmare gives the host its own visibility back, not core's collapse", host.vis)

-- a dead stand-in (destroyed, not yet collected: C.alive false) is touched no more: no label pass, the record rebuilt
build()
tick(true)
names = L._rec().names
L.takeDropped()
local dead = btn("create")
local unhov = 0
dead.BP_OnUnhovered = function() unhov = unhov + 1 end
dead.dead = true
for _ = 1, 6 do tick(true) if L._rec() == nil then break end end
ok(L._rec() == nil and unhov == 0, "story 30 dead: a dead stand-in gets no call and the record goes", unhov)
ok(#L.takeDropped() == 3, "story 30 dead: its names dropped")

-- a stand-in no longer under the menu (detached: alive, no parent): the same
build()
tick(true)
L.takeDropped()
local lone = btn("close")
lone.parent = nil
for _ = 1, 6 do tick(true) if L._rec() == nil then break end end
ok(L._rec() == nil and #L.takeDropped() == 3, "story 30 detached: a stand-in off the menu's tree drops the record")

-- ---- story 30, review loop 1
-- (f) the gate these tests exercise is core's own C.attached (only C.valid and C.alive are faked): a stand-in under the
-- menu is attached through the real walk, and one taken off it is not
ok(C.attached == REAL_ATTACHED and C.liveWidget == REAL_LIVE, "loop 1 (f): lobby_test runs the real C.attached")
build()
tick(true)
ok(C.attached(btn("create"), menu) == true and C.attached(btn("create")) == true, "loop 1 (f): a stand-in in the box is attached (real walk, with and without top)")
local offTree = widget("Loose", "UI_Button_Master_C")
offTree.outer = menu.WidgetTree -- a designer-style widget whose outer is the tree but is not its RootWidget
ok(C.attached(offTree, menu) == false, "loop 1 (f): a widget whose outer is the tree but is not its root is not attached")

-- (b) the label pass on the install tick (changed: the rebuild check is skipped) with a stand-in that turned dead or
-- detached after it was built: no Button Text write and no BP_OnUnhovered from the label pass
for _, how in ipairs({ "dead", "detached" }) do
    build()
    local victim, unhovB = nil, 0
    local realCreate = lib.Create
    lib.Create = function(...)
        local g = realCreate(...)
        if not victim then
            victim = g
            -- install's last call on each new button is BP_OnUnhovered: from then on this one is gone for the game
            g.BP_OnUnhovered = function(self)
                if how == "dead" then self.dead = true else self.parent = nil end
                self["Button Text"] = "SENTINEL"
                self.BP_OnUnhovered = function() unhovB = unhovB + 1 end
            end
        end
        return g
    end
    ok(tick(true) == true and L._rec() ~= nil, "loop 1 (b) " .. how .. ": the install tick ran")
    ok(victim["Button Text"] == "SENTINEL", "loop 1 (b) " .. how .. ": no Button Text write from the label pass", tostring(victim["Button Text"]))
    ok(unhovB == 0, "loop 1 (b) " .. how .. ": no BP_OnUnhovered from the label pass", unhovB)
    ok(L._rec().label.create == nil, "loop 1 (b) " .. how .. ": its label is not recorded as set")
    -- the others got theirs
    ok(btn("invite")["Button Text"] == "INVITE FRIENDS", "loop 1 (b) " .. how .. ": a live stand-in got its label", tostring(btn("invite")["Button Text"]))
end

-- (g) keptVis: after a rebuild drop, the host is never left collapsed with no stand-ins
local function rebuildDrop()
    build()
    host.vis = 4
    tick(true)
    names = L._rec().names
    btn("invite"):RemoveFromParent()
    for _ = 1, 6 do tick(true) if L._rec() == nil then break end end
    L.takeDropped()
end
-- (g1) the next sync is not wanted (a theme change to nightmare on that tick)
rebuildDrop()
ok(L._rec() == nil and host.vis == L.COLLAPSED and L._kept() == 4, "loop 1 (g1): dropped, host still collapsed, its visibility kept")
ok(tick(false) == true and host.vis == 4, "loop 1 (g1): nightmare next gives the host its own visibility back", host.vis)
ok(L._kept() == nil and #box.kids == 2, "loop 1 (g1): nothing kept, no stand-ins", #box.kids)
-- (g2) the next install returns nil (the button class is not loaded on that tick)
rebuildDrop()
OBJ[C.GAME_BUTTON_CLASS] = nil
ok(tick(true) == false and L._rec() == nil, "loop 1 (g2): install builds nothing")
ok(host.vis == 4 and #box.kids == 2 and L._kept() == nil, "loop 1 (g2): the host has its own visibility back", host.vis)
OBJ[C.GAME_BUTTON_CLASS] = { ok = true }
tick(true)
ok(L._rec() ~= nil and L._rec().hostVis == 4 and host.vis == L.COLLAPSED, "loop 1 (g2): the next install reads the host's own visibility", L._rec() and L._rec().hostVis)
-- (g3) the menu changed meanwhile: what was kept belongs to the old menu and is not applied
rebuildDrop()
L.sync({ menu = menu, path = "OTHER", root = menu.WidgetTree.RootWidget, wanted = false, findNamed = findNamed })
ok(host.vis == L.COLLAPSED, "loop 1 (g3): another menu path does not get the old host's visibility")

print(string.format("lobby_test: %d passed, %d failed", pass, failN))
os.exit(failN == 0 and 0 or 1)
