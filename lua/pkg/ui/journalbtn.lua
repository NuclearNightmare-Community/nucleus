-- Release 15 polish story 5 (CAP-3): the look of a mod's button on the Journal is the game's own Hide minimap button's
-- (MapWidget.FieldMinimapButton, V8.3.8: flat slate faces, Alumni Sans SemiBold 16, 14 / 5 padding in all), in every theme, so
-- a button on the Journal (Waypoints' MARK ALL / CLEAR ALL) sits beside it as one set.
--   JB.get() -> snapshot            the last reading of the game's button, else theme.journalButton (the fallback)
--   JB.read(journal) -> snapshot | nil, why     one reading, every value checked (type, finite, range); nothing is kept
--   JB.sig(snapshot) -> string      what two snapshots are compared by
--   JB.wants(el) -> boolean         whether the Journal look draws that element
-- A snapshot is { face = { normal, hover, pressed }, label = colour, font = <face name>, size, pad = { l, t, r, b }, src }.
-- Read on each opened event of the Journal (the button exists then, not in the Journal's Construct); when the reading
-- differs from what the elements were drawn with, the Journal's buttons are drawn again. Nothing here keeps a UObject.
local BASE = (...):gsub("%.ui%.journalbtn$", "")
local C = require(BASE .. ".ui.common")
local J = require(BASE .. ".ui.journal")
local theme = require(BASE .. ".ui.theme")

local JB = {}
local IMAGE = 3 -- ESlateBrushDrawType::Image: the game's face is a flat colour, no outline
local cache = nil -- the last good reading
local applied = nil -- the signature the Journal's buttons were last drawn with
local watching = false

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
local function num(v, lo, hi)
    v = tonumber(v)
    if v == nil or v ~= v or v < lo or v > hi then return nil end
    return v
end
local function colour(c)
    if c == nil then return nil end
    local r, g, b, a = num(c.R, 0, 1), num(c.G, 0, 1), num(c.B, 0, 1), num(c.A, 0, 1)
    if not (r and g and b and a) then return nil end
    return { r = r, g = g, b = b, a = a }
end

local function copyOf(t) local o = {} for k, v in pairs(t) do o[k] = type(v) == "table" and copyOf(v) or v end return o end

-- The fallback as a snapshot (a copy: callers never touch theme's table).
local function fallback()
    local s = copyOf(theme.journalButton)
    s.src = "fallback"
    return s
end

local function colourKey(c) return string.format("%.3f,%.3f,%.3f,%.3f", c.r, c.g, c.b, c.a) end
function JB.sig(s)
    return table.concat({ colourKey(s.face.normal), colourKey(s.face.hover), colourKey(s.face.pressed), colourKey(s.label),
        s.font, tostring(s.size), s.pad.l, s.pad.t, s.pad.r, s.pad.b }, "|")
end

-- The label of the game's button: the first TextBlock below it (a Button holds one child).
local function labelOf(b)
    local w = b
    for _ = 1, 4 do
        local ok, n = pcall(function() return w:GetChildrenCount() end)
        if not (ok and n and n > 0) then return nil end
        local okC, c = pcall(function() return w:GetChildAt(0) end)
        if not (okC and C.valid(c)) then return nil end
        local okN, cn = pcall(function() return c:GetClass():GetFName():ToString() end)
        if okN and cn == "TextBlock" then return c end
        w = c
    end
    return nil
end

function JB.read(j)
    if not C.valid(j) then return nil, "no Journal" end
    local ok, res, why = pcall(function()
        local mw = j.MapWidget
        if not C.valid(mw) then return nil, "the Journal has no MapWidget" end
        local b = mw.FieldMinimapButton
        if not C.valid(b) then return nil, "the map has no Hide minimap button" end
        local st = b.WidgetStyle
        -- Release 15 polish story 8: under Polar Night the button is drawn as C9 by look.lua (outlined brushes, not flat images),
        -- and it may already be when this reads; then the faces and the label colour are the last good reading's (they only
        -- matter in the game's own look, and that reading was taken from an unstyled button), the size and padding as ever
        local face, kept = {}, nil
        for k, name in pairs({ normal = "Normal", hover = "Hovered", pressed = "Pressed" }) do
            local br = st[name]
            local c
            if num(br.DrawAs, 0, 8) == IMAGE then
                c = colour(br.TintColor.SpecifiedColor)
                if not c then return nil, name .. " tint is unreadable" end
            else
                kept = kept or JB.get()
                c = kept.face[k]
            end
            face[k] = c
        end
        local pd = st.NormalPadding
        local pad = { l = num(pd.Left, 0, 40), t = num(pd.Top, 0, 40), r = num(pd.Right, 0, 40), b = num(pd.Bottom, 0, 40) }
        if not (pad.l and pad.t and pad.r and pad.b) then return nil, "padding is unreadable" end
        local tb = labelOf(b)
        if not tb then return nil, "its label isn't found" end
        local label = kept and kept.label or colour(tb.ColorAndOpacity.SpecifiedColor)
        local size = num(tb.Font.Size, 4, 64)
        local fname = tb.Font.FontObject:GetFName():ToString()
        local fface = type(fname) == "string" and fname:match("^AlumniSans%-([%w]+)_Font$")
        if not (label and size and fface) then return nil, "its label's font or colour is unreadable" end
        -- the label's own slot in the button adds to the style's padding (the game's: 10 / 3 plus 4 / 2, drawn 18 x 7 wider
        -- than the text); a slot that can't be read adds nothing
        local okS, sp = pcall(function() return tb.Slot.Padding end)
        if okS and sp ~= nil then
            local l, t, r, bt = num(sp.Left, 0, 40), num(sp.Top, 0, 40), num(sp.Right, 0, 40), num(sp.Bottom, 0, 40)
            if l and t and r and bt then pad = { l = pad.l + l, t = pad.t + t, r = pad.r + r, b = pad.b + bt } end
        end
        return { face = face, label = label, font = fface, size = size, pad = pad, src = "game" }
    end)
    if not ok then return nil, firstLine(res) end
    return res, why
end

function JB.get()
    return cache or fallback()
end

-- Draws the Journal's buttons again after a reading that changed their look. X: text.lua's module.
local function redraw(X)
    for _, el in ipairs(C.order) do
        if el.kind == "button" and C.hostOf(el) == "journal" and X._rethemeEl then
            local ok, err = pcall(X._rethemeEl, el)
            if not ok then C.warnOnce("journalbtn redraw", "journal button '%s': drawing it again failed: %s", tostring(el.id), firstLine(err)) end
        end
    end
end

local function onJournal(X)
    return function(j, info)
        if info.event ~= "opened" then return end
        local snap, why = JB.read(j)
        if snap then
            cache = snap
        else
            C.warnOnce("journalbtn read", "the Journal's Hide minimap button can't be read (%s); a button there keeps %s",
                tostring(why), cache and "its last reading" or "the built-in look")
        end
        local now = JB.sig(JB.get())
        if applied ~= nil and applied ~= now then
            applied = now
            redraw(X)
        end
        applied = now
    end
end

-- Registers the reading on the Journal's opened event (once). X: text.lua's module, for the redraw.
function JB.watch(X)
    if watching then return end
    J._watch(onJournal(X))
    watching = true -- only once registered: a failed registration is tried again by the next draw
end

-- Records what the buttons are drawn with now (the redraw compares a later reading against it).
function JB.noteApplied() applied = JB.sig(JB.get()) end

-- A button the Journal look draws: labelled, on the Journal, the theme's own face, not dimmed, selected or hover-less.
function JB.wants(el)
    if el.kind ~= "button" or el.dimmed or el.selected or el.label == nil or el.label == "" then return false end
    if not (el.style and el.style.autoFace) or el.style.hoverNone then return false end
    return C.hostOf(el) == "journal"
end

function JB._reset() cache, applied, watching = nil, nil, false end
return JB
