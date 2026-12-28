-- Core's own Lua (api-contract.md, "Core's own start-up"): checks the native part, publishes state and version,
-- answers the Blueprint channel <Core>_Call, and loads its Blueprint class itself when BPModLoaderMod has not.
-- The name comes from this mod's folder (Mods/<Core>/Scripts/main.lua; the folder is mod.json "name", set by
-- build.ps1), so nothing here spells it.
local scriptDir = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)[/\\]")
local NAME = scriptDir:match("([^/\\]+)[/\\][Ss]cripts$")
local LOWER = NAME:lower()
local V = require(LOWER .. ".version")
local log = require(LOWER .. ".log").new(NAME)
local U = require(LOWER .. ".util")
U.bind(log)
local NATIVE = require(LOWER .. ".native")
-- Story 18: the feature names core.has answers for, listed in the READY line (a player's log shows what their core
-- supports). Loaded under pcall: a missing file costs the list, not the start-up.
local okFeat, FEAT = pcall(require, LOWER .. ".features")
-- The map service (lua/pkg/map/setup.lua, map service stories 5-9); loaded here, started in start().
local okMap, MAP = pcall(require, LOWER .. ".map.setup")
-- The map service's Journal map and area flags (lua/pkg/map/journalmap.lua, map service story 7, every machine);
-- driven from the same LoadMap post-hook.
local okJMap, JMAP = pcall(require, LOWER .. ".map.journalmap")
-- The settings service (lua/pkg/settings/store.lua, Mod Manager story 5): every mod's declared settings and their
-- values, reached through the channel ops settings-get and settings-set. Loaded here, started in start().
local okSet, SETTINGS = pcall(require, LOWER .. ".settings.store")
-- core.net's owner (lua/pkg/net/host.lua, core story 22): this machine's net state; spawns <Core>Net on the host, reads
-- it on a client, answers the channel op net-publish. Loaded here, started in start(), driven from the LoadMap hook.
local okNet, NET = pcall(require, LOWER .. ".net.host")
-- core.net's player presence (lua/pkg/net/players.lua, core story 23): this machine's mod list, the per-player
-- <Core>Presence actors on the host and the client's report; answers the channel ops net-mod and net-mod-off. Ticked
-- on story 22's loop and reset from the same LoadMap post-hook.
local okPl, PLAYERS = pcall(require, LOWER .. ".net.players")
-- core.world's owner (lua/pkg/world.lua, core story 84): one record per loaded world, published after the net role.
local okWorld, WORLD = pcall(require, LOWER .. ".world")
-- core.input's owner (lua/pkg/input/service.lua, core story 44): every dependent's controls in the game's Controls menu;
-- answers the channel ops input-control, input-release, input-state and input-list. Loaded here, started in start(),
-- ticked on its own loop and told of each map load from the LoadMap post-hook.
local okIn, INPUT = pcall(require, LOWER .. ".input.service")
-- Game update V8.3.3 story 44: the unverified-version policy (lua/pkg/unverified.lua is the pure decision table,
-- unverified/service.lua the service, unverified/game.lua the running game); answers the channel op unverified-check.
local okUv, UV = pcall(require, LOWER .. ".unverified.service")
local okUvG, UVG = pcall(require, LOWER .. ".unverified.game")
local uvReady = false
-- UI design system story 5 (CAP-8): the player's Theme setting on game screens no mod owns (lua/pkg/ui/game/look.lua):
-- with the setting on Nightmare or Nucleus and no owner published, core restyles Create World itself. Started once from
-- the LoadMap post-hook (game thread).
local okLook, LOOK = pcall(require, LOWER .. ".ui.game.look")
local lookStarted = false
-- Map mods v1 story 2 (CAP-2): installed map mods in Create World's MAP choice (lua/pkg/map/mods.lua scans, choice.lua lists and
-- travels). Scanned once, from the first LoadMap post-hook (game thread); started only when a map mod is installed and on.
local mapChoiceStarted, mapChoice = false, nil
-- Map mods v1 story 3 (CAP-3): the join check (lua/pkg/map/join.lua); nil until the module is started (it runs with no map mod installed too).
local mapJoin, mapJoinProbed = nil, false

local CLASS_PKG = "/Game/Mods/" .. NAME .. "/ModActor"
local CLASS = CLASS_PKG .. ".ModActor_C"
local CALL_FN = CLASS .. ":" .. NAME .. "_Call"
local MAX_REQUEST = 4096
local MAX_OP = 64

local state = "loading"
local function setState(s)
    state = s
    ModRef:SetSharedVariable(LOWER .. ".state", s)
end
setState("loading")
-- <core>.map: "ready" once the map service's setup is installed (DemoMapLoader then skips its own), else why not.
ModRef:SetSharedVariable(LOWER .. ".map", "loading")
-- <core>.map.setup (map service story 9, add-only): this machine's map setup, "none" | "pending <world>" | "done <world>"
-- | "failed <n> <world>"; the map service publishes it from here on (MAP.init's env.publish), and it stays "none" when
-- that service doesn't run (then <core>.map says why).
local SETUP_KEY = LOWER .. ".map.setup"
ModRef:SetSharedVariable(SETUP_KEY, "none")
local boot = (tonumber(ModRef:GetSharedVariable(LOWER .. ".boot")) or 0) + 1
ModRef:SetSharedVariable(LOWER .. ".boot", boot)
ModRef:SetSharedVariable(LOWER .. ".version", V.version)
-- <core>.settings.rev (Mod Manager story 5, add-only): +1 after every successful settings write; dependents poll it.
-- Starts at its previous value (a hot reload keeps it rising) or 0.
local REV_KEY = LOWER .. ".settings.rev"
local settingsRev = math.tointeger(ModRef:GetSharedVariable(REV_KEY)) or 0
ModRef:SetSharedVariable(REV_KEY, settingsRev)
local settingsReady = false
-- <core>.world (core story 84, add-only): "<n>|<role>|<map>", no world until the first map load and after OnUnload.
local worldReady = false
if okWorld then
    local okO, errO = pcall(WORLD.open, {
        log = log, get = function(k) return ModRef:GetSharedVariable(k) end, set = function(k, v) ModRef:SetSharedVariable(k, v) end,
    })
    worldReady = okO
    if not okO then log.error("world record could not start: %s; core.world has no map on this machine", U.firstLine(errO)) end
else
    log.error("world record did not load (%s); core.world has no map on this machine", U.firstLine(WORLD))
end
-- <core>.ui.theme (UI design system story 1, CAP-8, add-only): the player's Theme setting, core's own "theme" setting
-- ("auto" | "nightmare" | "polar-night"; mod.json). Published at start and after every settings write; every mod's core.ui
-- reads it when one of its windows opens (common.lua C.playerTheme; anything else there counts as auto, with one WARN).
-- The settings store already refuses a bad stored value (one WARN, the default auto).
local THEME_KEY = LOWER .. ".ui.theme"
local function coreSetting(key) -- one of core's own settings (a string); nil before the settings service runs
    if not settingsReady then return nil end
    local ok, desc = pcall(SETTINGS.describe, NAME) -- core's own folder under Mods/
    if ok and type(desc) == "table" and type(desc.settings) == "table" then
        for _, e in ipairs(desc.settings) do
            if e.key == key and type(e.value) == "string" then return e.value end
        end
    end
    return nil
end
local function coreBool(key) -- one of core's own bool settings; nil before the settings service runs
    if not settingsReady then return nil end
    local ok, desc = pcall(SETTINGS.describe, NAME)
    if ok and type(desc) == "table" and type(desc.settings) == "table" then
        for _, e in ipairs(desc.settings) do
            if e.key == key and type(e.value) == "boolean" then return e.value end
        end
    end
    return nil
end
local onSettingsWrite = function() end -- set once the unverified service runs (story 52: the Forget my answers setting)
local function publishTheme()
    local v = coreSetting("theme") or "auto"
    pcall(function() ModRef:SetSharedVariable(THEME_KEY, v) end)
end
local inputReady = false
local netReady = false
local playersReady = false
local hostModsTagger -- nil: not made yet (tried again every 20th call after a failure, logged once); host mod entries stay untagged meanwhile
local hostModsWait, hostModsLogged = 0, false
-- The current world's full name (a string, never the UObject), from the LoadMap post-hook: the settings service
-- refuses "menu" settings outside the title screen.
local currentWorld
local function worldName()
    if currentWorld then return currentWorld end
    local ok, name = pcall(function()
        local pc = FindFirstOf("PlayerController")
        if pc and pc:IsValid() then return pc:GetWorld():GetFullName() end
    end)
    return ok and name or nil
end

-- core.debug.stats (core story 65): counts only, kept in this one table. calls: channel requests that reached the hook
-- (the debug-slow reports from HUD ticks excluded); faults: channel handlers that threw (the native part's own caught
-- faults are added when read); slowTicks: HUD ticks over the limit, reported by each dependent's HUD through debug-slow.
local COUNTS = { calls = 0, faults = 0, slowTicks = 0 }
local MAX_COUNT = 9007199254740991 -- 2^53-1: a count stays an exact integer in any float round trip
local function bump(k) if COUNTS[k] < MAX_COUNT then COUNTS[k] = COUNTS[k] + 1 end end
-- "faults=<n> handles=<n> calls=<n> slowTicks=<n>[ nativeMissing=1]", no allocation beyond the reply string.
local function statsReply()
    local handles, nativeFaults, missing = 0, 0, " nativeMissing=1"
    local fn = _G[NAME .. "_DebugStats"]
    if type(fn) == "function" then
        local ok, h, f = pcall(fn)
        if ok and math.type(h) == "integer" and math.type(f) == "integer" and h >= 0 and f >= 0 then
            handles, nativeFaults, missing = h, f, ""
        end
    end
    return string.format("ok:faults=%d handles=%d calls=%d slowTicks=%d%s", math.min(COUNTS.faults + nativeFaults, MAX_COUNT), handles, COUNTS.calls, COUNTS.slowTicks, missing)
end

-- The request as a Lua string, or the raw value when it is not one (handle() then replies err:bad-request).
local function str(v)
    if type(v) == "string" then return v end
    if type(v) == "userdata" then
        local ok, s = pcall(function() return v:ToString() end)
        if ok and type(s) == "string" then return s end
    end
    return v
end

-- Echoes at most 64 printable bytes of untrusted text back into a reply or the log.
local quote = U.quote

-- The channel. Runs in core's Lua state on the caller's thread (callers must be on the game thread).
-- Requests come from any mod, so nothing in them is trusted: every malformed request gets a clean err: reply.
-- Request: <op> or <op>:<payload>, op = 1..64 of [A-Za-z0-9_-], at most MAX_REQUEST bytes in all.
local function handle(request)
    if type(request) ~= "string" then return "err:bad-request expected a string, got " .. type(request) end
    if #request > MAX_REQUEST then return string.format("err:too-long %d bytes, cap %d", #request, MAX_REQUEST) end
    if #request == 0 then return "err:bad-request empty request" end
    if state ~= "ready" then return "err:not-ready " .. state end
    local op = request:match("^([%w_%-]+):") or request:match("^([%w_%-]+)$")
    if not op then return "err:bad-request malformed request '" .. quote(request) .. "' (want <op> or <op>:<payload>)" end
    if #op > MAX_OP then return string.format("err:bad-request op is %d bytes, cap %d", #op, MAX_OP) end
    if op == "ping" then return string.format("ok:pong %s boot=%d", V.version, boot) end
    if op == "version" then return "ok:" .. V.version end
    -- Test-only, deprecated in favour of "version" (story 18 AC 8; deprecate.lua): answered like it, and the client logs
    -- one DEPRECATED line per dependent. Not public API.
    if op == "deprecated-test" then return "ok:" .. V.version end
    -- Core story 65: read-only counts (no payload), a HUD tick over its limit reported by a dependent, and a test-only op
    -- that throws so the fault count can be checked (not public API).
    if op == "debug-stats" then
        if #request > #op then return "err:bad-request debug-stats takes no payload" end
        return statsReply()
    end
    if op == "debug-slow" then
        if #request > #op then return "err:bad-request debug-slow takes no payload" end
        bump("slowTicks")
        return "ok:"
    end
    if op == "debug-fault-test" then error("debug-fault-test", 0) end
    -- Mod Manager story 5: the settings service. The payload is everything after "<op>:".
    if op == "settings-get" or op == "settings-set" then
        if not settingsReady then return "err:internal settings service not running" end
        local payload = #request > #op and request:sub(#op + 2) or nil
        return SETTINGS.op(op, payload)
    end
    -- Core story 22: core.net's publish (net/host.lua re-checks the payload, the role and the caps).
    if op == "net-publish" then
        if not netReady then return "err:internal net service not running" end
        local payload = #request > #op and request:sub(#op + 2) or nil
        return NET.op(payload)
    end
    -- Core story 23: a dependent's (id, version[, netCompat]) for presence, registered at connect and removed at unload;
    -- lobby sync story 1 adds an optional ";<scope>" (the host's mod list).
    if op == "net-mod" or op == "net-mod-off" then
        if not playersReady then return "err:internal presence service not running" end
        local payload = #request > #op and request:sub(#op + 2) or nil
        return PLAYERS.op(op, payload)
    end
    -- Core story 44: core.input (input/service.lua re-checks every field, the caps and the key classes).
    if op == "input-control" or op == "input-release" or op == "input-state" or op == "input-list" then
        if not inputReady then return "err:internal input service not running" end
        local payload = #request > #op and request:sub(#op + 2) or nil
        return INPUT.op(op, payload)
    end
    -- Game update V8.3.3 story 44: a dependent's connect asks whether the player's policy lets it run on this game.
    if op == "unverified-check" then
        if not uvReady then return "ok:run the unverified-version service is not running" end
        local payload = #request > #op and request:sub(#op + 2) or nil
        return UV.op(payload)
    end
    if op == "unverified-reset" then
        if not uvReady then return "err:internal unverified-version service not running" end
        local payload = #request > #op and request:sub(#op + 2) or nil
        return UV.reset(payload)
    end
    if op == "unverified-state" then
        if not uvReady then return "err:internal unverified-version service not running" end
        local payload = #request > #op and request:sub(#op + 2) or nil
        return UV.state(payload)
    end
    return "err:unknown-op " .. quote(op)
end

local hooked = false
local function hookChannel(reason)
    if hooked then return end
    local cls = StaticFindObject(CLASS)
    if not cls or not cls:IsValid() then return end
    hooked = true
    -- Blueprint functions get post-hooks only; the return value replaces <Core>_Call's ReturnValue. Everything,
    -- reading the parameter included, runs under pcall: no error may escape a hook callback.
    local ok, err = pcall(RegisterHook, CALL_FN, function(_, request)
        local okH, reply = pcall(function()
            local req = str(request:get())
            if req ~= "debug-slow" then bump("calls") end
            return handle(req)
        end)
        if not okH then
            bump("faults")
            reply = "err:internal " .. quote(reply)
            log.warn("CHANNEL request failed inside %s: %s", NAME, reply)
        end
        return reply
    end)
    if not ok then
        hooked = false
        log.error("CHANNEL could not hook %s: %s", CALL_FN, tostring(err))
        return
    end
    log.info("CHANNEL hooked %s (%s)", CALL_FN, reason)
end

-- Loads the class the way BPModLoaderMod does (LoadAsset can't: pak-only assets aren't in the asset registry).
local missingLogged = false
local function ensureClass()
    if StaticFindObject(CLASS) and StaticFindObject(CLASS):IsValid() then hookChannel("already loaded") return end
    local helpers = StaticFindObject("/Script/AssetRegistry.Default__AssetRegistryHelpers")
    local cls = helpers:GetAsset({ PackageName = FName(CLASS_PKG), AssetName = FName("ModActor_C") })
    if cls and cls:IsValid() then
        log.info("SELF_LOAD BPModLoaderMod had not loaded %s; %s loaded it itself", CLASS, NAME)
        hookChannel("self-load")
    elseif not missingLogged then
        missingLogged = true
        log.error("MISSING %s's Blueprint content is not installed: %s did not load. Is Content/Paks/LogicMods/%s.pak there (exact name, no _P)?", NAME, CLASS, NAME)
    end
end

local function start()
    local nativeVersion = _G[NAME .. "_NativeVersion"]
    if type(nativeVersion) ~= "function" then
        setState("failed: native part missing")
        log.error("native part is not loaded (Mods/%s/dlls/main.dll missing, failed to load, or %s disabled); %s does nothing.", NAME, NAME, NAME)
        return
    end
    local nv, nue = nativeVersion()
    if nv ~= V.version then
        setState("failed: native part " .. tostring(nv) .. " does not match Lua " .. V.version)
        log.error("native part %s does not match Lua part %s; reinstall %s. %s does nothing.", tostring(nv), V.version, NAME, NAME)
        return
    end
    -- The objectives natives (native/src/objectives.cpp; the map service fills intel task lists through them). Checked
    -- once; core still starts without them, only task lists can't be filled.
    local missingNatives = {}
    for _, suffix in ipairs({ "_SetObjectives", "_DescribeObjectives", "_SetTraitorTaskState" }) do
        if type(_G[NAME .. suffix]) ~= "function" then missingNatives[#missingNatives + 1] = NAME .. suffix end
    end
    if #missingNatives > 0 then
        log.error("objectives natives missing from the native part (%s); intel task lists can't be filled. Reinstall %s.", table.concat(missingNatives, ", "), NAME)
    end
    -- The restart natives (native/src/restart.cpp, core story 45). Checked once; without them core.restart answers
    -- nil, "native part missing" (lua/pkg/restart.lua), and a Restart now button stays hidden.
    local missingRestart = {}
    for _, suffix in ipairs({ "_RestartMode", "_RestartStart" }) do
        if type(_G[NAME .. suffix]) ~= "function" then missingRestart[#missingRestart + 1] = NAME .. suffix end
    end
    if #missingRestart > 0 then
        log.error("restart natives missing from the native part (%s); core.restart is unavailable. Reinstall %s.", table.concat(missingRestart, ", "), NAME)
    end
    -- The catalog natives (native/src/catalog.cpp, Mod Manager v2 story 2). Checked once; without them core.catalog
    -- answers nil, "native part missing" (lua/pkg/catalog.lua).
    local missingCatalog = {}
    for _, suffix in ipairs({ "_CatalogRefresh", "_CatalogDownload", "_CatalogPoll", "_CatalogStage", "_CatalogUnstage", "_CatalogList", "_CatalogPreview", "_CatalogAccept", "_CatalogRemove", "_CatalogInstalled" }) do
        if type(_G[NAME .. suffix]) ~= "function" then missingCatalog[#missingCatalog + 1] = NAME .. suffix end
    end
    if #missingCatalog > 0 then
        log.error("catalog natives missing from the native part (%s); core.catalog is unavailable. Reinstall %s.", table.concat(missingCatalog, ", "), NAME)
    end
    -- The staged-change natives (native/src/apply.cpp, Mod Manager v2 story 3). Checked once; without them core.apply
    -- answers nil, "native part missing" (lua/pkg/apply.lua), and nothing staged is applied.
    local missingApply = {}
    for _, suffix in ipairs({ "_ApplyStatus", "_ApplyStart", "_ApplyAck" }) do
        if type(_G[NAME .. suffix]) ~= "function" then missingApply[#missingApply + 1] = NAME .. suffix end
    end
    if #missingApply > 0 then
        log.error("apply natives missing from the native part (%s); core.apply is unavailable. Reinstall %s.", table.concat(missingApply, ", "), NAME)
    end
    -- The pad glyph natives (native/src/padglyph.cpp, core story 58). Checked once; without them device() has no pad
    -- family and key hints show Kenney's glyphs (focus.lua, hints.lua).
    do
        local missing = {}
        for _, suffix in ipairs({ "_PadGlyph", "_PadFamily" }) do
            if type(_G[NAME .. suffix]) ~= "function" then missing[#missing + 1] = NAME .. suffix end
        end
        if #missing > 0 then
            log.error("pad glyph natives missing from the native part (%s); key hints show Kenney's glyphs only. Reinstall %s.", table.concat(missing, ", "), NAME)
        end
    end
    -- The pause natives (native/src/pause.cpp, Mod Manager v2 story 11). Checked once; without them core.pause answers
    -- nil, "native part missing" (lua/pkg/pause.lua).
    do
        local missing = {}
        for _, suffix in ipairs({ "_PauseStage", "_PauseEnable", "_PauseStatus", "_PauseSwitch" }) do
            if type(_G[NAME .. suffix]) ~= "function" then missing[#missing + 1] = NAME .. suffix end
        end
        if #missing > 0 then
            log.error("pause natives missing from the native part (%s); core.pause is unavailable. Reinstall %s.", table.concat(missing, ", "), NAME)
        end
    end

    -- The folder listing natives (native/src/listdir.cpp, core story 67). Checked once; without them core.fs answers
    -- nil, "native part missing" (lua/pkg/fs.lua).
    do
        local missing = {}
        for _, suffix in ipairs({ "_ListDir", "_Path" }) do
            if type(_G[NAME .. suffix]) ~= "function" then missing[#missing + 1] = NAME .. suffix end
        end
        if #missing > 0 then
            log.error("folder listing natives missing from the native part (%s); core.fs is unavailable. Reinstall %s.", table.concat(missing, ", "), NAME)
        end
    end

    -- The map service: the Start marker's and the game state's BeginPlay hooks (InitGameState post-hook); the setup's
    -- LoadMap part runs from core's one LoadMap post-hook below.
    local mapReady = false
    if not okMap then
        log.error("map service did not load (%s); no map setup on this machine", tostring(MAP):match("^[^\n]*"))
        ModRef:SetSharedVariable(LOWER .. ".map", "failed: did not load")
    else
        local okI, errI = pcall(function()
            MAP.init({ log = log, publish = function(value) ModRef:SetSharedVariable(SETUP_KEY, value) end })
            MAP.install()
        end)
        if okI then mapReady = true
        else
            log.error("map service could not start: %s", tostring(errI):match("^[^\n]*"))
            ModRef:SetSharedVariable(LOWER .. ".map", "failed: could not start")
        end
    end

    -- The Journal map: a loop of its own, started or stopped from the LoadMap post-hook below.
    local jmapReady = false
    if not okJMap then
        log.error("Journal map service did not load (%s); no Journal map or area flags on this machine", tostring(JMAP):match("^[^\n]*"))
    else
        local okJ, errJ = pcall(JMAP.init, { log = log })
        if okJ then jmapReady = true
        else log.error("Journal map service could not start: %s", tostring(errJ):match("^[^\n]*")) end
    end

    -- The settings service: core's own folder is the parent of Scripts/; Mods/ is the one above it.
    if not okSet then
        log.error("settings service did not load (%s); settings-get and settings-set are unavailable", tostring(SETTINGS):match("^[^\n]*"))
    else
        local okI, errI = pcall(SETTINGS.init, {
            modsDir = scriptDir:match("^(.*)[/\\][^/\\]+[/\\][Ss]cripts$"), core = NAME, log = log, rev = settingsRev, world = worldName,
            publishRev = function(n) settingsRev = n; ModRef:SetSharedVariable(REV_KEY, n); publishTheme(); pcall(onSettingsWrite) end,
        })
        if okI then settingsReady = true
        else log.error("settings service could not start: %s", tostring(errI):match("^[^\n]*")) end
    end
    publishTheme() -- UI design system story 1: the player's Theme setting, for every mod's windows

    -- Game update V8.3.3 story 44: the unverified-version policy (the player's setting, the running game, the Ask prompt).
    if not (okUv and okUvG) then
        log.error("unverified-version service did not load (%s); every mod runs on any game version", tostring(okUv and UVG or UV):match("^[^\n]*"))
    else
        local okI, errI = pcall(function()
            local modsDir = scriptDir:match("^(.*)[/\\][^/\\]+[/\\][Ss]cripts$")
            local function readFile(path, cap)
                local f = io.open(path, "rb")
                if not f then return nil end
                local okR, text = pcall(f.read, f, cap + 1)
                pcall(f.close, f)
                if okR and type(text) == "string" and #text <= cap then return text end
                return nil
            end
            local game = UVG.new{ modsDir = modsDir, readFile = readFile, footer = UVG.liveFooter }
            UV.init{
                log = log, modsDir = modsDir, core = NAME, readFile = readFile,
                setting = function() return coreSetting("unverified") end,
                running = game.get,
                writeFile = function(path, text) return U.atomicWrite(path, text, require(LOWER .. ".unverified").MAX_FILE) end,
                recover = function(path, cap) return U.recover(path, cap) end,
                loop = function(fn) return LoopInGameThreadWithDelay(1000, fn) end,
                -- One themed confirm (core's own UI, following the Theme setting) once the title menu is up; false until then.
                ask = function(rec, onRun, onOff)
                    if UVG.liveFooter() == nil then return false end
                    local UC = require(LOWER .. ".ui.common")
                    if not UC.bound then
                        local refm = require(LOWER .. ".ref")
                        UC.bind{ mod = UC.NAME, log = log, ref = refm.ref, deref = refm.deref, free = refm.free, micros = require(LOWER .. ".clock").micros }
                    end
                    local CF = require(LOWER .. ".ui.confirm")
                    if CF.isOpen() then return false end
                    CF.open(require(LOWER .. ".unverified.prompt").options(rec, NAME, onRun, onOff))
                    return true
                end,
                isOpen = function()
                    local okC, CF = pcall(require, LOWER .. ".ui.confirm")
                    return okC and CF.isOpen() == true
                end,
            }
        end)
        if okI then
            uvReady = true
            -- Story 52: the "Forget my answers" setting. Turned on, it opens core's confirm (retried each second until the
            -- title menu can show it, never two at once); FORGET clears every answer; either answer turns the setting off.
            local answered, looping = false, false
            local function answerForget(forget)
                if forget then
                    local okF, eF = pcall(UV.forgetAll)
                    if not okF then log.warn("Forget my answers failed: %s", tostring(eF):match("^[^\n]*")) end
                end
                local okS, e = pcall(SETTINGS.set, NAME, "forget", false)
                -- Only a switch that could not be turned off blocks the next ask; one that is off is free to be turned on again at once.
                answered = not (okS and e ~= nil)
                if answered then log.warn("Forget my answers could not be switched back off; it stays on until you turn it off") end
            end
            local function tryForget() -- -> true when there is nothing more to do
                if coreBool("forget") ~= true then answered = false; return true end
                if answered then return true end -- the switch could not be turned off: do not ask again
                if UV.answerCount() == 0 then answerForget(false) return true end -- nothing is remembered: no question
                if UVG.liveFooter() == nil then return false end
                local UC = require(LOWER .. ".ui.common")
                if not UC.bound then
                    local refm = require(LOWER .. ".ref")
                    UC.bind{ mod = UC.NAME, log = log, ref = refm.ref, deref = refm.deref, free = refm.free, micros = require(LOWER .. ".clock").micros }
                end
                local CF = require(LOWER .. ".ui.confirm")
                if CF.isOpen() then return false end -- ours is still up, or another prompt: wait
                pcall(CF.open, require(LOWER .. ".unverified.prompt").forgetOptions(NAME, UV.answerCount(),
                    function() answerForget(true) end, function() answerForget(false) end))
                return false -- stay in the loop: a prompt the game removes unanswered is shown again
            end
            onSettingsWrite = function()
                if looping or coreBool("forget") ~= true then return end
                looping = true
                local okL = pcall(LoopInGameThreadWithDelay, 1000, function()
                    local okR, done = pcall(tryForget)
                    if okR and done == true then looping = false return true end
                    return false
                end)
                if not okL then looping = false end
            end
            pcall(onSettingsWrite) -- a switch left on from the last session
        else log.error("unverified-version service could not start: %s; every mod runs on any game version", tostring(errI):match("^[^\n]*")) end
    end

    -- core.net (story 22): role none until the first world; its loop starts from the LoadMap post-hook.
    if not okNet then
        log.error("net service did not load (%s); core.net has no state on this machine", tostring(NET):match("^[^\n]*"))
    else
        local okI, errI = pcall(NET.init, {
            log = log, setShared = function(k, v) ModRef:SetSharedVariable(k, v) end,
            getShared = function(k) return ModRef:GetSharedVariable(k) end,
            isHost = mapReady and function(w) return MAP.isHost(w) end or nil,
            -- story 23: presence runs on this loop, after core.net's own tick
            tick = function() if playersReady then PLAYERS.tick() end end,
            -- lobby sync story 1: the host's mod list (HostMods) is made from presence's local list
            -- catalogs-by-url story 6: an entry installed from an added catalog carries its key id (core's own record)
            hostMods = function()
                if not playersReady then return nil end
                local list = PLAYERS.localList()
                if hostModsTagger == nil then
                    if hostModsWait > 0 then
                        hostModsWait = hostModsWait - 1
                    else
                        local okH, HMOD = pcall(require, LOWER .. ".net.hostmods")
                        local okC, CAT = pcall(require, LOWER .. ".catalog")
                        if okH and okC then
                            hostModsTagger = HMOD.tagger(CAT.installed)
                        else
                            hostModsWait = 19
                            if not hostModsLogged then
                                hostModsLogged = true
                                log.warn("NET host mod list: the catalog tagger could not load (%s); entries stay untagged and it is tried again",
                                    tostring(okH and CAT or HMOD):match("^[^\n]*"))
                            end
                        end
                    end
                end
                if hostModsTagger then
                    local okT, tagged = pcall(hostModsTagger, list)
                    if okT then return tagged end
                end
                return list
            end,
        })
        if okI then
            netReady = true
            -- A client learns the host's <Core>Net from its creation (the callback only takes a weak handle).
            local okN, errN = pcall(NotifyOnNewObject, NET.CLASS, function(obj)
                local okC, errC = pcall(NET.onNewObject, obj)
                if not okC then log.warn("NET creation callback failed: %s", tostring(errC):match("^[^\n]*")) end
                return false
            end)
            if not okN then log.warn("NET NotifyOnNewObject(%s) failed (%s); clients find the actor by the 2 s fallback only", NET.CLASS, tostring(errN):match("^[^\n]*")) end
        else
            log.error("net service could not start: %s", tostring(errI):match("^[^\n]*"))
        end
    end
    -- core.net's presence (story 23): needs the net service (its role and loop).
    if not okPl then
        log.error("presence service did not load (%s); core.net.presence has no records on this machine", tostring(PLAYERS):match("^[^\n]*"))
    elseif netReady then
        local okI, errI = pcall(PLAYERS.init, {
            log = log, setShared = function(k, v) ModRef:SetSharedVariable(k, v) end,
            getShared = function(k) return ModRef:GetSharedVariable(k) end,
            role = function() return NET.role() end,
            -- lobby sync story 1: a local-list change reaches the host mod list at once
            onLocalChange = function() NET.localChanged() end,
        })
        if okI then
            playersReady = true
            -- A client learns of its own <Core>Presence from its creation (the callback only takes a weak handle).
            local okN, errN = pcall(NotifyOnNewObject, PLAYERS.CLASS, function(obj)
                local okC, errC = pcall(PLAYERS.onNewObject, obj)
                if not okC then log.warn("PRESENCE creation callback failed: %s", tostring(errC):match("^[^\n]*")) end
                return false
            end)
            if not okN then log.warn("PRESENCE NotifyOnNewObject(%s) failed (%s); clients find their actor by the 2 s fallback only", PLAYERS.CLASS, tostring(errN):match("^[^\n]*")) end
        else
            log.error("presence service could not start: %s", tostring(errI):match("^[^\n]*"))
        end
    end

    -- core.input (story 44): the registry and the ops now; its loop and the Controls page poll from the first map load.
    if not okIn then
        log.error("input service did not load (%s); core.input is unavailable", tostring(INPUT):match("^[^\n]*"))
    else
        local okI, errI = pcall(function()
            local refm = require(LOWER .. ".ref")
            INPUT.init({ log = log, ref = refm.ref, deref = refm.deref, free = refm.free, micros = require(LOWER .. ".clock").micros })
        end)
        if okI then inputReady = true
        else log.error("input service could not start: %s", tostring(errI):match("^[^\n]*")) end
    end

    NotifyOnNewObject(CLASS, function()
        local okN, errN = pcall(hookChannel, "NotifyOnNewObject")
        if not okN then log.error("channel hook from NotifyOnNewObject failed: %s", tostring(errN)) end
        return true
    end)
    hookChannel("main.lua")

    -- Fallback when BPModLoaderMod did not load core's class (disabled, or the pak missing or misnamed).
    -- The LoadMap hook runs on the game thread, so the delayed check is scheduled from there and runs there. Not
    -- ExecuteWithDelay + ExecuteInGameThread: an ExecuteInGameThread from the async thread can lose its callback while
    -- this state's Lua runs on the game thread (the channel hook, for one); lua/pkg/ui/hud.lua explains the race.
    -- Map mods v1 story 3: wires join.lua to core's own services (once, from the first LoadMap, when a map mod is
    -- installed and on). Its message is core's confirm on the title menu, with core's UI bound to this state the way the
    -- game-screen look binds it. The failure hooks only note a failed join on the menu (HandleTravelError and
    -- HandleNetworkError); they are registered once the game instance's functions exist.
    local function startMapJoin(maps, refused)
        local JOIN = require(LOWER .. ".map.join")
        local function bindUi()
            local UC = require(LOWER .. ".ui.common")
            if not UC.bound then
                local refm = require(LOWER .. ".ref")
                UC.bind{ mod = UC.NAME, log = log, ref = refm.ref, deref = refm.deref, free = refm.free, micros = require(LOWER .. ".clock").micros }
            end
        end
        local ok = JOIN.start({
            log = log, maps = maps, key = LOWER .. ".net.hostMods",
            role = function() return NET.role() end,
            worldName = function() return currentWorld end,
            refused = refused,
            getShared = function(k) return ModRef:GetSharedVariable(k) end,
            addHost = function(payload) return PLAYERS.op("net-mod", payload) end,
            removeHost = function(id) return PLAYERS.op("net-mod-off", id) end,
            leave = function()
                local g = FindFirstOf("BP_GameInstance_C")
                if g == nil or not g:IsValid() then error("no game instance", 0) end
                StaticFindObject("/Script/Engine.Default__GameplayStatics"):OpenLevel(g, FName(JOIN.MENU), true, "")
            end,
            loop = function(ms, fn) return LoopInGameThreadWithDelay(ms, fn) end,
            cancel = function(h) return CancelDelayedAction(h) end,
            ui = {
                menuOpen = function()
                    bindUi()
                    local open = require(LOWER .. ".ui.menu").isOpen()
                    if not open and not mapJoinProbed then
                        mapJoinProbed = true
                        local n, vp = 0, 0
                        for _, w in ipairs(FindAllOf("MainMenu_C") or {}) do
                            n = n + 1
                            local okV, v = pcall(function() return w:IsInViewport() end)
                            if okV and v then vp = vp + 1 end
                        end
                        log.info("JOIN menu probe: ui.menu.isOpen() false; FindAllOf(MainMenu_C) %d, in the viewport %d", n, vp)
                    end
                    return open
                end,
                show = function(title, text)
                    bindUi()
                    require(LOWER .. ".ui.confirm").open{ title = title, text = text, confirm = "OK", cancel = "CLOSE", onConfirm = function() end }
                end,
            },
        })
        if not ok then log.warn("JOIN the join check could not start (a service is missing)") return end
        mapJoin = JOIN
        local GI = "/Game/FirstPerson/Blueprints/BP_GameInstance.BP_GameInstance_C:"
        local hooked = {}
        local function hookFailures()
            local missing = 0
            for _, fn in ipairs({ "HandleTravelError", "HandleNetworkError" }) do
                if not hooked[fn] then
                    local okH = pcall(RegisterHook, GI .. fn, function() end, function()
                        local okN, errN = pcall(JOIN.note, {})
                        if not okN then log.warn("JOIN failure hook failed: %s", tostring(errN):match("^[^\n]*")) end
                    end)
                    if okH then hooked[fn] = true else missing = missing + 1 end
                end
            end
            return missing == 0
        end
        pcall(LoopInGameThreadWithDelay, 1000, function() local okL, done = pcall(hookFailures) return okL and done end)
        log.info("JOIN the join check for map-mod lobbies is on (%d map mod(s))", #maps)
    end

    -- Map mods v1 story 6 (a map mod's own name on the arrival screens): wires map/title.lua to the game's lobby countdown
    -- and touchdown widgets. Started with the map scan, only when a map mod is installed. Hooks on those widgets never fire on
    -- V8.3 (measured), so a new widget of either class (NotifyOnNewObject) arms a 1 s poll that finds them by class.
    local function startMapTitle(maps)
        local TITLE = require(LOWER .. ".map.title")
        local alive = U.alive -- the UFunction check (AGENTS.md): FindAllOf keeps returning an object until the next GC
        local ok = TITLE.start({
            log = log, maps = maps,
            find = function()
                local out = {}
                for _, c in ipairs({ { "LobbyCountDown_C", "countdown" }, { "LobbyFade_C", "fade" } }) do
                    local l = FindAllOf(c[1])
                    if type(l) == "table" then
                        for _, w in ipairs(l) do
                            if #out >= 16 then break end
                            if alive(w) then out[#out + 1] = { kind = c[2], widget = w } end
                        end
                    end
                end
                return out
            end,
            levelName = function(w)
                local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics"):GetGameState(w)
                if gs == nil or not gs:IsValid() then error("no game state", 0) end
                return gs.LevelName:ToString()
            end,
            getTitle = function(w) return w.TextBlock_1:GetText():ToString() end,
            setTitle = function(w, name) w.TextBlock_1:SetText(FText(name)) end,
            getStatus = function(w) return w.StatusReportString:ToString() end,
            setStatus = function(w, text) w.StatusReportString = text end,
            onNew = function(classPath, fn) NotifyOnNewObject(classPath, function() fn() end) end,
        })
        if not ok then log.warn("MAPTITLE the map name on the arrival screens could not start") return end
        pcall(LoopInGameThreadWithDelay, 1000, function()
            local okT, more = pcall(TITLE.tick)
            return okT and more == false -- stop only when stopped
        end)
        log.info("MAPTITLE the map name on the arrival screens is on (%d map mod(s))", #maps)
    end

    RegisterLoadMapPostHook(function(_, world)
        -- Map service story 29: the native guard stopped this load (the world is still the old one): nothing below ran
        -- for a new world, only the message
        local stopped = NATIVE.mapGuardTake(NAME)
        if stopped then
            log.warn("MAPMODS a refused level was not loaded: %s", stopped)
            if mapJoin then
                local okR, errR = pcall(mapJoin.refused, stopped)
                if not okR then log.error("MAPMODS the refused map's message failed: %s", tostring(errR):match("^[^\n]*")) end
            end
            return
        end
        local okW, name = pcall(function() return world:get():GetFullName() end)
        currentWorld = okW and type(name) == "string" and name or nil
        if mapReady then
            local okM, errM = pcall(function() MAP.onLoadMap(world and world:get()) end)
            if not okM then log.error("map service LoadMap part failed: %s", tostring(errM):match("^[^\n]*")) end
            -- Story 6: the 1 s loop (traitor mirror, client Area Name, cabin sound), registered here on the game thread
            -- in a level with the Start marker, cancelled in any other.
            local okS, errS = pcall(function() return MAP.start(world and world:get()) end)
            if not okS then log.error("map service loop could not start: %s", tostring(errS):match("^[^\n]*")) end
        end
        if jmapReady then
            local okJ, errJ = pcall(function() JMAP.onLoadMap(world and world:get()) end)
            if not okJ then log.error("Journal map LoadMap part failed: %s", tostring(errJ):match("^[^\n]*")) end
        end
        -- Story 22: core.net's values belong to this world (cleared), the role is decided here (after the map service
        -- refreshed its isHost cache), the host spawns <Core>Net; the 250 ms loop starts once, here, on the game thread.
        if netReady then
            local okN, errN = pcall(function() NET.onLoadMap(world and world:get()) end)
            if not okN then log.error("net LoadMap part failed: %s", tostring(errN):match("^[^\n]*")) end
            -- Story 23: presence records belong to this world (cleared); its role is the one just decided.
            if playersReady then
                local okP, errP = pcall(function() PLAYERS.onLoadMap(world and world:get()) end)
                if not okP then log.error("presence LoadMap part failed: %s", tostring(errP):match("^[^\n]*")) end
            end
            local okS, errS = pcall(NET.start)
            if not okS then log.error("net loop could not start: %s", tostring(errS):match("^[^\n]*")) end
        end
        -- Core story 84: one more world, with the role just decided, before any dependent's LoadMap hook runs.
        if worldReady then
            local okW2, errW = pcall(function() WORLD.load(netReady and NET.role() or "none", currentWorld) end)
            if not okW2 then log.error("world record LoadMap part failed: %s", U.firstLine(errW)) end
        end
        -- Story 44: the input service's controls are added again in this world; its loop and the Controls page poll
        -- start here once (game thread).
        if inputReady then
            for _, part in ipairs({ "start", "startScreen", "onLoadMap" }) do
                local okI, errI = pcall(INPUT[part])
                if not okI then log.error("input service %s failed: %s", part, tostring(errI):match("^[^\n]*")) end
            end
        end
        -- UI design system story 5: core's game-screen look loop, once (needs the natives' weak handles)
        if not lookStarted then
            lookStarted = true
            if not okLook then
                log.error("game screen look did not load (%s); the Theme setting doesn't restyle the game screens Nucleus styles (Create World, the title menu, the HUD, the Journal)", tostring(LOOK):match("^[^\n]*"))
            else
                local okG, errG = pcall(function()
                    local refm = require(LOWER .. ".ref")
                    return LOOK.startCore({ log = log, ref = refm.ref, deref = refm.deref, free = refm.free, micros = require(LOWER .. ".clock").micros })
                end)
                if not okG then log.error("game screen look could not start: %s", tostring(errG):match("^[^\n]*")) end
            end
        end
        if not mapChoiceStarted then
            mapChoiceStarted = true
            local okC, errC = pcall(function()
                local MODS = require(LOWER .. ".map.mods")
                local fs, paths = MODS.gameFs(scriptDir:match("^(.*)[/\\][^/\\]+[/\\][Ss]cripts$"))
                if not fs then log.warn("MAPMODS the installed map mods could not be looked up: %s", tostring(paths)) return end
                local r = MODS.scan(fs, paths)
                for _, sk in ipairs(r.skipped) do
                    if not sk.quiet then log.warn("MAPMODS skipped %s: %s", sk.folder, tostring(sk.why)) end
                end
                -- Map mods v1 story 3 (CAP-3): the join check also runs with no map mod installed (a client without the
                -- map is told why its join failed)
                -- Map service story 29: a refused map's level is never loaded, whatever travels to it (armed before any travel;
                -- the native guard), and the title menu says why
                local levels = {}
                for _, e in ipairs(r.refused) do levels[#levels + 1] = e.level end
                local okG, errG = NATIVE.mapGuard(NAME, levels)
                if not okG then log.error("MAPMODS the level guard could not be set: %s", tostring(errG))
                elseif #levels > 0 then log.info("MAPMODS %d refused level(s) are guarded", #levels) end
                if netReady and playersReady then
                    startMapJoin(r.maps, r.refused)
                    if mapJoin then mapJoin.notice() end
                end
                if #r.maps == 0 then return end
                startMapTitle(r.maps) -- map mods v1 story 6
                local CH = require(LOWER .. ".map.choice")
                local refm = require(LOWER .. ".ref")
                if CH.start({ log = log, maps = r.maps, ref = refm.ref, deref = refm.deref, free = refm.free }) then mapChoice = CH end
            end)
            if not okC then log.error("MAPMODS map choice could not start: %s", tostring(errC):match("^[^\n]*")) end
        elseif mapChoice then pcall(mapChoice.arm) -- the end screen's selector class may have been loaded since (story 24)
        end
        if mapJoin then
            local okJ, errJ = pcall(mapJoin.onLoadMap, currentWorld)
            if not okJ then log.error("map join check LoadMap part failed: %s", tostring(errJ):match("^[^\n]*")) end
        end
        local okL, errL = pcall(ExecuteInGameThreadWithDelay, 3000, function()
            local ok, err = pcall(ensureClass)
            if not ok then log.error("class check failed: %s", tostring(err)) end
        end)
        if not okL then log.error("class check could not be scheduled: %s", tostring(errL)) end
    end)

    ModRef.OnUnload = function()
        if mapReady then pcall(MAP.stop) end
        pcall(function() ModRef:SetSharedVariable(LOWER .. ".map", "stopped") end)
        pcall(function() ModRef:SetSharedVariable(SETUP_KEY, "none") end)
        if jmapReady then pcall(JMAP.stop) end
        if netReady then pcall(NET.stop); pcall(NET.unload) end
        if worldReady then pcall(WORLD.close) end
        if playersReady then pcall(PLAYERS.stop); pcall(PLAYERS.unload) end
        if inputReady then pcall(INPUT.unload) end
        if mapChoice then pcall(mapChoice.stop) end
        if mapJoin then pcall(mapJoin.stop) end
        local TT = package.loaded[LOWER .. ".map.title"]
        if TT then pcall(TT.stop) end
        -- UI design system story 6: core's state is the game screens' single applier: the open screen's look back, its loop stopped
        if okLook and lookStarted then
            local okS, errS = pcall(LOOK.stopCore)
            if not okS then log.warn("game screen look: restoring at unload failed: %s", tostring(errS):match("^[^\n]*")) end
        end
        local okU, errU = pcall(setState, "stopped")
        log.info("STOPPED%s", okU and "" or (" (state not published: " .. tostring(errU) .. ")"))
    end

    -- Story 18: what this core supports, as core.has answers it (features.lua), for the READY line.
    local features = "unavailable"
    local okD, list = false, FEAT
    if okFeat then okD, list = pcall(FEAT.declared) end
    if okD then features = table.concat(list, ",")
    else log.warn("feature list unavailable: %s", tostring(list):match("^[^\n]*")) end

    if mapReady then ModRef:SetSharedVariable(LOWER .. ".map", "ready") end
    setState("ready")
    log.info("READY version=%s native=%s ue4ss=%s boot=%d floor=%s features=%s", V.version, tostring(nv), tostring(nue), boot, tostring(V.floor), features)
end

local ok, err = xpcall(start, debug.traceback)
if not ok then
    setState("failed: " .. tostring(err):match("^[^\n]*"))
    log.error("start-up failed: %s", tostring(err))
end
