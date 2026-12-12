-- <Core>SkelTest's part for core story 59 (notice bar, custom-value markers and reset), loaded by main.lua with dofile
-- (main.lua is at Lua's 200-locals limit). Takes main.lua's helpers and returns:
--   cases(phase)   the pc-* bad-input cases of every new function and key: shapes that raise (nothing is made) and
--                  handles; with phase "pieces" (the menu scenario: windows open only over the title-screen menu) also the
--                  cases that need a window
--   steps()        the menu scenario's story 59 steps (1280x720 in the VM), each matrix row a logged check:
--                  NOTICESIZE (one notice's rectangle equal in every state: warn with an action, the empty slot, error
--                  with 160 bytes), NOTICEACT 2 (a real click on its button, then Enter on it), MARKCLICK click (a real
--                  click on a shown dot; then on a hidden one: nothing), MARKY keys noaction (Delete on a slider of a row
--                  whose dot shows), MARKYELSE noaction (Y and Delete elsewhere), MARKTYPE nochange (Y while a text box
--                  types), TABRESET 2 reset (Shift+Delete, then a real click on RESET TAB), TABCANCEL none none none (CANCEL, Escape,
--                  a click outside), TABRESET0 false (no dot: Shift+Delete opens nothing, tabs.reset returns false); shots
--                  pc-notice, pc-markers, pc-confirm. Then on createServer (a real click on START GAME): a row with a
--                  marker and a reset bar, GAMEMARKY keys (a real Delete with keyboard focus in the row),
--                  GAMETABRESET 1 (a real Shift+Delete: the confirm over the screen says 1); shot pc-markers-game.
--   offThread(P)   the new functions off the game thread
-- Never keeps a UObject across steps: widgets are found again by their tags each time.
return function(X)
    local MK = {}
    local case, E, step, check, CORE = X.case, X.E, X.step, X.check, X.CORE
    local function core() return X.core() end
    local request, absR = X.request, X.absR
    local LOW = CORE:lower()
    local function v(o) if o == nil then return false end local ok, y = pcall(function() return o:IsValid() end) return ok and y == true end
    local function try(fn) local ok, r = pcall(fn) if ok then return r end return nil end
    local function msAfter(sec) local t = os.clock() + sec return function() return os.clock() >= t end end
    local function mod(name) return require(LOW .. ".ui." .. name) end
    local function f(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
    local function rs(r) return r and string.format("(%.0f,%.0f)-(%.0f,%.0f)", r.l, r.t, r.r, r.b) or "?" end
    local function same(a, b) return a and b and math.abs(a.l - b.l) <= 1 and math.abs(a.t - b.t) <= 1 and math.abs(a.r - b.r) <= 1 and math.abs(a.b - b.b) <= 1 end

    -- ---------------------------------------------------------------- bad input
    function MK.cases(phase)
        local P = phase .. "."
        step(phase .. ": marks cases", function()
            local UI = core().ui
            local NC, RC, TC = LOW .. ".ui.notice.create: ", LOW .. ".ui.row.create: ", LOW .. ".ui.tabs.create: "
            local fn = function() end
            local function nc(o) return function() return UI.notice.create(o) end end
            case(P .. "pc-notice-notable", "notice.create(5)", f(UI.notice.create, 5), E.err(NC .. "expected a table"))
            case(P .. "pc-notice-unknown", "notice.create{ size = 1 }", nc{ id = "pcn", size = 1 }, E.err(NC .. "unknown key 'size' (valid: action, id, level, place, text, width)"))
            case(P .. "pc-notice-level", "notice.create{ level = 'x' }", nc{ id = "pcn", level = "x" }, E.err(NC .. "unknown level 'x' (valid: error, info, warn)"))
            case(P .. "pc-notice-text161", "notice.create{ text of 161 bytes }", nc{ id = "pcn", text = ("x"):rep(161) }, E.err(NC .. "text is 161 bytes, at most 160"))
            case(P .. "pc-notice-textnum", "notice.create{ text = 5 }", nc{ id = "pcn", text = 5 }, E.err(NC .. "text must be a string or nil, got 5"))
            case(P .. "pc-notice-textctl", "notice.create{ text with a newline }", nc{ id = "pcn", text = "a\nb" }, E.err(NC .. "text has a control byte"))
            case(P .. "pc-notice-width", "notice.create{ width = 10 }", nc{ id = "pcn", width = 10 }, E.err(NC .. "width must be an integer from 160 to 3840 or nil, got 10"))
            case(P .. "pc-notice-widthf", "notice.create{ width = 400.5 }", nc{ id = "pcn", width = 400.5 }, E.err(NC .. "width must be an integer from 160 to 3840 or nil, got 400.5"))
            case(P .. "pc-notice-action", "notice.create{ action = {} }", nc{ id = "pcn", action = {} }, E.err(NC .. "action.label must be a string, got nil"))
            case(P .. "pc-notice-actionfn", "notice.create{ action without onClick }", nc{ id = "pcn", action = { label = "GO" } }, E.err(NC .. "action.onClick must be a function, got nil"))
            case(P .. "pc-notice-actionlong", "notice.create{ action label 33 bytes }", nc{ id = "pcn", action = { label = ("L"):rep(33), onClick = fn } }, E.err(NC .. "action.label is 33 bytes, 1 to 32 allowed"))
            case(P .. "pc-notice-actionfalse", "notice.create{ action = false }", nc{ id = "pcn", action = false }, E.err(NC .. "action must be a table { label, onClick } or nil, got boolean"))
            case(P .. "pc-notice-actionkey", "notice.create{ action = { x } }", nc{ id = "pcn", action = { label = "GO", onClick = fn, x = 1 } }, E.err(NC .. "unknown key 'x' in action (valid: label, onClick)"))
            case(P .. "pc-notice-hud", "notice.create{ on the HUD }", nc{ id = "pcn", place = { corner = "top-left" } }, E.err(NC .. "notices need a host with a cursor"))
            case(P .. "pc-notice-none-made", "text.create{ id = 'pcn' } after the refused creates [the id is free]", function()
                local h = UI.text.create{ id = "pcn", text = "x" }
                UI.text.remove(h)
                return true
            end, E.ret("true", function(r) return r[1] == true end))
            case(P .. "pc-notice-set-forged", "notice.set({}, { text = 'x' })", f(UI.notice.set, {}, { text = "x" }), E.err(LOW .. ".ui.notice.set: not a notice handle"))
            case(P .. "pc-notice-setvisible-nil", "notice.setVisible(nil, true)", f(UI.notice.setVisible, nil, true), E.err(LOW .. ".ui.notice.setVisible: expected a notice handle, got nil"))
            case(P .. "pc-notice-remove-forged", "notice.remove({})", f(UI.notice.remove, {}), E.err(LOW .. ".ui.notice.remove: not a notice handle"))
            case(P .. "pc-notice-remove-two", "notice.remove({}, 1)", f(UI.notice.remove, {}, 1), E.err(LOW .. ".ui.notice.remove: expected 1 argument (handle), got 2"))
            case(P .. "pc-notice-isshown-forged", "notice.isShown({})", f(UI.notice.isShown, {}), E.err(LOW .. ".ui.notice.isShown: not a notice handle"))
            case(P .. "pc-row-onreset-nomarker", "row.create{ onReset without marker }", f(UI.row.create, { id = "pcr", onReset = fn }), E.err(RC .. "onReset needs marker = true"))
            case(P .. "pc-row-marker-num", "row.create{ marker = 1 }", f(UI.row.create, { id = "pcr", marker = 1 }), E.err(RC .. "marker must be a boolean or nil, got 1"))
            case(P .. "pc-row-onreset-num", "row.create{ marker, onReset = 5 }", f(UI.row.create, { id = "pcr", marker = true, onReset = 5 }), E.err(RC .. "onReset must be a function or nil, got 5"))
            case(P .. "pc-row-unknown", "row.create{ dot = true }", f(UI.row.create, { id = "pcr", dot = true }), E.err(RC .. "unknown key 'dot' (valid: check, control, gap, help, id, label, labelAlign, like, locked, marker, onReset, place, questionMark, style, target)"))
            -- UI design system story 50: the help line's fields
            case(P .. "pc-helpline-open-num", "screen.open{ helpLine = 1 }", f(UI.screen.open, { id = "pchl", helpLine = 1 }), E.err(LOW .. ".ui.screen.open: helpLine must be a boolean or nil, got 1"))
            case(P .. "pc-helpline-open-str", "screen.open{ helpLine = 'yes' }", f(UI.screen.open, { id = "pchl", helpLine = "yes" }), E.err(LOW .. ".ui.screen.open: helpLine must be a boolean or nil, got 'yes'"))
            case(P .. "pc-helpline-hints-num", "hints.create{ game bar, helpLine = 1 }", f(UI.hints.create, { id = "pchlh", items = {}, back = fn, helpLine = 1, place = { host = "createServer", container = "VerticalBox_202", at = "end" } }),
                E.err(LOW .. ".ui.hints.create: helpLine must be a boolean or nil, got 1"))
            case(P .. "pc-helpline-hints-unknown", "hints.create{ helpline = true } [wrong case]", f(UI.hints.create, { id = "pchlh", items = {}, helpline = true, place = { screen = {} } }),
                E.err(LOW .. ".ui.hints.create: unknown key 'helpline' (valid: back, helpLine, id, items, place)"))
            case(P .. "pc-helpline-qm-nolike", "row.create{ questionMark = true } [no like]", f(UI.row.create, { id = "pchlr", questionMark = true }), E.err(RC .. "questionMark needs like = <game row name> (a game-style row)"))
            case(P .. "pc-helpline-qm-num", "row.create{ questionMark = 1 }", f(UI.row.create, { id = "pchlr", questionMark = 1 }), E.err(RC .. "questionMark must be a boolean or nil, got 1"))
            case(P .. "pc-helpline-help-num", "row.create{ help = 5 } [a plain row]", f(UI.row.create, { id = "pchlr", help = 5 }), E.err(RC .. "help must be a string or a table of strings by language"))
            case(P .. "pc-helpline-has", "core.has(ui.helpLine)", function() return core().has("ui.helpLine") end, E.ret("true", function(r) return r[1] == true end))
            case(P .. "pc-row-setmarker-forged", "row.setMarker({}, true)", f(UI.row.setMarker, {}, true), E.err(LOW .. ".ui.row.setMarker: not a row handle"))
            case(P .. "pc-row-marker-nil", "row.marker(nil)", f(UI.row.marker, nil), E.err(LOW .. ".ui.row.marker: expected a row handle, got nil"))
            case(P .. "pc-tabs-onreset-num", "tabs.create{ onReset = 5 }", f(UI.tabs.create, { id = "pct", tabs = { { id = "a", label = "A" } }, selected = "a", onSelect = fn, onReset = 5 }),
                E.err(TC .. "onReset must be a function or nil, got 5"))
            case(P .. "pc-tabs-unknown59", "tabs.create{ reset = fn }", f(UI.tabs.create, { id = "pct", reset = fn }), E.err(TC .. "unknown key 'reset' (valid: id, keys, onReset, onSelect, place, selected, tabs)"))
            case(P .. "pc-tabs-reset-forged", "tabs.reset({})", f(UI.tabs.reset, {}), E.err(LOW .. ".ui.tabs.reset: not a tab bar handle"))
            case(P .. "pc-tabs-reset-nil", "tabs.reset(nil)", f(UI.tabs.reset, nil), E.err(LOW .. ".ui.tabs.reset: expected a tab bar handle, got nil"))
            case(P .. "pc-has59", "core.has(ui.notice, ui.row.marker, ui.tabs.reset)", function()
                local c = core()
                return c.has("ui.notice") and c.has("ui.row.marker") and c.has("ui.tabs.reset")
            end, E.ret("true", function(r) return r[1] == true end))
        end)
        if phase ~= "pieces" then return end
        step(phase .. ": marks window cases", function()
            local UI = core().ui
            local NC, TC, SO = LOW .. ".ui.notice.create: ", LOW .. ".ui.tabs.create: ", LOW .. ".ui.screen.open: "
            local fn = function() end
            local ok, W = pcall(UI.screen.open, { id = "pcmbad" })
            if not check(ok, "PCMWIN a window opens at %s (%s)", phase, ok and "ok" or tostring(W):match("^[^\n]*")) then return end
            local L = UI.list.create{ id = "pcmbad.l", place = { screen = W, corner = "top-left" }, size = { 300, 100 } }
            local R = UI.row.create{ id = "pcmbad.r", place = { list = L } }
            local RM = UI.row.create{ id = "pcmbad.rm", place = { list = L }, marker = true }
            case(P .. "pc-helpline-sethelp-num", "row.setHelp(plain row, 5)", f(UI.row.setHelp, R, 5), E.err(LOW .. ".ui.row.setHelp: help must be a string or a table of strings by language"))
            case(P .. "pc-helpline-sethelp-ok", "row.setHelp(plain row, 'text') [any row's]", f(UI.row.setHelp, R, "text"), E.none)
            case(P .. "pc-helpline-hints-window", "hints.create{ window bar, helpLine = true }", f(UI.hints.create, { id = "pchlh", items = {}, helpLine = true, place = { screen = W } }),
                E.err(LOW .. ".ui.hints.create: helpLine is for a game screen's bar (a window's line is screen.open's helpLine = true)"))
            case(P .. "pc-notice-inrow", "notice.create{ place = { row } }", f(UI.notice.create, { id = "pcn", place = { row = R } }), E.err(NC .. "a notice goes on a host or in a panel, not in a row"))
            case(P .. "pc-notice-inlist", "notice.create{ place = { list } }", f(UI.notice.create, { id = "pcn", place = { list = L } }), E.err(NC .. "a notice goes on a host or in a panel, not in a list"))
            local N = UI.notice.create{ id = "pcmbad.n", place = { screen = W, corner = "top-right" }, text = "X" }
            case(P .. "pc-notice-set-empty", "notice.set(h, {})", f(UI.notice.set, N, {}), E.err(LOW .. ".ui.notice.set: changes is empty"))
            case(P .. "pc-notice-set-width", "notice.set(h, { width = 300 })", f(UI.notice.set, N, { width = 300 }), E.err(LOW .. ".ui.notice.set: unknown key 'width' (valid: action, level, text)"))
            case(P .. "pc-notice-set-level", "notice.set(h, { level = 'loud' })", f(UI.notice.set, N, { level = "loud" }), E.err(LOW .. ".ui.notice.set: unknown level 'loud'"))
            case(P .. "pc-notice-set-one", "notice.set(h)", f(UI.notice.set, N), E.err(LOW .. ".ui.notice.set: expected 2 arguments (handle, changes), got 1"))
            case(P .. "pc-notice-place-row", "place(notice, { row })", f(UI.place, N, { row = R }), E.err("a notice goes on a host or in a panel, not in a row"))
            case(P .. "pc-notice-setvisible-num", "notice.setVisible(h, 1)", f(UI.notice.setVisible, N, 1), E.err(LOW .. ".ui.notice.setVisible: visible must be a boolean, got 1"))
            UI.notice.remove(N)
            case(P .. "pc-notice-removed", "notice.set(removed, { text = 'x' })", f(UI.notice.set, N, { text = "x" }), E.err("handle 'pcmbad.n' was removed"))
            case(P .. "pc-row-setmarker-plain", "row.setMarker(plain row, true)", f(UI.row.setMarker, R, true), E.err(LOW .. ".ui.row.setMarker: row 'pcmbad.r' has no marker (create it with marker = true)"))
            case(P .. "pc-row-marker-plain", "row.marker(plain row)", f(UI.row.marker, R), E.err(LOW .. ".ui.row.marker: row 'pcmbad.r' has no marker"))
            case(P .. "pc-row-setmarker-str", "row.setMarker(h, 'yes')", f(UI.row.setMarker, RM, "yes"), E.err(LOW .. ".ui.row.setMarker: shown must be a boolean, got 'yes'"))
            case(P .. "pc-row-setmarker-one", "row.setMarker(h)", f(UI.row.setMarker, RM), E.err(LOW .. ".ui.row.setMarker: expected 2 arguments (handle, shown), got 1"))
            case(P .. "pc-row-marker-ok", "row.marker(h) of a new marker row", f(UI.row.marker, RM), E.ret("false", function(r) return r[1] == false end))
            local tabs1 = { { id = "a", label = "A" } }
            local B1 = UI.tabs.create{ id = "pcmbad.t", place = { screen = W, corner = "top-left" }, tabs = tabs1, selected = "a", onSelect = fn, onReset = fn }
            case(P .. "pc-tabs-second-reset", "a second bar with onReset in the window", f(UI.tabs.create, { id = "pct", place = { screen = W, corner = "top-right" }, tabs = tabs1, selected = "a", onSelect = fn, onReset = fn, keys = false }),
                E.err(TC .. "window 'pcmbad' already has a tab bar with onReset 'pcmbad.t' (at most one)"))
            case(P .. "pc-open-x-resetbar", "screen.open{ actions.x } with a reset bar", f(UI.screen.open, { id = "pcmbad", actions = { x = fn } }),
                E.err(SO .. "actions.x can't be used while window 'pcmbad' has a tab bar with onReset 'pcmbad.t'"))
            case(P .. "pc-tabs-reset-zero", "tabs.reset(h) with no dot shown", f(UI.tabs.reset, B1), E.ret("false", function(r) return r[1] == false end))
            case(P .. "pc-tabs-reset-two", "tabs.reset(h, 1)", f(UI.tabs.reset, B1, 1), E.err(LOW .. ".ui.tabs.reset: expected 1 arguments (handle), got 2"))
            local B2 = UI.tabs.create{ id = "pcmbad.t2", place = { screen = W, corner = "top-right" }, tabs = tabs1, selected = "a", onSelect = fn, keys = false }
            case(P .. "pc-tabs-reset-noonreset", "tabs.reset(bar without onReset)", f(UI.tabs.reset, B2), E.err(LOW .. ".ui.tabs.reset: tab bar 'pcmbad.t2' has no onReset"))
            UI.tabs.remove(B2)
            UI.tabs.remove(B1)
            case(P .. "pc-tabs-reset-removed", "tabs.reset(removed bar)", f(UI.tabs.reset, B1), E.err("handle 'pcmbad.t' was removed"))
            UI.screen.close(W)
            local WX = UI.screen.open{ id = "pcmbadx", actions = { x = fn } }
            case(P .. "pc-tabs-onreset-actionsx", "tabs.create{ onReset } in a window with actions.x", f(UI.tabs.create, { id = "pct", place = { screen = WX, corner = "top-left" }, tabs = tabs1, selected = "a", onSelect = fn, onReset = fn }),
                E.err(TC .. "onReset needs a window without actions.x"))
            UI.screen.close(WX)
            UI.list.remove(L)
        end)
    end

    -- The new functions off the game thread (inside main.lua's LoopAsync block).
    function MK.offThread(P)
        local UI = core().ui
        case(P .. "off-pc-notice", "notice.create{} [off thread]", function() return UI.notice.create{ id = "pco" } end, E.err(LOW .. ".ui.notice.create called off the game thread"))
        case(P .. "off-pc-setmarker", "row.setMarker({}, true) [off thread]", function() return UI.row.setMarker({}, true) end, E.err(LOW .. ".ui.row.setMarker called off the game thread"))
        case(P .. "off-pc-reset", "tabs.reset({}) [off thread]", function() return UI.tabs.reset({}) end, E.err(LOW .. ".ui.tabs.reset called off the game thread"))
    end

    -- ---------------------------------------------------------------- the menu scenario's steps
    local S = { resets = {}, ys = 0, acts = 0, tabResets = {} }
    local function screenW(id)
        local want = LOW .. ":" .. CORE .. "SkelTest:#screen:" .. id
        for _, w in ipairs(FindAllOf("WBP_" .. CORE .. "Screen_C") or {}) do
            if v(w) and try(function() return w:IsInViewport() end) and try(function() return w.CoreTag:ToString() end) == want then return w end
        end
        return nil
    end
    local function tagged(id)
        -- the element's own live widget first (a window opened again leaves its old widgets until a GC)
        local el = mod("common").els[id]
        local own = el and el.ref and try(function() return core().deref(el.ref) end)
        if own and v(own) then return own end
        local want = core().ui.text.tagOf(id)
        for _, cls in ipairs({ "WBP_" .. CORE .. "Notice_C", "WBP_" .. CORE .. "Row_C", "WBP_" .. CORE .. "Button_C", "WBP_" .. CORE .. "Slider_C", "WBP_" .. CORE .. "Textbox_C" }) do
            for _, w in ipairs(FindAllOf(cls) or {}) do
                if v(w) and try(function() return w.CoreTag:ToString() end) == want then return w end
            end
        end
        return nil
    end
    local function key(k, label, after)
        step("marks: key " .. label, function() return request("key " .. k), 20, "key " .. label end)
        step("marks: settle " .. label, function() return msAfter(after or 0.7), 3 end)
    end
    local function click(label, finder)
        step("marks: click " .. label, function()
            local x, y = finder()
            if not check(x ~= nil, "MKPOINT %s has a point to click", label) then return end
            return request(string.format("click %d %d", x, y)), 40, "click " .. label
        end)
        step("marks: settle " .. label, function() return msAfter(1.2), 4 end)
    end
    local function shot(label) step("marks: shot " .. label, function() return request("shot " .. label), 30, "screenshot " .. label end) end
    local function centre(r) return math.floor((r.l + r.r) / 2 + 0.5), math.floor((r.t + r.b) / 2 + 0.5) end
    local function at(id, part)
        return function()
            local w = tagged(id)
            local p = w and (part and try(function() return w[part] end) or w)
            local r = p and absR(p)
            if r then return centre(r) end
        end
    end
    local function resetOpen() local r = mod("common").windows["#reset"] return r ~= nil and r.open == true end

    function MK.steps()
        local UI = function() return core().ui end
        MK.cases("pieces") -- every pc-* case again, and the ones that need a window
        -- NOTICESIZE / NOTICEACT: window pcn9, four notices (warn with an action, info, error, the empty slot)
        step("marks: notice open", function()
            local ui = UI()
            S.WN = ui.screen.open{ id = "pcn9", size = { w = 1000, h = 400 } }
            S.acts = 0
            local p = { screen = S.WN, corner = "top-left" }
            S.nw = ui.notice.create{ id = "pcn9.w", place = p, level = "warn", width = 900, text = "MODS PAUSED: ONLY NUCLEUS AND MOD MANAGER RUN.",
                action = { label = "RESUME MODS", onClick = function() S.acts = S.acts + 1 end } }
            ui.notice.create{ id = "pcn9.i", place = p, level = "info", width = 900, text = "3 MODS WAIT FOR A RESTART." }
            ui.notice.create{ id = "pcn9.e", place = p, level = "error", width = 900, text = "THE CATALOG COULD NOT BE READ." }
            ui.notice.create{ id = "pcn9.x", place = p, level = "warn", width = 900, text = "" }
            return msAfter(1.5), 4
        end)
        step("marks: notice before", function()
            S.n1 = absR(tagged("pcn9.w"))
            local h = S.n1 and (S.n1.b - S.n1.t)
            check(S.n1 ~= nil and h and h > 10, "NOTICEBUILT the notices exist (warn %s, empty %s)", rs(S.n1), rs(absR(tagged("pcn9.x"))))
        end)
        shot("pc-notice")
        click("RESUME MODS", at("#notice:pcn9.w"))
        step("marks: notice focus", function()
            local el = mod("common").els["#notice:pcn9.w"]
            local okF = el and core().ui.focus(el.handle)
            check(okF == true, "NOTICEFOCUS the action button takes focus (a focus line of its own)")
            return msAfter(0.4), 2
        end)
        key("ENTER", "notice accept")
        step("marks: notice act", function()
            check(S.acts == 2, "NOTICEACT %d (a real click, then Enter on it)", S.acts)
            core().ui.notice.set(S.nw, { text = "", action = false })
            return msAfter(0.8), 3
        end)
        step("marks: notice empty", function()
            S.n2 = absR(tagged("pcn9.w"))
            core().ui.notice.set(S.nw, { level = "error", text = ("AN ERROR LINE LONG ENOUGH TO BE CUT WITH AN ELLIPSIS AT THE SLOT'S END "):rep(3):sub(1, 160) })
            return msAfter(0.8), 3
        end)
        step("marks: notice error", function()
            local n3 = absR(tagged("pcn9.w"))
            check(same(S.n1, S.n2) and same(S.n1, n3), "NOTICESIZE equal %s %s %s (warn with an action, the empty slot, error with 160 bytes)", rs(S.n1), rs(S.n2), rs(n3))
            UI().screen.close(S.WN)
            for _, id in ipairs({ "pcn9.w", "pcn9.i", "pcn9.e", "pcn9.x" }) do
                local el = mod("common").els[id]
                if el then pcall(UI().notice.remove, el.handle) end
            end
        end)

        -- markers and Y, and tab reset: window pcm9 (a list of three rows, a tab bar with onReset, a text box)
        step("marks: markers open", function()
            local ui = UI()
            S.resets, S.ys, S.tabResets = {}, 0, {}
            S.WM = ui.screen.open{ id = "pcm9", size = { w = 1000, h = 560 }, actions = { y = function() S.ys = S.ys + 1 end } }
            S.bar = ui.tabs.create{ id = "pcm9.tabs", place = { screen = S.WM, corner = "top-left" },
                tabs = { { id = "match", label = "MATCH" }, { id = "enemies", label = "ENEMIES" } }, selected = "enemies", onSelect = function() end,
                onReset = function(_, tab) S.tabResets[#S.tabResets + 1] = tab .. (resetOpen() and ":open" or ":closed") end }
            S.L = ui.list.create{ id = "pcm9.l", place = { screen = S.WM, absolute = { anchor = "top-left", x = 0, y = 80 } }, size = { 640, 240 } }
            S.rows, S.ctl = {}, {}
            for i = 1, 3 do
                local mark = i <= 2
                local r = ui.row.create{ id = "pcm9.r" .. i, place = { list = S.L }, marker = mark or nil,
                    onReset = mark and function(_, how) S.resets[#S.resets + 1] = i .. ":" .. how end or nil }
                ui.text.create{ id = "pcm9.n" .. i, text = ({ "ENEMY DAMAGE", "SPAWN RATE", "PLAIN ROW" })[i], place = { row = r, fill = 1 } }
                S.ctl[i] = ui.slider.create{ id = "pcm9.s" .. i, min = 0, max = 10, step = 1, defaultValue = 5, place = { row = r }, onChange = function() end }
                S.rows[i] = r
            end
            S.TB = ui.textbox.create{ id = "pcm9.tb", place = { screen = S.WM, absolute = { anchor = "top-left", x = 660, y = 80 } }, width = 240, hint = "SEARCH" }
            return msAfter(1.5), 4
        end)
        step("marks: dot on", function()
            local ui = UI()
            ui.row.setMarker(S.rows[1], true)
            ui.tabs.setBadge(S.bar, "enemies", "•")
            return msAfter(0.6), 2
        end)
        click("dot shown", at("pcm9.r1", "MarkBtn"))
        step("marks: dot off", function()
            S.clickShown = table.concat(S.resets, ",")
            UI().row.setMarker(S.rows[1], false)
            return msAfter(0.6), 2
        end)
        click("dot hidden", at("pcm9.r1", "MarkBtn"))
        step("marks: markclick", function()
            local shown = S.clickShown == "1:click"
            local hidden = #S.resets == 1
            check(shown and hidden, "MARKCLICK %s then %s (a shown dot: onReset(h, 'click') once; a hidden one: nothing; %s)", shown and "click" or "?",
                hidden and "nothing" or "called", table.concat(S.resets, ","))
            UI().row.setMarker(S.rows[1], true)
            UI().row.setMarker(S.rows[2], true)
            core().ui.focus(S.ctl[1])
            S.resets = {}
            return msAfter(0.6), 2
        end)
        shot("pc-markers")
        key("DELETE", "delete on a marked row")
        step("marks: marky", function()
            check(S.resets[1] == "1:keys" and #S.resets == 1 and S.ys == 0, "MARKY %s %s (Delete on a slider of a row whose dot shows; actions.y ran %d times)",
                S.resets[1] == "1:keys" and "keys" or tostring(S.resets[1]), S.ys == 0 and "noaction" or "action", S.ys)
            core().ui.focus(S.ctl[3])
            return msAfter(0.4), 2
        end)
        key("Y", "y elsewhere")
        key("DELETE", "delete elsewhere")
        step("marks: markyelse", function()
            -- UI design system story 38: the printable Y is no keyboard action, and Delete on a row without a marker resets nothing
            check(S.ys == 0 and #S.resets == 1, "MARKYELSE %s (Y and Delete on a row without marker: no action, no reset)", (S.ys == 0 and #S.resets == 1) and "noaction" or "action")
            core().ui.focus(S.TB)
            return msAfter(0.4), 2
        end)
        key("ENTER", "type into the box")
        key("Y", "y while typing")
        step("marks: marktype", function()
            local txt = try(function() return core().ui.textbox.get(S.TB) end)
            check(#S.resets == 1 and S.ys == 0, "MARKTYPE %s (Y while a text box types: no reset, no action; the box holds '%s')",
                (#S.resets == 1 and S.ys == 0) and "nochange" or "changed", tostring(txt))
        end)
        key("ESCAPE", "leave the box")
        step("marks: x ready", function()
            core().ui.focus(S.ctl[1])
            S.tabResets = {}
            return msAfter(0.4), 2
        end)
        key("SHIFTDELETE", "shift+delete opens the confirm")
        step("marks: confirm open", function()
            local els = mod("common").els
            local title, body = els["#reset:title"] and els["#reset:title"].text, els["#reset:body"] and els["#reset:body"].text
            S.confirmText = (tostring(title) .. " / " .. tostring(body)):upper() -- the strings are mixed case since story 18; the check reads them upper-cased
            check(resetOpen() and title and title:upper() == "RESET EVERY ENEMIES SETTING TO DEFAULT?" and body and body:upper() == "2 CUSTOM VALUES IN THIS TAB GO BACK TO DEFAULT."
                and mod("screen").stats().focus == "#reset:ok", "TABCONFIRM %s (RESET TAB focused: %s)", S.confirmText, tostring(mod("screen").stats().focus))
            return msAfter(0.6), 2
        end)
        shot("pc-confirm")
        click("RESET TAB", at("#reset:ok"))
        step("marks: tabreset", function()
            local got = S.tabResets[1]
            check(got == "enemies:closed" and #S.tabResets == 1 and not resetOpen(), "TABRESET 2 %s (Shift+Delete with two dots, RESET TAB: onReset(h, '%s') after the close)",
                got == "enemies:closed" and "reset" or "wrong", tostring(got))
            S.cancel = {}
            core().ui.focus(S.ctl[1])
        end)
        -- cancel paths: CANCEL, Escape, a click outside
        key("SHIFTDELETE", "shift+delete for cancel")
        click("CANCEL", at("#reset:cancel"))
        step("marks: cancel 1", function() S.cancel[1] = (#S.tabResets == 1 and not resetOpen()) and "none" or "called" core().ui.focus(S.ctl[1]) end)
        key("SHIFTDELETE", "shift+delete for escape")
        key("ESCAPE", "escape the confirm")
        step("marks: cancel 2", function() S.cancel[2] = (#S.tabResets == 1 and not resetOpen()) and "none" or "called" core().ui.focus(S.ctl[1]) end)
        key("SHIFTDELETE", "shift+delete for outside")
        click("outside the confirm", function()
            local w = screenW("#reset")
            local r = w and absR(w)
            if r then return math.floor(r.l + 30), math.floor(r.t + 30) end
        end)
        step("marks: tabcancel", function()
            S.cancel[3] = (#S.tabResets == 1 and not resetOpen()) and "none" or "called"
            check(table.concat(S.cancel, " ") == "none none none", "TABCANCEL %s (CANCEL, Escape, a click outside)", table.concat(S.cancel, " "))
            UI().row.setMarker(S.rows[1], false)
            UI().row.setMarker(S.rows[2], false)
            core().ui.focus(S.ctl[1])
            return msAfter(0.4), 2
        end)
        key("SHIFTDELETE", "shift+delete with nothing custom")
        step("marks: tabreset0", function()
            local opened = resetOpen()
            local r = UI().tabs.reset(S.bar)
            check(not opened and r == false and not resetOpen(), "TABRESET0 %s (no dot shows: Shift+Delete opened %s)", tostring(r), opened and "the confirm" or "nothing")
            local st = mod("row").stats()
            check(st.throws == 0, "MKSTATS row resets %d (clicks %d, keys %d), throws %d; tab confirms %d, resets %d", st.resets, st.clicks, st.keys, st.throws,
                mod("tabs").stats().confirms, mod("tabs").stats().resets)
            UI().screen.close(S.WM)
            pcall(UI().textbox.remove, S.TB)
            pcall(UI().tabs.remove, S.bar)
            pcall(UI().list.remove, S.L)
            return msAfter(0.8), 3
        end)

        -- the game screen: a row with a marker and a reset bar on createServer
        local function liveOf(short)
            for _, w in ipairs(FindAllOf(short) or {}) do
                if v(w) and try(function() return w:IsInViewport() end) then return w end
            end
            return nil
        end
        step("marks: game setup", function()
            local ui = UI()
            S.gres, S.gtab = {}, {}
            -- a row on the screen's canvas (the game rows like Overlay_28 sit in the hidden World Settings panel until
            -- CONFIGURE; likerow_test.lua covers a marker on a game-style row)
            S.grow = ui.row.create{ id = "pcg9.r", marker = true, onReset = function(_, how) S.gres[#S.gres + 1] = how end,
                place = { host = "createServer", corner = "top-right" } }
            ui.text.create{ id = "pcg9.t", text = "MARKED ROW", place = { row = S.grow, fill = 1 } }
            S.gb = ui.button.create{ id = "pcg9.b", label = "CUSTOM", place = { row = S.grow }, onClick = function() end }
            S.gbar = ui.tabs.create{ id = "pcg9.tabs", place = { host = "createServer", corner = "top-left" },
                tabs = { { id = "match", label = "MATCH" }, { id = "enemies", label = "ENEMIES", badge = "•" } }, selected = "enemies",
                onSelect = function() end, onReset = function(_, tab) S.gtab[#S.gtab + 1] = tab end }
        end)
        click("START GAME", function()
            local b = try(function() return liveOf("MainMenu_C").UI_Button_Master end)
            local r = b and absR(b)
            if r then return centre(r) end
        end)
        step("marks: createServer open", function()
            return function() return core().ui.game.isOpen("createServer") end, 15, "createServer open"
        end)
        step("marks: game dot", function()
            UI().row.setMarker(S.grow, true)
            return msAfter(1.5), 4
        end)
        click("the game row's button", at("pcg9.b", "Btn"))
        step("marks: game focus", function()
            local w = tagged("pcg9.b")
            local btn = w and try(function() return w.Btn end)
            if btn then pcall(function() btn:SetKeyboardFocus() end) end
            return msAfter(0.8), 3
        end)
        step("marks: game focus check", function()
            local w = tagged("pcg9.b")
            local btn = w and try(function() return w.Btn end)
            local has = btn and try(function() return btn:HasKeyboardFocus() end)
            local rw = tagged("pcg9.r")
            local desc = rw and try(function() return rw:HasFocusedDescendants() end)
            local typing = try(function() return mod("tabs")._anyTyping() end)
            check(has == true and desc == true and typing == false, "MKGAMEFOCUS keyboard focus on the row's button (button %s, row descendants %s, a text box typing %s)",
                tostring(has), tostring(desc), tostring(typing))
        end)
        shot("pc-markers-game")
        key("DELETE", "game delete", 1.0)
        step("marks: gamemarky", function()
            local st = mod("tabs").stats()
            check(S.gres[1] == "keys" and #S.gres == 1, "GAMEMARKY %s (a real Delete with focus in the createServer row; Y seen %d, armed %s, dropped because %s)",
                tostring(S.gres[1]), st.gameY, tostring(st.gameArmed), tostring(st.gameDropWhy))
        end)
        key("SHIFTDELETE", "game shift+delete", 1.5)
        step("marks: gametabreset", function()
            local els = mod("common").els
            local body = els["#reset:body"] and els["#reset:body"].text
            local rec = mod("common").windows["#reset"]
            local n = body and body:match("^(%d+) [Cc][Uu][Ss][Tt][Oo][Mm] [Vv][Aa][Ll][Uu][Ee]") or "?"
            check(resetOpen() and rec.over == "createServer" and body and body:upper() == "1 CUSTOM VALUE IN THIS TAB GOES BACK TO DEFAULT.", "GAMETABRESET %s (a real Shift+Delete on createServer: the confirm over the screen; %s)",
                n, tostring(body))
            return msAfter(0.4), 2
        end)
        key("ESCAPE", "close the game confirm")
        step("marks: game confirm closed", function()
            check(not resetOpen() and #S.gtab == 0 and core().ui.game.isOpen("createServer"), "GAMECONFIRMCLOSE Escape closed it, no callback, the screen stays")
        end)
        click("createServer Back", function()
            local s = liveOf("CreateServer_C")
            local b = s and try(function() return s.Back end)
            local r = b and absR(b)
            if r then return centre(r) end
        end)
        step("marks: game done", function()
            pcall(core().ui.tabs.remove, S.gbar)
            pcall(core().ui.row.remove, S.grow)
            pcall(core().ui.button.remove, S.gb)
            check(not core().ui.game.isOpen("createServer"), "MKGAMEDONE createServer closed, the row and the bar removed")
            return msAfter(1.0), 3
        end)
    end
    return MK
end
