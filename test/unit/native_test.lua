-- Unit tests for lua/pkg/native.lua (core v0 story 80): call, count, reason and the off-game-thread probe.
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/native_test.lua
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

local N = require("nucleus.native")

-- call: missing, raising, returning
_G.Nucleus_T = nil
local r = table.pack(N.call("Nucleus_T"))
ok(r[1] == false and r[2] == "native part missing", "call: missing native", r[2])
_G.Nucleus_T = function() error("boom\nsecond line", 0) end
r = table.pack(N.call("Nucleus_T"))
ok(r[1] == false and r[2] == "error: boom", "call: a raise gives its first line", r[2])
_G.Nucleus_T = function(a, b) return a, nil, b end
r = table.pack(N.call("Nucleus_T", "x", "y"))
ok(r[1] == true and r[2] == "x" and r[3] == nil and r[4] == "y" and r.n == 4, "call: passes arguments and keeps nils", r.n)
_G.Nucleus_T = "not a function"
ok(select(1, N.call("Nucleus_T")) == false, "call: a non-function global is missing")
_G.Nucleus_T = nil

-- count
ok(N.count("0") == 0 and N.count("123456789") == 123456789, "count: digits")
ok(N.count("1234567890") == nil, "count: more than 9 digits refused")
ok(N.count("1234567890123456", 16) == 1234567890123456, "count: a longer cap")
ok(N.count("-1") == nil and N.count("1.5") == nil and N.count("") == nil and N.count(5) == nil and N.count(nil) == nil, "count: non-digits refused")

-- reason
ok(N.reason(nil, "nothing staged") == "nothing staged", "reason: the native's reason")
ok(N.reason(nil, ("x"):rep(1025)) == "bad answer", "reason: too long")
ok(N.reason(nil, nil) == "bad answer" and N.reason(nil, 5) == "bad answer", "reason: not a string")
ok(N.reason(true, "x") == "bad answer", "reason: a result with a reason is a bad answer")

-- offGameThread
ok(N.offGameThread("Nucleus") == false, "offGameThread: no Deref native -> false")
_G.Nucleus_Deref = function() return nil end
ok(N.offGameThread("Nucleus") == false, "offGameThread: on the game thread")
_G.Nucleus_Deref = function() error("Nucleus_Deref refused: called off the game thread") end
ok(N.offGameThread("Nucleus") == true, "offGameThread: the refusal text")
_G.Nucleus_Deref = function() error("some other error") end
ok(N.offGameThread("Nucleus") == false, "offGameThread: another error is not the refusal")
_G.Nucleus_Deref = nil

print(("native_test: %d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
