-- <Core>SkelTest's part for UI design system story 1 (themes and tokens), loaded by main.lua with dofile (main.lua is
-- at Lua's 200-locals limit). Takes main.lua's helpers and returns:
--   cases(phase)   the th-* bad-input cases: screen.open's theme (unknown, wrong types, a long string), style.theme
--                  (unknown, exclusive with look), ui.theme.get / names, and an invalid shared Theme setting (auto, one
--                  WARN); with phase "pieces" (the menu scenario, where windows open) also the window-open cases
--   steps()        the menu scenario's switch check: one window holding one element of each kind (text, button, tabs,
--                  hints, notice, slider, choice, textbox, checkbox, list) and the window's card opened with nucleus,
--                  every element's read-back font size, text colour and background logged (THEMESW; review loop 1:
--                  every field judged, the slider's and text box's typed-text tint too), closed, reopened with nightmare, logged
--                  again; then the player's Theme setting nucleus (core's own setting, through core.settings.setFor) and
--                  the window opened asking for nightmare (THEMEFORCED nucleus), the setting put back to auto; then
--                  THEMESWITCH: every kind's values changed and match its theme's tokens. Shots th-nucleus, th-nightmare.
-- Never keeps a UObject across steps: widgets are found again through their elements each time.
return function(X)
    local TH = {}
    local case, E, step, check, say, CORE = X.case, X.E, X.step, X.check, X.say, X.CORE
    local function core() return X.core() end
    local request = X.request
    local LOW = CORE:lower()
    local function f(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
    local function mod(name) return require(LOW .. ".ui." .. name) end
    local function try(fn) local ok, r = pcall(fn) if ok then return r end return nil end
    local function msAfter(sec) local t = os.clock() + sec return function() return os.clock() >= t end end
    local KEY = LOW .. ".ui.theme"

    -- ---------------------------------------------------------------- bad input
    function TH.cases(phase)
        local P = phase .. "."
        step(phase .. ": theme cases", function()
            local UI = core().ui
            local SO, TX, TG = LOW .. ".ui.screen.open: ", LOW .. ".ui.text: ", LOW .. ".ui.theme.get: "
            local MUST = "theme must be one of nightmare, nucleus, got "
            case(P .. "th-open-unknown", "screen.open{ theme = 'dark' }", f(UI.screen.open, { id = "thx", theme = "dark" }), E.err(SO .. MUST .. "'dark'"))
            case(P .. "th-open-num", "screen.open{ theme = 5 }", f(UI.screen.open, { id = "thx", theme = 5 }), E.err(SO .. MUST .. "5"))
            case(P .. "th-open-table", "screen.open{ theme = {} }", f(UI.screen.open, { id = "thx", theme = {} }), E.err(SO .. MUST .. "table"))
            case(P .. "th-open-bool", "screen.open{ theme = true }", f(UI.screen.open, { id = "thx", theme = true }), E.err(SO .. MUST .. "boolean"))
            case(P .. "th-open-long", "screen.open{ theme = 300 characters }", f(UI.screen.open, { id = "thx", theme = ("x"):rep(300) }),
                E.err(SO .. MUST .. "'" .. ("x"):rep(32) .. "'..."))
            case(P .. "th-style-unknown", "text.create{ style = { theme = 'dark' } }", f(UI.text.create, { id = "thx", style = { theme = "dark" } }), E.err(TX .. MUST .. "'dark'"))
            case(P .. "th-style-num", "text.create{ style = { theme = 5 } }", f(UI.text.create, { id = "thx", style = { theme = 5 } }), E.err(TX .. MUST .. "5"))
            case(P .. "th-style-long", "text.create{ style = { theme = 300 characters } }", f(UI.text.create, { id = "thx", style = { theme = ("y"):rep(300) } }),
                E.err(TX .. MUST .. "'" .. ("y"):rep(32) .. "'..."))
            case(P .. "th-style-both", "text.create{ style = { theme = 'nightmare', look = 'plain' } }",
                f(UI.text.create, { id = "thx", style = { theme = "nightmare", look = "plain" } }), E.err(TX .. "style.theme and style.look are exclusive"))
            case(P .. "th-none-made", "text.create{ id = 'thx' } after the refused creates [the id is free]", function()
                local h = UI.text.create{ id = "thx", text = "x" }
                UI.text.remove(h)
                return true
            end, E.ret("true", function(r) return r[1] == true end))
            case(P .. "th-get-nil", "theme.get(nil)", f(UI.theme.get, nil), E.err(TG .. "name must be one of nightmare, nucleus, got nil"))
            case(P .. "th-get-num", "theme.get(7)", f(UI.theme.get, 7), E.err(TG .. "name must be one of nightmare, nucleus, got 7"))
            case(P .. "th-get-x", "theme.get('x')", f(UI.theme.get, "x"), E.err(TG .. "name must be one of nightmare, nucleus, got 'x'"))
            case(P .. "th-get-two", "theme.get('nucleus', 1)", f(UI.theme.get, "nucleus", 1), E.err(TG .. "expected 1 argument (name), got 2"))
            case(P .. "th-names-arg", "theme.names(1)", f(UI.theme.names, 1), E.err(LOW .. ".ui.theme.names: expected 0 arguments, got 1"))
            case(P .. "th-get-copy", "theme.get('nucleus'): a deep copy", function()
                local a = UI.theme.get("nucleus")
                a.color.accent.r = 0
                return UI.theme.get("nucleus").color.accent.r
            end, E.ret("the accent unchanged", function(r) return type(r[1]) == "number" and math.abs(r[1] - 0.6308) < 0.001 end))
            case(P .. "th-names", "theme.names()", f(UI.theme.names), E.ret("{ nightmare, nucleus }", function(r) return type(r[1]) == "table" and r[1][1] == "nightmare" and r[1][2] == "nucleus" end))
            -- a bad stored setting (here: the shared variable core publishes) is auto, with one WARN
            case(P .. "th-setting-bad", "the shared Theme setting 'dark' [auto, one WARN]", function()
                local prev = ModRef:GetSharedVariable(KEY)
                ModRef:SetSharedVariable(KEY, "dark")
                local okP, got = pcall(mod("common").playerTheme)
                ModRef:SetSharedVariable(KEY, type(prev) == "string" and prev or "auto")
                return okP, got
            end, E.ret("true, nil (auto)", function(r) return r[1] == true and r[2] == nil end))
            -- (a string only: the pinned UE4SS stops the game when a shared variable changes type, seen in the VM)
            case(P .. "th-setting-long", "the shared Theme setting, 300 characters [auto]", function()
                local prev = ModRef:GetSharedVariable(KEY)
                ModRef:SetSharedVariable(KEY, ("z"):rep(300))
                local okP, got = pcall(mod("common").playerTheme)
                ModRef:SetSharedVariable(KEY, type(prev) == "string" and prev or "auto")
                return okP, got
            end, E.ret("true, nil (auto)", function(r) return r[1] == true and r[2] == nil end))
            case(P .. "th-has", "core.has(ui.theme, ui.screen.theme, ui.style.theme)", function()
                local c = core()
                return c.has("ui.theme") and c.has("ui.screen.theme") and c.has("ui.style.theme")
            end, E.ret("true", function(r) return r[1] == true end))
        end)
    end

    -- off the game thread (inside main.lua's LoopAsync block)
    function TH.offThread(P)
        local UI = core().ui
        case(P .. "off-th-get", "theme.get('nucleus') [off thread]", f(UI.theme.get, "nucleus"), E.err(LOW .. ".ui.theme.get called off the game thread"))
        case(P .. "off-th-names", "theme.names() [off thread]", f(UI.theme.names), E.err(LOW .. ".ui.theme.names called off the game thread"))
    end

    -- ---------------------------------------------------------------- the switch check (menu scenario)
    local S = { runs = {} }
    local KINDS = { "text", "button", "tabs", "hints", "notice", "slider", "choice", "textbox", "checkbox", "list", "card" }
    local function el(id) return mod("common").els[id] end
    local function widget(id)
        local e = el(id)
        return e and try(function() return mod("text")._liveWidget(e) end) or nil
    end
    -- The live widgets of a tab and of a window's first hint, through core's own records (a tag search could find a
    -- closed window's widget the collector hasn't taken yet: the VM's first run read those).
    local function liveTab(barId, tabId)
        local e = el(barId)
        local it = e and mod("tabs").itemOf(e, tabId)
        return it and it.ref and try(function() return mod("common").deref(it.ref) end) or nil
    end
    local function liveHint(winId)
        local rec = mod("common").windows[winId]
        local w = rec and rec.ref and try(function() return mod("common").deref(rec.ref) end)
        return w and try(function() return w.HintLeft:GetChildAt(0) end) or nil
    end
    local function col(c) return c and { r = c.R or c.r, g = c.G or c.g, b = c.B or c.b, a = c.A or c.a } or nil end
    local function fmt(c) return c and string.format("%.3f,%.3f,%.3f,%.2f", c.r or -1, c.g or -1, c.b or -1, c.a or -1) or "?" end
    -- reads a value through the first path that answers: { fn, ... } -> value, source index
    local function first(list)
        for i, fn in ipairs(list) do
            local v = try(fn)
            if v ~= nil then return v, i end
        end
        return nil, 0
    end
    -- What one kind shows now: font size, text colour, background (each read from the widget; "lua" when only core's
    -- own record could tell), and what its theme's tokens say it should be.
    local function readKind(kind, th)
        local T = core().ui.theme.get(th)
        local r = { kind = kind, src = "widget" }
        local function fontOf(t) return t and (t.Font and t.Font.Size) end
        local function textCol(t) return t and col(t.ColorAndOpacity and t.ColorAndOpacity.SpecifiedColor) end
        if kind == "text" then
            local w = widget("th.text")
            r.size, r.color, r.bg = try(function() return fontOf(w.Text) end), try(function() return textCol(w.Text) end), try(function() return col(w.Background.BrushColor) end)
            r.want = { size = T.type.body.size, color = T.type.body.color, bg = T.background.dim }
        elseif kind == "button" then
            local w = widget("th.button")
            r.size, r.color = try(function() return fontOf(w.Label) end), try(function() return textCol(w.Label) end)
            r.bg = first({ function() return col(w.Btn.WidgetStyle.Normal.TintColor.SpecifiedColor) end, function() return col(w.Btn.BackgroundColor) end })
            r.want = { size = T.type.button.size, color = T.type.button.color } -- its face (a brush in its style) is logged, not judged
        elseif kind == "tabs" then
            local w = liveTab("th.tabs", "a")
            r.size, r.color, r.bg = try(function() return fontOf(w.Label) end), try(function() return textCol(w.Label) end), try(function() return col(w.Plate.BrushColor) end)
            r.want = { size = T.tabs.font.size, color = T.tabs.selected, bg = T.tabs.plate }
        elseif kind == "hints" then
            local w = liveHint("th")
            r.size, r.color = try(function() return fontOf(w.Label) end), try(function() return textCol(w.Label) end)
            r.want = { size = T.hints.font.size, color = T.hints.ink }
        elseif kind == "notice" then
            local w = widget("th.notice")
            r.size, r.color, r.bg = try(function() return fontOf(w.Text) end), try(function() return textCol(w.Text) end), try(function() return col(w.Background.BrushColor) end)
            r.want = { size = T.notice.font.size, color = T.notice.levels.info.ink, bg = T.notice.levels.info.bg }
        elseif kind == "slider" or kind == "textbox" then
            local w = widget("th." .. kind)
            r.size = try(function() return w.Box.WidgetStyle.Font.Size end)
            r.color = try(function() return col(w.Background.ContentColorAndOpacity) end) -- the tint over the generated colour
            r.bg = try(function() return col(w.Background.BrushColor) end)
            -- the typed text's tint: a flat theme's value colour over the generator's boxText (text.lua X._boxTint); the
            -- game look the generator's own (white)
            local base = mod("theme").coreGen.boxText
            local c = T.controlText
            r.want = { size = T.controlFont.size, bg = T.flat and T.plainControl or nil,
                color = T.flat and { r = c.r / base.r, g = c.g / base.g, b = c.b / base.b, a = c.a } or { r = 1, g = 1, b = 1, a = 1 } }
        elseif kind == "choice" then
            local w = widget("th.choice")
            r.size, r.color, r.bg = try(function() return fontOf(w.Value) end), try(function() return textCol(w.Value) end), try(function() return col(w.Background.BrushColor) end)
            r.want = { size = T.controlFont.size, color = T.controlFont.color, bg = T.flat and T.plainControl or nil }
        elseif kind == "checkbox" then
            local w = widget("th.checkbox")
            r.size = try(function() return w.Box.WidthOverride end)
            r.color = try(function() return col(w.Icon.ColorAndOpacity) end)
            r.want = { size = T.checkboxSize, color = T.checkboxTints.off }
        elseif kind == "list" then
            local w = widget("th.list")
            local t = widget("th.list.t")
            r.size, r.color = try(function() return fontOf(t.Text) end), try(function() return textCol(t.Text) end)
            r.bg = try(function() return col(w.Background.BrushColor) end)
            r.want = { size = T.type.body.size, color = T.type.body.color, bg = T.background.dim }
        elseif kind == "card" then
            -- review loop 1: the window's card (screen.lua styleCard: the theme's window background)
            local rec = mod("common").windows["th"]
            local w = rec and rec.ref and try(function() return mod("common").deref(rec.ref) end)
            r.bg = try(function() return col(w.Card.BrushColor) end)
            r.want = { bg = T.window.background }
        end
        return r
    end
    local function near(a, b) return a and b and math.abs(a - b) < 0.01 end
    -- colours: r, g, b within 0.01 and the alpha within 0.02 (the card's 0.92 and 1 differ only there)
    local function colNear(a, b)
        return a and b and near(a.r, b.r) and near(a.g, b.g) and near(a.b, b.b)
            and (type(a.a) ~= "number" or type(b.a) ~= "number" or math.abs(a.a - b.a) < 0.02)
    end
    -- Whether a read matches its tokens. Review loop 1: every field the kind has tokens for is judged, and a token
    -- whose value the widget didn't answer counts against it (a read is the proof); at least one must be read.
    local function matches(r)
        local n, good = 0, true
        for _, k in ipairs({ "size", "color", "bg" }) do
            local want = r.want[k]
            if want ~= nil then
                if r[k] == nil then good = false
                else
                    n = n + 1
                    if k == "size" then good = good and near(r[k], want) else good = good and colNear(r[k], want) end
                end
            end
        end
        return n > 0 and good, n
    end
    local function differs(a, b)
        if a.size and b.size and not near(a.size, b.size) then return true end
        if a.color and b.color and not colNear(a.color, b.color) then return true end
        if a.bg and b.bg and not colNear(a.bg, b.bg) then return true end
        return false
    end

    local function build(theme)
        local ui = core().ui
        local W = ui.screen.open{ id = "th", size = { w = 1100, h = 620 }, theme = theme }
        local fn = function() end
        local h = {}
        h.tabs = ui.tabs.create{ id = "th.tabs", place = { screen = W, corner = "top-left" }, tabs = { { id = "a", label = "ONE" }, { id = "b", label = "TWO" } },
            selected = "a", onSelect = fn }
        h.text = ui.text.create{ id = "th.text", text = "BODY TEXT", place = { screen = W, absolute = { anchor = "top-left", x = 0, y = 70 } }, style = { background = "dim" } }
        h.button = ui.button.create{ id = "th.button", label = "BUTTON", place = { screen = W, absolute = { anchor = "top-left", x = 0, y = 120 } }, onClick = fn }
        h.notice = ui.notice.create{ id = "th.notice", place = { screen = W, absolute = { anchor = "top-left", x = 0, y = 180 } }, level = "info", text = "A NOTICE", width = 600 }
        h.slider = ui.slider.create{ id = "th.slider", min = 0, max = 10, step = 1, value = 5, defaultValue = 5, place = { screen = W, absolute = { anchor = "top-left", x = 0, y = 240 } }, onChange = fn }
        h.choice = ui.choice.create{ id = "th.choice", options = { "LOW", "HIGH" }, selected = 1, place = { screen = W, absolute = { anchor = "top-left", x = 0, y = 300 } }, onChange = fn }
        h.textbox = ui.textbox.create{ id = "th.textbox", text = "TYPED", place = { screen = W, absolute = { anchor = "top-left", x = 0, y = 360 } } }
        h.checkbox = ui.checkbox.create{ id = "th.checkbox", place = { screen = W, absolute = { anchor = "top-left", x = 0, y = 420 } }, onChange = fn }
        h.list = ui.list.create{ id = "th.list", place = { screen = W, absolute = { anchor = "top-left", x = 620, y = 70 } }, size = { 400, 200 } }
        local R = ui.row.create{ id = "th.list.r", place = { list = h.list } }
        ui.text.create{ id = "th.list.t", text = "A ROW", place = { row = R, fill = 1 } }
        h.hints = ui.hints.create{ id = "th.hints", place = { screen = W }, items = { { key = "a", label = "SELECT" } } }
        S.h = h
        return W
    end
    local function logRun(label, theme)
        local run = {}
        for _, k in ipairs(KINDS) do
            local r = readKind(k, theme)
            local good, n = matches(r)
            run[k] = r
            r.good = good
            say("THEMESW %s %s size=%s color=%s bg=%s read=%d match=%s", label, k, tostring(r.size), fmt(r.color), fmt(r.bg), n, tostring(good))
        end
        S.runs[label] = run
    end
    -- Removes what build made (a list removes its row and text with it), then closes the window.
    local function closeAll()
        local ui = core().ui
        for k, h in pairs(S.h or {}) do pcall(ui[k].remove, h) end
        S.h = nil
        if S.W then pcall(ui.screen.close, S.W) end
        S.W = nil
    end

    function TH.steps()
        -- review loop 2: core published its Theme setting at start (main.lua publishTheme): before any case or setFor
        -- here, the shared variable equals core's described value (its stored value, else the default)
        step("themes: published", function()
            local shared = ModRef:GetSharedVariable(KEY)
            local okD, d = pcall(core().settings.describe, CORE)
            local want = nil
            if okD and type(d) == "table" and type(d.settings) == "table" then
                for _, st in ipairs(d.settings) do
                    if st.key == "theme" then want = st.value == nil and st.default or st.value end
                end
            end
            check(type(shared) == "string" and shared == want, "THEMEPUBLISHED the shared Theme setting %s equals core's described value %s",
                tostring(shared), tostring(want))
        end)
        TH.cases("pieces")
        step("themes: open nucleus", function()
            S.W = build("nucleus")
            return msAfter(1.5), 4
        end)
        step("themes: read nucleus", function() logRun("nucleus", "nucleus") end)
        step("themes: shot nucleus", function() return request("shot th-nucleus"), 30, "screenshot th-nucleus" end)
        step("themes: reopen nightmare", function()
            core().ui.screen.close(S.W)
            S.W = core().ui.screen.open{ id = "th", size = { w = 1100, h = 620 }, theme = "nightmare" }
            return msAfter(1.5), 4
        end)
        step("themes: read nightmare", function() logRun("nightmare", "nightmare") end)
        step("themes: shot nightmare", function() return request("shot th-nightmare"), 30, "screenshot th-nightmare" end)
        -- the player's Theme setting: nucleus, through core's own settings (core publishes it), then a window asking for
        -- nightmare opens as nucleus; put back to auto
        step("themes: setting nucleus", function()
            core().ui.screen.close(S.W)
            local ok, err = pcall(core().settings.setFor, CORE, "theme", "nucleus")
            S.setOk = ok and err ~= false
            if not S.setOk then say("THEMESET setFor failed (%s); the shared variable instead", tostring(err)) ModRef:SetSharedVariable(KEY, "nucleus") end
            return msAfter(0.5), 3
        end)
        step("themes: open forced", function()
            S.W = core().ui.screen.open{ id = "th", size = { w = 1100, h = 620 }, theme = "nightmare" }
            return msAfter(1.5), 4
        end)
        step("themes: read forced", function()
            local rec = mod("common").windows["th"]
            local name = mod("text")._themeOf(el("th.text")).name
            check(rec and rec.forcedTheme == "nucleus" and name == "nucleus" and ModRef:GetSharedVariable(KEY) == "nucleus",
                "THEMEFORCED %s (asked nightmare; setting %s, via %s)", tostring(name), tostring(ModRef:GetSharedVariable(KEY)), S.setOk and "settings" or "shared variable")
            logRun("forced", "nucleus")
            -- changed while open: the window keeps its look
            if S.setOk then pcall(core().settings.setFor, CORE, "theme", "auto") else ModRef:SetSharedVariable(KEY, "auto") end
            return msAfter(0.5), 3
        end)
        step("themes: setting back", function()
            local name = mod("text")._themeOf(el("th.text")).name
            check(name == "nucleus" and ModRef:GetSharedVariable(KEY) == "auto", "THEMEKEEP the open window keeps nucleus; the setting is auto again (%s)", tostring(ModRef:GetSharedVariable(KEY)))
            closeAll()
            -- the switch: every kind changed between the runs and matches its theme's tokens
            local bad = {}
            for _, k in ipairs(KINDS) do
                local a, b, fo = S.runs.nucleus and S.runs.nucleus[k], S.runs.nightmare and S.runs.nightmare[k], S.runs.forced and S.runs.forced[k]
                if not (a and b and a.good and b.good and differs(a, b) and fo and fo.good) then bad[#bad + 1] = k end
            end
            check(#bad == 0, "THEMESWITCH every kind changed and matches its theme's tokens (%d kinds)%s", #KINDS, #bad > 0 and (": not " .. table.concat(bad, ", ")) or "")
            return msAfter(0.8), 3
        end)
    end

    return TH
end
