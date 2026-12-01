-- Unit tests for a map mod's own name on the arrival screens (map mods v1 story 6), outside the game: lua/pkg/map/title.lua
-- (the name match, the touchdown text, the hooks over fake widgets and a fake hook registry: every row of the story's I/O matrix).
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  texlua test/unit/map_title_test.lua
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
local VERSION = { name = "Nucleus", version = "0.56.0", floor = "0.1.0" }
package.preload["nucleus.version"] = function() return VERSION end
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

local T = require("nucleus.map.title")

local LEVEL = "/Game/Mods/DemoMap/Maps/L_DemoMap"
local NAME = "The Bunker"
local function maps() return { { folder = "DemoMap", level = LEVEL, name = NAME, version = "1.0.0", id = "x.demomap" } } end

-- ---------------------------------------------------------------- shownName
eq(T.shownName(maps(), "L_DemoMap"), NAME, "the level's own file name shows the map name")
eq(T.shownName(maps(), "l_demomap"), NAME, "case doesn't matter")
eq(T.shownName(maps(), "L_DemoMap.umap"), NAME, "a suffix after a dot is dropped")
eq(T.shownName(maps(), "/Game/Mods/DemoMap/Maps/L_DemoMap"), NAME, "a path's last segment is compared")
for _, stock in ipairs({ "CravasseMap", "SmallMap", "ForestMap", "smallmap", "UEDPIE_0_SmallMap" }) do
    local n, why = T.shownName(maps(), stock)
    ok(n == nil and tostring(why):sub(1, 5) == "stock", "stock map " .. stock .. " keeps the game's text", why)
end
do
    local n, why = T.shownName(maps(), "LowIslandMap")
    ok(n == nil and tostring(why):find("no installed map mod", 1, true), "an unknown level: no match, a reason", why)
end
for _, bad in ipairs({ "", "x/..", "a b", "L_DemoMap;rm", "../../x", "L_DemoMap\n", "\0" }) do
    ok(T.shownName(maps(), bad) == nil, "hostile level name '" .. bad:gsub("[^%g ]", "?") .. "' matches nothing")
end
eq(T.shownName(maps(), nil), nil, "level name nil")
eq(T.shownName(maps(), 5), nil, "level name a number")
eq(T.shownName(maps(), {}), nil, "level name a table")
eq(T.shownName(maps(), string.rep("a", 5000)), nil, "level name of 5000 bytes")
eq(T.shownName(nil, "L_DemoMap"), nil, "no maps")
eq(T.shownName({ 5, "x", {} }, "L_DemoMap"), nil, "junk entries")
eq(T.shownName({ { level = 5, name = NAME } }, "L_DemoMap"), nil, "an entry with a numeric level")
do
    local m = maps()
    m[#m + 1] = { folder = "Other", level = "/Game/Mods/Other/Maps/L_DemoMap", name = "Other", version = "1.0.0", id = "x.other" }
    local n, why = T.shownName(m, "L_DemoMap")
    ok(n == nil and tostring(why):find("more than one", 1, true), "two map mods with one level file name: ambiguous, game text", why)
    m[2].level = "/Game/Mods/Other/Maps/L_Other"
    eq(T.shownName(m, "L_Other"), "Other", "the second map is found by its own level")
end
for _, badName in ipairs({ "", string.rep("n", 65), "a\7b", " lead", "trail ", "a<b", "bad\255", 7 }) do
    local m = maps(); m[1].name = badName
    ok(T.shownName(m, "L_DemoMap") == nil, "an invalid map name (" .. tostring(badName):gsub("[^%g ]", "?") .. ") keeps the game's text")
end
do
    local m = maps(); m[1].level = "/Game/Mods/DemoMap/Maps/SmallMap"
    ok(T.shownName(m, "SmallMap") == nil, "a map mod can't take a stock key")
end

-- ---------------------------------------------------------------- touchdownText
eq(T.touchdownText("Touchdown on Low Island", NAME), "Touchdown on The Bunker", "the stock name is replaced")
eq(T.touchdownText("touchdown on LOW ISLAND", NAME), "touchdown on The Bunker", "in any case")
eq(T.touchdownText("Low Island: arrived at Low Island", NAME), "The Bunker: arrived at The Bunker", "every occurrence")
eq(T.touchdownText("Tower Island status", "50%s Map"), "50%s Map status", "a % in the name is literal")
ok(T.touchdownText("Touchdown on Mars", NAME) == nil, "no stock name in the text: left as it is")
ok(T.touchdownText("Low Island and The Forest", NAME) == nil, "two stock names: left as it is")
ok(T.touchdownText("", NAME) == nil, "empty game text")
ok(T.touchdownText(nil, NAME) == nil, "nil game text")
ok(T.touchdownText(5, NAME) == nil, "numeric game text")
ok(T.touchdownText(string.rep("x", 5000), NAME) == nil, "5000-byte game text")
ok(T.touchdownText("Low Island", nil) == nil, "nil name")
ok(T.touchdownText("Low Island", "a\7b") == nil, "a control character in the name")
ok(T.touchdownText("Low Island", string.rep("n", 65)) == nil, "a 65-character name")

-- ---------------------------------------------------------------- the service over fakes
local function harness(levelName, maplist, stockStatus)
    local h = { logs = {}, hooks = {}, title = nil, status = stockStatus, writes = 0 }
    local function lg(level) return function(fmt, ...) h.logs[#h.logs + 1] = level .. " " .. string.format(fmt, ...) end end
    h.env = {
        log = { info = lg("info"), warn = lg("warn"), error = lg("error") }, maps = maplist or maps(),
        registerHook = function(path, fn) if h.missing and h.missing[path] then error("no function " .. path, 0) end h.hooks[path] = fn return true end,
        levelName = function() if h.noLevel then error("no game state", 0) end return levelName end,
        setTitle = function(_, n) if h.failTitle then error("no widget", 0) end h.title = n h.writes = h.writes + 1 end,
        getStatus = function() return h.status end,
        setStatus = function(_, t) if h.failStatus then error("no property", 0) end h.status = t h.writes = h.writes + 1 end,
    }
    return h
end
local function logged(h, pat) for _, l in ipairs(h.logs) do if l:find(pat) then return true end end return false end
local CD, FADE = T.COUNTDOWN .. "Construct", T.FADE .. "Construct"

do -- a map mod level: both texts, host and client alike (the hooks don't look at the role)
    T.stop()
    local h = harness("L_DemoMap", nil, "Touchdown on Low Island")
    ok(T.start(h.env), "start with a map mod")
    ok(T.hook(), "all hooks registered")
    ok(h.hooks[CD] and h.hooks[T.COUNTDOWN .. "AddUsernames"] and h.hooks[FADE], "the three hooks are the countdown's Construct and AddUsernames and the fade's Construct")
    h.hooks[CD]({})
    eq(h.title, NAME, "countdown title written")
    h.title = nil
    h.hooks[T.COUNTDOWN .. "AddUsernames"]({})
    eq(h.title, NAME, "written again after the game's own AddUsernames reset")
    h.hooks[FADE]({})
    eq(h.status, "Touchdown on The Bunker", "touchdown text written")
    ok(logged(h, "countdown title set to 'The Bunker'"), "the title line is logged")
    ok(logged(h, "touchdown text"), "the touchdown line is logged")
    local n = 0
    for _, l in ipairs(h.logs) do if l:find("countdown title set", 1, true) then n = n + 1 end end
    eq(n, 1, "the title line is logged once, not per AddUsernames")
    T.stop()
end
do -- a stock map: nothing written, nothing logged
    local h = harness("SmallMap", nil, "Touchdown on Tower Island")
    T.start(h.env) T.hook()
    h.hooks[CD]({}) h.hooks[FADE]({})
    ok(h.title == nil and h.status == "Touchdown on Tower Island" and h.writes == 0, "stock map: the game's text is untouched")
    eq(#h.logs, 0, "stock map: no log line")
    T.stop()
end
do -- unknown level: untouched, one log line however often
    local h = harness("Evil;Level", nil, "Touchdown on Low Island")
    T.start(h.env) T.hook()
    for _ = 1, 5 do h.hooks[CD]({}) h.hooks[FADE]({}) end
    ok(h.title == nil and h.writes == 0, "unknown level: nothing written")
    eq(#h.logs, 1, "unknown level: one log line")
    T.stop()
    h = harness("OddLevel", nil, "Touchdown on Low Island")
    T.start(h.env) T.hook()
    for _ = 1, 5 do h.hooks[CD]({}) h.hooks[FADE]({}) end
    eq(#h.logs, 1, "an unknown plain level: one log line")
    ok(h.writes == 0, "an unknown plain level: nothing written")
    T.stop()
end
do -- an unrecognised touchdown text: left as it is, logged once with the text (the measurement)
    local h = harness("L_DemoMap", nil, "Welcome somewhere")
    T.start(h.env) T.hook()
    h.hooks[FADE]({}) h.hooks[FADE]({})
    eq(h.status, "Welcome somewhere", "the touchdown text stays when no stock name is in it")
    eq(#h.logs, 1, "one WARN line")
    ok(logged(h, "Welcome somewhere"), "the line holds the game's text")
    T.stop()
end
do -- widget or property missing: nothing written, one line, no throw
    local h = harness("L_DemoMap", nil, "Touchdown on Low Island")
    T.start(h.env) T.hook()
    h.failTitle, h.failStatus = true, true
    ok(pcall(h.hooks[CD], {}) and pcall(h.hooks[FADE], {}), "no throw when the members are missing")
    ok(h.title == nil and h.status == "Touchdown on Low Island", "nothing written")
    ok(logged(h, "could not be written"), "a line says why")
    h.failTitle = false
    h.noLevel = true
    ok(pcall(h.hooks[CD], {}), "no throw when the game state is missing")
    ok(logged(h, "level name could not be read"), "a line for the missing game state")
    h.status = 7
    h.noLevel = false
    ok(pcall(h.hooks[FADE], {}), "no throw when the status isn't text")
    T.stop()
end
do -- hooks whose class isn't loaded yet are retried
    local h = harness("L_DemoMap", nil, "Touchdown on Low Island")
    h.missing = { [FADE] = true }
    T.start(h.env)
    ok(not T.hook(), "one hook missing: not done")
    ok(h.hooks[CD] ~= nil and h.hooks[FADE] == nil, "the others are in")
    h.missing = nil
    ok(T.hook(), "the retry completes")
    local count = 0
    for _ in pairs(h.hooks) do count = count + 1 end
    eq(count, 3, "three hooks, none twice")
    T.stop()
end
do -- start refusals
    local h = harness("L_DemoMap")
    T.stop()
    ok(not T.start(nil), "start(nil)")
    ok(not T.start(5), "start(5)")
    ok(not T.start({}), "start({})")
    local e = h.env; e.maps = {}
    ok(not T.start(e), "no map mod installed: nothing is hooked")
    e = harness("L_DemoMap").env; e.setTitle = nil
    ok(not T.start(e), "a missing adapter function")
    ok(not T.hook(), "hook() before start")
    ok(not T.onCountdown({}) and not T.onFade({}), "the handlers do nothing before start")
end

print(("map_title_test: %d passed, %d failed"):format(pass, fail))
if fail > 0 then os.exit(1) end
