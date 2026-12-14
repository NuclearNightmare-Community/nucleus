-- <Core>SkelTest's debug-stats part (core story 65: <Core>_DebugStats and core.debug.stats), loaded by main.lua with
-- dofile (main.lua is at Lua's 200-locals limit). Takes main.lua's helpers and returns:
--   badInput(phase)  the stats-* cases: the native's argument checks, the wrapper's shape (four integers, a fresh table,
--                    every bad argument refused with nil, "takes no arguments"), and the counts moving: one handle made
--                    and freed (handles +1, -1), one channel call (calls +1 at least), one deliberately faulting request
--                    (the test-only op debug-fault-test: faults +1 exactly, and the one CHANNEL request failed WARN that
--                    check.ps1 allows for it)
--   offThread(P)     the native off the game thread (it touches no UObject, so the answer is the same)
return function(X)
    local ST = {}
    local case, E, step, CORE = X.case, X.E, X.step, X.CORE
    local nD = CORE .. "_DebugStats"
    local function Dn(...) return _G[nD](...) end
    local function f(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
    local function isCount(v) return math.type(v) == "integer" and v >= 0 end
    local function shape(s)
        return type(s) == "table" and isCount(s.faults) and isCount(s.handles) and isCount(s.calls) and isCount(s.slowTicks) and s.nativeMissing == nil
    end
    local function nilReason(why) return E.ret("nil, \"" .. why .. "\"", function(r) return r.n == 2 and r[1] == nil and r[2] == why end) end
    local isTrue = E.ret("true", function(r) return r.n >= 1 and r[1] == true end)

    local function argCases(P, tag)
        local t = tag or ""
        case(P .. "stats-native", nD .. "()" .. t, f(Dn),
            E.ret("two integers >= 0", function(r) return r.n == 2 and isCount(r[1]) and isCount(r[2]) end))
        for _, b in ipairs({ { "1", 1 }, { "nil", nil }, { "str", "x" }, { "table", {} }, { "true", true }, { "two", 1, 2 } }) do
            local args = b[1] == "nil" and function() return nil end or function() return table.unpack(b, 2, math.max(#b, 2)) end
            case(P .. "stats-native-" .. b[1], nD .. "(" .. b[1] .. ")" .. t, function() return Dn(args()) end, E.err(nD .. ": expected 0 arguments"))
        end
    end

    local function wrapperCases(P)
        local core = X.core()
        local function dbg() return core.debug end
        case(P .. "stats-has", "core.has(\"debug\") and core.has(\"debug.stats\")", function() return core.has("debug") and core.has("debug.stats") end, isTrue)
        case(P .. "stats-shape", "core.debug.stats()", function() return shape(dbg().stats()) end, isTrue)
        case(P .. "stats-fresh", "core.debug.stats() twice; an edit of the first", function()
            local a = dbg().stats()
            local before = a.faults
            a.faults, a.calls = 123456789, 123456789
            local b = dbg().stats()
            return a ~= b and b.faults == before and b.calls < 123456789
        end, isTrue)
        case(P .. "stats-arg-1", "core.debug.stats(1)", function() return dbg().stats(1) end, nilReason("takes no arguments"))
        case(P .. "stats-arg-table", "core.debug.stats({})", function() return dbg().stats({}) end, nilReason("takes no arguments"))
        case(P .. "stats-arg-nils", "core.debug.stats(nil, nil)", function() return dbg().stats(nil, nil) end, nilReason("takes no arguments"))
        case(P .. "stats-arg-nochange", "a refused call changes no count", function()
            local a = dbg().stats()
            dbg().stats(1)
            local b = dbg().stats()
            return b.faults == a.faults and b.handles == a.handles and b.slowTicks == a.slowTicks and b.calls == a.calls + 1
        end, isTrue)
        case(P .. "stats-payload", "channel op debug-stats with a payload", function() return core.call("debug-stats", "x") end, E.callErr("err:bad-request debug-stats takes no payload"))
        case(P .. "stats-handles", "a handle made and freed: handles +1, then -1", function()
            local pc = FindFirstOf("PlayerController")
            if not pc then return false, "no PlayerController" end
            local a = dbg().stats()
            local h = core.ref(pc)
            local b = dbg().stats()
            core.free(h)
            local c = dbg().stats()
            return b.handles == a.handles + 1 and c.handles == a.handles, string.format("%d %d %d", a.handles, b.handles, c.handles)
        end, isTrue)
        case(P .. "stats-calls", "one channel call raises calls", function()
            local a = dbg().stats()
            core.call("ping")
            local b = dbg().stats()
            return b.calls >= a.calls + 2, string.format("%d -> %d", a.calls, b.calls)
        end, isTrue)
        case(P .. "stats-fault", "one faulting channel request raises faults by exactly 1", function()
            local a = dbg().stats()
            local ok, reply = core.call("debug-fault-test")
            local b = dbg().stats()
            return ok == false and tostring(reply):find("^err:internal ") ~= nil and b.faults == a.faults + 1, string.format("%d -> %d (%s)", a.faults, b.faults, tostring(reply))
        end, isTrue)
        case(P .. "stats-slow", "debug-slow raises slowTicks by 1 and is not a call", function()
            local a = dbg().stats()
            local ok = core.call("debug-slow")
            local b = dbg().stats()
            return ok == true and b.slowTicks == a.slowTicks + 1 and b.calls == a.calls + 1, string.format("%d -> %d", a.slowTicks, b.slowTicks)
        end, isTrue)
    end

    -- The real path: hud.lua's account() on a tick over its limit, through the bind connect made (common.coreCall).
    local function hudCases(P)
        case(P .. "stats-slow-payload", "debug-slow with a payload is refused, bumps nothing and counts as a call", function()
            local core = X.core()
            local a = core.debug.stats()
            local ok, reply = core.call("debug-slow", "x")
            local b = core.debug.stats()
            return ok == false and tostring(reply):find("^err:bad%-request debug%-slow takes no payload") ~= nil
                and b.slowTicks == a.slowTicks and b.calls == a.calls + 2, tostring(reply)
        end, isTrue)
        case(P .. "stats-slow-hud", "two hud account() ticks over the limit in one minute: slowTicks +2", function()
            local core = X.core()
            local lo = CORE:lower()
            local okH, H = pcall(require, lo .. ".ui.hud")
            local okC, CM = pcall(require, lo .. ".ui.common")
            if not (okH and okC and type(H._account) == "function" and type(CM.coreCall) == "function") then return false, "hud._account or common.coreCall missing" end
            local a = core.debug.stats()
            local now = core.clock.micros()
            H._account(5000, 0, now, false, false)
            H._account(5000, 0, now + 1000, false, false)
            local b = core.debug.stats()
            return b.slowTicks == a.slowTicks + 2, string.format("%d -> %d", a.slowTicks, b.slowTicks)
        end, isTrue)
    end

    function ST.badInput(phase)
        local P = phase .. "."
        step(phase .. ": stats cases", function()
            argCases(P)
            wrapperCases(P)
            hudCases(P)
        end)
    end

    function ST.offThread(P)
        argCases(P .. "off-", " [off thread]")
    end

    return ST
end