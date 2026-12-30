-- <Core>SkelTest's part for core story 89 (a map's generator can power anything, or nothing), loaded by main.lua with
-- dofile (main.lua is at Lua's 200-locals limit). The generators scenario, written for the VM (run.ps1 -Scenario
-- generators -Target vm): host a Tower Island match solo (SmallMap?listen), end the lobby, spawn four Generator markers
-- next to the player and run core's own door, computer and generator sections on them (setup.runSection):
--   A  Equipment empty, Lights = a SpotLight and a PointLight spawned here
--   B  Equipment empty, Doors = a Door marker
--   C  everything empty
--   D  Equipment = a Computer marker (with its Landing marker and ReinforcementStart)
-- GEN-* checks: no FAIL line, four generators, A's lights off and B's door locked before any generator ran; then each
-- generator is run with a real interaction (the character's ServerInteract, then PrimaryInteractionClient) and A's lights
-- are on, B's door is unlocked, C is powered, D's radio is powered.
-- Never keeps a UObject across steps: paths and numbers only; each step finds what it needs again.
return function(X)
    local GT = {}
    local step, check, say, CORE = X.step, X.check, X.say, X.CORE
    local LOW = CORE:lower()
    local S = { lines = {}, gen = {} }
    local HELPERS = "/Script/AssetRegistry.Default__AssetRegistryHelpers"
    local function try(fn) local ok, r = pcall(fn) if ok then return r end return nil end
    local function setup() return require(LOW .. ".map.setup") end
    local function alive(o) return o ~= nil and setup().alive(o) end
    local function find(path) if not path then return nil end local o = try(function() return StaticFindObject(path) end) return alive(o) and o or nil end
    local function full(o) local f = try(function() return o:GetFullName() end) return f and (f:match("^%S+%s+(.+)$") or f) or nil end
    local function pawn() local p = try(function() return FindFirstOf("BP_FirstPersonCharacter_C") end) return alive(p) and p or nil end
    local function pause(sec) local t = os.clock() + sec return function() return os.clock() >= t end end
    local function loc(o) local l = try(function() return o:K2_GetActorLocation() end) return l and { X = l.X, Y = l.Y, Z = l.Z } or nil end
    local function firstLine(e) return (tostring(e):match("^[^\n]*")) end

    local function installLog()
        setup().init({ log = {
            info = function(fmt, ...) local s = string.format(fmt, ...) S.lines[#S.lines + 1] = s say("MAPLOG %s", s) end,
            warn = function(fmt, ...) say("MAPLOG WARN %s", string.format(fmt, ...)) end,
            error = function(fmt, ...) say("MAPLOG ERROR %s", string.format(fmt, ...)) end,
            debug = function() end,
        } })
    end

    local function loadClass(pkg, name)
        local cls = try(function() return StaticFindObject(pkg .. "." .. name) end)
        if alive(cls) then return cls end
        local h = StaticFindObject(HELPERS)
        local ok, c = pcall(function() return h:GetAsset({ PackageName = FName(pkg), AssetName = FName(name) }) end)
        return ok and alive(c) and c or nil
    end

    local function spawn(world, cls, at, what)
        local ok, a = pcall(function() return world:SpawnActor(cls, { X = at.X, Y = at.Y, Z = at.Z }, { Pitch = 0, Yaw = 0, Roll = 0 }) end)
        if ok and alive(a) then return a end
        say("GEN-STATE spawn of %s failed: %s", what, ok and "no actor" or firstLine(a))
        return nil
    end

    local function marker(world, kind, at)
        local cls = loadClass("/Game/Mods/" .. CORE .. "/Map/BP_Marker_" .. kind, "BP_Marker_" .. kind .. "_C")
        return cls and spawn(world, cls, at, "BP_Marker_" .. kind)
    end

    local function lightActor(world, classPath, component, at)
        local cls = try(function() return StaticFindObject(classPath) end)
        local a = alive(cls) and spawn(world, cls, at, classPath)
        if not a then return nil end
        local c = try(function() return a[component] end)
        pcall(function() c:SetMobility(2) end)
        pcall(function() c:SetIntensity(5000) end)
        return a
    end

    -- Light components of generator A's two lights that are visible, and how many there are.
    local function lightState()
        local shown, total = 0, 0
        for _, l in ipairs(S.lights or {}) do
            local a = find(l.path)
            local c = a and try(function() return a[l.component] end)
            if alive(c) then
                total = total + 1
                if try(function() return c:IsVisible() end) == true then shown = shown + 1 end
            end
        end
        return shown, total
    end

    local function door() return find(S.door) end
    local function locked() local d = door() if not d then return nil end return try(function() return d["Locked?"] end) end
    local function powered(path) local o = find(path) if not o then return nil end return try(function() return o["PoweredOn?"] end) end

    -- One real interaction with a generator, as the map kit's loader runs it: the pawn next to it, ServerInteract and
    -- PrimaryInteractionClient; the repair takes 11.55 s, and is finished through the game's own server RPC if it didn't.
    local function runGenerator(key)
        step("generators: run " .. key, function()
            local path = S.gen[key]
            local w, g = pawn(), find(path)
            if S.abort then return end
            if not check(w ~= nil and g ~= nil, "GEN-INTERACT %s: the character and the generator are there", key) then return end
            local at = loc(g)
            pcall(function() w:K2_TeleportTo({ X = at.X - 120, Y = at.Y, Z = at.Z + 100 }, { Pitch = 0, Yaw = 0, Roll = 0 }) end)
            local okS, errS = pcall(function() w:ServerInteract(g, w) end)
            local okC, errC = pcall(function() g:PrimaryInteractionClient(w) end)
            check(okS and okC, "GEN-INTERACT %s: ServerInteract and PrimaryInteractionClient ran (%s)", key, okS and (okC and "ok" or firstLine(errC)) or firstLine(errS))
            local t0 = os.clock()
            return function() return powered(path) == true or os.clock() - t0 >= 15 end, 20, "generator " .. key .. " repair"
        end)
        step("generators: finish " .. key, function()
            local path = S.gen[key]
            if S.abort or powered(path) == true then return end
            local t0, last = os.clock(), -1
            return function()
                if powered(path) == true or os.clock() - t0 >= 10 then return true end
                local now = math.floor(os.clock() - t0)
                if now ~= last then
                    last = now
                    local ok, err = pcall(function() find(path):RPCGenFinishServer() end)
                    say("GEN-STATE %s RPCGenFinishServer=%s", key, ok and "ok" or firstLine(err))
                end
                return false
            end, 15, "generator " .. key .. " finish"
        end)
        step("generators: leave " .. key, function()
            if S.abort then return end
            check(powered(S.gen[key]) == true, "GEN-POWERED %s PoweredOn?=%s", key, tostring(powered(S.gen[key])))
            -- leave the generator's interaction (camera, input) if the repair left it on
            local p = try(function() return FindFirstOf("PlayerController") end)
            pcall(function() StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"):SetInputMode_GameOnly(p, false) end)
            pcall(function() p:SetViewTargetWithBlend(pawn(), 0, 0, 0, false, false) end)
            return pause(3), 5, "leave " .. key
        end)
    end

    function GT.build()
        X.waitWorld("gen0", "NewMainMenu", 120)
        step("generators: log", installLog)
        X.travel("gen1", X.MATCH_MAP, "listen")
        X.waitWorld("gen1", "SmallMap", 150)
        X.touchdown("gen1")
        step("generators: hud", function() return function() return X.core().ui.hud.isVisible() end, 120, "HUD visible" end)
        step("generators: hud settle", function() return pause(4), 8, "settle" end)
        X.lobbyOver("gen1")
        -- The lobby pawn is replaced when the match starts: wait for a character that is low, still and so on the ground.
        step("generators: ground", function()
            local last, since
            return function()
                local w = pawn()
                if not w then return false end
                local l = loc(w)
                if l and l.Z < 20000 and last and math.abs(l.X - last.X) + math.abs(l.Y - last.Y) + math.abs(l.Z - last.Z) < 5 then
                    since = since or os.clock()
                    if os.clock() - since >= 6 then
                        say("GEN-STATE the match character stands at (%.0f,%.0f,%.0f)", l.X, l.Y, l.Z)
                        return true
                    end
                else since = nil end
                last = l
                return false
            end, 240, "the match character standing on the ground"
        end)

        step("generators: spawn", function()
            local w = pawn()
            if not check(w ~= nil, "GEN-PAWN the player's character is there") then S.abort = true return end
            local world, p = w:GetWorld(), loc(w)
            local function at(dx, dy, dz) return { X = p.X + dx, Y = p.Y + dy, Z = p.Z + (dz or -90) } end
            local okAll, why = pcall(function()
                local keys = { "A", "B", "C", "D" }
                local gm = {}
                for i, key in ipairs(keys) do
                    gm[key] = assert(marker(world, "Generator", at(600, -1500 + i * 600)), "generator marker " .. key)
                    gm[key].LocationName = "Story89 " .. key
                end
                local spot = assert(lightActor(world, "/Script/Engine.SpotLight", "SpotLightComponent", at(450, -900, 150)), "SpotLight")
                local point = assert(lightActor(world, "/Script/Engine.PointLight", "PointLightComponent", at(450, -800, 150)), "PointLight")
                gm.A.Lights = { spot, point }
                local dm = assert(marker(world, "Door", at(1400, -300)), "Door marker")
                gm.B.Doors = { dm }
                local landing = assert(marker(world, "Landing", at(3000, 900)), "Landing marker")
                local cm = assert(marker(world, "Computer", at(1400, 900)), "Computer marker")
                cm.LocationName = "Story89 Computer"
                cm.Landing = landing
                local start
                for _, ps in ipairs(FindAllOf("PlayerStart") or {}) do
                    if alive(ps) and full(ps:GetWorld()) == full(world) then start = ps break end
                end
                cm.ReinforcementStart = assert(start, "a PlayerStart of this level")
                gm.D.Equipment = { cm }
                S.markers = {}
                for _, key in ipairs(keys) do S.markers[key] = full(gm[key]) end
                S.computerMarker, S.doorMarker = full(cm), full(dm)
                S.lights = { { path = full(spot), component = "SpotLightComponent" }, { path = full(point), component = "PointLightComponent" } }
            end)
            if not check(okAll, "GEN-MARKERS the markers and lights spawned and set (%s)", okAll and "ok" or firstLine(why)) then S.abort = true return end
            local shown, total = lightState()
            say("GEN-STATE lights before the setup: %d of %d components visible", shown, total)
            return pause(1), 3, "markers"
        end)
        step("generators: setup", function()
            if S.abort then return end
            local w = pawn()
            if not check(w ~= nil, "GEN-PAWN the character is there for the setup") then S.abort = true return end
            local n0 = #S.lines
            local okN, nOk, nFail = pcall(function() return setup().runSection(w:GetWorld(), { "door", "computer", "generator" }) end)
            local fails = 0
            for i = n0 + 1, #S.lines do if S.lines[i]:find("^FAIL") then fails = fails + 1 end end
            check(okN and nFail == 0 and fails == 0, "GEN-RUN core's door, computer and generator sections: %s OK, %s FAIL (%s)", tostring(nOk), tostring(nFail), okN and "" or firstLine(nOk))
            local sp = setup().state().spawned or {}
            local n = 0
            for _, key in ipairs({ "A", "B", "C", "D" }) do
                S.gen[key] = sp[S.markers[key]]
                if find(S.gen[key]) then n = n + 1 end
            end
            S.door, S.radio = sp[S.doorMarker], sp[S.computerMarker]
            if not check(n == 4, "GEN-SPAWN %d of 4 generators spawned", n) then S.abort = true return end
            local counts = {}
            for _, key in ipairs({ "A", "B", "C", "D" }) do
                counts[#counts + 1] = tostring(try(function() return find(S.gen[key]).Equipment:GetArrayNum() end))
            end
            check(table.concat(counts, ",") == "0,0,0,1", "GEN-EQUIPMENT A,B,C,D Equipment=%s", table.concat(counts, ","))
            return pause(3), 5, "setup settle"
        end)
        step("generators: before", function()
            if S.abort then return end
            local shown, total = lightState()
            check(total == 2 and shown == 0, "GEN-DARK A's lights are off before it runs (%d of %d visible)", shown, total)
            check(locked() == true, "GEN-LOCKED B's door is locked before it runs (Locked?=%s)", tostring(locked()))
            local off = {}
            for _, key in ipairs({ "A", "B", "C", "D" }) do off[#off + 1] = tostring(powered(S.gen[key])) end
            check(table.concat(off, ",") == "false,false,false,false" and powered(S.radio) == false,
                "GEN-OFF PoweredOn? A,B,C,D=%s radio=%s before", table.concat(off, ","), tostring(powered(S.radio)))
        end)

        runGenerator("A")
        step("generators: A check", function()
            if S.abort then return end
            local shown, total = lightState()
            check(total == 2 and shown == total, "GEN-LIT A's lights are on (%d of %d visible)", shown, total)
            check(locked() == true, "GEN-OTHERS B's door stays locked after A (Locked?=%s)", tostring(locked()))
        end)
        runGenerator("B")
        step("generators: B check", function()
            if S.abort then return end
            check(locked() == false, "GEN-UNLOCKED B's door is unlocked (Locked?=%s)", tostring(locked()))
        end)
        runGenerator("C")
        step("generators: C check", function()
            if S.abort then return end
            check(pawn() ~= nil and powered(S.radio) == false, "GEN-EMPTY the empty generator ran; the radio is still off (%s)", tostring(powered(S.radio)))
        end)
        runGenerator("D")
        step("generators: D check", function()
            if S.abort then return end
            check(powered(S.radio) == true, "GEN-RADIO D's computer is powered (radio PoweredOn?=%s)", tostring(powered(S.radio)))
        end)
        step("generators: summary", function()
            check(S.abort ~= true, "GENDONE the scenario ran to its end")
        end)
    end

    return GT
end
