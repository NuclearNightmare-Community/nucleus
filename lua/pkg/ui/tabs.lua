-- Core story 55 (core 0.36.0, feature ui.tabs): a tab bar, its own element. Exposed as core.ui.tabs:
--   create{ id = <string>, place = <intent|nil>, tabs = { { id, label, badge = <string|nil>, disabled = <boolean|nil> },
--           ... 1 to 8 }, selected = <tab id>, onSelect = fn(id, how), keys = <boolean|nil> } -> handle
--   select(handle, id)              the selection, without onSelect
--   selected(handle) -> id
--   setBadge(handle, id, text|nil)  a short text after the label (0 to 8 bytes; nil or "" shows none)
--   setDisabled(handle, id, bool)   a disabled tab is dim, takes no click or hover, isn't focusable and keys skip it;
--                                   disabling the selected tab raises
--   setKeys(handle, bool)           LB/RB and Q/E on (true) or off (a dependent's own key capture or rebinding)
--   remove(handle)
--
-- Tab ids match ^[%w_.-]{1,32}$ and are unique in the bar; labels are 1 to 32 bytes. selected names an enabled tab.
-- The bar is placed with any intent of a host with a cursor (default the top-left corner) or put in a panel; never in a
-- row or a list. It is one WBP_<Core>Panel (its HBox) holding one WBP_<Core>Tab per tab, which this module builds and
-- tags itself (a tab is not an element: the bar is). The focused-row band and the focus chip never draw on it.
--
-- Looks (theme.tabs): idle text; hover or focus: a 2-unit red underline and bright text; selected: the plate and white
-- text (focused too: the plate and the underline); disabled: text at theme.dimmed, no hover look; a badge after the
-- label in its own colour. The new look is drawn before onSelect(id, how) runs ("click": a click; "keys": LB/RB, Q/E,
-- A or Enter), through C.callDependent; a throwing onSelect logs one WARN per bar.
--
-- Focus (focus.lua): in a window the bar is one focus line of its enabled tabs (pseudo elements of kind "tab" in the
-- registry, never in C.order, ids "#tab:<bar>:<tab>"): Left / Right move focus without selecting (no wrap), A, Enter or
-- a click selects. With keys on and the bar in the window, LB/RB and Q/E select the previous / next enabled tab with wrap
-- from any focus (also when nothing of the window holds focus), except while a core text box types. At most one keyed
-- bar per window; keys = true raises when the window has actions.lb or actions.rb.
-- On a game screen (createServer; the Spec Change Log entry of 2026-11-23): a keyed bar there takes LB/RB and Q/E too,
-- from core's native input preprocessor (native/src/tabkeys.hpp: <Core>_TabKeysArm patches the CommonInput
-- preprocessor's key handler to count first presses; <Core>_TabKeysCount reads the totals). While this Lua state has a
-- keyed, visible bar on a game screen, a 33 ms game-thread loop arms it once (the local player's CommonInputSubsystem by
-- a <Core>_Ref handle; tried again every 2 s while it fails, one WARN with the reason) and turns new presses into
-- steps of the first such bar, with wrap (onSelect "keys"), only while its screen is open, no window of core is open
-- anywhere, the game's Settings overlay (its key rebinding) is not open, and no text box (the game's EditableText or
-- EditableTextBox, a core text box) holds keyboard focus; otherwise the presses are dropped. Without the native part
-- the bar stays click-only. The loop stops when no such bar is left.
--
-- Dispatch: each dependent's Lua state post-hooks <Core>_OnTabClicked and <Core>_OnTabHover once, by full path, from
-- the UI poll once a bar exists and the tab class is loaded (never inside a hook). The hooks ignore other mods' tabs
-- and stale widgets in silence.
--
-- Core story 59 (core 0.37.0, feature ui.tabs.reset): resetting a tab. create's onReset = fn(handle, tabId) | nil.
--   reset(handle) -> boolean   opens core's confirm for the selected tab; false (and nothing opens) when no custom
--                              value shows
-- The count is the visible rows on the bar's host (its window, or its game screen) whose marker dot shows (row.lua):
-- the custom values of the selected tab. With 0 neither X nor reset opens anything. The confirm is a window core opens
-- itself (screen.lua, id "#reset"): over the bar's window, or over the bar's game screen with returnTo the selected tab;
-- dismiss = "outside"; the title "RESET EVERY <LABEL> SETTING TO DEFAULT?", the body "<n> CUSTOM VALUES IN THIS TAB GO
-- BACK TO DEFAULT." ("1 CUSTOM VALUE ..."), RESET TAB (focused) and CANCEL, no BACK and no hint bar (core strings per
-- language). RESET TAB closes it, then runs onReset(handle, tabId) through C.callDependent (one WARN per bar on a throw);
-- CANCEL, B, Escape and a click outside close it with no callback.
-- X (Gamepad_FaceButton_Left, the X key) opens it from a window (focus.lua) while the bar's keys are on, no core text box
-- types and the bar shows in the dependent's top window; on a game screen from the native preprocessor (below), the
-- confirm opening on the next UI tick. One bar with onReset per window; onReset raises on a window with actions.x, and
-- screen.open{ actions.x } raises on a window holding such a bar. LB/RB keep story 55's behaviour.
-- The game-screen keys also count Y (Gamepad_FaceButton_Top, the Y key) and X: <Core>_TabKeysCount's fifth and sixth
-- values. With the same drop rules as LB/RB, Y runs onReset(handle, "keys") of the game-screen marker row whose widget
-- has a focused descendant (none: nothing), X the keyed reset bar's confirm. The loop also runs while this Lua state has
-- a marker row with onReset on a game screen (no tab bar needed for Y).
-- UI design system story 38 (core 0.54.0): the keyboard's X and Y are no action keys any more: Delete does what Y does (the
-- focused marker row's reset) and Shift+Delete what X does (the reset bar's confirm), through the native counts' ninth and
-- tenth values; Q / E stay LB / RB's twins (and drop while a text box types).
local BASE = (...):gsub("%.ui%.tabs$", "")
local C = require(BASE .. ".ui.common")
local H = require(BASE .. ".ui.hud")
local P = require(BASE .. ".ui.place")
local X = require(BASE .. ".ui.text")
local A = require(BASE .. ".ui.assets")
local G = require(BASE .. ".ui.game") -- core story 55: the game screens a keyed bar can sit on
local RW = require(BASE .. ".ui.row") -- core story 59: the rows' markers
local theme = require(BASE .. ".ui.theme")

---@class Nucleus.Ui.TabItem
---@field id string 1 to 32 of letters, digits, _ . -; unique in the bar
---@field label string 1 to 32 bytes
---@field badge? string 0 to 8 bytes shown after the label
---@field disabled? boolean

---@class Nucleus.Ui.TabsCreateOpts
---@field id string the bar's element id
---@field place? Nucleus.Ui.PlaceIntent a host with a cursor or a panel (default the top-left corner)
---@field tabs Nucleus.Ui.TabItem[] 1 to 8 tabs
---@field selected string the selected tab's id (an enabled tab)
---@field onSelect fun(id: string, how: string) runs after a switch; how is "click" or "keys"
---@field keys? boolean LB/RB and Q/E select (default true)
---@field onReset? fun(handle: table, tabId: string) runs after RESET TAB in the reset confirm (core 0.37.0)

---@class Nucleus.Ui.Tabs
local T = {}
T.MAX_TABS = 8
local ID_MAX, LABEL_MAX, BADGE_MAX = 32, 32, 8
local DEBOUNCE_US = 250000
local CREATE_KEYS = { id = true, place = true, tabs = true, selected = true, onSelect = true, keys = true,
    onReset = true } -- core story 59
local TAB_KEYS = { id = true, label = true, badge = true, disabled = true }
local S = { builds = 0, pending = 0, clicks = 0, hovers = 0, selects = 0, keySelects = 0, throws = 0, ignored = 0,
    hooked = false, hookTries = 0,
    gameKeys = 0, gameDropped = 0, gameArmed = false, gameArmTries = 0, gameDropWhy = nil, -- the game-screen keys
    resets = 0, resetThrows = 0, confirms = 0, gameY = 0, gameX = 0, gameYNone = 0 } -- core story 59

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
local function pre(fn) return C.UI .. ".tabs." .. fn end

-- ---------------------------------------------------------------- pure

-- The next enabled tab from cur in direction dir (-1 previous, +1 next) with wrap, skipping disabled ones; cur itself
-- when it is the only enabled one; the first enabled tab when cur isn't in the list; nil when none is enabled.
-- tabs: { { id, disabled }, ... }.
function T._step(tabs, cur, dir)
    local n = #tabs
    if n == 0 then return nil end
    local at = nil
    for i, t in ipairs(tabs) do if t.id == cur then at = i break end end
    if not at then
        for _, t in ipairs(tabs) do if not t.disabled then return t.id end end
        return nil
    end
    for k = 1, n do
        local i = ((at - 1 + dir * k) % n) + 1
        if not tabs[i].disabled then return tabs[i].id end
    end
    return nil
end

local function validStr(v, what, lo, hi, p)
    if type(v) ~= "string" then C.fail("%s: %s must be a string, got %s", p, what, C.describe(v)) end
    if #v < lo or #v > hi then C.fail("%s: %s is %d bytes, %s", p, what, #v, lo == hi and ("exactly " .. lo) or (lo .. " to " .. hi .. " allowed")) end
    if not utf8.len(v) then C.fail("%s: %s is not valid UTF-8", p, what) end
    return v
end
local function validBadge(v, what, p)
    if v == nil then return "" end
    return validStr(v, what, 0, BADGE_MAX, p)
end
local function validTabId(v, what, p)
    if type(v) ~= "string" or not v:match("^[%w_.%-]+$") or #v > ID_MAX then
        C.fail("%s: %s must be a string of 1 to %d letters, digits, '_', '.' or '-', got %s", p, what, ID_MAX, C.describe(v))
    end
    return v
end

-- tabs -> a validated copy { { id, label, badge, disabled }, ... }. Raises.
function T._validTabs(v, p)
    if type(v) ~= "table" then C.fail("%s: tabs must be a list of 1 to %d tabs { id, label, badge, disabled }, got %s", p, T.MAX_TABS, C.describe(v)) end
    local n = 0
    for k in pairs(v) do
        if math.type(k) ~= "integer" or k < 1 then C.fail("%s: tabs must be a list (keys 1 to n), got key %s", p, C.describe(k)) end
        n = n + 1
    end
    for i = 1, n do
        if v[i] == nil then C.fail("%s: tabs must be a sequence (keys 1 to %d without gaps), tabs[%d] is missing", p, n, i) end
    end
    if n < 1 or n > T.MAX_TABS then C.fail("%s: tabs has %d entries, 1 to %d allowed", p, n, T.MAX_TABS) end
    local out, seen = {}, {}
    for i = 1, n do
        local t = v[i]
        local what = "tabs[" .. i .. "]"
        if type(t) ~= "table" then C.fail("%s: %s must be a table { id, label, badge, disabled }, got %s", p, what, C.describe(t)) end
        for k in pairs(t) do
            if not TAB_KEYS[k] then C.fail("%s: unknown key %s in %s (valid: badge, disabled, id, label)", p, C.describe(k), what) end
        end
        local id = validTabId(t.id, what .. ".id", p)
        if seen[id] then C.fail("%s: %s.id '%s' is used twice", p, what, id) end
        seen[id] = true
        local label = validStr(t.label, what .. ".label", 1, LABEL_MAX, p)
        local badge = validBadge(t.badge, what .. ".badge", p)
        if t.disabled ~= nil and type(t.disabled) ~= "boolean" then C.fail("%s: %s.disabled must be a boolean or nil, got %s", p, what, C.describe(t.disabled)) end
        out[i] = { id = id, label = label, badge = badge, disabled = t.disabled == true }
    end
    return out
end

local function tabOf(el, id)
    for i, t in ipairs(el.tabs) do if t.id == id then return t, i end end
    return nil
end

-- ---------------------------------------------------------------- the pseudo elements (one per tab: focus.lua's model)

local function pseudoId(el, tabId) return "#tab:" .. el.id .. ":" .. tabId end
local function dropItems(el)
    for _, it in ipairs(el.items or {}) do
        if C.els[it.id] == it then C.els[it.id] = nil end
        it.removed = true
        if it.ref then pcall(C.free, it.ref) it.ref = nil end
    end
    el.items = {}
end
-- (Re)makes the pseudo elements for el.tabs, keeping none of the old ones (their refs go).
local function makeItems(el)
    dropItems(el)
    for i, t in ipairs(el.tabs) do
        local it = { kind = "tab", id = pseudoId(el, t.id), tabId = t.id, bar = el, panel = el, visible = true, removed = false,
            attached = false, enabled = not t.disabled, place = { inPanel = true }, seq = i }
        el.items[i] = it
        C.els[it.id] = it
    end
end

-- focus.lua: a pseudo tab is focusable when its bar is attached, its widget is built and it is enabled.
function T.focusable(it)
    local el = it.bar
    return not it.removed and el ~= nil and not el.removed and el.attached == true and it.attached == true
        and it.enabled ~= false and it.ref ~= nil
end
-- focus.lua: the focus line of a bar (its focusable tabs in order).
function T.line(el)
    local line = {}
    for _, it in ipairs(el.items or {}) do if T.focusable(it) then line[#line + 1] = it end end
    return line
end

-- ---------------------------------------------------------------- the looks

local function liveTab(it)
    if not it.ref then return nil end
    local ok, w = pcall(C.deref, it.ref)
    return ok and w or nil
end

-- The look of one tab: plate, underline, text and badge colours, from the bar's theme (UI design system story 1: the
-- underline is a Nucleus addition, alpha 0 in nightmare).
function T._lookOf(t, it)
    local tt = (it ~= nil and it.bar ~= nil) and X._themeOf(it.bar) or theme.resolve()
    local th = tt.tabs
    if t.disabled then return th.none, th.none, tt.dimmed, tt.dimmed end
    local hot = it ~= nil and (it.hovered == true or it.focused == true)
    local line = hot and th.underline or th.none
    if it ~= nil and it.bar.selected == t.id then return th.plate, line, th.selected, th.badge end
    return th.none, line, hot and th.hot or th.idle, th.badge
end

local function key4(c) return string.format("%.4f,%.4f,%.4f,%.4f", c.r, c.g, c.b, c.a) end

-- UI design system story 28: the redraw of a tab bar whose font or sound was not cached. The same function every time
-- (image.lua runs one fn per element once), outside hooks: the assets load first, then every tab is drawn again.
local ASSET_TRIES = 3
local function tabsLater(e)
    e.assetTries = (e.assetTries or 0) + 1
    pcall(A.preloadThemes)
    T._restyle(e)
end
function T._missed(el)
    if (el.assetTries or 0) < ASSET_TRIES then X._laterAlso(el, tabsLater) end
end

-- Draws one tab's look on its live widget (only what changed). Loads no asset (the font and the sounds from the cache; a miss is drawn again by tabsLater).
local function applyTab(el, it, w)
    local missed = false
    local t = tabOf(el, it.tabId)
    if not t then return end
    local p, u, tx, b = T._lookOf(t, it)
    local key = key4(p) .. "|" .. key4(u) .. "|" .. key4(tx) .. "|" .. key4(b)
    if key ~= it.lookKey then
        C.count(); w:SetTabLook(p.r, p.g, p.b, p.a, u.r, u.g, u.b, u.a, tx.r, tx.g, tx.b, tx.a, b.r, b.g, b.b, b.a)
        it.lookKey = key
    end
    local tkey = t.label .. "\0" .. t.badge
    if tkey ~= it.textKey then
        C.count(); w:SetTabText(t.label, t.badge)
        C.count(); w.Badge:SetVisibility(t.badge ~= "" and C.VIS.HitTestInvisible or C.VIS.Collapsed)
        it.textKey = tkey
    end
    if it.enabledKey ~= (not t.disabled) then
        C.count(); w:SetTabEnabled(not t.disabled)
        it.enabledKey = not t.disabled
    end
    local tt = X._themeOf(el)
    if it.padOn ~= tt.name then
        -- the plate's padding from Lua (VM run 1: the generated Plate padding did not show; the tabs ran together)
        local px, py = tt.tabs.padX, tt.tabs.padY
        C.count(); w.Plate:SetPadding({ Left = px, Top = py, Right = px, Bottom = py })
        -- UI design system story 1: the underline's height where the theme's differs from the generator's
        if tt.tabs.underlineH ~= theme.coreGen.tabUnderline or it.padOn then
            C.count(); w.Underline:SetDesiredSizeOverride({ X = theme.coreGen.tabUnderlineW, Y = tt.tabs.underlineH })
        end
        it.padOn = tt.name
    end
    if it.fontOn ~= tt.name then
        local f = tt.tabs.font
        local font = A.get("font:" .. f.font, true)
        if font then
            C.count(); w:SetTabFont(font, f.size)
            it.fontOn = tt.name
            el.assetTries = nil
        else missed = true end
    end
    -- UI design system story 2 (G13): the theme's click sound (WBP_<Core>Tab SetSounds). A sound missed inside a hook is
    -- set by the next restyle (a hover, a selection); an old pak clicks silently (X._setter's one WARN).
    if it.soundOn ~= tt.name then
        local s = tt.sound
        local p, whyP = nil, nil
        if s.pressed then p, whyP = A.get("snd:" .. s.pressed) end
        local h, whyH = nil, nil
        if s.hovered then h, whyH = A.get("snd:" .. s.hovered) end
        if whyP ~= "uncached" and whyH ~= "uncached" then
            X._setter("SetSounds", function() C.count(); w:SetSounds(p, h) end)
            it.soundOn = tt.name -- an old pak or a sound that can't be loaded: not tried again for this tab and theme
        else missed = true end
    end
    -- UI design system story 28 (CAP-1, CAP-3): a font or sound not cached (a draw inside a hook, or before any preload):
    -- drawn again on the next UI tick, outside hooks, never waiting for a hover (a bounded number of times: an asset that
    -- can't be loaded stops there).
    if missed then T._missed(el) end
end

local function restyle(el, only)
    for _, it in ipairs(el.items or {}) do
        if not only or it == only then
            local w = liveTab(it)
            if w then
                local ok, err = pcall(applyTab, el, it, w)
                if not ok then C.warnOnce("tab look", "tab bar '%s': drawing a tab failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(err)) end
            end
        end
    end
end
T._restyle = restyle

-- focus.lua: the focus look of a pseudo tab on (it holds the window's focus) or off.
function T.focusLook(it, on)
    if it.focused == (on == true) then return end
    it.focused = on == true
    restyle(it.bar, it)
end

-- ---------------------------------------------------------------- the widgets

-- Whether the bar's built tab widgets are still its panel's children, in order.
local function builtIn(el, box)
    if not el.items or #el.items == 0 then return false end
    local okN, n = pcall(C.call0, box, "GetChildrenCount")
    if not okN or n ~= #el.items then return false end
    for i, it in ipairs(el.items) do
        local w = liveTab(it)
        if not w then return false end
        local okC, c = pcall(function() return box:GetChildAt(i - 1) end)
        if not (okC and C.valid(c) and c:GetAddress() == w:GetAddress()) then return false end
    end
    return true
end

-- Builds (or reuses) the tab widgets in the panel widget w's HBox. Inside a hook the tab class comes from the cache
-- only: a miss leaves the bar pending for the UI poll (T._pending).
local function build(el, w, fresh)
    local okB, box = pcall(C.prop, w, "HBox")
    if not (okB and C.valid(box)) then
        C.warnOnce("tabs box", "tab bar '%s': its widget has no HBox (is %s's pak current?)", el.id, C.NAME)
        return
    end
    if not fresh and builtIn(el, box) then
        el.pending = false
        restyle(el)
        return
    end
    local cls = X._classOf("tab")
    if not cls then
        el.pending = true
        S.pending = S.pending + 1
        C.warnOnce("tabs class:" .. el.id, "tab bar '%s' waits: %s is not loaded yet (is Content/Paks/LogicMods/%s.pak current?)", el.id, C.TAB_CLASS, C.NAME)
        return
    end
    local owner = X._ownerFor(w)
    if not owner then el.pending = true return end
    pcall(function() C.count(); box:ClearChildren() end)
    local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    for _, it in ipairs(el.items) do
        if it.ref then pcall(C.free, it.ref) it.ref = nil end
        it.attached, it.lookKey, it.textKey, it.enabledKey, it.fontOn, it.padOn, it.hovered, it.soundOn = false, nil, nil, nil, nil, nil, false, nil
        C.count()
        local tw = wbl:Create(w, cls, owner)
        if not C.valid(tw) then error("creating " .. C.TAB_SHORT .. " failed") end
        C.count(); tw:SetTag(X.tagOf(it.id))
        C.count(); box:AddChild(tw)
        local gap = it.seq > 1 and X._themeOf(el).tabs.gap or 0
        pcall(function()
            C.count(); tw.Slot:SetVerticalAlignment(3) -- Fill: every tab as tall as the tallest
            C.count(); tw.Slot:SetPadding({ Left = gap, Top = 0, Right = 0, Bottom = 0 })
        end)
        it.ref = C.ref(tw)
        it.attached = true
    end
    el.pending = false
    S.builds = S.builds + 1
    restyle(el)
end

X.KIND.tabs = {
    pkg = C.PANEL_PKG, short = C.PANEL_SHORT, cls = C.PANEL_CLASS,
    content = function(el, w, fresh) build(el, w, fresh) end,
    style = function() end, -- the panel's own Background stays transparent (CoreGen's default); each tab draws its look
    removed = function(el) dropItems(el) end,
}

-- The tab widgets again on the bar's live panel widget (a change of tabs, or a pending build).
local function rebuild(el)
    local w = X._liveWidget(el)
    if not w then return end
    local ok, err = pcall(build, el, w, true)
    if not ok then C.warnOnce("tabs build:" .. el.id, "tab bar '%s': building its tabs failed: %s", el.id, firstLine(err)) end
    X._resized(el)
end

-- ---------------------------------------------------------------- selection

-- Selects tab id on el (an enabled tab): the new look first, then onSelect(id, how) when fire is set. Nothing when it
-- is already selected.
local function choose(el, id, how, fire)
    if el.selected == id then return false end
    el.selected = id
    S.selects = S.selects + 1
    restyle(el)
    if fire and type(el.onSelect) == "function" then
        local ok, err = C.callDependent(el.onSelect, id, how)
        if not ok then
            S.throws = S.throws + 1
            if not el.warnedSelect then
                el.warnedSelect = true
                C.log.warn("tab bar '%s' onSelect: %s", el.id, firstLine(err))
            end
        end
    end
    return true
end
T._choose = choose

-- focus.lua: A or Enter on a focused tab selects it (how "keys").
function T.chooseItem(it, how)
    local el = it.bar
    if not (el and not el.removed and it.enabled ~= false) then return false end
    return choose(el, it.tabId, how or "keys", true)
end

-- focus.lua: the keyed bar of a host (a window), or nil: a visible, attached bar with keys on, directly on the host or
-- in a visible panel there.
function T.keyed(host)
    for _, el in ipairs(C.order) do
        if el.kind == "tabs" and not el.removed and el.keys and el.visible and C.hostOf(el) == host then
            if not el.panel or el.panel.visible then return el end
        end
    end
    return nil
end

-- screen.lua: a bar with keys on of a host, shown or hidden (the scan checkKeys uses), or nil. open{ actions.lb/rb }
-- is refused against it: a hidden keyed bar shown later would take LB/RB from the actions.
function T.keyedAny(host)
    for _, o in ipairs(C.order) do
        if o.kind == "tabs" and not o.removed and o.keys and C.hostOf(o) == host then return o end
    end
    return nil
end

-- focus.lua: LB/RB (dir -1 / +1) on the keyed bar: the previous / next enabled tab with wrap, onSelect "keys". Returns
-- the new selected id (or the old one when nothing else is enabled).
function T.stepKeys(el, dir)
    local nxt = T._step(el.tabs, el.selected, dir)
    if nxt and nxt ~= el.selected then
        S.keySelects = S.keySelects + 1
        choose(el, nxt, "keys", true)
    end
    return el.selected
end
-- The pseudo element of a bar's tab.
function T.itemOf(el, id)
    if type(el.itemFn) == "function" then -- game update V8.3.3 story 13: a bar the game draws names its tab's weak handle
        local ok, it = pcall(el.itemFn, id)
        return ok and it or nil
    end
    for _, it in ipairs(el.items or {}) do if it.tabId == id then return it end end
    return nil
end

-- ---------------------------------------------------------------- the hooks (one pair per Lua state)

local lastClick = {}
local function target(ctx)
    local w = ctx:get()
    if not C.valid(w) then return nil end
    local okT, tag = pcall(function() return w.CoreTag:ToString() end)
    if not (okT and type(tag) == "string") then S.ignored = S.ignored + 1 return nil end
    local mine = C.LOWER .. ":" .. C.modTag .. ":"
    if tag:sub(1, #mine) ~= mine then S.ignored = S.ignored + 1 return nil end -- another mod's tab
    local it = C.els[tag:sub(#mine + 1)]
    if not (it and it.kind == "tab" and not it.removed) then S.ignored = S.ignored + 1 return nil end
    local cur = liveTab(it)
    if not cur or cur:GetAddress() ~= w:GetAddress() then S.ignored = S.ignored + 1 return nil end -- not its live widget
    return it, w
end

local function chainVisible(el)
    local n = 0
    while el and n < 4 do
        if not el.visible then return false end
        el, n = el.panel, n + 1
    end
    return true
end

local function clickBody(ctx)
    local it = target(ctx)
    if not it then return end
    local el = it.bar
    if it.enabled == false or not chainVisible(it) then return end
    C.used(it) -- the window's focus follows the mouse (focus.lua); the click is the mouse's
    local now = C.micros and C.micros() or 0
    if lastClick[it.id] and now - lastClick[it.id] < DEBOUNCE_US then return end
    lastClick[it.id] = now
    S.clicks = S.clicks + 1
    choose(el, it.tabId, "click", true)
end
local function hoverBody(ctx)
    local it, w = target(ctx)
    if not it then return end
    local okH, h = pcall(function() return w.Hovered end)
    local hov = okH and h == true and it.enabled ~= false
    if it.hovered == hov then return end
    it.hovered = hov
    S.hovers = S.hovers + 1
    restyle(it.bar, it)
end
local function guarded(fn, what)
    return function(ctx)
        C.inDispatch = C.inDispatch + 1 -- cached assets only, no hook registration (story 37's rule)
        local ok, err = pcall(fn, ctx)
        C.inDispatch = C.inDispatch - 1
        if not ok then C.warnOnce("tab dispatch " .. what, "tab %s handling failed: %s (further failures not logged)", what, firstLine(err)) end
    end
end
local onClick, onHover = guarded(clickBody, "click"), guarded(hoverBody, "hover")
T._onClick, T._onHover = onClick, onHover

local function ensureHooks()
    if S.hooked or X._inHook() then return S.hooked end
    if not X._classOf("tab") then return false end
    S.hookTries = S.hookTries + 1
    local okA, errA = pcall(RegisterHook, C.TAB_CLICK_FN, onClick)
    local okB, errB = pcall(RegisterHook, C.TAB_HOVER_FN, onHover)
    S.hooked = true -- once only (a retry after a half registration would double one of them)
    if okA and okB then C.log.debug("ui tab hooks registered on %s and %s", C.TAB_CLICK_FN, C.TAB_HOVER_FN)
    else C.warnOnce("tab hook", "tab bars: RegisterHook failed (is %s's pak current?): %s; tabs take keys only", C.NAME, firstLine(okA and errB or errA)) end
    return true
end
T._ensureHooks = ensureHooks

-- ---------------------------------------------------------------- the game-screen keys (native preprocessor)

-- Game update V8.3.3 story 13 (feature ui.game.worldTabs.keys, .reset): the game's own World Settings tab bar, adopted by
-- ui/game/worldtabs.lua, is a bar with no widgets of this module. It registers here (id -> the bar record: { id, kind =
-- "tabs", place = { host }, tabs = { { id, label, badge, disabled } }, selected, keys, onReset, onSelect, visible, removed,
-- handle, gameTabs = { onTick }, drawnFn = fn() -> boolean, itemFn = fn(tabId) -> { ref } | nil }) so the key loop below
-- steps it (LB/RB, Q/E) and asks its reset confirm (X, Shift+Delete) exactly as for a bar of this module on a game screen.
-- It has no items: nothing is drawn by restyle, and a tab's look is the game's.
T._virtual = {}

local GK = { loop = nil, last = nil, nextArm = 0, warned = false }
local ARM_FN, COUNT_FN = C.NAME .. "_TabKeysArm", C.NAME .. "_TabKeysCount"
local GK_MS, ARM_RETRY_US = 33, 2000000

-- The first keyed, visible bar of this state on a game screen (its host's name), or nil.
local function keyedGame()
    for _, el in ipairs(C.order) do
        if el.kind == "tabs" and not el.removed and el.keys and el.visible and (not el.panel or el.panel.visible) then
            local host = C.hostOf(el)
            if C.gameScreen(host) and C.keyedScreen(host) then return el, host end -- core story 62: never the pause menu (its keys stay the game's)
        end
    end
    -- Game update V8.3.3 story 13: a bar the game draws (ui/game/worldtabs.lua) takes the same keys and reset
    for _, el in pairs(T._virtual) do
        if not el.removed and el.keys and el.visible ~= false then return el, el.place.host end
    end
    return nil
end
T._keyedGame = keyedGame

-- Whether a text box holds keyboard focus now: the game's EditableText / EditableTextBox (the preset name) or the
-- EditableText inside a core text box.
local function anyTyping()
    for _, cls in ipairs({ "EditableText", "EditableTextBox" }) do
        for _, w in ipairs(FindAllOf(cls) or {}) do
            if C.valid(w) then
                local ok, yes = pcall(C.call0, w, "HasKeyboardFocus")
                if ok and yes == true then
                    local okN, name = pcall(function() return w:GetFName():ToString() end) -- core story 59: named in the drop reason
                    return true, okN and type(name) == "string" and name:sub(1, 64) or cls
                end
            end
        end
    end
    return false
end
T._anyTyping = anyTyping

-- Arms the native preprocessor on the local player's CommonInputSubsystem (screen: the live game screen, for its world).
local function arm(screen)
    local armFn = _G[ARM_FN]
    if type(armFn) ~= "function" then return false, "the native part has no " .. ARM_FN end
    S.gameArmTries = S.gameArmTries + 1
    local ok, res, why = pcall(function()
        local cls = StaticFindObject("/Script/CommonInput.CommonInputSubsystem")
        if not C.valid(cls) then return nil, "CommonInputSubsystem is not loaded" end
        local pc = StaticFindObject("/Script/Engine.Default__GameplayStatics"):GetPlayerController(screen:GetWorld(), 0)
        if not C.valid(pc) then return nil, "no player controller" end
        local sub = StaticFindObject("/Script/Engine.Default__SubsystemBlueprintLibrary"):GetLocalPlayerSubsystem(pc, cls)
        if not C.valid(sub) then return nil, "no CommonInputSubsystem for the local player" end
        local h = C.ref(sub)
        local okA, a, b = pcall(armFn, h)
        pcall(C.free, h)
        if not okA then return nil, tostring(a) end
        return a, b
    end)
    if not ok then return false, tostring(res) end
    if res == "armed" or res == "already" then return true end
    return false, tostring(why)
end

-- Core story 60: whether a bar's widget and every panel above it are drawn (Visible, HitTestInvisible or
-- SelfHitTestInvisible), walking at most 32 parents: a game tab bar in a panel the game hides (CONFIGURE closed) isn't.
-- CGS story 23 (core 0.41.0): the walk for any widget (a grid item's), valid during the call.
local function drawnWidget(w)
    if not w then return false end
    for _ = 1, 32 do
        local okV, v = pcall(function() return w:GetVisibility() end)
        if not okV or not C.drawn(tonumber(v) or 0) then return false end
        local okP, p = pcall(function() return w:GetParent() end)
        if not (okP and C.valid(p)) then return true end
        w = p
    end
    return true
end
local function drawnChain(el)
    if type(el.drawnFn) == "function" then -- game update V8.3.3 story 13: a bar the game draws answers for itself
        local ok, yes = pcall(el.drawnFn)
        return ok and yes == true
    end
    return drawnWidget(X._liveWidget(el))
end
T._drawnChain = drawnChain
T._drawnWidget = drawnWidget

-- Core story 60: a game tab bar's focus look follows Slate's keyboard focus (its tabs are buttons the game screen's own
-- navigation reaches): read on the key loop's tick (33 ms).
local function gameFocusPoll(el)
    for _, it in ipairs(el.items or {}) do
        local w = liveTab(it)
        if w then
            local ok, yes = pcall(function() return w.Btn:HasKeyboardFocus() end)
            T.focusLook(it, ok and yes == true)
        end
    end
end
T._gameFocusPoll = gameFocusPoll

-- Why a press is dropped now (nil: it applies). host: the bar's game screen; el: the bar (nil: row markers only).
local function dropWhy(host, el)
    if not G._poll(host) then return "the " .. host .. " screen is not open" end
    if el and el.gameTabs and not drawnChain(el) then return "the tab bar is not shown (its panel is closed)" end
    local okZ, z = pcall(function() return ModRef:GetSharedVariable(C.LOWER .. ".ui.screenOpenZ") end)
    if okZ and type(z) == "string" and z:find("%d") then return "a window of " .. C.NAME .. " is open" end
    local okS, s = pcall(G._poll, "settings")
    if okS and s then return "the Settings overlay (key rebinding) is open" end
    local typing, which = anyTyping()
    if typing then return "a text box is typing (" .. tostring(which) .. ")" end
    return nil
end

-- Core story 59: the first marker row with onReset of this state on a game screen (its host's name), or nil: Y on a
-- game screen works without a tab bar.
local function markerGame()
    for _, el in ipairs(C.order) do
        if el.kind == "row" and not el.removed and el.marker and type(el.onReset) == "function" then
            local host = C.hostOf(el)
            if C.gameScreen(host) and C.keyedScreen(host) then return el, host end -- core story 62: never the pause menu (its keys stay the game's)
        end
    end
    return nil
end
T._markerGame = markerGame

-- Core story 59: Y on a game screen: the marker row of host whose widget has a focused descendant, reset ("keys").
-- Returns whether one ran.
local function gameY(host)
    for _, el in ipairs(C.order) do
        if el.kind == "row" and not el.removed and el.marker and C.hostOf(el) == host and RW._resettable(el) then
            local w = X._liveWidget(el)
            if w then
                local ok, yes = pcall(C.call0, w, "HasFocusedDescendants")
                if ok and yes == true then return RW._fire(el, "keys") end
            end
        end
    end
    return false
end

-- UI design system story 39: the marker row of host that held keyboard focus at the last tick that saw one (its id), so a
-- click on a hint bar's RESET ROW (which moves focus to the hint) can still reset it. Weak by id, never a widget.
local function trackRow(host)
    for _, el in ipairs(C.order) do
        if el.kind == "row" and not el.removed and el.marker and C.hostOf(el) == host then
            local w = X._liveWidget(el)
            if w then
                local ok, yes = pcall(C.call0, w, "HasFocusedDescendants")
                if ok and yes == true then GK.lastRowId = el.id return end
            end
        end
    end
end
-- UI design system story 39 (core.ui.row.resetFocused on a game screen): the tracked row, when it is still a live,
-- resettable marker row of host, resets ("keys"), under the key loop's drop rules (a core window open, a text box typing,
-- the Settings overlay). Returns whether one ran.
function T._resetLastRow(host)
    local id = GK.lastRowId
    local el = id and C.els[id] or nil
    if not (el and el.kind == "row" and not el.removed and C.hostOf(el) == host and RW._resettable(el)) then return false end
    if dropWhy(host, nil) then return false end
    S.gameY = S.gameY + 1
    return RW._fire(el, "keys") == true
end
-- UI design system story 39 (core.ui.game.tabs.askReset): the reset confirm of a game tab bar with onReset, asked for like
-- X is: opened on the next UI tick (a click's hook can't open a window). false when no custom value shows or the drop rules apply.
function T._askReset(bar)
    if not (bar and not bar.removed and type(bar.onReset) == "function") then return false end
    local host = C.hostOf(bar)
    if not host or dropWhy(host, bar) or T.count(bar) == 0 then return false end
    GK.pendingReset = bar
    return true
end

-- UI design system story 3 (CW 1): ESC and B on a game screen run its hint bar's back (hints.lua sets T._gameBack). A
-- press is judged by the loop tick after it, when Escape may already have taken keyboard focus off a text box or closed
-- a core window: so a press is dropped when a text box typed or a core window was open on the tick before it as well as
-- now. The text boxes are the game's EditableText / EditableTextBox instances (FindAllOf, at most TY_MAX, found again
-- every TY_TICKS ticks and on a new open of the screen), each checked for keyboard focus on every tick (weak handles).
T._gameBack = nil
local TY_MAX, TY_TICKS = 64, 90
local TY = { refs = {}, age = 0, screen = nil }
local function typingCached(screenPath)
    TY.age = TY.age - 1
    if TY.age <= 0 or TY.screen ~= screenPath then
        for _, h in ipairs(TY.refs) do pcall(C.free, h) end
        TY.refs, TY.age, TY.screen = {}, TY_TICKS, screenPath
        for _, cls in ipairs({ "EditableText", "EditableTextBox" }) do
            for _, w in ipairs(FindAllOf(cls) or {}) do
                if #TY.refs >= TY_MAX then break end
                local okP, path = pcall(C.pathOf, w)
                if C.valid(w) and okP and type(path) == "string" and path:sub(1, 17) == "/Engine/Transient" then
                    local okR, h = pcall(C.ref, w)
                    if okR and h then TY.refs[#TY.refs + 1] = h end
                end
            end
        end
    end
    for _, h in ipairs(TY.refs) do
        local okD, w = pcall(C.deref, h)
        if okD and w then
            local ok, yes = pcall(C.call0, w, "HasKeyboardFocus")
            if ok and yes == true then return true end
        end
    end
    return false
end
T._typingCached = typingCached
local function windowOpenNow()
    local okZ, z = pcall(function() return ModRef:GetSharedVariable(C.LOWER .. ".ui.screenOpenZ") end)
    return okZ and type(z) == "string" and z:find("%d") ~= nil
end
-- Pure: why a back press is dropped (nil: it runs). st = { screenOpen, drawn, gameButton (story 50), winNow, winPrev, typNow, typPrev, settings }.
function T._backDropWhy(st)
    if not st.screenOpen then return "the screen is not open" end
    if not st.drawn then return "its hint bar is not shown" end
    if st.gameButton then return "its back is the game's own button (a click on BACK presses it); Escape and B stay the game's own" end
    if st.winNow or st.winPrev then return "a window of " .. C.NAME .. " is (or was just) open" end
    if st.settings then return "the Settings overlay (key rebinding) is open" end
    if st.typNow or st.typPrev then return "a text box is (or was just) typing" end
    return nil
end

-- One loop tick (33 ms, game thread, outside any hook).
local function gkTick()
    local el, host = keyedGame()
    local mrow, mhost = nil, nil
    if not el then mrow, mhost = markerGame() end
    local bhost = T._gameBack and T._gameBack.any() or nil -- UI design system story 3
    if not el and not mrow and not bhost then
        local h = GK.loop
        GK.loop, GK.last = nil, nil
        if h then pcall(CancelDelayedAction, h) end
        return
    end
    host = host or mhost or bhost
    if (el and type(el.onReset) == "function") or mrow then pcall(trackRow, host) end -- story 39
    -- UI design system story 3: what a back press needs to know about the tick before it
    if bhost then
        local s = G._poll(bhost)
        GK.winPrev, GK.winNow = GK.winNow, windowOpenNow()
        GK.typPrev = GK.typNow
        local okT, typ = pcall(typingCached, s and C.pathOf(s) or nil)
        GK.typNow = okT and typ == true
    end
    if el and el.gameTabs then
        local okF, errF = pcall(gameFocusPoll, el)
        if not okF then C.warnOnce("tab focus poll", "tab bar '%s': its focus look failed: %s", el.id, firstLine(errF)) end
        -- Core story 60: the bar shown again (its panel reopened: CONFIGURE) starts on its first tab again; the game tab
        -- bar's own callback (ui/game/tabs.lua, handed over through el.gameTabs: no circular require)
        local gt = el.gameTabs
        if type(gt.onDrawn) == "function" then
            local okD, errD = pcall(gt.onDrawn, drawnChain(el))
            if not okD then C.warnOnce("tab drawn", "tab bar '%s': following its panel failed: %s", el.id, firstLine(errD)) end
        end
        if type(gt.onTick) == "function" then -- UI design system story 3: the focused row scrolled into view
            local okT, errT = pcall(gt.onTick)
            if not okT then C.warnOnce("tab focus scroll", "tab bar '%s': scrolling the focused row into view failed: %s", el.id, firstLine(errT)) end
        end
    end
    local countFn = _G[COUNT_FN]
    if type(countFn) ~= "function" then return end
    local okC, p, n, armed, _, y, x, bk, kd, ksd = pcall(countFn)
    if not okC then C.warnOnce("tab keys count", "tab bars: %s failed: %s", COUNT_FN, firstLine(p)) return end
    p, n, y, x = tonumber(p) or 0, tonumber(n) or 0, tonumber(y) or 0, tonumber(x) or 0
    -- UI design system story 38: Delete (the keyboard's row reset, as the pad's Y) and Shift+Delete (the tab reset, as X); 0 on
    -- a DLL older than core 0.54.0 (it has neither, and still counts the X and Y keys as y and x: the pak's NavKeys decide for windows)
    kd, ksd = tonumber(kd) or 0, tonumber(ksd) or 0
    bk = tonumber(bk) -- UI design system story 3: nil on a DLL older than the back count (Escape stays the game's)
    S.gameArmed = armed == "true"
    if not S.gameArmed then
        local now = C.micros and C.micros() or 0
        if now >= GK.nextArm then
            GK.nextArm = now + ARM_RETRY_US
            local screen = G._poll(host)
            if screen then
                local okA, why = arm(screen)
                local what = el and ("tab bar '" .. el.id .. "'") or "row markers"
                if okA then
                    S.gameArmed = true
                    C.log.debug("ui %s: LB/RB, Q/E, Y and X on the %s screen armed", what, host)
                elseif not GK.warned then
                    GK.warned = true
                    if el then C.log.warn("%s: LB/RB and Q/E on the %s screen are not available (%s); it stays click-only", what, host, tostring(why))
                    else C.log.warn("row markers: Y and X on the %s screen are not available (%s); a click on a dot still resets", host, tostring(why)) end
                end
            end
        end
    end
    local last = GK.last
    GK.last = { p = p, n = n, y = y, x = x, bk = bk, kd = kd, ksd = ksd }
    if not last then return end
    local dp, dn = p - last.p, n - last.n
    local dy, dx = y - (last.y or y), x - (last.x or x) -- core story 59
    dy, dx = dy + math.max(kd - (last.kd or kd), 0), dx + math.max(ksd - (last.ksd or ksd), 0) -- story 38: Delete, Shift+Delete
    local db = (bk and last.bk) and (bk - last.bk) or 0 -- UI design system story 3
    if not el then dp, dn = 0, 0 end -- no keyed bar: LB/RB aren't this state's
    if db > 0 and bhost then
        -- UI design system story 3: one back per tick (a second press in the same 33 ms is the same intent)
        S.gameBackPresses = (S.gameBackPresses or 0) + db
        local bar = T._gameBack.bar(bhost)
        local okS, st = pcall(G._poll, "settings")
        local why = T._backDropWhy({ screenOpen = G._poll(bhost) ~= nil, drawn = bar ~= nil, gameButton = bar ~= nil and bar.gameButton ~= nil, winNow = GK.winNow, winPrev = GK.winPrev,
            typNow = GK.typNow, typPrev = GK.typPrev, settings = okS and st ~= nil })
        if why then
            S.gameBackDropped = (S.gameBackDropped or 0) + db
            S.gameBackDropWhy = why
            C.log.debug("game back dropped (%s): %s", bhost, why) -- story 50: Escape and B stay the game's own
        else
            local okF, errF = pcall(T._gameBack.fire, bar)
            if okF then
                S.gameBacks = (S.gameBacks or 0) + 1
                C.log.debug("game back fired (%s)", bhost)
            else C.warnOnce("game back", "a game screen's back failed: %s", firstLine(errF)) end
        end
    end
    if dp <= 0 and dn <= 0 and dy <= 0 and dx <= 0 then return end
    local why = dropWhy(host, el)
    if why then
        S.gameDropped = S.gameDropped + math.max(dp, 0) + math.max(dn, 0) + math.max(dy, 0) + math.max(dx, 0)
        S.gameDropWhy = why
        return
    end
    if el then
        for _ = 1, math.min(math.max(dp, 0), 8) do T.stepKeys(el, -1) end
        for _ = 1, math.min(math.max(dn, 0), 8) do T.stepKeys(el, 1) end
        S.gameKeys = S.gameKeys + math.max(dp, 0) + math.max(dn, 0)
    end
    -- Core story 59: Y resets the focused marker row (once per tick: a reset is idempotent); X asks for the confirm,
    -- opened on the next UI tick (here only cached classes may be read, story 37).
    if dy > 0 then
        S.gameY = S.gameY + dy
        if not gameY(host) then S.gameYNone = S.gameYNone + 1 end
    end
    if dx > 0 then
        S.gameX = S.gameX + dx
        local bar = el and el.onReset and el or nil
        if bar and T.count(bar) > 0 then GK.pendingReset = bar end
    end
end
T._gkTick = gkTick

local function ensureGameKeys()
    if GK.loop or not (keyedGame() or markerGame() or (T._gameBack and T._gameBack.any())) then return end
    if type(_G[COUNT_FN]) ~= "function" then
        C.warnOnce("tab keys native", "tab bars and row markers: %s's native part has no %s; on a game screen they take clicks only", C.NAME, COUNT_FN)
        return
    end
    if type(LoopInGameThreadWithDelay) ~= "function" then return end
    local ok, h = pcall(LoopInGameThreadWithDelay, GK_MS, function()
        local okT, err = pcall(gkTick)
        if not okT then C.warnOnce("tab keys tick", "tab bars: the game-screen key tick failed: %s", firstLine(err)) end
    end)
    if ok then GK.loop = h else C.warnOnce("tab keys loop", "tab bars: the game-screen key loop could not start: %s", firstLine(h)) end
end
T._ensureGameKeys = ensureGameKeys

-- The UI poll (never inside a hook): the hooks once, a bar whose build waited for its class, the game-screen keys.
local function uiDispatch()
    if X._inHook() then return nil end
    local any = false
    for _, el in ipairs(C.order) do
        if el.kind == "tabs" and not el.removed then
            any = true
            if el.pending then rebuild(el) end
        end
    end
    if any and not S.hooked then ensureHooks() end
    if any or next(T._virtual) ~= nil or markerGame() or (T._gameBack and T._gameBack.any()) then -- core story 59: Y on a game screen works without a tab bar; story 3: ESC / B
        local ok, err = pcall(ensureGameKeys)
        if not ok then C.warnOnce("tab keys", "tab bars: starting the game-screen keys failed: %s", firstLine(err)) end
    end
    -- Core story 59: a confirm X asked for on a game screen opens here (outside the key loop).
    local bar = GK.pendingReset
    GK.pendingReset = nil
    if bar and not bar.removed then
        local okR, errR = pcall(T._resetOpen, bar)
        if not okR then C.warnOnce("tab reset open", "tab bar '%s': opening the reset confirm failed: %s", bar.id, firstLine(errR)) end
    end
    return nil
end
H._host{ poll = function() end, reset = function() end, dispatch = uiDispatch }
T._uiDispatch = uiDispatch
T._GK = GK

-- ---------------------------------------------------------------- public

local function bar(h, fn) return C.element(h, "tabs." .. fn, "tabs") end
local function argc(fn, want, n, what)
    if n ~= want then C.fail("%s: expected %d arguments (%s), got %d", pre(fn), want, what, n) end
end

-- The window record a host names (a screen host), or nil.
local function windowOfHost(host)
    if type(host) ~= "string" or C.hostKind(host) ~= "screen" then return nil end
    return C.windows[host:sub(8)]
end

-- keys = true: the window must have no actions.lb / actions.rb and no other keyed bar. Raises.
local function checkKeys(el, host, p)
    local rec = windowOfHost(host)
    if not rec then return end -- keys work in a window only (elsewhere the bar is click-only)
    if type(rec.actions) == "table" and (rec.actions.lb or rec.actions.rb) then
        C.fail("%s: keys = true needs a window without actions.lb and actions.rb (window '%s' has them; pass keys = false)", p, rec.id)
    end
    for _, o in ipairs(C.order) do
        if o ~= el and o.kind == "tabs" and not o.removed and o.keys and C.hostOf(o) == host then
            C.fail("%s: window '%s' already has a keyed tab bar '%s' (at most one; pass keys = false)", p, rec.id, o.id)
        end
    end
end
T._checkKeys = checkKeys

-- Core story 59: onReset: the window must have no actions.x and no other bar with onReset. Raises.
local function checkReset(el, host, p)
    local rec = windowOfHost(host)
    if not rec then return end
    if type(rec.actions) == "table" and rec.actions.x then
        C.fail("%s: onReset needs a window without actions.x (window '%s' has it; X opens the reset confirm)", p, rec.id)
    end
    for _, o in ipairs(C.order) do
        if o ~= el and o.kind == "tabs" and not o.removed and type(o.onReset) == "function" and C.hostOf(o) == host then
            C.fail("%s: window '%s' already has a tab bar with onReset '%s' (at most one)", p, rec.id, o.id)
        end
    end
end
T._checkReset = checkReset

-- Core story 59: the bar with onReset of a host, shown or hidden (screen.open refuses actions.x against it), or nil.
function T.resetAny(host)
    for _, o in ipairs(C.order) do
        if o.kind == "tabs" and not o.removed and type(o.onReset) == "function" and C.hostOf(o) == host then return o end
    end
    return nil
end
-- Core story 59 (focus.lua): the bar X goes to in a window: visible (in a visible panel), keys on, with onReset, or nil.
function T.resetBar(host)
    for _, el in ipairs(C.order) do
        if el.kind == "tabs" and not el.removed and el.keys and el.visible and type(el.onReset) == "function" and C.hostOf(el) == host then
            if not el.panel or el.panel.visible then return el end
        end
    end
    return nil
end

-- CGS story 23 (core 0.41.0): more shown dots on a game screen, besides marker rows: functions fn(host) -> count of
-- dots shown on drawn widgets of that host (ui/game/grid.lua adds its items' dots). Read only for a game tab bar.
T._extraCount = {}

-- Core story 59: the custom values of the selected tab: the rows on the bar's host whose dot shows (row.lua).
-- CGS story 23 (core 0.41.0): on a game tab bar (ui/game/tabs.lua) only what is drawn counts: a row waiting in core's
-- collapsed stash (another tab's) doesn't, and the shown dots of the host's game grids on drawn items do.
function T.count(el)
    local host = C.hostOf(el)
    local game = el.gameTabs ~= nil
    local n = 0
    for _, o in ipairs(C.order) do
        if o.kind == "row" and o.marker and o.markerOn and not o.removed and C.hostOf(o) == host and RW._dotShown(o)
            and (not game or drawnChain(o)) then n = n + 1 end
    end
    if game then
        for i, fn in ipairs(T._extraCount) do
            local ok, k = pcall(fn, host)
            if ok and math.type(k) == "integer" and k > 0 then n = n + k end
            if not ok then C.warnOnce("tab count extra " .. el.id .. " " .. i, "tab bar '%s': counting the grid dots failed: %s", el.id, firstLine(k)) end
        end
    end
    return n
end

-- Core story 59: the reset confirm for el's selected tab (screen.lua sets T._confirm). Returns whether it opened.
function T._resetOpen(el)
    if el.removed or type(el.onReset) ~= "function" then return false end
    local n = T.count(el)
    if n == 0 then return false end
    local t = tabOf(el, el.selected)
    if not (t and T._confirm) then return false end
    local tabId, h = t.id, el.handle
    S.confirms = S.confirms + 1
    T._confirm({ bar = el, tabId = tabId, label = t.label, n = n, host = C.hostOf(el), item = T.itemOf(el, tabId),
        onReset = function()
            if el.removed or type(el.onReset) ~= "function" then return end
            S.resets = S.resets + 1
            local ok, err = C.callDependent(el.onReset, h, tabId)
            if not ok then
                S.resetThrows = S.resetThrows + 1
                if not el.warnedReset then
                    el.warnedReset = true
                    C.log.warn("tab bar '%s' onReset: %s", el.id, firstLine(err))
                end
            end
        end })
    return true
end

---Creates (or replaces) a tab bar (core.ui.tabs.create).
---@param opts Nucleus.Ui.TabsCreateOpts
---@param ... any ignored; extra arguments raise
---@return table handle
---@since 0.36.0
function T.create(opts, ...)
    C.enter("tabs.create")
    local p = pre("create")
    if type(opts) ~= "table" then C.fail("%s: expected a table { id, place, tabs, selected, onSelect, keys }, got %s", p, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", p, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not CREATE_KEYS[k] then C.fail("%s: unknown key %s (valid: id, keys, onReset, onSelect, place, selected, tabs)", p, C.describe(k)) end
    end
    local id = X._validId(opts.id, "tabs.create")
    local tabs = T._validTabs(opts.tabs, p)
    local sel = opts.selected
    if type(sel) ~= "string" then C.fail("%s: selected must be a tab id (a string), got %s", p, C.describe(sel)) end
    local st = nil
    for _, t in ipairs(tabs) do if t.id == sel then st = t end end
    if not st then C.fail("%s: selected '%s' is not one of the tabs", p, (sel:sub(1, 32):gsub("[^%w%p ]", "?"))) end
    if st.disabled then C.fail("%s: selected '%s' is disabled (select an enabled tab)", p, sel) end
    if type(opts.onSelect) ~= "function" then C.fail("%s: onSelect must be a function, got %s", p, C.describe(opts.onSelect)) end
    if opts.keys ~= nil and type(opts.keys) ~= "boolean" then C.fail("%s: keys must be a boolean or nil, got %s", p, C.describe(opts.keys)) end
    local keys = opts.keys ~= false
    if opts.onReset ~= nil and type(opts.onReset) ~= "function" then C.fail("%s: onReset must be a function or nil, got %s", p, C.describe(opts.onReset)) end -- core story 59
    if opts.place ~= nil and type(opts.place) ~= "table" then C.fail("%s: place must be a table or nil, got %s", p, C.describe(opts.place)) end
    local intent = opts.place or { corner = "top-left" }
    local place = P.validate(intent)
    if place.panelEl and place.panelEl.kind ~= "panel" then
        C.fail("%s: a tab bar goes on a host or in a panel, not in %s", p, C.ARTICLE[place.panelEl.kind] or place.panelEl.kind)
    end
    local el = X._existing(id, "tabs", "tabs.create")
    if place.panelEl then
        if not (el and el.panel == place.panelEl) then X._checkJoin(place.panelEl, "tabs", "tabs.create") end
    else X.checkHost("tabs", place.host, "tabs.create") end
    local host = place.panelEl and C.hostOf(place.panelEl) or place.host
    if keys then checkKeys(el, host, p) end
    if opts.onReset then checkReset(el, host, p) end -- core story 59
    A.ensureLoadMapHook()
    A.preloadThemes() -- UI design system story 28: the fonts and sounds are cached before the first draw (no-op in a hook)
    if el then
        el.tabs, el.selected, el.onSelect, el.keys, el.onReset = tabs, sel, opts.onSelect, keys, opts.onReset
        makeItems(el)
        rebuild(el)
        P.place(el.handle, intent)
        X._hostChanged(C.hostOf(el))
        return el.handle
    end
    local fields = { tabs = tabs, selected = sel, onSelect = opts.onSelect, keys = keys, items = {}, onReset = opts.onReset }
    fields.id = id
    makeItems(fields)
    local okN, made = pcall(X._new, "tabs", id, fields, place)
    if not okN then dropItems(fields) error(made, 0) end
    return made.handle
end

---Selects a tab without running onSelect (core.ui.tabs.select).
---@param h table the bar handle
---@param id string an enabled tab's id
---@param ... any ignored; extra arguments raise
---@since 0.36.0
function T.select(h, ...)
    C.enter("tabs.select")
    local el = bar(h, "select")
    argc("select", 2, 1 + select("#", ...), "handle, id")
    local id = (...)
    if type(id) ~= "string" then C.fail("%s: id must be a tab id (a string), got %s", pre("select"), C.describe(id)) end
    local t = tabOf(el, id)
    if not t then C.fail("%s: '%s' is not a tab of tab bar '%s'", pre("select"), (id:sub(1, 32):gsub("[^%w%p ]", "?")), el.id) end
    if t.disabled then C.fail("%s: tab '%s' is disabled", pre("select"), id) end
    choose(el, id, "api", false)
end

---The selected tab's id (core.ui.tabs.selected).
---@param h table the bar handle
---@param ... any ignored; extra arguments raise
---@return string id
---@since 0.36.0
function T.selected(h, ...)
    C.enter("tabs.selected")
    local el = bar(h, "selected")
    argc("selected", 1, 1 + select("#", ...), "handle")
    return el.selected
end

---Sets or clears a tab's badge text (core.ui.tabs.setBadge).
---@param h table the bar handle
---@param id string the tab's id
---@param text? string 0 to 8 bytes; nil or "" shows none
---@param ... any ignored; extra arguments raise
---@since 0.36.0
function T.setBadge(h, ...)
    C.enter("tabs.setBadge")
    local el = bar(h, "setBadge")
    local n = 1 + select("#", ...)
    if n ~= 3 and n ~= 2 then C.fail("%s: expected 2 or 3 arguments (handle, id, text or nil), got %d", pre("setBadge"), n) end
    local id, text = ...
    if type(id) ~= "string" then C.fail("%s: id must be a tab id (a string), got %s", pre("setBadge"), C.describe(id)) end
    local t = tabOf(el, id)
    if not t then C.fail("%s: '%s' is not a tab of tab bar '%s'", pre("setBadge"), (id:sub(1, 32):gsub("[^%w%p ]", "?")), el.id) end
    local b = validBadge(text, "text", pre("setBadge"))
    if t.badge == b then return end
    t.badge = b
    restyle(el, T.itemOf(el, id))
    X._resized(el)
end

---Disables or enables a tab (core.ui.tabs.setDisabled); the selected tab can't be disabled.
---@param h table the bar handle
---@param id string the tab's id
---@param disabled boolean
---@param ... any ignored; extra arguments raise
---@since 0.36.0
function T.setDisabled(h, ...)
    C.enter("tabs.setDisabled")
    local el = bar(h, "setDisabled")
    argc("setDisabled", 3, 1 + select("#", ...), "handle, id, disabled")
    local id, off = ...
    if type(id) ~= "string" then C.fail("%s: id must be a tab id (a string), got %s", pre("setDisabled"), C.describe(id)) end
    local t = tabOf(el, id)
    if not t then C.fail("%s: '%s' is not a tab of tab bar '%s'", pre("setDisabled"), (id:sub(1, 32):gsub("[^%w%p ]", "?")), el.id) end
    if type(off) ~= "boolean" then C.fail("%s: disabled must be a boolean, got %s", pre("setDisabled"), C.describe(off)) end
    if off and el.selected == id then C.fail("%s: tab '%s' is selected (select another tab before disabling it)", pre("setDisabled"), id) end
    if t.disabled == off then return end
    t.disabled = off
    local it = T.itemOf(el, id)
    if it then
        it.enabled = not off
        if off then it.hovered = false end
        restyle(el, it)
    end
    X._hostChanged(C.hostOf(el)) -- a focused tab that is disabled now hands focus on (focus.lua F.changed)
end

---Turns the bar's LB/RB and Q/E keys on or off (core.ui.tabs.setKeys).
---@param h table the bar handle
---@param on boolean
---@param ... any ignored; extra arguments raise
---@since 0.36.0
function T.setKeys(h, ...)
    C.enter("tabs.setKeys")
    local el = bar(h, "setKeys")
    argc("setKeys", 2, 1 + select("#", ...), "handle, on")
    local on = (...)
    if type(on) ~= "boolean" then C.fail("%s: on must be a boolean, got %s", pre("setKeys"), C.describe(on)) end
    if on == el.keys then return end
    if on then checkKeys(el, C.hostOf(el), pre("setKeys")) end
    el.keys = on
end

-- Core story 59: reset(handle) -> boolean: core's confirm for the selected tab (false: no custom value shows).
---Opens core's reset confirm for the selected tab (core.ui.tabs.reset); the bar needs onReset.
---@param h table the bar handle
---@param ... any ignored; extra arguments raise
---@return boolean opened false (and nothing opens) when no custom value shows
---@since 0.37.0
function T.reset(h, ...)
    C.enter("tabs.reset")
    local el = bar(h, "reset")
    argc("reset", 1, 1 + select("#", ...), "handle")
    if type(el.onReset) ~= "function" then C.fail("%s: tab bar '%s' has no onReset (create it with onReset)", pre("reset"), el.id) end
    return T._resetOpen(el)
end

---Removes a tab bar (core.ui.tabs.remove); removing it again does nothing.
---@param h table the bar handle
---@param ... any ignored; extra arguments raise
---@since 0.36.0
function T.remove(h, ...)
    C.enter("tabs.remove")
    argc("remove", 1, 1 + select("#", ...), "handle")
    if type(h) == "table" and C.removedHandle[h] then return end -- idempotent
    local el = bar(h, "remove")
    X._remove(el)
end

function T.stats()
    local out = {}
    for k, v in pairs(S) do out[k] = v end
    return out
end
T._S = S
return T
