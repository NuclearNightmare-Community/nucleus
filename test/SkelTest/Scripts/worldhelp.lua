-- <Core>SkelTest's part for release 15 polish story 14 (the game's own rows on World Settings feed the help line),
-- loaded by main.lua with dofile (main.lua is at Lua's 200-locals limit). Written for the VM (run.ps1 -Target vm).
--   worldhelp        Custom Game Settings staged (its bar has the help line). Create World, CONFIGURE, all four tabs:
--                    every game row and every mod row drawn there is hovered and then focused and the line must show one
--                    line (a game row: its "?"'s text, read by calling the screen's tooltip getter); SAVE WORLD PRESET
--                    too; no "?" drawn anywhere; under Nightmare and Polar Night, a shot per tab; the band's geometry.
--                    Design language story 47: the line is drawn in the theme's `text`, on the bar and in a Nucleus window
--                    (shots wh-<theme>-window).
--   worldhelp-stock  No Custom Game Settings. Every "?" is drawn and hovering one opens the game's tooltip; the band's
--                    geometry without a bar. Then this mod's own bar with a help line: the "?" go away and the line shows
--                    a game row's help; remove it: they are back and the tooltip opens again.
-- Never keeps a UObject across steps: widgets are found again each time.
return function(X, GS)
    local WH = {}
    local step, check, say, CORE = X.step, X.check, X.say, X.CORE
    local U8 = GS.util
    local try, v, prop, fname, str, msAfter, liveOf, center, rootOf, firstLine =
        U8.try, U8.v, U8.prop, U8.fname, U8.str, U8.msAfter, U8.liveOf, U8.center, U8.rootOf, U8.firstLine
    local LOWER = CORE:lower()
    local function core() return X.core() end
    local function mod(name) return require(LOWER .. ".ui." .. name) end

    local function screen() return liveOf(U8.CS_SHORT) end
    local function findIn(root, name)
        local stack, seen = { root }, 0
        while #stack > 0 and seen < 4096 do
            local w = table.remove(stack)
            seen = seen + 1
            if fname(w) == name then return w end
            local n = try(function() return w:GetChildrenCount() end) or 0
            for i = n - 1, 0, -1 do
                local c = try(function() return w:GetChildAt(i) end)
                if v(c) then stack[#stack + 1] = c end
            end
        end
        return nil
    end
    local function named(name)
        local s = screen()
        local w = s and prop(s, name)
        if w then return w end
        local r = s and rootOf(s)
        return r and findIn(r, name) or nil
    end
    local function visOf(w) return tonumber(try(function() return w:GetVisibility() end)) end
    -- Drawn: the widget and every parent up to its tree's root is neither Collapsed nor Hidden.
    local function drawn(w)
        for _ = 1, 32 do
            if not v(w) then return true end
            local vis = visOf(w)
            if vis == 1 or vis == 2 then return false end
            w = try(function() return w:GetParent() end)
        end
        return true
    end
    local function rect(w) return w and X.absR(w) or nil end
    local function rs(r) return r and string.format("(%.0f,%.0f)-(%.0f,%.0f)", r.l, r.t, r.r, r.b) or "?" end

    -- ---------------------------------------------------------------- the game's "?"s (read by this driver itself)
    local function readGame()
        local s = screen()
        local out = {}
        local arr = s:GetClass().Bindings
        local n = arr:GetArrayNum()
        local rows = {}
        for _, r in ipairs(mod("common").lookOf("createServer").rows) do rows[r.row] = r end
        say("WHBIND %d bindings on %s", n, fname(s))
        for i = 1, n do
            local b = arr[i]
            local name, pr, fn = str(b.ObjectName) or tostring(b.ObjectName), str(b.PropertyName), str(b.FunctionName)
            if pr == "ToolTipWidget" then
                local q = named(name)
                local chain, row, area, panel = {}, nil, nil, false
                local w = q
                for _ = 1, 16 do
                    w = w and try(function() return w:GetParent() end)
                    if not v(w) then break end
                    local wn = fname(w)
                    chain[#chain + 1] = wn
                    if not row and rows[wn] then row = wn end
                    if wn == "Overlay_0" then panel = true break end
                end
                local tip = try(function() return s[fn](s) end)
                local text = tip and v(tip) and str(try(function() return tip.Description end)) or nil
                say("WHQ %s fn=%s q=%s panel=%s row=%s chain=%s text=%s", name, tostring(fn), tostring(v(q)), tostring(panel), tostring(row), table.concat(chain, ">"),
                    text and string.format("%d bytes", #text) or "nil")
                if panel and v(q) then
                    local e = { name = name, fn = fn, row = row, text = text, ctl = row and rows[row].control or "Create_1" }
                    if not row then
                        -- SAVE WORLD PRESET: the nearest ancestor of the "?" that also holds Create_1
                        local p = q
                        for _ = 1, 16 do
                            p = p and try(function() return p:GetParent() end)
                            if not v(p) then break end
                            if findIn(p, "Create_1") then e.areaName = fname(p) break end
                        end
                    end
                    out[#out + 1] = e
                end
            end
        end
        return out
    end
    local function areaOf(e) return named(e.row or e.areaName or "") end

    -- ---------------------------------------------------------------- a queue of small waits inside one step
    local function queueStep(name, build, timeout)
        step(name, function()
            local q, at, wait = {}, 0, nil
            build(function(fn) q[#q + 1] = fn end)
            return function()
                if wait then
                    if not wait() then return false end
                    wait = nil
                end
                at = at + 1
                local fn = q[at]
                if not fn then return true end
                local ok, res = pcall(fn)
                if not ok then check(false, "WHQUEUE %s item %d threw: %s", name, at, firstLine(res)) return false end
                wait = res
                return false
            end, timeout or 900, name
        end)
    end

    local S = {}
    local function req(cmd) return X.request(cmd) end
    local function pause(sec) return msAfter(sec) end

    local function clickStep(label, finder)
        step("wh: click " .. label, function()
            local r = rect(finder())
            if not check(r ~= nil and r.r > r.l, "WHPOINT %s has a screen rectangle", label) then return end
            local x, y = center(r)
            return req(string.format("click %d %d", x, y)), 40, "click " .. label
        end)
    end
    local function settle(label, sec) step("wh: settle " .. label, function() return msAfter(sec), sec + 3 end) end
    local function shot(label) step("wh: shot " .. label, function() return req("shot " .. label), 30, "screenshot " .. label end) end

    local function toSettings(tag)
        X.waitWorld(tag, "NewMainMenu", 120)
        step(tag .. ": startup screen", function()
            local deadline = os.clock() + 60
            return function() return liveOf("UI_Startup_C") ~= nil or liveOf(U8.MENU_SHORT) ~= nil or os.clock() > deadline end, 65, "startup screen"
        end)
        settle("startup", 2)
        step(tag .. ": startup", function()
            if liveOf(U8.MENU_SHORT) then return end
            local done = req("key ENTER")
            local deadline, tries = os.clock() + 15, 1
            return function()
                if liveOf(U8.MENU_SHORT) then return true end
                if os.clock() > deadline and done() and tries < 4 then
                    tries, deadline = tries + 1, os.clock() + 15
                    done = req("key ENTER")
                end
                return false
            end, 70, "menu after Enter"
        end)
        settle("menu", 3)
        clickStep("START GAME", function() return prop(liveOf(U8.MENU_SHORT), U8.START) end)
        step("wh: create screen", function() return function() return screen() ~= nil end, 30, "Create World" end)
        settle("create screen", 2)
        clickStep("CONFIGURE", function() return prop(screen(), "Button_216") end)
        settle("configure", 3)
    end

    local function bar() local s = screen() local r = s and rootOf(s) return r and findIn(r, "NNWorldSettingsTabs") or nil end
    local function selectTab(i) local b = bar() return b and pcall(function() b.Tabs[i]:Select() end) end
    local function scrollTo(w)
        local sb = named("ScrollBox_54")
        if sb and w then pcall(function() sb:ScrollWidgetIntoView(w, false, 2, 0) end) end
    end

    local function lineText() return X.HP().lineText() end
    local function flat(s) return (s:gsub("\n", " ")) end
    -- The line shows the start of want (cut with "...more" when long), in one line.
    local function shows(t, want)
        if type(t) ~= "string" or t == "" or t:find("\n", 1, true) then return false end
        if want == nil then return true end
        local head = t:gsub("\u{2026}more$", "")
        local w = flat(want)
        local n = math.min(#head, #w, 24)
        return n > 0 and head:sub(1, n) == w:sub(1, n)
    end

    -- Every TextBlock reading "?" that is drawn on the screen (the game's and ours).
    local function drawnQuestions()
        local out = {}
        for _, t in ipairs(FindAllOf("TextBlock") or {}) do
            if v(t) and str(try(function() return t:GetText() end)) == "?" then
                local r = drawn(t) and rect(t)
                if r and r.r - r.l > 1 and r.b - r.t > 1 then out[#out + 1] = fname(t) .. rs(r) end
            end
        end
        return out
    end

    -- Custom Game Settings' rows drawn now: { { id, w } } (core row widgets tagged with its name).
    local function modRows()
        local out = {}
        for _, w in ipairs(FindAllOf("WBP_" .. CORE .. "Row_C") or {}) do
            if v(w) then
                local tag = str(try(function() return w.CoreTag end))
                local owner, id = (tag or ""):match("^" .. LOWER .. ":([^:]+):(.+)$")
                if owner == "CustomGameSettings" and drawn(w) then
                    local r = rect(w)
                    if r and r.r > r.l and r.b > r.t then out[#out + 1] = { id = id, w = w } end
                end
            end
        end
        table.sort(out, function(a, b) return a.id < b.id end)
        return out
    end
    local function modRow(id) for _, m in ipairs(modRows()) do if m.id == id then return m.w end end end

    -- The Buttons and CheckBoxes under w (into user widgets), for keyboard focus.
    local function focusables(w)
        local stack, seen, out = { w }, 0, {}
        while #stack > 0 and seen < 512 do
            local c = table.remove(stack, 1)
            seen = seen + 1
            local k = try(function() return c:GetClass():GetFName():ToString() end) or ""
            if (k == "Button" or k == "CheckBox" or k == "EditableTextBox" or k == "Slider" or k == "EditableText") and drawn(c) then out[#out + 1] = c end
            local tree = prop(c, "WidgetTree")
            local root = tree and prop(tree, "RootWidget")
            if root then stack[#stack + 1] = root end
            local n = try(function() return c:GetChildrenCount() end) or 0
            for i = 0, n - 1 do
                local ch = try(function() return c:GetChildAt(i) end)
                if v(ch) then stack[#stack + 1] = ch end
            end
        end
        return out
    end
    -- Gives keyboard focus to the first control of the row that takes it; false when none does.
    local function focusRow(row)
        for _, c in ipairs(row and focusables(row) or {}) do
            pcall(function() c:SetKeyboardFocus() end)
            if try(function() return c:HasKeyboardFocus() end) == true then return true end
        end
        return false
    end

    -- Hovers then focuses one row. find(): its widget now; want: the text to show (nil: any).
    local function probeRow(add, theme, tab, label, find, want)
        add(function() scrollTo(find()) return pause(0.3) end)
        add(function()
            local r = rect(find())
            if not check(r ~= nil and r.r > r.l, "WHPOINT %s %s has a rectangle", theme, label) then return end
            return req(string.format("move %d %d", math.floor(r.l + (r.r - r.l) * 0.2), math.floor((r.t + r.b) / 2)))
        end)
        add(function() return pause(0.8) end)
        add(function()
            local t = lineText()
            local ok = shows(t, want)
            check(ok, "WHHOVER %s tab %d %s: one line (%q)", theme, tab, label, tostring(t))
            S.hovered = (S.hovered or 0) + (ok and 1 or 0)
            return req("move 8 8")
        end)
        add(function() return pause(0.6) end)
        add(function()
            check(focusRow(find()), "WHFOCUSSET %s tab %d %s: a control took keyboard focus", theme, tab, label)
            return pause(0.9)
        end)
        add(function()
            local t = lineText()
            local w = find()
            check(shows(t, want), "WHFOCUS %s tab %d %s: one line (%q) rowFocused=%s", theme, tab, label, tostring(t),
                tostring(w and try(function() return w:HasFocusedDescendants() end)))
        end)
    end

    local function geom(tag)
        local parts = {}
        local function add(name, w) local r = rect(w) parts[#parts + 1] = name .. (r and string.format("=%.0f..%.0f", r.t, r.b) or "=?") end
        add("panel", named("Overlay_0"))
        add("scroll", named("ScrollBox_54"))
        add("footer", named("VerticalBox_1"))
        add("confirm", named("Create_3"))
        add("line", X.HP().lineBox())
        say("WHGEOM %s: %s", tag, table.concat(parts, " "))
        -- AC: nothing but a gap between the list and the footer (the footer holds CONFIRM, the line and the hints).
        local sc, ft = rect(named("ScrollBox_54")), rect(named("VerticalBox_1"))
        check(sc and ft and ft.t - sc.b <= 16, "WHBAND %s: %.0f units between the list and the footer", tag, sc and ft and ft.t - sc.b or -1)
        -- What fills the space around the list and the footer: every child of each box from the list up to the panel.
        local w = named("ScrollBox_54")
        for _ = 1, 4 do
            w = w and try(function() return w:GetParent() end)
            if not v(w) or fname(w) == "Overlay_0" then break end
            local kids = {}
            local n = try(function() return w:GetChildrenCount() end) or 0
            for i = 0, n - 1 do
                local c = try(function() return w:GetChildAt(i) end)
                local r = v(c) and rect(c)
                if r then kids[#kids + 1] = string.format("%s[v%s]=%.0f..%.0f", fname(c), tostring(visOf(c)), r.t, r.b) end
            end
            say("WHBOX %s %s %s: %s", tag, fname(w), rs(rect(w)), table.concat(kids, " "))
        end
    end

    -- Design language story 47 (DESIGN C36): the newest help line's TextBlock is drawn in the theme's `text` colour.
    -- owner: the mod whose line it is (each mod numbers its own widgets, so the newest of all would mix them up).
    local function lineOf(owner)
        return X.HP().newest("TextBlock", CORE .. "HelpText_" .. owner .. "_")
    end
    local function lineColour(id, theme, where, owner)
        local t = lineOf(owner)
        local c = t and try(function() local s = t.ColorAndOpacity.SpecifiedColor return { r = s.R, g = s.G, b = s.B } end)
        local want = mod("theme").themes[theme].color.text
        local function near(a, b) return type(a) == "number" and math.abs(a - b) <= 0.005 end
        check(c ~= nil and near(c.r, want.r) and near(c.g, want.g) and near(c.b, want.b),
            "%s %s %s: the help line is drawn %.3f,%.3f,%.3f (text %.3f,%.3f,%.3f)", id, theme, where,
            c and tonumber(c.r) or -1, c and tonumber(c.g) or -1, c and tonumber(c.b) or -1, want.r, want.g, want.b)
    end

    -- A Nucleus window with a help line, shot under both themes. After the theme passes: its TextBlock outlives the close
    -- until a GC and would be read in place of the bar's.
    local function windowPass()
        local HELP = "HP taken from a standard enemy hit."
        local mine = CORE .. "SkelTest"
        step("wh: help window", function()
            local ui = core().ui
            S.W = ui.screen.open{ id = "wh-hlw", size = { w = 800, h = 360 }, helpLine = true }
            local list = ui.list.create{ id = "wh-hlw.l", place = { screen = S.W, corner = "top-left" }, size = { 640, 160 } }
            local row = ui.row.create{ id = "wh-hlw.r", place = { list = list }, help = HELP }
            ui.text.create{ id = "wh-hlw.n", text = "ENEMY DAMAGE", place = { row = row, fill = 1 } }
            ui.button.create{ id = "wh-hlw.b", label = "GO", place = { row = row }, onClick = function() end }
            ui.hints.create{ id = "wh-hlw.h", place = { screen = S.W }, items = { { key = "a", label = "SELECT" } } }
            return msAfter(1.5), 4
        end)
        for _, theme in ipairs({ "nightmare", "polar-night" }) do
            step("wh: window theme " .. theme, function()
                ModRef:SetSharedVariable(LOWER .. ".ui.theme", theme)
                return msAfter(2.5), 6
            end)
            step("wh: window hover " .. theme, function()
                local el = mod("common").els["wh-hlw.b"]
                local w = el and el.ref and try(function() return core().deref(el.ref) end)
                local r = w and rect(w)
                if not check(r ~= nil and r.r > r.l, "WHPOINT %s the window's button has a rectangle", theme) then return end
                return req(string.format("move %d %d", center(r)))
            end)
            settle("window " .. theme, 1.0)
            step("wh: window check " .. theme, function()
                local w = lineOf(mine)
                local t = w and str(try(function() return w:GetText() end))
                check(shows(t, HELP), "WHWLINE %s: the window's line shows the row's help (%q)", theme, tostring(t))
                lineColour("WHWCOL", theme, "window", mine)
            end)
            shot("wh-" .. theme .. "-window")
        end
        step("wh: window close", function()
            core().ui.screen.close(S.W)
            return msAfter(1.0), 3
        end)
    end

    local function themePass(theme)
        step("wh: theme " .. theme, function()
            ModRef:SetSharedVariable(LOWER .. ".ui.theme", theme)
            return msAfter(3), 8
        end)
        for i = 1, 4 do
            step("wh: " .. theme .. " tab " .. i, function()
                check(selectTab(i) == true, "WHTAB %s tab %d selected", theme, i)
                return msAfter(1.0), 4
            end)
            queueStep("wh: " .. theme .. " rows of tab " .. i, function(add)
                local seen = 0
                for _, e in ipairs(S.game) do
                    local a = e.row and areaOf(e)
                    if a and drawn(a) then
                        seen = seen + 1
                        S.covered[theme .. e.name] = true
                        probeRow(add, theme, i, "game " .. e.row, function() return areaOf(e) end, e.text)
                    end
                end
                local mine = modRows()
                for _, m in ipairs(mine) do
                    local id = m.id
                    probeRow(add, theme, i, "mod " .. id, function() return modRow(id) end, nil)
                end
                say("WHROWS %s tab %d: %d game rows, %d mod rows", theme, i, seen, #mine)
                add(function()
                    local q = drawnQuestions()
                    check(#q == 0, "WHNOQ %s tab %d: no \"?\" drawn (%d: %s)", theme, i, #q, table.concat(q, " "))
                    geom(theme .. " tab" .. i)
                    lineColour("WHCOL", theme, "tab " .. i, "CustomGameSettings")
                    -- the shot: the pointer back on the tab's first row, so the line shows
                    local first
                    for _, e in ipairs(S.game) do local a = e.row and areaOf(e) if a and drawn(a) then first = a break end end
                    if first then scrollTo(first) end
                    return pause(0.5)
                end)
                add(function()
                    local sb = named("ScrollBox_54")
                    if sb then pcall(function() sb:ScrollToStart() end) end
                    return pause(0.4)
                end)
                add(function()
                    for _, e in ipairs(S.game) do
                        local a = e.row and areaOf(e)
                        local r = a and drawn(a) and rect(a)
                        if r then return req(string.format("move %d %d", math.floor(r.l + (r.r - r.l) * 0.2), math.floor((r.t + r.b) / 2))) end
                    end
                end)
                add(function() return pause(0.8) end)
                add(function() return req("shot wh-" .. theme .. "-tab" .. i) end)
            end)
        end
        queueStep("wh: " .. theme .. " SAVE WORLD PRESET", function(add)
            local e
            for _, x in ipairs(S.game) do if not x.row then e = x end end
            if not check(e ~= nil, "WHSAVE %s: the SAVE WORLD PRESET \"?\" binding was found", theme) then return end
            S.covered[theme .. e.name] = true
            add(function()
                local r = rect(prop(screen(), "Create_1"))
                if not check(r ~= nil and r.r > r.l, "WHPOINT %s SAVE WORLD PRESET has a rectangle", theme) then return end
                return req(string.format("move %d %d", center(r)))
            end)
            add(function() return pause(0.8) end)
            add(function()
                local t = lineText()
                check(shows(t, e.text), "WHHOVER %s SAVE WORLD PRESET: one line (%q)", theme, tostring(t))
                return req("shot wh-" .. theme .. "-save")
            end)
            add(function() return req("move 8 8") end)
            add(function() return pause(0.5) end)
            add(function()
                local c = prop(screen(), "Create_1")
                check(c ~= nil and pcall(function() c:SetKeyboardFocus() end), "WHFOCUSSET %s SAVE WORLD PRESET", theme)
                return pause(0.9)
            end)
            add(function()
                local t = lineText()
                check(shows(t, e.text), "WHFOCUS %s SAVE WORLD PRESET: one line (%q)", theme, tostring(t))
            end)
        end)
    end

    function WH.build()
        S.covered = {}
        toSettings("menu1")
        step("wh: read the game's \"?\"", function()
            S.game = readGame()
            local withText = 0
            for _, e in ipairs(S.game) do if e.text and e.text ~= "" then withText = withText + 1 end end
            check(#S.game >= 27 and withText == #S.game, "WHREAD %d game \"?\" under World Settings, %d with text", #S.game, withText)
        end)
        themePass("nightmare")
        themePass("polar-night")
        queueStep("wh: coverage", function(add)
            local missed, names, shown = {}, {}, {}
            for _, e in ipairs(S.game) do
                if not (S.covered["nightmare" .. e.name] and S.covered["polar-night" .. e.name]) then
                    missed[#missed + 1] = e
                    names[#names + 1] = e.row or e.name
                end
            end
            say("WHCOVER game \"?\" probed on no tab (rows another mod collapsed): %d %s", #missed, table.concat(names, ","))
            -- each missed row must be drawn on no tab (and be there to look at)
            for i = 1, 4 do
                add(function() selectTab(i) return pause(1.0) end)
                add(function()
                    for _, e in ipairs(missed) do
                        local a = areaOf(e)
                        if not a or drawn(a) then shown[#shown + 1] = (e.row or e.name) .. (a and " drawn on tab " or " not found on tab ") .. i end
                    end
                end)
            end
            add(function() check(#shown == 0, "WHCOVER every game row was probed but the collapsed ones (%s)", table.concat(shown, ", ")) end)
        end)
        windowPass()
        clickStep("CONFIRM WORLD SETTINGS", function() return prop(screen(), "Create_3") end)
        settle("confirm", 1.5)
        step("wh: end", function() ModRef:SetSharedVariable(LOWER .. ".ui.theme", "auto") end)
    end

    -- ---------------------------------------------------------------- without Custom Game Settings
    local function qWidgets()
        local out = {}
        for _, e in ipairs(S.game) do
            local q = named(e.name)
            if q then out[#out + 1] = { e = e, q = q } end
        end
        return out
    end
    -- The game's tooltip widgets now, by name (the "?"'s ToolTipWidget property stays nil: the binding feeds Slate only).
    local function tips()
        local out = {}
        for _, w in ipairs(FindAllOf("W_ToolTip3_C") or {}) do
            if v(w) then out[fname(w)] = str(try(function() return w.Description end)) or "" end
        end
        return out
    end
    local function hoverTooltip(add, label)
        add(function()
            for _, e in ipairs(S.game) do
                local a = e.row and areaOf(e)
                local q = named(e.name)
                if a and drawn(a) and q and drawn(q) then
                    scrollTo(a)
                    S.tip = e
                    return pause(0.5)
                end
            end
        end)
        add(function()
            local r = S.tip and rect(named(S.tip.name))
            if not check(r ~= nil and r.r > r.l, "WHPOINT %s a drawn \"?\" has a rectangle", label) then return end
            S.tipsBefore = tips()
            return req(string.format("move %d %d", center(r)))
        end)
        add(function() return pause(2) end)
        add(function()
            local q = S.tip and named(S.tip.name)
            local hov = q and try(function() return q:IsHovered() end)
            local made
            for name, text in pairs(tips()) do
                if not (S.tipsBefore or {})[name] and text == S.tip.text then made = name end
            end
            check(hov == true and made ~= nil,
                "WHTIP %s: hovering the \"?\" of %s makes the game's tooltip with its text (hovered=%s tooltip=%s)", label, tostring(S.tip and S.tip.row), tostring(hov), tostring(made))
            return req("shot wh-" .. label .. "-tooltip")
        end)
        add(function() return req("move 8 8") end)
        add(function() return pause(0.8) end)
    end
    local function allDrawn(add, label)
        for i = 1, 4 do
            add(function() selectTab(i) return pause(1.0) end)
            add(function()
                local n, bad = 0, {}
                for _, w in ipairs(qWidgets()) do
                    local a = w.e.row and areaOf(w.e)
                    if a and drawn(a) then
                        n = n + 1
                        if visOf(w.q) ~= 0 then bad[#bad + 1] = w.e.row .. "=" .. tostring(visOf(w.q)) end
                    end
                end
                check(n > 0 and #bad == 0, "WHALLQ %s tab %d: %d game rows, each \"?\" Visible (%s)", label, i, n, table.concat(bad, " "))
                geom(label .. " tab" .. i)
                return req("shot wh-" .. label .. "-tab" .. i)
            end)
        end
        add(function() selectTab(1) return pause(1.0) end)
    end

    function WH.buildStock()
        toSettings("menu1")
        step("wh: read the game's \"?\"", function()
            S.game = readGame()
            check(#S.game >= 27, "WHREAD %d game \"?\" under World Settings", #S.game)
        end)
        queueStep("wh: stock", function(add)
            allDrawn(add, "stock")
            hoverTooltip(add, "stock")
            add(function()
                S.hl = core().ui.hints.create{ id = "wh-hl", items = { { key = "a", label = "SELECT" } }, back = function() end, helpLine = true,
                    place = { host = "createServer", container = "VerticalBox_1", at = "end" } }
                return pause(2.5)
            end)
            add(function()
                local q = drawnQuestions()
                check(#q == 0, "WHNOQ own bar: no \"?\" drawn with a help line (%d: %s)", #q, table.concat(q, " "))
                geom("ownbar")
            end)
            add(function()
                for _, e in ipairs(S.game) do
                    local a = e.row and areaOf(e)
                    if a and drawn(a) then
                        scrollTo(a)
                        S.tip = e
                        return pause(0.5)
                    end
                end
            end)
            add(function()
                local r = rect(areaOf(S.tip))
                return req(string.format("move %d %d", math.floor(r.l + (r.r - r.l) * 0.2), math.floor((r.t + r.b) / 2)))
            end)
            add(function() return pause(1.0) end)
            add(function()
                local t = lineText()
                check(shows(t, S.tip.text), "WHHOVER own bar %s: one line (%q)", tostring(S.tip.row), tostring(t))
                return req("shot wh-ownbar-line")
            end)
            add(function() return req("move 8 8") end)
            add(function() core().ui.hints.remove(S.hl) return pause(2) end)
            allDrawn(add, "removed")
            hoverTooltip(add, "removed")
        end, 600)
    end

    return WH
end
