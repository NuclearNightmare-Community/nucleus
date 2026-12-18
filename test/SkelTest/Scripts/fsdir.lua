-- <Core>SkelTest's folder listing part (core story 67: <Core>_ListDir, <Core>_Path and core.fs), loaded by main.lua with
-- dofile (main.lua is at Lua's 200-locals limit). Takes main.lua's helpers and returns:
--   badInput(phase)  the fs-* cases (bad-input, menu1 and match1): every argument check of both natives (kind and sub:
--                    count, type, closed set, name rule, not in the listing) is one clean error or "nil, reason", the good
--                    answers have the documented shape, and the core.fs wrappers check kind and sub before the natives.
--                    In menu1 it also lists the dev copy's Saved logs and crashes and prints what it found for check.ps1:
--                      FSPATH <kind> <path>                  the four paths
--                      FSENGINE saved=<native> engine=<GetProjectSavedDirectory> match=<bool>   the engine's own Saved dir
--                      FSLIST <kind> <sub|-> n=<count>
--                      FSROW <kind>|<sub|->|<name>|<dir|file>|<size>|<mtime>
--                    and checks each listed file's size by opening it (a log still being written may have grown).
--   offThread(P)     both natives off the game thread (inside main.lua's LoopAsync block): they touch no UObject, so the
--                    answers are the same as on the game thread
-- Desktop is never listed: ListDir("desktop") is an error.
return function(X)
    local FS = {}
    local case, E, step, CORE, say = X.case, X.E, X.step, X.CORE, X.say
    local nL, nP = CORE .. "_ListDir", CORE .. "_Path"
    local function L(...) return _G[nL](...) end
    local function Pt(...) return _G[nP](...) end
    local function f(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
    local GONE = "UECC-Windows-00000000000000000000000000000000_0000" -- a well-formed name no listing holds
    local function nilReason(why) return E.ret("nil, \"" .. why .. "\"", function(r) return r.n == 2 and r[1] == nil and r[2] == why end) end
    local function rowsOk(s)
        if type(s) ~= "string" then return false end
        local n = 0
        for line in s:gmatch("[^\n]+") do
            n = n + 1
            local k = line:match("^[^\t]+\t(%a+)\t%d+\t%d+$")
            if n > 64 or (k ~= "dir" and k ~= "file") then return false end
        end
        return true
    end
    local rows = E.ret("a string of at most 64 \"name<TAB>dir|file<TAB>size<TAB>mtime\" rows", function(r) return r.n == 1 and rowsOk(r[1]) end)
    local function absolute(what)
        return E.ret(what, function(r) return r.n == 1 and type(r[1]) == "string" and r[1]:match("^%a:\\") ~= nil end)
    end
    local function badKind() return E.ret("nil, \"bad kind: ...\"", function(r) return r.n == 2 and r[1] == nil and type(r[2]) == "string" and r[2]:find("^bad kind: ") ~= nil end) end
    local function badSub() return E.ret("nil, \"bad sub: ...\"", function(r) return r.n == 2 and r[1] == nil and type(r[2]) == "string" and r[2]:find("^bad sub: ") ~= nil end) end

    local function argCases(P, tag)
        local t = tag or ""
        local KIND = nL .. ": argument 1 is not a listable kind: '"
        local SUB = nL .. ": argument 2 is not a name from a listing: '"
        -- ListDir(kind [, sub])
        case(P .. "fs-list-logs", nL .. "(\"saved-logs\")" .. t, f(L, "saved-logs"), rows)
        case(P .. "fs-list-crashes", nL .. "(\"saved-crashes\")" .. t, f(L, "saved-crashes"), rows)
        case(P .. "fs-list-none", nL .. "()" .. t, f(L), E.err(nL .. ": expected 1 or 2 arguments (kind, sub), got 0"))
        case(P .. "fs-list-three", nL .. "(\"saved-logs\", \"a\", 1)" .. t, f(L, "saved-logs", "a", 1), E.err(nL .. ": expected 1 or 2 arguments (kind, sub), got 3"))
        case(P .. "fs-list-nil", nL .. "(nil)" .. t, f(L, nil), E.err(nL .. ": argument 1 (kind) must be a string, got nil"))
        case(P .. "fs-list-int", nL .. "(1)" .. t, f(L, 1), E.err(nL .. ": argument 1 (kind) must be a string, got an integer"))
        case(P .. "fs-list-table", nL .. "({})" .. t, f(L, {}), E.err(nL .. ": argument 1 (kind) must be a string, got a table"))
        case(P .. "fs-list-bool", nL .. "(true)" .. t, f(L, true), E.err(nL .. ": argument 1 (kind) must be a string, got a boolean"))
        case(P .. "fs-list-desktop", nL .. "(\"desktop\") [never listed]" .. t, f(L, "desktop"), E.err(KIND .. "desktop'"))
        case(P .. "fs-list-saved", nL .. "(\"saved\")" .. t, f(L, "saved"), E.err(KIND .. "saved'"))
        case(P .. "fs-list-unknown", nL .. "(\"x\")" .. t, f(L, "x"), E.err(KIND .. "x'"))
        case(P .. "fs-list-empty", nL .. "(\"\")" .. t, f(L, ""), E.err(KIND .. "'"))
        case(P .. "fs-list-case", nL .. "(\"Saved-Logs\")" .. t, f(L, "Saved-Logs"), E.err(KIND .. "Saved-Logs'"))
        case(P .. "fs-list-sub-nil", nL .. "(\"saved-crashes\", nil)" .. t, f(L, "saved-crashes", nil), E.err(nL .. ": argument 2 (sub) must be a string, got nil"))
        case(P .. "fs-list-sub-int", nL .. "(\"saved-crashes\", 1)" .. t, f(L, "saved-crashes", 1), E.err(nL .. ": argument 2 (sub) must be a string, got an integer"))
        case(P .. "fs-list-sub-table", nL .. "(\"saved-crashes\", {})" .. t, f(L, "saved-crashes", {}), E.err(nL .. ": argument 2 (sub) must be a string, got a table"))
        case(P .. "fs-list-sub-slash", nL .. "(\"saved-crashes\", \"a/b\")" .. t, f(L, "saved-crashes", "a/b"), E.err(SUB .. "a/b'"))
        case(P .. "fs-list-sub-back", nL .. "(\"saved-crashes\", \"a\\\\b\")" .. t, f(L, "saved-crashes", "a\\b"), E.err(SUB .. "a\\b'"))
        case(P .. "fs-list-sub-dotdot", nL .. "(\"saved-crashes\", \"..\")" .. t, f(L, "saved-crashes", ".."), E.err(SUB .. "..'"))
        case(P .. "fs-list-sub-dot", nL .. "(\"saved-crashes\", \".\")" .. t, f(L, "saved-crashes", "."), E.err(SUB .. ".'"))
        case(P .. "fs-list-sub-up", nL .. "(\"saved-crashes\", \"..\\\\Logs\")" .. t, f(L, "saved-crashes", "..\\Logs"), E.err(SUB .. "..\\Logs'"))
        case(P .. "fs-list-sub-drive", nL .. "(\"saved-crashes\", \"C:\")" .. t, f(L, "saved-crashes", "C:"), E.err(SUB .. "C:'"))
        case(P .. "fs-list-sub-abs", nL .. "(\"saved-crashes\", \"C:\\\\Windows\")" .. t, f(L, "saved-crashes", "C:\\Windows"), E.err(SUB .. "C:\\Windows'"))
        case(P .. "fs-list-sub-star", nL .. "(\"saved-crashes\", \"*\")" .. t, f(L, "saved-crashes", "*"), E.err(SUB .. "*'"))
        case(P .. "fs-list-sub-empty", nL .. "(\"saved-crashes\", \"\")" .. t, f(L, "saved-crashes", ""), E.err(SUB .. "'"))
        case(P .. "fs-list-sub-nul", nL .. "(\"saved-crashes\", \"<NUL>A\")" .. t, f(L, "saved-crashes", "\0A"), E.err(SUB .. "'"))
        case(P .. "fs-list-sub-long", nL .. "(\"saved-crashes\", <129 bytes>)" .. t, f(L, "saved-crashes", ("a"):rep(129)), E.err(SUB .. ("a"):rep(64) .. "...'"))
        case(P .. "fs-list-sub-absent", nL .. "(\"saved-crashes\", <a well-formed name no listing holds>)" .. t, f(L, "saved-crashes", GONE), nilReason("sub not in listing"))
        case(P .. "fs-list-sub-logs", nL .. "(\"saved-logs\", <a crash folder name>)" .. t, f(L, "saved-logs", GONE), nilReason("sub not in listing"))
        -- Path(kind)
        case(P .. "fs-path-saved", nP .. "(\"saved\")" .. t, f(Pt, "saved"), absolute("an absolute path ending in Saved"))
        case(P .. "fs-path-logs", nP .. "(\"saved-logs\")" .. t, f(Pt, "saved-logs"), absolute("an absolute path"))
        case(P .. "fs-path-crashes", nP .. "(\"saved-crashes\")" .. t, f(Pt, "saved-crashes"), absolute("an absolute path"))
        case(P .. "fs-path-desktop", nP .. "(\"desktop\")" .. t, f(Pt, "desktop"), absolute("an absolute path"))
        case(P .. "fs-path-none", nP .. "()" .. t, f(Pt), E.err(nP .. ": expected 1 argument (kind), got 0"))
        case(P .. "fs-path-two", nP .. "(\"saved\", \"x\")" .. t, f(Pt, "saved", "x"), E.err(nP .. ": expected 1 argument (kind), got 2"))
        case(P .. "fs-path-nil", nP .. "(nil)" .. t, f(Pt, nil), E.err(nP .. ": argument 1 (kind) must be a string, got nil"))
        case(P .. "fs-path-int", nP .. "(1)" .. t, f(Pt, 1), E.err(nP .. ": argument 1 (kind) must be a string, got an integer"))
        case(P .. "fs-path-table", nP .. "({})" .. t, f(Pt, {}), E.err(nP .. ": argument 1 (kind) must be a string, got a table"))
        case(P .. "fs-path-unknown", nP .. "(\"x\")" .. t, f(Pt, "x"), E.err(nP .. ": argument 1 is not a path kind: 'x'"))
        case(P .. "fs-path-empty", nP .. "(\"\")" .. t, f(Pt, ""), E.err(nP .. ": argument 1 is not a path kind: ''"))
        case(P .. "fs-path-case", nP .. "(\"Desktop\")" .. t, f(Pt, "Desktop"), E.err(nP .. ": argument 1 is not a path kind: 'Desktop'"))
        case(P .. "fs-path-path", nP .. "(\"C:\\\\\")" .. t, f(Pt, "C:\\"), E.err(nP .. ": argument 1 is not a path kind: 'C:\\'"))
    end

    local function wrapperCases(P)
        local core = X.core()
        local fz = function() return core.fs end
        case(P .. "fs-has", "core.has(\"fs\")", function() return core.has("fs") end, E.ret("true", function(r) return r[1] == true end))
        case(P .. "fs-wrap-logs", "core.fs.list(\"saved-logs\")", function() return fz().list("saved-logs") end,
            E.ret("a table of entries", function(r)
                local l = r[1]
                if r.n ~= 1 or type(l) ~= "table" or #l > 64 then return false end
                for _, e in ipairs(l) do
                    if type(e.name) ~= "string" or type(e.isDir) ~= "boolean" or math.type(e.size) ~= "integer" or math.type(e.mtime) ~= "integer" then return false end
                end
                return true
            end))
        case(P .. "fs-wrap-nokind", "core.fs.list()", function() return fz().list() end, badKind())
        case(P .. "fs-wrap-desktop", "core.fs.list(\"desktop\")", function() return fz().list("desktop") end, badKind())
        case(P .. "fs-wrap-num", "core.fs.list(5)", function() return fz().list(5) end, badKind())
        case(P .. "fs-wrap-sub-slash", "core.fs.list(\"saved-crashes\", \"a/b\")", function() return fz().list("saved-crashes", "a/b") end, badSub())
        case(P .. "fs-wrap-sub-dotdot", "core.fs.list(\"saved-crashes\", \"..\")", function() return fz().list("saved-crashes", "..") end, badSub())
        case(P .. "fs-wrap-sub-num", "core.fs.list(\"saved-crashes\", 5)", function() return fz().list("saved-crashes", 5) end, badSub())
        case(P .. "fs-wrap-sub-nul", "core.fs.list(\"saved-crashes\", \"A<NUL>\")", function() return fz().list("saved-crashes", "A\0") end, badSub())
        case(P .. "fs-wrap-sub-long", "core.fs.list(\"saved-crashes\", <129 bytes>)", function() return fz().list("saved-crashes", ("a"):rep(129)) end, badSub())
        case(P .. "fs-wrap-sub-absent", "core.fs.list(\"saved-crashes\", <not in the listing>)", function() return fz().list("saved-crashes", GONE) end, nilReason("sub not in listing"))
        case(P .. "fs-wrap-path", "core.fs.path(\"saved\")", function() return fz().path("saved") end, absolute("an absolute path"))
        case(P .. "fs-wrap-path-desktop", "core.fs.path(\"desktop\")", function() return fz().path("desktop") end, absolute("an absolute path"))
        case(P .. "fs-wrap-path-bad", "core.fs.path(\"x\")", function() return fz().path("x") end, badKind())
        case(P .. "fs-wrap-path-nil", "core.fs.path()", function() return fz().path() end, badKind())
    end

    -- Menu phase only: what the dev copy's Saved holds, printed for check.ps1 and cross-checked here.
    local function listing(phase)
        local core = X.core()
        local kinds = { "saved", "saved-logs", "saved-crashes", "desktop" }
        local paths = {}
        for _, k in ipairs(kinds) do
            local p, why = core.fs.path(k)
            paths[k] = p
            say("FSPATH %s %s", k, tostring(p or ("nil, " .. tostring(why))))
        end
        -- The engine's own Saved folder (KismetSystemLibrary:GetProjectSavedDirectory) is the native's.
        local okE, eng = pcall(function() return StaticFindObject("/Script/Engine.Default__KismetSystemLibrary"):GetProjectSavedDirectory():ToString() end)
        local function norm(s) return (tostring(s):gsub("/", "\\"):gsub("\\+$", ""):lower()) end
        say("FSENGINE saved=%s engine=%s match=%s", tostring(paths.saved), okE and tostring(eng) or ("error: " .. tostring(eng)), tostring(okE and paths.saved ~= nil and norm(paths.saved) == norm(eng)))
        local function rowsOf(kind, sub)
            local list, why = core.fs.list(kind, sub)
            if not list then say("FSLIST %s %s error=%s", kind, sub or "-", tostring(why)) return nil end
            say("FSLIST %s %s n=%d", kind, sub or "-", #list)
            local dir = paths[kind] and (paths[kind] .. (sub and ("\\" .. sub) or "")) or nil
            local sizeOk = true
            for _, e in ipairs(list) do
                say("FSROW %s|%s|%s|%s|%d|%d", kind, sub or "-", e.name, e.isDir and "dir" or "file", e.size, e.mtime)
                if dir and not e.isDir then
                    local fh = io.open(dir .. "\\" .. e.name, "rb")
                    local sz = fh and fh:seek("end") or nil
                    if fh then fh:close() end
                    -- A log still being written may have grown since the listing.
                    if sz == nil or sz < e.size then sizeOk = false; say("FSSIZE %s %s opened=%s listed=%d", kind, e.name, tostring(sz), e.size) end
                end
            end
            say("FSSIZES %s %s ok=%s", kind, sub or "-", tostring(sizeOk))
            return list
        end
        rowsOf("saved-logs")
        local crashes = rowsOf("saved-crashes")
        if crashes then
            for _, e in ipairs(crashes) do
                if e.isDir then rowsOf("saved-crashes", e.name) break end
            end
        end
    end

    function FS.badInput(phase)
        local P = phase .. "."
        step(phase .. ": fs cases", function()
            argCases(P)
            wrapperCases(P)
            if phase == "menu1" then listing(phase) end
        end)
    end

    function FS.offThread(P)
        argCases(P .. "off-", " [off thread]")
    end

    return FS
end
