-- <Core>SkelTest's part for game update V8.3.6 story 14 (the HUD minimap row for map mods: <Core>_MinimapRow,
-- <Core>_MinimapClear, <Core>_MinimapStatus; core's native part hooks the game's minimap lookup), loaded by main.lua with
-- dofile (main.lua is at Lua's 200-locals limit). Takes main.lua's helpers and returns:
--   cases(phase)   the minimap-* bad-input cases (bad-input, menu1 and match1): every argument check (count, types, level,
--                  picture, rectangle, flag) is one clean "<Core>_MinimapRow: " error and nothing is stored; the status
--                  reads the hook and row; a well-formed row registers (a level no world has: the lookup never matches
--                  it) and is cleared again, so the world keeps the game's own table
--   offThread(P)   the three natives off the game thread: refused before any argument check (inside a LoopAsync block)
-- Never keeps a UObject: nothing here touches one.
return function(X)
    local MN = {}
    local case, E, step, CORE = X.case, X.E, X.step, X.CORE
    local nRow, nClear, nStatus = CORE .. "_MinimapRow", CORE .. "_MinimapClear", CORE .. "_MinimapStatus"
    local function R(...) return _G[nRow](...) end
    local function f(...) local a = table.pack(...) return function() return R(table.unpack(a, 1, a.n)) end end
    local LV = "/Game/Mods/ZzNoSuchMap/Maps/L_None" -- a package no world has
    local PIC = "/Game/Mods/ZzNoSuchMap/Maps/T_None.T_None"
    local COUNT = nRow .. ": expected 6 or 7 arguments (level, picture, minX, minY, maxX, maxY[, flag]), got "
    local function pre(got) return nRow .. ": " .. got end
    local function bad(part) return E.err(pre(part)) end
    local function badStart(part) return E.err(pre(part)) end -- E.err matches a substring: the problem, then the quoted text

    function MN.cases(phase)
        step(phase .. ": minimap cases", function()
            local P = phase .. ".minimap-"
            -- counts
            case(P .. "count-0", nRow .. "()", f(), E.err(COUNT .. "0"))
            case(P .. "count-5", nRow .. "(<5 args>)", f(LV, PIC, -1000, -1000, 1000), E.err(COUNT .. "5"))
            case(P .. "count-8", nRow .. "(<8 args>)", f(LV, PIC, -1000, -1000, 1000, 1000, 1, 2), E.err(COUNT .. "8"))
            -- types, in argument order
            case(P .. "type-level-nil", nRow .. "(nil, ...)", f(nil, PIC, -1000, -1000, 1000, 1000), E.err(nRow .. ": argument 1 (level) must be a string, got nil"))
            case(P .. "type-level-num", nRow .. "(5, ...)", f(5, PIC, -1000, -1000, 1000, 1000), E.err(nRow .. ": argument 1 (level) must be a string, got an integer"))
            case(P .. "type-level-table", nRow .. "({}, ...)", f({}, PIC, -1000, -1000, 1000, 1000), E.err(nRow .. ": argument 1 (level) must be a string, got a table"))
            case(P .. "type-picture-bool", nRow .. "(..., true, ...)", f(LV, true, -1000, -1000, 1000, 1000), E.err(nRow .. ": argument 2 (picture) must be a string, got a boolean"))
            case(P .. "type-picture-func", nRow .. "(..., print, ...)", f(LV, print, -1000, -1000, 1000, 1000), E.err(nRow .. ": argument 2 (picture) must be a string, got a function"))
            case(P .. "type-minx-str", nRow .. "(..., '-1000', ...)", f(LV, PIC, "-1000", -1000, 1000, 1000), E.err(nRow .. ": argument 3 (minX) must be a number, got a string"))
            case(P .. "type-miny-nil", nRow .. "(..., nil, ...)", f(LV, PIC, -1000, nil, 1000, 1000), E.err(nRow .. ": argument 4 (minY) must be a number, got nil"))
            case(P .. "type-maxx-table", nRow .. "(..., {}, ...)", f(LV, PIC, -1000, -1000, {}, 1000), E.err(nRow .. ": argument 5 (maxX) must be a number, got a table"))
            case(P .. "type-maxy-bool", nRow .. "(..., false)", f(LV, PIC, -1000, -1000, 1000, false), E.err(nRow .. ": argument 6 (maxY) must be a number, got a boolean"))
            case(P .. "type-flag-str", nRow .. "(..., '1')", f(LV, PIC, -1000, -1000, 1000, 1000, "1"), E.err(nRow .. ": argument 7 (flag) must be an integer, got a string"))
            case(P .. "type-flag-float", nRow .. "(..., 1.5)", f(LV, PIC, -1000, -1000, 1000, 1000, 1.5), E.err(nRow .. ": argument 7 (flag) must be an integer, got a float"))
            case(P .. "type-flag-nil", nRow .. "(..., nil)", f(LV, PIC, -1000, -1000, 1000, 1000, nil), E.err(nRow .. ": argument 7 (flag) must be an integer, got nil"))
            case(P .. "flag-2", nRow .. "(..., 2)", f(LV, PIC, -1000, -1000, 1000, 1000, 2), E.err(nRow .. ": flag must be 0 or 1, got 2"))
            case(P .. "flag-neg", nRow .. "(..., -1)", f(LV, PIC, -1000, -1000, 1000, 1000, -1), E.err(nRow .. ": flag must be 0 or 1, got -1"))
            -- the level
            case(P .. "level-empty", nRow .. "('', ...)", f("", PIC, -1000, -1000, 1000, 1000), badStart("level is empty"))
            case(P .. "level-game", nRow .. "(<a game level>, ...)", f("/Game/Maps/Gameplay", PIC, -1000, -1000, 1000, 1000), badStart("level isn't a package path under /Game/Mods/<Mod>/"))
            case(P .. "level-object", nRow .. "(<an object path>, ...)", f(LV .. ".L_None", PIC, -1000, -1000, 1000, 1000), badStart("level isn't a package path /Game/Mods/<Mod>/<package>"))
            case(P .. "level-dotdot", nRow .. "(<a path with ..>, ...)", f("/Game/Mods/ZzNoSuchMap/../Maps/L", PIC, -1000, -1000, 1000, 1000), badStart("level isn't a package path /Game/Mods/<Mod>/<package>"))
            case(P .. "level-slashes", nRow .. "(<a double slash>, ...)", f("/Game/Mods/ZzNoSuchMap//L", PIC, -1000, -1000, 1000, 1000), badStart("level isn't a package path /Game/Mods/<Mod>/<package>"))
            case(P .. "level-long", nRow .. "(<257 characters>, ...)", f("/Game/Mods/Z/" .. string.rep("a", 244), PIC, -1000, -1000, 1000, 1000), badStart("level is 257 characters, cap 256"))
            case(P .. "level-ctl", nRow .. "(<a newline>, ...)", f("/Game/Mods/ZzNoSuchMap/L\nx", PIC, -1000, -1000, 1000, 1000), badStart("level isn't a package path /Game/Mods/<Mod>/<package>"))
            -- the picture
            case(P .. "picture-empty", nRow .. "(..., '', ...)", f(LV, "", -1000, -1000, 1000, 1000), badStart("picture is empty"))
            case(P .. "picture-game", nRow .. "(..., <the game's picture>, ...)", f(LV, "/Game/Graphics/Journal/extra/MapHu4d.MapHu4d", -1000, -1000, 1000, 1000), badStart("picture isn't an object path under /Game/Mods/<Mod>/"))
            case(P .. "picture-other-mod", nRow .. "(..., <another mod's picture>, ...)", f(LV, "/Game/Mods/Other/T.T", -1000, -1000, 1000, 1000), badStart("picture isn't in the level's own folder /Game/Mods/<Mod>/"))
            case(P .. "picture-nodot", nRow .. "(..., <a package path>, ...)", f(LV, "/Game/Mods/ZzNoSuchMap/T_None", -1000, -1000, 1000, 1000), badStart("picture isn't an object path /Game/<package>.<name>"))
            case(P .. "picture-dotdot", nRow .. "(..., <a path with ..>, ...)", f(LV, "/Game/Mods/ZzNoSuchMap/../T.T", -1000, -1000, 1000, 1000), badStart("picture isn't an object path /Game/<package>.<name>"))
            case(P .. "picture-sub", nRow .. "(..., <a sub-object path>, ...)", f(LV, PIC .. ":sub", -1000, -1000, 1000, 1000), badStart("picture's object name has a character other than letters, digits and _"))
            case(P .. "picture-long", nRow .. "(..., <257 characters>, ...)", f(LV, "/Game/Mods/ZzNoSuchMap/" .. string.rep("a", 120) .. "." .. string.rep("b", 113), -1000, -1000, 1000, 1000), badStart("picture is 257 characters, cap 256"))
            -- the rectangle
            case(P .. "rect-nan", nRow .. "(..., 0/0, ...)", f(LV, PIC, 0 / 0, -1000, 1000, 1000), bad("rectangle isn't four finite numbers under 1e9"))
            case(P .. "rect-inf", nRow .. "(..., math.huge, ...)", f(LV, PIC, -1000, -1000, math.huge, 1000), bad("rectangle isn't four finite numbers under 1e9"))
            case(P .. "rect-neginf", nRow .. "(..., -math.huge, ...)", f(LV, PIC, -1000, -math.huge, 1000, 1000), bad("rectangle isn't four finite numbers under 1e9"))
            case(P .. "rect-big", nRow .. "(..., 1e9, ...)", f(LV, PIC, -1000, -1000, 1e9, 1000), bad("rectangle isn't four finite numbers under 1e9"))
            case(P .. "rect-maxint", nRow .. "(..., math.maxinteger, ...)", f(LV, PIC, -1000, -1000, 1000, math.maxinteger), bad("rectangle isn't four finite numbers under 1e9"))
            case(P .. "rect-tiny", nRow .. "(..., 99 cm wide)", f(LV, PIC, 0, 0, 99, 1000), bad("rectangle isn't at least 1 m on each axis with min below max"))
            case(P .. "rect-flat", nRow .. "(..., zero high)", f(LV, PIC, -1000, 5, 1000, 5), bad("rectangle isn't at least 1 m on each axis with min below max"))
            case(P .. "rect-reversed", nRow .. "(..., min above max)", f(LV, PIC, 1000, 1000, -1000, -1000), bad("rectangle isn't at least 1 m on each axis with min below max"))
            -- nothing above stored a row; the status reads the hook and no row
            case(P .. "status-none", nStatus .. "() [after the refusals]", function() return _G[nStatus]() end,
                E.ret("hook=<state> row=none", function(r) return type(r[1]) == "string" and r[1]:match("^hook=%a+ row=none hits=%d+ ") ~= nil end))
            case(P .. "status-args", nStatus .. "(1)", function() return _G[nStatus](1) end, E.err(nStatus .. ": expected 0 arguments, got 1"))
            case(P .. "clear-args", nClear .. "(1)", function() return _G[nClear](1) end, E.err(nClear .. ": expected 0 arguments, got 1"))
            case(P .. "clear-none", nClear .. "() [nothing registered]", function() return _G[nClear]() end, E.ret("false", function(r) return r.n == 1 and r[1] == false end))
            -- a well-formed row for a level no world has: registered (true when the lookup is hooked, false when it is not),
            -- then listed by the status, replaced by a second one, cleared, and the status is clean again
            case(P .. "ok", nRow .. "(<a valid row>)", f(LV, PIC, -1000, -1000, 1000, 1000),
                E.ret("a boolean", function(r) return r.n == 1 and type(r[1]) == "boolean" end))
            case(P .. "status-row", nStatus .. "() [one row]", function() return _G[nStatus]() end,
                E.ret("row=" .. LV, function(r) return type(r[1]) == "string" and r[1]:find(" row=" .. LV .. " ", 1, true) ~= nil end))
            case(P .. "ok-flag0", nRow .. "(<a valid row>, 0) [replaces it]", f(LV .. "2", PIC, -1e8, -1e8, 1e8, 1e8, 0),
                E.ret("a boolean", function(r) return r.n == 1 and type(r[1]) == "boolean" end))
            case(P .. "status-replaced", nStatus .. "() [the second row]", function() return _G[nStatus]() end,
                E.ret("row=" .. LV .. "2", function(r) return type(r[1]) == "string" and r[1]:find(" row=" .. LV .. "2 ", 1, true) ~= nil end))
            case(P .. "clear", nClear .. "() [clears the row]", function() return _G[nClear]() end, E.ret("true", function(r) return r.n == 1 and r[1] == true end))
            case(P .. "clear-again", nClear .. "() [nothing left]", function() return _G[nClear]() end, E.ret("false", function(r) return r.n == 1 and r[1] == false end))
            case(P .. "status-clean", nStatus .. "() [after the clear]", function() return _G[nStatus]() end,
                E.ret("row=none", function(r) return type(r[1]) == "string" and r[1]:find(" row=none ", 1, true) ~= nil end))
        end)
    end

    function MN.offThread(P)
        local off = nRow .. " refused: called off the game thread"
        case(P .. "off-minimap-row", nRow .. "(<valid>) [off thread]", f(LV, PIC, -1000, -1000, 1000, 1000), E.err(off))
        case(P .. "off-minimap-row-bad", nRow .. "('x') [off thread]", f("x"), E.err(off))
        case(P .. "off-minimap-clear", nClear .. "() [off thread]", function() return _G[nClear]() end, E.err(nClear .. " refused: called off the game thread"))
        case(P .. "off-minimap-status", nStatus .. "() [off thread]", function() return _G[nStatus]() end, E.err(nStatus .. " refused: called off the game thread"))
    end

    return MN
end
