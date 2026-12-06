-- Game update V8.3.3 story 44: the unverified-version policy, as a pure decision table (no engine calls, no files).
--
-- A mod is judged against the running game: "verified" (its mod.json game.version and game.build name the running
-- game), "opted-in" (another game, but game.unverified = "allow": the author vouches it keeps working), "unverified"
-- (another game, no opt-in) or "unknown" (the mod or the running game gives nothing to compare, so it cannot be judged).
-- The build is compared when both sides know it (Steam's appmanifest); otherwise the version (the title menu's footer),
-- the way Mod Manager's buildTip does. The player's setting then decides: "ask" (default), "allow" or "block".
--
-- classify(mod, running) -> "verified" | "opted-in" | "unverified" | "unknown"
-- decide(setting, class, answer) -> "run" | "hold" | "ask", reason
-- answerKey(folder, running) -> the key an Ask answer is remembered under (one per mod and game build)
-- parseAnswers(text) / encodeAnswers(map): the remembered answers' file format, bounded
local M = {}

M.SETTINGS = { ask = true, allow = true, block = true }
M.DEFAULT = "ask"
M.MAX_FILE = 16384
M.MAX_ANSWERS = 256

local function known(v) return type(v) == "string" and v ~= "" end

function M.classify(mod, running)
    if type(mod) ~= "table" or type(running) ~= "table" then return "unknown" end
    local differs
    if known(mod.build) and known(running.build) then differs = mod.build ~= running.build
    elseif known(mod.version) and known(running.version) then differs = mod.version ~= running.version
    else return "unknown" end
    if not differs then return "verified" end
    if mod.unverified == "allow" then return "opted-in" end
    return "unverified"
end

-- answer: "run" | "off" | nil (not asked yet); only read on ask + unverified.
function M.decide(setting, class, answer)
    if not M.SETTINGS[setting] then setting = M.DEFAULT end
    if class == "verified" then return "run", "verified for this game" end
    if class == "unknown" then return "run", "cannot be compared with this game" end
    if setting == "allow" then return "run", "setting: run on unverified game versions" end
    if setting == "block" then return "hold", "setting: only mods verified for this game run" end
    if class == "opted-in" then return "run", "the mod says it keeps working across game versions" end
    if answer == "run" then return "run", "you chose to run it on this game" end
    if answer == "off" then return "hold", "you chose to keep it off on this game" end
    return "ask", "not asked yet"
end

local function clean(s) return (tostring(s):gsub("[^%w%.%-_]", "")) end

function M.answerKey(folder, running)
    local g = "?"
    if type(running) == "table" then
        if known(running.build) then g = "b" .. running.build
        elseif known(running.version) then g = "v" .. running.version end
    end
    return clean(folder) .. " " .. clean(g)
end

-- One "<folder> <b|v game>=run|off" per line.
function M.parseAnswers(text)
    local out, n = {}, 0
    if type(text) ~= "string" or #text > M.MAX_FILE then return out, "unreadable answers file" end
    local bad
    for line in (text .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        if line ~= "" then
            local key, v = line:match("^([%w%.%-_]+ [bv][%w%.%-_]+)=(%a+)$")
            if key and (v == "run" or v == "off") and n < M.MAX_ANSWERS then
                if out[key] == nil then n = n + 1 end
                out[key] = v
            else bad = true end
        end
    end
    return out, bad and "some lines of the answers file were ignored" or nil
end

function M.encodeAnswers(map)
    local keys = {}
    for k, v in pairs(map) do
        if type(k) == "string" and k:match("^[%w%.%-_]+ [bv][%w%.%-_]+$") and (v == "run" or v == "off") then keys[#keys + 1] = k end
    end
    table.sort(keys)
    local lines = {}
    for i, k in ipairs(keys) do
        if i > M.MAX_ANSWERS then break end
        lines[#lines + 1] = k .. "=" .. map[k]
    end
    return table.concat(lines, "\n") .. (#lines > 0 and "\n" or "")
end

return M
