-- <Core>SkelTest's part for design language story 33 (CAP-17, UI-28): one selection for a list with a side panel
-- (the listsel scenario), loaded by main.lua with dofile (main.lua is at Lua's 200-locals limit). One launch at the title
-- screen, a window with a list (created with side, entry and rowHeight 38) and a side panel holding an entry button, run
-- once per theme (nightmare, polar-night), each with real mouse moves and clicks and real keys through the VM:
--   LSROWH    a row's desired height is 38 units (rowHeight 38; Slate units, so 38 at 1080p and at any scale)
--   LSOPEN    the window opens on row 1: onFocus once, row 1's button focused
--   LSHOVER   the pointer over row 3, then row 4: only the light moves (the hover row's mark is "hover"), focus, onFocus
--             and the band stay on row 1; shots ls-<theme>-hover3 / -hover4
--   LSCLICK   a click on row 4's button selects it: onFocus once more with row 4, the band on row 4, no light on it
--   LSKEYUP   UP selects row 3 (onFocus once), the light is hidden (hoverHidden) until the mouse moves
--   LSENTER   Enter on row 3: focus on the entry button, no onFocus, row 3's button not clicked
--   LSPANEL   Enter on a row: focus in the panel, the row still holds the band (not the light); shot ls-<theme>-panel
--   LSNOHOVER style.hover = "none" on a button: its hover face is its own, the other button's is the theme's; shots ls-<theme>-nohover / -hoverface
--   LSBACK    Escape in the panel: focus back on row 3's button, the window open, row 3 still holds the band
--   LSRIGHT   Right on the row's last control goes to the entry; Escape returns to the row
--   LSNOENTRY the list re-created without entry: Enter on a row does not move focus into the panel
--   LSSTATS   no new fault
--   LSBAR5    story 40: row 5 is built like Mod Manager's (a checkbox and a solid-background tile at its left edge, then a name
--             button with hover "none"); selected, its SelBar is visible and arranged at the row's left edge with width > 0
--             (LSBARGEO lines carry the rectangles; verify-40.ps1 reads the shot's pixels there); shots ls-<theme>-row5, -row5panel
--   LSROWCLICK story 41: row 3 selected by its button, then a real click on row 5's tile, its version text (ls.v5) and its empty
--             right part each selects row 5: onFocus once more with row 5, focus on b5, the band on r5, b5 not clicked; shot
--             ls-<theme>-rowclick
--   LSDRAG    a press-drag on the reorderable ls.hl moves a row once (onReorder once); the row-click route adds nothing (rowClicks
--             unchanged; the drag's own pickup focus, story 38, is the only onFocus)
--   LSRCLICK  a plain click on ls.hr3's own area (a row of a reorderable list) selects it once
--   LSGAP     story 41: polar-night: the SelBar's right edge is left of the checkbox's left edge, row content starts >= 7 units in
--             from the row's left edge, nightmare's offset is smaller; LSGEO lines carry the numbers
--   LSBDHOOK  core story 75: the backdrop hook is registered before the window's drop-down is first opened
--   LSOUTSIDE core story 75: a real click opens the drop-down's list, one real click outside closes it, onChange not
--             called; shots ls-<theme>-ddopen / -ddclosed
-- shots: ls-<theme>-hover3, ls-<theme>-click4 (the contact sheet the user looks at: the light is a surface fill, the
-- band the row's focus band; they must differ).
return function(X)
    local LS = {}
    local step, check, say, CORE = X.step, X.check, X.say, X.CORE
    local function core() return X.core() end
    local request = X.request
    local LOW = CORE:lower()
    local function try(fn) local ok, r = pcall(fn) if ok then return r end return nil end
    local function v(o) return o ~= nil and try(function() return o:IsValid() end) == true end
    local function msAfter(sec) local t = os.clock() + sec return function() return os.clock() >= t end end
    local function C() return require(LOW .. ".ui.common") end
    local function FO() return require(LOW .. ".ui.focus") end
    local function SCR() return require(LOW .. ".ui.screen") end
    local function elWidget(id)
        local e = C().els[id]
        return e and try(function() return require(LOW .. ".ui.text")._liveWidget(e) end) or nil
    end
    local function rectOf(id)
        local w = elWidget(id)
        local r = w and X.absR and X.absR(w)
        if r and r.r > r.l then return r end
        return nil
    end
    local function centre(id)
        local r = rectOf(id)
        if r then return math.floor((r.l + r.r) / 2 + 0.5), math.floor((r.t + r.b) / 2 + 0.5) end
    end
    -- the row's own area, left of its button: a point on the row where no control sits
    local function rowPoint(id)
        local r = rectOf(id)
        if r then return math.floor(r.l + (r.r - r.l) * 0.30 + 0.5), math.floor((r.t + r.b) / 2 + 0.5) end
    end
    local function focusOn(id)
        local el = C().els[id]
        local t = el and FO()._targetOf(el)
        return SCR().stats().focus == id and t ~= nil and FO()._hasFocus(t)
    end

    function LS.build()
        local UI = core().ui
        local OFFU -- story 41: the polar-night offset in units
        local OFF = {} -- story 41: the content's offset from row 5's left edge per theme
        local S = { n = {}, seen = {}, lastRow = nil }
        local function hit(id) S.n[id] = (S.n[id] or 0) + 1 end
        local function n(id) return S.n[id] or 0 end
        local function win() return C().windows["LSEL"] end
        local function mark(id) local e = C().els[id] return e and e.selBg end
        -- the selected row's band (story 38: nightmare draws the selection material on a side list's selected row too)
        local function band(id, T) return win() ~= nil and win().lookRowId == id and mark(id) ~= "hover" end
        -- story 39 (C24): the row Blueprint's SelBar image: whether it is drawn (HitTestInvisible) and its tint, read from the widget
        local function bar(id)
            local w = elWidget(id)
            local b = w and try(function() return w.SelBar end)
            if not v(b) then return nil end
            local vis = try(function() return b:GetVisibility() end)
            local c = try(function() local col = b.ColorAndOpacity return { R = col.R, G = col.G, B = col.B, A = col.A } end)
            return { on = vis == C().VIS.HitTestInvisible, c = c }
        end
        local function accentBar(id)
            local t = bar(id)
            local tok = C().themeOf(C().els[id]).rowSelectBar
            if not (t and tok and t.c and t.on) then return false end
            local function near(a, b) return math.abs((a or -9) - b) < 0.01 end
            return tok.w == 2 and near(t.c.R, tok.color.r) and near(t.c.G, tok.color.g) and near(t.c.B, tok.color.b)
        end
        local function barDbg(id)
            local t = bar(id)
            if not t then return "no SelBar" end
            local c = t.c
            return string.format("vis on=%s col=%s", tostring(t.on), c and string.format("%.2f,%.2f,%.2f,%.2f", c.R or -1, c.G or -1, c.B or -1, c.A or -1) or "nil")
        end
        -- story 40: the bar's arranged rectangle against the row's: visible, starting at the row's left edge, width > 0 on screen
        local function barGeo(id, label)
            local b, w = elWidget(id) and try(function() return elWidget(id).SelBar end), rectOf(id)
            local r = v(b) and X.absR(b)
            if not (r and w) then return false, "no rectangle" end
            local vis = try(function() return b:GetVisibility() end) == C().VIS.HitTestInvisible
            local col = try(function() local c = b.ColorAndOpacity return string.format("%.3f,%.3f,%.3f", c.R, c.G, c.B) end) or "?"
            local desc = string.format("LSBARGEO %s l=%.1f t=%.1f r=%.1f b=%.1f rowl=%.1f rowt=%.1f rowb=%.1f col=%s", label, r.l, r.t, r.r, r.b, w.l, w.t, w.b, col)
            return vis and r.r - r.l > 0 and r.l >= w.l - 1 and r.l - w.l <= 8 and r.t >= w.t - 1 and r.b <= w.b + 1 and r.b - r.t > 0, desc
        end
        local function noBar(id) local t = bar(id) return t ~= nil and not t.on end
        -- Windows open only over the title-screen menu: wait for it (the image scenario's way: Enter on the startup screen).
        X.waitWorld("menu1", "NewMainMenu", 120)
        local function inViewport(short)
            for _, w in ipairs(FindAllOf(short) or {}) do if v(w) and try(function() return w:IsInViewport() end) then return true end end
            return false
        end
        step("listsel: startup screen", function()
            local deadline = os.clock() + 60
            return function() return inViewport("UI_Startup_C") or inViewport("MainMenu_C") or os.clock() > deadline end, 65, "startup screen"
        end)
        step("listsel: startup settle", function() return msAfter(2), 4 end)
        step("listsel: startup", function()
            if UI.menu.isOpen() then return end
            local done = request("key ENTER")
            local deadline, tries = os.clock() + 15, 1
            return function()
                if UI.menu.isOpen() then return true end
                if os.clock() > deadline and done() and tries < 4 then
                    tries, deadline = tries + 1, os.clock() + 15
                    say("STARTUP no menu yet; Enter again (%d)", tries)
                    done = request("key ENTER")
                end
                return false
            end, 70, "menu after Enter"
        end)
        step("listsel: menu settle", function() return msAfter(3), 6 end)

        local function pass(theme)
            local T = theme
            local function sid(i) return "ls." .. i end
            step("listsel " .. T .. ": open", function()
                S.n = {}
                core().log.debugEnabled = true -- core story 75: the hook's log line, before the first open
                S.ddOpens = require(LOW .. ".ui.dropdown")._S.opens
                S.W = UI.screen.open{ id = "LSEL", close = true, theme = T, title = "LIST SELECTION " .. T:upper() }
                S.dp = UI.panel.create{ id = "ls.dp", place = { screen = S.W, corner = "top-right" }, layout = "vertical" }
                UI.text.create{ id = "ls.dpt", text = "DETAILS", place = { panel = S.dp }, style = { font = "heading", minWidth = 300 } }
                local acts = UI.row.create{ id = "ls.acts", place = { panel = S.dp } }
                S.entry = UI.button.create{ id = "ls.entry", label = "INSTALL", place = { row = acts }, onClick = function() hit("entry") end }
                UI.button.create{ id = "ls.other", label = "UNINSTALL", place = { row = acts }, onClick = function() hit("other") end }
                local opts = { id = "ls.list", place = { screen = S.W, corner = "top-left" }, size = { w = 600, h = 360 }, side = S.dp, style = { background = "dark" }, -- the default list fill is `surface`, the light's own colour
                    rowHeight = 56, entry = S.entry, onFocus = function(_, row) S.lastRow = row.id hit("focus") end }
                S.opts = opts
                S.list = UI.list.create(opts)
                for i = 1, 4 do
                    local r = UI.row.create{ id = "ls.r" .. i, place = { list = S.list } }
                    UI.text.create{ id = "ls.t" .. i, text = "MOD " .. i, place = { row = r, fill = 1 } }
                    UI.button.create{ id = "ls.b" .. i, label = "GO", place = { row = r }, onClick = function() hit("b" .. i) end }
                end
                -- story 40: a row built like Mod Manager's: a checkbox and a solid-background tile at the left edge, then a name button
                local r5 = UI.row.create{ id = "ls.r5", place = { list = S.list } }
                UI.checkbox.create{ id = "ls.c5", place = { row = r5 }, checked = true, focusable = false, onChange = function() end }
                UI.text.create{ id = "ls.i5", text = "M", place = { row = r5 }, style = { font = "heading", minWidth = 40, align = "center", background = { r = 0.20, g = 0.05, b = 0.05, a = 1 } } }
                UI.button.create{ id = "ls.b5", label = "MOD 5", place = { row = r5 }, onClick = function() hit("b5") end, style = { background = "none", hover = "none" } }
                UI.text.create{ id = "ls.v5", text = "v1.2.3", place = { row = r5 }, style = { minWidth = 80 } } -- story 41: version text, no control
                -- a list of text-only rows with rowHeight 38 (the main list's rows hold a button, taller than 38 by themselves)
                -- story 41: reorderable, counting its own onFocus and onReorder, with a third row of text and a small button
                local hl = UI.list.create{ id = "ls.hl", place = { screen = S.W, corner = "bottom-left" }, size = { w = 300, h = 170 }, side = S.dp, rowHeight = 38,
                    reorderable = true, onReorder = function(_, ids) S.reorder = ids hit("reorder") end,
                    onFocus = function(_, row) S.hlRow = row.id hit("hlfocus") end }
                for i = 1, 2 do
                    local r = UI.row.create{ id = "ls.hr" .. i, place = { list = hl } }
                    UI.text.create{ id = "ls.ht" .. i, text = "TEXT ROW " .. i, place = { row = r, fill = 1 } }
                end
                local hr3 = UI.row.create{ id = "ls.hr3", place = { list = hl } }
                UI.text.create{ id = "ls.ht3", text = "TEXT ROW 3", place = { row = hr3, fill = 1 } }
                UI.button.create{ id = "ls.hb3", label = "GO", place = { row = hr3 }, onClick = function() hit("hb3") end }
                -- story 38: a name button with no hover face next to one with the theme's
                local np = UI.panel.create{ id = "ls.np", place = { screen = S.W, corner = "bottom-right" }, layout = "vertical" }
                UI.button.create{ id = "ls.nameA", label = "NAME NO HOVER", place = { panel = np }, onClick = function() hit("nameA") end, style = { background = "none", hover = "none" } }
                UI.button.create{ id = "ls.nameB", label = "NAME HOVER", place = { panel = np }, onClick = function() hit("nameB") end, style = { background = "none" } }
                S.dd = UI.dropdown.create{ id = "ls.dd", options = { "ONE", "TWO", "THREE" }, selected = 1, onChange = function() hit("dd") end, place = { panel = np } }
                S.f0 = FO().stats()
                return msAfter(2), 5
            end)
            step("listsel " .. T .. ": rows", function()
                local function height(id)
                    local w = elWidget(id)
                    return w and try(function() w:ForceLayoutPrepass() return w:GetDesiredSize().Y end) or -1
                end
                local h38, h56 = height("ls.hr2"), height("ls.r2")
                check(math.abs(h38 - 38) <= 1.0 and math.abs(h56 - 56) <= 1.0, "LSROWH %s rows of a list with rowHeight 38 (text only) measure %.1f units, of rowHeight 56 (a button inside) %.1f (content %s)", T, h38, h56, tostring(C().els["ls.r2"] and C().els["ls.r2"].contentH))
                check(n("focus") == 1 and S.lastRow == "ls.r1" and focusOn("ls.b1"), "LSOPEN %s: onFocus once with row 1 (%d, %s), its button focused", T, n("focus"), tostring(S.lastRow))
            end)
            step("listsel " .. T .. ": backdrop hook", function()
                local opens = require(LOW .. ".ui.dropdown")._S.opens - S.ddOpens
                check(SCR()._backdropHooked() and opens == 0, "LSBDHOOK %s: the backdrop hook is registered (%s) before the drop-down's first open (%d opens so far)",
                    T, tostring(SCR()._backdropHooked()), opens)
            end)
            local function hover(i)
                step("listsel " .. T .. ": move " .. i, function()
                    local x, y = rowPoint("ls.r" .. i)
                    if not check(x ~= nil, "LSPOINT %s row %d has a point to hover", T, i) then return end
                    return request(string.format("move %d %d", x, y)), 30, "move row " .. i
                end)
                step("listsel " .. T .. ": settle " .. i, function() return msAfter(0.8), 3 end)
            end
            hover(3)
            step("listsel " .. T .. ": hover 3", function()
                check(mark("ls.r3") == "hover" and mark("ls.r1") ~= "hover" and n("focus") == 1 and S.lastRow == "ls.r1" and focusOn("ls.b1") and band("ls.r1", T),
                    "LSHOVER %s over row 3: only its light (mark %s); focus on row 1's button, onFocus %d, the band on %s", T, tostring(mark("ls.r3")), n("focus"), tostring(win().lookRowId))
            end)
            step("listsel " .. T .. ": bar hover 3", function()
                local want = T == "polar-night"
                check(accentBar("ls.r1") == want and noBar("ls.r3") and noBar("ls.r4"),
                    "LSBAR/LSNOBAR %s: the selected row 1 %s the accent bar; the hovered row 3 and row 4 show none (r1 %s, r3 %s) [r1 %s]", T, want and "carries" or "has no", tostring(accentBar("ls.r1")), tostring(noBar("ls.r3")), barDbg("ls.r1"))
            end)
            step("listsel " .. T .. ": shot hover3", function() return request("shot ls-" .. T .. "-hover3"), 30, "screenshot hover3" end)
            hover(4)
            step("listsel " .. T .. ": hover 4", function()
                check(mark("ls.r4") == "hover" and mark("ls.r3") ~= "hover" and n("focus") == 1 and focusOn("ls.b1") and band("ls.r1", T),
                    "LSHOVER %s over row 4 after row 3: the light moved (row 3 %s, row 4 %s), selection unchanged, onFocus %d", T, tostring(mark("ls.r3")), tostring(mark("ls.r4")), n("focus"))
            end)
            step("listsel " .. T .. ": click 4", function()
                local x, y = centre("ls.b4")
                if not check(x ~= nil, "LSPOINT %s row 4's button has a point to click", T) then return end
                return request(string.format("click %d %d", x, y)), 40, "click row 4"
            end)
            step("listsel " .. T .. ": settle click", function() return msAfter(1.0), 4 end)
            step("listsel " .. T .. ": clicked 4", function()
                check(n("focus") == 2 and S.lastRow == "ls.r4" and focusOn("ls.b4") and band("ls.r4", T) and mark("ls.r4") ~= "hover",
                    "LSCLICK %s: row 4 selected once (onFocus %d, %s), the band on it (%s), no light on it", T, n("focus"), tostring(S.lastRow), tostring(win().lookRowId))
            end)
            step("listsel " .. T .. ": bar click 4", function()
                local want = T == "polar-night"
                check(accentBar("ls.r4") == want and noBar("ls.r1") and noBar("ls.r3"),
                    "LSBAR %s: row 4 selected %s the accent bar (focus on its row), the old row 1 and row 3 show none (r4 %s)", T, want and "carries" or "has no", tostring(accentBar("ls.r4")))
            end)
            step("listsel " .. T .. ": shot click4", function() return request("shot ls-" .. T .. "-click4"), 30, "screenshot click4" end)
            local function key(k, label, after)
                step("listsel " .. T .. ": key " .. label, function()
                    local done = request("key " .. k)
                    local t
                    return function()
                        if not done() then return false end
                        t = t or os.clock() + 0.8
                        if os.clock() < t then return false end
                        local ok, err = pcall(after)
                        if not ok then check(false, "LSSTEP %s %s threw: %s", T, label, tostring(err)) end
                        return true
                    end, 30, "key " .. label
                end)
            end
            key("UP", "up", function()
                check(n("focus") == 3 and S.lastRow == "ls.r3" and focusOn("ls.b3") and win().hoverHidden == true and win().hoverRowId == nil,
                    "LSKEYUP %s: UP selects row 3 (onFocus %d, %s) and hides the light", T, n("focus"), tostring(S.lastRow))
            end)
            key("ENTER", "enter on a row", function()
                check(focusOn("ls.entry") and win().lookRowId == "ls.r3" and mark("ls.r3") ~= "hover", "LSPANEL %s: focus in the panel, row 3 still holds the band (lookRowId %s, mark %s)", T, tostring(win().lookRowId), tostring(mark("ls.r3")))
                check(focusOn("ls.entry") and n("focus") == 3 and n("b3") == 0, "LSENTER %s: Enter on row 3 moves focus to the entry button (focus %s), no onFocus (%d), row 3's button not clicked (%d)",
                    T, tostring(SCR().stats().focus), n("focus"), n("b3"))
            end)
            step("listsel " .. T .. ": bar panel", function()
                local want = T == "polar-night"
                check(accentBar("ls.r3") == want and noBar("ls.r4"),
                    "LSBAR %s: focus in the side panel, row 3 %s the accent bar (r3 %s)", T, want and "keeps" or "has no", tostring(accentBar("ls.r3")))
            end)
            step("listsel " .. T .. ": shot panel", function() return request("shot ls-" .. T .. "-panel"), 30, "screenshot panel" end)
            key("ESCAPE", "escape in the panel", function()
                check(focusOn("ls.b3") and UI.screen.isOpen(S.W) and band("ls.r3", T) and n("focus") == 3,
                    "LSBACK %s: Escape in the panel returns to row 3's button (focus %s), the window open, row 3 holds the band", T, tostring(SCR().stats().focus))
            end)
            key("RIGHT", "right", function() check(focusOn("ls.entry"), "LSRIGHT %s: Right on the row's last control goes to the entry (focus %s)", T, tostring(SCR().stats().focus)) end)
            key("ESCAPE", "escape again", function() check(focusOn("ls.b3") and UI.screen.isOpen(S.W), "LSRIGHT %s: Escape returns to row 3 (focus %s)", T, tostring(SCR().stats().focus)) end)
            local function over(id, label)
                step("listsel " .. T .. ": move " .. label, function()
                    local x, y = centre(id)
                    if not check(x ~= nil, "LSPOINT %s %s has a point to hover", T, id) then return end
                    return request(string.format("move %d %d", x, y)), 30, "move " .. label
                end)
                step("listsel " .. T .. ": settle " .. label, function() return msAfter(0.8), 3 end)
            end
            -- story 40: row 5 (a checkbox and a tile at its left edge): selected by a click on its name button, row focus then panel focus
            step("listsel " .. T .. ": click 5", function()
                local x, y = centre("ls.b5")
                if not check(x ~= nil, "LSPOINT %s row 5's button has a point to click", T) then return end
                return request(string.format("click %d %d", x, y)), 40, "click row 5"
            end)
            step("listsel " .. T .. ": settle 5", function() return msAfter(1.0), 4 end)
            step("listsel " .. T .. ": bar row 5", function()
                local want = T == "polar-night"
                local ok, d = barGeo("ls.r5", T .. "-row5")
                check(focusOn("ls.b5") and (want and accentBar("ls.r5") and ok or not want and noBar("ls.r5")),
                    "LSBAR5 %s: row 5 selected %s the accent bar over its checkbox and tile (focus on the row) [%s]", T, want and "draws" or "has no", d)
            end)
            step("listsel " .. T .. ": shot row5", function() return request("shot ls-" .. T .. "-row5"), 30, "screenshot row5" end)
            key("ENTER", "enter on row 5", function()
                local want = T == "polar-night"
                local ok, d = barGeo("ls.r5", T .. "-row5panel")
                check(focusOn("ls.entry") and (want and accentBar("ls.r5") and ok or not want and noBar("ls.r5")),
                    "LSBAR5 %s: focus in the side panel, row 5 %s the accent bar [%s]", T, want and "keeps" or "has no", d)
            end)
            step("listsel " .. T .. ": shot row5 panel", function() return request("shot ls-" .. T .. "-row5panel"), 30, "screenshot row5panel" end)
            key("ESCAPE", "escape from row 5", function() check(focusOn("ls.b5"), "LSBACK5 %s: Escape returns to row 5's button (focus %s)", T, tostring(SCR().stats().focus)) end)
            -- story 41: a click anywhere on a row of a side list selects it. Each target: select row 3 by its button, then click the target.
            local function clickAt(label, getPoint)
                step("listsel " .. T .. ": click " .. label, function()
                    local x, y = getPoint()
                    if not check(x ~= nil, "LSPOINT %s %s has a point to click", T, label) then return end
                    return request(string.format("click %d %d", x, y)), 40, "click " .. label
                end)
                step("listsel " .. T .. ": settle " .. label, function() return msAfter(1.0), 4 end)
            end
            local function emptyOf5()
                local r = rectOf("ls.r5")
                if r then return math.floor(r.r - 15), math.floor((r.t + r.b) / 2 + 0.5) end
            end
            for _, tgt in ipairs({
                { "tile", function() return centre("ls.i5") end },
                { "version", function() return centre("ls.v5") end },
                { "empty", emptyOf5 },
            }) do
                local name, point = tgt[1], tgt[2]
                clickAt("3 for " .. name, function() return centre("ls.b3") end)
                step("listsel " .. T .. ": before " .. name, function()
                    S.rcN, S.rcB5 = n("focus"), n("b5")
                    check(focusOn("ls.b3") and S.lastRow == "ls.r3", "LSROWCLICK %s: row 3 selected before the %s click (focus %s)", T, name, tostring(SCR().stats().focus))
                end)
                clickAt("row 5 " .. name, point)
                step("listsel " .. T .. ": row5 " .. name, function()
                    check(n("focus") == S.rcN + 1 and S.lastRow == "ls.r5" and focusOn("ls.b5") and band("ls.r5", T) and n("b5") == S.rcB5,
                        "LSROWCLICK %s: a click on row 5's %s selects it once (onFocus %d -> %d, %s), focus %s, band on %s, its button not clicked (%d)",
                        T, name, S.rcN, n("focus"), tostring(S.lastRow), tostring(SCR().stats().focus), tostring(win().lookRowId), n("b5") - S.rcB5)
                    if name == "tile" then
                        -- LSGAP: the bar clear of the checkbox; the content's offset from the row's left edge
                        local row, cb = rectOf("ls.r5"), rectOf("ls.c5")
                        local sb = elWidget("ls.r5") and try(function() return elWidget("ls.r5").SelBar end)
                        local br = v(sb) and X.absR(sb)
                        if row and cb then
                            OFF[T] = cb.l - row.l
                            -- in units: the bar is 2 units wide (nightmare draws none: its offset is compared in pixels, same scale)
                            local scale = br and (br.r - br.l) > 0 and (br.r - br.l) / 2 or nil
                            OFFU = scale and OFF[T] / scale or nil
                            say("LSGEO %s bar l=%s r=%s checkbox l=%.1f row l=%.1f offset=%.1f px (%s units)", T, br and string.format("%.1f", br.l) or "?",
                                br and string.format("%.1f", br.r) or "?", cb.l, row.l, OFF[T], OFFU and string.format("%.1f", OFFU) or "?")
                        end
                        if T == "polar-night" then
                            check(br ~= nil and cb ~= nil and br.r < cb.l and OFFU ~= nil and OFFU >= 7 and OFF.nightmare ~= nil and OFF.nightmare < OFF[T],
                                "LSGAP polar-night: the bar's right edge %s is left of the checkbox's left edge %s, content offset %s units >= 7, nightmare's %s px smaller than %s px",
                                br and string.format("%.1f", br.r) or "?", cb and string.format("%.1f", cb.l) or "?", tostring(OFFU), tostring(OFF.nightmare), tostring(OFF[T]))
                        end
                    end
                end)
                if name == "tile" then step("listsel " .. T .. ": shot rowclick", function() return request("shot ls-" .. T .. "-rowclick"), 30, "screenshot rowclick" end) end
            end
            -- LSDRAG: a press-drag on a row of the reorderable list reorders once and selects nothing
            step("listsel " .. T .. ": drag", function()
                S.dN, S.dH, S.dR, S.dK = n("focus"), n("hlfocus"), n("reorder"), FO().stats().rowClicks
                local a, b = rectOf("ls.hr1"), rectOf("ls.hr3")
                if not check(a ~= nil and b ~= nil, "LSPOINT %s the reorderable list's rows have rectangles", T) then return end
                local x = math.floor(a.l + (a.r - a.l) * 0.30 + 0.5)
                return request(string.format("drag %d %d %d %d", x, math.floor((a.t + a.b) / 2 + 0.5), x, math.floor((b.t + b.b) / 2 + 0.5))), 40, "drag row 1 down"
            end)
            step("listsel " .. T .. ": settle drag", function() return msAfter(1.0), 4 end)
            step("listsel " .. T .. ": dragged", function()
                -- the drag's own pickup focuses the dragged row (story 38's focusRow at its start, existing behaviour); the row-click
                -- route must add nothing: no rowClicks, and at most that one onFocus
                check(n("reorder") == S.dR + 1 and n("hlfocus") - S.dH <= 1 and n("focus") == S.dN and FO().stats().rowClicks == S.dK,
                    "LSDRAG %s: the drag reordered once (%d, order %s), the row click selected nothing (rowClicks %d -> %d; hl onFocus %d -> %d is the pickup's own focus; main %d -> %d)",
                    T, n("reorder") - S.dR, S.reorder and table.concat(S.reorder, ",") or "?", S.dK, FO().stats().rowClicks, S.dH, n("hlfocus"), S.dN, n("focus"))
            end)
            -- LSRCLICK: a plain click on a row's own area of the reorderable list selects it once
            step("listsel " .. T .. ": before hr3", function() S.dH, S.dK = n("hlfocus"), FO().stats().rowClicks end) -- after the drag's own focus
            clickAt("hr3 own area", function() return rowPoint("ls.hr3") end)
            step("listsel " .. T .. ": hr3 clicked", function()
                check(n("hlfocus") == S.dH + 1 and FO().stats().rowClicks == S.dK + 1 and S.hlRow == "ls.hr3" and focusOn("ls.hb3") and n("hb3") == 0,
                    "LSRCLICK %s: a plain click on ls.hr3's own area selects it once (hl onFocus %d -> %d, %s), its button not clicked (%d)", T, S.dH, n("hlfocus"), tostring(S.hlRow), n("hb3"))
            end)
            step("listsel " .. T .. ": click 3 again", function()
                local x, y = centre("ls.b3")
                if not check(x ~= nil, "LSPOINT %s row 3's button has a point to click", T) then return end
                return request(string.format("click %d %d", x, y)), 40, "click row 3"
            end)
            step("listsel " .. T .. ": settle 3 again", function() return msAfter(1.0), 4 end)
            over("ls.nameA", "name A")
            step("listsel " .. T .. ": name A", function()
                local B = require(LOW .. ".ui.button")
                local ea, eb = C().els["ls.nameA"], C().els["ls.nameB"]
                local sa, ha = B._faceColors(ea)
                local sb, hb = B._faceColors(eb)
                check(ea.style.hoverNone == true and ha == sa and eb.style.hoverNone == nil and hb ~= sb, "LSNOHOVER %s: hover = none gives the button its own face on hover (%s), the other keeps the theme's (%s)", T, tostring(ha == sa), tostring(hb ~= sb))
            end)
            step("listsel " .. T .. ": shot name A", function() return request("shot ls-" .. T .. "-nohover"), 30, "screenshot nohover" end)
            over("ls.nameB", "name B")
            step("listsel " .. T .. ": shot name B", function() return request("shot ls-" .. T .. "-hoverface"), 30, "screenshot hoverface" end)
            step("listsel " .. T .. ": no entry", function()
                local o = {}
                for k, val in pairs(S.opts) do o[k] = val end
                o.entry = nil
                UI.list.create(o)
                return msAfter(0.3), 2
            end)
            key("ENTER", "enter without an entry", function()
                check(not focusOn("ls.entry") and focusOn("ls.b3"), "LSNOENTRY %s: Enter on a row of a list without entry does not move focus into the panel (focus %s)", T, tostring(SCR().stats().focus))
            end)
            -- core story 75: a real click opens the drop-down, one real click outside its list closes it
            step("listsel " .. T .. ": dropdown click", function()
                local x, y = centre("ls.dd")
                if not check(x ~= nil, "LSPOINT %s the drop-down has a point to click", T) then return end
                return request(string.format("click %d %d", x, y)), 40, "click the drop-down"
            end)
            step("listsel " .. T .. ": settle dropdown", function() return msAfter(1.0), 4 end)
            step("listsel " .. T .. ": shot ddopen", function() return request("shot ls-" .. T .. "-ddopen"), 30, "screenshot ddopen" end)
            step("listsel " .. T .. ": click outside", function()
                S.ddWasOpen = UI.dropdown.isOpen(S.dd)
                local rec = C().windows["#dd"]
                local w = rec and SCR()._widgetOf(rec)
                local all, card = w and X.absR(w), w and try(function() return X.absR(w.Card) end)
                if not check(S.ddWasOpen and all ~= nil and card ~= nil, "LSPOINT %s the list is open with a card to click outside of (open %s)", T, tostring(S.ddWasOpen)) then return end
                local x, y = math.floor(all.l + 20), math.floor((all.t + all.b) / 2)
                if not check(x < card.l or x > card.r or y < card.t or y > card.b, "LSPOINT %s the point is outside the list's card", T) then return end
                return request(string.format("click %d %d", x, y)), 40, "click outside"
            end)
            step("listsel " .. T .. ": settle outside", function() return msAfter(1.0), 4 end)
            step("listsel " .. T .. ": closed outside", function()
                check(S.ddWasOpen and not UI.dropdown.isOpen(S.dd) and n("dd") == 0, "LSOUTSIDE %s: one click outside closed the list (was open %s, open %s), onChange %d",
                    T, tostring(S.ddWasOpen), tostring(UI.dropdown.isOpen(S.dd)), n("dd"))
            end)
            step("listsel " .. T .. ": shot ddclosed", function() return request("shot ls-" .. T .. "-ddclosed"), 30, "screenshot ddclosed" end)
            step("listsel " .. T .. ": close", function()
                local st, f0 = FO().stats(), S.f0
                check(st.faults == f0.faults and st.rowFocusThrows == f0.rowFocusThrows, "LSSTATS %s: no new fault (faults %d, onFocus throws %d)", T, st.faults - f0.faults, st.rowFocusThrows - f0.rowFocusThrows)
                UI.screen.close(S.W)
                return msAfter(0.8), 3
            end)
            step("listsel " .. T .. ": removed", function()
                for _, id in ipairs({ "ls.list", "ls.hl", "ls.dp", "ls.np" }) do
                    local e = C().els[id]
                    if e and not e.removed then pcall(function() if e.kind == "list" then UI.list.remove(e.handle) else UI.panel.remove(e.handle) end end) end
                end
            end)
        end
        say("SCENARIO-NOTE listsel: nightmare then polar-night")
        pass("nightmare")
        pass("polar-night")
    end
    return LS
end
