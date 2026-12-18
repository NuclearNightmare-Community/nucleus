-- <Core>SkelTest's modswitch scenario (core story 68: core.pause.switch, one mod's switch apart from the global pause),
-- loaded by main.lua with dofile (main.lua is at Lua's 200-locals limit). VM only: seven game sessions in one run
-- (run.ps1 -Scenario modswitch -Target vm; the VM runner follows them with -RepeatUntilEnd), the session counted in
-- ms-session.txt next to this file. deploy.ps1 -Test -Scenario modswitch installs two fixture mods, both on:
-- <Core>SkelSwitchA (a Lua mod with enabled.txt and Content/Paks/<Core>SkelSwitchA_P.pak, a tiny pak made with repak) and
-- <Core>SkelSwitchB (a Lua mod with enabled.txt, no pak). Each session checks what the one before staged, then stages the
-- next change and closes the game (core's apply helper applies it after the exit; the runner starts the next session):
--   1  A is on                         -> switch(A, off)
--   2  A is off (pak .disabled, line 0, enabled.txt.disabled); no global pause -> switch(A, on)
--   3  A is on again                   -> pause.stage({ B })      (the global pause)
--   4  B is paused, paused.txt exists  -> a switch of B is refused; switch(A, off)   (while the global pause exists)
--   5  A is off, B still paused, paused.txt byte-identical to session 4's -> switch(A, on)
--   6  A is on, paused.txt byte-identical -> pause.enable()
--   7  B is on again, no paused.txt, A on, nothing staged -> END
-- The checks are MS* lines (check.ps1). The file states are read from disk with io.open (the game is closed between the
-- stage and the apply, so each session starts from the applied state).
return function(X)
    local MS = {}
    local check, say, step, CORE = X.check, X.say, X.step, X.CORE
    local scriptDir = X.scriptDir
    local A, B = CORE .. "SkelSwitchA", CORE .. "SkelSwitchB"
    local MODS = scriptDir .. "\\..\\.."
    local PAKS = scriptDir .. "\\..\\..\\..\\..\\..\\..\\Content\\Paks" -- Scripts, <Test>, Mods, ue4ss, Win64, Binaries, NuclearNightmare
    local DATA = scriptDir .. "\\..\\..\\..\\" .. CORE .. "Data"
    local SESSION = scriptDir .. "\\ms-session.txt"
    local SAVED = scriptDir .. "\\ms-record.txt"

    local function read(path) local f = io.open(path, "rb") if not f then return nil end local s = f:read("*a") f:close() return s end
    local function exists(path) local f = io.open(path, "rb") if f then f:close() return true end return false end
    local function write(path, s) local f = io.open(path, "wb") if f then f:write(s) f:close() return true end return false end
    local function line(name)
        local txt = read(MODS .. "\\mods.txt") or ""
        for l in txt:gmatch("[^\r\n]+") do
            local n, v = l:match("^%s*([%w_-]+)%s*:%s*(%d)")
            if n == name then return v end
        end
        return nil
    end
    -- the mod's files as { pak = "on"|"off"|"both"|"none", en = ..., line = "1"|"0"|nil }
    local function state(name, hasPak)
        local function two(path)
            local p, d = exists(path), exists(path .. ".disabled")
            if p and d then return "both" elseif p then return "on" elseif d then return "off" end
            return "none"
        end
        return { pak = hasPak and two(PAKS .. "\\" .. name .. "_P.pak") or "none", en = two(MODS .. "\\" .. name .. "\\enabled.txt"), line = line(name) }
    end
    local function describe(s) return string.format("pak=%s enabled=%s line=%s", s.pak, s.en, tostring(s.line)) end
    local function isOn(name, hasPak)
        local s = state(name, hasPak)
        return s.pak == (hasPak and "on" or "none") and s.en == "on" and s.line == "1", describe(s)
    end
    local function isOff(name, hasPak)
        local s = state(name, hasPak)
        return s.pak == (hasPak and "off" or "none") and s.en == "off" and s.line == "0", describe(s)
    end
    local function record() return read(DATA .. "\\paused.txt") end

    function MS.build()
        local n = tonumber((read(SESSION) or "1"):match("%d+")) or 1
        write(SESSION, tostring(n + 1))
        local core = X.core()
        local function T(id) return "MS" .. id .. " s" .. n .. " " end
        say("MODSWITCH session %d", n)
        X.waitWorld("ms" .. n, "NewMainMenu", 180)
        local function closeGame()
            step("ms" .. n .. ": close", function()
                local ok, why = core.apply.start()
                check(ok ~= nil, T("START") .. "core.apply.start() -> %s", tostring(ok ~= nil and "started" or why))
                return X.request("close"), 60, "close request"
            end)
        end
        local function stagedKind() local s = core.pause.status() return s and s.staged or "?" end

        if n == 1 then
            step("ms1: A on", function()
                local on, d = isOn(A, true)
                check(on, T("FIX") .. "A is on (%s)", d)
                local onB, dB = isOn(B, false)
                check(onB, T("FIXB") .. "B is on (%s)", dB)
                check(record() == nil, T("NOREC") .. "no paused.txt at the start")
                os.remove(SAVED)
            end)
            step("ms1: switch off", function()
                local r, why = core.pause.switch(A, false)
                check(r ~= nil and r.ops == 3, T("STAGE") .. "switch(A, off) stages 3 operations (the line, enabled.txt, the pak): %s", r and ("ops=" .. r.ops) or tostring(why))
                check(stagedKind() == "mod", T("STAGED") .. "status().staged is mod: %s", stagedKind())
                local r2, why2 = core.pause.switch(A, true)
                check(r2 == nil and why2 == "switch staged", T("TWICE") .. "a second switch while one is staged: switch staged (%s)", tostring(why2))
                local r3, why3 = core.pause.stage({ B })
                check(r3 == nil and why3 == "switch staged", T("PAUSEWHILE") .. "a global pause while a switch is staged: switch staged (%s)", tostring(why3))
            end)
            closeGame()
        elseif n == 2 then
            step("ms2: A off", function()
                local off, d = isOff(A, true)
                check(off, T("OFF") .. "A is off after the restart: pak .disabled, line 0, enabled.txt.disabled (%s)", d)
                check(record() == nil, T("NOREC") .. "no paused.txt: the switch is not the global pause")
                local s = core.pause.status()
                check(s ~= nil and s.paused == false and s.staged == "none", T("STATUS") .. "status: not paused, nothing staged")
                local r, why = core.pause.switch(A, false)
                check(r == nil and why == "nothing to switch", T("NOTHING") .. "switch(A, off) again: nothing to switch (%s)", tostring(why))
            end)
            step("ms2: switch on", function()
                local r, why = core.pause.switch(A, true)
                check(r ~= nil and r.ops == 3, T("STAGE") .. "switch(A, on) stages 3 operations: %s", r and ("ops=" .. r.ops) or tostring(why))
            end)
            closeGame()
        elseif n == 3 then
            step("ms3: A on", function()
                local on, d = isOn(A, true)
                check(on, T("BACK") .. "A is on again, the same names (%s)", d)
                check(record() == nil, T("NOREC") .. "still no paused.txt")
            end)
            step("ms3: global pause", function()
                local r, why = core.pause.stage({ B })
                check(r ~= nil and r.mods == 1, T("PAUSE") .. "pause.stage({ B }) stages the global pause: %s", r and ("mods=" .. r.mods) or tostring(why))
            end)
            closeGame()
        elseif n == 4 then
            step("ms4: B paused", function()
                local off, d = isOff(B, false)
                check(off, T("BPAUSED") .. "B is paused (line 0, enabled.txt.disabled): %s", d)
                local rec = record()
                check(rec ~= nil and rec:find(B, 1, true) ~= nil and not rec:find(A, 1, true), T("REC") .. "paused.txt lists B and not A")
                check(rec ~= nil and write(SAVED, rec), T("SAVE") .. "the record is saved for the next sessions")
                local on, dA = isOn(A, true)
                check(on, T("AON") .. "A is on (%s)", dA)
            end)
            step("ms4: switch while paused", function()
                local r, why = core.pause.switch(B, true)
                check(r == nil and type(why) == "string" and why:find("^error: "), T("INREC") .. "switch(B, on) of a mod the global pause lists: refused (%s)", tostring(why))
                check(stagedKind() == "none", T("NOTSTAGED") .. "nothing staged by the refusal: %s", stagedKind())
                local r2, why2 = core.pause.switch(A, false)
                check(r2 ~= nil and r2.ops == 3, T("STAGE") .. "switch(A, off) while the global pause exists: %s", r2 and ("ops=" .. r2.ops) or tostring(why2))
            end)
            closeGame()
        elseif n == 5 then
            step("ms5: A off under the pause", function()
                local off, d = isOff(A, true)
                check(off, T("OFF") .. "A is off, B still paused (%s)", d)
                local offB, dB = isOff(B, false)
                check(offB, T("BSTILL") .. "B is still paused (%s)", dB)
                check(record() ~= nil and record() == read(SAVED), T("RECSAME") .. "paused.txt is byte-identical to the saved record")
                local s = core.pause.status()
                check(s ~= nil and s.paused == true and s.count == 1 and s.mods[1] == B, T("STATUS") .. "status: paused, 1 mod (B)")
            end)
            step("ms5: switch on", function()
                local r, why = core.pause.switch(A, true)
                check(r ~= nil and r.ops == 3, T("STAGE") .. "switch(A, on) while the global pause exists: %s", r and ("ops=" .. r.ops) or tostring(why))
            end)
            closeGame()
        elseif n == 6 then
            step("ms6: A on under the pause", function()
                local on, d = isOn(A, true)
                check(on, T("BACK") .. "A is on again (%s)", d)
                check(record() ~= nil and record() == read(SAVED), T("RECSAME") .. "paused.txt is byte-identical to the saved record")
            end)
            step("ms6: enable", function()
                local r, why = core.pause.enable()
                check(r ~= nil and r.mods == 1, T("ENABLE") .. "pause.enable() stages ENABLE MODS: %s", r and ("mods=" .. r.mods) or tostring(why))
            end)
            closeGame()
        else
            step("ms7: all on", function()
                local on, d = isOn(A, true)
                check(on, T("AON") .. "A is on (%s)", d)
                local onB, dB = isOn(B, false)
                check(onB, T("BON") .. "B is on again after ENABLE MODS (%s)", dB)
                check(record() == nil, T("NOREC") .. "paused.txt is gone")
                check(stagedKind() == "none", T("NONE") .. "nothing staged: %s", stagedKind())
                os.remove(SAVED)
            end)
        end
    end

    return MS
end
