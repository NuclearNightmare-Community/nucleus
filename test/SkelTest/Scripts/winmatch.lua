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
            if phase:match("^menu") then
                -- a title-screen menu is up: nothing to open over
                case(P .. "notopen", "ui.screen.open{ over = 'match' } [title menu open]", f(open, { id = "wmx", over = OVER }),
                    E.err(SO .. "the match is not open (a window over it opens only in the lobby or in a match: no title-screen menu, a local player)"))
            else
                -- a match: opens and closes cleanly (control)
                case(P .. "open-ctl", "ui.screen.open{ over = 'match' } then screen.close [match; control]", function()
                    local h = open{ id = "wmctl", over = OVER }
                    U.screen.close(h)
                    return true
                end, E.ret("true", function(r) return r[1] == true end))
            end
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
        -- a map change with a window open: the lobby ends and the match loads
        openWindow("parent", false)
        settle("parent open", 1)
        step("wm: parent open check", function() S.p0 = nClosed("WM") check(wopen() and cursor() == true, "WMPARENTOPEN a window over the match is open in the lobby before the map change") end)
        X.lobbyOver("wm")
        step("match: closed by the map change", function() return function() return nClosed("WM") > S.p0 end, 60, "the window closed with the map change" end)
        step("match: settle", function() return msAfter(12), 16, "the match character" end)
        step("wm: parent check", function()
            check(nClosed("WM") == S.p0 + 1 and last().reason == "parent" and not wopen() and cursor() == false,
                "WMPARENT the lobby's window closed once with reason %s at the map change (closes=%d), nothing left open, cursor %s", tostring(last().reason), nClosed("WM") - S.p0, tostring(cursor()))
        end)
        WM.cases("match")
        WM.offThreadStep("match")
        suite("match")
        step("wm: done", function()
            ui().screen.unwatch(S.wtok)
            say("WMDONE lobby and match suites finished")
        end)
    end

    return WM
end
