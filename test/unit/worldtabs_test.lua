-- Unit tests for game update V8.3.3 story 13's adopted World Settings tab bar (ui/game/worldtabs.lua) and the virtual bar
-- ui/tabs.lua serves for it, no engine: create's validation (every rule and its text), the pure parts (the shown group, the
-- tab an element goes to, the bar search's throttle, the badge text), and the live paths on a fake screen: the selection
-- poll (a click on the game's tab runs onSelect once; the first poll of an open and select() run none), LB/RB and Q/E through
-- the key loop with wrap, the placed elements put in their group boxes (and other mods' by the tab they publish), badges on
-- the game's tab labels with their restore, the reset confirm with its count, an absent bar, remove. The real widgets
-- (Groups, Select(), the key preprocessor) are the VM's: the createserver scenario (test/SkelTest/Scripts/worldtabs.lua).
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/worldtabs_test.lua  (here: MiKTeX's texlua)
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.59.1", floor = "0.1.0" } end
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
function StaticFindObject() return { ok = false } end
function FindAllOf() return {} end
local loops, cancelled = {}, {}
function LoopInGameThreadWithDelay(ms, fn) loops[#loops + 1] = fn return #loops end
function CancelDelayedAction(h) cancelled[#cancelled + 1] = h end
function FName(s) return s end
function FText(s) return { ToString = function() return s end } end
local vars = {}
ModRef = { GetSharedVariable = function(_, k) return vars[k] end, SetSharedVariable = function(_, k, v) vars[k] = v end }

local C = require("nucleus.ui.common")
local X = require("nucleus.ui.text")
local T = require("nucleus.ui.tabs")
local G = require("nucleus.ui.game")
local GL = require("nucleus.ui.game.look")
local GT = require("nucleus.ui.game.tabs")
local RW = require("nucleus.ui.row")
local WT = require("nucleus.ui.game.worldtabs")
C.valid = function(o) return type(o) == "table" and o.ok == true end
C.alive = function(o) return C.valid(o) and not o.dead end
C.bound, C.mod, C.modTag = true, "Test", "Test"
local warns = {}
C.log = { warn = function(fmt, ...) warns[#warns + 1] = string.format(fmt, ...) end, info = function() end, debug = function() end }
C.ref, C.deref, C.free = function(o) return o end, function(h) return h end, function() end
C.pathOf = function(o) return o.path end
GL.focusTick = function() end
X._ensureGame = function() end

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function raises(f, text, name)
    local r, e = pcall(f)
    ok(not r and tostring(e):find(text, 1, true) ~= nil, name, r and "no error" or e)
end

local P = "nucleus.ui.game.worldTabs."
local HOST, BOX = "createServer", "VerticalBox_202"

-- ---------------------------------------------------------------- pure
ok(WT._due(0) and WT._due(5) and not WT._due(6) and not WT._due(14) and WT._due(15) and WT._due(25), "bar search: every call for 5 misses, then every 10th")
ok(WT._badgeText("CREW", "3") == "CREW 3", "badge text: label, space, badge")
do
    local gi, bad = WT._targetOf("crew", nil)
    ok(gi == 2 and bad == false, "target: crew is group 2")
    gi, bad = WT._targetOf("supplies", "enemies")
    ok(gi == 4 and bad == false, "target: supplies is group 4 whatever othersTab")
    gi, bad = WT._targetOf(nil, nil)
    ok(gi == 0 and bad == false, "target: no tab, no othersTab: the container")
    gi, bad = WT._targetOf(nil, "enemies")
    ok(gi == 3 and bad == false, "target: no tab joins othersTab")
    gi, bad = WT._targetOf("moon", nil)
    ok(gi == 0 and bad == true, "target: an unknown tab stays in the container, flagged")
    gi, bad = WT._targetOf("moon", "crew")
    ok(gi == 2 and bad == true, "target: an unknown tab joins othersTab, flagged")
end
ok(WT._validBadge(nil, P .. "setBadge") == nil and WT._validBadge("", P .. "setBadge") == nil and WT._validBadge("12345678", P .. "setBadge") == "12345678", "badge: nil, '' (none) and 8 bytes pass")
raises(function() WT._validBadge("123456789", P .. "setBadge") end, P .. "setBadge: text is 9 bytes, 0 to 8 allowed", "badge: 9 bytes")
raises(function() WT._validBadge(5, P .. "setBadge") end, P .. "setBadge: text must be a string or nil, got 5", "badge: a number")
raises(function() WT._validBadge("\xff", P .. "setBadge") end, P .. "setBadge: text is not valid UTF-8", "badge: bad UTF-8")
raises(function() WT._validBadge("a\nb", P .. "setBadge") end, P .. "setBadge: text must not hold control characters", "badge: a control character")
do
    local s = WT._safeLog("a\n\27b" .. string.rep("x", 40))
    ok(#s == 32 and not s:find("%c") and s:sub(1, 4) == "a??b", "safeLog: bounded to 32 bytes, control characters replaced", s)
    ok(WT._safeLog("Waypoints") == "Waypoints" and WT._safeLog(5) == "5", "safeLog: plain values pass")
end
raises(function() WT.stats(1) end, P .. "stats: expected 0 arguments, got 1", "stats: an argument")

-- ---------------------------------------------------------------- create's validation
local fn = function() end
local function create(o) return function() return WT.create(o) end end
local base = function(o)
    local t = { id = "wt", onSelect = fn }
    for k, v in pairs(o or {}) do t[k] = v end
    return t
end
raises(create(5), P .. "create: expected a table", "create(5)")
raises(function() return WT.create(base(), 1) end, P .. "create: expected 1 argument (a table), got 2", "create: two arguments")
raises(create(base({ bogus = 1 })), P .. "create: unknown key 'bogus' (valid: id, keys, onReset, onSelect, othersTab, theme)", "create: an unknown key")
raises(create(base({ host = "createServer" })), P .. "create: unknown key 'host'", "create: host is not a key (the screen is fixed)")
raises(create({ onSelect = fn }), "id must be a string", "create: no id")
raises(create(base({ id = "bad id" })), "has characters outside", "create: a bad id")
raises(create(base({ onSelect = 5 })), P .. "create: onSelect must be a function or nil, got 5", "create: onSelect a number")
raises(create(base({ onReset = "x" })), P .. "create: onReset must be a function or nil, got 'x'", "create: onReset a string")
raises(create(base({ keys = "yes" })), P .. "create: keys must be a boolean or nil, got 'yes'", "create: keys a string")
raises(create(base({ theme = "bogus" })), P .. "create: theme must be one of nightmare, polar-night or nil, got 'bogus'", "create: theme unknown")
raises(create(base({ othersTab = "moon" })), P .. "create: othersTab must be one of expedition, crew, enemies, supplies or nil, got 'moon'", "create: othersTab unknown")
raises(create(base({ othersTab = 5 })), P .. "create: othersTab must be one of expedition, crew, enemies, supplies or nil, got 5", "create: othersTab a number")
do
    local prev = vars[C.hostThemeKey(HOST)]
    vars[C.hostThemeKey(HOST)] = "nightmare OtherMod"
    raises(create(base({ theme = "polar-night" })), P .. "create: createServer's theme is already 'nightmare', named by OtherMod", "create: another mod owns the screen with another theme")
    vars[C.hostThemeKey(HOST)] = prev
end
do
    local el = { id = "taken", kind = "text", removed = false }
    C.els.taken = el
    raises(create(base({ id = "taken" })), P .. "create: id 'taken' is already a text element of this mod", "create: an id of another element")
    C.els.taken = nil
    X._boxManagers[HOST .. "|" .. BOX] = {}
    raises(create(base()), P .. "create: createServer's 'VerticalBox_202' is already managed by a game tab bar", "create: the container has a game.tabs bar")
    X._boxManagers[HOST .. "|" .. BOX] = nil
end
ok(next(WT._recs) == nil and next(T._virtual) == nil and X._boxManagers[HOST .. "|" .. BOX] == nil and C.ownTheme[HOST] == nil, "create: nothing registered after the refused creates")

-- forged handles
raises(function() WT.select({}, "crew") end, P .. "select: not a game world tab bar handle", "select({})")
raises(function() WT.selected(nil) end, P .. "selected: expected a game world tab bar handle, got nil", "selected(nil)")
raises(function() WT.setBadge({}, "crew", "1") end, P .. "setBadge: not a game world tab bar handle", "setBadge({})")
raises(function() WT.setMarker({}, "crew", true) end, P .. "setMarker: not a game world tab bar handle", "setMarker({})")
raises(function() WT.setMarker(nil, "crew", true) end, P .. "setMarker: expected a game world tab bar handle, got nil", "setMarker(nil)")
raises(function() WT.setKeys({}, true) end, P .. "setKeys: not a game world tab bar handle", "setKeys({})")
raises(function() WT.askReset({}) end, P .. "askReset: not a game world tab bar handle", "askReset({})")
raises(function() WT.remove({}) end, P .. "remove: not a game world tab bar handle", "remove({})")
raises(function() WT.remove({}, 1) end, P .. "remove: expected 1 argument (handle), got 2", "remove({}, 1)")

-- ---------------------------------------------------------------- a fake screen
local addr = 0x7000
local function W(name, cls, extra)
    addr = addr + 16
    local w = { ok = true, name = name, cls = cls or "Overlay", children = {}, addr = addr, vis = 4 }
    for k, v in pairs(extra or {}) do w[k] = v end
    function w:GetAddress() return self.addr end
    function w:GetFName() return { ToString = function() return self.name end } end
    function w:GetClass() local c = self.cls return { GetFName = function() return { ToString = function() return c end } end } end
    function w:GetChildrenCount() return #self.children end
    function w:GetChildAt(i) return self.children[i + 1] end
    function w:RemoveChild(c)
        for i, x in ipairs(self.children) do if x == c then table.remove(self.children, i) c.parent = nil return true end end
        return false
    end
    function w:AddChild(c)
        if c.parent then c.parent:RemoveChild(c) end
        c.parent = self
        self.children[#self.children + 1] = c
        return {}
    end
    function w:GetParent() return self.parent end
    function w:RemoveFromParent() if self.parent then self.parent:RemoveChild(self) end end
    function w:GetVisibility() return self.vis end
    function w:SetVisibility(v) self.vis = v end
    function w:HasFocusedDescendants() return false end
    function w:HasKeyboardFocus() return false end
    return w
end
local screen, root, box, bar, groups, tabs, labels, selectCalls
local function nameList(w) local t = {} for _, c in ipairs(w.children) do t[#t + 1] = c.name end return table.concat(t, ",") end
local function buildScreen(path)
    screen = { ok = true, path = path }
    root = W("CanvasPanel_21", "CanvasPanel")
    box = W(BOX, "VerticalBox")
    bar = W(BAR or "NNWorldSettingsTabs", "NNWorldSettingsBar", { Groups = {}, Tabs = {} })
    root:AddChild(bar)
    root:AddChild(box)
    groups, tabs, labels, selectCalls = {}, {}, {}, {}
    local names, texts = { "Expedition", "Crew", "Enemies", "Supplies" }, nil
    for i = 1, 4 do
        local g = W("VerticalBox_" .. (2147476000 + i), "VerticalBox", { vis = i == 1 and 4 or 1 })
        g:AddChild(W("GameRow_" .. i, "Overlay"))
        box:AddChild(g)
        groups[i] = g
        bar.Groups[i] = g
        local lab = W("TextBlock_" .. i, "TextBlock", { text = names[i] })
        function lab:GetText() return FText(self.text) end
        function lab:SetText(ft) self.text = ft:ToString() end
        local ov = W("Overlay_t" .. i, "Overlay")
        ov:AddChild(lab)
        local t = W("NNWorldTab" .. (i - 1), "NNWorldSettingsTab")
        t:AddChild(ov)
        function t:Select()
            selectCalls[#selectCalls + 1] = i
            for j = 1, 4 do groups[j].vis = j == i and 4 or 1 end
        end
        tabs[i], labels[i] = t, lab
        bar.Tabs[i] = t
    end
end
local present = true -- the bar is on the screen
X._namedOf = function(host, s, name, retry) if present and name == "NNWorldSettingsTabs" then return bar end return nil end
X._gameBox = function(host, s, name) return name == BOX and box or nil end
G._poll = function(host) if host == HOST then return screen end return nil end
local watchFn
G._watch = function(host, f) watchFn = f return 1 end
G._ticker = function() end
X._liveWidget = function(e) return e and e.w end
X._coreTagOf = function(c) return c.tag end
X._elOfTag = function(tag) return tag == "nucleus:Test:mine" and C.els.mine or nil end
X._afterInsert = function() end
BAR = "NNWorldSettingsTabs"
buildScreen("open1")

-- ---------------------------------------------------------------- a live bar
local sel = {}
local resets = {}
local h = WT.create(base({ onSelect = function(id, how) sel[#sel + 1] = id .. ":" .. how end, onReset = function(hh, id) resets[#resets + 1] = { hh = hh, id = id } end, theme = "polar-night" }))
ok(type(h) == "table" and tostring(h) == "game world tab bar 'wt'", "create: a handle")
ok(T._virtual.wt ~= nil and T._virtual.wt.virtual == true and #T._virtual.wt.tabs == 4, "create: the bar is registered with the key loop as a virtual bar of four tabs")
ok(X._boxManagers[HOST .. "|" .. BOX] ~= nil, "create: the container has a manager")
ok(C.ownTheme[HOST] == "polar-night" and vars[C.hostThemeKey(HOST)] == "polar-night Test", "create: the theme is owned and published")
ok(#loops == 1, "create: the poll loop started")
raises(create(base({ id = "other" })), P .. "create: this mod already has game world tab bar 'wt' (one per Lua state)", "create: a second bar in this state")
raises(create(base({ theme = "nightmare" })), "theme 'nightmare' differs from the theme 'polar-night' this mod already named for createServer", "create again: another theme")
ok(WT.selected(h) == "expedition", "selected: expedition before any poll")

-- the first poll of an open follows the game without onSelect
WT._poll(WT._recs.wt)
ok(#sel == 0 and WT.selected(h) == "expedition", "poll: the first poll of an open runs no onSelect")
WT._poll(WT._recs.wt)
ok(#sel == 0, "poll: nothing changed, nothing run")
-- a click: the game's own button
tabs[2]:Select()
selectCalls = {}
WT._poll(WT._recs.wt)
ok(#sel == 1 and sel[1] == "crew:click" and WT.selected(h) == "crew", "poll: a click on Crew runs onSelect('crew', 'click') once and selected says crew", table.concat(sel, ","))
WT._poll(WT._recs.wt)
ok(#sel == 1, "poll: not again for the same tab")
tabs[3]:Select()
WT._poll(WT._recs.wt)
tabs[1]:Select()
WT._poll(WT._recs.wt)
ok(table.concat(sel, ",") == "crew:click,enemies:click,expedition:click" and WT.selected(h) == "expedition", "poll: each change once, in order", table.concat(sel, ","))
-- select(): the game's own tab, no onSelect
selectCalls = {}
WT.select(h, "supplies")
ok(selectCalls[1] == 4 and WT.selected(h) == "supplies", "select: asks the game for the tab and selected says so")
WT._poll(WT._recs.wt)
ok(#sel == 3, "select: no onSelect (and the poll that follows runs none)", #sel)
selectCalls = {}
WT.select(h, "supplies")
ok(#selectCalls == 0, "select: the same tab asks nothing")
raises(function() WT.select(h, "moon") end, P .. "select: 'moon' is not a tab of game world tab bar 'wt' (valid: expedition, crew, enemies, supplies)", "select: an unknown tab")
raises(function() WT.select(h, 5) end, P .. "select: id must be a tab id (expedition, crew, enemies, supplies), got 5", "select: a number")
raises(function() WT.select(h) end, P .. "select: expected 2 arguments (handle, id), got 1", "select: no id")
raises(function() WT.selected(h, 1) end, P .. "selected: expected 1 argument (handle), got 2", "selected: two arguments")

-- ---------------------------------------------------------------- keys (LB/RB, Q/E): T.stepKeys on the virtual bar
do
    local vb = T._virtual.wt
    selectCalls = {}
    sel = {}
    T.stepKeys(vb, 1)
    ok(selectCalls[1] == 1 and vb.selected == "expedition" and sel[1] == "expedition:keys", "keys: E on Supplies wraps to Expedition: the game asked, onSelect 'keys'", table.concat(sel, ","))
    T.stepKeys(vb, -1)
    ok(selectCalls[2] == 4 and vb.selected == "supplies" and sel[2] == "supplies:keys", "keys: Q on Expedition wraps to Supplies")
    WT._poll(WT._recs.wt)
    ok(#sel == 2, "keys: the poll that follows runs no second onSelect (a click it is not)", #sel)
    -- a game whose Select() changes nothing: the dependent heard 'keys' (the call went through); after a few polls the selection
    -- follows the game again, with one WARN and no second onSelect
    local inert = tabs[1].Select
    tabs[1].Select = function() end
    sel = {}
    warns = {}
    T.stepKeys(vb, 1) -- Supplies + 1 = Expedition, and its tab does nothing
    ok(#sel == 1 and sel[1] == "expedition:keys", "keys: Select() went through: the dependent hears 'keys'", table.concat(sel, ","))
    for _ = 1, 12 do WT._poll(WT._recs.wt) end
    local w = 0
    for _, m in ipairs(warns) do if m:find("did not switch to 'expedition'", 1, true) then w = w + 1 end end
    ok(#sel == 1 and vb.selected == "supplies" and w == 1, "keys: a game that did not switch is followed again: no second onSelect, one WARN", tostring(vb.selected) .. " " .. #sel .. " " .. w)
    tabs[1].Select = inert
    -- a click on another tab while a step is still awaited is the player's: onSelect('crew', 'click') runs, nothing is swallowed
    tabs[1].Select = function() end
    sel = {}
    T.stepKeys(vb, 1)
    tabs[2]:Select()
    WT._poll(WT._recs.wt)
    ok(sel[1] == "expedition:keys" and sel[2] == "crew:click" and vb.selected == "crew" and WT._recs.wt.expect == nil,
        "keys: a click on another tab during the wait runs onSelect('crew', 'click') and clears the wait", table.concat(sel, ","))
    tabs[1].Select = inert
end
-- the key loop: a press counted by the native part steps the game's tab (drop rules apply)
do
    local counts = { p = 0, n = 0 }
    _G["Nucleus_TabKeysCount"] = function() return counts.p, counts.n, "true", 0, 0, 0, 0, 0, 0 end
    local vb = T._virtual.wt
    tabs[1]:Select()
    WT._poll(WT._recs.wt)
    vb.selected = "expedition"
    sel = {}
    T._gkTick() -- baseline
    counts.n = 1
    T._gkTick()
    ok(vb.selected == "crew" and sel[1] == "crew:keys", "key loop: one E press steps Expedition to Crew", table.concat(sel, ",") .. " " .. tostring(vb.selected))
    counts.p = 1
    T._gkTick()
    ok(vb.selected == "expedition" and sel[2] == "expedition:keys", "key loop: one Q press steps back", table.concat(sel, ",") .. " " .. tostring(vb.selected))
    -- keys off: nothing steps
    WT.setKeys(h, false)
    counts.n = 2
    T._gkTick()
    ok(#sel == 2, "setKeys(false): no step", table.concat(sel, ","))
    WT.setKeys(h, true)
    -- a window of core open: the presses are dropped
    vars[C.LOWER .. ".ui.screenOpenZ"] = "1"
    counts.n = 3
    T._gkTick()
    ok(#sel == 2, "key loop: a press is dropped while a window of core is open", table.concat(sel, ","))
    vars[C.LOWER .. ".ui.screenOpenZ"] = nil
    T._gkTick()
    _G["Nucleus_TabKeysCount"] = nil
end
raises(function() WT.setKeys(h, "on") end, P .. "setKeys: on must be a boolean, got 'on'", "setKeys: not a boolean")

-- ---------------------------------------------------------------- placed elements in their group boxes
do
    local function el(id, tab, w)
        local e = { id = id, kind = "text", removed = false, place = { host = HOST, container = BOX, tab = tab }, w = w, seq = #C.order + 1 }
        C.els[id], C.order[#C.order + 1] = e, e
        return e
    end
    local wA, wB, wC, wD = W("A"), W("B"), W("C"), W("D")
    el("a", "crew", wA); el("b", "supplies", wB); el("c", nil, wC); el("d", "moon", wD)
    local rec = WT._recs.wt
    local n0 = WT._S.moved
    ok(WT._arrange(rec, screen, box) == true, "arrange: the bar is found")
    ok(wA.parent == groups[2] and wB.parent == groups[4], "arrange: place.tab 'crew' and 'supplies' put the widgets in groups 2 and 4")
    ok(wC.parent == box and wD.parent == box, "arrange: no tab, and an unknown tab, stay in the container")
    ok(nameList(groups[2]) == "GameRow_2,A", "arrange: after the game's rows in the group", nameList(groups[2]))
    ok(WT._S.moved == n0 + 4, "arrange: four widgets moved", WT._S.moved - n0)
    local bad = 0
    for _, w in ipairs(warns) do if w:find("names tab 'moon'", 1, true) then bad = bad + 1 end end
    ok(bad == 1, "arrange: one WARN for the unknown tab", bad)
    WT._arrange(rec, screen, box)
    ok(WT._S.moved == n0 + 4, "arrange: again, nothing moves")
    bad = 0
    for _, w in ipairs(warns) do if w:find("names tab 'moon'", 1, true) then bad = bad + 1 end end
    ok(bad == 1, "arrange: the WARN is not repeated", bad)
    -- the manager's scan list: the four groups
    local mgr = WT._manager(rec)
    local list = mgr.stash(screen)
    ok(list and #list == 4 and list[1] == groups[1] and list[4] == groups[4], "manager stash: the four group boxes")
    -- another mod's rows (its own insert pass appended them to the container)
    vars["nucleus.ui.gametab.Waypoints.wp-row"] = "enemies"
    local wO = W("WpRow", "WBP_NucleusRow_C", { tag = "nucleus:Waypoints:wp-row" })
    box:AddChild(wO)
    WT._arrange(rec, screen, box)
    ok(wO.parent == groups[3], "arrange: another mod's row naming 'enemies' goes to group 3")
    local wO2 = W("WpRow2", "WBP_NucleusRow_C", { tag = "nucleus:Waypoints:wp-row" }) -- its owner made a new widget (a queued pass scans the container only)
    box:AddChild(wO2)
    WT._arrange(rec, screen, box)
    ok(wO2.parent == groups[3] and wO.parent == nil, "arrange: a duplicate of the same tag replaces the older one in the group", nameList(groups[3]))
    -- boxTick arranges again when the container's child count changed
    local late = W("Late", "WBP_NucleusRow_C", { tag = "nucleus:Waypoints:late" })
    vars["nucleus.ui.gametab.Waypoints.late"] = "crew"
    box:AddChild(late)
    WT._boxTick(rec, screen)
    ok(late.parent == groups[2], "boxTick: a late joiner is moved to its tab")
    -- othersTab: an element naming nothing joins it
    X._boxManagers[HOST .. "|" .. BOX] = nil
    local h2c = WT.create(base({ othersTab = "enemies", onSelect = function() end, theme = "polar-night" }))
    ok(h2c == h, "create again with the same id updates the bar (same handle)")
    WT._arrange(WT._recs.wt, screen, box)
    ok(wC.parent == groups[3] and wD.parent == groups[3], "othersTab: the elements naming no tab, or an unknown one, join Enemies")
    -- remove: everything of core's goes back into the container
    C.els.a, C.els.b, C.els.c, C.els.d = nil, nil, nil, nil
    for i = #C.order, 1, -1 do if C.order[i].id == "a" or C.order[i].id == "b" or C.order[i].id == "c" or C.order[i].id == "d" then table.remove(C.order, i) end end
    X._boxManagers[HOST .. "|" .. BOX] = WT._manager(WT._recs.wt)
    WT.create(base({ onSelect = function(id, how) sel[#sel + 1] = id .. ":" .. how end, onReset = function(hh, id) resets[#resets + 1] = { hh = hh, id = id } end, theme = "polar-night" }))
end

-- ---------------------------------------------------------------- badges on the game's tab labels
do
    local rec = WT._recs.wt
    WT._poll(rec)
    WT.setBadge(h, "crew", "3")
    ok(labels[2].text == "Crew 3", "badge: the game's label plus the badge", labels[2].text)
    WT.setBadge(h, "crew", "12")
    ok(labels[2].text == "Crew 12", "badge: changed, from the recorded original", labels[2].text)
    WT.setBadge(h, "enemies", "!")
    ok(labels[3].text == "Enemies !" and labels[1].text == "Expedition", "badge: another tab; the others untouched")
    WT.setBadge(h, "crew", nil)
    ok(labels[2].text == "Crew" and labels[3].text == "Enemies !", "badge: nil puts the original back", labels[2].text)
    WT.setBadge(h, "enemies", "")
    ok(labels[3].text == "Enemies", "badge: '' is none too")
    -- a game that wrote its label again is followed at the tick
    WT.setBadge(h, "supplies", "9")
    labels[4].text = "Provisions"
    WT._boxTick(rec, screen)
    ok(labels[4].text == "Provisions 9", "badge: the game's new label text is followed and shown with the badge", labels[4].text)
    WT.setBadge(h, "supplies", nil)
    ok(labels[4].text == "Provisions", "badge: and put back as the game wrote it", labels[4].text)
    -- a close restores; a new open draws the wanted badges again
    WT.setBadge(h, "crew", "3")
    watchFn(nil, { event = "closed" })
    ok(labels[2].text == "Crew", "badge: a closed screen puts the labels back", labels[2].text)
    buildScreen("open2")
    WT._poll(rec)
    ok(labels[2].text == "Crew 3", "badge: a new open shows the wanted badge on its new label", labels[2].text)
    -- a first poll of the new open follows the game's first tab silently
    ok(WT.selected(h) == "expedition", "new open: the selection follows the game's first tab")
    raises(function() WT.setBadge(h, "moon", "1") end, P .. "setBadge: 'moon' is not a tab of game world tab bar 'wt'", "setBadge: an unknown tab")
    raises(function() WT.setBadge(h, "crew", "123456789") end, P .. "setBadge: text is 9 bytes, 0 to 8 allowed", "setBadge: nine bytes")
    raises(function() WT.setBadge(h, "crew", 5) end, P .. "setBadge: text must be a string or nil, got 5", "setBadge: a number")
    raises(function() WT.setBadge(h) end, P .. "setBadge: expected 2 or 3 arguments", "setBadge: one argument")
    WT.setBadge(h, "crew", nil)
    ok(labels[2].text == "Crew", "badge: removed")
    WT.setBadge(h, "crew", "3")
    -- create again with the same id: the badges stay on the bar record
    WT.create(base({ onSelect = fn, theme = "polar-night" }))
    ok(T._virtual.wt.tabs[2].badge == "3" and WT._recs.wt.badges.crew == "3", "create again: the new virtual bar keeps the badges", T._virtual.wt.tabs[2].badge)
    -- the mod's unload does what remove does
    WT._unload()
    ok(labels[2].text == "Crew" and next(T._virtual) == nil and X._boxManagers[HOST .. "|" .. BOX] == nil and C.ownTheme[HOST] == nil and vars[C.hostThemeKey(HOST)] == "",
        "unload: the labels are back, the virtual bar, the box manager and the theme are gone", labels[2].text)
    -- recreate for the rest
    WT._reset()
    h = WT.create(base({ onSelect = function(id, how) sel[#sel + 1] = id .. ":" .. how end, onReset = function(hh, id) resets[#resets + 1] = { hh = hh, id = id } end, theme = "polar-night" }))
end

-- ---------------------------------------------------------------- reset: the confirm with its count
do
    local rec = WT._recs.wt
    buildScreen("open3")
    present = true
    -- the selection stored from an earlier open is not trusted: select asks the game at a new open
    selectCalls = {}
    WT.select(h, "expedition")
    ok(selectCalls[1] == 1, "select: at a new open the game is asked even for the tab the stored selection names", #selectCalls)
    WT._poll(rec)
    -- marker rows on the screen: two in Crew's group, one in Expedition's (a dot each), one without a dot
    local savedDot, savedLive = RW._dotShown, X._liveWidget
    local rows = {}
    local function row(id, group, dot)
        local w = W("Row_" .. id, "WBP_NucleusRow_C")
        groups[group]:AddChild(w)
        local r = { id = id, kind = "row", marker = true, markerOn = true, removed = false, place = { host = HOST, container = BOX }, w = w, dot = dot, seq = #C.order + 1 }
        C.order[#C.order + 1] = r
        rows[#rows + 1] = r
        return r
    end
    row("r1", 2, true); row("r2", 2, true); row("r3", 1, true); row("r4", 2, false)
    RW._dotShown = function(o) return o.dot end
    X._liveWidget = function(e) return e and e.w end
    local confirms = {}
    local savedConfirm = T._confirm
    T._confirm = function(spec) confirms[#confirms + 1] = spec end
    -- Expedition is shown: 1 custom value
    ok(WT.askReset(h) == true, "askReset: a custom value on Expedition")
    T._uiDispatch()
    ok(#confirms == 1 and confirms[1].n == 1 and confirms[1].label == "EXPEDITION" and confirms[1].tabId == "expedition", "reset: the confirm opens for the shown tab with its count (1)", #confirms)
    -- the game's Crew tab: 2
    tabs[2]:Select()
    ok(WT.askReset(h) == true, "askReset: Crew")
    T._uiDispatch()
    ok(#confirms == 2 and confirms[2].n == 2 and confirms[2].label == "CREW" and confirms[2].tabId == "crew" and confirms[2].host == HOST, "reset: Crew's count is 2 (rows in other tabs' groups aren't drawn)", confirms[2] and confirms[2].n)
    ok(confirms[2].item and confirms[2].item.ref == tabs[2], "reset: the confirm returns focus to the game's own Crew tab (its weak handle)")
    ok(#resets == 0, "reset: nothing reset before RESET TAB")
    confirms[2].onReset()
    ok(#resets == 1 and resets[1].hh == h and resets[1].id == "crew", "reset: RESET TAB runs onReset(handle, 'crew')", #resets)
    -- Enemies: nothing custom: nothing opens
    tabs[3]:Select()
    ok(WT.askReset(h) == false, "askReset: 0 custom values: false")
    T._uiDispatch()
    ok(#confirms == 2, "reset: 0 custom values: nothing opens")
    -- a window of core open: dropped
    tabs[2]:Select()
    vars[C.LOWER .. ".ui.screenOpenZ"] = "1"
    ok(WT.askReset(h) == false, "askReset: dropped while a window of core is open")
    vars[C.LOWER .. ".ui.screenOpenZ"] = nil
    -- the game's bar not drawn (its panel closed): no confirm
    local nConf = #confirms
    bar.vis = 2
    ok(WT.askReset(h) == false, "askReset: the bar is Hidden: false")
    T._uiDispatch()
    ok(#confirms == nConf, "askReset: the bar is Hidden: no confirm opened", #confirms)
    bar.vis = 4
    -- keys off: the confirm opens from the key loop only, so askReset is false
    WT.setKeys(h, false)
    ok(WT.askReset(h) == false, "askReset: keys off: false")
    T._uiDispatch()
    ok(#confirms == nConf, "askReset: keys off: no confirm opened", #confirms)
    WT.setKeys(h, true)
    ok(WT.askReset(h) == true, "askReset: keys on again: true")
    T._uiDispatch()
    ok(#confirms == nConf + 1, "askReset: keys on again: the confirm opens", #confirms)
    raises(function() WT.askReset(h, 1) end, P .. "askReset: expected 1 argument (handle), got 2", "askReset: two arguments")
    -- a bar without onReset
    local savedOn = rec.onReset
    rec.onReset = nil
    raises(function() WT.askReset(h) end, P .. "askReset: game world tab bar 'wt' has no onReset", "askReset: no onReset")
    rec.onReset = savedOn
    T._confirm, RW._dotShown, X._liveWidget = savedConfirm, savedDot, savedLive
    for _, r in ipairs(rows) do for i = #C.order, 1, -1 do if C.order[i] == r then table.remove(C.order, i) end end end
end

-- ---------------------------------------------------------------- story 40: Select() only when the bar's groups and tabs are alive
do
    local rec = WT._recs.wt
    present = true
    buildScreen("openguard")
    WT._poll(rec) -- the open's first poll: the selection follows the game
    ok(WT._barReady(bar) == true, "guard: a complete bar is ready")
    local function skipsWith(what, mutate)
        buildScreen("openguard-" .. what)
        WT._poll(rec)
        local keep = {}
        mutate(keep)
        selectCalls, warns = {}, {}
        WT.select(h, "enemies")
        local nWarn = 0
        for _, w in ipairs(warns) do if w:find("is not alive yet", 1, true) then nWarn = nWarn + 1 end end
        ok(#selectCalls == 0, "guard: " .. what .. ": the game's Select() is not called", #selectCalls)
        ok(rec.retry == "enemies", "guard: " .. what .. ": the id is kept for the next poll", tostring(rec.retry))
        WT.select(h, "enemies")
        nWarn = 0
        for _, w in ipairs(warns) do if w:find("is not alive yet", 1, true) then nWarn = nWarn + 1 end end
        ok(nWarn == 1, "guard: " .. what .. ": logged once", nWarn)
        return keep
    end
    -- a null group (element 4 of Groups, the crash), a dead group, a missing tab, a dead tab, a dead bar
    skipsWith("null group", function() bar.Groups[4] = nil end)
    skipsWith("dead group", function() groups[2].dead = true end)
    skipsWith("missing tab", function() bar.Tabs[3] = nil end)
    skipsWith("dead tab", function() tabs[3].dead = true end)
    skipsWith("dead bar", function() bar.dead = true end)
    -- the bar becomes complete: the next poll asks the game, once
    buildScreen("openguard-retry")
    WT._poll(rec)
    local g4 = bar.Groups[4]
    bar.Groups[4] = nil
    selectCalls = {}
    WT.select(h, "supplies")
    WT._poll(rec)
    ok(#selectCalls == 0, "guard: a poll while the bar is incomplete asks nothing", #selectCalls)
    bar.Groups[4] = g4
    WT._poll(rec)
    ok(selectCalls[1] == 4 and #selectCalls == 1 and rec.retry == nil and WT.selected(h) == "supplies", "guard: the next poll with a complete bar asks the game once", table.concat(selectCalls, ","))
    WT._poll(rec)
    ok(#selectCalls == 1, "guard: no second ask")
    -- a new open drops a pending retry
    buildScreen("openguard-new")
    WT._poll(rec)
    bar.Groups[1] = nil
    WT.select(h, "crew")
    ok(rec.retry == "crew", "guard: pending")
    buildScreen("openguard-new2")
    WT._poll(rec)
    ok(rec.retry == nil, "guard: a new open drops the pending retry")
end

-- ---------------------------------------------------------------- an absent bar: quiet no-ops, one WARN per open
do
    local rec = WT._recs.wt
    present = false
    buildScreen("open4")
    present = false
    warns = {}
    for _ = 1, 40 do WT._poll(rec) end
    local n = 0
    for _, w in ipairs(warns) do if w:find("has no NNWorldSettingsTabs", 1, true) then n = n + 1 end end
    ok(n == 1, "absent bar: one WARN per open", n)
    local sel0, texts0 = WT.selected(h), {}
    for i = 1, 4 do texts0[i] = labels[i].text end
    local n0, w0 = #selectCalls, #warns
    WT.select(h, "enemies")
    WT.setBadge(h, "enemies", "1")
    local same = WT.selected(h) == sel0 and #selectCalls == n0 and #warns == w0
    for i = 1, 4 do same = same and labels[i].text == texts0[i] end
    ok(same, "absent bar: select and setBadge change nothing (selected, the game's tab, the labels) and warn nothing more")
    ok(WT.askReset(h) == false, "absent bar: askReset is false")
    -- the bar appears (made after the open): found again without a new open
    present = true
    for _ = 1, 12 do WT._poll(rec) end
    ok(rec.miss == 0, "absent bar: found again by a later poll")
    ok(labels[3].text == "Enemies 1", "absent bar: the badge asked for meanwhile shows once the bar is found", labels[3].text)
    WT.setBadge(h, "enemies", nil)
    -- a layout with a fifth group: one WARN per open
    buildScreen("open5")
    bar.Groups[5] = groups[1]
    warns = {}
    WT._poll(rec)
    WT._poll(rec)
    local lw = 0
    for _, w in ipairs(warns) do if w:find("the layout changed", 1, true) then lw = lw + 1 end end
    ok(lw == 1, "layout: a bar with five groups warns once per open", lw)
end

-- ---------------------------------------------------------------- one left edge (story 15)
local edgeLabels = {}
do
    local rec = WT._recs.wt
    local function gameRow(g, ov, lab, check)
        local o = W(ov, "Overlay")
        local hb = W("HorizontalBox_" .. ov, "HorizontalBox")
        local l = W(lab, "TextBlock", { path = "Screen." .. lab })
        l.Slot = { Padding = { Left = 5, Top = 1, Right = 2, Bottom = 3 }, sets = 0 }
        function l.Slot:SetPadding(p) self.Padding = p self.sets = self.sets + 1 end
        hb:AddChild(l) o:AddChild(hb) g:AddChild(o)
        return l
    end
    local function pad(l) return l.Slot.Padding end
    local diff, crewL = gameRow(groups[1], "Overlay_28", "TextBlock_8"), gameRow(groups[2], "Overlay_9", "TextBlock_5")
    local lobby = gameRow(groups[1], "Overlay_27", "TextBlock_7")
    local supL = gameRow(groups[4], "Overlay_20", "TextBlock_21")
    local mkEl = { id = "mk", kind = "row", marker = true, removed = false }
    local mk = W("MarkedRow", "WBP_NucleusRow_C", { tag = "nucleus:Test:mk", MarkBtn = { GetVisibility = function() return 0 end } })
    local oldElOf = X._elOfTag
    X._elOfTag = function(tag) if tag == "nucleus:Test:mk" then return mkEl end return oldElOf(tag) end
    WT._edgePass(rec, bar)
    ok(pad(diff).Left == 5 and pad(crewL).Left == 5 and diff.Slot.sets == 0, "edge: no marker row, no game label written")
    groups[1]:AddChild(mk)
    WT._edgePass(rec, bar)
    ok(pad(diff).Left == 21 and pad(lobby).Left == 21 and pad(diff).Top == 1 and pad(diff).Right == 2 and pad(diff).Bottom == 3,
        "edge: a marker row in Expedition: its game labels padded by the marker column (16), the other sides kept", pad(diff).Left)
    ok(pad(crewL).Left == 5 and pad(supL).Left == 5, "edge: a group with no marker row is untouched")
    WT._edgePass(rec, bar)
    WT._edgePass(rec, bar)
    ok(pad(diff).Left == 21 and diff.Slot.sets == 1, "edge: padded once however often the group is polled", tostring(diff.Slot.sets))
    -- the audit's view: each game row's and element's tab, the check-box rows, the tab shown now
    do
        local eg = WT._edgeGroups()
        local want = WT._shownIndex(groups)
        ok(eg and eg.rows.Overlay_28.tab == "expedition" and eg.rows.Overlay_28.check == false and eg.rows.Overlay_9.tab == "crew" and eg.rows.Overlay_9.check == true
            and eg.els.mk == "expedition" and eg.shown == (want and WT.TABS[want].id or nil), "edge groups: rows by tab, check-box rows flagged, elements by tab, the shown tab", eg and eg.shown)
    end
    -- a second marker row in Crew: its game rows all start with a check box, which is left alone
    local mk2 = W("MarkedRow2", "WBP_NucleusRow_C", { tag = "nucleus:Test:mk", MarkBtn = { GetVisibility = function() return 0 end } })
    groups[2]:AddChild(mk2)
    WT._edgePass(rec, bar)
    ok(pad(crewL).Left == 5 and crewL.Slot.sets == 0, "edge: a game row that starts with a check box is never written")
    -- another mod's row (no element of ours): its drawn marker button counts, a collapsed one doesn't
    local other = gameRow(groups[3], "Overlay_12", "TextBlock_13")
    local oh = gameRow(groups[3], "Overlay_33", "TextBlock_24")
    local mk3 = W("ForeignRow", "WBP_OtherRow_C", { tag = "nucleus:Other:x", MarkBtn = { GetVisibility = function() return 1 end } })
    groups[3]:AddChild(mk3)
    WT._edgePass(rec, bar)
    ok(pad(oh).Left == 5, "edge: a foreign row whose marker button is collapsed doesn't count", pad(oh).Left)
    mk3.MarkBtn = { GetVisibility = function() return 0 end }
    WT._edgePass(rec, bar)
    ok(pad(oh).Left == 21 and pad(other).Left == 5, "edge: a foreign row whose marker button is drawn counts; the check-box row of that group stays", pad(oh).Left)
    groups[3]:RemoveChild(mk3)
    WT._edgePass(rec, bar)
    ok(pad(oh).Left == 5 and pad(oh).Top == 1, "edge: the marker row removed: the label has its recorded padding again")
    groups[2]:RemoveChild(mk2)
    -- the element drops its marker: restored
    mkEl.marker = false
    WT._edgePass(rec, bar)
    ok(pad(diff).Left == 5 and pad(lobby).Left == 5, "edge: a row that lost its marker: the group's labels are put back")
    mkEl.marker = true
    WT._edgePass(rec, bar)
    ok(pad(diff).Left == 21, "edge: padded again after a marker came back")
    -- a closed screen
    watchFn(HOST, { event = "closed" })
    ok(pad(diff).Left == 5 and pad(lobby).Left == 5, "edge: a closed screen puts the labels back")
    rec.openPath = screen.path -- (the same fake screen opens again)
    WT._edgePass(rec, bar)
    ok(pad(diff).Left == 21, "edge: (setup) padded again for the remove check")
    -- a label whose padding can't be read is left alone with one WARN, a throw in SetPadding too
    local bad = gameRow(groups[1], "Overlay_29", "TextBlock_14")
    bad.Slot = {}
    warns = {}
    WT._edgePass(rec, bar)
    WT._edgePass(rec, bar)
    local n = 0
    for _, m in ipairs(warns) do if m:find("padding can't be read", 1, true) then n = n + 1 end end
    ok(n == 1 and pad(diff).Left == 21, "edge: an unreadable label is skipped with one WARN", n)
    groups[1]:RemoveChild(groups[1].children[#groups[1].children]) -- the unreadable row leaves
    local grumpy = gameRow(groups[1], "Overlay_30", "TextBlock_9")
    function grumpy.Slot:SetPadding() error("boom") end
    warns = {}
    WT._edgePass(rec, bar)
    local n2 = 0
    for _, m in ipairs(warns) do if m:find("game labels failed: ", 1, true) then n2 = n2 + 1 end end
    ok(n2 == 1 and pad(grumpy).Left == 5, "edge: a SetPadding that throws: one WARN, nothing thrown", n2)
    edgeLabels = { diff = diff, lobby = lobby, mk = mk, mkEl = mkEl, restoreElOf = function() X._elOfTag = oldElOf end }
end

-- ---------------------------------------------------------------- remove
do
    local wX = W("X1", "WBP_NucleusText_C", { tag = "nucleus:Test:x1" })
    local e = { id = "x1", kind = "text", removed = false, place = { host = HOST, container = BOX, tab = "enemies" }, w = wX, seq = 99 }
    C.els.x1, C.order[#C.order + 1] = e, e
    WT._arrange(WT._recs.wt, screen, box)
    ok(wX.parent == groups[3], "remove (setup): a placed widget sits in its group")
    WT.setBadge(h, "crew", "5")
    WT.remove(h)
    ok(wX.parent == box, "remove: the widget is back in the container")
    ok(labels[2].text == "Crew", "remove: the label is back", labels[2].text)
    ok(edgeLabels.diff.Slot.Padding.Left == 5 and edgeLabels.lobby.Slot.Padding.Left == 5, "remove: the game labels padding is back", tostring(edgeLabels.diff.Slot.Padding.Left) .. " " .. tostring(edgeLabels.lobby.Slot.Padding.Left))
    edgeLabels.restoreElOf()
    ok(next(WT._recs) == nil and next(T._virtual) == nil and X._boxManagers[HOST .. "|" .. BOX] == nil, "remove: unregistered everywhere")
    ok(C.ownTheme[HOST] == nil and vars[C.hostThemeKey(HOST)] == "", "remove: the screen's theme is given up and cleared")
    local okAgain = pcall(WT.remove, h)
    ok(okAgain, "remove: again is quiet")
    raises(function() WT.selected(h) end, P .. "selected: game world tab bar 'wt' was removed", "selected: a removed bar")
    ok(#cancelled >= 1, "remove: the poll loop is cancelled")
    C.els.x1 = nil
end

-- ---------------------------------------------------------------- story 47: the tab faces drawn flat under a frame theme
do
    local reg = {}
    local function obj(path, t) t = t or {}; t.ok, t.path = true, path; reg[path] = t; return t end
    local function brush(draw, res) return { DrawAs = draw, ResourceObject = res or { ok = false }, TintColor = { SpecifiedColor = { R = 1, G = 1, B = 1, A = 1 } } } end
    local function cls(n) return function() return { GetFName = function() return { ToString = function() return n end } end } end end
    local nTabs = 4
    local bar = { Tabs = {}, Markers = {}, Groups = {} }
    local strip = obj("/Game/M_NN_WornStrip")
    for i = 1, nTabs do
        local lbl = obj("lbl" .. i, { ColorAndOpacity = { SpecifiedColor = { R = 0.5, G = 0.5, B = 0.5, A = 1 } }, Font = { FontObject = obj("font" .. i), Size = 20, LetterSpacing = 0, TypefaceFontName = { ToString = function() return "Bold" end } }, GetClass = cls("TextBlock"), GetChildrenCount = function() return 0 end })
        lbl.SetFont = function(self, f) self.Font = { FontObject = f.FontObject, Size = f.Size, LetterSpacing = f.LetterSpacing, TypefaceFontName = { ToString = function() return f.TypefaceFontName end } } end
        lbl.SetColorAndOpacity = function(self, c) self.ColorAndOpacity = { SpecifiedColor = { R = c.SpecifiedColor.R, G = c.SpecifiedColor.G, B = c.SpecifiedColor.B, A = c.SpecifiedColor.A } } end
        local tab = obj("tab" .. i, { WidgetStyle = { Normal = brush(1, strip), Hovered = brush(1, strip), Pressed = brush(1), Disabled = brush(1, strip) }, hov = false,
            GetClass = cls("NNWorldSettingsTab"), GetChildrenCount = function() return 1 end, GetChildAt = function() return lbl end, GetAddress = function() return 100 + i end })
        tab.IsHovered = function(self) return self.hov end
        tab.BackgroundColor = { R = 1, G = 1, B = 1, A = 1 }
        tab.bgSets = 0
        tab.SetBackgroundColor = function(self, c) self.bgSets = self.bgSets + 1; self.BackgroundColor = { R = c.R, G = c.G, B = c.B, A = c.A } end
        bar.Tabs[i] = tab
        local m = obj("mk" .. i, { ColorAndOpacity = { R = 1, G = 1, B = 1, A = 1 }, Brush = { ResourceObject = strip, ImageSize = { X = 8, Y = 8 } }, Slot = { VerticalAlignment = 0, HorizontalAlignment = 0 } })
        m.SetBrushResourceObject = function(self, r) self.Brush.ResourceObject = r or { ok = false } end
        m.SetColorAndOpacity = function(self, c) self.ColorAndOpacity = c end
        m.SetDesiredSizeOverride = function(self, v) self.Brush.ImageSize = { X = v.X, Y = v.Y } end
        m.Slot.SetVerticalAlignment = function(s, v) s.VerticalAlignment = v end
        m.Slot.SetHorizontalAlignment = function(s, v) s.HorizontalAlignment = v end
        bar.Markers[i] = m
        bar.Groups[i] = { ok = true, GetVisibility = function() return i == 2 and 0 or 1 end }
    end
    local realFound, realSet, realTheme, savedThemes = C.found, GL._setFont, C.themeNameOfHost, C.TH.themes
    C.found = function(p) return reg[p] end
    local setFonts = {}
    GL._setFont = function(tb, face) setFonts[#setFonts + 1] = face; tb.Font = { FontObject = { ok = true }, Size = 22, LetterSpacing = 0, TypefaceFontName = { ToString = function() return "Default" end } }; return true end
    local themeName = "polar-night"
    C.themeNameOfHost = function() return themeName end
    local TT = { hover = { r = 0.1, g = 0.2, b = 0.3, a = 0.6 }, pressed = { r = 0.1, g = 0.2, b = 0.3, a = 1 }, idle = { r = 0.6, g = 0.6, b = 0.6, a = 1 },
        hot = { r = 0.9, g = 0.9, b = 0.9, a = 1 }, selected = { r = 1, g = 1, b = 1, a = 1 }, underline = { r = 0.8, g = 0.1, b = 0.1, a = 1 }, underlineH = 2,
        font = { font = "SemiBold", size = 22, tracking = 0 } }
    C.TH.themes = { ["polar-night"] = { gameScreen = { frame = true, tab = TT } }, nightmare = { gameScreen = { frame = false, tab = TT } } }
    local rec = { id = "wt47", faces = {}, removed = false }
    local function near(a, b) return math.abs(a - b) < 1e-3 end
    ok(WT._inkOf(TT, true, true) == TT.selected and WT._inkOf(TT, false, true) == TT.hot and WT._inkOf(TT, false, false) == TT.idle, "story 47 inkOf: selected, then hot, then idle")
    -- release 15 polish story 18: the plate, per pointer, focus, selection and press
    ok(WT._plateOf(TT, false, false, false, false) == nil and WT._plateOf(TT, true, false, false, false) == nil, "story 18 plateOf: at rest no plate")
    ok(WT._plateOf(TT, false, true, false, false) == TT.hover and WT._plateOf(TT, true, true, true, false) == TT.hover, "story 18 plateOf: the pointer on any tab gives the hover plate")
    ok(WT._plateOf(TT, false, false, true, false) == TT.hover and WT._plateOf(TT, true, false, true, false) == nil, "story 18 plateOf: focus plates an unshown tab, never the shown one")
    ok(WT._plateOf(TT, false, true, false, true) == TT.pressed and WT._plateOf(TT, true, true, true, true) == TT.pressed and WT._plateOf(TT, false, false, true, true) == TT.pressed
        and WT._plateOf(TT, true, false, true, true) == nil and WT._plateOf(TT, false, false, false, true) == nil, "story 18 plateOf: pressed only under the pointer or on a focused unshown tab")
    -- nightmare: nothing written
    themeName = "nightmare"
    WT._keepFaces(rec, bar)
    ok(next(rec.faces) == nil and bar.Tabs[1].WidgetStyle.Normal.DrawAs == 1 and bar.Tabs[1].WidgetStyle.Normal.ResourceObject == strip and bar.Markers[1].ColorAndOpacity.G == 1
        and bar.Tabs[1].bgSets == 0, "story 47 nightmare: no tab brush, background, label or marker is written")
    -- polar-night: flat
    themeName = "polar-night"
    WT._keepFaces(rec, bar)
    local t1 = bar.Tabs[1].WidgetStyle
    -- every state of tab i a plain white Box with no image
    local function plain(i)
        for _, st in ipairs({ "Normal", "Hovered", "Pressed", "Disabled" }) do
            local br = bar.Tabs[i].WidgetStyle[st]
            local c = br.TintColor.SpecifiedColor
            if not (br.DrawAs == 1 and not (br.ResourceObject and br.ResourceObject.ok) and c.R == 1 and c.G == 1 and c.B == 1 and c.A == 1) then return false end
        end
        return true
    end
    local function bgIs(i, want)
        local c = bar.Tabs[i].BackgroundColor
        if want == nil then return c.A == 0 end
        return near(c.R, want.r) and near(c.G, want.g) and near(c.B, want.b) and near(c.A, want.a)
    end
    local function allClear(but) for i = 1, nTabs do if i ~= but and not bgIs(i, nil) then return false end end return true end
    ok(plain(1) and plain(2) and plain(3) and plain(4), "story 18 polar-night: every state of every tab a plain white Box, its image off")
    ok(allClear(), "story 18 polar-night: at rest nothing is drawn (background alpha 0)")
    ok(#loops > 0, "story 18: the frame loop starts once faces are recorded")
    local l1, l2 = reg["lbl1"], reg["lbl2"]
    ok(near(l2.ColorAndOpacity.SpecifiedColor.R, 1) and near(l1.ColorAndOpacity.SpecifiedColor.R, 0.6), "story 47 polar-night: the shown tab's label selected ink, the others idle", l1.ColorAndOpacity.SpecifiedColor.R)
    ok(#setFonts == nTabs and setFonts[1] == "SemiBold", "story 47 polar-night: the tab role's font, once per label")
    bar.Tabs[1].hov = true
    WT._keepFaces(rec, bar)
    ok(near(l1.ColorAndOpacity.SpecifiedColor.R, 0.9) and #setFonts == nTabs, "story 47 polar-night: a hovered label hot, the font not set again")
    local m1 = bar.Markers[1]
    ok(m1.Brush.ResourceObject.ok == false and near(m1.ColorAndOpacity.R, 0.8) and m1.Slot.VerticalAlignment == 3 and m1.Slot.HorizontalAlignment == 0 and m1.Brush.ImageSize.Y == 2,
        "story 47 polar-night: the marker an accent underline at the bottom edge", m1.Brush.ImageSize.Y)
    -- story 18: the game's native menu class rewrites the brushes (one faded brush copied into every state): the drawn result
    -- (tint x background) is unchanged under alpha 0, and the next pass makes the brushes plain again
    ok(bgIs(1, TT.hover) and allClear(1), "story 18 hover: the hover plate on the hovered tab only")
    for _, st in ipairs({ "Normal", "Hovered", "Pressed" }) do
        local br = bar.Tabs[2].WidgetStyle[st]
        br.DrawAs, br.ResourceObject = 1, strip
        local c = br.TintColor.SpecifiedColor
        c.R, c.G, c.B, c.A = 0.75, 0.75, 0.76, 0.9
    end
    ok(bgIs(2, nil), "story 18 game rewrite: the background, which the game never writes, still draws nothing")
    local writes = bar.Tabs[1].bgSets
    WT._keepFaces(rec, bar)
    ok(plain(2) and bgIs(2, nil) and bgIs(1, TT.hover), "story 18 game rewrite: the next pass makes the brushes plain again")
    ok(bar.Tabs[1].bgSets == writes, "story 18: an unchanged background is not written again")
    bar.Tabs[1].IsPressed = function() return true end
    WT._keepFaces(rec, bar)
    ok(bgIs(1, TT.pressed), "story 18 pressed: the pressed plate")
    bar.Tabs[1].IsPressed = nil
    bar.Tabs[1].hov = false
    -- focus: the shown tab (2) draws as at rest, an unshown one gets the hover plate; an unreadable flag counts as false
    bar.Tabs[2].HasKeyboardFocus = function() return true end
    WT._keepFaces(rec, bar)
    ok(allClear(), "story 18 focus on the shown tab: as at rest")
    bar.Tabs[2].HasKeyboardFocus = nil
    bar.Tabs[3].HasKeyboardFocus = function() return true end
    WT._keepFaces(rec, bar)
    ok(bgIs(3, TT.hover) and allClear(3), "story 18 focus on an unshown tab: the hover plate")
    bar.Tabs[3].HasKeyboardFocus = function() error("gone") end
    bar.Tabs[3].IsHovered = function() error("gone") end
    WT._keepFaces(rec, bar)
    ok(allClear(), "story 18 unreadable flags count as false")
    bar.Tabs[3].HasKeyboardFocus, bar.Tabs[3].IsHovered = nil, function(self) return self.hov end
    -- the frame loop draws a change without a poll, and stops once no face is recorded
    WT._recs.wt47 = rec
    local frame = loops[#loops]
    bar.Tabs[4].hov = true
    local realPoll, realBarOf = G._poll, X._namedOf
    local scr = { path = "frameScreen" }
    G._poll = function() return scr end
    X._namedOf = function() return bar end
    bar.ok = true
    rec.openPath, rec.miss, rec.applied, rec.badges, rec.markers, rec.dots = scr.path, 0, {}, {}, {}, {}
    local n0 = WT._S.frames
    frame()
    ok(bgIs(4, TT.hover) and WT._S.frames == n0 + 1, "story 18 frame loop: a hover is drawn in the next frame")
    bar.Tabs[4].hov = false
    frame()
    ok(bgIs(4, nil), "story 18 frame loop: and taken off in the next frame")
    G._poll, X._namedOf = realPoll, realBarOf
    WT._recs.wt47 = nil
    -- the theme goes back to the game's own: everything as it was
    themeName = "nightmare"
    local nc = #cancelled
    WT._keepFaces(rec, bar)
    ok(next(rec.faces) == nil, "story 47 switch: the records are gone")
    ok(#cancelled > nc, "story 18 switch: the frame loop is cancelled")
    for i = 1, nTabs do
        local c = bar.Tabs[i].BackgroundColor
        ok(c.R == 1 and c.G == 1 and c.B == 1 and c.A == 1, "story 18 switch: the background is back", i)
    end
    ok(t1.Normal.DrawAs == 1 and t1.Normal.ResourceObject == strip and t1.Hovered.ResourceObject == strip and near(t1.Hovered.TintColor.SpecifiedColor.A, 1) and near(t1.Hovered.TintColor.SpecifiedColor.R, 1),
        "story 47 switch: the brushes' draw type, image and tint are back")
    ok(near(l1.ColorAndOpacity.SpecifiedColor.R, 0.5) and l1.Font.FontObject == reg["font1"] and l1.Font.Size == 20, "story 47 switch: the label's colour and font are back")
    ok(m1.Brush.ResourceObject == strip and near(m1.ColorAndOpacity.G, 1) and m1.Slot.VerticalAlignment == 0 and m1.Brush.ImageSize.Y == 8, "story 47 switch: the marker is back")
    -- the shown tab moves (Crew -> Enemies): the inks swap; a focused unselected tab is hot
    themeName = "polar-night"
    WT._keepFaces(rec, bar)
    bar.Groups[2].GetVisibility = function() return 1 end
    bar.Groups[3].GetVisibility = function() return 0 end
    bar.Tabs[1].hov = false
    WT._keepFaces(rec, bar)
    ok(near(reg["lbl3"].ColorAndOpacity.SpecifiedColor.R, 1) and near(reg["lbl2"].ColorAndOpacity.SpecifiedColor.R, 0.6), "story 47 polar-night: the shown tab moved: its label is selected, the old one idle")
    bar.Tabs[4].HasKeyboardFocus = function() return true end
    WT._keepFaces(rec, bar)
    ok(near(reg["lbl4"].ColorAndOpacity.SpecifiedColor.R, 0.9), "story 47 polar-night: a keyboard-focused unselected tab is hot")
    -- the game writes a label colour and a marker colour again: the next pass draws them back
    reg["lbl1"].ColorAndOpacity = { SpecifiedColor = { R = 0.2, G = 0.2, B = 0.2, A = 1 } }
    bar.Markers[3].ColorAndOpacity = { R = 1, G = 1, B = 1, A = 1 }
    WT._keepFaces(rec, bar)
    ok(near(reg["lbl1"].ColorAndOpacity.SpecifiedColor.R, 0.6) and near(bar.Markers[3].ColorAndOpacity.R, 0.8), "story 47 polar-night: a label or marker the game redrew is drawn in the theme's look again")
    -- the screen closes: the records go and nothing is looked up or written
    local founds = 0
    local fx = C.found
    C.found = function(p) founds = founds + 1 return fx(p) end
    WT._restoreFaces(rec, true)
    ok(next(rec.faces) == nil and founds == 0 and near(reg["lbl2"].ColorAndOpacity.SpecifiedColor.R, 0.6), "story 47 closed screen: the records are dropped, no lookup, nothing written")
    C.found = fx
    -- remove with the screen open: restored like a theme switch (a fresh open: the game's own brushes again)
    for _, tb in ipairs(bar.Tabs) do tb.WidgetStyle = { Normal = brush(1, strip), Hovered = brush(1, strip), Pressed = brush(1) } end
    reg['lbl1'].ColorAndOpacity = { SpecifiedColor = { R = 0.5, G = 0.5, B = 0.5, A = 1 } }
    t1 = bar.Tabs[1].WidgetStyle
    WT._keepFaces(rec, bar)
    WT._restoreFaces(rec)
    ok(next(rec.faces) == nil and bar.Tabs[1].WidgetStyle.Normal.DrawAs == 1 and bar.Tabs[1].WidgetStyle.Normal.ResourceObject == strip and near(reg["lbl1"].ColorAndOpacity.SpecifiedColor.R, 0.5), "story 47 remove: the recorded brushes and label are back")
    C.found, GL._setFont, C.themeNameOfHost, C.TH.themes = realFound, realSet, realTheme, savedThemes
end

-- ---------------------------------------------------------------- release 15 polish story 20: focus follows the keys
do
    WT._reset()
    present = true
    local focused = nil
    local BUTTON, CHECK = "/Script/UMG.Button", "/Script/UMG.CheckBox"
    local savedIsA = C.isA
    C.isA = function(o, path) return o.isa == path end
    local function within(w)
        local p = focused and focused.parent
        while p do
            if p == w then return true end
            p = p.parent
        end
        return false
    end
    local function focusable(w)
        function w:HasKeyboardFocus() return focused == self end
        function w:HasFocusedDescendants() return within(self) end
        function w:SetKeyboardFocus() if not self.deaf then focused = self end end
        return w
    end
    local function ctl(name, isa, extra)
        local w = focusable(W(name, "Button", extra))
        w.isa = isa or BUTTON
        return w
    end
    local function open(path)
        focused = nil
        buildScreen(path)
        for i = 1, 4 do focusable(tabs[i]); focusable(groups[i]) end
    end
    open("f1")
    local heard = {}
    local hf = WT.create(base({ onSelect = function(id, how) heard[#heard + 1] = id .. ":" .. how end, theme = "polar-night" }))
    local rec, vb = WT._recs.wt, T._virtual.wt
    local tick = vb.gameTabs.onTick
    WT._poll(rec)

    -- F1: a focused tab: the shown tab's button at once, wrap included
    focused = tabs[1]
    T.stepKeys(vb, 1)
    ok(focused == tabs[2], "focus F1: E from a focused tab focuses the shown tab's button at once", focused and focused.name)
    tick()
    T.stepKeys(vb, -1); tick()
    T.stepKeys(vb, -1)
    ok(focused == tabs[4], "focus F1: Q wraps and focuses the last tab's button", focused and focused.name)
    tick()
    focused = tabs[2] -- an unshown tab holds focus
    T.stepKeys(vb, 1)
    ok(focused == tabs[1], "focus F1: from an unshown tab's button too", focused and focused.name)
    tick()

    -- F2: a focused row: the new group's first drawn, enabled control, on the next key tick
    local function fill(g)
        local row = focusable(W("Row", "Overlay")); g:AddChild(row)
        local dot = ctl("MarkBtn"); row:AddChild(dot)
        local collapsed = focusable(W("MultipleSelectBox", "MultipleSelectBox_C", { vis = 1 })); row:AddChild(collapsed)
        collapsed:AddChild(ctl("Arrow"))
        local off = ctl("Off", BUTTON, { GetIsEnabled = function() return false end }); row:AddChild(off)
        local noFocus = ctl("NoFocus", BUTTON, { IsFocusable = false }); row:AddChild(noFocus)
        -- a user widget: its control sits in its own tree
        local inner = ctl("Btn")
        local tree = focusable(W("SizeBox", "SizeBox"))
        tree:AddChild(inner)
        local user = focusable(W("Dropdown", "WBP_NucleusDropdown_C", { WidgetTree = { RootWidget = tree } }))
        user.GetChildrenCount = false
        tree.parent = user
        row:AddChild(user)
        row:AddChild(ctl("Second", CHECK))
        return inner
    end
    local old = ctl("OldRow"); groups[1]:AddChild(old)
    local first = fill(groups[2])
    groups[2].vis, groups[3].vis = 4, 4 -- the search reads visibility: as when shown
    ok(WT._firstControl(groups[2]) == first, "focus search: MarkBtn, a collapsed picker, a disabled and a non-focusable button are passed over", WT._firstControl(groups[2]) and WT._firstControl(groups[2]).name)
    ok(WT._firstControl(groups[3]) == nil, "focus search: a group with no control")
    groups[2].vis, groups[3].vis = 1, 1
    local scrolled = {}
    local scroll = W("ScrollBox_54", "ScrollBox")
    function scroll:ScrollWidgetIntoView(w) scrolled[#scrolled + 1] = w end
    box.parent = scroll
    focused = old
    T.stepKeys(vb, 1)
    ok(focused == old and rec.focusMove ~= nil, "focus F2: from a row nothing moves in the press's own tick")
    tick()
    ok(focused == first and rec.focusMove == nil, "focus F2: the next key tick focuses the new group's first setting", focused and focused.name)
    ok(scrolled[1] == first, "focus F2: and scrolls it into view")
    box.parent = root
    -- F2: none found: the shown tab's button after 5 ticks
    T.stepKeys(vb, 1) -- Crew -> Enemies, no control there
    for _ = 1, 4 do tick() end
    ok(focused == first and rec.focusMove ~= nil, "focus F2: an empty group is tried for 4 ticks")
    tick()
    ok(focused == tabs[3] and rec.focusMove == nil, "focus F2: then the shown tab's button takes focus", focused and focused.name)
    -- a control that takes no focus ends the same way
    T.stepKeys(vb, -1); tick() -- back to Crew (from the tab)
    local deaf = ctl("Deaf", BUTTON, { deaf = true }); groups[3]:AddChild(deaf)
    focused = first
    T.stepKeys(vb, 1)
    for _ = 1, 5 do tick() end
    ok(focused == tabs[3], "focus F2: a setting that takes no focus: the tab button", focused and focused.name)
    groups[3]:RemoveChild(deaf)

    -- F3: focus elsewhere, or none
    local confirm = ctl("Create_3"); box:AddChild(confirm)
    focused = confirm
    T.stepKeys(vb, 1); tick()
    ok(focused == confirm and rec.focusMove == nil, "focus F3: focus outside the tabs and groups stays", focused and focused.name)
    focused = nil
    T.stepKeys(vb, 1); tick()
    ok(focused == nil, "focus F3: no focus stays none")
    -- the player moves focus out before the row move applies
    open("f3")
    WT._poll(rec)
    old = ctl("OldRow"); groups[1]:AddChild(old)
    first = fill(groups[2])
    focused = old
    T.stepKeys(vb, 1)
    focused = confirm
    tick()
    ok(focused == confirm and rec.focusMove == nil, "focus: a move pending while focus left the groups is dropped")

    -- F4: two presses before the move applies
    open("f4")
    WT._poll(rec)
    old = ctl("OldRow"); groups[1]:AddChild(old)
    fill(groups[2])
    local third = ctl("Third"); groups[3]:AddChild(third)
    focused = old
    T.stepKeys(vb, 1)
    T.stepKeys(vb, 1)
    tick()
    ok(focused == third, "focus F4: two presses at once end in the last shown group", focused and focused.name)

    -- F5: Select() skipped (the bar not ready) or failed: focus untouched
    open("f5")
    WT._poll(rec)
    focused = tabs[1]
    local g4 = bar.Groups[4]
    bar.Groups[4] = nil
    T.stepKeys(vb, 1); tick()
    ok(focused == tabs[1] and rec.focusMove == nil, "focus F5: a skipped Select() leaves focus")
    bar.Groups[4] = g4
    for _ = 1, 12 do WT._poll(rec) end
    ok(focused == tabs[1], "focus F5: the retry moves no focus either")
    local real = tabs[3].Select
    tabs[3].Select = function() error("no") end
    focused = tabs[2]
    T.stepKeys(vb, 1); tick()
    ok(focused == tabs[2], "focus F5: a failed Select() leaves focus")
    tabs[3].Select = real

    -- only the keys move focus
    open("f7")
    WT._poll(rec)
    focused = tabs[1]
    WT.select(hf, "crew"); tick()
    ok(focused == tabs[1], "focus: select() moves no focus")

    -- F6: the screen goes before the move applies
    open("f6")
    WT._poll(rec)
    old = ctl("OldRow"); groups[1]:AddChild(old)
    focused = old
    T.stepKeys(vb, 1)
    ok(rec.focusMove ~= nil, "focus F6: (setup) pending")
    open("f6b")
    fill(groups[2])
    tick()
    ok(focused == nil and rec.focusMove == nil, "focus F6: a new open drops the pending move", focused and focused.name)
    old = ctl("OldRow"); groups[1]:AddChild(old)
    focused = old
    T.stepKeys(vb, 1)
    watchFn(nil, { event = "closed" })
    ok(rec.focusMove == nil, "focus F6: a closed screen drops it")
    WT._unload()
    C.isA = savedIsA
end

print(string.format("worldtabs_test: %d passed, %d failed", pass, failN))
if failN > 0 then os.exit(1) end
