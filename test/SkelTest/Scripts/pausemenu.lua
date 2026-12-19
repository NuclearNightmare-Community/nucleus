-- <Core>SkelTest's pause-menu part (core story 62: core.ui.game's second screen, `pauseMenu`, and a window over it),
-- loaded by main.lua with dofile after gamescreen.lua (main.lua is at Lua's 200-locals limit). Takes main.lua's helpers
-- plus GS (gamescreen.lua's module, for its shared helpers) and returns:
--   cases(phase)    the pm-* bad-input cases as one step (both worlds: menu1 has a title menu, match1 none)
--   offThread(P)    the new paths off the game thread (inside main.lua's LoopAsync block)
--   build()         the pausemenu scenario, written for the VM at 1280x720 (run.ps1 -Target vm, single player, no host-PC
--                   run, no session: the lobby is a local listen map like items): the lobby (touchdown), then
--                     PMSTOCK  one open with nothing on pauseMenu (no watcher, no element): the root's child count is the
--                              stock tree's (16: V8.2.3's json, confirmed on V8.3.7 by this scenario; the pause menu's CanvasPanel_21 slots) and no core widget is
--                              in it; Tab, the arrows and Enter on RESUME recorded (PMKEYS stock);
--                     then a watcher, a text (top-right), a text inside VerticalBox_74 (index 2: after its first child) and
--                     a notice (bottom-right) on pauseMenu, a screenshot of the first open, the same keys (PMKEYS: the same
--                     focus names as the stock record), Escape and BackSpace each closing it, three real open/close cycles
--                     (one opened and closed each, a new widget each open), a window over it opened from `opened` (focus
--                     after 0.5 s, Escape closes the window with reason close and leaves the pause menu open, focus on
--                     RESUME, a second Escape closes the pause menu), a window open when the game's RESUME handler runs
--                     (reason parent, cursor hidden, game input again: Escape opens the pause menu), a container missing
--                     from the pause menu (hidden, one WARN);
--                   then lobbyOver and the same in the match (the elements and the windows; the keys only in the lobby).
-- Never keeps a UObject across steps: each step finds what it needs again; only paths, names and counts are kept.
-- Gamepad (Start opens it, B and Escape close the window first, Start closes the pause menu) is the user's hand check.
return function(X, GS)
    local PM = {}
    local case, E, step, check, say, CORE = X.case, X.E, X.step, X.check, X.say, X.CORE
    local U8 = GS.util
    local try, v, prop, pathOf, fname, str, msAfter, liveOf, rootOf, firstLine =
        U8.try, U8.v, U8.prop, U8.pathOf, U8.fname, U8.str, U8.msAfter, U8.liveOf, U8.rootOf, U8.firstLine
    local LOWER = CORE:lower()
    local HOST = "pauseMenu"
    local PM_SHORT, MENU_SHORT = "UI_NuclearPauseMenu_C", U8.MENU_SHORT
    local STOCK_CHILDREN = 16 -- CanvasPanel_21's slots in UI_NuclearPauseMenu.json (V8.2.3's cooked tree; the run confirmed 16 on V8.3.7)
    local RESUME_FN = "BndEvt__UI_NuclearPauseMenu_UI_Button_Master_K2Node_ComponentBoundEvent_2_CommonButtonBaseClicked__DelegateSignature"
    local function core() return X.core() end

    -- ---------------------------------------------------------------- bad input
    function PM.cases(phase)
        step(phase .. ": pause menu cases", function()
            local U = core().ui
            local G = U.game
            if not check(type(G) == "table", "CASE %s.pm core.ui.game exists", phase) then return end
            local P = phase .. ".pm-"
            local FN = LOWER .. ".ui.game."
            local SO = LOWER .. ".ui.screen.open: "
            local PL = LOWER .. ".ui.place: "
            local f = function(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
            local nop = function() end
            local VALID = "(valid: createServer, pauseMenu)"
            local open = U.screen.open
            -- the host as a name: watch, isOpen and their errors
            case(P .. "watch-bad", "ui.game.watch('pause', fn)", f(G.watch, "pause", nop), E.err(FN .. "watch: unknown game screen 'pause' " .. VALID))
            case(P .. "isopen-bad", "ui.game.isOpen('PauseMenu')", f(G.isOpen, "PauseMenu"), E.err(FN .. "isOpen: unknown game screen 'PauseMenu' " .. VALID))
            case(P .. "isopen-closed", "ui.game.isOpen('pauseMenu') [closed]", f(G.isOpen, HOST), E.ret("false", function(r) return r.n == 1 and r[1] == false end))
            local tok
            case(P .. "watch-closed", "ui.game.watch('pauseMenu', fn) [closed; control]", function() tok = G.watch(HOST, nop) return tok end,
                E.ret("an integer token", function(r) return math.type(r[1]) == "integer" end))
            if tok then case(P .. "unwatch-ok", "ui.game.unwatch(<its token>)", f(G.unwatch, tok), E.none) end
            -- a window over it while it is closed (the title menu may or may not be open: the pause menu needs neither)
            case(P .. "over-closed", "ui.screen.open{ id = 'pmx', over = 'pauseMenu' } [closed]", f(open, { id = "pmx", over = HOST }),
                E.err(SO .. "the pauseMenu screen is not open (a window over it opens only while it is)"))
            local cdo = StaticFindObject("/Script/Engine.Default__GameplayStatics")
            local deadObj = StaticFindObject("/Script/Engine.Default__NucleusNoSuchObject62")
            case(P .. "ret-table", "ui.screen.open{ over = 'pauseMenu', returnTo = {} }", f(open, { id = "pmx", over = HOST, returnTo = {} }), E.err(SO .. "returnTo must be a widget or nil, got table"))
            case(P .. "ret-num", "ui.screen.open{ over = 'pauseMenu', returnTo = 5 }", f(open, { id = "pmx", over = HOST, returnTo = 5 }), E.err(SO .. "returnTo must be a widget or nil, got 5"))
            case(P .. "ret-dead", "ui.screen.open{ over = 'pauseMenu', returnTo = <a StaticFindObject miss> }", f(open, { id = "pmx", over = HOST, returnTo = deadObj }), E.err(SO .. "returnTo is not a live object"))
            case(P .. "ret-cdo", "ui.screen.open{ over = 'pauseMenu', returnTo = <GameplayStatics CDO> }", f(open, { id = "pmx", over = HOST, returnTo = cdo }), E.err(SO .. "returnTo is not a widget"))
            -- the hosts that bind keys refuse it
            case(P .. "tabs", "game.tabs.create{ host = 'pauseMenu' }", f(U.game.tabs.create, { id = "pmtabs", host = HOST, container = "VerticalBox_74", tabs = { { id = "a", label = "A" } },
                groups = { a = { "Overlay_28" } }, selected = "a", onSelect = nop }),
                E.err(LOWER .. ".ui.game.tabs.create: the pauseMenu screen has no tab bar (its keys stay the game's; use a window over it for key-driven UI; screens with a tab bar: createServer)"))
            case(P .. "hints", "hints.create{ place.host = 'pauseMenu' }", f(U.hints.create, { id = "pmh", place = { host = HOST, container = "VerticalBox_74", at = "end" }, items = {}, back = nop }),
                E.err(LOWER .. ".ui.hints.create: place.host 'pauseMenu' can't hold a hint bar (its back would meet the game's own Escape and Start close; use a window over it for key-driven UI; screens that take one: createServer)"))
            -- placement on it: the same rules as createServer
            case(P .. "place-near", "text.create{ place = { host = 'pauseMenu', near = 'crosshair' } }", f(U.text.create, { id = "pmnear", place = { host = HOST, near = "crosshair" } }),
                E.err(PL .. "near is not available on host 'pauseMenu' (corner or absolute)"))
            case(P .. "place-region", "text.create{ place = { host = 'pauseMenu', corner, region = 'map' } }", f(U.text.create, { id = "pmreg", place = { host = HOST, corner = "top-left", region = "map" } }),
                E.err(PL .. "region is not available on host 'pauseMenu' (journal only)"))
            case(P .. "container-num", "text.create{ place = { host = 'pauseMenu', container = 5, at = 'end' } }", f(U.text.create, { id = "pmcont", text = "x", place = { host = HOST, container = 5, at = "end" } }),
                E.err(PL .. "container must be a game widget's name (a string), got 5"))
            -- a container that isn't in the pause menu: created (it can't be known before the screen opens), hidden at the open
            case(P .. "container-missing", "text.create{ place = { host = 'pauseMenu', container = 'Nope_1', at = 'end' } } [closed; control]", function()
                local h = U.text.create{ id = "pmnope", text = "x", place = { host = HOST, container = "Nope_1", at = "end" } }
                U.text.remove(h)
                return true
            end, E.ret("true", function(r) return r[1] == true end))
            case(P .. "elements", "ui.elements('pauseMenu')", f(U.elements, HOST), E.ret("an empty table", function(r) return type(r[1]) == "table" and next(r[1]) == nil end))
            case(P .. "has", "core.has('ui.game.pauseMenu'), core.has('ui.screen.overPause')", function() return core().has("ui.game.pauseMenu"), core().has("ui.screen.overPause") end,
                E.ret("true, true", function(r) return r[1] == true and r[2] == true end))
        end)
    end

    function PM.offThreadStep(phase)
        step(phase .. ": pause menu off-thread cases", function()
            local done = false
            LoopAsync(10, function()
                local ok, err = pcall(PM.offThread, phase .. ".")
                if not ok then check(false, "CASE %s.off-pm off-thread block threw: %s", phase, firstLine(err)) end
                done = true
                return true
            end)
            return function() return done end, 10, "pause menu off-thread cases"
        end)
    end

    function PM.offThread(P)
        local U = core().ui
        if type(U.game) ~= "table" then return end
        case(P .. "off-pm-watch", "ui.game.watch('pauseMenu', fn) [off thread]", function() return U.game.watch(HOST, function() end) end, E.err(LOWER .. ".ui.game.watch called off the game thread"))
        case(P .. "off-pm-isopen", "ui.game.isOpen('pauseMenu') [off thread]", function() return U.game.isOpen(HOST) end, E.err(LOWER .. ".ui.game.isOpen called off the game thread"))
        case(P .. "off-pm-over", "ui.screen.open{ over = 'pauseMenu' } [off thread]", function() return U.screen.open{ id = "pmx", over = HOST } end, E.err(LOWER .. ".ui.screen.open called off the game thread"))
    end

    -- ---------------------------------------------------------------- the scenario
    function PM.build()
        local S = { ev = {}, wev = {}, textPaths = {}, stock = {}, keys = {}, windows = 0 }
        local function count(e) local n = 0 for _, x in ipairs(S.ev) do if x.event == e then n = n + 1 end end return n end
        local function pm() return liveOf(PM_SHORT) end
        local function resume(s) return prop(s or pm(), "UI_Button_Master") end
        local function ui() return core().ui end
        local function stats() return require(LOWER .. ".ui.screen").stats() end -- diagnostic copy, not on core.ui
        local function lastW() return S.wev[#S.wev] or {} end
        local function wopen() return S.wh ~= nil and ui().screen.isOpen(S.wh) end
        local function holds(w)
            return v(w) and (try(function() return w:HasKeyboardFocus() end) == true or try(function() return w:HasFocusedDescendants() end) == true)
        end
        local function key(label, k) step("pm: key " .. label, function() return X.request("key " .. k), 30, "key " .. k end) end
        local function shot(label) step("pm: shot " .. label, function() return X.request("shot " .. label), 30, "screenshot " .. label end) end
        local function settle(label, sec) step("pm: settle " .. label, function() return msAfter(sec), sec + 3 end) end
        -- The widget under the pause menu's root that holds keyboard focus (the deepest one with focus, else the deepest
        -- ancestor of it), by name; a core widget by its class ("core:<class>"). Bounded walk; panels only.
        local function focusName()
            local s = pm()
            local root = s and rootOf(s)
            if not root then return "<no pause menu>" end
            local st, n, best = { root }, 0, nil
            while #st > 0 and n < 800 do
                local w = table.remove(st)
                n = n + 1
                local nm = fname(w)
                local cls = try(function() return w:GetClass():GetFName():ToString() end) or "?"
                if cls:find("^WBP_" .. CORE) then nm = "core:" .. cls end
                if try(function() return w:HasKeyboardFocus() end) == true then return nm end
                if try(function() return w:HasFocusedDescendants() end) == true then best = nm end
                local okC, c = pcall(function() return w:GetChildrenCount() end)
                for i = (okC and c or 0) - 1, 0, -1 do
                    local okW, ch = pcall(function() return w:GetChildAt(i) end)
                    if okW and v(ch) then st[#st + 1] = ch end
                end
            end
            return best or "<none>"
        end
        -- The root's child count and how many widgets of core are under it (bounded walk; user widgets not entered).
        local function rootFacts()
            local s = pm()
            local root = s and rootOf(s)
            if not root then return nil end
            local kids = try(function() return root:GetChildrenCount() end) or -1
            local st, n, coreN = { root }, 0, 0
            while #st > 0 and n < 800 do
                local w = table.remove(st)
                n = n + 1
                local cls = try(function() return w:GetClass():GetFName():ToString() end) or "?"
                if cls:find("^WBP_" .. CORE) then coreN = coreN + 1 end
                local okC, c = pcall(function() return w:GetChildrenCount() end)
                for i = 0, (okC and c or 0) - 1 do
                    local okW, ch = pcall(function() return w:GetChildAt(i) end)
                    if okW and v(ch) then st[#st + 1] = ch end
                end
            end
            return kids, coreN
        end
        -- Escape opens the pause menu: waits for a live one (a second Escape once if the first found none).
        local function openPM(tag)
            step("pm: " .. tag .. " Escape (open)", function() S.opens0 = count("opened") return X.request("key ESCAPE"), 30, "key ESCAPE" end)
            step("pm: " .. tag .. " live", function()
                local deadline, again = os.clock() + 6, false
                return function()
                    if pm() ~= nil then return true end
                    if os.clock() > deadline and not again then again = true; deadline = os.clock() + 8; X.request("key ESCAPE") end
                    return false
                end, 18, tag .. " the pause menu is live"
            end)
        end
        local function closedWait(tag, n)
            step("pm: " .. tag .. " closed", function() return function() return pm() == nil and count("closed") >= n end, 8, tag .. " closed" end)
        end

        -- ---- the watcher and the elements (made once, after the stock open)
        local function makeElements()
            step("pm: elements", function()
                local U = ui()
                S.tok = U.game.watch(HOST, function(s, info)
                    S.ev[#S.ev + 1] = { event = info.event, path = info.path, reason = info.reason, host = info.host, hasScreen = s ~= nil }
                    say("PMEVENT %d %s host=%s path=%s reason=%s", #S.ev, tostring(info.event), tostring(info.host), tostring(info.path), tostring(info.reason))
                    if info.event == "opened" and S.windowOnOpen and s ~= nil and not S.wopened then
                        S.wopened = true
                        local h = S.wh
                        local ok, res = pcall(U.screen.open, { id = "PMW", over = HOST, returnTo = prop(s, "UI_Button_Master") })
                        if ok then
                            S.wh = res
                            if not S.wcheck then
                                S.wcheck = U.checkbox.create{ id = "pm-wcheck", place = { screen = res, corner = "top-left" }, onChange = function() end }
                            end
                            say("PMWINDOW opened over the pause menu from its opened callback")
                        else
                            say("PMWINDOW screen.open over pauseMenu raised: %s", firstLine(res))
                        end
                    end
                end)
                S.wtok = U.screen.watch(function(_, info)
                    S.wev[#S.wev + 1] = { event = info.event, id = info.id, reason = info.reason }
                    say("PMWEVENT %d %s id=%s reason=%s", #S.wev, tostring(info.event), tostring(info.id), tostring(info.reason))
                end)
                S.text = U.text.create{ id = "pm-text", text = "SKEL PAUSE", place = { host = HOST, corner = "top-right" } }
                S.row = U.text.create{ id = "pm-row", text = "SKEL ROW", place = { host = HOST, container = "VerticalBox_74", at = "end" } }
                S.note = U.notice.create{ id = "pm-note", level = "info", text = "SKEL NOTICE", place = { host = HOST, corner = "bottom-right" } }
                S.nope = U.text.create{ id = "pm-nope", text = "NOPE", place = { host = HOST, container = "Nope_1", at = "end" } }
                check(S.tok ~= nil and S.text ~= nil and S.row ~= nil and S.note ~= nil and S.nope ~= nil,
                    "PMSETUP a watcher, a text, a text in VerticalBox_74, a notice and a text in a missing container on pauseMenu")
            end)
        end
        -- The elements of the open pause menu: the text and the notice in its root canvas, the row in VerticalBox_74 (second
        -- place when it has two children), none of them twice, a new text widget on each open; the missing container's text
        -- is not shown.
        local function attached(tag, n)
            step("pm: " .. tag .. " attached " .. n, function()
                local s = pm()
                local canvas = s and rootOf(s)
                local vb = prop(s, "VerticalBox_74")
                local tw, nT, nN, rw, nR = nil, 0, 0, nil, 0
                if canvas then tw, nT = X.taggedIn(canvas, "pm-text") end
                nN = ui().notice.isShown(S.note) and 1 or 0
                if vb then rw, nR = X.taggedIn(vb, "pm-row") end
                local tp = pathOf(tw)
                local new = tp ~= nil and not S.textPaths[tp]
                if tp then S.textPaths[tp] = true end
                local idx, kids = -1, vb and (try(function() return vb:GetChildrenCount() end) or -1) or -1
                for i = 0, kids - 1 do
                    local c = try(function() return vb:GetChildAt(i) end)
                    if v(c) and pathOf(c) == pathOf(rw) then idx = i end
                end
                local e = S.ev[#S.ev]
                check(e ~= nil and e.event == "opened" and e.host == HOST and e.path == pathOf(s) and fname(canvas) == "CanvasPanel_21" and nT == 1 and nN == 1 and nR == 1 and new
                    and idx == kids - 1 and ui().text.isShown(S.text) and not ui().text.isShown(S.nope),
                    "PMOPENED %s %d: opened path=%s, text and notice once each in %s (%d, %d), the row once in VerticalBox_74 at index %d of %d (want the last: after the game's first child, the only one with a single player), a new text widget %s, shown=%s, the missing container's text hidden=%s",
                    tag, n, tostring(e and e.path), fname(canvas), nT, nN, idx, kids, tostring(tp), tostring(ui().text.isShown(S.text)), tostring(not ui().text.isShown(S.nope)))
            end)
        end

        -- ---- the keys: Tab, the arrows, Enter on RESUME; the focused widget after each, into S.keys[tag]
        local KEYSEQ = { "TAB", "DOWN", "DOWN", "UP", "RIGHT", "LEFT" }
        local function keySequence(tag)
            S.keys[tag] = { initial = nil }
            step("pm: " .. tag .. " keys initial", function() S.keys[tag].initial = focusName() say("PMKEYS %s initial focus=%s", tag, S.keys[tag].initial) end)
            for i, k in ipairs(KEYSEQ) do
                key(tag .. " " .. k .. " " .. i, k)
                step("pm: " .. tag .. " keys read " .. i, function() return msAfter(0.4), 3 end)
                step("pm: " .. tag .. " keys focus " .. i, function()
                    local nm = focusName()
                    S.keys[tag][i] = nm
                    say("PMKEYS %s key=%s focus=%s", tag, k, nm)
                end)
            end
            -- Enter on RESUME (focus put there first, the same in both runs): the game closes the pause menu
            step("pm: " .. tag .. " keys resume", function()
                local r = resume()
                local ok = v(r) and pcall(function() r:SetKeyboardFocus() end)
                S.keys[tag].resumeOk = ok
                return msAfter(0.5), 3
            end)
            key(tag .. " ENTER", "ENTER")
            step("pm: " .. tag .. " keys enter closed", function() return function() return pm() == nil end, 6, tag .. " Enter on RESUME closed it" end)
            step("pm: " .. tag .. " keys enter check", function()
                S.keys[tag].enterCloses = pm() == nil
                say("PMKEYS %s ENTER on RESUME: closed=%s", tag, tostring(S.keys[tag].enterCloses))
            end)
        end

        -- ---- everything in one world (tag lobby or match)
        local function suite(tag)
            local nOpen = 0
            local function cycle(n)
                if tag == "lobby" and n == 2 then
                    step("pm: theme polar-night", function() S.themeWas = ModRef:GetSharedVariable(LOWER .. ".ui.theme") ModRef:SetSharedVariable(LOWER .. ".ui.theme", "polar-night") end)
                    settle("pm theme", 1.5)
                end
                openPM(tag .. " cycle " .. n)
                step("pm: " .. tag .. " cycle " .. n .. " opened", function() return function() return count("opened") >= S.base + n end, 10, tag .. " opened " .. n end)
                attached(tag, n)
                if tag == "lobby" and n == 1 then settle("pm fit", 1.5) shot("pm-open") end
                -- release 15 polish story 2 (PMFIT): the strip behind RESUME / OPTIONS / LEAVE ends where the buttons end, in the
                -- stock theme (cycle 1) and under Polar Night (cycle 2: the setting is made before this open, so the general
                -- restyler styles this new menu in front of its backlog)
                if tag == "lobby" and (n == 1 or n == 2) then
                    if n == 2 then settle("pm polar", 2.5) end
                    step("pm: panel fit " .. n, function()
                        local s = pm()
                        local root = s and rootOf(s)
                        local function find(nm)
                            local st2, k2 = { root }, 0
                            while #st2 > 0 and k2 < 800 do
                                local w = table.remove(st2)
                                k2 = k2 + 1
                                if fname(w) == nm then return w end
                                local okC, c = pcall(function() return w:GetChildrenCount() end)
                                for i = (okC and c or 0) - 1, 0, -1 do
                                    local okW, ch = pcall(function() return w:GetChildAt(i) end)
                                    if okW and v(ch) then st2[#st2 + 1] = ch end
                                end
                            end
                        end
                        local ov, bar = root and find("Overlay_0"), root and find("HorizontalBox_85")
                        local slotW = ov and try(function() return ov.Slot:GetSize().X end)
                        local barW = bar and try(function() bar:ForceLayoutPrepass() return bar:GetDesiredSize().X end)
                        check(slotW ~= nil and barW ~= nil and math.abs(slotW - barW) < 1, "PMFIT %s the panel behind RESUME / OPTIONS / LEAVE is %s units wide, the buttons %s", n == 1 and "stock" or "polar-night", tostring(slotW), tostring(barW))
                    end)
                    if n == 2 then shot("pm-open-polar-night") end
                end
                key(tag .. " cycle " .. n .. " Escape", "ESCAPE")
                step("pm: " .. tag .. " cycle " .. n .. " closed", function() return function() return pm() == nil and count("closed") >= S.base + n end, 10, tag .. " closed " .. n end)
                if tag == "lobby" and n == 2 then
                    step("pm: theme back", function() ModRef:SetSharedVariable(LOWER .. ".ui.theme", S.themeWas == nil and "auto" or S.themeWas) end)
                end
            end
            step("pm: " .. tag .. " base", function() S.base = count("opened") end)
            for n = 1, 3 do cycle(n) end
            step("pm: " .. tag .. " cycles check", function()
                local seen, nn = {}, 0
                for _, e in ipairs(S.ev) do if e.event == "opened" and not seen[e.path] then seen[e.path] = true; nn = nn + 1 end end
                check(count("opened") >= S.base + 3 and count("closed") >= S.base + 3 and count("lost") == 0 and nn >= 3 + 0,
                    "PMCYCLES %s three open/close cycles: opened=%d closed=%d lost=%d distinct paths=%d", tag, count("opened"), count("closed"), count("lost"), nn)
            end)
            -- BackSpace closes it too (the game's own close, with core elements in it)
            openPM(tag .. " backspace")
            step("pm: " .. tag .. " backspace opened", function() return function() return count("opened") >= S.base + 4 end, 10, tag .. " opened (backspace)" end)
            key(tag .. " BackSpace", "BACK")
            step("pm: " .. tag .. " backspace closed", function() return function() return pm() == nil and count("closed") >= S.base + 4 end, 10, tag .. " BackSpace closed it" end)
            step("pm: " .. tag .. " backspace check", function()
                check(pm() == nil and count("closed") >= S.base + 4, "PMBACKSPACE %s BackSpace closes the pause menu (closed=%d)", tag, count("closed"))
            end)
            -- a window over it from `opened`: focus after 0.5 s; Escape closes the window, not the pause menu
            step("pm: " .. tag .. " window arm", function() S.windowOnOpen, S.wopened = true, false S.w0 = #S.wev end)
            openPM(tag .. " window")
            step("pm: " .. tag .. " window opened", function() return function() return S.wopened == true and wopen() end, 10, tag .. " window opened over the pause menu" end)
            step("pm: " .. tag .. " window disarm", function() S.windowOnOpen = false end)
            settle(tag .. " window focus", 0.5)
            step("pm: " .. tag .. " window focus check", function()
                local top = ui().screen.top()
                local st = stats()
                check(wopen() and top == S.wh and st.focus == "pm-wcheck" and pm() ~= nil and not holds(resume()),
                    "PMWFOCUS %s the window holds focus 0.5 s after the pause menu opened (top=%s, focus=%s, the pause menu's RESUME holds it: %s)",
                    tag, tostring(top and top.id), tostring(st.focus), tostring(holds(resume())))
            end)
            if tag == "lobby" then shot("pm-window") end
            key(tag .. " window Escape", "ESCAPE")
            step("pm: " .. tag .. " window closed", function() return function() return lastW().event == "closed" and lastW().id == "PMW" end, 6, tag .. " window closed by Escape" end)
            settle(tag .. " window escape", 0.6)
            step("pm: " .. tag .. " window escape check", function()
                local r = stats().returned
                check(lastW().reason == "close" and pm() ~= nil and (r == "returnTo" or r == "resume") and holds(resume()),
                    "PMWESC %s Escape closed the window (reason %s), the pause menu is still open (%s), focus on RESUME (returned=%s, holds=%s)",
                    tag, tostring(lastW().reason), tostring(pm() ~= nil), tostring(r), tostring(holds(resume())))
            end)
            key(tag .. " window second Escape", "ESCAPE")
            step("pm: " .. tag .. " window second closed", function() return function() return pm() == nil end, 8, tag .. " the second Escape closed the pause menu" end)
            step("pm: " .. tag .. " window second check", function() check(pm() == nil, "PMWESC2 %s the second Escape closed the pause menu as stock", tag) end)
            -- a window open when RESUME's own handler runs: the window closes with reason parent, core leaves the input to the game
            step("pm: " .. tag .. " parent arm", function() S.windowOnOpen, S.wopened = true, false S.w1 = #S.wev end)
            openPM(tag .. " parent")
            step("pm: " .. tag .. " parent window", function() return function() return S.wopened == true and wopen() end, 10, tag .. " window opened (parent)" end)
            step("pm: " .. tag .. " parent disarm", function() S.windowOnOpen = false return msAfter(1), 4 end)
            step("pm: " .. tag .. " parent resume", function()
                -- the backdrop covers RESUME, so the game's own click handler runs (the same code a click on it runs)
                local s = pm()
                local r = resume(s)
                local ok, err = pcall(function() s[RESUME_FN](s, r) end)
                say("PMPARENT %s RESUME handler called: %s", tag, ok and "ok" or firstLine(err))
                S.pw0 = #S.wev
                return function()
                    for i = S.pw0, #S.wev do if S.wev[i] and S.wev[i].event == "closed" and S.wev[i].id == "PMW" then return true end end
                    return false
                end, 6, tag .. " window closed after RESUME"
            end)
            step("pm: " .. tag .. " parent check", function()
                local pcs = FindAllOf("BP_NNFirstPersonPlayerController_C") or {}
                local cursor = nil
                for _, p in ipairs(pcs) do if v(p) and try(function() return p:IsLocalController() end) then cursor = try(function() return p.bShowMouseCursor end) break end end
                check(lastW().reason == "parent" and pm() == nil and not wopen() and cursor == false and count("closed") >= 1,
                    "PMPARENT %s the window closed with reason %s when RESUME closed the pause menu; pause menu gone=%s; cursor shown=%s", tag,
                    tostring(lastW().reason), tostring(pm() == nil), tostring(cursor))
            end)
            -- game input again: Escape opens the pause menu (a UI-only mode left over by core would swallow it)
            openPM(tag .. " game input")
            step("pm: " .. tag .. " game input check", function()
                check(pm() ~= nil, "PMGAMEINPUT %s Escape opens the pause menu again after the parent close (the game has the input, no UI-only mode left)", tag)
            end)
            key(tag .. " game input Escape", "ESCAPE")
            step("pm: " .. tag .. " game input closed", function() return function() return pm() == nil end, 8, tag .. " closed" end)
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
        step("menu1: none open", function()
            check(ui().game.isOpen(HOST) == false and pm() == nil, "PMNONE no pause menu at the title screen: isOpen=false")
        end)
        -- the lobby: a local listen map (no session)
        X.travel("lobby", X.MATCH_MAP, "listen")
        X.waitWorld("lobby", "SmallMap", 150)
        X.touchdown("lobby")
        step("lobby: hud", function() return function() return X.core().ui.hud.isVisible() end, 120, "HUD visible" end)
        settle("lobby", 4)
        -- PMSTOCK: nothing on pauseMenu (no watcher, no element): the stock tree
        openPM("stock")
        settle("stock open", 1.2)
        step("pm: stock facts", function()
            local kids, coreN = rootFacts()
            S.stockKids = kids
            check(kids == STOCK_CHILDREN and coreN == 0 and ui().game.isOpen(HOST) == true,
                "PMSTOCK with nothing on pauseMenu the root has %s child(ren) (stock %d) and %s core widget(s) under it; isOpen=%s", tostring(kids), STOCK_CHILDREN, tostring(coreN), tostring(ui().game.isOpen(HOST)))
        end)
        keySequence("stock")
        makeElements()
        -- the first open with elements: the screenshot, the keys again, Escape
        step("pm: base", function() S.base = count("opened") end)
        openPM("first")
        step("pm: first opened", function() return function() return count("opened") >= 1 end, 10, "opened" end)
        attached("first", 1)
        settle("first open", 1)
        shot("pm-elements")
        keySequence("core")
        step("pm: keys compare", function()
            local a, b = S.keys.stock, S.keys.core
            local same = a and b and a.initial == b.initial
            for i = 1, #KEYSEQ do if not (a and b and a[i] == b[i]) then same = false end end
            local la, lb = {}, {}
            for i = 1, #KEYSEQ do la[#la + 1] = tostring(a and a[i]) lb[#lb + 1] = tostring(b and b[i]) end
            check(same and a and b and a.enterCloses == true and b.enterCloses == true,
                "PMKEYS the focus sequence with core's elements on the pause menu equals the stock one (initial %s / %s; stock %s; core %s; Enter on RESUME closes: %s / %s)",
                tostring(a and a.initial), tostring(b and b.initial), table.concat(la, ","), table.concat(lb, ","), tostring(a and a.enterCloses), tostring(b and b.enterCloses))
        end)
        PM.cases("lobby")
        PM.offThreadStep("lobby")
        -- the lobby suite: cycles, BackSpace, the window, parent, game input
        suite("lobby")
        -- the match
        X.lobbyOver("pm")
        step("match: settle", function() return msAfter(12), 16, "the match character" end)
        PM.cases("match")
        PM.offThreadStep("match")
        suite("match")
        step("pm: done", function()
            check(count("lost") == 0, "PMNOLOST no lost event for the pause menu")
            ui().game.unwatch(S.tok)
            say("PMDONE lobby and match suites finished")
        end)
    end

    return PM
end
