-- Core story 55 (core 0.36.0, feature ui.hints): a window's key-hint bar. Exposed as core.ui.hints:
--   create{ id = <string>, place = { screen = <window> }, items = { { key, label, onClick = fn|nil }, ... 0 to 8 },
--           back = <boolean|nil> } -> handle
--   set(handle, items)     the items again (the same rules)
-- UI design system story 19: an item may carry disabled = true (a boolean or nil): its label draws in the theme's
-- hints.disabledInk and its glyph at hints.disabledGlyphA of its opacity, it is not clickable (no face, hit-test
-- invisible) and its onClick never runs. Core does not handle keys for items: the dependent ignores the key itself
-- while the item is disabled and calls set again when that changes.
-- UI design system story 39 (core 0.56.0), story 49: an item may carry kb = a key name or up to 3 keys joined by "+" (a string or
-- nil; any case): "del", "f5", "k", "shift+del", "ctrl+shift+k". While the keyboard is the current device its label shows
-- those keys as Kenney's key glyphs side by side (as lbrb shows Q and E), instead of the item's pad glyph; with the pad
-- current the pad glyph shows. The key names (theme.keyGlyphs, README "Key names"): a-z, 0-9, f1-f12, arrow_up/down/
-- left/right, alt, ctrl, shift, tab, space, enter, return, escape, backspace, delete, insert, home, end, page_up,
-- page_down, capslock, numlock, scroll_lock, pause, printscreen, function, win, command, option, numpad_enter,
-- numpad_plus and the punctuation words (apostrophe, asterisk, bracket_open, bracket_close, bracket_less,
-- bracket_greater, caret, colon, comma, equals, exclamation, minus, period, plus, question, quote, semicolon,
-- slash_back, slash_forward, tilde, underscore); short forms del, ins, esc, pgup, pgdn, up, down, left, right,
-- caps, scrolllock, prtsc, fn, windows, cmd, opt; story 39's shiftdel and ctrlf. An unknown name, an empty part, a repeated key or more than 3 keys is
-- refused. Only when a glyph can't load (one WARN) does the item show a text chip ("[Shift+Del] RESET TAB") instead. An item without kb shows no key on the keyboard (x and y
-- are no keyboard keys any more; a, lb, rb, lbrb and dpad keep theirs). A bar with such an item is built again when the
-- device changes. An item with onClick is clickable unless disabled (greyed, nothing runs, never hidden).
--   remove(handle)
--
-- A hint bar works in a window only (any other place raises "hints need a window"); one per window, its id unique among
-- this mod's hint bars. key is one of a, x, y, lb, rb, lbrb, dpad, kb (story 39: no pad glyph, the kb chip only: shown only while the keyboard is current); a label is 1 to 32 bytes. back (default true) shows
-- B BACK at the bar's right end and needs the window opened with close = true; a click on it closes the window with
-- reason "close", and the window then shows no BACK button of core's own. An item with onClick is clickable
-- (onClick(handle), through C.callDependent; a throw logs one WARN per bar); the others are not.
--
-- Core places the bar in WBP_<Core>Screen's HintBox: the card's full width under the window's content, theme.hints.height
-- high, theme.hints.gap units below it, under a 1-unit rule; the items left in order, B BACK at the far right. Each hint
-- is a WBP_<Core>Button (no face; a faint light on hover when clickable; hit-test invisible when not) showing the key's
-- glyph (lbrb: two) and its label in the theme's keyHint role, the label in theme.hints.ink (the glyph untinted). The
-- glyphs (theme.glyphs, Kenney's CC0 Input Prompts in core's pak) are the ones of the last-used device (focus.lua
-- F.device: "gamepad" or "keyboard"); when it changes every bar of this Lua state swaps them (an icon each, no size
-- change) at once, else on the next UI tick.
-- A bar's widgets go with the window's widget at a close and are built again at the next open.
--
-- Core story 60 (feature ui.hints.game): a hint bar in a game screen's container:
--   create{ id, items, back = fn(handle), place = { host = <game screen>, container = <box name>, at = "end" } }
-- The bar is an element of its own (a WBP_<Core>Panel, the kind "hintbar") put at the end of that game container by the
-- insert pass at every open; its hints are built into the panel's HBox, the items left in order and B BACK at the far
-- right. On a game screen back must be a function: a click on BACK calls back(handle) (through C.callDependent; a throw
-- logs one WARN per bar). One hint bar per game screen.
-- Game-update V8.3.3 story 50 (feature ui.hints.gameButton): on a game screen back may also be
--   back = { gameButton = <property name | resolver(screen) -> widget>, fallback = fn(handle) }
-- A click on BACK (never Escape or the pad's B, which stay the game's own and are dropped with a debug line naming the
-- reason) presses the game's own button: core reads the live screen (G._poll) at the press, resolves the widget (the
-- property of that name, 1 to 64 bytes, or the resolver's answer, run under pcall), proves it alive and drawn, and
-- broadcasts its OnClicked under pcall. Nothing is kept between presses (no cached UObject). A failure logs one WARN per
-- bar and runs fallback when given (a function back alone is unchanged). Every press logs a debug line. The glyphs follow the last-used device as in a window: read
-- again on the screen's 500 ms tick (and on every key and click core sees).
--
-- UI design system story 3: a panel window (screen.open's title) always shows the footer: without a bar of the
-- dependent's, core's own (HI.panelDefault: no items, B BACK when the window has close = true), replaced by the
-- dependent's hints.create and made again when that bar is removed. An icon-only hint's box includes the item padding
-- (lbrb's Q draws as large as E); a glyph swap uses the bar's own theme. On a game screen, Escape and the gamepad's B
-- run the bar's back once per press (tabs.lua's key loop through TABS._gameBack: the native preprocessor's back count),
-- never while a text box types or a core window is open, and only while the bar is drawn (feature ui.hints.gameBack).
--
-- Core story 58 (feature ui.hints.steamglyphs): while the gamepad is current and focus.lua knows the pad's family (a pad
-- Steam Input manages), each glyph is Steam's own for that pad: <Core>_PadGlyph(key) (lbrb: lb and rb) answers a copy of
-- Steam's PNG (medium, light: fixed in the native; theme.hints.steamStyle only records it) that the native checked and staged; filetex.lua imports it (the
-- internal source kind "pad": never inside a hook, the UI tick does it) and shares it between bars. Any key Steam
-- can't give (no pad, Steam Input unavailable, a path or file problem, an import failure) shows Kenney's glyph; the
-- native logs each cause once. The native is called outside hooks only, once per key per family (the answers are kept
-- until the family changes, failures too). Without a family (keyboard, Steam's default settings for an Xbox pad, no
-- Steam) the glyphs are Kenney's as before.
local BASE = (...):gsub("%.ui%.hints$", "")
local C = require(BASE .. ".ui.common")
local FT = require(BASE .. ".ui.filetex") -- core story 58: Steam's staged glyph PNGs
local X = require(BASE .. ".ui.text")
local A = require(BASE .. ".ui.assets")
local B = require(BASE .. ".ui.button")
local F = require(BASE .. ".ui.focus")
local St = require(BASE .. ".ui.strings")
local P = require(BASE .. ".ui.place") -- core story 60: the game container intent
local G = require(BASE .. ".ui.game")  -- core story 60: the game screen's tick
local TABS = require(BASE .. ".ui.tabs") -- UI design system story 3: the game-screen key loop runs a bar's back
local theme = require(BASE .. ".ui.theme")
local GL = require(BASE .. ".ui.game.look") -- UI design system story 5: the footer's rule on a restyled game screen
local HL = require(BASE .. ".ui.help") -- UI design system story 50: a game bar's help line
local HR = require(BASE .. ".ui.game.helprows") -- release 15 polish story 14: the game's own rows feed it

---@class Nucleus.Ui.HintItem
---@field key "a"|"x"|"y"|"lb"|"rb"|"lbrb"|"dpad"|"kb" the pad glyph shown ("kb": the keyboard chip only)
---@field label string 1 to 32 bytes
---@field onClick? fun(handle: table) makes the hint clickable
---@field disabled? boolean drawn dim, not clickable
---@field kb? string up to 3 keys joined by "+" ("del", "shift+del", "f5"): shown as key glyphs while the keyboard is current

---@class Nucleus.Ui.HintsPlace
---@field screen? table a window handle (a window's bar)
---@field host? string a game screen name (a game bar)
---@field container? string a game box's widget name (with host)
---@field at? "end" with host

---@class Nucleus.Ui.HintsGameButton
---@field gameButton string|fun(screen: userdata): userdata a property name of the game screen, or a resolver of the button
---@field fallback? fun(handle: table) runs when pressing the game's button fails

---@class Nucleus.Ui.HintsCreateOpts
---@field id string the bar's id
---@field place Nucleus.Ui.HintsPlace a window ({ screen }) or a game container ({ host, container, at = "end" })
---@field items Nucleus.Ui.HintItem[] 0 to 8 items
---@field back? boolean|fun(handle: table)|Nucleus.Ui.HintsGameButton on a window: show B BACK (default true; needs close = true); on a game screen: a function (or a gameButton table) called on a click of BACK
---@field helpLine? boolean a game bar's help line

---@class Nucleus.Ui.Hints
local HI = {}
HI.MAX_ITEMS = 8
local LABEL_MAX = 32
local CREATE_KEYS = { id = true, place = true, items = true, back = true, helpLine = true } -- story 50: helpLine, a game bar's
-- UI design system story 19: disabled; story 39: kb
local ITEM_KEYS = { key = true, label = true, onClick = true, disabled = true, kb = true }
local KEYS = {}
for _, k in ipairs(theme.hintKeys) do KEYS[k] = true end
local KEY_LIST = table.concat(theme.hintKeys, ", ")
local S = { builds = 0, pending = 0, swaps = 0, clicks = 0, backs = 0, throws = 0, padCalls = 0 }

local cb = {} -- set by screen.lua: windowWidget(rec), owner(), close(id, reason), changed(rec) (re-fit, BACK)
function HI.init(callbacks) for k, v in pairs(callbacks) do cb[k] = v end end

local bars = {}     -- id -> bar { id, recId, items, back, handle, built = { { ref, key, slot } }, backRef }
local byWindow = {} -- window id -> bar
local byGame = {}   -- core story 60: game screen host -> bar (bar.game = true, bar.el = its element)
HI.handleOf = setmetatable({}, { __mode = "k" })

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
local function pre(fn) return C.UI .. ".hints." .. fn end

-- ---------------------------------------------------------------- validation (pure)

-- items -> a validated copy { { key, label, onClick }, ... } (nil: none). Raises.
function HI._validItems(v, p)
    if v == nil then return {} end
    if type(v) ~= "table" then C.fail("%s: items must be a list of 0 to %d items { key, label, onClick }, got %s", p, HI.MAX_ITEMS, C.describe(v)) end
    local n = 0
    for k in pairs(v) do
        if math.type(k) ~= "integer" or k < 1 then C.fail("%s: items must be a list (keys 1 to n), got key %s", p, C.describe(k)) end
        n = n + 1
    end
    for i = 1, n do
        if v[i] == nil then C.fail("%s: items must be a sequence (keys 1 to %d without gaps), items[%d] is missing", p, n, i) end
    end
    if n > HI.MAX_ITEMS then C.fail("%s: items has %d entries, at most %d", p, n, HI.MAX_ITEMS) end
    local out = {}
    for i = 1, n do
        local it, what = v[i], "items[" .. i .. "]"
        if type(it) ~= "table" then C.fail("%s: %s must be a table { key, label, onClick }, got %s", p, what, C.describe(it)) end
        for k in pairs(it) do
            if not ITEM_KEYS[k] then C.fail("%s: unknown key %s in %s (valid: disabled, kb, key, label, onClick)", p, C.describe(k), what) end
        end
        if type(it.key) ~= "string" or not KEYS[it.key] then C.fail("%s: %s.key must be one of %s, got %s", p, what, KEY_LIST, C.describe(it.key)) end
        local l = it.label
        if type(l) ~= "string" then C.fail("%s: %s.label must be a string, got %s", p, what, C.describe(l)) end
        if #l < 1 or #l > LABEL_MAX then C.fail("%s: %s.label is %d bytes, 1 to %d allowed", p, what, #l, LABEL_MAX) end
        if not utf8.len(l) then C.fail("%s: %s.label is not valid UTF-8", p, what) end
        if it.onClick ~= nil and type(it.onClick) ~= "function" then C.fail("%s: %s.onClick must be a function or nil, got %s", p, what, C.describe(it.onClick)) end
        if it.disabled ~= nil and type(it.disabled) ~= "boolean" then C.fail("%s: %s.disabled must be a boolean or nil, got %s", p, what, C.describe(it.disabled)) end
        -- UI design system story 39, story 49: the keys the item shows (as glyphs) while the keyboard is current
        local kbKeys
        if it.kb ~= nil then
            local keys, why = theme.parseKb(it.kb)
            if not keys then
                C.fail("%s: %s.kb must be a key name or up to %d keys joined by '+' (for example 'del', 'f5', 'shift+del') or nil (%s), got %s",
                    p, what, theme.kbMaxKeys, why, C.describe(it.kb))
            end
            kbKeys = keys
        end
        out[i] = { key = it.key, label = l, onClick = it.onClick, disabled = it.disabled == true, kb = it.kb, kbKeys = kbKeys }
    end
    return out
end

-- The texture names a key shows on a device (theme.glyphs).
function HI._glyphNames(device, key)
    local set = theme.glyphs[device] or theme.glyphs.keyboard
    return set[key] or {}
end

-- UI design system story 39, story 49: what an item shows on a device: its glyph names and, while the keyboard is current
-- and the item has kb keys, those keys' glyphs (the third answer true: the names belong to the item, not to its hint key),
-- or, only when one of them could not be loaded, the chip text ("Shift+Del"; no glyph).
function HI._itemLook(device, item)
    if device == "keyboard" and item.kbKeys then
        local names, labels, broken = {}, {}, false
        for i, k in ipairs(item.kbKeys) do
            names[i], labels[i] = theme.keyGlyphs[k], theme.keyLabels[k]
            if A.failed("glyph:" .. names[i]) then broken = true end
        end
        if broken then return {}, table.concat(labels, "+"), true end
        return names, nil, true
    end
    return HI._glyphNames(device, item.key), nil
end
-- The glyph names of a built hint entry on a device: its item's key glyphs (a kb item) or its hint key's.
local function entryNames(device, e)
    return e and e.names or HI._glyphNames(device, e and e.key)
end
-- Loads (outside hooks only) the key glyphs a list of items names, so the first build already has them.
local function warm(items)
    if A.hooked() then return end
    for _, it in ipairs(items) do
        for _, k in ipairs(it.kbKeys or {}) do pcall(A.get, "glyph:" .. theme.keyGlyphs[k]) end
    end
end
-- The tick's loads: the core set and the key glyphs the bar's items name (the whole key set is never preloaded).
local function loadGlyphs(bar)
    for _, n in ipairs(theme.glyphNames) do pcall(A.get, "glyph:" .. n) end
    warm(bar.items or {})
end
local function chipLabel(label, chip)
    if chip then return "[" .. chip .. "] " .. label end
    return label
end

-- ---------------------------------------------------------------- widgets (game thread)

-- Core story 58: Steam's glyphs. The pad key of a hint key's slot (lbrb: lb, then rb).
function HI._padKey(key, slot)
    if key == "lbrb" then return slot == 1 and "lb" or "rb" end
    return key
end
-- The native's answers for this Lua state's family: padKey -> { staged, w, h } | { fail = reason }. A new family starts
-- over.
local padAns = { family = nil, keys = {} }
-- Steam's staged glyph for padKey on family: { staged, w, h }; nil when Steam can't give it (Kenney shows); false inside
-- a hook before the native answered (pending: the UI tick asks).
function HI._steamGlyph(pk, family)
    if padAns.family ~= family then padAns.family, padAns.keys = family, {} end
    local c = padAns.keys[pk]
    if c then return (not c.fail) and c or nil end
    if A.hooked() then return false end
    local native = _G[C.NAME .. "_PadGlyph"]
    if type(native) ~= "function" then
        c = { fail = C.NAME .. "'s native part has no pad glyphs" }
    else
        S.padCalls = S.padCalls + 1
        local ok, a, b, w, h = pcall(native, pk)
        if ok and a == true and type(b) == "string" then c = { staged = b, w = w, h = h }
        else c = { fail = ok and tostring(b) or firstLine(a) } end
    end
    padAns.keys[pk] = c
    return (not c.fail) and c or nil
end
-- SkelTest and unit tests: the family the answers belong to and a copy of them (padKey -> "ok" | the reason).
function HI._padAnswers()
    local out = {}
    for k, c in pairs(padAns.keys) do out[k] = c.fail or "ok" end
    return out, padAns.family
end
function HI._padReset() padAns.family, padAns.keys = nil, {} end

local function freeBuilt(bar)
    for _, b in ipairs(bar.built or {}) do
        if b.ref then pcall(C.free, b.ref) end
        pcall(FT.release, b) -- core story 58: its use of a Steam glyph's texture
    end
    bar.built = {}
    bar.hasKb = false
    for id in pairs(bar.internal or {}) do B._internal[id] = nil end
    bar.internal = {}
end

-- The texture and its name for a hint's slot: core story 58: Steam's glyph ("steam:<family>:<padKey>") while the gamepad
-- is current with a family and Steam gives one (e: the hint's entry, which holds the texture use; hw: its widget, the
-- import's world context); else Kenney's (theme.glyphs). nil, nil: not ready yet (the tick tries again).
local function glyphTex(device, key, slot, cachedOnly, e, hw, family)
    local names = entryNames(device, e)
    local n = names[slot]
    if not n then return nil, nil end
    if device == "gamepad" and family and e and hw then
        local pk = HI._padKey(key, slot)
        local sg = HI._steamGlyph(pk, family)
        if sg == false then return nil, nil end
        if sg then
            FT.acquirePad(e, sg.staged, sg.w, sg.h)
            local tex, st, why = FT.texture(e, hw)
            if tex then return tex, "steam:" .. family .. ":" .. pk end
            if st == "pending" then return nil, nil end
            padAns.keys[pk] = { fail = why or "the import failed" } -- Kenney for this key until the family changes
        end
    end
    if e then FT.release(e) end
    return A.get("glyph:" .. n, cachedOnly), n
end

-- One hint widget (a WBP_<Core>Button) in side (HintLeft or HintRight): the glyph, the label (none: icon only), a face
-- only when clickable.
local function addHint(bar, w, side, cls, owner, tagId, entry, label, clickable, padLeft, device, th, family, disabled)
    local ht = th.hints -- UI design system story 1: the bar's theme (its window's; a game bar's is the default)
    local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    C.count()
    local hw = wbl:Create(w, cls, owner)
    if not C.valid(hw) then error("creating a hint (" .. C.BUTTON_SHORT .. ") failed") end
    C.count(); hw:SetTag(X.tagOf(tagId))
    C.count(); hw:SetLabel(label)
    local none = ht.none
    local hv, pr = clickable and ht.hover or none, clickable and ht.pressed or none
    C.count(); hw:SetColors(none.r, none.g, none.b, none.a, hv.r, hv.g, hv.b, hv.a, pr.r, pr.g, pr.b, pr.a, ht.itemPad)
    local f, ink = ht.font, disabled and ht.disabledInk or ht.ink -- story 19: a disabled hint's label is dim
    local font = A.get("font:" .. f.font, true)
    if font then bar.fontMiss = false C.count(); hw:SetLabelLook(font, f.size, ink.r, ink.g, ink.b, ink.a, ink.r, ink.g, ink.b, ink.a, th.shadowA)
    else
        C.count(); hw:SetContentColors(ink.r, ink.g, ink.b, ink.a, ink.r, ink.g, ink.b, ink.a)
        bar.fontMiss = true -- UI design system story 28: the next UI tick loads it and builds the bar again
    end
    local white = th.white -- story 55: the glyph itself stays untinted
    local g = ht.glyph
    entry.id = tagId
    local tex, name = glyphTex(device, entry.key, entry.slot, true, entry, hw, family)
    if tex then
        C.count(); hw:SetIcon(tex, g, g)
        local ga = disabled and white.a * ht.disabledGlyphA or white.a
        pcall(function() C.count(); hw.Icon:SetColorAndOpacity({ R = white.r, G = white.g, B = white.b, A = ga }) end)
    elseif entry.chip then
        entry.shown = "chip:" .. entry.chip -- a text chip: no glyph, nothing pending (story 39)
    elseif entryNames(device, entry)[entry.slot] ~= nil then bar.pendingGlyph = true end
    if not entry.chip then entry.shown = tex and name or nil end
    local V = C.VIS
    local noGlyph = entry.chip ~= nil or entryNames(device, entry)[entry.slot] == nil
    if noGlyph and entry.key ~= "b" then
        pcall(function() C.count(); hw.Icon:SetVisibility(V.Collapsed) end) -- story 39: a chip or a key-less item has no icon
        pcall(function() C.count(); hw.IconGap:SetVisibility(V.Collapsed) end)
    end
    if label == "" then
        -- UI design system story 3 (CAP-3, MM note 8): the box holds the glyph and the button's padding (itemPad each
        -- side), so an icon-only glyph (lbrb's Q) draws at the labelled one's size (E)
        local b = g + 2 * ht.itemPad
        C.count(); hw.Box:SetWidthOverride(b)
        C.count(); hw.Box:SetHeightOverride(b)
        C.count(); hw.Label:SetVisibility(V.Collapsed)
        C.count(); hw.IconGap:SetVisibility(V.Collapsed)
    elseif not noGlyph or entry.key == "b" then
        C.count(); hw.IconGap:SetVisibility(V.HitTestInvisible)
    end
    if not clickable then C.count(); hw:SetVisibility(V.HitTestInvisible) end
    C.count(); side:AddChild(hw)
    pcall(function()
        C.count(); hw.Slot:SetPadding({ Left = padLeft, Top = 0, Right = 0, Bottom = 0 })
        C.count(); hw.Slot:SetVerticalAlignment(2) -- centre
    end)
    entry.ref = C.ref(hw)
    bar.built[#bar.built + 1] = entry
end

-- UI design system story 3 (CAP-2): a panel (a window opened with a title) always shows the footer. Without a hint bar of
-- the dependent's, core gives it its own: no items, B BACK at the right when the window has close = true (else only the
-- rule). It is internal (no handle; never in core.ui), replaced by the dependent's hints.create on that window and made
-- again when that bar is removed; a fresh open without a title drops it.
function HI.panelDefault(rec)
    local cur = byWindow[rec.id]
    if not rec.title then
        if cur and cur.default then HI._dropDefault(rec) end
        return
    end
    if cur and not cur.default then return end
    local back = rec.close == true
    if cur then cur.back = back return end
    local id = "#footer:" .. rec.id
    local bar = { id = id, recId = rec.id, items = {}, back = back, built = {}, internal = {}, default = true }
    bars[id], byWindow[rec.id] = bar, bar
end
function HI._dropDefault(rec)
    local cur = byWindow[rec.id]
    if not (cur and cur.default) then return end
    freeBuilt(cur)
    bars[cur.id] = nil
    byWindow[rec.id] = nil
end

-- UI design system story 9: a core window's own bar (internal, no handle; the confirm dialog's ENTER CHOOSE, ESC CANCEL):
-- items (validated shapes, no onClick) and B labelled with core's string backKey (closing the window as BACK does); nil
-- items drops it. A dependent's bar on that window (never: core's windows take none) is left alone.
function HI._coreBar(rec, items, backKey)
    local cur = byWindow[rec.id]
    if cur and not (cur.core or cur.default) then return end
    if cur then
        freeBuilt(cur)
        bars[cur.id] = nil
        byWindow[rec.id] = nil
    end
    if items == nil then return end
    local id = "#corebar:" .. rec.id
    local bar = { id = id, recId = rec.id, items = items, back = true, backKey = backKey, built = {}, internal = {}, core = true }
    bars[id], byWindow[rec.id] = bar, bar
end

-- Whether the window shows the bar's B BACK (back on, and the window opened with close = true).
function HI.showsBack(rec)
    local bar = rec and byWindow[rec.id]
    return bar ~= nil and bar.back == true and rec.close == true
end
-- The space the bar takes below the window's content (layout units), 0 without one.
function HI.heightOf(rec)
    if not (rec and byWindow[rec.id]) then return 0 end
    local h = C.themeOfWindow(rec).hints
    return h.height + h.gap
end

-- Builds the bar into its window's live widget (HintBox shown, its two sides cleared and filled). Inside a hook the
-- button class comes from the cache only: a miss leaves it pending for the UI tick.
local function build(bar)
    local rec = C.windows[bar.recId]
    if not (rec and rec.open) then return end
    local th = C.themeOfWindow(rec) -- UI design system story 1: the window's theme
    local w = cb.windowWidget and cb.windowWidget(rec)
    if not w then return end
    local okH, hb = pcall(C.prop, w, "HintBox")
    if not (okH and C.valid(hb)) then
        C.warnOnce("hint box", "window '%s': its widget has no HintBox (is %s's pak current?); key hints are not shown", rec.id, C.NAME)
        return
    end
    local cls = X._classOf("button")
    local owner = cb.owner and cb.owner()
    if not (cls and owner) then bar.pending = true S.pending = S.pending + 1 return end
    freeBuilt(bar)
    local left, right = w.HintLeft, w.HintRight
    C.count(); left:ClearChildren()
    C.count(); right:ClearChildren()
    C.count(); hb:SetHeightOverride(th.hints.height)
    -- the HintBox slot's top padding: the theme's gap (CoreGen bakes 8), so HI.heightOf matches what is drawn
    pcall(function() C.count(); hb.Slot:SetPadding({ Left = 0, Top = th.hints.gap, Right = 0, Bottom = 0 }) end)
    local rule = rec.panelOn and th.color.separator or th.hints.rule -- design language story 2: a panel's hint rule is the faint separator
    pcall(function() C.count(); w.HintRule:SetColorAndOpacity({ R = rule.r, G = rule.g, B = rule.b, A = rule.a }) end)
    local device, family = F.device()
    bar.device, bar.family = device, family
    bar.pendingGlyph = false
    local h = bar.handle
    for i, item in ipairs(bar.items) do
        local names, chip, own = HI._itemLook(device, item)
        if item.kb or #HI._glyphNames("keyboard", item.key) == 0 then bar.hasKb = true end -- the look differs per device (story 39)
        local clickable = item.onClick ~= nil and not item.disabled
        -- story 39: a keyboard-only item (key "kb") has no pad glyph and no pad key: it shows only while the keyboard is current
        local skip = item.key == "kb" and device ~= "keyboard"
        if skip then bar.hasKb = true end
        for slot = 1, skip and 0 or math.max(#names, 1) do
            local tagId = string.format("#hint:%s:%d:%d", bar.id, i, slot)
            local last = slot == math.max(#names, 1)
            local pad = (#bar.built > 0 and slot == 1) and th.hints.itemGap or (slot > 1 and th.hints.itemPad or 0)
            addHint(bar, w, left, cls, owner, tagId, { key = item.key, slot = slot, item = i, chip = chip, names = own and names or nil }, last and chipLabel(item.label, chip) or "", clickable, pad, device, th, family, item.disabled)
            if clickable then
                local fn = item.onClick
                bar.internal[tagId] = true
                B._internal[tagId] = function()
                    S.clicks = S.clicks + 1
                    local ok, err = C.callDependent(fn, h)
                    if not ok then
                        S.throws = S.throws + 1
                        if not bar.warnedClick then bar.warnedClick = true C.log.warn("hint bar '%s' onClick: %s", bar.id, firstLine(err)) end
                    end
                end
            end
        end
    end
    if HI.showsBack(rec) then
        local tagId = "#hint:" .. bar.id .. ":back"
        addHint(bar, w, right, cls, owner, tagId, { key = "b", slot = 1, back = true }, St.core(bar.backKey or "back"), true, 0, device, th, family)
        local recId = rec.id
        bar.internal[tagId] = true
        B._internal[tagId] = function()
            local r = C.windows[recId]
            if not (r and r.open and r.close) then return end
            S.backs = S.backs + 1
            if cb.close then cb.close(recId, "close") end
        end
        B._ensureHook()
    end
    C.count(); hb:SetVisibility(C.VIS.SelfHitTestInvisible)
    bar.pending = false
    S.builds = S.builds + 1
end
HI._build = build

-- UI design system story 50: a game bar's help line shows the help of the row holding the game's keyboard or pad focus,
-- else the row under the pointer, of this mod's rows on the bar's screen (HL.pick; HL.gameMode says which input counts:
-- the last to move). Called from the screen's 500 ms tick, the tabs' key loops (66 ms) and after a build.
local function boolCall(w, fn)
    local ok, yes = pcall(C.call0, w, fn)
    return ok and yes == true
end
local HR_HOST = "createServer"
-- again: also hide a game "?" drawn again since the first look. The screen is scanned outside hooks only (the texts come
-- from the game's tooltip getters, which make widgets); inside one, the entries already scanned are used.
local function gameRows(host, again)
    if C.inDispatch > 0 or X._inHook() then return HR.focusHover(HR.entries(host)) end
    local okS, screen = pcall(G._poll, host)
    if not okS or screen == nil then return nil end
    return HR.focusHover(HR.sync(host, screen, again))
end
local function helpTick(host, again)
    local bar = byGame[host]
    if not (bar and not bar.removed and bar.helpLine and bar.helpParts and bar.el) then return end
    local th = C.themeOf(bar.el)
    HL.gameTickFont(bar, th)
    local focusRow, hoverRow, n = nil, nil, 0
    for _, el in ipairs(C.order) do
        if el.kind == "row" and not el.removed and C.hostOf(el) == host then
            n = n + 1
            if n > 64 then break end
            local rw = X._liveWidget(el)
            if rw then
                if not focusRow and boolCall(rw, "HasFocusedDescendants") then focusRow = el end
                if not hoverRow and boolCall(rw, "IsHovered") then hoverRow = el end
            end
        end
    end
    -- release 15 polish story 14: the game's own rows on World Settings (helprows.lua)
    if host == HR_HOST then
        local okG, gameFocus, gameHover = pcall(gameRows, host, again)
        if okG then
            focusRow, hoverRow = focusRow or gameFocus, hoverRow or gameHover
        else
            C.warnOnce("help game rows " .. host, "help line on %s: reading the game's rows failed: %s", host, firstLine(gameFocus))
        end
    end
    bar.helpState = bar.helpState or {}
    local m = HL.gameMode(bar.helpState, focusRow, hoverRow, F._mode())
    HL.gameShow(bar, th, HL.text(HL.pick(m, focusRow, hoverRow)))
end
HI._helpTick = helpTick
-- The game-style rows of host draw their "?" (or not) again: the line came or went.
local function rowsAgain(host)
    for _, el in ipairs(C.order) do
        if el.kind == "row" and el.like and not el.removed and C.hostOf(el) == host then pcall(X._likeRefresh, el) end
    end
end

-- Core story 60: builds a game bar's hints into its panel widget w (its element's live widget): the items left, B BACK
-- (calls bar.back) at the far right. Inside a hook the button class comes from the cache only (pending for the tick).
local function buildGame(bar, w)
    -- UI design system story 5 (CAP-8): the bar's theme on its game screen (the setting, else the screen owner's theme)
    local th = C.themeOf(bar.el)
    local okH, box = pcall(C.prop, w, "HBox")
    if not (okH and C.valid(box)) then
        C.warnOnce("hint game box", "hint bar '%s': its widget has no HBox (is %s's pak current?); key hints are not shown", bar.id, C.NAME)
        return
    end
    local cls = X._classOf("button")
    local owner = X._ownerFor(w)
    if not (cls and owner) then bar.pending = true S.pending = S.pending + 1 return end
    freeBuilt(bar)
    C.count(); box:ClearChildren()
    local device, family = F.device()
    bar.device, bar.family = device, family
    bar.pendingGlyph = false
    local h = bar.handle
    for i, item in ipairs(bar.items) do
        local names, chip, own = HI._itemLook(device, item)
        if item.kb or #HI._glyphNames("keyboard", item.key) == 0 then bar.hasKb = true end -- the look differs per device (story 39)
        local clickable = item.onClick ~= nil and not item.disabled
        -- story 39: a keyboard-only item (key "kb") has no pad glyph and no pad key: it shows only while the keyboard is current
        local skip = item.key == "kb" and device ~= "keyboard"
        if skip then bar.hasKb = true end
        for slot = 1, skip and 0 or math.max(#names, 1) do
            local tagId = string.format("#hint:%s:%d:%d", bar.id, i, slot)
            local last = slot == math.max(#names, 1)
            local pad = (#bar.built > 0 and slot == 1) and th.hints.itemGap or (slot > 1 and th.hints.itemPad or 0)
            addHint(bar, w, box, cls, owner, tagId, { key = item.key, slot = slot, item = i, chip = chip, names = own and names or nil }, last and chipLabel(item.label, chip) or "", clickable, pad, device, th, family, item.disabled)
            if clickable then
                local fn = item.onClick
                bar.internal[tagId] = true
                B._internal[tagId] = function()
                    S.clicks = S.clicks + 1
                    local ok, err = C.callDependent(fn, h)
                    if not ok then
                        S.throws = S.throws + 1
                        if not bar.warnedClick then bar.warnedClick = true C.log.warn("hint bar '%s' onClick: %s", bar.id, firstLine(err)) end
                    end
                end
            end
        end
    end
    local tagId = "#hint:" .. bar.id .. ":back"
    addHint(bar, w, box, cls, owner, tagId, { key = "b", slot = 1, back = true }, St.core("back"), true, th.hints.itemGap, device, th, family)
    local last = bar.built[#bar.built]
    local bw = last and last.ref and C.deref(last.ref)
    if bw then
        pcall(function()
            C.count(); bw.Slot:SetSize({ SizeRule = 1, Value = 1.0 }) -- Fill: BACK takes the rest of the row ...
            C.count(); bw.Slot:SetHorizontalAlignment(3)              -- ... and sits at its right end
        end)
    end
    bar.internal[tagId] = true
    B._internal[tagId] = function() HI._gameBackFire(bar) end
    B._ensureHook()
    pcall(function() C.count(); box:SetVisibility(C.VIS.SelfHitTestInvisible) end)
    pcall(function() C.count(); w.Slot:SetPadding({ Left = 0, Top = th.hints.gap, Right = 0, Bottom = 0 }) end)
    -- UI design system story 5: under a frame theme (Polar Night) a rule above the hints, as the standard panel's footer
    local okR, errR = pcall(GL.footRule, w, th, th.hints.gap)
    if not okR then C.warnOnce("hint game rule:" .. bar.id, "hint bar '%s': its rule was not drawn: %s", bar.id, firstLine(errR)) end
    -- UI design system story 50: the help line above the hints (story 52: it sits above the panel, in the band the game leaves
    -- there, through a negative top padding on its own slot; the panel's slots keep their padding so its size never grows)
    local gs = th.gameScreen
    local ruleExtra = (gs.frame and okR) and (gs.ruleH + th.hints.gap) or 0
    if bar.helpLine then
        local okL, errL = pcall(HL.attachGame, bar, w, th, ruleExtra)
        if not okL then
            C.warnOnce("hint game help:" .. bar.id, "hint bar '%s': its help line could not be made (%s)", bar.id, firstLine(errL))
            pcall(HL.freeGame, bar, w, ruleExtra) -- an old panel's parts would let the next tick hide the "?" with no line
            HR.restore(bar.host) -- no line: the game's "?" are back
        end
    else
        HR.restore(bar.host)
        HL.freeGame(bar, w, ruleExtra) -- a line that was there hands its padding back
    end
    bar.pending = false
    S.builds = S.builds + 1
    if bar.helpLine then pcall(helpTick, bar.host) end
end
HI._buildGame = buildGame

local function hasBack(bar) return type(bar.back) == "function" or bar.gameButton ~= nil end
-- Story 50: the game's own button, resolved on the live screen now. Returns true, or false and the reason.
local function pressGameButton(bar)
    local okS, screen = pcall(G._poll, bar.host)
    if not okS or screen == nil then return false, "the screen is not open" end
    local gb, w = bar.gameButton, nil
    if type(gb) == "string" then
        local okR, r = pcall(function() return screen[gb] end)
        if not okR then return false, "reading " .. gb .. " raised: " .. firstLine(r) end
        w = r
    else
        local okR, r = C.callDependent(gb, screen)
        if not okR then return false, "the resolver raised: " .. firstLine(r) end
        w = r
    end
    if w == nil then return false, "no widget" end
    if not C.alive(w) then return false, "the widget is not a live object" end
    if not TABS._drawnWidget(w) then return false, "the widget is not shown" end
    local okB, errB = pcall(function() w.OnClicked:Broadcast() end)
    if not okB then return false, "OnClicked raised: " .. firstLine(errB) end
    return true
end

-- A game bar's back, once (a click on its B BACK; UI design system story 3: Escape or the gamepad's B on its screen):
-- the game's button (story 50), else back(handle) through C.callDependent; a throw logs one WARN per bar and the bar
-- keeps working.
function HI._gameBackFire(bar)
    if bar.removed or not hasBack(bar) then return false end
    S.backs = S.backs + 1
    if bar.gameButton ~= nil then
        local pressed, why = pressGameButton(bar)
        if pressed then
            C.log.debug("hint bar '%s' back: pressed the game's button", bar.id)
            return true
        end
        C.log.debug("hint bar '%s' back: the game's button was not pressed: %s", bar.id, tostring(why))
        if not bar.warnedGB then
            bar.warnedGB = true
            C.log.warn("hint bar '%s' back: the game's button was not pressed (%s)%s", bar.id, tostring(why),
                type(bar.fallback) == "function" and "; running fallback" or "")
        end
        S.throws = S.throws + 1
        if type(bar.fallback) ~= "function" then return true end
        local okF, errF = C.callDependent(bar.fallback, bar.handle)
        if not okF and not bar.warnedBack then bar.warnedBack = true C.log.warn("hint bar '%s' back fallback: %s", bar.id, firstLine(errF)) end
        return true
    end
    local ok, err = C.callDependent(bar.back, bar.handle)
    if not ok then
        S.throws = S.throws + 1
        if not bar.warnedBack then bar.warnedBack = true C.log.warn("hint bar '%s' back: %s", bar.id, firstLine(err)) end
    end
    return true
end
-- UI design system story 3 (CW 1): ESC and B on a game screen. tabs.lua's game-screen key loop (the native
-- preprocessor's counts) asks for this state's game bar with back on a screen: any() -> host | nil (the loop runs while
-- one exists); bar(host) -> the bar when its widget and every parent are drawn (CONFIGURE open), else nil; fire(bar).
TABS._gameBack = {
    any = function()
        for host, bar in pairs(byGame) do if not bar.removed and hasBack(bar) then return host end end
        return nil
    end,
    bar = function(host)
        local bar = byGame[host]
        if not bar or bar.removed or not hasBack(bar) then return nil end
        local w = bar.el and not bar.el.removed and X._liveWidget(bar.el) or nil
        if not (w and TABS._drawnWidget(w)) then return nil end
        return bar
    end,
    fire = function(bar) return HI._gameBackFire(bar) end,
}

X.KIND.hintbar = {
    pkg = C.PANEL_PKG, short = C.PANEL_SHORT, cls = C.PANEL_CLASS,
    content = function(el, w)
        local bar = el.hintBar
        if not bar or bar.removed then return end
        local ok, err = pcall(buildGame, bar, w)
        if not ok then C.warnOnce("hint build:" .. bar.id, "hint bar '%s': building it failed: %s", bar.id, firstLine(err)) end
    end,
    style = function() end, -- the panel's own Background stays transparent (CoreGen's default)
    removed = function(el)
        local bar = el.hintBar
        if not bar then return end
        freeBuilt(bar)
        if bar.helpLine then HR.restore(bar.host) end
    end,
}

-- Swaps the glyphs of a built bar to device (and, core story 58, the pad family) (no rebuild, no size change); a texture
-- not cached yet waits for the tick.
local function swap(bar, device, cachedOnly, family)
    -- UI design system story 39: an item with a kb chip looks different on each device: the bar is built again
    if bar.hasKb and bar.device ~= device then
        if bar.game then
            local w = bar.el and not bar.el.removed and X._liveWidget(bar.el) or nil
            if w then HI._buildGame(bar, w) end
        else
            local rec = C.windows[bar.recId]
            if rec and rec.open then HI._build(bar) end
        end
        return -- built again (or pending: the tick tries again, as bar.device still differs)
    end
    bar.device, bar.family = device, family
    bar.pendingGlyph = false
    -- UI design system story 3: the bar's own theme (its window's; a game bar's the default), as build reads it
    local g = (bar.game and bar.el and C.themeOf(bar.el) or C.themeOfWindow(C.windows[bar.recId])).hints.glyph
    local chipNow = false
    for _, e in ipairs(bar.built) do
        local hw = e.ref and C.deref(e.ref)
        if hw then
            local tex, name = glyphTex(device, e.key, e.slot, cachedOnly, e, hw, family)
            if tex then
                if e.shown ~= name then
                    C.count(); hw:SetIcon(tex, g, g)
                    e.shown = name
                end
            elseif not e.chip and entryNames(device, e)[e.slot] ~= nil then
                -- story 49: a key glyph that can't load shows the item's chip instead (the bar is built again)
                if e.names and A.failed("glyph:" .. e.names[e.slot]) then chipNow = true else bar.pendingGlyph = true end
            end
        end
    end
    if chipNow then
        -- never build inside a hook (cachedOnly): the tick does it, and keeps trying while the widget isn't there
        local built = false
        if not cachedOnly then
            if bar.game then
                local w = bar.el and not bar.el.removed and X._liveWidget(bar.el) or nil
                if w then HI._buildGame(bar, w) built = true end
            else
                local rec = C.windows[bar.recId]
                if rec and rec.open then HI._build(bar) built = true end
            end
        end
        if not built then bar.pendingGlyph = true end
        return
    end
    S.swaps = S.swaps + 1
end

-- focus.lua's device change: every built bar of this Lua state swaps its glyphs (cache only: inside a key or click).
-- Listened to from this state's first hint bar on (before it, keys and clicks read no device).
local listening = false
local function listen()
    if listening then return end
    listening = true
    F.onDevice(function(device, family)
        for _, bar in pairs(bars) do
            if #(bar.built or {}) > 0 then
                local ok, err = pcall(swap, bar, device, true, family)
                if not ok then C.warnOnce("hint swap", "hint bar '%s': swapping its glyphs failed: %s", bar.id, firstLine(err)) end
            end
        end
    end)
end

-- ---------------------------------------------------------------- screen.lua's calls

-- A window's fresh widget: its bar (if any) is built into it.
function HI.attach(rec)
    local bar = byWindow[rec.id]
    if not bar then return end
    local ok, err = pcall(build, bar)
    if not ok then C.warnOnce("hint build:" .. bar.id, "hint bar '%s': building it failed: %s", bar.id, firstLine(err)) end
end
-- A window closed: its bar's widgets went with it.
function HI.detach(rec)
    local bar = byWindow[rec.id]
    if bar then freeBuilt(bar) end
end
-- The UI tick of an open window: a pending build, a pending glyph, the device read again.
function HI.tick(rec)
    local bar = byWindow[rec.id]
    if not bar then return end
    if bar.pending then HI.attach(rec) return end
    if bar.fontMiss then HI._fontRetry(bar, function() HI._changed(bar) end) return end
    local dev, fam = F.device()
    if bar.pendingGlyph or dev ~= bar.device or fam ~= bar.family then
        -- outside hooks here: textures may load (marked used, so the LoadMap preload keeps them)
        loadGlyphs(bar)
        local ok, err = pcall(swap, bar, dev, false, fam)
        if not ok then C.warnOnce("hint swap", "hint bar '%s': swapping its glyphs failed: %s", bar.id, firstLine(err)) end
    end
end
-- Core story 60: the game screen's 500 ms tick for its bar: a pending build, a pending glyph, the device read again.
local gameTicking = {}
local function gameTick(host)
    local bar = byGame[host]
    if not bar or bar.removed then return end
    local w = bar.el and not bar.el.removed and X._liveWidget(bar.el) or nil
    if not w then return end
    if bar.helpLine then pcall(helpTick, host, true) end
    if bar.pending then
        local ok, err = pcall(buildGame, bar, w)
        if not ok then C.warnOnce("hint build:" .. bar.id, "hint bar '%s': building it failed: %s", bar.id, firstLine(err)) end
        return
    end
    if bar.fontMiss then HI._fontRetry(bar, function() buildGame(bar, w) end) return end
    local dev, fam = F.checkDevice()
    if not dev then dev, fam = F.device() end
    if bar.pendingGlyph or dev ~= bar.device or fam ~= bar.family then
        loadGlyphs(bar)
        local ok, err = pcall(swap, bar, dev, false, fam)
        if not ok then C.warnOnce("hint swap", "hint bar '%s': swapping its glyphs failed: %s", bar.id, firstLine(err)) end
    end
end
HI._gameTick = gameTick

-- Diagnostics and SkelTest: the glyph names a bar shows now, in order ({ "keyboard_q", ... }), and its device.
function HI._shown(id)
    local bar = bars[id]
    if not bar then return nil end
    local out = {}
    for _, e in ipairs(bar.built or {}) do out[#out + 1] = e.shown or "?" end
    return out, bar.device
end

-- ---------------------------------------------------------------- public

local function newHandle(id)
    return setmetatable({}, {
        __index = { id = id },
        __newindex = function() error(C.UI .. ".hints: hint bar handles are read-only", 2) end,
        __metatable = "hint bar handle",
        __tostring = function() return "hint bar '" .. id .. "'" end,
    })
end

local function barOf(h, fn)
    if type(h) ~= "table" then C.fail("%s: expected a hint bar handle, got %s", pre(fn), C.describe(h)) end
    local bar = HI.handleOf[h]
    if not bar then C.fail("%s: not a hint bar handle (use the handle that hints.create returned)", pre(fn)) end
    if bar.removed then C.fail("%s: hint bar '%s' was removed", pre(fn), bar.id) end
    return bar
end

-- A change to an open window's bar: built again, BACK and the card re-fitted.
local function changed(bar)
    local rec = C.windows[bar.recId]
    if rec and cb.changed then pcall(cb.changed, rec) end
    if rec and rec.open then
        local ok, err = pcall(build, bar)
        if not ok then C.warnOnce("hint build:" .. bar.id, "hint bar '%s': building it failed: %s", bar.id, firstLine(err)) end
    end
end

HI._changed = changed
function HI._fontMissOf(id) local b = bars[id] return b and b.fontMiss or false end -- unit tests

-- UI design system story 28: a bar whose label font was not cached when it was built (outside hooks here: the UI tick):
-- the theme's fonts load, then the bar is built again (rebuild raises nothing past the caller's pcall). A font that can't
-- be loaded stops after 3 tries (its hints keep the plain content colours).
function HI._fontRetry(bar, rebuild)
    bar.fontMiss = false
    bar.fontTries = (bar.fontTries or 0) + 1
    if bar.fontTries > 3 then return end
    pcall(A.preloadThemes)
    local ok, err = pcall(rebuild)
    if not ok then C.warnOnce("hint build:" .. bar.id, "hint bar '%s': building it failed: %s", bar.id, firstLine(err)) end
    if not bar.fontMiss then bar.fontTries = nil end
end

-- UI design system story 11: the window's key-hint bar built again in its (changed) theme.
function HI.retheme(rec)
    local bar = rec and byWindow[rec.id]
    if bar and rec.open then changed(bar) end
end

local function preload()
    if C.inDispatch > 0 or X._inHook() then return end
    A.preloadThemes() -- UI design system story 28: the label font is cached before the first build
    for _, n in ipairs(theme.glyphNames) do pcall(A.get, "glyph:" .. n) end
end

-- Game-update V8.3.3 story 50: a game bar's back: a function, or { gameButton = string|function, fallback = function }.
-- Returns fn (or nil), gameButton (or nil), fallback (or nil).
local GB_KEYS = { gameButton = true, fallback = true }
function HI._validGameBack(back, p)
    if type(back) == "function" then return back end
    if type(back) ~= "table" then
        C.fail("%s: back must be a function on a game screen (a click on BACK calls it), got %s", p, C.describe(back))
    end
    for k in pairs(back) do
        if not GB_KEYS[k] then C.fail("%s: unknown key %s in back (valid: fallback, gameButton)", p, C.describe(k)) end
    end
    local gb = back.gameButton
    if type(gb) == "string" then
        if #gb < 1 or #gb > 64 then C.fail("%s: back.gameButton is %d bytes, 1 to 64 allowed", p, #gb) end
    elseif type(gb) ~= "function" then
        C.fail("%s: back.gameButton must be a property name (string) or a resolver function(screen), got %s", p, C.describe(gb))
    end
    if back.fallback ~= nil and type(back.fallback) ~= "function" then
        C.fail("%s: back.fallback must be a function or nil, got %s", p, C.describe(back.fallback))
    end
    return nil, gb, back.fallback
end

-- Core story 60: create's game-container branch (place = { host, container, at }); opts and id checked by create.
local GAME_PLACE = { host = true, container = true, at = true }
function HI._createGame(opts, id, p)
    local pl = opts.place
    local helpLine = HL.validFlag(opts.helpLine, p, "helpLine") -- UI design system story 50
    for k in pairs(pl) do
        if not GAME_PLACE[k] then C.fail("%s: place.%s is not allowed in a game container (valid: at, container, host)", p, tostring(k)) end
    end
    if not C.gameScreen(pl.host) then C.fail("%s: place.host must be a game screen (%s), got %s", p, C.GAME_SCREEN_NAMES, C.describe(pl.host)) end
    -- core story 62: its back would meet the game's own Escape, BackSpace and Start close on the pause menu
    if not C.keyedScreen(pl.host) then C.fail("%s: place.host '%s' can't hold a hint bar (its back would meet the game's own Escape and Start close; use a window over it for key-driven UI; screens that take one: %s)", p, pl.host, C.KEYED_SCREEN_NAMES) end
    if pl.at ~= nil and pl.at ~= "end" then C.fail("%s: place.at must be 'end', got %s", p, C.describe(pl.at)) end
    local place = P.validate({ host = pl.host, container = pl.container, at = "end" })
    local items = HI._validItems(opts.items, p)
    local backFn, gameButton, fallback = HI._validGameBack(opts.back, p)
    local host = place.host
    local cur = byGame[host]
    if cur and cur.id ~= id then C.fail("%s: the %s screen already has hint bar '%s' (one per screen)", p, host, cur.id) end
    local bar = bars[id]
    if bar and not bar.game then C.fail("%s: id '%s' is already the hint bar of window '%s'", p, id, bar.recId) end
    local el = X._existing(id, "hintbar", "hints.create")
    if el and (el.place.host ~= host or el.place.container ~= place.container) then
        C.fail("%s: id '%s' is already the hint bar of %s's '%s'", p, id, el.place.host, tostring(el.place.container))
    end
    A.ensureLoadMapHook()
    preload()
    warm(items)
    listen()
    if bar then
        bar.items, bar.back, bar.gameButton, bar.fallback = items, backFn, gameButton, fallback
        bar.warnedGB = nil
        local changedLine = (bar.helpLine == true) ~= helpLine
        bar.helpLine = helpLine
        HL.lines[host] = helpLine or nil
        HL.tickers[host] = helpLine and function() helpTick(host) end or nil
        local w = bar.el and X._liveWidget(bar.el)
        if w then pcall(buildGame, bar, w) end
        if not helpLine then HR.restore(host) end
        if changedLine then rowsAgain(host) end
        return bar.handle
    end
    bar = { id = id, game = true, host = host, items = items, back = backFn, gameButton = gameButton, fallback = fallback, built = {}, internal = {},
        helpLine = helpLine }
    bar.handle = newHandle(id)
    bars[id], byGame[host] = bar, bar
    HL.lines[host] = helpLine or nil -- story 50: its host's rows show no "?" (before their next attach)
    HL.tickers[host] = helpLine and function() helpTick(host) end or nil
    HI.handleOf[bar.handle] = bar
    local okN, made = pcall(X._new, "hintbar", id, { hintBar = bar }, place)
    if not okN then
        bars[id], byGame[host] = nil, nil
        HL.lines[host], HL.tickers[host] = nil, nil
        HI.handleOf[bar.handle] = nil
        error(made, 0)
    end
    bar.el = made
    if helpLine then rowsAgain(host) end
    if not gameTicking[host] then
        gameTicking[host] = true
        G._ticker(host, function()
            local ok, err = pcall(gameTick, host)
            if not ok then C.warnOnce("hint game tick", "hint bar on %s: its tick failed: %s", host, firstLine(err)) end
        end)
    end
    return bar.handle
end

---Creates (or replaces) a key-hint bar (core.ui.hints.create) at the bottom of a window or in a game screen's container.
---@param opts Nucleus.Ui.HintsCreateOpts
---@param ... any ignored; extra arguments raise
---@return table handle
---@since 0.36.0
function HI.create(opts, ...)
    C.enter("hints.create")
    local p = pre("create")
    if type(opts) ~= "table" then C.fail("%s: expected a table { id, place, items, back }, got %s", p, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", p, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not CREATE_KEYS[k] then C.fail("%s: unknown key %s (valid: back, helpLine, id, items, place)", p, C.describe(k)) end
    end
    local id = X._validId(opts.id, "hints.create")
    local pl = opts.place
    if type(pl) == "table" and pl.container ~= nil and pl.screen == nil then return HI._createGame(opts, id, p) end
    local winOk = type(pl) == "table" and pl.screen ~= nil
    if winOk then for k in pairs(pl) do if k ~= "screen" then winOk = false end end end
    if not winOk then C.fail("%s: hints need a window (place = { screen = <window> }) or a game container (place = { host = <game screen>, container = <name>, at = 'end' })", p) end
    local rec = type(pl.screen) == "table" and C.windowOf[pl.screen] or nil
    if not rec then C.fail("%s: place.screen is not a window handle (use the handle that screen.open returned)", p) end
    if opts.helpLine ~= nil then
        HL.validFlag(opts.helpLine, p, "helpLine")
        C.fail("%s: helpLine is for a game screen's bar (a window's line is screen.open's helpLine = true)", p)
    end
    local items = HI._validItems(opts.items, p)
    if opts.back ~= nil and type(opts.back) ~= "boolean" then C.fail("%s: back must be a boolean or nil, got %s", p, C.describe(opts.back)) end
    local back = opts.back ~= false
    if back and rec.close ~= true then
        C.fail("%s: back needs a window opened with close = true (window '%s' has close = false; pass back = false)", p, rec.id)
    end
    local cur = byWindow[rec.id]
    if cur and cur.id ~= id and not cur.default then C.fail("%s: window '%s' already has hint bar '%s' (one per window)", p, rec.id, cur.id) end
    if cur and cur.default then HI._dropDefault(rec) end -- UI design system story 3: the dependent's bar replaces core's footer
    local bar = bars[id]
    if bar and bar.game then C.fail("%s: id '%s' is already the hint bar of the %s screen", p, id, bar.host) end
    if bar and bar.recId ~= rec.id then C.fail("%s: id '%s' is already the hint bar of window '%s'", p, id, bar.recId) end
    A.ensureLoadMapHook()
    preload()
    warm(items)
    listen()
    if bar then
        bar.items, bar.back = items, back
        changed(bar)
        return bar.handle
    end
    bar = { id = id, recId = rec.id, items = items, back = back, built = {}, internal = {} }
    bar.handle = newHandle(id)
    bars[id], byWindow[rec.id] = bar, bar
    HI.handleOf[bar.handle] = bar
    changed(bar)
    return bar.handle
end

---Replaces a hint bar's items (core.ui.hints.set), under the same rules as create.
---@param h table the bar handle
---@param items Nucleus.Ui.HintItem[] 0 to 8 items
---@param ... any ignored; extra arguments raise
---@since 0.36.0
function HI.set(h, ...)
    C.enter("hints.set")
    local bar = barOf(h, "set")
    local n = 1 + select("#", ...)
    if n ~= 2 then C.fail("%s: expected 2 arguments (handle, items), got %d", pre("set"), n) end
    bar.items = HI._validItems((...), pre("set"))
    warm(bar.items)
    if bar.game then
        local w = bar.el and X._liveWidget(bar.el)
        if w then
            local ok, err = pcall(buildGame, bar, w)
            if not ok then C.warnOnce("hint build:" .. bar.id, "hint bar '%s': building it failed: %s", bar.id, firstLine(err)) end
        end
        return
    end
    changed(bar)
end

---Removes a hint bar (core.ui.hints.remove); removing it again does nothing.
---@param h table the bar handle
---@param ... any ignored; extra arguments raise
---@since 0.36.0
function HI.remove(h, ...)
    C.enter("hints.remove")
    local n = 1 + select("#", ...)
    if n ~= 1 then C.fail("%s: expected 1 argument (handle), got %d", pre("remove"), n) end
    if type(h) == "table" and HI.handleOf[h] and HI.handleOf[h].removed then return end -- idempotent
    local bar = barOf(h, "remove")
    if bar.game then
        freeBuilt(bar)
        HL.freeGame(bar)
        bar.removed = true
        bars[bar.id] = nil
        if byGame[bar.host] == bar then byGame[bar.host] = nil end
        if bar.helpLine then
            HL.lines[bar.host], HL.tickers[bar.host] = nil, nil
            HR.restore(bar.host) -- the game's "?" are back
            rowsAgain(bar.host) -- their "?" is back
        end
        if bar.el and not bar.el.removed then X._remove(bar.el) end
        return
    end
    local rec = C.windows[bar.recId]
    local w = rec and rec.open and cb.windowWidget and cb.windowWidget(rec) or nil
    freeBuilt(bar)
    bar.removed = true
    bars[bar.id] = nil
    if byWindow[bar.recId] == bar then byWindow[bar.recId] = nil end
    if w then
        pcall(function()
            C.count(); w.HintLeft:ClearChildren()
            C.count(); w.HintRight:ClearChildren()
            C.count(); w.HintBox:SetVisibility(C.VIS.Collapsed)
        end)
    end
    if rec and rec.title then pcall(HI.panelDefault, rec) end -- UI design system story 3: a panel keeps a footer
    if rec and cb.changed then pcall(cb.changed, rec) end
end

-- client.lua's OnUnload chain: the game's "?" go back with the mod.
function HI._unload()
    for host in pairs(byGame) do pcall(HR.restore, host) end
end

function HI.stats()
    local out = {}
    for k, v in pairs(S) do out[k] = v end
    return out
end
HI._S, HI._bars, HI._byWindow, HI._byGame = S, bars, byWindow, byGame
function HI._reset() for k in pairs(bars) do bars[k] = nil end for k in pairs(byWindow) do byWindow[k] = nil end for k in pairs(byGame) do byGame[k] = nil end end -- unit tests
return HI
