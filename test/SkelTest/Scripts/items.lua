-- <Core>SkelTest's part for game update V8.3.3 story 75 (the Item marker spawns catalogued game items by ItemName), loaded
-- by main.lua with dofile (main.lua is at Lua's 200-locals limit). The items scenario, written for the VM (run.ps1
-- -Scenario items -Target vm): host a Tower Island match solo (SmallMap?listen), end the lobby, then
--   A. Shotgun + Buckshot: two BP_Marker_Item actors are spawned at run time next to the player (class
--      /Game/Mods/<Core>/Map/BP_Marker_Item), ItemName set, and core's own items section is run on them
--      (setup.runItems, the same code the map load runs): ITA-SPAWN (Ammo 6, no FAIL), ITA-PICK (the game's pickup
--      route, PickUpItem, as the map kit's loader does it), ITA-EQUIP, ITA-FIRE and ITA-RELOAD (ammo read before and
--      after through the game's own WeaponAmmo:GetAmmoDisplay and the item's Ammo; a real LMB click and the R key first,
--      the character's own function when the input did not change the ammo; the route used is logged)
--   B. every catalogued item (core's catalogue copy, lua/pkg/map/items.lua) in one grid of markers, a second grid of the
--      same classes spawned directly with SpawnActor (the stock reference), shots of both grids, and a pickup of each
--      (ITB-*). The inventory's capacity is raised first (the test copy only).
-- Never keeps a UObject across steps: paths and numbers only; each step finds what it needs again.
return function(X)
    local IT = {}
    local step, check, say, CORE = X.step, X.check, X.say, X.CORE
    local LOW = CORE:lower()
    local S = { fails = 0, names = {}, markers = {}, direct = {} }
    local HELPERS = "/Script/AssetRegistry.Default__AssetRegistryHelpers"
    local MARKER = { "/Game/Mods/" .. CORE .. "/Map/BP_Marker_Item", "BP_Marker_Item_C" }
    local function try(fn) local ok, r = pcall(fn) if ok then return r end return nil end
    local function setup() return require(LOW .. ".map.setup") end
    local function catalogue() return require(LOW .. ".map.items") end
    local function alive(o) return o ~= nil and setup().alive(o) end
    local function find(path) if not path then return nil end local o = try(function() return StaticFindObject(path) end) return alive(o) and o or nil end
    local function full(o) local f = try(function() return o:GetFullName() end) return f and (f:match("^%S+%s+(.+)$") or f) or nil end
    local function pawn() local p = try(function() return FindFirstOf("BP_FirstPersonCharacter_C") end) return alive(p) and p or nil end
    local function num(v) return type(v) == "number" and v or nil end
    local function f2(v) return type(v) == "number" and string.format("%.2f", v) or tostring(v) end
    local function pause(sec) local t = os.clock() + sec return function() return os.clock() >= t end end
    local function shot(label) step("items: shot " .. label, function() return X.request("shot " .. label), 40, "screenshot " .. label end) end
    local function loc(o) local l = try(function() return o:K2_GetActorLocation() end) return l and { X = l.X, Y = l.Y, Z = l.Z } or nil end

    -- The log lines of core's items section (setup.init's logger): kept, and printed as MAPLOG lines.
    local function installLog()
        local lines = {}
        S.lines = lines
        setup().init({ log = {
            info = function(fmt, ...) local s = string.format(fmt, ...) lines[#lines + 1] = s say("MAPLOG %s", s) end,
            warn = function(fmt, ...) say("MAPLOG WARN %s", string.format(fmt, ...)) end,
            error = function(fmt, ...) say("MAPLOG ERROR %s", string.format(fmt, ...)) end,
            debug = function() end,
        } })
    end

    local function markerClass()
        local cls = try(function() return StaticFindObject(MARKER[1] .. "." .. MARKER[2]) end)
        if alive(cls) then return cls end
        local h = StaticFindObject(HELPERS)
        local ok, c = pcall(function() return h:GetAsset({ PackageName = FName(MARKER[1]), AssetName = FName(MARKER[2]) }) end)
        return ok and alive(c) and c or nil
    end

    -- Spawns one BP_Marker_Item per entry of list ({ name, X, Y, Z }) and sets ItemName; returns the marker paths.
    local function spawnMarkers(world, list)
        local cls = markerClass()
        if not cls then return nil, "BP_Marker_Item did not load" end
        local out = {}
        for _, e in ipairs(list) do
            local ok, m = pcall(function() return world:SpawnActor(cls, { X = e.X, Y = e.Y, Z = e.Z }, { Pitch = 0, Yaw = 0, Roll = 0 }) end)
            if not ok or not alive(m) then return nil, "marker spawn failed for " .. e.name .. ": " .. tostring(ok and "no actor" or m):match("^[^\n]*") end
            local set = pcall(function() m.ItemName = e.name end)
            if not set or try(function() return m.ItemName:ToString() end) ~= e.name then return nil, "ItemName not set on the marker for " .. e.name end
            out[#out + 1] = { name = e.name, path = full(m) }
        end
        return out
    end

    local function teleport(w, at, yaw)
        pcall(function() w:K2_TeleportTo({ X = at.X, Y = at.Y, Z = at.Z }, { Pitch = 0, Yaw = yaw or 0, Roll = 0 }) end)
        pcall(function() local pc = FindFirstOf("PlayerController") pc:SetControlRotation({ Pitch = -10, Yaw = yaw or 0, Roll = 0 }) end)
    end

    local function invCount(w) return try(function() return w.ItemsInInv:GetArrayNum() end) end
    local function ammoDisplay(w, item)
        local wa = try(function() return w.WeaponAmmo end)
        if not alive(wa) or not alive(item) then return nil end
        local a, b, c, d = {}, {}, {}, {}
        local ok, r1, r2, r3, r4, r5 = pcall(function() return wa:GetAmmoDisplay(item, a, b, c, d) end)
        if not ok then return nil, tostring(r1):match("^[^\n]*") end
        local function val(x) if type(x) == "number" then return x end if type(x) == "table" or type(x) == "userdata" then local g = try(function() return x:get() end) return num(g) end return nil end
        -- the out values come back after the return value, or in the tables passed; take whichever carries numbers
        local L, R = val(r2) or val(a), val(r3) or val(b)
        return { loaded = L, reserve = R, raw = table.concat({ tostring(r1), tostring(r2), tostring(r3), tostring(r4), tostring(r5) }, ","), cap = val(r4) or val(c) }
    end
    local function ammoText(w, item)
        local d, why = ammoDisplay(w, item)
        local ia = alive(item) and num(try(function() return item.Ammo end)) or nil
        return string.format("item.Ammo=%s display(loaded=%s reserve=%s)%s Buckshot=%s", f2(ia), d and tostring(d.loaded) or "?", d and tostring(d.reserve) or "?",
            why and (" [" .. why .. "]") or "", tostring(try(function() return w.Buckshot end)))
    end

    function IT.build()
        local COUNT = 0
        for _ in pairs(catalogue().items) do COUNT = COUNT + 1 end
        X.waitWorld("items0", "NewMainMenu", 120)
        step("items: log", function() installLog() say("ITEMSCENARIO catalogue build %s, %d names", tostring(catalogue().build), (function() local n = 0 for _ in pairs(catalogue().items) do n = n + 1 end return n end)()) end)
        X.travel("items1", X.MATCH_MAP, "listen")
        X.waitWorld("items1", "SmallMap", 150)
        X.touchdown("items1")
        step("items: hud", function() return function() return X.core().ui.hud.isVisible() end, 120, "HUD visible" end)
        step("items: hud settle", function() return pause(4), 8, "settle" end)
        X.lobbyOver("items1")
        -- The lobby pawn is replaced when the match starts (the nuke flight drops a new character): wait for a character that
        -- is low (the lobby platform is far above the island), has stopped moving for 6 s and is on the ground.
        step("items: ground", function()
            local last, since
            return function()
                local w = pawn()
                if not w then return false end
                local l = loc(w)
                local mv = try(function() return w.CharacterMovement.MovementMode end)
                if l and l.Z < 20000 and last and math.abs(l.X - last.X) + math.abs(l.Y - last.Y) + math.abs(l.Z - last.Z) < 5 then
                    since = since or os.clock()
                    if os.clock() - since >= 6 then
                        say("ITEMSGROUND the match character stands at (%.0f,%.0f,%.0f), movement mode %s", l.X, l.Y, l.Z, tostring(mv))
                        return true
                    end
                else since = nil end
                last = l
                return false
            end, 240, "the match character standing on the ground"
        end)
        step("items: shaders settle", function() return pause(10), 14, "shaders" end)

        -- ------------------------------------------------------------ A: Shotgun + Buckshot
        step("itemsA: spawn", function()
            local w = pawn()
            if not check(w ~= nil, "ITA-PAWN the player's character is there") then S.abort = true return end
            local world = w:GetWorld()
            local p = loc(w)
            S.home = p
            local list = { { name = "Shotgun", X = p.X + 220, Y = p.Y - 60, Z = p.Z - 70 }, { name = "Buckshot", X = p.X + 220, Y = p.Y + 60, Z = p.Z - 70 } }
            local ms, why = spawnMarkers(world, list)
            if not check(ms ~= nil, "ITA-MARKERS two BP_Marker_Item spawned with ItemName (%s)", tostring(why or "ok")) then S.abort = true return end
            local n0 = #S.lines
            local okN, nOk, nFail = pcall(function() return setup().runItems(world) end)
            check(okN and nFail == 0, "ITA-RUN core's items section ran on the markers: %s OK, %s FAIL (%s)", tostring(nOk), tostring(nFail), okN and "" or tostring(nOk))
            for i = n0 + 1, #S.lines do say("ITA-LINE %s", S.lines[i]) end
            local sp = setup().state().spawned or {}
            S.A = {}
            for _, m in ipairs(ms) do S.A[m.name] = sp[m.path] end
        end)
        step("itemsA: settle", function()
            pcall(function() FindFirstOf("PlayerController"):SetControlRotation({ Pitch = -30, Yaw = 0, Roll = 0 }) end)
            return pause(3), 6, "items settle"
        end)
        shot("items-a-spawned")
        step("itemsA: spawn check", function()
            if S.abort then return end
            local sg, bs = find(S.A.Shotgun), find(S.A.Buckshot)
            check(sg ~= nil, "ITA-SPAWN Shotgun spawned (%s)", tostring(S.A.Shotgun))
            check(bs ~= nil, "ITA-SPAWN Buckshot spawned (%s)", tostring(S.A.Buckshot))
            local cn = sg and try(function() return sg:GetClass():GetFullName() end) or "?"
            check(cn:find("Item_Shotgun_C", 1, true) ~= nil, "ITA-CLASS the shotgun is an Item_Shotgun_C (%s)", cn)
            local ammo = sg and num(try(function() return sg.Ammo end))
            check(ammo == 6, "ITA-AMMO the shotgun's Ammo is 6 (%s)", f2(ammo))
            S.shotgunPath = S.A.Shotgun
        end)
        step("itemsA: pick up the shotgun", function()
            if S.abort then return end
            local w, it = pawn(), find(S.A.Shotgun)
            if not (w and it) then check(false, "ITA-PICK shotgun or pawn missing") S.abort = true return end
            S.inv0, S.bs0 = invCount(w), try(function() return w.Buckshot end)
            local at = loc(it)
            teleport(w, { X = at.X - 110, Y = at.Y, Z = at.Z + 90 }, 0)
            local r = try(function() w:PickUpItem(it) return "ok" end)
            say("ITA-INTERACT shotgun route=PickUpItem call=%s", tostring(r))
            return function()
                local i2, inv = find(S.A.Shotgun), invCount(w)
                return (i2 and try(function() return i2.PickedUp end) == true) or (type(inv) == "number" and type(S.inv0) == "number" and inv > S.inv0)
            end, 20, "shotgun picked up"
        end)
        step("itemsA: pickup check", function()
            if S.abort then return end
            local w, it = pawn(), find(S.A.Shotgun)
            local inv = invCount(w)
            check((it and try(function() return it.PickedUp end) == true) or (type(inv) == "number" and type(S.inv0) == "number" and inv > S.inv0),
                "ITA-PICK the shotgun was picked up (inventory %s -> %s, PickedUp=%s)", tostring(S.inv0), tostring(inv), tostring(it and try(function() return it.PickedUp end)))
        end)
        step("itemsA: pick up the buckshot", function()
            if S.abort then return end
            local w, it = pawn(), find(S.A.Buckshot)
            if not (w and it) then check(false, "ITA-PICKB buckshot or pawn missing") return end
            S.bsPath = S.A.Buckshot
            S.res0 = (ammoDisplay(w, find(S.shotgunPath)) or {}).reserve
            local at = loc(it)
            teleport(w, { X = at.X - 110, Y = at.Y, Z = at.Z + 90 }, 0)
            local r = try(function() w:PickUpItem(it) return "ok" end)
            say("ITA-INTERACT buckshot route=PickUpItem call=%s %s", tostring(r), ammoText(w, find(S.shotgunPath)))
            return pause(3), 6, "buckshot pickup settle"
        end)
        step("itemsA: buckshot check", function()
            if S.abort then return end
            local w = pawn()
            local d = ammoDisplay(w, find(S.shotgunPath))
            local bsNow = try(function() return w.Buckshot end)
            local gone = find(S.bsPath) == nil or try(function() return find(S.bsPath).PickedUp end) == true
            say("ITA-STATE after buckshot: %s display.raw=%s", ammoText(w, find(S.shotgunPath)), d and d.raw or "?")
            check(gone or (type(bsNow) == "number" and type(S.bs0) == "number" and bsNow > S.bs0) or (d and d.reserve and S.res0 and d.reserve > S.res0),
                "ITA-PICKB the buckshot was picked up (item gone=%s, Buckshot %s -> %s, reserve %s -> %s)", tostring(gone), tostring(S.bs0), tostring(bsNow), tostring(S.res0), tostring(d and d.reserve))
        end)
        step("itemsA: equip the shotgun", function()
            if S.abort then return end
            local w = pawn()
            local slot
            pcall(function() w.ItemsInInv:ForEach(function(i, el) local a = el:get() if alive(a) and (full(a) or ""):find("Item_Shotgun_C", 1, true) then slot = slot or (i - 1) end end) end)
            S.slot = slot
            say("ITA-INTERACT equip slot=%s CurrentSlotIndex=%s", tostring(slot), tostring(try(function() return w.CurrentSlotIndex end)))
            if slot then pcall(function() w:InventoryScrollFromSlot(slot) end) end
            return pause(2), 5, "equip settle"
        end)
        step("itemsA: equip check", function()
            if S.abort then return end
            local w = pawn()
            local wa = try(function() return w.WeaponAmmo end)
            local eq = alive(wa) and try(function() return wa:GetEquippedItem() end)
            local held = try(function() return w.HeldItem end)
            local eqName = (alive(eq) and full(eq)) or (alive(held) and full(held)) or "?"
            local sh = try(function() return w.Shotgun end)
            say("ITA-STATE equip: slot=%s Shotgun=%s equipped=%s held=%s", tostring(S.slot), tostring(sh), eqName, (alive(held) and full(held)) or "?")
            S.equipped = (sh == true) or eqName:find("Item_Shotgun_C", 1, true) ~= nil
            check(S.equipped, "ITA-EQUIP the shotgun is the equipped item (Shotgun=%s, equipped %s)", tostring(sh), eqName)
        end)
        -- fire: a real LMB click at the screen centre, then the game's own function when the ammo is unchanged
        step("itemsA: fire", function()
            if S.abort then return end
            local w, it = pawn(), find(S.shotgunPath)
            S.beforeFire = (ammoDisplay(w, it) or {}).loaded
            S.beforeAmmo = num(try(function() return it.Ammo end))
            say("ITA-STATE before fire: %s", ammoText(w, it))
            return X.request("click 640 360"), 30, "LMB click"
        end)
        step("itemsA: fire settle", function() return pause(2.5), 5, "shot settle" end)
        step("itemsA: fire fallback", function()
            if S.abort then return end
            local w, it = pawn(), find(S.shotgunPath)
            local loaded = (ammoDisplay(w, it) or {}).loaded
            local ia = num(try(function() return it.Ammo end))
            S.fireVia = "real click"
            if loaded == S.beforeFire and ia == S.beforeAmmo then
                S.fireVia = "NewGunShoot(4) (the character's own function; the click changed nothing)"
                pcall(function() w:NewGunShoot(4) end)
                return pause(2.5), 5, "fallback shot settle"
            end
        end)
        step("itemsA: fire check", function()
            if S.abort then return end
            local w, it = pawn(), find(S.shotgunPath)
            local loaded = (ammoDisplay(w, it) or {}).loaded
            local ia = num(try(function() return it.Ammo end))
            say("ITA-STATE after fire (%s): %s", S.fireVia, ammoText(w, it))
            S.afterFire, S.afterFireAmmo = loaded, ia
            check((loaded and S.beforeFire and loaded < S.beforeFire) or (ia and S.beforeAmmo and ia < S.beforeAmmo),
                "ITA-FIRE the shotgun fired through %s: loaded %s -> %s, Ammo %s -> %s", S.fireVia, tostring(S.beforeFire), tostring(loaded), f2(S.beforeAmmo), f2(ia))
        end)
        step("itemsA: reload", function()
            if S.abort then return end
            local w, it = pawn(), find(S.shotgunPath)
            S.beforeReload, S.beforeReloadAmmo = (ammoDisplay(w, it) or {}).loaded, num(try(function() return it.Ammo end))
            S.reserveBefore = (ammoDisplay(w, it) or {}).reserve
            S.bsBefore = try(function() return w.Buckshot end)
            say("ITA-STATE before reload: %s", ammoText(w, it))
            return X.request("key R"), 30, "R tap (a hold unloads)"
        end)
        step("itemsA: reload settle", function() return pause(8), 12, "reload settle" end)
        step("itemsA: reload fallback", function()
            if S.abort then return end
            local w, it = pawn(), find(S.shotgunPath)
            local loaded = (ammoDisplay(w, it) or {}).loaded
            local ia = num(try(function() return it.Ammo end))
            S.reloadVia = "real R key"
            if loaded == S.beforeReload and ia == S.beforeReloadAmmo then
                S.reloadVia = "WeaponAmmo:BeginReloadPress/EndReloadPress (the component's own functions; the key changed nothing)"
                local wa = try(function() return w.WeaponAmmo end)
                pcall(function() wa:BeginReloadPress() end)
                return pause(1.5), 4, "reload begin"
            end
        end)
        step("itemsA: reload end", function()
            if S.abort or S.reloadVia == "real R key" then return end
            local w = pawn()
            local wa = try(function() return w.WeaponAmmo end)
            pcall(function() wa:EndReloadPress() end)
            return pause(8), 12, "reload settle"
        end)
        step("itemsA: reload check", function()
            if S.abort then return end
            local w, it = pawn(), find(S.shotgunPath)
            local loaded = (ammoDisplay(w, it) or {}).loaded
            local res = (ammoDisplay(w, it) or {}).reserve
            local ia = num(try(function() return it.Ammo end))
            say("ITA-STATE after reload (%s): %s", S.reloadVia, ammoText(w, it))
            local bsNow = try(function() return w.Buckshot end)
            check((ia and S.beforeReloadAmmo and ia > S.beforeReloadAmmo) and (type(bsNow) == "number" and type(S.bsBefore) == "number" and bsNow < S.bsBefore),
                "ITA-RELOAD the shotgun reloaded with the picked-up buckshot through %s: loaded %s -> %s, Ammo %s -> %s, reserve %s -> %s, Buckshot %s -> %s",
                S.reloadVia, tostring(S.beforeReload), tostring(loaded), f2(S.beforeReloadAmmo), f2(ia), tostring(S.reserveBefore), tostring(res), tostring(S.bsBefore), tostring(try(function() return w.Buckshot end)))
        end)
        shot("items-a-after")

        -- ------------------------------------------------------------ B: every catalogued item
        -- Three rounds on the same spots, so the shots compare like with like: (1) every item from a BP_Marker_Item (core's
        -- items section), shot; (2) the same classes straight from SpawnActor (the stock reference), shot, heights compared;
        -- (3) the markers again, each item picked up. Each round clears the one before.
        local function destroyPaths(paths)
            local n = 0
            for _, pth in pairs(paths) do
                local a = find(pth)
                if a and pcall(function() a:K2_DestroyActor() end) then n = n + 1 end
            end
            return n
        end
        local function destroyMarkers()
            local n = 0
            for _, a in ipairs(try(function() return FindAllOf("BP_Marker_Item_C") end) or {}) do
                if alive(a) and pcall(function() a:K2_DestroyActor() end) then n = n + 1 end
            end
            return n
        end
        local function spots()
            local pts, list = {}, {}
            for i, n in ipairs(S.names) do
                local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
                local pt = { X = S.home.X + 450 + row * 200, Y = S.home.Y - 450 + col * 300, Z = S.home.Z - 26 }
                pts[n] = pt
                list[#list + 1] = { name = n, X = pt.X, Y = pt.Y, Z = pt.Z }
            end
            return pts, list
        end
        local function markerRound(label)
            step("itemsB: markers " .. label, function()
                local w = pawn()
                if not w then check(false, "ITB-PAWN the character is there") S.abortB = true return end
                local world = w:GetWorld()
                local _, list = spots()
                local ms, why = spawnMarkers(world, list)
                if not check(ms ~= nil, "ITB-MARKERS %s: %d BP_Marker_Item spawned with ItemName (%s)", label, #S.names, tostring(why or "ok")) then S.abortB = true return end
                local n0 = #S.lines
                local okN, nOk, nFail = pcall(function() return setup().runItems(world) end)
                check(okN and nOk == #S.names and nFail == 0, "ITB-RUN %s: core's items section: %s OK of %d, %s FAIL (%s)", label, tostring(nOk), #S.names, tostring(nFail), okN and "" or tostring(nOk))
                for i = n0 + 1, #S.lines do say("ITB-LINE %s", S.lines[i]) end
                local sp = setup().state().spawned or {}
                S.B = {}
                for _, m in ipairs(ms) do S.B[m.name] = sp[m.path] end
            end)
            step("itemsB: markers " .. label .. " settle", function() return pause(6), 10, "items settle" end)
        end
        step("itemsB: prepare", function()
            local w = pawn()
            if not w then check(false, "ITB-PAWN the character is there") S.abortB = true return end
            pcall(function() w.InventoryCapcity = 64 end) -- test copy only: every pickup needs a slot
            local names = {}
            for n in pairs(catalogue().items) do names[#names + 1] = n end
            table.sort(names)
            S.names = names
            local gone = destroyMarkers()
            say("ITB-STATE round 0: %d round-A markers removed, %d names", gone, #names)
            -- A plain flat platform 4000 uu above the character (the island's snow is uneven, and a grid on it pushed items
            -- out of place): a 4000 x 4000 x 40 uu cube with collision, the character stands on it for all of B.
            local cl = loc(w)
            local world = w:GetWorld()
            local smc = try(function() return StaticFindObject("/Script/Engine.StaticMeshActor") end)
            local cube = try(function() return StaticFindObject("/Engine/BasicShapes/Cube.Cube") end)
            local at = { X = cl.X, Y = cl.Y, Z = cl.Z + 4000 }
            local ok, plat = pcall(function() return world:SpawnActor(smc, at, { Pitch = 0, Yaw = 0, Roll = 0 }) end)
            if ok and alive(plat) and alive(cube) then
                local comp = try(function() return plat.StaticMeshComponent end)
                pcall(function() comp:SetMobility(2) end)
                pcall(function() comp:SetStaticMesh(cube) end)
                pcall(function() plat:SetActorScale3D({ X = 40, Y = 40, Z = 0.4 }) end)
                pcall(function() comp:SetCollisionEnabled(3) end)
                pcall(function() comp:SetCollisionProfileName(FName("BlockAll")) end)
                S.platform = full(plat)
                say("ITB-STATE platform %s at Z %.0f (mesh %s)", tostring(S.platform), at.Z, tostring(try(function() return comp.StaticMesh ~= nil end)))
                pcall(function() w:K2_TeleportTo({ X = at.X, Y = at.Y, Z = at.Z + 20 + 100 }, { Pitch = 0, Yaw = 0, Roll = 0 }) end)
                S.home = { X = at.X, Y = at.Y, Z = at.Z + 20 + 96 }
            else
                say("ITB-STATE platform not made (%s); the island's snow is used", tostring(plat):match("^[^\n]*"))
                S.home = { X = cl.X, Y = cl.Y, Z = cl.Z }
            end
            return pause(3), 6, "platform settle"
        end)
        markerRound("round 1")
        step("itemsB: round 1 check", function()
            if S.abortB then return end
            local missing = {}
            S.zMarker = {}
            for _, n in ipairs(S.names) do
                local a = find(S.B[n])
                if not a then missing[#missing + 1] = n else S.zMarker[n] = (loc(a) or {}).Z end
            end
            check(#missing == 0, "ITB-SPAWN every catalogued item spawned from its marker (%d of %d; missing %s)", #S.names - #missing, #S.names, table.concat(missing, ","))
        end)
        step("itemsB: clear round 1", function()
            if S.abortB then return end
            say("ITB-STATE round 1 cleared: %d items, %d markers", destroyPaths(S.B), destroyMarkers())
            return pause(1), 3, "clear"
        end)
        step("itemsB: direct spawns", function()
            if S.abortB then return end
            local w = pawn()
            local world = w:GetWorld()
            local helpers = StaticFindObject(HELPERS)
            local pts = spots()
            S.direct = {}
            for _, n in ipairs(S.names) do
                local e = catalogue().items[n]
                local pkg, cls = tostring(e.path):match("^(/Game/[%w_/]+)%.([%w_]+)$")
                local okC, c = pcall(function() return helpers:GetAsset({ PackageName = FName(pkg), AssetName = FName(cls) }) end)
                local pt = pts[n]
                if okC and alive(c) then
                    local okS, a = pcall(function() return world:SpawnActor(c, { X = pt.X, Y = pt.Y, Z = pt.Z }, { Pitch = 0, Yaw = 0, Roll = 0 }) end)
                    if okS and alive(a) then S.direct[n] = full(a) end
                end
            end
            local nd = 0 for _ in pairs(S.direct) do nd = nd + 1 end
            check(nd == #S.names, "ITB-DIRECT the stock-style reference spawned (%d of %d)", nd, #S.names)
        end)
        step("itemsB: direct settle", function() return pause(6), 10, "settle" end)
        step("itemsB: round 2 check", function()
            if S.abortB then return end
            local diffs = {}
            for _, n in ipairs(S.names) do
                local d = find(S.direct[n])
                local zd = d and (loc(d) or {}).Z
                local zm = S.zMarker and S.zMarker[n]
                if zd and zm and math.abs(zd - zm) > 25 then diffs[#diffs + 1] = string.format("%s marker Z %.1f direct Z %.1f", n, zm, zd) end
                if zd and zm then say("ITB-REST %s marker Z %.1f direct Z %.1f", n, zm, zd) end
            end
            check(#diffs == 0, "ITB-REST every marker-spawned item rests within 25 uu of its direct-spawn twin's height (differences: %s)", #diffs == 0 and "none" or table.concat(diffs, "; "))
        end)
        step("itemsB: clear round 2", function()
            if S.abortB then return end
            say("ITB-STATE round 2 cleared: %d items", destroyPaths(S.direct))
            return pause(1), 3, "clear"
        end)
        markerRound("round 3")
        -- pickups, one step pair per item so each reads its own result
        for i = 1, COUNT do
            step("itemsB: pick " .. i, function()
                local n = S.names[i]
                if not n or S.abortB then return end
                local w, it = pawn(), find(S.B[n])
                if not (w and it) then check(false, "ITB-PICK %s: the item or the character is gone before the pickup", n) return end
                S.pk = { name = n, inv = invCount(w), bs = try(function() return w.Buckshot end), path = S.B[n] }
                local at = loc(it)
                teleport(w, { X = at.X - 100, Y = at.Y, Z = at.Z + 95 }, 0)
                try(function() w:PickUpItem(it) return "ok" end)
                return pause(1.2), 4, "pickup " .. n
            end)
            step("itemsB: pick " .. i .. " check", function()
                local pk = S.pk
                if not pk or S.abortB or pk.name ~= S.names[i] then return end
                local w = pawn()
                local it = find(pk.path)
                local inv = w and invCount(w)
                local e = catalogue().items[pk.name]
                local how
                if it and try(function() return it.PickedUp end) == true then how = "PickedUp"
                elseif type(inv) == "number" and type(pk.inv) == "number" and inv > pk.inv then how = "inventory " .. pk.inv .. "->" .. inv
                elseif not it and e.pickupOnly then how = "ammo item consumed"
                elseif not it then how = "item gone" end
                check(how ~= nil, "ITB-PICK %s picked up (%s)", pk.name, how or ("not picked: inventory " .. tostring(pk.inv) .. "->" .. tostring(inv)))
            end)
        end
        -- Photos: one frame per item, the marker-spawned item on the left and the same class spawned directly with SpawnActor
        -- (the stock reference) on the right, 140 uu in front of the character, close and looking down, lit by a point light
        -- spawned above them (the match is at night). The shot labels are it-<Name>.
        step("itemsP: stage", function()
            local w = pawn()
            if not w then check(false, "ITB-PHOTO the character is there") S.abortP = true return end
            pcall(function() w.CharacterMovement:SetMovementMode(1, 0) end)
            pcall(function() w:K2_TeleportTo({ X = S.home.X, Y = S.home.Y, Z = S.home.Z + 5 }, { Pitch = 0, Yaw = 0, Roll = 0 }) end)
            destroyMarkers()
            local world = w:GetWorld()
            -- a fixed exposure: the eye adaptation washed the later frames out to white
            for _, cmd in ipairs({ "r.EyeAdaptationQuality 0", "ShowFlag.EyeAdaptation 0" }) do
                pcall(function() StaticFindObject("/Script/Engine.Default__KismetSystemLibrary"):ExecuteConsoleCommand(world, cmd, FindFirstOf("PlayerController")) end)
            end
            local cls = try(function() return StaticFindObject("/Script/Engine.PointLight") end)
            local ok, l = pcall(function() return world:SpawnActor(cls, { X = S.home.X + 100, Y = S.home.Y, Z = S.home.Z + 120 }, { Pitch = 0, Yaw = 0, Roll = 0 }) end)
            if ok and alive(l) then
                local c = try(function() return l.PointLightComponent end)
                pcall(function() c:SetMobility(2) end)
                pcall(function() c:SetIntensity(20000) end)
                pcall(function() c:SetAttenuationRadius(900) end)
                S.light = full(l)
                say("ITB-STATE photo light %s intensity=%s radius=%s", tostring(S.light), tostring(try(function() return c.Intensity end)), tostring(try(function() return c.AttenuationRadius end)))
            else
                say("ITB-STATE photo light not spawned: %s", tostring(l):match("^[^\n]*"))
            end
            return pause(2), 4, "stage"
        end)
        for i = 1, COUNT do
            step("itemsP: " .. i .. " spawn", function()
                local n = S.names[i]
                if not n or S.abortP then return end
                local w = pawn()
                if not w then check(false, "ITB-PHOTO %s: the character is gone", n) S.abortP = true return end
                pcall(function() FindFirstOf("PlayerController"):SetControlRotation({ Pitch = -50, Yaw = 0, Roll = 0 }) end)
                local world = w:GetWorld()
                local gz = S.home.Z - 26
                local ms, why = spawnMarkers(world, { { name = n, X = S.home.X + 100, Y = S.home.Y - 110, Z = gz } })
                if not ms then check(false, "ITB-PHOTO %s: %s", n, tostring(why)) return end
                local okN, nOk, nFail = pcall(function() return setup().runItems(world) end)
                local sp = setup().state().spawned or {}
                S.pm = sp[ms[1].path]
                local e = catalogue().items[n]
                local pkg, cls = tostring(e.path):match("^(/Game/[%w_/]+)%.([%w_]+)$")
                local okC, c = pcall(function() return StaticFindObject(HELPERS):GetAsset({ PackageName = FName(pkg), AssetName = FName(cls) }) end)
                S.pd = nil
                if okC and alive(c) then
                    local okS, a = pcall(function() return world:SpawnActor(c, { X = S.home.X + 100, Y = S.home.Y - 20, Z = gz }, { Pitch = 0, Yaw = 0, Roll = 0 }) end)
                    if okS and alive(a) then S.pd = full(a) end
                end
                S.pn = n
                S.pok = okN and nFail == 0 and S.pm ~= nil and S.pd ~= nil
                say("ITB-STATE photo %s: marker item %s, direct item %s (items section %s OK %s FAIL)", n, tostring(S.pm), tostring(S.pd), tostring(nOk), tostring(nFail))
                return pause(2.5), 5, "settle " .. n
            end)
            step("itemsP: " .. i .. " shot", function()
                if not S.pn or S.abortP then return end
                return X.request("shot it-" .. S.pn), 40, "screenshot " .. S.pn
            end)
            step("itemsP: " .. i .. " check", function()
                if not S.pn or S.abortP then return end
                local a, d = find(S.pm), find(S.pd)
                local la, ld = a and loc(a), d and loc(d)
                check(S.pok and a ~= nil and d ~= nil and la.Z and ld.Z and math.abs(la.Z - ld.Z) < 25,
                    "ITB-PHOTO %s framed: marker item left (Z %s) and direct item right (Z %s), shot it-%s", S.pn, la and f2(la.Z) or "?", ld and f2(ld.Z) or "?", S.pn)
                destroyPaths({ S.pm or "", S.pd or "" })
                destroyMarkers()
            end)
        end
        step("itemsP: clear light", function()
            if S.light then destroyPaths({ S.light }) end
        end)
        step("itemsP: clear platform", function()
            local w = pawn()
            if w and S.platform and S.home then pcall(function() w:K2_TeleportTo({ X = S.home.X, Y = S.home.Y, Z = S.home.Z - 4000 + 200 }, { Pitch = 0, Yaw = 0, Roll = 0 }) end) end
            if S.platform then destroyPaths({ S.platform }) end
        end)
        -- ------------------------------------------------------------ C: story 69, the EnemyWaypoint cap and its cost
        -- BP_Marker_EnemyWaypoint actors spawned at run time (520: Bunker; 8192: the cap), then core's waypoints section run
        -- on them as the map load does it; the wiring time (os.clock) and the OK/FAIL counts are logged as WPCOST lines.
        local WP = { "/Game/Mods/" .. CORE .. "/Map/BP_Marker_EnemyWaypoint", "BP_Marker_EnemyWaypoint_C" }
        local function clearWp()
            local n = 0
            for _, a in ipairs(try(function() return FindAllOf(WP[2]) end) or {}) do if pcall(function() a:K2_DestroyActor() end) then n = n + 1 end end
            for _, path in pairs(setup().state().spawned or {}) do
                local o = find(path)
                if o and tostring(path):find("EnemyWaypointActor_C", 1, true) then pcall(function() o:K2_DestroyActor() end) end
            end
            return n
        end
        for _, n in ipairs({ 520, 8192, 8193 }) do
            step("itemsC: " .. n .. " waypoints", function()
                clearWp() -- whatever an earlier failed step left
                local w = pawn()
                if not check(w ~= nil, "WPC-PAWN %d: the player's character is there", n) then return end
                local world, p = w:GetWorld(), loc(w)
                local h = StaticFindObject(HELPERS)
                local okC, cls = pcall(function() return h:GetAsset({ PackageName = FName(WP[1]), AssetName = FName(WP[2]) }) end)
                if not check(okC and alive(cls), "WPC-CLASS %d: BP_Marker_EnemyWaypoint loaded", n) then return end
                local t0, made = os.clock(), 0
                for i = 1, n do
                    local ok, a = pcall(function() return world:SpawnActor(cls, { X = p.X + (i % 90) * 40, Y = p.Y + 600 + math.floor(i / 90) * 40, Z = p.Z + 2000 }, { Pitch = 0, Yaw = 0, Roll = 0 }) end)
                    if ok and alive(a) then made = made + 1 end
                end
                local tSpawn = os.clock() - t0
                local n0 = #S.lines
                local t1 = os.clock()
                local okN, nOk, nFail = pcall(function() return setup().runSection(world, "waypoints") end)
                local tWire = os.clock() - t1
                local capLine = 0
                for i = n0 + 1, #S.lines do if S.lines[i]:find("^OK WIRE %d+ EnemyWaypointActor_C") then say("WPC-LINE %s", S.lines[i]) end if S.lines[i]:find("^FAIL WIRE %d+ EnemyWaypoint markers in the level, cap 8192;") then capLine = capLine + 1 end end
                say("WPCOST markers=%d made=%d spawn_s=%.3f wire_s=%.3f ok=%s fail=%s", n, made, tSpawn, tWire, tostring(nOk), tostring(nFail))
                local over = n > 8192 -- one cap FAIL line, 8192 wired
                check(okN and made == n and nFail == (over and 1 or 0) and capLine == (over and 1 or 0) and nOk ~= nil, "WPC-WIRE %d markers: wired in %.2f s (markers spawned in %.2f s), %s FAIL", n, tWire, tSpawn, tostring(nFail))
                say("WPC-CLEARED %d markers", clearWp())
            end)
            step("itemsC: " .. n .. " settle", function() return pause(3), 6, "waypoints settle" end)
        end
        step("itemsB: summary", function()
            check(S.abort ~= true, "ITEMSDONE the scenario ran to its end")
        end)
    end

    return IT
end
