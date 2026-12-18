-- core.pause (Mod Manager v2 story 11; README "Pausing mods"): DISABLE MODS and ENABLE MODS, and (core story 68) switch(name, on):
-- one mod with paks turned off or on at the next start, apart from the global pause. A pause is one change
-- staged for core's apply helper (core.apply), applied after the game exits however it exits: every named mod's
-- mods.txt lines go to 0, its Mods/<Name>/enabled.txt and its paks get their ".disabled" names, and the pause record
-- <Core>Data/paused.txt is written in the same step. ENABLE stages the exact inverse, built from that record. Over core's
-- natives <Core>_PauseStage, <Core>_PauseEnable and <Core>_PauseStatus (native/src/pause.cpp); the native derives every
-- path from the install layout and what is on disk, never from what is passed here. Neither starts the helper: call
-- core.apply.start() after a stage. Runs in any Lua state (a dependent's core.pause, or require("<core>.pause")
-- directly); holds nothing. Never raises.
--
--   stage(names) -> { mods = n }, or nil, reason
--       names: an array of 1 to 256 mod folder names ([A-Za-z][A-Za-z0-9_-]{0,63}, none twice). Never a stock UE4SS mod,
--       core or the Mod Manager (the native refuses them: "error: ..."). A name with nothing on is left out; mods is how
--       many the pause turns off. reason: "bad names: <why>" (checked here; nothing is passed on), "changes staged"
--       (another change waits for the restart), "switch staged", "applying", "interrupted", "already paused",
--       "nothing to pause", "file conflict" (a file and its .disabled name both exist), "too many", "data folder
--       unknown", "native part missing", "error: <message>", "bad answer".
--   enable() -> { mods = n, missing = n }, or nil, reason
--       missing: recorded files (or mod folders) that are gone; the rest is restored. reason: "not paused", "record
--       unreadable", and the staged/applying/interrupted refusals above, "native part missing", "error: <message>",
--       "bad answer".
--   switch(name, on) -> { ops = n }, or nil, reason
--       name: one mod folder name (as stage); on: true turns the mod on, false off, at the next start (a staged change like
--       stage's: the .disabled names, the mods.txt line, applied after the game exits; start core.apply afterwards). The
--       global pause's record is never touched, and a mod it lists is refused ("error: ..."). reason: "bad name: <why>"
--       and "bad on: a boolean is needed" (checked here; nothing is passed on), "changes staged", "switch staged",
--       "applying", "interrupted", "nothing to switch", "file conflict", "data folder unknown", "native part missing",
--       "error: <message>", "bad answer".
--   status() -> { paused = bool, count = n, mods = { <name>, ... }, staged = "none" | "pause" | "enable" | "mod" | "other" },
--       or nil, reason ("native part missing", "error: <message>", "bad answer"). paused: the record exists (the mods
--       it lists are off); staged: the change waiting for the restart ("other": an install, update or uninstall).
local V = require((...):gsub("%.pause$", "") .. ".version")

---@class Nucleus.Pause
local M = {}
local KEY_STAGE, KEY_ENABLE, KEY_STATUS = V.name .. "_PauseStage", V.name .. "_PauseEnable", V.name .. "_PauseStatus"
local KEY_SWITCH = V.name .. "_PauseSwitch"

local MAX_NAMES = 256
local STAGED = { none = true, pause = true, enable = true, mod = true, other = true }

-- The native is looked up on every call (never cached): a hot reload registers a new one.
local function call(key, ...)
    local fn = _G[key]
    if type(fn) ~= "function" then return false, "native part missing" end
    local res = table.pack(pcall(fn, ...))
    if not res[1] then return false, "error: " .. (tostring(res[2]):match("^[^\n]*") or "?") end
    return true, table.unpack(res, 2, res.n)
end

local function count(s)
    if type(s) ~= "string" or not s:match("^%d+$") or #s > 9 then return nil end
    return math.tointeger(tonumber(s))
end
local function isName(s)
    return type(s) == "string" and #s <= 64 and s:match("^[A-Za-z][A-Za-z0-9_-]*$") ~= nil
end
local function reason(r, why)
    if r == nil and type(why) == "string" and #why <= 1024 then return why end
    return "bad answer"
end

-- names: a plain array of 1 to 256 names. Its keys are counted with pairs (stopping past the cap), so a huge or
-- sparse table costs at most 257 steps.
local function checkNames(names)
    if type(names) ~= "table" then return nil, "bad names: a table of mod names is needed, got " .. type(names) end
    local n = 0
    for _ in pairs(names) do
        n = n + 1
        if n > MAX_NAMES then return nil, "bad names: more than " .. MAX_NAMES end
    end
    if n == 0 then return nil, "bad names: none given" end
    local list, seen = {}, {}
    for i = 1, n do
        local s = rawget(names, i)
        if s == nil then return nil, "bad names: not an array" end
        if not isName(s) then return nil, "bad names: entry " .. i .. " is not a mod folder name" end
        local low = s:lower()
        if seen[low] then return nil, "bad names: " .. s .. " is listed twice" end
        seen[low] = true
        list[i] = s
    end
    return list
end

---@class Nucleus.PauseStaged
---@field mods integer how many mods the pause turns off

---Stages DISABLE MODS for the named mods, applied after the game exits (start core.apply afterwards). Never raises.
---@param names string[] 1 to 256 mod folder names ([A-Za-z][A-Za-z0-9_-]{0,63}, none twice; never core or the Mod Manager)
---@return Nucleus.PauseStaged|nil staged how many mods it pauses, or nil with a reason
---@return string? reason when nil: "bad names: <why>", "changes staged", "already paused", "nothing to pause", "file conflict", "too many", "native part missing", "error: <message>", "bad answer", ...
---@since 0.34.0
function M.stage(names)
    local list, why = checkNames(names)
    if not list then return nil, why end
    local ok, r, w = call(KEY_STAGE, table.unpack(list, 1, #list))
    if not ok then return nil, r end
    local n = count(r)
    if n then return { mods = n } end
    return nil, reason(r, w)
end

---@class Nucleus.PauseSwitched
---@field ops integer how many operations the switch holds (renames and the mods.txt line)

---Stages one mod's switch (core story 68): turns the mod with that folder name off or on at the next start, apart from the
---global pause, applied after the game exits (start core.apply afterwards). Never raises.
---@param name string one mod folder name ([A-Za-z][A-Za-z0-9_-]{0,63}; never core, the Mod Manager or a stock UE4SS mod)
---@param on boolean true turns the mod on, false off
---@return Nucleus.PauseSwitched|nil staged the operation count, or nil with a reason
---@return string? reason when nil: "bad name: <why>", "bad on: a boolean is needed", "changes staged", "switch staged", "nothing to switch", "file conflict", "native part missing", "error: <message>", "bad answer", ...
---@since 0.57.0
function M.switch(name, on)
    if not isName(name) then return nil, "bad name: " .. (type(name) == "string" and "not a mod folder name" or ("a string is needed, got " .. type(name))) end
    if type(on) ~= "boolean" then return nil, "bad on: a boolean is needed" end
    local ok, r, w = call(KEY_SWITCH, name, on)
    if not ok then return nil, r end
    local n = count(r)
    if n then return { ops = n } end
    return nil, reason(r, w)
end

---@class Nucleus.PauseEnabled
---@field mods integer how many mods ENABLE MODS turns back on
---@field missing integer recorded files or mod folders that are gone

---Stages ENABLE MODS, the exact inverse of the recorded pause, applied after the game exits. Never raises.
---@return Nucleus.PauseEnabled|nil enabled the counts, or nil with a reason
---@return string? reason when nil: "not paused", "record unreadable", "changes staged", "native part missing", "error: <message>", "bad answer", ...
---@since 0.34.0
function M.enable()
    local ok, r, w = call(KEY_ENABLE)
    if not ok then return nil, r end
    local n, m = count(r), count(w)
    if n and m then return { mods = n, missing = m } end
    return nil, reason(r, w)
end

---@class Nucleus.PauseStatus
---@field paused boolean the pause record exists (the mods it lists are off)
---@field count integer how many mods it lists
---@field mods string[] their folder names
---@field staged "none"|"pause"|"enable"|"mod"|"other" the change waiting for the restart ("other": an install, update or uninstall)

---Reads the pause state. Never raises.
---@return Nucleus.PauseStatus|nil status the state, or nil with a reason
---@return string? reason when nil: "native part missing", "error: <message>" or "bad answer"
---@since 0.34.0
function M.status()
    local ok, paused, n, mods, staged = call(KEY_STATUS)
    if not ok then return nil, paused end
    local c = count(n)
    if (paused ~= "true" and paused ~= "false") or not c or type(mods) ~= "string" or #mods > 65536 or not STAGED[staged] then return nil, "bad answer" end
    local list = {}
    for name in mods:gmatch("[^,]+") do
        if not isName(name) then return nil, "bad answer" end
        list[#list + 1] = name
    end
    if #list ~= c then return nil, "bad answer" end
    return { paused = paused == "true", count = c, mods = list, staged = staged }
end

return M
