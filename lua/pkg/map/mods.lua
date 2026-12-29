-- nucleus.map.mods: the installed map mods (map mods v1 story 2, CAP-2). A map mod is a mod whose mod.json has a "map"
-- block (story 1 owns the format; the field names live in M.FIELD below and nowhere else):
--   "map": { "level": "/Game/Mods/<Folder>/<path to the level package>", "name": "<shown in Create World's MAP choice>",
--            "credits": "<credits file name>" (optional here),
--            "region": "<place shown after the name on the touchdown line>" (optional, same rules as name) }
-- Only maps that are installed AND on count: Mods/<Folder>/ has a mod.json with a valid map block, the mod is turned on
-- (a mods.txt line with 1, or enabled.txt, the way UE4SS reads them) and its pak Content/Paks/<Folder>_P.pak is not
-- ".pak.disabled". Everything read from disk is input: sizes are capped, every field is type- and charset-checked, and
-- a mod whose block fails is skipped with one reason, never raised on.
--
--   M.validate(folder, root) -> entry | nil, why     root: a decoded mod.json object; entry { folder, level, name, region|nil,
--                                                    credits, version, id } (plain strings). Never raises.
--   M.judgeNeed(root, core)  -> nil (the map is for this core) | { kind = "old"|"newer", need = "x.y.z"|nil, why }
--   M.scan(fs, paths[, core]) -> { maps = { entry, ... }, skipped = { { folder, why, quiet }, ... }, refused = { ... } }
--                                fs: { listDir(path) -> { dirs, files } | nil, err; readFile(path, maxBytes) -> text | nil,
--                                err; exists(path) -> boolean }; paths: { mods = <ue4ss/Mods>, paks = <Content/Paks> }.
--                                Maps are ordered by folder name; a duplicate shown name (or a stock map's) is skipped.
--                                quiet: an off or paks-less mod (not worth a log line).
-- A map cooked on older marker classes closes the game while its level loads, so every map mod is judged by the minimum
-- its own mod.json asks of core (map service story 29): the dependsOn entry for core's id through
-- semver.check(running version, need, map floor). No entry or an unreadable need is refused (nothing shows the map was
-- built on the current markers), a need below the map floor is "old", one above the running version "newer". A refused
-- map whose pak is present (not .disabled) is never listed; refused = { { folder, name, level, kind, need, on } } (at
-- most MAX_REFUSED), on or off, so its level can be guarded. core = { id, version, mapFloor }; default: version.lua.
--   M.gameFs(modsDir)        -> fs, paths | nil, why  the adapter over IterateGameDirectories and io (game thread)
local BASE = (...):gsub("%.map%.mods$", "")
local J = require(BASE .. ".json")
local SV = require(BASE .. ".semver")
local M = {}

M.MAX_JSON = 65536
M.MAX_MAPS = 16
M.MAX_REFUSED = 64      -- the native guard's cap
M.MAX_DEPS = 64         -- dependsOn entries looked at
M.NAMESPACE = "nuclearnightmare-community"
M.MAX_ENTRIES = 4096
M.MAX_MODS_TXT = 262144
M.MAX_NAME = 64         -- characters (the shown name)
M.MAX_LEVEL = 200       -- bytes
M.MAX_FILE = 64         -- bytes (the credits file name)
M.NAME_RX = "^[A-Za-z0-9_-]+$"
-- The one table of the map block's field names (story 1 may rename them here).
M.FIELD = { block = "map", level = "level", name = "name", credits = "credits", region = "region" }
-- The game's own MAP choices (CreateServer_C's MultipleSelectBox_12, V8.3): a map mod can't take one of these names.
M.STOCK = { "Tower Island", "Low Island", "The Forest", "The Crevasse" }

local function shown(v) return (tostring(v):sub(1, 64):gsub("[^\32-\126]", "?")) end

-- A mod folder name: 1-64 of A-Z a-z 0-9 _ -.
function M.validFolder(n) return type(n) == "string" and #n >= 1 and #n <= 64 and n:match(M.NAME_RX) ~= nil end

-- The shown name: 1-64 UTF-8 characters, no control characters, no leading or trailing space, and none of < > " \ |
-- (it becomes a picker entry and a log text). Returns it, or nil and why.
function M.validName(v)
    if type(v) ~= "string" then return nil, "not a string" end
    local n = utf8.len(v)
    if not n then return nil, "not UTF-8" end
    if n < 1 or n > M.MAX_NAME then return nil, "not 1-" .. M.MAX_NAME .. " characters" end
    if v:find("[%z\1-\31\127]") or v:find("\194[\128-\159]") then return nil, "has a control character" end
    -- invisible and look-alike-spacing characters (no-break space, zero-width and direction marks, line/paragraph separators,
    -- word joiners, the byte order mark) could make two names read alike in the picker
    if v:find("\194\160") or v:find("\226\128[\139-\143\168-\174]") or v:find("\226\129[\160-\164]") or v:find("\239\187\191") then return nil, "has an invisible character" end
    if v:find("^%s") or v:find("%s$") then return nil, "has a leading or trailing space" end
    if v:find("[<>\"\\|]") then return nil, "has a character none of < > \" \\ | may be" end
    return v
end

-- The level: a package path "/Game/Mods/<folder>/<segments>" of at most 200 bytes. Segments are 1+ of A-Z a-z 0-9 _ -
-- separated by single "/" (no ".", "..", "//", ":", "?" or space), so it can't name another mod's folder, a game asset,
-- or carry travel options. Returns it, or nil and why.
function M.validLevel(v, folder)
    if type(v) ~= "string" then return nil, "not a string" end
    if #v > M.MAX_LEVEL then return nil, "over " .. M.MAX_LEVEL .. " bytes" end
    local prefix = "/Game/Mods/" .. tostring(folder) .. "/"
    if v:sub(1, #prefix) ~= prefix then return nil, "not under " .. prefix end
    local rest = v:sub(#prefix + 1)
    if rest == "" then return nil, "no level after " .. prefix end
    for seg in (rest .. "/"):gmatch("([^/]*)/") do
        if seg == "" or not seg:match(M.NAME_RX) then return nil, "has a segment that isn't 1+ of A-Z a-z 0-9 _ -" end
    end
    return v
end

-- A file name: 1-64 of A-Z a-z 0-9 _ - ., not starting with a dot, no "..".
function M.validFile(v)
    if type(v) ~= "string" then return nil, "not a string" end
    if #v < 1 or #v > M.MAX_FILE then return nil, "not 1-" .. M.MAX_FILE .. " bytes" end
    if not v:match("^[A-Za-z0-9_%-][A-Za-z0-9_.%-]*$") or v:find("..", 1, true) then return nil, "not a plain file name" end
    return v
end

local function lowerKey(name) return (tostring(name):lower()) end
local STOCKKEY = {}
for _, n in ipairs(M.STOCK) do STOCKKEY[lowerKey(n)] = true end
function M.isStockName(n) return type(n) == "string" and STOCKKEY[lowerKey(n)] == true end

function M.validate(folder, root)
    if not M.validFolder(folder) then return nil, "folder name is not 1-64 of A-Z a-z 0-9 _ -" end
    if type(root) ~= "table" then return nil, "mod.json is not an object" end
    local F = M.FIELD
    local block = root[F.block]
    if type(block) ~= "table" or J.isArray(block) or block == J.null then return nil, "map is not an object" end
    local level, why = M.validLevel(block[F.level], folder)
    if not level then return nil, "map.level: " .. why end
    local name, whyN = M.validName(block[F.name])
    if not name then return nil, "map.name: " .. whyN end
    local region
    if block[F.region] ~= nil then -- optional: the place the touchdown line names after the name (same rules as the name)
        local r, whyR = M.validName(block[F.region])
        if not r then return nil, "map.region: " .. whyR end
        region = r
    end
    local credits
    if block[F.credits] ~= nil then
        local c, whyC = M.validFile(block[F.credits])
        if not c then return nil, "map.credits: " .. whyC end
        credits = c
    end
    local version = type(root.version) == "string" and #root.version <= 64 and root.version:match("^[%w%.%-+]+$") and root.version or nil
    local id = type(root.id) == "string" and #root.id <= 200 and root.id:match("^[%w%.%-]+$") and root.id or nil
    return { folder = folder, level = level, name = name, region = region, credits = credits, version = version, id = id }
end

-- mods.txt, the way UE4SS reads it: a line with ';' anywhere is skipped, so is a line of 4 characters or fewer; spaces
-- are removed and the line split at ':'; on when the value starts with '1'. Returns the set of names with an "on" line.
function M.parseModsTxt(text)
    local on = {}
    if type(text) ~= "string" then return on end
    if text:sub(1, 3) == "\239\187\191" then text = text:sub(4) end
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        line = line:gsub("\r$", "")
        if not line:find(";", 1, true) and #line > 4 then
            line = line:gsub(" ", "")
            local name = line:match("^([^:]*)")
            local value = line:match(":([^:]*)$")
            if name and value and value:sub(1, 1) == "1" then on[name] = true end
        end
    end
    return on
end

-- The core this scan judges maps for, from version.lua (generated from mod.json); nil when it can't be read.
function M.core()
    local ok, v = pcall(require, BASE .. ".version")
    if not ok or type(v) ~= "table" or type(v.name) ~= "string" then return nil end
    return { id = M.NAMESPACE .. "." .. v.name:lower(), version = v.version, mapFloor = v.mapFloor }
end

local function old(why) return { kind = "old", why = why } end

-- Whether the map mod's mod.json says it was built for this core. Never raises; root and core are input.
function M.judgeNeed(root, core)
    if type(core) ~= "table" or type(core.id) ~= "string" then return nil end
    local deps = type(root) == "table" and root.dependsOn or nil
    local found = 0
    local worst
    if type(deps) == "table" then
        for i = 1, M.MAX_DEPS do
            local d = deps[i]
            if d == nil then break end
            if type(d) == "table" and type(d.id) == "string" and #d.id <= 200 and d.id:lower() == core.id then
                found = found + 1
                local okC, kind = SV.check(core.version, d.version, core.mapFloor)
                if not okC then
                    local n = SV.parseNeed(d.version)
                    local need = n and string.format("%d.%d.%d", n.major, n.minor, n.patch) or nil
                    if kind == "core-too-old" then worst = { kind = "newer", need = need, why = "it needs " .. core.id .. " " .. tostring(need) .. " or newer" }
                    elseif kind == "mod-too-old" then worst = worst or { kind = "old", need = need, why = "built for " .. core.id .. " " .. tostring(need) .. ", older than " .. tostring(core.mapFloor) }
                    else worst = worst or old("its " .. core.id .. " need can't be read") end
                end
            end
        end
    end
    if found == 0 then return old("its mod.json has no dependsOn entry for " .. core.id) end
    return worst
end

-- The levels the native guard stops: every refused map's, turned on or off (a host's map is reached either way).
function M.guardLevels(refused)
    local levels = {}
    for _, e in ipairs(refused) do levels[#levels + 1] = e.level end
    return levels
end

local function join(a, b) return a .. "\\" .. b end

-- Whether Content/Paks has <folder>_P.pak: true (on), false (only ".pak.disabled"), nil (neither).
local function pakState(files, folder)
    local want, state = (folder .. "_p"):lower(), nil
    for _, f in ipairs(files) do
        if type(f) == "string" then
            local l = f:lower()
            if l == want .. ".pak" then return true end
            if l == want .. ".pak.disabled" then state = false end
        end
    end
    return state
end

function M.scan(fs, paths, core)
    local out = { maps = {}, skipped = {}, refused = {} }
    local function skip(folder, why, quiet) out.skipped[#out.skipped + 1] = { folder = shown(folder), why = why, quiet = quiet or false } end
    if type(fs) ~= "table" or type(paths) ~= "table" or type(paths.mods) ~= "string" then return out end
    if core == nil then core = M.core() end
    local onLines = {}
    local mt = join(paths.mods, "mods.txt")
    if fs.exists(mt) then
        local text = fs.readFile(mt, M.MAX_MODS_TXT)
        if text then onLines = M.parseModsTxt(text) end
    end
    local l = fs.listDir(paths.mods)
    local dirs = type(l) == "table" and type(l.dirs) == "table" and l.dirs or {}
    local names = {}
    for i, d in ipairs(dirs) do
        if i > M.MAX_ENTRIES then break end
        if type(d) == "string" then names[#names + 1] = d end
    end
    table.sort(names)
    local pakFiles
    local seen = {}
    for _, folder in ipairs(names) do
        if M.validFolder(folder) then
            local jp = join(join(paths.mods, folder), "mod.json")
            if fs.exists(jp) then
                local text = fs.readFile(jp, M.MAX_JSON)
                local root
                if type(text) == "string" and #text <= M.MAX_JSON then root = J.decode(text, { maxBytes = M.MAX_JSON }) end
                -- no readable mod.json object, or no map block: an ordinary mod (not ours to judge)
                if type(root) == "table" and root[M.FIELD.block] ~= nil then
                    local entry, why = M.validate(folder, root)
                    if not entry then skip(folder, why)
                    else
                        local on = fs.exists(join(join(paths.mods, folder), "enabled.txt")) or onLines[folder] == true
                        if pakFiles == nil then
                            local pl = type(paths.paks) == "string" and fs.listDir(paths.paks) or nil
                            pakFiles = type(pl) == "table" and type(pl.files) == "table" and pl.files or {}
                        end
                        local ps = pakState(pakFiles, folder)
                        local bad = ps == true and M.judgeNeed(root, core) or nil
                        if bad then
                            if #out.refused < M.MAX_REFUSED then
                                out.refused[#out.refused + 1] = { folder = folder, name = entry.name, level = entry.level, kind = bad.kind, need = bad.need, on = on }
                            end
                            skip(folder, "not offered: " .. bad.why, not on)
                        elseif not on then skip(folder, "turned off", true)
                        elseif ps ~= true then skip(folder, ps == false and "its pak is disabled" or "no " .. folder .. "_P.pak in Content/Paks", true)
                        else
                            local key = lowerKey(entry.name)
                            if M.isStockName(entry.name) then skip(folder, "map.name is a stock map's name")
                            elseif seen[key] then skip(folder, "map.name is already taken by " .. seen[key])
                            elseif #out.maps >= M.MAX_MAPS then skip(folder, "more than " .. M.MAX_MAPS .. " map mods")
                            else seen[key] = folder; out.maps[#out.maps + 1] = entry end
                        end
                    end
                end
            end
        end
    end
    return out
end

-- ---------------------------------------------------------------- the adapter (game thread)
local function norm(p) return (p:gsub("/", "\\"):gsub("\\+$", ""):lower()) end

function M.gameFs(modsDir)
    local okD, dirs = pcall(IterateGameDirectories)
    if not okD or type(dirs) ~= "table" then return nil, "IterateGameDirectories failed: " .. shown(dirs) end
    local game = dirs.Game
    if type(game) ~= "table" then return nil, "IterateGameDirectories has no Game folder" end
    local function abs(node) local ok, p = pcall(function() return node.__absolute_path end) return ok and type(p) == "string" and p or nil end
    local gameAbs = abs(game)
    if not gameAbs then return nil, "the Game folder has no path" end
    local function child(node, name)
        local c = node[name]
        if type(c) == "table" then return c end
        local ln = name:lower()
        for k, v in pairs(node) do
            if type(k) == "string" and type(v) == "table" and k:lower() == ln then return v end
        end
        return nil
    end
    local function nodeOf(path)
        local p, g = norm(path), norm(gameAbs)
        if p == g then return game end
        if p:sub(1, #g + 1) ~= g .. "\\" then return nil end
        local node = game
        for part in p:sub(#g + 2):gmatch("[^\\]+") do
            node = child(node, part)
            if not node then return nil end
        end
        return node
    end
    local modsNode = type(modsDir) == "string" and nodeOf(modsDir) or nil
    if not modsNode then
        modsNode = game
        for _, part in ipairs({ "Binaries", "Win64", "ue4ss", "Mods" }) do modsNode = modsNode and child(modsNode, part) or nil end
    end
    if not modsNode then return nil, "no ue4ss/Mods folder" end
    local paksNode = type(game.Content) == "table" and child(game.Content, "Paks") or nil
    local paths = { mods = abs(modsNode), paks = paksNode and abs(paksNode) or nil }
    if not paths.mods then return nil, "the Mods folder has no path" end
    local fs = {}
    function fs.listDir(path)
        local node = nodeOf(path)
        if not node then return nil, "not found under the game folder" end
        local ok, res = pcall(function()
            local r = { dirs = {}, files = {} }
            for k, v in pairs(node) do
                if type(k) == "string" and type(v) == "table" and k:sub(1, 2) ~= "__" then
                    r.dirs[#r.dirs + 1] = k
                    if #r.dirs > M.MAX_ENTRIES then break end
                end
            end
            local files = node.__files
            if type(files) == "table" then
                for _, f in pairs(files) do
                    local n = type(f) == "table" and f.__name or nil
                    if type(n) == "string" then r.files[#r.files + 1] = n end
                    if #r.files > M.MAX_ENTRIES then break end
                end
            end
            return r
        end)
        if ok then return res end
        return nil, shown(res)
    end
    function fs.readFile(path, maxBytes)
        local f, err = io.open(path, "rb")
        if not f then return nil, err end
        local ok, res, why = pcall(function()
            local size = f:seek("end")
            if not size then return nil, "size unknown" end
            if size > maxBytes then return nil, string.format("%d bytes, at most %d", size, maxBytes) end
            f:seek("set", 0)
            return f:read(size) or ""
        end)
        f:close()
        if not ok then return nil, shown(res) end
        return res, why
    end
    function fs.exists(path)
        local f = io.open(path, "rb")
        if f then f:close() return true end
        return false
    end
    return fs, paths
end

return M
