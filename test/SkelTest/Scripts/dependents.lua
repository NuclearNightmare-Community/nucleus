-- <Core>SkelTest's part for core story 83's VM-only scenario `dependents` (run.ps1 -Target vm), loaded by main.lua with
-- dofile. The five dependents (as checked out in mods/) that use core.ui (Mod Manager, Waypoints, Custom Game Settings, HUD Clock,
-- Dev Tools) are installed by their own deploy.ps1 -Staged; this driver opens the UI of each and looks for drawn core
-- widgets tagged with that mod's name. check.ps1 adds that each mod connected and no log line has an extra-argument
-- error.
--   DEPSHOWN <mod> ...   title menu: MANAGE MODS (Mod Manager's window). Create World: CONFIGURE (Custom Game Settings'
--                        rows), an enemy card (its popup). Tower Island hosted: HUD Clock's element, the Journal
--                        (Waypoints' panel), F6 (Dev Tools' window).
--   DEPLOAD ...          the second test dependent's world watcher made its state's first core.ui call during that map
--                        load (SkelPeer logs PEERLOAD): its element is drawn in the match.
-- Never keeps a UObject across steps: widgets are found again each time.
return function(X)
    local DP = {}
    local step, check, say, CORE = X.step, X.check, X.say, X.CORE
    local LOW = CORE:lower()
    local PEER = CORE .. "SkelPeer"
    local request = X.request

    local function try(fn) local ok, r = pcall(fn) if ok then return r end return nil end
    local function v(o) return o ~= nil and try(function() return o:IsValid() end) == true end
    local function prop(o, k) local r = o and try(function() return o[k] end) return v(r) and r or nil end
    local function clsOf(o) return try(function() return o:GetClass():GetFName():ToString() end) end
    local function msAfter(sec) local t = os.clock() + sec return function() return os.clock() >= t end end
    local function liveOf(short)
        for _, w in ipairs(FindAllOf(short) or {}) do
            if v(w) and try(function() return w:IsInViewport() end) then return w end
        end
        return nil
    end

    -- A core widget's tag "<core>:<mod>:<id>": CoreTag, or ToolTipText on a text.
    local function tagOf(w)
        local t = try(function() return w.CoreTag:ToString() end)
        if not t and clsOf(w) == "WBP_" .. CORE .. "Text_C" then t = try(function() return w.ToolTipText:ToString() end) end
        return t
    end
    local function drawn(w)
        local node = w
        for _ = 1, 32 do
            if not v(node) then break end
            local vis = tonumber(try(function() return node:GetVisibility() end))
            if vis == 1 or vis == 2 then return false end
            node = try(function() return node:GetParent() end)
        end
        local r = X.absR(w)
        return r ~= nil and r.r - r.l > 1 and r.b - r.t > 1
    end
    -- Drawn core widgets of one mod: { { id, cls } }, sorted by id.
    local function shownOf(mod)
        local out, head = {}, LOW .. ":" .. mod .. ":"
        for _, w in ipairs(FindAllOf("UserWidget") or {}) do
            if v(w) then
                local t = tagOf(w)
                if type(t) == "string" and t:sub(1, #head) == head and drawn(w) then
                    out[#out + 1] = { id = t:sub(#head + 1), cls = clsOf(w) or "?" }
                end
            end
        end
        table.sort(out, function(a, b) return a.id < b.id end)
        return out
    end

    -- Waits for a drawn widget of mod matching want(entry), then one DEPSHOWN check.
    local function shown(mod, what, want, timeout)
        local found
        step("dep: " .. what, function()
            local deadline, at = os.clock() + (timeout or 30), 0
            found = nil
            return function()
                if os.clock() < at then return false end
                at = os.clock() + 0.5
                local all = shownOf(mod)
                for _, e in ipairs(all) do
                    if not want or want(e) then found = { e = e, n = #all } return true end
                end
                return os.clock() > deadline
            end, (timeout or 30) + 5, what
        end)
        step("dep: " .. what .. " check", function()
            check(found ~= nil, "DEPSHOWN %s %s (%s)", mod, what,
                found and string.format("%d widgets, e.g. %s %s", found.n, found.e.cls, found.e.id) or "nothing drawn")
        end)
    end
    local function settle(sec) step("dep: settle", function() return msAfter(sec), sec + 3 end) end
    local function shot(label) step("dep: shot " .. label, function() return request("shot " .. label), 30, "screenshot " .. label end) end
    local function key(k) step("dep: key " .. k, function() return request("key " .. k), 30, "key " .. k end) end
    local function click(label, finder)
        step("dep: click " .. label, function()
            local w = finder()
            local r = w and X.absR(w)
            if not check(r ~= nil and r.r > r.l, "DEPPOINT %s has a screen rectangle", label) then return end
            return request(string.format("click %d %d", math.floor((r.l + r.r) / 2 + 0.5), math.floor((r.t + r.b) / 2 + 0.5))), 40, "click " .. label
        end)
    end

    -- The title menu's button labelled label (Mod Manager's entry is a game button in VerticalBox_104 or a box inside it).
    local function menuButton(label)
        for _, b in ipairs(FindAllOf("UI_Button_Master_C") or {}) do
            if v(b) and try(function() return b.ButtonText:GetText():ToString() end) == label and drawn(b) then return b end
        end
        return nil
    end
    local function createScreen() return liveOf("CreateServer_C") end
    local ENEMY_CLICK = "BndEvt__EnemySlot_Button_Button_48_K2Node_ComponentBoundEvent_0_OnButtonClickedEvent__DelegateSignature"

    function DP.build()
        X.waitWorld("menu", "NewMainMenu", 120)
        step("dep: startup screen", function()
            local deadline = os.clock() + 60
            return function() return liveOf("UI_Startup_C") ~= nil or liveOf("MainMenu_C") ~= nil or os.clock() > deadline end, 65, "startup screen"
        end)
        settle(2)
        step("dep: menu", function()
            if liveOf("MainMenu_C") then return end
            local done = request("key ENTER")
            local deadline, tries = os.clock() + 15, 1
            return function()
                if liveOf("MainMenu_C") then return true end
                if os.clock() > deadline and done() and tries < 4 then
                    tries, deadline = tries + 1, os.clock() + 15
                    done = request("key ENTER")
                end
                return false
            end, 70, "menu after Enter"
        end)
        settle(5) -- the mods connect and add their menu entries

        click("MANAGE MODS", function() return menuButton("MANAGE MODS") end)
        shown("ModManager", "Manage Mods window", function(e) return e.id == "#screen:main" end, 30)
        shot("dep-manage-mods")
        key("ESCAPE")
        settle(3)

        click("START GAME", function() return prop(liveOf("MainMenu_C"), "UI_Button_Master") end)
        step("dep: create screen", function() return function() return createScreen() ~= nil end, 30, "Create World" end)
        settle(3)
        click("CONFIGURE", function() return prop(createScreen(), "Button_216") end)
        settle(3)
        shown("CustomGameSettings", "World Settings rows", function(e) return e.cls:find("Row") ~= nil end, 30)
        shot("dep-world-settings")
        step("dep: enemy card", function()
            local cs = createScreen()
            local arr = cs and try(function() return cs.EnemySlotButtons end)
            local n = arr and try(function() return arr:GetArrayNum() end) or 0
            local card
            for i = 1, math.min(n, 32) do
                local c = try(function() return arr[i] end)
                if v(c) and try(function() return c.EnemyType end) == 2 then card = c end -- Meek
            end
            if not check(card ~= nil, "DEPPOINT the Meek card is on the screen") then return end
            local ok, err = pcall(function() card[ENEMY_CLICK](card) end)
            check(ok, "DEPPOINT the Meek card's click ran (%s)", ok and "ok" or tostring(err):match("^[^\n]*"))
            return msAfter(2), 5, "popup"
        end)
        shown("CustomGameSettings", "enemy popup", function(e) return e.id:sub(1, 13) == "#screen:enemy" end, 30)
        shot("dep-enemy-popup")

        X.travel("match", X.MATCH_MAP, "listen")
        X.waitWorld("match", "SmallMap", 180)
        settle(10)
        X.touchdown("match")
        settle(12)
        shown("HudClock", "clock on the HUD", nil, 60)
        shown(PEER, "element made by the map-load watcher", function(e) return e.id == "peer.load" end, 30)
        step("dep: load check", function()
            local ok = false
            for _, e in ipairs(shownOf(PEER)) do if e.id == "peer.load" then ok = true end end
            check(ok, "DEPLOAD the first core.ui call of a state, made during the map load, is drawn in the match")
        end)
        shot("dep-hud")

        X.readMapKey()
        step("dep: open the Journal", function()
            return request("key " .. X.mapKey()), 30, "map key served"
        end)
        step("dep: Journal open", function()
            return function() return liveOf("Journal_C") ~= nil end, 20, "Journal in the viewport"
        end)
        settle(3)
        shown("Waypoints", "panel in the Journal", nil, 30)
        shot("dep-journal")
        step("dep: close the Journal", function() return request("key " .. X.mapKey()), 30, "map key served" end)
        settle(3)

        key("F6")
        shown("DevTools", "window", function(e) return e.id:sub(1, 8) == "#screen:" end, 30)
        shot("dep-devtools")
        key("F6")
        settle(2)
    end

    return DP
end
