-- <Core>SkelTest's part for UI design system story 7 (the Theme setting on the title menu, the HUD and the Journal),
-- loaded by main.lua with dofile (main.lua is at Lua's 200-locals limit). themes.lua stays story 1's bad-input set; this
-- file is the themes scenario, one launch (VM, Tower Island):
--   1. the player's Theme setting on Nucleus (core's shared variable, read at each screen's open), then a return to the
--      title: MENUTHEME (NN_MenuContext's font, size and colour are polar-night's eyebrow role; NN_FieldNavigationBacking
--      has no brush resource) and a test element pinned nightmare that resolves polar-night; shot th-menu, audit th-menu
--   2. Tower Island (the HUD is made per map): HUDTHEME on TextBlock_3 (polar-night's value role) and HUDPIN (a HUD element
--      pinned nightmare, first resolved before the setting changed, resolves polar-night); shot th-hud, audit th-hud
--   3. the Journal by the real map key: JTHEME on MapWidget/TextBlock_2 (polar-night's tab role) and the Journal elements
--      (one pinned nightmare) polar-night; shot th-journal, audit th-journal
--   4. the pause menu only with core story 62 (a pauseMenu game screen): skipped otherwise, with a PTHEME skip line
--   5. the setting on Auto, the Journal opened again: JAUTO (TextBlock_2 back to the game's SemiBold 19, the elements
--      nightmare); shot th-journal-auto
-- UI design system story 10 (the game's menu buttons in polar-night), in the same launch: a SkelTest menu entry with style
-- "options" (Mod Manager's MANAGE MODS path) is added at menu1; at menu2 MENUBTN (every listed UI_Button_Master and the
-- entry on core's slot class; the slot class's default object's normal tint and OPTIONS's, QUIT's and the entry's label
-- colour are the tokens; each button's desired size read), MENUBTNFOCUS (SetKeyboardFocus on OPTIONS gives the focus
-- variant, focus on QUIT gives OPTIONS its normal class back; shot th-menu-buttons while OPTIONS is focused); PBTN only
-- with core story 62 (its skip line otherwise); at the end, with the setting on Auto, a return to the title:
-- MENUBTNRESTORE (every button and the entry on its game class, OPTIONS's label in the game's Normal text colour, each
-- desired size equal to MENUBTN's: nothing moved).
-- Then the setting goes back to what it was. Never keeps a UObject across steps: every widget is found again per step.
return function(X)
    local TS = {}
    local step, check, say, CORE = X.step, X.check, X.say, X.CORE
    local function core() return X.core() end
    local request = X.request
    local LOW = CORE:lower()
    local KEY = LOW .. ".ui.theme"
    local function try(fn) local ok, r = pcall(fn) if ok then return r end return nil end
    local function v(o) return o ~= nil and try(function() return o:IsValid() end) == true end
    local function fname(o) return v(o) and try(function() return o:GetFName():ToString() end) or "?" end
    local function msAfter(sec) local t = os.clock() + sec return function() return os.clock() >= t end end
    local function liveOf(short)
        for _, w in ipairs(FindAllOf(short) or {}) do
            if v(w) and try(function() return w:IsInViewport() end) then return w end
        end
        return nil
    end
    local function rootOf(o) local r = try(function() return o.WidgetTree.RootWidget end) return v(r) and r or nil end
    -- the first widget named name under root (bounded walk; user widgets are not entered)
    local function find(root, name)
        local st, n = { root }, 0
        while #st > 0 and n < 4096 do
            local w = table.remove(st)
            n = n + 1
            if fname(w) == name then return w end
            local c = try(function() return w:GetChildrenCount() end) or 0
            for i = c - 1, 0, -1 do
                local ch = try(function() return w:GetChildAt(i) end)
                if v(ch) then st[#st + 1] = ch end
            end
        end
        return nil
    end
    local function TH() return require(LOW .. ".ui.theme") end
    local function C() return require(LOW .. ".ui.common") end
    local function themeOf(h) local el = h and C().handleOf[h] return el and C().themeNameOf(el) or "?" end
    -- a TextBlock's face ("AlumniSans-Regular_Font"), size and colour
    local function textLook(tb)
        if not v(tb) then return nil end
        return {
            face = try(function() return tb.Font.FontObject:GetFName():ToString() end),
            size = try(function() return tonumber(tb.Font.Size) end),
            col = try(function() local c = tb.ColorAndOpacity.SpecifiedColor return { r = c.R, g = c.G, b = c.B, a = c.A } end),
        }
    end
    -- story 10: the menu buttons (names, slots), a button's style class short name, colours and sizes
    local BTNS = { "UI_Button_Master", "UI_Button_Master_1", "UI_Button_Master_2", "UI_Button_Master_3", "UI_Button_Master_4",
        "UI_Button_Master_5", "UI_Button_Master_6", "UI_Button_Master_7", "UI_Button_Master_8", "UI_Button_Master_89", "UI_Button_Master_104" }
    local SLOT = { UI_Button_Master = "Primary", UI_Button_Master_1 = "Primary", UI_Button_Master_104 = "Tab", UI_Button_Master_7 = "Tab" }
    local function slotOf(n) return SLOT[n] or "Secondary" end
    local function styleShort(b) return v(b) and try(function() return b.Style:GetFName():ToString() end) or nil end
    local function oursShort(slot, focus) return "BP_" .. CORE .. "MenuStyle_" .. slot .. (focus and "_Focus" or "") .. "_C" end
    local function gameShort(slot) return "BP_NNRemasterMenu" .. slot .. "_C" end
    local function labelCol(b)
        return v(b) and try(function() local c = b.ButtonText.ColorAndOpacity.SpecifiedColor return { r = c.R, g = c.G, b = c.B, a = c.A } end) or nil
    end
    local function sizeOf(b)
        return v(b) and try(function() b:ForceLayoutPrepass() local d = b:GetDesiredSize() return { x = tonumber(d.X), y = tonumber(d.Y) } end) or nil
    end
    local function colStr(c) return c and string.format("%.3f,%.3f,%.3f,%.3f", c.r, c.g, c.b, c.a) or "?" end
    local function szStr(z) return z and string.format("%.1fx%.1f", z.x, z.y) or "?" end
    -- The column's UI_Button_Master_C widgets in display order: its children (V8.2.3) or in boxes nested in it at most two
    -- panels deep (V8.3's native groups; game update V8.3 story 6). Core's rule (common.lua C.columnButtons), copied.
    local function columnButtons(col)
        local out = {}
        local function walk(w, depth)
            local n = try(function() return w:GetChildrenCount() end) or 0
            for i = 0, math.min(tonumber(n) or 0, 64) - 1 do
                local c = try(function() return w:GetChildAt(i) end)
                if v(c) then
                    if try(function() return c:GetClass():GetFName():ToString() end) == "UI_Button_Master_C" then out[#out + 1] = c
                    elseif depth < 2 then walk(c, depth + 1) end
                end
            end
        end
        if v(col) then walk(col, 0) end
        return out
    end
    -- the title menu's listed buttons and core's entry (the column's unnamed UI_Button_Master_C), by name (valid in this
    -- call)
    local function menuButtons()
        local mm = liveOf("MainMenu_C")
        local r = mm and rootOf(mm)
        if not r then return nil end
        local out, listed = {}, {}
        for _, n in ipairs(BTNS) do out[n] = find(r, n) listed[n] = true end
        for _, c in ipairs(columnButtons(find(r, "VerticalBox_104"))) do
            local nm = fname(c)
            if not listed[nm] then
                out.entry, out.entryName = c, nm
            end
        end
        return out
    end
    local function lookStr(l)
        if not l then return "none" end
        local c = l.col
        return string.format("%s %s (%s)", tostring(l.face), tostring(l.size), c and string.format("%.3f,%.3f,%.3f,%.3f", c.r, c.g, c.b, c.a) or "?")
    end
    local function near(a, b) return a ~= nil and b ~= nil and math.abs(a - b) < 0.002 end
    local function sameCol(c, t) return c ~= nil and t ~= nil and near(c.r, t.r) and near(c.g, t.g) and near(c.b, t.b) and near(c.a, t.a) end
    -- whether l is the theme role's face and size (and colour when withColor)
    local function isRole(l, role, withColor)
        if not (l and role) then return false end
        if l.face ~= "AlumniSans-" .. role.font .. "_Font" or l.size ~= role.size then return false end
        if not withColor then return true end
        local c = l.col
        return c ~= nil and near(c.r, role.color.r) and near(c.g, role.color.g) and near(c.b, role.color.b) and near(c.a, role.color.a)
    end
    local function setTheme(v2)
        ModRef:SetSharedVariable(KEY, v2)
        say("THSET Theme setting %s", v2)
    end
    local function shot(label) step("themes: shot " .. label, function() return request("shot " .. label), 30, "screenshot " .. label end) end
    local function audit(host, label)
        step("themes: audit " .. label, function()
            local ok, res = pcall(core().ui.debug.audit, { host = host, label = label })
            check(ok and type(res) == "table" and #res.faults == 0, "THAUDIT %s on %s faults=%s elements=%s%s", label, host,
                ok and tostring(#res.faults) or "?", ok and tostring(res.elements) or "?", ok and "" or (" (" .. tostring(res):match("^[^\n]*") .. ")"))
        end)
    end
    local S = {}
    local function journalOpen() return core().ui.journal.isOpen() end
    local function mapKey(phase, wantOpen)
        step(phase .. ": map key", function()
            say("THKEY %s pressing %s", phase, X.mapKey())
            return request("key " .. X.mapKey()), 30, phase .. " map key served"
        end)
        step(phase .. ": map " .. (wantOpen and "open" or "closed"), function()
            return function() return journalOpen() == wantOpen end, 10, phase .. " journal " .. (wantOpen and "open" or "closed")
        end)
        step(phase .. ": settle", function() return msAfter(1.5), 4 end)
    end
    -- the live Journal's MapWidget TextBlock_2 (MAP)
    local function journalMap()
        local j = liveOf("Journal_C")
        local mw = j and try(function() return j.MapWidget end)
        local r = v(mw) and rootOf(mw)
        return r and find(r, "TextBlock_2")
    end

    -- The title menu reached: past the press-any-key screen (UI_Startup_C takes keys only once it is up), Enter every
    -- 15 s until a MainMenu_C is in the viewport (the menu scenario's way).
    local function reachMenu(phase)
        step(phase .. ": startup screen", function()
            local deadline = os.clock() + 60
            return function() return liveOf("UI_Startup_C") ~= nil or liveOf("MainMenu_C") ~= nil or os.clock() > deadline end, 65, phase .. " startup screen"
        end)
        step(phase .. ": startup settle", function() return msAfter(2), 4 end)
        step(phase .. ": menu", function()
            if liveOf("MainMenu_C") then return end
            say("THSTARTUP %s requesting Enter (startup screen up: %s)", phase, tostring(liveOf("UI_Startup_C") ~= nil))
            local done = request("key ENTER")
            local deadline, tries = os.clock() + 15, 1
            return function()
                if liveOf("MainMenu_C") then return true end
                if os.clock() > deadline and done() and tries < 4 then
                    tries, deadline = tries + 1, os.clock() + 15
                    done = request("key ENTER")
                end
                return false
            end, 70, phase .. " menu after Enter"
        end)
    end

    -- ---------------------------------------------------------------- UI design system story 24: only the top window takes input
    -- Two panels shaped like Mod Manager's main window and its Configure window (the upper one smaller, centred over the
    -- lower), the Theme setting changed live both ways through core's own settings, then a real mouse hover and click over
    -- the lower window's buttons through the upper window: nothing may reach the lower window (zero clicks, not hovered,
    -- HitTestInvisible), the upper window stays Visible and still takes its own click. TOPINPUT lines.
    local TI = { lowHits = 0, lowHits2 = 0, upHits = 0 }
    local function visName(n)
        for k, val in pairs(C().VIS) do if val == n then return k end end
        return tostring(n)
    end
    local function winVis(id)
        local rec = C().windows[id]
        local w = rec and rec.ref and try(function() return C().deref(rec.ref) end)
        if not v(w) then return nil end
        return try(function() return w:GetVisibility() end)
    end
    local function elWidget(id)
        local e = C().els[id]
        return e and try(function() return require(LOW .. ".ui.text")._liveWidget(e) end) or nil
    end
    local function elPoint(id)
        local r = X.absR and X.absR(elWidget(id))
        if r and r.r > r.l then return math.floor((r.l + r.r) / 2 + 0.5), math.floor((r.t + r.b) / 2 + 0.5) end
    end
    local function hovered(id)
        local w = elWidget(id)
        if not w then return nil end
        return try(function() return w:IsHovered() end)
    end
    local function sayVis(label)
        local lo, up = winVis("tilo"), winVis("tiup")
        say("TOPINPUT vis %s lower=%s upper=%s", label, visName(lo), visName(up))
        return lo, up
    end
    local function topCheck(label)
        step("topinput: vis " .. label, function()
            local lo, up = sayVis(label)
            local V = C().VIS
            check(lo == V.HitTestInvisible and up == V.Visible, "TOPINPUT %s: the lower window reads HitTestInvisible and the upper Visible (lower=%s, upper=%s)",
                label, visName(lo), visName(up))
        end)
    end
    -- The Theme setting changed the way the player does it in Configure: the drop-down clicked with the real mouse, its
    -- option clicked (the list closes, onChange sets the setting through core's own settings).
    local function ddPoint(id, part)
        local w = elWidget(id)
        local p = w and part and try(function() return w[part] end) or w
        local r = p and X.absR and X.absR(p)
        if r and r.r > r.l then return math.floor((r.l + r.r) / 2 + 0.5), math.floor((r.t + r.b) / 2 + 0.5) end
    end
    local function themeStep(to, opt)
        if opt then
            step("topinput: open list " .. to, function()
                local x, y = ddPoint("ti.dd")
                if not check(x ~= nil, "TOPINPUT the Theme drop-down has a point to click") then return end
                return request(string.format("click %d %d", x, y)), 40, "click Theme drop-down"
            end)
            step("topinput: list settle " .. to, function() return msAfter(1.2), 4 end)
            step("topinput: choose " .. to, function()
                local x, y = ddPoint("#dd:o" .. opt, "Btn")
                if not check(x ~= nil, "TOPINPUT the %s option has a point to click", to) then return end
                say("TOPINPUT choosing the Theme %s", to)
                return request(string.format("click %d %d", x, y)), 40, "click option " .. to
            end)
        else
            -- back to polar-night: the choice is the game's arrows under nightmare; the setting is set through core's settings
            step("topinput: set " .. to, function()
                local ok, err = pcall(core().settings.setFor, CORE, "theme", to)
                say("TOPINPUT the Theme %s through core's settings (%s)", to, tostring(ok and err))
            end)
        end
        step("topinput: theme settle " .. to, function() return msAfter(2.5), 6 end)
        topCheck("after " .. to)
    end
    local function clickLow(label, id, field)
        step("topinput: move " .. label, function()
            local x, y = elPoint(id)
            if not check(x ~= nil, "TOPINPUT %s has a point to hover", label) then return end
            return request(string.format("move %d %d", x, y)), 30, "move " .. label
        end)
        step("topinput: hover " .. label, function()
            local hv = hovered(id)
            check(hv ~= true, "TOPINPUT %s: the lower button is not hovered through the upper window (IsHovered=%s)", label, tostring(hv))
            return msAfter(0.5), 3
        end)
        step("topinput: click " .. label, function()
            local x, y = elPoint(id)
            if not x then return end
            return request(string.format("click %d %d", x, y)), 40, "click " .. label
        end)
        step("topinput: clicked " .. label, function()
            check(TI[field] == 0, "TOPINPUT %s: no click reached the lower button (%d)", label, TI[field])
            return msAfter(0.5), 3
        end)
    end
    function TS.topInput()
        step("topinput: open", function()
            local UI = core().ui
            local lo = UI.screen.open{ id = "tilo", size = { w = 900, h = 560 }, theme = "polar-night", title = "TOP INPUT LOWER" }
            TI.lo = lo
            TI.h = TI.h or {}
            TI.h[#TI.h + 1] = UI.button.create{ id = "ti.low", label = "LOWER CENTRE", place = { screen = lo, absolute = { anchor = "center", x = 0, y = 0 } },
                onClick = function() TI.lowHits = TI.lowHits + 1 say("TOPINPUT lower centre clicked") end }
            TI.h[#TI.h + 1] = UI.button.create{ id = "ti.low2", label = "LOWER CORNER", place = { screen = lo, absolute = { anchor = "top-left", x = 0, y = 0 } },
                onClick = function() TI.lowHits2 = TI.lowHits2 + 1 say("TOPINPUT lower corner clicked") end }
            return msAfter(1.5), 4
        end)
        step("topinput: open upper", function()
            local UI = core().ui
            local up = UI.screen.open{ id = "tiup", size = { w = 500, h = 300 }, theme = "polar-night", title = "TOP INPUT UPPER" }
            TI.up = up
            -- Mod Manager's Configure draws a setting with values as a core.ui.choice (a drop-down under polar-night, arrows
            -- under nightmare: the element is swapped when the theme changes)
            TI.dd = UI.choice.create{ id = "ti.dd", options = { "AUTO", "NIGHTMARE", "NUCLEUS" }, selected = 3,
                place = { screen = up, absolute = { anchor = "top-left", x = 0, y = 0 } },
                onChange = function(_, i)
                    local to = ({ "auto", "nightmare", "polar-night" })[i]
                    local ok, err = pcall(core().settings.setFor, CORE, "theme", to)
                    if not (ok and err ~= false) then say("THEMESET setFor failed (%s)", tostring(err)) end
                end }
            TI.h[#TI.h + 1] = TI.dd
            TI.h[#TI.h + 1] = UI.button.create{ id = "ti.up", label = "UPPER", place = { screen = up, absolute = { anchor = "top-left", x = 0, y = 100 } },
                onClick = function() TI.upHits = TI.upHits + 1 say("TOPINPUT upper clicked") end }
            return msAfter(1.5), 4
        end)
        topCheck("opened")
        themeStep("nightmare", 2)
        clickLow("centre after nightmare", "ti.low", "lowHits")
        themeStep("polar-night", nil)
        clickLow("centre after polar-night", "ti.low", "lowHits")
        clickLow("corner after polar-night", "ti.low2", "lowHits2")
        step("topinput: move upper", function()
            local x, y = elPoint("ti.up")
            if not check(x ~= nil, "TOPINPUT the upper button has a point") then return end
            return request(string.format("click %d %d", x, y)), 40, "click upper"
        end)
        step("topinput: clicked upper", function()
            check(TI.upHits == 1, "TOPINPUT the upper window still takes its own click (%d)", TI.upHits)
            return msAfter(0.5), 3
        end)
        topCheck("end")
        step("topinput: close", function()
            local UI = core().ui
            for _, h in ipairs(TI.h or {}) do pcall(UI.button.remove, h) pcall(UI.choice.remove, h) end
            pcall(UI.screen.close, TI.lo)
            pcall(UI.screen.close, TI.up)
            return msAfter(1), 3
        end)
    end

    function TS.build()
        local function centerOf(w)
            local r = w and X.absR and X.absR(w)
            if r and r.r > r.l and r.b > r.t then return math.floor((r.l + r.r) / 2 + 0.5), math.floor((r.t + r.b) / 2 + 0.5), r end
            return nil
        end
        local function rs(r) return r and string.format("(%.0f,%.0f)-(%.0f,%.0f)", r.l, r.t, r.r, r.b) or "?" end
        local function pageIndexOf(want)
            local mm = liveOf("MainMenu_C")
            local sw = mm and try(function() return mm.WidgetSwitcher_1 end)
            if not v(sw) then return nil, nil end
            for i = 0, (try(function() return sw:GetChildrenCount() end) or 0) - 1 do
                local c = try(function() return sw:GetChildAt(i) end)
                local cls = v(c) and try(function() return c:GetClass():GetFName():ToString() end)
                if cls == want then return i, sw end
            end
            return nil, sw
        end
        -- story 35: the pieces of a page still in the game's worn look (Border/Image with an M_NN_Worn material, Button
        -- whose Normal brush has one), counted under the page's root (nested user widgets are walked too: their children
        -- are children of the page's tree in GetChildAt)
        local function wornIn(page)
            local r = v(page) and rootOf(page)
            if not r then return nil end
            local n, tot, st, seen = 0, 0, { r }, 0
            while #st > 0 and seen < 4096 do
                local w = table.remove(st)
                seen = seen + 1
                local cls = try(function() return w:GetClass():GetFName():ToString() end)
                local res
                if cls == "Border" then res = try(function() return w.Background.ResourceObject end)
                elseif cls == "Image" then res = try(function() return w.Brush.ResourceObject end)
                elseif cls == "Button" then res = try(function() return w.WidgetStyle.Normal.ResourceObject end) end
                if cls == "Border" or cls == "Image" or cls == "Button" then
                    tot = tot + 1
                    local nm = v(res) and try(function() return res:GetFName():ToString() end) or ""
                    if nm:find("M_NN_Worn", 1, true) then n = n + 1 end
                end
                for i = (try(function() return w:GetChildrenCount() end) or 0) - 1, 0, -1 do
                    local ch = try(function() return w:GetChildAt(i) end)
                    if v(ch) then st[#st + 1] = ch end
                end
            end
            return n, tot
        end
        -- the page widget itself: a child of the title menu's switcher (not in the viewport on its own)
        local function pageOf(cls)
            local i, sw = pageIndexOf(cls)
            local c = i ~= nil and try(function() return sw:GetChildAt(i) end)
            return v(c) and c or nil
        end
        local function pageButton(page, cls)
            local r = v(page) and rootOf(page)
            if not r then return nil end
            local st = { r }
            while #st > 0 do
                local w = table.remove(st)
                if try(function() return w:GetClass():GetFName():ToString() end) == cls then return w end
                for i = (try(function() return w:GetChildrenCount() end) or 0) - 1, 0, -1 do
                    local ch = try(function() return w:GetChildAt(i) end)
                    if v(ch) then st[#st + 1] = ch end
                end
            end
            return nil
        end
        -- UI design system story 35: the emotes page the way a player reaches it. The title menu's own EMOTES button
        -- (UI_Button_Master_8, a real click) opens it, the theme (polar-night) set while the menu it belongs to exists, as with a
        -- saved setting at launch. tag names the menu ("menu1": the first one, whose pages the game built at launch; "menu3":
        -- the one after a return to the title). Checks: the page's panels, images and buttons are off the game's worn
        -- materials (polar-night), the theme changes live both ways while it is open, the back button (a real click) and a
        -- second open (the page shown again by the game's handlers) keep the look.
        local EMOTES = { id = "emotes", cls = "UI_Emote_Menu_C", btn = "UI_Button_Master_8" }
        local function clickButton(tag, what, name)
            local mb = menuButtons()
            local x, y, r = centerOf(mb and mb[name])
            if not x then
                say("THPAGECLICK %s %s: %s has no rectangle", tag, what, name)
                return nil
            end
            say("THPAGECLICK %s %s: %s (%s) at (%d,%d) in %s", tag, what, name,
                tostring(try(function() return mb[name].ButtonText:GetText():ToString() end)), x, y, rs(r))
            return request(string.format("click %d %d", x, y)), 40, "click " .. name
        end
        local function wornCheck(tag, what, wantWorn)
            local n, tot = wornIn(pageOf(EMOTES.cls))
            if wantWorn then
                check(n ~= nil and n > 0, "THPAGELIVE %s %s: the game's worn material is back (%s of %s)", tag, what, tostring(n), tostring(tot))
            else
                check(n ~= nil and tot > 0 and n == 0, "THPAGETHEME %s %s: no worn material left (%s of %s)", tag, what, tostring(n), tostring(tot))
            end
        end
        -- the EMOTES button sits in the CUSTOMIZE sub-menu (the title menu's WidgetSwitcher_0 page 1): a real click on
        -- CUSTOMIZE (UI_Button_Master_6) first when EMOTES has no rectangle yet
        local function customize(tag, what)
            step("emotes " .. tag .. ": " .. what .. " customize", function()
                local mb = menuButtons()
                for _, bn in ipairs({ "UI_Button_Master_6", EMOTES.btn }) do
                    local b = mb and mb[bn]
                    local _, _, br = centerOf(b)
                    say("THBTN %s %s: %s text=%s visible=%s rect=%s", tag, what, bn, tostring(v(b) and try(function() return b.ButtonText:GetText():ToString() end)),
                        tostring(v(b) and try(function() return b:IsVisible() end)), rs(br))
                end
                if centerOf(mb and mb[EMOTES.btn]) then return end
                return clickButton(tag, what .. " (CUSTOMIZE first)", "UI_Button_Master_6")
            end)
            step("emotes " .. tag .. ": " .. what .. " customize settle", function() return msAfter(3.5), 6 end)
        end
        local function emotesFlow(tag)
            step("emotes " .. tag .. ": theme", function() setTheme("polar-night") return msAfter(1.5), 4 end)
            customize(tag, "open")
            step("emotes " .. tag .. ": click EMOTES", function()
                S.emotesOk = false
                local a, b, c = clickButton(tag, "open", EMOTES.btn)
                if a then S.emotesOk = true end
                return a, b, c
            end)
            step("emotes " .. tag .. ": settle", function() return msAfter(2.5), 5 end)
            step("emotes " .. tag .. ": opened", function()
                local i, sw = pageIndexOf(EMOTES.cls)
                local now = sw and try(function() return sw:GetActiveWidgetIndex() end)
                check(S.emotesOk and i ~= nil and now == i, "THPAGE %s: the EMOTES button's real click opened the page (switcher index %s, active %s)", tag, tostring(i), tostring(now))
                wornCheck(tag, "emotes page opened with the theme set before (polar-night)", false)
            end)
            shot("th-page-emotes-" .. tag)
            step("emotes " .. tag .. ": live nightmare", function() setTheme("nightmare") return msAfter(2.5), 5 end)
            step("emotes " .. tag .. ": live nightmare check", function() wornCheck(tag, "emotes page open, theme to nightmare", true) end)
            step("emotes " .. tag .. ": live polar-night", function() setTheme("polar-night") return msAfter(2.5), 5 end)
            step("emotes " .. tag .. ": live polar-night check", function() wornCheck(tag, "emotes page open, theme to polar-night", false) end)
            step("emotes " .. tag .. ": back click", function()
                local b = pageButton(pageOf(EMOTES.cls), "UI_Button_Master_C")
                local x, y, r = centerOf(b)
                S.noBack = not x
                if not x then say("THPAGEBACK %s: no back button rectangle; switching to page 0", tag) return end
                say("THPAGEBACK %s: %s at (%d,%d) in %s", tag, fname(b), x, y, rs(r))
                return request(string.format("click %d %d", x, y)), 40, "click back"
            end)
            step("emotes " .. tag .. ": back settle", function()
                local i, sw = pageIndexOf(EMOTES.cls)
                local now = sw and try(function() return sw:GetActiveWidgetIndex() end)
                say("THPAGEBACK %s: the switcher is on %s after the click", tag, tostring(now))
                if sw and (S.noBack or now == i) then pcall(function() sw:SetActiveWidgetIndex(0) end) end
                return msAfter(1.5), 4
            end)
            customize(tag, "reopen")
            step("emotes " .. tag .. ": reopen click", function()
                S.emotesOk = false
                local a, b, c = clickButton(tag, "reopen", EMOTES.btn)
                if a then S.emotesOk = true end
                return a, b, c
            end)
            step("emotes " .. tag .. ": reopen settle", function() return msAfter(2.5), 5 end)
            step("emotes " .. tag .. ": reopened", function()
                local i, sw = pageIndexOf(EMOTES.cls)
                local now = sw and try(function() return sw:GetActiveWidgetIndex() end)
                check(S.emotesOk and i ~= nil and now == i, "THPAGE %s: the page opened again by a real click (switcher index %s, active %s)", tag, tostring(i), tostring(now))
                wornCheck(tag, "emotes page opened again (polar-night)", false)
            end)
            shot("th-page-emotes-" .. tag .. "-reopen")
            step("emotes " .. tag .. ": nightmare", function() setTheme("nightmare") return msAfter(2.5), 5 end)
            step("emotes " .. tag .. ": nightmare check", function() wornCheck(tag, "emotes page open, nightmare (game's look)", true) end)
            shot("th-page-emotes-" .. tag .. "-nightmare")
            step("emotes " .. tag .. ": done", function()
                local _, sw = pageIndexOf(EMOTES.cls)
                if sw then pcall(function() sw:SetActiveWidgetIndex(0) end) end
                setTheme("polar-night")
                return msAfter(1), 3
            end)
        end
        -- ------------------------------------------------------------ UI design system story 37: the general restyler reaches
        -- every game window. The Start Game page (CreateServer_C's first page, Overlay_2) in polar-night beside CONFIGURE, live to
        -- nightmare and Auto and back, real mouse and keyboard on its choices, name box and buttons; OPTIONS on every tab; the
        -- match end screen created in the menu. P37* lines are the checks, the shots cs-page-*, op-tab*-*, end-* the pictures.
        local function str37(x) return x ~= nil and try(function() return x:ToString() end) or nil end
        local function hidden37(w)
            local vis = try(function() return tonumber(w:GetVisibility()) end)
            return vis == 1 or vis == 2
        end
        -- the worn materials still on the visible widgets under root (Border and Image brushes, Button Normal brushes; nested
        -- user widgets entered, a MultipleSelectBox_C only when withPickers): count, total, the first names, and a histogram
        -- of the classes seen (controls: CheckBox, Slider, MultipleSelectBox_C)
        local function worn37(root, withPickers)
            local n, tot, names, hist, seen, boxes = 0, 0, {}, {}, 0, {}
            local st = v(root) and { root } or {}
            while #st > 0 and seen < 6000 do
                local w = table.remove(st)
                seen = seen + 1
                local cls = try(function() return w:GetClass():GetFName():ToString() end) or "?"
                hist[cls] = (hist[cls] or 0) + 1
                if cls == "CheckBox" then boxes[#boxes + 1] = w end
                local res
                if cls == "Border" then res = try(function() return w.Background.ResourceObject end)
                elseif cls == "Image" then res = try(function() return w.Brush.ResourceObject end)
                elseif cls == "Button" then res = try(function() return w.WidgetStyle.Normal.ResourceObject end)
                elseif cls == "NNStartGameChoice" then -- story 14: V8.3.3's choice button; its strip is off when the brush draws nothing (DrawAs 0)
                    res = try(function() local br = w.WidgetStyle.Normal if tonumber(br.DrawAs) == 0 then return nil end return br.ResourceObject end)
                end
                if cls == "Border" or cls == "Image" or cls == "Button" or cls == "NNStartGameChoice" then
                    tot = tot + 1
                    local nm = v(res) and try(function() return res:GetFName():ToString() end) or ""
                    if nm:find("M_NN_Worn", 1, true) then
                        n = n + 1
                        if #names < 12 then names[#names + 1] = cls .. ":" .. fname(w) end
                    end
                end
                if withPickers or cls ~= "MultipleSelectBox_C" then
                    local kids = try(function() return w:GetChildrenCount() end) or 0
                    for i = kids - 1, 0, -1 do
                        local ch = try(function() return w:GetChildAt(i) end)
                        if v(ch) and not hidden37(ch) then st[#st + 1] = ch end
                    end
                    if kids == 0 then
                        local r = rootOf(w)
                        if r and not hidden37(r) then st[#st + 1] = r end
                    end
                end
            end
            return n, tot, names, hist, boxes
        end
        local function clickWidget37(label, getter)
            step("p37: click " .. label, function()
                local w = getter()
                local x, y, r = centerOf(w)
                if not x then say("P37CLICK %s: no rectangle", label) return nil end
                say("P37CLICK %s at (%d,%d) in %s", label, x, y, rs(r))
                return request(string.format("click %d %d", x, y)), 40, "click " .. label
            end)
        end
        local function csRoot37() local s = liveOf("CreateServer_C") return s and rootOf(s) end
        local function csFind37(name) local r = csRoot37() return r and find(r, name) end
        -- story 14: the Start Game page's widget tree on the build under test (class, name, visibility, worn brush, font), one
        -- P37TREE line per widget, so the restyle tables are re-mapped from what the game draws, not from the last build's names
        local function tree37(tag)
            local r = csRoot37()
            local ov = r and find(r, "Overlay_2")
            if not v(ov) then say("P37TREE %s: no page", tag) return end
            local seen = 0
            local function walk(w, depth)
                seen = seen + 1
                if seen > 700 or depth > 30 then return end
                local cls = try(function() return w:GetClass():GetFName():ToString() end) or "?"
                local extra = ""
                local res
                if cls == "Border" then res = try(function() return w.Background.ResourceObject end)
                elseif cls == "Image" then res = try(function() return w.Brush.ResourceObject end)
                elseif cls == "Button" or cls == "NNStartGameChoice" then res = try(function() return w.WidgetStyle.Normal.ResourceObject end) end
                if v(res) then extra = extra .. " brush=" .. (try(function() return res:GetFName():ToString() end) or "?") end
                if cls == "TextBlock" then extra = extra .. " " .. tostring(lookStr(textLook(w))) end
                if cls == "Button" or cls == "NNStartGameChoice" then
                    local bc = try(function() local c = w.BackgroundColor return string.format("bg=%.2f,%.2f,%.2f,%.2f", c.R, c.G, c.B, c.A) end)
                    if bc then extra = extra .. " " .. bc end
                end
                say("P37TREE %s %s%s %s vis=%s%s", tag, string.rep(" ", depth), cls, fname(w), tostring(try(function() return tonumber(w:GetVisibility()) end)), extra)
                local kids = try(function() return w:GetChildrenCount() end) or 0
                for i = 0, kids - 1 do
                    local ch = try(function() return w:GetChildAt(i) end)
                    if v(ch) then walk(ch, depth + 1) end
                end
                if kids == 0 then
                    local rr = rootOf(w)
                    if rr then walk(rr, depth + 1) end
                end
            end
            walk(ov, 0)
        end
        local P37 = {}
        -- the first page as it is drawn now: polar-night (every worn piece off, its panel and strips flat, its titles in rowTitle)
        -- or the game's (the worn pieces back, Medium 20 titles)
        local function pageCheck37(what, polarNight)
            local r = csRoot37()
            local ov = r and find(r, "Overlay_2")
            local n, tot, names = worn37(ov, false)
            -- story 14 (V8.3.3): the panel is the Border in the NNStartSurface frame, the first strip the session type choice's Normal
            -- brush (drawn when its DrawAs is not 0)
            local surf = r and find(r, "NNStartSurface")
            local bg = surf and try(function() return surf:GetContent() end)
            local res = v(bg) and try(function() return bg.Background.ResourceObject end)
            local st = r and find(r, "NNStartSessionType")
            local sres = st and try(function() local br = st.WidgetStyle.Normal if tonumber(br.DrawAs) == 0 then return nil end return br.ResourceObject end)
            local l = textLook(r and find(r, "TextBlock_3"))
            local role = TH().themes["polar-night"].type.rowTitle
            say("P37PAGE %s: worn %s of %s (%s); panel %s, first strip %s, title %s", what, tostring(n), tostring(tot), table.concat(names, ","),
                v(res) and "worn" or "flat", v(sres) and "worn" or "flat", lookStr(l))
            if polarNight then
                check(ov ~= nil and n == 0 and v(bg) and not v(res) and not v(sres) and isRole(l, role, true),
                    "P37PAGE %s: the first page in the Nucleus look (no worn piece left: %s of %s; panel %s, strip %s; title %s)", what, tostring(n), tostring(tot),
                    v(res) and "worn" or "flat", v(sres) and "worn" or "flat", lookStr(l))
            else
                check(ov ~= nil and n and n > 0 and v(res) and v(sres) and l ~= nil and l.size == 21, -- 21 (SemiBold) since V8.3.3 (the tree dump of story 14), 20 before
                    "P37PAGE %s: the first page in the game's look (worn %s of %s; panel %s, strip %s; title %s)", what, tostring(n), tostring(tot),
                    v(res) and "worn" or "flat", v(sres) and "worn" or "flat", lookStr(l))
            end
        end
        local function labelRule37(name) local t = csFind37(name) return t and try(function() return tonumber(t.ColorAndOpacity.ColorUseRule) end) end
        -- UI design system story 46: the game's pickers on the first page are drop-downs under polar-night (core's WBP dropdown in the
        -- picker's box, the real picker collapsed behind it) and the arrows again under nightmare and auto (no drop-down left)
        local PICKS46 = { "MultipleSelectBox_4", "MultipleSelectBox_13", "MultipleSelectBox_12", "MultipleSelectBox_11" }
        local function ddOf46(name)
            local m = csFind37(name)
            local par = m and try(function() return m:GetParent() end)
            if not v(par) then return nil, nil end
            for i = 0, (try(function() return par:GetChildrenCount() end) or 0) - 1 do
                local c = try(function() return par:GetChildAt(i) end)
                if v(c) and try(function() return c:GetClass():GetFName():ToString() end) == C().DROPDOWN_SHORT then return c, par end
            end
            return nil, par
        end
        local function pickCheck46(what, polarNight)
            local bad = {}
            for _, n in ipairs(PICKS46) do
                local m = csFind37(n)
                local vis = m and try(function() return tonumber(m:GetVisibility()) end)
                local dd, par = ddOf46(n)
                local live = dd ~= nil and centerOf(dd) ~= nil
                if polarNight then
                    if vis ~= 1 or not live then bad[#bad + 1] = string.format("%s vis=%s dropdown=%s parent=%s", n, tostring(vis), tostring(live), fname(par)) end
                elseif m == nil or vis == 1 or dd ~= nil then
                    bad[#bad + 1] = string.format("%s vis=%s dropdown=%s", n, tostring(vis), tostring(dd ~= nil))
                end
            end
            check(#bad == 0, "P46PICK %s: %s (%s)", what, polarNight and "every game picker is a drop-down, its picker collapsed" or "the arrows are back on every picker and no drop-down is left",
                #bad == 0 and (#PICKS46 .. " pickers") or table.concat(bad, "; "))
        end
        -- the visible options of the open list, top to bottom
        local function optionPoints46()
            local out = {}
            for _, w in ipairs(FindAllOf(C().OPTION_SHORT) or {}) do
                if v(w) then
                    local x, y = centerOf(w)
                    if x then out[#out + 1] = { x = x, y = y } end
                end
            end
            table.sort(out, function(a, b) return a.y < b.y end)
            return out
        end
        -- the title menu's own page (WidgetSwitcher_0 page 0: START GAME, OPTIONS), as after a click on its BACK from CUSTOMIZE
        local function mainPage37(tag)
            step("p37 " .. tag .. ": main page", function()
                local mm = liveOf("MainMenu_C")
                local sw = mm and try(function() return mm.WidgetSwitcher_0 end)
                local was = v(sw) and try(function() return sw:GetActiveWidgetIndex() end)
                if v(sw) then pcall(function() sw:SetActiveWidgetIndex(0) end) end
                say("P37MAIN %s: the menu's sub-page switcher was on %s, now 0", tag, tostring(was))
                return msAfter(1.5), 4
            end)
        end
        -- a pick through a picker's drop-down with the real mouse, read back from the real picker: the drop-down clicked, the option
        -- of index want(items, cur) (1-based) clicked, then P46<id> compares SelectedOption with it (and notes map/choice's view)
        local function pickVia46(tag, id, name, label, want)
            local R = {}
            clickWidget37("the " .. label .. " drop-down", function() return ddOf46(name) end)
            step("p37 " .. tag .. ": " .. label .. " list settle", function() return msAfter(1.0), 4 end)
            step("p37 " .. tag .. ": " .. label .. " choose", function()
                local m = csFind37(name)
                R.items = {}
                try(function() m.Items:ForEach(function(_, e) R.items[#R.items + 1] = str37(e) or str37(try(function() return e:get() end)) or "?" end) end)
                R.cur = try(function() return tonumber(m:GetSelectedIndex()) end)
                R.target = want(R.items, R.cur)
                local pts = optionPoints46()
                local p = R.target and pts[R.target]
                if not check(p ~= nil, "P46%s the %s list has a point for option %s of %d (%d visible)", id, label, tostring(R.target), #R.items, #pts) then return end
                return request(string.format("click %d %d", p.x, p.y)), 40, "click the " .. label .. " option"
            end)
            step("p37 " .. tag .. ": " .. label .. " settle", function() return msAfter(0.8), 3 end)
            step("p37 " .. tag .. ": " .. label .. " check", function()
                local sel = str37(try(function() return csFind37(name).SelectedOption end))
                local pk = R.target and R.items[R.target]
                local seen = try(function() return require(LOW .. ".map.choice")._peek() end)
                say("P46%s %s: the real picker reads '%s' (option %s of %s); map.choice sees %s", id, label, tostring(sel), tostring(R.target), table.concat(R.items or {}, ","), tostring(seen))
                check(pk ~= nil and sel == pk, "P46%s a real click on the %s drop-down's option '%s' made the real picker read '%s' (was '%s')", id, label, tostring(pk), tostring(sel), tostring(R.items and R.items[(R.cur or -2) + 1]))
            end)
            return R
        end
        -- the visible options of the open list, top to bottom
        -- UI design system story 48: nothing on Create World's first page moves when the pointer or the keyboard focus lands on a
        -- group. Per group (the game's choice button, its parent, its label and the label's box, the picker, core's drop-down) the
        -- absolute rectangle and the render transform at rest, just after the pointer arrives, settled, and with keyboard focus;
        -- HVMOVE lines are the report, HVSTILL the check (0.5 px, transform 0.001)
        local HV48 = {
            { "session type", "NNStartSessionType", "TextBlock_3", "MultipleSelectBox_4" },
            { "map", "NNStartMap", "TextBlock_37", "MultipleSelectBox_12" },
            { "mode", "NNStartMode", "TextBlock_72", "MultipleSelectBox_13" },
            { "preset", "NNStartPreset", "TextBlock_31", "MultipleSelectBox_11" },
            { "configure", "Button_216", "TextBlock_6", nil },
        }
        local function parentOf48(w) return v(w) and try(function() local p = w:GetParent() return v(p) and p or nil end) or nil end
        local function pieces48(g)
            local btn, lbl, pk = csFind37(g[2]), csFind37(g[3]), g[4] and csFind37(g[4])
            return {
                { "button", btn }, { "buttonParent", parentOf48(btn) }, { "label", lbl }, { "labelBox", parentOf48(lbl) },
                { "picker", pk }, { "dropdown", g[4] and (ddOf46(g[4])) or nil },
            }
        end
        local function tf48(w)
            return v(w) and try(function() local t = w.RenderTransform return { t.Translation.X, t.Translation.Y, t.Scale.X, t.Scale.Y, t.Shear.X, t.Shear.Y, t.Angle } end)
        end
        local function snap48(g)
            local out = {}
            for _, pc in ipairs(pieces48(g)) do
                local w = pc[2]
                if v(w) then
                    local _, _, r = centerOf(w)
                    out[#out + 1] = { name = pc[1], r = r, t = tf48(w) }
                end
            end
            return out
        end
        local function line48(sn)
            local f = {}
            for _, e in ipairs(sn) do f[#f + 1] = string.format("%s=%s t=%s", e.name, rs(e.r), e.t and table.concat(e.t, ",") or "?") end
            return table.concat(f, " ")
        end
        local function diff48(a, b)
            local bad, by = {}, {}
            for _, e in ipairs(b) do by[e.name] = e end
            for _, e in ipairs(a) do
                local o = by[e.name]
                if o and e.r and o.r then
                    local d = math.max(math.abs(e.r.l - o.r.l), math.abs(e.r.t - o.r.t), math.abs(e.r.r - o.r.r), math.abs(e.r.b - o.r.b))
                    if d > 0.5 then bad[#bad + 1] = string.format("%s moved %.1f px (%s -> %s)", e.name, d, rs(e.r), rs(o.r)) end
                end
                if o and e.t and o.t then
                    for i = 1, #e.t do
                        if math.abs((e.t[i] or 0) - (o.t[i] or 0)) > 0.001 then bad[#bad + 1] = string.format("%s render transform [%d] %s -> %s", e.name, i, tostring(e.t[i]), tostring(o.t[i])) break end
                    end
                end
            end
            return bad
        end
        local function hoverProbe48(tag, theme)
            local H = {}
            for gi, g in ipairs(HV48) do
                local k = tag .. " " .. theme .. " " .. g[1]
                step("p48 " .. k .. ": away", function() return request("move 40 40"), 30, "move away" end)
                step("p48 " .. k .. ": rest", function() H.rest = snap48(g) say("HVMOVE %s rest: %s", k, line48(H.rest)) return msAfter(0.5), 3 end)
                step("p48 " .. k .. ": hover", function()
                    local x, y = centerOf(csFind37(g[2]))
                    if not check(x ~= nil, "HVSTILL %s has a point", k) then return end
                    return request(string.format("move %d %d", x, y)), 30, "move onto " .. g[1]
                end)
                if gi == 1 then
                    -- the button's scale just after the pointer arrived, every 50 ms: does the game set it again each frame?
                    for i = 1, 6 do
                        step("p48 " .. k .. ": sample " .. i, function()
                            local sc = try(function() local s = csFind37(g[2]).RenderTransform.Scale return string.format("%.4f,%.4f", s.X, s.Y) end)
                            say("HVSAMPLE %s %d: button scale %s", k, i, tostring(sc))
                            return msAfter(0.05), 2
                        end)
                    end
                end
                step("p48 " .. k .. ": hover early", function() return msAfter(0.2), 3 end)
                step("p48 " .. k .. ": hover early read", function() H.early = snap48(g) say("HVMOVE %s hover 0.2 s: %s", k, line48(H.early)) return msAfter(0.8), 3 end)
                step("p48 " .. k .. ": hover read", function()
                    H.hov = snap48(g)
                    say("HVMOVE %s hover 1 s: %s (IsHovered=%s)", k, line48(H.hov), tostring(try(function() return csFind37(g[2]):IsHovered() end)))
                    local bad = diff48(H.rest, H.early)
                    for _, x in ipairs(diff48(H.rest, H.hov)) do bad[#bad + 1] = x end
                    check(#H.rest > 0 and (#bad == 0 or theme ~= "polar-night"), "HVSTILL %s: %s (%s)", k, theme == "polar-night" and "nothing moves on hover" or "the game's own hover, reported only", #bad == 0 and (#H.rest .. " pieces read, none moved") or (theme == "polar-night" and "" or (#bad .. " readings differ: ")) .. table.concat(bad, "; "))
                end)
                if gi == 1 then shot("hv-" .. theme .. "-hover") end
                step("p48 " .. k .. ": focus", function()
                    local ok = try(function() csFind37(g[2]):SetKeyboardFocus() return true end)
                    say("HVMOVE %s keyboard focus on the button: %s", k, tostring(ok))
                    return request("move 40 40"), 30, "move away"
                end)
                step("p48 " .. k .. ": focus settle", function() return msAfter(0.8), 3 end)
                step("p48 " .. k .. ": focus read", function()
                    H.foc = snap48(g)
                    local bad = diff48(H.rest, H.foc)
                    say("HVMOVE %s focus: %s", k, line48(H.foc))
                    check(#bad == 0 or theme ~= "polar-night", "HVSTILL %s: %s (%s)", k, theme == "polar-night" and "nothing moves on keyboard focus" or "the game's own focus look, reported only", #bad == 0 and "same as rest" or table.concat(bad, "; "))
                end)
            end
        end
        local function startPageFlow(tag)
            mainPage37(tag)
            step("p37 " .. tag .. ": theme polar-night", function() setTheme("polar-night") return msAfter(1.5), 4 end)
            step("p37 " .. tag .. ": START GAME", function() return clickButton(tag, "Start Game page", "UI_Button_Master") end)
            step("p37 " .. tag .. ": opened", function() return function() return liveOf("CreateServer_C") ~= nil end, 20, "CreateServer_C open" end)
            step("p37 " .. tag .. ": settle", function() return msAfter(3), 6 end)
            step("p37 " .. tag .. ": polar-night check", function() pageCheck37(tag .. " polar-night", true) pickCheck46(tag .. " polar-night", true) P37.rule0 = labelRule37("TextBlock_1") end)
            step("p37 " .. tag .. ": tree", function() tree37(tag .. " polar-night") end)
            shot("cs-page-polar-night")
            -- beside CONFIGURE (the panel of the rows below the fold), then CONFIRM WORLD SETTINGS back to the first page
            clickWidget37("CONFIGURE", function() return csFind37("Button_216") end)
            step("p37 " .. tag .. ": configure settle", function() return msAfter(1.5), 4 end)
            shot("cs-configure-polar-night")
            -- story 46: a world setting on the Expedition tab through its drop-down (Difficulty: the option after the current one), then back
            local DIFF = pickVia46(tag, "ROW", "MultipleSelectBox_6", "Difficulty", function(items, cur) return cur and cur + 2 <= #items and cur + 2 or nil end)
            pickVia46(tag, "ROWBACK", "MultipleSelectBox_6", "Difficulty (back)", function(items) return DIFF.cur and DIFF.cur + 1 or nil end)
            clickWidget37("CONFIRM WORLD SETTINGS", function() return csFind37("Create_3") end)
            step("p37 " .. tag .. ": configure closed", function() return msAfter(1.5), 4 end)
            step("p37 " .. tag .. ": back on the page", function() pageCheck37(tag .. " polar-night after CONFIGURE", true) end)
            step("p37 " .. tag .. ": live nightmare", function() setTheme("nightmare") return msAfter(2.5), 5 end)
            step("p37 " .. tag .. ": live nightmare check", function() pageCheck37(tag .. " live nightmare", false) pickCheck46(tag .. " live nightmare", false) end)
            step("p37 " .. tag .. ": tree nightmare", function() tree37(tag .. " nightmare") end)
            shot("cs-page-nightmare")
            hoverProbe48(tag, "nightmare")
            step("p37 " .. tag .. ": live polar-night", function() setTheme("polar-night") return msAfter(2.5), 5 end)
            step("p37 " .. tag .. ": live polar-night check", function() pageCheck37(tag .. " live polar-night", true) pickCheck46(tag .. " live polar-night", true) end)
            step("p37 " .. tag .. ": live auto", function() setTheme("auto") return msAfter(2.5), 5 end)
            step("p37 " .. tag .. ": live auto check", function() pageCheck37(tag .. " live auto", false) pickCheck46(tag .. " live auto", false) end)
            shot("cs-page-auto")
            step("p37 " .. tag .. ": polar-night again", function() setTheme("polar-night") return msAfter(2.5), 5 end)
            step("p37 " .. tag .. ": polar-night again check", function() pageCheck37(tag .. " polar-night again", true) end)
            hoverProbe48(tag, "polar-night")
            -- story 46: real mouse on a choice: the session type's drop-down opens, its next option is clicked and the real picker
            -- follows (the game's handler ran as for an arrow click), then the first option back
            local function box() return csFind37("MultipleSelectBox_4") end
            local function shown() return str37(try(function() return box().SelectedOption end)) end
            local function selIdx() return try(function() return tonumber(box():GetSelectedIndex()) end) end
            local function count() return try(function() local n = 0 box().Items:ForEach(function() n = n + 1 end) return n end) end
            local function openList(label)
                clickWidget37("the session type's drop-down (" .. label .. ")", function() local d = ddOf46("MultipleSelectBox_4") return d end)
                step("p37 " .. tag .. ": list settle (" .. label .. ")", function() return msAfter(1.0), 4 end)
            end
            step("p37 " .. tag .. ": session type before", function() P37.sel0, P37.idx0, P37.n0 = shown(), selIdx(), count() end)
            openList("next")
            step("p37 " .. tag .. ": choose next option", function()
                local pts = optionPoints46()
                check(P37.n0 ~= nil and #pts == P37.n0, "P46LIST the open list shows the picker's %s options (%d visible)", tostring(P37.n0), #pts)
                local p = P37.idx0 and pts[P37.idx0 + 2]
                if not check(p ~= nil, "P46LIST the option after the current one has a point to click") then return end
                return request(string.format("click %d %d", p.x, p.y)), 40, "click the next option"
            end)
            step("p37 " .. tag .. ": next option settle", function() return msAfter(0.8), 3 end)
            step("p37 " .. tag .. ": next option check", function()
                local sel = shown()
                check(P37.sel0 ~= nil and sel ~= nil and sel ~= P37.sel0 and selIdx() == (P37.idx0 or -9) + 1,
                    "P46CHOICE a real click on the drop-down's next option changed the real picker (%s to %s)", tostring(P37.sel0), tostring(sel))
            end)
            openList("back")
            step("p37 " .. tag .. ": choose first option back", function()
                local pts = optionPoints46()
                local p = P37.idx0 and pts[P37.idx0 + 1]
                if not check(p ~= nil, "P46LIST the original option has a point to click") then return end
                return request(string.format("click %d %d", p.x, p.y)), 40, "click the original option"
            end)
            step("p37 " .. tag .. ": back option check", function()
                check(shown() == P37.sel0, "P46CHOICE a real click on the drop-down's original option put the session type back (%s, was %s)", tostring(shown()), tostring(P37.sel0))
                return msAfter(0.3), 2
            end)
            -- story 46: keys on the session-type drop-down. Left / Right are not core's on a game screen (the game's own start-game
            -- choice may act on Right): Right is only recorded, and the drop-down must show the real picker's option within 1.5 s
            local function focusDd46()
                local d = ddOf46("MultipleSelectBox_4")
                return d and try(function() d.Btn:SetKeyboardFocus() return true end)
            end
            local function ddShown46()
                local d = ddOf46("MultipleSelectBox_4")
                return d and str37(try(function() return d.Value:GetText() end))
            end
            step("p37 " .. tag .. ": focus the drop-down", function()
                say("P46KEY the session type drop-down focused: %s", tostring(focusDd46()))
                P37.k0, P37.s0 = selIdx(), shown()
                return msAfter(0.5), 3
            end)
            step("p37 " .. tag .. ": key RIGHT", function() return request("key RIGHT"), 30, "key RIGHT" end)
            step("p37 " .. tag .. ": key RIGHT settle", function() return msAfter(1.5), 6 end)
            step("p37 " .. tag .. ": key RIGHT check", function()
                say("P46KEY a Right key on the focused drop-down: the real picker went %s -> %s (recorded only)", tostring(P37.k0), tostring(selIdx()))
                check(ddShown46() ~= nil and ddShown46() == shown(), "P46KEY the drop-down shows the real picker's option after the key ('%s' vs '%s')", tostring(ddShown46()), tostring(shown()))
            end)
            -- Enter opens the list, Up / Down move its focus to the other option, Enter chooses; the same keys put the original back
            local function keyPick46(label, wantIdx)
                step("p37 " .. tag .. ": " .. label .. " focus", function() P37.kc = selIdx() focusDd46() return msAfter(0.5), 3 end)
                step("p37 " .. tag .. ": " .. label .. " ENTER", function() return request("key ENTER"), 30, "key ENTER (open)" end)
                step("p37 " .. tag .. ": " .. label .. " opened", function()
                    local n = count()
                    local pts = optionPoints46()
                    check(n ~= nil and #pts == n, "P46KEYLIST %s: Enter on the focused drop-down opened its list (%d of %s options visible)", label, #pts, tostring(n))
                    P37.kt = wantIdx(P37.kc, n)
                    return request(P37.kt > P37.kc and "key DOWN" or "key UP"), 30, "key DOWN/UP"
                end)
                step("p37 " .. tag .. ": " .. label .. " move", function() return msAfter(0.6), 3 end)
                step("p37 " .. tag .. ": " .. label .. " ENTER choose", function() return request("key ENTER"), 30, "key ENTER (choose)" end)
                step("p37 " .. tag .. ": " .. label .. " check", function()
                    check(selIdx() == P37.kt and #optionPoints46() == 0, "P46KEYLIST %s: Enter chose the option, the real picker moved %s -> %s and the list closed (%d options still visible)", label, tostring(P37.kc), tostring(selIdx()), #optionPoints46())
                    return msAfter(1.0), 4
                end)
            end
            keyPick46("other option", function(cur, n) return cur + 1 < n and cur + 1 or cur - 1 end)
            keyPick46("original back", function(cur) return P37.k0 end)
            -- Bunker when the MAP picker lists it (a map mod installed), else the last option (the themes run installs none)
            -- always an option other than the current one (the check must see the picker change), then the original back
            local MAPR = pickVia46(tag, "MAP", "MultipleSelectBox_12", "MAP", function(items, cur)
                for i, t in ipairs(items) do if t == "Bunker" and i ~= (cur or -9) + 1 then return i end end
                if cur ~= nil and cur + 1 == #items then return 1 end
                return #items
            end)
            pickVia46(tag, "MAPBACK", "MultipleSelectBox_12", "MAP (back)", function() return MAPR.cur and MAPR.cur + 1 or nil end)
            -- real mouse and keyboard in the session name box: a click, three letters typed, the same three erased
            clickWidget37("the session name box", function() return csFind37("EditableText_0") end)
            step("p37 " .. tag .. ": name focus", function() return msAfter(0.6), 3 end)
            step("p37 " .. tag .. ": type", function() P37.name0 = str37(try(function() return csFind37("EditableText_0"):GetText() end)) or "" return request("type abc"), 30, "type abc" end)
            step("p37 " .. tag .. ": typed", function()
                local t = str37(try(function() return csFind37("EditableText_0"):GetText() end))
                check(t == P37.name0 .. "abc", "P37NAME typing in the session name box: '%s' (was '%s')", tostring(t), tostring(P37.name0))
                return msAfter(0.5), 3
            end)
            shot("cs-page-name")
            for i = 1, 3 do step("p37 " .. tag .. ": erase " .. i, function() return request("key BACK"), 30, "key BACK" end) end
            step("p37 " .. tag .. ": erased", function()
                local t = str37(try(function() return csFind37("EditableText_0"):GetText() end))
                check(t == P37.name0, "P37NAME the three letters erased with the keyboard ('%s', was '%s')", tostring(t), tostring(P37.name0))
            end)
            -- the pointer on CONFIRM and BACK: the game's hover handlers recolour their labels; core draws the focused state
            -- and keeps the label's foreground rule (the rule at rest is the same)
            for _, p in ipairs({ { "CONFIRM", "Create", "TextBlock" }, { "BACK", "Back", "TextBlock_1" } }) do
                step("p37 " .. tag .. ": hover " .. p[1], function()
                    local x, y = centerOf(csFind37(p[2]))
                    if not check(x ~= nil, "P37HOVER %s has a point", p[1]) then return end
                    return request(string.format("move %d %d", x, y)), 30, "move onto " .. p[1]
                end)
                step("p37 " .. tag .. ": hover " .. p[1] .. " settle", function() return msAfter(0.8), 3 end)
                step("p37 " .. tag .. ": hover " .. p[1] .. " check", function()
                    local rule, rest = labelRule37(p[3]), P37.rule0
                    local b = csFind37(p[2])
                    check(try(function() return b:IsHovered() end) == true and rule ~= nil and rule == rest, "P37HOVER the pointer is on %s and its label keeps the rest rule (label rule %s; at rest on BACK it was %s)", p[1], tostring(rule), tostring(rest))
                end)
                shot("cs-page-hover-" .. p[1]:lower())
            end
            step("p37 " .. tag .. ": hover off", function() return request(string.format("move %d %d", 40, 40)), 30, "move away" end)
            step("p37 " .. tag .. ": hover off settle", function() return msAfter(0.8), 3 end)
            step("p37 " .. tag .. ": hover off check", function()
                check(labelRule37("TextBlock_1") == P37.rule0, "P37HOVER BACK's label rule is the one at rest again (%s, was %s)", tostring(labelRule37("TextBlock_1")), tostring(P37.rule0))
            end)
            -- BACK with a real click closes the screen as stock does
            clickWidget37("BACK", function() return csFind37("Back") end)
            step("p37 " .. tag .. ": closed", function() return function() return liveOf("CreateServer_C") == nil end, 10, "CreateServer_C closed" end)
            step("p37 " .. tag .. ": closed check", function()
                check(liveOf("CreateServer_C") == nil, "P37BACK a real click on BACK closed the Start Game page")
                return msAfter(1), 3
            end)
        end
        -- OPTIONS: the title menu's OPTIONS (UI_Button_Master_2, a real click) opens SettingsMenu_draggable_C; each of its six
        -- tab buttons (UI_Button_Master .. _5 in its SettingsMenu) clicked for real; per tab the worn pieces left, the
        -- controls seen and a shot. P37OPT lines are the report; the polar-night check is on the worn pieces.
        local function settingsRoot37() local s = liveOf("SettingsMenu_draggable_C") return s and s, s and rootOf(s) end
        local function optionsFlow(tag, nTabs)
            mainPage37(tag .. " options")
            step("p37 " .. tag .. ": options theme", function() setTheme("polar-night") return msAfter(1.5), 4 end)
            step("p37 " .. tag .. ": OPTIONS", function() return clickButton(tag, "OPTIONS", "UI_Button_Master_2") end)
            step("p37 " .. tag .. ": options opened", function() return function() return liveOf("SettingsMenu_draggable_C") ~= nil end, 20, "SettingsMenu_draggable_C open" end)
            step("p37 " .. tag .. ": options settle", function() return msAfter(3), 6 end)
            -- the six UI_Button_Master_C of SettingsMenu are five tabs in a row and BACK: the tabs are the buttons on the top row,
            -- left to right (by their screen rectangles; the names say nothing about the order)
            local function innerRoot()
                local s = liveOf("SettingsMenu_draggable_C")
                local inner = s and try(function() return s.SettingsMenu end)
                return v(inner) and rootOf(inner) or nil
            end
            local function tabButton(i)
                local r = innerRoot()
                local nm = P37.tabs and P37.tabs[i + 1]
                return r and nm and find(r, nm)
            end
            step("p37 " .. tag .. ": tabs", function()
                local r, list, top = innerRoot(), {}, nil
                for _, n in ipairs({ "UI_Button_Master", "UI_Button_Master_1", "UI_Button_Master_2", "UI_Button_Master_3", "UI_Button_Master_4", "UI_Button_Master_5" }) do
                    local rc = r and find(r, n) and X.absR(find(r, n))
                    if rc and rc.r > rc.l then list[#list + 1] = { n = n, l = rc.l, t = rc.t } top = math.min(top or rc.t, rc.t) end
                end
                local tabs = {}
                for _, e in ipairs(list) do if e.t <= (top or 0) + 6 then tabs[#tabs + 1] = e end end
                table.sort(tabs, function(a, b) return a.l < b.l end)
                P37.tabs = {}
                for _, e in ipairs(tabs) do P37.tabs[#P37.tabs + 1] = e.n end
                say("P37OPT the tab buttons left to right: %s (of %d with a rectangle)", table.concat(P37.tabs, " "), #list)
                check(#P37.tabs == 5, "P37OPT OPTIONS has five tab buttons on its top row (%d)", #P37.tabs)
            end)
            local function report(label, wantNucleus)
                local s = liveOf("SettingsMenu_draggable_C")
                local n, tot, names, hist, boxes = worn37(s and rootOf(s), true)
                local parts = {}
                for _, k in ipairs({ "CheckBox", "Slider", "MultipleSelectBox_C", "ScrollBox", "UI_Button_Master_C", "TextBlock" }) do parts[#parts + 1] = k .. "=" .. tostring(hist[k] or 0) end
                say("P37OPT %s: worn %s of %s (%s); %s", label, tostring(n), tostring(tot), table.concat(names, ","), table.concat(parts, " "))
                -- the two microphone test buttons (NNMicrophoneTestWidget, a native widget that builds them in code: no archetype to
                -- restore from, so the general restyler leaves them; the survey names it) are the only worn pieces allowed
                local others = n
                for _, nm in ipairs(names) do if nm:find("MicrophoneTest", 1, true) then others = others - 1 end end
                if wantNucleus ~= nil then
                    check(s ~= nil and (wantNucleus and others == 0 or (not wantNucleus) and n > 0), "P37OPT %s: %s worn piece(s) on the visible tab (%s of %s; %s besides the microphone test buttons)", label,
                        wantNucleus and "no" or "the game's", tostring(n), tostring(tot), tostring(others))
                    -- design language ticket 46: every check box draws core's icons under polar-night, none under nightmare
                    local core46, other = 0, nil
                    for _, b in ipairs(boxes) do
                        local function res(state) return fname(try(function() return b.WidgetStyle[state].ResourceObject end)) end
                        local on, off = res("CheckedImage"), res("UncheckedImage")
                        local ok
                        if wantNucleus then ok = on == "T_CheckboxOn" and off == "T_CheckboxOff"
                        else ok = on ~= "T_CheckboxOn" and on ~= "?" and off ~= "T_CheckboxOff" and off ~= "?" end
                        if ok then core46 = core46 + 1 else other = other or (fname(b) .. " ticked " .. on .. ", unticked " .. off) end
                    end
                    check(#boxes > 0 and core46 == #boxes, "P37CHECK %s: %d of %d check boxes draw %s%s", label, core46, #boxes,
                        wantNucleus and "core's icons" or "the game's images", other and (" (first other: " .. other .. ")") or "")
                end
            end
            for i = 0, (nTabs or 5) - 1 do
                if i > 0 then clickWidget37("OPTIONS tab " .. i, function() return tabButton(i) end) end
                step("p37 " .. tag .. ": tab " .. i .. " settle", function() return msAfter(2), 5 end)
                step("p37 " .. tag .. ": tab " .. i .. " report", function() report(tag .. " tab " .. i .. " polar-night", true) end)
                shot("op-tab" .. i .. "-polar-night")
            end
            step("p37 " .. tag .. ": options live nightmare", function() setTheme("nightmare") return msAfter(2.5), 5 end)
            step("p37 " .. tag .. ": options live nightmare check", function() report(tag .. " live nightmare", false) end)
            shot("op-tab-nightmare")
            step("p37 " .. tag .. ": options live polar-night", function() setTheme("polar-night") return msAfter(2.5), 5 end)
            step("p37 " .. tag .. ": options live polar-night check", function() report(tag .. " live polar-night", nil) end)
            step("p37 " .. tag .. ": options closed", function()
                local s = liveOf("SettingsMenu_draggable_C")
                if s then pcall(function() s:ExitSelf() end) end
                return msAfter(1), 3
            end)
        end
        -- the match end screen (EndGameUI_C) made in the menu, polar-night and then the game's look: only the worn pieces and a shot
        local function endFlow(tag)
            step("p37 " .. tag .. ": end screen", function()
                local ok, err = pcall(function()
                    local helpers = StaticFindObject("/Script/AssetRegistry.Default__AssetRegistryHelpers")
                    local cls = helpers:GetAsset({ PackageName = FName("/Game/Graphics/EndGame/EndGameUI"), AssetName = FName("EndGameUI_C") })
                    assert(v(cls), "the class could not be loaded")
                    local lib = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
                    local w = lib:Create(liveOf("MainMenu_C"), cls, nil)
                    assert(v(w), "Create returned nothing")
                    w:AddToViewport(60)
                end)
                say("P37END the end screen %s", ok and "added to the viewport" or ("not made: " .. tostring(err):match("^[^\n]*")))
                S.endOk = ok
                return msAfter(3), 6
            end)
            step("p37 " .. tag .. ": end report", function()
                local w = liveOf("EndGameUI_C")
                local n, tot, names = worn37(w and rootOf(w), true)
                say("P37END polar-night: worn %s of %s (%s)", tostring(n), tostring(tot), table.concat(names, ","))
                check(S.endOk == true and w ~= nil and n == 0, "P37END the end screen in the Nucleus look (%s worn of %s)", tostring(n), tostring(tot))
            end)
            shot("end-polar-night")
            step("p37 " .. tag .. ": end nightmare", function() setTheme("nightmare") return msAfter(2.5), 5 end)
            step("p37 " .. tag .. ": end nightmare check", function()
                local w = liveOf("EndGameUI_C")
                local n, tot = worn37(w and rootOf(w), true)
                check(S.endOk == true and w ~= nil and n > 0, "P37END live nightmare: the game's worn pieces back (%s of %s)", tostring(n), tostring(tot))
            end)
            step("p37 " .. tag .. ": end removed", function()
                local w = liveOf("EndGameUI_C")
                if w then pcall(function() w:RemoveFromParent() end) end
                setTheme("polar-night")
                return msAfter(1), 3
            end)
        end
        X.waitWorld("menu1", "NewMainMenu", 120)
        reachMenu("menu1")
        step("menu1: theme polar-night", function()
            S.was = ModRef:GetSharedVariable(KEY)
            say("THWAS the Theme setting was %s", tostring(S.was))
            -- the test elements (none sets a theme but the pinned ones): created now, drawn at each host's next open. The
            -- menu and HUD pins are resolved once before the setting changes, so each host caches the old setting and only
            -- its own open (menu.lua's, hud.lua's refresh) can bring in Nucleus
            local T = core().ui.text
            S.menuPin = T.create{ id = "thmpin", text = CORE .. " pinned nightmare", style = { theme = "nightmare" }, place = { host = "menu", corner = "top-right" } }
            S.hudPin = T.create{ id = "thhpin", text = CORE .. " pinned nightmare", style = { theme = "nightmare" }, place = { host = "hud", corner = "top-right" } }
            say("THPINS before the setting: menu pin %s, HUD pin %s", themeOf(S.menuPin), themeOf(S.hudPin))
            setTheme("polar-night")
            S.jPin = T.create{ id = "thjpin", text = CORE .. " pinned", style = { theme = "nightmare" }, place = { host = "journal", corner = "top-right" } }
            -- story 10: an entry in the title menu's column, as Mod Manager adds MANAGE MODS
            -- story 30: a click opens a window, as Mod Manager's MANAGE MODS does (the LOBBYMM steps count the opens)
            local function onEntry()
                S.entryOpens = (S.entryOpens or 0) + 1
                local okW, w = pcall(core().ui.screen.open, { id = "thlobbymm", close = true })
                S.entryWin = okW and w or nil
                if not okW then say("LOBBYMM the test entry's window did not open: %s", tostring(w):match("^[^\n]*")) end
            end
            local okE, e = pcall(core().ui.menu.entry, { id = "thentry", label = { en = "SKEL THEME ENTRY" }, onClick = onEntry, style = "options" })
            S.entry = okE and e or nil
            say("THENTRY the menu entry %s", okE and "added" or ("failed: " .. tostring(e)))
            S.jPlain = T.create{ id = "thjplain", text = CORE .. " plain", place = { host = "journal", corner = "top-left" } }
        end)
        emotesFlow("menu1")
        startPageFlow("menu1") -- story 37
        optionsFlow("menu1", 5)
        endFlow("menu1")
        -- 1. the title menu, at its next open (a return to the title builds a new MainMenu_C)
        X.travel("menu2", X.MENU_MAP, "")
        X.waitWorld("menu2", "NewMainMenu", 150)
        reachMenu("menu2")
        step("menu2: menu", function() return function() return liveOf("MainMenu_C") ~= nil and core().ui.menu.isOpen() end, 60, "menu2 menu" end)
        step("menu2: settle", function() return msAfter(3), 6 end)
        step("menu2: MENUTHEME", function()
            local mm = liveOf("MainMenu_C")
            local r = mm and rootOf(mm)
            local ctx, back = r and find(r, "NN_MenuContext"), r and find(r, "NN_FieldNavigationBacking")
            local l = textLook(ctx)
            local res = back and try(function() return back.Brush.ResourceObject end)
            local eb = TH().themes["polar-night"].type.eyebrow
            check(isRole(l, eb, true) and back ~= nil and not v(res),
                "MENUTHEME the title menu in polar-night: NN_MenuContext %s (eyebrow %s %s), NN_FieldNavigationBacking %s",
                lookStr(l), eb.font, tostring(eb.size), back == nil and "missing" or (v(res) and "has a brush resource" or "no brush resource"))
            local th = themeOf(S.menuPin)
            check(th == "polar-night", "MENUPIN a menu element pinned nightmare resolves %s (the setting beats the pin)", th)
        end)
        shot("th-menu")
        audit("menu", "th-menu")
        TS.topInput() -- story 24
        -- story 10: the menu's own buttons and the entry on core's classes
        step("menu2: entry styled", function()
            return function()
                local b = menuButtons()
                return b ~= nil and b.entry ~= nil and styleShort(b.entry) == oursShort("Secondary", false)
            end, 20, "menu2 the entry on core's class"
        end)
        step("menu2: MENUBTN", function()
            local b = menuButtons()
            local bad = {}
            for _, n in ipairs(BTNS) do
                local got = b and styleShort(b[n])
                -- the button holding key focus (START GAME after the Enter that opened the menu) is on its focus variant
                local focused = b and v(b[n]) and try(function() return b[n]:HasFocusedDescendants() end) == true
                if got ~= oursShort(slotOf(n), focused) then bad[#bad + 1] = n .. "=" .. tostring(got) .. (focused and " (focused)" or "") end
            end
            local eg = b and styleShort(b.entry)
            if eg ~= oursShort("Secondary", false) then bad[#bad + 1] = "entry=" .. tostring(eg) end
            check(#bad == 0, "MENUBTN the eleven buttons and the entry (%s) on core's slot classes%s", tostring(b and b.entryName),
                #bad == 0 and "" or (": " .. table.concat(bad, ", ")))
            local BS = TH().themes["polar-night"].buttonStyle.standard
            for _, slot in ipairs({ "Primary", "Secondary", "Tab" }) do
                local short = oursShort(slot, false)
                local name = short:sub(1, -3)
                local cdo = StaticFindObject("/Game/Mods/" .. CORE .. "/UI/MenuButton/" .. name .. ".Default__" .. short)
                local tint = v(cdo) and try(function() local c = cdo.NormalBase.TintColor.SpecifiedColor return { r = c.R, g = c.G, b = c.B, a = c.A } end) or nil
                local out = v(cdo) and try(function() local c = cdo.NormalBase.OutlineSettings.Color.SpecifiedColor return { r = c.R, g = c.G, b = c.B, a = c.A } end) or nil
                check(sameCol(tint, BS.normal.face) and sameCol(out, BS.normal.outline), "MENUBTN %s's normal tint %s outline %s (tokens %s, %s)", short, colStr(tint),
                    colStr(out), colStr(BS.normal.face), colStr(BS.normal.outline))
            end
            -- every state brush of core's six button style classes (tint, outline colour, outline width) against the spec
            -- core fills them from (on _Focus normal is the hover look), and the Active / Disabled label colours
            local GL = require(LOW .. ".ui.game.look")
            local BRUSH = { normal = "NormalBase", hover = "NormalHovered", pressed = "NormalPressed", selected = "SelectedBase",
                selectedHover = "SelectedHovered", selectedPressed = "SelectedPressed", disabled = "Disabled" }
            local function rgbaT(t) return t and { r = t[1], g = t[2], b = t[3], a = t[4] } or nil end
            -- (story 48: the collector may have unloaded a style class by now, so the class is loaded through the asset registry
            -- first, as core does; the path lookup is the fallback)
            local function cdoOf(name)
                local cls = GL._classOf("/Game/Mods/" .. CORE .. "/UI/MenuButton/" .. name, name .. "_C")
                local o = cls and try(function() return cls:GetCDO() end)
                if v(o) then return o end
                return StaticFindObject("/Game/Mods/" .. CORE .. "/UI/MenuButton/" .. name .. ".Default__" .. name .. "_C")
            end
            for _, slot in ipairs({ "Primary", "Secondary", "Tab" }) do
                for _, focus in ipairs({ false, true }) do
                    local short = oursShort(slot, focus)
                    local cdo = cdoOf(short:sub(1, -3))
                    local want = GL._menuSpec(BS, focus)
                    local bad = {}
                    for state, prop in pairs(BRUSH) do
                        local w = want[state]
                        local got = v(cdo) and try(function()
                            local br = cdo[prop]
                            local t, o = br.TintColor.SpecifiedColor, br.OutlineSettings.Color.SpecifiedColor
                            return { tint = { r = t.R, g = t.G, b = t.B, a = t.A }, out = { r = o.R, g = o.G, b = o.B, a = o.A }, width = tonumber(br.OutlineSettings.Width) }
                        end) or nil
                        if not (got and sameCol(got.tint, rgbaT(w.face)) and sameCol(got.out, rgbaT(w.outline)) and near(got.width, w.width)) then
                            bad[#bad + 1] = string.format("%s tint %s outline %s width %s (want %s, %s, %s)", state, colStr(got and got.tint), colStr(got and got.out),
                                tostring(got and got.width), colStr(rgbaT(w.face)), colStr(rgbaT(w.outline)), tostring(w.width))
                        end
                    end
                    -- story 48: nothing keeps a focus variant loaded between uses; the collector may unload it and a reload has
                    -- CoreGen's bare defaults (every tint 1, every outline clear, width 0), which core fills again before it sets the
                    -- class on a button (look.lua, menuFocusTick). Such a read says nothing about the fill, so it is reported only.
                    local bare = false
                    if focus and #bad > 0 and v(cdo) then
                        bare = try(function()
                            local br = cdo.NormalBase
                            local t, o = br.TintColor.SpecifiedColor, br.OutlineSettings.Color.SpecifiedColor
                            return t.R == 1 and t.G == 1 and t.B == 1 and t.A == 1 and o.A == 0 and tonumber(br.OutlineSettings.Width) == 0
                        end) == true
                    end
                    check(#bad == 0 or bare, "MENUBTNSTATES %s: all seven state brushes (tint, outline colour, width) as filled%s", short,
                        #bad == 0 and "" or (bare and " (this focus variant was collected and loaded again with bare defaults; core fills it before use)" or (": " .. table.concat(bad, "; "))))
                end
                local cA = cdoOf("BP_" .. CORE .. "MenuText_" .. slot .. "_Active")
                local cD = cdoOf("BP_" .. CORE .. "MenuText_" .. slot .. "_Disabled")
                local function colorOf(cdo) return v(cdo) and try(function() local c = cdo.Color return { r = c.R, g = c.G, b = c.B, a = c.A } end) or nil end
                local a, d = colorOf(cA), colorOf(cD)
                check(sameCol(a, BS.hover.label) and sameCol(d, BS.disabled.label), "MENUBTNTEXT %s: Active %s (hover label %s), Disabled %s (disabled label %s)", slot,
                    colStr(a), colStr(BS.hover.label), colStr(d), colStr(BS.disabled.label))
            end
            for _, n in ipairs({ "UI_Button_Master_2", "UI_Button_Master_3", "entry" }) do
                local c = b and labelCol(b[n])
                check(sameCol(c, BS.normal.label), "MENUBTN %s's label %s (the standard normal label %s)", n, colStr(c), colStr(BS.normal.label))
            end
            S.sizes = {}
            local parts = {}
            for _, n in ipairs(BTNS) do
                S.sizes[n] = b and sizeOf(b[n]) or nil
                parts[#parts + 1] = n .. "=" .. szStr(S.sizes[n])
            end
            S.sizes.entry = b and sizeOf(b.entry) or nil
            say("MENUBTNSIZE styled %s entry=%s", table.concat(parts, " "), szStr(S.sizes.entry))
        end)
        step("menu2: MENUBTNFOCUS options", function()
            local b = menuButtons()
            local okF = b ~= nil and v(b.UI_Button_Master_2) and pcall(function() b.UI_Button_Master_2:SetKeyboardFocus() end)
            say("MENUBTNFOCUS SetKeyboardFocus on OPTIONS %s", okF and "done" or "failed")
            local deadline = os.clock() + 3
            return function()
                local bb = menuButtons()
                return (bb ~= nil and styleShort(bb.UI_Button_Master_2) == oursShort("Secondary", true)) or os.clock() > deadline
            end, 6, "menu2 OPTIONS focus look"
        end)
        step("menu2: MENUBTNFOCUS check", function()
            local b = menuButtons()
            local got = b and styleShort(b.UI_Button_Master_2)
            local has = b and try(function() return b.UI_Button_Master_2:HasFocusedDescendants() end)
            check(got == oursShort("Secondary", true), "MENUBTNFOCUS OPTIONS with key focus (HasFocusedDescendants %s) on %s (want %s)", tostring(has), tostring(got),
                oursShort("Secondary", true))
        end)
        shot("th-menu-buttons")
        step("menu2: MENUBTNFOCUS off", function()
            local b = menuButtons()
            pcall(function() b.UI_Button_Master_3:SetKeyboardFocus() end)
            local deadline = os.clock() + 3
            return function()
                local bb = menuButtons()
                return (bb ~= nil and styleShort(bb.UI_Button_Master_2) == oursShort("Secondary", false)) or os.clock() > deadline
            end, 6, "menu2 OPTIONS focus look off"
        end)
        step("menu2: MENUBTNFOCUS back", function()
            local b = menuButtons()
            local got, quit = b and styleShort(b.UI_Button_Master_2), b and styleShort(b.UI_Button_Master_3)
            check(got == oursShort("Secondary", false), "MENUBTNFOCUS focus moved to QUIT: OPTIONS back on %s (want %s), QUIT on %s", tostring(got),
                oursShort("Secondary", false), tostring(quit))
            local mm = liveOf("MainMenu_C")
            if mm then pcall(function() mm:SetKeyboardFocus() end) end
        end)
        -- UI design system story 21 (DW-222): the native lobby buttons at menu2, under polar-night and back. The game's own
        -- party (NNPartySubsystem) is real here: a friends-only lobby from the VM's account, closed again before the
        -- match. LOBBY* lines are the checks; the shots th-lobby-* are the screenshots.
        local function partySub()
            local o = try(function() return FindFirstOf("NNPartySubsystem") end)
            return v(o) and o or nil
        end
        local function partyState()
            local sub = partySub()
            if not sub then return nil end
            return { has = try(function() return sub:HasParty() end), host = try(function() return sub:IsPartyHost() end),
                busy = try(function() return sub:IsPartyBusy() end), can = try(function() return sub:CanCreateMenuParty() end) }
        end
        -- the buttons of the box that holds the host: { host = widget, vis = ESlateVisibility, stand = { { w, name, label, vis, style }... } }
        local function lobbyView()
            local mm = liveOf("MainMenu_C")
            local r = mm and rootOf(mm)
            local host = r and find(r, "NN_PartyActions")
            if not v(host) then return nil end
            local box = try(function() return host:GetParent() end)
            local out = { host = host, vis = try(function() return tonumber(host:GetVisibility()) end), stand = {} }
            local listed = {}
            for _, n in ipairs(BTNS) do listed[n] = true end
            for _, c in ipairs(columnButtons(box)) do
                if not listed[fname(c)] then
                    out.stand[#out.stand + 1] = { w = c, name = fname(c), label = try(function() return c.ButtonText:GetText():ToString() end),
                        vis = try(function() return tonumber(c:GetVisibility()) end), style = styleShort(c) }
                end
            end
            return out
        end
        local function lobbyStr(lv)
            if not lv then return "no host" end
            local t = {}
            for _, b in ipairs(lv.stand) do t[#t + 1] = string.format("%s=%s/vis%s/%s", b.name, tostring(b.label), tostring(b.vis), tostring(b.style)) end
            return string.format("host vis %s; stand-ins: %s", tostring(lv.vis), #t > 0 and table.concat(t, ", ") or "none")
        end
        local function visibleLabels(lv)
            local out = {}
            for _, b in ipairs(lv and lv.stand or {}) do if b.vis == 0 then out[#out + 1] = b.label end end
            table.sort(out)
            return table.concat(out, "|")
        end
        local function lobbyClick(label)
            local lv = lobbyView()
            for _, b in ipairs(lv and lv.stand or {}) do
                if b.label == label and b.vis == 0 then
                    local okA = pcall(function() b.w:HandleButtonClicked() end)
                    say("LOBBYCLICK %s: HandleButtonClicked %s", label, okA and "called" or "failed")
                    if not okA then
                        local okB = pcall(function() b.w:BP_OnClicked() end)
                        say("LOBBYCLICK %s: BP_OnClicked %s", label, okB and "called" or "failed")
                    end
                    return true
                end
            end
            say("LOBBYCLICK %s: no such visible stand-in (%s)", label, lobbyStr(lv))
            return false
        end
        local function lobbyWait(pred, sec, what)
            local deadline = os.clock() + sec
            return function() return pred() or os.clock() > deadline end, sec * 2, what
        end
        step("lobby: stand-ins", function()
            return lobbyWait(function() local lv = lobbyView() return lv ~= nil and lv.vis == 1 and #lv.stand >= 3 end, 20, "lobby stand-ins built")
        end)
        step("lobby: LOBBYNONE", function()
            local lv, st = lobbyView(), partyState()
            say("LOBBYNONE %s; party %s", lobbyStr(lv), st and string.format("has=%s host=%s busy=%s can=%s", tostring(st.has), tostring(st.host), tostring(st.busy), tostring(st.can)) or "no subsystem")
            check(lv ~= nil and lv.vis == 1, "LOBBYHOST the native host is collapsed under polar-night (visibility %s)", lv and tostring(lv.vis) or "no host")
            check(lv ~= nil and #lv.stand == 3, "LOBBYSTAND three stand-ins in the box (%s)", lobbyStr(lv))
            check(visibleLabels(lv) == "CREATE LOBBY", "LOBBYNONE no party: only CREATE LOBBY shows (%s)", visibleLabels(lv))
            local look = lv and lv.stand[1]
            check(look ~= nil and (look.style == oursShort("Secondary", false) or look.style == oursShort("Primary", false)),
                "LOBBYSTYLE the stand-in is on %s's menu style (%s)", CORE, tostring(look and look.style))
        end)
        shot("th-lobby-none-polar-night")
        step("lobby: create click", function()
            check(lobbyClick("CREATE LOBBY"), "LOBBYCLICK CREATE LOBBY was clickable")
            return lobbyWait(function() local st = partyState() return st ~= nil and st.has == true end, 40, "lobby: party exists")
        end)
        step("lobby: LOBBYPARTY", function()
            local st = partyState()
            check(st ~= nil and st.has == true and st.host == true, "LOBBYCREATE the click made a party (has %s host %s)", st and tostring(st.has) or "?", st and tostring(st.host) or "?")
            return lobbyWait(function() return visibleLabels(lobbyView()) == "CLOSE LOBBY|INVITE FRIENDS" end, 8, "lobby: INVITE and CLOSE shown")
        end)
        step("lobby: LOBBYPARTY check", function()
            local lv = lobbyView()
            check(visibleLabels(lv) == "CLOSE LOBBY|INVITE FRIENDS", "LOBBYPARTY a party: INVITE FRIENDS and CLOSE LOBBY show (%s)", visibleLabels(lv))
            say("LOBBYPARTY %s", lobbyStr(lv))
        end)
        shot("th-lobby-party-polar-night")
        -- the live switch with the party up: nightmare gives the game's own buttons back, polar-night the stand-ins again
        step("lobby: to nightmare", function()
            setTheme("nightmare")
            return lobbyWait(function() local lv = lobbyView() return lv ~= nil and lv.vis ~= 1 and #lv.stand == 0 end, 6, "lobby: nightmare gives the host back")
        end)
        step("lobby: LOBBYRESTORE", function()
            local lv = lobbyView()
            check(lv ~= nil and lv.vis ~= 1 and #lv.stand == 0, "LOBBYRESTORE nightmare: the game's host visible again, no stand-ins (%s)", lobbyStr(lv))
        end)
        shot("th-lobby-party-nightmare")
        step("lobby: back to polar-night", function()
            setTheme("polar-night")
            return lobbyWait(function() local lv = lobbyView() return lv ~= nil and lv.vis == 1 and visibleLabels(lv) == "CLOSE LOBBY|INVITE FRIENDS" end, 6, "lobby: polar-night again")
        end)
        step("lobby: LOBBYLIVE", function()
            local lv = lobbyView()
            check(lv ~= nil and lv.vis == 1 and visibleLabels(lv) == "CLOSE LOBBY|INVITE FRIENDS", "LOBBYLIVE polar-night again, party still up: the stand-ins show the party state (%s)", lobbyStr(lv))
        end)
        step("lobby: invite click", function()
            check(lobbyClick("INVITE FRIENDS"), "LOBBYINVITE INVITE FRIENDS was clickable (the Steam overlay may open; the run does not wait for it)")
            return msAfter(2), 4
        end)
        step("lobby: close click", function()
            check(lobbyClick("CLOSE LOBBY"), "LOBBYCLOSE CLOSE LOBBY was clickable")
            return lobbyWait(function() local st = partyState() return st ~= nil and st.has == false end, 30, "lobby: party closed")
        end)
        step("lobby: LOBBYCLOSED", function()
            local st = partyState()
            check(st ~= nil and st.has == false, "LOBBYCLOSED the click closed the party (has %s)", st and tostring(st.has) or "?")
            return lobbyWait(function() return visibleLabels(lobbyView()) == "CREATE LOBBY" end, 8, "lobby: CREATE shown again")
        end)
        step("lobby: LOBBYCLOSED check", function()
            local lv = lobbyView()
            check(visibleLabels(lv) == "CREATE LOBBY", "LOBBYCLOSED no party again: only CREATE LOBBY shows (%s)", visibleLabels(lv))
        end)
        shot("th-lobby-closed-polar-night")
        -- UI design system story 30: the user's crash path (2026-11-29: a live theme change, CREATE LOBBY, INVITE FRIENDS,
        -- CLOSE LOBBY, then MANAGE MODS crashed the game), with real mouse clicks (the runner's "click x y" at each
        -- button's centre) in both themes: nightmare (the game's own native buttons, at points inside NN_PartyActions)
        -- and polar-night (core's stand-ins). Steam's invite dialog is shot and closed with Escape. Then the SkelTest entry
        -- (it opens a window, as Mod Manager's onClick does) and, when Mod Manager is installed (the VM run stages it),
        -- its real MANAGE MODS. LOBBYMM lines are the checks; th-lobbymm-* the shots. Ends in polar-night with no party.
        local function entryNamed(label)
            local mm = liveOf("MainMenu_C")
            local r = mm and rootOf(mm)
            if not r then return nil end
            for _, c in ipairs(columnButtons(find(r, "VerticalBox_104"))) do
                if try(function() return c.ButtonText:GetText():ToString() end) == label then return c end
            end
            return nil
        end
        local SCREEN_S = "WBP_" .. CORE .. "Screen_C"
        local function screensOpen()
            local n = 0
            for _, w in ipairs(FindAllOf(SCREEN_S) or {}) do
                if v(w) and try(function() return w:IsInViewport() end) then n = n + 1 end
            end
            return n
        end
        -- the desktop point of the lobby button label under theme th: a stand-in's centre (polar-night), or inside the game's
        -- native host (nightmare: one button fills it; two are stacked, or side by side when the host is wide and low)
        local function lobbyPoint(th, label)
            local lv = lobbyView()
            if not lv then return nil end
            if th == "polar-night" then
                for _, b in ipairs(lv.stand) do
                    if b.label == label and b.vis == 0 then return centerOf(b.w) end
                end
                return nil
            end
            local x, y, r = centerOf(lv.host)
            if not x or label == "CREATE LOBBY" then
                if r then S.lobbyOneH = r.b - r.t end
                return x, y, r
            end
            local w, h = r.r - r.l, r.b - r.t
            local first = label == "INVITE FRIENDS"
            if h >= 1.5 * (S.lobbyOneH or h / 2) then
                return x, math.floor(r.t + h * (first and 0.25 or 0.75) + 0.5), r
            end
            return math.floor(r.l + w * (first and 0.25 or 0.75) + 0.5), y, r
        end
        local function lobbyRealClick(th, label)
            step("lobbymm " .. th .. ": click " .. label, function()
                local x, y, r = lobbyPoint(th, label)
                if not check(x ~= nil, "LOBBYMM %s %s has a point to click (%s)", th, label, lobbyStr(lobbyView())) then return end
                say("LOBBYMMCLICK %s %s at (%d,%d) in %s", th, label, x, y, rs(r))
                return request(string.format("click %d %d", x, y)), 40, "click " .. label
            end)
        end
        local function partyIs(want) return function() local st = partyState() return st ~= nil and st.has == want end end
        -- a click that should change the party: wait, then the check; on a miss the subsystem is called from Lua so the
        -- rest of the path still runs (the miss stays a FAIL)
        local function partyAfter(th, label, want, call)
            step("lobbymm " .. th .. ": " .. label .. " wait", function() return lobbyWait(partyIs(want), 20, "lobbymm " .. label) end)
            step("lobbymm " .. th .. ": " .. label .. " check", function()
                local st = partyState()
                local ok = st ~= nil and st.has == want
                check(ok, "LOBBYMM %s a real click on %s: party has=%s (want %s)", th, label, st and tostring(st.has) or "?", tostring(want))
                if ok then return end
                local sub = partySub()
                local okC = sub ~= nil and pcall(function() return sub[call](sub) end)
                say("LOBBYMM %s fallback: %s called from Lua (%s)", th, call, okC and "called" or "failed")
                return lobbyWait(partyIs(want), 20, "lobbymm " .. label .. " fallback")
            end)
            step("lobbymm " .. th .. ": " .. label .. " settle", function() return msAfter(2), 4 end)
        end
        local function lobbyMM(th)
            local other = th == "polar-night" and "nightmare" or "polar-night"
            step("lobbymm " .. th .. ": theme", function()
                say("LOBBYMM %s the live change %s -> %s", th, other, th)
                setTheme(th)
                if th == "polar-night" then
                    return lobbyWait(function() local lv = lobbyView() return lv ~= nil and lv.vis == 1 and visibleLabels(lv) == "CREATE LOBBY" end, 10, "lobbymm stand-ins")
                end
                return lobbyWait(function() local lv = lobbyView() return lv ~= nil and lv.vis ~= 1 and #lv.stand == 0 end, 10, "lobbymm game host")
            end)
            step("lobbymm " .. th .. ": settle", function() return msAfter(2), 4 end)
            -- story 30: a Mod Manager window left open covers the lobby buttons; fail with that cause, not a party result
            step("lobbymm " .. th .. ": no window", function()
                check(screensOpen() == 0, "LOBBYMM %s no Mod Manager window is open before the lobby-button click (%d open; one left open covers the buttons)", th, screensOpen())
            end)
            lobbyRealClick(th, "CREATE LOBBY")
            partyAfter(th, "CREATE LOBBY", true, "CreateMenuParty")
            shot("th-lobbymm-party-" .. th)
            lobbyRealClick(th, "INVITE FRIENDS")
            step("lobbymm " .. th .. ": invite dialog", function() return msAfter(4), 8 end)
            shot("th-lobbymm-invite-" .. th)
            step("lobbymm " .. th .. ": invite escape", function() say("LOBBYMM %s Escape for Steam's invite dialog", th) return request("key ESCAPE"), 30, "escape" end)
            step("lobbymm " .. th .. ": invite closed", function() return msAfter(2), 4 end)
            shot("th-lobbymm-invite-closed-" .. th)
            lobbyRealClick(th, "CLOSE LOBBY")
            partyAfter(th, "CLOSE LOBBY", false, "LeaveParty")
            -- the SkelTest entry: its onClick opens a window (menu1's thentry)
            step("lobbymm " .. th .. ": entry click", function()
                local x, y, r = centerOf(entryNamed("SKEL THEME ENTRY"))
                if not check(x ~= nil, "LOBBYMM %s the test entry has a point to click", th) then return end
                S.mmBefore = S.entryOpens or 0
                say("LOBBYMMCLICK %s entry at (%d,%d) in %s", th, x, y, rs(r))
                return request(string.format("click %d %d", x, y)), 40, "click the test entry"
            end)
            step("lobbymm " .. th .. ": entry open", function()
                return lobbyWait(function() return (S.entryOpens or 0) > (S.mmBefore or 0) and screensOpen() > 0 end, 10, "lobbymm entry window")
            end)
            step("lobbymm " .. th .. ": LOBBYMM entry", function()
                check((S.entryOpens or 0) > (S.mmBefore or 0) and screensOpen() > 0, "LOBBYMM %s the game runs and the test entry opened its window (%d open)", th, screensOpen())
                if S.entryWin then pcall(core().ui.screen.close, S.entryWin) end
                S.entryWin = nil
                return lobbyWait(function() return screensOpen() == 0 end, 6, "lobbymm entry window closed")
            end)
            step("lobbymm " .. th .. ": entry settle", function() return msAfter(1.5), 4 end)
            -- Mod Manager's real MANAGE MODS (installed by the VM run)
            step("lobbymm " .. th .. ": mm click", function()
                -- story 30 loop 1: the test entry's window must be gone first, so the Mod Manager checks below can't
                -- pass on a window left over from it
                if not check(screensOpen() == 0, "LOBBYMM %s the test entry's window closed before MANAGE MODS (%d open)", th, screensOpen()) then
                    S.noMM = true
                    return
                end
                local x, y, r = centerOf(entryNamed("MANAGE MODS"))
                if not x then
                    S.noMM = true
                    say("LOBBYMM %s MANAGE MODS skipped: no Mod Manager entry in the menu", th)
                    return
                end
                S.noMM = false
                say("LOBBYMMCLICK %s MANAGE MODS at (%d,%d) in %s", th, x, y, rs(r))
                return request(string.format("click %d %d", x, y)), 40, "click MANAGE MODS"
            end)
            step("lobbymm " .. th .. ": mm open", function()
                if S.noMM then return end
                return lobbyWait(function() return screensOpen() > 0 end, 15, "lobbymm Mod Manager window")
            end)
            -- story 30: Mod Manager's nucleus-build alert opens a second window on a version mismatch (story 12); the keys
            -- land on it, so dismiss it with Escape (its BACK) before the checks, and say so
            step("lobbymm " .. th .. ": mm alert settle", function() if S.noMM then return end return msAfter(2), 4 end)
            step("lobbymm " .. th .. ": mm alert", function()
                if S.noMM or screensOpen() < 2 then return end
                say("LOBBYMM %s version alert: %d windows open at MANAGE MODS, dismissing the top one with Escape", th, screensOpen())
                return request("key ESCAPE"), 30, "escape the alert"
            end)
            step("lobbymm " .. th .. ": mm alert closed", function()
                if S.noMM then return end
                return lobbyWait(function() return screensOpen() <= 1 end, 6, "lobbymm alert closed")
            end)
            step("lobbymm " .. th .. ": LOBBYMM mm", function()
                if S.noMM then return end
                check(screensOpen() > 0, "LOBBYMM %s the game runs and Mod Manager's window opened (%d open)", th, screensOpen())
            end)
            shot("th-lobbymm-mm-" .. th)
            step("lobbymm " .. th .. ": mm escape", function()
                if S.noMM or screensOpen() == 0 then return end
                return request("key ESCAPE"), 30, "escape Mod Manager"
            end)
            step("lobbymm " .. th .. ": mm closed", function()
                if S.noMM then return end
                return lobbyWait(function() return screensOpen() == 0 end, 10, "lobbymm Mod Manager window closed")
            end)
            step("lobbymm " .. th .. ": LOBBYMM closed", function()
                if S.noMM then return end
                check(screensOpen() == 0, "LOBBYMM %s Mod Manager's window closed with Escape (%d open)", th, screensOpen())
            end)
            step("lobbymm " .. th .. ": done settle", function() return msAfter(1.5), 4 end)
        end
        lobbyMM("nightmare")
        lobbyMM("polar-night")
        -- UI design system story 22: two more surveyed windows, pages of the title menu's WidgetSwitcher_1 (the emotes page
        -- UI_Emote_Menu_C and the outfits page ClothingMenuNew_C), shown in polar-night and in nightmare; THPAGE lines, th-page-*
        -- shots. Story 35: the emotes page is opened by the player's path (emotesFlow: the EMOTES button, a real click),
        -- once more here on the menu this scenario returned to; the outfits page is switched with the switcher (no click),
        -- page 0 comes back afterwards.
        emotesFlow("menu3")
        local PAGES = { { id = "outfits", cls = "ClothingMenuNew_C" } }
        for _, pg in ipairs(PAGES) do
            for _, th in ipairs({ "polar-night", "nightmare" }) do
                step("page " .. pg.id .. " " .. th .. ": open", function()
                    setTheme(th)
                    local i, sw = pageIndexOf(pg.cls)
                    local ok = i ~= nil and pcall(function() sw:SetActiveWidgetIndex(i) end)
                    local now = sw and try(function() return sw:GetActiveWidgetIndex() end)
                    check(ok and now == i, "THPAGE %s: %s page at switcher index %s, active %s (%s)", th, pg.id, tostring(i), tostring(now), pg.cls)
                    return msAfter(2.5), 5
                end)
                shot("th-page-" .. pg.id .. "-" .. th)
            end
            step("page " .. pg.id .. ": back", function()
                local _, sw = pageIndexOf(pg.cls)
                if sw then pcall(function() sw:SetActiveWidgetIndex(0) end) end
                setTheme("polar-night")
                return msAfter(1), 3
            end)
        end
        -- 2. Tower Island: the HUD (made per map) in polar-night
        X.travel("match1", X.MATCH_MAP, "listen")
        X.waitWorld("match1", "SmallMap", 150)
        X.touchdown("match1")
        step("match1: hud", function() return function() return core().ui.hud.isVisible() end, 120, "match1 HUD visible" end)
        step("match1: hud settle", function() return msAfter(4), 8 end)
        step("match1: HUDTHEME", function()
            local hud = liveOf("InventoryUI_C")
            local r = hud and rootOf(hud)
            local tb = r and find(r, "TextBlock_3")
            local l = textLook(tb)
            local val = TH().themes["polar-night"].type.value
            check(isRole(l, val, false), "HUDTHEME the HUD in polar-night: TextBlock_3 %s (value %s %s)", lookStr(l), val.font, tostring(val.size))
            local th = themeOf(S.hudPin)
            check(th == "polar-night", "HUDPIN a HUD element pinned nightmare resolves %s at the new map's HUD (the setting beats the pin)", th)
        end)
        -- story 22: the first shot of a new match caught the game's "preparing shaders" overlay; wait it out before the shot
        step("match1: shaders settle", function() return msAfter(12), 16 end)
        shot("th-hud")
        audit("hud", "th-hud")
        X.lobbyOver("match1")
        X.readMapKey()
        -- 3. the Journal
        mapKey("journal1", true)
        step("journal1: JTHEME", function()
            local l = textLook(journalMap())
            local tab = TH().themes["polar-night"].type.tab
            local p, q = themeOf(S.jPin), themeOf(S.jPlain)
            check(isRole(l, tab, true) and p == "polar-night" and q == "polar-night",
                "JTHEME the Journal in polar-night: MapWidget/TextBlock_2 %s (tab %s %s); elements pinned %s, plain %s", lookStr(l), tab.font, tostring(tab.size), p, q)
        end)
        shot("th-journal")
        audit("journal", "th-journal")
        mapKey("journal1-close", false)
        -- 4. the pause menu: only with core story 62
        step("themes: pause menu", function()
            if C().GAME_SCREENS.pauseMenu == nil then
                say("PTHEME skipped: the pause menu waits for core story 62 (no pauseMenu game screen in this core)")
                say("PBTN skipped: the pause menu's buttons wait for core story 62 (no pauseMenu game screen in this core)")
            else
                check(false, "PTHEME core story 62 is in (a pauseMenu game screen) but this scenario does not open the pause menu yet: extend thscreens.lua")
            end
        end)
        -- 5. Auto, the Journal again
        step("auto: theme auto", function() setTheme("auto") end)
        mapKey("journal2", true)
        step("journal2: JAUTO", function()
            local l = textLook(journalMap())
            local p, q = themeOf(S.jPin), themeOf(S.jPlain)
            check(l ~= nil and l.face == "AlumniSans-SemiBold_Font" and l.size == 19 and p == "nightmare" and q == "nightmare",
                "JAUTO the Journal on Auto: MapWidget/TextBlock_2 %s (the game's SemiBold 19); elements pinned %s, plain %s", lookStr(l), p, q)
        end)
        shot("th-journal-auto")
        mapKey("journal2-close", false)
        -- story 10: Auto at the next title menu: the game's own classes, colours and sizes
        X.travel("menu3", X.MENU_MAP, "")
        X.waitWorld("menu3", "NewMainMenu", 150)
        reachMenu("menu3")
        step("menu3: entry", function()
            return function() local b = menuButtons() return b ~= nil and b.entry ~= nil end, 30, "menu3 the entry inserted"
        end)
        step("menu3: settle", function() return msAfter(3), 6 end)
        step("menu3: MENUBTNRESTORE", function()
            local b = menuButtons()
            local bad, moved, names = {}, {}, {}
            for _, n in ipairs(BTNS) do names[#names + 1] = n end
            names[#names + 1] = "entry"
            for _, n in ipairs(names) do
                local w = b and b[n]
                local got = styleShort(w)
                if got ~= gameShort(n == "entry" and "Secondary" or slotOf(n)) then bad[#bad + 1] = n .. "=" .. tostring(got) end
                local z, was = sizeOf(w), S.sizes and S.sizes[n]
                if not (z and was and math.abs(z.x - was.x) < 0.6 and math.abs(z.y - was.y) < 0.6) then
                    moved[#moved + 1] = n .. " " .. szStr(z) .. " vs " .. szStr(was)
                end
            end
            check(#bad == 0, "MENUBTNRESTORE every button and the entry on the game's class%s", #bad == 0 and "" or (": " .. table.concat(bad, ", ")))
            check(#moved == 0, "MENUBTNRESTORE each desired size equals the styled one (nothing moved)%s", #moved == 0 and "" or (": " .. table.concat(moved, "; ")))
            local tcdo = StaticFindObject("/Game/Graphics/MainMenu/Styles/Remaster/BP_NNRemasterSecondaryTextNormal.Default__BP_NNRemasterSecondaryTextNormal_C")
            local want = v(tcdo) and try(function() local c = tcdo.Color return { r = c.R, g = c.G, b = c.B, a = c.A } end) or nil
            local c = b and labelCol(b.UI_Button_Master_2)
            check(sameCol(c, want), "MENUBTNRESTORE OPTIONS's label %s (the game's Normal text colour %s)", colStr(c), colStr(want))
        end)
        step("themes: end", function()
            setTheme(S.was == nil and "auto" or S.was)
            local T = core().ui.text
            for _, h in ipairs({ S.menuPin, S.hudPin, S.jPin, S.jPlain }) do pcall(T.remove, h) end
            if S.entry then pcall(core().ui.menu.removeEntry, S.entry) end
        end)
    end
    return TS
end
