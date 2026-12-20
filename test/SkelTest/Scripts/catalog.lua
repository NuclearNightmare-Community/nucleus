-- <Core>SkelTest's catalog part (Mod Manager v2 story 2: <Core>_CatalogRefresh, <Core>_CatalogDownload, <Core>_CatalogPoll
-- and core.catalog), loaded by main.lua with dofile (main.lua is at Lua's 200-locals limit). Takes main.lua's helpers and
-- returns:
--   badInput(phase)  the cat-* cases: every native's argument checks (count, types, floats, ranges, the id normalizer,
--                    semver, sizes) and the core.catalog wrappers; at menu1 also the flow: a download before any refresh
--                    is "no verified catalog", one refresh started, a second start and a download while it runs are
--                    "busy", the job polled until done (the game thread keeps ticking: the largest gap between polls is
--                    logged and must stay under 1 s), and its outcome well-formed: a known code, a message, a payload
--                    that decodes with core's JSON reader and holds the detail lines (and on ok the source, base and
--                    verified index). Whatever the live catalog or the network answers is accepted if well-formed: no
--                    test depends on it. A download after it is "not in the catalog" (ok) or "no verified catalog".
--                    Mod Manager v2 story 5 (<Core>_CatalogStage, core.catalog.stage): the cat-stage-* argument cases
--                    (count, odd count, types, the normalizer, semver, sizes, an id twice) and the wrappers; at menu1 a
--                    stage before any refresh is "no verified index", one while the refresh runs "busy", and one after it
--                    of a pair no catalog has a job whose outcome is not-in-catalog (or "no verified index" when the
--                    refresh wasn't ok): nothing is ever staged in the dev copy.
--                    Mod Manager v2 story 6 (<Core>_CatalogUnstage, core.catalog.unstage): the cat-unstage-* argument
--                    cases and wrappers; at menu1 "no verified index" before the refresh, "busy" while it runs, and after
--                    it an unstage of an id no catalog has ends not-installed (core story 73; or "no verified index").
--                    Mod Manager v2 story 12 (<Core>_CatalogIcon, core.catalog.icon): the cat-icon-* argument cases (the
--                    cat-dl-* ones under the new name) and wrappers; at menu1 "no verified catalog" before the refresh and
--                    "busy" while it runs (an icon no catalog has, so never cached).
--   offThread(P)     the same natives off the game thread (inside main.lua's LoopAsync block): none touches a UObject,
--                    so argument errors and answers are the same as on the game thread
return function(X)
    local CAT = {}
    local case, E, step, check, say, CORE = X.case, X.E, X.step, X.check, X.say, X.CORE
    local nR, nD, nP = CORE .. "_CatalogRefresh", CORE .. "_CatalogDownload", CORE .. "_CatalogPoll"
    local nS, nU = CORE .. "_CatalogStage", CORE .. "_CatalogUnstage"
    local nI = CORE .. "_CatalogIcon"
    -- Catalogs-by-url story 3: the added-catalog natives.
    local nL, nPv, nA, nRm = CORE .. "_CatalogList", CORE .. "_CatalogPreview", CORE .. "_CatalogAccept", CORE .. "_CatalogRemove"
    local function Li(...) return _G[nL](...) end
    local function Pv(...) return _G[nPv](...) end
    local function Ac(...) return _G[nA](...) end
    local function Rm(...) return _G[nRm](...) end
    local function Ic(...) return _G[nI](...) end
    local function Un(...) return _G[nU](...) end
    local nIn = CORE .. "_CatalogInstalled" -- catalogs-by-url story 4
    local function In(...) return _G[nIn](...) end
    local function St(...) return _G[nS](...) end
    local function R(...) return _G[nR](...) end
    local function D(...) return _G[nD](...) end
    local function Pl(...) return _G[nP](...) end
    local function f(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
    local MAXJOB = (1 << 53) - 1
    local CODES = { ok = true, error = true, ["bad-signature"] = true, ["unknown-key"] = true, ["serial-rollback"] = true, ["schema-too-new"] = true,
        ["invalid-index"] = true, ["url-not-allowed"] = true }
    local function nilReason(why) return E.ret("nil, \"" .. why .. "\"", function(r) return r.n == 2 and r[1] == nil and r[2] == why end) end

    -- Argument checks of the three natives and the wrappers; P ends in "." (phase prefix).
    local function argCases(P, tag)
        local t = tag or ""
        -- Refresh takes no argument (the official catalog) or an added catalog's key id (catalogs-by-url story 3).
        local refreshWant = { ["1"] = ": argument 1 (id) must be a string, got an integer", nil_ = ": argument 1 (id) must be a string, got nil",
            str = ": argument 1 (id) must be 16 hex digits, got 'x'", table = ": argument 1 (id) must be a string, got a table", two = ": takes no argument or an id" }
        for _, b in ipairs({ { "1", 1 }, { "nil", nil }, { "str", "x" }, { "table", {} }, { "two", 1, 2 } }) do
            local args = b[1] == "nil" and function() return nil end or function() return table.unpack(b, 2, math.max(#b, 2)) end
            case(P .. "cat-refresh-" .. b[1], nR .. "(" .. b[1] .. ")" .. t, function() return R(args()) end, E.err(nR .. refreshWant[b[1] == "nil" and "nil_" or b[1]]))
        end
        case(P .. "cat-refresh-nothex", nR .. "(<16 characters, one not hex>)" .. t, f(R, "000000000000000g"), E.err(nR .. ": argument 1 (id) must be 16 hex digits, got '000000000000000g'"))
        case(P .. "cat-refresh-long", nR .. "(<1 MiB id>)" .. t, f(R, ("a"):rep(1 << 20)), E.err(nR .. ": argument 1 (id) must be 16 hex digits"))
        case(P .. "cat-refresh-unknown", nR .. "(\"0000000000000000\")" .. t, f(R, "0000000000000000"), nilReason("not added"))
        -- Catalogs-by-url story 3: List, Preview, Accept and Remove.
        case(P .. "cat-list-arg", nL .. "(1)" .. t, f(Li, 1), E.err(nL .. ": takes no arguments"))
        case(P .. "cat-list", nL .. "() [the official catalog first]" .. t, f(Li), E.ret("a JSON list whose first entry is the official catalog", function(r)
            return r.n == 1 and type(r[1]) == "string" and r[1]:sub(1, 1) == "[" and r[1]:find('"official":true', 1, true) ~= nil
        end))
        local pvArity = nPv .. ": expected 1 argument (url), got "
        case(P .. "cat-preview-none", nPv .. "()" .. t, f(Pv), E.err(pvArity .. "0"))
        case(P .. "cat-preview-two", nPv .. "(\"a\", \"b\")" .. t, f(Pv, "a", "b"), E.err(pvArity .. "2"))
        case(P .. "cat-preview-int", nPv .. "(1)" .. t, f(Pv, 1), E.err(nPv .. ": argument 1 (url) must be a string, got an integer"))
        case(P .. "cat-preview-nil", nPv .. "(nil)" .. t, f(Pv, nil), E.err(nPv .. ": argument 1 (url) must be a string, got nil"))
        case(P .. "cat-preview-table", nPv .. "({})" .. t, f(Pv, {}), E.err(nPv .. ": argument 1 (url) must be a string, got a table"))
        local function badUrl(id, what, url)
            case(P .. "cat-preview-" .. id, nPv .. "(" .. what .. ")" .. t, f(Pv, url), E.ret("nil, \"bad url: ...\" [before any fetch]", function(r)
                return r.n == 2 and r[1] == nil and type(r[2]) == "string" and r[2]:find("^bad url: ") ~= nil
            end))
        end
        badUrl("http", "\"http://example.com/\"", "http://example.com/")
        badUrl("empty", "\"\"", "")
        badUrl("nohost", "\"https:///x/\"", "https:///x/")
        badUrl("userinfo", "\"https://me@example.com/\"", "https://me@example.com/")
        badUrl("query", "\"https://example.com/?a=1\"", "https://example.com/?a=1")
        badUrl("fragment", "\"https://example.com/#a\"", "https://example.com/#a")
        badUrl("long", "<300-byte URL>", "https://example.com/" .. ("a"):rep(280) .. "/")
        badUrl("official", "the official catalog's URL", "https://nuclearnightmare-community.github.io/catalog/index.json")
        badUrl("huge", "<1 MiB URL>", "https://example.com/" .. ("a"):rep(1 << 20))
        local acArity = nA .. ": expected 1 argument (previewJob), got "
        case(P .. "cat-accept-none", nA .. "()" .. t, f(Ac), E.err(acArity .. "0"))
        case(P .. "cat-accept-two", nA .. "(1, 2)" .. t, f(Ac, 1, 2), E.err(acArity .. "2"))
        case(P .. "cat-accept-nil", nA .. "(nil)" .. t, f(Ac, nil), E.err(nA .. ": argument 1 (previewJob) must be an integer, got nil"))
        case(P .. "cat-accept-float", nA .. "(1.5)" .. t, f(Ac, 1.5), E.err(nA .. ": argument 1 (previewJob) must be an integer, got a float"))
        case(P .. "cat-accept-str", nA .. "(\"1\")" .. t, f(Ac, "1"), E.err(nA .. ": argument 1 (previewJob) must be an integer, got a string"))
        case(P .. "cat-accept-0", nA .. "(0)" .. t, f(Ac, 0), E.err(nA .. ": previewJob 0 is out of range (1.." .. MAXJOB .. ")"))
        case(P .. "cat-accept-neg", nA .. "(-1)" .. t, f(Ac, -1), E.err(nA .. ": previewJob -1 is out of range"))
        case(P .. "cat-accept-2^53", nA .. "(2^53)" .. t, f(Ac, 1 << 53), E.err(nA .. ": previewJob 9007199254740992 is out of range"))
        case(P .. "cat-accept-nopending", nA .. "(" .. MAXJOB .. ") [no preview was made]" .. t, f(Ac, MAXJOB), nilReason("no pending preview"))
        local rmArity = nRm .. ": expected 1 argument (id), got "
        case(P .. "cat-remove-none", nRm .. "()" .. t, f(Rm), E.err(rmArity .. "0"))
        case(P .. "cat-remove-two", nRm .. "(\"a\", \"b\")" .. t, f(Rm, "a", "b"), E.err(rmArity .. "2"))
        case(P .. "cat-remove-int", nRm .. "(1)" .. t, f(Rm, 1), E.err(nRm .. ": argument 1 (id) must be a string, got an integer"))
        case(P .. "cat-remove-nil", nRm .. "(nil)" .. t, f(Rm, nil), E.err(nRm .. ": argument 1 (id) must be a string, got nil"))
        case(P .. "cat-remove-short", nRm .. "(\"x\")" .. t, f(Rm, "x"), E.err(nRm .. ": argument 1 (id) must be 16 hex digits, got 'x'"))
        case(P .. "cat-remove-long", nRm .. "(<1 MiB id>)" .. t, f(Rm, ("a"):rep(1 << 20)), E.err(nRm .. ": argument 1 (id) must be 16 hex digits"))
        case(P .. "cat-remove-unknown", nRm .. "(\"0000000000000000\")" .. t, f(Rm, "0000000000000000"), nilReason("not added"))
        case(P .. "cat-remove-official", nRm .. "(<the official catalog's id>)" .. t, function()
            local text = Li()
            local id = type(text) == "string" and text:match('"id":"(%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x)","official":true') or "none"
            return Rm(id)
        end, nilReason("official"))
        local long = ("a"):rep(100) .. "." .. ("b"):rep(100)
        -- Download's argument checks, and (Mod Manager v2 story 12) Icon's: the same checks and texts under its name.
        local function idVersionCases(D, nD, k)
            case(P .. "cat-" .. k .. "-none", nD .. "()" .. t, f(D), E.err(nD .. ": expected 2 or 3 arguments (id, version[, catalog]), got 0"))
            case(P .. "cat-" .. k .. "-one", nD .. "(\"a.b\")" .. t, f(D, "a.b"), E.err(nD .. ": expected 2 or 3 arguments (id, version[, catalog]), got 1"))
            case(P .. "cat-" .. k .. "-three", nD .. "(\"a.b\", \"1.0.0\", 1)" .. t, f(D, "a.b", "1.0.0", 1), E.err(nD .. ": argument 3 (catalog) must be a string, got an integer"))
            case(P .. "cat-" .. k .. "-four", nD .. "(\"a.b\", \"1.0.0\", \"official\", 1)" .. t, f(D, "a.b", "1.0.0", "official", 1), E.err(nD .. ": expected 2 or 3 arguments (id, version[, catalog]), got 4"))
            case(P .. "cat-" .. k .. "-cat-bad", nD .. "(\"a.b\", \"1.0.0\", \"nope\")" .. t, f(D, "a.b", "1.0.0", "nope"), E.err(nD .. ": argument 3 (catalog) must be 'official' or 16 hex digits, got 'nope'"))
            case(P .. "cat-" .. k .. "-cat-huge", nD .. "(\"a.b\", \"1.0.0\", <1 MiB>)" .. t, f(D, "a.b", "1.0.0", ("a"):rep(1 << 20)), E.err(nD .. ": argument 3 (catalog) must be 'official' or 16 hex digits"))
            case(P .. "cat-" .. k .. "-cat-unknown", nD .. "(\"a.b\", \"1.0.0\", <a catalog never refreshed>)" .. t, f(D, "a.b", "1.0.0", "0000000000000000"), nilReason("catalog not refreshed"))
            case(P .. "cat-" .. k .. "-id-int", nD .. "(1, \"1.0.0\")" .. t, f(D, 1, "1.0.0"), E.err(nD .. ": argument 1 (id) must be a string, got an integer"))
            case(P .. "cat-" .. k .. "-id-nil", nD .. "(nil, \"1.0.0\")" .. t, f(D, nil, "1.0.0"), E.err(nD .. ": argument 1 (id) must be a string, got nil"))
            case(P .. "cat-" .. k .. "-id-table", nD .. "({}, \"1.0.0\")" .. t, f(D, {}, "1.0.0"), E.err(nD .. ": argument 1 (id) must be a string, got a table"))
            case(P .. "cat-" .. k .. "-ver-int", nD .. "(\"a.b\", 1)" .. t, f(D, "a.b", 1), E.err(nD .. ": argument 2 (version) must be a string, got an integer"))
            case(P .. "cat-" .. k .. "-ver-float", nD .. "(\"a.b\", 1.5)" .. t, f(D, "a.b", 1.5), E.err(nD .. ": argument 2 (version) must be a string, got a float"))
            case(P .. "cat-" .. k .. "-ver-bool", nD .. "(\"a.b\", true)" .. t, f(D, "a.b", true), E.err(nD .. ": argument 2 (version) must be a string, got a boolean"))
            case(P .. "cat-" .. k .. "-id-bare", nD .. "(\"nucleus\", \"1.0.0\")" .. t, f(D, "nucleus", "1.0.0"), E.err(nD .. ": argument 1 (id): an id needs a namespace"))
            case(P .. "cat-" .. k .. "-id-url", nD .. "(\"https://github.com/a.b\", \"1.0.0\")" .. t, f(D, "https://github.com/a.b", "1.0.0"), E.err(nD .. ": argument 1 (id): an id is not a URL"))
            case(P .. "cat-" .. k .. "-id-empty", nD .. "(\"\", \"1.0.0\")" .. t, f(D, "", "1.0.0"), E.err(nD .. ": argument 1 (id): an id must not be empty"))
            case(P .. "cat-" .. k .. "-id-201", nD .. "(<201-byte id>)" .. t, f(D, long, "1.0.0"), E.err(nD .. ": argument 1 (id): an id must be at most 200 bytes"))
            case(P .. "cat-" .. k .. "-id-huge", nD .. "(<1 MiB id>)" .. t, f(D, ("a"):rep(1 << 20), "1.0.0"), E.err(nD .. ": argument 1 (id): an id must be at most 200 bytes"))
            case(P .. "cat-" .. k .. "-ver-semver", nD .. "(\"a.b\", \"1.0\")" .. t, f(D, "a.b", "1.0"), E.err(nD .. ": argument 2 (version) is not semver: '1.0'"))
            case(P .. "cat-" .. k .. "-ver-empty", nD .. "(\"a.b\", \"\")" .. t, f(D, "a.b", ""), E.err(nD .. ": argument 2 (version) is not semver: ''"))
            case(P .. "cat-" .. k .. "-ver-lead0", nD .. "(\"a.b\", \"01.0.0\")" .. t, f(D, "a.b", "01.0.0"), E.err(nD .. ": argument 2 (version) is not semver"))
            case(P .. "cat-" .. k .. "-ver-ctrl", nD .. "(\"a.b\", \"1.0.0\\1\")" .. t, f(D, "a.b", "1.0.0\1"), E.err(nD .. ": argument 2 (version) is not semver: '1.0.0?'"))
            case(P .. "cat-" .. k .. "-ver-129", nD .. "(\"a.b\", <129 bytes>)" .. t, f(D, "a.b", "1.0.0-" .. ("x"):rep(123)), E.err(nD .. ": argument 2 (version) must be at most 128 bytes, got 129"))
        end
        idVersionCases(D, nD, "dl")
        idVersionCases(Ic, nI, "icon")
        case(P .. "cat-poll-none", nP .. "()" .. t, f(Pl), E.err(nP .. ": expected 1 argument (job), got 0"))
        case(P .. "cat-poll-two", nP .. "(1, 2)" .. t, f(Pl, 1, 2), E.err(nP .. ": expected 1 argument (job), got 2"))
        case(P .. "cat-poll-nil", nP .. "(nil)" .. t, f(Pl, nil), E.err(nP .. ": argument 1 (job) must be an integer, got nil"))
        case(P .. "cat-poll-float", nP .. "(1.5)" .. t, f(Pl, 1.5), E.err(nP .. ": argument 1 (job) must be an integer, got a float"))
        case(P .. "cat-poll-1.0", nP .. "(1.0)" .. t, f(Pl, 1.0), E.err(nP .. ": argument 1 (job) must be an integer, got a float"))
        case(P .. "cat-poll-numstr", nP .. "(\"1\")" .. t, f(Pl, "1"), E.err(nP .. ": argument 1 (job) must be an integer, got a string"))
        case(P .. "cat-poll-0", nP .. "(0)" .. t, f(Pl, 0), E.err(nP .. ": job 0 is out of range (1.." .. MAXJOB .. ")"))
        case(P .. "cat-poll--1", nP .. "(-1)" .. t, f(Pl, -1), E.err(nP .. ": job -1 is out of range"))
        case(P .. "cat-poll-2^53", nP .. "(2^53)" .. t, f(Pl, 1 << 53), E.err(nP .. ": job 9007199254740992 is out of range"))
        case(P .. "cat-poll-minint", nP .. "(math.mininteger)" .. t, f(Pl, math.mininteger), E.err(nP .. ": job " .. math.mininteger .. " is out of range"))
        case(P .. "cat-poll-max", nP .. "(2^53-1) [never issued]" .. t, f(Pl, MAXJOB), nilReason("unknown job"))
        -- Mod Manager v2 story 5 (triples since catalogs-by-url story 4): <Core>_CatalogStage(id1, v1, c1, ..., idN, vN, cN), N 1..16.
        local cnt = nS .. ": expected 1 to 16 (id, version, catalog) triples (3 to 48 arguments), got "
        local O = "official"
        case(P .. "cat-stage-none", nS .. "()" .. t, f(St), E.err(cnt .. "0"))
        case(P .. "cat-stage-one", nS .. "(\"a.b\")" .. t, f(St, "a.b"), E.err(cnt .. "1"))
        case(P .. "cat-stage-two", nS .. "(\"a.b\", \"1.0.0\")" .. t, f(St, "a.b", "1.0.0"), E.err(cnt .. "2"))
        case(P .. "cat-stage-odd", nS .. "(\"a.b\", \"1.0.0\", \"official\", \"c.d\")" .. t, f(St, "a.b", "1.0.0", O, "c.d"), E.err(nS .. ": expected (id, version, catalog) triples, got 4 arguments"))
        local many = {}
        for i = 1, 17 do many[#many + 1] = "o.m" .. i; many[#many + 1] = "1.0.0"; many[#many + 1] = O end
        case(P .. "cat-stage-17", nS .. "(<17 triples>)" .. t, function() return St(table.unpack(many, 1, 51)) end, E.err(cnt .. "51"))
        case(P .. "cat-stage-49", nS .. "(<49 arguments>)" .. t, function() return St(table.unpack(many, 1, 49)) end, E.err(cnt .. "49"))
        case(P .. "cat-stage-id-int", nS .. "(1, \"1.0.0\", \"official\")" .. t, f(St, 1, "1.0.0", O), E.err(nS .. ": argument 1 (id) must be a string, got an integer"))
        case(P .. "cat-stage-ver-nil", nS .. "(\"a.b\", nil, \"official\")" .. t, f(St, "a.b", nil, O), E.err(nS .. ": argument 2 (version) must be a string, got nil"))
        case(P .. "cat-stage-id3-table", nS .. "(\"a.b\", \"1.0.0\", \"official\", {}, \"1.0.0\", \"official\")" .. t, f(St, "a.b", "1.0.0", O, {}, "1.0.0", O),
            E.err(nS .. ": argument 4 (id) must be a string, got a table"))
        case(P .. "cat-stage-ver4-float", nS .. "(\"a.b\", \"1.0.0\", \"official\", \"c.d\", 1.5, \"official\")" .. t, f(St, "a.b", "1.0.0", O, "c.d", 1.5, O),
            E.err(nS .. ": argument 5 (version) must be a string, got a float"))
        case(P .. "cat-stage-ver-bool", nS .. "(\"a.b\", true, \"official\")" .. t, f(St, "a.b", true, O), E.err(nS .. ": argument 2 (version) must be a string, got a boolean"))
        case(P .. "cat-stage-id-bare", nS .. "(\"nucleus\", \"1.0.0\", \"official\")" .. t, f(St, "nucleus", "1.0.0", O), E.err(nS .. ": argument 1 (id): an id needs a namespace"))
        case(P .. "cat-stage-id-empty", nS .. "(\"\", \"1.0.0\", \"official\")" .. t, f(St, "", "1.0.0", O), E.err(nS .. ": argument 1 (id): an id must not be empty"))
        case(P .. "cat-stage-id-201", nS .. "(<201-byte id>)" .. t, f(St, long, "1.0.0", O), E.err(nS .. ": argument 1 (id): an id must be at most 200 bytes"))
        case(P .. "cat-stage-id-huge", nS .. "(<1 MiB id>)" .. t, f(St, ("a"):rep(1 << 20), "1.0.0", O), E.err(nS .. ": argument 1 (id): an id must be at most 200 bytes"))
        case(P .. "cat-stage-ver-semver", nS .. "(\"a.b\", \"1.0\", \"official\")" .. t, f(St, "a.b", "1.0", O), E.err(nS .. ": argument 2 (version) is not semver: '1.0'"))
        case(P .. "cat-stage-ver2-semver", nS .. "(\"a.b\", \"1.0.0\", \"official\", \"c.d\", \"x\", \"official\")" .. t, f(St, "a.b", "1.0.0", O, "c.d", "x", O),
            E.err(nS .. ": argument 5 (version) is not semver: 'x'"))
        case(P .. "cat-stage-ver-129", nS .. "(\"a.b\", <129 bytes>, \"official\")" .. t, f(St, "a.b", "1.0.0-" .. ("x"):rep(123), O), E.err(nS .. ": argument 2 (version) must be at most 128 bytes, got 129"))
        case(P .. "cat-stage-ver-ctrl", nS .. "(\"a.b\", \"1.0.0\\1\", \"official\")" .. t, f(St, "a.b", "1.0.0\1", O), E.err(nS .. ": argument 2 (version) is not semver: '1.0.0?'"))
        case(P .. "cat-stage-dup", nS .. "(\"a.b\", \"1.0.0\", \"official\", \"A.B\", \"2.0.0\", \"official\")" .. t, f(St, "a.b", "1.0.0", O, "A.B", "2.0.0", O),
            E.err(nS .. ": argument 4 (id): a.b is listed twice"))
        -- Catalogs-by-url story 4: the third argument of each pair.
        case(P .. "cat-stage-cat-int", nS .. "(\"a.b\", \"1.0.0\", 5)" .. t, f(St, "a.b", "1.0.0", 5), E.err(nS .. ": argument 3 (catalog) must be a string, got an integer"))
        case(P .. "cat-stage-cat-nil", nS .. "(\"a.b\", \"1.0.0\", nil)" .. t, f(St, "a.b", "1.0.0", nil), E.err(nS .. ": argument 3 (catalog) must be a string, got nil"))
        case(P .. "cat-stage-cat-bad", nS .. "(\"a.b\", \"1.0.0\", \"nope\")" .. t, f(St, "a.b", "1.0.0", "nope"), E.err(nS .. ": argument 3 (catalog) must be 'official' or 16 hex digits, got 'nope'"))
        case(P .. "cat-stage-cat-2nd", nS .. "(<two pairs, the second's catalog bad>)" .. t, f(St, "a.b", "1.0.0", O, "c.d", "1.0.0", "x"), E.err(nS .. ": argument 6 (catalog) must be 'official' or 16 hex digits, got 'x'"))
        case(P .. "cat-stage-cat-huge", nS .. "(\"a.b\", \"1.0.0\", <1 MiB>)" .. t, f(St, "a.b", "1.0.0", ("a"):rep(1 << 20)), E.err(nS .. ": argument 3 (catalog) must be 'official' or 16 hex digits"))
        case(P .. "cat-stage-cat-unknown", nS .. "(\"a.b\", \"1.0.0\", <a catalog never refreshed>)" .. t, f(St, "a.b", "1.0.0", "0000000000000000"), nilReason("catalog not refreshed"))
        case(P .. "cat-stage-not-official", nS .. "(<core's id>, \"1.0.0\", <an added catalog>)" .. t, f(St, "nuclearnightmare-community." .. CORE:lower(), "1.0.0", "0000000000000000"),
            E.ret("nil, \"not-official: ...\"", function(r) return r.n == 2 and r[1] == nil and type(r[2]) == "string" and r[2]:find("^not%-official: ") ~= nil end))
        -- Catalogs-by-url story 4: Download, Icon and Unstage take an optional catalog; Installed takes none.
        case(P .. "cat-unstage-wrong-source", nU .. "(<core's id>, \"0.0.1\", <another catalog>) [installed from the official catalog]" .. t,
            f(Un, "nuclearnightmare-community." .. CORE:lower(), "0.0.1", "0000000000000000"),
            E.ret("nil, \"wrong-source: ...\"", function(r) return r.n == 2 and r[1] == nil and type(r[2]) == "string" and r[2]:find("^wrong%-source: ") ~= nil end))
        case(P .. "cat-installed-arg", nIn .. "(1)" .. t, f(In, 1), E.err(nIn .. ": takes no arguments"))
        case(P .. "cat-installed", nIn .. "() [core is installed, from the official catalog]" .. t, f(In), E.ret("a JSON list with core, official, no record", function(r)
            return r.n == 1 and type(r[1]) == "string" and r[1]:sub(1, 1) == "[" and r[1]:find('"catalog":"official"', 1, true) ~= nil and r[1]:find('"state":"official"', 1, true) ~= nil
        end))
        -- Mod Manager v2 story 6: <Core>_CatalogUnstage(id, version), the checks of one Stage pair, exactly 2 arguments.
        local cntU = nU .. ": expected 2 or 3 arguments (id, version[, catalog]), got "
        case(P .. "cat-unstage-none", nU .. "()" .. t, f(Un), E.err(cntU .. "0"))
        case(P .. "cat-unstage-one", nU .. "(\"a.b\")" .. t, f(Un, "a.b"), E.err(cntU .. "1"))
        case(P .. "cat-unstage-three", nU .. "(\"a.b\", \"1.0.0\", \"c.d\")" .. t, f(Un, "a.b", "1.0.0", "c.d"), E.err(nU .. ": argument 3 (catalog) must be 'official' or 16 hex digits, got 'c.d'"))
        case(P .. "cat-unstage-four", nU .. "(\"a.b\", \"1.0.0\", \"official\", 1)" .. t, f(Un, "a.b", "1.0.0", "official", 1), E.err(cntU .. "4"))
        case(P .. "cat-unstage-cat-int", nU .. "(\"a.b\", \"1.0.0\", 5)" .. t, f(Un, "a.b", "1.0.0", 5), E.err(nU .. ": argument 3 (catalog) must be a string, got an integer"))
        case(P .. "cat-unstage-id-int", nU .. "(1, \"1.0.0\")" .. t, f(Un, 1, "1.0.0"), E.err(nU .. ": argument 1 (id) must be a string, got an integer"))
        case(P .. "cat-unstage-id-nil", nU .. "(nil, \"1.0.0\")" .. t, f(Un, nil, "1.0.0"), E.err(nU .. ": argument 1 (id) must be a string, got nil"))
        case(P .. "cat-unstage-id-table", nU .. "({}, \"1.0.0\")" .. t, f(Un, {}, "1.0.0"), E.err(nU .. ": argument 1 (id) must be a string, got a table"))
        case(P .. "cat-unstage-ver-float", nU .. "(\"a.b\", 1.5)" .. t, f(Un, "a.b", 1.5), E.err(nU .. ": argument 2 (version) must be a string, got a float"))
        case(P .. "cat-unstage-ver-bool", nU .. "(\"a.b\", true)" .. t, f(Un, "a.b", true), E.err(nU .. ": argument 2 (version) must be a string, got a boolean"))
        case(P .. "cat-unstage-id-bare", nU .. "(\"nucleus\", \"1.0.0\")" .. t, f(Un, "nucleus", "1.0.0"), E.err(nU .. ": argument 1 (id): an id needs a namespace"))
        case(P .. "cat-unstage-id-empty", nU .. "(\"\", \"1.0.0\")" .. t, f(Un, "", "1.0.0"), E.err(nU .. ": argument 1 (id): an id must not be empty"))
        case(P .. "cat-unstage-id-201", nU .. "(<201-byte id>)" .. t, f(Un, long, "1.0.0"), E.err(nU .. ": argument 1 (id): an id must be at most 200 bytes"))
        case(P .. "cat-unstage-id-huge", nU .. "(<1 MiB id>)" .. t, f(Un, ("a"):rep(1 << 20), "1.0.0"), E.err(nU .. ": argument 1 (id): an id must be at most 200 bytes"))
        case(P .. "cat-unstage-ver-semver", nU .. "(\"a.b\", \"1.0\")" .. t, f(Un, "a.b", "1.0"), E.err(nU .. ": argument 2 (version) is not semver: '1.0'"))
        case(P .. "cat-unstage-ver-empty", nU .. "(\"a.b\", \"\")" .. t, f(Un, "a.b", ""), E.err(nU .. ": argument 2 (version) is not semver: ''"))
        case(P .. "cat-unstage-ver-129", nU .. "(\"a.b\", <129 bytes>)" .. t, f(Un, "a.b", "1.0.0-" .. ("x"):rep(123)), E.err(nU .. ": argument 2 (version) must be at most 128 bytes, got 129"))
        case(P .. "cat-unstage-ver-ctrl", nU .. "(\"a.b\", \"1.0.0\\1\")" .. t, f(Un, "a.b", "1.0.0\1"), E.err(nU .. ": argument 2 (version) is not semver: '1.0.0?'"))
    end

    local function wrapperCases(P)
        local core = X.core()
        case(P .. "cat-has", "core.has(\"catalog\")", function() return core.has("catalog") end, E.ret("true", function(r) return r[1] == true end))
        case(P .. "cat-wrap-poll-float", "core.catalog.poll(1.5)", function() return core.catalog.poll(1.5) end, nilReason("bad job"))
        case(P .. "cat-wrap-poll-max", "core.catalog.poll(2^53-1)", function() return core.catalog.poll(MAXJOB) end, nilReason("unknown job"))
        case(P .. "cat-wrap-dl-nul", "core.catalog.download(\"a.b\\0x\", \"1.0.0\")", function() return core.catalog.download("a.b\0x", "1.0.0") end,
            nilReason("bad arguments: id must not contain a NUL byte"))
        case(P .. "cat-wrap-dl-bare", "core.catalog.download(\"nucleus\", \"1.0.0\")", function() return core.catalog.download("nucleus", "1.0.0") end,
            E.ret("nil, \"error: ... an id needs a namespace ...\"", function(r) return r[1] == nil and type(r[2]) == "string" and r[2]:find("an id needs a namespace", 1, true) ~= nil end))
        -- Mod Manager v2 story 12: core.catalog.icon checks its arguments as download does.
        case(P .. "cat-has-icon", "core.has(\"catalog.icon\")", function() return core.has("catalog.icon") end, E.ret("true", function(r) return r[1] == true end))
        case(P .. "cat-wrap-icon-nul", "core.catalog.icon(\"a.b\\0x\", \"1.0.0\")", function() return core.catalog.icon("a.b\0x", "1.0.0") end,
            nilReason("bad arguments: id must not contain a NUL byte"))
        case(P .. "cat-wrap-icon-bare", "core.catalog.icon(\"nucleus\", \"1.0.0\")", function() return core.catalog.icon("nucleus", "1.0.0") end,
            E.ret("nil, \"error: ... an id needs a namespace ...\"", function(r) return r[1] == nil and type(r[2]) == "string" and r[2]:find("an id needs a namespace", 1, true) ~= nil end))
        -- Catalogs-by-url story 3: the wrappers check before any native call, and list reads the official catalog first.
        case(P .. "cat-has-list", "core.has(\"catalog.list\")", function() return core.has("catalog.list") end, E.ret("true", function(r) return r[1] == true end))
        case(P .. "cat-wrap-list", "core.catalog.list()", function() return core.catalog.list() end, E.ret("a list with the official catalog first", function(r)
            local l = r[1]
            return type(l) == "table" and type(l[1]) == "table" and l[1].official == true and type(l[1].id) == "string" and #l[1].id == 16 and l[1].accepted == nil
        end))
        case(P .. "cat-wrap-preview-num", "core.catalog.preview(5)", function() return core.catalog.preview(5) end, nilReason("bad arguments: url must be a string"))
        case(P .. "cat-wrap-preview-nul", "core.catalog.preview(\"https://a.b/\\0\")", function() return core.catalog.preview("https://a.b/\0") end,
            nilReason("bad arguments: url must not contain a NUL byte"))
        case(P .. "cat-wrap-preview-http", "core.catalog.preview(\"http://a.b/\")", function() return core.catalog.preview("http://a.b/") end,
            E.ret("nil, \"bad url: ...\"", function(r) return r[1] == nil and type(r[2]) == "string" and r[2]:find("^bad url: ") ~= nil end))
        case(P .. "cat-wrap-accept-float", "core.catalog.accept(1.5)", function() return core.catalog.accept(1.5) end, nilReason("bad arguments: previewJob must be a job number"))
        case(P .. "cat-wrap-accept-nopending", "core.catalog.accept(2^53-1)", function() return core.catalog.accept(MAXJOB) end, nilReason("no pending preview"))
        case(P .. "cat-wrap-remove-short", "core.catalog.remove(\"zz\")", function() return core.catalog.remove("zz") end, nilReason("bad arguments: id must be 16 hex digits"))
        case(P .. "cat-wrap-refresh-short", "core.catalog.refresh(\"zz\")", function() return core.catalog.refresh("zz") end, nilReason("bad arguments: id must be 16 hex digits"))
        case(P .. "cat-wrap-refresh-unknown", "core.catalog.refresh(\"0000000000000000\")", function() return core.catalog.refresh("0000000000000000") end, nilReason("not added"))
        -- Mod Manager v2 story 5: core.catalog.stage checks its list before any native call.
        case(P .. "cat-wrap-stage-empty", "core.catalog.stage({})", function() return core.catalog.stage({}) end, nilReason("bad arguments: list must not be empty"))
        case(P .. "cat-wrap-stage-str", "core.catalog.stage(\"a.b\")", function() return core.catalog.stage("a.b") end,
            nilReason("bad arguments: list must be a table of { id, version }"))
        case(P .. "cat-wrap-stage-nul", "core.catalog.stage({ { id = \"a.b\\0\", version = \"1.0.0\" } })",
            function() return core.catalog.stage({ { id = "a.b\0", version = "1.0.0" } }) end, nilReason("bad arguments: entry 1's id must not contain a NUL byte"))
        case(P .. "cat-wrap-stage-dup", "core.catalog.stage({ a.b, A.B })", function() return core.catalog.stage({ { id = "a.b", version = "1.0.0" }, { id = "A.B", version = "1.0.0" } }) end,
            E.ret("nil, \"error: ... listed twice\"", function(r) return r[1] == nil and type(r[2]) == "string" and r[2]:find("is listed twice", 1, true) ~= nil end))
        -- Catalogs-by-url story 4: the catalog argument, installed and resolve.
        case(P .. "cat-has-installed", "core.has(\"catalog.installed\")", function() return core.has("catalog.installed") end, E.ret("true", function(r) return r[1] == true end))
        case(P .. "cat-wrap-installed", "core.catalog.installed()", function() return core.catalog.installed() end, E.ret("a list with core, official", function(r)
            local l = r[1]
            if type(l) ~= "table" then return false end
            for _, row in ipairs(l) do if row.catalog == "official" and row.state == "official" and row.updates == true and type(row.id) == "string" then return true end end
            return false
        end))
        case(P .. "cat-wrap-dl-cat", "core.catalog.download(\"a.b\", \"1.0.0\", \"nope\")", function() return core.catalog.download("a.b", "1.0.0", "nope") end,
            nilReason("bad arguments: catalog must be 'official' or an added catalog's 16 hex digit id"))
        case(P .. "cat-wrap-stage-cat", "core.catalog.stage({ { ..., catalog = 5 } })", function() return core.catalog.stage({ { id = "a.b", version = "1.0.0", catalog = 5 } }) end,
            nilReason("bad arguments: entry 1's catalog must be 'official' or an added catalog's 16 hex digit id"))
        case(P .. "cat-wrap-unstage-cat", "core.catalog.unstage(\"a.b\", \"1.0.0\", {})", function() return core.catalog.unstage("a.b", "1.0.0", {}) end,
            nilReason("bad arguments: catalog must be 'official' or an added catalog's 16 hex digit id"))
        case(P .. "cat-wrap-resolve-bad", "core.catalog.resolve(1, {}, {})", function() return core.catalog.resolve(1, {}, {}) end,
            E.ret("nil, \"bad arguments\"", function(r) return r[1] == nil and r[2] == "bad arguments" end))
        -- Catalogs-by-url story 6: lobbyLookup (pure Lua over list()) refuses bad input and never raises.
        local function lookupBad(name, shown, fn, why)
            case(P .. "cat-lobby-" .. name, "core.catalog.lobbyLookup(" .. shown .. ")", fn, E.ret("nil, \"bad arguments: " .. why .. "...\"",
                function(r) return r[1] == nil and type(r[2]) == "string" and r[2]:sub(1, 15 + #why) == "bad arguments: " .. why end))
        end
        case(P .. "cat-has-lobby", "core.has(\"catalog.lobbyLookup\")", function() return core.has("catalog.lobbyLookup") end, E.ret("true", function(r) return r[1] == true end))
        lookupBad("str", "\"x\"", function() return core.catalog.lobbyLookup("x") end, "entries must be a table")
        lookupBad("nil", "nil", function() return core.catalog.lobbyLookup(nil) end, "entries must be a table")
        lookupBad("entry", "{ \"a.b\" }", function() return core.catalog.lobbyLookup({ "a.b" }) end, "entry 1 must be a table")
        lookupBad("id", "{ { version = \"1.0.0\" } }", function() return core.catalog.lobbyLookup({ { version = "1.0.0" } }) end, "entry 1: id must be a string")
        lookupBad("version", "{ { id = \"a.b\", version = 5 } }", function() return core.catalog.lobbyLookup({ { id = "a.b", version = 5 } }) end, "entry 1: version must be a string")
        lookupBad("tag", "{ { ..., catalog = \"abc\" } }", function() return core.catalog.lobbyLookup({ { id = "a.b", version = "1.0.0", catalog = "abc" } }) end, "entry 1: catalog must be")
        lookupBad("lower", "{ { ..., catalog = <lower-case key id> } }",
            function() return core.catalog.lobbyLookup({ { id = "a.b", version = "1.0.0", catalog = "fcb058d4cea6b37e" } }) end, "entry 1: catalog must be")
        lookupBad("states", "{}, \"ok\"", function() return core.catalog.lobbyLookup({}, "ok") end, "states must be a table or nil")
        lookupBad("many", "33 entries", function()
            local l = {}
            for i = 1, 33 do l[i] = { id = "a.b" .. i, version = "1.0.0" } end
            return core.catalog.lobbyLookup(l)
        end, "more than 32 entries")
        lookupBad("sparse", "{ [2] = { ... } }", function() return core.catalog.lobbyLookup({ [2] = { id = "a.b", version = "1.0.0" } }) end, "entries must be a list")
        case(P .. "cat-lobby-official", "core.catalog.lobbyLookup({ { id = \"a.b\", version = \"1.0.0\" } })",
            function() return core.catalog.lobbyLookup({ { id = "a.b", version = "1.0.0" } }) end,
            E.ret("one official, syncable row", function(r) local l = r[1] return type(l) == "table" and #l == 1 and l[1].source == "official" and l[1].syncable == true end))
        case(P .. "cat-lobby-untrusted", "core.catalog.lobbyLookup({ { ..., catalog = <key id no catalog has> } })",
            function() return core.catalog.lobbyLookup({ { id = "a.b", version = "1.0.0", catalog = "0123456789ABCDEF" } }) end,
            E.ret("one untrusted row naming the key id as text", function(r)
                local l = r[1]
                return type(l) == "table" and #l == 1 and l[1].source == "untrusted" and l[1].catalog_text == "0123456789ABCDEF" and l[1].syncable == false and l[1].catalog == nil
            end))
        -- Mod Manager v2 story 6: core.catalog.unstage checks its arguments before any native call.
        case(P .. "cat-wrap-unstage-nul", "core.catalog.unstage(\"a.b\\0\", \"1.0.0\")", function() return core.catalog.unstage("a.b\0", "1.0.0") end,
            nilReason("bad arguments: id must not contain a NUL byte"))
        case(P .. "cat-wrap-unstage-num", "core.catalog.unstage(\"a.b\", 1)", function() return core.catalog.unstage("a.b", 1) end, nilReason("bad arguments: version must be a string"))
        case(P .. "cat-wrap-unstage-bare", "core.catalog.unstage(\"nucleus\", \"1.0.0\")", function() return core.catalog.unstage("nucleus", "1.0.0") end,
            E.ret("nil, \"error: ... an id needs a namespace ...\"", function(r) return r[1] == nil and type(r[2]) == "string" and r[2]:find("an id needs a namespace", 1, true) ~= nil end))
    end

    function CAT.badInput(phase)
        local P = phase .. "."
        step(phase .. ": catalog cases", function()
            argCases(P)
            wrapperCases(P)
        end)
        if phase ~= "menu1" then return end
        -- The flow, once per run: a download before any refresh, a refresh polled until done, a download after it.
        local S = {}
        step(phase .. ": catalog refresh", function()
            case(P .. "cat-dl-unverified", nD .. "(\"nobody.nothing\", \"1.0.0\") [before any refresh]", f(D, "nobody.nothing", "1.0.0"), nilReason("no verified catalog"))
            case(P .. "cat-stage-unverified", nS .. "(\"nobody.nothing\", \"1.0.0\") [before any refresh]", f(St, "nobody.nothing", "1.0.0", "official"), nilReason("no verified index"))
            case(P .. "cat-icon-unverified", nI .. "(\"nobody.nothing\", \"1.0.0\") [before any refresh]", f(Ic, "nobody.nothing", "1.0.0"), nilReason("no verified catalog"))
            case(P .. "cat-unstage-unverified", nU .. "(\"nobody.nothing\", \"1.0.0\") [before any refresh]", f(Un, "nobody.nothing", "1.0.0"), nilReason("no verified index"))
            local r = table.pack(pcall(R))
            S.job = r[1] and math.type(r[2]) == "integer" and r[2] or nil
            case(P .. "cat-refresh", nR .. "() [starts the job]", function() return table.unpack(r, 2, r.n) end,
                E.ret("a job id (an integer >= 1)", function(x) return x.n == 1 and math.type(x[1]) == "integer" and x[1] >= 1 end))
            if not S.job then return end
            -- Busy until it is done: the worker takes the network round trips, so these run while it is queued or running.
            case(P .. "cat-refresh-busy", nR .. "() [while a job runs]", f(R), nilReason("busy"))
            case(P .. "cat-dl-busy", nD .. "(\"nobody.nothing\", \"1.0.0\") [while a job runs]", f(D, "nobody.nothing", "1.0.0"), nilReason("busy"))
            case(P .. "cat-stage-busy", nS .. "(\"nobody.nothing\", \"1.0.0\") [while a job runs]", f(St, "nobody.nothing", "1.0.0", "official"), nilReason("busy"))
            case(P .. "cat-icon-busy", nI .. "(\"nobody.nothing\", \"1.0.0\") [while a job runs, not cached]", f(Ic, "nobody.nothing", "1.0.0"), nilReason("busy"))
            case(P .. "cat-unstage-busy", nU .. "(\"nobody.nothing\", \"1.0.0\") [while a job runs]", f(Un, "nobody.nothing", "1.0.0"), nilReason("busy"))
            case(P .. "cat-wrap-refresh-busy", "core.catalog.refresh() [while a job runs]", function() return X.core().catalog.refresh() end, nilReason("busy"))
            S.last, S.gap, S.polls = X.clock(), 0, 0
            say("CATALOG refresh job %d started", S.job)
        end)
        step(phase .. ": catalog refresh done", function()
            if not S.job then return end
            -- Polled once per step tick; the gap between two polls shows the game thread never waits for the worker.
            return function()
                local now = X.clock()
                S.gap = math.max(S.gap, now - S.last)
                S.last = now
                S.polls = S.polls + 1
                local ok, st = pcall(Pl, S.job)
                if not ok then S.err = st return true end
                return st == "done"
            end, 150, "catalog refresh job"
        end)
        step(phase .. ": catalog refresh result", function()
            if not S.job then return end
            check(not S.err, "CASE %s cat-poll-raise %s(%d) raised: %s", P, nP, S.job, tostring(S.err))
            local gapMs = S.gap / 1000
            say("CATALOG polls=%d largest gap between polls=%.1f ms", S.polls, gapMs)
            case(P .. "cat-poll-gap", "largest gap between polls of the running job [game thread never waits]", function() return gapMs end,
                E.ret("under 1000 ms", function(r) return r[1] < 1000 end))
            local raw = table.pack(pcall(Pl, S.job))
            case(P .. "cat-poll-done", nP .. "(" .. S.job .. ") [done]", function() return table.unpack(raw, 2, raw.n) end,
                E.ret("\"done\", a known outcome, a message, a payload string", function(r)
                    return r.n == 4 and r[1] == "done" and CODES[r[2]] == true and type(r[3]) == "string" and #r[3] > 0 and type(r[4]) == "string"
                end))
            local st, res = X.core().catalog.poll(S.job)
            local okShape = st == "done" and type(res) == "table" and type(res.payload) == "table" and type(res.payload.details) == "table" and #res.payload.details >= 1
            if okShape and res.outcome == "ok" then
                local p = res.payload
                okShape = (p.source == "network" or p.source == "copy") and type(p.index) == "table" and math.type(p.index.serial) == "integer" and
                    type(p.index_issued) == "string"
            end
            S.outcome = type(res) == "table" and res.outcome or nil
            say("CATALOG refresh outcome=%s message=%s source=%s", tostring(S.outcome), type(res) == "table" and tostring(res.message) or "?",
                type(res) == "table" and type(res.payload) == "table" and tostring(res.payload.source) or "-")
            if type(res) == "table" and type(res.payload) == "table" and type(res.payload.details) == "table" then
                for i, d in ipairs(res.payload.details) do if i <= 12 then say("CATALOG detail %s", tostring(d)) end end
            end
            case(P .. "cat-wrap-poll-done", "core.catalog.poll(" .. S.job .. ") [done, payload decoded]", function() return st, res end,
                E.ret("\"done\", { outcome, message, payload with details (and on ok source, index, index_issued) }", function() return okShape end))
            local want = S.outcome == "ok" and "not in the catalog" or "no verified catalog"
            case(P .. "cat-dl-after", nD .. "(\"nobody.nothing\", \"1.0.0\") [after the refresh: " .. tostring(S.outcome) .. "]", f(D, "nobody.nothing", "1.0.0"), nilReason(want))
            case(P .. "cat-poll-again", nP .. "(" .. S.job .. ") [kept after reading]", f(Pl, S.job), E.ret("\"done\" again", function(r) return r[1] == "done" end))
            -- Mod Manager v2 story 5: a stage of a pair no catalog has: a job (ok refresh) that ends not-in-catalog, or
            -- "no verified index"; nothing is staged either way.
            local sr = table.pack(pcall(St, "nobody.nothing", "1.0.0", "official"))
            S.stageJob = sr[1] and math.type(sr[2]) == "integer" and sr[2] or nil
            case(P .. "cat-stage-after", nS .. "(\"nobody.nothing\", \"1.0.0\") [after the refresh: " .. tostring(S.outcome) .. "]", function() return table.unpack(sr, 2, sr.n) end,
                S.outcome == "ok" and E.ret("a job id", function(x) return x.n == 1 and math.type(x[1]) == "integer" and x[1] >= 1 end) or nilReason("no verified index"))
        end)
        step(phase .. ": catalog stage done", function()
            if not S.stageJob then return end
            return function()
                local ok, st = pcall(Pl, S.stageJob)
                if not ok then S.stageErr = st return true end
                return st == "done"
            end, 150, "catalog stage job"
        end)
        step(phase .. ": catalog stage result", function()
            if not S.stageJob then return end
            check(not S.stageErr, "CASE %s cat-stage-raise %s(%d) raised: %s", P, nP, S.stageJob, tostring(S.stageErr))
            local raw = table.pack(pcall(Pl, S.stageJob))
            case(P .. "cat-stage-poll", nP .. "(" .. S.stageJob .. ") [the stage of a pair no catalog has]", function() return table.unpack(raw, 2, raw.n) end,
                E.ret("\"done\", \"not-in-catalog\", a message, a payload naming the pair", function(r)
                    return r.n == 4 and r[1] == "done" and r[2] == "not-in-catalog" and type(r[3]) == "string" and type(r[4]) == "string" and r[4]:find("nobody.nothing", 1, true) ~= nil
                end))
            say("CATALOG stage outcome=%s message=%s", tostring(raw[3]), tostring(raw[4]))
        end)
        -- Mod Manager v2 story 6: an unstage of an id no catalog has: a job that ends not-installed (ok refresh; core story 73:
        -- no installed record and no folder holds it; a hand-installed folder would end not-in-catalog), or
        -- "no verified index"; nothing is ever staged in the dev copy.
        step(phase .. ": catalog unstage", function()
            local ur = table.pack(pcall(Un, "nobody.nothing", "1.0.0"))
            S.unJob = ur[1] and math.type(ur[2]) == "integer" and ur[2] or nil
            case(P .. "cat-unstage-after", nU .. "(\"nobody.nothing\", \"1.0.0\") [after the refresh: " .. tostring(S.outcome) .. "]", function() return table.unpack(ur, 2, ur.n) end,
                S.outcome == "ok" and E.ret("a job id", function(x) return x.n == 1 and math.type(x[1]) == "integer" and x[1] >= 1 end) or nilReason("no verified index"))
        end)
        step(phase .. ": catalog unstage done", function()
            if not S.unJob then return end
            return function()
                local ok, st = pcall(Pl, S.unJob)
                if not ok then S.unErr = st return true end
                return st == "done"
            end, 150, "catalog unstage job"
        end)
        step(phase .. ": catalog unstage result", function()
            if not S.unJob then return end
            check(not S.unErr, "CASE %s cat-unstage-raise %s(%d) raised: %s", P, nP, S.unJob, tostring(S.unErr))
            local raw = table.pack(pcall(Pl, S.unJob))
            case(P .. "cat-unstage-poll", nP .. "(" .. S.unJob .. ") [the unstage of an id no catalog has]", function() return table.unpack(raw, 2, raw.n) end,
                E.ret("\"done\", \"not-installed\", a message, a payload naming the id", function(r)
                    return r.n == 4 and r[1] == "done" and r[2] == "not-installed" and type(r[3]) == "string" and type(r[4]) == "string" and r[4]:find("nobody.nothing", 1, true) ~= nil
                end))
            say("CATALOG unstage outcome=%s message=%s", tostring(raw[3]), tostring(raw[4]))
        end)
    end

    -- Core story 73: the orphan scenario (run.ps1 -Scenario orphan -Target vm; one session). deploy.ps1 -Test -Scenario orphan
    -- installs two fixture mods that no catalog lists: <Core>SkelOrphan (id nuclearnightmare-community.skel-orphan, 1.0.0, with
    -- mod.json, Scripts/main.lua and the player's settings.json, all three recorded in core's installed.txt with their hashes) and
    -- <Core>SkelHand (id ...skel-hand, a hand-installed folder: no record). After a refresh, unstage(orphan) must end ok with the
    -- two recorded files (never settings.json) and the mods.txt removal in the staged plan; unstage(hand) must end not-in-catalog
    -- and say there is no installed record; a version the folder doesn't hold ends changed. Whatever the live catalog holds, the
    -- fixture ids are in no index. The plan the first call staged is read from disk and then removed (nothing stays staged).
    function CAT.orphan()
        local core = X.core()
        local OID, HID = "nuclearnightmare-community.skel-orphan", "nuclearnightmare-community.skel-hand"
        local OF = CORE .. "SkelOrphan"
        local DATA = X.scriptDir .. "/../../../" .. CORE .. "Data"
        local PLAN = DATA .. "/staged/plan.txt"
        local S, TAB = {}, string.char(9)
        local function read(path) local fh = io.open(path, "rb") if not fh then return nil end local s = fh:read("*a") fh:close() return s end
        local function exists(path) local fh = io.open(path, "rb") if fh then fh:close() return true end return false end
        X.waitWorld("orphan", "NewMainMenu", 180)
        say("ORPHAN fixtures %s %s", OF, CORE .. "SkelHand")
        step("orphan: refresh", function()
            local job, why = core.catalog.refresh()
            check(job ~= nil, "ORPHSTART refresh started: %s", tostring(job or why))
            if not job then return end
            return function()
                local st = core.catalog.poll(job)
                if st == "done" then S.refresh = select(2, core.catalog.poll(job)) end
                return st == "done"
            end, 150, "catalog refresh job"
        end)
        step("orphan: refresh result", function()
            check(S.refresh ~= nil and S.refresh.outcome == "ok", "ORPHREFRESH the refresh ended ok (a verified index is needed): %s",
                S.refresh and tostring(S.refresh.outcome) .. " " .. tostring(S.refresh.message) or "no result")
            check(exists(DATA .. "/installed.txt") and (read(DATA .. "/installed.txt") or ""):find(OF .. TAB, 1, true) ~= nil,
                "ORPHFIX installed.txt records %s", OF)
        end)
        local function job(tag, id, ver, after)
            step("orphan: " .. tag, function()
                local j, why = core.catalog.unstage(id, ver)
                check(j ~= nil, "ORPHJOB%s unstage(%s, %s) started: %s", tag, id, ver, tostring(j or why))
                if not j then S[tag] = false return end
                return function()
                    local st, res = core.catalog.poll(j)
                    if st == "done" then S[tag] = res end
                    return st == "done"
                end, 150, "catalog unstage job"
            end)
            step("orphan: " .. tag .. " result", function()
                local res = S[tag]
                if not res then return end
                after(res)
            end)
        end
        job("ok", OID, "1.0.0", function(res)
            local p = type(res.payload) == "table" and res.payload or {}
            local o = type(p.owners) == "table" and p.owners[1] or {}
            say("ORPHAN ok outcome=%s message=%s", tostring(res.outcome), tostring(res.message))
            check(res.outcome == "ok", "ORPHOK unstage of an id no index holds ends ok: %s %s", tostring(res.outcome), tostring(res.message))
            check(o.id == OID and o.version == "1.0.0" and o.name == OF and o.files == 2 and o.kept == 0 and #p.owners == 1,
                "ORPHPAYLOAD payload owners[1] = { id, version 1.0.0, name %s, files 2, kept 0 } (settings.json never listed)", OF)
            local plan = read(PLAN) or ""
            local dels, hasSettings = 0, false
            for l in plan:gmatch("[^\r\n]+") do
                if l:find("^delete" .. TAB .. OF .. TAB) then
                    dels = dels + 1
                    if l:lower():find("settings.json", 1, true) then hasSettings = true end
                end
            end
            check(dels == 2 and not hasSettings, "ORPHPLAN the staged plan holds 2 delete lines for %s and none for settings.json (%d)", OF, dels)
            check(plan:find("modstxt" .. TAB .. OF .. TAB .. "remove", 1, true) ~= nil, "ORPHLINE the staged plan removes the mods.txt line of %s", OF)
            check(exists(X.scriptDir .. "/../../" .. OF .. "/mod.json"), "ORPHKEEP unstage deletes nothing itself: the fixture's mod.json is still there")
            os.remove(PLAN) -- nothing stays staged in the copy
            check(not exists(PLAN), "ORPHCLEAN the staged plan is removed again")
        end)
        job("hand", HID, "1.0.0", function(res)
            say("ORPHAN hand outcome=%s message=%s", tostring(res.outcome), tostring(res.message))
            check(res.outcome == "not-in-catalog" and type(res.message) == "string" and res.message:find("no installed record", 1, true) ~= nil,
                "ORPHHAND a hand-installed folder without a record ends not-in-catalog and says so: %s %s", tostring(res.outcome), tostring(res.message))
            check(not exists(PLAN), "ORPHHANDPLAN a refusal stages nothing")
        end)
        job("ver", OID, "9.9.9", function(res)
            check(res.outcome == "changed", "ORPHVER another version than the folder holds ends changed: %s", tostring(res.outcome))
            check(not exists(PLAN), "ORPHVERPLAN a refusal stages nothing")
        end)
    end

    -- Inside main.lua's LoopAsync block (UE4SS's async thread).
    function CAT.offThread(P)
        argCases(P .. "off-", " [off thread]")
    end

    return CAT
end
