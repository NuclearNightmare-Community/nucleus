-- <Core>SkelTest's windows-in-a-match part (core story 64: screen.open{ over = "match" }, a window over the HUD in the lobby and
-- in a match), loaded by main.lua with dofile after gamescreen.lua (main.lua is at Lua's 200-locals limit). Takes main.lua's
-- helpers plus GS (gamescreen.lua's module, for its shared helpers) and returns:
--   cases(phase)    the wm-* bad-input cases as one step (both worlds: menu1 has a title menu, match1 none)
--   offThread(P)    the new path off the game thread (inside main.lua's LoopAsync block)
--   build()         the winmatch scenario, written for the VM at 1280x720 (run.ps1 -Target vm, single player, no host-PC run, no
--                   session: the lobby is a local listen map like pausemenu): the title menu (WMMENU: refused), the lobby
--                   (touchdown), then
--                     WMOPEN   a window over the match: open, the cursor on, the window holds focus (UI-only input), a screenshot;
--                     WMESC    Escape closes it (reason close), the cursor off again;
--                     WMGAME   Escape then opens the pause menu (game input is back), Escape closes it;
--                     WMRET    a window with returnTo opens and closes cleanly (returnTo ignored), the cursor off again;
--                     WMPAUSE  a window opened with the pause menu open: Escape closes the window only, the pause menu stays
--                              open and a second Escape closes it as stock (its input was left as the game set it);
--                     WMPARENT a window open when the lobby ends and the match loads: closed once, reason parent, nothing left;
--                   then the same in the match (WMOPEN, WMESC, WMGAME, WMRET, WMPAUSE).
--                   Design language ticket 55, drop-downs in windows (real clicks and keys): at the title menu (WMDDTITLE);
--                   in the lobby and in the match a window with a drop-down of its own and one in a panel: mouse choice
--                   (WMDDMOUSE), keyboard choice (WMDDKEYS), Escape (WMDDESC), a click outside (WMDDOUT), the window closed
--                   with the list open (WMDDGONE, then WMDDGAME); a window over the pause menu (WMDDPMWIN) and a drop-down
--                   directly on it (WMDDPM); the map change with a list open (WMDDMAP).
-- Never keeps a UObject across steps: each step finds what it needs again; only names and counts are kept.
return function(X, GS)
    local WM = {}
    local case, E, step, check, say, CORE = X.case, X.E, X.step, X.check, X.say, X.CORE
    local U8 = GS.util
    local try, v, prop, liveOf, msAfter, firstLine = U8.try, U8.v, U8.prop, U8.liveOf, U8.msAfter, U8.firstLine
    local LOWER = CORE:lower()
    local OVER = "match"
    local PM_SHORT, MENU_SHORT = "UI_NuclearPauseMenu_C", U8.MENU_SHORT
    local function core() return X.core() end

    -- ---------------------------------------------------------------- bad input
    function WM.cases(phase)
        step(phase .. ": window over the match cases", function()
            local U = core().ui
            if not check(type(U.screen) == "table", "CASE %s.wm core.ui.screen exists", phase) then return end
            local P = phase .. ".wm-"
            local SO = LOWER .. ".ui.screen.open: "
            local FN = LOWER .. ".ui.game."
            local f = function(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
            local nop = function() end
            local open = U.screen.open
            local VALID = "over must be a game screen name or nil (valid: createServer, pauseMenu, match), got "
            case(P .. "over-case", "ui.screen.open{ over = 'Match' }", f(open, { id = "wmx", over = "Match" }), E.err(SO .. VALID .. "'Match'"))
            case(P .. "over-num", "ui.screen.open{ over = 5 }", f(open, { id = "wmx", over = 5 }), E.err(SO .. VALID .. "5"))
            case(P .. "over-pause", "ui.screen.open{ over = 'pause' }", f(open, { id = "wmx", over = "pause" }), E.err(SO .. VALID .. "'pause'"))
            case(P .. "ret-noover", "ui.screen.open{ returnTo = {} } [no over]", f(open, { id = "wmx", returnTo = {} }), E.err(SO .. "returnTo needs over (a window over a game screen)"))
            case(P .. "ret-table", "ui.screen.open{ over = 'match', returnTo = {} }", f(open, { id = "wmx", over = OVER, returnTo = {} }), E.err(SO .. "returnTo must be a widget or nil, got table"))
            case(P .. "ret-num", "ui.screen.open{ over = 'match', returnTo = 5 }", f(open, { id = "wmx", over = OVER, returnTo = 5 }), E.err(SO .. "returnTo must be a widget or nil, got 5"))
            local cdo = StaticFindObject("/Script/Engine.Default__GameplayStatics")
            case(P .. "ret-cdo", "ui.screen.open{ over = 'match', returnTo = <GameplayStatics CDO> }", f(open, { id = "wmx", over = OVER, returnTo = cdo }), E.err(SO .. "returnTo is not a widget"))
            -- not a game screen: the game-screen entry points keep their texts
            case(P .. "watch", "ui.game.watch('match', fn)", f(U.game.watch, OVER, nop), E.err(FN .. "watch: unknown game screen 'match' (valid: createServer, pauseMenu)"))
            case(P .. "isopen", "ui.game.isOpen('match')", f(U.game.isOpen, OVER), E.err(FN .. "isOpen: unknown game screen 'match' (valid: createServer, pauseMenu)"))
            case(P .. "place", "text.create{ place = { host = 'match' } }", f(U.text.create, { id = "wmt", text = "x", place = { host = OVER, corner = "top-left" } }),
                E.err("unknown host 'match' (valid: createServer, hud, journal, menu, pauseMenu, screen)"))
            case(P .. "tabs", "game.tabs.create{ host = 'match' }", f(U.game.tabs.create, { id = "wmtabs", host = OVER, container = "VerticalBox_74", tabs = { { id = "a", label = "A" } },
                groups = { a = { "Overlay_28" } }, selected = "a", onSelect = nop }), E.err("host must be a game screen (createServer, pauseMenu), got 'match'"))
            -- (no case opens a window here: with a title-screen menu up it is refused, WMMENU in the scenario; without one it opens, and
            -- an element left in a bad-input world would fail ui.text.stats's control)
            case(P .. "has", "core.has('ui.screen.overMatch')", function() return core().has("ui.screen.overMatch") end, E.ret("true", function(r) return r[1] == true end))
        end)
    end

    function WM.offThreadStep(phase)
        step(phase .. ": window over the match off-thread cases", function()
            local done = false
            LoopAsync(10, function()
                local ok, err = pcall(WM.offThread, phase .. ".")
                if not ok then check(false, "CASE %s.off-wm off-thread block threw: %s", phase, firstLine(err)) end
                done = true
                return true
            end)
            return function() return done end, 10, "window over the match off-thread cases"
        end)
    end

    function WM.offThread(P)
        local U = core().ui
        case(P .. "off-wm-over", "ui.screen.open{ over = 'match' } [off thread]", function() return U.screen.open{ id = "wmx", over = OVER } end, E.err(LOWER .. ".ui.screen.open called off the game thread"))
    end

    -- ---------------------------------------------------------------- the scenario
    function WM.build()
        local S = { wev = {} }
        local function ui() return core().ui end
        local function pm() return liveOf(PM_SHORT) end
        local function stats() return require(LOWER .. ".ui.screen").stats() end -- diagnostic copy, not on core.ui
        local function last() return S.wev[#S.wev] or {} end
        local function nClosed(id) local n = 0 for _, e in ipairs(S.wev) do if e.event == "closed" and e.id == id then n = n + 1 end end return n end
        local function wopen() return S.wh ~= nil and ui().screen.isOpen(S.wh) end
        -- The local player controller's cursor flag (nil when none is found).
        local function cursor()
            for _, p in ipairs(FindAllOf("PlayerController") or {}) do
                if v(p) and try(function() return p:IsLocalController() end) == true then return try(function() return p.bShowMouseCursor end) end
            end
            return nil
        end
        local function key(label, k) step("wm: key " .. label, function() return X.request("key " .. k), 30, "key " .. k end) end
        local function shot(label) step("wm: shot " .. label, function() return X.request("shot " .. label), 30, "screenshot " .. label end) end
        local function settle(label, sec) step("wm: settle " .. label, function() return msAfter(sec), sec + 3 end) end
        local function openWindow(tag, withReturn)
            step("wm: " .. tag .. " open", function()
                local U = ui()
                local o = { id = "WM", over = OVER, close = true }
                if withReturn then
                    local w = FindFirstOf("UserWidget")
                    if v(w) then o.returnTo = w end
                end
                local ok, res = pcall(U.screen.open, o)
                if not ok then say("WMOPEN %s screen.open over the match raised: %s", tag, firstLine(res)) return end
                S.wh = res
                if not S.chk then S.chk = U.checkbox.create{ id = "wm-check", place = { screen = res, corner = "top-left" }, onChange = function() end } end
            end)
        end
        local function openPM(tag)
            step("wm: " .. tag .. " Escape (open pause menu)", function() return X.request("key ESCAPE"), 30, "key ESCAPE" end)
            step("wm: " .. tag .. " pause menu live", function()
                local deadline, again = os.clock() + 6, false
                return function()
                    if pm() ~= nil then return true end
                    if os.clock() > deadline and not again then again = true; deadline = os.clock() + 8; X.request("key ESCAPE") end
                    return false
                end, 18, tag .. " the pause menu is live"
            end)
        end

        -- everything in one world (tag lobby or match)
        local function suite(tag)
            openWindow(tag, false)
            settle(tag .. " open", 1)
            step("wm: " .. tag .. " open check", function()
                local st = stats()
                check(wopen() and cursor() == true and st.focus == "wm-check" and ui().screen.top() == S.wh,
                    "WMOPEN %s a window over the match is open, the cursor is on (%s) and the window holds focus (%s)", tag, tostring(cursor()), tostring(st.focus))
            end)
            shot("wm-" .. tag)
            key(tag .. " Escape", "ESCAPE")
            step("wm: " .. tag .. " closed", function() return function() return last().event == "closed" and last().id == "WM" end, 6, tag .. " window closed by Escape" end)
            settle(tag .. " escape", 0.6)
            step("wm: " .. tag .. " escape check", function()
                check(last().reason == "close" and not wopen() and cursor() == false and pm() == nil,
                    "WMESC %s Escape closed the window (reason %s), the cursor is off again (%s)", tag, tostring(last().reason), tostring(cursor()))
            end)
            -- game input is back: Escape opens the pause menu
            openPM(tag .. " game")
            step("wm: " .. tag .. " game check", function()
                check(pm() ~= nil, "WMGAME %s Escape opens the pause menu after the window closed (game input is back, no UI-only mode left)", tag)
            end)
            key(tag .. " game Escape", "ESCAPE")
            step("wm: " .. tag .. " game closed", function() return function() return pm() == nil end, 8, tag .. " pause menu closed" end)
            -- returnTo is ignored
            openWindow(tag .. " ret", true)
            settle(tag .. " ret", 0.6)
            step("wm: " .. tag .. " ret close", function() if wopen() then ui().screen.close(S.wh) end end)
            settle(tag .. " ret closed", 0.6)
            step("wm: " .. tag .. " ret check", function()
                check(last().event == "closed" and last().reason == "api" and not wopen() and cursor() == false,
                    "WMRET %s a window opened with returnTo closes cleanly (reason %s), the cursor is off (%s)", tag, tostring(last().reason), tostring(cursor()))
            end)
            -- the pause menu open under a window: Escape closes the window only
            openPM(tag .. " pause")
            openWindow(tag .. " pause", false)
            settle(tag .. " pause window", 1)
            step("wm: " .. tag .. " pause window check", function()
                check(wopen() and pm() ~= nil, "WMPAUSEOPEN %s a window over the match opens with the pause menu open", tag)
            end)
            shot("wm-pause-" .. tag)
            key(tag .. " pause window Escape", "ESCAPE")
            step("wm: " .. tag .. " pause window closed", function() return function() return last().event == "closed" and last().id == "WM" end, 6, tag .. " window closed by Escape" end)
            settle(tag .. " pause escape", 0.6)
            step("wm: " .. tag .. " pause escape check", function()
                check(last().reason == "close" and not wopen() and pm() ~= nil,
                    "WMPAUSE %s Escape closed the window (reason %s) and left the pause menu open (%s)", tag, tostring(last().reason), tostring(pm() ~= nil))
            end)
            key(tag .. " pause second Escape", "ESCAPE")
            step("wm: " .. tag .. " pause second closed", function() return function() return pm() == nil end, 8, tag .. " the second Escape closed the pause menu" end)
            step("wm: " .. tag .. " pause second check", function() check(pm() == nil, "WMPAUSE2 %s the second Escape closed the pause menu as stock", tag) end)
        end

        -- ---------------------------------------------------------------- design language ticket 55: drop-downs in a window
        local OPTS = { "ALPHA", "BRAVO", "CHARLIE" }
        local DDS = { changes = {} }
        local function C() return require(LOWER .. ".ui.common") end
        local function widgetOf(id)
            local e = C().els[id]
            return e and try(function() return require(LOWER .. ".ui.text")._liveWidget(e) end) or nil
        end
        local function centreOf(w)
            local r = w and X.absR(w)
            if r and r.r > r.l and r.b > r.t then return math.floor((r.l + r.r) / 2 + 0.5), math.floor((r.t + r.b) / 2 + 0.5) end
        end
        local function listOpen() local rec = C().windows["#dd"] return rec ~= nil and rec.open == true end
        local function ddOpenNow(id) return DDS[id] ~= nil and ui().dropdown.isOpen(DDS[id]) end
        local function changes(id) return DDS.changes[id] or 0 end
        local function value(id) return (ui().dropdown.get(DDS[id])) end
        -- where focus is: the window element's id, or (an element directly on a game screen) whether its widget holds it
        local function holds(id)
            local w = widgetOf(id)
            return w ~= nil and (try(function() return w:HasFocusedDescendants() end) == true or try(function() return w:HasKeyboardFocus() end) == true)
        end
        local function mkdd(id, place)
            DDS.changes[id] = 0
            DDS[id] = ui().dropdown.create{ id = id, options = OPTS, place = place, onChange = function(_, i)
                DDS.changes[id] = DDS.changes[id] + 1
                say("WMDDCHANGE %s %d (change %d)", id, i, DDS.changes[id])
            end }
        end
        local function click(label, point)
            step("wm: click " .. label, function()
                local x, y = point()
                if not check(x ~= nil, "WMDDPOINT %s has a point to click", label) then return end
                return X.request(string.format("click %d %d", x, y)), 40, "click " .. label
            end)
        end
        local function clickDD(label, id) click(label, function() return centreOf(widgetOf(id)) end) end
        local function clickOption(label, i)
            click(label, function()
                local w = widgetOf("#dd:o" .. i)
                return centreOf(w and try(function() return w.Btn end) or w)
            end)
        end
        -- near the bottom right corner of the list's full-screen backdrop: far from every card and control
        local function clickOutside(label)
            click(label, function()
                local rec = C().windows["#dd"]
                local w = rec and rec.ref and try(function() return C().deref(rec.ref) end)
                local r = w and X.absR(w)
                if r and r.r > r.l then return math.floor(r.r - (r.r - r.l) * 0.08), math.floor(r.b - (r.b - r.t) * 0.12) end
            end)
        end
        local function waitList(label, want)
            step("wm: " .. label, function()
                return function() return listOpen() == want end, 8, label .. (want and " list open" or " list closed")
            end)
            settle(label, 0.8)
        end
        local function openDDWindow(label, over)
            step("wm: " .. label .. " window", function()
                local ok, res = pcall(ui().screen.open, { id = "WMD", over = over, close = true, size = { w = 700, h = 420 } })
                if not check(ok, "WMDDWINDOW %s the drop-down window opened (%s)", label, ok and "yes" or firstLine(res)) then return end
                DDS.win = res
                if not DDS["wm.d1"] then
                    mkdd("wm.d1", { screen = res, absolute = { anchor = "top-left", x = 0, y = 0 } })
                    DDS.panel = ui().panel.create{ id = "wm.pan", place = { screen = res, absolute = { anchor = "top-left", x = 0, y = 200 } } }
                    mkdd("wm.d2", { panel = DDS.panel })
                end
            end)
            step("wm: " .. label .. " controls", function()
                return function() return centreOf(widgetOf("wm.d1")) ~= nil and centreOf(widgetOf("wm.d2")) ~= nil end, 8, label .. " the drop-downs are drawn"
            end)
            settle(label .. " window", 0.8)
        end
        local function removeDDs()
            step("wm: drop-downs removed", function()
                for _, id in ipairs({ "wm.d1", "wm.d2" }) do
                    if DDS[id] then ui().dropdown.remove(DDS[id]) DDS[id] = nil end
                end
                if DDS.panel then ui().panel.remove(DDS.panel) DDS.panel = nil end
            end)
        end
        -- the list closed with no choice: the window stays, focus on the control, the cursor on, no onChange
        local function dismissed(tag, line, id, how)
            step("wm: " .. tag .. " " .. line .. " check", function()
                check(not listOpen() and not ddOpenNow(id) and ui().screen.isOpen(DDS.win) and stats().focus == id and changes(id) == DDS.n0 and cursor() == true,
                    "%s %s %s closed only the list: the window is open (%s), focus on %s, onChange %d more, the cursor on (%s)", line, tag, how,
                    tostring(ui().screen.isOpen(DDS.win)), tostring(stats().focus), changes(id) - DDS.n0, tostring(cursor()))
            end)
        end
        local function ddSuite(tag)
            openDDWindow(tag .. " dd", OVER)
            -- mouse
            clickDD(tag .. " d1", "wm.d1")
            waitList(tag .. " mouse open", true)
            shot("wm-dd-" .. tag)
            step("wm: " .. tag .. " mouse open check", function()
                DDS.n0 = changes("wm.d1")
                check(ddOpenNow("wm.d1") and stats().focus == "#dd:o1", "WMDDOPEN %s a real click opened the list of the drop-down in the window over the match (focus %s)", tag, tostring(stats().focus))
            end)
            clickOption(tag .. " option 2", 2)
            waitList(tag .. " mouse chosen", false)
            step("wm: " .. tag .. " mouse check", function()
                check(value("wm.d1") == 2 and changes("wm.d1") == DDS.n0 + 1 and stats().focus == "wm.d1" and ui().screen.isOpen(DDS.win) and cursor() == true,
                    "WMDDMOUSE %s a click chose option %s: onChange %d time, focus on %s, the cursor on (%s)", tag, tostring(value("wm.d1")), changes("wm.d1") - DDS.n0,
                    tostring(stats().focus), tostring(cursor()))
            end)
            -- keyboard, on the drop-down in the panel
            step("wm: " .. tag .. " keys focus", function()
                DDS.n0 = changes("wm.d2")
                check(require(LOWER .. ".ui.focus").focusOn(C().els["wm.d2"]) == true, "WMDDFOCUS %s focus put on the drop-down in the panel", tag)
                return msAfter(0.6), 3
            end)
            key(tag .. " Enter opens", "ENTER")
            waitList(tag .. " keys open", true)
            shot("wm-dd-panel-" .. tag)
            key(tag .. " list Down", "DOWN")
            settle(tag .. " down", 0.6)
            key(tag .. " list Enter", "ENTER")
            waitList(tag .. " keys chosen", false)
            step("wm: " .. tag .. " keys check", function()
                check(value("wm.d2") == 2 and changes("wm.d2") == DDS.n0 + 1 and stats().focus == "wm.d2" and ui().screen.isOpen(DDS.win) and cursor() == true,
                    "WMDDKEYS %s Enter, Down, Enter chose option %s: onChange %d time, focus on %s, the cursor on (%s)", tag, tostring(value("wm.d2")),
                    changes("wm.d2") - DDS.n0, tostring(stats().focus), tostring(cursor()))
            end)
            -- Escape
            clickDD(tag .. " d1 for Escape", "wm.d1")
            waitList(tag .. " escape open", true)
            step("wm: " .. tag .. " escape before", function() DDS.n0 = changes("wm.d1") end)
            key(tag .. " list Escape", "ESCAPE")
            waitList(tag .. " escape closed", false)
            dismissed(tag, "WMDDESC", "wm.d1", "Escape")
            -- a click outside
            clickDD(tag .. " d2 for outside", "wm.d2")
            waitList(tag .. " outside open", true)
            step("wm: " .. tag .. " outside before", function() DDS.n0 = changes("wm.d2") end)
            clickOutside(tag .. " outside")
            waitList(tag .. " outside closed", false)
            dismissed(tag, "WMDDOUT", "wm.d2", "a click outside")
            -- the window goes with the list open
            clickDD(tag .. " d1 for close", "wm.d1")
            waitList(tag .. " gone open", true)
            step("wm: " .. tag .. " close the window", function()
                DDS.n0 = changes("wm.d1")
                ui().screen.close(DDS.win)
                return msAfter(0.8), 4
            end)
            step("wm: " .. tag .. " gone check", function()
                check(not listOpen() and not ddOpenNow("wm.d1") and not ui().screen.isOpen(DDS.win) and changes("wm.d1") == DDS.n0 and cursor() == false,
                    "WMDDGONE %s closing the window closed its open list and itself: onChange %d more, the cursor off (%s)", tag, changes("wm.d1") - DDS.n0, tostring(cursor()))
            end)
            openPM(tag .. " dd game")
            step("wm: " .. tag .. " dd game check", function() check(pm() ~= nil, "WMDDGAME %s Escape opens the pause menu afterwards (game input is back)", tag) end)
            -- a window over the pause menu (opened while it is up)
            openDDWindow(tag .. " pm dd", "pauseMenu")
            clickDD(tag .. " pm window d1", "wm.d1")
            waitList(tag .. " pm window open", true)
            shot("wm-dd-pmwin-" .. tag)
            step("wm: " .. tag .. " pm window before", function() DDS.n0 = changes("wm.d1") end)
            key(tag .. " pm window list Escape", "ESCAPE")
            waitList(tag .. " pm window closed", false)
            step("wm: " .. tag .. " pm window check", function()
                check(ui().screen.isOpen(DDS.win) and pm() ~= nil and stats().focus == "wm.d1" and changes("wm.d1") == DDS.n0,
                    "WMDDPMWIN %s in a window over the pause menu the list opened and closed: the window and the pause menu stay (%s), focus on %s", tag,
                    tostring(pm() ~= nil), tostring(stats().focus))
                ui().screen.close(DDS.win)
            end)
            removeDDs()
            settle(tag .. " pm window gone", 0.8)
            -- directly on the pause menu (a game screen: as before)
            step("wm: " .. tag .. " pm direct", function()
                mkdd("wm.pm", { host = "pauseMenu", corner = "bottom-left" })
                return function() return centreOf(widgetOf("wm.pm")) ~= nil end, 8, tag .. " the drop-down on the pause menu is drawn"
            end)
            settle(tag .. " pm direct", 0.8)
            clickDD(tag .. " pm direct", "wm.pm")
            waitList(tag .. " pm direct open", true)
            shot("wm-dd-pm-" .. tag)
            clickOption(tag .. " pm direct option 2", 2)
            waitList(tag .. " pm direct chosen", false)
            step("wm: " .. tag .. " pm direct check", function()
                check(value("wm.pm") == 2 and changes("wm.pm") == 1 and holds("wm.pm") and pm() ~= nil,
                    "WMDDPM %s directly on the pause menu: option %s chosen, onChange %d time, focus on the control (%s), the pause menu open", tag,
                    tostring(value("wm.pm")), changes("wm.pm"), tostring(holds("wm.pm")))
                ui().dropdown.remove(DDS["wm.pm"])
                DDS["wm.pm"] = nil
                local r = prop(pm(), "UI_Button_Master")
                if v(r) then pcall(function() r:SetKeyboardFocus() end) end
                return msAfter(0.6), 3
            end)
            key(tag .. " dd pm Escape", "ESCAPE")
            step("wm: " .. tag .. " dd pm closed", function() return function() return pm() == nil end, 8, tag .. " pause menu closed" end)
            settle(tag .. " dd done", 0.8)
        end

        -- ---------------------------------------------------------------- the run
        X.waitWorld("menu1", "NewMainMenu", 120)
        step("menu1: startup screen", function()
            local deadline = os.clock() + 60
            return function() return liveOf("UI_Startup_C") ~= nil or liveOf(MENU_SHORT) ~= nil or os.clock() > deadline end, 65, "startup screen"
        end)
        step("menu1: startup settle", function() return msAfter(2), 4 end)
        step("menu1: startup", function()
            if liveOf(MENU_SHORT) then return end
            local done = X.request("key ENTER")
            local deadline, tries = os.clock() + 15, 1
            return function()
                if liveOf(MENU_SHORT) then return true end
                if os.clock() > deadline and done() and tries < 4 then
                    tries, deadline = tries + 1, os.clock() + 15
                    done = X.request("key ENTER")
                end
                return false
            end, 70, "menu after Enter"
        end)
        step("menu1: refused", function()
            local ok, err = pcall(ui().screen.open, { id = "WM", over = OVER })
            check(not ok and tostring(err):find("the match is not open", 1, true) ~= nil and not wopen(),
                "WMMENU a window over the match is refused at the title screen (%s)", ok and "it opened" or firstLine(err))
        end)
        -- ticket 55: the title menu's list, the reference the in-match ones are judged against
        openDDWindow("title", nil)
        clickDD("title d1", "wm.d1")
        waitList("title open", true)
        shot("wm-dd-title")
        step("wm: title before", function() DDS.n0 = changes("wm.d1") end)
        key("title list Escape", "ESCAPE")
        waitList("title closed", false)
        step("wm: title check", function()
            check(ui().screen.isOpen(DDS.win) and stats().focus == "wm.d1" and changes("wm.d1") == DDS.n0,
                "WMDDTITLE in a window over the title menu the list opened and closed: the window stays, focus on %s", tostring(stats().focus))
            ui().screen.close(DDS.win)
        end)
        removeDDs()
        settle("title dd gone", 0.8)
        step("wm: watch", function()
            S.wtok = ui().screen.watch(function(_, info)
                S.wev[#S.wev + 1] = { event = info.event, id = info.id, reason = info.reason }
                say("WMEVENT %d %s id=%s reason=%s", #S.wev, tostring(info.event), tostring(info.id), tostring(info.reason))
            end)
        end)
        -- the lobby: a local listen map (no session)
        X.travel("lobby", X.MATCH_MAP, "listen")
        X.waitWorld("lobby", "SmallMap", 150)
        X.touchdown("lobby")
        step("lobby: hud", function() return function() return X.core().ui.hud.isVisible() end, 120, "HUD visible" end)
        settle("lobby", 4)
        WM.cases("lobby")
        WM.offThreadStep("lobby")
        suite("lobby")
        ddSuite("lobby")
        -- the lobby ends and the match starts on the same map (no map change): the suite again, in the match
        X.lobbyOver("wm")
        step("match: settle", function() return msAfter(12), 16, "the match character" end)
        WM.cases("match")
        WM.offThreadStep("match")
        suite("match")
        ddSuite("match")
        -- a map change with a window open: the map is opened again (travel); the window closes once, reason parent
        openWindow("parent", false)
        settle("parent open", 1)
        step("wm: parent open check", function() S.p0 = nClosed("WM") check(wopen() and cursor() == true, "WMPARENTOPEN a window over the match is open before the map change") end)
        step("wm: parent drop-down", function()
            mkdd("wm.p", { screen = S.wh, absolute = { anchor = "top-left", x = 0, y = 80 } })
            return function() return centreOf(widgetOf("wm.p")) ~= nil end, 8, "the drop-down in the window is drawn"
        end)
        clickDD("parent dd", "wm.p")
        waitList("parent dd open", true)
        X.travel("parent", X.MATCH_MAP, "listen")
        step("wm: closed by the map change", function() return function() return nClosed("WM") > S.p0 end, 90, "the window closed with the map change" end)
        settle("parent new map", 6)
        step("wm: parent check", function()
            check(nClosed("WM") == S.p0 + 1 and last().reason == "parent" and not wopen(),
                "WMPARENT the window closed once with reason %s at the map change (closes=%d) and nothing is left open", tostring(last().reason), nClosed("WM") - S.p0)
        end)
        step("wm: parent state", function()
            check(cursor() == false, "WMPARENTCURSOR the new map's cursor is as the game set it (off), core left it alone (%s)", tostring(cursor()))
        end)
        step("wm: parent drop-down check", function()
            -- the game takes this reopen through its warmup to the title menu, so there is no pause menu to open here
            check(not listOpen() and not ddOpenNow("wm.p") and changes("wm.p") == 0 and cursor() == false,
                "WMDDMAP the map change closed the open list with the window: onChange %d, the cursor as the game set it (%s)", changes("wm.p"), tostring(cursor()))
        end)
        step("wm: done", function()
            ui().dropdown.remove(DDS["wm.p"])
            ui().screen.unwatch(S.wtok)
            say("WMDONE lobby and match suites finished")
        end)
    end

    return WM
end
