-- <Core>SkelTest's part for core story 57 (the evac helicopter over its Landing: <Core>_MapEvac, core-internal), loaded by
-- main.lua with dofile (main.lua is at Lua's 200-locals limit). Takes main.lua's helpers and returns:
--   cases(phase)   the evac-* bad-input cases (bad-input, menu1 and match1): every argument check (count, types,
--                  finiteness, range, the 64-pair cap) is one clean error; a well-formed pair far from any radio arms
--                  (1) or is refused because the radio's class isn't loaded (nil, "<path> is not loaded"), then the
--                  table is cleared again (no arguments -> 0), so the world keeps the game's own evac
--   offThread(P)   the native off the game thread: refused before any argument check (inside a LoopAsync block)
-- Never keeps a UObject: the one userdata argument is found for its case and dropped.
return function(X)
    local EV = {}
    local case, E, step, CORE = X.case, X.E, X.step, X.CORE
    local nM = CORE .. "_MapEvac"
    local function M(...) return _G[nM](...) end
    local function f(...) local a = table.pack(...) return function() return M(table.unpack(a, 1, a.n)) end end
    local function rep(n, v) local t = {} for i = 1, n do t[i] = v end return table.unpack(t, 1, n) end
    local COUNT = nM .. ": expected a multiple of 6 arguments (per pair: the computer's x, y, z, then its landing's x, y, z), got "
    local FAR = 9999000 -- a computer no radio stands within 100 uu of (and |v| <= 1e7)

    function EV.cases(phase)
        step(phase .. ": evac cases", function()
            local P = phase .. ".evac-"
            -- counts: a multiple of 6, at most 64 pairs
            case(P .. "count-1", nM .. "(0)", f(0), E.err(COUNT .. "1"))
            case(P .. "count-5", nM .. "(<5 numbers>)", f(rep(5, 0)), E.err(COUNT .. "5"))
            case(P .. "count-7", nM .. "(<7 numbers>)", f(rep(7, 0)), E.err(COUNT .. "7"))
            case(P .. "count-11", nM .. "(<11 numbers>)", f(rep(11, 0)), E.err(COUNT .. "11"))
            case(P .. "count-390", nM .. "(<65 pairs>)", f(rep(390, 0)), E.err(nM .. ": at most 64 pairs (384 arguments), got 390 arguments"))
            case(P .. "count-6000", nM .. "(<1000 pairs>)", f(rep(6000, 0)), E.err(nM .. ": at most 64 pairs (384 arguments), got 6000 arguments"))
            -- types: Lua numbers only (no numeric strings), checked in order
            case(P .. "type-str", nM .. "('1', 0, 0, 0, 0, 0)", f("1", 0, 0, 0, 0, 0), E.err(nM .. ": argument 1 must be a number, got a string"))
            case(P .. "type-numstr", nM .. "(0, 0, 0, '12', 0, 0)", f(0, 0, 0, "12", 0, 0), E.err(nM .. ": argument 4 must be a number, got a string"))
            case(P .. "type-nil", nM .. "(0, 0, 0, 0, 0, nil)", f(0, 0, 0, 0, 0, nil), E.err(nM .. ": argument 6 must be a number, got nil"))
            case(P .. "type-bool", nM .. "(true, 0, 0, 0, 0, 0)", f(true, 0, 0, 0, 0, 0), E.err(nM .. ": argument 1 must be a number, got a boolean"))
            case(P .. "type-table", nM .. "(0, {}, 0, 0, 0, 0)", f(0, {}, 0, 0, 0, 0), E.err(nM .. ": argument 2 must be a number, got a table"))
            case(P .. "type-func", nM .. "(0, 0, print, 0, 0, 0)", f(0, 0, print, 0, 0, 0), E.err(nM .. ": argument 3 must be a number, got a function"))
            case(P .. "type-obj", nM .. "(<an object>, 0, 0, 0, 0, 0)", function()
                return M(StaticFindObject("/Script/Engine.Default__GameplayStatics"), 0, 0, 0, 0, 0)
            end, E.err(nM .. ": argument 1 must be a number, got a userdata"))
            case(P .. "type-second", nM .. "(<a pair>, 0, 0, 0, 0, 0, 'x')", f(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, "x"), E.err(nM .. ": argument 12 must be a number, got a string"))
            -- finiteness and range
            case(P .. "nan", nM .. "(0/0, ...)", f(0 / 0, 0, 0, 0, 0, 0), E.err(nM .. ": argument 1 is not a finite number"))
            case(P .. "inf", nM .. "(0, math.huge, ...)", f(0, math.huge, 0, 0, 0, 0), E.err(nM .. ": argument 2 is not a finite number"))
            case(P .. "neginf", nM .. "(..., -math.huge)", f(0, 0, 0, 0, 0, -math.huge), E.err(nM .. ": argument 6 is not a finite number"))
            case(P .. "big", nM .. "(1e7 + 1, ...)", f(1e7 + 1, 0, 0, 0, 0, 0), E.err(nM .. ": argument 1 is out of range"))
            case(P .. "bigneg", nM .. "(..., -2e7, ...)", f(0, 0, 0, 0, -2e7, 0), E.err(nM .. ": argument 5 is out of range"))
            case(P .. "maxint", nM .. "(math.maxinteger, ...)", f(math.maxinteger, 0, 0, 0, 0, 0), E.err(nM .. ": argument 1 is out of range"))
            -- a well-formed call: armed (the radio's class loaded) or the reason it isn't; then cleared again
            case(P .. "pair", nM .. "(<one pair, 1e7 at the edge, far from any radio>)", f(FAR, FAR, 0, 1e7, -1e7, 0),
                E.ret("1, or nil and \"... is not loaded\"", function(r)
                    return (r.n == 1 and r[1] == 1) or (r[1] == nil and type(r[2]) == "string" and r[2]:find(" is not loaded", 1, true) ~= nil)
                end))
            case(P .. "clear", nM .. "() [clears the table]", f(), E.ret("exactly 0", function(r) return r.n == 1 and r[1] == 0 and math.type(r[1]) == "integer" end))
            case(P .. "clear-again", nM .. "() [nothing left]", f(), E.ret("exactly 0", function(r) return r.n == 1 and r[1] == 0 end))
        end)
    end

    function EV.offThread(P)
        case(P .. "off-evac-clear", nM .. "() [off thread]", f(), E.err(nM .. " refused: called off the game thread"))
        case(P .. "off-evac-bad", nM .. "('x') [off thread]", f("x"), E.err(nM .. " refused: called off the game thread"))
    end

    return EV
end
