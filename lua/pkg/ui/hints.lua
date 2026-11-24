-- Core story 55 (core 0.36.0, feature ui.hints): a window's key-hint bar. Exposed as core.ui.hints:
--   create{ id = <string>, place = { screen = <window> }, items = { { key, label, onClick = fn|nil }, ... 0 to 8 },
--           back = <boolean|nil> } -> handle
--   set(handle, items)     the items again (the same rules)
--   remove(handle)
--
-- A hint bar works in a window only (any other place raises "hints need a window"); one per window, its id unique among
-- this mod's hint bars. key is one of a, x, y, lb, rb, lbrb, dpad; a label is 1 to 32 bytes. back (default true) shows
-- B BACK at the bar's right end and needs the window opened with close = true; a click on it closes the window with
-- reason "close", and the window then shows no BACK button of core's own. An item with onClick is clickable
-- (onClick(handle), through C.callDependent; a throw logs one WARN per bar); the others are not.
--
-- Core places the bar in WBP_<Core>Screen's HintBox: the card's full width under the window's content, theme.hints.height
-- high, 8 units below it, under a 1-unit rule; the items left in order, B BACK at the far right. Each hint is a
-- WBP_<Core>Button (no face; a faint light on hover when clickable; hit-test invisible when not) showing the key's glyph
-- (lbrb: two) and its label in the game's button font, glyph and label untinted. The glyphs (theme.glyphs, Kenney's CC0
-- Input Prompts in core's pak) are the ones of the last-used device (focus.lua F.device: "gamepad" or "keyboard"); when
-- it changes every bar of this Lua state swaps them (an icon each, no size change) at once, else on the next UI tick.
-- A bar's widgets go with the window's widget at a close and are built again at the next open.
local BASE = (...):gsub("%.ui%.hints$", "")
local C = require(BASE .. ".ui.common")
local X = require(BASE .. ".ui.text")
local A = require(BASE .. ".ui.assets")
local B = require(BASE .. ".ui.button")
local F = require(BASE .. ".ui.focus")
local St = require(BASE .. ".ui.strings")
local theme = require(BASE .. ".ui.theme")

local HI = {}
HI.MAX_ITEMS = 8
local LABEL_MAX = 32
local CREATE_KEYS = { id = true, place = true, items = true, back = true }
local ITEM_KEYS = { key = true, label = true, onClick = true }
local KEYS = {}
for _, k in ipairs(theme.hintKeys) do KEYS[k] = true end
local KEY_LIST = table.concat(theme.hintKeys, ", ")
local NONE = { r = 0, g = 0, b = 0, a = 0 }
local HOVER = { r = 1, g = 1, b = 1, a = 0.10 }
local PRESSED = { r = 1, g = 1, b = 1, a = 0.18 }
local S = { builds = 0, pending = 0, swaps = 0, clicks = 0, backs = 0, throws = 0 }

local cb = {} -- set by screen.lua: windowWidget(rec), owner(), close(id, reason), changed(rec) (re-fit, BACK)
function HI.init(callbacks) for k, v in pairs(callbacks) do cb[k] = v end end

local bars = {}     -- id -> bar { id, recId, items, back, handle, built = { { ref, key, slot } }, backRef }
local byWindow = {} -- window id -> bar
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
            if not ITEM_KEYS[k] then C.fail("%s: unknown key %s in %s (valid: key, label, onClick)", p, C.describe(k), what) end
        end
        if type(it.key) ~= "string" or not KEYS[it.key] then C.fail("%s: %s.key must be one of %s, got %s", p, what, KEY_LIST, C.describe(it.key)) end
        local l = it.label
        if type(l) ~= "string" then C.fail("%s: %s.label must be a string, got %s", p, what, C.describe(l)) end
        if #l < 1 or #l > LABEL_MAX then C.fail("%s: %s.label is %d bytes, 1 to %d allowed", p, what, #l, LABEL_MAX) end
        if not utf8.len(l) then C.fail("%s: %s.label is not valid UTF-8", p, what) end
        if it.onClick ~= nil and type(it.onClick) ~= "function" then C.fail("%s: %s.onClick must be a function or nil, got %s", p, what, C.describe(it.onClick)) end
        out[i] = { key = it.key, label = l, onClick = it.onClick }
    end
    return out
end

-- The texture names a key shows on a device (theme.glyphs).
function HI._glyphNames(device, key)
    local set = theme.glyphs[device] or theme.glyphs.keyboard
    return set[key] or {}
end

-- ---------------------------------------------------------------- widgets (game thread)

local function freeBuilt(bar)
    for _, b in ipairs(bar.built or {}) do if b.ref then pcall(C.free, b.ref) end end
    bar.built = {}
    for id in pairs(bar.internal or {}) do B._internal[id] = nil end
    bar.internal = {}
end

local function glyphTex(device, key, slot, cachedOnly)
    local names = HI._glyphNames(device, key)
    local n = names[slot]
    if not n then return nil, nil end
    return A.get("glyph:" .. n, cachedOnly), n
end

-- One hint widget (a WBP_<Core>Button) in side (HintLeft or HintRight): the glyph, the label (none: icon only), a face
-- only when clickable.
local function addHint(bar, w, side, cls, owner, tagId, entry, label, clickable, padLeft, device)
    local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    C.count()
    local hw = wbl:Create(w, cls, owner)
    if not C.valid(hw) then error("creating a hint (" .. C.BUTTON_SHORT .. ") failed") end
    C.count(); hw:SetTag(X.tagOf(tagId))
    C.count(); hw:SetLabel(label)
    local hv, pr = clickable and HOVER or NONE, clickable and PRESSED or NONE
    C.count(); hw:SetColors(NONE.r, NONE.g, NONE.b, NONE.a, hv.r, hv.g, hv.b, hv.a, pr.r, pr.g, pr.b, pr.a, 2)
    local f = theme.hints.font
    local font = A.get("font:" .. f.font, true)
    if font then C.count(); hw:SetLabelLook(font, f.size, 1, 1, 1, 1, 1, 1, 1, 1, 0)
    else C.count(); hw:SetContentColors(1, 1, 1, 1, 1, 1, 1, 1) end
    local g = theme.hints.glyph
    local tex, name = glyphTex(device, entry.key, entry.slot, true)
    if tex then C.count(); hw:SetIcon(tex, g, g) else bar.pendingGlyph = true end
    entry.shown = tex and name or nil
    local V = C.VIS
    if label == "" then
        C.count(); hw.Box:SetWidthOverride(g)
        C.count(); hw.Box:SetHeightOverride(g)
        C.count(); hw.Label:SetVisibility(V.Collapsed)
        C.count(); hw.IconGap:SetVisibility(V.Collapsed)
    else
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

-- Whether the window shows the bar's B BACK (back on, and the window opened with close = true).
function HI.showsBack(rec)
    local bar = rec and byWindow[rec.id]
    return bar ~= nil and bar.back == true and rec.close == true
end
-- The space the bar takes below the window's content (layout units), 0 without one.
function HI.heightOf(rec)
    if not (rec and byWindow[rec.id]) then return 0 end
    return theme.hints.height + theme.hints.gap
end

-- Builds the bar into its window's live widget (HintBox shown, its two sides cleared and filled). Inside a hook the
-- button class comes from the cache only: a miss leaves it pending for the UI tick.
local function build(bar)
    local rec = C.windows[bar.recId]
    if not (rec and rec.open) then return end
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
    C.count(); hb:SetHeightOverride(theme.hints.height)
    local rule = theme.hints.rule
    pcall(function() C.count(); w.HintRule:SetColorAndOpacity({ R = rule.r, G = rule.g, B = rule.b, A = rule.a }) end)
    local device = F.device()
    bar.device = device
    bar.pendingGlyph = false
    local h = bar.handle
    for i, item in ipairs(bar.items) do
        local names = HI._glyphNames(device, item.key)
        local clickable = item.onClick ~= nil
        for slot = 1, math.max(#names, 1) do
            local tagId = string.format("#hint:%s:%d:%d", bar.id, i, slot)
            local last = slot == math.max(#names, 1)
            local pad = (i > 1 and slot == 1) and theme.hints.itemGap or (slot > 1 and 2 or 0)
            addHint(bar, w, left, cls, owner, tagId, { key = item.key, slot = slot, item = i }, last and item.label or "", clickable, pad, device)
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
        addHint(bar, w, right, cls, owner, tagId, { key = "b", slot = 1, back = true }, St.core("back"), true, 0, device)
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

-- Swaps the glyphs of a built bar to device (no rebuild, no size change); a texture not cached yet waits for the tick.
local function swap(bar, device, cachedOnly)
    bar.device = device
    bar.pendingGlyph = false
    local g = theme.hints.glyph
    for _, e in ipairs(bar.built) do
        local hw = e.ref and C.deref(e.ref)
        if hw then
            local tex, name = glyphTex(device, e.key, e.slot, cachedOnly)
            if tex then
                if e.shown ~= name then
                    C.count(); hw:SetIcon(tex, g, g)
                    e.shown = name
                end
            else bar.pendingGlyph = true end
        end
    end
    S.swaps = S.swaps + 1
end

-- focus.lua's device change: every built bar of this Lua state swaps its glyphs (cache only: inside a key or click).
-- Listened to from this state's first hint bar on (before it, keys and clicks read no device).
local listening = false
local function listen()
    if listening then return end
    listening = true
    F.onDevice(function(device)
        for _, bar in pairs(bars) do
            if #(bar.built or {}) > 0 then
                local ok, err = pcall(swap, bar, device, true)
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
    local dev = F.device()
    if bar.pendingGlyph or dev ~= bar.device then
        -- outside hooks here: textures may load (marked used, so the LoadMap preload keeps them)
        for _, n in ipairs(theme.glyphNames) do pcall(A.get, "glyph:" .. n) end
        local ok, err = pcall(swap, bar, dev, false)
        if not ok then C.warnOnce("hint swap", "hint bar '%s': swapping its glyphs failed: %s", bar.id, firstLine(err)) end
    end
end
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

local function preload()
    if C.inDispatch > 0 or X._inHook() then return end
    for _, n in ipairs(theme.glyphNames) do pcall(A.get, "glyph:" .. n) end
end

function HI.create(opts, ...)
    C.enter("hints.create")
    local p = pre("create")
    if type(opts) ~= "table" then C.fail("%s: expected a table { id, place, items, back }, got %s", p, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", p, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not CREATE_KEYS[k] then C.fail("%s: unknown key %s (valid: back, id, items, place)", p, C.describe(k)) end
    end
    local id = X._validId(opts.id, "hints.create")
    local pl = opts.place
    local winOk = type(pl) == "table" and pl.screen ~= nil
    if winOk then for k in pairs(pl) do if k ~= "screen" then winOk = false end end end
    if not winOk then C.fail("%s: hints need a window (place = { screen = <window> })", p) end
    local rec = type(pl.screen) == "table" and C.windowOf[pl.screen] or nil
    if not rec then C.fail("%s: place.screen is not a window handle (use the handle that screen.open returned)", p) end
    local items = HI._validItems(opts.items, p)
    if opts.back ~= nil and type(opts.back) ~= "boolean" then C.fail("%s: back must be a boolean or nil, got %s", p, C.describe(opts.back)) end
    local back = opts.back ~= false
    if back and rec.close ~= true then
        C.fail("%s: back needs a window opened with close = true (window '%s' has close = false; pass back = false)", p, rec.id)
    end
    local cur = byWindow[rec.id]
    if cur and cur.id ~= id then C.fail("%s: window '%s' already has hint bar '%s' (one per window)", p, rec.id, cur.id) end
    local bar = bars[id]
    if bar and bar.recId ~= rec.id then C.fail("%s: id '%s' is already the hint bar of window '%s'", p, id, bar.recId) end
    A.ensureLoadMapHook()
    preload()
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

function HI.set(h, ...)
    C.enter("hints.set")
    local bar = barOf(h, "set")
    local n = 1 + select("#", ...)
    if n ~= 2 then C.fail("%s: expected 2 arguments (handle, items), got %d", pre("set"), n) end
    bar.items = HI._validItems((...), pre("set"))
    changed(bar)
end

function HI.remove(h, ...)
    C.enter("hints.remove")
    local n = 1 + select("#", ...)
    if n ~= 1 then C.fail("%s: expected 1 argument (handle), got %d", pre("remove"), n) end
    if type(h) == "table" and HI.handleOf[h] and HI.handleOf[h].removed then return end -- idempotent
    local bar = barOf(h, "remove")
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
    if rec and cb.changed then pcall(cb.changed, rec) end
end

function HI.stats()
    local out = {}
    for k, v in pairs(S) do out[k] = v end
    return out
end
HI._S, HI._bars, HI._byWindow = S, bars, byWindow
function HI._reset() for k in pairs(bars) do bars[k] = nil end for k in pairs(byWindow) do byWindow[k] = nil end end -- unit tests
return HI
