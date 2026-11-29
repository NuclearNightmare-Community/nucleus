-- Unit tests for core story 43 (core.fn), outside the game: list()'s parsing of <Core>_FnList lines (empty, one,
-- several, malformed lines skipped), runOriginal (suspends, resumes, returns f's results, resumes and re-raises after
-- an error), intercept's argument checks and handle handling, release, the error mapping, and the onCall dispatch
-- (applied counts, next-frame delivery, no delivery when the object is gone), with the natives and UE4SS stubbed.
-- Core story 48: enemyTooltip tips: every value check, defaults, all-or-nothing set, a live panel reused and a gone
-- one remade with the current values, set writing a live panel, freed tips, the in-hook class lookup (cache, then one
-- StaticFindObject; a miss refused) and a failed fill or Create refusing the intercept.
-- The in-game proof is run.ps1 -Scenario intercept -Target vm and -Scenario bad-input.
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/fn_test.lua
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."

package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.18.0", floor = "0.1.0" } end
table.insert(package.searchers, 2, function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local f = io.open(path, "r")
    if not f then return "\n\tno file " .. path end
    f:close()
    return assert(loadfile(path)), path
end)

local pass, fail = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else fail = fail + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function eq(got, want, name) ok(got == want, name, "got " .. tostring(got) .. ", want " .. tostring(want)) end
local function errOf(f, ...) local okC, e = pcall(f, ...) return not okC and tostring(e) or nil end

-- ---------------------------------------------------------------- stubbed natives
local N = { list = "", suspended = {}, calls = {}, offThread = false }
_G.Nucleus_Deref = function(h)
    if N.offThread then error("Nucleus_Deref refused: called off the game thread", 0) end
    return N.objects and N.objects[h] or nil
end
_G.Nucleus_FnList = function() return N.list end
_G.Nucleus_FnSuspend = function(id, on)
    N.calls[#N.calls + 1] = "suspend " .. tostring(id) .. " " .. tostring(on)
    if id == 99 then error("Nucleus_FnSuspend: no rule 99", 0) end
    N.suspended[id] = on
end
_G.Nucleus_FnRelease = function(id)
    if id == 7 then error("Nucleus_FnRelease: rule 7 belongs to OtherMod, not NucleusSkelTest", 0) end
    return id == 1
end
_G.Nucleus_FnIntercept = function(path, target, action, value)
    N.last = { path = path, target = target, action = action, value = value, obj = N.resolve and value and N.resolve(value) }
    if path == "bad" then error("Nucleus_FnIntercept: 'bad' is not on the allowlist", 0) end
    if path == "offthread" then error("Nucleus_FnIntercept refused: called off the game thread", 0) end
    return 5
end

local F = require("nucleus.fn")
local A = F.API

-- seams: handles, scheduling, hooks
local H = { next = 100, live = {}, freed = {} }
F._deps.ref = function(obj)
    if obj == "dead" then error("ref: expected a UObject (it has no GetAddress)", 0) end
    H.next = H.next + 1
    H.live[H.next] = obj
    return H.next
end
F._deps.deref = function(h) return H.live[h] end
N.resolve = function(h) return H.live[h] end
F._deps.free = function(h) H.freed[#H.freed + 1] = h; H.live[h] = nil end
local Q = {}
F._deps.schedule = function(ms, cb) Q[#Q + 1] = cb return #Q end
local HOOKS = {}
F._deps.registerHook = function(path, cb) HOOKS[path] = cb return 1, 2 end
local IN_HOOK = false
F._deps.inHook = function() return IN_HOOK end
local DEP = 0
F._deps.callDependent = function(fn, ...) DEP = DEP + 1 return pcall(fn, ...) end
local function runQueue() local q = Q; Q = {}; for _, cb in ipairs(q) do cb() end end

-- ---------------------------------------------------------------- list()
local L1 = "id=1 mod=NucleusSkelTest fn=/Game/A.A_C:Click target=any action=skip seen=0 applied=0 suspended=false"
local L2 = "id=12 mod=NucleusSkelPeer fn=/Game/A.A_C:GetToolTipWidget target=EnemySlot_Button_C /Engine/Transient.GameEngine_0:Widget_1.EnemySlot_Button_C_3 action=replace seen=4 applied=3 suspended=true"
N.list = ""
local r = A.list()
eq(type(r), "table", "list: empty -> a table")
eq(#r, 0, "list: empty -> no rule")
N.list = L1
r = A.list()
eq(#r, 1, "list: one line -> one rule")
eq(r[1].id, 1, "list: id"); eq(math.type(r[1].id), "integer", "list: id is an integer")
eq(r[1].mod, "NucleusSkelTest", "list: mod"); eq(r[1].fn, "/Game/A.A_C:Click", "list: fn")
eq(r[1].target, "any", "list: target any"); eq(r[1].action, "skip", "list: action")
eq(r[1].seen, 0, "list: seen"); eq(r[1].applied, 0, "list: applied"); eq(r[1].suspended, false, "list: suspended false")
N.list = L1 .. "\n" .. L2
r = A.list()
eq(#r, 2, "list: two lines -> two rules")
eq(r[2].id, 12, "list: second id")
eq(r[2].target, "EnemySlot_Button_C /Engine/Transient.GameEngine_0:Widget_1.EnemySlot_Button_C_3", "list: a full name with a space as target")
eq(r[2].action, "replace", "list: replace"); eq(r[2].seen, 4, "list: seen 4"); eq(r[2].applied, 3, "list: applied 3")
eq(r[2].suspended, true, "list: suspended true")
N.list = table.concat({
    L1,
    "garbage",
    "id=x mod=M fn=/a target=any action=skip seen=0 applied=0 suspended=false",
    "id=2 mod=M fn=/a target=any action=drop seen=0 applied=0 suspended=false",
    "id=3 mod=M fn=/a target=any action=skip seen=0 applied=0 suspended=maybe",
    "id=4 mod=M fn=/a target=any action=skip seen=-1 applied=0 suspended=false",
    "",
    L2,
}, "\n")
r = A.list()
eq(#r, 2, "list: malformed lines are skipped (two good of eight)")
eq(r[1].id, 1, "list: first good line kept"); eq(r[2].id, 12, "list: last good line kept")
eq(#F._parse(nil), 0, "parse(nil) -> empty")
ok(errOf(A.list, 1):find("^fn%.list: expected 0 arguments, got 1") ~= nil, "list(1) raises fn.list: expected 0 arguments")

-- ---------------------------------------------------------------- runOriginal
N.calls = {}
local got = table.pack(A.runOriginal(3, function(a, b)
    ok(N.suspended[3] == true, "runOriginal: suspended while f runs")
    return a + b, "x"
end, 2, 5))
eq(got.n, 2, "runOriginal: f's results count"); eq(got[1], 7, "runOriginal: first result"); eq(got[2], "x", "runOriginal: second result")
eq(N.suspended[3], false, "runOriginal: resumed after f")
eq(table.concat(N.calls, ","), "suspend 3 true,suspend 3 false", "runOriginal: suspend then resume")
N.calls = {}
local e = errOf(A.runOriginal, 3, function() error("boom in f", 0) end)
eq(e, "boom in f", "runOriginal: f's error re-raised unchanged")
eq(N.suspended[3], false, "runOriginal: resumed after f raised")
eq(table.concat(N.calls, ","), "suspend 3 true,suspend 3 false", "runOriginal: resume follows an error")
local tbl = {}
e = select(2, pcall(A.runOriginal, 3, function() error(tbl) end))
ok(e == tbl, "runOriginal: a non-string error is re-raised as the same value")
eq(errOf(A.runOriginal, 99, function() end), "fn.runOriginal: no rule 99", "runOriginal: unknown rule -> the native's problem, mapped")
eq(errOf(A.runOriginal, "1", function() end), "fn.runOriginal: id must be an integer (one intercept returned), got '1'", "runOriginal: id type")
eq(errOf(A.runOriginal, 3, 5), "fn.runOriginal: f must be a function, got 5", "runOriginal: f type")

-- ---------------------------------------------------------------- intercept: arguments and handles
eq(errOf(A.intercept, nil), "fn.intercept: expected a table { fn, target, action, value, onCall }, got nil", "intercept(nil)")
eq(errOf(A.intercept, {}, 1), "fn.intercept: expected 1 argument (a table), got 2", "intercept(t, 1)")
eq(errOf(A.intercept, { fn = 1, action = "skip" }), "fn.intercept: fn must be a string (an allowlisted function path), got 1", "intercept fn number")
eq(errOf(A.intercept, { fn = "p", action = "skip", target = 5 }), "fn.intercept: target must be a UObject or nil (any instance), got 5", "intercept target number")
eq(errOf(A.intercept, { fn = "p", action = 2 }), "fn.intercept: action must be 'skip' or 'replace', got 2", "intercept action number")
eq(errOf(A.intercept, { fn = "p", action = "skip", value = {} }), "fn.intercept: value must be a UObject, a tip (fn.enemyTooltip) or nil, got table", "intercept value table")
eq(errOf(A.intercept, { fn = "p", action = "skip", onCall = 1 }), "fn.intercept: onCall must be a function or nil, got 1", "intercept onCall number")
eq(errOf(A.intercept, { fn = "p", action = "skip", mod = "Other" }), "fn.intercept: unknown key 'mod' (fn, target, action, value, onCall)", "intercept: no owner argument")
eq(errOf(A.intercept, { fn = "bad", action = "skip" }), "fn.intercept: 'bad' is not on the allowlist", "intercept: native error mapped")
eq(errOf(A.intercept, { fn = "offthread", action = "skip" }), "fn.intercept: refused: called off the game thread", "intercept: native refusal mapped")
N.offThread = true
eq(errOf(A.intercept, { fn = "p", action = "skip" }), "fn.intercept: called off the game thread", "intercept off the game thread (checked before any handle)")
eq(errOf(A.release, 1), "fn.release: called off the game thread", "release off the game thread")
N.offThread = false
-- handles: target and value become handles for the call and are freed after it, also when the native refuses
H.freed = {}
local function udata(tag) -- a userdata, as a UObject is (io.tmpfile: Lua 5.3 and 5.4 have no newproxy)
    local u = (newproxy and newproxy(true)) or io.tmpfile() -- a userdata in Lua 5.3/5.4 without newproxy
    return u, tag
end
local tu = udata("target"); local vu = udata("value")
local id = A.intercept{ fn = "p", target = tu, action = "replace", value = vu }
eq(id, 5, "intercept: returns the native's id")
eq(N.last.target, 101, "intercept: target passed as a handle"); eq(N.last.value, 102, "intercept: value passed as a handle")
eq(#H.freed, 2, "intercept: both handles freed after the call")
H.freed = {}
id = A.intercept{ fn = "p", action = "skip" }
eq(N.last.target, 0, "intercept: no target -> 0 (any instance)"); eq(N.last.value, nil, "intercept: no value -> nil")
eq(#H.freed, 0, "intercept: no handle made for nil target and value")
H.freed = {}
ok(errOf(A.intercept, { fn = "bad", target = tu, action = "skip" }) ~= nil, "intercept refused with a target")
eq(#H.freed, 1, "intercept: the target handle is freed when the native refuses")
eq(errOf(A.intercept, { fn = "p", target = "dead", action = "skip" }), "fn.intercept: target must be a UObject or nil (any instance), got 'dead'", "a string target is refused before ref")

-- ---------------------------------------------------------------- release
eq(A.release(1), true, "release(own) -> true")
F._S.rules[2] = { path = "/p", applied = 0 }
eq(A.release(2), false, "release(unknown) -> false")
eq(F._S.rules[2], nil, "release: a rule already gone (pruned) is forgotten by this state too")
eq(errOf(A.release, 7), "fn.release: rule 7 belongs to OtherMod, not NucleusSkelTest", "release(another mod's) raises, mapped")
eq(errOf(A.release, 1.5), "fn.release: id must be an integer (one intercept returned), got 1.5", "release(1.5)")
eq(errOf(A.release), "fn.release: id must be an integer (one intercept returned), got nil", "release()")

-- ---------------------------------------------------------------- onCall
HOOKS, Q, DEP = {}, {}, 0
local heard = {}
N.list = "id=5 mod=NucleusSkelTest fn=/Game/X.X_C:Click target=any action=skip seen=0 applied=0 suspended=false"
id = A.intercept{ fn = "/Game/X.X_C:Click", action = "skip", onCall = function(o) heard[#heard + 1] = o end }
ok(HOOKS["/Game/X.X_C:Click"] ~= nil, "onCall: a post-hook registered for the path")
local obj = io.tmpfile()
local ctx = { get = function() return obj end }
-- a call the rule applied to: applied went up
N.list = "id=5 mod=NucleusSkelTest fn=/Game/X.X_C:Click target=any action=skip seen=1 applied=1 suspended=false"
eq(HOOKS["/Game/X.X_C:Click"](ctx), nil, "onCall: the hook returns nothing")
eq(#heard, 0, "onCall: not inside the call")
eq(#Q, 1, "onCall: one delivery scheduled for the next frame")
runQueue()
eq(#heard, 1, "onCall: delivered once, next frame"); ok(heard[1] == obj, "onCall: with the object called on")
eq(DEP, 1, "onCall: through callDependent")
-- a call let through (runOriginal): applied didn't move
N.list = "id=5 mod=NucleusSkelTest fn=/Game/X.X_C:Click target=any action=skip seen=2 applied=1 suspended=false"
HOOKS["/Game/X.X_C:Click"](ctx)
eq(#Q, 0, "onCall: nothing scheduled for a call the rule didn't apply to")
-- the object is gone by the next frame: nothing delivered, the handle freed
N.list = "id=5 mod=NucleusSkelTest fn=/Game/X.X_C:Click target=any action=skip seen=3 applied=2 suspended=false"
H.freed = {}
HOOKS["/Game/X.X_C:Click"](ctx)
for h in pairs(H.live) do H.live[h] = nil end
runQueue()
eq(#heard, 1, "onCall: nothing delivered when the object is gone")
eq(#H.freed, 1, "onCall: the handle is freed after")
-- a throwing onCall is contained
N.list = "id=5 mod=NucleusSkelTest fn=/Game/X.X_C:Click target=any action=skip seen=4 applied=3 suspended=false"
F._S.rules[5].onCall = function() error("dependent bug") end
HOOKS["/Game/X.X_C:Click"](ctx)
ok(pcall(runQueue), "onCall: a throwing callback doesn't escape")
-- a second intercept on the same path doesn't register a second hook
local before = HOOKS["/Game/X.X_C:Click"]
A.intercept{ fn = "/Game/X.X_C:Click", action = "skip", onCall = function() end }
ok(HOOKS["/Game/X.X_C:Click"] == before, "onCall: at most one hook per path per state")
-- inside a hook: the registration waits for the next frame
IN_HOOK = true
Q = {}
A.intercept{ fn = "/Game/Y.Y_C:Click", action = "skip", onCall = function() end }
eq(HOOKS["/Game/Y.Y_C:Click"], nil, "onCall: no hook registered inside a hook")
eq(#Q, 1, "onCall: the registration is scheduled")
IN_HOOK = false
runQueue()
ok(HOOKS["/Game/Y.Y_C:Click"] ~= nil, "onCall: registered on the next frame")
-- a rule the native side dropped (its target gone; not in FnList) is forgotten at the next call on its path
Q = {}
F._S.rules[9] = { path = "/Game/X.X_C:Click", onCall = function() error("never") end, applied = 0 }
N.list = "id=5 mod=NucleusSkelTest fn=/Game/X.X_C:Click target=any action=skip seen=5 applied=3 suspended=false"
HOOKS["/Game/X.X_C:Click"](ctx)
eq(F._S.rules[9], nil, "onCall: a rule missing from FnList (dropped natively) is forgotten")
ok(F._S.rules[5] ~= nil, "onCall: a rule still in FnList is kept")
eq(#Q, 0, "onCall: nothing scheduled for the dropped rule")

-- ---------------------------------------------------------------- core story 48: enemy tooltip tips
-- The game side is stubbed: the asset cache (assetGet), StaticFindObject (find), Create (create); the default fill runs
-- against a stubbed KismetSystemLibrary, FName and FText, writing into plain-table panels.
local KSLS = { calls = 0, fail = false }
function KSLS.SetTextPropertyByName(_, obj, name, txt)
    KSLS.calls = KSLS.calls + 1
    if KSLS.fail then error("SetTextPropertyByName is not there", 0) end
    obj[name] = txt
end
_G.StaticFindObject = function(path) if path == "/Script/Engine.Default__KismetSystemLibrary" then return KSLS end return nil end
_G.FName = function(s) return s end
local TEXTMT = { __index = { ToString = function(self) return self.s end } }
_G.FText = function(s) return setmetatable({ s = s }, TEXTMT) end
local G = { asset = "ok", findRet = "CLASS-FOUND", finds = 0, creates = 0, lastCls = nil, lastCtx = nil, cachedOnly = nil, mkPanel = nil, createFail = false }
F._deps.assetGet = function(key, cachedOnly)
    G.assetKey, G.cachedOnly = key, cachedOnly
    if G.asset == "ok" then return "CLASS-CACHE" end
    if G.asset == "missing" or not cachedOnly then return nil, "missing" end
    return nil, "uncached"
end
F._deps.find = function(path) G.finds = G.finds + 1; G.findPath = path; return G.findRet end
F._deps.create = function(ctx, cls)
    if G.createFail then error("WidgetBlueprintLibrary:Create returned nothing", 0) end
    G.creates = G.creates + 1
    G.lastCtx, G.lastCls = ctx, cls
    local p = G.mkPanel and G.mkPanel() or {}
    G.lastPanel = p
    return p
end
local function T(name) return F._TIPS[name] end
local function txt(p, prop) return p[prop] and p[prop]:ToString() end
local ET = "fn.enemyTooltip: "
local KL = "name, threat, status, text"

-- arguments and every value check (the Bad input row)
eq(errOf(A.enemyTooltip), ET .. "expected 1 argument (a table { " .. KL .. " }), got 0", "enemyTooltip()")
eq(errOf(A.enemyTooltip, {}, 1), ET .. "expected 1 argument (a table { " .. KL .. " }), got 2", "enemyTooltip({}, 1)")
eq(errOf(A.enemyTooltip, nil), ET .. "expected a table { " .. KL .. " }, got nil", "enemyTooltip(nil)")
eq(errOf(A.enemyTooltip, "x"), ET .. "expected a table { " .. KL .. " }, got 'x'", "enemyTooltip('x')")
eq(errOf(A.enemyTooltip, { bogus = 1 }), ET .. "unknown key 'bogus' (" .. KL .. ")", "enemyTooltip unknown key")
eq(errOf(A.enemyTooltip, { [1] = "x" }), ET .. "unknown key 1 (" .. KL .. ")", "enemyTooltip array part")
eq(errOf(A.enemyTooltip, { threat = -1 }), ET .. "threat must be an integer 0..3, got -1", "threat -1")
eq(errOf(A.enemyTooltip, { threat = 4 }), ET .. "threat must be an integer 0..3, got 4", "threat 4")
eq(errOf(A.enemyTooltip, { threat = 1.5 }), ET .. "threat must be an integer 0..3, got 1.5", "threat 1.5")
eq(errOf(A.enemyTooltip, { threat = 2 ^ 53 }), ET .. "threat must be an integer 0..3, got " .. tostring(2 ^ 53), "threat 2^53")
eq(errOf(A.enemyTooltip, { threat = "1" }), ET .. "threat must be an integer 0..3, got '1'", "threat '1'")
eq(errOf(A.enemyTooltip, { threat = 0 / 0 }), ET .. "threat must be an integer 0..3, got NaN", "threat NaN")
eq(errOf(A.enemyTooltip, { status = 1 }), ET .. "status must be a boolean, got 1", "status 1")
eq(errOf(A.enemyTooltip, { status = "true" }), ET .. "status must be a boolean, got 'true'", "status 'true'")
eq(errOf(A.enemyTooltip, { name = 5 }), ET .. "name must be a string (0..128 bytes), got 5", "name 5")
eq(errOf(A.enemyTooltip, { name = string.rep("n", 129) }), ET .. "name is 129 bytes (at most 128)", "name 129 bytes")
eq(errOf(A.enemyTooltip, { text = false }), ET .. "text must be a string (0..1024 bytes), got boolean", "text false")
eq(errOf(A.enemyTooltip, { text = string.rep("t", 1025) }), ET .. "text is 1025 bytes (at most 1024)", "text 1025 bytes")
ok(not string.find(errOf(A.enemyTooltip, { text = "SECRET" .. string.rep("t", 1025) }), "SECRET", 1, true), "a too-long text's error names its length, never the text")
N.offThread = true
eq(errOf(A.enemyTooltip, {}), ET .. "called off the game thread", "enemyTooltip off the game thread")
N.offThread = false

-- defaults, the limits, an integral float
local tip = A.enemyTooltip{}
local st = T(tip)
ok(st ~= nil and st.name == "" and st.threat == 2 and st.status == nil and st.text == "" and st.h == nil, "enemyTooltip{}: defaults '', 2, nil (core story 60: no STATUS line), '' and no panel")
eq(G.creates, 0, "enemyTooltip makes no widget"); eq(G.assetKey, nil, "enemyTooltip loads nothing")
eq(tostring(tip), "core.fn tip", "a tip prints as core.fn tip")
eq(getmetatable(tip), false, "a tip's metatable is hidden")
local t2 = A.enemyTooltip{ name = string.rep("n", 128), threat = 1.0, status = false, text = string.rep("t", 1024) }
ok(#T(t2).name == 128 and #T(t2).text == 1024 and T(t2).status == false, "128-byte name and 1024-byte text taken")
eq(math.type(T(t2).threat), "integer", "threat 1.0 is kept as the integer 1")

-- set: arguments, all or nothing, merging
local ES = "fn.set: "
eq(errOf(tip.set, {}, {}), ES .. "expected tip:set{ ... } on a tip from fn.enemyTooltip, got table", "set on a non-tip")
eq(errOf(tip.set, 5, {}), ES .. "expected tip:set{ ... } on a tip from fn.enemyTooltip, got 5", "set on a number")
eq(errOf(tip.set, tip), ES .. "expected 1 argument (a table with any of " .. KL .. "), got 0", "tip:set()")
eq(errOf(tip.set, tip, {}, {}), ES .. "expected 1 argument (a table with any of " .. KL .. "), got 2", "tip:set({}, {})")
eq(errOf(tip.set, tip, 5), ES .. "expected a table with any of { " .. KL .. " }, got 5", "tip:set(5)")
eq(errOf(tip.set, tip, { name = "B", bogus = 1 }), ES .. "unknown key 'bogus' (" .. KL .. ")", "set with a bad key")
eq(errOf(tip.set, tip, { name = "B", threat = 7 }), ES .. "threat must be an integer 0..3, got 7", "set with a bad threat")
eq(errOf(tip.set, tip, { status = 0 }), ES .. "status must be a boolean, got 0", "set with a bad status")
ok(st.name == "" and st.threat == 2 and st.status == nil, "set: a refused set changes nothing (the good keys neither)")
tip:set{ threat = 0 }
ok(st.threat == 0 and st.name == "" and st.status == nil and st.text == "", "set{ threat = 0 } merges one key (no status stays none)")
tip:set{ status = false, name = "NUCLEUS" }
ok(st.status == false and st.name == "NUCLEUS" and st.threat == 0, "set{ status = false, name } merges, status false kept")
tip:set{ status = true, text = "a\nb" }
ok(st.status == true and st.text == "a\nb", "set{ status = true, text }")
N.offThread = true
eq(errOf(tip.set, tip, {}), ES .. "called off the game thread", "set off the game thread")
eq(errOf(tip.free, tip), "fn.free: called off the game thread", "free off the game thread")
N.offThread = false

-- intercept with a tip: a panel made (target as world context, the cached class), filled, passed as a handle
local tgt = udata("target")
N.last = nil
G.asset = "ok"
id = A.intercept{ fn = "p", target = tgt, action = "replace", value = tip }
local p1 = G.lastPanel
eq(G.creates, 1, "intercept(tip): one panel made")
ok(G.lastCtx == tgt and G.lastCls == "CLASS-CACHE", "intercept(tip): Create with the rule's target and the cached class")
eq(G.assetKey, "cls:enemytip", "intercept(tip): the class through the asset cache key cls:enemytip")
eq(G.cachedOnly, false, "intercept(tip): outside a hook the cache may load")
ok(txt(p1, "Name") == "NUCLEUS" and txt(p1, "Description") == "a\nb" and p1.Diffculty == 0 and p1.Status == true, "intercept(tip): the four fields written")
ok(N.last and N.last.obj == p1, "intercept(tip): the native got a handle to the panel")
ok(st.h ~= nil and H.live[st.h] == p1, "intercept(tip): the tip keeps a weak handle to its panel")
eq(G.finds, 0, "intercept(tip): no StaticFindObject when the cache has the class")
-- without a target: Create gets nil (the game instance is found by the default create)
A.intercept{ fn = "p", action = "replace", value = A.enemyTooltip{} }
eq(G.lastCtx, nil, "intercept(tip) without a target: no world context passed (create uses the game instance)")
-- reused: a second intercept with the same tip passes the same panel, no second widget
local c0 = G.creates
A.intercept{ fn = "p", target = udata("target"), action = "replace", value = tip }
eq(G.creates, c0, "intercept(tip) again, panel alive: no second widget")
ok(N.last.obj == p1, "intercept(tip) again: the same panel passed")
-- set writes a live panel at once
tip:set{ status = false, threat = 3 }
ok(p1.Status == false and p1.Diffculty == 3 and txt(p1, "Name") == "NUCLEUS", "set on a live panel: written at once")
-- gone: a new panel with the current values
if st.h then H.live[st.h] = nil end
A.intercept{ fn = "p", target = tgt, action = "replace", value = tip }
local p2 = G.lastPanel
ok(G.creates == c0 + 1 and p2 ~= p1, "intercept(tip) after the panel is gone: a new panel")
ok(p2.Status == false and p2.Diffculty == 3 and txt(p2, "Name") == "NUCLEUS" and txt(p2, "Description") == "a\nb", "the new panel has the tip's current values")
-- a tip with skip: the panel goes to the native, which decides (here the stub returns an id)
ok(pcall(A.intercept, { fn = "p", action = "skip", value = tip }), "a tip is passed through for skip too (the native refuses it in game)")

-- the in-hook path: the cache only, then one StaticFindObject; a miss refuses
local NL = "fn.intercept: the game's enemy tooltip (W_ToolTip_EnemySelect_C) is not loaded (open the screen that uses it first)"
IN_HOOK = true
G.asset, G.finds, G.findRet = "uncached", 0, "CLASS-FOUND"
if st.h then H.live[st.h] = nil end
A.intercept{ fn = "p", target = tgt, action = "replace", value = tip }
ok(G.cachedOnly == true and G.finds == 1 and G.lastCls == "CLASS-FOUND", "in a hook, uncached: one StaticFindObject hit gives the class")
eq(G.findPath, "/Game/HexTree/Widgets/Elements/W_ToolTip_EnemySelect.W_ToolTip_EnemySelect_C", "the StaticFindObject path is the class path")
if st.h then H.live[st.h] = nil end
G.finds, G.findRet = 0, nil
N.last = nil
H.freed = {}
eq(errOf(A.intercept, { fn = "p", target = tgt, action = "replace", value = tip }), NL, "in a hook, not loaded: refused")
eq(G.finds, 1, "not loaded: one StaticFindObject miss at most")
eq(N.last, nil, "not loaded: the native is not called")
ok(#H.freed >= 1 and H.live[H.freed[#H.freed]] == nil, "not loaded: the target handle is freed")
-- a live panel needs no class at all
G.findRet = "CLASS-FOUND"
A.intercept{ fn = "p", action = "replace", value = tip }
G.finds = 0; G.findRet = nil
A.intercept{ fn = "p", action = "replace", value = tip }
eq(G.finds, 0, "in a hook with the panel alive: no lookup")
IN_HOOK = false
-- outside a hook, the asset can't be loaded: no StaticFindObject (it would only miss)
if st.h then H.live[st.h] = nil end
G.asset, G.finds = "missing", 0
eq(errOf(A.intercept, { fn = "p", action = "replace", value = tip }), NL, "outside a hook, can't be loaded: refused")
eq(G.finds, 0, "outside a hook, missing: no StaticFindObject")
G.asset, G.findRet = "ok", "CLASS-FOUND"

-- a failed fill or create refuses the intercept; a failed set fill changes nothing
local function stubborn() -- a panel whose Status write doesn't take
    return setmetatable({}, { __newindex = function(t, k, val) if k ~= "Status" then rawset(t, k, val) end end })
end
G.mkPanel = stubborn
if st.h then H.live[st.h] = nil end
N.last = nil
local fe = errOf(A.intercept, { fn = "p", target = tgt, action = "replace", value = tip })
ok(fe ~= nil and fe:find("^fn%.intercept: the game's enemy tooltip could not be filled %(Status did not take") ~= nil, "a failed fill refuses the intercept", fe)
eq(N.last, nil, "a failed fill: the native is not called")
G.mkPanel = nil
G.createFail = true
H.live[st.h or -1] = nil
eq(errOf(A.intercept, { fn = "p", action = "replace", value = tip }), "fn.intercept: the game's enemy tooltip could not be made (WidgetBlueprintLibrary:Create returned nothing)", "a failed Create refuses the intercept")
G.createFail = false
local lockD = false -- a panel whose Diffculty stops taking writes once locked
G.mkPanel = function()
    local real = {}
    return setmetatable({}, { __index = real, __newindex = function(_, k, val) if not (lockD and k == "Diffculty") then real[k] = val end end })
end
A.intercept{ fn = "p", action = "replace", value = tip }
G.mkPanel = nil
local p3 = G.lastPanel
lockD = true
local before = { st.name, st.threat, st.status, st.text }
local se = errOf(tip.set, tip, { threat = 1, status = true })
ok(se ~= nil and se:find("^fn%.set: the game's enemy tooltip could not be filled %(Diffculty did not take") ~= nil, "a failed fill raises from set", se)
ok(st.name == before[1] and st.threat == before[2] and st.status == before[3] and st.text == before[4], "a failed set fill: the tip's values unchanged")
eq(p3.Status, before[3], "a failed set fill: the old values written back")
lockD = false
-- the default fill: SetTextPropertyByName, else direct assignment
KSLS.fail = true
local p4 = {}
F._deps.fill(p4, { name = "N", threat = 1, status = true, text = "T" })
ok(txt(p4, "Name") == "N" and txt(p4, "Description") == "T" and p4.Diffculty == 1 and p4.Status == true, "fill: direct assignment when SetTextPropertyByName fails")
-- core story 60: no status: Status is not written, the STATUS line is collapsed (a table panel has no live line: the
-- fill still succeeds, and one WARN is all a missing line costs)
local p5 = {}
local okNs, errNs = pcall(F._deps.fill, p5, { name = "N", threat = 1, status = nil, text = "T" })
ok(okNs and p5.Status == nil and txt(p5, "Name") == "N", "fill without a status: no Status written, no raise", errNs)
-- the line that can't be set: one WARN per Lua state, worded for hiding or for showing it again
do
    local warns = {}
    F.bind({ log = { warn = function(fmt, ...) warns[#warns + 1] = string.format(fmt, ...) end } })
    F._statusWarned = nil
    F._deps.fill({}, { name = "N", threat = 1, status = true, text = "T" })
    F._deps.fill({}, { name = "N", threat = 1, status = nil, text = "T" })
    ok(#warns == 1 and warns[1]:find("could not be shown again", 1, true) ~= nil, "a boolean status whose line can't be shown: one WARN (shown again)", warns[1])
    F._statusWarned = nil
    F._deps.fill({}, { name = "N", threat = 1, status = nil, text = "T" })
    ok(#warns == 2 and warns[2]:find("could not be hidden", 1, true) ~= nil, "no status, the line can't be hidden: the WARN says hidden", warns[2])
    F.bind(nil)
    F._statusWarned = nil
end
KSLS.fail = false
-- core story 60: the STATUS line's visibility. A live line (a userdata: a FILE handle whose shared metatable is
-- patched for this block only) records SetVisibility: 1 (Collapsed) without a status, 0 (Visible) for true and false,
-- and 0 once set{ status = true } reaches a no-status tip's live panel.
do
    local line = io.tmpfile()
    local mt = debug.getmetatable(line)
    local idx = mt.__index
    local vis = {}
    local FAKE = { [line] = { IsValid = function() return true end, SetVisibility = function(_, v) vis[#vis + 1] = v end } }
    -- story 30: fn.lua's isLive asks ui/common.lua C.alive (KismetSystemLibrary:IsValid in game); here the fake's own
    local CC = require("nucleus.ui.common")
    local prevAlive = CC.alive
    CC.alive = function(o) local f = FAKE[o] return f ~= nil and f.IsValid() == true and not f.dead end
    mt.__index = function(o, k)
        local f = FAKE[o]
        if f and f[k] then return f[k] end
        if type(idx) == "function" then return idx(o, k) end
        return idx[k]
    end
    local function panel() return { CostLabel_7 = { GetParent = function() return line end } } end
    local okL, errL = pcall(function()
        F._deps.fill(panel(), { name = "N", threat = 1, status = nil, text = "T" })
        eq(vis[#vis], 1, "STATUS line: no status collapses it (1)")
        F._deps.fill(panel(), { name = "N", threat = 1, status = true, text = "T" })
        eq(vis[#vis], 0, "STATUS line: status true shows it (0)")
        F._deps.fill(panel(), { name = "N", threat = 1, status = false, text = "T" })
        eq(vis[#vis], 0, "STATUS line: status false shows it (0)")
        local nt = A.enemyTooltip{ name = "NS" }
        G.mkPanel = panel
        A.intercept{ fn = "p", action = "replace", value = nt }
        G.mkPanel = nil
        eq(vis[#vis], 1, "STATUS line: a no-status tip's new panel has it collapsed (1)")
        nt:set{ status = true }
        eq(vis[#vis], 0, "STATUS line: set{ status = true } on a no-status tip's live panel shows it (0)")
        nt:free()
        -- story 30: a line whose address is valid (IsValid() true) but that the game destroyed (C.alive false): isLive
        -- refuses it, so no SetVisibility reaches it
        FAKE[line].dead = true
        local n0 = #vis
        pcall(F._deps.fill, panel(), { name = "N", threat = 1, status = true, text = "T" })
        eq(#vis, n0, "STATUS line: a dead line (IsValid() true, C.alive false) gets no SetVisibility")
        FAKE[line].dead = nil
    end)
    G.mkPanel = nil
    mt.__index = idx
    CC.alive = prevAlive
    line:close()
    ok(okL, "STATUS line cases ran", errL)
end

-- free: a freed tip is refused as a value and by set; a second free does nothing; its handle is freed
local hBefore = st.h
H.freed = {}
tip:free()
ok(st.freed == true and st.h == nil and H.freed[1] == hBefore, "free: marked freed and its handle freed")
eq(errOf(A.intercept, { fn = "p", action = "replace", value = tip }), "fn.intercept: value is a freed tip", "a freed tip as value")
eq(errOf(tip.set, tip, {}), "fn.set: tip is a freed tip", "set on a freed tip")
ok(pcall(tip.free, tip), "a second free is a no-op")
eq(#H.freed, 1, "a second free frees nothing more")
eq(errOf(tip.free, tip, 1), "fn.free: expected no arguments, got 1", "free(1)")
eq(errOf(tip.free, 5), "fn.free: expected tip:free() on a tip from fn.enemyTooltip, got 5", "free on a non-tip")

-- a tip dropped without free: its __gc frees its handle
do
    local h
    do
        local lost = A.enemyTooltip{}
        A.intercept{ fn = "p", action = "replace", value = lost }
        h = T(lost).h
    end
    ok(h ~= nil and H.live[h] ~= nil, "gc: the dropped tip had a live handle")
    H.freed = {}
    collectgarbage("collect"); collectgarbage("collect")
    local freed = false
    for _, x in ipairs(H.freed) do if x == h then freed = true end end
    ok(freed and H.live[h] == nil, "gc: a tip dropped without free frees its handle")
end

print(string.format("fn_test: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
