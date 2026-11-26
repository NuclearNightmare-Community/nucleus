-- UI design system story 5 (CAP-6, CAP-8; feature ui.game.tabs.theme): a game screen restyled in place. Internal; no
-- public functions of its own: a mod names a theme only (core.ui.game.tabs.create's theme), and the player's Theme
-- setting reaches every game screen core has a host table for (common.lua C.GAME_SCREENS[host].look; Create World
-- today).
--
-- Who restyles: the Lua state that owns the screen's game tab bar (the owner: the mod that created it), on its bar's
-- every arrange (an open, a switch) and the screen's 500 ms tick; with no owner and the setting on Nightmare or Nucleus,
-- core's own Lua state (GL.startCore, from main.lua: its own 100 ms loop over the screen's weak handle). The theme is
-- C.themeNameOfHost(host): the setting (not Auto) as read at the open, else the owner's theme, else nightmare.
--
-- What a theme with gameScreen.frame (nucleus) changes, by widget name from the host table, each recorded first:
--   the CONFIGURE panel's worn background off and a flat gameScreen.panel instead; the eyebrow and title in the theme's
--   eyebrow and windowTitle roles; each option row's title in rowTitle, its picker's value in value (its ScaleBox no
--   longer scales it up), its worn strip off (gameScreen.strip) and its picker arrows in gameScreen.arrow, the accent
--   (arrowHot) while hovered or focused; the band of the row holding keyboard or pad focus (gameScreen.rowFocus, solid)
--   on the focus tick. nightmare (frame false) changes none of the game's looks.
-- Under every theme, the owner's or core's: the scrolling body's bottom padding grows to the footer's height (with the
-- key-hint bar in it), so no row is drawn under SAVE WORLD PRESET; the body scrolls instead (CW note 4).
-- A widget missing on the open screen is skipped with one WARN per name; every set is guarded.
--
-- Restore: every recorded property is put back (the newest first) when the theme changes on the same open, when the
-- owner's bar is removed, and when the owner unloads (GL._unload from client.lua's OnUnload chain) while the screen is
-- open; a widget already gone is skipped. Records hold plain values and object paths only, per screen open.
local BASE = (...):gsub("%.ui%.game%.look$", "")
local C = require(BASE .. ".ui.common")
local A = require(BASE .. ".ui.assets")
local TH = require(BASE .. ".ui.theme")

local GL = {}
local WALK_MAX, WALK_DEPTH = 4096, 32
local FONT_FACES = { ExtraBold = true, SemiBold = true, Medium = true, Regular = true }
local S = { applies = 0, restores = 0, restored = 0, skipped = 0, fits = 0, bands = 0, arrows = 0, failures = 0, coreApplies = 0 }
GL._S = S
local R = {} -- host -> { path, theme, frame, saved = { op, ... }, savedKey = { key -> true }, refs = { key -> ref }, missing, partial }

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
local function lin(c) return { R = c.r, G = c.g, B = c.b, A = c.a } end
local function slate(c) return { SpecifiedColor = { R = c.r, G = c.g, B = c.b, A = c.a }, ColorUseRule = 0 } end
local function nameOf(w)
    local ok, n = pcall(function() return w:GetFName():ToString() end)
    return ok and type(n) == "string" and n or nil
end
local function classNameOf(w)
    local ok, n = pcall(function() return w:GetClass():GetFName():ToString() end)
    return ok and type(n) == "string" and n or nil
end
GL._nameOf, GL._classNameOf = nameOf, classNameOf

-- ---------------------------------------------------------------- pure

-- The face of a game font asset's name ("AlumniSans-Medium_Font" -> "Medium"), nil for any other font.
function GL._faceOf(fontName)
    if type(fontName) ~= "string" then return nil end
    local f = fontName:match("^AlumniSans%-(%a+)_Font$")
    return (f and FONT_FACES[f]) and f or nil
end

-- The body's bottom padding that keeps its visible bottom above the footer (pure): the footer's height, its own
-- bottom padding and the gap; never less than the game's own padding (the body only ever gets shorter).
function GL._fitPad(orig, footerH, footerBottom, gap)
    local want = (tonumber(footerH) or 0) + (tonumber(footerBottom) or 0) + (tonumber(gap) or 0)
    orig = tonumber(orig) or 0
    if want < orig then return orig end
    return math.floor(want * 10 + 0.5) / 10
end

-- A record's operations for the restore, newest first (pure: the unit tests check the order and the dedupe).
function GL._newRecord(path, host)
    return { path = path, host = host, theme = nil, saved = {}, savedKey = {}, refs = {}, missing = {}, partial = false }
end
-- Records op (a table { key, kind, ... }) once per key; returns whether it was new.
function GL._record(r, op)
    if r.savedKey[op.key] then return false end
    r.savedKey[op.key] = true
    r.saved[#r.saved + 1] = op
    return true
end

-- ---------------------------------------------------------------- finding widgets (game thread)

local function childCountOf(w)
    local ok, n = pcall(function() return w:GetChildrenCount() end)
    return ok and tonumber(n) or 0
end
local function childAt(w, i)
    local ok, c = pcall(function() return w:GetChildAt(i) end)
    return ok and C.valid(c) and c or nil
end
-- The widgets named in want (name -> true) under root, depth-first, the first of each name; user widgets are not
-- entered (no children). Bounded: WALK_MAX widgets, WALK_DEPTH levels.
local function findNamed(root, want)
    local left = 0
    for _ in pairs(want) do left = left + 1 end
    local found = {}
    local ws, ds = { root }, { 0 }
    local seen = 0
    while #ws > 0 and left > 0 and seen < WALK_MAX do
        local w, d = ws[#ws], ds[#ds]
        ws[#ws], ds[#ds] = nil, nil
        seen = seen + 1
        local nm = nameOf(w)
        if nm and want[nm] and not found[nm] then found[nm] = w; left = left - 1 end
        if d < WALK_DEPTH then
            for i = childCountOf(w) - 1, 0, -1 do
                local c = childAt(w, i)
                if c then ws[#ws + 1], ds[#ds + 1] = c, d + 1 end
            end
        end
    end
    return found
end
GL._findNamed = findNamed

local function rootOf(obj)
    local ok, root = pcall(function() return obj.WidgetTree.RootWidget end)
    return ok and C.valid(root) and root or nil
end

-- Every name the host table's look uses on the screen (the top level: no picker parts).
local function screenNames(look)
    local out = {}
    for _, k in ipairs({ "panel", "background", "scroll", "body", "footer", "save" }) do if look[k] then out[look[k]] = true end end
    for _, t in ipairs(look.texts or {}) do out[t[1]] = true end
    for _, row in ipairs(look.rows or {}) do
        out[row.row] = true
        if row.label then out[row.label] = true end
        if row.strip then out[row.strip] = true end
        if row.control then out[row.control] = true end
    end
    return out
end
GL._screenNames = screenNames

local function deref(r)
    if not r then return nil end
    local ok, w = pcall(C.deref, r)
    return ok and w or nil
end
-- The game's widgets are kept by their object path (C.pathOf), not as weak handles, and found again with
-- StaticFindObject (a hash hit while the object exists; callers only look while the record's screen is the open one,
-- so a miss, a scan, is rare). VM, story 5: a weak handle of a widget that never had one allocates its serial number
-- through UE4SS (a soft object reference); about ninety of those in one tick crashed once in that path.
local function find(p)
    if type(p) ~= "string" then return nil end
    return C.found(p)
end
local function pathKey(w)
    local ok, p = pcall(C.pathOf, w)
    return ok and type(p) == "string" and p or nil
end

-- The record's widgets on the open screen s, found once per open (one bounded walk) and kept by path. A name
-- not found is warned once per Lua state and not looked for again in that open.
local function ensureFound(r, host, s)
    if r.walked then return end
    r.walked = true
    local spec = C.GAME_SCREENS[host]
    local look = spec and spec.look
    if not look then return end
    local root = rootOf(s)
    if not root then return end
    local want = screenNames(look)
    local found = findNamed(root, want)
    for nm in pairs(want) do
        local w = found[nm]
        if w then
            r.refs[nm] = pathKey(w)
        else
            r.missing[nm] = true
            C.warnOnce("game look missing " .. host .. "|" .. nm, "game look %s: '%s' is not on the open screen (after a game patch?); that piece is not styled", host, nm)
        end
    end
end

-- The live widget named nm on the record's open (valid only in this call), or nil.
local function widget(r, nm)
    if not nm then return nil end
    return find(r.refs[nm])
end
-- A part of a picker (a MultipleSelectBox_C: a user widget, walked from its own tree), kept as "<picker>/<part>".
local function part(r, host, pickerName, partName)
    local key = pickerName .. "/" .. partName
    local w = find(r.refs[key])
    if w then return w end
    if r.missing[key] then return nil end
    local pk = widget(r, pickerName)
    if not pk then return nil end
    local root = rootOf(pk)
    local found = root and findNamed(root, { [partName] = true })[partName] or nil
    if not found then
        r.missing[key] = true
        if classNameOf(pk) == ((C.GAME_SCREENS[host].look.picker or {}).class) then
            C.warnOnce("game look missing " .. host .. "|" .. key, "game look %s: the picker '%s' has no '%s' (after a game patch?); it is not styled", host, pickerName, partName)
        end
        return nil
    end
    r.refs[key] = pathKey(found)
    return found
end
GL._part = part

-- ---------------------------------------------------------------- reading and setting (each guarded)

local function readLinear(c)
    local r, g, b, a = tonumber(c.R), tonumber(c.G), tonumber(c.B), tonumber(c.A)
    if not (r and g and b and a) then return nil end
    return { r = r, g = g, b = b, a = a }
end
local function readTextColor(tb)
    local ok, v = pcall(function() return readLinear(tb.ColorAndOpacity.SpecifiedColor) end)
    return ok and v or nil
end
local function readImageColor(img)
    local ok, v = pcall(function() return readLinear(img.ColorAndOpacity) end)
    return ok and v or nil
end
local function readFont(tb)
    local ok, v = pcall(function()
        local f = tb.Font
        local face = nil
        pcall(function() face = GL._faceOf(f.FontObject:GetFName():ToString()) end)
        return { face = face, size = tonumber(f.Size), spacing = tonumber(f.LetterSpacing) or 0 }
    end)
    return ok and v or nil
end
local function setFont(tb, face, size, spacing)
    local font = A.get("font:" .. face)
    if not font then return false end
    C.count(); tb:SetFont({ FontObject = font, Size = size, TypefaceFontName = FName("Default"), LetterSpacing = spacing or 0 })
    return true
end

-- A guarded call: one WARN per (host, what) on a failure. Returns ok.
local function try(host, what, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        S.failures = S.failures + 1
        C.warnOnce("game look " .. host .. "|" .. what, "game look %s: %s failed: %s", host, what, firstLine(err))
    end
    return ok
end

-- Role look onto a TextBlock (font, size, tracking, colour), the old values recorded under key.
local function styleText(r, host, key, tb, role)
    local oldF, oldC = readFont(tb), readTextColor(tb)
    if not (oldF and oldC) then return end
    GL._record(r, { key = key, kind = "text", name = key, font = oldF, color = oldC })
    if not try(host, "styling " .. key, function()
        if not setFont(tb, role.font, role.size, role.tracking) then r.partial = true end
        C.count(); tb:SetColorAndOpacity(slate(role.color))
    end) then return end
end

-- An Image drawn as a flat colour (its material off), the old colour and material key recorded.
local function flatImage(r, host, key, img, matKey, col)
    local old = readImageColor(img)
    if not old then return end
    -- the Image's own material by path (put back as it was); matKey only when that path can't be read
    local okR, res = pcall(function() return img.Brush.ResourceObject end)
    local resPath = (okR and C.valid(res)) and pathKey(res) or nil
    GL._record(r, { key = key, kind = "image", name = key, color = old, mat = matKey, res = resPath })
    try(host, "flattening " .. key, function()
        C.count(); img:SetBrushResourceObject(nil)
        C.count(); img:SetColorAndOpacity(lin(col))
    end)
end

-- ---------------------------------------------------------------- apply / restore

local function applyFrame(r, host, s, th)
    local look = C.GAME_SCREENS[host].look
    local gs, ty = th.gameScreen, th.type
    local bg = widget(r, look.background)
    if bg then flatImage(r, host, look.background, bg, "panel", gs.panel) end
    for _, t in ipairs(look.texts or {}) do
        local tb = widget(r, t[1])
        if tb and ty[t[2]] then styleText(r, host, t[1], tb, ty[t[2]]) end
    end
    -- the title block as the standard panel places it (VM, story 5: the game's title ended 26 units above the panel):
    -- the eyebrow at panel.titleTop, the title eyebrowGap under the eyebrow's height, each at its own left
    local eb, tt
    for _, t in ipairs(look.texts or {}) do
        if t[2] == "eyebrow" then eb = widget(r, t[1]) elseif t[2] == "windowTitle" then tt = widget(r, t[1]) end
    end
    local function place(key, w, y)
        local okP, pos = pcall(function() local v = w.Slot:GetPosition() return { X = tonumber(v.X), Y = tonumber(v.Y) } end)
        if not (okP and pos and pos.X and pos.Y) then return end
        GL._record(r, { key = key .. "#pos", kind = "pos", name = key, pos = { X = pos.X, Y = pos.Y } })
        try(host, "placing the title block", function() C.count(); w.Slot:SetPosition({ X = pos.X, Y = y }) end)
    end
    if eb and tt then
        local okH, ebH = pcall(function() C.count(); eb:ForceLayoutPrepass() local d = eb:GetDesiredSize() return tonumber(d.Y) end)
        if okH and ebH and ebH > 0 and ebH < 200 then
            local pnl = th.panel
            place(GL._nameOf(eb), eb, pnl.titleTop)
            place(GL._nameOf(tt), tt, pnl.titleTop + ebH + pnl.eyebrowGap)
        end
    end
    local pk = look.picker or {}
    for _, row in ipairs(look.rows or {}) do
        local lb = widget(r, row.label)
        if lb then styleText(r, host, row.label, lb, ty.rowTitle) end
        local st = widget(r, row.strip)
        if st then flatImage(r, host, row.strip, st, "strip", gs.strip) end
        local ctl = widget(r, row.control)
        if ctl and classNameOf(ctl) == pk.class then
            local v = part(r, host, row.control, pk.value)
            if v then styleText(r, host, row.control .. "/" .. pk.value, v, ty.value) end
            local sb = pk.scale and part(r, host, row.control, pk.scale)
            if sb then
                local okD, dir = pcall(function() return tonumber(sb.StretchDirection) end)
                if okD and dir then
                    GL._record(r, { key = row.control .. "/" .. pk.scale, kind = "stretch", name = row.control .. "/" .. pk.scale, value = dir })
                    try(host, "the picker scale", function() C.count(); sb:SetStretchDirection(1) end) -- DownOnly: never larger
                end
            end
            for _, an in ipairs(pk.arrows or {}) do
                local b = part(r, host, row.control, an)
                if b then
                    local okB, old = pcall(function() return readLinear(b.BackgroundColor) end)
                    if okB and old then
                        GL._record(r, { key = row.control .. "/" .. an, kind = "button", name = row.control .. "/" .. an, color = old })
                        try(host, "the picker arrows", function() C.count(); b:SetBackgroundColor(lin(gs.arrow)) end)
                    end
                end
            end
        end
    end
end

-- The scrolling body's bottom padding fitted to the footer (any theme). Re-checked on every sync (the key-hint bar joins
-- the footer after the open).
local function fit(r, host, th)
    local look = C.GAME_SCREENS[host].look
    local sc, ft = widget(r, look.scroll), widget(r, look.footer)
    if not (sc and ft) then return end
    local okH, fh = pcall(function() C.count(); ft:ForceLayoutPrepass(); local d = ft:GetDesiredSize() return tonumber(d.Y) end)
    local okB, fb = pcall(function() return tonumber(ft.Slot.Padding.Bottom) end)
    local okP, pad = pcall(function() local p = sc.Slot.Padding return { Left = tonumber(p.Left), Top = tonumber(p.Top), Right = tonumber(p.Right), Bottom = tonumber(p.Bottom) } end)
    if not (okH and fh and fh > 0 and okP and pad and pad.Bottom) then return end
    local key = look.scroll .. "#pad"
    if not r.savedKey[key] then GL._record(r, { key = key, kind = "pad", name = look.scroll, pad = { Left = pad.Left, Top = pad.Top, Right = pad.Right, Bottom = pad.Bottom } }) end
    local orig
    for _, op in ipairs(r.saved) do if op.key == key then orig = op.pad.Bottom end end
    local want = GL._fitPad(orig, fh, okB and fb or 0, th.gameScreen.footerGap)
    if math.abs(want - pad.Bottom) <= 0.5 then return end
    if try(host, "fitting the body above the footer", function()
        C.count(); sc.Slot:SetPadding({ Left = pad.Left, Top = pad.Top, Right = pad.Right, Bottom = want })
    end) then S.fits = S.fits + 1 end
end

local function restoreOp(r, host, op)
    local w = find(r.refs[op.name])
    if not w then S.skipped = S.skipped + 1 return end
    local ok, err = pcall(function()
        if op.kind == "text" then
            if op.font and op.font.face and op.font.size then setFont(w, op.font.face, op.font.size, op.font.spacing) end
            C.count(); w:SetColorAndOpacity(slate(op.color))
        elseif op.kind == "image" then
            -- the Image's own material by its path, else the theme key's; with neither, the Image is left flat
            -- (its colour too: the old colour on no material would draw a white panel or strip), one WARN
            local mat = op.res and C.found(op.res) or nil
            if not mat and op.mat then mat = A.get("mat:" .. op.mat) end
            if not mat then error("its material could not be found; it stays flat (not its colour either)", 0) end
            C.count(); w:SetBrushResourceObject(mat)
            C.count(); w:SetColorAndOpacity(lin(op.color))
        elseif op.kind == "stretch" then
            C.count(); w:SetStretchDirection(op.value)
        elseif op.kind == "button" then
            C.count(); w:SetBackgroundColor(lin(op.color))
        elseif op.kind == "pad" then
            C.count(); w.Slot:SetPadding(op.pad)
        elseif op.kind == "pos" then
            C.count(); w.Slot:SetPosition(op.pos)
        end
    end)
    if ok then S.restored = S.restored + 1
    else C.warnOnce("game look restore " .. host .. "|" .. op.key, "game look %s: putting '%s' back failed: %s", host, op.key, firstLine(err)) end
end

local function freeRefs(r)
    for k in pairs(r.refs) do r.refs[k] = nil end
end

-- Every recorded property of host back, newest first, on the live screen s when it is still the record's open. The
-- record goes in every case (a gone screen took its widgets with it).
function GL.restore(host, s)
    local r = R[host]
    if not r then return 0 end
    local n = 0
    if s and C.pathOf(s) == r.path then
        S.restores = S.restores + 1
        for i = #r.saved, 1, -1 do restoreOp(r, host, r.saved[i]); n = n + 1 end
        if r.band then r.band = nil end
    end
    freeRefs(r)
    R[host] = nil
    return n
end

-- The screen s of host in theme name (C.themeNameOfHost(host) for the owner; the setting for core's own state). A new
-- open starts a new record; a theme change on the same open restores the old look first. Returns the record.
function GL.sync(host, s, name, noFit)
    local spec = C.GAME_SCREENS[host]
    if not (spec and spec.look and s) then return nil end
    local path = C.pathOf(s)
    local r = R[host]
    if r and r.path ~= path then freeRefs(r) R[host] = nil r = nil end
    if r and r.theme ~= nil and r.theme ~= name then GL.restore(host, s) r = nil end
    if not r then r = GL._newRecord(path, host) R[host] = r end
    local th = TH.themes[name] or TH.themes[TH.DEFAULT]
    ensureFound(r, host, s)
    if th.gameScreen.frame and (r.theme ~= name or r.partial) then
        r.partial = false
        local ok, err = pcall(applyFrame, r, host, s, th)
        if not ok then C.warnOnce("game look apply " .. host, "game look %s: styling the screen failed: %s", host, firstLine(err)) end
        S.applies = S.applies + 1
    end
    r.theme, r.frame = th.name, th.gameScreen.frame
    -- the footer fit only for an owner (its key-hint bar joins the footer); core's own state passes noFit
    local okF, errF = true, nil
    if not noFit then okF, errF = pcall(fit, r, host, th) end
    if not okF then C.warnOnce("game look fit " .. host, "game look %s: fitting the body failed: %s", host, firstLine(errF)) end
    return r
end

-- The theme this state drew host's open screen in with its frame (nucleus), or nil: the audit's "styled host".
function GL.styled(host, s)
    local r = R[host]
    if not (r and r.frame and s and C.pathOf(s) == r.path) then return nil end
    return r.theme
end

-- ---------------------------------------------------------------- the focus look (the owner's key tick, core's loop)

-- The band of the row holding keyboard or pad focus, and the hovered or focused picker arrows in the accent, under a
-- frame theme. rowLook(w, on) (optional): a core row of this state (WBP_<Core>Row) draws its own band. Polled.
function GL.focusTick(host, s, rowLook)
    local r = R[host]
    if not (r and r.frame and s and C.pathOf(s) == r.path) then return end
    local th = TH.themes[r.theme]
    if not th then return end
    local gs = th.gameScreen
    local look = C.GAME_SCREENS[host].look
    local body = widget(r, look.body)
    if not body then return end
    local okF, any = pcall(function() return body:HasFocusedDescendants() end)
    local focusedName, focusedW = nil, nil
    if okF and any == true then
        for i = 0, childCountOf(body) - 1 do
            local c = childAt(body, i)
            local okC, has = pcall(function() return c:HasFocusedDescendants() end)
            if c and okC and has == true then focusedW = c focusedName = nameOf(c) break end
        end
    end
    -- the band (a game row's strip, or a core row's own background)
    local was = r.band
    if focusedName ~= was then
        local byRow = {}
        for _, row in ipairs(look.rows or {}) do byRow[row.row] = row end
        if was then
            local old = byRow[was] and widget(r, byRow[was].strip)
            if old then pcall(function() C.count(); old:SetColorAndOpacity(lin(gs.strip)) end)
            elseif r.bandCore and rowLook then pcall(rowLook, find(r.bandCore), false) end
        end
        r.bandCore = nil
        r.band = focusedName
        if focusedName then
            local row = byRow[focusedName]
            local st = row and widget(r, row.strip)
            if st then
                pcall(function() C.count(); st:SetColorAndOpacity(lin(gs.rowFocus)) end)
                S.bands = S.bands + 1
            elseif rowLook and focusedW then
                local okL, yes = pcall(rowLook, focusedW, true)
                if okL and yes then
                    r.bandCore = pathKey(focusedW)
                    S.bands = S.bands + 1
                end
            end
        end
    end
    -- the arrows of the pickers in the rows the body shows now (the tab shown): the accent while hovered or focused
    -- (two IsHovered / HasKeyboardFocus reads per picker row shown, at most about ten rows)
    local pk = look.picker or {}
    local hot = {}
    local byRowName = r.byRowName
    if not byRowName then
        byRowName = {}
        for _, row in ipairs(look.rows or {}) do byRowName[row.row] = row end
        r.byRowName = byRowName
    end
    for i = 0, childCountOf(body) - 1 do
        local c = childAt(body, i)
        local row = c and byRowName[nameOf(c) or ""]
        local ctl = row and row.control
        if ctl and r.refs[ctl .. "/" .. ((pk.arrows or {})[1] or "")] ~= nil then
            for _, an in ipairs(pk.arrows or {}) do
                local b = find(r.refs[ctl .. "/" .. an])
                if b then
                    local okH, h = pcall(function() return b:IsHovered() or b:HasKeyboardFocus() end)
                    if okH and h then hot[ctl .. "/" .. an] = b end
                end
            end
        end
    end
    r.hot = r.hot or {}
    for k in pairs(r.hot) do
        if not hot[k] then
            local b = find(r.refs[k])
            if b then pcall(function() C.count(); b:SetBackgroundColor(lin(gs.arrow)) end) end
            r.hot[k] = nil
        end
    end
    for k, b in pairs(hot) do
        if not r.hot[k] then
            pcall(function() C.count(); b:SetBackgroundColor(lin(gs.arrowHot)) end)
            r.hot[k] = true
            S.arrows = S.arrows + 1
        end
    end
end

-- ---------------------------------------------------------------- the frame pieces in core's own widgets

local seq = 0
local function construct(outer, path, base)
    local cls = C.found(path)
    if not cls then error(path .. " is not there", 0) end
    seq = seq + 1
    C.count()
    local o = StaticConstructObject(cls, outer, FName(C.NAME .. base .. tostring(C.modTag) .. "_" .. seq))
    if not C.valid(o) then error("constructing " .. path .. " failed", 0) end
    return o
end
local RULE = "GameRule_"
local function isRule(w)
    local n = nameOf(w)
    return n ~= nil and n:find(C.NAME .. RULE, 1, true) == 1
end
GL._isRule = isRule

-- A rule (an Image without a texture, gs.rule, gs.ruleH high) added to a VerticalBox vb of core's panel widget w; a
-- spacer above it when spacerH > 0. Kept once: a vb that already holds a rule is left.
local function addRule(w, vb, gs, spacerH)
    for i = 0, childCountOf(vb) - 1 do
        local c = childAt(vb, i)
        if c and isRule(c) then return false end
    end
    local okT, tree = pcall(function() return w.WidgetTree end)
    local outer = (okT and C.valid(tree)) and tree or w
    if spacerH and spacerH > 0 then
        local sp = construct(outer, "/Script/UMG.Spacer", "GameRuleGap_")
        C.count(); sp:SetSize({ X = 0, Y = spacerH })
        C.count(); vb:AddChild(sp)
    end
    -- the rule is a SizeBox ruleH high holding an Image without a texture (VM, story 5: an Image's own desired size
    -- override didn't apply; it drew at the default brush's 32 units)
    local box = construct(outer, "/Script/UMG.SizeBox", RULE)
    C.count(); box:SetHeightOverride(gs.ruleH)
    C.count(); box:SetVisibility(C.VIS.HitTestInvisible)
    local img = construct(outer, "/Script/UMG.Image", "GameRuleLine_")
    C.count(); img:SetColorAndOpacity(lin(gs.rule))
    C.count(); box:AddChild(img)
    C.count(); vb:AddChild(box)
    return true
end

-- The game tab bar's frame (core's WBP_<Core>Panel w: its HBox holds the tabs): the tabs centred in a gs.tabBar-high bar
-- with the rule under it. Only under a frame theme; returns whether it applied.
function GL.barFrame(w, th)
    local gs = th.gameScreen
    if not gs.frame then return false end
    local hb, vb = w.HBox, w.VBox
    if not (C.valid(hb) and C.valid(vb)) then return false end
    pcall(function()
        C.count(); hb.Slot:SetHorizontalAlignment(2) -- centre
        C.count(); hb.Slot:SetVerticalAlignment(2)
        C.count(); hb.Slot:SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = gs.ruleH })
    end)
    addRule(w, vb, gs, math.max(gs.tabBar - gs.ruleH, 0))
    return true
end

-- The key-hint footer's rule above its hints (core's WBP_<Core>Panel w of a game hint bar), gap below it. Only under a
-- frame theme; returns whether it applied.
function GL.footRule(w, th, gap)
    local gs = th.gameScreen
    if not gs.frame then return false end
    local hb, vb = w.HBox, w.VBox
    if not (C.valid(hb) and C.valid(vb)) then return false end
    addRule(w, vb, gs, 0)
    pcall(function()
        C.count(); vb.Slot:SetVerticalAlignment(1) -- top
        C.count(); hb.Slot:SetPadding({ Left = 0, Top = gs.ruleH + (gap or 0), Right = 0, Bottom = 0 })
    end)
    return true
end

-- ---------------------------------------------------------------- the audit's game texts

-- The game texts the host table names on host's styled open screen: { { w, id, role, row } } (valid only in this
-- call; drawn ones only: drawn(w) says whether the widget and its parents are drawn), plus the title block's widgets
-- and the panel (the card). nil when this state didn't style it.
function GL.auditTexts(host, s, drawn)
    local r = R[host]
    if not (r and r.frame and s and C.pathOf(s) == r.path) then return nil end
    local look = C.GAME_SCREENS[host].look
    local out, titles = {}, {}
    for _, t in ipairs(look.texts or {}) do
        local tb = widget(r, t[1])
        if tb and drawn(tb) then
            out[#out + 1] = { w = tb, id = t[1], role = t[2] }
            titles[#titles + 1] = out[#out]
        end
    end
    local pk = look.picker or {}
    for _, row in ipairs(look.rows or {}) do
        local lb = widget(r, row.label)
        if lb and drawn(lb) then
            out[#out + 1] = { w = lb, id = row.label, role = "rowTitle", row = row.row }
            local v = find(r.refs[row.control .. "/" .. (pk.value or "")])
            if v and drawn(v) then out[#out + 1] = { w = v, id = row.control .. "." .. pk.value, role = "value", row = row.row, scaled = true } end
        end
    end
    return out, titles, widget(r, look.panel)
end

-- ---------------------------------------------------------------- the owner's bookkeeping (game/tabs.lua)

-- This state names theme (a theme name or false) for host: published for the other mods' states and core's.
function GL.own(host, theme)
    C.ownTheme[host] = theme
    pcall(function() ModRef:SetSharedVariable(C.hostThemeKey(host), (theme or "none") .. " " .. tostring(C.modTag)) end)
end
-- This state's bar left host: the shared value cleared when it is still this state's, the look restored on the open
-- screen s (nil: none open).
function GL.disown(host, s)
    if C.ownTheme[host] == nil then return end
    C.ownTheme[host] = nil
    local ok, v = pcall(function() return ModRef:GetSharedVariable(C.hostThemeKey(host)) end)
    local _, tag = C.parseHostTheme(ok and v or nil)
    if tag == C.modTag then pcall(function() ModRef:SetSharedVariable(C.hostThemeKey(host), "") end) end
    local okR, err = pcall(GL.restore, host, s)
    if not okR then C.warnOnce("game look disown " .. host, "game look %s: restoring the screen failed: %s", host, firstLine(err)) end
    pcall(C.refreshHostTheme, host)
end

-- client.lua's OnUnload chain: every host this state owns goes back to the look it has without this mod, now.
GL._screenOf = nil -- set by game/tabs.lua: host -> the live screen (G._poll), valid during the call
function GL._unload()
    for host in pairs(C.ownTheme) do
        local s = nil
        if GL._screenOf then local ok, v = pcall(GL._screenOf, host) s = ok and v or nil end
        GL.disown(host, s)
    end
    for host in pairs(R) do
        local s = nil
        if GL._screenOf then local ok, v = pcall(GL._screenOf, host) s = ok and v or nil end
        pcall(GL.restore, host, s)
    end
end

-- ---------------------------------------------------------------- core's own state (no owner, the setting forced)

-- env: { log, ref, deref, free, micros }. Binds common (core's own state has no connect) once, learns the screens of
-- every host with a look by NotifyOnNewObject (path and weak handle only), and runs a 100 ms game-thread loop: with
-- the setting on Nightmare or Nucleus (read at each open) and no owner published, the newest local screen in the
-- viewport is styled in the setting's theme; an owner appearing or the setting on Auto restores it. Call once, on the
-- game thread. Returns true when the loop runs.
local CORE = { started = false, screens = {} }
GL._core = CORE
function GL.startCore(env)
    if CORE.started then return true end
    if not C.bound then C.bind{ mod = C.NAME, log = env.log, ref = env.ref, deref = env.deref, free = env.free, micros = env.micros } end
    CORE.started = true
    for host, spec in pairs(C.GAME_SCREENS) do
        if spec.look then
            local st = { paths = {}, refs = {}, path = nil, forced = nil }
            CORE.screens[host] = st
            local okN, errN = pcall(NotifyOnNewObject, spec.class, function(obj)
                pcall(function()
                    local p = C.pathOf(obj)
                    if p:find("Default__", 1, true) or st.refs[p] then return end
                    if #st.paths >= 8 then local old = table.remove(st.paths, 1) pcall(C.free, st.refs[old]) st.refs[old] = nil end
                    st.refs[p] = C.ref(obj)
                    st.paths[#st.paths + 1] = p
                end)
                return false
            end)
            if not okN then C.warnOnce("game look notify " .. host, "game look %s: NotifyOnNewObject failed (%s); the Theme setting doesn't reach that screen without its owner", host, firstLine(errN)) end
        end
    end
    local okL, errL = pcall(LoopInGameThreadWithDelay, 100, function()
        local okT, errT = pcall(GL._coreTick)
        if not okT then C.warnOnce("game look core tick", "game look: core's tick failed: %s", firstLine(errT)) end
        return false
    end)
    if not okL then C.warnOnce("game look core loop", "game look: core's loop could not start: %s", firstLine(errL)) return false end
    return true
end

-- The newest live local screen of st in the viewport, and its path.
local function coreScreen(st)
    for i = #st.paths, 1, -1 do
        local p = st.paths[i]
        local w = deref(st.refs[p])
        if not w then
            pcall(C.free, st.refs[p]) st.refs[p] = nil
            table.remove(st.paths, i)
        else
            local ok, inVp = pcall(function() return w:IsInViewport() end)
            if ok and inVp then return w, p end
        end
    end
    return nil, nil
end

function GL._coreTick()
    for host, st in pairs(CORE.screens) do
        local s, p = coreScreen(st)
        if not s then
            if R[host] then pcall(GL.restore, host, nil) end
            st.path = nil
        else
            if st.path ~= p then st.path, st.forced = p, C.playerTheme() end -- the setting as of this open
            local owner = C.readHostTheme(host)
            if owner ~= nil or not st.forced then
                if R[host] then GL.restore(host, s) end
            else
                local was = R[host] and R[host].theme
                GL.sync(host, s, st.forced, true) -- no owner: no key-hint bar, so no footer fit
                if was ~= st.forced then S.coreApplies = S.coreApplies + 1 end
                GL.focusTick(host, s, nil)
            end
        end
    end
end

function GL.stats()
    local out = {}
    for k, v in pairs(S) do out[k] = v end
    return out
end
GL._R = R
function GL._reset() for k in pairs(R) do R[k] = nil end end
return GL
