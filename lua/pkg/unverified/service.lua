-- Game update V8.3.3 story 44: core's unverified-version service (runs in core's own Lua state, on the game thread).
-- Answers the channel op unverified-check:<folder>, which a dependent's connect() sends once core is ready: reads
-- Mods/<folder>/mod.json's game block, judges it against the running game (lua/pkg/unverified.lua, the pure decision
-- table), applies the player's setting and the remembered Ask answers, and replies
--   ok:run <reason> | ok:hold <reason> | ok:wait <reason>   (wait: the player has not answered yet; ask again)
-- Core itself is never held. Nothing here stops another Lua state: a held mod is told by its own connect() to stand down.
-- An Ask prompt is queued and shown (one at a time, by tick) once env.ask can show it; a mod never has two prompts for
-- the same game build, and the answer is kept in Mods/<core>/unverified.txt (atomic write; a bad file is ignored).
--
-- init{ log, modsDir, core, setting = fn() -> "ask"|"allow"|"block"|nil, running = fn() -> { version, build },
--       ask = fn(info, onRun, onOff) -> true | false (false: cannot show yet, retry), isOpen = fn() -> true while that
--       prompt is on screen (optional: a prompt that vanished without an answer is then shown again), loop = fn(fn) (optional),
--       readFile = fn(path, cap) -> text | nil, writeFile = fn(path, text) -> true | nil, why }
-- op(payload) -> reply; tick() -> true when nothing is left to ask; status() -> list for Mod Manager (story 45).
-- Story 52: reset(payload) answers the op unverified-reset:<folder> (forgets that mod's answers, on every game build, so core
-- asks again at the next connect; ok:forgot <n> <folder>); forgetAll() -> n forgets every answer and answerCount() -> n counts
-- them (the "Forget my answers" setting's confirm). Both save the file atomically; a failed save logs one WARN and keeps the
-- change in memory. A queued or open prompt is never dropped.
local BASE = (...):gsub("%.unverified%.service$", "")
local policy = require(BASE .. ".unverified")
local json = require(BASE .. ".json")
local U = require(BASE .. ".util")

local M = {}
M.FOLDER = "^[A-Za-z0-9_-]+$"
M.MAX_FOLDER = 64
M.MAX_MANIFEST = 65536
M.MAX_PENDING = 32
M.ANSWERS = "unverified.txt"

local E
local answers = {}
local pending, order = {}, {}   -- key -> info; the keys in the order asked
local shown = {}                -- key -> true while the prompt for it is on screen
local waitLogged = {}           -- key -> true once "waiting for the title menu" was logged
local logged = {}               -- folder -> last "<class> <decision>" logged
local looping = false

local function warn(fmt, ...) if E and E.log then pcall(E.log.warn, fmt, ...) end end
local function info(fmt, ...) if E and E.log then pcall(E.log.info, fmt, ...) end end
local quote = U.quote

local function answersPath() return E.modsDir .. "\\" .. E.core .. "\\" .. M.ANSWERS end

function M.init(env)
    if type(env) ~= "table" or type(env.modsDir) ~= "string" or env.modsDir == "" or type(env.core) ~= "string"
        or type(env.readFile) ~= "function" or type(env.writeFile) ~= "function" or type(env.running) ~= "function"
        or type(env.setting) ~= "function" then
        error("unverified service: init needs modsDir, core, readFile, writeFile, running and setting", 0)
    end
    E = env
    answers, pending, order, shown, logged, looping, waitLogged = {}, {}, {}, {}, {}, false, {}
    -- A save killed between its renames leaves only answers.json.bak: put it back before reading.
    local text
    if type(E.recover) == "function" then text = U.try(E.recover, answersPath(), policy.MAX_FILE) end
    text = text or E.readFile(answersPath(), policy.MAX_FILE)
    if text then
        local map, note = policy.parseAnswers(text)
        answers = map
        if note then warn("UNVERIFIED %s: %s", M.ANSWERS, note) end
    end
end

local function gameOf(folder)
    local text = E.readFile(E.modsDir .. "\\" .. folder .. "\\mod.json", M.MAX_MANIFEST)
    if not text then return nil, "no mod.json" end
    local okD, root = pcall(json.decode, text, { maxBytes = M.MAX_MANIFEST })
    if not okD or type(root) ~= "table" then return nil, "mod.json does not parse" end
    local g = type(root.game) == "table" and root.game or {}
    local function s(v) return type(v) == "string" and #v <= 32 and v or nil end
    return { version = s(g.version), build = s(g.build), unverified = g.unverified == "allow" and "allow" or nil,
             name = type(root.name) == "string" and #root.name <= 64 and root.name or folder }
end

local function save()
    local ok, why = E.writeFile(answersPath(), policy.encodeAnswers(answers))
    if not ok then warn("UNVERIFIED could not save %s: %s (the answers last until the game closes)", M.ANSWERS, tostring(why)) end
end

local function answer(key, value, folder)
    answers[key] = value
    pending[key] = nil
    for i, k in ipairs(order) do if k == key then table.remove(order, i) break end end
    info("UNVERIFIED %s answered %s", folder, value)
    save()
end

-- -> true when the key is queued (now or before), false when the queue is full.
local function enqueue(key, rec)
    if pending[key] then return true end
    if #order >= M.MAX_PENDING then return false end
    pending[key] = rec
    order[#order + 1] = key
    if E.loop and not looping then
        looping = true
        local ok = pcall(E.loop, function()
            local okT, done = pcall(M.tick)
            if okT and done then looping = false end
            return okT and done == true
        end)
        if not ok then looping = false end
    end
    return true
end

-- Shows the next prompt when none is open and the title menu can show it. -> true when nothing is left to ask.
function M.tick()
    if not E then return true end
    for _, key in ipairs(order) do
        local rec = pending[key]
        -- A prompt the game removed without an answer (a map change, RemoveAllWidgets) is shown again.
        if rec and shown[key] and type(E.isOpen) == "function" then
            local okO, open = pcall(E.isOpen)
            if okO and open ~= true then shown[key] = nil end
        end
        if rec and not shown[key] then
            local ok, res = pcall(E.ask, rec, function() answer(key, "run", rec.folder) end, function() answer(key, "off", rec.folder) end)
            if ok and res == true then
                shown[key] = true
            elseif not waitLogged[key] then
                waitLogged[key] = true
                info("UNVERIFIED %s: the question waits for the title menu%s", rec.folder, ok and "" or (" (the prompt failed: " .. quote(res) .. ")"))
            end
            return false -- one at a time; the next one after this is answered
        elseif rec and shown[key] then
            return false
        end
    end
    return true
end

function M.judge(folder)
    local g, why = gameOf(folder)
    if not g then return nil, why end
    local running = E.running() or {}
    local class = policy.classify(g, running)
    local key = policy.answerKey(folder, running)
    return { folder = folder, name = g.name, game = g, running = running, class = class, key = key }
end

local function checkFolder(op, payload)
    if type(payload) ~= "string" or #payload == 0 then return "err:bad-request " .. op .. " needs a folder name" end
    if #payload > M.MAX_FOLDER or not payload:find(M.FOLDER) then
        return "err:bad-request " .. op .. " folder '" .. quote(payload) .. "' is not 1.." .. M.MAX_FOLDER .. " of A-Z a-z 0-9 _ -"
    end
    return nil
end

-- unverified-state:<folder> -> ok:<class> <decision> <setting> <reason>: what the policy says for this mod now, with no
-- side effect (no prompt is queued, nothing logged). For Mod Manager and dependents that want to show it.
function M.state(payload)
    if not E then return "err:internal unverified service not running" end
    local bad = checkFolder("unverified-state", payload)
    if bad then return bad end
    if payload:lower() == E.core:lower() then return "ok:verified run core-exempt core is never held back" end
    local j, why = M.judge(payload)
    if not j then return "ok:unknown run " .. (E.setting() or policy.DEFAULT) .. " " .. why end
    local setting = E.setting() or policy.DEFAULT
    local decision, reason = policy.decide(setting, j.class, answers[j.key])
    return "ok:" .. j.class .. " " .. decision .. " " .. setting .. " " .. reason
end

function M.op(payload)
    if not E then return "err:internal unverified service not running" end
    local bad = checkFolder("unverified-check", payload)
    if bad then return bad end
    if payload:lower() == E.core:lower() then return "ok:run core is never held back" end
    local j, why = M.judge(payload)
    if not j then
        if logged[payload] ~= why then
            logged[payload] = why
            info("UNVERIFIED %s cannot be judged (%s): it runs", payload, why)
        end
        return "ok:run " .. why .. " (cannot be judged)"
    end
    local setting = E.setting()
    local decision, reason = policy.decide(setting, j.class, answers[j.key])
    local note = j.class .. " " .. decision
    if logged[payload] ~= note then
        logged[payload] = note
        info("UNVERIFIED %s is %s for this game (made for %s %s, running %s %s): %s", payload, j.class,
            quote(j.game.version or "-"), quote(j.game.build or "-"), quote(j.running.version or "-"), quote(j.running.build or "-"),
            decision == "ask" and "asking the player" or (decision .. ", " .. reason))
    end
    if decision == "ask" then
        if not enqueue(j.key, { folder = payload, name = j.name, key = j.key, game = j.game, running = j.running }) then
            return "ok:hold too many mods are waiting to be asked; answer those first"
        end
        return "ok:wait " .. reason
    end
    return "ok:" .. decision .. " " .. reason
end

-- unverified-reset:<folder> -> ok:forgot <n> <folder>: forgets every remembered answer of that mod (any game build, the
-- folder matched case-insensitively), so the next unverified-check asks again. Nothing to forget: ok:forgot 0, no write.
function M.reset(payload)
    if not E then return "err:internal unverified service not running" end
    local bad = checkFolder("unverified-reset", payload)
    if bad then return bad end
    local want, n = payload:lower(), 0
    if want ~= E.core:lower() then
        local drop = {}
        for key in pairs(answers) do
            local folder = key:match("^(%S+) ")
            if folder and folder:lower() == want then drop[#drop + 1] = key end
        end
        for _, key in ipairs(drop) do answers[key] = nil; n = n + 1 end
        for f in pairs(logged) do if f:lower() == want then logged[f] = nil end end
        if n > 0 then
            info("UNVERIFIED %s: forgot %d remembered answer(s); it is asked again", payload, n)
            save()
        end
    end
    return "ok:forgot " .. n .. " " .. payload
end

function M.answerCount()
    local n = 0
    for _ in pairs(answers) do n = n + 1 end
    return n
end

-- Forgets every remembered answer. -> how many.
function M.forgetAll()
    if not E then return 0 end
    local n = M.answerCount()
    for key in pairs(answers) do answers[key] = nil end
    logged = {}
    if n > 0 then
        info("UNVERIFIED forgot all %d remembered answer(s)", n)
        save()
    end
    return n
end

-- The state of every answered or waiting mod, for Mod Manager (story 45): { { folder, key, answer, waiting } }.
function M.status()
    local out = {}
    for key, v in pairs(answers) do out[#out + 1] = { key = key, answer = v } end
    for _, key in ipairs(order) do out[#out + 1] = { key = key, waiting = true, folder = pending[key] and pending[key].folder } end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end

function M._state() return { answers = answers, pending = pending, order = order, shown = shown } end

return M
