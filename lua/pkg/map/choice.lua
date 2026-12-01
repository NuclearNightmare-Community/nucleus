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
--      V8.3 then calls NNPartyTravelLibrary::OpenHostedMap with the stock map) post-hook: if the noted option is one
--      of our maps' names (an exact match against the local list only: nothing from another player is used) and was
--      seen within the last 30 s, GameplayStatics:OpenLevel(<game instance>, FName(level), true, "listen") replaces that
--      travel. "listen" is the options argument, never part of the FName.
-- Stock choices are never touched: no map selected, no hook effect. Every callback body runs under pcall.
--
--   M.pick(maps, selected)  -> entry | nil          the map whose shown name is exactly `selected`; never raises
--   M.missing(maps, items)  -> names | nil, why     the map names to add to a picker holding `items` (a list of
--                                                   strings); nil when the stock four aren't all there yet
--   M.start(env) / M.stop() env: { log, maps, ref, deref, free, now (os.time) }; start returns true when armed
local BASE = (...):gsub("%.map%.choice$", "")
local MODS = require(BASE .. ".map.mods")
local M = {}

M.SCREEN_CLASS = "/Game/Graphics/MainMenu/CreateServer.CreateServer_C"
M.PICKER = "MultipleSelectBox_12"
M.GI_ONSUCCESS = "/Game/FirstPerson/Blueprints/BP_GameInstance.BP_GameInstance_C:OnSuccess_5B454E1C4A792BF1DF20F7BB4293EFD5"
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

local S = { started = false, maps = nil, cur = nil, loop = nil, selected = nil, seenAt = 0, hookKey = nil, added = 0, travelled = 0 }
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

-- One tick on the current screen: add the options once, note the selection. Returns true when the screen is gone.
function M._tick()
    local cur = S.cur
    if not cur then return true end
    local w = ENV.deref(cur.h)
    if w == nil or not alive(w) then
        pcall(ENV.free, cur.h)
        S.cur = nil
        return true
    end
    local okP, picker = pcall(function() return w[M.PICKER] end)
    if not (okP and picker ~= nil and alive(picker)) then return false end -- not constructed yet
    -- Every tick, idempotently: if the game rebuilds the picker's Items after our add, the names are added again.
    local items = M._itemsOf(picker)
    if items then
        local names, why = M.missing(S.maps, items)
        if names and #names > 0 then
            for _, n in ipairs(names) do
                local okA, errA = pcall(function() picker:AddOption(n, {}) end)
                if okA then S.added = S.added + 1
                else ENV.log.warn("MAPCHOICE adding '%s' to Create World's MAP choice failed: %s", n, tostring(errA):match("^[^\n]*")) end
            end
            local after = M._itemsOf(picker)
            if not cur.logged then
                cur.logged = true
                ENV.log.info("MAPCHOICE Create World's MAP choice: %d map mod(s) added after the stock maps (now %s option(s))", #names, after and #after or "?")
            end
        elseif not names then
            cur.ticks = (cur.ticks or 0) + 1
            if not cur.warned and cur.ticks > 40 then
                cur.warned = true
                ENV.log.warn("MAPCHOICE the MAP choice still isn't complete after 10 s (%s); no map mod listed on this screen", tostring(why))
            end
        end
    end
    local sel = M._selectedOf(picker)
    if sel ~= nil then S.selected, S.seenAt = sel, now() end
    return false
end

local function startLoop()
    if S.loop then return end
    local ok, h = pcall(LoopInGameThreadWithDelay, M.TICK_MS, function()
        local okT, done = pcall(M._tick)
        if not okT then
            ENV.log.warn("MAPCHOICE tick failed: %s", tostring(done):match("^[^\n]*"))
            S.cur, S.loop = nil, nil
            return true
        end
        if done then S.loop = nil end
        return done == true
    end)
    if ok then S.loop = h or true
    else ENV.log.warn("MAPCHOICE the screen loop could not start: %s; no map mod listed", tostring(h):match("^[^\n]*")) end
end

-- The create-session success post-hook body (game thread).
function M._onSuccess(openLevel)
    local sel, at = S.selected, S.seenAt
    if sel == nil or now() - at > M.SEEN_WINDOW_S or now() - at < 0 then return false end
    local entry = M.pick(S.maps, sel)
    S.selected = nil -- one use
    if not entry then return false end
    ENV.log.info("MAPCHOICE the session was created on map mod '%s' (%s): opening its level with listen", entry.name, entry.folder)
    local ok, err = pcall(openLevel, entry)
    if not ok then
        ENV.log.error("MAPCHOICE opening %s failed: %s", entry.level, tostring(err):match("^[^\n]*"))
        return false
    end
    S.travelled = S.travelled + 1
    return true
end

local function openLevelReal(entry)
    local g = FindFirstOf("BP_GameInstance_C")
    if not alive(g) then error("no game instance", 0) end
    local gsl = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    gsl:OpenLevel(g, FName(entry.level), true, "listen")
end

-- Hooks the create-session success once per function object (a class reload makes a new one).
local function hookSuccess()
    local fn = StaticFindObject(M.GI_ONSUCCESS)
    if not alive(fn) then return end
    local okA, key = pcall(function() return tostring(fn:GetAddress()) end)
    if not okA or S.hookKey == key then return end
    local ok, err = pcall(RegisterHook, M.GI_ONSUCCESS, function() end, function()
        local okH, errH = pcall(M._onSuccess, ENV.openLevel or openLevelReal)
        if not okH then ENV.log.error("MAPCHOICE success hook failed: %s", tostring(errH):match("^[^\n]*")) end
    end)
    if ok then S.hookKey = key; ENV.log.info("MAPCHOICE hooked the game instance's create-session success")
    else ENV.log.warn("MAPCHOICE could not hook the create-session success: %s; a map mod can't be opened", tostring(err):match("^[^\n]*")) end
end

-- A new Create World screen (from NotifyOnNewObject; game thread).
function M._onScreen(obj)
    if S.cur then pcall(ENV.free, S.cur.h) S.cur = nil end
    local h = ENV.ref(obj)
    S.cur = { h = h }
    S.selected = nil
    pcall(hookSuccess)
    startLoop()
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
    local names = {}
    for _, e in ipairs(env.maps) do names[#names + 1] = e.name end
    env.log.info("MAPCHOICE %d map mod(s) will be listed in Create World: %s", #env.maps, table.concat(names, ", "))
    return true
end

function M.stop()
    if S.loop and S.loop ~= true then pcall(CancelDelayedAction, S.loop) end
    S.loop = nil
    if S.cur and ENV then pcall(ENV.free, S.cur.h) end
    S.cur, S.selected = nil, nil
end

return M
