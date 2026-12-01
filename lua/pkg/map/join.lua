-- nucleus.map.join: the join check for map-mod lobbies (map mods v1 story 3, CAP-3). Core's own Lua state only; started
-- from main.lua at the first LoadMap, also with no map mod installed (a client without the map must still catch its failed join); with none installed nothing is listed.
--
-- A map mod has no Lua, so it never appears in the presence list by itself:
--   host    when the loaded world's package equals an installed map's level, core lists that map mod (id, version, scope
--           both) in its own local list (net/players.lua op net-mod), so presence and <core>.net.hostMods carry it;
--           removed again on the next map load.
--   client  when the loaded world is a locally installed map's level, core waits (at most 15 s) for <core>.net.hostMods to
--           say "host", then compares the host's entry for that map's id with the local version (net/presence.lua
--           compatible, the netCompat rule). Same or compatible: nothing. Different: the client leaves through the game's
--           own main-menu travel (OpenLevel "NewMainMenu", as its pause menu does) and core's confirm names the map, the
--           host's version and its own. A host list with no entry for the map, an unreadable one, or none within 15 s: the
--           client stays, one log line.
--   client without the map: the level never loads, so the outcome is read from the game's failed travel
--           (BP_GameInstance_C:HandleTravelError / HandleNetworkError while the client was on the title menu): back on the
--           menu, core's confirm says a map mod is missing. The failure carries no map name, so the message doesn't name
--           the map unless a validated folder is passed to note().
-- Everything from the host (id, version, list) arrives through net.hostMods's decode and is only compared with the locally
-- installed map mods: never a path, a travel URL, a load or an allocation. The only outside text shown is a validated
-- version (strict "major.minor.patch") or a folder name of 1-64 of A-Za-z0-9_-, as plain text.
--
--   M.worldPackage(fullName) -> "/Game/..." | nil
--   M.hostEntry(maps, pkg)   -> payload "<id>=<version>;both", entry | nil, why
--   M.judge(maps, pkg, hostList, status) -> { kind = "ok"|"mismatch"|"absent"|"none"|"wait", ... }
--   M.text(kind, info)       -> title, text | nil
--   M.start(env) / M.onLoadMap(fullName) / M.note(info) / M.stop()
local BASE = (...):gsub("%.map%.join$", "")
local MODS = require(BASE .. ".map.mods")
local P = require(BASE .. ".net.presence")
local HM = require(BASE .. ".net.hostmods")
local M = {}

M.WAIT_S = 15            -- how long a client waits for the host's list
M.TICK_MS = 500
M.MENU = "NewMainMenu"
M.FAIL_KEEP_S = 120      -- a failed join's message is dropped if the menu isn't up by then
M.FAIL_QUIET_S = 30      -- failures right after a message are the same failure
M.MAX_WORLD = 400
M.DEFAULT_MAP = "/Game/Maps/Startup/GraphicsWarmup" -- the game's default map: where the engine lands when a join's travel fails

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
local function q(s) return P.quote(s) end

-- ---------------------------------------------------------------- pure
-- The package of a world's full name ("World /Game/Maps/X.X"), or nil.
function M.worldPackage(name)
    if type(name) ~= "string" or #name == 0 or #name > M.MAX_WORLD then return nil end
    local pkg = name:match("(/[%w_/%-]+)%.[%w_%-]+$")
    if pkg and pkg:sub(1, 6) == "/Game/" then return pkg end
    return nil
end

local function isMenu(name) return type(name) == "string" and name:find(M.MENU, 1, true) ~= nil end
M.isMenu = isMenu

local function mapOf(maps, pkg)
    if type(maps) ~= "table" or type(pkg) ~= "string" then return nil end
    for _, e in ipairs(maps) do
        if type(e) == "table" and e.level == pkg then return e end
    end
    return nil
end
M.mapOf = mapOf

-- The host's local-list entry for the map mod the world runs: only from the local scan, only when the world's package
-- equals an installed map's level, and only with a valid id and version (the presence rules).
function M.hostEntry(maps, pkg)
    local e = mapOf(maps, pkg)
    if not e then return nil, "no installed map mod has this level" end
    if type(e.id) ~= "string" or type(e.version) ~= "string" then return nil, "the map mod's mod.json has no id or version" end
    local ok, why = P.checkPair(e.id, e.version, nil)
    if not ok then return nil, tostring(why) end
    return e.id .. "=" .. e.version .. ";both", e
end

-- judge(maps, pkg, hostList, status): the rules.
--   none      this machine is not on an installed map mod's level (stock map), or the comparison can't be made
--   wait      the host's list isn't there yet (status waiting)
--   absent    the host's list has no entry for the map (stock host map, unreadable list)
--   ok        the host's entry is compatible with the local version
--   mismatch  it isn't: name, hostVersion, ownVersion
function M.judge(maps, pkg, hostList, status)
    local e = mapOf(maps, pkg)
    if not e then return { kind = "none", reason = "no installed map mod has this level" } end
    if status == "waiting" then return { kind = "wait", name = e.name } end
    if status ~= "host" then return { kind = "absent", name = e.name, reason = "the host's mod list is " .. q(status) } end
    if type(hostList) ~= "table" then return { kind = "absent", name = e.name, reason = "no host list" } end
    if type(e.id) ~= "string" or type(e.version) ~= "string" then
        return { kind = "none", name = e.name, reason = "the local map mod has no id or version to compare" }
    end
    for _, h in ipairs(hostList) do
        if type(h) == "table" and h.id == e.id then
            local ok, why = P.compatible(h.version, h.netCompat, e.version, nil)
            if ok == nil then return { kind = "none", name = e.name, reason = "versions can't be compared: " .. tostring(why) } end
            if ok then return { kind = "ok", name = e.name, hostVersion = h.version, ownVersion = e.version } end
            return { kind = "mismatch", name = e.name, hostVersion = h.version, ownVersion = e.version }
        end
    end
    return { kind = "absent", name = e.name, reason = "the host's list has no entry for " .. q(e.id) }
end

-- The message for a mismatch ({ name, hostVersion, ownVersion }) or a missing map ({ folder } optional): a title of at
-- most 64 and a text of at most 400 characters. Untrusted parts are re-validated here; anything that fails is left out.
function M.text(kind, info)
    info = type(info) == "table" and info or {}
    if kind == "mismatch" then
        local name = MODS.validName(info.name)
        local hv = type(info.hostVersion) == "string" and P.parseVersion(info.hostVersion) and info.hostVersion or nil
        local ov = type(info.ownVersion) == "string" and P.parseVersion(info.ownVersion) and info.ownVersion or nil
        if not (name and hv and ov) then return nil end
        return "Different map version",
            string.format("The host plays the map \"%s\" in version %s. You have version %s.\n\nInstall the host's version of the map mod, then join again.", name, hv, ov)
    elseif kind == "missing" then
        local folder = MODS.validFolder(info.folder) and info.folder or nil
        if folder then
            return "Map mod missing",
                string.format("The host plays the map mod \"%s\", which isn't installed on this PC.\n\nInstall it, then join again.", folder)
        end
        return "Couldn't join",
            "The lobby couldn't be joined. If it plays a map mod you don't have installed, that is the likely reason.\n\nAsk the host which map it is, install it, then join again."
    end
    return nil
end

-- ---------------------------------------------------------------- state
local S = { started = false, gen = 0, hostId = nil, pending = nil, shown = 0, lastFail = -1e9, logged = {},
    check = nil, show = nil }
M._S = S
local ENV

local function now() return (ENV and ENV.now or os.time)() end
local function once(key, fmt, ...)
    if S.logged[key] then return end
    S.logged[key] = true
    pcall(ENV.log.info, fmt, ...)
end
local function cancel(h)
    if h ~= nil and h ~= true and ENV.cancel then pcall(ENV.cancel, h) end
end

-- ---------------------------------------------------------------- the message, shown on the menu
local function stopShow() cancel(S.show) S.show = nil end

function M._showTick()
    local p = S.pending
    if not p then return true end
    if now() - p.at > (p.keep or M.FAIL_KEEP_S) then
        pcall(ENV.log.warn, "JOIN the join message was not shown in %d s: world is the menu: %s, menu open: %s, last error: %s", p.keep or M.FAIL_KEEP_S,
            tostring(S.sawMenuWorld), tostring(S.sawMenuOpen), tostring(S.showErr))
        S.pending = nil
        return true
    end
    S.sawMenuWorld = isMenu(ENV.worldName())
    if not S.sawMenuWorld then return false end
    local okO, isOpen = pcall(ENV.ui.menuOpen)
    if okO then S.sawMenuOpen = isOpen == true else S.sawMenuOpen = "error: " .. firstLine(isOpen) end
    -- the menu's presence is only logged: core's confirm raises when the title menu isn't there, and that is the check
    S.menuTicks = (S.menuTicks or 0) + 1
    if S.menuTicks < 4 then return false end -- about 2 s on the menu first (its widgets settle)
    local ok, err = pcall(ENV.ui.show, p.title, p.text)
    if not ok then
        -- a confirm may still be open from a moment ago: try again until the message expires
        S.showErr = firstLine(err)
        return false
    end
    S.pending, S.shown, S.lastFail = nil, S.shown + 1, now()
    pcall(ENV.log.info, "JOIN message shown: %s", p.title)
    return true
end

local function startShow()
    if S.show then return end
    local ok, h = pcall(ENV.loop, M.TICK_MS, function()
        local okT, done = pcall(M._showTick)
        if not okT then
            pcall(ENV.log.warn, "JOIN message loop failed: %s", firstLine(done))
            S.show, S.pending = nil, nil
            return true
        end
        if done then S.show = nil end
        return done == true
    end)
    if ok then S.show = h or true
    else pcall(ENV.log.warn, "JOIN the message loop could not start: %s", firstLine(h)) end
end

-- Queue a message for the title menu. keep: seconds it stays valid.
local function queue(kind, info, keep)
    local title, text = M.text(kind, info)
    if not title then
        pcall(ENV.log.warn, "JOIN no message could be built for %s", tostring(kind))
        return false
    end
    S.pending = { title = title, text = text, at = now(), keep = keep }
    S.menuTicks, S.showErr = 0, nil
    startShow()
    return true
end

-- ---------------------------------------------------------------- the client's check
function M._checkTick(gen, pkg, deadline)
    if gen ~= S.gen then return true end
    local raw = ENV.getShared(ENV.key)
    local dec, why = HM.decodeShared(type(raw) == "string" and raw or "")
    local status, list = "no-world", nil
    if dec then status, list = dec.status, dec.list
    else once("unreadable" .. gen, "JOIN the host's mod list is unreadable (%s); no map check", q(why)) return true end
    if status == "waiting" or status == "no-world" then
        if now() > deadline then
            once("timeout" .. gen, "JOIN no host mod list within %d s (status %s); staying in the level", M.WAIT_S, q(status))
            return true
        end
        return false
    end
    local v = M.judge(S.maps, pkg, list, status)
    if v.kind == "wait" then return false end
    if v.kind == "ok" then
        once("ok" .. gen, "JOIN map mod '%s' matches the host (host %s, here %s)", v.name, v.hostVersion, v.ownVersion)
        return true
    end
    if v.kind == "mismatch" then
        pcall(ENV.log.warn, "JOIN map mod '%s': the host has version %s, this machine %s; leaving to the main menu", v.name, v.hostVersion, v.ownVersion)
        if queue("mismatch", v, M.FAIL_KEEP_S) then
            local ok, err = pcall(ENV.leave)
            if not ok then pcall(ENV.log.error, "JOIN leaving to the main menu failed: %s", firstLine(err)) end
        end
        return true
    end
    once("v" .. gen, "JOIN no map check (%s); staying in the level", q(v.reason or v.kind))
    return true
end

local function startCheck(pkg)
    local gen = S.gen
    local deadline = now() + M.WAIT_S
    local ok, h = pcall(ENV.loop, M.TICK_MS, function()
        local okT, done = pcall(M._checkTick, gen, pkg, deadline)
        if not okT then
            pcall(ENV.log.warn, "JOIN check failed: %s", firstLine(done))
            if gen == S.gen then S.check = nil end
            return true
        end
        if done and gen == S.gen then S.check = nil end
        return done == true
    end)
    if ok then S.check = h or true
    else pcall(ENV.log.warn, "JOIN the check loop could not start: %s", firstLine(h)) end
end

-- ---------------------------------------------------------------- the world
-- Every map load (game thread, after core.net decided the role). fullName: the world's full name.
function M.onLoadMap(fullName)
    if not S.started then return false end
    S.gen = S.gen + 1
    local cameFromMenu = S.lastMenu == true
    S.lastMenu = isMenu(fullName)
    cancel(S.check) S.check = nil
    if S.hostId then
        local id = S.hostId
        S.hostId = nil
        local r = ENV.removeHost(id)
        pcall(ENV.log.info, "JOIN left the map mod '%s' out of the host's list (%s)", tostring(id):sub(1, 64), q(r))
    end
    if isMenu(fullName) then
        if S.pending then startShow() end
        return true
    end
    local pkg = M.worldPackage(fullName)
    local role = ENV.role()
    -- a world other than the menu: a join that was failing worked, or a match is on. The default map is not one: a failed
    -- join passes through it (twice in the measured run) on its way back to the menu, with its message queued.
    if pkg ~= M.DEFAULT_MAP then
        S.pending = nil
        stopShow()
    end
    -- A client without the map: its travel from the title menu fails and the engine loads the default map while the
    -- client connection is still there (measured in the first pair run: GraphicsWarmup with role client, then the menu;
    -- none of the game's failure events fired). The same world with another role, or after another world, is not a join.
    if pkg == M.DEFAULT_MAP and role == "client" and cameFromMenu then
        pcall(ENV.log.info, "JOIN a join from the title menu ended in the default map as a client: the lobby's map could not be loaded")
        queue("missing", {}, M.FAIL_KEEP_S)
        return true
    end
    local e = mapOf(S.maps, pkg)
    if not e then return true end
    if role == "host" then
        local payload, ent = M.hostEntry(S.maps, pkg)
        if not payload then
            pcall(ENV.log.warn, "JOIN map mod '%s' is not listed for the lobby: %s", e.folder, q(ent))
            return true
        end
        local r = ENV.addHost(payload)
        if type(r) == "string" and r:sub(1, 3) == "ok:" then
            S.hostId = ent.id
            pcall(ENV.log.info, "JOIN the host lists map mod '%s' %s (%s)", ent.id, ent.version, r)
        else
            pcall(ENV.log.warn, "JOIN the host could not list map mod '%s': %s", ent.id, q(r))
        end
    elseif role == "client" then
        startCheck(pkg)
    end
    return true
end

-- A join that failed on the title menu (the game's travel or network error). info: { folder = <validated or nil> }.
-- Called from the hooks; the world at that moment must be the menu (a failure inside a match is a different event).
function M.note(info)
    if not S.started then return false end
    if not isMenu(ENV.worldName()) then return false end
    if S.pending or now() - S.lastFail < M.FAIL_QUIET_S then return false end
    pcall(ENV.log.info, "JOIN the game reported a failed join on the title menu")
    return queue("missing", info, M.FAIL_KEEP_S)
end

function M.start(env)
    if S.started then return true end
    -- no map mod installed is fine: a client without the map still needs the failed join's message (CAP-3)
    if type(env) ~= "table" or type(env.maps) ~= "table" or type(env.log) ~= "table" then return false end
    for _, f in ipairs({ "role", "worldName", "getShared", "addHost", "removeHost", "leave", "loop" }) do
        if type(env[f]) ~= "function" then return false end
    end
    if type(env.ui) ~= "table" or type(env.ui.menuOpen) ~= "function" or type(env.ui.show) ~= "function" then return false end
    if type(env.key) ~= "string" then return false end
    ENV = env
    S.maps = env.maps
    S.started, S.lastFail, S.logged, S.pending = true, -1e9, {}, nil
    return true
end

function M.stop()
    if not ENV then return end
    cancel(S.check) cancel(S.show)
    S.check, S.show, S.pending = nil, nil, nil
    if S.hostId then pcall(ENV.removeHost, S.hostId) S.hostId = nil end
    S.started, S.lastMenu, S.menuTicks, S.showErr = false, nil, nil, nil
end

return M
