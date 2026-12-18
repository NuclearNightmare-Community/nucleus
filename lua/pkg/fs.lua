-- core.fs (core story 67; README "Reading the game's Saved folder"): a read-only look at the game's Saved logs and crashes
-- folders, and the paths of Saved and the Desktop, over core's natives <Core>_ListDir and <Core>_Path
-- (native/src/listdir.cpp). Lua never gives a path: a kind names the folder, and the native derives Saved the way the engine
-- does (-userdir=<dir>\Saved, else %LOCALAPPDATA%\NuclearNightmare\Saved). Nothing is written, deleted or read from a file,
-- and no link is followed. Desktop is a path kind only: it is never listed. Runs in any Lua state (a dependent's core.fs, or
-- require("nucleus.fs") directly); holds nothing. Never raises.
--
--   list(kind [, sub]) -> { { name, isDir, size, mtime }, ... }, or nil, reason
--       kind: "saved-logs" (Saved/Logs) or "saved-crashes" (Saved/Crashes). At most 64 entries, newest write first; a link
--       is left out; a missing folder is an empty list. sub: one name from a listing of the same kind (a folder in it; one
--       level into a crash folder). mtime: Unix seconds. reason: "bad kind: <why>" and "bad sub: <why>" (checked here;
--       nothing is passed on), "saved folder unknown", "sub not in listing", "sub is not a folder", "folder is a link",
--       "cannot read folder", "native part missing", "error: <message>", "bad answer".
--   path(kind) -> an absolute path (UTF-8, backslashes), or nil, reason
--       kind: "saved", "saved-logs", "saved-crashes" or "desktop" (the shell's real Desktop, OneDrive-redirected included).
--       The path of a folder that doesn't exist yet is still answered, except Saved itself ("saved folder unknown").
--       reason: "bad kind: <why>", "saved folder unknown", "desktop unknown", "native part missing", "error: <message>",
--       "bad answer".
local V = require((...):gsub("%.fs$", "") .. ".version")

---@class Nucleus.Fs
local M = {}
local KEY_LIST, KEY_PATH = V.name .. "_ListDir", V.name .. "_Path"

local MAX_ENTRIES = 64
local MAX_SUB = 128
local MAX_ANSWER = 65536
local LIST_KINDS = { ["saved-logs"] = true, ["saved-crashes"] = true }
local PATH_KINDS = { saved = true, ["saved-logs"] = true, ["saved-crashes"] = true, desktop = true }

-- The native is looked up on every call (never cached): a hot reload registers a new one.
local function call(key, ...)
    local fn = _G[key]
    if type(fn) ~= "function" then return false, "native part missing" end
    local res = table.pack(pcall(fn, ...))
    if not res[1] then return false, "error: " .. (tostring(res[2]):match("^[^\n]*") or "?") end
    return true, table.unpack(res, 2, res.n)
end

local function reason(r, why)
    if r == nil and type(why) == "string" and #why <= 1024 then return why end
    return "bad answer"
end

local function isSub(s)
    if type(s) ~= "string" or #s < 1 or #s > MAX_SUB then return false end
    if s:find("[^A-Za-z0-9 ._-]") then return false end
    if s == "." or s == ".." then return false end
    return s:sub(-1) ~= "." and s:sub(-1) ~= " "
end

local function kindWhy(kind)
    if type(kind) ~= "string" then return "a string is needed, got " .. type(kind) end
    return "not a kind: " .. (#kind <= 32 and kind:gsub("[^%g ]", "?") or "<too long>")
end

---@class Nucleus.FsEntry
---@field name string the entry's name (UTF-8)
---@field isDir boolean a folder
---@field size integer bytes (0 for a folder)
---@field mtime integer last write, Unix seconds

---Lists the game's Saved logs or crashes folder (core story 67): at most 64 entries, newest first. Read-only; never raises.
---@param kind "saved-logs"|"saved-crashes" which folder
---@param sub? string one name from a listing of the same kind (a folder: one level into a crash folder)
---@return Nucleus.FsEntry[]|nil entries the entries, or nil with a reason
---@return string? reason when nil: "bad kind: <why>", "bad sub: <why>", "saved folder unknown", "sub not in listing", "sub is not a folder", "folder is a link", "cannot read folder", "native part missing", "error: <message>", "bad answer"
---@since 0.57.0
function M.list(kind, sub)
    if not (type(kind) == "string" and LIST_KINDS[kind]) then return nil, "bad kind: " .. kindWhy(kind) end
    if sub ~= nil and not isSub(sub) then return nil, "bad sub: " .. (type(sub) == "string" and "not a name from a listing" or ("a string is needed, got " .. type(sub))) end
    local ok, r, w
    if sub == nil then ok, r, w = call(KEY_LIST, kind) else ok, r, w = call(KEY_LIST, kind, sub) end
    if not ok then return nil, r end
    if type(r) ~= "string" or #r > MAX_ANSWER then return nil, reason(r, w) end
    local list = {}
    for line in r:gmatch("[^\n]+") do
        local name, kindText, size, mtime = line:match("^([^\t]+)\t(%a+)\t(%d+)\t(%d+)$")
        if not name or (kindText ~= "dir" and kindText ~= "file") or #size > 15 or #mtime > 15 or #list >= MAX_ENTRIES then return nil, "bad answer" end
        list[#list + 1] = { name = name, isDir = kindText == "dir", size = math.tointeger(tonumber(size)), mtime = math.tointeger(tonumber(mtime)) }
    end
    return list
end

---Gives the absolute path of the game's Saved folder, its logs or crashes folder, or the Desktop (core story 67). Never raises.
---@param kind "saved"|"saved-logs"|"saved-crashes"|"desktop" which folder
---@return string|nil path an absolute path, or nil with a reason
---@return string? reason when nil: "bad kind: <why>", "saved folder unknown", "desktop unknown", "native part missing", "error: <message>", "bad answer"
---@since 0.57.0
function M.path(kind)
    if not (type(kind) == "string" and PATH_KINDS[kind]) then return nil, "bad kind: " .. kindWhy(kind) end
    local ok, r, w = call(KEY_PATH, kind)
    if not ok then return nil, r end
    if type(r) == "string" and #r >= 3 and #r <= 4096 and r:match("^%a:\\") then return r end
    return nil, reason(r, w)
end

return M
