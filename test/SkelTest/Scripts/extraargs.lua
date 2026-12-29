-- <Core>SkelTest's part for core story 83 (every core.ui function refuses extra arguments), loaded by main.lua with dofile
-- (main.lua is at Lua's 200-locals limit). Takes main.lua's helpers and returns:
--   cases(phase)   one step: walks core.ui itself (never a list of its own), opens a window, makes one element of each
--                  kind that has a handle, and calls every function with 12 arguments: the first a live handle of its
--                  kind, or a function, a token or a game screen's name where that is what it takes. Each call is one
--                  CASE <phase>.extra-<path> and must raise "<core>.ui.<path>: expected ... got 12". Then
--                  EXTRAARGS <phase> (as many cases as features.lua's UI table) and EXTRAKEPT <phase> (the elements and
--                  the window are as they were: nothing was read or changed by a refused call). Everything is removed.
--                  A new kind without an element here fails its cases.
-- Never keeps a UObject: handles only.
return function(X)
    local EX = {}
    local case, E, step, check, CORE = X.case, X.E, X.step, X.check, X.CORE
    local function core() return X.core() end
    local LOW = CORE:lower()
    local N = 12

    -- The functions whose first argument isn't a handle.
    local NONE, FN, TOKEN, OPTS = {}, {}, {}, {}
    for _, p in ipairs({ "hud.find", "hud.stats", "hud.isVisible", "journal.find", "journal.isOpen", "journal.stats", "text.stats",
        "button.stats", "menu.isOpen", "screen.top", "game.worldTabs.stats", "device", "debug.device", "elements",
        "confirm.close", "confirm.isOpen", "theme.names" }) do NONE[p] = true end
    for _, p in ipairs({ "hud.watch", "journal.watch", "menu.watch", "screen.watch" }) do FN[p] = true end
    for _, p in ipairs({ "hud.unwatch", "journal.unwatch", "menu.unwatch", "screen.unwatch", "game.unwatch" }) do TOKEN[p] = true end
    for _, p in ipairs({ "text.create", "panel.create", "button.create", "menu.entry", "screen.open", "list.create", "row.create",
        "image.create", "checkbox.create", "choice.create", "choice.range", "slider.create", "textbox.create", "tabs.create",
        "hints.create", "notice.create", "game.tabs.create", "game.grid.create", "game.worldTabs.create", "debug.audit",
        "dropdown.create", "filterline.create", "badge.create", "progress.create", "spinner.create", "confirm.open" }) do OPTS[p] = true end
    -- Functions on core.ui itself (or in debug) that take an element's handle.
    local OF = { place = "text", focus = "button", ["debug.overlaps"] = "text" }

    local function functions()
        local out = {}
        local function walk(t, prefix)
            for k, v in pairs(t) do
                local p = prefix == "" and k or (prefix .. "." .. k)
                if type(v) == "function" then out[#out + 1] = { path = p, fn = v }
                elseif type(v) == "table" then walk(v, p) end
            end
        end
        walk(core().ui, "")
        table.sort(out, function(a, b) return a.path < b.path end)
        return out
    end

    -- One element of each kind, in window W; a kind that can't be made is a failed check.
    local function make(phase, H)
        local UI = core().ui
        local fn = function() end
        local function one(kind, f)
            local ok, h = pcall(f)
            if ok and h ~= nil then H[kind] = h
            else check(false, "EXTRAARGS %s: no %s was made (%s)", phase, kind, tostring(h):match("^[^\n]*")) end
        end
        one("screen", function() return UI.screen.open{ id = "xa", over = "match", size = { w = 1600, h = 900 } } end)
        local W = H.screen
        if W == nil then return end
        local at = { screen = W, corner = "top-left" }
        one("text", function() return UI.text.create{ id = "xa.text", text = "EXTRA", place = at } end)
        one("panel", function() return UI.panel.create{ id = "xa.panel", place = at } end)
        one("button", function() return UI.button.create{ id = "xa.button", label = "B", place = at, onClick = fn } end)
        one("list", function() return UI.list.create{ id = "xa.list", place = { screen = W, corner = "top-right" }, size = { 320, 120 } } end)
        one("row", function() return UI.row.create{ id = "xa.row", place = { list = H.list }, marker = true } end)
        one("image", function() return UI.image.create{ id = "xa.image", place = at, image = { icon = "gear" } } end)
        one("checkbox", function() return UI.checkbox.create{ id = "xa.checkbox", checked = false, onChange = fn, place = at } end)
        one("choice", function() return UI.choice.create{ id = "xa.choice", options = { "A", "B" }, selected = 1, onChange = fn, place = at } end)
        one("slider", function() return UI.slider.create{ id = "xa.slider", min = 0, max = 10, step = 1, value = 1, onChange = fn, place = at } end)
        one("textbox", function() return UI.textbox.create{ id = "xa.textbox", text = "T", place = at } end)
        one("tabs", function()
            return UI.tabs.create{ id = "xa.tabs", place = at, tabs = { { id = "a", label = "A" } }, selected = "a", onSelect = fn, keys = false }
        end)
        one("hints", function() return UI.hints.create{ id = "xa.hints", place = { screen = W }, items = {} } end)
        one("notice", function() return UI.notice.create{ id = "xa.notice", text = "N", place = at } end)
        one("dropdown", function() return UI.dropdown.create{ id = "xa.dropdown", options = { "A" }, onChange = fn, place = at } end)
        one("filterline", function() return UI.filterline.create{ id = "xa.filterline", shown = 1, total = 2, place = at } end)
        one("badge", function() return UI.badge.create{ id = "xa.badge", text = "B", place = at } end)
        one("progress", function() return UI.progress.create{ id = "xa.progress", value = 0.5, place = at } end)
        one("spinner", function() return UI.spinner.create{ id = "xa.spinner", place = at } end)
        one("menu", function() return UI.menu.entry{ id = "xa.entry", label = { en = "EXTRA" }, onClick = fn } end)
        one("game.tabs", function()
            return UI.game.tabs.create{ id = "xa.gametabs", host = "createServer", container = "VerticalBox_1",
                tabs = { { id = "a", label = "A" } }, groups = {}, selected = "a", onSelect = fn, keys = false }
        end)
        one("game.grid", function()
            return UI.game.grid.create{ id = "xa.grid", host = "createServer", container = "ENEMYSLOTBOX", rows = 1 }
        end)
        one("game.worldTabs", function() return UI.game.worldTabs.create{ id = "xa.worldtabs", keys = false } end)
    end

    local function remove(H)
        local UI = core().ui
        if H.menu then pcall(UI.menu.removeEntry, H.menu) end
        for _, kind in ipairs({ "game.worldTabs", "game.grid", "game.tabs" }) do
            local m = UI.game[kind:match("[^.]+$")]
            if H[kind] then pcall(m.remove, H[kind]) end
        end
        for _, kind in ipairs({ "spinner", "progress", "badge", "filterline", "dropdown", "notice", "hints", "tabs", "textbox", "slider",
            "choice", "checkbox", "image", "row", "list", "button", "panel", "text" }) do
            if H[kind] then
                local ok, err = pcall(UI[kind].remove, H[kind])
                check(ok, "EXTRAARGS removing the %s: %s", kind, ok and "ok" or tostring(err):match("^[^\n]*"))
            end
        end
        if H.screen then pcall(UI.screen.close, H.screen) end
    end

    -- Every element's plain fields (kind, text, visibility wish ...): what a refused call must leave alone.
    local function snapshot()
        local rows = {}
        for id, el in pairs(require(LOW .. ".ui.common").els) do
            local parts = {}
            for k, v in pairs(el) do
                local t = type(v)
                if t == "string" or t == "number" or t == "boolean" then parts[#parts + 1] = tostring(k) .. "=" .. tostring(v) end
            end
            table.sort(parts)
            rows[#rows + 1] = tostring(id) .. "{" .. table.concat(parts, ",") .. "}"
        end
        table.sort(rows)
        return table.concat(rows, ";"), #rows
    end

    -- Core's own elements of the window (its BACK button stays registered for a reopen) go too: a later phase's
    -- text.stats control counts this mod's elements.
    local function sweepUp(phase, start)
        local C, T = require(LOW .. ".ui.common"), require(LOW .. ".ui.text")
        local made = {}
        for id in pairs(C.els) do if not start[id] then made[#made + 1] = id end end
        table.sort(made)
        for _, id in ipairs(made) do if C.els[id] then pcall(T._remove, C.els[id]) end end
        local left = {}
        for id in pairs(C.els) do if not start[id] then left[#left + 1] = tostring(id) end end
        check(#left == 0, "EXTRAARGS %s removed core's own elements (%s); left: %s", phase, table.concat(made, " "), table.concat(left, " "))
    end

    function EX.cases(phase)
        step(phase .. ": extra argument cases", function()
            local H = {}
            local start = {}
            for id in pairs(require(LOW .. ".ui.common").els) do start[id] = true end
            make(phase, H)
            local before, count = snapshot()
            local made = 0
            for _, f in ipairs(functions()) do
                made = made + 1
                local path = f.path
                local args = {}
                local kind = OF[path] or path:match("^(.*)%.[^.]+$") or path
                if FN[path] then args[1] = function() end
                elseif TOKEN[path] then args[1] = 1
                elseif path == "game.watch" then args[1], args[2] = "createServer", function() end
                elseif path == "game.isOpen" then args[1] = "createServer"
                elseif path == "theme.get" then args[1] = "polar-night"
                elseif path == "text.tagOf" then args[1] = "xa.text"
                elseif path == "row.resetFocused" then args[1] = {}
                elseif OPTS[path] then args[1] = {}
                elseif not NONE[path] then args[1] = H[kind] end
                local id = phase .. ".extra-" .. path
                local prefix = LOW .. ".ui." .. path .. ": expected "
                local needs = not (NONE[path] or FN[path] or TOKEN[path] or OPTS[path] or args[1] ~= nil)
                if needs then
                    check(false, "CASE %s: no live element of kind '%s' to call it with", id, kind)
                else
                    case(id, "ui." .. path .. "(<12 arguments>)", function() return f.fn(table.unpack(args, 1, N)) end,
                        { what = "'" .. prefix .. "... got 12'", test = function(ok, r)
                            local line = tostring(r[1]):match("^[^\n]*")
                            return not ok and line:sub(1, #prefix) == prefix and line:find(", got 12$") ~= nil
                        end })
                end
            end
            local want = #require(LOW .. ".features").UI
            check(made == want, "EXTRAARGS %s cases=%d of %d", phase, made, want)
            local after, countAfter = snapshot()
            local open = false
            if H.screen then
                local okO, o = pcall(core().ui.screen.isOpen, H.screen)
                open = okO and o == true
            end
            check(count > 0 and before == after and open, "EXTRAKEPT %s elements=%d after=%d unchanged=%s window open=%s",
                phase, count, countAfter, tostring(before == after), tostring(open))
            remove(H)
            sweepUp(phase, start)
        end)
    end

    return EX
end
