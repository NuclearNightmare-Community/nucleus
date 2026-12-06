-- Game update V8.3.3 story 44: the Ask prompt's content (pure; main.lua hands the result to core.ui.confirm, which draws it
-- in the Theme setting's look and gives KEEP IT OFF the focus). RUN IT is the confirm, KEEP IT OFF the cancel (Esc and a
-- click outside count as KEEP IT OFF too).
-- options(rec, core, onRun, onOff) -> the table for confirm.open; rec = { name, game = { version, build }, running = { version, build } }
local M = {}
M.TITLE = "UNVERIFIED MOD"
M.RUN, M.OFF = "RUN IT", "KEEP IT OFF"

local function s(v) return (tostring(v or "unknown"):sub(1, 40):gsub("[^%w%.%-_ ]", "?")) end
local function gameText(g)
    return s(g.version) .. (g.build and (" (build " .. s(g.build) .. ")") or "")
end

function M.options(rec, core, onRun, onOff)
    return {
        title = M.TITLE,
        text = s(rec.name) .. " was made for " .. gameText(rec.game or {}) .. ". You are running " .. gameText(rec.running or {})
            .. ". Nobody has verified it on this game, so it may not work.\n\nRun it anyway? Your answer is kept for this game version. Change the default in "
            .. s(core) .. "'s settings (Run mods on unverified game versions).",
        confirm = M.RUN, cancel = M.OFF, onConfirm = onRun, onCancel = onOff,
    }
end

return M
