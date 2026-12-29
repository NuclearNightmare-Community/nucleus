-- Core story 27 (core 0.12.0, UI-12): keyboard and gamepad focus on core's windows. Internal: no public function;
-- screen.lua drives it, and SkelTest reads it through screen.stats() and this module's underscore functions.
--
-- Keys: WBP_<Core>Screen overrides OnPreviewKeyDown. It turns the key into Slate's navigation direction (NavDir: Left
-- 0, Right 1, Up 2, Down 3, Next 4, Previous 5, else 7) and action (NavAction: Accept 0, Back 1, else 3; Escape and the
-- gamepad's B are always Back), calls its hookable counter <Core>_OnNav, and returns Handled when a post-hook set
-- NavHandled. The preview pass runs from the window down to the focused widget, so only the window holding focus sees
-- a key and the game's menu below never does; keyboard and gamepad (D-pad, A, B) share this one path. (OnKeyDown, the
-- bubbling pass, never sees the arrows: a focused Button answers them with Slate's own navigation; measured in the VM.)
-- A key is left to the focused widget when focus sits on something that isn't a navigation target (the slider's text
-- box while typing) and for Accept on a Button (its own click). Each dependent's Lua state
-- registers the post-hook once, by full path, from the UI poll (never inside a hook); it ignores another mod's window
-- (its tag), a widget that isn't the window's live one and out-of-range values, all in silence.
--
-- The model: per window, lines of focusable elements, built from the element registry on every event (no UObject):
-- each list (creation order) gives one line per child (a row's focusables left to right; a lone button, checkbox,
-- choice or slider is its own line); then what sits directly on the window, one line each in creation order (a row
-- there is one line, a panel's focusables one line each); then Back. Focusable: a button (a checkbox, Back), a choice
-- or a slider that is attached, visible down its chain and enabled (dimmed stays focusable; a checkbox made with
-- focusable = false is skipped, UI design system story 23). Empty lines are skipped.
--   Up / Down (and Previous / Next): the previous / next line, the nearest column (clamped), no wrap. Always Handled.
--   Left / Right: a focused choice steps its option, a slider its value (value +- step, clamped; a Default slider starts
--   at defaultValue); onChange once per real change. Otherwise the previous / next element of the line, no wrap.
--   Accept: on a button left to the Button, whose own Accept clicks it (onClick once, the click path); on a choice, a
--   slider or the window itself, Handled and nothing changes. Back: closes the top window (reason "close") only when it was opened with close = true.
-- Focus targets: a button's inner Button "Btn", a choice's and a slider's own widget (focusable class defaults). The
-- focused element shows its hover look (SetFocusLook on its widget). Core story 28: a dimmed button or a game-look
-- icon-only one, whose hover look changes nothing, first gets a focus face (button.lua B._focusFace: dimmed looks like
-- its undimmed self, faceless borrows the selection material); and the row holding the focused element shows the
-- game's selection material (M_NN_CinematicSelection) as its background, one row per window (rec.lookRowId). Both go
-- back to the element's and the row's own style when focus leaves them (focus moves, the window widget takes it, the
-- element goes, another window covers this one); the UI tick puts them back after a re-style. Core story 30 (0.12.2):
-- with theme.themes.nightmare.focusRowStrong (default on) the row's highlight is a full-row band, an instance of that material with
-- its near-black fill lifted to theme colours (assets.lua A.focusRowMaterial); the instance is never made inside core's
-- own key and click handling, control dispatch or a Construct hook, so there, with none alive (after a map change or a
-- garbage collection), the row gets the plain selection and the UI tick upgrades it; off: 0.12.1's look.
-- A focused row inside a list is scrolled into view.
-- Core story 36 (0.15.1): the band follows the mouse. WBP_<Core>Row overrides OnMouseEnter and calls its hookable
-- counter <Core>_OnHover (its Background is hit-testable, so the whole row counts). Each Lua state post-hooks it once,
-- by full path, from the UI poll. A real pointer move into a row of this state's global top open window (a screen host,
-- the row's own tag and live widget, a row with a focusable line) moves the model's current element to that row's
-- focusable in the current column (clamped, as Up / Down), without scrolling; keys continue from there. Whichever input
-- moved last owns the band: the platform cursor position is recorded at every handled key, at F.focusWindow, at
-- every click on a window's focusable and at every hover into a row (applied, or the row already holding focus), and an enter at that position (content moving under a still pointer: a window opening, a list
-- scrolling) is ignored; an unreadable position doesn't block. No focus steal: while a text box in the window or
-- anything outside it holds keyboard focus a hover does nothing. The hook body runs with C.inDispatch and hookDepth
-- raised (cached assets only: the tick completes a plain band or a missing face).
-- Core story 39 (0.15.4): a focus chip on the focused control. One input mode per Lua state, "keys" or "mouse", set by
-- the last input: keys by a navigation key on a window (handled or left to the focused widget; the click the Accept key
-- makes a focused Button do is the key's); mouse by a real pointer move into a row of the top window (story 36's rule)
-- and by every click (an element on any host, a window's BACK, the menu entry). Opening or returning to a window keeps
-- the mode: a window opened by a mouse click shows no chip, one opened from the keys the chip on its first control.
-- Every focus look is decided in one place (lookOf) from the mode: in keys mode the focused button, checkbox, choice or
-- slider inside a row draws its own face (button.lua B._chip) or background (a choice's, a slider's) with a second
-- instance of the selection material (assets.lua A.focusChipMaterial), brighter than the band, its icon or text white (a
-- slider's number through its box's content tint); an icon-only one's chip reaches a small padding beyond the icon
-- through a render scale (the layout never moves; a list row is a little taller for it: text.lua X._rowPad). Without an
-- instance (none alive inside core's key and click handling or a dispatch, or it failed) the chip is solid and the UI
-- tick upgrades it (el.chipOn "strong" | "solid"; "pending" while a failed one waits for the tick). In mouse mode only
-- the band and story 27/28's looks show. A change of mode re-applies the current looks at once. Off (focus leaves, the
-- mode changes, the window is covered or closed, a re-style): render scales back to 1 and the kind's own style draws it.
-- Lone controls and BACK keep story 27/28's looks; focusRowStrong doesn't affect the chip. Core story 41 (0.15.5): the
-- chip is light blue, one theme value (theme.themes.nightmare.focusChipColor, #6dd5ed linear), and what is drawn on it (icon,
-- label, a choice's value, a slider's number) is theme.themes.nightmare.focusChipInk.
-- Core story 42 (0.17.1): a chipped checkbox's icon keeps its own colours (the ink tinted its ticked / unticked texture)
-- over a dark box behind it (button.lua iconBack: the button widget's IconBack, so its inside stays dark in the ring),
-- and only real mouse input switches to mouse mode: a hover while the game's CommonInputSubsystem reports gamepad input
-- (its current input type: CommonUI's analog cursor) is ignored, and a click while it does or while its
-- gamepad-simulated click flag is set (clicks only) keeps the mode; the Accept key's own click stays the key's, and
-- every valid navigation key records the pointer (gamepadInput).
-- Each window remembers its last-focused element (by id): after a close the next window down gets it back.
-- Core story 38 (0.16.0, UI-16): rows of a reorderable list move with the keyboard and the gamepad (reorder.lua holds
-- the shared model and the mouse drag). A movable row (reorder.lua's rule) with no focusable of its own is a focus stop
-- itself (its widget made focusable; its look is the band). Holding A or Enter (the Accept key) on a movable row's
-- element (or on such a row) for theme.reorder.holdMs picks the row up: keyboard focus goes to the row's own widget (a
-- held Button is released, so it never clicks), the row shows the carry band (a third instance, assets.lua
-- A.carryRowMaterial, else the strong band until the UI tick upgrades it) and a render translation of theme.reorder.lift
-- to the right. While held, Up / Down (and Next / Previous) move it one visible slot within its segment (one rebuild per
-- step, focus kept on it, scrolled into view; at an edge handled and nothing moves), Left / Right and the key's repeats
-- are handled and do nothing, Back (Escape, B) puts the pickup order back and leaves the window open. Releasing the key
-- (WBP_<Core>Screen's OnKeyUp override calls <Core>_OnNavUp; this state's post-hook, registered once from the UI poll
-- while it has a reorderable list) drops it: onReorder once when the order changed, focus back on the element A went
-- down on. A shorter press is a tap: the control's own action (a button's click on the release; a choice, a slider or a
-- row: nothing), as before. A click, a hover-free focus change, a covered or closed window, or an API change to the
-- list cancels a carry (the pickup order back, no callback). Hovers are ignored during a hold, a carry or a drag. The
-- hold and the carry are checked by reorder.lua's 16 ms loop; the pickup and the key paths run with C.inDispatch
-- raised (cached assets only).
-- Mod Manager v2 story 4 (0.25.0): a text box (textbox.lua) is focusable like a choice, its own widget the target, and
-- gets the chip in a row (its text in the ink, as a slider's number). Accept on it gives its EditableText keyboard focus
-- (typing); while typing every key is the box's except Escape (B), which hands focus back to the field (the text stays;
-- the focus loss commits it), so the next Escape closes the window. Space is a navigation Accept too, so Enter is left to
-- the box: it commits, and the commit hook hands focus back to the field 50 ms later (ExecuteInGameThreadWithDelay from
-- the game thread; the UI tick too) unless the window went, the model moved on or an element of the window holds focus.
-- Typing and committing move the model to the text box (look, band, focusId) without moving keyboard focus.
-- Mod Manager v2 story 9 (0.28.0, UI-18):
-- * onFocus: a list's onFocus(list, row) runs once each time the focused element moves into a different row of that
--   list, by any route (keys, a hover, core.ui.focus, a click, a fresh window open; one place: focusEl and the model
--   following Slate's focus), never for a move within the row (a window returning to the row it left is no move) and
--   never re-entrantly (a move made inside the callback is reported after it returns). The list remembers that row
--   (list.focusRowId); a fresh open forgets it. It runs as a dependent callback under the hook constraints (cached
--   assets and widget classes only, no hook registered; as a control's onChange), like the window actions below.
-- * side: Right on the last focusable of a row of a list with side = <panel> goes to the panel's first visible focusable
--   line; Left on the first element of a line inside that panel returns to the list row that last held focus (else
--   the list's first row). No visible focusable there: nothing moves.
-- * actions: the window's NavKey (WBP_<Core>Screen: 1 X / FaceButton_Left, 2 Y / FaceButton_Top, 3 Q / LeftShoulder,
--   4 E / RightShoulder, else 0) runs the window's action (screen.open's actions) through C.callDependent, Handled; left
--   to the widget while a text box (or anything else in the window that isn't an element) holds keyboard focus, and not
--   run during a carry or a drag. A key without an action is ignored as before, and counts as a keys input only when
--   the window has that action and no text box types. An open without actions clears the window's actions.
-- * F.focusOn(el): core.ui.focus (screen.lua).
-- Core story 55 (0.36.0): tab bars, the device and the backdrop.
-- * A tab bar (tabs.lua) in a window is one line of its enabled tabs, before the lists' lines when it sits directly on the
--   window (in a panel: with the panel's lines) (pseudo elements of kind "tab"; the target is the
--   tab's Btn; the look is the tab's own: underline while focused, never the band or the chip). Left / Right move focus
--   (no wrap, no selection), Accept selects the focused tab (onSelect "keys"), Up / Down leave the line.
-- * NavKey 3 / 4 (LB / RB, Q / E) with a keyed bar in the window (tabs.lua T.keyed): the previous / next enabled tab with
--   wrap, from any focus position and also when nothing of the window holds focus, before the window's actions; left to
--   the widget while a core text box types. Focus on a tab of that bar follows the selection.
-- * F.device(): "gamepad" while CommonInputSubsystem's current input type is Gamepad (1), else "keyboard" (also without
--   CommonInput); F._setDeviceOverride (core.ui.debug.device) overrides it. Read again on every navigation key,
--   every click and the UI tick (F.checkDevice); a change calls the listeners (hints.lua swaps its glyphs).
-- Core story 58 (0.45.0): the pad family.
-- * F.device() -> "gamepad", family | "keyboard": while the gamepad is current, its second value is the first Steam
--   Input pad's family (<Core>_PadFamily: xbox, playstation, switch, steamdeck, steam, generic), nil when Steam Input
--   manages no pad (an Xbox pad with Steam's default settings), is unavailable, or the native is missing. Steam is called
--   only outside hooks (A.hooked) and at most every 250 ms; inside a hook the last answer stands. The keyboard never reads
--   it, so Steam Input starts only once CommonInput reports a gamepad. A change of family calls the device listeners
--   like a change of device. The debug override "gamepad:<family>" (core.ui.debug.device) sets both.
-- Core story 59 (0.37.0): notices, markers and tab reset.
-- * A notice's action button (notice.lua) is a focus line of its own, in creation order with the other elements (in a
--   panel: with the panel's lines).
-- * NavKey 2 (Y / FaceButton_Top) while the focused element's row (or the focused row itself) shows its marker dot and has
--   onReset (row.lua R._resettable): onReset(row, "keys"), Handled, before the window's actions.y. Otherwise Y is as
--   before (actions.y, else nothing). Left to the box while a text box types (the y is typed).
-- * NavKey 1 (X / FaceButton_Left) with a bar with onReset and keys on shown in the window (tabs.lua T.resetBar): its
--   reset confirm (none while no custom value shows), Handled; left to the box while a core text box types. Such a window
--   has no actions.x (tabs.lua and screen.lua refuse the pair). LB/RB are unchanged.
-- UI design system story 3 (CAP-3), in both themes:
-- * Hover: a pointer moving into a row focuses the control under it (its widget's IsHovered), never the row's current
--   column; on the row's own background, a list row's first control and a layout row nothing. In mouse mode the UI
--   tick also follows the pointer between the controls of the focused line (a row's OnMouseEnter fires once).
-- * The focused-row band is drawn only on a list's rows and on a grip row, never on a layout row, panel or window.
-- * A text box in a theme whose textbox.underline shows (Polar Night) shows focus as that underline on its bottom edge
--   (WBP_<Core>Textbox SetUnderline) in both input modes, never a chip; nightmare keeps story 1's selection look.
--   UI design system story 8: no theme shows the underline now (alpha 0): in Polar Night a text box and a button drawn by
--   StyleFlat show focus as their own focused state, the 2-unit accent frame (lookOf "frame").
-- * In a panel window (screen.open's title) every focus move but a hover scrolls the element into the body's view
--   (WBP_<Core>Screen ScrollIntoView), after a list's own scroll.
-- UI design system story 9 (CAP-1):
-- * A drop-down (dropdown.lua) is focusable like a button (its Btn the target): Accept is left to its Button, whose click
--   opens the list; the open list's options (kind ddoption, core's window "#dd") are one line each, Accept left to their
--   Button (the click chooses), Back closes the list and focus goes back to the control. Both draw their own focus look
--   (X.KIND[kind].focusLook: the drop-down's hot face, the option's band or selection), never a chip or a band.
-- * A filter line's CLEAR (filterline.lua) is a focus line of its own, as a notice's action. NavKey 5 (R, the right
--   stick pressed) runs the window's first visible filter line's CLEAR (its onClear) while it shows CLEAR; left to the
--   box while a text box types. No window action uses NavKey 5.
-- UI design system story 38 (core 0.54.0): one keyboard map. No printable key but Q / E is an action: X, Y and R do nothing
-- on the keyboard (the pad's X, Y and R3 are as before). The keys are read from the key event with its Shift / Control
-- state (WBP_<Core>Screen's NavKey), never from text:
-- * NavKey 6 Delete (Shift up): the focused row's reset (the row's marker dot shows and it has onReset), as the pad's Y.
-- * NavKey 7 Shift+Delete: the window's tab bar reset confirm, as the pad's X.
-- * NavKey 8 Ctrl+F, 9 F2, 10 F1: the window's actions.search, actions.details and actions.fulltext (screen.open).
-- (a window without marker rows or a reset bar takes actions.resetRow and actions.resetTab instead.) Each is left to the
-- widget while a text box types (the keys are the box's), and an unbound key does nothing (a debug line is the log; the key
-- stays unhandled). Q / E (NavKey 3 / 4) are the tabs' keys and type while a text box types.
local BASE = (...):gsub("%.ui%.focus$", "")
local C = require(BASE .. ".ui.common")
local H = require(BASE .. ".ui.hud")
local X = require(BASE .. ".ui.text")
local CH = require(BASE .. ".ui.choice")
local SL = require(BASE .. ".ui.slider")
local TB = require(BASE .. ".ui.textbox") -- Mod Manager v2 story 4
local A = require(BASE .. ".ui.assets")
local B = require(BASE .. ".ui.button")
local theme = require(BASE .. ".ui.theme")
local RO = require(BASE .. ".ui.reorder")
local HL = require(BASE .. ".ui.help") -- UI design system story 50: the help line
local TABS = require(BASE .. ".ui.tabs") -- core story 55
---@class Nucleus.Ui.Row
local RW = require(BASE .. ".ui.row") -- core story 59: the rows' markers

local F = {}
F.DIR = { left = 0, right = 1, up = 2, down = 3, next = 4, previous = 5 }
F.ACT = { accept = 0, back = 1 }
F.NAV_FN = C.SCREEN_CLASS .. ":" .. C.NAME .. "_OnNav"
local FOCUSABLE = { button = true, checkbox = true, choice = true, slider = true, textbox = true, tab = true,
    dropdown = true, ddoption = true } -- UI design system story 9: a drop-down and its open list's options
local INPUT_DO_NOT_LOCK = 0
local S = { navs = 0, handled = 0, ignored = 0, moves = 0, steps = 0, closes = 0, refocus = 0, recovered = 0,
    scrolls = 0, faults = 0, hooked = false, hookTries = 0, rowLooks = 0, rowBars = 0, faces = 0,
    hovers = 0, hoverIgnored = 0, hoverHooked = false, hoverTries = 0, -- story 36
    rowClicks = 0, rowClickIgnored = 0, rowClickHooked = false, rowClickTries = 0, -- design language story 41
    unhovers = 0, unhoverIgnored = 0, unhoverHooked = false, unhoverTries = 0, unhoverDrops = 0, -- UI design system story 33
    chips = 0, chipFaults = 0, -- story 39
    sels = 0, -- UI design system story 1: nightmare's selection look on a focused value control
    holds = 0, taps = 0, pickups = 0, carryMoves = 0, carryEdges = 0, drops = 0, carryCancels = 0, carryRefocus = 0,
    ups = 0, upHooked = false, upOk = false, upTries = 0, -- story 38
    types = 0, leaves = 0, handBacks = 0, -- Mod Manager v2 story 4: the text box
    rowFocus = 0, rowFocusThrows = 0, sides = 0, actions = 0, actionThrows = 0, apiFocus = 0, -- v2 story 9 (UI-18)
    tabKeys = 0, tabTyping = 0, tabAccepts = 0, devices = 0, -- core story 55
    markKeys = 0, resetKeys = 0, resetFaults = 0 } -- core story 59

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end

-- ---------------------------------------------------------------- the model (pure: element tables only)

local function chainVisible(el)
    local n = 0
    while el and n < 4 do
        if not el.visible then return false end
        el, n = el.panel, n + 1
    end
    return true
end

local gripRow -- below
function F.focusable(el)
    if el ~= nil and el.kind == "row" then return gripRow(el) end -- core story 38
    if el ~= nil and el.kind == "tab" then return TABS.focusable(el) and chainVisible(el) end -- core story 55
    return el ~= nil and not el.removed and FOCUSABLE[el.kind] == true and el.attached == true
        and el.enabled ~= false and el.focusable ~= false and chainVisible(el)
end

local function lineOf(container)
    local line = {}
    for _, ch in ipairs(container.children or {}) do
        if F.focusable(ch) then line[#line + 1] = ch end
    end
    return line
end

-- Core story 38: a movable row of a reorderable list that has no focusable of its own is a focus stop itself.
gripRow = function(el)
    if el.removed or el.attached ~= true or not chainVisible(el) then return false end
    local list = el.panel
    if not (list and list.kind == "list" and list.reorderable == true and RO.movable(el)) then return false end
    for _, ch in ipairs(el.children or {}) do
        if ch.kind ~= "row" and F.focusable(ch) then return false end
    end
    return true
end
F._gripRow = function(el) return gripRow(el) end

-- lines(host, backId) -> { { els = { el, ... }, owner = <row or list id | nil> }, ... }
function F.lines(host, backId)
    local lines = {}
    local function push(els, owner) if #els > 0 then lines[#lines + 1] = { els = els, owner = owner } end end
    -- Core story 55: tab bars placed directly on the window first (a header: Up from the first list row reaches them).
    for _, el in ipairs(C.order) do
        if not el.removed and not el.panel and el.place.host == host and el.kind == "tabs" and el.visible then
            push(TABS.line(el), el.id)
        end
    end
    for _, el in ipairs(C.order) do
        if not el.removed and not el.panel and el.place.host == host and el.kind == "list" and el.visible then
            for _, ch in ipairs(el.children) do
                if not ch.removed then
                    if ch.kind == "row" then
                        if ch.visible then
                            local line = lineOf(ch)
                            if #line == 0 and gripRow(ch) then line = { ch } end -- core story 38: the row itself
                            push(line, ch.id)
                        end
                    elseif F.focusable(ch) then push({ ch }, nil) end
                end
            end
        end
    end
    for _, el in ipairs(C.order) do
        if not el.removed and not el.panel and el.place.host == host and el.id ~= backId then
            if FOCUSABLE[el.kind] then
                if F.focusable(el) then push({ el }, nil) end
            elseif (el.kind == "notice" or el.kind == "filterline") and el.visible then push(lineOf(el), nil) -- core story 59: its action button (story 9: CLEAR)
            elseif el.kind == "row" and el.visible then push(lineOf(el), el.id)
            elseif el.kind == "panel" and el.visible then
                for _, ch in ipairs(el.children) do
                    if not ch.removed then
                        if ch.kind == "row" then
                            if ch.visible then push(lineOf(ch), ch.id) end
                        elseif ch.kind == "tabs" then
                            if ch.visible then push(TABS.line(ch), ch.id) end
                        elseif ch.kind == "notice" or ch.kind == "filterline" then -- core story 59 (UI design system story 9)
                            if ch.visible then push(lineOf(ch), nil) end
                        elseif F.focusable(ch) then push({ ch }, nil) end
                    end
                end
            end
        end
    end
    local back = backId and C.els[backId] or nil
    if F.focusable(back) then push({ back }, "#back") end
    return lines
end

function F.find(lines, el)
    if not el then return nil end
    for li, l in ipairs(lines) do
        for ci, e in ipairs(l.els) do if e == el then return li, ci end end
    end
    return nil
end

-- One step from (li, ci) in direction dir (F.DIR); no wrap: at an end the position stays.
function F.move(lines, li, ci, dir)
    if dir == F.DIR.up or dir == F.DIR.previous then
        if li > 1 then li = li - 1 end
        ci = math.min(ci, #lines[li].els)
    elseif dir == F.DIR.down or dir == F.DIR.next then
        if li < #lines then li = li + 1 end
        ci = math.min(ci, #lines[li].els)
    elseif dir == F.DIR.left then
        if ci > 1 then ci = ci - 1 end
    elseif dir == F.DIR.right then
        if ci < #lines[li].els then ci = ci + 1 end
    end
    return li, ci
end

-- Where focus goes when the focused element is gone, hidden or disabled: the nearest focusable in its line (its row, if
-- the row is still there), else the line now at its old index (the next one), else the previous one, else Back (the
-- last line). lost = { li, ci, owner }.
function F.recover(lines, lost)
    if #lines == 0 then return nil end
    if lost and lost.owner then
        for _, l in ipairs(lines) do
            if l.owner == lost.owner then return l.els[math.min(lost.ci or 1, #l.els)] end
        end
    end
    local li = math.min(math.max((lost and lost.li) or 1, 1), #lines)
    local l = lines[li]
    return l.els[math.min((lost and lost.ci) or 1, #l.els)]
end

-- ---------------------------------------------------------------- widgets (game thread)

local cb = {} -- set by screen.lua: close(id, reason), windowWidget(rec), owner() -> player controller | nil, isTop(rec),
              -- isGlobalTop(rec) (the top window across every dependent), top()
-- Focus moves outside a key event (a model change) only on the global top window: never take focus from another mod's.
local function globalTop(rec)
    if cb.isGlobalTop then return cb.isGlobalTop(rec) end
    return not cb.isTop or cb.isTop(rec)
end

local function widgetOf(el)
    if not el.ref then return nil end
    local ok, w = pcall(C.deref, el.ref)
    return ok and w or nil
end

-- Core story 38: a row's own widget is made focusable (a grip row, or a carried row), or not again.
-- UUserWidget's SetIsFocusable isn't a UFunction (VM run 1: a TrivialObject); its property bIsFocusable is read live by
-- NativeSupportsKeyboardFocus, so it is written directly.
local function focusableRow(row, w, on)
    if not w then return end
    -- The live widget's own flag decides (an address can be reused by a new widget); row.focusOn only marks that core
    -- set it, for the off path.
    if on then
        local okR, cur = pcall(C.prop, w, "bIsFocusable")
        if okR and cur == true then row.focusOn = true return end
        local ok, err = pcall(function() C.count(); w.bIsFocusable = true end)
        if ok then row.focusOn = true
        else C.warnOnce("focus row widget", "making a row focusable failed: %s", firstLine(err)) end
    elseif row.focusOn then
        pcall(function() C.count(); w.bIsFocusable = false end)
        row.focusOn = nil
    end
end

-- The widget keyboard focus goes to: a button's (and a checkbox's) inner Button, a choice's or a slider's own widget;
-- core story 38: a grip row's own widget.
local function targetOf(el)
    local w = widgetOf(el)
    if not w then return nil end
    if el.kind == "row" then focusableRow(el, w, true) return w end
    if el.kind == "button" or el.kind == "checkbox" or el.kind == "tab" or el.kind == "dropdown" or el.kind == "ddoption" then
        local ok, b = pcall(C.prop, w, "Btn")
        return ok and C.valid(b) and b or nil
    end
    return w
end
F._targetOf = targetOf

local function hasFocus(t)
    if not t then return false end
    local ok, yes = pcall(C.call0, t, "HasKeyboardFocus")
    return ok and yes == true
end
F._hasFocus = hasFocus

local function rowOf(el)
    if el and el.kind == "row" then return (not el.removed) and el or nil end -- core story 38: a grip row is its own row
    local p = el and el.panel
    if p and p.kind == "row" and not p.removed then return p end
    return nil
end

-- Core story 39: the input mode ("keys" | "mouse"), one per Lua state, set by the last input (F.input). Every focus
-- look is decided in one place from it (lookOf below). hookDepth: > 0 while this module's OnNav post-hook or F.used (a
-- click, drag end, commit or arrow) runs; a dependent's callback after it is not counted (story 30).
local mode = "keys"
local hookDepth = 0
F._noChip = false -- unit tests only: earlier stories' blocks prove their looks without the chip
local CHIP_KINDS = { button = true, checkbox = true, choice = true, slider = true, textbox = true }
-- The one place a focus look is decided: what el shows (on: it holds the window's focus) in the current input mode.
--   "off"   its own look (not focused)
--   "chip"  keys mode, a button, checkbox, choice, slider or text box inside a row: the focus chip (and its focus look)
--   "sel"   UI design system story 1 (review loop 1): keys mode, a choice, slider or text box inside a row in a theme
--           whose chip is alpha 0 and isn't flat (nightmare): the game's selection material (M_NN_CinematicSelection
--           in the theme's selectionTint) as its background, through the chip's material path (no chip padding, no
--           ink: its focus look colours the value), then its focus look
--   "face"  a dimmed button or a faceless game-look icon-only one (story 28): the focus face, then its focus look
--   "frame" UI design system story 8: in a theme with control frames (Polar Night), a button drawn by StyleFlat or a text
--           box, in both input modes: its own focused state (the 2-unit accent frame: B._focusFrame, TB._focusFrame),
--           never the chip or the underline, and no SetFocusLook. Core story 53: in the keys mode also a labelled button
--           StyleFlat doesn't draw, inside a row, that is dimmed or selected, or faceless (background "none", hover
--           "none") in a row without a band (the frame over the face it has; accent-ink on a selected button's accent face)
--   "hover" anything else focused: its focus look (story 27's hover look) only; core story 53: so a faceless button in a
--           row with the band, which shows focus by the band and its accent bar alone
-- The mouse mode never shows a chip; lone controls and BACK never do.
local VALUE_KINDS = { choice = true, slider = true, textbox = true }
-- UI design system story 3 (CAP-3, MM note 4): the focused-row band is drawn only on a list's rows and on a grip row (a
-- row focused itself), never on a layout row (a row of buttons), a panel or a window
local function banded(row, el)
    return row == el or (row.panel ~= nil and row.panel.kind == "list" and not row.panel.removed)
end
-- Core story 53: in a theme with control frames (Polar Night, flat) a labelled button inside a row never gets the retired
-- solid chip where StyleFlat doesn't draw it: dimmed or selected, the frame; faceless, nothing extra under a band and
-- the frame without one. nil: not one of these (an icon-only one, one with its own background: the chip, as before).
local function framedLook(el, row)
    if el.kind ~= "button" or B._iconOnly(el) then return nil end
    local th = C.themeOf(el)
    if not (th.flat and th.controlFrames) then return nil end
    if el.dimmed or el.selected then return "frame" end
    local s = el.style
    if s and s.a == 0 and s.hoverNone then return banded(row, el) and "hover" or "frame" end
    return nil
end
local function lookOf(el, on)
    if not on then return "off" end
    -- (a text box only once it is framed: an old pak without SetFrame keeps story 1's look and its SetFocusLook)
    if ((el.kind == "textbox" and el.framed) or (el.kind == "button" and el.flatOn)) and C.themeOf(el).controlFrames then return "frame" end
    -- UI design system story 3 (CAP-3, MM note 5): a text box in a theme with a visible underline (Polar Night) shows focus
    -- as that underline on its bottom edge and never fills (no chip), in both input modes
    if el.kind == "textbox" and C.themeOf(el).textbox.underline.a > 0 then return "underline" end
    -- UI design system story 1: no chip in a theme whose chip is alpha 0 (nightmare: the control's own focus look, the
    -- game's selection material, as the game's hover)
    if not F._noChip and mode == "keys" and CHIP_KINDS[el.kind] == true and rowOf(el) ~= nil then
        local framed = framedLook(el, rowOf(el))
        if framed then return framed end
        local th = C.themeOf(el)
        if th.focusChipSolid.a > 0 then return "chip" end
        if VALUE_KINDS[el.kind] and not th.flat then return "sel" end
    end
    if B._needsFace(el) then return "face" end
    return "hover"
end
F._lookOf = lookOf
-- An icon-only control's chip padding: the theme's focusChipPad, at most half the row's gap and the row's own padding
-- (X._rowPad: a list row's listRowPadX / listRowPadY included), never below 0.
local function chipPad(el)
    local row = rowOf(el)
    if not row then return 0 end
    local px, py = X._rowPad(row)
    local p = math.min(C.themeOf(el).focusChipPad, math.floor((row.gapUnits or 0) / 2), px, py)
    return math.max(p, 0)
end
F._chipPad = chipPad
-- The content tint that draws the generator's text colour (theme.coreGen.boxText, the slider box's and text box's) in
-- the chip's ink (the theme's focusChipInk): a Border's content tint multiplies its content (as the generated
-- FocusTint, which reaches the hover colour).
local function inkTint(el)
    local t, ink = theme.coreGen.boxText, C.themeOf(el).focusChipInk
    return { R = ink.r / t.r, G = ink.g / t.g, B = ink.b / t.b, A = ink.a }
end
-- A choice's or a slider's chip: its own Background (padding 0, as its look's) from the instance, else solid; a
-- choice's value in the chip's ink (its font from the cache; a miss leaves the chip "solid", so the tick completes it).
-- lookKey "chip": its own look is drawn again by its style. A slider's number takes the ink after its focus look
-- (setLook).
local chipFontLater -- UI design system story 28: set after setLook (the redraw of a chip whose font was not cached)
local function chipControl(el, w, mid)
    local th = C.themeOf(el)
    el.lookKey = "chip"
    if mid then
        local t = th.focusChipTint
        X._bgMaterial(th, w, mid, "selection", t, 0)
    else
        local c = th.focusChipSolid
        C.count(); w:SetBackgroundSolid()
        C.count(); w:SetBackground(c.r, c.g, c.b, c.a)
    end
    local whole = mid ~= nil or th.flat
    if el.kind == "choice" then
        local r = th.controlFont
        local font = A.get("font:" .. r.font, true) or A.get("font:Engine", true)
        local ink = th.focusChipInk
        if font then C.count(); w:SetValueLook(font, r.size, ink.r, ink.g, ink.b, ink.a)
        else
            whole = false
            -- story 28: a flat theme never gets the instance, so no tick would draw the chip's font again: it is drawn
            -- again on the next UI tick, outside hooks (3 tries: a font that can't be loaded stops there)
            if (el.chipTries or 0) < 3 then X._laterAlso(el, chipFontLater) end
        end
    end
    el.chipOn = whole and "strong" or "solid"
    if whole then el.chipTries = nil end
    return true
end
local function chipOn(el, w)
    if el.chipOn == "strong" then return end
    local flat = C.themeOf(el).flat
    local mid = nil
    if not flat then -- a flat theme's chip is its solid colour (no game material)
        local okM, m = pcall(A.focusChipMaterial, w, hookDepth > 0)
        if okM then mid = m end
    end
    if el.chipOn == "solid" and not mid then return end -- solid already; the tick tries the instance again (a flat theme: done)
    el.chipOn = "pending" -- until the whole chip is on: a failed one is restored on unfocus and tried again by the tick
    local ok, res = pcall(function()
        if el.kind == "button" or el.kind == "checkbox" then return B._chip(el, w, mid, chipPad(el)) end
        return chipControl(el, w, mid)
    end)
    if ok and res then S.chips = S.chips + 1
    elseif ok then el.chipOn = nil -- nothing drawn (a game-look labelled button without an instance keeps its face)
    else
        S.chipFaults = S.chipFaults + 1
        C.warnOnce("focus chip", "'%s': the focus chip failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(res))
    end
end
-- UI design system story 1 (review loop 1): the "sel" look (lookOf) on a choice, slider or text box: its Background in
-- the game's selection material at the theme's selectionTint, padding 0 (as its look's). el.chipOn = "sel" once drawn
-- (chipOff, below, takes it off as it takes a chip off: the kind's own style draws its own look again); el.lookKey =
-- "chip" makes that style redraw. Inside a hook only the cache: a miss is drawn by the next UI tick.
local function selOn(el, w)
    if el.chipOn == "sel" then return end
    local m = A.get("mat:selection", hookDepth > 0)
    if not m then return end
    local t = C.themeOf(el).selectionTint
    local ok, err = pcall(function()
        el.lookKey = "chip"
        X._bgMaterial(C.themeOf(el), w, m, "selection", t, 0)
    end)
    if ok then el.chipOn = "sel" S.sels = S.sels + 1
    else
        el.chipOn = "selPending" -- restored on unfocus, tried again by the tick
        S.chipFaults = S.chipFaults + 1
        C.warnOnce("focus selection", "'%s': the selection look failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(err))
    end
end
F._selOn = selOn

-- The chip goes: the kind's own style draws it again (a button's style also puts its render scales back to 1).
local function chipOff(el, w)
    if el.kind == "choice" or el.kind == "slider" or el.kind == "textbox" then el.lookKey = nil end -- its own look is drawn again
    local ok, err = pcall(X.KIND[el.kind].style, el, w, false)
    el.chipOn, el.faceOn = nil, nil
    if not ok then
        S.chipFaults = S.chipFaults + 1
        C.warnOnce("focus chip restore", "'%s': the focus chip could not be removed: %s", el.id, firstLine(err))
    end
end

local function setLook(el, on)
    if el and el.kind == "row" then return end -- core story 38: a grip row's look is the band (setRow)
    if el and el.kind == "tab" then -- core story 55: a tab's own look (the underline), never a chip or a face
        local ok, err = pcall(TABS.focusLook, el, on)
        if not ok then C.warnOnce("focus look tab", "a tab's focus look failed: %s", firstLine(err)) end
        return
    end
    local w = el and widgetOf(el)
    if not w then
        if el then el.chipOn = nil end -- its widget is gone (a new one starts without a chip)
        return
    end
    -- UI design system story 9: a kind that draws its own focus look (a drop-down, an option of its open list)
    local K = X.KIND[el.kind]
    if K and K.focusLook then
        local okK, errK = pcall(K.focusLook, el, w, on)
        if not okK then C.warnOnce("focus look " .. el.kind, "'%s': its focus look failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(errK)) end
        return
    end
    local look = lookOf(el, on)
    -- Core story 39: a look that isn't wanted goes first (unfocused, the other input mode, outside a row): the kind's own
    -- style draws it again (SetColors / SetMaterials turn FocusLook off, so SetFocusLook below sets it afresh).
    local sel = el.chipOn == "sel" or el.chipOn == "selPending"
    if el.chipOn and look ~= (sel and "sel" or "chip") then chipOff(el, w) end
    -- UI design system story 3: the text box's underline on (look "underline") or off (any other look)
    if look == "underline" or el.underOn then
        local want = look == "underline"
        -- el.underOn: the element's live widget shows it (cleared whenever a fresh widget is attached: text.lua)
        if want ~= (el.underOn == true) then
            local tb = C.themeOf(el).textbox
            local c = tb.underline
            local okU = X._setter("SetUnderline", function() C.count(); w:SetUnderline(c.r, c.g, c.b, want and c.a or 0, tb.underlineH) end)
            el.underOn = (okU and want) or nil
        end
    end
    -- core story 53: a focus face goes first (its restore re-styles the button, which would take a new frame off again)
    if el.faceOn and look ~= "face" then
        local okS, errS = pcall(X.KIND[el.kind].style, el, w, false) -- it clears faceOn
        el.faceOn = nil
        if not okS then C.warnOnce("focus face restore", "button '%s': restoring its own look failed: %s", el.id, firstLine(errS)) end
    end
    -- UI design system story 8: the focused state on (look "frame") or off (any other look)
    if look == "frame" or el.frameOn then
        local want = look == "frame"
        if want ~= (el.frameOn == true) then
            local okR, drawn = pcall(el.kind == "textbox" and TB._focusFrame or B._focusFrame, el, w, want)
            local errR = drawn
            if okR and drawn == true and want then S.frames = (S.frames or 0) + 1 end
            if not okR then C.warnOnce("focus frame", "'%s': its focused state failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(errR)) end
        end
    end
    if look == "chip" then chipOn(el, w) end
    if look == "sel" then selOn(el, w) end
    -- Core story 28: a face first where the hover look shows nothing (SetMaterials / SetColors turn FocusLook off).
    if look == "face" and not el.faceOn then
        local okF, res = pcall(B._focusFace, el, w)
        if okF and res then S.faces = S.faces + 1
        elseif not okF then C.warnOnce("focus face", "button '%s': its focus face failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(res)) end
    end
    if look == "frame" then return end -- story 8: the focused state is the whole look
    local ok, err = pcall(function() C.count(); w:SetFocusLook(on) end)
    if not ok then C.warnOnce("focus look", "the focus look failed (is %s's pak current?): %s", C.NAME, firstLine(err)) end
    if look == "chip" and (el.kind == "slider" or el.kind == "textbox") and el.chipOn then
        -- after SetFocusLook (it sets the number box's content tint): the number (a text box's text) in the ink
        local okT, errT = pcall(function() C.count(); w.Background:SetContentColorAndOpacity(inkTint(el)) end)
        if not okT then
            S.chipFaults = S.chipFaults + 1
            C.warnOnce("focus chip", "'%s': the focus chip failed (is %s's pak current?): %s", el.id, C.NAME, firstLine(errT))
        end
    elseif el.kind == "slider" or el.kind == "textbox" then
        -- UI design system story 1: after SetFocusLook, the typed text in its theme's colour (focused: hover)
        local okT, errT = pcall(X._boxTint, el, w, on)
        if not okT then C.warnOnce("focus look", "the focus look failed (is %s's pak current?): %s", C.NAME, firstLine(errT)) end
    end
end

chipFontLater = function(e)
    if e.chipOn ~= "solid" then return end
    for _, rec in pairs(C.windows) do
        if rec.open and rec.lookId == e.id then
            e.chipTries = (e.chipTries or 0) + 1
            pcall(A.preloadThemes)
            e.chipOn = nil
            setLook(e, true)
            return
        end
    end
end

-- Core story 28: the row holding the focused element. on: the selection material behind it (el.selBg marks it; text.lua
-- clears the mark on any re-style); off: its own background (worn strip, colour or explicit background) through
-- text.lua's own path. True when the row shows the highlight (on) or a live row was restored (off).
-- Core story 30: with the theme's focusRowStrong the highlight is the strong look (assets.lua A.focusRowMaterial, an
-- instance of the selection material with lifted fill colours, in focusRowTint); while that instance can't be had (none
-- alive inside core's key or click handling, control dispatch or a Construct hook; or it failed) the plain selection in
-- rowTint. row.selBg records which ("strong" | "plain" | "solid"), so the UI tick upgrades a plain one (hookDepth:
-- above). UI design system story 1: the band is a Nucleus addition: a theme whose band is alpha 0 (nightmare) shows
-- none (the row keeps its own background; only the focused control shows the selection), a flat theme (Polar Night) draws
-- it as its solid focusRowSolid. A grip row focused itself (self) in such a theme shows the game's selection material
-- at selectionTint as its background (the plain look below), as a focused control does; a row that only holds the
-- focused control keeps no band.
-- The list a row is placed in when that list was created with side (hover only lights its rows), else nil.
local function sideListOf(row)
    local list = row and row.kind == "row" and not row.like and row.panel
    local sp = list and list.kind == "list" and not list.removed and list.sideId and C.els[list.sideId] or nil
    if sp and not sp.removed then return list end
    return nil
end
F._sideListOf = sideListOf
-- Whether el sits inside the side panel of list (directly, or in a row of it).
local function inSideOf(el, list)
    local sp = list and list.sideId and C.els[list.sideId] or nil
    local up, n = el and el.panel, 0
    while up and sp and n < 3 do
        if up == sp then return true end
        up, n = up.panel, n + 1
    end
    return false
end
local function rowLook(row, on, self)
    local w = widgetOf(row)
    if not w then return false end
    if on then
        local th = C.themeOf(row)
        local selfSel = false
        -- design language story 38 (C24): where the band is alpha 0 (nightmare) a side list's selected row is a solid
        -- fill, theme.rowSelectSolid (the game's selection material is a faint line on a row this wide)
        local sideSolid = th.focusRowTint.a <= 0 and not self and th.rowSelectSolid ~= nil and sideListOf(row) ~= nil
        if th.focusRowTint.a <= 0 and not sideSolid then
            if not self then return false end
            selfSel = true
        end
        if (th.flat and not selfSel) or sideSolid then
            -- story 39 (C24): a flat theme's band carries the accent bar (a grip row has none, nightmare's solid fill none)
            local bar = th.flat and not sideSolid and th.rowSelectBar and th.rowSelectBar.w > 0 and th.rowSelectBar or nil
            if row.selBg == "solid" then
                if bar and not row.barOn and X._selBar(row, w, bar) then S.rowBars = S.rowBars + 1 end
                return true
            end
            local c = sideSolid and th.rowSelectSolid or th.focusRowSolid
            local okS, errS = pcall(function()
                if row.matBg then C.count(); w:SetBackgroundSolid() end
                C.count(); w:SetBackground(c.r, c.g, c.b, c.a)
                C.count(); w:SetBackgroundPadding(row.style.pad)
            end)
            if not okS then C.warnOnce("focus row", "row '%s': the focus highlight failed (is %s's pak current?): %s", row.id, C.NAME, firstLine(errS)) return false end
            X._applyRowPad(row, w)
            row.matBg, row.selBg = nil, "solid"
            S.rowLooks = S.rowLooks + 1
            if bar and X._selBar(row, w, bar) then S.rowBars = S.rowBars + 1 end
            return true
        end
        local strong = th.focusRowStrong == true and not selfSel
        if row.selBg == "strong" or (row.selBg and not strong) then return true end
        local m, t, look = nil, nil, nil
        if strong then
            local okM, mid = pcall(A.focusRowMaterial, w, hookDepth > 0)
            if okM and mid then m, t, look = mid, th.focusRowTint, "strong" end
        end
        if not m then
            if row.selBg then return true end -- already the plain selection; the tick tries the strong look again
            m, t, look = A.get("mat:selection"), selfSel and th.selectionTint or th.rowTint, "plain"
        end
        if not m then return false end
        local ok, err = pcall(X._bgMaterial, th, w, m, "selection", t, row.style.pad)
        if not ok then C.warnOnce("focus row", "row '%s': the focus highlight failed (is %s's pak current?): %s", row.id, C.NAME, firstLine(err)) return false end
        X._applyRowPad(row, w) -- story 39: a list row keeps its taller padding
        row.matBg, row.selBg = true, look
        S.rowLooks = S.rowLooks + 1
        return true
    end
    local ok, err = pcall(X._backgroundStyle, row, w, false)
    row.selBg = nil
    if not ok then C.warnOnce("focus row restore", "row '%s': restoring its own background failed: %s", row.id, firstLine(err)) end
    return true
end
F._rowLook = rowLook

-- The highlighted row of rec's window becomes el's row (nil: none). At most one per window; a row that is gone
-- (removed, or its widget gone) is forgotten without a call.
local function setRow(rec, el)
    local row = rowOf(el)
    if row and not banded(row, el) then row = nil end -- a list's rows and grip rows only (banded, above)
    local cur = rec.lookRowId
    -- story 38 (C24): focus moved from a side list's selected row into that list's side panel: the row keeps its band
    if not row and cur and el then
        local old = C.els[cur]
        if old and not old.removed and old.kind == "row" and inSideOf(el, sideListOf(old)) then
            if rowLook(old, true, false) then return end -- drawn again after a re-style; a row whose widget is gone is forgotten below
        end
    end
    if cur and not (row and row.id == cur) then
        local old = C.els[cur]
        if old and not old.removed and old.kind == "row" then rowLook(old, false) end
        rec.lookRowId = nil
    end
    if row and row.selBg == "hover" then row.selBg = nil; if rec.hoverRowId == row.id then rec.hoverRowId = nil end end -- story 33: the band replaces the light
    if row and rowLook(row, true, row == el) then rec.lookRowId = row.id end
end
F._setRow = setRow

-- ---------------------------------------------------------------- design language story 33 (CAP-17): the hover light
-- The light off: the row's own background back (never the band: a selected row keeps it).
local function hoverOff(rec)
    local id = rec.hoverRowId
    rec.hoverRowId = nil
    local old = id and C.els[id] or nil
    if old and not old.removed and old.kind == "row" and old.selBg == "hover" then rowLook(old, false) end
end
-- The light on a row: the theme's rowHoverSolid (a surface fill) as the row's background; none on the selected row.
local function hoverOn(rec, row)
    if rec.hoverRowId == row.id and row.selBg == "hover" then return true end
    hoverOff(rec)
    if rec.lookRowId == row.id then return true end
    local w = widgetOf(row)
    if not w then return false end
    local c = C.themeOf(row).rowHoverSolid
    local ok, err = pcall(function()
        if row.matBg then C.count(); w:SetBackgroundSolid() end
        C.count(); w:SetBackground(c.r, c.g, c.b, c.a)
        C.count(); w:SetBackgroundPadding(row.style.pad)
    end)
    if not ok then C.warnOnce("hover light", "row '%s': the hover light failed (is %s's pak current?): %s", row.id, C.NAME, firstLine(err)) return false end
    X._applyRowPad(row, w)
    X._selBar(row, w, nil) -- story 39: the light never carries the accent bar
    row.matBg, row.selBg = nil, "hover"
    rec.hoverRowId = row.id
    S.hoverLights = (S.hoverLights or 0) + 1
    return true
end
F._hoverOn, F._hoverOff = hoverOn, hoverOff
-- The pad or keys moved focus: the light goes and stays off until the mouse moves.
local function hoverHide(rec)
    hoverOff(rec)
    rec.hoverHidden = true
end
F._hoverHide = hoverHide

-- ---------------------------------------------------------------- UI-18: a list's onFocus
-- The list row an element sits in (a row placed in a list) and that list; nil otherwise.
local function listRowOf(el)
    local row = rowOf(el)
    local list = row and row.panel
    if list and list.kind == "list" and not list.removed then return row, list end
    return nil
end
F._listRowOf = listRowOf
-- UI design system story 25: whether a list's onFocus is held back. list.frozen (list.setFrozen), or freezeWhenCovered
-- while the list's window is not the global top window (another window, of any mod, is above it).
local function listFrozenRaw(list)
    if list.frozen == true then return true end
    if list.freezeWhenCovered ~= true then return false end
    local host = C.hostOf(list)
    if type(host) ~= "string" or C.hostKind(host) ~= "screen" then return false end
    local rec = C.windows[host:sub(8)]
    if not (rec and rec.open) then return false end
    return not globalTop(rec)
end
-- Never raises: a fault while asking (a dead window, a failing host lookup) counts as not frozen, logged once.
local function listFrozen(list)
    local ok, res = pcall(listFrozenRaw, list)
    if not ok then C.warnOnce("listFrozen", "list freeze check failed: %s (treated as not frozen)", firstLine(res)) return false end
    return res == true
end
F.listFrozen = listFrozen
-- Lists that heard a focus move while frozen: they owe one catch-up when they thaw (F.thaw).
local frozenPending = {}
-- Lists whose focused row changed and whose onFocus hasn't heard it yet; drained once, never re-entrantly.
local focusQueue, firing = {}, false
local drainBody
local function drainFocus()
    firing = true
    local ok, err = pcall(drainBody)
    firing = false -- on every exit path
    if not ok then
        focusQueue = {}
        error(err, 0)
    end
end
drainBody = function()
    local guard = 0
    while #focusQueue > 0 and guard < 64 do
        guard = guard + 1
        local list = table.remove(focusQueue, 1)
        local row = list.focusRowId and C.els[list.focusRowId] or nil
        if listFrozen(list) then
            if type(list.onFocus) == "function" and not list.removed then frozenPending[list] = true end -- story 25
        elseif type(list.onFocus) == "function" and not list.removed and row and not row.removed and list.firedRowId ~= row.id then
            list.firedRowId = row.id
            S.rowFocus = S.rowFocus + 1
            local ok, err = C.callDependent(list.onFocus, list.handle, row.handle)
            if not ok then
                S.rowFocusThrows = S.rowFocusThrows + 1
                if not list.warnedFocus then
                    list.warnedFocus = true
                    C.log.warn("list '%s' onFocus: %s", list.id, firstLine(err))
                end
            end
        end
    end
    if #focusQueue > 0 then
        C.warnOnce("onFocus guard", "list onFocus: %d queued notification(s) dropped after 64 in one move (a callback keeps moving focus)", #focusQueue)
    end
    focusQueue = {}
end
-- The focus model is on el now: its list's onFocus when it moved into another row of that list.
local function noteRow(el)
    local row, list = listRowOf(el)
    if not row or list.focusRowId == row.id then return end
    list.focusRowId = row.id
    if type(list.onFocus) ~= "function" then list.firedRowId = row.id return end
    if listFrozen(list) then frozenPending[list] = true return end -- story 25: recorded, heard on the thaw
    focusQueue[#focusQueue + 1] = list
    if not firing then drainFocus() end
end
F._noteRow = noteRow
-- Story 25: a list that thawed hears one catch-up onFocus for its current row when that differs from the last one fired.
-- Called from the UI tick and from list.setFrozen; never raises.
function F.thaw()
    if next(frozenPending) == nil then return end
    local due = {}
    for list in pairs(frozenPending) do
        if list.removed or type(list.onFocus) ~= "function" then frozenPending[list] = nil
        elseif not listFrozen(list) then frozenPending[list] = nil; due[#due + 1] = list end
    end
    for _, list in ipairs(due) do
        local row = list.focusRowId and C.els[list.focusRowId] or nil
        if row and not row.removed and list.firedRowId ~= row.id then focusQueue[#focusQueue + 1] = list end
    end
    if #focusQueue > 0 and not firing then
        local ok, err = pcall(drainFocus)
        if not ok then C.warnOnce("onFocus thaw", "list onFocus catch-up failed: %s", firstLine(err)) end
    end
end
-- A fresh open: the window's lists forget their focused row (the first focus there is a move into a row).
local function forgetRows(host)
    for _, el in ipairs(C.order) do
        if el.kind == "list" and not el.removed and not el.panel and el.place.host == host then el.focusRowId, el.firedRowId = nil, nil end
    end
end

-- Core story 28: the window no longer holds focus (another window covers it, or it closed): its focused element and
-- row go back to their own look; the model keeps the element (focusId) for the return.
local windowGone -- core story 38, below
function F.blur(rec)
    windowGone(rec)
    if rec.lookId then
        local old = C.els[rec.lookId]
        if old and not old.removed then setLook(old, false) end
        rec.lookId = nil
    end
    if rec.lookRowId then setRow(rec, nil) end
end

-- The list a focused element sits in (a row in a list, or a list's own child) and the widget to scroll into view.
-- UI design system story 3: and a panel window's scrolling body (WBP_<Core>Screen's ScrollIntoView) scrolls the focused
-- element (its row in a list, or itself) into view.
local function bodyScroll(el, item)
    local host = C.hostOf(el)
    if type(host) ~= "string" or C.hostKind(host) ~= "screen" then return end
    local rec = C.windows[host:sub(8)]
    if not (rec and rec.open and rec.panelOn) then return end
    local w = cb.windowWidget and cb.windowWidget(rec)
    local iw = widgetOf(item) or widgetOf(el)
    if not (w and iw) then return end
    local ok = X._setter("ScrollIntoView", function() C.count(); w:ScrollIntoView(iw) end)
    if ok then S.bodyScrolls = (S.bodyScrolls or 0) + 1 end
end
F._bodyScroll = bodyScroll
local function scrollIntoView(el)
    local p = el.panel
    local list, item = nil, el
    if p and p.kind == "list" then list = p
    elseif p and p.kind == "row" and p.panel and p.panel.kind == "list" then list, item = p.panel, p end
    if p and p.kind == "row" and not list then item = p end
    if list then
        local lw, iw = widgetOf(list), widgetOf(item)
        if lw and iw then
            local ok, err = pcall(function()
                local scroll = lw.Scroll
                C.count(); scroll:ScrollWidgetIntoView(iw, false, 0, list.gapUnits or 0) -- IntoView, no animation
            end)
            if not ok then C.warnOnce("scroll into view", "scrolling a focused row into view failed: %s", firstLine(err))
            else S.scrolls = S.scrolls + 1 end
        end
    end
    local okB, errB = pcall(bodyScroll, el, item)
    if not okB then C.warnOnce("body scroll", "scrolling a focused element into the panel body failed: %s", firstLine(errB)) end
end

local function backIdOf(rec) return "#close:" .. rec.id end
F._backIdOf = backIdOf

-- UI design system story 50: the window's help line. The row under the pointer: a control of a line under it, else a row
-- of the window with help whose own widget is hovered (its label, its background). Mouse mode only.
local function hoverRowOf(rec)
    local lines = F.lines(C.windowHost(rec.id), backIdOf(rec))
    for _, l in ipairs(lines) do
        local e = F._hoveredIn(l.els)
        if e then return rowOf(e) end
    end
    local host, n = C.windowHost(rec.id), 0
    for _, el in ipairs(C.order) do
        if el.kind == "row" and el.help and not el.removed and C.hostOf(el) == host then
            n = n + 1
            if n > 64 then break end
            local w = el.ref and C.deref(el.ref)
            if w then
                local ok, yes = pcall(C.call0, w, "IsHovered")
                if ok and yes == true then return el end
            end
        end
    end
    return nil
end
-- What the line shows now, from the model's focus and (mouse mode) the pointer. Never raises.
local function helpUpdate(rec)
    if not (rec and rec.open and rec.helpLine and rec.helpParts and globalTop(rec)) then return end
    local ok, err = pcall(function()
        local fel = rec.focusId and C.els[rec.focusId] or nil
        local focusRow = fel and rowOf(fel) or nil
        local hoverRow = mode == "mouse" and hoverRowOf(rec) or nil
        HL.windowShow(rec, HL.text(HL.pick(mode, focusRow, hoverRow)))
        S.helpUpdates = (S.helpUpdates or 0) + 1
    end)
    if not ok then C.warnOnce("help update", "window '%s': its help line was not updated: %s", rec.id, firstLine(err)) end
end
F._helpUpdate = helpUpdate
HL.refresher = helpUpdate
-- Every open window's line again (a hover, a mode change): only a window with a help line does anything.
local function helpAll()
    for _, rec in pairs(C.windows) do
        if rec.open and rec.helpLine then helpUpdate(rec) end
    end
end

-- Moves keyboard focus to el (an element of rec's window): the target gets keyboard focus (and, with mode, the UI input
-- mode), the old look goes, el's look comes, rec remembers el. False when el has no live target. noScroll (story 36: a
-- hover): the list is not scrolled.
local function focusEl(rec, el, lines, mode, noScroll)
    local t = targetOf(el)
    if not t then return false end
    if mode then
        local pc = cb.owner and cb.owner()
        if pc then
            local okM, errM = pcall(function()
                StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"):SetInputMode_UIOnlyEx(pc, t, INPUT_DO_NOT_LOCK, false)
            end)
            if not okM then C.warnOnce("focus input mode", "setting the window's input mode failed: %s", firstLine(errM)) end
        end
    end
    local okK, errK = pcall(C.call0, t, "SetKeyboardFocus")
    if not okK then C.warnOnce("focus move", "moving keyboard focus to '%s' failed: %s", el.id, firstLine(errK)) end
    if rec.lookId and rec.lookId ~= el.id then
        local old = C.els[rec.lookId]
        if old and not old.removed then setLook(old, false) end
    end
    setLook(el, true)
    setRow(rec, el)
    rec.lookId = el.id
    rec.focusId = el.id
    helpUpdate(rec) -- UI design system story 50: the line follows the one focus choke point
    local li, ci = F.find(lines, el)
    rec.focusPos = li and { li = li, ci = ci, owner = lines[li].owner } or rec.focusPos
    if not noScroll then scrollIntoView(el) end
    S.moves = S.moves + 1
    noteRow(el) -- UI-18: last, so the dependent sees the move done
    return true
end

-- The window widget itself takes focus (a window with nothing focusable).
local function focusWindowWidget(rec, mode)
    local w = cb.windowWidget and cb.windowWidget(rec)
    if not w then return end
    if mode then
        local pc = cb.owner and cb.owner()
        if pc then
            local okM, errM = pcall(function()
                StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"):SetInputMode_UIOnlyEx(pc, w, INPUT_DO_NOT_LOCK, false)
            end)
            if not okM then C.warnOnce("focus input mode", "setting the window's input mode failed: %s", firstLine(errM)) end
        end
    end
    local okK, errK = pcall(C.call0, w, "SetKeyboardFocus")
    if not okK then C.warnOnce("focus move window", "moving keyboard focus to window '%s' failed: %s", rec.id, firstLine(errK)) end
    if rec.lookId then
        local old = C.els[rec.lookId]
        if old and not old.removed then setLook(old, false) end
        rec.lookId = nil
    end
    setRow(rec, nil)
end

-- Where keyboard focus is in rec's window now: the element whose target holds it (the remembered one first; another
-- one when Slate moved focus, a mouse click or the analog stick: the model follows), "window" when the window widget
-- itself holds it, nil when something else does (a text box).
local function focusedIn(rec, lines)
    local el = rec.focusId and C.els[rec.focusId] or nil
    if el and F.find(lines, el) and hasFocus(targetOf(el)) then return el end
    for _, l in ipairs(lines) do
        for _, e in ipairs(l.els) do
            if e ~= el and hasFocus(targetOf(e)) then
                if rec.lookId ~= e.id then
                    if rec.lookId and C.els[rec.lookId] then setLook(C.els[rec.lookId], false) end
                    setLook(e, true)
                    rec.lookId = e.id
                end
                setRow(rec, e)
                rec.focusId = e.id
                local li, ci = F.find(lines, e)
                rec.focusPos = { li = li, ci = ci, owner = l.owner }
                noteRow(e) -- UI-18
                return e
            end
        end
    end
    local w = cb.windowWidget and cb.windowWidget(rec)
    if w and hasFocus(w) then return "window" end
    return nil
end
F._focusedIn = focusedIn

-- Mod Manager v2 story 4: the text box of these lines whose EditableText holds keyboard focus (typing), or nil.
local function typingIn(lines)
    for _, l in ipairs(lines) do
        for _, e in ipairs(l.els) do
            if e.kind == "textbox" then
                local w = widgetOf(e)
                if w and TB._typing(e, w) then return e end
            end
        end
    end
    return nil
end
F._typingIn = typingIn

-- UI design system story 38: a slider's number box types too (its keys are the box's): the keyboard map's keys leave it alone.
local function sliderTyping(lines)
    for _, l in ipairs(lines) do
        for _, e in ipairs(l.els) do
            if e.kind == "slider" then
                local w = widgetOf(e)
                if w and TB._typing(e, w) then return e end
            end
        end
    end
    return nil
end

-- Core story 59: whether a host has a row with a marker (else Y is exactly as before).
function F._hostHasMarker(host)
    for _, el in ipairs(C.order) do
        if el.kind == "row" and el.marker and not el.removed and C.hostOf(el) == host then return true end
    end
    return false
end

-- Core story 36: the platform cursor position when the keys or a window last took the band ({ x, y } | nil: unknown). A
-- hover at that position is content moving under a still pointer, not a pointer move.
local pointerAt = nil
local function pointerNow()
    local ok, x, y = pcall(function()
        local p = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary"):GetMousePositionOnPlatform()
        return p.X, p.Y
    end)
    if ok and type(x) == "number" and type(y) == "number" and x == x and y == y then return { x = x, y = y } end
    return nil
end
local function rememberPointer() pointerAt = pointerNow() end
local function samePointer()
    if not pointerAt then return false end
    local p = pointerNow()
    if not p then return false end -- unreadable: never blocks a hover
    return math.abs(p.x - pointerAt.x) < 1 and math.abs(p.y - pointerAt.y) < 1
end
-- Core story 42 (0.17.1): is the gamepad the current input? The game runs CommonUI: on gamepad input its analog cursor
-- moves or hides the platform cursor and can turn the Accept button into a simulated mouse click, which would look like
-- a real pointer move or a mouse click here. CommonInputSubsystem (the window's player controller's local player) knows:
-- true while its current input type is Gamepad (ECommonInputType 1); for a click (click true) also when its
-- bIsGamepadSimulatedClick is set. A hover never reads that flag: it can stay set after the simulated click, and a stale
-- flag must not block a real mouse hover (the type reads MouseAndKeyboard as soon as the mouse moves). A missing class
-- or no subsystem: false (story 39's rules); a failing call: false and one WARN naming the focus chip.
-- The class is a native one, found by StaticFindObject; after a miss it is not looked up again in this Lua state (a
-- miss scans every object). No UObject is kept across calls, no asset is loaded and no hook registered.
local CI_CLASS = "/Script/CommonInput.CommonInputSubsystem"
local CI_GAMEPAD = 1
local ciMissing = false
local function gamepadInput(click)
    if ciMissing then return false end
    local ok, yes = pcall(function()
        local cls = StaticFindObject(CI_CLASS)
        if not C.valid(cls) then ciMissing = true return false end
        local pc = cb.owner and cb.owner()
        if not C.valid(pc) then return false end
        local sub = StaticFindObject("/Script/Engine.Default__SubsystemBlueprintLibrary"):GetLocalPlayerSubsystem(pc, cls)
        if not C.valid(sub) then return false end
        if sub:GetCurrentInputType() == CI_GAMEPAD then return true end
        return click == true and sub.bIsGamepadSimulatedClick == true
    end)
    if not ok then
        C.warnOnce("focus chip gamepad", "the focus chip's gamepad check (CommonInputSubsystem) failed: %s", firstLine(yes))
        return false
    end
    return yes == true
end
F._gamepadInput = gamepadInput
F._resetGamepadInput = function() ciMissing = false end
-- Core story 55: the device ("gamepad" | "keyboard") from CommonInputSubsystem's current input type; keyboard without
-- CommonInput, without a player controller, or when the read fails (story 42's one WARN). The debug override
-- (core.ui.debug.device, for tests: the VM sends no pad input) wins.
local deviceOverride = nil
-- Core story 58: the pad family (F.device's second value).
F.FAMILIES = { "generic", "playstation", "steam", "steamdeck", "switch", "xbox" }
local FAMILY = {}
for _, n in ipairs(F.FAMILIES) do FAMILY[n] = true end
F.isFamily = function(v) return type(v) == "string" and FAMILY[v] == true end
local familyOverride = nil
local FAMILY_US = 250000
local fam = { v = nil, at = nil, calls = 0 }
local function padFamily()
    if A.hooked() then return fam.v end -- never Steam inside a hook: the last answer
    local now = C.micros and C.micros() or nil
    if fam.at and now and now - fam.at < FAMILY_US then return fam.v end
    fam.at = now
    local native = _G[C.NAME .. "_PadFamily"]
    if type(native) ~= "function" then fam.v = nil return nil end
    fam.calls = fam.calls + 1
    local ok, f = pcall(native)
    fam.v = (ok and FAMILY[f]) and f or nil
    return fam.v
end
F._padFamily = padFamily
F._resetFamily = function() fam.v, fam.at, fam.calls = nil, nil, 0 end
F._familyCalls = function() return fam.calls end
local function device()
    if deviceOverride then
        if deviceOverride == "gamepad" then return "gamepad", familyOverride end
        return deviceOverride
    end
    if ciMissing then return "keyboard" end
    local ok, t = pcall(function()
        local cls = StaticFindObject(CI_CLASS)
        if not C.valid(cls) then ciMissing = true return nil end
        local pc = cb.owner and cb.owner()
        if not C.valid(pc) then return nil end
        local sub = StaticFindObject("/Script/Engine.Default__SubsystemBlueprintLibrary"):GetLocalPlayerSubsystem(pc, cls)
        if not C.valid(sub) then return nil end
        return sub:GetCurrentInputType()
    end)
    if not ok then
        C.warnOnce("focus chip gamepad", "the focus chip's gamepad check (CommonInputSubsystem) failed: %s", firstLine(t))
        return "keyboard"
    end
    if tonumber(t) == CI_GAMEPAD then return "gamepad", padFamily() end
    return "keyboard"
end
F.device = device
local deviceNow, familyNow = nil, nil
local deviceListeners = {}
function F.onDevice(fn) deviceListeners[#deviceListeners + 1] = fn end
-- Reads the device again; a change of device or (core story 58) of pad family calls every listener (under pcall) with
-- (device, family). Returns the device and family (nil: nothing listens, so it isn't read: a click or a key costs no
-- CommonInput call until a hint bar exists).
function F.checkDevice()
    if #deviceListeners == 0 then return nil end
    local d, fm = device()
    if d ~= deviceNow or fm ~= familyNow then
        deviceNow, familyNow = d, fm
        S.devices = S.devices + 1
        for _, fn in ipairs(deviceListeners) do
            local ok, err = pcall(fn, d, fm)
            if not ok then C.warnOnce("device listener", "a device change listener failed: %s", firstLine(err)) end
        end
    end
    return d, fm
end
-- v: nil | "gamepad" | "keyboard" | (core story 58) "gamepad:<family>" (screen.lua checks it).
function F._setDeviceOverride(v)
    local d, fm = v, nil
    if type(v) == "string" then
        local f = v:match("^gamepad:(.+)$")
        if f then d, fm = "gamepad", f end
    end
    deviceOverride, familyOverride = d, fm
    F.checkDevice()
    return device()
end
F._deviceOverride = function() return deviceOverride end
-- Core story 39: the input mode becomes m ("keys" | "mouse"): the last input sets it. A change re-applies the current
-- element's look of every open window of this state that shows one (chip on or off at once). Returns whether it changed.
local function reapply()
    for _, rec in pairs(C.windows) do
        local el = rec.open and rec.lookId and C.els[rec.lookId] or nil
        if el and not el.removed then setLook(el, true) end
    end
end
local function input(m)
    if mode == m then return false end
    mode = m
    reapply()
    helpAll() -- UI design system story 50: keys and mouse pick differently
    return true
end
F._mode = function() return mode end
F._input = input
-- The Accept key on a focused button or checkbox is left to its Button, which clicks itself (on the key's release):
-- that click is the key's, not a mouse click. { id, t }: the element and when (C.micros); any other input clears it.
local acceptKey = nil
local ACCEPT_US = 1500000
-- A click on id (F.used, or C.clickInput: the menu entry (nil), a window's BACK): the mouse, unless it is the click of
-- the Accept key just pressed on that element. Core story 42: and not while the gamepad is the current input or the
-- click is CommonUI's gamepad-simulated one (its Accept button as a click): the mode stays.
local function clickInput(id)
    pcall(F.checkDevice) -- core story 55: every click reads the device again
    local a = acceptKey
    acceptKey = nil
    if a and id ~= nil and a.id == id and C.micros and (C.micros() - a.t) < ACCEPT_US then return end
    if gamepadInput(true) then return end
    input("mouse")
end
C.onClickInput = clickInput

-- ---------------------------------------------------------------- core story 38: hold A / Enter to move a row
local hold = nil  -- { recId, id (the element the key went down on), rowId, listId, t (C.micros) }
local carry = nil -- { recId, rowId, listId, id (refocused after), pickup = { the list's children at the pickup } }
F._hold = function() return hold end
F._carry = function() return carry end
F._testHoldCarry = function(h, c) hold, carry = h, c end -- unit tests only (UI design system story 3)
local function now() return C.micros and C.micros() or 0 end

-- The row an element would carry (a grip row is its own) and its list: a movable row of a reorderable list in this
-- state's global top window; nil otherwise.
local function carryRowOf(el)
    if type(el) ~= "table" then return nil end
    local row = rowOf(el)
    if not row then return nil end
    local list = row.panel
    if not (list and list.kind == "list" and RO.movable(row) and RO.active(list)) then return nil end
    return row, list
end

-- The carry look on (the carry band, else the strong band, else the plain selection; a render translation to the
-- right) or off (no translation; the row's own background, the caller puts the band back with focusEl).
local function carryLook(rec, row, on)
    local w = row and widgetOf(row)
    if not w then return end
    if on then
        -- UI design system story 1: the theme's carry look: a flat theme's solid carrySolid; in the game look the carry
        -- instance (in the selection's tint), else the strong band while its theme draws one, else the plain selection.
        -- UI design system story 2: a game-look theme with no accent (nightmare) carries a row in the game's own
        -- selection look, the plain M_NN_CinematicSelection at selectionTint (no instance: in carryRowColors, the strong
        -- text colour, it is a white band the row's label can't be read on); from the cache in the key path, the tick
        -- puts it on after a miss
        local th = C.themeOf(row)
        if th.flat then
            if not (row.selBg == "carry" and row.carryBg == "solid") then
                local c = th.carrySolid
                local ok, err = pcall(function()
                    if row.matBg then C.count(); w:SetBackgroundSolid() end
                    C.count(); w:SetBackground(c.r, c.g, c.b, c.a)
                    C.count(); w:SetBackgroundPadding(row.style.pad)
                end)
                if ok then
                    X._applyRowPad(row, w)
                    row.matBg, row.selBg, row.carryBg = nil, "carry", "solid"
                else C.warnOnce("carry look", "row '%s': the carry look failed (is %s's pak current?): %s", row.id, C.NAME, firstLine(err)) end
            end
        else
            local mid, look = nil, nil
            if th.color.accent.a > 0 then
                local okC, m = pcall(A.carryRowMaterial, w, hookDepth > 0)
                if okC and m then mid, look = m, "carry" end
            end
            if not mid and th.focusRowTint.a > 0 then
                local okS, sm = pcall(A.focusRowMaterial, w, true)
                if okS and sm then mid, look = sm, "strong" end
            end
            if not mid then mid, look = A.get("mat:selection", hookDepth > 0), "plain" end
            if mid and not (row.selBg == "carry" and row.carryBg == look) then
                local t = (look == "plain" or look == "carry") and th.selectionTint or th.focusRowTint
                local ok, err = pcall(X._bgMaterial, th, w, mid, "selection", t, row.style.pad)
                if ok then
                    X._applyRowPad(row, w)
                    row.matBg, row.selBg, row.carryBg = true, "carry", look
                else C.warnOnce("carry look", "row '%s': the carry look failed (is %s's pak current?): %s", row.id, C.NAME, firstLine(err)) end
            end
        end
        local d = th.reorder.lift
        pcall(function() C.count(); w:SetRenderTranslation({ X = d, Y = 0 }) end)
        return
    end
    pcall(function() C.count(); w:SetRenderTranslation({ X = 0, Y = 0 }) end)
    row.carryBg = nil
    rowLook(row, false)
    if rec and rec.lookRowId == row.id then rec.lookRowId = nil end
end
F._carryLook = carryLook

-- After a drop or a cancel: focus back on the element the key went down on (else the nearest), when the window is
-- still this state's global top.
local function refocus(rec, c)
    if not (rec and rec.open and globalTop(rec)) then return end
    local lines = F.lines(C.windowHost(rec.id), backIdOf(rec))
    local el = C.els[c.id]
    if not (el and F.find(lines, el)) then el = F.recover(lines, rec.focusPos) end
    if el then focusEl(rec, el, lines, false) end
end

local function endCarry(rec, row)
    if not row or row.removed then return end
    carryLook(rec, row, false)
    if not gripRow(row) then focusableRow(row, widgetOf(row), false) end
end

-- Cancels a carry: the pickup order back (when the list still holds the same children), no callback.
local function cancelCarry(restore)
    local c = carry
    if not c then return end
    carry = nil
    local rec, list, row = C.windows[c.recId], C.els[c.listId], C.els[c.rowId]
    if restore and list and not list.removed and #list.children == #c.pickup then
        local same = true
        for _, ch in ipairs(c.pickup) do if ch.panel ~= list or ch.removed then same = false break end end
        if same then RO.apply(list, c.pickup) end
    end
    endCarry(rec, row)
    S.carryCancels = S.carryCancels + 1
    refocus(rec, c)
end
F._cancelCarry = cancelCarry

-- Drops a carry (the key's release): onReorder once when the order changed.
local function dropCarry()
    local c = carry
    if not c then return end
    carry = nil
    local rec, list, row = C.windows[c.recId], C.els[c.listId], C.els[c.rowId]
    endCarry(rec, row)
    S.drops = S.drops + 1
    local changed = list ~= nil and not list.removed and not RO.same(list.children, c.pickup)
    refocus(rec, c)
    rememberPointer() -- story 36: the rows moved under a still pointer
    if changed then RO.fire(list) end
end

-- One step of a carry (delta -1 up, +1 down): one rebuild, focus kept on the row, the row scrolled into view.
local function carryStep(delta)
    local list, row = C.els[carry.listId], C.els[carry.rowId]
    if not (list and row and not list.removed and not row.removed) then cancelCarry(false) return end
    local k = RO.step(list.children, row, delta)
    if not k then S.carryEdges = S.carryEdges + 1 return end
    local new = RO.moved(list.children, row, k)
    if not (new and RO.apply(list, new)) then return end
    S.carryMoves = S.carryMoves + 1
    local rw = widgetOf(row)
    if rw then pcall(C.call0, rw, "SetKeyboardFocus") end -- the rebuild took it out of the tree
    scrollIntoView(row)
end

-- A key while carrying: Back puts it back; Up / Down move it; anything else does nothing. Always handled.
local function carryNav(dir, act)
    if act == F.ACT.back then cancelCarry(true) return true end
    if act == F.ACT.accept then return true end -- the held key's repeats
    if dir == F.DIR.up or dir == F.DIR.previous then carryStep(-1)
    elseif dir == F.DIR.down or dir == F.DIR.next then carryStep(1) end
    return true
end

-- The pickup, from the loop once the key was held long enough: the element still holds keyboard focus (the key is
-- still down), its row is still movable. Keyboard focus goes to the row's own widget.
local function pickUp(h)
    local rec = C.windows[h.recId]
    if not (rec and rec.open and globalTop(rec)) or RO.dragging() then return false end
    local el, row = C.els[h.id], C.els[h.rowId]
    if not (el and row and not el.removed and not row.removed) then return false end
    local r2, list = carryRowOf(el)
    if r2 ~= row or list.id ~= h.listId then return false end
    if not hasFocus(targetOf(el)) then return false end
    local rw = widgetOf(row)
    if not rw then return false end
    focusableRow(row, rw, true)
    local okK = pcall(C.call0, rw, "SetKeyboardFocus")
    if not (okK and hasFocus(rw)) then
        if not gripRow(row) then focusableRow(row, rw, false) end
        C.warnOnce("carry focus", "row '%s': it could not take keyboard focus; it isn't picked up", row.id)
        return false
    end
    local pickup = {}
    for i, ch in ipairs(list.children) do pickup[i] = ch end
    carry = { recId = rec.id, rowId = row.id, listId = list.id, id = el.id, pickup = pickup }
    carryLook(rec, row, true)
    S.pickups = S.pickups + 1
    rememberPointer()
    return true
end

-- reorder.lua's loop (16 ms): a hold held long enough picks up; a carry keeps its row focused (focus nowhere: back on
-- it; on another element of the window: cancelled).
local function loopTick()
    if hold and now() - hold.t >= theme.reorder.holdMs * 1000 then
        local h = hold
        hold = nil
        hookDepth = hookDepth + 1
        C.inDispatch = C.inDispatch + 1 -- the pickup is part of the key path: cached assets only
        local ok, err = pcall(pickUp, h)
        C.inDispatch = C.inDispatch - 1
        hookDepth = hookDepth - 1
        if not ok then S.faults = S.faults + 1; C.warnOnce("carry pickup", "picking a row up failed: %s", firstLine(err)) end
    end
    local c = carry
    if not c then return end
    local rec, row = C.windows[c.recId], C.els[c.rowId]
    if not (rec and rec.open and globalTop(rec)) then cancelCarry(true) return end
    local rw = row and widgetOf(row)
    if not rw then cancelCarry(true) return end
    if hasFocus(rw) then return end
    local lines = F.lines(C.windowHost(rec.id), backIdOf(rec))
    for _, l in ipairs(lines) do
        for _, e in ipairs(l.els) do
            if e ~= row and hasFocus(targetOf(e)) then cancelCarry(true) return end -- focus moved on (not by a hover)
        end
    end
    S.carryRefocus = S.carryRefocus + 1
    pcall(C.call0, rw, "SetKeyboardFocus")
end

-- A change to a list (reorder.lua RO.interrupt): a hold or a carry in it ends (the carry's order back first).
local function interrupt(list)
    if hold and hold.listId == list.id then hold = nil end
    if carry and carry.listId == list.id then cancelCarry(true) end
end
-- A window covered or closed: its hold, carry and drag end.
windowGone = function(rec)
    if hold and hold.recId == rec.id then hold = nil end
    if carry and carry.recId == rec.id then cancelCarry(true) end
    local d = RO._drag()
    if d then
        local list = C.els[d.listId]
        local lrec = list and RO.windowOf(list)
        if not lrec or lrec.id == rec.id then RO.cancel(true) end
    end
end
F.windowClosed = function(rec) windowGone(rec) end

-- Mouse drag (reorder.lua): focus and the band on a row's element in the current column (no scroll at the drag's
-- start, scrolled into view at its drop); the drag is the mouse's input.
local function focusRow(row, scroll, start)
    local list = row.panel
    local rec = RO.windowOf(list)
    if not rec then return end
    if start then input("mouse") end
    local lines = F.lines(C.windowHost(rec.id), backIdOf(rec))
    local li = nil
    for i, l in ipairs(lines) do if l.owner == row.id then li = i break end end
    if not li then return end
    local els = lines[li].els
    local to = els[math.min((rec.focusPos and rec.focusPos.ci) or 1, #els)]
    rec.openFresh = false
    focusEl(rec, to, lines, false, not scroll)
end

-- Focus on open (fresh: its first focusable), and back on a window after the one above it closed (its remembered
-- element, else its first focusable); else the window widget. With the UI input mode. Story 39: the input mode stays
-- (a window opened by a mouse click shows no chip; by keys, the chip on its first control).
function F.focusWindow(rec, fresh)
    rememberPointer() -- story 36: a window opening under a still pointer doesn't take the band
    local lines = F.lines(C.windowHost(rec.id), backIdOf(rec))
    if fresh then
        rec.focusId, rec.focusPos, rec.lookId, rec.lookRowId = nil, nil, nil, nil
        forgetRows(C.windowHost(rec.id)) -- UI-18: the first focus in a fresh window is a move into a row
    end
    -- A dependent opens a window, then builds it: until the next UI tick (or the first key or click) focus follows the
    -- window's first element as elements arrive (F.changed).
    rec.openFresh = fresh == true
    if fresh then rec.preferTicks = nil end
    local el = rec.focusId and C.els[rec.focusId] or nil
    -- UI design system story 9: core's own popups name the element a fresh open focuses (rec.preferFocus: a drop-down
    -- list's current option, a confirm's CANCEL or RESET TAB), with the input mode on it, so Slate's focus is there too
    if fresh and rec.preferFocus then el = C.els[rec.preferFocus] end
    if not (el and F.find(lines, el)) then el = lines[1] and lines[1].els[1] or nil end
    if el and focusEl(rec, el, lines, true) then return el end
    focusWindowWidget(rec, true)
    return nil
end

-- A window's model changed (an element created, removed, shown, hidden, disabled): a focused element that is no longer
-- focusable hands focus on (only while the window holds focus).
function F.changed(rec)
    if rec.openFresh then
        if not globalTop(rec) then return end
        local lines = F.lines(C.windowHost(rec.id), backIdOf(rec))
        local first = lines[1] and lines[1].els[1] or nil
        local prefer = rec.preferFocus and C.els[rec.preferFocus] -- UI design system story 9 (F.focusWindow)
        if prefer and F.find(lines, prefer) then first = prefer end
        if first and first.id ~= rec.focusId then focusEl(rec, first, lines, true) end
        if first then return end
    end
    if not rec.focusId then return end
    local el = C.els[rec.focusId]
    if el and F.focusable(el) then return end
    local lines = F.lines(C.windowHost(rec.id), backIdOf(rec))
    if el and F.find(lines, el) then return end
    if not globalTop(rec) then return end
    local to = F.recover(lines, rec.focusPos)
    if to then
        S.recovered = S.recovered + 1
        focusEl(rec, to, lines, false)
    else
        rec.focusId = nil
        focusWindowWidget(rec, false)
    end
end

-- UI design system story 33: in mouse mode a button or checkbox's hover look goes when the pointer leaves it for a place
-- with no control (the unhover hook below, and F.tick as a backstop); the model focus stays (rec.focusId). rec.lookDropped
-- remembers it so the tick doesn't put the look back until the pointer returns.
local DROPPABLE = { button = true, checkbox = true }
local function isHoveredEl(el)
    local t = targetOf(el)
    if not t then return false end
    local ok, yes = pcall(C.call0, t, "IsHovered")
    return ok and yes == true
end
local function dropHoverLook(rec, el)
    setLook(el, false)
    rec.lookDropped = el.id
    helpUpdate(rec) -- UI design system story 50: no control under the pointer any more
    S.unhoverDrops = S.unhoverDrops + 1
end
-- The pointer is back on the focused control: its look shows again.
local function reshowLook(rec, el)
    rec.lookDropped = nil
    setLook(el, true)
    rec.lookId = el.id
end
-- Whether any control of any line is under the pointer.
function F._hoveredAny(lines)
    for _, l in ipairs(lines) do
        if F._hoveredIn(l.els) then return true end
    end
    return false
end

-- The UI tick (500 ms), top window only: keyboard focus left the window (another widget took it): back to the
-- remembered element; the focus look is put back on (a re-style removes it).
F.PREFER_TICKS = 4 -- UI design system story 9: UI ticks a popup's open waits for its preferred element to attach
function F.tick(rec, w)
    -- UI design system story 9: openFresh and preferFocus are for the open's first moments (F.focusWindow, F.changed).
    -- A popup's preferred element (a drop-down list's current option, a confirm's CANCEL or RESET TAB) that exists but
    -- isn't a focus line yet (its widget still pending attach) keeps both, for at most F.PREFER_TICKS ticks, so
    -- F.changed moves focus onto it when it attaches; cleared once focus is on it, it's gone, or the bound runs out.
    local prefer = rec.openFresh and rec.preferFocus and C.els[rec.preferFocus] or nil
    local waiting = false
    if prefer and not prefer.removed and rec.focusId ~= prefer.id then
        rec.preferTicks = (rec.preferTicks or 0) + 1
        waiting = rec.preferTicks <= F.PREFER_TICKS and not F.find(F.lines(C.windowHost(rec.id), backIdOf(rec)), prefer)
    end
    if not waiting then rec.openFresh, rec.preferFocus, rec.preferTicks = false, nil, nil end
    pcall(F.checkDevice) -- core story 55: the UI tick reads the device again
    -- Design language story 33: the rows of a list with rowHeight are measured again (their content arrives after the
    -- row is made, and a text can change): a row whose content height changed gets its padding again
    do
        local host = C.windowHost(rec.id)
        for _, list in ipairs(C.order) do
            if list.kind == "list" and list.rowHeight and list.visible and not list.removed and list.place.host == host then
                for _, ch in ipairs(list.children) do
                    local cw = ch.kind == "row" and not ch.removed and widgetOf(ch) or nil
                    if cw and X._fitRow(ch, cw) then pcall(X._applyRowPad, ch, cw) S.rowFits = (S.rowFits or 0) + 1 end
                end
            end
        end
    end
    -- story 33: the light goes when the pointer has left its row
    if rec.hoverRowId and not hold and not carry and not RO.dragging() then
        local hr = C.els[rec.hoverRowId]
        local hw = hr and not hr.removed and widgetOf(hr) or nil
        local okH, yes = false, false
        if hw then okH, yes = pcall(C.call0, hw, "IsHovered") end
        if not hw or (okH and yes ~= true) then hoverOff(rec) end
    end
    if carry and carry.recId == rec.id then
        -- core story 38: a carried row keeps its look; the tick upgrades a strong band to the carry band
        local row = C.els[carry.rowId]
        if row and row.carryBg ~= "carry" then carryLook(rec, row, true) end
        return
    end
    F.changed(rec)
    helpUpdate(rec) -- UI design system story 50: the backstop (a pointer that left a row sends no event)
    local okD, inside = pcall(C.call0, w, "HasFocusedDescendants")
    local okK, self = pcall(C.call0, w, "HasKeyboardFocus")
    if not ((okD and inside == true) or (okK and self == true)) then
        S.refocus = S.refocus + 1
        F.focusWindow(rec)
        return
    end
    local el = rec.focusId and C.els[rec.focusId]
    if el and not el.removed then
        if rec.lookId and rec.lookId ~= el.id then
            local old = C.els[rec.lookId]
            if old and not old.removed then setLook(old, false) end
        end
        -- story 33: a dropped hover look stays off while the pointer is away (mouse mode, same element), back when it returns
        local dropped = rec.lookDropped
        if dropped and not (mode == "mouse" and dropped == el.id) then rec.lookDropped, dropped = nil, nil end
        if dropped and isHoveredEl(el) then rec.lookDropped, dropped = nil, nil end
        if not dropped then setLook(el, true); rec.lookId = el.id end
        setRow(rec, el) -- story 28: the row's highlight back after a re-style
        -- story 33 backstop: the light was hidden by keys and the pointer moved without entering another row
        if rec.hoverHidden and not hold and not carry and not RO.dragging() and not samePointer() and not gamepadInput() then
            local lines = F.lines(C.windowHost(rec.id), backIdOf(rec))
            for _, l in ipairs(lines) do
                local hr = l.owner and C.els[l.owner]
                local hit = hr and sideListOf(hr) and F._hoveredIn(l.els) or nil
                if hit then
                    input("mouse")
                    rec.hoverHidden = nil
                    hoverOn(rec, hr)
                    rememberPointer()
                    break
                end
            end
        end
        -- UI design system story 3 (CAP-3): in mouse mode a pointer resting on another control of the focused line (a
        -- row's OnMouseEnter fires once, for the row): focus follows the control under it on this tick
        if mode == "mouse" and not hold and not carry and not RO.dragging() then
            local lines = F.lines(C.windowHost(rec.id), backIdOf(rec))
            local li = F.find(lines, el)
            local to = li and F._hoveredIn(lines[li].els) or nil
            if to and sideListOf(rowOf(to)) and rowOf(to) ~= rowOf(el) then to = nil end -- story 33: a side list's hover never focuses
            if to and to ~= el then focusEl(rec, to, lines, false, true) S.hoverFollows = (S.hoverFollows or 0) + 1
            elseif not to and not rec.lookDropped and DROPPABLE[el.kind] and not F._hoveredAny(lines) then
                dropHoverLook(rec, el) -- story 33 backstop: no control of the window is under the pointer
            end
        end
    elseif rec.lookRowId then setRow(rec, nil) end
end

-- Story 23: the window of a mouse-only checkbox takes its keyboard focus back to the model's focused element.
function F._reclaim(el)
    local host = C.hostOf(el)
    if type(host) ~= "string" or C.hostKind(host) ~= "screen" then return end
    local rec = C.windows[host:sub(8)]
    if not (rec and rec.open) then return end
    local lines = F.lines(host, backIdOf(rec))
    local cur = rec.focusId and C.els[rec.focusId]
    if cur and not cur.removed and F.find(lines, cur) then focusEl(rec, cur, lines, false, true)
    else F.focusWindow(rec) end
end

-- A mouse click (or drag, or commit) on an element of a window: the model's focus moves there.
local used
function F.used(el, noClick)
    hookDepth = hookDepth + 1 -- always inside a click, drag end, commit or arrow hook
    local ok, err = pcall(used, el, noClick)
    hookDepth = hookDepth - 1
    if not ok then error(err, 0) end
end
local navDepth = 0 -- > 0 while a key is handled (a step it causes reaches F.used: still the key's)
used = function(el, noClick)
    hold = nil -- core story 38: a click ends a hold (a tap's own click included) and cancels a carry
    if carry then cancelCarry(true) end
    -- Story 39: a click is the mouse's (on any host: the menu's elements too), unless it is a key's (the Accept key's
    -- click, a step inside the key's own handling).
    if navDepth == 0 and not noClick then clickInput(el and el.id) end
    if not F.focusable(el) then
        -- UI design system story 23: a mouse-only checkbox (focusable = false) still takes Slate's keyboard focus with the
        -- click, and a focus holder the model doesn't know reads as typing (the hover would stop moving the band): the
        -- model's own element gets the focus back (the window's first, when it had none).
        if el and el.kind == "checkbox" and el.focusable == false and not el.removed then F._reclaim(el) end
        return
    end
    local host = C.hostOf(el)
    if type(host) ~= "string" or C.hostKind(host) ~= "screen" then return end
    local rec = C.windows[host:sub(8)]
    if not (rec and rec.open) then return end
    rec.openFresh = false
    rememberPointer() -- story 36: a click (and the scroll it can cause) under a still pointer keeps the band
    if rec.focusId == el.id and hasFocus(targetOf(el)) then return end
    -- Keyboard focus moves too: a choice's arrows and a slider's bar aren't focusable, so a click on them leaves Slate's
    -- focus where it was, and the next key would start from there.
    focusEl(rec, el, F.lines(host, backIdOf(rec)), false)
end

-- ---------------------------------------------------------------- one navigation event

local function validDir(d) return math.type(d) == "integer" and d >= 0 and d <= 5 end
local function validAct(a) return math.type(a) == "integer" and (a == 0 or a == 1) end
-- UI-18: the window's NavKey (WBP_<Core>Screen) -> the action's name in screen.open's actions.
F.KEYS = { "x", "y", "lb", "rb" }
local function validKey(k) return math.type(k) == "integer" and k >= 1 and k <= 4 end
-- UI design system story 9: NavKey 5 (R, the right stick pressed): the first visible filter line of the window (directly
-- on it or in a panel there, creation order) that shows CLEAR, or nil. X._filterClears(el) is filterline.lua's.
F.CLEAR_KEY = 5
-- UI design system story 38: the keyboard-only NavKeys.
F.KEY_ROW_RESET, F.KEY_TAB_RESET, F.KEY_SEARCH, F.KEY_DETAILS, F.KEY_FULLTEXT = 6, 7, 8, 9, 10
F.KB_ACTIONS = { [6] = "resetRow", [7] = "resetTab", [8] = "search", [9] = "details", [10] = "fulltext" }
local function validKb(k) return math.type(k) == "integer" and k >= 6 and k <= 10 end
function F._clearLine(host)
    local function shows(el) return el.kind == "filterline" and el.visible and not el.removed and X._filterClears and X._filterClears(el) end
    for _, el in ipairs(C.order) do
        if not el.removed and not el.panel and el.place.host == host then
            if shows(el) then return el end
            if el.kind == "panel" and el.visible then
                for _, ch in ipairs(el.children) do if shows(ch) then return ch end end
            end
        end
    end
    return nil
end

-- UI-18: the side panel of a list on host (list.create's side): a live, visible panel on the same window, inside nothing.
local function sideOf(list, host)
    local p = list.sideId and C.els[list.sideId] or nil
    if not (p and not p.removed and p.kind == "panel" and not p.panel and p.place.host == host and p.visible) then return nil end
    return p
end
-- Whether el sits inside panel p (directly, or in a row of it).
local function insidePanel(el, p)
    local up, n = el.panel, 0
    while up and n < 3 do
        if up == p then return true end
        up, n = up.panel, n + 1
    end
    return false
end
-- Right on the last focusable of a list row: the side panel's first visible focusable line. Left on the first element
-- of a side-panel line: back to the list row that last held focus (else the list's first row). nil: no such move.
local function sideMove(lines, host, el, li, ci, dir)
    if dir == F.DIR.right then
        if ci ~= #lines[li].els then return nil end
        local _, list = listRowOf(el)
        local side = list and sideOf(list, host)
        if not side then return nil end
        local entry = list.entryId and C.els[list.entryId] or nil -- story 33: the list's entry control
        if entry and not entry.removed and insidePanel(entry, side) and F.find(lines, entry) then return entry end
        for _, l in ipairs(lines) do
            if insidePanel(l.els[1], side) then return l.els[1] end
        end
        return nil
    end
    if ci ~= 1 then return nil end
    return F._rowBack(lines, host, el, false)
end
-- Story 33: the list row that last held focus (else the first) for an element on a list's side panel; withEntry: only
-- for a list that names an entry control (B / Escape). nil: el is not on such a side panel.
function F._rowBack(lines, host, el, withEntry)
    for _, list in ipairs(C.order) do
        if list.kind == "list" and not list.removed and list.visible and not list.panel and list.place.host == host
            and (not withEntry or list.entryId) then
            local side = sideOf(list, host)
            if side and insidePanel(el, side) then
                local first = nil
                for _, l in ipairs(lines) do
                    local row = l.owner and C.els[l.owner]
                    if row and row.kind == "row" and row.panel == list then
                        if row.id == list.focusRowId then return l.els[1] end
                        first = first or l.els[1]
                    end
                end
                return first
            end
        end
    end
    return nil
end
F._sideMove = sideMove

-- nav(rec, dir, act) -> handled. rec is this mod's open window that received the key.
function F.nav(rec, dir, act, key)
    dir = math.tointeger(tonumber(dir) or -1)
    act = math.tointeger(tonumber(act) or -1)
    key = math.tointeger(tonumber(key) or 0) or 0
    local dOk, aOk = validDir(dir), validAct(act)
    -- UI-18: a window action key (X, Y, LB, RB and their keyboard twins) with an action on this window
    local actFn = validKey(key) and type(rec.actions) == "table" and rec.actions[F.KEYS[key]] or nil
    if type(actFn) ~= "function" then actFn = nil end
    -- Core story 55: LB / RB (Q / E) go to the window's keyed tab bar before any action.
    local tabBar = (key == 3 or key == 4) and TABS.keyed(C.windowHost(rec.id)) or nil
    if tabBar then actFn = nil end
    -- Core story 59: X to the window's reset bar (no actions.x can coexist); Y may reset the focused row (below).
    local resetBar = key == 1 and TABS.resetBar(C.windowHost(rec.id)) or nil
    if resetBar then actFn = nil end
    local markY = key == 2 and F._hostHasMarker(C.windowHost(rec.id))
    local clearLine = key == F.CLEAR_KEY and F._clearLine(C.windowHost(rec.id)) or nil -- UI design system story 9
    -- UI design system story 38: the keyboard map (Delete, Shift+Delete, Ctrl+F, F2, F1)
    local kbRow = key == F.KEY_ROW_RESET and F._hostHasMarker(C.windowHost(rec.id)) or false
    local kbTab = key == F.KEY_TAB_RESET and TABS.resetBar(C.windowHost(rec.id)) or nil
    local kbFn = F.KB_ACTIONS[key] and type(rec.actions) == "table" and rec.actions[F.KB_ACTIONS[key]] or nil
    if type(kbFn) ~= "function" then kbFn = nil end
    local kbAny = kbRow or kbTab ~= nil or kbFn ~= nil
    if not dOk and not aOk and not actFn and not tabBar and not resetBar and not markY and not clearLine and not kbAny then
        if validKb(key) then C.log.debug("window '%s': key %d has nothing to do here", rec.id, key) end
        S.ignored = S.ignored + 1
        return false
    end
    S.navs = S.navs + 1
    if cb.isTop and not cb.isTop(rec) then
        -- A window below the top one holds focus (a stale focus): give it back to the top one.
        local top = cb.top and cb.top()
        if top and globalTop(top) then F.focusWindow(top) end
        return true
    end
    rec.openFresh = false
    -- Core story 38: a carry takes every key; a mouse drag: Back cancels it, other keys do nothing.
    if carry then
        if carry.recId == rec.id then return carryNav(dir, aOk and act or nil) end
        cancelCarry(true)
    end
    if RO.dragging() then
        if aOk and act == F.ACT.back then RO.cancel(true) end
        return true
    end
    if not (aOk and act == F.ACT.accept) then hold = nil end
    local host = C.windowHost(rec.id)
    local lines = F.lines(host, backIdOf(rec))
    local el = focusedIn(rec, lines)
    if tabBar and not dOk and not aOk then
        -- Core story 55: from any focus (none included), except while a core text box types (the key is the box's).
        if typingIn(lines) then S.tabTyping = S.tabTyping + 1 return false end
        S.tabKeys = S.tabKeys + 1
        local sel = TABS.stepKeys(tabBar, key == 3 and -1 or 1)
        local cur = type(el) == "table" and el or nil
        if cur and cur.kind == "tab" and cur.bar == tabBar and cur.tabId ~= sel and rec.open then
            local to = TABS.itemOf(tabBar, sel)
            if to and F.find(lines, to) then focusEl(rec, to, lines, false) end -- focus follows the selection
        end
        return true
    end
    -- UI design system story 38: the keyboard's keys, each left to the box while a text box types
    if kbAny and not dOk and not aOk then
        if typingIn(lines) or sliderTyping(lines) then S.kbTyping = (S.kbTyping or 0) + 1 return false end
        if kbRow then
            local row = type(el) == "table" and rowOf(el) or nil
            if row and RW._resettable(row) then
                S.markKeys = S.markKeys + 1
                S.kbKeys = (S.kbKeys or 0) + 1
                RW._fire(row, "keys")
                return true
            end
        elseif kbTab then
            S.resetKeys = S.resetKeys + 1
            S.kbKeys = (S.kbKeys or 0) + 1
            local ok, err = C.callDependent(TABS._resetOpen, kbTab)
            if not ok then
                S.resetFaults = S.resetFaults + 1
                C.warnOnce("tab reset key", "tab bar '%s': opening the reset confirm failed: %s", kbTab.id, firstLine(err))
            end
            return true
        end
        if kbFn then
            S.kbKeys = (S.kbKeys or 0) + 1
            local ok, err = C.callDependent(kbFn, rec.handle)
            if not ok then
                S.actionThrows = S.actionThrows + 1
                C.warnOnce("window action " .. rec.id .. " " .. F.KB_ACTIONS[key], "window '%s' action %s: %s", rec.id, F.KB_ACTIONS[key], firstLine(err))
            end
            return true
        end
        C.log.debug("window '%s': key %d: nothing to reset here", rec.id, key)
        S.ignored = S.ignored + 1
        return false
    end
    -- Core story 59: Y on a focused row whose dot shows resets it ("keys"); X opens the reset bar's confirm.
    if markY and not dOk and not aOk and type(el) == "table" and not typingIn(lines) then
        local row = rowOf(el)
        if row and RW._resettable(row) then
            S.markKeys = S.markKeys + 1
            RW._fire(row, "keys")
            return true
        end
    end
    if markY and not actFn and not dOk and not aOk then S.ignored = S.ignored + 1 return false end -- Y as before: nothing
    if clearLine and not dOk and not aOk then
        -- UI design system story 9: R / the right stick pressed runs CLEAR (left to the box while a text box types)
        if typingIn(lines) then return false end
        S.clearKeys = (S.clearKeys or 0) + 1
        local okC, errC = pcall(X._filterClear, clearLine, "keys")
        if not okC then C.warnOnce("filter clear key", "filter line '%s': CLEAR by key failed: %s", clearLine.id, firstLine(errC)) end
        return true
    end
    if resetBar and not dOk and not aOk then
        if typingIn(lines) then return false end -- the x is the box's
        S.resetKeys = S.resetKeys + 1
        -- the confirm opens under the dependent-callback rules (cached classes and assets only inside this hook)
        local ok, err = C.callDependent(TABS._resetOpen, resetBar)
        if not ok then
            S.resetFaults = S.resetFaults + 1
            C.warnOnce("tab reset key", "tab bar '%s': opening the reset confirm failed: %s", resetBar.id, firstLine(err))
        end
        return true
    end
    if actFn and not dOk and not aOk then
        -- UI-18: left to the widget while a text box types (or anything else in the window holds keyboard focus)
        if el == nil or typingIn(lines) then return false end
        S.actions = S.actions + 1
        local ok, err = C.callDependent(actFn, rec.handle)
        if not ok then
            S.actionThrows = S.actionThrows + 1
            C.warnOnce("window action " .. rec.id .. " " .. F.KEYS[key], "window '%s' action %s: %s", rec.id, F.KEYS[key], firstLine(err))
        end
        return true
    end
    if el == nil then
        -- Focus is on something else in the window (the slider's number box, a text box's box): the key is its own.
        -- Mod Manager v2 story 4: Escape (B) while typing in a text box leaves the box for its field and keeps the text
        -- (the focus loss commits it); the next Escape closes the window. Every other key is the box's (Enter commits).
        if aOk and act == F.ACT.back then
            local tb = typingIn(lines)
            if tb then
                S.leaves = S.leaves + 1
                focusEl(rec, tb, lines, false)
                return true
            end
        end
        return false
    end
    if aOk and act == F.ACT.back and type(el) == "table" then
        -- Design language story 33: B / Escape on a list's side panel (which names an entry) returns to the same row
        local to = F._rowBack(lines, host, el, true)
        if to and to ~= el then
            S.sides = S.sides + 1
            focusEl(rec, to, lines, false)
            return true
        end
    end
    if aOk and act == F.ACT.back then
        if rec.close then
            S.closes = S.closes + 1
            cb.close(rec.id, "close")
        end
        return true
    end
    if el == "window" then
        -- The window itself holds focus: nothing focusable (keys do nothing), or focus came back to it.
        if #lines > 0 and dOk then focusEl(rec, lines[1].els[1], lines, false) end
        return true
    end
    if aOk then
        -- Core story 38: on a movable row's element (or a grip row) the key may be held to pick the row up (the loop
        -- decides); its repeats keep the hold.
        local row, list = carryRowOf(el)
        if row and S.upOk then
            if not (hold and hold.id == el.id) then
                hold = { recId = rec.id, id = el.id, rowId = row.id, listId = list.id, t = now() }
                S.holds = S.holds + 1
                RO.want()
            end
        else
            hold = nil
        end
        -- Design language story 33: Accept on a row of a list with an entry control moves focus there (a list whose rows
        -- are carried keeps Accept for the hold); a list without an entry leaves Accept as it was.
        if act == F.ACT.accept and not (hold and hold.id == el.id) then
            local _, elist = listRowOf(el)
            local eside = elist and sideOf(elist, host) or nil
            local entry = eside and elist.entryId and C.els[elist.entryId] or nil
            if entry and not entry.removed and insidePanel(entry, eside) and F.find(lines, entry) then
                S.sides = S.sides + 1
                S.entries = (S.entries or 0) + 1
                acceptKey = nil
                focusEl(rec, entry, lines, false)
                return true
            end
        end
        -- Core story 55: Accept on a tab selects it (onSelect "keys"), never left to its Button.
        if el.kind == "tab" then
            S.tabAccepts = S.tabAccepts + 1
            TABS.chooseItem(el, "keys")
            return true
        end
        -- Mod Manager v2 story 4: Accept on a text box's field gives its EditableText keyboard focus (typing).
        if el.kind == "textbox" then
            local w = widgetOf(el)
            if w and TB._typeInto(el, w) then S.types = S.types + 1 end
            return true
        end
        -- Accept: a Button clicks itself (its own Accept); on a choice or a slider nothing changes. UI design system story 9:
        -- a drop-down's and an option's Button too (the click opens the list, chooses the option).
        if el.kind == "button" or el.kind == "checkbox" or el.kind == "dropdown" or el.kind == "ddoption" then
            acceptKey = { id = el.id, t = C.micros and C.micros() or 0 } -- story 39: its click is this key's
            return false
        end
        return true
    end
    if dir == F.DIR.left or dir == F.DIR.right then
        local delta = dir == F.DIR.left and -1 or 1
        -- UI design system story 15: a choice drawn as a drop-down (kind dropdown, fromChoice) steps like a choice
        local ddChoice = el.kind == "dropdown" and (el.fromChoice == true or el.gamePicker == true) -- story 46: or a game picker's (a window's only; Create World, a game screen, has no core key path)
        if el.kind == "choice" or el.kind == "slider" or ddChoice then
            local w = widgetOf(el)
            if w then
                S.steps = S.steps + 1
                if el.kind == "choice" or ddChoice then CH._stepEl(el, w, delta) else SL._nudge(el, w, delta) end
            end
            return true
        end
    end
    local li, ci = F.find(lines, el)
    if not li then return true end
    if dir == F.DIR.left or dir == F.DIR.right then
        local to = sideMove(lines, host, el, li, ci, dir) -- UI-18: a list row and its side panel
        if to and to ~= el then
            S.sides = S.sides + 1
            focusEl(rec, to, lines, false)
            return true
        end
    end
    local nli, nci = F.move(lines, li, ci, dir)
    local to = lines[nli].els[nci]
    if to ~= el or not hasFocus(targetOf(el)) then focusEl(rec, to, lines, false) end
    return true
end

-- UI design system story 39 (core 0.56.0, feature ui.row.resetFocused): core.ui.row.resetFocused(where) -> boolean. where is
-- a window handle (the row that last held focus in it) or a game screen's name (the marker row that last held keyboard focus
-- there, which the key loop remembers). The row's onReset(handle, "keys") runs when its dot shows; false and nothing else
-- otherwise. A click on a hint bar's RESET ROW calls it (the click moves focus to the hint, the row is remembered).
---Runs the focused row's `onReset(handle, "keys")` when its custom-value dot shows (a hint bar's RESET ROW).
---@param where table|string a window handle, or a game screen's name
---@param ... any no further arguments (extra ones raise)
---@return boolean reset whether an `onReset` ran
---@since 0.56.0
function RW.resetFocused(where, ...)
    C.enter("row.resetFocused")
    local p = C.UI .. ".row.resetFocused"
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a window handle or a game screen name), got %d", p, 1 + select("#", ...)) end
    local rec = type(where) == "table" and C.windowOf[where] or nil
    if rec then
        if not rec.open then return false end
        local fe = rec.focusId and C.els[rec.focusId] or nil
        local row = fe and not fe.removed and rowOf(fe) or nil
        if row and RW._resettable(row) then
            S.markKeys = S.markKeys + 1
            RW._fire(row, "keys")
            return true
        end
        return false
    end
    if type(where) == "string" and C.gameScreen(where) then return TABS._resetLastRow(where) == true end
    C.fail("%s: expected a window handle or a game screen name (%s), got %s", p, C.GAME_SCREEN_NAMES, C.describe(where))
end

-- The post-hook on <Core>_OnNav. Silent for another mod's window, a stale widget, a closed window and bad values.
local function navBody(ctx)
    if C.offGameThread() then S.ignored = S.ignored + 1 return end
    local w = ctx:get()
    if not C.valid(w) then S.ignored = S.ignored + 1 return end
    local okT, tag = pcall(function() return w.CoreTag:ToString() end)
    if not (okT and type(tag) == "string") then S.ignored = S.ignored + 1 return end
    local mine = C.LOWER .. ":" .. C.modTag .. ":#screen:"
    if tag:sub(1, #mine) ~= mine then S.ignored = S.ignored + 1 return end -- another mod's window
    local rec = C.windows[tag:sub(#mine + 1)]
    if not (rec and rec.open) then S.ignored = S.ignored + 1 return end
    local live = cb.windowWidget and cb.windowWidget(rec)
    if not live or live:GetAddress() ~= w:GetAddress() then S.ignored = S.ignored + 1 return end -- not its live widget
    local okV, dir, act = pcall(function() return w.NavDir, w.NavAction end)
    if not okV then S.ignored = S.ignored + 1 return end
    -- UI-18: the action key (0 on a pak older than 0.28.0, which has no NavKey)
    local okK, key = pcall(function() return w.NavKey end)
    key = okK and math.tointeger(tonumber(key) or 0) or 0
    -- Story 39: a navigation key is an input of the keys (handled or left to the focused widget); an element the key
    -- moves to gets its look in keys mode at once, and the current look is re-applied after (a key that moves nothing,
    -- at the end of a line, brings the chip back too).
    local changed = false
    -- An action key counts as a keys input only when this window has that action and no text box types (a letter
    -- typed into a box is the box's, and a window without actions ignores the key).
    local actKey = validKey(key) and type(rec.actions) == "table" and type(rec.actions[F.KEYS[key]]) == "function"
    if not actKey and (key == 3 or key == 4) and TABS.keyed(C.windowHost(rec.id)) then actKey = true end -- core story 55
    if not actKey and key == 1 and TABS.resetBar(C.windowHost(rec.id)) then actKey = true end -- core story 59
    if not actKey and key == F.CLEAR_KEY and F._clearLine(C.windowHost(rec.id)) then actKey = true end -- UI design system story 9
    if not actKey and key == 2 then
        local fe = rec.focusId and C.els[rec.focusId] or nil
        local row = fe and rowOf(fe)
        if row and RW._resettable(row) then actKey = true end
    end
    -- UI design system story 38: the keyboard map's keys count as keys input only when they have something to do
    if not actKey and validKb(key) then
        local host = C.windowHost(rec.id)
        actKey = type(rec.actions) == "table" and type(rec.actions[F.KB_ACTIONS[key]]) == "function"
        if not actKey and key == F.KEY_ROW_RESET then
            local fe = rec.focusId and C.els[rec.focusId] or nil
            local row = fe and rowOf(fe)
            actKey = row ~= nil and RW._resettable(row)
        elseif not actKey and key == F.KEY_TAB_RESET then actKey = TABS.resetBar(host) ~= nil end
    end
    if actKey then
        local okT, tb = pcall(typingIn, F.lines(C.windowHost(rec.id), backIdOf(rec)))
        if okT and tb then actKey = false end
    end
    if validDir(math.tointeger(tonumber(dir) or -1)) or validAct(math.tointeger(tonumber(act) or -1)) or actKey then
        acceptKey = nil
        changed = mode ~= "keys"
        mode = "keys"
        hoverHide(rec) -- story 33: the light stays off until the mouse moves
        -- Core story 42: every valid key records the pointer (handled or left to the focused widget): content moving
        -- under a still pointer after it (an Accept's click, a list rebuilt) is not a hover.
        rememberPointer()
    end
    pcall(F.checkDevice) -- core story 55: every navigation key reads the device again
    navDepth = navDepth + 1
    local okN, handled = pcall(F.nav, rec, dir, act, key)
    navDepth = navDepth - 1
    if changed then reapply() end
    if not okN then error(handled, 0) end
    if handled then
        S.handled = S.handled + 1
        rememberPointer() -- story 36: the keys own the band until the pointer really moves
        local okH, errH = pcall(function() w.NavHandled = true end)
        if not okH then C.warnOnce("nav handled", "window keys: setting NavHandled failed: %s", firstLine(errH)) end
    end
end
local function onNav(ctx)
    hookDepth = hookDepth + 1
    local ok, err = pcall(navBody, ctx)
    hookDepth = hookDepth - 1
    if not ok then
        S.faults = S.faults + 1
        C.warnOnce("nav dispatch", "window key handling failed: %s (further failures not logged)", firstLine(err))
    end
end
F._onNav, F._navBody = onNav, navBody

-- UI design system story 3: the element of els whose widget the pointer is over (UWidget:IsHovered on its target: a
-- button's Btn, a control's own widget), or nil. Valid during the call.
function F._hoveredIn(els)
    for _, e in ipairs(els) do
        local t = targetOf(e)
        if t then
            local ok, yes = pcall(C.call0, t, "IsHovered")
            if ok and yes == true then return e end
        end
    end
    return nil
end

-- Core story 36: the post-hook on WBP_<Core>Row's <Core>_OnHover (its OnMouseEnter). Silent (counted) for another mod's
-- row, a stale widget, a row of a non-screen host, a closed or covered window, a row without a focusable line, an enter
-- under a still pointer and the row already holding focus; nothing changes while focus is on a text box of the window
-- or outside it.
local function hoverBody(ctx)
    local function ignore() S.hoverIgnored = S.hoverIgnored + 1 end
    if C.offGameThread() then return ignore() end
    if hold or carry or RO.dragging() then return ignore() end -- core story 38
    local w = ctx:get()
    if not C.valid(w) then return ignore() end
    local okT, tag = pcall(function() return w.CoreTag:ToString() end)
    if not (okT and type(tag) == "string") then return ignore() end
    local mine = C.LOWER .. ":" .. C.modTag .. ":"
    if tag:sub(1, #mine) ~= mine then return ignore() end -- another mod's row
    local row = C.els[tag:sub(#mine + 1)]
    if not (row and not row.removed and row.kind == "row") then return ignore() end
    local live = widgetOf(row)
    if not live or live:GetAddress() ~= w:GetAddress() then return ignore() end -- not its live widget
    local host = C.hostOf(row)
    if type(host) ~= "string" or C.hostKind(host) ~= "screen" then return ignore() end
    local rec = C.windows[host:sub(8)]
    if not (rec and rec.open) or not globalTop(rec) then return ignore() end
    if samePointer() then return ignore() end -- content moved under a still pointer
    -- Core story 42: a pointer moved by CommonUI's analog cursor under gamepad input is not the mouse's: focus and mode
    -- stay; the position is recorded so the cursor's next still enter is content moving. The input type only: the
    -- simulated-click flag is for clicks (a stale one must not block a real mouse hover).
    if gamepadInput() then
        rememberPointer()
        return ignore()
    end
    local lines = F.lines(host, backIdOf(rec))
    local li = nil
    for i, l in ipairs(lines) do if l.owner == row.id then li = i break end end
    if not li then return ignore() end -- no focusable in the row
    local cur = focusedIn(rec, lines)
    if cur == nil then return ignore() end -- a text box (or something outside the window) holds keyboard focus
    -- Story 39: a real pointer move into a focusable row of the top window is an input of the mouse: no chip from here
    -- on (an ignored hover, above, changes nothing).
    acceptKey = nil
    input("mouse")
    -- Design language story 33 (CAP-17): a row of a list with a side panel is only lit: selection, onFocus and the panel
    -- stay with focus (a click, the pad or the keys)
    if sideListOf(row) then
        rec.hoverHidden = nil
        if hoverOn(rec, row) then S.hovers = S.hovers + 1 end
        rememberPointer()
        return
    end
    -- UI design system story 3 (CAP-3, MM note 4): the control under the pointer (its widget IsHovered), never the row's
    -- column; none under it (the pointer on the row's own background): a list row's first control, a layout row nothing
    local els = lines[li].els
    local to = F._hoveredIn(els)
    if cur ~= "window" and F.find(lines, cur) == li and (to == nil or to == cur) then -- the row already holds focus: the pointer owns it now
        if to == cur and rec.lookDropped == cur.id then reshowLook(rec, cur) end -- story 33: the look is back with the pointer
        rememberPointer()
        return ignore()
    end
    if not to and listRowOf(els[1]) then to = els[1] end
    if not to then rememberPointer() return ignore() end
    if not focusEl(rec, to, lines, false, true) then return ignore() end -- no live target
    rec.openFresh = false
    S.hovers = S.hovers + 1
    rememberPointer()
end
local function onHover(ctx)
    hookDepth = hookDepth + 1
    C.inDispatch = C.inDispatch + 1 -- cached assets only, no hook registration (story 37's rule)
    local ok, err = pcall(hoverBody, ctx)
    pcall(helpAll) -- UI design system story 50: also when the hover moved no focus (a layout row's background)
    C.inDispatch = C.inDispatch - 1
    hookDepth = hookDepth - 1
    if not ok then
        S.faults = S.faults + 1
        C.warnOnce("hover dispatch", "window row hover handling failed: %s (further failures not logged)", firstLine(err))
    end
end
F._onHover = onHover

-- Core story 38: the post-hook on <Core>_OnNavUp (the window's OnKeyUp: a key's release no focused widget handled).
-- The Accept key's release drops a carry (handled) or ends a hold (a tap); anything else is left alone. Silent for
-- another mod's window, a stale widget and a closed window, as navBody.
local function navUpBody(ctx)
    if C.offGameThread() then S.ignored = S.ignored + 1 return end
    local w = ctx:get()
    if not C.valid(w) then S.ignored = S.ignored + 1 return end
    local okT, tag = pcall(function() return w.CoreTag:ToString() end)
    if not (okT and type(tag) == "string") then S.ignored = S.ignored + 1 return end
    local mine = C.LOWER .. ":" .. C.modTag .. ":#screen:"
    if tag:sub(1, #mine) ~= mine then S.ignored = S.ignored + 1 return end
    local rec = C.windows[tag:sub(#mine + 1)]
    if not (rec and rec.open) then S.ignored = S.ignored + 1 return end
    local live = cb.windowWidget and cb.windowWidget(rec)
    if not live or live:GetAddress() ~= w:GetAddress() then S.ignored = S.ignored + 1 return end
    local okV, act = pcall(function() return w.NavAction end)
    act = okV and math.tointeger(tonumber(act) or -1) or -1
    if act ~= F.ACT.accept then return end
    S.ups = S.ups + 1
    if carry and carry.recId == rec.id then
        dropCarry()
        local okH, errH = pcall(function() w.NavHandled = true end)
        if not okH then C.warnOnce("nav up handled", "window keys: setting NavHandled failed: %s", firstLine(errH)) end
    elseif hold and hold.recId == rec.id then
        hold = nil
        S.taps = S.taps + 1 -- a tap: the control's own action (or none)
    end
end
local function onNavUp(ctx)
    hookDepth = hookDepth + 1
    C.inDispatch = C.inDispatch + 1 -- cached assets only (story 37's rule); onReorder runs as a dependent callback
    local ok, err = pcall(navUpBody, ctx)
    C.inDispatch = C.inDispatch - 1
    hookDepth = hookDepth - 1
    if not ok then
        S.faults = S.faults + 1
        C.warnOnce("reorder handling", "window key release (reorder handling) failed: %s (further failures not logged)", firstLine(err))
    end
end
F._onNavUp = onNavUp

-- From the UI poll (reorder.lua's dispatch, never inside a hook), once this state has a reorderable list and the window
-- class is loaded. Once; a failure is one WARN (an old pak: a row can't be picked up with the keys).
local function ensureUpHook()
    if S.upHooked or X._inHook() then return end
    if not X._classOf("screen") then return end
    S.upTries = S.upTries + 1
    local ok, err = pcall(RegisterHook, C.NAVUP_FN, onNavUp)
    S.upHooked, S.upOk = true, ok
    if ok then C.log.debug("ui window key release hook registered on %s", C.NAVUP_FN)
    else C.warnOnce("nav up hook", "window keys: RegisterHook(%s) failed (is %s's pak current?): %s; rows can't be picked up with A or Enter", C.NAVUP_FN, C.NAME, firstLine(err)) end
end
F._ensureUpHook = ensureUpHook

-- ---------------------------------------------------------------- Mod Manager v2 story 4: the text box

-- The open window of this state an element is on, and its host; nil when it isn't on a screen host.
local function windowOfEl(el)
    local host = C.hostOf(el)
    if type(host) ~= "string" or C.hostKind(host) ~= "screen" then return nil end
    local rec = C.windows[host:sub(8)]
    if not (rec and rec.open) then return nil end
    return rec, host
end

-- The focus model moves to el (typing or a commit in its box) without moving keyboard focus: the old look goes, el's
-- look and row band come, the window remembers it.
local function modelTo(rec, host, el)
    if rec.focusId == el.id and rec.lookId == el.id then return end
    local lines = F.lines(host, backIdOf(rec))
    local li, ci = F.find(lines, el)
    if not li then return end
    if rec.lookId and rec.lookId ~= el.id then
        local old = C.els[rec.lookId]
        if old and not old.removed then setLook(old, false) end
    end
    setLook(el, true)
    setRow(rec, el)
    rec.lookId, rec.focusId = el.id, el.id
    rec.focusPos = { li = li, ci = ci, owner = lines[li].owner }
    rec.openFresh = false
    noteRow(el) -- UI-18
end

local function typedIn(el)
    local rec, host = windowOfEl(el)
    if not rec then return nil end
    hold = nil
    hookDepth = hookDepth + 1
    local ok, err = pcall(modelTo, rec, host, el)
    hookDepth = hookDepth - 1
    if not ok then error(err, 0) end
    return rec
end
TB.cb.typing = function(el) typedIn(el) end

-- After a commit (Enter clears the box's keyboard focus after it): keyboard focus back on the field, unless the window
-- went, another window covers it, the model moved on, the box is typed in again, or an element of the window holds
-- focus (a click moved it there).
local HAND_BACK_MS = 50
local function handBack(recId, elId)
    local rec = C.windows[recId]
    if not (rec and rec.open and globalTop(rec)) or rec.focusId ~= elId then return end
    local lines = F.lines(C.windowHost(rec.id), backIdOf(rec))
    local el = C.els[elId]
    if not (el and F.find(lines, el)) then return end
    if typingIn(lines) then return end
    local cur = focusedIn(rec, lines)
    if cur ~= nil and cur ~= "window" then return end
    S.handBacks = S.handBacks + 1
    focusEl(rec, el, lines, false)
end
F._handBack = handBack
TB.cb.committed = function(el)
    local rec = typedIn(el)
    if not rec then return end
    -- From the game thread (inside the commit hook); the UI tick puts focus back too when this can't be scheduled.
    if type(ExecuteInGameThreadWithDelay) ~= "function" then return end
    local recId, elId = rec.id, el.id
    local ok, err = pcall(ExecuteInGameThreadWithDelay, HAND_BACK_MS, function()
        local okH, errH = pcall(handBack, recId, elId)
        if not okH then C.warnOnce("textbox hand back", "text box: handing focus back to the field failed: %s", firstLine(errH)) end
    end)
    if not ok then C.warnOnce("textbox hand back schedule", "text box: handing focus back could not be scheduled: %s", firstLine(err)) end
end

-- Core story 55: a backdrop click on a window with dismiss = "outside": a text box of the window that types commits
-- first (its onCommit before the window's closed). Returns the box committed, or nil.
function F.commitTyping(rec)
    local tb = typingIn(F.lines(C.windowHost(rec.id), backIdOf(rec)))
    if not tb then return nil end
    local w = widgetOf(tb)
    if w then TB._commitNow(tb, w) end
    return tb
end

-- ---------------------------------------------------------------- UI-18: core.ui.focus
-- Focus to el (an element of this mod; a row: its first focusable) on this mod's top open window, with the current
-- input mode's looks. true, or nil and "not on top window" (not on a window, a window below the top, another mod's window
-- on top) or "not focusable" (hidden, disabled, not attached, a row without a focusable).
function F.focusOn(el)
    local host = C.hostOf(el)
    if type(host) ~= "string" or C.hostKind(host) ~= "screen" then return nil, "not on top window" end
    local rec = C.windows[host:sub(8)]
    local top = cb.top and cb.top()
    if not (rec and rec.open and top == rec and globalTop(rec)) then return nil, "not on top window" end
    local lines = F.lines(host, backIdOf(rec))
    local target = nil
    if el.kind == "row" then
        for _, l in ipairs(lines) do if l.owner == el.id then target = l.els[1] break end end
    elseif F.find(lines, el) then
        target = el
    end
    if not target then return nil, "not focusable" end
    if carry then cancelCarry(true) end
    hold = nil
    rec.openFresh = false
    local inside = C.inDispatch > 0 and 1 or 0 -- inside a dependent's callback from a hook: cached assets only
    hookDepth = hookDepth + inside
    local ok, res = pcall(focusEl, rec, target, lines, false)
    hookDepth = hookDepth - inside
    if not ok then error(res, 0) end
    if not res then return nil, "not focusable" end
    S.apiFocus = S.apiFocus + 1
    return true
end

RO.cb.globalTop = globalTop
RO.cb.focusRow = focusRow
RO.cb.remember = function() rememberPointer() end
RO.cb.carrying = function() return carry ~= nil end
RO.cb.busy = function() return hold ~= nil or carry ~= nil end
RO.cb.tick = loopTick
RO.cb.interrupt = interrupt
RO.cb.ensure = ensureUpHook

-- From the UI poll (never inside a hook), once this mod has a window and the window class is loaded.
local function ensureHook()
    if S.hooked or X._inHook() then return S.hooked end
    if not X._classOf("screen") then return false end
    S.hookTries = S.hookTries + 1
    local ok, err = pcall(RegisterHook, F.NAV_FN, onNav)
    S.hooked = true -- once only (a retry could double the hook)
    if ok then C.log.debug("ui window key hook registered on %s", F.NAV_FN)
    else C.warnOnce("nav hook", "window keys: RegisterHook(%s) failed: %s", F.NAV_FN, firstLine(err)) end
    return true
end
F._ensureHook = ensureHook
-- Story 36: the same for the row's hover counter, once the row class is loaded.
local function ensureHoverHook()
    if S.hoverHooked or X._inHook() then return S.hoverHooked end
    if not X._classOf("row") then return false end
    S.hoverTries = S.hoverTries + 1
    local ok, err = pcall(RegisterHook, C.HOVER_FN, onHover)
    S.hoverHooked = true -- once only (a retry could double the hook)
    if ok then C.log.debug("ui window row hover hook registered on %s", C.HOVER_FN)
    else C.warnOnce("hover hook", "window rows: RegisterHook(%s) failed (is %s's pak current?): %s; the focus band follows keys and clicks only", C.HOVER_FN, C.NAME, firstLine(err)) end
    return true
end
F._ensureHoverHook = ensureHoverHook

-- Design language story 41 (CAP-17): the post-hook on <Core>_OnRowClick (the row's OnMouseButtonUp for the left button: a
-- click on the row's own area; a control captures its own press and release, a drag never releases on the row). A click on a
-- row of a side-panel list selects it like a click on its first control (F.used). Silent (counted in rowClickIgnored) for
-- another mod's row, a stale or recycled widget, a removed row, a list without side, a closed or covered window, a frozen
-- list, a drag in progress, and a row whose line already holds focus.
local function rowClickBody(ctx)
    local function ignore() S.rowClickIgnored = S.rowClickIgnored + 1 end
    if C.offGameThread() then return ignore() end
    if RO.dragging() then return ignore() end
    local w = ctx:get()
    if not C.valid(w) then return ignore() end
    local okT, tag = pcall(function() return w.CoreTag:ToString() end)
    if not (okT and type(tag) == "string") then return ignore() end
    local mine = C.LOWER .. ":" .. C.modTag .. ":"
    if tag:sub(1, #mine) ~= mine then return ignore() end -- another mod's row
    local row = C.els[tag:sub(#mine + 1)]
    if not (row and not row.removed and row.kind == "row") then return ignore() end
    local live = widgetOf(row)
    if not live or live:GetAddress() ~= w:GetAddress() then return ignore() end -- not its live widget
    local list = sideListOf(row)
    if not list or listFrozen(list) then return ignore() end -- a list without side keeps today's behaviour
    local host = C.hostOf(row)
    if type(host) ~= "string" or C.hostKind(host) ~= "screen" then return ignore() end
    local rec = C.windows[host:sub(8)]
    if not (rec and rec.open) or not globalTop(rec) then return ignore() end
    local lines = F.lines(host, backIdOf(rec))
    local li = nil
    for i, l in ipairs(lines) do if l.owner == row.id then li = i break end end
    if not li then return ignore() end -- no focusable in the row
    local cur = focusedIn(rec, lines)
    if cur ~= nil and cur ~= "window" and F.find(lines, cur) == li then return ignore() end -- the row's line already holds focus
    local el = lines[li].els[1]
    if not el then return ignore() end
    F.used(el)
    S.rowClicks = S.rowClicks + 1
end
local function onRowClick(ctx)
    hookDepth = hookDepth + 1
    C.inDispatch = C.inDispatch + 1
    local ok, err = pcall(rowClickBody, ctx)
    pcall(helpAll)
    C.inDispatch = C.inDispatch - 1
    hookDepth = hookDepth - 1
    if not ok then
        S.faults = S.faults + 1
        C.warnOnce("row click dispatch", "window row click handling failed: %s (further failures not logged)", firstLine(err))
    end
end
F._onRowClick = onRowClick
local function ensureRowClickHook()
    if S.rowClickHooked or X._inHook() then return S.rowClickHooked end
    if not X._classOf("row") then return false end
    S.rowClickTries = S.rowClickTries + 1
    local ok, err = pcall(RegisterHook, C.ROWCLICK_FN, onRowClick)
    S.rowClickHooked = true -- once only (a retry could double the hook)
    if ok then C.log.debug("ui window row click hook registered on %s", C.ROWCLICK_FN)
    else C.warnOnce("row click hook", "window rows: RegisterHook(%s) failed (is %s's pak current? needs a new pak): %s; a click on a row's own area selects nothing, a control's click still does", C.ROWCLICK_FN, C.NAME, firstLine(err)) end
    return true
end
F._ensureRowClickHook = ensureRowClickHook

-- UI design system story 33: the post-hook on the button's Btn OnUnhovered. Mouse mode only (keys and pad focus keep their
-- look). Silent (counted) for another mod's button, a stale widget, a closed or covered window, an element that isn't the
-- window's focus, a pointer still on it, or a hold, carry or drag.
local function unhoverBody(ctx)
    local function ignore() S.unhoverIgnored = S.unhoverIgnored + 1 end
    if C.offGameThread() then return ignore() end
    if mode ~= "mouse" or hold or carry or RO.dragging() then return ignore() end
    local w = ctx:get()
    if not C.valid(w) then return ignore() end
    local tag = X._readTag(w, "button")
    local mine = C.LOWER .. ":" .. C.modTag .. ":"
    if not tag or tag:sub(1, #mine) ~= mine then return ignore() end
    local el = C.els[tag:sub(#mine + 1)]
    if not (el and not el.removed and DROPPABLE[el.kind]) then return ignore() end
    local live = widgetOf(el)
    if not live or live:GetAddress() ~= w:GetAddress() then return ignore() end
    local rec = windowOfEl(el)
    if not rec or not globalTop(rec) or rec.focusId ~= el.id or rec.lookDropped == el.id then return ignore() end
    if isHoveredEl(el) then return ignore() end -- stale: the pointer is on it again
    S.unhovers = S.unhovers + 1
    -- the pointer went straight onto another control (this unhover came first): focus follows it, no gap without a look
    local lines = F.lines(C.windowHost(rec.id), backIdOf(rec))
    local to = nil
    for _, l in ipairs(lines) do
        to = F._hoveredIn(l.els)
        if to then break end
    end
    if to and sideListOf(rowOf(to)) and rowOf(to) ~= rowOf(el) then to = nil end -- story 33: a side list's hover never focuses
    if to and to ~= el then
        focusEl(rec, to, lines, false, true)
        S.hoverFollows = (S.hoverFollows or 0) + 1
        return
    end
    dropHoverLook(rec, el)
end
local function onUnhover(ctx)
    hookDepth = hookDepth + 1
    C.inDispatch = C.inDispatch + 1
    local ok, err = pcall(unhoverBody, ctx)
    C.inDispatch = C.inDispatch - 1
    hookDepth = hookDepth - 1
    if not ok then
        S.faults = S.faults + 1
        C.warnOnce("unhover dispatch", "button unhover handling failed: %s (further failures not logged)", firstLine(err))
    end
end
F._onUnhover = onUnhover
-- From the UI poll, once the button class is loaded. Once; a failure is one WARN (the tick backstop still clears the look).
local function ensureUnhoverHook()
    if S.unhoverHooked or X._inHook() then return S.unhoverHooked end
    if not X._classOf("button") then return false end
    S.unhoverTries = S.unhoverTries + 1
    local ok, err = pcall(RegisterHook, C.UNHOVER_FN, onUnhover)
    S.unhoverHooked = true
    if ok then C.log.debug("ui button unhover hook registered on %s", C.UNHOVER_FN)
    else C.warnOnce("unhover hook", "button hover: RegisterHook(%s) failed (is %s's pak current?): %s; the hover look clears on the next tick", C.UNHOVER_FN, C.NAME, firstLine(err)) end
    return true
end
F._ensureUnhoverHook = ensureUnhoverHook
H._host{ poll = function() end, reset = function() end, dispatch = function()
    if (S.hooked and S.hoverHooked and S.unhoverHooked and S.rowClickHooked) or not next(C.windows) then return nil end
    ensureHook()
    ensureHoverHook()
    ensureRowClickHook()
    ensureUnhoverHook()
    return nil
end }

function F.init(callbacks) for k, v in pairs(callbacks) do cb[k] = v end end
function F.stats()
    local out = {}
    for k, v in pairs(S) do out[k] = v end
    return out
end
F._S = S
return F
