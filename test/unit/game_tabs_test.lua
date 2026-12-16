-- Unit tests for core story 60's game-screen tab bar (ui/game/tabs.lua), no engine: the groups' validation (every rule
-- and its text), the plan of what the box holds for a tab (grouping, list order, the fallback tab with the unknown game
-- children and the loose elements, entries not on the screen skipped), the wrap of LB/RB over four tabs, create's
-- validation with the nucleus.ui.game.tabs.create prefix (nine tabs, duplicate ids, an unknown group entry, a container
-- that isn't a VerticalBox) and the renamed core 55 errors. The live paths (the box moves, the stash, the keys) are the
-- VM's: Custom Game Settings' screen scenario (TABOPEN, TABKEY, TABWRAP, ...).
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/game_tabs_test.lua  (here: MiKTeX's texlua)
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.38.0", floor = "0.1.0" } end
table.insert(package.searchers, 2, function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local f = io.open(path, "r")
    if not f then return "\n\tno file " .. path end
    f:close()
    return assert(loadfile(path)), path
end)
-- the UE4SS globals the modules touch while loading
function NotifyOnNewObject() end
function RegisterHook() return 1, 1 end
function RegisterLoadMapPostHook() end
local TEMPLATE = {} -- path -> class name (the screen class's widget tree template)
local function fakeObj(cls)
    return { ok = true, GetClass = function() return { GetFName = function() return { ToString = function() return cls end } end } end }
end
function StaticFindObject(path)
    if TEMPLATE[path] then return fakeObj(TEMPLATE[path]) end
    if path == "/Game/Graphics/MainMenu/CreateServer.CreateServer_C" and TEMPLATE.loaded then return fakeObj("WidgetBlueprintGeneratedClass") end
    return { ok = false }
end
function FindAllOf() return {} end
function LoopInGameThreadWithDelay() return 1 end
function FName(s) return s end
ModRef = { GetSharedVariable = function() return nil end, SetSharedVariable = function() end }

local C = require("nucleus.ui.common")
local T = require("nucleus.ui.tabs")
local GT = require("nucleus.ui.game.tabs")
C.valid = function(o) return type(o) == "table" and o.ok == true end
C.alive = function(o) return C.valid(o) and not o.dead end -- story 30: liveness (KismetSystemLibrary:IsValid in game)
C.bound, C.mod, C.modTag = true, "Test", "Test"
C.log = { warn = function() end, info = function() end, debug = function() end }

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function raises(f, text, name)
    local r, e = pcall(f)
    ok(not r and tostring(e):find(text, 1, true) ~= nil, name, r and "no error" or e)
end

local HOST, BOX = "createServer", "VerticalBox_202"
local P = "nucleus.ui.game.tabs.create"
local TABS = T._validTabs({ { id = "match", label = "MATCH" }, { id = "enemies", label = "ENEMIES" }, { id = "survival", label = "SURVIVAL" }, { id = "world", label = "WORLD" } }, P)

-- An element of this mod placed in the box (a fake: the registry's handle -> element).
local function elem(id, container, host)
    local h = {}
    local el = { id = id, seq = #C.order + 1, place = { host = host or HOST, container = container or BOX } }
    C.handleOf[h] = el
    return h, el
end
local hKnob, elKnob = elem("r-knob")
local hOther, elOther = elem("r-other")
local hElse = elem("r-else", "VerticalBox_1")

-- ---------------------------------------------------------------- groups
local g = GT._validGroups({ match = { "Overlay_28", "Overlay_29" }, enemies = { "Overlay_738", hOther, hKnob }, none = { "Overlay_10" } }, TABS, HOST, BOX, P)
ok(#g.match == 2 and g.match[1].name == "Overlay_28" and g.enemies[2].el == elOther and g.enemies[3].el == elKnob, "groups: names and element handles, in order")
ok(type(g.survival) == "table" and #g.survival == 0 and #g.world == 0 and #g.none == 1, "groups: a tab without a group is empty; none kept")
raises(function() GT._validGroups(5, TABS, HOST, BOX, P) end, P .. ": groups must be a table", "groups: not a table")
raises(function() GT._validGroups({ extra = {} }, TABS, HOST, BOX, P) end, P .. ": groups has an unknown key 'extra' (valid: match, enemies, survival, world, none)", "groups: an unknown key")
raises(function() GT._validGroups({ match = "Overlay_28" }, TABS, HOST, BOX, P) end, P .. ": groups.match must be a list of entries", "groups: a string list")
raises(function() GT._validGroups({ match = hKnob }, TABS, HOST, BOX, P) end, P .. ": groups.match must be a list of entries, got an element handle", "groups: a bare handle")
raises(function() GT._validGroups({ match = { [1] = "A", [3] = "B" } }, TABS, HOST, BOX, P) end, P .. ": groups.match must be a sequence (keys 1 to 2 without gaps), groups.match[2] is missing", "groups: a gap")
raises(function() GT._validGroups({ match = { 5 } }, TABS, HOST, BOX, P) end, P .. ": groups.match[1] must be a game widget's name or an element handle, got 5", "groups: a number entry")
raises(function() GT._validGroups({ match = { "bad name" } }, TABS, HOST, BOX, P) end, P .. ": groups.match[1] must be a game widget's name", "groups: a bad name")
raises(function() GT._validGroups({ match = { {} } }, TABS, HOST, BOX, P) end, P .. ": groups.match[1] is neither a game widget's name nor an element handle of this mod", "groups: an unknown group entry (a forged table)")
raises(function() GT._validGroups({ match = { hElse } }, TABS, HOST, BOX, P) end, P .. ": groups.match[1]: element 'r-else' is not placed in createServer's 'VerticalBox_202'", "groups: an element of another container")
raises(function() GT._validGroups({ match = { "Overlay_28" }, world = { "Overlay_28" } }, TABS, HOST, BOX, P) end, "'Overlay_28' is listed twice", "groups: a name twice")
raises(function() GT._validGroups({ match = { hKnob }, enemies = { hKnob } }, TABS, HOST, BOX, P) end, "element 'r-knob' is listed twice", "groups: an element twice")
raises(function() GT._validGroups({ none = { hKnob } }, TABS, HOST, BOX, P) end, P .. ": groups.none[1]: groups.none takes game widget names only", "groups: an element in none")
local many = {}
for i = 1, 65 do many[i] = "W" .. i end
raises(function() GT._validGroups({ match = many }, TABS, HOST, BOX, P) end, P .. ": groups.match has 65 entries, at most 64", "groups: 65 entries")

-- ---------------------------------------------------------------- the plan
local rec = { groups = g, fallback = "match" }
local names = { "Overlay_10", "Overlay_28", "Overlay_99", "Overlay_738", "Overlay_29" }
local hLoose, elLoose = elem("r-loose")
local want, unknown, loose = GT._plan(rec, names, { elKnob, elOther, elLoose }, "match")
ok(table.concat(want, ",") == "bar,g:Overlay_28,g:Overlay_29,g:Overlay_99,e:r-loose", "plan MATCH: the bar, the group in list order, then the unknown child and the loose element (fallback)", table.concat(want, ","))
ok(#unknown == 1 and unknown[1] == "Overlay_99" and #loose == 1 and loose[1] == elLoose, "plan: one unknown game child (Overlay_99), one loose element")
want = GT._plan(rec, names, { elKnob, elOther, elLoose }, "enemies")
ok(table.concat(want, ",") == "bar,g:Overlay_738,e:r-other,e:r-knob", "plan ENEMIES: names and elements in list order, nothing else (Overlay_10 in none)", table.concat(want, ","))
want = GT._plan(rec, { "Overlay_28" }, {}, "enemies")
ok(table.concat(want, ",") == "bar", "plan: entries not on the screen are skipped", table.concat(want, ","))
want = GT._plan(rec, names, { elKnob, elOther }, "world")
ok(table.concat(want, ",") == "bar", "plan WORLD: an empty group holds the bar only")
want = GT._plan({ groups = g, fallback = "world" }, names, { elKnob, elOther }, "world")
ok(table.concat(want, ",") == "bar,g:Overlay_99", "plan: the fallback tab takes the unknown child at its end", table.concat(want, ","))
-- the unknown child's WARN: one per name per Lua state, naming the child and the fallback tab
do
    local warns = {}
    local was = C.log.warn
    C.log.warn = function(fmt, ...) warns[#warns + 1] = string.format(fmt, ...) end
    local wr = { id = "tabs", host = HOST, container = BOX, fallback = "match" }
    GT._warnUnknown(wr, { "Overlay_99" })
    GT._warnUnknown(wr, { "Overlay_99" })
    C.log.warn = was
    ok(#warns == 1 and warns[1] == "game tabs 'tabs': createServer's 'VerticalBox_202' has a child 'Overlay_99' in no group; it shows at the end of tab 'match'",
        "warnUnknown: one WARN naming the child and the fallback tab, not repeated", warns[1])
end
-- the entries a tab shows (the fallback's extras from the last arrange)
local r2 = { groups = g, fallback = "match", extraNames = { "Overlay_99" }, extraEls = { elLoose } }
ok(#GT._entriesOf(r2, "match") == 4 and #GT._entriesOf(r2, "enemies") == 3, "entriesOf: the fallback tab's extras")

-- ---------------------------------------------------------------- wrap (LB/RB over the four tabs: T._step)
ok(T._step(TABS, "world", 1) == "match" and T._step(TABS, "match", -1) == "world", "wrap: E on WORLD is MATCH, Q on MATCH is WORLD")
ok(T._step(TABS, "match", 1) == "enemies" and T._step(TABS, "enemies", 1) == "survival" and T._step(TABS, "survival", -1) == "enemies", "step: E, E, Q from MATCH: ENEMIES, SURVIVAL, ENEMIES")

-- ---------------------------------------------------------------- the panel shown again (CONFIGURE after CONFIRM)
do
    local r = {}
    ok(GT._drawnStep(r, false) == false, "drawn: the first state (not drawn) is no reopen")
    ok(GT._drawnStep(r, true) == true, "drawn: not drawn -> drawn is a reopen")
    ok(GT._drawnStep(r, true) == false, "drawn: still drawn is no reopen")
    ok(GT._drawnStep(r, false) == false and GT._drawnStep(r, true) == true, "drawn: closed and shown again: a reopen again")
    ok(GT._drawnStep({}, true) == false, "drawn: drawn at the first look (nothing known before) is no reopen")
end

-- ---------------------------------------------------------------- create's validation (raises before anything is made)
local fn = function() end
local function create(o) return function() return GT.create(o) end end
local base = function(o)
    local t = { id = "gt", host = HOST, container = BOX, tabs = { { id = "match", label = "MATCH" }, { id = "world", label = "WORLD" } },
        groups = { match = { "Overlay_28" } }, selected = "match", onSelect = fn }
    for k, v in pairs(o or {}) do t[k] = v end
    return t
end
raises(create(5), P .. ": expected a table", "create(5)")
raises(create(base({ bogus = 1 })), P .. ": unknown key 'bogus' (valid: container, fallback, groups, host, id, keys, onReset, onSelect, othersTab, selected, tabs, theme)", "create: an unknown key")
raises(create(base({ host = "menu" })), P .. ": host must be a game screen (createServer, pauseMenu), got 'menu'", "create: a host that isn't a game screen")
raises(create(base({ host = "pauseMenu" })), P .. ": the pauseMenu screen has no tab bar (its keys stay the game's; use a window over it for key-driven UI; screens with a tab bar: createServer)", "create: the pause menu has no tab bar (core story 62)")
raises(create(base({ container = "bad name" })), P .. ": container must be a game widget's name", "create: a bad container name")
local nine = {}
for i = 1, 9 do nine[i] = { id = "k" .. i, label = "K" } end
raises(create(base({ tabs = nine, selected = "k1", groups = {} })), P .. ": tabs has 9 entries, 1 to 8 allowed", "create: 9 tabs")
raises(create(base({ tabs = { { id = "a", label = "A" }, { id = "a", label = "B" } }, selected = "a", groups = {} })), P .. ": tabs[2].id 'a' is used twice", "create: duplicate ids")
raises(create(base({ groups = { match = { {} } } })), P .. ": groups.match[1] is neither a game widget's name nor an element handle", "create: an unknown group entry")
raises(create(base({ groups = { other = {} } })), P .. ": groups has an unknown key 'other'", "create: a group for no tab")
raises(create(base({ fallback = "nope" })), P .. ": fallback must be one of the tab ids, got 'nope'", "create: a fallback that isn't a tab")
raises(create(base({ selected = "nope" })), P .. ": selected 'nope' is not one of the tabs", "create: selected unknown")
raises(create(base({ onSelect = 5 })), P .. ": onSelect must be a function, got 5", "create: onSelect not a function")
raises(create(base({ keys = "yes" })), P .. ": keys must be a boolean or nil, got 'yes'", "create: keys not a boolean")
raises(create(base({ onReset = 5 })), P .. ": onReset must be a function or nil, got 5", "create: onReset not a function (CGS story 23)")
raises(create(base({ onReset = true })), P .. ": onReset must be a function or nil, got boolean", "create: onReset true (CGS story 23)")
-- UI design system story 5: theme
raises(create(base({ theme = "bogus" })), P .. ": theme must be one of nightmare, polar-night or nil, got 'bogus'", "create: theme not a known name")
raises(create(base({ theme = 5 })), P .. ": theme must be one of nightmare, polar-night or nil, got 5", "create: theme a number")
raises(create(base({ theme = true })), P .. ": theme must be one of nightmare, polar-night or nil, got boolean", "create: theme a boolean")
do
    local prev = ModRef.GetSharedVariable
    ModRef.GetSharedVariable = function(_, k) if k == C.hostThemeKey(HOST) then return "nightmare OtherMod" end return nil end
    raises(create(base({ theme = "polar-night" })), P .. ": createServer's theme is already 'nightmare', named by OtherMod", "create: another mod owns the screen with another theme")
    ModRef.GetSharedVariable = prev
end
-- a container of another class (the screen class loaded: its widget tree template answers)
TEMPLATE.loaded = true
TEMPLATE["/Game/Graphics/MainMenu/CreateServer.CreateServer_C:WidgetTree.ScrollBox_54"] = "ScrollBox"
raises(create(base({ container = "ScrollBox_54", groups = {} })), P .. ": container 'ScrollBox_54' is a ScrollBox, not a VerticalBox", "create: a non-VerticalBox container")
raises(create(base({ container = "Nowhere_1", groups = {} })), P .. ": container 'Nowhere_1' is not a widget of the createServer screen", "create: a container the screen doesn't have")
ok(GT._templateClass(HOST, "ScrollBox_54") == "ScrollBox", "templateClass: the template's class")
TEMPLATE.loaded = false
ok(GT._templateClass(HOST, "ScrollBox_54") == nil, "templateClass: nil while the screen class isn't loaded (checked at the open)")
ok(next(GT._recs) == nil, "create: nothing registered after the refused creates")

-- ---------------------------------------------------------------- the renamed core 55 errors
ok(GT._rename("nucleus.ui.tabs.create: tabs has 9 entries", "create") == "nucleus.ui.game.tabs.create: tabs has 9 entries", "rename: the tabs.create prefix")
ok(GT._rename("x nucleus.ui.tabs.setBadge: bad", "setBadge") == "x nucleus.ui.game.tabs.setBadge: bad", "rename: setBadge, text before kept")
ok(GT._rename("other", "create") == "other", "rename: other errors unchanged")

-- ---------------------------------------------------------------- the handle functions refuse forged handles
raises(function() GT.select({}, "a") end, "nucleus.ui.game.tabs.select: not a game tab bar handle", "select({})")
raises(function() GT.selected(nil) end, "nucleus.ui.game.tabs.selected: expected a game tab bar handle, got nil", "selected(nil)")
raises(function() GT.setBadge({}, "a") end, "nucleus.ui.game.tabs.setBadge: not a game tab bar handle", "setBadge({})")
raises(function() GT.setKeys({}, true) end, "nucleus.ui.game.tabs.setKeys: not a game tab bar handle", "setKeys({})")
raises(function() GT.remove({}) end, "nucleus.ui.game.tabs.remove: not a game tab bar handle", "remove({})")
raises(function() GT.remove({}, 1) end, "nucleus.ui.game.tabs.remove: expected 1 argument (handle), got 2", "remove({}, 1)")
-- select refuses a disabled tab (as core 55's tabs.select does), before anything moves
do
    local h = {}
    GT.handleOf[h] = { id = "gtd", tabs = { { id = "match", label = "MATCH" }, { id = "world", label = "WORLD", disabled = true } } }
    raises(function() GT.select(h, "world") end, "nucleus.ui.game.tabs.select: tab 'world' is disabled", "select: a disabled tab")
    GT.handleOf[h] = nil
end


-- CGS story 23: onReset reaches the dependent with the game tab bar's handle and the tab id (the core 55 bar's onReset
-- is a wrapper; no onReset: none handed over); a removed bar or one recreated without onReset calls nothing.
do
    local got = {}
    local rec = { id = "gtr", handle = { id = "gtr" } }
    ok(GT._onResetOf(rec) == nil, "onReset: none given, none handed to the core 55 bar")
    rec.onReset = function(h, tab) got[#got + 1] = { h = h, tab = tab } end
    local wrap = GT._onResetOf(rec)
    ok(type(wrap) == "function", "onReset: a wrapper handed to the core 55 bar")
    wrap({ id = "the core 55 bar's handle" }, "enemies")
    ok(#got == 1 and got[1].h == rec.handle and got[1].tab == "enemies", "onReset: the dependent gets the game tab bar's handle and the tab id")
    rec.onReset = function(h, tab) got[#got + 1] = { h = h, tab = tab, second = true } end
    wrap({}, "survival")
    ok(#got == 2 and got[2].second and got[2].tab == "survival", "onReset: a create again with another onReset: the new one runs")
    local okT, err = pcall(function() rec.onReset = function() error("dependent boom", 0) end wrap({}, "enemies") end)
    ok(not okT and tostring(err) == "dependent boom", "onReset: a throw goes to tabs.lua's C.callDependent (its one WARN)")
    rec.onReset = function(h, tab) got[#got + 1] = { h = h, tab = tab } end
    rec.removed = true
    wrap({}, "enemies")
    ok(#got == 2, "onReset: a removed bar calls nothing")
end

-- CGS story 23: GT.create hands onReset to the core 55 bar (tabs.create, captured here): the bar's onReset runs the
-- dependent's with the game tab bar's handle and the tab id; a create again with the same id and no onReset hands none,
-- and the old wrapper then runs nothing.
do
    local createOrig = T.create
    local seen, barEl = {}, { id = "gto", kind = "tabs" }
    local barH = {}
    T.create = function(o) seen[#seen + 1] = o C.handleOf[barH] = barEl return barH end
    local calls = {}
    local o = { id = "gto", host = HOST, container = "VB_9", tabs = { { id = "match", label = "MATCH" }, { id = "enemies", label = "ENEMIES" } },
        groups = {}, selected = "match", onSelect = fn, onReset = function(h, tab) calls[#calls + 1] = { h = h, tab = tab } end }
    local okC, h = pcall(GT.create, o)
    ok(okC and #seen == 1 and type(seen[1].onReset) == "function", "create{ onReset }: the core 55 bar gets an onReset", okC and #seen or h)
    if okC and seen[1] and seen[1].onReset then
        seen[1].onReset(barH, "enemies")
        ok(#calls == 1 and calls[1].h == h and calls[1].tab == "enemies", "the bar's onReset runs the dependent's with the game handle and the tab id")
        local oldWrap = seen[1].onReset
        o.onReset = nil
        local okC2, h2 = pcall(GT.create, o)
        ok(okC2 and h2 == h and #seen == 2 and seen[2].onReset == nil, "create again without onReset: the bar gets none", okC2 and #seen or h2)
        oldWrap(barH, "enemies")
        ok(#calls == 1, "create again without onReset: the old wrapper runs nothing")
        pcall(GT.remove, h)
    end
    T.create = createOrig
    C.handleOf[barH] = nil
    GT._reset()
end

-- CGS story 22: Up and Down Stop on the container's ancestor just below the root widget (the CONFIGURE panel)
do
    local n = 0
    local function FW(name, parent)
        n = n + 1
        local w = { ok = true, name = name, parent = parent, nav = {}, addr = n }
        function w:GetParent() return self.parent end
        function w:GetAddress() return self.addr end
        function w:SetNavigationRuleBase(d, r) self.nav[d] = r end
        return w
    end
    local root = FW("CanvasPanel_21")
    local panel = FW("Overlay_0", root)
    local sb = FW("ScrollBox_54", panel)
    local vb = FW("VerticalBox_202", sb)
    local scr = { WidgetTree = { RootWidget = root } }
    local got = GT._panelRules(scr, vb)
    ok(got == panel and panel.nav[2] == 3 and panel.nav[3] == 3, "panel rules: Up and Down Stop on Overlay_0")
    ok(next(vb.nav) == nil and next(sb.nav) == nil and next(root.nav) == nil and panel.nav[0] == nil and panel.nav[1] == nil,
        "panel rules: nothing else set (no Left / Right, no other widget)")
    ok(GT._panelRules(scr, FW("Loose")) == nil, "panel rules: a box not under the root: nothing set")
    ok(GT._panelRules({}, vb) == nil, "panel rules: no widget tree: nothing set")
end

-- ---------------------------------------------------------------- UI design system story 3 (core 61): named tabs
-- Other mods' rows (their core widgets in the box or the stash) join the tab they name, else othersTab; an unknown name
-- joins othersTab too and is reported once per (mod, id).
do
    raises(create(base({ othersTab = "moon" })), P .. ": othersTab must name one of its tabs, got 'moon'", "othersTab: not one of the tabs")
    raises(create(base({ othersTab = 5 })), P .. ": othersTab must name one of its tabs, got 5", "othersTab: a number")
    local r3 = { groups = g, fallback = "match", othersTab = "match", tabs = TABS }
    local others = { { key = "o:1", tab = "world", mod = "Waypoints", id = "wp-row" }, { key = "o:2", tab = nil, mod = "Other", id = "x" },
        { key = "o:3", tab = "moon", mod = "Moon", id = "m" } }
    local function has(list, k) for _, v in ipairs(list) do if v == k then return true end end return false end
    local wantW, _, _, bad = GT._plan(r3, { "Overlay_28" }, {}, "world", others)
    ok(has(wantW, "o:1") and not has(wantW, "o:2") and not has(wantW, "o:3"), "named tab: WORLD shows the row that names it, only", table.concat(wantW, ","))
    local wantM = GT._plan(r3, { "Overlay_28" }, {}, "match", others)
    ok(not has(wantM, "o:1") and has(wantM, "o:2") and has(wantM, "o:3") and wantM[#wantM] == "o:3", "othersTab: MATCH shows the unnamed and the unknown, at its end", table.concat(wantM, ","))
    local wantE = GT._plan(r3, { "Overlay_28" }, {}, "enemies", others)
    ok(not has(wantE, "o:1") and not has(wantE, "o:2") and not has(wantE, "o:3"), "named tab: ENEMIES shows none of them (no longer at the end of every tab)")
    ok(#bad == 1 and bad[1].id == "m", "unknown tab: reported (moon)")
    local r4 = { groups = g, fallback = "match", othersTab = "world", tabs = TABS }
    local wantW4 = GT._plan(r4, {}, {}, "world", others)
    ok(has(wantW4, "o:2") and has(wantW4, "o:3") and has(wantW4, "o:1"), "othersTab = world: the unnamed and the unknown join WORLD")
    -- the tab a tag names, from the placing mod's shared variable (bounded; malformed names none)
    local vars = { ["nucleus.ui.gametab.Waypoints.wp-row"] = "world", ["nucleus.ui.gametab.Bad.x"] = "../../x", ["nucleus.ui.gametab.Long.x"] = string.rep("w", 33) }
    local oldGet = ModRef.GetSharedVariable
    ModRef.GetSharedVariable = function(_, k) return vars[k] end
    local m, i, t = GT._otherTab("nucleus:Waypoints:wp-row")
    ok(m == "Waypoints" and i == "wp-row" and t == "world", "otherTab: the tag's mod and id, the tab its mod published")
    m, i, t = GT._otherTab("nucleus:Bad:x")
    ok(m == "Bad" and t == nil, "otherTab: a malformed tab value names none")
    ok(select(3, GT._otherTab("nucleus:Long:x")) == nil, "otherTab: a 33-byte value names none")
    ok(GT._otherTab("other:Waypoints:wp") == nil and GT._otherTab(("polar-night:" .. string.rep("a", 300))) == nil and GT._otherTab(5) == nil,
        "otherTab: another prefix, an overlong tag, a non-string: nothing")
    ok(select(3, GT._otherTab("nucleus:None:y")) == nil, "otherTab: no variable published: no tab")
    ModRef.GetSharedVariable = oldGet
    -- one WARN per (mod, id)
    local warns = 0
    local oldLog = C.log
    C.log = { warn = function() warns = warns + 1 end, info = function() end, debug = function() end }
    GT._warnBadTabs({ id = "gt", othersTab = "match" }, bad)
    GT._warnBadTabs({ id = "gt", othersTab = "match" }, bad)
    ok(warns == 1, "unknown tab: one WARN per (mod, id)", warns)
    C.log = oldLog
end

-- UI design system story 3 (core 61) on a fake box: arrange puts another mod's row naming "world" on WORLD only (the
-- stash otherwise), the ScrollBox's bar on overflow only, boxTick moves a late joiner, focusScroll scrolls once per focus
-- change, remove (restoreBox) brings the other mod's row back into the box.
do
    local X = require("nucleus.ui.text")
    local G = require("nucleus.ui.game")
    local saved = { X._liveWidget, X._coreTagOf, X._elOfTag, X._saveSlot, X._restoreSlot, X._pickersOf, X._restorePickers, X._afterInsert,
        X._gameBox, G._canvasOf, G._poll, C.ref, C.deref, C.free, ModRef.GetSharedVariable, StaticConstructObject }
    local addr = 0x5000
    local function W(name, cls, tag)
        addr = addr + 16
        local w = { ok = true, name = name, cls = cls or "Overlay", children = {}, addr = addr, tag = tag }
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
            c.Slot = { SetPadding = function() end }
            return c.Slot
        end
        function w:GetParent() return self.parent end
        function w:HasFocusedDescendants() return self.focused == true end
        function w:HasKeyboardFocus() return false end
        function w:RemoveFromParent() if self.parent then self.parent:RemoveChild(self) end end
        function w:SetVisibility(v) self.vis = v end
        return w
    end
    local scroll = W("ScrollBox_54", "ScrollBox")
    scroll.into, scroll.always = 0, nil
    function scroll:ScrollToStart() end
    function scroll:SetAlwaysShowScrollbar(v) self.always = v end
    function scroll:ScrollWidgetIntoView() self.into = self.into + 1 end
    local box = W(BOX, "VerticalBox")
    scroll:AddChild(box)
    local barW = W("Bar", "WBP_NucleusPanel_C", "nucleus:Test:gtf")
    local o28, o31 = W("Overlay_28"), W("Overlay_31")
    local other = W("WpRow", "WBP_NucleusRow_C", "nucleus:Waypoints:wp-row")
    for _, c in ipairs({ barW, o28, o31, other }) do box:AddChild(c) end
    local canvas = W("CanvasPanel_21", "CanvasPanel")
    function canvas:AddChildToCanvas(c) return self:AddChild(c) end
    local s = { ok = true, GetFullName = function() return "CreateServer_C /Engine/Transient.CS_9" end }
    local vars = { ["nucleus.ui.gametab.Waypoints.wp-row"] = "world", ["nucleus.ui.gametab.Waypoints.late"] = "world" }
    ModRef.GetSharedVariable = function(_, k) return vars[k] end
    TEMPLATE["/Script/UMG.VerticalBox"] = "Class"
    StaticConstructObject = function() return W("Stash", "VerticalBox") end
    X._liveWidget = function(e) return e and e.w end
    X._coreTagOf = function(c) return c.tag end
    X._elOfTag = function() return nil end
    X._saveSlot, X._restoreSlot = function() return {} end, function() end
    X._pickersOf, X._restorePickers, X._afterInsert = function() return {} end, function() end, function() end
    X._gameBox = function() return box end
    G._canvasOf = function() return canvas end
    G._poll = function() return s end
    C.ref, C.deref, C.free = function(o) return o end, function(h) return h end, function() end
    local g2 = GT._validGroups({ match = { "Overlay_28" }, world = { "Overlay_31" } }, TABS, HOST, BOX, P)
    local rec = { id = "gtf", host = HOST, container = BOX, tabs = TABS, groups = g2, fallback = "match", othersTab = "match", initial = "match",
        slots = {}, bar = { id = "gtf", selected = "match", w = barW } }
    local function names(b) local t = {} for _, c in ipairs(b.children) do t[#t + 1] = c.name end return table.concat(t, ",") end
    GT._arrange(rec, s, box, false)
    local stash = GT._stashIfAny(rec)
    ok(names(box) == "Bar,Overlay_28" and other.parent == stash, "named tab live: on MATCH the row naming world waits in the stash", names(box))
    ok(scroll.always == false, "named tab live: a new open sets the ScrollBox's bar to show on overflow only")
    rec.bar.selected = "world"
    GT._arrange(rec, s, box, true)
    ok(names(box) == "Bar,Overlay_31,WpRow", "named tab live: on WORLD the row shows, at the tab's end", names(box))
    rec.bar.selected = "match"
    GT._arrange(rec, s, box, true)
    ok(names(box) == "Bar,Overlay_28" and other.parent == stash, "named tab live: back on MATCH it goes to the stash again", names(box))
    -- a late joiner (its own insert pass appended it) moves to its tab on the 500 ms tick
    local late = W("Late", "WBP_NucleusRow_C", "nucleus:Waypoints:late")
    box:AddChild(late)
    local n0 = GT._S.lateArranges or 0
    GT._boxTick(rec, s)
    ok(late.parent == stash and names(box) == "Bar,Overlay_28" and (GT._S.lateArranges or 0) == n0 + 1, "named tab live: boxTick moves a late joiner to its tab", names(box))
    GT._boxTick(rec, s)
    ok((GT._S.lateArranges or 0) == n0 + 1, "named tab live: boxTick with no change arranges nothing")
    -- focus scrolled into view once per change
    box.focused, o28.focused = true, true
    GT._focusScroll(rec)
    GT._focusScroll(rec)
    ok(scroll.into == 1, "named tab live: focusScroll scrolls the focused row once", scroll.into)
    o28.focused, barW.focused = false, true
    GT._focusScroll(rec)
    ok(scroll.into == 2, "named tab live: a focus change scrolls again", scroll.into)
    box.focused, barW.focused = false, false
    -- remove: restoreBox brings the other mod's rows (stashed) back into the box
    local h = {}
    GT._recs.gtf, GT.handleOf[h] = rec, rec
    rec.handle = h
    GT.remove(h)
    ok(other.parent == box and late.parent == box and o31.parent == box and o28.parent == box, "named tab live: remove puts the stashed rows back into the box", names(box))
    X._liveWidget, X._coreTagOf, X._elOfTag, X._saveSlot, X._restoreSlot, X._pickersOf, X._restorePickers, X._afterInsert,
        X._gameBox, G._canvasOf, G._poll, C.ref, C.deref, C.free, ModRef.GetSharedVariable, StaticConstructObject = table.unpack(saved, 1, 16)
end

-- Story 14: the bar pinned above the ScrollBox. In an Overlay the bar leaves the box (top, full width, in the Overlay), the
-- rows are arranged without it, a second arrange keeps it there, the insert pass's scan sees it (manager stash) so no
-- second bar is made, and a failed move puts it back in the box with one WARN.
do
    local X = require("nucleus.ui.text")
    local G = require("nucleus.ui.game")
    local saved = { X._liveWidget, X._coreTagOf, X._elOfTag, X._saveSlot, X._restoreSlot, X._pickersOf, X._restorePickers, X._afterInsert,
        X._gameBox, G._canvasOf, G._poll, C.ref, C.deref, C.free, ModRef.GetSharedVariable, StaticConstructObject }
    local addr = 0x9000
    local function W(name, cls, tag)
        addr = addr + 16
        local w = { ok = true, name = name, cls = cls or "Overlay", children = {}, addr = addr, tag = tag }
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
            c.Slot = { SetPadding = function() end }
            return c.Slot
        end
        function w:AddChildToOverlay(c)
            if self.failAdd then error("AddChildToOverlay failed") end
            self:AddChild(c)
            c.Slot = { ok = true, SetHorizontalAlignment = function(_, v) c.halign = v end, SetVerticalAlignment = function(_, v) c.valign = v end, SetPadding = function() end }
            return c.Slot
        end
        function w:GetParent() return self.parent end
        function w:HasFocusedDescendants() return false end
        function w:HasKeyboardFocus() return false end
        function w:RemoveFromParent() if self.parent then self.parent:RemoveChild(self) end end
        function w:SetVisibility() end
        return w
    end
    local function setup(withOverlay)
        local ov = W("Overlay_0", "Overlay")
        local scroll = W("ScrollBox_54", "ScrollBox")
        function scroll:ScrollToStart() end
        function scroll:SetAlwaysShowScrollbar() end
        function scroll:ScrollWidgetIntoView() end
        if withOverlay then ov:AddChild(scroll) end
        local box = W(BOX, "VerticalBox")
        scroll:AddChild(box)
        local barW = W("Bar", "WBP_NucleusPanel_C", "nucleus:Test:gtp")
        local o28 = W("Overlay_28")
        for _, c in ipairs({ barW, o28 }) do box:AddChild(c) end
        return ov, box, barW, o28
    end
    local ov, box, barW, o28 = setup(true)
    local canvas = W("CanvasPanel_21", "CanvasPanel")
    function canvas:AddChildToCanvas(c) return self:AddChild(c) end
    local s = { ok = true, GetFullName = function() return "CreateServer_C /Engine/Transient.CS_14" end }
    ModRef.GetSharedVariable = function() return nil end
    TEMPLATE["/Script/UMG.VerticalBox"] = "Class"
    StaticConstructObject = function() return W("Stash", "VerticalBox") end
    X._liveWidget = function(e) return e and e.w end
    X._coreTagOf = function(c) return c.tag end
    X._elOfTag = function() return nil end
    X._saveSlot, X._restoreSlot = function() return {} end, function() end
    X._pickersOf, X._restorePickers, X._afterInsert = function() return {} end, function() end, function() end
    local curBox = box
    X._gameBox = function() return curBox end
    G._canvasOf = function() return canvas end
    G._poll = function() return s end
    C.ref, C.deref, C.free = function(o) return o end, function(h) return h end, function() end
    local g2 = GT._validGroups({ match = { "Overlay_28" } }, TABS, HOST, BOX, P)
    local rec = { id = "gtp", host = HOST, container = BOX, tabs = TABS, groups = g2, fallback = "match", othersTab = "match", initial = "match",
        slots = {}, bar = { id = "gtp", selected = "match", w = barW } }
    local function names(b) local t = {} for _, c in ipairs(b.children) do t[#t + 1] = c.name end return table.concat(t, ",") end
    GT._arrange(rec, s, box, false)
    ok(barW.parent == ov and names(box) == "Overlay_28" and barW.halign == 0 and barW.valign == 1,
        "pin: the bar in the panel's Overlay (fill, top), the box holds only the rows", names(box))
    GT._arrange(rec, s, box, false)
    ok(barW.parent == ov and names(box) == "Overlay_28" and #ov.children == 2, "pin: a second arrange leaves it there", names(box))
    rec.bar.selected = "match"

    local scanned = {}
    for _, c in ipairs(GT._overlayOf(box).children) do scanned[#scanned + 1] = c.name end
    ok(GT._overlayOf(box) == ov and table.concat(scanned, ",") == "ScrollBox_54,Bar", "pin: the Overlay holds the scrollbox then the bar (drawn above)", table.concat(scanned, ","))
    -- the insert pass's manager: its stash list holds the stash and the pinned Overlay; only the stash after a failed pin
    local mgr = GT._manager(rec)
    local list = mgr.stash(s)
    ok(list and #list == 1 + 1 and list[1] == GT._stashIfAny(rec) and list[2] == ov, "manager stash: { stash, overlay } while the bar is pinned", list and #list)
    rec.pinFailed = rec.screenPath
    list = mgr.stash(s)
    ok(list and #list == 1 and list[1] == GT._stashIfAny(rec), "manager stash: { stash } only after a failed pin")
    rec.pinFailed = nil
    -- a failed move: the bar goes back into the box, one WARN, the rows still arranged
    local ov2, box2, barW2 = setup(true)
    ov2.failAdd = true
    curBox = box2
    local rec2 = { id = "gtq", host = HOST, container = BOX, tabs = TABS, groups = g2, fallback = "match", othersTab = "match", initial = "match",
        slots = {}, bar = { id = "gtq", selected = "match", w = barW2 } }
    local warns, wasWarn = {}, C.log.warn
    C.log.warn = function(fmt, ...) warns[#warns + 1] = string.format(fmt, ...) end
    C.warned = C.warned or {}
    GT._arrange(rec2, s, box2, false)
    GT._arrange(rec2, s, box2, false)
    C.log.warn = wasWarn
    ok(barW2.parent == box2 and names(box2) == "Bar,Overlay_28" and #warns == 1 and warns[1]:find("stays in", 1, true), "pin failed: the bar stays in the box, one WARN", names(box2) .. " " .. #warns)
    -- a ScrollBox outside an Overlay: no pin, one WARN
    local _, box3, barW3 = setup(false)
    curBox = box3
    local rec3 = { id = "gtr", host = HOST, container = BOX, tabs = TABS, groups = g2, fallback = "match", othersTab = "match", initial = "match",
        slots = {}, bar = { id = "gtr", selected = "match", w = barW3 } }
    GT._arrange(rec3, s, box3, false)
    ok(barW3.parent == box3 and names(box3) == "Bar,Overlay_28", "pin: no Overlay around the ScrollBox, the bar stays in the box", names(box3))
    X._liveWidget, X._coreTagOf, X._elOfTag, X._saveSlot, X._restoreSlot, X._pickersOf, X._restorePickers, X._afterInsert,
        X._gameBox, G._canvasOf, G._poll, C.ref, C.deref, C.free, ModRef.GetSharedVariable, StaticConstructObject = table.unpack(saved, 1, 16)
end

local G, X = require("nucleus.ui.game"), require("nucleus.ui.text")
require("nucleus.ui.button") -- X.checkHost (a successful create below)
-- UI design system story 5: what create{ theme } publishes and the last bar's remove clears (the owner's theme for
-- the other mods' states and core's), and C.ownTheme back to nil
do
    local sets = {}
    local prevSet, prevGet, prevPoll = ModRef.SetSharedVariable, ModRef.GetSharedVariable, G._poll
    local vars = {}
    ModRef.SetSharedVariable = function(_, k, v) vars[k] = v sets[#sets + 1] = { k = k, v = v } end
    ModRef.GetSharedVariable = function(_, k) return vars[k] end
    G._poll = function() return nil end -- no screen open
    TEMPLATE.loaded = false
    local okC, h = pcall(GT.create, { id = "gtt", host = HOST, container = BOX, tabs = { { id = "match", label = "MATCH" } },
        groups = {}, selected = "match", onSelect = function() end, theme = "polar-night" })
    ok(okC, "theme: a valid create", h)
    ok(vars[C.hostThemeKey(HOST)] == "polar-night " .. C.modTag and C.ownTheme[HOST] == "polar-night", "theme: create publishes '<theme> <mod tag>' and owns the host", vars[C.hostThemeKey(HOST)])
    if okC then GT.remove(h) end
    ok(vars[C.hostThemeKey(HOST)] == "" and C.ownTheme[HOST] == nil, "theme: removing the last bar clears it to '' and gives up the host", vars[C.hostThemeKey(HOST)])
    -- story 6: the owner's state never applies or restores the game's widgets (core's own state does)
    local GL = require("nucleus.ui.game.look")
    local prevSync, prevRestore = GL.sync, GL.restore
    local applied = 0
    GL.sync = function(...) applied = applied + 1 return prevSync(...) end
    GL.restore = function(...) applied = applied + 1 return prevRestore(...) end
    TEMPLATE.loaded = false
    local okC2, h2 = pcall(GT.create, { id = "gtt2", host = HOST, container = BOX, tabs = { { id = "match", label = "MATCH" } },
        groups = {}, selected = "match", onSelect = function() end, theme = "polar-night" })
    ok(okC2, "story 6: a second create", h2)
    GT._look({ host = HOST }, { ok = true }, nil)
    if okC2 then GT.remove(h2) end
    ok(applied == 0 and vars[C.hostThemeKey(HOST)] == "", "story 6: create, the look and remove in the owner's state: no sync, no restore; the value cleared", applied)
    GL.sync, GL.restore = prevSync, prevRestore
    ModRef.SetSharedVariable, ModRef.GetSharedVariable, G._poll = prevSet, prevGet, prevPoll
end

-- UI design system story 5: Up from the shown tab's first host-table row to the selected tab (GT._upRule): set on the
-- first row, moved with it (the old row back to Escape), dropped without a lookup on a new open, put back by remove
do
    local prevTarget, prevFound = GT._upTarget, C.found
    local btn = { ok = true, name = "tabBtn" }
    GT._upTarget = function() return btn end
    local found = 0
    C.found = function(p) found = found + 1 return nil end
    local function row(name)
        local w = { ok = true, name = name, rules = {} }
        w.SetNavigationRuleExplicit = function(self, dir, t) self.rules[dir] = { "explicit", t } end
        w.SetNavigationRuleBase = function(self, dir, r) self.rules[dir] = { "base", r } end
        return w
    end
    local prevPath = C.pathOf
    C.pathOf = function(w) return "/T." .. tostring(w.name) end
    local r28, r29, r18 = row("Overlay_28"), row("Overlay_29"), row("Overlay_18")
    local rec = { id = "up", host = HOST, screenPath = "open1" }
    GT._upRule(rec, { { key = "bar" }, { w = r28, name = "Overlay_28" }, { w = r29, name = "Overlay_29" } })
    ok(r28.rules[2] and r28.rules[2][1] == "explicit" and r28.rules[2][2] == btn and rec.upRow == "Overlay_28", "up: the first host-table row gets Up explicit to the selected tab")
    GT._upRule(rec, { { key = "bar" }, { w = r18, name = "Overlay_18" }, { w = r28, name = "Overlay_28" } })
    ok(r18.rules[2] and r18.rules[2][1] == "explicit" and r28.rules[2][1] == "base" and r28.rules[2][2] == 0 and rec.upRow == "Overlay_18",
        "up: a new first row takes the rule, the old one back to Escape")
    rec.screenPath = "open2"
    found = 0
    -- story 14: a pinned bar is not in ws, so the first entry is already the first row
    local r28p = row("Overlay_28")
    rec.screenPath = "open3"
    GT._upRule(rec, { { w = r28p, name = "Overlay_28" } })
    ok(r28p.rules[2] and r28p.rules[2][1] == "explicit" and r28p.rules[2][2] == btn and rec.upRow == "Overlay_28", "up: no bar entry in ws (pinned), the rule lands on the first row")
    rec.screenPath = "open2"
    local r28b = row("Overlay_28")
    GT._upRule(rec, { { key = "bar" }, { w = r28b, name = "Overlay_28" } })
    ok(found == 0 and r18.rules[2][1] == "explicit" and rec.upRow == "Overlay_28" and rec.upOpen == "open2",
        "up: a new open drops the old row without looking up its path, and sets the new open's first row")
    -- remove: the first row's rule back to Escape
    local vars = {}
    local prevSet, prevGet, prevPoll, prevGameBox = ModRef.SetSharedVariable, ModRef.GetSharedVariable, G._poll, X._gameBox
    ModRef.SetSharedVariable = function(_, k, v) vars[k] = v end
    ModRef.GetSharedVariable = function(_, k) return vars[k] end
    local screen = { ok = true, GetFullName = function() return "CreateServer_C open2" end }
    C.pathOf = function(w) if w == screen then return "open2" end return "/T." .. tostring(w.name) end
    G._poll = function() return screen end
    X._gameBox = function() return nil end
    C.found = function(p) if p == "/T.Overlay_28" then return r28b end return nil end
    local h = {}
    rec.handle = h
    GT.handleOf[h] = rec
    pcall(GT.remove, h)
    ok(r28b.rules[2] and r28b.rules[2][1] == "base" and r28b.rules[2][2] == 0 and rec.upRow == nil and rec.upRef == nil, "up: remove puts the first row's Up back to Escape")
    -- UI design system story 30, review loop 1 (e): a dead first row (destroyed, not yet collected: C.alive false)
    -- gets no SetNavigationRuleBase, when the rule moves off it and when remove puts it back
    local r40, r41 = row("Overlay_29"), row("Overlay_18")
    r40.dead = true
    local recD = { id = "upD", host = HOST, screenPath = "openD", upRow = "Overlay_29", upOpen = "openD" }
    GT._upRule(recD, { { key = "bar" }, { w = r41, name = "Overlay_18" }, { w = r40, name = "Overlay_29" } })
    ok(r40.rules[2] == nil and recD.upRow == "Overlay_18", "story 30 (e): the rule moves on; the dead old first row gets no SetNavigationRuleBase")
    local r28d = row("Overlay_28")
    r28d.dead = true
    C.found = function(p) if p == "/T.Overlay_28" then return r28d end return nil end
    local recR = { id = "upR", host = HOST, screenPath = "open2", upRow = "Overlay_28", upRef = "/T.Overlay_28", upOpen = "open2" }
    local hR = {}
    recR.handle = hR
    GT.handleOf[hR] = recR
    pcall(GT.remove, hR)
    ok(r28d.rules[2] == nil and recR.upRef == nil, "story 30 (e): remove gives a dead first row no SetNavigationRuleBase")
    GT._upTarget, C.found, C.pathOf = prevTarget, prevFound, prevPath
    ModRef.SetSharedVariable, ModRef.GetSharedVariable, G._poll, X._gameBox = prevSet, prevGet, prevPoll, prevGameBox
end

print(string.format("game_tabs_test: %d passed, %d failed", pass, failN))
if failN > 0 then os.exit(1) end
