-- <Core>SkelTest's part for UI design system story 7 (the Theme setting on the title menu, the HUD and the Journal),
-- loaded by main.lua with dofile (main.lua is at Lua's 200-locals limit). themes.lua stays story 1's bad-input set; this
-- file is the themes scenario, one launch (VM, Tower Island):
--   1. the player's Theme setting on Nucleus (core's shared variable, read at each screen's open), then a return to the
--      title: MENUTHEME (NN_MenuContext's font, size and colour are nucleus's eyebrow role; NN_FieldNavigationBacking
--      has no brush resource) and a test element pinned nightmare that resolves nucleus; shot th-menu, audit th-menu
--   2. Tower Island (the HUD is made per map): HUDTHEME on TextBlock_3 (nucleus's value role) and HUDPIN (a HUD element
--      pinned nightmare, first resolved before the setting changed, resolves nucleus); shot th-hud, audit th-hud
--   3. the Journal by the real map key: JTHEME on MapWidget/TextBlock_2 (nucleus's tab role) and the Journal elements
--      (one pinned nightmare) nucleus; shot th-journal, audit th-journal
--   4. the pause menu only with core story 62 (a pauseMenu game screen): skipped otherwise, with a PTHEME skip line
--   5. the setting on Auto, the Journal opened again: JAUTO (TextBlock_2 back to the game's SemiBold 19, the elements
--      nightmare); shot th-journal-auto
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
    local function lookStr(l)
        if not l then return "none" end
        local c = l.col
        return string.format("%s %s (%s)", tostring(l.face), tostring(l.size), c and string.format("%.3f,%.3f,%.3f,%.3f", c.r, c.g, c.b, c.a) or "?")
    end
    local function near(a, b) return a ~= nil and b ~= nil and math.abs(a - b) < 0.002 end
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

    function TS.build()
        X.waitWorld("menu1", "NewMainMenu", 120)
        reachMenu("menu1")
        step("menu1: theme nucleus", function()
            S.was = ModRef:GetSharedVariable(KEY)
            say("THWAS the Theme setting was %s", tostring(S.was))
            -- the test elements (none sets a theme but the pinned ones): created now, drawn at each host's next open. The
            -- menu and HUD pins are resolved once before the setting changes, so each host caches the old setting and only
            -- its own open (menu.lua's, hud.lua's refresh) can bring in Nucleus
            local T = core().ui.text
            S.menuPin = T.create{ id = "thmpin", text = CORE .. " pinned nightmare", style = { theme = "nightmare" }, place = { host = "menu", corner = "top-right" } }
            S.hudPin = T.create{ id = "thhpin", text = CORE .. " pinned nightmare", style = { theme = "nightmare" }, place = { host = "hud", corner = "top-right" } }
            say("THPINS before the setting: menu pin %s, HUD pin %s", themeOf(S.menuPin), themeOf(S.hudPin))
            setTheme("nucleus")
            S.jPin = T.create{ id = "thjpin", text = CORE .. " pinned", style = { theme = "nightmare" }, place = { host = "journal", corner = "top-right" } }
            S.jPlain = T.create{ id = "thjplain", text = CORE .. " plain", place = { host = "journal", corner = "top-left" } }
        end)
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
            local eb = TH().themes.nucleus.type.eyebrow
            check(isRole(l, eb, true) and back ~= nil and not v(res),
                "MENUTHEME the title menu in nucleus: NN_MenuContext %s (eyebrow %s %s), NN_FieldNavigationBacking %s",
                lookStr(l), eb.font, tostring(eb.size), back == nil and "missing" or (v(res) and "has a brush resource" or "no brush resource"))
            local th = themeOf(S.menuPin)
            check(th == "nucleus", "MENUPIN a menu element pinned nightmare resolves %s (the setting beats the pin)", th)
        end)
        shot("th-menu")
        audit("menu", "th-menu")
        -- 2. Tower Island: the HUD (made per map) in nucleus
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
            local val = TH().themes.nucleus.type.value
            check(isRole(l, val, false), "HUDTHEME the HUD in nucleus: TextBlock_3 %s (value %s %s)", lookStr(l), val.font, tostring(val.size))
            local th = themeOf(S.hudPin)
            check(th == "nucleus", "HUDPIN a HUD element pinned nightmare resolves %s at the new map's HUD (the setting beats the pin)", th)
        end)
        shot("th-hud")
        audit("hud", "th-hud")
        X.lobbyOver("match1")
        X.readMapKey()
        -- 3. the Journal
        mapKey("journal1", true)
        step("journal1: JTHEME", function()
            local l = textLook(journalMap())
            local tab = TH().themes.nucleus.type.tab
            local p, q = themeOf(S.jPin), themeOf(S.jPlain)
            check(isRole(l, tab, true) and p == "nucleus" and q == "nucleus",
                "JTHEME the Journal in nucleus: MapWidget/TextBlock_2 %s (tab %s %s); elements pinned %s, plain %s", lookStr(l), tab.font, tostring(tab.size), p, q)
        end)
        shot("th-journal")
        audit("journal", "th-journal")
        mapKey("journal1-close", false)
        -- 4. the pause menu: only with core story 62
        step("themes: pause menu", function()
            if C().GAME_SCREENS.pauseMenu == nil then
                say("PTHEME skipped: the pause menu waits for core story 62 (no pauseMenu game screen in this core)")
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
        step("themes: end", function()
            setTheme(S.was == nil and "auto" or S.was)
            local T = core().ui.text
            for _, h in ipairs({ S.menuPin, S.hudPin, S.jPin, S.jPlain }) do pcall(T.remove, h) end
        end)
    end
    return TS
end
