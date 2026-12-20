-- UI design system story 9 (CAP-1, feature ui.confirm): a confirm dialog. Exposed as core.ui.confirm:
--   open{ title = <string>, text = <string>, confirm = <string|nil>, cancel = <string|nil|false>, onConfirm = <function|nil>,
--         onCancel = <function|nil>, screen = <window|nil> } -> true
--   close()          closes the open confirm as a cancel (onCancel runs; the one-button form runs onConfirm)
--   isOpen() -> boolean
--
-- title and the button labels are 1 to 64 characters, text 1 to 400 characters, each plain UTF-8 (text may hold newlines; the
-- others are one line); confirm defaults to core's CONFIRM, cancel to CANCEL. One confirm at a time per Lua state: an
-- open while one is open is refused ("a confirm is already open") and the first is unchanged.
-- cancel = false (design language v1 story 42, for a dialog that only informs): the one-button form. Only the confirm
-- button is drawn (its label, e.g. CLOSE) and focused; the button, Enter or A, B or Escape, a click outside and `close`
-- all close it and run onConfirm once (onConfirm is optional then, onCancel is refused: it could never run); the hint bar
-- shows one entry, ESC (B) CLOSE. onConfirm is required in every other form.
--
-- The dialog is core's internal window "#confirm" (screen.lua SC._dialog, the tab reset confirm's layout): it opens in
-- screen's theme (the window's: its player setting or theme), else the player's Theme setting, else nightmare (CAP-8's
-- window order); over screen's window, or over the title menu. Focus starts on CANCEL. Enter or A presses the focused
-- button; B or Escape and a click outside cancel. onConfirm or onCancel runs once, after the close and focus's return,
-- on the game thread through C.callDependent (a throw logs one WARN). Look (theme.confirm): nightmare W_MainFrame_C's
-- worn-panel card on its scrim, the title ExtraBold 36 and the body SemiBold 22 centred, a centred row of the game's
-- buttons; Polar Night the flat card in its frame, title Bold 25 and body 18 left, story 8's standard buttons at the right,
-- and the key hints ENTER CHOOSE, ESC CANCEL. No danger variant (Design Notes decision 5).
local BASE = (...):gsub("%.ui%.confirm$", "")
local C = require(BASE .. ".ui.common")
local St = require(BASE .. ".ui.strings")
local SC = require(BASE .. ".ui.screen")

---@class Nucleus.Ui.ConfirmOpts
---@field title string 1 to 64 characters on one line
---@field text string 1 to 400 characters (newlines allowed)
---@field confirm string? confirm button label, 1 to 64 characters (default CONFIRM)
---@field cancel string|false|nil cancel button label, 1 to 64 characters (default CANCEL); false draws no cancel button (the one-button form)
---@field onConfirm fun()? called after the dialog closes on confirm; required unless `cancel = false` (then it runs on every close)
---@field onCancel fun()? called after the dialog closes on cancel (button, B/Escape, click outside, or `close`)
---@field screen table? window handle (screen.open's) to open over and take the theme from

---@class Nucleus.Ui.Confirm
local CF = {}
CF.ID = "#confirm"
CF.MAX_TITLE, CF.MAX_TEXT, CF.MAX_LABEL = 64, 400, 64
local OPEN_KEYS = { title = true, text = true, confirm = true, cancel = true, onConfirm = true, onCancel = true, screen = true }
local S = { opens = 0, confirms = 0, cancels = 0, throws = 0, refused = 0 }

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
local function pre(fn) return C.UI .. ".confirm." .. fn end

-- A text field: 1 to max characters of UTF-8, no control byte (newlines only where lines is true). Raises.
function CF._validText(v, p, what, max, lines)
    C.charText(v, p, what, max)
    local bad = lines and v:find("[%z\1-\9\11-\31\127]") or (not lines and v:find("[%z\1-\31\127]"))
    if bad then C.fail("%s: %s has a control byte%s", p, what, lines and " (plain text; newline is the one allowed)" or " (one line of plain text)") end
    return v
end

local function run(fn, what)
    if not fn then return end
    local ok, err = C.callDependent(fn)
    if not ok then
        S.throws = S.throws + 1
        C.warnOnce("confirm " .. what, "confirm %s: %s", what, firstLine(err))
    end
end

---Opens a confirm dialog; one at a time per mod (a second open raises).
---@param opts Nucleus.Ui.ConfirmOpts
---@param ... any no further arguments (extra ones raise)
---@return boolean ok always true
---@since 0.41.0
function CF.open(opts, ...)
    C.enter("confirm.open")
    local p = pre("open")
    if type(opts) ~= "table" then C.fail("%s: expected a table { title, text, confirm, cancel, onConfirm, onCancel, screen }, got %s", p, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", p, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not OPEN_KEYS[k] then C.fail("%s: unknown key %s (valid: cancel, confirm, onCancel, onConfirm, screen, text, title)", p, C.describe(k)) end
    end
    local title = CF._validText(opts.title, p, "title", CF.MAX_TITLE, false)
    local text = CF._validText(opts.text, p, "text", CF.MAX_TEXT, true)
    local okLabel = opts.confirm ~= nil and CF._validText(opts.confirm, p, "confirm", CF.MAX_LABEL, false) or St.core("confirm")
    local single = opts.cancel == false
    if opts.cancel ~= nil and not single and type(opts.cancel) ~= "string" then
        C.fail("%s: cancel must be a string of 1 to %d characters, nil or false, got %s", p, CF.MAX_LABEL, C.describe(opts.cancel))
    end
    local cancelLabel = false -- the one-button form: no label
    if not single then
        cancelLabel = opts.cancel ~= nil and CF._validText(opts.cancel, p, "cancel", CF.MAX_LABEL, false) or St.core("cancel")
    end
    if opts.onConfirm == nil and single then
        -- the one-button form: nothing to confirm, onConfirm may be left out
    elseif type(opts.onConfirm) ~= "function" then
        C.fail("%s: onConfirm must be a function, got %s", p, C.describe(opts.onConfirm))
    end
    if single and opts.onCancel ~= nil then C.fail("%s: onCancel can't be used with cancel = false (there is no cancel to run it)", p) end
    if opts.onCancel ~= nil and type(opts.onCancel) ~= "function" then C.fail("%s: onCancel must be a function or nil, got %s", p, C.describe(opts.onCancel)) end
    local rec = nil
    if opts.screen ~= nil then
        if type(opts.screen) ~= "table" or not C.windowOf[opts.screen] then
            C.fail("%s: screen must be a window handle (screen.open's) or nil, got %s", p, C.describe(opts.screen))
        end
        rec = C.windowOf[opts.screen]
        if not (rec.open and SC._widgetOf(rec)) then C.fail("%s: screen '%s' is not open", p, rec.id) end
    end
    if SC._dialogOpen(CF.ID) then
        S.refused = S.refused + 1
        C.fail("%s: a confirm is already open", p)
    end
    local name = rec and C.themeOfWindow(rec).name or nil
    local onConfirm, onCancel = opts.onConfirm, opts.onCancel
    S.opens = S.opens + 1
    SC._dialog(CF.ID, { title = title, body = text, ok = okLabel, cancel = cancelLabel, focus = single and "ok" or "cancel", theme = name,
        over = rec and rec.over or nil, pre = p,
        onOk = function() S.confirms = S.confirms + 1; run(onConfirm, "onConfirm") end,
        onCancel = function() S.cancels = S.cancels + 1; run(onCancel, "onCancel") end })
    return true
end

---Closes the open confirm as a cancel (`onCancel` runs); a one-button confirm (`cancel = false`) runs `onConfirm` instead.
---@param ... any no further arguments (extra ones raise)
---@since 0.41.0
function CF.close(...)
    C.enter("confirm.close")
    if select("#", ...) > 0 then C.fail("%s: expected 0 arguments, got %d", pre("close"), select("#", ...)) end
    if SC._dialogOpen(CF.ID) then SC._closeById(CF.ID, "close") end
end

---Whether a confirm dialog is open.
---@param ... any no further arguments (extra ones raise)
---@return boolean
---@since 0.41.0
function CF.isOpen(...)
    C.enter("confirm.isOpen")
    if select("#", ...) > 0 then C.fail("%s: expected 0 arguments, got %d", pre("isOpen"), select("#", ...)) end
    return SC._dialogOpen(CF.ID)
end

function CF.stats()
    local out = {}
    for k, v in pairs(S) do out[k] = v end
    return out
end
CF._S = S
return CF
