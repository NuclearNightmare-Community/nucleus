-- <Core>SkelTest's part for UI design system story 3 (the standard panel, the component fixes, ESC/B and the UI audit),
-- loaded by main.lua with dofile (main.lua is at Lua's 200-locals limit). Takes main.lua's helpers and returns:
--   cases(phase)   the pn-* bad-input cases of every new entry and option: screen.open's title and eyebrow, place's area
--                  and tab, game.tabs.create's othersTab, debug.audit and a malformed audit request (ignored, one WARN);
--                  with phase "pieces" (the menu scenario, where windows open) also the cases that need a window
--   offThread(P)   debug.audit off the game thread
--   steps()        the menu scenario's panel checks (1280x720 in the VM): a polar-night panel (eyebrow, title, a tab bar in
--                  the tabs area, a notice in the banner area, an overflowing body of rows, a hint bar with lbrb), each
--                  logged as a check: PANELGAP (title bottom + 30 <= card top), TABCENTER (|bar centre - card centre| <=
--                  2), RULES (both dividers drawn), BANNERW (the banner at the card's inner width), SCROLL (a bar on
--                  overflow, focus on the last row scrolls the body, none after shortening), GLYPHS (Q's drawn height =
--                  E's) and ESCBACK (a real Escape closes it once, reason close; reopened, a real click on BACK once);
--                  the same window reopened in nightmare with the same checks; then the audit: AUDITGOOD (the polar-night
--                  panel, 0 faults) and AUDITBROKEN (a broken fixture reporting each of R1 to R7). Shots panel-polar-night,
--                  panel-nightmare, audit-broken.
-- Never keeps a UObject across steps: widgets are found again through core's records each time.
return function(X)
    local PN = {}
    local case, E, step, check, say, CORE = X.case, X.E, X.step, X.check, X.say, X.CORE
    local function core() return X.core() end
    local request, absR = X.request, X.absR
    local LOW = CORE:lower()
    local function f(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
    local function mod(name) return require(LOW .. ".ui." .. name) end
    local function try(fn) local ok, r = pcall(fn) if ok then return r end return nil end
    local function msAfter(sec) local t = os.clock() + sec return function() return os.clock() >= t end end
    local function rs(r) return r and string.format("(%.0f,%.0f)-(%.0f,%.0f)", r.l, r.t, r.r, r.b) or "?" end
    local AUDIT = LOW .. ".ui.audit"

    -- ---------------------------------------------------------------- bad input
    function PN.cases(phase)
        local P = phase .. "."
        step(phase .. ": panel cases", function()
            local UI = core().ui
            local SO, PL, GC, DA = LOW .. ".ui.screen.open: ", LOW .. ".ui.place: ", LOW .. ".ui.game.tabs.create: ", LOW .. ".ui.debug.audit: "
            local TM = "title must be a string of 1 to 64 bytes"
            case(P .. "pn-title-num", "screen.open{ title = 5 }", f(UI.screen.open, { id = "pnx", title = 5 }), E.err(SO .. TM .. " or a table of them by language"))
            case(P .. "pn-title-empty", "screen.open{ title = '' }", f(UI.screen.open, { id = "pnx", title = "" }), E.err(SO .. TM .. ", got 0 bytes"))
            case(P .. "pn-title-long", "screen.open{ title = 65 bytes }", f(UI.screen.open, { id = "pnx", title = ("T"):rep(65) }), E.err(SO .. TM .. ", got 65 bytes"))
            case(P .. "pn-title-noen", "screen.open{ title = { de = 'X' } }", f(UI.screen.open, { id = "pnx", title = { de = "X" } }), E.err(SO .. "title needs an en string"))
            case(P .. "pn-eyebrow-notitle", "screen.open{ eyebrow = 'X' }", f(UI.screen.open, { id = "pnx", eyebrow = "X" }), E.err(SO .. "eyebrow needs title"))
            case(P .. "pn-eyebrow-num", "screen.open{ title = 'T', eyebrow = 5 }", f(UI.screen.open, { id = "pnx", title = "T", eyebrow = 5 }),
                E.err(SO .. "eyebrow must be a string of 1 to 64 bytes or a table"))
            local function txt(place) return f(UI.text.create, { id = "pnx", text = "x", place = place }) end
            case(P .. "pn-area-side", "place{ area = 'side' }", txt({ area = "side" }), E.err(PL .. "area must be one of tabs, banner, got 'side'"))
            case(P .. "pn-area-corner", "place{ area = 'tabs', corner }", txt({ area = "tabs", corner = "top-left" }), E.err(PL .. "area and corner are exclusive"))
            case(P .. "pn-area-absolute", "place{ area = 'banner', absolute }", txt({ area = "banner", absolute = { x = 0, y = 0 } }), E.err(PL .. "area and absolute are exclusive"))
            case(P .. "pn-area-nowin", "place{ area = 'tabs' } (no window)", txt({ area = "tabs" }), E.err(PL .. "area needs a panel window"))
            case(P .. "pn-area-gap", "place{ area = 'tabs', gap }", txt({ area = "tabs", gap = "tight" }), E.err(PL .. "gap is not allowed with area"))
            local gp = { host = "createServer", container = "VerticalBox_1", at = "end" }
            local function gtab(v) local p = { host = gp.host, container = gp.container, at = gp.at, tab = v } return txt(p) end
            local TT = "tab must be a tab id (1 to 32 bytes of letters, digits, _ . -), got "
            case(P .. "pn-tab-num", "place{ container, tab = 7 }", gtab(7), E.err(PL .. TT .. "7"))
            case(P .. "pn-tab-empty", "place{ container, tab = '' }", gtab(""), E.err(PL .. TT .. "''"))
            case(P .. "pn-tab-long", "place{ container, tab = 33 bytes }", gtab(("t"):rep(33)), E.err(PL .. TT .. "'" .. ("t"):rep(32) .. "'..."))
            case(P .. "pn-tab-path", "place{ container, tab = '../x' }", gtab("../x"), E.err(PL .. TT .. "'../x'"))
            case(P .. "pn-tab-nogame", "place{ corner, tab = 'world' }", txt({ corner = "top-left", tab = "world" }), E.err(PL .. "tab needs a game host"))
            local four = { { id = "match", label = "MATCH" }, { id = "world", label = "WORLD" } }
            case(P .. "pn-otherstab", "game.tabs.create{ othersTab = 'moon' }", f(UI.game.tabs.create, { id = "pnx", host = "createServer", container = "VerticalBox_202",
                tabs = four, groups = {}, selected = "match", onSelect = function() end, othersTab = "moon" }), E.err(GC .. "othersTab must name one of its tabs, got 'moon'"))
            case(P .. "pn-otherstab-num", "game.tabs.create{ othersTab = 5 }", f(UI.game.tabs.create, { id = "pnx", host = "createServer", container = "VerticalBox_202",
                tabs = four, groups = {}, selected = "match", onSelect = function() end, othersTab = 5 }), E.err(GC .. "othersTab must name one of its tabs, got 5"))
            case(P .. "pn-audit-notable", "debug.audit(5)", f(UI.debug.audit, 5), E.err(DA .. "expected a table"))
            case(P .. "pn-audit-unknown", "debug.audit{ foo = 1 }", f(UI.debug.audit, { foo = 1, label = "x" }), E.err(DA .. "unknown key 'foo' (valid: host, label, screen)"))
            case(P .. "pn-audit-notarget", "debug.audit{ label = 'x' }", f(UI.debug.audit, { label = "x" }), E.err(DA .. "needs exactly one of screen (a window) or host (a game screen)"))
            case(P .. "pn-audit-both", "debug.audit{ screen, host }", f(UI.debug.audit, { screen = {}, host = "createServer", label = "x" }), E.err(DA .. "needs exactly one of screen"))
            case(P .. "pn-audit-label", "debug.audit{ label = 'a b' }", f(UI.debug.audit, { host = "createServer", label = "a b" }), E.err(DA .. "label must be 1 to 40 of A-Z a-z 0-9 . _ -, got 'a b'"))
            case(P .. "pn-audit-label-long", "debug.audit{ label = 41 }", f(UI.debug.audit, { host = "createServer", label = ("l"):rep(41) }), E.err(DA .. "label must be 1 to 40"))
            case(P .. "pn-audit-forged", "debug.audit{ screen = {} }", f(UI.debug.audit, { screen = {}, label = "x" }), E.err(DA .. "screen must be a window handle"))
            case(P .. "pn-audit-host", "debug.audit{ host = 'screen' } [story 7: a host without a host table]", f(UI.debug.audit, { host = "screen", label = "x" }), E.err(DA .. "host must be a game screen (createServer, hud, journal, menu), got 'screen'"))
            case(P .. "pn-audit-hostclosed", "debug.audit{ host = 'createServer' } (not open)", f(UI.debug.audit, { host = "createServer", label = "x" }),
                E.err(DA .. "the createServer screen is not open"))
            -- a malformed request (here: this state reads it at once) is ignored with one WARN per state; a 200-byte one too
            case(P .. "pn-request-bad", "<core>.ui.audit = 'zz', then 200 bytes [ignored]", function()
                local prev = ModRef:GetSharedVariable(AUDIT)
                ModRef:SetSharedVariable(AUDIT, "zz")
                local ok1 = pcall(mod("debug").auditPoll, "windows")
                ModRef:SetSharedVariable(AUDIT, ("9"):rep(200))
                local ok2 = pcall(mod("debug").auditPoll, "windows")
                ModRef:SetSharedVariable(AUDIT, type(prev) == "string" and prev or "")
                return ok1 and ok2
            end, E.ret("true (no error)", function(r) return r[1] == true end))
            case(P .. "pn-none-made", "text.create{ id = 'pnx' } after the refused creates [the id is free]", function()
                local h = UI.text.create{ id = "pnx", text = "x" }
                UI.text.remove(h)
                return true
            end, E.ret("true", function(r) return r[1] == true end))
            case(P .. "pn-has", "core.has(ui.screen.title, ui.place.area, ui.place.tab, ui.game.tabs.othersTab, ui.hints.gameBack, ui.debug.audit)", function()
                local c = core()
                return c.has("ui.screen.title") and c.has("ui.place.area") and c.has("ui.place.tab") and c.has("ui.game.tabs.othersTab")
                    and c.has("ui.hints.gameBack") and c.has("ui.debug.audit")
            end, E.ret("true", function(r) return r[1] == true end))
            if phase == "pieces" then
                -- the cases that need a window: area on a window opened without a title, an audit of a closed window
                local W = UI.screen.open{ id = "pnw" }
                case(P .. "pn-area-nopanel", "place{ screen = <plain window>, area = 'tabs' }", txt({ screen = W, area = "tabs" }),
                    E.err(PL .. "area needs a panel window (window 'pnw' was opened without a title)"))
                case(P .. "pn-area-host", "place{ screen, host = 'menu', area }", txt({ screen = W, host = "menu", area = "banner" }),
                    E.err(PL .. "area needs a panel window"))
                UI.screen.close(W)
                case(P .. "pn-audit-closed", "debug.audit{ screen = <closed window> }", f(UI.debug.audit, { screen = W, label = "x" }), E.err(DA .. "window 'pnw' is not open"))
            end
        end)
    end

    function PN.offThread(P)
        local UI = core().ui
        case(P .. "off-pn-audit", "debug.audit{ ... } [off thread]", f(UI.debug.audit, { host = "createServer", label = "x" }), E.err(LOW .. ".ui.debug.audit called off the game thread"))
    end

    -- ---------------------------------------------------------------- the panel (menu scenario)
    local S = { closed = {} }
    local ROWS = 30
    local function win(id)
        local rec = mod("common").windows[id]
        return rec and rec.ref and try(function() return mod("common").deref(rec.ref) end) or nil, rec
    end
    local function elW(id)
        local e = mod("common").els[id]
        return e and try(function() return mod("text")._liveWidget(e) end) or nil
    end
    local function scaleOf(w)
        return try(function() return StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary"):GetViewportScale(w) end) or 1
    end
    local function centre(r) return math.floor((r.l + r.r) / 2 + 0.5), math.floor((r.t + r.b) / 2 + 0.5) end

    -- The fixture's elements (made once; they attach again on every open of window "pn").
    local function makeRows(W, from, to)
        local ui = core().ui
        for i = from, to do
            local r = ui.row.create{ id = "pn.r" .. i, place = { screen = W, corner = "top-left" }, gap = "normal" }
            ui.text.create{ id = "pn.r" .. i .. ".t", text = "OPTION " .. i, place = { row = r, fill = 3 }, style = { font = "heading" } }
            ui.text.create{ id = "pn.r" .. i .. ".m", text = "default", place = { row = r, fill = 2 }, style = { font = "small" } }
            if i == 1 then
                ui.choice.create{ id = "pn.r1.c", options = { "LOW", "HIGH" }, selected = 1, place = { row = r, fill = 2 }, onChange = function() end }
            else
                ui.checkbox.create{ id = "pn.r" .. i .. ".c", place = { row = r }, onChange = function() end }
            end
        end
    end
    local function removeRows(from, to)
        local ui = core().ui
        for i = from, to do
            local e = mod("common").els["pn.r" .. i]
            if e then pcall(ui.row.remove, e.handle) end
        end
    end
    local function open(theme)
        local ui = core().ui
        local W = ui.screen.open{ id = "pn", theme = theme, title = "MODS", eyebrow = "NUCLEUS" }
        S.W = W
        if not S.made then
            S.made = true
            S.tabs = ui.tabs.create{ id = "pn.tabs", place = { screen = W, area = "tabs" }, tabs = { { id = "inst", label = "INSTALLED" },
                { id = "brw", label = "BROWSE" }, { id = "set", label = "SETTINGS" } }, selected = "inst", onSelect = function() end }
            S.notice = ui.notice.create{ id = "pn.n", place = { screen = W, area = "banner" }, level = "warn", text = "MODS PAUSED" }
            S.hints = ui.hints.create{ id = "pn.h", place = { screen = W }, items = { { key = "lbrb", label = "TABS" }, { key = "a", label = "SELECT" } } }
            makeRows(W, 1, ROWS)
        end
        return W
    end

    -- PANELGAP, TABCENTER, RULES, BANNERW, GLYPHS and SCROLL (bar shown) for the open window, in canvas units.
    local function measure(theme)
        local w, rec = win("pn")
        if not check(w ~= nil, "PNWIN %s the panel window is open", theme) then return end
        local sc = scaleOf(w)
        local function cu(r) return r and { l = r.l / sc, t = r.t / sc, r = r.r / sc, b = r.b / sc } or nil end
        local th = core().ui.theme.get(theme)
        local title, card = cu(absR(try(function() return w.TitleBlock end))), cu(absR(try(function() return w.Card end)))
        check(title ~= nil and card ~= nil and title.b + th.panel.titleGap <= card.t + 1 and not (title.r > card.l and title.b > card.t and title.l < card.r),
            "PANELGAP %s title %s bottom + %d <= card top %.1f (card %s)", theme, rs(title), th.panel.titleGap, card and card.t or -1, rs(card))
        local bar = cu(absR(elW("pn.tabs")))
        local bc, cc = bar and (bar.l + bar.r) / 2, card and (card.l + card.r) / 2
        check(bc ~= nil and cc ~= nil and math.abs(bc - cc) <= 2, "TABCENTER %s bar centre %.1f, card centre %.1f", theme, bc or -1, cc or -1)
        local tr, hr = cu(absR(try(function() return w.TabRule end))), cu(absR(try(function() return w.FooterRule end)))
        local trv = try(function() return w.TabRule:GetVisibility() end)
        check(tr ~= nil and hr ~= nil and tr.b > tr.t and hr.b > hr.t and tr.r - tr.l > 100 and hr.r - hr.l > 100 and trv ~= 1,
            "RULES %s the tab divider %s and the footer's %s are drawn", theme, rs(tr), rs(hr))
        -- design language story 2 (CAP-16): the zones. The tab bar's face is the bar's height and the inner width; the footer's
        -- face ends at the card's inner bottom with its divider on its top edge, and the body stops above that divider.
        local tfc, ffc, frl, bod = cu(absR(try(function() return w.TabFace end))), cu(absR(try(function() return w.FooterFace end))),
            cu(absR(try(function() return w.FooterRule end))), cu(absR(try(function() return w.BodyBox end)))
        local innerW = card and (card.r - card.l) - 2 * th.window.padding
        check(tfc ~= nil and innerW ~= nil and math.abs((tfc.b - tfc.t) - th.panel.tabBar) <= 1.5 and math.abs((tfc.r - tfc.l) - innerW) <= 2,
            "TABFACE %s the tab bar's face %s is %d high and the inner width %.0f", theme, rs(tfc), th.panel.tabBar, innerW or -1)
        check(ffc ~= nil and frl ~= nil and bod ~= nil and card ~= nil and math.abs(ffc.b - (card.b - th.window.padding)) <= 2 and math.abs(frl.t - (ffc.t - th.panel.rule)) <= 2
            and bod.b <= frl.t + 1 and frl.r - frl.l > 100,
            "FOOTERFACE %s face %s, divider %s on its top, body %s above it (card %s)", theme, rs(ffc), rs(frl), rs(bod), rs(card))
        local n = cu(absR(elW("pn.n")))
        local inner = card and (card.r - card.l) - 2 * th.window.padding
        check(n ~= nil and inner ~= nil and math.abs((n.r - n.l) - inner) <= 2, "BANNERW %s banner %.1f wide, card inner %.1f", theme, n and (n.r - n.l) or -1, inner or -1)
        local q = try(function() return w.HintLeft:GetChildAt(0).Icon end)
        local e = try(function() return w.HintLeft:GetChildAt(1).Icon end)
        local qr, er = cu(absR(q)), cu(absR(e))
        check(qr ~= nil and er ~= nil and math.abs((qr.b - qr.t) - (er.b - er.t)) <= 1, "GLYPHS %s Q %.1f high, E %.1f high", theme, qr and (qr.b - qr.t) or -1, er and (er.b - er.t) or -1)
        local stat = core().ui.screen and mod("screen").stats().card or {}
        local endOff = try(function() return w.Body:GetScrollOffsetOfEnd() end) or -1
        check(stat.panel == true and stat.overflow == true and endOff > 0, "SCROLL %s bar on overflow (content %.0f, body %.0f, end %.0f)", theme,
            stat.contentH or -1, stat.bodyH or -1, endOff)
        say("PANEL %s title=%s card=%s bar=%s banner=%s scale=%.3f", theme, rs(title), rs(card), rs(bar), rs(n), sc)
    end
    -- ESCBACK: a real Escape closes the window once (reason close); reopened, a real click on BACK closes it once more.
    local function escBack(theme)
        step("panel: escape " .. theme, function()
            S.closed = {}
            return request("key ESCAPE"), 20, "key ESCAPE"
        end)
        step("panel: settle escape " .. theme, function() return msAfter(1.0), 3 end)
        step("panel: reopen for back " .. theme, function()
            S.esc = #S.closed
            S.escReason = S.closed[1]
            open(theme)
            return msAfter(1.2), 4
        end)
        step("panel: click back " .. theme, function()
            local w = win("pn")
            local c = w and try(function() return w.HintRight:GetChildAt(0) end)
            local r = c and absR(c)
            if not check(r ~= nil, "PNPOINT %s BACK has a point to click", theme) then return end
            local x, y = centre(r)
            return request(string.format("click %d %d", x, y)), 40, "click BACK"
        end)
        step("panel: settle back " .. theme, function() return msAfter(1.2), 4 end)
        step("panel: escback " .. theme, function()
            local back = #S.closed - (S.esc or 0)
            check(S.esc == 1 and S.escReason == "pn:close" and back == 1 and S.closed[#S.closed] == "pn:close" and not core().ui.screen.isOpen(S.W),
                "ESCBACK %s escape=%d back=%d (%s)", theme, S.esc or -1, back, table.concat(S.closed, ","))
        end)
    end

    function PN.steps()
        PN.cases("pieces")
        step("panel: watch", function()
            S.watch = core().ui.screen.watch(function(_, info)
                if info.event == "closed" then S.closed[#S.closed + 1] = tostring(info.id) .. ":" .. tostring(info.reason) end
            end)
        end)
        for _, theme in ipairs({ "polar-night", "nightmare" }) do
            step("panel: open " .. theme, function()
                if theme == "nightmare" then makeRows(S.W, 6, ROWS) end -- the polar-night pass shortened the body
                open(theme)
                return msAfter(1.6), 5
            end)
            step("panel: measure " .. theme, function() measure(theme) end)
            step("panel: shot " .. theme, function() return request("shot panel-" .. theme), 30, "screenshot panel-" .. theme end)
            if theme == "polar-night" then
                step("panel: audit good", function()
                    local okA, res = pcall(core().ui.debug.audit, { screen = S.W, label = "pn-good" })
                    local faults = okA and res and #res.faults or -1
                    local list = {}
                    for _, fl in ipairs(okA and res.faults or {}) do list[#list + 1] = fl.rule .. ":" .. tostring(fl.id) end
                    check(okA and faults == 0 and res.elements > ROWS, "AUDITGOOD %s elements=%s faults=%d%s", okA and "ran" or tostring(res),
                        okA and tostring(res.elements) or "?", faults, #list > 0 and (" (" .. table.concat(list, " ") .. ")") or "")
                end)
            end
            -- SCROLL: focus on the last row's control scrolls the body; shortened, no bar
            step("panel: focus last " .. theme, function()
                local e = mod("common").els["pn.r" .. ROWS .. ".c"]
                if e then pcall(core().ui.focus, e.handle) end
                -- design language story 2: then to the very end (a focus only brings the control into view)
                local wb = win("pn")
                if wb then pcall(function() wb.Body:ScrollToEnd() end) end
                return msAfter(0.8), 3
            end)
            step("panel: shorten " .. theme, function()
                local w = win("pn")
                local off = w and try(function() return w.Body:GetScrollOffset() end) or -1
                check(off > 0, "SCROLL %s focus on the last row scrolled the body to %.0f", theme, off)
                -- design language story 2: scrolled to the end, the last row is fully clear of the footer's divider
                local lastR = absR(elW("pn.r" .. ROWS .. ".c"))
                local divR = absR(try(function() return w.FooterRule end))
                local atEnd = w and try(function() return w.Body:GetScrollOffsetOfEnd() end) or -2
                -- half of bodyPad is the floor: the rect measured is the row's control, inset in its row by the row's own padding,
                -- and the hug the content height is taken from rounds to whole units; the scroll padding itself is unit-tested
                -- (focus_test: Inner = content + bodyPad) and the full pad shows in the shot.
                local bodyPad = core().ui.theme.get(theme).zone.bodyPad * scaleOf(w)
                check(lastR ~= nil and divR ~= nil and lastR.b <= divR.t - bodyPad / 2 and math.abs(off - atEnd) <= 2,
                    "LASTROW %s the last row %s is above the footer's divider %s (offset %.0f of %.0f)", theme, rs(lastR), rs(divR), off, atEnd)
                removeRows(6, ROWS)
                return msAfter(1.2), 4
            end)
            step("panel: no bar " .. theme, function()
                local w = win("pn")
                local stat = mod("screen").stats().card or {}
                local endOff = w and try(function() return w.Body:GetScrollOffsetOfEnd() end) or -1
                check(stat.overflow == false and endOff >= 0 and endOff < 0.5, "SCROLL %s none after shortening (content %.0f, body %.0f, end %.1f)", theme,
                    stat.contentH or -1, stat.bodyH or -1, endOff)
            end)
            escBack(theme)
        end
        -- the broken fixture: one fault for each of R1 to R7 (forced through the widgets after the layout)
        step("panel: broken open", function()
            local ui = core().ui
            local W = ui.screen.open{ id = "pnb", theme = "polar-night", title = "BROKEN", eyebrow = "AUDIT" }
            S.WB = W
            local r1 = ui.row.create{ id = "pnb.r1", place = { screen = W, corner = "top-left" } }
            ui.text.create{ id = "pnb.r1.t", text = "TITLE", place = { row = r1, fill = 2 }, style = { font = "heading" } }
            ui.text.create{ id = "pnb.r1.v", text = "VALUE", place = { row = r1, fill = 1 }, style = { font = "value" } }
            ui.text.create{ id = "pnb.r1.m", text = "meta", place = { row = r1, fill = 1 }, style = { font = "small" } }
            local r2 = ui.row.create{ id = "pnb.r2", place = { screen = W, corner = "top-left" } }
            ui.checkbox.create{ id = "pnb.r2.c", place = { row = r2 }, size = 64, onChange = function() end }
            ui.text.create{ id = "pnb.r2.t", text = "OFF CENTRE", place = { row = r2, fill = 1 } }
            local r3 = ui.row.create{ id = "pnb.r3", place = { screen = W, corner = "top-left" } }
            ui.button.create{ id = "pnb.r3.b", label = "ONE", place = { row = r3 }, onClick = function() end }
            ui.text.create{ id = "pnb.r3.t", text = "A WIDE LAYOUT ROW WITH ONE BUTTON", place = { row = r3, fill = 4 } }
            ui.notice.create{ id = "pnb.n", place = { screen = W, area = "banner" }, level = "info", text = "NARROW" }
            ui.hints.create{ id = "pnb.h", place = { screen = W }, items = { { key = "lbrb", label = "TABS" } } }
            return msAfter(1.5), 5
        end)
        step("panel: broken force", function()
            local w = win("pnb")
            local tw = elW("pnb.r1.t")
            local fi = tw and try(function() return tw.Text.Font end)
            if fi then pcall(function() tw.Text:SetFont({ FontObject = fi.FontObject, Size = 16, TypefaceFontName = FName("Default"), LetterSpacing = 0 }) end) end -- R1, R2
            local ot = elW("pnb.r2.t")
            if ot then pcall(function() ot.Slot:SetVerticalAlignment(0) end) end -- R3: drawn from the row's top
            -- R4: the title block moved down onto the card (core sets its padding only when the window opens)
            if w then pcall(function() w.TitleBlock.Slot:SetPadding({ Left = 400, Top = 300, Right = 0, Bottom = 0 }) end) end
            local nw = elW("pnb.n")
            if nw then pcall(function() nw.Slot:SetHorizontalAlignment(1) nw.Frame:SetWidthOverride(320) end) end -- R6
            local q = w and try(function() return w.HintLeft:GetChildAt(0) end)
            if q then pcall(function() q.Box:SetWidthOverride(28) q.Box:SetHeightOverride(28) end) end -- R7: the old icon-only box
            return msAfter(1.2), 4
        end)
        step("panel: broken audit", function()
            local e = mod("common").els["pnb.r3.b"]
            if e then pcall(core().ui.focus, e.handle) end
            local rec = mod("common").windows["pnb"]
            if rec then rec.lookRowId = "pnb.r3" end -- R5: a band forced onto a layout row (core never draws one there now)
            local okA, res = pcall(core().ui.debug.audit, { screen = S.WB, label = "pn-broken" })
            local seen, list = {}, {}
            for _, fl in ipairs(okA and res.faults or {}) do seen[fl.rule] = true list[#list + 1] = fl.rule end
            local want = { "R1", "R2", "R3", "R4", "R5", "R6", "R7" }
            local got = {}
            for _, r in ipairs(want) do if seen[r] then got[#got + 1] = r end end
            check(okA and #got == 7, "AUDITBROKEN %s (faults %s)", table.concat(got, " "), okA and table.concat(list, ",") or tostring(res))
        end)
        step("panel: shot broken", function() return request("shot audit-broken"), 30, "screenshot audit-broken" end)
        -- design language story 2 (CAP-16): a narrow window with a banner of 160 bytes (the longest a notice takes): exactly three
        -- lines, the last ending "more", and the banner's height the same as for a short text.
        step("panel: long banner open", function()
            local ui = core().ui
            pcall(ui.screen.close, S.WB)
            S.WL = ui.screen.open{ id = "pnl", theme = "polar-night", title = "LONG BANNER", size = { w = 420, h = 520 } }
            S.longText = ("Banner words that run on and on past the third line of a narrow window, "):rep(3):sub(1, 160)
            ui.notice.create{ id = "pnl.n", place = { screen = S.WL, area = "banner" }, level = "warn", text = S.longText }
            ui.hints.create{ id = "pnl.h", place = { screen = S.WL }, items = { { key = "lbrb", label = "TABS" } } }
            return msAfter(1.5), 5
        end)
        step("panel: long banner measure", function()
            local w = win("pnl")
            local nw = elW("pnl.n")
            local th = core().ui.theme.get("polar-night")
            local shown = nw and try(function() return nw.Text:GetText():ToString() end) or nil
            local lines = 0
            if shown then lines = 1 for _ in shown:gmatch("\n") do lines = lines + 1 end end
            local area = w and absR(try(function() return w.BannerArea end))
            local sc = w and scaleOf(w) or 1
            S.bannerH = area and (area.b - area.t) / sc or -1
            check(shown ~= nil and lines == 3 and shown:sub(-7) == "\u{2026}more" and math.abs(S.bannerH - th.zone.bannerH) <= 1.5,
                "BANNER3 a long banner: %d line(s), ends %q, the zone %.1f high (zone.bannerH %s)", lines, shown and shown:sub(-8) or "?", S.bannerH, tostring(th.zone.bannerH))
            return request("shot banner-long"), 30, "screenshot banner-long"
        end)
        step("panel: short banner", function()
            local ui = core().ui
            local e = mod("common").els["pnl.n"]
            if e then pcall(ui.notice.set, e.handle, { text = "Short banner" }) end
            return msAfter(1.0), 3
        end)
        step("panel: short banner measure", function()
            local w = win("pnl")
            local area = w and absR(try(function() return w.BannerArea end))
            local sc = w and scaleOf(w) or 1
            local h = area and (area.b - area.t) / sc or -1
            check(math.abs(h - (S.bannerH or -2)) <= 0.5, "BANNERFIXED the banner zone keeps its height with a short text (%.1f, was %.1f)", h, S.bannerH or -1)
        end)
        step("panel: done", function()
            local ui = core().ui
            pcall(ui.screen.close, S.WL)
            for _, id in ipairs({ "pnl.n" }) do
                local e = mod("common").els[id]
                if e then pcall(ui.notice.remove, e.handle) end
            end
            pcall(ui.hints.remove, mod("hints")._bars["pnl.h"] and mod("hints")._bars["pnl.h"].handle)
            pcall(ui.screen.close, S.WB)
            pcall(ui.screen.unwatch, S.watch)
            for _, id in ipairs({ "pnb.r1", "pnb.r2", "pnb.r3", "pnb.n" }) do
                local e = mod("common").els[id]
                if e then pcall(e.kind == "notice" and ui.notice.remove or ui.row.remove, e.handle) end
            end
            pcall(ui.hints.remove, mod("hints")._bars["pnb.h"] and mod("hints")._bars["pnb.h"].handle)
            removeRows(1, 5)
            pcall(ui.tabs.remove, S.tabs)
            pcall(ui.notice.remove, S.notice)
            pcall(ui.hints.remove, S.hints)
            check(not ui.screen.isOpen(S.W) and not ui.screen.isOpen(S.WB), "PNDONE the panel windows are closed")
            return msAfter(0.8), 3
        end)
    end

    return PN
end
