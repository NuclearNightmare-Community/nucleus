-- <Core>SkelTest's part for release 15 polish story 17 (a drop-down's list is drawn by the click that opens it, after a
-- garbage collection too), loaded by main.lua with dofile (main.lua is at Lua's 200-locals limit). Returns:
--   badInput(phase)   the keep-* cases (bad-input, menu1 and match1): <Core>_Keep's argument checks, the refusals (a
--                     world, an object of a world, a default object, a package, not a game instance) and the success
--   offThread(P)      <Core>_Keep off the game thread
--   build()           the dropdown-gc scenario (VM only), one launch at the title screen under the Polar Night theme. Each
--                     open is judged right after the click call returns, so in the click hook's frame:
--     DDGC kept       the screen, list and option classes and every drawn asset are kept
--     DDGC open       23 opens of an 8-option drop-down in a Polar Night window: the first, 20 each after CollectGarbage
--                     (one of them by a real click) and 2 after 75 s idle: list and 8/8 options, focus on the current one
--     DDGC second     a second click 40 ms after the first finds a drawn list
--     DDGC time       the click took at most 16 ms
--     DDGC modmanager, DDGC createworld   a Mod Manager filter list and a Create World picker's list, opened after a
--                     collection, hold as many options as a plain open, at once
--     DDGC modmanager outside, DDGC createworld outside, DDGC modmanager-nightmare outside   (core story 75) one real
--                     click outside the open list closes it
--                     Shots: ddgc-mm-closed, ddgc-cw-closed, ddgc-mm-nightmare and ddgc-mm-nightmare-closed too.
--                     Shots: ddgc-normal and ddgc-gc (the same list, plain and after a collection), ddgc-mm, ddgc-cw.
--                     check.ps1 also refuses any "ui screen##dd attach left" line.
return function(X, GS)
    local G = {}
    local case, E, step, check, say, CORE = X.case, X.E, X.step, X.check, X.say, X.CORE
    local function core() return X.core() end
    local LOW = CORE:lower()
    local nK, nR, nF = CORE .. "_Keep", CORE .. "_Ref", CORE .. "_RefFree"
    local function try(fn) local ok, r = pcall(fn) if ok then return r end return nil end
    local function v(o) return o ~= nil and try(function() return o:IsValid() end) == true end
    local function K(...) return _G[nK](...) end
    local function f(...) local a = table.pack(...) return function() return K(table.unpack(a, 1, a.n)) end end

    -- ---------------------------------------------------------------- bad input
    local function refOf(o) return v(o) and try(function() return _G[nR](o:GetAddress()) end) or nil end

    function G.badInput(phase)
        step(phase .. ": keep cases", function()
            local P = phase .. ".keep-"
            local gi = FindFirstOf("GameInstance")
            local helpers = StaticFindObject("/Script/AssetRegistry.Default__AssetRegistryHelpers")
            local function load(pkg, name) return try(function() return helpers:GetAsset({ PackageName = FName(pkg), AssetName = FName(name) }) end) end
            local asset = load("/Game/Mods/" .. CORE .. "/WBP_" .. CORE .. "List", "WBP_" .. CORE .. "List_C")
            local font = load("/Engine/EngineFonts/Roboto", "Roboto")
            local world = v(gi) and try(function() return FindFirstOf("World") end) or nil
            local level = try(function() return world.PersistentLevel end)
            local pkg = StaticFindObject("/Engine/EngineFonts/Roboto")
            local cdo = StaticFindObject("/Script/Engine.Default__GameplayStatics")
            local script = StaticFindObject("/Script/Engine.GameInstance") -- a class of /Script/: not an asset
            local h = { gi = refOf(gi), asset = refOf(asset), font = refOf(font), world = refOf(world), level = refOf(level),
                pkg = refOf(pkg), cdo = refOf(cdo), script = refOf(script) }
            for _, k in ipairs({ "gi", "asset", "font", "world", "level", "pkg", "cdo", "script" }) do
                if not check(h[k] ~= nil, "CASE %sfixture-%s has a handle", P, k) then return end
            end
            local freed = refOf(font)
            _G[nF](freed)
            local forged = (1 << 53) - 1
            local held = E.ret("true", function(r) return r.n == 1 and r[1] == true end)
            local ARGS = nK .. ": expected 2 arguments (object, gameInstance), got "
            case(P .. "none", nK .. "()", f(), E.err(ARGS .. "0"))
            case(P .. "one", nK .. "(<asset>)", f(h.asset), E.err(ARGS .. "1"))
            case(P .. "three", nK .. "(<asset>, <gi>, 1)", f(h.asset, h.gi, 1), E.err(ARGS .. "3"))
            case(P .. "object-nil", nK .. "(nil, <gi>)", f(nil, h.gi), E.err(nK .. ": argument 1 (object) must be an integer handle, got nil"))
            case(P .. "object-str", nK .. "(\"x\", <gi>)", f("x", h.gi), E.err(nK .. ": argument 1 (object) must be an integer handle, got a string"))
            case(P .. "object-float", nK .. "(1.5, <gi>)", f(1.5, h.gi), E.err(nK .. ": argument 1 (object) must be an integer handle, got a float"))
            case(P .. "object-uobject", nK .. "(<UObject>, <gi>)", f(font, h.gi), E.err(nK .. ": argument 1 (object) must be an integer handle, got"))
            case(P .. "gi-nil", nK .. "(<asset>, nil)", f(h.asset, nil), E.err(nK .. ": argument 2 (gameInstance) must be an integer handle, got nil"))
            case(P .. "gi-table", nK .. "(<asset>, {})", f(h.asset, {}), E.err(nK .. ": argument 2 (gameInstance) must be an integer handle, got a table"))
            case(P .. "object-0", nK .. "(0, <gi>)", f(0, h.gi), E.err(nK .. ": object handle 0 is out of range"))
            case(P .. "object-neg", nK .. "(-1, <gi>)", f(-1, h.gi), E.err(nK .. ": object handle -1 is out of range"))
            case(P .. "gi-huge", nK .. "(<asset>, maxinteger)", f(h.asset, math.maxinteger), E.err(nK .. ": gameInstance handle " .. math.maxinteger .. " is out of range"))
            case(P .. "object-unknown", nK .. "(<never issued>, <gi>)", f(forged, h.gi), E.err("is not a live object (unknown or freed)"))
            case(P .. "object-freed", nK .. "(<freed>, <gi>)", f(freed, h.gi), E.err("is not a live object (unknown or freed)"))
            case(P .. "gi-freed", nK .. "(<asset>, <freed>)", f(h.asset, freed), E.err("is not a live object (unknown or freed)"))
            case(P .. "context-asset", nK .. "(<asset>, <font>)", f(h.asset, h.font), E.err("is not a game instance"))
            case(P .. "context-world", nK .. "(<asset>, <world>)", f(h.asset, h.world), E.err("is not a game instance"))
            case(P .. "world", nK .. "(<world>, <gi>)", f(h.world, h.gi), E.err("is not an asset"))
            case(P .. "level", nK .. "(<the world's level>, <gi>)", f(h.level, h.gi), E.err("is not an asset (its outer is not a package)"))
            case(P .. "package", nK .. "(<a package>, <gi>)", f(h.pkg, h.gi), E.err("is not an asset (its outer is not a package)"))
            case(P .. "cdo", nK .. "(<a default object>, <gi>)", f(h.cdo, h.gi), E.err("is not an asset (it is a default object"))
            case(P .. "script", nK .. "(<a /Script/ class>, <gi>)", f(h.script, h.gi), E.err("is not an asset (it is a default object, an archetype or transient)")) -- a native class is transient
            case(P .. "gi-object", nK .. "(<gi>, <gi>) [transient, not an asset]", f(h.gi, h.gi), E.err("is not an asset"))
            local function entries(o)
                local n = 0
                gi.ReferencedObjects:ForEach(function(_, e)
                    local x = e:get()
                    if v(x) and x:GetAddress() == o:GetAddress() then n = n + 1 end
                end)
                return n
            end
            local once = E.ret("true and one entry in the game instance", function(r) return r[1] == true and r[2] == 1 end)
            local function keptOnce(x, o) return function() return K(x, h.gi), entries(o) end end
            case(P .. "class", nK .. "(<core's list class>, <gi>)", keptOnce(h.asset, asset), once)
            case(P .. "again", nK .. "(<the same>, <gi>)", keptOnce(h.asset, asset), once)
            case(P .. "font", nK .. "(<engine font>, <gi>)", keptOnce(h.font, font), once)
            for _, x in pairs(h) do _G[nF](x) end
        end)
    end

    function G.offThread(P)
        case(P .. "off-keep", nK .. "(1, 1) [off thread]", f(1, 1), E.err(nK .. " refused: called off the game thread"))
    end

    -- ---------------------------------------------------------------- the scenario
    function G.build()
        local U8 = GS.util
        local function msAfter(sec) local t = os.clock() + sec return function() return os.clock() >= t end end
        local function C() return require(LOW .. ".ui.common") end
        local function SCR() return require(LOW .. ".ui.screen") end
        local function TX() return require(LOW .. ".ui.text") end
        local function DD() return require(LOW .. ".ui.dropdown") end
        local function ms() return C().micros() / 1000 end
        local request = X.request
        local KSL = "/Script/Engine.Default__KismetSystemLibrary"
        local function alive(o)
            return v(o) and try(function() return StaticFindObject("/Script/Engine.KismetSystemLibrary:IsValid")(StaticFindObject(KSL), o) end) == true
        end
        local function settle(label, sec) step("ddgc: settle " .. label, function() return msAfter(sec), sec + 5 end) end
        local function shot(label) step("ddgc: shot " .. label, function() return request("shot " .. label), 30, "screenshot " .. label end) end
        local function centreOf(w)
            local r = w and X.absR(w)
            if r and r.r > r.l and r.b > r.t then return math.floor((r.l + r.r) / 2 + 0.5), math.floor((r.t + r.b) / 2 + 0.5) end
        end
        local function gc(label)
            step("ddgc: collect " .. label, function()
                StaticFindObject(KSL):CollectGarbage()
                return msAfter(1.3), 6
            end)
        end

        local W, h
        local N, SEL = 8, 3
        local T = { passed = 0, total = 0, max = 0 }
        local function widgetOf(id) local e = C().els[id] return e and try(function() return TX()._liveWidget(e) end) or nil end
        local function drawn()
            local n = 0
            for i = 1, N do if widgetOf("#dd:o" .. i) then n = n + 1 end end
            return widgetOf("#dd:list") and 1 or 0, n
        end
        local oldOption -- a weak handle on an option widget of the last closed list: gone after a collection
        local function judge(label, list, opts, dt)
            T.total = T.total + 1
            local focus = SCR().stats().focus
            local good = core().ui.dropdown.isOpen(h) and list == 1 and opts == N and focus == "#dd:o" .. SEL
            if good then T.passed = T.passed + 1 end
            check(good, "DDGC open %d %s: list=%d options=%d/%d focus=%s%s", T.total, label, list, opts, N, tostring(focus), dt and string.format(" %.1f ms", dt) or "")
        end
        local function close(label)
            step("ddgc: close " .. label, function()
                local o = widgetOf("#dd:o1")
                if oldOption then C().free(oldOption) end
                oldOption = o and C().ref(o) or nil
                core().ui.dropdown.close(h)
                return msAfter(0.8), 5
            end)
        end
        local function collected(label)
            check(oldOption ~= nil and C().deref(oldOption) == nil, "DDGC collected %s: the last list's option widget is gone", label)
        end
        local function open(label, afterGc)
            step("ddgc: open " .. label, function()
                if afterGc == true then collected(label)
                elseif afterGc == "idle" then -- the engine's own collection: it may or may not have run; said, not judged
                    say("DDGC idle %s: the last list's option widget is %s", label, (oldOption and C().deref(oldOption) == nil) and "gone" or "still there")
                end
                local w = widgetOf("ddgc.d")
                if not check(w ~= nil, "DDGC open %s: the drop-down has a widget", label) then return end
                -- The test's own Lua state holds megabytes of harness garbage; a collector cycle that ended inside a click
                -- was read as the click's time (29.9 ms while the heap fell by 6 MB). Collected first, so the time is the click's.
                collectgarbage("collect")
                local kb = collectgarbage("count")
                local t0 = ms()
                w:Nucleus_OnDropdownClicked()
                local dt = ms() - t0
                -- a long click: whether this Lua state's own collector freed memory inside it
                say("DDGC heap %s: %.0f KB -> %.0f KB, %.1f ms", label, kb, collectgarbage("count"), dt)
                local l, n = drawn()
                if dt > T.max then T.max = dt end
                judge(label, l, n, dt)
                return msAfter(0.6), 5
            end)
        end
        local function realClick(label)
            step("ddgc: real click " .. label, function()
                collected(label)
                local x, y = centreOf(widgetOf("ddgc.d"))
                if not check(x ~= nil, "DDGC realclick the drop-down has a point to click") then return end
                local inHook
                local fn = C().DROPDOWN_CLICK_FN
                local pre, post = RegisterHook(fn, function()
                    if not inHook then inHook = { drawn() }; inHook[3] = SCR().stats().focus end
                end)
                local n0 = DD()._S.opens
                local done = request(string.format("click %d %d", x, y))
                local deadline = os.clock() + 25
                return function()
                    if DD()._S.opens > n0 then
                        UnregisterHook(fn, pre, post)
                        local l, n, fo = table.unpack(inHook or { 0, 0 }, 1, 3)
                        check(l == 1 and n == N and fo == "#dd:o" .. SEL, "DDGC realclick the list is drawn in the click hook: list=%d options=%d/%d focus=%s",
                            l, n, N, tostring(fo))
                        judge(label .. " (real click)", l, n)
                        return true
                    end
                    if os.clock() > deadline and done() then
                        UnregisterHook(fn, pre, post)
                        check(false, "DDGC realclick the click did not open the list")
                        return true
                    end
                    return false
                end, 40, "real click"
            end)
        end

        X.waitWorld("menu1", "NewMainMenu", 120)
        local function menu() return U8.liveOf(U8.MENU_SHORT) end
        step("ddgc: startup screen", function()
            local deadline = os.clock() + 60
            return function() return U8.liveOf("UI_Startup_C") ~= nil or menu() ~= nil or os.clock() > deadline end, 65, "startup screen"
        end)
        settle("startup", 2)
        step("ddgc: startup", function()
            if core().ui.menu.isOpen() then return end
            local done = request("key ENTER")
            local deadline, tries = os.clock() + 15, 1
            return function()
                if core().ui.menu.isOpen() then return true end
                if os.clock() > deadline and done() and tries < 4 then
                    tries, deadline = tries + 1, os.clock() + 15
                    done = request("key ENTER")
                end
                return false
            end, 70, "menu after Enter"
        end)
        settle("menu", 3)
        step("ddgc: polar night", function()
            local ok, err = pcall(core().settings.setFor, CORE, "theme", "polar-night")
            check(ok, "DDGC theme set to polar-night %s", ok and "" or tostring(err))
            return msAfter(2), 6
        end)

        step("ddgc: window", function()
            local UI = core().ui
            W = UI.screen.open{ id = "DDGC", close = true, theme = "polar-night", title = "DROP-DOWN AFTER A COLLECTION" }
            local options = {}
            for i = 1, N do options[i] = "OPTION " .. i end
            h = UI.dropdown.create{ id = "ddgc.d", options = options, selected = SEL, onChange = function() end, place = { screen = W, corner = "top-left" } }
            return msAfter(3), 8
        end)
        step("ddgc: kept", function()
            local keep = DD()._keep
            local missing = {}
            if keep then
                for _, k in ipairs({ "screen", "list", "ddoption" }) do if not keep.held["class:" .. k] then missing[#missing + 1] = k end end
                for _, k in ipairs(DD()._drawnAssets()) do if not keep.held[k] then missing[#missing + 1] = k end end
            end
            check(keep ~= nil and keep.done and #missing == 0, "DDGC kept the classes and drawn assets (%s)",
                keep and (#missing == 0 and "all" or "missing " .. table.concat(missing, " ")) or "no keeping in this build")
        end)

        open("first", false)
        settle("first shot", 1)
        shot("ddgc-normal")
        close("first")
        for i = 1, 20 do
            gc("g" .. i)
            if i == 20 then realClick("after collection " .. i) else open("after collection " .. i, true) end
            if i == 1 then
                settle("gc shot", 1)
                shot("ddgc-gc")
            end
            settle("open " .. i, 0.6)
            close("g" .. i)
        end

        gc("second")
        step("ddgc: second click", function()
            collected("second")
            local w = widgetOf("ddgc.d")
            local t0, done = ms(), false
            w:Nucleus_OnDropdownClicked()
            local function second()
                local dt = ms() - t0
                if dt < 40 then ExecuteInGameThreadWithDelay(5, second) return end
                local l, n = drawn()
                local before = core().ui.dropdown.isOpen(h)
                local rec = C().windows["#dd"]
                local lw = rec and SCR()._widgetOf(rec)
                local ok = lw ~= nil and pcall(function() lw:Nucleus_OnBackdrop() end)
                check(before and l == 1 and n == N and ok, "DDGC second click at +%.0f ms lands on a drawn list: open=%s list=%d options=%d/%d", dt, tostring(before), l, n, N)
                done = true
            end
            ExecuteInGameThreadWithDelay(40, second)
            return function() return done end, 8, "second click"
        end)
        settle("second", 1)
        close("second")

        for i = 1, 2 do
            step("ddgc: idle " .. i, function() return msAfter(75), 90 end)
            open("after 75 s idle " .. i, "idle")
            settle("idle open " .. i, 0.6)
            close("idle " .. i)
        end

        step("ddgc: summary", function()
            check(T.total == 23 and T.passed == 23, "DDGC summary %d/%d opens drawn in the click", T.passed, T.total)
            check(T.total > 0 and T.max <= 16, "DDGC time the longest click took %.1f ms (at most 16)", T.max)
            core().ui.screen.close(W)
            return msAfter(1.5), 5
        end)

        -- ------------------------------------------------ lists of other states: Mod Manager's and Create World's
        local DDW, OPTW = "WBP_" .. CORE .. "Dropdown_C", "WBP_" .. CORE .. "Option_C"
        local function options()
            local n = 0
            for _, w in ipairs(FindAllOf(OPTW) or {}) do
                if alive(w) and alive(try(function() return w:GetParent() end)) then n = n + 1 end
            end
            return n
        end
        local function shown()
            local n, focused = 0, 0
            for _, w in ipairs(FindAllOf(OPTW) or {}) do
                if alive(w) and alive(try(function() return w:GetParent() end)) and try(function() return w:IsVisible() end) then
                    n = n + 1
                    if try(function() return w:HasKeyboardFocus() end) == true or try(function() return w:HasFocusedDescendants() end) == true then
                        focused = focused + 1
                    end
                end
            end
            return n, focused
        end
        local function control()
            local best, by, bx
            for _, w in ipairs(FindAllOf(DDW) or {}) do
                local x, y = nil, nil
                if alive(w) and try(function() return w:IsVisible() end) then x, y = centreOf(w) end
                if x and (not best or y < by or (y == by and x < bx)) then best, by, bx = w, y, x end
            end
            return best
        end
        -- core story 75: one real click at the screen's lower right, away from the options, closes the open list
        local function outside(name, shotName)
            step("ddgc: " .. name .. " click outside", function()
                local n = shown()
                local all = X.absR(menu())
                if not check(n > 0 and all ~= nil and all.r > all.l, "DDGC %s outside: a list is open to click outside of (%d options)", name, n) then return end
                local x, y = math.floor(all.r - 40), math.floor(all.b - 40)
                for _, w in ipairs(FindAllOf(OPTW) or {}) do
                    local r = alive(w) and X.absR(w)
                    if r and x >= r.l - 40 and x <= r.r + 40 and y >= r.t - 40 and y <= r.b + 40 then
                        check(false, "DDGC %s outside: the point to click is on the list", name)
                        return
                    end
                end
                return request(string.format("click %d %d", x, y)), 40, "click outside"
            end)
            settle(name .. " outside", 1)
            step("ddgc: " .. name .. " closed outside", function()
                local n = shown()
                check(n == 0, "DDGC %s outside: one click outside closed the list (%d options still shown)", name, n)
            end)
            shot(shotName .. "-closed")
        end
        local function otherList(name, shotName)
            local plain, plainShown, plainFocused
            gc(name .. " first") -- so the plain count holds no widget of an earlier, closed list
            step("ddgc: " .. name .. " plain open", function()
                local w = control()
                if not check(w ~= nil, "DDGC %s has a drop-down on screen", name) then return end
                w:Nucleus_OnDropdownClicked()
                return msAfter(1.5), 6
            end)
            step("ddgc: " .. name .. " plain count", function()
                plain = options()
                plainShown, plainFocused = shown()
                return request("key ESCAPE"), 30, "close the list"
            end)
            settle(name .. " closed", 1)
            gc(name)
            step("ddgc: " .. name .. " open after collection", function()
                local before = options()
                local w = control()
                if not check(w ~= nil, "DDGC %s still has its drop-down", name) then return end
                local t0 = ms()
                w:Nucleus_OnDropdownClicked()
                local dt = ms() - t0
                local n = options()
                check(plain ~= nil and plain > 0 and before == 0 and n == plain,
                    "DDGC %s after a collection: %d options in the click (plain open %s, %d before the click) %.1f ms", name, n, tostring(plain), before, dt)
                return msAfter(1), 5
            end)
            step("ddgc: " .. name .. " shown and focus", function()
                local n, focused = shown()
                check(n > 0 and n == plainShown and focused == 1 and plainFocused == 1,
                    "DDGC %s after a collection: %d options shown, %d focused (plain open %s, %s)", name, n, focused, tostring(plainShown), tostring(plainFocused))
            end)
            shot(shotName)
            outside(name, shotName)
            settle(name .. " done", 1)
        end
        local function clickOn(label, finder)
            step("ddgc: click " .. label, function()
                local x, y = centreOf(finder())
                if not check(x ~= nil, "DDGC %s has a point to click", label) then return end
                return request(string.format("click %d %d", x, y)), 40, "click " .. label
            end)
        end
        local function entry(label)
            local mm = menu()
            local col = mm and try(function() return mm.VerticalBox_104 end)
            local found
            local function walk(w, depth)
                for i = 0, math.min(tonumber(try(function() return w:GetChildrenCount() end)) or 0, 64) - 1 do
                    local c = try(function() return w:GetChildAt(i) end)
                    if v(c) then
                        if try(function() return c.ButtonText:GetText():ToString() end) == label then found = c
                        elseif depth < 2 then walk(c, depth + 1) end
                    end
                end
            end
            if v(col) then walk(col, 0) end
            return found
        end
        clickOn("MANAGE MODS", function() return entry("MANAGE MODS") end)
        settle("mod manager", 4)
        otherList("modmanager", "ddgc-mm")
        step("ddgc: mod manager closed", function() return request("key ESCAPE"), 30, "close Mod Manager" end)
        settle("menu again", 2)
        -- core story 75: the Mod Manager list in the Nightmare theme too
        step("ddgc: nightmare", function()
            local ok, err = pcall(core().settings.setFor, CORE, "theme", "nightmare")
            check(ok, "DDGC theme set to nightmare %s", ok and "" or tostring(err))
            return msAfter(2), 6
        end)
        clickOn("MANAGE MODS", function() return entry("MANAGE MODS") end)
        settle("mod manager nightmare", 4)
        step("ddgc: modmanager-nightmare open", function()
            local w = control()
            if not check(w ~= nil, "DDGC modmanager-nightmare has a drop-down on screen") then return end
            w:Nucleus_OnDropdownClicked()
            return msAfter(1.5), 6
        end)
        shot("ddgc-mm-nightmare")
        outside("modmanager-nightmare", "ddgc-mm-nightmare")
        step("ddgc: nightmare mod manager closed", function() return request("key ESCAPE"), 30, "close Mod Manager" end)
        settle("menu after nightmare", 2)
        step("ddgc: polar night again", function()
            local ok, err = pcall(core().settings.setFor, CORE, "theme", "polar-night")
            check(ok, "DDGC theme back to polar-night %s", ok and "" or tostring(err))
            return msAfter(2), 6
        end)
        clickOn("START GAME", function() return U8.prop(menu(), U8.START) end)
        step("ddgc: create screen", function() return function() return U8.liveOf(U8.CS_SHORT) ~= nil end, 30, "Create World" end)
        settle("create screen", 2)
        clickOn("CONFIGURE", function() return U8.prop(U8.liveOf(U8.CS_SHORT), "Button_216") end)
        settle("configure", 3)
        otherList("createworld", "ddgc-cw")
        step("ddgc: theme back", function()
            pcall(core().settings.setFor, CORE, "theme", "auto")
            return msAfter(1), 4
        end)
    end
    return G
end
