-- Game update V8.3.3 story 44: what game is running, for the unverified-version policy.
-- build: Steam's appmanifest_2909110.acf, seven folders above ue4ss/Mods (Mods, ue4ss, Win64, Binaries, <Game>, install,
--        common, steamapps), read only. A dev copy has none: the build is unknown there.
-- version: the title menu's footer text ("NUCLEAR NIGHTMARE EA V8.3.3": its last token that starts with V and a digit),
--        a widget-tree child found by name in a bounded walk (the way Mod Manager reads it). Only while the menu is up.
-- get() -> { version, build } (either nil while unknown). The build is read once; the version is looked up on every call
-- until it is found, then kept (a running game doesn't change its version).
local M = {}
M.APPMANIFEST = "appmanifest_2909110.acf"
M.MAX_MANIFEST = 65536
M.FOOTER = "NN_MainFooter"
M.MAX_WALK = 400

local function parentOf(p) return type(p) == "string" and p:match("^(.*)[/\\][^/\\]+$") or nil end

function M.steamapps(modsDir)
    local p = modsDir
    for _ = 1, 7 do p = parentOf(p); if not p then return nil end end
    return p
end

function M.buildOf(text)
    if type(text) ~= "string" then return nil end
    local b = text:match('"buildid"%s+"(%d+)"')
    if b and #b <= 20 then return b end
    return nil
end

-- "NUCLEAR NIGHTMARE EA V8.3.3" -> "V8.3.3" (characters outside letters, digits and . - _ dropped; at most 32).
function M.versionOf(text)
    if type(text) ~= "string" or #text > 256 then return nil end
    local v
    for tok in text:gmatch("%S+") do if tok:match("^V%d") then v = tok end end
    if not v then return nil end
    v = v:gsub("[^%w%.%-_]", ""):sub(1, 32)
    return v ~= "" and v or nil
end

-- new{ modsDir, readFile = fn(path, cap) -> text | nil, footer = fn() -> text | nil } -> object with get()
function M.new(env)
    local obj, buildRead, build, version = {}, false, nil, nil
    function obj.get()
        if not buildRead then
            buildRead = true
            local sa = M.steamapps(env.modsDir)
            if sa then
                local ok, text = pcall(env.readFile, sa .. "\\" .. M.APPMANIFEST, M.MAX_MANIFEST)
                if ok then build = M.buildOf(text) end
            end
        end
        if not version and env.footer then
            local ok, text = pcall(env.footer)
            if ok then version = M.versionOf(text) end
        end
        return { version = version, build = build }
    end
    return obj
end

-- The title menu's footer text through UE4SS (game thread), nil when the menu is not up. Never raises.
function M.liveFooter()
    local okAll, text = pcall(function()
        local function alive(o)
            local cdo = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
            local fn = StaticFindObject("/Script/Engine.KismetSystemLibrary:IsValid")
            if cdo == nil or fn == nil then return false end
            return fn(cdo, o) == true -- the UFunction (AGENTS.md): UE4SS's own IsValid only checks the address
        end
        local function find(w, depth, seen)
            local okV, valid = pcall(function() return w ~= nil and w:IsValid() end)
            if not (okV and valid) then return nil end
            seen.n = seen.n + 1
            if seen.n > M.MAX_WALK then return nil end
            local okN, nm = pcall(function() return w:GetFName():ToString() end)
            if okN and nm == M.FOOTER then return w end
            if depth <= 0 then return nil end
            local okC, n = pcall(function() return w:GetChildrenCount() end)
            if not okC or type(n) ~= "number" then return nil end
            for i = 0, math.min(n, 64) - 1 do
                local okA, c = pcall(function() return w:GetChildAt(i) end)
                local f = okA and find(c, depth - 1, seen) or nil
                if f then return f end
            end
            return nil
        end
        for _, m in ipairs(FindAllOf("MainMenu_C") or {}) do
            if alive(m) and m:IsInViewport() then
                local t = find(m.WidgetTree.RootWidget, 4, { n = 0 })
                if t then return t:GetText():ToString() end
            end
        end
        return nil
    end)
    return okAll and text or nil
end

return M
