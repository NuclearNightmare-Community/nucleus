-- <Core>SkelTest's part for UI design system story 9 (the new kinds: drop-down, active-filter line, badges, progress,
-- spinner, confirm dialog, themed tooltips), loaded by main.lua with dofile (main.lua is at Lua's 200-locals limit).
-- Takes main.lua's helpers and returns:
--   cases(phase)   the kd-* bad-input cases of every new entry point: types, ranges, sizes, unknown keys and handles
--                  (each refused with its exact message, nothing created); with phase "pieces" (the menu scenario) also
--                  the ones that need a window (a second confirm)
--   offThread(P)   every new entry point off the game thread
--   build()        the kinds scenario: past the startup screen, then steps() (ticket 56)
--   steps()        the menu scenario's story 9 steps, in each theme (polar-night, then nightmare): window kd9 with a drop-down
--                  (15 options with counts), a filter line, a button with a tooltip; DDMOUSE (a real click opens the list
--                  under the control, a real click on option 6 chooses it: onChange once), DDPAD (Enter, Down twice,
--                  Enter: two below chosen; Enter, Escape: no change, focus back on the control), DDOUTSIDE (a click
--                  outside closes it, no change), FILTERLINE (SHOWING 2 OF 6, one plate, CLEAR; R runs onClear once; with
--                  no filter no plate, no CLEAR, R nothing), CONFIRM (the confirm in the window's theme, CANCEL focused,
--                  Enter: onCancel once after the close; a second open refused), TIPLOOK (the button's tooltip widget is
--                  the theme's: W_ToolTip3_C, WBP_<Core>Tooltip_C); shots th-dd-open-<theme>, th-confirm-<theme>,
--                  th-tip-<theme>
-- Never keeps a UObject across steps: widgets are found again through core's records each time.
return function(X)
    local KD = {}
    local case, E, step, check, say, CORE = X.case, X.E, X.step, X.check, X.say, X.CORE
    local function core() return X.core() end
    local request, absR = X.request, X.absR
    local LOW = CORE:lower()
    local function try(fn) local ok, r = pcall(fn) if ok then return r end return nil end
    local function msAfter(sec) local t = os.clock() + sec return function() return os.clock() >= t end end
    local function mod(name) return require(LOW .. ".ui." .. name) end
    local function f(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
    local function rs(r) return r and string.format("(%.0f,%.0f)-(%.0f,%.0f)", r.l, r.t, r.r, r.b) or "?" end

    -- ---------------------------------------------------------------- bad input
    function KD.cases(phase)
        local P = phase .. "."
        step(phase .. ": kinds cases", function()
            local UI = core().ui
            local fn = function() end
            local DC, FC, BC, PC, SC, CC = LOW .. ".ui.dropdown.create: ", LOW .. ".ui.filterline.create: ", LOW .. ".ui.badge.create: ",
                LOW .. ".ui.progress.create: ", LOW .. ".ui.spinner.create: ", LOW .. ".ui.confirm.open: "
            local function dd(o) o.id = o.id or "kdd" if o.onChange == nil then o.onChange = fn end return f(UI.dropdown.create, o) end
            local many = {}
            for i = 1, 65 do many[i] = "O" .. i end
            case(P .. "kd-dd-notable", "dropdown.create(5)", f(UI.dropdown.create, 5), E.err(DC .. "expected a table"))
            case(P .. "kd-dd-unknown", "dropdown.create{ size = 1 }", dd{ options = { "A" }, size = 1 },
                E.err(DC .. "unknown key 'size' (valid: enabled, id, onChange, options, place, selected, tooltip, width)"))
            case(P .. "kd-dd-empty", "dropdown.create{ options = {} }", dd{ options = {} }, E.err(DC .. "options is empty (1 to 64 options)"))
            case(P .. "kd-dd-65", "dropdown.create{ 65 options }", dd{ options = many }, E.err(DC .. "options has more than 64 entries"))
            case(P .. "kd-dd-countneg", "dropdown.create{ count = -1 }", dd{ options = { { text = "A", count = -1 } } },
                E.err(DC .. "options[1].count must be an integer from 0 to 999999 or nil, got -1"))
            case(P .. "kd-dd-countfloat", "dropdown.create{ count = 1.5 }", dd{ options = { { text = "A", count = 1.5 } } },
                E.err(DC .. "options[1].count must be an integer from 0 to 999999 or nil, got 1.5"))
            case(P .. "kd-dd-sel99", "dropdown.create{ selected = 99 }", dd{ options = { "A", "B" }, selected = 99 },
                E.err(DC .. "selected must be an integer from 1 to 2, got 99"))
            case(P .. "kd-dd-onchange", "dropdown.create{ onChange = 5 }", dd{ options = { "A" }, onChange = 5 }, E.err(DC .. "onChange must be a function, got 5"))
            case(P .. "kd-dd-text300", "dropdown.create{ a 300-character option }", dd{ options = { ("x"):rep(300) } },
                E.err(DC .. "options[1] must be a string of 1 to 64 characters, got 300 bytes (at most 256)"))
            case(P .. "kd-dd-optkey", "dropdown.create{ { text, x } }", dd{ options = { { text = "A", x = 1 } } },
                E.err(DC .. "unknown key 'x' in options[1] (valid: count, text)"))
            case(P .. "kd-dd-optnum", "dropdown.create{ options = { 5 } }", dd{ options = { 5 } }, E.err(DC .. "options[1] must be a string or a table { text, count }, got 5"))
            case(P .. "kd-dd-textctl", "dropdown.create{ a newline }", dd{ options = { "a\nb" } }, E.err(DC .. "options[1] has a control byte"))
            case(P .. "kd-dd-width", "dropdown.create{ width = 10 }", dd{ options = { "A" }, width = 10 }, E.err(DC .. "width must be an integer from 96 to 1024 or nil, got 10"))
            case(P .. "kd-dd-enabled", "dropdown.create{ enabled = 1 }", dd{ options = { "A" }, enabled = 1 }, E.err(DC .. "enabled must be a boolean or nil, got 1"))
            case(P .. "kd-dd-tip", "dropdown.create{ tooltip = 5 }", dd{ options = { "A" }, tooltip = 5 }, E.err(DC .. "tooltip must be a string or a table"))
            case(P .. "kd-dd-hud", "dropdown.create{ no place: the HUD }", dd{ options = { "A" } }, E.err(DC .. "drop-downs need a host with a cursor"))
            case(P .. "kd-dd-get-forged", "dropdown.get({})", f(UI.dropdown.get, {}), E.err(LOW .. ".ui.dropdown.get: not a drop-down handle"))
            case(P .. "kd-dd-set-nil", "dropdown.set(nil, 1)", f(UI.dropdown.set, nil, 1), E.err(LOW .. ".ui.dropdown.set: expected a drop-down handle, got nil"))
            case(P .. "kd-dd-setopt-forged", "dropdown.setOptions({}, {})", f(UI.dropdown.setOptions, {}, {}), E.err(LOW .. ".ui.dropdown.setOptions: not a drop-down handle"))
            case(P .. "kd-dd-isopen-forged", "dropdown.isOpen({})", f(UI.dropdown.isOpen, {}), E.err(LOW .. ".ui.dropdown.isOpen: not a drop-down handle"))
            case(P .. "kd-dd-close-forged", "dropdown.close({})", f(UI.dropdown.close, {}), E.err(LOW .. ".ui.dropdown.close: not a drop-down handle"))
            case(P .. "kd-dd-remove-two", "dropdown.remove({}, 1)", f(UI.dropdown.remove, {}, 1), E.err(LOW .. ".ui.dropdown.remove: expected 1 argument (handle), got 2"))
            local function fl(o) o.id = o.id or "kdf" return f(UI.filterline.create, o) end
            local nine = {}
            for i = 1, 9 do nine[i] = "F" .. i end
            case(P .. "kd-fl-notable", "filterline.create(5)", f(UI.filterline.create, 5), E.err(FC .. "expected a table"))
            case(P .. "kd-fl-unknown", "filterline.create{ size = 1 }", fl{ shown = 1, total = 2, size = 1 },
                E.err(FC .. "unknown key 'size' (valid: filters, id, onClear, place, shown, total)"))
            case(P .. "kd-fl-gt", "filterline.create{ shown = 7, total = 6 }", fl{ shown = 7, total = 6 }, E.err(FC .. "shown (7) is greater than total (6)"))
            case(P .. "kd-fl-float", "filterline.create{ shown = 9.5 }", fl{ shown = 9.5, total = 10 }, E.err(FC .. "shown must be an integer from 0 to 999999, got 9.5"))
            case(P .. "kd-fl-big", "filterline.create{ total = 1000000 }", fl{ shown = 1, total = 1000000 }, E.err(FC .. "total must be an integer from 0 to 999999, got 1000000"))
            case(P .. "kd-fl-65", "filterline.create{ a 65-character filter }", fl{ shown = 1, total = 2, filters = { ("f"):rep(65) } },
                E.err(FC .. "filters[1] must be a string of 1 to 64 characters, got 65 characters"))
            case(P .. "kd-fl-onclear", "filterline.create{ onClear = 5 }", fl{ shown = 1, total = 2, onClear = 5 }, E.err(FC .. "onClear must be a function or nil, got 5"))
            case(P .. "kd-fl-nine", "filterline.create{ 9 filters } (accepted: 8 plates and +1)", function()
                local h = UI.filterline.create{ id = "kdf9", shown = 1, total = 2, filters = nine }
                UI.filterline.remove(h)
                return true
            end, E.ret("true", function(r) return r[1] == true end))
            case(P .. "kd-fl-set-forged", "filterline.set({}, { shown = 1 })", f(UI.filterline.set, {}, { shown = 1 }), E.err(LOW .. ".ui.filterline.set: not a filter line handle"))
            local function bg(o) o.id = o.id or "kdb" return f(UI.badge.create, o) end
            case(P .. "kd-bg-notable", "badge.create(5)", f(UI.badge.create, 5), E.err(BC .. "expected a table"))
            case(P .. "kd-bg-unknown", "badge.create{ size = 1 }", bg{ text = "A", size = 1 }, E.err(BC .. "unknown key 'size' (valid: id, level, place, text)"))
            case(P .. "kd-bg-level", "badge.create{ level = 'loud' }", bg{ text = "A", level = "loud" }, E.err(BC .. "unknown level 'loud' (valid: error, info, neutral, off, warn)"))
            case(P .. "kd-bg-text33", "badge.create{ 33 characters }", bg{ text = ("B"):rep(33) }, E.err(BC .. "text must be a string of 1 to 32 characters, got 33 characters"))
            case(P .. "kd-bg-cyr33", "badge.create{ 33 Cyrillic characters }", bg{ text = ("\xd0\x96"):rep(33) }, E.err(BC .. "text must be a string of 1 to 32 characters, got 33 characters"))
            case(P .. "kd-bg-utf8", "badge.create{ text = '\\xff' }", bg{ text = "\xff" }, E.err(BC .. "text is not valid UTF-8"))
            case(P .. "kd-bg-textnil", "badge.create{ text = nil }", bg{}, E.err(BC .. "text must be a string of 1 to 32 characters, got nil"))
            case(P .. "kd-bg-set-forged", "badge.set({}, 'A')", f(UI.badge.set, {}, "A"), E.err(LOW .. ".ui.badge.set: not a badge handle"))
            local function pg(o) o.id = o.id or "kdp" return f(UI.progress.create, o) end
            case(P .. "kd-pg-notable", "progress.create(5)", f(UI.progress.create, 5), E.err(PC .. "expected a table"))
            case(P .. "kd-pg-unknown", "progress.create{ size = 1 }", pg{ value = 0.5, size = 1 }, E.err(PC .. "unknown key 'size' (valid: id, place, steps, value, width)"))
            case(P .. "kd-pg-15", "progress.create{ value = 1.5 }", pg{ value = 1.5 }, E.err(PC .. "value must be a number from 0 to 1, got 1.5"))
            case(P .. "kd-pg-nan", "progress.create{ value = NaN }", pg{ value = 0 / 0 }, E.err(PC .. "value must be a number from 0 to 1, got NaN"))
            case(P .. "kd-pg-steps11", "progress.create{ steps = 11 }", pg{ value = 1, steps = 11 }, E.err(PC .. "steps must be an integer from 2 to 10 or nil, got 11"))
            case(P .. "kd-pg-stepsfrac", "progress.create{ steps = 3, value = 2.5 }", pg{ value = 2.5, steps = 3 },
                E.err(PC .. "value must be an integer from 0 to 3 (the steps done), got 2.5"))
            case(P .. "kd-pg-width", "progress.create{ width = 5 }", pg{ value = 0.5, width = 5 }, E.err(PC .. "width must be an integer from 32 to 2048 or nil, got 5"))
            case(P .. "kd-pg-set-forged", "progress.set({}, 0.5)", f(UI.progress.set, {}, 0.5), E.err(LOW .. ".ui.progress.set: not a progress bar handle"))
            case(P .. "kd-sp-notable", "spinner.create(5)", f(UI.spinner.create, 5), E.err(SC .. "expected a table"))
            case(P .. "kd-sp-unknown", "spinner.create{ size = 1 }", f(UI.spinner.create, { id = "kds", size = 1 }), E.err(SC .. "unknown key 'size' (valid: id, place)"))
            case(P .. "kd-sp-place", "spinner.create{ place = 5 }", f(UI.spinner.create, { id = "kds", place = 5 }), E.err(SC .. "place must be a table or nil, got 5"))
            case(P .. "kd-sp-remove-forged", "spinner.remove({})", f(UI.spinner.remove, {}), E.err(LOW .. ".ui.spinner.remove: not a spinner handle"))
            local function cf(o) if o.onConfirm == nil then o.onConfirm = fn end return f(UI.confirm.open, o) end
            case(P .. "kd-cf-notable", "confirm.open(5)", f(UI.confirm.open, 5), E.err(CC .. "expected a table"))
            case(P .. "kd-cf-unknown", "confirm.open{ size = 1 }", cf{ title = "T", text = "B", size = 1 },
                E.err(CC .. "unknown key 'size' (valid: cancel, confirm, onCancel, onConfirm, screen, text, title)"))
            case(P .. "kd-cf-title65", "confirm.open{ a 65-character title }", cf{ title = ("T"):rep(65), text = "B" }, E.err(CC .. "title must be a string of 1 to 64 characters, got 65 characters"))
            case(P .. "kd-cf-text401", "confirm.open{ a 401-character text }", cf{ title = "T", text = ("b"):rep(401) }, E.err(CC .. "text must be a string of 1 to 400 characters, got 401 characters"))
            case(P .. "kd-cf-textbig", "confirm.open{ a 1601-byte text }", cf{ title = "T", text = ("b"):rep(1601) }, E.err(CC .. "text must be a string of 1 to 400 characters, got 1601 bytes (at most 1600)"))
            case(P .. "kd-cf-label65", "confirm.open{ a 65-character confirm label }", cf{ title = "T", text = "B", confirm = ("C"):rep(65) },
                E.err(CC .. "confirm must be a string of 1 to 64 characters, got 65 characters"))
            case(P .. "kd-cf-noconfirm", "confirm.open{ onConfirm = 5 }", cf{ title = "T", text = "B", onConfirm = 5 }, E.err(CC .. "onConfirm must be a function, got 5"))
            case(P .. "kd-cf-cancel-type", "confirm.open{ cancel = 5 }", cf{ title = "T", text = "B", cancel = 5 }, E.err(CC .. "cancel must be a string of 1 to 64 characters, nil or false, got 5"))
            case(P .. "kd-cf-cancel-true", "confirm.open{ cancel = true }", cf{ title = "T", text = "B", cancel = true }, E.err(CC .. "cancel must be a string of 1 to 64 characters, nil or false, got boolean"))
            case(P .. "kd-cf-noconfirm-cancel", "confirm.open{ no onConfirm, cancel button }", f(UI.confirm.open, { title = "T", text = "B", cancel = "NO" }), E.err(CC .. "onConfirm must be a function, got nil"))
            case(P .. "kd-cf-noconfirm-default", "confirm.open{ no onConfirm }", f(UI.confirm.open, { title = "T", text = "B" }), E.err(CC .. "onConfirm must be a function, got nil"))
            case(P .. "kd-cf-oncancel-false", "confirm.open{ cancel = false, onCancel }", f(UI.confirm.open, { title = "T", text = "B", cancel = false, onCancel = fn }),
                E.err(CC .. "onCancel can't be used with cancel = false (there is no cancel to run it)"))
            case(P .. "kd-cf-oncancel", "confirm.open{ onCancel = 5 }", cf{ title = "T", text = "B", onCancel = 5 }, E.err(CC .. "onCancel must be a function or nil, got 5"))
            case(P .. "kd-cf-screen", "confirm.open{ screen = {} }", cf{ title = "T", text = "B", screen = {} }, E.err(CC .. "screen must be a window handle (screen.open's) or nil, got table"))
            case(P .. "kd-cf-titlectl", "confirm.open{ a title with a newline }", cf{ title = "A\nB", text = "B" }, E.err(CC .. "title has a control byte"))
            case(P .. "kd-cf-close-arg", "confirm.close(1)", f(UI.confirm.close, 1), E.err(LOW .. ".ui.confirm.close: expected 0 arguments, got 1"))
            case(P .. "kd-cf-isopen-arg", "confirm.isOpen(1)", f(UI.confirm.isOpen, 1), E.err(LOW .. ".ui.confirm.isOpen: expected 0 arguments, got 1"))
            -- the handle functions: a forged handle ({}) and a wrong-type one (5), each refused
            for _, e in ipairs({ { "filterline", "fl", "a filter line", { "setVisible", "isShown" } },
                { "badge", "bg", "a badge", { "setVisible", "remove", "isShown" } },
                { "progress", "pg", "a progress bar", { "setVisible", "remove", "isShown" } },
                { "spinner", "sp", "a spinner", { "setVisible", "isShown" } },
                { "dropdown", "dd", "a drop-down", { "setEnabled", "setVisible", "isShown" } } }) do
                local m, short, art = e[1], e[2], e[3]
                for _, fnName in ipairs(e[4]) do
                    local two = fnName == "setVisible" or fnName == "setEnabled" -- (handle, true); the others (handle) alone
                    local function call(h) if two then return f(UI[m][fnName], h, true) end return f(UI[m][fnName], h) end
                    local fq = LOW .. ".ui." .. m .. "." .. fnName .. ": "
                    local id = "kd-" .. short .. "-" .. fnName:lower()
                    case(P .. id .. "-forged", m .. "." .. fnName .. "({})", call({}), E.err(fq .. "not " .. art .. " handle"))
                    case(P .. id .. "-type", m .. "." .. fnName .. "(5)", call(5), E.err(fq .. "expected " .. art .. " handle, got 5"))
                end
            end
            case(P .. "kd-none-made", "text.create{ id = kdd, kdf, kdb, kdp, kds } after the refused creates [the ids are free]", function()
                for _, id in ipairs({ "kdd", "kdf", "kdb", "kdp", "kds" }) do
                    local h = UI.text.create{ id = id, text = "x" }
                    UI.text.remove(h)
                end
                return true
            end, E.ret("true", function(r) return r[1] == true end))
            case(P .. "kd-has", "core.has(ui.dropdown ... ui.tooltip.themed)", function()
                local c = core()
                for _, n in ipairs({ "ui.dropdown", "ui.filterline", "ui.badge", "ui.progress", "ui.spinner", "ui.confirm", "ui.tooltip.themed",
                    "ui.dropdown.setOptions", "ui.confirm.open" }) do
                    if not c.has(n) then return false end
                end
                return true
            end, E.ret("true", function(r) return r[1] == true end))
        end)
        if phase ~= "pieces" then return end
        step(phase .. ": kinds window cases", function()
            local UI = core().ui
            local CC = LOW .. ".ui.confirm.open: "
            local fn = function() end
            local ok, W = pcall(UI.screen.open, { id = "kdbad" })
            if not check(ok, "KDWIN a window opens at %s (%s)", phase, ok and "ok" or tostring(W):match("^[^\n]*")) then return end
            local first = UI.confirm.open{ title = "FIRST", text = "ONE CONFIRM.", onConfirm = fn, screen = W }
            case(P .. "kd-cf-twice", "confirm.open while one is open", f(UI.confirm.open, { title = "SECOND", text = "TWO.", onConfirm = fn }),
                E.err(CC .. "a confirm is already open"))
            local body = try(function() return mod("common").els["#confirm:title"].text end)
            case(P .. "kd-cf-first-kept", "the first confirm is unchanged", function() return first == true and body == "FIRST" and UI.confirm.isOpen() end,
                E.ret("true", function(r) return r[1] == true end))
            UI.confirm.close()
            local L = UI.list.create{ id = "kdbad.l", place = { screen = W, corner = "top-left" }, size = { 300, 100 } }
            case(P .. "kd-fl-inlist", "filterline.create{ place = { list } }", f(UI.filterline.create, { id = "kdf", shown = 1, total = 2, place = { list = L } }),
                E.err(LOW .. ".ui.filterline.create: a filter line goes on a host or in a panel, not in a list"))
            local D = UI.dropdown.create{ id = "kdbad.d", options = { "A", "B" }, onChange = fn, place = { screen = W, corner = "top-right" } }
            case(P .. "kd-dd-set-range", "dropdown.set(h, 3)", f(UI.dropdown.set, D, 3), E.err(LOW .. ".ui.dropdown.set: index must be an integer from 1 to 2, got 3"))
            case(P .. "kd-dd-setopt-sel", "dropdown.setOptions(h, { 'A' }, 2)", f(UI.dropdown.setOptions, D, { "A" }, 2),
                E.err(LOW .. ".ui.dropdown.setOptions: selected must be an integer from 1 to 1, got 2"))
            case(P .. "kd-dd-place-in", "place(row, { panel = drop-down })", f(UI.row.create, { id = "kdbad.r", place = { panel = D } }),
                E.err(LOW .. ".ui.place: panel is a drop-down ('kdbad.d'), not a panel"))
            UI.dropdown.remove(D)
            UI.list.remove(L)
            UI.screen.close(W)
        end)
    end

    -- The new functions off the game thread (inside main.lua's LoopAsync block).
    function KD.offThread(P)
        local UI = core().ui
        case(P .. "off-kd-dd", "dropdown.create{} [off thread]", function() return UI.dropdown.create{ id = "kdo" } end, E.err(LOW .. ".ui.dropdown.create called off the game thread"))
        case(P .. "off-kd-ddset", "dropdown.setOptions({}, {}) [off thread]", function() return UI.dropdown.setOptions({}, {}) end, E.err(LOW .. ".ui.dropdown.setOptions called off the game thread"))
        case(P .. "off-kd-fl", "filterline.create{} [off thread]", function() return UI.filterline.create{ id = "kdo" } end, E.err(LOW .. ".ui.filterline.create called off the game thread"))
        case(P .. "off-kd-bg", "badge.create{} [off thread]", function() return UI.badge.create{ id = "kdo" } end, E.err(LOW .. ".ui.badge.create called off the game thread"))
        case(P .. "off-kd-pg", "progress.create{} [off thread]", function() return UI.progress.create{ id = "kdo" } end, E.err(LOW .. ".ui.progress.create called off the game thread"))
        case(P .. "off-kd-sp", "spinner.create{} [off thread]", function() return UI.spinner.create{ id = "kdo" } end, E.err(LOW .. ".ui.spinner.create called off the game thread"))
        case(P .. "off-kd-cf", "confirm.open{} [off thread]", function() return UI.confirm.open{} end, E.err(LOW .. ".ui.confirm.open called off the game thread"))
        case(P .. "off-kd-cfopen", "confirm.isOpen() [off thread]", function() return UI.confirm.isOpen() end, E.err(LOW .. ".ui.confirm.isOpen called off the game thread"))
    end

    -- ---------------------------------------------------------------- the menu scenario's steps
    local S = {}
    local function el(id) return mod("common").els[id] end
    local function live(id)
        local e = el(id)
        local w = e and e.ref and try(function() return core().deref(e.ref) end)
        return w and try(function() return w:IsValid() end) and w or nil
    end
    local function screenW(id)
        local rec = mod("common").windows[id]
        return rec and rec.ref and try(function() return core().deref(rec.ref) end) or nil
    end
    local function centre(r) return math.floor((r.l + r.r) / 2 + 0.5), math.floor((r.t + r.b) / 2 + 0.5) end
    local function at(id, part)
        return function()
            local w = live(id)
            local p = w and (part and try(function() return w[part] end) or w)
            local r = p and absR(p)
            if r then return centre(r) end
        end
    end
    local function key(k, label, wait)
        step("kinds: key " .. label, function() return request("key " .. k), 20, "key " .. label end)
        step("kinds: settle " .. label, function() return msAfter(wait or 0.7), 3 end)
    end
    local function click(label, finder)
        step("kinds: click " .. label, function()
            local x, y = finder()
            if not check(x ~= nil, "KDPOINT %s has a point to click", label) then return end
            return request(string.format("click %d %d", x, y)), 40, "click " .. label
        end)
        step("kinds: settle " .. label, function() return msAfter(1.2), 4 end)
    end
    local function shot(label) step("kinds: shot " .. label, function() return request("shot " .. label), 30, "screenshot " .. label end) end
    local function ddOpen() return try(function() return core().ui.dropdown.isOpen(S.D) end) == true end
    local function focusId() return mod("screen").stats().focus end
    local function textOf(w, part) return try(function() return w[part]:GetText():ToString() end) end

    local function build(theme)
        local ui = core().ui
        S.changes, S.clears, S.cancels, S.confirms = {}, 0, 0, 0
        S.W = ui.screen.open{ id = "kd9", size = { w = 1000, h = 600 }, theme = theme }
        local opts = {}
        for i = 1, 15 do opts[i] = { text = "OPTION " .. i, count = (i == 4) and 0 or i * 3 } end
        S.D = ui.dropdown.create{ id = "kd9.dd", options = opts, selected = 1, place = { screen = S.W, absolute = { anchor = "top-left", x = 0, y = 0 } },
            onChange = function(_, i, t) S.changes[#S.changes + 1] = i .. ":" .. t end, tooltip = "PICK ONE OF FIFTEEN OPTIONS." }
        S.F = ui.filterline.create{ id = "kd9.fl", shown = 2, total = 6, filters = { "CATEGORY: UI" }, onClear = function() S.clears = S.clears + 1 end,
            place = { screen = S.W, absolute = { anchor = "top-left", x = 0, y = 80 } } }
        S.B = ui.button.create{ id = "kd9.tip", label = "HOVER ME", tooltip = "A TOOLTIP IN THE WINDOW'S THEME.", onClick = function() end,
            place = { screen = S.W, absolute = { anchor = "top-left", x = 0, y = 140 } } }
        S.bad = {}
    end
    local function close()
        local ui = core().ui
        for _, h in ipairs({ S.D, S.F, S.B }) do pcall(function() if S.D == h then ui.dropdown.remove(h) elseif S.F == h then ui.filterline.remove(h) else ui.button.remove(h) end end) end
        pcall(ui.screen.close, S.W)
        S.W, S.D, S.F, S.B = nil, nil, nil, nil
    end

    -- Design language ticket 56: which button draws the focus frame in a confirm, per input mode. What is drawn is read
    -- from the button's own Normal brush (Polar Night's focused state: a 2-unit accent outline; unfocused 1 unit).
    local function drawn(id)
        local e, w = el(id), live(id)
        local o = w and try(function() return w.Btn.WidgetStyle.Normal.OutlineSettings end)
        local width = o and try(function() return tonumber(o.Width) end)
        local col = o and try(function() local c = o.Color.SpecifiedColor return string.format("%.3f,%.3f,%.3f", c.R, c.G, c.B) end)
        return { flat = e ~= nil and e.flatOn == true, frame = e ~= nil and e.frameOn == true, w = width, c = col }
    end
    local function focusLog(theme, label)
        local c, o = drawn("#confirm:cancel"), drawn("#confirm:ok")
        local st = { mode = mod("focus")._mode(), focus = focusId(), cancel = c, ok = o, open = core().ui.confirm.isOpen() }
        say("KDFOCUSLOG %s %s mode=%s focus=%s cancel flatOn=%s frameOn=%s outline=%s (%s) ok flatOn=%s frameOn=%s outline=%s (%s)", theme, label,
            tostring(st.mode), tostring(st.focus), tostring(c.flat), tostring(c.frame), tostring(c.w), tostring(c.c),
            tostring(o.flat), tostring(o.frame), tostring(o.w), tostring(o.c))
        return st
    end
    -- want: { mode, focus ("cancel" | "ok"), marked ("cancel" | "ok" | nil: none) }. The frame is judged in Polar Night
    -- only (Nightmare's focus look is the game's selection material: the shot shows it).
    local function focusCheck(theme, label, st, want)
        local ok = st.open and st.mode == want.mode and st.focus == "#confirm:" .. want.focus
        if theme == "polar-night" then
            for _, b in ipairs({ "cancel", "ok" }) do
                -- the one-button form hides CANCEL: not judged
                if not (want.single and b == "cancel") then
                    local d = st[b]
                    ok = ok and d.frame == (want.marked == b) and d.w == (want.marked == b and 2 or 1)
                end
            end
        end
        check(ok, "KDFOCUS %s %s: mode %s, focus %s, frame on %s", theme, label, tostring(st.mode), tostring(st.focus),
            theme == "polar-night" and (st.cancel.frame and "cancel" or st.ok.frame and "ok" or "none") or "(not judged)")
    end
    local function openTwo()
        core().ui.confirm.open{ title = "DELETE THIS PRESET?", text = "THE PRESET AND ITS VALUES GO FOR GOOD. THIS CAN'T BE UNDONE.",
            confirm = "DELETE", screen = S.W, onConfirm = function() end }
    end
    local function openSingle()
        core().ui.confirm.open{ title = "ABOUT THIS MOD", text = "A DIALOG THAT ONLY INFORMS.", confirm = "CLOSE", cancel = false, screen = S.W }
    end
    local function away()
        step("kinds: focus pointer away", function()
            local w = screenW("kd9")
            local r = w and absR(w)
            if not check(r ~= nil, "KDPOINT the window has a corner to rest the pointer on") then return end
            return request(string.format("move %d %d", math.floor(r.r - 40), math.floor(r.b - 40))), 30, "move the pointer away"
        end)
        step("kinds: focus pointer settle", function() return msAfter(0.6), 3 end)
    end
    -- One open by keys (pad: with the gamepad device override; the key press sets the keys mode), read at once and after
    -- a second; a two-button form then steps right to the action button.
    local function keyCase(theme, label, open, pad, single)
        local first = single and "ok" or "cancel"
        away()
        if pad then step("kinds: focus pad override " .. theme, function() core().ui.debug.device("gamepad") end) end
        key("DOWN", "focus " .. label .. " mode " .. theme)
        step("kinds: focus open " .. label .. " " .. theme, function()
            open()
            focusCheck(theme, label .. " at the open", focusLog(theme, label .. " at the open"), { mode = "keys", focus = first, marked = first, single = single })
            return msAfter(1.2), 3
        end)
        step("kinds: focus read " .. label .. " " .. theme, function()
            focusCheck(theme, label .. " after a second", focusLog(theme, label .. " after a second"), { mode = "keys", focus = first, marked = first, single = single })
        end)
        shot("kd-focus-" .. label .. "-" .. theme)
        if not single then
            key("RIGHT", "focus " .. label .. " right " .. theme)
            step("kinds: focus right " .. label .. " " .. theme, function()
                focusCheck(theme, label .. " after RIGHT", focusLog(theme, label .. " after RIGHT"), { mode = "keys", focus = "ok", marked = "ok" })
            end)
            shot("kd-focus-" .. label .. "-right-" .. theme)
        end
        key("ESCAPE", "focus " .. label .. " close " .. theme)
        if pad then step("kinds: focus pad override off " .. theme, function() core().ui.debug.device(nil) end) end
    end
    -- Mod Manager's catalog trust prompt, as it builds it (catdialog.lua): its own window, DECLINE (standard) then ACCEPT AND
    -- ADD (primary), focus on DECLINE. Core's part: DECLINE draws the frame beside the primary button's light face.
    local function trustCase(theme)
        away()
        key("DOWN", "focus trust mode " .. theme)
        step("kinds: focus trust open " .. theme, function()
            local ui = core().ui
            S.T = ui.screen.open{ id = "kdtrust", theme = theme, title = "Add Catalog", size = { w = 900, h = 420 } }
            local acts = ui.row.create{ id = "kdtrust.acts", place = { screen = S.T, corner = "top-left" } }
            S.decline = ui.button.create{ id = "kdtrust.decline", label = "DECLINE", place = { row = acts }, onClick = function() end }
            ui.button.create{ id = "kdtrust.accept", label = "ACCEPT AND ADD", place = { row = acts }, variant = "primary", onClick = function() end }
            ui.focus(S.decline)
            return msAfter(1.2), 3
        end)
        step("kinds: focus trust read " .. theme, function()
            local d, a = drawn("kdtrust.decline"), drawn("kdtrust.accept")
            check(mod("focus")._mode() == "keys" and focusId() == "kdtrust.decline" and d.frame and d.w == 2 and not a.frame,
                "KDFOCUS %s trust: mode %s, focus %s, DECLINE frame %s (%s), ACCEPT AND ADD frame %s (%s)", theme, tostring(mod("focus")._mode()),
                tostring(focusId()), tostring(d.frame), tostring(d.w), tostring(a.frame), tostring(a.w))
        end)
        shot("kd-focus-trust-" .. theme)
        step("kinds: focus trust close " .. theme, function() core().ui.screen.close(S.T) return msAfter(0.8), 3 end)
    end
    local function focusProbe(theme)
        if theme == "polar-night" then trustCase(theme) end
        keyCase(theme, "keys", openTwo)
        keyCase(theme, "pad", openTwo, true)
        keyCase(theme, "one", openSingle, false, true)
        step("kinds: focus mouse button " .. theme, function()
            S.M = core().ui.button.create{ id = "kd9.open", label = "OPEN CONFIRM", onClick = openTwo,
                place = { screen = S.W, absolute = { anchor = "top-left", x = 0, y = 200 } } }
            return msAfter(0.8), 3
        end)
        click("focus mouse open " .. theme, at("kd9.open", "Btn"))
        step("kinds: focus mouse read " .. theme, function()
            focusCheck(theme, "mouse", focusLog(theme, "mouse"), { mode = "mouse", focus = "cancel" })
        end)
        shot("kd-focus-mouse-" .. theme)
        key("ESCAPE", "focus mouse close " .. theme)
        step("kinds: focus mouse button off " .. theme, function() core().ui.button.remove(S.M) end)
    end

    -- ---------------------------------------------------------------- the perk menu step (story 16)
    local PERK_BTNS = { "UI_Button_Master", "UI_Button_Master_1", "UI_Button_Master_2", "UI_Button_Master_3", "UI_Button_Master_4",
        "UI_Button_Master_5", "UI_Button_Master_6", "UI_Button_Master_7", "UI_Button_Master_8", "UI_Button_Master_89", "UI_Button_Master_104" }
    local function inViewport(short)
        local out = {}
        for _, w in ipairs(FindAllOf(short) or {}) do
            if try(function() return w:IsValid() end) and try(function() return w:IsInViewport() end) then out[#out + 1] = w end
        end
        return out
    end
    -- the title menu's button with this text and a drawn rect, found again each time (never kept): its click point, the count of buttons with the text
    local function menuButton(text)
        local mm = inViewport("MainMenu_C")[1]
        if not mm then return nil, nil, 0 end
        local found, pt = 0, nil
        for _, n in ipairs(PERK_BTNS) do
            local b = try(function() return mm[n] end)
            if b and try(function() return b:IsValid() end) and textOf(b, "ButtonText") == text then
                found = found + 1
                local r = absR(b)
                if r and r.r > r.l and r.b > r.t and not pt then pt = { centre(r) } end
            end
        end
        return pt and pt[1], pt and pt[2], found
    end
    local function perkPoint() local x, y = menuButton("PERKS") return x, y end
    -- W_MainFrame_C is created at the character's BeginPlay and kept (Collapsed while the tree is closed, V8.3.3 BP_HexTree_AC), so
    -- "open" is a visible one in the viewport, never merely one in the viewport. 0 Visible, 1 Collapsed, 2 Hidden, 3 HitTestInvisible, 4 SelfHitTestInvisible
    local function isShown(vis) return vis == 0 or vis == 3 or vis == 4 end
    local function perkWindows(all)
        local out = {}
        for _, w in ipairs(inViewport("W_MainFrame_C")) do
            if all or isShown(try(function() return w:GetVisibility() end)) then out[#out + 1] = w end
        end
        return out
    end

    function KD.perkMenu()
        local KEY = LOW .. ".ui.theme"
        local P = {}
        for _, theme in ipairs({ "polar-night", "nightmare" }) do
            step("perkmenu: setting " .. theme, function()
                if P.prev == nil then local p = ModRef:GetSharedVariable(KEY) P.prev = type(p) == "string" and p or "auto" end
                local ok, err = pcall(core().settings.setFor, CORE, "theme", theme)
                if not (ok and err ~= false) then say("PERKTHEME setFor failed (%s); the shared variable instead", tostring(err)) ModRef:SetSharedVariable(KEY, theme) end
                return msAfter(1.5), 4
            end)
            -- the PERKS button may sit on another page of the menu: CUSTOMIZE first when it has no rect
            step("perkmenu: page " .. theme, function()
                local x = perkPoint()
                P.viaCustomize = false
                if x then return end
                local cx, cy = menuButton("CUSTOMIZE")
                if cx == nil then check(false, "PERKPAGE %s PERKS has no rect and CUSTOMIZE has no point to click", theme) return end
                P.viaCustomize = true
                return request(string.format("click %d %d", cx, cy)), 40, "click customize"
            end)
            step("perkmenu: settle page " .. theme, function() return msAfter(P.viaCustomize and 1.5 or 0.1), 4 end)
            step("perkmenu: click " .. theme, function()
                local x, y = perkPoint()
                local _, _, n = menuButton("PERKS")
                P.found, P.before, P.beforeAll = n, #perkWindows(), #perkWindows(true)
                if x == nil then check(false, "PERKMENU %s no click: PERKS buttons found %d, none with a rect, perk windows shown %d of %d", theme, n, P.before, P.beforeAll) P.noClick = true return end
                P.noClick = false
                return request(string.format("click %d %d", x, y)), 40, "click perks"
            end)
            step("perkmenu: settle open " .. theme, function() return msAfter(2.0), 5 end)
            step("perkmenu: read " .. theme, function()
                local ws = perkWindows()
                local w = ws[1]
                local parent = w and try(function() return w:GetClass():GetSuperStruct():GetFName():ToString() end) or "none"
                local vis = w and try(function() return w:GetVisibility() end)
                local r = w and absR(w)
                P.open = #ws
                local drawn = r and r.r > r.l and r.b > r.t
                -- ESlateVisibility: 0 Visible, 1 Collapsed, 2 Hidden, 3 HitTestInvisible, 4 SelfHitTestInvisible
                local visible = isShown(vis)
                if P.noClick then say("PERKMENU %s skipped: the click had no point", theme) return end
                check(#ws == 1 and parent == "NNPerkMenuWidget" and visible and drawn,
                    "PERKMENU %s opened by the PERKS click: %d shown in the viewport (before %d shown of %d), parent %s, visibility %s, rect %s (buttons found %d)", theme,
                    #ws, P.before or -1, P.beforeAll or -1, parent, tostring(vis), rs(r), P.found or -1)
            end)
            shot("th-perkmenu-" .. theme)
            key("ESCAPE", "perk menu " .. theme)
            step("perkmenu: closed " .. theme, function()
                local n, menuUp = #perkWindows(), #inViewport("MainMenu_C")
                if P.noClick then return end
                check(n == 0 and menuUp >= 1, "PERKCLOSE %s ESC closed the perk menu: %d shown perk windows left (of %d), title menu %s", theme, n, #perkWindows(true), menuUp >= 1 and "back" or "gone")
                -- test hygiene, not a fix: a menu ESC left open is closed through the game's own toggle so the next theme starts closed
                if n > 0 then
                    for _, ac in ipairs(FindAllOf("BP_HexTree_AC_C") or {}) do
                        pcall(function() if ac:IsValid() then ac["FOpen Close Hex Tree"](ac, true, 0) end end)
                    end
                    say("PERKCLEAN %s the perk menu was closed through BP_HexTree_AC:FOpen Close Hex Tree (ESC had not)", theme)
                end
            end)
            step("perkmenu: settle close " .. theme, function() return msAfter(1.0), 3 end)
        end
        step("perkmenu: setting back", function()
            local prev = P.prev or "auto"
            local ok, err = pcall(core().settings.setFor, CORE, "theme", prev)
            if not (ok and err ~= false) then ModRef:SetSharedVariable(KEY, prev) end
            say("PERKTHEME put back to %s", prev)
        end)
    end

    -- Design language ticket 56: the kinds scenario, KD.steps alone (the menu scenario runs the same steps after its own):
    -- windows open only over the title-screen menu, so past the press-any-key screen first.
    function KD.build()
        local UI = core().ui
        X.waitWorld("menu1", "NewMainMenu", 120)
        local function inViewportAny(short) return #inViewport(short) > 0 end
        step("kinds: startup screen", function()
            local deadline = os.clock() + 60
            return function() return inViewportAny("UI_Startup_C") or inViewportAny("MainMenu_C") or os.clock() > deadline end, 65, "startup screen"
        end)
        step("kinds: startup settle", function() return msAfter(2), 4 end)
        step("kinds: startup", function()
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
        step("kinds: menu settle", function() return msAfter(3), 6 end)
        KD.steps()
    end

    function KD.steps()
        KD.cases("pieces")
        for _, theme in ipairs({ "polar-night", "nightmare" }) do
            step("kinds: open " .. theme, function()
                build(theme)
                return msAfter(1.5), 4
            end)
            -- DDMOUSE: a real click opens the list under the control; a real click on option 6 chooses it
            click("drop-down " .. theme, at("kd9.dd", "Btn"))
            step("kinds: dd open " .. theme, function()
                local rec = mod("common").windows["#dd"]
                local ctl, card = absR(live("kd9.dd")), absR(try(function() return screenW("#dd").Card end))
                S.open1 = ddOpen()
                S.under = ctl and card and card.t >= ctl.b - 1 and math.abs(card.l - ctl.l) <= 2
                S.ddTheme = rec and mod("common").themeOfWindow(rec).name
                say("KDDDPLACE %s control %s list %s theme %s", theme, rs(ctl), rs(card), tostring(S.ddTheme))
                return msAfter(0.6), 2
            end)
            shot("th-dd-open-" .. theme)
            click("option 6 " .. theme, at("#dd:o6", "Btn"))
            step("kinds: ddmouse " .. theme, function()
                local i, t, c = core().ui.dropdown.get(S.D)
                local w = live("kd9.dd")
                local shown = w and textOf(w, "Value")
                check(S.open1 and S.under and S.ddTheme == theme and not ddOpen() and i == 6 and t == "OPTION 6" and c == 18 and shown == "OPTION 6"
                    and #S.changes == 1 and S.changes[1] == "6:OPTION 6",
                    "DDMOUSE %s opened %s under %s, option 6 chosen (%s %s), closed shows '%s', onChange %d (%s)", theme, tostring(S.open1), tostring(S.under),
                    tostring(i), tostring(t), tostring(shown), #S.changes, table.concat(S.changes, ","))
                core().ui.focus(S.D)
                return msAfter(0.6), 2
            end)
            -- DDPAD: Enter opens (focus on the current option), Down twice, Enter chooses; then Enter, Escape: no change
            key("ENTER", "dd open " .. theme)
            step("kinds: ddpad open " .. theme, function() S.padOpen, S.padFocus = ddOpen(), focusId() return msAfter(0.3), 2 end)
            key("DOWN", "dd down 1 " .. theme)
            key("DOWN", "dd down 2 " .. theme)
            key("ENTER", "dd choose " .. theme)
            step("kinds: ddpad chosen " .. theme, function()
                S.padIdx, S.padChanges, S.padClosed = core().ui.dropdown.get(S.D), #S.changes, not ddOpen()
                return msAfter(0.3), 2
            end)
            key("ENTER", "dd reopen " .. theme)
            step("kinds: ddpad reopened " .. theme, function() S.padOpen2 = ddOpen() return msAfter(0.3), 2 end)
            key("ESCAPE", "dd escape " .. theme)
            step("kinds: ddpad " .. theme, function()
                local i = core().ui.dropdown.get(S.D)
                check(S.padOpen and S.padFocus == "#dd:o6" and S.padIdx == 8 and S.padChanges == 2 and S.padClosed and S.padOpen2 and not ddOpen()
                    and i == 8 and #S.changes == 2 and focusId() == "kd9.dd",
                    "DDPAD %s Enter opened (focus %s), Down x2, Enter chose %s (onChange %d); Enter, Escape: no change (%s), focus back on %s", theme,
                    tostring(S.padFocus), tostring(S.padIdx), S.padChanges, tostring(i), tostring(focusId()))
            end)
            -- DDOUTSIDE: a click outside the list closes it with no change
            click("drop-down again " .. theme, at("kd9.dd", "Btn"))
            step("kinds: outside open " .. theme, function() S.outOpen = ddOpen() return msAfter(0.3), 2 end)
            click("outside the list " .. theme, function()
                local w = screenW("#dd")
                local r = w and absR(w)
                if r then return math.floor(r.r - 40), math.floor(r.b - 40) end
            end)
            step("kinds: ddoutside " .. theme, function()
                local i = core().ui.dropdown.get(S.D)
                check(S.outOpen and not ddOpen() and i == 8 and #S.changes == 2, "DDOUTSIDE %s closed, no change (%s), onChange %d", theme, tostring(i), #S.changes)
            end)
            -- FILTERLINE: the texts, one plate, CLEAR; the R key runs nothing (UI design system story 38: the pad's right stick clears); no filter: no plate, no CLEAR
            step("kinds: filterline " .. theme, function()
                local w = live("kd9.fl")
                local txt = w and table.concat({ textOf(w, "Pre") or "?", textOf(w, "Shown") or "?", textOf(w, "Mid") or "?", textOf(w, "Total") or "?", textOf(w, "Post") or "" })
                local plates = 0
                for i = 0, 7 do if w and try(function() return w["Plate" .. i]:GetVisibility() end) ~= 1 then plates = plates + 1 end end
                local clear = live("#clear:kd9.fl")
                S.flText, S.flPlates, S.flClear = txt, plates, clear ~= nil and try(function() return clear:GetVisibility() end) ~= 1
                core().ui.focus(S.D)
                return msAfter(0.4), 2
            end)
            key("R", "r clears " .. theme)
            step("kinds: filter none " .. theme, function()
                S.flClears = S.clears
                core().ui.filterline.set(S.F, { shown = 6, filters = {} })
                return msAfter(0.6), 2
            end)
            key("R", "r with no filter " .. theme)
            step("kinds: filterline check " .. theme, function()
                local w = live("kd9.fl")
                local plates = 0
                for i = 0, 7 do if w and try(function() return w["Plate" .. i]:GetVisibility() end) ~= 1 then plates = plates + 1 end end
                local clear = live("#clear:kd9.fl")
                local noClear = clear == nil or try(function() return clear:GetVisibility() end) == 1
                local txt = w and (textOf(w, "Pre") or "?") .. (textOf(w, "Shown") or "?") .. (textOf(w, "Mid") or "?") .. (textOf(w, "Total") or "?")
                check(S.flText == "Showing 2 of 6" and S.flPlates == 1 and S.flClear and S.flClears == 0 and txt == "Showing 6 of 6" and plates == 0 and noClear and S.clears == 0,
                    "FILTERLINE %s '%s' %d plate, CLEAR %s, R onClear %d; none: '%s' %d plates, CLEAR %s, R %d", theme, tostring(S.flText), S.flPlates,
                    tostring(S.flClear), S.flClears, tostring(txt), plates, noClear and "hidden" or "shown", S.clears)
            end)
            focusProbe(theme)
            -- CONFIRM: in the window's theme, CANCEL focused, Enter: onCancel once after the close
            step("kinds: confirm open " .. theme, function()
                core().ui.confirm.open{ title = "DELETE THIS PRESET?", text = "THE PRESET AND ITS VALUES GO FOR GOOD. THIS CAN'T BE UNDONE.",
                    confirm = "DELETE", screen = S.W, onConfirm = function() S.confirms = S.confirms + 1 end,
                    onCancel = function() S.cancels = S.cancels + 1; S.cancelOpen = core().ui.confirm.isOpen() end }
                return msAfter(1.0), 3
            end)
            step("kinds: confirm read " .. theme, function()
                local rec = mod("common").windows["#confirm"]
                S.cfTheme = rec and mod("common").themeOfWindow(rec).name
                S.cfFocus = focusId()
                S.cfOpen = core().ui.confirm.isOpen()
                focusLog(theme, "CONFIRM")
            end)
            shot("th-confirm-" .. theme)
            key("ENTER", "confirm cancel " .. theme)
            step("kinds: confirm " .. theme, function()
                check(S.cfOpen and S.cfTheme == theme and S.cfFocus == "#confirm:cancel" and S.cancels == 1 and S.confirms == 0 and S.cancelOpen == false
                    and not core().ui.confirm.isOpen(),
                    "CONFIRM %s opened in %s, CANCEL focused (%s), Enter: onCancel %d after the close, onConfirm %d", theme, tostring(S.cfTheme),
                    tostring(S.cfFocus), S.cancels, S.confirms)
            end)
            -- CONFIRM1 (design language v1 story 42): the one-button form, cancel = false: only the confirm button (CLOSE), focused, one
            -- close hint; Escape, a click on the button and a click outside each run onConfirm once; then the two-button form again
            local function openOne(label, noCallback)
                step("kinds: confirm1 open " .. label .. " " .. theme, function()
                    if label == "a" then S.one = 0 end -- at run time, per theme (the steps are queued before any runs)
                    core().ui.confirm.open{ title = "ABOUT THIS MOD", text = "A LONG DESCRIPTION THAT ONLY INFORMS, SO THERE IS NOTHING TO CANCEL.",
                        confirm = "CLOSE", cancel = false, screen = S.W,
                        onConfirm = (not noCallback) and function() S.one = S.one + 1; S.oneOpen = core().ui.confirm.isOpen() end or nil }
                    return msAfter(1.0), 3
                end)
            end
            openOne("a")
            step("kinds: confirm1 read " .. theme, function()
                local els = mod("common").els
                local okEl, cEl = els["#confirm:ok"], els["#confirm:cancel"]
                local wOk, wC = live("#confirm:ok"), live("#confirm:cancel")
                local bar = mod("hints")._byWindow["#confirm"]
                S.c1 = { focus = focusId(), okVis = okEl and okEl.visible, cVis = cEl and cEl.visible,
                    wOk = wOk and try(function() return wOk:GetVisibility() end), wC = wC and try(function() return wC:GetVisibility() end),
                    items = bar and #bar.items, back = bar and bar.backKey }
                focusLog(theme, "CONFIRM1")
            end)
            shot("th-confirm1-" .. theme)
            key("LEFT", "confirm1 left " .. theme) -- the hidden CANCEL is no focus target
            key("TAB", "confirm1 tab " .. theme)
            step("kinds: confirm1 nav read " .. theme, function() S.c1.focusAfter = focusId() S.c1.open = core().ui.confirm.isOpen() end)
            key("ESCAPE", "confirm1 escape " .. theme)
            step("kinds: confirm1 escape check " .. theme, function()
                local c = S.c1
                check(c.focus == "#confirm:ok" and c.okVis ~= false and c.cVis == false and c.wC == 1 and c.wOk ~= 1 and (theme == "nightmare" and c.items == nil or c.items == 0 and c.back == "close")
                    and c.focusAfter == "#confirm:ok" and c.open and S.one == 1 and S.oneOpen == false and not core().ui.confirm.isOpen(),
                    "CONFIRM1 %s one button: focus %s, ok visible %s (widget %s), cancel visible %s (widget %s), %s hint items (nightmare draws no bar), B %s; Escape: onConfirm %d after the close",
                    theme, tostring(c.focus), tostring(c.okVis), tostring(c.wOk), tostring(c.cVis), tostring(c.wC), tostring(c.items), tostring(c.back), S.one)
            end)
            openOne("b")
            click("confirm1 button " .. theme, at("#confirm:ok", "Btn"))
            step("kinds: confirm1 click check " .. theme, function()
                check(S.one == 2 and S.oneOpen == false and not core().ui.confirm.isOpen(), "CONFIRM1 %s a click on the button: onConfirm %d (want 2), closed %s", theme, S.one, tostring(not core().ui.confirm.isOpen()))
            end)
            openOne("c")
            click("confirm1 outside " .. theme, function()
                local w = screenW("#confirm")
                local r = w and absR(w)
                if r then return math.floor(r.r - 40), math.floor(r.b - 40) end
            end)
            step("kinds: confirm1 outside check " .. theme, function()
                check(S.one == 3 and S.oneOpen == false and not core().ui.confirm.isOpen(), "CONFIRM1 %s a click outside: onConfirm %d (want 3), closed %s", theme, S.one, tostring(not core().ui.confirm.isOpen()))
            end)
            openOne("d")
            step("kinds: confirm1 close() " .. theme, function() core().ui.confirm.close() return msAfter(0.5), 2 end)
            step("kinds: confirm1 close() check " .. theme, function()
                check(S.one == 4 and S.oneOpen == false and not core().ui.confirm.isOpen(), "CONFIRM1 %s close(): onConfirm %d (want 4), closed %s", theme, S.one, tostring(not core().ui.confirm.isOpen()))
            end)
            openOne("e", true)
            key("ENTER", "confirm1 enter without onConfirm " .. theme)
            step("kinds: confirm1 enter check " .. theme, function()
                check(S.one == 4 and not core().ui.confirm.isOpen(), "CONFIRM1 %s Enter on the button, no onConfirm given: closed %s, no callback ran (%d)", theme, tostring(not core().ui.confirm.isOpen()), S.one)
            end)
            step("kinds: confirm2 open " .. theme, function()
                S.cancels, S.confirms = 0, 0
                core().ui.confirm.open{ title = "DELETE THIS PRESET?", text = "TWO BUTTONS AGAIN.", confirm = "DELETE", screen = S.W,
                    onConfirm = function() S.confirms = S.confirms + 1 end, onCancel = function() S.cancels = S.cancels + 1 end }
                return msAfter(1.0), 3
            end)
            step("kinds: confirm2 read " .. theme, function()
                local els = mod("common").els
                local wC = live("#confirm:cancel")
                local bar = mod("hints")._byWindow["#confirm"]
                check(focusId() == "#confirm:cancel" and els["#confirm:cancel"].visible ~= false and wC ~= nil and try(function() return wC:GetVisibility() end) ~= 1
                    and (theme == "nightmare" and bar == nil or bar ~= nil and bar.backKey == "cancel" and #bar.items == 1),
                    "CONFIRM2 %s the two-button form again after a one-button one: both buttons, focus %s, B %s", theme, tostring(focusId()), bar and tostring(bar.backKey) or "no bar")
            end)
            shot("th-confirm2-" .. theme)
            key("ENTER", "confirm2 cancel " .. theme)
            step("kinds: confirm2 check " .. theme, function()
                check(S.cancels == 1 and S.confirms == 0 and not core().ui.confirm.isOpen(), "CONFIRM2 %s Enter cancels: onCancel %d, onConfirm %d", theme, S.cancels, S.confirms)
            end)
            -- TIPLOOK: the button's tooltip widget is the theme's; hovered for the shot
            step("kinds: tiplook " .. theme, function()
                local w = live("kd9.tip")
                local tw = w and try(function() return w.Btn.ToolTipWidget end)
                local cls = tw and try(function() return tw:GetFullName() end) or "none"
                local want = theme == "nightmare" and "W_ToolTip3_C" or ("WBP_" .. CORE .. "Tooltip_C")
                check(cls:find(want, 1, true) ~= nil, "TIPLOOK %s the button's tooltip widget is %s (%s)", theme, want, cls:match("^%S+") or cls)
            end)
            step("kinds: hover tip " .. theme, function()
                local x, y = at("kd9.tip", "Btn")()
                if not check(x ~= nil, "KDPOINT tooltip button has a point") then return end
                return request(string.format("move %d %d", x, y)), 30, "move to the tooltip button"
            end)
            step("kinds: tip delay " .. theme, function() return msAfter(1.6), 4 end)
            shot("th-tip-" .. theme)
            step("kinds: close " .. theme, function()
                close()
                return msAfter(0.8), 3
            end)
        end
        -- PERKMENU (game update V8.3.3 story 16): the perk tree window (W_MainFrame_C, parent NNPerkMenuWidget on V8.3.3) opened
        -- by a real click on the title menu's PERKS button, per theme: one in the viewport, its parent, visible, a rect; a
        -- shot th-perkmenu-<theme>; ESC closes it. Nothing is fixed here: a break is recorded with what the click did.
        KD.perkMenu()
        step("kinds: done", function()
            local s = mod("dropdown").stats()
            check(s.throws == 0, "KDSTATS drop-down opens %d, chooses %d, changes %d, placed %d, flipped %d, throws %d", s.opens, s.chooses, s.changes, s.placed, s.flipped, s.throws)
        end)
    end

    return KD
end
