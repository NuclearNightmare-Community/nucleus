-- Unit tests for game update V8.3.3 story 44 (lua/pkg/unverified/service.lua and game.lua) with a fake environment:
-- the channel op's replies for every setting and class, core never held, the Ask queue (one prompt at a time, the answer
-- remembered in the answers file and applied silently afterwards, a new build asks again), bad input, a bad answers file.
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/unverified_service_test.lua
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
table.insert(package.searchers, 2, function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local f = io.open(path, "r")
    if not f then return "\n\tno file " .. path end
    f:close()
    return assert(loadfile(path)), path
end)
local S = require("nucleus.unverified.service")
local G = require("nucleus.unverified.game")

local pass, fail = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else fail = fail + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function eq(name, got, want) ok(got == want, name, "got " .. tostring(got) .. ", want " .. tostring(want)) end
local function head(r) return type(r) == "string" and r:match("^(%S+)") or tostring(r) end

local files, running, setting, asked, canShow, writes = {}, { version = "V8.3.3", build = "27145386" }, "ask", {}, true, 0
local function mod(folder, game) files["M\\" .. folder .. "\\mod.json"] = '{"name":"' .. folder .. '","game":' .. game .. '}' end
local function fresh(answersText)
    files = {}
    if answersText then files["M\\Nucleus\\unverified.txt"] = answersText end
    asked, writes, canShow = {}, 0, true
    S.init{ log = { info = function() end, warn = function() end }, modsDir = "M", core = "Nucleus",
        setting = function() return setting end, running = function() return running end,
        readFile = function(p) return files[p] end,
        writeFile = function(p, t) files[p] = t; writes = writes + 1; return true end,
        ask = function(rec, onRun, onOff)
            if not canShow then return false end
            asked[#asked + 1] = { rec = rec, run = onRun, off = onOff }
            return true
        end }
end

local OK = '{"version":"V8.3.3","build":"27145386"}'
local OLD = '{"version":"V8.3","build":"26967657"}'
local OPT = '{"version":"V8.3","build":"26967657","unverified":"allow"}'
fresh()
mod("Good", OK); mod("Old", OLD); mod("Opt", OPT); mod("Nucleus", OLD); mod("NoGame", "{}")

-- every setting x class
for _, c in ipairs({
    { "ask", "Good", "run" }, { "ask", "Opt", "run" }, { "ask", "Old", "wait" }, { "ask", "NoGame", "run" },
    { "allow", "Good", "run" }, { "allow", "Opt", "run" }, { "allow", "Old", "run" },
    { "block", "Good", "run" }, { "block", "Opt", "hold" }, { "block", "Old", "hold" }, { "block", "NoGame", "run" },
    { "ask", "Nucleus", "run" }, { "block", "Nucleus", "run" }, -- core is never held
}) do
    fresh(); mod("Good", OK); mod("Old", OLD); mod("Opt", OPT); mod("Nucleus", OLD); mod("NoGame", "{}")
    setting = c[1]
    local r = S.op(c[2])
    eq(c[1] .. " " .. c[2], head(r), "ok:" .. c[3])
end
setting = "ask"

-- missing or unparseable mod.json: cannot be judged, runs
fresh()
eq("no mod.json", head(S.op("Ghost")), "ok:run")
files["M\\Bad\\mod.json"] = "{nope"
eq("bad mod.json", head(S.op("Bad")), "ok:run")

-- the Ask flow
fresh(); mod("Old", OLD); mod("Other", OLD)
eq("first ask waits", head(S.op("Old")), "ok:wait")
eq("asking again still waits", head(S.op("Old")), "ok:wait")
eq("a second mod waits too", head(S.op("Other")), "ok:wait")
eq("nothing shown yet", #asked, 0)
canShow = false
eq("tick, menu not up: not done", S.tick(), false)
eq("still nothing shown", #asked, 0)
canShow = true
eq("tick shows one prompt", S.tick(), false)
eq("one prompt", #asked, 1)
eq("the prompt is for the first mod", asked[1].rec.folder, "Old")
S.tick()
eq("no second prompt while the first is open", #asked, 1)
asked[1].run()
eq("answer run is applied", head(S.op("Old")), "ok:run")
eq("answer saved", files["M\\Nucleus\\unverified.txt"], "Old b27145386=run\n")
eq("tick shows the next", S.tick(), false)
eq("second prompt", #asked, 2)
asked[2].off()
eq("answer off holds", head(S.op("Other")), "ok:hold")
eq("tick: nothing left", S.tick(), true)
-- remembered across a restart, a new build asks again
fresh(files["M\\Nucleus\\unverified.txt"]); mod("Old", OLD); mod("Other", OLD)
eq("remembered run", head(S.op("Old")), "ok:run")
eq("remembered off", head(S.op("Other")), "ok:hold")
running = { version = "V8.3.4", build = "27200000" }
eq("a new build asks again", head(S.op("Old")), "ok:wait")
running = { version = "V8.3.3", build = "27145386" }
-- Block ignores a remembered run; Allow ignores a remembered off
setting = "block"; eq("block beats a remembered run", head(S.op("Old")), "ok:hold")
setting = "allow"; eq("allow beats a remembered off", head(S.op("Other")), "ok:run")
setting = "ask"
-- running game unknown
running = {}
eq("running game unknown: run", head(S.op("Old")), "ok:run")
running = { version = "V8.3.3", build = "27145386" }
-- bad answers file: ignored, the good lines kept
fresh("Old b27145386=run\n../x b1=run\ngarbage\n"); mod("Old", OLD)
eq("good line kept", head(S.op("Old")), "ok:run")
-- the pending list is capped
fresh()
for i = 1, 40 do mod("P" .. i, OLD); S.op("P" .. i) end
eq("pending capped", #S._state().order, S.MAX_PENDING)

-- bad input never raises
fresh()
for _, bad in ipairs({ "", "..", "a/b", "a\\b", "a b", string.rep("x", 65), "Ünï", "a\nb", "x:y" }) do
    local okC, r = pcall(S.op, bad)
    ok(okC and head(r) == "err:bad-request", "bad folder refused: " .. bad:gsub("%c", "?"):sub(1, 12), r)
end
for _, bad in ipairs({ 1, true, {}, false }) do
    local okC, r = pcall(S.op, bad)
    ok(okC and head(r) == "err:bad-request", "bad payload type " .. type(bad), r)
end
eq("nil payload", head(S.op(nil)), "err:bad-request")

-- a prompt the game removed without an answer is shown again; a full queue holds instead of waiting; core in any case
do
    local open = false
    local shownN = 0
    S.init{ log = { info = function() end, warn = function() end }, modsDir = "M", core = "Nucleus",
        setting = function() return "ask" end, running = function() return running end,
        readFile = function(p) return files[p] end, writeFile = function(p, t) files[p] = t return true end,
        ask = function(rec) open = true; shownN = shownN + 1; return true end,
        isOpen = function() return open end }
    mod("Old", OLD); mod("Nucleus", OLD)
    S.op("Old")
    S.tick(); eq("prompt shown", shownN, 1)
    S.tick(); eq("still open: not shown again", shownN, 1)
    open = false
    S.tick(); eq("vanished without an answer: shown again", shownN, 2)
    eq("core in any case", head(S.op("NUCLEUS")), "ok:run")
    eq("core, state, any case", S.state("nucleus"):match("^ok:(%S+ %S+)"), "verified run")
    fresh()
    for i = 1, 33 do mod("Q" .. i, OLD) end
    for i = 1, 32 do eq("queue slot " .. i, head(S.op("Q" .. i)), "ok:wait") end
    eq("the 33rd is held, not left waiting", head(S.op("Q33")), "ok:hold")
    eq("one already queued still waits", head(S.op("Q1")), "ok:wait")
    -- a vanished prompt that cannot be shown (menu gone): logged once, retried
    local logs = {}
    S.init{ log = { info = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, warn = function() end }, modsDir = "M", core = "Nucleus",
        setting = function() return "ask" end, running = function() return running end,
        readFile = function(p) return files[p] end, writeFile = function() return true end,
        ask = function() return false end }
    mod("Old", OLD)
    S.op("Old"); S.tick(); S.tick(); S.tick()
    local waits = 0
    for _, l in ipairs(logs) do if l:find("waits for the title menu", 1, true) then waits = waits + 1 end end
    eq("waiting for the menu is logged once", waits, 1)
    -- a mod.json that makes the decoder raise is judged unknown
    local P = require("nucleus.unverified.prompt")
    fresh(); files["M\\Deep\\mod.json"] = string.rep("[", 100)
    eq("a deep mod.json does not raise", head(S.op("Deep")), "ok:run")
    -- the prompt's content
    local got, runCb, offCb = nil, function() end, function() end
    got = P.options({ name = "Waypoints", game = { version = "V8.3", build = "26967657" }, running = { version = "V8.3.3", build = "27145386" } }, "Nucleus", runCb, offCb)
    eq("prompt title", got.title, "UNVERIFIED MOD")
    ok(got.text:find("Waypoints was made for V8.3 (build 26967657). You are running V8.3.3 (build 27145386).", 1, true) ~= nil, "prompt text names both games", got.text)
    eq("RUN IT is the confirm", got.confirm, "RUN IT")
    eq("KEEP IT OFF is the cancel", got.cancel, "KEEP IT OFF")
    ok(got.onConfirm == runCb and got.onCancel == offCb, "confirm runs the mod, cancel keeps it off")
    ok(#got.text <= 400 and #got.title <= 64, "within the confirm's caps")
    local odd = P.options({ name = string.rep("x\n", 100), game = {}, running = {} }, "Nucleus", runCb, offCb)
    ok(not odd.text:sub(1, 80):find("[%c]"), "odd characters in a name are not echoed", odd.text:sub(1, 60))
    ok(#odd.text <= 400, "a long name stays within the confirm's cap", #odd.text)
end

-- unverified-state: no side effects
fresh(); mod("Old", OLD); mod("Good", OK); mod("Nucleus", OLD)
eq("state, unverified under ask", S.state("Old"):match("^ok:(%S+ %S+ %S+)"), "unverified ask ask")
eq("state queues nothing", #S._state().order, 0)
eq("state, verified", S.state("Good"):match("^ok:(%S+ %S+)"), "verified run")
eq("state, core", S.state("Nucleus"):match("^ok:(%S+ %S+)"), "verified run")
eq("state, no mod.json", S.state("Ghost"):match("^ok:(%S+ %S+)"), "unknown run")
setting = "block"; eq("state under block", S.state("Old"):match("^ok:(%S+ %S+ %S+)"), "unverified hold block")
setting = "ask"
eq("state bad folder", head(S.state("a/b")), "err:bad-request")
eq("state nil", head(S.state(nil)), "err:bad-request")
eq("state number", head(S.state(5)), "err:bad-request")

-- game.lua
eq("steamapps", G.steamapps("C:\\steam\\steamapps\\common\\NN\\NuclearNightmare\\Binaries\\Win64\\ue4ss\\Mods"), "C:\\steam\\steamapps")
eq("steamapps too short", G.steamapps("C:\\Mods"), nil)
eq("buildid", G.buildOf('"AppState"\n{\n\t"buildid"\t\t"27145386"\n}'), "27145386")
eq("buildid missing", G.buildOf("nothing"), nil)
eq("buildid not digits", G.buildOf('"buildid" "12a"'), nil)
eq("version token", G.versionOf("NUCLEAR NIGHTMARE EA V8.3.3"), "V8.3.3")
eq("version last token", G.versionOf("V1 something V8.2.3"), "V8.2.3")
eq("version odd characters", G.versionOf("EA V8.3.3<>"), "V8.3.3")
eq("no version", G.versionOf("NUCLEAR NIGHTMARE"), nil)
eq("version too long", G.versionOf(string.rep("x", 300)), nil)
local calls = 0
local g = G.new{ modsDir = "C:\\s\\steamapps\\common\\NN\\NuclearNightmare\\Binaries\\Win64\\ue4ss\\Mods",
    readFile = function(p) calls = calls + 1; return '"buildid" "42"' end,
    footer = function() return calls > 0 and "EA V9.9" or nil end }
local r = g.get()
eq("game build", r.build, "42"); eq("game version", r.version, "V9.9")
g.get(); eq("manifest read once", calls, 1)
local g2 = G.new{ modsDir = "C:\\Mods", readFile = function() error("boom") end, footer = function() error("boom") end }
local r2 = g2.get(); ok(r2.build == nil and r2.version == nil, "faults give unknown")


-- Story 52: unverified-reset and forgetAll
do
    local function setup(text)
        fresh(text); mod("Foo", OLD); mod("Bar", OLD)
    end
    local two = "Foo b26967657=run\nFoo b27145386=off\nBar b27145386=run\n"
    setup(two)
    eq("reset forgets both builds", S.reset("Foo"), "ok:forgot 2 Foo")
    eq("one write", writes, 1)
    ok(files["M\\Nucleus\\unverified.txt"] == "Bar b27145386=run\n", "file keeps only the other mod", files["M\\Nucleus\\unverified.txt"])
    eq("next check asks again", head(S.op("Foo")), "ok:wait")
    eq("the other mod keeps its answer", head(S.op("Bar")), "ok:run") -- Bar b27145386=run is for this build
    setup(two); setting = "ask"
    eq("answered mod is held before (KEEP IT OFF on this build)", head(S.op("Foo")), "ok:hold")
    eq("case-insensitive", S.reset("foo"), "ok:forgot 2 foo")
    eq("asks after the reset", head(S.op("Foo")), "ok:wait")
    setup(two)
    eq("nothing to forget", S.reset("Nobody"), "ok:forgot 0 Nobody")
    eq("no write when nothing to forget", writes, 0)
    eq("core's own folder", S.reset("Nucleus"), "ok:forgot 0 Nucleus")
    eq("core, any case", S.reset("NUCLEUS"), "ok:forgot 0 NUCLEUS")
    eq("no write for core", writes, 0)
    for _, bad in ipairs({ { "nil", nil }, { "number", 5 }, { "table", {} }, { "empty", "" }, { "dots", ".." }, { "colon", "a:b" },
        { "slash", "a/b" }, { "space", "a b" }, { "65", string.rep("a", 65) } }) do
        eq("bad input " .. bad[1], head(S.reset(bad[2])), "err:bad-request")
    end
    eq("nothing changed by bad input", S.answerCount(), 3)
    -- a queued prompt is kept
    setup(nil); S.op("Foo")
    eq("Foo queued", #S._state().order, 1)
    S.reset("Foo")
    eq("a queued prompt stays queued", #S._state().order, 1)
    -- a failed save keeps the change in memory, one WARN
    local warns = 0
    S.init{ log = { info = function() end, warn = function() warns = warns + 1 end }, modsDir = "M", core = "Nucleus",
        setting = function() return "ask" end, running = function() return running end,
        readFile = function(p) return p == "M\\Nucleus\\unverified.txt" and two or files[p] end,
        writeFile = function() return nil, "disk full" end, ask = function() return true end }
    eq("reset with a failing save", S.reset("Foo"), "ok:forgot 2 Foo")
    eq("one WARN", warns, 1)
    eq("cleared in memory", S.answerCount(), 1)
    eq("forgetAll count", S.forgetAll(), 1)
    eq("forgetAll saved (and warned)", warns, 2)
    eq("forgetAll empties", S.answerCount(), 0)
    setup(two)
    eq("forgetAll", S.forgetAll(), 3)
    eq("forgetAll wrote once", writes, 1)
    eq("file empty", files["M\\Nucleus\\unverified.txt"], "")
    eq("forgetAll again forgets none", S.forgetAll(), 0)
    eq("no second write", writes, 1)
    eq("a forgotten mod asks again", head(S.op("Foo")), "ok:wait")
    -- the forget confirm
    local PF = require("nucleus.unverified.prompt")
    local y, n = function() end, function() end
    local f = PF.forgetOptions("Nucleus", 3, y, n)
    eq("forget title", f.title, "FORGET MY ANSWERS")
    eq("FORGET is the confirm", f.confirm, "FORGET"); eq("KEEP is the cancel", f.cancel, "KEEP")
    ok(f.onConfirm == y and f.onCancel == n, "forget callbacks wired")
    ok(f.text:find("all 3 remembered answers", 1, true) ~= nil, "text names the count", f.text)
    ok(PF.forgetOptions("Nucleus", 1, y, n).text:find("the 1 remembered answer ", 1, true) ~= nil, "singular")
    ok(PF.forgetOptions("Nucleus", "x", y, n).text:find("all 0 ", 1, true) ~= nil, "a non-number counts 0")
    ok(PF.forgetOptions("Nucleus", -4, y, n).text:find("all 0 ", 1, true) ~= nil, "negative counts 0")
    ok(#f.text <= 400 and #f.title <= 64, "within the confirm's caps")
    ok(not PF.forgetOptions("N\nx", 2, y, n).text:find("%c"), "odd characters in the core name are not echoed")
end

-- a save killed between its renames leaves only unverified.txt.bak: init restores it through env.recover
do
    local aPath = "M\\Nucleus\\" .. S.ANSWERS
    local f2 = { [aPath .. ".bak"] = "x" }
    local recovered = 0
    local env = { log = { info = function() end, warn = function() end }, modsDir = "M", core = "Nucleus",
        setting = function() return "ask" end, running = function() return running end,
        readFile = function(p) return f2[p] end, writeFile = function() return true end,
        recover = function(p) recovered = recovered + 1; f2[p] = f2[p .. ".bak"]; f2[p .. ".bak"] = nil; return f2[p], nil, "restored" end }
    S.init(env)
    eq("recover is asked for the answers file", recovered, 1)
    eq("the restored file was read", f2[aPath], "x")
    env.recover = function() error("boom") end
    S.init(env)
    ok(true, "a raising recover does not fail init")
end
print(string.format("unverified service: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
