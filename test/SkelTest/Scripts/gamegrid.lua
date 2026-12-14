-- <Core>SkelTest's part for Custom Game Settings story 22 (a game screen's HorizontalBox laid out as rows), loaded by
-- main.lua with dofile (main.lua is at Lua's 200-locals limit). Takes main.lua's helpers and returns:
--   cases(phase)   the gg-* bad-input cases of core.ui.game.grid.*: shapes that raise and leave nothing made, another
--                  id on the same container, a replace with the same id, forged handles, and core.has("ui.game.grid").
--                  The container-class case needs the create-server screen's class loaded (it is with the title
--                  menu), so it runs at the menu phases only.
--                  CGS story 23 (core 0.41.0): marker not a boolean, setMarker / marker with a bad pos, on or argument
--                  count, on a grid made without marker and on a removed grid (each raises and changes nothing), and
--                  core.has("ui.game.grid.marker").
-- The live paths (the cards in rows, clicks, pad focus, a reopen, the dots) are Custom Game Settings' screen scenario.
return function(X)
    local GG = {}
    local case, E, step, CORE = X.case, X.E, X.step, X.CORE
    local function core() return X.core() end
    local LOW = CORE:lower()
    local function f(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end

    function GG.cases(phase)
        local P = phase .. "."
        step(phase .. ": game grid cases", function()
            local UI = core().ui
            local GC = LOW .. ".ui.game.grid.create: "
            local function gg(o)
                local t = { id = "ggx", host = "createServer", container = "ENEMYSLOTBOX", rows = 2 }
                for k, v in pairs(o) do t[k] = v end
                return function() return UI.game.grid.create(t) end
            end
            case(P .. "gg-notable", "game.grid.create(5)", f(UI.game.grid.create, 5), E.err(GC .. "expected a table { align, container, frame, gap, host, id, marker, rows }, got 5"))
            case(P .. "gg-unknown", "game.grid.create{ cols = 7 }", gg({ cols = 7 }), E.err(GC .. "unknown key 'cols' (valid: align, container, frame, gap, host, id, marker, rows)"))
            case(P .. "gg-marker-str", "game.grid.create{ marker = 'yes' }", gg({ marker = "yes" }), E.err(GC .. "marker must be a boolean or nil, got 'yes'"))
            case(P .. "gg-marker-num", "game.grid.create{ marker = 1 }", gg({ marker = 1 }), E.err(GC .. "marker must be a boolean or nil, got 1"))
            -- UI design system story 5: align and frame
            case(P .. "gg-align-bad", "game.grid.create{ align = 'middle' }", gg({ align = "middle" }), E.err(GC .. "align must be 'left', 'center' or nil, got 'middle'"))
            case(P .. "gg-align-num", "game.grid.create{ align = 1 }", gg({ align = 1 }), E.err(GC .. "align must be 'left', 'center' or nil, got 1"))
            case(P .. "gg-frame-str", "game.grid.create{ frame = 'yes' }", gg({ frame = "yes" }), E.err(GC .. "frame must be a boolean or nil, got 'yes'"))
            case(P .. "gg-frame-num", "game.grid.create{ frame = 1 }", gg({ frame = 1 }), E.err(GC .. "frame must be a boolean or nil, got 1"))
            case(P .. "gg-has-align", "core.has('ui.game.grid.align')", function() return core().has("ui.game.grid.align") end, E.ret("true", function(r) return r[1] == true end))
            case(P .. "gg-rows0", "game.grid.create{ rows = 0 }", gg({ rows = 0 }), E.err(GC .. "rows must be an integer 1 to 8, got 0"))
            case(P .. "gg-rows9", "game.grid.create{ rows = 9 }", gg({ rows = 9 }), E.err(GC .. "rows must be an integer 1 to 8, got 9"))
            case(P .. "gg-rowsfrac", "game.grid.create{ rows = 1.5 }", gg({ rows = 1.5 }), E.err(GC .. "rows must be an integer 1 to 8, got 1.5"))
            case(P .. "gg-gapneg", "game.grid.create{ gap = -1 }", gg({ gap = -1 }), E.err(GC .. "gap must be a number 0 to 32 (canvas units) or nil, got -1"))
            case(P .. "gg-gapbig", "game.grid.create{ gap = 33 }", gg({ gap = 33 }), E.err(GC .. "gap must be a number 0 to 32 (canvas units) or nil, got 33"))
            case(P .. "gg-host", "game.grid.create{ host = 'hud' }", gg({ host = "hud" }), E.err(GC .. "host must be a game screen (createServer, pauseMenu), got 'hud'"))
            case(P .. "gg-name", "game.grid.create{ container = 'a b' }", gg({ container = "a b" }), E.err(GC .. "container must be a game widget's name"))
            case(P .. "gg-id", "game.grid.create{ id = 5 }", gg({ id = 5 }), E.err(GC .. "id must be a string, got 5"))
            if phase:find("^menu") then
                case(P .. "gg-container", "game.grid.create{ container = 'VerticalBox_202' }", gg({ container = "VerticalBox_202" }),
                    E.err(GC .. "container 'VerticalBox_202' is a VerticalBox, not a HorizontalBox"))
            end
            case(P .. "gg-other-id", "game.grid.create twice on ENEMYSLOTBOX with another id [the second raises; the first removed]", function()
                local h = UI.game.grid.create({ id = "ggx", host = "createServer", container = "ENEMYSLOTBOX", rows = 2 })
                local ok, err = pcall(UI.game.grid.create, { id = "ggy", host = "createServer", container = "ENEMYSLOTBOX", rows = 2 })
                UI.game.grid.remove(h)
                if ok then return "no error" end
                return tostring(err)
            end, E.ret("the one-per-container error", function(r) return tostring(r[1]):find(GC .. "createServer's 'ENEMYSLOTBOX' already has game grid 'ggx' (one per container)", 1, true) ~= nil end))
            case(P .. "gg-replace", "game.grid.create twice with the same id [the same handle; remove once]", function()
                local h = UI.game.grid.create({ id = "ggx", host = "createServer", container = "ENEMYSLOTBOX", rows = 2 })
                local h2 = UI.game.grid.create({ id = "ggx", host = "createServer", container = "ENEMYSLOTBOX", rows = 3, gap = 0 })
                UI.game.grid.remove(h2)
                UI.game.grid.remove(h) -- idempotent
                return h == h2
            end, E.ret("true", function(r) return r[1] == true end))
            case(P .. "gg-none-made", "game.grid.create{ id = 'ggy' } after the refused creates [the container is free]", function()
                local h = UI.game.grid.create({ id = "ggy", host = "createServer", container = "ENEMYSLOTBOX", rows = 2 })
                UI.game.grid.remove(h)
                return true
            end, E.ret("true", function(r) return r[1] == true end))
            case(P .. "gg-remove-forged", "game.grid.remove({})", f(UI.game.grid.remove, {}), E.err(LOW .. ".ui.game.grid.remove: not a game grid handle"))
            case(P .. "gg-remove-nil", "game.grid.remove(nil)", f(UI.game.grid.remove, nil), E.err(LOW .. ".ui.game.grid.remove: expected a game grid handle, got nil"))
            case(P .. "gg-remove-two", "game.grid.remove({}, 1)", f(UI.game.grid.remove, {}, 1), E.err(LOW .. ".ui.game.grid.remove: expected 1 argument (handle), got 2"))
            case(P .. "gg-has", "core.has('ui.game.grid')", function() return core().has("ui.game.grid") end, E.ret("true", function(r) return r[1] == true end))
            -- CGS story 23: setMarker / marker
            local SM, MK = LOW .. ".ui.game.grid.setMarker: ", LOW .. ".ui.game.grid.marker: "
            -- with a marker grid made and removed inside the case: fn(h) runs on it, its error (or "no error") returned
            local function onGrid(marker, fn)
                return function()
                    local h = UI.game.grid.create({ id = "ggm", host = "createServer", container = "ENEMYSLOTBOX", rows = 2, marker = marker })
                    local ok, err = pcall(fn, h)
                    local okS, state = pcall(UI.game.grid.marker, h, 1)
                    UI.game.grid.remove(h)
                    if ok then return "no error" end
                    return tostring(err) .. ((marker and okS and state ~= false) and " [state changed]" or "")
                end
            end
            local function raised(text) return E.ret(text, function(r) return tostring(r[1]):find(text, 1, true) ~= nil and not tostring(r[1]):find("[state changed]", 1, true) end) end
            case(P .. "gg-sm-pos0", "game.grid.setMarker(h, 0, true)", onGrid(true, function(h) UI.game.grid.setMarker(h, 0, true) end),
                raised(SM .. "pos must be an integer 1 to 64, got 0"))
            case(P .. "gg-sm-pos65", "game.grid.setMarker(h, 65, true)", onGrid(true, function(h) UI.game.grid.setMarker(h, 65, true) end),
                raised(SM .. "pos must be an integer 1 to 64, got 65"))
            case(P .. "gg-sm-posfrac", "game.grid.setMarker(h, 1.5, true)", onGrid(true, function(h) UI.game.grid.setMarker(h, 1.5, true) end),
                raised(SM .. "pos must be an integer 1 to 64, got 1.5"))
            case(P .. "gg-sm-on", "game.grid.setMarker(h, 1, 'yes')", onGrid(true, function(h) UI.game.grid.setMarker(h, 1, "yes") end),
                raised(SM .. "on must be a boolean, got 'yes'"))
            case(P .. "gg-sm-argc", "game.grid.setMarker(h, 1)", onGrid(true, function(h) UI.game.grid.setMarker(h, 1) end),
                raised(SM .. "expected 3 arguments (handle, pos, on), got 2"))
            case(P .. "gg-sm-nomarker", "game.grid.setMarker on a grid made without marker", onGrid(nil, function(h) UI.game.grid.setMarker(h, 1, true) end),
                raised(SM .. "game grid 'ggm' was created without marker (create it with marker = true)"))
            case(P .. "gg-mk-nomarker", "game.grid.marker on a grid made without marker", onGrid(nil, function(h) return UI.game.grid.marker(h, 1) end),
                raised(MK .. "game grid 'ggm' was created without marker"))
            case(P .. "gg-mk-pos", "game.grid.marker(h, 0)", onGrid(true, function(h) return UI.game.grid.marker(h, 0) end),
                raised(MK .. "pos must be an integer 1 to 64, got 0"))
            case(P .. "gg-mk-removed", "game.grid.marker on a removed grid", function()
                local h = UI.game.grid.create({ id = "ggm", host = "createServer", container = "ENEMYSLOTBOX", rows = 2, marker = true })
                UI.game.grid.remove(h)
                return UI.game.grid.marker(h, 1)
            end, E.err(MK .. "game grid 'ggm' was removed"))
            case(P .. "gg-sm-removed", "game.grid.setMarker on a removed grid", function()
                local h = UI.game.grid.create({ id = "ggm", host = "createServer", container = "ENEMYSLOTBOX", rows = 2, marker = true })
                UI.game.grid.remove(h)
                return UI.game.grid.setMarker(h, 1, true)
            end, E.err(SM .. "game grid 'ggm' was removed"))
            case(P .. "gg-sm-forged", "game.grid.setMarker({}, 1, true)", f(UI.game.grid.setMarker, {}, 1, true), E.err(SM .. "not a game grid handle"))
            case(P .. "gg-mk-nil", "game.grid.marker(nil, 1)", f(UI.game.grid.marker, nil, 1), E.err(MK .. "expected a game grid handle, got nil"))
            case(P .. "gg-sm-good", "game.grid.setMarker(h, 3, true); marker(h, 3) [a valid set reads back]", function()
                local h = UI.game.grid.create({ id = "ggm", host = "createServer", container = "ENEMYSLOTBOX", rows = 2, marker = true })
                UI.game.grid.setMarker(h, 3, true)
                local v = UI.game.grid.marker(h, 3)
                UI.game.grid.remove(h)
                return v
            end, E.ret("true", function(r) return r[1] == true end))
            case(P .. "gg-has-marker", "core.has('ui.game.grid.marker')", function() return core().has("ui.game.grid.marker") end, E.ret("true", function(r) return r[1] == true end))
            -- UI design system story 6: a first card without Button_48 (no game card): no brush, no raise, one WARN per
            -- container for the state (check.ps1 counts it)
            case(P .. "gg-frame-nobrush", "game grid's card brush of items with no game card [nil, no raise]", function()
                local GR = require(LOW .. ".ui.game.grid")
                local rec = { id = "ggnb", host = "createServer", container = "SkelNoCardBox" }
                local items = { { name = "NotACard", w = {} }, { el = {}, w = {} } }
                return GR._cardBrushOf(rec, items) == nil
            end, E.ret("true", function(r) return r[1] == true end))
        end)
    end
    return GG
end
