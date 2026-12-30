-- Unit tests for the map service's host setup (lua/pkg/map/setup.lua, map service stories 5, 6 and 8), outside the game: UE4SS
-- globals, the level's markers, PlayerStarts and the spawned game classes are fake Lua tables. Checks the marker value
-- checks, the Corrective count, the host gate, the deferral to the map load and the per-object lines; the in-game proof
-- is mods/map-spike's demo-solo. Run from the repo root with any standalone Lua 5.3 or 5.4:
--   lua test/unit/map_setup_test.lua   (on this workspace's machine: MiKTeX's texlua.exe)
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."

package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.5.0" } end
table.insert(package.searchers, 2, function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local f = io.open(path, "r")
    if not f then return "\n\tno file " .. path end
    f:close()
    return assert(loadfile(path)), path
end)

-- ---------------------------------------------------------------- tiny harness
local pass, failN = 0, 0
local function ok(cond, what, extra)
    if cond then pass = pass + 1 else failN = failN + 1 print("FAIL " .. what .. (extra ~= nil and (" (" .. tostring(extra) .. ")") or "")) end
end

-- ---------------------------------------------------------------- fake engine
local objects = {}   -- path -> object
local nextAddr = 0x1000
local CLASS = {}     -- full class path -> class object
local function arr(list)
    local a = {}
    for i, v in ipairs(list or {}) do a[i] = v end
    function a:GetArrayNum() local n = 0 for _ in ipairs(self) do n = n + 1 end return n end
    return a
end
local function newObj(path, classPath, fields)
    nextAddr = nextAddr + 0x100
    local o = fields or {}
    local raw = {}
    for k, v in pairs(o) do raw[k] = v end
    local addr = nextAddr
    local meta = {
        __alive = true, __path = path, __class = classPath,
        GetFullName = function() return (classPath:match("([^%.]+)$") or "Object") .. " " .. path end,
        GetFName = function() local n = path:match("([^%.:]+)$") return { ToString = function() return n end } end,
        GetAddress = function() return addr end,
        GetClass = function() return CLASS[classPath] or { GetFullName = function() return "Class " .. classPath end, GetFName = function() return { ToString = function() return classPath:match("([^%.]+)$") end } end } end,
    }
    local t = setmetatable({}, {
        __index = function(_, k) if meta[k] ~= nil then return meta[k] end return raw[k] end,
        -- an object array property assigned from a Lua list reads back with GetArrayNum
        __newindex = function(_, k, v)
            if type(v) == "table" and getmetatable(v) == nil and (v[1] ~= nil or next(v) == nil) then raw[k] = arr(v)
            else raw[k] = v end
        end,
    })
    t.__meta = meta
    objects[path] = t
    return t
end
local function isAlive(o) return type(o) == "table" and o.__meta ~= nil and o.__meta.__alive == true end
local function kill(o) o.__meta.__alive = false objects[o.__meta.__path] = nil end

local INVALID = {}
function StaticFindObject(path) return objects[path] or INVALID end
function FName(s) return s end
function FText(s) return { ToString = function() return s end } end
local hooks = {}
function RegisterHook(path, fn, post) hooks[#hooks + 1] = { path = path, fn = fn, post = post } return #hooks end
local initHooks = {}
function RegisterInitGameStatePostHook(fn) initHooks[#initHooks + 1] = fn end
-- core's weak handles (lua/pkg/ref.lua wants userdata; here the handle is the object's path and deref gives the
-- object while it lives)
local refs, frees = 0, 0
local refFail -- core story 54: an error ref throws (a handle that can't be made)
package.preload["nucleus.ref"] = function()
    return {
        ref = function(o) if refFail then error(refFail, 0) end refs = refs + 1 return o.__meta.__path end,
        deref = function(h) local o = objects[h] return (o and o.__meta.__alive) and o or nil end,
        free = function() frees = frees + 1 end,
    }
end

-- classes of the game, loadable with GetAsset (unless "dropped"); FindAllOf by short class name
local SHORT = {}
local function defClass(pkg, name)
    local full = pkg .. "." .. name
    local c = newObj(full, "/Script/CoreUObject.Class")
    c.__meta.GetFullName = function() return "BlueprintGeneratedClass " .. full end
    c.__meta.GetFName = function() return { ToString = function() return name end } end
    CLASS[full] = c
    SHORT[name] = full
    return c
end
local GAMECLASSES = {
    { "/Game/Gameplay/Lobby/GameStartService", "GameStartService_C" },
    { "/Game/Gameplay/ClassifiedMaterials/ObjectiveManager", "ObjectiveManager_C" },
    { "/Game/Gameplay/ClassifiedMaterials/BP_CM_V4", "BP_CM_V4_C" },
    { "/Game/Gameplay/ClassifiedMaterials/BP_Radio", "BP_Radio_C" },
    { "/Game/Gameplay/Generators/BP_GeneratorGameplayNew", "BP_GeneratorGameplayNew_C" },
    { "/Game/Models/lever/Lever_Actor", "Lever_Actor_C" },
    { "/Game/Gameplay/AISpawner", "AISpawner_C" },
    { "/Game/AI/EnemyWaypointSystem/EnemyWaypointActor", "EnemyWaypointActor_C" },
    { "/Game/UltraDynamicSky/Blueprints/Ultra_Dynamic_Sky", "Ultra_Dynamic_Sky_C" },
    { "/Game/UltraDynamicSky/Blueprints/Ultra_Dynamic_Weather", "Ultra_Dynamic_Weather_C" },
    { "/Game/Models/lever/Lever_Classified", "Lever_Classified_C" },
    { "/Game/BUILDINGS/VOL11_ModularOffice/Meshes/DoorOffice", "DoorOffice_C" },
    { "/Game/Blueprints/Helicopter_BP_Showcase_Landing", "Helicopter_BP_Showcase_Landing_C" },
    { "/Game/Gameplay/FrostbiteSystem/BP_Inside", "BP_Inside_C" },
    { "/Game/Snowmobile/Blueprints/BP_Snowmobile", "BP_Snowmobile_C" },
    { "/Game/Snowmobile/Blueprints/BP_Snowcat", "BP_Snowcat_C" },
    { "/Game/Gameplay/gassation/GasPump_Interactable", "GasPump_Interactable_C" },
    { "/Game/Gameplay/bp_keypad", "bp_keypad_C" },
}
local unloadable = {}  -- class name -> true: GetAsset fails
local getAssets = 0
newObj("/Script/AssetRegistry.Default__AssetRegistryHelpers", "/Script/AssetRegistry.AssetRegistryHelpers", {
    GetAsset = function(_, a)
        getAssets = getAssets + 1
        if unloadable[a.AssetName] then return INVALID end
        local full = a.PackageName .. "." .. a.AssetName
        if not isAlive(objects[full]) then defClass(a.PackageName, a.AssetName) end
        return objects[full]
    end,
})
local function dropClass(name) local full = SHORT[name] if full and objects[full] then kill(objects[full]) end end

-- the two hooked functions exist (the Start marker's class is loaded with the level, the game state's with the game)
newObj("/Game/Mods/Nucleus/Map/BP_Marker_Start.BP_Marker_Start_C:ReceiveBeginPlay", "/Script/CoreUObject.Function")
newObj("/Game/FirstPerson/Blueprints/BP_FirstPersonGameState.BP_FirstPersonGameState_C:ReceiveBeginPlay", "/Script/CoreUObject.Function")
for _, k in ipairs({ "Start", "Item", "Intel", "Computer", "Generator", "Lever", "EnemySpawner", "EnemyWaypoint", "Landing", "Map", "Location", "Sky",
    "ClassifiedLever", "Door", "ShowcaseHelicopter", "Inside", "Snowmobile", "Snowcat", "FuelPump", "Scanner", "Weather" }) do
    defClass("/Game/Mods/Nucleus/Map/BP_Marker_" .. k, "BP_Marker_" .. k .. "_C")
end
defClass("/Script/Engine.PlayerStart", "PlayerStart")
CLASS["/Script/Engine.PlayerStart"] = nil
SHORT.PlayerStart = "/Script/Engine.PlayerStart"

function FindAllOf(short)
    local out = {}
    for _, o in pairs(objects) do
        if isAlive(o) and o.__meta.__class == SHORT[short] then out[#out + 1] = o end
    end
    if #out == 0 then return nil end
    return out
end

-- the world: IsServer/IsStandalone through the KSL CDO; SpawnActor makes an actor of the class at the transform
local NET = { server = true, standalone = false }
local spawnedCount = 0
local spawnOffset = nil -- { X } to test a failing position check
-- core story 51: the nth SpawnActor of a class refused ({ class = <short name>, nth = <n> }), to test a group whose levers
-- don't all spawn
local spawnRefuse = nil
-- the sky's fakes (story 8): Time of Day writes (or a throwing write, or a readback that differs), Update Replicated Time
-- and the game's own grounding (Ground UDS Actor moves a fresh sky to a trace hit + 90 Z: groundDz, and groundDx for a
-- sky that ends off its marker in X)
local WEATHER = { restarts = 0, links = 0, noLink = false, noMaps = false } -- story 27
local SKY = { calls = 0, throwWrite = false, readOffset = 0, failSpawn = false, groundDz = 0, groundDx = 0 }
-- core story 52: the Inside boxes' writes in order, SetReplicates calls on them, a SetBoxExtent that throws
local INSIDE = { events = {}, setReplicates = 0, throwExtent = false }
-- core story 54: the vehicles' fakes. BeginPlay's random fuel roll runs inside SpawnActor (roll: snowmobile 37.5, snowcat
-- 63.25); the setters (SetFuelLevelMulti, SetFuel) are absent with noSetter, throw with throwSetter, and leave Fuel off
-- by readOffset; calls counts every setter call (keeper ones included); setReplicates counts SetReplicates on any of
-- the four classes.
local VEH = { roll = { BP_Snowmobile_C = 37.5, BP_Snowcat_C = 63.25 }, noSetter = false, throwSetter = false, readOffset = 0, calls = {}, setReplicates = 0 }
-- map service story 21: the hand scanner's fakes. ToggleEquipment(false) locks the door the scanner names (the game's own
-- code, when the door isn't open); noLock leaves it unlocked, throwToggle makes the call throw, noReplicate spawns it
-- not replicating (SetReplicates then turns it on), calls lists every ToggleEquipment argument in order
-- story 75: the items' fakes. The game's ItemSpawner sets Ammo or Fuel through the BPI functions after the spawn; a spawned
-- Shotgun starts at Ammo 2 and a gas can at Fuel 62.5 (not the catalogue's 6 and 100), so a missing call shows. noSetter
-- leaves the interface function off the class, throwSetter makes it throw, readOffset leaves the value off, calls lists
-- every call.
local ITM = { nilRead = false, noSetter = false, throwSetter = false, readOffset = 0, calls = {} }
local ITEM_FAKE = { Item_Shotgun_C = { "Ammo", "UpdateAmmoAmount", 2 }, Item_GasCanster_C = { "Fuel", "UpdateItemFuel", 62.5 },
    Item_Revolver_C = { "Ammo", "UpdateAmmoAmount", 1 } }
local SCN = { noLock = false, throwToggle = false, noReplicate = false, calls = {}, setReplicates = 0 }
-- map service story 22: the generator's own OnRep_PoweredOn? (the game's code: each listed light's components visible =
-- PoweredOn?, each listed door's Locked? = not PoweredOn?; BP_Door_Base_C has NO ToggleEquipment, the VM run proved it).
-- toggles lists every call, noLock leaves the doors alone, throwToggle makes the call throw.
local GL = { toggles = {}, noLock = false, throwToggle = false }
local function fakeOnRep(self)
    GL.toggles[#GL.toggles + 1] = "onrep"
    if GL.throwToggle then error("OnRep_PoweredOn? refused (test)", 0) end
    local on = self["PoweredOn?"] == true
    for _, prop in ipairs({ "Spotlights", "Pointlights", "RecLights", "Actors" }) do
        for _, l in ipairs(self[prop] or {}) do
            for _, c in ipairs(l.__meta.comps or {}) do c:SetVisibility(on, false) end
        end
    end
    if not GL.noLock then for _, d in ipairs(self.Doors or {}) do d["Locked?"] = not on end end
end
-- map service story 20: the door's leaf (length along the door's yaw), Inverse, no leaf component, unreadable bounds
local DOOR = { leaf = 100, inverse = false, noLeaf = false, badBounds = false }
local VEH_SETTER = { BP_Snowmobile_C = "SetFuelLevelMulti", BP_Snowcat_C = "SetFuel" }
newObj("/Script/Engine.Default__KismetSystemLibrary", "/Script/Engine.KismetSystemLibrary", {
    IsServer = function() return NET.server end,
    IsStandalone = function() return NET.standalone end,
    -- map service story 20: a component's world bounds (out tables Origin, BoxExtent, radius); a fake component's Bounds.Origin
    GetComponentBounds = function(_, comp, o)
        local b = comp and comp.Bounds and comp.Bounds.Origin
        if type(b) == "table" then o.X, o.Y, o.Z = b.X, b.Y, b.Z end
    end,
})
local WORLDS = {}
local function newWorld(path)
    local w = newObj(path, "/Script/Engine.World")
    local seq = 0
    w.SpawnActor = function(self, cls, at, r)
        local name = cls.__meta.GetFName():ToString()
        if name == "Ultra_Dynamic_Sky_C" and SKY.failSpawn then error("SpawnActor refused (test)", 0) end
        if spawnRefuse and spawnRefuse.class == name then
            spawnRefuse.seen = (spawnRefuse.seen or 0) + 1
            if spawnRefuse.seen == spawnRefuse.nth then error("SpawnActor refused (test)", 0) end
        end
        seq = seq + 1
        spawnedCount = spawnedCount + 1
        local a = newObj(path .. ":PersistentLevel." .. name .. "_" .. seq, cls.__meta.__path)
        local loc = { X = at.X + (spawnOffset or 0), Y = at.Y, Z = at.Z }
        if name == "Ultra_Dynamic_Sky_C" then loc.X, loc.Z = loc.X + SKY.groundDx, loc.Z + SKY.groundDz end
        local rr = { Pitch = r.Pitch, Yaw = r.Yaw, Roll = r.Roll }
        a.__meta.K2_GetActorLocation = function() return loc end
        a.__meta.K2_GetActorRotation = function() return rr end
        a.__meta.GetWorld = function() return self end
        a.__meta.SetReplicates = function(o, v) o.bReplicates = v end
        a.__meta.K2_DestroyActor = function(o) kill(o) end
        -- the lever, the classified lever and the showcase helicopter don't replicate as spawned (V8.2.3 class defaults)
        a.bReplicates = name ~= "Lever_Actor_C" and name ~= "Lever_Classified_C" and name ~= "Helicopter_BP_Showcase_Landing_C"
        if name == "DoorOffice_C" then
            a["Locked?"] = false
            -- map service story 20: the leaf SM_Door_1_L's pivot is the door's location, its bounds centre DOOR.leaf along the
            -- door's yaw (UE yaw turns X toward Y); DoorOpen, Inverse and HasBeenOpened as the game's door
            a.DoorOpen, a.HasBeenOpened, a.Inverse = false, false, DOOR.inverse
            local yaw = math.rad(r.Yaw)
            local leafAt = { X = loc.X, Y = loc.Y, Z = loc.Z }
            local c = { X = loc.X + DOOR.leaf * math.cos(yaw), Y = loc.Y + DOOR.leaf * math.sin(yaw), Z = loc.Z + 100 }
            if not DOOR.noLeaf then
                a.SM_Door_1_L = newObj(a.__meta.__path .. ".SM_Door_1_L", "/Script/Engine.StaticMeshComponent", {
                    K2_GetComponentLocation = function() return leafAt end, Bounds = { Origin = DOOR.badBounds and "x" or c } })
            end
        end
        if name == "BP_GeneratorGameplayNew_C" then
            a["PoweredOn?"] = false
            a["OnRep_PoweredOn?"] = fakeOnRep
        end
        -- core story 54: vehicles replicate by their class and roll their fuel at BeginPlay; the pump and the gas can
        -- keep their class default Fuel 100, and the pump has its native NN_GasPump component
        if VEH_SETTER[name] then
            a.Fuel = VEH.roll[name]
            a.Destroyed = false
            if VEH.noReplicate then a.bReplicates = false end
            a.__meta.SetReplicates = function() VEH.setReplicates = VEH.setReplicates + 1 end
            local an = a.__meta.GetFName():ToString()
            if not VEH.noSetter then
                a[VEH_SETTER[name]] = function(self, v)
                    VEH.calls[#VEH.calls + 1] = an .. " " .. VEH_SETTER[name] .. " " .. tostring(v)
                    if VEH.throwSetter then error(VEH_SETTER[name] .. " refused (test)", 0) end
                    self.Fuel = v + VEH.readOffset
                end
            end
        end
        if name == "GasPump_Interactable_C" then
            a.Fuel = VEH.pumpFuel or 100 -- BeginPlay rolls the pump's own fuel (the VM run read 33.48)
            if not VEH.noPumpComp then a.NN_GasPump = newObj(a.__meta.__path .. ".NN_GasPump", "/Script/NuclearNightmare.NNGasPumpComponent") end
            a.__meta.SetReplicates = function() VEH.setReplicates = VEH.setReplicates + 1 end
        end
        if ITEM_FAKE[name] then
            local prop, fn, start = ITEM_FAKE[name][1], ITEM_FAKE[name][2], ITEM_FAKE[name][3]
            local an = a.__meta.GetFName():ToString()
            a[prop] = start
            if not ITM.noSetter then
                a[fn] = function(self, v)
                    ITM.calls[#ITM.calls + 1] = an .. " " .. fn .. " " .. tostring(v)
                    if ITM.throwSetter then error(fn .. " refused (test)", 0) end
                    if ITM.nilRead then self[prop] = nil else self[prop] = v + ITM.readOffset end
                end
            end
        end
        if name == "bp_keypad_C" then
            a.bReplicates = not SCN.noReplicate
            a.__meta.SetReplicates = function(o, v) SCN.setReplicates = SCN.setReplicates + 1 if not SCN.stuckReplicates then o.bReplicates = v end end
            if SCN.refuseDoor then -- a Door assignment the game ignores
                local mt = getmetatable(a) local oldNew = mt.__newindex
                mt.__newindex = function(t, k, v) if k == "Door" then return end oldNew(t, k, v) end
            end
            a.ToggleEquipment = function(self, power)
                SCN.calls[#SCN.calls + 1] = tostring(power)
                if SCN.throwToggle then error("ToggleEquipment refused (test)", 0) end
                if power == false and not SCN.noLock and isAlive(self.Door) then self.Door["Locked?"] = true end
            end
        end
        -- core story 52: BP_Inside_C doesn't replicate (level actors); its Box (default extent 32) and the order of the
        -- writes the setup makes (INSIDE.events: "noheater|nearby|extent <actor>")
        if name == "BP_Inside_C" then
            a.bReplicates = false
            a.__meta.SetReplicates = function() INSIDE.setReplicates = INSIDE.setReplicates + 1 end
            local an = a.__meta.GetFName():ToString()
            local box = { BoxExtent = { X = 32, Y = 32, Z = 32 } }
            function box.SetBoxExtent(self, v, update)
                INSIDE.events[#INSIDE.events + 1] = "extent " .. an
                if INSIDE.throwExtent then error("SetBoxExtent refused (test)", 0) end
                self.BoxExtent = { X = v.X, Y = v.Y, Z = v.Z }
                self.updated = update
            end
            a.Box = box
            a.NoHeater = false
            local mt = getmetatable(a)
            local nidx = mt.__newindex
            mt.__newindex = function(t, k, v)
                if k == "NoHeater" then INSIDE.events[#INSIDE.events + 1] = "noheater " .. an end
                if k == "NearbyInside" then INSIDE.events[#INSIDE.events + 1] = "nearby " .. an end
                nidx(t, k, v)
            end
        end
        if name == "Ultra_Dynamic_Weather_C" then
            -- story 27: the weather's server event and the four probability maps (TMap fakes with ForEach over preset keys)
            a["Restart Random Weather Variation"] = function() WEATHER.restarts = WEATHER.restarts + 1 end
            a["Set UDS Reference"] = function() end
            a["Initialize Weather"] = function() end
            a.bReplicates, a.bAlwaysRelevant = true, true
            for _, prop in ipairs({ "Spring", "Summer", "Autumn", "Winter" }) do
                local entries = {}
                for _, n in ipairs({ "Snow_Blizzard", "Clear_Skies", "Snow", "Rain" }) do
                    entries[#entries + 1] = { key = n, val = 0.25 }
                end
                a["Weather Type Probabilities (" .. prop .. ")"] = { ForEach = function(self, f)
                    if WEATHER.noMaps == true or WEATHER.noMaps == prop then error("no map (test)", 0) end
                    for _, e in ipairs(entries) do f({ get = function() return { GetFName = function() return { ToString = function() return e.key end } end } end }, { set = function(_, v) e.val = v end }) end
                end, entries = entries }
            end
        end
        if name == "Ultra_Dynamic_Sky_C" then
            local tod = 600
            a["Animate Time of Day"], a["Time Speed"] = false, 0.0
            a["Update Replicated Time"] = function(self) SKY.calls = SKY.calls + 1 end
            -- Time of Day through the metatable: a write may throw, a read may be off
            local mt = getmetatable(a)
            local idx, nidx = mt.__index, mt.__newindex
            mt.__index = function(t, k) if k == "Time of Day" then return tod + SKY.readOffset end return idx(t, k) end
            mt.__newindex = function(t, k, v)
                if k == "Time of Day" then if SKY.throwWrite then error("Time of Day: write refused (test)", 0) end tod = v return end
                nidx(t, k, v)
            end
        end
        return a
    end
    WORLDS[#WORLDS + 1] = w
    return w
end
local function place(world, name, classPath, at, yaw, fields)
    local a = newObj(world.__meta.__path .. ":PersistentLevel." .. name, classPath, fields)
    local loc, r = { X = at[1], Y = at[2], Z = at[3] }, { Pitch = 0, Yaw = yaw or 0, Roll = 0 }
    a.__meta.K2_GetActorLocation = function() return loc end
    a.__meta.K2_GetActorRotation = function() return r end
    a.__meta.GetWorld = function() return world end
    return a
end
local function marker(world, kind, name, at, yaw, fields)
    -- map service story 20: a Door marker reads its OneWay (the class default false in the game)
    if kind == "Door" then fields = fields or {} if fields.OneWay == nil then fields.OneWay = false end end
    return place(world, name, "/Game/Mods/Nucleus/Map/BP_Marker_" .. kind .. ".BP_Marker_" .. kind .. "_C", at, yaw, fields) end
local function str(s) return { ToString = function() return s end } end

-- The demo level: 24 ground starts + 1 Corrective, one of each kind, two items, two intel areas, eight waypoints.
local function demoLevel(path, opts)
    opts = opts or {}
    local w = newWorld(path)
    for i = 1, (opts.starts or 24) do place(w, string.format("PS_%02d", i), "/Script/Engine.PlayerStart", { i * 100, 0, 0 }, 0, { PlayerStartTag = str(opts.tag and opts.tag(i) or "None") }) end
    for i = 1, (opts.corrective or 1) do place(w, "Lobby_" .. i, "/Script/Engine.PlayerStart", { 0, 0, 45000 }, 0, { PlayerStartTag = str(opts.correctiveTag or "Corrective") }) end
    -- core story 56: the lever pick rule's class defaults (off)
    local start = marker(w, "Start", "DM_Start", { -4200, 0, 0 }, 0, { LeversMin = 0, LeversMax = 0, LeverGroupMin = 0 })
    marker(w, "Item", "DM_Item_Painkillers", { -2000, -600, 0 }, 0, { Item = 0, ItemName = str("Painkillers") })
    marker(w, "Item", "DM_Item_Flashlight", { -2000, 600, 0 }, 90, { Item = opts.badItem and 7 or 0, ItemName = str("Flashlight") })
    marker(w, "Intel", "DM_Intel_North", { 0, 3000, 0 }, 0, { AreaName = str("Demo North"), UniqueIdentifier = str("DemoIntelNorth"), TaskText = str("") })
    marker(w, "Intel", "DM_Intel_South", { 0, -3000, 0 }, 0, { AreaName = str("Demo South"), UniqueIdentifier = str("DemoIntelSouth"), TaskText = str("") })
    local landing = marker(w, "Landing", "DM_Landing", { -1000, 3500, 0 }, 0, { StartHeight = 250, StartDistance = 50 }) -- the class defaults (map service story 26)
    local rs = objects[path .. ":PersistentLevel.PS_01"]
    local computer = marker(w, "Computer", "DM_Computer", { 1000, 1000, 0 }, 45, { LocationName = str("Demo Computer"), Landing = landing, ReinforcementStart = rs })
    local gen = marker(w, "Generator", "DM_Generator", { 1000, -1000, 0 }, 180, { LocationName = str("Demo Generator") })
    gen.Equipment = arr({ opts.selfEquipment and gen or computer })
    marker(w, "Lever", "DM_Lever", { 1500, -1500, 0 }, 30)
    marker(w, "EnemySpawner", "DM_Spawner", { 4500, 0, 0 })
    for i = 1, (opts.waypoints or 8) do marker(w, "EnemyWaypoint", "DM_Waypoint_" .. i, { i * 500, 2000, 0 }) end
    -- story 8: the Sky marker (turned 30 degrees: the sky spawns with rotation 0 anyway)
    for i = 1, (opts.skies or 1) do marker(w, "Sky", "DM_Sky" .. (i > 1 and ("_" .. i) or ""), { 0, 0, 2000 }, 30, { StartHour = not opts.hourNil and (opts.startHour or 10) or nil }) end
    return w, start
end

-- ---------------------------------------------------------------- core's objectives natives (story 3), faked
-- OBJ[path] = { tasks = { { id, text, ttext, state, tstate } } } once filled; RAW[path] = a describe text to return as
-- is (a hostile host's replicated values on a client). The fakes refuse what the real ones refuse that matters here.
local OBJ, RAW = {}, {}
local nativeCalls = { set = 0, describe = 0, traitor = 0 }
local refuseSet, refuseTraitor = false, false
local MGR_CLASS = "/Game/Gameplay/ClassifiedMaterials/ObjectiveManager.ObjectiveManager_C"
local function liveManager(fn, path)
    local o = objects[path]
    if not isAlive(o) or o.__meta.__class ~= MGR_CLASS then error(fn .. ": " .. tostring(path) .. " is not a live ObjectiveManager_C", 0) end
    return o
end
function Nucleus_SetObjectives(path, area, ...)
    nativeCalls.set = nativeCalls.set + 1
    local o = liveManager("Nucleus_SetObjectives", path)
    if refuseSet then error("Nucleus_SetObjectives: refused (test)", 0) end
    if not NET.server or NET.standalone then error("Nucleus_SetObjectives: not the host's world", 0) end
    if OBJ[path] then error("Nucleus_SetObjectives: " .. path .. " already has 1 objective(s); a manager is filled once only", 0) end
    local a = { ... }
    if #a == 0 or #a % 2 ~= 0 or #a > 128 then error("Nucleus_SetObjectives: bad task count", 0) end
    local t = {}
    for i = 1, #a, 2 do
        if type(a[i]) ~= "string" or type(a[i + 1]) ~= "string" or #a[i + 1] > 256 then error("Nucleus_SetObjectives: bad task", 0) end
        t[#t + 1] = { id = a[i], text = a[i + 1], ttext = a[i + 1], state = false, tstate = false }
    end
    OBJ[path] = { tasks = t }
    o["Area Name"] = FText(area)
    return math.tointeger(#t)
end
function Nucleus_DescribeObjectives(path)
    nativeCalls.describe = nativeCalls.describe + 1
    if RAW[path] then return RAW[path] end
    local o = liveManager("Nucleus_DescribeObjectives", path)
    local d = OBJ[path]
    local area = o["Area Name"] and o["Area Name"]:ToString() or ""
    local out = { string.format("manager\t%d\t0\t1\t%s", d and 1 or 0, area) }
    for i, t in ipairs(d and d.tasks or {}) do
        out[#out + 1] = string.format("task\t0\t%d\t%d\t%s\t%s\t%d\t%s", i - 1, t.state and 1 or 0, t.id, t.text, t.tstate and 1 or 0, t.ttext)
    end
    return table.concat(out, "\n")
end
function Nucleus_SetTraitorTaskState(path, id, state)
    nativeCalls.traitor = nativeCalls.traitor + 1
    liveManager("Nucleus_SetTraitorTaskState", path)
    if refuseTraitor then error("Nucleus_SetTraitorTaskState: refused (test)", 0) end
    local n = 0
    for _, t in ipairs(OBJ[path] and OBJ[path].tasks or {}) do if t.id == id then t.tstate = state n = n + 1 end end
    if n == 0 then error("Nucleus_SetTraitorTaskState: no task with id " .. id, 0) end
    return math.tointeger(n)
end
-- core story 57: <Core>_MapEvac, faked. Every call's arguments are kept (EVAC.calls, each a table.pack); EVAC.why makes a
-- non-empty call answer nil, why (a function not loaded); EVAC.throw makes it raise; a count that isn't a multiple of 8
-- raises, as the real one does.
local EVAC = { calls = {} }
function Nucleus_MapEvac(...)
    local a = table.pack(...)
    EVAC.calls[#EVAC.calls + 1] = a
    if EVAC.throw then error(EVAC.throw, 0) end
    if a.n % 8 ~= 0 then error("Nucleus_MapEvac: expected a multiple of 8 arguments", 0) end
    for i = 1, a.n do if math.type(a[i]) == nil then error("Nucleus_MapEvac: argument " .. i .. " must be a number", 0) end end
    if a.n > 0 and EVAC.why then return nil, EVAC.why end
    -- map service story 26: per pair the start's height (1000..100000 uu) and distance (0..100000 uu), as the real one checks
    for i = 1, a.n, 8 do
        if a[i + 6] < 1000 or a[i + 6] > 100000 then error("Nucleus_MapEvac: argument " .. (i + 6) .. " is out of range (the start's height)", 0) end
        if a[i + 7] < 0 or a[i + 7] > 100000 then error("Nucleus_MapEvac: argument " .. (i + 7) .. " is out of range (the start's distance)", 0) end
    end
    return math.tointeger(a.n // 8)
end
-- The game's pickup flow on the host: a task's State turns true (RPCUpdateTaskState).
local function pickup(id)
    for _, d in pairs(OBJ) do for _, t in ipairs(d.tasks) do if t.id == id then t.state = true end end end
end

-- the 1 s loop and the cabin sound
local loops, cancelled = {}, 0
function LoopInGameThreadWithDelay(ms, fn) loops[#loops + 1] = { ms = ms, fn = fn } return #loops end
function CancelDelayedAction() cancelled = cancelled + 1 end
local sounds = {}
local soundFails = false
newObj("/Script/Engine.Default__GameplayStatics", "/Script/Engine.GameplayStatics", {
    SpawnSoundAtLocation = function(_, ctx, wave, loc, rot, vol, pitch, t0, att, conc, auto)
        if soundFails then return nil end
        local ac = newObj("/Engine/Transient.AudioComponent_" .. (#sounds + 1), "/Script/Engine.AudioComponent", { Sound = wave, AttenuationSettings = att })
        sounds[#sounds + 1] = { ac = ac, loc = loc, wave = wave, att = att, ctx = ctx }
        return ac
    end,
})

-- ---------------------------------------------------------------- the module
local MS = require("nucleus.map.setup")
MS.alive = isAlive
local logs = {}
local LOGGER = {
    info = function(f, ...) logs[#logs + 1] = string.format(f, ...) end,
    warn = function(f, ...) logs[#logs + 1] = "WARN " .. string.format(f, ...) end,
    error = function(f, ...) logs[#logs + 1] = "ERROR " .. string.format(f, ...) end,
    debug = function(f, ...) logs[#logs + 1] = "DEBUG " .. string.format(f, ...) end,
}
MS.init({ log = LOGGER })
local function lines(rx) local out = {} for _, l in ipairs(logs) do if l:find(rx) then out[#out + 1] = l end end return out end
local function count(rx) return #lines(rx) end
local function dump() for _, l in ipairs(logs) do print("  | " .. l) end end
local function ofClass(world, name)
    local n = 0
    for _, o in pairs(objects) do if isAlive(o) and o.__meta.__class == SHORT[name] and o.__meta.__path:find(world.__meta.__path, 1, true) == 1 then n = n + 1 end end
    return n
end
-- One map load as the engine runs it: InitGameState, the Start marker's BeginPlay, the game state's BeginPlay, LoadMap.
local function load(world, start, opts)
    opts = opts or {}
    logs = {}
    MS.onInitGameState()
    if start then MS.onStartBeginPlay(start) end
    local gs = place(world, "GameState_" .. #logs, "/Game/FirstPerson/Blueprints/BP_FirstPersonGameState.BP_FirstPersonGameState_C", { 0, 0, 0 })
    MS.onGameStateBeginPlay(gs)
    if opts.beforeLoadMap then opts.beforeLoadMap() end
    MS.onLoadMap(world)
end

-- ---------------------------------------------------------------- pure checks
-- story 75: the Item marker's values -> a catalogue entry
do
    local e, name = MS.itemSpec(0, "Shotgun")
    ok(e and name == "Shotgun" and e.class == "Item_Shotgun_C" and e.defaults.Ammo == 6, "itemSpec: Shotgun is Item_Shotgun_C with Ammo 6")
    ok(MS.itemSpec(0.0, "Buckshot") ~= nil, "itemSpec: a float 0.0 is 0")
    local g = MS.itemSpec(0, "GasCan")
    ok(g and g.class == "Item_GasCanster_C" and g.defaults.Fuel == 100, "itemSpec: GasCan is Item_GasCanster_C with Fuel 100")
    for _, n in ipairs({ "Painkillers", "Flashlight", "Revolver", "Ammo9mm", "SniperAmmo" }) do ok(MS.itemSpec(0, n) ~= nil, "itemSpec: catalogued " .. n) end
    local function why(i, n) local e2, w = MS.itemSpec(i, n) return e2 == nil and w or nil end
    for _, bad in ipairs({ 1, 2, 3, -1, 7, 255, 0.5 }) do ok(why(bad, "Shotgun") == "old Item number set; use ItemName", "itemSpec: old number " .. tostring(bad) .. " refused") end
    ok(why(1, "") == "old Item number set; use ItemName", "itemSpec: the old number is named before the name")
    for _, bad in ipairs({ "0", true, 0 / 0 }) do ok((why(bad, "Shotgun") or ""):find("^Item is not a number"), "itemSpec: Item " .. tostring(bad) .. " refused") end
    ok((why(nil, "Shotgun") or ""):find("^Item is not a number %(nil%)"), "itemSpec: Item nil refused")
    ok(why(0, "") == "ItemName empty", "itemSpec: empty name", why(0, ""))
    ok(why(0, nil) == "ItemName not a string (nil)", "itemSpec: nil name", why(0, nil))
    ok(why(0, 5) == "ItemName not a string (number)", "itemSpec: number name")
    ok(why(0, "Nope") == 'ItemName "Nope" is not a catalogued item', "itemSpec: unknown name", why(0, "Nope"))
    ok(why(0, "Item_Test2_C") == 'ItemName "Item_Test2_C" is not a catalogued item', "itemSpec: a test item's class name isn't a name")
    ok(why(0, "Item_Shotgun_C") ~= nil and why(0, "shotgun") ~= nil and why(0, "Shotgun ") ~= nil, "itemSpec: only the exact catalogue name")
    ok(why(0, "/Game/Gameplay/Items/Item_Shotgun.Item_Shotgun_C") ~= nil, "itemSpec: a class path isn't a name")
    local long = why(0, string.rep("a", 10000))
    ok(long == "ItemName 10000 characters, cap 64" and #long < 100, "itemSpec: 10000 characters refused with a bounded text", long)
    ok(why(0, string.rep("a", 64)):find("not a catalogued item", 1, true) and (why(0, string.rep("a", 65)) or ""):find("cap 64", 1, true), "itemSpec: the 64 cap")
    ok(why(0, "Shot\0gun") == "ItemName not printable ASCII" and why(0, "Sh\xC3\xB6tgun") == "ItemName not printable ASCII" and why(0, "Shotgun\n") == "ItemName not printable ASCII", "itemSpec: non-printable and non-ASCII refused")
    ok(#(why(0, string.rep("\xC3", 60) .. "x") or "") < 100 and (why(0, string.rep("%s", 30)) or ""):find("not a catalogued item", 1, true), "itemSpec: a refusal text stays bounded")
    ok(rawget(MS.CATALOGUE.items, "Item_Test2_C") == nil and rawget(MS.CATALOGUE.items, "Test2") == nil, "catalogue: no test item")
    ok(MS.ITEM == nil and MS.itemKind == nil, "no numeric item table is left")
    local n = 0
    for name2, entry in pairs(MS.CATALOGUE.items) do
        n = n + 1
        local pair = MS.itemClassPair(entry)
        ok(pair and pair[1]:find("^/Game/") and pair[2] == entry.class and name2:find("^[%w]+$"), "catalogue: " .. name2 .. " has a loadable class path")
    end
    ok(n >= 20, "catalogue: every item", n)
    ok(MS.itemClassPair({ path = "/Engine/X.Y_C" }) == nil and MS.itemClassPair({}) == nil and MS.itemClassPair(nil) == nil, "itemClassPair: only /Game paths")
    -- the lift: the mesh bottom below the pivot
    local b = { origin = { X = 0, Y = 0, Z = -8.4 }, extent = { X = 1, Y = 1, Z = 11.1 } }
    ok(math.abs(MS.itemLift(b, 0, 0) - 19.5) < 1e-9, "itemLift: bottom 19.5 below the pivot")
    ok(MS.itemLift({ origin = { Z = 5 }, extent = { Z = 3 } }, 0, 0) == 0 and MS.itemLift({ origin = { Z = 3 }, extent = { Z = 3 } }, 0, 0) == 0, "itemLift: a bottom at or above the pivot isn't lifted")
    ok(MS.itemLift({ origin = { Z = -500 }, extent = { Z = 3 } }, 0, 0) == MS.ITEM_LIFT_MAX, "itemLift: capped")
    ok(MS.itemLift(b, 10, 0) == 0 and MS.itemLift(b, 0, -3) == 0 and MS.itemLift(b, nil, 0) == 0, "itemLift: none on a pitched or rolled marker")
    ok(MS.itemLift(nil, 0, 0) == 0 and MS.itemLift({}, 0, 0) == 0 and MS.itemLift({ origin = { Z = 0 / 0 }, extent = { Z = 1 } }, 0, 0) == 0
        and MS.itemLift({ origin = { Z = 0 }, extent = { Z = -1 } }, 0, 0) == 0 and MS.itemLift({ origin = { Z = "x" }, extent = { Z = 1 } }, 0, 0) == 0, "itemLift: missing or bad bounds")
end
ok(MS.checkText("Demo North", 128) == true, "text: plain")
ok(MS.checkText("", 128) == false and MS.checkText("", 128, true) == true, "text: empty only when allowed")
ok(MS.checkText(string.rep("a", 129), 128) == false and MS.checkText(string.rep("a", 128), 128) == true, "text: 128 cap")
ok(MS.checkText("caf\195\169", 128) == false and MS.checkText("a\nb", 128) == false, "text: non-ASCII and control characters refused")
ok(MS.checkText(nil, 128) == false and MS.checkText(5, 128) == false, "text: non-strings refused")
ok(MS.checkId("DemoIntelNorth") == true and MS.checkId("a.b-c_9") == true, "id: allowed set")
ok(MS.checkId("") == false and MS.checkId("a b") == false and MS.checkId("a/b") == false and MS.checkId(string.rep("x", 65)) == false, "id: empty, space, slash, 65 refused")
ok(MS.checkId(string.rep("x", 64)) == true, "id: 64 allowed")

local function starts(n, corr)
    local l = {}
    for i = 1, n do l[#l + 1] = { name = string.format("PS_%02d", n - i + 1), tag = "None" } end
    for i = 1, corr do l[#l + 1] = { name = "Lobby" .. i, tag = "Corrective" } end
    return l
end
do
    local s, c, p = MS.splitStarts(starts(24, 1))
    ok(#s == 24 and c == 1 and p == nil, "starts: 24 + 1 Corrective is fine", p)
    ok(s[1].name == "PS_01" and s[24].name == "PS_24", "starts: sorted by name")
    s, c, p = MS.splitStarts(starts(20, 1))
    ok(p == nil, "starts: exactly 20 is enough")
    s, c, p = MS.splitStarts(starts(19, 1))
    ok(p ~= nil and p:find("19 PlayerStarts", 1, true) and not p:find("Corrective"), "starts: 19 is too few", p)
    s, c, p = MS.splitStarts(starts(24, 0))
    ok(#s == 24 and c == 0 and p and p:find("0 Corrective", 1, true), "starts: 0 Corrective", p)
    s, c, p = MS.splitStarts(starts(24, 2))
    ok(#s == 24 and c == 2 and p and p:find("2 Corrective", 1, true), "starts: 2 Corrective, both left out", p)
    s, c, p = MS.splitStarts(starts(3, 2))
    ok(p and p:find("3 PlayerStarts", 1, true) and p:find("2 Corrective", 1, true), "starts: both problems in one text", p)
end
-- core story 40: start zones (Zone<n> tags, any number, one picked with equal odds; all ten arrays = the picked zone)
do
    local T = MS.startTag
    ok(T("Corrective") == "corrective" and T("corrective") == "corrective" and T("CORRECTIVE") == "corrective", "zones: Corrective in any case")
    ok(T("Zone1") == 1 and T("zone2") == 2 and T("ZONE3") == 3 and T("Zone01") == 1 and T("Zone10") == 10, "zones: Zone<n> in any case, leading zeros")
    ok(T("Zone11") == 11 and T("Zone100") == 100 and T("Zone999999999") == 999999999 and T("Zone000000000000042") == 42, "zones: above 10 accepted, 9 significant digits")
    ok(T("Zone0") == "bad" and T("Zone00") == "bad" and T("Zone") == "bad" and T("ZoneA") == "bad" and T("ZoneX") == "bad" and T("Zone 1") == "bad"
        and T("Zone1a") == "bad" and T("Zone-1") == "bad" and T("Zone1000000000") == "bad" and T("Zoned") == "bad", "zones: bad zone tags")
    ok(T("None") == nil and T("") == nil and T(nil) == nil and T(5) == nil and T("Lobby") == nil and T("Correctives") == nil and T("Z1") == nil, "zones: untagged")
end
local function zoned(spec)
    -- spec: { { tag, count [, prefix] }, ... } -> PlayerStart entries, numbered in reverse so the sort is checked
    local l = {}
    for _, g in ipairs(spec) do
        for i = g[2], 1, -1 do l[#l + 1] = { name = string.format("%s_%03d", g[3] or g[1], i), tag = g[1] } end
    end
    return l
end
local function pickN(i) local seen = {} return function(n) seen[#seen + 1] = n return i end, seen end
do
    -- single cluster: exactly splitStarts' result, no summary, no pick
    local l = starts(24, 1)
    local a, sumA, cA, pA = MS.planStarts(l, function() error("no pick without zones") end)
    local b, cB, pB = MS.splitStarts(l)
    ok(#a == 24 and sumA == nil and cA == cB and pA == pB and a[1] == b[1] and a[24] == b[24], "plan: single cluster = splitStarts, no summary")
    a, sumA, cA, pA = MS.planStarts(starts(19, 2))
    ok(sumA == nil and pA == select(3, MS.splitStarts(starts(19, 2))), "plan: single cluster problems unchanged", pA)
    -- two zones: picked zone 2, all its 20 starts, sorted; pick gets the zone count
    local pick, seen = pickN(2)
    local list, sum, c, p = MS.planStarts(zoned({ { "Zone1", 20 }, { "Zone2", 20 }, { "None", 2, "U" }, { "Corrective", 1 } }), pick)
    ok(#seen == 1 and seen[1] == 2, "plan: pick called once with the zone count", seen[1])
    ok(p == nil and c == 1 and sum and #sum.zones == 2 and sum.picked == 2 and sum.untagged == 2, "plan: two zones, picked Zone2, 2 untagged", p)
    ok(#list == 20 and list[1].name == "Zone2_001" and list[20].name == "Zone2_020", "plan: the picked zone's starts, name-sorted")
    ok(MS.zoneText(sum) == "Zone1 x20, Zone2 x20", "plan: zone text", MS.zoneText(sum))
    list, sum = MS.planStarts(zoned({ { "Zone1", 20 }, { "Zone2", 20 }, { "Corrective", 1 } }), pickN(1))
    ok(sum.picked == 1 and list[1].name == "Zone1_001", "plan: pick 1 -> Zone1")
    -- ten zones (with gaps: numbers sorted, the pick indexes the sorted list)
    local ten = {}
    for z = 1, 10 do ten[#ten + 1] = { "Zone" .. (z * 3), 20 } end
    ten[#ten + 1] = { "Corrective", 1 }
    pick, seen = pickN(10)
    list, sum, c, p = MS.planStarts(zoned(ten), pick)
    ok(p == nil and #sum.zones == 10 and seen[1] == 10 and sum.picked == 30 and #list == 20 and list[1].tag == "Zone30", "plan: ten zones with gaps, one picked", p)
    -- zone too small: one problem, still filled
    list, sum, c, p = MS.planStarts(zoned({ { "Zone1", 20 }, { "Zone2", 8 }, { "Corrective", 1 } }), pickN(2))
    ok(p == "Zone2: 8 PlayerStarts (need 20+)" and #list == 8 and sum.picked == 2, "plan: a zone under 20 is the problem, the arrays still filled", p)
    -- bad tags: Zone11 is zone 11 with 1 start, ZoneX is a bad tag; one combined text
    list, sum, c, p = MS.planStarts(zoned({ { "Zone1", 20 }, { "Zone2", 20 }, { "Zone11", 1 }, { "ZoneX", 1 }, { "Corrective", 1 } }), pickN(1))
    ok(p and p:find("ZoneX_001 (ZoneX)", 1, true) and p:find("Zone11: 1 PlayerStarts (need 20+)", 1, true) and not p:find("Zone11_001", 1, true), "plan: ZoneX a bad tag, Zone11 under 20, one text", p)
    ok(#sum.zones == 3 and sum.zones[3].n == 11 and sum.untagged == 0 and #list == 20, "plan: the bad-tag start left out, not untagged")
    -- a bad tag in a level without zones: the problem, the start left out, the rest as a single cluster
    list, sum, c, p = MS.planStarts(zoned({ { "None", 24, "PS" }, { "Zone0", 1 }, { "Corrective", 1 } }))
    ok(sum == nil and #list == 24 and c == 1 and p and p:find("Zone0_001 (Zone0)", 1, true), "plan: a bad tag without zones: one problem, left out", p)
    -- mixed case: one zone of 25, lowercase corrective is the lobby start
    list, sum, c, p = MS.planStarts(zoned({ { "zone1", 20, "a" }, { "ZONE1", 5, "b" }, { "corrective", 1 } }), pickN(1))
    ok(p == nil and c == 1 and #sum.zones == 1 and sum.zones[1].count == 25 and #list == 25, "plan: mixed case, one zone of 25, 1 Corrective", p)
    -- zoned with 0 or 2 Corrective: today's Corrective text
    list, sum, c, p = MS.planStarts(zoned({ { "Zone1", 20 } }), pickN(1))
    ok(c == 0 and p == "0 Corrective lobby starts (need exactly 1)" and #list == 20, "plan: zoned, 0 Corrective", p)
    list, sum, c, p = MS.planStarts(zoned({ { "Zone1", 20 }, { "Corrective", 2 } }), pickN(1))
    ok(c == 2 and p == "2 Corrective lobby starts (need exactly 1)", "plan: zoned, 2 Corrective", p)
    -- a pick out of range falls back to the first zone
    list, sum = MS.planStarts(zoned({ { "Zone1", 20 }, { "Zone2", 20 }, { "Corrective", 1 } }), function() return 7 end)
    ok(sum.picked == 1, "plan: an out-of-range pick falls back to the first zone")
    -- the default pick: always a zone that exists, both reached
    local got = {}
    for _ = 1, 200 do local _, s2 = MS.planStarts(zoned({ { "Zone1", 20 }, { "Zone5", 20 }, { "Corrective", 1 } })) got[s2.picked] = true end
    ok(got[1] and got[5] and not got[2], "plan: the default pick reaches both zones")
    -- the OK line's zone list: at most 16, then +N more
    local many = {}
    for z = 1, 18 do many[#many + 1] = { "Zone" .. z, 20 } end
    list, sum = MS.planStarts(zoned(many), pickN(1))
    local zt = MS.zoneText(sum)
    ok(zt:find("Zone16 x20, +2 more", 1, true) and not zt:find("Zone17", 1, true), "plan: 16 zones listed, then +N more", zt)
end
do
    local sp = { ["/L.L:PersistentLevel.C"] = "/L.L:PersistentLevel.Radio_1" }
    local good = { path = "/L.L:PersistentLevel.C", kind = "Computer", world = true }
    local eq = MS.checkEquipment({ good }, "/L.L:PersistentLevel.G", sp)
    ok(eq and eq[1] == "/L.L:PersistentLevel.Radio_1", "equipment: a computer marker maps to its radio")
    local _, why = MS.checkEquipment({ { path = "/L.L:PersistentLevel.G", kind = "Generator", world = true } }, "/L.L:PersistentLevel.G", sp)
    ok(why and why:find("itself", 1, true), "equipment: itself refused", why)
    _, why = MS.checkEquipment({ {} }, "/L.L:PersistentLevel.G", sp)
    ok(why and why:find("empty or not a live actor", 1, true), "equipment: an empty entry refused", why)
    _, why = MS.checkEquipment({ { path = "/L.L:PersistentLevel.Rock", world = true } }, "/L.L:PersistentLevel.G", sp)
    ok(why and why:find("not one of Nucleus's markers", 1, true), "equipment: a non-marker refused", why)
    _, why = MS.checkEquipment({ { path = "/X.X:PersistentLevel.C", kind = "Computer", world = false } }, "/L.L:PersistentLevel.G", sp)
    ok(why and why:find("not in this level", 1, true), "equipment: another level's marker refused", why)
    _, why = MS.checkEquipment({ { path = "/L.L:PersistentLevel.Landing", kind = "Landing", world = true } }, "/L.L:PersistentLevel.G", sp)
    ok(why and why:find("no spawned object", 1, true), "equipment: a marker that spawns nothing refused", why)
    _, why = MS.checkEquipment({ good, good }, "/L.L:PersistentLevel.G", sp)
    ok(why and why:find("twice", 1, true), "equipment: a duplicate refused", why)
    local none, w0, d0, sk0 = MS.checkEquipment({}, "/L.L:PersistentLevel.G", sp)
    ok(none and #none == 0 and w0 == nil and #d0 == 0 and not sk0, "equipment: no entries are fine (an empty list)", w0)
    none, w0, d0, sk0 = MS.checkEquipment({ good }, "/L.L:PersistentLevel.G", sp, { ["/L.L:PersistentLevel.C"] = true })
    ok(none == nil and w0 == "Equipment only names unpicked levers" and #d0 == 1 and sk0 == true, "equipment: every entry unpicked: flagged to skip", w0)
    local many = {}
    local capEq = MS.LIMIT.equipment
    MS.LIMIT.equipment = 64
    for i = 1, 65 do many[i] = good end
    _, why = MS.checkEquipment(many, "/L.L:PersistentLevel.G", sp)
    MS.LIMIT.equipment = capEq
    ok(why and why:find("65 entries", 1, true), "equipment: one over the cap refused", why)
end
ok(MS.yawDiff(359.995, 0) < 0.01 and MS.yawDiff(359.995, 0) > -0.01 and MS.yawDiff(-180, 180) == 0 and MS.yawDiff(90, 0) == 90, "yaw: wraps")

-- ---------------------------------------------------------------- install
MS.install()
ok(#initHooks == 1, "install: one InitGameState post-hook")

-- ---------------------------------------------------------------- solo match, every class in memory at BeginPlay
NET.server, NET.standalone = true, false
local menu = newWorld("/Game/Maps/NewMainMenu.NewMainMenu")
logs = {}
MS.onLoadMap(menu)
ok(getAssets >= 10 and count("^OK WIRE") == 0 and count("^FAIL") == 0, "menu: classes preloaded, nothing wired", getAssets)

local w1, s1 = demoLevel("/Game/Mods/DemoMap/Maps/L_DemoMap.L_DemoMap")
spawnedCount = 0
load(w1, s1)
ok(#hooks == 2 and hooks[1].path:find("BP_Marker_Start_C:ReceiveBeginPlay", 1, true) and hooks[2].path:find("BP_FirstPersonGameState_C:ReceiveBeginPlay", 1, true), "hooks: start marker and game state BeginPlay", #hooks)
ok(count("^FAIL") == 0, "solo: no FAIL line", count("^FAIL")) if count("^FAIL") > 0 then dump() end
ok(count("^OK WIRE GameStartService_C at %(%-4200,0,0%), 10 %*Starts arrays x 24 PlayerStarts %(1 Corrective") == 1, "solo: the service, 24 starts, 1 Corrective out")
ok(count("the nuke flight starts from this service %(native on V8%.2%)") == 1 and count("12000") == 0, "solo: the nuke line names the service and claims no 12000")
ok(count("^OK WIRE item marker=DM_Item_Painkillers ItemName=Painkillers Item_Painkillers_C at ") == 1 and count("^OK WIRE item marker=DM_Item_Flashlight ItemName=Flashlight Item_Flashlight_C at ") == 1, "solo: each item marker spawns its own item")
ok(count('^OK WIRE ObjectiveManager_C ') == 2 and count('^OK WIRE intel BP_CM_V4_C ') == 2, "solo: two managers, two intel")
ok(count('^OK WIRE BP_Radio_C "Demo Computer" HelicopterLocation=%(%-1000,3500,0%) ReinformantLocation=PS_01') == 1, "solo: the computer wired")
ok(count('^OK WIRE BP_GeneratorGameplayNew_C "Demo Generator" Equipment=1 %(BP_Radio_C%)') == 1, "solo: the generator's Equipment is the radio")
ok(count('^OK WIRE Lever_Actor_C .* bReplicates=true %(spawned with false%)') == 1, "solo: the lever replicates")
ok(count('^OK WIRE AISpawner_C ') == 1 and count('^OK WIRE 8 EnemyWaypointActor_C') == 1 and count('^OK WIRE waypoint marker=') == 8, "solo: spawner and 8 waypoints")
ok(count("^OK POS ") == spawnedCount and spawnedCount == 1 + 2 + 2 + 2 + 1 + 1 + 1 + 1 + 8 + 1 + 1, "solo: a position check per spawned object", spawnedCount .. " spawned, " .. count("^OK POS "))
ok(count("^OK POS BP_Radio_C marker=DM_Computer distance=0%.000 yaw=0%.000") == 1, "solo: POS line shape")
ok(count("^ORDER game state BeginPlay: start marker began first=true GameStartService_C present=true") == 1, "solo: ORDER present=true")
ok(count("everything spawned") == 1, "solo: everything at BeginPlay")
do
    local svc = objects[MS.state().service]
    ok(svc and svc.BaseCampStarts:GetArrayNum() == 24 and svc.DrillingRigStarts:GetArrayNum() == 24, "solo: the ten arrays hold the 24 ground starts")
    local corr = false
    for _, ps in ipairs(svc.OilRigStarts) do if ps.PlayerStartTag:ToString() == "Corrective" then corr = true end end
    ok(not corr, "solo: the Corrective start is not in the arrays")
end
do
    local n = 0
    for _, o in pairs(objects) do if isAlive(o) and o.__meta.__class == SHORT.ObjectiveManager_C then n = n + 1 ok(o["Area Name"]:ToString():find("^Demo "), "solo: Area Name set") ok(o.Objectives == nil, "solo: Objectives never written from Lua") end end
    ok(n == 2, "solo: two managers exist", n)
end

-- ---------------------------------------------------------------- the travel's GC dropped the intel classes: deferred to the map load
local w2, s2 = demoLevel("/Game/Mods/DemoMap/Maps/L_DemoMap2.L_DemoMap2")
dropClass("ObjectiveManager_C") dropClass("BP_CM_V4_C")
local intelBefore
load(w2, s2, { beforeLoadMap = function() intelBefore = count('^OK WIRE intel ') end })
ok(intelBefore == 0, "deferred: no intel at BeginPlay")
ok(count("deferred until the map has loaded %(classes not in memory%): intel") == 1, "deferred: logged")
ok(count("^ORDER .*present=true spawned before it: computer,door,generator,inside,items,lever,pump,scanner,service,showcase,spawner,vehicle,waypoints") == 1, "deferred: ORDER names what was there first")
ok(count('^OK WIRE intel BP_CM_V4_C ') == 2 and count("^FAIL") == 0, "deferred: intel spawned in the LoadMap post-hook")

-- the generator waits for a deferred kind it lists
local w3, s3 = demoLevel("/Game/Mods/DemoMap/Maps/L_DemoMap3.L_DemoMap3")
dropClass("BP_Radio_C")
local genBefore
load(w3, s3, { beforeLoadMap = function() genBefore = count('^OK WIRE BP_GeneratorGameplayNew_C') end })
ok(genBefore == 0 and count('^OK WIRE BP_GeneratorGameplayNew_C "Demo Generator" Equipment=1') == 1 and count("^FAIL") == 0, "deferred: the generator waits for the computer it lists")

-- a class that can't load at all: one FAIL line, the rest wired
local w4, s4 = demoLevel("/Game/Mods/DemoMap/Maps/L_DemoMap4.L_DemoMap4")
dropClass("Lever_Actor_C") unloadable.Lever_Actor_C = true
load(w4, s4)
ok(count("^FAIL WIRE lever: class /Game/Models/lever/Lever_Actor%.Lever_Actor_C did not load") == 1 and count("^FAIL") == 1 and count("^OK WIRE AISpawner_C") == 1, "unloadable: one FAIL line, the rest wired")
unloadable.Lever_Actor_C = nil

-- the service's class was dropped: not there at the game state's BeginPlay (ORDER present=false and one FAIL line)
local w4b, s4b = demoLevel("/Game/Mods/DemoMap/Maps/L_DemoMap4b.L_DemoMap4b")
dropClass("GameStartService_C")
load(w4b, s4b)
ok(count("^ORDER .*GameStartService_C present=false") == 1 and count("^FAIL WIRE GameStartService_C was not there at the game state's BeginPlay") == 1 and count("^FAIL") == 1, "no service first: ORDER present=false, one FAIL line")
ok(count("^OK WIRE GameStartService_C at ") == 1, "no service first: spawned after the map load")

-- ---------------------------------------------------------------- bad values: an Equipment entry naming itself, an unknown Item
local w5, s5 = demoLevel("/Game/Mods/DemoMap/Maps/L_Bad.L_Bad", { selfEquipment = true, badItem = true })
spawnedCount = 0
local okRun, errRun = pcall(load, w5, s5)
ok(okRun, "bad values: no Lua error escapes", errRun)
ok(count("^FAIL WIRE BP_GeneratorGameplayNew_C marker=DM_Generator: Equipment%[1%] names the generator itself; skipped") == 1, "bad values: the generator naming itself is one FAIL line")
ok(count("^FAIL WIRE item marker=DM_Item_Flashlight: old Item number set; use ItemName; skipped") == 1, "bad values: the old Item number is one FAIL line")
ok(count("^FAIL") == 2, "bad values: exactly those two FAIL lines", count("^FAIL"))
ok(ofClass(w5, "BP_GeneratorGameplayNew_C") == 0 and ofClass(w5, "Item_Flashlight_C") == 0, "bad values: those objects skipped")
ok(ofClass(w5, "Item_Painkillers_C") == 1 and count("^OK WIRE BP_Radio_C") == 1 and count("^OK WIRE 8 EnemyWaypointActor_C") == 1, "bad values: the rest wired")

-- ---------------------------------------------------------------- story 75: the Item marker spawns catalogued items by name
do
    local function itemOf(w, markerName) local p = MS.state().spawned[w.__meta.__path .. ":PersistentLevel." .. markerName] return p and objects[p] end
    local function itemLevel(path, extra)
        local w, s = demoLevel(path)
        marker(w, "Item", "DM_Item_Shotgun", { -1000, -600, 0 }, 30, { Item = 0, ItemName = str("Shotgun") })
        marker(w, "Item", "DM_Item_Buckshot", { -1000, -700, 0 }, 0, { Item = 0, ItemName = str("Buckshot") })
        if extra then extra(w) end
        return w, s
    end
    -- the Shotgun and Buckshot (Bunker's need): a Shotgun with Ammo 6 through the game's interface, Buckshot with no setting
    do
        local w, s = itemLevel("/Game/Mods/DemoMap/Maps/L_Items.L_Items")
        spawnedCount, ITM.calls = 0, {}
        local okL, errL = pcall(load, w, s)
        ok(okL and count("^FAIL") == 0, "items: no Lua error, no FAIL line", errL or table.concat(lines("^FAIL"), " | "))
        local sg, bk = itemOf(w, "DM_Item_Shotgun"), itemOf(w, "DM_Item_Buckshot")
        ok(sg and sg.__meta.__class:find("Item_Shotgun_C", 1, true) and sg.Ammo == 6, "items: the Shotgun spawned with Ammo 6 (its class default 2 is overwritten)", sg and sg.Ammo)
        ok(bk and bk.__meta.__class:find("item_buckshot_C", 1, true), "items: the Buckshot spawned")
        ok(#ITM.calls == 1 and ITM.calls[1]:find("UpdateAmmoAmount 6", 1, true), "items: UpdateAmmoAmount(6) once, nothing for Buckshot", table.concat(ITM.calls, " | "))
        local lift = MS.itemLift(MS.CATALOGUE.items.Shotgun.bounds, 0, 0)
        local sl = sg and sg:K2_GetActorLocation()
        ok(lift > 0 and sl and sl.X == -1000 and math.abs(sl.Z - lift) < 1e-9, "items: the Shotgun is lifted by its mesh depth", sl and sl.Z)
        ok(count("^OK WIRE item marker=DM_Item_Shotgun ItemName=Shotgun Item_Shotgun_C at %(%-1000,%-600,%d+%) %(lifted [%d%.]+ onto the surface") == 1
            and count("^OK WIRE item marker=DM_Item_Shotgun .* replicates=true Ammo=6$") == 1, "items: the Shotgun's OK line states the lift and Ammo", table.concat(lines("DM_Item_Shotgun"), " | "))
        ok(count("^OK WIRE item marker=DM_Item_Buckshot ItemName=Buckshot item_buckshot_C at %(%-1000,%-700,%d+%)") == 1, "items: the Buckshot's OK line")
        ok(count("^OK POS ") == spawnedCount and count("^FAIL POS") == 0, "items: a position check per spawned object, against the lifted spot", spawnedCount .. " spawned, " .. count("^OK POS "))
    end
    -- the matrix: every bad value is one FAIL line naming the marker, bounded, and nothing spawns
    do
        local w, s = itemLevel("/Game/Mods/DemoMap/Maps/L_ItemsBad.L_ItemsBad", function(w2)
            marker(w2, "Item", "DM_Item_Empty", { 0, 0, 0 }, 0, { Item = 0, ItemName = str("") })
            marker(w2, "Item", "DM_Item_Nope", { 0, 0, 0 }, 0, { Item = 0, ItemName = str("Nope") })
            marker(w2, "Item", "DM_Item_Test", { 0, 0, 0 }, 0, { Item = 0, ItemName = str("Item_Test2_C") })
            marker(w2, "Item", "DM_Item_Legacy", { 0, 0, 0 }, 0, { Item = 1, ItemName = str("Shotgun") })
            marker(w2, "Item", "DM_Item_Long", { 0, 0, 0 }, 0, { Item = 0, ItemName = str(string.rep("a", 10000)) })
            marker(w2, "Item", "DM_Item_Ascii", { 0, 0, 0 }, 0, { Item = 0, ItemName = str("Sh\xC3\xB6tgun") })
            marker(w2, "Item", "DM_Item_Unset", { 0, 0, 0 }, 0, { Item = 0 })
        end)
        spawnedCount = 0
        local okL, errL = pcall(load, w, s)
        ok(okL, "items bad: no Lua error escapes", errL)
        ok(count("^FAIL WIRE item marker=DM_Item_Empty: ItemName empty; skipped$") == 1, "items bad: empty name", table.concat(lines("^FAIL"), " | "))
        ok(count('^FAIL WIRE item marker=DM_Item_Nope: ItemName "Nope" is not a catalogued item; skipped$') == 1, "items bad: unknown name")
        ok(count('^FAIL WIRE item marker=DM_Item_Test: ItemName "Item_Test2_C" is not a catalogued item; skipped$') == 1, "items bad: a test item")
        ok(count("^FAIL WIRE item marker=DM_Item_Legacy: old Item number set; use ItemName; skipped$") == 1, "items bad: a legacy number")
        ok(count("^FAIL WIRE item marker=DM_Item_Long: ItemName 10000 characters, cap 64; skipped$") == 1, "items bad: 10000 characters")
        ok(count("^FAIL WIRE item marker=DM_Item_Ascii: ItemName not printable ASCII; skipped$") == 1, "items bad: non-ASCII")
        ok(count("^FAIL WIRE item marker=DM_Item_Unset: ItemName not a string %(nil%); skipped$") == 1, "items bad: a marker with no ItemName readable")
        ok(count("^FAIL") == 7, "items bad: exactly those seven FAIL lines", count("^FAIL"))
        for _, l in ipairs(lines("^FAIL")) do ok(#l < 200, "items bad: a bounded line", #l) end
        ok(ofClass(w, "Item_Shotgun_C") == 1 and ofClass(w, "item_buckshot_C") == 1, "items bad: only the two good markers spawned")
        ok(MS.signal() == "failed 7 /Game/Mods/DemoMap/Maps/L_ItemsBad.L_ItemsBad", "items bad: the signal counts them", MS.signal())
    end
    -- the interface function: missing (the class default stays), throwing, reading back wrong
    do
        local w, s = itemLevel("/Game/Mods/DemoMap/Maps/L_ItemsNoSetter.L_ItemsNoSetter")
        ITM.noSetter = true
        local okL = pcall(load, w, s)
        ITM.noSetter = false
        ok(okL and count("^FAIL") == 0 and count("^OK WIRE item marker=DM_Item_Shotgun .*Ammo=2 %(class default; no UpdateAmmoAmount%)$") == 1, "items: no interface function: OK, the class default is named", table.concat(lines("DM_Item_Shotgun"), " | "))
        w, s = itemLevel("/Game/Mods/DemoMap/Maps/L_ItemsThrow.L_ItemsThrow")
        ITM.throwSetter = true
        okL = pcall(load, w, s)
        ITM.throwSetter = false
        ok(okL and count("^FAIL WIRE item marker=DM_Item_Shotgun Item_Shotgun_C: UpdateAmmoAmount: UpdateAmmoAmount refused %(test%); it keeps its class default 2$") == 1 and count("^FAIL") == 1,
            "items: a throwing setter is one FAIL line", table.concat(lines("^FAIL"), " | "))
        ok(ofClass(w, "Item_Shotgun_C") == 1 and count("^OK WIRE item marker=DM_Item_Shotgun ") == 1, "items: the item stays", table.concat(lines("DM_Item_Shotgun"), " | "))
        w, s = itemLevel("/Game/Mods/DemoMap/Maps/L_ItemsOff.L_ItemsOff")
        ITM.readOffset = 3
        okL = pcall(load, w, s)
        ITM.readOffset = 0
        ok(okL and count("^FAIL WIRE item marker=DM_Item_Shotgun Item_Shotgun_C: UpdateAmmoAmount%(6%) read back 9$") == 1 and count("^FAIL") == 1, "items: a wrong readback is one FAIL line", table.concat(lines("^FAIL"), " | "))
    end
    -- a readback that is not a number is a FAIL naming the marker and the property too
    do
        local w, s = itemLevel("/Game/Mods/DemoMap/Maps/L_ItemsNil.L_ItemsNil")
        ITM.nilRead = true
        local okL = pcall(load, w, s)
        ITM.nilRead = false
        ok(okL and count("^FAIL WIRE item marker=DM_Item_Shotgun Item_Shotgun_C: UpdateAmmoAmount%(6%) read back nil$") == 1 and count("^FAIL") == 1
            and count("^OK WIRE item marker=DM_Item_Shotgun .*Ammo=") == 0, "items: a nil readback is one FAIL line, never printed as the wanted value", table.concat(lines("DM_Item_Shotgun"), " | "))
    end
    -- an item class not in memory at BeginPlay: the section defers (nothing logged or spawned), then wires after the map load
    do
        local w, s = itemLevel("/Game/Mods/DemoMap/Maps/L_ItemsDefer.L_ItemsDefer")
        dropClass("item_buckshot_C")
        local before, failsBefore
        load(w, s, { beforeLoadMap = function() before = count("^OK WIRE item"); failsBefore = count("^FAIL") end })
        ok(before == 0 and failsBefore == 0 and count("deferred until the map has loaded %(classes not in memory%): items") == 1, "items deferred: waits at BeginPlay, once", table.concat(lines("MAPSETUP"), " | "))
        ok(count("^FAIL") == 0 and count("^OK WIRE item marker=DM_Item_Buckshot ") == 1 and count("^OK WIRE item marker=DM_Item_Shotgun ") == 1, "items deferred: wired after the map load", table.concat(lines("^FAIL"), " | "))
        MS.preload()
    end
    -- the gas can's Fuel (full) and a class that doesn't load
    do
        local w, s = itemLevel("/Game/Mods/DemoMap/Maps/L_ItemsCan.L_ItemsCan", function(w2)
            marker(w2, "Item", "DM_Item_Can", { 10, 10, 0 }, 0, { Item = 0, ItemName = str("GasCan") })
            marker(w2, "Item", "DM_Item_Revolver", { 20, 10, 0 }, 0, { Item = 0, ItemName = str("Revolver") })
        end)
        ITM.calls = {}
        dropClass("Item_Revolver_C") unloadable.Item_Revolver_C = true
        local okL = pcall(load, w, s)
        unloadable.Item_Revolver_C = nil
        local can = itemOf(w, "DM_Item_Can")
        ok(okL and can and can.Fuel == 100 and count("^OK WIRE item marker=DM_Item_Can ItemName=GasCan Item_GasCanster_C at .* Fuel=100$") == 1, "items: the gas can's Fuel is its full value", table.concat(lines("DM_Item_Can"), " | "))
        ok(count("^FAIL WIRE item marker=DM_Item_Revolver Revolver: class /Game/Gameplay/Items/Item_Revolver%.Item_Revolver_C did not load %(not found%); skipped$") == 1 and count("^FAIL") == 1, "items: a class that doesn't load is one FAIL line, the rest wired", table.concat(lines("^FAIL"), " | "))
        ok(ofClass(w, "Item_Shotgun_C") == 1 and ofClass(w, "Item_Revolver_C") == 0, "items: the others spawned")
        MS.preload()
    end
    -- 40 items per zone: every one spawns (the 256 markers cap is the existing WIRE failure)
    do
        local w, s = itemLevel("/Game/Mods/DemoMap/Maps/L_Items40.L_Items40", function(w2)
            for i = 1, 8 do marker(w2, "Item", "DM_Z_Shotgun_" .. i, { i * 10, 500, 0 }, 0, { Item = 0, ItemName = str("Shotgun") }) end
            for i = 1, 32 do marker(w2, "Item", "DM_Z_Buckshot_" .. i, { i * 10, 600, 0 }, 0, { Item = 0, ItemName = str("Buckshot") }) end
        end)
        ITM.calls = {}
        local okL = pcall(load, w, s)
        ok(okL and count("^FAIL") == 0 and ofClass(w, "Item_Shotgun_C") == 9 and ofClass(w, "item_buckshot_C") == 33, "items: 8 Shotguns and 32 Buckshot per zone all spawn", table.concat(lines("^FAIL"), " | "))
        ok(#ITM.calls == 9, "items: one Ammo call per Shotgun", #ITM.calls)
    end
    -- a client spawns nothing
    do
        local w, s = itemLevel("/Game/Mods/DemoMap/Maps/L_ItemsClient.L_ItemsClient")
        NET.server, NET.standalone = false, false
        local okL = pcall(load, w, s)
        NET.server, NET.standalone = true, false
        ok(okL and ofClass(w, "Item_Shotgun_C") == 0 and count("^OK WIRE item") == 0 and count("^FAIL") == 0, "items: a client spawns nothing")
    end
end

-- bad intel values: an empty area, a bad id, a duplicate id; the computer without a landing
local w6, s6 = demoLevel("/Game/Mods/DemoMap/Maps/L_Bad2.L_Bad2")
marker(w6, "Intel", "DM_Intel_X1", { 0, 0, 0 }, 0, { AreaName = str(""), UniqueIdentifier = str("X1") })
marker(w6, "Intel", "DM_Intel_X2", { 0, 0, 0 }, 0, { AreaName = str("Demo North"), UniqueIdentifier = str("bad id!") })
marker(w6, "Intel", "DM_Intel_X3", { 0, 0, 0 }, 0, { AreaName = str("Demo North"), UniqueIdentifier = str("DemoIntelSouth") })
objects["/Game/Mods/DemoMap/Maps/L_Bad2.L_Bad2:PersistentLevel.DM_Computer"].Landing = nil
load(w6, s6)
ok(count("^FAIL WIRE intel marker=DM_Intel_X1: AreaName empty") == 1 and count("^FAIL WIRE intel marker=DM_Intel_X2: UniqueIdentifier characters outside") == 1, "bad intel: empty area, bad id")
ok(count('already used by') == 1 and count('^OK WIRE intel BP_CM_V4_C ') == 2, "bad intel: a duplicate id skipped, the good two wired")
ok(count("^FAIL WIRE BP_Radio_C marker=DM_Computer: no Landing set; skipped") == 1, "bad computer: no Landing")
ok(count("^FAIL WIRE BP_GeneratorGameplayNew_C marker=DM_Generator: Equipment%[1%] %(Computer marker") == 1, "bad computer: the generator listing it is skipped too")

-- ---------------------------------------------------------------- few starts / Corrective counts: one FAIL line, otherwise as usual
for _, c in ipairs({ { 19, 1, "19 PlayerStarts %(need 20%+%)" }, { 24, 0, "0 Corrective" }, { 24, 2, "2 Corrective" } }) do
    local w, s = demoLevel(string.format("/Game/Mods/DemoMap/Maps/L_S%d_%d.L_S%d_%d", c[1], c[2], c[1], c[2]), { starts = c[1], corrective = c[2] })
    load(w, s)
    ok(count("^FAIL") == 1 and count("^FAIL WIRE PlayerStarts: .*" .. c[3]) == 1, "starts " .. c[1] .. "/" .. c[2] .. ": one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(count("^OK WIRE GameStartService_C at .* x " .. c[1] .. " PlayerStarts") == 1 and count("^OK WIRE 8 EnemyWaypointActor_C") == 1, "starts " .. c[1] .. "/" .. c[2] .. ": otherwise wired as usual")
end

-- more PlayerStarts than the cap: the arrays stop at the cap, the overflow is reported
do
    local cap = MS.LIMIT.starts
    MS.LIMIT.starts = 22
    local w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_Cap.L_Cap")
    load(w, s)
    MS.LIMIT.starts = cap
    local svc = objects[MS.state().service]
    ok(count("^FAIL WIRE PlayerStarts: .*more than 22 PlayerStarts") == 1, "starts cap: the overflow is one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(svc and svc.BaseCampStarts:GetArrayNum() <= 22, "starts cap: the arrays stop at the cap", svc and svc.BaseCampStarts:GetArrayNum())
end

-- core story 40: two start zones through the fake service: all ten arrays = the picked zone's starts
do
    local pick = MS.pick
    for _, want in ipairs({ 1, 2 }) do
        MS.pick = function() return want end
        local w, s = demoLevel(string.format("/Game/Mods/DemoMap/Maps/L_Zones%d.L_Zones%d", want, want), { starts = 42, tag = function(i)
            if i <= 20 then return "Zone1" elseif i <= 40 then return "zone2" else return "None" end end })
        load(w, s)
        local svc = objects[MS.state().service]
        ok(count("^FAIL") == 0, "zones " .. want .. ": no FAIL line", table.concat(lines("^FAIL"), " | "))
        ok(count("^OK WIRE GameStartService_C at %(%-4200,0,0%), 2 start zones %(Zone1 x20, Zone2 x20%), picked Zone" .. want
            .. ": 10 %*Starts arrays x 20 PlayerStarts %(1 Corrective lobby start left out, 2 untagged left out%); the nuke flight") == 1,
            "zones " .. want .. ": the OK line names both zones and the pick", table.concat(lines("WIRE GameStartService_C"), " | "))
        local first = want == 1 and "PS_01" or "PS_21"
        local good = svc ~= nil
        for _, prop in ipairs(MS.STARTS) do
            local a = svc and svc[prop]
            if not (a and a:GetArrayNum() == 20 and a[1].__meta.GetFName():ToString() == first) then good = false end
            for _, ps in ipairs(a or {}) do
                if MS.startTag(ps.PlayerStartTag:ToString()) ~= want then good = false end
            end
        end
        ok(good, "zones " .. want .. ": all ten arrays hold the picked zone's 20, name-sorted")
    end
    -- a zoned level with a too-small zone and a bad tag: one FAIL line, still filled
    MS.pick = function() return 1 end
    local w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_ZonesBad.L_ZonesBad", { starts = 29, tag = function(i)
        if i <= 20 then return "Zone1" elseif i <= 28 then return "Zone2" else return "ZoneX" end end })
    load(w, s)
    ok(count("^FAIL") == 1 and count("^FAIL WIRE PlayerStarts: start zone tag not Zone<n> .*PS_29 %(ZoneX%), Zone2: 8 PlayerStarts %(need 20%+%); 20 go into") == 1,
        "zones bad: one FAIL line with the bad tag and the small zone", table.concat(lines("^FAIL"), " | "))
    ok(count("^OK WIRE GameStartService_C at .*, 2 start zones %(Zone1 x20, Zone2 x8%), picked Zone1:") == 1, "zones bad: still filled")
    MS.pick = pick
end

-- a position that is off: FAIL POS
local w7, s7 = demoLevel("/Game/Mods/DemoMap/Maps/L_Off.L_Off")
spawnOffset = 5
load(w7, s7)
spawnOffset = nil
ok(count("^FAIL POS GameStartService_C marker=DM_Start distance=5%.000 yaw=0%.000") == 1 and count("^OK POS ") == 0, "position: an object off its marker fails its check")

-- ---------------------------------------------------------------- the host gate
for _, net in ipairs({ { false, false, "client" }, { true, true, "standalone" } }) do
    NET.server, NET.standalone = net[1], net[2]
    local w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_" .. net[3] .. ".L_" .. net[3])
    spawnedCount = 0
    load(w, s)
    ok(spawnedCount == 0 and count("WIRE") == 0, net[3] .. ": nothing spawned, no WIRE line", spawnedCount)
    ok(count("isHost=false") >= 1, net[3] .. ": isHost=false logged")
end
NET.server, NET.standalone = true, false

-- a second Start marker: one FAIL line, one setup
local w8, s8 = demoLevel("/Game/Mods/DemoMap/Maps/L_Two.L_Two")
local s8b = marker(w8, "Start", "DM_Start_B", { 0, 0, 0 })
spawnedCount = 0
logs = {}
MS.onInitGameState()
MS.onStartBeginPlay(s8)
local afterFirst = spawnedCount
MS.onStartBeginPlay(s8b)
MS.onStartBeginPlay(s8) -- a doubled callback
ok(spawnedCount == afterFirst and count("a second Start marker") == 1, "two start markers: one setup, one FAIL for the other, a doubled callback silent")

-- ---------------------------------------------------------------- stock map, failed travel, a missed BeginPlay
local stock = newWorld("/Game/Maps/SmallMap.SmallMap")
place(stock, "PS_1", "/Script/Engine.PlayerStart", { 0, 0, 0 }, 0, { PlayerStartTag = str("None") })
spawnedCount = 0
load(stock, nil)
ok(spawnedCount == 0 and count("WIRE") == 0 and count("ORDER") == 0, "stock map: nothing spawned, no WIRE or ORDER")
-- (story 9: besides the signal's own line when it changes to none)
ok(count("^DEBUG") <= 1 and count("^[^DW]") - count("^MAPSETUP signal none$") == 0 and count("^MAPSETUP signal none$") <= 1, "stock map: one DEBUG line at most", table.concat(logs, " | "))
ok(MS.signal() == "none", "stock map: the signal is none", MS.signal())

logs = {}
local okNil, errNil = pcall(MS.onLoadMap, nil)
ok(okNil and #logs == 1 and logs[1]:find("no world", 1, true), "failed travel: one line, return", errNil or logs[1])
logs = {}
MS.onLoadMap(INVALID)
ok(#logs == 1, "failed travel: an invalid world is one line too")

local w9 = demoLevel("/Game/Mods/DemoMap/Maps/L_Missed.L_Missed")
load(w9, nil)
ok(count("^FAIL WIRE the start marker's BeginPlay never ran") == 1 and count("^OK WIRE GameStartService_C") == 1, "missed BeginPlay: one FAIL line, then set up after the map load")
ok(MS.signal() == "failed 1 /Game/Mods/DemoMap/Maps/L_Missed.L_Missed", "missed BeginPlay: the signal is failed 1 <world>", MS.signal())

-- the hook bodies: a throwing callback inside the registered hook stays inside it
local okH = pcall(hooks[1].fn, { get = function() error("boom") end })
ok(okH, "hooks: a failing body doesn't escape")

-- ================================================================ story 6: objectives fill, traitor mirror, client Area Name, cabin sound
NET.server, NET.standalone = true, false
local function tick(n) for _ = 1, (n or 1) do MS.tick() end end

-- ---------------------------------------------------------------- pure: text derivation, describe parsing, client area
ok(MS.taskText("DemoIntelNorth") == "Recover the classified material: Demo Intel North", "text: derived from the id as the demo", MS.taskText("DemoIntelNorth"))
ok(MS.taskText("DemoIntelNorth", "") == "Recover the classified material: Demo Intel North", "text: an empty TaskText is derived")
ok(MS.taskText("X", "Find the red folder") == "Find the red folder", "text: TaskText used when set")
ok(MS.taskText("abc_def.9") == "Recover the classified material: abc_def.9", "text: nothing to split")
do
    local d = MS.parseDescribe("manager\t1\t0\t1\tDemo North\textra\ntask\t0\t0\t1\tDemoIntelNorth\tSome text\t0\tImp text\tmore\nother\tline")
    ok(d and d.objectives == 1 and d.selected == 0 and d.rep == true and d.area == "Demo North", "describe: manager line (extra fields ignored)")
    ok(d and #d.tasks == 1 and d.tasks[1].state == true and d.tasks[1].id == "DemoIntelNorth" and d.tasks[1].text == "Some text" and d.tasks[1].tstate == false and d.tasks[1].ttext == "Imp text", "describe: task line (extra fields, other line kinds ignored)")
    local e = MS.parseDescribe("manager\t0\t0\t1\t")
    ok(e and e.objectives == 0 and #e.tasks == 0 and e.area == "", "describe: an empty manager")
    ok(MS.parseDescribe("nonsense") == nil and MS.parseDescribe(nil) == nil and MS.parseDescribe("manager\t1\t0\t1\ta\ntask\tx") == nil, "describe: malformed text refused")
    local many = { "manager\t1\t0\t1\tA" }
    for i = 1, 70 do many[#many + 1] = string.format("task\t0\t%d\t0\tid%d\tt\t0\tt", i - 1, i) end
    local capT = MS.LIMIT.tasks
    MS.LIMIT.tasks = 64
    local m = MS.parseDescribe(table.concat(many, "\n"))
    MS.LIMIT.tasks = capT
    ok(m and m.over == true and #m.tasks == 64, "describe: at most the cap (64 here) tasks read", m and #m.tasks)
end
do
    local idArea = { DemoIntelNorth = "Demo North", DemoIntelSouth = "Demo South", N2 = "Demo North" }
    local function d(ids, over) local t = {} for _, id in ipairs(ids) do t[#t + 1] = { id = id } end return { tasks = t, over = over } end
    ok(MS.areaFor(d({ "DemoIntelNorth", "N2" }), idArea) == "Demo North", "client area: ids of one area")
    local _, why = MS.areaFor(d({ string.rep("x", 65) }), idArea)
    ok(why and why:find("65 characters", 1, true), "client area: an oversized id refused", why)
    _, why = MS.areaFor(d({ "../../x" }), idArea)
    ok(why and why:find("outside", 1, true), "client area: bad characters refused", why)
    _, why = MS.areaFor(d({ "Unknown" }), idArea)
    ok(why and why:find("matches no Intel marker", 1, true), "client area: an unknown id refused", why)
    _, why = MS.areaFor(d({ "DemoIntelNorth", "DemoIntelSouth" }), idArea)
    ok(why and why:find("two areas", 1, true), "client area: ids of two areas refused", why)
    _, why = MS.areaFor(d({ "DemoIntelNorth" }, true), idArea)
    ok(why and why:find("more than " .. MS.LIMIT.tasks, 1, true), "client area: more than the cap of tasks refused", why)
    _, why = MS.areaFor(d({}), idArea)
    ok(why == "no tasks", "client area: no tasks")
    _, why = MS.areaFor(d({ "__index" }), idArea)
    ok(why and why:find("matches no Intel marker", 1, true), "client area: a metamethod-like id is only a key", why)
end

-- ---------------------------------------------------------------- host: the fill and its readback (solo)
local wf, sf = demoLevel("/Game/Mods/DemoMap/Maps/L_Fill.L_Fill")
-- a TaskText of its own on North, a bad one (257 characters) and a non-printable one on two extra markers
objects["/Game/Mods/DemoMap/Maps/L_Fill.L_Fill:PersistentLevel.DM_Intel_North"].TaskText = str("Find the red folder")
marker(wf, "Intel", "DM_Intel_Long", { 0, 0, 0 }, 0, { AreaName = str("Demo North"), UniqueIdentifier = str("LongText"), TaskText = str(string.rep("a", 257)) })
marker(wf, "Intel", "DM_Intel_Ctl", { 0, 0, 0 }, 0, { AreaName = str("Demo South"), UniqueIdentifier = str("CtlText"), TaskText = str("bad\ttext") })
local okFill, errFill = pcall(load, wf, sf)
ok(okFill, "fill: no Lua error escapes", errFill)
ok(count("^FAIL WIRE intel marker=DM_Intel_Long: TaskText 257 characters, cap 256; skipped") == 1, "fill: an oversized TaskText is one FAIL WIRE line", table.concat(lines("^FAIL"), " | "))
ok(count("^FAIL WIRE intel marker=DM_Intel_Ctl: TaskText not printable ASCII; skipped") == 1, "fill: a non-printable TaskText is one FAIL WIRE line")
ok(count("^FAIL") == 2, "fill: only those two FAIL lines", table.concat(lines("^FAIL"), " | "))
ok(count('^OBJECTIVES "Demo North" before the fill: objectives=0 selected=0') == 1 and count('^OBJECTIVES "Demo South" before the fill: objectives=0 selected=0') == 1, "fill: selected read before the fill is logged")
ok(count('^OK OBJECTIVES "Demo North" filled by Nucleus_SetObjectives: objectives=1 tasks=1 %(DemoIntelNorth%)') == 1, "fill: North filled, the skipped marker not in it")
ok(count('^OK OBJECTIVES "Demo South" filled by Nucleus_SetObjectives: objectives=1 tasks=1 %(DemoIntelSouth%)') == 1, "fill: South filled")
ok(count('^OK OBJECTIVES "Demo North" read back: objectives=1 selected=0 replicates=true area="Demo North" tasks=%[DemoIntelNorth State=false "Find the red folder" imposter "Find the red folder" TraitorState=false%]') == 1, "fill: North read back with its own TaskText as text and imposter text")
ok(count('^OK OBJECTIVES "Demo South" read back: .*DemoIntelSouth State=false "Recover the classified material: Demo Intel South" imposter "Recover the classified material: Demo Intel South"') == 1, "fill: South read back with the derived text")
ok(count("^OK OBJECTIVES") == 4 and #MS.state().filled == 2, "fill: one fill and one readback line per area; two managers registered for the mirror")
ok(count("^OK WIRE intel BP_CM_V4_C ") == 2, "fill: the skipped markers spawn no intel")

-- ---------------------------------------------------------------- the loop: registered from the LoadMap hook (main.lua calls MS.start)
loops = {}
ok(MS.start(wf) == true and #loops == 1 and loops[1].ms == 1000, "loop: registered at 1 s", #loops)
ok(MS.start(wf) == true and #loops == 1, "loop: start again registers nothing new")
logs = {}
loops[1].fn() -- the registered body runs M.tick under pcall
ok(count("TRAITOR") == 0, "mirror: nothing changed, no TRAITOR line")
ok(count("^OK CABIN sound A at %(%-28%.12,%-1452%.65,45578%.62%): /Engine/Transient%.AudioComponent_%d+ %(helicopter%-loop1, ATT_Footstep%)") == 1
    and count("^OK CABIN sound B at %(%-28%.12,489%.37,45752%.87%): ") == 1, "cabin: two sounds at the Corrective start + the stock offsets", table.concat(logs, " | "))
ok(#sounds == 2 and sounds[1].wave.__meta.__path == "/Game/Sounds/helicopter-loop1.helicopter-loop1" and sounds[1].att.__meta.__path == "/Game/RealFootsteps/ATT_Footstep.ATT_Footstep", "cabin: the game's wave and attenuation")
ok(sounds[1].ctx.__meta.__path:find("Lobby_1", 1, true) ~= nil, "cabin: the Corrective start is the world context")
tick(5)
ok(#sounds == 2 and count("CABIN") == 2, "cabin: once per world")

-- a pickup on the host: TraitorState follows within a tick, one line per change
logs = {}
pickup("DemoIntelNorth")
tick()
ok(count('^OK TRAITOR "Demo North" task DemoIntelNorth State=true %-> TraitorState=true %(1 task%)') == 1 and count("TRAITOR") == 1, "mirror: the pickup is one OK TRAITOR line", table.concat(logs, " | "))
do local t = OBJ[MS.state().filled[2].path] or OBJ[MS.state().filled[1].path] ok(t ~= nil, "mirror: the filled managers are known") end
local calls = nativeCalls.traitor
tick(3)
ok(count("TRAITOR") == 1 and nativeCalls.traitor == calls, "mirror: no line or call once TraitorState matches")
-- a refused mirror: one FAIL line, not repeated each second
refuseTraitor = true
pickup("DemoIntelSouth")
tick(3)
refuseTraitor = false
ok(count('^FAIL TRAITOR "Demo South" task DemoIntelSouth State=true: Nucleus_SetTraitorTaskState: refused') == 1, "mirror: a refusal is one FAIL line", table.concat(lines("TRAITOR"), " | "))
-- only core's managers: a level manager with State ~= TraitorState gets no call
do
    local lm = place(wf, "ObjectiveManager_Stock", MGR_CLASS, { 0, 0, 0 })
    OBJ[lm.__meta.__path] = { tasks = { { id = "StockTask", text = "t", ttext = "", state = true, tstate = false } } }
    local before = nativeCalls.traitor
    logs = {}
    tick(2)
    ok(nativeCalls.traitor == before and count("StockTask") == 0, "mirror: a manager core didn't fill is never touched")
end
-- a manager that disappears: dropped once (no repeated lookup), one WARN line
do
    local f = MS.state().filled[1]
    kill(objects[f.path])
    logs = {}
    local before = nativeCalls.describe
    tick(3)
    ok(count("^WARN TRAITOR .*can't be read any more") == 1 and #MS.state().filled == 1, "mirror: a gone manager is dropped with one line", table.concat(logs, " | "))
    ok(nativeCalls.describe - before == 4, "mirror: the gone path is read once, then only the other (2 + 1 + 1)", nativeCalls.describe - before)
end

-- a refused fill: one FAIL line per area, the rest of the setup goes on
refuseSet = true
local wr, sr = demoLevel("/Game/Mods/DemoMap/Maps/L_Refuse.L_Refuse")
load(wr, sr)
refuseSet = false
ok(count('^FAIL OBJECTIVES "Demo North" fill refused: Nucleus_SetObjectives: refused') == 1 and count("^FAIL") == 2, "refused fill: one FAIL line per area", table.concat(lines("^FAIL"), " | "))
ok(count("^OK OBJECTIVES") == 0 and count("^OK WIRE AISpawner_C") == 1 and count("^OK WIRE BP_GeneratorGameplayNew_C") == 1, "refused fill: no OK OBJECTIVES, the rest wired")
ok(#MS.state().filled == 0, "refused fill: nothing for the mirror")

-- ---------------------------------------------------------------- cabin: no Corrective start, two, a wave that doesn't load
for _, c in ipairs({ 0, 2 }) do
    local w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_Cab" .. c .. ".L_Cab" .. c, { corrective = c })
    load(w, s)
    MS.start(w)
    logs = {}
    local before = #sounds
    tick(4)
    ok(#sounds == before and count("^FAIL CABIN sound: " .. c .. " Corrective lobby starts in the level %(need exactly 1%); no cabin sound in this world") == 1 and count("CABIN") == 1, "cabin: " .. c .. " Corrective starts is one line per world, no sound", table.concat(logs, " | "))
end
-- core story 40: a lowercase "corrective" tag is the lobby start (case-insensitive, as the game's FName ==), for the
-- arrays and the cabin sound alike
do
    local w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_CabLow.L_CabLow", { correctiveTag = "corrective" })
    load(w, s)
    ok(count("^FAIL") == 0 and count("^OK WIRE GameStartService_C at .* x 24 PlayerStarts %(1 Corrective lobby start left out%)") == 1, "lowercase corrective: the lobby start, left out of the arrays", table.concat(lines("^FAIL"), " | "))
    MS.start(w)
    logs = {}
    local before = #sounds
    tick(2)
    ok(#sounds == before + 2 and count("^OK CABIN sound A at ") == 1 and count("^FAIL CABIN") == 0, "lowercase corrective: the cabin sound plays", table.concat(logs, " | "))
end
do
    local w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_NoWave.L_NoWave")
    load(w, s)
    dropClass("helicopter-loop1") unloadable["helicopter-loop1"] = true
    logs = {}
    local before = #sounds
    tick(MS.CABIN_TRIES - 1)
    local early = count("CABIN")
    tick(5)
    unloadable["helicopter-loop1"] = nil
    ok(early == 0 and count("^FAIL CABIN sound: not resolved after 30 s %(wave /Game/Sounds/helicopter%-loop1=false") == 1 and count("CABIN") == 1 and #sounds == before, "cabin: retried for 30 s, then one FAIL line", table.concat(logs, " | "))
end

-- ---------------------------------------------------------------- client: Area Name from the replicated ids, cabin unjudged
NET.server, NET.standalone = false, false
local wc, scl = demoLevel("/Game/Mods/DemoMap/Maps/L_Client.L_Client")
load(wc, scl)
ok(MS.state().host == false and MS.start(wc) == true, "client: the loop runs on a client too")
local function clientManager(name, ids, raw)
    local m = place(wc, name, MGR_CLASS, { 0, 0, 0 })
    m["Area Name"] = FText("")
    if raw then RAW[m.__meta.__path] = raw
    elseif ids then
        local t = {}
        for _, id in ipairs(ids) do t[#t + 1] = { id = id, text = "x", ttext = "x", state = false, tstate = false } end
        OBJ[m.__meta.__path] = { tasks = t }
    end
    return m
end
soundFails = true
logs = {}
local traitorBefore = nativeCalls.traitor
local north = clientManager("ObjectiveManager_C_N", { "DemoIntelNorth" })
local south = clientManager("ObjectiveManager_C_S", nil) -- its Objectives hasn't arrived yet
tick()
soundFails = false
ok(north["Area Name"]:ToString() == "Demo North" and count('^OK AREANAME ObjectiveManager_C_N Area Name="Demo North" set locally %(replicated ""; tasks 1%)') == 1, "client: Area Name set from the local markers", table.concat(logs, " | "))
ok(south["Area Name"]:ToString() == "" and count("ObjectiveManager_C_S") == 0, "client: a manager whose Objectives hasn't arrived is left for later")
ok(count("^CABIN sound A at .*SpawnSoundAtLocation gave nil %(no audio device%?%) %(not judged on a client%)") == 1 and count("^FAIL CABIN") == 0, "client: a failed cabin sound is a plain line")
ok(count("TRAITOR") == 0 and nativeCalls.traitor == traitorBefore, "client: no traitor mirror on a client", nativeCalls.traitor - traitorBefore)
OBJ[south.__meta.__path] = { tasks = { { id = "DemoIntelSouth", text = "x", ttext = "x", state = false, tstate = false } } }
tick(3)
ok(south["Area Name"]:ToString() == "Demo South" and count("^OK AREANAME ObjectiveManager_C_S ") == 1 and count("^OK AREANAME") == 2, "client: set once it arrives, one line per manager")
do
    local before = nativeCalls.describe
    tick(3)
    ok(nativeCalls.describe == before, "client: no more reads once every local area is set")
end

-- a client goes back to the menu (a stock map) and loads the same demo world again: InitGameState runs only on the
-- server, so the stock map's LoadMap must reset the per-world state, or the second visit gets no cabin sound, no Area
-- Name, and its Start marker's BeginPlay is taken for a doubled callback
do
    local function clientLoad(world, start)
        logs = {}
        if start then MS.onStartBeginPlay(start) end
        MS.onLoadMap(world)
    end
    clientLoad(stock, nil)
    ok(MS.start(stock) == false and not MS.looping(), "client revisit: the stock map stops the loop")
    north["Area Name"] = FText("")
    south["Area Name"] = FText("")
    local s0 = #sounds
    clientLoad(wc, scl)
    ok(MS.state().started == true and MS.start(wc) == true, "client revisit: the demo world starts again")
    ok(count("second Start marker") == 0, "client revisit: the Start marker's BeginPlay isn't taken for a doubled callback", table.concat(logs, " | "))
    tick(3)
    ok(count("^OK CABIN sound A at ") == 1 and #sounds == s0 + 2, "client revisit: the cabin sound plays again", table.concat(lines("CABIN"), " | "))
    ok(count('^OK AREANAME ObjectiveManager_C_N Area Name="Demo North" set locally') == 1 and count('^OK AREANAME ObjectiveManager_C_S Area Name="Demo South" set locally') == 1,
        "client revisit: Area Name set again on both managers", table.concat(lines("AREANAME"), " | "))
end

-- a marker the host skips for its TaskText isn't counted on a client: the loop stops once the other areas are set
do
    local w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_ClientSkip.L_ClientSkip")
    marker(w, "Intel", "DM_Intel_West", { 0, 0, 0 }, 0, { AreaName = str("Demo West"), UniqueIdentifier = str("WestText"), TaskText = str(string.rep("a", 257)) })
    load(w, s)
    MS.start(w)
    wc = w
    clientManager("ObjectiveManager_C_N2", { "DemoIntelNorth" })
    clientManager("ObjectiveManager_C_S2", { "DemoIntelSouth" })
    tick(2)
    local realFind, looks = FindAllOf, 0
    FindAllOf = function(n, ...) if n == "ObjectiveManager_C" then looks = looks + 1 end return realFind(n, ...) end
    tick(3)
    FindAllOf = realFind
    ok(count("^OK AREANAME") == 2 and looks == 0, "client: an area the host skips (bad TaskText) isn't waited for", looks)
end

-- hostile replicated ids: each manager left alone, one FAIL line, no Lua error
local wh, sh = demoLevel("/Game/Mods/DemoMap/Maps/L_Hostile.L_Hostile")
load(wh, sh)
MS.start(wh)
wc = wh
local hostile = {
    { "H_Long", nil, "manager\t1\t0\t1\t\ntask\t0\t0\t0\t" .. string.rep("A", 200) .. "\tx\t0\tx", "200 characters, cap 64" },
    { "H_Chars", nil, "manager\t1\t0\t1\t\ntask\t0\t0\t0\t../../Game/x\tx\t0\tx", "characters outside" },
    { "H_Unknown", { "NoSuchIntel" }, nil, "matches no Intel marker" },
    { "H_Two", { "DemoIntelNorth", "DemoIntelSouth" }, nil, "two areas" },
}
do
    local many = { "manager\t1\t0\t1\t" }
    for i = 1, 100 do many[#many + 1] = "task\t0\t" .. (i - 1) .. "\t0\tDemoIntelNorth\tx\t0\tx" end
    hostile[#hostile + 1] = { "H_Many", nil, table.concat(many, "\n"), "more than 64 tasks" }
end
local hm = {}
logs = {}
for _, h in ipairs(hostile) do hm[h[1]] = clientManager(h[1], h[2], h[3]) end
local capTasks = MS.LIMIT.tasks
MS.LIMIT.tasks = 64
local okH2, errH2 = pcall(tick, 3)
MS.LIMIT.tasks = capTasks
ok(okH2, "hostile ids: no Lua error escapes", errH2)
for _, h in ipairs(hostile) do
    ok(count("^FAIL AREANAME " .. h[1] .. ": .*" .. h[4]:gsub("%p", "%%%0") .. ".*; left alone") == 1 and hm[h[1]]["Area Name"]:ToString() == "", "hostile ids: " .. h[1] .. " left alone, one FAIL line", table.concat(lines(h[1]), " | "))
end
ok(count("^OK AREANAME") == 0, "hostile ids: nothing set")
NET.server, NET.standalone = true, false

-- ---------------------------------------------------------------- stock map: the loop stops, no line of these kinds
do
    load(stock, nil)
    local c0 = cancelled
    ok(MS.start(stock) == false and cancelled == c0 + 1 and not MS.looping(), "stock map: the loop is cancelled")
    logs = {}
    tick(3)
    ok(#logs == 0, "stock map: no OBJECTIVES, TRAITOR, AREANAME or CABIN line", table.concat(logs, " | "))
    ok(MS.start(stock) == false and cancelled == c0 + 1, "stock map: stop is idempotent")
end

-- a loop part that throws: one FAIL line per part and world
do
    local w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_Throw.L_Throw")
    load(w, s)
    MS.start(w)
    local realFind = FindAllOf
    FindAllOf = function() error("boom") end
    logs = {}
    local okT = pcall(tick, 3)
    FindAllOf = realFind
    ok(okT and count("^FAIL CABIN loop part threw: ") == 1, "loop: a throwing part is one FAIL line", table.concat(logs, " | "))
    MS.stop()
    ok(not MS.looping(), "loop: stop cancels it")
end

-- the loop follows the LoadMap's world: none (travel failed) or another world's stops it
do
    local w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_World.L_World")
    load(w, s)
    ok(MS.start(w) == true and MS.looping(), "loop: started for the world that holds the Start marker")
    local c0 = cancelled
    ok(MS.start(nil) == false and not MS.looping() and cancelled == c0 + 1, "loop: a LoadMap without a world stops it")
    ok(MS.start(stock) == false and not MS.looping(), "loop: another world stops it")
end

-- the fill natives missing (native part without them): one FAIL line per area, the rest goes on; no mirror
do
    local realSet, realTraitor = Nucleus_SetObjectives, Nucleus_SetTraitorTaskState
    Nucleus_SetObjectives = nil
    local w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_NoNative.L_NoNative")
    local okN, errN = pcall(load, w, s)
    Nucleus_SetObjectives = realSet
    ok(okN, "missing native: no Lua error escapes", errN)
    ok(count('^FAIL OBJECTIVES "Demo North": Nucleus_SetObjectives is missing %(native part%); no tasks filled') == 1 and count("^FAIL") == 2, "missing native: one FAIL OBJECTIVES line per area", table.concat(lines("^FAIL"), " | "))
    ok(count("^OK WIRE AISpawner_C") == 1 and count("^OK WIRE intel BP_CM_V4_C ") == 2 and #MS.state().filled == 0, "missing native: the rest of the setup goes on")
    -- the mirror native missing: one FAIL TRAITOR line per world, no call
    local w2, s2 = demoLevel("/Game/Mods/DemoMap/Maps/L_NoTraitor.L_NoTraitor")
    load(w2, s2)
    MS.start(w2)
    Nucleus_SetTraitorTaskState = nil
    logs = {}
    pickup("DemoIntelNorth")
    tick(3)
    Nucleus_SetTraitorTaskState = realTraitor
    ok(count("^FAIL TRAITOR Nucleus_SetTraitorTaskState is missing") == 1 and count("TRAITOR") == 1, "missing native: one FAIL TRAITOR line per world", table.concat(logs, " | "))
end

-- a readback that differs from the fill: one FAIL OBJECTIVES line, the manager still mirrored
do
    local realD = Nucleus_DescribeObjectives
    Nucleus_DescribeObjectives = function(p)
        local t = realD(p)
        -- after the fill, the imposter's TraitorState reads true (field 7 of each task line)
        if OBJ[p] then return (t:gsub("(\ntask\t[^\t]*\t[^\t]*\t[^\t]*\t[^\t]*\t[^\t]*\t)0", "%11")) end
        return t
    end
    local w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_Mismatch.L_Mismatch")
    load(w, s)
    Nucleus_DescribeObjectives = realD
    ok(count('^FAIL OBJECTIVES "Demo North" read back: task 1 reads') == 1 and count('^FAIL OBJECTIVES "Demo South" read back: task 1 reads') == 1, "readback mismatch: one FAIL OBJECTIVES line per area", table.concat(lines("OBJECTIVES"), " | "))
    ok(count("^OK OBJECTIVES .* filled by") == 2 and #MS.state().filled == 2, "readback mismatch: the fill stands, the managers are mirrored")
end

-- ================================================================ story 8: the sky (LoadMap phase only)
NET.server, NET.standalone = true, false
SKY.calls = 0
local SKYLINE = "^OK WIRE Ultra_Dynamic_Sky_C at the sky marker: StartHour=10 Time of Day=1000 bReplicates=true Animate Time of Day=false Time Speed=0$"
local function skyLoad(path, opts)
    local w, s = demoLevel(path, opts)
    local before
    local okL, errL = pcall(load, w, s, { beforeLoadMap = function() before = ofClass(w, "Ultra_Dynamic_Sky_C") end })
    return w, okL, errL, before
end

-- the happy path: nothing at BeginPlay (not deferred either), one sky after the map load, its line and position check
-- (grounded by the game on a floor: hit + 90 Z, as in demo-solo)
do
    SKY.groundDz = 90
    local w, okL, errL, before = skyLoad("/Game/Mods/DemoMap/Maps/L_Sky.L_Sky")
    SKY.groundDz = 0
    ok(okL, "sky: no Lua error escapes", errL)
    ok(before == 0, "sky: nothing spawned during the Start marker's BeginPlay (class resident)", before)
    ok(count("everything spawned") == 1 and count("deferred") == 0, "sky: the BeginPlay phase neither spawns nor defers it", table.concat(lines("MAPSETUP"), " | "))
    ok(count("^FAIL") == 0, "sky: no FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, "Ultra_Dynamic_Sky_C") == 1, "sky: exactly one sky after the map load")
    ok(count(SKYLINE) == 1, "sky: the WIRE line", table.concat(lines("Sky"), " | "))
    ok(count("^OK POS Ultra_Dynamic_Sky_C marker=DM_Sky grounded dz=90%.000 yaw=0%.000$") == 1, "sky: the grounded position check, yaw 0 (the marker is turned 30 degrees)", table.concat(lines("POS Ultra"), " | "))
    ok(count("^OK POS Ultra_Dynamic_Sky_C .*distance=") == 0, "sky: no 0-distance check for the sky")
    ok(SKY.calls == 1, "sky: one Update Replicated Time", SKY.calls)
    local sp = MS.state().spawned["/Game/Mods/DemoMap/Maps/L_Sky.L_Sky:PersistentLevel.DM_Sky"]
    local sky = sp and objects[sp]
    ok(type(sp) == "string" and sky and sky["Time of Day"] == 1000, "sky: W.spawned keeps the sky's path; Time of Day = StartHour * 100")
    ok(sky and sky["Animate Time of Day"] == false and sky["Time Speed"] == 0.0, "sky: Time Speed and Animate Time of Day not touched")
    ok(count("^OK WIRE ") == count("^OK POS ") + 1, "sky: every OK WIRE has an OK POS (but the waypoint count line)", count("^OK WIRE ") .. "/" .. count("^OK POS "))
    -- a doubled LoadMap for the same world: still one sky, no second line
    local c0 = SKY.calls
    MS.onLoadMap(w)
    MS.onLoadMap(w)
    ok(ofClass(w, "Ultra_Dynamic_Sky_C") == 1 and count(SKYLINE) == 1 and SKY.calls == c0, "sky: a doubled LoadMap spawns no second sky")
end

-- grounding: the sky read back at the marker's Z, +90, +140 passes; +141, -61 or X off by 1 is one FAIL POS line (the
-- sky stays, its WIRE line stands, core never moves it)
for i, c in ipairs({
    { "marker Z", 0, 0, true, "0%.000" }, { "+90", 90, 0, true, "90%.000" }, { "+140", 140, 0, true, "140%.000" }, { "-60", -60, 0, true, "%-60%.000" },
    { "+141", 141, 0, false, "141%.000" }, { "-61", -61, 0, false, "%-61%.000" }, { "X off by 1", 90, 1, false, "90%.000" },
}) do
    SKY.groundDz, SKY.groundDx = c[2], c[3]
    local w, okL, errL = skyLoad("/Game/Mods/DemoMap/Maps/L_SkyGround" .. i .. ".L_SkyGround" .. i)
    SKY.groundDz, SKY.groundDx = 0, 0
    ok(okL, "grounding " .. c[1] .. ": no Lua error escapes", errL)
    local want = (c[4] and "^OK" or "^FAIL") .. " POS Ultra_Dynamic_Sky_C marker=DM_Sky grounded dz=" .. c[5] .. " yaw=0%.000"
    ok(count(want) == 1 and count("^FAIL") == (c[4] and 0 or 1), "grounding " .. c[1] .. ": " .. (c[4] and "OK POS" or "one FAIL POS line"), table.concat(lines("POS Ultra"), " | "))
    ok(ofClass(w, "Ultra_Dynamic_Sky_C") == 1 and count(SKYLINE) == 1, "grounding " .. c[1] .. ": one sky, its WIRE line")
end
-- an unreadable position or yaw: one FAIL POS line, no Lua error
do
    logs = {}
    local okG, g = pcall(MS.groundedCheck, nil, 0, { X = 0, Y = 0, Z = 0 }, "Ultra_Dynamic_Sky_C", "DM_Sky")
    local okH, h = pcall(MS.groundedCheck, { X = 0, Y = 0, Z = 90 }, nil, { X = 0, Y = 0, Z = 0 }, "Ultra_Dynamic_Sky_C", "DM_Sky")
    ok(okG and okH and g == false and h == false and count("^FAIL POS Ultra_Dynamic_Sky_C marker=DM_Sky: unreadable$") == 2, "grounding: an unreadable read-back is one FAIL POS line each", table.concat(logs, " | "))
    local okY, y = pcall(MS.groundedCheck, { X = 0, Y = 0, Z = 90 }, 30, { X = 0, Y = 0, Z = 0 }, "Ultra_Dynamic_Sky_C", "DM_Sky")
    ok(okY and y == false and count("^FAIL POS Ultra_Dynamic_Sky_C marker=DM_Sky grounded dz=90%.000 yaw=30%.000") == 1, "grounding: a turned sky fails")
end

-- the level already has a sky: one OK line, nothing spawned, no time set, whatever its Sky markers
for _, c in ipairs({ { 1, "one Sky marker" }, { 0, "no Sky marker" }, { 2, "two Sky markers" } }) do
    local w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_HasSky" .. c[1] .. ".L_HasSky" .. c[1], { skies = c[1] })
    local own = place(w, "LevelSky", SHORT.Ultra_Dynamic_Sky_C, { 0, 0, 0 }, 0, { ["Time of Day"] = 2200 })
    local calls = SKY.calls
    load(w, s)
    ok(count("^OK WIRE sky: the level already has Ultra_Dynamic_Sky_C " .. own.__meta.__path:gsub("%p", "%%%0") .. "; not spawning another$") == 1 and count("^FAIL") == 0,
        "already a sky (" .. c[2] .. "): one OK line, no FAIL", table.concat(lines("sky"), " | "))
    ok(ofClass(w, "Ultra_Dynamic_Sky_C") == 1 and own["Time of Day"] == 2200 and SKY.calls == calls, "already a sky (" .. c[2] .. "): nothing spawned, its time untouched")
end
-- a sky in another world doesn't count
do
    local other = newWorld("/Game/Maps/Other.Other")
    local stray = place(other, "OtherSky", SHORT.Ultra_Dynamic_Sky_C, { 0, 0, 0 })
    local w = skyLoad("/Game/Mods/DemoMap/Maps/L_OtherSky.L_OtherSky")
    ok(ofClass(w, "Ultra_Dynamic_Sky_C") == 1 and count(SKYLINE) == 1, "sky: another world's sky doesn't count")
    kill(stray)
end

-- ================================================================ map service story 27: the look (fog, weather, sky)
do
    local function lookLevel(path, fields, extra)
        local w, s = demoLevel(path)
        if fields then marker(w, "Weather", "DM_Weather", { 100, 0, 0 }, 0, fields) end
        if extra then extra(w) end
        return w, s
    end
    local function actor(w, cls)
        local found
        for _, o in pairs(objects) do
            if type(o) == "table" and o.__meta and o.__meta.__path and o.__meta.__path:find(w.__meta.__path .. ":PersistentLevel." .. cls .. "_", 1, true) and isAlive(o) then found = o end
        end
        return found
    end
    -- no Weather marker: Tower Island's values; one weather, one OK LOOK line each, the sky's Time Speed left to the game
    local w, s = lookLevel("/Game/Mods/DemoMap/Maps/L_Look0.L_Look0")
    WEATHER.restarts = 0
    load(w, s)
    local sky, wea = actor(w, "Ultra_Dynamic_Sky_C"), actor(w, "Ultra_Dynamic_Weather_C")
    ok(sky and wea and ofClass(w, "Ultra_Dynamic_Weather_C") == 1, "look: one sky and one weather after the map load", table.concat(lines("LOOK"), " | "))
    ok(wea.Fog == 5.8 and wea["Fog - Manual Override"] == true and wea["Cloud Coverage"] == 5 and wea["Cloud Coverage - Manual Override"] == true
        and wea["Snow Depth"] == 27 and wea.Season == 2.857 and wea["Season Mode"] == 1 and wea["Random Weather Variation"] == 3 and wea["Begin Play Weather is Random"] == true, "look: the weather has Tower Island's values")
    ok(wea["Snow Wind Velocity"] == 3000 and wea["Snow Flakes Alpha"] == 3 and wea["Spawn Lightning Flashes"] == false and wea["Enable Screen Droplets"] == true, "look: the weather's fixed values")
    ok(sky.Fog == 5.8 and sky["Base Fog Density"] == 0.0048 and sky["Use Volumetric Fog"] == true and sky["Volumetric Fog Distance"] == 9000 and sky["Cloud Coverage"] == 5
        and sky["Sky Light Mode"] == 2 and sky["Day Length"] == 10 and sky["Real Time Capture"] == false, "look: the sky has Tower Island's values")
    ok(sky["Time Speed"] == 0.0, "look: without a Weather marker the sky's Time Speed stays the game's", sky["Time Speed"])
    ok(WEATHER.restarts == 1, "look: random weather restarted once on the host", WEATHER.restarts)
    local winter = wea["Weather Type Probabilities (Winter)"].entries
    ok(winter[1].val == 2 and winter[2].val == 0 and winter[3].val == 2 and winter[4].val == 0, "look: the probabilities are Tower Island's (unlisted presets 0)", winter[1].val .. "," .. winter[2].val .. "," .. winter[3].val .. "," .. winter[4].val)
    ok(count("^OK LOOK Ultra_Dynamic_Sky_C host: Fog=5.8 ") == 1 and count("^OK LOOK Ultra_Dynamic_Weather_C host: Fog=5.8 ") == 1 and count("^FAIL") == 0 and count("^WARN") == 0,
        "look: one OK LOOK line per actor, nothing else", table.concat(lines("LOOK"), " | "))
    ok(count("^OK WIRE Ultra_Dynamic_Weather_C beside the sky marker: bReplicates=true bAlwaysRelevant=true$") == 1 and count("^OK POS Ultra_Dynamic_Weather_C marker=DM_Sky grounded dz=0%.000 yaw=0%.000$") == 1,
        "look: the weather's WIRE and POS lines", table.concat(lines("Weather"), " | "))
    -- a doubled LoadMap spawns nothing more
    MS.onLoadMap(w)
    ok(ofClass(w, "Ultra_Dynamic_Weather_C") == 1, "look: a doubled LoadMap spawns no second weather")

    -- the marker's settings, all six
    w, s = lookLevel("/Game/Mods/DemoMap/Maps/L_Look1.L_Look1", { Fog = 8.1, CloudCoverage = 2, SnowDepth = 0, RandomWeather = false, Season = 1, TimeSpeed = 3 })
    WEATHER.restarts = 0
    load(w, s)
    sky, wea = actor(w, "Ultra_Dynamic_Sky_C"), actor(w, "Ultra_Dynamic_Weather_C")
    ok(wea.Fog == 8.1 and wea["Cloud Coverage"] == 2 and wea["Snow Depth"] == 0 and wea.Season == 1 and wea["Random Weather Variation"] == 0 and wea["Begin Play Weather is Random"] == false,
        "look: the marker's settings reach the weather", table.concat(lines("LOOK"), " | "))
    ok(sky.Fog == 8.1 and sky["Cloud Coverage"] == 2 and sky["Time Speed"] == 3, "look: the marker's settings reach the sky (Time Speed too: the level has a marker)")
    ok(WEATHER.restarts == 0 and count("^FAIL") == 0, "look: random weather off: no restart", WEATHER.restarts)
    -- edges are accepted
    w, s = lookLevel("/Game/Mods/DemoMap/Maps/L_Look2.L_Look2", { Fog = 0, CloudCoverage = 10, SnowDepth = 100, Season = 4, TimeSpeed = 10 })
    load(w, s)
    ok(count("^FAIL") == 0 and actor(w, "Ultra_Dynamic_Weather_C").Fog == 0, "look: the range edges are accepted", table.concat(lines("^FAIL"), " | "))

    -- bad values: one FAIL LOOK line, that setting's default, the others kept
    local BAD = {
        { "Fog", 10.01 }, { "Fog", -0.1 }, { "Fog", 0 / 0 }, { "Fog", math.huge }, { "Fog", "8" }, { "Fog", true }, { "Fog", {} },
        { "CloudCoverage", 11 }, { "CloudCoverage", -1 }, { "CloudCoverage", "x" }, { "SnowDepth", 100.5 }, { "SnowDepth", -3 }, { "SnowDepth", 0 / 0 },
        { "RandomWeather", 1 }, { "RandomWeather", "true" }, { "Season", 4.01 }, { "Season", -0.5 }, { "Season", false }, { "TimeSpeed", 10.5 }, { "TimeSpeed", -1 }, { "TimeSpeed", "fast" },
    }
    local DEF = { Fog = 5.8, CloudCoverage = 5, SnowDepth = 27, RandomWeather = true, Season = 2.857, TimeSpeed = 1.5 }
    local PROP = { Fog = "Fog", CloudCoverage = "Cloud Coverage", SnowDepth = "Snow Depth", Season = "Season" }
    for i, b in ipairs(BAD) do
        local f = { Fog = 8.1, CloudCoverage = 2, SnowDepth = 10, RandomWeather = false, Season = 1, TimeSpeed = 3 }
        f[b[1]] = b[2]
        w, s = lookLevel("/Game/Mods/DemoMap/Maps/L_LookBad" .. i .. ".L_LookBad" .. i, f)
        load(w, s)
        local fails = lines("^FAIL")
        wea = actor(w, "Ultra_Dynamic_Weather_C")
        ok(#fails == 1 and fails[1]:find("^FAIL LOOK Weather marker=DM_Weather: " .. b[1] .. " .-; using " .. (tostring(DEF[b[1]]):gsub("%p", "%%%0")) .. "$") ~= nil and wea ~= nil,
            "look bad " .. b[1] .. " = " .. tostring(b[2]) .. ": one FAIL LOOK line, that setting defaults", table.concat(fails, " | "))
        local expect = { Fog = f.Fog, CloudCoverage = f.CloudCoverage, SnowDepth = f.SnowDepth, Season = f.Season }
        if expect[b[1]] ~= nil then expect[b[1]] = DEF[b[1]] end
        local same = wea ~= nil
        for k, v in pairs(expect) do if not same or math.abs(wea[PROP[k]] - v) > 1e-9 then same = false end end
        ok(same and count("^OK LOOK Ultra_Dynamic_Weather_C") == 1, "look bad " .. b[1] .. " = " .. tostring(b[2]) .. ": the other settings are applied, the weather still spawns")
    end
    -- two Weather markers: one FAIL, the first by name wins
    w, s = lookLevel("/Game/Mods/DemoMap/Maps/L_Look2M.L_Look2M", { Fog = 8.1 }, function(wl) marker(wl, "Weather", "DM_Weather_2", { 200, 0, 0 }, 0, { Fog = 2 }) end)
    load(w, s)
    ok(count("^FAIL LOOK 2 Weather markers in the level %(need at most 1%); using DM_Weather$") == 1 and count("^FAIL") == 1 and actor(w, "Ultra_Dynamic_Weather_C").Fog == 8.1,
        "look: two Weather markers are one FAIL line, the first wins", table.concat(lines("LOOK"), " | "))
    -- the level has its own weather: nothing spawned, one OK line; the sky still gets its look
    w, s = lookLevel("/Game/Mods/DemoMap/Maps/L_LookOwnW.L_LookOwnW", nil, function(wl) place(wl, "LevelWeather", SHORT.Ultra_Dynamic_Weather_C, { 0, 0, 0 }) end)
    load(w, s)
    ok(ofClass(w, "Ultra_Dynamic_Weather_C") == 1 and count("^OK WIRE weather: the level already has Ultra_Dynamic_Weather_C ") == 1 and count("^OK LOOK Ultra_Dynamic_Sky_C") == 1 and count("^OK LOOK Ultra_Dynamic_Weather_C") == 0,
        "look: a level with its own weather keeps it", table.concat(lines("LOOK"), " | "))
    -- the level has its own sky: no weather is spawned, no look applied
    w, s = lookLevel("/Game/Mods/DemoMap/Maps/L_LookOwnS.L_LookOwnS", { Fog = 8.1 }, function(wl) place(wl, "LevelSky", SHORT.Ultra_Dynamic_Sky_C, { 0, 0, 0 }) end)
    load(w, s)
    ok(ofClass(w, "Ultra_Dynamic_Weather_C") == 0 and count("LOOK") == 0, "look: a level with its own sky gets no weather and no look", table.concat(lines("LOOK"), " | "))
    -- the probability maps can't be set: one WARN, the look still applied
    WEATHER.noMaps = true
    w, s = lookLevel("/Game/Mods/DemoMap/Maps/L_LookMaps.L_LookMaps")
    load(w, s)
    WEATHER.noMaps = false
    ok(count("^WARN MAPSETUP look: the weather probabilities couldn't be set") == 1 and count("^OK LOOK Ultra_Dynamic_Weather_C") == 1 and count("^FAIL") == 0, "look: unsettable probabilities are one WARN line", table.concat(lines("LOOK"), " | "))
    -- one season's map can't be set: the others still are, one WARN names it
    WEATHER.noMaps = "Summer"
    w, s = lookLevel("/Game/Mods/DemoMap/Maps/L_LookMap1.L_LookMap1")
    load(w, s)
    WEATHER.noMaps = false
    wea = actor(w, "Ultra_Dynamic_Weather_C")
    ok(count("^WARN MAPSETUP look: the weather probabilities couldn't be set for every season %(Summer: no map %(test%)%)") == 1 and wea["Weather Type Probabilities (Winter)"].entries[1].val == 2
        and wea["Weather Type Probabilities (Summer)"].entries[1].val == 0.25, "look: one season's map failing leaves the others set, one WARN names it", table.concat(lines("LOOK"), " | "))
    ok(count("^OK LOOK Ultra_Dynamic_Weather_C host: .* %(10 fixed values, 12 probabilities%)$") == 1, "look: the OK LOOK line counts the probabilities set", table.concat(lines("LOOK"), " | "))
    -- the weather class missing: the usual one FAIL line, the sky is there
    dropClass("Ultra_Dynamic_Weather_C") unloadable.Ultra_Dynamic_Weather_C = true
    w, s = lookLevel("/Game/Mods/DemoMap/Maps/L_LookNoW.L_LookNoW")
    load(w, s)
    unloadable.Ultra_Dynamic_Weather_C = nil
    ok(count("^FAIL WIRE weather: class /Game/UltraDynamicSky/Blueprints/Ultra_Dynamic_Weather%.Ultra_Dynamic_Weather_C did not load") == 1 and ofClass(w, "Ultra_Dynamic_Sky_C") == 1,
        "look: a missing weather class is one FAIL line, the sky stays", table.concat(lines("^FAIL"), " | "))
    -- a property that can't be set (a game update renamed it): one FAIL line naming it
    local fake = setmetatable({ Fog = 0 }, { __newindex = function(t, k, v) if k == "Base Fog Density" then error("no property (test)", 0) end rawset(t, k, v) end })
    logs = {}
    local got = MS.applyLook(fake, "sky", { Fog = 5.8, CloudCoverage = 5, TimeSpeed = 1.5 }, true)
    ok(got == false and count("^FAIL LOOK Ultra_Dynamic_Sky_C: could not set Base Fog Density$") == 1, "look: a property that can't be set is one FAIL line naming it", table.concat(logs, " | "))
    -- a weather that ignores a write (here Season, as the first VM run's did): one FAIL line naming it
    local stubborn = setmetatable({}, { __newindex = function(t, k, v) if k == "Season" then rawset(t, k, 3.77884) else rawset(t, k, v) end end })
    logs = {}
    got = MS.applyLook(stubborn, "weather", { Fog = 5.8, CloudCoverage = 5, SnowDepth = 27, RandomWeather = true, Season = 2.857, TimeSpeed = 1.5 }, true)
    ok(got == false and count("^FAIL LOOK Ultra_Dynamic_Weather_C: Season reads 3.77884 after setting 2.857$") == 1, "look: a value the weather doesn't keep is one FAIL line", table.concat(logs, " | "))
    -- bad arguments: one FAIL line, no fault
    for _, a in ipairs({ { nil, "sky", {} }, { {}, "moon", {} }, { {}, "sky", nil }, { {}, "weather", "x" }, { {}, 5, {} } }) do
        logs = {}
        local okC, r = pcall(MS.applyLook, a[1], a[2], a[3], true)
        ok(okC and r == false and count("^FAIL LOOK applyLook%(") == 1, "look: applyLook with bad arguments is one FAIL line", tostring(okC) .. " " .. tostring(r) .. " " .. table.concat(logs, " | "))
    end
    local d = MS.defaultLook()
    ok(d.Fog == 5.8 and d.CloudCoverage == 5 and d.SnowDepth == 27 and d.RandomWeather == true and d.Season == 2.857 and d.TimeSpeed == 1.5 and d.marker == nil, "look: defaultLook is Tower Island's")
    -- told by the name: placed _0 .. _999999, spawned above; nothing else counts as spawned
    for _, c in ipairs({ { "Ultra_Dynamic_Sky_C_0", false }, { "Ultra_Dynamic_Sky_C_999999", false }, { "Ultra_Dynamic_Sky_C_1000000", true }, { "Ultra_Dynamic_Sky_C_2147476323", true },
        { "ReplSky", false }, { "", false }, { "Sky_C_99999999999999999999999", true }, { nil, false }, { 5, false }, { "Ultra_Dynamic_Sky_C_-1", false } }) do
        ok(MS.spawnedName(c[1]) == c[2], "spawnedName(" .. tostring(c[1]) .. ") is " .. tostring(c[2]))
    end
    -- the pure checks
    for _, c in ipairs({ { "Fog", 0, true }, { "Fog", 10, true }, { "Fog", 10.0001, false }, { "Fog", nil, true }, { "RandomWeather", false, true }, { "RandomWeather", 0, false },
        { "Season", 4, true }, { "Season", math.huge, false }, { "SnowDepth", 100, true }, { "TimeSpeed", -0.0001, false } }) do
        local v, why = MS.checkLook(c[1], c[2])
        ok((v ~= nil) == c[3] and (c[3] or why ~= nil), "checkLook " .. c[1] .. " = " .. tostring(c[2]), tostring(v) .. " " .. tostring(why))
    end
end

-- the look on a client: the replicated sky and weather get the marker's values once, a level-placed one never
do
    NET.server, NET.standalone = false, false
    local w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_LookClient.L_LookClient")
    marker(w, "Weather", "DM_Weather", { 100, 0, 0 }, 0, { Fog = 8.1, SnowDepth = 50 })
    load(w, s)
    ok(MS.state().host == false and MS.start(w) == true and ofClass(w, "Ultra_Dynamic_Weather_C") == 0, "look client: nothing spawned, the loop runs")
    logs = {}
    tick(2)
    ok(count("LOOK") == 0, "look client: no sky or weather yet: nothing said")
    local sky = place(w, "Ultra_Dynamic_Sky_C_2147476688", SHORT.Ultra_Dynamic_Sky_C, { 0, 0, 0 })
    local wea = place(w, "Ultra_Dynamic_Weather_C_2147476689", SHORT.Ultra_Dynamic_Weather_C, { 0, 0, 0 })
    wea["Set UDS Reference"] = function() end
    wea["Initialize Weather"] = function(self, skyArg) WEATHER.links = WEATHER.links + 1 WEATHER.linkedTo = skyArg if WEATHER.noLink then error("no link (test)", 0) end end
    tick()
    ok(sky["Time Speed"] == nil, "look client: the host's Time Speed is not overwritten with the marker's (it replicates)")
    ok(count("^OK LOOK Ultra_Dynamic_Sky_C local copy: Fog=8.1 ") == 1 and count("^OK LOOK Ultra_Dynamic_Weather_C local copy: Fog=8.1 ") == 1 and sky["Base Fog Density"] == 0.0048 and wea["Snow Depth"] == 50,
        "look client: both copies get the look once", table.concat(lines("LOOK"), " | "))
    ok(WEATHER.links == 1 and count("^OK LOOK Ultra_Dynamic_Weather_C Ultra_Dynamic_Weather_C_2147476689: connected to the sky and started %(Set UDS Reference, Initialize Weather%)$") == 1 and WEATHER.linkedTo == sky,
        "look client: the weather is connected to the sky once both are here", WEATHER.links .. " " .. table.concat(lines("LOOK"), " | "))
    tick(4)
    ok(count("^OK LOOK Ultra_Dynamic_Sky_C local copy holds Fog=8.1 %(driven by its weather%)$") == 1, "look client: the sky holding its Fog is one OK line", table.concat(lines("LOOK"), " | "))
    tick(3)
    ok(count("LOOK") == 4 and count("^FAIL") == 0 and WEATHER.links == 1, "look client: not applied or connected again", table.concat(lines("LOOK"), " | "))
    -- the weather drives the sky's Fog to 0 (the V8.3.7 client): the sky is cut loose and held, one WARN line
    do
        local wd, sd = demoLevel("/Game/Mods/DemoMap/Maps/L_LookClientDrive.L_LookClientDrive")
        marker(wd, "Weather", "DM_Weather", { 100, 0, 0 }, 0, { Fog = 8.1 })
        load(wd, sd)
        MS.start(wd)
        local sk2 = place(wd, "Ultra_Dynamic_Sky_C_2147476695", SHORT.Ultra_Dynamic_Sky_C, { 0, 0, 0 })
        local mt = getmetatable(sk2)
        local nidx = mt.__newindex
        local driven = true
        mt.__newindex = function(t2, k, v)
            if k == "Fog" and driven then rawset(t2, k, 0.0) return end -- the weather writes it back at once
            if k == "Connect with UDW" and v == false then driven = false end
            nidx(t2, k, v)
        end
        local w2 = place(wd, "Ultra_Dynamic_Weather_C_2147476696", SHORT.Ultra_Dynamic_Weather_C, { 0, 0, 0 })
        w2["Set UDS Reference"] = function() end
        w2["Initialize Weather"] = function() end
        logs = {}
        tick(7)
        ok(count("^FAIL") == 1 and count("^FAIL LOOK Ultra_Dynamic_Sky_C: Fog reads 0 after setting 8.1$") == 1, "look client: the first apply to a driven sky is a FAIL line (the weather won", table.concat(lines("LOOK"), " | "))
        ok(count("^WARN MAPSETUP look: this machine's weather drove the sky's Fog to 0 %(want 8.1%); the sky is held at the look's values instead %(Fog=8.1 Cloud Coverage=5%)$") == 1 and sk2.Fog == 8.1 and sk2["Connect with UDW"] == false,
            "look client: a sky the weather drives to 0 is cut loose and held, one WARN line", table.concat(lines("LOOK"), " | "))
    end
    -- the connect call fails: one FAIL line, nothing else changes
    WEATHER.noLink = true
    local wl, sl = demoLevel("/Game/Mods/DemoMap/Maps/L_LookClientLink.L_LookClientLink")
    load(wl, sl)
    MS.start(wl)
    place(wl, "Ultra_Dynamic_Sky_C_2147476691", SHORT.Ultra_Dynamic_Sky_C, { 0, 0, 0 })
    local wl2 = place(wl, "Ultra_Dynamic_Weather_C_2147476692", SHORT.Ultra_Dynamic_Weather_C, { 0, 0, 0 })
    wl2["Set UDS Reference"] = function() end
    wl2["Initialize Weather"] = function(self, skyArg) WEATHER.links = WEATHER.links + 1 if WEATHER.noLink then error("no link (test)", 0) end end
    logs = {}
    tick(2)
    WEATHER.noLink = false
    ok(count("^FAIL LOOK Ultra_Dynamic_Weather_C Ultra_Dynamic_Weather_C_2147476692: connecting it to the sky failed %(.*no link %(test%)%)") == 1 and count("^OK LOOK Ultra_Dynamic_Sky_C local copy") == 1,
        "look client: a failing connect is one FAIL line", table.concat(lines("LOOK"), " | "))
    MS.start(w)
    -- a level-placed actor (a small number at the end of its name) is left alone
    local w2, s2 = demoLevel("/Game/Mods/DemoMap/Maps/L_LookClientPlaced.L_LookClientPlaced")
    load(w2, s2)
    MS.start(w2)
    local own = place(w2, "Ultra_Dynamic_Sky_C_0", SHORT.Ultra_Dynamic_Sky_C, { 0, 0, 0 })
    logs = {}
    tick(3)
    ok(count("LOOK") == 0 and own["Base Fog Density"] == nil, "look client: a level-placed sky is left alone", table.concat(lines("LOOK"), " | "))
    -- no Sky marker in the level: nothing is looked for
    local w3, s3 = demoLevel("/Game/Mods/DemoMap/Maps/L_LookClientNoSky.L_LookClientNoSky", { skies = 0 })
    load(w3, s3)
    MS.start(w3)
    place(w3, "Ultra_Dynamic_Sky_C_2147476690", SHORT.Ultra_Dynamic_Sky_C, { 0, 0, 0 })
    logs = {}
    tick(3)
    ok(count("LOOK") == 0, "look client: a level without a Sky marker is left alone", table.concat(lines("LOOK"), " | "))
    NET.server, NET.standalone = true, false
end

-- bad markers: one FAIL line each, no sky, the rest of the setup goes on
local badSky = {
    { "0 markers", { skies = 0 }, "^FAIL WIRE sky: 0 Sky markers in the level %(need 1%)$" },
    { "2 markers", { skies = 2 }, "^FAIL WIRE sky: 2 Sky markers in the level %(need 1%)$" },
    { "nil hour", { hourNil = true }, "^FAIL WIRE sky marker=DM_Sky: StartHour nil isn't 0%.%.24$" },
    { "NaN hour", { startHour = 0 / 0 }, "^FAIL WIRE sky marker=DM_Sky: StartHour nan isn't 0%.%.24$" },
    { "-1", { startHour = -1 }, "^FAIL WIRE sky marker=DM_Sky: StartHour %-1 isn't 0%.%.24$" },
    { "24", { startHour = 24 }, "^FAIL WIRE sky marker=DM_Sky: StartHour 24 isn't 0%.%.24$" },
    { "1e12", { startHour = 1e12 }, "^FAIL WIRE sky marker=DM_Sky: StartHour 1e%+12 isn't 0%.%.24$" },
    { "inf", { startHour = math.huge }, "^FAIL WIRE sky marker=DM_Sky: StartHour inf isn't 0%.%.24$" },
    { "a string", { startHour = "10" }, "^FAIL WIRE sky marker=DM_Sky: StartHour 10 isn't 0%.%.24$" },
}
for i, c in ipairs(badSky) do
    local w, okL, errL = skyLoad("/Game/Mods/DemoMap/Maps/L_BadSky" .. i .. ".L_BadSky" .. i, c[2])
    ok(okL, "bad sky marker " .. c[1] .. ": no Lua error escapes", errL)
    ok(count(c[3]) == 1 and count("^FAIL") == 1, "bad sky marker " .. c[1] .. ": one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, "Ultra_Dynamic_Sky_C") == 0 and count("^OK WIRE AISpawner_C") == 1 and count("^OK WIRE 8 EnemyWaypointActor_C") == 1, "bad sky marker " .. c[1] .. ": no sky, the rest wired")
    ok(ofClass(w, "Ultra_Dynamic_Weather_C") == 0 and count("LOOK") == 0, "bad sky marker " .. c[1] .. ": no weather and no look either (story 27)")
end
ok(MS.checkHour(0) and MS.checkHour(23.99) and not MS.checkHour(24) and not MS.checkHour(-0.01), "sky: StartHour 0 <= h < 24")

-- bad sky: the spawn fails (spawnAt's FAIL line, no sky); the Time of Day write throws or reads back otherwise (one FAIL
-- line, the sky stays, its position still checked)
do
    SKY.failSpawn = true
    local w, okL = skyLoad("/Game/Mods/DemoMap/Maps/L_SkySpawn.L_SkySpawn")
    SKY.failSpawn = false
    ok(okL and count("^FAIL WIRE Ultra_Dynamic_Sky_C marker=DM_Sky: spawn at %(0,0,2000%) failed %(SpawnActor refused %(test%)%)$") == 1 and count("^FAIL") == 1, "bad sky: a failed spawn is one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, "Ultra_Dynamic_Sky_C") == 0 and count("Ultra_Dynamic_Sky_C at the sky marker") == 0, "bad sky: a failed spawn, no sky, no OK line")

    SKY.throwWrite = true
    w, okL = skyLoad("/Game/Mods/DemoMap/Maps/L_SkyWrite.L_SkyWrite")
    SKY.throwWrite = false
    ok(okL and count("^FAIL WIRE sky marker=DM_Sky: Time of Day couldn't be set to 1000 %(Time of Day: write refused %(test%)%); the sky keeps 600$") == 1 and count("^FAIL") == 1, "bad sky: a throwing Time of Day write is one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, "Ultra_Dynamic_Sky_C") == 1 and count("^OK POS Ultra_Dynamic_Sky_C marker=DM_Sky ") == 1 and count(SKYLINE) == 0, "bad sky: after a failed write the sky stays")

    SKY.readOffset = 5
    w, okL = skyLoad("/Game/Mods/DemoMap/Maps/L_SkyRead.L_SkyRead")
    SKY.readOffset = 0
    ok(okL and count("^FAIL WIRE sky marker=DM_Sky: Time of Day reads 1005 after setting 1000; the sky stays$") == 1 and count("^FAIL") == 1, "bad sky: a readback that differs is one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, "Ultra_Dynamic_Sky_C") == 1, "bad sky: after a readback mismatch the sky stays")

    -- Update Replicated Time throws: one WARN line, the sky's line as usual
    local s
    w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_SkyUpd.L_SkyUpd")
    local realSpawn = w.SpawnActor
    w.SpawnActor = function(self, cls, at, r)
        local a = realSpawn(self, cls, at, r)
        if cls.__meta.GetFName():ToString() == "Ultra_Dynamic_Sky_C" then a["Update Replicated Time"] = function() error("no (test)", 0) end end
        return a
    end
    load(w, s)
    ok(count("^WARN MAPSETUP sky: Update Replicated Time failed %(no %(test%)%)") == 1 and count(SKYLINE) == 1 and count("^FAIL") == 0, "bad sky: a failed Update Replicated Time is one WARN line", table.concat(lines("sky"), " | "))
end

-- the sky's class doesn't load: the existing one FAIL line
do
    dropClass("Ultra_Dynamic_Sky_C") unloadable.Ultra_Dynamic_Sky_C = true
    local w, okL = skyLoad("/Game/Mods/DemoMap/Maps/L_SkyClass.L_SkyClass")
    unloadable.Ultra_Dynamic_Sky_C = nil
    ok(okL and count("^FAIL WIRE sky: class /Game/UltraDynamicSky/Blueprints/Ultra_Dynamic_Sky%.Ultra_Dynamic_Sky_C did not load") == 1 and count("^FAIL") == 1, "sky class missing: one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, "Ultra_Dynamic_Sky_C") == 0 and count("^OK WIRE AISpawner_C") == 1, "sky class missing: no sky, the rest wired")
    ok(count("MAPSETUP preload: " .. (17 + #MS.ITEM_NAMES) .. " of " .. (18 + #MS.ITEM_NAMES) .. " game classes; missing: Ultra_Dynamic_Sky_C") == 1, "sky class missing: the preload names it", table.concat(lines("preload"), " | "))
end

-- a client and a standalone game: no sky
for _, net in ipairs({ { false, false, "client" }, { true, true, "standalone" } }) do
    NET.server, NET.standalone = net[1], net[2]
    local w, okL = skyLoad("/Game/Mods/DemoMap/Maps/L_Net" .. net[3] .. ".L_Net" .. net[3])
    MS.onLoadMap(w)
    ok(okL and ofClass(w, "Ultra_Dynamic_Sky_C") == 0 and count("[Ss]ky") == 0, net[3] .. ": no sky spawned", table.concat(logs, " | "))
end
NET.server, NET.standalone = true, false

-- a stock map: no sky line, nothing spawned (the sky class resident)
do
    spawnedCount = 0
    load(stock, nil)
    ok(spawnedCount == 0 and ofClass(stock, "Ultra_Dynamic_Sky_C") == 0 and count("[Ss]ky") == 0 and count("WIRE") == 0, "stock map: no sky, no WIRE line")
end

-- a missed BeginPlay: the LoadMap phase spawns the sky too
do
    local w = demoLevel("/Game/Mods/DemoMap/Maps/L_SkyMissed.L_SkyMissed")
    load(w, nil)
    ok(ofClass(w, "Ultra_Dynamic_Sky_C") == 1 and count(SKYLINE) == 1, "missed BeginPlay: the sky spawned after the map load")
end

-- ================================================================ story 9: the dependent signal (<core>.map.setup)
NET.server, NET.standalone = true, false
local pubs = {}
local publishThrows = false
MS.init({ log = LOGGER, publish = function(v)
    if publishThrows then error("SetSharedVariable refused (test)", 0) end
    pubs[#pubs + 1] = v
end })
local function esc(s) return (s:gsub("%p", "%%%0")) end
local function sig(rx) return count("^MAPSETUP signal " .. rx .. "$") end

-- the grammar: none | pending <w> | done <w> | failed <n> <w> (n >= 1), the world last
local function grammar(v)
    if v == "none" then return true end
    local st, rest = tostring(v):match("^(%a+) (.+)$")
    if st == "pending" or st == "done" then return rest:find("^/") ~= nil end
    if st == "failed" then local n, w = rest:match("^(%d+) (/.+)$") return n ~= nil and tonumber(n) >= 1 and w ~= nil end
    return false
end

-- host demo: pending at the Start marker's BeginPlay, done at LoadMap; one line per change
do
    local wp = "/Game/Mods/DemoMap/Maps/L_Sig.L_Sig"
    local w, s = demoLevel(wp)
    pubs = {}
    local atGS
    load(w, s, { beforeLoadMap = function() atGS = MS.signal() end })
    ok(atGS == "pending " .. wp, "signal host: pending <world> after the Start marker's BeginPlay", atGS)
    ok(MS.signal() == "done " .. wp and pubs[#pubs] == "done " .. wp, "signal host: done <world> at LoadMap", MS.signal())
    ok(count("^FAIL") == 0 and sig("pending " .. esc(wp)) == 1 and sig("done " .. esc(wp)) == 1, "signal host: one MAPSETUP signal line per change", table.concat(lines("signal"), " | "))
    local nLines, nPubs = count("^MAPSETUP signal"), #pubs
    for _, v in ipairs(pubs) do ok(grammar(v), "signal host: published value in the grammar", v) end
    -- the doubled LoadMap: value and log unchanged
    MS.onLoadMap(w)
    MS.onLoadMap(w)
    ok(MS.signal() == "done " .. wp and #pubs == nPubs and count("^MAPSETUP signal") == nLines, "signal doubled LoadMap: value and log unchanged")
    -- a later loop failure (the cabin sound) never changes a published done
    MS.start(w)
    soundFails = true
    tick(3)
    soundFails = false
    ok(count("^FAIL CABIN") >= 1 and MS.state().fails >= 1, "signal loop: the cabin sound failed in the loop", table.concat(lines("CABIN"), " | "))
    MS.onLoadMap(w)
    ok(MS.signal() == "done " .. wp and #pubs == nPubs, "signal loop: a loop failure doesn't change done", MS.signal())
    MS.stop()
    -- InitGameState of the next world: none (once; a second InitGameState logs nothing)
    logs = {}
    MS.onInitGameState()
    MS.onInitGameState()
    ok(MS.signal() == "none" and sig("none") == 1 and pubs[#pubs] == "none", "signal: InitGameState publishes none, a repeat logs nothing")
end

-- host failures: two bad markers (an unknown Item, StartHour 25: demo-badmarkers' setup part) -> failed 2 <world>
do
    local wp = "/Game/Mods/DemoMap/Maps/L_SigBad.L_SigBad"
    local w, s = demoLevel(wp, { badItem = true, startHour = 25 })
    load(w, s)
    ok(count("^FAIL WIRE item marker=DM_Item_Flashlight: old Item number set; use ItemName; skipped$") == 1 and count("^FAIL WIRE sky marker=DM_Sky: StartHour 25 isn't 0%.%.24$") == 1, "signal failures: the two FAIL lines", table.concat(lines("^FAIL"), " | "))
    ok(count("^FAIL") == 2 and MS.signal() == "failed 2 " .. wp and sig("failed 2 " .. esc(wp)) == 1, "signal failures: failed <n> <world>, n = the setup's FAIL lines", MS.signal())
end

-- client: done <world> at LoadMap, nothing spawned; a missed BeginPlay too; a second Start marker is failed 1
NET.server, NET.standalone = false, false
do
    local wp = "/Game/Mods/DemoMap/Maps/L_SigClient.L_SigClient"
    local w, s = demoLevel(wp)
    spawnedCount = 0
    local atGS
    load(w, s, { beforeLoadMap = function() atGS = MS.signal() end })
    ok(atGS == "pending " .. wp and MS.signal() == "done " .. wp and spawnedCount == 0, "signal client: pending, then done <world> at LoadMap, nothing spawned", tostring(atGS) .. " / " .. tostring(MS.signal()))
    local n = #pubs
    MS.onLoadMap(w)
    ok(#pubs == n and MS.signal() == "done " .. wp, "signal client: a doubled LoadMap republishes nothing")
    -- a later loop failure on a client (a hostile manager's Area Name) and another LoadMap: still done
    MS.start(w)
    wc = w
    clientManager("ObjectiveManager_C_SigHostile", { "NoSuchIntel" })
    logs = {}
    tick(2)
    MS.onLoadMap(w)
    MS.stop()
    ok(count("^FAIL AREANAME ObjectiveManager_C_SigHostile") == 1 and MS.signal() == "done " .. wp and #pubs == n, "signal client: a loop failure and a later LoadMap don't change done", MS.signal())

    local wp2 = "/Game/Mods/DemoMap/Maps/L_SigClientMissed.L_SigClientMissed"
    local w2 = demoLevel(wp2)
    MS.onLoadMap(stock) -- a client resets on the stock map's LoadMap (no InitGameState there)
    ok(MS.signal() == "none", "signal client: the stock map's LoadMap is none")
    logs = {}
    MS.onLoadMap(w2)
    ok(MS.signal() == "done " .. wp2 and sig("pending " .. esc(wp2)) == 1 and sig("done " .. esc(wp2)) == 1, "signal client: a missed BeginPlay is pending then done at LoadMap", table.concat(lines("signal"), " | "))

    local wp3 = "/Game/Mods/DemoMap/Maps/L_SigClientTwo.L_SigClientTwo"
    local w3, s3 = demoLevel(wp3)
    local s3b = marker(w3, "Start", "DM_Start_B", { 0, 0, 0 })
    MS.onLoadMap(stock)
    logs = {}
    MS.onStartBeginPlay(s3)
    MS.onStartBeginPlay(s3b)
    MS.onLoadMap(w3)
    ok(count("^FAIL WIRE start marker=DM_Start_B: a second Start marker") == 1 and MS.signal() == "failed 1 " .. wp3, "signal client: a second Start marker is failed 1 <world>", MS.signal())
end
NET.server, NET.standalone = true, false

-- stock map and failed travel: none; a failed travel keeps the per-world state
do
    local wp = "/Game/Mods/DemoMap/Maps/L_SigTravel.L_SigTravel"
    local w, s = demoLevel(wp)
    load(w, s)
    ok(MS.signal() == "done " .. wp, "signal travel: done before the failed travel")
    logs = {}
    local okN = pcall(MS.onLoadMap, nil)
    ok(okN and MS.signal() == "none" and sig("none") == 1 and MS.state().world == wp, "signal failed travel: none, the per-world state kept", tostring(MS.signal()) .. " / " .. tostring(MS.state().world))
    MS.onLoadMap(INVALID)
    ok(MS.signal() == "none" and sig("none") == 1, "signal failed travel: an invalid world is none, logged once")
    load(w, s)
    load(stock, nil)
    ok(MS.signal() == "none" and sig("none") == 1, "signal stock map: none", table.concat(lines("signal"), " | "))
    -- LoadMap of a stock world while the value is something else (no InitGameState: a client)
    load(w, s)
    logs = {}
    MS.onLoadMap(stock)
    ok(MS.signal() == "none" and sig("none") == 1, "signal stock map: the stock branch of LoadMap publishes none")
end

-- publish throws: one WARN per world, the setup completes, no error escapes
do
    local wp = "/Game/Mods/DemoMap/Maps/L_SigThrow.L_SigThrow"
    local w, s = demoLevel(wp)
    publishThrows = true
    local okT, errT = pcall(load, w, s)
    publishThrows = false
    ok(okT, "signal publish throws: no error escapes", errT)
    ok(count("^WARN MAPSETUP signal .* couldn't be published %(SetSharedVariable refused %(test%)%); the setup goes on$") == 1, "signal publish throws: one WARN line in this world", table.concat(lines("signal"), " | "))
    ok(count("^OK WIRE GameStartService_C at ") == 1 and count("^OK WIRE 8 EnemyWaypointActor_C") == 1 and count("^FAIL") == 0 and MS.signal() == "done " .. wp, "signal publish throws: the setup completes")
    ok(sig("pending " .. esc(wp)) == 1 and sig("done " .. esc(wp)) == 1, "signal publish throws: each change still logged")
end

-- no publisher (env.publish missing): the value is still kept and logged
do
    MS.init({ log = LOGGER })
    local wp = "/Game/Mods/DemoMap/Maps/L_SigNoPub.L_SigNoPub"
    local w, s = demoLevel(wp)
    local okP = pcall(load, w, s)
    ok(okP and MS.signal() == "done " .. wp and count("^WARN") == 0, "signal without a publisher: kept and logged, no WARN")
    MS.init({ log = LOGGER, publish = function(v) pubs[#pubs + 1] = v end })
end

-- ================================================================ story 9: the bad-input sweep's in-world gaps
-- Each bad value is one FAIL line, that object is skipped, the rest of the setup goes on (signal failed <n>).
local function restWired(what)
    ok(count("^OK WIRE GameStartService_C at ") == 1 and count("^OK WIRE AISpawner_C") == 1 and count("^OK WIRE 8 EnemyWaypointActor_C") == 1 and count("^OK WIRE Lever_Actor_C") == 1,
        what .. ": the rest wired", table.concat(lines("^FAIL"), " | "))
end
-- intel: an oversized (129) AreaName, an empty id, an oversized (65) id
do
    local wp = "/Game/Mods/DemoMap/Maps/L_SweepIntel.L_SweepIntel"
    local w, s = demoLevel(wp)
    marker(w, "Intel", "DM_Intel_A129", { 0, 0, 0 }, 0, { AreaName = str(string.rep("a", 129)), UniqueIdentifier = str("A129") })
    marker(w, "Intel", "DM_Intel_IdEmpty", { 0, 0, 0 }, 0, { AreaName = str("Demo North"), UniqueIdentifier = str("") })
    marker(w, "Intel", "DM_Intel_Id65", { 0, 0, 0 }, 0, { AreaName = str("Demo North"), UniqueIdentifier = str(string.rep("x", 65)) })
    local okL, errL = pcall(load, w, s)
    ok(okL, "sweep intel: no Lua error escapes", errL)
    ok(count("^FAIL WIRE intel marker=DM_Intel_A129: AreaName 129 characters, cap 128; skipped$") == 1, "sweep intel: a 129-character AreaName is one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(count("^FAIL WIRE intel marker=DM_Intel_IdEmpty: UniqueIdentifier empty; skipped$") == 1, "sweep intel: an empty id is one FAIL line")
    ok(count("^FAIL WIRE intel marker=DM_Intel_Id65: UniqueIdentifier 65 characters, cap 64; skipped$") == 1, "sweep intel: a 65-character id is one FAIL line")
    ok(count("^FAIL") == 3 and count("^OK WIRE intel BP_CM_V4_C ") == 2 and count("^OK WIRE ObjectiveManager_C ") == 2, "sweep intel: those three skipped, the good two wired")
    ok(count("^OK OBJECTIVES .* filled by Nucleus_SetObjectives: objectives=1 tasks=1 ") == 2, "sweep intel: the skipped markers aren't in any task list")
    restWired("sweep intel")
    ok(MS.signal() == "failed 3 " .. wp, "sweep intel: signal failed 3", MS.signal())
end
-- the computer: an oversized (129) LocationName, a Landing that is a marker of another kind or in another level, no
-- ReinforcementStart, one in another level. Its generator lists the lever instead, so only the computer is skipped.
local otherRS = newWorld("/Game/Maps/OtherRS.OtherRS")
local otherPS = place(otherRS, "PS_Other", "/Script/Engine.PlayerStart", { 0, 0, 0 }, 0, { PlayerStartTag = str("None") })
local otherLanding = marker(otherRS, "Landing", "DM_Landing_Other", { 0, 0, 0 })
for i, c in ipairs({
    { "LocationName 129", function(cm) cm.LocationName = str(string.rep("c", 129)) end, "LocationName 129 characters, cap 128" },
    { "Landing of another kind", function(cm, lv) cm.Landing = lv end, "Landing DM_Lever is not a Landing marker in this level" },
    { "Landing in another level", function(cm) cm.Landing = otherLanding end, "Landing DM_Landing_Other is not a Landing marker in this level" },
    { "no ReinforcementStart", function(cm) cm.ReinforcementStart = nil end, "no ReinforcementStart set" },
    { "ReinforcementStart in another level", function(cm) cm.ReinforcementStart = otherPS end, "ReinforcementStart PS_Other is not in this level" },
}) do
    local wp = "/Game/Mods/DemoMap/Maps/L_SweepComp" .. i .. ".L_SweepComp" .. i
    local w, s = demoLevel(wp)
    local lv = objects[wp .. ":PersistentLevel.DM_Lever"]
    objects[wp .. ":PersistentLevel.DM_Generator"].Equipment = arr({ lv })
    c[2](objects[wp .. ":PersistentLevel.DM_Computer"], lv)
    local okL, errL = pcall(load, w, s)
    ok(okL, "sweep computer " .. c[1] .. ": no Lua error escapes", errL)
    ok(count("^FAIL WIRE BP_Radio_C marker=DM_Computer: " .. esc(c[3]) .. "; skipped$") == 1 and count("^FAIL") == 1, "sweep computer " .. c[1] .. ": one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, "BP_Radio_C") == 0 and count('^OK WIRE BP_GeneratorGameplayNew_C "Demo Generator" Equipment=1 %(Lever_Actor_C%)') == 1, "sweep computer " .. c[1] .. ": the computer skipped, the generator wired")
    restWired("sweep computer " .. c[1])
    ok(MS.signal() == "failed 1 " .. wp, "sweep computer " .. c[1] .. ": signal failed 1", MS.signal())
end
-- the generator: an oversized (129) LocationName is one FAIL line; an empty one is allowed
for _, c in ipairs({ { "129", string.rep("g", 129), false }, { "empty", "", true } }) do
    local wp = "/Game/Mods/DemoMap/Maps/L_SweepGen" .. c[1] .. ".L_SweepGen" .. c[1]
    local w, s = demoLevel(wp)
    objects[wp .. ":PersistentLevel.DM_Generator"].LocationName = str(c[2])
    local okL, errL = pcall(load, w, s)
    ok(okL, "sweep generator LocationName " .. c[1] .. ": no Lua error escapes", errL)
    if c[3] then
        ok(count("^FAIL") == 0 and count('^OK WIRE BP_GeneratorGameplayNew_C "" Equipment=1 %(BP_Radio_C%)') == 1 and MS.signal() == "done " .. wp, "sweep generator LocationName empty: allowed, wired", table.concat(lines("Generator"), " | "))
    else
        ok(count("^FAIL WIRE BP_GeneratorGameplayNew_C marker=DM_Generator: LocationName 129 characters, cap 128; skipped$") == 1 and count("^FAIL") == 1, "sweep generator LocationName 129: one FAIL line", table.concat(lines("^FAIL"), " | "))
        ok(ofClass(w, "BP_GeneratorGameplayNew_C") == 0 and count("^OK WIRE BP_Radio_C") == 1 and MS.signal() == "failed 1 " .. wp, "sweep generator LocationName 129: skipped, the rest wired")
    end
    restWired("sweep generator LocationName " .. c[1])
end

-- ================================================================ core story 51: classified levers, doors, the showcase helicopter
NET.server, NET.standalone = true, false
-- The demo level as the kit builds it: two levers of one group in their own area, a door and a showcase helicopter.
local function relayLevel(path, opts)
    opts = opts or {}
    local w, s = demoLevel(path)
    local la = opts.a or { area = "Demo Relay", id = "DemoRelay" }
    local lb = opts.b or { area = "Demo Relay", id = "DemoRelay" }
    marker(w, "ClassifiedLever", "DM_ClassifiedLever_A", { 2800, -800, 125 }, 0, { AreaName = str(la.area), UniqueIdentifier = str(la.id), TaskText = la.text and str(la.text) })
    if not opts.single then marker(w, "ClassifiedLever", "DM_ClassifiedLever_B", { 2800, 800, 125 }, 90, { AreaName = str(lb.area), UniqueIdentifier = str(lb.id), TaskText = lb.text and str(lb.text) }) end
    if not opts.noDoor then marker(w, "Door", "DM_Door", { -1000, -1500, 0 }, 45) end
    if not opts.noHeli then marker(w, "ShowcaseHelicopter", "DM_ShowcaseHelicopter", { -3600, -3800, 0 }, 180) end
    return w, s
end
local function spawnedOf(w, markerName) local p = MS.state().spawned[w.__meta.__path .. ":PersistentLevel." .. markerName] return p and objects[p] end
local function managerNamed(w, area)
    for _, o in pairs(objects) do
        if isAlive(o) and o.__meta.__class == MGR_CLASS and o.__meta.__path:find(w.__meta.__path, 1, true) == 1 and o["Area Name"] and o["Area Name"]:ToString() == area then return o end
    end
end
local function taskIds(mgr) local t = {} for _, x in ipairs(OBJ[mgr.__meta.__path] and OBJ[mgr.__meta.__path].tasks or {}) do t[#t + 1] = x.id end return table.concat(t, ",") end

-- pure: the groups and the problems, in order
do
    local L = function(name, area, id) return { name = name, area = area, id = id } end
    local g, p = MS.leverGroups({ L("A", "Relay", "R1"), L("B", "Relay", "R1"), L("C", "Other", "R2") }, {})
    ok(#g == 2 and g[1].id == "R1" and #g[1].members == 2 and g[1].area == "Relay" and g[2].id == "R2" and #g[2].members == 1 and #p == 0, "levers: groups by id, a group of one is valid")
    g, p = MS.leverGroups({ L("A", "Relay", "R1"), L("B", "Other", "R1") }, {})
    ok(#g == 0 and #p == 1 and p[1].id == "R1" and p[1].why:find('different AreaNames %(A "Relay", B "Other"%)'), "levers: one id, two AreaNames: the group is a problem", p[1] and p[1].why)
    g, p = MS.leverGroups({ L("A", "Relay", "DemoIntelNorth") }, { DemoIntelNorth = "DM_Intel_North" })
    ok(#g == 0 and #p == 1 and p[1].why == 'UniqueIdentifier "DemoIntelNorth" is already used by DM_Intel_North', "levers: an id an Intel marker uses", p[1] and p[1].why)
    g, p = MS.leverGroups({ L("A", "", "R1"), L("B", string.rep("a", 129), "R1"), L("C", "Relay", ""), L("D", "Relay", string.rep("x", 65)), L("E", "Relay", "a b"), L("F", nil, "R1"), L("G", "Relay", "R1") }, {})
    ok(#g == 1 and #g[1].members == 1 and g[1].members[1].name == "G" and #p == 6, "levers: bad strings are per-marker problems, the rest still a group", #p)
    -- map service story 25: the group's text is the first valid non-empty TaskText in marker order
    local LT = function(name, text) return { name = name, area = "Relay", id = "R1", text = text } end
    local g2, p2 = MS.leverGroups({ LT("A", nil), LT("B", ""), LT("C", "Pull three levers."), LT("D", "Other text") }, {})
    ok(#g2 == 1 and g2[1].text == "Pull three levers." and #p2 == 0, "levers: the group takes the first non-empty TaskText by marker order, differing texts allowed", g2[1] and g2[1].text)
    local g3, _, tp = MS.leverGroups({ LT("A", nil), LT("B", "") }, {})
    ok(g3[1].text == "" and #tp == 0, "levers: no TaskText means the empty text (derived)")
    local lg, lp, ltp = MS.leverGroups({ LT("A", string.rep("a", 257)), LT("B", "bad\ttext"), LT("C", "caf\195\169"), LT("D", 5), LT("E", "Fine."), LT("F", string.rep("a", 256)) }, {})
    ok(#lg == 1 and #lp == 0 and lg[1].text == "Fine." and #lg[1].members == 6, "levers: bad texts never skip a lever or the group; the first valid one wins", lg[1] and lg[1].text)
    ok(#ltp == 4 and ltp[1].marker == "A" and ltp[1].why == "TaskText 257 characters, cap 256" and ltp[2].why == "TaskText not printable ASCII" and ltp[3].why == "TaskText not printable ASCII"
        and ltp[4].why == "TaskText not a string (number)", "levers: each bad TaskText named, one entry per lever", #ltp)
    lg, lp, ltp = MS.leverGroups({ LT("A", string.rep("a", 256)) }, {})
    ok(#lg == 1 and lg[1].text == string.rep("a", 256) and #ltp == 0, "levers: 256 characters is accepted")
    lg, lp, ltp = MS.leverGroups({ { name = "A", area = "", id = "R1", text = string.rep("a", 300) } }, {})
    ok(#lg == 0 and #ltp == 0 and #lp == 1, "levers: a skipped lever's text is not judged (one FAIL line per lever)")
    ok(p[1].marker == "A" and p[1].why == "AreaName empty" and p[2].why == "AreaName 129 characters, cap 128" and p[3].why == "UniqueIdentifier empty"
        and p[4].why == "UniqueIdentifier 65 characters, cap 64" and p[5].why == "UniqueIdentifier characters outside [A-Za-z0-9_.-]" and p[6].why == "AreaName not a string (nil)", "levers: each bad setting named")
end

-- group of 2, its own area; the door; the showcase helicopter: every object wired and at its marker, three managers
do
    local wp = "/Game/Mods/DemoMap/Maps/L_Relay.L_Relay"
    local w, s = relayLevel(wp)
    spawnedCount = 0
    local okL, errL = pcall(load, w, s)
    ok(okL, "relay: no Lua error escapes", errL)
    ok(count("^FAIL") == 0, "relay: no FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(count('^OK WIRE classified Lever_Classified_C DemoRelay in "Demo Relay" marker=DM_ClassifiedLever_A at %(2800,%-800,125%) Levers=1 manager=true bReplicates=true %(spawned with false%)$') == 1
        and count('^OK WIRE classified Lever_Classified_C DemoRelay in "Demo Relay" marker=DM_ClassifiedLever_B at %(2800,800,125%) Levers=1 manager=true bReplicates=true %(spawned with false%)$') == 1,
        "relay: one OK WIRE line per lever", table.concat(lines("classified"), " | "))
    ok(count("^OK POS Lever_Classified_C marker=DM_ClassifiedLever_A distance=0%.000 yaw=0%.000$") == 1 and count("^OK POS Lever_Classified_C marker=DM_ClassifiedLever_B distance=0%.000 yaw=0%.000$") == 1, "relay: an OK POS line per lever")
    ok(count('^OK WIRE ObjectiveManager_C ') == 3 and count('^OK WIRE ObjectiveManager_C "Demo Relay" Area Name=Demo Relay at %(2800,%-800,125%) %(marker=DM_ClassifiedLever_A%)$') == 1, "relay: three managers, Demo Relay's at its first lever", table.concat(lines("ObjectiveManager_C"), " | "))
    ok(count('^OK OBJECTIVES "Demo Relay" filled by Nucleus_SetObjectives: objectives=1 tasks=1 %(DemoRelay%)$') == 1, "relay: the group is one task of its area")
    ok(count('^OK OBJECTIVES "Demo Relay" read back: .*DemoRelay State=false "Recover the classified material: Demo Relay"') == 1, "relay: the task text derived from the id")
    ok(count('^OK OBJECTIVES "Demo North" filled by Nucleus_SetObjectives: objectives=1 tasks=1 %(DemoIntelNorth%)$') == 1, "relay: the intel areas as before")
    local a, b = spawnedOf(w, "DM_ClassifiedLever_A"), spawnedOf(w, "DM_ClassifiedLever_B")
    local relay = managerNamed(w, "Demo Relay")
    ok(a and b and relay and a.ObjectiveManager == relay and b.ObjectiveManager == relay, "relay: both levers point at Demo Relay's manager")
    ok(a and b and a["Unique Identifier"] == "DemoRelay" and b["Unique Identifier"] == "DemoRelay" and a.bReplicates == true and b.bReplicates == true, "relay: the id, and both replicate")
    ok(a and b and a.Levers:GetArrayNum() == 1 and a.Levers[1] == b and b.Levers:GetArrayNum() == 1 and b.Levers[1] == a, "relay: each lever's Levers is the other lever")
    ok(relay and taskIds(relay) == "DemoRelay" and relay.Objectives == nil and relay.Actors == nil, "relay: the manager holds the task; Objectives and Actors never written from Lua")
    ok(count('^OK WIRE door DoorOffice_C marker=DM_Door at %(%-1000,%-1500,0%) bReplicates=true Locked%?=false$') == 1 and count("^OK POS DoorOffice_C marker=DM_Door distance=0%.000 yaw=0%.000$") == 1, "door: wired and at its marker", table.concat(lines("Door"), " | "))
    ok(count('^OK WIRE showcase Helicopter_BP_Showcase_Landing_C marker=DM_ShowcaseHelicopter at %(%-3600,%-3800,0%) bReplicates=true %(spawned with false%)$') == 1
        and count("^OK POS Helicopter_BP_Showcase_Landing_C marker=DM_ShowcaseHelicopter distance=0%.000 yaw=0%.000$") == 1, "showcase: made to replicate, at its marker", table.concat(lines("Showcase"), " | "))
    local heli = spawnedOf(w, "DM_ShowcaseHelicopter")
    ok(heli and heli.bReplicates == true and spawnedOf(w, "DM_Door") ~= nil, "showcase: W.spawned keeps both")
    ok(count("^OK POS ") == spawnedCount and spawnedCount == 20 + 1 + 2 + 1 + 1 + 1, "relay: a position check per spawned object", spawnedCount .. " spawned, " .. count("^OK POS "))
    ok(count("^OK WIRE ") - count("^OK WIRE 8 EnemyWaypointActor_C") - count("^OK WIRE Ultra_Dynamic_Sky_C") == count("^OK POS ") - count("^OK POS Ultra_Dynamic_Sky_C"), "relay: every OK WIRE has an OK POS")
    ok(count("everything spawned") == 1 and MS.signal() == "done " .. wp, "relay: everything at BeginPlay, signal done", MS.signal())
    -- the game's pull of both levers (RPCUpdateTaskState) reaches the imposter mirror like an intel pickup
    MS.start(w)
    logs = {}
    pickup("DemoRelay")
    tick()
    ok(count('^OK TRAITOR "Demo Relay" task DemoRelay State=true %-> TraitorState=true %(1 task%)$') == 1, "relay: the traitor mirror follows the group's task", table.concat(lines("TRAITOR"), " | "))
    MS.stop()
end

-- a group of one (as the Crevasse) is valid
do
    local w, s = relayLevel("/Game/Mods/DemoMap/Maps/L_RelayOne.L_RelayOne", { single = true })
    load(w, s)
    local a = spawnedOf(w, "DM_ClassifiedLever_A")
    ok(count("^FAIL") == 0 and count('^OK WIRE classified Lever_Classified_C DemoRelay in "Demo Relay" marker=DM_ClassifiedLever_A .* Levers=0 manager=true') == 1, "group of one: wired, Levers=0", table.concat(lines("classified"), " | "))
    ok(a and a.Levers:GetArrayNum() == 0 and count('^OK OBJECTIVES "Demo Relay" filled by Nucleus_SetObjectives: objectives=1 tasks=1 %(DemoRelay%)$') == 1, "group of one: its task")
end
-- map service story 25: a lever group's own Journal line (TaskText on its levers)
do
    local w, s = relayLevel("/Game/Mods/DemoMap/Maps/L_RelayText.L_RelayText", { b = { area = "Demo Relay", id = "DemoRelay", text = "Pull the three classified levers." }, a = { area = "Demo Relay", id = "DemoRelay", text = "" } })
    load(w, s)
    ok(count("^FAIL") == 0, "relay text: no FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(count('^OK OBJECTIVES "Demo Relay" read back: .*DemoRelay State=false "Pull the three classified levers." imposter "Pull the three classified levers."') == 1, "relay text: the group's task shows its TaskText, in the read-back line", table.concat(lines('Demo Relay" read back'), " | "))
    ok(OBJ[managerNamed(w, "Demo Relay").__meta.__path].tasks[1].text == "Pull the three classified levers.", "relay text: the task's text in the manager")
    ok(count('^OK OBJECTIVES "Demo North" read back: .*"Recover the classified material: Demo Intel North"') == 1, "relay text: the other areas as before")
end
do -- the first non-empty text by marker name wins, whichever lever holds it; a group without keeps the derived text
    local w, s = relayLevel("/Game/Mods/DemoMap/Maps/L_RelayText2.L_RelayText2", { a = { area = "Demo Relay", id = "DemoRelay", text = "First line." }, b = { area = "Demo Relay", id = "DemoRelay", text = "Second line." } })
    load(w, s)
    ok(count("^FAIL") == 0 and count('^OK OBJECTIVES "Demo Relay" read back: .*DemoRelay State=false "First line." imposter "First line."') == 1, "relay text: differing texts, the first by marker name wins, no FAIL", table.concat(lines('Demo Relay" read back'), " | "))
    w, s = relayLevel("/Game/Mods/DemoMap/Maps/L_RelayText3.L_RelayText3")
    load(w, s)
    ok(count('^OK OBJECTIVES "Demo Relay" read back: .*DemoRelay State=false "Recover the classified material: Demo Relay"') == 1 and count("^FAIL") == 0, "relay text: no TaskText keeps the derived text")
end
-- a bad TaskText: one FAIL line per lever, that lever counts as having none, the group is still wired
for i, c in ipairs({
    { "oversize", string.rep("t", 257), "TaskText 257 characters, cap 256" },
    { "non-ASCII", "caf\195\169", "TaskText not printable ASCII" },
    { "control", "bad\ttext", "TaskText not printable ASCII" },
}) do
    local wp = "/Game/Mods/DemoMap/Maps/L_RelayTextBad" .. i .. ".L_RelayTextBad" .. i
    local w, s = relayLevel(wp, { a = { area = "Demo Relay", id = "DemoRelay", text = c[2] } })
    local okL, errL = pcall(load, w, s)
    ok(okL, "relay text " .. c[1] .. ": no Lua error escapes", errL)
    ok(count("^FAIL WIRE classified marker=DM_ClassifiedLever_A: " .. c[3] .. "; using the derived text$") == 1 and count("^FAIL") == 1, "relay text " .. c[1] .. ": one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(count('^OK OBJECTIVES "Demo Relay" read back: .*DemoRelay State=false "Recover the classified material: Demo Relay"') == 1 and ofClass(w, "Lever_Classified_C") == 2, "relay text " .. c[1] .. ": the derived text, both levers spawned")
    restWired("relay text " .. c[1])
    ok(MS.signal() == "failed 1 " .. wp, "relay text " .. c[1] .. ": signal failed 1", MS.signal())
end
do -- the other lever's valid text still names the group when one lever's text is bad
    local w, s = relayLevel("/Game/Mods/DemoMap/Maps/L_RelayTextMix.L_RelayTextMix", { a = { area = "Demo Relay", id = "DemoRelay", text = string.rep("t", 257) }, b = { area = "Demo Relay", id = "DemoRelay", text = "Good line." } })
    load(w, s)
    ok(count("^FAIL") == 1 and count('^OK OBJECTIVES "Demo Relay" read back: .*DemoRelay State=false "Good line." imposter "Good line."') == 1, "relay text: a bad text on one lever, a good one on the other: the good one", table.concat(lines("^FAIL"), " | "))
end

-- the lever area shared with an intel area: one manager, one objective with the intel and the lever task
do
    local w, s = relayLevel("/Game/Mods/DemoMap/Maps/L_RelayShared.L_RelayShared", { a = { area = "Demo North", id = "NorthLevers" }, b = { area = "Demo North", id = "NorthLevers" } })
    load(w, s)
    local north = managerNamed(w, "Demo North")
    ok(count("^FAIL") == 0 and count('^OK WIRE ObjectiveManager_C ') == 2, "shared area: two managers (no third)", table.concat(lines("ObjectiveManager_C"), " | "))
    ok(count('^OK OBJECTIVES "Demo North" filled by Nucleus_SetObjectives: objectives=1 tasks=2 %(DemoIntelNorth,NorthLevers%)$') == 1 and nativeCalls.set > 0, "shared area: one fill with N tasks", table.concat(lines("OBJECTIVES"), " | "))
    ok(count('^OK WIRE ObjectiveManager_C "Demo North" Area Name=Demo North at %(0,3000,0%) %(marker=DM_Intel_North%)$') == 1, "shared area: the manager stays at the intel marker")
    ok(north and taskIds(north) == "DemoIntelNorth,NorthLevers" and spawnedOf(w, "DM_ClassifiedLever_A").ObjectiveManager == north and spawnedOf(w, "DM_ClassifiedLever_B").ObjectiveManager == north, "shared area: the levers point at the intel area's manager")
    ok(count('^OK WIRE intel BP_CM_V4_C DemoIntelNorth in "Demo North" ') == 1, "shared area: the intel still wired")
end

-- the group's fields disagree, an id an intel uses, bad strings: FAIL lines, those skipped, no task, the rest wired
for i, c in ipairs({
    { "fields disagree", { a = { area = "Demo Relay", id = "DemoRelay" }, b = { area = "Demo Other", id = "DemoRelay" } },
        '^FAIL WIRE classified id=DemoRelay: its levers name different AreaNames %(DM_ClassifiedLever_A "Demo Relay", DM_ClassifiedLever_B "Demo Other"%); skipped$', 1, 0 },
    { "id collision", { a = { area = "Demo Relay", id = "DemoIntelNorth" }, b = { area = "Demo Relay", id = "DemoIntelNorth" } },
        '^FAIL WIRE classified id=DemoIntelNorth: UniqueIdentifier "DemoIntelNorth" is already used by DM_Intel_North; skipped$', 1, 0 },
    { "empty area", { a = { area = "", id = "DemoRelay" } }, "^FAIL WIRE classified marker=DM_ClassifiedLever_A: AreaName empty; skipped$", 1, 1 },
    { "oversize area", { b = { area = string.rep("r", 129), id = "DemoRelay" } }, "^FAIL WIRE classified marker=DM_ClassifiedLever_B: AreaName 129 characters, cap 128; skipped$", 1, 1 },
    { "empty id", { a = { area = "Demo Relay", id = "" } }, "^FAIL WIRE classified marker=DM_ClassifiedLever_A: UniqueIdentifier empty; skipped$", 1, 1 },
    { "oversize id", { a = { area = "Demo Relay", id = string.rep("x", 65) } }, "^FAIL WIRE classified marker=DM_ClassifiedLever_A: UniqueIdentifier 65 characters, cap 64; skipped$", 1, 1 },
    { "bad id", { a = { area = "Demo Relay", id = "../x" } }, "^FAIL WIRE classified marker=DM_ClassifiedLever_A: UniqueIdentifier characters outside %[A%-Za%-z0%-9_%.%-%]; skipped$", 1, 1 },
}) do
    local wp = "/Game/Mods/DemoMap/Maps/L_RelayBad" .. i .. ".L_RelayBad" .. i
    local w, s = relayLevel(wp, c[2])
    local okL, errL = pcall(load, w, s)
    ok(okL, "relay " .. c[1] .. ": no Lua error escapes", errL)
    ok(count(c[3]) == 1 and count("^FAIL") == c[4], "relay " .. c[1] .. ": one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, "Lever_Classified_C") == c[5], "relay " .. c[1] .. ": " .. c[5] .. " lever(s) spawned", ofClass(w, "Lever_Classified_C"))
    if c[5] == 0 then
        ok(count('^OK WIRE ObjectiveManager_C "Demo Relay"') == 0 and count('^OK OBJECTIVES "Demo Relay"') == 0 and count("tasks=2") == 0, "relay " .. c[1] .. ": no task, no manager for it", table.concat(lines("OBJECTIVES"), " | "))
    else
        ok(count('^OK OBJECTIVES "Demo Relay" filled by Nucleus_SetObjectives: objectives=1 tasks=1 %(DemoRelay%)$') == 1 and count("Levers=0 manager=true") == 1, "relay " .. c[1] .. ": the other lever is a group of one")
    end
    ok(count('^OK WIRE intel BP_CM_V4_C ') == 2 and count("^OK WIRE door DoorOffice_C") == 1 and count("^OK WIRE showcase ") == 1, "relay " .. c[1] .. ": intel, door and helicopter wired")
    restWired("relay " .. c[1])
    ok(MS.signal() == "failed " .. c[4] .. " " .. wp, "relay " .. c[1] .. ": signal failed " .. c[4], MS.signal())
end

-- a lever of the group doesn't spawn: the group gets no task, its spawned lever is removed
do
    spawnRefuse = { class = "Lever_Classified_C", nth = 2 }
    local w, s = relayLevel("/Game/Mods/DemoMap/Maps/L_RelaySpawn.L_RelaySpawn")
    local okL, errL = pcall(load, w, s)
    spawnRefuse = nil
    ok(okL, "relay spawn: no Lua error escapes", errL)
    ok(count("^FAIL WIRE Lever_Classified_C marker=DM_ClassifiedLever_B: spawn at %(2800,800,125%) failed %(SpawnActor refused %(test%)%)$") == 1
        and count("^FAIL WIRE classified id=DemoRelay: 1 of 2 levers didn't spawn; the group gets no task; skipped$") == 1 and count("^FAIL") == 2, "relay spawn: the spawn and the group are FAIL lines", table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, "Lever_Classified_C") == 0 and count("^OK OBJECTIVES .*DemoRelay") == 0 and count("^OK WIRE classified") == 0, "relay spawn: no lever left, no task")
    ok(count('^OK WIRE ObjectiveManager_C "Demo Relay"') == 1, "relay spawn: the area's manager still spawned (empty)")
end

-- the Demo Relay manager doesn't spawn (the third ObjectiveManager_C): the group is skipped, no lever spawned
do
    spawnRefuse = { class = "ObjectiveManager_C", nth = 3 }
    local w, s = relayLevel("/Game/Mods/DemoMap/Maps/L_RelayMgr.L_RelayMgr")
    local okL, errL = pcall(load, w, s)
    spawnRefuse = nil
    ok(okL, "relay manager refused: no Lua error escapes", errL)
    ok(count('^FAIL WIRE classified id=DemoRelay: no ObjectiveManager_C for "Demo Relay"; skipped$') == 1, "relay manager refused: the group's FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(count("^FAIL WIRE ObjectiveManager_C marker=DM_ClassifiedLever_A: spawn at ") == 1 and count("^FAIL") == 2, "relay manager refused: the spawn and the group are the only FAIL lines", table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, "Lever_Classified_C") == 0 and count("^OK WIRE classified") == 0, "relay manager refused: no lever spawned or wired")
    ok(count('^OK WIRE intel BP_CM_V4_C ') == 2 and count("^OK WIRE door DoorOffice_C") == 1 and count("^OK WIRE showcase ") == 1, "relay manager refused: intel, door and helicopter wired")
end

-- the classes don't load: only that kind fails; intel and the other kinds still wire; no task for the unwired group
for _, c in ipairs({
    { "Lever_Classified_C", "^FAIL WIRE classified: class /Game/Models/lever/Lever_Classified%.Lever_Classified_C did not load %(not found%); no lever group spawned or added as a task$" },
    { "DoorOffice_C", "^FAIL WIRE door: class /Game/BUILDINGS/VOL11_ModularOffice/Meshes/DoorOffice%.DoorOffice_C did not load %(not found%); nothing of it spawned$" },
    { "Helicopter_BP_Showcase_Landing_C", "^FAIL WIRE showcase: class /Game/Blueprints/Helicopter_BP_Showcase_Landing%.Helicopter_BP_Showcase_Landing_C did not load %(not found%); nothing of it spawned$" },
}) do
    dropClass(c[1]) unloadable[c[1]] = true
    local w, s = relayLevel("/Game/Mods/DemoMap/Maps/L_RelayClass_" .. c[1] .. ".L_RelayClass_" .. c[1])
    local okL, errL = pcall(load, w, s)
    unloadable[c[1]] = nil
    ok(okL, "class " .. c[1] .. " missing: no Lua error escapes", errL)
    ok(count(c[2]) == 1 and count("^FAIL") == 1, "class " .. c[1] .. " missing: one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, c[1]) == 0 and count('^OK WIRE intel BP_CM_V4_C ') == 2, "class " .. c[1] .. " missing: none spawned, intel wired")
    restWired("class " .. c[1] .. " missing")
    if c[1] == "Lever_Classified_C" then
        ok(count('^OK WIRE ObjectiveManager_C "Demo Relay"') == 0 and count('^OK OBJECTIVES "Demo Relay"') == 0 and count('^OK WIRE ObjectiveManager_C ') == 2 and count("^OK WIRE door ") == 1 and count("^OK WIRE showcase ") == 1, "class Lever_Classified_C missing: no Demo Relay manager or task; door and helicopter wired")
    else
        ok(count('^OK OBJECTIVES "Demo Relay" filled') == 1 and count("^OK WIRE classified ") == 2, "class " .. c[1] .. " missing: the lever group still wired")
    end
end

-- the travel's GC dropped the lever class: the intel section waits for the map load, then wires everything
do
    local w, s = relayLevel("/Game/Mods/DemoMap/Maps/L_RelayDefer.L_RelayDefer")
    dropClass("Lever_Classified_C")
    local before
    load(w, s, { beforeLoadMap = function() before = count("^OK WIRE classified") + count("^OK WIRE intel ") end })
    ok(before == 0 and count("deferred until the map has loaded %(classes not in memory%): intel") == 1, "relay deferred: the intel section waits at BeginPlay", table.concat(lines("MAPSETUP"), " | "))
    ok(count("^FAIL") == 0 and count("^OK WIRE classified ") == 2 and count('^OK WIRE intel BP_CM_V4_C ') == 2 and count('^OK WIRE ObjectiveManager_C ') == 3, "relay deferred: everything wired after the map load", table.concat(lines("^FAIL"), " | "))
end

-- a level without the new markers: no new line, no lookup of their classes at BeginPlay
do
    local w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_NoRelay.L_NoRelay")
    load(w, s)
    ok(count("WIRE classified") == 0 and count("Lever_Classified") == 0 and count("DoorOffice") == 0 and count("Showcase") == 0 and count("WIRE door") == 0 and count("WIRE showcase") == 0 and count("^FAIL") == 0, "no new markers: no new line", table.concat(logs, " | "))
end

-- client: a lever-only area gets its Area Name from the local markers; a group the host skips isn't waited for
do
    NET.server, NET.standalone = false, false
    local w, s = relayLevel("/Game/Mods/DemoMap/Maps/L_RelayClient.L_RelayClient")
    marker(w, "ClassifiedLever", "DM_ClassifiedLever_X", { 0, 0, 0 }, 0, { AreaName = str("Demo Bad"), UniqueIdentifier = str("DemoIntelSouth") })
    load(w, s)
    MS.start(w)
    wc = w
    local relayM = clientManager("ObjectiveManager_C_R", { "DemoRelay" })
    clientManager("ObjectiveManager_C_N3", { "DemoIntelNorth" })
    clientManager("ObjectiveManager_C_S3", { "DemoIntelSouth" })
    logs = {}
    tick(2)
    ok(relayM["Area Name"]:ToString() == "Demo Relay" and count('^OK AREANAME ObjectiveManager_C_R Area Name="Demo Relay" set locally') == 1, "client relay: the lever-only area named locally", table.concat(lines("AREANAME"), " | "))
    ok(count("^OK AREANAME") == 3 and count("^FAIL") == 0, "client relay: three areas, the skipped group not counted")
    local realFind, looks = FindAllOf, 0
    FindAllOf = function(n, ...) if n == "ObjectiveManager_C" then looks = looks + 1 end return realFind(n, ...) end
    tick(2)
    FindAllOf = realFind
    ok(looks == 0, "client relay: done once the three areas are set", looks)
    ok(ofClass(w, "Lever_Classified_C") == 0 and count("WIRE") == 0, "client relay: nothing spawned")
    MS.stop()
    NET.server, NET.standalone = true, false
end

-- ================================================================ core story 52: Inside (BP_Inside_C, the game's indoor volume)
NET.server, NET.standalone = true, false
-- UE's rotator to unit axes (FRotationMatrix rows: forward, right, up), degrees.
local function axesOf(r)
    local p, y, rl = math.rad(r.Pitch), math.rad(r.Yaw), math.rad(r.Roll)
    local sp, cp, sy, cy, sr, cr = math.sin(p), math.cos(p), math.sin(y), math.cos(y), math.sin(rl), math.cos(rl)
    return { X = cp * cy, Y = cp * sy, Z = sp }, { X = sr * sp * cy - cr * sy, Y = sr * sp * sy + cr * cy, Z = -sr * cp },
        { X = -(cr * sp * cy + sr * sy), Y = cy * sr - cr * sp * sy, Z = cr * cp }
end
-- An Inside marker: at { x, y, z }, scale { x, y, z }, rotation { Pitch, Yaw, Roll } (default 0), heated (default true;
-- pass the string "nil" for an unset value).
local function insideMarker(w, name, at, scale, r, heated)
    local h = heated
    if h == nil then h = true elseif h == "nil" then h = nil end
    local m = marker(w, "Inside", name, at, 0, { Heated = h })
    local rr = r or { Pitch = 0, Yaw = 0, Roll = 0 }
    local f, rt, u = axesOf(rr)
    m.__meta.K2_GetActorRotation = function() return { Pitch = rr.Pitch, Yaw = rr.Yaw, Roll = rr.Roll } end
    m.__meta.GetActorScale3D = function() return { X = scale[1], Y = scale[2], Z = scale[3] } end
    m.__meta.GetActorForwardVector = function() return f end
    m.__meta.GetActorRightVector = function() return rt end
    m.__meta.GetActorUpVector = function() return u end
    return m
end
-- The kit's demo: a heated box, a cold one and a pair sharing the face Y = 3000 (all scale (8, 8, 3), base at Z 0).
local function insideLevel(path, opts)
    opts = opts or {}
    local w, s = demoLevel(path)
    insideMarker(w, "DM_InsideHeated", { -4800, 2000, 0 }, { 8, 8, 3 })
    insideMarker(w, "DM_InsideCold", { -4800, 4000, 0 }, { 8, 8, 3 }, nil, false)
    insideMarker(w, "DM_InsidePairA", { -3200, 2600, 0 }, { 8, 8, 3 })
    insideMarker(w, "DM_InsidePairB", { -3200, 3400, 0 }, { 8, 8, 3 })
    if opts.extra then opts.extra(w) end
    return w, s
end
local function near(a, b) return math.abs(a - b) < 1e-6 end
local function idx(list) return table.concat(list, ",") end

-- pure: the box (centre, half extent) and the bad sizes
do
    local X, Y, Z = axesOf({ Pitch = 0, Yaw = 0, Roll = 0 })
    local b, why = MS.insideBox({ X = 100, Y = 200, Z = 0 }, { X = 8, Y = 8, Z = 3 }, { X, Y, Z })
    ok(b and near(b.c.X, 100) and near(b.c.Y, 200) and near(b.c.Z, 150) and b.h.X == 400 and b.h.Y == 400 and b.h.Z == 150, "inside box: (8,8,3) at Z 0 -> centre 150 up, extent (400,400,150)", why)
    -- pitched 90 degrees: the box's up is world -X... its centre moves along the marker's up vector, not world Z
    local f, r, u = axesOf({ Pitch = 90, Yaw = 0, Roll = 0 })
    b = MS.insideBox({ X = 0, Y = 0, Z = 0 }, { X = 2, Y = 4, Z = 6 }, { f, r, u })
    ok(b and near(b.c.X, -300) and math.abs(b.c.Y) < 1e-6 and math.abs(b.c.Z) < 1e-6 and b.h.X == 100 and b.h.Y == 200 and b.h.Z == 300, "inside box: centre along the marker's up vector (pitch 90)", b and (b.c.X .. "," .. b.c.Z))
    ok(MS.insideBox({ X = 0, Y = 0, Z = 0 }, { X = 500, Y = 1, Z = 1 }, { X, Y, Z }) ~= nil, "inside box: half extent 25000 is the cap, allowed")
    for _, c in ipairs({
        { { X = 0, Y = 8, Z = 3 }, "scale X=0 (each axis must be a number over 0)" },
        { { X = 8, Y = -1, Z = 3 }, "scale Y=-1 (each axis must be a number over 0)" },
        { { X = 8, Y = 8, Z = 0 / 0 }, "scale Z=nan (each axis must be a number over 0)" },
        { { X = math.huge, Y = 8, Z = 3 }, "scale X=inf (each axis must be a number over 0)" },
        { { X = 8, Y = 8 }, "scale Z=nil (each axis must be a number over 0)" },
        { { X = 8, Y = 500.5, Z = 3 }, "half extent Y=25025 uu, cap 25000" },
        { nil, "scale unreadable" },
    }) do
        local got, w2 = MS.insideBox({ X = 0, Y = 0, Z = 0 }, c[1], { X, Y, Z })
        ok(got == nil and w2 == c[2], "inside box: refused " .. c[2], w2)
    end
    local got, w3 = MS.insideBox(nil, { X = 1, Y = 1, Z = 1 }, { X, Y, Z })
    ok(got == nil and w3 == "location unreadable", "inside box: no location", w3)
    got, w3 = MS.insideBox({ X = 0, Y = 0, Z = 0 }, { X = 1, Y = 1, Z = 1 }, nil)
    ok(got == nil and w3 == "rotation unreadable", "inside box: no rotation", w3)
end

-- pure: the links (SAT, the gap, symmetric, self first, pairwise)
do
    local function B(x, y, z, sx, sy, sz, yaw, pitch)
        local f, r, u = axesOf({ Pitch = pitch or 0, Yaw = yaw or 0, Roll = 0 })
        return (MS.insideBox({ X = x, Y = y, Z = z }, { X = sx, Y = sy, Z = sz }, { f, r, u }))
    end
    -- the demo pair: Y 2200..3000 and 3000..3800 share the face Y = 3000
    local l = MS.insideLinks({ B(-3200, 2600, 0, 8, 8, 3), B(-3200, 3400, 0, 8, 8, 3) })
    ok(idx(l[1]) == "1,2" and idx(l[2]) == "2,1", "links: a touching pair lists [self, other] both ways", idx(l[1]) .. " / " .. idx(l[2]))
    -- faces 40 uu apart (linked) and 60 uu apart (not)
    l = MS.insideLinks({ B(0, 0, 0, 2, 2, 2), B(240, 0, 0, 2, 2, 2) })
    ok(idx(l[1]) == "1,2" and idx(l[2]) == "2,1", "links: a 40 uu gap is linked")
    l = MS.insideLinks({ B(0, 0, 0, 2, 2, 2), B(260, 0, 0, 2, 2, 2) })
    ok(idx(l[1]) == "1" and idx(l[2]) == "2", "links: a 60 uu gap is not")
    -- exactly 50 uu apart: linked (touching after the inflation)
    l = MS.insideLinks({ B(0, 0, 0, 2, 2, 2), B(250, 0, 0, 2, 2, 2) })
    ok(idx(l[1]) == "1,2", "links: exactly 50 uu is linked")
    -- overlapping
    l = MS.insideLinks({ B(0, 0, 0, 4, 4, 4), B(100, 100, 0, 4, 4, 4) })
    ok(idx(l[1]) == "1,2" and idx(l[2]) == "2,1", "links: overlapping boxes")
    -- one above the other (the upper one's base on the lower one's top): linked
    l = MS.insideLinks({ B(0, 0, 0, 4, 4, 3), B(0, 0, 300, 4, 4, 3) })
    ok(idx(l[1]) == "1,2", "links: stacked boxes touch")
    -- yaw 45: two 200 uu cubes whose corners overlap (centres 270 apart on the diagonal's axis: corner reach 141 each)
    l = MS.insideLinks({ B(0, 0, 0, 2, 2, 2, 45), B(270, 0, 0, 2, 2, 2, 45) }, 0)
    ok(idx(l[1]) == "1,2", "links: rotated boxes whose corners overlap (gap 0)")
    -- not AABB: a yaw-45 box and an aligned one whose axis-aligned bounds overlap but whose shapes are about 41 uu apart
    -- along the diagonal face (so not linked with gap 0; a 50 uu gap would link them)
    local a, b = B(0, 0, 0, 2, 2, 2, 45), B(200, 200, 0, 2, 2, 2, 0)
    l = MS.insideLinks({ a, b }, 0)
    ok(idx(l[1]) == "1", "links: bounds overlap, the shapes don't (SAT, not AABB)")
    -- symmetric whichever box is inflated, and pairwise only: A-B and B-C linked, A-C not
    l = MS.insideLinks({ B(0, 0, 0, 2, 2, 2), B(200, 0, 0, 2, 2, 2), B(400, 0, 0, 2, 2, 2) })
    ok(idx(l[1]) == "1,2" and idx(l[2]) == "2,1,3" and idx(l[3]) == "3,2", "links: pairwise, no transitive closure, in list order", idx(l[1]) .. " / " .. idx(l[2]) .. " / " .. idx(l[3]))
    l = MS.insideLinks({ B(0, 0, 0, 2, 2, 2, 30), B(230, 40, 0, 1, 3, 2, 70) })
    local l2 = MS.insideLinks({ B(230, 40, 0, 1, 3, 2, 70), B(0, 0, 0, 2, 2, 2, 30) })
    ok(#l[1] == #l2[2] and #l[2] == #l2[1], "links: the same answer in either order")
    ok(#MS.insideLinks({}) == 0, "links: no boxes")
end

-- the demo's four boxes: spawned at their centres, NoHeater, NearbyInside self first, the extents last, OK lines
do
    local wp = "/Game/Mods/DemoMap/Maps/L_Inside.L_Inside"
    local w, s = insideLevel(wp)
    INSIDE.events, INSIDE.setReplicates = {}, 0
    spawnedCount = 0
    local okL, errL = pcall(load, w, s)
    ok(okL, "inside: no Lua error escapes", errL)
    ok(count("^FAIL") == 0, "inside: no FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(count("^OK WIRE inside DM_InsideHeated heated=true nearby=1 extent=400,400,150$") == 1, "inside: the heated box", table.concat(lines("inside"), " | "))
    ok(count("^OK WIRE inside DM_InsideCold heated=false nearby=1 extent=400,400,150$") == 1, "inside: the cold box")
    ok(count("^OK WIRE inside DM_InsidePairA heated=true nearby=2 extent=400,400,150$") == 1 and count("^OK WIRE inside DM_InsidePairB heated=true nearby=2 extent=400,400,150$") == 1, "inside: the pair, nearby=2 each")
    for _, n in ipairs({ "DM_InsideHeated", "DM_InsideCold", "DM_InsidePairA", "DM_InsidePairB" }) do
        ok(count("^OK POS BP_Inside_C marker=" .. n .. " distance=0%.000 yaw=0%.000$") == 1, "inside: OK POS " .. n)
    end
    local heated, cold, pa, pb = spawnedOf(w, "DM_InsideHeated"), spawnedOf(w, "DM_InsideCold"), spawnedOf(w, "DM_InsidePairA"), spawnedOf(w, "DM_InsidePairB")
    ok(heated and cold and pa and pb, "inside: W.spawned holds all four")
    local hl = heated and heated:K2_GetActorLocation()
    ok(hl and hl.X == -4800 and hl.Y == 2000 and hl.Z == 150, "inside: centred 150 uu up", hl and (hl.X .. "," .. hl.Y .. "," .. hl.Z))
    ok(heated and heated.NoHeater == false and cold and cold.NoHeater == true, "inside: NoHeater = not Heated")
    ok(heated and heated.NearbyInside:GetArrayNum() == 1 and heated.NearbyInside[1] == heated, "inside: a lone box lists itself")
    ok(pa and pb and pa.NearbyInside[1] == pa and pa.NearbyInside[2] == pb and pb.NearbyInside[1] == pb and pb.NearbyInside[2] == pa, "inside: the pair, self first, symmetric")
    ok(heated and heated.Box.BoxExtent.X == 400 and heated.Box.BoxExtent.Z == 150 and heated.Box.updated == true, "inside: SetBoxExtent(extent, true)")
    -- the order: every NoHeater, then every NearbyInside, then every SetBoxExtent
    local firstExtent, lastOther = math.huge, 0
    for i, e in ipairs(INSIDE.events) do
        if e:find("^extent") then firstExtent = math.min(firstExtent, i) else lastOther = i end
    end
    ok(#INSIDE.events == 12 and lastOther < firstExtent and INSIDE.events[1]:find("^noheater") and INSIDE.events[5]:find("^nearby"), "inside: NoHeater, NearbyInside, then SetBoxExtent", table.concat(INSIDE.events, " | "))
    ok(INSIDE.setReplicates == 0 and heated and heated.bReplicates == false, "inside: not made to replicate")
    ok(count("^OK POS ") == spawnedCount and spawnedCount == 20 + 4 + 1, "inside: a position check per spawned object", spawnedCount .. " spawned, " .. count("^OK POS "))
    ok(count("^ORDER .*spawned before it: computer,door,generator,inside,intel,items,lever,pump,scanner,service,showcase,spawner,vehicle,waypoints") == 1, "inside: ORDER lists the inside section", table.concat(lines("^ORDER"), " | "))
    ok(MS.signal() == "done " .. wp, "inside: signal done", MS.signal())
end

-- a rotated box (yaw 45, pitch 10): spawned at the centre along its up vector with the marker's rotation
do
    local w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_InsideRot.L_InsideRot")
    insideMarker(w, "DM_InsideTilted", { 1000, 1000, 0 }, { 4, 6, 2 }, { Pitch = 10, Yaw = 45, Roll = 5 })
    load(w, s)
    local a = spawnedOf(w, "DM_InsideTilted")
    local _, _, u = axesOf({ Pitch = 10, Yaw = 45, Roll = 5 })
    local at = a and a:K2_GetActorLocation()
    local r = a and a:K2_GetActorRotation()
    ok(at and near(at.X, 1000 + u.X * 100) and near(at.Y, 1000 + u.Y * 100) and near(at.Z, u.Z * 100), "inside rotated: centre along the up vector")
    ok(r and r.Pitch == 10 and r.Yaw == 45 and r.Roll == 5, "inside rotated: the marker's full rotation")
    ok(count("^OK WIRE inside DM_InsideTilted heated=true nearby=1 extent=200,300,100$") == 1 and count("^OK POS BP_Inside_C marker=DM_InsideTilted distance=0%.000 yaw=0%.000$") == 1, "inside rotated: OK WIRE and POS", table.concat(lines("Tilted"), " | "))
end

-- bad sizes and a bad Heated: that marker skipped; the others still spawn and link
for i, c in ipairs({
    { "zero scale", { 0, 8, 3 }, true, "^FAIL WIRE inside DM_InsideBad: bad size %(scale X=0 %(each axis must be a number over 0%)%); skipped$" },
    { "negative scale", { 8, 8, -1 }, true, "^FAIL WIRE inside DM_InsideBad: bad size %(scale Z=%-1 %(each axis must be a number over 0%)%); skipped$" },
    { "NaN scale", { 8, 0 / 0, 3 }, true, "^FAIL WIRE inside DM_InsideBad: bad size %(scale Y=nan %(each axis must be a number over 0%)%); skipped$" },
    { "oversized", { 501, 8, 3 }, true, "^FAIL WIRE inside DM_InsideBad: bad size %(half extent X=25050 uu, cap 25000%); skipped$" },
    { "Heated a number", { 8, 8, 3 }, 1, "^FAIL WIRE inside DM_InsideBad: Heated is number, not a boolean; skipped$" },
    { "Heated unset", { 8, 8, 3 }, "nil", "^FAIL WIRE inside DM_InsideBad: Heated is unreadable, not a boolean; skipped$" },
}) do
    local wp = "/Game/Mods/DemoMap/Maps/L_InsideBad" .. i .. ".L_InsideBad" .. i
    -- the bad box overlaps the pair, so a spawned one would change their nearby count
    local w, s = insideLevel(wp, { extra = function(lw) insideMarker(lw, "DM_InsideBad", { -3200, 3000, 0 }, c[2], nil, c[3]) end })
    local okL, errL = pcall(load, w, s)
    ok(okL, "inside " .. c[1] .. ": no Lua error escapes", errL)
    ok(count(c[4]) == 1 and count("^FAIL") == 1, "inside " .. c[1] .. ": one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(spawnedOf(w, "DM_InsideBad") == nil and ofClass(w, "BP_Inside_C") == 4, "inside " .. c[1] .. ": skipped, the four others spawned", ofClass(w, "BP_Inside_C"))
    ok(count("^OK WIRE inside DM_InsidePairA heated=true nearby=2 ") == 1 and count("^OK WIRE inside DM_InsideHeated heated=true nearby=1 ") == 1, "inside " .. c[1] .. ": the others linked as before")
    restWired("inside " .. c[1])
    ok(MS.signal() == "failed 1 " .. wp, "inside " .. c[1] .. ": signal failed 1", MS.signal())
end

-- SetBoxExtent throws: that box's FAIL line names it; the rest stays wired
do
    INSIDE.throwExtent = true
    local w, s = insideLevel("/Game/Mods/DemoMap/Maps/L_InsideExtent.L_InsideExtent")
    local okL, errL = pcall(load, w, s)
    INSIDE.throwExtent = false
    ok(okL, "inside extent refused: no Lua error escapes", errL)
    ok(count("^FAIL WIRE inside DM_InsideHeated BP_Inside_C: NoHeater=false %(want false%) nearby=1 %(want 1%) extent=32,32,32 %(want 400,400,150%) SetBoxExtent: SetBoxExtent refused %(test%)$") == 1
        and count("^FAIL WIRE inside ") == 4 and count("^FAIL") == 4, "inside extent refused: a FAIL line per box", table.concat(lines("^FAIL"), " | "))
    restWired("inside extent refused")
end

-- the class: not in memory at BeginPlay (deferred, wired after the map load); missing for good (only inside fails)
do
    local w, s = insideLevel("/Game/Mods/DemoMap/Maps/L_InsideDefer.L_InsideDefer")
    dropClass("BP_Inside_C")
    local before
    load(w, s, { beforeLoadMap = function() before = count("^OK WIRE inside ") end })
    ok(before == 0 and count("deferred until the map has loaded %(classes not in memory%): inside") == 1, "inside deferred: waits at BeginPlay", table.concat(lines("MAPSETUP"), " | "))
    ok(count("^FAIL") == 0 and count("^OK WIRE inside ") == 4 and count("^OK POS BP_Inside_C ") == 4, "inside deferred: wired after the map load", table.concat(lines("^FAIL"), " | "))
end
do
    dropClass("BP_Inside_C") unloadable.BP_Inside_C = true
    local w, s = insideLevel("/Game/Mods/DemoMap/Maps/L_InsideClass.L_InsideClass")
    local okL, errL = pcall(load, w, s)
    unloadable.BP_Inside_C = nil
    ok(okL, "inside class missing: no Lua error escapes", errL)
    ok(count("^FAIL WIRE inside: class /Game/Gameplay/FrostbiteSystem/BP_Inside%.BP_Inside_C did not load %(not found%); nothing of it spawned$") == 1 and count("^FAIL") == 1, "inside class missing: one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, "BP_Inside_C") == 0 and count('^OK WIRE intel BP_CM_V4_C ') == 2, "inside class missing: none spawned, intel wired")
    restWired("inside class missing")
end

-- a client spawns no box
do
    NET.server, NET.standalone = false, false
    local w, s = insideLevel("/Game/Mods/DemoMap/Maps/L_InsideClient.L_InsideClient")
    load(w, s)
    ok(ofClass(w, "BP_Inside_C") == 0 and count("WIRE inside") == 0, "inside client: nothing spawned")
    NET.server, NET.standalone = true, false
end

-- ================================================================ core story 54: vehicles, the fuel pump and the gas can
do
    local V = MS.checkVehicle
    ok(V(40, false) == 40 and select(2, V(0, true)) == true and V(100, false) == 100, "vehicle settings: 40, 0 and 100 accepted")
    for _, c in ipairs({ { 0 / 0, "Fuel nan isn't a number in 0..100" }, { -1, "Fuel -1 isn't a number in 0..100" }, { 100.5, "Fuel 100.5 isn't a number in 0..100" },
        { "40", "Fuel 40 isn't a number in 0..100" }, { nil, "Fuel unreadable isn't a number in 0..100" } }) do
        local a, b, why = V(c[1], false)
        ok(a == nil and b == nil and why == c[2], "vehicle settings: refused " .. tostring(c[1]), why)
    end
    local a, _, why = V(50, 1)
    ok(a == nil and why == "InfiniteFuel is number, not a boolean", "vehicle settings: InfiniteFuel 1 refused", why)
    a, _, why = V(50, nil)
    ok(a == nil and why == "InfiniteFuel is unreadable, not a boolean", "vehicle settings: InfiniteFuel unset refused", why)
end
-- The kit's demo spots: a snowmobile (Fuel 40, the marker pitched and rolled: the vehicle takes its yaw only), a snowcat
-- (InfiniteFuel), a pump (pitched: it takes the full rotation) and a gas can (Item 2).
local function vehicleMarker(w, kind, name, at, r, fields)
    local m = marker(w, kind, name, at, 0, fields)
    local rr = r or { Pitch = 0, Yaw = 0, Roll = 0 }
    m.__meta.K2_GetActorRotation = function() return { Pitch = rr.Pitch, Yaw = rr.Yaw, Roll = rr.Roll } end
    return m
end
local function vehicleLevel(path, opts)
    opts = opts or {}
    local w, s = demoLevel(path)
    vehicleMarker(w, "Snowmobile", "DM_Snowmobile", { 3400, 1800, 0 }, { Pitch = 10, Yaw = 30, Roll = 5 }, { Fuel = 40, InfiniteFuel = false })
    vehicleMarker(w, "Snowcat", "DM_Snowcat", { 3400, -1900, 0 }, { Pitch = 0, Yaw = -90, Roll = 0 }, { Fuel = 100, InfiniteFuel = true })
    vehicleMarker(w, "FuelPump", "DM_FuelPump", { 3400, 2800, 0 }, { Pitch = 5, Yaw = 15, Roll = 0 })
    marker(w, "Item", "DM_Item_GasCan", { -1600, -2400, 0 }, 0, { Item = 0, ItemName = str("GasCan") })
    if opts.extra then opts.extra(w) end
    return w, s
end
local function fuelOf(w, n) local a = spawnedOf(w, n) return a and a.Fuel end

-- the demo: lifted, yaw only, the fuel held after BeginPlay's roll, the pump and the can wired, OK POS for each
do
    local wp = "/Game/Mods/DemoMap/Maps/L_Vehicles.L_Vehicles"
    local w, s = vehicleLevel(wp)
    spawnedCount, VEH.calls, VEH.setReplicates = 0, {}, 0
    local refs0 = refs
    local okL, errL = pcall(load, w, s)
    ok(okL, "vehicles: no Lua error escapes", errL)
    ok(count("^FAIL") == 0, "vehicles: no FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(count("^OK WIRE snowmobile BP_Snowmobile_C marker=DM_Snowmobile at %(3400,1800,100%) fuel=40%.00 infinite=false bReplicates=true$") == 1, "vehicles: the snowmobile at fuel 40", table.concat(lines("WIRE snow"), " | "))
    ok(count("^OK WIRE snowcat BP_Snowcat_C marker=DM_Snowcat at %(3400,%-1900,100%) fuel=100%.00 infinite=true bReplicates=true$") == 1, "vehicles: the snowcat at fuel 100, infinite")
    ok(count("^OK WIRE pump GasPump_Interactable_C marker=DM_FuelPump at %(3400,2800,0%) bReplicates=true Fuel=100%.00 NN_GasPump=ok$") == 1, "vehicles: the pump", table.concat(lines("pump"), " | "))
    ok(count("^OK WIRE item marker=DM_Item_GasCan ItemName=GasCan Item_GasCanster_C at %(%-1600,%-2400,") == 1, "vehicles: the gas can is the item GasCan")
    for _, c in ipairs({ { "BP_Snowmobile_C", "DM_Snowmobile" }, { "BP_Snowcat_C", "DM_Snowcat" }, { "GasPump_Interactable_C", "DM_FuelPump" }, { "Item_GasCanster_C", "DM_Item_GasCan" } }) do
        ok(count("^OK POS " .. c[1] .. " marker=" .. c[2] .. " distance=0%.000 yaw=0%.000$") == 1, "vehicles: OK POS " .. c[2])
    end
    local sm, sc, pump, can = spawnedOf(w, "DM_Snowmobile"), spawnedOf(w, "DM_Snowcat"), spawnedOf(w, "DM_FuelPump"), spawnedOf(w, "DM_Item_GasCan")
    local sl, sr = sm and sm:K2_GetActorLocation(), sm and sm:K2_GetActorRotation()
    ok(sl and sl.X == 3400 and sl.Y == 1800 and sl.Z == 100, "vehicles: lifted 100 uu", sl and (sl.X .. "," .. sl.Y .. "," .. sl.Z))
    ok(sr and sr.Pitch == 0 and sr.Yaw == 30 and sr.Roll == 0, "vehicles: the marker's yaw only", sr and (sr.Pitch .. "," .. sr.Yaw .. "," .. sr.Roll))
    local pr, pl = pump and pump:K2_GetActorRotation(), pump and pump:K2_GetActorLocation()
    ok(pr and pr.Pitch == 5 and pr.Yaw == 15 and pl.Z == 0, "vehicles: the pump at the marker's full transform")
    ok(sm and sm.Fuel == 40 and sc and sc.Fuel == 100 and can and can.Fuel == 100, "vehicles: fuel 40 and 100 after BeginPlay's roll; the can keeps 100")
    ok(#VEH.calls == 2 and VEH.calls[1]:find("SetFuelLevelMulti 40", 1, true) and VEH.calls[2]:find("SetFuel 100", 1, true), "vehicles: each through its own setter, once", table.concat(VEH.calls, " | "))
    ok(VEH.setReplicates == 0, "vehicles: nothing made to replicate")
    ok(#MS.state().fuel == 1 and refs == refs0 + 1, "vehicles: one keeper handle (the snowcat)", #MS.state().fuel)
    ok(count("^OK POS ") == spawnedCount and spawnedCount == 20 + 4 + 1, "vehicles: a position check per spawned object", spawnedCount .. " spawned, " .. count("^OK POS "))
    ok(count("^ORDER .*spawned before it: computer,door,generator,inside,intel,items,lever,pump,scanner,service,showcase,spawner,vehicle,waypoints") == 1, "vehicles: ORDER lists pump and vehicle", table.concat(lines("^ORDER"), " | "))
    ok(MS.signal() == "done " .. wp, "vehicles: signal done", MS.signal())
    ok(MS.start(w), "vehicles: the loop starts")

    -- the keeper: nothing while full; below 99 back to 100 (one OK line for the first refill); 99 and 200 left alone;
    -- the snowmobile (not infinite) never touched
    logs, VEH.calls = {}, {}
    tick()
    ok(#VEH.calls == 0, "keeper: a full tank is left alone")
    sc.Fuel = 50 tick()
    ok(sc.Fuel == 100 and count("^OK FUEL kept BP_Snowcat_C marker=DM_Snowcat 50%.00 %-> 100$") == 1, "keeper: 50 -> 100, one OK line", table.concat(logs, " | "))
    sc.Fuel = 30 tick()
    ok(sc.Fuel == 100 and count("^OK FUEL") == 1 and #VEH.calls == 2, "keeper: the second refill is silent", #VEH.calls)
    sc.Fuel = 99 tick()
    ok(sc.Fuel == 99 and #VEH.calls == 2, "keeper: 99 isn't below the threshold")
    sc.Fuel = 98.9 tick()
    ok(sc.Fuel == 100 and #VEH.calls == 3, "keeper: 98.9 is refilled")
    sc.Fuel = 200 tick()
    ok(sc.Fuel == 200 and #VEH.calls == 3, "keeper: a perk's 200 is left alone")
    sm.Fuel = 10 tick()
    ok(sm.Fuel == 10 and #VEH.calls == 3, "keeper: a vehicle without InfiniteFuel isn't kept")
    -- the vehicle is destroyed: dropped once, its handle freed
    local frees0 = frees
    kill(sc)
    tick() tick()
    ok(count("^WARN FUEL BP_Snowcat_C marker=DM_Snowcat gone; dropped from the keeper$") == 1 and frees == frees0 + 1 and #MS.state().fuel == 0, "keeper: a gone vehicle dropped once, handle freed", table.concat(lines("FUEL"), " | "))
    ok(count("^FAIL") == 0, "keeper: no FAIL line")
    MS.stop()
end

-- a keeper setter that throws: one FAIL FUEL line, the vehicle no longer kept; a new world frees the handles left
do
    local w, s = vehicleLevel("/Game/Mods/DemoMap/Maps/L_VehKeep.L_VehKeep")
    load(w, s)
    local sc = spawnedOf(w, "DM_Snowcat")
    logs = {}
    VEH.throwSetter = true
    sc.Fuel = 20 tick() tick()
    VEH.throwSetter = false
    ok(count("^FAIL FUEL BP_Snowcat_C marker=DM_Snowcat: SetFuel failed %(SetFuel refused %(test%)%); no longer kept$") == 1 and #MS.state().fuel == 0, "keeper: a throwing setter fails once and drops it", table.concat(logs, " | "))
    local w2, s2 = vehicleLevel("/Game/Mods/DemoMap/Maps/L_VehKeep2.L_VehKeep2")
    load(w2, s2)
    ok(#MS.state().fuel == 1, "keeper: the next world keeps its own snowcat")
    local frees0 = frees
    local w3, s3 = demoLevel("/Game/Mods/DemoMap/Maps/L_VehKeep3.L_VehKeep3")
    load(w3, s3)
    ok(frees == frees0 + 1 and #MS.state().fuel == 0, "keeper: a new world frees the previous world's handles", frees - frees0)
end

-- bad settings: that marker skipped, the others (and the rest of the level) wired
for i, c in ipairs({
    { "Fuel NaN", "Snowmobile", { Fuel = 0 / 0, InfiniteFuel = false }, "^FAIL WIRE snowmobile DM_VehBad: Fuel nan isn't a number in 0%.%.100; skipped$" },
    { "Fuel below 0", "Snowmobile", { Fuel = -5, InfiniteFuel = false }, "^FAIL WIRE snowmobile DM_VehBad: Fuel %-5 isn't a number in 0%.%.100; skipped$" },
    { "Fuel over 100", "Snowcat", { Fuel = 150, InfiniteFuel = false }, "^FAIL WIRE snowcat DM_VehBad: Fuel 150 isn't a number in 0%.%.100; skipped$" },
    { "Fuel a string", "Snowcat", { Fuel = "full", InfiniteFuel = false }, "^FAIL WIRE snowcat DM_VehBad: Fuel full isn't a number in 0%.%.100; skipped$" },
    { "InfiniteFuel a number", "Snowmobile", { Fuel = 50, InfiniteFuel = 1 }, "^FAIL WIRE snowmobile DM_VehBad: InfiniteFuel is number, not a boolean; skipped$" },
    { "InfiniteFuel unset", "Snowcat", { Fuel = 50 }, "^FAIL WIRE snowcat DM_VehBad: InfiniteFuel is unreadable, not a boolean; skipped$" },
}) do
    local wp = "/Game/Mods/DemoMap/Maps/L_VehBad" .. i .. ".L_VehBad" .. i
    local w, s = vehicleLevel(wp, { extra = function(lw) vehicleMarker(lw, c[2], "DM_VehBad", { 0, 5000, 0 }, nil, c[3]) end })
    local okL, errL = pcall(load, w, s)
    ok(okL, "vehicle " .. c[1] .. ": no Lua error escapes", errL)
    ok(count(c[4]) == 1 and count("^FAIL") == 1, "vehicle " .. c[1] .. ": one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(spawnedOf(w, "DM_VehBad") == nil and count("^OK WIRE snowmobile ") == 1 and count("^OK WIRE snowcat ") == 1 and count("^OK WIRE pump ") == 1, "vehicle " .. c[1] .. ": skipped, the others wired")
    restWired("vehicle " .. c[1])
    ok(MS.signal() == "failed 1 " .. wp, "vehicle " .. c[1] .. ": signal failed 1", MS.signal())
end

-- the pump's own fuel as BeginPlay rolled it (0..100) is fine; one that isn't a number in 0..100 fails its WIRE line
for _, c in ipairs({ { 33.4819, true }, { 0 / 0, false }, { 150, false } }) do
    VEH.pumpFuel = c[1]
    local w, s = vehicleLevel("/Game/Mods/DemoMap/Maps/L_PumpFuel" .. tostring(c[2]) .. tostring(c[1]):gsub("%W", "") .. ".L_PumpFuel")
    load(w, s)
    VEH.pumpFuel = nil
    if c[2] then ok(count("^OK WIRE pump GasPump_Interactable_C marker=DM_FuelPump at %(3400,2800,0%) bReplicates=true Fuel=33%.48 NN_GasPump=ok$") == 1 and count("^FAIL") == 0, "pump: its rolled fuel 33.48 is fine", table.concat(lines("pump"), " | "))
    else ok(count("^FAIL WIRE pump GasPump_Interactable_C marker=DM_FuelPump .* %(want true, 0%.%.100, a component%)$") == 1 and count("^OK POS GasPump_Interactable_C ") == 1, "pump: fuel " .. tostring(c[1]) .. " fails its WIRE line, still placed", table.concat(lines("pump"), " | ")) end
end

-- the setter missing: the vehicle stays with the game's random fuel and isn't kept
do
    VEH.noSetter = true
    local w, s = vehicleLevel("/Game/Mods/DemoMap/Maps/L_VehNoSetter.L_VehNoSetter")
    local okL, errL = pcall(load, w, s)
    VEH.noSetter = false
    ok(okL, "setter missing: no Lua error escapes", errL)
    ok(count("^FAIL WIRE snowmobile BP_Snowmobile_C marker=DM_Snowmobile fuel setter: SetFuelLevelMulti .*; it keeps the game's random fuel 37%.5$") == 1
        and count("^FAIL WIRE snowcat BP_Snowcat_C marker=DM_Snowcat fuel setter: SetFuel .*; it keeps the game's random fuel 63%.25$") == 1 and count("^FAIL") == 2,
        "setter missing: one FAIL line per vehicle", table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, "BP_Snowmobile_C") == 1 and ofClass(w, "BP_Snowcat_C") == 1 and fuelOf(w, "DM_Snowcat") == 63.25 and #MS.state().fuel == 0, "setter missing: the vehicles stay, none kept")
    ok(count("^OK POS BP_Snowmobile_C ") == 1 and count("^OK WIRE pump ") == 1, "setter missing: still placed, the pump wired")
end
-- a readback off by more than 0.01: FAIL WIRE, the vehicle stays
do
    VEH.readOffset = 0.5
    local w, s = vehicleLevel("/Game/Mods/DemoMap/Maps/L_VehReadback.L_VehReadback")
    load(w, s)
    VEH.readOffset = 0
    ok(count("^FAIL WIRE snowmobile BP_Snowmobile_C marker=DM_Snowmobile at %(3400,1800,100%): fuel=40%.50 %(want 40%.00%) bReplicates=true %(want true%); the vehicle stays$") == 1
        and count("^FAIL") == 2 and ofClass(w, "BP_Snowmobile_C") == 1 and #MS.state().fuel == 0, "readback off: FAIL WIRE, the vehicle stays", table.concat(lines("^FAIL"), " | "))
end

-- an InfiniteFuel vehicle whose weak handle can't be made: one FAIL FUEL line, nothing kept, the vehicle stays
do
    refFail = "no handle (test)"
    local wp = "/Game/Mods/DemoMap/Maps/L_VehNoRef.L_VehNoRef"
    local w, s = vehicleLevel(wp)
    local okL, errL = pcall(load, w, s)
    refFail = nil
    ok(okL, "no handle: no Lua error escapes", errL)
    ok(count("^FAIL FUEL BP_Snowcat_C marker=DM_Snowcat: no weak handle %(no handle %(test%)%); InfiniteFuel isn't kept$") == 1 and count("^FAIL") == 1
        and count("^OK WIRE snowcat ") == 1 and #MS.state().fuel == 0 and ofClass(w, "BP_Snowcat_C") == 1, "no handle: one FAIL FUEL line, nothing kept, the snowcat stays", table.concat(lines("FUEL"), " | "))
    ok(MS.signal() == "failed 1 " .. wp, "no handle: signal failed 1", MS.signal())
end
-- vehicles that don't replicate as spawned: FAIL WIRE each (want true), they stay, none kept
do
    VEH.noReplicate = true
    local w, s = vehicleLevel("/Game/Mods/DemoMap/Maps/L_VehNoRep.L_VehNoRep")
    load(w, s)
    VEH.noReplicate = false
    ok(count("^FAIL WIRE snowmobile BP_Snowmobile_C marker=DM_Snowmobile at %(3400,1800,100%): fuel=40%.00 %(want 40%.00%) bReplicates=false %(want true%); the vehicle stays$") == 1
        and count("^FAIL WIRE snowcat BP_Snowcat_C marker=DM_Snowcat at .* bReplicates=false %(want true%); the vehicle stays$") == 1 and count("^FAIL") == 2,
        "not replicated: one FAIL WIRE per vehicle", table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, "BP_Snowmobile_C") == 1 and ofClass(w, "BP_Snowcat_C") == 1 and #MS.state().fuel == 0 and VEH.setReplicates == 0, "not replicated: they stay, none kept, nothing made to replicate")
end
-- a pump without its NN_GasPump component: FAIL WIRE pump, still placed
do
    VEH.noPumpComp = true
    local w, s = vehicleLevel("/Game/Mods/DemoMap/Maps/L_PumpNoComp.L_PumpNoComp")
    load(w, s)
    VEH.noPumpComp = false
    ok(count("^FAIL WIRE pump GasPump_Interactable_C marker=DM_FuelPump .* NN_GasPump=missing %(want true, 0%.%.100, a component%)$") == 1 and count("^FAIL") == 1
        and count("^OK POS GasPump_Interactable_C ") == 1, "pump without NN_GasPump: FAIL WIRE, still placed", table.concat(lines("pump"), " | "))
end

-- a class missing for good: only that kind fails
do
    dropClass("BP_Snowcat_C") unloadable.BP_Snowcat_C = true
    local w, s = vehicleLevel("/Game/Mods/DemoMap/Maps/L_VehClass.L_VehClass")
    local okL, errL = pcall(load, w, s)
    unloadable.BP_Snowcat_C = nil
    ok(okL, "snowcat class missing: no Lua error escapes", errL)
    ok(count("^FAIL WIRE vehicle: class /Game/Snowmobile/Blueprints/BP_Snowcat%.BP_Snowcat_C did not load %(not found%); no Snowcat spawned$") == 1 and count("^FAIL") == 1,
        "snowcat class missing: one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, "BP_Snowcat_C") == 0 and count("^OK WIRE snowmobile ") == 1 and count("^OK WIRE pump ") == 1 and count("^OK WIRE item marker=DM_Item_GasCan ") == 1, "snowcat class missing: the others wired")
    restWired("snowcat class missing")
end
do
    dropClass("GasPump_Interactable_C") unloadable.GasPump_Interactable_C = true
    local w, s = vehicleLevel("/Game/Mods/DemoMap/Maps/L_PumpClass.L_PumpClass")
    local okL, errL = pcall(load, w, s)
    unloadable.GasPump_Interactable_C = nil
    ok(okL, "pump class missing: no Lua error escapes", errL)
    ok(count("^FAIL WIRE pump: class /Game/Gameplay/gassation/GasPump_Interactable%.GasPump_Interactable_C did not load %(not found%); nothing of it spawned$") == 1 and count("^FAIL") == 1,
        "pump class missing: one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(count("^OK WIRE snowmobile ") == 1 and count("^OK WIRE snowcat ") == 1, "pump class missing: the vehicles wired")
end
-- not in memory at BeginPlay: deferred, wired after the map load
do
    local w, s = vehicleLevel("/Game/Mods/DemoMap/Maps/L_VehDefer.L_VehDefer")
    MS.preload() -- the pump's class again (the case above left it unloaded)
    dropClass("BP_Snowmobile_C")
    local before
    load(w, s, { beforeLoadMap = function() before = count("^OK WIRE snow") end })
    ok(before == 0 and count("deferred until the map has loaded %(classes not in memory%): vehicle") == 1, "vehicle deferred: waits at BeginPlay", table.concat(lines("MAPSETUP"), " | "))
    ok(count("^FAIL") == 0 and count("^OK WIRE snowmobile ") == 1 and count("^OK WIRE snowcat ") == 1, "vehicle deferred: wired after the map load", table.concat(lines("^FAIL"), " | "))
end
-- a client spawns nothing and keeps nothing
do
    NET.server, NET.standalone = false, false
    local w, s = vehicleLevel("/Game/Mods/DemoMap/Maps/L_VehClient.L_VehClient")
    VEH.calls = {}
    load(w, s)
    MS.start(w)
    tick(3)
    ok(ofClass(w, "BP_Snowmobile_C") == 0 and ofClass(w, "BP_Snowcat_C") == 0 and ofClass(w, "GasPump_Interactable_C") == 0 and count("WIRE snow") == 0, "vehicle client: nothing spawned")
    ok(#VEH.calls == 0 and #MS.state().fuel == 0 and count("FUEL") == 0, "vehicle client: no keeper")
    MS.stop()
    NET.server, NET.standalone = true, false
end

-- ================================================================ map service story 21: hand-scanner doors (Scanner marker)
NET.server, NET.standalone = true, false
-- The demo level plus two Door markers, each with its own Scanner (opts.extra(w, doors) adds more markers).
local function scannerLevel(path, opts)
    opts = opts or {}
    local w, s = demoLevel(path)
    local d1 = marker(w, "Door", "DM_Door_A", { -1000, -1500, 0 }, 45)
    local d2 = marker(w, "Door", "DM_Door_B", { -1000, -2500, 0 }, 90)
    marker(w, "Scanner", "DM_Scanner_A", { -900, -1500, 100 }, 45, { Door = d1 })
    marker(w, "Scanner", "DM_Scanner_B", { -900, -2500, 100 }, 90, { Door = d2 })
    if opts.extra then opts.extra(w, { d1, d2 }) end
    return w, s
end
do
    SCN.calls = {}
    local wp = "/Game/Mods/DemoMap/Maps/L_Scanner.L_Scanner"
    local w, s = scannerLevel(wp)
    spawnedCount = 0
    local okL, errL = pcall(load, w, s)
    ok(okL and count("^FAIL") == 0, "scanner: no Lua error, no FAIL line", errL or table.concat(lines("^FAIL"), " | "))
    for _, c in ipairs({ { "A", -900, -1500 }, { "B", -900, -2500 } }) do
        ok(count("^OK WIRE bp_keypad_C marker=DM_Scanner_" .. c[1] .. " at %(%" .. c[2] .. ",%" .. c[3] .. ",100%) bReplicates=true %(spawned with true%) Door=DoorOffice_C_%d+ Locked%?=true$") == 1,
            "scanner " .. c[1] .. ": wired, its door locked", table.concat(lines("bp_keypad"), " | "))
        ok(count("^OK POS bp_keypad_C marker=DM_Scanner_" .. c[1] .. " distance=0%.000 yaw=0%.000$") == 1, "scanner " .. c[1] .. ": at its marker, 0 distance")
    end
    local da, db = spawnedOf(w, "DM_Door_A"), spawnedOf(w, "DM_Door_B")
    local sa, sb = spawnedOf(w, "DM_Scanner_A"), spawnedOf(w, "DM_Scanner_B")
    ok(sa and sb and sa.Door == da and sb.Door == db, "scanner: each names its own door")
    ok(da and db and da["Locked?"] == true and db["Locked?"] == true, "scanner: both doors locked")
    ok(table.concat(SCN.calls, ",") == "false,true,false,true", "scanner: ToggleEquipment(false) then (true), per scanner", table.concat(SCN.calls, ","))
    ok(count("^OK WIRE door DoorOffice_C marker=DM_Door_A at .* Locked%?=false$") == 1, "scanner: the door's own WIRE line still reads Locked?=false")
    ok(count("^OK POS ") == spawnedCount and spawnedCount == 20 + 4 + 1, "scanner: a position check per spawned object", spawnedCount .. " spawned, " .. count("^OK POS "))
    ok(MS.signal() == "done " .. wp and count("everything spawned") == 1, "scanner: everything at BeginPlay, signal done", MS.signal())
end
-- pure: the Door check
do
    local sp = { ["/L:DM_Door"] = "/L:Door_1" }
    local function chk(e) return MS.checkScannerDoor(e, sp) end
    ok(chk({ path = "/L:DM_Door", kind = "Door", world = true }) == "/L:Door_1", "checkScannerDoor: a spawned Door marker")
    local a, why = chk({})
    ok(a == nil and why:find("^Door is not set"), "checkScannerDoor: empty", why)
    a, why = chk(nil)
    ok(a == nil and why:find("^Door is not set"), "checkScannerDoor: nil", why)
    a, why = chk({ path = "/L:DM_Lever" })
    ok(a == nil and why:find("is not one of Nucleus's markers"), "checkScannerDoor: not a marker at all", why)
    a, why = chk({ path = "/L:DM_Lever", kind = "Lever", world = true })
    ok(a == nil and why:find("is a Lever marker, not a Door marker"), "checkScannerDoor: another kind", why)
    a, why = chk({ path = "/O:DM_Door", kind = "Door", world = false })
    ok(a == nil and why:find("is not in this level"), "checkScannerDoor: another level", why)
    a, why = chk({ path = "/L:DM_Door2", kind = "Door", world = true })
    ok(a == nil and why:find("has no spawned door"), "checkScannerDoor: no spawned door", why)
    a, why = chk({ path = string.rep("x", 300), kind = "Door", world = true })
    ok(a == nil and #why < 160, "checkScannerDoor: a long path is capped in the message", why and #why)
end
-- bad markers: no Door, a non-Door marker, a Door in another level, a Door marker whose spawn failed: one FAIL each, skipped,
-- the rest (the two good scanners) still wired
do
    local other = newWorld("/Game/Maps/OtherScn.OtherScn")
    local otherDoor = marker(other, "Door", "DM_Door_Other", { 0, 0, 0 })
    local wp = "/Game/Mods/DemoMap/Maps/L_ScannerBad.L_ScannerBad"
    local w, s = scannerLevel(wp, { extra = function(lw)
        marker(lw, "Scanner", "DM_Scanner_C_NoDoor", { 0, 0, 0 })
        marker(lw, "Scanner", "DM_Scanner_D_Lever", { 0, 0, 0 }, 0, { Door = objects[lw.__meta.__path .. ":PersistentLevel.DM_Lever"] })
        marker(lw, "Scanner", "DM_Scanner_E_Other", { 0, 0, 0 }, 0, { Door = otherDoor })
        local nospawn = marker(lw, "Door", "DM_Door_Z_Refused", { 0, 0, 0 })
        marker(lw, "Scanner", "DM_Scanner_F_NoSpawn", { 0, 0, 0 }, 0, { Door = nospawn })
    end })
    spawnRefuse = { class = "DoorOffice_C", nth = 3 } -- the third door (DM_Door_Z_Refused sorts last) fails to spawn
    local okL, errL = pcall(load, w, s)
    spawnRefuse = nil
    ok(okL, "scanner bad: no Lua error escapes", errL)
    ok(count("^FAIL WIRE scanner marker=DM_Scanner_C_NoDoor: Door is not set") == 1, "scanner bad: no Door is one FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(count("^FAIL WIRE scanner marker=DM_Scanner_D_Lever: Door %(DM_Lever%) is a Lever marker, not a Door marker; skipped$") == 1, "scanner bad: a non-Door marker", table.concat(lines("^FAIL"), " | "))
    ok(count("^FAIL WIRE scanner marker=DM_Scanner_E_Other: Door %(DM_Door_Other%) is not in this level; skipped$") == 1, "scanner bad: a Door of another level")
    ok(count("^FAIL WIRE scanner marker=DM_Scanner_F_NoSpawn: Door %(DM_Door_Z_Refused%) has no spawned door; skipped$") == 1, "scanner bad: a door whose spawn failed", table.concat(lines("^FAIL"), " | "))
    ok(count("^FAIL") == 5, "scanner bad: those four plus the door's own spawn FAIL, nothing else", table.concat(lines("^FAIL"), " | "))
    ok(count("^OK WIRE bp_keypad_C ") == 2 and ofClass(w, "bp_keypad_C") == 2, "scanner bad: the two good scanners still wired, the bad ones not spawned")
    restWired("scanner bad")
    ok(MS.signal() == "failed 5 " .. wp, "scanner bad: signal failed 5", MS.signal())
end
-- a dead Door actor
do
    local wp = "/Game/Mods/DemoMap/Maps/L_ScannerDead.L_ScannerDead"
    local w, s = scannerLevel(wp)
    local dead = marker(w, "Door", "DM_Door_Dead", { 0, 0, 0 })
    marker(w, "Scanner", "DM_Scanner_Dead", { 0, 0, 0 }, 0, { Door = dead })
    kill(dead)
    load(w, s)
    ok(count("^FAIL WIRE scanner marker=DM_Scanner_Dead: Door is not set") == 1 and count("^FAIL") == 1 and count("^OK WIRE bp_keypad_C ") == 2, "scanner dead door: one FAIL line, the rest wired", table.concat(lines("^FAIL"), " | "))
end
-- two scanners naming one door are allowed
do
    local w, s = scannerLevel("/Game/Mods/DemoMap/Maps/L_ScannerTwo.L_ScannerTwo", { extra = function(lw, doors) marker(lw, "Scanner", "DM_Scanner_C_Same", { 0, 0, 0 }, 0, { Door = doors[1] }) end })
    load(w, s)
    ok(count("^FAIL") == 0 and count("^OK WIRE bp_keypad_C ") == 3 and ofClass(w, "bp_keypad_C") == 3, "scanner: two scanners naming one door are allowed", table.concat(lines("^FAIL"), " | "))
end
-- the lock isn't applied: FAIL, the scanner stays (visible), one line each
do
    SCN.noLock = true
    local w, s = scannerLevel("/Game/Mods/DemoMap/Maps/L_ScannerNoLock.L_ScannerNoLock")
    load(w, s)
    SCN.noLock = false
    ok(count("^FAIL WIRE bp_keypad_C marker=DM_Scanner_A .* Locked%?=false %(want true, the door, true%)$") == 1 and count("^FAIL WIRE bp_keypad_C marker=DM_Scanner_B ") == 1 and count("^FAIL") == 2,
        "scanner lock not applied: one FAIL per scanner", table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, "bp_keypad_C") == 2 and count("^OK POS bp_keypad_C ") == 2, "scanner lock not applied: the scanners are kept and placed")
end
-- ToggleEquipment throws: FAIL naming it, the scanner kept
do
    SCN.throwToggle = true
    local w, s = scannerLevel("/Game/Mods/DemoMap/Maps/L_ScannerThrow.L_ScannerThrow")
    local okL, errL = pcall(load, w, s)
    SCN.throwToggle = false
    ok(okL and count("^FAIL WIRE bp_keypad_C marker=DM_Scanner_A .* ToggleEquipment: ToggleEquipment refused %(test%)$") == 1 and count("^FAIL") == 2 and ofClass(w, "bp_keypad_C") == 2,
        "scanner ToggleEquipment throws: one FAIL per scanner, kept", errL or table.concat(lines("^FAIL"), " | "))
end
-- a scanner that doesn't replicate as spawned is made to (the log says which)
do
    SCN.noReplicate, SCN.setReplicates = true, 0
    local w, s = scannerLevel("/Game/Mods/DemoMap/Maps/L_ScannerRep.L_ScannerRep")
    load(w, s)
    SCN.noReplicate = false
    ok(count("^FAIL") == 0 and SCN.setReplicates == 2 and count("bReplicates=true %(spawned with false%) Door=") == 2, "scanner: not replicating as spawned: made to, one OK line each", table.concat(lines("scanner"), " | "))
end
-- a scanner that stays non-replicating, and a Door the game doesn't take: one FAIL each, the scanner kept
do
    SCN.noReplicate, SCN.stuckReplicates = true, true
    local w, s = scannerLevel("/Game/Mods/DemoMap/Maps/L_ScannerStuck.L_ScannerStuck")
    load(w, s)
    SCN.noReplicate, SCN.stuckReplicates = false, false
    ok(count("^FAIL WIRE bp_keypad_C marker=DM_Scanner_A .* bReplicates=false ") == 1 and count("^FAIL") == 2 and ofClass(w, "bp_keypad_C") == 2,
        "scanner that stays non-replicating: one FAIL per scanner, kept", table.concat(lines("^FAIL"), " | "))
end
do
    SCN.refuseDoor = true
    local w, s = scannerLevel("/Game/Mods/DemoMap/Maps/L_ScannerRefuse.L_ScannerRefuse")
    load(w, s)
    SCN.refuseDoor = false
    ok(count("^FAIL WIRE bp_keypad_C marker=DM_Scanner_A .* Door=not set") == 1 and count("^FAIL") == 2 and ofClass(w, "bp_keypad_C") == 2,
        "scanner whose Door the game ignores: one FAIL per scanner, kept", table.concat(lines("^FAIL"), " | "))
end
-- the class doesn't load: only the scanner kind fails
do
    dropClass("bp_keypad_C") unloadable.bp_keypad_C = true
    local w, s = scannerLevel("/Game/Mods/DemoMap/Maps/L_ScannerClass.L_ScannerClass")
    local okL, errL = pcall(load, w, s)
    unloadable.bp_keypad_C = nil
    ok(okL and count("^FAIL WIRE scanner: class /Game/Gameplay/bp_keypad%.bp_keypad_C did not load %(not found%); nothing of it spawned$") == 1 and count("^FAIL") == 1,
        "scanner class missing: one FAIL line", errL or table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, "bp_keypad_C") == 0 and count("^OK WIRE door ") == 2, "scanner class missing: the doors wired")
    MS.preload()
end
-- the door's class isn't in memory at BeginPlay: the scanner defers with it, both wired after the map load
do
    local w, s = scannerLevel("/Game/Mods/DemoMap/Maps/L_ScannerDefer.L_ScannerDefer")
    MS.preload()
    dropClass("DoorOffice_C")
    local before
    load(w, s, { beforeLoadMap = function() before = count("^OK WIRE door") + count("^OK WIRE bp_keypad_C") end })
    ok(before == 0 and count("deferred until the map has loaded %(classes not in memory%): door, scanner") == 1, "scanner deferred with its door: waits at BeginPlay", table.concat(lines("MAPSETUP"), " | "))
    ok(count("^FAIL") == 0 and count("^OK WIRE door ") == 2 and count("^OK WIRE bp_keypad_C ") == 2, "scanner deferred: wired after the map load", table.concat(lines("^FAIL"), " | "))
    local sa, da = spawnedOf(w, "DM_Scanner_A"), spawnedOf(w, "DM_Door_A")
    ok(sa and da and sa.Door == da and da["Locked?"] == true, "scanner deferred: Door set, door locked")
    MS.preload()
end
-- a client (and a standalone game) spawns nothing
for _, net in ipairs({ { false, false, "client" }, { true, true, "standalone" } }) do
    NET.server, NET.standalone = net[1], net[2]
    local w, s = scannerLevel("/Game/Mods/DemoMap/Maps/L_ScannerNet" .. net[3] .. ".L_ScannerNet" .. net[3])
    load(w, s)
    ok(ofClass(w, "bp_keypad_C") == 0 and ofClass(w, "DoorOffice_C") == 0 and count("WIRE scanner") == 0 and count("bp_keypad_C") == 0, "scanner " .. net[3] .. ": nothing spawned")
    NET.server, NET.standalone = true, false
end

-- ================================================================ core story 57: the evac pairs to <Core>_MapEvac
-- The demo level plus a second computer with its own Landing and a third with none (skipped: no pair).
local function evacLevel(path)
    local w, s = demoLevel(path)
    local lp = w.__meta.__path .. ":PersistentLevel."
    local land2 = marker(w, "Landing", "DM_Landing2", { 2000, -56000, 50 })
    marker(w, "Computer", "DM_Computer2", { 1500, 0, 0 }, 0, { LocationName = str("Far Computer"), Landing = land2, ReinforcementStart = objects[lp .. "PS_02"] })
    marker(w, "Computer", "DM_Computer_X", { 3000, 0, 0 }, 0, { LocationName = str("No Landing"), ReinforcementStart = objects[lp .. "PS_03"] })
    return w, s
end
local function same(a, want)
    if a.n ~= #want then return false end
    for i = 1, #want do if a[i] ~= want[i] then return false end end
    return true
end
-- the first Landing carries the class defaults (250 m, 50 m), the second has no such property: both the stock 25000 and 5000 uu
local EVAC_WANT = { 1000, 1000, 0, -1000, 3500, 0, 25000, 5000, 1500, 0, 0, 2000, -56000, 50, 25000, 5000 }
-- pure: computers with a valid Landing, in marker order, the one without skipped; nothing logged
do
    local w = evacLevel("/Game/Mods/DemoMap/Maps/L_EvacPure.L_EvacPure")
    logs = {}
    local list, n, over = MS.evacPairs(w)
    ok(n == 2 and over == false and #list == 16, "evac pairs: two computers with a Landing, the third skipped", n)
    ok(same(table.pack(table.unpack(list)), EVAC_WANT), "evac pairs: computer then Landing, in marker order", table.concat(list, ","))
    ok(#logs == 0, "evac pairs: nothing logged", table.concat(logs, " | "))
    local cap = MS.EVAC_MAX
    MS.EVAC_MAX = 1
    list, n, over = MS.evacPairs(w)
    MS.EVAC_MAX = cap
    ok(n == 1 and over == true and #list == 8, "evac pairs: the cap keeps the first and says so", n)
    local stockW = newWorld("/Game/Maps/EvacStock.EvacStock")
    list, n = MS.evacPairs(stockW)
    ok(n == 0 and #list == 0, "evac pairs: a world without computers has none")
end
-- map service story 26: a Landing's own StartHeight and StartDistance (metres) go in as uu; bad values are one FAIL line each
-- (the Landing once, even when two computers share it) and the default; the evac still arms
do
    local function landingOf(path, f)
        local w = evacLevel(path)
        local lp = w.__meta.__path .. ":PersistentLevel."
        f(objects[lp .. "DM_Landing"], objects[lp .. "DM_Landing2"], w, lp)
        logs = {}
        return MS.evacPairs(w)
    end
    local list, n, over, problems = landingOf("/Game/Mods/DemoMap/Maps/L_EvacSet.L_EvacSet", function(l1, l2) l1.StartHeight, l1.StartDistance = 60, 40 l2.StartHeight, l2.StartDistance = 10, 0 end)
    ok(n == 2 and #problems == 0 and list[7] == 6000 and list[8] == 4000 and list[15] == 1000 and list[16] == 0, "evac start: 60 m and 40 m -> 6000 and 4000 uu; 10 m and 0 -> 1000 and 0", table.concat(list, ","))
    list, n, over, problems = landingOf("/Game/Mods/DemoMap/Maps/L_EvacEdge.L_EvacEdge", function(l1, l2) l1.StartHeight, l1.StartDistance = 1000, 1000 l2.StartHeight, l2.StartDistance = 10.5, 0.25 end)
    ok(#problems == 0 and list[7] == 100000 and list[8] == 100000 and list[15] == 1050 and list[16] == 25, "evac start: 1000 m is accepted, so are fractions", table.concat(list, ","))
    -- a Landing whose class has no such setting: UE4SS answers a userdata placeholder (VM run), which is the default, no problem
    list, n, over, problems = landingOf("/Game/Mods/DemoMap/Maps/L_EvacOld.L_EvacOld", function(l1, l2) l1.StartHeight, l1.StartDistance = io.stdout, io.stdout l2.StartHeight, l2.StartDistance = io.stderr, io.stderr end)
    ok(n == 2 and #problems == 0 and list[7] == 25000 and list[8] == 5000 and list[15] == 25000 and list[16] == 5000, "evac start: a missing property (a userdata placeholder) is the default, no problem", table.concat(problems, " | "))
    local BAD = { { "below the floor", 9.99, 250, "StartHeight" }, { "above the ceiling", 1000.01, 250, "StartHeight" }, { "zero height", 0, 250, "StartHeight" },
        { "negative height", -60, 250, "StartHeight" }, { "NaN height", 0 / 0, 250, "StartHeight" }, { "infinite height", math.huge, 250, "StartHeight" },
        { "string height", "60", 250, "StartHeight" }, { "boolean height", true, 250, "StartHeight" }, { "table height", {}, 250, "StartHeight" }, { "function height", print, 250, "StartHeight" } }
    local BADD = { { "negative distance", -1, "StartDistance" }, { "distance above the ceiling", 1000.5, "StartDistance" }, { "NaN distance", 0 / 0, "StartDistance" },
        { "-inf distance", -math.huge, "StartDistance" }, { "string distance", "40", "StartDistance" }, { "boolean distance", false, "StartDistance" } }
    for _, b in ipairs(BAD) do
        list, n, over, problems = landingOf("/Game/Mods/DemoMap/Maps/L_EvacBad.L_EvacBad", function(l1) l1.StartHeight, l1.StartDistance = b[2], 40 end)
        ok(n == 2 and #problems == 1 and problems[1]:find("^Landing marker=DM_Landing: StartHeight ") and problems[1]:find("; using 250 m$") and list[7] == 25000 and list[8] == 4000,
            "evac start: " .. b[1] .. " is one problem, the default height, the distance kept", table.concat(problems, " | ") .. " / " .. tostring(list[7]) .. "," .. tostring(list[8]))
    end
    for _, b in ipairs(BADD) do
        list, n, over, problems = landingOf("/Game/Mods/DemoMap/Maps/L_EvacBadD.L_EvacBadD", function(l1) l1.StartHeight, l1.StartDistance = 60, b[2] end)
        ok(n == 2 and #problems == 1 and problems[1]:find("^Landing marker=DM_Landing: StartDistance ") and problems[1]:find("; using 50 m$") and list[7] == 6000 and list[8] == 5000,
            "evac start: " .. b[1] .. " is one problem, the default distance, the height kept", table.concat(problems, " | ") .. " / " .. tostring(list[7]) .. "," .. tostring(list[8]))
    end
    list, n, over, problems = landingOf("/Game/Mods/DemoMap/Maps/L_EvacBoth.L_EvacBoth", function(l1) l1.StartHeight, l1.StartDistance = 5, 5000 end)
    ok(#problems == 2 and list[7] == 25000 and list[8] == 5000, "evac start: both bad is two problems and both defaults", table.concat(problems, " | "))
    -- a second computer on the same bad Landing: one problem, not two
    list, n, over, problems = landingOf("/Game/Mods/DemoMap/Maps/L_EvacShared.L_EvacShared", function(l1, l2, w, lp)
        l1.StartHeight = 5
        marker(w, "Computer", "DM_Computer3", { 2500, 0, 0 }, 0, { LocationName = str("Shared"), Landing = l1, ReinforcementStart = objects[lp .. "PS_03"] })
    end)
    ok(n == 3 and #problems == 1 and list[23] == 25000, "evac start: two computers on one bad Landing give one problem", n .. " " .. #problems)
    -- the whole flow: a bad value is one FAIL EVAC line and the evac still arms with the defaults
    NET.server, NET.standalone = true, false
    local w, s = evacLevel("/Game/Mods/DemoMap/Maps/L_EvacBadFlow.L_EvacBadFlow")
    local lp = w.__meta.__path .. ":PersistentLevel."
    objects[lp .. "DM_Landing"].StartHeight = 5000
    objects[lp .. "DM_Landing2"].StartDistance = "far"
    EVAC.calls = {}
    load(w, s)
    ok(#EVAC.calls == 1 and same(EVAC.calls[1], EVAC_WANT) and count("^OK EVAC armed 2 computer%(s%)$") == 1, "evac bad start: armed with the defaults", table.concat(lines("EVAC"), " | "))
    ok(count("^FAIL EVAC Landing marker=DM_Landing: StartHeight 5000 isn't in 10..1000 m; using 250 m$") == 1
        and count("^FAIL EVAC Landing marker=DM_Landing2: StartDistance is string, not a number; using 50 m$") == 1, "evac bad start: one FAIL EVAC line per bad value", table.concat(lines("EVAC"), " | "))
end
-- host: one call with both pairs, one OK EVAC armed line; a doubled LoadMap calls nothing more
do
    NET.server, NET.standalone = true, false
    local w, s = evacLevel("/Game/Mods/DemoMap/Maps/L_EvacHost.L_EvacHost")
    EVAC.calls = {}
    load(w, s)
    ok(#EVAC.calls == 1 and same(EVAC.calls[1], EVAC_WANT), "evac host: one call with both pairs", #EVAC.calls)
    ok(count("^OK EVAC armed 2 computer%(s%)$") == 1 and count("EVAC") == 1, "evac host: one OK EVAC armed 2 line", table.concat(lines("EVAC"), " | "))
    ok(count("^FAIL WIRE BP_Radio_C marker=DM_Computer_X: no Landing set; skipped") == 1, "evac host: the computer without a Landing is still the computer section's FAIL line")
    MS.onLoadMap(w)
    ok(#EVAC.calls == 1 and count("EVAC") == 1, "evac host: a doubled LoadMap arms once per world")
    ok(isAlive(objects["/Game/VigilanteContent/Vehicles/West_Heli_UH60A/BP_West_Heli_UH60A_Showcase.BP_West_Heli_UH60A_Showcase_C"]), "evac host: the helicopter's class loaded")
end
-- client: the same pairs from the level's own markers, nothing spawned
do
    NET.server, NET.standalone = false, false
    local w, s = evacLevel("/Game/Mods/DemoMap/Maps/L_EvacClient.L_EvacClient")
    EVAC.calls = {}
    spawnedCount = 0
    load(w, s)
    ok(spawnedCount == 0 and #EVAC.calls == 1 and same(EVAC.calls[1], EVAC_WANT), "evac client: one call with both pairs, nothing spawned", #EVAC.calls)
    ok(count("^OK EVAC armed 2 computer%(s%)$") == 1 and count("^FAIL") == 0, "evac client: one OK EVAC armed 2 line, no FAIL", table.concat(lines("EVAC"), " | "))
    -- a client that joins without the Start marker's BeginPlay (LoadMap only) arms too
    local w2 = evacLevel("/Game/Mods/DemoMap/Maps/L_EvacClient2.L_EvacClient2")
    EVAC.calls = {}
    logs = {}
    MS.onLoadMap(w2)
    ok(#EVAC.calls == 1 and count("^OK EVAC armed 2 computer%(s%)$") == 1 and count("^FAIL") == 0, "evac client: armed from the LoadMap alone", table.concat(logs, " | "))
    NET.server, NET.standalone = true, false
end
-- a stock world: the pairs cleared (no arguments), no EVAC line; a failed travel calls nothing
do
    local stockE = newWorld("/Game/Maps/SmallMap2.SmallMap2")
    EVAC.calls = {}
    load(stockE, nil)
    ok(#EVAC.calls == 1 and EVAC.calls[1].n == 0, "evac stock: cleared with no arguments", #EVAC.calls)
    ok(count("EVAC") == 0, "evac stock: no EVAC line", table.concat(logs, " | "))
    EVAC.calls = {}
    logs = {}
    MS.onLoadMap(nil)
    ok(#EVAC.calls == 0, "evac failed travel: no call")
    -- the clear refused: one WARN, nothing escapes
    EVAC.throw = "Nucleus_MapEvac refused: called off the game thread"
    local okS = pcall(load, stockE, nil)
    EVAC.throw = nil
    ok(okS and count("^WARN MAPSETUP EVAC clearing the pairs failed: Nucleus_MapEvac refused") == 1 and count("^FAIL") == 0, "evac stock: a refused clear is one WARN", table.concat(logs, " | "))
end
-- the native answers nil, why: one FAIL EVAC line per world, the signal counts it, the rest is set up
do
    local why = "/Game/VigilanteContent/Vehicles/West_Heli_UH60A/BP_West_Heli_UH60A_Showcase.BP_West_Heli_UH60A_Showcase_C:ReceiveBeginPlay is not loaded"
    EVAC.why = why
    local w, s = evacLevel("/Game/Mods/DemoMap/Maps/L_EvacNil.L_EvacNil")
    load(w, s)
    MS.onLoadMap(w)
    EVAC.why = nil
    ok(count("^FAIL EVAC " .. why:gsub("%p", "%%%0") .. "; the evac helicopter flies as the game makes it$") == 1 and count("EVAC") == 1, "evac not loaded: one FAIL EVAC line", table.concat(lines("EVAC"), " | "))
    ok(count("^OK WIRE BP_Radio_C") == 2 and MS.signal() == "failed 2 /Game/Mods/DemoMap/Maps/L_EvacNil.L_EvacNil", "evac not loaded: the radios wired, the signal counts it", MS.signal())
end
-- the native raises (a bad value reached it): one FAIL EVAC line, nothing escapes
do
    EVAC.throw = "Nucleus_MapEvac: argument 5 is out of range (2e+07; |v| <= 10000000)"
    local w, s = evacLevel("/Game/Mods/DemoMap/Maps/L_EvacThrow.L_EvacThrow")
    local okL, errL = pcall(load, w, s)
    EVAC.throw = nil
    ok(okL and count("^FAIL EVAC Nucleus_MapEvac: argument 5 is out of range") == 1, "evac native raises: one FAIL EVAC line", errL or table.concat(lines("EVAC"), " | "))
end
-- kit world A armed, then kit world B's helicopter class doesn't load: one FAIL EVAC line, no OK, and the native gets a
-- clearing call (no arguments), so A's pairs don't stay armed in B
do
    local wa, sa = evacLevel("/Game/Mods/DemoMap/Maps/L_EvacA.L_EvacA")
    EVAC.calls = {}
    load(wa, sa)
    ok(#EVAC.calls == 1 and EVAC.calls[1].n == 16 and count("^OK EVAC armed 2 computer%(s%)$") == 1, "evac world A: armed", #EVAC.calls)
    local heli = "BP_West_Heli_UH60A_Showcase_C"
    dropClass(heli) unloadable[heli] = true
    local w, s = evacLevel("/Game/Mods/DemoMap/Maps/L_EvacClass.L_EvacClass")
    EVAC.calls = {}
    load(w, s)
    unloadable[heli] = nil
    ok(#EVAC.calls == 1 and EVAC.calls[1].n == 0, "evac class missing in world B: the native cleared (one call, no arguments)", #EVAC.calls)
    ok(count("^FAIL EVAC BP_West_Heli_UH60A_Showcase_C did not load %(not found%)") == 1 and count("EVAC") == 1, "evac class missing: one FAIL EVAC line, no OK", table.concat(lines("EVAC"), " | "))
end
-- the native arms fewer pairs than it was given: one FAIL EVAC line, no OK, cleared
do
    local saved = Nucleus_MapEvac
    local calls = {}
    Nucleus_MapEvac = function(...) local a = table.pack(...) calls[#calls + 1] = a if a.n == 0 then return 0 end return 1 end
    local w, s = evacLevel("/Game/Mods/DemoMap/Maps/L_EvacShort.L_EvacShort")
    load(w, s)
    Nucleus_MapEvac = saved
    ok(count("^FAIL EVAC the native armed 1 of 2 pair%(s%)") == 1 and count("^OK EVAC") == 0 and count("EVAC") == 1, "evac short: one FAIL EVAC line, no OK", table.concat(lines("EVAC"), " | "))
    ok(#calls == 2 and calls[2].n == 0, "evac short: then cleared", #calls)
end
-- a raising native: the clear is tried too (it raises again: one WARN), still one FAIL EVAC line
do
    EVAC.throw = "Nucleus_MapEvac: boom"
    EVAC.calls = {}
    local w, s = evacLevel("/Game/Mods/DemoMap/Maps/L_EvacThrow2.L_EvacThrow2")
    load(w, s)
    EVAC.throw = nil
    ok(#EVAC.calls == 2 and EVAC.calls[2].n == 0 and count("^FAIL EVAC Nucleus_MapEvac: boom") == 1 and count("^OK EVAC") == 0, "evac native raises: the clear tried after the FAIL", table.concat(lines("EVAC"), " | "))
end
-- the native part is missing: one FAIL EVAC line in a kit world, silent on a stock map
do
    local saved = Nucleus_MapEvac
    Nucleus_MapEvac = nil
    local w, s = evacLevel("/Game/Mods/DemoMap/Maps/L_EvacNoNative.L_EvacNoNative")
    load(w, s)
    ok(count("^FAIL EVAC Nucleus_MapEvac is missing %(native part%)") == 1 and count("EVAC") == 1, "evac no native: one FAIL EVAC line", table.concat(lines("EVAC"), " | "))
    load(newWorld("/Game/Maps/SmallMap3.SmallMap3"), nil)
    ok(count("EVAC") == 0, "evac no native: a stock map is silent")
    Nucleus_MapEvac = saved
end
-- more computers than the cap: the first M.EVAC_MAX armed, said once in the OK line
do
    local cap = MS.EVAC_MAX
    MS.EVAC_MAX = 1
    local w, s = evacLevel("/Game/Mods/DemoMap/Maps/L_EvacCap.L_EvacCap")
    EVAC.calls = {}
    load(w, s)
    MS.EVAC_MAX = cap
    ok(#EVAC.calls == 1 and EVAC.calls[1].n == 8 and count("^OK EVAC armed 1 computer%(s%) %(the first 1; the other Computer markers keep the game's own evac%)$") == 1, "evac cap: the first armed, said in the line", table.concat(lines("EVAC"), " | "))
end

-- ================================================================ core story 56: satellite lever spots picked at random
-- The pure pick (M.planLevers) for every row of the story's matrix, with pick injected; then the lever section in a level.
local function LV(name, group) return { path = "/L.L:PersistentLevel." .. name, name = name, group = group or "" } end
local function rule(min, max, gm) return { min = min, max = max, groupMin = gm } end
local function nKeep(keep) local n = 0 for _ in pairs(keep) do n = n + 1 end return n end
local function seq(list) local i, seen = 0, {} return function(n) i = i + 1 seen[#seen + 1] = n return list[i] or 1 end, seen end
local noPick = function() error("no pick expected") end
-- the HAPPY level: 8 markers, 3 of them in "Main building", the rest ungrouped (listed out of name order)
local happy = { LV("L8"), LV("L1", "Main building"), LV("L2"), LV("L5", "Main building"), LV("L3"), LV("L4"), LV("L7", "Main building"), LV("L6") }
local MAIN = { ["/L.L:PersistentLevel.L1"] = true, ["/L.L:PersistentLevel.L5"] = true, ["/L.L:PersistentLevel.L7"] = true }
do
    -- RULE_OFF: LeversMax 0, 3 markers: all kept, no summary, no pick
    local keep, sum, p = MS.planLevers({ LV("A"), LV("B"), LV("C") }, rule(2, 0, 1), noPick)
    ok(nKeep(keep) == 3 and sum == nil and p == nil, "levers RULE_OFF: max 0 keeps all, no summary")
    keep, sum, p = MS.planLevers({ LV("A"), LV("B") }, nil, noPick)
    ok(nKeep(keep) == 2 and sum == nil and p == nil, "levers RULE_OFF: no Start marker (no rule) keeps all")
    keep, sum, p = MS.planLevers({ LV("A"), LV("B", string.rep("g", 129)) }, rule(-3, 0, "x"), noPick)
    ok(nKeep(keep) == 2 and sum == nil and p == nil, "levers RULE_OFF: max 0 ignores the other values and the groups")
    -- NO_MARKERS: rule on, nothing to keep, no summary (no PICK line)
    keep, sum, p = MS.planLevers({}, rule(1, 2, 1), noPick)
    ok(nKeep(keep) == 0 and sum == nil and p == nil, "levers NO_MARKERS: nothing kept, no summary")
    -- HAPPY over every pick outcome: k = 2 + first - 1; the group's minimum met; k distinct levers
    local kSeen = {}
    for first = 1, 3 do
        for later = 1, 8 do
            local pick, seen = seq({ first, later, later, later, later })
            keep, sum, p = MS.planLevers(happy, rule(2, 4, 1), pick)
            local inMain = 0
            for path in pairs(keep) do if MAIN[path] then inMain = inMain + 1 end end
            local good = p == nil and sum and sum.k == first + 1 and nKeep(keep) == sum.k and #sum.kept == sum.k and #sum.unpicked == 8 - sum.k and inMain >= 1 and seen[1] == 3 and seen[2] == 3
            ok(good, string.format("levers HAPPY first=%d later=%d: k=%s, %d kept, %d in Main building", first, later, tostring(sum and sum.k), nKeep(keep), inMain), p)
            if sum then kSeen[sum.k] = true end
        end
    end
    ok(kSeen[2] and kSeen[3] and kSeen[4] and not kSeen[1] and not kSeen[5], "levers HAPPY: k takes 2, 3 and 4, nothing else")
    -- HAPPY with the default pick: bounds and the group guarantee hold over many matches, every k reached
    local ks, everyLever = {}, {}
    for _ = 1, 500 do
        keep, sum = MS.planLevers(happy, rule(2, 4, 1))
        local inMain = 0
        for path in pairs(keep) do if MAIN[path] then inMain = inMain + 1 end everyLever[path] = true end
        if not (sum.k >= 2 and sum.k <= 4 and nKeep(keep) == sum.k and inMain >= 1) then ok(false, "levers HAPPY default pick: a bad plan", sum.k) break end
        ks[sum.k] = true
    end
    ok(ks[2] and ks[3] and ks[4] and nKeep(everyLever) == 8, "levers HAPPY default pick: k 2..4 all reached, every lever kept sometimes")
    -- HAPPY's summary: names in order, unpicked with their group
    keep, sum, p = MS.planLevers(happy, rule(2, 4, 1), seq({ 1, 2, 1 }))
    ok(p == nil and sum.k == 2 and table.concat(sum.kept, ",") == "L1,L5" and sum.n == 8 and sum.min == 2 and sum.max == 4 and sum.groupMin == 1,
        "levers HAPPY: the group's draw first (L5), then from all (L1)", table.concat(sum.kept, ","))
    ok(#sum.unpicked == 6 and sum.unpicked[1].name == "L2" and sum.unpicked[1].group == "" and sum.unpicked[5].name == "L7" and sum.unpicked[5].group == "Main building",
        "levers HAPPY: unpicked in name order with their group")
    -- every group gets its minimum, groups drawn in name order: B's pool (3) after A's (2)
    local pick, seen = seq({ 1, 2, 1, 1 })
    keep, sum, p = MS.planLevers({ LV("b1", "B"), LV("a1", "A"), LV("b2", "B"), LV("a2", "A"), LV("b3", "B") }, rule(1, 3, 1), pick)
    ok(p == nil and seen[1] == 2 and seen[2] == 2 and seen[3] == 3 and sum.k == 2 and table.concat(sum.kept, ",") == "a2,b1", "levers: each group's minimum, groups in name order",
        table.concat(seen, ","))
    -- groupMin 2 in a group of 2: both kept whatever the pick
    keep, sum, p = MS.planLevers({ LV("y1", "Yard"), LV("y2", "Yard"), LV("u1"), LV("u2") }, rule(0, 2, 2), seq({ 1, 2, 1 }))
    ok(p == nil and sum.k == 2 and table.concat(sum.kept, ",") == "y1,y2", "levers: groupMin 2 of a group of 2 keeps both")
    -- MAX_ABOVE_N: 3 markers, min 1, max 10: hi = 3 (the first pick is over 3 values)
    pick, seen = seq({ 3, 1, 1, 1 })
    keep, sum, p = MS.planLevers({ LV("A"), LV("B"), LV("C") }, rule(1, 10, 1), pick)
    ok(p == nil and seen[1] == 3 and sum.k == 3 and nKeep(keep) == 3, "levers MAX_ABOVE_N: hi is the marker count", seen[1])
    -- the demo level's rule: 3 markers, two in Yard, min 1 max 1 groupMin 1: one Yard lever, DM_Lever never kept
    for i = 1, 2 do
        keep, sum, p = MS.planLevers({ LV("DM_Lever"), LV("DM_Lever_2", "Yard"), LV("DM_Lever_3", "Yard") }, rule(1, 1, 1), seq({ 1, i }))
        ok(p == nil and sum.k == 1 and sum.kept[1] == "DM_Lever_" .. (i + 1) and not keep["/L.L:PersistentLevel.DM_Lever"] and #sum.unpicked == 2, "levers demo: pick " .. i .. " keeps one Yard lever")
    end
    -- an out-of-range or non-integer pick counts as 1
    keep, sum = MS.planLevers({ LV("A"), LV("B"), LV("C") }, rule(1, 3, 0), seq({ 9, 0.5, 7 }))
    ok(sum.k == 1 and sum.kept[1] == "A", "levers: an out-of-range pick counts as 1")
    -- MIN_GT_MAX, GROUP_TOO_SMALL, GROUPS_EXCEED_MAX, min above the marker count, bad values: all kept, the problem's text
    for _, c in ipairs({
        { "MIN_GT_MAX", { LV("A"), LV("B"), LV("C") }, rule(5, 3, 0), "LeversMin 5 > LeversMax 3" },
        { "GROUP_TOO_SMALL", { LV("A", "Yard"), LV("B", "Main"), LV("C", "Main") }, rule(1, 4, 2), 'group "Yard" has 1 of LeverGroupMin 2' },
        { "GROUPS_EXCEED_MAX", { LV("A", "G1"), LV("B", "G2"), LV("C", "G3") }, rule(1, 2, 1), "3 groups x LeverGroupMin 1 > LeversMax 2" },
        { "MIN_ABOVE_N", { LV("A"), LV("B"), LV("C") }, rule(4, 6, 0), "LeversMin 4 > 3 Lever markers" },
        { "bad LeversMin", { LV("A") }, rule(-1, 2, 0), "LeversMin -1 isn't an integer 0..64" },
        { "bad LeversMax", { LV("A") }, rule(1, 65, 0), "LeversMax 65 isn't an integer 0..64" },
        { "fraction", { LV("A") }, rule(1, 2, 0.5), "LeverGroupMin 0.5 isn't an integer 0..64" },
        { "a string", { LV("A") }, rule("1", 2, 0), "LeversMin string isn't an integer 0..64" },
        { "unreadable", { LV("A") }, rule(1, nil, 0), "LeversMax unreadable isn't an integer 0..64" },
    }) do
        keep, sum, p = MS.planLevers(c[2], c[3], noPick)
        ok(nKeep(keep) == #c[2] and sum ~= nil and p == c[4], "levers " .. c[1] .. ": every lever kept, the problem named", p)
    end
    keep, sum, p = MS.planLevers({ LV("A") }, rule(1, 2.0, 0), seq({ 1, 1 }))
    ok(p == nil and sum.max == 2 and math.type(sum.max) == "integer", "levers: a float with an integer value is accepted", p)
    -- BAD_VALUE: a Group over the text limit counts as no group (Yard then has one lever, enough for groupMin 1)
    keep, sum, p = MS.planLevers({ LV("A", string.rep("g", 129)), LV("B", "Yard"), LV("C", "caf\195\169") }, rule(1, 1, 1), seq({ 1, 1 }))
    ok(p == nil and sum.k == 1 and sum.kept[1] == "B" and #sum.badGroups == 2 and sum.badGroups[1].name == "A" and sum.badGroups[1].why == "129 characters, cap 128"
        and sum.badGroups[2].name == "C" and sum.badGroups[2].why == "not printable ASCII", "levers BAD_VALUE: a bad Group is no group, named once", p)
    ok(sum.unpicked[1].name == "A" and sum.unpicked[1].group == "", "levers BAD_VALUE: the bad one is listed with no group")
    keep, sum, p = MS.planLevers({ { path = "/L.L:PersistentLevel.A", name = "A", group = 5 } }, rule(1, 1, 0), seq({ 1, 1 }))
    ok(p == nil and #sum.badGroups == 1 and sum.badGroups[1].why == "not a string (number)", "levers BAD_VALUE: a non-string Group")
end
-- EQUIPMENT_UNPICKED, pure: the entry dropped; only unpicked entries: skipped without a failure
do
    local sp = { ["/L.L:PersistentLevel.C"] = "/L.L:PersistentLevel.Radio_1" }
    local comp = { path = "/L.L:PersistentLevel.C", kind = "Computer", world = true }
    local lev = { path = "/L.L:PersistentLevel.Lv", kind = "Lever", world = true }
    local un = { ["/L.L:PersistentLevel.Lv"] = true }
    local eq, _, dropped = MS.checkEquipment({ comp, lev }, "/L.L:PersistentLevel.G", sp, un)
    ok(eq and #eq == 1 and eq[1] == "/L.L:PersistentLevel.Radio_1" and #dropped == 1 and dropped[1].index == 2 and dropped[1].path == lev.path, "equipment: an unpicked lever left out")
    local eq2, why, d2, skip = MS.checkEquipment({ lev }, "/L.L:PersistentLevel.G", sp, un)
    ok(eq2 == nil and why == "Equipment only names unpicked levers" and #d2 == 1 and skip == true, "equipment: only unpicked levers: a skip, not a failure", why)
    local _, why3, _, skip3 = MS.checkEquipment({ lev, lev }, "/L.L:PersistentLevel.G", sp, un)
    ok(why3 and why3:find("twice", 1, true) and not skip3, "equipment: an unpicked lever listed twice is still refused", why3)
    local eq4, _, d4 = MS.checkEquipment({ comp }, "/L.L:PersistentLevel.G", sp)
    ok(eq4 and #eq4 == 1 and #d4 == 0, "equipment: no unpicked set, nothing dropped")
end
-- the lever section in a level: the demo level gains DM_Lever_2 and DM_Lever_3 in Yard (as the kit builds it)
local function pickLevel(path, r, opts)
    opts = opts or {}
    local w, s = demoLevel(path)
    marker(w, "Lever", "DM_Lever_2", { 2500, -2500, 0 }, 0, { Group = str(opts.group2 or "Yard") })
    marker(w, "Lever", "DM_Lever_3", { 3500, -2500, 0 }, 0, { Group = str("Yard") })
    objects[path .. ":PersistentLevel.DM_Lever"].Group = str("")
    if r then s.LeversMin, s.LeversMax, s.LeverGroupMin = r[1], r[2], r[3] end
    return w, s
end
local function leverXs(w)
    local out = {}
    for _, o in pairs(objects) do
        if isAlive(o) and o.__meta.__class == SHORT.Lever_Actor_C and o.__meta.__path:find(w.__meta.__path, 1, true) == 1 then
            out[#out + 1] = string.format("%d", math.tointeger(o.K2_GetActorLocation().X) or -1)
        end
    end
    table.sort(out)
    return table.concat(out, ",")
end
do
    local savedPick = MS.pick
    NET.server, NET.standalone = true, false
    -- RULE_OFF in a level: all three spawn, no PICK or SKIP line, the log as before
    local w, s = pickLevel("/Game/Mods/DemoMap/Maps/L_PickOff.L_PickOff")
    MS.pick = noPick
    load(w, s)
    ok(ofClass(w, "Lever_Actor_C") == 3 and count("PICK") == 0 and count("SKIP") == 0 and count("^FAIL") == 0 and count("^OK WIRE Lever_Actor_C ") == 3, "pick off: every lever spawns, no PICK line",
        table.concat(lines("Lever"), " | "))
    -- the demo rule (min 1 max 1 groupMin 1): one Yard lever, DM_Lever and the other skipped; pick picks DM_Lever_3
    w, s = pickLevel("/Game/Mods/DemoMap/Maps/L_PickDemo.L_PickDemo", { 1, 1, 1 })
    local calls = {}
    MS.pick = function(n) calls[#calls + 1] = n return n end
    spawnedCount = 0
    load(w, s)
    ok(count("^OK PICK levers kept 1 of 3 %(min 1 max 1 groupMin 1%): DM_Lever_3$") == 1, "pick demo: one OK PICK line", table.concat(lines("PICK"), " | "))
    ok(count("^OK SKIP Lever marker=DM_Lever group=%(none%) not picked$") == 1 and count("^OK SKIP Lever marker=DM_Lever_2 group=Yard not picked$") == 1 and count("^OK SKIP Lever") == 2,
        "pick demo: two OK SKIP lines", table.concat(lines("SKIP"), " | "))
    ok(ofClass(w, "Lever_Actor_C") == 1 and leverXs(w) == "3500" and count("^OK WIRE Lever_Actor_C ") == 1 and count("^OK POS Lever_Actor_C ") == 1, "pick demo: only the kept lever spawns", leverXs(w))
    ok(count("^FAIL") == 0 and count("^OK POS ") == spawnedCount and MS.signal() == "done /Game/Mods/DemoMap/Maps/L_PickDemo.L_PickDemo", "pick demo: no FAIL, a POS line per spawned object")
    ok(#calls == 2 and calls[1] == 1 and calls[2] == 2, "pick demo: k over 1 value, then one of the 2 Yard levers", table.concat(calls, ","))
    ok(MS.state().spawned[w.__meta.__path .. ":PersistentLevel.DM_Lever"] == nil and MS.state().spawned[w.__meta.__path .. ":PersistentLevel.DM_Lever_3"] ~= nil, "pick demo: only the kept marker has a spawned object")
    -- once per world: a second LoadMap of the same world neither re-rolls nor logs again
    logs = {}
    MS.onLoadMap(w)
    ok(count("PICK") == 0 and #calls == 2 and ofClass(w, "Lever_Actor_C") == 1, "pick demo: a doubled LoadMap doesn't pick again")
    -- the lever class dropped at BeginPlay: the section waits for the map load and picks once there
    w, s = pickLevel("/Game/Mods/DemoMap/Maps/L_PickDefer.L_PickDefer", { 1, 1, 1 })
    calls = {}
    dropClass("Lever_Actor_C")
    local before
    load(w, s, { beforeLoadMap = function() before = count("PICK") end })
    ok(before == 0 and count("^OK PICK levers kept 1 of 3 ") == 1 and #calls == 2 and ofClass(w, "Lever_Actor_C") == 1, "pick deferred: one pick, after the map load")
    -- a client never picks or spawns
    NET.server = false
    w, s = pickLevel("/Game/Mods/DemoMap/Maps/L_PickClient.L_PickClient", { 1, 1, 1 })
    calls = {}
    load(w, s)
    ok(count("PICK") == 0 and count("SKIP") == 0 and #calls == 0 and ofClass(w, "Lever_Actor_C") == 0, "pick client: no pick, nothing spawned")
    NET.server = true
    -- a rule that can't be met: one FAIL PICK line, every lever spawns
    for i, c in ipairs({
        { "MIN_GT_MAX", { 5, 3, 0 }, "LeversMin 5 > LeversMax 3" },
        { "GROUP_TOO_SMALL", { 1, 3, 3 }, 'group "Yard" has 2 of LeverGroupMin 3' },
        { "bad value", { 1, 70, 0 }, "LeversMax 70 isn't an integer 0..64" },
    }) do
        local wp = "/Game/Mods/DemoMap/Maps/L_PickFail" .. i .. ".L_PickFail" .. i
        w, s = pickLevel(wp, c[2])
        calls = {}
        load(w, s)
        ok(count("^FAIL PICK levers: " .. esc(c[3]) .. "; kept all 3$") == 1 and count("^FAIL") == 1 and ofClass(w, "Lever_Actor_C") == 3 and count("^OK PICK") == 0 and #calls == 0,
            "pick " .. c[1] .. ": one FAIL PICK line, all three spawn", table.concat(lines("PICK"), " | "))
        ok(MS.signal() == "failed 1 " .. wp, "pick " .. c[1] .. ": signal failed 1", MS.signal())
    end
    -- BAD_VALUE in a level: a 129-character Group is one FAIL line naming the marker, then no group
    w, s = pickLevel("/Game/Mods/DemoMap/Maps/L_PickBadGroup.L_PickBadGroup", { 1, 1, 1 }, { group2 = string.rep("y", 129) })
    MS.pick = function() return 1 end
    load(w, s)
    ok(count("^FAIL PICK Lever marker=DM_Lever_2: Group 129 characters, cap 128; treated as no group$") == 1 and count("^FAIL") == 1, "pick bad Group: one FAIL line naming the marker",
        table.concat(lines("PICK"), " | "))
    ok(count("^OK PICK levers kept 1 of 3 %(min 1 max 1 groupMin 1%): DM_Lever_3$") == 1 and count("^OK SKIP Lever marker=DM_Lever_2 group=%(none%) not picked$") == 1, "pick bad Group: Yard is DM_Lever_3 alone")
    -- EQUIPMENT_UNPICKED: the generator lists the computer and DM_Lever (never picked): DM_Lever left out with an OK line
    w, s = pickLevel("/Game/Mods/DemoMap/Maps/L_PickGen.L_PickGen", { 1, 1, 1 })
    local wp = w.__meta.__path
    objects[wp .. ":PersistentLevel.DM_Generator"].Equipment = arr({ objects[wp .. ":PersistentLevel.DM_Computer"], objects[wp .. ":PersistentLevel.DM_Lever"] })
    load(w, s)
    ok(count("^OK PICK BP_GeneratorGameplayNew_C marker=DM_Generator: Equipment%[2%] %(Lever marker DM_Lever%) left out, not picked$") == 1
        and count('^OK WIRE BP_GeneratorGameplayNew_C "Demo Generator" Equipment=1 %(BP_Radio_C%)') == 1 and count("^FAIL") == 0, "pick generator: the unpicked lever left out, the rest wired",
        table.concat(lines("Generator"), " | "))
    -- ... and when it lists only DM_Lever: the generator is skipped with an OK SKIP line, no FAIL
    w, s = pickLevel("/Game/Mods/DemoMap/Maps/L_PickGen2.L_PickGen2", { 1, 1, 1 })
    wp = w.__meta.__path
    objects[wp .. ":PersistentLevel.DM_Generator"].Equipment = arr({ objects[wp .. ":PersistentLevel.DM_Lever"] })
    load(w, s)
    ok(count("^OK SKIP BP_GeneratorGameplayNew_C marker=DM_Generator: Equipment only names unpicked levers$") == 1 and count("^FAIL") == 0 and ofClass(w, "BP_GeneratorGameplayNew_C") == 0
        and MS.signal() == "done " .. wp, "pick generator: only unpicked levers: skipped, no FAIL", table.concat(lines("Generator"), " | "))
    -- ... and a kept lever in Equipment still maps to its spawned lever
    w, s = pickLevel("/Game/Mods/DemoMap/Maps/L_PickGen3.L_PickGen3", { 1, 1, 1 })
    wp = w.__meta.__path
    objects[wp .. ":PersistentLevel.DM_Generator"].Equipment = arr({ objects[wp .. ":PersistentLevel.DM_Lever_2"] })
    load(w, s)
    ok(count('^OK WIRE BP_GeneratorGameplayNew_C "Demo Generator" Equipment=1 %(Lever_Actor_C%)') == 1 and count("^FAIL") == 0, "pick generator: a kept lever is wired as before")
    -- NO_MARKERS in a level: the rule on, no Lever marker: no lever, no PICK line
    w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_PickNone.L_PickNone")
    kill(objects["/Game/Mods/DemoMap/Maps/L_PickNone.L_PickNone:PersistentLevel.DM_Lever"])
    s.LeversMin, s.LeversMax, s.LeverGroupMin = 1, 2, 1
    MS.pick = noPick
    load(w, s)
    ok(count("PICK") == 0 and ofClass(w, "Lever_Actor_C") == 0 and count("^FAIL") == 0, "pick NO_MARKERS: no lever, no PICK line")
    MS.pick = savedPick
end

-- ================================================================ map service story 22: generator-powered lights and doors
-- pure checks
do
    local function L(p, world) return { path = p, world = world ~= false } end
    local lp = MS.checkLights({ L("/L:A"), L("/L:B") }, { ["/L:A"] = 1, ["/L:B"] = 1 })
    ok(lp and #lp == 2 and lp[1] == "/L:A" and lp[2] == "/L:B", "checkLights: two live lights of this level")
    lp = MS.checkLights({})
    ok(lp and #lp == 0, "checkLights: an empty list is fine")
    local a, why = MS.checkLights({ L("/L:A"), {} })
    ok(a == nil and why == "Lights[2] is empty or not a live actor", "checkLights: an empty or dead slot names its index", why)
    a, why = MS.checkLights({ L("/O:A", false) })
    ok(a == nil and why:find("^Lights%[1%] %(A%) is not in this level$"), "checkLights: an actor of another level", why)
    a, why = MS.checkLights({ L("/L:A"), L("/L:A") })
    ok(a == nil and why:find("^Lights%[2%] %(A%) is listed twice$"), "checkLights: a duplicate", why)
    a, why = MS.checkLights({ L("/L:A") }, { ["/L:A"] = 2 })
    ok(a == nil and why:find("is also listed by another Generator marker$"), "checkLights: listed by two generators", why)
    local many = {}
    local capL = MS.LIMIT.lights
    MS.LIMIT.lights = 64
    for i = 1, 64 do many[i] = L("/L:A" .. i) end
    ok(MS.checkLights(many) ~= nil, "checkLights: entries at the cap are fine")
    many[65] = L("/L:A65")
    a, why = MS.checkLights(many)
    ok(a == nil and why == "Lights has 65 entries, cap 64", "checkLights: over the cap", why)
    a, why = MS.checkLights({ L("/L:A") }, nil, 500)
    MS.LIMIT.lights = capL
    ok(a == nil and why == "Lights has 500 entries, cap 64", "checkLights: the real length counts when only part was read", why)
    a, why = MS.checkLights({ L(string.rep("x", 300), false) })
    ok(a == nil and #why < 160, "checkLights: a long path is capped in the message", why and #why)
    a, why = MS.checkLights({ { path = "/L:A" } })
    ok(a == nil and why:find("is not in this level"), "checkLights: an entry without a world flag is not in this level", why)

    local sp = { ["/L:DoorM"] = "/L:Door_1", ["/L:DoorN"] = "/L:Door_2" }
    local function D(p, kind, world) return { path = p, kind = kind or "Door", world = world ~= false } end
    local dp = MS.checkDoors({ D("/L:DoorM"), D("/L:DoorN") }, sp)
    ok(dp and dp[1] == "/L:Door_1" and dp[2] == "/L:Door_2", "checkDoors: Door markers map to their spawned doors")
    dp = MS.checkDoors({ D("/L:DoorM") }, nil)
    ok(dp and dp[1] == "/L:DoorM", "checkDoors: without a spawned map (a client) the marker paths come back")
    dp = MS.checkDoors({}, sp)
    ok(dp and #dp == 0, "checkDoors: an empty list is fine")
    a, why = MS.checkDoors({ {} }, sp)
    ok(a == nil and why == "Doors[1] is empty or not a live actor", "checkDoors: empty slot", why)
    a, why = MS.checkDoors({ { path = "/L:Rock" } }, sp)
    ok(a == nil and why:find("is not one of Nucleus's markers"), "checkDoors: not a marker", why)
    a, why = MS.checkDoors({ D("/L:Lever", "Lever") }, sp)
    ok(a == nil and why:find("^Doors%[1%] %(Lever%) is a Lever marker, not a Door marker$"), "checkDoors: another kind", why)
    a, why = MS.checkDoors({ D("/O:DoorM", "Door", false) }, sp)
    ok(a == nil and why:find("is not in this level"), "checkDoors: another level", why)
    a, why = MS.checkDoors({ D("/L:DoorM"), D("/L:DoorM") }, sp)
    ok(a == nil and why:find("^Doors%[2%] %(DoorM%) is listed twice$"), "checkDoors: a duplicate", why)
    a, why = MS.checkDoors({ D("/L:DoorZ") }, sp)
    ok(a == nil and why:find("has no spawned door$"), "checkDoors: no spawned door", why)
    many = {}
    local capD = MS.LIMIT.doors
    MS.LIMIT.doors = 64
    for i = 1, 65 do many[i] = D("/L:D" .. i) end
    a, why = MS.checkDoors(many, nil)
    MS.LIMIT.doors = capD
    ok(a == nil and why == "Doors has 65 entries, cap 64", "checkDoors: over the cap", why)

    local by = MS.listedBy({ { L("/L:A"), L("/L:B"), L("/L:A") }, { L("/L:B"), {}, L("/L:C") } })
    ok(by["/L:A"] == 1 and by["/L:B"] == 2 and by["/L:C"] == 1, "listedBy: counts generators, a repeat in one list once")
    local so = MS.sortLights({ { path = "s1", class = "spot" }, { path = "p1", class = "point" }, { path = "r1", class = "rect" },
        { path = "o1", class = "other" }, { path = "s2", class = "spot" }, { path = "x", class = nil }, { path = "y", class = "bogus" } })
    ok(#so.Spotlights == 2 and so.Spotlights[1] == "s1" and so.Spotlights[2] == "s2" and #so.Pointlights == 1 and #so.RecLights == 1
        and #so.Actors == 3 and so.Actors[1] == "o1", "sortLights: by class, anything else into Actors")
    local none = MS.sortLights({})
    ok(#none.Spotlights == 0 and #none.Pointlights == 0 and #none.RecLights == 0 and #none.Actors == 0, "sortLights: nothing in, four empty lists")
    -- hostile shapes: every pure check answers with a refusal, never an error
    for _, bad in ipairs({ 1, "x", true }) do
        ok(select(2, MS.checkLights(bad)) == "Lights is not a list" and select(2, MS.checkDoors(bad)) == "Doors is not a list", "bad shape " .. tostring(bad) .. ": checks refuse a non-list")
    end
    ok(select(2, MS.checkLights(nil)) == "Lights is not a list" and select(2, MS.checkDoors(nil)) == "Doors is not a list", "bad shape nil: checks refuse")
    ok(select(2, MS.checkLights({ 5 })) == "Lights[1] is empty or not a live actor" and select(2, MS.checkLights({ { path = 7, world = true } })) == "Lights[1] is empty or not a live actor", "bad shape: a non-table entry or a non-string path")
    ok(select(2, MS.checkDoors({ "x" })) == "Doors[1] is empty or not a live actor" and select(2, MS.checkDoors({ { path = "/L:D", kind = 5, world = true } })):find("is not one of"), "bad shape: door entries")
    ok(next(MS.listedBy(nil)) == nil and next(MS.listedBy({ 5, { 6, { path = 1 } } })) == nil, "bad shape: listedBy")
    local ss = MS.sortLights(nil)
    ok(#ss.Actors == 0, "bad shape: sortLights(nil)")
    ss = MS.sortLights({ 5, { path = 3 }, { path = "ok", class = {} } })
    ok(#ss.Actors == 1 and ss.Actors[1] == "ok", "bad shape: sortLights keeps only string paths, an odd class is 'other'")
end

NET.server, NET.standalone = true, false
for _, c in ipairs({ "SpotLight", "PointLight", "RectLight", "LocalLightComponent" }) do newObj("/Script/Engine." .. c, "/Script/CoreUObject.Class") end
-- A light actor of the given class path with nComps light components (visible), IsA by class path only.
local function light(w, name, classPath, nComps)
    local a = place(w, name, classPath, { 0, 0, 0 })
    local comps = {}
    for i = 1, nComps do
        local c = newObj(a.__meta.__path .. ".Light" .. i, "/Script/Engine.PointLightComponent")
        c.vis = true
        c.__meta.SetVisibility = function(self, v) self.vis = v end
        c.__meta.IsVisible = function(self) return self.vis end
        comps[i] = c
    end
    a.__meta.IsA = function(_, c) return c.__meta.__path == classPath end
    -- the real UE4SS: an ALight's components come through its typed LightComponent (K2_GetComponentsByClass found none on
    -- the VM); another actor's through K2_GetComponentsByClass, as a TArray
    local typed = classPath:find("^/Script/Engine%.") ~= nil
    if typed and comps[1] then a.LightComponent = comps[1] end
    a.__meta.K2_GetComponentsByClass = function() return arr(typed and {} or comps) end
    a.__meta.comps = comps
    return a
end
local function visibles(a) local n = 0 for _, c in ipairs(a.__meta.comps) do if c.vis then n = n + 1 end end return n end
-- The demo level with its generator listing lights and doors (opts.extra(w, parts) may add more).
local function glLevel(path, opts)
    opts = opts or {}
    local w, s = demoLevel(path)
    local P = {}
    P.spot = light(w, "DM_L_Spot", "/Script/Engine.SpotLight", 1)
    P.point = light(w, "DM_L_Point", "/Script/Engine.PointLight", 1)
    P.rect = light(w, "DM_L_Rect", "/Script/Engine.RectLight", 1)
    P.other = light(w, "DM_L_Mesh", "/Game/Props/Lamp.Lamp_C", 2)
    P.door = marker(w, "Door", "DM_Door_G", { -1000, -1500, 0 }, 45)
    local gen = objects[path .. ":PersistentLevel.DM_Generator"]
    P.gen = gen
    gen.Lights = arr({ P.spot, P.point, P.rect, P.other })
    gen.Doors = arr({ P.door })
    if opts.extra then opts.extra(w, P) end
    return w, s, P
end
do
    GL.toggles = {}
    local wp = "/Game/Mods/DemoMap/Maps/L_GenLights.L_GenLights"
    local w, s, P = glLevel(wp)
    local okL, errL = pcall(load, w, s)
    ok(okL and count("^FAIL") == 0, "generator lights: no Lua error, no FAIL line", errL or table.concat(lines("^FAIL"), " | "))
    local g = spawnedOf(w, "DM_Generator")
    local d = spawnedOf(w, "DM_Door_G")
    ok(g and d and g.Spotlights:GetArrayNum() == 1 and g.Spotlights[1] == P.spot, "generator lights: the SpotLight is in Spotlights")
    ok(g and g.Pointlights:GetArrayNum() == 1 and g.Pointlights[1] == P.point, "generator lights: the PointLight is in Pointlights")
    ok(g and g.RecLights:GetArrayNum() == 1 and g.RecLights[1] == P.rect, "generator lights: the RectLight is in RecLights")
    ok(g and g.Actors:GetArrayNum() == 1 and g.Actors[1] == P.other, "generator lights: any other actor is in Actors")
    ok(g and g.Doors:GetArrayNum() == 1 and g.Doors[1] == d, "generator lights: Doors holds the spawned door, not the marker")
    ok(d and d["Locked?"] == true and table.concat(GL.toggles, ",") == "onrep", "generator lights: the door locked by one OnRep_PoweredOn? call", table.concat(GL.toggles, ","))
    ok(visibles(P.spot) + visibles(P.point) + visibles(P.rect) + visibles(P.other) == 0, "generator lights: every light component hidden")
    ok(count("^OK WIRE BP_GeneratorGameplayNew_C marker=DM_Generator Spotlights=1 Pointlights=1 RecLights=1 Actors=1 Doors=1 locked=1 light components hidden=5$") == 1,
        "generator lights: one OK line", table.concat(lines("Generator"), " | "))
    ok(count('^OK WIRE BP_GeneratorGameplayNew_C "Demo Generator" Equipment=1') == 1, "generator lights: the Equipment line is the same as before")
    ok(MS.signal() == "done " .. wp, "generator lights: signal done", MS.signal())
end
-- a level without Lights or Doors: no extra line, nothing touched
do
    GL.toggles = {}
    local wp = "/Game/Mods/DemoMap/Maps/L_GenNone.L_GenNone"
    local w, s = demoLevel(wp)
    load(w, s)
    ok(count("Lights") == 0 and count("^FAIL") == 0 and #GL.toggles == 0 and count('^OK WIRE BP_GeneratorGameplayNew_C "Demo Generator" Equipment=1 %(BP_Radio_C%) PoweredOn%?=') == 1,
        "generator lights: a level without Lights or Doors logs as before", table.concat(lines("Generator"), " | "))
end
-- lights only, doors only
do
    GL.toggles = {}
    local w, s, P = glLevel("/Game/Mods/DemoMap/Maps/L_GenOnlyLights.L_GenOnlyLights", { extra = function(_, P) P.gen.Doors = arr({}) end })
    load(w, s)
    ok(count("^FAIL") == 0 and count("Spotlights=1 Pointlights=1 RecLights=1 Actors=1 Doors=0 locked=0 light components hidden=5$") == 1 and #GL.toggles == 1, "generator lights: lights without doors", table.concat(lines("Generator"), " | "))
    w, s, P = glLevel("/Game/Mods/DemoMap/Maps/L_GenOnlyDoors.L_GenOnlyDoors", { extra = function(_, P) P.gen.Lights = arr({}) end })
    load(w, s)
    ok(count("^FAIL") == 0 and count("Spotlights=0 Pointlights=0 RecLights=0 Actors=0 Doors=1 locked=1 light components hidden=0$") == 1, "generator lights: doors without lights", table.concat(lines("Generator"), " | "))
    ok(visibles(P.spot) == 1, "generator lights: lights not listed are left alone")
end
-- a light listed on two generators: both lists skipped, both generators and their Equipment spawn
do
    GL.toggles = {}
    local wp = "/Game/Mods/DemoMap/Maps/L_GenTwo.L_GenTwo"
    local w, s, P = glLevel(wp, { extra = function(lw, P)
        local g2 = marker(lw, "Generator", "DM_Generator_2", { 2000, -1000, 0 }, 0, { LocationName = str("Second Generator") })
        g2.Equipment = arr({ objects[wp .. ":PersistentLevel.DM_Computer"] })
        g2.Lights = arr({ P.spot })
    end })
    load(w, s)
    ok(count("^FAIL WIRE BP_GeneratorGameplayNew_C marker=DM_Generator: Lights%[1%] %(DM_L_Spot%) is also listed by another Generator marker; skipped$") == 1
        and count("^FAIL WIRE BP_GeneratorGameplayNew_C marker=DM_Generator_2: Lights%[1%] %(DM_L_Spot%) is also listed by another Generator marker; skipped$") == 1
        and count("^FAIL") == 2, "two generators: one FAIL line each", table.concat(lines("^FAIL"), " | "))
    ok(ofClass(w, "BP_GeneratorGameplayNew_C") == 2 and count("Equipment=1") == 2, "two generators: both spawn with their Equipment")
    ok(#GL.toggles == 0 and visibles(P.spot) == 1 and visibles(P.other) == 2, "two generators: nothing locked or hidden")
    local g1 = spawnedOf(w, "DM_Generator")
    ok(g1.Spotlights == nil or g1.Spotlights:GetArrayNum() == 0, "two generators: no light array filled")
    ok(MS.signal() == "failed 2 " .. wp, "two generators: signal failed 2", MS.signal())
end
-- bad entries: dead actor, actor of another level, duplicate, over the cap, a non-Door marker, a Door marker without a spawned door
do
    local other = newWorld("/Game/Maps/OtherGen.OtherGen")
    local foreign = light(other, "Foreign_Light", "/Script/Engine.PointLight", 1)
    local cases = {
        { "Dead", function(lw, P) local x = light(lw, "DM_Dead", "/Script/Engine.PointLight", 1) kill(x) P.gen.Lights = arr({ P.spot, x }) end, "Lights%[2%] is empty or not a live actor" },
        { "Foreign", function(_, P) P.gen.Lights = arr({ P.spot, foreign }) end, "Lights%[2%] %(Foreign_Light%) is not in this level" },
        { "Dup", function(_, P) P.gen.Lights = arr({ P.spot, P.spot }) end, "Lights%[2%] %(DM_L_Spot%) is listed twice" },
        { "Cap", function(lw, P) local l = {} for i = 1, 65 do l[i] = light(lw, "DM_Cap_" .. i, "/Script/Engine.PointLight", 1) end P.gen.Lights = arr(l) end, "Lights has 65 entries, cap 64" },
        { "Lever", function(lw, P) P.gen.Doors = arr({ objects[lw.__meta.__path .. ":PersistentLevel.DM_Lever"] }) end, "Doors%[1%] %(DM_Lever%) is a Lever marker, not a Door marker" },
        { "OtherDoor", function(_, P) P.gen.Doors = arr({ marker(other, "Door", "DM_Door_Foreign", { 0, 0, 0 }) }) end, "Doors%[1%] %(DM_Door_Foreign%) is not in this level" },
        { "NoDoor", function(lw, P) P.gen.Doors = arr({ P.door, marker(lw, "Door", "DM_Door_Z_Refused", { 0, 0, 0 }) }) end, "Doors%[2%] %(DM_Door_Z_Refused%) has no spawned door" },
    }
    for _, c in ipairs(cases) do
        GL.toggles = {}
        local wp = "/Game/Mods/DemoMap/Maps/L_GenBad" .. c[1] .. ".L_GenBad" .. c[1]
        local w, s, P = glLevel(wp, { extra = c[2] })
        if c[1] == "NoDoor" then spawnRefuse = { class = "DoorOffice_C", nth = 2 } end
        local capLights = MS.LIMIT.lights
        if c[1] == "Cap" then MS.LIMIT.lights = 64 end
        local okL, errL = pcall(load, w, s)
        MS.LIMIT.lights = capLights
        spawnRefuse = nil
        ok(okL, "generator bad " .. c[1] .. ": no Lua error escapes", errL)
        local nf = count("^FAIL")
        ok(count("^FAIL WIRE BP_GeneratorGameplayNew_C marker=DM_Generator: " .. c[3] .. "; skipped$") == 1, "generator bad " .. c[1] .. ": one FAIL line", table.concat(lines("^FAIL"), " | "))
        ok(count('^OK WIRE BP_GeneratorGameplayNew_C "Demo Generator" Equipment=1 ') == 1 and ofClass(w, "BP_GeneratorGameplayNew_C") == 1, "generator bad " .. c[1] .. ": the generator and its Equipment still spawn")
        ok(#GL.toggles == 0 and visibles(P.spot) == 1 and visibles(P.other) == 2, "generator bad " .. c[1] .. ": nothing locked or hidden")
        ok(MS.signal() == string.format("failed %d %s", nf, wp), "generator bad " .. c[1] .. ": signal failed " .. nf, MS.signal())
    end
end
-- a refused or ineffective lock, a light actor without light components
do
    GL.toggles, GL.noLock = {}, true
    local w, s = glLevel("/Game/Mods/DemoMap/Maps/L_GenNoLock.L_GenNoLock")
    load(w, s)
    GL.noLock = false
    ok(count("^FAIL WIRE BP_GeneratorGameplayNew_C marker=DM_Generator Spotlights=1 .* locked=0 light components hidden=5: door DoorOffice_C_%d+ Locked%?$") == 1 and count("^FAIL") == 1, "generator lights: a door that stays unlocked is one FAIL line", table.concat(lines("Generator"), " | "))
    GL.throwToggle = true
    w, s = glLevel("/Game/Mods/DemoMap/Maps/L_GenThrow.L_GenThrow")
    load(w, s)
    GL.throwToggle = false
    ok(count("^FAIL WIRE BP_GeneratorGameplayNew_C marker=DM_Generator .*: OnRep_PoweredOn%?: OnRep_PoweredOn%? refused %(test%)") == 1 and count("^FAIL") == 1, "generator lights: a throwing OnRep_PoweredOn? is one FAIL line", table.concat(lines("Generator"), " | "))
    w, s = glLevel("/Game/Mods/DemoMap/Maps/L_GenNoComp.L_GenNoComp", { extra = function(lw, P)
        P.gen.Lights = arr({ light(lw, "DM_NoComp", "/Game/Props/Empty.Empty_C", 0) }) P.gen.Doors = arr({}) end })
    load(w, s)
    ok(count("^FAIL WIRE BP_GeneratorGameplayNew_C marker=DM_Generator .*: no light components$") == 1, "generator lights: lights without any light component are one FAIL line", table.concat(lines("Generator"), " | "))
end

-- a Door marker's section deferred at BeginPlay (its class dropped) defers the generator too; both are wired after the map load
do
    GL.toggles = {}
    local wp = "/Game/Mods/DemoMap/Maps/L_GenDefer.L_GenDefer"
    local w, s = glLevel(wp)
    dropClass("DoorOffice_C")
    local before
    load(w, s, { beforeLoadMap = function() before = count("^OK WIRE BP_GeneratorGameplayNew_C") + count("^OK WIRE door ") end })
    ok(before == 0 and count("deferred until the map has loaded %(classes not in memory%): .*door") == 1, "generator lights: a deferred door section defers the generator at BeginPlay", table.concat(lines("MAPSETUP"), " | "))
    ok(count("^FAIL") == 0 and count("^OK WIRE BP_GeneratorGameplayNew_C marker=DM_Generator Spotlights=1 Pointlights=1 RecLights=1 Actors=1 Doors=1 locked=1 light components hidden=5$") == 1
        and count('^OK WIRE BP_GeneratorGameplayNew_C "Demo Generator" Equipment=1') == 1 and #GL.toggles == 1, "generator lights: wired once after the retry", table.concat(lines("Generator"), " | "))
    ok(MS.signal() == "done " .. wp, "generator lights: the deferred level ends done", MS.signal())
end

-- the client: arrays filled from the local markers into the generator standing at the marker; visibility follows PoweredOn?
NET.server, NET.standalone = false, false
local function clientGen(w, at, powered)
    local g = place(w, "ReplGen_" .. tostring(math.floor(at[1])), "/Game/Gameplay/Generators/BP_GeneratorGameplayNew.BP_GeneratorGameplayNew_C", at, 180)
    g["PoweredOn?"] = powered
    g["OnRep_PoweredOn?"] = fakeOnRep
    return g
end
do
    local wp = "/Game/Mods/DemoMap/Maps/L_GenClient.L_GenClient"
    local w, s, P = glLevel(wp)
    load(w, s)
    ok(MS.state().host == false and MS.start(w) == true, "generator client: the loop runs")
    logs = {}
    tick(2)
    ok(count("LIGHTS") == 0 and visibles(P.spot) == 1, "generator client: nothing happens before the generator arrives")
    local g = clientGen(w, { 1000, -1000, 0 }, false)
    tick()
    ok(g.Spotlights:GetArrayNum() == 1 and g.Spotlights[1] == P.spot and g.Pointlights[1] == P.point and g.RecLights[1] == P.rect and g.Actors[1] == P.other,
        "generator client: the four arrays filled by class from the local markers")
    ok(visibles(P.spot) + visibles(P.point) + visibles(P.rect) + visibles(P.other) == 0, "generator client: unpowered, every light component hidden")
    ok(count("^OK LIGHTS marker=DM_Generator Spotlights=1 Pointlights=1 RecLights=1 Actors=1 light components set visible=false %(client%)$") == 1 and count("^FAIL") == 0, "generator client: one plain OK line", table.concat(lines("LIGHTS"), " | "))
    ok(g.Doors == nil or g.Doors:GetArrayNum() == 0, "generator client: the doors replicate themselves, Doors is not touched")
    logs = {}
    tick(3)
    ok(count("LIGHTS") == 0, "generator client: filled once")
    -- a client that arrives after the generator is already powered: lights on
    local w2, s2, P2 = glLevel("/Game/Mods/DemoMap/Maps/L_GenClientOn.L_GenClientOn")
    load(w2, s2)
    MS.start(w2)
    clientGen(w2, { 1000, -1000, 0 }, true)
    tick()
    ok(visibles(P2.spot) == 1 and visibles(P2.other) == 2, "generator client: a generator already powered shows the lights")
    -- OnRep_PoweredOn? throws: the direct-set fallback leaves each light as PoweredOn? says (hidden when off, shown when on)
    for _, powered in ipairs({ false, true }) do
        local wf, sf, PF = glLevel("/Game/Mods/DemoMap/Maps/L_GenClientThrow" .. tostring(powered) .. ".L_GenClientThrow" .. tostring(powered))
        load(wf, sf)
        MS.start(wf)
        for _, l in ipairs({ PF.spot, PF.point, PF.rect, PF.other }) do for _, c in ipairs(l.__meta.comps) do c.vis = not powered end end
        GL.throwToggle = true
        clientGen(wf, { 1000, -1000, 0 }, powered)
        tick()
        GL.throwToggle = false
        local want = powered and 5 or 0
        ok(visibles(PF.spot) + visibles(PF.point) + visibles(PF.rect) + visibles(PF.other) == want and count("^OK LIGHTS marker=DM_Generator .*visible=" .. tostring(powered) .. " %(client%)$") == 1 and count("^FAIL") == 0,
            "generator client: OnRep_PoweredOn? throws, powered=" .. tostring(powered) .. ": the fallback sets the lights", table.concat(lines("LIGHTS"), " | "))
    end
    -- a generator that never arrives, or stands elsewhere: one plain line after M.LIGHTS_TRIES s
    local w3, s3, P3 = glLevel("/Game/Mods/DemoMap/Maps/L_GenClientLate.L_GenClientLate")
    load(w3, s3)
    MS.start(w3)
    clientGen(w3, { 1000.5, -1000, 0 }, false)
    tick(MS.LIGHTS_TRIES - 1)
    ok(count("LIGHTS") == 0, "generator client: retried each second", table.concat(lines("LIGHTS"), " | "))
    tick()
    ok(count("^LIGHTS marker=DM_Generator: no generator at its position after 30 s %(still looking%); .* %(not judged on a client%)$") == 1 and count("^FAIL") == 0 and visibles(P3.spot) == 1,
        "generator client: one plain line, no FAIL, lights left alone", table.concat(lines("LIGHTS"), " | "))
    tick(3)
    ok(count("LIGHTS") == 1, "generator client: said once")
    -- the generator replicates late (the client was in the cabin): it is still found and filled, the lights go dark
    clientGen(w3, { 1000, -1000, 0 }, false)
    tick()
    ok(count("^OK LIGHTS marker=DM_Generator ") == 1 and visibles(P3.spot) == 0, "generator client: a generator arriving after the plain line is filled",
        table.concat(lines("LIGHTS"), " | "))
    -- the same checks as the host: a light on two generators is skipped, plainly
    local w4, s4, P4 = glLevel("/Game/Mods/DemoMap/Maps/L_GenClientTwo.L_GenClientTwo", { extra = function(lw, P)
        local g2m = marker(lw, "Generator", "DM_Generator_2", { 2000, -1000, 0 }, 0, { LocationName = str("Second Generator") })
        g2m.Lights = arr({ P.spot })
    end })
    load(w4, s4)
    MS.start(w4)
    clientGen(w4, { 1000, -1000, 0 }, false)
    tick()
    ok(count("^LIGHTS marker=DM_Generator%S*: Lights%[1%] %(DM_L_Spot%) is also listed by another Generator marker; skipped %(not judged on a client%)$") == 2 and count("^FAIL") == 0
        and visibles(P4.spot) == 1, "generator client: a light on two generators is skipped on the client too", table.concat(lines("LIGHTS"), " | "))
    -- a level with no lists: the loop part does nothing
    local w5, s5 = demoLevel("/Game/Mods/DemoMap/Maps/L_GenClientNone.L_GenClientNone")
    load(w5, s5)
    MS.start(w5)
    clientGen(w5, { 1000, -1000, 0 }, false)
    tick(2)
    ok(count("LIGHTS") == 0 and count("^FAIL") == 0, "generator client: no Lights or Doors, nothing logged")
end
NET.server, NET.standalone = true, false

-- ================================================================ core story 89: a generator may power anything, or nothing
do
    local savedPick = MS.pick
    NET.server, NET.standalone = true, false
    local EMPTY = '^OK WIRE BP_GeneratorGameplayNew_C "Demo Generator" Equipment=0 %(%) PoweredOn%?='
    local function emptied(P) P.gen.Equipment = arr({}) end
    local function genLine() return table.concat(lines("Generator"), " | ") end
    -- lights only
    GL.toggles = {}
    local wp = "/Game/Mods/DemoMap/Maps/L_Gen89Lights.L_Gen89Lights"
    local w, s, P = glLevel(wp, { extra = function(_, P) emptied(P) P.gen.Doors = arr({}) end })
    load(w, s)
    local g = spawnedOf(w, "DM_Generator")
    ok(g and g.Equipment:GetArrayNum() == 0 and count(EMPTY) == 1 and count("^FAIL") == 0, "89 lights only: spawned with Equipment=0, no FAIL", genLine())
    ok(count("Spotlights=1 Pointlights=1 RecLights=1 Actors=1 Doors=0 locked=0 light components hidden=5$") == 1
        and visibles(P.spot) + visibles(P.point) + visibles(P.rect) + visibles(P.other) == 0 and #GL.toggles == 1, "89 lights only: wired and dark", genLine())
    ok(MS.signal() == "done " .. wp, "89 lights only: signal done", MS.signal())
    -- door only
    GL.toggles = {}
    w, s = glLevel("/Game/Mods/DemoMap/Maps/L_Gen89Door.L_Gen89Door", { extra = function(_, P) emptied(P) P.gen.Lights = arr({}) end })
    load(w, s)
    local d = spawnedOf(w, "DM_Door_G")
    ok(spawnedOf(w, "DM_Generator") and d and d["Locked?"] == true and count(EMPTY) == 1 and count("^FAIL") == 0, "89 door only: spawned, the door locked, no FAIL", genLine())
    -- nothing at all
    GL.toggles = {}
    wp = "/Game/Mods/DemoMap/Maps/L_Gen89None.L_Gen89None"
    w, s = demoLevel(wp)
    objects[wp .. ":PersistentLevel.DM_Generator"].Equipment = arr({})
    load(w, s)
    ok(spawnedOf(w, "DM_Generator") and count(EMPTY) == 1 and count("^OK WIRE BP_GeneratorGameplayNew_C marker=") == 0 and count("^FAIL") == 0
        and #GL.toggles == 0 and MS.signal() == "done " .. wp, "89 nothing: spawned, no lights/doors line, OnRep_PoweredOn? not called", genLine())
    -- every Equipment entry an unpicked lever, with lights or doors: spawned with Equipment=0 and wired
    for _, c in ipairs({ { "lights", "Spotlights=1 Pointlights=0 RecLights=0 Actors=0 Doors=0 locked=0 light components hidden=1$" },
        { "doors", "Spotlights=0 Pointlights=0 RecLights=0 Actors=0 Doors=1 locked=1 light components hidden=0$" } }) do
        GL.toggles = {}
        wp = "/Game/Mods/DemoMap/Maps/L_Gen89Pick" .. c[1] .. ".L_Gen89Pick" .. c[1]
        w, s = pickLevel(wp, { 1, 1, 1 })
        local gm = objects[wp .. ":PersistentLevel.DM_Generator"]
        gm.Equipment = arr({ objects[wp .. ":PersistentLevel.DM_Lever"] })
        if c[1] == "lights" then gm.Lights = arr({ light(w, "DM_L_Spot", "/Script/Engine.SpotLight", 1) })
        else gm.Doors = arr({ marker(w, "Door", "DM_Door_G", { -1000, -1500, 0 }, 45) }) end
        load(w, s)
        ok(count("^OK PICK BP_GeneratorGameplayNew_C marker=DM_Generator: Equipment%[1%] %(Lever marker DM_Lever%) left out, not picked$") == 1
            and spawnedOf(w, "DM_Generator") and count(EMPTY) == 1 and count(c[2]) == 1 and count("^FAIL") == 0
            and count("^OK SKIP BP_GeneratorGameplayNew_C") == 0, "89 unpicked levers + " .. c[1] .. ": spawned and wired, no FAIL, no SKIP", genLine())
    end
    -- empty Equipment and a bad Lights list: the generator spawns, the lights' FAIL line only
    GL.toggles = {}
    w, s, P = glLevel("/Game/Mods/DemoMap/Maps/L_Gen89Bad.L_Gen89Bad", { extra = function(_, P) emptied(P) P.gen.Lights = arr({ P.spot, P.spot }) end })
    load(w, s)
    ok(spawnedOf(w, "DM_Generator") and count(EMPTY) == 1 and count("^FAIL") == 1
        and count("^FAIL WIRE BP_GeneratorGameplayNew_C marker=DM_Generator: Lights%[2%] %(DM_L_Spot%) is listed twice; skipped$") == 1
        and #GL.toggles == 0 and visibles(P.spot) == 1, "89 empty Equipment, bad Lights: the lights' FAIL line only", table.concat(lines("^FAIL"), " | "))
    -- a bad Equipment entry still skips the generator, lights or not
    w, s = glLevel("/Game/Mods/DemoMap/Maps/L_Gen89Self.L_Gen89Self", { extra = function(_, P) P.gen.Equipment = arr({ P.gen }) end })
    load(w, s)
    ok(spawnedOf(w, "DM_Generator") == nil and count("^FAIL WIRE BP_GeneratorGameplayNew_C marker=DM_Generator: Equipment%[1%] names the generator itself; skipped$") == 1
        and count("^FAIL") == 1, "89 bad entry: one FAIL line, skipped with its lights", table.concat(lines("^FAIL"), " | "))
    -- the test seam: a list of sections runs after one world reset
    GL.toggles = {}
    wp = "/Game/Mods/DemoMap/Maps/L_Gen89Seam.L_Gen89Seam"
    w, s = glLevel(wp, { extra = function(_, P) emptied(P) end })
    local nOk, nFail = MS.runSection(w, { "door", "generator" })
    g, d = spawnedOf(w, "DM_Generator"), spawnedOf(w, "DM_Door_G")
    ok(nFail == 0 and nOk and nOk >= 2 and g and d and g.Doors[1] == d, "89 runSection list: the generator sees the door the earlier section spawned", nFail)
    local none, why = MS.runSection(w, { "door", "nope" })
    ok(none == nil and why == "no section nope", "89 runSection: an unknown name in a list", why)
    none, why = MS.runSection(w, "nope")
    ok(none == nil and why == "no section nope", "89 runSection: an unknown name", why)
    MS.pick = savedPick
end

-- ================================================================ map service story 20: one-way emergency exit doors
do
    -- pure
    ok(MS.checkOneWay(true) == true and MS.checkOneWay(false) == false, "checkOneWay: booleans")
    for _, bad in ipairs({ "true", 1, 0, {}, 0 / 0 }) do
        local v, why = MS.checkOneWay(bad)
        ok(v == nil and why:find("is not a boolean"), "checkOneWay: refused " .. tostring(bad), why)
    end
    local v0, why0 = MS.checkOneWay(nil)
    ok(v0 == nil and why0 == "is unreadable", "checkOneWay: nil is unreadable", why0)
    local P0, C0 = { X = 0, Y = 0 }, { X = 100, Y = 0 }
    -- a leaf along +X swings to +Y (yaw +90): outside is +Y; Inverse swings to -Y
    ok(MS.doorSide(P0, C0, false, { X = 10, Y = 50 }) == "outside", "doorSide: +Y is outside")
    ok(MS.doorSide(P0, C0, false, { X = 10, Y = -50 }) == "inside", "doorSide: -Y is inside")
    ok(MS.doorSide(P0, C0, true, { X = 10, Y = -50 }) == "outside" and MS.doorSide(P0, C0, true, { X = 10, Y = 50 }) == "inside", "doorSide: Inverse flips it")
    ok(MS.doorSide(P0, { X = 0, Y = 100 }, false, { X = -50, Y = 10 }) == "outside", "doorSide: a leaf along +Y swings to -X")
    ok(MS.doorSide(P0, C0, false, { X = 5000, Y = 0 }) == "inside", "doorSide: on the plane counts as inside")
    local _, sd = MS.doorSide(P0, C0, false, { X = 0, Y = 75, Z = 99999 })
    ok(sd == 75, "doorSide: signed distance in uu, Z ignored", sd)
    for i, c in ipairs({
        { nil, C0, false, P0, "pivot is not a point" }, { P0, "x", false, P0, "bounds centre is not a point" }, { P0, C0, nil, P0, "Inverse is not a boolean" },
        { P0, C0, "no", P0, "Inverse is not a boolean" }, { P0, P0, false, P0, "centre is on its pivot" }, { P0, { X = 0.5, Y = 0.5 }, false, P0, "centre is on its pivot" },
        { P0, { X = 0 / 0, Y = 0 }, false, P0, "bounds centre is not a point" }, { P0, { X = math.huge, Y = 0 }, false, P0, "bounds centre is not a point" },
        { { X = 1 }, C0, false, P0, "pivot is not a point" }, { P0, C0, false, nil, "position is not a point" }, { P0, C0, false, { X = 0 / 0, Y = 0 }, "position is not a point" },
        { P0, C0, false, "p", "position is not a point" },
    }) do
        local side, why = MS.doorSide(c[1], c[2], c[3], c[4])
        ok(side == nil and why:find(c[5], 1, true), "doorSide: bad input " .. i, why)
    end
    local entry = { pivot = P0, centre = C0, inverse = false }
    ok(MS.oneWayBlocks(entry, false, { X = 0, Y = 50 }) == true, "oneWayBlocks: closed, outside")
    ok(MS.oneWayBlocks(entry, false, { X = 0, Y = -50 }) == false, "oneWayBlocks: closed, inside")
    ok(MS.oneWayBlocks(entry, true, { X = 0, Y = 50 }) == false, "oneWayBlocks: open, outside closes as stock")
    ok(MS.oneWayBlocks(entry, nil, { X = 0, Y = 50 }) == false, "oneWayBlocks: DoorOpen unreadable, not gated")
    ok(MS.oneWayBlocks(entry, false, nil) == false and MS.oneWayBlocks(nil, false, { X = 0, Y = 50 }) == false and MS.oneWayBlocks("x", false, { X = 0, Y = 50 }) == false, "oneWayBlocks: no position or no entry, not gated")
    ok(MS.oneWayBlocks({ pivot = P0, centre = P0, inverse = false }, false, { X = 0, Y = 50 }) == false, "oneWayBlocks: broken geometry, not gated")
end

local CHAR_CLASS = "/Game/FirstPerson/Blueprints/BP_FirstPersonCharacter.BP_FirstPersonCharacter_C"
local charN = 0
local function character(at, opts)
    opts = opts or {}
    charN = charN + 1
    local c = newObj("/Game/Maps/X.X:PersistentLevel.Char_" .. charN, opts.class or CHAR_CLASS)
    c.__meta.K2_GetActorLocation = function()
        if opts.throwLoc then error("location refused (test)", 0) end
        return { X = at[1], Y = at[2], Z = at[3] or 0 }
    end
    return c
end
newObj(MS.CAN_FN, "/Script/CoreUObject.Function")
for _, fp in ipairs(MS.DOOR_FNS) do newObj(fp, "/Script/CoreUObject.Function") end
defClass("/Script/Engine", "PlayerController")
local localPC = newObj("/Game/Maps/X.X:PersistentLevel.LocalPC", SHORT.PlayerController, { Pawn = nil })
localPC.IsLocalController = function() return true end
local function hookFor(fnPath) for i = #hooks, 1, -1 do if hooks[i].path == fnPath then return hooks[i] end end end
-- one CanInteractDoor call through the native pre-hook, as the game's door code makes it: true when the game may go on (the
-- hook answered nothing), false when it answered false
local function asked(door, ctxArg)
    local r = hookFor(MS.CAN_FN).fn({ get = function() return nil end }, ctxArg or { get = function() return door end })
    return r ~= false
end
-- the end of one of the door's interaction functions (the game's late callback): MS.DOOR_FNS index 1 server, 2 client, 3 anim state, 4 close
local function ended(fnIdx, door) hookFor(MS.DOOR_FNS[fnIdx]).fn({ get = function() return door end }) end
-- One player interaction as the game runs it. "host": PrimaryInteractionServer asks, the game sets the door's Character to the
-- interacting character (nil: the AI), asks again right before the toggle, then toggles. "client": PrimaryInteractionClient asks
-- once; when it may go on, SetPlayerAnimState asks too and the client predicts (DoorOpenClientState flips). Returns what happened.
local function interact(kind, door, ch)
    local result = "refused"
    if kind == "host" then
        if asked(door) then
            door.Character = ch
            if asked(door) then
                door.DoorOpen = not door.DoorOpen door.HasBeenOpened = true
                result = door.DoorOpen and "opened" or "closed"
            end
        end
        ended(1, door)
    else
        localPC.Pawn = ch
        if asked(door) then
            asked(door)
            ended(3, door)
            door.DoorOpenClientState = not door.DoorOpenClientState
            result = door.DoorOpenClientState and "predicted-open" or "predicted-closed"
        end
        ended(2, door)
    end
    return result
end
local function owLevel(path, opts)
    opts = opts or {}
    local w, s = demoLevel(path)
    local P = {}
    P.a = marker(w, "Door", "DM_Door_A", { 0, 0, 0 }, 0, { OneWay = true })
    if not opts.onlyA then
        P.b = marker(w, "Door", "DM_Door_B", { 1000, 0, 0 }, 90, { OneWay = true })
        P.c = marker(w, "Door", "DM_Door_C", { 2000, 0, 0 }, 0, { OneWay = false })
    end
    if opts.extra then opts.extra(w, P) end
    return w, s, P
end
local W0 = "/Game/Mods/DemoMap/Maps/"
do
    NET.server, NET.standalone = true, false
    local before = #hooks
    local w, s = demoLevel(W0 .. "L_OwNone.L_OwNone")
    marker(w, "Door", "DM_Door_X", { 0, 0, 0 }, 0)
    load(w, s)
    ok(count("^FAIL") == 0 and count("ONEWAY") == 0 and #hooks == before and next(MS.state().oneWay) == nil, "one-way: a Door marker without OneWay: no hook, no line, no entry",
        table.concat(lines("ONEWAY"), " | "))
end
do
    NET.server, NET.standalone = true, false
    local before = #hooks
    local wp = W0 .. "L_Ow.L_Ow"
    local w, s = owLevel(wp)
    local okL, errL = pcall(load, w, s)
    ok(okL and count("^FAIL") == 0, "one-way host: no Lua error, no FAIL line", errL or table.concat(lines("^FAIL"), " | "))
    ok(count("^ONEWAY door marker=DM_Door_A at %(0,0,0%): opens from the inside only") == 1 and count("^ONEWAY door marker=DM_Door_B ") == 1 and count("^ONEWAY door marker=DM_Door_C") == 0,
        "one-way host: one line per one-way door", table.concat(lines("ONEWAY"), " | "))
    ok(#hooks == before + 5 and hookFor(MS.CAN_FN) and hookFor(MS.DOOR_FNS[1]) and hookFor(MS.DOOR_FNS[4]), "one-way host: CanInteractDoor and the four interaction functions hooked once", #hooks - before)
    ok(count("^OK WIRE door DoorOffice_C marker=DM_Door_A at %(0,0,0%) bReplicates=true Locked%?=false$") == 1, "one-way host: the door's WIRE line is the stock one")
    local da, db, dc = spawnedOf(w, "DM_Door_A"), spawnedOf(w, "DM_Door_B"), spawnedOf(w, "DM_Door_C")
    -- A: leaf along +X, outside +Y. B: yaw 90, leaf along +Y, outside -X
    local inA, outA = character({ 10, -60 }), character({ 10, 60 })
    local r = interact("host", da, outA)
    ok(r == "refused" and da.DoorOpen == false and da.HasBeenOpened == false, "host: outside, closed: refused, nothing opened", r)
    ok(da["Locked?"] == false, "host: nothing was written to the door (Locked? still false)")
    r = interact("host", da, inA)
    ok(r == "opened" and da.DoorOpen == true, "host: inside, closed: opens (even right after a refusal: the stale Character is not judged)", r)
    r = interact("host", da, outA)
    ok(r == "closed" and da.DoorOpen == false, "host: outside, open: closes as stock", r)
    interact("host", da, inA)
    r = interact("host", da, inA)
    ok(r == "closed" and da.DoorOpen == false, "host: inside, open: closes as stock", r)
    r = interact("host", da, outA)
    ok(r == "refused", "host: outside again, closed: refused again", r)
    r = interact("host", db, character({ 940, 50 }))
    ok(r == "refused", "host: door B (yaw 90): -X is outside", r)
    r = interact("host", db, character({ 1060, 50 }))
    ok(r == "opened", "host: door B: +X is inside", r)
    db.DoorOpen = false
    r = interact("host", dc, character({ 2010, 60 }))
    ok(r == "opened", "host: a door that isn't one-way opens from anywhere", r)
    dc.DoorOpen = false
    ok(count("^ONEWAY door DM_Door_A: a player on the outside %(60 uu from its plane%) was refused %(logged once per door%)$") == 1, "host: the refusal is logged once per door", table.concat(lines("ONEWAY"), " | "))
    -- the first call of a sequence is never judged (the Character is the previous interactor's): an outside player's stale Character
    -- doesn't refuse an inside player
    da.DoorOpen = false da.Character = outA
    ok(asked(da) == true, "gate: the first CanInteractDoor call of a sequence is never refused, even with an outside Character")
    ok(asked(da) == false, "gate: the second one is (the Character is the interacting one by then)")
    ended(1, da)
    ok(asked(da) == true, "gate: a function's end starts a new sequence")
    ended(1, da)
    -- calls that are left alone: no character (the AI sets none), a non-character, a character without a location, a dead one, a nil door
    da.DoorOpen = false
    r = interact("host", da, nil)
    ok(r == "opened", "gate: the AI's call (Character nil) is untouched", r)
    da.DoorOpen = false
    r = interact("host", da, character({ 10, 60 }, { class = "/Game/Other/Thing.Thing_C" }))
    ok(r == "opened", "gate: a non-character object is untouched", r)
    da.DoorOpen = false
    r = interact("host", da, character({ 10, 60 }, { throwLoc = true }))
    ok(r == "opened", "gate: a character whose location is unreadable is untouched", r)
    da.DoorOpen = false
    local dead = character({ 10, 60 })
    kill(dead)
    r = interact("host", da, dead)
    ok(r == "opened", "gate: a dead character is untouched", r)
    da.DoorOpen = false
    r = interact("host", da, { not_an_object = true })
    ok(r == "opened", "gate: a table that is no object is untouched", r)
    da.DoorOpen = false
    r = interact("host", da, character({ 0 / 0, 60 }))
    ok(r == "opened", "gate: a NaN position is untouched", r)
    da.DoorOpen = false
    r = interact("host", da, character({ math.huge, 60 }))
    ok(r == "opened", "gate: an infinite position is untouched", r)
    da.DoorOpen = false
    r = interact("host", da, "a string")
    ok(r == "opened", "gate: a string for the Character is untouched", r)
    da.DoorOpen = nil
    r = interact("host", da, character({ 10, 60 }))
    ok(r == "opened", "gate: an unreadable DoorOpen is untouched", r)
    da.DoorOpen = false
    logs = {}
    ok(asked(nil, { get = function() return nil end }) == true and asked(nil, { get = function() error("no object", 0) end }) == true and asked(nil, nil) == true
        and asked(nil, { get = function() return 5 end }) == true and asked(nil, { get = function() return print end }) == true, "gate: a nil, throwing, number or function door argument is untouched")
    ended(1, nil)
    hookFor(MS.DOOR_FNS[1]).fn({ get = function() error("no object", 0) end })
    hookFor(MS.DOOR_FNS[1]).fn(nil)
    ok(count("^ERROR") == 1 and count("^ERROR ONEWAY PrimaryInteractionServer end hook failed %(logged once%): no object$") == 1, "gate: hostile arguments raise nothing out of the hooks (one ERROR line for the throwing context, once)", table.concat(lines("^ERROR"), " | "))
    -- a throwing body: the gate's fault is logged once with context and the game's call proceeds
    do
        logs = {}
        local savedBlocks = MS.oneWayBlocks
        MS.oneWayBlocks = function() error("gate fault (test)", 0) end
        da.DoorOpen = false
        r = interact("host", da, character({ 10, 60 }))
        da.DoorOpen = false
        r = interact("host", da, character({ 10, 60 }))
        MS.oneWayBlocks = savedBlocks
        ok(r == "opened" and count("^ERROR ONEWAY CanInteractDoor gate failed %(logged once%): gate fault %(test%)$") == 1, "gate: a throwing body proceeds with the game's call, one ERROR line with context", table.concat(lines("^ERROR"), " | "))
        da.DoorOpen = false
    end
    -- the door is gone: nothing to do, no error
    do
        local doomed = spawnedOf(w, "DM_Door_B")
        kill(doomed)
        ok(asked(nil, { get = function() return doomed end }) == true, "gate: a dead door is untouched")
        ended(1, doomed)
    end
    -- a new world starts with no one-way doors (the entries are per world)
    local w2, s2 = demoLevel(W0 .. "L_OwAfter.L_OwAfter")
    load(w2, s2)
    ok(next(MS.state().oneWay) == nil, "one-way: a later world has no entries")
    r = interact("host", da, character({ 10, 60 }))
    ok(r == "opened", "one-way: the previous world's door is no longer gated", r)
end
do
    -- Inverse: the leaf swings to -90, outside flips
    NET.server, NET.standalone = true, false
    DOOR.inverse = true
    local w, s = owLevel(W0 .. "L_OwInv.L_OwInv", { onlyA = true })
    load(w, s)
    DOOR.inverse = false
    local da = spawnedOf(w, "DM_Door_A")
    ok(interact("host", da, character({ 10, 60 })) == "opened", "inverse: +Y is inside")
    da.DoorOpen = false
    ok(interact("host", da, character({ 10, -60 })) == "refused", "inverse: -Y is outside")
end
do
    -- bad values: one plain FAIL line each, the door still spawns and is not one-way
    NET.server, NET.standalone = true, false
    local cases = {
        { "string", function(m) m.OneWay = "yes" end, "OneWay is not a boolean %(string%)" },
        { "number", function(m) m.OneWay = 1 end, "OneWay is not a boolean %(number%)" },
        { "table", function(m) m.OneWay = {} end, "OneWay is not a boolean %(table%)" },
        { "unreadable", function(m) m.OneWay = nil end, "OneWay is unreadable" },
    }
    for i, c in ipairs(cases) do
        local w, s = owLevel(W0 .. "L_OwBad" .. i .. ".L_OwBad" .. i, { onlyA = true })
        c[2](objects[w.__meta.__path .. ":PersistentLevel.DM_Door_A"])
        local okL, errL = pcall(load, w, s)
        ok(okL and count("^FAIL WIRE door DoorOffice_C marker=DM_Door_A " .. c[3] .. "; skipped$") == 1 and count("^FAIL") == 1 and ofClass(w, "DoorOffice_C") == 1 and next(MS.state().oneWay) == nil,
            "bad OneWay (" .. c[1] .. "): one FAIL line, the door spawns, not one-way", errL or table.concat(lines("^FAIL"), " | "))
    end
    -- geometry unreadable: no leaf, unreadable bounds, a leaf on its pivot
    for i, c in ipairs({
        { "no leaf", function() DOOR.noLeaf = true end, "no leaf component SM_Door_1_L" },
        { "bad bounds", function() DOOR.badBounds = true end, "the leaf's bounds centre is not a point" },
        { "zero leaf", function() DOOR.leaf = 0 end, "the leaf's centre is on its pivot" },
        { "bad Inverse", function() DOOR.inverse = "x" end, "Inverse is not a boolean" },
    }) do
        c[2]()
        local w, s = owLevel(W0 .. "L_OwGeo" .. i .. ".L_OwGeo" .. i, { onlyA = true })
        local okL, errL = pcall(load, w, s)
        DOOR.noLeaf, DOOR.badBounds, DOOR.leaf, DOOR.inverse = false, false, 100, false
        ok(okL and count("^FAIL WIRE door DoorOffice_C marker=DM_Door_A OneWay: " .. c[3] .. "; the door is not one%-way$") == 1 and count("^FAIL") == 1 and ofClass(w, "DoorOffice_C") == 1
            and next(MS.state().oneWay) == nil, "geometry (" .. c[1] .. "): one FAIL line, the door spawns, not one-way", errL or table.concat(lines("^FAIL"), " | "))
    end
    -- the hooks can't be installed: one FAIL line, not one-way
    local saved = {}
    for _, fp in ipairs(MS.DOOR_FNS) do saved[fp] = objects[fp] objects[fp] = nil end
    saved[MS.CAN_FN] = objects[MS.CAN_FN] objects[MS.CAN_FN] = nil
    local w, s = owLevel(W0 .. "L_OwNoHook.L_OwNoHook", { onlyA = true })
    load(w, s)
    for fp, o in pairs(saved) do objects[fp] = o end
    ok(count("^FAIL WIRE door DoorOffice_C marker=DM_Door_A OneWay: the hooks could not be installed %(CanInteractDoor not found%); the door is not one%-way$") == 1 and count("^FAIL") == 1
        and ofClass(w, "DoorOffice_C") == 1 and next(MS.state().oneWay) == nil, "no hooks: one FAIL line, the door spawns", table.concat(lines("^FAIL"), " | "))
end
-- a client: finds the replicated door by position, retries, says one plain line
do
    NET.server, NET.standalone = false, false
    local function replDoor(w, name, at, yaw)
        local d = place(w, name, SHORT.DoorOffice_C, at, yaw)
        d.DoorOpen, d.HasBeenOpened, d["Locked?"], d.Inverse = false, false, false, false
        local y = math.rad(yaw or 0)
        d.SM_Door_1_L = newObj(d.__meta.__path .. ".SM_Door_1_L", "/Script/Engine.StaticMeshComponent", {
            K2_GetComponentLocation = function() return { X = at[1], Y = at[2], Z = at[3] } end,
            Bounds = { Origin = { X = at[1] + 100 * math.cos(y), Y = at[2] + 100 * math.sin(y), Z = at[3] + 100 } } })
        return d
    end
    local w, s = owLevel(W0 .. "L_OwClient.L_OwClient")
    load(w, s)
    ok(MS.state().host == false and MS.start(w) == true and ofClass(w, "DoorOffice_C") == 0, "client: no door spawned, the loop runs")
    logs = {}
    tick(3)
    ok(count("ONEWAY") == 0 and next(MS.state().oneWay) == nil, "client: no door yet: nothing said")
    tick(MS.CABIN_TRIES)
    ok(count("^ONEWAY marker=DM_Door_A: no door at its position after %d+ s %(still looking%); it stays as the level has it %(not judged on a client%)$") == 1
        and count("^ONEWAY marker=DM_Door_B: no door") == 1 and count("DM_Door_C") == 0 and count("^FAIL") == 0, "client: one plain line per one-way marker, none for others", table.concat(lines("ONEWAY"), " | "))
    local da = replDoor(w, "ReplDoor_A", { 0, 0, 0 }, 0)
    da.DoorOpen = true -- it arrives open: not measured until it closes
    tick()
    ok(next(MS.state().oneWay) == nil, "client: an open door is not registered yet")
    da.DoorOpen = false
    tick()
    ok(count("^ONEWAY door marker=DM_Door_A: opens from the inside only %(client%)$") == 1 and next(MS.state().oneWay) ~= nil, "client: registered once it is closed", table.concat(lines("ONEWAY"), " | "))
    tick(2)
    ok(count("^ONEWAY door marker=DM_Door_A") == 1, "client: not registered again while it is the same object")
    da.DoorOpenClientState = false
    ok(interact("client", da, character({ 10, 60 })) == "refused" and da.DoorOpenClientState == false, "client: outside, closed: predicts nothing")
    ok(interact("client", da, character({ 10, -60 })) == "predicted-open", "client: inside, closed: predicts the open")
    da.DoorOpen = true
    ok(interact("client", da, character({ 10, 60 })) == "predicted-closed", "client: outside, open: the close is predicted as stock")
    da.DoorOpen = false
    localPC.Pawn = nil
    ok(interact("client", da, nil) == "predicted-open", "client: no local pawn: untouched")
    da.DoorOpenClientState = false
    -- the door comes back as a new object (left relevance and returned): registered again
    kill(da)
    local da2 = replDoor(w, "ReplDoor_A2", { 0, 0, 0 }, 0)
    tick()
    ok(count("^ONEWAY door marker=DM_Door_A") == 2 and interact("client", da2, character({ 10, 60 })) == "refused", "client: a new door object at the marker is registered again")
    ok(count("^FAIL") == 0, "client: nothing is judged (no FAIL line)")
    -- a bad OneWay on a client is one plain line, the same checks as the host
    local w2, s2 = owLevel(W0 .. "L_OwClientBad.L_OwClientBad", { onlyA = true })
    objects[w2.__meta.__path .. ":PersistentLevel.DM_Door_A"].OneWay = "yes"
    load(w2, s2)
    MS.start(w2)
    logs = {}
    tick(2)
    ok(count("^ONEWAY marker=DM_Door_A: OneWay is not a boolean %(string%); not one%-way %(not judged on a client%)$") == 1 and count("^FAIL") == 0, "client bad OneWay: one plain line", table.concat(lines("ONEWAY"), " | "))
    -- no one-way marker: the loop part does nothing
    local w3, s3 = demoLevel(W0 .. "L_OwClientNone.L_OwClientNone")
    marker(w3, "Door", "DM_Door_Q", { 0, 0, 0 }, 0)
    load(w3, s3)
    MS.start(w3)
    logs = {}
    tick(3)
    ok(count("ONEWAY") == 0 and count("^FAIL") == 0, "client: no OneWay markers: nothing logged")
    NET.server, NET.standalone = true, false
end
-- ---------------------------------------------------------------- story 69: EnemyWaypoint markers have their own cap (8192)
-- Bunker holds 520; the other kinds keep 256. The Lua-side wiring time at each count is printed (the in-game load time is
-- measured in the VM, CHANGELOG).
for _, c in ipairs({ { 520, 520, 0 }, { 8192, 8192, 0 }, { 8193, 8192, 1 } }) do
    local w, s = demoLevel(string.format("/Game/Mods/DemoMap/Maps/L_Wp%d.L_Wp%d", c[1], c[1]), { waypoints = c[1] })
    local t0 = os.clock()
    load(w, s)
    print(string.format("  story 69: %d waypoint markers wired in %.3f s (fake level)", c[1], os.clock() - t0))
    ok(count("^OK WIRE " .. c[2] .. " EnemyWaypointActor_C") == 1 and count("^OK WIRE waypoint marker=") == c[2], "waypoint cap: " .. c[1] .. " markers: " .. c[2] .. " spawn", count("^OK WIRE waypoint marker="))
    ok(count("^FAIL") == c[3] and count("^FAIL WIRE 8193 EnemyWaypoint markers in the level, cap 8192; the rest are skipped$") == c[3], "waypoint cap: " .. c[1] .. " markers: " .. c[3] .. " FAIL line", table.concat(lines("^FAIL"), " | "))
end
do
    local w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_Item257.L_Item257")
    for i = 1, 255 do marker(w, "Item", "DM_X_" .. i, { i, 900, 0 }, 0, { Item = 0, ItemName = str("Painkillers") }) end
    local capM = MS.LIMIT.markers
    MS.LIMIT.markers = 256
    load(w, s)
    MS.LIMIT.markers = capM
    ok(count("^FAIL WIRE 257 Item markers in the level, cap 256; the rest are skipped$") == 1, "waypoint cap: another kind still caps at its own limit (256 here)",table.concat(lines("^FAIL"), " | "))
end
do
    local w = demoLevel("/Game/Mods/DemoMap/Maps/L_RunSection.L_RunSection")
    local r, why = MS.runSection(w, "no-such-section")
    ok(r == nil and why == "no section no-such-section", "runSection: an unknown section is an error, not a vacuous pass", tostring(why))
end
-- ---------------------------------------------------------------- story 10 (V8.3.5): map-wide objectives are always relevant
do
    local w, s = demoLevel("/Game/Mods/DemoMap/Maps/L_Relevant.L_Relevant")
    load(w, s)
    ok(count("^RELEVANT Lever_Actor_C bAlwaysRelevant=true$") == 1 and count("^RELEVANT BP_CM_V4_C bAlwaysRelevant=true$") == 2
        and count("^RELEVANT BP_GeneratorGameplayNew_C bAlwaysRelevant=true$") == 1 and count("^RELEVANT BP_Radio_C bAlwaysRelevant=true$") == 1,
        "always relevant: lever, two intel, generator and radio are marked", table.concat(lines("^RELEVANT"), " | "))
    ok(count("^RELEVANT Item_") == 0 and count("^RELEVANT DoorOffice_C") == 0, "always relevant: items and doors keep their default")
    ok(count("^MAPSETUP always relevant %(map%-wide objectives%): 5 objects %(") == 1, "always relevant: one summary line per setup", table.concat(lines("^MAPSETUP always relevant"), " | "))
    ok(count("^FAIL") == 0, "always relevant: no FAIL line", table.concat(lines("^FAIL"), " | "))
    ok(MS.relevantText({}) == "MAPSETUP always relevant (map-wide objectives): 0 objects", "always relevant: nothing marked reads 0 objects")
    ok(MS.relevantText({ A = 2, B = 1 }) == "MAPSETUP always relevant (map-wide objectives): 3 objects (A=2, B=1)", "always relevant: summary sorted by class")
    ok(MS.markRelevant({}, "DoorOffice_C") == false and MS.markRelevant({}, "Item_Flashlight_C") == false, "always relevant: a door or item is never marked")
end
print(string.format("map_setup_test: %d passed, %d failed", pass, failN))
os.exit(failN == 0 and 0 or 1)
