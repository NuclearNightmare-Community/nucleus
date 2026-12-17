-- UI-11 (Mod Manager story 4, core 0.10.0, core story 26): choices. Exposed as core.ui.choice on the connect API:
--   create{ id = <string>, options = { <string>, ... }, selected = <index|nil>, onChange = <function>,
--           place = <intent|nil>, enabled = <boolean|nil>, tooltip = <tooltip|nil>, widget = "core" | nil } -> handle
--   get(handle) -> index, option    set(handle, index)              setEnabled(handle, enabled)
--   setVisible(handle, visible)     remove(handle)                  isShown(handle) -> boolean
--   setTooltip(handle, <tooltip> | nil)
--   range{ id = <string|nil>, min, max, step, extra = { <string>, ... } | nil } -> options
--
-- A choice shows one of 1-64 options (each 1-64 bytes) between a previous and a next arrow (WBP_<Core>Choice, generated
-- by CoreGen). An arrow steps one option, with no wrap; at its end it ignores clicks and is collapsed, as on the game's
-- MultipleSelectBox_C (theme choice.ends "collapse": nightmare, which also draws the game's arrow textures), or dimmed
-- ("dim": Polar Night, the < > glyphs; UI design system story 2). The shown option is right from the widget's first frame: core sets it before the widget joins
-- its container. A real arrow click runs onChange(handle, index, option) on the game thread inside pcall, exactly once;
-- set never calls back. A throwing onChange is logged once per choice and the choice keeps working. enabled = false
-- keeps it visible, dimmed (both arrows dimmed, the disabled opacity) and ignores clicks: read-only settings use it.
-- In the game look (the default on menu and screen) the value and the arrows are AlumniSans in the menu's text colours
-- on the worn strip; in the plain look the engine font on a dark box.
--
-- UI design system story 15 (0.47.0): in a Nucleus window under the Polar Night theme, with at most 12 options, the element
-- draws as story 9's drop-down (kind "dropdown", el.fromChoice; el.sopts keeps the option strings) and back as arrows when
-- the theme or the option count changes (CH._fit). Same handle, get / set / onChange; Left / Right steps it (DD._stepEl).
--
-- Core story 33 (0.15.0): widget = "game" is the game's own picker (MultipleSelectBox_C), on game-screen hosts only
-- (directly, or in a row, panel or list there; with no place it starts on createServer's canvas, for a game-style
-- row's control = <handle> to move it into the row). Its element is an internal kind (gchoice): a core-tagged
-- WBP_<Core>Row wrapper with no background holding one picker made with WidgetBlueprintLibrary:Create (a tag on the
-- picker itself would show as its tooltip). The options must be distinct (the picker selects by text); the shown
-- option is the picker's DefaultOption (which its PreConstruct shows again on every re-add or rebuild) and
-- SetSelectedOption once it is in the wrapper. tooltip is refused (help belongs on the row's "?"). enabled = false
-- disables the picker (SetIsEnabled, the disabled opacity) and the hook ignores it. Dispatch: one post-hook per Lua
-- state on each of the picker's two arrow handlers, registered from the UI poll once a game choice exists (re-registered
-- when the class is loaded again), filtered to this state's live pickers; a real change runs onChange once in pcall,
-- with the same debounce and throw rules as the core choice (a click it drops puts the picker back on its option).
--
-- Dispatch: each dependent's Lua state registers one post-hook on <class>:<Core>_OnPrev and one on <Core>_OnNext, by
-- full path, from the UI poll once a choice exists (never inside a hook). The hook ignores other mods' widgets in silence
-- (their tag), a widget that isn't the element's current one, and repeats within 250 ms on the same arrow.
--
-- range builds the options of a bounded number range: extra first (e.g. { "Default" }), then min, min + step, ... up to
-- max, each formatted with as many decimals as step and min have; at most 64 strings in all.
local BASE = (...):gsub("%.ui%.choice$", "")
local C = require(BASE .. ".ui.common")
local H = require(BASE .. ".ui.hud")
local P = require(BASE .. ".ui.place")
local X = require(BASE .. ".ui.text")
local A = require(BASE .. ".ui.assets")
local St = require(BASE .. ".ui.strings")
local G = require(BASE .. ".ui.game") -- core story 33: the game choice's hook check on the game screens' ticks

-- The drop-down module, loaded on first use (dropdown.lua reaches focus.lua, which requires this file).
local function DDmod() return require(BASE .. ".ui.dropdown") end

---@class Nucleus.Ui.ChoiceOpts
---@field id string unique per mod
---@field options string[] 1 to 64 options, each 1 to 64 bytes
---@field selected integer? initial index (default 1)
---@field onChange fun(handle: table, index: integer, option: string) called on a change by the player, on the game thread, inside pcall
---@field place table? placement intent (see core.ui.place); default top-right
---@field enabled boolean? false: visible, dimmed, ignores input (default true)
---@field tooltip (string|table<string,string>)? tooltip text or texts by language (not with widget "game")
---@field widget "core"|"game"? "game" is the game's own picker, on game screens only (default "core")

---@class Nucleus.Ui.ChoiceRangeOpts
---@field id string? checked when given
---@field min number first value
---@field max number last value (not below min)
---@field step number step between values (greater than 0)
---@field extra string[]? extra options put before the numbers

---@class Nucleus.Ui.Choice
local CH = {}
local MAX_OPTIONS, MAX_OPTION_BYTES = 64, 64
local FIT_MAX = 12 -- UI design system story 15: at most this many options draw as a drop-down (its list's visible count)
local DEBOUNCE_US = 250000
local CREATE_KEYS = { id = true, options = true, selected = true, onChange = true, place = true, enabled = true, tooltip = true, widget = true }
local RANGE_KEYS = { id = true, min = true, max = true, step = true, extra = true }
local S = { clicks = 0, dropped = 0, debounced = 0, ignored = 0, throws = 0, hooked = false }

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
local function keyList(t)
    local out = {}
    for k in pairs(t) do out[#out + 1] = k end
    table.sort(out)
    return table.concat(out, ", ")
end

-- ---------------------------------------------------------------- the kind

local function colourKey(c) return string.format("%.4f,%.4f,%.4f,%.4f", c.r, c.g, c.b, c.a) end

-- The arrows: enabled at neither end while the choice is enabled; the on colour is the theme's text colour, the off
-- colour its dimmed one. UI design system story 2: with the theme's choice.ends "collapse" (nightmare) an arrow at an
-- end is collapsed (WBP_<Core>Choice SetEndMode(true), read by SetArrows), as on the game's picker, while it draws the
-- game's texture arrows (el.arrowsDrawn; the glyph fallback keeps today's dimmed ends); a disabled choice keeps both
-- arrows in place, not collapsed (SetEndMode(false) while it is disabled): texture arrows then draw nothing (their
-- Disabled brush has no texture, as the game's), glyphs are dimmed. el.endMode: what the widget has.
local function applyArrows(el, w)
    local prevOn = el.enabled and el.index > 1
    local nextOn = el.enabled and el.index < #el.sopts
    local th = X._themeOf(el)
    local on, off = th.text, th.dimmed
    local collapse = th.choice.ends == "collapse" and el.enabled == true and el.arrowsDrawn == "texture"
    local key = tostring(prevOn) .. tostring(nextOn) .. tostring(collapse) .. colourKey(on) .. colourKey(off)
    if key == el.arrowKey then return end
    if el.endMode ~= collapse then
        -- an old pak keeps the dimmed ends (X._setter's one WARN)
        X._setter("SetEndMode", function() C.count(); w:SetEndMode(collapse) end)
        el.endMode = collapse
    end
    C.count(); w:SetArrows(prevOn, nextOn, on.r, on.g, on.b, on.a, off.r, off.g, off.b, off.a)
    el.arrowKey = key
end

local function applyValue(el, w)
    local t = el.sopts[el.index]
    if t == el.shownText then return end
    C.count(); w:SetValueText(t)
    el.shownText = t
end

local function applyEnabled(el, w)
    if el.appliedEnabled == el.enabled then return end
    C.count(); w:SetRenderOpacity(el.enabled and 1 or X._themeOf(el).disabledOpacity)
    el.appliedEnabled = el.enabled
end

-- The look (UI design system story 1): the theme's value role on the worn strip (nightmare) or on its flat control
-- colour (Polar Night); a game asset that can't be loaded leaves the flat look (assets.lua warned once). Then the values
-- the widget bakes in (its Frame's minimum width, its arrows' hover and pressed brushes) where the theme's differ.
local function setValueFont(w, font, size, c)
    C.count(); w:SetValueLook(font, size, c.r, c.g, c.b, c.a)
end
-- UI design system story 2 (G4, G13): the theme's arrows (choice.arrows: the game's arrow_left / arrow_right textures
-- with their tints and padding, SetArrowTextures; else the < > glyphs, SetArrowGlyphs), what an arrow at an end does
-- (choice.ends: "collapse" hides it, SetEndMode(true), so the value moves as on the game's picker; "dim" dims it), the
-- value's padding (SetValuePadding) and the click sound on both arrows (SetSounds). All of them are set on every fresh
-- widget and theme change, so a window reopened in another theme shows that theme's. A texture missed inside a hook:
-- the glyphs until the next UI tick; one that can't be loaded: the glyphs (assets.lua's one WARN). An old pak keeps
-- today's arrows (X._setter's one WARN). el.fiKey: the theme it shows; el.arrowsDrawn: "texture" | "glyph".
local fidelityLater -- below
local function fidelity(el, w)
    local th = X._themeOf(el)
    if el.fiKey == th.name then return end
    local ch = th.choice
    local drawn, pending = "glyph", false
    if ch.arrows == "texture" then
        local l, wl = A.get("tex:arrow-left")
        local r, wr = A.get("tex:arrow-right")
        if l and r then
            local t, a, p, q, s = ch.arrowTint, ch.arrowAlpha, ch.arrowPad, ch.arrowPressedPad, ch.arrowSize
            if X._setter("SetArrowTextures", function()
                C.count(); w:SetArrowTextures(l, r, s.w, s.h, t.r, t.g, t.b, a.normal, a.hovered, a.pressed, p.l, p.t, p.r, p.b, q.t, q.b)
            end) then drawn = "texture" end
        elseif wl == "uncached" or wr == "uncached" then pending = true end
    end
    if drawn == "glyph" then X._setter("SetArrowGlyphs", function() C.count(); w:SetArrowGlyphs() end) end
    el.arrowsDrawn = drawn
    el.endMode = nil -- applyArrows sets the theme's end mode (SetEndMode) before its SetArrows
    local vp = ch.valuePad
    X._setter("SetValuePadding", function() C.count(); w:SetValuePadding(vp.l, vp.t, vp.r, vp.b) end)
    el.arrowKey = nil -- SetEndMode and SetArrows again: the end mode decides an end arrow's visibility there
    el.bakedKey = nil -- and the arrows' hover and pressed tints over the glyphs (X._applyBaked)
    X._applySounds(el, w, th, fidelityLater)
    if pending then X._laterAlso(el, fidelityLater) else el.fiKey = th.name end
end
fidelityLater = function(el, w)
    el.fiKey = nil
    fidelity(el, w)
    X._applyBaked(el, w)
    applyArrows(el, w)
end
CH._fidelity = fidelity

local function look(el, w)
    X._controlLook(el, w, setValueFont)
    fidelity(el, w) -- before the baked tints: SetArrowGlyphs puts the generator's arrow style back
    X._applyBaked(el, w)
end

X.KIND.choice = {
    pkg = C.CHOICE_PKG, short = C.CHOICE_SHORT, cls = C.CHOICE_CLASS,
    content = function(el, w, fresh)
        if fresh then el.shownText, el.arrowKey, el.appliedEnabled = nil, nil, true end
        applyValue(el, w)
        applyEnabled(el, w)
        X._applyTooltip(el, w, fresh)
    end,
    style = function(el, w, fresh)
        if fresh then el.lookKey, el.arrowKey, el.bakedKey, el.fiKey, el.arrowsDrawn, el.soundKey, el.endMode = nil, nil, nil, nil, nil, nil, nil end
        el.chipOn = nil -- core story 39: a re-style draws its own background (the UI tick puts a focus chip back)
        local ok, err = pcall(look, el, w)
        if not ok then C.warnOnce("look:" .. el.id, "choice '%s': its look was not applied (is %s's pak current?): %s", el.id, C.NAME, firstLine(err)) end
        applyArrows(el, w) -- the arrows' colour follows the look
    end,
}

local function refresh(el)
    local w = X._liveWidget(el)
    if not w then return end
    local ok, err = pcall(function()
        applyValue(el, w)
        applyArrows(el, w)
        applyEnabled(el, w)
    end)
    if not ok then C.warnOnce("choice:" .. el.id, "choice '%s': update failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(err)) end
end

-- ---------------------------------------------------------------- the arrows' hooks (one each per Lua state)

local function chainVisible(el)
    local n = 0
    while el and n < 4 do
        if not el.visible then return false end
        el, n = el.panel, n + 1
    end
    return true
end

local function step(ctx, delta)
    local w = ctx:get()
    if not C.valid(w) then return end
    local tag = X._readTag(w, "choice")
    local mine = C.LOWER .. ":" .. C.modTag .. ":"
    if not tag or tag:sub(1, #mine) ~= mine then S.ignored = S.ignored + 1 return end -- another mod's choice
    local el = C.els[tag:sub(#mine + 1)]
    if not el or el.removed or el.kind ~= "choice" then S.ignored = S.ignored + 1 return end
    local cur = el.ref and C.deref(el.ref)
    if not cur or cur:GetAddress() ~= w:GetAddress() then S.ignored = S.ignored + 1 return end -- not its live widget
    C.used(el) -- core story 27: a window's focus follows the mouse
    return CH._stepEl(el, w, delta)
end

-- Core story 27: one step of a validated choice (an arrow click, or Left / Right on the focused choice): the same
-- enabled, visibility, debounce and end-of-range rules, onChange once.
function CH._stepEl(el, w, delta)
    if el.kind == "dropdown" then return DDmod()._stepEl(el, w, delta) end -- story 15: a choice drawn as a drop-down
    if not el.enabled or not chainVisible(el) then S.dropped = S.dropped + 1 return end
    -- A repeat within 250 ms on the same arrow is one click; each arrow has its own time, set only by a click that
    -- changed the option (an inert end arrow's click never delays the other arrow).
    local now = C.micros()
    el.lastStep = el.lastStep or {}
    local last = el.lastStep[delta]
    if last and now - last < DEBOUNCE_US then S.debounced = S.debounced + 1 return end
    local new = el.index + delta
    if new < 1 or new > #el.sopts then S.dropped = S.dropped + 1 return end -- no wrap: the arrow at its end is inert
    el.lastStep[delta] = now
    el.index = new
    S.clicks = S.clicks + 1
    C.inDispatch = C.inDispatch + 1
    local okA, errA = pcall(function() applyValue(el, w) applyArrows(el, w) end)
    C.inDispatch = C.inDispatch - 1
    if not okA then C.warnOnce("choice:" .. el.id, "choice '%s': showing its option failed: %s", el.id, firstLine(errA)) end
    if C.debugOn() then C.log.debug("ui choice '%s' -> %d", el.id, new) end
    local ok, err = C.callDependent(el.onChange, el.handle, new, el.sopts[new]) -- core story 37: no load inside the hook
    if not ok then
        S.throws = S.throws + 1
        if not el.warnedChange then
            el.warnedChange = true
            C.log.warn("choice '%s' onChange: %s", el.id, firstLine(err))
        end
    end
end

local function onPrev(ctx)
    local ok, err = pcall(step, ctx, -1)
    if not ok then C.warnOnce("choice dispatch", "choice click handling failed: %s (further failures not logged)", firstLine(err)) end
end
local function onNext(ctx)
    local ok, err = pcall(step, ctx, 1)
    if not ok then C.warnOnce("choice dispatch", "choice click handling failed: %s (further failures not logged)", firstLine(err)) end
end

-- From the UI poll (never inside a hook), once a choice exists and its class is loaded.
local function ensureHooks()
    if S.hooked or X._inHook() then return S.hooked end
    if not X._classOf("choice") then
        C.warnOnce("choice hook class", "choice clicks can't be hooked yet: %s is not loaded (is Content/Paks/LogicMods/%s.pak installed?); retried at the next poll", C.CHOICE_CLASS, C.NAME)
        return false
    end
    local okP, errP = pcall(RegisterHook, C.PREV_FN, onPrev)
    local okN, errN = pcall(RegisterHook, C.NEXT_FN, onNext)
    if okP and okN then
        S.hooked = true
        C.log.debug("ui choice hooks registered on %s and %s", C.PREV_FN, C.NEXT_FN)
    else
        S.hooked = true -- a half-registered pair would double one arrow on a retry; one WARN instead
        C.warnOnce("choice hook", "choice arrows: RegisterHook failed: %s", firstLine(okP and errN or errP))
    end
    return S.hooked
end
H._host{ poll = function() end, reset = function() end, dispatch = function()
    if S.hooked then return nil end
    for _, el in ipairs(C.order) do
        if el.kind == "choice" and not el.removed then ensureHooks() return nil end
    end
    return nil
end }
-- UI design system story 15: a swap that waited for its class (the UI tick, outside any hook, tries it again)
H._host{ poll = function() end, reset = function() end, dispatch = function()
    if X._inHook() then return nil end
    for _, el in ipairs(C.order) do
        if el.fitRetry and not el.removed then CH._fit(el) end
    end
    return nil
end }

-- ---------------------------------------------------------------- core story 33: the game's picker (widget = "game")
local GS = { clicks = 0, dropped = 0, debounced = 0, ignored = 0, throws = 0, hookKey = nil, hookedOk = false, hookChecks = 0, needCheck = false, ticking = {} }
local WBL = "/Script/UMG.Default__WidgetBlueprintLibrary"

local function classNameOf(w)
    local ok, n = pcall(function() return w:GetClass():GetFName():ToString() end)
    return ok and n or nil
end
local function msbOf(el)
    if not el.msbRef then return nil end
    local ok, o = pcall(C.deref, el.msbRef)
    return ok and o or nil
end
local function optionsKey(opts) return table.concat(opts, "\0") end
local function selectedOf(m)
    local ok, i = pcall(function() return m:GetSelectedIndex() end)
    return ok and math.tointeger(tonumber(i)) or nil
end

-- The picker shows el.index: DefaultOption (what PreConstruct shows on every re-add) and the selection now.
local function gShow(el, m)
    C.count(); m.DefaultOption = el.options[el.index]
    if selectedOf(m) ~= el.index - 1 then C.count(); m:SetSelectedOption(el.index - 1) end
    el.shownIndex = el.index
end
local function gEnabled(el, m)
    if el.appliedEnabled == el.enabled then return end
    C.count(); m:SetIsEnabled(el.enabled)
    C.count(); m:SetRenderOpacity(el.enabled and 1 or X._themeOf(el).disabledOpacity)
    el.appliedEnabled = el.enabled
end

-- A new picker with el's options into the wrapper w's HBox (raises).
local function newPicker(el, w)
    local cls, why = A.get("cls:msb")
    if not cls then return nil, why end -- assets.lua warned once (missing); the choice shows nothing
    local s = X._attachHostObj()
    C.count()
    local m = StaticFindObject(WBL):Create(s or w, cls, X._ownerFor(w))
    if not C.valid(m) then error("creating " .. C.MSB_SHORT .. " failed", 0) end
    for _, o in ipairs(el.options) do C.count(); m:AddOption(o, {}) end
    C.count(); m.DefaultOption = el.options[el.index]
    C.count()
    local slot = w.HBox:AddChild(m)
    -- the picker fills its wrapper, as the game's fills its row's control slot (its ScaleBox then scales like the game's)
    pcall(function() C.count(); slot:SetSize({ SizeRule = 1, Value = 1 }) end)
    el.itemsKey, el.appliedEnabled = optionsKey(el.options), nil
    return m
end

-- The wrapper's picker (its HBox's first child), or nil.
local function pickerIn(w)
    local ok, m = pcall(function()
        local hb = w.HBox
        if hb:GetChildrenCount() < 1 then return nil end
        return hb:GetChildAt(0)
    end)
    if ok and C.valid(m) and classNameOf(m) == C.MSB_SHORT then return m end
    return nil
end

local function keepRef(el, m)
    local cur = msbOf(el)
    if cur and cur:GetAddress() == m:GetAddress() then return end
    if el.msbRef then pcall(C.free, el.msbRef); el.msbRef = nil end
    local ok, h = pcall(C.ref, m)
    if ok then el.msbRef = h end
end

X.KIND.gchoice = {
    pkg = C.ROW_PKG, short = C.ROW_SHORT, cls = C.ROW_CLASS,
    content = function(el, w, fresh)
        if fresh then el.appliedEnabled, el.itemsKey = nil, nil end
        local m = not fresh and pickerIn(w) or nil
        if m and el.itemsKey ~= optionsKey(el.options) then -- new options (a create with the same id): a new picker
            pcall(function() C.count(); m:RemoveFromParent() end)
            m = nil
        end
        if not m then
            m = newPicker(el, w)
            if not m then return end
        end
        keepRef(el, m)
        gShow(el, m)
        gEnabled(el, m)
        GS.needCheck = true
    end,
    style = function() end, -- the wrapper has no background; the picker draws itself
}

local function gRefresh(el)
    local w = X._liveWidget(el)
    if not w then return end
    local ok, err = pcall(X.KIND.gchoice.content, el, w, false)
    if not ok then C.warnOnce("choice:" .. el.id, "choice '%s': update failed: %s", el.id, firstLine(err)) end
end

-- A click on one of a picker's arrows (post-hook: the picker already moved). delta: +1 next, -1 previous.
local function gStep(ctx, delta)
    local m = ctx:get()
    if not C.valid(m) then return end
    local a = m:GetAddress()
    local el = nil
    for _, e in ipairs(C.order) do
        if e.kind == "gchoice" and not e.removed and e.msbRef then
            local cur = msbOf(e)
            if cur and cur:GetAddress() == a then el = e break end
        end
    end
    if not el then GS.ignored = GS.ignored + 1 return end -- the game's own picker, another mod's, or a stale one
    local i = selectedOf(m)
    local new = i and i + 1
    local function back()
        pcall(function() C.count(); m.DefaultOption = el.options[el.index]; C.count(); m:SetSelectedOption(el.index - 1) end)
    end
    if not new or new == el.index then GS.dropped = GS.dropped + 1 return end
    if not el.enabled or not chainVisible(el) or new < 1 or new > #el.options then back(); GS.dropped = GS.dropped + 1 return end
    local now = C.micros()
    el.lastStep = el.lastStep or {}
    local last = el.lastStep[delta]
    if last and now - last < DEBOUNCE_US then back(); GS.debounced = GS.debounced + 1 return end
    el.lastStep[delta] = now
    el.index, el.shownIndex = new, new
    pcall(function() C.count(); m.DefaultOption = el.options[new] end)
    GS.clicks = GS.clicks + 1
    C.used(el)
    if C.debugOn() then C.log.debug("ui game choice '%s' -> %d", el.id, new) end
    local ok, err = C.callDependent(el.onChange, el.handle, new, el.options[new])
    if not ok then
        GS.throws = GS.throws + 1
        if not el.warnedChange then
            el.warnedChange = true
            C.log.warn("choice '%s' onChange: %s", el.id, firstLine(err))
        end
    end
end
local function onGNext(ctx)
    local ok, err = pcall(gStep, ctx, 1)
    if not ok then C.warnOnce("game choice dispatch", "game choice click handling failed: %s (further failures not logged)", firstLine(err)) end
end
local function onGPrev(ctx)
    local ok, err = pcall(gStep, ctx, -1)
    if not ok then C.warnOnce("game choice dispatch", "game choice click handling failed: %s (further failures not logged)", firstLine(err)) end
end

-- From the poll (a game screen's opened and ticks; never inside a hook), once a game choice exists: the picker's class
-- loaded (GetAsset), its arrow handlers hooked, again when the class was loaded anew (keyed by the next handler's address).
local function anyGameChoice()
    for _, el in ipairs(C.order) do if el.kind == "gchoice" and not el.removed then return true end end
    return false
end
local function ensureGameHooks()
    if X._inHook() or not anyGameChoice() then return end
    GS.hookChecks = GS.hookChecks + 1
    local cls = A.get("cls:msb")
    if not cls then return end
    local fn = C.found(C.MSB_NEXT_FN)
    if not fn then
        C.warnOnce("game choice hook fn", "game choice arrows: %s is not there (the game changed its picker?); game choices' clicks don't call onChange", C.MSB_NEXT_FN)
        return
    end
    local okK, key = pcall(C.addr, fn)
    if not okK or key == GS.hookKey then return end
    local okN, errN = pcall(RegisterHook, C.MSB_NEXT_FN, onGNext)
    local okP, errP = pcall(RegisterHook, C.MSB_PREV_FN, onGPrev)
    GS.hookKey = key -- a half-registered pair is not tried again (it would double one arrow); one WARN instead
    GS.hookedOk = okN and okP
    if okN and okP then C.log.debug("ui game choice hooks registered on %s's arrows", C.MSB_SHORT)
    else C.warnOnce("game choice hook", "game choice arrows: RegisterHook failed: %s", firstLine(okN and errP or errN)) end
end
local function watchGame(host)
    if GS.ticking[host] then return end
    GS.ticking[host] = true
    G._watch(host, function(_, info)
        if info.event ~= "opened" then return end
        GS.needCheck = true
        local ok, err = pcall(ensureGameHooks)
        if not ok then C.warnOnce("game choice hook check", "game choice arrows: the hook check failed: %s", firstLine(err)) end
    end)
    G._ticker(host, function()
        if not GS.needCheck then return end
        GS.needCheck = false
        local ok, err = pcall(ensureGameHooks)
        if not ok then C.warnOnce("game choice hook check", "game choice arrows: the hook check failed: %s", firstLine(err)) end
    end)
end

-- ---------------------------------------------------------------- UI design system story 15: a choice as a drop-down

-- The kind a (core-widget) choice draws as: "dropdown" when its theme is Polar Night, it sits in a Nucleus window (not the
-- menu, the HUD, the Journal or a game screen) and has at most FIT_MAX options; else "choice". probe: the element, or a
-- stand-in { place, panel, style } for one not made yet; n: its option count.
local function wantKind(probe, n)
    if n > FIT_MAX then return "choice" end
    local okH, host = pcall(C.hostOf, probe)
    if not (okH and C.windowOfHost(host)) then return "choice" end
    return C.themeNameOf(probe) == "polar-night" and "dropdown" or "choice"
end

-- Puts el's kind right for its theme, host and option count, in place (X._swapKind): returns "swapped", "same", "none"
-- (not a core-widget choice) or "failed" (one WARN, the element stays as it was; a class that isn't loaded yet is tried
-- again on the next UI ticks, up to 30). Never raises.
function CH._fit(el)
    if el.removed or not (el.kind == "choice" or el.fromChoice) then return "none" end
    local want = wantKind(el, #el.sopts)
    if want == el.kind then el.fitRetry, el.fitTries = nil, nil return "same" end
    local dd = DDmod()
    if el.kind == "dropdown" and el.open then dd._closeList("api") end
    local was = { options = el.options, fromChoice = el.fromChoice, width = el.width, kind = el.kind }
    local ok, res, why = pcall(X._swapKind, el, want, function()
        if want == "dropdown" then
            el.options, el.fromChoice, el.width = dd._optionsOf(el.sopts), true, nil
        else
            el.options, el.fromChoice, el.width = el.sopts, nil, nil
        end
    end)
    if ok and res then
        el.fitRetry, el.fitTries = nil, nil
        if want == "dropdown" then pcall(dd._ensureList, #el.options) end -- its list's elements before any click
        return "swapped"
    end
    if el.kind ~= want then -- nothing swapped (or it failed half way): the element as it was
        el.options, el.fromChoice, el.width = was.options, was.fromChoice, was.width
    end
    local tries = (el.fitTries or 0) + 1
    el.fitTries = tries
    el.fitRetry = ok and tries < 30 or nil
    C.warnOnce("choice fit:" .. el.id, "choice '%s': drawing it as a %s failed (is %s's pak current?): %s", el.id,
        want == "dropdown" and "drop-down" or "choice", C.NAME, firstLine(ok and why or res))
    return "failed"
end
X._fitChoice = CH._fit

-- ---------------------------------------------------------------- validation

local function validOptions(v, pre)
    if type(v) ~= "table" then C.fail("%s: options must be a list of 1 to %d strings, got %s", pre, MAX_OPTIONS, C.describe(v)) end
    local n = 0
    for k in pairs(v) do
        n = n + 1
        if math.type(k) ~= "integer" or k < 1 then C.fail("%s: options must be a list (keys 1..n), got the key %s", pre, C.describe(k)) end
    end
    if n == 0 then C.fail("%s: options is empty (1 to %d strings)", pre, MAX_OPTIONS) end
    if n > MAX_OPTIONS then C.fail("%s: options has %d entries, at most %d", pre, n, MAX_OPTIONS) end
    local out = {}
    for i = 1, n do
        local o = v[i]
        if o == nil then C.fail("%s: options must be a list (keys 1..n), it has a hole at %d", pre, i) end
        if type(o) ~= "string" or #o < 1 or #o > MAX_OPTION_BYTES then
            C.fail("%s: options[%d] must be a string of 1 to %d bytes, got %s", pre, i, MAX_OPTION_BYTES, C.describe(o))
        end
        out[i] = o
    end
    return out
end

local function validIndex(v, n, pre, what)
    if math.type(v) ~= "integer" or v < 1 or v > n then
        C.fail("%s: %s must be an integer from 1 to %d, got %s", pre, what, n, C.describe(v))
    end
    return v
end

local function validBool(v, pre, what, default)
    if v == nil then return default end
    if type(v) ~= "boolean" then C.fail("%s: %s must be a boolean or nil, got %s", pre, what, C.describe(v)) end
    return v
end

-- ---------------------------------------------------------------- public

---Creates a choice (a picker with arrows), or updates the one with the same id.
---@param opts Nucleus.Ui.ChoiceOpts
---@param ... any no further arguments (extra ones raise)
---@return table handle choice handle
---@since 0.10.0
function CH.create(opts, ...)
    C.enter("choice.create")
    local pre = C.UI .. ".choice.create"
    if type(opts) ~= "table" then C.fail("%s: expected a table { id = ..., options = ..., selected = ..., onChange = ..., place = ... }, got %s", pre, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", pre, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not CREATE_KEYS[k] then C.fail("%s: unknown key %s (valid: %s)", pre, C.describe(k), keyList(CREATE_KEYS)) end
    end
    local id = X._validId(opts.id, "choice.create")
    local game = false
    if opts.widget ~= nil then
        if opts.widget == "game" then game = true
        elseif opts.widget ~= "core" then C.fail("%s: unknown widget %s (valid: core)", pre, C.describe(opts.widget)) end
    end
    local options = validOptions(opts.options, pre)
    if game then
        -- core story 33: the game's picker selects by text, so its options must be distinct
        local seen = {}
        for i, o in ipairs(options) do
            if seen[o] then C.fail("%s: options[%d] %s repeats options[%d] (widget 'game' needs distinct options: the game's picker selects by text)", pre, i, C.describe(o), seen[o]) end
            seen[o] = i
        end
        if opts.tooltip ~= nil then C.fail("%s: tooltip is not available with widget 'game' (put the help on its game-style row: row.create{ help = ... })", pre) end
    end
    local index = opts.selected == nil and 1 or validIndex(opts.selected, #options, pre, "selected")
    if type(opts.onChange) ~= "function" then C.fail("%s: onChange must be a function, got %s", pre, C.describe(opts.onChange)) end
    local enabled = validBool(opts.enabled, pre, "enabled", true)
    local tooltip = St.validateTooltip(opts.tooltip, pre)
    if opts.place ~= nil and type(opts.place) ~= "table" then C.fail("%s: place must be a table or nil, got %s", pre, C.describe(opts.place)) end
    -- core story 33: a game choice with no place starts on the first game screen's canvas (a game-style row's control
    -- moves it into the row)
    local intent = opts.place or (game and { host = "createServer", corner = "top-right" } or { corner = "top-right" })
    local place = P.validate(intent)
    if game then X._checkGameOnly(nil, place, "choice.create", false, "gchoice") end
    if not place.panelEl then X.checkHost("choice", place.host, "choice.create") end
    X._checkTipHost("choice", place.panelEl and C.hostOf(place.panelEl) or place.host, tooltip ~= nil)
    local kind = game and "gchoice" or "choice"
    local prior = C.els[id]
    if prior and not prior.removed and (prior.kind == "choice" or prior.kind == "gchoice" or prior.fromChoice)
        and (prior.fromChoice and "choice" or prior.kind) ~= kind then
        C.fail("%s: id '%s' is already a choice with widget '%s'; remove it first to change its widget", pre, id, prior.kind == "gchoice" and "game" or "core")
    end
    local el = X._existing(id, kind, "choice.create")
    if el and game then
        el.options, el.sopts, el.index, el.onChange, el.enabled = options, options, index, opts.onChange, enabled
        gRefresh(el)
        P.place(el.handle, intent)
        return el.handle
    end
    if el then
        -- Same id: the new options, selection, callback, enabled state, tooltip and intent; visibility unchanged.
        -- Story 15: a choice drawn as a drop-down keeps the drop-down's options, and the new count may swap its kind.
        el.sopts, el.index, el.onChange, el.enabled, el.tooltip = options, index, opts.onChange, enabled, tooltip
        el.options = el.kind == "dropdown" and DDmod()._optionsOf(options) or options
        if CH._fit(el) ~= "swapped" then
            if el.kind == "dropdown" then DDmod()._refit(el) else refresh(el) end
        end
        local w = X._liveWidget(el)
        if w then
            local okT, errT = pcall(X._applyTooltip, el, w, false)
            if not okT then C.warnOnce("choice:" .. el.id, "choice '%s': tooltip not applied (is %s's pak current?): %s", el.id, C.NAME, firstLine(errT)) end
        end
        P.place(el.handle, intent)
        return el.handle
    end
    if place.panelEl then X._checkJoin(place.panelEl, "choice", "choice.create", nil, tooltip ~= nil) end
    A.ensureLoadMapHook()
    -- Story 15: in a Nucleus window under the Polar Night theme, with at most FIT_MAX options, it is made as a drop-down (its
    -- class loaded; else a choice now and the UI tick tries again)
    local fields = { options = options, sopts = options, index = index, onChange = opts.onChange, enabled = enabled, tooltip = tooltip,
        style = X.resolveStyle(nil, "choice") }
    local makeKind, retry = kind, false
    if not game and wantKind({ place = place, panel = place.panelEl, style = {} }, #options) == "dropdown" then
        if X._classOf("dropdown") then
            makeKind, fields.options, fields.fromChoice = "dropdown", DDmod()._optionsOf(options), true
        else
            retry = true
        end
    end
    el = X._new(makeKind, id, fields, place)
    if makeKind == "dropdown" then pcall(DDmod()._ensureList, #options) end
    if retry then el.fitRetry = true end
    if game then
        watchGame(C.hostOf(el))
        GS.needCheck = true
    end
    return el.handle
end

---The selected option.
---@param h table choice handle
---@param ... any no further arguments (extra ones raise)
---@return integer index
---@return string option
---@since 0.10.0
function CH.get(h, ...)
    C.enter("choice.get")
    local el = C.element(h, "choice.get", "choice")
    if select("#", ...) > 0 then C.fail("%s.choice.get: expected 1 argument (handle), got %d", C.UI, 1 + select("#", ...)) end
    return el.index, el.sopts[el.index]
end

---Selects an option; never calls `onChange`.
---@param h table choice handle
---@param index integer 1 to the option count
---@param ... any no further arguments (extra ones raise)
---@since 0.10.0
function CH.set(h, index, ...)
    C.enter("choice.set")
    local el = C.element(h, "choice.set", "choice")
    if select("#", ...) > 0 then C.fail("%s.choice.set: expected 2 arguments (handle, index), got %d", C.UI, 2 + select("#", ...)) end
    validIndex(index, #el.sopts, C.UI .. ".choice.set", "index")
    if index == el.index then return end -- no UObject call
    el.index = index
    if el.kind == "gchoice" then gRefresh(el) elseif el.kind == "dropdown" then DDmod()._applyIndex(el) else refresh(el) end
end

---Enables or disables the choice.
---@param h table choice handle
---@param enabled boolean
---@since 0.10.0
function CH.setEnabled(h, enabled)
    C.enter("choice.setEnabled")
    local el = C.element(h, "choice.setEnabled", "choice")
    if type(enabled) ~= "boolean" then C.fail("%s.choice.setEnabled: enabled must be a boolean, got %s", C.UI, C.describe(enabled)) end
    if enabled == el.enabled then return end
    el.enabled = enabled
    if el.kind == "gchoice" then gRefresh(el) elseif el.kind == "dropdown" then DDmod()._applyEnabled(el) else refresh(el) end
    X._hostChanged(C.hostOf(el)) -- core story 27: a disabled focused element hands keyboard focus on
end

---Shows or hides the choice.
---@param h table choice handle
---@param visible boolean
---@since 0.10.0
function CH.setVisible(h, visible)
    C.enter("choice.setVisible")
    local el = C.element(h, "choice.setVisible", "choice")
    if type(visible) ~= "boolean" then C.fail("%s.choice.setVisible: visible must be a boolean, got %s", C.UI, type(visible)) end
    if el.kind == "dropdown" and not visible and el.open then DDmod()._closeList("api") end -- story 15
    X._setVisible(el, visible)
end

---Removes the choice (idempotent).
---@param h table choice handle
---@since 0.10.0
function CH.remove(h)
    C.enter("choice.remove")
    if type(h) == "table" and C.removedHandle[h] then return end -- idempotent
    local el = C.element(h, "choice.remove", "choice")
    X._remove(el)
end

---Whether the choice is drawn now.
---@param h table choice handle
---@return boolean
---@since 0.10.0
function CH.isShown(h)
    C.enter("choice.isShown")
    local el = C.element(h, "choice.isShown", "choice")
    return X._shown(el)
end

---Sets or clears the choice's tooltip (a choice with widget "game" takes none).
---@param h table choice handle
---@param ... any the tooltip, one argument: string|table<string,string>|nil
---@overload fun(h: table, tooltip: string|table<string,string>|nil)
---@since 0.10.0
function CH.setTooltip(h, ...)
    -- core story 33: a game choice has no tooltip of its own (its game-style row's "?" has the help)
    local gel = type(h) == "table" and C.handleOf[h] or nil
    if gel and gel.kind == "gchoice" then
        C.enter("choice.setTooltip")
        local n = 1 + select("#", ...)
        if n > 2 then C.fail("%s.choice.setTooltip: expected 2 arguments (handle, tooltip), got %d", C.UI, n) end
        if (...) ~= nil then
            C.fail("%s.choice.setTooltip: choice '%s' has widget 'game', which takes no tooltip (put the help on its game-style row: row.setHelp)", C.UI, gel.id)
        end
        return
    end
    return X._setTooltipOf("choice", h, (...), 1 + select("#", ...))
end

-- ---------------------------------------------------------------- range

local function finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end

-- Decimals a number shows in %.10g (0 for an integer value), at most 6.
local function decimalsOf(v)
    local s = string.format("%.10g", v)
    if s:find("e", 1, true) then return 6 end
    local frac = s:match("%.(%d+)$")
    return frac and math.min(#frac, 6) or 0
end
CH._decimalsOf = decimalsOf

-- The number shown for value v with d decimals ("-0" never shown).
local function fmt(v, d)
    local s = string.format("%." .. d .. "f", v)
    if s:match("^%-0%.?0*$") then s = s:sub(2) end
    return s
end
CH._fmt = fmt

---Builds the option strings for a numeric range, for `create`'s `options`.
---@param opts Nucleus.Ui.ChoiceRangeOpts
---@param ... any no further arguments (extra ones raise)
---@return string[] options `extra` first, then min to max by step
---@since 0.10.0
function CH.range(opts, ...)
    C.enter("choice.range")
    local pre = C.UI .. ".choice.range"
    if type(opts) ~= "table" then C.fail("%s: expected a table { min = ..., max = ..., step = ..., extra = ... }, got %s", pre, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", pre, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not RANGE_KEYS[k] then C.fail("%s: unknown key %s (valid: %s)", pre, C.describe(k), keyList(RANGE_KEYS)) end
    end
    if opts.id ~= nil then X._validId(opts.id, "choice.range") end
    for _, k in ipairs({ "min", "max", "step" }) do
        if not finite(opts[k]) then C.fail("%s: %s must be a finite number, got %s", pre, k, C.describe(opts[k])) end
    end
    local min, max, stp = opts.min, opts.max, opts.step
    if stp <= 0 then C.fail("%s: step must be greater than 0, got %s", pre, C.describe(stp)) end
    if min > max then C.fail("%s: min (%s) is greater than max (%s)", pre, C.describe(min), C.describe(max)) end
    local extra = {}
    if opts.extra ~= nil then
        if type(opts.extra) ~= "table" then C.fail("%s: extra must be a list of strings or nil, got %s", pre, C.describe(opts.extra)) end
        local n = 0
        for k in pairs(opts.extra) do
            n = n + 1
            if math.type(k) ~= "integer" or k < 1 then C.fail("%s: extra must be a list (keys 1..n), got the key %s", pre, C.describe(k)) end
        end
        for i = 1, n do
            local o = opts.extra[i]
            if type(o) ~= "string" or #o < 1 or #o > MAX_OPTION_BYTES then
                C.fail("%s: extra[%d] must be a string of 1 to %d bytes, got %s", pre, i, MAX_OPTION_BYTES, C.describe(o))
            end
            extra[i] = o
        end
    end
    local count = math.floor((max - min) / stp + 1e-9) + 1
    if count + #extra > MAX_OPTIONS then
        C.fail("%s: the range has %.0f options%s, at most %d", pre, count + #extra, #extra > 0 and string.format(" (%d extra)", #extra) or "", MAX_OPTIONS)
    end
    local d = math.max(decimalsOf(stp), decimalsOf(min))
    local out = {}
    for i, o in ipairs(extra) do out[i] = o end
    for k = 0, count - 1 do out[#out + 1] = fmt(min + k * stp, d) end
    return out
end

function CH.stats()
    return { clicks = S.clicks, dropped = S.dropped, debounced = S.debounced, ignored = S.ignored, throws = S.throws, hooked = S.hooked,
        -- core story 33: the game choices' arrow clicks
        gameClicks = GS.clicks, gameDropped = GS.dropped, gameDebounced = GS.debounced, gameIgnored = GS.ignored, gameThrows = GS.throws,
        gameHooked = GS.hookedOk }
end
CH._prev, CH._next, CH._S, CH._ensureHooks = onPrev, onNext, S, ensureHooks -- unit tests
CH._gNext, CH._gPrev, CH._GS, CH._ensureGameHooks = onGNext, onGPrev, GS, ensureGameHooks -- unit tests (core story 33)
return CH
