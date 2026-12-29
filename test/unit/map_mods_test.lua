-- Unit tests for installed map mods in Create World's MAP choice (map mods v1 story 2, CAP-2), outside the game:
-- lua/pkg/map/mods.lua (the block reader and the scan over a fake file system: every row of the story's I/O matrix) and
-- lua/pkg/map/choice.lua (the pure pick/missing, the screen tick over fake widgets, the create-session success hook).
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  texlua test/unit/map_mods_test.lua
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
local VERSION = { name = "Nucleus", version = "0.57.0", floor = "0.1.0", mapFloor = "0.56.0" }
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

local MODS = require("nucleus.map.mods")
local CH = require("nucleus.map.choice")

-- ---------------------------------------------------------------- a fake file system
local MODSDIR, PAKS = "C:\\g\\ue4ss\\Mods", "C:\\g\\Content\\Paks"
local function fakeFs(spec)
    -- spec: { modsTxt = text|nil, mods = { Folder = { json = text|nil, enabled = bool } }, paks = { names } }
    local files = {}
    if spec.modsTxt then files[MODSDIR .. "\\mods.txt"] = spec.modsTxt end
    local dirs = {}
    for folder, m in pairs(spec.mods or {}) do
        dirs[#dirs + 1] = folder
        if m.json then files[MODSDIR .. "\\" .. folder .. "\\mod.json"] = m.json end
        if m.enabled then files[MODSDIR .. "\\" .. folder .. "\\enabled.txt"] = "" end
    end
    local fs = {}
    function fs.exists(p) return files[p] ~= nil end
    function fs.readFile(p, max)
        local t = files[p]
        if t == nil then return nil, "missing" end
        if #t > max then return nil, "too big" end
        return t
    end
    function fs.listDir(p)
        if p == MODSDIR then return { dirs = dirs, files = {} } end
        if p == PAKS then return { dirs = {}, files = spec.paks or {} } end
        return nil, "unknown"
    end
    return fs, { mods = MODSDIR, paks = PAKS }
end
local function dep(need) return ('"dependsOn": [ { "id": "nuclearnightmare-community.nucleus", "version": "%s" } ]'):format(need) end
local DEP = dep(">=0.56.0")
local function mj(folder, name, extra, need)
    local m = ('"map": { "level": "/Game/Mods/%s/Maps/L_%s", "name": "%s", "credits": "CREDITS.md" }'):format(folder, folder, name)
    local d = need == false and "" or (dep(need or ">=0.56.0") .. ", ")
    return '{ "id": "x.' .. folder:lower() .. '", "version": "1.2.3", ' .. d .. m .. (extra or "") .. " }"
end
local function scan(spec) local fs, paths = fakeFs(spec) return MODS.scan(fs, paths) end
local function names(r) local t = {} for _, m in ipairs(r.maps) do t[#t + 1] = m.name end return table.concat(t, "|") end
local function skippedWhy(r, folder) for _, s in ipairs(r.skipped) do if s.folder == folder then return s.why, s.quiet end end end

-- ---------------------------------------------------------------- matrix: installed + enabled
do
    local r = scan({ modsTxt = "Keybinds : 1\nBunker : 1\n", mods = { Bunker = { json = mj("Bunker", "The Bunker") } }, paks = { "Bunker_P.pak" } })
    eq(#r.maps, 1, "valid map installed and on: one map")
    local m = r.maps[1] or {}
    eq(m.name, "The Bunker", "the shown name")
    eq(m.level, "/Game/Mods/Bunker/Maps/L_Bunker", "the level")
    eq(m.folder, "Bunker", "the folder")
    eq(m.credits, "CREDITS.md", "the credits file")
    eq(m.version, "1.2.3", "the version")
    eq(#r.skipped, 0, "nothing skipped")
    -- enabled.txt counts as on, too
    local r2 = scan({ mods = { Bunker = { json = mj("Bunker", "The Bunker"), enabled = true } }, paks = { "bunker_p.PAK" } })
    eq(#r2.maps, 1, "enabled.txt and a pak spelled in another case: on")
end
-- ---------------------------------------------------------------- matrix: no map mods
do
    local r = scan({ modsTxt = "Foo : 1\n", mods = { Foo = { json = '{ "id": "a.foo", "version": "1.0.0" }' }, Bar = {} }, paks = { "Foo_P.pak" } })
    eq(#r.maps, 0, "no map mods: no maps")
    eq(#r.skipped, 0, "no map mods: nothing skipped, nothing logged")
    local r2 = scan({ mods = {}, paks = {} })
    eq(#r2.maps + #r2.skipped, 0, "empty folders")
    local r3 = scan({ mods = { Foo = { json = "not json at all" } } })
    eq(#r3.maps + #r3.skipped, 0, "a mod.json that doesn't parse is an ordinary mod's problem, not ours")
end
-- ---------------------------------------------------------------- matrix: turned off / pak disabled / pak missing
do
    local r = scan({ modsTxt = "Bunker : 0\n", mods = { Bunker = { json = mj("Bunker", "The Bunker") } }, paks = { "Bunker_P.pak" } })
    eq(#r.maps, 0, "mods.txt 0: option absent")
    local why, quiet = skippedWhy(r, "Bunker")
    ok(why ~= nil and quiet == true, "turned off: a quiet skip", why)
    local r2 = scan({ modsTxt = "Bunker : 1\n", mods = { Bunker = { json = mj("Bunker", "The Bunker") } }, paks = { "Bunker_P.pak.disabled" } })
    eq(#r2.maps, 0, "pak disabled: option absent")
    eq(select(2, skippedWhy(r2, "Bunker")), true, "pak disabled: quiet")
    local r3 = scan({ modsTxt = "Bunker : 1\n", mods = { Bunker = { json = mj("Bunker", "The Bunker") } }, paks = {} })
    eq(#r3.maps, 0, "no pak: option absent")
    local r4 = scan({ modsTxt = "; Bunker : 1\nBunker:1;\n", mods = { Bunker = { json = mj("Bunker", "The Bunker") } }, paks = { "Bunker_P.pak" } })
    eq(#r4.maps, 0, "commented mods.txt lines don't turn it on")
end
-- ---------------------------------------------------------------- matrix: invalid blocks
local function invalid(label, json, folder)
    folder = folder or "Bad"
    local r = scan({ modsTxt = folder .. " : 1\n", mods = { [folder] = { json = json } }, paks = { folder .. "_P.pak" } })
    eq(#r.maps, 0, label .. ": skipped")
    local why, quiet = skippedWhy(r, folder)
    ok(why ~= nil and quiet == false, label .. ": one logged reason", tostring(why))
    ok(#r.skipped == 1, label .. ": exactly one line", #r.skipped)
    return why
end
invalid("level outside own folder", '{ "map": { "level": "/Game/Mods/Other/Maps/L", "name": "Bad Map" } }')
invalid("level in the game's own content", '{ "map": { "level": "/Game/Maps/Gameplay", "name": "Bad Map" } }')
invalid("level with ..", '{ "map": { "level": "/Game/Mods/Bad/../Other/L", "name": "Bad Map" } }')
invalid("level with an option", '{ "map": { "level": "/Game/Mods/Bad/L?listen", "name": "Bad Map" } }')
invalid("level with a dot", '{ "map": { "level": "/Game/Mods/Bad/L.L", "name": "Bad Map" } }')
invalid("level with //", '{ "map": { "level": "/Game/Mods/Bad//L", "name": "Bad Map" } }')
invalid("level with a trailing /", '{ "map": { "level": "/Game/Mods/Bad/L/", "name": "Bad Map" } }')
invalid("level with nothing after the folder", '{ "map": { "level": "/Game/Mods/Bad/", "name": "Bad Map" } }')
invalid("level with a space", '{ "map": { "level": "/Game/Mods/Bad/L 1", "name": "Bad Map" } }')
invalid("level too long", '{ "map": { "level": "/Game/Mods/Bad/' .. string.rep("a", 300) .. '", "name": "Bad Map" } }')
invalid("level is a number", '{ "map": { "level": 5, "name": "Bad Map" } }')
invalid("level missing", '{ "map": { "name": "Bad Map" } }')
invalid("name is a number", '{ "map": { "level": "/Game/Mods/Bad/L", "name": 7 } }')
invalid("name missing", '{ "map": { "level": "/Game/Mods/Bad/L" } }')
invalid("name empty", '{ "map": { "level": "/Game/Mods/Bad/L", "name": "" } }')
invalid("name too long", '{ "map": { "level": "/Game/Mods/Bad/L", "name": "' .. string.rep("n", 65) .. '" } }')
invalid("name with a control character", '{ "map": { "level": "/Game/Mods/Bad/L", "name": "a\\u0007b" } }')
invalid("name with a no-break space", '{ "map": { "level": "/Game/Mods/Bad/L", "name": "a b" } }')
invalid("name with a zero-width space", '{ "map": { "level": "/Game/Mods/Bad/L", "name": "Tower​Island" } }')
invalid("name with a right-to-left override", '{ "map": { "level": "/Game/Mods/Bad/L", "name": "a‮b" } }')
invalid("name with a byte order mark", '{ "map": { "level": "/Game/Mods/Bad/L", "name": "a﻿b" } }')
invalid("name with a leading space", '{ "map": { "level": "/Game/Mods/Bad/L", "name": " lead" } }')
invalid("name with a backslash", '{ "map": { "level": "/Game/Mods/Bad/L", "name": "a\\\\b" } }')
invalid("name with a quote", '{ "map": { "level": "/Game/Mods/Bad/L", "name": "a\\"b" } }')
invalid("credits is a number", '{ "map": { "level": "/Game/Mods/Bad/L", "name": "Bad Map", "credits": 3 } }')
invalid("credits is a path", '{ "map": { "level": "/Game/Mods/Bad/L", "name": "Bad Map", "credits": "../x.md" } }')
invalid("credits with a slash", '{ "map": { "level": "/Game/Mods/Bad/L", "name": "Bad Map", "credits": "a/b.md" } }')
-- map.region (game-update V8.3.3 story 78): optional, same rules as the name
do
    local function reg(v) return '{ "map": { "level": "/Game/Mods/Bad/L", "name": "Bad Map", "region": ' .. v .. ' } }' end
    local r0 = scan({ modsTxt = "Bunker : 1\n", mods = { Bunker = { json = mj("Bunker", "The Bunker") } }, paks = { "Bunker_P.pak" } })
    eq(r0.maps[1] and r0.maps[1].region, nil, "an absent region: valid, region nil")
    eq(#r0.maps, 1, "an absent region: the map is kept")
    local function one(v) return scan({ modsTxt = "Bunker : 1\n", mods = { Bunker = { json = '{ ' .. DEP .. ', "map": { "level": "/Game/Mods/Bunker/L", "name": "The Bunker", "region": ' .. v .. ' } }' } }, paks = { "Bunker_P.pak" } }) end
    eq(one('"Antarctica"').maps[1] and one('"Antarctica"').maps[1].region, "Antarctica", "a good region is kept")
    eq(#one('"' .. string.rep("r", 64) .. '"').maps, 1, "a 64-character region is valid")
    for label, v in pairs({
        empty = '""', long = '"' .. string.rep("r", 65) .. '"', number = "5", null = "null", array = "[]", ["leading space"] = '" x"', ["trailing space"] = '"x "',
        control = '"a\\u0007b"', lt = '"a<b"', gt = '"a>b"', quote = '"a\\"b"', backslash = '"a\\\\b"', pipe = '"a|b"',
        zwsp = '"a\\u200bb"', nbsp = '"a\\u00a0b"', bom = '"a\\ufeffb"',
    }) do
        local why = invalid("region " .. label, reg(v))
        ok(type(why) == "string" and why:sub(1, 11) == "map.region:", "region " .. label .. ": reason names map.region", why)
    end
end
invalid("map is a string", '{ "map": "yes" }')
invalid("map is an array", '{ "map": [ 1 ] }')
invalid("map is null", '{ "map": null }')
invalid("map is empty", '{ "map": {} }')
do -- an oversize mod.json is no map block we can read: ignored like any unreadable mod.json
    local big = '{ "map": { "level": "/Game/Mods/Big/L", "name": "Big Map" }, "pad": "' .. string.rep("x", 70000) .. '" }'
    local r = scan({ modsTxt = "Big : 1\n", mods = { Big = { json = big } }, paks = { "Big_P.pak" } })
    eq(#r.maps, 0, "oversize mod.json: no map")
end
-- ---------------------------------------------------------------- matrix: duplicates and stock names
do
    local r = scan({ modsTxt = "Alpha : 1\nBeta : 1\nGamma : 1\nDelta : 1\n", mods = {
        Alpha = { json = mj("Alpha", "Same Name") }, Beta = { json = mj("Beta", "same name") },
        Gamma = { json = mj("Gamma", "Low Island") }, Delta = { json = mj("Delta", "Delta Place") } },
        paks = { "Alpha_P.pak", "Beta_P.pak", "Gamma_P.pak", "Delta_P.pak" } })
    eq(names(r), "Same Name|Delta Place", "the first of two equal names (by folder), a stock name's mod skipped")
    -- ordered by folder name: Alpha, Delta
    ok(skippedWhy(r, "Beta") ~= nil, "the later duplicate is skipped with a reason")
    ok(skippedWhy(r, "Gamma") ~= nil and select(2, skippedWhy(r, "Gamma")) == false, "a stock name is skipped with a logged reason")
    for _, stock in ipairs(MODS.STOCK) do
        local rs = scan({ modsTxt = "S : 1\n", mods = { S = { json = mj("S", stock:upper()) } }, paks = { "S_P.pak" } })
        eq(#rs.maps, 0, "stock name '" .. stock .. "' (any case) refused")
    end
end
do -- the cap
    local spec = { modsTxt = "", mods = {}, paks = {} }
    for i = 1, MODS.MAX_MAPS + 5 do
        local f = ("M%02d"):format(i)
        spec.modsTxt = spec.modsTxt .. f .. " : 1\n"
        spec.mods[f] = { json = mj(f, "Map " .. i) }
        spec.paks[#spec.paks + 1] = f .. "_P.pak"
    end
    local r = scan(spec)
    eq(#r.maps, MODS.MAX_MAPS, "at most MAX_MAPS maps")
    eq(#r.skipped, 5, "the rest skipped with a reason")
end
-- ---------------------------------------------------------------- matrix: a map built for another core (map service story 29)
do
    local function one(need, extra)
        local spec = { modsTxt = "Bunker : 1\n", mods = { Bunker = { json = mj("Bunker", "The Bunker", nil, need) } }, paks = { "Bunker_P.pak" } }
        for k, v in pairs(extra or {}) do spec[k] = v end
        return scan(spec)
    end
    local function listed(need) local r = one(need) return #r.maps == 1 and #r.refused == 0 end
    ok(listed(">=0.56.0"), "need at the floor: listed")
    ok(listed("^0.57.0"), "caret need at the running version: listed")
    ok(listed("0.57.0"), "bare need: listed")
    local function refused(need, kind, needWant, label)
        local r = one(need)
        eq(#r.maps, 0, label .. ": not listed")
        local e = r.refused[1] or {}
        eq(e.kind, kind, label .. ": kind")
        eq(e.need, needWant, label .. ": need")
        eq(e.level, "/Game/Mods/Bunker/Maps/L_Bunker", label .. ": its level is guarded")
        eq(e.on, true, label .. ": on")
        local why, quiet = skippedWhy(r, "Bunker")
        ok(why ~= nil and quiet == false and #r.skipped == 1, label .. ": one logged line", tostring(why))
    end
    refused("^0.54.0", "old", "0.54.0", "old caret need")
    refused(">=0.6.0", "old", "0.6.0", "old need")
    refused(false, "old", nil, "no dependsOn")
    refused("0.5 - 1", "old", nil, "unreadable need")
    refused(">=9.0.0", "newer", "9.0.0", "a newer core is needed")
    -- shapes of dependsOn
    local function json(d) return '{ ' .. d .. ' "map": { "level": "/Game/Mods/Bunker/L", "name": "The Bunker" } }' end
    local function shape(d, label)
        local r = scan({ modsTxt = "Bunker : 1\n", mods = { Bunker = { json = json(d) } }, paks = { "Bunker_P.pak" } })
        ok(#r.maps == 0 and #r.refused == 1 and r.refused[1].kind == "old", "refused: " .. label)
    end
    shape("", "no key")
    shape('"dependsOn": [],', "empty list")
    shape('"dependsOn": "nucleus",', "a string")
    shape('"dependsOn": null,', "null")
    shape('"dependsOn": [ 5, "x", null ],', "junk entries")
    shape('"dependsOn": [ { "id": "other.mod", "version": ">=0.57.0" } ],', "only another mod")
    shape('"dependsOn": [ { "id": "nuclearnightmare-community.nucleus" } ],', "no version")
    shape('"dependsOn": [ { "id": "nuclearnightmare-community.nucleus", "version": 5 } ],', "a number version")
    shape('"dependsOn": [ { "id": "nuclearnightmare-community.nucleus", "version": ">=' .. string.rep("9", 200) .. '.0.0" } ],', "an oversize need")
    shape('"dependsOn": [ { "id": "nuclearnightmare-community.nucleus", "version": ">=0.57.0" }, { "id": "nuclearnightmare-community.nucleus", "version": "^0.54.0" } ],', "one of two needs old")
    -- on or off, a refused map with its pak present is guarded; a disabled or missing pak is not
    local off = one("^0.54.0", { modsTxt = "Bunker : 0\n" })
    ok(#off.refused == 1 and off.refused[1].on == false and select(2, skippedWhy(off, "Bunker")) == true, "off: guarded, quiet")
    local dis = one("^0.54.0", { paks = { "Bunker_P.pak.disabled" } })
    eq(#dis.refused + #dis.maps, 0, "pak disabled: neither listed nor guarded")
    eq(#one("^0.54.0", { paks = {} }).refused, 0, "no pak: not guarded")
    -- a refused map takes no name or MAX_MAPS slot
    local r = scan({ modsTxt = "Alpha : 1\nBeta : 1\n", mods = { Alpha = { json = mj("Alpha", "Same Name", nil, "^0.54.0") }, Beta = { json = mj("Beta", "Same Name") } },
        paks = { "Alpha_P.pak", "Beta_P.pak" } })
    eq(names(r), "Same Name", "the current map keeps the name a refused one had")
    local many = { modsTxt = "", mods = {}, paks = {} }
    for i = 1, MODS.MAX_REFUSED + 3 do
        local f = ("R%02d"):format(i)
        many.modsTxt = many.modsTxt .. f .. " : 1\n"
        many.mods[f] = { json = mj(f, "Map " .. i, nil, "^0.54.0") }
        many.paks[#many.paks + 1] = f .. "_P.pak"
    end
    eq(#scan(many).refused, MODS.MAX_REFUSED, "at most MAX_REFUSED refused levels")
    eq(MODS.judgeNeed({}, nil), nil, "judgeNeed without a core judges nothing")
    eq(MODS.core().id, "nuclearnightmare-community.nucleus", "core's id comes from version.lua's name")
    eq(MODS.core().mapFloor, "0.56.0", "and the floor")
end
-- ---------------------------------------------------------------- hostile folder names and shapes
do
    local r = scan({ modsTxt = "x : 1\n", mods = { ["../evil"] = { json = mj("Bad", "Evil") }, ["a b"] = { json = mj("Bad", "Evil2") } }, paks = {} })
    eq(#r.maps + #r.skipped, 0, "a folder name that isn't a mod name is never read")
    eq(MODS.validate(nil, {}), nil, "validate(nil folder)")
    eq(MODS.validate("Ok", nil), nil, "validate(nil root)")
    eq(MODS.validate("Ok", 5), nil, "validate(number root)")
    eq(MODS.validate("Ok", { map = { level = {}, name = {} } }), nil, "validate(table fields)")
    eq(MODS.validate(string.rep("a", 65), { map = { level = "/Game/Mods/x/L", name = "n" } }), nil, "validate(65-byte folder)")
    local e = select(1, MODS.validate("Ok", { version = {}, id = 7, map = { level = "/Game/Mods/Ok/L", name = "Fine" } }))
    ok(e ~= nil and e.version == nil and e.id == nil, "a bad version and id are dropped, not fatal")
    local okS = pcall(MODS.scan, nil, nil)
    ok(okS, "scan(nil, nil) doesn't raise")
    local okS2, r2 = pcall(MODS.scan, { listDir = function() return 5 end, exists = function() return true end, readFile = function() return nil end }, { mods = "m" })
    ok(okS2 and #r2.maps == 0, "a file system that answers junk doesn't raise")
    ok(MODS.validName("Ünïcode Map") ~= nil, "a UTF-8 name is fine")
    ok(MODS.validName("bad\255utf") == nil, "invalid UTF-8 is refused")
end

-- ---------------------------------------------------------------- choice: pure
local MAPS = { { name = "The Bunker", level = "/Game/Mods/Bunker/Maps/L_Bunker", folder = "Bunker" },
               { name = "Mine", level = "/Game/Mods/Mine/Maps/L_Mine", folder = "Mine" } }
do
    eq(CH.pick(MAPS, "The Bunker").folder, "Bunker", "pick: the map by its exact name")
    eq(CH.pick(MAPS, "the bunker"), nil, "pick: case matters (the picker's string is exact)")
    eq(CH.pick(MAPS, "Tower Island"), nil, "pick: a stock choice is not ours")
    eq(CH.pick(MAPS, ""), nil, "pick: empty")
    eq(CH.pick(MAPS, nil), nil, "pick: nil")
    eq(CH.pick(MAPS, 5), nil, "pick: number")
    eq(CH.pick(MAPS, {}), nil, "pick: table")
    eq(CH.pick(MAPS, string.rep("x", 300)), nil, "pick: oversize")
    eq(CH.pick(nil, "The Bunker"), nil, "pick: no list")
    eq(CH.pick({ 5, "x", {} }, "x"), nil, "pick: junk list entries")
    local stock = { "Tower Island", "Low Island", "The Forest", "The Crevasse" }
    local miss, why = CH.missing(MAPS, stock)
    eq(table.concat(miss or {}, "|"), "The Bunker|Mine", "missing: both maps after the stock four")
    local miss2 = CH.missing(MAPS, { "Tower Island", "Low Island", "The Forest", "The Crevasse", "The Bunker" })
    eq(table.concat(miss2 or {}, "|"), "Mine", "missing: idempotent, a name already there is not added again")
    eq(#CH.missing(MAPS, { "Tower Island", "Low Island", "The Forest", "The Crevasse", "The Bunker", "Mine" }), 0, "missing: all there")
    local none, why2 = CH.missing(MAPS, { "Tower Island" })
    ok(none == nil and type(why2) == "string", "missing: nothing until the stock four are in", why2)
    ok(CH.missing(MAPS, nil) == nil and CH.missing(nil, {}) == nil, "missing: no lists")
end

-- ---------------------------------------------------------------- choice: the screen tick and the success hook
-- Fake UE4SS: widgets are tables with a Items.ForEach and AddOption.
local LOG = {}
local log = { info = function(f, ...) LOG[#LOG + 1] = "I " .. string.format(f, ...) end,
              warn = function(f, ...) LOG[#LOG + 1] = "W " .. string.format(f, ...) end,
              error = function(f, ...) LOG[#LOG + 1] = "E " .. string.format(f, ...) end, debug = function() end }
local function logHas(pat) for _, l in ipairs(LOG) do if l:find(pat) then return true end end return false end
local function fakePicker(items, selected)
    local p = { _items = items, SelectedOption = selected }
    p.Items = { ForEach = function(_, fn) for i, v in ipairs(p._items) do fn(i, { get = function() return { ToString = function() return v end } end }) end end }
    function p.AddOption(self, name, _) self._items[#self._items + 1] = name return #self._items end
    return p
end
local widgets, deadAll = {}, false
local ksl = {}
_G.StaticFindObject = function(path)
    if path == "/Script/Engine.KismetSystemLibrary:IsValid" then return function(_, o) return o ~= nil and not o._dead and not deadAll end end
    if path == "/Script/Engine.Default__KismetSystemLibrary" then return ksl end
    return nil
end
CH.alive = function(o) return o ~= nil and not o._dead and not deadAll end -- (the fakes are tables; story 80: util.alive gates on userdata)
local opened = {}
local clock = 1000
local env = { log = log, maps = MAPS, now = function() return clock end,
              ref = function(o) local h = #widgets + 1 widgets[h] = o return h end,
              deref = function(h) local o = widgets[h] if o and not o._dead then return o end return nil end,
              free = function(h) end,
              openLevel = function(entry) opened[#opened + 1] = entry.level end, rewritten = {} }
CH._S.maps = MAPS
-- start() needs UE4SS's NotifyOnNewObject; here drive the internals the callbacks call.
-- Install the env the way start() does, without UE4SS:
do
    local notified, notifiedEnd
    _G.NotifyOnNewObject = function(class, fn) if class == CH.END_CLASS then notifiedEnd = { class = class, fn = fn } if env.endNotifyFails then error("class not loaded") end return true end notified = { class = class, fn = fn } return true end
    _G.LoopInGameThreadWithDelay = function(ms, fn) CH._loopFn = fn return 7 end
    _G.RegisterHook = function(path, pre, post) if path == CH.GI_ONSUCCESS then CH._hookPath, CH._post = path, post end; CH._hooked = CH._hooked or {}; CH._hooked[path] = true; CH._pre = CH._pre or {}; CH._pre[path] = pre end
    _G.CancelDelayedAction = function() end
    eq(CH.start({ log = log, maps = {} }), false, "start: no maps, nothing registered")
    eq(notified, nil, "start: no maps, no NotifyOnNewObject")
    eq(CH.start({ log = log, maps = MAPS, ref = env.ref, deref = env.deref, free = env.free, now = env.now, openLevel = env.openLevel, rewrite = function(param, entry) if env.rewriteFails then error("no soft path") end env.rewritten[#env.rewritten + 1] = entry.level end }), true, "start with maps")
    eq(notified and notified.class, "/Game/Graphics/MainMenu/CreateServer.CreateServer_C", "registered for Create World's class")
    _G.FindFirstOf = function() return nil end
    -- the screen appears: constructed, with the four stock maps
    local picker = fakePicker({ "Tower Island", "Low Island", "The Forest", "The Crevasse" }, "Tower Island")
    local screen = { MultipleSelectBox_12 = picker, GetFullName = function() return "CreateServer_C /Engine/Transient.X:CreateServer_C_1" end }
    local fnObj = { GetAddress = function() return 99 end }
    local realSFO = _G.StaticFindObject
    _G.StaticFindObject = function(path) if path == CH.GI_ONSUCCESS or path == CH.OPEN_HOSTED then return fnObj end return realSFO(path) end
    notified.fn(screen)
    ok(CH._loopFn ~= nil, "a screen starts the tick loop")
    ok(CH._hooked and CH._hooked[CH.GI_ONSUCCESS], "the create-session success is hooked")
    ok(CH._hooked and CH._hooked[CH.OPEN_HOSTED], "the native OpenHostedMap is hooked too")
    eq(CH._loopFn(), false, "tick 1 runs on")
    eq(#picker._items, 6, "tick 1: both maps added after the stock four")
    eq(picker._items[5], "The Bunker", "first map is the 5th option")
    eq(picker._items[4], "The Crevasse", "stock options untouched")
    CH._loopFn()
    eq(#picker._items, 6, "tick 2: nothing added twice")
    -- stock selected: no travel
    clock = 1001
    CH._post()
    eq(#opened, 0, "stock option selected: no travel")
    -- map selected
    picker.SelectedOption = "The Bunker"
    clock = 1002
    CH._loopFn()
    clock = 1003
    CH._post()
    eq(opened[1], "/Game/Mods/Bunker/Maps/L_Bunker", "a map selected: its level opened")
    CH._post()
    eq(#opened, 1, "one use only")
    -- the native OpenHostedMap's pre-hook rewrites the travel itself; the success hook then has nothing left to do
    local pre = CH._pre[CH.OPEN_HOSTED]
    ok(type(pre) == "function", "OpenHostedMap has a pre-hook")
    pre(nil, nil, {})
    eq(#env.rewritten, 0, "OpenHostedMap pre-hook: nothing selected (one use already taken), nothing rewritten")
    picker.SelectedOption = "Tower Island"; CH._loopFn() -- the choice changes, so the used selection is forgotten
    picker.SelectedOption = "The Bunker"
    CH._loopFn()
    pre(nil, nil, {})
    eq(env.rewritten[1], "/Game/Mods/Bunker/Maps/L_Bunker", "OpenHostedMap pre-hook: a selected map's level replaces the argument")
    CH._post()
    eq(#opened, 1, "...and the success hook doesn't travel on top of it")
    pre(nil, nil, {})
    eq(#env.rewritten, 1, "...once only")
    picker.SelectedOption = "Tower Island"
    CH._loopFn()
    pre(nil, nil, {})
    eq(#env.rewritten, 1, "OpenHostedMap pre-hook: a stock choice is left alone")
    picker.SelectedOption = "The Bunker"
    CH._loopFn()
    env.rewriteFails = true
    ok(pcall(pre, nil, nil, {}), "OpenHostedMap pre-hook: a failing rewrite doesn't raise")
    eq(#env.rewritten, 1, "...and rewrites nothing")
    CH._post()
    eq(#opened, 2, "...so the success hook falls back to opening the level")
    env.rewriteFails = false
    -- a selection a travel already used isn't noted again while the picker still shows it
    picker.SelectedOption = "The Bunker"
    CH._loopFn()
    pre(nil, nil, {})
    local nrw = #env.rewritten
    CH._loopFn()
    pre(nil, nil, {})
    eq(#env.rewritten, nrw, "a used selection isn't re-noted by the next tick")
    picker.SelectedOption = "Tower Island"
    CH._loopFn()
    picker.SelectedOption = "The Bunker"
    CH._loopFn()
    pre(nil, nil, {})
    eq(#env.rewritten, nrw + 1, "...but a changed and reselected choice counts again")    -- a selection seen too long ago is stale
    picker.SelectedOption = "Mine"
    CH._loopFn()
    clock = 1003 + CH.SEEN_WINDOW_S + 5
    CH._post()
    eq(#opened, 2, "a stale selection (screen long gone) is not used")
    -- an unknown string (what a hostile value would be) matches nothing
    picker.SelectedOption = "/Game/Maps/Gameplay"
    clock = clock + 1
    CH._loopFn()
    CH._post()
    eq(#opened, 2, "an option that isn't a listed map name opens nothing")
    -- the screen goes away: the loop ends and frees the handle
    screen._dead = true
    eq(CH._loopFn(), true, "the loop stops when the screen is gone")
    -- hook body never raises, even when opening fails
    picker.SelectedOption = "Mine"
    screen._dead = false
    CH._S.cur = nil
    CH._S.selected, CH._S.seenAt = "Mine", clock
    local okH = pcall(CH._post)
    ok(okH, "the success hook body doesn't raise")
    -- a second screen open replaces the first without keeping it
    local picker2 = fakePicker({ "Tower Island", "Low Island", "The Forest" }, "Tower Island")
    local screen2 = { MultipleSelectBox_12 = picker2, GetFullName = function() return "CreateServer_C /Engine/Transient.X:CreateServer_C_2" end }
    notified.fn(screen2)
    CH._loopFn()
    eq(#picker2._items, 3, "a picker without the stock four yet gets nothing added")
    table.insert(picker2._items, "The Crevasse")
    CH._loopFn()
    eq(#picker2._items, 6, "...and gets the maps once the stock four are in")
    -- Default__ objects are ignored
    local n = #widgets
    notified.fn({ GetFullName = function() return "CreateServer_C /Game/X.Default__CreateServer_C" end })
    eq(#widgets, n, "a class default object is not followed")
    notified.fn({ GetFullName = function() error("boom") end })
    ok(true, "a callback with a throwing object doesn't raise")
    -- ---- the end screen's Next Location (map service story 24): one MapSelectButton_C, picker MultipleSelectBox
    eq(notifiedEnd and notifiedEnd.class, "/Game/Graphics/EndGame/MapSelectButton.MapSelectButton_C", "start also registers the end screen's selector class")
    ok(logHas("MAPCHOICE 2 map mod%(s%) will be listed in the end screen's Next Location"), "the end screen registration is logged")
    local loopsBefore = CH._loopFn
    local ePicker = fakePicker({ "Tower Island", "Low Island", "The Forest", "The Crevasse" }, "Tower Island")
    local eScreen = { MultipleSelectBox = ePicker, GetFullName = function() return "MapSelectButton_C /Engine/Transient.X:MapSelectButton_C_1" end }
    local nwBefore = #widgets
    notifiedEnd.fn(eScreen)
    ok(#widgets == nwBefore + 1, "the end screen's selector is followed by a weak handle")
    eq(CH._loopFn(), false, "end screen tick 1 runs on")
    eq(#ePicker._items, 6, "end screen: both maps added after the stock four")
    eq(ePicker._items[5], "The Bunker", "end screen: the first map is the 5th option")
    eq(ePicker._items[4], "The Crevasse", "end screen: stock options untouched")
    CH._loopFn()
    eq(#ePicker._items, 6, "end screen: nothing added twice")
    ok(logHas("MAPCHOICE the end screen's Next Location: 2 map mod%(s%) added after the stock maps %(now 6 option"), "end screen: the add is logged once with context")
    -- stock choice: the pre-hook leaves the travel alone
    local preE = CH._pre[CH.OPEN_HOSTED]
    local nrwE = #env.rewritten
    ePicker.SelectedOption = "Low Island"; CH._loopFn()
    preE(nil, nil, {})
    eq(#env.rewritten, nrwE, "end screen: a stock choice rewrites nothing")
    -- a map mod chosen, then the host's Retry (TempReplaySystem -> OpenHostedMap)
    ePicker.SelectedOption = "The Bunker"; CH._loopFn()
    preE(nil, nil, {})
    eq(env.rewritten[#env.rewritten], "/Game/Mods/Bunker/Maps/L_Bunker", "end screen: the chosen map's level replaces OpenHostedMap's map")
    preE(nil, nil, {})
    eq(#env.rewritten, nrwE + 1, "end screen: one use only")
    CH._loopFn(); preE(nil, nil, {})
    eq(#env.rewritten, nrwE + 1, "end screen: a used selection isn't re-noted while the selector still shows it")
    -- a long wait on the screen is not stale (the tick keeps noting while the screen lives)
    ePicker.SelectedOption = "Mine"; CH._loopFn()
    clock = clock + 600; CH._loopFn()
    preE(nil, nil, {})
    eq(env.rewritten[#env.rewritten], "/Game/Mods/Mine/Maps/L_Mine", "end screen: a choice kept for ten minutes is still used")
    -- a hostile string matches nothing
    ePicker.SelectedOption = "/Game/Maps/Gameplay"; CH._loopFn()
    local nrwH = #env.rewritten
    preE(nil, nil, {})
    eq(#env.rewritten, nrwH, "end screen: a string that isn't a listed name opens nothing")
    -- the Create World screen and the end screen don't disturb each other's slots
    ok(CH._S.endCur ~= nil, "end screen slot held while it lives")
    ePicker.SelectedOption = "The Bunker"; CH._loopFn() -- noted; then the screen closes without a Retry
    eScreen._dead = true
    eq(CH._loopFn(), true, "the end screen's loop stops when the screen is gone")
    do local n0 = #env.rewritten preE(nil, nil, {}) eq(#env.rewritten, n0, "end screen: a choice left on a screen that closed is forgotten (not used by a later OpenHostedMap)") end
    ok(CH._S.endCur == nil, "...and its slot is freed")
    notifiedEnd.fn({ GetFullName = function() return "MapSelectButton_C /Game/X.Default__MapSelectButton_C" end })
    ok(CH._S.endCur == nil, "a selector class default object is not followed")
    notifiedEnd.fn({ GetFullName = function() error("boom") end })
    ok(true, "an end screen callback with a throwing object doesn't raise")
    -- the class may not be loaded at start: arm() tries again (idempotent once it took)
    CH._S.endArmed, CH._S.endWarned = false, nil
    env.endNotifyFails = true
    eq(CH.arm(), false, "arm: a class not loaded yet is not registered")
    ok(logHas("W MAPCHOICE NotifyOnNewObject%(/Game/Graphics/EndGame/MapSelectButton"), "...and warned once")
    local nW = 0 for _, l in ipairs(LOG) do if l:find("NotifyOnNewObject%(/Game/Graphics/EndGame") then nW = nW + 1 end end
    CH.arm()
    local nW2 = 0 for _, l in ipairs(LOG) do if l:find("NotifyOnNewObject%(/Game/Graphics/EndGame") then nW2 = nW2 + 1 end end
    eq(nW2, nW, "arm: the warning isn't repeated at each map load")
    env.endNotifyFails = false
    eq(CH.arm(), true, "arm: registered once the class is there")
    eq(CH.arm(), true, "arm: idempotent")
    CH.stop()
end
ok(logHas("MAPCHOICE.*added after the stock maps"), "the add is logged once with context")

-- the guard gets every refused level, turned on or off
do
    local levels = MODS.guardLevels({ { level = "/Game/Mods/A/L", on = false }, { level = "/Game/Mods/B/L", on = true } })
    ok(#levels == 2 and levels[1] == "/Game/Mods/A/L" and levels[2] == "/Game/Mods/B/L", "guardLevels keeps a refused map that is off")
end

print(("map_mods_test: %d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
