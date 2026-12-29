-- <Core>SkelTest's part for map mods v1 story 3 (the join check for map-mod lobbies; core's lua/pkg/map/join.lua), loaded
-- by main.lua with dofile (main.lua is at Lua's 200-locals limit). Returns a function taking main.lua's helpers and
-- returning run(scenario): the pair-run roles (tools/vm/pair.ps1 with test/pair/nucleus-scenarios.ps1; PairDriver creates
-- the friends-only session, the fixture map mod DemoMap is installed on both machines, or not on the client):
--   mapjoin-host            (A) rewrites the map of the game's own OpenHostedMap travel to the fixture's level (what core's
--                           MAP choice does when the player picks the map; here there is no Create World screen), logs every
--                           world (MAPJOIN world ...), its own hostMods() (host list with the fixture, source self) and ends
--                           45 s after it is in the fixture's level.
--   mapjoin-client          (B, same version) logs every world, hostMods() (source host, the fixture 1.0.0) and the game's
--                           failure events; ends after 25 s in the level (it must stay).
--   mapjoin-client-old      (B, the fixture's mod.json at another version) as above; ends 40 s after it is back on the
--                           title menu (core must take it there).
--   mapjoin-client-outdated (B with the fixture built for an older core and its old-marker pak; map service story 29) as
--                           mapjoin-client-missing, ending 90 s after it is back on the title menu.
--   mapjoin-client-missing  (B without the fixture) as above; the level never loads; ends 40 s after the first failure
--                           event it sees, or 150 s after the first world.
-- The game's failure events (HandleTravelError, HandleNetworkError, ShowFailureMessage, with their arguments) are logged
-- by every client role: that is the missing-map measurement (README "Map mods: the join check"). Core's own message is
-- judged from core's [Core] JOIN lines in the same log. Never keeps a UObject across ticks.
return function(X)
    local N = {}
    local say, CORE = X.say, X.CORE
    local LOWER = CORE:lower()
    local MAP_LEVEL = "/Game/Mods/DemoMap/Maps/L_DemoMap"
    local MAP_ID = "nuclearnightmare-community.demomap"
    local HOST_VERSION = "1.0.0"
    local OPEN_HOSTED = "/Script/NuclearNightmare.NNPartyTravelLibrary:OpenHostedMap"
    local GI = "/Game/FirstPerson/Blueprints/BP_GameInstance.BP_GameInstance_C:"
    local R = { checks = 0, failures = 0 }
    -- Map mods v1 story 6 (the maptitle pair scenario): Scripts/stay.txt, when staged, is how long the host stays in the level (the
    -- matching client 10 s less), so the lobby countdown ends and the touchdown line is typed; otherwise 45 s and 25 s.
    local STAY_HOST, STAY_CLIENT = 45, 25
    do
        local dir = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)[/\\]")
        local f = dir and io.open(dir .. "\\stay.txt", "r")
        local n = f and tonumber(f:read("*l") or "")
        if f then f:close() end
        if n and n >= 45 and n <= 600 then STAY_HOST, STAY_CLIENT = n, n - 10 end
    end
    local function core() return X.core() end
    local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
    local function try(f) local ok, v = pcall(f) if ok then return v end return nil end
    local function rcheck(cond, fmt, ...)
        R.checks = R.checks + 1
        if not cond then R.failures = R.failures + 1 end
        say("%s " .. fmt, cond and "OK" or "FAIL", ...)
        return cond
    end
    local function finish(why)
        if R.done then return end
        R.done = true
        say("END result=%s checks=%d failures=%d%s", (R.failures == 0 and R.checks > 0) and "PASS" or "FAIL", R.checks, R.failures, why and (" reason=" .. why) or "")
    end
    local function worldName()
        local pc = try(function() return FindFirstOf("PlayerController") end)
        return pc and try(function() return pc:GetWorld():GetFullName() end) or nil
    end
    local function pkgOf(w) return type(w) == "string" and (w:match("(/[%w_/%-]+)%.[%w_%-]+$") or w:sub(1, 80)) or "nil" end
    local function serverTime()
        local pc = try(function() return FindFirstOf("PlayerController") end)
        local t = pc and try(function() return pc:GetWorld().GameState:GetServerWorldTimeSeconds() end)
        return type(t) == "number" and string.format("%.3f", t) or "?"
    end
    local function hmText(l)
        if type(l) ~= "table" then return tostring(l) end
        local out = {}
        for _, e in ipairs(l) do out[#out + 1] = string.format("%s=%s@%s", tostring(e.id), tostring(e.version), tostring(e.scope)) end
        return table.concat(out, ",")
    end

    -- ------------------------------------------------------------ hooks (retried until the functions exist)
    local hooked = {}
    local function hookRetry(list)
        local okL, h = pcall(LoopInGameThreadWithDelay, 1000, function()
            local missing = 0
            for _, hk in ipairs(list) do
                if not hooked[hk.path] then
                    local ok = hk.nocheck or pcall(function() if not StaticFindObject(hk.path) then error("no") end end)
                    local okR = ok and pcall(RegisterHook, hk.path, hk.pre or function() end, hk.post)
                    if okR then hooked[hk.path] = true; say("MAPJOIN hooked %s", hk.path:match("[^:.]+$")) else missing = missing + 1 end
                end
            end
            return missing == 0
        end)
        if not okL then say("MAPJOIN hook loop failed: %s", firstLine(h)) end
    end
    local function val(p) local ok, v = pcall(function() return p:get() end) return ok and tostring(v) or "?" end
    local function eventHooks()
        local function ev(name)
            return { path = GI .. name, post = function(_, a, b) R.firstEvent = R.firstEvent or os.clock() say("MAPJOIN event %s a=%s b=%s world=%s server=%s", name, val(a or {}), val(b or {}), pkgOf(worldName()), serverTime()) end }
        end
        return { ev("HandleTravelError"), ev("HandleNetworkError"), ev("ShowFailureMessage") }
    end

    -- The host: rewrite OpenHostedMap's map to the fixture's level, once.
    local function hostHooks()
        return { { path = OPEN_HOSTED, pre = function(_, _, level)
            local ok, err = pcall(function()
                local asset = MAP_LEVEL:match("([^/]+)$")
                local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
                local ref = ksl:Conv_SoftObjPathToSoftObjRef({ AssetPath = { PackageName = FName(MAP_LEVEL), AssetName = FName(asset) }, SubPathString = "" })
                level:set(ref)
                local back = try(function() return level:get():GetObjectID():GetAssetPathName():ToString() end)
                say("MAPJOIN host OpenHostedMap map rewritten to %s", tostring(back))
            end)
            if not ok then say("MAPJOIN host rewrite failed: %s", firstLine(err)) end
        end } }
    end

    -- ------------------------------------------------------------ the ticks
    local function common(now)
        local w = worldName()
        if w ~= R.world then
            R.world, R.worldAt = w, now
            R.inMap = type(w) == "string" and w:find("L_DemoMap", 1, true) ~= nil
            R.inMenu = type(w) == "string" and w:find("NewMainMenu", 1, true) ~= nil
            R.worlds = (R.worlds or 0) + 1
            if R.inMenu then R.menus, R.menuAt = (R.menus or 0) + 1, now end
            local role = try(function() return core().net.role() end)
            if role == "client" and not R.inMap then R.sawClientWorld = true end
            if R.inMenu and R.sawClientWorld and not R.inMap then R.menuAfterClientAt = R.menuAfterClientAt or now end
            if R.inMap then R.mapAt = R.mapAt or now end
            if R.inMenu and R.mapAt then R.menuAfterMapAt = R.menuAfterMapAt or now end
            say("MAPJOIN world %d %s role=%s server=%s", R.worlds, pkgOf(w), tostring(try(function() return core().net.role() end)), serverTime())
        end
        -- Map mods v1 story 6 probe (the maptitle scenario): what the arrival screens' code sees, every 5 s in the level
        if R.inMap and STAY_HOST > 45 and now - (R.probeAt or 0) >= 5 then
            R.probeAt = now
            local function cnt(c) return try(function() local a = FindAllOf(c); return a and #a or 0 end) end
            local ln = try(function()
                local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics"):GetGameState(FindFirstOf("PlayerController"))
                return gs.LevelName:ToString()
            end)
            local title = try(function() local w = FindFirstOf("LobbyCountDown_C"); return w and w.TextBlock_1:GetText():ToString() end)
            local status = try(function() local w = FindFirstOf("LobbyFade_C"); return w and w.StatusReportString:ToString() end)
            say("MAPTITLE probe t=%.0f LevelName=%s countdown=%s title=%s fade=%s status=%s", now - (R.mapAt or now), tostring(ln), tostring(cnt("LobbyCountDown_C")), tostring(title), tostring(cnt("LobbyFade_C")), tostring(status))
            if not R.tdProbed then
                R.tdProbed = true
                for _, k in ipairs({ "SmallMap", "CravasseMap", "ForestMap", "L_DemoMap", "" }) do
                    local t = try(function()
                        local lib = StaticFindObject("/Script/NuclearNightmare.Default__NNPlayerNoticeLocalizationLibrary")
                        local r = lib:TouchdownStatus(k)
                        return type(r) == "userdata" and r:ToString() or tostring(r)
                    end)
                    say("MAPTITLE probe TouchdownStatus(%q) = %s", k, tostring(t))
                end
            end
        end
        local okH, l, src, ver = pcall(function() return core().net.hostMods() end)
        if not okH then l = nil end
        local s = hmText(l) .. "|" .. tostring(src) .. "|" .. tostring(ver)
        if l ~= nil and s ~= R.hm then
            R.hm = s
            say("MAPJOIN hostmods list=%s source=%s core=%s world=%s", hmText(l), tostring(src), tostring(ver), pkgOf(w))
            if R.inMap and not R.hmChecked and (src == "host" or src == "self") then
                R.hmChecked = true
                rcheck(hmText(l):find(MAP_ID .. "=" .. HOST_VERSION .. "@both", 1, true) ~= nil, "MAPJOIN hostmods in the level carry the map mod %s %s (source %s)", MAP_ID, HOST_VERSION, tostring(src))
            end
        end
        return w
    end

    local function hostTick()
        local now = os.clock()
        common(now)
        if R.inMap and now - R.mapAt >= STAY_HOST then finish() end
        if not R.mapAt and now - (R.t0 or now) > 600 then rcheck(false, "MAPJOIN host never reached the fixture's level") finish("no-map") end
        R.t0 = R.t0 or now
    end

    local function clientTick(variant)
        local now = os.clock()
        R.t0 = R.t0 or now
        common(now)
        if variant == "match" then
            if R.inMap and now - R.mapAt >= STAY_CLIENT then
                rcheck(R.inMap, "MAPJOIN client stayed in the fixture's level for %d s", STAY_CLIENT)
                finish()
            elseif R.menuAfterMapAt then
                rcheck(false, "MAPJOIN client left the level although the version matches")
                finish("left")
            elseif now - R.t0 > 900 then rcheck(false, "MAPJOIN client never reached the level") finish("no-map") end
        elseif variant == "old" then
            if R.menuAfterMapAt and now - R.menuAfterMapAt >= 40 then
                rcheck(true, "MAPJOIN client is back on the title menu after the map (server clock at the level: %s)", tostring(R.mapAt and "seen" or "?"))
                finish()
            elseif now - R.t0 > 900 then rcheck(false, "MAPJOIN client never got back to the menu") finish("no-menu") end
        else -- missing
            -- the outdated-map client's load is stopped before its level exists: it is judged by the second title menu
            local back = R.label and (R.menus or 0) >= 2 and R.menuAt or (not R.label and R.menuAfterClientAt)
            if back and now - back >= 90 then
                rcheck(true, "MAPJOIN the %s client is back on the title menu (events seen: %s)", R.label or "missing-map", tostring(R.firstEvent ~= nil))
                rcheck(not R.mapAt, "MAPJOIN the %s client never loaded the fixture's level", R.label or "missing-map")
                finish()
            end
            -- the outdated-map client waits for the menu (its checks above); only the missing-map one ends on the events
            if R.firstEvent and now - R.firstEvent >= 40 and not R.label then rcheck(not R.mapAt, "MAPJOIN the missing-map client never loaded the fixture's level") finish() end
            if R.label and now - R.t0 >= 600 then rcheck(false, "MAPJOIN the %s client never got back to the menu", R.label) finish("no-menu") end
            if R.worlds and now - R.t0 >= 150 and not R.firstEvent and not R.label then
                say("MAPJOIN no failure event within 150 s")
                finish("no-event")
            end
            if R.inMap then rcheck(false, "MAPJOIN the missing-map client reached the level") finish("in-level") end
        end
    end

    function N.run(scenario)
        say("MAPJOINROLE %s (core %s)", scenario, tostring(try(function() return core().version end)))
        local tickFn, list
        if scenario == "mapjoin-host" then
            tickFn = hostTick
            list = hostHooks()
        else
            local variant = scenario == "mapjoin-client" and "match" or (scenario == "mapjoin-client-old" and "old" or "missing")
            if scenario == "mapjoin-client-outdated" then R.label = "outdated-map" end
            tickFn = function() clientTick(variant) end
            list = eventHooks()
        end
        hookRetry(list)
        local handle
        local okL, res = pcall(LoopInGameThreadWithDelay, 500, function()
            if R.done then if handle then pcall(CancelDelayedAction, handle) handle = nil end return end
            local ok, err = pcall(tickFn)
            if not ok then
                R.errors = (R.errors or 0) + 1
                if R.errors <= 3 then rcheck(false, "MAPJOINROLE tick threw: %s", firstLine(err)) end
            end
        end)
        if okL then handle = res else say("END result=FAIL checks=0 failures=1 reason=loop (%s)", firstLine(res)) end
    end

    return N
end
