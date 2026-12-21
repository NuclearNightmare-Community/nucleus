-- Unit tests for Mod Manager v2 story 2 (core.catalog, lua/pkg/catalog.lua), outside the game: what refresh(),
-- download(), poll() and (story 5) stage() return for every answer of the natives (a job, nil + reason, "running", "done" with a payload,
-- a raised error, a missing native, garbage), that they never raise, check their arguments before any native call,
-- pass exactly the caller's id and version on, decode the payload with core's JSON reader, and look the native up on
-- every call (a hot reload registers a new one).
-- The natives themselves: native/test/catalog.tests.ps1 (the test exe) and run.ps1 -Scenario bad-input (in game).
-- Run from the repo root with any standalone Lua 5.3 or 5.4 (MiKTeX's texlua is one):  lua test/unit/catalog_test.lua
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."

package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.23.0", floor = "0.1.0" } end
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

local C = require("nucleus.catalog")
local json = require("nucleus.json")
ok(type(C.refresh) == "function" and type(C.download) == "function" and type(C.poll) == "function" and type(C.stage) == "function" and type(C.unstage) == "function",
    "the module has refresh, download, poll, stage and unstage")

-- ---------------------------------------------------------------- no natives
_G.Nucleus_CatalogRefresh, _G.Nucleus_CatalogDownload, _G.Nucleus_CatalogPoll, _G.Nucleus_CatalogStage = nil, nil, nil, nil
same("refresh: native part missing", P(nil, "native part missing"), C.refresh())
same("stage: native part missing", P(nil, "native part missing"), C.stage({ { id = "a.b", version = "1.0.0" } }))
same("download: native part missing", P(nil, "native part missing"), C.download("a.b", "1.0.0"))
same("poll: native part missing", P(nil, "native part missing"), C.poll(1))

-- ---------------------------------------------------------------- refresh
local args
_G.Nucleus_CatalogRefresh = function(...) args = table.pack(...) return 7 end
same("refresh: the job", P(7), C.refresh())
ok(args.n == 0, "refresh: no argument reaches the native", args.n)
_G.Nucleus_CatalogRefresh = function() return nil, "busy" end
same("refresh: busy", P(nil, "busy"), C.refresh())
_G.Nucleus_CatalogRefresh = function() return nil, "data folder unknown" end
same("refresh: data folder unknown", P(nil, "data folder unknown"), C.refresh())
_G.Nucleus_CatalogRefresh = function() error("Nucleus_CatalogRefresh: takes no arguments\nmore", 0) end
same("refresh: a raised error is a reason, first line only", P(nil, "error: Nucleus_CatalogRefresh: takes no arguments"), C.refresh())
_G.Nucleus_CatalogRefresh = function() return 1.5 end
same("refresh: a float job is no job", P(nil, "error: no job"), C.refresh())
_G.Nucleus_CatalogRefresh = "not a function"
same("refresh: a non-function global is missing", P(nil, "native part missing"), C.refresh())
-- looked up per call: a new native after a reload is used
_G.Nucleus_CatalogRefresh = function() return 1 end
same("refresh: first native", P(1), C.refresh())
_G.Nucleus_CatalogRefresh = function() return 2 end
same("refresh: the native is looked up again", P(2), C.refresh())

-- ---------------------------------------------------------------- download
local calls = 0
_G.Nucleus_CatalogDownload = function(...) calls = calls + 1; args = table.pack(...) return 9 end
same("download: the job", P(9), C.download("NuclearNightmare-Community.Markers", "0.1.0"))
ok(args.n == 2 and args[1] == "NuclearNightmare-Community.Markers" and args[2] == "0.1.0", "download: exactly id and version reach the native")
calls = 0
for _, c in ipairs({
    { "id not a string", { 5, "1.0.0" }, "bad arguments: id must be a string" },
    { "id nil", { nil, "1.0.0" }, "bad arguments: id must be a string" },
    { "id empty", { "", "1.0.0" }, "bad arguments: id must be 1 to 200 bytes" },
    { "id over 200 bytes", { ("a"):rep(100) .. "." .. ("b"):rep(100), "1.0.0" }, "bad arguments: id must be 1 to 200 bytes" },
    { "id with a NUL byte", { "owner.m\0od", "1.0.0" }, "bad arguments: id must not contain a NUL byte" },
    { "version not a string", { "a.b", 1 }, "bad arguments: version must be a string" },
    { "version a table", { "a.b", {} }, "bad arguments: version must be a string" },
    { "version over 128 bytes", { "a.b", "1.0.0-" .. ("x"):rep(123) }, "bad arguments: version must be 1 to 128 bytes" },
    { "version with a NUL byte", { "a.b", "1.0.0\0" }, "bad arguments: version must not contain a NUL byte" },
}) do
    same("download: " .. c[1], P(nil, c[3]), C.download(c[2][1], c[2][2]))
end
ok(calls == 0, "download: bad arguments never reach the native", calls)
same("download: 200 bytes is fine", P(9), C.download(("a"):rep(100) .. "." .. ("b"):rep(99), "1.0.0"))
for _, why in ipairs({ "busy", "no verified catalog", "not in the catalog", "too large", "downloads folder full" }) do
    _G.Nucleus_CatalogDownload = function() return nil, why end
    same("download: reason " .. why, P(nil, why), C.download("a.b", "1.0.0"))
end
_G.Nucleus_CatalogDownload = function() error("Nucleus_CatalogDownload: argument 1 (id): an id needs a namespace; use ...", 0) end
same("download: a raised error is a reason", P(nil, "error: Nucleus_CatalogDownload: argument 1 (id): an id needs a namespace; use ..."), C.download("nucleus", "1.0.0"))
_G.Nucleus_CatalogDownload = function() return "seven" end
same("download: a string job is no job", P(nil, "error: no job"), C.download("a.b", "1.0.0"))

-- ---------------------------------------------------------------- poll
calls = 0
_G.Nucleus_CatalogPoll = function(...) calls = calls + 1; args = table.pack(...) return "running" end
same("poll: running", P("running"), C.poll(3))
ok(args.n == 1 and args[1] == 3 and math.type(args[1]) == "integer", "poll: exactly the job reaches the native")
calls = 0
for _, bad in ipairs({ { "a float", 1.0 }, { "a string", "1" }, { "nil", nil }, { "zero", 0 }, { "negative", -1 }, { "above 2^53-1", 1 << 53 }, { "a table", {} } }) do
    same("poll: " .. bad[1] .. " is a bad job", P(nil, "bad job"), C.poll(bad[2]))
end
ok(calls == 0, "poll: a bad job never reaches the native", calls)

-- A refresh's ok payload, decoded with core's JSON reader.
local index = '{"schema":2,"serial":9,"issued":"2026-11-20T10:00:00Z","packages":[{"id":"a.b","name":"B","kind":"mod","versions":[{"version":"1.0.0","size":4096}]}]}'
local payload = '{"source":"network","base":"https://nuclearnightmare-community.github.io/catalog/","index_issued":"2026-11-20T10:00:00Z",' ..
    '"revoked_issued":null,"details":["trust: built-in (3 keys)","endpoint: x ok"],"index":' .. index .. ',"revoked":null}'
_G.Nucleus_CatalogPoll = function() return "done", "ok", "index serial 9 verified from x", payload end
local st, r = C.poll(3)
ok(st == "done" and type(r) == "table" and r.outcome == "ok" and r.message == "index serial 9 verified from x", "poll: done, outcome and message", st)
ok(r and type(r.payload) == "table" and r.payload.source == "network" and r.payload.revoked == json.null and r.payload.index.serial == 9 and
    math.type(r.payload.index.serial) == "integer" and r.payload.index.packages[1].versions[1].size == 4096 and r.payload.details[2] == "endpoint: x ok" and
    r.payloadError == nil, "poll: the payload is decoded (index, details, null revoked)")
-- A download's payload.
_G.Nucleus_CatalogPoll = function() return "done", "ok", "package a.b 1.0.0 downloaded", '{"id":"a.b","version":"1.0.0","sha256":"ab","size":4096,"file":"C:\\\\x\\\\ab.zip"}' end
st, r = C.poll(4)
ok(st == "done" and r.payload and r.payload.file == "C:\\x\\ab.zip" and r.payload.size == 4096, "poll: a download's payload", r and r.payloadError)
-- A rejection: outcome and message, the details payload.
_G.Nucleus_CatalogPoll = function() return "done", "bad-signature", "endpoint https://x/: signature does not verify against the index", '{"details":["endpoint: https://x/ rejected (bad-signature): ..."]}' end
st, r = C.poll(5)
ok(st == "done" and r.outcome == "bad-signature" and r.payload.details[1]:find("rejected", 1, true), "poll: a rejection keeps its code, message and details")
-- A payload that isn't JSON: the result says why; poll still doesn't raise.
_G.Nucleus_CatalogPoll = function() return "done", "ok", "m", "{not json" end
st, r = C.poll(6)
ok(st == "done" and r.payload == nil and type(r.payloadError) == "string", "poll: an undecodable payload gives payloadError", r and r.payloadError)
_G.Nucleus_CatalogPoll = function() return "done", "ok", "m" end
st, r = C.poll(6)
ok(st == "done" and r.payload == nil and r.payloadError == "no payload", "poll: a missing payload gives payloadError")
-- A large payload (well above the settings reader's 64 KiB default) still decodes.
do
    local parts = {}
    for i = 1, 3000 do parts[i] = '{"id":"o.m' .. i .. '","name":"M","kind":"mod","versions":[]}' end
    local big = '{"index":{"packages":[' .. table.concat(parts, ",") .. ']}}'
    _G.Nucleus_CatalogPoll = function() return "done", "ok", "m", big end
    st, r = C.poll(7)
    ok(st == "done" and r.payload and #r.payload.index.packages == 3000, "poll: a payload of " .. #big .. " bytes decodes", r and r.payloadError)
end
_G.Nucleus_CatalogPoll = function() return nil, "unknown job" end
same("poll: unknown job", P(nil, "unknown job"), C.poll(99))
_G.Nucleus_CatalogPoll = function() return nil, "evicted" end
same("poll: evicted passes through as a refusal", P(nil, "evicted"), C.poll(99))
_G.Nucleus_CatalogPoll = function() error("Nucleus_CatalogPoll: job 0 is out of range (1..9007199254740991)", 0) end
same("poll: a raised error is a reason", P(nil, "error: Nucleus_CatalogPoll: job 0 is out of range (1..9007199254740991)"), C.poll(1))
_G.Nucleus_CatalogPoll = function() return 42 end
same("poll: garbage is an unexpected answer", P(nil, "error: unexpected answer"), C.poll(1))

-- ---------------------------------------------------------------- stage (Mod Manager v2 story 5)
calls = 0
_G.Nucleus_CatalogStage = function(...) calls = calls + 1; args = table.pack(...) return 11 end
same("stage: the job", P(11), C.stage({ { id = "NuclearNightmare-Community.Nucleus", version = "0.26.0" }, { id = "o.hud-clock", version = "0.3.0" } }))
ok(args.n == 6 and args[1] == "NuclearNightmare-Community.Nucleus" and args[2] == "0.26.0" and args[3] == "official" and args[4] == "o.hud-clock" and args[5] == "0.3.0" and args[6] == "official",
    "stage: exactly the ids, versions and catalogs reach the native, as triples in order", args.n)
do
    local list = {}
    for i = 1, 16 do list[i] = { id = "o.m" .. i, version = "1.0." .. i } end
    same("stage: 16 entries", P(11), C.stage(list))
    ok(args.n == 48 and args[46] == "o.m16" and args[47] == "1.0.16" and args[48] == "official", "stage: 16 entries are 48 arguments", args.n)
end
calls = 0
local seventeen = {}
for i = 1, 17 do seventeen[i] = { id = "o.m" .. i, version = "1.0.0" } end
for _, c in ipairs({
    { "not a table", "x", "bad arguments: list must be a table of { id, version }" },
    { "nil", nil, "bad arguments: list must be a table of { id, version }" },
    { "empty", {}, "bad arguments: list must not be empty" },
    { "17 entries", seventeen, "bad arguments: at most 16 entries" },
    { "a hole", { { id = "a.b", version = "1.0.0" }, nil, { id = "c.d", version = "1.0.0" } }, "bad arguments: list must be a sequence" },
    { "a string key", { { id = "a.b", version = "1.0.0" }, x = 1 }, "bad arguments: list must be a sequence" },
    { "an entry not a table", { "a.b" }, "bad arguments: entry 1 must be a table" },
    { "id not a string", { { id = 1, version = "1.0.0" } }, "bad arguments: entry 1's id must be a string" },
    { "version missing", { { id = "a.b" } }, "bad arguments: entry 1's version must be a string" },
    { "second id empty", { { id = "a.b", version = "1.0.0" }, { id = "", version = "1.0.0" } }, "bad arguments: entry 2's id must be 1 to 200 bytes" },
    { "id over 200 bytes", { { id = ("a"):rep(100) .. "." .. ("b"):rep(100), version = "1.0.0" } }, "bad arguments: entry 1's id must be 1 to 200 bytes" },
    { "version with a NUL", { { id = "a.b", version = "1.0.0\0" } }, "bad arguments: entry 1's version must not contain a NUL byte" },
    { "version over 128 bytes", { { id = "a.b", version = "1.0.0-" .. ("x"):rep(123) } }, "bad arguments: entry 1's version must be 1 to 128 bytes" },
}) do
    same("stage: " .. c[1], P(nil, c[3]), C.stage(c[2]))
end
ok(calls == 0, "stage: bad arguments never reach the native", calls)
for _, why in ipairs({ "busy", "no verified index", "applying", "interrupted", "data folder unknown" }) do
    _G.Nucleus_CatalogStage = function() return nil, why end
    same("stage: reason " .. why, P(nil, why), C.stage({ { id = "a.b", version = "1.0.0" } }))
end
_G.Nucleus_CatalogStage = function() error("Nucleus_CatalogStage: argument 3 (id): o.m is listed twice\nmore", 0) end
same("stage: a raised error is a reason, first line only", P(nil, "error: Nucleus_CatalogStage: argument 3 (id): o.m is listed twice"),
    C.stage({ { id = "o.m", version = "1.0.0" }, { id = "O.M", version = "1.0.0" } }))
_G.Nucleus_CatalogStage = function() return 2.5 end
same("stage: a float job is no job", P(nil, "error: no job"), C.stage({ { id = "a.b", version = "1.0.0" } }))
-- A stage's payload, decoded by poll.
_G.Nucleus_CatalogPoll = function() return "done", "ok", "2 mods staged", '{"txn":"0123456789abcdef0123456789abcdef","owners":[{"id":"o.a","version":"1.0.0","name":"A","files":3,"bytes":99},{"id":"o.b","version":"2.0.0","name":"B","files":1,"bytes":5}],"ops":6}' end
st, r = C.poll(12)
ok(st == "done" and r.outcome == "ok" and r.payload.txn == "0123456789abcdef0123456789abcdef" and #r.payload.owners == 2 and r.payload.owners[2].name == "B" and
    math.type(r.payload.ops) == "integer" and r.payload.ops == 6, "poll: a stage's payload { txn, owners, ops }")
_G.Nucleus_CatalogPoll = function() return "done", "bad-zip", "o.a 1.0.0: entry x fails its CRC-32 check", '{"failed":"o.a"}' end
st, r = C.poll(13)
ok(st == "done" and r.outcome == "bad-zip" and r.payload.failed == "o.a", "poll: a refused stage keeps its code and names the pair")

-- ---------------------------------------------------------------- unstage (Mod Manager v2 story 6)
_G.Nucleus_CatalogUnstage = nil
same("unstage: native part missing", P(nil, "native part missing"), C.unstage("a.b", "1.0.0"))
calls = 0
_G.Nucleus_CatalogUnstage = function(...) calls = calls + 1; args = table.pack(...) return 21 end
same("unstage: the job", P(21), C.unstage("NuclearNightmare-Community.Whistle-Mute", "0.2.1"))
ok(args.n == 2 and args[1] == "NuclearNightmare-Community.Whistle-Mute" and args[2] == "0.2.1", "unstage: exactly the id and version reach the native", args.n)
calls = 0
for _, c in ipairs({
    { "id nil", { nil, "1.0.0" }, "bad arguments: id must be a string" },
    { "id a number", { 1, "1.0.0" }, "bad arguments: id must be a string" },
    { "id empty", { "", "1.0.0" }, "bad arguments: id must be 1 to 200 bytes" },
    { "id over 200 bytes", { ("a"):rep(100) .. "." .. ("b"):rep(100), "1.0.0" }, "bad arguments: id must be 1 to 200 bytes" },
    { "id with a NUL", { "a.b\0", "1.0.0" }, "bad arguments: id must not contain a NUL byte" },
    { "version a table", { "a.b", {} }, "bad arguments: version must be a string" },
    { "version over 128 bytes", { "a.b", "1.0.0-" .. ("x"):rep(123) }, "bad arguments: version must be 1 to 128 bytes" },
}) do
    same("unstage: " .. c[1], P(nil, c[3]), C.unstage(c[2][1], c[2][2]))
end
ok(calls == 0, "unstage: bad arguments never reach the native", calls)
for _, why in ipairs({ "busy", "no verified index", "applying", "interrupted", "data folder unknown" }) do
    _G.Nucleus_CatalogUnstage = function() return nil, why end
    same("unstage: reason " .. why, P(nil, why), C.unstage("a.b", "1.0.0"))
end
_G.Nucleus_CatalogUnstage = function() error("Nucleus_CatalogUnstage: argument 2 (version) is not semver: '1.0'\nmore", 0) end
same("unstage: a raised error is a reason, first line only", P(nil, "error: Nucleus_CatalogUnstage: argument 2 (version) is not semver: '1.0'"), C.unstage("a.b", "1.0"))
_G.Nucleus_CatalogUnstage = function() return 3.5 end
same("unstage: a float job is no job", P(nil, "error: no job"), C.unstage("a.b", "1.0.0"))
_G.Nucleus_CatalogPoll = function() return "done", "ok", "WhistleMute removal staged", '{"txn":"0123456789abcdef0123456789abcdef","owners":[{"id":"o.wm","version":"0.2.1","name":"WhistleMute","files":3,"kept":1}],"ops":4}' end
st, r = C.poll(22)
ok(st == "done" and r.outcome == "ok" and #r.payload.owners == 1 and r.payload.owners[1].files == 3 and r.payload.owners[1].kept == 1 and r.payload.ops == 4,
    "poll: an unstage's payload { txn, owners [{ id, version, name, files, kept }], ops }")
_G.Nucleus_CatalogPoll = function() return "done", "not-in-catalog", "o.wm 0.1.0: not in installed.txt nor in the catalog", '{"failed":"o.wm"}' end
st, r = C.poll(23)
ok(st == "done" and r.outcome == "not-in-catalog" and r.payload.failed == "o.wm", "poll: a refused unstage keeps its code")

-- ---------------------------------------------------------------- icon (Mod Manager v2 story 12)
ok(type(C.icon) == "function", "the module has icon")
_G.Nucleus_CatalogIcon = nil
same("icon: native part missing", P(nil, "native part missing"), C.icon("a.b", "1.0.0"))
calls = 0
_G.Nucleus_CatalogIcon = function(...) calls = calls + 1; args = table.pack(...) return 31 end
same("icon: the job", P(31), C.icon("NuclearNightmare-Community.HudClock", "0.3.1"))
ok(args.n == 2 and args[1] == "NuclearNightmare-Community.HudClock" and args[2] == "0.3.1", "icon: exactly the id and version reach the native", args.n)
calls = 0
for _, c in ipairs({
    { "id nil", { nil, "1.0.0" }, "bad arguments: id must be a string" },
    { "id a number", { 1, "1.0.0" }, "bad arguments: id must be a string" },
    { "id empty", { "", "1.0.0" }, "bad arguments: id must be 1 to 200 bytes" },
    { "id over 200 bytes", { ("a"):rep(100) .. "." .. ("b"):rep(100), "1.0.0" }, "bad arguments: id must be 1 to 200 bytes" },
    { "id with a NUL", { "a.b\0", "1.0.0" }, "bad arguments: id must not contain a NUL byte" },
    { "version a table", { "a.b", {} }, "bad arguments: version must be a string" },
    { "version nil", { "a.b", nil }, "bad arguments: version must be a string" },
    { "version over 128 bytes", { "a.b", "1.0.0-" .. ("x"):rep(123) }, "bad arguments: version must be 1 to 128 bytes" },
    { "version with a NUL", { "a.b", "1.0.0\0" }, "bad arguments: version must not contain a NUL byte" },
}) do
    same("icon: " .. c[1], P(nil, c[3]), C.icon(c[2][1], c[2][2]))
end
ok(calls == 0, "icon: bad arguments never reach the native", calls)
for _, why in ipairs({ "busy", "no verified catalog", "not in the catalog", "no icon", "downloads folder full", "data folder unknown" }) do
    _G.Nucleus_CatalogIcon = function() return nil, why end
    same("icon: reason " .. why, P(nil, why), C.icon("a.b", "1.0.0"))
end
_G.Nucleus_CatalogIcon = function() error("Nucleus_CatalogIcon: argument 1 (id): an id needs a namespace; use ...\nmore", 0) end
same("icon: a raised error is a reason, first line only", P(nil, "error: Nucleus_CatalogIcon: argument 1 (id): an id needs a namespace; use ..."), C.icon("nucleus", "1.0.0"))
_G.Nucleus_CatalogIcon = function() return 1.5 end
same("icon: a float job is no job", P(nil, "error: no job"), C.icon("a.b", "1.0.0"))
_G.Nucleus_CatalogPoll = function() return "done", "ok", "icon of package a.b 1.0.0 already downloaded",
    '{"id":"a.b","version":"1.0.0","sha256":"' .. ("ab"):rep(32) .. '","size":900,"file":"C:\\\\d\\\\x.png","cached":true}' end
st, r = C.poll(32)
ok(st == "done" and r.outcome == "ok" and r.payload and r.payload.cached == true and r.payload.size == 900 and r.payload.sha256 == ("ab"):rep(32),
    "poll: an icon's payload { id, version, sha256, size, file, cached }", r and r.payloadError)

-- ---------------------------------------------------------------- catalogs added by URL (catalogs-by-url story 3)
ok(type(C.list) == "function" and type(C.preview) == "function" and type(C.accept) == "function" and type(C.remove) == "function", "the module has list, preview, accept and remove")
-- refresh([id]): no id reaches the native with no argument; an id goes through whole; a bad id never reaches it
_G.Nucleus_CatalogList, _G.Nucleus_CatalogPreview, _G.Nucleus_CatalogAccept, _G.Nucleus_CatalogRemove = nil, nil, nil, nil
same("list: native part missing", P(nil, "native part missing"), C.list())
same("preview: native part missing", P(nil, "native part missing"), C.preview("https://a.example/x/"))
same("accept: native part missing", P(nil, "native part missing"), C.accept(1))
same("remove: native part missing", P(nil, "native part missing"), C.remove("0123456789ABCDEF"))
calls = 0
_G.Nucleus_CatalogRefresh = function(...) calls = calls + 1; args = table.pack(...) return 40 end
same("refresh(id): the job", P(40), C.refresh("0123456789abcdef"))
ok(args.n == 1 and args[1] == "0123456789abcdef", "refresh(id): exactly the id reaches the native", args.n)
same("refresh(): the job", P(40), C.refresh())
ok(args.n == 0, "refresh(): no argument reaches the native", args.n)
calls = 0
for _, c in ipairs({ { "a number", 5 }, { "a table", {} }, { "short", "0123" }, { "17 digits", "0123456789abcdef0" }, { "not hex", "0123456789abcdeg" }, { "a NUL", "0123456789abcde\0" }, { "empty", "" } }) do
    same("refresh(id): " .. c[1] .. " is refused before the native", P(nil, "bad arguments: id must be 16 hex digits"), C.refresh(c[2]))
end
ok(calls == 0, "refresh(id): a bad id never reaches the native", calls)
_G.Nucleus_CatalogRefresh = function() return nil, "not added" end
same("refresh(id): not added", P(nil, "not added"), C.refresh("0123456789abcdef"))
-- list: the native's JSON, decoded
_G.Nucleus_CatalogList = function(...) args = table.pack(...) return '[{"id":"ABCDEF0123456789","official":true,"url":"https://a.example/c/","name":"Official catalog","owner":"o","key":"k"},'
    .. '{"id":"0123456789ABCDEF","official":false,"url":"https://b.example/c/","name":"B","owner":"P","key":"k2","accepted":"2026-12-20T10:00:00Z"}]' end
local l = C.list()
ok(type(l) == "table" and #l == 2 and l[1].official == true and l[2].official == false and l[2].id == "0123456789ABCDEF" and l[2].accepted == "2026-12-20T10:00:00Z" and l[1].accepted == nil,
    "list: the entries, the official catalog first")
ok(args.n == 0, "list: no argument reaches the native", args.n)
_G.Nucleus_CatalogList = function() return nil, "catalogs/store.json is not usable: not a JSON object" end
same("list: the store's problem", P(nil, "catalogs/store.json is not usable: not a JSON object"), C.list())
_G.Nucleus_CatalogList = function() return "{nope" end
local lv, lerr = C.list()
ok(lv == nil and type(lerr) == "string" and lerr:find("^error: "), "list: garbage is an error, not a raise", lerr)
_G.Nucleus_CatalogList = function() error("Nucleus_CatalogList: takes no arguments\nmore", 0) end
same("list: a raised error is a reason", P(nil, "error: Nucleus_CatalogList: takes no arguments"), C.list())
-- preview(url): the player's text goes through whole
calls = 0
_G.Nucleus_CatalogPreview = function(...) calls = calls + 1; args = table.pack(...) return 41 end
same("preview: the job", P(41), C.preview("https://catalogs.example/mine/"))
ok(args.n == 1 and args[1] == "https://catalogs.example/mine/", "preview: exactly the text reaches the native", args.n)
calls = 0
for _, c in ipairs({ { "nil", nil, "bad arguments: url must be a string" }, { "a number", 1, "bad arguments: url must be a string" }, { "empty", "", "bad arguments: url must be 1 to 1024 bytes" },
    { "over 1024 bytes", ("a"):rep(1025), "bad arguments: url must be 1 to 1024 bytes" }, { "a NUL", "https://a.example/\0", "bad arguments: url must not contain a NUL byte" } }) do
    same("preview: " .. c[1], P(nil, c[3]), C.preview(c[2]))
end
ok(calls == 0, "preview: bad arguments never reach the native", calls)
_G.Nucleus_CatalogPreview = function() return nil, "bad url: not an https:// URL" end
same("preview: the native's refusal", P(nil, "bad url: not an https:// URL"), C.preview("http://a.example/"))
for _, why in ipairs({ "busy", "data folder unknown" }) do
    _G.Nucleus_CatalogPreview = function() return nil, why end
    same("preview: reason " .. why, P(nil, why), C.preview("https://a.example/x/"))
end
-- accept(previewJob)
calls = 0
_G.Nucleus_CatalogAccept = function(...) calls = calls + 1; args = table.pack(...) return 42 end
same("accept: the job", P(42), C.accept(41))
ok(args.n == 1 and args[1] == 41, "accept: exactly the job number reaches the native", args.n)
calls = 0
for _, v in ipairs({ 1.5, "1", 0, -1, 1 << 53 }) do same("accept(" .. tostring(v) .. "): refused before the native", P(nil, "bad arguments: previewJob must be a job number"), C.accept(v)) end
same("accept(nil): refused before the native", P(nil, "bad arguments: previewJob must be a job number"), C.accept(nil))
ok(calls == 0, "accept: bad arguments never reach the native", calls)
for _, why in ipairs({ "no pending preview", "already added", "16 catalogs are added", "official key", "busy" }) do
    _G.Nucleus_CatalogAccept = function() return nil, why end
    same("accept: reason " .. why, P(nil, why), C.accept(3))
end
-- remove(id)
calls = 0
_G.Nucleus_CatalogRemove = function(...) calls = calls + 1; args = table.pack(...) return true end
same("remove: true", P(true), C.remove("0123456789ABCDEF"))
ok(args.n == 1 and args[1] == "0123456789ABCDEF", "remove: exactly the id reaches the native", args.n)
calls = 0
for _, v in ipairs({ 5, "x", "0123456789ABCDEG", "0123456789ABCDEF0" }) do same("remove(" .. tostring(v) .. "): refused before the native", P(nil, "bad arguments: id must be 16 hex digits"), C.remove(v)) end
ok(calls == 0, "remove: bad arguments never reach the native", calls)
for _, why in ipairs({ "not added", "official", "busy", "data folder unknown" }) do
    _G.Nucleus_CatalogRemove = function() return nil, why end
    same("remove: reason " .. why, P(nil, why), C.remove("0123456789ABCDEF"))
end
_G.Nucleus_CatalogRemove = function() return false end
same("remove: anything but true is a failure", P(nil, "error: not removed"), C.remove("0123456789ABCDEF"))
-- poll: the new jobs' payloads decode with the same reader
_G.Nucleus_CatalogPoll = function() return "done", "ok", "catalog Fixture Mods by Fixture Owner (key 7EB3A6CED458B0FC) verified; 2 packages",
    '{"url":"https://c.example/x/","name":"Fixture Mods","owner":"Fixture Owner","key":"RWR","fingerprint":"7EB3A6CED458B0FC","serial":1,"issued":"2026-12-18T12:00:00Z","packages":2,"icon":{"url":"icon.png","size":73,"width":64,"height":64},"details":["a"]}' end
st, r = C.poll(50)
ok(st == "done" and r.outcome == "ok" and r.payload.name == "Fixture Mods" and r.payload.packages == 2 and r.payload.icon.width == 64 and r.payload.fingerprint == "7EB3A6CED458B0FC",
    "poll: a preview's payload { url, name, owner, key, fingerprint, serial, issued, packages, icon, details }", r and r.payloadError)
_G.Nucleus_CatalogPoll = function() return "done", "re-keyed", "catalog Fixture Mods (key 7EB3A6CED458B0FC) is now signed by another key", '{"details":["x"],"catalog_id":"7EB3A6CED458B0FC"}' end
st, r = C.poll(51)
ok(st == "done" and r.outcome == "re-keyed" and r.payload.catalog_id == "7EB3A6CED458B0FC" and r.payload.index == nil, "poll: a re-keyed refresh carries no index")

-- ---------------------------------------------------------------- never raises
local garbage = { nil, true, 1, 1.5, "x", {}, function() end, ("z"):rep(1000) }
local raised = 0
for _, g in ipairs({ function() error("boom") end, function() return nil end, 5, "x" }) do
    _G.Nucleus_CatalogRefresh, _G.Nucleus_CatalogDownload, _G.Nucleus_CatalogPoll, _G.Nucleus_CatalogStage, _G.Nucleus_CatalogUnstage = g, g, g, g, g
    _G.Nucleus_CatalogIcon = g
    _G.Nucleus_CatalogList, _G.Nucleus_CatalogPreview, _G.Nucleus_CatalogAccept, _G.Nucleus_CatalogRemove = g, g, g, g
    for i = 1, #garbage + 1 do
        if not pcall(C.list) then raised = raised + 1 end
        if not pcall(C.preview, garbage[i]) then raised = raised + 1 end
        if not pcall(C.accept, garbage[i]) then raised = raised + 1 end
        if not pcall(C.remove, garbage[i]) then raised = raised + 1 end
        for j = 1, #garbage + 1 do
            if not pcall(C.download, garbage[i], garbage[j]) then raised = raised + 1 end
        end
        if not pcall(C.poll, garbage[i]) then raised = raised + 1 end
        if not pcall(C.refresh, garbage[i]) then raised = raised + 1 end
        if not pcall(C.stage, garbage[i]) then raised = raised + 1 end
        for j = 1, #garbage + 1 do if not pcall(C.unstage, garbage[i], garbage[j]) then raised = raised + 1 end end
        for j = 1, #garbage + 1 do if not pcall(C.icon, garbage[i], garbage[j]) then raised = raised + 1 end end
        if not pcall(C.stage, { garbage[i] }) then raised = raised + 1 end
        if not pcall(C.stage, { { id = garbage[i], version = garbage[i] } }) then raised = raised + 1 end
    end
end
ok(raised == 0, "nothing raises, whatever the natives or the arguments", raised)


-- ---------------------------------------------------------------- catalogs-by-url story 4: the catalog argument, installed, resolve
do
    local KEY = "FCB058D4CEA6B37E"
    -- download and unstage pass the catalog on only when it is given
    calls = 0
    _G.Nucleus_CatalogDownload = function(...) calls = calls + 1; args = table.pack(...) return 9 end
    same("download: catalog", P(9), C.download("o.a", "1.0.0", KEY:lower()))
    ok(args.n == 3 and args[3] == KEY, "download: the catalog reaches the native up-cased", args.n)
    same("download: 'official' passes", P(9), C.download("o.a", "1.0.0", "official"))
    for _, bad in ipairs({ "", "xyz", KEY .. "0", 5, true, {} }) do
        local before = calls
        local job, why = C.download("o.a", "1.0.0", bad)
        ok(job == nil and why:match("^bad arguments: catalog must be"), "download: a bad catalog is refused: " .. tostring(bad), why)
        ok(calls == before, "download: a bad catalog never reaches the native")
    end
    _G.Nucleus_CatalogUnstage = function(...) args = table.pack(...) return 21 end
    same("unstage: no catalog", P(21), C.unstage("o.a", "1.0.0"))
    ok(args.n == 2, "unstage: no catalog argument without one", args.n)
    same("unstage: a catalog", P(21), C.unstage("o.a", "1.0.0", KEY))
    ok(args.n == 3 and args[3] == KEY, "unstage: the catalog reaches the native", args.n)
    ok(select(2, C.unstage("o.a", "1.0.0", "nope")):match("^bad arguments: catalog"), "unstage: a bad catalog is refused")
    -- stage: a catalog per entry
    _G.Nucleus_CatalogStage = function(...) args = table.pack(...) return 11 end
    same("stage: catalogs per entry", P(11), C.stage({ { id = "o.a", version = "1.0.0", catalog = KEY }, { id = "o.b", version = "1.0.0" } }))
    ok(args.n == 6 and args[3] == KEY and args[6] == "official", "stage: each entry's catalog is its own", args.n)
    local job, why = C.stage({ { id = "o.a", version = "1.0.0", catalog = "zzzz" } })
    ok(job == nil and why:match("^bad arguments: entry 1's catalog"), "stage: a bad catalog is refused", why)

    -- installed
    _G.Nucleus_CatalogInstalled = nil
    same("installed: native part missing", P(nil, "native part missing"), C.installed())
    _G.Nucleus_CatalogInstalled = function() return '[{"folder":"Hud","id":"o.hud","version":"1.0.0","catalog":"official","recorded":false,"state":"official","updates":true}]' end
    local rows = C.installed()
    ok(type(rows) == "table" and rows[1].id == "o.hud" and rows[1].updates == true and rows[1].recorded == false, "installed: rows decode")
    _G.Nucleus_CatalogInstalled = function() return nil, "data folder unknown" end
    same("installed: a reason", P(nil, "data folder unknown"), C.installed())
    _G.Nucleus_CatalogInstalled = function() error("boom\nmore", 0) end
    same("installed: a raised error is a reason", P(nil, "error: boom"), C.installed())
    _G.Nucleus_CatalogInstalled = function() return 5 end
    same("installed: garbage", P(nil, "error: no list"), C.installed())
    _G.Nucleus_CatalogInstalled = function() return "not json" end
    ok(select(2, C.installed()):match("^error:"), "installed: bad JSON is an error")

    -- resolve (CAP-9)
    local OFFICIAL, THIRD = "official", KEY
    local function ver(v, deps, build) return { version = v, game = { build = build or "100" }, dependsOn = deps } end
    local cats = {
        [OFFICIAL] = { packages = {
            { id = "nuclearnightmare-community.nucleus", name = "Nucleus", versions = { ver("0.5.0"), ver("0.6.0") } },
            { id = "nuclearnightmare-community.lib", name = "Lib", versions = { ver("1.0.0"), ver("1.2.0") } },
            { id = "nuclearnightmare-community.shared", name = "Shared", versions = { ver("1.0.0") } },
        } },
        [THIRD] = { packages = {
            { id = "me.bunker", name = "Bunker", versions = { ver("1.0.0", { { id = "NuclearNightmare-Community.Lib", version = ">=1.1.0" }, { id = "nuclearnightmare-community.nucleus", version = ">=0.5.0" } }) } },
            { id = "me.solo", name = "Solo", versions = { ver("2.0.0", { { id = "me.helper", version = ">=1.0.0" } }) } },
            { id = "me.helper", name = "Helper", versions = { ver("1.0.0") } },
            { id = "me.cheat", name = "Cheat", versions = { ver("1.0.0", { { id = "nuclearnightmare-community.nucleus", version = ">=0.1.0" } }) } },
            { id = "nuclearnightmare-community.nucleus", name = "Nucleus", versions = { ver("9.9.9") } }, -- never used: core is official only
            { id = "nuclearnightmare-community.shared", name = "Shared (third party's)", versions = { ver("1.0.0") } },
            { id = "me.sharer", name = "Sharer", versions = { ver("1.0.0", { { id = "nuclearnightmare-community.shared", version = ">=1.0.0" } }) } },
        } },
    }
    local function ids(set) local t = {} for _, e in ipairs(set) do t[#t + 1] = e.id .. "@" .. e.version .. ":" .. e.catalog end return table.concat(t, ",") end
    local set, w, info = C.resolve({ id = "me.bunker", catalog = THIRD }, cats, {}, { build = "100" })
    ok(set ~= nil, "resolve: a third-party mod with official dependencies resolves", w)
    ok(ids(set or {}) == "nuclearnightmare-community.lib@1.2.0:official,nuclearnightmare-community.nucleus@0.6.0:official,me.bunker@1.0.0:" .. THIRD,
        "resolve: dependencies first, the official ones from the official catalog, core never from the third party", ids(set or {}))
    ok(set and set[3].flag == "new" and set[3].name == "Bunker", "resolve: a new mod is flagged new")
    -- a dependency in the mod's own catalog first
    set = C.resolve({ id = "me.solo", catalog = THIRD }, cats, {}, { build = "100" })
    ok(set and ids(set) == "me.helper@1.0.0:" .. THIRD .. ",me.solo@2.0.0:" .. THIRD, "resolve: a dependency comes from the mod's own catalog first", ids(set or {}))
    -- the third party's own copy of an official id is preferred for its dependents (own catalog first), but never for core
    set = C.resolve({ id = "me.sharer", catalog = THIRD }, cats, {}, { build = "100" })
    ok(set and ids(set) == "nuclearnightmare-community.shared@1.0.0:" .. THIRD .. ",me.sharer@1.0.0:" .. THIRD, "resolve: own catalog first even for an official id", ids(set or {}))
    set = C.resolve({ id = "me.cheat", catalog = THIRD }, cats, {}, { build = "100" })
    ok(set and ids(set) == "nuclearnightmare-community.nucleus@0.6.0:official,me.cheat@1.0.0:" .. THIRD, "resolve: core always from the official catalog", ids(set or {}))
    -- installed dependencies that meet the need are kept
    set = C.resolve({ id = "me.bunker", catalog = THIRD }, cats, { { id = "nuclearnightmare-community.lib", version = "1.1.0", catalog = OFFICIAL, updates = true },
        { id = "nuclearnightmare-community.nucleus", version = "0.5.0", catalog = OFFICIAL, updates = true } }, { build = "100" })
    ok(set and ids(set) == "me.bunker@1.0.0:" .. THIRD, "resolve: installed dependencies that meet the need are kept", ids(set or {}))
    -- an installed dependency below the need is updated, only from its source catalog
    set = C.resolve({ id = "me.bunker", catalog = THIRD }, cats, { { id = "nuclearnightmare-community.lib", version = "1.0.0", catalog = OFFICIAL, updates = true } }, { build = "100" })
    ok(set and set[1].id == "nuclearnightmare-community.lib" and set[1].flag == "update" and set[1].from == "1.0.0" and set[1].catalog == OFFICIAL, "resolve: an old installed dependency is an update from its source")
    set, w, info = C.resolve({ id = "me.bunker", catalog = THIRD }, cats, { { id = "nuclearnightmare-community.lib", version = "1.0.0", catalog = THIRD, updates = true } }, { build = "100" })
    ok(set == nil and w == "unsatisfiable", "resolve: an installed dependency is never updated from another catalog than its source", w)
    set, w = C.resolve({ id = "me.bunker", catalog = THIRD }, cats, { { id = "nuclearnightmare-community.lib", version = "1.0.0", catalog = THIRD, updates = false } }, { build = "100" })
    ok(set == nil and w == "catalog-unavailable", "resolve: a dependency from an unavailable catalog is not updated", w)
    -- a dependency in neither catalog refuses
    local lone = { [THIRD] = { packages = { { id = "me.lonely", name = "Lonely", versions = { ver("1.0.0", { { id = "nobody.nothing", version = ">=1.0.0" } }) } } } }, [OFFICIAL] = cats[OFFICIAL] }
    set, w, info = C.resolve({ id = "me.lonely", catalog = THIRD }, lone, {}, { build = "100" })
    ok(set == nil and w == "unsatisfiable" and info.dep == "nobody.nothing" and info.need == ">=1.0.0", "resolve: a dependency in neither catalog is reported and the install refused", w)
    -- the same id installed from another catalog is never replaced
    set, w, info = C.resolve({ id = "me.helper", catalog = THIRD }, cats, { { id = "me.helper", version = "0.9.0", catalog = OFFICIAL, updates = true } }, { build = "100" })
    ok(set == nil and w == "wrong-source" and info.catalog == OFFICIAL, "resolve: an installed mod is only updated from its source catalog", w)
    -- core and the Mod Manager are official only, even as the target
    set, w = C.resolve({ id = "nuclearnightmare-community.nucleus", catalog = THIRD }, cats, {}, { build = "100" })
    ok(set and set[1].catalog == OFFICIAL and set[1].version == "0.6.0", "resolve: core named with a third-party catalog still comes from the official one", ids(set or {}))
    -- the build filter, bad arguments, cycles and never raising
    set, w = C.resolve({ id = "me.helper", catalog = THIRD }, cats, {}, { build = "999" })
    ok(set == nil and w == "unsatisfiable", "resolve: no release for the build")
    set, w = C.resolve("nope", cats, {}, {})
    ok(set == nil and w == "bad arguments", "resolve: a bad target")
    set, w = C.resolve({ id = "me.helper", catalog = "zz" }, cats, {}, {})
    ok(set == nil and w == "bad arguments", "resolve: a bad catalog")
    set, w = C.resolve({ id = "me.helper" }, cats, nil, {})
    ok(set == nil and w == "bad arguments", "resolve: missing installed list")
    local cyc = { [THIRD] = { packages = {
        { id = "me.a", name = "A", versions = { ver("1.0.0", { { id = "me.b", version = ">=1.0.0" } }) } },
        { id = "me.b", name = "B", versions = { ver("1.0.0", { { id = "me.a", version = ">=1.0.0" } }) } } } } }
    set, w = C.resolve({ id = "me.a", catalog = THIRD }, cyc, {}, {})
    ok(set == nil and w == "unsatisfiable", "resolve: a cycle is refused")
    set, w = C.resolve({ id = "me.a", catalog = THIRD }, { [THIRD] = { packages = "junk" } }, {}, {})
    ok(set == nil and w == "unsatisfiable", "resolve: junk data never raises")
    set, w = C.resolve({ id = "me.a", catalog = THIRD }, setmetatable({}, { __index = function() error("boom") end }), {}, {})
    ok(set == nil and w == "error", "resolve: a faulting table never raises and is reported as an error", w)
    -- review: revoked releases are never offered; the target already installed; pinned versions; the set cap
    local rcats = { [THIRD] = { packages = { { id = "me.rev", name = "Rev", versions = { { version = "1.0.0", sha256 = "AA", game = { build = "100" } }, { version = "2.0.0", sha256 = "BB", game = { build = "100" } } } } } } }
    set = C.resolve({ id = "me.rev", catalog = THIRD }, rcats, {}, { build = "100", revoked = { [THIRD] = { revoked = { { id = "ME.rev", version = "2.0.0", sha256 = "bb" } } } } })
    ok(set and set[1].version == "1.0.0", "resolve: a revoked newest release is skipped for the older one", ids(set or {}))
    set = C.resolve({ id = "me.rev", catalog = THIRD }, rcats, {}, { build = "100", revoked = { [THIRD] = { revoked = { { id = "me.rev", version = "2.0.0", sha256 = "cc" } } } } })
    ok(set and set[1].version == "2.0.0", "resolve: a revoked entry with another sha256 does not revoke the release", ids(set or {}))
    set, w = C.resolve({ id = "me.rev", catalog = THIRD }, rcats, { { id = "me.rev", version = "2.0.0", catalog = THIRD, updates = true } }, { build = "100" })
    ok(set == nil and w == "installed", "resolve: the target already at the newest release is reported installed", w)
    set, w = C.resolve({ id = "me.rev", catalog = THIRD }, rcats, { { id = "me.rev", version = "3.0.0", catalog = THIRD, updates = true } }, { build = "100" })
    ok(set == nil and w == "downgrade", "resolve: a target installed newer than the catalog's is a downgrade, refused", w)
    set = C.resolve({ id = "me.rev", catalog = THIRD, version = "1.0.0" }, rcats, {}, { build = "100" })
    ok(set and set[1].version == "1.0.0", "resolve: a pinned version is the one offered", ids(set or {}))
    set, w = C.resolve({ id = "me.rev", catalog = THIRD, version = "9.9.9" }, rcats, {}, { build = "100" })
    ok(set == nil and w == "unsatisfiable", "resolve: a pinned version the catalog lacks is unsatisfiable", w)
    local many = { packages = {} }
    local deps = {}
    for i = 1, 17 do deps[#deps + 1] = { id = "me.d" .. i, version = ">=1.0.0" }; many.packages[#many.packages + 1] = { id = "me.d" .. i, name = "D" .. i, versions = { ver("1.0.0") } } end
    many.packages[#many.packages + 1] = { id = "me.top", name = "Top", versions = { ver("1.0.0", deps) } }
    set, w = C.resolve({ id = "me.top", catalog = THIRD }, { [THIRD] = many }, {}, { build = "100" })
    ok(set == nil and w == "too-many", "resolve: more than 16 mods in one set is too-many", w)
    local deep = { packages = {} }
    for i = 1, 20 do deep.packages[#deep.packages + 1] = { id = "me.l" .. i, name = "L" .. i, versions = { ver("1.0.0", i < 20 and { { id = "me.l" .. (i + 1), version = ">=1.0.0" } } or nil) } } end
    set, w = C.resolve({ id = "me.l1", catalog = THIRD }, { [THIRD] = deep }, {}, { build = "100" })
    ok(set == nil and w == "unsatisfiable", "resolve: a chain deeper than MAX_DEPTH is refused", w)
    set = C.resolve({ id = "nuclearnightmare-community.mod-manager", catalog = THIRD }, { [OFFICIAL] = { packages = { { id = "nuclearnightmare-community.mod-manager", name = "ModManager", versions = { ver("0.7.0") } } } }, [THIRD] = { packages = {} } }, {}, { build = "100" })
    ok(set and set[1].catalog == OFFICIAL, "resolve: the Mod Manager is official only too", ids(set or {}))
end

-- ---------------------------------------------------------------- catalogs-by-url story 6: lobbyLookup (CAP-10)
do
    local OFF, ADDED, OTHER = "ABCDEF0123456789", "FCB058D4CEA6B37E", "0123456789ABCDEF"
    local listCalls = 0
    _G.Nucleus_CatalogList = function(...)
        listCalls = listCalls + 1
        return '[{"id":"' .. OFF .. '","official":true,"url":"https://a.example/c/","name":"Official","owner":"o","key":"k"},'
            .. '{"id":"' .. ADDED .. '","official":false,"url":"https://b.example/c/","name":"Bunker Catalog","owner":"me","key":"k2","accepted":"2026-12-01"}]'
    end
    local function E(id, cat) return { id = id, version = "1.0.0", catalog = cat } end
    local r = C.lobbyLookup({ E("o.a"), E("o.b", ADDED), E("o.c", OTHER), E("o.d", "official"), E("o.e", OFF) }, { [ADDED] = "ok" })
    ok(type(r) == "table" and #r == 5, "lobbyLookup: one row per entry", r)
    ok(r[1].source == "official" and r[1].catalog == "official" and r[1].syncable == true and r[1].id == "o.a" and r[1].version == "1.0.0", "lobbyLookup: no tag is official and syncable")
    ok(r[2].source == "added" and r[2].catalog == ADDED and r[2].syncable == true and r[2].state == "ok" and r[2].catalog_name == "Bunker Catalog", "lobbyLookup: an accepted catalog is added, syncable, named from the client's record")
    ok(r[3].source == "untrusted" and r[3].catalog == nil and r[3].catalog_text == OTHER and r[3].syncable == false, "lobbyLookup: a catalog not added is untrusted, reported as text")
    ok(r[4].source == "official" and r[5].source == "official", "lobbyLookup: 'official' and the official catalog's own id read as official")
    for _, st in ipairs({ "unreachable", "re-keyed", "rejected", "removed" }) do
        local row = C.lobbyLookup({ E("o.b", ADDED) }, { [ADDED] = st })[1]
        ok(row.source == "added" and row.syncable == false and row.state == st, "lobbyLookup: an added catalog in state " .. st .. " is not syncable")
    end
    local row = C.lobbyLookup({ E("o.b", ADDED) })[1]
    ok(row.source == "added" and row.state == "unknown" and row.syncable == false, "lobbyLookup: no state given is unknown, not syncable")
    row = C.lobbyLookup({ E("o.b", ADDED) }, { [ADDED] = 5 })[1]
    ok(row.state == "unknown" and row.syncable == false, "lobbyLookup: a non-string state is unknown")
    -- only list() is read, and only for a tagged entry; nothing else is called
    listCalls = 0
    local touched = 0
    local watched = { "Nucleus_CatalogRefresh", "Nucleus_CatalogPreview", "Nucleus_CatalogAccept", "Nucleus_CatalogRemove", "Nucleus_CatalogStage",
        "Nucleus_CatalogDownload", "Nucleus_CatalogInstalled", "Nucleus_CatalogIcon", "Nucleus_CatalogUnstage" }
    local saved = {}
    for _, k in ipairs(watched) do saved[k] = _G[k]; _G[k] = function() touched = touched + 1 end end
    C.lobbyLookup({ E("o.a"), E("o.d", "official") })
    ok(listCalls == 0, "lobbyLookup: untagged entries read nothing", listCalls)
    C.lobbyLookup({ E("o.c", OTHER), E("o.b", ADDED) }, { [ADDED] = "ok" })
    ok(listCalls == 1, "lobbyLookup: tagged entries read list() once", listCalls)
    ok(touched == 0, "lobbyLookup: no other native is called, nothing fetched, accepted or staged", touched)
    for k, v in pairs(saved) do _G[k] = v end
    ok(C.lobbyLookup({}) ~= nil and #C.lobbyLookup({}) == 0, "lobbyLookup: no entries, no rows")
    local longList = {}
    for i = 1, 32 do longList[i] = E("o.m" .. i) end
    ok(#C.lobbyLookup(longList) == 32, "lobbyLookup: 32 entries are fine")
    -- bad input never raises
    local function bad(name, ...)
        local a, why = C.lobbyLookup(...)
        ok(a == nil and type(why) == "string" and why:match("^bad arguments: "), "lobbyLookup: " .. name, why)
    end
    longList[33] = E("o.m33")
    bad("33 entries", longList)
    bad("a non-table", "x")
    bad("nil", nil)
    bad("a number", 5)
    bad("an entry that is not a table", { "o.a" })
    bad("no id", { { version = "1.0.0" } })
    bad("an empty id", { { id = "", version = "1.0.0" } })
    bad("a long id", { { id = string.rep("a", 201), version = "1.0.0" } })
    bad("an id with a NUL", { { id = "a\0b", version = "1.0.0" } })
    bad("a non-string id", { { id = 5, version = "1.0.0" } })
    bad("no version", { { id = "o.a" } })
    bad("a long version", { { id = "o.a", version = string.rep("1", 129) } })
    bad("a lower-case tag", { E("o.a", ADDED:lower()) })
    bad("a short tag", { E("o.a", "ABC") })
    bad("a long tag", { E("o.a", ADDED .. "0") })
    bad("a non-string catalog", { { id = "o.a", version = "1.0.0", catalog = 5 } })
    bad("states not a table", { E("o.a") }, "ok")
    bad("a sparse table", { [2] = E("o.a") })
    bad("a table with a gap", { E("o.a"), [3] = E("o.b") })
    bad("a table with a string key", { E("o.a"), x = E("o.b") })
    bad("a table with 33 keys", (function() local t = {} for i = 1, 33 do t["k" .. i] = E("o.a") end return t end)())
    bad("a table with a float key", { [1.5] = E("o.a") })
    do
        local a, why = C.lobbyLookup(setmetatable({}, { __pairs = function() error("boom") end }))
        ok(a == nil and why:match("^error: .*boom"), "lobbyLookup: an internal fault is an error, not bad arguments", why)
    end
    -- list() unavailable: tagged entries report why, untagged need no list
    _G.Nucleus_CatalogList = function() return nil, "data folder unknown" end
    local a, why = C.lobbyLookup({ E("o.c", OTHER) })
    ok(a == nil and why == "catalog list unavailable: data folder unknown", "lobbyLookup: an unavailable list is reported", why)
    ok(#C.lobbyLookup({ E("o.a") }) == 1, "lobbyLookup: official entries need no list")
    _G.Nucleus_CatalogList = function() error("boom") end
    a, why = C.lobbyLookup({ E("o.c", OTHER) })
    ok(a == nil and why:match("^catalog list unavailable: error: .*boom"), "lobbyLookup: a raising list is reported, never raised", why)
end

print(("catalog_test: %d passed, %d failed"):format(pass, fail))
if fail > 0 then os.exit(1) end
