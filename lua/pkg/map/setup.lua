-- The map service's host setup (map service story 5; spec-map-service-v1 map-setup.md "Order and machine").
-- When a level that holds core's Start marker (/Game/Mods/<Core>/Map/BP_Marker_Start) loads, the HOST spawns the
-- game's real classes at the level's markers and wires them, in the order the demo map proved:
--   * every world load (LoadMap post-hook): the game classes are preloaded with AssetRegistryHelpers:GetAsset and held
--     by core's weak handles (a load during the level's BeginPlay died once in the async loader);
--   * RegisterInitGameStatePostHook (after the level loads, before any BeginPlay): the hooks on the Start marker's and
--     the game state's ReceiveBeginPlay;
--   * the Start marker's BeginPlay (level actors begin play before the game state): GameStartService_C first (its 10
--     *Starts arrays from the level's PlayerStarts, the Corrective lobby start left out; the nuke flight starts from this
--     service, native on V8.2), then every other kind whose classes are still in memory; core story 40: when PlayerStarts
--     carry Zone<n> tags, the host picks one zone with equal odds and all ten arrays hold that zone's starts;
--   * the LoadMap post-hook of that world, the same frame: whatever the travel's GC dropped.
-- isHost is IsServer and not IsStandalone, cached per world; a client spawns nothing here. Every spawned object gets
-- one "OK|FAIL WIRE" line and one position check against its marker (distance 0, yaw 0); a bad marker value is one
-- FAIL line and that object is skipped. No UObject is kept between calls (paths, plain values and weak handles only),
-- liveness comes from KismetSystemLibrary:IsValid behind UE4SS's own type()/IsValid() gate (story 17), every hook body
-- runs under pcall.
-- Story 6: right after each manager spawns, the host fills it through core's <Core>_SetObjectives (one objective, a
-- task per valid Intel marker of its area; text = TaskText, else derived from the id) and reads it back with
-- <Core>_DescribeObjectives. A 1 s game-thread loop (M.start/M.stop, registered from core's LoadMap post-hook in a level
-- with the Start marker) then mirrors each task's State into TraitorState on the host (<Core>_SetTraitorTaskState, only
-- for the managers core filled), sets Area Name on a client from the replicated task ids matched against the local
-- Intel markers (untrusted: lookup keys only), and plays the cabin sound on every machine. The Journal map and flags are
-- journalmap.lua (story 7).
-- Story 8: the sky. In the LoadMap post-hook only (a LoadMap-only section: never during the Start marker's BeginPlay,
-- where spawning it hung the game, and never listed as deferred there), the host spawns the game's Ultra_Dynamic_Sky_C
-- at the level's one Sky marker, rotation 0, and sets its Time of Day to StartHour * 100 (then one Update Replicated
-- Time); unless the level already has a live sky, which is left alone. Its position check is grounded, not 0-distance
-- (M.groundedCheck: the game's own construction script moves it to a trace hit + 90 Z, and core never moves it back).
-- Clients get it by replication; the game sets its speed from the lobby's night cycle (Time Speed and Animate Time of
-- Day are never touched here).
-- Story 9: the dependent signal. One add-only, string-valued shared variable, <core>.map.setup (main.lua passes the
-- publisher as env.publish), on every machine: "none" (no level with core's Start marker here: a stock map, the menu,
-- a failed travel, before the first world, after unload, or the map service not running), "pending <world>" (the Start
-- marker is in <world>, its setup hasn't finished), "done <world>" or "failed <n> <world>" (finished; n >= 1 is W.fails,
-- the setup's FAIL-line count in that world at that moment). <world> is pathOf(world), always last. Published on the
-- game thread only: newWorld (none / pending), the end of the host's LoadMap part, a client's LoadMap return points in a
-- Start-marker world; finished once per world. The loop (traitor mirror, Area Name, cabin sound) and journalmap.lua are
-- ongoing fixes, not part of it: a later failure never changes a published done.
-- Core story 51: three add-only kinds. ClassifiedLever: levers sharing a UniqueIdentifier are one group (they must share
-- AreaName; the id is unique across Intel markers and other groups; a group of one is valid). The intel section builds
-- one ObjectiveManager_C per AreaName from Intel markers and lever groups together (one objective, one task per intel
-- and per group, the group's text derived from its id), spawns every lever of a group, fills the manager, then sets each
-- lever's ObjectiveManager, 'Unique Identifier' and Levers (the other levers of its group) and makes it replicate. Levers
-- never go into an objective's Actors. A group whose levers don't all spawn, or whose class didn't load, gets no task.
-- Door: DoorOffice_C (unlocked by its class defaults; it replicates as spawned). ShowcaseHelicopter:
-- Helicopter_BP_Showcase_Landing_C, made to replicate so the game state's UpdateHeliVis(Heli) multicast resolves on
-- clients (the game pans to the one nearest player 0, 5 s after the match start). On a client, lever-only areas get their
-- Area Name like intel areas (M.leverGroups replays the host's checks).
-- Core story 52: Inside, the game's indoor volume (BP_Inside_C: while a pawn overlaps its Box, the host sets the
-- character's IsInInside, or InsideEnoughToStopFreezing when NoHeater, and the cold stops). The marker's box is a 100 uu
-- cube resting on its origin, sized by the marker actor's scale. The host spawns one BP_Inside_C per valid marker at the
-- box's centre with the marker's full rotation and actor scale 1, then, in this order: NoHeater = not Heated,
-- NearbyInside (the box itself first, then every box it overlaps or touches within M.INSIDE_GAP: M.insideLinks), and
-- Box:SetBoxExtent(half extent, true) last, so a pawn already standing there gets the right flags. Not replicated
-- (stock boxes are level actors; their overlaps run on the host for every pawn).
-- Core story 54: vehicles and fuel. Snowmobile (BP_Snowmobile_C) and Snowcat (BP_Snowcat_C), one kind per class, each
-- with Fuel (0..100, the game's scale) and InfiniteFuel; FuelPump (GasPump_Interactable_C, no settings); and the gas can
-- as Item value 2 (Item_GasCanster_C, its class default Fuel 100). The host spawns a vehicle at the marker's location +
-- M.VEHICLE_LIFT Z with the marker's yaw only, then overrides BeginPlay's random fuel roll with the game's own silent
-- reliable multicast (SetFuelLevelMulti on the snowmobile, SetFuel on the snowcat). Vehicles replicate by their class;
-- nothing is made to replicate. An InfiniteFuel vehicle is kept full from the 1 s loop (part FUEL, host only): one core
-- weak handle per vehicle in W.fuel, never a UObject; below M.FUEL_KEEP it gets the setter with 100 (a perk's 200 is
-- left alone); a gone vehicle is dropped and its handle freed. The pump spawns at the marker's full transform.
-- Map service story 21: hand-scanner doors. Scanner (bp_keypad_C, the game's hand scanner) has one setting, Door: an Actor
-- reference to a Door marker of the same level. After the doors, the host spawns the scanner at the marker, sets its Door to
-- the spawned door, calls the game's own ToggleEquipment(false) (it locks the unopened door and marks Locked? dirty for
-- replication) and ToggleEquipment(true) (the scanner is usable), and reads the door's Locked? back (true). The game's own
-- scan does the rest. A Scanner whose Door is empty, not a live Door marker of this level or without a spawned door is one
-- FAIL line and skipped (M.checkScannerDoor). The scanner is made to replicate when it doesn't as spawned.
-- Core story 57: the evac helicopter over its Landing. In every LoadMap post-hook of a world with the Start marker, on
-- every machine (host and clients: markers are level actors), the computer -> Landing pairs (M.evacPairs: plain numbers,
-- the computer section's own validation) go to core's native part through <Core>_MapEvac, after the radio and the
-- showcase helicopter's classes are loaded (GetAsset); one OK EVAC armed <n> computer(s) or FAIL EVAC <why> per world.
-- Every other LoadMap clears them (the native with no arguments), so stock maps keep the game's own evac. The native's
-- pre-callbacks then make each radio's HeliEventALL target its Landing and start the helicopter 50 m from it on the
-- game's side, 250 m up (native/src/evac.hpp).
-- Core story 56: satellite lever spots picked at random. The Start marker's LeversMin, LeversMax and LeverGroupMin and
-- the Lever marker's Group: once per match the host keeps LeversMin..LeversMax of the Lever markers, at least
-- LeverGroupMin of every named group (M.planLevers, M.pick), and spawns only those. The game's AllHavePoweredOn?
-- (GetAllActorsOfClass) then counts only the spawned levers, on clients too (they replicate): nothing is destroyed, no
-- RPC is added. Off while LeversMax is 0 (every lever spawns, the log unchanged). A rule that can't be met is one FAIL
-- PICK line and every lever spawns. A generator's Equipment entry naming an unpicked lever is left out (OK line); a
-- generator whose Equipment only names unpicked levers is skipped with an OK SKIP line.
-- Map service story 22: generator-powered lights and doors. The Generator marker's Lights (level actors: the map's
-- SpotLight, PointLight and RectLight actors, or any actor with light components) and Doors (Door markers) lists. On the
-- host the generator section sorts each light by class into the generator's Spotlights (ASpotLight), Pointlights
-- (APointLight), RecLights (ARectLight) and Actors (anything else), sets its Doors to the spawned doors, then starts the
-- unpowered state with ONE call of the generator's own OnRep_PoweredOn? (PoweredOn? is false at spawn): it locks every listed
-- door (Locked? true, dirty + flushed, so it replicates) and hides every listed light; it also calls ToggleEquipment(false)
-- on Equipment (the unpowered start; nothing changes for a generator with empty Lights and Doors). The door has no
-- ToggleEquipment of its own (VM run). The arrays don't replicate, so each client fills the same light arrays from its own
-- level's markers (part LIGHTS, 1 s loop): it finds the generator by position (distance 0 from its Generator marker), never
-- from replicated values, then calls the same OnRep_PoweredOn? locally (it loops the client's empty Doors and Equipment).
-- A bad Lights or Doors list (M.checkLights, M.checkDoors) is one FAIL line and skips that generator's lights and doors
-- only; the generator and its Equipment still spawn.
local BASE = (...):gsub("%.map%.setup$", "")
local V = require(BASE .. ".version")
local REF = require(BASE .. ".ref")
-- Story 75: the Item marker's names. Generated by tools/items/sync-nucleus.ps1 from the item catalogue; never edited.
local CATALOGUE = require(BASE .. ".map.items")

local M = {}
local NAME = V.name

-- ---------------------------------------------------------------- constants (tools/diff-dumps.watch.json)
function M.markerClass(kind) return "/Game/Mods/" .. NAME .. "/Map/BP_Marker_" .. kind .. ".BP_Marker_" .. kind .. "_C" end
function M.markerShort(kind) return "BP_Marker_" .. kind .. "_C" end
M.GAME = {
    service = { "/Game/Gameplay/Lobby/GameStartService", "GameStartService_C" },
    manager = { "/Game/Gameplay/ClassifiedMaterials/ObjectiveManager", "ObjectiveManager_C" },
    intel = { "/Game/Gameplay/ClassifiedMaterials/BP_CM_V4", "BP_CM_V4_C" },
    radio = { "/Game/Gameplay/ClassifiedMaterials/BP_Radio", "BP_Radio_C" },
    generator = { "/Game/Gameplay/Generators/BP_GeneratorGameplayNew", "BP_GeneratorGameplayNew_C" },
    lever = { "/Game/Models/lever/Lever_Actor", "Lever_Actor_C" },
    spawner = { "/Game/Gameplay/AISpawner", "AISpawner_C" },
    waypoint = { "/Game/AI/EnemyWaypointSystem/EnemyWaypointActor", "EnemyWaypointActor_C" },
    sky = { "/Game/UltraDynamicSky/Blueprints/Ultra_Dynamic_Sky", "Ultra_Dynamic_Sky_C" },
    -- map service story 27: the stock maps' one weather actor (fog, snow, wind, clouds, random weather)
    weather = { "/Game/UltraDynamicSky/Blueprints/Ultra_Dynamic_Weather", "Ultra_Dynamic_Weather_C" },
    -- core story 51
    classified = { "/Game/Models/lever/Lever_Classified", "Lever_Classified_C" },
    door = { "/Game/BUILDINGS/VOL11_ModularOffice/Meshes/DoorOffice", "DoorOffice_C" },
    showcase = { "/Game/Blueprints/Helicopter_BP_Showcase_Landing", "Helicopter_BP_Showcase_Landing_C" },
    -- core story 52
    inside = { "/Game/Gameplay/FrostbiteSystem/BP_Inside", "BP_Inside_C" },
    -- core story 54
    snowmobile = { "/Game/Snowmobile/Blueprints/BP_Snowmobile", "BP_Snowmobile_C" },
    snowcat = { "/Game/Snowmobile/Blueprints/BP_Snowcat", "BP_Snowcat_C" },
    pump = { "/Game/Gameplay/gassation/GasPump_Interactable", "GasPump_Interactable_C" },
    -- map service story 21: the game's hand scanner (native base ANNKeypadScan)
    scanner = { "/Game/Gameplay/bp_keypad", "bp_keypad_C" },
    -- core story 57: the evac helicopter the radio spawns (loaded for the evac pairs, never spawned here)
    heli = { "/Game/VigilanteContent/Vehicles/West_Heli_UH60A/BP_West_Heli_UH60A_Showcase", "BP_West_Heli_UH60A_Showcase_C" },
}
M.GAME_ORDER = { "service", "manager", "intel", "radio", "generator", "lever", "spawner", "waypoint", "sky", "weather",
    "classified", "door", "showcase", "inside", "snowmobile", "snowcat", "pump", "scanner" }
-- Story 75: the catalogue of items the Item marker's ItemName names (name -> { class, path, defaults, bounds, ... }).
M.CATALOGUE = CATALOGUE
M.ITEM_NAMES = {} -- the names, sorted
for name in pairs(CATALOGUE.items) do M.ITEM_NAMES[#M.ITEM_NAMES + 1] = name end
table.sort(M.ITEM_NAMES)
-- GameStartService_C's ten start arrays; all ten must be filled.
M.STARTS = { "BaseCampStarts", "ResearchCenterStarts", "AirportStarts", "SlaughterHouseStarts", "BaseCampStarts2",
    "OilRigStarts", "ShelterStarts", "UndergroundStarts", "MedbayStarts", "DrillingRigStarts" }
M.CORRECTIVE = "Corrective"
M.MIN_STARTS = 20
-- Caps on what a level may hold (every marker value is checked before use; map-setup.md "bad-input cases").
M.LIMIT = { itemName = 64, markers = 8192, waypoints = 8192, starts = 8192, equipment = 8192, lights = 8192, doors = 8192, area = 128, id = 64, location = 128, text = 256, tasks = 8192,
    insideExtent = 25000, -- core story 52: an Inside box's half extent per axis, uu (the stock maximum is about 14,261)
    leverRule = 64, group = 128 } -- core story 56: the Start marker's lever rule values (0..64 each), a Lever marker's Group
-- Core story 52: Inside boxes this close (uu) or closer are linked through NearbyInside (overlapping, touching, or a
-- wall up to this thick between them).
M.INSIDE_GAP = 50
-- Core story 54: the vehicle kinds. A vehicle spawns this far (uu) above its marker, with the marker's yaw only (as stock
-- and the bunker map's test place them); setter is the game's reliable multicast that sets Fuel silently.
M.VEHICLE_LIFT = 100
M.VEHICLES = {
    { kind = "Snowmobile", key = "snowmobile", setter = "SetFuelLevelMulti" },
    { kind = "Snowcat", key = "snowcat", setter = "SetFuel" },
}
M.FUEL_MAX = 100 -- the game's scale (gauges map 0..100)
M.FUEL_KEEP = 99 -- the keeper refills below this (the drain is about 0.42/s while driving)
-- Position check tolerance: the float round trip of a spawn transform.
M.EPS = 0.01
-- Core story 57: at most this many computer -> Landing pairs go to <Core>_MapEvac (its own cap).
M.EVAC_MAX = 64
-- Map service story 26: a Landing marker's StartHeight and StartDistance (metres), where the evac helicopter starts over
-- the Landing: the stock 250 m up and 50 m out unless the map says otherwise (the marker's own class defaults). The helicopter
-- closes distance/24 of the gap per second, so at 60 s, when the radius appears, 8.2% of the start's distance from the pad is
-- left: 82 m from 1000 m straight up, 116 m at both ceilings (a ceiling that keeps the flight a sane length); 10 m is the lowest start that doesn't spawn the helicopter on the pad. Out of range
-- is one FAIL line and the default. The native checks the same limits in uu (native/src/evac/geom.hpp).
M.EVAC_START = { height = { min = 10, max = 1000, default = 250 }, distance = { min = 0, max = 1000, default = 50 } }

-- Story 6: an intel task's text when the marker's TaskText is empty (the demo loader's derivation).
M.TASK_PREFIX = "Recover the classified material: "
-- The 1 s loop and the cabin sound: the game's wave and attenuation at the stock spots (SmallMap's AmbientSound_57/58),
-- offsets from the Corrective PlayerStart; retried once a second for up to 30 s per world.
M.TICK_MS = 1000
M.CABIN_TRIES = 30
M.LIGHTS_TRIES = 30 -- story 22: a client says once, after this many seconds, that it still looks for a generator
M.CABIN = {
    wave = { "/Game/Sounds/helicopter-loop1", "helicopter-loop1" },
    attenuation = { "/Game/RealFootsteps/ATT_Footstep", "ATT_Footstep" },
    spots = {
        { name = "A", delta = { X = -28.12253, Y = -1452.6485, Z = 578.62 } },
        { name = "B", delta = { X = -28.12253, Y = 489.3703, Z = 752.874 } },
    },
}

local KSL_CDO = "/Script/Engine.Default__KismetSystemLibrary"
local KSL_ISVALID = "/Script/Engine.KismetSystemLibrary:IsValid"
local HELPERS = "/Script/AssetRegistry.Default__AssetRegistryHelpers"
local GSL_CDO = "/Script/Engine.Default__GameplayStatics"
local GS_CLASS = "/Game/FirstPerson/Blueprints/BP_FirstPersonGameState.BP_FirstPersonGameState_C"
M.START_FN = M.markerClass("Start") .. ":ReceiveBeginPlay"
M.GS_FN = GS_CLASS .. ":ReceiveBeginPlay"

-- ---------------------------------------------------------------- pure checks (unit-tested)
local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
local function quote(s) return (tostring(s):sub(1, 64):gsub("[^%w%p ]", "?")) end
M.quote = quote

-- Printable ASCII text of at most max bytes; empty allowed only with allowEmpty.
function M.checkText(s, max, allowEmpty)
    if type(s) ~= "string" then return false, "not a string (" .. type(s) .. ")" end
    if #s == 0 then if allowEmpty then return true end return false, "empty" end
    if #s > max then return false, string.format("%d characters, cap %d", #s, max) end
    if s:find("[^ -~]") then return false, "not printable ASCII" end
    return true
end
-- An intel id: 1..64 of [A-Za-z0-9_.-] (the objectives native's id set).
function M.checkId(s)
    if type(s) ~= "string" then return false, "not a string (" .. type(s) .. ")" end
    if #s == 0 then return false, "empty" end
    if #s > M.LIMIT.id then return false, string.format("%d characters, cap %d", #s, M.LIMIT.id) end
    if s:find("[^%w_%.%-]") then return false, "characters outside [A-Za-z0-9_.-]" end
    return true
end
-- Story 75: an Item marker's values -> the catalogue entry and its name, or nil and why. rawItem is the old dropdown
-- (E_MarkerItem, kept in the frozen layout but dead: only 0, its default, is accepted), rawName the ItemName text.
-- The name must be an exact catalogue name; nothing else (a class path, a test item, other text) is ever looked up.
function M.itemSpec(rawItem, rawName)
    if type(rawItem) ~= "number" or rawItem ~= rawItem then return nil, "Item is not a number (" .. type(rawItem) .. ")" end
    if rawItem ~= 0 then return nil, "old Item number set; use ItemName" end
    local okT, whyT = M.checkText(rawName, M.LIMIT.itemName)
    if not okT then return nil, "ItemName " .. whyT end
    local e = rawget(CATALOGUE.items, rawName)
    if type(e) ~= "table" then return nil, string.format("ItemName %q is not a catalogued item", quote(rawName)) end
    return e, rawName
end
-- Story 75: how far (uu) to lift an item so its mesh stands on the marker's point instead of sinking into the surface:
-- the catalogue's mesh bounds (actor space) put the bottom at origin.Z - extent.Z; a bottom below the pivot is lifted by
-- that depth, at most M.ITEM_LIFT_MAX. 0 for a marker that is pitched or rolled (the bounds are not rotated here) or
-- bounds that are missing or not finite.
M.ITEM_LIFT_MAX = 100
function M.itemLift(bounds, pitch, roll)
    if type(bounds) ~= "table" or type(bounds.origin) ~= "table" or type(bounds.extent) ~= "table" then return 0 end
    local oz, ez = bounds.origin.Z, bounds.extent.Z
    if type(oz) ~= "number" or type(ez) ~= "number" or oz ~= oz or ez ~= ez or ez < 0 then return 0 end
    if type(pitch) ~= "number" or type(roll) ~= "number" or math.abs(pitch) > M.EPS or math.abs(roll) > M.EPS then return 0 end
    local bottom = oz - ez
    if bottom >= 0 then return 0 end
    return math.min(-bottom, M.ITEM_LIFT_MAX)
end
-- The class path "/Game/Pkg/Name.Class_C" of a catalogue entry -> { package, class }, or nil.
function M.itemClassPair(e)
    local pkg, cls = tostring(type(e) == "table" and e.path or ""):match("^(/Game/[%w_/]+)%.([%w_]+)$")
    if not pkg then return nil end
    return { pkg, cls }
end
-- Core story 40: a PlayerStart's Player Start Tag, case-insensitive (as the game's FName ==): "corrective" for the
-- lobby start, a start zone's number for Zone<n> (digits only after the prefix, leading zeros allowed, n >= 1, at most
-- M.ZONE_DIGITS significant digits), "bad" for any other tag starting with "zone", nil for everything else (untagged).
M.ZONE_DIGITS = 9
M.ZONE_LIST = 16 -- zones named in the OK line, then "+N more"
function M.startTag(tag)
    if type(tag) ~= "string" then return nil end
    local low = tag:lower()
    if low == M.CORRECTIVE:lower() then return "corrective" end
    if low:sub(1, 4) ~= "zone" then return nil end
    local digits = low:sub(5)
    if not digits:find("^%d+$") then return "bad" end
    local sig = digits:gsub("^0+", "")
    if #sig == 0 or #sig > M.ZONE_DIGITS then return "bad" end
    return tonumber(sig)
end
local function byName(a, b) return a.name < b.name end
-- PlayerStarts { { name, tag, ... } }: the ones for the *Starts arrays (sorted by name, Corrective left out), the
-- Corrective count, and one problem text or nil (fewer than 20 starts, or not exactly one Corrective).
function M.splitStarts(list)
    local starts, corrective = {}, 0
    for _, ps in ipairs(list) do
        if M.startTag(ps.tag) == "corrective" then corrective = corrective + 1 else starts[#starts + 1] = ps end
    end
    table.sort(starts, byName)
    local bad = {}
    if #starts < M.MIN_STARTS then bad[#bad + 1] = string.format("%d PlayerStarts (need %d+)", #starts, M.MIN_STARTS) end
    if corrective ~= 1 then bad[#bad + 1] = string.format("%d Corrective lobby starts (need exactly 1)", corrective) end
    return starts, corrective, #bad > 0 and table.concat(bad, ", ") or nil
end
-- The host's even-odds zone pick: 1..n. Lua 5.4 seeds math.random per state; the unit tests replace it.
function M.pick(n) return math.random(n) end
-- Core story 40: the list that goes into all ten *Starts arrays. Without a Zone<n> tag this is splitStarts (the summary
-- is nil). With zone tags, one zone is picked with equal odds (pick(n) -> 1..n, default M.pick) and its starts, sorted
-- by name, are the list; untagged starts are left out and counted. Every zone needs M.MIN_STARTS (any can be picked).
-- A zone-prefixed tag that isn't a zone is a problem naming the start and is left out, zoned or not.
-- Returns list, summary { zones = { { n, count } } (by number), picked, untagged } | nil, corrective, problem | nil.
function M.planStarts(list, pick)
    local zones, plain, badTags, rest, corrective = {}, {}, {}, {}, 0
    for _, ps in ipairs(list) do
        local t = M.startTag(ps.tag)
        if t == "bad" then badTags[#badTags + 1] = ps else rest[#rest + 1] = ps end
        if t == "corrective" then corrective = corrective + 1
        elseif type(t) == "number" then zones[t] = zones[t] or {} table.insert(zones[t], ps)
        elseif t == nil then plain[#plain + 1] = ps end
    end
    local bad = {}
    if #badTags > 0 then
        table.sort(badTags, byName)
        local parts = {}
        for _, ps in ipairs(badTags) do parts[#parts + 1] = string.format("%s (%s)", quote(ps.name), quote(ps.tag)) end
        bad[1] = string.format("start zone tag not Zone<n> (n = 1 or more, digits only), left out: %s", table.concat(parts, ", "))
    end
    local nums = {}
    for n in pairs(zones) do nums[#nums + 1] = n end
    if #nums == 0 then
        local starts, c, problem = M.splitStarts(rest)
        if problem then bad[#bad + 1] = problem end
        return starts, nil, c, #bad > 0 and table.concat(bad, ", ") or nil
    end
    table.sort(nums)
    local summary = { zones = {}, untagged = #plain }
    for _, n in ipairs(nums) do
        table.sort(zones[n], byName)
        summary.zones[#summary.zones + 1] = { n = n, count = #zones[n] }
        if #zones[n] < M.MIN_STARTS then bad[#bad + 1] = string.format("Zone%d: %d PlayerStarts (need %d+)", n, #zones[n], M.MIN_STARTS) end
    end
    if corrective ~= 1 then bad[#bad + 1] = string.format("%d Corrective lobby starts (need exactly 1)", corrective) end
    local i = (pick or M.pick)(#nums)
    if math.type(i) ~= "integer" or i < 1 or i > #nums then i = 1 end
    summary.picked = nums[i]
    return zones[nums[i]], summary, corrective, #bad > 0 and table.concat(bad, ", ") or nil
end
-- The zones of a summary for the OK line: "Zone1 x20, Zone2 x20" (at most M.ZONE_LIST, then "+N more").
function M.zoneText(summary)
    local parts = {}
    for i, z in ipairs(summary.zones) do
        if i > M.ZONE_LIST then parts[#parts + 1] = string.format("+%d more", #summary.zones - M.ZONE_LIST) break end
        parts[#parts + 1] = string.format("Zone%d x%d", z.n, z.count)
    end
    return table.concat(parts, ", ")
end
-- A generator's Equipment entries { { path, kind, world } } (kind: the marker kind of the entry's class, or nil;
-- world: whether it is in this level) against its own path and the spawned objects (marker path -> actor path).
-- Core story 56: unpicked (marker path -> true, optional) are the Lever markers the lever pick left out this match: such
-- an entry is checked like the others, then left out and listed in dropped ({ { index, path } }).
-- Returns the actor paths, nil (no failure) and dropped; or nil and why (the first bad entry); or, when every entry was left out, nil,
-- "Equipment only names unpicked levers", dropped, true (the generator is skipped without a failure).
function M.checkEquipment(entries, selfPath, spawned, unpicked)
    if #entries == 0 then return nil, "Equipment is empty" end
    if #entries > M.LIMIT.equipment then return nil, string.format("Equipment has %d entries, cap %d", #entries, M.LIMIT.equipment) end
    local out, seen, dropped = {}, {}, {}
    for i, e in ipairs(entries) do
        if not e.path then return nil, string.format("Equipment[%d] is empty or not a live actor", i) end
        if e.path == selfPath then return nil, string.format("Equipment[%d] names the generator itself", i) end
        if not e.kind then return nil, string.format("Equipment[%d] (%s) is not one of %s's markers", i, quote(e.path), NAME) end
        if not e.world then return nil, string.format("Equipment[%d] (%s) is not in this level", i, quote(e.path)) end
        if seen[e.path] then return nil, string.format("Equipment[%d] (%s) is listed twice", i, quote(e.path)) end
        seen[e.path] = true
        if unpicked and unpicked[e.path] then dropped[#dropped + 1] = { index = i, path = e.path }
        else
            local a = spawned[e.path]
            if not a then return nil, string.format("Equipment[%d] (%s marker %s) has no spawned object", i, e.kind, quote(e.path)) end
            out[#out + 1] = a
        end
    end
    if #out == 0 then return nil, "Equipment only names unpicked levers", dropped, true end
    return out, nil, dropped
end
-- Map service story 22: a Generator marker's Lights and Doors lists (pure; unit-tested). Entries are { path, world } for a
-- light and { path, kind, world } for a door (an empty table when the slot is empty or not a live actor); total is the
-- list's real length when only the first cap + 1 entries were read. listedBy: light actor path -> how many generators list
-- it (M.listedBy). Both return the checked actor paths (a light's, or a Door marker's spawned door when spawned is given,
-- else the marker's own), or nil and why (the first bad entry). An empty list is fine (an empty result).
local function entryLabel(path) return quote(tostring(path):match("[%.:]([^%.:]+)$") or path) end
function M.checkLights(entries, listedBy, total)
    if type(entries) ~= "table" then return nil, "Lights is not a list" end
    if type(total) ~= "number" then total = #entries end
    if total > M.LIMIT.lights then return nil, string.format("Lights has %d entries, cap %d", total, M.LIMIT.lights) end
    local out, seen = {}, {}
    for i, e in ipairs(entries) do
        if type(e) ~= "table" or type(e.path) ~= "string" then return nil, string.format("Lights[%d] is empty or not a live actor", i) end
        local label = entryLabel(e.path)
        if not e.world then return nil, string.format("Lights[%d] (%s) is not in this level", i, label) end
        if seen[e.path] then return nil, string.format("Lights[%d] (%s) is listed twice", i, label) end
        seen[e.path] = true
        if listedBy and (listedBy[e.path] or 0) > 1 then return nil, string.format("Lights[%d] (%s) is also listed by another Generator marker", i, label) end
        out[#out + 1] = e.path
    end
    return out
end
function M.checkDoors(entries, spawned, total)
    if type(entries) ~= "table" then return nil, "Doors is not a list" end
    if type(total) ~= "number" then total = #entries end
    if total > M.LIMIT.doors then return nil, string.format("Doors has %d entries, cap %d", total, M.LIMIT.doors) end
    local out, seen = {}, {}
    for i, e in ipairs(entries) do
        if type(e) ~= "table" or type(e.path) ~= "string" then return nil, string.format("Doors[%d] is empty or not a live actor", i) end
        local label = entryLabel(e.path)
        if type(e.kind) ~= "string" then return nil, string.format("Doors[%d] (%s) is not one of %s's markers", i, label, NAME) end
        if e.kind ~= "Door" then return nil, string.format("Doors[%d] (%s) is a %s marker, not a Door marker", i, label, quote(e.kind)) end
        if not e.world then return nil, string.format("Doors[%d] (%s) is not in this level", i, label) end
        if seen[e.path] then return nil, string.format("Doors[%d] (%s) is listed twice", i, label) end
        seen[e.path] = true
        if type(spawned) == "table" then
            local a = spawned[e.path]
            if not a then return nil, string.format("Doors[%d] (%s) has no spawned door", i, label) end
            out[#out + 1] = a
        else out[#out + 1] = e.path end
    end
    return out
end
-- lists: { { entries... } per generator } -> light path -> number of generators listing it (a repeat inside one list is
-- counted once; checkLights refuses it on its own).
function M.listedBy(lists)
    local n = {}
    if type(lists) ~= "table" then return n end
    for _, entries in ipairs(lists) do
        local mine = {}
        for _, e in ipairs(type(entries) == "table" and entries or {}) do
            if type(e) == "table" and type(e.path) == "string" and not mine[e.path] then
                mine[e.path] = true
                n[e.path] = (n[e.path] or 0) + 1
            end
        end
    end
    return n
end
-- The light sorter: entries { { path, class } } (class "spot", "point" or "rect"; anything else is "other") -> the
-- generator's four arrays by name (lists of paths, in order).
M.LIGHT_ARRAY = { spot = "Spotlights", point = "Pointlights", rect = "RecLights" }
function M.sortLights(entries)
    local out = { Spotlights = {}, Pointlights = {}, RecLights = {}, Actors = {} }
    if type(entries) ~= "table" then return out end
    for _, e in ipairs(entries) do
        if type(e) == "table" and type(e.path) == "string" then
            local list = out[M.LIGHT_ARRAY[e.class] or "Actors"]
            list[#list + 1] = e.path
        end
    end
    return out
end
-- An intel task's text: the marker's TaskText, or when empty "Recover the classified material: " + the id split at
-- lower->upper case ("DemoIntelNorth" -> "... Demo Intel North"), as the demo loader derives it.
function M.taskText(id, text)
    if type(text) == "string" and text ~= "" then return text end
    return M.TASK_PREFIX .. (tostring(id):gsub("(%l)(%u)", "%1 %2"))
end
-- Core story 51: the classified lever groups. levers: the level's ClassifiedLever markers { { name, area, id } }, sorted
-- by name; intelIds: id -> the Intel marker that took it (the intel markers the host keeps). Per marker, AreaName and
-- UniqueIdentifier pass the intel checks; markers with the same id are one group, which needs one AreaName and an id no
-- Intel marker uses. Returns the groups { { id, area, members = { entries } } } in order of their first marker, and the
-- problems in order { { marker = name, why } | { id = id, why } } (each is one FAIL line; that marker or group is
-- skipped). Pure: the host's intel section and a client's Area Name (localIntel) both use it; levers come in marker-name
-- order (markersOf sorts), which is what "first" means below. Returns groups, problems, textProblems; localIntel ignores
-- the third and the text (a bad text never skips a group, so the host and a client still agree on which groups exist).
-- Map service story 25: a lever's optional text (the marker's TaskText) gives its group a Journal line: g.text is the
-- first valid non-empty text among the group's levers in marker-name order, "" (the derived text) when none has one.
-- Differing texts in one group are allowed and the first wins: the levers must agree on AreaName because that picks the
-- objective, but a text is only a line of prose, and refusing the group over it would cost the map the whole task. A text
-- that fails M.checkText (LIMIT.text, printable ASCII) never skips a lever or its group (unlike an Intel marker, whose
-- text is its task's only source): it is listed in the third result { { marker = name, why } } (kept groups only, one FAIL
-- line each) and that lever counts as having no text.
function M.leverGroups(levers, intelIds)
    local groups, byId, problems = {}, {}, {}
    for _, l in ipairs(levers) do
        local okA, whyA = M.checkText(l.area, M.LIMIT.area)
        local okI, whyI = M.checkId(l.id)
        if not okA then problems[#problems + 1] = { marker = l.name, why = "AreaName " .. whyA }
        elseif not okI then problems[#problems + 1] = { marker = l.name, why = "UniqueIdentifier " .. whyI }
        else
            local g = byId[l.id]
            if not g then g = { id = l.id, area = l.area, members = {} } byId[l.id] = g groups[#groups + 1] = g end
            g.members[#g.members + 1] = l
        end
    end
    local out = {}
    for _, g in ipairs(groups) do
        local other
        for _, l in ipairs(g.members) do if l.area ~= g.area then other = l break end end
        if other then
            problems[#problems + 1] = { id = g.id, why = string.format("its levers name different AreaNames (%s %q, %s %q)", quote(g.members[1].name), g.area, quote(other.name), other.area) }
        elseif intelIds[g.id] then
            problems[#problems + 1] = { id = g.id, why = string.format("UniqueIdentifier %q is already used by %s", g.id, quote(intelIds[g.id])) }
        else out[#out + 1] = g end
    end
    local textProblems = {}
    for _, g in ipairs(out) do
        g.text = ""
        for _, l in ipairs(g.members) do
            local t = l.text
            if t == nil then t = "" end
            local okT, whyT = M.checkText(t, M.LIMIT.text, true)
            if not okT then textProblems[#textProblems + 1] = { marker = l.name, why = "TaskText " .. whyT }
            elseif t ~= "" and g.text == "" then g.text = t end
        end
    end
    return out, problems, textProblems
end
-- <Core>_DescribeObjectives' text -> { objectives, selected, rep, area, tasks = { { objective, index, state, id, text,
-- tstate, ttext } }, over }, or nil and why. Extra fields and other line kinds are ignored (the format is add-only);
-- at most LIMIT.tasks task lines are read (over = true when there are more). On a client the values come from another
-- player: they are only compared and used as lookup keys.
function M.parseDescribe(s)
    if type(s) ~= "string" then return nil, "not a string (" .. type(s) .. ")" end
    local d = { tasks = {}, over = false }
    local first = true
    for line in (s .. "\n"):gmatch("([^\n]*)\n") do
        if first then
            first = false
            local o, sel, rep, area = line:match("^manager\t(%-?%d+)\t(%-?%d+)\t([01])\t([^\t]*)")
            if not o then return nil, "no manager line" end
            d.objectives, d.selected, d.rep, d.area = tonumber(o), tonumber(sel), rep == "1", area
        elseif line:find("^task\t") then
            if #d.tasks >= M.LIMIT.tasks then d.over = true break end
            local o, i, st, id, tx, ts, tt = line:match("^task\t(%d+)\t(%d+)\t([01])\t([^\t]*)\t([^\t]*)\t([01])\t([^\t]*)")
            if not o then return nil, string.format("task line %d is malformed", #d.tasks + 1) end
            d.tasks[#d.tasks + 1] = { objective = tonumber(o), index = tonumber(i), state = st == "1", id = id, text = tx, tstate = ts == "1", ttext = tt }
        end
    end
    return d
end
-- The host's readback against what it filled (tasks { { id, text } }): true, or false and why.
function M.checkReadback(d, area, tasks)
    if d.objectives ~= 1 then return false, string.format("%s objectives (want 1)", tostring(d.objectives)) end
    if d.selected ~= 0 then return false, string.format("selected=%s (want 0)", tostring(d.selected)) end
    if d.area ~= area then return false, string.format("Area Name %q (want %q)", tostring(d.area), area) end
    if #d.tasks ~= #tasks or d.over then return false, string.format("%d tasks (want %d)", #d.tasks, #tasks) end
    for i, want in ipairs(tasks) do
        local t = d.tasks[i]
        if t.objective ~= 0 or t.id ~= want.id or t.text ~= want.text or t.ttext ~= want.text or t.state or t.tstate then
            return false, string.format("task %d reads %s %q imposter %q State=%s TraitorState=%s (want %s %q)", i, quote(t.id), t.text, t.ttext,
                tostring(t.state), tostring(t.tstate), want.id, want.text)
        end
    end
    return true
end
-- One line's worth of a readback.
function M.describeText(d)
    local parts = {}
    for _, t in ipairs(d.tasks) do parts[#parts + 1] = string.format("%s State=%s %q imposter %q TraitorState=%s", quote(t.id), tostring(t.state), t.text, t.ttext, tostring(t.tstate)) end
    return string.format("objectives=%s selected=%s replicates=%s area=%q tasks=[%s]", tostring(d.objectives), tostring(d.selected), tostring(d.rep), d.area, table.concat(parts, "; "))
end
-- A client's manager: the area its replicated task ids name among the local Intel markers (idArea: id -> area), or nil
-- and why. Untrusted input: every id passes checkId before it is used as a key; more than LIMIT.tasks tasks, a bad or
-- unknown id, or ids of two areas are refused.
function M.areaFor(d, idArea)
    if d.over then return nil, string.format("more than %d tasks", M.LIMIT.tasks) end
    if #d.tasks == 0 then return nil, "no tasks" end
    local area
    for i, t in ipairs(d.tasks) do
        local okI, why = M.checkId(t.id)
        if not okI then return nil, string.format("task %d's id %s (%s)", i, why, quote(t.id)) end
        local a = idArea[t.id]
        if not a then return nil, string.format("task %d's id %s matches no Intel marker here", i, t.id) end
        if area and a ~= area then return nil, string.format("its ids name two areas (%q and %q)", area, a) end
        area = a
    end
    return area
end

-- ---------------------------------------------------------------- core story 52: Inside boxes (pure)
local function finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end
local function finiteVec(v) return type(v) == "table" and finite(v.X) and finite(v.Y) and finite(v.Z) end
local function dot3(a, b) return a.X * b.X + a.Y * b.Y + a.Z * b.Z end
local function cross3(a, b) return { X = a.Y * b.Z - a.Z * b.Y, Y = a.Z * b.X - a.X * b.Z, Z = a.X * b.Y - a.Y * b.X } end
local function numText(v)
    if type(v) ~= "number" then return type(v) end
    if v ~= v then return "nan" end -- not the C library's spelling ("-nan(ind)" on Windows)
    return string.format("%g", v)
end
-- An Inside marker's box: loc (its location), scale (GetActorScale3D) and axes { forward, right, up } (its unit
-- vectors), each { X, Y, Z }. The marker's box is a 100 uu cube resting on its origin, so the half extent is
-- 50 * |scale| per axis and the centre is loc + up * 50 * scale.Z. Returns { c, h, ax }, or nil and why: a scale axis
-- <= 0 or not finite, a half extent over M.LIMIT.insideExtent, an unreadable location or rotation.
function M.insideBox(loc, scale, axes)
    if type(scale) ~= "table" then return nil, "scale unreadable" end
    for _, k in ipairs({ "X", "Y", "Z" }) do
        local v = scale[k]
        if not finite(v) or v <= 0 then return nil, string.format("scale %s=%s (each axis must be a number over 0)", k, numText(v)) end
    end
    local h = { X = 50 * math.abs(scale.X), Y = 50 * math.abs(scale.Y), Z = 50 * math.abs(scale.Z) }
    for _, k in ipairs({ "X", "Y", "Z" }) do
        if h[k] > M.LIMIT.insideExtent then return nil, string.format("half extent %s=%g uu, cap %d", k, h[k], M.LIMIT.insideExtent) end
    end
    if not finiteVec(loc) then return nil, "location unreadable" end
    if type(axes) ~= "table" or not (finiteVec(axes[1]) and finiteVec(axes[2]) and finiteVec(axes[3])) then return nil, "rotation unreadable" end
    local up = axes[3]
    return { c = { X = loc.X + up.X * h.Z, Y = loc.Y + up.Y * h.Z, Z = loc.Z + up.Z * h.Z }, h = h, ax = { axes[1], axes[2], axes[3] } }
end
-- Whether two Inside boxes (M.insideBox) intersect once a's half extents grow by gap: the separating-axis test for
-- oriented boxes (the 3 + 3 face normals and the 9 edge cross products; a near-zero cross product, from parallel
-- edges, is skipped). Touching counts (a small tolerance for the float round trip).
function M.insideTouch(a, b, gap)
    local ha = { a.h.X + gap, a.h.Y + gap, a.h.Z + gap }
    local hb = { b.h.X, b.h.Y, b.h.Z }
    local t = { X = b.c.X - a.c.X, Y = b.c.Y - a.c.Y, Z = b.c.Z - a.c.Z }
    local axes = { a.ax[1], a.ax[2], a.ax[3], b.ax[1], b.ax[2], b.ax[3] }
    for i = 1, 3 do for j = 1, 3 do axes[#axes + 1] = cross3(a.ax[i], b.ax[j]) end end
    for _, l in ipairs(axes) do
        local len = math.sqrt(dot3(l, l))
        if len > 1e-6 then
            local n = { X = l.X / len, Y = l.Y / len, Z = l.Z / len }
            local ra, rb = 0, 0
            for i = 1, 3 do
                ra = ra + ha[i] * math.abs(dot3(a.ax[i], n))
                rb = rb + hb[i] * math.abs(dot3(b.ax[i], n))
            end
            if math.abs(dot3(t, n)) > ra + rb + 1e-3 then return false end
        end
    end
    return true
end
-- Each box's NearbyInside as indexes into boxes: itself first (as every stock tagged box), then the boxes it links with
-- (M.insideTouch with gap, default M.INSIDE_GAP) in list order. Pairwise and symmetric: each pair is tested once and
-- the answer goes to both; no transitive closure.
function M.insideLinks(boxes, gap)
    gap = gap or M.INSIDE_GAP
    local out = {}
    for i = 1, #boxes do out[i] = { i } end
    for i = 1, #boxes do
        for j = i + 1, #boxes do
            if M.insideTouch(boxes[i], boxes[j], gap) then
                out[i][#out[i] + 1] = j
                out[j][#out[j] + 1] = i
            end
        end
    end
    return out
end

-- ---------------------------------------------------------------- core story 56: the satellite lever pick (pure)
-- The Start marker's rule { min, max, groupMin } (LeversMin, LeversMax, LeverGroupMin): each an integer 0..LIMIT.leverRule.
-- Returns { min, max, groupMin } as integers, or nil and why (naming the setting).
local RULE_FIELDS = { { "min", "LeversMin" }, { "max", "LeversMax" }, { "groupMin", "LeverGroupMin" } }
function M.checkLeverRule(rule)
    local out = {}
    for _, f in ipairs(RULE_FIELDS) do
        local v = type(rule) == "table" and rule[f[1]] or nil
        local i = type(v) == "number" and math.tointeger(v) or nil
        if not i or i < 0 or i > M.LIMIT.leverRule then
            return nil, string.format("%s %s isn't an integer 0..%d", f[2], quote(v == nil and "unreadable" or numText(v)), M.LIMIT.leverRule)
        end
        out[f[1]] = i
    end
    return out
end
-- Which Lever markers the host keeps this match. levers: { { path, name, group } } (group: the marker's Group, "" for
-- none); rule: the Start marker's { min, max, groupMin }, nil when there is no Start marker; pick(n) -> 1..n (default
-- M.pick; an answer out of range counts as 1). The rule is off (every lever kept, no summary) without a rule, while
-- max is 0, or with no Lever markers. Otherwise, with N levers and G named groups: lo = max(min, 1, G * groupMin),
-- hi = min(max, N), k = lo + pick(hi - lo + 1) - 1; each group (in name order) first gets groupMin of its levers drawn
-- without replacement, then the rest of k is drawn from every lever not yet kept. A Group that fails M.checkText
-- (LIMIT.group) counts as no group and is listed in summary.badGroups. A rule that can't be met keeps every lever and
-- returns the problem: a bad value, min > max, a group with fewer than groupMin levers, G * groupMin > max, min > N.
-- Returns keep (path -> true), summary { n, k, min, max, groupMin, kept = { names }, unpicked = { { path, name,
-- group } }, badGroups = { { name, why } } } | nil, problem | nil. kept and unpicked are in name order.
function M.planLevers(levers, rule, pick)
    pick = pick or M.pick
    local list = {}
    for _, l in ipairs(levers) do list[#list + 1] = l end
    table.sort(list, byName)
    local all = {}
    for _, l in ipairs(list) do all[l.path] = true end
    if rule == nil or rule.max == 0 or #list == 0 then return all, nil, nil end
    local n = #list
    local summary = { n = n, kept = {}, unpicked = {}, badGroups = {} }
    local r, why = M.checkLeverRule(rule)
    if not r then return all, summary, why end
    summary.min, summary.max, summary.groupMin = r.min, r.max, r.groupMin
    local groups, names, groupOf = {}, {}, {}
    for _, l in ipairs(list) do
        local g = l.group
        local okG, whyG = M.checkText(g, M.LIMIT.group, true)
        if not okG then summary.badGroups[#summary.badGroups + 1] = { name = l.name, why = whyG } g = "" end
        groupOf[l.path] = g
        if g ~= "" then
            if not groups[g] then groups[g] = {} names[#names + 1] = g end
            table.insert(groups[g], l)
        end
    end
    table.sort(names)
    if r.min > r.max then return all, summary, string.format("LeversMin %d > LeversMax %d", r.min, r.max) end
    for _, g in ipairs(names) do
        if #groups[g] < r.groupMin then return all, summary, string.format('group "%s" has %d of LeverGroupMin %d', g, #groups[g], r.groupMin) end
    end
    if #names * r.groupMin > r.max then return all, summary, string.format("%d groups x LeverGroupMin %d > LeversMax %d", #names, r.groupMin, r.max) end
    if r.min > n then return all, summary, string.format("LeversMin %d > %d Lever markers", r.min, n) end
    local lo, hi = math.max(r.min, 1, #names * r.groupMin), math.min(r.max, n)
    if lo > hi then return all, summary, string.format("at least %d levers needed, at most %d possible", lo, hi) end -- not reached after the checks above
    local function draw(m)
        local i = pick(m)
        if math.type(i) ~= "integer" or i < 1 or i > m then i = 1 end
        return i
    end
    local k = lo + draw(hi - lo + 1) - 1
    local keep, count = {}, 0
    for _, g in ipairs(names) do
        local pool = {}
        for _, l in ipairs(groups[g]) do pool[#pool + 1] = l end
        for _ = 1, r.groupMin do keep[table.remove(pool, draw(#pool)).path] = true count = count + 1 end
    end
    local pool = {}
    for _, l in ipairs(list) do if not keep[l.path] then pool[#pool + 1] = l end end
    while count < k do keep[table.remove(pool, draw(#pool)).path] = true count = count + 1 end
    summary.k = k
    for _, l in ipairs(list) do
        if keep[l.path] then summary.kept[#summary.kept + 1] = l.name
        else summary.unpicked[#summary.unpicked + 1] = { path = l.path, name = l.name, group = groupOf[l.path] } end
    end
    return keep, summary, nil
end

-- Yaw difference in degrees, normalized to [-180, 180).
function M.yawDiff(a, b)
    local d = (a - b) % 360
    if d >= 180 then d = d - 360 end
    return d
end

-- ---------------------------------------------------------------- engine helpers
local log = { info = print, warn = print, error = print, debug = function() end }
-- env.log: core's logger; env.publish(value): optional, sets <core>.map.setup (story 9).
local publisher
function M.init(env)
    if env and env.log then log = env.log end
    publisher = env and type(env.publish) == "function" and env.publish or nil
end

-- Liveness through the UFunction (never UE4SS's obj:IsValid() alone, which checks only the address). Tests replace it.
-- Map service stories 16/17: the pinned UE4SS reads ANY userdata passed as an object parameter as a UObject wrapper,
-- unchecked. A missing member's placeholder (a TrivialObject holding 0xFFFFFFFFFFFFEFFF) crashed the game inside
-- KismetSystemLibrary:IsValid, and an out array's RemoteUnrealParam entries point into the call's freed buffer
-- (docs/custom-maps.md, "Story 16"). So the gate, in order: a userdata; UE4SS's own type() names a UObject wrapper (a
-- TrivialObject has no type(), a struct value is UScriptStruct, an array TArray, a parameter RemoteUnrealParam); UE4SS's
-- own IsValid() holds (not null, not the placeholder; says nothing about liveness); then the UFunction, which stays the
-- liveness test. A refusal is an answer (false, no log); a UFunction error on a value that passed the gate is one WARN
-- per session, and false.
local UOBJECT_WRAPPERS = {
    UObject = true, AActor = true, UClass = true, UFunction = true, UStruct = true,
    UEnum = true, UWorld = true, UInterface = true, UDataTable = true,
}
local aliveWarned = false
function M.alive(o)
    if type(o) ~= "userdata" then return false end
    local okT, t = pcall(function() return o:type() end)
    if not (okT and type(t) == "string" and UOBJECT_WRAPPERS[t]) then return false end
    local okV, v = pcall(function() return o:IsValid() end)
    if not (okV and v == true) then return false end
    local ok, r = pcall(function() return StaticFindObject(KSL_ISVALID)(StaticFindObject(KSL_CDO), o) end)
    if not ok then
        if not aliveWarned then
            aliveWarned = true
            pcall(log.warn, "MAPSETUP alive: KismetSystemLibrary:IsValid raised for a %s (%s); answered false (logged once per session)", t, firstLine(r))
        end
        return false
    end
    return r == true
end
local function alive(o) return M.alive(o) end
local function try(f) local ok, v = pcall(f) if ok then return v end return nil end
local function pathOf(o) local full = o:GetFullName() return full:match("^%S+%s+(.+)$") or full end
local function fname(o) return try(function() return o:GetFName():ToString() end) or "?" end
local function str(v)
    if type(v) == "string" then return v end
    if v == nil then return nil end
    local ok, s = pcall(function() return v:ToString() end)
    return ok and type(s) == "string" and s or nil
end
local function xyz(v) return { X = v.X, Y = v.Y, Z = v.Z } end
local function rot(r) return { Pitch = r.Pitch, Yaw = r.Yaw, Roll = r.Roll } end
local function vec(v) return string.format("(%.0f,%.0f,%.0f)", v.X, v.Y, v.Z) end
local function dist(a, b) return math.sqrt((a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2 + (a.Z - b.Z) ^ 2) end
local function worldOf(a) return try(function() return pathOf(a:GetWorld()) end) end

-- Per-world state: paths and plain values only. Reset in InitGameState (once per world, before any BeginPlay).
local W = {}
-- Story 9: the signal. signalValue is the last value published (nil before the first); a repeat logs nothing.
local signalValue
local function publish(v)
    if v == signalValue then return end
    signalValue = v
    log.info("MAPSETUP signal %s", v)
    if not publisher then return end
    local okP, errP = pcall(publisher, v)
    if not okP and not W.publishWarned then
        W.publishWarned = true -- once per world (newWorld resets W)
        log.warn("MAPSETUP signal %s couldn't be published (%s); the setup goes on", v, firstLine(errP))
    end
end
function M.signal() return signalValue end
-- This machine's setup in this world has finished: done, or failed <n> (n = this world's FAIL lines so far). Once per
-- world, so neither a doubled LoadMap nor a later loop failure changes it.
local function finish()
    if W.finished or not W.world then return end
    W.finished = true
    if W.host then log.info(M.relevantText(W.relevant)) end
    local n = W.fails or 0
    publish(n > 0 and string.format("failed %d %s", n, W.world) or ("done " .. W.world))
end
local function newWorld(wp)
    -- Core story 54: the previous world's fuel keeper handles are freed (the vehicles are gone with it).
    for _, e in ipairs(W.fuel or {}) do pcall(REF.free, e.h) end
    W = { fuel = {}, world = wp, done = {}, deferred = {}, spawned = {}, filled = {}, oneWay = {}, objects = 0, fails = 0, poss = 0 }
    publish(wp and ("pending " .. wp) or "none")
end
local function ok(fmt, ...) W.objects = (W.objects or 0) + 1 log.info("OK " .. fmt, ...) end
local function fail(fmt, ...) W.fails = (W.fails or 0) + 1 log.info("FAIL " .. fmt, ...) end
function M.state() return W end

-- isHost, cached per world (AGENTS.md "Networking"): set in the LoadMap post-hook, computed at the Start marker's
-- BeginPlay (which comes first) when the cache is for another world.
local hostCache = {}
function M.isHost(world, fresh)
    local wp = pathOf(world)
    if not fresh and hostCache.world == wp then return hostCache.value end
    local k = StaticFindObject(KSL_CDO)
    local v = k:IsServer(world) == true and k:IsStandalone(world) ~= true
    hostCache = { world = wp, value = v }
    return v
end

-- Game classes by weak handle (core's Nucleus_Ref): a handle that derefs to nil means GC dropped the class.
local classes = {}
local extraClasses = {} -- story 75: "item:<Name>" -> { package, class } of a catalogue item, registered when first asked for
local function loadClass(key, allowLoad)
    local h = classes[key]
    if h ~= nil then
        local c = try(function() return REF.deref(h) end)
        if alive(c) then return c end
        pcall(REF.free, h)
        classes[key] = nil
    end
    if not allowLoad then return nil end
    local p = M.GAME[key] or extraClasses[key]
    local helpers = StaticFindObject(HELPERS)
    local okG, cls = pcall(function() return helpers:GetAsset({ PackageName = FName(p[1]), AssetName = FName(p[2]) }) end)
    if not okG or not alive(cls) then return nil, okG and "not found" or firstLine(cls) end
    local okR, hr = pcall(REF.ref, cls)
    if okR then classes[key] = hr else log.warn("MAPSETUP no weak handle for %s: %s", p[2], firstLine(hr)) end
    return cls
end
-- Every world load: the classes the setup spawns, so they are likely in memory at the next level's BeginPlay.
function M.preload()
    local n, miss = 0, {}
    for _, k in ipairs(M.GAME_ORDER) do
        local c, why = loadClass(k, true)
        if c then n = n + 1 else miss[#miss + 1] = M.GAME[k][2] .. " (" .. tostring(why) .. ")" end
    end
    -- Story 75: every catalogued item, so a marker's item is in memory at the level's BeginPlay like the classes above.
    for _, name in ipairs(M.ITEM_NAMES) do
        local key = "item:" .. name
        extraClasses[key] = extraClasses[key] or M.itemClassPair(CATALOGUE.items[name])
        local c, why
        if extraClasses[key] then c, why = loadClass(key, true) else why = "malformed catalogue path" end
        if c then n = n + 1 else miss[#miss + 1] = tostring(CATALOGUE.items[name].class) .. " (" .. tostring(why) .. ")" end
    end
    if #miss > 0 then log.warn("MAPSETUP preload: %d of %d game classes; missing: %s", n, #M.GAME_ORDER + #M.ITEM_NAMES, table.concat(miss, ", ")) end
    return n
end

-- Story 69: EnemyWaypoint markers get their own cap (the stock maps hold 1297 to 3994 waypoint actors); every other kind
-- keeps M.LIMIT.markers.
function M.markerCap(kind) if kind == "EnemyWaypoint" then return M.LIMIT.waypoints end return M.LIMIT.markers end
-- One kind's markers in the world (by full class path; another mod's class of the same short name doesn't count),
-- sorted by name, capped.
local function markersOf(kind, wp)
    local cp = M.markerClass(kind)
    local out = {}
    for _, a in ipairs(FindAllOf(M.markerShort(kind)) or {}) do
        if alive(a) and try(function() return a:GetClass():GetFullName():find(cp, 1, true) ~= nil end) and worldOf(a) == wp then
            out[#out + 1] = a
        end
    end
    table.sort(out, function(x, y) return fname(x) < fname(y) end)
    local cap = M.markerCap(kind)
    if #out > cap then
        fail("WIRE %d %s markers in the level, cap %d; the rest are skipped", #out, kind, cap)
        for i = #out, cap + 1, -1 do out[i] = nil end
    end
    return out
end
-- The marker kind of an actor's class, when it is one of core's markers.
local function kindOf(a)
    local cp = try(function() return a:GetClass():GetFullName() end)
    if type(cp) ~= "string" then return nil end
    local k = cp:match("/Game/Mods/" .. NAME .. "/Map/BP_Marker_(%w+)%.BP_Marker_%w+_C$")
    return k
end

-- Story 10 (V8.3.5): the game's own maps place these actors in the level on every machine; ours are spawned on the host
-- at run time, so a client got one only while inside the actor's net cull distance (Bunker: 23 of 285 doors, no
-- satellite lever, no intel). The objects a map-wide objective needs are always relevant, set right after the spawn,
-- before the first replication. Doors and items keep the default relevancy.
M.RELEVANT = { "classified", "lever", "intel", "radio", "generator", "scanner" }
local relevantWhat
function M.relevantSet()
    if not relevantWhat then
        relevantWhat = {}
        for _, k in ipairs(M.RELEVANT) do relevantWhat[M.GAME[k][2]] = true end
    end
    return relevantWhat
end
-- Marks a just-spawned (host side) actor always relevant when its class is in the set, and counts it; the read-back
-- is one log line each (few objects), which the VM runs check.
function M.markRelevant(a, what)
    if not M.relevantSet()[what] then return false end
    pcall(function() a.bAlwaysRelevant = true end)
    local got = try(function() return a.bAlwaysRelevant end)
    log.info("RELEVANT %s bAlwaysRelevant=%s", what, tostring(got))
    if got ~= true then fail("WIRE %s: bAlwaysRelevant reads %s after setting it", what, tostring(got)) return false end
    W.relevant = W.relevant or {}
    W.relevant[what] = (W.relevant[what] or 0) + 1
    return true
end
-- One line per setup: how many objects were marked, by class.
function M.relevantText(counts)
    local names, n = {}, 0
    for k, c in pairs(counts or {}) do names[#names + 1] = k n = n + c end
    table.sort(names)
    for i, k in ipairs(names) do names[i] = k .. "=" .. counts[k] end
    return string.format("MAPSETUP always relevant (map-wide objectives): %d objects%s", n, #names > 0 and (" (" .. table.concat(names, ", ") .. ")") or "")
end

-- Spawns cls at the marker's own transform (or with rotation r0, and core story 52: at location at0, when given); nil
-- (and one FAIL line) when it fails.
local function spawnAt(world, cls, m, what, r0, at0)
    local at, r = at0 or xyz(m:K2_GetActorLocation()), r0 or rot(m:K2_GetActorRotation())
    local okS, a = pcall(function() return world:SpawnActor(cls, at, r) end)
    if not okS or not alive(a) then
        fail("WIRE %s marker=%s: spawn at %s failed (%s)", what, fname(m), vec(at), okS and "no actor" or firstLine(a))
        return nil
    end
    M.markRelevant(a, what)
    return a, at, r
end
-- The position check: the object stands at its marker (distance 0, yaw 0).
local function posCheck(a, at, r, what, m)
    local okP, got, yaw = pcall(function() return xyz(a:K2_GetActorLocation()), a:K2_GetActorRotation().Yaw end)
    W.poss = (W.poss or 0) + 1
    if not okP then return fail("POS %s marker=%s: unreadable (%s)", what, fname(m), firstLine(got)) end
    local d, dy = dist(got, at), M.yawDiff(yaw, r.Yaw)
    local good = d <= M.EPS and math.abs(dy) <= M.EPS
    log.info("%s POS %s marker=%s distance=%.3f yaw=%.3f", good and "OK" or "FAIL", what, fname(m), d, dy)
    if not good then W.fails = (W.fails or 0) + 1 end
end
-- The sky's position check (story 8): grounded, not 0-distance. The game's Ground UDS Actor moves the sky to the hit of
-- a trace from 50 above to 150 below it, + 90 Z, so it passes when X and Y are the marker's, yaw is 0, and Z is the
-- marker's (nothing hit) or in the grounded band, marker Z + M.GROUND_MIN to + M.GROUND_MAX. got and yaw are plain
-- values read back (nil when unreadable); returns whether it passed.
M.GROUND_MIN, M.GROUND_MAX = -60, 140
function M.groundedCheck(got, yaw, at, what, name)
    W.poss = (W.poss or 0) + 1
    if type(got) ~= "table" or type(got.X) ~= "number" or type(got.Y) ~= "number" or type(got.Z) ~= "number" or type(yaw) ~= "number" then
        fail("POS %s marker=%s: unreadable", what, name)
        return false
    end
    local dz, dy = got.Z - at.Z, M.yawDiff(yaw, 0)
    local good = math.abs(got.X - at.X) <= M.EPS and math.abs(got.Y - at.Y) <= M.EPS and math.abs(dy) <= M.EPS
        and (math.abs(dz) <= M.EPS or (dz >= M.GROUND_MIN - M.EPS and dz <= M.GROUND_MAX + M.EPS))
    if good then log.info("OK POS %s marker=%s grounded dz=%.3f yaw=%.3f", what, name, dz, dy)
    else fail("POS %s marker=%s grounded dz=%.3f yaw=%.3f offX=%.3f offY=%.3f (need X and Y at the marker, yaw 0, dz 0 or %d..%d)",
        what, name, dz, dy, got.X - at.X, got.Y - at.Y, M.GROUND_MIN, M.GROUND_MAX) end
    return good
end
-- Sets an object array property from a Lua list; returns the resulting length.
local function setArray(o, prop, list)
    local okA, errA = pcall(function() o[prop] = list end)
    local n = try(function() return o[prop]:GetArrayNum() end)
    if n ~= #list then log.warn("MAPSETUP set %s: %s (length %s, want %d)", prop, okA and "ok" or firstLine(errA), tostring(n), #list) end
    return n
end
-- A marker's string setting (FString), or nil.
local function setting(m, prop) return str(try(function() return m[prop] end)) end

-- ---------------------------------------------------------------- objectives (story 6; core's natives)
local function native(suffix) local f = _G[NAME .. suffix] if type(f) == "function" then return f end return nil end
-- A manager read back through <Core>_DescribeObjectives: the parsed table, or nil and why.
local function describePath(path)
    local f = native("_DescribeObjectives")
    if not f then return nil, NAME .. "_DescribeObjectives is missing (native part)" end
    local okD, s = pcall(f, path)
    if not okD then return nil, firstLine(s) end
    return M.parseDescribe(s)
end
-- Host, right after a manager spawned: one objective, a task per valid Intel marker of its area (list { { id, text } }),
-- then the readback. A refusal is one FAIL line and the rest of the setup goes on.
local function fillManager(mgrPath, area, list)
    local set = native("_SetObjectives")
    if not set then return fail("OBJECTIVES %q: %s_SetObjectives is missing (native part); no tasks filled", area, NAME) end
    local d0, e0 = describePath(mgrPath)
    log.info("OBJECTIVES %q before the fill: %s", area, d0 and string.format("objectives=%s selected=%s", tostring(d0.objectives), tostring(d0.selected)) or ("unreadable (" .. tostring(e0) .. ")"))
    local args, tasks, ids = {}, {}, {}
    for _, e in ipairs(list) do
        local text = M.taskText(e.id, e.text)
        tasks[#tasks + 1] = { id = e.id, text = text }
        ids[#ids + 1] = e.id
        args[#args + 1] = e.id
        args[#args + 1] = text
    end
    local okS, n = pcall(set, mgrPath, area, table.unpack(args))
    if not okS then return fail("OBJECTIVES %q fill refused: %s", area, firstLine(n)) end
    if n ~= #tasks then return fail("OBJECTIVES %q filled by %s_SetObjectives: %s tasks (want %d)", area, NAME, tostring(n), #tasks) end
    log.info("OK OBJECTIVES %q filled by %s_SetObjectives: objectives=1 tasks=%d (%s)", area, NAME, n, table.concat(ids, ","))
    W.filled[#W.filled + 1] = { path = mgrPath, area = area, last = {} }
    local d, e = describePath(mgrPath)
    if not d then return fail("OBJECTIVES %q read back: %s", area, tostring(e)) end
    local good, why = M.checkReadback(d, area, tasks)
    if good then log.info("OK OBJECTIVES %q read back: %s", area, M.describeText(d))
    else fail("OBJECTIVES %q read back: %s; %s", area, why, M.describeText(d)) end
end

-- ---------------------------------------------------------------- the sections (host)
-- Each runs once per world when its classes are available: during the Start marker's BeginPlay only classes still in
-- memory are used (phase "beginplay"; the rest is deferred), after the map load they are loaded (phase "loadmap"). A
-- section whose 4th element is "loadmap" runs in the LoadMap phase only: the BeginPlay phase skips it without deferring.
local SECTIONS = {} -- { name, keys, fn [, "loadmap"] }
local KIND_SECTION = { Item = "items", Intel = "intel", Computer = "computer", Lever = "lever", EnemySpawner = "spawner", EnemyWaypoint = "waypoints", Generator = "generator",
    ClassifiedLever = "intel", Door = "door", ShowcaseHelicopter = "showcase", Inside = "inside", FuelPump = "pump", Scanner = "scanner", Snowmobile = "vehicle", Snowcat = "vehicle" }

SECTIONS[#SECTIONS + 1] = { "service", { "service" }, function(world, cls)
    local list, over = {}, false
    for _, ps in ipairs(FindAllOf("PlayerStart") or {}) do
        if alive(ps) and worldOf(ps) == W.world then
            if #list >= M.LIMIT.starts then over = true break end
            list[#list + 1] = { name = fname(ps), tag = str(try(function() return ps.PlayerStartTag end)) or "", path = pathOf(ps) }
        end
    end
    local starts, zoned, corrective, problem = M.planStarts(list)
    if over then problem = (problem and problem .. ", " or "") .. string.format("more than %d PlayerStarts", M.LIMIT.starts) end
    if problem then fail("WIRE PlayerStarts: %s; %d go into the *Starts arrays", problem, #starts) end
    local sm = W.startMarker and StaticFindObject(W.startMarker)
    if not alive(sm) then return fail("WIRE GameStartService_C: the start marker is gone") end
    local svc, at, r = spawnAt(world, cls.service, sm, "GameStartService_C")
    if not svc then return end
    local objs = {}
    for _, s in ipairs(starts) do local o = StaticFindObject(s.path) if alive(o) then objs[#objs + 1] = o end end
    local bad = {}
    for _, prop in ipairs(M.STARTS) do
        local n = setArray(svc, prop, objs)
        if n ~= #objs then bad[#bad + 1] = prop .. "=" .. tostring(n) end
    end
    W.service = pathOf(svc)
    W.spawned[pathOf(sm)] = W.service
    if #bad == 0 and zoned then
        ok("WIRE GameStartService_C at %s, %d start zones (%s), picked Zone%d: 10 *Starts arrays x %d PlayerStarts (%d Corrective lobby start left out, %d untagged left out); the nuke flight starts from this service (native on V8.2)",
            vec(at), #zoned.zones, M.zoneText(zoned), zoned.picked, #objs, corrective, zoned.untagged)
    elseif #bad == 0 then
        ok("WIRE GameStartService_C at %s, 10 *Starts arrays x %d PlayerStarts (%d Corrective lobby start left out); the nuke flight starts from this service (native on V8.2)",
            vec(at), #objs, corrective)
    else
        local zt = zoned and string.format("; %d start zones (%s), picked Zone%d", #zoned.zones, M.zoneText(zoned), zoned.picked) or ""
        fail("WIRE GameStartService_C at %s: *Starts arrays not filled (%s)%s", vec(at), table.concat(bad, ", "), zt)
    end
    posCheck(svc, at, r, "GameStartService_C", sm)
end }

-- Story 75: the items. Each marker names a catalogued game item (ItemName; the old Item number must be 0). The host
-- spawns the item's class at the marker (lifted by M.itemLift so its mesh stands on the marker), then sets its catalogue
-- default Ammo or Fuel through the game's own interface functions (UpdateAmmoAmount, UpdateItemFuel), as the game's
-- ItemSpawner does. Each class is loaded only for the markers that name it; at BeginPlay a class still missing defers
-- the whole section before anything is logged or spawned.
local function numText(v) return type(v) == "number" and string.format("%.6g", v) or tostring(v) end
local ITEM_SETTERS = { { "Ammo", "UpdateAmmoAmount" }, { "Fuel", "UpdateItemFuel" } }
SECTIONS[#SECTIONS + 1] = { "items", {}, function(world, _, phase)
    local plan = {}
    for _, m in ipairs(markersOf("Item", W.world)) do
        local e, name = M.itemSpec(try(function() return m.Item end), setting(m, "ItemName"))
        local p = { m = m, e = e, name = name }
        if e then
            local key = "item:" .. name
            extraClasses[key] = extraClasses[key] or M.itemClassPair(e)
            if not extraClasses[key] then p.e, p.name = nil, "catalogue path of " .. name .. " is malformed"
            else
                p.cls, p.why = loadClass(key, phase ~= "beginplay")
                if not p.cls and phase == "beginplay" then return "defer" end
            end
        end
        plan[#plan + 1] = p
    end
    for _, p in ipairs(plan) do
        local m = p.m
        if not p.e then fail("WIRE item marker=%s: %s; skipped", fname(m), tostring(p.name))
        elseif not p.cls then
            fail("WIRE item marker=%s %s: class %s did not load (%s); skipped", fname(m), p.name, p.e.path, tostring(p.why))
        else
            local e, cn = p.e, p.e.class
            local loc = try(function() return xyz(m:K2_GetActorLocation()) end)
            local r = try(function() return rot(m:K2_GetActorRotation()) end)
            if not (finiteVec(loc) and type(r) == "table" and finite(r.Pitch) and finite(r.Yaw) and finite(r.Roll)) then
                fail("WIRE item marker=%s %s: transform unreadable; skipped", fname(m), p.name)
            else
                local lift = M.itemLift(e.bounds, r.Pitch, r.Roll)
                local at0 = { X = loc.X, Y = loc.Y, Z = loc.Z + lift }
                local it, at, rr = spawnAt(world, p.cls, m, cn, r, at0)
                if it then
                    W.spawned[pathOf(m)] = pathOf(it)
                    local notes = {}
                    for _, st in ipairs(ITEM_SETTERS) do
                        local prop, fn = st[1], st[2]
                        local want = type(e.defaults) == "table" and e.defaults[prop] or nil
                        if type(want) == "number" then
                            local f = try(function() return it[fn] end)
                            if type(f) ~= "function" then
                                notes[#notes + 1] = prop .. "=" .. numText(try(function() return it[prop] end)) .. " (class default; no " .. fn .. ")"
                            else
                                local okS, errS = pcall(f, it, want)
                                local got = try(function() return it[prop] end)
                                if not okS then
                                    fail("WIRE item marker=%s %s: %s: %s; it keeps its class default %s", fname(m), cn, fn, firstLine(errS), numText(got))
                                elseif type(got) ~= "number" or math.abs(got - want) > M.EPS then
                                    fail("WIRE item marker=%s %s: %s(%s) read back %s", fname(m), cn, fn, numText(want), numText(got))
                                else
                                    notes[#notes + 1] = prop .. "=" .. numText(got)
                                end
                            end
                        end
                    end
                    ok("WIRE item marker=%s ItemName=%s %s at %s%s replicates=%s%s", fname(m), p.name, cn, vec(at),
                        lift > 0 and string.format(" (lifted %.2f onto the surface: the mesh bottom is that far below its origin)", lift) or "",
                        tostring(try(function() return it.bReplicates end)), #notes > 0 and (" " .. table.concat(notes, " ")) or "")
                    posCheck(it, at, rr, cn, m)
                end
            end
        end
    end
end }

SECTIONS[#SECTIONS + 1] = { "intel", { "manager", "intel" }, function(world, cls, phase)
    -- Core story 51: the lever groups' class. At BeginPlay a missing one defers the whole section (nothing spawned yet);
    -- after the map load it is one FAIL line, and no group spawns or becomes a task.
    local leverMarkers = markersOf("ClassifiedLever", W.world)
    local lcls
    if #leverMarkers > 0 then
        local why
        lcls, why = loadClass("classified", phase ~= "beginplay")
        if not lcls and phase == "beginplay" then return "defer" end
        if not lcls then
            fail("WIRE classified: class %s.%s did not load (%s); no lever group spawned or added as a task", M.GAME.classified[1], M.GAME.classified[2], tostring(why))
        end
    end
    local areas, order, ids = {}, {}, {}
    for _, m in ipairs(markersOf("Intel", W.world)) do
        local area, id = setting(m, "AreaName"), setting(m, "UniqueIdentifier")
        local text = setting(m, "TaskText") or "" -- empty: the text is derived from the id
        local okA, whyA = M.checkText(area, M.LIMIT.area)
        local okI, whyI = M.checkId(id)
        local okT, whyT = M.checkText(text, M.LIMIT.text, true)
        if not okA then fail("WIRE intel marker=%s: AreaName %s; skipped", fname(m), whyA)
        elseif not okI then fail("WIRE intel marker=%s: UniqueIdentifier %s; skipped", fname(m), whyI)
        elseif not okT then fail("WIRE intel marker=%s: TaskText %s; skipped", fname(m), whyT)
        elseif ids[id] then fail("WIRE intel marker=%s: UniqueIdentifier %q is already used by %s; skipped", fname(m), id, ids[id])
        else
            ids[id] = fname(m)
            if not areas[area] then areas[area] = {} order[#order + 1] = area end
            table.insert(areas[area], { m = m, id = id, text = text })
        end
    end
    -- The lever groups join their AreaName's area (a new one for a lever-only area), one task each.
    if lcls then
        local levers = {}
        for _, m in ipairs(leverMarkers) do
            levers[#levers + 1] = { name = fname(m), m = m, area = setting(m, "AreaName"), id = setting(m, "UniqueIdentifier"), text = setting(m, "TaskText") }
        end
        local groups, problems, textProblems = M.leverGroups(levers, ids)
        for _, p in ipairs(textProblems) do fail("WIRE classified marker=%s: %s; using the derived text", p.marker, p.why) end
        for _, p in ipairs(problems) do
            if p.marker then fail("WIRE classified marker=%s: %s; skipped", p.marker, p.why)
            else fail("WIRE classified id=%s: %s; skipped", quote(p.id), p.why) end
        end
        for _, g in ipairs(groups) do
            if not areas[g.area] then areas[g.area] = {} order[#order + 1] = g.area end
            table.insert(areas[g.area], { m = g.members[1].m, id = g.id, text = g.text, group = g })
        end
    end
    for _, area in ipairs(order) do
        local list = areas[area]
        local first = list[1].m
        local mgr, at, r = spawnAt(world, cls.manager, first, "ObjectiveManager_C")
        -- The groups' levers spawn before the fill: a group whose levers don't all spawn gets no task.
        local tasks, groups = {}, {}
        for _, e in ipairs(list) do
            if not e.group then tasks[#tasks + 1] = e
            elseif not mgr then fail("WIRE classified id=%s: no ObjectiveManager_C for %q; skipped", e.id, area)
            else
                local spawned, missing = {}, 0
                for _, l in ipairs(e.group.members) do
                    local a, lat, lr = spawnAt(world, lcls, l.m, "Lever_Classified_C")
                    if a then spawned[#spawned + 1] = { l = l, a = a, at = lat, r = lr } else missing = missing + 1 end
                end
                if missing > 0 then
                    for _, sp in ipairs(spawned) do pcall(function() sp.a:K2_DestroyActor() end) end
                    fail("WIRE classified id=%s: %d of %d levers didn't spawn; the group gets no task; skipped", e.id, missing, #e.group.members)
                else
                    tasks[#tasks + 1] = e
                    groups[#groups + 1] = { e = e, levers = spawned }
                end
            end
        end
        if mgr then
            -- Area Name from Lua (an FText property); Objectives only through core's native (a Lua write to the struct
            -- array crashes the pinned UE4SS), which sets Area Name again.
            pcall(function() mgr["Area Name"] = FText(area) end)
            local got = str(try(function() return mgr["Area Name"] end))
            if got == area then ok("WIRE ObjectiveManager_C %q Area Name=%s at %s (marker=%s)", area, got, vec(at), fname(first))
            else fail("WIRE ObjectiveManager_C %q: Area Name reads %q", area, tostring(got)) end
            posCheck(mgr, at, r, "ObjectiveManager_C", first)
            if #tasks > 0 then
                local okF, errF = pcall(fillManager, pathOf(mgr), area, tasks)
                if not okF then fail("OBJECTIVES %q fill threw: %s", area, firstLine(errF)) end
            end
        end
        for _, e in ipairs(list) do
            if not e.group then
                local intel, iat, ir = spawnAt(world, cls.intel, e.m, "BP_CM_V4_C")
                if intel then
                    pcall(function() intel.UniqueIdentifer = e.id end)
                    if mgr then pcall(function() intel.ObjectiveManager = mgr end) end
                    local gotId = str(try(function() return intel.UniqueIdentifer end))
                    local gotMgr = mgr ~= nil and alive(try(function() return intel.ObjectiveManager end))
                    W.spawned[pathOf(e.m)] = pathOf(intel)
                    if gotId == e.id and gotMgr then ok("WIRE intel BP_CM_V4_C %s in %q at %s (manager true)", e.id, area, vec(iat))
                    else fail("WIRE intel BP_CM_V4_C %s in %q: UniqueIdentifer=%q manager=%s", e.id, area, tostring(gotId), tostring(gotMgr)) end
                    posCheck(intel, iat, ir, "BP_CM_V4_C", e.m)
                end
            end
        end
        -- Every lever of a group is spawned; now each one's fields: its area's manager, the id, the other levers. Never
        -- an objective's Actors (the native doesn't write it), so the game's variant pick can't destroy them.
        for _, g in ipairs(groups) do
            for _, sp in ipairs(g.levers) do
                local others = {}
                for _, o in ipairs(g.levers) do if o ~= sp then others[#others + 1] = o.a end end
                pcall(function() sp.a.ObjectiveManager = mgr end)
                pcall(function() sp.a["Unique Identifier"] = g.e.id end)
                local n = setArray(sp.a, "Levers", others)
                -- A runtime-spawned lever must replicate, as Lever_Actor_C.
                local rep = try(function() return sp.a.bReplicates end)
                if rep ~= true then pcall(function() sp.a:SetReplicates(true) end) end
                local rep2 = try(function() return sp.a.bReplicates end)
                local gotId = str(try(function() return sp.a["Unique Identifier"] end))
                local gotMgr = alive(try(function() return sp.a.ObjectiveManager end))
                W.spawned[pathOf(sp.l.m)] = pathOf(sp.a)
                if gotId == g.e.id and gotMgr and n == #others and rep2 == true then
                    ok("WIRE classified Lever_Classified_C %s in %q marker=%s at %s Levers=%d manager=true bReplicates=true (spawned with %s)", g.e.id, area, sp.l.name, vec(sp.at), n, tostring(rep))
                else
                    fail("WIRE classified Lever_Classified_C %s in %q marker=%s: Unique Identifier=%q manager=%s Levers=%s (want %d) bReplicates=%s", g.e.id, area, sp.l.name,
                        tostring(gotId), tostring(gotMgr), tostring(n), #others, tostring(rep2))
                end
                posCheck(sp.a, sp.at, sp.r, "Lever_Classified_C", sp.l.m)
            end
        end
    end
end }

-- A Computer marker's settings, checked (shared by the computer section and, core story 57, M.evacPairs): its name,
-- Landing and ReinforcementStart, and why it is skipped (nil when it is fine).
local function computerCheck(cm, wp)
    local name = setting(cm, "LocationName")
    local okN, whyN = M.checkText(name, M.LIMIT.location, true)
    local landing = try(function() return cm.Landing end)
    local start = try(function() return cm.ReinforcementStart end)
    local why
    if not okN then why = "LocationName " .. whyN
    elseif not alive(landing) then why = "no Landing set"
    elseif kindOf(landing) ~= "Landing" or worldOf(landing) ~= wp then why = "Landing " .. quote(fname(landing)) .. " is not a Landing marker in this level"
    elseif not alive(start) then why = "no ReinforcementStart set"
    elseif worldOf(start) ~= wp then why = "ReinforcementStart " .. quote(fname(start)) .. " is not in this level" end
    return name, landing, start, why
end

-- Map service story 26: one Landing start setting, in metres. A missing property is the default, silently: nil, or UE4SS's
-- userdata placeholder for a member the class doesn't have (a marker class from a core older than this setting; the VM run
-- read it from a Landing of a pak without the setting). A value that isn't a finite number in range is nil, why (the caller
-- falls back to the default).
function M.checkEvacStart(name, v, spec)
    if v == nil or type(v) == "userdata" then return spec.default end
    if type(v) ~= "number" then return nil, string.format("%s is %s, not a number", name, quote(type(v))) end
    if not finite(v) or v < spec.min or v > spec.max then
        return nil, string.format("%s %s isn't in %d..%d m", name, quote(string.format("%.6g", v)), spec.min, spec.max)
    end
    return v
end

-- Core story 57: the evac pairs of a world, every machine: each Computer marker that passes computerCheck, in marker
-- order, as a flat list { cx, cy, cz, lx, ly, lz, up, back, ... } (the computer marker's location, its Landing's, then the
-- start's height and distance over the Landing in uu: its StartHeight and StartDistance, story 26), and how many pairs;
-- at most M.EVAC_MAX (over = true when more were valid). Also the problems found, one per bad Landing setting (each
-- Landing once; that setting is its default). Nothing is logged or spawned here.
function M.evacPairs(world)
    local wp = pathOf(world)
    local list, n, over, problems, seen = {}, 0, false, {}, {}
    for _, cm in ipairs(markersOf("Computer", wp)) do
        local _, landing, _, why = computerCheck(cm, wp)
        if not why then
            local c, l = try(function() return xyz(cm:K2_GetActorLocation()) end), try(function() return xyz(landing:K2_GetActorLocation()) end)
            if finiteVec(c) and finiteVec(l) then
                if n >= M.EVAC_MAX then over = true break end
                n = n + 1
                local up, back = M.EVAC_START.height.default, M.EVAC_START.distance.default
                local lp = pathOf(landing) or fname(landing)
                for _, e in ipairs({ { "StartHeight", M.EVAC_START.height }, { "StartDistance", M.EVAC_START.distance } }) do
                    local got, why = M.checkEvacStart(e[1], try(function() return landing[e[1]] end), e[2])
                    if why then
                        if not seen[lp .. e[1]] then
                            seen[lp .. e[1]] = true
                            problems[#problems + 1] = string.format("Landing marker=%s: %s; using %d m", fname(landing), why, e[2].default)
                        end
                        got = e[2].default
                    end
                    if e[1] == "StartHeight" then up = got else back = got end
                end
                for _, v in ipairs({ c.X, c.Y, c.Z, l.X, l.Y, l.Z, up * 100, back * 100 }) do list[#list + 1] = v end
            end
        end
    end
    return list, n, over, problems
end

SECTIONS[#SECTIONS + 1] = { "computer", { "radio" }, function(world, cls)
    for _, cm in ipairs(markersOf("Computer", W.world)) do
        local name, landing, start, why = computerCheck(cm, W.world)
        if why then fail("WIRE BP_Radio_C marker=%s: %s; skipped", fname(cm), why)
        else
            local landAt = xyz(landing:K2_GetActorLocation())
            local radio, at, r = spawnAt(world, cls.radio, cm, "BP_Radio_C")
            if radio then
                pcall(function() radio["Location Name"] = name end)
                pcall(function() radio.HelicopterLocation = landAt end)
                pcall(function() radio.ReinformantLocation = start end)
                local gotName = str(try(function() return radio["Location Name"] end))
                local gotHeli = try(function() return xyz(radio.HelicopterLocation) end)
                local gotStart = try(function() return radio.ReinformantLocation end)
                W.spawned[pathOf(cm)] = pathOf(radio)
                if gotName == name and gotHeli and dist(gotHeli, landAt) <= M.EPS and alive(gotStart) and pathOf(gotStart) == pathOf(start) then
                    ok("WIRE BP_Radio_C %q HelicopterLocation=%s ReinformantLocation=%s", name, vec(gotHeli), fname(start))
                else
                    fail("WIRE BP_Radio_C %q: Location Name=%q HelicopterLocation=%s ReinformantLocation=%s", name, tostring(gotName),
                        gotHeli and vec(gotHeli) or "?", alive(gotStart) and fname(gotStart) or "none")
                end
                posCheck(radio, at, r, "BP_Radio_C", cm)
            end
        end
    end
end }

-- Core story 56: this match's lever pick, once per world (host only: only the host's sections run), cached in W.levers
-- as { keep = marker path -> true, unpicked = marker path -> true }. The rule is read from the world's one Start marker
-- (none: off). Logs one OK PICK line and an OK SKIP line per unpicked marker, or one FAIL PICK line when the rule can't be
-- met (every lever kept), and a FAIL PICK line per bad Group. Never touches a lever: unpicked ones are just not spawned.
local function leverPick(ms)
    if W.levers then return W.levers end
    local sm = W.startMarker and StaticFindObject(W.startMarker)
    local rule
    if alive(sm) then
        rule = { min = try(function() return sm.LeversMin end), max = try(function() return sm.LeversMax end), groupMin = try(function() return sm.LeverGroupMin end) }
    end
    local levers = {}
    for _, m in ipairs(ms) do levers[#levers + 1] = { path = pathOf(m), name = fname(m), group = setting(m, "Group") } end
    local keep, sum, problem = M.planLevers(levers, rule)
    for _, b in ipairs(sum and sum.badGroups or {}) do fail("PICK Lever marker=%s: Group %s; treated as no group", b.name, b.why) end
    if problem then fail("PICK levers: %s; kept all %d", problem, #levers)
    elseif sum then
        log.info("OK PICK levers kept %d of %d (min %d max %d groupMin %d): %s", sum.k, sum.n, sum.min, sum.max, sum.groupMin, table.concat(sum.kept, ", "))
        for _, u in ipairs(sum.unpicked) do log.info("OK SKIP Lever marker=%s group=%s not picked", u.name, u.group ~= "" and u.group or "(none)") end
    end
    local unpicked = {}
    for _, l in ipairs(levers) do if not keep[l.path] then unpicked[l.path] = true end end
    W.levers = { keep = keep, unpicked = unpicked }
    return W.levers
end

SECTIONS[#SECTIONS + 1] = { "lever", { "lever" }, function(world, cls)
    local ms = markersOf("Lever", W.world)
    local plan = leverPick(ms)
    for _, m in ipairs(ms) do
        local lever, at, r
        if plan.keep[pathOf(m)] then lever, at, r = spawnAt(world, cls.lever, m, "Lever_Actor_C") end
        if lever then
            -- A runtime-spawned lever must replicate, or MultiInteract can't name it to clients.
            local rep = try(function() return lever.bReplicates end)
            if rep ~= true then pcall(function() lever:SetReplicates(true) end) end
            local rep2 = try(function() return lever.bReplicates end)
            W.spawned[pathOf(m)] = pathOf(lever)
            if rep2 == true then ok("WIRE Lever_Actor_C at %s bReplicates=true (spawned with %s)", vec(at), tostring(rep))
            else fail("WIRE Lever_Actor_C at %s: bReplicates=%s", vec(at), tostring(rep2)) end
            posCheck(lever, at, r, "Lever_Actor_C", m)
        end
    end
end }

SECTIONS[#SECTIONS + 1] = { "spawner", { "spawner" }, function(world, cls)
    for _, m in ipairs(markersOf("EnemySpawner", W.world)) do
        -- Left as stock: nothing emptied or substituted (the demo's one-Psycho step stays in its driver).
        local sp, at, r = spawnAt(world, cls.spawner, m, "AISpawner_C")
        if sp then
            W.spawned[pathOf(m)] = pathOf(sp)
            ok("WIRE AISpawner_C at %s (stock)", vec(at))
            posCheck(sp, at, r, "AISpawner_C", m)
        end
    end
end }

SECTIONS[#SECTIONS + 1] = { "waypoints", { "waypoint" }, function(world, cls)
    local n = 0
    local list = markersOf("EnemyWaypoint", W.world)
    for _, m in ipairs(list) do
        local wpA, at, r = spawnAt(world, cls.waypoint, m, "EnemyWaypointActor_C")
        if wpA then
            n = n + 1
            W.spawned[pathOf(m)] = pathOf(wpA)
            ok("WIRE waypoint marker=%s EnemyWaypointActor_C at %s", fname(m), vec(at))
            posCheck(wpA, at, r, "EnemyWaypointActor_C", m)
        end
    end
    -- The game state gathers EnemyWaypointActor_C once, at the match start; the Psycho needs at least one.
    if n >= 1 then log.info("OK WIRE %d EnemyWaypointActor_C", n)
    else fail("WIRE 0 EnemyWaypointActor_C (%d EnemyWaypoint markers; the enemy needs at least one)", #list) end
end }

-- Map service story 20: one-way emergency exit doors. The Door marker's OneWay setting (bool, default false). The game's
-- door (BP_Door_Base_C) swings its leaf SM_Door_1_L about the leaf's own origin to relative yaw +90 (-90 with Inverse), so
-- "outside" is the side the open leaf swings into and "inside" the other. The leaf's horizontal centre-minus-pivot vector d
-- (closed) rotated by +-90 degrees is the outside direction (M.doorSide, pure). The host's and each client's hooks on
-- the game's native UNNBrokenDoorPhysicsLibrary:CanInteractDoor(door), which every interaction function of the door asks first
-- ("may I?", and the host once more right before the toggle), are a pre-hook on it that answers false for a character on the
-- outside of a CLOSED one-way door: the game's own early return then runs, so the host opens nothing and a client predicts
-- nothing. Nothing is written to the door (no override, nothing to restore, nothing replicates). Measured in the VM (V8.3):
-- a Lua hook on a Blueprint function runs only after its body, so the spec's Locked? override in a hook on
-- PrimaryInteractionServer came too late; the native's pre-hook runs before the body and its returned false takes effect.
-- On the host the gate is the second CanInteractDoor call of PrimaryInteractionServer (the game has set the door's
-- Character to the interacting character by then; the AI sets none and is left alone); the first call of each sequence is
-- counted from the end of the door's interaction functions (late hooks on the four Blueprint functions that call it). On a
-- client every call is judged against the local pawn. An open door closes from both sides as stock. Each machine finds its
-- one-way doors from its own level's Door markers (the host by the spawned door, a client by position, part ONEWAY): nothing
-- another player sends is read.
M.DOOR_BASE = "/Game/ArcticResearchCenter/Blueprints/Doors/BP_Door_Base.BP_Door_Base_C"
M.DOOR_FNS = { M.DOOR_BASE .. ":PrimaryInteractionServer", M.DOOR_BASE .. ":PrimaryInteractionClient", M.DOOR_BASE .. ":SetPlayerAnimState", M.DOOR_BASE .. ":DoorClose" }
M.CHAR_CLASS = "/Game/FirstPerson/Blueprints/BP_FirstPersonCharacter.BP_FirstPersonCharacter_C"
M.MIN_LEAF = 1 -- uu: a leaf whose centre is closer than this to its pivot has no direction

-- The OneWay value read from a marker: true or false, or nil and why (pure; unit-tested).
function M.checkOneWay(v)
    if v == nil then return nil, "is unreadable" end
    if type(v) ~= "boolean" then return nil, "is not a boolean (" .. type(v) .. ")" end
    return v
end
local function finite(n) return type(n) == "number" and n == n and n > -1e9 and n < 1e9 end
local function point2(p) return type(p) == "table" and finite(p.X) and finite(p.Y) end
-- A door's geometry (closed): pivot and leaf centre points, Inverse a boolean, the leaf not on its pivot (pure).
function M.checkDoorGeometry(pivot, centre, inverse)
    if not point2(pivot) then return nil, "the leaf's pivot is not a point" end
    if not point2(centre) then return nil, "the leaf's bounds centre is not a point" end
    if type(inverse) ~= "boolean" then return nil, "Inverse is not a boolean" end
    if math.sqrt((centre.X - pivot.X) ^ 2 + (centre.Y - pivot.Y) ^ 2) < M.MIN_LEAF then return nil, "the leaf's centre is on its pivot" end
    return true
end
-- Which side of a closed door a point is on: "outside" (the side the open leaf swings into) or "inside" (also on the door's
-- plane), and the signed distance in uu; or nil and why (pure; unit-tested). The leaf's closed direction d = centre - pivot
-- rotated by Inverse ? -90 : 90 degrees (UE yaw turns X toward Y) is the outside normal.
function M.doorSide(pivot, centre, inverse, p)
    local g, why = M.checkDoorGeometry(pivot, centre, inverse)
    if not g then return nil, why end
    if not point2(p) then return nil, "the position is not a point" end
    local dx, dy = centre.X - pivot.X, centre.Y - pivot.Y
    local len = math.sqrt(dx * dx + dy * dy)
    local ux, uy
    if inverse then ux, uy = dy, -dx else ux, uy = -dy, dx end
    local s = ((p.X - pivot.X) * ux + (p.Y - pivot.Y) * uy) / len
    return s > 0 and "outside" or "inside", s
end
-- The gate's decision (pure; unit-tested): true when the call must be refused, and the signed distance. entry: a registered
-- one-way door { pivot, centre, inverse } or nil; doorOpen: the door's DoorOpen (only a closed door, false, is gated);
-- loc: the interacting character's location, or nil; call: the host's count of CanInteractDoor calls in this sequence (only
-- the second is judged), nil on a client (every call).
function M.oneWayBlocks(entry, doorOpen, loc, call)
    if type(entry) ~= "table" or doorOpen ~= false or loc == nil then return false end
    if call ~= nil and call ~= 2 then return false end
    local side, s = M.doorSide(entry.pivot, entry.centre, entry.inverse, loc)
    return side == "outside", s
end

-- Reads a spawned or replicated door's closed geometry from the game: the leaf's own location (the pivot), its bounds
-- origin and Inverse. nil and why when it can't be read or the door isn't closed.
local function doorGeometry(d)
    if try(function() return d.DoorOpen end) ~= false then return nil, "the door is not closed" end
    local leaf = try(function() return d.SM_Door_1_L end)
    if not alive(leaf) then return nil, "no leaf component SM_Door_1_L" end
    local inverse = try(function() return d.Inverse end)
    local pivot = try(function() return xyz(leaf:K2_GetComponentLocation()) end)
    -- the leaf's world bounds centre through KismetSystemLibrary:GetComponentBounds (reading leaf.Bounds.Origin gives
    -- TrivialObject fields from Lua: VM run, map service story 20)
    local centre = try(function()
        local o, e, r = {}, {}, {}
        StaticFindObject(KSL_CDO):GetComponentBounds(leaf, o, e, r)
        return xyz(o)
    end)
    local g, why = M.checkDoorGeometry(pivot, centre, inverse)
    if not g then return nil, why end
    return { pivot = { X = pivot.X, Y = pivot.Y }, centre = { X = centre.X, Y = centre.Y }, inverse = inverse }
end

-- The gate. G.calls counts, per one-way door path, the CanInteractDoor calls since the door's last interaction function ended.
local G = { calls = {}, said = {}, errored = {} }
-- The local player's pawn on this machine (a client's interacting character is always this one), or nil.
local function localPawn()
    for _, pc in ipairs(FindAllOf("PlayerController") or {}) do
        if alive(pc) and try(function() return pc:IsLocalController() end) == true then
            local p = try(function() return pc.Pawn end)
            if alive(p) then return p end
        end
    end
end
-- The CanInteractDoor pre-hook's decision: true when this call must answer false. Counts the call first. On the host the
-- gate is the second call of PrimaryInteractionServer (the one right before the toggle; by then the game has set the door's
-- Character to the interacting character); on a client every call is judged against the local pawn (the first one of
-- PrimaryInteractionClient also guards the prediction). Anything unreadable leaves the call alone.
function M.gateCan(door)
    if next(W.oneWay or {}) == nil then return false end
    if not alive(door) then return false end
    local dp = try(function() return pathOf(door) end)
    local entry = dp and W.oneWay[dp]
    if not entry then return false end
    G.calls[dp] = (G.calls[dp] or 0) + 1
    local call = G.calls[dp]
    if W.host and call ~= 2 then return false end -- cheap exit before any reads
    local ch
    if W.host then ch = try(function() return door.Character end) else ch = localPawn() end
    -- the character: a live object of the game's character class (the AI's calls set none)
    if not alive(ch) then return false end
    local cp = try(function() return ch:GetClass():GetFullName() end)
    if type(cp) ~= "string" or not cp:find(M.CHAR_CLASS, 1, true) then return false end
    local loc = try(function() return xyz(ch:K2_GetActorLocation()) end)
    local blocks, s = M.oneWayBlocks(entry, try(function() return door.DoorOpen end), loc, W.host and call or nil)
    if not blocks then return false end
    if not G.said[dp] then
        G.said[dp] = true
        log.info("ONEWAY door %s: a player on the outside (%.0f uu from its plane) was refused (logged once per door)", entry.name, s)
    end
    return true
end
-- The end of one of the door's interaction functions (the game's own, called after its body): a new call sequence starts.
function M.gateEnd(door)
    if not alive(door) then return end
    local dp = try(function() return pathOf(door) end)
    if dp and G.calls[dp] then G.calls[dp] = 0 end
end

-- Hooks, once per function address, on every machine: the native CanInteractDoor (its pre-hook runs before the game's body
-- and a returned false makes the game's door code stop where it asks "may I?"; a Lua hook on a Blueprint function runs only
-- after its body, so the interaction functions are hooked only to end a call sequence).
M.CAN_FN = "/Script/NuclearNightmare.NNBrokenDoorPhysicsLibrary:CanInteractDoor"
local doorHooked = {}
local function argOf(a)
    if a == nil then return nil end
    local okA, v = pcall(function() return a:get() end)
    return okA and v or nil
end
local function hookFn(fnPath, cb)
    local fn = StaticFindObject(fnPath)
    if not alive(fn) then return false, "not found" end
    local key = tostring(try(function() return fn:GetAddress() end))
    if doorHooked[fnPath] == key then return true end
    local okH, e = pcall(RegisterHook, fnPath, cb)
    if okH then doorHooked[fnPath] = key return true end
    return false, firstLine(e)
end
local function logGateFault(what, err)
    if G.errored[what] then return end
    G.errored[what] = true
    log.error("ONEWAY %s failed (logged once): %s", what, firstLine(err))
end
function M.installDoorHooks()
    local okC, why = hookFn(M.CAN_FN, function(ctx, door)
        local veto = false
        local okG, err = pcall(function() veto = M.gateCan(argOf(door)) end)
        if not okG then logGateFault("CanInteractDoor gate", err) return end
        if veto then return false end
    end)
    if not okC then return false, "CanInteractDoor " .. tostring(why) end
    for _, fp in ipairs(M.DOOR_FNS) do
        local okH, whyH = hookFn(fp, function(ctx)
            local okG, err = pcall(function() M.gateEnd(ctx:get()) end)
            if not okG then logGateFault(fp:match(":(%w+)$") .. " end hook", err) end
        end)
        if not okH then return false, fp:match(":(%w+)$") .. " " .. tostring(whyH) end
    end
    return true
end
-- Registers a door as one-way on this machine (the gate reads it by path); false and why when the hooks can't be installed.
local function registerOneWay(d, name, geom)
    local okH, why = M.installDoorHooks()
    if not okH then return false, why end
    W.oneWay[pathOf(d)] = { name = name, pivot = geom.pivot, centre = geom.centre, inverse = geom.inverse }
    return true
end
-- Host: a spawned Door marker's OneWay. Only a marker that says true does any work; a bad value is one FAIL line.
local function wireOneWay(m, d, at)
    local okR, raw = pcall(function() return m.OneWay end)
    if not okR then raw = nil end
    local v, why = M.checkOneWay(raw)
    if v == nil then return fail("WIRE door %s marker=%s OneWay %s; skipped", M.GAME.door[2], fname(m), why) end
    if v ~= true then return end
    local geom, gwhy = doorGeometry(d)
    if not geom then return fail("WIRE door %s marker=%s OneWay: %s; the door is not one-way", M.GAME.door[2], fname(m), gwhy) end
    local okG, hwhy = registerOneWay(d, fname(m), geom)
    if not okG then return fail("WIRE door %s marker=%s OneWay: the hooks could not be installed (%s); the door is not one-way", M.GAME.door[2], fname(m), tostring(hwhy)) end
    log.info("ONEWAY door marker=%s at %s: opens from the inside only (Inverse=%s, leaf %.0f uu from its pivot)", fname(m), vec(at), tostring(geom.inverse),
        math.sqrt((geom.centre.X - geom.pivot.X) ^ 2 + (geom.centre.Y - geom.pivot.Y) ^ 2))
end

-- Core story 51: doors (DoorOffice_C, unlocked by its class defaults; it replicates as spawned).
SECTIONS[#SECTIONS + 1] = { "door", { "door" }, function(world, cls)
    for _, m in ipairs(markersOf("Door", W.world)) do
        local d, at, r = spawnAt(world, cls.door, m, M.GAME.door[2])
        if d then
            W.spawned[pathOf(m)] = pathOf(d)
            local rep = try(function() return d.bReplicates end)
            local locked = try(function() return d["Locked?"] end)
            if rep == true and locked == false then ok("WIRE door %s marker=%s at %s bReplicates=true Locked?=%s", M.GAME.door[2], fname(m), vec(at), tostring(locked))
            else fail("WIRE door %s marker=%s at %s: bReplicates=%s Locked?=%s (want true, false)", M.GAME.door[2], fname(m), vec(at), tostring(rep), tostring(locked)) end
            posCheck(d, at, r, M.GAME.door[2], m)
            wireOneWay(m, d, at) -- map service story 20 (a marker without OneWay: one property read)
        end
    end
end }

-- Map service story 21: a Scanner marker's Door against the level. entry: { path, kind, world } of the actor the Door
-- setting names (an empty table when it is empty or not a live actor); spawned: marker path -> actor path. Returns the
-- spawned door's actor path, or nil and why (pure; unit-tested).
function M.checkScannerDoor(entry, spawned)
    if type(entry) ~= "table" or not entry.path then return nil, "Door is not set (empty, or not a live actor)" end
    local label = quote(tostring(entry.path):match("[%.:]([^%.:]+)$") or entry.path)
    if not entry.kind then return nil, string.format("Door (%s) is not one of %s's markers", label, NAME) end
    if entry.kind ~= "Door" then return nil, string.format("Door (%s) is a %s marker, not a Door marker", label, quote(entry.kind)) end
    if not entry.world then return nil, string.format("Door (%s) is not in this level", label) end
    local a = spawned[entry.path]
    if not a then return nil, string.format("Door (%s) has no spawned door", label) end
    return a
end
-- Map service story 21: hand scanners (bp_keypad_C), after the doors (it names their spawned actors). During BeginPlay it
-- waits (returns "defer") while the door section is deferred, since a scanner can't be wired to a door that isn't there yet.
SECTIONS[#SECTIONS + 1] = { "scanner", { "scanner" }, function(world, cls, phase)
    local plans = {}
    for _, m in ipairs(markersOf("Scanner", W.world)) do
        local d = try(function() return m.Door end)
        local entry = {}
        if alive(d) then
            local k = kindOf(d)
            entry = { path = pathOf(d), kind = k, world = worldOf(d) == W.world }
            if phase == "beginplay" and k == "Door" and W.deferred[KIND_SECTION.Door] then return "defer" end
        end
        plans[#plans + 1] = { m = m, entry = entry }
    end
    for _, p in ipairs(plans) do
        local m = p.m
        local doorPath, why = M.checkScannerDoor(p.entry, W.spawned)
        local door = doorPath and StaticFindObject(doorPath)
        if not doorPath then fail("WIRE scanner marker=%s: %s; skipped", fname(m), why)
        elseif not alive(door) then fail("WIRE scanner marker=%s: the spawned door is gone; skipped", fname(m))
        else
            local sc, at, r = spawnAt(world, cls.scanner, m, M.GAME.scanner[2])
            if sc then
                W.spawned[pathOf(m)] = pathOf(sc)
                local rep = try(function() return sc.bReplicates end)
                if rep ~= true then pcall(function() sc:SetReplicates(true) end) end
                local rep2 = try(function() return sc.bReplicates end)
                local okD, errD = pcall(function() sc.Door = door end)
                local gotDoor = try(function() return sc.Door end)
                local doorOk = okD and alive(gotDoor) and pathOf(gotDoor) == doorPath
                local okL, errL = pcall(function() sc:ToggleEquipment(false) end)
                local okU, errU = pcall(function() sc:ToggleEquipment(true) end)
                local locked = try(function() return door["Locked?"] end)
                if rep2 == true and doorOk and okL and okU and locked == true then
                    ok("WIRE %s marker=%s at %s bReplicates=true (spawned with %s) Door=%s Locked?=true", M.GAME.scanner[2], fname(m), vec(at), tostring(rep), fname(door))
                else
                    fail("WIRE %s marker=%s at %s: bReplicates=%s Door=%s%s Locked?=%s (want true, the door, true)%s", M.GAME.scanner[2], fname(m), vec(at), tostring(rep2),
                        doorOk and fname(door) or "not set", okD and "" or (" (" .. firstLine(errD) .. ")"), tostring(locked),
                        (okL and okU) and "" or (" ToggleEquipment: " .. firstLine(okL and errU or errL)))
                end
                posCheck(sc, at, r, M.GAME.scanner[2], m)
            end
        end
    end
end }

-- Core story 51: the showcase helicopter. Its class doesn't replicate; the game state's UpdateHeliVis(Heli) multicast
-- names it, so it is made to replicate (as the lever) to resolve on clients.
SECTIONS[#SECTIONS + 1] = { "showcase", { "showcase" }, function(world, cls)
    for _, m in ipairs(markersOf("ShowcaseHelicopter", W.world)) do
        local h, at, r = spawnAt(world, cls.showcase, m, M.GAME.showcase[2])
        if h then
            local rep = try(function() return h.bReplicates end)
            if rep ~= true then pcall(function() h:SetReplicates(true) end) end
            local rep2 = try(function() return h.bReplicates end)
            W.spawned[pathOf(m)] = pathOf(h)
            if rep2 == true then ok("WIRE showcase %s marker=%s at %s bReplicates=true (spawned with %s)", M.GAME.showcase[2], fname(m), vec(at), tostring(rep))
            else fail("WIRE showcase %s marker=%s at %s: bReplicates=%s", M.GAME.showcase[2], fname(m), vec(at), tostring(rep2)) end
            posCheck(h, at, r, M.GAME.showcase[2], m)
        end
    end
end }

-- Core story 52: the indoor volumes (BP_Inside_C), host only, never made to replicate. All in this one call, in this
-- order: spawn every valid Inside at its box's centre (the marker's full rotation, actor scale 1), set every NoHeater,
-- set every NearbyInside, then every Box:SetBoxExtent(half extent, true) last (it updates overlaps, so a pawn already
-- standing there gets the right flags). Then the readback: one OK|FAIL WIRE and one POS line per box.
local function extText(v) return string.format("%.0f,%.0f,%.0f", v.X, v.Y, v.Z) end
SECTIONS[#SECTIONS + 1] = { "inside", { "inside" }, function(world, cls)
    local list = {}
    for _, m in ipairs(markersOf("Inside", W.world)) do
        local heated = try(function() return m.Heated end)
        local box, why = M.insideBox(try(function() return xyz(m:K2_GetActorLocation()) end), try(function() return xyz(m:GetActorScale3D()) end),
            try(function() return { xyz(m:GetActorForwardVector()), xyz(m:GetActorRightVector()), xyz(m:GetActorUpVector()) } end))
        if type(heated) ~= "boolean" then fail("WIRE inside %s: Heated is %s, not a boolean; skipped", fname(m), quote(heated == nil and "unreadable" or type(heated)))
        elseif not box then fail("WIRE inside %s: bad size (%s); skipped", fname(m), why)
        else
            local r = rot(m:K2_GetActorRotation())
            local a, at = spawnAt(world, cls.inside, m, M.GAME.inside[2], r, box.c)
            if a then
                W.spawned[pathOf(m)] = pathOf(a)
                list[#list + 1] = { m = m, a = a, at = at, r = r, box = box, heated = heated }
            end
        end
    end
    for _, e in ipairs(list) do pcall(function() e.a.NoHeater = not e.heated end) end
    local boxes = {}
    for i, e in ipairs(list) do boxes[i] = e.box end
    local links = M.insideLinks(boxes)
    for i, e in ipairs(list) do
        local objs = {}
        for _, j in ipairs(links[i]) do objs[#objs + 1] = list[j].a end
        e.want = #objs
        e.nearby = setArray(e.a, "NearbyInside", objs)
    end
    for _, e in ipairs(list) do
        local h = e.box.h
        e.okE, e.errE = pcall(function() e.a.Box:SetBoxExtent({ X = h.X, Y = h.Y, Z = h.Z }, true) end)
    end
    for _, e in ipairs(list) do
        local noHeater = try(function() return e.a.NoHeater end)
        local got = try(function() return xyz(e.a.Box.BoxExtent) end)
        local h = e.box.h
        local extOk = e.okE and type(got) == "table" and finiteVec(got) and math.abs(got.X - h.X) <= M.EPS and math.abs(got.Y - h.Y) <= M.EPS and math.abs(got.Z - h.Z) <= M.EPS
        if noHeater == not e.heated and e.nearby == e.want and extOk then
            ok("WIRE inside %s heated=%s nearby=%d extent=%s", fname(e.m), tostring(e.heated), e.nearby, extText(got))
        else
            fail("WIRE inside %s %s: NoHeater=%s (want %s) nearby=%s (want %d) extent=%s (want %s)%s", fname(e.m), M.GAME.inside[2], tostring(noHeater), tostring(not e.heated),
                tostring(e.nearby), e.want, finiteVec(got) and extText(got) or "unreadable", extText(h), e.okE and "" or (" SetBoxExtent: " .. firstLine(e.errE)))
        end
        posCheck(e.a, e.at, e.r, M.GAME.inside[2], e.m)
    end
end }

-- A number for a log line (also the sky's and the vehicles').
local function fmtv(v)
    if type(v) ~= "number" then return tostring(v) end
    if v ~= v then return "nan" end -- not the C library's spelling ("-nan(ind)" on Windows)
    return string.format("%g", v)
end

-- Core story 54: fuel pumps (GasPump_Interactable_C) at the marker's full transform. The class replicates by its
-- defaults (DORM_Initial); its refuelling is the game's own native menu (NN_GasPump). Its BeginPlay rolls the pump's own
-- Fuel (the VM demo-solo run read 33.48 right after the spawn, class default 100), as on stock maps, so the readback
-- wants a number in 0..M.FUEL_MAX, not 100.
SECTIONS[#SECTIONS + 1] = { "pump", { "pump" }, function(world, cls)
    for _, m in ipairs(markersOf("FuelPump", W.world)) do
        local p, at, r = spawnAt(world, cls.pump, m, M.GAME.pump[2])
        if p then
            W.spawned[pathOf(m)] = pathOf(p)
            local rep = try(function() return p.bReplicates end)
            local fuel = try(function() return p.Fuel end)
            local hasComp = alive(try(function() return p.NN_GasPump end))
            if rep == true and type(fuel) == "number" and fuel >= 0 and fuel <= M.FUEL_MAX and hasComp then
                ok("WIRE pump %s marker=%s at %s bReplicates=true Fuel=%.2f NN_GasPump=ok", M.GAME.pump[2], fname(m), vec(at), fuel)
            else
                fail("WIRE pump %s marker=%s at %s: bReplicates=%s Fuel=%s NN_GasPump=%s (want true, 0..100, a component)", M.GAME.pump[2], fname(m), vec(at),
                    tostring(rep), fmtv(fuel), hasComp and "ok" or "missing")
            end
            posCheck(p, at, r, M.GAME.pump[2], m)
        end
    end
end }

-- Core story 54: a vehicle marker's settings: Fuel (a number in 0..M.FUEL_MAX) and InfiniteFuel (a boolean). Returns
-- fuel, infinite, or nil, nil and why (pure; unit-tested).
function M.checkVehicle(fuel, infinite)
    if type(fuel) ~= "number" or fuel ~= fuel or fuel < 0 or fuel > M.FUEL_MAX then
        return nil, nil, string.format("Fuel %s isn't a number in 0..%d", quote(fuel == nil and "unreadable" or fmtv(fuel)), M.FUEL_MAX)
    end
    if type(infinite) ~= "boolean" then
        return nil, nil, string.format("InfiniteFuel is %s, not a boolean", quote(infinite == nil and "unreadable" or type(infinite)))
    end
    return fuel, infinite
end
-- Core story 54: the vehicles. Each kind's class is loaded only when the level has its markers, so a class that doesn't
-- load fails only its own kind. At BeginPlay a missing class defers the whole section (nothing spawned yet).
SECTIONS[#SECTIONS + 1] = { "vehicle", {}, function(world, _, phase)
    local plan = {}
    for _, v in ipairs(M.VEHICLES) do
        local ms = markersOf(v.kind, W.world)
        if #ms > 0 then
            local c, why = loadClass(v.key, phase ~= "beginplay")
            if not c and phase == "beginplay" then return "defer" end
            plan[#plan + 1] = { v = v, ms = ms, cls = c, why = why }
        end
    end
    for _, p in ipairs(plan) do
        local v, cn = p.v, M.GAME[p.v.key][2]
        local lower = v.kind:lower()
        if not p.cls then
            fail("WIRE vehicle: class %s.%s did not load (%s); no %s spawned", M.GAME[v.key][1], cn, tostring(p.why), v.kind)
        else
            for _, m in ipairs(p.ms) do
                local fuel, infinite, why = M.checkVehicle(try(function() return m.Fuel end), try(function() return m.InfiniteFuel end))
                local loc = try(function() return xyz(m:K2_GetActorLocation()) end)
                local yaw = try(function() return m:K2_GetActorRotation().Yaw end)
                if not fuel then fail("WIRE %s %s: %s; skipped", lower, fname(m), why)
                elseif not (finiteVec(loc) and finite(yaw)) then fail("WIRE %s %s: transform unreadable; skipped", lower, fname(m))
                else
                    local at = { X = loc.X, Y = loc.Y, Z = loc.Z + M.VEHICLE_LIFT }
                    local a, _, r = spawnAt(world, p.cls, m, cn, { Pitch = 0, Yaw = yaw, Roll = 0 }, at)
                    if a then
                        W.spawned[pathOf(m)] = pathOf(a)
                        posCheck(a, at, r, cn, m) -- right after the spawn, before physics settles it
                        local okS, errS = pcall(function() a[v.setter](a, fuel) end)
                        local got = try(function() return a.Fuel end)
                        local rep = try(function() return a.bReplicates end)
                        if not okS then
                            fail("WIRE %s %s marker=%s fuel setter: %s %s; it keeps the game's random fuel %s", lower, cn, fname(m), v.setter, firstLine(errS), fmtv(got))
                        elseif type(got) ~= "number" or math.abs(got - fuel) > M.EPS or rep ~= true then
                            fail("WIRE %s %s marker=%s at %s: fuel=%s (want %.2f) bReplicates=%s (want true); the vehicle stays", lower, cn, fname(m), vec(at),
                                type(got) == "number" and string.format("%.2f", got) or fmtv(got), fuel, tostring(rep))
                        else
                            ok("WIRE %s %s marker=%s at %s fuel=%.2f infinite=%s bReplicates=true", lower, cn, fname(m), vec(at), got, tostring(infinite))
                            if infinite then
                                local okR, h = pcall(REF.ref, a)
                                if okR and h ~= nil then
                                    W.fuel[#W.fuel + 1] = { h = h, cls = cn, setter = v.setter, marker = fname(m), refills = 0 }
                                else
                                    fail("FUEL %s marker=%s: no weak handle (%s); InfiniteFuel isn't kept", cn, fname(m), okR and "nil" or firstLine(h))
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end }

-- Map service story 22: the generator's lights and doors (engine side).
-- A Generator marker's actor list (prop "Lights" or "Doors"): the first cap + 1 entries as { path, world [, kind] } (an
-- empty table for an empty or dead slot) and the list's real length. No object is kept, only paths.
local function readActorList(gm, prop, cap, withKind)
    local n = try(function() return gm[prop]:GetArrayNum() end)
    if type(n) ~= "number" then n = 0 end
    local out = {}
    for i = 1, math.min(n, cap + 1) do
        local e = try(function() return gm[prop][i] end)
        if alive(e) then
            local ent = { path = pathOf(e), world = worldOf(e) == W.world }
            if withKind then ent.kind = kindOf(e) end
            out[#out + 1] = ent
        else out[#out + 1] = {} end
    end
    return out, n
end
local LIGHT_CLASS = { spot = "/Script/Engine.SpotLight", point = "/Script/Engine.PointLight", rect = "/Script/Engine.RectLight" }
local LIGHT_COMPONENT = "/Script/Engine.LocalLightComponent" -- the base of the point, spot and rect light components
-- The sorter's class of a light actor: "spot", "point", "rect" or "other".
local function lightClassOf(a)
    for _, k in ipairs({ "spot", "point", "rect" }) do
        local c = StaticFindObject(LIGHT_CLASS[k])
        if alive(c) and try(function() return a:IsA(c) end) == true then return k end
    end
    return "other"
end
-- The light components of an actor: its typed LightComponent (ALight: the spot, point and rect light actors; V8.3 VM run:
-- K2_GetComponentsByClass alone found none) plus K2_GetComponentsByClass(LocalLightComponent) read as a TArray (any other
-- actor with light components), without repeats.
local function lightComponents(a)
    local out, seen = {}, {}
    local function add(c)
        if not alive(c) then return end
        local path = try(function() return pathOf(c) end)
        if path and not seen[path] then seen[path] = true out[#out + 1] = c end
    end
    add(try(function() return a.LightComponent end))
    local lc = StaticFindObject(LIGHT_COMPONENT)
    local comps = alive(lc) and try(function() return a:K2_GetComponentsByClass(lc) end)
    local n = comps and try(function() return comps:GetArrayNum() end)
    if type(n) == "number" then
        for i = 1, math.min(n, 64) do add(try(function() return comps[i] end)) end
    end
    return out
end
-- Sets every light component of the actor visible or not (the game's own SetVisibility). Returns the number of components.
local function setLightsVisible(a, visible)
    local comps = lightComponents(a)
    for _, c in ipairs(comps) do pcall(function() c:SetVisibility(visible, false) end) end
    return #comps
end
-- Reads the actor's light components back: how many, and how many are not as wanted.
local function lightsReadback(a, want)
    local comps, wrong = lightComponents(a), 0
    for _, c in ipairs(comps) do if try(function() return c:IsVisible() end) ~= want then wrong = wrong + 1 end end
    return #comps, wrong
end
-- The game's own OnRep_PoweredOn? on the generator (it sets every listed light's visibility to PoweredOn?, each listed door's
-- Locked? to not PoweredOn? with FlushNetDormancy and MarkPropertyDirty, and calls ToggleEquipment on Equipment).
local function callOnRep(gen) return pcall(function() gen["OnRep_PoweredOn?"](gen) end) end
-- Host, right after a generator spawned: its lights sorted into its arrays, its doors set and locked, its lights hidden.
local function wireLights(gen, gm, p, listedBy)
    local lp, why = M.checkLights(p.lights, listedBy, p.lightsN)
    local dp
    if lp then dp, why = M.checkDoors(p.doors, W.spawned, p.doorsN) end
    if not (lp and dp) then return fail("WIRE BP_GeneratorGameplayNew_C marker=%s: %s; skipped", fname(gm), why) end
    local sorted, doors, gone = {}, {}, 0
    for _, path in ipairs(lp) do
        local o = StaticFindObject(path)
        if alive(o) then sorted[#sorted + 1] = { path = path, class = lightClassOf(o), obj = o } else gone = gone + 1 end
    end
    for _, path in ipairs(dp) do
        local o = StaticFindObject(path)
        if alive(o) then doors[#doors + 1] = o else gone = gone + 1 end
    end
    if gone > 0 then return fail("WIRE BP_GeneratorGameplayNew_C marker=%s: %d of %d lights and doors are gone; skipped", fname(gm), gone, #lp + #dp) end
    local byPath = {}
    for _, e in ipairs(sorted) do byPath[e.path] = e.obj end
    local buckets = M.sortLights(sorted)
    local counts, bad = {}, {}
    for _, prop in ipairs({ "Spotlights", "Pointlights", "RecLights", "Actors" }) do
        local objs = {}
        for _, path in ipairs(buckets[prop]) do objs[#objs + 1] = byPath[path] end
        counts[prop] = #objs
        if #objs > 0 and setArray(gen, prop, objs) ~= #objs then bad[#bad + 1] = prop end
    end
    if #doors > 0 and setArray(gen, "Doors", doors) ~= #doors then bad[#bad + 1] = "Doors" end
    -- the unpowered start: ONE call of the game's own OnRep_PoweredOn? (PoweredOn? is false at spawn) locks every listed door
    -- (Locked? true, marked dirty and flushed so it replicates) and hides every listed light; it also calls ToggleEquipment(false)
    -- on Equipment, which is the unpowered start of a generator that has lights or doors
    local okR, errR = callOnRep(gen)
    if not okR then bad[#bad + 1] = "OnRep_PoweredOn?: " .. firstLine(errR) end
    local locked = 0
    for _, dr in ipairs(doors) do
        if try(function() return dr["Locked?"] end) == true then locked = locked + 1
        else bad[#bad + 1] = "door " .. fname(dr) .. " Locked?" end
    end
    local comps, notHidden = 0, 0
    for _, e in ipairs(sorted) do
        local n, b = lightsReadback(e.obj, false)
        comps, notHidden = comps + n, notHidden + b
    end
    if #sorted > 0 and comps == 0 then bad[#bad + 1] = "no light components" end
    if notHidden > 0 then bad[#bad + 1] = notHidden .. " light components still visible" end
    local line = string.format("marker=%s Spotlights=%d Pointlights=%d RecLights=%d Actors=%d Doors=%d locked=%d light components hidden=%d",
        fname(gm), counts.Spotlights, counts.Pointlights, counts.RecLights, counts.Actors, #doors, locked, comps - notHidden)
    -- not an object (the generator was counted by its own WIRE line): a plain OK line, so objects equal position checks
    if #bad == 0 then log.info("OK WIRE BP_GeneratorGameplayNew_C %s", line)
    else fail("WIRE BP_GeneratorGameplayNew_C %s: %s", line, table.concat(bad, ", ")) end
end

-- Last: its Equipment names the actors spawned from other markers. During BeginPlay it waits (returns "defer") while
-- a section it depends on is deferred.
SECTIONS[#SECTIONS + 1] = { "generator", { "generator" }, function(world, cls, phase)
    local gens = markersOf("Generator", W.world)
    local plans = {}
    for _, gm in ipairs(gens) do
        local entries = {}
        local n = try(function() return gm.Equipment:GetArrayNum() end)
        if type(n) ~= "number" then n = 0 end
        if n > M.LIMIT.equipment then
            entries = nil
            fail("WIRE BP_GeneratorGameplayNew_C marker=%s: Equipment has %d entries, cap %d; skipped", fname(gm), n, M.LIMIT.equipment)
        else
            for i = 1, n do
                local e = try(function() return gm.Equipment[i] end)
                if alive(e) then
                    local k = kindOf(e)
                    entries[#entries + 1] = { path = pathOf(e), kind = k, world = worldOf(e) == W.world }
                    if phase == "beginplay" and k and KIND_SECTION[k] and W.deferred[KIND_SECTION[k]] then return "defer" end
                else entries[#entries + 1] = {} end
            end
        end
        -- Story 22: Lights and Doors. A Door entry whose door section is still deferred defers the generator too.
        local lights, lightsN = readActorList(gm, "Lights", M.LIMIT.lights)
        local doors, doorsN = readActorList(gm, "Doors", M.LIMIT.doors, true)
        if phase == "beginplay" and W.deferred[KIND_SECTION.Door] then
            for _, d in ipairs(doors) do if d.kind == "Door" then return "defer" end end
        end
        plans[#plans + 1] = { m = gm, entries = entries, lights = lights, lightsN = lightsN, doors = doors, doorsN = doorsN }
    end
    local listed = {}
    for _, p in ipairs(plans) do listed[#listed + 1] = p.lights end
    local listedBy = M.listedBy(listed)
    for _, p in ipairs(plans) do
        local gm = p.m
        if p.entries then
            local name = setting(gm, "LocationName")
            local okN, whyN = M.checkText(name, M.LIMIT.location, true)
            -- Core story 56: Equipment entries naming a Lever marker the pick left out are dropped (an OK line each).
            local eq, why, dropped, skip = M.checkEquipment(p.entries, pathOf(gm), W.spawned, W.levers and W.levers.unpicked)
            if okN and (eq or skip) then
                for _, d in ipairs(dropped or {}) do
                    log.info("OK PICK BP_GeneratorGameplayNew_C marker=%s: Equipment[%d] (Lever marker %s) left out, not picked", fname(gm), d.index, quote(d.path:match("[%.:]([^%.:]+)$") or d.path))
                end
            end
            if not okN then fail("WIRE BP_GeneratorGameplayNew_C marker=%s: LocationName %s; skipped", fname(gm), whyN)
            elseif skip then log.info("OK SKIP BP_GeneratorGameplayNew_C marker=%s: %s", fname(gm), why)
            elseif not eq then fail("WIRE BP_GeneratorGameplayNew_C marker=%s: %s; skipped", fname(gm), why)
            else
                local objs = {}
                for _, ap in ipairs(eq) do local o = StaticFindObject(ap) if alive(o) then objs[#objs + 1] = o end end
                if #objs ~= #eq then fail("WIRE BP_GeneratorGameplayNew_C marker=%s: %d of %d Equipment objects are gone; skipped", fname(gm), #eq - #objs, #eq)
                else
                    local gen, at, r = spawnAt(world, cls.generator, gm, "BP_GeneratorGameplayNew_C")
                    if gen then
                        pcall(function() gen["Location Name"] = name end)
                        local got = setArray(gen, "Equipment", objs)
                        W.spawned[pathOf(gm)] = pathOf(gen)
                        local gotName = str(try(function() return gen["Location Name"] end))
                        local names = {}
                        for _, o in ipairs(objs) do names[#names + 1] = try(function() return o:GetClass():GetFName():ToString() end) or "?" end
                        if got == #objs and gotName == name then
                            ok("WIRE BP_GeneratorGameplayNew_C %q Equipment=%d (%s) PoweredOn?=%s", name, got, table.concat(names, ", "), tostring(try(function() return gen["PoweredOn?"] end)))
                        else fail("WIRE BP_GeneratorGameplayNew_C %q: Equipment=%s of %d, Location Name=%q", name, tostring(got), #objs, tostring(gotName)) end
                        posCheck(gen, at, r, "BP_GeneratorGameplayNew_C", gm)
                        if p.lightsN > 0 or p.doorsN > 0 then wireLights(gen, gm, p, listedBy) end
                    end
                end
            end
        end
    end
end }

-- Story 8: the sky (LoadMap phase only). Checked in this order: a live sky already in this world (left alone, whatever
-- the Sky markers), exactly one Sky marker, a StartHour in 0..24.
function M.checkHour(h)
    if type(h) ~= "number" or h ~= h or h == math.huge or h == -math.huge then return false end
    return h >= 0 and h < 24
end
SECTIONS[#SECTIONS + 1] = { "sky", { "sky" }, function(world, cls)
    for _, a in ipairs(FindAllOf(M.GAME.sky[2]) or {}) do
        if alive(a) and worldOf(a) == W.world then
            return ok("WIRE sky: the level already has %s %s; not spawning another", M.GAME.sky[2], pathOf(a))
        end
    end
    local ms = markersOf("Sky", W.world)
    if #ms ~= 1 then return fail("WIRE sky: %d Sky markers in the level (need 1)", #ms) end
    local m = ms[1]
    local h = try(function() return m.StartHour end)
    if not M.checkHour(h) then return fail("WIRE sky marker=%s: StartHour %s isn't 0..24", fname(m), quote(fmtv(h))) end
    local sky, at = spawnAt(world, cls.sky, m, M.GAME.sky[2], { Pitch = 0, Yaw = 0, Roll = 0 })
    if not sky then return end
    W.spawned[pathOf(m)] = pathOf(sky)
    -- Story 27: the look (fog, clouds, volumetric fog, lengths, time speed); the Weather marker's problems are logged here, once.
    W.skyMarker = m
    local okL, look, problems = pcall(M.lookOf, W.world)
    if not okL then fail("LOOK the settings couldn't be read (%s); every default", firstLine(look)) look, problems = M.defaultLook(), {} end
    for _, p in ipairs(problems) do fail("LOOK %s", p) end
    W.look = look
    local okA, errA = pcall(M.applyLook, sky, "sky", look, true)
    if not okA then fail("LOOK %s threw: %s", M.GAME.sky[2], firstLine(errA)) end
    local want = h * 100
    local okT, errT = pcall(function() sky["Time of Day"] = want end)
    local okU, errU = pcall(function() sky["Update Replicated Time"](sky) end)
    if not okU then log.warn("MAPSETUP sky: Update Replicated Time failed (%s); the clients follow at its next replication", firstLine(errU)) end
    local got = try(function() return sky["Time of Day"] end)
    if not okT then
        fail("WIRE sky marker=%s: Time of Day couldn't be set to %s (%s); the sky keeps %s", fname(m), fmtv(want), firstLine(errT), fmtv(got))
    elseif type(got) ~= "number" or math.abs(got - want) > M.EPS then
        fail("WIRE sky marker=%s: Time of Day reads %s after setting %s; the sky stays", fname(m), fmtv(got), fmtv(want))
    else
        ok("WIRE %s at the sky marker: StartHour=%s Time of Day=%s bReplicates=%s Animate Time of Day=%s Time Speed=%s", M.GAME.sky[2], fmtv(h), fmtv(got),
            fmtv(try(function() return sky.bReplicates end)), fmtv(try(function() return sky["Animate Time of Day"] end)), fmtv(try(function() return sky["Time Speed"] end)))
    end
    -- Grounded, not 0-distance (story 8, decided 2026-11-06): the class grounds itself in its construction script
    -- (Ground UDS Actor, V8.1.5: a trace from 50 above to 150 below, then hit + 90 Z), and its root (SkyRoot) is Static,
    -- so K2_SetActorLocation and K2_TeleportTo can't move it back at run time. Core never tries to.
    M.groundedCheck(try(function() return xyz(sky:K2_GetActorLocation()) end), try(function() return sky:K2_GetActorRotation().Yaw end), at, M.GAME.sky[2], fname(m))
end, "loadmap" }

-- ---------------------------------------------------------------- the look: fog, weather and sky (story 27)
-- Tower Island's values (V8.3.7 SmallMap: Ultra_Dynamic_Sky_C_0 and Ultra_Dynamic_Weather_C_0) are the defaults. The six
-- settings of the Weather marker are the ones a map maker plausibly changes; every other value is fixed here (README,
-- CHANGELOG). A map without the marker gets every default.
M.LOOK = {
    Fog = { min = 0, max = 10, default = 5.8 },            -- the weather's Fog (also the sky's); Forest 8.1, Crevasse 6.2, Tutorial 7.0
    CloudCoverage = { min = 0, max = 10, default = 5 },    -- the weather's Cloud Coverage; the live sky takes the same number (V8.3.7 pair run: both 5.0; the dump's 1.5 on the sky is a saved value)
    SnowDepth = { min = 0, max = 100, default = 27 },      -- the weather's Snow Depth
    RandomWeather = { boolean = true, default = true },    -- the weather changes by itself (Tower Island: yes)
    Season = { min = 0, max = 4, default = 2.857 },        -- the weather's Season: 2.857 is mid winter
    TimeSpeed = { min = 0, max = 10, default = 1.5 },      -- the sky's Time Speed; the game's night cycle option sets its own at the match start and wins
}
M.LOOK_ORDER = { "Fog", "CloudCoverage", "SnowDepth", "RandomWeather", "Season", "TimeSpeed" }
-- The sky's other values, fixed (Tower Island's instance). Sky Light Mode 2 is NewEnumerator2.
M.LOOK_SKY = {
    { "Base Fog Density", 0.0048 }, { "Foggy Density Contribution", 0.78 }, { "Use Volumetric Fog", true }, { "Volumetric Fog Distance", 9000 },
    { "Volumetric Fog Extinction", 7 }, { "Fog Shadows", 0.7 }, { "Fog Snow Contribution", 5 }, { "Fog Start Distance when Clear", 2200 },
    { "Extra Fog Start Distance in Interior", 5000 }, { "Fog Noise Scale", 900 }, { "Fog Noise Intensity", 0.8 }, { "Fog Vertical Velocity", 0.00125 },
    { "Foggy Height Fog Falloff", 0.04 }, { "Sun Volumetric Scattering Intensity", 0.42 }, { "Moon Volumetric Scattering Intensity", 0.25 },
    { "Cloud Speed", 0.1 }, { "Night Brightness", 0 }, { "Stars Intensity", 0 }, { "Render Moon", false }, { "Sky Light Intensity", 0.15 },
    { "Sky Light Mode", 2 }, { "Real Time Capture", false }, { "Day Length", 10 }, { "Night Length", 10 }, { "Wind Speed Multiplier", 0.7 },
    { "Latitude", 32.340006 }, { "Longitude", -19 },
}
-- The weather's other values, fixed. Season Mode 1 is manual (0 takes the season from the sky's date: 3.78 in the first VM run, not
-- Tower Island's 2.857); Random Weather Variation 3 is NewEnumerator2 (0 is off); the probabilities below are
-- set through the live maps when they can be (a failure is one WARN line).
M.LOOK_WEATHER = {
    { "Snow Wind Velocity", 3000 }, { "Snow Velocity Randomization", 2 }, { "Snow Flakes Alpha", 3 }, { "Snow Coverage Lights Up Height Fog", 5 },
    { "Wind Whistling Volume", 2 }, { "Wind Directional Source Speed Scale", 30 }, { "Spawn Lightning Flashes", false }, { "Enable Screen Droplets", true },
    { "Max Material Wetness", 0 }, { "Snow Melt Duration", 350 },
}
M.LOOK_RANDOM_ON = 3
M.LOOK_PROBS = {
    ["Weather Type Probabilities (Spring)"] = { Snow_Blizzard = 1, Snow_Light = 0.5, Overcast = 0.5, Snow = 1 },
    ["Weather Type Probabilities (Summer)"] = { Snow_Blizzard = 0.5, Snow_Light = 0.9, Snow = 1.5 },
    ["Weather Type Probabilities (Autumn)"] = { Snow_Blizzard = 1, Overcast = 0.2, Snow = 2 },
    ["Weather Type Probabilities (Winter)"] = { Snow_Blizzard = 2, Snow_Light = 0.5, Snow = 2 },
}
-- One setting: a missing property (nil, or the userdata placeholder of a class without it) is the default; a value of the
-- wrong type, not finite or out of range is nil, why (the caller falls back to the default).
function M.checkLook(name, v)
    local spec = M.LOOK[name]
    if v == nil or type(v) == "userdata" then return spec.default end
    if spec.boolean then
        if type(v) ~= "boolean" then return nil, string.format("%s is %s, not a boolean", name, quote(type(v))) end
        return v
    end
    if type(v) ~= "number" then return nil, string.format("%s is %s, not a number", name, quote(type(v))) end
    if not finite(v) or v < spec.min or v > spec.max then
        return nil, string.format("%s %s isn't in %s..%s", name, quote(string.format("%.6g", v)), spec.min, spec.max)
    end
    return v
end
function M.defaultLook()
    local look = {}
    for _, name in ipairs(M.LOOK_ORDER) do look[name] = M.LOOK[name].default end
    return look
end
-- The look of a world: the Weather marker's settings (at most one; with more the first by name wins and that is a problem),
-- each checked; every bad one is its default. Returns the look { Fog = ..., ..., marker = <name or nil> } and the problems
-- (strings). Nothing is logged here.
function M.lookOf(wp)
    local look, problems = {}, {}
    local ms = markersOf("Weather", wp)
    local m = ms[1]
    if #ms > 1 then problems[#problems + 1] = string.format("%d Weather markers in the level (need at most 1); using %s", #ms, fname(m)) end
    if m then look.marker = fname(m) end
    for _, name in ipairs(M.LOOK_ORDER) do
        local got, why
        if m then got, why = M.checkLook(name, try(function() return m[name] end)) else got = M.LOOK[name].default end
        if why then
            problems[#problems + 1] = string.format("Weather marker=%s: %s; using %s", fname(m), why, tostring(M.LOOK[name].default))
            got = M.LOOK[name].default
        end
        look[name] = got
    end
    return look, problems
end
-- Sets each { name, value } pair on the object under pcall; returns the names that could not be set.
local function setAll(o, list)
    local bad = {}
    for _, e in ipairs(list) do
        if not pcall(function() o[e[1]] = e[2] end) then bad[#bad + 1] = e[1] end
    end
    return bad
end
-- The weather probabilities (four TMap<UDS_Weather_Settings_C, double>): every preset in a live map gets Tower Island's
-- value for it, 0 when Tower Island's map doesn't list it. Returns true, or false and why.
local function setProbabilities(weather)
    local n, bad = 0, {}
    for prop, want in pairs(M.LOOK_PROBS) do
        local okM, err = pcall(function()
            weather[prop]:ForEach(function(k, v) v:set(want[k:get():GetFName():ToString()] or 0) n = n + 1 end)
        end)
        if not okM then bad[#bad + 1] = prop:match("%((%a+)%)") .. ": " .. firstLine(err) end
    end
    if #bad > 0 then return false, table.concat(bad, "; "), n end
    return true, nil, n
end
-- Applies the look to a sky or a weather actor of this world: the host after its spawn, every other machine to its
-- replicated copy (Base Fog Density, the lengths and the volumetric values aren't replicated). authority: the caller owns
-- the actor (the weather's server events run only there). One OK LOOK line (some values read back) or one FAIL LOOK line.
function M.applyLook(actor, kind, look, authority)
    if (kind ~= "sky" and kind ~= "weather") or type(look) ~= "table" or actor == nil then
        fail("LOOK applyLook(%s): not an actor, a kind and a look", quote(kind))
        return false
    end
    local class = kind == "sky" and M.GAME.sky[2] or M.GAME.weather[2]
    local list, fixed, nProbsLog
    if kind == "sky" then
        -- Time Speed only on the host and only when the level has a Weather marker: without one the sky keeps the game's own (its
        -- night cycle option sets it), and on a client it is the host's, replicated
        list, fixed = { { "Fog", look.Fog }, { "Cloud Coverage", look.CloudCoverage } }, M.LOOK_SKY
        if look.marker and authority then list[#list + 1] = { "Time Speed", look.TimeSpeed } end
    else
        list, fixed = { { "Cloud Coverage", look.CloudCoverage }, { "Cloud Coverage - Manual Override", true }, { "Fog", look.Fog }, { "Fog - Manual Override", true },
            { "Snow Depth", look.SnowDepth }, { "Season Mode", 1 }, { "Season", look.Season }, { "Begin Play Weather is Random", look.RandomWeather },
            { "Random Weather Variation", look.RandomWeather and M.LOOK_RANDOM_ON or 0 } }, M.LOOK_WEATHER
    end
    for _, e in ipairs(fixed) do list[#list + 1] = e end
    local bad = setAll(actor, list)
    local extra
    if kind == "sky" then
        extra = "Base Fog Density=" .. fmtv(try(function() return actor["Base Fog Density"] end)) .. " Time Speed=" .. fmtv(try(function() return actor["Time Speed"] end))
    else
        local okP, whyP, nProbs = setProbabilities(actor)
        nProbsLog = nProbs
        if not okP then log.warn("MAPSETUP look: the weather probabilities couldn't be set for every season (%s); the class's own stay where they failed", tostring(whyP)) end
        if authority and look.RandomWeather then
            local okR, errR = pcall(function() actor["Restart Random Weather Variation"](actor) end)
            if not okR then log.warn("MAPSETUP look: Restart Random Weather Variation failed (%s)", firstLine(errR)) end
        end
        extra = "Cloud Coverage=" .. fmtv(try(function() return actor["Cloud Coverage"] end)) .. " Snow Depth=" .. fmtv(try(function() return actor["Snow Depth"] end))
            .. " Season=" .. fmtv(try(function() return actor["Season"] end)) .. " Random Weather Variation=" .. fmtv(try(function() return actor["Random Weather Variation"] end))
    end
    if #bad > 0 then
        fail("LOOK %s: could not set %s", class, table.concat(bad, ", "))
        return false
    end
    local fogGot = try(function() return actor["Fog"] end)
    if type(fogGot) ~= "number" or math.abs(fogGot - look.Fog) > M.EPS then
        fail("LOOK %s: Fog reads %s after setting %s", class, fmtv(fogGot), fmtv(look.Fog))
        return false
    end
    -- the weather's own values are read back too (the first VM run's Season followed the sky's date, not the setting)
    if kind == "weather" then
        for _, e in ipairs({ { "Cloud Coverage", look.CloudCoverage }, { "Snow Depth", look.SnowDepth }, { "Season", look.Season } }) do
            local got = try(function() return actor[e[1]] end)
            if type(got) ~= "number" or math.abs(got - e[2]) > M.EPS then
                fail("LOOK %s: %s reads %s after setting %s", class, e[1], fmtv(got), fmtv(e[2]))
                return false
            end
        end
    end
    local tail = authority and "" or (" name=" .. fname(actor))
    ok("LOOK %s %s: Fog=%s %s (%d fixed values%s)%s", class, authority and "host" or "local copy", fmtv(fogGot), extra, #fixed,
        kind == "weather" and (", " .. tostring(nProbsLog) .. " probabilities") or "", tail)
    return true
end

-- Story 27: the weather beside the sky the map service spawned (a level with its own sky keeps its own weather logic):
-- one Ultra_Dynamic_Weather_C unless the world already has one, with the look. Host only (LoadMap phase).
SECTIONS[#SECTIONS + 1] = { "weather", { "weather" }, function(world, cls)
    if not W.skyMarker then return end
    for _, a in ipairs(FindAllOf(M.GAME.weather[2]) or {}) do
        if alive(a) and worldOf(a) == W.world then
            return ok("WIRE weather: the level already has %s %s; not spawning another", M.GAME.weather[2], pathOf(a))
        end
    end
    local w, at = spawnAt(world, cls.weather, W.skyMarker, M.GAME.weather[2], { Pitch = 0, Yaw = 0, Roll = 0 })
    if not w then return end
    -- grounded by the class like the sky (V8.3.7 demo-evac run: dz=90), so the same check as the sky's
    M.groundedCheck(try(function() return xyz(w:K2_GetActorLocation()) end), try(function() return w:K2_GetActorRotation().Yaw end), at, M.GAME.weather[2], fname(W.skyMarker))
    ok("WIRE %s beside the sky marker: bReplicates=%s bAlwaysRelevant=%s", M.GAME.weather[2], fmtv(try(function() return w.bReplicates end)), fmtv(try(function() return w.bAlwaysRelevant end)))
    M.applyLook(w, "weather", W.look, true)
end, "loadmap" }

local function runSections(world, phase)
    for _, s in ipairs(SECTIONS) do
        local name, keys, fn = s[1], s[2], s[3]
        if not W.done[name] and not (s[4] == "loadmap" and phase == "beginplay") then
            local cls, missing = {}, nil
            for _, k in ipairs(keys) do
                local c, why = loadClass(k, phase ~= "beginplay")
                -- The service must be there at BeginPlay: one lookup of the class itself if its handle is gone (one
                -- StaticFindObject per world, not on a hot path).
                if not c and phase == "beginplay" and k == "service" then
                    local p = M.GAME.service
                    local f = StaticFindObject(p[1] .. "." .. p[2])
                    if alive(f) then c = f end
                end
                if not c then missing = { k, why } break end
                cls[k] = c
            end
            if missing and phase == "beginplay" then
                W.deferred[name] = true
            elseif missing then
                W.done[name], W.deferred[name] = true, nil
                fail("WIRE %s: class %s.%s did not load (%s); nothing of it spawned", name, M.GAME[missing[1]][1], M.GAME[missing[1]][2], tostring(missing[2]))
            else
                W.done[name], W.deferred[name] = true, nil
                local okF, r = pcall(fn, world, cls, phase)
                if not okF then fail("WIRE %s threw: %s", name, firstLine(r))
                elseif r == "defer" then W.done[name], W.deferred[name] = nil, true end
            end
        end
    end
    local def = {}
    for k in pairs(W.deferred) do def[#def + 1] = k end
    table.sort(def)
    return def
end

-- Test seam (story 75, the items scenario): runs only the items section as the host in `world` after the map load, on
-- Item markers a test spawned at run time; every other section stays untouched. Resets this world's per-world state (it
-- is a stock map: no Start marker, nothing else to set up). Returns the OK count and the FAIL count of the section.
function M.runItems(world) return M.runSection(world, "items") end
-- Story 69 (the items scenario's waypoint cost measure): the same seam for another section, "waypoints" (it needs the
-- waypoint class, loaded here the way the map load does).
function M.runSection(world, name)
    if not alive(world) then return nil, "no live world" end
    newWorld(pathOf(world))
    W.started, W.host, W.startName = true, true, name .. "-test"
    local known = false
    for _, s in ipairs(SECTIONS) do
        if s[1] == name then
            known = true
            local cls = {}
            for _, k in ipairs(s[2]) do
                cls[k] = loadClass(k, true)
                if not cls[k] then fail("WIRE %s: class %s did not load", name, k) end
            end
            local okF, err = pcall(s[3], world, name == "items" and {} or cls, "loadmap")
            if not okF then fail("WIRE %s threw: %s", name, firstLine(err)) end
        end
    end
    if not known then return nil, "no section " .. tostring(name) end
    return W.objects or 0, W.fails or 0
end

-- ---------------------------------------------------------------- the 1 s loop (story 6; every machine in a level with the Start marker)
-- Host: each core-filled manager's tasks whose State differs from TraitorState get <Core>_SetTraitorTaskState (one
-- OK|FAIL TRAITOR line per change; a manager that can no longer be read is dropped with one WARN line).
local function traitorTick()
    if #W.filled == 0 then return end
    local set = native("_SetTraitorTaskState")
    if not set then
        if not W.traitorMissing then W.traitorMissing = true fail("TRAITOR %s_SetTraitorTaskState is missing (native part); an imposter's tasks stay unticked", NAME) end
        return
    end
    for i = #W.filled, 1, -1 do
        local f = W.filled[i]
        local d, e = describePath(f.path)
        if not d then
            table.remove(W.filled, i) -- the path is dropped: no repeated lookup of a gone manager
            log.warn("TRAITOR %q: the manager can't be read any more (%s); not mirrored from now on", f.area, tostring(e))
        else
            for _, t in ipairs(d.tasks) do
                if t.state ~= t.tstate and f.last[t.id] ~= t.state then
                    f.last[t.id] = t.state -- one attempt per change
                    local okS, n = pcall(set, f.path, t.id, t.state)
                    if okS and math.type(n) == "integer" and n >= 1 then
                        log.info("OK TRAITOR %q task %s State=%s -> TraitorState=%s (%d task%s)", f.area, t.id, tostring(t.state), tostring(t.state), n, n == 1 and "" or "s")
                    else
                        fail("TRAITOR %q task %s State=%s: %s", f.area, quote(t.id), tostring(t.state), okS and (NAME .. "_SetTraitorTaskState set " .. tostring(n) .. " tasks") or firstLine(n))
                    end
                end
            end
        end
    end
end

-- Client: the local Intel markers' id -> AreaName (level actors: the same on every machine), once per world.
local function localIntel()
    if W.idArea then return W.idArea, W.areaCount end
    local map, seen, n, names = {}, {}, 0, {}
    for _, m in ipairs(markersOf("Intel", W.world)) do
        local area, id = setting(m, "AreaName"), setting(m, "UniqueIdentifier")
        local text = setting(m, "TaskText") or ""
        -- the host's checks: a marker it skips (bad AreaName, id or TaskText) never arrives, so it isn't counted
        if M.checkText(area, M.LIMIT.area) and M.checkId(id) and M.checkText(text, M.LIMIT.text, true) and map[id] == nil then
            map[id] = area
            names[id] = fname(m)
            if not seen[area] then seen[area] = true n = n + 1 end
        end
    end
    -- Core story 51: the lever groups the host keeps (the same checks), so a lever-only area gets its Area Name too.
    local levers = {}
    for _, m in ipairs(markersOf("ClassifiedLever", W.world)) do
        levers[#levers + 1] = { name = fname(m), area = setting(m, "AreaName"), id = setting(m, "UniqueIdentifier") }
    end
    for _, g in ipairs((M.leverGroups(levers, names))) do
        map[g.id] = g.area
        if not seen[g.area] then seen[g.area] = true n = n + 1 end
    end
    W.idArea, W.areaCount = map, n
    return map, n
end
-- Client: each ObjectiveManager_C of this world whose Objectives has arrived gets its Area Name from the local markers
-- its task ids name (Area Name isn't replicated). One OK|FAIL AREANAME line per manager; a refused one is left alone.
-- Stops looking once every local area is set or LIMIT.markers managers were handled.
local function areaNameTick()
    local idArea, nAreas = localIntel()
    W.areaDone = W.areaDone or {}
    W.areaSet = W.areaSet or {}
    W.areaHandled = W.areaHandled or 0
    if nAreas == 0 or (W.areaSetCount or 0) >= nAreas or W.areaHandled >= M.LIMIT.markers then return end
    if not native("_DescribeObjectives") then
        if not W.areaMissing then W.areaMissing = true fail("AREANAME %s_DescribeObjectives is missing (native part); Area Name stays unset here", NAME) end
        return
    end
    for _, mgr in ipairs(FindAllOf(M.GAME.manager[2]) or {}) do
        if W.areaHandled >= M.LIMIT.markers then break end
        local path = alive(mgr) and worldOf(mgr) == W.world and try(function() return pathOf(mgr) end)
        if path and not W.areaDone[path] then
            local d, e = describePath(path)
            if not d then
                W.areaDone[path], W.areaHandled = true, W.areaHandled + 1
                fail("AREANAME %s: unreadable (%s); left alone", fname(mgr), tostring(e))
            elseif (d.objectives or 0) >= 1 or #d.tasks > 0 then
                W.areaDone[path], W.areaHandled = true, W.areaHandled + 1
                local area, why = M.areaFor(d, idArea)
                if not area then
                    fail("AREANAME %s: %s; left alone", fname(mgr), why)
                elseif d.area == area then
                    log.info("OK AREANAME %s Area Name=%q already (tasks %d)", fname(mgr), area, #d.tasks)
                    if not W.areaSet[area] then W.areaSet[area] = true W.areaSetCount = (W.areaSetCount or 0) + 1 end
                else
                    pcall(function() mgr["Area Name"] = FText(area) end)
                    local d2 = describePath(path)
                    if d2 and d2.area == area then
                        log.info("OK AREANAME %s Area Name=%q set locally (replicated %q; tasks %d)", fname(mgr), area, d.area, #d.tasks)
                        if not W.areaSet[area] then W.areaSet[area] = true W.areaSetCount = (W.areaSetCount or 0) + 1 end
                    else
                        fail("AREANAME %s: set %q, reads %q", fname(mgr), area, tostring(d2 and d2.area))
                    end
                end
            end
        end
    end
end

-- Every machine: the cabin sound (a local effect, no actor), once per world, retried once a second for up to
-- M.CABIN_TRIES s. A failure is a FAIL line on the host and a plain line on a client (not judged there).
local function cabinLine(fmt, ...)
    if W.host then fail("CABIN " .. fmt, ...) else log.info("CABIN " .. fmt .. " (not judged on a client)", ...) end
end
local function loadAsset(p)
    local helpers = StaticFindObject(HELPERS)
    local okG, o = pcall(function() return helpers:GetAsset({ PackageName = FName(p[1]), AssetName = FName(p[2]) }) end)
    if okG and alive(o) then return o end
    return nil
end
local function cabinTick()
    local C = W.cabin
    if not C then C = { tries = 0 } W.cabin = C end
    if C.done then return end
    C.tries = C.tries + 1
    if not C.start then
        local list = {}
        for _, ps in ipairs(FindAllOf("PlayerStart") or {}) do
            if #list >= M.LIMIT.starts then break end
            if alive(ps) and worldOf(ps) == W.world and M.startTag(str(try(function() return ps.PlayerStartTag end))) == "corrective" then list[#list + 1] = pathOf(ps) end
        end
        if #list ~= 1 then
            C.done = true
            return cabinLine("sound: %d Corrective lobby starts in the level (need exactly 1); no cabin sound in this world", #list)
        end
        C.start = list[1]
    end
    local st = StaticFindObject(C.start)
    if not alive(st) then
        C.done = true -- dropped: not looked up again
        return cabinLine("sound: the Corrective lobby start %s is gone; no cabin sound in this world", quote(C.start))
    end
    local wave, att = loadAsset(M.CABIN.wave), loadAsset(M.CABIN.attenuation)
    if not (wave and att) then
        if C.tries >= M.CABIN_TRIES then
            C.done = true
            cabinLine("sound: not resolved after %d s (wave %s=%s, attenuation %s=%s); no cabin sound in this world", C.tries,
                M.CABIN.wave[1], tostring(wave ~= nil), M.CABIN.attenuation[1], tostring(att ~= nil))
        end
        return
    end
    C.done = true
    local at = xyz(st:K2_GetActorLocation())
    local gsl = StaticFindObject(GSL_CDO)
    for _, sp in ipairs(M.CABIN.spots) do
        local loc = { X = at.X + sp.delta.X, Y = at.Y + sp.delta.Y, Z = at.Z + sp.delta.Z }
        local okS, ac = pcall(function() return gsl:SpawnSoundAtLocation(st, wave, loc, { Pitch = 0, Yaw = 0, Roll = 0 }, 1.0, 1.0, 0.0, att, nil, true) end)
        local where = string.format("(%.2f,%.2f,%.2f)", loc.X, loc.Y, loc.Z)
        if okS and alive(ac) then
            log.info("OK CABIN sound %s at %s: %s (%s, %s)", sp.name, where, pathOf(ac), M.CABIN.wave[2], M.CABIN.attenuation[2])
        else
            cabinLine("sound %s at %s: SpawnSoundAtLocation gave %s (no audio device?)", sp.name, where, okS and tostring(ac) or firstLine(ac))
        end
    end
end

-- Map service story 22, client: the generator's Spotlights, Pointlights, RecLights and Actors don't replicate, so each
-- client fills them from its own level's Generator markers (the same checks as the host; nothing from the host is read) into
-- the replicated generator standing at the marker (distance 0), then sets the lights' visibility to its PoweredOn?. A
-- generator that hasn't arrived is looked for each second for as long as the world lasts (it replicates only to a client
-- near it: the lobby cabin is 450 m up), with one plain line after M.LIGHTS_TRIES s; a generator that comes back as a new
-- object (the client left its relevance and returned) is filled again. Plain lines only: a client isn't judged.
local function lightsPlan()
    local plan, raw, listed = {}, {}, {}
    for _, gm in ipairs(markersOf("Generator", W.world)) do
        local l, ln = readActorList(gm, "Lights", M.LIMIT.lights)
        local d, dn = readActorList(gm, "Doors", M.LIMIT.doors, true)
        if ln > 0 or dn > 0 then
            raw[#raw + 1] = { name = fname(gm), at = xyz(gm:K2_GetActorLocation()), lights = l, ln = ln, doors = d, dn = dn }
            listed[#listed + 1] = l
        end
    end
    local listedBy = M.listedBy(listed)
    for _, r in ipairs(raw) do
        local lp, why = M.checkLights(r.lights, listedBy, r.ln)
        local dp
        if lp then dp, why = M.checkDoors(r.doors, nil, r.dn) end
        if not (lp and dp) then log.info("LIGHTS marker=%s: %s; skipped (not judged on a client)", r.name, why)
        elseif #lp > 0 then plan[#plan + 1] = { name = r.name, at = r.at, lights = lp } end
    end
    return plan
end
local function lightsTick()
    if W.glPlan == nil then W.glPlan = lightsPlan() W.glTries = 0 end
    local todo = W.glPlan
    if #todo == 0 then return end
    W.glTries = W.glTries + 1
    local gens = {}
    for _, g in ipairs(FindAllOf(M.GAME.generator[2]) or {}) do
        if #gens >= M.LIMIT.markers then break end
        if alive(g) and worldOf(g) == W.world then gens[#gens + 1] = g end
    end
    for _, p in ipairs(todo) do
        local gen
        for _, g in ipairs(gens) do
            local at = try(function() return xyz(g:K2_GetActorLocation()) end)
            if at and dist(at, p.at) <= M.EPS then gen = g break end
        end
        local genPath = gen and try(function() return pathOf(gen) end)
        if gen and genPath ~= p.genPath then
            p.genPath = genPath
            local sorted, gone = {}, 0
            for _, path in ipairs(p.lights) do
                local o = StaticFindObject(path)
                if alive(o) then sorted[#sorted + 1] = { path = path, class = lightClassOf(o), obj = o } else gone = gone + 1 end
            end
            local byPath = {}
            for _, e in ipairs(sorted) do byPath[e.path] = e.obj end
            local buckets = M.sortLights(sorted)
            local c = {}
            for _, prop in ipairs({ "Spotlights", "Pointlights", "RecLights", "Actors" }) do
                local objs = {}
                for _, path in ipairs(buckets[prop]) do objs[#objs + 1] = byPath[path] end
                c[prop] = #objs
                if #objs > 0 then setArray(gen, prop, objs) end
            end
            local powered = try(function() return gen["PoweredOn?"] end) == true
            -- the game's own OnRep_PoweredOn? now sees the filled light arrays (it loops this client's empty Doors and
            -- Equipment); a light that still isn't as PoweredOn? says is set directly
            callOnRep(gen)
            local comps = 0
            for _, e in ipairs(sorted) do
                local n, wrong = lightsReadback(e.obj, powered)
                if wrong > 0 then setLightsVisible(e.obj, powered) end
                comps = comps + n
            end
            log.info("OK LIGHTS marker=%s Spotlights=%d Pointlights=%d RecLights=%d Actors=%d light components set visible=%s%s (client)", p.name,
                c.Spotlights, c.Pointlights, c.RecLights, c.Actors, tostring(powered), gone > 0 and (", " .. gone .. " lights gone") or "")
        elseif not gen and not p.genPath and not p.said and W.glTries >= M.LIGHTS_TRIES then
            p.said = true
            log.info("LIGHTS marker=%s: no generator at its position after %d s (still looking); its lights stay as the level has them (not judged on a client)", p.name, W.glTries)
        end
    end
end

-- Map service story 20, client: the one-way doors. Each client reads its own level's Door markers (OneWay true), finds the
-- replicated DoorOffice_C standing at each (distance 0; it replicates only to a client near it) and registers it for the hooks
-- once it is closed (its leaf geometry is measured closed). Retried each second; one plain line after M.CABIN_TRIES s without
-- a door; a door that comes back as a new object is registered again. Plain lines only: a client isn't judged.
local function oneWayPlan()
    local plan = {}
    for _, m in ipairs(markersOf("Door", W.world)) do
        local okR, raw = pcall(function() return m.OneWay end)
        if not okR then raw = nil end
        local v, why = M.checkOneWay(raw)
        if v == nil then log.info("ONEWAY marker=%s: OneWay %s; not one-way (not judged on a client)", fname(m), why)
        elseif v then plan[#plan + 1] = { name = fname(m), at = xyz(m:K2_GetActorLocation()) } end
    end
    return plan
end
local function oneWayTick()
    if W.owPlan == nil then W.owPlan = oneWayPlan() W.owTries = 0 end
    local todo = W.owPlan
    if #todo == 0 then return end
    W.owTries = W.owTries + 1
    local doors = {}
    for _, d in ipairs(FindAllOf(M.GAME.door[2]) or {}) do
        if #doors >= M.LIMIT.markers then break end
        if alive(d) and worldOf(d) == W.world then doors[#doors + 1] = d end
    end
    for _, p in ipairs(todo) do
        local door
        for _, d in ipairs(doors) do
            local at = try(function() return xyz(d:K2_GetActorLocation()) end)
            if at and dist(at, p.at) <= M.EPS then door = d break end
        end
        local dp = door and try(function() return pathOf(door) end)
        if door and dp ~= p.doorPath then
            local geom, why = doorGeometry(door)
            if geom then
                local okG, hwhy = registerOneWay(door, p.name, geom)
                if okG then
                    p.doorPath = dp
                    log.info("ONEWAY door marker=%s: opens from the inside only (client)", p.name)
                elseif not p.said then p.said = true log.info("ONEWAY marker=%s: the hooks could not be installed (%s); not one-way here (not judged on a client)", p.name, tostring(hwhy)) end
            elseif not p.said and why ~= "the door is not closed" then
                p.said = true
                log.info("ONEWAY marker=%s: %s; not one-way here (not judged on a client)", p.name, why)
            end
        elseif not door and not p.doorPath and not p.said and W.owTries >= M.CABIN_TRIES then
            p.said = true
            log.info("ONEWAY marker=%s: no door at its position after %d s (still looking); it stays as the level has it (not judged on a client)", p.name, W.owTries)
        end
    end
end

-- Core story 54, host: the InfiniteFuel keeper. Each vehicle is a weak handle; a gone one is dropped (handle freed, one
-- WARN line). Below M.FUEL_KEEP it gets its setter with M.FUEL_MAX; above M.FUEL_MAX (a perk's 200) it is left alone.
-- The first refill of each vehicle is one OK FUEL line, the rest are counted.
local function fuelTick()
    for i = #W.fuel, 1, -1 do
        local e = W.fuel[i]
        local a = try(function() return REF.deref(e.h) end)
        if not alive(a) then
            table.remove(W.fuel, i)
            pcall(REF.free, e.h)
            log.warn("FUEL %s marker=%s gone; dropped from the keeper", e.cls, e.marker)
        else
            local f = try(function() return a.Fuel end)
            if type(f) == "number" and f == f and f < M.FUEL_KEEP then
                local okS, errS = pcall(function() a[e.setter](a, M.FUEL_MAX) end)
                if not okS then
                    table.remove(W.fuel, i)
                    pcall(REF.free, e.h)
                    fail("FUEL %s marker=%s: %s failed (%s); no longer kept", e.cls, e.marker, e.setter, firstLine(errS))
                else
                    e.refills = e.refills + 1
                    if e.refills == 1 then log.info("OK FUEL kept %s marker=%s %.2f -> %d", e.cls, e.marker, f, M.FUEL_MAX) end
                end
            end
        end
    end
end

-- Map service story 27, every machine but the host: the sky and the weather the host spawned arrive by replication with
-- the class's own values for what isn't replicated (Base Fog Density, the lengths, the volumetric fog, the snow depth).
-- Each copy that arrives gets the look from this machine's own Weather marker (a level actor: the same everywhere), once,
-- for up to M.LOOK_WAIT ticks (a slow replication). Only in a level with a Sky marker, and never on an actor the level placed itself
-- (told by the name's number, M.spawnedName).
M.LOOK_WAIT = 120
M.LOOK_SETTLE = 4 -- ticks after both copies have the look before the sky's Fog is checked
-- An actor the level placed has a small number at the end of its name (the stock maps' sky and weather: _0); one spawned at run
-- time (the host's, and its replicated copy on a client, which keeps the name) has a large one (V8.3.7: Ultra_Dynamic_Sky_C_2147476323).
-- bNetStartup would say it directly, but UE4SS can't read it (a TrivialObject placeholder in the V8.3.7 pair run).
M.SPAWNED_SUFFIX = 1000000
function M.spawnedName(name)
    local n = type(name) == "string" and tonumber(name:match("_(%d+)$"))
    return n ~= nil and n ~= false and n >= M.SPAWNED_SUFFIX
end
local function lookTick()
    if W.lookDone then return end
    W.lookTicks = (W.lookTicks or 0) + 1
    if W.lookTicks > M.LOOK_WAIT or #markersOf("Sky", W.world) == 0 then W.lookDone = true return end
    W.looked = W.looked or {}
    -- the spawned (replicated) copy of a class in this world not yet handled: the actor, or nil
    local function fresh(kind, wanted)
        for _, a in ipairs(FindAllOf(M.GAME[kind][2]) or {}) do
            local path = alive(a) and worldOf(a) == W.world and try(function() return pathOf(a) end)
            if path and M.spawnedName(fname(a)) and ((wanted == "any" and true) or (not W.looked[path])) then return a, path end
        end
    end
    local look
    local skyA, skyPath = fresh("sky")
    if skyA then
        W.looked[skyPath] = true
        look = M.lookOf(W.world)
        M.applyLook(skyA, "sky", look, false)
    end
    -- The weather starts itself and connects to the sky (Initialize Weather) when the SKY starts and finds it, or in its own
    -- start: a replicated weather that arrives first never ran its startup, never drove the sky, and read Fog 0 and Cloud
    -- Coverage 0 on the sky of the V8.3.7 pair run's client (its own values 5.8 and 5). So once both are here the client
    -- connects them (Set UDS Reference, then Initialize Weather with the sky) and only then applies the look to the weather.
    local weaA, weaPath = fresh("weather")
    if weaA then
        local sky = fresh("sky", "any")
        if sky then
            W.looked[weaPath] = true
            local okR, errR = pcall(function() weaA["Set UDS Reference"](weaA) weaA["Initialize Weather"](weaA, sky) end)
            if okR then ok("LOOK %s %s: connected to the sky and started (Set UDS Reference, Initialize Weather)", M.GAME.weather[2], fname(weaA))
            else fail("LOOK %s %s: connecting it to the sky failed (%s); it may not drive the sky here", M.GAME.weather[2], fname(weaA), firstLine(errR)) end
            look = look or M.lookOf(W.world)
            M.applyLook(weaA, "weather", look, false)
        end
    end
    local n = 0
    for _ in pairs(W.looked) do n = n + 1 end
    if n < 2 then return end
    -- A few seconds after both have the look: does the sky hold its Fog? The weather drives it (Fog = the weather's UDS Fog,
    -- every tick) when connected, and on the V8.3.7 pair run's client it kept driving it to 0 although the weather itself
    -- read 5.8 (the cause isn't found). Then the sky is cut loose from the weather on this machine (Ultra Dynamic Weather
    -- empty, Connect with UDW off: its Set Variables Controlled by Weather then does nothing) and gets the look's Fog and
    -- Cloud Coverage again; the weather keeps its own snow and wind. Logged once, either way.
    W.lookWait = (W.lookWait or 0) + 1
    if W.lookWait < M.LOOK_SETTLE then return end
    W.lookDone = true
    look = look or M.lookOf(W.world)
    local sky = fresh("sky", "any")
    if not sky then return end
    local got = try(function() return sky["Fog"] end)
    if type(got) == "number" and math.abs(got - look.Fog) <= M.EPS then
        return ok("LOOK %s local copy holds Fog=%s (driven by its weather)", M.GAME.sky[2], fmtv(got))
    end
    local okC, errC = pcall(function() sky["Connect with UDW"] = false sky["Ultra Dynamic Weather"] = nil end)
    pcall(function() sky["Fog"] = look.Fog sky["Cloud Coverage"] = look.CloudCoverage end)
    local got2, cc = try(function() return sky["Fog"] end), try(function() return sky["Cloud Coverage"] end)
    if okC and type(got2) == "number" and math.abs(got2 - look.Fog) <= M.EPS then
        log.warn("MAPSETUP look: this machine's weather drove the sky's Fog to %s (want %s); the sky is held at the look's values instead (Fog=%s Cloud Coverage=%s)", fmtv(got), fmtv(look.Fog), fmtv(got2), fmtv(cc))
    else
        fail("LOOK %s local copy: Fog reads %s (want %s) and couldn't be held (%s)", M.GAME.sky[2], fmtv(got), fmtv(look.Fog), okC and fmtv(got2) or firstLine(errC))
    end
end

-- One loop tick: every part under pcall, a fault logged once per part and world.
local PARTS = {
    { "TRAITOR", function() return W.host end, traitorTick },
    { "FUEL", function() return W.host end, fuelTick },
    { "AREANAME", function() return not W.host end, areaNameTick },
    { "LOOK", function() return not W.host end, lookTick },
    { "LIGHTS", function() return not W.host end, lightsTick },
    { "ONEWAY", function() return not W.host end, oneWayTick },
    { "CABIN", function() return true end, cabinTick },
}
function M.tick()
    if not W.started or not W.world then return end
    W.ticks = (W.ticks or 0) + 1
    for _, p in ipairs(PARTS) do
        if p[2]() then
            local okP, err = pcall(p[3])
            if not okP then
                W.tickErr = W.tickErr or {}
                if not W.tickErr[p[1]] then W.tickErr[p[1]] = true fail("%s loop part threw: %s", p[1], firstLine(err)) end
            end
        end
    end
end
-- The loop: registered from core's LoadMap post-hook (the game thread; never from an async callback) while the
-- world holds the Start marker, cancelled otherwise and on unload. world: the LoadMap's world (nil when travel failed:
-- then the per-world state may still be the previous world's, and the loop stops).
local loopHandle
function M.start(world)
    local wp = alive(world) and try(function() return pathOf(world) end) or nil
    if not W.started or not wp or wp ~= W.world then M.stop() return false end
    if loopHandle then return true end
    local okL, h = pcall(LoopInGameThreadWithDelay, M.TICK_MS, function()
        local okT, err = pcall(M.tick)
        if not okT and not W.loopErr then W.loopErr = true log.error("MAPSETUP loop tick failed: %s", firstLine(err)) end
    end)
    if okL and h ~= nil then loopHandle = h return true end
    log.error("MAPSETUP the 1 s loop could not be registered: %s", okL and ("LoopInGameThreadWithDelay returned " .. tostring(h)) or firstLine(h))
    return false
end
function M.stop()
    if loopHandle ~= nil then pcall(CancelDelayedAction, loopHandle) loopHandle = nil end
end
function M.looping() return loopHandle ~= nil end

-- ---------------------------------------------------------------- hooks
-- The Start marker's ReceiveBeginPlay (every machine; only the host spawns).
function M.onStartBeginPlay(marker)
    if not alive(marker) then return end
    local world = marker:GetWorld()
    local wp = pathOf(world)
    if W.world ~= wp then newWorld(wp) end
    if W.started then
        if pathOf(marker) == W.startMarker then return end -- the same marker again (a doubled hook callback)
        return fail("WIRE start marker=%s: a second Start marker in the level (need exactly 1); only %s sets up", fname(marker), W.startName or "?")
    end
    W.started, W.startMarker, W.startName = true, pathOf(marker), fname(marker)
    W.host = M.isHost(world, true) -- fresh: a cache from an earlier world of the same path may be another role's
    log.info("MAPSETUP start marker %s began play in %s; isHost=%s", W.startName, wp, tostring(W.host))
    if not W.host then return end
    local t0 = os.clock()
    local def = runSections(world, "beginplay")
    log.info("MAPSETUP host: BeginPlay part in %.0f ms%s", (os.clock() - t0) * 1000,
        #def > 0 and ("; deferred until the map has loaded (classes not in memory): " .. table.concat(def, ", ")) or "; everything spawned")
end

-- The game state's ReceiveBeginPlay: the ORDER line (did GameStartService_C exist first?).
function M.onGameStateBeginPlay(gs)
    if not alive(gs) then return end
    local wp = worldOf(gs)
    if W.world ~= wp or not W.started or W.orderLogged then return end
    W.orderLogged = true
    local svc = W.service and StaticFindObject(W.service)
    local done = {}
    for k in pairs(W.done) do done[#done + 1] = k end
    table.sort(done)
    log.info("ORDER game state BeginPlay: start marker began first=true GameStartService_C present=%s spawned before it: %s (isHost=%s)",
        tostring(alive(svc)), table.concat(done, ","), tostring(W.host))
    if W.host and not alive(svc) then fail("WIRE GameStartService_C was not there at the game state's BeginPlay; the countdown won't start") end
end

-- Core story 57: the evac pairs to the native part, once per world with the Start marker (every machine). The radio's
-- and the showcase helicopter's classes are loaded first (GetAsset), so the native finds both functions. One OK EVAC
-- armed or FAIL EVAC line per world; a failure leaves the game's own evac: the native is cleared, so no earlier world's
-- pairs stay armed.
function M.evacArm(world)
    if W.evac then return end
    W.evac = true
    local f = native("_MapEvac")
    if not f then return fail("EVAC %s_MapEvac is missing (native part); the evac helicopter flies as the game makes it", NAME) end
    local function failed(fmt, ...)
        M.evacClear()
        return fail("EVAC " .. fmt .. "; the evac helicopter flies as the game makes it", ...)
    end
    for _, k in ipairs({ "radio", "heli" }) do
        local c, why = loadClass(k, true)
        if not c then return failed("%s did not load (%s)", M.GAME[k][2], tostring(why)) end
    end
    local list, n, over, problems = M.evacPairs(world)
    for _, p in ipairs(problems) do fail("EVAC %s", p) end
    local okC, got, why = pcall(f, table.unpack(list, 1, #list))
    if not okC then return failed("%s", firstLine(got)) end
    if got == nil then return failed("%s", tostring(why)) end
    if got ~= n then return failed("the native armed %s of %d pair(s)", tostring(got), n) end
    log.info("OK EVAC armed %s computer(s)%s", tostring(got), over and string.format(" (the first %d; the other Computer markers keep the game's own evac)", M.EVAC_MAX) or "")
end
-- Every other LoadMap: the pairs cleared (stock maps keep the game's own evac). Silent; a failure is one WARN.
function M.evacClear()
    local f = native("_MapEvac")
    if not f then return end
    local okC, err = pcall(f)
    if not okC then log.warn("MAPSETUP EVAC clearing the pairs failed: %s", firstLine(err)) end
end

-- The LoadMap post-hook (world: the loaded UWorld, or nil when travel failed).
function M.onLoadMap(world)
    if not alive(world) then
        log.info("MAPSETUP LoadMap gave no world (the travel failed); nothing to set up")
        publish("none") -- W stays as it is
        return
    end
    M.preload()
    local wp = pathOf(world)
    local host = M.isHost(world, true)
    if W.world ~= wp or not W.started then
        -- The Start marker didn't begin play in this world: a stock map (nothing to do), or the hook missed it.
        local sm = markersOf("Start", wp)
        if #sm == 0 then
            -- Reset here too: InitGameState runs only on the server, so on a client this is what makes the next world
            -- with the Start marker (even the same path again) start fresh.
            newWorld(nil)
            M.evacClear()
            log.debug("MAPSETUP %s has no %s start marker; nothing to set up", wp, NAME)
            return
        end
        newWorld(wp)
        W.started, W.startMarker, W.startName, W.host = true, pathOf(sm[1]), fname(sm[1]), host
        if host then fail("WIRE the start marker's BeginPlay never ran in %s (hook missing?); setting up now, after the game state's BeginPlay", wp) end
    end
    W.host = host
    local okE, errE = pcall(M.evacArm, world) -- optional: a fault here must not stop the host setup below
    if not okE then fail("EVAC arming raised: %s; the evac helicopter flies as the game makes it", firstLine(errE)) end
    if not host then finish() return end
    if next(W.deferred) == nil and W.loadMapDone then return end
    W.loadMapDone = true
    local t0 = os.clock()
    local def = runSections(world, "loadmap")
    log.info("MAPSETUP host: done in %.0f ms (after the map load): %d objects wired, %d position checks, %d failures%s", (os.clock() - t0) * 1000,
        W.objects or 0, W.poss or 0, W.fails or 0, #def > 0 and ("; still deferred: " .. table.concat(def, ", ")) or "")
    finish()
end

-- Hooks on the marker's and the game state's BeginPlay, registered once per function (by address: a class reloaded
-- after a map change has a new function and is hooked again; the per-world state keeps a doubled callback harmless).
local hooked = {}
local function hookOnce(fnPath, cb)
    local fn = StaticFindObject(fnPath)
    if not alive(fn) then return false end
    local key = tostring(try(function() return fn:GetAddress() end))
    if hooked[fnPath] == key then return true end
    local okH, e = pcall(RegisterHook, fnPath, function(ctx)
        local okC, err = pcall(function() cb(ctx:get()) end)
        if not okC then log.error("MAPSETUP %s hook failed: %s", fnPath, firstLine(err)) end
    end)
    if okH then hooked[fnPath] = key log.debug("MAPSETUP hooked %s", fnPath)
    else log.error("MAPSETUP could not hook %s: %s", fnPath, firstLine(e)) end
    return okH
end
function M.onInitGameState()
    newWorld(nil)
    hostCache = {}
    hookOnce(M.START_FN, M.onStartBeginPlay)
    hookOnce(M.GS_FN, M.onGameStateBeginPlay)
end

-- Registers the InitGameState post-hook (once, from core's main.lua). The LoadMap post-hook is core's own.
function M.install()
    RegisterInitGameStatePostHook(function()
        local okI, err = pcall(M.onInitGameState)
        if not okI then log.error("MAPSETUP InitGameState hook failed: %s", firstLine(err)) end
    end)
end

return M
