-- <Core>SkelTest's core.world and core.alive part (core story 84), loaded by main.lua with dofile (main.lua is at Lua's
-- 200-locals limit). Takes main.lua's helpers and returns:
--   start()           skeleton and the net pair roles: watches core.world, registers this mod's own LoadMap post-hook
--                     after the watch, and logs one line per watcher call (check.ps1 matches them to core's NET world
--                     lines):
--                       WORLD watch role=<role> map=<map> sameFrame=<true|false> first=<true|false>
--                     sameFrame: the watcher had run by the time this mod's hook ran; first: the world already loaded
--                     when the watch began. Inside the watcher, core.net.role() and core.world.get() must equal its
--                     arguments.
--   preConnect(r)     the pre-world-get case from main.lua's call before connect
--   badInput(phase)   the world-* and alive-* bad-input cases (menu1 = standalone, match1 = listen host)
--   offThread(P, o)   the same off the game thread; o: a live object taken on the game thread
return function(X)
    local W = {}
    local case, E, step, check, say, CORE = X.case, X.E, X.step, X.check, X.say, X.CORE
    local LOWER = CORE:lower()
    local FN = LOWER .. ".world."
    local function core() return X.core() end
    local function f(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
    local function firstLine(e) return (tostring(e):match("^[^\n]*")) end

    -- ---------------------------------------------------------------- the logging watcher
    function W.start()
        local world = core().world
        if type(world) ~= "table" then check(false, "WORLD core.world is missing") return end
        local pending, hookRuns = {}, 0
        local function flush(sameFrame)
            for _, p in ipairs(pending) do
                say("WORLD watch role=%s map=%s sameFrame=%s first=%s", p.role, p.map, tostring(sameFrame), tostring(not sameFrame and hookRuns == 0))
            end
            pending = {}
        end
        say("WORLD watching")
        local okW, err = pcall(world.watch, function(role, map)
            local netRole = core().net.role()
            local r, m = world.get()
            if netRole ~= role or r ~= role or m ~= map then
                check(false, "WORLD in the watcher role=%s map=%s but net.role()=%s get()=%s,%s", role, map, tostring(netRole), tostring(r), tostring(m))
            end
            pending[#pending + 1] = { role = role, map = map }
        end)
        if not okW then check(false, "WORLD watch raised: %s", firstLine(err)) return end
        -- After the watch, so it runs after core.world's own hook in the same load.
        local okH, errH = pcall(RegisterLoadMapPostHook, function()
            local ok, e = pcall(function()
                hookRuns = hookRuns + 1
                if #pending == 0 then say("WORLD watch MISSED in load %d", hookRuns) end
                flush(true)
            end)
            if not ok then check(false, "WORLD hook threw: %s", firstLine(e)) end
        end)
        if not okH then check(false, "WORLD could not register the LoadMap hook: %s", firstLine(errH)) end
        local okL, errL = pcall(LoopInGameThreadWithDelay, 250, function() flush(false) end)
        if not okL then check(false, "WORLD could not start the flush loop: %s", firstLine(errL)) end
    end

    -- ---------------------------------------------------------------- bad-input
    function W.preConnect(r)
        case("pre-world-get", "world.get() [before connect]", function()
            if r[1] then return r[2] end
            error(r[2], 0)
        end, E.err(FN .. "get: called before connect"))
    end

    local faulty = { raised = 0, good = 0 }
    local function isTrue(r) return r[1] == true end
    local function isFalse(r) return r[1] == false end

    local function aliveCases(P)
        local c = core()
        local alive = c.alive
        local freed = function()
            local h = c.ref(X.pc())
            c.free(h)
            return alive(c.deref(h))
        end
        case(P .. "alive-none", "core.alive()", f(alive), E.ret("false", isFalse))
        case(P .. "alive-nil", "core.alive(nil)", f(alive, nil), E.ret("false", isFalse))
        case(P .. "alive-number", "core.alive(5)", f(alive, 5), E.ret("false", isFalse))
        case(P .. "alive-string", "core.alive('x')", f(alive, "x"), E.ret("false", isFalse))
        case(P .. "alive-table", "core.alive({})", f(alive, {}), E.ret("false", isFalse))
        case(P .. "alive-function", "core.alive(print)", f(alive, print), E.ret("false", isFalse))
        case(P .. "alive-handle", "core.alive(<a handle number>)", function()
            local h = c.ref(X.pc())
            local r = alive(h)
            c.free(h)
            return r
        end, E.ret("false", isFalse))
        case(P .. "alive-freed", "core.alive(core.deref(<a freed handle>))", freed, E.ret("false", isFalse))
        case(P .. "alive-pc", "core.alive(<PlayerController>)", function() return alive(X.pc()) end, E.ret("true", isTrue))
    end

    function W.badInput(phase)
        local host = phase ~= "menu1"
        local P = phase .. "."
        step(phase .. ": world cases", function()
            local c = core()
            local world = c.world
            if type(world) ~= "table" or type(c.alive) ~= "function" then check(false, "CASE %sworld core.world or core.alive is missing", P) return end
            local role, map = host and "host" or "standalone", host and X.MATCH_MAP or X.MENU_MAP
            case(P .. "world-get", "world.get() [" .. phase .. "]", f(world.get),
                E.ret(role .. ", " .. map, function(r) return r[1] == role and r[2] == map end))
            case(P .. "world-get-arg", "world.get(1)", f(world.get, 1), E.err(FN .. "get: takes no arguments"))
            case(P .. "world-watch-none", "world.watch()", f(world.watch), E.err(FN .. "watch: fn must be a function, got nil"))
            case(P .. "world-watch-str", "world.watch('fn')", f(world.watch, "fn"), E.err(FN .. "watch: fn must be a function, got string"))
            case(P .. "world-watch-two", "world.watch(fn, 2)", f(world.watch, print, 2), E.err(FN .. "watch: takes 1 argument (fn)"))
            case(P .. "world-unwatch-str", "world.unwatch('1')", f(world.unwatch, "1"), E.err(FN .. "unwatch: id must be a number, got string"))
            case(P .. "world-unwatch-none", "world.unwatch()", f(world.unwatch), E.err(FN .. "unwatch: id must be a number, got nil"))
            case(P .. "world-unwatch-two", "world.unwatch(1, 2)", f(world.unwatch, 1, 2), E.err(FN .. "unwatch: takes 1 argument (id)"))
            case(P .. "world-unwatch-unknown", "world.unwatch(987654)", f(world.unwatch, 987654), E.ret("false", isFalse))
            local okW, id = pcall(world.watch, function() end)
            case(P .. "world-watch-ok", "world.watch(fn)", function() return okW, id end,
                E.ret("true, an integer id", function(r) return r[1] == true and math.type(r[2]) == "integer" end))
            if okW then
                case(P .. "world-unwatch-ok", "world.unwatch(<that id>)", f(world.unwatch, id), E.ret("true", isTrue))
                case(P .. "world-unwatch-again", "world.unwatch(<that id>) again", f(world.unwatch, id), E.ret("false", isFalse))
            end
            local ids = {}
            for i = 1, 64 do local okI, w = pcall(world.watch, function() end) if okI then ids[#ids + 1] = w end end
            case(P .. "world-watch-65", "world.watch(fn) [65th in this state]", f(world.watch, function() end), E.err(FN .. "watch: 64 watches in this mod, cap 64"))
            for _, w in ipairs(ids) do pcall(world.unwatch, w) end
            aliveCases(P)
            -- One watcher that raises on every world and one good one, from the menu on (checked in the match).
            if not host and not faulty.ids then
                faulty.ids = {
                    world.watch(function() faulty.raised = faulty.raised + 1 error("world watcher raises on purpose", 0) end),
                    world.watch(function() faulty.good = faulty.good + 1 end),
                }
            elseif host then
                case(P .. "world-faulty", "a raising watcher and a good one over two worlds: calls",
                    function() return faulty.raised, faulty.good end, E.ret("2, 2", function(r) return r[1] == 2 and r[2] == 2 end))
                for _, w in ipairs(faulty.ids or {}) do pcall(world.unwatch, w) end
                local a = X.pc():GetWorld():SpawnActor(StaticFindObject("/Script/Engine.Actor"), { X = 0, Y = 0, Z = -60000 }, { Pitch = 0, Yaw = 0, Roll = 0 })
                case(P .. "alive-spawned", "core.alive(<an actor just spawned>)", function() return c.alive(a) end, E.ret("true", isTrue))
                case(P .. "alive-destroyed", "core.alive(<that actor> right after K2_DestroyActor)", function()
                    a:K2_DestroyActor()
                    return c.alive(a)
                end, E.ret("false", isFalse))
            end
            return X.after(1), 3, "world watchers polled"
        end)
    end

    function W.offThread(P, obj)
        local c = core()
        local world = c and c.world
        if type(world) ~= "table" then return end
        for _, fn in ipairs({ "get", "watch", "unwatch" }) do
            local arg = fn == "watch" and function() end or (fn == "unwatch" and 1 or nil)
            case(P .. "off-world-" .. fn, "world." .. fn .. "(...) [off thread]", function() return world[fn](arg) end,
                E.err(FN .. fn .. ": called off the game thread"))
        end
        case(P .. "off-alive", "core.alive(<a live object>) [off thread]", function() return c.alive(obj) end, E.ret("false", function(r) return r[1] == false end))
    end

    return W
end
