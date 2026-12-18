-- Unit tests for core story 67 (core.fs, lua/pkg/fs.lua), outside the game: what list() and path() return for every answer of
-- the natives (rows, nil + reason, a raised error, a missing native, garbage), that they never raise, check the kind and sub
-- before anything reaches the native, and look the native up on every call.
-- The natives: native/test/listdir.tests.ps1 (pure helpers) and run.ps1 -Scenario bad-input (in game).
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/fs_test.lua
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."

package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.34.0", floor = "0.1.0" } end
table.insert(package.searchers, 2, function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local f = io.open(path, "r")
    if not f then return "\n\tno file " .. path end
    f:close()
    return assert(loadfile(path)), path
end)

local pass, fail = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else fail = fail + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function same(name, want, ...)
    local got = table.pack(...)
    local okS = got.n == want.n
    for i = 1, math.max(got.n, want.n) do if got[i] ~= want[i] then okS = false end end
    local parts = {}
    for i = 1, got.n do parts[i] = tostring(got[i]) end
    ok(okS, name, "got (" .. table.concat(parts, ", ") .. ")")
end
local function P(...) return table.pack(...) end

local M = require("nucleus.fs")
ok(type(M.list) == "function" and type(M.path) == "function", "the module has list and path")

_G.Nucleus_ListDir, _G.Nucleus_Path = nil, nil
same("list: native part missing", P(nil, "native part missing"), M.list("saved-logs"))
same("path: native part missing", P(nil, "native part missing"), M.path("saved"))

-- list(): kind and sub are checked here, before the native sees anything.
local CRASH = "UECC-Windows-0123456789ABCDEF0123456789ABCDEF_0000"
local args, calls = nil, 0
_G.Nucleus_ListDir = function(...)
    calls = calls + 1
    args = table.pack(...)
    return "a.log\tfile\t12\t1700000000\n" .. CRASH .. "\tdir\t0\t1700000100\n"
end
local r = M.list("saved-logs")
ok(type(r) == "table" and #r == 2, "list: two entries")
ok(r[1].name == "a.log" and r[1].isDir == false and r[1].size == 12 and r[1].mtime == 1700000000 and math.type(r[1].size) == "integer", "list: a file row")
ok(r[2].name == CRASH and r[2].isDir == true and r[2].size == 0, "list: a folder row")
ok(args.n == 1 and args[1] == "saved-logs", "list: only the kind reaches the native without a sub", args.n)
M.list("saved-crashes", CRASH)
ok(args.n == 2 and args[2] == CRASH, "list: the sub reaches the native")
calls = 0
for _, c in ipairs({ { "nil", nil }, { "desktop", "desktop" }, { "saved", "saved" }, { "empty", "" }, { "a number", 5 }, { "a table", {} }, { "case", "Saved-Logs" } }) do
    local okC, a, b = pcall(M.list, c[2])
    ok(okC and a == nil and type(b) == "string" and b:find("^bad kind: ") ~= nil, "list(" .. c[1] .. "): nil, bad kind", tostring(a) .. " " .. tostring(b))
end
for _, c in ipairs({ { "a slash", "a/b" }, { "a backslash", "a\\b" }, { "dotdot", ".." }, { "dot", "." }, { "a drive", "C:" }, { "empty", "" },
    { "129 bytes", ("a"):rep(129) }, { "a number", 5 }, { "a table", {} }, { "a star", "a*" }, { "a trailing dot", "a." }, { "NUL", "a\0b" }, { "false", false } }) do
    local okC, a, b = pcall(M.list, "saved-crashes", c[2])
    ok(okC and a == nil and type(b) == "string" and b:find("^bad sub: ") ~= nil, "list(sub " .. c[1] .. "): nil, bad sub", tostring(a) .. " " .. tostring(b))
end
ok(calls == 0, "list: no bad input reaches the native", calls)
ok(M.list("saved-crashes", ("a"):rep(128)) ~= nil, "list: a 128-byte sub passes")
do
    local okC, a = pcall(M.list, "saved-logs", nil)
    ok(okC and a ~= nil, "list: an explicit nil sub is no sub")
    ok(args.n == 1, "list: an explicit nil sub reaches the native as one argument", args.n)
end

for _, why in ipairs({ "saved folder unknown", "sub not in listing", "sub is not a folder", "folder is a link", "cannot read folder" }) do
    _G.Nucleus_ListDir = function() return nil, why end
    same("list: nil, " .. why, P(nil, why), M.list("saved-logs"))
end
_G.Nucleus_ListDir = function() error("Nucleus_ListDir: argument 1 is not a listable kind: 'x'\nstack", 0) end
same("list: a raised error", P(nil, "error: Nucleus_ListDir: argument 1 is not a listable kind: 'x'"), M.list("saved-logs"))
for _, g in ipairs({ { "a number", function() return 3 end }, { "nothing", function() end }, { "a table", function() return {} end },
    { "a short row", function() return "a\tfile\t1\n" end }, { "a bad kind word", function() return "a\tlink\t1\t2\n" end },
    { "a negative size", function() return "a\tfile\t-1\t2\n" end }, { "65 rows", function() return ("a\tfile\t1\t2\n"):rep(65) end },
    { "a huge string", function() return ("x"):rep(70000) end }, { "nil, a number", function() return nil, 5 end } }) do
    _G.Nucleus_ListDir = g[2]
    same("list: garbage (" .. g[1] .. ") is a bad answer", P(nil, "bad answer"), M.list("saved-logs"))
end
_G.Nucleus_ListDir = function() return ("a\tfile\t1\t2\n"):rep(64) end
ok(#M.list("saved-logs") == 64, "list: 64 rows pass (the cap)")
_G.Nucleus_ListDir = function() return "" end
ok(#M.list("saved-logs") == 0, "list: an empty answer is an empty list")

-- path()
_G.Nucleus_Path = function(...) args = table.pack(...) return "C:\\Users\\x\\Desktop" end
same("path: desktop", P("C:\\Users\\x\\Desktop"), M.path("desktop"))
ok(args.n == 1 and args[1] == "desktop", "path: the kind reaches the native")
calls = 0
_G.Nucleus_Path = function() calls = calls + 1 return "C:\\x" end
for _, c in ipairs({ { "nil", nil }, { "empty", "" }, { "unknown", "x" }, { "a number", 5 }, { "a table", {} }, { "case", "Desktop" }, { "a path", "C:\\" } }) do
    local okC, a, b = pcall(M.path, c[2])
    ok(okC and a == nil and type(b) == "string" and b:find("^bad kind: ") ~= nil, "path(" .. c[1] .. "): nil, bad kind", tostring(a) .. " " .. tostring(b))
end
ok(calls == 0, "path: no bad kind reaches the native", calls)
for _, k in ipairs({ "saved", "saved-logs", "saved-crashes", "desktop" }) do ok(M.path(k) == "C:\\x", "path(" .. k .. ") passes") end
for _, why in ipairs({ "saved folder unknown", "desktop unknown" }) do
    _G.Nucleus_Path = function() return nil, why end
    same("path: nil, " .. why, P(nil, why), M.path("saved"))
end
_G.Nucleus_Path = function() error("boom", 0) end
same("path: a raised error", P(nil, "error: boom"), M.path("saved"))
for _, g in ipairs({ { "a number", function() return 3 end }, { "not absolute", function() return "x\\y" end }, { "nothing", function() end }, { "nil, a number", function() return nil, 5 end } }) do
    _G.Nucleus_Path = g[2]
    same("path: garbage (" .. g[1] .. ") is a bad answer", P(nil, "bad answer"), M.path("saved"))
end

_G.Nucleus_ListDir, _G.Nucleus_Path = "x", 5
ok(pcall(M.list, "saved-logs") and pcall(M.path, "saved"), "never raises with non-function natives")
same("a non-function native is missing", P(nil, "native part missing"), M.list("saved-logs"))

print(string.format("fs_test: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
