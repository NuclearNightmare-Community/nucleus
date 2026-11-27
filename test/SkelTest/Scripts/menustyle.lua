-- <Core>SkelTest's part for UI design system story 10 (the core-internal native <Core>_MenuStyle, the writer of core's own
-- CommonUI style classes), loaded by main.lua with dofile (main.lua is at Lua's 200-locals limit). Takes main.lua's
-- helpers and returns:
--   cases(phase)   the menustyle-* bad-input cases: every argument check is one clean "<Core>_MenuStyle: " error and
--                  nothing is written (argument count and types, a target not on the allowlist, a game class as target, a
--                  path in other case, core's own class as source, a source that isn't a CommonUI style or isn't a
--                  class, a source of the other kind, a colour of 1.5, a numeric string, a short colour, a width of 9, a
--                  missing or unknown state, an unknown text key, an unknown key among 21, the abstract CommonUI base
--                  as source)
--   offThread(P)   the native off the game thread: refused before any argument check (inside a LoopAsync block)
return function(X)
    local MS = {}
    local case, E, step, CORE = X.case, X.E, X.step, X.CORE
    local n = CORE .. "_MenuStyle"
    local function M(...) return _G[n](...) end
    local function f(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
    local DIR = "/Game/Mods/" .. CORE .. "/UI/MenuButton/"
    local function cls(name) return DIR .. name .. "." .. name .. "_C" end
    local STYLE = cls("BP_" .. CORE .. "MenuStyle_Secondary")
    local TEXT = cls("BP_" .. CORE .. "MenuText_Secondary_Normal")
    local GAME_STYLE = "/Game/Graphics/MainMenu/Styles/Remaster/BP_NNRemasterMenuSecondary.BP_NNRemasterMenuSecondary_C"
    local GAME_TEXT = "/Game/Graphics/MainMenu/Styles/Remaster/BP_NNRemasterSecondaryTextNormal.BP_NNRemasterSecondaryTextNormal_C"
    local TARGET = n .. ": argument 1 (target) must be one of " .. CORE .. "'s 15 menu style classes (" .. DIR .. "...), got '"
    -- a whole valid button spec (each state the same), with one state's field replaced when asked
    local function st() return { face = { 0.1, 0.1, 0.1, 1 }, outline = { 0.2, 0.2, 0.2, 1 }, width = 1 } end
    local function spec(over)
        local s = {}
        for _, k in ipairs({ "normal", "hover", "pressed", "disabled", "selected", "selectedHover", "selectedPressed" }) do s[k] = st() end
        for k, v in pairs(over or {}) do s[k] = v end
        return s
    end
    -- core's class loaded first (the native needs it loaded), through the asset registry as core's Lua does
    local function load(path)
        local pkg, short = path:match("^(.-)%.([^%.]+)$")
        pcall(function()
            StaticFindObject("/Script/AssetRegistry.Default__AssetRegistryHelpers"):GetAsset({ PackageName = FName(pkg), AssetName = FName(short) })
        end)
    end
    local function loaded(fn, ...) local a = table.pack(...) return function() load(STYLE) load(TEXT) return fn(table.unpack(a, 1, a.n)) end end

    function MS.cases(phase)
        step(phase .. ": menustyle cases", function()
            local P = phase .. ".menustyle-"
            local W3 = n .. ": expected 3 arguments (target, source, spec), got "
            case(P .. "none", n .. "()", f(M), E.err(W3 .. "0"))
            case(P .. "two", n .. "(target, source)", f(M, STYLE, GAME_STYLE), E.err(W3 .. "2"))
            case(P .. "four", n .. "(target, source, spec, 1)", f(M, STYLE, GAME_STYLE, spec(), 1), E.err(W3 .. "4"))
            case(P .. "target-nil", n .. "(nil, source, spec)", f(M, nil, GAME_STYLE, spec()), E.err(n .. ": argument 1 (target) must be a string, got nil"))
            case(P .. "target-int", n .. "(1, source, spec)", f(M, 1, GAME_STYLE, spec()), E.err(n .. ": argument 1 (target) must be a string, got an integer"))
            case(P .. "target-table", n .. "({}, source, spec)", f(M, {}, GAME_STYLE, spec()), E.err(n .. ": argument 1 (target) must be a string, got a table"))
            case(P .. "target-obj", n .. "(<an object>, source, spec)", function() return M(StaticFindObject("/Script/Engine.Default__GameplayStatics"), GAME_STYLE, spec()) end,
                E.err(n .. ": argument 1 (target) must be a string, got a userdata"))
            case(P .. "target-empty", n .. "('', source, spec)", f(M, "", GAME_STYLE, spec()), E.err(n .. ": argument 1 (target) must be 1..512 characters, got 0"))
            case(P .. "target-long", n .. "(<600 bytes>, source, spec)", f(M, ("a"):rep(600), GAME_STYLE, spec()), E.err(n .. ": argument 1 (target) must be 1..512 characters, got 600"))
            case(P .. "source-bool", n .. "(target, true, spec)", f(M, STYLE, true, spec()), E.err(n .. ": argument 2 (source) must be a string, got a boolean"))
            case(P .. "source-float", n .. "(target, 1.5, spec)", f(M, STYLE, 1.5, spec()), E.err(n .. ": argument 2 (source) must be a string, got a float"))
            case(P .. "spec-str", n .. "(target, source, 'x')", f(M, STYLE, GAME_STYLE, "x"), E.err(n .. ": argument 3 (spec) must be a table, got a string"))
            case(P .. "spec-nil", n .. "(target, source, nil)", f(M, STYLE, GAME_STYLE, nil), E.err(n .. ": argument 3 (spec) must be a table, got nil"))
            -- the allowlist: never a game class, never a path in other case or with anything around it
            case(P .. "target-actor", n .. "('/Script/Engine.Actor', ...)", f(M, "/Script/Engine.Actor", GAME_STYLE, spec()), E.err(TARGET .. "/Script/Engine.Actor'"))
            case(P .. "target-game", n .. "(<the game's style class>, ...)", f(M, GAME_STYLE, GAME_STYLE, spec()), E.err(TARGET .. GAME_STYLE .. "'"))
            case(P .. "target-case", n .. "(<core's path in lower case>, ...)", f(M, STYLE:lower(), GAME_STYLE, spec()), E.err(TARGET .. STYLE:lower() .. "'"))
            case(P .. "target-space", n .. "(<core's path + ' '>, ...)", f(M, STYLE .. " ", GAME_STYLE, spec()), E.err(TARGET .. STYLE .. " '"))
            case(P .. "target-pkg", n .. "(<core's package, no class>, ...)", f(M, DIR .. "BP_" .. CORE .. "MenuStyle_Secondary", GAME_STYLE, spec()),
                E.err(TARGET .. DIR .. "BP_" .. CORE .. "MenuStyle_Secondary'"))
            -- the spec, read whole before any engine object
            case(P .. "color-1.5", n .. "(text, source, { color = { 1.5, 0, 0, 1 } })", f(M, TEXT, GAME_TEXT, { color = { 1.5, 0, 0, 1 } }),
                E.err(n .. ": spec.color[1] must be in 0..1, got 1.5"))
            case(P .. "color-neg", n .. "(text, source, { color = { 0, 0, 0, -0.1 } })", f(M, TEXT, GAME_TEXT, { color = { 0, 0, 0, -0.1 } }),
                E.err(n .. ": spec.color[4] must be in 0..1, got -0.1"))
            case(P .. "color-nan", n .. "(text, source, { color = { 0/0, 0, 0, 1 } })", f(M, TEXT, GAME_TEXT, { color = { 0 / 0, 0, 0, 1 } }),
                E.err(n .. ": spec.color[1] must be in 0..1, got "))
            case(P .. "color-str", n .. "(text, source, { color = { '0.5', 0, 0, 1 } })", f(M, TEXT, GAME_TEXT, { color = { "0.5", 0, 0, 1 } }),
                E.err(n .. ": spec.color[1] must be a number, got a string"))
            case(P .. "color-short", n .. "(text, source, { color = { 0, 0, 0 } })", f(M, TEXT, GAME_TEXT, { color = { 0, 0, 0 } }),
                E.err(n .. ": spec.color must hold four numbers (r, g, b, a); [4] is missing"))
            case(P .. "color-five", n .. "(text, source, { color = { 0, 0, 0, 1, 1 } })", f(M, TEXT, GAME_TEXT, { color = { 0, 0, 0, 1, 1 } }),
                E.err(n .. ": spec.color must be {r, g, b, a} (keys 1..4), got key [5]"))
            case(P .. "color-named", n .. "(text, source, { color = { r = 0, g = 0, b = 0, a = 1 } })", f(M, TEXT, GAME_TEXT, { color = { r = 0, g = 0, b = 0, a = 1 } }),
                E.err(n .. ": spec.color must be {r, g, b, a} (keys 1..4), got key "))
            case(P .. "text-key", n .. "(text, source, { colour = ... })", f(M, TEXT, GAME_TEXT, { colour = { 0, 0, 0, 1 } }),
                E.err(n .. ": spec of a text style has an unknown key colour (color)"))
            case(P .. "text-empty", n .. "(text, source, {})", f(M, TEXT, GAME_TEXT, {}), E.err(n .. ": spec of a text style must have color"))
            case(P .. "width-9", n .. "(style, source, <normal width 9>)", f(M, STYLE, GAME_STYLE, spec({ normal = { face = { 0, 0, 0, 1 }, outline = { 0, 0, 0, 1 }, width = 9 } })),
                E.err(n .. ": spec.normal.width must be in 0..8, got 9"))
            case(P .. "width-str", n .. "(style, source, <hover width '1'>)", f(M, STYLE, GAME_STYLE, spec({ hover = { face = { 0, 0, 0, 1 }, outline = { 0, 0, 0, 1 }, width = "1" } })),
                E.err(n .. ": spec.hover.width must be a number, got a string"))
            case(P .. "face-1.5", n .. "(style, source, <pressed face 1.5>)", f(M, STYLE, GAME_STYLE, spec({ pressed = { face = { 0, 1.5, 0, 1 }, outline = { 0, 0, 0, 1 }, width = 1 } })),
                E.err(n .. ": spec.pressed.face[2] must be in 0..1, got 1.5"))
            case(P .. "state-missing", n .. "(style, source, { normal = ... })", f(M, STYLE, GAME_STYLE, { normal = st() }),
                E.err(n .. ": spec of a button style must have all seven states (normal, hover, pressed, disabled, selected, selectedHover, selectedPressed); hover is missing"))
            case(P .. "state-unknown", n .. "(style, source, <+ focused>)", f(M, STYLE, GAME_STYLE, spec({ focused = st() })),
                E.err(n .. ": spec of a button style has an unknown key focused (normal, hover, pressed, disabled, selected, selectedHover, selectedPressed)"))
            case(P .. "state-field", n .. "(style, source, <normal + shift>)", f(M, STYLE, GAME_STYLE, spec({ normal = { face = { 0, 0, 0, 1 }, outline = { 0, 0, 0, 1 }, width = 1, shift = 1 } })),
                E.err(n .. ": spec.normal has an unknown key shift (face, outline, width)"))
            case(P .. "state-nowidth", n .. "(style, source, <disabled without width>)", f(M, STYLE, GAME_STYLE, spec({ disabled = { face = { 0, 0, 0, 1 }, outline = { 0, 0, 0, 1 } } })),
                E.err(n .. ": spec.disabled must have face, outline and width"))
            local many = { color = { 0, 0, 0, 1 } }
            for i = 1, 20 do many["k" .. i] = i end
            case(P .. "too-many", n .. "(text, source, <color and 20 unknown keys>) [refused at the first unknown key]", f(M, TEXT, GAME_TEXT, many),
                E.err(n .. ": spec of a text style has an unknown key k"))
            -- the source: the game's own CommonUI style of the same kind, loaded (core's classes loaded first)
            case(P .. "source-ours", n .. "(style, <core's own class>, spec)", loaded(M, STYLE, STYLE, spec()),
                E.err(n .. ": argument 2 (source) '" .. STYLE .. "' is one of " .. CORE .. "'s own classes; the source must be the game's"))
            case(P .. "source-ours-text", n .. "(text, <core's own text class>, ...)", loaded(M, TEXT, TEXT, { color = { 0, 0, 0, 1 } }),
                E.err(n .. ": argument 2 (source) '" .. TEXT .. "' is one of " .. CORE .. "'s own classes; the source must be the game's"))
            case(P .. "source-actor", n .. "(style, '/Script/Engine.Actor', spec)", loaded(M, STYLE, "/Script/Engine.Actor", spec()),
                E.err(n .. ": argument 2 (source) '/Script/Engine.Actor' is not a CommonButtonStyle subclass"))
            case(P .. "source-kind", n .. "(text, <a CommonButtonStyle>, ...)", loaded(M, TEXT, "/Script/CommonUI.CommonButtonStyle", { color = { 0, 0, 0, 1 } }),
                E.err(n .. ": argument 2 (source) '/Script/CommonUI.CommonButtonStyle' is not a CommonTextStyle subclass"))
            case(P .. "source-base", n .. "(style, '/Script/CommonUI.CommonButtonStyle', spec) [the abstract base]", loaded(M, STYLE, "/Script/CommonUI.CommonButtonStyle", spec()),
                E.err(n .. ": argument 2 (source) '/Script/CommonUI.CommonButtonStyle' is not a CommonButtonStyle subclass"))
            case(P .. "source-cdo", n .. "(style, <a default object>, spec)", loaded(M, STYLE, "/Script/Engine.Default__Actor", spec()),
                E.err(n .. ": argument 2 (source) '/Script/Engine.Default__Actor' is not a loaded class"))
            case(P .. "source-none", n .. "(style, <no such class>, spec)", loaded(M, STYLE, "/Game/NoSuch/Thing.Thing_C", spec()),
                E.err(n .. ": argument 2 (source) '/Game/NoSuch/Thing.Thing_C' is not a loaded class"))
        end)
    end

    function MS.offThread(P)
        case(P .. "off-menustyle", n .. "(target, source, spec) [off thread]", f(M, STYLE, GAME_STYLE, spec()), E.err(n .. " refused: called off the game thread"))
        case(P .. "off-menustyle-bad", n .. "(1) [off thread]", f(M, 1), E.err(n .. " refused: called off the game thread"))
    end

    return MS
end
