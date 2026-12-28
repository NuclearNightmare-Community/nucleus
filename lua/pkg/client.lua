-- Dependent-side client (api-contract.md, "<core>.client"; <core> is the lowercase mod.json name). Runs in the
-- dependent's own Lua state; reaches the one running core only through shared variables (state, version) and the
-- Blueprint channel on ModActor's class default object. connect() is asynchronous: the channel exists only once the
-- first world has loaded core's class.
local BASE = (...):gsub("%.client$", "")
local V = require(BASE .. ".version")
local semver = require(BASE .. ".semver")
local logm = require(BASE .. ".log")
local refm = require(BASE .. ".ref")
local utilm = require(BASE .. ".util")
local clockm = require(BASE .. ".clock")
local featm = require(BASE .. ".features")
local deprecate = require(BASE .. ".deprecate")
-- core.settings (Mod Manager story 5). A failure here must not stop connect: core.settings is then missing.
local setOk, settingsm = pcall(require, BASE .. ".settings.client")
-- core.net (core story 22). The same: a failure here costs core.net, not connect.
local netOk, netm = pcall(require, BASE .. ".net.client")
-- lobby sync story 1: the scope rule for net-mod's ";<scope>" (net/hostmods.lua checkScope)
local hmOk, hmm = pcall(require, BASE .. ".net.hostmods")
-- core.world (core story 84). The same: a failure here costs core.world, not connect.
local worldOk, worldm = pcall(require, BASE .. ".world")
-- core.fn (core story 43). The same: a failure here costs core.fn, not connect.
local fnOk, fnm = pcall(require, BASE .. ".fn")
-- core.restart (core story 45, Mod Manager story 8). The same: a failure here costs core.restart, not connect.
local restartOk, restartm = pcall(require, BASE .. ".restart")
-- core.catalog (Mod Manager v2 story 2). The same: a failure here costs core.catalog, not connect.
local catalogOk, catalogm = pcall(require, BASE .. ".catalog")
-- core.apply (Mod Manager v2 story 3). The same: a failure here costs core.apply, not connect.
local applyOk, applym = pcall(require, BASE .. ".apply")
-- core.pause (Mod Manager v2 story 11). The same: a failure here costs core.pause, not connect.
local pauseOk, pausem = pcall(require, BASE .. ".pause")
-- core.fs (core story 67): read-only Saved folder listing and paths. The same: a failure here costs core.fs, not connect.
local fsOk, fsm = pcall(require, BASE .. ".fs")
-- core.debug (core story 65): read-only counts. The same: a failure here costs core.debug, not connect.
local dbgOk, dbgm = pcall(require, BASE .. ".debugstats")
-- core.input (core story 44, CAP-14). The same: a failure here costs core.input, not connect.
local inputOk, inputm = pcall(require, BASE .. ".input")
-- UI helpers (ui-helpers-contract.md). Loading them registers the HUD creation callback (ui/hud.lua) in this Lua state.
-- A failure here must not stop connect for mods that use no UI: core.ui is then missing and onReady is told why.
local uiOk, uiErr = pcall(function()
    return { common = require(BASE .. ".ui.common"), hud = require(BASE .. ".ui.hud"),
             journal = require(BASE .. ".ui.journal"),
             text = require(BASE .. ".ui.text"), place = require(BASE .. ".ui.place"), debug = require(BASE .. ".ui.debug"),
             panel = require(BASE .. ".ui.panel"), button = require(BASE .. ".ui.button"),
             -- story 21 (Mod Manager story 2): the title-screen menu, its entry, windows, lists and rows
             menu = require(BASE .. ".ui.menu"), entry = require(BASE .. ".ui.entry"), screen = require(BASE .. ".ui.screen"),
             list = require(BASE .. ".ui.list"), row = require(BASE .. ".ui.row"),
             -- story 24 (core 0.8.0): images and icons
             image = require(BASE .. ".ui.image"),
             -- Mod Manager story 4 (core story 26): checkbox, choice and slider-with-number controls
             checkbox = require(BASE .. ".ui.checkbox"), choice = require(BASE .. ".ui.choice"), slider = require(BASE .. ".ui.slider"),
             -- Mod Manager v2 story 4 (core 0.25.0): the single-line text box
             textbox = require(BASE .. ".ui.textbox"),
             -- core story 31 (core 0.13.0): the game screens as hosts (createServer; story 62: pauseMenu)
             game = require(BASE .. ".ui.game"),
             -- core story 55 (core 0.36.0): tab bars and key-hint bars
             tabs = require(BASE .. ".ui.tabs"), hints = require(BASE .. ".ui.hints"),
             -- core story 59 (core 0.37.0): the notice bar
             notice = require(BASE .. ".ui.notice"),
             -- core story 60 (core 0.38.0): a tab bar over a game screen's own rows (core.ui.game.tabs)
             ["game.tabs"] = require(BASE .. ".ui.game.tabs"),
             -- game update V8.3.3 story 13: the game's own World Settings tab bar adopted (core.ui.game.worldTabs)
             ["game.worldtabs"] = require(BASE .. ".ui.game.worldtabs"),
             -- CGS story 22 (core 0.39.0): a game screen's HorizontalBox laid out as rows (core.ui.game.grid)
             ["game.grid"] = require(BASE .. ".ui.game.grid"),
             -- UI design system story 5: a game screen restyled in place (internal; its owner's unload restores it)
             ["game.look"] = require(BASE .. ".ui.game.look"),
             -- UI design system story 1: core.ui.theme (get, names)
             themes = require(BASE .. ".ui.themes"),
             -- UI design system story 9: the drop-down, the active-filter line, badges, progress, the spinner, the confirm
             -- dialog and the themed tooltips (internal: every element's tooltip in its theme's widget)
             dropdown = require(BASE .. ".ui.dropdown"), filterline = require(BASE .. ".ui.filterline"),
             badge = require(BASE .. ".ui.badge"), progress = require(BASE .. ".ui.progress"), spinner = require(BASE .. ".ui.spinner"),
             confirm = require(BASE .. ".ui.confirm"), tooltip = require(BASE .. ".ui.tooltip") }
end)

local NAME, LOWER = V.name, V.name:lower()
local CLASS = "/Game/Mods/" .. NAME .. "/ModActor.ModActor_C"
local CDO = "/Game/Mods/" .. NAME .. "/ModActor.Default__ModActor_C"
local CALL = NAME .. "_Call"
local MAX_REQUEST = 4096

local FLOOR = V.floor -- the oldest need this core still serves (mod.json "compat.floor", story 18); nil: no floor

---The core object that connect's onReady receives. Members are typed as the classes of their modules; a member is
---missing when its module failed to load (the reason is logged).
---@class Nucleus.Core
---@field name string core's name ("Nucleus")
---@field version string core's running version
---@field log Nucleus.Logger a logger tagged with the connecting mod's name
---@field clock Nucleus.Clock the monotonic clock
---@field call fun(op: string, payload?: string|number): boolean, string the channel call (see Nucleus.Client.call)
---@field ref fun(obj: userdata): integer makes a weak handle (see Nucleus.Ref.ref)
---@field deref fun(handle: integer|nil): userdata|nil turns a handle back into its object (see Nucleus.Ref.deref)
---@field free fun(handle: integer|nil) releases a handle (see Nucleus.Ref.free)
---@field alive fun(value: any): boolean tells whether a value is a live UObject (see Nucleus.Ref.alive)
---@field has fun(name: string): boolean tells whether core has a feature
---@field features fun(): string[] lists core's feature names, sorted
---@field ui Nucleus.Ui the UI helpers
---@field settings Nucleus.Settings this mod's settings
---@field net Nucleus.Net the net state and presence
---@field world Nucleus.World which world this machine is in
---@field fn Nucleus.Fn function interception
---@field restart Nucleus.Restart relaunching the game
---@field catalog Nucleus.Catalog the signed mod catalog
---@field apply Nucleus.Apply staged changes
---@field pause Nucleus.Pause pausing and enabling mods
---@field fs Nucleus.Fs read-only listing of the game's Saved logs and crashes, and the Saved and Desktop paths
---@field debug Nucleus.DebugStats read-only debug counts
---@field input Nucleus.Input mod controls in the Controls menu

---The UI helpers (core.ui); its modules are documented as Nucleus.Ui.*.
---@class Nucleus.Ui

---@class Nucleus.Client
local C = { name = NAME }
local boundLog -- the connecting mod's logger (deprecation lines are tagged with it); set by connect

-- Echoes at most 64 printable bytes of a caller's value into a message.
local function quote(s)
    return (tostring(s):sub(1, 64):gsub("[^%w%p ]", "?"))
end

local function str(v)
    if type(v) == "string" then return v end
    if type(v) == "userdata" then
        local ok, s = pcall(function() return v:ToString() end)
        if ok then return s end
    end
    return tostring(v)
end

local function found(path)
    local o = StaticFindObject(path)
    return o ~= nil and o:IsValid() and o or nil
end

-- call(op, payload) -> true, payload | false, reply-or-reason. Game thread only. Never raises: bad arguments come
-- back as false, "err:bad-request ..." without reaching the channel.
---Calls a channel op on core (core.call). Game thread only; never raises (bad arguments come back as false, "err:bad-request ...").
---@param op string the op name
---@param payload? string|number the op's payload (the request is at most 4096 bytes)
---@return boolean ok true when core answered "ok:"
---@return string reply the reply without "ok:" when ok; the reply or reason when not
---@since 0.1.0
function C.call(op, payload)
    if type(op) ~= "string" then return false, "err:bad-request op must be a string, got " .. type(op) end
    if payload ~= nil and type(payload) ~= "string" and type(payload) ~= "number" then
        return false, "err:bad-request payload must be a string or number, got " .. type(payload)
    end
    local repl = deprecate.OPS[op]
    if repl then pcall(deprecate.warn, boundLog, "channel op '" .. quote(op) .. "'", "'" .. repl .. "'") end
    local req = payload ~= nil and (op .. ":" .. tostring(payload)) or op
    if #req > MAX_REQUEST then return false, string.format("err:too-long %d bytes, cap %d", #req, MAX_REQUEST) end
    local okF, cdo = pcall(found, CDO)
    if not okF or not cdo then return false, "channel class not loaded" end
    local ok, out = pcall(function() return str(cdo[CALL](cdo, req)) end)
    if not ok then return false, "call failed: " .. tostring(out) end
    if type(out) ~= "string" then return false, "call failed: reply is " .. type(out) end
    if out:sub(1, 3) == "ok:" then return true, out:sub(4) end
    return false, out
end

-- Game update V8.3.3 story 44: core's answer to the unverified-version check (C.call's two results) as
-- "run" | "hold" | "wait", why. Anything but a clear hold or wait is "run": a fault in the check never keeps a mod off
-- (the game always starts; core's own faults are logged on its side). Internal (the unit tests check every answer).
function C._policy(okCall, reply)
    if okCall ~= true or type(reply) ~= "string" then return "run", "no answer" end
    local verdict, why = reply:match("^(%a+)%s*(.*)$")
    if verdict == "hold" or verdict == "wait" then return verdict, why:sub(1, 160) end
    return "run", why or ""
end

-- The refusal for a version mismatch or a bad need (story 18), without the " <mod> will not run." tail; nil when
-- compatible. Internal (the unit tests check the exact messages).
function C._compatMessage(have, need, mod, floor)
    local ok, kind = semver.check(have, need, floor)
    if ok then return nil end
    if kind == "core-too-old" then
        return string.format("%s %s is older than %s needs (%s). Update %s.", NAME, tostring(have), mod, need, NAME)
    elseif kind == "mod-too-old" then
        return string.format("%s was made for %s %s, which this %s %s no longer supports (oldest: %s). Update %s.",
            mod, NAME, need, NAME, tostring(have), tostring(floor), mod)
    elseif kind == "bad-have" then
        return string.format("%s reports version '%s', which isn't X.Y.Z; reinstall %s.", NAME, quote(have), NAME)
    end
    local _, why = semver.parseNeed(need)
    return string.format("connect: need %s. Fix %s's connect call (and its mod.json dependsOn) to name the oldest %s it works with, like '>=%s'.",
        type(need) == "string" and ("'" .. quote(need) .. "' " .. tostring(why)) or tostring(why), mod, NAME, V.version)
end

-- Core story 23: registers this mod's (id, version[, netCompat]) from its mod.json (man: net/client.lua ownManifest's
-- result, or nil with why) in this machine's presence list (channel op net-mod), and chains net-mod-off in front of any
-- OnUnload already set, so the entry leaves with the mod. Lobby sync story 1: the payload ends in ";<scope>" when the
-- mod.json scope is client, host, host-plus or both (a host lists its both and host-plus mods for clients); any other
-- scope gets a note and none is sent. Internal; a seam for the unit tests.
function C._registerPresence(man, why, log)
    if not man then
        log.info("%s.net presence: this mod is not reported to the host (%s)", NAME, tostring(why))
        return
    end
    for _, note in ipairs(man.notes or {}) do log.warn("%s.net presence: %s", NAME, note) end
    if not man.version then return end
    local payload = man.id .. "=" .. man.version .. (man.netCompat and ("/" .. man.netCompat) or "")
    if hmOk and hmm.checkScope(man.scope) then
        payload = payload .. ";" .. man.scope
    else
        log.warn("%s.net presence: mod.json %s; this mod is left out of the host's mod list", NAME,
            man.scope == nil and "has no scope (or not a short string)" or ("scope '" .. quote(man.scope) .. "' is not client, host, host-plus or both"))
    end
    local okM, reply = C.call("net-mod", payload)
    if not okM then
        log.warn("%s.net presence: %s did not register %s: %s", NAME, NAME, payload, tostring(reply))
        return
    end
    log.info("%s.net presence: registered %s", NAME, payload)
    pcall(function()
        local prev = ModRef.OnUnload
        ModRef.OnUnload = function(...)
            pcall(C.call, "net-mod-off", man.id)
            if type(prev) == "function" then return prev(...) end
        end
    end)
end

-- core.has(name) -> boolean and core.features() -> sorted list (story 18), over the list features.fromApi made from
-- this mod's api table. has never raises: anything but a known name (non-string, empty, too long, nil) is false.
local function featureCalls(list)
    local set = featm.set(list)
    ---Tells whether core has a feature (core.has). Never raises: anything but a known name is false.
    ---@param name string a feature name such as "ui.text.wrap" (at most 64 bytes)
    ---@return boolean has true when core has it
    ---@since 0.5.0
    local function has(name)
        if type(name) ~= "string" or #name == 0 or #name > featm.MAX_NAME then return false end
        return set[name] == true
    end
    ---Lists core's feature names (core.features).
    ---@return string[] names a sorted copy
    ---@since 0.5.0
    local function features()
        local copy = {}
        for i, n in ipairs(list) do copy[i] = n end
        return copy
    end
    return has, features
end

-- _dormant(scope, role, optOut) -> true while connect holds back onReady (distribution story 14): the mod's mod.json
-- scope is "host", this machine doesn't host a world (role, the shared <core>.net.role, is not "host") and the mod didn't
-- opt out (connect{ dormant = false }). Any other scope ("client", "host-plus", "both", unknown, missing) never waits.
function C._dormant(scope, role, optOut)
    return scope == "host" and role ~= "host" and optOut ~= true
end

-- connect{ mod, need, onReady = fn(core), onFail = fn(message), timeout = seconds, dormant = false }
--   -> true | false, message.
-- need is the oldest core the mod works with: ">=X.Y.Z" ("^X.Y.Z" and a bare "X.Y.Z" are read as ">=X.Y.Z"). Returns
-- false when connect refuses at once (bad arguments, the native part missing), after logging the one line and calling
-- onFail; true when it is waiting for core (onReady or onFail come later, on the game thread). Never raises.
-- A mod whose mod.json scope is "host" gets onReady only once this machine hosts a world (one "CONNECT dormant" line
-- until then, no timeout); dormant = false gives it onReady at once. Dormancy only delays onReady, once per machine: a
-- mod that has had it keeps running when this machine later joins another lobby, so it still checks core.net.role().
---@class Nucleus.ConnectOpts
---@field mod string the connecting mod's name (its log tag)
---@field need string the oldest core the mod works with: ">=X.Y.Z" ("^X.Y.Z" and a bare "X.Y.Z" read as ">=")
---@field onReady? fun(core: Nucleus.Core) called on the game thread, under pcall, once core is ready
---@field onFail? fun(message: string) called with the one-line reason when the mod can't run
---@field timeout? number seconds to wait for core (default 60)
---@field dormant? false pass false to get onReady at once even when mod.json scope is "host" and this machine doesn't host

---Connects a mod to core. Asynchronous: onReady or onFail come later on the game thread. Never raises.
---@param opts Nucleus.ConnectOpts the connection
---@return boolean ok true when waiting for core; false when refused at once (the one line is logged and onFail called)
---@return string? message when false: the reason
---@since 0.1.0
function C.connect(opts)
    if type(opts) ~= "table" or type(opts.mod) ~= "string" then
        local msg = string.format("connect{ mod = <string>, need = '>=X.Y.Z' } needs a table with a string mod, got %s%s.",
            type(opts), type(opts) == "table" and (" with mod " .. type(opts.mod)) or "")
        pcall(logm.new(NAME .. " client").error, "%s", msg)
        if type(opts) == "table" and type(opts.onFail) == "function" then pcall(opts.onFail, msg) end
        return false, msg
    end
    local mod, need = opts.mod, opts.need
    local log = logm.new(mod)
    local timeout = tonumber(opts.timeout) or 60
    local tail = " " .. mod .. " will not run."
    local done = false

    local function fail(msg)
        if done then return end
        done = true
        log.error("%s", msg .. tail)
        if opts.onFail then
            local ok, err = pcall(opts.onFail, msg)
            if not ok then log.error("onFail threw: %s", tostring(err)) end
        end
    end

    -- need is checked here, in main.lua, so a typo is reported at once (story 18 AC 5: one clean line, no raise).
    if not semver.parseNeed(need) then
        local msg = C._compatMessage(V.version, need, mod, nil)
        fail(msg)
        return false, msg .. tail
    end

    boundLog = boundLog or log -- the first mod in this state that got past its arguments (normally the only one)
    -- core.settings addresses the mod by its folder under Mods/: found now, while the caller's main.lua is on the stack.
    local ownFolder
    if setOk then
        local okF, f = pcall(settingsm.findFolder, NAME)
        if okF then ownFolder = f end
    end
    -- core.net publishes under the mod's own mod.json id: the install folder, found the same way, now.
    local netDir, netFolder
    if netOk then
        local okF, d, f = pcall(netm.findOwn, NAME)
        if okF then netDir, netFolder = d, f end
    end
    if type(_G[NAME .. "_NativeVersion"]) ~= "function" then
        local msg = NAME .. "'s native part is not loaded (Mods/" .. NAME .. "/dlls/main.dll missing or failed to load)."
        fail(msg)
        return false, msg .. tail
    end

    -- The host gate (story 14). dormant must be nil or a boolean; anything else is reported once and ignored.
    local optOut = opts.dormant == false
    if opts.dormant ~= nil and type(opts.dormant) ~= "boolean" then
        log.warn("connect: dormant must be false or left out, got %s; ignored.", type(opts.dormant))
    end
    -- mod.json is read once, on the first attempt that gets this far, and kept for core.net (id) below.
    local manRead, man, manWhy = false, nil, nil
    local function manifest()
        if not manRead then
            manRead = true
            if netOk then
                local okI, m, why = pcall(netm.ownManifest, netDir, netFolder)
                if okI then man, manWhy = m, why else man, manWhy = nil, tostring(m) end
            end
        end
        return man, manWhy
    end
    local dormantLogged, askLogged = false, false

    local deadline -- set on the first game-thread attempt; covers a wrong mods.txt order and slow first worlds
    local function hostGate()
        local m = manifest()
        return C._dormant(type(m) == "table" and m.scope or nil, ModRef:GetSharedVariable(LOWER .. ".net.role"), optOut)
    end

    local function attempt()
        -- Already dormant and still not hosting: wait without calling core (the full checks run again once it hosts).
        if dormantLogged and hostGate() then deadline = os.time() + timeout return end
        deadline = deadline or (os.time() + timeout)
        local expired = os.time() > deadline
        local state = ModRef:GetSharedVariable(LOWER .. ".state")
        local version = ModRef:GetSharedVariable(LOWER .. ".version")
        if state == nil then
            if expired then fail(NAME .. " is installed but not running (disabled in mods.txt, or not the first line).") end
            return
        end
        if type(state) == "string" and state:sub(1, 7) == "failed:" then
            fail(NAME .. " failed to start (" .. state:sub(9) .. ").")
            return
        end
        if state == "stopped" then fail(NAME .. " was stopped (uninstalled or reloading).") return end
        if state ~= "ready" then
            if expired then fail(NAME .. " did not finish loading; see its errors earlier in UE4SS.log.") end
            return
        end
        local incompatible = C._compatMessage(version, need, mod, FLOOR)
        if incompatible then fail(incompatible) return end
        if not found(CLASS) then
            if expired then fail(NAME .. "'s Blueprint content is not installed (Content/Paks/LogicMods/" .. NAME .. ".pak).") end
            return
        end
        local ok, reply = C.call("ping")
        if not ok then
            if expired then fail(NAME .. " is not answering its channel (" .. tostring(reply) .. ").") end
            return
        end
        -- Game update V8.3.3 story 44: the player's policy for mods not verified on this game. Core answers for this mod's
        -- own folder: run, hold (stand down: this connect fails) or wait (the Ask prompt has not been answered yet).
        if netFolder then
            local verdict, why = C._policy(C.call("unverified-check", netFolder))
            if verdict == "hold" then
                fail(string.format("%s is held back: %s.", mod, why))
                return
            elseif verdict == "wait" then
                if not askLogged then
                    askLogged = true
                    log.info("CONNECT waiting %s: its game version is not verified; %s is asking the player", mod, NAME)
                end
                deadline = os.time() + timeout -- no timeout while the player has not answered
                return
            end
        end
        if hostGate() then
            if not dormantLogged then
                dormantLogged = true
                log.info("CONNECT dormant %s: scope host, waiting until this machine hosts", mod)
            end
            deadline = os.time() + timeout -- no timeout while dormant; the checks above get a fresh one once it hosts
            return
        end
        done = true
        boundLog = log
        utilm.bind(log) -- core.alive's warnings carry this mod's tag
        log.info("CONNECT ok %s %s (%s)", NAME, version, reply)
        local api = {
            name = NAME, version = version, log = log, call = C.call,
            ref = refm.ref, deref = refm.deref, free = refm.free, alive = refm.alive,
            clock = clockm,
        }
        if uiOk then
            local U = uiErr
            -- core.ui's shape is declared once, in features.lua (UI), so the feature list core's READY line shows is
            -- the one core.has answers from.
            local ui, missing = featm.buildUi(U)
            if #missing > 0 then log.error("%s's UI helpers lack %s; those calls are not available.", NAME, table.concat(missing, ", ")) end
            api.ui = ui
            -- The UI helpers run in this mod's state with its logger; until now they refuse every call ("before connect").
            -- Core story 50: folder is the dependent's own Mods/<folder> (its { file = ... } images come only from there).
            U.common.bind{ mod = mod, log = log, call = C.call, ref = refm.ref, deref = refm.deref, free = refm.free, micros = clockm.micros,
                folder = netFolder or ownFolder }
            -- One timing summary line when this mod unloads, chained in front of any OnUnload already set.
            pcall(function()
                local prev = ModRef.OnUnload
                ModRef.OnUnload = function(...)
                    pcall(U.hud._summary)
                    pcall(U.entry._unload) -- story 21: the entry leaves the live menu with its mod
                    pcall(U["game.worldtabs"]._unload) -- game update V8.3.3 story 13: the game's tab labels go back
                    pcall(U.hints._unload) -- release 15 polish story 14: the game's "?" go back
                    pcall(U["game.look"]._unload) -- UI design system story 5: an owned game screen's theme is cleared (story 6: core restores)
                    if type(prev) == "function" then return prev(...) end
                end
            end)
            -- Story 15: the button class is loaded before onReady, so the first button.create registers this state's
            -- click hook at once (RegisterHook needs the function to exist).
            local okP, errP = pcall(U.button._prepare)
            if not okP then log.warn("%s's button class could not be loaded before onReady: %s", NAME, tostring(errP)) end
        else
            log.error("%s's UI helpers failed to load (%s); core.ui is not available.", NAME, tostring(uiErr))
        end
        -- Mod Manager story 5: core.settings, bound to this mod's folder (nil: the get/set/watch calls raise "own mod
        -- folder unknown"; describe and setFor still work).
        if setOk then
            local okB, errB = pcall(settingsm.bind, { call = C.call, log = log, folder = ownFolder, mod = mod })
            if okB then api.settings = settingsm.API
            else log.error("%s's settings client could not start (%s); core.settings is not available.", NAME, tostring(errB)) end
        else
            log.error("%s's settings client failed to load (%s); core.settings is not available.", NAME, tostring(settingsm))
        end
        -- Core story 22: core.net, bound to this mod's own id (nil: publish raises; read, watch and role still work).
        if netOk then
            local man, why = manifest()
            local id = man and man.id or nil
            local okB, errB = pcall(netm.bind, { call = C.call, log = log, id = id, idWhy = why, micros = clockm.micros })
            if okB then api.net = netm.API
            else log.error("%s's net client could not start (%s); core.net is not available.", NAME, tostring(errB)) end
            -- Core story 23: this mod's (id, version[, netCompat]) goes into this machine's presence list, and leaves it
            -- when the mod unloads.
            local okP, errP = pcall(C._registerPresence, man, why, log)
            if not okP then log.warn("%s.net presence: registration failed: %s", NAME, tostring(errP)) end
        else
            log.error("%s's net client failed to load (%s); core.net is not available.", NAME, tostring(netm))
        end
        -- Core story 84: core.world, after core.net so a watcher's role is the one core.net.role() gives.
        if worldOk then
            local okB, errB = pcall(worldm.bind, { log = log, role = api.net and netm.role or nil,
                inHook = api.ui and uiErr.common.callDependent or nil })
            if okB then api.world = worldm.API
            else log.error("%s's world client could not start (%s); core.world is not available.", NAME, tostring(errB)) end
        else
            log.error("%s's world module failed to load (%s); core.world is not available.", NAME, tostring(worldm))
        end
        -- Core story 43: core.fn, function interception over core's natives (rules are the mod's own; its Lua stopping
        -- releases them).
        if fnOk then
            local okB, errB = pcall(fnm.bind, { log = log })
            if okB then api.fn = fnm.API
            else log.error("%s's fn client could not start (%s); core.fn is not available.", NAME, tostring(errB)) end
        else
            log.error("%s's fn client failed to load (%s); core.fn is not available.", NAME, tostring(fnm))
        end
        -- Core story 45: core.restart, over core's restart natives (mode, start; never raise).
        if restartOk then api.restart = { mode = restartm.mode, start = restartm.start }
        else log.error("%s's restart module failed to load (%s); core.restart is not available.", NAME, tostring(restartm)) end
        -- Mod Manager v2 story 2: core.catalog, over core's catalog natives (refresh, download, poll; never raise).
        -- v2 story 5: stage (an install staged for core's apply helper).
        -- v2 story 6: unstage (a removal staged the same way).
        if catalogOk then api.catalog = { refresh = catalogm.refresh, download = catalogm.download, poll = catalogm.poll, stage = catalogm.stage,
            unstage = catalogm.unstage, icon = catalogm.icon, list = catalogm.list, preview = catalogm.preview, accept = catalogm.accept,
            remove = catalogm.remove, installed = catalogm.installed, resolve = catalogm.resolve,
            lobbyLookup = catalogm.lobbyLookup }
        else log.error("%s's catalog module failed to load (%s); core.catalog is not available.", NAME, tostring(catalogm)) end
        -- Mod Manager v2 story 3: core.apply, over core's staged-change natives (status, start, ack; never raise).
        if applyOk then api.apply = { status = applym.status, start = applym.start, ack = applym.ack }
        else log.error("%s's apply module failed to load (%s); core.apply is not available.", NAME, tostring(applym)) end
        -- Mod Manager v2 story 11: core.pause, over core's pause natives (stage, enable, status; never raise).
        if pauseOk then api.pause = { stage = pausem.stage, enable = pausem.enable, status = pausem.status, switch = pausem.switch }
        else log.error("%s's pause module failed to load (%s); core.pause is not available.", NAME, tostring(pausem)) end
        -- Core story 67: core.fs, over core's listing natives (list, path; never raise).
        if fsOk then api.fs = { list = fsm.list, path = fsm.path }
        else log.error("%s's fs module failed to load (%s); core.fs is not available.", NAME, tostring(fsm)) end
        -- Core story 65: core.debug.stats, over the channel op debug-stats (read-only counts).
        if dbgOk then
            local okD, errD = pcall(dbgm.bind, { call = C.call, log = log })
            if okD then api.debug = { stats = dbgm.stats }
            else log.error("%s's debug module could not start (%s); core.debug is not available.", NAME, tostring(errD)) end
        else log.error("%s's debug module failed to load (%s); core.debug is not available.", NAME, tostring(dbgm)) end
        -- Core story 44: core.input, bound to this mod's mod.json id (nil: every call raises "own mod id unknown"); its
        -- controls are released when its Lua stops (chained at the first control).
        if inputOk then
            local man, why = manifest()
            local okB, errB = pcall(inputm.bind, { call = C.call, log = log, id = man and man.id or nil, idWhy = why })
            if okB then api.input = inputm.API
            else log.error("%s's input client could not start (%s); core.input is not available.", NAME, tostring(errB)) end
        else
            log.error("%s's input module failed to load (%s); core.input is not available.", NAME, tostring(inputm))
        end
        -- Story 18: feature checks, generated from this api table (features.lua). Optional for dependents: the
        -- minimum version is the normal way to depend on a feature.
        api.has, api.features = featureCalls(featm.fromApi(api))
        if opts.onReady then
            local okR, err = pcall(opts.onReady, api)
            if not okR then log.error("onReady threw: %s", tostring(err)) end
        end
    end

    -- A game-thread loop, registered once here and cancelled from inside once done. Not LoopAsync +
    -- ExecuteInGameThread: in the pinned UE4SS an ExecuteInGameThread from the async thread can lose its callback (and
    -- register a stray value instead) while this mod's Lua runs on the game thread (ui/hud.lua explains the race).
    local handle
    local okL, res = pcall(LoopInGameThreadWithDelay, 500, function()
        if not done then
            local ok, err = pcall(attempt)
            if not ok then
                local okF, errF = pcall(fail, "connect failed: " .. tostring(err))
                if not okF then done = true; print("[" .. tostring(mod) .. "] ERROR connect failed and so did reporting it: " .. tostring(errF) .. "\n") end
            end
        end
        if done and handle then pcall(CancelDelayedAction, handle); handle = nil end
    end)
    if okL and math.type(res) == "integer" then handle = res
    else
        local msg = "connect could not reach the game thread: " .. (okL and ("LoopInGameThreadWithDelay returned " .. tostring(res)) or tostring(res))
        fail(msg)
        return false, msg .. tail
    end
    return true
end

return C
