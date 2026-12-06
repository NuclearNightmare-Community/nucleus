-- Unit tests for game update V8.3.3 story 44 (lua/pkg/unverified.lua): the decision table for every setting and every
-- class of mod, the build-before-version comparison, and the remembered answers' file format.
-- Run from the repo root with any standalone Lua 5.3 or 5.4 (MiKTeX's texlua is one):  lua test/unit/unverified_test.lua
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
local M = dofile(ROOT .. "/lua/pkg/unverified.lua")

local pass, fail = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else fail = fail + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function eq(name, got, want) ok(got == want, name, "got " .. tostring(got) .. ", want " .. tostring(want)) end

local RUN = { version = "V8.3.3", build = "27145386" }
-- classify
eq("same build and version", M.classify({ version = "V8.3.3", build = "27145386" }, RUN), "verified")
eq("other build", M.classify({ version = "V8.3", build = "26967657" }, RUN), "unverified")
eq("other build, opted in", M.classify({ version = "V8.3", build = "26967657", unverified = "allow" }, RUN), "opted-in")
eq("other build, unverified is not 'allow'", M.classify({ build = "1", unverified = "Allow" }, RUN), "unverified")
eq("build wins over version", M.classify({ version = "V9", build = "27145386" }, RUN), "verified")
eq("no running build: versions compared, same", M.classify({ version = "V8.3.3", build = "1" }, { version = "V8.3.3" }), "verified")
eq("no running build: versions compared, other", M.classify({ version = "V8.3", build = "1" }, { version = "V8.3.3" }), "unverified")
eq("mod has no build: versions compared", M.classify({ version = "V8.3" }, RUN), "unverified")
eq("running game unknown", M.classify({ version = "V8.3", build = "1" }, {}), "unknown")
eq("mod names no game", M.classify({}, RUN), "unknown")
eq("not tables", M.classify("x", nil), "unknown")
eq("empty strings are unknown", M.classify({ build = "" }, { build = "" }), "unknown")

-- decide: every setting x class (answer nil), then answers under ask
local function d(s, c, a) return (M.decide(s, c, a)) end
for _, s in ipairs({ "ask", "allow", "block" }) do
    eq(s .. " verified runs", d(s, "verified"), "run")
    eq(s .. " unknown runs", d(s, "unknown"), "run")
end
eq("allow opted-in", d("allow", "opted-in"), "run")
eq("allow unverified", d("allow", "unverified"), "run")
eq("block opted-in", d("block", "opted-in"), "hold")
eq("block unverified", d("block", "unverified"), "hold")
eq("block ignores a remembered run", d("block", "unverified", "run"), "hold")
eq("ask opted-in", d("ask", "opted-in"), "run")
eq("ask unverified, unanswered", d("ask", "unverified"), "ask")
eq("ask unverified, run", d("ask", "unverified", "run"), "run")
eq("ask unverified, off", d("ask", "unverified", "off"), "hold")
eq("ask unverified, garbage answer", d("ask", "unverified", "maybe"), "ask")
eq("bad setting falls back to ask", d("sure", "unverified"), "ask")
eq("nil setting falls back to ask", d(nil, "unverified"), "ask")
local _, why = M.decide("block", "unverified")
ok(type(why) == "string" and #why > 0, "a reason comes with every decision")

-- answer keys and the file
eq("key by build", M.answerKey("Waypoints", RUN), "Waypoints b27145386")
eq("key by version when no build", M.answerKey("Waypoints", { version = "V8.3.3" }), "Waypoints vV8.3.3")
eq("key strips odd characters", M.answerKey("A B\n", RUN), "AB b27145386")
local text = M.encodeAnswers({ ["Waypoints b1"] = "run", ["Clock b1"] = "off", ["bad key"] = "run", ["X b1"] = "maybe" })
eq("encode sorted, bad dropped", text, "Clock b1=off\nWaypoints b1=run\n")
local map, note = M.parseAnswers(text)
ok(map["Clock b1"] == "off" and map["Waypoints b1"] == "run" and note == nil, "round trip")
local _, note2 = M.parseAnswers("Clock b1=off\n../x b1=run\nWaypoints b1=yes\n")
ok(note2 ~= nil, "bad lines are noted")
local m3 = M.parseAnswers("../x b1=run\nWaypoints b1=yes\nOk b1=run\n")
ok(m3["Ok b1"] == "run" and m3["../x b1"] == nil and m3["Waypoints b1"] == nil, "bad lines are skipped, good ones kept")
local _, note3 = M.parseAnswers(string.rep("x", M.MAX_FILE + 1))
ok(note3 ~= nil, "an oversized file is refused")
local _, note4 = M.parseAnswers(nil)
ok(note4 ~= nil, "a non-string is refused")

print(string.format("unverified: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
