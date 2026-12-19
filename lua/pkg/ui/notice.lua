-- Core story 59 (core 0.37.0, feature ui.notice): a notice bar, a status line in a slot of fixed height. Exposed as
-- core.ui.notice:
--   create{ id = <string>, place = <intent|nil>, level = "info" | "warn" | "error" | nil, text = <string|nil>,
--           action = { label = <string>, onClick = fn(handle) } | nil, width = <integer|nil> } -> handle
--   set(handle, { level?, text?, action? })   only the keys given change; action = false removes the button; {} raises
--   setVisible(handle, visible)   remove(handle)   isShown(handle) -> boolean
--
-- level defaults to "info"; text is 0 to 160 bytes of UTF-8 without control bytes (nil is ""); an action's label is 1
-- to 32 bytes; width is an integer from 160 to 3840 canvas units. place must name a host with a cursor (menu, screen,
-- journal; any intent) or a panel there, never a row or a list: a notice without place (the default is the HUD) raises
-- the cursor-host error.
--
-- Size: theme.notice.height (40) high whatever its content: text, level and action changes never change its height. Its
-- width is width when given (then nothing changes it either), else the hug of its content, at least
-- theme.notice.minWidth (320). The text is one line, cut with an ellipsis where the width ends. The text "" with no
-- action keeps the slot: it takes its space and draws nothing (no background, no icon). setVisible(false) collapses it.
--
-- Look per level (theme.notice.levels): the background, the text and icon tint, and core's icon (info, warning, error;
-- 24 units, so colour isn't the only signal). The action is a core game-look button at the notice's right (an internal
-- button element "#notice:<id>", the notice's only child): a click, or A / Enter on it in a window, runs onClick(handle)
-- through C.callDependent; a throw logs one WARN per notice. In a window the button is a focus line of its own, in
-- creation order with the other elements (focus.lua).
--
-- The widget is WBP_<Core>Notice (SizeBox "Frame" -> Border "Background" -> HorizontalBox "Box" -> [Image "Icon",
-- TextBlock "Text" (fill, ellipsis), HorizontalBox "Action"]): Lua draws everything through the UMG widgets' own
-- functions; an icon texture not cached yet inside a hook is drawn on the next UI tick.
local BASE = (...):gsub("%.ui%.notice$", "")
local C = require(BASE .. ".ui.common")
local H = require(BASE .. ".ui.hud")
local P = require(BASE .. ".ui.place")
local X = require(BASE .. ".ui.text")
local A = require(BASE .. ".ui.assets")
local B = require(BASE .. ".ui.button")
local theme = require(BASE .. ".ui.theme")
local HL = require(BASE .. ".ui.help")

---@class Nucleus.Ui.NoticeAction
---@field label string 1 to 32 bytes
---@field onClick fun(handle: table) called on a click

---@class Nucleus.Ui.NoticeOpts
---@field id string unique per mod
---@field place table? placement intent on a host with a cursor or in a panel; default top-left
---@field level "info"|"warn"|"error"? default info
---@field text string? one line, 0 to 160 bytes of UTF-8 (default empty)
---@field action Nucleus.Ui.NoticeAction? a button at the notice's right
---@field width integer? 160..3840 canvas units (default: hug the content)

---@class Nucleus.Ui.NoticeChanges
---@field level "info"|"warn"|"error"?
---@field text string?
---@field action (Nucleus.Ui.NoticeAction|false)? false removes the button

---@class Nucleus.Ui.Notice
local N = {}
N.TEXT_MAX, N.LABEL_MAX = 160, 32
N.WIDTH_MIN, N.WIDTH_MAX = 160, 3840
local CREATE_KEYS = { id = true, place = true, level = true, text = true, action = true, width = true }
local SET_KEYS = { level = true, text = true, action = true }
local ACTION_KEYS = { label = true, onClick = true }
local LEVEL_LIST = table.concat(theme.notice.levelNames, ", ")
local S = { builds = 0, applies = 0, clicks = 0, throws = 0, iconsPending = 0 }

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
local function pre(fn) return C.UI .. ".notice." .. fn end

-- ---------------------------------------------------------------- validation (pure)

local function hasControl(s) return s:find("[%z\1-\31\127]") ~= nil end

function N._validLevel(v, p)
    if v == nil then return "info" end
    if type(v) ~= "string" or not theme.notice.levels[v] then C.fail("%s: unknown level %s (valid: %s)", p, C.describe(v), LEVEL_LIST) end
    return v
end
function N._validText(v, p)
    if v == nil then return "" end
    if type(v) ~= "string" then C.fail("%s: text must be a string or nil, got %s", p, C.describe(v)) end
    if #v > N.TEXT_MAX then C.fail("%s: text is %d bytes, at most %d", p, #v, N.TEXT_MAX) end
    if hasControl(v) then C.fail("%s: text has a control byte (one line of plain text)", p) end
    if not utf8.len(v) then C.fail("%s: text is not valid UTF-8", p) end
    return v
end
-- action -> { label, onClick }, nil (none) or false (set only: remove the button). Raises.
function N._validAction(v, p, allowFalse)
    if v == nil then return nil end
    if v == false and allowFalse then return false end
    if type(v) ~= "table" then
        C.fail("%s: action must be a table { label, onClick }%s, got %s", p, allowFalse and ", false or nil" or " or nil", C.describe(v))
    end
    for k in pairs(v) do
        if not ACTION_KEYS[k] then C.fail("%s: unknown key %s in action (valid: label, onClick)", p, C.describe(k)) end
    end
    local l = v.label
    if type(l) ~= "string" then C.fail("%s: action.label must be a string, got %s", p, C.describe(l)) end
    if #l < 1 or #l > N.LABEL_MAX then C.fail("%s: action.label is %d bytes, 1 to %d allowed", p, #l, N.LABEL_MAX) end
    if hasControl(l) then C.fail("%s: action.label has a control byte", p) end
    if not utf8.len(l) then C.fail("%s: action.label is not valid UTF-8", p) end
    if type(v.onClick) ~= "function" then C.fail("%s: action.onClick must be a function, got %s", p, C.describe(v.onClick)) end
    return { label = l, onClick = v.onClick }
end
function N._validWidth(v, p)
    if v == nil then return nil end
    if math.type(v) ~= "integer" or v < N.WIDTH_MIN or v > N.WIDTH_MAX then
        C.fail("%s: width must be an integer from %d to %d or nil, got %s", p, N.WIDTH_MIN, N.WIDTH_MAX, C.describe(v))
    end
    return v
end

-- What a notice draws (pure): background, tint, icon key (nil: none) and whether it is the empty slot.
function N._lookOf(el)
    local tt = X._themeOf(el) -- UI design system story 1: the notice's theme (its banner colours)
    local lv = tt.notice.levels[el.level] or tt.notice.levels.info
    local empty = el.text == "" and el.action == nil
    if empty then return tt.background.none, lv.ink, nil, true end
    return lv.bg, lv.ink, lv.icon, false
end

-- ---------------------------------------------------------------- the widget

local function rgba(c) return { R = c.r, G = c.g, B = c.b, A = c.a } end

-- Design language story 2 (CAP-16): the width in units the banner's text wraps in: the window's inner width (its measured
-- one once fitted, else the card's design size less its padding) less the notice's paddings, icon and gap, and a button's
-- room. Pure given the window record; an estimate (HL.fit is conservative on purpose), the Frame's clip is the guard.
function N._bannerTextWidth(el, tt)
    local host = type(el.place) == "table" and el.place.host or nil
    local rec = type(host) == "string" and host:sub(1, 7) == "screen#" and C.windows[host:sub(8)] or nil
    local wt = tt.window
    local inner = rec and rec.card and tonumber(rec.card.innerW)
    if not (inner and inner > 0) then
        local dw = (rec and type(rec.size) == "table" and tonumber(rec.size.w)) or (type(tt.panel) == "table" and tonumber(tt.panel.w)) or 1000
        inner = dw - 2 * ((type(wt) == "table" and tonumber(wt.padding)) or 0)
    end
    local th = tt.notice
    local w = inner - 2 * th.padX - th.icon - th.gap - (el.action and 160 or 0)
    return math.max(w, 80)
end

-- What a notice shows as its text (pure): in a panel's banner area at most tt.zone.bannerLines lines, the last ending
-- "...more" when it is cut; elsewhere the text as it is (one line, the TextBlock's ellipsis).
function N._shownText(el, tt, banner)
    if not banner then return el.text end
    if type(el.text) ~= "string" then return "" end
    return HL.fit(el.text, tt.zone.bannerLines, N._bannerTextWidth(el, tt), tt.notice.font.size, tt.zone.bannerMore)
end

-- Draws el on its live widget w (only what changed since the last draw on this widget).
local function apply(el, w, fresh)
    local addr = w:GetAddress()
    if fresh or el.drawnOn ~= addr then el.drawn, el.drawnOn = {}, addr end
    local d = el.drawn
    local tt = X._themeOf(el)
    local th = tt.notice
    local bg, ink, icon, empty = N._lookOf(el)
    S.applies = S.applies + 1
    -- UI design system story 3: in a panel's banner area the notice spans the card's inner width (its box slot fills;
    -- width and the hug's minimum don't apply there)
    local banner = not el.panel and type(el.place) == "table" and el.place.area == "banner"
    local wkey = banner and -1 or (el.width or 0)
    -- design language story 2: the banner's height is fixed (bannerLines lines of its text plus padding), whatever the text
    local hkey = banner and tt.zone.bannerH or th.height
    if d.height ~= hkey then
        C.count(); w.Frame:SetHeightOverride(hkey)
        pcall(function() C.count(); w.Frame:SetClipping(banner and 1 or 0) end) -- ClipToBounds: a fourth line never shows
        d.height = hkey
    end
    if d.wrap ~= banner then
        pcall(function()
            C.count(); w.Text:SetAutoWrapText(banner)
            C.count(); w.Text:SetJustification(0)
        end)
        d.wrap = banner
    end
    if d.width ~= wkey then
        local f = w.Frame
        if el.width and not banner then
            C.count(); f:SetWidthOverride(el.width)
        else
            C.count(); f:ClearWidthOverride()
            C.count(); f:SetMinDesiredWidth(banner and 0 or th.minWidth)
        end
        d.width = wkey
    end
    local bgKey = string.format("%.4f,%.4f,%.4f,%.4f", bg.r, bg.g, bg.b, bg.a)
    if d.bg ~= bgKey then
        C.count(); w.Background:SetBrushColor(rgba(bg))
        d.bg = bgKey
    end
    -- the theme's padding, apart from the colour (warn's background is the same in both themes)
    if d.pad ~= tt.name then
        C.count(); w.Background:SetPadding({ Left = th.padX, Top = 0, Right = th.padX, Bottom = 0 })
        d.pad = tt.name
    end
    -- the icon: hidden (its space kept) in the empty slot; a texture not cached inside a hook waits for the UI tick
    local iconKey = empty and "none" or (icon .. "@" .. el.level)
    if d.icon ~= iconKey then
        if empty then
            C.count(); w.Icon:SetVisibility(C.VIS.Hidden)
            d.icon = iconKey
            el.iconPending = nil
        else
            local tex = A.get("tex:" .. icon)
            if tex then
                C.count(); w.Icon:SetBrushFromTexture(tex, false)
                -- the brush's own tint white (the generated placeholder brush is transparent); the level's tint is the
                -- image's colour
                if not d.brushTint then
                    C.count(); w.Icon:SetBrushTintColor({ SpecifiedColor = rgba(tt.white), ColorUseRule = 0 })
                    d.brushTint = true
                end
                C.count(); w.Icon:SetColorAndOpacity(rgba(ink))
                C.count(); w.Icon:SetVisibility(C.VIS.HitTestInvisible)
                d.icon = iconKey
                el.iconPending = nil
            else
                C.count(); w.Icon:SetVisibility(C.VIS.Hidden)
                if not el.iconPending then S.iconsPending = S.iconsPending + 1 end
                el.iconPending = true
            end
        end
    end
    local shown = N._shownText(el, tt, banner)
    if d.text ~= shown then
        C.count(); w.Text:SetText(FText(shown))
        d.text = shown
    end
    local inkKey = string.format("%.4f,%.4f,%.4f", ink.r, ink.g, ink.b)
    if d.ink ~= inkKey then
        C.count(); w.Text:SetColorAndOpacity({ SpecifiedColor = rgba(ink), ColorUseRule = 0 })
        d.ink = inkKey
    end
    if d.font ~= tt.name then
        local f = th.font
        local font = A.get("font:" .. f.font)
        if font then
            C.count(); w.Text:SetFont({ FontObject = font, Size = f.size, TypefaceFontName = FName("Default"), LetterSpacing = 0 })
            d.font = tt.name
        end
    end
    local act = el.action ~= nil
    if d.act ~= act then
        C.count(); w.Action:SetVisibility(act and C.VIS.SelfHitTestInvisible or C.VIS.Collapsed)
        -- the gap between the text and the button only while there is one
        pcall(function() C.count(); w.Action.Slot:SetPadding({ Left = act and th.gap or 0, Top = 0, Right = 0, Bottom = 0 }) end)
        d.act = act
    end
    if d.iconGap ~= tt.name then
        pcall(function() C.count(); w.Icon.Slot:SetPadding({ Left = 0, Top = 0, Right = th.gap, Bottom = 0 }) end)
        d.iconGap = tt.name
    end
end

local function draw(el)
    local w = X._liveWidget(el)
    if not w then return end
    local ok, err = pcall(apply, el, w, false)
    if not ok then C.warnOnce("notice draw:" .. el.id, "notice '%s': drawing it failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(err)) end
end

X.KIND.notice = {
    pkg = C.NOTICE_PKG, short = C.NOTICE_SHORT, cls = C.NOTICE_CLASS,
    content = function(el, w, fresh)
        local ok, err = pcall(apply, el, w, fresh)
        if not ok then C.warnOnce("notice draw:" .. el.id, "notice '%s': drawing it failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(err)) end
    end,
    style = function() end, -- the look is the level's (content)
    removed = function(el) B._internal["#notice:" .. el.id] = nil end,
}

-- ---------------------------------------------------------------- the action button (an internal button element)

local function chainVisible(el)
    local n = 0
    while el and n < 4 do
        if not el.visible then return false end
        el, n = el.panel, n + 1
    end
    return true
end

local function btnOf(el) return el.btnId and C.els[el.btnId] or nil end

-- The click: onClick(handle) through C.callDependent, one WARN per notice on a throw.
local function clickFn(el)
    return function()
        local cur = C.els[el.id]
        if cur ~= el or el.removed or not el.action then return end
        local btn = btnOf(el)
        if not (btn and chainVisible(btn)) then return end
        S.clicks = S.clicks + 1
        el.clicks = (el.clicks or 0) + 1
        local ok, err = C.callDependent(el.action.onClick, el.handle)
        if not ok then
            S.throws = S.throws + 1
            if not el.warnedClick then
                el.warnedClick = true
                C.log.warn("notice '%s' onClick: %s", el.id, firstLine(err))
            end
        end
    end
end

-- The button for el.action (made at the first action; hidden while there is none), its label kept current.
local function syncButton(el)
    local btn = btnOf(el)
    if el.action then
        if not btn then
            local bid = "#notice:" .. el.id
            btn = X._new("button", bid, { label = el.action.label, style = X.resolveStyle(nil, "button"), onClick = function() end,
                enabled = true, iconSize = { w = theme.iconSize, h = theme.iconSize }, dimmed = false, noticeAction = true }, { panelEl = el })
            el.btnId = bid
            B._internal[bid] = clickFn(el)
            B._ensureHook()
        else
            if btn.label ~= el.action.label then B.setLabel(btn.handle, el.action.label) end
        end
        if not btn.visible then X._setVisible(btn, true) end
    elseif btn and btn.visible then
        X._setVisible(btn, false)
    end
end

-- ---------------------------------------------------------------- the UI tick: an icon that waited for the cache

H._host{ poll = function() end, reset = function() end, dispatch = function()
    if X._inHook() then return nil end
    for _, el in ipairs(C.order) do
        if el.kind == "notice" and not el.removed and el.iconPending then draw(el) end
    end
    return nil
end }

-- ---------------------------------------------------------------- public

local function notice(h, fn) return C.element(h, "notice." .. fn, "notice") end
local function argc(fn, want, n, what)
    if n ~= want then C.fail("%s: expected %d argument%s (%s), got %d", pre(fn), want, want == 1 and "" or "s", what, n) end
end

---Creates a notice bar (a status line of fixed height), or updates the one with the same id.
---@param opts Nucleus.Ui.NoticeOpts
---@param ... any no further arguments (extra ones raise)
---@return table handle notice handle
---@since 0.37.0
function N.create(opts, ...)
    C.enter("notice.create")
    local p = pre("create")
    if type(opts) ~= "table" then C.fail("%s: expected a table { id, place, level, text, action, width }, got %s", p, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", p, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not CREATE_KEYS[k] then C.fail("%s: unknown key %s (valid: action, id, level, place, text, width)", p, C.describe(k)) end
    end
    local id = X._validId(opts.id, "notice.create")
    local level = N._validLevel(opts.level, p)
    local text = N._validText(opts.text, p)
    local action = N._validAction(opts.action, p, false)
    local width = N._validWidth(opts.width, p)
    if opts.place ~= nil and type(opts.place) ~= "table" then C.fail("%s: place must be a table or nil, got %s", p, C.describe(opts.place)) end
    local intent = opts.place or { corner = "top-left" }
    local place = P.validate(intent)
    if place.panelEl and place.panelEl.kind ~= "panel" then
        C.fail("%s: a notice goes on a host or in a panel, not in %s", p, C.ARTICLE[place.panelEl.kind] or place.panelEl.kind)
    end
    local el = X._existing(id, "notice", "notice.create")
    if place.panelEl then
        if not (el and el.panel == place.panelEl) then X._checkJoin(place.panelEl, "notice", "notice.create") end
    else X.checkHost("notice", place.host, "notice.create") end
    A.ensureLoadMapHook()
    if el then
        el.level, el.text, el.action, el.width = level, text, action, width
        syncButton(el)
        draw(el)
        P.place(el.handle, intent)
        X._resized(el)
        return el.handle
    end
    el = X._new("notice", id, { level = level, text = text, action = action, width = width, children = {},
        layout = "horizontal", gap = "none", gapUnits = 0, style = X.resolveStyle(nil, "text") }, place)
    syncButton(el)
    return el.handle
end

---Changes level, text and/or action (only the keys given; an empty table raises).
---@param h table notice handle
---@param ... any one argument: the changes
---@overload fun(h: table, changes: Nucleus.Ui.NoticeChanges)
---@since 0.37.0
function N.set(h, ...)
    C.enter("notice.set")
    local el = notice(h, "set")
    argc("set", 2, 1 + select("#", ...), "handle, changes")
    local ch = (...)
    local p = pre("set")
    if type(ch) ~= "table" then C.fail("%s: changes must be a table { level, text, action }, got %s", p, C.describe(ch)) end
    if next(ch) == nil then C.fail("%s: changes is empty (give level, text or action)", p) end
    for k in pairs(ch) do
        if not SET_KEYS[k] then C.fail("%s: unknown key %s (valid: action, level, text)", p, C.describe(k)) end
    end
    local level = ch.level ~= nil and N._validLevel(ch.level, p) or el.level
    local text = ch.text ~= nil and N._validText(ch.text, p) or el.text
    local action = el.action
    if ch.action ~= nil then
        local a = N._validAction(ch.action, p, true)
        action = a or nil
    end
    el.level, el.text, el.action = level, text, action
    syncButton(el)
    draw(el)
    X._resized(el)
end

---Shows or hides the notice (hidden: collapsed).
---@param h table notice handle
---@param ... any one argument: visible (boolean)
---@overload fun(h: table, visible: boolean)
---@since 0.37.0
function N.setVisible(h, ...)
    C.enter("notice.setVisible")
    local el = notice(h, "setVisible")
    argc("setVisible", 2, 1 + select("#", ...), "handle, visible")
    local v = (...)
    if type(v) ~= "boolean" then C.fail("%s: visible must be a boolean, got %s", pre("setVisible"), C.describe(v)) end
    X._setVisible(el, v)
end

---Removes the notice (idempotent).
---@param h table notice handle
---@param ... any no further arguments (extra ones raise)
---@since 0.37.0
function N.remove(h, ...)
    C.enter("notice.remove")
    argc("remove", 1, 1 + select("#", ...), "handle")
    if type(h) == "table" and C.removedHandle[h] then return end -- idempotent
    local el = notice(h, "remove")
    X._remove(el)
end

---Whether the notice is drawn now.
---@param h table notice handle
---@param ... any no further arguments (extra ones raise)
---@return boolean
---@since 0.37.0
function N.isShown(h, ...)
    C.enter("notice.isShown")
    local el = notice(h, "isShown")
    argc("isShown", 1, 1 + select("#", ...), "handle")
    return X._shown(el)
end

function N.stats()
    local out = {}
    for k, v in pairs(S) do out[k] = v end
    return out
end
N._S, N._apply = S, apply
return N
