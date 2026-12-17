-- <Core>SkelTest's part for core story 60 (Custom Game Settings story 21: tabs over a game screen's own rows), loaded by
-- main.lua with dofile (main.lua is at Lua's 200-locals limit). Takes main.lua's helpers and returns:
--   cases(phase)   the gt-* bad-input cases of every new entry point (core.ui.game.tabs.*, hints.create in a game
--                  container, fn.enemyTooltip without a status): shapes that raise and leave nothing made, forged
--                  handles, and core.has for the four new names. The container-class case needs the create-server
--                  screen's class loaded (it is with the title menu), so it runs at the menu phases only.
--                  CGS story 23 (core 0.41.0): onReset that isn't a function, and core.has("ui.game.tabs.reset").
--                  UI design system story 5: theme that isn't a theme name, a theme set twice with different values,
--                  and core.has("ui.game.tabs.theme").
-- The live paths (the rows moved per tab, the keys, the hint bar on the screen) are Custom Game Settings' screen scenario.
return function(X)
    local GT = {}
    local case, E, step, CORE = X.case, X.E, X.step, X.CORE
    local function core() return X.core() end
    local LOW = CORE:lower()
    local function f(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end

    function GT.cases(phase)
        local P = phase .. "."
        step(phase .. ": game tabs cases", function()
            local UI = core().ui
            local GC, HC = LOW .. ".ui.game.tabs.create: ", LOW .. ".ui.hints.create: "
            local fn = function() end
            local four = { { id = "match", label = "MATCH" }, { id = "enemies", label = "ENEMIES" }, { id = "survival", label = "SURVIVAL" }, { id = "world", label = "WORLD" } }
            local function gt(o)
                local t = { id = "gtx", host = "createServer", container = "VerticalBox_202", tabs = four, groups = { match = { "Overlay_28" } },
                    selected = "match", onSelect = fn }
                for k, v in pairs(o) do t[k] = v end
                return function() return UI.game.tabs.create(t) end
            end
            local nine = {}
            for i = 1, 9 do nine[i] = { id = "k" .. i, label = "K" } end
            case(P .. "gt-notable", "game.tabs.create(5)", f(UI.game.tabs.create, 5), E.err(GC .. "expected a table"))
            case(P .. "gt-unknown", "game.tabs.create{ tab = 1 }", gt({ tab = 1 }), E.err(GC .. "unknown key 'tab' (valid: container, fallback, groups, host, id, keys, onReset, onSelect, othersTab, selected, tabs, theme)"))
            case(P .. "gt-onreset-num", "game.tabs.create{ onReset = 5 }", gt({ onReset = 5 }), E.err(GC .. "onReset must be a function or nil, got 5"))
            case(P .. "gt-onreset-str", "game.tabs.create{ onReset = 'x' }", gt({ onReset = "x" }), E.err(GC .. "onReset must be a function or nil, got 'x'"))
            case(P .. "gt-nine", "game.tabs.create{ 9 tabs }", gt({ tabs = nine, selected = "k1", groups = {} }), E.err(GC .. "tabs has 9 entries, 1 to 8 allowed"))
            case(P .. "gt-dup", "game.tabs.create{ a, a }", gt({ tabs = { { id = "a", label = "A" }, { id = "a", label = "B" } }, selected = "a", groups = {} }),
                E.err(GC .. "tabs[2].id 'a' is used twice"))
            case(P .. "gt-entry", "game.tabs.create{ an unknown group entry }", gt({ groups = { match = { {} } } }),
                E.err(GC .. "groups.match[1] is neither a game widget's name nor an element handle of this mod"))
            case(P .. "gt-groupkey", "game.tabs.create{ a group for no tab }", gt({ groups = { lobby = {} } }),
                E.err(GC .. "groups has an unknown key 'lobby' (valid: match, enemies, survival, world, none)"))
            case(P .. "gt-twice", "game.tabs.create{ a name in two groups }", gt({ groups = { match = { "Overlay_28" }, world = { "Overlay_28" } } }),
                E.err(GC .. "groups.world[1] 'Overlay_28' is listed twice (also in groups.match[1])"))
            case(P .. "gt-host", "game.tabs.create{ host = 'menu' }", gt({ host = "menu" }), E.err(GC .. "host must be a game screen (createServer, pauseMenu), got 'menu'"))
            case(P .. "gt-fallback", "game.tabs.create{ fallback = 'x' }", gt({ fallback = "x" }), E.err(GC .. "fallback must be one of the tab ids, got 'x'"))
            case(P .. "gt-onselect", "game.tabs.create{ onSelect = 5 }", gt({ onSelect = 5 }), E.err(GC .. "onSelect must be a function, got 5"))
            -- UI design system story 5: theme (a known name, a string; one value per screen)
            case(P .. "gt-theme-bad", "game.tabs.create{ theme = 'bogus' }", gt({ theme = "bogus" }), E.err(GC .. "theme must be one of nightmare, polar-night or nil, got 'bogus'"))
            case(P .. "gt-theme-num", "game.tabs.create{ theme = 5 }", gt({ theme = 5 }), E.err(GC .. "theme must be one of nightmare, polar-night or nil, got 5"))
            case(P .. "gt-theme-table", "game.tabs.create{ theme = {} }", gt({ theme = {} }), E.err(GC .. "theme must be one of nightmare, polar-night or nil, got table"))
            case(P .. "gt-theme-twice", "game.tabs.create{ theme = 'polar-night' } then { theme = 'nightmare' } [the second raises; the first removed]", function()
                local h = UI.game.tabs.create({ id = "gtx", host = "createServer", container = "VerticalBox_202", tabs = four, groups = {}, selected = "match", onSelect = fn, theme = "polar-night" })
                local ok2, err = pcall(UI.game.tabs.create, { id = "gtx", host = "createServer", container = "VerticalBox_202", tabs = four, groups = {}, selected = "match", onSelect = fn, theme = "nightmare" })
                UI.game.tabs.remove(h)
                if ok2 then return "no error" end
                return tostring(err)
            end, E.ret("the one-theme error", function(r) return tostring(r[1]):find(GC .. "theme 'nightmare' differs from the theme 'polar-night' this mod already named for createServer", 1, true) ~= nil end))
            case(P .. "gt-has-theme", "core.has('ui.game.tabs.theme')", function() return core().has("ui.game.tabs.theme") end, E.ret("true", function(r) return r[1] == true end))
            if phase:find("^menu") then
                case(P .. "gt-container", "game.tabs.create{ container = 'ScrollBox_54' }", gt({ container = "ScrollBox_54", groups = {} }),
                    E.err(GC .. "container 'ScrollBox_54' is a ScrollBox, not a VerticalBox"))
            end
            case(P .. "gt-none-made", "text.create{ id = 'gtx' } after the refused creates [the id is free]", function()
                local h = UI.text.create({ id = "gtx", text = "x" })
                UI.text.remove(h)
                return true
            end, E.ret("true", function(r) return r[1] == true end))
            case(P .. "gt-select-forged", "game.tabs.select({}, 'a')", f(UI.game.tabs.select, {}, "a"), E.err(LOW .. ".ui.game.tabs.select: not a game tab bar handle"))
            case(P .. "gt-selected-nil", "game.tabs.selected(nil)", f(UI.game.tabs.selected, nil), E.err(LOW .. ".ui.game.tabs.selected: expected a game tab bar handle, got nil"))
            case(P .. "gt-setbadge-forged", "game.tabs.setBadge({}, 'a')", f(UI.game.tabs.setBadge, {}, "a"), E.err(LOW .. ".ui.game.tabs.setBadge: not a game tab bar handle"))
            -- UI design system story 39: askReset (a hint bar's RESET TAB click) and row.resetFocused (RESET ROW)
            case(P .. "gt-askreset-forged", "game.tabs.askReset({})", f(UI.game.tabs.askReset, {}), E.err(LOW .. ".ui.game.tabs.askReset: not a game tab bar handle"))
            case(P .. "gt-askreset-nil", "game.tabs.askReset(nil)", f(UI.game.tabs.askReset, nil), E.err(LOW .. ".ui.game.tabs.askReset: expected a game tab bar handle, got nil"))
            case(P .. "gt-askreset-two", "game.tabs.askReset({}, 1)", f(UI.game.tabs.askReset, {}, 1), E.err(LOW .. ".ui.game.tabs.askReset: not a game tab bar handle"))
            case(P .. "gt-askreset-noreset", "game.tabs.askReset(<a bar without onReset>)", function()
                local h = UI.game.tabs.create({ id = "gtx", host = "createServer", container = "VerticalBox_202", tabs = four, groups = {}, selected = "match", onSelect = fn })
                local ok2, err = pcall(UI.game.tabs.askReset, h)
                UI.game.tabs.remove(h)
                if ok2 then return "no error" end
                return tostring(err)
            end, E.ret("no onReset", function(r) return tostring(r[1]):find(LOW .. ".ui.game.tabs.askReset: game tab bar 'gtx' has no onReset", 1, true) ~= nil end))
            case(P .. "rr-nil", "row.resetFocused(nil)", f(UI.row.resetFocused, nil), E.err(LOW .. ".ui.row.resetFocused: expected a window handle or a game screen name"))
            case(P .. "rr-num", "row.resetFocused(5)", f(UI.row.resetFocused, 5), E.err(LOW .. ".ui.row.resetFocused: expected a window handle or a game screen name"))
            case(P .. "rr-forged", "row.resetFocused({})", f(UI.row.resetFocused, {}), E.err(LOW .. ".ui.row.resetFocused: expected a window handle or a game screen name"))
            case(P .. "rr-menu", "row.resetFocused('menu')", f(UI.row.resetFocused, "menu"), E.err(LOW .. ".ui.row.resetFocused: expected a window handle or a game screen name"))
            case(P .. "rr-two", "row.resetFocused('createServer', 1)", f(UI.row.resetFocused, "createServer", 1), E.err(LOW .. ".ui.row.resetFocused: expected 1 argument"))
            case(P .. "rr-none", "row.resetFocused('createServer') with nothing remembered", f(UI.row.resetFocused, "createServer"), E.ret("false", function(r) return r[1] == false end))
            case(P .. "gt-setkeys-forged", "game.tabs.setKeys({}, true)", f(UI.game.tabs.setKeys, {}, true), E.err(LOW .. ".ui.game.tabs.setKeys: not a game tab bar handle"))
            case(P .. "gt-remove-forged", "game.tabs.remove({})", f(UI.game.tabs.remove, {}), E.err(LOW .. ".ui.game.tabs.remove: not a game tab bar handle"))
            case(P .. "gt-remove-two", "game.tabs.remove({}, 1)", f(UI.game.tabs.remove, {}, 1), E.err(LOW .. ".ui.game.tabs.remove: expected 1 argument (handle), got 2"))
            -- hints in a game container
            local gp = { host = "createServer", container = "VerticalBox_1", at = "end" }
            case(P .. "gt-hints-back", "hints.create{ game container, back = true }", f(UI.hints.create, { id = "gth", place = gp, items = {}, back = true }),
                E.err(HC .. "back must be a function on a game screen (a click on BACK calls it), got boolean"))
            case(P .. "gt-hints-noback", "hints.create{ game container, no back }", f(UI.hints.create, { id = "gth", place = gp, items = {} }),
                E.err(HC .. "back must be a function on a game screen"))
            case(P .. "gt-gb-empty", "hints.create{ game container, back = { gameButton = empty } }", f(UI.hints.create, { id = "gth", place = gp, items = {}, back = { gameButton = "" } }),
                E.err(HC .. "back.gameButton is 0 bytes, 1 to 64 allowed"))
            case(P .. "gt-gb-long", "hints.create{ game container, back = { gameButton = 65 bytes } }", f(UI.hints.create, { id = "gth", place = gp, items = {}, back = { gameButton = ("x"):rep(65) } }),
                E.err(HC .. "back.gameButton is 65 bytes, 1 to 64 allowed"))
            case(P .. "gt-gb-num", "hints.create{ game container, back = { gameButton = 5 } }", f(UI.hints.create, { id = "gth", place = gp, items = {}, back = { gameButton = 5 } }),
                E.err(HC .. "back.gameButton must be a property name (string) or a resolver function(screen), got 5"))
            case(P .. "gt-gb-none", "hints.create{ game container, back = {} }", f(UI.hints.create, { id = "gth", place = gp, items = {}, back = {} }),
                E.err(HC .. "back.gameButton must be a property name (string) or a resolver function(screen), got nil"))
            case(P .. "gt-gb-fallback", "hints.create{ game container, back = { gameButton, fallback = text } }", f(UI.hints.create, { id = "gth", place = gp, items = {}, back = { gameButton = "Create_3", fallback = "x" } }),
                E.err(HC .. "back.fallback must be a function or nil, got 'x'"))
            case(P .. "gt-gb-key", "hints.create{ game container, back = { gameButton, other = 1 } }", f(UI.hints.create, { id = "gth", place = gp, items = {}, back = { gameButton = "Create_3", other = 1 } }),
                E.err(HC .. "unknown key 'other' in back (valid: fallback, gameButton)"))
            case(P .. "gt-hints-at", "hints.create{ game container, at = 'start' }", f(UI.hints.create, { id = "gth", place = { host = "createServer", container = "VerticalBox_1", at = "start" }, items = {}, back = fn }),
                E.err(HC .. "place.at must be 'end', got 'start'"))
            case(P .. "gt-hints-host", "hints.create{ container on the menu }", f(UI.hints.create, { id = "gth", place = { host = "menu", container = "VerticalBox_1" }, items = {}, back = fn }),
                E.err(HC .. "place.host must be a game screen (createServer, pauseMenu), got 'menu'"))
            case(P .. "gt-hints-key", "hints.create{ game container, corner }", f(UI.hints.create, { id = "gth", place = { host = "createServer", container = "VerticalBox_1", corner = "top-left" }, items = {}, back = fn }),
                E.err(HC .. "place.corner is not allowed in a game container (valid: at, container, host)"))
            case(P .. "gt-hints-none-made", "text.create{ id = 'gth' } after the refused creates [the id is free]", function()
                local h = UI.text.create({ id = "gth", text = "x" })
                UI.text.remove(h)
                return true
            end, E.ret("true", function(r) return r[1] == true end))
            -- fn.enemyTooltip without a status (no STATUS line): plain data, nothing made
            case(P .. "gt-tip-nostatus", "fn.enemyTooltip{ name, threat, text } (no status)", function()
                local t = core().fn.enemyTooltip({ name = "N", threat = 1, text = "T" })
                t:free()
                return true
            end, E.ret("true", function(r) return r[1] == true end))
            case(P .. "gt-tip-status-num", "fn.enemyTooltip{ status = 1 }", f(core().fn.enemyTooltip, { status = 1 }), E.err("fn.enemyTooltip: status must be a boolean, got 1"))
            case(P .. "gt-has-reset", "core.has('ui.game.tabs.reset')", function() return core().has("ui.game.tabs.reset") end, E.ret("true", function(r) return r[1] == true end))
            case(P .. "gt-has", "core.has(ui.game.tabs, ui.game.keys, ui.hints.game, fn.enemyTooltip.optionalStatus)", function()
                local c = core()
                return c.has("ui.game.tabs") and c.has("ui.game.keys") and c.has("ui.hints.game") and c.has("fn.enemyTooltip.optionalStatus")
            end, E.ret("true", function(r) return r[1] == true end))
        end)
    end
    return GT
end
