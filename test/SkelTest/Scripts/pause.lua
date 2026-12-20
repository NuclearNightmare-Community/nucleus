-- <Core>SkelTest's pause part (Mod Manager v2 story 11: <Core>_PauseStage, <Core>_PauseEnable, <Core>_PauseStatus and
-- core.pause), loaded by main.lua with dofile (main.lua is at Lua's 200-locals limit). Takes main.lua's helpers and
-- returns:
--   badInput(phase)  the pause-* cases: every native's argument checks (Stage takes 1 to 256 mod names, never a stock
--                    UE4SS mod, core or ModManager, none twice; Enable and Status take none) and the core.pause wrappers
--                    (stage takes a table, checked before the native). The dev copy is not paused and has nothing
--                    staged, so status() is "false", "0", "", "none", enable() is nil, "not paused", and a stage of a
--                    name that doesn't exist is nil, "nothing to pause": nothing is ever staged here (no real mod name
--                    is passed)
--   offThread(P)     the same natives off the game thread (inside main.lua's LoopAsync block): none touches a UObject,
--                    so the answers are the same as on the game thread
return function(X)
    local PA = {}
    local case, E, step, CORE = X.case, X.E, X.step, X.CORE
    local nS, nE, nT = CORE .. "_PauseStage", CORE .. "_PauseEnable", CORE .. "_PauseStatus"
    local nW = CORE .. "_PauseSwitch" -- core story 68: one mod's switch
    local function Sw(...) return _G[nW](...) end
    local function Sg(...) return _G[nS](...) end
    local function En(...) return _G[nE](...) end
    local function St(...) return _G[nT](...) end
    local function f(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
    local NONE = "SkelNoSuchMod" -- never a folder of the dev copy: a stage of it changes nothing
    local function nilReason(why) return E.ret("nil, \"" .. why .. "\"", function(r) return r.n == 2 and r[1] == nil and r[2] == why end) end
    local function badNames() return E.ret("nil, \"bad names: ...\"", function(r) return r.n == 2 and r[1] == nil and type(r[2]) == "string" and r[2]:find("^bad names: ") ~= nil end) end
    -- nil, "error: ..." holding text (the native's raised message, first line, as core.pause passes it on).
    local function errReason(text) return E.ret("nil, \"error: ...'" .. text .. "'...\"", function(r) return r.n == 2 and r[1] == nil and type(r[2]) == "string" and r[2]:find("^error: ") ~= nil and r[2]:find(text, 1, true) ~= nil end) end
    local notPaused = E.ret("\"false\", \"0\", \"\", \"none\"", function(r) return r.n == 4 and r[1] == "false" and r[2] == "0" and r[3] == "" and r[4] == "none" end)
    local function many(n) local t = {} for i = 1, n do t[i] = "M" .. i end return t end

    -- Argument checks of the three natives and their answers on the dev copy; P ends in "." (phase prefix).
    local function argCases(P, tag)
        local t = tag or ""
        case(P .. "pause-status", nT .. "() [dev copy]" .. t, f(St), notPaused)
        case(P .. "pause-enable", nE .. "() [not paused]" .. t, f(En), nilReason("not paused"))
        case(P .. "pause-stage", nS .. "(\"" .. NONE .. "\") [nothing on]" .. t, f(Sg, NONE), nilReason("nothing to pause"))
        for _, b in ipairs({ { "1", 1 }, { "nil", nil }, { "str", "x" }, { "table", {} }, { "true", true }, { "two", 1, 2 } }) do
            local args = b[1] == "nil" and function() return nil end or function() return table.unpack(b, 2, math.max(#b, 2)) end
            case(P .. "pause-status-" .. b[1], nT .. "(" .. b[1] .. ")" .. t, function() return St(args()) end, E.err(nT .. ": takes no arguments"))
            case(P .. "pause-enable-" .. b[1], nE .. "(" .. b[1] .. ")" .. t, function() return En(args()) end, E.err(nE .. ": takes no arguments"))
        end
        case(P .. "pause-stage-none", nS .. "()" .. t, f(Sg), E.err(nS .. ": expected 1 to 256 mod names, got 0"))
        case(P .. "pause-stage-257", nS .. "(<257 names>)" .. t, function() return Sg(table.unpack(many(257))) end, E.err(nS .. ": expected 1 to 256 mod names, got 257"))
        case(P .. "pause-stage-nil", nS .. "(nil)" .. t, f(Sg, nil), E.err(nS .. ": argument 1 must be a string, got nil"))
        case(P .. "pause-stage-int", nS .. "(1)" .. t, f(Sg, 1), E.err(nS .. ": argument 1 must be a string, got an integer"))
        case(P .. "pause-stage-table", nS .. "({\"" .. NONE .. "\"})" .. t, f(Sg, { NONE }), E.err(nS .. ": argument 1 must be a string, got a table"))
        case(P .. "pause-stage-second", nS .. "(\"" .. NONE .. "\", true)" .. t, f(Sg, NONE, true), E.err(nS .. ": argument 2 must be a string, got a boolean"))
        case(P .. "pause-stage-path", nS .. "(\"..\\\\x\")" .. t, f(Sg, "..\\x"), E.err(nS .. ": argument 1 is not a mod name: '..\\x'"))
        case(P .. "pause-stage-empty", nS .. "(\"\")" .. t, f(Sg, ""), E.err(nS .. ": argument 1 is not a mod name: ''"))
        case(P .. "pause-stage-digit", nS .. "(\"1Mod\")" .. t, f(Sg, "1Mod"), E.err(nS .. ": argument 1 is not a mod name: '1Mod'"))
        -- The native reads a string up to its first NUL byte (LuaMadeSimple hands C strings): "<NUL>A" is "", refused;
        -- core.pause refuses any NUL before the native (pause-wrap-nul).
        case(P .. "pause-stage-nul", nS .. "(\"<NUL>A\")" .. t, f(Sg, "\0A"), E.err(nS .. ": argument 1 is not a mod name: ''"))
        case(P .. "pause-stage-long", nS .. "(<65 bytes>)" .. t, f(Sg, ("a"):rep(65)), E.err(nS .. ": argument 1 is not a mod name: '" .. ("a"):rep(64) .. "...'"))
        case(P .. "pause-stage-stock", nS .. "(\"Keybinds\")" .. t, f(Sg, "Keybinds"), E.err(nS .. ": argument 1 (Keybinds) is a stock UE4SS mod"))
        case(P .. "pause-stage-core", nS .. "(\"" .. CORE:lower() .. "\")" .. t, f(Sg, CORE:lower()), E.err(nS .. ": argument 1 (" .. CORE:lower() .. ") is never paused"))
        case(P .. "pause-stage-mm", nS .. "(\"" .. NONE .. "\", \"ModManager\")" .. t, f(Sg, NONE, "ModManager"), E.err(nS .. ": argument 2 (ModManager) is never paused"))
        case(P .. "pause-stage-twice", nS .. "(\"" .. NONE .. "\", <lower case>)" .. t, f(Sg, NONE, NONE:lower()), E.err(nS .. ": argument 2 (" .. NONE:lower() .. ") is listed twice"))
    end

    -- Core story 68: <Core>_PauseSwitch(name, on)'s argument checks (a name that doesn't exist switches nothing).
    local function switchCases(P, tag)
        local t = tag or ""
        case(P .. "pause-switch", nW .. "(\"" .. NONE .. "\", false) [nothing on]" .. t, f(Sw, NONE, false), nilReason("nothing to switch"))
        case(P .. "pause-switch-on", nW .. "(\"" .. NONE .. "\", true) [nothing off]" .. t, f(Sw, NONE, true), nilReason("nothing to switch"))
        case(P .. "pause-switch-none", nW .. "()" .. t, f(Sw), E.err(nW .. ": expected 2 arguments (name, on), got 0"))
        case(P .. "pause-switch-one", nW .. "(\"" .. NONE .. "\")" .. t, f(Sw, NONE), E.err(nW .. ": expected 2 arguments (name, on), got 1"))
        case(P .. "pause-switch-three", nW .. "(\"" .. NONE .. "\", true, 1)" .. t, f(Sw, NONE, true, 1), E.err(nW .. ": expected 2 arguments (name, on), got 3"))
        case(P .. "pause-switch-nil", nW .. "(nil, true)" .. t, f(Sw, nil, true), E.err(nW .. ": argument 1 (name) must be a string, got nil"))
        case(P .. "pause-switch-int", nW .. "(1, true)" .. t, f(Sw, 1, true), E.err(nW .. ": argument 1 (name) must be a string, got an integer"))
        case(P .. "pause-switch-table", nW .. "({}, true)" .. t, f(Sw, {}, true), E.err(nW .. ": argument 1 (name) must be a string, got a table"))
        case(P .. "pause-switch-path", nW .. "(\"..\\\\x\", true)" .. t, f(Sw, "..\\x", true), E.err(nW .. ": argument 1 is not a mod name: '..\\x'"))
        case(P .. "pause-switch-empty", nW .. "(\"\", true)" .. t, f(Sw, "", true), E.err(nW .. ": argument 1 is not a mod name: ''"))
        case(P .. "pause-switch-digit", nW .. "(\"1Mod\", true)" .. t, f(Sw, "1Mod", true), E.err(nW .. ": argument 1 is not a mod name: '1Mod'"))
        case(P .. "pause-switch-nul", nW .. "(\"<NUL>A\", true)" .. t, f(Sw, "\0A", true), E.err(nW .. ": argument 1 is not a mod name: ''"))
        case(P .. "pause-switch-long", nW .. "(<65 bytes>, true)" .. t, f(Sw, ("a"):rep(65), true), E.err(nW .. ": argument 1 is not a mod name: '" .. ("a"):rep(64) .. "...'"))
        case(P .. "pause-switch-stock", nW .. "(\"Keybinds\", true)" .. t, f(Sw, "Keybinds", true), E.err(nW .. ": argument 1 (Keybinds) is a stock UE4SS mod"))
        case(P .. "pause-switch-core", nW .. "(\"" .. CORE:lower() .. "\", true)" .. t, f(Sw, CORE:lower(), true), E.err(nW .. ": argument 1 (" .. CORE:lower() .. ") is never switched"))
        case(P .. "pause-switch-mm", nW .. "(\"ModManager\", false)" .. t, f(Sw, "ModManager", false), E.err(nW .. ": argument 1 (ModManager) is never switched"))
        case(P .. "pause-switch-str", nW .. "(\"" .. NONE .. "\", \"x\")" .. t, f(Sw, NONE, "x"), E.err(nW .. ": argument 2 (on) must be a boolean, got a string"))
        case(P .. "pause-switch-nilon", nW .. "(\"" .. NONE .. "\", nil)" .. t, f(Sw, NONE, nil), E.err(nW .. ": argument 2 (on) must be a boolean, got nil"))
        case(P .. "pause-switch-numon", nW .. "(\"" .. NONE .. "\", 1)" .. t, f(Sw, NONE, 1), E.err(nW .. ": argument 2 (on) must be a boolean, got an integer"))
    end

    local function wrapperCases(P)
        local core = X.core()
        local pz = function() return core.pause end
        case(P .. "pause-has", "core.has(\"pause\")", function() return core.has("pause") end, E.ret("true", function(r) return r[1] == true end))
        -- core story 79: core.has knows pause.switch (HAND had lagged behind the api table)
        case(P .. "pause-has-switch", "core.has(\"pause.switch\")", function() return core.has("pause.switch") end, E.ret("true", function(r) return r[1] == true end))
        case(P .. "pause-wrap-status", "core.pause.status() [dev copy]", function() return pz().status() end,
            E.ret("{ paused = false, count = 0, mods = {}, staged = \"none\" }", function(r)
                local s = r[1]
                return r.n == 1 and type(s) == "table" and s.paused == false and s.count == 0 and type(s.mods) == "table" and #s.mods == 0 and s.staged == "none"
            end))
        case(P .. "pause-wrap-enable", "core.pause.enable() [not paused]", function() return pz().enable() end, nilReason("not paused"))
        case(P .. "pause-wrap-stage", "core.pause.stage({\"" .. NONE .. "\"}) [nothing on]", function() return pz().stage({ NONE }) end, nilReason("nothing to pause"))
        case(P .. "pause-wrap-str", "core.pause.stage(\"" .. NONE .. "\")", function() return pz().stage(NONE) end, badNames())
        case(P .. "pause-wrap-nil", "core.pause.stage()", function() return pz().stage() end, badNames())
        case(P .. "pause-wrap-empty", "core.pause.stage({})", function() return pz().stage({}) end, badNames())
        case(P .. "pause-wrap-257", "core.pause.stage(<257 names>)", function() return pz().stage(many(257)) end, badNames())
        case(P .. "pause-wrap-hole", "core.pause.stage({\"A\", nil, \"C\"})", function() return pz().stage({ "A", nil, "C" }) end, badNames())
        case(P .. "pause-wrap-path", "core.pause.stage({\"..\\\\x\"})", function() return pz().stage({ "..\\x" }) end, badNames())
        case(P .. "pause-wrap-nul", "core.pause.stage({\"A<NUL>\"})", function() return pz().stage({ "A\0" }) end, badNames())
        case(P .. "pause-wrap-twice", "core.pause.stage({\"A\", \"a\"})", function() return pz().stage({ "A", "a" }) end, badNames())
        -- core story 68: core.pause.switch(name, on) checks both arguments before the native
        local function badSw(why) return E.ret("nil, \"" .. why .. "...\"", function(r) return r.n == 2 and r[1] == nil and type(r[2]) == "string" and r[2]:find("^" .. why) ~= nil end) end
        case(P .. "pause-wrap-switch", "core.pause.switch(\"" .. NONE .. "\", false) [nothing on]", function() return pz().switch(NONE, false) end, nilReason("nothing to switch"))
        case(P .. "pause-wrap-switch-nil", "core.pause.switch()", function() return pz().switch() end, badSw("bad name: a string is needed, got nil"))
        case(P .. "pause-wrap-switch-tbl", "core.pause.switch({}, true)", function() return pz().switch({}, true) end, badSw("bad name: a string is needed, got table"))
        case(P .. "pause-wrap-switch-path", "core.pause.switch(\"..\\\\x\", true)", function() return pz().switch("..\\x", true) end, badSw("bad name: not a mod folder name"))
        case(P .. "pause-wrap-switch-nul", "core.pause.switch(\"A<NUL>\", true)", function() return pz().switch("A\0", true) end, badSw("bad name: not a mod folder name"))
        case(P .. "pause-wrap-switch-on", "core.pause.switch(\"" .. NONE .. "\", \"x\")", function() return pz().switch(NONE, "x") end, badSw("bad on: a boolean is needed"))
        case(P .. "pause-wrap-switch-noon", "core.pause.switch(\"" .. NONE .. "\")", function() return pz().switch(NONE) end, badSw("bad on: a boolean is needed"))
        case(P .. "pause-wrap-switch-stock", "core.pause.switch(\"Keybinds\", true)", function() return pz().switch("Keybinds", true) end,
            errReason(nW .. ": argument 1 (Keybinds) is a stock UE4SS mod"))
        case(P .. "pause-wrap-switch-core", "core.pause.switch(\"" .. CORE .. "\", true)", function() return pz().switch(CORE, true) end,
            errReason(nW .. ": argument 1 (" .. CORE .. ") is never switched"))
        case(P .. "pause-wrap-stock", "core.pause.stage({\"Keybinds\"})", function() return pz().stage({ "Keybinds" }) end,
            errReason(nS .. ": argument 1 (Keybinds) is a stock UE4SS mod"))
        case(P .. "pause-wrap-core", "core.pause.stage({\"" .. CORE .. "\"})", function() return pz().stage({ CORE }) end,
            errReason(nS .. ": argument 1 (" .. CORE .. ") is never paused"))
    end

    function PA.badInput(phase)
        local P = phase .. "."
        step(phase .. ": pause cases", function()
            argCases(P)
            switchCases(P)
            wrapperCases(P)
        end)
    end

    function PA.offThread(P)
        argCases(P .. "off-", " [off thread]")
        switchCases(P .. "off-", " [off thread]")
    end

    return PA
end
