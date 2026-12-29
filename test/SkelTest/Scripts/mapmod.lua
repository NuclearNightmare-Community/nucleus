-- <Core>SkelTest's part for map mods v1 story 2 (installed map mods in Create World's MAP choice and the host and solo
-- travel; core's lua/pkg/map/mods.lua and choice.lua), loaded by main.lua with dofile (main.lua is at Lua's 200-locals
-- limit). Takes main.lua's helpers and gamescreen.lua's (GS.util) and returns:
--   cases(phase)   the mm-* and mm-join-* bad-input cases (bad-input, menu1 and match1): hostile map blocks, a file system that lies,
--                  names that aren't ours and the real game adapter, all through core's pure modules (they never raise)
--   build()        the mapmod scenario, written for the VM at 1280x720 (run.ps1 -Scenario mapmod -Target vm; the
--                  fixture map mod is installed by deploy.ps1 -Scenario mapmod: Mods/DemoMap/mod.json with a map block
--                  and the kit's DemoMap_P.pak): a real click on START GAME; the MAP choice (MultipleSelectBox_12) lists
--                  the game's four maps and then the fixture map, once; the session type is set to Friends-Only through
--                  the screen's own box (never a public session: Create is not clicked unless the screen says
--                  FriendsOnly), the Theme setting is Nucleus (UI design system story 46: the game's pickers are drop-downs
--                  there), the fixture map is chosen by real clicks on the MAP picker's drop-down and its list (MMDDPICK ok;
--                  when that path fails the box's own next-arrow handler is used and MMDDFALLBACK is logged), a real click
--                  on Create, the host lands in the fixture's level and <core>.map.setup reaches done. A second fixture map
--                  mod built for an older core (DemoMapOld, map service story 29) is listed neither there nor in Next Location.
--   buildOld()     the mapold scenario (map service story 29; the fixture DemoMap with a pak cooked on older marker classes
--                  and need ^0.54.0): core says why on the title menu, doesn't offer it, and opening its level anyway
--                  (OpenLevel, listen and solo) leaves the game running on the menu with the message; a stock world can
--                  still be created.
-- Never keeps a UObject across steps: each step finds what it needs again; only strings and counts are kept.
return function(X, GS)
    local MM = {}
    local case, E, step, check, say, CORE = X.case, X.E, X.step, X.check, X.say, X.CORE
    local LOWER = CORE:lower()
    local U = GS.util
    local try, prop, str, liveOf, center, firstLine = U.try, U.prop, U.str, U.liveOf, U.center, U.firstLine
    local MAP_NAME = "Demo Map (test)"
    local MAP_LEVEL = "/Game/Mods/DemoMap/Maps/L_DemoMap"
    local STOCK = { "Tower Island", "Low Island", "The Forest", "The Crevasse" }
    local function mods() return require(LOWER .. ".map.mods") end
    local function choice() return require(LOWER .. ".map.choice") end
    local function f(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
    local function nilAndWhy() return E.ret("nil and a reason", function(r) return r[1] == nil and type(r[2]) == "string" end) end
    local function isNil() return E.ret("nil", function(r) return r[1] == nil end) end
    local function block(level, name, extra)
        local m = { level = level, name = name }
        for k, v in pairs(extra or {}) do m[k] = v end
        return { map = m }
    end

    function MM.cases(phase)
        step(phase .. ": map mod cases", function()
            local P = phase .. ".mm-"
            local V = function(...) return mods().validate(...) end
            local ok1, e1 = pcall(function() return mods().validate("DemoMap", block(MAP_LEVEL, MAP_NAME)) end)
            case(P .. "validate-ok", "map.mods.validate(<a valid block>)", f(V, "DemoMap", block(MAP_LEVEL, MAP_NAME)),
                E.ret("an entry with the level and name", function(r) return type(r[1]) == "table" and r[1].level == MAP_LEVEL and r[1].name == MAP_NAME end))
            check(ok1 and type(e1) == "table", "MMVALID the valid fixture block reads back")
            case(P .. "validate-nofolder", "validate(nil, block)", f(V, nil, block(MAP_LEVEL, MAP_NAME)), nilAndWhy())
            case(P .. "validate-badfolder", "validate('../x', block)", f(V, "../x", block(MAP_LEVEL, MAP_NAME)), nilAndWhy())
            case(P .. "validate-longfolder", "validate(<65 bytes>, block)", f(V, string.rep("a", 65), block(MAP_LEVEL, MAP_NAME)), nilAndWhy())
            case(P .. "validate-noroot", "validate('DemoMap', nil)", f(V, "DemoMap", nil), nilAndWhy())
            case(P .. "validate-numroot", "validate('DemoMap', 5)", f(V, "DemoMap", 5), nilAndWhy())
            case(P .. "validate-funcroot", "validate('DemoMap', print)", f(V, "DemoMap", print), nilAndWhy())
            case(P .. "validate-noblock", "validate('DemoMap', {})", f(V, "DemoMap", {}), nilAndWhy())
            case(P .. "validate-strblock", "validate('DemoMap', { map = 'yes' })", f(V, "DemoMap", { map = "yes" }), nilAndWhy())
            case(P .. "validate-outside", "validate(level of another mod's folder)", f(V, "DemoMap", block("/Game/Mods/Other/Maps/L", MAP_NAME)), nilAndWhy())
            case(P .. "validate-gamelevel", "validate(level /Game/Maps/Gameplay)", f(V, "DemoMap", block("/Game/Maps/Gameplay", MAP_NAME)), nilAndWhy())
            case(P .. "validate-dotdot", "validate(level with ..)", f(V, "DemoMap", block("/Game/Mods/DemoMap/../Other/L", MAP_NAME)), nilAndWhy())
            case(P .. "validate-option", "validate(level with ?listen)", f(V, "DemoMap", block(MAP_LEVEL .. "?listen", MAP_NAME)), nilAndWhy())
            case(P .. "validate-levelnum", "validate(level = 5)", f(V, "DemoMap", block(5, MAP_NAME)), nilAndWhy())
            case(P .. "validate-leveltable", "validate(level = {})", f(V, "DemoMap", block({}, MAP_NAME)), nilAndWhy())
            case(P .. "validate-levellong", "validate(level of 5000 bytes)", f(V, "DemoMap", block("/Game/Mods/DemoMap/" .. string.rep("a", 5000), MAP_NAME)), nilAndWhy())
            case(P .. "validate-namenum", "validate(name = 7)", f(V, "DemoMap", block(MAP_LEVEL, 7)), nilAndWhy())
            case(P .. "validate-namectl", "validate(name with a control character)", f(V, "DemoMap", block(MAP_LEVEL, "a\7b")), nilAndWhy())
            case(P .. "validate-namelong", "validate(name of 65 characters)", f(V, "DemoMap", block(MAP_LEVEL, string.rep("n", 65))), nilAndWhy())
            case(P .. "validate-namebad8", "validate(name that isn't UTF-8)", f(V, "DemoMap", block(MAP_LEVEL, "bad\255")), nilAndWhy())
            case(P .. "validate-creditspath", "validate(credits = '../x.md')", f(V, "DemoMap", block(MAP_LEVEL, MAP_NAME, { credits = "../x.md" })), nilAndWhy())
            case(P .. "validate-creditsnum", "validate(credits = 3)", f(V, "DemoMap", block(MAP_LEVEL, MAP_NAME, { credits = 3 })), nilAndWhy())
            -- map.region (game-update V8.3.3 story 78): optional; a bad one is refused with a reason, never raised on
            case(P .. "validate-region-ok", "validate(region = 'Antarctica')", f(V, "DemoMap", block(MAP_LEVEL, MAP_NAME, { region = "Antarctica" })),
                E.ret("an entry with the region", function(r) return type(r[1]) == "table" and r[1].region == "Antarctica" end))
            case(P .. "validate-region-none", "validate(no region)", f(V, "DemoMap", block(MAP_LEVEL, MAP_NAME)),
                E.ret("an entry with no region", function(r) return type(r[1]) == "table" and r[1].region == nil end))
            case(P .. "validate-region-empty", "validate(region = '')", f(V, "DemoMap", block(MAP_LEVEL, MAP_NAME, { region = "" })), nilAndWhy())
            case(P .. "validate-region-num", "validate(region = 7)", f(V, "DemoMap", block(MAP_LEVEL, MAP_NAME, { region = 7 })), nilAndWhy())
            case(P .. "validate-region-table", "validate(region = {})", f(V, "DemoMap", block(MAP_LEVEL, MAP_NAME, { region = {} })), nilAndWhy())
            case(P .. "validate-region-long", "validate(region of 65 characters)", f(V, "DemoMap", block(MAP_LEVEL, MAP_NAME, { region = string.rep("r", 65) })), nilAndWhy())
            case(P .. "validate-region-ctl", "validate(region with a control character)", f(V, "DemoMap", block(MAP_LEVEL, MAP_NAME, { region = string.char(97, 7, 98) })), nilAndWhy())
            case(P .. "validate-region-lt", "validate(region = 'a<b')", f(V, "DemoMap", block(MAP_LEVEL, MAP_NAME, { region = "a<b" })), nilAndWhy())
            case(P .. "validate-region-pipe", "validate(region = 'a|b')", f(V, "DemoMap", block(MAP_LEVEL, MAP_NAME, { region = "a|b" })), nilAndWhy())
            case(P .. "validate-region-edge", "validate(region with a trailing space)", f(V, "DemoMap", block(MAP_LEVEL, MAP_NAME, { region = "x " })), nilAndWhy())
            case(P .. "validate-region-invis", "validate(region with a zero-width space)", f(V, "DemoMap", block(MAP_LEVEL, MAP_NAME, { region = string.char(97, 226, 128, 139, 98) })), nilAndWhy())
            case(P .. "validate-region-bad8", "validate(region that isn't UTF-8)", f(V, "DemoMap", block(MAP_LEVEL, MAP_NAME, { region = string.char(98, 97, 100, 255) })), nilAndWhy())
            -- scan: nothing it is given may make it raise
            case(P .. "scan-nil", "scan(nil, nil)", f(function() return mods().scan(nil, nil) end),
                E.ret("an empty result", function(r) return type(r[1]) == "table" and #r[1].maps == 0 end))
            case(P .. "scan-junkfs", "scan(<a file system answering junk>)", f(function()
                return mods().scan({ listDir = function() return 5 end, exists = function() return true end, readFile = function() return 7 end }, { mods = "m" })
            end), E.ret("an empty result", function(r) return type(r[1]) == "table" and #r[1].maps == 0 end))
            case(P .. "scan-hostile", "scan(<folders named ../x, 'a b', a number>)", f(function()
                local fs = { listDir = function() return { dirs = { "../x", "a b", 5, {} }, files = {} } end, exists = function() return true end,
                    readFile = function() return '{ "map": { "level": "/Game/Mods/x/L", "name": "N" } }' end }
                return mods().scan(fs, { mods = "m", paks = "p" })
            end), E.ret("nothing listed, nothing read", function(r) return type(r[1]) == "table" and #r[1].maps == 0 and #r[1].skipped == 0 end))
            case(P .. "scan-stockname", "scan(<a map named like a stock one>)", f(function()
                local fs = { listDir = function(p) if p == "m" then return { dirs = { "Evil" }, files = {} } end return { dirs = {}, files = { "Evil_P.pak" } } end,
                    exists = function() return true end, readFile = function(p) if p:find("mods.txt", 1, true) then return "Evil : 1\n" end
                        return '{ "map": { "level": "/Game/Mods/Evil/L", "name": "Tower Island" } }' end }
                return mods().scan(fs, { mods = "m", paks = "p" })
            end), E.ret("skipped, not listed", function(r) return type(r[1]) == "table" and #r[1].maps == 0 and #r[1].skipped == 1 and r[1].skipped[1].quiet == false end))
            case(P .. "gamefs", "map.mods.gameFs(<the Mods folder>)", f(function() return mods().gameFs(nil) end),
                E.ret("a file system and paths, or nil and a reason", function(r) return (type(r[1]) == "table" and type(r[2]) == "table") or (r[1] == nil and type(r[2]) == "string") end))
            -- map service story 29: the guard natives (every argument check is one clean error; the list is left empty), the
            -- judge and the refused-map messages
            local nG, nT = CORE .. "_MapGuard", CORE .. "_MapGuardTake"
            local function G(...) return _G[nG](...) end
            local function Tk(...) return _G[nT](...) end
            local function gerr(text) return E.err(nG .. ": " .. text) end
            local L = "/Game/Mods/GuardTest/Maps/L_GuardTest"
            case(P .. "guard-none", nG .. "()", f(G), gerr("expected 1 argument (levels), got 0"))
            case(P .. "guard-two", nG .. "({}, {})", f(G, {}, {}), gerr("expected 1 argument (levels), got 2"))
            case(P .. "guard-nil", nG .. "(nil)", f(G, nil), gerr("argument 1 (levels) must be a table, got nil"))
            case(P .. "guard-str", nG .. "('x')", f(G, "x"), gerr("argument 1 (levels) must be a table, got a string"))
            case(P .. "guard-num", nG .. "(5)", f(G, 5), gerr("argument 1 (levels) must be a table, got an integer"))
            case(P .. "guard-entrynum", nG .. "({ 5 })", f(G, { 5 }), gerr("every level must be a string"))
            case(P .. "guard-entrytable", nG .. "({ {} })", f(G, { {} }), gerr("every level must be a string"))
            case(P .. "guard-keyed", nG .. "({ a = level })", f(G, { a = L }), gerr("levels must be a list"))
            local many = {}
            for i = 1, 65 do many[i] = L end
            case(P .. "guard-65", nG .. "(<65 levels>)", f(G, many), gerr("more than 64 levels"))
            case(P .. "guard-long", nG .. "({ <201 bytes> })", f(G, { "/Game/Mods/G/" .. string.rep("a", 201) }), gerr("a level is over 200 bytes"))
            case(P .. "guard-stock", nG .. "({ '/Game/Maps/SmallMap' })", f(G, { "/Game/Maps/SmallMap" }), gerr("a level is not a package path"))
            case(P .. "guard-nofolder", nG .. "({ '/Game/Mods/x' })", f(G, { "/Game/Mods/x" }), gerr("a level is not a package path"))
            case(P .. "guard-dotdot", nG .. "({ '/Game/Mods/a/../b' })", f(G, { "/Game/Mods/a/../b" }), gerr("a level is not a package path"))
            case(P .. "guard-option", nG .. "({ level?listen })", f(G, { L .. "?listen" }), gerr("a level is not a package path"))
            -- UE4SS hands the native a string up to its first NUL: what follows can't make a bad path good
            case(P .. "guard-nul", nG .. "({ '/Game/Mods/a\\0/b' })", f(G, { "/Game/Mods/a\0/b" }), gerr("a level is not a package path"))
            case(P .. "guard-emptystr", nG .. "({ '' })", f(G, { "" }), gerr("a level is not a package path"))
            case(P .. "guard-second", nG .. "({ level, 'x' }) [nothing taken]", f(G, { L, "x" }), gerr("a level is not a package path"))
            case(P .. "guard-ok", nG .. "({ level, level })", f(G, { L, L }), E.ret("no result", function(r) return r.n == 0 end))
            case(P .. "guard-empty", nG .. "({}) [cleared]", f(G, {}), E.ret("no result", function(r) return r.n == 0 end))
            case(P .. "take-none", nT .. "()", f(Tk), E.ret("nil", function(r) return r.n == 1 and r[1] == nil end))
            case(P .. "take-arg", nT .. "(1)", f(Tk, 1), E.err(nT .. ": expected 0 arguments, got 1"))
            local jn = function(...) return mods().judgeNeed(...) end
            local CO = { id = "nuclearnightmare-community.nucleus", version = "0.57.0", mapFloor = "0.56.0" }
            case(P .. "judge-nil", "map.mods.judgeNeed(nil, core)", f(jn, nil, CO), E.ret("old", function(r) return type(r[1]) == "table" and r[1].kind == "old" end))
            case(P .. "judge-junk", "map.mods.judgeNeed({ dependsOn = { 5, print } }, core)", f(jn, { dependsOn = { 5, print } }, CO), E.ret("old", function(r) return type(r[1]) == "table" and r[1].kind == "old" end))
            case(P .. "judge-nocore", "map.mods.judgeNeed({}, nil)", f(jn, {}, nil), isNil())
            local jt = function(...) return require(LOWER .. ".map.join").text(...) end
            case(P .. "refused-text-ok", "map.join.text('refused', <a map>)", f(jt, "refused", { maps = { { name = MAP_NAME, kind = "old" } }, own = "0.57.0" }),
                E.ret("a title and a text", function(r) return type(r[1]) == "string" and type(r[2]) == "string" and r[2]:find(MAP_NAME, 1, true) ~= nil end))
            case(P .. "refused-text-junk", "map.join.text('refused', { maps = { 5, { name = 'a<b' } } })", f(jt, "refused", { maps = { 5, { name = "a<b" } } }), isNil())
            case(P .. "refused-text-nomaps", "map.join.text('refused', { maps = 5 })", f(jt, "refused", { maps = 5 }), isNil())
            case(P .. "refused-unknown", "map.join.refused(5) [no raise]", f(function() return require(LOWER .. ".map.join").refused(5) end), E.ret("false", function(r) return r[1] == false end))
            case(P .. "notice-unstarted", "map.join.notice() [no raise]", f(function() return require(LOWER .. ".map.join").notice() end), E.ret("a boolean", function(r) return type(r[1]) == "boolean" end))
            -- choice: pick and missing never raise and only ever match a listed name
            local maps = { { name = MAP_NAME, level = MAP_LEVEL, folder = "DemoMap" } }
            local pick = function(...) return choice().pick(...) end
            case(P .. "pick-ok", "choice.pick(maps, <the name>)", f(pick, maps, MAP_NAME), E.ret("the entry", function(r) return type(r[1]) == "table" and r[1].level == MAP_LEVEL end))
            case(P .. "pick-stock", "choice.pick(maps, 'Tower Island')", f(pick, maps, "Tower Island"), isNil())
            case(P .. "pick-level", "choice.pick(maps, <the level path>)", f(pick, maps, MAP_LEVEL), isNil())
            case(P .. "pick-case", "choice.pick(maps, <the name in other case>)", f(pick, maps, MAP_NAME:upper()), isNil())
            case(P .. "pick-nil", "choice.pick(maps, nil)", f(pick, maps, nil), isNil())
            case(P .. "pick-num", "choice.pick(maps, 5)", f(pick, maps, 5), isNil())
            case(P .. "pick-table", "choice.pick(maps, {})", f(pick, maps, {}), isNil())
            case(P .. "pick-long", "choice.pick(maps, <5000 bytes>)", f(pick, maps, string.rep("x", 5000)), isNil())
            case(P .. "pick-nomaps", "choice.pick(nil, name)", f(pick, nil, MAP_NAME), isNil())
            case(P .. "pick-junkmaps", "choice.pick({ 5, 'x', {} }, 'x')", f(pick, { 5, "x", {} }, "x"), isNil())
            local miss = function(...) return choice().missing(...) end
            case(P .. "missing-ok", "choice.missing(maps, <the stock four>)", f(miss, maps, STOCK),
                E.ret("the one name", function(r) return type(r[1]) == "table" and #r[1] == 1 and r[1][1] == MAP_NAME end))
            case(P .. "missing-twice", "choice.missing(maps, <the stock four and the map>)", f(miss, maps, { STOCK[1], STOCK[2], STOCK[3], STOCK[4], MAP_NAME }),
                E.ret("nothing to add", function(r) return type(r[1]) == "table" and #r[1] == 0 end))
            case(P .. "missing-early", "choice.missing(maps, <one stock name>)", f(miss, maps, { STOCK[1] }), nilAndWhy())
            case(P .. "missing-nil", "choice.missing(maps, nil)", f(miss, maps, nil), nilAndWhy())
            case(P .. "missing-junk", "choice.missing(maps, { 5, {} })", f(miss, maps, { 5, {} }), nilAndWhy())
            case(P .. "start-nomaps", "choice.start({ maps = {} }) [nothing registered]", f(function() return choice().start({ maps = {} }) end),
                E.ret("false", function(r) return r[1] == false end))
            case(P .. "start-nonsense", "choice.start(5)", f(function() return choice().start(5) end), E.ret("false", function(r) return r[1] == false end))
            -- map mods v1 story 3: the join check's pure entry points (map.join) never raise and never act on junk
            local join = function() return require(LOWER .. ".map.join") end
            local jm = { { folder = "DemoMap", level = MAP_LEVEL, name = MAP_NAME, version = "1.0.0", id = "nuclearnightmare-community.demomap" } }
            local hl = { { id = "nuclearnightmare-community.demomap", version = "1.0.0", scope = "both" } }
            local function kindIs(k) return E.ret("kind " .. k, function(r) return type(r[1]) == "table" and r[1].kind == k end) end
            case(P .. "join-pkg-ok", "map.join.worldPackage(<the level's world>)", f(function() return join().worldPackage("World " .. MAP_LEVEL .. ".L_DemoMap") end),
                E.ret("the package", function(r) return r[1] == MAP_LEVEL end))
            case(P .. "join-pkg-nil", "map.join.worldPackage(nil)", f(function() return join().worldPackage(nil) end), isNil())
            case(P .. "join-pkg-num", "map.join.worldPackage(5)", f(function() return join().worldPackage(5) end), isNil())
            case(P .. "join-pkg-long", "map.join.worldPackage(<5000 bytes>)", f(function() return join().worldPackage(string.rep("x", 5000)) end), isNil())
            case(P .. "join-entry-ok", "map.join.hostEntry(maps, level)", f(function() return join().hostEntry(jm, MAP_LEVEL) end),
                E.ret("the payload", function(r) return r[1] == "nuclearnightmare-community.demomap=1.0.0;both" end))
            case(P .. "join-entry-stock", "map.join.hostEntry(maps, <a stock level>)", f(function() return join().hostEntry(jm, "/Game/Maps/SmallMap") end), nilAndWhy())
            case(P .. "join-entry-nil", "map.join.hostEntry(nil, nil)", f(function() return join().hostEntry(nil, nil) end), nilAndWhy())
            case(P .. "join-entry-junk", "map.join.hostEntry({ 5 }, {})", f(function() return join().hostEntry({ 5 }, {}) end), nilAndWhy())
            case(P .. "join-judge-ok", "map.join.judge(maps, level, <same version>, 'host')", f(function() return join().judge(jm, MAP_LEVEL, hl, "host") end), kindIs("ok"))
            case(P .. "join-judge-old", "map.join.judge(<local 0.9.0>, level, <host 1.0.0>, 'host')", f(function()
                local old = { { folder = "DemoMap", level = MAP_LEVEL, name = MAP_NAME, version = "0.9.0", id = "nuclearnightmare-community.demomap" } }
                return join().judge(old, MAP_LEVEL, hl, "host")
            end), kindIs("mismatch"))
            case(P .. "join-judge-absent", "map.join.judge(maps, level, {}, 'host')", f(function() return join().judge(jm, MAP_LEVEL, {}, "host") end), kindIs("absent"))
            case(P .. "join-judge-stock", "map.join.judge(maps, <stock level>, hl, 'host')", f(function() return join().judge(jm, "/Game/Maps/SmallMap", hl, "host") end), kindIs("none"))
            case(P .. "join-judge-junk", "map.join.judge(5, {}, 'x', 7)", f(function() return join().judge(5, {}, "x", 7) end), kindIs("none"))
            case(P .. "join-judge-junklist", "map.join.judge(maps, level, { 5, 'x', {} }, 'host')", f(function() return join().judge(jm, MAP_LEVEL, { 5, "x", {} }, "host") end), kindIs("absent"))
            case(P .. "join-text-ok", "map.join.text('mismatch', <valid>)", f(function()
                return join().text("mismatch", { name = MAP_NAME, hostVersion = "1.0.0", ownVersion = "0.9.0" })
            end), E.ret("a title and a text", function(r) return type(r[1]) == "string" and type(r[2]) == "string" and r[2]:find("1.0.0", 1, true) ~= nil end))
            case(P .. "join-text-badver", "map.join.text('mismatch', <version with markup>)", f(function()
                return join().text("mismatch", { name = MAP_NAME, hostVersion = "1.0.0<b>", ownVersion = "0.9.0" })
            end), isNil())
            case(P .. "join-text-badfolder", "map.join.text('missing', { folder = '../x' })", f(function() return join().text("missing", { folder = "../x" }) end),
                E.ret("a text that doesn't carry the folder", function(r) return type(r[2]) == "string" and not r[2]:find("../x", 1, true) end))
            case(P .. "join-text-junk", "map.join.text(5, 5)", f(function() return join().text(5, 5) end), isNil())
            case(P .. "join-note-unstarted", "map.join.note({}) [not started]", f(function() return join().note({}) end), E.ret("a boolean, no raise (core may already have started it)", function(r) return type(r[1]) == "boolean" end))
            case(P .. "join-load-unstarted", "map.join.onLoadMap(5) [not started]", f(function() return join().onLoadMap(5) end), E.ret("a boolean, no raise (core may already have started it)", function(r) return type(r[1]) == "boolean" end))
            case(P .. "join-start-nonsense", "map.join.start(5)", f(function() return join().start(5) end), E.ret("false", function(r) return r[1] == false end))
            case(P .. "join-start-nomaps", "map.join.start({ maps = {} })", f(function() return join().start({ maps = {} }) end), E.ret("a boolean, no raise (core may already have started it)", function(r) return type(r[1]) == "boolean" end))
            -- map mods v1 story 6: the arrival screens' map name (map.title): the pure entry points never raise and never match junk
            local title = function() return require(LOWER .. ".map.title") end
            case(P .. "mt-shown-ok", "map.title.shownName(maps, <the level's file name>)", f(function() return title().shownName(jm, "L_DemoMap") end),
                E.ret("the map's name", function(r) return r[1] == MAP_NAME end))
            case(P .. "mt-shown-stock", "map.title.shownName(maps, 'SmallMap')", f(function() return title().shownName(jm, "SmallMap") end), nilAndWhy())
            case(P .. "mt-shown-unknown", "map.title.shownName(maps, 'LowIslandMap')", f(function() return title().shownName(jm, "LowIslandMap") end), nilAndWhy())
            case(P .. "mt-shown-hostile", "map.title.shownName(maps, '../../x;rm -rf')", f(function() return title().shownName(jm, "../../x;rm -rf") end), nilAndWhy())
            case(P .. "mt-shown-long", "map.title.shownName(maps, <5000 bytes>)", f(function() return title().shownName(jm, string.rep("x", 5000)) end), nilAndWhy())
            case(P .. "mt-shown-nil", "map.title.shownName(maps, nil)", f(function() return title().shownName(jm, nil) end), nilAndWhy())
            case(P .. "mt-shown-num", "map.title.shownName(maps, 5)", f(function() return title().shownName(jm, 5) end), nilAndWhy())
            case(P .. "mt-shown-nomaps", "map.title.shownName(nil, level)", f(function() return title().shownName(nil, "L_DemoMap") end), nilAndWhy())
            case(P .. "mt-shown-junkmaps", "map.title.shownName({ 5, {} }, level)", f(function() return title().shownName({ 5, {} }, "L_DemoMap") end), nilAndWhy())
            case(P .. "mt-text-ok", "map.title.touchdownText('Touchdown on Low Island', name)", f(function() return title().touchdownText("Touchdown on Low Island", MAP_NAME) end),
                E.ret("the text with the map's name", function(r) return r[1] == "Touchdown on " .. MAP_NAME end))
            case(P .. "mt-text-dated", "map.title.touchdownText('Low Island, Antarctica (December 1)', name) [the measured V8.3 text]", f(function() return title().touchdownText("Low Island, Antarctica (December 1)", MAP_NAME) end),
                E.ret("the name and the date", function(r) return r[1] == MAP_NAME .. " (December 1)" end))
            case(P .. "mt-text-region", "map.title.touchdownText('Low Island, Antarctica (December 7)', name, 'Antarctica')", f(function() return title().touchdownText("Low Island, Antarctica (December 7)", MAP_NAME, "Antarctica") end),
                E.ret("name, region and the date", function(r) return r[1] == MAP_NAME .. ", Antarctica (December 7)" end))
            case(P .. "mt-text-badregion", "map.title.touchdownText(text, name, 'a<b')", f(function() return title().touchdownText("Low Island, Antarctica (December 7)", MAP_NAME, "a<b") end), nilAndWhy())
            case(P .. "mt-text-regionnum", "map.title.touchdownText(text, name, 5)", f(function() return title().touchdownText("Low Island, Antarctica (December 7)", MAP_NAME, 5) end), nilAndWhy())
            case(P .. "mt-text-regionlong", "map.title.touchdownText(text, name, <5000 bytes>)", f(function() return title().touchdownText("Low Island, Antarctica (December 7)", MAP_NAME, string.rep("r", 5000)) end), nilAndWhy())
            case(P .. "mt-shown-region", "map.title.shownName(maps with a bad region, level)", f(function() return title().shownName({ { level = "/Game/Mods/DemoMap/Maps/L_DemoMap", name = MAP_NAME, region = "a<b" } }, "L_DemoMap") end), nilAndWhy())
            case(P .. "mt-text-nostock","map.title.touchdownText('Touchdown', name)", f(function() return title().touchdownText("Touchdown", MAP_NAME) end), nilAndWhy())
            case(P .. "mt-text-badname", "map.title.touchdownText(text, 'a<b')", f(function() return title().touchdownText("Low Island", "a<b") end), nilAndWhy())
            case(P .. "mt-text-junk", "map.title.touchdownText(5, 5)", f(function() return title().touchdownText(5, 5) end), nilAndWhy())
            case(P .. "mt-text-long", "map.title.touchdownText(<5000 bytes>, name)", f(function() return title().touchdownText(string.rep("x", 5000), MAP_NAME) end), nilAndWhy())
            case(P .. "mt-hook-junk", "map.title.onCountdown(5) / onFade(nil) [no raise]", f(function() return title().onCountdown(5), title().onFade(nil) end),
                E.ret("false", function(r) return r[1] == false end))
            case(P .. "mt-tick-junk", "map.title.tick() / arm() [no raise, a boolean]", f(function() title().arm() return type(title().tick()) end),
                E.ret("boolean", function(r) return r[1] == "boolean" end))
            case(P .. "mt-start-nonsense", "map.title.start(5)", f(function() return title().start(5) end), E.ret("false", function(r) return r[1] == false end))
            case(P .. "mt-start-nomaps", "map.title.start({ maps = {} })", f(function() return title().start({ maps = {} }) end),
                E.ret("a boolean, no raise (false: nothing is hooked with no map mod; true when a map mod started it)", function(r) return type(r[1]) == "boolean" end))
        end)
    end

    local OLD_NAME = "Old Demo Map (test)"
    local function shotStep(prefix, label) step(prefix .. ": shot " .. label, function() return X.request("shot " .. label), 30, "screenshot " .. label end) end
    -- core's confirm over the title menu is its internal window: the only core screen widget on screen there
    local function dialogOpen()
        for _, w in ipairs(FindAllOf(require(LOWER .. ".ui.common").SCREEN_SHORT) or {}) do
            if U.v(w) and try(function() return w:IsInViewport() end) == true then return true end
        end
        return false
    end
    -- Waits for core's notice, takes its screenshot and closes it (Escape: CLOSE).
    local function notice(prefix, tag, what)
        step(prefix .. ": " .. tag .. " notice", function()
            local deadline = os.clock() + 60
            return function() return dialogOpen() or os.clock() > deadline end, 70, "core's notice"
        end)
        step(prefix .. ": " .. tag .. " notice settle", function() return U.msAfter(1.5), 5 end)
        step(prefix .. ": " .. tag .. " notice check", function() check(dialogOpen(), "%s", what) end)
        shotStep(prefix, prefix .. "-notice-" .. tag)
        step(prefix .. ": " .. tag .. " notice close", function()
            if not dialogOpen() then return end
            local done = X.request("key ESCAPE")
            local deadline = os.clock() + 15
            return function() return (done() and not dialogOpen()) or os.clock() > deadline end, 30, "the notice closed"
        end)
        step(prefix .. ": " .. tag .. " notice closed", function() check(not dialogOpen(), "%s", what .. " and is closed by Escape") end)
    end
    -- The press-any-key screen takes keys only once it is up (the menu scenario's way).
    local function toMenu(prefix)
        local function menuLive() return liveOf(U.MENU_SHORT) end
        X.waitWorld(prefix, "NewMainMenu", 120)
        step(prefix .. ": startup screen", function()
            local deadline = os.clock() + 60
            return function() return liveOf("UI_Startup_C") ~= nil or menuLive() ~= nil or os.clock() > deadline end, 65, "startup screen"
        end)
        step(prefix .. ": startup settle", function() return U.msAfter(2), 4 end)
        step(prefix .. ": startup", function()
            if menuLive() then return end
            local done = X.request("key ENTER")
            local deadline, tries = os.clock() + 15, 1
            return function()
                if menuLive() then return true end
                if os.clock() > deadline and done() and tries < 4 then
                    tries, deadline = tries + 1, os.clock() + 15
                    say("STARTUP no menu yet; Enter again (%d)", tries)
                    done = X.request("key ENTER")
                end
                return false
            end, 70, "menu after Enter"
        end)
        step(prefix .. ": menu", function() return function() return menuLive() ~= nil end, 90, "the main menu" end)
        step(prefix .. ": settle", function() return U.msAfter(3), 10 end)
    end

    function MM.offThread(P)
        local nG, nT = CORE .. "_MapGuard", CORE .. "_MapGuardTake"
        case(P .. "off-mm-guard", nG .. "({}) [off thread]", function() return _G[nG]({}) end, E.err(nG .. " refused: called off the game thread"))
        case(P .. "off-mm-guard-bad", nG .. "(5) [off thread]", function() return _G[nG](5) end, E.err(nG .. " refused: called off the game thread"))
        case(P .. "off-mm-take", nT .. "() [off thread]", function() return _G[nT]() end, E.err(nT .. " refused: called off the game thread"))
    end

    function MM.build()
        local S = {}
        local function menuLive() return liveOf(U.MENU_SHORT) end
        local function screen() return liveOf(U.CS_SHORT) end
        local function items(box)
            local out = {}
            pcall(function() box.Items:ForEach(function(_, el) out[#out + 1] = str(el:get()) or "?" end) end)
            return out
        end
        local function shownOf(box) return str(try(function() return box.SelectedOption end)) end
        say("MAPMODFIXTURE map '%s' at %s", MAP_NAME, MAP_LEVEL)
        toMenu("mapmod")
        -- Map service story 29: DemoMapOld is refused, so core's notice is up on the title menu
        notice("mapmod", "start", "MMNOTICE core's notice about the refused map is open on the title menu")
        -- story 46: the Theme setting on Nucleus before the Create World screen opens
        step("mapmod: theme polar-night", function()
            ModRef:SetSharedVariable(LOWER .. ".ui.theme", "polar-night")
            say("MMTHEME Theme setting polar-night")
            return U.msAfter(2.5), 6
        end)
        step("mapmod: click START GAME", function()
            local w = prop(menuLive(), U.START)
            local r = w and X.absR(w)
            if not check(r ~= nil and r.r > r.l, "MMPOINT START GAME has a screen rectangle") then S.abort = true return end
            local x, y = center(r)
            say("MMCLICKREQ START GAME at (%d,%d)", x, y)
            return X.request(string.format("click %d %d", x, y)), 40, "click START GAME"
        end)
        step("mapmod: screen", function()
            if S.abort then return end
            return function() return screen() ~= nil end, 15, "the Create World screen"
        end)
        step("mapmod: options", function()
            if S.abort then return end
            -- the options are added by core's tick within about a second of the screen's creation
            return function()
                local box = prop(screen(), "MultipleSelectBox_12")
                return box ~= nil and #items(box) >= 5
            end, 20, "the MAP choice holding the fixture map"
        end)
        step("mapmod: options check", function()
            if S.abort then return end
            local box = prop(screen(), "MultipleSelectBox_12")
            local it = box and items(box) or {}
            local stockOk = #it >= 4
            local first = {}; for i = 1, 4 do first[it[i] or ""] = true end -- the game lists them in its own order (Low Island first)
            for _, n in ipairs(STOCK) do if not first[n] then stockOk = false end end
            check(stockOk, "MMSTOCK the game's four maps are first and unchanged (%s)", table.concat(it, " | "))
            check(#it == 5 and it[5] == MAP_NAME, "MMLISTED the fixture map is the fifth option, once (%d options; fifth '%s')", #it, tostring(it[5]))
            local oldListed = false
            for _, n in ipairs(it) do if n == OLD_NAME then oldListed = true end end
            check(not oldListed, "MMOLDLISTED the map built for an older core is not in Create World's MAP choice (%s)", table.concat(it, " | "))
            S.options = #it
        end)
        step("mapmod: friends-only", function()
            if S.abort then return end
            local s = screen()
            local box = prop(s, "MultipleSelectBox_4")
            if not check(box ~= nil, "MMFRIENDS the session type box MultipleSelectBox_4 found") then S.abort = true return end
            local dir, clicks = U.BOX_NEXT, 0
            while str(try(function() return box.SelectedOption end)) ~= "Friends-Only" and clicks < 6 do
                local before = str(try(function() return box.SelectedOption end))
                pcall(function() box[dir](box) end)
                clicks = clicks + 1
                if str(try(function() return box.SelectedOption end)) == before then dir = U.BOX_PREV end
            end
            local fo = try(function() return s.FriendsOnly end)
            if not check(fo == true, "MMFRIENDS the screen is Friends-Only (FriendsOnly=%s, %d click(s))", tostring(fo), clicks) then S.abort = true end
        end)
        -- story 46: the MAP picker's drop-down (core's WBP dropdown beside the collapsed picker) clicked, then its list's option
        local function ddWidget()
            local box = prop(screen(), "MultipleSelectBox_12")
            local par = box and try(function() return box:GetParent() end)
            if par == nil then return nil, box end
            local short = require(LOWER .. ".ui.common").DROPDOWN_SHORT
            for i = 0, (try(function() return par:GetChildrenCount() end) or 0) - 1 do
                local c = try(function() return par:GetChildAt(i) end)
                if c ~= nil and try(function() return c:GetClass():GetFName():ToString() end) == short then return c, box end
            end
            return nil, box
        end
        local function listPoints()
            local out = {}
            for _, w in ipairs(FindAllOf(require(LOWER .. ".ui.common").OPTION_SHORT) or {}) do
                local r = try(function() return X.absR(w) end)
                if r and r.r > r.l and r.b > r.t then local x, y = center(r) out[#out + 1] = { x = x, y = y } end
            end
            table.sort(out, function(a, b) return a.y < b.y end)
            return out
        end
        step("mapmod: open the MAP drop-down", function()
            if S.abort then return end
            local d, box = ddWidget()
            local r = d and X.absR(d)
            local vis = box and try(function() return tonumber(box:GetVisibility()) end)
            S.ddOk = r ~= nil and r.r > r.l and vis == 1
            say("MMDDSTATE the MAP drop-down is on screen: %s; the picker's visibility %s (1 = collapsed)", tostring(r ~= nil and r.r > r.l), tostring(vis))
            if not S.ddOk then return end
            local x, y = center(r)
            return X.request(string.format("click %d %d", x, y)), 40, "click the MAP drop-down"
        end)
        step("mapmod: MAP list settle", function() return U.msAfter(1.0), 4 end)
        step("mapmod: click the fixture map's option", function()
            if S.abort or not S.ddOk then return end
            local box = prop(screen(), "MultipleSelectBox_12")
            local it = box and items(box) or {}
            local want
            for i, n in ipairs(it) do if n == MAP_NAME then want = i end end
            local pts = listPoints()
            local p = want and pts[want]
            if not p then say("MMDDSTATE no point for option %s (%d visible)", tostring(want), #pts) S.ddOk = false return end
            return X.request(string.format("click %d %d", p.x, p.y)), 40, "click the fixture map's option"
        end)
        step("mapmod: MAP option settle", function() return U.msAfter(0.8), 3 end)
        step("mapmod: select the map", function()
            if S.abort then return end
            local box = prop(screen(), "MultipleSelectBox_12")
            if not check(box ~= nil, "MMSELBOX the MAP choice found") then S.abort = true return end
            if S.ddOk and shownOf(box) == MAP_NAME then
                say("MMDDPICK ok: the fixture map chosen by real clicks on the MAP drop-down; the real picker reads '%s'", shownOf(box))
            else
                say("MMDDFALLBACK the drop-down path failed (on screen %s, the picker reads '%s'); the box's next-arrow handler is used", tostring(S.ddOk), tostring(shownOf(box)))
            end
            local clicks = 0
            while shownOf(box) ~= MAP_NAME and clicks < 12 do
                pcall(function() box[U.BOX_NEXT](box) end) -- the box's own next-arrow handler: it broadcasts the selection
                clicks = clicks + 1
            end
            check(shownOf(box) == MAP_NAME, "MMSELECT the MAP choice shows the fixture map after %d next-arrow call(s) (shows '%s')", clicks, tostring(shownOf(box)))
            if shownOf(box) ~= MAP_NAME then S.abort = true end
        end)
        step("mapmod: click Create", function()
            if S.abort then check(false, "MMCREATE Create not clicked: an earlier step failed (a public session is never made)") return end
            local s = screen()
            local fo = try(function() return s.FriendsOnly end)
            if fo ~= true then check(false, "MMCREATE Create not clicked: the screen reads FriendsOnly=%s (a public session is never made)", tostring(fo)) S.abort = true return end
            local r = X.absR(prop(s, "Create"))
            if not check(r ~= nil and r.r > r.l, "MMPOINT Create has a screen rectangle") then S.abort = true return end
            local x, y = center(r)
            say("MMCLICKREQ Create at (%d,%d)", x, y)
            return X.request(string.format("click %d %d", x, y)), 40, "click Create"
        end)
        step("mapmod: world", function()
            if S.abort then return end
            return function()
                local w = X.worldName()
                if w ~= "" and not w:find("NewMainMenu", 1, true) then S.world = w return true end
                return false
            end, 180, "a non-menu world after Create"
        end)
        step("mapmod: level", function()
            if S.abort then return end
            -- the stock map may load first; the fixture's level must be the world we end in
            return function() local w = X.worldName() return w:find("L_DemoMap", 1, true) ~= nil end, 120, "the fixture's level L_DemoMap"
        end)
        step("mapmod: level check", function()
            if S.abort then return end
            local w = X.worldName()
            say("MMWORLD %s", w:match("/Game/[^ ]+") or w)
            check(w:find("L_DemoMap", 1, true) ~= nil, "MMLEVEL the host is in the fixture's level (%s)", w:match("/Game/[^ ]+") or w)
        end)
        step("mapmod: setup", function()
            if S.abort then return end
            local key = LOWER .. ".map.setup"
            return function()
                local v = ModRef:GetSharedVariable(key)
                S.setup = v
                return type(v) == "string" and v:find("^done ") ~= nil
            end, 120, "<core>.map.setup done"
        end)
        step("mapmod: setup check", function()
            if S.abort then return end
            check(type(S.setup) == "string" and S.setup:find("^done ") ~= nil, "MMSETUP the map service's setup reached done (%s)", tostring(S.setup))
        end)
        -- Game update V8.3.6 story 14: the HUD minimap row. Core's native part hooked the game's minimap lookup and journalmap.lua
        -- registered the fixture level's row from its Map marker. The game's own default for IsJournalMinimapVisible depends on
        -- the insertion flight (V8.3.6 stock hosted matches too), so the check is the lookup's effect, not a default: the hook is
        -- installed, the row is the fixture level's and has been served (the status counts the hits), and the game's own
        -- ToggleJournalMinimap flips IsJournalMinimapVisible and back (it does nothing when the lookup returns null).
        step("mapmod: minimap", function()
            if S.abort then return end
            return U.msAfter(3), 8
        end)
        step("mapmod: minimap check", function()
            if S.abort then return end
            local pcObj = FindFirstOf("PlayerController")
            local function vis() return pcObj and try(function() return pcObj:IsJournalMinimapVisible() end) end
            local v0 = vis()
            pcall(function() pcObj:ToggleJournalMinimap() end)
            local v1 = vis()
            pcall(function() pcObj:ToggleJournalMinimap() end)
            local v2 = vis()
            local st = try(function() return _G[CORE .. "_MinimapStatus"]() end)
            say("MMMINIMAP status %s; IsJournalMinimapVisible %s -> toggle %s -> toggle %s", tostring(st), tostring(v0), tostring(v1), tostring(v2))
            check(type(st) == "string" and st:find("hook=installed", 1, true) ~= nil and st:find(" row=" .. MAP_LEVEL .. " ", 1, true) ~= nil and st:find("hits=[1-9]") ~= nil
                and type(v0) == "boolean" and v1 == (not v0) and v2 == v0,
                "MMMINIMAP the lookup is hooked, the fixture level's row is registered and served, and the game's own toggle flips IsJournalMinimapVisible and back (%s; %s, %s, %s)",
                tostring(st), tostring(v0), tostring(v1), tostring(v2))
        end)
        -- Game update V8.3.4 story 7: a generator outage on the fixture's level (V8.3.4 gives a generator two minutes of backup
        -- heat and its rotating beacons). The fixture's Generator marker was wired by core (a light, a door); the host forces it
        -- on, cuts the power through the game's own GeneratorPowerCut (what its timer calls) and reads PoweredOn?, the outage
        -- window (generator.GeneratorOutage.EndServerSeconds, 120 s on from the cut: story 7's probe) and the wired light and
        -- door; the window is over by the touchdown step below. Only game state is read; nothing is kept across steps.
        local OUT = {}
        local function outageGen()
            for _, g in ipairs(FindAllOf("BP_GeneratorGameplayNew_C") or {}) do
                if try(function() return g:GetFullName():find("L_DemoMap", 1, true) ~= nil end) then return g end
            end
            return nil
        end
        local function serverNow()
            local g = FindFirstOf("BP_FirstPersonGameState_C")
            return g and tonumber(try(function() return g:GetServerWorldTimeSeconds() end)) or nil
        end
        local function outageRead(g)
            local lights, shown, doors, locked = 0, 0, 0, 0
            for _, prop in ipairs({ "Spotlights", "Pointlights" }) do
                local n = tonumber(try(function() return g[prop]:GetArrayNum() end)) or 0
                for i = 1, n do
                    local l = try(function() return g[prop][i] end)
                    local c = l and try(function() return l.LightComponent end)
                    if c then
                        lights = lights + 1
                        if try(function() return c:IsVisible() end) == true then shown = shown + 1 end
                    end
                end
            end
            local nd = tonumber(try(function() return g.Doors:GetArrayNum() end)) or 0
            for i = 1, nd do
                local d = try(function() return g.Doors[i] end)
                if d then
                    doors = doors + 1
                    if try(function() return d["Locked?"] end) == true then locked = locked + 1 end
                end
            end
            local oc = try(function() return g.GeneratorOutage end)
            return { on = try(function() return g["PoweredOn?"] end), ends = oc and tonumber(try(function() return oc.EndServerSeconds end)) or nil,
                lights = lights, shown = shown, doors = doors, locked = locked, now = serverNow() }
        end
        local function outageText(r)
            return string.format("PoweredOn?=%s outage.EndServerSeconds=%s serverNow=%s lights shown %d/%d doors locked %d/%d", tostring(r.on), tostring(r.ends),
                tostring(r.now), r.shown, r.lights, r.locked, r.doors)
        end
        step("mapmod: outage on", function()
            if S.abort then return end
            local g = outageGen()
            if not check(g ~= nil, "MMOUTAGE-GEN the fixture's level has its generator") then S.abort = true return end
            local okP = pcall(function() g["PoweredOn?"] = true end)
            local okR = pcall(function() g["OnRep_PoweredOn?"](g) end)
            say("MMOUTAGE forced power on: set=%s OnRep_PoweredOn?=%s", tostring(okP), tostring(okR))
            return U.msAfter(2), 6
        end)
        step("mapmod: outage on check", function()
            if S.abort then return end
            local g = outageGen()
            local r = g and outageRead(g)
            if not r then check(false, "MMOUTAGE-ON the generator is gone") return end
            say("MMOUTAGE powered: %s", outageText(r))
            check(r.on == true and r.lights > 0 and r.shown == r.lights and r.doors > 0 and r.locked == 0,
                "MMOUTAGE-ON powered: every wired light on and every wired door unlocked (%s)", outageText(r))
        end)
        step("mapmod: outage cut", function()
            if S.abort then return end
            local g = outageGen()
            local okC = g and pcall(function() g:GeneratorPowerCut() end)
            say("MMOUTAGE GeneratorPowerCut() = %s", tostring(okC))
            return U.msAfter(3), 8
        end)
        step("mapmod: outage cut check", function()
            if S.abort then return end
            local g = outageGen()
            local r = g and outageRead(g)
            if not r then check(false, "MMOUTAGE-CUT the generator is gone") return end
            OUT.cutEnds = r.ends
            say("MMOUTAGE cut: %s", outageText(r))
            local window = r.ends and r.now and (r.ends - r.now) or nil
            check(r.on == false and window ~= nil and window > 100 and window <= 121 and r.lights > 0 and r.shown == 0 and r.doors > 0 and r.locked == r.doors,
                "MMOUTAGE-CUT the cut turned the generator off, opened the two-minute backup window and put core's wired lights out and its door back on lock (%s; %s s left)", outageText(r), tostring(window))
        end)
        -- The game used to undo a travel made on top of its own (back to the menu within a few seconds, then the stock
        -- map): the level must still be the world after 15 s.
        step("mapmod: stay", function()
            if S.abort then return end
            return U.msAfter(15), 25
        end)
        step("mapmod: stay check", function()
            if S.abort then return end
            local w = X.worldName()
            check(w:find("L_DemoMap", 1, true) ~= nil, "MMSTAY the host is still in the fixture's level 15 s later (%s)", w:match("/Game/[^ ]+") or w)
        end)
        -- Game-update V8.3.3 story 78: the lobby countdown (the game's 2 minutes) ends and LobbyFade_C types the touchdown line;
        -- core's MAPTITLE touchdown line (map.title) is judged by check.ps1. The level must still be the world afterwards.
        step("mapmod: touchdown", function()
            if S.abort then return end
            return U.msAfter(170), 190
        end)
        step("mapmod: touchdown check", function()
            if S.abort then return end
            local w = X.worldName()
            check(w:find("L_DemoMap", 1, true) ~= nil, "MMTOUCH the host is still in the fixture's level after the lobby (%s)", w:match("/Game/[^ ]+") or w)
        end)
        -- Game update V8.3.8 story 2: V8.3.8 inlined one of the lookup's callers (the Journal map view's InitializeFieldMapView
        -- reads the table itself, a second lea site), so a detour on the lookup alone doesn't reach it. With the Journal open
        -- (the real map key, the game has started), the widget's own call answers false with no row registered and true with
        -- the fixture level's row (core lends it to the table's tutorial row), and the five Field* members are live; the row
        -- is registered again after the first call, as core had it.
        step("mapmod: journal open", function()
            if S.abort then return end
            return X.request("key M"), 30, "map key served"
        end)
        step("mapmod: journal settle", function() if S.abort then return end return U.msAfter(2), 6 end)
        step("mapmod: minimap view", function()
            if S.abort then return end
            -- every live MapWidget_C (V8.3.8: two, one of them never built; the real one is the one that turns true): paths are kept for the log, not the objects
            local function widgets()
                local out = {}
                for _, w in ipairs(FindAllOf("MapWidget_C") or {}) do
                    if try(function() return w:GetFullName():find("Default__", 1, true) == nil end) then out[#out + 1] = w end
                end
                return out
            end
            local function inits()
                local r = {}
                for i, w in ipairs(widgets()) do
                    r[i] = tostring(try(function() return w:InitializeFieldMapView() end))
                end
                return r
            end
            -- the natives directly (core's own state already holds this row; the same values go back in)
            local nRow, nClear = CORE .. "_MinimapRow", CORE .. "_MinimapClear"
            pcall(_G[nClear])
            local without = inits()
            local registered = pcall(_G[nRow], MAP_LEVEL, "/Game/Mods/DemoMap/Map/T_DemoMapPlan.T_DemoMapPlan", -6200, -6200, 6200, 6200, 1)
            local with = inits()
            local best, names = 0, {}
            for i, w in ipairs(widgets()) do
                local live = 0
                for _, m in ipairs({ "FieldEvacuationButton", "FieldEvacuationIcon", "FieldMinimapButton", "FieldRouteMessage", "FieldRouteLayer" }) do
                    if try(function() return w[m]:IsValid() end) == true then live = live + 1 end
                end
                best = math.max(best, live)
                names[#names + 1] = string.format("%s open=%s live=%d", try(function() return w:GetFullName():match("[^.:]+$") end) or "?", tostring(try(function() return w:IsInViewport() end)), live)
            end
            local st = try(function() return _G[CORE .. "_MinimapStatus"]() end)
            say("MMVIEW widgets %d [%s]; InitializeFieldMapView without the row [%s], with it [%s]; status %s", #with, table.concat(names, "; "), table.concat(without, ","), table.concat(with, ","), tostring(st))
            check(registered and #with >= 1 and not table.concat(without, ","):find("true", 1, true) and table.concat(with, ","):find("true", 1, true) ~= nil and best == 5 and type(st) == "string" and st:find("swap=in", 1, true) ~= nil,
                "MMVIEW the Journal's map view reads the fixture level's row (InitializeFieldMapView without [%s], with [%s]; best %d of 5 members live; %s)", table.concat(without, ","), table.concat(with, ","), best, tostring(st))
        end)
        step("mapmod: journal close", function()
            if S.abort then return end
            return X.request("key M"), 30, "map key served"
        end)
        -- 3 + 15 + 170 s after the cut the backup window (120 s) is over: the outage end reads 0 again, the generator stays off.
        step("mapmod: outage end check", function()
            if S.abort then return end
            local g = outageGen()
            local r = g and outageRead(g)
            if not r then check(false, "MMOUTAGE-END the generator is gone") return end
            say("MMOUTAGE end: %s", outageText(r))
            check(r.on == false and (r.ends == nil or r.ends == 0) and r.shown == 0 and r.locked == r.doors, "MMOUTAGE-END the backup window is over and the generator, its lights and its door are still off (%s)", outageText(r))
        end)
        -- Map service story 24: map mods in the end screen's Next Location. The match is ended through the game's own
        -- EndGameServer (what its win path calls); the end screen's one MapSelectButton_C (picker MultipleSelectBox) must list
        -- the game's four maps and then the fixture map; a stock choice and Retry travel as the game does (no rewrite), and
        -- from that stock map a second end screen's fixture choice and Retry land in the fixture's level with its setup done.
        -- Only strings and counts are kept between steps.
        local RETRY_CLASSES = { "EndGameUIWin_C", "EndGameUI_C", "EndGameUI1_C" }
        -- The selector is a child of the end screen (never IsInViewport itself), so liveOf can't be used: take the live one that
-- holds the most options (a destroyed one may linger until the next GC).
        local function endBox()
            local best, bn = nil, -1
            for _, w in ipairs(FindAllOf("MapSelectButton_C") or {}) do
                if U.v(w) then
                    local b = prop(w, "MultipleSelectBox")
                    local n = b and #items(b) or -1
                    if n > bn then best, bn = b, n end
                end
            end
            return best
        end
        local function endLeg(tag, pick, worldPart)
            step("mapmod: " .. tag .. " end game", function()
                if S.abort then return end
                local gs = FindFirstOf("BP_FirstPersonGameState_C")
                local ok, err = pcall(function() gs:EndGameServer() end)
                say("MMEND %s EndGameServer() = %s %s", tag, tostring(ok), ok and "" or tostring(err):match("^[^\n]*"))
                return function() local b = endBox() return b ~= nil and #items(b) >= 5 end, 90, "the end screen's Next Location holding the fixture map"
            end)
            step("mapmod: " .. tag .. " end list", function()
                if S.abort then return end
                local it = items(endBox())
                local first = {}; for i = 1, 4 do first[it[i] or ""] = true end
                local stockOk = #it >= 4
                for _, n in ipairs(STOCK) do if not first[n] then stockOk = false end end
                check(stockOk and #it == 5 and it[5] == MAP_NAME, "MMENDLIST %s the end screen's Next Location lists the game's four maps, then the fixture map, once (%s)", tag, table.concat(it, " | "))
                local oldListed = false
                for _, n in ipairs(it) do if n == OLD_NAME then oldListed = true end end
                check(not oldListed, "MMENDOLD %s the map built for an older core is not in Next Location", tag)
            end)
            shotStep("mapmod", "mapmod-end-" .. tag)
            step("mapmod: " .. tag .. " end choose", function()
                if S.abort then return end
                local box, listed = endBox(), false
                for _, n in ipairs(items(box)) do if n == pick then listed = true end end
                if not check(listed, "MMENDPICK %s '%s' is an option of the end screen's selector", tag, pick) then S.abort = true return end
                -- the selector's own arrow handlers, like a click: SetSelectedOption alone doesn't tell the game the choice
                local dir, clicks = U.BOX_NEXT, 0
                while shownOf(box) ~= pick and clicks < 12 do
                    local before = shownOf(box)
                    pcall(function() box[dir](box) end)
                    clicks = clicks + 1
                    if shownOf(box) == before then dir = (dir == U.BOX_NEXT) and U.BOX_PREV or U.BOX_NEXT end
                end
                return U.msAfter(1.5), 5
            end)
            shotStep("mapmod", "mapmod-end-" .. tag .. "-chosen")
            step("mapmod: " .. tag .. " end retry", function()
                if S.abort then return end
                local box = endBox()
                if not check(shownOf(box) == pick, "MMENDSHOWN %s the selector shows '%s' (shows '%s')", tag, pick, tostring(shownOf(box))) then S.abort = true return end
                local fired = false
                for _, c in ipairs(RETRY_CLASSES) do
                    local w = liveOf(c)
                    if w and not fired then fired = pcall(function() w:Retry() end) end
                end
                if not check(fired, "MMENDRETRY %s the end screen's Retry ran", tag) then S.abort = true return end
                return function() return X.worldName():find(worldPart, 1, true) ~= nil end, 240, "the world " .. worldPart
            end)
            step("mapmod: " .. tag .. " end landed", function()
                if S.abort then return end
                local w = X.worldName()
                check(w:find(worldPart, 1, true) ~= nil, "MMENDLEVEL %s the host landed in %s (%s)", tag, worldPart, w:match("/Game/[^ ]+") or w)
            end)
        end
        endLeg("stock", "The Forest", "ForestMap")
        step("mapmod: end stock settle", function() if S.abort then return end return U.msAfter(20), 30 end)
        endLeg("mod", MAP_NAME, "L_DemoMap")
        step("mapmod: end mod setup", function()
            if S.abort then return end
            local key = LOWER .. ".map.setup"
            return function() local v = ModRef:GetSharedVariable(key) S.setup = v return type(v) == "string" and v:find("^done .*L_DemoMap") ~= nil end, 120, "<core>.map.setup done on the fixture's level again"
        end)
        step("mapmod: end mod setup check", function()
            if S.abort then return end
            check(type(S.setup) == "string" and S.setup:find("^done .*L_DemoMap") ~= nil, "MMENDSETUP the map service's setup reached done on the fixture's level after the end screen's travel (%s)", tostring(S.setup))
        end)
    end

    function MM.buildOld()
        local S = {}
        local function menuLive() return liveOf(U.MENU_SHORT) end
        local function screen() return liveOf(U.CS_SHORT) end
        say("MAPOLDFIXTURE map '%s' at %s, cooked on older marker classes", MAP_NAME, MAP_LEVEL)
        toMenu("mapold")
        notice("mapold", "start", "MONOTICE core's notice about the refused map is open on the title menu")
        -- the level opened anyway, the way a hosted map (listen) and a plain OpenLevel do, and once spelled otherwise
        -- (other case, an object suffix: the guard compares neither)
        local spelled = MAP_LEVEL:gsub("DemoMap", "DEMOMAP") .. ".L_DemoMap"
        for _, leg in ipairs({ { tag = "listen", options = "listen" }, { tag = "solo", options = "" },
            { tag = "spelled", options = "", level = spelled } }) do
            local tag = leg.tag
            step("mapold: " .. tag .. " open", function()
                local g = FindFirstOf("BP_GameInstance_C")
                if not check(g ~= nil, "MOOPEN %s the game instance is there", tag) then S.abort = true return end
                local level = leg.level or MAP_LEVEL
                say("MAPOLD OpenLevel %s options='%s'", level, leg.options)
                StaticFindObject("/Script/Engine.Default__GameplayStatics"):OpenLevel(g, FName(level), true, leg.options)
                return U.msAfter(8), 20
            end)
            -- a stopped load goes on to the game's default map and from there to the title menu, which takes a moment
            step("mapold: " .. tag .. " menu back", function()
                if S.abort then return end
                local deadline = os.clock() + 60
                return function() return menuLive() ~= nil or os.clock() > deadline end, 70, "the title menu after the stopped load"
            end)
            step("mapold: " .. tag .. " still running", function()
                if S.abort then return end
                local w = X.worldName()
                check(w:find("NewMainMenu", 1, true) ~= nil, "MOSTAY %s the game is still on the title menu (%s)", tag, w:match("/Game/[^ ]+") or w)
                check(menuLive() ~= nil, "MOMENU %s the title menu is up", tag)
            end)
            notice("mapold", tag, "MOREFUSED " .. tag .. " core's notice about the stopped load is open")
            -- what stays on screen afterwards (the game has its own notice for a failed travel)
            step("mapold: " .. tag .. " after settle", function() if S.abort then return end return U.msAfter(2), 8 end)
            shotStep("mapold", "mapold-after-" .. tag)
        end
        step("mapold: click START GAME", function()
            local w = prop(menuLive(), U.START)
            local r = w and X.absR(w)
            if not check(r ~= nil and r.r > r.l, "MOPOINT START GAME has a screen rectangle") then S.abort = true return end
            local x, y = center(r)
            return X.request(string.format("click %d %d", x, y)), 40, "click START GAME"
        end)
        step("mapold: screen", function()
            if S.abort then return end
            return function() return screen() ~= nil end, 30, "the Create World screen"
        end)
        step("mapold: options settle", function() if S.abort then return end return U.msAfter(3), 8 end)
        step("mapold: options", function()
            if S.abort then return end
            local box = prop(screen(), "MultipleSelectBox_12")
            local it = {}
            pcall(function() box.Items:ForEach(function(_, el) it[#it + 1] = str(el:get()) or "?" end) end)
            local listed = false
            for _, n in ipairs(it) do if n == MAP_NAME then listed = true end end
            check(#it == 4 and not listed, "MOLISTED Create World's MAP choice holds the game's four maps only (%s)", table.concat(it, " | "))
        end)
        step("mapold: friends-only", function()
            if S.abort then return end
            local s = screen()
            local box = prop(s, "MultipleSelectBox_4")
            if not check(box ~= nil, "MOFRIENDS the session type box found") then S.abort = true return end
            local dir, clicks = U.BOX_NEXT, 0
            while str(try(function() return box.SelectedOption end)) ~= "Friends-Only" and clicks < 6 do
                local before = str(try(function() return box.SelectedOption end))
                pcall(function() box[dir](box) end)
                clicks = clicks + 1
                if str(try(function() return box.SelectedOption end)) == before then dir = U.BOX_PREV end
            end
            local fo = try(function() return s.FriendsOnly end)
            if not check(fo == true, "MOFRIENDS the screen is Friends-Only (FriendsOnly=%s)", tostring(fo)) then S.abort = true end
        end)
        step("mapold: click Create", function()
            if S.abort then check(false, "MOCREATE Create not clicked: an earlier step failed (a public session is never made)") return end
            local s = screen()
            local r = try(function() return s.FriendsOnly end) == true and X.absR(prop(s, "Create")) or nil
            if not check(r ~= nil and r.r > r.l, "MOCREATE Create is Friends-Only and on screen") then S.abort = true return end
            local x, y = center(r)
            return X.request(string.format("click %d %d", x, y)), 40, "click Create"
        end)
        step("mapold: stock world", function()
            if S.abort then return end
            return function()
                local w = X.worldName()
                return w ~= "" and not w:find("NewMainMenu", 1, true) and not w:find("GraphicsWarmup", 1, true)
            end, 180, "a stock world after Create"
        end)
        step("mapold: stock settle", function() if S.abort then return end return U.msAfter(10), 20 end)
        step("mapold: stock check", function()
            if S.abort then return end
            local w = X.worldName()
            check(w:find("/Game/Maps/", 1, true) ~= nil and not w:find("NewMainMenu", 1, true), "MOSTOCKWORLD a stock world was created after the refused loads (%s)", w:match("/Game/[^ ]+") or w)
        end)
    end

    return MM
end