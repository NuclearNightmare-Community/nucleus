-- nucleus.map.choice: installed map mods in Create World's MAP choice, and the host's and solo travel (map mods v1
-- story 2, CAP-2). Core's own Lua state only; started from main.lua only when map.mods found a map mod, so with none
-- installed nothing is registered and nothing changes.
--
-- How it works (V8.3; Create World always creates a session, solo included):
--   1. A Create World screen (CreateServer_C) is learned from its creation (NotifyOnNewObject: a weak handle, never the
--      object). A 250 ms game-thread loop then runs while that screen is alive (it stops itself when the screen is gone).
--   2. Each tick, once the picker MultipleSelectBox_12 holds the game's four maps, the missing map names are added after
--      them with the picker's own AddOption (idempotent: a name already in Items is not added again). The game's handler
--      for a name it doesn't know does nothing (MapType keeps the player's last stock choice), so selecting ours is safe.
--   3. Each tick also notes the picker's SelectedOption (a plain string) and when it was seen.
--   4. The game instance's create-session success (BP_GameInstance_C:OnSuccess_5B454E..., hooked at each screen open;
--      V8.3 then calls NNPartyTravelLibrary::OpenHostedMap with the stock map): the pre-hook of that native call replaces
--      its map argument with the mod's level when the noted option is one of our maps' names (an exact match against the
--      local list only: nothing from another player is used) and was seen within the last 30 s, so the game's own
--      travel (party kept, listen) opens it. Fallback when the rewrite fails: the success post-hook calls
--      GameplayStatics:OpenLevel(<game instance>, FName(level), true, "listen"); "listen" is the options argument.
-- Stock choices are never touched: no map selected, no hook effect. Every callback body runs under pcall.
--
-- The end screen's Next Location (map service story 24): the game's end screens (EndGameUI*_C) create ONE
-- MapSelectButton_C, a MultipleSelectBox holding the four stock maps (preselected to the current one; its handler
-- broadcasts only for indexes 0-3, so an added option does nothing by itself). It is followed like Create World's picker
-- (a second screen slot, picker `MultipleSelectBox`): the names are added after the stock four and the selection is
-- noted. The host's Retry (the button exists for the host only) runs BP_GameInstance:TempReplaySystem, which calls the
-- same native OpenHostedMap with the stock map of the last stock choice; the pre-hook above swaps in the mod's level and
-- the game keeps the party. A client without the map mod is in Create World's case (the host travels the party). The
-- class may not be loaded when start runs, so main.lua calls M.arm() at each LoadMap until the registration took.
--
--   M.pick(maps, selected)  -> entry | nil          the map whose shown name is exactly `selected`; never raises
--   M.missing(maps, items)  -> names | nil, why     the map names to add to a picker holding `items` (a list of
--                                                   strings); nil when the stock four aren't all there yet
--   M.arm()                 registers the end screen's selector class (idempotent)
--   M.start(env) / M.stop() env: { log, maps, ref, deref, free, now (os.time) }; start returns true when armed
local BASE = (...):gsub("%.map%.choice$", "")
local MODS = require(BASE .. ".map.mods")
local M = {}

M.SCREEN_CLASS = "/Game/Graphics/MainMenu/CreateServer.CreateServer_C"
M.PICKER = "MultipleSelectBox_12"
M.END_CLASS = "/Game/Graphics/EndGame/MapSelectButton.MapSelectButton_C"
M.END_PICKER = "MultipleSelectBox"
M.GI_ONSUCCESS = "/Game/FirstPerson/Blueprints/BP_GameInstance.BP_GameInstance_C:OnSuccess_5B454E1C4A792BF1DF20F7BB4293EFD5"
M.OPEN_HOSTED = "/Script/NuclearNightmare.NNPartyTravelLibrary:OpenHostedMap"
M.TICK_MS = 250
M.SEEN_WINDOW_S = 30
M.MAX_ITEMS = 64

-- ---------------------------------------------------------------- pure
function M.pick(maps, selected)
    if type(maps) ~= "table" or type(selected) ~= "string" or #selected == 0 or #selected > 256 then return nil end
    for _, e in ipairs(maps) do
        if type(e) == "table" and e.name == selected then return e end
    end
    return nil
end

function M.missing(maps, items)
    if type(maps) ~= "table" or type(items) ~= "table" then return nil, "no list" end
    local have = {}
    for _, it in ipairs(items) do if type(it) == "string" then have[it] = true end end
    for _, s in ipairs(MODS.STOCK) do
        if not have[s] then return nil, "the picker doesn't hold the stock map " .. s .. " yet" end
    end
    local out = {}
    for _, e in ipairs(maps) do
        if type(e) == "table" and type(e.name) == "string" and not have[e.name] then out[#out + 1] = e.name end
    end
    return out
end

-- ---------------------------------------------------------------- the game's objects (guarded; game thread)
local function text(v)
    if type(v) == "string" then return v end
    if type(v) == "userdata" or type(v) == "table" then -- UE4SS values are userdata; the unit tests' fakes are tables
        local ok, s = pcall(function() return v:ToString() end)
        if ok and type(s) == "string" then return s end
        local okG, g = pcall(function() return v:get() end)
        if okG then return text(g) end
    end
    return nil
end

-- The picker's Items as a list of strings (at most MAX_ITEMS), or nil.
function M._itemsOf(picker)
    local items = {}
    local ok = pcall(function()
        picker.Items:ForEach(function(_, el)
            if #items < M.MAX_ITEMS then items[#items + 1] = text(el) or "" end
        end)
    end)
    return ok and items or nil
end
function M._selectedOf(picker)
    local ok, v = pcall(function() return picker.SelectedOption end)
    return ok and text(v) or nil
end

local S = { started = false, maps = nil, cur = nil, loop = nil, endCur = nil, endLoop = nil, selected = nil, seenAt = 0, hookKeys = {}, warnedMissing = {}, locked = nil, added = 0, travelled = 0 }
M._S = S
local ENV

local function alive(o)
    if o == nil then return false end
    local ok, r = pcall(function()
        local fn = StaticFindObject("/Script/Engine.KismetSystemLibrary:IsValid")
        local cdo = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        return fn(cdo, o)
    end)
    return ok and r == true
end

local function now() return (ENV and ENV.now or os.time)() end

-- One tick on a followed screen: add the options once, note the selection. `key` is the slot in S ("cur": Create World,
-- "endCur": the end screen's selector), `pickerName` the widget's picker property. Returns true when the screen is gone.
local function tickScreen(key, pickerName)
    local cur = S[key]
    if not cur then return true end
    local w = ENV.deref(cur.h)
    if w == nil or not alive(w) then
        pcall(ENV.free, cur.h)
        S[key] = nil
        -- The end screen's Retry travels while the screen is alive, so a choice left on a screen that closed some other way
        -- (Return to lobby, a client leaving) is forgotten at once; Create World's is kept for the success hook's window.
        if key == "endCur" then S.selected = nil end
        return true
    end
    local okP, picker = pcall(function() return w[pickerName] end)
    if not (okP and picker ~= nil and alive(picker)) then return false end -- not constructed yet
    local where = key == "endCur" and "the end screen's Next Location" or "Create World's MAP choice"
    -- Every tick, idempotently: if the game rebuilds the picker's Items after our add, the names are added again.
    local items = M._itemsOf(picker)
    if items then
        local names, why = M.missing(S.maps, items)
        if names and #names > 0 then
            for _, n in ipairs(names) do
                local okA, errA = pcall(function() picker:AddOption(n, {}) end)
                if okA then S.added = S.added + 1
                else ENV.log.warn("MAPCHOICE adding '%s' to %s failed: %s", n, where, tostring(errA):match("^[^\n]*")) end
            end
            local after = M._itemsOf(picker)
            if not cur.logged then
                cur.logged = true
                ENV.log.info("MAPCHOICE %s: %d map mod(s) added after the stock maps (now %s option(s))", where, #names, after and #after or "?")
            end
        elseif not names then
            cur.ticks = (cur.ticks or 0) + 1
            if not cur.warned and cur.ticks > 40 then
                cur.warned = true
                ENV.log.warn("MAPCHOICE the MAP choice still isn't complete after 10 s (%s); no map mod listed on %s", tostring(why), where)
            end
        end
    end
    local sel = M._selectedOf(picker)
    if sel ~= nil then
        -- a selection a travel already used is not noted again while the picker still shows it (the screen outlives the call)
        if S.locked ~= nil and sel == S.locked then return false end
        S.locked = nil
        S.selected, S.seenAt = sel, now()
    end
    return false
end
function M._tick() return tickScreen("cur", M.PICKER) end

local function startLoop(key, loopKey, pickerName)
    if S[loopKey] then return end
    local ok, h = pcall(LoopInGameThreadWithDelay, M.TICK_MS, function()
        local okT, done = pcall(tickScreen, key, pickerName)
        if not okT then
            ENV.log.warn("MAPCHOICE tick failed: %s", tostring(done):match("^[^\n]*"))
            S[key], S[loopKey] = nil, nil
            return true
        end
        if done then S[loopKey] = nil end
        return done == true
    end)
    if ok then S[loopKey] = h or true
    else ENV.log.warn("MAPCHOICE the screen loop could not start: %s; no map mod listed", tostring(h):match("^[^\n]*")) end
end

-- The selected map mod's entry when its name was noted within the window (not consumed), else nil.
function M._peek()
    local sel, at = S.selected, S.seenAt
    if sel == nil or now() - at > M.SEEN_WINDOW_S or now() - at < 0 then return nil end
    return M.pick(S.maps, sel)
end

-- The create-session success post-hook body (game thread): the fallback travel. It runs after the game's own
-- OpenHostedMap, so it only matters when that call's pre-hook (below) did not rewrite the map.
function M._onSuccess(openLevel)
    ENV.log.info("MAPCHOICE create-session success: selected=%s, seen %s s ago", tostring(S.selected), S.selected and tostring(now() - S.seenAt) or "-")
    local entry = M._peek()
    if S.selected ~= nil then S.locked = S.selected end
    S.selected = nil -- one use
    if not entry then return false end
    ENV.log.warn("MAPCHOICE the session was created on map mod '%s' (%s) but the game's travel was not rewritten: opening its level with listen after it (the game may return to the menu first)", entry.name, entry.folder)
    local ok, err = pcall(openLevel, entry)
    if not ok then
        ENV.log.error("MAPCHOICE opening %s failed: %s", entry.level, tostring(err):match("^[^\n]*"))
        return false
    end
    S.travelled = S.travelled + 1
    return true
end

-- The OpenHostedMap pre-hook body (game thread): V8.3's create-session success calls the native
-- NNPartyTravelLibrary::OpenHostedMap(<stock map>), which keeps the party and listens by itself. When a map mod is
-- selected the map argument is replaced with the mod's level, so the game's own travel opens it (travelling on top of
-- that call with OpenLevel was undone by the game within seconds: back to the menu, then the stock map; run of
-- 2026-12-01). Returns true when the argument was rewritten.
function M._onOpenHosted(levelParam, rewrite)
    local entry = M._peek()
    if not entry then return false end
    local ok, err = pcall(rewrite, levelParam, entry)
    if not ok then
        ENV.log.warn("MAPCHOICE could not point the game's hosted-map travel at '%s' (%s): %s", entry.name, entry.level, tostring(err):match("^[^\n]*"))
        return false
    end
    S.locked, S.selected = S.selected, nil -- one use; the success hook then has nothing to do
    S.travelled = S.travelled + 1
    ENV.log.info("MAPCHOICE the session was created on map mod '%s' (%s): the game's hosted-map travel now opens %s", entry.name, entry.folder, entry.level)
    return true
end

local function openLevelReal(entry)
    local g = FindFirstOf("BP_GameInstance_C")
    if not alive(g) then error("no game instance", 0) end
    local gsl = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    gsl:OpenLevel(g, FName(entry.level), true, "listen")
end

-- Replaces OpenHostedMap's Level argument (a TSoftObjectPtr<UWorld>) with a soft reference to entry.level. The path is
-- built by the engine (KismetSystemLibrary:Conv_SoftObjPathToSoftObjRef, empty sub-path), never from anything a player sent.
local function rewriteReal(levelParam, entry)
    local pkg = entry.level
    local asset = pkg:match("([^/]+)$")
    if not asset then error("no asset name in the level path", 0) end
    local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local ref = ksl:Conv_SoftObjPathToSoftObjRef({ AssetPath = { PackageName = FName(pkg), AssetName = FName(asset) }, SubPathString = "" })
    levelParam:set(ref)
    -- read it back: the log line shows what the game will open
    local okR, back = pcall(function() return levelParam:get():GetObjectID():GetAssetPathName():ToString() end)
    ENV.log.info("MAPCHOICE OpenHostedMap's map is now %s", okR and tostring(back) or "(not readable)")
end

-- Hooks one function once per function object (a class reload makes a new one). The create-session success (the
-- Blueprint event) and the native OpenHostedMap it calls are both hooked: OpenHostedMap's pre-hook rewrites the map,
-- the event's post-hook is the fallback.
local function hookOne(path, what, pre, post)
    local fn = StaticFindObject(path)
    if not alive(fn) then
        if not S.warnedMissing[path] then
            S.warnedMissing[path] = true
            ENV.log.warn("MAPCHOICE %s is not loaded (%s); a map mod may not open", what, path)
        end
        return
    end
    local okA, key = pcall(function() return tostring(fn:GetAddress()) end)
    if not okA or S.hookKeys[path] == key then return end
    local ok, err = pcall(RegisterHook, path, pre, post)
    if ok then S.hookKeys[path] = key; ENV.log.info("MAPCHOICE hooked %s", what)
    else ENV.log.warn("MAPCHOICE could not hook %s: %s; a map mod may not open", what, tostring(err):match("^[^\n]*")) end
end
local function hookSuccess()
    hookOne(M.GI_ONSUCCESS, "the game instance's create-session success", function() end, function()
        local okH, errH = pcall(M._onSuccess, ENV.openLevel or openLevelReal)
        if not okH then ENV.log.error("MAPCHOICE success hook failed: %s", tostring(errH):match("^[^\n]*")) end
    end)
    hookOne(M.OPEN_HOSTED, "the game's hosted-map travel (OpenHostedMap)", function(self, ctx, level)
        local okH, errH = pcall(M._onOpenHosted, level, ENV.rewrite or rewriteReal)
        if not okH then ENV.log.error("MAPCHOICE hosted-map hook failed: %s", tostring(errH):match("^[^\n]*")) end
    end, function() end)
end
-- A new Create World screen (from NotifyOnNewObject; game thread).
function M._onScreen(obj)
    if S.cur then pcall(ENV.free, S.cur.h) S.cur = nil end
    local h = ENV.ref(obj)
    S.cur = { h = h }
    S.selected, S.locked = nil, nil
    pcall(hookSuccess)
    startLoop("cur", "loop", M.PICKER)
end
-- A new end screen's map selector (from NotifyOnNewObject; game thread).
function M._onEndScreen(obj)
    if S.endCur then pcall(ENV.free, S.endCur.h) S.endCur = nil end
    S.endCur = { h = ENV.ref(obj) }
    S.selected, S.locked = nil, nil
    pcall(hookSuccess)
    startLoop("endCur", "endLoop", M.END_PICKER)
end

-- Registers the end screen's selector class (idempotent). The class may not be loaded when start runs, so main.lua calls
-- this again at each LoadMap until it took. Returns true once registered.
function M.arm()
    if S.endArmed then return true end
    if not ENV then return false end
    local ok, err = pcall(NotifyOnNewObject, M.END_CLASS, function(obj)
        local okS, errS = pcall(function()
            local p = obj:GetFullName()
            if type(p) == "string" and p:find("Default__", 1, true) then return end
            M._onEndScreen(obj)
        end)
        if not okS then ENV.log.warn("MAPCHOICE an end screen could not be followed: %s", tostring(errS):match("^[^\n]*")) end
        return false
    end)
    if not ok then
        if not S.endWarned then
            S.endWarned = true
            ENV.log.warn("MAPCHOICE NotifyOnNewObject(%s) failed: %s; no map mod listed in the end screen yet (tried again at each map load)", M.END_CLASS, tostring(err):match("^[^\n]*"))
        end
        return false
    end
    S.endArmed = true
    ENV.log.info("MAPCHOICE %d map mod(s) will be listed in the end screen's Next Location", #S.maps)
    return true
end


function M.start(env)
    if S.started then return true end
    if type(env) ~= "table" or type(env.maps) ~= "table" or #env.maps == 0 or type(env.log) ~= "table" then return false end
    ENV = env
    S.maps = env.maps
    local ok, err = pcall(NotifyOnNewObject, M.SCREEN_CLASS, function(obj)
        local okS, errS = pcall(function()
            local p = obj:GetFullName()
            if type(p) == "string" and p:find("Default__", 1, true) then return end
            M._onScreen(obj)
        end)
        if not okS then env.log.warn("MAPCHOICE a Create World screen could not be followed: %s", tostring(errS):match("^[^\n]*")) end
        return false
    end)
    if not ok then
        env.log.warn("MAPCHOICE NotifyOnNewObject(%s) failed: %s; no map mod listed in Create World", M.SCREEN_CLASS, tostring(err):match("^[^\n]*"))
        return false
    end
    S.started = true
    M.arm()
    local names = {}
    for _, e in ipairs(env.maps) do names[#names + 1] = e.name end
    env.log.info("MAPCHOICE %d map mod(s) will be listed in Create World: %s", #env.maps, table.concat(names, ", "))
    return true
end

function M.stop()
    if S.loop and S.loop ~= true then pcall(CancelDelayedAction, S.loop) end
    if S.endLoop and S.endLoop ~= true then pcall(CancelDelayedAction, S.endLoop) end
    S.endLoop = nil
    S.loop = nil
    if S.cur and ENV then pcall(ENV.free, S.cur.h) end
    if S.endCur and ENV then pcall(ENV.free, S.endCur.h) end
    S.cur, S.endCur, S.selected, S.locked = nil, nil, nil, nil
end

return M
