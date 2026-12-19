-- <Core>SkelTest's part for UI design system story 50 (the help line), loaded by main.lua with dofile (main.lua is at
-- Lua's 200-locals limit). Takes main.lua's helpers and returns:
--   steps()   the menu scenario's steps (1280x720 in the VM): window hlw (helpLine = true) with a list of three rows (help,
--             long help, none) and a hint bar; checks HLWSLOT (the slot exists, its height is theme.help.height),
--             HLWKEYS (keyboard focus shows the focused row's help, a real Down key moves it), HLWLONG (text over one line
--             ends in "more", in one line), HLWNONE (a row without help: an empty line), HLWPAD (with the pad as
--             the current device the line follows focus the same), HLWMOUSE (a real pointer move onto a row shows its help,
--             off every row: empty), HLWSTILL (Inner's and the hint bar's rectangles and the slot's are equal in every state:
--             no layout jump); shots hl-win-nightmare and hl-win-polar-night (the Theme setting switched live).
--   game(S, h)  steps for nativerow.lua's Create World pass (World Settings open): h = its helpers; see there.
-- Never keeps a UObject across steps: widgets are found again each time.
return function(X)
    local HP = {}
    local step, check, CORE, request, absR = X.step, X.check, X.CORE, X.request, X.absR
    local LOW = CORE:lower()
    local function core() return X.core() end
    local function v(o) if o == nil then return false end local ok, y = pcall(function() return o:IsValid() end) return ok and y == true end
    local function try(fn) local ok, r = pcall(fn) if ok then return r end return nil end
    local function msAfter(sec) local t = os.clock() + sec return function() return os.clock() >= t end end
    local function mod(name) return require(LOW .. ".ui." .. name) end
    local function rs(r) return r and string.format("(%.0f,%.0f)-(%.0f,%.0f)", r.l, r.t, r.r, r.b) or "?" end
    local function same(a, b) return a and b and math.abs(a.l - b.l) <= 1 and math.abs(a.t - b.t) <= 1 and math.abs(a.r - b.r) <= 1 and math.abs(a.b - b.b) <= 1 end
    local function centre(r) return math.floor((r.l + r.r) / 2 + 0.5), math.floor((r.t + r.b) / 2 + 0.5) end

    -- The newest widget of a class whose name starts with prefix (the line's pieces are made per widget; a closed window's
    -- stay until a GC).
    local function newest(cls, prefix)
        local best, bn = nil, -1
        for _, w in ipairs(FindAllOf(cls) or {}) do
            if v(w) then
                local n = try(function() return w:GetFName():ToString() end)
                if type(n) == "string" and n:find(prefix, 1, true) == 1 then
                    local k = tonumber(n:match("_(%d+)$")) or 0
                    if k > bn then best, bn = w, k end
                end
            end
        end
        return best
    end
    HP.newest = newest
    function HP.lineText()
        local t = newest("TextBlock", CORE .. "HelpText_")
        local s = t and try(function() return t:GetText():ToString() end)
        return type(s) == "string" and s or nil
    end
    function HP.lineBox() return newest("SizeBox", CORE .. "HelpBox_") end
    function HP.lines(s) if s == nil then return 0 end local n = 1 for _ in s:gmatch("\n") do n = n + 1 end return n end
    HP.SHORT = "Short help for the first row."
    HP.LONG = "A long help text that needs more than two lines of the help font to be shown in full, so the line has to cut it. " ..
        "It keeps going with more words, and more, and more, until it is certainly longer than two lines at this card's width."

    local function screenW(id)
        local want = LOW .. ":" .. CORE .. "SkelTest:#screen:" .. id
        for _, w in ipairs(FindAllOf("WBP_" .. CORE .. "Screen_C") or {}) do
            if v(w) and try(function() return w:IsInViewport() end) and try(function() return w.CoreTag:ToString() end) == want then return w end
        end
        return nil
    end
    local function tagged(id)
        local el = mod("common").els[id]
        local own = el and el.ref and try(function() return core().deref(el.ref) end)
        if own and v(own) then return own end
        return nil
    end
    local function key(k, label, after)
        step("help: key " .. label, function() return request("key " .. k), 20, "key " .. label end)
        step("help: settle " .. label, function() return msAfter(after or 0.8), 3 end)
    end
    local function move(label, finder)
        step("help: move " .. label, function()
            local x, y = finder()
            if not check(x ~= nil, "HLPOINT %s has a point", label) then return end
            return request(string.format("move %d %d", x, y)), 30, "move " .. label
        end)
        step("help: settle " .. label, function() return msAfter(1.0), 3 end)
    end
    local function shot(label) step("help: shot " .. label, function() return request("shot " .. label), 30, "screenshot " .. label end) end
    local function btnPoint(id)
        return function()
            local w = tagged(id)
            local r = w and absR(w)
            if r then return centre(r) end
        end
    end

    -- the canvas units to screen pixels: Inner's drawn height over its height in units (1280x720 draws the 1080 canvas at 2/3)
    function HP.scale()
        local sw = screenW("hlw")
        local r = sw and try(function() return absR(sw.Inner) end)
        local rec = mod("common").windows["hlw"]
        local u = rec and rec.card and rec.card.h
        if r and u and u > 0 then return (r.b - r.t) / u end
        return 1
    end
    local S = { rects = {} }
    -- the geometry that must not move: the slot, Inner (the content), the hint bar
    local function geom(label)
        local sw = screenW("hlw")
        local box = HP.lineBox()
        local g = { slot = box and absR(box), inner = sw and try(function() return absR(sw.Inner) end), hint = sw and try(function() return absR(sw.HintBox) end) }
        S.rects[label] = g
        return g
    end

    function HP.steps()
        local UI = function() return core().ui end
        step("help: open", function()
            local ui = UI()
            S.W = ui.screen.open{ id = "hlw", size = { w = 1000, h = 520 }, helpLine = true }
            S.L = ui.list.create{ id = "hlw.l", place = { screen = S.W, corner = "top-left" }, size = { 640, 240 } }
            S.btn = {}
            local helps = { HP.SHORT, HP.LONG, nil }
            for i = 1, 3 do
                local r = ui.row.create{ id = "hlw.r" .. i, place = { list = S.L }, help = helps[i] }
                ui.text.create{ id = "hlw.n" .. i, text = ({ "FIRST ROW", "SECOND ROW", "THIRD ROW" })[i], place = { row = r, fill = 1 } }
                S.btn[i] = ui.button.create{ id = "hlw.b" .. i, label = "GO " .. i, place = { row = r }, onClick = function() end }
            end
            ui.hints.create{ id = "hlw.h", place = { screen = S.W }, items = { { key = "a", label = "SELECT" } } }
            return msAfter(1.5), 4
        end)
        step("help: slot", function()
            local box = HP.lineBox()
            local h = box and absR(box)
            local want = require(LOW .. ".ui.theme").themes[mod("common").playerTheme() or "nightmare"].help.height
            check(box ~= nil and h and math.abs((h.b - h.t) / HP.scale() - want) <= 1.5, "HLWSLOT the slot exists, %s high (theme.help.height %s)", rs(h), tostring(want))
            core().ui.focus(S.btn[1])
            return msAfter(0.8), 3
        end)
        step("help: first row", function()
            local t = HP.lineText()
            geom("first")
            check(t == HP.SHORT, "HLWKEYS the focused row's help shows: %q", tostring(t))
        end)
        shot("hl-win-first")
        key("DOWN", "down to the long row")
        step("help: long row", function()
            local t = HP.lineText()
            geom("long")
            check(t ~= nil and t:sub(-7) == "\u{2026}more" and HP.lines(t) == 1 and t:sub(1, 20) == HP.LONG:sub(1, 20),
                "HLWLONG a text over one line ends in more, in one line (%d): %q", HP.lines(t), tostring(t))
        end)
        shot("hl-win-long")
        key("DOWN", "down to the row without help")
        step("help: no help", function()
            local t = HP.lineText()
            geom("none")
            check(t == "", "HLWNONE a row without help: an empty line (%q)", tostring(t))
        end)
        step("help: still", function()
            local a, b, c = S.rects.first, S.rects.long, S.rects.none
            local ok = a and b and c and same(a.slot, b.slot) and same(b.slot, c.slot) and same(a.inner, b.inner) and same(b.inner, c.inner) and same(a.hint, b.hint) and same(b.hint, c.hint)
            check(ok, "HLWSTILL the slot, Inner and the hint bar do not move between the three texts: slot %s %s %s; hint %s %s %s",
                rs(a and a.slot), rs(b and b.slot), rs(c and c.slot), rs(a and a.hint), rs(b and b.hint), rs(c and c.hint))
            -- the pad as the current device: the line follows focus the same
            core().ui.debug.device("gamepad")
            core().ui.focus(S.btn[1])
            return msAfter(0.8), 3
        end)
        step("help: pad", function()
            local d = core().ui.device()
            local t1 = HP.lineText()
            core().ui.focus(S.btn[2])
            S.padFirst = t1
            return msAfter(0.8), 3
        end)
        step("help: pad second", function()
            local t2 = HP.lineText()
            check(core().ui.device() == "gamepad" and S.padFirst == HP.SHORT and t2 ~= nil and t2:sub(-7) == "\u{2026}more",
                "HLWPAD with the pad current the line follows focus: %q then %q", tostring(S.padFirst), tostring(t2))
            core().ui.debug.device(nil)
            core().ui.focus(S.btn[3])
            return msAfter(0.5), 2
        end)
        -- the mouse: a real move onto a row's button, then off every row
        move("onto the first row", btnPoint("hlw.b1"))
        step("help: mouse first", function()
            local t = HP.lineText()
            check(t == HP.SHORT, "HLWMOUSE the pointer on the first row shows its help (focus was on the third): %q", tostring(t))
        end)
        move("onto the long row", btnPoint("hlw.b2"))
        step("help: mouse long", function()
            local t = HP.lineText()
            check(t ~= nil and t:sub(-7) == "\u{2026}more", "HLWMOUSE2 the pointer on the long row shows it cut: %q", tostring(t))
        end)
        move("off every row", function() return 40, 40 end)
        step("help: mouse off", function()
            local t = HP.lineText()
            check(t == "", "HLWMOUSE3 the pointer off every row: an empty line (%q)", tostring(t))
        end)
        move("back onto the first row (for the shots: the mouse mode shows the pointer's row)", btnPoint("hlw.b1"))
        shot("hl-win-nightmare")
        step("help: theme polar-night", function()
            ModRef:SetSharedVariable(LOW .. ".ui.theme", "polar-night")
            return msAfter(2.5), 6
        end)
        step("help: polar-night check", function()
            local t = HP.lineText()
            local box = HP.lineBox()
            local h = box and absR(box)
            local want = require(LOW .. ".ui.theme").themes["polar-night"].help.height
            check(t == HP.SHORT and h and math.abs((h.b - h.t) / HP.scale() - want) <= 1.5, "HLWTHEME polar-night: the line shows %q in a slot %s high (polar-night help.height %s)", tostring(t), rs(h), tostring(want))
        end)
        shot("hl-win-polar-night")
        -- the real pointer moves left the input mode on "mouse"; the scenarios after this one (themes) read key-focus looks
        key("DOWN", "a real key: back to the keys mode before the window closes")
        step("help: close", function()
            ModRef:SetSharedVariable(LOW .. ".ui.theme", "auto")
            local ui = UI()
            ui.screen.close(S.W)
            return msAfter(0.8), 3
        end)
    end

    return HP
end
