-- Story 21 (Mod Manager story 2): the screen host, full-screen windows above the title-screen menu that form a stack.
-- Exposed as core.ui.screen on the connect API:
--   open{ id = <string>, close = <boolean|nil> } -> window   opens (or, already open, returns) the window id
--   close(window)                closes it and every window above it (those with reason "parent")
--   isOpen(window) -> boolean    top() -> window | nil (this mod's top window)
--   watch(fn) -> token           fn(window, info), info = { event = opened | closed | lost, id, reason }; closed's
--                                reason: "close" (its Close button), "api" (screen.close), "parent" (a window below it
--                                closed); lost: the menu went (a map change)
--   unwatch(token)
-- Mod Manager v2 story 9 (0.28.0, UI-18): open{ ..., actions = { x = fn, y = fn, lb = fn, rb = fn } } (any subset; nil
-- clears): the gamepad's X, Y, LB and RB (and the keys Q and E for lb and rb) on the window run fn(window), Handled; while a
-- text box in the window types, the key is the box's (focus.lua). UI design system story 38 (core 0.54.0): the keyboard map
-- adds actions search (Ctrl+F), details (F2) and fulltext (F1); X and Y are the pad's only (no printable key acts but Q and E). Each open sets or replaces them, also on a window
-- already open. core.ui.focus(handle) -> true | nil, reason (SC.focus): focus to an element (a row: its first focusable)
-- on this mod's top open window; reasons "not on top window" and "not focusable"; a bad handle raises.
-- Elements go on a window with place = { screen = <window>, corner | absolute }.
--
-- A window is a core-generated WBP_<Core>Screen added to the viewport above everything open: a hit-testable dark
-- backdrop over the whole viewport (it blocks the menu and every window below) and a full-screen canvas for elements.
-- Only the top window takes input: windows below it are made non-hit-testable (HitTestInvisible) until the ones above
-- close, and the new top window gets keyboard focus (SetInputMode_UIOnlyEx + SetKeyboardFocus). A close gives focus to
-- the next window down, else back to the menu, the way the game's own level script gives it (research 1.1). With
-- close = true (the default) core puts its own Close button, in the game's look and the game's language, top-right.
-- Windows open only while the menu host is open; the menu's loss closes them all (lost). A window's elements stay
-- created across closes and attach again on the next open of the same id. At most 8 windows open per dependent.
-- Across dependents a later window sits above (a shared Z counter); each dependent's focus goes back to its own next
-- window, else the menu.
--
-- Core story 27 (core 0.12.0, UI-12): the card, BACK and the keys.
-- * The window's content sits on one card (WBP_<Core>Screen: Overlay "Root" -> Border "Backdrop" (the scrim) and Border
--   "Card", centred both ways, theme.window's colour and padding -> SizeBox "Inner" -> CanvasPanel "Canvas"). A
--   window's corner and absolute intents resolve inside Canvas, the card's inner area. The card hugs the content: Inner
--   is sized to the hug rule (SC._hug) after a layout prepass, before the window's first frame, again whenever an
--   element on the window is created, removed, shown, hidden, re-texted, re-styled or moved (text.lua's
--   X._onHostChange), and on the 500 ms tick when a measured size changed. It is clamped to the viewport less
--   theme.window.margin on each side; larger content logs one WARN per window id.
-- * BACK (core's string "back") replaces CLOSE: a core button element "#close:<id>" (the tag, and so close's reason and
--   drivers that find it by tag, are unchanged), the first element of the card's bottom-left corner; a dependent's
--   bottom-left elements stack after it by the corner rule. close = false: no BACK (the element is hidden).
-- * Keys and focus: focus.lua. Opening a window focuses its first focusable element; Escape and the gamepad's B close
--   the top window (reason "close") when it was opened with close = true; after a close the next window down gets its
--   last-focused element back.
--
-- Core story 46 (core 0.29.0, feature ui.screen.over): windows over a game screen. open{ ..., over = <game screen name>
-- (C.GAME_SCREENS: "createServer"), returnTo = <widget> } (returnTo needs over; both apply to a fresh open only, an
-- already-open id returns its handle unchanged). Such a window opens only while that screen is open for the local
-- player. returnTo is kept as a weak handle (C.ref), freed at every close; the screen is re-found with G._poll each
-- time. When it closes and no window is open anywhere: with its screen still open, input mode UI-only on the screen
-- and keyboard focus on returnTo; if, read a game-thread frame later (100 ms: UMG may apply a focus request later
-- in the frame), neither it nor a descendant holds focus and it is a UserWidget, its first focusable Button (at most 64
-- widgets walked; read a frame later again), else the screen itself (one WARN per window id when returnTo was given).
-- A widget scrolled out of view takes no focus. With the screen gone, the menu as before. stats().returned names the last close's outcome (window, returnTo,
-- returnTo-button, screen, menu, or nil). The screen's closed or lost (one internal game watcher per screen and Lua
-- state) closes this mod's windows over it, reason "parent" (the upper ones' closed first); a lost that comes with the menu's own loss
-- is left to the menu (event lost). Windows opened without over are unchanged.
-- Core story 62 (feature ui.screen.overPause): over = "pauseMenu", the game's pause menu (Escape or the pad's
-- Start, in the lobby and in a match, where no title-screen menu exists). A menuless screen (C.menulessScreen) is the
-- window's base: the owner (ownerOf), the Create's world context, the input mode and the focus hand-back come from it
-- (baseNow), the window tick runs on its own ticker (G._ticker, ensureTick) and its closed or lost closes the windows over
-- it with reason "parent" (also when no title menu exists). The last close hands focus to returnTo, else to the screen's
-- resume widget (the pause menu's RESUME, UI_Button_Master; stats().returned "resume"), else the screen; when the screen
-- is gone core touches neither the input mode nor the cursor (the game set game-only and no cursor when it closed it) and
-- never sets UI-only without a live screen. A window opened from the pause menu's first opened takes keyboard focus back
-- after the game's own delayed RESUME focus (guardFocus, 250 ms and 700 ms). The game keeps its own Escape, BackSpace and
-- Start close on the pause menu; a core window over it handles keys and the pad as every window does.
--
-- Core story 64 (feature ui.screen.overMatch): over = "match" is a free-standing window over the HUD where no title-screen
-- menu exists (the lobby and a match). It is not a game screen (game.watch, isOpen, place hosts, game.tabs and hints don't
-- take it). It opens only with no title-screen menu and a live local player controller, which is its base (owner, Create's
-- world context, focus input mode: SC._localPc, baseNow). While any window over the match is open the mouse cursor is on
-- and input is UI-only (the focus path); the cursor's value before is remembered (shared across Lua states) and, when the
-- last window anywhere closes on the same map, given back with game-only input, unless the pause menu is open (it set its
-- own input). A map change (a LoadMap post-hook per Lua state; the match tick checks the controller's world, the
-- controller and a title-screen menu as a backstop) closes the windows with reason "parent" and touches neither input mode
-- nor cursor. returnTo is accepted and ignored at close (no screen to hand back to). The tick is its own
-- LoopInGameThreadWithDelay (500 ms), ended when no window over the match is open here.
--
-- Core story 55 (core 0.36.0, features ui.screen.size, ui.screen.dismiss, ui.device): fixed windows and popups.
-- * open{ ..., size = { w = 320..3840, h = 240..2160 } } (integers, canvas units): the card's outer size, kept while the
--   window is open (content changes, re-fits and the 500 ms tick never resize or move it). A viewport less
--   theme.window.margin each side that is smaller clamps it (one WARN per window id). Content reaching past the card's
--   inner box is clipped (WBP_<Core>Screen's Card clips to its bounds; one WARN per open naming the element). Without
--   size the card hugs as before.
-- * open{ ..., dismiss = "outside" } (needs close = true): a left click on the backdrop outside the card
--   (WBP_<Core>Screen's OnMouseButtonDown override, <Core>_OnBackdrop) closes the top window with reason "close", the
--   path B and Escape take; a text box of the window that types commits first (its onCommit before closed). A click on
--   the card changes nothing. Without dismiss the backdrop keeps swallowing clicks.
--   size and dismiss apply to a fresh open (an already-open id returns its handle unchanged, as over does).
-- * A window's key-hint bar (hints.lua) sits under Inner in the card (HintBox); a bar that shows B BACK hides core's own
--   BACK button. core.ui.device() (focus.lua F.device) and core.ui.debug.device(nil | "gamepad" | "keyboard").
-- Core story 58 (core 0.45.0, feature ui.device.family): core.ui.device() -> "gamepad", family | "keyboard" (the family:
--   xbox, playstation, switch, steamdeck, steam, generic, or nil while Steam Input manages no pad), and
--   core.ui.debug.device("gamepad:<family>") overrides both.
--
-- Core story 59 (core 0.37.0, feature ui.tabs.reset): the first window core opens itself, a tab bar's reset confirm
-- (tabs.lua T._confirm): id "#reset" (dependents' ids can't start with "#"), opened through the same path as screen.open
-- but skipping the id checks and the BACK button (close = true: B and Escape close it; dismiss = "outside"); over the
-- bar's window, or over its game screen with returnTo the selected tab. Its elements are core's own ("#reset:*"): the
-- title, the body, and a row of RESET TAB (focused at the open) and CANCEL, made once and kept. RESET TAB closes it
-- (reason "close"), then runs the bar's onReset; CANCEL closes it with no callback. Opened again while open, its texts
-- and target change in place. open{ actions.x } raises on a window holding a tab bar with onReset (X is its key).
--
-- UI design system story 3 (CAP-2, feature ui.screen.title): the standard panel. open{ ..., title = <text>, eyebrow =
-- <text> } (each a string or a table of strings by language, en required, 1 to 64 bytes; eyebrow needs title; both
-- apply to a fresh open) makes the window a panel (WBP_<Core>Screen's SetPanelMode): the title block (the eyebrow
-- above the title, in the theme's eyebrow and windowTitle roles) at the screen's top left outside the card
-- (theme.panel's titleLeft, titleTop); the card centred across, its top the title block's bottom plus titleGap, its
-- outer size size (default theme.panel's w x h), shrunk on a short screen so its bottom stays bottomMargin above the
-- viewport's (SC._panelLayout); inside it the top bar (tabBar high, a tab bar placed { screen, area = "tabs" } centred
-- in it, shown while one is), a rule in color.divider, the banner area ({ screen, area = "banner" }: a notice or a row
-- at the card's inner width), the body and the key-hint footer with its rule. The body is a ScrollBox: Inner is the
-- body's width and max(body, content hug) high, so the bar shows only when the content is taller (theme.scroll's look;
-- no clip WARN), and focus moved by keys scrolls the focused element into view (focus.lua). A panel always shows the
-- footer: with no hint bar of the dependent's, core's own with only B BACK at the right (close ~= false; hints.lua
-- HI.panelDefault). BACK, Escape and the gamepad's B are one action: close with reason "close". A window without title
-- is exactly as before (no rules, no title, no scroll).
-- UI design system story 24: only the top window takes input, always. SC._enforceTop (called after open, every close,
-- a live retheme, a re-fit, an element change, the card look and on the UI tick) keeps every open window of this state
-- Visible only when it is the global top (the largest Z in the shared registry, across every mod's windows) and
-- HitTestInvisible otherwise, read from the real widget and written only on a mismatch; a drift (the widget no longer
-- as this module last left it) is repaired with one WARN naming the window and the path.
-- UI design system story 4: while a window of the same mod is open above a panel, the panel's title block is collapsed
-- (two titles at the screen's top left would overlap); it shows again when the panel is the top window again. The card
-- doesn't move.
local BASE = (...):gsub("%.ui%.screen$", "")
local C = require(BASE .. ".ui.common")
local M = require(BASE .. ".ui.menu")
local X = require(BASE .. ".ui.text")
local B = require(BASE .. ".ui.button")
local S = require(BASE .. ".ui.strings")
local A = require(BASE .. ".ui.assets")
local H = require(BASE .. ".ui.hud") -- UI design system story 2: the card's material on the next UI tick
local P = require(BASE .. ".ui.place")
local F = require(BASE .. ".ui.focus")
local G = require(BASE .. ".ui.game")
local HI = require(BASE .. ".ui.hints") -- core story 55
local HL = require(BASE .. ".ui.help") -- UI design system story 50: the help line
local TABS = require(BASE .. ".ui.tabs") -- core story 55
local theme = require(BASE .. ".ui.theme")
local D = require(BASE .. ".ui.debug") -- UI design system story 3: the audit requests, read on the window tick

---@class Nucleus.Ui.ScreenActions
---@field x? fun(window: table) the pad's X (a reset bar's confirm opens instead when the window has one)
---@field y? fun(window: table) the pad's Y
---@field lb? fun(window: table) LB and the key Q
---@field rb? fun(window: table) RB and the key E
---@field resetRow? fun(window: table) Delete (a window without marker rows)
---@field resetTab? fun(window: table) Shift+Delete (a window without a reset bar)
---@field search? fun(window: table) Ctrl+F
---@field details? fun(window: table) F2
---@field fulltext? fun(window: table) F1

---@class Nucleus.Ui.ScreenSize
---@field w integer card width in canvas units, 320 to 3840
---@field h integer card height in canvas units, 240 to 2160

---@class Nucleus.Ui.ScreenOpenOpts
---@field id string the window's id (unique among this mod's windows)
---@field close? boolean core's BACK button, Escape and B close it (default true)
---@field actions? Nucleus.Ui.ScreenActions pad and keyboard actions; each open sets or replaces them
---@field size? Nucleus.Ui.ScreenSize a fixed card size (core 0.36.0)
---@field dismiss? "outside" a click outside closes it (needs close = true; core 0.36.0)
---@field over? "createServer"|"pauseMenu"|"match" a window over that game screen, opened only while it is (core 0.29.0; pauseMenu: core story 62); "match" (core story 64): a window over the HUD in the lobby and in a match (no title-screen menu, a local player), cursor and UI-only input on while it is open, closed with reason "parent" at a map change
---@field returnTo? userdata a widget that gets keyboard focus back at the close (needs over; core 0.29.0; ignored over "match")
---@field theme? "nightmare"|"polar-night" the window's theme (core 0.41.0)
---@field title? string makes the window a standard panel with this title (core 0.41.0)
---@field eyebrow? string a line above the title (needs title)
---@field helpLine? boolean a fixed-height help line slot for row help

---@class Nucleus.Ui.ScreenEvent
---@field event "opened"|"closed"|"lost"
---@field id string the window's id
---@field reason string for closed: "close", "api" or "parent"; for opened: "screen.open"

---@class Nucleus.Ui.Screen
local SC = {}
SC.MAX_OPEN = 8
SC.MAX_IDS = 64
local Z_BASE = 100
local Z_KEY = C.LOWER .. ".ui.screenZ"
-- Core story 27: the Z of every open window across dependents (a shared variable: "z,z,..."), added at open and removed
-- at every close (any reason). The window holding the largest is the global top: only it takes keyboard focus (on a
-- close below it, on its UI tick, on its model's changes).
local OPEN_Z_KEY = C.LOWER .. ".ui.screenOpenZ"
local MAX_OPEN_Z = 256
local function openZs()
    local ok, v = pcall(function() return ModRef:GetSharedVariable(OPEN_Z_KEY) end)
    local out = {}
    if ok and type(v) == "string" then
        for z in v:gmatch("%d+") do
            if #out >= MAX_OPEN_Z then break end
            out[#out + 1] = tonumber(z)
        end
    end
    return out
end
local function setOpenZs(list)
    local parts = {}
    for i, z in ipairs(list) do parts[i] = string.format("%d", z) end
    pcall(function() ModRef:SetSharedVariable(OPEN_Z_KEY, table.concat(parts, ",")) end)
end
local function addOpenZ(z)
    if not z then return end
    local list = openZs()
    list[#list + 1] = z
    setOpenZs(list)
end
local function removeOpenZ(z)
    if not z then return end
    local list, out = openZs(), {}
    for _, v in ipairs(list) do if v ~= z then out[#out + 1] = v end end
    setOpenZs(out)
end
local function topZ()
    local m = nil
    for _, z in ipairs(openZs()) do if not m or z > m then m = z end end
    return m
end
SC._openZs, SC._OPEN_Z_KEY = openZs, OPEN_Z_KEY -- unit tests
local WLL = "/Script/UMG.Default__WidgetLayoutLibrary"
local INPUT_DO_NOT_LOCK = 0          -- EMouseLockMode::DoNotLock

local WIDGET_CLASS = "/Script/UMG.Widget"          -- core story 46: returnTo's class check
local USERWIDGET_CLASS = "/Script/UMG.UserWidget"
local BUTTON_CLASS = "/Script/UMG.Button"
local MAX_WALK = 64                                -- widgets walked for returnTo's first focusable Button

local order = {}                     -- open window ids of this dependent, bottom first
local T = { opens = 0, closes = 0, lost = 0, returned = nil, dismissed = 0, backdropIgnored = 0 }

-- ---------------------------------------------------------------- helpers (game thread)

local function wbl() return C.found("/Script/UMG.Default__WidgetBlueprintLibrary") end
local function widgetOf(rec)
    if not (rec and rec.ref) then return nil end
    local ok, w = pcall(C.deref, rec.ref)
    return ok and w or nil
end
local function ownerOf(mm)
    local ok, pc = pcall(C.call0, mm, "GetOwningPlayer")
    if ok and C.valid(pc) then return pc end
    local okW, p = pcall(function()
        return StaticFindObject("/Script/Engine.Default__GameplayStatics"):GetPlayerController(mm:GetWorld(), 0)
    end)
    return okW and C.valid(p) and p or nil
end
local function indexOf(id)
    for i, v in ipairs(order) do if v == id then return i end end
    return nil
end

-- Core story 62: a window over a game screen that opens with no title-screen menu (the pause menu) has that screen as its
-- base: its owner, its tick source, its input mode and its focus all come from it instead of the menu.
local function menuless(over) return over ~= nil and C.menulessScreen(over) end

-- Core story 64 (feature ui.screen.overMatch): over = "match" is a window whose base is the local player controller (the
-- lobby and a match, where no title-screen menu exists), not a game screen.
function SC._isMatch(over) return over ~= nil and over == C.MATCH_OVER end
local isMatch = SC._isMatch
-- The local player's controller now (valid only in the call), or nil. FindAllOf, each one proven alive.
-- Found once and kept as a weak handle (a focus move asks for it every time); a gone one is found again.
local pcRef = nil
local function dropPc() if pcRef then pcall(C.free, pcRef) pcRef = nil end end
function SC._localPc()
    if pcRef then
        local okD, p = pcall(C.deref, pcRef)
        if okD and p and C.alive(p) then return p end
        dropPc()
    end
    local ok, list = pcall(FindAllOf, "PlayerController")
    if not (ok and type(list) == "table") then return nil end
    for _, c in ipairs(list) do
        if C.alive(c) then
            local okL, isLocal = pcall(C.call0, c, "IsLocalController")
            if okL and isLocal == true then
                local okR, h = pcall(C.ref, c)
                if okR then pcRef = h end
                return c
            end
        end
    end
    return nil
end
-- The controller's world, by full name (never a kept object): a map change gives another name.
local function worldNameOf(pc)
    local ok, n = pcall(function() return pc:GetWorld():GetFullName() end)
    return ok and type(n) == "string" and n or nil
end
-- What this state's windows over the match changed: { world, cursor } (the cursor's value before the first window of any
-- dependent opened; MATCH_KEY shares "world|cursor" across Lua states, so the last close anywhere gives it back). Nil
-- while no window over the match is open here.
local MATCH_KEY = C.LOWER .. ".ui.matchCursor"
local matchState = nil
local function sharedMatch()
    local ok, v = pcall(function() return ModRef:GetSharedVariable(MATCH_KEY) end)
    if not (ok and type(v) == "string") then return nil end
    local world, cur = v:match("^(.*)|([01])$")
    if not world then return nil end
    return world, cur == "1"
end
local function setSharedMatch(world, cursor)
    pcall(function() ModRef:SetSharedVariable(MATCH_KEY, world and (world .. "|" .. (cursor and "1" or "0")) or "") end)
end
-- The widget this state's windows sit over now: the live screen under the first window over a menuless screen, else the
-- title menu. Valid only in the call. Nil when that base is gone (the owner is then nil: core sets no input mode).
local function baseNow()
    for i = #order, 1, -1 do
        local rec = C.windows[order[i]]
        if rec and menuless(rec.over) then return (G._poll(rec.over)) end
        if rec and SC._isMatch(rec.over) then return SC._localPc() end -- core story 64
    end
    return (M._poll())
end

-- The next Z above every window open in any dependent's Lua state (UE4SS shared variables cross Lua states).
local function nextZ()
    local ok, z = pcall(function() return ModRef:GetSharedVariable(Z_KEY) end)
    z = ok and tonumber(z) or nil
    if not z or z ~= z or z < Z_BASE or z > 1000000 then z = Z_BASE end
    z = math.floor(z) + 1
    pcall(function() ModRef:SetSharedVariable(Z_KEY, z) end)
    return z
end

-- UI design system story 4: a panel's title block shows only while the panel is this mod's top window. A window opened
-- above it collapses it (two panels' titles share the screen's top left and would overlap); it shows again when the
-- panel is on top again (a close above it). rec.titleHidden keeps the state; refitPanel keeps the card where it was
-- (rec.titleSize, the block's last measure while shown), and panelLook's SetTitleBlock (which shows the block) applies
-- it again.
local function titleBlockShown(rec, w, shown)
    if not (rec and rec.panelOn and w) then return end
    rec.titleHidden = not shown or nil
    rec.titleVis = shown == true -- story 24: what was last written (setTop writes only a different one)
    pcall(function() C.count(); w.TitleBlock:SetVisibility(shown and C.VIS.HitTestInvisible or C.VIS.Collapsed) end)
end
SC._titleBlockShown = titleBlockShown

-- Only the top window takes input: Visible on top, HitTestInvisible below. UI design system story 24: the window's
-- real visibility is read first and written only when it differs (a tick that finds it right costs one read); returns
-- whether it wrote and what it read. A window's widget gone: nothing (the tick's lost path closes it).
local function setTop(rec, top)
    local w = widgetOf(rec)
    local wrote, drifted = false, false
    if w then
        local want = top and C.VIS.Visible or C.VIS.HitTestInvisible
        local okR, cur = pcall(function() return w:GetVisibility() end)
        -- what this module last put on the widget: another reading is a drift (something else changed it)
        if okR and rec.topVis ~= nil and cur ~= rec.topVis then drifted = true end
        if not (okR and cur == want) then
            wrote = pcall(function() w:SetVisibility(want) end)
        end
        if (okR and cur == want) or wrote then rec.topVis = want end
    end
    -- UI design system story 4: the title block follows (written only when it differs from what the record says)
    if w and rec.panelOn and rec.titleVis ~= (top == true) then titleBlockShown(rec, w, top) end
    return wrote, drifted
end
SC._setTop = setTop -- unit tests

-- Core story 27: focus goes to the window's remembered element, else its first focusable, else the window (focus.lua).
local function focusWindow(rec, fresh)
    if not widgetOf(rec) then return end
    local ok, err = pcall(F.focusWindow, rec, fresh)
    if not ok then C.warnOnce("focus window", "window '%s': focusing it failed: %s", rec.id, tostring(err):match("^[^\n]*")) end
end

-- Focus back to the menu, as NewMainMenu's level script gives it (research 1.1).
local function focusMenu()
    local mm = M._poll()
    if not mm then return end
    local pc = ownerOf(mm)
    if pc then pcall(function() wbl():SetInputMode_UIOnlyEx(pc, mm, INPUT_DO_NOT_LOCK, true) end) end
    pcall(C.call0, mm, "SetKeyboardFocus")
end

-- The last stop of a hand-back when the screen is gone: the menu, except over a menuless screen (the pause menu: the game
-- set the input mode and the cursor when it closed it, and core leaves them).
local function focusBack(over)
    if menuless(over) or isMatch(over) then return end
    focusMenu()
end

-- ---------------------------------------------------------------- core story 64: windows over the match

local function hasMatchWindow()
    for _, id in ipairs(order) do
        local r = C.windows[id]
        if r and r.open and isMatch(r.over) then return true end
    end
    return false
end

-- A window over the match opened (its z is already in the shared list): the first one of any dependent turns the mouse
-- cursor on and remembers its value from before (the window's own focus path sets the UI-only input mode). With another
-- dependent's window already open in this world, that one's remembered value stands.
local function matchEnter(pc)
    local world = worldNameOf(pc)
    if not world then return end
    if matchState and matchState.world == world then return end
    local okC, cur = pcall(function() return pc.bShowMouseCursor end)
    cur = okC and cur == true
    -- the pause menu open under the window has the cursor on itself: the value before is the game's own, off
    local okP, pause = pcall(G._poll, "pauseMenu")
    if okP and pause then cur = false end
    if #openZs() > 1 then
        local sw, sc = sharedMatch()
        if sw == world then cur = sc end
    end
    setSharedMatch(world, cur)
    local okR, h = pcall(C.ref, pc)
    matchState = { world = world, cursor = cur, ref = okR and h or nil }
    local okS, errS = pcall(function() pc.bShowMouseCursor = true end)
    if not okS then C.warnOnce("match cursor", "showing the mouse cursor for a window over the match failed: %s", tostring(errS):match("^[^\n]*")) end
end

-- The last window anywhere closed on the same map: the cursor back to what it was and game-only input, unless the pause
-- menu is open (it set its own UI-only input, and core leaves it).
local function matchLeave(st)
    setSharedMatch(nil)
    local pc = SC._localPc()
    if not pc or worldNameOf(pc) ~= st.world then return end -- another map: the game set its own state
    local okP, pause = pcall(G._poll, "pauseMenu")
    if okP and pause then
        -- the window's keyboard focus went with it: the pause menu gets it back (UI-only input on the pause menu itself, its
        -- RESUME focused), as the game set it up, so its own Escape close works again; the cursor stays as the game has it
        pcall(function() wbl():SetInputMode_UIOnlyEx(pc, pause, INPUT_DO_NOT_LOCK, true) end)
        local nm = C.GAME_SCREENS.pauseMenu.resume
        local okR, rw = pcall(function() return pause[nm] end)
        if okR and C.valid(rw) then pcall(C.call0, rw, "SetKeyboardFocus") else pcall(C.call0, pause, "SetKeyboardFocus") end
        return
    end
    pcall(function() pc.bShowMouseCursor = st.cursor end)
    local okG = pcall(function() wbl():SetInputMode_GameOnly(pc, true) end)
    if not okG then pcall(function() wbl():SetInputMode_GameOnly(pc) end) end
end

-- A window over the match closed (any reason). No window over the match left here: with no window open anywhere it gives
-- the cursor and the input mode back; otherwise another dependent's window still needs them and its close does it.
local function matchClosed()
    if hasMatchWindow() then return end
    local st = matchState
    matchState = nil
    if not st then return end
    if st.ref then pcall(C.free, st.ref) end
    if #openZs() == 0 then pcall(matchLeave, st) end
    if #order == 0 then dropPc() end
end

-- ---------------------------------------------------------------- core story 46: the hand-back over a game screen

local function isA(o, path)
    local cls = C.found(path) -- a hash hit; never kept
    if not cls then return false end
    local ok, yes = pcall(function() return o:IsA(cls) end)
    return ok and yes == true
end

-- Whether w or a widget inside it holds keyboard focus.
local function focusedIn(w)
    local okK, k = pcall(C.call0, w, "HasKeyboardFocus")
    if okK and k == true then return true end
    local okD, d = pcall(C.call0, w, "HasFocusedDescendants")
    return okD and d == true
end

-- A Button's IsFocusable (the property; the getter when the property can't be read).
local function buttonFocusable(b)
    local ok, v = pcall(C.prop, b, "IsFocusable")
    if ok and type(v) == "boolean" then return v end
    local okG, g = pcall(C.call0, b, "GetIsFocusable")
    return okG and g == true
end

-- The first Button (breadth first, at most MAX_WALK widgets) in a UserWidget's tree whose IsFocusable is true, or nil.
-- Valid only in this call.
local function firstFocusableButton(uw)
    local okT, root = pcall(function() return uw.WidgetTree.RootWidget end)
    if not (okT and C.valid(root)) then return nil end
    local queue, head, queued = { root }, 1, 1 -- at most MAX_WALK widgets are ever queued (and so walked)
    while queue[head] do
        local w = queue[head]
        queue[head] = nil
        head = head + 1
        if isA(w, BUTTON_CLASS) and buttonFocusable(w) then return w end
        local okN, n = pcall(C.call0, w, "GetChildrenCount")
        if okN and math.type(n) == "integer" then
            for i = 0, n - 1 do
                if queued >= MAX_WALK then break end
                local okC, c = pcall(function() return w:GetChildAt(i) end)
                if okC and C.valid(c) then queued = queued + 1; queue[queued] = c end
            end
        end
    end
    return nil
end

-- Focus after the last window over a game screen closed (closed: its record; ret: its returnTo handle or nil, owned and
-- freed here). With the screen gone: the menu ("menu"). Else, now: the input mode UI-only on the screen and
-- SetKeyboardFocus on returnTo. UMG queues a focus request Slate can't apply at once (UWidget::SetKeyboardFocus falls back
-- to the local player's Slate operations, applied later in the frame), so whether it held is read on a later
-- game-thread frame (HANDBACK_MS, scheduled from the game thread; at once without the scheduler): returnTo or a
-- descendant focused -> "returnTo"; else, a UserWidget's first focusable Button gets SetKeyboardFocus and is read a
-- frame later -> "returnTo-button"; else the screen ("screen", one WARN per window id when returnTo was given).
-- Returns "menu", or nil while the outcome is pending (T.returned gets it). One DEBUG line per hand-back.
local HANDBACK_MS = 100
local function handBack(closed, ret)
    local screen = G._poll(closed.over)
    if not screen then
        if ret then pcall(C.free, ret) end
        focusBack(closed.over)
        return "menu"
    end
    local tr = {}
    local id, over = closed.id, closed.over
    local finished = false
    local function done(outcome)
        if finished then return end
        finished = true
        T.returned = outcome
        if ret then pcall(C.free, ret) end
        if C.debugOn() then C.log.debug("window '%s' hand-back over %s: %s -> %s", id, over, table.concat(tr, ", "), tostring(outcome)) end
    end
    local function fail(err)
        C.warnOnce("over hand-back " .. id, "window '%s': handing focus back failed: %s; focus went to the menu", id, tostring(err):match("^[^\n]*"))
        focusBack(over)
        done("menu")
    end
    -- fn on a later game-thread frame (or now without the scheduler), under pcall
    local function later(fn)
        local function run() local ok, err = pcall(fn) if not ok then fail(err) end end
        local sched = ExecuteInGameThreadWithDelay
        if type(sched) ~= "function" or C.offGameThread() or not pcall(sched, HANDBACK_MS, run) then run() end
    end
    -- the state a later frame still needs: no window open anywhere (one that opened takes focus itself), the screen
    -- open, returnTo live; returns the screen and returnTo, or nil after finishing
    local function still()
        if #order > 0 or #openZs() > 0 then tr[#tr + 1] = "a window opened meanwhile" done(nil) return nil end
        local s = G._poll(over)
        if not s then tr[#tr + 1] = "the screen went meanwhile" focusBack(over) done("menu") return nil end
        local target = nil
        if ret then
            local okD, w = pcall(C.deref, ret)
            target = okD and w or nil
        end
        return s, target
    end
    -- Core story 62: a screen with a resume widget (the pause menu's RESUME) gives focus to it first (read a frame later),
    -- else to the screen itself.
    local function resumeOf(s)
        local nm = C.GAME_SCREENS[over] and C.GAME_SCREENS[over].resume
        if not nm then return nil end
        local okR, w = pcall(function() return s[nm] end)
        return okR and C.valid(w) and w or nil
    end
    local function toScreen(s)
        if ret then C.warnOnce("over return " .. id, "window '%s': returnTo did not take focus; focus went to the %s screen", id, over) end
        local rw = resumeOf(s)
        if rw then
            tr[#tr + 1] = "focus on " .. tostring(C.GAME_SCREENS[over].resume) .. " " .. tostring((pcall(C.call0, rw, "SetKeyboardFocus")))
            later(function()
                local s2 = still()
                if not s2 then return end
                local rw2 = resumeOf(s2)
                if rw2 and focusedIn(rw2) then tr[#tr + 1] = "it holds focus" done("resume") return end
                tr[#tr + 1] = "it took no focus"
                pcall(C.call0, s2, "SetKeyboardFocus")
                done("screen")
            end)
            return
        end
        pcall(C.call0, s, "SetKeyboardFocus")
        done("screen")
    end
    local pc = ownerOf(screen)
    if pc then
        local okI, errI = pcall(function() wbl():SetInputMode_UIOnlyEx(pc, screen, INPUT_DO_NOT_LOCK, true) end)
        if not okI then C.warnOnce("over input " .. id, "window '%s': the input mode on the %s screen failed: %s", id, over, tostring(errI):match("^[^\n]*")) end
        tr[#tr + 1] = "input mode " .. tostring(okI)
    else
        tr[#tr + 1] = "no player controller"
    end
    local target0 = nil
    if ret then
        local okD, w = pcall(C.deref, ret)
        target0 = okD and w or nil
    end
    tr[#tr + 1] = "returnTo " .. (ret == nil and "none" or (target0 and "live" or "gone"))
    if not target0 then toScreen(screen) return T.returned end
    tr[#tr + 1] = "focus on it " .. tostring((pcall(C.call0, target0, "SetKeyboardFocus")))
    later(function()
        local s, target = still()
        if not s then return end
        if not target then tr[#tr + 1] = "returnTo gone" toScreen(s) return end
        if focusedIn(target) then tr[#tr + 1] = "it holds focus" done("returnTo") return end
        local b = isA(target, USERWIDGET_CLASS) and firstFocusableButton(target) or nil
        if not b then tr[#tr + 1] = "no focus, no focusable Button" toScreen(s) return end
        local okN, nm = pcall(function() return b:GetFName():ToString() end)
        tr[#tr + 1] = string.format("no focus; focus on its Button %s %s", okN and tostring(nm) or "?", tostring((pcall(C.call0, b, "SetKeyboardFocus"))))
        later(function()
            local s2, target2 = still()
            if not s2 then return end
            if target2 and focusedIn(target2) then tr[#tr + 1] = "its Button holds focus" done("returnTo-button") return end
            tr[#tr + 1] = "its Button took no focus"
            toScreen(s2)
        end)
    end)
    if finished then return T.returned end
    return nil
end

-- ---------------------------------------------------------------- watchers

local watchers = {}
local issued = {}
local nextToken = 0

local function dispatch(rec, info)
    local list = {}
    for i, w in ipairs(watchers) do list[i] = w end
    for _, w in ipairs(list) do
        if not w.dead then
            local ok, err = pcall(w.fn, rec and rec.handle or nil, info)
            if not ok and not w.warned then
                w.warned = true
                if C.log then C.log.warn("screen watcher %d: %s", w.token, tostring(err):match("^[^\n]*")) end
            end
        end
    end
    for i = #watchers, 1, -1 do if watchers[i].dead then table.remove(watchers, i) end end
end

-- ---------------------------------------------------------------- open and close

local closeById -- below
local isGlobalTop -- below
local flushWindow -- below

-- ---------------------------------------------------------------- the card (core story 27)

-- The hug rule (pure). items, in creation order: { corner = <corner>, inset = <units>, gap = <units>, offset = { x, y },
-- w, h } for a corner element, { absolute = { anchor, x, y }, w, h } for an absolute one (visible ones only). Each corner
-- stack's width and height include its inset and offsets as placed (P.stack); stacks side by side or one above the
-- other add up, with stackGap between two non-empty ones. An absolute element needs the inner area to hold it at its
-- anchor: top-left x + w, top-right w - x, centre w + 2|x| (and the same for y). Returns the inner width and height.
function SC._hug(items, stackGap)
    local st = {}
    for c in pairs(P._CORNERS) do st[c] = { w = 0, h = 0, along = 0, n = 0 } end
    local W, H = 0, 0
    local function need(a, pos, size)
        if a == 0 then return pos + size elseif a == 1 then return size - pos end
        return size + 2 * math.abs(pos)
    end
    for _, it in ipairs(items) do
        local w, h = math.max(tonumber(it.w) or 0, 0), math.max(tonumber(it.h) or 0, 0)
        if it.corner and st[it.corner] then
            local c, s = P._CORNERS[it.corner], st[it.corner]
            local inset = it.inset or it.gap or 0
            s.along = s.along + (s.n == 0 and inset or (it.gap or 0))
            s.n = s.n + 1
            local off = it.offset or { x = 0, y = 0 }
            s.w = math.max(s.w, inset + c.sx * off.x + w)
            s.h = math.max(s.h, s.along + c.sy * off.y + h)
            s.along = s.along + h
        elseif it.absolute then
            local an = P._ANCHORS[it.absolute.anchor] or { 0, 0 }
            W = math.max(W, need(an[1], it.absolute.x, w))
            H = math.max(H, need(an[2], it.absolute.y, h))
        end
    end
    local function sum(a, b)
        if a <= 0 then return b elseif b <= 0 then return a end
        return a + stackGap + b
    end
    local tl, tr, bl, br = st["top-left"], st["top-right"], st["bottom-left"], st["bottom-right"]
    W = math.max(W, sum(tl.w, tr.w), sum(bl.w, br.w))
    H = math.max(H, sum(tl.h, bl.h), sum(tr.h, br.h))
    -- Diagonal stacks (top-left and bottom-right, top-right and bottom-left) that fit neither side by side nor one above
    -- the other would overlap (BACK over a top-right list): one goes above the other.
    local function diagonal(a, b)
        if sum(a.w, b.w) > W and sum(a.h, b.h) > H then H = sum(a.h, b.h) end
    end
    diagonal(tl, br)
    diagonal(tr, bl)
    return W, H
end

-- The inner size clamped so the card (inner + padding) leaves margin on each side of the viewport (all layout units).
-- Returns w, h and whether either was clamped.
function SC._clamp(W, H, vw, vh, pad, margin)
    local mw, mh = vw - 2 * margin - 2 * pad, vh - 2 * margin - 2 * pad
    local w, h = W, H
    if mw > 0 and w > mw then w = mw end
    if mh > 0 and h > mh then h = mh end
    return math.max(w, 0), math.max(h, 0), w ~= W or h ~= H
end

-- Core story 55: a fixed card's inner size. size: the card's outer size { w, h }; vw, vh: the viewport (nil: unknown);
-- hintH: the space the key-hint bar takes below Inner (0 without one). The outer size is clamped to the viewport less
-- margin on each side. Returns the inner w, h, whether it was clamped, and the outer w, h.
function SC._fixed(size, vw, vh, pad, margin, hintH)
    local ow, oh = size.w, size.h
    local clamped = false
    if vw and vh then
        local mw, mh = vw - 2 * margin, vh - 2 * margin
        if mw > 0 and ow > mw then ow, clamped = mw, true end
        if mh > 0 and oh > mh then oh, clamped = mh, true end
    end
    return math.max(ow - 2 * pad, 0), math.max(oh - 2 * pad - (hintH or 0), 0), clamped, ow, oh
end

-- Core story 55: the first item (in creation order) whose arrival makes the content reach past an inner box of w x h
-- (the hug rule over the items up to it), or nil. items as SC._hug's (plus id).
function SC._overflowing(items, stackGap, w, h)
    local upto = {}
    for i, it in ipairs(items) do
        upto[i] = it
        local W, H = SC._hug(upto, stackGap)
        if W > w + 0.5 or H > h + 0.5 then return it end
    end
    return nil
end

-- UI design system story 3 (CAP-2): the standard panel's rectangles (pure, canvas units). vw, vh: the viewport; th: the
-- window's theme; size: the card's outer size { w, h } (nil: theme.panel's w x h); hasEyebrow: whether an eyebrow sits
-- above the title. parts (optional): { titleH = the title block's measured height (nil: estimated from the roles' sizes
-- at PANEL_LINE units per size unit), titleW = its measured width, tabs = whether the top bar shows (default true),
-- bannerH = the banner area's height (default 0), hintH = the footer's space (default theme.hints.height + gap) }.
-- The title block sits at (titleLeft, titleTop); the card is centred across, its top the title block's bottom plus
-- titleGap; on a short screen its height shrinks so its bottom stays bottomMargin above the viewport's (it never moves
-- up over the title), across it is clamped to the viewport less window.margin each side. The body is the card's inner
-- area under the top bar (tabBar + rule) and the banner, above the footer. Returns { title, card, body = { l, t, r, b },
-- clamped }.
SC.PANEL_LINE = 1.25
function SC._panelLayout(vw, vh, th, size, hasEyebrow, parts)
    parts = parts or {}
    local pt, ty, wt = th.panel, th.type, th.window
    local tl, tt = pt.titleLeft, pt.titleTop
    local th0 = parts.titleH
    if not th0 or th0 <= 0 then
        th0 = ty.windowTitle.size * SC.PANEL_LINE
        if hasEyebrow then th0 = th0 + ty.eyebrow.size * SC.PANEL_LINE + pt.eyebrowGap end
    end
    local title = { l = tl, t = tt, r = tl + math.max(parts.titleW or 0, 0), b = tt + th0 }
    local sw, sh = (size and size.w) or pt.w, (size and size.h) or pt.h
    local clamped = false
    local maxW = vw - 2 * wt.margin
    if maxW > 0 and sw > maxW then sw, clamped = maxW, true end
    local top = title.b + pt.titleGap
    local maxH = vh - top - pt.bottomMargin
    if sh > maxH then sh, clamped = math.max(maxH, 0), true end
    local cl = (vw - sw) / 2
    local card = { l = cl, t = top, r = cl + sw, b = top + sh }
    local pad = wt.padding
    local tabs = parts.tabs ~= false
    local hintH = parts.hintH or (th.hints.height + th.hints.gap)
    local bt = card.t + pad + (tabs and (pt.tabBar + pt.rule) or 0) + (parts.bannerH or 0)
    local bb = math.max(card.b - pad - hintH, bt)
    local body = { l = card.l + pad, t = bt, r = card.r - pad, b = bb }
    return { title = title, card = card, body = body, clamped = clamped }
end

-- The viewport in layout units (size / DPI scale), or nil.
local function viewportOf(w)
    local ok, vs, sc = pcall(function()
        local l = StaticFindObject(WLL)
        return l:GetViewportSize(w), l:GetViewportScale(w)
    end)
    sc = ok and tonumber(sc) or nil
    if not (ok and vs and sc and sc > 0) then return nil end
    local vw, vh = tonumber(vs.X), tonumber(vs.Y)
    if not (vw and vh) then return nil end
    return vw / sc, vh / sc
end

local function sizeOf(w)
    local ok, ds = pcall(function() return w:GetDesiredSize() end)
    if ok and ds then return tonumber(ds.X) or 0, tonumber(ds.Y) or 0 end
    return 0, 0
end

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end

-- UI design system story 3: whether a visible element of the window sits in its tabs or banner area.
local function areaShown(host, area)
    for _, el in ipairs(C.order) do
        if not el.removed and not el.panel and el.place.host == host and el.place.area == area and el.visible then return true end
    end
    return false
end
SC._areaShown = areaShown

-- UI design system story 3: a panel's card (refit's panel path; W, H: the body content's hug). The card keeps its outer
-- size (rec.size, else theme.panel's) at SC._panelLayout's place; the body (BodyBox) is the room left under the top bar
-- and the banner, above the footer; Inner is the body's width (less the scrollbar's while the content overflows) and
-- max(body, content) high, so the body scrolls only when the content is taller. Never the clip WARN.
local function refitPanel(rec, w, W, H)
    local th = C.themeOfWindow(rec)
    local wt = th.window
    local vw, vh = viewportOf(w)
    if not vw then vw, vh = 1920, 1080 end -- before the viewport is known: the design canvas (the tick fits it again)
    local host = C.windowHost(rec.id)
    local tabs, banner = areaShown(host, "tabs"), areaShown(host, "banner")
    local V = C.VIS
    -- the areas shown or collapsed first (only when that changes), so the measures below see them
    local visKey = tostring(tabs) .. "|" .. tostring(banner)
    if rec.areaVisKey ~= visKey then
        local okV, errV = pcall(function()
            C.count(); w.TabArea:SetVisibility(tabs and V.SelfHitTestInvisible or V.Collapsed)
            C.count(); w.TabRule:SetVisibility(tabs and V.HitTestInvisible or V.Collapsed)
            C.count(); w.BannerArea:SetVisibility(banner and V.SelfHitTestInvisible or V.Collapsed)
        end)
        if okV then rec.areaVisKey = visKey
        else C.warnOnce("panel areas", "window '%s': showing its panel areas failed (is %s's pak current?): %s", rec.id, C.NAME, firstLine(errV)) end
        pcall(function() C.count(); w:ForceLayoutPrepass() end)
    end
    local tw, thh = 0, 0
    if rec.titleHidden and rec.titleSize then
        tw, thh = rec.titleSize[1], rec.titleSize[2] -- UI design system story 4: collapsed under a window; the card stays
    else
        local okT, ds = pcall(function() return w.TitleBlock:GetDesiredSize() end)
        if okT and ds then tw, thh = tonumber(ds.X) or 0, tonumber(ds.Y) or 0 end
        if thh > 0 then rec.titleSize = { tw, thh } end
    end
    local bh = 0
    if banner then
        local okB, bs = pcall(function() return w.BannerArea:GetDesiredSize() end)
        bh = okB and bs and tonumber(bs.Y) or 0
    end
    local hintH = HI.heightOf(rec) + HL.heightOf(rec) -- story 50: the help line's slot sits above the bar
    local L = SC._panelLayout(vw, vh, th, rec.size, rec.eyebrow ~= nil, { titleH = thh, titleW = tw, tabs = tabs, bannerH = bh, hintH = hintH })
    local innerW = math.max(L.card.r - L.card.l - 2 * wt.padding, 0)
    local bodyH = math.max(L.body.b - L.body.t, 0)
    local overflow = H > bodyH + 0.5
    local contentW = overflow and math.max(innerW - th.scroll.thickness - th.space.xs, 0) or innerW
    -- content that fits: Inner a whole unit under the body (Slate rounds a fractional body to the pixel, and a body a
    -- fraction shorter than Inner scrolled by 1 and showed its bar)
    -- design language story 2 (CAP-16): an overflowing body ends in theme.zone.bodyPad of scroll padding, so its last row
    -- scrolls fully clear of the footer's divider (the body's rect already stops above every fixed zone)
    local ih = overflow and (H + th.zone.bodyPad) or math.max(math.floor(bodyH) - 1, 0)
    -- a short or narrow screen shrinks the card (SC._panelLayout): the panel's design, so no WARN; the body scrolls
    rec.card ={ w = contentW, h = ih, contentW = W, contentH = H, vw = vw, vh = vh, clamped = L.clamped, fixed = true, hintH = hintH,
        panel = true, bodyH = bodyH, innerW = innerW, overflow = overflow }
    rec.panelRects = L
    local key = string.format("panel|%.2f|%.2f|%.2f|%.2f|%.2f|%s|%s|%d|%s", contentW, ih, innerW, bodyH, L.card.t, tostring(tabs), tostring(banner), hintH, tostring(rec.helpLine == true))
    -- design language story 2: the footer's face and divider span the footer's space (hint bar and help line); the hint
    -- bar's own rule is the faint separator, drawn only under a help line. Its own key (this widget, the footer's space,
    -- the help line), apart from the sizing's: a failed pass is tried again on the next fit. An older pak without the
    -- widgets: one WARN, the rest holds.
    local okA, addr = pcall(function() return w:GetAddress() end)
    local zkey = string.format("%s|%d|%s", okA and tostring(addr) or "?", hintH, tostring(rec.helpLine == true))
    if zkey ~= rec.zoneKey then
        local okZ, errZ = pcall(function()
            C.count(); w.FooterBox:SetHeightOverride(hintH)
            C.count(); w.FooterBox:SetVisibility(hintH > 0 and V.HitTestInvisible or V.Collapsed)
            C.count(); w.HintRule:SetVisibility((rec.helpLine == true and hintH > 0) and V.HitTestInvisible or V.Collapsed)
        end)
        if okZ then rec.zoneKey = zkey
        else C.warnOnce("panel zones", "window '%s': drawing its zone faces failed (is %s's pak current?): %s", rec.id, C.NAME, firstLine(errZ)) end
    end
    if key == rec.cardKey then return end
    local ok, err = pcall(function()
        C.count(); w.Inner:SetWidthOverride(contentW)
        C.count(); w.Inner:SetHeightOverride(ih)
        C.count(); w.BodyBox:SetWidthOverride(innerW)
        C.count(); w:SetCardTop(L.card.t, bodyH)
        C.count(); w.HintBox:SetWidthOverride(innerW)
        HL.sized(rec, innerW)
    end)
    if ok then rec.cardKey = key
    else C.warnOnce("panel size", "window '%s': sizing its panel failed (is %s's pak current?): %s", rec.id, C.NAME, firstLine(err)) end
end

-- Sizes the card's inner area to the hug of the window's elements. prepass: lay the window out first (open, a change);
-- the tick reads the sizes Slate cached. Calls Inner only when the size changed.
local function refitBody(rec, prepass)
    local w = widgetOf(rec)
    if not w then return end
    if prepass then pcall(function() C.count(); w:ForceLayoutPrepass() end) end
    local host = C.windowHost(rec.id)
    local items = {}
    for _, el in ipairs(C.order) do
        if not el.removed and not el.panel and el.place.host == host and el.visible and (el.place.corner or el.place.absolute) then
            local ew = el.ref and C.deref(el.ref)
            if ew then
                local ww, hh = sizeOf(ew)
                if el.place.corner then
                    items[#items + 1] = { corner = el.place.corner, inset = el.place.insetUnits, gap = el.place.gapUnits, offset = el.place.offset, w = ww, h = hh, id = el.id }
                else
                    items[#items + 1] = { absolute = el.place.absolute, w = ww, h = hh, id = el.id }
                end
            end
        end
    end
    local wt = C.themeOfWindow(rec).window -- UI design system story 1
    local W, H = SC._hug(items, wt.stackGap)
    if rec.panelOn then return refitPanel(rec, w, W, H) end -- UI design system story 3: a panel scrolls, never clips
    local cw, ch, clamped = W, H, false
    local vw, vh = viewportOf(w)
    local pad, margin = wt.padding, wt.margin
    if rec.cardSpec then pad = math.max(rec.cardSpec.padX, rec.cardSpec.padY) end -- UI design system story 9
    local hintH = HI.heightOf(rec) + HL.heightOf(rec) -- core story 55: the key-hint bar under Inner (story 50: and the help line)
    if rec.size then
        -- Core story 55: a fixed card: Inner from the outer size, never from the content.
        local ow, oh
        cw, ch, clamped, ow, oh = SC._fixed(rec.size, vw, vh, pad, margin, hintH)
        if clamped then
            C.warnOnce("size:" .. rec.id, "window '%s': its size (%d x %d) is larger than the viewport allows; the card is clamped to %.0f x %.0f",
                rec.id, rec.size.w, rec.size.h, ow, oh)
        end
        if (W > cw + 0.5 or H > ch + 0.5) and not rec.clipWarned then
            rec.clipWarned = true
            local over = SC._overflowing(items, wt.stackGap, cw, ch)
            C.log.warn("window '%s': '%s' reaches past the card's inner box (%.0f x %.0f; the content needs %.0f x %.0f); what lies outside is clipped",
                rec.id, over and over.id or "?", cw, ch, W, H)
        end
    else
        if hintH > 0 then
            -- core story 55: the bar is as wide as the card; the card is at least as wide as the bar's items
            local okD, ds = pcall(function() return w.HintBox:GetDesiredSize() end)
            local bw = okD and ds and tonumber(ds.X) or 0
            if bw > W then W = bw end
        end
        if vw then
            cw, ch, clamped = SC._clamp(W, H + hintH, vw, vh, pad, margin)
            ch = math.max(ch - hintH, 0)
        end
        if clamped then
            C.warnOnce("card:" .. rec.id, "window '%s': its content (%.0f x %.0f) is larger than the viewport allows; the card is clamped to %.0f x %.0f",
                rec.id, W, H, cw + 2 * pad, ch + hintH + 2 * pad)
        end
    end
    rec.card = { w = cw, h = ch, contentW = W, contentH = H, vw = vw, vh = vh, clamped = clamped, fixed = rec.size ~= nil, hintH = hintH }
    local key = string.format("%.2fx%.2f|%s|%d", cw, ch, rec.size and "fixed" or "hug", hintH)
    if key == rec.cardKey then return end
    local ok, err = pcall(function()
        local inner = w.Inner
        C.count(); inner:SetWidthOverride(cw)
        C.count(); inner:SetHeightOverride(ch)
        HL.sized(rec, cw) -- story 50: the help line as wide as Inner
        if hintH > 0 then
            -- core story 55: a fixed card's bar is exactly Inner's width (wider items are cut); a hugging card's bar fills
            local hb = w.HintBox
            if rec.size then C.count(); hb:SetWidthOverride(cw) else C.count(); hb:ClearWidthOverride() end
        end
    end)
    if ok then rec.cardKey = key
    else C.warnOnce("card size", "window '%s': sizing its card failed (is %s's pak current?): %s", rec.id, C.NAME, firstLine(err)) end
end
local function refit(rec, prepass)
    local r = refitBody(rec, prepass)
    SC._enforceTop("refit") -- UI design system story 24
    return r
end
SC._refit = refit

-- The card's look: its window's theme (C.themeOfWindow: the player setting it opened with, its theme, the default):
-- the panel colour and padding (theme.window).
-- UI design system story 2 (G2): a theme whose window.material is on draws that material (nightmare: M_NN_WornPanel1)
-- as its brush[key] Box in the material's tint (SetCardBox), else the flat panel colour (SetCardSolid). A material that
-- can't be loaded: the flat card (assets.lua's one WARN); missed inside a hook: the flat card now and the material on
-- the next UI tick (cardLater). An old pak: SetBrushColor as before (X._setter's one WARN). rec.cardLook: "box" |
-- "solid" | "color".
local cardLater = {} -- window id -> rec: a card to style again on the next UI tick
local cardKeep = nil
local function cardSync()
    if next(cardLater) ~= nil then
        if not cardKeep then cardKeep = H._keep() end
    elseif cardKeep then
        local k = cardKeep
        cardKeep = nil
        H._release(k)
    end
end
-- Design language story 2 (CAP-16): the fixed zones' faces and rules from the theme: the tab bar's face (TabFace) and the
-- footer's face (FooterFace) in color.zone, the footer's divider (FooterRule) in color.divider, the hint bar's own rule
-- (HintRule, the separator under a help line) in color.separator, and the hint bar's inset from the face's edge. The tab
-- bar's own divider is TabRule (SetTabBar). An older pak without the widgets: X._setter's one WARN.
local function zoneLook(w, th)
    local z, d, sp = th.zone.face, th.color.divider, th.color.separator
    X._setter("zone faces", function()
        C.count(); w.TabFace:SetColorAndOpacity({ R = z.r, G = z.g, B = z.b, A = z.a })
        C.count(); w.FooterFace:SetColorAndOpacity({ R = z.r, G = z.g, B = z.b, A = z.a })
        C.count(); w.FooterRule:SetColorAndOpacity({ R = d.r, G = d.g, B = d.b, A = d.a })
        C.count(); w.HintRule:SetColorAndOpacity({ R = sp.r, G = sp.g, B = sp.b, A = sp.a })
        pcall(function() C.count(); w.HintRow.Slot:SetPadding({ Left = th.zone.hintPadX, Top = 0, Right = th.zone.hintPadX, Bottom = 0 }) end)
    end)
end
SC._zoneLook = zoneLook

-- UI design system story 3: a panel's title block (eyebrow and title in their roles: font, size, colour, case, tracking,
-- at theme.panel's titleLeft / titleTop), its top bar's height and rule, and its body's scrollbar (theme.scroll). A font
-- not cached inside a hook: the card is styled again on the next UI tick (cardLater). Returns false when it waits.
local function panelLook(w, rec, th)
    local pt, ty, col = th.panel, th.type, th.color
    local er, tr = ty.eyebrow, ty.windowTitle
    local function font(r)
        local f, why = A.get("font:" .. r.font)
        if not f and why ~= "uncached" then f = A.get("font:Engine") end
        return f, why
    end
    local ef, whyE = font(er)
    local tf, whyT = font(tr)
    if (not ef and whyE == "uncached") or (not tf and whyT == "uncached") then return false end
    local function text(v, r)
        if not v then return "" end
        local s = S.pick(v)
        if r.case == "upper" then s = s:upper() end
        return s
    end
    local et, tt = text(rec.eyebrow, er), text(rec.title, tr)
    local ec, tc = er.color, tr.color
    local gap = rec.eyebrow and pt.eyebrowGap or 0
    X._setter("SetTitleBlock", function()
        C.count(); w:SetTitleBlock(et, tt, ef, er.size, ec.r, ec.g, ec.b, ec.a, tf, tr.size, tc.r, tc.g, tc.b, tc.a, pt.titleLeft, pt.titleTop, gap)
    end)
    pcall(function() C.count(); w.Eyebrow:SetVisibility(rec.eyebrow and C.VIS.HitTestInvisible or C.VIS.Collapsed) end)
    rec.titleVis = nil -- story 24: SetTitleBlock showed it (the next check writes the state again)
    if rec.titleHidden then titleBlockShown(rec, w, false) end -- UI design system story 4: SetTitleBlock showed it
    -- tracking (Slate letter spacing): no setter takes it; the TextBlock's own SetFont
    for _, p in ipairs({ { w = "Eyebrow", r = er, f = ef }, { w = "Title", r = tr, f = tf } }) do
        if p.r.tracking ~= 0 and p.f then
            pcall(function() C.count(); w[p.w]:SetFont({ FontObject = p.f, Size = p.r.size, TypefaceFontName = FName("Default"), LetterSpacing = p.r.tracking }) end)
        end
    end
    local d = col.divider
    X._setter("SetTabBar", function() C.count(); w:SetTabBar(pt.tabBar, d.r, d.g, d.b, d.a, pt.rule) end)
    zoneLook(w, th)
    local s = th.scroll
    X._setter("SetScrollLook", function()
        local k, n, h, g, o = s.track, s.thumb, s.thumbHover, s.thumbDrag, s.outline
        C.count(); w:SetScrollLook(k.r, k.g, k.b, k.a, n.r, n.g, n.b, n.a, h.r, h.g, h.b, h.a, g.r, g.g, g.b, g.a,
            o.r, o.g, o.b, o.a, s.size, s.thickness, s.slotA)
    end)
    pcall(function() C.count(); w.Body:SetAlwaysShowScrollbar(false) end)
    return true
end

-- UI design system story 9: an internal window's own card (rec.cardSpec: the drop-down's open list, the confirm
-- dialog): { material (a theme.materials key drawn as the theme's brush[key] Box, or "none"), tint, fill, outline,
-- outlineW (SetCardFlat: a flat card in a frame), padX, padY }. A material that can't be had: the flat card (a miss
-- inside a hook: the material on the next UI tick). An old pak without SetCardFlat: SetCardSolid in the fill.
local function styleSpecCard(w, rec, th, cs)
    local done = false
    if cs.material and cs.material ~= "none" then
        local mat, why = A.get("mat:" .. cs.material)
        local b = th.brush[cs.material]
        if mat and b then
            local t = cs.tint
            done = X._setter("SetCardBox", function() C.count(); w:SetCardBox(mat, t.r, t.g, t.b, t.a, b.w, b.h, b.margin) end)
        elseif why == "uncached" then
            cardLater[rec.id] = rec
            cardSync()
        end
    end
    if not done then
        local f, o = cs.fill, cs.outline
        -- a spec drawn by its material alone (nightmare: fill and outline alpha 0): the theme's panel colour instead
        if f.a <= 0 then f = th.window.background end
        if not X._setter("SetCardFlat", function() C.count(); w:SetCardFlat(f.r, f.g, f.b, f.a, o.r, o.g, o.b, o.a, cs.outlineW) end) then
            X._setter("SetCardSolid", function() C.count(); w:SetCardSolid(f.r, f.g, f.b, f.a) end)
        end
    end
    rec.cardLook = done and "box" or "flat"
    C.count(); w.Card:SetPadding({ Left = cs.padX, Top = cs.padY, Right = cs.padX, Bottom = cs.padY })
end
-- UI design system story 9: an internal window's card placed at rec.at = { x, y } (viewport units; the drop-down's open
-- list under or above its control) instead of centred: Card's Root slot aligned top left (EHorizontalAlignment /
-- EVerticalAlignment 1) with that padding.
function SC._placeCard(rec, w)
    w = w or widgetOf(rec)
    if not (w and rec.at) then return false end
    local at = rec.at
    local ok, err = pcall(function()
        local sl = w.Card.Slot
        C.count(); sl:SetHorizontalAlignment(1)
        C.count(); sl:SetVerticalAlignment(1)
        C.count(); sl:SetPadding({ Left = at.x, Top = at.y, Right = 0, Bottom = 0 })
    end)
    if not ok then C.warnOnce("card place " .. rec.id, "window '%s': placing its card failed: %s", rec.id, firstLine(err)) end
    return ok
end

local styleCardBody
local function styleCard(w, rec)
    styleCardBody(w, rec)
    SC._enforceTop("card look") -- UI design system story 24: SetCardBox, SetCardSolid, SetPanelMode, panelLook ran
end
styleCardBody = function(w, rec)
    local th = C.themeOfWindow(rec)
    local wt = th.window
    local bg, pad = wt.background, wt.padding
    if rec.cardSpec then
        local okS, errS = pcall(styleSpecCard, w, rec, th, rec.cardSpec)
        if not okS then C.warnOnce("card look", "a window's card look failed (is %s's pak current?): %s", C.NAME, firstLine(errS)) end
        return
    end
    local ok, err = pcall(function()
        local card = w.Card
        local m, done = wt.material, false
        if m.on then
            local mat, why = A.get("mat:" .. m.key)
            local b = th.brush[m.key]
            if mat and b and b.on then
                local t = m.tint
                done = X._setter("SetCardBox", function() C.count(); w:SetCardBox(mat, t.r, t.g, t.b, t.a, b.w, b.h, b.margin) end)
                if done then rec.cardLook = "box" end
            elseif why == "uncached" then
                cardLater[rec.id] = rec
                cardSync()
            end
        end
        if not done then
            if X._setter("SetCardSolid", function() C.count(); w:SetCardSolid(bg.r, bg.g, bg.b, bg.a) end) then rec.cardLook = "solid"
            else
                C.count(); card:SetBrushColor({ R = bg.r, G = bg.g, B = bg.b, A = bg.a })
                rec.cardLook = "color"
            end
        end
        C.count(); card:SetPadding({ Left = pad, Top = pad, Right = pad, Bottom = pad })
        if rec.panelOn and not panelLook(w, rec, th) then -- UI design system story 3: a font missed inside a hook
            cardLater[rec.id] = rec
            cardSync()
        end
    end)
    if not ok then C.warnOnce("card look", "a window's card look failed (is %s's pak current?): %s", C.NAME, firstLine(err)) end
end
local function flushCards()
    if next(cardLater) == nil then cardSync() return nil end
    local recs = {}
    for id, rec in pairs(cardLater) do recs[#recs + 1] = rec; cardLater[id] = nil end
    for _, rec in ipairs(recs) do
        local w = rec.open and widgetOf(rec)
        if w then styleCard(w, rec) end
    end
    cardSync()
    return nil
end
H._host{ poll = function() end, dispatch = flushCards, reset = function() for k in pairs(cardLater) do cardLater[k] = nil end cardSync() end }
SC._flushCards = flushCards -- unit tests

-- ---------------------------------------------------------------- BACK (core story 27)

-- Core's BACK button: a button element "#close:<id>" on the window (ids of dependents' elements can't start with "#"),
-- created on the window's first open, first in the card's bottom-left corner (moved to the front of the creation
-- order). Its click goes through the button hook's internal path (B._internal) to a close with reason "close". Hidden
-- (no space) while the window is open with close = false. Its label is core's "back" string in the game's language.
local function ensureBack(rec)
    local id = F._backIdOf(rec)
    local el = C.els[id]
    if not el then
        local place = P.validate({ screen = rec.handle, corner = "bottom-left" })
        el = X._new("button", id, { label = S.core("back"), style = X.resolveStyle(nil, "button"), onClick = function() end,
            enabled = true, iconSize = { w = theme.iconSize, h = theme.iconSize }, dimmed = false, coreBack = true }, place)
        for i, e in ipairs(C.order) do if e == el then table.remove(C.order, i) break end end
        table.insert(C.order, 1, el)
    end
    el.label = S.core("back")
    el.visible = rec.close == true and not HI.showsBack(rec) -- core story 55: a hint bar's B BACK replaces it
    local wid = rec.id
    B._internal[id] = function() closeById(wid, "close") end
    B._ensureHook()
    return el
end

-- UI design system story 9: core's own windows' close callbacks (rec.onClosed(reason), taken off at the close), run once
-- the close and its focus hand-back are done (closeAndFocus, loseAll): a confirm's onConfirm / onCancel, a drop-down
-- list's change. Each under pcall (the callback reaches a dependent through C.callDependent itself).
local afterClose = {}
local function runAfterClose()
    local list = afterClose
    afterClose = {}
    for _, e in ipairs(list) do
        local ok, err = pcall(e.fn, e.reason)
        if not ok then C.warnOnce("after close " .. e.id, "window '%s': its close callback failed: %s", e.id, firstLine(err)) end
    end
end
SC._runAfterClose = runAfterClose
local function closeOne(rec, reason, event)
    if rec.onClosed then
        afterClose[#afterClose + 1] = { id = rec.id, fn = rec.onClosed, reason = reason }
        rec.onClosed = nil
    end
    if F.windowClosed then pcall(F.windowClosed, rec) end -- core story 38: a hold, a carry or a drag in it ends first
    local i = indexOf(rec.id)
    if i then table.remove(order, i) end
    X._detachHost(C.windowHost(rec.id))
    local w = widgetOf(rec)
    if w then pcall(C.call0, w, "RemoveFromParent") end
    if rec.ref then pcall(C.free, rec.ref) end
    pcall(HI.detach, rec) -- core story 55: the hint bar's widgets went with the window's
    pcall(HL.detach, rec) -- story 50: and the help line's
    rec.ref, rec.open = nil, false
    rec.cardKey, rec.dirty = nil, false -- the next open's widget is new: its card is sized again
    rec.areaVisKey = nil -- UI design system story 3: its panel areas too
    rec.topVis = nil -- UI design system story 24: the next open's widget has no recorded visibility
    rec.titleVis = nil
    rec.titleHidden, rec.titleSize = nil, nil -- UI design system story 4: the next open's title block is shown and measured again
    rec.lookId, rec.lookRowId = nil, nil -- core story 28: the focus look went with the widgets; nothing stays recorded
    if rec.returnRef then pcall(C.free, rec.returnRef) end -- core story 46: freed at every close (a hand-back took it first)
    rec.returnRef = nil
    removeOpenZ(rec.z)
    if isMatch(rec.over) then pcall(matchClosed) end -- core story 64: the cursor and input back with the last window
    if event == "lost" then T.lost = T.lost + 1 else T.closes = T.closes + 1 end
    if not rec.internal then dispatch(rec, { event = event or "closed", id = rec.id, reason = reason }) end -- core story 59: core's own windows aren't the dependent's
end

-- Closes a window and every window above it (top first, reason "parent"), then gives focus to the next window down,
-- else to the menu.
-- After a close: this mod's next window takes input; it takes focus only when it is the global top. With no window
-- open anywhere, the menu takes it; with another mod's window on top, that window's UI tick does.
-- Core story 46: closed (the window that closed) and ret (its returnTo handle, taken off the record before the close;
-- freed here): with no window open anywhere, a window over a game screen hands focus back (handBack). T.returned:
-- the outcome, nil when nothing was focused here.
local function focusAfterClose(closed, ret)
    local top = order[#order] and C.windows[order[#order]] or nil
    local returned = nil
    SC._enforceTop("close") -- UI design system story 24: this state's windows against the shared Z list
    if top and isGlobalTop(top) then focusWindow(top) returned = "window"
    elseif not top and #openZs() == 0 then
        if closed and isMatch(closed.over) then
            returned = "match" -- core story 64: no screen to hand back to; closeOne gave the cursor and input back
        elseif closed and closed.over then
            T.returned = nil
            local owned = ret
            ret = nil -- handBack frees it (now, or after its later frame)
            local ok, r = pcall(handBack, closed, owned)
            if ok then
                if r == nil then return end -- pending: the later frame sets T.returned
                returned = r
            else
                pcall(C.free, owned)
                C.warnOnce("over hand-back " .. closed.id, "window '%s': handing focus back failed: %s; focus went to the menu", closed.id, tostring(r):match("^[^\n]*"))
                focusBack(closed.over)
                returned = "menu"
            end
        else
            focusMenu()
            returned = "menu"
        end
    elseif #openZs() == 0 then focusMenu() returned = "menu" end
    if ret then pcall(C.free, ret) end
    T.returned = returned
end

-- Core story 46: closes rec (closeOne) and runs focusAfterClose with its returnTo handle, which closeOne would free.
local function closeAndFocus(rec, reason, event)
    local ret = rec.returnRef
    rec.returnRef = nil
    local ok, err = pcall(closeOne, rec, reason, event)
    if not ok then
        if ret then pcall(C.free, ret) end
        runAfterClose()
        SC._enforceTop("close failed")
        error(err, 0)
    end
    focusAfterClose(rec, ret)
    runAfterClose() -- UI design system story 9
end

local function closeRec(rec, reason)
    local idx = indexOf(rec.id)
    if not idx then return end
    for i = #order, idx + 1, -1 do
        local above = C.windows[order[i]]
        if above then closeOne(above, "parent") end
    end
    closeAndFocus(rec, reason)
end
closeById = function(id, reason)
    local rec = C.windows[id]
    if rec and rec.open then closeRec(rec, reason) end
end

-- Every window lost with the menu (top first).
local function loseAll(reason)
    for i = #order, 1, -1 do
        local rec = C.windows[order[i]]
        if rec then closeOne(rec, reason, "lost") end
    end
    order = {}
    runAfterClose() -- UI design system story 9
    SC._enforceTop("lost")
end

-- Whether rec is the top window across every dependent (the largest open Z).
isGlobalTop = function(rec)
    if not (rec and rec.open and rec.z) then return false end
    local z = topZ()
    return z == nil or rec.z >= z
end

-- UI design system story 24 (2026-11-29): only the top window across every mod's windows takes input, always. One check,
-- run after anything that touches a window's widgets (open, every close, a live retheme, a re-fit, an element change,
-- panel mode, a host change) and on the UI tick as a backstop: every open window of this state is Visible when it is
-- the global top (the largest Z in the shared registry) and HitTestInvisible otherwise, read from the real widget and
-- written only on a mismatch; a lower window that holds a focus look loses it; when a window had to be put right, the
-- global top takes focus if focus is elsewhere. A window found changed by something else (not by this module) is
-- repaired with one WARN naming the window and the path (reason) that was running. Another state's windows are never
-- touched: each state keeps its own against the one shared Z list. Idempotent, cheap (at most SC.MAX_OPEN windows,
-- one read each), game thread only, never raises. onlyId: just that window (an element change in it).
local enforcing = false
local function enforceBody(reason, onlyId)
    local ids = {}
    for i, id in ipairs(order) do ids[i] = id end
    local zTop = topZ()
    local fixed, topRec = false, nil
    for _, id in ipairs(ids) do
        local rec = C.windows[id]
        if rec and rec.open and rec.ref and (onlyId == nil or onlyId == id) then
            local isTop = rec.z ~= nil and (zTop == nil or rec.z >= zTop)
            local wrote, drifted = setTop(rec, isTop)
            if wrote and drifted then
                fixed = true
                C.warnOnce("top drift " .. id .. " " .. reason,
                    "window '%s': it was %s when it should be %s (only the top window takes input); put right (path: %s)", id,
                    isTop and "not taking input" or "taking input under the window above it", isTop and "taking it" or "off", reason)
            end
            if isTop then topRec = rec
            elseif rec.lookId or rec.lookRowId then
                -- core story 28: a covered window doesn't show focus
                local okB, errB = pcall(F.blur, rec)
                if not okB then C.warnOnce("focus blur", "window '%s': clearing its focus look failed: %s", id, tostring(errB):match("^[^\n]*")) end
            end
        end
    end
    if fixed and topRec then
        local w = widgetOf(topRec)
        if w and not focusedIn(w) then focusWindow(topRec) end
    end
end
function SC._enforceTop(reason, onlyId)
    if enforcing or C.offGameThread() then return end
    enforcing = true
    local ok, err = pcall(enforceBody, tostring(reason), onlyId)
    enforcing = false
    if not ok then C.warnOnce("top enforce " .. tostring(reason), "keeping input on the top window failed (%s): %s", tostring(reason), tostring(err):match("^[^\n]*")) end
end
local function enforceTop(reason, onlyId) SC._enforceTop(reason, onlyId) end
C.topGuard = function(host, reason) -- the one hook elements call (text.lua's hostChanged): that window's check
    if type(host) == "string" and host:sub(1, 7) == "screen#" then enforceTop(reason or "element change", host:sub(8)) end
end

-- UI design system story 11 (CAP-8, 2026-11-28): an open window follows the Theme setting live. Its card, every element
-- and its key-hint bar are drawn again in the theme the setting (or, on Auto, the window's own) now gives; core's own
-- popups (exact) keep the theme they opened in. Never raises.
function SC._rethemeWindow(rec, now)
    local w = widgetOf(rec)
    if not w then return false end
    rec.forcedTheme = now
    pcall(A.preloadThemes) -- UI design system story 28: the new theme's fonts and sounds are cached before it draws
    local host = C.windowHost(rec.id)
    pcall(styleCard, w, rec)
    local n = 0
    for _, el in ipairs(C.order) do
        if not el.removed and el.place and C.hostOf(el) == host then
            local ok, err = pcall(X._rethemeEl, el)
            if ok then n = n + 1 else C.warnOnce("retheme " .. tostring(el.id), "window '%s': drawing '%s' in the new theme failed: %s", rec.id, tostring(el.id), firstLine(err)) end
        end
    end
    pcall(HL.retheme, rec) -- story 50
    pcall(HI.retheme, rec)
    rec.cardKey = nil -- the card is fitted again
    rec.dirty = true
    pcall(X._hostChanged, host)
    T.rethemed = (T.rethemed or 0) + 1
    SC._enforceTop("retheme")
    return true, n
end
function SC._liveTheme()
    local now = C.playerTheme()
    for _, id in ipairs(order) do
        local rec = C.windows[id]
        if rec and rec.open and not rec.exact and rec.forcedTheme ~= now then
            local ok, err = pcall(SC._rethemeWindow, rec, now)
            if not ok then C.warnOnce("retheme window " .. id, "window '%s': following the Theme setting failed: %s", id, firstLine(err)) end
        end
    end
    SC._enforceTop("live theme") -- UI design system story 24
end
local watchingMenu = false
-- The window tick (500 ms, on the game thread), run by the menu's ticker for windows over the title menu and, core story
-- 62, by a menuless game screen's ticker (G._ticker) for windows over that screen (ensureTick).
local function windowTick()
    SC._liveTheme() -- story 11: the Theme setting changed while a window is open
    pcall(F.thaw) -- story 25: a list whose window is on top again hears its catch-up onFocus
    if #order > 0 then -- UI design system story 3: a driver's audit request (<core>.ui.audit) for this state's windows
        local okA, errA = pcall(D.auditPoll, "windows")
        if not okA then C.warnOnce("audit poll", "reading the audit request failed: %s", firstLine(errA)) end
        local okD, errD = pcall(D.devicePoll, "windows") -- UI design system story 39: a driver's device request
        if not okD then C.warnOnce("device poll", "reading the device request failed: %s", firstLine(errD)) end
    end
    for i = #order, 1, -1 do
        local rec = C.windows[order[i]]
        if rec then
            local w = widgetOf(rec)
            if w then
                X._tickHost(C.windowHost(rec.id), w)
                if rec.dismiss and SC._ensureBackdropHook then pcall(SC._ensureBackdropHook) end -- core story 55
                local okH, errH = pcall(HI.tick, rec) -- core story 55: a pending bar, the device read again
                if not okH then C.warnOnce("hint tick", "window '%s': its hint bar's tick failed: %s", rec.id, tostring(errH):match("^[^\n]*")) end
                pcall(HL.tick, rec) -- story 50: the help line's font
                if rec.dirty then pcall(flushWindow, rec) end -- a deferred re-fit that never ran
                local okR, errR = pcall(refit, rec, false)
                if not okR then C.warnOnce("refit tick", "window '%s': re-fitting its card failed: %s", rec.id, tostring(errR):match("^[^\n]*")) end
                if i == #order and isGlobalTop(rec) then
                    local okF, errF = pcall(F.tick, rec, w)
                    if not okF then C.warnOnce("focus tick", "window '%s': its focus tick failed: %s", rec.id, tostring(errF):match("^[^\n]*")) end
                elseif i == #order and (rec.lookId or rec.lookRowId) then
                    -- core story 28: another mod's window covers this one: no focus look here until it is back
                    local okB, errB = pcall(F.blur, rec)
                    if not okB then C.warnOnce("focus blur", "window '%s': clearing its focus look failed: %s", rec.id, tostring(errB):match("^[^\n]*")) end
                end
            else
                closeAndFocus(rec, "its widget is gone", "lost")
            end
        end
    end
    SC._enforceTop("tick") -- UI design system story 24: the backstop
end
local function ensureMenu()
    if watchingMenu then return end
    watchingMenu = true
    M._watch(function(_, info)
        if info.event == "lost" then
            loseAll("the menu is gone (" .. tostring(info.reason) .. ")")
            setOpenZs({}) -- every dependent's windows go with the menu: a z left by a Lua state that went away goes too
        end
    end)
    -- A window widget that is gone while open (another mod removed it): lost.
    M._ticker(windowTick)
end
-- Core story 62: a window over a menuless game screen (the pause menu) has no title menu to tick it: the screen's own
-- ticker does, one per screen and Lua state, on the poll's ticks while the screen is open.
local tickingOver = {}
local function ensureTick(host)
    if tickingOver[host] then return end
    local ok, err = pcall(G._ticker, host, function() windowTick() end)
    if ok then tickingOver[host] = true -- only on success: a later open tries again
    else C.warnOnce("over tick " .. host, "ticking the windows over the %s screen failed: %s; they won't tick until a later open succeeds", host, tostring(err):match("^[^\n]*")) end
end

-- Core story 62: the pause menu's Construct focuses RESUME 0.2 s after it is built (and sets UI-only input), which can land
-- after a window opened from the first `opened`; while the window is still the top one it takes keyboard focus back at 250 ms
-- and 700 ms (the 500 ms UI tick would leave a gap in which Escape closes the pause menu instead of the window).
local GUARD_MS = { 250, 700 }
local function guardFocus(rec)
    local sched = ExecuteInGameThreadWithDelay
    if type(sched) ~= "function" or C.offGameThread() then return end
    local id, z = rec.id, rec.z
    for _, ms in ipairs(GUARD_MS) do
        pcall(sched, ms, function()
            local cur = C.windows[id]
            if not (cur and cur.open and cur.z == z and order[#order] == id and isGlobalTop(cur)) then return end
            local w = widgetOf(cur)
            if w and not focusedIn(w) then focusWindow(cur) end
        end)
    end
end

-- Core story 46: one internal watcher per game screen and Lua state, added at the first open over it. The screen's
-- closed or lost closes this mod's windows over it, lowest first (closeRec: those above go with reason "parent" too),
-- reason "parent". A lost while the menu itself is gone is left to the menu's loss (event lost, as before).
local overWatched = {}
local function closeOver(host, info)
    if info.event ~= "closed" and info.event ~= "lost" then return end
    if info.event == "lost" and not menuless(host) and not M._poll() then return end
    local list = {}
    for _, id in ipairs(order) do list[#list + 1] = id end
    for _, id in ipairs(list) do
        local rec = C.windows[id]
        if rec and rec.open and rec.over == host then
            local ok, err = pcall(closeRec, rec, "parent")
            if not ok then
                C.warnOnce("over close " .. id, "window '%s': closing it with the %s screen failed: %s", id, host, tostring(err):match("^[^\n]*"))
                if rec.open then pcall(closeOne, rec, "parent") end -- never left half-closed
            end
        end
    end
end
-- Core story 64: a window over the match closes with reason "parent" at a map change, and core touches neither the input
-- mode nor the cursor (the game set them for the new map). Two sources, one effect: a LoadMap post-hook (one per Lua
-- state) and, as a backstop, the match tick (the controller's world changed, the controller is gone, or a title-screen
-- menu is up).
local function closeMatchWindows()
    if matchState and matchState.ref then pcall(C.free, matchState.ref) end
    matchState = nil
    setSharedMatch(nil)
    dropPc()
    local list = {}
    for _, id in ipairs(order) do
        local rec = C.windows[id]
        if rec and rec.open and isMatch(rec.over) then list[#list + 1] = rec end
    end
    for _, rec in ipairs(list) do
        if rec.open then
            local ok, err = pcall(closeRec, rec, "parent")
            if not ok then
                C.warnOnce("match close " .. rec.id, "window '%s': closing it with the map change failed: %s", rec.id, tostring(err):match("^[^\n]*"))
                if rec.open then pcall(closeOne, rec, "parent") end -- never left half-closed
            end
        end
    end
    return #list
end
SC._closeMatchWindows = closeMatchWindows
local matchHooked, tickingMatch = false, false
local function ensureMatchHook()
    if matchHooked or M._inHook or C.inDispatch > 0 then return end -- not inside a hook or a callback: the tick covers it
    if type(RegisterLoadMapPostHook) ~= "function" then return end
    local ok, err = pcall(RegisterLoadMapPostHook, function()
        local okC, errC = pcall(closeMatchWindows)
        if not okC then C.warnOnce("match loadmap", "closing the windows over the match at a map change failed: %s", tostring(errC):match("^[^\n]*")) end
    end)
    if ok then matchHooked = true
    else C.warnOnce("match hook", "RegisterLoadMapPostHook failed (%s); windows over the match close with a map change on the next tick", tostring(err):match("^[^\n]*")) end
end
-- The match tick: ends (true) when no window over the match is open here.
local function matchTick()
    if not hasMatchWindow() then tickingMatch = false return true end
    local pc = SC._localPc()
    local now = pc and worldNameOf(pc) or nil
    -- the controller the windows opened under is gone (a reload of the same map keeps the world's name), or the world changed
    local same = true
    if matchState and matchState.ref then
        local okD, old = pcall(C.deref, matchState.ref)
        same = okD and old ~= nil and C.alive(old)
    end
    if M._poll() or not now or not same or (matchState and matchState.world ~= now) then
        closeMatchWindows()
        tickingMatch = false
        return true
    end
    windowTick()
    return false
end
SC._matchTick = matchTick
local function ensureMatchTick()
    if tickingMatch then return end
    if type(LoopInGameThreadWithDelay) ~= "function" then return end
    local ok, err = pcall(LoopInGameThreadWithDelay, 500, function()
        local okT, r = pcall(matchTick)
        if not okT then
            C.warnOnce("match tick", "the tick of the windows over the match failed: %s", tostring(r):match("^[^\n]*"))
            local okH, has = pcall(hasMatchWindow)
            if not (okH and has) then tickingMatch = false return true end
            return false
        end
        return r == true
    end)
    if ok then tickingMatch = true
    else C.warnOnce("match tick start", "ticking the windows over the match failed: %s; they won't tick until a later open succeeds", tostring(err):match("^[^\n]*")) end
end

local function ensureOver(host)
    if overWatched[host] then return end
    local ok, err = pcall(G._watch, host, function(_, info)
        local okC, errC = pcall(closeOver, host, info)
        if not okC then C.warnOnce("over watch " .. host, "closing the windows over the %s screen failed: %s", host, tostring(errC):match("^[^\n]*")) end
    end)
    if ok then overWatched[host] = true
    else C.warnOnce("over watch add " .. host, "watching the %s screen failed: %s; windows over it won't close with it until a later open succeeds", host, tostring(err):match("^[^\n]*")) end
end

-- ---------------------------------------------------------------- core story 55: the backdrop click (dismiss = "outside")

-- The post-hook on <Core>_OnBackdrop (WBP_<Core>Screen's OnMouseButtonDown, a left press outside the card). Silent for
-- another mod's window, a stale widget, a closed window, a window without dismiss and a window that isn't the top one.
-- Else: the click is the mouse's; a typing text box of the window commits; the window closes with reason "close"
-- (BACK's path); BackdropHandled tells the Blueprint the click was used.
local BD = { hooked = false, tries = 0 }
local function backdropBody(ctx)
    if C.offGameThread() then T.backdropIgnored = T.backdropIgnored + 1 return end
    local w = ctx:get()
    if not C.valid(w) then T.backdropIgnored = T.backdropIgnored + 1 return end
    local okT, tag = pcall(function() return w.CoreTag:ToString() end)
    if not (okT and type(tag) == "string") then T.backdropIgnored = T.backdropIgnored + 1 return end
    local mine = C.LOWER .. ":" .. C.modTag .. ":#screen:"
    if tag:sub(1, #mine) ~= mine then T.backdropIgnored = T.backdropIgnored + 1 return end -- another mod's window
    local rec = C.windows[tag:sub(#mine + 1)]
    if not (rec and rec.open) then T.backdropIgnored = T.backdropIgnored + 1 return end
    local live = widgetOf(rec)
    if not live or live:GetAddress() ~= w:GetAddress() then T.backdropIgnored = T.backdropIgnored + 1 return end
    if rec.dismiss ~= "outside" or rec.close ~= true then return end -- the backdrop swallows the click, as before
    if order[#order] ~= rec.id or not isGlobalTop(rec) then T.backdropIgnored = T.backdropIgnored + 1 return end
    C.clickInput("#backdrop:" .. rec.id) -- the mouse's input
    local okC, errC = pcall(F.commitTyping, rec)
    if not okC then C.warnOnce("backdrop commit", "window '%s': committing its text box before the close failed: %s", rec.id, tostring(errC):match("^[^\n]*")) end
    T.dismissed = T.dismissed + 1
    closeById(rec.id, "close")
    local okH, errH = pcall(function() w.BackdropHandled = true end)
    if not okH then C.warnOnce("backdrop handled", "window backdrop: setting BackdropHandled failed: %s", tostring(errH):match("^[^\n]*")) end
end
local function onBackdrop(ctx)
    local ok, err = pcall(backdropBody, ctx)
    if not ok then C.warnOnce("backdrop dispatch", "window backdrop click handling failed: %s (further failures not logged)", tostring(err):match("^[^\n]*")) end
end
SC._onBackdrop = onBackdrop
-- Once per Lua state, from outside any hook, once a window was opened with dismiss and the window class is loaded.
local function ensureBackdropHook()
    if BD.hooked or X._inHook() then return end
    if not X._classOf("screen") then return end
    BD.tries = BD.tries + 1
    local ok, err = pcall(RegisterHook, C.BACKDROP_FN, onBackdrop)
    BD.hooked = true -- once only (a retry could double the hook)
    if ok then C.log.info("ui window backdrop hook registered on %s", C.BACKDROP_FN)
    else C.warnOnce("backdrop hook", "windows: RegisterHook(%s) failed (is %s's pak current?): %s; a click outside a popup doesn't close it", C.BACKDROP_FN, C.NAME, tostring(err):match("^[^\n]*")) end
end
SC._ensureBackdropHook = ensureBackdropHook

-- Core story 75: the click that opens a list runs inside a hook, where no hook can be registered and nothing is loaded,
-- so the first list of a state couldn't be closed by a click outside until the next UI tick. From that tick instead,
-- outside any hook, as soon as an element that opens a list (a drop-down, a game choice list) or can open a confirm (any
-- element with a callback: OPENERS; a title menu entry is not in C.order) exists: the backdrop hook, and each theme's confirm card material. WARM.done: nothing left to do
-- or to try (WARM_TRIES UI ticks for what can't be loaded).
local WARM, WARM_TRIES = { done = false, tries = 0 }, 20
local OPENERS = { dropdown = true, button = true, checkbox = true, choice = true, row = true, slider = true, textbox = true,
    notice = true, filterline = true }
local function warmUp()
    if WARM.done or X._inHook() or A.hooked() then return end
    local found = false
    for _, el in ipairs(C.order) do
        if OPENERS[el.kind] and not el.removed then found = true break end
    end
    if not found then return end
    WARM.tries = WARM.tries + 1
    ensureBackdropHook()
    local pending = not BD.hooked
    for _, th in pairs(theme.themes) do
        local m = th.confirm.material
        if m ~= "none" and not A.get("mat:" .. m) then pending = true end
    end
    WARM.done = not pending or WARM.tries >= WARM_TRIES
end
H._host{ poll = function() end, reset = function() end, dispatch = function() warmUp() return nil end }
-- unit tests and scenario drivers only
function SC._backdropHooked() return BD.hooked end
function SC._resetBackdrop() BD.hooked, BD.tries, WARM.done, WARM.tries = false, 0, false, 0 end

local function newHandle(id)
    return setmetatable({}, {
        __index = { id = id },
        __newindex = function() error(C.UI .. ".screen: window handles are read-only", 2) end,
        __metatable = "window handle",
        __tostring = function() return "window '" .. id .. "'" end,
    })
end

local OPEN_KEYS = { id = true, close = true, actions = true, over = true, returnTo = true, size = true, dismiss = true,
    theme = true, -- UI design system story 1
    helpLine = true, -- UI design system story 50
    title = true, eyebrow = true } -- UI design system story 3: the standard panel
local SIZE_W, SIZE_H = { 320, 3840 }, { 240, 2160 } -- core story 55: the card's outer size, canvas units
-- UI-18; UI design system story 38: the keyboard map's search (Ctrl+F), details (F2) and fulltext (F1)
local ACTION_KEYS = { x = true, y = true, lb = true, rb = true, resetRow = true, resetTab = true, search = true, details = true, fulltext = true }

-- UI-18: actions -> a copy (only the four keys, each a function), or nil. Raises.
local function validActions(v, pre)
    if v == nil then return nil end
    if type(v) ~= "table" then C.fail("%s: actions must be a table { x = fn, y = fn, lb = fn, rb = fn, resetRow = fn, resetTab = fn, search = fn, details = fn, fulltext = fn } or nil, got %s", pre, C.describe(v)) end
    local out = {}
    for k, f in pairs(v) do
        if type(k) ~= "string" or not ACTION_KEYS[k] then C.fail("%s: unknown action %s (valid: details, fulltext, lb, rb, resetRow, resetTab, search, x, y)", pre, C.describe(k)) end
        if type(f) ~= "function" then C.fail("%s: actions.%s must be a function, got %s", pre, k, C.describe(f)) end
        out[k] = f
    end
    return out
end

-- Core story 55: size -> { w, h } (integers in range) or nil. Raises.
local function validSize(v, pre)
    if v == nil then return nil end
    if type(v) ~= "table" then C.fail("%s: size must be a table { w = %d..%d, h = %d..%d } or nil, got %s", pre, SIZE_W[1], SIZE_W[2], SIZE_H[1], SIZE_H[2], C.describe(v)) end
    for k in pairs(v) do
        if k ~= "w" and k ~= "h" then C.fail("%s: unknown key %s in size (valid: h, w)", pre, C.describe(k)) end
    end
    if math.type(v.w) ~= "integer" or v.w < SIZE_W[1] or v.w > SIZE_W[2] then
        C.fail("%s: size.w must be an integer from %d to %d, got %s", pre, SIZE_W[1], SIZE_W[2], C.describe(v.w))
    end
    if math.type(v.h) ~= "integer" or v.h < SIZE_H[1] or v.h > SIZE_H[2] then
        C.fail("%s: size.h must be an integer from %d to %d, got %s", pre, SIZE_H[1], SIZE_H[2], C.describe(v.h))
    end
    return { w = v.w, h = v.h }
end
-- Core story 55: dismiss -> "outside" or nil; it needs close = true. Raises.
local function validDismiss(v, close, pre)
    if v == nil then return nil end
    if v ~= "outside" then C.fail("%s: dismiss must be 'outside' or nil, got %s", pre, C.describe(v)) end
    if close == false then C.fail("%s: dismiss = 'outside' needs close = true (a click outside closes the window as BACK does)", pre) end
    return v
end

-- Core story 46: over -> a game screen name or nil; returnTo checked (a widget, live now; the handle is freed again:
-- a fresh open takes its own). Raises.
local function validOver(v, pre)
    if v == nil then return nil end
    if not (C.gameScreen(v) or isMatch(v)) then -- core story 64: "match" too (a window over the HUD, not a game screen)
        C.fail("%s: over must be a game screen name or nil (valid: %s), got %s", pre, C.OVER_NAMES, C.describe(v))
    end
    return v
end
local function checkReturnTo(v, over, pre)
    if v == nil then return end
    if over == nil then C.fail("%s: returnTo needs over (a window over a game screen)", pre) end
    if not C.isUObject(v) then C.fail("%s: returnTo must be a widget or nil, got %s", pre, C.describe(v)) end
    local ok, h = pcall(C.ref, v)
    if not ok or h == nil then C.fail("%s: returnTo is not a live object", pre) end
    pcall(C.free, h)
    if not isA(v, WIDGET_CLASS) then C.fail("%s: returnTo is not a widget", pre) end
end

---Opens a full-screen window over the title-screen menu, or over a game screen (core.ui.screen.open), or returns the handle of one already open.
---@param opts Nucleus.Ui.ScreenOpenOpts
---@param ... any ignored; extra arguments raise
---@return table window the window handle (for close, isOpen, place = { screen = window })
---@since 0.7.0
function SC.open(opts, ...)
    C.enter("screen.open")
    local pre = C.UI .. ".screen.open"
    if type(opts) ~= "table" then C.fail("%s: expected a table { id = ..., close = ... }, got %s", pre, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", pre, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not OPEN_KEYS[k] then C.fail("%s: unknown key %s (valid: actions, close, dismiss, eyebrow, helpLine, id, over, returnTo, size, theme, title)", pre, C.describe(k)) end
    end
    local id = X._validId(opts.id, "screen.open")
    local helpLine = HL.validFlag(opts.helpLine, pre, "helpLine") -- UI design system story 50
    if opts.close ~= nil and type(opts.close) ~= "boolean" then C.fail("%s: close must be a boolean or nil, got %s", pre, C.describe(opts.close)) end
    local actions = validActions(opts.actions, pre)
    local size = validSize(opts.size, pre) -- core story 55
    local dismiss = validDismiss(opts.dismiss, opts.close, pre)
    local themeName = opts.theme ~= nil and X._validTheme(opts.theme, pre) or nil -- UI design system story 1
    -- UI design system story 3: title makes the window a standard panel; eyebrow (above the title) needs it
    if opts.eyebrow ~= nil and opts.title == nil then C.fail("%s: eyebrow needs title (the eyebrow sits above a panel's title)", pre) end
    local title = opts.title ~= nil and S.validateText(opts.title, pre, "title") or nil
    local eyebrow = opts.eyebrow ~= nil and S.validateText(opts.eyebrow, pre, "eyebrow") or nil
    if actions and (actions.lb or actions.rb) then
        local bar = TABS.keyedAny(C.windowHost(id)) -- shown or hidden (a hidden one shown later would take LB/RB)
        if bar then C.fail("%s: actions.lb and actions.rb can't be used while window '%s' has a keyed tab bar '%s' (tabs.setKeys(h, false) first)", pre, id, bar.id) end
    end
    if actions and actions.x then -- core story 59: X opens a reset bar's confirm
        local bar = TABS.resetAny(C.windowHost(id))
        if bar then C.fail("%s: actions.x can't be used while window '%s' has a tab bar with onReset '%s' (X opens its reset confirm)", pre, id, bar.id) end
    end
    local over = validOver(opts.over, pre) -- core story 46
    checkReturnTo(opts.returnTo, over, pre)
    return SC._openWindow(id, { close = opts.close, actions = actions, size = size, dismiss = dismiss, over = over, returnTo = opts.returnTo,
        theme = themeName, title = title, eyebrow = eyebrow, helpLine = helpLine }, pre)
end

-- Core story 59: a window's record, made at its first open (or by core's own windows before it).
local function recFor(id)
    local rec = C.windows[id]
    if not rec then
        rec = { id = id, handle = newHandle(id), open = false }
        C.windows[id] = rec
        C.windowOf[rec.handle] = rec
    end
    return rec
end

-- The open itself, for a validated o = { close, actions, size, dismiss, over, returnTo, internal } (core story 59:
-- internal, core's own window, has no BACK button and doesn't count against the dependent's window ids).
function SC._openWindow(id, o, pre)
    local actions, size, dismiss, over = o.actions, o.size, o.dismiss, o.over
    if M._inHook then C.fail("%s: called inside the menu's Construct", pre) end
    ensureMenu()
    -- Core story 62: over a menuless game screen (the pause menu) the base is that screen and no title menu is needed
    local mm
    if isMatch(over) then
        -- Core story 64: the lobby and a match: no title-screen menu, a live local player controller
        if M._poll() then mm = nil else mm = SC._localPc() end
        if not mm then
            C.fail("%s: the match is not open (a window over it opens only in the lobby or in a match: no title-screen menu, a local player)", pre)
        end
    elseif menuless(over) then
        mm = G._poll(over)
        if not mm then C.fail("%s: the %s screen is not open (a window over it opens only while it is)", pre, over) end
    else
        mm = M._poll()
        if not mm then C.fail("%s: the title-screen menu is not open (windows open only over it)", pre) end
        if over and not G._poll(over) then
            C.fail("%s: the %s screen is not open (a window over it opens only while it is)", pre, over)
        end
    end
    local rec = C.windows[id]
    if rec and rec.open then
        if widgetOf(rec) then rec.actions = actions return rec.handle end -- UI-18: each open sets or replaces them
        closeOne(rec, "its widget is gone", "lost") -- before the UI tick saw it: its z and its place in the order go
        runAfterClose() -- UI design system story 9
    end
    -- Core story 37: inside a control's callback the class comes from the cache only (the UI tick reloads it while
    -- this mod has elements on the game's hosts); checked before any record or BACK button is made.
    local cls = X._classOf("screen")
    if not cls and C.inDispatch > 0 then
        C.fail("%s: %s is not loaded yet and can't be loaded inside a control's callback (onClick, onChange); call screen.open again after the callback returns (for example on the next UI tick)", pre, C.SCREEN_CLASS)
    end
    if #order >= SC.MAX_OPEN then C.fail("%s: this mod already has %d windows open (at most %d)", pre, #order, SC.MAX_OPEN) end
    if not rec and not o.internal then
        local n = 0
        for _, r in pairs(C.windows) do if not r.internal then n = n + 1 end end
        if n >= SC.MAX_IDS then C.fail("%s: this mod already has %d window ids (at most %d)", pre, n, SC.MAX_IDS) end
    end
    rec = recFor(id)
    rec.internal = o.internal == true or nil -- core story 59
    rec.close = o.close ~= false
    rec.actions = actions -- UI-18
    rec.size, rec.dismiss, rec.clipWarned = size, dismiss, false -- core story 55 (a fresh open)
    rec.preferFocus = o.internal and o.focus or nil -- UI design system story 9: the element a popup's open focuses
    -- UI design system story 1: its theme (nil: the default) and the player's Theme setting (CAP-8), read now: a change
    -- applies when a window next opens; an open window keeps its look
    rec.theme, rec.forcedTheme = o.theme, C.playerTheme()
    -- UI design system story 9: core's own popups open in exactly the theme they were given (a drop-down's list in its
    -- control's theme, a confirm in its screen's), never the setting read again now
    if o.internal and o.exactTheme then rec.theme, rec.forcedTheme = o.exactTheme, nil end
    rec.exact = (o.internal and o.exactTheme) and true or nil -- story 11: such a window never follows the setting
    -- UI design system story 3: a fresh open with a title is a panel (its default footer: BACK alone, when close)
    rec.title, rec.eyebrow, rec.panelOn = o.title, o.eyebrow, false
    rec.helpLine, rec.helpW = o.helpLine == true, nil -- UI design system story 50 (a fresh open)
    pcall(HI.panelDefault, rec)
    if not o.internal then
        local okB, errB = pcall(ensureBack, rec) -- pending until the window is live below: attached with the rest
        if not okB then C.warnOnce("back button", "window '%s': its BACK button failed: %s", id, tostring(errB):match("^[^\n]*")) end
    end
    if not cls then C.fail("%s: %s is not loaded (is Content/Paks/LogicMods/%s.pak installed?)", pre, C.SCREEN_CLASS, C.NAME) end
    A.ensureLoadMapHook()
    A.preloadThemes() -- UI design system story 28: fonts and sounds cached before the window's first draw (no-op in a hook)
    local w = wbl():Create(mm, cls, ownerOf(mm))
    if not C.valid(w) then C.fail("%s: creating %s failed", pre, C.SCREEN_SHORT) end
    pcall(function() w:SetTag(C.LOWER .. ":" .. C.modTag .. ":#screen:" .. id) end)
    pcall(function() w:SetIsFocusable(true) end)
    if rec.title then -- UI design system story 3: Inner into the scrolling body (an old pak: a plain window, one WARN)
        rec.panelOn = X._setter("SetPanelMode", function() C.count(); w:SetPanelMode(true) end)
    end
    local wth = C.themeOfWindow(rec)
    local bd = (o.internal and rec.backdropColor) or wth.backdrop -- UI design system story 9: a popup's own scrim
    pcall(function() w:SetBackdrop(bd.r, bd.g, bd.b, bd.a) end)
    styleCard(w, rec)
    if o.internal and rec.at then SC._placeCard(rec, w) end -- UI design system story 9
    rec.z = nextZ()
    addOpenZ(rec.z)
    w:AddToViewport(rec.z)
    rec.ref = C.ref(w)
    rec.open = true
    -- core story 46: a fresh open sets over and returnTo (a weak handle; the previous one went at the last close)
    rec.over = over
    if rec.returnRef then pcall(C.free, rec.returnRef) end
    rec.returnRef = nil
    if o.returnTo ~= nil then
        local okR, h = pcall(C.ref, o.returnTo)
        if okR then rec.returnRef = h end
    end
    if isMatch(over) then
        matchEnter(mm) -- core story 64: the cursor on (its value before remembered); the focus below sets UI-only input
        ensureMatchHook()
        ensureMatchTick()
    elseif over then ensureOver(over) end
    if menuless(over) then ensureTick(over) end -- core story 62: after every check that can raise
    for _, oid in ipairs(order) do
        local below = C.windows[oid]
        if below then
            -- core story 28: a covered window doesn't show focus (its row highlight and focus face go until it is back)
            local okB, errB = pcall(F.blur, below)
            if not okB then C.warnOnce("focus blur", "window '%s': clearing its focus look failed: %s", oid, tostring(errB):match("^[^\n]*")) end
        end
    end
    order[#order + 1] = id
    SC._enforceTop("open") -- UI design system story 24: the new window on top, every other one off input
    local okC, canvas = pcall(C.prop, w, "Canvas")
    if okC and C.valid(canvas) then
        X._attachHost(C.windowHost(id), w, canvas, "window opened")
        HL.attach(rec, w) -- UI design system story 50: its help line's slot, before the bar (it goes after the line)
        HI.attach(rec) -- core story 55: its key-hint bar, before the card is sized
        refit(rec, true) -- before the window's first frame
    else
        C.warnOnce("screen canvas", "window '%s': its widget has no Canvas (is %s's pak current?); its elements stay pending", id, C.NAME)
    end
    focusWindow(rec, true)
    if menuless(over) then guardFocus(rec) end -- core story 62
    if dismiss then ensureBackdropHook() end -- core story 55 (inside a hook: the UI tick registers it)
    T.opens = T.opens + 1
    if not rec.internal then dispatch(rec, { event = "opened", id = id, reason = "screen.open" }) end -- core story 59
    return rec.handle
end

local function windowArg(h, fn)
    if type(h) ~= "table" then C.fail("%s.screen.%s: expected a window handle, got %s", C.UI, fn, C.describe(h)) end
    local rec = C.windowOf[h]
    if not rec then C.fail("%s.screen.%s: not a window handle (use the handle that screen.open returned)", C.UI, fn) end
    return rec
end

---Closes a window and every window above it (core.ui.screen.close).
---@param h table the window handle screen.open returned
---@param ... any ignored; extra arguments raise
---@since 0.7.0
function SC.close(h, ...)
    C.enter("screen.close")
    if select("#", ...) > 0 then C.fail("%s.screen.close: expected 1 argument (window), got %d", C.UI, 1 + select("#", ...)) end
    local rec = windowArg(h, "close")
    if rec.open then closeRec(rec, "api") end
end

---Whether a window is open (core.ui.screen.isOpen).
---@param h table the window handle screen.open returned
---@param ... any ignored; extra arguments raise
---@return boolean open
---@since 0.7.0
function SC.isOpen(h, ...)
    C.enter("screen.isOpen")
    if select("#", ...) > 0 then C.fail("%s.screen.isOpen: expected 1 argument (window), got %d", C.UI, 1 + select("#", ...)) end
    local rec = windowArg(h, "isOpen")
    return rec.open == true and widgetOf(rec) ~= nil
end

---This mod's top open window (core.ui.screen.top).
---@param ... any ignored; extra arguments raise
---@return table? window the window handle, or nil when none is open
---@since 0.7.0
function SC.top(...)
    C.enter("screen.top")
    if select("#", ...) > 0 then C.fail("%s.screen.top: expected 0 arguments, got %d", C.UI, select("#", ...)) end
    local id = order[#order]
    return id and C.windows[id] and C.windows[id].handle or nil
end

---Calls fn when one of this mod's windows opens, closes or is lost (core.ui.screen.watch).
---@param fn fun(window: table, info: Nucleus.Ui.ScreenEvent) the callback
---@param ... any ignored; extra arguments raise
---@return integer token for unwatch
---@since 0.7.0
function SC.watch(fn, ...)
    C.enter("screen.watch")
    if type(fn) ~= "function" then C.fail("%s.screen.watch: fn must be a function, got %s", C.UI, C.describe(fn)) end
    if select("#", ...) > 0 then C.fail("%s.screen.watch: expected 1 argument (fn), got %d", C.UI, 1 + select("#", ...)) end
    ensureMenu()
    nextToken = nextToken + 1
    watchers[#watchers + 1] = { token = nextToken, fn = fn }
    issued[nextToken] = true
    return nextToken
end

---Removes a watcher screen.watch returned (core.ui.screen.unwatch); a token it never issued raises.
---@param token integer the token screen.watch returned
---@param ... any ignored; extra arguments raise
---@since 0.7.0
function SC.unwatch(token, ...)
    C.enter("screen.unwatch")
    if math.type(token) ~= "integer" then C.fail("%s.screen.unwatch: token must be an integer, got %s", C.UI, C.describe(token)) end
    if select("#", ...) > 0 then C.fail("%s.screen.unwatch: expected 1 argument (token), got %d", C.UI, 1 + select("#", ...)) end
    if not issued[token] then C.fail("%s.screen.unwatch: unknown token %d (not one screen.watch returned)", C.UI, token) end
    for _, w in ipairs(watchers) do if w.token == token then w.dead = true end end
    for i = #watchers, 1, -1 do if watchers[i].dead then table.remove(watchers, i) end end
end

-- Core story 55: core.ui.device() -> "gamepad" | "keyboard" (the last-used device, CommonInput's current input type).
-- Core story 58: "gamepad", family (the first Steam Input pad's family, or nil) | "keyboard".
---The last-used input device (core.ui.device): "gamepad" with the pad's family, or "keyboard".
---@param ... any ignored; extra arguments raise
---@return "gamepad"|"keyboard" device
---@return string? family xbox, playstation, switch, steamdeck, steam or generic; only while the gamepad is current and Steam Input knows the pad (core 0.45.0)
---@since 0.36.0
function SC.device(...)
    C.enter("device")
    if select("#", ...) > 0 then C.fail("%s.device: expected 0 arguments, got %d", C.UI, select("#", ...)) end
    return F.device()
end
-- Core story 55: core.ui.debug.device(nil | "gamepad" | "keyboard"): overrides device() for tests (nil: off). Key hints
-- swap their glyphs at once. Returns the device now. Core story 58: "gamepad:<family>" (a family of F.FAMILIES) sets the
-- pad family too; plain "gamepad" overrides it to none (Kenney's glyphs).
---Overrides device() for tests (core.ui.debug.device); key hints swap their glyphs at once.
---Unsupported: overrides the last-used input device so a test can act as a gamepad without one. It may change in any release.
---@param device? string nil (off), "gamepad", "keyboard" or "gamepad:<family>"
---@param ... any ignored; extra arguments raise
---@return "gamepad"|"keyboard" device the device now
---@return string? family the pad family now
---@since 0.36.0
function SC.debugDevice(...)
    C.enter("debug.device")
    local n = select("#", ...)
    if n > 1 then C.fail("%s.debug.device: expected 0 or 1 argument (nil, 'gamepad', 'keyboard' or 'gamepad:<family>'), got %d", C.UI, n) end
    local v = (...)
    local fam = type(v) == "string" and v:match("^gamepad:(.*)$") or nil
    if v ~= nil and v ~= "gamepad" and v ~= "keyboard" and not (fam and F.isFamily(fam)) then
        C.fail("%s.debug.device: device must be nil, 'gamepad' or 'keyboard', got %s (or 'gamepad:<family>', family one of %s)",
            C.UI, C.describe(v), table.concat(F.FAMILIES, ", "))
    end
    return F._setDeviceOverride(v)
end

-- UI-18: core.ui.focus(handle) -> true | nil, reason.
---Moves focus to an element of this mod on its top open window (core.ui.focus); a row takes its first focusable control.
---@param h table the element handle
---@param ... any ignored; extra arguments raise
---@return boolean|nil ok true, or nil with a reason
---@return string? reason "not on top window" or "not focusable"
---@since 0.28.0
function SC.focus(h, ...)
    C.enter("focus")
    local n = 1 + select("#", ...)
    if n ~= 1 then C.fail("%s.focus: expected 1 argument (handle), got %d", C.UI, n) end
    local el = C.element(h, "focus")
    return F.focusOn(el)
end

-- Diagnostic copy, not semver API. Core story 27: focus = the id of the element the top window's focus model holds,
-- card = its card's inner size and the content's hug size, nav = focus.lua's counters.
function SC.stats()
    local top = order[#order] and C.windows[order[#order]] or nil
    local card = top and top.card or nil
    return { open = #order, opens = T.opens, closes = T.closes, lost = T.lost, focus = top and top.focusId or nil,
        rethemed = T.rethemed or 0, -- story 11: windows drawn again after a live theme change
        returned = T.returned, -- core story 46: the last close's focus outcome
        dismissed = T.dismissed, backdropIgnored = T.backdropIgnored, -- core story 55
        card = card and { w = card.w, h = card.h, contentW = card.contentW, contentH = card.contentH, clamped = card.clamped,
            fixed = card.fixed, hintH = card.hintH, panel = card.panel, bodyH = card.bodyH, innerW = card.innerW, overflow = card.overflow } or nil,
        nav = F.stats() }
end

-- Core story 27: the focus model's callbacks, and the engine's change notice (a window's element changed: re-fit its
-- card, and hand focus on when the focused element is no longer focusable).
F.init{
    close = function(id, reason) return closeById(id, reason) end,
    windowWidget = function(rec) return widgetOf(rec) end,
    owner = function() local mm = baseNow() return mm and ownerOf(mm) or nil end,
    isTop = function(rec) return order[#order] == rec.id end,
    isGlobalTop = function(rec) return isGlobalTop(rec) end,
    top = function() local id = order[#order] return id and C.windows[id] or nil end,
}
-- Coalesced: a change marks the window dirty; one layout prepass, re-fit and focus check per window run on the next
-- game-thread frame (ExecuteInGameThreadWithDelay, scheduled from the game thread while none is pending), so building
-- N elements into an open window costs one prepass, not N. The UI tick runs a pending one that never ran. Without the
-- scheduler (unit tests), at once.
local SCHEDULE_MS = 1
local pending = false
flushWindow = function(rec)
    rec.dirty = false
    if not (rec.open and rec.ref) then return end
    refit(rec, true)
    F.changed(rec)
    SC._enforceTop("re-fit", rec.id) -- UI design system story 24
end
local function flushAll()
    pending = false
    for _, id in ipairs(order) do
        local rec = C.windows[id]
        if rec and rec.dirty then
            local ok, err = pcall(flushWindow, rec)
            if not ok then C.warnOnce("refit " .. id, "window '%s': re-fitting its card failed: %s", id, tostring(err):match("^[^\n]*")) end
        end
    end
end
X._onHostChange = function(host)
    local rec = C.windows[host:sub(8)]
    if not (rec and rec.open and rec.ref) then return end
    SC._enforceTop("host change", rec.id) -- UI design system story 24
    rec.dirty = true
    if pending then return end
    local sched = ExecuteInGameThreadWithDelay
    if type(sched) ~= "function" or C.offGameThread() then flushAll() return end
    pending = true
    local ok = pcall(sched, SCHEDULE_MS, function()
        local okF, errF = pcall(flushAll)
        if not okF then pending = false; C.warnOnce("refit flush", "re-fitting windows failed: %s", tostring(errF):match("^[^\n]*")) end
    end)
    if not ok then flushAll() end
end
C.onUse = F.used
-- Core story 55: the hint bars' window callbacks.
HI.init{
    windowWidget = function(rec) return widgetOf(rec) end,
    owner = function() local mm = baseNow() return mm and ownerOf(mm) or nil end,
    close = function(id, reason) return closeById(id, reason) end,
    changed = function(rec)
        -- BACK shown or hidden for the bar's B BACK, and the card re-fitted
        local el = C.els[F._backIdOf(rec)]
        local want = rec.close == true and not HI.showsBack(rec)
        if el and el.visible ~= want then X._setVisible(el, want) end
        if rec.open then X._hostChanged(C.windowHost(rec.id)) end
    end,
}

-- ---------------------------------------------------------------- UI design system story 9: the confirm dialog
-- One dialog layout for core's confirms (core.ui.confirm's "#confirm" and the tab reset's "#reset", core story 59): an
-- internal window (stack, backdrop, B / Escape and dismiss = "outside" closing it with reason "close") in exactly one
-- theme, its card that theme's confirm card (theme.confirm: nightmare W_MainFrame_C's worn panel and scrim, Polar Night
-- the flat card in its frame), holding core's own elements directly on the window, as the tab reset confirm had them
-- (drivers find them by tag in the window's tree): "<id>:title" and "<id>:body" (wrapped at theme.confirm.wrap, both
-- that wide and aligned as the theme says) stacked at the card's top left, and "<id>:btns" (a row: "<id>:cancel",
-- "<id>:ok") at its bottom right, or bottom left moved to the centre once measured; made once per id and kept; Polar Night
-- adds the key hints ENTER CHOOSE, ESC CANCEL (a core bar). spec:
--   { title, body, ok, cancel (texts), focus ("ok" | "cancel": the button focused at the open), theme (its name),
--     over, returnTo (as screen.open's), onOk(), onCancel() (one of them runs once, after the close and the focus
--     hand-back: onOk for the ok button, onCancel for anything else), pre (the error prefix) }
-- cancel = false (design language v1 story 42, core.ui.confirm's one-button form): no cancel button (hidden, so it takes no
-- room; shown again by the next open that has one), focus on ok whatever spec.focus says, the key hints one entry (B CLOSE,
-- no CHOOSE), and every close runs onOk.
-- Opened again while open: its texts and callbacks change in place (the earlier ones are dropped).
local DLG = {}
local function dlgEl(id, suffix) return C.els[id .. ":" .. suffix] end
-- A corner intent on the dialog's window with the theme's units set directly (no gap names: X._respace keeps them).
local function dlgPlace(rec, corner)
    local pl = P.validate({ screen = rec.handle, corner = corner })
    pl.gap, pl.inset, pl.insetUnits = nil, nil, 0
    return pl
end
local function dialogEls(rec)
    local id = rec.id
    if dlgEl(id, "title") then return end
    X._new("text", id .. ":title", { text = "", style = X.resolveStyle(nil), roleOf = function(th) return th.confirm.title end }, dlgPlace(rec, "top-left"))
    X._new("text", id .. ":body", { text = "", style = X.resolveStyle(nil), roleOf = function(th) return th.confirm.body end }, dlgPlace(rec, "top-left"))
    local row = X._new("row", id .. ":btns", { style = X.resolveStyle({ background = "none" }, "row"), layout = "horizontal",
        gapUnits = 0, children = {}, locked = false, markerOn = false }, dlgPlace(rec, "bottom-right"))
    for _, k in ipairs({ "cancel", "ok" }) do
        X._new("button", id .. ":" .. k, { label = "", style = X.resolveStyle(nil, "button"), onClick = function() end, enabled = true,
            iconSize = { w = theme.iconSize, h = theme.iconSize }, dimmed = false }, { panelEl = row })
    end
end
-- The dialog's layout in theme th, set before the open (its widgets are made then): the texts' alignment and width, the
-- gaps, the row's corner (right, or left until it is centred after the open).
local function dialogLayout(id, th)
    local cf = th.confirm
    for _, k in ipairs({ "title", "body" }) do
        local el = dlgEl(id, k)
        el.style = X.resolveStyle({ align = cf.align, minWidth = cf.wrap })
        el.textKey, el.appliedLayout = nil, nil
        el.place.gapUnits = cf.gap
    end
    local body = dlgEl(id, "body")
    if body.wrap ~= cf.wrap then body.wrap, body.appliedWrap = cf.wrap, nil end -- written on the fresh widget at the open
    local row = dlgEl(id, "btns")
    row.gapUnits = cf.buttonGap
    row.padKey = nil
    row.place.corner = cf.buttons == "center" and "bottom-left" or "bottom-right"
    row.place.offset = { x = 0, y = 0 }
    row.place.gapUnits = cf.gap
    row.centred = cf.buttons == "center" or nil
end
-- nightmare: the row moved to the card's centre once the window is laid out (its offset from the bottom-left corner:
-- half the room the card's inner width leaves). Never raises.
local function centreRow(rec)
    local row = dlgEl(rec.id, "btns")
    if not (row and row.centred) then return end
    local ok, err = pcall(function()
        local ww, rw = widgetOf(rec), X._liveWidget(row)
        if not (ww and rw) then return end
        C.count(); ww:ForceLayoutPrepass()
        C.count()
        local ds = rw:GetDesiredSize()
        local inner = rec.card and rec.card.w
        local w = ds and tonumber(ds.X)
        if not (inner and w) then return end
        row.place.offset = { x = math.max(0, (inner - w) / 2), y = 0 }
        row.slotKey = nil
        X._restackHost(C.windowHost(rec.id))
    end)
    if not ok then C.warnOnce("dialog centre " .. rec.id, "window '%s': centring its buttons failed: %s", rec.id, firstLine(err)) end
end
function SC._dialog(id, spec)
    local rec = recFor(id)
    rec.internal = true
    SC._closeStale(rec) -- its old onClosed (and DLG[id]) go before the new ones are set
    dialogEls(rec)
    local name = spec.theme or C.playerTheme() or theme.DEFAULT
    local th = theme.themes[name] or theme.themes[theme.DEFAULT]
    dialogLayout(id, th)
    X.set(dlgEl(id, "title").handle, spec.title)
    X.set(dlgEl(id, "body").handle, spec.body)
    B.setLabel(dlgEl(id, "ok").handle, spec.ok)
    local single = spec.cancel == false
    if not single then B.setLabel(dlgEl(id, "cancel").handle, spec.cancel) end
    X._setVisible(dlgEl(id, "cancel"), not single)
    local d = { spec = spec, result = nil, single = single }
    DLG[id] = d
    B._internal[id .. ":ok"] = function()
        if DLG[id] ~= d then return end
        d.result = "ok"
        closeById(id, "close")
    end
    B._internal[id .. ":cancel"] = function()
        if DLG[id] ~= d then return end
        d.result = "cancel"
        closeById(id, "close")
    end
    B._ensureHook()
    -- one of onOk / onCancel, once, after the close (any close: the buttons, B, Escape, a click outside, the window
    -- below closing, the menu's loss)
    rec.onClosed = function()
        if DLG[id] == d then DLG[id] = nil end
        local f = (d.result == "ok" or d.single) and spec.onOk or spec.onCancel
        if f then f(d.result or "close") end
    end
    if rec.open and widgetOf(rec) then return rec.handle end -- open already: its texts and callbacks changed in place
    local cf = th.confirm
    rec.cardSpec = { material = cf.material, tint = th.white, fill = cf.fill, outline = cf.outline, outlineW = cf.outlineW, padX = cf.padX, padY = cf.padY }
    rec.backdropColor = cf.scrim
    rec.at = nil
    if cf.hints and single then
        HI._coreBar(rec, {}, "close")
    elseif cf.hints then
        HI._coreBar(rec, { { key = "a", label = S.core("choose") } }, "cancel")
    else
        HI._coreBar(rec, nil)
    end
    local target = dlgEl(id, (single or spec.focus == "ok") and "ok" or "cancel")
    local h = SC._openWindow(id, { close = true, dismiss = "outside", over = spec.over, returnTo = spec.returnTo, internal = true,
        exactTheme = th.name, focus = target and target.id or nil }, spec.pre)
    centreRow(rec)
    return h
end
function SC._dialogOpen(id)
    local rec = C.windows[id]
    return rec ~= nil and rec.open == true and widgetOf(rec) ~= nil and DLG[id] ~= nil
end
SC._DLG = DLG

-- ---------------------------------------------------------------- core story 59: the reset confirm

local RC = { id = "#reset", spec = nil, opens = 0, resets = 0, cancels = 0 }
-- The texts for spec (pure): title, body.
function SC._confirmTexts(label, n)
    local up = tostring(label):upper()
    local title = S.core("resetTabTitle"):gsub("{label}", function() return up end)
    local body = (n == 1 and S.core("resetTabBody1") or S.core("resetTabBodyN")):gsub("{n}", function() return string.format("%d", n) end)
    return title, body
end
-- tabs.lua's T._confirm(spec): spec = { bar, tabId, label, n, host, item, onReset }. UI design system story 9: drawn as
-- the confirm dialog above (RESET TAB still focused at the open; RESET TAB runs onReset after the close, CANCEL nothing).
function SC._confirm(spec)
    local rec = recFor(RC.id)
    rec.internal = true
    local title, body = SC._confirmTexts(spec.label, spec.n)
    SC._closeStale(rec) -- a record whose widget is gone closes first: its old onCancel clears RC.spec, so it mustn't clear this one's
    RC.spec = spec
    local opening = not (rec.open and widgetOf(rec))
    local over, returnTo = nil, nil
    if opening and C.gameScreen(spec.host) then
        over = spec.host
        local it = spec.item
        if it and it.ref then
            local okW, w = pcall(C.deref, it.ref)
            if okW and w then returnTo = w end
        end
    end
    if opening then RC.opens = RC.opens + 1 end
    -- UI design system story 1: the confirm in the bar's window's theme (a bar on a game screen: none, the default); the
    -- player's setting first, as at any window's open
    local barRec = C.windowOfHost(spec.host)
    local name = C.playerTheme() or (barRec and barRec.theme) or nil
    return SC._dialog(RC.id, { title = title, body = body, ok = S.core("resetTab"), cancel = S.core("cancel"), focus = "ok", theme = name,
        over = over, returnTo = returnTo, pre = C.UI .. ".tabs.reset",
        onOk = function()
            local sp = RC.spec
            RC.spec = nil
            RC.resets = RC.resets + 1
            if sp and sp.onReset then sp.onReset() end -- after the close (it runs through C.callDependent: tabs.lua)
        end,
        onCancel = function(why)
            RC.spec = nil
            if why == "cancel" then RC.cancels = RC.cancels + 1 end
        end })
end
TABS._confirm = function(spec) return SC._confirm(spec) end
SC._RC = RC

-- UI design system story 3: an element placed { screen, area } attaches into its panel window's TabRow ("tabs") or
-- BannerArea ("banner") instead of the canvas (text.lua asks). A window that is no panel now (reopened without a title,
-- or a pak without SetPanelMode): the canvas's top left, one WARN per element.
X._areaBoxOf = function(el, w)
    local rec = C.windows[el.place.window or ""]
    if not (rec and rec.panelOn) then
        C.warnOnce("area:" .. el.id, "%s '%s': window '%s' is not a panel now (opened without a title, or %s's pak is old); it sits at the canvas's top left",
            el.kind, el.id, tostring(el.place.window), C.NAME)
        return nil
    end
    local ok, box = pcall(C.prop, w, el.place.area == "tabs" and "TabRow" or "BannerArea")
    return ok and C.valid(box) and box or nil
end
-- Adds w into an area box (true), or does nothing when box is the canvas (false: text.lua adds it there).
X._areaJoin = function(el, box, w)
    local okN, n = pcall(function() return box:GetFName():ToString() end)
    if not okN or (n ~= "TabRow" and n ~= "BannerArea") then return false end
    C.count(); box:AddChild(w)
    pcall(function()
        if n == "TabRow" then
            C.count(); w.Slot:SetVerticalAlignment(2) -- centre
        else
            C.count(); w.Slot:SetHorizontalAlignment(0) -- Fill: the card's inner width
        end
    end)
    return true
end

-- UI design system story 3: the open windows of this state, bottom first (the audit's request reader).
function SC._openRecs()
    local out = {}
    for _, id in ipairs(order) do if C.windows[id] then out[#out + 1] = C.windows[id] end end
    return out
end
SC._widgetOf = function(rec) return widgetOf(rec) end
SC._recFor = recFor -- UI design system story 9: core's own popups (dropdown.lua, confirm.lua)
SC._viewportOf = viewportOf
-- UI design system story 9: a popup's record still open whose widget is gone closed now (its old onClosed run), before
-- a new open sets its own callbacks (else SC._openWindow's stale close would run the new ones at once)
SC._closeStale = function(rec)
    if rec.open and not widgetOf(rec) then
        closeOne(rec, "its widget is gone", "lost")
        runAfterClose()
    end
end
SC._isTop = function(rec) return order[#order] == rec.id end
D._screen = SC -- the audit reaches windows through this (debug.lua can't require screen.lua: text.lua requires debug.lua)

-- For unit tests only.
function SC._order() return order end
SC._closeById, SC._loseAll = function(id, reason) return closeById(id, reason) end, loseAll
return SC
