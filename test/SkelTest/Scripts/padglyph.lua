-- <Core>SkelTest's part for core story 58 (Steam Input glyphs for the connected pad: <Core>_PadGlyph, <Core>_PadFamily,
-- core.ui.device()'s second value), loaded by main.lua with dofile (main.lua is at Lua's 200-locals limit). Takes
-- main.lua's helpers and returns:
--   cases(phase)   the pg-* bad-input cases (bad-input, menu1 and match1): every argument check of the two natives is one
--                  clean error before anything starts (no call here starts Steam Input: CommonInput reports no gamepad in
--                  the VM), the features, device()'s shape and debug.device's family check
--   offThread(P)   both natives off the game thread: refused before any argument check (inside a LoopAsync block)
-- The menu scenario's Steam glyph steps (PGDEVICE, PGKENNEY, PGANSWER) are in pieces.lua, next to story 55's HINTDEV.
return function(X)
    local PG = {}
    local case, E, step, CORE = X.case, X.E, X.step, X.CORE
    local LOW = CORE:lower()
    local nG, nF = CORE .. "_PadGlyph", CORE .. "_PadFamily"
    local function G(...) return _G[nG](...) end
    local function Fm(...) return _G[nF](...) end
    local function f(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
    local KEY = nG .. ": argument 1 (key) must be one of a b x y lb rb dpad, got "

    function PG.cases(phase)
        step(phase .. ": padglyph cases", function()
            local P = phase .. ".pg-"
            case(P .. "glyph-none", nG .. "()", f(G), E.err(nG .. ": expected 1 argument (key), got 0"))
            case(P .. "glyph-two", nG .. "('a', 'b')", f(G, "a", "b"), E.err(nG .. ": expected 1 argument (key), got 2"))
            case(P .. "glyph-zz", nG .. "('zz')", f(G, "zz"), E.err(KEY .. "'zz'"))
            case(P .. "glyph-upper", nG .. "('A')", f(G, "A"), E.err(KEY .. "'A'"))
            case(P .. "glyph-lbrb", nG .. "('lbrb')", f(G, "lbrb"), E.err(KEY .. "'lbrb'"))
            case(P .. "glyph-empty", nG .. "('')", f(G, ""), E.err(KEY .. "''"))
            case(P .. "glyph-long", nG .. "(<300 bytes>)", f(G, ("a"):rep(300)), E.err(KEY .. "a string of 300 bytes"))
            -- UE4SS reads a Lua string up to its first NUL (LuaMadeSimple's get_string is lua_tostring): "\0a" reaches the
            -- native as "" ("a\0" as "a", a valid key, so it isn't a case here: it would start Steam Input)
            case(P .. "glyph-nul", nG .. "('\\0a')", f(G, "\0a"), E.err(KEY .. "''"))
            case(P .. "glyph-int", nG .. "(1)", f(G, 1), E.err(KEY .. "an integer"))
            case(P .. "glyph-float", nG .. "(1.5)", f(G, 1.5), E.err(KEY .. "a float"))
            case(P .. "glyph-nil", nG .. "(nil)", f(G, nil), E.err(KEY .. "nil"))
            case(P .. "glyph-bool", nG .. "(true)", f(G, true), E.err(KEY .. "a boolean"))
            case(P .. "glyph-table", nG .. "({})", f(G, {}), E.err(KEY .. "a table"))
            case(P .. "glyph-func", nG .. "(print)", f(G, print), E.err(KEY .. "a function"))
            case(P .. "glyph-obj", nG .. "(<an object>)", function() return G(StaticFindObject("/Script/Engine.Default__GameplayStatics")) end, E.err(KEY .. "a userdata"))
            case(P .. "family-arg", nF .. "(1)", f(Fm, 1), E.err(nF .. ": expected 0 arguments, got 1"))
            case(P .. "family-two", nF .. "('a', 'b')", f(Fm, "a", "b"), E.err(nF .. ": expected 0 arguments, got 2"))
            local core = X.core()
            case(P .. "has", "core.has('ui.device.family') and core.has('ui.hints.steamglyphs')",
                function() return core.has("ui.device.family"), core.has("ui.hints.steamglyphs") end,
                E.ret("true, true", function(r) return r[1] == true and r[2] == true end))
            case(P .. "device", "ui.device() [keyboard in the VM: one value; a gamepad: the family second]", function() return core.ui.device() end,
                E.ret("'keyboard', or 'gamepad' and a family or nil", function(r)
                    if r[1] == "keyboard" then return r.n == 1 end
                    return r[1] == "gamepad" and r.n <= 2 and (r[2] == nil or type(r[2]) == "string")
                end))
            case(P .. "debugdevice-family", "ui.debug.device('gamepad:zz')", f(core.ui.debug.device, "gamepad:zz"),
                E.err(LOW .. ".ui.debug.device: device must be nil, 'gamepad' or 'keyboard', got 'gamepad:zz' (or 'gamepad:<family>', family one of generic, playstation, steam, steamdeck, switch, xbox)"))
            case(P .. "debugdevice-num", "ui.debug.device(1)", f(core.ui.debug.device, 1),
                E.err(LOW .. ".ui.debug.device: device must be nil, 'gamepad' or 'keyboard', got 1"))
        end)
    end

    function PG.offThread(P)
        case(P .. "off-pg-glyph", nG .. "('a') [off thread]", f(G, "a"), E.err(nG .. " refused: called off the game thread"))
        case(P .. "off-pg-glyph-bad", nG .. "('zz') [off thread]", f(G, "zz"), E.err(nG .. " refused: called off the game thread"))
        case(P .. "off-pg-family", nF .. "() [off thread]", f(Fm), E.err(nF .. " refused: called off the game thread"))
    end

    return PG
end
