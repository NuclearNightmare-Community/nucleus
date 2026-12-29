-- <Core>SkelTest's part for game update V8.3.3 story 13 (core.ui.game.worldTabs: the game's own World Settings tab bar
-- adopted), loaded by main.lua with dofile (main.lua is at Lua's 200-locals limit). Takes main.lua's helpers and returns:
--   cases(phase)   the wt-* bad-input cases of every new entry point (create, select, selected, setBadge, setKeys, askReset,
--                  remove, and core.has for the five new names): shapes that raise and leave nothing made, forged handles, a
--                  second bar in one Lua state, an id that is another element's, a theme set twice with different values.
-- The live paths (the game's tabs clicked, the placed elements in their group boxes, a badge on the game's label, the reset
-- confirm with its count, LB/RB and Q/E, the Nucleus look on Create World) are the createserver scenario's WORLDTABS step
-- (steps(), below), run on the VM where the real bar exists.
return function(X)
    local WT = {}
    local case, E, step, check, say, CORE = X.case, X.E, X.step, X.check, X.say, X.CORE
    local function core() return X.core() end
    local LOW = CORE:lower()
    local function f(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end

    function WT.cases(phase)
        local P = phase .. "."
        step(phase .. ": world tabs cases", function()
            local UI = core().ui
            local W = UI.game.worldTabs
            local WC = LOW .. ".ui.game.worldTabs.create: "
            local function pre(fn) return LOW .. ".ui.game.worldTabs." .. fn .. ": " end
            local fn = function() end
            local function wt(o)
                local t = { id = "wtx", onSelect = fn }
                for k, v in pairs(o) do t[k] = v end
                return function() return W.create(t) end
            end
            -- a live bar for the handle cases; always removed again
            local function withBar(body)
                return function()
                    local h = W.create({ id = "wtx", onSelect = fn })
                    local ok, res = pcall(body, h)
                    W.remove(h)
                    if ok then return res end
                    return tostring(res)
                end
            end
            local function raisesWith(text)
                return E.ret("an error with '" .. text .. "'", function(r) return tostring(r[1]):find(text, 1, true) ~= nil end)
            end

            case(P .. "wt-notable", "game.worldTabs.create(5)", f(W.create, 5), E.err(WC .. "expected a table"))
            case(P .. "wt-two", "game.worldTabs.create({}, 1)", f(W.create, {}, 1), E.err(WC .. "expected 1 argument (a table), got 2"))
            case(P .. "wt-unknown", "game.worldTabs.create{ bogus = 1 }", wt({ bogus = 1 }), E.err(WC .. "unknown key 'bogus' (valid: id, keys, onReset, onSelect, othersTab, theme)"))
            case(P .. "wt-host", "game.worldTabs.create{ host = 'createServer' } (the screen is fixed)", wt({ host = "createServer" }), E.err(WC .. "unknown key 'host'"))
            case(P .. "wt-id-nil", "game.worldTabs.create{ no id }", f(W.create, { onSelect = fn }), E.err(WC .. "id must be a string, got nil"))
            case(P .. "wt-id-chars", "game.worldTabs.create{ id = 'a b' }", wt({ id = "a b" }), E.err(WC .. "id 'a b' has characters outside"))
            case(P .. "wt-onselect-num", "game.worldTabs.create{ onSelect = 5 }", wt({ onSelect = 5 }), E.err(WC .. "onSelect must be a function or nil, got 5"))
            case(P .. "wt-onreset-str", "game.worldTabs.create{ onReset = 'x' }", wt({ onReset = "x" }), E.err(WC .. "onReset must be a function or nil, got 'x'"))
            case(P .. "wt-keys-str", "game.worldTabs.create{ keys = 'yes' }", wt({ keys = "yes" }), E.err(WC .. "keys must be a boolean or nil, got 'yes'"))
            case(P .. "wt-theme-bad", "game.worldTabs.create{ theme = 'bogus' }", wt({ theme = "bogus" }), E.err(WC .. "theme must be one of nightmare, polar-night or nil, got 'bogus'"))
            case(P .. "wt-theme-num", "game.worldTabs.create{ theme = 5 }", wt({ theme = 5 }), E.err(WC .. "theme must be one of nightmare, polar-night or nil, got 5"))
            case(P .. "wt-theme-table", "game.worldTabs.create{ theme = {} }", wt({ theme = {} }), E.err(WC .. "theme must be one of nightmare, polar-night or nil, got table"))
            case(P .. "wt-others-bad", "game.worldTabs.create{ othersTab = 'moon' }", wt({ othersTab = "moon" }),
                E.err(WC .. "othersTab must be one of expedition, crew, enemies, supplies or nil, got 'moon'"))
            case(P .. "wt-others-num", "game.worldTabs.create{ othersTab = 5 }", wt({ othersTab = 5 }),
                E.err(WC .. "othersTab must be one of expedition, crew, enemies, supplies or nil, got 5"))
            case(P .. "wt-theme-twice", "game.worldTabs.create{ theme = 'polar-night' } then { theme = 'nightmare' } [the second raises; the first removed]", function()
                local h = W.create({ id = "wtx", onSelect = fn, theme = "polar-night" })
                local ok2, err = pcall(W.create, { id = "wtx", onSelect = fn, theme = "nightmare" })
                W.remove(h)
                if ok2 then return "no error" end
                return tostring(err)
            end, raisesWith(WC .. "theme 'nightmare' differs from the theme 'polar-night' this mod already named for createServer"))
            case(P .. "wt-second", "game.worldTabs.create twice with two ids [one bar per Lua state; the first removed]", function()
                local h = W.create({ id = "wtx", onSelect = fn })
                local ok2, err = pcall(W.create, { id = "wty", onSelect = fn })
                W.remove(h)
                if ok2 then return "no error" end
                return tostring(err)
            end, raisesWith(WC .. "this mod already has game world tab bar 'wtx' (one per Lua state)"))
            case(P .. "wt-id-clash", "game.worldTabs.create{ id = <a text's id> }", function()
                local t = UI.text.create({ id = "wtx", text = "x" })
                local ok2, err = pcall(W.create, { id = "wtx", onSelect = fn })
                UI.text.remove(t)
                if ok2 then return "no error" end
                return tostring(err)
            end, raisesWith(WC .. "id 'wtx' is already a text element of this mod"))
            case(P .. "wt-none-made", "text.create{ id = 'wtx' } after the refused creates [the id is free, no bar is left]", function()
                local h = UI.text.create({ id = "wtx", text = "x" })
                UI.text.remove(h)
                return true
            end, E.ret("true", function(r) return r[1] == true end))
            -- handles
            case(P .. "wt-select-forged", "game.worldTabs.select({}, 'crew')", f(W.select, {}, "crew"), E.err(pre("select") .. "not a game world tab bar handle"))
            case(P .. "wt-select-nil", "game.worldTabs.select(nil, 'crew')", f(W.select, nil, "crew"), E.err(pre("select") .. "expected a game world tab bar handle, got nil"))
            case(P .. "wt-selected-nil", "game.worldTabs.selected(nil)", f(W.selected, nil), E.err(pre("selected") .. "expected a game world tab bar handle, got nil"))
            case(P .. "wt-selected-forged", "game.worldTabs.selected({})", f(W.selected, {}), E.err(pre("selected") .. "not a game world tab bar handle"))
            case(P .. "wt-setbadge-forged", "game.worldTabs.setBadge({}, 'crew', '1')", f(W.setBadge, {}, "crew", "1"), E.err(pre("setBadge") .. "not a game world tab bar handle"))
            case(P .. "wt-setkeys-forged", "game.worldTabs.setKeys({}, true)", f(W.setKeys, {}, true), E.err(pre("setKeys") .. "not a game world tab bar handle"))
            case(P .. "wt-askreset-forged", "game.worldTabs.askReset({})", f(W.askReset, {}), E.err(pre("askReset") .. "not a game world tab bar handle"))
            case(P .. "wt-askreset-nil", "game.worldTabs.askReset(nil)", f(W.askReset, nil), E.err(pre("askReset") .. "expected a game world tab bar handle, got nil"))
            case(P .. "wt-remove-forged", "game.worldTabs.remove({})", f(W.remove, {}), E.err(pre("remove") .. "not a game world tab bar handle"))
            case(P .. "wt-remove-two", "game.worldTabs.remove({}, 1)", f(W.remove, {}, 1), E.err(pre("remove") .. "expected 1 argument (handle), got 2"))
            -- a live bar
            case(P .. "wt-select-unknown", "game.worldTabs.select(h, 'moon')", withBar(function(h) return select(2, pcall(W.select, h, "moon")) end),
                raisesWith(pre("select") .. "'moon' is not a tab of game world tab bar 'wtx' (valid: expedition, crew, enemies, supplies)"))
            case(P .. "wt-select-num", "game.worldTabs.select(h, 5)", withBar(function(h) return select(2, pcall(W.select, h, 5)) end),
                raisesWith(pre("select") .. "id must be a tab id (expedition, crew, enemies, supplies), got 5"))
            case(P .. "wt-select-argc", "game.worldTabs.select(h)", withBar(function(h) return select(2, pcall(W.select, h)) end),
                raisesWith(pre("select") .. "expected 2 arguments (handle, id), got 1"))
            case(P .. "wt-selected-two", "game.worldTabs.selected(h, 1)", withBar(function(h) return select(2, pcall(W.selected, h, 1)) end),
                raisesWith(pre("selected") .. "expected 1 argument (handle), got 2"))
            case(P .. "wt-select-noscreen", "game.worldTabs.select(h, 'crew') with no screen open [nothing to select on: no error, the selection stays]", withBar(function(h)
                local ok, err = pcall(W.select, h, "crew")
                if not ok then return tostring(err) end
                return W.selected(h)
            end), E.ret("expedition", function(r) return r[1] == "expedition" end))
            case(P .. "wt-selected-first", "game.worldTabs.selected(h) before any screen", withBar(function(h) return W.selected(h) end),
                E.ret("expedition", function(r) return r[1] == "expedition" end))
            case(P .. "wt-setbadge-unknown", "game.worldTabs.setBadge(h, 'moon', '1')", withBar(function(h) return select(2, pcall(W.setBadge, h, "moon", "1")) end),
                raisesWith(pre("setBadge") .. "'moon' is not a tab of game world tab bar 'wtx'"))
            case(P .. "wt-setbadge-long", "game.worldTabs.setBadge(h, 'crew', 9 bytes)", withBar(function(h) return select(2, pcall(W.setBadge, h, "crew", "123456789")) end),
                raisesWith(pre("setBadge") .. "text is 9 bytes, 0 to 8 allowed"))
            case(P .. "wt-setbadge-num", "game.worldTabs.setBadge(h, 'crew', 5)", withBar(function(h) return select(2, pcall(W.setBadge, h, "crew", 5)) end),
                raisesWith(pre("setBadge") .. "text must be a string or nil, got 5"))
            case(P .. "wt-setbadge-utf8", "game.worldTabs.setBadge(h, 'crew', <bad UTF-8>)", withBar(function(h) return select(2, pcall(W.setBadge, h, "crew", "\xff")) end),
                raisesWith(pre("setBadge") .. "text is not valid UTF-8"))
            case(P .. "wt-setbadge-argc", "game.worldTabs.setBadge(h)", withBar(function(h) return select(2, pcall(W.setBadge, h)) end),
                raisesWith(pre("setBadge") .. "expected 2 or 3 arguments"))
            case(P .. "wt-setbadge-ok", "game.worldTabs.setBadge(h, 'crew', '3') then nil, no screen open", withBar(function(h)
                W.setBadge(h, "crew", "3")
                W.setBadge(h, "crew", nil)
                return true
            end), E.ret("true", function(r) return r[1] == true end))
            case(P .. "wt-setbadge-ctl", "game.worldTabs.setBadge(h, 'crew', 'a\nb')", withBar(function(h) return select(2, pcall(W.setBadge, h, "crew", "a\nb")) end),
                raisesWith(pre("setBadge") .. "text must not hold control characters"))
            case(P .. "wt-setmarker-forged", "game.worldTabs.setMarker({}, 'crew', true)", f(W.setMarker, {}, "crew", true), E.err(pre("setMarker") .. "not a game world tab bar handle"))
            case(P .. "wt-setmarker-unknown", "game.worldTabs.setMarker(h, 'moon', true)", withBar(function(h) return select(2, pcall(W.setMarker, h, "moon", true)) end),
                raisesWith(pre("setMarker") .. "'moon' is not a tab of game world tab bar 'wtx'"))
            case(P .. "wt-setmarker-id", "game.worldTabs.setMarker(h, 5, true)", withBar(function(h) return select(2, pcall(W.setMarker, h, 5, true)) end),
                raisesWith(pre("setMarker") .. "id must be a tab id"))
            case(P .. "wt-setmarker-text", "game.worldTabs.setMarker(h, 'crew', '1')", withBar(function(h) return select(2, pcall(W.setMarker, h, "crew", "1")) end),
                raisesWith(pre("setMarker") .. "on must be a boolean, got"))
            case(P .. "wt-setmarker-nil", "game.worldTabs.setMarker(h, 'crew')", withBar(function(h) return select(2, pcall(W.setMarker, h, "crew")) end),
                raisesWith(pre("setMarker") .. "expected 3 arguments (handle, id, on), got 2"))
            case(P .. "wt-setmarker-extra", "game.worldTabs.setMarker(h, 'crew', true, 1)", withBar(function(h) return select(2, pcall(W.setMarker, h, "crew", true, 1)) end),
                raisesWith(pre("setMarker") .. "expected 3 arguments (handle, id, on), got 4"))
            case(P .. "wt-setmarker-ok", "game.worldTabs.setMarker(h, 'crew', true) then false, no screen open", withBar(function(h)
                W.setMarker(h, "crew", true)
                W.setMarker(h, "crew", false)
                return true
            end), E.ret("true", function(r) return r[1] == true end))
            case(P .. "wt-removed-setmarker", "game.worldTabs.setMarker(<a removed bar>, 'crew', true)", function()
                local h = W.create({ id = "wtx", onSelect = fn })
                W.remove(h)
                local ok, err = pcall(W.setMarker, h, "crew", true)
                if ok then return "no error" end
                return tostring(err)
            end, raisesWith(pre("setMarker") .. "game world tab bar 'wtx' was removed"))
            case(P .. "wt-setkeys-argc", "game.worldTabs.setKeys(h)", withBar(function(h) return select(2, pcall(W.setKeys, h)) end),
                raisesWith(pre("setKeys") .. "expected 2 arguments (handle, on), got 1"))
            case(P .. "wt-askreset-keysoff", "game.worldTabs.askReset(<a bar with onReset, keys off>)", function()
                local h = W.create({ id = "wtx", onSelect = fn, onReset = fn, keys = false })
                local ok, res = pcall(W.askReset, h)
                W.remove(h)
                if not ok then return tostring(res) end
                return res
            end, E.ret("false", function(r) return r[1] == false end))
            case(P .. "wt-stats", "game.worldTabs.stats()", function() return type(W.stats()) end, E.ret("table", function(r) return r[1] == "table" end))
            case(P .. "wt-stats-arg", "game.worldTabs.stats(1)", f(W.stats, 1), E.err(pre("stats") .. "expected 0 arguments, got 1"))
            case(P .. "wt-removed-select", "game.worldTabs.select(<a removed bar>, 'crew')", function()
                local h = W.create({ id = "wtx", onSelect = fn })
                W.remove(h)
                local ok, err = pcall(W.select, h, "crew")
                if ok then return "no error" end
                return tostring(err)
            end, raisesWith(pre("select") .. "game world tab bar 'wtx' was removed"))
            case(P .. "wt-removed-setbadge", "game.worldTabs.setBadge(<a removed bar>, 'crew', '1')", function()
                local h = W.create({ id = "wtx", onSelect = fn })
                W.remove(h)
                local ok, err = pcall(W.setBadge, h, "crew", "1")
                if ok then return "no error" end
                return tostring(err)
            end, raisesWith(pre("setBadge") .. "game world tab bar 'wtx' was removed"))
            case(P .. "wt-removed-askreset", "game.worldTabs.askReset(<a removed bar>)", function()
                local h = W.create({ id = "wtx", onSelect = fn, onReset = fn })
                W.remove(h)
                local ok, err = pcall(W.askReset, h)
                if ok then return "no error" end
                return tostring(err)
            end, raisesWith(pre("askReset") .. "game world tab bar 'wtx' was removed"))
            case(P .. "wt-removed-setkeys", "game.worldTabs.setKeys(<a removed bar>, true)", function()
                local h = W.create({ id = "wtx", onSelect = fn })
                W.remove(h)
                local ok, err = pcall(W.setKeys, h, true)
                if ok then return "no error" end
                return tostring(err)
            end, raisesWith(pre("setKeys") .. "game world tab bar 'wtx' was removed"))
            case(P .. "wt-setkeys-str", "game.worldTabs.setKeys(h, 'on')", withBar(function(h) return select(2, pcall(W.setKeys, h, "on")) end),
                raisesWith(pre("setKeys") .. "on must be a boolean, got 'on'"))
            case(P .. "wt-askreset-noreset", "game.worldTabs.askReset(<a bar without onReset>)", withBar(function(h) return select(2, pcall(W.askReset, h)) end),
                raisesWith(pre("askReset") .. "game world tab bar 'wtx' has no onReset"))
            case(P .. "wt-askreset-closed", "game.worldTabs.askReset(<a bar with onReset>) with no screen open", function()
                local h = W.create({ id = "wtx", onSelect = fn, onReset = fn })
                local ok, res = pcall(W.askReset, h)
                W.remove(h)
                if not ok then return tostring(res) end
                return res
            end, E.ret("false", function(r) return r[1] == false end))
            case(P .. "wt-removed", "game.worldTabs.selected(<a removed bar>)", function()
                local h = W.create({ id = "wtx", onSelect = fn })
                W.remove(h)
                W.remove(h) -- again: quiet
                local ok, err = pcall(W.selected, h)
                if ok then return "no error" end
                return tostring(err)
            end, raisesWith(pre("selected") .. "game world tab bar 'wtx' was removed"))
            case(P .. "wt-has", "core.has(ui.game.worldTabs and its four parts)", function()
                local c = core()
                return c.has("ui.game.worldTabs") and c.has("ui.game.worldTabs.badge") and c.has("ui.game.worldTabs.marker") and c.has("ui.game.worldTabs.reset")
                    and c.has("ui.game.worldTabs.keys") and c.has("ui.game.worldTabs.theme")
            end, E.ret("true", function(r) return r[1] == true end))
        end)
    end

    -- ---------------------------------------------------------------- the createserver scenario's WORLDTABS block
    -- On the VM at 1280x720, appended to gamescreen.lua's build after its last open (H.n, the next open's number): one bar
    -- (theme polar-night, onSelect, onReset) with a text placed in each of the four tabs, one with no tab and a marker row on Crew,
    -- a badge on Enemies, made before the screen opens. Open Create World, CONFIGURE, then:
    --   WTPLACED   each text's widget is a child of its own Groups[i] (and of no other), the one with no tab a child of
    --              VerticalBox_202, only Expedition's group drawn
    --   WTCLICK    a real click on each game tab (Crew, Enemies, Supplies, Expedition): that group alone drawn, selected(h) the id,
    --              onSelect('<id>', 'click') once
    --   WTBADGE    Enemies' label shows its own text plus " 3"; setBadge(nil) puts the original back
    --   WTRESET    one custom value on Crew: askReset opens core's confirm over the screen saying 1 CUSTOM VALUE; Escape closes it
    --              with no callback; the confirm again and a real click on RESET TAB runs onReset(h, 'crew') once; Enemies: false
    --   WTKEYS     real E and Q presses: the game's tab steps with wrap and onSelect('<id>', 'keys')
    --   WTTHEME    the Theme setting on Auto with the bar's owner named polar-night: Create World drawn in the Nucleus look, no core
    --              tab widget on the screen; shot wt-polar-night
    --   WTTABFLAT  (story 47; release 15 polish story 18) the four game tabs flat in the Nucleus tab look: every state a plain white Box
    --              with no image, the button's BackgroundColor the theme's plate when due and clear otherwise, the labels in the tab role's inks, the shown tab's marker the accent underline; shots
    --              wt-tabhover-polar-night (a tab hovered) and, with the game's own look, wt-stock (WTTABLOOK: the worn strip stays)
    --   WTHOVERMOVE (story 18) the pointer moved in steps across the tabs, each tab's drawn plate judged every game tick; WTTABRESTORE
    --              Nightmare on the open screen puts BackgroundColor and the brushes back; the pixel check is test/tabhover-sweep.ps1
    --   WTCHECK    (design language ticket 46) the game's check boxes in core's flat icons and tints under Polar Night (WTCHECKHOVER,
    --              WTCHECKFOCUS: the ticked one hovered and key-focused; shots wt-check-hover, wt-check-focus), their archetype's
    --              brushes again under Nightmare (WTCHECKSTOCK; shot wt-check-nightmare)
    --   WTREMOVE   remove puts a badge's label back and the elements back in VerticalBox_202; the owner is cleared
    --   (game update V8.3.3 story 15, one left edge: marker rows on Expedition, Crew and Enemies; after each tab's click)
    --   WTEDGE     per tab: the left of each game label read from the live geometry against the marker row's label (game rows that
    --              start with their label within the audit tolerance of it; Crew's rows start with a check box, so those are
    --              compared among themselves), and core.ui.debug.audit on the open screen reports no R11 fault; shots wt-tab0..3
    --   WTEDGEBACK a marker row removed alone puts its tab's labels back and leaves the other tabs padded
    --   WTEDGEPAD  after remove every game label's Slot padding is the recorded one: the marker column less than while padded in
    --              the three tabs with a marker row, unchanged in Supplies; WTEDGESTOCK a fresh open with no bar reads the same
    function WT.steps(S, H)
        local W = { ev = {}, resets = {}, rowResets = 0, els = {}, tabs = { "expedition", "crew", "enemies", "supplies" } }
        local HOST, VB = "createServer", "VerticalBox_202"
        local function try(fn) local ok, r = pcall(fn) if ok then return r end return nil end
        local function v(o) return o ~= nil and try(function() return o:IsValid() end) == true end
        local function prop(o, k) if not v(o) then return nil end local p = try(function() return o[k] end) return v(p) and p or nil end
        local function fname(o) return v(o) and try(function() return o:GetFName():ToString() end) or "?" end
        local function mod(name) return require(LOW .. ".ui." .. name) end
        local function msAfter(sec) local t = os.clock() + sec return function() return os.clock() >= t end end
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
        local function rootOf(s) local t = try(function() return s.WidgetTree end) return t and prop(t, "RootWidget") or nil end
        local function bar() local s = H.screen() local r = s and rootOf(s) return r and findIn(r, "NNWorldSettingsTabs") or nil end
        local function grp(i) local b = bar() local g = b and try(function() return b.Groups end) return g and try(function() return g[i] end) or nil end
        local function drawn(g) local vis = g and try(function() return g:GetVisibility() end) return vis ~= nil and vis ~= 1 and vis ~= 2 end
        local function shownList()
            local out = {}
            for i = 1, 4 do if drawn(grp(i)) then out[#out + 1] = W.tabs[i] end end
            return table.concat(out, ",")
        end
        local function widgetOf(id)
            local el = mod("common").els[id]
            return el and el.ref and try(function() return core().deref(el.ref) end) or nil
        end
        local function parentIs(w, p) return w ~= nil and p ~= nil and try(function() return w:GetParent():GetAddress() == p:GetAddress() end) == true end
        local function firstLabel(w)
            local queue, head = { w }, 1
            while queue[head] and head <= 24 do
                local c = queue[head]
                head = head + 1
                if try(function() return c:GetClass():GetFName():ToString() end) == "TextBlock" then return c end
                local okC, n = pcall(function() return c:GetChildrenCount() end)
                for i = 0, (okC and n or 0) - 1 do
                    local okW, ch = pcall(function() return c:GetChildAt(i) end)
                    if okW and ch then queue[#queue + 1] = ch end
                end
            end
            return nil
        end
        local function labelText(i)
            local b = bar()
            local t = b and try(function() return b.Tabs[i] end)
            local l = t and firstLabel(t)
            return l and try(function() return l:GetText():ToString() end) or nil
        end
        -- how the game's tab i draws now: per state the brush's draw type, tint and image, and the label's colour
        local function tabLook(i)
            local function col(c) return c and string.format("%.2f,%.2f,%.2f,%.2f", c.R or 0, c.G or 0, c.B or 0, c.A or 0) or "?" end
            local b = bar()
            local t = b and try(function() return b.Tabs[i] end)
            local l = t and firstLabel(t)
            local st = t and try(function() return t.WidgetStyle end)
            local parts = {}
            for _, state in ipairs({ "Normal", "Hovered", "Pressed" }) do
                local br = st and try(function() return st[state] end)
                local res = br and try(function() return br.ResourceObject end)
                parts[#parts + 1] = string.format("%s draw %s tint %s image %s", state, tostring(br and try(function() return br.DrawAs end)),
                    col(br and try(function() return br.TintColor.SpecifiedColor end)), v(res) and fname(res) or "none")
            end
            parts[#parts + 1] = "label " .. col(l and try(function() return l.ColorAndOpacity.SpecifiedColor end))
            return table.concat(parts, " | ")
        end
        local function tabClick(i)
            return function() local b = bar() return b and try(function() return b.Tabs[i] end) or nil end
        end
        local function keyPress(k, label)
            step("wt: key " .. label, function() return X.request("key " .. k), 20, "key " .. label end)
            step("wt: key settle " .. label, function() return msAfter(0.8), 3 end)
        end
        local function confirmOpen() local r = mod("common").windows["#reset"] return r ~= nil and r.open == true end
        -- story 15: the left edge of labels, read from Slate's geometry (screen pixels; units = pixels / the viewport scale)
        local function absRect(w)
            local cdo = StaticFindObject("/Game/Mods/" .. CORE .. "/ModActor.Default__ModActor_C")
            if not (cdo and v(w)) then return nil end
            local ok, r = pcall(function()
                local a, b = cdo[CORE .. "_AbsTopLeft"](cdo, w), cdo[CORE .. "_AbsBottomRight"](cdo, w)
                return { l = a.X, t = a.Y, r = b.X, b = b.Y }
            end)
            return ok and r or nil
        end
        local function vscale()
            local ok, sc = pcall(function() return StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary"):GetViewportScale(H.screen()) end)
            return ok and tonumber(sc) and tonumber(sc) > 0 and tonumber(sc) or 1
        end
        -- story 47: how the game's tab i draws now, read for the flat Nucleus look: per state the draw type, tint and whether an image
        -- is still on it, the label's colour and the marker's colour, bottom alignment and height. Returns a table.
        local function tabFace(i)
            local b = bar()
            local t = b and try(function() return b.Tabs[i] end)
            local l = t and firstLabel(t)
            local st = t and try(function() return t.WidgetStyle end)
            local out = { states = {} }
            for _, state in ipairs({ "Normal", "Hovered", "Pressed" }) do
                local br = st and try(function() return st[state] end)
                local res = br and try(function() return br.ResourceObject end)
                local c = br and try(function() return br.TintColor.SpecifiedColor end)
                out.states[state] = { draw = br and tonumber(try(function() return br.DrawAs end)), image = v(res) and fname(res) or nil,
                    a = c and tonumber(c.A), r = c and tonumber(c.R), g = c and tonumber(c.G), b = c and tonumber(c.B) }
            end
            local bg = t and try(function() return t.BackgroundColor end)
            out.bg = bg and { r = tonumber(try(function() return bg.R end)), g = tonumber(try(function() return bg.G end)),
                b = tonumber(try(function() return bg.B end)), a = tonumber(try(function() return bg.A end)) } or nil
            out.hov = t ~= nil and try(function() return t:IsHovered() end) == true
            out.foc = t ~= nil and try(function() return t:HasKeyboardFocus() end) == true
            out.prs = t ~= nil and try(function() return t:IsPressed() end) == true
            local lc = l and try(function() return l.ColorAndOpacity.SpecifiedColor end)
            out.label = lc and { r = lc.R, g = lc.G, b = lc.B } or nil
            local m = b and try(function() return b.Markers[i] end)
            if v(m) then
                local mc = try(function() return m.ColorAndOpacity end)
                out.marker = { r = mc and mc.R, g = mc and mc.G, b = mc and mc.B, va = tonumber(try(function() return m.Slot.VerticalAlignment end)),
                    vis = tonumber(try(function() return m:GetVisibility() end)) }
                local rc = absRect(m)
                out.marker.h = rc and (rc.b - rc.t) / vscale() or nil -- the drawn height in units
            end
            return out
        end
        -- release 15 polish story 9: the changed marker's dot on tab i (NNTabDot_<id>): its colour, whether it is alive and the rects of the dot and the label
        local TABID = { "expedition", "crew", "enemies", "supplies" }
        local function tabDot(i)
            local b = bar()
            local t = b and try(function() return b.Tabs[i] end)
            local l = t and firstLabel(t)
            local ov = l
            for _ = 1, 6 do
                ov = ov and try(function() return ov:GetParent() end)
                if not ov or try(function() return ov:GetClass():GetFName():ToString() end) == "Overlay" then break end
            end
            local d, names = nil, {}
            local n = ov and try(function() return ov:GetChildrenCount() end) or 0
            for k = 0, n - 1 do
                local ch = try(function() return ov:GetChildAt(k) end)
                local nm = fname(ch)
                names[#names + 1] = nm
                if nm:find("^NNTabDot_") then d = ch end
            end
            if not v(d) then return nil, table.concat(names, ",") end
            local c = try(function() return d.Brush.TintColor.SpecifiedColor end)
            return { alive = true, r = c and tonumber(c.R), g = c and tonumber(c.G), b = c and tonumber(c.B), rect = absRect(d), label = l and absRect(l) }
        end
        local function gameRowsByName()
            local C = mod("common")
            local out = {}
            for _, r in ipairs(C.lookRows(C.lookOf(HOST))) do out[r.row] = r end
            return out
        end
        -- story 53: the first game row of a given kind (picker or check box) in a tab group, read through the group's children:
        -- the row widget and its host-table record; nil when the tab holds none
        local function rowKind(i, wantBox)
            local g, rows = grp(i), gameRowsByName()
            local okN, n = pcall(function() return g:GetChildrenCount() end)
            for k = 0, (okN and n or 0) - 1 do
                local okC, c = pcall(function() return g:GetChildAt(k) end)
                local r = okC and c and rows[fname(c)]
                if r and r.control and (tostring(r.control):find("^CheckBox") ~= nil) == wantBox then return c, r end
            end
            return nil
        end
        -- game update V8.3.3 story 68 (CWAUDIT): how the preset picker's value is drawn on the tab shown: its font size, its
        -- ScaleBox's StretchDirection, and the value's laid-out and desired height (the audit's scale factor is their ratio)
        local function pickerValue(label)
            local look = mod("common").lookOf(HOST)
            local pk = look and look.picker or {}
            for i = 1, 4 do
                if drawn(grp(i)) then
                    local row, r = rowKind(i, false)
                    local ctl = row and findIn(row, r.control)
                    local tree = ctl and try(function() return ctl.WidgetTree end)
                    local root = tree and prop(tree, "RootWidget")
                    local tb = root and pk.value and findIn(root, pk.value)
                    local sb = root and pk.scale and findIn(root, pk.scale)
                    if tb then
                        local box = absRect(tb)
                        local ds = try(function() return tb:GetDesiredSize() end)
                        local dy = ds and tonumber(ds.Y)
                        local hgt = box and (box.b - box.t) / vscale()
                        print(string.format("WTPICKER %s tab %s %s: font %s stretch %s laid-out height %s desired height %s factor %s", label, W.tabs[i], tostring(r.control),
                            tostring(try(function() return tb.Font.Size end)), tostring(sb and try(function() return sb.StretchDirection end)),
                            hgt and string.format("%.1f", hgt) or "?", dy and string.format("%.1f", dy) or "?", (hgt and dy and dy > 0) and string.format("%.2f", hgt / dy) or "?"))
                        return
                    end
                end
            end
            print("WTPICKER " .. label .. ": no picker value found on the tab shown")
        end
        -- the screen's own preset picker (MultipleSelectBox_11, always shown above the tabs; the one CWAUDIT faulted): the same reads
        local function presetValue(label)
            local look = mod("common").lookOf(HOST)
            local pk = look and look.picker or {}
            local s = H.screen()
            local root = s and rootOf(s)
            local ctl = root and findIn(root, "MultipleSelectBox_11")
            local tree = ctl and try(function() return ctl.WidgetTree end)
            local proot = tree and prop(tree, "RootWidget")
            local tb = proot and findIn(proot, pk.value or "TextBlock_55")
            local sb = proot and findIn(proot, pk.scale or "ScaleBox_0")
            if not tb then print("WTPRESET " .. label .. ": no preset picker value found") return end
            local box = absRect(tb)
            local ds = try(function() return tb:GetDesiredSize() end)
            local dy = ds and tonumber(ds.Y)
            local hgt = box and (box.b - box.t) / vscale()
            local c = try(function() local q = tb.ColorAndOpacity.SpecifiedColor return string.format("%.3f,%.3f,%.3f,%.3f", q.R, q.G, q.B, q.A) end)
            print(string.format("WTPRESET %s: font %s color %s stretch %s laid-out height %s desired height %s", label,
                tostring(try(function() return tb.Font.Size end)), tostring(c), tostring(sb and try(function() return sb.StretchDirection end)),
                hgt and string.format("%.1f", hgt) or "?", dy and string.format("%.1f", dy) or "?"))
        end
        local function tabWith(wantBox)
            for i = 1, 4 do if rowKind(i, wantBox) then return i end end
            return nil
        end
        local function focusOn(w) return w ~= nil and try(function() w:SetKeyboardFocus() return true end) == true end
        local function near(a, b) return a ~= nil and b ~= nil and math.abs(a - b) < 0.02 end
        local DIR = debug.getinfo(1, "S").source:sub(2):match("^(.*)[\\/]")
        -- release 15 polish story 18: what tab i may draw now under the Nucleus look. Every state is a plain white Box (no image),
        -- and the button's BackgroundColor is the plate: the hover (pressed) colour when the pointer is on the tab or it is
        -- unshown and focused, else clear. shown: the shown tab's index. Returns the faults ("" when it draws right).
        local function plateFault(f, i, shown)
            local tt = mod("theme").themes["polar-night"].gameScreen.tab
            local due = f.hov or (f.foc and i ~= shown)
            local want = due and (f.prs and tt.pressed or tt.hover) or nil
            local out = {}
            for _, state in ipairs({ "Normal", "Hovered", "Pressed" }) do
                local s = f.states[state]
                if not (s and s.draw == 1 and s.image == nil) then
                    out[#out + 1] = string.format("%s draw %s image %s", state, tostring(s and s.draw), tostring(s and s.image))
                end
            end
            local bg = f.bg
            if not bg then
                out[#out + 1] = "background unreadable"
            elseif want then
                if not (near(bg.r, want.r) and near(bg.g, want.g) and near(bg.b, want.b) and near(bg.a, want.a)) then
                    out[#out + 1] = string.format("background %.2f,%.2f,%.2f,%.2f want the %s plate", bg.r, bg.g, bg.b, bg.a, f.prs and "pressed" or "hover")
                end
            elseif not near(bg.a, 0) then
                out[#out + 1] = string.format("background alpha %.2f want 0", bg.a or -1)
            end
            return table.concat(out, ", ")
        end
        local function shownIndex() for i = 1, 4 do if drawn(grp(i)) then return i end end return nil end
        -- the focus look's reads off the widgets: the arrow button's background, the row's strip colour
        local function arrowBg(tabI)
            local row, r = rowKind(tabI, false)
            local ctl = row and findIn(row, r.control)
            local tree = ctl and try(function() return ctl.WidgetTree end) -- the picker is a user widget: its arrows are in its own tree
            local root = tree and prop(tree, "RootWidget")
            local b = root and findIn(root, "Button_60")
            return b, b and try(function() return b.BackgroundColor end)
        end
        local function stripOf(tabI)
            local row, r = rowKind(tabI, true)
            local st = row and findIn(row, r.strip)
            return st and try(function() return st.ColorAndOpacity end), row, r
        end
        -- tab i's game labels: { name, left (pixels), check, pad (Slot.Padding.Left) }; drawnOnly: only rows with a box on screen
        local function tabLabels(i, drawnOnly)
            local g, rows, out = grp(i), gameRowsByName(), {}
            local okN, n = pcall(function() return g:GetChildrenCount() end)
            for k = 0, (okN and n or 0) - 1 do
                local okC, c = pcall(function() return g:GetChildAt(k) end)
                local r = okC and c and rows[fname(c)]
                local l = r and findIn(c, r.label)
                if l then
                    local rect = absRect(l)
                    if not drawnOnly or (rect and rect.r > rect.l) then
                        out[#out + 1] = { name = r.label, left = rect and rect.l or nil, check = tostring(r.control):find("^CheckBox") ~= nil,
                            pad = try(function() return tonumber(l.Slot.Padding.Left) end) }
                    end
                end
            end
            return out
        end
        local function allPads()
            local out = {}
            for i = 1, 4 do for _, l in ipairs(tabLabels(i, false)) do out[l.name] = { tab = i, pad = l.pad } end end
            return out
        end
        local function markerColumn()
            local C = mod("common")
            return try(function() return tonumber(C.TH.themes[C.themeNameOfHost(HOST)].marker.column) end) or 16
        end
        local function markerLabel(id) -- a game-style marker row's label TextBlock
            local w = widgetOf(id)
            local parts = w and try(function() return mod("text")._likeParts(w) end)
            return parts and parts.label or nil
        end
        local function scrollBody(toEnd) -- Enemies' rows lie below the fold at 720p: scroll them into view (a widget never painted has no box)
            local r = H.screen() and rootOf(H.screen())
            local sb = r and findIn(r, "ScrollBox_54")
            if sb then try(function() if toEnd then sb:ScrollToEnd() else sb:ScrollToStart() end end) end
        end
        -- the pads read now against the ones read while padded: tabs in `back` are the marker column lower, the others equal
        local function padDiffs(padded, now, col, back)
            local bad, n = {}, 0
            for name, p in pairs(padded or {}) do
                n = n + 1
                local want = p.pad
                if want and back[p.tab] then want = want - col end
                local same = now[name] and ((want == nil and now[name].pad == nil) or (want ~= nil and now[name].pad ~= nil and math.abs(now[name].pad - want) < 0.01))
                if not same then
                    bad[#bad + 1] = string.format("%s tab %d was %s now %s want %s", name, p.tab, tostring(p.pad), tostring(now[name] and now[name].pad), tostring(want))
                end
            end
            return n, bad
        end

        -- design language ticket 46: the game's check boxes of the four tabs ({ name, w, tab }), and their nine state brushes
        local CHECK_STATES = { "UncheckedImage", "UncheckedHoveredImage", "UncheckedPressedImage", "CheckedImage", "CheckedHoveredImage",
            "CheckedPressedImage", "UndeterminedImage", "UndeterminedHoveredImage", "UndeterminedPressedImage" }
        local function checkBoxes()
            local rows, out = gameRowsByName(), {}
            for i = 1, 4 do
                local g = grp(i)
                local okN, n = pcall(function() return g:GetChildrenCount() end)
                for k = 0, (okN and n or 0) - 1 do
                    local c = try(function() return g:GetChildAt(k) end)
                    local r = c and rows[fname(c)]
                    if r and r.control and tostring(r.control):find("^CheckBox") then
                        local w = findIn(c, r.control)
                        if w then out[#out + 1] = { name = r.control, w = w, tab = i } end
                    end
                end
            end
            return out
        end
        local function brushOf(box, state)
            local br = try(function() return box.WidgetStyle[state] end)
            local res = br and try(function() return br.ResourceObject end)
            local c = br and try(function() return br.TintColor.SpecifiedColor end)
            return { image = v(res) and fname(res) or "none", draw = br and tonumber(try(function() return br.DrawAs end)),
                r = c and tonumber(c.R), g = c and tonumber(c.G), b = c and tonumber(c.B), a = c and tonumber(c.A),
                w = br and tonumber(try(function() return br.ImageSize.X end)), h = br and tonumber(try(function() return br.ImageSize.Y end)) }
        end
        local function brushText(b)
            return string.format("%s draw %s tint %s,%s,%s,%s size %sx%s", b.image, tostring(b.draw), tostring(b.r), tostring(b.g), tostring(b.b), tostring(b.a), tostring(b.w), tostring(b.h))
        end
        local function archetypeOf(name)
            local o = StaticFindObject(mod("common").CREATESERVER_CLASS .. ":WidgetTree." .. name)
            return v(o) and o or nil
        end
        -- every box in core's flat icons and tints, each brush at its archetype's size
        local function checkFlat(label)
            local col = mod("theme").themes["polar-night"].color
            local list, bad, ticked = checkBoxes(), {}, 0
            for _, b in ipairs(list) do
                local arch = archetypeOf(b.name)
                if try(function() return b.w:IsChecked() end) == true then ticked = ticked + 1 end
                for _, state in ipairs(CHECK_STATES) do
                    local on = state:find("^Checked") ~= nil
                    local want = (on or state:find("Hovered") or state:find("Pressed")) and col.accent or col["control-frame"]
                    local s = brushOf(b.w, state)
                    local a = arch and brushOf(arch, state)
                    if not (s.image == (on and "T_CheckboxOn" or "T_CheckboxOff") and near(s.r, want.r) and near(s.g, want.g) and near(s.b, want.b) and near(s.a, want.a)
                        and a and near(s.w, a.w) and near(s.h, a.h)) then
                        if #bad < 6 then bad[#bad + 1] = b.name .. " " .. state .. ": " .. brushText(s) end
                    end
                end
            end
            check(#list > 0 and ticked > 0 and #bad == 0, "WTCHECK %s: %d game check boxes (%d ticked) drawn with core's icons and tints at the game's size%s",
                label, #list, ticked, #bad > 0 and (": " .. table.concat(bad, "; ")) or "")
        end
        local function checkStock(label)
            local list, bad = checkBoxes(), {}
            for _, b in ipairs(list) do
                local arch = archetypeOf(b.name)
                for _, state in ipairs(CHECK_STATES) do
                    local s = brushText(brushOf(b.w, state))
                    local a = arch and brushText(brushOf(arch, state))
                    if s ~= a and #bad < 6 then bad[#bad + 1] = b.name .. " " .. state .. ": " .. s .. " want " .. tostring(a) end
                end
            end
            if list[1] then print("WTCHECKBRUSH " .. label .. " " .. list[1].name .. " CheckedImage: " .. brushText(brushOf(list[1].w, "CheckedImage"))) end
            check(#list > 0 and #bad == 0, "WTCHECKSTOCK %s: %d game check boxes have their archetype's brushes%s", label, #list, #bad > 0 and (": " .. table.concat(bad, "; ")) or "")
        end
        -- the first ticked box of the tab shown, or nil
        local function tickedShown()
            for _, b in ipairs(checkBoxes()) do
                if drawn(grp(b.tab)) and try(function() return b.w:IsChecked() end) == true then return b end
            end
            return nil
        end

        step("wt: setup", function()
            local U = core().ui
            W.h = U.game.worldTabs.create{ id = "wtb", theme = "polar-night",
                onSelect = function(id, how) W.ev[#W.ev + 1] = id .. ":" .. how say("WTSELECT %s %s", id, how) end,
                onReset = function(_, id) W.resets[#W.resets + 1] = id say("WTONRESET %s", id) end }
            for _, id in ipairs(W.tabs) do
                W.els[id] = U.text.create{ id = "wt-t-" .. id, text = "WT " .. id:upper(), place = { host = HOST, container = VB, at = "end", tab = id } }
            end
            W.none = U.text.create{ id = "wt-t-none", text = "WT NONE", place = { host = HOST, container = VB, at = "end" } }
            W.row = U.row.create{ id = "wt-r", marker = true, onReset = function(_, how) W.rowResets = W.rowResets + 1 say("WTROWRESET %s", tostring(how)) end,
                place = { host = HOST, container = VB, at = "end", tab = "crew" } }
            U.text.create{ id = "wt-r-t", text = "WT MARKED ROW", place = { row = W.row, fill = 1 } }
            -- story 15: game-style marker rows (like Custom Game Settings' knob rows: like = "Overlay_28", labelAlign left, marker) on
            -- Expedition, Crew and Enemies (the dot stays off); their labels are what the game's labels must line up with
            local function likeRow(id, tab)
                return U.row.create{ id = id, like = "Overlay_28", label = "WT EDGE ROW", labelAlign = "left", marker = true,
                    place = { host = HOST, container = VB, at = "end", tab = tab } }
            end
            W.rowE, W.rowC, W.rowN = likeRow("wt-re", "expedition"), likeRow("wt-rc", "crew"), likeRow("wt-rn", "enemies")
            W.markers = { expedition = "wt-re", crew = "wt-rc", enemies = "wt-rn" }
            U.game.worldTabs.setBadge(W.h, "enemies", "3")
            check(W.h ~= nil and U.game.worldTabs.selected(W.h) == "expedition", "WTSETUP a bar with four placed texts, a marker row and a badge before the screen opens")
        end)
        H.openOnce("wt", H.n)
        H.clickOn("wt CONFIGURE", function() return prop(H.screen(), "Button_216") end)
        -- story 40 (F27-2): selects asked while the bar is being opened and built: the guard skips the game's Select() until the bar's
        -- groups and tabs are alive, so nothing is called on a null element (the V8.3.3 crash) and the game stays on its first tab
        for n = 1, 3 do
            step("wt: select while opening " .. n, function()
                local ok, err = pcall(core().ui.game.worldTabs.select, W.h, "expedition")
                local st = core().ui.game.worldTabs.stats()
                check(ok, "WTGUARD select(expedition) during the open #%d raised nothing (skips so far %s)%s", n, tostring(st.skips), ok and "" or (": " .. tostring(err)))
                return msAfter(0.05), 1
            end)
        end
        step("wt: configure settle", function() return msAfter(2.0), 6 end)
        step("wt: placed", function()
            W.look = { ["polar-night"] = {} }
            for i = 2, 4 do W.look["polar-night"][i] = tabLook(i) print(string.format("WTLOOK polar-night tab %d: %s", i, W.look["polar-night"][i])) end
            -- story 47: every tab flat in the Nucleus tab look: no worn image on a drawn brush, no white (a drawn brush is a Box with
            -- no image and the theme's tint), the labels in the tab role's inks, the shown tab's marker the accent underline
            local tt = mod("theme").themes["polar-night"].gameScreen.tab
            local flat = {}
            for i = 1, 4 do
                local f = tabFace(i)
                local n, h, p = f.states.Normal, f.states.Hovered, f.states.Pressed
                local fault = plateFault(f, i, 1)
                if fault ~= "" then flat[#flat + 1] = "tab " .. i .. " " .. fault end
                for _, st in ipairs({ { "Normal", n }, { "Hovered", h }, { "Pressed", p } }) do
                    local s2 = st[2]
                    if not (near(s2.r, 1) and near(s2.g, 1) and near(s2.b, 1) and near(s2.a, 1)) then
                        flat[#flat + 1] = string.format("tab %d %s tint %s,%s,%s,%s", i, st[1], tostring(s2.r), tostring(s2.g), tostring(s2.b), tostring(s2.a))
                    end
                end
                local want = (i == 1) and tt.selected or tt.idle -- Expedition is the first tab and shown
                if not (f.label and near(f.label.r, want.r) and near(f.label.g, want.g) and near(f.label.b, want.b)) then
                    flat[#flat + 1] = string.format("tab %d label %s", i, f.label and string.format("%.2f,%.2f,%.2f", f.label.r, f.label.g, f.label.b) or "none")
                end
                if i == 1 then
                    local m = f.marker
                    if not (m and near(m.r, tt.underline.r) and near(m.g, tt.underline.g) and near(m.b, tt.underline.b) and m.va == 3 and m.h and math.abs(m.h - tt.underlineH) < 0.6) then
                        flat[#flat + 1] = "tab 1 marker " .. (m and string.format("%.2f,%.2f,%.2f align %s h %s", m.r, m.g, m.b, tostring(m.va), tostring(m.h)) or "none")
                    end
                end
                print(string.format("WTFLAT polar-night tab %d: N %s H %s,%s P %s bg a %s hov %s focus %s label %s", i, tostring(n.draw), tostring(h.draw), tostring(h.image), tostring(p.draw),
                    tostring(f.bg and f.bg.a), tostring(f.hov), tostring(f.foc), f.label and string.format("%.2f", f.label.r) or "?"))
            end
            check(#flat == 0, "WTTABFLAT the four tabs draw flat in the Nucleus tab look (plain white Box brushes, the plate in BackgroundColor only when due, tab-role inks, the shown tab's accent underline)%s", #flat > 0 and (": " .. table.concat(flat, "; ")) or "")
            pickerValue("polar-night")
            presetValue("polar-night")
            local bad = {}
            if not bar() then bad[#bad + 1] = "no bar" end
            for i, id in ipairs(W.tabs) do
                if not parentIs(widgetOf("wt-t-" .. id), grp(i)) then bad[#bad + 1] = id .. " not in group " .. i end
            end
            if not parentIs(widgetOf("wt-r"), grp(2)) then bad[#bad + 1] = "the marker row not in Crew's group" end
            if not parentIs(widgetOf("wt-re"), grp(1)) then bad[#bad + 1] = "the marker row not in Expedition's group" end
            if not parentIs(widgetOf("wt-rn"), grp(3)) then bad[#bad + 1] = "the marker row not in Enemies' group" end
            local nb = H.screen() and findIn(rootOf(H.screen()), VB)
            if not parentIs(widgetOf("wt-t-none"), nb) then bad[#bad + 1] = "the text with no tab is not a child of " .. VB end
            check(#bad == 0 and shownList() == "expedition", "WTPLACED each text in its own group box, the one with no tab in %s, only Expedition drawn (%s)%s", VB, shownList(),
                #bad > 0 and (": " .. table.concat(bad, "; ")) or "")
        end)
        step("wt: selected at open", function()
            check(core().ui.game.worldTabs.selected(W.h) == "expedition" and #W.ev == 0, "WTOPEN selected is expedition and no onSelect ran for the open (%d)", #W.ev)
        end)
        for _, k in ipairs({ 2, 3, 4, 1 }) do
            local id = W.tabs[k]
            step("wt: click " .. id .. " before", function() W.n0 = #W.ev end)
            H.clickOn("wt tab " .. id, tabClick(k))
            step("wt: click " .. id .. " settle", function() return msAfter(0.8), 3 end)
            step("wt: click " .. id .. " check", function()
                local n = #W.ev - W.n0
                check(shownList() == id and core().ui.game.worldTabs.selected(W.h) == id and n == 1 and W.ev[#W.ev] == id .. ":click",
                    "WTCLICK %s: shown %s, selected %s, %d onSelect (%s)", id, shownList(), tostring(core().ui.game.worldTabs.selected(W.h)), n, tostring(W.ev[#W.ev]))
            end)
            -- story 15: this tab's labels share one left edge (a settle after the tab's rows show)
            step("wt: edge " .. id .. " settle", function() if k == 3 then scrollBody(true) end return msAfter(0.8), 3 end)
            step("wt: edge " .. id, function()
                local sc = vscale()
                local tol = mod("debug").AUDIT_TOL
                local labels = tabLabels(k, true)
                local mk = W.markers[id] and markerLabel(W.markers[id])
                local mkRect = mk and absRect(mk)
                local first, checks, bad = {}, {}, {}
                for _, l in ipairs(labels) do
                    if l.left then
                        print(string.format("WTEDGEROW %s %s left %.1f px pad %s%s", id, l.name, l.left, tostring(l.pad), l.check and " (check box row)" or ""))
                        table.insert(l.check and checks or first, l)
                    end
                end
                if mkRect then print(string.format("WTEDGEROW %s marker label left %.1f px (scale %.3f)", id, mkRect.l, sc)) end
                if W.markers[id] and not mkRect then bad[#bad + 1] = "the marker row's label has no geometry" end
                if mkRect then
                    for _, l in ipairs(first) do
                        if math.abs(l.left - mkRect.l) / sc > tol then bad[#bad + 1] = string.format("%s %.1f vs the marker label %.1f: %.1f units apart", l.name, l.left, mkRect.l, math.abs(l.left - mkRect.l) / sc) end
                    end
                end
                for _, l in ipairs(checks) do
                    if math.abs(l.left - checks[1].left) / sc > tol then bad[#bad + 1] = string.format("check row %s %.1f vs %s %.1f", l.name, l.left, checks[1].name, checks[1].left) end
                end
                local okA, res = pcall(core().ui.debug.audit, { host = HOST, label = "wt-edge-" .. id })
                if not okA then bad[#bad + 1] = "audit raised: " .. tostring(res):match("^[^\n]*") end
                local r11 = 0
                for _, f in ipairs(okA and res and res.faults or {}) do if f.rule == "R11" then r11 = r11 + 1 print("WTEDGEFAULT " .. id .. " " .. tostring(f.detail)) end end
                if W.markers[id] and id ~= "crew" and not (okA and res and (res.edgeLabels or 0) > 0) then bad[#bad + 1] = "the audit tagged no row label for R11" end
                check(#bad == 0 and r11 == 0 and #labels > 0, "WTEDGE %s: %d game labels (%d start with their label, %d with a check box) and the marker label share the edge within %g units, %d R11 fault(s)%s",
                    id, #labels, #first, #checks, tol, r11, #bad > 0 and (": " .. table.concat(bad, "; ")) or "")
            end)
            -- story 47: this tab shown: its label the selected ink, its marker the accent underline, the others' labels idle
            step("wt: tab look " .. id, function()
                local tt = mod("theme").themes["polar-night"].gameScreen.tab
                local bad = {}
                for i = 1, 4 do
                    local f = tabFace(i)
                    local want = (i == k) and tt.selected or tt.idle
                    if not (f.label and near(f.label.r, want.r) and near(f.label.g, want.g) and near(f.label.b, want.b)) then bad[#bad + 1] = "tab " .. i .. " label " .. (f.label and string.format("%.2f", f.label.r) or "none") end
                end
                local m = tabFace(k).marker
                if not (m and near(m.r, tt.underline.r) and near(m.g, tt.underline.g) and near(m.b, tt.underline.b) and m.va == 3 and m.h and math.abs(m.h - tt.underlineH) < 0.6) then
                    bad[#bad + 1] = "marker " .. (m and string.format("%.2f,%.2f,%.2f va %s h %s", m.r, m.g, m.b, tostring(m.va), tostring(m.h)) or "none")
                end
                check(#bad == 0, "WTTABSEL %s shown: its label is the selected ink, the others idle, its marker the accent underline%s", id, #bad > 0 and (": " .. table.concat(bad, "; ")) or "")
            end)
            H.shot("wt-tab" .. (k - 1))
            if k == 3 then step("wt: edge enemies scroll back", function() scrollBody(false) return msAfter(0.5), 2 end) end
        end
        -- badge: on the game's own label
        step("wt: badge", function()
            W.withBadge = labelText(3)
            core().ui.game.worldTabs.setBadge(W.h, "enemies", nil)
            return msAfter(0.5), 3
        end)
        step("wt: badge check", function()
            local plain = labelText(3)
            check(plain ~= nil and plain ~= "" and W.withBadge == plain .. " 3", "WTBADGE Enemies' label '%s' with the badge, '%s' after setBadge(nil)", tostring(W.withBadge), tostring(plain))
            W.crewLabel = labelText(2)
            core().ui.game.worldTabs.setBadge(W.h, "crew", "7")
            return msAfter(0.4), 3
        end)
        -- reset: one custom value on Crew
        step("wt: reset setup", function()
            core().ui.row.setMarker(W.row, true)
            return msAfter(0.5), 3
        end)
        H.clickOn("wt tab crew again", tabClick(2))
        step("wt: reset ask", function()
            W.asked = core().ui.game.worldTabs.askReset(W.h)
            return msAfter(1.5), 5
        end)
        step("wt: reset confirm", function()
            local els = mod("common").els
            local body = els["#reset:body"] and els["#reset:body"].text
            local rec = mod("common").windows["#reset"]
            check(W.asked == true and confirmOpen() and rec and rec.over == HOST and body and body:upper() == "1 CUSTOM VALUE IN THIS TAB GOES BACK TO DEFAULT.",
                "WTRESET askReset opened core's confirm over the screen for Crew: '%s'", tostring(body))
        end)
        H.shot("wt-confirm")
        keyPress("ESCAPE", "escape the confirm")
        step("wt: reset cancelled", function()
            check(not confirmOpen() and #W.resets == 0, "WTCANCEL Escape closed the confirm, no onReset (%d)", #W.resets)
            W.asked2 = core().ui.game.worldTabs.askReset(W.h)
            return msAfter(1.5), 5
        end)
        step("wt: reset confirm 2", function()
            check(W.asked2 == true and confirmOpen(), "WTRESET2 the confirm again")
        end)
        H.clickOn("wt RESET TAB", function()
            local el = mod("common").els["#reset:ok"]
            return el and el.ref and try(function() return core().deref(el.ref) end) or nil
        end)
        step("wt: reset done", function()
            check(not confirmOpen() and #W.resets == 1 and W.resets[1] == "crew", "WTRESETRUN RESET TAB ran onReset(h, 'crew') once (%s)", table.concat(W.resets, ","))
            core().ui.row.setMarker(W.row, false)
            return msAfter(0.5), 3
        end)
        H.clickOn("wt tab enemies", tabClick(3))
        step("wt: reset none", function()
            check(core().ui.game.worldTabs.askReset(W.h) == false, "WTRESET0 Enemies holds no custom value: askReset is false")
            return msAfter(0.8), 3
        end)
        -- keys: the native preprocessor counts real E and Q presses
        keyPress("E", "E")
        step("wt: keys E", function()
            local st = mod("tabs").stats()
            check(shownList() == "supplies" and core().ui.game.worldTabs.selected(W.h) == "supplies" and W.ev[#W.ev] == "supplies:keys",
                "WTKEYS E on Enemies: shown %s, selected %s, last onSelect %s (armed %s, game keys %d, dropped because %s)", shownList(),
                tostring(core().ui.game.worldTabs.selected(W.h)), tostring(W.ev[#W.ev]), tostring(st.gameArmed), st.gameKeys, tostring(st.gameDropWhy))
        end)
        keyPress("E", "E again")
        step("wt: keys wrap", function()
            check(shownList() == "expedition" and W.ev[#W.ev] == "expedition:keys", "WTKEYSWRAP E on Supplies wraps to Expedition (shown %s, last %s)", shownList(), tostring(W.ev[#W.ev]))
        end)
        keyPress("Q", "Q")
        step("wt: keys Q", function()
            check(shownList() == "supplies" and W.ev[#W.ev] == "supplies:keys", "WTKEYSQ Q on Expedition wraps to Supplies (shown %s, last %s)", shownList(), tostring(W.ev[#W.ev]))
        end)
        -- the theme: Auto, the bar's owner names polar-night: Create World in the Nucleus look, no core tab widget drawn
        step("wt: theme", function()
            local r = rootOf(H.screen())
            local bg, title = r and findIn(r, "Image_264"), r and findIn(r, "TextBlock_8")
            local res = bg and try(function() return bg.Brush.ResourceObject end)
            local face = title and try(function() return title.Font.FontObject:GetFName():ToString() end)
            local coreTabs = 0
            for _, w in ipairs(FindAllOf("WBP_" .. CORE .. "Tab_C") or {}) do if v(w) and try(function() return w:IsInViewport() end) ~= false then coreTabs = coreTabs + 1 end end
            check(bg ~= nil and not (res and try(function() return res:IsValid() end)) and face == "AlumniSans-SemiBold_Font" and coreTabs == 0,
                "WTTHEME Theme setting on Auto, the bar's owner polar-night: Create World restyled (panel %s, Difficulty's title %s), %d core tab widget(s) on the screen",
                (res and try(function() return res:IsValid() end)) and "worn" or "flat", tostring(face), coreTabs)
        end)
        H.shot("wt-polar-night")
        step("wt: check boxes", function() checkFlat("polar-night") end)
        step("wt: check box hover", function()
            local b = tickedShown()
            local r = b and absRect(b.w)
            if not r then check(false, "WTCHECKHOVER no ticked check box on the tab shown") return nil end
            W.tick = b.name
            return X.request(string.format("move %d %d", math.floor((r.l + r.r) / 2), math.floor((r.t + r.b) / 2))), 30, "hover the ticked box"
        end)
        step("wt: check box hover settle", function() return msAfter(0.6), 3 end)
        step("wt: check box hover check", function()
            local b = tickedShown()
            check(b ~= nil and try(function() return b.w:IsHovered() end) == true, "WTCHECKHOVER the ticked box %s is hovered", tostring(W.tick))
        end)
        H.shot("wt-check-hover")
        step("wt: check box focus", function()
            local b = tickedShown()
            W.focusAsked = b and focusOn(b.w)
            return X.request("move 4 4"), 40, "move away"
        end)
        step("wt: check box focus settle", function() return msAfter(0.8), 3 end)
        step("wt: check box focus check", function()
            local b = tickedShown()
            check(b ~= nil and try(function() return b.w:HasKeyboardFocus() end) == true and try(function() return b.w:IsChecked() end) == true,
                "WTCHECKFOCUS the ticked box %s holds keyboard focus and stays ticked (asked %s)", tostring(W.tick), tostring(W.focusAsked))
        end)
        H.shot("wt-check-focus")
        -- release 15 polish story 9: the changed marker on Crew (the badge '7' is on it too): a dot left of the label in the theme's custom colour
        step("wt: marker on", function()
            core().ui.game.worldTabs.setMarker(W.h, "crew", true)
            return msAfter(0.6), 3
        end)
        step("wt: marker check", function()
            local dot, kids = tabDot(2)
            local c = mod("theme").themes["polar-night"].marker.color
            check(dot ~= nil and dot.alive and near(dot.r, c.r) and near(dot.g, c.g) and near(dot.b, c.b),
                "WTMARKER Crew's dot exists in the custom colour (%s)", dot and string.format("%.2f,%.2f,%.2f", dot.r or -1, dot.g or -1, dot.b or -1) or ("no dot among " .. tostring(kids)))
            local sc = vscale()
            local rc, lb = dot and dot.rect, dot and dot.label
            local size = rc and (rc.b - rc.t) / sc
            check(rc ~= nil and lb ~= nil and rc.r <= lb.l + 1 and size > 6 and size < 10,
                "WTMARKERPOS the 8-unit dot sits left of the label text: dot %s units %s, label %s", rc and string.format("%.0f..%.0f", rc.l, rc.r) or "?", size and string.format("%.1f", size) or "?", lb and string.format("%.0f..%.0f", lb.l, lb.r) or "?")
            check(tabDot(3) == nil, "WTMARKEROTHER Enemies has no dot")
        end)
        H.shot("wt-marker-polar-night")
        -- story 47: one unselected tab hovered (Enemies): its label hot and the Hovered face drawn; shot wt-tabhover-polar-night
        step("wt: tab hover", function()
            local b = bar()
            local t = b and try(function() return b.Tabs[3] end)
            local r = t and absRect(t)
            if not r then say("WTTABHOVER no geometry for tab 3") return nil end
            return X.request(string.format("move %d %d", math.floor((r.l + r.r) / 2), math.floor((r.t + r.b) / 2))), 30, "hover tab 3"
        end)
        step("wt: tab hover settle", function() return msAfter(0.6), 3 end)
        step("wt: tab hover check", function()
            local tt = mod("theme").themes["polar-night"].gameScreen.tab
            local f = tabFace(3)
            check(f.label ~= nil and near(f.label.r, tt.hot.r) and near(f.label.g, tt.hot.g) and near(f.label.b, tt.hot.b),
                "WTTABHOVER the hovered unselected tab's label is the hot ink (%s)", f.label and string.format("%.2f,%.2f,%.2f", f.label.r, f.label.g, f.label.b) or "none")
            local fault = plateFault(f, 3, shownIndex())
            check(f.hov and fault == "", "WTTABPLATE the hovered tab draws the hover plate (hovered %s)%s", tostring(f.hov), fault ~= "" and (": " .. fault) or "")
        end)
        H.shot("wt-tabhover-polar-night")
        step("wt: tab hover away", function() return X.request("move 4 4"), 40, "move away" end)
        -- release 15 polish story 18: the pointer moves in steps across the four tabs while every game tick judges each tab's drawn
        -- plate against the pointer and the focus (WTHOVERMOVE). A fault counts when the same tab is wrong two ticks running:
        -- the sampler may run before the module's frame loop in the tick the pointer arrives.
        local MOVES = 24
        step("wt: hover move start", function()
            W.move = { ticks = 0, hovered = {}, bad = {}, n = 0, was = {} }
            local m = W.move
            local function judge()
                local shown = shownIndex()
                if not shown then return end
                m.ticks = m.ticks + 1
                for i = 1, 4 do
                    local f = tabFace(i)
                    if f.hov then m.hovered[i] = true end
                    local fault = plateFault(f, i, shown)
                    if fault ~= "" and m.was[i] then
                        m.n = m.n + 1
                        if #m.bad < 6 then m.bad[#m.bad + 1] = string.format("tick %d tab %d (hovered %s focus %s): %s", m.ticks, i, tostring(f.hov), tostring(f.foc), fault) end
                    end
                    m.was[i] = fault ~= ""
                end
            end
            m.loop = LoopInGameThreadWithDelay(1, function()
                local ok, err = pcall(judge)
                if not ok and not m.err then m.err = tostring(err) end
            end)
        end)
        for n = 0, MOVES do
            step("wt: hover move " .. n, function()
                local b = bar()
                local r1 = b and absRect(try(function() return b.Tabs[1] end))
                local r4 = b and absRect(try(function() return b.Tabs[4] end))
                if not (r1 and r4) then say("WTHOVERMOVE no tab geometry") return nil end
                local x = r1.l - 10 + (r4.r + 10 - (r1.l - 10)) * n / MOVES
                return X.request(string.format("move %d %d", math.floor(x), math.floor((r1.t + r1.b) / 2))), 30, "hover move " .. n
            end)
        end
        step("wt: hover move check", function()
            local m = W.move
            if m.loop then pcall(CancelDelayedAction, m.loop) m.loop = nil end
            local seen = 0
            for i = 1, 4 do if m.hovered[i] then seen = seen + 1 end end
            check(m.n == 0 and not m.err and m.ticks > MOVES and seen == 4, "WTHOVERMOVE %d pointer moves across the tabs, %d ticks judged, %d of 4 tabs hovered, %d fault(s)%s%s", MOVES + 1,
                m.ticks, seen, m.n, #m.bad > 0 and (": " .. table.concat(m.bad, "; ")) or "", m.err and (" sampler error: " .. m.err) or "")
            local st = core().ui.game.worldTabs.stats()
            say("WTFRAMECOST %s frame-loop ticks, %s ms in them (%.3f ms a tick)", tostring(st.frames), tostring(st.frameMs),
                (tonumber(st.frames) or 0) > 0 and st.frameMs / st.frames or 0)
        end)
        step("wt: hover move away", function() return X.request("move 4 4"), 40, "move away" end)
        -- story 18: the Theme setting on Nightmare with the screen open puts every recorded value back, BackgroundColor included
        step("wt: tab restore nightmare", function()
            W.themeOpen = ModRef:GetSharedVariable(LOW .. ".ui.theme")
            ModRef:SetSharedVariable(LOW .. ".ui.theme", "nightmare")
            return msAfter(2.0), 6
        end)
        step("wt: check box restore", function() checkStock("live nightmare") end)
        H.shot("wt-check-nightmare")
        step("wt: tab restore check", function()
            local bad = {}
            local shown = shownIndex()
            for i = 1, 4 do
                local f = tabFace(i)
                local bg = f.bg
                if not (bg and near(bg.r, 1) and near(bg.g, 1) and near(bg.b, 1) and near(bg.a, 1)) then
                    bad[#bad + 1] = string.format("tab %d background %s", i, bg and string.format("%.2f,%.2f,%.2f,%.2f", bg.r, bg.g, bg.b, bg.a) or "unreadable")
                end
                for _, state in ipairs({ "Normal", "Hovered", "Pressed" }) do -- the shown tab draws no face in the game (tab 1 was recorded while shown)
                    local s = f.states[state]
                    if i ~= shown and i ~= 1 and not (s.draw == 1 and tostring(s.image):find("M_NN_WornStrip", 1, true) and near(s.r, 1) and near(s.g, 1) and near(s.b, 1) and near(s.a, 1)) then
                        bad[#bad + 1] = string.format("tab %d %s draw %s image %s tint %s,%s,%s,%s", i, state, tostring(s.draw), tostring(s.image), tostring(s.r), tostring(s.g), tostring(s.b), tostring(s.a))
                    end
                end
            end
            check(#bad == 0, "WTTABRESTORE Nightmare on the open screen: every tab's BackgroundColor and worn strip are back%s", #bad > 0 and (": " .. table.concat(bad, "; ")) or "")
            ModRef:SetSharedVariable(LOW .. ".ui.theme", W.themeOpen == nil and "auto" or W.themeOpen)
            return msAfter(2.0), 6
        end)
        step("wt: check boxes back", function() checkFlat("polar-night again") end)
        -- story 18: the outside pixel sweep (test/tabhover-sweep.ps1) drops tabsweep-hold.txt next to this file; only then
        -- does the run stop here, once per theme, until the sweep has captured the tabs. A plain run goes straight on.
        local function fileThere(name) local f = io.open(DIR .. "\\" .. name, "r") if f then f:close() return true end return false end
        for _, mode in ipairs({ "polar-night", "nightmare" }) do
            step("wt: tabsweep " .. mode .. " theme", function()
                if not fileThere("tabsweep-hold.txt") then return end
                ModRef:SetSharedVariable(LOW .. ".ui.theme", mode)
                core().ui.game.worldTabs.select(W.h, "expedition")
                return msAfter(2.0), 6
            end)
            step("wt: tabsweep " .. mode, function()
                if not fileThere("tabsweep-hold.txt") then return end
                local b = bar()
                local rects = {}
                for i = 1, 4 do
                    local r = b and absRect(try(function() return b.Tabs[i] end))
                    rects[i] = r and string.format("%d,%d,%d,%d", math.floor(r.l), math.floor(r.t), math.floor(r.r), math.floor(r.b)) or "0,0,0,0"
                end
                local br = absRect(prop(H.screen(), "Create_3"))
                focusOn(b and try(function() return b.Tabs[1] end))
                local done = "tabsweep-done-" .. mode .. ".txt"
                say("TABSWEEP READY %s tabs=%s btn=%s", mode, table.concat(rects, ";"),
                    br and string.format("%d,%d,%d,%d", math.floor(br.l), math.floor(br.t), math.floor(br.r), math.floor(br.b)) or "0,0,0,0")
                return function() return fileThere(done) end, 300, "tabsweep " .. mode
            end)
        end
        step("wt: tabsweep theme back", function()
            if not fileThere("tabsweep-hold.txt") then return end
            ModRef:SetSharedVariable(LOW .. ".ui.theme", W.themeOpen == nil and "auto" or W.themeOpen)
            core().ui.game.worldTabs.select(W.h, "enemies")
            return msAfter(2.0), 6
        end)
        -- After the sweep on purpose: these steps show the tabs in the game's own look and then switch back on the open
        -- screen, after which a tab brush cleared by core can still be drawn with the game's image on hover (story 47's restyle).
        -- release 15 polish story 20: focus follows the keys. Run under Polar Night and again under Nightmare:
        --   WTFOCUSTAB    a focused tab, E, Q (wrap) and E (wrap): after each only the shown tab's button has focus; under Polar
        --                 Night no tab draws a plate it shouldn't; the game's selection marker is drawn on the shown tab only
        --   WTFOCUSENTER  ENTER keeps the shown tab
        --   WTFOCUSDOWN   DOWN lands inside the shown group
        --   WTFOCUSROW    a row focused, E twice: focus on a drawn control of each new group, inside the scroll box
        --   WTFOCUSTYPE   the preset name box focused: Q and E change neither the tab nor the focus
        local function focusedUnder(w, left)
            left = left or { 600 }
            left[1] = left[1] - 1
            if left[1] < 0 or not w then return nil end
            if try(function() return w:HasKeyboardFocus() end) == true then return w end
            local n = try(function() return w:GetChildrenCount() end)
            if n then
                for i = 0, n - 1 do
                    local found = focusedUnder(try(function() return w:GetChildAt(i) end), left)
                    if found then return found end
                end
                return nil
            end
            local t = try(function() return w.WidgetTree end)
            local r = t and prop(t, "RootWidget")
            return r and focusedUnder(r, left) or nil
        end
        local function tabFocus()
            local out = {}
            for i = 1, 4 do if tabFace(i).foc then out[#out + 1] = i end end
            return table.concat(out, ",")
        end
        local function inGroup(i) return try(function() return grp(i):HasFocusedDescendants() end) == true end
        local function tabState(mode, k)
            local bad = {}
            if shownIndex() ~= k then bad[#bad + 1] = "shown " .. tostring(shownIndex()) end
            if tabFocus() ~= tostring(k) then bad[#bad + 1] = "focused tabs '" .. tabFocus() .. "'" end
            for i = 1, 4 do
                local f = tabFace(i)
                if mode == "polar-night" then
                    local fault = plateFault(f, i, k)
                    if fault ~= "" then bad[#bad + 1] = "tab " .. i .. " " .. fault end
                end
                local mv = f.marker and f.marker.vis
                local on = mv ~= nil and mv ~= 1 and mv ~= 2
                if on ~= (i == k) then bad[#bad + 1] = "tab " .. i .. " marker visibility " .. tostring(mv) end
            end
            return table.concat(bad, "; ")
        end
        local function focusSteps(mode)
            local tag = "wt: focus " .. mode .. " "
            step(tag .. "theme", function()
                ModRef:SetSharedVariable(LOW .. ".ui.theme", mode)
                core().ui.game.worldTabs.select(W.h, "expedition")
                return msAfter(2.0), 6
            end)
            step(tag .. "on tab", function()
                local b = bar()
                focusOn(b and try(function() return b.Tabs[1] end))
                return msAfter(0.6), 3
            end)
            local function press(key, k, what)
                keyPress(key, mode .. " " .. what)
                step(tag .. what .. " check", function()
                    local fault = tabState(mode, k)
                    check(fault == "", "WTFOCUSTAB %s %s: only tab %d is shown, focused and marked%s", mode, what, k, fault ~= "" and (": " .. fault) or "")
                end)
                -- the game's own look has no plate to read: what is drawn after every press is shot
                if mode == "nightmare" then H.shot("wt-focus-tab-" .. mode .. "-" .. what:lower():gsub(" ", "-")) end
            end
            press("E", 2, "E")
            if mode == "polar-night" then H.shot("wt-focus-tab-" .. mode) end
            press("Q", 1, "Q")
            press("Q", 4, "Q wrap")
            press("E", 1, "E wrap")
            press("E", 2, "E again")
            keyPress("ENTER", mode .. " enter")
            step(tag .. "enter check", function()
                check(shownIndex() == 2 and tabFocus() == "2", "WTFOCUSENTER %s ENTER on the focused tab keeps Crew (shown %s, focused tabs '%s')", mode, tostring(shownIndex()), tabFocus())
            end)
            keyPress("DOWN", mode .. " down")
            step(tag .. "down check", function()
                check(shownIndex() == 2 and tabFocus() == "" and inGroup(2), "WTFOCUSDOWN %s DOWN enters Crew's rows (shown %s, focused tabs '%s', in the group %s)", mode,
                    tostring(shownIndex()), tabFocus(), tostring(inGroup(2)))
            end)
            step(tag .. "row", function()
                local w = mod("game.worldtabs")._firstControl(grp(2))
                W.rowFocused = focusOn(w)
                return msAfter(0.6), 3
            end)
            for n, k in ipairs({ 3, 4 }) do
                keyPress("E", mode .. " from a row " .. n)
                step(tag .. "row " .. n .. " check", function()
                    local w = focusedUnder(grp(k))
                    local rect = w and absRect(w)
                    local r = H.screen() and rootOf(H.screen())
                    local sb = r and findIn(r, "ScrollBox_54")
                    local view = sb and absRect(sb)
                    local inside = rect and view and rect.r > rect.l and rect.b > rect.t and rect.t >= view.t - 1 and rect.b <= view.b + 1 and rect.l >= view.l - 1 and rect.r <= view.r + 1
                    check(W.rowFocused and shownIndex() == k and w ~= nil and inside == true and tabFocus() == "",
                        "WTFOCUSROW %s E from a row: %s shown, focus on its %s at %s, inside the scroll box %s (focused tabs '%s')", mode, W.tabs[k], w and fname(w) or "nothing",
                        rect and string.format("%.0f,%.0f..%.0f,%.0f", rect.l, rect.t, rect.r, rect.b) or "?", view and string.format("%.0f,%.0f..%.0f,%.0f", view.l, view.t, view.r, view.b) or "?", tabFocus())
                end)
                H.shot("wt-focus-row" .. n .. "-" .. mode)
            end
            local function nameBox()
                local r = H.screen() and rootOf(H.screen())
                return r and findIn(r, "EditableText") or nil, r and findIn(r, "WidgetSwitcher_Preset") or nil
            end
            step(tag .. "name box", function()
                local box, sw = nameBox()
                W.switchWas = sw and try(function() return sw:GetActiveWidgetIndex() end)
                if sw then try(function() sw:SetActiveWidgetIndex(0) end) end
                return msAfter(0.6), 3
            end)
            step(tag .. "name box focus", function()
                focusOn((nameBox()))
                return msAfter(1.0), 3
            end)
            step(tag .. "type before", function()
                local box = nameBox()
                W.typeShown, W.typeBox = shownIndex(), box and try(function() return box:HasKeyboardFocus() end) == true
            end)
            keyPress("Q", mode .. " typing Q")
            keyPress("E", mode .. " typing E")
            keyPress("E", mode .. " typing E again")
            step(tag .. "type check", function()
                local box, sw = nameBox()
                local still = box and try(function() return box:HasKeyboardFocus() end) == true
                check(W.typeBox and still and shownIndex() == W.typeShown, "WTFOCUSTYPE %s Q and E with the name box focused: tab %s -> %s, the box focused %s -> %s", mode,
                    tostring(W.typeShown), tostring(shownIndex()), tostring(W.typeBox), tostring(still))
                try(function() box:SetText(FText("")) end) -- the posted Q and E typed into it
                if sw and W.switchWas then try(function() sw:SetActiveWidgetIndex(W.switchWas) end) end
                focusOn(prop(H.screen(), "Create_3"))
                return msAfter(0.5), 3
            end)
        end
        for _, mode in ipairs({ "polar-night", "nightmare" }) do focusSteps(mode) end
        step("wt: focus theme back", function()
            ModRef:SetSharedVariable(LOW .. ".ui.theme", W.themeOpen == nil and "auto" or W.themeOpen)
            core().ui.game.worldTabs.select(W.h, "expedition")
            return msAfter(2.0), 6
        end)
        -- story 53 (V8.3.3: the rows sit in the tab groups, one level inside VerticalBox_202): a focused picker arrow takes the
        -- accent and goes idle when the focus moves on; a focused check box row's strip takes rowFocus and goes idle again
        step("wt: rowlook arrow tab", function()
            W.pi, W.bi = tabWith(false), tabWith(true)
            if W.pi then core().ui.game.worldTabs.select(W.h, W.tabs[W.pi]) end
            return msAfter(0.8), 3
        end)
        step("wt: rowlook arrow focus", function()
            local b = W.pi and arrowBg(W.pi)
            W.arrowFocused = focusOn(b)
            return msAfter(1.0), 3
        end)
        step("wt: rowlook arrow check", function()
            -- UI design system story 46: under polar-night a picker is a drop-down, its arrows collapsed with the picker: the picker reads
            -- Collapsed, core's drop-down is drawn in its box, and the arrow (which nothing can focus now) keeps the idle colour
            local gs = mod("theme").themes["polar-night"].gameScreen
            local _, c = arrowBg(W.pi or 1)
            local prow, pr
            if W.pi then prow, pr = rowKind(W.pi, false) end
            local pctl = prow and findIn(prow, pr.control)
            local pvis = pctl and try(function() return tonumber(pctl:GetVisibility()) end)
            local pbox = pctl and try(function() return pctl:GetParent() end)
            local drawnDd = false
            for i = 0, (pbox and try(function() return pbox:GetChildrenCount() end) or 0) - 1 do
                local ch = try(function() return pbox:GetChildAt(i) end)
                local cn = ch and try(function() return ch:GetClass():GetFName():ToString() end)
                local rc = cn == mod("common").DROPDOWN_SHORT and absRect(ch)
                if rc and rc.r > rc.l then drawnDd = true end
            end
            check(pvis == 1 and drawnDd and c ~= nil and near(c.R, gs.arrow.r) and near(c.G, gs.arrow.g) and near(c.B, gs.arrow.b),
                "ROWARROWHOT a picker in the %s tab is a drop-down under polar-night: the picker reads Collapsed (%s), core's drop-down is drawn (%s) and its arrow stays idle, reads %s",
                tostring(W.pi and W.tabs[W.pi]), tostring(pvis), tostring(drawnDd), c and string.format("%.2f,%.2f,%.2f", c.R, c.G, c.B) or "nothing")
            if W.bi then core().ui.game.worldTabs.select(W.h, W.tabs[W.bi]) end
            return msAfter(0.8), 3
        end)
        step("wt: rowlook band focus", function()
            local _, row, r = stripOf(W.bi or 1)
            local box = row and r and findIn(row, r.control)
            W.boxFocused = focusOn(box)
            return msAfter(1.0), 3
        end)
        step("wt: rowlook band check", function()
            local gs = mod("theme").themes["polar-night"].gameScreen
            local c = W.bi and stripOf(W.bi)
            check(W.boxFocused and c ~= nil and near(c.A, gs.rowFocus.a) and near(c.R, gs.rowFocus.r) and (gs.rowFocus.a == 0 or c.A > 0),
                "ROWBANDFOCUS the focused check box row's strip in the %s tab takes gs.rowFocus (alpha %.2f), reads %s", tostring(W.bi and W.tabs[W.bi]),
                gs.rowFocus.a, c and string.format("%.2f,%.2f,%.2f a %.2f", c.R, c.G, c.B, c.A) or "nothing")
            if W.pi == W.bi then
                local _, c2 = arrowBg(W.pi)
                check(c2 ~= nil and near(c2.R, gs.arrow.r) and near(c2.G, gs.arrow.g), "ROWARROWIDLE the arrow is idle again once the focus moved to the check box (%s)",
                    c2 and string.format("%.2f,%.2f,%.2f", c2.R, c2.G, c2.B) or "nothing")
            end
        end)
        H.shot("wt-rowfocus-polar-night")
        -- the picker and the check box are in different tabs: show the picker's tab and read its arrow there (never a check that
        -- passes without a read), then back to the check box's tab
        step("wt: rowlook arrow idle tab", function()
            if W.pi and W.bi and W.pi ~= W.bi then core().ui.game.worldTabs.select(W.h, W.tabs[W.pi]) end
            return msAfter(0.8), 3
        end)
        step("wt: rowlook arrow idle read", function()
            if not (W.pi and W.bi and W.pi ~= W.bi) then return end
            local gs = mod("theme").themes["polar-night"].gameScreen
            local _, c2 = arrowBg(W.pi)
            check(c2 ~= nil and near(c2.R, gs.arrow.r) and near(c2.G, gs.arrow.g), "ROWARROWIDLE the arrow is idle again once the focus moved to the check box in another tab (%s)",
                c2 and string.format("%.2f,%.2f,%.2f", c2.R, c2.G, c2.B) or "nothing")
            core().ui.game.worldTabs.select(W.h, W.tabs[W.bi])
            return msAfter(0.8), 3
        end)
        step("wt: rowlook band away", function()
            focusOn(prop(H.screen(), "Create_3"))
            return msAfter(1.0), 3
        end)
        step("wt: rowlook band idle", function()
            local gs = mod("theme").themes["polar-night"].gameScreen
            local c = W.bi and stripOf(W.bi)
            check(c ~= nil and near(c.A, gs.strip.a), "ROWBANDIDLE the strip is idle again once the focus left the row (alpha %s)", c and string.format("%.2f", c.A) or "nothing")
        end)
        -- story 15: every label's padding while padded; one marker row removed alone puts only its tab's labels back
        step("wt: edge pads", function()
            W.padded = allPads()
            core().ui.row.remove(W.rowE)
            return msAfter(1.2), 4
        end)
        step("wt: edge back", function()
            local n, bad = padDiffs(W.padded, allPads(), markerColumn(), { [1] = true })
            check(n > 0 and #bad == 0, "WTEDGEBACK the Expedition marker row removed alone: its labels are back, Crew's, Enemies' and Supplies' as they were (%d labels)%s", n, #bad > 0 and (": " .. table.concat(bad, "; ")) or "")
        end)
        -- remove: the label, the elements and the owner
        step("wt: remove", function()
            core().ui.game.worldTabs.remove(W.h)
            return msAfter(1.0), 4
        end)
        step("wt: remove check", function()
            local nb = H.screen() and findIn(rootOf(H.screen()), VB)
            local back = parentIs(widgetOf("wt-t-crew"), nb) and parentIs(widgetOf("wt-t-supplies"), nb)
            check(labelText(2) == W.crewLabel and back and ModRef:GetSharedVariable(LOW .. ".ui.hosttheme." .. HOST) == "",
                "WTREMOVE remove put Crew's label back ('%s'), the elements back in %s (%s) and cleared the owner", tostring(labelText(2)), VB, tostring(back))
            for _, id in ipairs(W.tabs) do pcall(core().ui.text.remove, W.els[id]) end
            pcall(core().ui.text.remove, W.none)
            pcall(core().ui.row.remove, W.row)
            pcall(core().ui.row.remove, W.rowE)
            pcall(core().ui.row.remove, W.rowN)
            pcall(core().ui.row.remove, W.rowC)
            -- story 15: after remove each label has the padding it had before: the marker column less than while padded in the
            -- three tabs that held a marker row (Expedition's went back with its row), none changed in Supplies
            local n, bad = padDiffs(W.padded, allPads(), markerColumn(), { [1] = true, [2] = true, [3] = true })
            W.after = allPads()
            check(n > 0 and #bad == 0, "WTEDGEPAD after remove each of %d game labels has its own padding again (the marker column %g off in Expedition, Crew and Enemies, none in Supplies)%s", n, markerColumn(), #bad > 0 and (": " .. table.concat(bad, "; ")) or "")
        end)
        step("wt: closed count", function() W.closed0 = H.count("closed") end)
        -- the World Settings panel is still open (Back belongs to the outer page behind it): CONFIRM closes the panel first
        H.clickOn("wt CONFIRM WORLD SETTINGS", function() return prop(H.screen(), "Create_3") end)
        step("wt: panel closed", function() return msAfter(1.0), 3 end)
        H.clickOn("wt Back", function() return prop(H.screen(), "Back") end)
        step("wt: closed", function()
            return function() return H.count("closed") > W.closed0 end, 10, "wt closed"
        end)
        -- the same tabs on an open drawn in the game's own look (the Theme setting nightmare): the unselected ones read alike
        step("wt: stock theme", function()
            W.themeWas = ModRef:GetSharedVariable(LOW .. ".ui.theme")
            ModRef:SetSharedVariable(LOW .. ".ui.theme", "nightmare")
        end)
        H.openOnce("wtl", H.n + 1)
        H.clickOn("wtl CONFIGURE", function() return prop(H.screen(), "Button_216") end)
        step("wt: stock settle", function() return msAfter(2.0), 6 end)
        step("wt: stock check boxes", function() checkStock("stock open") end)
        step("wt: stock look", function()
            -- story 47: the game's own look (the Theme setting nightmare) keeps the worn strip on every tab face, and the Nucleus
            -- look read above does not: no worn image on any drawn tab brush there
            local bad = {}
            local tt = mod("theme").themes["polar-night"].gameScreen.tab
            for i = 2, 4 do -- the shown tab (Expedition) draws no face at all in the game: its brushes are NoDrawType
                local f = tabFace(i)
                local nS, hS = f.states.Normal, f.states.Hovered
                print(string.format("WTLOOK stock tab %d: %s", i, tabLook(i)))
                if not (nS.draw == 1 and tostring(nS.image):find("M_NN_WornStrip", 1, true) and hS.draw == 1 and tostring(hS.image):find("M_NN_WornStrip", 1, true)) then
                    bad[#bad + 1] = string.format("tab %d Normal %s/%s Hovered %s/%s", i, tostring(nS.draw), tostring(nS.image), tostring(hS.draw), tostring(hS.image))
                end
                local m = f.marker
                if m and m.r and near(m.r, tt.underline.r) and near(m.g, tt.underline.g) and near(m.b, tt.underline.b) then bad[#bad + 1] = "tab " .. i .. " marker still the Nucleus accent" end
            end
            check(#bad == 0, "WTTABLOOK under the game's own look every tab face is the worn strip and the marker is not the Nucleus underline (the Nucleus look's faces are read at WTTABFLAT)%s", #bad > 0 and (": " .. table.concat(bad, "; ")) or "")
        end)
        step("wt: stock picker", function() pickerValue("stock") presetValue("stock") end)
        H.shot("wt-stock")
        -- story 53: a check box row focused in the game's own look (no frame record, so no Nucleus band): the reference for the
        -- polar-night shot wt-rowfocus-polar-night
        step("wt: stock rowfocus", function()
            local okF = false
            for i = 1, 4 do
                local row, r = rowKind(i, true)
                if row and drawn(grp(i)) then okF = focusOn(findIn(row, r.control)) break end
            end
            say("ROWFOCUSSTOCK a check box row focused in the game's own look: %s", okF and "done" or "none drawn")
            return msAfter(1.0), 3
        end)
        H.shot("wt-rowfocus-stock")
        step("wt: edge stock", function()
            local n, bad = padDiffs(W.after, allPads(), 0, {})
            check(n > 0 and #bad == 0, "WTEDGESTOCK a fresh open with no bar reads the padding remove left, on %d game labels%s", n, #bad > 0 and (": " .. table.concat(bad, "; ")) or "")
        end)
        -- release 15 polish story 9: a bar of its own (no theme: the game's own look stays) with the marker on Crew; shots wt-marker-stock (a
        -- tab with the marker) and wt-tabhover-stock (Crew hovered, Expedition selected); then the marker off and the bar removed
        step("wt: stock marker on", function()
            W.h2 = core().ui.game.worldTabs.create({ id = "wtstock", keys = false })
            core().ui.game.worldTabs.setMarker(W.h2, "crew", true)
            return msAfter(1.2), 4
        end)
        step("wt: stock marker check", function()
            local dot, kids = tabDot(2)
            local c = mod("theme").themes["nightmare"].marker.color
            check(dot ~= nil and near(dot.r, c.r) and near(dot.g, c.g) and near(dot.b, c.b),
                "WTMARKERSTOCK Crew's dot under the game's own look is the custom colour (%s)", dot and string.format("%.2f,%.2f,%.2f", dot.r or -1, dot.g or -1, dot.b or -1) or ("no dot among " .. tostring(kids)))
        end)
        H.shot("wt-marker-stock")
        step("wt: stock tab hover", function()
            local b = bar()
            local t = b and try(function() return b.Tabs[2] end)
            local r = t and absRect(t)
            if not r then say("WTTABHOVERSTOCK no geometry for tab 2") return nil end
            return X.request(string.format("move %d %d", math.floor((r.l + r.r) / 2), math.floor((r.t + r.b) / 2))), 30, "hover tab 2"
        end)
        step("wt: stock tab hover settle", function() return msAfter(0.6), 3 end)
        H.shot("wt-tabhover-stock")
        step("wt: stock tab hover away", function() return X.request("move 4 4"), 40, "move away" end)
        -- setMarker(false) with the screen open takes the dot off again
        step("wt: marker off", function()
            core().ui.game.worldTabs.setMarker(W.h2, "crew", false)
            return msAfter(0.6), 3
        end)
        step("wt: marker off check", function()
            local dot, kids = tabDot(2)
            check(dot == nil, "WTMARKEROFF setMarker(crew, false) took Crew's dot off (left: %s)", tostring(kids))
            core().ui.game.worldTabs.remove(W.h2)
        end)
        H.clickOn("wtl CONFIRM WORLD SETTINGS", function() return prop(H.screen(), "Create_3") end)
        step("wtl: panel closed", function() return msAfter(1.0), 3 end)
        H.clickOn("wtl Back", function() return prop(H.screen(), "Back") end)
        step("wtl: closed", function()
            return function() return H.count("closed") > W.closed0 + 1 end, 10, "wtl closed"
        end)
        step("wtl: restore theme", function() ModRef:SetSharedVariable(LOW .. ".ui.theme", W.themeWas == nil and "auto" or W.themeWas) end)
    end
    return WT
end
