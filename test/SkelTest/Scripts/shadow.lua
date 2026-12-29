-- <Core>SkelTest's text and icon shadow part (design language ticket 54: style.shadow), loaded by main.lua with dofile
-- (main.lua is at Lua's 200-locals limit). Takes main.lua's helpers and returns:
--   cases(phase)  the shadow-* bad-input cases: wrong values (nothing created or changed), the option on a panel, a
--                 button and a list, and core.has. Run by bad-input (both worlds).
--   build()       the shadow scenario (run.ps1 -Scenario shadow -Target vm): Tower Island as host, the sky at midday, the
--                 camera pitched at it: on the HUD a text and an icon with a shadow beside the same without, under
--                 Nightmare (the shadow's colour alpha read from the widgets; shots sh-nightmare-sky, -horizon, -sun and -overcast), then
--                 the Theme setting polar-night (alpha 0; shot sh-polar-night), then auto again (shadow back; shot
--                 sh-nightmare-back).
return function(X)
    local SH = {}
    local case, E, step, check, say, CORE = X.case, X.E, X.step, X.check, X.say, X.CORE
    local function core() return X.core() end
    local UIP = CORE:lower() .. ".ui"
    local function try(fn) local ok, r = pcall(fn) if ok then return r end return nil end
    local function v(o) if o == nil then return false end local ok, y = pcall(function() return o:IsValid() end) return ok and y == true end
    local function msAfter(sec) local t = os.clock() + sec return function() return os.clock() >= t end end

    -- ---------------------------------------------------------------- the cases
    function SH.cases(phase)
        local P = phase .. "."
        step(phase .. ": shadow cases", function()
            local UI = core().ui
            local J = { host = "journal", corner = "top-left" }
            local function bad(v2) return "style.shadow must be true or false, got " .. v2 end
            for _, s in ipairs({ { "str", "'yes'", "yes", "'yes'" }, { "num", "1", 1, "1" }, { "table", "{}", {}, "table" } }) do
                case(P .. "shadow-text-" .. s[1], "text.create{ style = { shadow = " .. s[2] .. " } }",
                    function() return UI.text.create{ id = "sh.bad", text = "x", style = { shadow = s[3] } } end, E.err(UIP .. ".text: " .. bad(s[4])))
                case(P .. "shadow-image-" .. s[1], "image.create{ style = { shadow = " .. s[2] .. " } }",
                    function() return UI.image.create{ id = "sh.bad", image = { icon = "gear" }, style = { shadow = s[3] } } end, E.err(UIP .. ".image.create: " .. bad(s[4])))
            end
            case(P .. "shadow-none-made", "text.create{ id = 'sh.bad' } after the refused creates [the id is free]", function()
                UI.text.remove(UI.text.create{ id = "sh.bad", text = "x" })
                return true
            end, E.ret("true", function(r) return r[1] == true end))
            local h = UI.text.create{ id = "sh.set", text = "x", style = { shadow = true } }
            case(P .. "shadow-setstyle", "text.setStyle(h, { shadow = 'yes' })", function() return UI.text.setStyle(h, { shadow = "yes" }) end,
                E.err(UIP .. ".text: " .. bad("'yes'")))
            UI.text.remove(h)
            local only = ": style key shadow is available on text and image only"
            case(P .. "shadow-panel", "panel.create{ style = { shadow = true } }", function() return UI.panel.create{ id = "sh.bad", place = J, style = { shadow = true } } end,
                E.err(UIP .. ".panel" .. only))
            case(P .. "shadow-button", "button.create{ style = { shadow = true } }",
                function() return UI.button.create{ id = "sh.bad", label = "X", place = J, style = { shadow = true }, onClick = function() end } end, E.err(UIP .. ".button" .. only))
            case(P .. "shadow-list", "list.create{ style = { shadow = true } }",
                function() return UI.list.create{ id = "sh.bad", place = J, size = { 200, 100 }, style = { shadow = true } } end, E.err(UIP .. ".list" .. only))
            case(P .. "shadow-has", "core.has('ui.text.shadow') and core.has('ui.image.shadow')", function() return core().has("ui.text.shadow"), core().has("ui.image.shadow") end,
                E.ret("true, true", function(r) return r[1] == true and r[2] == true end))
        end)
    end

    -- ---------------------------------------------------------------- the scenario
    function SH.build()
        local UI = core().ui
        local function widgetOf(short, id)
            local tag = UI.text.tagOf(id)
            for _, w in ipairs(FindAllOf("WBP_" .. CORE .. short .. "_C") or {}) do
                -- a text's tag is its ToolTipText (the v0 text widget), an image's its CoreTag
                local t = try(function() return w.CoreTag:ToString() end) or try(function() return w.ToolTipText:ToString() end)
                if short == "Text" then t = try(function() return w.ToolTipText:ToString() end) end
                if v(w) and t == tag and v(try(function() return w:GetParent() end)) then return w end
            end
            return nil
        end
        local function textShadow(id) local w = widgetOf("Text", id) return w and try(function() return w.Text.ShadowColorAndOpacity.A end) end
        local function imageShadow(id) local w = widgetOf("Image", id) return w and try(function() return w.Shadow.ColorAndOpacity.A end) end
        local function near(a, b) return type(a) == "number" and math.abs(a - b) < 0.01 end
        -- What is drawn: the two texts' shadow colours and the two images' shadow layers against the theme's alpha.
        local function readShadows(label, want)
            step("shadow: read " .. label, function()
                local a, b, c, d = textShadow("sh.t"), textShadow("sh.tplain"), imageShadow("sh.i"), imageShadow("sh.iplain")
                check(near(a, want) and near(b, 0), "SHADOWTEXT %s shadowed alpha %s (want %.2f), plain %s (want 0)", label, tostring(a), want, tostring(b))
                check(near(c, want) and near(d, 0), "SHADOWICON %s shadowed alpha %s (want %.2f), plain %s (want 0)", label, tostring(c), want, tostring(d))
                local w = widgetOf("Image", "sh.i")
                local same = w and try(function() return w.Shadow.Brush.ResourceObject:GetAddress() == w.Img.Brush.ResourceObject:GetAddress() end)
                local tx = w and try(function() return w.Shadow.RenderTransform.Translation end)
                check(same == true and tx ~= nil and near(tx.X, 1) and near(tx.Y, 1), "SHADOWLAYER %s the icon's shadow has the icon's texture (%s), offset %s,%s (want 1,1)",
                    label, tostring(same), tx and tostring(tx.X) or "?", tx and tostring(tx.Y) or "?")
            end)
        end
        local function setTheme(value)
            step("shadow: theme " .. value, function()
                local ok, err = pcall(core().settings.setFor, CORE, "theme", value)
                check(ok and err ~= false, "SHADOWTHEME the Theme setting %s through core's settings (%s)", value, tostring(err))
                return msAfter(3), 8
            end)
        end
        local function look(label, pitch)
            step("shadow: look " .. label, function()
                local ok, err = pcall(function() X.pc():SetControlRotation({ Pitch = pitch, Yaw = 0, Roll = 0 }) end)
                check(ok, "SHADOWLOOK camera pitch %d (%s)", pitch, ok and "ok" or tostring(err))
                return msAfter(2), 5
            end)
        end
        local function shot(label) step("shadow: shot " .. label, function() return X.request("shot " .. label), 30, "screenshot " .. label end) end

        X.travel("match1", X.MATCH_MAP, "listen")
        X.waitWorld("match1", "SmallMap", 150)
        X.touchdown("match1")
        step("shadow: hud", function() return function() return UI.hud.isVisible() end, 120, "match1 HUD visible" end)
        X.lobbyOver("match1")
        setTheme("auto")
        step("shadow: sky", function()
            local s = FindFirstOf("Ultra_Dynamic_Sky_C")
            if not check(v(s), "SHADOWSKY the live sky found") then return end
            local ok = pcall(function() s["Animate Time of Day"] = false; s["Time of Day"] = 1200.0 end)
            check(ok, "SHADOWSKY time of day frozen at 12:00 (read %s)", tostring(try(function() return s["Time of Day"] end)))
            return msAfter(2), 5
        end)
        -- the match starts inside the plane: the pawn goes well above it, flying, so the camera sees the open sky
        step("shadow: outside", function()
            local w = try(function() return X.pc().Pawn end)
            if not check(v(w), "SHADOWOUT the local pawn found") then return end
            local ok, err = pcall(function()
                w:K2_DetachFromActor(1, 1, 1)
                w.CharacterMovement:SetMovementMode(5, 0) -- flying: it stays up there
                local at = w:K2_GetActorLocation()
                w:K2_TeleportTo({ X = at.X, Y = at.Y, Z = at.Z + 6000 }, { Pitch = 0, Yaw = 0, Roll = 0 })
                w.CharacterMovement:StopMovementImmediately()
            end)
            check(ok, "SHADOWOUT the pawn is 60 m above the plane, flying (%s)", ok and "ok" or tostring(err))
            return msAfter(3), 6
        end)
        step("shadow: create", function()
            local function at(x, y) return { host = "hud", absolute = { anchor = "center", x = x, y = y } } end
            UI.text.create{ id = "sh.t", text = "DAY 2 - 12:00 CLOCK", place = at(-260, -220), style = { shadow = true } }
            UI.text.create{ id = "sh.tplain", text = "DAY 2 - 12:00 CLOCK", place = at(80, -220) }
            UI.image.create{ id = "sh.i", place = at(-200, -180), image = { icon = "warning" }, size = 32, style = { shadow = true } }
            UI.image.create{ id = "sh.iplain", place = at(140, -180), image = { icon = "warning" }, size = 32 }
            return msAfter(2), 5
        end)
        -- the first shot of a new match can catch the game's "preparing shaders" overlay: wait it out
        step("shadow: shaders settle", function() return msAfter(12), 16 end)
        look("sky", 40)
        readShadows("nightmare", 0.85)
        step("shadow: view settle", function() return msAfter(8), 12 end)
        shot("sh-nightmare-sky")
        look("horizon", 8)
        shot("sh-nightmare-horizon")
        -- a washed-out backdrop, the case the option is for: into the sun, then a white overcast
        step("shadow: look into the sun", function()
            -- a mid-morning sun is low enough to sit behind the HUD pairs without the parachute covering it
            local ok, err = pcall(function() FindFirstOf("Ultra_Dynamic_Sky_C")["Time of Day"] = 1000.0 end)
            check(ok, "SHADOWSUN time of day 10:00 (%s)", ok and "ok" or tostring(err))
            return msAfter(3), 6
        end)
        step("shadow: aim at the sun", function()
            local ok, err = pcall(function()
                local r = FindFirstOf("Ultra_Dynamic_Sky_C").Sun:K2_GetComponentRotation()
                -- 13 degrees under the sun: the sun then sits at the pairs' height, above the screen's centre
                X.pc():SetControlRotation({ Pitch = -r.Pitch - 13, Yaw = r.Yaw + 180, Roll = 0 })
                say("SHADOWSUN the sun is at pitch %.0f, yaw %.0f", -r.Pitch, r.Yaw + 180)
            end)
            check(ok, "SHADOWSUN the camera turned to the sun (%s)", ok and "ok" or tostring(err))
            return msAfter(4), 7
        end)
        shot("sh-nightmare-sun")
        step("shadow: overcast", function()
            local ok, err = pcall(function()
                local u = FindFirstOf("Ultra_Dynamic_Sky_C")
                u["Time of Day"] = 1200.0
                u["Cloud Coverage"] = 9.0
            end)
            check(ok, "SHADOWSKY cloud coverage 9 (%s)", ok and "ok" or tostring(err))
            return msAfter(2), 5
        end)
        look("overcast", 40)
        step("shadow: overcast settle", function() return msAfter(6), 9 end)
        shot("sh-nightmare-overcast")
        setTheme("polar-night")
        readShadows("polar-night", 0)
        shot("sh-polar-night")
        setTheme("auto")
        readShadows("nightmare back", 0.85)
        shot("sh-nightmare-back")
        step("shadow: remove", function()
            for _, id in ipairs({ "sh.t", "sh.tplain" }) do UI.text.remove(UI.text.create{ id = id, text = "x" }) end
            for _, id in ipairs({ "sh.i", "sh.iplain" }) do UI.image.remove(UI.image.create{ id = id }) end
        end)
    end

    return SH
end
