-- core.fn (core story 43, CAP-13): cancel or replace a game function, over core's native function interception
-- (native/src/intercept.cpp; README "Function interception"). Runs in the dependent's own Lua state; each mod has its
-- own copy. Holds no UObject: target and value become weak handles for the duration of one native call, and the
-- object an onCall hears about travels to the next frame as a handle.
--
--   intercept{ fn = <allowlisted path>, target = <UObject|nil>, action = "skip"|"replace", value = <UObject|nil>,
--              onCall = <function(obj)|nil> } -> id
--       A rule on one target object (nil: any instance). skip: the game's function doesn't run (a function that returns
--       an object returns nil). replace: it doesn't run and returns value. The same mod and the same (fn, target)
--       replace that mod's rule and keep its id. onCall(obj) runs on the next frame after each call the rule applied
--       to (not after a call runOriginal let through), under pcall, with the object called on (never if it is gone).
--   release(id) -> boolean      true: released; false: no such rule. Another mod's rule raises.
--   runOriginal(id, f, ...)     suspends the rule, calls f(...) under pcall, resumes it, then returns f's results or
--                               raises f's error again. The game's function runs for every call f makes.
--   list() -> { { id, mod, fn, target, action, seen, applied, suspended } ... }   every mod's rules
-- Errors are raised as "fn.<op>: <problem>". intercept, release and runOriginal: game thread only; list: any thread
-- (<Core>_FnList touches no UObject).
--
-- onCall: one RegisterHook post-hook per function path per Lua state, registered at most once. The hook returns
-- nothing, so it never overwrites the result. It acts only while this state owns a rule on that function whose
-- applied count went up during the call (read from <Core>_FnList), so it stays silent for other mods' rules and for
-- calls let through. Inside a hook or a dependent callback (story 37) no hook is registered: that waits for the next
-- game-thread frame.
--
-- Core story 48: the game's enemy tooltip panel (W_ToolTip_EnemySelect_C) as a replacement value, through a tip:
--   enemyTooltip{ name = <string, 0..128 bytes>, threat = <integer 0..3 (EDiffculty)>, status = <boolean>,
--                 text = <string, 0..1024 bytes; "\n" breaks a line> } -> tip
--       Plain data in this Lua state; makes no widget and loads nothing. A key left out starts as "", 2, nil, "".
--       Core story 60 (CGS story 21, feature fn.enemyTooltip.optionalStatus): status left out (nil) shows no STATUS
--       line (the panel's CostLabel_7 line, HorizontalBox_2, is collapsed); a boolean shows it as before. set with a
--       boolean shows the line again.
--   intercept{ ..., action = "replace", value = tip }
--       A tip is taken wherever a UObject value is. Core makes the game's panel for it (WidgetBlueprintLibrary:Create
--       with the rule's target, else the game instance, as the world context: its outer is the game instance), writes
--       the four fields and passes it to the native as an ordinary value; the tip keeps only a weak handle to it. While
--       that panel is alive (a rule holds it), the same panel is passed again; once it is gone, a new one is made with
--       the tip's current values. The class is loaded through core's asset cache; inside a hook or a dependent callback
--       (story 37: no asset load there) it is taken from the cache, else by one StaticFindObject, and a miss is refused.
--   tip:set{ name, threat, status, text }   every key optional; merged all or nothing. A live panel is written at
--       once (its labels are bindings, redrawn on the next paint), so the rules holding it show the new values without
--       being installed again.
--   tip:free()    frees the tip's handle; a freed tip is refused as a value and by set. Rules already holding its panel
--       keep it until they are released. A second free does nothing.
-- enemyTooltip, set and free: game thread only. Errors read "fn.enemyTooltip: ...", "fn.set: ...", "fn.free: ...".
-- Core never hands the panel out (only through the game's own call it replaces) and never logs the tip's strings.
local BASE = (...):gsub("%.fn$", "")
local V = require(BASE .. ".version")
local refm = require(BASE .. ".ref")

local NAME = V.name
local F = {}
---@class Nucleus.Fn
local API = {}
F.API = API

-- Seams (the unit tests replace them): hook registration, next-frame scheduling, the dependent-callback guard, and
-- "inside a hook" (core.ui's flag when the UI helpers are loaded).
local function uiCommon()
    local ok, C = pcall(require, BASE .. ".ui.common")
    return ok and C or nil
end
F._deps = {
    registerHook = function(path, cb) return RegisterHook(path, cb) end,
    schedule = function(ms, cb) return ExecuteInGameThreadWithDelay(ms, cb) end,
    inHook = function()
        local okX, X = pcall(require, BASE .. ".ui.text")
        if okX and type(X) == "table" and type(X._inHook) == "function" then return X._inHook() == true end
        local C = uiCommon()
        return C ~= nil and (C.inDispatch or 0) > 0
    end,
    callDependent = function(fn, ...)
        local C = uiCommon()
        if C and type(C.callDependent) == "function" then return C.callDependent(fn, ...) end
        return pcall(fn, ...)
    end,
    ref = refm.ref, deref = refm.deref, free = refm.free,
}

-- ---- core story 48: the seams of the enemy-tooltip panel (the game side; the unit tests replace them)
-- UI design system story 30: alive, not only a valid address (ui/common.lua C.alive: KismetSystemLibrary:IsValid as a
-- UFunction); the panel is the game's, and one the game destroyed must not be touched.
local function isLive(o)
    if type(o) ~= "userdata" then return false end
    local ok, yes = pcall(function() return require(BASE .. ".ui.common").alive(o) end)
    return ok and yes == true
end
local function enemyTipSpec()
    return require(BASE .. ".ui.theme").themes.nightmare.enemyTooltipWidget
end
local KSL_CDO = "/Script/Engine.Default__KismetSystemLibrary"
-- The asset cache's lookup (ui/assets.lua; cachedOnly: no load), or nil and why.
F._deps.assetGet = function(key, cachedOnly)
    return require(BASE .. ".ui.assets").get(key, cachedOnly)
end
-- One StaticFindObject: the object, or nil (a miss scans every object, so it is made at most once per call).
F._deps.find = function(path)
    local o = StaticFindObject(path)
    return isLive(o) and o or nil
end
-- A new panel of class cls: WidgetBlueprintLibrary:Create(<ctx, else the game instance>, cls, <the local player
-- controller or nil>). UE 5.6 gives every widget made this way the game instance as its outer (UserWidget.cpp). Raises.
F._deps.create = function(ctx, cls)
    local world = isLive(ctx) and ctx or nil
    if not world then
        local e = FindFirstOf("GameEngine")
        local gi = isLive(e) and e.GameInstance or nil
        world = isLive(gi) and gi or nil
    end
    if not world then error("no game instance", 0) end
    local okP, pc = pcall(function()
        return StaticFindObject("/Script/Engine.Default__GameplayStatics"):GetPlayerController(world, 0)
    end)
    local owner = okP and isLive(pc) and pc or nil
    local w = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"):Create(world, cls, owner)
    if not isLive(w) then error("WidgetBlueprintLibrary:Create returned nothing", 0) end
    return w
end
-- Writes d's four fields into the panel and reads each back; raises on the first that doesn't take. The texts go
-- through KismetSystemLibrary:SetTextPropertyByName, else direct assignment (as ui/text.lua's applyHelp). The reason
-- names the field and sizes only, never the strings.
F._deps.fill = function(panel, d)
    local function text(prop, s)
        local ok = pcall(function() StaticFindObject(KSL_CDO):SetTextPropertyByName(panel, FName(prop), FText(s)) end)
        if not ok then panel[prop] = FText(s) end
        local okR, got = pcall(function() return panel[prop]:ToString() end)
        if not okR or got ~= s then
            error(string.format("%s did not take (%d bytes written, %s read back)", prop, #s, okR and (tostring(#tostring(got)) .. " bytes") or "nothing"), 0)
        end
    end
    text("Name", d.name)
    text("Description", d.text)
    panel.Diffculty = d.threat
    local th = panel.Diffculty
    if th ~= d.threat then error(string.format("Diffculty did not take (%d written, %s read back)", d.threat, tostring(th)), 0) end
    -- Core story 60: no status (nil) collapses the STATUS line (CostLabel_7's parent line, else the label itself);
    -- a boolean writes Status and shows the line (Visible, the widget's default).
    local want = d.status
    if want ~= nil then
        panel.Status = want
        local st = panel.Status
        if st ~= want then error(string.format("Status did not take (%s written, %s read back)", tostring(want), tostring(st)), 0) end
    end
    -- Not fatal: a panel without that line still shows the rest (one WARN per Lua state, hiding or showing; the watch
    -- list names it).
    local okV, errV = pcall(function()
        local lbl = panel.CostLabel_7
        local okP, line = pcall(function() return lbl:GetParent() end)
        local target = (okP and isLive(line)) and line or lbl
        if not isLive(target) then error("the STATUS line (CostLabel_7) is missing", 0) end
        target:SetVisibility(want == nil and 1 or 0) -- ESlateVisibility Collapsed / Visible
    end)
    if not okV and F._onStatusFail then F._onStatusFail(errV, want == nil) end
end

local S = {
    rules = {},   -- id -> { path, onCall, applied } (this state's own rules)
    hooked = {},  -- path -> true once its post-hook is registered
    pending = {}, -- path -> true while its registration waits for the next frame
    log = nil,
}

local PROBE = (1 << 53) - 1 -- a handle never issued: <Core>_Deref refuses it off the game thread, returns nil on it

local function native(suffix)
    local fn = _G[NAME .. suffix]
    if type(fn) ~= "function" then error(NAME .. "'s native part is not loaded (" .. NAME .. suffix .. " missing)", 0) end
    return fn
end

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
-- Core story 60: a STATUS line that could not be hidden or shown again (fill above): one WARN per Lua state.
F._onStatusFail = function(err, hide)
    if F._statusWarned then return end
    F._statusWarned = true
    if not S.log then return end
    if hide then S.log.warn("fn.enemyTooltip: the STATUS line could not be hidden (%s); it shows the game's status", firstLine(err))
    else S.log.warn("fn.enemyTooltip: the STATUS line could not be shown again (%s); the tip's status may not show", firstLine(err)) end
end

local function describe(v)
    local t = type(v)
    if t == "string" then
        local s = v:sub(1, 32):gsub("[^%w%p ]", "?")
        return string.format("'%s'%s", s, #v > 32 and "..." or "")
    end
    if t == "number" then return v ~= v and "NaN" or tostring(v) end
    return t
end

local function fail(op, fmt, ...)
    local ok, msg = pcall(string.format, fmt, ...)
    error("fn." .. op .. ": " .. (ok and msg or tostring(fmt)), 0)
end

-- A native's error as "fn.<op>: <problem>": the native's own "<Core>_<Native>: " prefix (or "<Core>_<Native> " before
-- "refused: ...") is dropped, so the problem reads the same from Lua and from the native.
local function rethrow(op, suffix, err)
    local msg = firstLine(err)
    local full = NAME .. suffix
    local at = msg:find(full, 1, true)
    if at then
        local rest = msg:sub(at + #full)
        if rest:sub(1, 2) == ": " then msg = rest:sub(3)
        elseif rest:sub(1, 1) == " " then msg = rest:sub(2) end
    end
    error("fn." .. op .. ": " .. msg, 0)
end

local function offGameThread()
    local ok, err = pcall(native("_Deref"), PROBE)
    return not ok and tostring(err):find("off the game thread", 1, true) ~= nil
end

local function enter(op)
    if offGameThread() then fail(op, "called off the game thread") end
end

-- ---------------------------------------------------------------- list

local LINE = "^id=(%d+) mod=(.-) fn=(%S+) target=(.-) action=(%a+) seen=(%d+) applied=(%d+) suspended=(%a+)$"

-- parse(text) -> list of rule tables; a line that doesn't match (or holds an impossible value) is skipped.
function F._parse(text)
    local out = {}
    if type(text) ~= "string" then return out end
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        local id, mod, fn, target, action, seen, applied, susp = line:match(LINE)
        if id and (action == "skip" or action == "replace") and (susp == "true" or susp == "false") and mod ~= "" and target ~= "" then
            out[#out + 1] = {
                id = math.tointeger(tonumber(id)), mod = mod, fn = fn, target = target, action = action,
                seen = math.tointeger(tonumber(seen)), applied = math.tointeger(tonumber(applied)), suspended = susp == "true",
            }
        end
    end
    return out
end

local function rawList()
    return F._parse(native("_FnList")())
end

---One interception rule
---@class Nucleus.FnRule
---@field id integer the rule's id
---@field mod string the mod that owns it
---@field fn string the intercepted function's path
---@field target string the rule's target as core reports it
---@field action "skip"|"replace"
---@field seen integer calls of the function seen
---@field applied integer calls the rule was applied to
---@field suspended boolean true while runOriginal holds the rule

---Lists every mod's rules (any thread).
---@return Nucleus.FnRule[] rules every rule
---@since 0.18.0
---@param ... any ignored; extra arguments raise
function API.list(...)
    if select("#", ...) ~= 0 then fail("list", "expected 0 arguments, got %d", select("#", ...)) end
    local ok, r = pcall(rawList)
    if not ok then rethrow("list", "_FnList", r) end
    return r
end

local function appliedOf(id)
    for _, r in ipairs(rawList()) do
        if r.id == id then return r.applied end
    end
    return nil
end

-- ---------------------------------------------------------------- onCall

-- Runs inside the game's call (a UE4SS post-hook): no UObject is kept; the object goes to the next frame as a handle.
local function dispatch(path, ctx)
    local mine
    for id, r in pairs(S.rules) do
        if r.path == path and r.onCall then mine = mine or {}; mine[#mine + 1] = id end
    end
    if not mine then return end
    local now = {}
    for _, r in ipairs(rawList()) do now[r.id] = r.applied end
    local fire
    for _, id in ipairs(mine) do
        local r = S.rules[id]
        local a = now[id]
        if a and r.applied and a > r.applied then fire = fire or {}; fire[#fire + 1] = r.onCall end
        if a then r.applied = a else S.rules[id] = nil end -- not in FnList: dropped with its target or function
    end
    if not fire then return end
    local obj = ctx:get()
    local h = F._deps.ref(obj)
    local okS, errS = pcall(F._deps.schedule, 1, function()
        local okD, o = pcall(F._deps.deref, h)
        if okD and o ~= nil then
            for _, cb in ipairs(fire) do
                local okC, errC = F._deps.callDependent(cb, o)
                if not okC and S.log then S.log.warn("fn onCall threw: %s", firstLine(errC)) end
            end
        end
        pcall(F._deps.free, h)
    end)
    if not okS then
        pcall(F._deps.free, h)
        if S.log then S.log.warn("fn onCall could not be scheduled: %s", firstLine(errS)) end
    end
end

local function hookFor(path)
    return function(ctx)
        local ok, err = pcall(dispatch, path, ctx)
        if not ok and S.log then S.log.warn("fn onCall dispatch for %s failed: %s", path, firstLine(err)) end
        -- nothing returned: the result of the call stays as it is
    end
end

local function register(path)
    if S.hooked[path] then return true end
    local ok, err = pcall(F._deps.registerHook, path, hookFor(path))
    if ok then
        S.hooked[path] = true
        S.pending[path] = nil
        return true
    end
    if S.log then S.log.warn("fn onCall: RegisterHook(%s) failed: %s", path, firstLine(err)) end
    return false
end

local function ensureHook(path)
    if S.hooked[path] or S.pending[path] then return end
    if not F._deps.inHook() then register(path) return end
    -- Story 37: never inside a hook or a dependent callback; the next game-thread frame registers it.
    S.pending[path] = true
    local ok, err = pcall(F._deps.schedule, 1, function()
        local okR, errR = pcall(register, path)
        if not okR and S.log then S.log.warn("fn onCall: registering the hook for %s failed: %s", path, firstLine(errR)) end
        S.pending[path] = nil
    end)
    if not ok then
        S.pending[path] = nil
        if S.log then S.log.warn("fn onCall: the hook for %s could not be scheduled: %s", path, firstLine(err)) end
    end
end

-- ---------------------------------------------------------------- enemy tooltip tips (core story 48)

local TIP_KEYS = { name = true, threat = true, status = true, text = true }
local TIP_KEYLIST = "name, threat, status, text"
local NAME_MAX, TEXT_MAX = 128, 1024
-- tip -> { name, threat, status, text, h = <weak handle to its panel or nil>, freed }. The tip itself is an empty
-- table: its data stays here, so a dependent can't change it past set's checks.
local TIPS = setmetatable({}, { __mode = "k" })
local TIP = {}
local TIP_MT = {
    __index = TIP,
    __metatable = false,
    __tostring = function() return "core.fn tip" end,
    -- A tip dropped without free: its handle goes with it (<Core>_RefFree touches no UObject; any thread).
    __gc = function(t)
        local st = TIPS[t]
        if st and st.h then pcall(F._deps.free, st.h); st.h = nil end
    end,
}

-- The given keys of opts, checked; raises "fn.<op>: ..." on the first problem (so nothing changes).
local function checkTip(op, opts)
    for k in pairs(opts) do
        if not TIP_KEYS[k] then fail(op, "unknown key %s (%s)", describe(k), TIP_KEYLIST) end
    end
    local name, threat, status, text = opts.name, opts.threat, opts.status, opts.text
    if name ~= nil then
        if type(name) ~= "string" then fail(op, "name must be a string (0..%d bytes), got %s", NAME_MAX, describe(name)) end
        if #name > NAME_MAX then fail(op, "name is %d bytes (at most %d)", #name, NAME_MAX) end
    end
    local th
    if threat ~= nil then
        th = type(threat) == "number" and math.tointeger(threat) or nil
        if th == nil or th < 0 or th > 3 then fail(op, "threat must be an integer 0..3, got %s", describe(threat)) end
    end
    if status ~= nil and type(status) ~= "boolean" then fail(op, "status must be a boolean, got %s", describe(status)) end
    if text ~= nil then
        if type(text) ~= "string" then fail(op, "text must be a string (0..%d bytes), got %s", TEXT_MAX, describe(text)) end
        if #text > TEXT_MAX then fail(op, "text is %d bytes (at most %d)", #text, TEXT_MAX) end
    end
    return { name = name, threat = th, status = status, text = text }
end

---A tip for the game's enemy tooltip panel: plain data, usable as intercept's value. Its methods are set and free.
---@class Nucleus.FnTip
---@field set fun(self: Nucleus.FnTip, opts: Nucleus.FnTipOpts) merges any of name, threat, status, text (all or nothing); a live panel is written at once (game thread; refuses a freed tip)
---@field free fun(self: Nucleus.FnTip) frees the tip's handle (a second free does nothing; game thread)

---Fields of the enemy tooltip; for enemyTooltip a key left out starts as "", 2, nil and "", for tip:set it keeps its value.
---@class Nucleus.FnTipOpts
---@field name? string the enemy's name, 0 to 128 bytes
---@field threat? integer 0 to 3 (EDiffculty)
---@field status? boolean true shows the STATUS line, false hides its text; nil (left out) shows no STATUS line
---@field text? string 0 to 1024 bytes; "\n" breaks a line

---Makes a tip: plain data in this Lua state (no widget, nothing loaded); pass it as intercept's value for
---W_ToolTip_EnemySelect_C. Game thread only.
---@param opts Nucleus.FnTipOpts the tip's fields
---@return Nucleus.FnTip tip the tip
---@since 0.31.0
---@param ... any ignored; extra arguments raise
function API.enemyTooltip(...)
    local n = select("#", ...)
    if n ~= 1 then fail("enemyTooltip", "expected 1 argument (a table { %s }), got %d", TIP_KEYLIST, n) end
    local opts = ...
    if type(opts) ~= "table" then fail("enemyTooltip", "expected a table { %s }, got %s", TIP_KEYLIST, describe(opts)) end
    local v = checkTip("enemyTooltip", opts)
    enter("enemyTooltip")
    local t = setmetatable({}, TIP_MT)
    TIPS[t] = {
        name = v.name or "", threat = v.threat or 2, text = v.text or "",
        status = v.status, -- core story 60: left out (nil): no STATUS line
        h = nil, freed = false,
    }
    return t
end

-- The tip's panel while it is alive, else nil (its handle freed).
local function livePanel(st)
    if not st.h then return nil end
    local ok, o = pcall(F._deps.deref, st.h)
    if ok and o ~= nil then return o end
    pcall(F._deps.free, st.h)
    st.h = nil
    return nil
end

-- The panel's class: core's asset cache (a load outside hooks); inside a hook or a dependent callback the cache only,
-- then one StaticFindObject of the class path. Raises the not-loaded error.
local function tipClass(op)
    local spec = enemyTipSpec()
    local inHook = F._deps.inHook() == true
    local okG, cls, why = pcall(F._deps.assetGet, "cls:enemytip", inHook)
    if okG and cls ~= nil then return cls end
    -- GetAsset itself found nothing ("missing", outside a hook): a StaticFindObject would only miss as well.
    if inHook or not okG or why ~= "missing" then
        local okF, o = pcall(F._deps.find, spec.pkg .. "." .. spec.name)
        if okF and o ~= nil then return o end
    end
    fail(op, "the game's enemy tooltip (%s) is not loaded (open the screen that uses it first)", spec.name)
end

-- The UObject to pass for a tip: its live panel, else a new one made, filled and weakly kept. Raises "fn.<op>: ...".
local function resolveTip(op, st, target)
    local p = livePanel(st)
    if p then return p end
    local cls = tipClass(op)
    local okC, w = pcall(F._deps.create, target, cls)
    if not okC then fail(op, "the game's enemy tooltip could not be made (%s)", firstLine(w)) end
    local okF, errF = pcall(F._deps.fill, w, st)
    if not okF then fail(op, "the game's enemy tooltip could not be filled (%s)", firstLine(errF)) end
    local okR, h = pcall(F._deps.ref, w)
    if okR then st.h = h end
    return w
end

function TIP.set(self, ...)
    local st = TIPS[self]
    if not st then fail("set", "expected tip:set{ ... } on a tip from fn.enemyTooltip, got %s", describe(self)) end
    if st.freed then fail("set", "tip is a freed tip") end
    local n = select("#", ...)
    if n ~= 1 then fail("set", "expected 1 argument (a table with any of %s), got %d", TIP_KEYLIST, n) end
    local opts = ...
    if type(opts) ~= "table" then fail("set", "expected a table with any of { %s }, got %s", TIP_KEYLIST, describe(opts)) end
    local v = checkTip("set", opts)
    enter("set")
    local new = {
        name = v.name == nil and st.name or v.name,
        threat = v.threat == nil and st.threat or v.threat,
        text = v.text == nil and st.text or v.text,
    }
    if v.status == nil then new.status = st.status else new.status = v.status end
    local p = livePanel(st)
    if p then
        local okF, errF = pcall(F._deps.fill, p, new)
        if not okF then
            pcall(F._deps.fill, p, st) -- all or nothing: the old values back
            fail("set", "the game's enemy tooltip could not be filled (%s)", firstLine(errF))
        end
    end
    st.name, st.threat, st.status, st.text = new.name, new.threat, new.status, new.text
end

function TIP.free(self, ...)
    local st = TIPS[self]
    if not st then fail("free", "expected tip:free() on a tip from fn.enemyTooltip, got %s", describe(self)) end
    local n = select("#", ...)
    if n ~= 0 then fail("free", "expected no arguments, got %d", n) end
    enter("free")
    if st.freed then return end
    st.freed = true
    if st.h then pcall(F._deps.free, st.h); st.h = nil end
end

-- ---------------------------------------------------------------- intercept, release, runOriginal

local KEYS = { fn = true, target = true, action = true, value = true, onCall = true }

---@class Nucleus.FnInterceptOpts
---@field fn string an allowlisted function path
---@field target? userdata the object to intercept on (nil: any instance)
---@field action "skip"|"replace" skip: the game's function doesn't run (a function that returns an object returns nil); replace: it doesn't run and returns value
---@field value? userdata|Nucleus.FnTip the object returned by a replace (a UObject, or a tip from enemyTooltip)
---@field onCall? fun(obj: userdata) runs on the next frame after each call the rule applied to, under pcall, with the object called on

---Cancels or replaces a game function. The same mod and (fn, target) replace that mod's rule and keep its id. Game thread only; raises "fn.intercept: ...".
---@param opts Nucleus.FnInterceptOpts the rule
---@return integer id the rule's id
---@since 0.18.0
---@param ... any ignored; extra arguments raise
function API.intercept(opts, ...)
    if select("#", ...) ~= 0 then fail("intercept", "expected 1 argument (a table), got %d", 1 + select("#", ...)) end
    if type(opts) ~= "table" then fail("intercept", "expected a table { fn, target, action, value, onCall }, got %s", describe(opts)) end
    for k in pairs(opts) do
        if not KEYS[k] then fail("intercept", "unknown key %s (fn, target, action, value, onCall)", describe(k)) end
    end
    local path, target, action, value, onCall = opts.fn, opts.target, opts.action, opts.value, opts.onCall
    if type(path) ~= "string" then fail("intercept", "fn must be a string (an allowlisted function path), got %s", describe(path)) end
    if target ~= nil and type(target) ~= "userdata" then fail("intercept", "target must be a UObject or nil (any instance), got %s", describe(target)) end
    if type(action) ~= "string" then fail("intercept", "action must be 'skip' or 'replace', got %s", describe(action)) end
    local tipSt = type(value) == "table" and TIPS[value] or nil
    if value ~= nil and type(value) ~= "userdata" and not tipSt then fail("intercept", "value must be a UObject, a tip (fn.enemyTooltip) or nil, got %s", describe(value)) end
    if tipSt and tipSt.freed then fail("intercept", "value is a freed tip") end
    if onCall ~= nil and type(onCall) ~= "function" then fail("intercept", "onCall must be a function or nil, got %s", describe(onCall)) end
    enter("intercept")

    local th, vh
    if target ~= nil then
        local ok, h = pcall(F._deps.ref, target)
        if not ok then fail("intercept", "target is not a live UObject (%s)", firstLine(h)) end
        th = h
    end
    if tipSt then
        -- Core story 48: the tip's panel (made now if it is gone); a panel made for an intercept the native refuses
        -- is simply left unheld.
        local ok, p = pcall(resolveTip, "intercept", tipSt, target)
        if not ok then
            if th then pcall(F._deps.free, th) end
            error(p, 0)
        end
        value = p
    end
    if value ~= nil then
        local ok, h = pcall(F._deps.ref, value)
        if not ok then
            if th then pcall(F._deps.free, th) end
            fail("intercept", "value is not a live UObject (%s)", firstLine(h))
        end
        vh = h
    end
    local ok, id = pcall(native("_FnIntercept"), path, th or 0, action, vh)
    if th then pcall(F._deps.free, th) end
    if vh then pcall(F._deps.free, vh) end
    if not ok then rethrow("intercept", "_FnIntercept", id) end

    local okA, applied = pcall(appliedOf, id)
    S.rules[id] = { path = path, onCall = onCall, applied = okA and applied or 0 }
    if onCall then ensureHook(path) end
    return id
end

local function checkId(op, id)
    if math.type(id) ~= "integer" then fail(op, "id must be an integer (one intercept returned), got %s", describe(id)) end
end

---Releases one of this mod's rules (another mod's rule raises). Game thread only.
---@param id integer a rule id from intercept
---@return boolean released true when released; false when there was no such rule
---@since 0.18.0
---@param ... any ignored; extra arguments raise
function API.release(id, ...)
    if select("#", ...) ~= 0 then fail("release", "expected 1 argument (id), got %d", 1 + select("#", ...)) end
    checkId("release", id)
    enter("release")
    local ok, r = pcall(native("_FnRelease"), id)
    if not ok then rethrow("release", "_FnRelease", r) end
    S.rules[id] = nil -- released, or already gone (pruned with its target): either way no longer this state's
    return r == true
end

---Suspends a rule, calls f(...) under pcall, resumes the rule, then returns f's results or raises f's error again. The game's function runs for every call f makes. Game thread only.
---@param id integer a rule id from intercept
---@param f function the function to call while the rule is suspended
---@param ... any arguments for f
---@return any ... f's results
---@since 0.18.0
function API.runOriginal(id, f, ...)
    checkId("runOriginal", id)
    if type(f) ~= "function" then fail("runOriginal", "f must be a function, got %s", describe(f)) end
    enter("runOriginal")
    local suspend = native("_FnSuspend")
    local okS, errS = pcall(suspend, id, true)
    if not okS then rethrow("runOriginal", "_FnSuspend", errS) end
    local r = table.pack(pcall(f, ...))
    -- Resumed in every case; a rule f released meanwhile is simply gone.
    pcall(suspend, id, false)
    if not r[1] then error(r[2], 0) end
    return table.unpack(r, 2, r.n)
end

-- bind{ log }: the connecting mod's logger (onCall warnings). Called by client.connect.
function F.bind(api)
    S.log = api and api.log or nil
end

-- For unit tests only.
F._S = S
F._dispatch = dispatch
F._TIPS = TIPS -- core story 48

return F
