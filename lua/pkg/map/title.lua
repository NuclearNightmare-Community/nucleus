-- nucleus.map.title: a map mod's own name on the arrival screens (map mods v1 story 6, a map workspace request). Core's
-- own Lua state only; started from main.lua only when map.mods found a map mod, so with none installed nothing is polled or watched.
--
-- V8.3 names every custom map "Low Island": the lobby countdown (LobbyCountDown_C) sets TextBlock_1 from a fixed list of
-- GameState.LevelName keys (CravasseMap, SmallMap, ForestMap, else Low Island), and the touchdown notice after the lobby
-- (LobbyFade_C) types StatusReportString, set from native TouchdownStatus(LevelName). Measured on V8.3 (VM, 2026-12-01):
-- hooks on those widgets' Construct and AddUsernames never fire (post or pre, registered at the menu or again when the
-- widget is created), but NotifyOnNewObject on the two classes does. So a new widget of either class arms a 1 s poll
-- (main.lua's loop, M.tick) that re-finds the widgets by class and writes the installed map mod's own map.name over:
--   LobbyCountDown_C  -> TextBlock_1 (when it differs)
--   LobbyFade_C       -> StatusReportString (the typewriter reads it by substring each tick, so it types the new text)
-- The shown name comes only from the local scan (map/mods.lua, already validated; re-validated here). GameState.LevelName
-- is replicated and untrusted: it is only compared with the last segment of each installed map's level, never turned into
-- a path, a travel or a load. No match, a stock map, an ambiguous match or an invalid name leaves the game's text (an
-- unknown level logs one line). The touchdown line is the game's text "<place>, <region> (<date>)" with the place part
-- replaced by the mod's name, and its region by the mod's optional map.region ("<name>, <region> (<date>)", or
-- "<name> (<date>)" with none; the date part stays the game's own); a text that doesn't fit is left as it is and logged once. Every body runs under pcall; no
-- UObject is kept: the widgets are found again by class on every tick.
--
--   M.shownName(maps, levelName) -> name, region|nil | nil, why   never raises
--   M.touchdownText(stockText, name, region) -> text | nil, why   region optional (nil: none)
--   M.start(env) / M.arm() / M.tick() -> bool (keep looping) / M.stop()
--       env: { log, maps, find() -> { {kind="countdown"|"fade", widget=w}, ... }, levelName(widget) -> string|nil,
--              getTitle(widget), setTitle(widget, name), getStatus(widget) -> string|nil, setStatus(widget, text),
--              onNew(classPath, fn) (optional: fn runs when a widget of that class is created) }
local BASE = (...):gsub("%.map%.title$", "")
local MODS = require(BASE .. ".map.mods")
local M = {}

M.COUNTDOWN_CLASS = "/Game/Graphics/MainMenu/LobbyCountDown.LobbyCountDown_C"
M.FADE_CLASS = "/Game/Graphics/MainMenu/LobbyFade.LobbyFade_C"
M.MAX_LEVELNAME = 256
M.MAX_TEXT = 400
M.MAX_LOGGED = 16
-- the keys the game's own title list looks for (LevelName), and the places the touchdown text names for the stock maps and
-- for any other level (measured on V8.3: TouchdownStatus("SmallMap") = "Tower Island, Antarctica (December 1)", CravasseMap =
-- "Beardmore Glacier, Antarctica (December 1)", ForestMap = "Unmarked Island, East Siberian Sea (December 1)", any other
-- level, including "L_DemoMap" and "" = "Low Island, Antarctica (December 1)")
M.STOCK_KEYS = { "cravassemap", "smallmap", "forestmap" }
M.STOCK_NAMES = { "tower island", "low island", "unmarked island", "beardmore glacier" }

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
-- starts with "stock" for the game's own maps (nothing to log). The second result is that map's validated region, or nil.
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
    local region
    if found.region ~= nil then
        local r, whyR = MODS.validName(found.region)
        if not r then return nil, "the map region is invalid: " .. tostring(whyR) end
        region = r
    end
    return name, region
end

-- The touchdown line for `name`: the game's text is "<place>, <region> (<date>)"; when its place part holds exactly one stock
-- place, that whole part (place and region, which would be wrong for a custom map) is replaced: "<name> (<date>)", or
-- "<name>, <region> (<date>)" with the map's own `region`. A text without the "(<date>)" ending gets only the stock place
-- replaced (no region); no or several stock places leave the text as it is. An invalid region gives nil and why.
function M.touchdownText(stockText, name, region)
    if type(stockText) ~= "string" or #stockText == 0 or #stockText > M.MAX_TEXT then return nil, "no usable game text" end
    local n, why = MODS.validName(name)
    if not n then return nil, "invalid name: " .. tostring(why) end
    local r
    if region ~= nil then
        local whyR
        r, whyR = MODS.validName(region)
        if not r then return nil, "invalid region: " .. tostring(whyR) end
    end
    local head, tail = stockText:match("^(.-)( %([^()]*%))$")
    if head and #head > 0 then
        local lh, cnt = head:lower(), 0
        for _, s in ipairs(M.STOCK_NAMES) do if lh:find(s, 1, true) then cnt = cnt + 1 end end
        if cnt ~= 1 then return nil, cnt == 0 and "the game's text holds no stock place" or "the game's text holds several stock places" end
        local text = n .. (r and (", " .. r) or "") .. tail
        if #text > M.MAX_TEXT then return nil, "result too long" end
        return text
    end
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

-- ---------------------------------------------------------------- the service
local S = { started = false, logged = {}, nlogged = 0, armed = 0 }
M._S = S
M.ARM_TICKS = 1800 -- 30 minutes of 1 s ticks after the last new widget (a lobby lasts up to 10 minutes)
M.MAX_WIDGETS = 16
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
    local name, second = M.shownName(S.maps, lv) -- second: the region, or why there is no name
    if not name then
        if tostring(second):sub(1, 5) ~= "stock" then once("nomatch:" .. shown(lv), "info", "MAPTITLE game text kept: %s", tostring(second)) end
        return nil
    end
    return name, second
end

-- A LobbyCountDown_C widget. Returns true when it wrote the title.
function M.onCountdown(widget)
    if not S.started then return false end
    local name = nameFor(widget)
    if not name then return false end
    local okT, cur = pcall(ENV.getTitle, widget)
    if okT and cur == name then return false end
    local ok, err = pcall(ENV.setTitle, widget, name)
    if not ok then once("titlefail", "warn", "MAPTITLE the countdown title could not be written: %s", firstLine(err)) return false end
    once("title:" .. name, "info", "MAPTITLE countdown title set to '%s'", name)
    return true
end

-- A LobbyFade_C widget. Returns true when it wrote the touchdown text.
function M.onFade(widget)
    if not S.started then return false end
    local name, region = nameFor(widget)
    if not name then return false end
    local okG, stock = pcall(ENV.getStatus, widget)
    if not okG or type(stock) ~= "string" then once("getfail", "warn", "MAPTITLE the touchdown text could not be read: %s", firstLine(stock)) return false end
    if stock:sub(1, #name) == name then return false end -- already ours
    local text, why = M.touchdownText(stock, name, region)
    if not text then
        once("keep:" .. shown(stock), "warn", "MAPTITLE touchdown text kept (%s): '%s'", tostring(why), shown(stock))
        return false
    end
    local ok, err = pcall(ENV.setStatus, widget, text)
    if not ok then once("statusfail", "warn", "MAPTITLE the touchdown text could not be written: %s", firstLine(err)) return false end
    once("touchdown:" .. name, "info", "MAPTITLE touchdown text '%s' -> '%s'", shown(stock), shown(text))
    return true
end

-- A new widget of either class: poll for the next M.ARM_TICKS ticks.
function M.arm() S.armed = M.ARM_TICKS end

-- One poll: find the widgets and write the name. Returns true while the loop should go on. Cheap when not armed.
function M.tick()
    if not S.started then return false end
    if S.armed <= 0 then return true end
    S.armed = S.armed - 1
    local okF, list = pcall(ENV.find)
    if not okF then once("findfail", "warn", "MAPTITLE the widgets could not be looked up: %s", firstLine(list)) return true end
    if type(list) ~= "table" then return true end
    for i = 1, math.min(#list, M.MAX_WIDGETS) do
        local it = list[i]
        if type(it) == "table" and it.widget ~= nil then
            local okH, errH
            if it.kind == "countdown" then okH, errH = pcall(M.onCountdown, it.widget)
            elseif it.kind == "fade" then okH, errH = pcall(M.onFade, it.widget) end
            if okH == false then once("bodyfail", "warn", "MAPTITLE tick failed: %s", firstLine(errH)) end
        end
    end
    return true
end

function M.start(env)
    if S.started then return true end
    if type(env) ~= "table" or type(env.maps) ~= "table" or #env.maps == 0 or type(env.log) ~= "table" then return false end
    for _, f in ipairs({ "find", "levelName", "getTitle", "setTitle", "getStatus", "setStatus" }) do
        if type(env[f]) ~= "function" then return false end
    end
    ENV = env
    S.maps, S.started, S.logged, S.nlogged, S.armed = env.maps, true, {}, 0, 0
    if type(env.onNew) == "function" then
        for _, cls in ipairs({ M.COUNTDOWN_CLASS, M.FADE_CLASS }) do pcall(env.onNew, cls, M.arm) end
    end
    return true
end

function M.stop() S.started = false end

return M
