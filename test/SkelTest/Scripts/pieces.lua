-- <Core>SkelTest's part for core story 55 (shared UI pieces: fixed windows, tabs, key hints, popups), loaded by
-- main.lua with dofile (main.lua is at Lua's 200-locals limit). Takes main.lua's helpers and returns:
--   cases(phase)   the pc-* bad-input cases of every new function: shapes that raise (nothing is made) and handles; with
--                  phase "pieces" (the menu scenario: windows open only over the title-screen menu, which bad-input
--                  never shows) also the cases that need a window
--   steps()        the menu scenario's story 55 steps (1280x720 in the VM), each matrix row a logged check:
--                  FIXSIZE (a 1000x580 card keeps its rectangle while its content grows 1 -> 20 lines; one clip WARN),
--                  FIXBIG (3840x2160 clamped to the viewport less the margin; one WARN), TABKEY (E E Q from a list row:
--                  3 1 3), TABTYPE, TABOFF, TABFOCUS (Up to the tabs, Right: underline=2 selected=1; A selects),
--                  HINTDEV keyboard / gamepad (the glyph textures the hint widgets show, through debug.device),
--                  HINTNOBACK, HINTBACK close (a real click on B BACK), DISMISS close, DISMISSCARD open,
--                  DISMISSCOMMIT commit-before-close, NODISMISS open; shots pc-tabs, pc-hints-kb, pc-hints-pad.
--                  Then the game-screen keys (the 2026-11-23 Spec Change Log entry): a keyed tab bar and a core text box
--                  on createServer, a real click on START GAME, GAMEARM (the native preprocessor armed), GAMETABKEY 3 1 3
--                  (real E E Q), GAMETABTYPE nochange (a real click into the text box, then Q), a real click on Back;
--                  shot pc-game-tabs.
--   offThread(P)   the two natives off the game thread (Arm refused; Count answers: it touches no UObject)
-- Never keeps a UObject across steps: widgets are found again by their tags each time.
return function(X)
    local PC = {}
    local case, E, step, check, say, CORE = X.case, X.E, X.step, X.check, X.say, X.CORE
    local function core() return X.core() end
    local request, absR = X.request, X.absR
    local LOW = CORE:lower()
    local function v(o) if o == nil then return false end local ok, y = pcall(function() return o:IsValid() end) return ok and y == true end
    local function try(fn) local ok, r = pcall(fn) if ok then return r end return nil end
    local function msAfter(sec) local t = os.clock() + sec return function() return os.clock() >= t end end
    local function mod(name) return require(LOW .. ".ui." .. name) end
    local function f(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
    local function rs(r) return r and string.format("(%.0f,%.0f)-(%.0f,%.0f)", r.l, r.t, r.r, r.b) or "?" end

    -- ---------------------------------------------------------------- bad input
    function PC.cases(phase)
        local P = phase .. "."
        step(phase .. ": pieces cases", function()
            local UI = core().ui
            local TC, SO, HC = LOW .. ".ui.tabs.create: ", LOW .. ".ui.screen.open: ", LOW .. ".ui.hints.create: "
            local function tabs(o) return function() return UI.tabs.create(o) end end
            local one = { { id = "a", label = "A" } }
            local fn = function() end
            case(P .. "pc-tabs-notable", "tabs.create(5)", f(UI.tabs.create, 5), E.err(TC .. "expected a table"))
            case(P .. "pc-tabs-unknown", "tabs.create{ tab = 1 }", tabs{ id = "pcx", tab = 1 }, E.err(TC .. "unknown key 'tab' (valid: id, keys, onReset, onSelect, place, selected, tabs)"))
            local nine = {}
            for i = 1, 9 do nine[i] = { id = "k" .. i, label = "K" } end
            case(P .. "pc-tabs-nine", "tabs.create{ 9 tabs }", tabs{ id = "pcx", tabs = nine, selected = "k1", onSelect = fn }, E.err(TC .. "tabs has 9 entries, 1 to 8 allowed"))
            case(P .. "pc-tabs-dup", "tabs.create{ a, a }", tabs{ id = "pcx", tabs = { { id = "a", label = "A" }, { id = "a", label = "B" } }, selected = "a", onSelect = fn },
                E.err(TC .. "tabs[2].id 'a' is used twice"))
            case(P .. "pc-tabs-seldis", "tabs.create{ selected disabled }", tabs{ id = "pcx", tabs = { { id = "a", label = "A" }, { id = "b", label = "B", disabled = true } }, selected = "b", onSelect = fn },
                E.err(TC .. "selected 'b' is disabled"))
            case(P .. "pc-tabs-selnone", "tabs.create{ selected unknown }", tabs{ id = "pcx", tabs = one, selected = "z", onSelect = fn }, E.err(TC .. "selected 'z' is not one of the tabs"))
            case(P .. "pc-tabs-id", "tabs.create{ tab id 'a b' }", tabs{ id = "pcx", tabs = { { id = "a b", label = "A" } }, selected = "a b", onSelect = fn }, E.err(TC .. "tabs[1].id must be a string of 1 to 32"))
            case(P .. "pc-tabs-label", "tabs.create{ label 33 bytes }", tabs{ id = "pcx", tabs = { { id = "a", label = ("L"):rep(33) } }, selected = "a", onSelect = fn }, E.err(TC .. "tabs[1].label is 33 bytes, 1 to 32 allowed"))
            case(P .. "pc-tabs-badge", "tabs.create{ badge 9 bytes }", tabs{ id = "pcx", tabs = { { id = "a", label = "A", badge = "123456789" } }, selected = "a", onSelect = fn }, E.err(TC .. "tabs[1].badge is 9 bytes, 0 to 8 allowed"))
            case(P .. "pc-tabs-tabkey", "tabs.create{ tab key x }", tabs{ id = "pcx", tabs = { { id = "a", label = "A", x = 1 } }, selected = "a", onSelect = fn }, E.err(TC .. "unknown key 'x' in tabs[1] (valid: badge, disabled, id, label)"))
            case(P .. "pc-tabs-onselect", "tabs.create{ onSelect = 5 }", tabs{ id = "pcx", tabs = one, selected = "a", onSelect = 5 }, E.err(TC .. "onSelect must be a function, got 5"))
            case(P .. "pc-tabs-keys", "tabs.create{ keys = 1 }", tabs{ id = "pcx", tabs = one, selected = "a", onSelect = fn, keys = 1 }, E.err(TC .. "keys must be a boolean or nil, got 1"))
            case(P .. "pc-tabs-hud", "tabs.create{ place hud }", tabs{ id = "pcx", tabs = one, selected = "a", onSelect = fn, place = { corner = "top-left" } }, E.err(LOW .. ".ui.tabs.create: tab bars need a host with a cursor"))
            case(P .. "pc-tabs-none-made", "text.create{ id = 'pcx' } after the refused creates [the id is free]", function()
                local h = UI.text.create{ id = "pcx", text = "x" }
                UI.text.remove(h)
                return true
            end, E.ret("true", function(r) return r[1] == true end))
            case(P .. "pc-tabs-select-forged", "tabs.select({}, 'a')", f(UI.tabs.select, {}, "a"), E.err(LOW .. ".ui.tabs.select: not a tab bar handle"))
            case(P .. "pc-tabs-selected-nil", "tabs.selected(nil)", f(UI.tabs.selected, nil), E.err(LOW .. ".ui.tabs.selected: expected a tab bar handle, got nil"))
            case(P .. "pc-tabs-setkeys-forged", "tabs.setKeys({}, true)", f(UI.tabs.setKeys, {}, true), E.err(LOW .. ".ui.tabs.setKeys: not a tab bar handle"))
            case(P .. "pc-tabs-remove-forged", "tabs.remove({})", f(UI.tabs.remove, {}), E.err(LOW .. ".ui.tabs.remove: not a tab bar handle"))
            case(P .. "pc-tabs-remove-two", "tabs.remove({}, 1)", f(UI.tabs.remove, {}, 1), E.err(LOW .. ".ui.tabs.remove: expected 1 arguments (handle), got 2"))
            case(P .. "pc-tabs-gap", "tabs.create{ tabs = { [1], [3] } }", tabs{ id = "pcx", tabs = { [1] = { id = "a", label = "A" }, [3] = { id = "c", label = "C" } }, selected = "a", onSelect = fn },
                E.err(TC .. "tabs must be a sequence (keys 1 to 2 without gaps), tabs[2] is missing"))
            case(P .. "pc-hints-notable", "hints.create(5)", f(UI.hints.create, 5), E.err(HC .. "expected a table"))
            case(P .. "pc-hints-nowin", "hints.create{ no place }", f(UI.hints.create, { id = "pch", items = {} }), E.err(HC .. "hints need a window"))
            case(P .. "pc-hints-menu", "hints.create{ place on the menu }", f(UI.hints.create, { id = "pch", place = { host = "menu", corner = "top-left" }, items = {} }), E.err(HC .. "hints need a window"))
            case(P .. "pc-hints-unknown", "hints.create{ item = 1 }", f(UI.hints.create, { id = "pch", item = 1 }), E.err(HC .. "unknown key 'item' (valid: back, helpLine, id, items, place)"))
            case(P .. "pc-hints-forgedwin", "hints.create{ screen = {} }", f(UI.hints.create, { id = "pch", place = { screen = {} }, items = {} }), E.err(HC .. "place.screen is not a window handle"))
            case(P .. "pc-hints-set-forged", "hints.set({}, {})", f(UI.hints.set, {}, {}), E.err(LOW .. ".ui.hints.set: not a hint bar handle"))
            case(P .. "pc-hints-remove-forged", "hints.remove(5)", f(UI.hints.remove, 5), E.err(LOW .. ".ui.hints.remove: expected a hint bar handle, got 5"))
            case(P .. "pc-hints-remove-two", "hints.remove(5, 1)", f(UI.hints.remove, 5, 1), E.err(LOW .. ".ui.hints.remove: expected 1 argument (handle), got 2"))
            case(P .. "pc-device-arg", "device(1)", f(UI.device, 1), E.err(LOW .. ".ui.device: expected 0 arguments, got 1"))
            case(P .. "pc-device-ok", "device()", f(UI.device), E.ret("'gamepad' or 'keyboard'", function(r) return r[1] == "gamepad" or r[1] == "keyboard" end))
            case(P .. "pc-debugdevice-bad", "debug.device('mouse')", f(UI.debug.device, "mouse"), E.err(LOW .. ".ui.debug.device: device must be nil, 'gamepad' or 'keyboard', got 'mouse'"))
            case(P .. "pc-debugdevice-two", "debug.device(nil, 1)", f(UI.debug.device, nil, 1), E.err(LOW .. ".ui.debug.device: expected 0 or 1 argument"))
            case(P .. "pc-size-w", "screen.open{ size = { w = 10 } }", f(UI.screen.open, { id = "pcs", size = { w = 10 } }), E.err(SO .. "size.w must be an integer from 320 to 3840, got 10"))
            case(P .. "pc-size-h", "screen.open{ size = { w = 1000 } }", f(UI.screen.open, { id = "pcs", size = { w = 1000 } }), E.err(SO .. "size.h must be an integer from 240 to 2160, got nil"))
            case(P .. "pc-size-key", "screen.open{ size = { w, h, d } }", f(UI.screen.open, { id = "pcs", size = { w = 1000, h = 500, d = 1 } }), E.err(SO .. "unknown key 'd' in size (valid: h, w)"))
            case(P .. "pc-dismiss-x", "screen.open{ dismiss = 'x' }", f(UI.screen.open, { id = "pcs", dismiss = "x" }), E.err(SO .. "dismiss must be 'outside' or nil, got 'x'"))
            case(P .. "pc-dismiss-close", "screen.open{ dismiss, close = false }", f(UI.screen.open, { id = "pcs", dismiss = "outside", close = false }), E.err(SO .. "dismiss = 'outside' needs close = true"))
            -- UI design system story 38 (one keyboard map): the new window actions
            for _, nm in ipairs({ "search", "details", "fulltext", "resetRow", "resetTab" }) do
                case(P .. "kb-action-" .. nm, "screen.open{ actions = { " .. nm .. " = 1 } }", f(UI.screen.open, { id = "pcs", actions = { [nm] = 1 } }), E.err(SO .. "actions." .. nm .. " must be a function, got 1"))
            end
            case(P .. "kb-action-ctrlf", "screen.open{ actions = { ctrlf = fn } }", f(UI.screen.open, { id = "pcs", actions = { ctrlf = fn } }), E.err(SO .. "unknown action 'ctrlf' (valid: details, fulltext, lb, rb, resetRow, resetTab, search, x, y)"))
            case(P .. "kb-action-printable", "screen.open{ actions = { r = fn } }", f(UI.screen.open, { id = "pcs", actions = { r = fn } }), E.err(SO .. "unknown action 'r' (valid: details, fulltext, lb, rb, resetRow, resetTab, search, x, y)"))
            case(P .. "pc-open-unknown", "screen.open{ modal = true }", f(UI.screen.open, { id = "pcs", modal = true }), E.err(SO .. "unknown key 'modal' (valid: actions, close, dismiss, eyebrow, helpLine, id, over, returnTo, size, theme, title)"))
            -- the game-screen key natives (core story 55's Spec Change Log entry)
            local nA, nC = CORE .. "_TabKeysArm", CORE .. "_TabKeysCount"
            local function A(...) return _G[nA](...) end
            local function Cn(...) return _G[nC](...) end
            case(P .. "pc-arm-none", nA .. "()", f(A), E.err(nA .. ": expected 1 argument (handle), got 0"))
            case(P .. "pc-arm-two", nA .. "(1, 2)", f(A, 1, 2), E.err(nA .. ": expected 1 argument (handle), got 2"))
            case(P .. "pc-arm-str", nA .. "(\"1\")", f(A, "1"), E.err(nA .. ": argument 1 (handle) must be an integer, got a string"))
            case(P .. "pc-arm-float", nA .. "(1.5)", f(A, 1.5), E.err(nA .. ": argument 1 (handle) must be an integer, got a float"))
            case(P .. "pc-arm-nil", nA .. "(nil)", f(A, nil), E.err(nA .. ": argument 1 (handle) must be an integer, got nil"))
            case(P .. "pc-arm-0", nA .. "(0)", f(A, 0), E.err(nA .. ": handle 0 is out of range"))
            case(P .. "pc-arm-2^53", nA .. "(2^53)", f(A, 1 << 53), E.err(nA .. ": handle 9007199254740992 is out of range"))
            case(P .. "pc-arm-unknown", nA .. "(123456789)", f(A, 123456789), E.err(nA .. ": handle 123456789 is not a live object (unknown or freed)"))
            case(P .. "pc-arm-notsub", nA .. "(<a handle of GameplayStatics' default object>)", function()
                local h = core().ref(StaticFindObject("/Script/Engine.Default__GameplayStatics"))
                local a, b = A(h)
                core().free(h)
                return a, b
            end, E.ret("nil, \"not a CommonInputSubsystem\"", function(r) return r[1] == nil and r[2] == "not a CommonInputSubsystem" end))
            case(P .. "pc-count-arg", nC .. "(1)", f(Cn, 1), E.err(nC .. ": expected 0 arguments, got 1"))
            case(P .. "pc-count-ok", nC .. "()", f(Cn), E.ret("two counts, armed, seen, y, x, back, delete, shift+delete, ctrl+f, f2, f1", function(r) -- core story 59: y, x appended; UI design system story 3: back; story 38: the five keyboard-map keys
                return r.n == 12 and tonumber(r[1]) ~= nil and tonumber(r[2]) ~= nil and (r[3] == "true" or r[3] == "false") and tonumber(r[4]) ~= nil
                    and tonumber(r[5]) ~= nil and tonumber(r[6]) ~= nil and tonumber(r[7]) ~= nil and tonumber(r[8]) ~= nil and tonumber(r[9]) ~= nil
                    and tonumber(r[10]) ~= nil and tonumber(r[11]) ~= nil and tonumber(r[12]) ~= nil end))
            case(P .. "pc-has", "core.has(ui.screen.size, ui.screen.dismiss, ui.tabs, ui.hints, ui.device)", function()
                local c = core()
                return c.has("ui.screen.size") and c.has("ui.screen.dismiss") and c.has("ui.tabs") and c.has("ui.hints") and c.has("ui.device")
            end, E.ret("true", function(r) return r[1] == true end))
        end)
        -- the cases that need a window run in the menu scenario (phase "pieces", PC.steps): bad-input never shows the
        -- title-screen menu (no key at the start screen), and a window opens only over it. The first open lets core
        -- start watching the menu; a refused one is tried again a moment later.
        if phase ~= "pieces" then return end
        step(phase .. ": pieces window", function()
            local ok, w = pcall(core().ui.screen.open, { id = "pcbad" })
            PC.bw = ok and w or nil
            if not ok then say("PCWIN first open refused (%s); trying again", tostring(w):match("^[^\n]*")) end
            return msAfter(1.5), 4
        end)
        step(phase .. ": pieces window cases", function()
            local UI = core().ui
            local TC, SO, HC = LOW .. ".ui.tabs.create: ", LOW .. ".ui.screen.open: ", LOW .. ".ui.hints.create: "
            local function tabs(o) return function() return UI.tabs.create(o) end end
            local one = { { id = "a", label = "A" } }
            local fn = function() end
            local W = PC.bw
            if not W then
                local ok, w = pcall(UI.screen.open, { id = "pcbad" })
                if not check(ok, "PCWIN a window opens at %s (%s)", phase, ok and "ok" or tostring(w):match("^[^\n]*")) then return end
                W = w
            end
            local L = UI.list.create{ id = "pcbad.l", place = { screen = W, corner = "top-left" }, size = { 300, 100 } }
            case(P .. "pc-tabs-inlist", "tabs.create{ place = { list } }", tabs{ id = "pcx", tabs = one, selected = "a", onSelect = fn, place = { list = L } }, E.err(TC .. "a tab bar goes on a host or in a panel, not in a list"))
            local h = UI.tabs.create{ id = "pcbad.t", place = { screen = W, corner = "top-left" }, tabs = { { id = "a", label = "A" }, { id = "b", label = "B" } }, selected = "a", onSelect = fn }
            case(P .. "pc-tabs-second-keyed", "a second keyed bar in the window", tabs{ id = "pcx", tabs = one, selected = "a", onSelect = fn, place = { screen = W, corner = "top-right" } },
                E.err(TC .. "window 'pcbad' already has a keyed tab bar 'pcbad.t'"))
            case(P .. "pc-tabs-dis-selected", "tabs.setDisabled(h, 'a', true) [selected]", f(UI.tabs.setDisabled, h, "a", true), E.err(LOW .. ".ui.tabs.setDisabled: tab 'a' is selected"))
            case(P .. "pc-tabs-select-unknown", "tabs.select(h, 'zz')", f(UI.tabs.select, h, "zz"), E.err(LOW .. ".ui.tabs.select: 'zz' is not a tab of tab bar 'pcbad.t'"))
            case(P .. "pc-tabs-setbadge-long", "tabs.setBadge(h, 'a', 9 bytes)", f(UI.tabs.setBadge, h, "a", "123456789"), E.err(LOW .. ".ui.tabs.setBadge: text is 9 bytes, 0 to 8 allowed"))
            case(P .. "pc-tabs-setkeys-str", "tabs.setKeys(h, 'on')", f(UI.tabs.setKeys, h, "on"), E.err(LOW .. ".ui.tabs.setKeys: on must be a boolean, got 'on'"))
            case(P .. "pc-tabs-setbadge-four", "tabs.setBadge(h, 'a', nil, 1)", f(UI.tabs.setBadge, h, "a", nil, 1), E.err(LOW .. ".ui.tabs.setBadge: expected 2 or 3 arguments (handle, id, text or nil), got 4"))
            case(P .. "pc-open-rb-keyed", "screen.open{ actions.rb } with a keyed bar", f(UI.screen.open, { id = "pcbad", actions = { rb = fn } }),
                E.err(SO .. "actions.lb and actions.rb can't be used while window 'pcbad' has a keyed tab bar 'pcbad.t'"))
            case(P .. "pc-hints-key-z", "hints.create{ key = 'z' }", f(UI.hints.create, { id = "pch", place = { screen = W }, items = { { key = "z", label = "Z" } } }),
                E.err(HC .. "items[1].key must be one of a, dpad, kb, lb, lbrb, rb, x, y, got 'z'"))
            case(P .. "pc-hints-disabled-num", "hints.create{ disabled = 1 }", f(UI.hints.create, { id = "pch", place = { screen = W }, items = { { key = "a", label = "A", disabled = 1 } } }),
                E.err(HC .. "items[1].disabled must be a boolean or nil, got 1"))
            -- UI design system story 49: kb is a key name or up to 3 keys joined by '+'
            local kbl = "must be a key name or up to 3 keys joined by '+' (for example 'del', 'f5', 'shift+del') or nil"
            local function kbBad(id, label, v, why, got)
                case(P .. id, "hints.create{ item kb = " .. label .. " }", f(UI.hints.create, { id = "pch", place = { screen = W }, items = { { key = "x", label = "X", kb = v } } }),
                    E.err(HC .. "items[1].kb " .. kbl .. " (" .. why .. "), got " .. got))
            end
            kbBad("kb-hint-nope", "'nope'", "nope", "unknown key 'nope'", "'nope'")
            kbBad("kb-hint-num", "5", 5, "not a string", "5")
            kbBad("kb-hint-empty", "''", "", "1 to 40 bytes", "''")
            kbBad("kb-hint-four", "'a+b+c+d'", "a+b+c+d", "at most 3 keys", "'a+b+c+d'")
            kbBad("kb-hint-twice", "'a+a'", "a+a", "key 'a' twice", "'a+a'")
            kbBad("kb-hint-plus", "'+'", "+", "empty key name (keys are joined by '+', the + key is 'plus')", "'+'")
            kbBad("kb-hint-trail", "'shift+'", "shift+", "empty key name (keys are joined by '+', the + key is 'plus')", "'shift+'")
            kbBad("kb-hint-space", "'a b'", "a b", "unknown key 'a?b'", "'a b'")
            case(P .. "kb-hint-table", "hints.create{ item kb = {} }", f(UI.hints.create, { id = "pch", place = { screen = W }, items = { { key = "x", label = "X", kb = {} } } }), E.err(HC .. "items[1].kb " .. kbl))
            case(P .. "kb-hint-long", "hints.create{ item kb = 41 bytes }", f(UI.hints.create, { id = "pch", place = { screen = W }, items = { { key = "x", label = "X", kb = string.rep("a", 41) } } }), E.err(HC .. "items[1].kb " .. kbl))
            case(P .. "pc-hints-gap", "hints.create{ items = { [1], [3] } }", f(UI.hints.create, { id = "pch", place = { screen = W }, items = { [1] = { key = "a", label = "A" }, [3] = { key = "x", label = "X" } } }),
                E.err(HC .. "items must be a sequence (keys 1 to 2 without gaps), items[2] is missing"))
            case(P .. "pc-hints-corner", "hints.create{ screen + corner }", f(UI.hints.create, { id = "pch", place = { screen = W, corner = "top-left" }, items = {} }), E.err(HC .. "hints need a window"))
            local nine2 = {}
            for i = 1, 9 do nine2[i] = { key = "a", label = "A" } end
            case(P .. "pc-hints-nine", "hints.create{ 9 items }", f(UI.hints.create, { id = "pch", place = { screen = W }, items = nine2 }), E.err(HC .. "items has 9 entries, at most 8"))
            UI.tabs.remove(h)
            local PN = UI.panel.create{ id = "pcbad.p", place = { screen = W, corner = "top-left" } }
            local hp = UI.tabs.create{ id = "pcbad.th", place = { panel = PN }, tabs = { { id = "a", label = "A" } }, selected = "a", onSelect = fn }
            UI.panel.setVisible(PN, false)
            case(P .. "pc-open-lb-hiddenkeyed", "screen.open{ actions.lb } with a keyed bar in a hidden panel", f(UI.screen.open, { id = "pcbad", actions = { lb = fn } }),
                E.err(SO .. "actions.lb and actions.rb can't be used while window 'pcbad' has a keyed tab bar 'pcbad.th'"))
            UI.tabs.remove(hp)
            UI.panel.remove(PN)
            UI.screen.close(W)
            local WN = UI.screen.open{ id = "pcbadn", close = false }
            case(P .. "pc-hints-back-noclose", "hints.create{ back } on a close = false window", f(UI.hints.create, { id = "pch", place = { screen = WN }, items = {} }),
                E.err(HC .. "back needs a window opened with close = true"))
            UI.screen.close(WN)
            UI.list.remove(L)
        end)
    end

    -- The natives off the game thread (inside main.lua's LoopAsync block).
    function PC.offThread(P)
        local nA, nC = CORE .. "_TabKeysArm", CORE .. "_TabKeysCount"
        case(P .. "off-pc-arm", nA .. "(1) [off thread]", function() return _G[nA](1) end, E.err(nA .. " refused: called off the game thread"))
        case(P .. "off-pc-count", nC .. "() [off thread]", function() return _G[nC]() end, E.ret("twelve answers", function(r) return r.n == 12 end)) -- core story 59; UI design system story 3: back
    end

    -- ---------------------------------------------------------------- the menu scenario's steps
    local S = { sel = {}, order = {}, closed = {} }
    local function screenW(id)
        local want = LOW .. ":" .. CORE .. "SkelTest:#screen:" .. id
        for _, w in ipairs(FindAllOf("WBP_" .. CORE .. "Screen_C") or {}) do
            if v(w) and try(function() return w:IsInViewport() end) and try(function() return w.CoreTag:ToString() end) == want then return w end
        end
        return nil
    end
    local function tagged(id)
        local want = core().ui.text.tagOf(id)
        for _, cls in ipairs({ "WBP_" .. CORE .. "Tab_C", "WBP_" .. CORE .. "Button_C", "WBP_" .. CORE .. "Panel_C", "WBP_" .. CORE .. "Textbox_C" }) do
            for _, w in ipairs(FindAllOf(cls) or {}) do
                if v(w) and try(function() return w.CoreTag:ToString() end) == want then return w end
            end
        end
        return nil
    end
    local function cardRect(id) local w = screenW(id) return w and absR(try(function() return w.Card end)) or nil end
    local function same(a, b) return a and b and math.abs(a.l - b.l) <= 1 and math.abs(a.t - b.t) <= 1 and math.abs(a.r - b.r) <= 1 and math.abs(a.b - b.b) <= 1 end
    local function key(k, label, after)
        step("pieces: key " .. label, function() return request("key " .. k), 20, "key " .. label end)
        step("pieces: settle " .. label, function() return msAfter(after or 0.7), 3 end)
    end
    local function click(label, finder)
        step("pieces: click " .. label, function()
            local x, y = finder()
            if not check(x ~= nil, "PCPOINT %s has a point to click", label) then return end
            return request(string.format("click %d %d", x, y)), 40, "click " .. label
        end)
        step("pieces: settle " .. label, function() return msAfter(1.2), 4 end)
    end
    local function shot(label) step("pieces: shot " .. label, function() return request("shot " .. label), 30, "screenshot " .. label end) end
    local function centre(r) return math.floor((r.l + r.r) / 2 + 0.5), math.floor((r.t + r.b) / 2 + 0.5) end
    -- The tab look of a tab widget, read from the widget itself (the Underline's colour, the Plate's brush colour as the
    -- Blueprint set them); when a property can't be read, from what tabs.lua last drew (its look of the pseudo element),
    -- and the line says which.
    S.src = {}
    local function lookOf(it)
        local el = mod("common").els[it]
        if not (el and el.bar) then return nil end
        local t = nil
        for _, x in ipairs(el.bar.tabs) do if x.id == el.tabId then t = x end end
        if not t then return nil end
        local p, u = mod("tabs")._lookOf(t, el)
        return p, u
    end
    local function lineOn(it)
        local w = tagged(it)
        local a = w and try(function() return w.Underline.ColorAndOpacity.A end)
        if a == nil then S.src.line = "lua"; local _, u = lookOf(it) return u ~= nil and u.a > 0.5 end
        S.src.line = "widget"
        return a > 0.5
    end
    local function plateOn(it)
        local w = tagged(it)
        local a = w and try(function() return w.Plate.BrushColor.A end)
        if a == nil then S.src.plate = "lua"; local p = lookOf(it) return p ~= nil and p.a > 0.5 end
        S.src.plate = "widget"
        return a > 0.5
    end
    local function idx(id) return ({ one = 1, two = 2, three = 3 })[id] or 0 end
    local function glyphNames(winId)
        local w = screenW(winId)
        local out = {}
        for _, side in ipairs({ "HintLeft", "HintRight" }) do
            local box = w and try(function() return w[side] end)
            local n = box and try(function() return box:GetChildrenCount() end) or 0
            for i = 0, n - 1 do
                local c = try(function() return box:GetChildAt(i) end)
                -- a keyboard chip's icon is collapsed with no texture: GetFName() on that null ResourceObject crashes the game (story 45), so prove it first
                local nm = c and try(function() local o = c.Icon.Brush.ResourceObject if v(o) then return o:GetFName():ToString() end end)
                out[#out + 1] = nm or "?"
            end
        end
        return table.concat(out, ",")
    end

    function PC.steps()
        local UI = function() return core().ui end
        PC.cases("pieces") -- every pc-* case again, and the ones that need a window
        step("pieces: watch", function()
            S.token = UI().screen.watch(function(_, info)
                if info.event == "closed" then
                    S.closed[#S.closed + 1] = info.id .. ":" .. tostring(info.reason)
                    S.order[#S.order + 1] = "closed:" .. info.id
                end
            end)
        end)
        -- FIXSIZE: a fixed card keeps its rectangle while its content grows 1 -> 20 lines
        step("pieces: fixed open", function()
            S.WF = UI().screen.open{ id = "pcf", size = { w = 1000, h = 580 } }
            S.lines = { UI().text.create{ id = "pcf.t1", text = "LINE 1", place = { screen = S.WF, corner = "top-left" } } }
            return msAfter(1.0), 3
        end)
        step("pieces: fixed before", function()
            S.before = cardRect("pcf")
            check(S.before ~= nil and S.before.r > S.before.l, "FIXSIZE before %s", rs(S.before))
            for i = 2, 20 do S.lines[i] = UI().text.create{ id = "pcf.t" .. i, text = "LINE " .. i .. " OF THE GROWING CONTENT", place = { screen = S.WF, corner = "top-left" } } end
            return msAfter(1.2), 3
        end)
        step("pieces: fixed after", function()
            local after = cardRect("pcf")
            local st = mod("screen").stats().card
            check(same(S.before, after) and st and st.fixed == true, "FIXSIZE before=%s after=%s equal (inner %s x %s, content %s x %s)", rs(S.before), rs(after),
                tostring(st and st.w), tostring(st and st.h), tostring(st and st.contentW), tostring(st and st.contentH))
            UI().screen.close(S.WF)
            for _, h in ipairs(S.lines) do pcall(UI().text.remove, h) end
        end)
        -- FIXBIG: 3840x2160 at 1280x720: clamped to the viewport less the margin
        step("pieces: big", function()
            S.WB = UI().screen.open{ id = "pcb", size = { w = 3840, h = 2160 } }
            return msAfter(1.0), 3
        end)
        step("pieces: big check", function()
            local st = mod("screen").stats().card
            local th = mod("theme").window
            local mm = core().ui.menu.isOpen() and FindFirstOf("MainMenu_C")
            local okV, vs, sc = pcall(function()
                local l = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
                return l:GetViewportSize(mm), l:GetViewportScale(mm)
            end)
            local vw = okV and vs and sc and vs.X / sc or nil
            local vh = okV and vs and sc and vs.Y / sc or nil
            local wantW = vw and (vw - 2 * th.margin - 2 * th.padding)
            local wantH = vh and (vh - 2 * th.margin - 2 * th.padding)
            check(st and st.clamped == true and wantW and math.abs(st.w - wantW) < 1 and math.abs(st.h - wantH) < 1,
                "FIXBIG 3840x2160 clamped to the viewport less the margin: inner %s x %s (want %s x %s, viewport %s x %s)", tostring(st and st.w), tostring(st and st.h),
                tostring(wantW), tostring(wantH), tostring(vw), tostring(vh))
            UI().screen.close(S.WB)
        end)

        -- tabs, hints: window PCT
        step("pieces: tabs open", function()
            local ui = UI()
            -- UI design system story 1: in polar-night, whose tab underline is the accent (nightmare's is alpha 0: TABFOCUS reads it)
            S.WT = ui.screen.open{ id = "pct", size = { w = 1000, h = 560 }, theme = "polar-night" }
            S.tabs = ui.tabs.create{ id = "pct.tabs", place = { screen = S.WT, corner = "top-left" },
                tabs = { { id = "one", label = "ONE" }, { id = "two", label = "TWO", disabled = true }, { id = "three", label = "THREE", badge = "(2)" } },
                selected = "one", onSelect = function(id, how) S.sel[#S.sel + 1] = id .. ":" .. how end }
            S.L = ui.list.create{ id = "pct.l", place = { screen = S.WT, absolute = { anchor = "top-left", x = 0, y = 80 } }, size = { 600, 220 } }
            S.rows = {}
            for i = 1, 3 do
                local r = ui.row.create{ id = "pct.r" .. i, place = { list = S.L } }
                ui.text.create{ id = "pct.n" .. i, text = "ROW " .. i, place = { row = r, fill = 1 } }
                S.rows[i] = ui.button.create{ id = "pct.b" .. i, label = "OPEN", place = { row = r }, onClick = function() end }
            end
            S.TB = ui.textbox.create{ id = "pct.tb", place = { screen = S.WT, absolute = { anchor = "top-left", x = 620, y = 80 } }, width = 280, hint = "SEARCH" }
            S.H = ui.hints.create{ id = "pct.h", place = { screen = S.WT },
                items = { { key = "a", label = "SELECT" }, { key = "x", label = "DETAILS", kb = "f2", onClick = function() S.xs = (S.xs or 0) + 1 end }, { key = "lbrb", label = "TABS" },
                    { key = "kb", kb = "Ctrl+Shift+K", label = "COMBO", onClick = function() S.combo = (S.combo or 0) + 1 end } } } -- story 49: a three-key combo
            return msAfter(1.5), 4
        end)
        step("pieces: tabs built", function()
            local tw = tagged("#tab:pct.tabs:one")
            check(tw ~= nil and tagged("#tab:pct.tabs:three") ~= nil, "TABBUILT the tab widgets exist (WBP_%sTab)", CORE)
            check(plateOn("#tab:pct.tabs:one") and not plateOn("#tab:pct.tabs:three"), "TABLOOK the selected tab shows the plate, the others don't (read from the %s)", tostring(S.src.plate))
            S.sel = {}
            core().ui.focus(S.rows[1])
            return msAfter(0.5), 2
        end)
        key("E", "tab E1")
        key("E", "tab E2")
        key("Q", "tab Q1")
        step("pieces: tabkey", function()
            local got = {}
            for _, s in ipairs(S.sel) do got[#got + 1] = tostring(idx(s:match("^[^:]+"))) end
            local fo = mod("screen").stats().focus
            check(table.concat(got, " ") == "3 1 3" and fo == "pct.b1", "TABKEY %s (E E Q from a list row; the disabled tab skipped; focus stays on %s)", table.concat(got, " "), tostring(fo))
            S.n0 = #S.sel
            core().ui.focus(S.TB)
            return msAfter(0.4), 2
        end)
        key("ENTER", "type into the box")
        key("Q", "q while typing")
        step("pieces: tabtype", function()
            local txt = try(function() return core().ui.textbox.get(S.TB) end)
            check(#S.sel == S.n0 and core().ui.tabs.selected(S.tabs) == "three", "TABTYPE %s (Q while a text box types: no switch; the box holds '%s')",
                (#S.sel == S.n0) and "nochange" or "changed", tostring(txt))
        end)
        key("ESCAPE", "leave the box")
        step("pieces: keys off", function()
            core().ui.tabs.setKeys(S.tabs, false)
            core().ui.focus(S.rows[1])
            S.n0 = #S.sel
        end)
        key("E", "tab E off")
        step("pieces: taboff", function()
            check(#S.sel == S.n0 and core().ui.tabs.selected(S.tabs) == "three", "TABOFF %s (setKeys(false), E: no switch)", (#S.sel == S.n0) and "nochange" or "changed")
            core().ui.tabs.setKeys(S.tabs, true)
            core().ui.tabs.select(S.tabs, "one")
            core().ui.tabs.setDisabled(S.tabs, "two", false)
            core().ui.focus(S.rows[1])
            S.n0 = #S.sel
            return msAfter(0.4), 2
        end)
        key("UP", "up to the tabs")
        key("RIGHT", "right on the tabs")
        step("pieces: tabfocus", function()
            local fo = mod("screen").stats().focus
            local u = 0
            for i, id in ipairs({ "one", "two", "three" }) do if lineOn("#tab:pct.tabs:" .. id) then u = i end end
            local s = idx(core().ui.tabs.selected(S.tabs))
            check(u == 2 and s == 1 and #S.sel == S.n0 and fo == "#tab:pct.tabs:two", "TABFOCUS underline=%d selected=%d (focus %s; read from the %s)", u, s, tostring(fo), tostring(S.src.line))
        end)
        key("RIGHT", "right to three")
        step("pieces: tabs shot setup", function()
            core().ui.tabs.setDisabled(S.tabs, "two", true)
            UI().debug.device("keyboard")
            return msAfter(0.6), 2
        end)
        shot("pc-tabs")
        key("ENTER", "accept on three")
        step("pieces: accept", function()
            check(core().ui.tabs.selected(S.tabs) == "three" and S.sel[#S.sel] == "three:keys", "TABACCEPT A selects the focused tab (%s)", tostring(S.sel[#S.sel]))
        end)
        -- HINTDEV
        step("pieces: hints keyboard", function()
            local names = glyphNames("pct")
            local backEl = mod("common").els["#close:pct"]
            check(names == "T_keyboard_enter,T_keyboard_f2,T_keyboard_q,T_keyboard_e,T_keyboard_ctrl,T_keyboard_shift,T_keyboard_k,T_keyboard_escape", "HINTDEV keyboard (%s)", names)
            local dl = tagged("#hint:pct.h:2:1")
            local lbl = dl and try(function() return dl.Label:GetText():ToString() end)
            check(lbl == "DETAILS", "HINTKB the keyboard hint shows its F2 glyph and no chip (%s)", tostring(lbl))
            local cl = tagged("#hint:pct.h:4:3")
            local clbl = cl and try(function() return cl.Label:GetText():ToString() end)
            check(clbl == "COMBO", "HINTCOMBO the three-key combo's label sits after its last glyph (%s)", tostring(clbl))
            check(backEl ~= nil and backEl.visible == false, "HINTNOBACK core's own BACK isn't drawn while the bar shows B BACK")
        end)
        shot("pc-hints-kb")
        step("pieces: hints gamepad", function()
            UI().debug.device("gamepad")
            return msAfter(0.6), 2
        end)
        step("pieces: hints gamepad check", function()
            local names = glyphNames("pct")
            check(names == "T_xbox_button_a,T_xbox_button_x,T_xbox_lb,T_xbox_rb,T_xbox_button_b", "HINTDEV gamepad (%s)", names) -- the keyboard-only combo is gone
        end)
        shot("pc-hints-pad")
        -- Core story 58: a pad family (the override, as CommonInput's gamepad report: the VM has no pad). The hints ask
        -- <Core>_PadGlyph on the next tick; with no controller every key answers so and Kenney's Xbox glyphs stay.
        step("pieces: hints steam", function()
            UI().debug.device("gamepad:xbox")
            return msAfter(0.6), 2
        end)
        step("pieces: hints steam check", function()
            local names = glyphNames("pct")
            local d, fam = UI().device()
            local ans, af = mod("hints")._padAnswers()
            local keys = {}
            for _, k in ipairs({ "a", "x", "lb", "rb", "b" }) do keys[#keys + 1] = k .. "=" .. tostring(ans[k]) end
            check(d == "gamepad" and fam == "xbox" and af == "xbox", "PGDEVICE gamepad xbox (device %s, %s; answers for %s)", tostring(d), tostring(fam), tostring(af))
            local kenney = "T_xbox_button_a,T_xbox_button_x,T_xbox_lb,T_xbox_rb,T_xbox_button_b"
            if ans.a == "ok" then
                -- a host run with a pad Steam Input manages: Steam's glyphs instead (check.ps1 accepts this form)
                check(names ~= kenney and not names:find("?", 1, true), "PGKENNEY a Steam pad is connected: Steam's glyphs (%s)", names)
                check(true, "PGANSWER ok, a Steam pad is connected (%s)", table.concat(keys, " "))
            else
                check(names == kenney, "PGKENNEY Kenney's Xbox glyphs stay (%s)", names)
                local same = ans.a ~= nil
                for _, k in ipairs({ "x", "lb", "rb", "b" }) do same = same and ans[k] == ans.a end
                check(same, "PGANSWER %s (%s)", tostring(ans.a), table.concat(keys, " "))
            end
        end)
        -- the swap back is cache-only inside the call, and a glyph still pending (the pad-family answer of the step before)
        -- lands on the next UI tick: read after one, with the names in the message (read at once it failed on two of the
        -- three runs of design language v1 story 1, and passed on main)
        step("pieces: device back", function()
            S.devBack = UI().debug.device(nil)
            return msAfter(0.6), 2
        end)
        step("pieces: device back check", function()
            local names = glyphNames("pct")
            check(names:find("T_keyboard_enter", 1, true) ~= nil, "HINTDEV keyboard again after debug.device(nil) (device %s; %s)", tostring(S.devBack), names)
        end)
        -- a click on the X hint runs its onClick; then B BACK closes the window
        click("x hint", function()
            local w = screenW("pct")
            local box = w and try(function() return w.HintLeft end)
            local c = box and try(function() return box:GetChildAt(1) end)
            local r = c and absR(c)
            if r then return centre(r) end
        end)
        step("pieces: x hint", function() check((S.xs or 0) == 1, "HINTCLICK the X hint's onClick ran once (%d)", S.xs or 0) end)
        -- story 49: a click on the last glyph of the three-key combo (Ctrl, Shift, K) runs its item's onClick
        click("combo hint", function()
            local w = screenW("pct")
            local box = w and try(function() return w.HintLeft end)
            local c = box and try(function() return box:GetChildAt(6) end)
            local r = c and absR(c)
            if r then return centre(r) end
        end)
        step("pieces: combo hint", function() check((S.combo or 0) == 1, "HINTCLICKCOMBO a click on the combo's K glyph ran its onClick once (%d)", S.combo or 0) end)
        click("back hint", function()
            local w = screenW("pct")
            local box = w and try(function() return w.HintRight end)
            local c = box and try(function() return box:GetChildAt(0) end)
            local r = c and absR(c)
            if r then return centre(r) end
        end)
        step("pieces: back hint", function()
            local last = S.closed[#S.closed]
            check(last == "pct:close" and not core().ui.screen.isOpen(S.WT), "HINTBACK %s", tostring(last and last:match(":(.*)$")))
            pcall(core().ui.hints.remove, S.H)
            pcall(core().ui.tabs.remove, S.tabs)
            pcall(core().ui.textbox.remove, S.TB)
            pcall(core().ui.list.remove, S.L)
        end)

        -- DISMISS: a popup over a window; a click outside closes it, on the card nothing
        local function popup()
            step("pieces: popup open", function()
                S.WP = UI().screen.open{ id = "pcp", dismiss = "outside" }
                S.ptext = S.ptext or UI().text.create{ id = "pcp.t", text = "A POPUP", place = { screen = S.WP, corner = "top-left" } }
                return msAfter(1.0), 3
            end)
        end
        local function outside()
            local w = screenW("pcp")
            local r = w and absR(w)
            if r then return math.floor(r.l + 30), math.floor(r.t + 30) end
        end
        step("pieces: base window", function()
            S.WD = UI().screen.open{ id = "pcd" }
            UI().text.create{ id = "pcd.t", text = "BELOW", place = { screen = S.WD, corner = "top-left" } }
        end)
        popup()
        click("backdrop", outside)
        step("pieces: dismiss", function()
            local last = S.closed[#S.closed]
            check(last == "pcp:close" and not core().ui.screen.isOpen(S.WP) and core().ui.screen.isOpen(S.WD), "DISMISS %s (the popup closed, the window below stays)", tostring(last and last:match(":(.*)$")))
        end)
        popup()
        click("the card", function()
            local r = cardRect("pcp")
            if r then return math.floor(r.l + 6), math.floor(r.t + 6) end
        end)
        step("pieces: dismiss card", function()
            check(core().ui.screen.isOpen(S.WP), "DISMISSCARD %s (a click on the card changes nothing)", core().ui.screen.isOpen(S.WP) and "open" or "closed")
            S.order = {}
            S.ptb = UI().textbox.create{ id = "pcp.tb", place = { screen = S.WP, corner = "top-right" }, width = 200,
                onCommit = function(_, t) S.order[#S.order + 1] = "commit:" .. t end }
            return msAfter(0.8), 2
        end)
        step("pieces: focus the box", function() core().ui.focus(S.ptb) return msAfter(0.3), 2 end)
        key("ENTER", "type into the popup box")
        step("pieces: type", function() return request("type ab"), 20, "type ab" end)
        step("pieces: typed", function() return msAfter(0.6), 2 end)
        click("backdrop with typing", outside)
        step("pieces: commit first", function()
            local o = table.concat(S.order, ",")
            check(o == "commit:ab,closed:pcp", "DISMISSCOMMIT %s (%s)", o == "commit:ab,closed:pcp" and "commit-before-close" or "wrong-order", o)
            pcall(core().ui.textbox.remove, S.ptb)
        end)
        step("pieces: no dismiss", function()
            S.WN = UI().screen.open{ id = "pcn" }
            UI().text.create{ id = "pcn.t", text = "NO DISMISS", place = { screen = S.WN, corner = "top-left" } }
            return msAfter(1.0), 3
        end)
        click("backdrop no dismiss", function()
            local w = screenW("pcn")
            local r = w and absR(w)
            if r then return math.floor(r.l + 30), math.floor(r.t + 30) end
        end)
        step("pieces: nodismiss", function()
            check(core().ui.screen.isOpen(S.WN), "NODISMISS %s (a window without dismiss stays)", core().ui.screen.isOpen(S.WN) and "open" or "closed")
            UI().screen.close(S.WN)
            if core().ui.screen.isOpen(S.WD) then UI().screen.close(S.WD) end
            UI().screen.unwatch(S.token)
            local ss = mod("screen").stats()
            check(ss.dismissed >= 2, "PCSTATS dismissed %d, backdrop ignored %d", ss.dismissed, ss.backdropIgnored)
            return msAfter(0.8), 3
        end)

        -- The game-screen keys: a keyed tab bar on createServer (the native preprocessor), E E Q, then Q while typing.
        local function liveOf(short)
            for _, w in ipairs(FindAllOf(short) or {}) do
                if v(w) and try(function() return w:IsInViewport() end) then return w end
            end
            return nil
        end
        step("pieces: game bar", function()
            local ui = UI()
            S.gsel = {}
            S.gbar = ui.tabs.create{ id = "pcg.tabs", place = { host = "createServer", corner = "top-left" },
                tabs = { { id = "one", label = "ONE" }, { id = "two", label = "TWO", disabled = true }, { id = "three", label = "THREE" } },
                selected = "one", onSelect = function(id, how) S.gsel[#S.gsel + 1] = id .. ":" .. how end }
            S.gtb = ui.textbox.create{ id = "pcg.tb", place = { host = "createServer", corner = "top-right" }, width = 240, hint = "TYPE HERE" }
        end)
        click("START GAME", function()
            local b = try(function() return liveOf("MainMenu_C").UI_Button_Master end)
            local r = b and absR(b)
            if r then return centre(r) end
        end)
        step("pieces: createServer open", function()
            return function() return core().ui.game.isOpen("createServer") end, 15, "createServer open"
        end)
        step("pieces: arm settle", function() return msAfter(1.5), 4 end)
        step("pieces: armed", function()
            local st = mod("tabs").stats()
            check(st.gameArmed == true, "GAMEARM armed=%s (the CommonInput preprocessor carries core's key handler; tries %d)", tostring(st.gameArmed), st.gameArmTries)
            S.gsel = {}
        end)
        key("E", "game E1")
        key("E", "game E2")
        key("Q", "game Q1")
        step("pieces: game tabkey", function()
            local got = {}
            for _, s in ipairs(S.gsel) do got[#got + 1] = tostring(idx(s:match("^[^:]+"))) end
            local _, _, _, seen = _G[CORE .. "_TabKeysCount"]()
            check(table.concat(got, " ") == "3 1 3" and S.gsel[1] == "three:keys", "GAMETABKEY %s (real E E Q on createServer; the disabled tab skipped; %s presses seen by the preprocessor)",
                table.concat(got, " "), tostring(seen))
            S.gn0 = #S.gsel
        end)
        shot("pc-game-tabs")
        click("the game text box", function()
            local w = tagged("pcg.tb")
            local r = w and absR(w)
            if r then return centre(r) end
        end)
        key("Q", "game Q while typing")
        step("pieces: game tabtype", function()
            local st = mod("tabs").stats()
            local txt = try(function() return core().ui.textbox.get(S.gtb) end)
            check(#S.gsel == S.gn0 and core().ui.tabs.selected(S.gbar) == "three", "GAMETABTYPE %s (Q while the text box types: no switch; dropped because %s; the box holds '%s')",
                (#S.gsel == S.gn0) and "nochange" or "changed", tostring(st.gameDropWhy), tostring(txt))
        end)
        click("createServer Back", function()
            local s = liveOf("CreateServer_C")
            local b = s and try(function() return s.Back end)
            local r = b and absR(b)
            if r then return centre(r) end
        end)
        step("pieces: game done", function()
            pcall(core().ui.tabs.remove, S.gbar)
            pcall(core().ui.textbox.remove, S.gtb)
            check(not core().ui.game.isOpen("createServer"), "GAMEDONE createServer closed, the bar and the text box removed")
            return msAfter(1.0), 3
        end)
    end
    return PC
end
