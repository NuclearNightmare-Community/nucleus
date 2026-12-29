-- <Core>SkelTest's part for UI design system story 1 (themes and tokens), loaded by main.lua with dofile (main.lua is
-- at Lua's 200-locals limit). Takes main.lua's helpers and returns:
--   cases(phase)   the th-* bad-input cases: screen.open's theme (unknown, wrong types, a long string), style.theme
--                  (unknown, exclusive with look), ui.theme.get / names, and an invalid shared Theme setting (auto, one
--                  WARN); with phase "pieces" (the menu scenario, where windows open) also the window-open cases
--   steps()        the menu scenario's switch check: one window holding one element of each kind (text, button, tabs,
--                  hints, notice, slider, choice, textbox, checkbox, list) and the window's card opened with polar-night,
--                  every element's read-back font size, text colour and background logged (THEMESW; review loop 1:
--                  every field judged, the slider's and text box's typed-text tint too), closed, reopened with nightmare, logged
--                  again; then the player's Theme setting polar-night (core's own setting, through core.settings.setFor) and
--                  the window opened asking for nightmare (THEMEFORCED polar-night), the setting put back to auto; then
--                  THEMESWITCH: every kind's values changed and match its theme's tokens. Shots th-polar-night, th-nightmare.
--                  UI design system story 8: then a states window per theme (standard and primary buttons normal,
--                  key-focused and disabled; text boxes empty, typed and focused, selected (its style), disabled), each
--                  style read back against the theme's buttonStyle and textboxStyle: BTNLOOK <theme>, BOXLOOK <theme>.
--                  Shots th-states-<theme> (the button focused) and th-states-<theme>-box (the typed box focused).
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
            local MUST = "theme must be one of nightmare, polar-night, got "
            case(P .. "th-open-unknown", "screen.open{ theme = 'dark' }", f(UI.screen.open, { id = "thx", theme = "dark" }), E.err(SO .. MUST .. "'dark'"))
            -- design language v1 story 1: the old id nucleus is an unknown theme like any other (no alias)
            case(P .. "th-open-nucleus", "screen.open{ theme = 'nucleus' } [the retired id]", f(UI.screen.open, { id = "thx", theme = "nucleus" }), E.err(SO .. MUST .. "'nucleus'"))
            case(P .. "th-style-nucleus", "text.create{ style = { theme = 'nucleus' } } [the retired id]", f(UI.text.create, { id = "thx", style = { theme = "nucleus" } }), E.err(TX .. MUST .. "'nucleus'"))
            case(P .. "th-get-nucleus", "theme.get('nucleus') [the retired id]", f(UI.theme.get, "nucleus"), E.err(TG .. "name must be one of nightmare, polar-night, got 'nucleus'"))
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
            case(P .. "th-get-nil", "theme.get(nil)", f(UI.theme.get, nil), E.err(TG .. "name must be one of nightmare, polar-night, got nil"))
            case(P .. "th-get-num", "theme.get(7)", f(UI.theme.get, 7), E.err(TG .. "name must be one of nightmare, polar-night, got 7"))
            case(P .. "th-get-x", "theme.get('x')", f(UI.theme.get, "x"), E.err(TG .. "name must be one of nightmare, polar-night, got 'x'"))
            case(P .. "th-get-two", "theme.get('polar-night', 1)", f(UI.theme.get, "polar-night", 1), E.err(TG .. "expected 1 argument (name), got 2"))
            case(P .. "th-names-arg", "theme.names(1)", f(UI.theme.names, 1), E.err(LOW .. ".ui.theme.names: expected 0 arguments, got 1"))
            case(P .. "th-get-copy", "theme.get('polar-night'): a deep copy", function()
                local a = UI.theme.get("polar-night")
                local before = a.color.accent.r -- the accent from core's theme, never a literal
                a.color.accent.r = 0
                return UI.theme.get("polar-night").color.accent.r == before and before > 0
            end, E.ret("the accent unchanged", function(r) return r[1] == true end))
            case(P .. "th-names", "theme.names()", f(UI.theme.names), E.ret("{ nightmare, polar-night }", function(r) return type(r[1]) == "table" and r[1][1] == "nightmare" and r[1][2] == "polar-night" end))
            -- a bad stored setting (here: the shared variable core publishes) is auto, with one WARN
            case(P .. "th-setting-bad", "the shared Theme setting 'dark' [auto, one WARN]", function()
                local prev = ModRef:GetSharedVariable(KEY)
                ModRef:SetSharedVariable(KEY, "dark")
                local okP, got = pcall(mod("common").playerTheme)
                ModRef:SetSharedVariable(KEY, type(prev) == "string" and prev or "auto")
                return okP, got
            end, E.ret("true, nil (auto)", function(r) return r[1] == true and r[2] == nil end))
            -- (a string only: the pinned UE4SS stops the game when a shared variable changes type, seen in the VM)
            case(P .. "th-setting-nucleus", "the shared Theme setting 'nucleus' [the retired id: auto, one WARN]", function()
                local prev = ModRef:GetSharedVariable(KEY)
                ModRef:SetSharedVariable(KEY, "nucleus")
                -- the WARN is once per key and 'dark' above used it: free it for this case, once per run (a second phase is silent, as 'dark' is)
                if not TH.nucleusWarn then mod("common").forgetWarning("theme setting") TH.nucleusWarn = true end
                local okP, got = pcall(mod("common").playerTheme)
                ModRef:SetSharedVariable(KEY, type(prev) == "string" and prev or "auto")
                return okP, got
            end, E.ret("true, nil (auto)", function(r) return r[1] == true and r[2] == nil end))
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
        case(P .. "off-th-get", "theme.get('polar-night') [off thread]", f(UI.theme.get, "polar-night"), E.err(LOW .. ".ui.theme.get called off the game thread"))
        case(P .. "off-th-names", "theme.names() [off thread]", f(UI.theme.names), E.err(LOW .. ".ui.theme.names called off the game thread"))
    end

    -- ---------------------------------------------------------------- the switch check (menu scenario)
    local S = { runs = {} }
    local KINDS = { "text", "button", "tabs", "hints", "notice", "slider", "choice", "textbox", "checkbox", "list", "card",
        "dropdown", "filterline", "badge", "progress", "spinner" } -- UI design system story 9: the five placed new kinds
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
    local function num(x) return type(x) == "number" and x or -1 end -- a struct that isn't a colour reads as TrivialObject members (story 45)
    local function fmt(c) return c and string.format("%.3f,%.3f,%.3f,%.2f", num(c.r), num(c.g), num(c.b), num(c.a)) or "?" end
    -- reads a value through the first path that answers: { fn, ... } -> value, source index
    local function first(list)
        for i, fn in ipairs(list) do
            local v = try(fn)
            if v ~= nil then return v, i end
        end
        return nil, 0
    end
    -- Game-update V8.3.3 story 19: a choice is drawn as a drop-down (WBP_<Core>Dropdown: Value, Btn) in a polar-night window
    -- (UI design system story 15) and as the real choice (Background, Prev, Next, Value) in a nightmare one: read what is drawn.
    local function isDropdown(w) return w ~= nil and try(function() return w:GetFullName():find("Dropdown", 1, true) ~= nil end) == true end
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
            -- UI design system story 8: a label in the foreground rule (2) is coloured by its button's style
            if try(function() return w.Label.ColorAndOpacity.ColorUseRule end) == 2 then
                r.color = try(function() return col(w.Btn.WidgetStyle.NormalForeground.SpecifiedColor) end)
            end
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
            if kind == "textbox" and T.controlFrames then
                -- UI design system story 8: a framed box: its text in its style's own colour (the tint white), its frame
                -- the brush's outline (no fill)
                r.color = try(function() return col(w.Box.WidgetStyle.ColorAndOpacity.SpecifiedColor) end)
                r.bg = try(function() return col(w.Background.Background.OutlineSettings.Color.SpecifiedColor) end)
                r.want = { size = T.controlFont.size, color = T.textboxStyle.text, bg = T.textboxStyle.frame.outline }
            end
        elseif kind == "choice" then
            local w = widget("th.choice")
            r.size, r.color = try(function() return fontOf(w.Value) end), try(function() return textCol(w.Value) end)
            if isDropdown(w) then
                -- the drop-down's value role and its face, as the dropdown kind reads them
                r.drawn = "dropdown"
                r.bg = try(function() return col(w.Btn.WidgetStyle.Normal.TintColor.SpecifiedColor) end)
                r.want = { size = T.dropdown.value.size, color = T.dropdown.value.color, bg = T.buttonStyle.standard.normal.face }
            else
                r.drawn = "choice"
                r.bg = try(function() return col(w.Background.BrushColor) end)
                r.want = { size = T.controlFont.size, color = T.controlFont.color, bg = T.flat and T.plainControl or nil }
            end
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
        elseif kind == "dropdown" then
            -- UI design system story 9: the closed drop-down's value (its role) and its face (the standard button's normal
            -- state: polar-night the flat surface, nightmare the strip's white at 0.72)
            local w = widget("th.dropdown")
            r.size, r.color = try(function() return fontOf(w.Value) end), try(function() return textCol(w.Value) end)
            r.bg = try(function() return col(w.Btn.WidgetStyle.Normal.TintColor.SpecifiedColor) end)
            r.want = { size = T.dropdown.value.size, color = T.dropdown.value.color, bg = T.buttonStyle.standard.normal.face }
        elseif kind == "filterline" then
            local w = widget("th.filterline")
            r.size, r.color = try(function() return fontOf(w.Pre) end), try(function() return textCol(w.Pre) end)
            r.bg = try(function() return col(w.Plate0.Background.TintColor.SpecifiedColor) end)
            r.want = { size = T.filterline.font.size, color = T.filterline.font.color, bg = T.filterline.plate.fill }
        elseif kind == "badge" then
            local w = widget("th.badge")
            r.size, r.color = try(function() return fontOf(w.Text) end), try(function() return textCol(w.Text) end)
            r.bg = try(function() return col(w.Background.Background.OutlineSettings.Color.SpecifiedColor) end)
            local lv = T.badge.levels.warn
            r.want = { size = T.badge.font.size, color = lv.ink, bg = lv.border }
        elseif kind == "progress" then
            local w = widget("th.progress")
            r.size = try(function() return w.Frame.HeightOverride end)
            r.color = try(function() return col(w.Bar.WidgetStyle.FillImage.TintColor.SpecifiedColor) end)
            r.bg = try(function() return col(w.Bar.WidgetStyle.BackgroundImage.TintColor.SpecifiedColor) end)
            r.want = { size = T.progress.height, color = T.progress.fill, bg = T.progress.track }
        elseif kind == "spinner" then
            local w = widget("th.spinner")
            r.size = try(function() return w.Throbber.NumberOfPieces end)
            r.color = try(function() return col(w.Throbber.Image.TintColor.SpecifiedColor) end)
            r.want = { size = T.spinner.pieces, color = T.spinner.tint }
        elseif kind == "card" then
            -- review loop 1: the window's card (screen.lua styleCard: the theme's window background); UI design system
            -- story 2: a theme with window.material draws that material in its tint (nightmare: the worn panel, white)
            local rec = mod("common").windows["th"]
            local w = rec and rec.ref and try(function() return mod("common").deref(rec.ref) end)
            r.bg = try(function() return col(w.Card.BrushColor) end)
            r.want = { bg = T.window.material.on and T.window.material.tint or T.window.background }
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

    -- UI design system story 2 (CAP-7): what the open window's fidelity looks are, read from the widgets: the list's
    -- scrollbar thickness and normal thumb tint, the card brush's resource and draw type, a button's and a row's brush
    -- draw type and margin, the choice's arrow resources and the left arrow's visibility (the choice is on its first
    -- option), and the pressed sound of the button, an arrow and a tab. Logged as FIDELITY <label>, then judged against
    -- the theme's tokens: OK FIDELITY <theme> (check).
    local DRAW = { [0] = "NoDrawType", [1] = "Box", [2] = "Border", [3] = "Image", [4] = "RoundedBox" }
    local VIS = { [0] = "Visible", [1] = "Collapsed", [2] = "Hidden", [3] = "HitTestInvisible", [4] = "SelfHitTestInvisible" }
    -- An object's short name, "none" for an empty reference. GetFullName (UE4SS answers nil for a null object), never
    -- GetFName: the pinned UE4SS reads through a null object there and the game crashes (the first VM run, 2026-11-25).
    local function nameOf(o)
        if o == nil then return "none" end
        local n = try(function() return o:GetFullName() end)
        if type(n) ~= "string" then return "none" end
        return n:match("[%.:]([^%.:%s]+)$") or "none"
    end
    local function fidelity(label, th)
        local T = core().ui.theme.get(th)
        local rec = mod("common").windows["th"]
        local sw = rec and rec.ref and try(function() return mod("common").deref(rec.ref) end)
        local lw, bw, rw, cw = widget("th.list"), widget("th.button"), widget("th.list.r"), widget("th.choice")
        local tw = liveTab("th.tabs", "a")
        local f = {
            thick = try(function() return lw.Scroll.ScrollbarThickness.X end),
            thumb = try(function() return col(lw.Scroll.WidgetBarStyle.NormalThumbImage.TintColor.SpecifiedColor) end),
            card = nameOf(try(function() return sw.Card.Background.ResourceObject end)),
            cardDraw = DRAW[try(function() return sw.Card.Background.DrawAs end) or -1] or "?",
            btnDraw = DRAW[try(function() return bw.Btn.WidgetStyle.Normal.DrawAs end) or -1] or "?",
            btnMargin = try(function() return bw.Btn.WidgetStyle.Normal.Margin.Left end),
            rowDraw = DRAW[try(function() return rw.Background.Background.DrawAs end) or -1] or "?",
            rowMargin = try(function() return rw.Background.Background.Margin.Left end),
            dd = isDropdown(cw),
            left = nameOf(try(function() return cw.Prev.WidgetStyle.Normal.ResourceObject end)),
            right = nameOf(try(function() return cw.Next.WidgetStyle.Normal.ResourceObject end)),
            leftVis = VIS[try(function() return cw.Prev:GetVisibility() end) or -1] or "?",
            sndButton = nameOf(try(function() return bw.Btn.WidgetStyle.PressedSlateSound.ResourceObject end)),
            sndArrow = nameOf(try(function() return (isDropdown(cw) and cw.Btn or cw.Next).WidgetStyle.PressedSlateSound.ResourceObject end)),
            sndTab = nameOf(try(function() return tw.Btn.WidgetStyle.PressedSlateSound.ResourceObject end)),
        }
        if f.dd then f.left, f.right, f.leftVis = "dropdown", "dropdown", "n/a" end -- a drop-down has no arrows
        say("FIDELITY %s thickness=%s thumb=%s card=%s/%s button=%s/%s row=%s/%s arrows=%s,%s left=%s sound=%s,%s,%s", label,
            tostring(f.thick), fmt(f.thumb), f.card, f.cardDraw, f.btnDraw, tostring(f.btnMargin), f.rowDraw, tostring(f.rowMargin),
            f.left, f.right, f.leftVis, f.sndButton, f.sndArrow, f.sndTab)
        local game = T.window.material.on
        local snd = T.sound.pressed and T.sounds[T.sound.pressed] and T.sounds[T.sound.pressed].name or "none"
        local bad = {}
        local function want(c, what) if not c then bad[#bad + 1] = what end end
        want(near(f.thick, T.scroll.thickness), "thickness")
        want(colNear(f.thumb, T.scroll.thumb), "thumb")
        want(f.sndButton == snd and f.sndArrow == snd and f.sndTab == snd, "sounds")
        if game then
            local b, s = T.brush, T.brush.strip
            want(f.card == T.materials[T.window.material.key].name and f.cardDraw == "Box", "card")
            want(f.btnDraw == "Box" and near(f.btnMargin, s.margin), "button box")
            want(f.rowDraw == "Box" and near(f.rowMargin, b.strip.margin), "row box")
            want(f.left == T.arrows.left.name and f.right == T.arrows.right.name, "arrow textures")
            want(f.leftVis == "Collapsed", "left arrow collapsed")
        else
            want(f.card == "none", "flat card")
            want(f.btnDraw ~= "Box" and f.rowDraw ~= "Box", "flat faces")
            want(f.dd, "the choice drawn as a drop-down") -- UI design system story 15: a polar-night window's choice
        end
        check(#bad == 0, "FIDELITY %s %s%s", game and "nightmare" or "polar-night",
            game and "Box brushes, the worn panel, the Settings scrollbar, texture arrows collapsed at the ends, the pressed sound"
                or "the flat card and faces, the choice as a drop-down, its own scrollbar, the pressed sound",
            #bad > 0 and (": not " .. table.concat(bad, ", ")) or "")
    end

    -- ---------------------------------------------------------------- UI design system story 8: the states window
    local STATES = { "Normal", "Hovered", "Pressed", "Disabled" }
    local STATE_TOKEN = { Normal = "normal", Hovered = "hover", Pressed = "pressed", Disabled = "disabled" }
    local FG = { Normal = "NormalForeground", Hovered = "HoveredForeground", Pressed = "PressedForeground", Disabled = "DisabledForeground" }
    local function buildStates(theme)
        local ui = core().ui
        local W = ui.screen.open{ id = "ths", size = { w = 1100, h = 620 }, theme = theme }
        local fn = function() end
        local h = {}
        local y = 0
        local function at(x) return { screen = W, absolute = { anchor = "top-left", x = x, y = y } } end
        for _, v in ipairs({ "standard", "primary" }) do
            h[v .. ".n"] = ui.button.create{ id = "ths." .. v .. ".n", label = v:upper(), variant = v, place = at(0), onClick = fn }
            h[v .. ".f"] = ui.button.create{ id = "ths." .. v .. ".f", label = "FOCUSED", variant = v, place = at(260), onClick = fn }
            h[v .. ".d"] = ui.button.create{ id = "ths." .. v .. ".d", label = "DISABLED", variant = v, enabled = false, place = at(520), onClick = fn }
            y = y + 80
        end
        h["tb.e"] = ui.textbox.create{ id = "ths.tb.e", hint = "TYPE A PRESET NAME", place = at(0) }
        h["tb.t"] = ui.textbox.create{ id = "ths.tb.t", text = "TYPED", place = at(360) }
        y = y + 80
        h["tb.s"] = ui.textbox.create{ id = "ths.tb.s", text = "SELECTED", place = at(0) }
        h["tb.d"] = ui.textbox.create{ id = "ths.tb.d", text = "DISABLED", enabled = false, place = at(360) }
        S.sh = h
        return W
    end
    local function closeStates()
        local ui = core().ui
        for k, h in pairs(S.sh or {}) do pcall(k:sub(1, 2) == "tb" and ui.textbox.remove or ui.button.remove, h) end
        S.sh = nil
        if S.SW then pcall(ui.screen.close, S.SW) end
        S.SW = nil
    end
    -- One button's style against its tokens (focused: the focused state as its normal one). Returns ok, what's off.
    local function buttonLook(id, T, variant, focused, disabled)
        local w = widget(id)
        if not w then return false, id .. ": no widget" end
        local bs = T.buttonStyle[variant]
        local bad = {}
        local st = try(function() return w.Btn.WidgetStyle end)
        if not st then return false, id .. ": no style" end
        for _, s in ipairs(STATES) do
            local tok = bs[(s == "Normal" and focused) and "focused" or STATE_TOKEN[s]]
            -- each value read by its whole path and copied at once (a kept struct value can be overwritten by a later read)
            local tint = try(function() return col(w.Btn.WidgetStyle[s].TintColor.SpecifiedColor) end)
            if T.controlFrames then
                local draw = try(function() return w.Btn.WidgetStyle[s].DrawAs end)
                local oc = try(function() return col(w.Btn.WidgetStyle[s].OutlineSettings.Color.SpecifiedColor) end)
                local ow = try(function() return w.Btn.WidgetStyle[s].OutlineSettings.Width end)
                local fg = try(function() return col(w.Btn.WidgetStyle[FG[s]].SpecifiedColor) end)
                if draw ~= 4 then bad[#bad + 1] = s .. " not a RoundedBox (" .. tostring(draw) .. ")" end
                if not colNear(tint, tok.face) then bad[#bad + 1] = s .. " face " .. fmt(tint) end
                if tok.outlineW > 0 and not (colNear(oc, tok.outline) and near(ow, tok.outlineW)) then bad[#bad + 1] = s .. " outline " .. fmt(oc) .. "/" .. tostring(ow) end
                if tok.outlineW == 0 and ow ~= nil and ow > 0 and oc and oc.a > 0 then bad[#bad + 1] = s .. " an outline" end
                if not colNear(fg, tok.foreground or tok.label) then bad[#bad + 1] = s .. " label " .. fmt(fg) end
            elseif s ~= "Disabled" then
                -- nightmare: the game's faces at their tints (SetFaceTints; the disabled button's Normal at the disabled one)
                local want = (disabled and s == "Normal") and bs.disabled.face or tok.face
                if not (tint and near(tint.a, want.a)) then bad[#bad + 1] = s .. " tint " .. fmt(tint) end
            end
        end
        if T.controlFrames then
            local rule = try(function() return w.Label.ColorAndOpacity.ColorUseRule end)
            if rule ~= 2 then bad[#bad + 1] = "label not in the foreground rule (" .. tostring(rule) .. ")" end
            local shift = try(function() return w.Btn.WidgetStyle.PressedPadding.Top - w.Btn.WidgetStyle.NormalPadding.Top end)
            if not near(shift, bs.pressed.shift) then bad[#bad + 1] = "pressed shift " .. tostring(shift) end
        end
        local op = try(function() return w:GetRenderOpacity() end)
        if disabled and not near(op, 1) then bad[#bad + 1] = "faded " .. tostring(op) end
        return #bad == 0, table.concat(bad, "; ")
    end
    -- One text box's style against its tokens: the frame (normal, focused or disabled) and the text colour (empty:
    -- hintInk), the caret and the selection. nightmare: as built (the strip, the generator's text colour).
    local function boxLook(id, T, state, empty)
        local w = widget(id)
        if not w then return false, id .. ": no widget" end
        local ts = T.textboxStyle
        local bad = {}
        local tx = try(function() return col(w.Box.WidgetStyle.ColorAndOpacity.SpecifiedColor) end)
        if T.controlFrames then
            local f = ts[state]
            local draw = try(function() return w.Background.Background.DrawAs end)
            local oc = try(function() return col(w.Background.Background.OutlineSettings.Color.SpecifiedColor) end)
            local ow = try(function() return w.Background.Background.OutlineSettings.Width end)
            local fill = try(function() return col(w.Background.Background.TintColor.SpecifiedColor) end)
            if draw ~= 4 then bad[#bad + 1] = "frame not a RoundedBox (" .. tostring(draw) .. ")" end
            if not (colNear(oc, f.outline) and near(ow, f.outlineW)) then bad[#bad + 1] = "frame " .. fmt(oc) .. "/" .. tostring(ow) end
            if not (fill and near(fill.a, f.fill.a)) then bad[#bad + 1] = "fill " .. fmt(fill) end
            local want = state == "frameDisabled" and ts.disabled or (empty and ts.hintInk or ts.text)
            if not colNear(tx, want) then bad[#bad + 1] = "text " .. fmt(tx) .. " want " .. fmt(want) end
            local caret = try(function() return col(w.Box.WidgetStyle.CaretImage.TintColor.SpecifiedColor) end)
            local sel = try(function() return col(w.Box.WidgetStyle.BackgroundImageSelected.TintColor.SpecifiedColor) end)
            if not colNear(caret, ts.caret) then bad[#bad + 1] = "caret " .. fmt(caret) end
            if not colNear(sel, ts.selection) then bad[#bad + 1] = "selection " .. fmt(sel) end
            local op = try(function() return w:GetRenderOpacity() end)
            if state == "frameDisabled" and not near(op, 1) then bad[#bad + 1] = "faded " .. tostring(op) end
        else
            local res = nameOf(try(function() return w.Background.Background.ResourceObject end))
            if res ~= T.materials.strip.name then bad[#bad + 1] = "background " .. res end
            local g = mod("theme").coreGen.boxText
            if not colNear(tx, g) then bad[#bad + 1] = "text " .. fmt(tx) end
        end
        return #bad == 0, table.concat(bad, "; ")
    end
    function TH.statesSteps()
        for _, theme in ipairs({ "polar-night", "nightmare" }) do
            step("themes: states " .. theme, function()
                S.SW = buildStates(theme)
                return msAfter(1.5), 4
            end)
            step("themes: states focus " .. theme, function()
                core().ui.focus(S.sh["standard.f"])
                return msAfter(0.8), 3
            end)
            step("themes: btnlook " .. theme, function()
                local T = core().ui.theme.get(theme)
                local bad = {}
                for _, v in ipairs({ "standard", "primary" }) do
                    for _, k in ipairs({ "n", "f", "d" }) do
                        -- the focused state: the standard one holds focus now (primary's is read after the move below)
                        local focused = k == "f" and v == "standard"
                        local okL, why = buttonLook("ths." .. v .. "." .. k, T, v, focused, k == "d")
                        say("BTNSTATE %s %s.%s %s %s", theme, v, k, okL and "ok" or "off", why)
                        if not okL then bad[#bad + 1] = v .. "." .. k .. " (" .. why .. ")" end
                    end
                end
                S.btnBad = bad
            end)
            step("themes: shot states " .. theme, function() return request("shot th-states-" .. theme), 30, "screenshot th-states-" .. theme end)
            step("themes: states focus primary " .. theme, function()
                core().ui.focus(S.sh["primary.f"])
                return msAfter(0.8), 3
            end)
            step("themes: btnlook primary " .. theme, function()
                local T = core().ui.theme.get(theme)
                local bad = S.btnBad or {}
                local okP, whyP = buttonLook("ths.primary.f", T, "primary", true, false)
                local okS, whyS = buttonLook("ths.standard.f", T, "standard", false, false)
                if not okP then bad[#bad + 1] = "primary focused (" .. whyP .. ")" end
                if not okS then bad[#bad + 1] = "standard unfocused again (" .. whyS .. ")" end
                check(#bad == 0, "BTNLOOK %s standard and primary normal, key-focused and disabled read back as the theme's buttonStyle%s", theme,
                    #bad > 0 and (": " .. table.concat(bad, ", ")) or "")
                -- the typed box takes keyboard focus (its frame) for the box shot
                core().ui.focus(S.sh["tb.t"])
                return msAfter(0.8), 3
            end)
            step("themes: boxlook " .. theme, function()
                local T = core().ui.theme.get(theme)
                local bad = {}
                for _, c in ipairs({ { "ths.tb.e", "frame", true }, { "ths.tb.t", "frameFocused", false }, { "ths.tb.s", "frame", false },
                    { "ths.tb.d", "frameDisabled", false } }) do
                    local okB, why = boxLook(c[1], T, c[2], c[3])
                    say("BOXSTATE %s %s %s %s", theme, c[1], okB and "ok" or "off", why)
                    if not okB then bad[#bad + 1] = c[1] .. " (" .. why .. ")" end
                end
                check(#bad == 0, "BOXLOOK %s empty (placeholder), typed and focused, selected, disabled read back as the theme's textboxStyle%s", theme,
                    #bad > 0 and (": " .. table.concat(bad, ", ")) or "")
            end)
            step("themes: shot states box " .. theme, function() return request("shot th-states-" .. theme .. "-box"), 30, "screenshot th-states-" .. theme .. "-box" end)
            step("themes: states close " .. theme, function()
                closeStates()
                return msAfter(0.8), 3
            end)
        end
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
        -- UI design system story 2: rows past the list's height, so its scrollbar's thumb shows
        for i = 1, 8 do
            local Ri = ui.row.create{ id = "th.list.r" .. i, place = { list = h.list } }
            ui.text.create{ id = "th.list.t" .. i, text = "ROW " .. i, place = { row = Ri, fill = 1 } }
        end
        h.hints = ui.hints.create{ id = "th.hints", place = { screen = W }, items = { { key = "a", label = "SELECT" } } }
        -- UI design system story 9: the five placed new kinds, right of the left column, under the list
        local function at2(y) return { screen = W, absolute = { anchor = "top-left", x = 620, y = y } } end
        h.dropdown = ui.dropdown.create{ id = "th.dropdown", options = { { text = "ALL MODS", count = 14 }, { text = "UI", count = 3 } }, selected = 1,
            place = at2(290), onChange = fn }
        h.filterline = ui.filterline.create{ id = "th.filterline", shown = 2, total = 6, filters = { "CATEGORY: UI" }, place = at2(345) }
        h.badge = ui.badge.create{ id = "th.badge", text = "UPDATE", level = "warn", place = at2(400) }
        h.progress = ui.progress.create{ id = "th.progress", value = 0.62, place = at2(440) }
        h.spinner = ui.spinner.create{ id = "th.spinner", place = at2(470) }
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

    -- ctx (UI design system story 2; from main.lua, at its locals limit): clickOptions() adds main.lua's steps that click
    -- the title menu's OPTIONS (Settings opens), liveOf(short) the game's live widget of a class
    function TH.steps(ctx)
        ctx = ctx or {}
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
        step("themes: open polar-night", function()
            S.W = build("polar-night")
            return msAfter(1.5), 4
        end)
        step("themes: read polar-night", function() logRun("polar-night", "polar-night"); fidelity("polar-night", "polar-night") end)
        step("themes: shot polar-night", function() return request("shot th-polar-night"), 30, "screenshot th-polar-night" end)
        step("themes: shot kinds polar-night", function() return request("shot th-kinds-polar-night"), 30, "screenshot th-kinds-polar-night" end) -- story 9
        -- Design language v1 story 1 (CAP-2): Polar Night's accent is cyan where you are and what is on: a focused row (its
        -- solid band and the focus chip), a ticked box and the current tab (its underline while the bar has focus), and red is
        -- only the error banner. Every colour is read back from the widget against core's theme (never a literal); the shots
        -- pn-focus-row, pn-tick, pn-tab and pn-banner are opened by the story's reviewer against the pre-change red shots.
        step("themes: pn setup", function()
            local ui = core().ui
            ui.checkbox.set(S.h.checkbox, true)
            S.pn = { rows = {}, gears = {} }
            S.pn.err = ui.notice.create{ id = "th.noticeErr", place = { screen = S.W, absolute = { anchor = "top-left", x = 0, y = 480 } }, level = "error", text = "AN ERROR", width = 600 }
            for i = 1, 2 do
                S.pn.rows[i] = ui.row.create{ id = "th.list.rb" .. i, place = { list = S.h.list } }
                S.pn.gears[i] = ui.button.create{ id = "th.list.bg" .. i, icon = { icon = "gear" }, iconSize = 28, dimmed = true, place = { row = S.pn.rows[i] }, onClick = function() end }
            end
            core().ui.focus(S.pn.gears[1])
            return msAfter(1.0), 3
        end)
        -- the focus chip and the row band are the keys mode's look: a real DOWN moves the focus to the second gear
        step("themes: pn key down", function() return request("key DOWN"), 20, "DOWN served" end)
        step("themes: pn settle", function() return msAfter(0.8), 3 end)
        step("themes: pn read focus row", function()
            local T = core().ui.theme.get("polar-night")
            local r2, r1, g2 = widget("th.list.rb2"), widget("th.list.rb1"), widget("th.list.bg2")
            local band = try(function() return col(r2.Background.BrushColor) end)
            local other = try(function() return col(r1.Background.BrushColor) end)
            local chip = try(function() return col(g2.Btn.WidgetStyle.Normal.TintColor.SpecifiedColor) end)
            check(colNear(band, T.color.rowFocus) and not colNear(other, T.color.rowFocus) and colNear(chip, T.color.accent),
                "PNFOCUSROW polar-night: the focused row shows the rowFocus band (%s, want %s; the other row %s) and the cyan focus chip (%s, want the theme's accent %s)",
                fmt(band), fmt(T.color.rowFocus), fmt(other), fmt(chip), fmt(T.color.accent))
            check(T.color.accent.b > T.color.accent.r and T.color.accent.g > T.color.accent.r, "PNACCENT the theme's accent is cyan (%s)", fmt(T.color.accent))
        end)
        step("themes: shot pn focus row", function() return request("shot pn-focus-row"), 30, "screenshot pn-focus-row" end)
        step("themes: pn read tick", function()
            local T = core().ui.theme.get("polar-night")
            local tick = try(function() return col(widget("th.checkbox").Icon.ColorAndOpacity) end)
            check(colNear(tick, T.checkboxTints.on) and colNear(T.checkboxTints.on, T.color.accent),
                "PNTICK polar-night: a ticked box is drawn in the accent (%s, want %s)", fmt(tick), fmt(T.color.accent))
        end)
        step("themes: shot pn tick", function() return request("shot pn-tick"), 30, "screenshot pn-tick" end)
        -- the current tab: the tab bar's line comes first and the two gear rows are the only list lines, so Up, Up from the second
        -- gear reaches the bar; its focused tab (the selected one, ONE) draws the accent underline
        step("themes: pn key up 1", function() return request("key UP"), 20, "UP served" end)
        step("themes: pn key up 2", function() return request("key UP"), 20, "UP served" end)
        step("themes: pn settle tab", function() return msAfter(0.8), 3 end)
        step("themes: pn read tab", function()
            local T = core().ui.theme.get("polar-night")
            local w = liveTab("th.tabs", "a")
            local u = try(function() return col(w.Underline.ColorAndOpacity) end)
            check(colNear(u, T.color.accent) and u and u.a > 0.9, "PNTAB polar-night: the current tab's underline is the accent (%s, want %s; focus %s)", fmt(u), fmt(T.color.accent), tostring(mod("screen").stats().focus))
        end)
        step("themes: shot pn tab", function() return request("shot pn-tab"), 30, "screenshot pn-tab" end)
        step("themes: pn read banner", function()
            local T = core().ui.theme.get("polar-night")
            local w = widget("th.noticeErr")
            local bg = try(function() return col(w.Background.BrushColor) end)
            local ink = try(function() local c = w.Text.ColorAndOpacity.SpecifiedColor return col(c) end)
            local lv = T.notice.levels.error
            check(colNear(bg, lv.bg) and colNear(ink, lv.ink) and lv.bg.r > lv.bg.b and lv.ink.r > lv.ink.b,
                "PNBANNER polar-night: the error banner stays red (face %s, want %s; ink %s, want %s)", fmt(bg), fmt(lv.bg), fmt(ink), fmt(lv.ink))
        end)
        step("themes: shot pn banner", function() return request("shot pn-banner"), 30, "screenshot pn-banner" end)
        step("themes: pn cleanup", function()
            local ui = core().ui
            ui.checkbox.set(S.h.checkbox, false) -- the switch check below reads it unticked
            pcall(ui.notice.remove, S.pn.err)
            for i = 1, 2 do pcall(ui.button.remove, S.pn.gears[i]) pcall(ui.row.remove, S.pn.rows[i]) end
            S.pn = nil
        end)
        -- Core story 53: no solid chip behind a button StyleFlat doesn't draw in a Polar Night row. A window of its own:
        -- a list row with a faceless name, a checkbox, a labelled dimmed and a selected button, and a button in a layout
        -- row. Each is focused from the keys and what is drawn is read back (the Btn's Normal brush: draw-as, tint,
        -- outline) and shot (pn-53-*); then the faceless name in nightmare (nm-53-name).
        local function open53(theme)
            local ui = core().ui
            local W = ui.screen.open{ id = "th53", size = { w = 1100, h = 620 }, theme = theme }
            local fn = function() end
            local h = { window = W }
            h.list = ui.list.create{ id = "th53.list", place = { screen = W, absolute = { anchor = "top-left", x = 0, y = 40 } }, size = { 800, 160 } }
            local r = ui.row.create{ id = "th53.row", place = { list = h.list } }
            local bare = { background = "none", hover = "none", padding = "none" }
            h.name = ui.button.create{ id = "th53.name", label = "MOD NAME", style = bare, place = { row = r }, onClick = fn }
            h.check = ui.checkbox.create{ id = "th53.check", place = { row = r }, onChange = fn }
            h.dim = ui.button.create{ id = "th53.dim", label = "DIMMED", dimmed = true, place = { row = r }, onClick = fn }
            h.sel = ui.button.create{ id = "th53.sel", label = "SELECTED", selected = true, place = { row = r }, onClick = fn }
            local lr = ui.row.create{ id = "th53.plain", place = { screen = W, absolute = { anchor = "top-left", x = 0, y = 260 } } }
            h.panel = ui.button.create{ id = "th53.panel", label = "PANEL NAME", style = bare, place = { row = lr }, onClick = fn }
            return h
        end
        -- What the focused button draws: its Btn's Normal brush, and the list row's background.
        local function drawn53(id)
            local w = widget("th53." .. id)
            local function br() return w.Btn.WidgetStyle.Normal end
            return {
                draw = try(function() return br().DrawAs end),
                tint = try(function() return col(br().TintColor.SpecifiedColor) end),
                line = try(function() return col(br().OutlineSettings.Color.SpecifiedColor) end),
                width = try(function() return br().OutlineSettings.Width end),
                band = try(function() return col(widget("th53.row").Background.BrushColor) end),
            }
        end
        local function bare53(d) return d.draw == 0 or (d.tint ~= nil and d.tint.a < 0.01) end
        local function noLine53(d) return d.width ~= nil and (d.width < 0.01 or (d.line ~= nil and d.line.a < 0.01)) end
        local function framed53(d, line) return d.draw == 4 and d.width ~= nil and math.abs(d.width - 2) < 0.01 and colNear(d.line, line) end
        local function say53(d) return string.format("draw=%s tint=%s outline=%s width=%s band=%s", tostring(d.draw), fmt(d.tint), fmt(d.line), tostring(d.width), fmt(d.band)) end
        local function case53(id, shot, judge)
            step("themes: 53 focus " .. shot, function() core().ui.focus(S.h53[id]) return msAfter(0.8), 3 end)
            step("themes: 53 read " .. shot, function() judge(drawn53(id), core().ui.theme.get("polar-night")) end)
            step("themes: 53 shot " .. shot, function() return request("shot " .. shot), 30, "screenshot " .. shot end)
        end
        step("themes: 53 open polar-night", function()
            S.h53 = open53("polar-night")
            return msAfter(1.5), 4
        end)
        step("themes: 53 key down", function() return request("key DOWN"), 20, "DOWN served" end) -- the keys mode's looks
        case53("name", "pn-53-name", function(d, T)
            check(bare53(d) and noLine53(d) and colNear(d.band, T.color.rowFocus),
                "PNFOCUS53 name: a focused faceless name in a list row draws no chip and no frame, the row its band (%s)", say53(d))
        end)
        case53("check", "pn-53-check", function(d, T)
            check(colNear(d.tint, T.color.accent), "PNFOCUS53 checkbox: a focused check box in a row keeps its mark (%s)", say53(d))
        end)
        case53("dim", "pn-53-dim", function(d, T)
            check(framed53(d, T.color.accent) and not colNear(d.tint, T.color.accent),
                "PNFOCUS53 dimmed: a focused dimmed button shows the accent frame and no solid block (%s)", say53(d))
        end)
        case53("sel", "pn-53-selected", function(d, T)
            check(framed53(d, T.color.accentInk) and colNear(d.tint, T.color.accent),
                "PNFOCUS53 selected: a focused selected button keeps its face with an accent-ink frame (%s)", say53(d))
        end)
        case53("panel", "pn-53-panel", function(d, T)
            check(framed53(d, T.color.accent) and bare53(d),
                "PNFOCUS53 panel: a focused faceless button in a layout row shows the accent frame on a clear face (%s)", say53(d))
        end)
        step("themes: 53 open nightmare", function()
            core().ui.screen.close(S.h53.window)
            S.h53 = open53("nightmare")
            return msAfter(1.5), 4
        end)
        step("themes: 53 key down nightmare", function() return request("key DOWN"), 20, "DOWN served" end)
        step("themes: 53 focus nm-53-name", function() core().ui.focus(S.h53.name) return msAfter(0.8), 3 end)
        step("themes: 53 read nm-53-name", function()
            local d = drawn53("name")
            check(bare53(d) and noLine53(d), "NMFOCUS53 name: nightmare draws no chip and no frame behind a focused name (%s)", say53(d))
        end)
        step("themes: 53 shot nm-53-name", function() return request("shot nm-53-name"), 30, "screenshot nm-53-name" end)
        step("themes: 53 close", function()
            core().ui.screen.close(S.h53.window)
            S.h53 = nil
        end)
        step("themes: reopen nightmare", function()
            core().ui.screen.close(S.W)
            S.W = core().ui.screen.open{ id = "th", size = { w = 1100, h = 620 }, theme = "nightmare" }
            return msAfter(1.5), 4
        end)
        step("themes: read nightmare", function() logRun("nightmare", "nightmare"); fidelity("nightmare", "nightmare") end)
        step("themes: shot nightmare", function() return request("shot th-nightmare"), 30, "screenshot th-nightmare" end)
        step("themes: shot kinds nightmare", function() return request("shot th-kinds-nightmare"), 30, "screenshot th-kinds-nightmare" end) -- story 9
        -- UI design system story 2: the game's Settings (its worn panel, its scrollbar, its selectors) for the side-by-side
        -- shot; the window is closed first (its backdrop would take the click), Settings closed through its own ExitSelf
        if ctx.clickOptions and ctx.liveOf then
            step("themes: close for settings", function()
                pcall(core().ui.screen.close, S.W)
                return msAfter(1), 3
            end)
            ctx.clickOptions()
            step("themes: game settings", function()
                local s = ctx.liveOf("SettingsMenu_draggable_C")
                check(s ~= nil, "THSETTINGS the game's Settings opened for the side-by-side shot")
                if not s then return end
                return request("shot th-game-settings"), 30, "screenshot th-game-settings"
            end)
            step("themes: settings closed", function()
                local s = ctx.liveOf("SettingsMenu_draggable_C")
                if s then pcall(function() s:ExitSelf() end) end
                return msAfter(1), 3
            end)
        end
        -- UI design system story 27 (bound actions across Lua states): <Core>SkelPeer's button "peer.bound" has a target and a
        -- check reading <core>.test.bound.flag (set here): clicked through the OS with the flag true its handler runs once
        -- (its PEERBOUND line, runs = 1); with the flag false, then with the check raising, the handler does not run
        -- (runs stays 1) and core logs one WARN each (check.ps1 counts them)
        if ctx.peerClick and ctx.peerFound then
            local FLAG, RUNS = LOW .. ".test.bound.flag", LOW .. ".test.bound.runs"
            local function runs() return tonumber(ModRef:GetSharedVariable(RUNS)) or 0 end
            step("themes: bound peer ready", function()
                check(ctx.peerFound(), "BOUNDPEER SkelPeer's bound button is on the menu")
                ModRef:SetSharedVariable(FLAG, 1)
            end)
            ctx.peerClick("peer bound, check true")
            step("themes: bound peer ran", function()
                check(runs() == 1, "BOUNDPEER the handler ran once while the check was true (runs %d)", runs())
                ModRef:SetSharedVariable(FLAG, 0)
            end)
            ctx.peerClick("peer bound, check false")
            step("themes: bound peer refused", function()
                check(runs() == 1, "BOUNDPEER a false check refused the click (runs %d)", runs())
                ModRef:SetSharedVariable(FLAG, 2)
            end)
            ctx.peerClick("peer bound, check raises")
            step("themes: bound peer raised", function()
                check(runs() == 1, "BOUNDPEER a raising check refused the click (runs %d)", runs())
                ModRef:SetSharedVariable(FLAG, 0)
            end)
        end
        -- the player's Theme setting: polar-night, through core's own settings (core publishes it), then a window asking for
        -- nightmare opens as polar-night; put back to auto
        step("themes: setting polar-night", function()
            pcall(core().ui.screen.close, S.W)
            local ok, err = pcall(core().settings.setFor, CORE, "theme", "polar-night")
            S.setOk = ok and err ~= false
            if not S.setOk then say("THEMESET setFor failed (%s); the shared variable instead", tostring(err)) ModRef:SetSharedVariable(KEY, "polar-night") end
            return msAfter(0.5), 3
        end)
        step("themes: open forced", function()
            S.W = core().ui.screen.open{ id = "th", size = { w = 1100, h = 620 }, theme = "nightmare" }
            return msAfter(1.5), 4
        end)
        step("themes: read forced", function()
            local rec = mod("common").windows["th"]
            local name = mod("text")._themeOf(el("th.text")).name
            check(rec and rec.forcedTheme == "polar-night" and name == "polar-night" and ModRef:GetSharedVariable(KEY) == "polar-night",
                "THEMEFORCED %s (asked nightmare; setting %s, via %s)", tostring(name), tostring(ModRef:GetSharedVariable(KEY)), S.setOk and "settings" or "shared variable")
            logRun("forced", "polar-night")
            fidelity("reopened", "polar-night") -- UI design system story 2: nightmare's looks are gone on a polar-night reopen
            -- changed while open: the window follows the setting live (story 11); on auto it returns to its own theme.
            -- Waits for that (the ticker) up to 8 s instead of a fixed pause.
            if S.setOk then pcall(core().settings.setFor, CORE, "theme", "auto") else ModRef:SetSharedVariable(KEY, "auto") end
            local deadline = os.clock() + 8
            return function()
                local ok, t = pcall(function() return mod("text")._themeOf(el("th.text")).name end)
                return (ok and t == "nightmare") or os.clock() >= deadline
            end, 3
        end)
        step("themes: setting back", function()
            -- UI design system story 11 (CAP-8): an open window follows the setting live, so on auto it draws in its own
            -- theme (asked nightmare); the setting and the window's text element are both printed (game-update story 18)
            local okN, name = pcall(function() return mod("text")._themeOf(el("th.text")).name end)
            if not okN then name = "error" end
            local setting = ModRef:GetSharedVariable(KEY)
            check(name == "nightmare" and setting == "auto", "THEMEKEEP the open window follows auto to its own theme nightmare (setting %s, window %s)", tostring(setting), tostring(name))
            closeAll()
            -- the switch: every kind changed between the runs and matches its theme's tokens
            local bad = {}
            for _, k in ipairs(KINDS) do
                local a, b, fo = S.runs["polar-night"] and S.runs["polar-night"][k], S.runs.nightmare and S.runs.nightmare[k], S.runs.forced and S.runs.forced[k]
                if not (a and b and a.good and b.good and differs(a, b) and fo and fo.good) then bad[#bad + 1] = k end
            end
            check(#bad == 0, "THEMESWITCH every kind changed and matches its theme's tokens (%d kinds)%s", #KINDS, #bad > 0 and (": not " .. table.concat(bad, ", ")) or "")
            return msAfter(0.8), 3
        end)
        TH.statesSteps() -- UI design system story 8
    end

    return TH
end
