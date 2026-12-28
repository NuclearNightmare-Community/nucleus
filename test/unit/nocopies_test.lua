-- Core v0 story 80: the shared helpers (lua/pkg/util.lua, lua/pkg/native.lua) have no copies. Fails when a converted file
-- defines one of the helper names as a local function (or a local assigned a function literal), so a copy can't come back.
-- Converted: lua/main.lua and lua/pkg/{net,input,settings,unverified,map,apply,pause,fs,catalog,restart,fn,debugstats,world,ref}.
-- Not covered on purpose: lua/pkg/ui/ (the review's story 8) and lua/pkg/client.lua (the copy each dependent loads on its own).
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/nocopies_test.lua
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."

local NAMES = { "firstLine", "quote", "alive", "offGameThread", "try", "tryOnce", "count", "reason", "call", "worldPackage" }

local FILES = {
    "lua/main.lua", "lua/pkg/apply.lua", "lua/pkg/pause.lua", "lua/pkg/fs.lua", "lua/pkg/catalog.lua", "lua/pkg/restart.lua",
    "lua/pkg/fn.lua", "lua/pkg/debugstats.lua", "lua/pkg/input.lua", "lua/pkg/world.lua", "lua/pkg/ref.lua",
    "lua/pkg/net/client.lua", "lua/pkg/net/host.lua", "lua/pkg/net/hostmods.lua", "lua/pkg/net/players.lua",
    "lua/pkg/net/presence.lua", "lua/pkg/net/state.lua",
    "lua/pkg/input/screen.lua", "lua/pkg/input/service.lua",
    "lua/pkg/settings/client.lua", "lua/pkg/settings/schema.lua", "lua/pkg/settings/store.lua",
    "lua/pkg/unverified.lua", "lua/pkg/unverified/game.lua", "lua/pkg/unverified/service.lua",
    "lua/pkg/map/choice.lua", "lua/pkg/map/join.lua", "lua/pkg/map/journalmap.lua", "lua/pkg/map/setup.lua",
    "lua/pkg/map/title.lua", "lua/pkg/map/mods.lua",
}

local pass, fail = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else fail = fail + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end

for _, rel in ipairs(FILES) do
    local f = io.open(ROOT .. "/" .. rel, "r")
    if not f then
        -- a listed file that no longer exists is a stale list, not a pass
        local alt = io.open(ROOT .. "/" .. rel:gsub("/", "\\"), "r")
        if alt then alt:close() else ok(false, rel .. ": listed but missing") end
    else
        local n = 0
        for line in f:lines() do
            n = n + 1
            for _, name in ipairs(NAMES) do
                local defn = line:match("^%s*local%s+function%s+" .. name .. "%s*%(")
                    or line:match("^%s*local%s+" .. name .. "%s*=%s*function%s*%(")
                if defn then ok(false, rel .. ":" .. n .. ": a local " .. name .. " function (use util.lua / native.lua)", line) end
            end
        end
        f:close()
        pass = pass + 1
    end
end

-- The shared modules exist and export every name the converted files take from them.
package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.34.0", floor = "0.1.0" } end
local searcher = function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local fh = io.open(path, "r")
    if not fh then return "\n\tno file " .. path end
    fh:close()
    return assert(loadfile(path)), path
end
table.insert(package.searchers, 2, searcher)
local U, N = require("nucleus.util"), require("nucleus.native")
for _, k in ipairs({ "firstLine", "quote", "worldPackage", "alive", "offGameThread", "try", "tryOnce", "loop", "stopLoop" }) do
    ok(type(U[k]) == "function", "util." .. k)
end
for _, k in ipairs({ "call", "count", "reason", "offGameThread" }) do ok(type(N[k]) == "function", "native." .. k) end

-- Only util.lua and native.lua know the native's refusal text (native/src/core_shared.cpp: "called off the game thread").
local function slurp(rel)
    local fh = io.open(ROOT .. "/" .. rel, "r")
    if not fh then return "" end
    local s = fh:read("a")
    fh:close()
    return s
end
-- The liveness UFunction is called only from util.lua: a second caller is a second alive.
for _, rel in ipairs(FILES) do
    ok(not slurp(rel):find("KismetSystemLibrary:IsValid\"", 1, true), rel .. " calls KismetSystemLibrary:IsValid itself (use util.alive)")
end
for _, rel in ipairs(FILES) do
    ok(not slurp(rel):find("off the game thread\", 1, true)", 1, true), rel .. " probes the refusal text itself")
end

print(("nocopies_test: %d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
