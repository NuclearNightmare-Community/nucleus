-- UI design system story 9 (CAP-1, feature ui.badge): status badges. Exposed as core.ui.badge:
--   create{ id = <string>, text = <string>, level = "neutral" | "info" | "warn" | "error" | "off" | nil, place = <intent|nil> }
--     -> handle
--   set(handle, text[, level])     setVisible(handle, visible)     remove(handle)     isShown(handle) -> boolean
--
-- text is 1 to 32 characters of plain UTF-8 on one line (shown in the theme's badge role: upper case); level defaults to
-- neutral. The look per level is theme.badge.levels[level] = { ink, border, fill }: Polar Night the board's table (a fill in
-- a 1-unit frame), nightmare derived from the game's banner inks (no fill, a 1-unit outline in the ink; the game has no
-- badge: Design Notes decision 3). place: any host or container, as text. The widget is WBP_<Core>Badge (Border
-- "Background" -> TextBlock "Text"; its brush through SetBadgeLook).
local BASE = (...):gsub("%.ui%.badge$", "")
local C = require(BASE .. ".ui.common")
local P = require(BASE .. ".ui.place")
local X = require(BASE .. ".ui.text")
local A = require(BASE .. ".ui.assets")
local theme = require(BASE .. ".ui.theme")

---@class Nucleus.Ui.BadgeOpts
---@field id string unique per mod
---@field text string 1 to 32 characters on one line (drawn upper case)
---@field level "neutral"|"info"|"warn"|"error"|"off"? default neutral
---@field place table? placement intent (see core.ui.place); default top-right

---@class Nucleus.Ui.Badge
local BG = {}
BG.MAX_TEXT = 32
local CREATE_KEYS = { id = true, text = true, level = true, place = true }
local LEVEL_LIST = table.concat(theme.themes.nightmare.badge.levelNames, ", ")
local S = { applies = 0 }

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
local function pre(fn) return C.UI .. ".badge." .. fn end

function BG._validText(v, p)
    C.charText(v, p, "text", BG.MAX_TEXT)
    if v:find("[%z\1-\31\127]") then C.fail("%s: text has a control byte (one line of plain text)", p) end
    return v
end
function BG._validLevel(v, p)
    if v == nil then return "neutral" end
    if type(v) ~= "string" or not theme.themes.nightmare.badge.levels[v] then C.fail("%s: unknown level %s (valid: %s)", p, C.describe(v), LEVEL_LIST) end
    return v
end
-- What a badge draws (pure): the role, the level's colours, the text as shown.
function BG._lookOf(el)
    local b = X._themeOf(el).badge
    local lv = b.levels[el.level] or b.levels.neutral
    local t = b.font.case == "upper" and el.text:upper() or el.text
    return b, lv, t
end

local function apply(el, w, fresh)
    if fresh then el.drawn = nil end
    local b, lv, t = BG._lookOf(el)
    S.applies = S.applies + 1
    local key = X._themeOf(el).name .. "|" .. el.level .. "|" .. t
    if el.drawn == key then return end
    local f, o, ink, r = lv.fill, lv.border, lv.ink, b.font
    X._setter("SetBadgeLook", function() C.count(); w:SetBadgeLook(f.r, f.g, f.b, f.a, o.r, o.g, o.b, o.a, b.outlineW) end)
    C.count(); w.Background:SetPadding({ Left = b.padX, Top = b.padY, Right = b.padX, Bottom = b.padY })
    C.count(); w.Text:SetText(FText(t))
    C.count(); w.Text:SetColorAndOpacity({ SpecifiedColor = { R = ink.r, G = ink.g, B = ink.b, A = ink.a }, ColorUseRule = 0 })
    local font = A.get("font:" .. r.font)
    if font then
        C.count(); w.Text:SetFont({ FontObject = font, Size = r.size, TypefaceFontName = FName("Default"), LetterSpacing = r.tracking })
        el.drawn = key
    else
        X._laterAlso(el, function(e, ww) e.drawn = nil apply(e, ww, false) end)
    end
end
local function draw(el)
    local w = X._liveWidget(el)
    if not w then return end
    local ok, err = pcall(apply, el, w, false)
    if not ok then C.warnOnce("badge draw:" .. el.id, "badge '%s': drawing it failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(err)) end
end

X.KIND.badge = {
    pkg = C.BADGE_PKG, short = C.BADGE_SHORT, cls = C.BADGE_CLASS,
    content = function(el, w, fresh)
        local ok, err = pcall(apply, el, w, fresh)
        if not ok then C.warnOnce("badge draw:" .. el.id, "badge '%s': drawing it failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(err)) end
    end,
    style = function() end,
}

local function badge(h, fn) return C.element(h, "badge." .. fn, "badge") end

---Creates a status badge, or updates the one with the same id.
---@param opts Nucleus.Ui.BadgeOpts
---@param ... any no further arguments (extra ones raise)
---@return table handle badge handle
---@since 0.41.0
function BG.create(opts, ...)
    C.enter("badge.create")
    local p = pre("create")
    if type(opts) ~= "table" then C.fail("%s: expected a table { id, text, level, place }, got %s", p, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", p, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not CREATE_KEYS[k] then C.fail("%s: unknown key %s (valid: id, level, place, text)", p, C.describe(k)) end
    end
    local id = X._validId(opts.id, "badge.create")
    local text = BG._validText(opts.text, p)
    local level = BG._validLevel(opts.level, p)
    if opts.place ~= nil and type(opts.place) ~= "table" then C.fail("%s: place must be a table or nil, got %s", p, C.describe(opts.place)) end
    local intent = opts.place or { corner = "top-right" }
    local place = P.validate(intent)
    local el = X._existing(id, "badge", "badge.create")
    if place.panelEl then
        if not (el and el.panel == place.panelEl) then X._checkJoin(place.panelEl, "badge", "badge.create") end
    end
    A.ensureLoadMapHook()
    if el then
        el.text, el.level = text, level
        draw(el)
        P.place(el.handle, intent)
        X._resized(el)
        return el.handle
    end
    el = X._new("badge", id, { text = text, level = level, style = X.resolveStyle(nil) }, place)
    return el.handle
end

---Changes the text and optionally the level (left out: the level stays).
---@param h table badge handle
---@param ... any the text, then an optional level
---@overload fun(h: table, text: string, level?: "neutral"|"info"|"warn"|"error"|"off")
---@since 0.41.0
function BG.set(h, ...)
    C.enter("badge.set")
    local el = badge(h, "set")
    local n = 1 + select("#", ...)
    if n ~= 2 and n ~= 3 then C.fail("%s: expected 2 or 3 arguments (handle, text[, level]), got %d", pre("set"), n) end
    local text = BG._validText((...), pre("set"))
    local level = select(2, ...) ~= nil and BG._validLevel(select(2, ...), pre("set")) or el.level
    if text == el.text and level == el.level then return end
    el.text, el.level = text, level
    draw(el)
    X._resized(el)
end

---Shows or hides the badge.
---@param h table badge handle
---@param ... any one argument: visible (boolean)
---@overload fun(h: table, visible: boolean)
---@since 0.41.0
function BG.setVisible(h, ...)
    C.enter("badge.setVisible")
    local el = badge(h, "setVisible")
    local n = 1 + select("#", ...)
    if n ~= 2 then C.fail("%s: expected 2 arguments (handle, visible), got %d", pre("setVisible"), n) end
    local v = (...)
    if type(v) ~= "boolean" then C.fail("%s: visible must be a boolean, got %s", pre("setVisible"), C.describe(v)) end
    X._setVisible(el, v)
end

---Removes the badge (idempotent).
---@param h table badge handle
---@param ... any no further arguments (extra ones raise)
---@since 0.41.0
function BG.remove(h, ...)
    C.enter("badge.remove")
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (handle), got %d", pre("remove"), 1 + select("#", ...)) end
    if type(h) == "table" and C.removedHandle[h] then return end -- idempotent
    X._remove(badge(h, "remove"))
end

---Whether the badge is drawn now.
---@param h table badge handle
---@param ... any no further arguments (extra ones raise)
---@return boolean
---@since 0.41.0
function BG.isShown(h, ...)
    C.enter("badge.isShown")
    local el = badge(h, "isShown")
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (handle), got %d", pre("isShown"), 1 + select("#", ...)) end
    return X._shown(el)
end

function BG.stats() return { applies = S.applies } end
BG._apply = apply
return BG
