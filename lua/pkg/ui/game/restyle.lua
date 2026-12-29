-- UI design system story 13 (CAP-9): the general restyler. Under the Theme setting only the screens with a host table
-- (look.lua) changed; any other game window (the emotes page, the clothing pages, popups, tooltips, ...) kept the game's
-- look. This module restyles those by widget type and properties (docs/game-ui-survey.md section 1), with no table of
-- window names:
--   Border   worn material (M_NN_WornPanel, M_NN_WornStrip) -> material off, flat gameScreen.panel;
--   Image    worn material -> flat (look.lua flatImage): gameScreen.rule when its smaller brush side is 6 or less, else panel;
--   Button   (UMG) whose Normal brush is worn -> core's button style (StyleFlat on core's button class default object,
--            theme buttonStyle.standard), recorded with its archetype and restored from it;
--   TextBlock in an AlumniSans face -> its colour only, the colour of the type role whose size is nearest;
--   CheckBox (UMG) -> core's flat check box icons and tints (look.lua styleCheckBox, design language ticket 46), recorded
--            with its archetype and restored from it. It alone doesn't make a widget a window (its texts keep their colours).
-- Only core's Lua state runs it (look.lua's 100 ms tick calls RS.tick; RS.start and RS.stop come with startCore and
-- stopCore) and only under a frame theme (Polar Night); nightmare and Auto change nothing. Every window it styled goes back
-- when the setting changes, at unload, or never (a window the game destroyed took its widgets with it).
--
-- Noticing: NotifyOnNewObject on /Script/UMG.UserWidget keeps only the object's path (cap CAP, the oldest unstyled one
-- dropped first; a styled one is restored before it is dropped), plus one FindAllOf seed at start and whenever the theme
-- turns to a frame theme. Paths under /Game/ (a class's WidgetTree archetypes, which FindAllOf returns too) are never kept: the
-- title menu loads hundreds of them, and with the old cap of 256 they pushed the menu's own pages out of the list, on the
-- first look and again at every live theme change (story 35). The tick handles at least PER_TICK new paths and goes on for
-- TICK_BUDGET seconds; a widget with no worn panel, strip or button is not a window and is dropped, and a class whose
-- instances were dropped that way SKIP_AFTER times (or that is kept) is skipped unseen from then on (S.skip). A styled window is walked again about once a second (signature: widgets seen plus child counts)
-- to catch children it gained late. Widgets are kept by object path (never weak handles), each found again with
-- look.lua's find (C.found + C.alive).
--
-- Never touched: core's and any mod's widgets (/Game/Mods/), the Journal (/Game/Graphics/Journal/), the host-table screens
-- (their tables apply), the keep list (survey 3.2 and 3.3: world-space gauges, nameplates, waypoints, interaction prompts,
-- computer screens, fades, the perk hex), and a widget whose outer is a WidgetComponent. Fonts and sizes are never changed.
local BASE = (...):gsub("%.ui%.game%.restyle$", "")
local C = require(BASE .. ".ui.common")
local TH = require(BASE .. ".ui.theme")

local RS = {}
local X -- look.lua's helpers (RS.bind): nil until look.lua has loaded; every entry point refuses without them
local HOST = "restyle" -- the record's host name (log text and WARN keys)
-- UI design system story 35: the title menu holds about two thousand user widgets (every button of every page, the colour
-- wheels), so the list holds 4096 paths, the tick works at least PER_TICK paths and goes on while it has used less than
-- TICK_BUDGET seconds, and a class whose instances turned out not to be windows SKIP_AFTER times is skipped unseen.
local CAP, PER_TICK, TICK_BUDGET, SKIP_AFTER, REWALK_EVERY, REWALKS_PER_TICK, FRONT_MAX = 4096, 4, 0.005, 3, 10, 2, 8
local WALK_MAX, WALK_DEPTH = 4096, 32
local WORN = { "M_NN_WornPanel", "M_NN_WornStrip" }
local MOD_PREFIX, JOURNAL_PREFIX, GAME_PREFIX = "/Game/Mods/", "/Game/Graphics/Journal/", "/Game/"
local ROLE_ORDER = { "windowTitle", "rowTitle", "value", "meta", "caption" }
local RULE_MAX = 6 -- an Image whose smaller brush side is this or less is a rule

-- Survey 3.2 and 3.3 (short class names): world-space and anchored widgets, the fades, the art the rule must skip.
local KEPT = {}
for _, n in ipairs({
    "SnowcatFuel_C", "HelicopterFuel_C", "SnowmobileFuel_C", "HelicopterFuelPublic_C", "SnowcatFuelWidget_C", "HeliCam_C",
    "WBP_Nameplate_C", "Waypoint1_C", "Interact_HUD_New_C", "Distance_Hud_Assimilate_C", "Modular_ObjectiveComplete2_C",
    "Computer_OS_Main_Tower1_C", "FolderTemplate_C", "TowerIslandContent1_C",
    "Black_C", "FadeIn_C", "FadeOut_C", "UI_Fade_C", "MimicVisionFlash_C", "W_Hex_Element_C",
    -- UI design system story 36: the create-world enemy cards (their icon is drawn by a sibling Image the card button's
    -- filled flat style would cover; Custom Game Settings owns the card look)
    "EnemySlot_Button_C", "BatSlot_Button1_C",
}) do KEPT[n] = true end

local S = { known = {}, order = {}, queue = {}, styled = {}, empties = {}, skip = {}, theme = nil, n = 0, started = false, stopped = false,
    noticed = 0, styledN = 0, restoredN = 0, dropped = 0, rewalks = 0 }
RS._S = S

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end

-- ---------------------------------------------------------------- pure classifiers (bad input never raises)

-- Whether a material path is one of the game's worn panel or strip materials.
function RS._isWorn(path)
    if type(path) ~= "string" then return false end
    for _, m in ipairs(WORN) do
        if path:find(m, 1, true) then return true end
    end
    return false
end

-- The last path segment of a class path ("/Game/X/Y.Y_C" -> "Y_C"), nil for anything else.
local function shortOf(classPath)
    if type(classPath) ~= "string" then return nil end
    return classPath:match("([^%./]+)$")
end

-- Whether a user widget of class classPath (short: its class name, derived from the path when omitted) is left alone:
-- a mod's or core's, the Journal's, on the keep list, or a host-table screen's. Anything that is not a string is kept (the
-- safe answer).
function RS._isKept(classPath, short)
    if type(classPath) ~= "string" or classPath == "" then return true end
    if classPath:sub(1, #MOD_PREFIX) == MOD_PREFIX or classPath:sub(1, #JOURNAL_PREFIX) == JOURNAL_PREFIX then return true end
    if type(short) ~= "string" or short == "" then short = shortOf(classPath) end
    if short == nil or KEPT[short] then return true end
    for _, spec in pairs(C.LOOK_SCREENS) do
        if shortOf(spec.class) == short then return true end
    end
    return false
end

-- The type role whose size is nearest to size (the first of windowTitle, rowTitle, value, meta, caption on a tie), or nil
-- for a size that is not a positive number or roles without sizes. roles: a theme's type table.
function RS._roleFor(size, roles)
    if type(size) ~= "number" or size ~= size or size <= 0 or size == math.huge or type(roles) ~= "table" then return nil end
    local best, bestD
    for _, name in ipairs(ROLE_ORDER) do
        local r = roles[name]
        local rs = type(r) == "table" and r.size or nil
        if type(rs) == "number" and rs == rs then
            local d = math.abs(rs - size)
            if bestD == nil or d < bestD then best, bestD = name, d end
        end
    end
    return best
end

-- "rule" for an Image whose smaller brush side is 6 or less, else "panel" (also for sizes that can't be read).
function RS._imageKind(w, h)
    if type(w) ~= "number" or type(h) ~= "number" or w ~= w or h ~= h or w <= 0 or h <= 0 then return "panel" end -- unset or layout-sized: a panel
    return math.min(w, h) <= RULE_MAX and "rule" or "panel"
end

-- ---------------------------------------------------------------- reading widgets (game thread, each guarded)

local function resPath(fn)
    local ok, res = pcall(fn)
    if not (ok and C.valid(res)) then return nil end
    return X.pathKey(res)
end
local function isUserWidget(w)
    local ok, t = pcall(function() return w.WidgetTree end)
    return ok and C.valid(t)
end
local function classPathOf(w)
    local ok, p = pcall(function() return C.pathOf(w:GetClass()) end)
    return ok and type(p) == "string" and p or nil
end
local function inWidgetComponent(w)
    local ok, outer = pcall(function() return w:GetOuter() end)
    if not (ok and C.valid(outer)) then return false end
    local n = X.classNameOf(outer)
    return type(n) == "string" and n:find("WidgetComponent", 1, true) ~= nil
end

local KINDS = { Border = "border", Image = "image", Button = "button", TextBlock = "text", CheckBox = "check" }

-- The candidates under the user widget's root, depth-first in display order (bounded WALK_MAX widgets, WALK_DEPTH levels;
-- nested user widgets are not entered: each is noticed by itself). { border, image, button, text } lists of { name, w }
-- (valid only in this call; check = the check boxes), and the signature: widgets seen plus every panel's child count.
local function walk(root)
    local out = { border = {}, image = {}, button = {}, text = {}, check = {} }
    local sig, seen = 0, 0
    local ws, ds = { root }, { 0 }
    while #ws > 0 and seen < WALK_MAX do
        local w, d = ws[#ws], ds[#ds]
        ws[#ws], ds[#ds] = nil, nil
        seen = seen + 1
        local kind = KINDS[X.classNameOf(w) or ""]
        if kind then
            local nm = X.nameOf(w)
            if nm then out[kind][#out[kind] + 1] = { nm, w } end
        end
        if d < WALK_DEPTH and not (d > 0 and isUserWidget(w)) then
            local n = X.childCountOf(w)
            sig = sig + n
            for i = n - 1, 0, -1 do
                local c = X.childAt(w, i)
                if c then ws[#ws + 1], ds[#ds + 1] = c, d + 1 end
            end
        end
    end
    return out, sig + seen
end

-- ---------------------------------------------------------------- applying (each change recorded first, each set guarded)

local function readLinearOf(fn)
    local okR, v = pcall(function()
        local c = fn()
        local r, g, b, a = tonumber(c.R), tonumber(c.G), tonumber(c.B), tonumber(c.A)
        if r and g and b and a then return { r = r, g = g, b = b, a = a } end
    end)
    return okR and v or nil
end

local function styleBorder(rec, nm, b, gs)
    if rec.savedKey[nm] then return false end
    local path = resPath(function() return b.Background.ResourceObject end)
    if not RS._isWorn(path) then return false end
    local old = readLinearOf(function() return b.BrushColor end)
    if not old then return false end
    rec.refs[nm] = X.pathKey(b)
    X.record(rec, { key = nm, kind = "border", name = nm, color = old, res = path })
    X.try(HOST, "flattening " .. nm, function()
        C.count(); b:SetBrushFromMaterial(nil)
        C.count(); b:SetBrushColor(X.lin(gs.panel))
    end)
    return true
end

local function styleImage(rec, nm, img, gs)
    if rec.savedKey[nm] then return false end
    local path = resPath(function() return img.Brush.ResourceObject end)
    if not RS._isWorn(path) then return false end
    local okS, sz = pcall(function() return { tonumber(img.Brush.ImageSize.X), tonumber(img.Brush.ImageSize.Y) } end)
    local col = (okS and RS._imageKind(sz[1], sz[2]) or "panel") == "rule" and gs.rule or gs.panel
    rec.refs[nm] = X.pathKey(img)
    X.flatImage(rec, HOST, nm, img, nil, col)
    return rec.savedKey[nm] == true
end

local function styleButton(rec, nm, btn, th, ownerClass)
    if rec.savedKey[nm .. "#style"] then return false end
    local path = resPath(function() return btn.WidgetStyle.Normal.ResourceObject end)
    if not RS._isWorn(path) then return false end
    local arch = ownerClass and C.found(ownerClass .. ":WidgetTree." .. nm) or nil
    if not (arch and C.alive(arch)) then
        C.warnOnce("game restyle archetype " .. tostring(ownerClass) .. "|" .. nm, "game restyle: the button '%s' of %s has no archetype; it is not styled", nm, tostring(ownerClass))
        return false
    end
    local cdo = X.cdoOf("button")
    if not cdo then return false end
    rec.refs[nm] = X.pathKey(btn)
    X.record(rec, { key = nm .. "#style", kind = "bstyle", name = nm, archetype = ownerClass .. ":WidgetTree." .. nm })
    return X.try(HOST, "styling " .. nm, function()
        C.count(); cdo:StyleFlat(btn, table.unpack(TH.flatArgs(th.buttonStyle.standard, false)))
    end)
end

-- Colour only: the text's role is the one whose size is nearest; font and size stay the game's, so the record keeps no
-- face (the restore puts the colour back and sets no font).
local function styleText(rec, nm, tb, th)
    if rec.savedKey[nm] then return false end
    local f = X.readFont(tb)
    if not (f and f.face and f.size) then return false end
    local role = th.type[RS._roleFor(f.size, th.type) or ""]
    local old = X.readTextColor(tb)
    if not (role and old) then return false end
    rec.refs[nm] = X.pathKey(tb)
    X.record(rec, { key = nm, kind = "text", name = nm, font = { size = f.size, spacing = f.spacing }, color = old })
    X.try(HOST, "colouring " .. nm, function() C.count(); tb:SetColorAndOpacity(X.slate(role.color)) end)
    return true
end

local CHECK_BRUSHES = { "UncheckedImage", "UncheckedHoveredImage", "UncheckedPressedImage", "CheckedImage",
    "CheckedHoveredImage", "CheckedPressedImage", "UndeterminedImage", "UndeterminedHoveredImage", "UndeterminedPressedImage" }

-- A check box's nine brushes (texture, tint, image size) as one string; nil when any of it can't be read.
local function checkBrushes(box)
    local ok, s = pcall(function()
        local parts = {}
        for _, k in ipairs(CHECK_BRUSHES) do
            local b = box.WidgetStyle[k]
            local res, c = b.ResourceObject, b.TintColor.SpecifiedColor
            parts[#parts + 1] = string.format("%s %.4f %.4f %.4f %.4f %.2f %.2f", C.valid(res) and X.pathKey(res) or "-",
                c.R, c.G, c.B, c.A, b.ImageSize.X, b.ImageSize.Y)
        end
        return table.concat(parts, "|")
    end)
    return ok and s or nil
end

local function checkArchetype(ownerClass, nm)
    local path = ownerClass and (ownerClass .. ":WidgetTree." .. nm) or nil
    local arch = path and C.found(path) or nil
    if arch and C.alive(arch) then return arch, path end
end

-- A check box the game adds at runtime has no archetype of its own: another check box's of the same window stands in,
-- only when its brushes equal this box's, so the restore puts back what was there.
local function styleCheck(rec, nm, box, th, ownerClass, siblings)
    if rec.savedKey[nm .. "#checkbox"] then return end
    local arch, path = checkArchetype(ownerClass, nm)
    if not arch then
        local mine = checkBrushes(box)
        for _, e in ipairs(mine and siblings or {}) do
            local other, otherPath = checkArchetype(ownerClass, e[1])
            if other and checkBrushes(other) == mine then path = otherPath break end
        end
    end
    if not path then
        C.warnOnce("game restyle archetype " .. tostring(ownerClass) .. "|" .. nm, "game restyle: the check box '%s' of %s has no archetype; it is not styled", nm, tostring(ownerClass))
        return
    end
    rec.refs[nm] = X.pathKey(box)
    if X.styleCheckBox(rec, HOST, th, nm, box, path) then rec.checks = (rec.checks or 0) + 1 end
end

-- Styles what the walk found in rec's window. Returns the number of worn pieces styled this call (panels, rules,
-- buttons); texts are styled only in a window (this call styled a piece, or an earlier one did).
local function applyWalk(rec, found, th, ownerClass)
    local gs, n = th.gameScreen, 0
    for _, e in ipairs(found.border) do if styleBorder(rec, e[1], e[2], gs) then n = n + 1 end end
    for _, e in ipairs(found.image) do if styleImage(rec, e[1], e[2], gs) then n = n + 1 end end
    for _, e in ipairs(found.button) do if styleButton(rec, e[1], e[2], th, ownerClass) then n = n + 1 end end
    if n > 0 or #rec.saved > (rec.checks or 0) then
        for _, e in ipairs(found.text) do styleText(rec, e[1], e[2], th) end
    end
    for _, e in ipairs(found.check) do styleCheck(rec, e[1], e[2], th, ownerClass, found.check) end
    return n
end

-- Story 11's rule inside any window: every UI_Button_Master_C found by class takes core's menu button style (look.lua's
-- styleMenuButtons on this window's own record; a style class neither the game's nor core's is skipped with one WARN).
-- Returns the number of buttons styled.
local function styleMaster(rec, th)
    X.styleMenuButtons(rec, HOST, th, { buttons = { byClass = true } })
    return #(rec.mbuttons or {})
end

-- ---------------------------------------------------------------- the list of noticed paths

local function removePath(p)
    S.known[p], S.styled[p] = nil, nil
    for i, q in ipairs(S.order) do
        if q == p then table.remove(S.order, i) break end
    end
end

local function restoreRec(rec)
    local n = 0
    for i = #rec.saved, 1, -1 do
        X.restoreOp(rec, HOST, rec.saved[i])
        n = n + 1
    end
    S.restoredN = S.restoredN + n
    return n
end

local function dropOne()
    for _, p in ipairs(S.order) do
        if not S.styled[p] then removePath(p) S.dropped = S.dropped + 1 return end
    end
    local p = S.order[1]
    if p then
        local rec = S.styled[p]
        if rec then pcall(restoreRec, rec) end
        removePath(p)
        S.dropped = S.dropped + 1
    end
end

-- Remembers a user widget's path for the tick. Refuses (false) anything that is not a non-empty string, a default
-- object, an object inside a game asset package (a path under /Game/, such as a class's WidgetTree archetype: a template
-- the engine loads with the class, never a window anyone sees; a live widget is made at runtime, in /Engine/Transient) and
-- a path already known. UI design system story 35: those templates (hundreds, all loaded with the title menu) filled the
-- list before the live pages were handled, and the oldest path went first, which is the menu's own pages.
function RS._notice(path)
    if type(path) ~= "string" or path == "" or path:find("Default__", 1, true) or path:sub(1, #GAME_PREFIX) == GAME_PREFIX or S.known[path] then return false end
    if #S.order >= CAP then dropOne() end
    S.known[path] = true
    S.order[#S.order + 1] = path
    -- under Auto or Nightmare nothing drains it; a switch seeds again. Release 15 polish story 2: a window made while a backlog
    -- (the seed of a theme switch: every widget noticed so far, the title menu's two thousand) is still being worked off goes
    -- in front of it (at most FRONT_MAX per tick), so a popup (the Public dialog of Create World) is styled within a tick or
    -- two, not after the backlog
    -- A flood (the title menu's page, built in one go) stays first come, first served: only the first FRONT_MAX notices of a tick
    -- go in front, so the page made first is still styled first (story 35).
    if S.theme ~= nil then
        if S.tickAt ~= S.n then S.tickAt, S.tickFront = S.n, 0 end
        S.tickFront = S.tickFront + 1
        if S.tickFront <= FRONT_MAX then table.insert(S.queue, 1, path) else S.queue[#S.queue + 1] = path end
    end
    S.noticed = S.noticed + 1
    return true
end

local function seed()
    local ok, all = pcall(FindAllOf, "UserWidget")
    if not (ok and type(all) == "table") then return end
    for _, w in ipairs(all) do
        -- story 30: FindAllOf also returns widgets the game is destroying; nothing of one is read before it is proved alive
        local okP, p = false, nil
        if C.alive(w) then
            local cp = classPathOf(w)
            if not (cp and S.skip[cp]) then okP, p = pcall(C.pathOf, w) end
        end
        if okP then RS._notice(p) end
    end
end

-- ---------------------------------------------------------------- per widget

-- Handles one noticed path: "styled", or "drop" (gone, kept, or not a window).
local function process(p, th)
    local w = X.find(p)
    if not w then return "drop" end
    local classPath = classPathOf(w)
    if classPath and S.skip[classPath] then return "drop" end
    if RS._isKept(classPath, X.classNameOf(w)) then
        if classPath then S.skip[classPath] = true end
        return "drop"
    end
    if inWidgetComponent(w) then return "drop" end
    local root = X.rootOf(w)
    if not root then return "drop" end
    local rec = X.newRecord(p, HOST)
    local found, sig = walk(root)
    rec.sig, rec.nextN, rec.classPath = sig, S.n + REWALK_EVERY, classPath
    S.styled[p] = rec -- kept before the first set: a fault part-way still restores what was recorded
    local n = applyWalk(rec, found, th, classPath) + styleMaster(rec, th)
    if n == 0 and #rec.saved == 0 then
        S.styled[p] = nil
        if classPath then -- the same class again and again with no worn piece: not a window; its later instances are skipped unseen
            S.empties[classPath] = (S.empties[classPath] or 0) + 1
            if S.empties[classPath] >= SKIP_AFTER then S.skip[classPath] = true end
        end
        return "drop"
    end
    S.styledN = S.styledN + 1
    return "styled"
end
RS._process = function(p, th)
    if X == nil or type(p) ~= "string" or type(th) ~= "table" then return false end
    local ok, r = pcall(process, p, th)
    return ok and r == "styled"
end

-- A styled window walked again: new children styled; the window gone: its record dropped (nothing set).
local function rewalk(p, rec, th)
    rec.nextN = S.n + REWALK_EVERY
    local w = X.find(p)
    if not w then removePath(p) return end
    local root = X.rootOf(w)
    if not root then return end
    S.rewalks = S.rewalks + 1
    local found, sig = walk(root)
    if sig == rec.sig then return end
    rec.sig = sig
    applyWalk(rec, found, th, rec.classPath)
    styleMaster(rec, th)
end

-- Every styled window back to the game's look, the lists emptied (a later seed finds them again); the number of properties.
local function restoreAll()
    local n = 0
    local paths = {}
    for p in pairs(S.styled) do paths[#paths + 1] = p end
    for _, p in ipairs(paths) do
        local rec = S.styled[p]
        local ok, k = pcall(restoreRec, rec)
        if ok then n = n + k else C.warnOnce("game restyle restore", "game restyle: putting a window back failed: %s", firstLine(k)) end
        removePath(p)
    end
    return n
end

-- ---------------------------------------------------------------- core's tick

-- Core's tick (look.lua GL._coreTick). Never raises. Under the setting's frame theme: new paths styled (at most PER_TICK),
-- styled windows walked again about once a second; any other setting: everything restored, nothing walked.
function RS.tick()
    if X == nil or S.stopped or not S.started then return end
    S.n = S.n + 1
    local name = C.playerTheme()
    local th = name and TH.themes[name] or nil
    if not (th and th.gameScreen.frame) then
        if S.theme ~= nil then restoreAll() S.theme = nil end
        S.queue = {}
        return
    end
    if S.theme ~= name then
        if S.theme ~= nil then restoreAll() end
        S.theme = name
        S.queue = {} -- every path noticed so far (under Auto none was queued) is handled again, then the live ones are seeded
        for _, q in ipairs(S.order) do S.queue[#S.queue + 1] = q end
        seed()
    end
    -- story 35: a backlog (the title menu makes about two thousand widgets at once) is worked off within a time budget, so its
    -- pages are styled within seconds of the menu appearing
    local t0, handled = os.clock(), 0
    while handled < PER_TICK or os.clock() - t0 < TICK_BUDGET do
        local p = table.remove(S.queue, 1)
        if p == nil then break end
        handled = handled + 1
        if S.known[p] and not S.styled[p] then
            local ok, r = pcall(process, p, th)
            if not ok then
                C.warnOnce("game restyle process", "game restyle: styling a window failed: %s", firstLine(r))
                if S.styled[p] then pcall(restoreRec, S.styled[p]) end
                removePath(p)
            elseif r == "drop" then
                removePath(p)
            end
        end
    end
    for _, rec in pairs(S.styled) do -- the master buttons' focus variant (one read per button)
        if rec.mbuttons and #rec.mbuttons > 0 then
            local okM, errM = pcall(X.menuFocusTick, rec, HOST, th)
            if not okM then C.warnOnce("game restyle focus", "game restyle: the buttons' focus look failed: %s", firstLine(errM)) end
        end
    end
    local due = {}
    for p, rec in pairs(S.styled) do
        if rec.nextN <= S.n then due[#due + 1] = p end
        if #due >= REWALKS_PER_TICK then break end
    end
    for _, p in ipairs(due) do
        local rec = S.styled[p]
        if rec then
            local ok, err = pcall(rewalk, p, rec, th)
            if not ok then C.warnOnce("game restyle rewalk", "game restyle: walking a window again failed: %s", firstLine(err)) end
        end
    end
end

-- Starts noticing (look.lua startCore, once, on the game thread): NotifyOnNewObject on every user widget, keeping paths
-- only, and one seed of the widgets that exist already. True when it runs.
function RS.start()
    if X == nil or S.started then return S.started end
    S.started, S.stopped = true, false
    local okN, errN = pcall(NotifyOnNewObject, "/Script/UMG.UserWidget", function(obj)
        pcall(function()
            if S.stopped then return end
            RS._notice(C.pathOf(obj))
        end)
        return false
    end)
    if not okN then C.warnOnce("game restyle notify", "game restyle: NotifyOnNewObject failed (%s); Nucleus doesn't restyle other game windows", firstLine(errN)) end
    seed()
    return true
end

-- Core's unload (look.lua stopCore): every styled window back, noticing stopped. Returns the number of properties put back.
function RS.stop()
    if S.stopped then return 0 end
    S.stopped = true
    local n = X ~= nil and restoreAll() or 0
    S.known, S.order, S.queue, S.styled, S.theme = {}, {}, {}, {}, nil
    S.empties, S.skip = {}, {}
    return n
end

-- look.lua's helpers (GL._x). Called once when look.lua loads.
function RS.bind(x) X = x end

-- Unit tests: forget everything (also what a fresh start would).
function RS._reset()
    S.known, S.order, S.queue, S.styled, S.theme = {}, {}, {}, {}, nil
    S.empties, S.skip = {}, {}
    S.n, S.started, S.stopped = 0, false, false
end

return RS
