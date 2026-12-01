-- nucleus.map.title: a map mod's own name on the arrival screens (map mods v1 story 6, a map workspace request). Core's
-- own Lua state only; started from main.lua only when map.mods found a map mod, so with none installed nothing is hooked.
--
-- V8.3 names every custom map "Low Island": the lobby countdown (LobbyCountDown_C) sets TextBlock_1 from a fixed list of
-- GameState.LevelName keys (CravasseMap, SmallMap, ForestMap, else Low Island), and the touchdown notice after the lobby
-- (LobbyFade_C) types StatusReportString, which Construct sets from native TouchdownStatus(LevelName). Post-hooks write the
-- installed map mod's own map.name over both:
--   LobbyCountDown_C:Construct and :AddUsernames (both re-run the game's title code)  -> TextBlock_1
--   LobbyFade_C:Construct                                                             -> StatusReportString (the typewriter
--       reads it by substring each tick, so the overwrite is typed from its start)
-- The shown name comes only from the local scan (map/mods.lua, already validated; re-validated here). GameState.LevelName
-- is replicated and untrusted: it is only compared with the last segment of each installed map's level, never turned into
-- a path, a travel or a load. No match, a stock map, an ambiguous match or an invalid name leaves the game's text (an
-- unknown level logs one line). The touchdown line is the game's own text for the level with its stock map name replaced
-- by the mod's; text that holds no single stock map name is left as it is and logged once (a measured format is needed).
-- Every hook body runs under pcall; no UObject is kept: the widget is only used inside its own hook call.
--
--   M.shownName(maps, levelName) -> name | nil, why   never raises
--   M.touchdownText(stockText, name) -> text | nil, why
--   M.start(env) / M.hook() / M.stop()
--       env: { log, maps, registerHook(path, fn) -> bool, levelName(widget) -> string|nil, setTitle(widget, name),
--              getStatus(widget) -> string|nil, setStatus(widget, text) }
local BASE = (...):gsub("%.map%.title$", "")
local MODS = require(BASE .. ".map.mods")
local M = {}

M.COUNTDOWN = "/Game/Graphics/MainMenu/LobbyCountDown.LobbyCountDown_C:"
M.FADE = "/Game/Graphics/MainMenu/LobbyFade.LobbyFade_C:"
M.MAX_LEVELNAME = 256
M.MAX_TEXT = 400
M.MAX_LOGGED = 16
-- the keys the game's own title list looks for (LevelName), and the names it and the touchdown text give the stock maps
M.STOCK_KEYS = { "cravassemap", "smallmap", "forestmap" }
M.STOCK_NAMES = { "tower island", "low island", "the forest", "the crevasse" }

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
local function shown(v) return (tostring(v):sub(1, 64):gsub("[^\32-\126]", "?")) end

local function isStockKey(l)
    for _, k in ipairs(M.STOCK_KEYS) do if l == k then return true end end
    return false
end
local function hasStockKey(l)
    for _, k in ipairs(M.STOCK_KEYS) do if l:find(k, 1, true) then return true end end
    return false
end

-- The name to show for the world whose GameState.LevelName is `levelName`: the map.name of the one installed map mod whose
-- level's last segment equals it (any case; LevelName may hold a path or a suffix after a dot). nil and why otherwise; why
-- starts with "stock" for the game's own maps (nothing to log).
function M.shownName(maps, levelName)
    if type(maps) ~= "table" then return nil, "no maps" end
    if type(levelName) ~= "string" or #levelName == 0 or #levelName > M.MAX_LEVELNAME then return nil, "no usable level name" end
    local seg = (levelName:match("([^/\\]+)$") or ""):match("^([^%.]+)") or ""
    if not seg:match("^[A-Za-z0-9_%-]+$") then return nil, "level name is not a plain name" end
    local want = seg:lower()
    if isStockKey(want) then return nil, "stock map" end
    local found
    for _, e in ipairs(maps) do
        if type(e) == "table" and type(e.level) == "string" then
            local last = e.level:match("([^/]+)$")
            if last and last:lower() == want then
                if found then return nil, "more than one installed map mod has the level " .. shown(seg) end
                found = e
            end
        end
    end
    if not found then
        if hasStockKey(want) then return nil, "stock map" end
        return nil, "no installed map mod has the level " .. shown(seg)
    end
    local name, why = MODS.validName(found.name)
    if not name then return nil, "the map name is invalid: " .. tostring(why) end
    return name
end

-- The touchdown line for `name`: the game's own text with its stock map name (exactly one distinct one) replaced.
function M.touchdownText(stockText, name)
    if type(stockText) ~= "string" or #stockText == 0 or #stockText > M.MAX_TEXT then return nil, "no usable game text" end
    local n, why = MODS.validName(name)
    if not n then return nil, "invalid name: " .. tostring(why) end
    local lower = stockText:lower()
    local hit, count = nil, 0
    for _, s in ipairs(M.STOCK_NAMES) do
        if lower:find(s, 1, true) then hit, count = s, count + 1 end
    end
    if count ~= 1 then return nil, count == 0 and "the game's text holds no stock map name" or "the game's text holds several stock map names" end
    local out, pos = {}, 1
    while true do
        local a, b = lower:find(hit, pos, true)
        if not a then break end
        out[#out + 1] = stockText:sub(pos, a - 1)
        out[#out + 1] = n
        pos = b + 1
    end
    out[#out + 1] = stockText:sub(pos)
    local text = table.concat(out)
    if #text > M.MAX_TEXT then return nil, "result too long" end
    return text
end

-- ---------------------------------------------------------------- the hooks
local S = { started = false, logged = {}, nlogged = 0, hooked = {} }
M._S = S
local ENV

local function once(key, level, fmt, ...)
    if S.logged[key] or S.nlogged >= M.MAX_LOGGED then return end
    S.logged[key] = true
    S.nlogged = S.nlogged + 1
    pcall(ENV.log[level], fmt, ...)
end

local function nameFor(widget)
    local okL, lv = pcall(ENV.levelName, widget)
    if not okL then once("lvfail", "warn", "MAPTITLE the world's level name could not be read: %s", firstLine(lv)) return nil end
    local name, why = M.shownName(S.maps, lv)
    if not name then
        if tostring(why):sub(1, 5) ~= "stock" then once("nomatch:" .. shown(lv), "info", "MAPTITLE game text kept: %s", tostring(why)) end
        return nil
    end
    return name
end

-- LobbyCountDown_C Construct / AddUsernames post-hook. Returns true when it wrote the title.
function M.onCountdown(widget)
    if not S.started then return false end
    local name = nameFor(widget)
    if not name then return false end
    local ok, err = pcall(ENV.setTitle, widget, name)
    if not ok then once("titlefail", "warn", "MAPTITLE the countdown title could not be written: %s", firstLine(err)) return false end
    once("title:" .. name, "info", "MAPTITLE countdown title set to '%s'", name)
    return true
end

-- LobbyFade_C Construct post-hook. Returns true when it wrote the touchdown text.
function M.onFade(widget)
    if not S.started then return false end
    local name = nameFor(widget)
    if not name then return false end
    local okG, stock = pcall(ENV.getStatus, widget)
    if not okG or type(stock) ~= "string" then once("getfail", "warn", "MAPTITLE the touchdown text could not be read: %s", firstLine(stock)) return false end
    local text, why = M.touchdownText(stock, name)
    if not text then
        once("keep:" .. shown(stock), "warn", "MAPTITLE touchdown text kept (%s): '%s'", tostring(why), shown(stock))
        return false
    end
    local ok, err = pcall(ENV.setStatus, widget, text)
    if not ok then once("statusfail", "warn", "MAPTITLE the touchdown text could not be written: %s", firstLine(err)) return false end
    once("touchdown:" .. name, "info", "MAPTITLE touchdown text '%s' -> '%s'", shown(stock), shown(text))
    return true
end

local HOOKS = {
    { path = M.COUNTDOWN .. "Construct", fn = "onCountdown" },
    { path = M.COUNTDOWN .. "AddUsernames", fn = "onCountdown" },
    { path = M.FADE .. "Construct", fn = "onFade" },
}

-- Register the hooks that aren't yet (their classes may not be loaded until a lobby); true when all are. Called from the
-- main.lua retry loop and every map load.
function M.hook()
    if not S.started then return false end
    local missing = 0
    for _, h in ipairs(HOOKS) do
        if not S.hooked[h.path] then
            local ok, r = pcall(ENV.registerHook, h.path, function(widget)
                local okH, errH = pcall(M[h.fn], widget)
                if not okH then pcall(ENV.log.warn, "MAPTITLE hook failed: %s", firstLine(errH)) end
            end)
            if ok and r == true then S.hooked[h.path] = true else missing = missing + 1 end
        end
    end
    return missing == 0
end

function M.start(env)
    if S.started then return true end
    if type(env) ~= "table" or type(env.maps) ~= "table" or #env.maps == 0 or type(env.log) ~= "table" then return false end
    for _, f in ipairs({ "registerHook", "levelName", "setTitle", "getStatus", "setStatus" }) do
        if type(env[f]) ~= "function" then return false end
    end
    ENV = env
    S.maps, S.started, S.logged, S.nlogged, S.hooked = env.maps, true, {}, 0, {}
    return true
end

function M.stop() S.started = false end

return M
