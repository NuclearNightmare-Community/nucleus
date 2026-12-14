-- Unit tests for core story 65 (core.debug.stats, lua/pkg/debugstats.lua), outside the game: what stats() returns for
-- every channel answer, that it never raises, refuses any argument with one WARN, and returns a fresh table each call.
-- The counters and the native: run.ps1 -Scenario bad-input (in game).
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/debugstats_test.lua
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.55.0", floor = "0.1.0" } end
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

local warns = 0
local log = { warn = function() warns = warns + 1 end }
local reply, replyOk = "faults=1 handles=2 calls=3 slowTicks=4", true
local asked = {}
local function call(op, payload) asked[#asked + 1] = tostring(op) .. ":" .. tostring(payload) return replyOk, reply end

local D = require("nucleus.debugstats")

-- unbound: nil + reason, no raise
local s, why = D.stats()
ok(s == nil and why == "core is not connected", "unbound", why)
D.bind({ call = call, log = log })

local a = D.stats()
ok(type(a) == "table" and a.faults == 1 and a.handles == 2 and a.calls == 3 and a.slowTicks == 4 and a.nativeMissing == nil, "the four counts")
ok(math.type(a.faults) == "integer" and math.type(a.slowTicks) == "integer", "integers")
ok(asked[1] == "debug-stats:nil", "asks debug-stats with no payload", asked[1])
a.faults = 99
local b = D.stats()
ok(b ~= a and b.faults == 1, "a fresh table; an edit does not stick")

reply = "faults=0 handles=0 calls=7 slowTicks=0 nativeMissing=1"
local c = D.stats()
ok(c and c.handles == 0 and c.nativeMissing == true, "nativeMissing")

for _, bad in ipairs({ "", "faults=1", "faults=-1 handles=0 calls=0 slowTicks=0", "faults=1 handles=2 calls=3 slowTicks=4 x=1",
        "faults=99999999999999999 handles=0 calls=0 slowTicks=0", "faults=1 handles=2 calls=3 slowTicks=4 nativeMissing=1 ", string.rep("x", 300) }) do
    reply = bad
    local r, w = D.stats()
    ok(r == nil and w == "bad answer", "bad answer: " .. bad:sub(1, 30), w)
end
replyOk, reply = false, "err:not-ready loading"
local r, w = D.stats()
ok(r == nil and w == "err:not-ready loading", "channel refusal passed on", w)
replyOk, reply = true, nil
r, w = D.stats()
ok(r == nil and w == "bad answer", "a non-string reply", w)

-- arguments: refused before the channel, one WARN in all
local before = #asked
for _, arg1 in ipairs({ 1, {}, "x", true }) do
    local rr, ww = D.stats(arg1)
    ok(rr == nil and ww == "takes no arguments", "refuses " .. type(arg1), ww)
end
local rr, ww = D.stats(nil, nil)
ok(rr == nil and ww == "takes no arguments", "refuses (nil, nil)")
ok(#asked == before, "an argument never reaches the channel")
ok(warns == 1, "one WARN in all", warns)

-- a raising call is never our raise
D.bind({ call = function() error("boom") end, log = log })
local r2, w2 = D.stats()
ok(r2 == nil and w2 == "call failed", "a raising call gives nil, call failed", w2)

print(string.format("debugstats_test: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)