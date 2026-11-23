-- <Core>SkelTest's image part (core story 50: images from files, <Core>_ImageFile, core.ui.image's { file } and
-- { cache } sources and image.status), loaded by main.lua with dofile (main.lua is at Lua's 200-locals limit). Takes
-- main.lua's helpers and returns:
--   cases(phase)     the img-* cases that need no fixture: the source shape errors (they raise, nothing changes), a
--                    button's icon refusing file and cache, <Core>_ImageFile's argument checks and its answers for a
--                    path outside the rule, a bad cache name and files that aren't there, and status() of a file image
--                    that can't be shown. Run by bad-input (both worlds) and by the image scenario.
--   offThread(P)     the native off the game thread (it touches no UObject: the same answers) and image.status (refused)
--   build()          the image scenario at the title screen, over test/SkelTest/img/make.ps1's fixtures (deploy.ps1
--                    -Scenario image makes them and the links; in the VM the links are made after publish):
--                    window IMG with a list row of two file images (48 and 32) and a text, a 256x128 picture placed in
--                    the window and a cache image: each brush resource is a Texture2D of the file's pixel size, each box
--                    its requested size within 1 unit, status ok, one import for two images of one file, screenshot
--                    img-window. Then every escape, link and bad-file row: the placeholder (core's warning icon at the
--                    dimmed colour, at its size), status failed with the reason (check.ps1 counts one WARN per file and
--                    reason). Then everything removed (the cache empty), 200 create/set/remove cycles over three files,
--                    a garbage collection: the cache empty, every texture handle taken derefs to nil, at most three
--                    staged copies.
return function(X)
    local IMG = {}
    local case, E, step, check, say, CORE = X.case, X.E, X.step, X.check, X.say, X.CORE
    local function core() return X.core() end
    local nF = CORE .. "_ImageFile"
    local ME = CORE .. "SkelTest"
    local UIP = CORE:lower() .. ".ui"
    local REL = "not a relative path inside your mod folder"
    local function F(...) return _G[nF](...) end
    local function f(fn, ...) local a = table.pack(...) return function() return fn(table.unpack(a, 1, a.n)) end end
    local function nilReason(why) return E.ret("nil, \"" .. why .. "\"", function(r) return r.n == 2 and r[1] == nil and r[2] == why end) end
    local function try(fn) local ok, r = pcall(fn) if ok then return r end return nil end
    local function v(o) if o == nil then return false end local ok, y = pcall(function() return o:IsValid() end) return ok and y == true end
    local function msAfter(sec) local t = os.clock() + sec return function() return os.clock() >= t end end
    local function files() return require(CORE:lower() .. ".ui.image")._files end

    -- ---------------------------------------------------------------- the fixture-free cases
    function IMG.cases(phase)
        local P = phase .. "."
        step(phase .. ": image cases", function()
            local UI = core().ui
            local IC = UIP .. ".image.create: "
            local function img(src) return function() return UI.image.create{ id = "img.bad", image = src } end end
            local shape = {
                { "file-num", "{ file = 5 }", { file = 5 }, IC .. "image.file must be a string (a path inside your mod folder), got 5" },
                { "cache-bool", "{ cache = true }", { cache = true }, IC .. "image.cache must be a string (64 hex digits), got boolean" },
                { "file-cache", "{ file, cache }", { file = "img/ok-64.png", cache = ("a"):rep(64) }, IC .. "image must have exactly one of icon, game, file or cache (got file and cache)" },
                { "file-icon", "{ icon, file }", { icon = "gear", file = "img/ok-64.png" }, IC .. "image must have exactly one of icon, game, file or cache (got icon and file)" },
                { "bytes-0", "{ maxBytes = 0 }", { file = "a.png", maxBytes = 0 }, IC .. "image.maxBytes must be an integer from 1 to 2097152, got 0" },
                { "bytes-big", "{ maxBytes = 2097153 }", { file = "a.png", maxBytes = 2097153 }, IC .. "image.maxBytes must be an integer from 1 to 2097152, got 2097153" },
                { "bytes-frac", "{ maxBytes = 1.5 }", { file = "a.png", maxBytes = 1.5 }, IC .. "image.maxBytes must be an integer from 1 to 2097152, got 1.5" },
                { "maxpx-4096", "{ maxPx = 4096 }", { file = "a.png", maxPx = 4096 }, IC .. "image.maxPx must be an integer from 1 to 2048, got 4096" },
                { "minpx-0", "{ minPx = 0 }", { file = "a.png", minPx = 0 }, IC .. "image.minPx must be an integer from 1 to 2048, got 0" },
                { "min-above-max", "{ minPx = 100, maxPx = 50 }", { file = "a.png", minPx = 100, maxPx = 50 }, IC .. "image.minPx (100) is above maxPx (50)" },
                { "maxpx-icon", "{ icon, maxPx }", { icon = "gear", maxPx = 64 }, IC .. "image.maxPx goes only with file or cache, not icon" },
                { "bytes-game", "{ game, maxBytes }", { game = "/Game/HexTree/Textures/T_Question.T_Question", maxBytes = 9 }, IC .. "image.maxBytes goes only with file or cache, not game" },
                { "unknown", "{ file, path }", { file = "a.png", path = 1 }, IC .. "unknown key 'path' in image (valid: cache, file, game, icon, maxBytes, maxPx, minPx)" },
            }
            for _, s in ipairs(shape) do case(P .. "img-" .. s[1], "image.create{ image = " .. s[2] .. " }", img(s[3]), E.err(s[4])) end
            case(P .. "img-none-made", "text.create{ id = 'img.bad' } after the refused creates [the id is free]", function()
                local h = UI.text.create{ id = "img.bad", text = "x" }
                UI.text.remove(h)
                return true
            end, E.ret("true", function(r) return r[1] == true end))
            local BC = UIP .. ".button.create: "
            local function btn(src) return function() return UI.button.create{ id = "img.btn", label = "X", icon = src, onClick = function() end } end end
            case(P .. "img-btn-file", "button.create{ icon = { file } }", btn({ file = "img/ok-64.png" }), E.err(BC .. "icon: file and cache images are available on image only"))
            case(P .. "img-btn-cache", "button.create{ icon = { cache } }", btn({ cache = ("a"):rep(64) }), E.err(BC .. "icon: file and cache images are available on image only"))
            -- the native: arguments
            local cnt = nF .. ": expected 5 arguments (where, name, maxBytes, minPx, maxPx), got "
            case(P .. "img-nat-none", nF .. "()", f(F), E.err(cnt .. "0"))
            case(P .. "img-nat-six", nF .. "(6 arguments)", f(F, ME, "a.png", 1, 1, 1, 1), E.err(cnt .. "6"))
            case(P .. "img-nat-where-int", nF .. "(1, ...)", f(F, 1, "a.png", 1, 1, 1), E.err(nF .. ": argument 1 (where) must be a string, got an integer"))
            case(P .. "img-nat-name-nil", nF .. "(where, nil, ...)", f(F, ME, nil, 1, 1, 1), E.err(nF .. ": argument 2 (name) must be a string, got nil"))
            case(P .. "img-nat-bytes-float", nF .. "(.., 1.5, ..)", f(F, ME, "a.png", 1.5, 1, 1), E.err(nF .. ": argument 3 (maxBytes) must be an integer from 1 to 2097152, got a float"))
            case(P .. "img-nat-bytes-0", nF .. "(.., 0, ..)", f(F, ME, "a.png", 0, 1, 1), E.err(nF .. ": argument 3 (maxBytes) must be an integer from 1 to 2097152, got 0"))
            case(P .. "img-nat-bytes-big", nF .. "(.., 2097153, ..)", f(F, ME, "a.png", 2097153, 1, 1), E.err(nF .. ": argument 3 (maxBytes) must be an integer from 1 to 2097152, got 2097153"))
            case(P .. "img-nat-min-str", nF .. "(.., \"1\", ..)", f(F, ME, "a.png", 1, "1", 1), E.err(nF .. ": argument 4 (minPx) must be an integer from 1 to 2048, got a string"))
            case(P .. "img-nat-max-2049", nF .. "(.., 2049)", f(F, ME, "a.png", 1, 1, 2049), E.err(nF .. ": argument 5 (maxPx) must be an integer from 1 to 2048, got 2049"))
            case(P .. "img-nat-min-max", nF .. "(.., 9, 8)", f(F, ME, "a.png", 1, 9, 8), E.err(nF .. ": minPx (9) is above maxPx (8)"))
            case(P .. "img-nat-where-dots", nF .. "(\"..\", ...)", f(F, "..", "a.png", 1, 1, 1), E.err(nF .. ": argument 1 (where) must be a mod folder name"))
            case(P .. "img-nat-where-slash", nF .. "(\"a/b\", ...)", f(F, "a/b", "a.png", 1, 1, 1), E.err(nF .. ": argument 1 (where) must be a mod folder name"))
            case(P .. "img-nat-where-empty", nF .. "(\"\", ...)", f(F, "", "a.png", 1, 1, 1), E.err(nF .. ": argument 1 (where) must be a mod folder name"))
            -- the native: file outcomes that need no fixture
            for i, p in ipairs({ "../" .. CORE .. "SkelPeer/x.png", "img/../img/x.png", "C:\\x.png", "\\\\srv\\x.png", "/img/x.png", "img/a.png:s", "img/CON.png", "img//a.png", "", ("a"):rep(241) }) do
                case(P .. "img-nat-path-" .. i, nF .. "(own, '" .. p:sub(1, 40) .. "')", f(F, ME, p, 262144, 64, 512), nilReason(REL))
            end
            case(P .. "img-nat-missing", nF .. "(own, 'img/no-such.png')", f(F, ME, "img/no-such.png", 262144, 64, 512), nilReason("not found"))
            case(P .. "img-nat-nofolder", nF .. "('NoSuchModFolder', 'a.png')", f(F, "NoSuchModFolder", "a.png", 262144, 64, 512), nilReason("not found (its folder is missing)"))
            case(P .. "img-nat-cache-short", nF .. "(':cache', 'abc')", f(F, ":cache", "abc", 262144, 64, 512), nilReason("not a cache name (64 hex digits)"))
            case(P .. "img-nat-cache-path", nF .. "(':cache', '../x')", f(F, ":cache", "../" .. ("a"):rep(61), 262144, 64, 512), nilReason("not a cache name (64 hex digits)"))
            case(P .. "img-nat-cache-missing", nF .. "(':cache', 0*64)", f(F, ":cache", ("0"):rep(64), 262144, 64, 512),
                E.ret("nil, \"not found\" (or the downloads folder missing)", function(r) return r.n == 2 and r[1] == nil and (r[2] == "not found" or r[2] == "not found (its folder is missing)") end))
            -- status: a file image outside the rule (the placeholder; no fixture)
            local h = UI.image.create{ id = "img.esc." .. phase, image = { file = "../" .. CORE .. "SkelPeer/x.png" } }
            case(P .. "img-status-escape", "image.status(<file outside the rule>)", f(UI.image.status, h),
                E.ret("\"failed\", \"" .. REL .. "\"", function(r) return r[1] == "failed" and r[2] == REL end))
            UI.image.remove(h)
            case(P .. "img-status-removed", "image.status(<removed>)", f(UI.image.status, h), E.err(UIP .. ".image: handle 'img.esc." .. phase .. "' was removed"))
            case(P .. "img-status-two", "image.status(h, 1)", function() return UI.image.status(core().ui.image.create{ id = "img.two." .. phase }, 1) end,
                E.err(UIP .. ".image.status: expected 1 argument (handle), got 2"))
            pcall(function() UI.image.remove(UI.image.create{ id = "img.two." .. phase }) end)
            case(P .. "img-status-text", "image.status(<text handle>)", function() return UI.image.status(UI.text.create{ id = "img.txt." .. phase, text = "x" }) end,
                E.err(UIP .. ".image.status: not an image handle"))
            pcall(function() UI.text.remove(UI.text.create{ id = "img.txt." .. phase, text = "x" }) end)
            case(P .. "img-has", "core.has('ui.image.file') and core.has('ui.image.status')", function() return core().has("ui.image.file"), core().has("ui.image.status") end,
                E.ret("true, true", function(r) return r[1] == true and r[2] == true end))
        end)
    end

    function IMG.offThread(P)
        case(P .. "off-img-nat-path", nF .. "(own, '../x.png') [off thread]", f(F, ME, "../x.png", 262144, 64, 512), nilReason(REL))
        case(P .. "off-img-nat-args", nF .. "() [off thread]", f(F), E.err(nF .. ": expected 5 arguments"))
        case(P .. "off-img-status", "image.status(..) [off thread]", function() return core().ui.image.status({}) end, E.err(UIP .. ".image.status called off the game thread"))
    end

    -- ---------------------------------------------------------------- the image scenario
    function IMG.build()
        local S = { took = {}, staged = {}, ids = {} }
        local UI = core().ui
        local DIM = { 0.36, 0.41, 0.43, 0.55 }
        local imgDir = X.scriptDir .. "\\..\\img\\"
        local function readLines(name)
            local fh = io.open(imgDir .. name, "r")
            if not fh then return {} end
            local t = {}
            for l in fh:lines() do t[#t + 1] = l end
            fh:close()
            return t
        end
        local cacheOk, cacheBad
        for _, l in ipairs(readLines("cache.txt")) do
            local k, s = l:match("^(%a+) (%x+)")
            if k == "ok" then cacheOk = s elseif k == "bad" then cacheBad = s end
        end
        local links = {}
        for _, l in ipairs(readLines("links.txt")) do links[l:match("^%s*(.-)%s*$")] = true end
        local WIDGET = "WBP_" .. CORE .. "Image_C"
        local function widgetOf(id)
            local tag = UI.text.tagOf(id)
            for _, w in ipairs(FindAllOf(WIDGET) or {}) do
                if v(w) and try(function() return w.CoreTag:ToString() end) == tag and v(try(function() return w:GetParent() end)) then return w end
            end
            return nil
        end
        local function texOf(w)
            local i = w and try(function() return w.Img end)
            local t = i and try(function() return i.Brush.ResourceObject end)
            return v(t) and t or nil
        end
        local function texName(t) return t and (try(function() return t:GetFName():ToString() end) or "?") or "none" end
        local function texClass(t) return t and (try(function() return t:GetClass():GetFName():ToString() end) or "?") or "none" end
        local function texSize(t)
            if not t then return -1, -1 end
            return try(function() return t:Blueprint_GetSizeX() end) or -1, try(function() return t:Blueprint_GetSizeY() end) or -1
        end
        local function tintOf(w) local i = w and try(function() return w.Img end) return i and try(function() return i.ColorAndOpacity end) end
        local function near4(c, want) return c ~= nil and math.abs(c.R - want[1]) < 0.01 and math.abs(c.G - want[2]) < 0.01 and math.abs(c.B - want[3]) < 0.01 and math.abs(c.A - want[4]) < 0.01 end
        local function col4(c) return c and string.format("%.2f,%.2f,%.2f,%.2f", c.R, c.G, c.B, c.A) or "?" end
        -- The widget's box in canvas units (Slate's geometry / the viewport scale).
        local function boxOf(w)
            local r = X.absR(w)
            if not r then return -1, -1 end
            local sc = try(function() return X.WLL():GetViewportScale(w) end) or 1
            return (r.r - r.l) / sc, (r.b - r.t) / sc
        end

        X.waitWorld("menu1", "NewMainMenu", 120)
        -- The press-any-key screen takes keys only once it is up (the menu scenario's way); windows open only over the
        -- title-screen menu.
        local function inViewport(short)
            for _, w in ipairs(FindAllOf(short) or {}) do if v(w) and try(function() return w:IsInViewport() end) then return true end end
            return false
        end
        step("img: startup screen", function()
            local deadline = os.clock() + 60
            return function() return inViewport("UI_Startup_C") or inViewport("MainMenu_C") or os.clock() > deadline end, 65, "startup screen"
        end)
        step("img: startup settle", function() return msAfter(2), 4 end)
        step("img: startup", function()
            if UI.menu.isOpen() then return end
            local done = X.request("key ENTER")
            local deadline, tries = os.clock() + 15, 1
            return function()
                if UI.menu.isOpen() then return true end
                if os.clock() > deadline and done() and tries < 4 then
                    tries, deadline = tries + 1, os.clock() + 15
                    say("STARTUP no menu yet; Enter again (%d)", tries)
                    done = X.request("key ENTER")
                end
                return false
            end, 70, "menu after Enter"
        end)
        step("img: menu settle", function() return msAfter(3), 6 end)
        IMG.cases("menu1")
        step("img: fixtures", function()
            check(cacheOk ~= nil and cacheBad ~= nil, "IMGFIX cache.txt names the cache fixtures (ok %s, bad %s)", tostring(cacheOk), tostring(cacheBad))
            say("IMGLINKS junc=%s sym=%s hard=%s", tostring(links.junc == true), tostring(links.sym == true), tostring(links.hard == true))
        end)
        -- ---- the good ones
        step("img: window", function()
            S.imports0 = files().stats.imports
            S.W = UI.screen.open{ id = "IMG", close = true }
            UI.text.create{ id = "img.title", text = "SKEL IMAGES", place = { screen = S.W, corner = "top-left" }, style = { font = "title" } }
            S.list = UI.list.create{ id = "img.list", place = { screen = S.W, absolute = { anchor = "center", x = 0, y = -170 } }, size = { w = 700, h = 80 }, gap = "tight" }
            S.row = UI.row.create{ id = "img.row", place = { list = S.list } }
            S.a = UI.image.create{ id = "img.a", place = { row = S.row }, image = { file = "img/ok-64.png" }, size = 48 }
            S.b = UI.image.create{ id = "img.b", place = { row = S.row }, image = { file = "img/pal-64.png" }, size = 32 }
            UI.text.create{ id = "img.name", text = "A MOD WITH ITS OWN ICON", place = { row = S.row, fill = 1 } }
            S.a2 = UI.image.create{ id = "img.a2", place = { row = S.row }, image = { file = "img\\OK-64.png" }, size = 32 }
            S.wide = UI.image.create{ id = "img.wide", place = { screen = S.W, absolute = { anchor = "center", x = -150, y = 0 } }, image = { file = "img/wide-256x128.png", maxPx = 1024 }, size = { 256, 128 } }
            S.cache = UI.image.create{ id = "img.cache", place = { screen = S.W, absolute = { anchor = "center", x = 150, y = 0 } }, image = { cache = cacheOk or ("0"):rep(64) }, size = 64 }
            S.small = UI.image.create{ id = "img.small", place = { screen = S.W, absolute = { anchor = "center", x = 300, y = 0 } }, image = { file = "img/small-16.png", minPx = 16 }, size = 32 }
            return msAfter(1.5), 5
        end)
        step("img: read", function()
            local good = {
                { "img.a", S.a, "ok-64", 64, 64, 48, 48 }, { "img.b", S.b, "pal-64", 64, 64, 32, 32 }, { "img.a2", S.a2, "ok-64 (shared)", 64, 64, 32, 32 },
                { "img.wide", S.wide, "wide-256x128", 256, 128, 256, 128 }, { "img.cache", S.cache, "cache " .. tostring(cacheOk), 64, 64, 64, 64 },
                { "img.small", S.small, "small-16 (minPx 16)", 16, 16, 32, 32 },
            }
            for _, g in ipairs(good) do
                local w = widgetOf(g[1])
                local t = texOf(w)
                local tw, th = texSize(t)
                local bw, bh = boxOf(w)
                local st, why = UI.image.status(g[2])
                check(w ~= nil and texClass(t) == "Texture2D" and tw == g[4] and th == g[5] and math.abs(bw - g[6]) <= 1 and math.abs(bh - g[7]) <= 1 and st == "ok" and near4(tintOf(w), { 1, 1, 1, 1 }),
                    "IMGOK %s %s: brush %s %s %dx%d, box %.1fx%.1f (want %dx%d), status %s%s, tint %s",
                    g[1], g[3], texClass(t), texName(t), tw, th, bw, bh, g[6], g[7], tostring(st), why and (" " .. why) or "", col4(tintOf(w)))
            end
            local ta, ta2 = texOf(widgetOf("img.a")), texOf(widgetOf("img.a2"))
            check(ta ~= nil and ta2 ~= nil and try(function() return ta:GetAddress() == ta2:GetAddress() end) == true, "IMGSHARED img.a and img.a2 (one file, other case and separator) show one texture %s", texName(ta))
            local imports = files().stats.imports - S.imports0
            check(imports == 5, "IMGIMPORTS %d imports for 6 images over 5 files", imports)
            check(core().has("ui.image.file") and core().has("ui.image.status"), "IMGHAS core.has: ui.image.file, ui.image.status")
        end)
        -- A screenshot is of the VM's console: a hover (the cursor over an image, no tooltip) brings the game window to
        -- the front first, as the menu scenario's shots do.
        local function frontAndShot(label, id)
            step("img: front " .. label, function()
                local r = X.absR(widgetOf(id))
                if not r then say("IMGSHOT %s: no rectangle for %s; shot without a hover", label, id) return end
                return X.request(string.format("move %d %d", math.floor((r.l + r.r) / 2), math.floor((r.t + r.b) / 2))), 30, "hover before " .. label
            end)
            step("img: shot " .. label, function() return X.request("shot " .. label), 30, "screenshot " .. label end)
        end
        frontAndShot("img-window", "img.cache")
        -- ---- the escapes, the links, the bad files: the placeholder, failed, the reason
        local BAD = {
            { "e1", { file = "../" .. CORE .. "SkelPeer/x.png" }, REL }, { "e1b", { file = "../" .. CORE .. "SkelPeer/x.png" }, REL },
            { "e2", { file = "img/../img/ok-64.png" }, REL }, { "e3", { file = "C:\\Windows\\x.png" }, REL }, { "e4", { file = "\\\\srv\\x.png" }, REL },
            { "e5", { file = "/img/ok-64.png" }, REL }, { "e6", { file = "img/a.png:s" }, REL }, { "e7", { file = "img/CON.png" }, REL },
            { "e8", { file = "img//a.png" }, REL },
            { "l1", { file = "img/junc/x.png" }, "outside its folder (a link?)", "junc" }, { "l2", { file = "img/sym.png" }, "outside its folder (a link?)", "sym" },
            { "l3", { file = "img/hard.png" }, "a file with more than one hard link", "hard" },
            { "b1", { file = "img/missing.png" }, "not found" }, { "b2", { file = "img/not-png.png" }, "not a PNG" },
            { "b3", { file = "img/truncated.png" }, "damaged PNG: truncated (a chunk longer than the file)" },
            { "b4", { file = "img/bad-crc.png" }, "damaged PNG: bad CRC in IDAT" }, { "b5", { file = "img/bad-zlib.png" }, "damaged PNG: bad zlib data" },
            { "b6", { file = "img/short-data.png" }, "damaged PNG: less image data than its size needs" },
            { "b7", { file = "img/bad-filter.png" }, "damaged PNG: a scanline has a filter byte above 4" },
            { "b8", { file = "img/big-300k.png" }, "larger than 262144 bytes" },
            { "b9", { file = "img/huge-2_5m.png", maxBytes = 2097152 }, "larger than 2097152 bytes" },
            { "b10", { file = "img/px-4096.png" }, "4096x4096 pixels, outside 64 to 512" },
            { "b11", { file = "img/small-16.png" }, "16x16 pixels, outside 64 to 512" },
            { "b12", { cache = cacheBad or ("1"):rep(64) }, "not the file its name says" },
        }
        step("img: bad rows", function()
            S.bad = UI.list.create{ id = "img.badlist", place = { screen = S.W, absolute = { anchor = "center", x = 0, y = 170 } }, size = { w = 700, h = 120 }, gap = "tight" }
            local row
            for i, b in ipairs(BAD) do
                if (i - 1) % 8 == 0 then row = UI.row.create{ id = "img.badrow" .. i, place = { list = S.bad } } end
                if b[4] and not links[b[4]] then
                    say("SKIP IMGBAD %s: the %s link was not made in this copy", b[1], b[4])
                else
                    b.h = UI.image.create{ id = "img." .. b[1], place = { row = row }, image = b[2], size = 24 }
                end
            end
            return msAfter(1.5), 5
        end)
        step("img: bad read", function()
            for _, b in ipairs(BAD) do
                if b.h then
                    local w = widgetOf("img." .. b[1])
                    local t = texOf(w)
                    local bw, bh = boxOf(w)
                    local st, why = UI.image.status(b.h)
                    check(texName(t) == "T_Warning" and near4(tintOf(w), DIM) and math.abs(bw - 24) <= 1 and math.abs(bh - 24) <= 1 and st == "failed" and why == b[3],
                        "IMGBAD %s %s: placeholder %s tint %s box %.1fx%.1f, status %s (%s), want (%s)",
                        b[1], (b[2].file or ("cache " .. tostring(b[2].cache))):sub(1, 48), texName(t), col4(tintOf(w)), bw, bh, tostring(st), tostring(why), b[3])
                end
            end
        end)
        frontAndShot("img-bad", "img.cache")
        -- ---- everything removed: the cache empties
        step("img: remove", function()
            UI.list.remove(S.list); UI.list.remove(S.bad)
            UI.image.remove(S.wide); UI.image.remove(S.cache); UI.image.remove(S.small)
            local n = files().count()
            check(n == 0, "IMGEMPTY after removing every image the file cache holds %d entries", n)
        end)
        -- ---- churn: 200 create/set/remove over three files, then a garbage collection
        step("img: churn", function()
            local three = { "img/ok-64.png", "img/pal-64.png", "img/grey-64.png" }
            S.churn = UI.list.create{ id = "img.churn", place = { screen = S.W, absolute = { anchor = "center", x = 0, y = 0 } }, size = { w = 600, h = 300 }, gap = "tight" }
            local FT = files()
            -- Every live entry's staged copy and texture (a handle of the test's own), after each change.
            local function scan()
                for _, e in ipairs(FT.list()) do
                    if e.staged then S.staged[e.staged] = true end
                    local o = e.ref and core().deref(e.ref)
                    if o then
                        local a = try(function() return o:GetAddress() end)
                        if a and not S.took[a] then S.took[a] = core().ref(o) end
                    end
                end
            end
            for i = 1, 200 do
                local id = "img.c" .. (i % 7)
                local h = UI.image.create{ id = id, place = { list = S.churn }, image = { file = three[i % 3 + 1] }, size = 24 }
                scan()
                if i % 3 == 0 then UI.image.set(h, { image = { file = three[(i + 1) % 3 + 1] } }); scan() end
                if i % 5 == 0 then UI.image.remove(h) end
            end
            UI.list.remove(S.churn)
            local n = FT.count()
            local took = 0
            for _ in pairs(S.took) do took = took + 1 end
            check(n == 0 and took >= 3, "IMGCHURN 200 cycles: the file cache holds %d entries; %d textures taken", n, took)
            local staged = 0
            for p in pairs(S.staged) do staged = staged + 1; say("IMGSTAGED %s", p) end
            check(staged <= 3, "IMGSTAGED the churn's three files staged as %d canonical copies (at most 3)", staged)
            StaticFindObject("/Script/Engine.Default__KismetSystemLibrary"):CollectGarbage()
            return X.after(3), 6
        end)
        step("img: churn gc", function()
            local alive, took = 0, 0
            for _, h in pairs(S.took) do
                took = took + 1
                if core().deref(h) ~= nil then alive = alive + 1 end
                core().free(h)
            end
            check(took >= 3 and alive == 0, "IMGGC after a garbage collection %d of the churn's %d textures are still alive", alive, took)
            check(files().count() == 0, "IMGGC the file cache is empty")
            UI.screen.close(S.W)
        end)
    end

    return IMG
end
