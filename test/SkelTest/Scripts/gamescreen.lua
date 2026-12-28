-- <Core>SkelTest's game-screen part (core story 31, UI-13: core.ui.game and the createServer host), loaded by main.lua
-- with dofile (main.lua is at Lua's 200-locals limit). Returns a function taking main.lua's helpers and returning:
--   cases(phase)        the ui-game-* bad-input cases as one step (every error row of the story's I/O matrix, plus
--                       the control calls); in bad-input (menu1, match1) and in createserver (menu1)
--   offThread(P)        every core.ui.game function off the game thread (inside a LoopAsync block)
--   offThreadStep(phase) offThread on its own LoopAsync, as one step (createserver; bad-input uses main.lua's block)
--   preConnect()        the game functions called before connect (recorded during main.lua in bad-input and createserver)
--   build()             the createserver scenario, written for the VM at 1280x720 (run.ps1 -Target vm): a watcher, a
--                       text and a checkbox on host createServer before any key; ten times a real click on START GAME,
--                       opened and the text in the screen's root canvas (a new widget each open), a real click on Back,
--                       closed; on the third open a real click on the checkbox (onChange once). Then the bad-input
--                       group, START GAME once more, the session type set to Friends-Only through the screen's own box
--                       (never a public session: Create is not clicked unless the screen says FriendsOnly), a real
--                       click on Create, a non-menu world, closed or lost for that screen; at least 20 s in the match
--                       with the tick profiler on, until one whole one-minute hud tick window lies in it (CSMATCH lines
--                       around it, judged by check.ps1); then menu2 and one more open (opened) and Back.
--                       UI design system story 8: on that open (the Theme setting on Nucleus) CSBTN reads Create World's
--                       four buttons and the preset box back against core's polar-night tokens (UPDATE and DELETE on the
--                       hidden page included), SAVE WORLD PRESET key-focused (shot cs-states); then one more open on Auto
--                       with an owner published (CSBTNOWNER styled), the owner cleared on that open: core restores them
--                       from their archetypes (CSBTNRESTORE), and Back.
-- Never keeps a UObject across steps: each step finds what it needs again; only paths and counts are kept.
return function(X)
    local GS = {}
    local case, E, step, check, say, CORE = X.case, X.E, X.step, X.check, X.say, X.CORE
    local LOWER = CORE:lower()
    local FN = LOWER .. ".ui.game."
    local HOST = "createServer"
    local CS_SHORT, MENU_SHORT, START = "CreateServer_C", "MainMenu_C", "UI_Button_Master"
    -- MultipleSelectBox_C's arrows (mods/random-mode's driver): the box's own handlers, which broadcast the selection.
    local BOX_NEXT = "BndEvt__MultipleSelectBox_Button_K2Node_ComponentBoundEvent_0_OnButtonClickedEvent__DelegateSignature"
    local BOX_PREV = "BndEvt__MultipleSelectBox_Button_60_K2Node_ComponentBoundEvent_1_OnButtonClickedEvent__DelegateSignature"
    local OPENS = 10
    local function core() return X.core() end
    local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
    local function try(f) local ok, v = pcall(f) if ok then return v end return nil end
    local function v(o) return o ~= nil and try(function() return o:IsValid() end) == true end
    local function prop(o, k) if not v(o) then return nil end local p = try(function() return o[k] end) return v(p) and p or nil end
    local function pathOf(o) return v(o) and try(function() return (o:GetFullName():gsub("^%S+ ", "")) end) or nil end
    local function fname(o) return v(o) and try(function() return o:GetFName():ToString() end) or "?" end
    local function str(x) return try(function() return x:ToString() end) end
    local function msAfter(sec) local t = os.clock() + sec return function() return os.clock() >= t end end
    local function liveOf(short)
        for _, w in ipairs(FindAllOf(short) or {}) do
            if v(w) and try(function() return w:IsInViewport() end) then return w end
        end
        return nil
    end
    local function center(r) return math.floor((r.l + r.r) / 2 + 0.5), math.floor((r.t + r.b) / 2 + 0.5) end
    local function rootOf(s) local t = try(function() return s.WidgetTree end) return t and prop(t, "RootWidget") or nil end
    -- The first widget named name under r (depth-first, user widgets not entered; bounded).
    local function findIn(r, name)
        local st, n = { r }, 0
        while #st > 0 and n < 4096 do
            local w = table.remove(st)
            n = n + 1
            if fname(w) == name then return w end
            local okC, c = pcall(function() return w:GetChildrenCount() end)
            for i = (okC and c or 0) - 1, 0, -1 do
                local okW, ch = pcall(function() return w:GetChildAt(i) end)
                if okW and ch then st[#st + 1] = ch end
            end
        end
        return nil
    end
    -- UI design system story 8: Create World's buttons and preset box read back (CSBTN, CSBTNRESTORE).
    local CS_BUTTONS = { { "Create_1", "TextBlock_32", "standard" }, { "Create_2", "TextBlock_35", "standard" },
        { "Create_4", "TextBlock_36", "standard" }, { "Create_3", "TextBlock_12", "primary" } }
    local STATES8 = { Normal = "normal", Hovered = "hover", Pressed = "pressed", Disabled = "disabled" }
    -- The game's buttons: their screen (UNNPolishedMenuWidget, native) animates hover and press itself, copying Normal
    -- into Hovered and Pressed and lerping Normal's tint (seen in the VM, V8.2.3), so only Normal and Disabled are core's
    -- to judge there; the box's frame has no hover look of its own (all four judged)
    local GAME_STATES8 = { Normal = "normal", Disabled = "disabled" }
    local FG8 = { Normal = "NormalForeground", Hovered = "HoveredForeground", Pressed = "PressedForeground", Disabled = "DisabledForeground" }
    local function col8(c) return c and { r = c.R, g = c.G, b = c.B, a = c.A } or nil end
    local function near8(a, b) return a ~= nil and b ~= nil and math.abs(a - b) < 0.01 end
    local function colNear8(a, b) return a ~= nil and b ~= nil and near8(a.r, b.r) and near8(a.g, b.g) and near8(a.b, b.b) and math.abs((a.a or 1) - (b.a or 1)) < 0.02 end
    local function fmt8(c) return c and string.format("%.3f,%.3f,%.3f,%.2f", c.r or -1, c.g or -1, c.b or -1, c.a or -1) or "?" end
    -- A flat button style against its tokens (state Normal from focused when focused); the problems found. Every value
    -- is read by its whole path from the widget and copied at once (a struct value UE4SS hands back can be overwritten
    -- by a later read: the first VM run read other states' values through a kept one).
    local function flatBad(name, w, bs, focused, frame)
        local bad = {}
        for s, k in pairs(frame and STATES8 or GAME_STATES8) do
            local tok = frame and frame[s] or bs[(s == "Normal" and focused) and "focused" or k]
            local draw = try(function() return w.WidgetStyle[s].DrawAs end)
            local face = try(function() return col8(w.WidgetStyle[s].TintColor.SpecifiedColor) end)
            local oc = try(function() return col8(w.WidgetStyle[s].OutlineSettings.Color.SpecifiedColor) end)
            local ow = try(function() return w.WidgetStyle[s].OutlineSettings.Width end)
            local fill = frame and tok.fill or tok.face
            local outW = tok.outlineW
            if draw ~= 4 then bad[#bad + 1] = name .. "." .. s .. " draw " .. tostring(draw) end
            if not colNear8(face, fill) then bad[#bad + 1] = name .. "." .. s .. " face " .. fmt8(face) end
            if outW > 0 and not (colNear8(oc, tok.outline) and near8(ow, outW)) then bad[#bad + 1] = name .. "." .. s .. " outline " .. fmt8(oc) .. "/" .. tostring(ow) end
            if not frame then
                local fg = try(function() return col8(w.WidgetStyle[FG8[s]].SpecifiedColor) end)
                if not colNear8(fg, tok.foreground or tok.label) then bad[#bad + 1] = name .. "." .. s .. " label " .. fmt8(fg) end
            end
        end
        return bad
    end
    -- Every button and the box on the open screen r against core's tokens of theme T (focusName: the button holding
    -- keyboard focus). Returns the problems found (empty: all match).
    local function csLook(r, T, focusName)
        local bad = {}
        for _, b in ipairs(CS_BUTTONS) do
            local w, lb = findIn(r, b[1]), findIn(r, b[2])
            local st = w and try(function() return w.WidgetStyle end)
            if not (st and lb) then bad[#bad + 1] = b[1] .. " not found"
            else
                for _, x in ipairs(flatBad(b[1], w, T.buttonStyle[b[3]], b[1] == focusName)) do bad[#bad + 1] = x end
                local rule = try(function() return lb.ColorAndOpacity.ColorUseRule end)
                if rule ~= 2 then bad[#bad + 1] = b[2] .. " rule " .. tostring(rule) end
                local face = try(function() return lb.Font.FontObject:GetFName():ToString() end)
                if face ~= "AlumniSans-" .. T.type.button.font .. "_Font" then bad[#bad + 1] = b[2] .. " font " .. tostring(face) end
            end
        end
        local fr, tx = findIn(r, "Button"), findIn(r, "EditableText")
        local fst = fr and try(function() return fr.WidgetStyle end)
        local ts = T.textboxStyle
        if not (fst and tx) then bad[#bad + 1] = "the preset box not found"
        else
            local n = ts.frame
            for _, x in ipairs(flatBad("Button", fr, nil, false, { Normal = n, Hovered = n, Pressed = n, Disabled = ts.frameDisabled })) do bad[#bad + 1] = x end
            local text = try(function() return tx:GetText():ToString() end)
            local want = (text == "" and ts.hint == "derived") and ts.hintInk or ts.text
            local c = try(function() return col8(tx.WidgetStyle.ColorAndOpacity.SpecifiedColor) end)
            local k = try(function() return col8(tx.WidgetStyle.CaretImage.TintColor.SpecifiedColor) end)
            local q = try(function() return col8(tx.WidgetStyle.BackgroundImageSelected.TintColor.SpecifiedColor) end)
            if not colNear8(c, want) then bad[#bad + 1] = "EditableText text " .. fmt8(c) .. " want " .. fmt8(want) end
            if not colNear8(k, ts.caret) then bad[#bad + 1] = "EditableText caret " .. fmt8(k) end
            if not colNear8(q, ts.selection) then bad[#bad + 1] = "EditableText selection " .. fmt8(q) end
        end
        return bad
    end
    -- After a restore: every button's normal brush the game's worn strip again (a Box), its label's colour specified
    -- again, the frame the strip, the box text the game's colour. Returns the problems found.
    local function csGame(r)
        local bad = {}
        local function strip(name, w)
            local b = w and try(function() return w.WidgetStyle.Normal end)
            local draw = b and try(function() return b.DrawAs end)
            local res = b and try(function() local o = b.ResourceObject return o and o:GetFullName() end)
            if draw ~= 1 or type(res) ~= "string" or not res:find("M_NN_WornStrip", 1, true) then bad[#bad + 1] = name .. " " .. tostring(draw) .. "/" .. tostring(res) end
        end
        for _, b in ipairs(CS_BUTTONS) do
            strip(b[1], findIn(r, b[1]))
            local lb = findIn(r, b[2])
            local rule = lb and try(function() return lb.ColorAndOpacity.ColorUseRule end)
            if rule ~= 0 then bad[#bad + 1] = b[2] .. " rule " .. tostring(rule) end
        end
        strip("Button", findIn(r, "Button"))
        local tx = findIn(r, "EditableText")
        local c = tx and try(function() return col8(tx.WidgetStyle.ColorAndOpacity.SpecifiedColor) end)
        if not (c and near8(c.r, 0.82) and near8(c.g, 0.85)) then bad[#bad + 1] = "EditableText text " .. fmt8(c) end
        return bad
    end

    -- ---------------------------------------------------------------- bad input
    function GS.cases(phase)
        step(phase .. ": game cases", function()
            local U = core().ui
            local G = U.game
            if not check(type(G) == "table", "CASE %s.ui-game core.ui.game exists", phase) then return end
            local P = phase .. ".ui-game-"
            local f = function(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
            local nop = function() end
            local VALID = "(valid: createServer, pauseMenu)"
            case(P .. "watch-nope", "ui.game.watch('nope', fn)", f(G.watch, "nope", nop), E.err(FN .. "watch: unknown game screen 'nope' " .. VALID))
            case(P .. "watch-num", "ui.game.watch(1, fn)", f(G.watch, 1, nop), E.err(FN .. "watch: unknown game screen 1 " .. VALID))
            case(P .. "watch-nil", "ui.game.watch(nil, fn)", f(G.watch, nil, nop), E.err(FN .. "watch: unknown game screen nil " .. VALID))
            case(P .. "watch-menu", "ui.game.watch('menu', fn) [a host, not a game screen]", f(G.watch, "menu", nop), E.err(FN .. "watch: unknown game screen 'menu' " .. VALID))
            case(P .. "watch-case", "ui.game.watch('CreateServer', fn) [names are case-sensitive]", f(G.watch, "CreateServer", nop), E.err(FN .. "watch: unknown game screen 'CreateServer' " .. VALID))
            case(P .. "isopen-menu", "ui.game.isOpen('menu')", f(G.isOpen, "menu"), E.err(FN .. "isOpen: unknown game screen 'menu' " .. VALID))
            case(P .. "isopen-nil", "ui.game.isOpen()", f(G.isOpen), E.err(FN .. "isOpen: unknown game screen nil " .. VALID))
            case(P .. "isopen-table", "ui.game.isOpen({})", f(G.isOpen, {}), E.err(FN .. "isOpen: unknown game screen table " .. VALID))
            case(P .. "isopen-two", "ui.game.isOpen('createServer', 1)", f(G.isOpen, HOST, 1), E.err(FN .. "isOpen: expected 1 argument (host), got 2"))
            case(P .. "watch-fn5", "ui.game.watch('createServer', 5)", f(G.watch, HOST, 5), E.err(FN .. "watch: fn must be a function, got 5"))
            case(P .. "watch-nofn", "ui.game.watch('createServer')", f(G.watch, HOST), E.err(FN .. "watch: fn must be a function, got nil"))
            case(P .. "watch-fnstr", "ui.game.watch('createServer', 'f')", f(G.watch, HOST, "f"), E.err(FN .. "watch: fn must be a function, got 'f'"))
            case(P .. "watch-three", "ui.game.watch('createServer', fn, 1)", f(G.watch, HOST, nop, 1), E.err(FN .. "watch: expected 2 arguments (host, fn), got 3"))
            case(P .. "unwatch-forged", "ui.game.unwatch(99999)", f(G.unwatch, 99999), E.err(FN .. "unwatch: unknown token 99999 (not one game.watch returned)"))
            local okM, mt = pcall(U.menu.watch, nop)
            if okM then
                case(P .. "unwatch-menutoken", "ui.game.unwatch(<a menu.watch token>)", f(G.unwatch, mt), E.err(FN .. "unwatch: unknown token " .. tostring(mt) .. " (not one game.watch returned)"))
                pcall(U.menu.unwatch, mt)
            else
                check(false, "CASE %sunwatch-menutoken could not get a menu.watch token: %s", P, firstLine(mt))
            end
            case(P .. "unwatch-float", "ui.game.unwatch(1.5)", f(G.unwatch, 1.5), E.err(FN .. "unwatch: token must be an integer, got 1.5"))
            case(P .. "unwatch-str", "ui.game.unwatch('1')", f(G.unwatch, "1"), E.err(FN .. "unwatch: token must be an integer, got '1'"))
            case(P .. "unwatch-nil", "ui.game.unwatch(nil)", f(G.unwatch, nil), E.err(FN .. "unwatch: token must be an integer, got nil"))
            case(P .. "unwatch-two", "ui.game.unwatch(1, 2)", f(G.unwatch, 1, 2), E.err(FN .. "unwatch: expected 1 argument (token), got 2"))
            -- the placement rules on the new host: near refused (like menu and screen), a region refused, no named elements
            case(P .. "place-near", "ui.text.create{ place = { host = 'createServer', near = 'crosshair' } }",
                f(U.text.create, { id = "gnear", place = { host = HOST, near = "crosshair" } }), E.err(LOWER .. ".ui.place: near is not available on host 'createServer' (corner or absolute)"))
            case(P .. "place-region", "ui.text.create{ place = { host = 'createServer', corner, region = 'map' } }",
                f(U.text.create, { id = "gregion", place = { host = HOST, corner = "top-left", region = "map" } }), E.err(LOWER .. ".ui.place: region is not available on host 'createServer' (journal only)"))
            case(P .. "elements", "ui.elements('createServer')", f(U.elements, HOST),
                E.ret("an empty table", function(r) return type(r[1]) == "table" and next(r[1]) == nil end))
            -- controls: isOpen (no screen open here), a watch and its unwatch (twice), core.has
            case(P .. "isopen-ok", "ui.game.isOpen('createServer') [none open]", f(G.isOpen, HOST), E.ret("false", function(r) return r.n == 1 and r[1] == false end))
            local tok
            case(P .. "watch-ok", "ui.game.watch('createServer', fn) [control]", function() tok = G.watch(HOST, nop) return tok end,
                E.ret("an integer token", function(r) return math.type(r[1]) == "integer" end))
            if tok then
                case(P .. "unwatch-ok", "ui.game.unwatch(<its token>)", f(G.unwatch, tok), E.none)
                case(P .. "unwatch-again", "ui.game.unwatch(<its token>) [again]", f(G.unwatch, tok), E.none)
            end
            case(P .. "has", "core.has('ui.game.createServer'), core.has('ui.game')", function() return core().has("ui.game.createServer"), core().has("ui.game") end,
                E.ret("true, true", function(r) return r[1] == true and r[2] == true end))
            -- UI design system story 5: another mod's published owner theme is untrusted shared state: a malformed or
            -- unknown value counts as no owner (nothing raises; an element on the screen still creates)
            for _, bad in ipairs({ "bogus Mod", "../x y z", string.rep("n", 200), "polar-night" }) do
                case(P .. "hosttheme-bad-" .. #bad, "a malformed owner theme " .. ("%q"):format(bad:sub(1, 16)) .. " then text.create on createServer [no owner; created]", function()
                    local key = LOWER .. ".ui.hosttheme." .. HOST
                    local prev = ModRef:GetSharedVariable(key)
                    ModRef:SetSharedVariable(key, bad)
                    local okC, h = pcall(U.text.create, { id = "ghostth", text = "x", place = { host = HOST, corner = "top-left" } })
                    ModRef:SetSharedVariable(key, prev == nil and "" or prev)
                    if not okC then return "raised: " .. firstLine(h) end
                    U.text.remove(h)
                    return true
                end, E.ret("true", function(r) return r[1] == true end))
            end
            GS.overCases(phase, false)
        end)
    end

    -- Core story 46: screen.open's over and returnTo with bad values (nothing is opened). screenOpen: the createServer
    -- screen is open now (the createserver scenario's OV steps); else it isn't, and over = 'createServer' raises the
    -- host's text at the title menu, the title menu's text without it (bad-input's worlds). Ids <phase>.ui-screen-*.
    function GS.overCases(phase, screenOpen)
        local U = core().ui
        local P = phase .. ".ui-screen-"
        local SO = LOWER .. ".ui.screen.open: "
        local f = function(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
        local open = U.screen.open
        case(P .. "open-unknown46", "ui.screen.open{ id = 'ovx', modal = true }", f(open, { id = "ovx", modal = true }),
            E.err(SO .. "unknown key 'modal' (valid: actions, close, dismiss, eyebrow, helpLine, id, over, returnTo, size, theme, title)"))
        local OVER = SO .. "over must be a game screen name or nil (valid: createServer, pauseMenu, match), got "
        case(P .. "over-num", "ui.screen.open{ id = 'ovx', over = 1 }", f(open, { id = "ovx", over = 1 }), E.err(OVER .. "1"))
        case(P .. "over-menu", "ui.screen.open{ id = 'ovx', over = 'menu' }", f(open, { id = "ovx", over = "menu" }), E.err(OVER .. "'menu'"))
        case(P .. "over-pause", "ui.screen.open{ id = 'ovx', over = 'pause' }", f(open, { id = "ovx", over = "pause" }), E.err(OVER .. "'pause'"))
        -- returnTo: the GameplayStatics CDO (live, not a widget) and a StaticFindObject miss (a UObject value, no live object)
        local cdo = StaticFindObject("/Script/Engine.Default__GameplayStatics")
        local deadObj = StaticFindObject("/Script/Engine.Default__NucleusNoSuchObject46")
        case(P .. "ret-noover", "ui.screen.open{ id = 'ovx', returnTo = <widget> } [no over]", f(open, { id = "ovx", returnTo = cdo }),
            E.err(SO .. "returnTo needs over (a window over a game screen)"))
        case(P .. "ret-table", "ui.screen.open{ id = 'ovx', over = 'createServer', returnTo = {} }", f(open, { id = "ovx", over = HOST, returnTo = {} }),
            E.err(SO .. "returnTo must be a widget or nil, got table"))
        case(P .. "ret-num", "ui.screen.open{ id = 'ovx', over = 'createServer', returnTo = 5 }", f(open, { id = "ovx", over = HOST, returnTo = 5 }),
            E.err(SO .. "returnTo must be a widget or nil, got 5"))
        case(P .. "ret-dead", "ui.screen.open{ id = 'ovx', over = 'createServer', returnTo = <a StaticFindObject miss> }", f(open, { id = "ovx", over = HOST, returnTo = deadObj }),
            E.err(SO .. "returnTo is not a live object"))
        case(P .. "ret-cdo", "ui.screen.open{ id = 'ovx', over = 'createServer', returnTo = <GameplayStatics CDO> }", f(open, { id = "ovx", over = HOST, returnTo = cdo }),
            E.err(SO .. "returnTo is not a widget"))
        if not screenOpen then
            local menuOpen = U.menu.isOpen()
            case(P .. "over-closed", "ui.screen.open{ id = 'ovx', over = 'createServer' } [the screen not open; title menu " .. (menuOpen and "open" or "not open") .. "]",
                f(open, { id = "ovx", over = HOST }),
                E.err(menuOpen and (SO .. "the createServer screen is not open (a window over it opens only while it is)")
                    or (SO .. "the title-screen menu is not open (windows open only over it)")))
        end
        case(P .. "over-has", "core.has('ui.screen.over')", function() return core().has("ui.screen.over") end, E.ret("true", function(r) return r[1] == true end))
    end

    function GS.offThread(P)
        local G = core().ui.game
        if type(G) ~= "table" then return end
        for _, c in ipairs({ { "watch", HOST, function() end }, { "unwatch", 1 }, { "isOpen", HOST } }) do
            case(P .. "off-ui-game-" .. c[1]:lower(), "ui.game." .. c[1] .. "(...) [off thread]", function() return G[c[1]](c[2], c[3]) end,
                E.err(FN .. c[1] .. " called off the game thread"))
        end
    end

    function GS.offThreadStep(phase)
        step(phase .. ": game off-thread cases", function()
            local done = false
            LoopAsync(10, function()
                local ok, err = pcall(GS.offThread, phase .. ".")
                if not ok then check(false, "CASE %s.off-game off-thread block threw: %s", phase, firstLine(err)) end
                done = true
                return true
            end)
            return function() return done end, 10, "game off-thread cases"
        end)
    end

    function GS.preConnect()
        step("game before-connect cases", function()
            local list = X.PRE_CONNECT.game or {}
            for _, r in ipairs(list) do
                case(r.id, "ui.game." .. r.fn .. "(...) [before connect]", function() if not r.ok then error(r.err, 0) end return "no error" end,
                    E.err(LOWER .. ".ui: game." .. r.fn .. " called before connect"))
            end
            check(#list == 3, "CASES game before-connect recorded=%d (expected 3)", #list)
        end)
    end

    -- ---------------------------------------------------------------- the createserver scenario
    function GS.build()
        local S = { ev = {}, opens = {}, textPaths = {}, cb = 0, windows = 0 }
        local function count(e) local n = 0 for _, x in ipairs(S.ev) do if x.event == e then n = n + 1 end end return n end
        local function lastOf(e) for i = #S.ev, 1, -1 do if S.ev[i].event == e then return S.ev[i] end end return nil end
        local function screen() return liveOf(CS_SHORT) end
        local function startButton() return prop(liveOf(MENU_SHORT), START) end
        local function clickOn(label, finder)
            step("cs: click " .. label, function()
                local w = finder()
                local r = w and X.absR(w)
                if not check(r ~= nil and r.r > r.l, "CSPOINT %s has a screen rectangle", label) then return end
                local x, y = center(r)
                say("CSCLICKREQ %s at (%d,%d)", label, x, y)
                return X.request(string.format("click %d %d", x, y)), 40, "click " .. label
            end)
        end
        local function shot(label) step("cs: shot " .. label, function() return X.request("shot " .. label), 30, "screenshot " .. label end) end

        -- Release 15 polish story 2 (CAP-2): the session name box (Button_136) never zooms, and the Public dialog
        -- (PublicMenu_C, created by CreateServer_C when a Public session starts) draws in the active theme. Probe lines:
        --   CSBOX <tag> <stage> <widget chain with each one's render scale>; CSPUB <tag> <widget tree of the dialog>
        local function scaleOf(w)
            local sc = try(function() return w.RenderTransform.Scale end)
            return sc and string.format("%.4f,%.4f", sc.X, sc.Y) or "?"
        end
        local function boxChain(tag, stage)
            S.boxScale = nil
            local s = screen()
            local r = s and rootOf(s)
            local w = r and findIn(r, "Button_136")
            if not w then say("CSBOX %s %s no Button_136", tag, stage) return end
            local parts, cur = {}, w
            for _ = 1, 8 do
                if not v(cur) then break end
                parts[#parts + 1] = string.format("%s[%s]=%s", fname(cur), try(function() return cur:GetClass():GetFName():ToString() end) or "?", scaleOf(cur))
                cur = try(function() return cur:GetParent() end)
            end
            local rc = X.absR(w)
            local sc = try(function() return w.RenderTransform.Scale end)
            S.boxScale = sc and tonumber(sc.X) or nil
            say("CSBOX %s %s rect=%s hovered=%s focused=%s chain: %s", tag, stage, rc and string.format("%.0f,%.0f,%.0f,%.0f", rc.l, rc.t, rc.r, rc.b) or "?", tostring(try(function() return w:IsHovered() end)), tostring(try(function() return w:HasKeyboardFocus() end)), table.concat(parts, " < "))
        end
        -- Release 15 polish story 10: the game's own thin border around a text box (V8.3.8: the Border NNWorldPresetNameField
        -- around the preset box's Button, NNStartNameField inside the session name Button_136; the probe that found them is in the
        -- story's result). Its brush's draw type: 0 (NoDrawType) while core's frame is the box's only one, 4 (RoundedBox) as the game's.
        local BOX_BORDERS = { "NNWorldPresetNameField", "NNStartNameField" }
        local function borderDraws()
            local s = screen()
            local r = s and rootOf(s)
            local out = {}
            for _, nm in ipairs(BOX_BORDERS) do
                local w = r and findIn(r, nm)
                out[#out + 1] = nm .. "=" .. tostring(w and try(function() return tonumber(w.Background.DrawAs) end))
            end
            return out
        end
        local function borderCheck(id, want, what)
            local bad = {}
            for _, x in ipairs(borderDraws()) do
                local nm, d = x:match("^(.-)=(.*)$")
                local n = tonumber(d)
                if n ~= want then bad[#bad + 1] = x end
            end
            check(#bad == 0, "%s %s%s", id, what, #bad > 0 and (": " .. table.concat(bad, ", ")) or "")
        end
        -- Release 15 polish story 11: the preset box's text inset, measured: the left edge of the typed text's EditableText and of
        -- the hint TextBlock (NNWorldPresetNameHint, a sibling of the frame Button over its whole width) to the frame Button's left
        -- edge. Polar Night: both the text box padding (8 at the theme's textboxPad.x); the game's look: the hint at the frame's
        -- edge (V8.3.8 probe, inset 0). Logged as CSBOXINSET <tag> hint=<px> text=<px>, so the sheet can cite the numbers.
        local function presetInset()
            local s = screen()
            local r = s and rootOf(s)
            local fr, tx, hn = r and findIn(r, "Button"), r and findIn(r, "EditableText"), r and findIn(r, "NNWorldPresetNameHint")
            local rf, rt, rh = fr and X.absR(fr), tx and X.absR(tx), hn and X.absR(hn)
            if not (rf and rt and rh) then return nil end
            return rh.l - rf.l, rt.l - rf.l, rh.r - rf.r, rt.r - rf.r
        end
        local function insetCheck(id, polar, what)
            local hl, tl, hr, tr = presetInset()
            say("CSBOXINSET %s hint=%s text=%s hintRight=%s textRight=%s", id, tostring(hl), tostring(tl), tostring(hr), tostring(tr))
            local ok
            if polar then -- the hint level with the typed text, on both sides, and well in from the frame (more than the 4 px the user saw)
                ok = hl ~= nil and math.abs(hl - tl) <= 1 and math.abs(hr - tr) <= 1 and hl >= 5
            else -- the game's own: the hint over the frame's whole width
                ok = hl ~= nil and math.abs(hl) <= 1 and math.abs(hr) <= 1
            end
            check(ok, "%s %s: hint %s px, text %s px from the frame's left edge (right edges %s and %s)", id, what, tostring(hl), tostring(tl), tostring(hr), tostring(tr))
        end
        local function walkPublic(tag, w)
            local root = prop(w.WidgetTree, "RootWidget")
            local st, n, worn = { { root, 0 } }, 0, 0
            local function col(c) return c and string.format("%.2f,%.2f,%.2f,%.2f", c.R, c.G, c.B, c.A) or "?" end
            while #st > 0 and n < 200 do
                local e = table.remove(st)
                local x, d = e[1], e[2]
                n = n + 1
                local cls = try(function() return x:GetClass():GetFName():ToString() end) or "?"
                local extra = ""
                if cls == "Image" then
                    local sz, tn, da = try(function() return x.Brush.ImageSize end), try(function() return x.ColorAndOpacity end), try(function() return x.Brush.DrawAs end)
                    local res = try(function() return x.Brush.ResourceObject end)
                    extra = string.format(" brush=%s draw=%s tint=%s res=%s", sz and string.format("%.0fx%.0f", sz.X, sz.Y) or "?", tostring(da), col(tn), v(res) and fname(res) or "none")
                elseif cls == "Border" then
                    local res = try(function() return x.Background.ResourceObject end)
                    extra = string.format(" brushColor=%s res=%s", col(try(function() return x.BrushColor end)), v(res) and fname(res) or "none")
                elseif cls == "TextBlock" then
                    local fo = try(function() return x.Font.FontObject:GetFName():ToString() end)
                    local sz = try(function() return x.Font.Size end)
                    extra = string.format(" text=%q font=%s/%s colour=%s", tostring(try(function() return x:GetText():ToString() end)), tostring(fo), tostring(sz), col(try(function() return x.ColorAndOpacity.SpecifiedColor end)))
                elseif cls == "Button" then
                    local nb = try(function() return x.WidgetStyle.Normal end)
                    local res = nb and try(function() return nb.ResourceObject end)
                    extra = string.format(" normalDraw=%s res=%s tint=%s", tostring(nb and try(function() return nb.DrawAs end)), v(res) and fname(res) or "none", col(nb and try(function() return nb.TintColor.SpecifiedColor end)))
                end
                if extra:find("M_NN_Worn", 1, true) then worn = worn + 1 end
                local rc = X.absR(x)
                say("CSPUB %s %s%s [%s] rect=%s%s", tag, string.rep(" ", d), fname(x), cls, rc and string.format("%.0f,%.0f,%.0f,%.0f", rc.l, rc.t, rc.r, rc.b) or "-", extra)
                local okC, c = pcall(function() return x:GetChildrenCount() end)
                for i = (okC and c or 0) - 1, 0, -1 do
                    local okW, ch = pcall(function() return x:GetChildAt(i) end)
                    if okW and v(ch) then st[#st + 1] = { ch, d + 1 } end
                end
            end
            return worn, n
        end
        local function story2(tag)
            local function holdCheck(stage) -- CSBOXHOLD: under Polar Night the session name box is never scaled (rest, hover, after the pointer left)
                step("cs: s2 " .. tag .. " box check " .. stage, function()
                    if tag ~= "polar-night" then return end
                    check(S.boxScale ~= nil and math.abs(S.boxScale - 1) < 0.0005, "CSBOXHOLD %s the session name box's render scale is %s (want 1)", stage, tostring(S.boxScale))
                end)
            end
            step("cs: s2 " .. tag .. " box rest", function() boxChain(tag, "rest") end)
            shot("s10-session-" .. tag)
            holdCheck("rest")
            step("cs: s2 " .. tag .. " box hover", function()
                local s = screen()
                local w = s and rootOf(s) and findIn(rootOf(s), "Button_136")
                local r = w and X.absR(w)
                if not r then return end
                local x, y = center(r)
                return X.request(string.format("move %d %d", x, y)), 30, "hover the session box"
            end)
            step("cs: s2 " .. tag .. " box hover settle", function() return msAfter(0.6), 3 end)
            step("cs: s2 " .. tag .. " box hover read", function() boxChain(tag, "hover") end)
            holdCheck("hover")
            step("cs: s2 " .. tag .. " box border hover", function()
                if tag == "polar-night" then borderCheck("CSBOXHOVER", 0, "with the pointer on the session name box both thin borders are still drawn as nothing") end
            end)
            shot("s2-box-hover-" .. tag)
            step("cs: s2 " .. tag .. " box away", function() return X.request("move 4 4"), 30, "move away" end)
            step("cs: s2 " .. tag .. " box away settle", function() return msAfter(0.6), 3 end)
            step("cs: s2 " .. tag .. " box away read", function() boxChain(tag, "away") end)
            holdCheck("away")
            step("cs: s2 " .. tag .. " backlog settle", function() return msAfter(tag == "polar-night" and 4 or 0.5), 8 end) -- the general restyler works off a theme switch's backlog first
            step("cs: s2 " .. tag .. " public dialog", function()
                local s = screen()
                local cls = try(function() return StaticFindObject("/Game/Graphics/MainMenu/PublicMenu.PublicMenu_C") end)
                local lib = try(function() return StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary") end)
                if not (s and v(cls) and v(lib)) then say("CSPUB %s cannot create (screen %s class %s lib %s)", tag, tostring(s ~= nil), tostring(v(cls)), tostring(v(lib))) return end
                local ok, w = pcall(function() return lib:Create(s, cls, nil) end)
                if not (ok and v(w)) then say("CSPUB %s create failed: %s", tag, tostring(w)) return end
                pcall(function() w:AddToViewport(0) end)
                S.pub = w
                say("CSPUB %s created %s", tag, tostring(try(function() return w:GetFullName() end)))
            end)
            step("cs: s2 " .. tag .. " public settle", function() return msAfter(1.5), 4 end)
            step("cs: s2 " .. tag .. " public walk", function()
                if not v(S.pub) then check(false, "CSPUBLOOK %s the Public dialog was not created", tag) return end
                local worn, seen = walkPublic(tag, S.pub)
                if tag == "polar-night" then
                    check(seen >= 8 and worn == 0, "CSPUBLOOK the Public dialog under Polar Night draws no worn material (%d of its panel, buttons and strips do; %d widgets read)", worn, seen)
                else
                    say("CSPUBLOOK nightmare the dialog's own worn pieces: %d (the game's look, unchanged)", worn)
                end
            end)
            shot("s2-public-" .. tag)
            step("cs: s2 " .. tag .. " public remove", function()
                local w = S.pub
                S.pub = nil
                if v(w) then pcall(function() w:RemoveFromParent() end) end
                return msAfter(0.5), 3
            end)
        end
        -- One open: a real click on START GAME, opened (the n-th), the text and the checkbox in the screen's root canvas.
        local function openOnce(tag, n)
            clickOn(tag .. " START GAME " .. n, startButton)
            step("cs: " .. tag .. " opened " .. n, function()
                return function() return count("opened") >= n end, 10, tag .. " opened " .. n
            end)
            step("cs: " .. tag .. " attached " .. n, function()
                local e = lastOf("opened")
                local s = screen()
                local sp = pathOf(s)
                local canvas = s and rootOf(s)
                local tw, nT = nil, 0
                local cw, nC = nil, 0
                if canvas then tw, nT = X.taggedIn(canvas, "cs-text"); cw, nC = X.taggedIn(canvas, "cs-check") end
                local tp = pathOf(tw)
                local new = tp ~= nil and not S.textPaths[tp]
                if tp then S.textPaths[tp] = true end
                S.opens[n] = e and e.path
                local shown, isOpen = core().ui.text.isShown(S.text), core().ui.game.isOpen(HOST)
                check(e ~= nil and e.path == sp and e.hasScreen and e.host == HOST and fname(canvas) == "CanvasPanel_21" and nT == 1 and nC == 1 and new and shown and isOpen,
                    "CSOPENED %d %s: opened path=%s (live screen %s), text and checkbox once each in its %s (%d, %d), a new text widget %s, isShown=%s, isOpen=%s",
                    n, tag, tostring(e and e.path), tostring(sp), fname(canvas), nT, nC, tostring(tp), tostring(shown), tostring(isOpen))
            end)
        end
        -- A real click on the screen's own Back; closed (the m-th) for the screen of open n.
        local function backOnce(tag, n, m)
            clickOn(tag .. " Back " .. n, function() return prop(screen(), "Back") end)
            step("cs: " .. tag .. " closed " .. n, function()
                return function() return count("closed") >= m end, 10, tag .. " closed " .. n
            end)
            step("cs: " .. tag .. " closed check " .. n, function()
                local e = S.ev[#S.ev]
                local shown, isOpen = core().ui.text.isShown(S.text), core().ui.game.isOpen(HOST)
                check(e ~= nil and e.event == "closed" and e.path == S.opens[n] and not e.hasScreen and not shown and not isOpen and screen() == nil,
                    "CSCLOSED-%s %d closed path=%s (opened %s), no screen passed, isShown=%s, isOpen=%s",
                    tag == "menu1" and "BACK" or tag:upper(), n, tostring(e and e.path), tostring(S.opens[n]), tostring(shown), tostring(isOpen))
            end)
        end

        step("cs: setup", function()
            local U = core().ui
            S.tok = U.game.watch(HOST, function(s, info)
                S.ev[#S.ev + 1] = { event = info.event, path = info.path, reason = info.reason, host = info.host, hasScreen = s ~= nil }
                say("CSEVENT %d %s host=%s path=%s reason=%s", #S.ev, tostring(info.event), tostring(info.host), tostring(info.path), tostring(info.reason))
            end)
            S.text = U.text.create{ id = "cs-text", text = "SKEL CREATE SERVER", place = { host = HOST, corner = "top-right" } }
            S.check = U.checkbox.create{ id = "cs-check", place = { host = HOST, corner = "top-right" },
                onChange = function(_, val) S.cb = S.cb + 1; S.cbv = val; say("CSCHANGE %d %s", S.cb, tostring(val)) end }
            check(S.tok ~= nil and S.text ~= nil and S.check ~= nil, "CSSETUP watcher, text and checkbox on host createServer before any key")
            -- Counts core's one-minute hud tick lines (DEBUG hud tick n=...) for the match's timing window; the logger is
            -- this mod's own (core.log), so the wrapper sees exactly the lines core writes with it.
            local log = core().log
            local orig = log.debug
            log.debug = function(fmt, ...)
                orig(fmt, ...)
                if type(fmt) == "string" and fmt:sub(1, 11) == "hud tick n=" then S.windows = S.windows + 1 end
            end
        end)
        X.waitWorld("menu1", "NewMainMenu", 120)
        -- The press-any-key screen takes keys only once it is up (the menu scenario's way).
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
                    say("STARTUP no menu yet; Enter again (%d)", tries)
                    done = X.request("key ENTER")
                end
                return false
            end, 70, "menu after Enter"
        end)
        step("menu1: menu settle", function() return msAfter(3), 6 end)
        step("menu1: none open", function()
            check(core().ui.game.isOpen(HOST) == false and #S.ev == 0 and core().ui.text.isShown(S.text) == false,
                "CSNONE no create-server screen yet: isOpen=false, no event, text not shown")
        end)
        for i = 1, OPENS do
            openOnce("menu1", i)
            if i == 1 then shot("cs-open") end
            if i == 1 then story2("nightmare") end
            if i == 3 then
                step("cs: checkbox before", function() S.cb0 = S.cb end)
                clickOn("checkbox", function() local c = rootOf(screen()) return c and (X.taggedIn(c, "cs-check")) end)
                step("cs: checkbox settle", function() return msAfter(1), 3 end)
                step("cs: checkbox check", function()
                    check(S.cb == S.cb0 + 1 and S.cbv == true and core().ui.checkbox.get(S.check) == true,
                        "CSCHECK a real click on the checkbox on the create-server screen ran onChange once with true (%d call(s), %s)", S.cb - S.cb0, tostring(S.cbv))
                end)
            end
            backOnce("menu1", i, i)
        end
        step("menu1: ten opens", function()
            local seen, n = {}, 0
            for i = 1, OPENS do local p = S.opens[i] if p and not seen[p] then seen[p] = true; n = n + 1 end end
            check(count("opened") == OPENS and count("closed") == OPENS and count("lost") == 0,
                "CSEVENTS %d opens: opened=%d closed=%d lost=%d", OPENS, count("opened"), count("closed"), count("lost"))
            check(n == OPENS, "CSDISTINCT %d opens, %d distinct paths", OPENS, n)
            local tn = 0
            for _ in pairs(S.textPaths) do tn = tn + 1 end
            check(tn == OPENS, "CSNEWTEXT %d opens, %d distinct text widgets", OPENS, tn)
            check(count("lost") == 0, "CSNOLOST no lost before Create")
        end)

        -- The bad-input group: before connect (recorded in main.lua), on the game thread, off it.
        GS.preConnect()
        GS.cases("menu1")
        GS.offThreadStep("menu1")

        GS.overSteps(S, { openOnce = openOnce, clickOn = clickOn, shot = shot, screen = screen, count = count, n = OPENS + 1 })

        -- Create: a friends-only session only (a private Steam lobby; AGENTS.md "Networking"), then the map change.
        openOnce("create", OPENS + 2)
        step("create: friends-only", function()
            local s = screen()
            local box = prop(s, "MultipleSelectBox_4")
            if not check(box ~= nil, "CSFRIENDS the session type box MultipleSelectBox_4 found") then S.abort = true return end
            local function shown() return str(try(function() return box.SelectedOption end)) end
            local dir, clicks = BOX_NEXT, 0
            while shown() ~= "Friends-Only" and clicks < 6 do
                local before = shown()
                pcall(function() box[dir](box) end)
                clicks = clicks + 1
                if shown() == before then dir = BOX_PREV end -- the end of the list: go the other way
            end
            local fo = try(function() return s.FriendsOnly end)
            if not check(fo == true and shown() == "Friends-Only", "CSFRIENDS the screen is set to Friends-Only (FriendsOnly=%s, shown %s, %d click(s))",
                tostring(fo), tostring(shown()), clicks) then S.abort = true end
        end)
        step("create: click Create", function()
            S.preCreate, S.createPath = #S.ev, S.opens[OPENS + 2]
            if S.abort then check(false, "CSCREATE Create not clicked: the screen is not Friends-Only (a public session is never made)") return end
            -- the screen clicked is read again right before the click: never Create unless it says Friends-Only now
            local s = screen()
            local fo = try(function() return s.FriendsOnly end)
            if fo ~= true then
                check(false, "CSCREATE Create not clicked: the screen reads FriendsOnly=%s right before the click (a public session is never made)", tostring(fo))
                S.abort = true
                return
            end
            local r = X.absR(prop(s, "Create"))
            if not check(r ~= nil and r.r > r.l, "CSPOINT Create has a screen rectangle") then S.abort = true return end
            local x, y = center(r)
            say("CSCLICKREQ Create at (%d,%d)", x, y)
            return X.request(string.format("click %d %d", x, y)), 40, "click Create"
        end)
        step("match: world", function()
            if S.abort then return end
            return function()
                local w = X.worldName()
                if w ~= "" and not w:find("NewMainMenu", 1, true) then say("WORLD match %s", w:match("/Game/[^ ]+") or "?") return true end
                return false
            end, 150, "a non-menu world after Create"
        end)
        step("match: screen event", function()
            if S.abort then return end
            return function()
                for i = S.preCreate + 1, #S.ev do
                    local e = S.ev[i]
                    if e.path == S.createPath and (e.event == "closed" or e.event == "lost") then S.createEv = e return true end
                end
                return false
            end, 30, "closed or lost after Create"
        end)
        step("match: settle", function() if S.abort then return end return msAfter(5), 10 end)
        step("match: create check", function()
            if S.abort then return end
            local e = S.createEv
            check(e ~= nil and core().ui.game.isOpen(HOST) == false and core().ui.text.isShown(S.text) == false,
                "CSCREATE after Create and the map change: %s for the screen %s (%s); isOpen=false, text not shown",
                tostring(e and e.event), tostring(S.createPath), tostring(e and e.reason))
        end)
        -- The poll's cost with no create-server screen: one whole one-minute hud tick window inside the match (the first
        -- line after the start can hold ticks from before it), at least 20 s.
        step("match: idle start", function()
            if S.abort then return end
            S.w0, S.t0 = S.windows, os.clock()
            say("CSMATCH start (hud tick windows so far %d)", S.w0)
            return function() return S.windows >= S.w0 + 1 end, 75, "first hud tick window line in the match"
        end)
        step("match: idle window", function()
            if S.abort then return end
            say("CSMATCH window 1 after %.0f s", os.clock() - S.t0)
            return function() return S.windows >= S.w0 + 2 and os.clock() - S.t0 >= 20 end, 75, "a whole hud tick window in the match"
        end)
        step("match: idle end", function()
            if S.abort then return end
            say("CSMATCH end after %.0f s (%d window line(s))", os.clock() - S.t0, S.windows - S.w0)
            check(core().ui.game.isOpen(HOST) == false, "CSMATCHNONE no create-server screen in the match")
        end)

        -- The next menu works: one more open (opened, elements attached) and Back.
        X.travel("menu2", X.MENU_MAP, "")
        X.waitWorld("menu2", "NewMainMenu", 150)
        step("menu2: menu", function() return function() return liveOf(MENU_SHORT) ~= nil end, 60, "menu2 menu" end)
        step("menu2: settle", function() S.closed2 = count("closed") return msAfter(3), 6 end)
        -- UI design system story 5 (CAP-8): the player's Theme setting on Nucleus with no owner (no mod's game tab bar
        -- here): core's own Lua state restyles Create World itself when it opens. The setting is core's shared variable,
        -- read at the open; it goes back to auto before Back.
        step("menu2: theme polar-night", function()
            S.themeWas = ModRef:GetSharedVariable(LOWER .. ".ui.theme")
            ModRef:SetSharedVariable(LOWER .. ".ui.theme", "polar-night")
            say("CSTHEME set polar-night (was %s)", tostring(S.themeWas))
        end)
        openOnce("menu2", OPENS + 3)
        step("menu2: theme settle", function() return msAfter(1.5), 4 end)
        step("menu2: theme check", function()
            local s = screen()
            local r = s and rootOf(s)
            local function find(name) return findIn(r, name) end
            local bg, title = r and find("Image_264"), r and find("TextBlock_8")
            local res = bg and try(function() return bg.Brush.ResourceObject end)
            local face = title and try(function() return title.Font.FontObject:GetFName():ToString() end)
            check(bg ~= nil and not (res and try(function() return res:IsValid() end)) and face == "AlumniSans-SemiBold_Font",
                "CSTHEME the Theme setting on Nucleus with no owner: core restyled Create World (the panel %s, Difficulty's title %s)",
                (res and try(function() return res:IsValid() end)) and "worn" or "flat", tostring(face))
        end)
        shot("cs-menu2")
        story2("polar-night")
        step("menu2: theme back", function() ModRef:SetSharedVariable(LOWER .. ".ui.theme", S.themeWas == nil and "auto" or S.themeWas) end)
        -- UI design system story 8: the buttons and the preset box drawn as core's (the setting was Nucleus at this open)
        step("menu2: buttons check", function()
            local s = screen()
            local r = s and rootOf(s)
            local bad = r and csLook(r, core().ui.theme.get("polar-night"), nil) or { "no screen" }
            check(#bad == 0, "CSBTN SAVE WORLD PRESET, UPDATE, DELETE (hidden page) standard, CONFIRM WORLD SETTINGS primary and the preset box read back as core's polar-night tokens%s",
                #bad > 0 and (": " .. table.concat(bad, "; ")) or "")
        end)
        -- the CONFIGURE panel open (its footer holds the presets row and CONFIRM WORLD SETTINGS), SAVE key-focused
        clickOn("menu2 CONFIGURE", function() return prop(screen(), "Button_216") end)
        step("menu2: buttons configure", function()
            local s = screen()
            local r = s and rootOf(s)
            local save = r and findIn(r, "Create_1")
            if save then pcall(function() save:SetKeyboardFocus() end) end
            return msAfter(0.8), 3
        end)
        step("menu2: buttons focus", function()
            local s = screen()
            local r = s and rootOf(s)
            local save = r and findIn(r, "Create_1")
            local has = save and try(function() return save:HasKeyboardFocus() end) == true
            local bad = r and csLook(r, core().ui.theme.get("polar-night"), "Create_1") or { "no screen" }
            check(has and #bad == 0, "CSBTNFOCUS SAVE WORLD PRESET key-focused (%s) shows the focused state (the accent frame)%s", tostring(has),
                #bad > 0 and (": " .. table.concat(bad, "; ")) or "")
        end)
        shot("cs-states")
        -- Game-update V8.3.3 story 50 (GBBACK): a probe bar on the screen with back = { gameButton = "Create_3" } (the
        -- panel's CONFIRM). A real click on its BACK closes the CONFIGURE panel through the game's own confirm: Overlay_2
        -- shown and CONFIGURE (Button_216) and its ancestors drawn (story 46's blank screen). A real Escape is the game's
        -- own: core drops it with a debug line (read from UE4SS.log) and the fallback never runs. Then CONFIGURE again.
        local GB_ID = "gb50"
        local function drawn(w) local vis = v(w) and try(function() return w:GetVisibility() end) return vis == 0 or vis == 3 or vis == 4 end
        step("menu2: gb create", function()
            S.gbFallback = 0
            local ok, err = pcall(function()
                S.gbHandle = core().ui.hints.create{ id = GB_ID, items = {}, place = { host = HOST, container = "VerticalBox_1", at = "end" },
                    back = { gameButton = "Create_3", fallback = function() S.gbFallback = S.gbFallback + 1 end } }
            end)
            check(ok, "GBBACK the probe bar is created on the open screen%s", ok and "" or (": " .. firstLine(err)))
            return msAfter(2.0), 5
        end)
        local function gbBack()
            local want = core().ui.text.tagOf("#hint:" .. GB_ID .. ":back")
            for _, w in ipairs(FindAllOf("WBP_" .. CORE .. "Button_C") or {}) do
                if v(w) and try(function() return w.CoreTag:ToString() end) == want and drawn(w) then return w end
            end
            return nil
        end
        step("menu2: gb find", function()
            local w = gbBack()
            say("GBFIND the bar's BACK button %s (tag %s)", w and ("found, visibility " .. tostring(try(function() return w:GetVisibility() end))) or "not found", tostring(core().ui.text.tagOf("#hint:" .. GB_ID .. ":back")))
        end)
        clickOn("menu2 gb BACK", gbBack)
        step("menu2: gb settle", function() return msAfter(1.2), 4 end)
        step("menu2: gb check", function()
            local s = screen()
            local r = s and rootOf(s)
            local ov, cfg = r and findIn(r, "Overlay_2"), r and findIn(r, "Button_216")
            check(drawn(ov) and drawn(cfg) and S.gbFallback == 0,
                "GBBACK a click on the bar's BACK pressed Create_3: the screen draws in full (Overlay_2 %s, CONFIGURE %s), fallback runs %d",
                tostring(ov and try(function() return ov:GetVisibility() end)), tostring(cfg and try(function() return cfg:GetVisibility() end)), S.gbFallback)
        end)
        shot("cs-gbback")
        clickOn("menu2 gb CONFIGURE", function() return prop(screen(), "Button_216") end)
        step("menu2: gb reopened", function() return msAfter(2.5), 6 end)
        step("menu2: gb reopened check", function() local w = gbBack() say("GBFIND2 after CONFIGURE again the bar's BACK is %s", w and "drawn" or "not drawn") end)
        step("menu2: gb escape", function() return X.request("key ESCAPE"), 30, "key ESCAPE" end)
        step("menu2: gb escape settle", function()
            -- the game's own Escape may have closed the panel; the line in UE4SS.log (debug) names why core dropped it
            say("GBESC Escape sent on the CONFIGURE panel with the probe bar shown: the game's own Escape closes the panel first, so the UE4SS.log debug line reads 'game back dropped (createServer): its hint bar is not shown' (VM 2026-12-06); with the bar still drawn it reads 'its back is the game's own button'; fallback runs %d", S.gbFallback)
            check(S.gbFallback == 0, "GBESC core ran nothing for Escape (the fallback did not run)")
            pcall(function() core().ui.hints.remove(S.gbHandle) end)
            return msAfter(0.8), 3
        end)
        clickOn("menu2 gb CONFIGURE 2", function() return prop(screen(), "Button_216") end)
        step("menu2: gb reopened 2", function() return msAfter(1.0), 3 end)
        -- CONFIRM WORLD SETTINGS closes the panel (back to the outer screen), then Back
        clickOn("menu2 CONFIRM WORLD SETTINGS", function() return prop(screen(), "Create_3") end)
        step("menu2: panel closed", function() return msAfter(1.0), 3 end)
        clickOn("menu2 Back", function() return prop(screen(), "Back") end)
        step("cs: menu2 closed", function()
            return function() return count("closed") > S.closed2 end, 10, "menu2 closed"
        end)
        step("cs: menu2 closed check", function()
            local e = S.ev[#S.ev]
            check(e ~= nil and e.event == "closed" and e.path == S.opens[OPENS + 3] and not core().ui.game.isOpen(HOST),
                "CSMENU2 closed path=%s (opened %s)", tostring(e and e.path), tostring(S.opens[OPENS + 3]))
        end)
        -- UI design system story 8: Auto with an owner (a published host theme, as a mod's game tab bar publishes it): the
        -- open is styled; the owner leaves on that open: core restores every button and the box from its archetype.
        local OWNER_KEY = LOWER .. ".ui.hosttheme." .. HOST
        step("menu2: owner polar-night", function()
            S.themeWas = ModRef:GetSharedVariable(LOWER .. ".ui.theme")
            ModRef:SetSharedVariable(LOWER .. ".ui.theme", "auto")
            ModRef:SetSharedVariable(OWNER_KEY, "polar-night SkelTestOwner")
            S.closed3 = count("closed")
        end)
        openOnce("menu2", OPENS + 4)
        step("menu2: owner settle", function() return msAfter(1.5), 4 end)
        step("menu2: owner check", function()
            local s = screen()
            local r = s and rootOf(s)
            local bad = r and csLook(r, core().ui.theme.get("polar-night"), nil) or { "no screen" }
            check(#bad == 0, "CSBTNOWNER Auto with an owner on polar-night: the buttons and the box drawn as core's%s", #bad > 0 and (": " .. table.concat(bad, "; ")) or "")
            -- release 15 polish story 10: under Polar Night each text box shows core's frame only
            borderCheck("CSBOXFRAME", 0, "both text boxes' own thin borders are drawn as nothing under Polar Night (core's frame is the only one)")
        end)
        shot("s10-session-polar-night-owner")
        clickOn("menu2 CONFIGURE owner", function() return prop(screen(), "Button_216") end)
        step("menu2: owner configure settle", function() return msAfter(1.0), 3 end)
        step("menu2: preset inset check", function()
            insetCheck("CSBOXINSET", true, "Polar Night: the preset box's hint sits level with the typed text")
        end)
        shot("s10-preset-polar-night")
        step("menu2: owner leaves", function()
            ModRef:SetSharedVariable(OWNER_KEY, "")
            return msAfter(1.0), 3
        end)
        step("menu2: restore check", function()
            local s = screen()
            local r = s and rootOf(s)
            local bad = r and csGame(r) or { "no screen" }
            check(#bad == 0, "CSBTNRESTORE the owner left on the open: every button and the preset box back from its archetype (the worn strip, the labels' own colours)%s",
                #bad > 0 and (": " .. table.concat(bad, "; ")) or "")
            ModRef:SetSharedVariable(LOWER .. ".ui.theme", S.themeWas == nil and "auto" or S.themeWas)
            insetCheck("CSBOXINSETRESTORE", false, "the owner left: the preset box's hint back at the game's own inset")
            borderCheck("CSBOXRESTORE", 4, "the owner left: both text boxes' own thin borders are drawn again (RoundedBox)")
        end)
        shot("s10-preset-nightmare")
        clickOn("menu2 CONFIRM WORLD SETTINGS 2", function() return prop(screen(), "Create_3") end)
        step("menu2: panel closed 2", function() return msAfter(1.0), 3 end)
        clickOn("menu2 Back 2", function() return prop(screen(), "Back") end)
        step("cs: menu2 closed 2", function()
            return function() return count("closed") > S.closed3 end, 10, "menu2 closed 2"
        end)
        -- Game update V8.3.3 story 13: the game's own World Settings tab bar adopted (worldtabs.lua WT.steps: WTPLACED ... WTREMOVE)
        local wtb = X.worldTabs and X.worldTabs()
        if wtb then wtb.steps(S, { openOnce = openOnce, clickOn = clickOn, shot = shot, screen = screen, count = count, n = OPENS + 5 }) end
        step("cs: menu2 unwatch", function() pcall(core().ui.game.unwatch, S.tok) end)
    end

    -- Core story 46: a window over the create-server screen (screen.open{ over, returnTo }), on one open (the n-th) of
    -- the createserver scenario, VM at 1280x720. OVOPEN: opened over the screen with the stalker card as returnTo and
    -- one core checkbox, top and focused (shot cs-over). OVESC: Escape closes it (close); keyboard focus on the card,
    -- not on the hidden menu's DiscordButton_2; Enter toggles the card's Available, a second Enter restores it. OVBACK:
    -- the same with a real click on BACK. OVNONE: no returnTo, screen.close: the screen gets focus. OVPARENT: the
    -- screen's own Back (its click handler, called from Lua: the window's hit-testable backdrop covers the screen, so no
    -- pointer reaches the game's Back while a window is open) closes the window with reason parent within 2 s, and
    -- focus goes to the menu. The card is left as found. Only paths and values are kept between steps.
    local BACK_FN = "BndEvt__CreateServer_Back_K2Node_ComponentBoundEvent_2_OnButtonClickedEvent__DelegateSignature"
    local SCREEN_SHORT = "WBP_" .. CORE .. "Screen_C"
    function GS.overSteps(S, H)
        local W = { ev = {} }
        local function stalker()
            local s = H.screen()
            local arr = s and try(function() return s.EnemySlotButtons end)
            local n = arr and (try(function() return arr:GetArrayNum() end) or 0) or 0
            for i = 1, n do
                local c = try(function() return arr[i] end)
                if v(c) and try(function() return c.EnemyType end) == 0 then return c end
            end
            return nil
        end
        local function available() local c = stalker() return c and try(function() return c.Available end) end
        local function focusOn(w)
            return v(w) and (try(function() return w:HasKeyboardFocus() end) == true or try(function() return w:HasFocusedDescendants() end) == true)
        end
        local function discordFocused() return focusOn(prop(liveOf(MENU_SHORT), "DiscordButton_2")) end
        local function ui() return core().ui end
        local function stats() return require(LOWER .. ".ui.screen").stats() end -- diagnostic copy, not on core.ui
        local function returned() return stats().returned end
        local function lastEv() return W.ev[#W.ev] or {} end
        local function open(withReturn)
            local o = { id = "OV", over = HOST }
            if withReturn then o.returnTo = stalker() end
            local ok, h = pcall(ui().screen.open, o)
            if not ok then check(false, "OVOPEN screen.open over createServer raised: %s", firstLine(h)) return nil end
            W.h = h
            return h
        end
        local function closedWait(label, since)
            return function()
                for i = since + 1, #W.ev do if W.ev[i].event == "closed" and W.ev[i].id == "OV" then return true end end
                return false
            end, 5, label
        end
        -- Escape or BACK closed it: reason close, focus on the card (itself or its Button), not on the hidden menu.
        local function focusCheck(tag, reason)
            local c = stalker()
            local function kb(w) return tostring(v(w) and try(function() return w:HasKeyboardFocus() end)) end
            say("OVFOCUS %s card kb=%s Button_48 kb=%s screen desc=%s menu desc=%s", tag, kb(c), kb(prop(c, "Button_48")),
                tostring(focusOn(H.screen())), tostring(focusOn(liveOf(MENU_SHORT))))
            local e = lastEv()
            local r = returned()
            local onCard, onDiscord = focusOn(stalker()), discordFocused()
            check(e.event == "closed" and e.reason == reason and (r == "returnTo" or r == "returnTo-button") and onCard and not onDiscord
                and not ui().screen.isOpen(W.h),
                "%s closed reason=%s returned=%s card focused=%s DiscordButton_2 focused=%s", tag, tostring(e.reason), tostring(r), tostring(onCard), tostring(onDiscord))
        end

        H.openOnce("over", H.n)
        -- the enemy cards sit in the world settings (CONFIGURE), below the fold at 720p: a real click on CONFIGURE, then
        -- the stalker card scrolled into view (a card off screen can't take keyboard focus)
        H.clickOn("over CONFIGURE", function() return prop(H.screen(), "Button_216") end)
        step("over: configure settle", function() return msAfter(1.5), 4 end)
        step("over: card into view", function()
            local sb, c = prop(H.screen(), "ScrollBox_54"), stalker()
            local ok = sb ~= nil and c ~= nil and pcall(function() sb:ScrollWidgetIntoView(c, false, 0, 0) end)
            check(ok, "OVVIEW the stalker card scrolled into view (ScrollBox_54 %s, card %s)", tostring(sb ~= nil), tostring(c ~= nil))
            return msAfter(0.8), 3
        end)
        step("over: setup", function()
            W.tok = ui().screen.watch(function(_, info)
                W.ev[#W.ev + 1] = { event = info.event, id = info.id, reason = info.reason }
                say("OVEVENT %d %s id=%s reason=%s", #W.ev, tostring(info.event), tostring(info.id), tostring(info.reason))
            end)
            local c = stalker()
            W.cardPath, W.av0 = pathOf(c), available()
            check(c ~= nil and type(W.av0) == "boolean", "OVCARD the stalker card %s found (Available=%s)", tostring(W.cardPath), tostring(W.av0))
        end)
        -- The returnTo cases again with the screen open (only the returnTo check can fail now).
        step("over: cases", function() GS.overCases("over", true) end)
        step("over: open", function()
            local h = open(true)
            if not h then return end
            if not W.check then
                W.check = ui().checkbox.create{ id = "ov-check", place = { screen = h, corner = "top-left" }, onChange = function() end }
            end
            return msAfter(1.5), 4
        end)
        step("over: open check", function()
            local st = stats()
            local top = ui().screen.top()
            check(W.h ~= nil and ui().screen.isOpen(W.h) and top == W.h and st.focus == "ov-check" and liveOf(SCREEN_SHORT) ~= nil,
                "OVOPEN window OV over createServer open, top=%s, focus=%s", tostring(top and top.id), tostring(st.focus))
        end)
        H.shot("cs-over")
        step("over: escape", function() W.n0 = #W.ev return X.request("key ESCAPE"), 30, "key ESCAPE" end)
        step("over: escape closed", function() return closedWait("OV closed by Escape", W.n0) end)
        step("over: escape settle", function() return msAfter(0.6), 3 end)
        step("over: escape check", function() focusCheck("OVESC", "close") end)
        step("over: enter", function() W.avA = available() return X.request("key ENTER"), 30, "key ENTER" end)
        step("over: enter settle", function() return msAfter(0.8), 3 end)
        step("over: enter check", function()
            W.avB = available()
            check(type(W.avA) == "boolean" and W.avB == not W.avA and not discordFocused(),
                "OVENTER Enter on the focused card toggled its Available %s -> %s (DiscordButton_2 focused=%s)", tostring(W.avA), tostring(W.avB), tostring(discordFocused()))
        end)
        step("over: enter again", function() return X.request("key ENTER"), 30, "key ENTER" end)
        step("over: enter again settle", function() return msAfter(0.8), 3 end)
        step("over: enter again check", function()
            local av = available()
            check(av == W.av0, "OVRESTORE a second Enter restored the card's Available to %s (now %s)", tostring(W.av0), tostring(av))
        end)
        -- BACK: a real click on the window's BACK
        step("over: reopen for BACK", function()
            if not open(true) then return end
            return msAfter(1.2), 4
        end)
        H.clickOn("over BACK", function()
            local sw = liveOf(SCREEN_SHORT)
            local canvas = prop(sw, "Canvas")
            W.n0 = #W.ev
            return canvas and (X.taggedIn(canvas, "#close:OV")) or nil
        end)
        step("over: back closed", function() return closedWait("OV closed by BACK", W.n0) end)
        step("over: back settle", function() return msAfter(0.6), 3 end)
        step("over: back check", function() focusCheck("OVBACK", "close") end)
        -- No returnTo: screen.close gives the screen focus.
        step("over: none", function()
            if not open(false) then return end
            return msAfter(1.0), 3
        end)
        step("over: none close", function()
            local n0 = #W.ev
            pcall(ui().screen.close, W.h)
            local e = W.ev[#W.ev] or {}
            check(#W.ev == n0 + 1 and e.event == "closed" and e.reason == "api" and returned() == "screen" and not discordFocused(),
                "OVNONE screen.close without returnTo: reason=%s returned=%s DiscordButton_2 focused=%s", tostring(e.reason), tostring(returned()), tostring(discordFocused()))
        end)
        -- The screen's own Back with the window open: closed with reason parent, focus to the menu.
        step("over: parent open", function()
            if not open(true) then return end
            return msAfter(1.2), 4
        end)
        step("over: parent back", function()
            W.n0, W.closed0 = #W.ev, H.count("closed")
            local s = H.screen()
            local ok, err = pcall(function() s[BACK_FN](s) end)
            W.t0 = os.clock()
            check(ok, "OVBACKFN the screen's Back handler ran (%s)", ok and "ok" or firstLine(err))
            return function()
                for i = W.n0 + 1, #W.ev do if W.ev[i].event == "closed" and W.ev[i].id == "OV" then W.dt = os.clock() - W.t0 return true end end
                return false
            end, 5, "OV closed with the screen"
        end)
        step("over: parent screen closed", function() return function() return H.count("closed") > W.closed0 end, 5, "the screen's closed" end)
        step("over: parent check", function()
            local e = lastEv()
            check(e.event == "closed" and e.reason == "parent" and W.dt ~= nil and W.dt <= 2 and not ui().screen.isOpen(W.h) and returned() == "menu"
                and ui().game.isOpen(HOST) == false,
                "OVPARENT the screen's Back closed the window: reason=%s after %.2f s, isOpen=%s, returned=%s",
                tostring(e.reason), W.dt or -1, tostring(ui().screen.isOpen(W.h)), tostring(returned()))
            pcall(ui().screen.unwatch, W.tok)
        end)
    end

    -- Core story 32: the helpers gameinsert.lua shares (the same screen, the same clicks).
    GS.util = { try = try, v = v, prop = prop, pathOf = pathOf, fname = fname, str = str, msAfter = msAfter, liveOf = liveOf,
        center = center, rootOf = rootOf, firstLine = firstLine, BOX_NEXT = BOX_NEXT, BOX_PREV = BOX_PREV,
        CS_SHORT = CS_SHORT, MENU_SHORT = MENU_SHORT, START = START }

    return GS
end
