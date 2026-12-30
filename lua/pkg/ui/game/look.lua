-- UI design system story 5 (CAP-6, CAP-8; feature ui.game.tabs.theme): a game screen restyled in place. Internal; no
-- public functions of its own: a mod names a theme only (core.ui.game.tabs.create's theme), and the player's Theme
-- setting reaches every game screen core has a host table for (common.lua C.LOOK_SCREENS): Create World, and since
-- story 7 the title menu, the HUD and the Journal (the pause menu joins with core story 62). The last three never have
-- an owner, so Auto keeps the game's look there and Nightmare or Nucleus restyles them.
--
-- Who restyles (story 6): core's own Lua state only, the single applier of every change to the game's own widgets
-- (GL.startCore, from main.lua: its 100 ms game-thread loop over the screen's weak handle). Each tick it reads the
-- owner (the mod whose game tab bar is on the screen) from the shared <core>.ui.hosttheme.<host> (C.readHostTheme,
-- validated, never a path) and the player setting (read once per open), and wants:
--   an owner published (any theme, none included): the setting (not Auto), else the owner's theme, else nightmare,
--     with the footer fit;
--   no owner and the setting on Nightmare or Nucleus: the setting, without the fit (no key-hint bar);
--   otherwise nothing (what it applied is restored).
-- A change of the wanted theme or of the fit on the same open restores first, then applies again. The owner's state
-- only publishes its theme (GL.own / GL.disown) and draws its own pieces: its bar's frame (GL.barFrame), its hint
-- bar's rule (GL.footRule) and the band of its own core rows (GL.focusTick's owner mode); it records nothing. An owner
-- that unloads or removes its bar only clears its shared value; core's next tick puts the screen back to the look it
-- has without the owner. Core's own unload (GL.stopCore) restores the open screen and stops the loop.
--
-- What a theme with gameScreen.frame (Polar Night) changes, by widget name from the host table, each recorded first. On
-- every screen: its texts in their type roles, its panels flat in gameScreen.panel and its rules in the divider colour
-- (gameScreen.rule). Create World also has, from its own table keys:
--   the CONFIGURE panel's worn background off and a flat gameScreen.panel instead; the eyebrow and title in the theme's
--   eyebrow and windowTitle roles; each option row's title in rowTitle, its picker's value in value (its ScaleBox no
--   longer scales it up), its worn strip off (gameScreen.strip) and its picker arrows in gameScreen.arrow, the accent
--   (arrowHot) while hovered or focused; the band of the game row holding keyboard or pad focus (gameScreen.rowFocus,
--   solid) on the focus tick. nightmare (frame false) changes none of the game's looks.
-- UI design system story 8 (CAP-1): Create World's own buttons (look.buttons: SAVE WORLD PRESET, the preset row's UPDATE
-- and DELETE, CONFIRM WORLD SETTINGS as primary) and its preset-name box (look.boxes) drawn as core.ui's button and text
-- box, by the same CoreGen functions on core's widget classes' default objects: StyleFlat on each Button (the theme's
-- buttonStyle, each keeping its own image size and padding, so nothing moves) with its label in the button role and
-- the style's foreground (LabelUsesForeground); the box's frame Button by StyleFlat in the text box's frames and its
-- EditableText by StyleBoxText (hintInk while empty, the value colour with text). Each is recorded as its archetype's
-- path (<class>:WidgetTree.<name>, the screen class's untouched template) and restored from it (CopyButtonStyle,
-- CopyBoxStyle; a label through its text record). A widget without an archetype is left unstyled with one WARN. The
-- focus tick draws a styled button or box holding keyboard focus in its focused state and swaps the box's text colour
-- between empty and filled.
-- UI design system story 10 (CAP-8): the title menu's own buttons (UI_Button_Master_C, CommonUI) and core's menu entries
-- in its column (look.buttons: names, and entriesIn, the column whose other UI_Button_Master_C children are found here;
-- mods name none). A CommonUI button draws every brush and label colour of every state from its Style class's default
-- object, so under a frame theme each takes core's own style class for its game style class's slot (C.MENU_STYLE_SLOTS):
-- SetStyle(<core's class>), then BP_OnUnhovered, whose label pass reads the live state (hovered, selected, disabled).
-- The game's own hover, select and disable paths then draw the Polar Night look; nothing runs per frame and no game function
-- is hooked or replaced. Core's classes are filled first by the native <Core>_MenuStyle (the game style's layout, sounds
-- and font; the theme's buttonStyle.standard colours: selected and key focus take hover's) at every styled open, and a
-- focus variant again before it is set (an unreferenced class can be collected and loaded again with CoreGen's bare
-- defaults). Each button is recorded first as its original class path (a button already on core's class, an entry
-- copied from a styled OPTIONS, records the game class its slot mirrors) and restored by SetStyle(<that class>), then
-- BP_OnUnhovered. A button whose style class is neither the game's nor core's is left unstyled with one WARN. The focus
-- tick swaps a styled button holding key or pad focus (HasFocusedDescendants: CommonUI draws nothing on focus) to its
-- slot's focus variant and back, only on a change. An entry the column gains after the styling (Mod Manager's MANAGE
-- MODS) makes the record partial, so the next tick styles it.
-- With an owner, under every theme: the scrolling body's bottom padding grows to the footer's height (with the owner's
-- key-hint bar in it), so no row is drawn under SAVE WORLD PRESET; the body scrolls instead (CW note 4). Re-measured at
-- most every 500 ms.
-- A widget missing on the open screen is skipped with one WARN per name; every set is guarded.
--
-- Records hold plain values and object paths only, per screen open; a path is found again per use and counts only
-- when the object is alive (C.alive: KismetSystemLibrary:IsValid behind story 17's gate); a gone widget is neither set
-- nor restored.
local BASE = (...):gsub("%.ui%.game%.look$", "")
local C = require(BASE .. ".ui.common")
local A = require(BASE .. ".ui.assets")
local TH = require(BASE .. ".ui.theme")
local LB = require(BASE .. ".ui.game.lobby") -- story 21: the title menu's native lobby buttons (ticked from _coreTick)
local RS = require(BASE .. ".ui.game.restyle") -- story 13: the general restyler (ticked from _coreTick; it takes this file's helpers by RS.bind)

local GL = {}
local WALK_MAX, WALK_DEPTH = 4096, 32
local FONT_FACES = { ExtraBold = true, SemiBold = true, Medium = true, Regular = true }
local S = { detached = 0, liveChanges = 0, applies = 0, restores = 0, restored = 0, skipped = 0, fits = 0, bands = 0, arrows = 0, failures = 0, coreApplies = 0,
    pauseFits = 0, -- release 15 polish story 2
    focusFrames = 0, hintSwaps = 0, -- story 8
    menuStyled = 0, menuFills = 0, menuFocus = 0 } -- story 10
GL._S = S
local R = {} -- host -> the record of the open (core's state only): { path, theme, frame, fit, saved = { op, ... }, savedKey, refs = { name -> object path }, missing, partial }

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
-- UI design system story 11 (CAP-9): every widget whose class is short under root, depth-first in display order; a
-- matching widget and a user widget are not entered. Bounded like findNamed. Second result: the tree's signature, the
-- widgets seen plus every panel's child count, which changes whenever a panel gains or loses a child.
local function findByClass(root, short)
    local out, sig = {}, 0
    local ws, ds = { root }, { 0 }
    local seen = 0
    while #ws > 0 and seen < WALK_MAX do
        local w, d = ws[#ws], ds[#ds]
        ws[#ws], ds[#ds] = nil, nil
        local cls = classNameOf(w)
        if d > 0 and cls == C.DROPDOWN_SHORT then
            -- Nucleus's own drop-down (a picker drawn as one, story 46): not the game's widget, so neither counted nor entered,
            -- and the parent's count of it taken back. They are added a few hundred ms after the screen is styled; counted,
            -- the signature jumped by their widgets and the screen was styled a second time (release 15 polish story 6)
            sig = sig - 1
        else
            seen = seen + 1
            if cls == short then
                out[#out + 1] = w
            elseif d < WALK_DEPTH then
                local n = childCountOf(w)
                sig = sig + n
                for i = n - 1, 0, -1 do
                    local c = childAt(w, i)
                    if c then ws[#ws + 1], ds[#ds + 1] = c, d + 1 end
                end
            end
        end
    end
    return out, sig + seen
end
GL._findByClass = findByClass

local function rootOf(obj)
    local ok, root = pcall(function() return obj.WidgetTree.RootWidget end)
    return ok and C.valid(root) and root or nil
end

-- Every name the host table's look uses on the screen (the top level: no picker parts).
local function screenNames(look)
    local out = {}
    for _, k in ipairs({ "panel", "background", "scroll", "body", "footer", "save" }) do if look[k] then out[look[k]] = true end end
    -- story 7: with an inner user widget, its name only (the rest is walked from its own tree: part below)
    if look.inner then
        out[look.inner] = true
    else
        for _, t in ipairs(look.texts or {}) do out[t[1]] = true end
        for _, n in ipairs(look.panels or {}) do out[n] = true end
        for _, n in ipairs(look.rules or {}) do out[n] = true end
    end
    if look.page then -- story 37: the first page's panel background and its rows' container
        for _, k in ipairs({ "panel", "background", "body", "surface" }) do if look.page[k] then out[look.page[k]] = true end end
    end
    for _, row in ipairs(C.lookRows(look)) do
        out[row.row] = true
        if row.choice then out[row.choice] = true end
        if row.label then out[row.label] = true end
        if row.strip then out[row.strip] = true end
        if row.control then out[row.control] = true end
    end
    -- story 8: the buttons with their labels, the boxes' frames and texts
    for _, b in ipairs(look.buttons or {}) do
        if type(b) == "string" then out[b] = true -- story 10: a menu button (CommonUI) by name
        else out[b[1]] = true if b[2] then out[b[2]] = true end end
    end
    if look.buttons and look.buttons.entriesIn then out[look.buttons.entriesIn] = true end
    for _, bx in ipairs(look.boxes or {}) do out[bx.frame] = true out[bx.text] = true if bx.border then out[bx.border] = true end if bx.hint then out[bx.hint] = true end end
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
-- through UE4SS (a soft object reference); about ninety of those in one tick crashed once in that path. Story 6: a
-- found object counts only when it is alive (C.alive): StaticFindObject still returns one the game destroyed before GC.
local function find(p)
    if type(p) ~= "string" then return nil end
    local o = C.found(p)
    if o ~= nil and C.alive(o) then return o end
    return nil
end
GL._find = find
local function pathKey(w)
    local ok, p = pcall(C.pathOf, w)
    return ok and type(p) == "string" and p or nil
end

-- The record's widgets on the open screen s, found once per open (one bounded walk) and kept by path. A name
-- not found is warned once per Lua state and not looked for again in that open.
local function ensureFound(r, host, s)
    if r.walked then return end
    r.walked = true
    local look = C.lookOf(host)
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
-- Story 30: a name whose widget is gone (destroyed or collected) is dropped from the record, so a later look is no
-- StaticFindObject miss (a scan of every object) and nothing of it is touched again.
local function widget(r, nm)
    if not nm then return nil end
    local p = r.refs[nm]
    local w = find(p)
    if w == nil and p ~= nil then r.refs[nm] = nil end
    return w
end
-- UI design system story 30: names of game widgets that left the screen (lobby.lua's stand-ins after a removal, a
-- rebuild or another menu): out of every record's refs and its focus list, so no styling or focus call reaches them.
function GL._forget(names)
    if type(names) ~= "table" or #names == 0 then return 0 end
    local set, n = {}, 0
    for _, nm in ipairs(names) do if type(nm) == "string" then set[nm] = true end end
    for _, r in pairs(R) do
        for nm in pairs(set) do
            if r.refs[nm] ~= nil then r.refs[nm] = nil n = n + 1 end
        end
        if r.mbuttons then
            local keep = {}
            for _, c in ipairs(r.mbuttons) do if not set[c.name] then keep[#keep + 1] = c end end
            r.mbuttons = keep
        end
    end
    return n
end
-- A part of a picker (a MultipleSelectBox_C: a user widget, walked from its own tree), kept as "<picker>/<part>".
-- Story 7: also a host table's inner user widget's names (look.inner), warned whatever its class.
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
        local look = C.lookOf(host) or {}
        if pickerName == look.inner then
            C.warnOnce("game look missing " .. host .. "|" .. key, "game look %s: '%s' is not on the open screen (after a game patch?); that piece is not styled", host, key)
        elseif classNameOf(pk) == ((look.picker or {}).class) then
            C.warnOnce("game look missing " .. host .. "|" .. key, "game look %s: the picker '%s' has no '%s' (after a game patch?); it is not styled", host, pickerName, partName)
        end
        return nil
    end
    r.refs[key] = pathKey(found)
    return found
end
GL._part = part

-- Story 7: a host table name on the open screen: inside the look's inner user widget when it has one, else top level.
local function named(r, host, look, nm)
    if look.inner then return part(r, host, look.inner, nm) end
    return widget(r, nm)
end
-- The key a name is recorded and restored under (the path key of named's widget).
local function keyOf(look, nm) return look.inner and (look.inner .. "/" .. nm) or nm end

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

GL._setFont = setFont -- story 47: the world tabs' labels (ui/game/worldtabs.lua)

-- A guarded call: one WARN per (host, what) on a failure. Returns ok.
local function try(host, what, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        S.failures = S.failures + 1
        C.warnOnce("game look " .. host .. "|" .. what, "game look %s: %s failed: %s", host, what, firstLine(err))
    end
    return ok
end

-- Role look onto a TextBlock (font, size, tracking, colour), the old values recorded under key. True once its old
-- values are recorded (story 8: a later set on it, the label's foreground rule, is restored by that record).
local function styleText(r, host, key, tb, role)
    local oldF, oldC = readFont(tb), readTextColor(tb)
    if not (oldF and oldC) then return false end
    GL._record(r, { key = key, kind = "text", name = key, font = oldF, color = oldC })
    try(host, "styling " .. key, function()
        if not setFont(tb, role.font, role.size, role.tracking) then r.partial = true end
        C.count(); tb:SetColorAndOpacity(slate(role.color))
    end)
    return true
end

-- An Image drawn as a flat colour (its material off), the old colour and material key recorded.
local function flatImage(r, host, key, img, matKey, col)
    local old = readImageColor(img)
    if not old then return end
    -- the Image's own material by path (put back as it was); matKey only when that path can't be read
    local okR, res = pcall(function() return img.Brush.ResourceObject end)
    local resPath = (okR and C.valid(res)) and pathKey(res) or nil
    -- story 7: an Image drawn without a material (a rule; UE4SS hands back an invalid wrapper, not nil): only its colour
    -- goes back
    local none = okR and not C.valid(res) or nil
    GL._record(r, { key = key, kind = "image", name = key, color = old, mat = matKey, res = resPath, none = none })
    try(host, "flattening " .. key, function()
        C.count(); img:SetBrushResourceObject(nil)
        C.count(); img:SetColorAndOpacity(lin(col))
    end)
end

-- Game-update V8.3.3 story 14: a Border drawn as a flat colour (its material off), the old colour and material path recorded
-- (restoreOp's "border"). A Border already without a material is left alone.
local function flatBorder(r, host, key, border, col)
    local okC, old = pcall(function() return readLinear(border.BrushColor) end)
    local okR, res = pcall(function() return border.Background.ResourceObject end)
    local resPath = (okR and C.valid(res)) and pathKey(res) or nil
    if not (okC and old and resPath) then return end
    r.refs[key] = pathKey(border)
    GL._record(r, { key = key, kind = "border", name = key, color = old, res = resPath })
    try(host, "flattening " .. key, function()
        C.count(); border:SetBrushFromMaterial(nil)
        C.count(); border:SetBrushColor(lin(col))
    end)
end

-- Story 14: a UNNStartGameChoice (a UButton) draws its worn strip as the Normal, Hovered and Pressed brushes of its style:
-- each brush whose material is a worn one is switched to NoDrawType (0), its old draw type recorded (op "choice").
local CHOICE_STATES = { "Normal", "Hovered", "Pressed" }
local function flatChoice(r, host, key, btn)
    local old = {}
    for _, st in ipairs(CHOICE_STATES) do
        local ok, snap = pcall(function()
            local br = btn.WidgetStyle[st]
            local res = br.ResourceObject
            local p = C.valid(res) and pathKey(res) or nil
            local d = tonumber(br.DrawAs)
            return { worn = p ~= nil and p:find("M_NN_Worn", 1, true) ~= nil, draw = d }
        end)
        if ok and snap.worn and snap.draw and snap.draw ~= 0 then old[st] = snap.draw end
    end
    if next(old) == nil then return end
    r.refs[key] = pathKey(btn)
    GL._record(r, { key = key .. "#choice", kind = "choice", name = key, old = old })
    try(host, "flattening " .. key, function()
        for st in pairs(old) do
            local br = btn.WidgetStyle[st]
            C.count(); br.DrawAs = 0
        end
    end)
end

-- ---------------------------------------------------------------- story 8: the screen's buttons and text boxes

-- Core's widget classes' default objects (WBP_<Core>Button: StyleFlat, CopyButtonStyle, LabelUsesForeground;
-- WBP_<Core>Textbox: StyleBoxText, CopyBoxStyle), which read and write only the widgets passed to them. Core's own state
-- may hold no widget of the class, so nothing keeps it loaded: the collector unloads it between uses (seen in the VM,
-- Custom Game Settings' screen run). So each use gets the class through the asset registry (loaded again when it went;
-- this runs on core's tick and at a restore, never inside a hook) and takes its default object from the class itself
-- (GetCDO: no path lookup, so never a missed StaticFindObject's scan). nil with one WARN when it can't be had.
local CDO_KIND = {
    button = { pkg = C.BUTTON_PKG, short = C.BUTTON_SHORT },
    textbox = { pkg = C.TEXTBOX_PKG, short = C.TEXTBOX_SHORT },
}
local function cdoOf(kind)
    local k = CDO_KIND[kind]
    local ok, o = pcall(function()
        local helpers = StaticFindObject("/Script/AssetRegistry.Default__AssetRegistryHelpers")
        local cls = helpers:GetAsset({ PackageName = FName(k.pkg), AssetName = FName(k.short) })
        if not C.valid(cls) then return nil end
        return cls:GetCDO()
    end)
    if ok and C.valid(o) then return o end
    C.warnOnce("game look class " .. kind, "game look: %s's %s class could not be loaded (is Content/Paks/LogicMods/%s.pak installed?); the game's buttons, text boxes and check boxes keep their look", C.NAME, kind, C.NAME)
    return nil
end
GL._cdoOf = cdoOf
-- The archetype of the screen widget nm (its class's WidgetTree template, never changed in game) and its path; nil and
-- one WARN per name when it isn't there (that widget is left unstyled: it couldn't be restored).
local function archetypeOf(host, nm)
    local spec = C.LOOK_SCREENS[host]
    local path = spec and spec.class and (spec.class .. ":WidgetTree." .. nm) or nil
    local o = path and C.found(path) or nil
    if o and C.alive(o) then return o, path end
    C.warnOnce("game look archetype " .. host .. "|" .. nm, "game look %s: '%s' has no archetype (%s); it is not styled", host, nm, tostring(path))
    return nil, path
end
-- Whether a widget holds keyboard focus (false on a failed read).
local function hasFocus(w)
    local ok, f = pcall(function() return w:HasKeyboardFocus() end)
    return ok and f == true
end
-- Whether a widget is under the pointer (false on a failed read).
local function isHovered(w)
    local ok, h = pcall(function() return w:IsHovered() end)
    return ok and h == true
end
-- An EditableText's text is empty (nil when it can't be read).
local function isEmpty(w)
    local ok, t = pcall(function() return w:GetText():ToString() end)
    if not (ok and type(t) == "string") then return nil end
    return t == ""
end
GL._isEmpty = isEmpty
-- The box text's colours by state: empty (a derived hint) hintInk, else the text colour.
local function boxColor(ts, empty)
    if empty and ts.hint == "derived" then return ts.hintInk end
    return ts.text
end
local function styleBoxText(host, cdo, tx, ts, empty)
    local c, k, q = boxColor(ts, empty), ts.caret, ts.selection
    return try(host, "the text box's text", function()
        C.count(); cdo:StyleBoxText(tx, c.r, c.g, c.b, c.a, k.r, k.g, k.b, k.a, q.r, q.g, q.b, q.a)
    end)
end
local function flatOn(host, what, cdo, btn, args)
    return try(host, what, function() C.count(); cdo:StyleFlat(btn, table.unpack(args)) end)
end

-- Design language ticket 46: a game check box (UCheckBox) drawn with core's flat icons and checkbox tints (unticked the
-- off tint, hovered and pressed the ticked one, the accent; ticked the accent in every state), by StyleCheckBox on core's
-- button class default object. Recorded first with its archetype's path (the class's untouched template) and restored from
-- it (CopyCheckBoxStyle). A missing class, icon or function leaves the game's box. Also used by the restyler. True when
-- styled.
local function styleCheckBox(r, host, th, nm, box, archPath)
    if type(th.checkboxOn) ~= "table" or not (th.checkboxOn.icon and th.checkboxOff.icon) then return false end
    local cdo = cdoOf("button")
    if not cdo then return false end
    local off, why = A.get("tex:" .. th.checkboxOff.icon)
    local on
    if off then on, why = A.get("tex:" .. th.checkboxOn.icon) end
    if not (off and on) then -- assets.lua warned once for a missing one; a load held back (inside a hook) is tried again
        if why == "uncached" then r.partial = true end
        return false
    end
    local key = nm .. "#checkbox"
    local new = GL._record(r, { key = key, kind = "cbstyle", name = nm, archetype = archPath })
    local u, c = th.checkboxTints.off, th.checkboxTints.on
    local ok = try(host, "styling the game's check boxes", function()
        C.count(); cdo:StyleCheckBox(box, off, on, u.r, u.g, u.b, u.a, c.r, c.g, c.b, c.a, c.r, c.g, c.b, c.a)
    end)
    if not ok and new then -- nothing was changed (a stale pak without the function): nothing to put back
        r.saved[#r.saved] = nil
        r.savedKey[key] = nil
    end
    return ok
end

-- Release 15 polish story 10: the game's own thin border around a text box (a Border whose brush is a RoundedBox with an
-- outline) drawn as nothing (NoDrawType, in place, as flatChoice does the buttons'), its old draw type recorded (op
-- "boxborder"): under a frame theme core's frame is the box's only one. A Border already drawn as nothing is left alone.
local function flatBoxBorder(r, host, key, border)
    local okD, old = pcall(function() return tonumber(border.Background.DrawAs) end)
    if not okD or not old then
        C.warnOnce("game look boxborder " .. host .. "|" .. key, "game look %s: the draw type of '%s' could not be read; its own thin border stays beside %s's frame", host, key, C.NAME)
        return
    end
    if old == 0 then return end
    r.refs[key] = pathKey(border)
    GL._record(r, { key = key .. "#boxborder", kind = "boxborder", name = key, draw = old })
    try(host, "flattening " .. key, function() C.count(); border.Background.DrawAs = 0 end)
end

-- Release 15 polish story 11: a box's hint TextBlock (it spans the frame, so its text sat at the frame's edge) given the typed
-- text's own inset on its left and right, so the hint and the text you type line up and the box's frame has the same room
-- inside it on both. That inset (V8.3.8: 12 units, 8 px at 720p, measured in the VM) is the frame Button's NormalPadding plus the
-- EditableText's slot padding, read as the game has them; when they can't be read the theme's textboxPad is used. Slot
-- padding of the hint's Overlay slot is set, top and bottom kept (the box's height is unchanged); the whole original padding is
-- recorded (op "pad", as the body's) and put back by the restore.
local function textInset(fr, tx, fallback)
    local function side(f) local ok, v = pcall(f) return ok and tonumber(v) or nil end
    local l = (side(function() return fr.WidgetStyle.NormalPadding.Left end) or 0) + (side(function() return tx.Slot.Padding.Left end) or 0)
    local r = (side(function() return fr.WidgetStyle.NormalPadding.Right end) or 0) + (side(function() return tx.Slot.Padding.Right end) or 0)
    if l > 0 and r > 0 then return l, r end
    return fallback, fallback
end
local function padBoxHint(r, host, key, hint, padL, padR)
    local okP, pad = pcall(function() local p = hint.Slot.Padding return { Left = tonumber(p.Left), Top = tonumber(p.Top), Right = tonumber(p.Right), Bottom = tonumber(p.Bottom) } end)
    if not (okP and pad and pad.Left and pad.Top and pad.Right and pad.Bottom) then
        C.warnOnce("game look hintpad " .. host .. "|" .. key, "game look %s: the slot padding of '%s' could not be read; its text keeps the game's inset", host, key)
        return
    end
    if math.abs(pad.Left - padL) <= 0.5 and math.abs(pad.Right - padR) <= 0.5 then return end
    r.refs[key] = pathKey(hint)
    GL._record(r, { key = key .. "#pad", kind = "pad", name = key, pad = pad })
    try(host, "padding " .. key, function() C.count(); hint.Slot:SetPadding({ Left = padL, Top = pad.Top, Right = padR, Bottom = pad.Bottom }) end)
end

-- The look's buttons and boxes on the open screen, each recorded first (its archetype's path) and guarded; r.controls
-- lists what was styled, for the focus tick.
local function styleControls(r, host, th, look)
    r.controls = {}
    if not (look.buttons or look.boxes) then return end
    local bcdo, tcdo -- core's classes, looked up once a widget of the look is on the screen
    for _, b in ipairs(look.buttons or {}) do
        local name, labelName = type(b) == "table" and b[1] or nil, type(b) == "table" and b[2] or nil -- story 10: strings are menu buttons
        local btn = name and widget(r, name) or nil
        if btn then bcdo = bcdo or cdoOf("button") end
        if btn and bcdo then
            local arch, path = archetypeOf(host, name)
            if arch then
                GL._record(r, { key = name .. "#style", kind = "bstyle", name = name, archetype = path })
                local variant = b.variant or "standard"
                -- story 37: frame = true draws the button as a text box's frame (no fill) for a button that sits over its own
                -- label (CONFIGURE: the label is below the button in its Overlay, a filled face would hide it); the label then
                -- keeps the button role's own colour
                local args = b.frame and TH.frameArgs(th.textboxStyle, false) or TH.flatArgs(th.buttonStyle[variant], false)
                if flatOn(host, "styling " .. name, bcdo, btn, args) then
                    r.controls[#r.controls + 1] = { kind = "button", name = name, variant = variant, focused = false, label = b.relabel and labelName or nil, frame = b.frame }
                end
                local lb = labelName and widget(r, labelName) or nil
                if lb then
                    if styleText(r, host, labelName, lb, th.type.button) and not b.frame then -- recorded: its restore undoes the rule too
                        try(host, "the label " .. labelName, function() C.count(); bcdo:LabelUsesForeground(lb) end)
                    end
                end
            end
        end
    end
    for _, bx in ipairs(look.boxes or {}) do
        local fr, tx = widget(r, bx.frame), widget(r, bx.text)
        if fr and tx then bcdo = bcdo or cdoOf("button") end
        if fr and tx and bcdo then tcdo = tcdo or cdoOf("textbox") end
        if fr and tx and bcdo and tcdo then
            local fa, fpath = archetypeOf(host, bx.frame)
            local ta, tpath = archetypeOf(host, bx.text)
            if fa and ta then
                local ts = th.textboxStyle
                GL._record(r, { key = bx.frame .. "#style", kind = "bstyle", name = bx.frame, archetype = fpath })
                GL._record(r, { key = bx.text .. "#box", kind = "tstyle", name = bx.text, archetype = tpath })
                local focused = hasFocus(tx)
                local bd = bx.border and widget(r, bx.border) or nil
                if bd then flatBoxBorder(r, host, bx.border, bd) end
                local hn = bx.hint and widget(r, bx.hint) or nil
                local px = th.textboxPad and tonumber(th.textboxPad.x) or nil
                if hn and px then
                    local pl, pr = textInset(fr, tx, px)
                    padBoxHint(r, host, bx.hint, hn, pl, pr)
                end
                local okF = flatOn(host, "styling " .. bx.frame, bcdo, fr, TH.frameArgs(ts, focused))
                local empty = isEmpty(tx)
                local okT = styleBoxText(host, tcdo, tx, ts, empty)
                if okF or okT then
                    r.controls[#r.controls + 1] = { kind = "box", frame = bx.frame, text = bx.text, focused = focused, empty = empty }
                end
            end
        end
    end
end

-- The focus tick's part (game mode): a styled button holding keyboard focus or under the pointer (the game's menu
-- widget animates the hover brush away, above) and a box holding keyboard focus in their focused state, back when it
-- leaves; a box's text colour swapped when it turns empty or filled. Three reads per control per tick at most.
local function controlsTick(r, host, th)
    local list = r.controls
    if not list or #list == 0 then return end
    local bcdo
    for _, c in ipairs(list) do
        if c.kind == "button" then
            local b = widget(r, c.name)
            -- the game's menus (UNNPolishedMenuWidget, native) animate their buttons themselves: seen in the VM (V8.2.3),
            -- they copy Normal into Hovered and Pressed and lerp Normal's tint, so the style's own hover frame never
            -- shows; the hovered button is drawn in its focused state (= hover) here, as the focused one
            local f = b ~= nil and (hasFocus(b) or isHovered(b))
            if b and f ~= c.focused then
                bcdo = bcdo or cdoOf("button")
                local args = c.frame and TH.frameArgs(th.textboxStyle, f) or TH.flatArgs(th.buttonStyle[c.variant], f)
                if bcdo and flatOn(host, "the focus of " .. c.name, bcdo, b, args) then
                    c.focused = f
                    -- story 37: BACK and CONFIRM's own hover handlers recolour their label at each change; the foreground rule again
                    local lb = c.label and widget(r, c.label)
                    if lb then try(host, "the label " .. c.label, function() C.count(); bcdo:LabelUsesForeground(lb) end) end
                    if f then S.focusFrames = S.focusFrames + 1 end
                end
            end
        else
            local fr, tx = widget(r, c.frame), widget(r, c.text)
            if fr and tx then
                local ts = th.textboxStyle
                local f = hasFocus(tx)
                if f ~= c.focused then
                    bcdo = bcdo or cdoOf("button")
                    if bcdo and flatOn(host, "the focus of " .. c.frame, bcdo, fr, TH.frameArgs(ts, f)) then
                        c.focused = f
                        if f then S.focusFrames = S.focusFrames + 1 end
                    end
                end
                local e = isEmpty(tx)
                if e ~= nil and e ~= c.empty then
                    local tcdo = cdoOf("textbox")
                    if tcdo and styleBoxText(host, tcdo, tx, ts, e) then c.empty = e S.hintSwaps = S.hintSwaps + 1 end
                end
            end
        end
    end
end
GL._controlsTick = controlsTick

-- ---------------------------------------------------------------- story 10: the menu's CommonUI buttons

-- A class through the asset registry (loaded again when it went; never a missed StaticFindObject's scan), or nil.
local function classOf(pkg, short)
    local ok, cls = pcall(function()
        local helpers = StaticFindObject("/Script/AssetRegistry.Default__AssetRegistryHelpers")
        return helpers:GetAsset({ PackageName = FName(pkg), AssetName = FName(short) })
    end)
    if ok and C.valid(cls) then return cls end
    return nil
end
GL._classOf = classOf
local function rgba4(c) return { c.r, c.g, c.b, c.a } end
-- <Core>_MenuStyle's spec of a style slot from a theme's buttonStyle.standard (pure): normal, hover, pressed, disabled;
-- selected and selectedHover the hover look, selectedPressed pressed (D4); focus: normal is the hover look too.
function GL._menuSpec(bs, focus)
    local function st(s) return { face = rgba4(s.face), outline = rgba4(s.outline), width = s.outlineW } end
    return { normal = st(focus and bs.hover or bs.normal), hover = st(bs.hover), pressed = st(bs.pressed), disabled = st(bs.disabled),
        selected = st(bs.hover), selectedHover = st(bs.hover), selectedPressed = st(bs.pressed) }
end
-- The label colour of each text state (pure): Normal the standard normal label, Active (hover, selected) hover's, Disabled
-- disabled's.
function GL._menuTextColor(bs, state)
    local s = state == "Active" and bs.hover or state == "Disabled" and bs.disabled or bs.normal
    return rgba4(s.label)
end
local function nativeMenuStyle()
    local f = rawget(_G, C.NAME .. "_MenuStyle")
    if type(f) == "function" then return f end
    C.warnOnce("game look menustyle native", "game look: %s_MenuStyle is missing (main.dll not loaded?); the game's menu buttons keep their look", C.NAME)
    return nil
end
-- Fills one of core's classes (loaded through the asset registry first) from the game class at gamePath; true when done.
local function fillOne(host, fn, pkg, short, path, gamePath, spec)
    if not classOf(pkg, short) then
        C.warnOnce("game look menu class " .. short, "game look %s: %s's class %s could not be loaded (is Content/Paks/LogicMods/%s.pak installed?); the buttons of that slot keep the game's look", host, C.NAME, short, C.NAME)
        return false
    end
    if try(host, "filling " .. short, fn, path, gamePath, spec) then S.menuFills = S.menuFills + 1 return true end
    return false
end
-- Fills slot's classes (its style, its focus variant, its three text styles) from the theme; true when all five are.
local function fillSlot(host, th, slot)
    local fn = nativeMenuStyle()
    if not fn then return false end
    local bs = th.buttonStyle.standard
    local okAll = true
    for _, state in ipairs(C.MENU_TEXT_STATES) do
        local pkg, short, path = C.menuTextClass(slot, state)
        local _, _, gpath = C.gameMenuTextClass(slot, state)
        okAll = fillOne(host, fn, pkg, short, path, gpath, { color = GL._menuTextColor(bs, state) }) and okAll
    end
    local _, _, gstyle = C.gameMenuStyleClass(slot)
    for _, focus in ipairs({ false, true }) do
        local pkg, short, path = C.menuStyleClass(slot, focus)
        okAll = fillOne(host, fn, pkg, short, path, gstyle, GL._menuSpec(bs, focus)) and okAll
    end
    return okAll
end
GL._fillSlot = fillSlot
-- The short name of a button's current style class, or nil.
local function styleShort(btn)
    local ok, n = pcall(function()
        local st = btn.Style
        if not C.valid(st) then return nil end
        return st:GetFName():ToString()
    end)
    return ok and type(n) == "string" and n or nil
end
GL._styleShort = styleShort
-- SetStyle(cls) then BP_OnUnhovered (its label pass reads the live state); guarded. True when SetStyle ran.
local function setStyle(host, what, btn, cls)
    local ok = try(host, what, function() C.count(); btn:SetStyle(cls) end)
    if ok then try(host, what .. " (its label)", function() C.count(); btn:BP_OnUnhovered() end) end
    return ok
end
-- The column's live UI_Button_Master_C widgets not named in the host table (core's entries), as { name, widget }; and
-- the number of buttons in the column. Game update V8.3 story 6: the buttons are the column's children (V8.2.3) or sit in
-- VerticalBoxes nested in it (V8.3's native groups); C.columnButtons reads both.
local function entriesOf(r, look)
    local listed = {}
    for _, n in ipairs(look.buttons) do listed[n] = true end
    -- story 11 (CAP-9): by class in the whole tree; the name list stays for exceptions (listed, so not entries)
    if look.buttons.byClass then
        local scr = find(r.path)
        local root = scr and rootOf(scr) or nil
        if not root then return {}, nil end
        local all, sig = findByClass(root, C.GAME_BUTTON_SHORT)
        local out = {}
        for _, c in ipairs(all) do
            local nm = nameOf(c)
            if nm and not listed[nm] then out[#out + 1] = { nm, c } end
        end
        return out, sig
    end
    local col = look.buttons.entriesIn and widget(r, look.buttons.entriesIn) or nil
    if not col then return {}, nil end
    local out, all = {}, C.columnButtons(col)
    for _, c in ipairs(all) do
        local nm = nameOf(c)
        if nm and not listed[nm] then out[#out + 1] = { nm, c } end
    end
    return out, #all
end
-- Whether the buttons changed since the last styling: the number of buttons in the entries column, or (byClass) the
-- tree's signature, looked at again at most every GL.scanEvery calls (core's tick is 100 ms: about once a second).
-- False when there is nothing to compare.
GL.scanEvery = 10 -- (unit tests set 1)
local function entriesChanged(r, look)
    if not (look.buttons and r.entryCount ~= nil) then return false end
    if look.buttons.byClass then
        r.scanN = (r.scanN or 0) + 1
        if r.scanN % GL.scanEvery ~= 0 then return false end
        local scr = find(r.path)
        local root = scr and rootOf(scr) or nil
        if not root then return false end
        local _, sig = findByClass(root, C.GAME_BUTTON_SHORT)
        return sig ~= r.entryCount
    end
    if not look.buttons.entriesIn then return false end
    local col = widget(r, look.buttons.entriesIn)
    return col ~= nil and #C.columnButtons(col) ~= r.entryCount
end
GL._entriesChanged = entriesChanged

-- The look's menu buttons and the column's entries on core's classes, each recorded first (its original class path) and
-- guarded; r.mbuttons lists what was styled, for the focus tick.
local function styleMenuButtons(r, host, th, look)
    if not look.buttons then return end
    local list = {}
    for _, n in ipairs(look.buttons) do if type(n) == "string" then list[#list + 1] = { n, widget(r, n) } end end
    if #list == 0 and not look.buttons.byClass then return end -- Create World's table buttons are story 8's
    local entries, count = entriesOf(r, look)
    r.entryCount = count
    for _, e in ipairs(entries) do
        r.refs[e[1]] = r.refs[e[1]] or pathKey(e[2])
        list[#list + 1] = e
    end
    local was = {}
    for _, c in ipairs(r.mbuttons or {}) do was[c.name] = c end
    local filled, out = {}, {}
    for _, e in ipairs(list) do
        local name, btn = e[1], e[2]
        if btn then
            local short = styleShort(btn)
            local slot, ours = C.menuSlotOf(short)
            if not slot then
                C.warnOnce("game look menu style " .. host .. "|" .. tostring(short), "game look %s: '%s' has the style class %s, which %s has no slot for; that button keeps the game's look", host, name, tostring(short), C.NAME)
            else
                if filled[slot] == nil then filled[slot] = fillSlot(host, th, slot) end
                local pkg, cshort = C.menuStyleClass(slot, false)
                local cls = filled[slot] and classOf(pkg, cshort) or nil
                if cls then
                    -- the class it has now (the game's), or for a button already on core's (an entry copied from a styled
                    -- OPTIONS) the game class its slot mirrors
                    local _, _, orig = C.gameMenuStyleClass(slot)
                    if not ours then
                        local okP, p = pcall(function() return pathKey(btn.Style) end)
                        if okP and type(p) == "string" then orig = p end
                    end
                    local new = GL._record(r, { key = name .. "#mstyle", kind = "mstyle", name = name, orig = orig })
                    local ok = true
                    local _, fshort = C.menuStyleClass(slot, true)
                    -- a button recorded focused and still on its slot's focus variant (a partial restyle: an entry added
                    -- a tick after the open) keeps it; the focus tick swaps it back when focus leaves
                    local keepFocus = was[name] ~= nil and was[name].focused and short == fshort
                    if keepFocus then -- left alone
                    elseif short ~= cshort then ok = setStyle(host, "styling " .. name, btn, cls)
                    elseif new then -- already on core's class (copied): only its label for the live state
                        try(host, "styling " .. name .. " (its label)", function() C.count(); btn:BP_OnUnhovered() end)
                    end
                    if ok then
                        S.menuStyled = S.menuStyled + 1
                        out[#out + 1] = { name = name, slot = slot, focused = keepFocus and true or false }
                    end
                end
            end
        end
    end
    r.mbuttons = out
end
GL._styleMenuButtons = styleMenuButtons

-- The focus tick's part (game mode): a styled menu button holding key or pad focus on its slot's focus variant, back
-- when it leaves; one HasFocusedDescendants read per button, a SetStyle only on a change.
local function menuFocusTick(r, host, th)
    local list = r.mbuttons
    if not list or #list == 0 then return end
    -- story 30: a button is touched only while alive and on the record's screen (C.attached up to it); one that left
    -- goes out of the list and the record
    local top = find(r.path)
    if not top then return end
    local gone = nil
    for _, c in ipairs(list) do
        local b = widget(r, c.name)
        if b and not C.attached(b, top) then
            b = nil
            gone = gone or {}
            gone[#gone + 1] = c.name
        end
        if b then
            local okF, f = pcall(function() return b:HasFocusedDescendants() end)
            f = okF and f == true
            if f ~= c.focused then
                -- the focus variant filled again first: nothing else keeps it loaded, and a class loaded again has
                -- CoreGen's bare defaults
                local okFill = true
                if f then
                    local fn = nativeMenuStyle()
                    local pkg, short, path = C.menuStyleClass(c.slot, true)
                    local _, _, gstyle = C.gameMenuStyleClass(c.slot)
                    okFill = fn ~= nil and fillOne(host, fn, pkg, short, path, gstyle, GL._menuSpec(th.buttonStyle.standard, true))
                end
                local pkg, short = C.menuStyleClass(c.slot, f)
                local cls = okFill and classOf(pkg, short) or nil
                if cls and setStyle(host, "the focus of " .. c.name, b, cls) then
                    c.focused = f
                    if f then S.menuFocus = S.menuFocus + 1 end
                end
            end
        end
    end
    if gone then
        for _, nm in ipairs(gone) do r.refs[nm] = nil end
        local keep = {}
        local set = {}
        for _, nm in ipairs(gone) do set[nm] = true end
        for _, c in ipairs(list) do if not set[c.name] then keep[#keep + 1] = c end end
        r.mbuttons = keep
        S.detached = S.detached + #gone
    end
end
GL._menuFocusTick = menuFocusTick

-- ---------------------------------------------------------------- story 41: the enemy cards' hover frame

-- ESlateBrushDrawType RoundedBox, ESlateBrushRoundingType FixedRadius (0; HalfHeightRadius is 1: a pill, a circle on a square card,
-- as the first VM shot showed with the two the wrong way round).
local ROUNDED_BOX, FIXED_RADIUS = 4, 0
local CARD_RADIUS = 3 -- VM: a RoundedBox with all radii 0 drew a thin grey frame, not the accent
local CARD_STATES = { "Hovered", "Pressed" }
local function numOf(v) local n = tonumber(v) if n ~= nil and n == n then return n end return nil end
local function readRGBA(c)
    local r, g, b, a = numOf(c.R), numOf(c.G), numOf(c.B), numOf(c.A)
    if r == nil or g == nil or b == nil or a == nil then error("a colour is unreadable", 0) end
    return { R = r, G = g, B = b, A = a }
end
-- One state's brush as it is now (DrawAs, tint, outline colour and width are required; the rounding is kept when it reads), or
-- nil with the reason.
local function readCardBrush(button, state)
    local ok, snap = pcall(function()
        local br = button.WidgetStyle[state]
        local o = br.OutlineSettings
        local d, w = numOf(br.DrawAs), numOf(o.Width)
        if d == nil or w == nil then error("the draw type or the outline width is unreadable", 0) end
        local out = { draw = d, width = w, tint = readRGBA(br.TintColor.SpecifiedColor), outline = readRGBA(o.Color.SpecifiedColor),
            tintRule = numOf(br.TintColor.ColorUseRule), outlineRule = numOf(o.Color.ColorUseRule) }
        local okR, rt, cr = pcall(function()
            local c = o.CornerRadii
            return numOf(o.RoundingType), { X = numOf(c.X), Y = numOf(c.Y), Z = numOf(c.Z), W = numOf(c.W) }
        end)
        if okR and rt ~= nil and cr.X and cr.Y and cr.Z and cr.W then out.rounding, out.radii = rt, cr end
        return out
    end)
    if ok then return snap end
    return nil, firstLine(snap)
end
-- Writes snap's values onto button's state brush, each field on its own (one that fails does not stop the others); the
-- first failure is raised after all were tried.
local function writeCardBrush(button, state, snap)
    local first
    local function put(fn) local ok, err = pcall(fn) if not ok and not first then first = err end end
    local br = button.WidgetStyle[state]
    put(function() C.count(); br.DrawAs = snap.draw end)
    put(function() local t = br.TintColor C.count(); t.SpecifiedColor = snap.tint if snap.tintRule then t.ColorUseRule = snap.tintRule end end)
    put(function()
        local o = br.OutlineSettings
        C.count(); o.Color.SpecifiedColor = snap.outline
        if snap.outlineRule then o.Color.ColorUseRule = snap.outlineRule end
        o.Width = snap.width
        if snap.rounding then o.RoundingType = snap.rounding o.CornerRadii = snap.radii end
    end)
    if first then error(firstLine(first), 0) end
end
-- The frame's brush: no fill (alpha 0), the accent outline at the theme's frame width, corners of CARD_RADIUS.
local function cardFrame(gs)
    local a = gs.accent
    return { draw = ROUNDED_BOX, width = gs.frameW, tint = { R = a.r, G = a.g, B = a.b, A = 0 }, outline = { R = a.r, G = a.g, B = a.b, A = a.a },
        tintRule = 0, outlineRule = 0, rounding = FIXED_RADIUS, radii = { X = CARD_RADIUS, Y = CARD_RADIUS, Z = CARD_RADIUS, W = CARD_RADIUS } }
end
-- The cards of the open screen as { name, card } (every user widget of look.cards.classes under the screen's root), and the
-- tree's signature.
local function cardsOf(r, look)
    local scr = find(r.path)
    local root = scr and rootOf(scr) or nil
    local out, sig = {}, 0
    if not root then return out, sig end
    for _, short in ipairs(look.cards.classes) do
        local all, sg = findByClass(root, short)
        sig = sig + sg
        for _, c in ipairs(all) do
            local nm = nameOf(c)
            if nm then out[#out + 1] = { nm, c } end
        end
    end
    return out, sig
end
-- Each card button's Hovered and Pressed brushes as the accent frame, the old brushes recorded first (one op per card).
-- A card without its button or with an unreadable brush is skipped with one WARN per name; the others are styled.
local function styleCards(r, host, th, look)
    local cl = look.cards
    if not cl then return end
    local gs = th.gameScreen
    if not (gs.accent and gs.frameW) then return end
    local cards, sig = cardsOf(r, look)
    r.cardSig = sig
    for _, e in ipairs(cards) do
        local key = e[1] .. "/" .. cl.button
        if not r.savedKey[key .. "#cardhover"] then
            local root = rootOf(e[2])
            local btn = root and findNamed(root, { [cl.button] = true })[cl.button] or nil
            if not btn then
                C.warnOnce("game look " .. host .. "|card " .. e[1], "game look %s: the card '%s' has no '%s' (after a game patch?); its hover is not styled", host, e[1], cl.button)
            else
                local old, why = {}, nil
                for _, st in ipairs(CARD_STATES) do
                    old[st], why = readCardBrush(btn, st)
                    if not old[st] then why = st .. ": " .. tostring(why) break end
                end
                if why then
                    C.warnOnce("game look " .. host .. "|card " .. e[1], "game look %s: the card '%s' brush could not be read (%s); its hover is not styled", host, e[1], why)
                else
                    r.refs[key] = pathKey(btn)
                    GL._record(r, { key = key .. "#cardhover", kind = "cardhover", name = key, old = old })
                    try(host, "styling the card " .. e[1], function()
                        local frame = cardFrame(gs)
                        for _, st in ipairs(CARD_STATES) do writeCardBrush(btn, st, frame) end
                    end)
                end
            end
        end
    end
end
-- VM (story 41): the game puts a card button's whole style back at a hover change (Hovered turns to its own Border while the
-- pointer is on the card, then to its stock brush again when it leaves), and once more shortly after the screen opens, which
-- undid the frame. So each sync looks at every styled card (two reads) and writes the frame again where a brush is no longer
-- ours: never a new record (the first-open values stay), one guarded write per card.
local function keepCards(r, host, th)
    local gs = th.gameScreen
    if not (gs.accent and gs.frameW) then return end
    local frame
    for _, op in ipairs(r.saved) do
        if op.kind == "cardhover" and not op.gone then
            -- a card the game freed is dropped from the watch (a StaticFindObject miss scans every object, never per tick)
            local w = find(r.refs[op.name])
            if not w then op.gone = true end
            if w then
                local lost = false
                for _, st in ipairs(CARD_STATES) do
                    local okD, d = pcall(function() return numOf(w.WidgetStyle[st].DrawAs) end)
                    if okD and d ~= nil and d ~= ROUNDED_BOX then lost = true end
                end
                if lost then
                    frame = frame or cardFrame(gs)
                    if try(host, "styling the card " .. op.name .. " again", function()
                        for _, st in ipairs(CARD_STATES) do writeCardBrush(w, st, frame) end
                    end) then S.cardsKept = (S.cardsKept or 0) + 1 end
                end
            end
        end
    end
end

-- Whether the screen gained or lost cards since the styling (the tree's signature), looked at again at most every
-- GL.scanEvery calls (core's tick is 100 ms).
local function cardsChanged(r, look)
    if not (look.cards and r.cardSig ~= nil) then return false end
    r.cardScanN = (r.cardScanN or 0) + 1
    if r.cardScanN % GL.scanEvery ~= 0 then return false end
    local _, sig = cardsOf(r, look)
    return sig ~= r.cardSig
end

-- ---------------------------------------------------------------- apply / restore

-- ---------------------------------------------------------------- release 15 polish story 8: the Journal's Hide minimap button
-- The Journal's Hide minimap button (MapWidget.FieldMinimapButton) is made by the game's native code at run time: no name in
-- the widget tree and so no archetype to copy a style from. It is found as a property of the inner user widget
-- (look.nativeButtons), its four brushes, both paddings and its label's colour recorded as plain values first (as a card's
-- hover brush is), then drawn as C9 by StyleFlat on core's button class (the theme's standard button: the label takes the
-- style's foreground, so it follows hover and pressed). Its size, font and label size stay the game's. Restored from the
-- recorded values by a theme change, the screen's close and the unload; a map without the button (a kit map) is skipped.
local NB_STATES, NB_TRIES = { "Normal", "Hovered", "Pressed", "Disabled" }, 40
local function readPad(btn, field)
    local ok, v = pcall(function()
        local p = btn.WidgetStyle[field]
        local l, t, rr, b = numOf(p.Left), numOf(p.Top), numOf(p.Right), numOf(p.Bottom)
        if not (l and t and rr and b) then return nil end
        return { Left = l, Top = t, Right = rr, Bottom = b }
    end)
    return ok and v or nil
end
-- Writes recorded paddings back onto the button's style, each field on its own (the first failure is raised after all were tried).
local function writePads(btn, padN, padP)
    local first
    for _, f in ipairs({ { "NormalPadding", padN }, { "PressedPadding", padP } }) do
        local okP, errP = pcall(function()
            local pd = btn.WidgetStyle[f[1]]
            C.count(); pd.Left = f[2].Left pd.Top = f[2].Top pd.Right = f[2].Right pd.Bottom = f[2].Bottom
        end)
        if not okP and not first then first = errP end
    end
    if first then error(firstLine(first), 0) end
end
-- The first TextBlock below a button (a Button holds one child).
local function labelBelow(btn)
    local w = btn
    for _ = 1, 4 do
        if childCountOf(w) < 1 then return nil end
        local c = childAt(w, 0)
        if not C.valid(c) then return nil end
        if classNameOf(c) == "TextBlock" then return c end
        w = c
    end
    return nil
end
-- A native button of the look drawn as C9 (once per open: tries counted in r.nbN while the button isn't there yet).
function GL._styleNative(r, host, th, look)
    local names = look.nativeButtons
    if not (names and look.inner) or r.nbDone then return end
    r.nbN = (r.nbN or 0) + 1
    if r.nbN > NB_TRIES then r.nbDone = true return end
    local inner = widget(r, look.inner)
    if not inner then return end
    local left = 0
    for _, nm in ipairs(names) do
        local key = keyOf(look, nm)
        if not r.savedKey[key .. "#nbutton"] then
            local okB, btn = pcall(function() return inner[nm] end)
            if not (okB and C.valid(btn) and C.alive(btn)) then
                left = left + 1
            else
                local old, why = {}, nil
                for _, st in ipairs(NB_STATES) do
                    old[st], why = readCardBrush(btn, st)
                    if not old[st] then why = st .. ": " .. tostring(why) break end
                end
                local lb = labelBelow(btn)
                local oldC = lb and readTextColor(lb)
                local padN, padP = readPad(btn, "NormalPadding"), readPad(btn, "PressedPadding")
                if why or not (lb and oldC and padN and padP) then
                    C.warnOnce("game look " .. host .. "|" .. key, "game look %s: '%s' could not be read (%s); it keeps the game's look", host, key, why or "its label, colour or padding")
                else
                    local bcdo = cdoOf("button")
                    if bcdo then
                        r.refs[key], r.refs[key .. "/label"] = pathKey(btn), pathKey(lb)
                        GL._record(r, { key = key .. "#nbutton", kind = "nbutton", name = key, old = old, padN = padN, padP = padP })
                        GL._record(r, { key = key .. "/label", kind = "text", name = key .. "/label", color = oldC })
                        flatOn(host, "styling " .. key, bcdo, btn, TH.flatArgs(th.buttonStyle.standard, false))
                        -- the button keeps the game's padding (its height, its pressed shift): StyleFlat's own pressed shift is not wanted here
                        try(host, "the padding of " .. key, writePads, btn, padN, padP)
                        try(host, "the label of " .. key, function() C.count(); bcdo:LabelUsesForeground(lb) end)
                        S.nativeStyled = (S.nativeStyled or 0) + 1
                    else
                        left = left + 1
                    end
                end
            end
        end
    end
    if left == 0 then r.nbDone = true end
end

local function applyFrame(r, host, s, th)
    local look = C.lookOf(host)
    local gs, ty = th.gameScreen, th.type
    local bg = widget(r, look.background)
    if bg then flatImage(r, host, look.background, bg, "panel", gs.panel) end
    -- story 37: the first page's worn panel flat in the same colour
    local pbg = look.page and widget(r, look.page.background)
    if pbg then flatImage(r, host, look.page.background, pbg, "panel", gs.panel) end
    -- story 14 (V8.3.3): the page's panel is the Border in the NNStartSurface frame (a SizeBox)
    local surf = look.page and look.page.surface and widget(r, look.page.surface)
    if surf then
        local okB, bd = pcall(function() return surf:GetContent() end)
        if okB and C.valid(bd) and classNameOf(bd) == "Border" then flatBorder(r, host, look.page.surface .. "/panel", bd, gs.panel)
        else C.warnOnce("game look panel " .. host, "game look %s: the content of '%s' is not a Border (after a game patch?); the page's panel is not styled", host, look.page.surface) end
    end
    for _, t in ipairs(look.texts or {}) do
        local tb = named(r, host, look, t[1])
        local role = ty[t[2]]
        -- story 8: text on the Journal's paper takes the paper inks (the role's font and size, the paper's colour)
        local ink = role and t[3] and gs.paper and gs.paper[t[3]] or nil
        if ink then role = { font = role.font, size = role.size, tracking = role.tracking, color = ink } end
        if tb and role then styleText(r, host, keyOf(look, t[1]), tb, role) end
    end
    -- story 7: panels flat in the theme's panel colour, rules in its divider colour
    for _, n in ipairs(look.panels or {}) do
        local img = named(r, host, look, n)
        if img then flatImage(r, host, keyOf(look, n), img, nil, gs.panel) end
    end
    for _, n in ipairs(look.rules or {}) do
        local img = named(r, host, look, n)
        if img then flatImage(r, host, keyOf(look, n), img, nil, gs.rule) end
    end
    -- the title block as the standard panel places it (VM, story 5: the game's title ended 26 units above the panel):
    -- the eyebrow at panel.titleTop, the title eyebrowGap under the eyebrow's height, each at its own left
    local eb, tt
    for _, t in ipairs(look.titleMove and look.texts or {}) do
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
    -- the rest is Create World's rows and pickers, then (story 8) its buttons and boxes
    local pk = look.picker or {}
    for _, row in ipairs(C.lookRows(look)) do -- story 37: the first page's rows too
        local lb = widget(r, row.label)
        if lb then styleText(r, host, row.label, lb, ty.rowTitle) end
        local st = widget(r, row.strip)
        if st then flatImage(r, host, row.strip, st, "strip", gs.strip) end
        local ch = row.choice and widget(r, row.choice)
        if ch then flatChoice(r, host, row.choice, ch) end
        local ctl = row.control and widget(r, row.control)
        if ctl and classNameOf(ctl) == "CheckBox" then -- design language ticket 46
            local arch, path = archetypeOf(host, row.control)
            if arch then styleCheckBox(r, host, th, row.control, ctl, path) end
        end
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
    styleControls(r, host, th, look)
    styleMenuButtons(r, host, th, look) -- story 10
    styleCards(r, host, th, look) -- story 41
end

-- Story 14: the game tab bar pinned above the scrolling body (game/tabs.lua puts it in the panel's Overlay, the body's
-- parent): core's WBP_<Core>Panel among the panel's children, or nil.
local function pinnedBar(r, look)
    local ov = look.panel and widget(r, look.panel) or nil
    if not ov then return nil end
    for i = 0, childCountOf(ov) - 1 do
        local c = childAt(ov, i)
        if c and classNameOf(c) == C.PANEL_SHORT then return c end
    end
    return nil
end

-- Whether the body and the footer are stacked in one VerticalBox (World Settings since game V8.3.3): the footer then takes
-- its own room below the body, and padding the body for it would leave a blank band of the footer's height.
local function stacked(sc, ft)
    local ok, same = pcall(function()
        local a, b = sc:GetParent(), ft:GetParent()
        return C.valid(a) and C.valid(b) and classNameOf(a) == "VerticalBox" and C.pathOf(a) == C.pathOf(b)
    end)
    return ok and same == true
end

-- The scrolling body's bottom padding fitted to the footer (any theme), and (story 14) its top padding raised by the
-- pinned tab bar's height plus the theme's gameBarGap, the bar sitting in that room. Re-checked on every sync (the
-- key-hint bar joins the footer after the open). The whole original padding is recorded once, put back by the restore.
local function fit(r, host, th)
    local look = C.lookOf(host)
    if not (look.scroll and look.footer) then return end
    local sc, ft = widget(r, look.scroll), widget(r, look.footer)
    if not (sc and ft) then return end
    local okH, fh = pcall(function() C.count(); ft:ForceLayoutPrepass(); local d = ft:GetDesiredSize() return tonumber(d.Y) end)
    local okB, fb = pcall(function() return tonumber(ft.Slot.Padding.Bottom) end)
    local okP, pad = pcall(function() local p = sc.Slot.Padding return { Left = tonumber(p.Left), Top = tonumber(p.Top), Right = tonumber(p.Right), Bottom = tonumber(p.Bottom) } end)
    if not (okH and fh and fh > 0 and okP and pad and pad.Bottom) then return end
    local key = look.scroll .. "#pad"
    if not r.savedKey[key] then GL._record(r, { key = key, kind = "pad", name = look.scroll, pad = { Left = pad.Left, Top = pad.Top, Right = pad.Right, Bottom = pad.Bottom } }) end
    local orig
    for _, op in ipairs(r.saved) do if op.key == key then orig = op.pad end end
    local want = stacked(sc, ft) and orig.Bottom or GL._fitPad(orig.Bottom, fh, okB and fb or 0, th.gameScreen.footerGap)
    local wantTop = orig.Top
    local bar = pinnedBar(r, look)
    if bar then
        local okT, bh = pcall(function() C.count(); bar:ForceLayoutPrepass(); local d = bar:GetDesiredSize() return tonumber(d.Y) end)
        if okT and bh and bh > 0 then
            wantTop = math.floor((orig.Top + bh + (th.gameBarGap or 0)) * 10 + 0.5) / 10
            -- the bar at the body's own left, right and top; its slot is this mod's, not the game's (nothing to restore)
            try(host, "placing the pinned tab bar", function()
                C.count(); bar.Slot:SetPadding({ Left = orig.Left, Top = orig.Top, Right = orig.Right, Bottom = 0 })
            end)
        end
    end
    if math.abs(want - pad.Bottom) <= 0.5 and math.abs(wantTop - pad.Top) <= 0.5 then return end
    if try(host, "fitting the body above the footer", function()
        C.count(); sc.Slot:SetPadding({ Left = pad.Left, Top = wantTop, Right = pad.Right, Bottom = want })
    end) then S.fits = S.fits + 1 end
end

local function restoreOp(r, host, op)
    local w = find(r.refs[op.name])
    if not w then S.skipped = S.skipped + 1 return end
    -- story 30: a menu button's style goes back only while it is on the record's screen (one that left is touched no more)
    if op.kind == "mstyle" then
        local top = find(r.path)
        if not (top and C.attached(w, top)) then S.skipped = S.skipped + 1 return end
    end
    local ok, err = pcall(function()
        if op.kind == "text" then
            if op.font and op.font.face and op.font.size then setFont(w, op.font.face, op.font.size, op.font.spacing) end
            C.count(); w:SetColorAndOpacity(slate(op.color))
        elseif op.kind == "image" then
            -- the Image's own material by its path, else the theme key's; with neither, the Image is left flat
            -- (its colour too: the old colour on no material would draw a white panel or strip), one WARN
            if op.none then
                C.count(); w:SetColorAndOpacity(lin(op.color)) -- drawn without a material before too (a rule)
            else
                local mat = op.res and C.found(op.res) or nil
                if not mat and op.mat then mat = A.get("mat:" .. op.mat) end
                if not mat then error("its material could not be found; it stays flat (not its colour either)", 0) end
                C.count(); w:SetBrushResourceObject(mat)
                C.count(); w:SetColorAndOpacity(lin(op.color))
            end
        elseif op.kind == "border" then
            -- story 13: a Border's own material by its path, then its brush colour
            local mat = op.res and C.found(op.res) or nil
            if not mat then error("its material could not be found; it stays flat", 0) end
            C.count(); w:SetBrushFromMaterial(mat)
            C.count(); w:SetBrushColor(lin(op.color))
        elseif op.kind == "choice" then
            -- story 14: the choice button's worn brushes drawn again
            for st, d in pairs(op.old) do
                local br = w.WidgetStyle[st]
                C.count(); br.DrawAs = d
            end
        elseif op.kind == "boxborder" then
            -- story 10: the game's thin border around a text box drawn again
            C.count(); w.Background.DrawAs = op.draw
        elseif op.kind == "stretch" then
            C.count(); w:SetStretchDirection(op.value)
        elseif op.kind == "vis" then
            -- story 46: a game picker shown again (it was collapsed behind its drop-down)
            C.count(); w:SetVisibility(op.value)
        elseif op.kind == "button" then
            C.count(); w:SetBackgroundColor(lin(op.color))
        elseif op.kind == "pad" then
            C.count(); w.Slot:SetPadding(op.pad)
        elseif op.kind == "pos" then
            C.count(); w.Slot:SetPosition(op.pos)
        elseif op.kind == "mstyle" then
            -- story 10: the button's original style class back, then its label for the live state
            local pkg, short = op.orig:match("^(.-)%.([^%.]+)$")
            local cls = pkg and classOf(pkg, short) or nil
            if not cls then error("its style class " .. op.orig .. " could not be loaded; it keeps " .. C.NAME .. "'s", 0) end
            C.count(); w:SetStyle(cls)
            C.count(); w:BP_OnUnhovered()
        elseif op.kind == "cardhover" then
            -- story 41: the card button's Hovered and Pressed brushes as they were (each field on its own)
            local first
            for _, st in ipairs(CARD_STATES) do
                local okS, errS = pcall(writeCardBrush, w, st, op.old[st])
                if not okS and not first then first = errS end
            end
            if first then error(firstLine(first), 0) end
        elseif op.kind == "nbutton" then
            -- story 8: the native button's brushes and paddings as they were (each field on its own)
            local first
            for _, st in ipairs(NB_STATES) do
                local okS, errS = pcall(writeCardBrush, w, st, op.old[st])
                if not okS and not first then first = errS end
            end
            local okP, errP = pcall(writePads, w, op.padN, op.padP)
            if not okP and not first then first = errP end
            if first then error(firstLine(first), 0) end
        elseif op.kind == "cbstyle" then
            -- design language ticket 46: the check box's style back from its archetype
            local from = op.archetype and C.found(op.archetype) or nil
            local cdo = cdoOf("button")
            if not (from and cdo) then error("its archetype or " .. C.NAME .. "'s widget class is gone; it keeps the restyled look", 0) end
            C.count(); cdo:CopyCheckBoxStyle(from, w)
        elseif op.kind == "bstyle" or op.kind == "tstyle" then
            -- story 8: the style back from the widget's archetype (the screen class's untouched template)
            local from = op.archetype and C.found(op.archetype) or nil
            local cdo = cdoOf(op.kind == "bstyle" and "button" or "textbox")
            if not (from and cdo) then error("its archetype or " .. C.NAME .. "'s widget class is gone; it keeps the restyled look", 0) end
            if op.kind == "bstyle" then C.count(); cdo:CopyButtonStyle(from, w)
            else C.count(); cdo:CopyBoxStyle(from, w) end
        end
    end)
    if ok then S.restored = S.restored + 1
    else C.warnOnce("game look restore " .. host .. "|" .. op.key, "game look %s: putting '%s' back failed: %s", host, op.key, firstLine(err)) end
end

-- ---------------------------------------------------------------- story 46: the game's pickers as drop-downs
-- Under a frame theme (Polar Night) each game picker (MultipleSelectBox_C) on the screen is collapsed (kept, not removed) and
-- a core drop-down (ui/dropdown.lua) is drawn next to it, in the picker's parent box and with its slot values: it lists
-- the picker's own Items (map mods too: map/choice.lua adds them later, so the options follow Items) and, on a choice,
-- drives the real picker the way arrow clicks do (the bound next / previous handlers, one per index, so the game's
-- OnSelectionChanged handler and map/choice.lua see what an arrow click gives). A change the game made (a preset load,
-- a reset) is followed back every FIT_EVERY syncs. The drop-downs are removed and the picker shown again by the restore
-- (a theme change, the screen's close); a picker the drop-down can't be made for (no box parent, an option the
-- drop-down refuses) keeps its arrows, with one WARN.
local GP_BOXES = { VerticalBox = true, HorizontalBox = true, ScrollBox = true }
local GP_COLLAPSED = 1 -- ESlateVisibility::Collapsed
local GP_MAX = 64
local GP_RETRY = 20

-- The text of an engine string value (a plain string, a FString or the unit tests' fake), or nil.
local function gpText(v)
    if type(v) == "string" then return v end
    if type(v) == "userdata" or type(v) == "table" then
        local ok, s = pcall(function() return v:ToString() end)
        if ok and type(s) == "string" then return s end
        local okG, g = pcall(function() return v:get() end)
        if okG and g ~= v then return gpText(g) end
    end
    return nil
end

-- A picker's Items as a list of strings (at most GP_MAX + 1 read), or nil.
function GL._itemsOf(m)
    local items = {}
    local ok = pcall(function()
        m.Items:ForEach(function(_, el)
            if #items <= GP_MAX then items[#items + 1] = gpText(el) or "" end
        end)
    end)
    return ok and items or nil
end

-- Items -> the drop-down's options (a copy), or nil and why: 1 to 64 entries, each 1 to 64 characters of one line.
function GL._pickerOptions(items)
    if type(items) ~= "table" then return nil, "its options could not be read" end
    local n = #items
    if n < 1 then return nil, "it has no options yet" end
    if n > GP_MAX then return nil, "it has more than " .. GP_MAX .. " options" end
    local out = {}
    for i = 1, n do
        local t = items[i]
        if type(t) ~= "string" or #t < 1 or #t > 256 then return nil, "option " .. i .. " is empty or too long" end
        local len = utf8.len(t)
        if not len or len > 64 then return nil, "option " .. i .. " is not 1 to 64 characters of text" end
        if t:find("[%z\1-\31\127]") then return nil, "option " .. i .. " has a control character" end
        out[i] = t
    end
    return out
end

local function gpKey(opts) return table.concat(opts, "\0") end

-- The picker's real state: its selected index (0-based, -1 when none), and its bound arrow handlers.
local function gpFnName(path) return (tostring(path):match(":([^:]+)$")) end
local GP_ACC = {
    index = function(m)
        local ok, i = pcall(function() C.count(); return m:GetSelectedIndex() end)
        return ok and math.tointeger(tonumber(i)) or nil
    end,
    next = function(m) local f = gpFnName(C.MSB_NEXT_FN); C.count(); m[f](m) end,
    prev = function(m) local f = gpFnName(C.MSB_PREV_FN); C.count(); m[f](m) end,
}
GL._GP_ACC = GP_ACC

-- Drives picker m to want (1-based) with its arrow handlers, one step each (no wrap; each broadcasts the game's
-- OnSelectionChanged as a click does). acc: the accessors (tests give fakes). Returns whether it got there, and the steps.
function GL._driveTo(m, want, acc)
    acc = acc or GP_ACC
    if math.type(want) ~= "integer" or want < 1 or want > GP_MAX then return false, 0 end
    local steps = 0
    while steps <= GP_MAX + 1 do
        local cur = acc.index(m)
        if cur == nil then return false, steps end
        if cur == want - 1 then return true, steps end
        local ok = pcall(cur < want - 1 and acc.next or acc.prev, m)
        steps = steps + 1
        if not ok then return false, steps end
        -- a step that left the index where it was (the end, a game refusing): no more calls
        if acc.index(m) == cur then return false, steps end
    end
    return acc.index(m) == want - 1, steps
end

-- The name of the box a picker sits in, or nil and why (the chain up to three levels, for the WARN).
function GL._boxOf(m)
    local ok, p = pcall(function() return m:GetParent() end)
    if not (ok and C.valid(p)) then
        ok, p = pcall(function() return m.Slot.Parent end)
    end
    if not (ok and C.valid(p)) then return nil, "it has no parent panel" end
    local cls, nm = classNameOf(p), nameOf(p)
    if nm and GP_BOXES[cls] then return nm, cls end
    local chain, w = {}, p
    for _ = 1, 3 do
        chain[#chain + 1] = tostring(nameOf(w)) .. " (" .. tostring(classNameOf(w)) .. ")"
        local okU, up = pcall(function() return w:GetParent() end)
        if not (okU and C.valid(up)) then break end
        w = up
    end
    return nil, "its parent is not a VerticalBox, HorizontalBox or ScrollBox: " .. table.concat(chain, " < ")
end

-- The calls the drop-down overlay makes (tests give fakes through GL._gpEnv; false turns the overlay off).
local function gpEnv()
    if GL._gpEnv ~= nil then return GL._gpEnv or nil end
    local DD = require(BASE .. ".ui.dropdown")
    local X = require(BASE .. ".ui.text")
    return {
        create = DD.create, set = DD.set, setOptions = DD.setOptions, get = DD.get, remove = DD.remove, setEnabled = DD.setEnabled,
        live = function(id)
            local el = C.els[id]
            if not el or el.removed then return nil end
            return X._liveWidget(el)
        end,
        mark = function(id) local el = C.els[id] if el then el.gamePicker = true end end,
        saveSlot = X._saveSlot, restoreSlot = X._restoreSlot,
    }
end

local function gpEnabled(m)
    local ok, v = pcall(function() return m:GetIsEnabled() end)
    if ok and type(v) == "boolean" then return v end
    return true
end

-- A choice made in picker ctl's drop-down: the real picker follows (while r is still the host's record).
local function gpChosen(host, r, ctl, index)
    if R[host] ~= r then return end
    local m = widget(r, ctl)
    if not m then return end
    local okD, reached = pcall(GL._driveTo, m, index)
    if not (okD and reached) then
        C.warnOnce("game look gp drive " .. host .. "|" .. ctl, "game look %s: the picker '%s' did not reach option %d; its drop-down follows the picker again", host, ctl, index)
    end
end

-- One picker m (of row): its drop-down made, or kept in step. Returns how many things it set.
local function gpOne(r, host, env, row, m)
    local ctl = row.control
    local opts, why = GL._pickerOptions(GL._itemsOf(m))
    local e = r.gp[ctl]
    if not opts then
        if not e then C.warnOnce("game look gp " .. host .. "|" .. ctl, "game look %s: the picker '%s' keeps its arrows: %s", host, ctl, why) end
        return 0
    end
    local cur = GP_ACC.index(m)
    local idx = (cur and cur >= 0 and cur < #opts) and cur + 1 or 1
    local n = 0
    if not e then
        local box, whyBox = GL._boxOf(m)
        if not box then
            r.gpOff[ctl] = true
            C.warnOnce("game look gp " .. host .. "|" .. ctl, "game look %s: the picker '%s' keeps its arrows: %s", host, ctl, whyBox)
            return 0
        end
        local id = "gp-" .. ctl
        local slot = env.saveSlot and env.saveSlot(m) or nil
        local ok, h = pcall(env.create, { id = id, options = opts, selected = idx,
            onChange = function(_, index) gpChosen(host, r, ctl, index) end,
            place = { host = host, container = box, after = ctl } })
        if not ok then
            r.gpOff[ctl] = true
            S.failures = S.failures + 1
            C.warnOnce("game look gp " .. host .. "|" .. ctl, "game look %s: the picker '%s' keeps its arrows: its drop-down could not be made: %s", host, ctl, firstLine(h))
            return 0
        end
        if env.mark then env.mark(id) end
        e = { id = id, handle = h, key = gpKey(opts), box = box, slot = slot, enabled = true }
        r.gp[ctl] = e
        n = 1
    else
        local keyNow = gpKey(opts)
        if keyNow ~= e.key then
            if try(host, "the picker drop-down's options", env.setOptions, e.handle, opts, idx) then e.key = keyNow n = 1 end
        else
            local okG, shown = pcall(env.get, e.handle)
            if okG and shown ~= idx then
                if try(host, "the picker drop-down's choice", env.set, e.handle, idx) then n = 1 end
            end
        end
    end
    local en = gpEnabled(m)
    if e.enabled ~= en then
        if try(host, "the picker drop-down's enabled state", env.setEnabled, e.handle, en) then e.enabled = en end
    end
    -- once the drop-down is on screen: the picker's slot values onto it, and the picker out of the way
    local w = env.live(e.id)
    if not w then r.gpPend = true end -- made but not on screen yet: the next sync looks again
    if w then
        -- the drop-down's address, never the object, is kept between ticks
        local okA, addr = pcall(function() return w:GetAddress() end)
        if e.slot and env.restoreSlot and okA and e.slotFor ~= addr then
            pcall(env.restoreSlot, w, e.slot, e.box)
            e.slotFor = addr
        end
        local okV, vis = pcall(function() return tonumber(m:GetVisibility()) end)
        if okV and vis and vis ~= GP_COLLAPSED then
            if not e.visRecorded then
                e.visRecorded = true -- the picker's own visibility, once; a later re-show by the game is only collapsed again
                GL._record(r, { key = ctl .. "#vis", kind = "vis", name = ctl, value = vis })
            end
            -- a picker holding keyboard or pad focus hands it to the drop-down before it goes
            local okF, hasF = pcall(function() return m:HasFocusedDescendants() end)
            if okF and hasF == true then pcall(function() C.count(); w.Btn:SetKeyboardFocus() end) end
            try(host, "collapsing the picker", function() C.count(); m:SetVisibility(GP_COLLAPSED) end)
            n = n + 1
        end
    end
    return n
end

-- Every picker of the screen's rows: its drop-down made or kept in step. Returns how many things it set.
-- budgetMs (the early path): stops after the picker that takes the pass past it and sets r.gpMore, so the rest is drawn on the
-- next frame (release 15 polish story 6: the first pass drew all of them in 22-27 ms).
function GL._syncPickers(r, host, th, look, budgetMs)
    local pk = look.picker or {}
    if not (th.gameScreen.frame and pk.class) then return 0 end
    local env = gpEnv()
    if not env then return 0 end
    r.gp, r.gpOff = r.gp or {}, r.gpOff or {}
    -- a picker given up on (no parent yet, a refused create) is tried again every GP_RETRY passes; its WARN stays once
    r.gpPass = (r.gpPass or 0) + 1
    if r.gpPass % GP_RETRY == 0 then r.gpOff = {} end
    local n = 0
    local t0 = os.clock()
    r.gpMore, r.gpPend = false, false
    for _, row in ipairs(C.lookRows(look)) do
        if budgetMs and n > 0 and (os.clock() - t0) * 1000 >= budgetMs then r.gpMore = true break end
        local m = row.control and not r.gpOff[row.control] and widget(r, row.control)
        if m and classNameOf(m) == pk.class then
            local ok, res = pcall(gpOne, r, host, env, row, m)
            if ok then n = n + res
            else
                r.gpOff[row.control] = true
                S.failures = S.failures + 1
                C.warnOnce("game look gp " .. host .. "|" .. row.control, "game look %s: the picker '%s' keeps its arrows: %s", host, row.control, firstLine(res))
            end
        end
    end
    -- release 15 polish story 6: the pass runs on every sync while it is drawing (or has drawn nothing yet), then on the cadence
    if n > 0 then r.gpAny = true end
    r.gpHot = n > 0 or r.gpPend
    return n
end

GL._gpEnvReal = gpEnv

-- The drop-downs of record r removed (the restore's ops show the pickers again). Never raises.
function GL._removePickers(r)
    local gp = r and r.gp
    if not gp then return 0 end
    r.gp = nil
    local okE, env = pcall(gpEnv)
    local n = 0
    for _, e in pairs(gp) do
        if okE and env then
            local ok, err = pcall(env.remove, e.handle)
            if ok then n = n + 1 else C.warnOnce("game look gp remove " .. e.id, "game look: removing the drop-down '%s' failed: %s", e.id, firstLine(err)) end
        end
    end
    return n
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
    GL._removePickers(r) -- story 46: the pickers' drop-downs go with the look, whether or not the screen is still open
    if s and C.pathOf(s) == r.path then
        S.restores = S.restores + 1
        for i = #r.saved, 1, -1 do restoreOp(r, host, r.saved[i]); n = n + 1 end
        if r.band then r.band = nil end
        r.controls = nil
        r.mbuttons = nil
    end
    freeRefs(r)
    R[host] = nil
    return n
end

local GP_EAGER = 30 -- syncs (about 2 s) in which the pickers are drawn on every sync while there are some to draw
local PICKER_BUDGET_MS = 8 -- the early path draws the pickers in passes of about this long (a frame is 16 ms)
local FIT_EVERY = 5 -- core's tick is 100 ms: the footer is measured again at most every 500 ms

-- Game update V8.3.3 story 68 (CWAUDIT): a picker's value text the game drew back in its own font after the styling (the
-- Start Game page's preset picker on Create World's first tab read font 28 and the game's colour at the open while the other
-- pickers read the theme's 22) is styled again: every FIT_EVERY syncs, each row's picker value whose font size is not the
-- role's by more than 0.5 gets the role's font and colour (styleText records it first when no record holds it yet).
-- Returns how many it set (the unit test drives it with fakes through GL._fixValues).
function GL._fixValues(r, host, th, look)
    local pk, ty, n = look.picker or {}, th.type, 0
    if not (pk.value and pk.class and ty.value) then return 0 end
    for _, row in ipairs(C.lookRows(look)) do
        local ctl = row.control and widget(r, row.control)
        if ctl and classNameOf(ctl) == pk.class then
            local v = part(r, host, row.control, pk.value)
            local f = v and readFont(v)
            if f and f.size and math.abs(f.size - ty.value.size) > 0.5 then
                local key = row.control .. "/" .. pk.value
                if r.savedKey[key] then
                    try(host, "restyling " .. key, function()
                        setFont(v, ty.value.font, ty.value.size, ty.value.tracking)
                        C.count(); v:SetColorAndOpacity(slate(ty.value.color))
                    end)
                else
                    styleText(r, host, key, v, ty.value)
                end
                n = n + 1
            end
        end
    end
    return n
end
-- The screen s of host in theme name, with the footer fit unless noFit (core's tick, GL._coreTick, is the only caller in
-- game: no other state records or sets a game widget). A new open starts a new record; a change of the theme or of the
-- fit on the same open restores the old look first, then applies the new one. Returns the record.
-- defer (the early path, GL._early): "apply" holds the pickers and the fit back on the sync that styles the screen, "pickers"
-- holds the fit back: the first styling is split over consecutive frames (release 15 polish story 6: one tick took 21-55 ms).
function GL.sync(host, s, name, noFit, defer)
    local look = C.lookOf(host)
    if not (look and s) then return nil end
    local th = TH.themes[name] or TH.themes[TH.DEFAULT]
    name = th.name
    local withFit = not noFit
    local path = C.pathOf(s)
    local r = R[host]
    if r and r.path ~= path then GL._removePickers(r) freeRefs(r) R[host] = nil r = nil end
    if r and r.theme ~= nil and (r.theme ~= name or r.fit ~= withFit) then GL.restore(host, s) r = nil end
    if not r then r = GL._newRecord(path, host) R[host] = r end
    ensureFound(r, host, s)
    -- story 10: an entry the column gained since the styling (Mod Manager inserts MANAGE MODS a tick or two after the
    -- open) makes the record partial: this tick styles it
    if th.gameScreen.frame and r.theme == name and not r.partial and entriesChanged(r, look) then r.partial = true end
    if th.gameScreen.frame and r.theme == name and not r.partial and look.cards then -- story 41
        keepCards(r, host, th)
        if cardsChanged(r, look) then r.partial = true end
    end
    local applied = false
    if th.gameScreen.frame and (r.theme ~= name or r.partial) then
        r.partial = false
        applied = true
        local ok, err = pcall(applyFrame, r, host, s, th)
        if not ok then C.warnOnce("game look apply " .. host, "game look %s: styling the screen failed: %s", host, firstLine(err)) end
        S.applies = S.applies + 1
    end
    r.theme, r.frame, r.fit = name, th.gameScreen.frame, withFit
    if th.gameScreen.frame and look.nativeButtons then
        try(host, "the native buttons", GL._styleNative, r, host, th, look)
    end
    if defer == "apply" and applied then return r end
    if th.gameScreen.frame and not r.partial and look.picker then -- story 68
        r.valueN = (r.valueN or 0) + 1
        if defer == "pickers" or (r.valueN - 1) % FIT_EVERY == 0 or (r.valueN <= GP_EAGER and (r.gpHot or not r.gpAny)) then
            try(host, "restyling the picker values", GL._fixValues, r, host, th, look)
            try(host, "drawing the pickers as drop-downs", GL._syncPickers, r, host, th, look, (defer == "pickers" or defer == "fit") and PICKER_BUDGET_MS or nil) -- story 46
        end
    end
    if defer == "pickers" then return r end
    -- the footer fit only with an owner (its key-hint bar joins the footer after the open), at most every FIT_EVERY syncs,
    -- and only on a screen with a scrolling body and a footer (story 7)
    if withFit and look.scroll and look.footer then
        r.fitN = (r.fitN or 0) + 1
        if (r.fitN - 1) % FIT_EVERY == 0 then
            local okF, errF = pcall(fit, r, host, th)
            if not okF then C.warnOnce("game look fit " .. host, "game look %s: fitting the body failed: %s", host, firstLine(errF)) end
        end
    end
    return r
end

-- The theme host's open screen s is drawn in with its frame (Polar Night), or nil: the audit's "styled host" and the
-- owner's Up rule. This state's own record when it holds one for s (core's); else the host's resolved theme
-- (C.themeNameOfHost: the setting, else the owner's, else nightmare), which is what core's state applies.
function GL.styled(host, s)
    if not s then return nil end
    local r = R[host]
    if r and C.pathOf(s) == r.path then return r.frame and r.theme or nil end
    local ok, name = pcall(C.themeNameOfHost, host)
    local th = ok and TH.themes[name] or nil
    if th and th.gameScreen.frame then return name end
    return nil
end

-- ---------------------------------------------------------------- the focus look (core's loop; the owner's key tick)

-- The child of body holding keyboard or pad focus and its name, or nil.
local function focusedChild(body)
    local okF, any = pcall(function() return body:HasFocusedDescendants() end)
    if not (okF and any == true) then return nil, nil end
    for i = 0, childCountOf(body) - 1 do
        local c = childAt(body, i)
        local okC, has = pcall(function() return c:HasFocusedDescendants() end)
        if c and okC and has == true then return c, nameOf(c) end
    end
    return nil, nil
end

-- The host-table rows (byName: row name -> row) of the open body: its direct children, and (V8.3.3: the rows sit in the
-- four tab groups) one level inside a child that is not itself a row, when that child is alive and drawn. Re-found by
-- child walk every call, no object kept; fn(child, name) is called for each row. Bounded: the body and one level.
local function eachRow(body, byName, fn)
    for i = 0, childCountOf(body) - 1 do
        local c = childAt(body, i)
        local n = c and nameOf(c)
        if n and byName[n] then
            fn(c, n)
        elseif c and C.alive(c) then
            local okV, v = pcall(function() return c:GetVisibility() end)
            if okV and C.drawn(tonumber(v) or 1) then
                for j = 0, childCountOf(c) - 1 do
                    local g = childAt(c, j)
                    local gn = g and nameOf(g)
                    if gn and byName[gn] then fn(g, gn) end
                end
            end
        end
    end
end

-- The name of the host-table row holding focus in the body (a direct child, or inside a drawn group), else the name of
-- the focused body child (as focusedChild), or nil.
local function focusedRowName(body, byName)
    local okF, any = pcall(function() return body:HasFocusedDescendants() end)
    if not (okF and any == true) then return nil end
    local found = nil
    eachRow(body, byName, function(c, n)
        if found then return end
        local okC, has = pcall(function() return c:HasFocusedDescendants() end)
        if okC and has == true then found = n end
    end)
    if found then return found end
    local _, name = focusedChild(body)
    return name
end

-- The owner's mode: only this state's own core rows (WBP_<Core>Row, rowLook(w, on) draws the band and says whether w
-- was one) under a frame theme. Its own small state per host and open (the body's path, the focused child's name, the
-- path of the row holding the band); no record, no game widget set.
local OWN = {} -- host -> { path, body = path | false, focus = name, band = path }
GL._own = OWN
local function ownerFocus(host, s, rowLook)
    local path = C.pathOf(s)
    local o = OWN[host]
    if not o or o.path ~= path then o = { path = path } OWN[host] = o end
    local th = C.themeOfHost(host)
    local fw, fname = nil, nil
    if th and th.gameScreen.frame then
        if o.body == nil then
            local look = C.lookOf(host) or {}
            local root = rootOf(s)
            local b = root and look.body and findNamed(root, { [look.body] = true })[look.body] or nil
            o.body = b and pathKey(b) or false
        end
        local body = o.body and find(o.body) or nil
        if body then fw, fname = focusedChild(body) end
    end
    if fname == o.focus then return end
    o.focus = fname
    if o.band then
        local old = find(o.band)
        if old then pcall(rowLook, old, false) end
        o.band = nil
    end
    if fw then
        local okL, yes = pcall(rowLook, fw, true)
        if okL and yes then
            o.band = pathKey(fw)
            S.bands = S.bands + 1
        end
    end
end

-- Story 48: the game's menu widget (native) scales a hovered or focused button of the first page (a choice, CONFIGURE) to
-- 1.014 about its centre, which moves the group's label and picker by about 2 px (VM, V8.3.6). Under a frame theme the scale
-- goes back to 1 at the tick; the colour change stays. Nothing to restore: the game sets the scale again at its next change.
-- Release 15 polish story 2: the session name box (Button_136) and every other box frame of the look scales the same way (the
-- game focuses it when the screen opens and again when a drop-down's pick returns focus to it; V8.3.8: 1.014 at rest, which
-- also pushed its left edge under the window border), so the boxes' frames are held too.
local function holdStill(r, host, look)
    if not look then return end
    local names = {}
    for _, row in ipairs(look.pageRows or {}) do names[#names + 1] = row.row end
    for _, bx in ipairs(look.boxes or {}) do names[#names + 1] = bx.frame end
    for _, nm in ipairs(names) do
        local b = widget(r, nm)
        if b then
            local okR, off = pcall(function()
                local sc = b.RenderTransform.Scale
                return math.abs(tonumber(sc.X) - 1) > 0.0005 or math.abs(tonumber(sc.Y) - 1) > 0.0005
            end)
            if not okR then
                C.warnOnce("game look still read " .. host, "game look %s: the scale of '%s' could not be read; it is not held still", host, nm)
            elseif off then
                try(host, "holding " .. nm .. " still", function() C.count(); b:SetRenderScale({ X = 1, Y = 1 }) end)
            end
        end
    end
end
-- Game mode (core's tick, rowLook nil): the strip of the game row holding keyboard or pad focus in rowFocus, and the
-- hovered or focused picker arrows in the accent, under a frame theme; never a core row. Owner mode (rowLook given,
-- game/tabs.lua's key tick): ownerFocus above. Polled.
function GL.focusTick(host, s, rowLook)
    if not s then return end
    if rowLook ~= nil then return ownerFocus(host, s, rowLook) end
    local r = R[host]
    if not (r and r.frame and C.pathOf(s) == r.path) then return end
    local th = TH.themes[r.theme]
    if not th then return end
    local gs = th.gameScreen
    local look = C.lookOf(host)
    local okC, errC = pcall(controlsTick, r, host, th) -- story 8: the buttons' and boxes' focused state, the hint swap
    if not okC then C.warnOnce("game look controls " .. host, "game look %s: the buttons' focus look failed: %s", host, firstLine(errC)) end
    local okM, errM = pcall(menuFocusTick, r, host, th) -- story 10: the menu buttons' focus variant
    if not okM then C.warnOnce("game look menu focus " .. host, "game look %s: the menu buttons' focus look failed: %s", host, firstLine(errM)) end
    local okS, errS = pcall(holdStill, r, host, look) -- story 48: the first page's groups don't scale on hover or focus
    if not okS then C.warnOnce("game look still " .. host, "game look %s: holding the first page's groups still failed: %s", host, firstLine(errS)) end
    if not (look and look.body) then return end -- story 7: a screen without rows has no focus look
    local body = widget(r, look.body)
    if not body then return end
    local byRow = {}
    for _, row in ipairs(look.rows or {}) do byRow[row.row] = row end -- (the body's rows only: the first page has no row band)
    local focusedName = focusedRowName(body, byRow) -- story 53: V8.3.3's rows sit one level inside the tab groups
    -- the band (a game row's strip; a body child that isn't a host-table row draws its own: the owner's mode)
    local was = r.band
    if focusedName ~= was then
        if was then
            local old = byRow[was] and widget(r, byRow[was].strip)
            if old then pcall(function() C.count(); old:SetColorAndOpacity(lin(gs.strip)) end) end
        end
        r.band = focusedName
        local row = focusedName and byRow[focusedName]
        local st = row and widget(r, row.strip)
        if st then
            pcall(function() C.count(); st:SetColorAndOpacity(lin(gs.rowFocus)) end)
            S.bands = S.bands + 1
        end
    end
    -- the arrows of the pickers in the rows the body shows now (the tab shown): the accent while hovered or focused
    -- (two IsHovered / HasKeyboardFocus reads per picker row shown, at most about ten rows)
    local pk = look.picker or {}
    local hot = {}
    local byRowName = r.byRowName
    if not byRowName then
        byRowName = {}
        for _, row in ipairs(C.lookRows(look)) do byRowName[row.row] = row end
        r.byRowName = byRowName
    end
    local function arrowsOf(ctl)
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
    eachRow(body, byRowName, function(_, n) arrowsOf(byRowName[n].control) end)
    -- (story 14, V8.3.3: the first page's choices sit in grids below look.page's frame, not in one body, so its rows are read
    -- directly)
    for _, row in ipairs(look.pageRows or {}) do arrowsOf(row.control) end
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
-- and the panel (the card). nil when the screen is not styled (GL.styled). The widgets come from this state's record
-- when it holds one (core's); else from one bounded walk per open, kept by path in a record of its own (never applied
-- or restored: the audit runs in the owner's or a test mod's state).
local AUD = {} -- host -> a walked record of the open (no saved operations)
function GL.auditTexts(host, s, drawn)
    if not s then return nil end
    local path = C.pathOf(s)
    local r = R[host]
    if r and r.path == path then
        if not r.frame then return nil end
    else
        if not GL.styled(host, s) then return nil end
        r = AUD[host]
        if not (r and r.path == path) then r = GL._newRecord(path, host) AUD[host] = r end
        ensureFound(r, host, s)
    end
    local look = C.lookOf(host)
    local out, titles = {}, {}
    for _, t in ipairs(look.texts or {}) do
        local tb = named(r, host, look, t[1])
        if tb and drawn(tb) then
            out[#out + 1] = { w = tb, id = keyOf(look, t[1]), role = t[2] }
            -- the title block (R4 against the card) is Create World's: its eyebrow and title
            if look.titleMove then titles[#titles + 1] = out[#out] end
        end
    end
    local pk = look.picker or {}
    for _, row in ipairs(C.lookRows(look)) do
        local lb = widget(r, row.label)
        if lb and drawn(lb) then
            out[#out + 1] = { w = lb, id = row.label, role = "rowTitle", row = row.row }
            local ctl = pk.value and widget(r, row.control)
            local v = ctl and classNameOf(ctl) == pk.class and part(r, host, row.control, pk.value) or nil
            if v and drawn(v) then out[#out + 1] = { w = v, id = row.control .. "." .. pk.value, role = "value", row = row.row, scaled = true } end
        end
    end
    -- story 8: the buttons' labels in the button role; story 10: a menu button's label is its ButtonText (the game's font
    -- and size: only its colour changes), the column's entries' too
    local menuNames = {}
    for _, b in ipairs(look.buttons or {}) do
        if type(b) == "string" then menuNames[#menuNames + 1] = b
        else
            local lb = b[2] and widget(r, b[2]) or nil
            if lb and drawn(lb) then out[#out + 1] = { w = lb, id = b[2], role = "button" } end
        end
    end
    if #menuNames > 0 or (look.buttons and look.buttons.byClass) then
        for _, e in ipairs((entriesOf(r, look))) do menuNames[#menuNames + 1] = e[1] r.refs[e[1]] = r.refs[e[1]] or pathKey(e[2]) end
        for _, n in ipairs(menuNames) do
            local btn = widget(r, n)
            local okL, lb = pcall(function() return btn and btn.ButtonText end)
            if okL and C.valid(lb) and drawn(lb) then out[#out + 1] = { w = lb, id = n .. ".ButtonText", role = "button" } end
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
-- This state's bar left host: the shared value cleared when it is still this state's, and the owner's focus state
-- dropped. Nothing is restored here: core's next tick (100 ms) puts the open screen back to the look it has without
-- this owner (the game's, or the setting's).
function GL.disown(host)
    if C.ownTheme[host] == nil then return end
    C.ownTheme[host] = nil
    OWN[host] = nil
    AUD[host] = nil
    local ok, v = pcall(function() return ModRef:GetSharedVariable(C.hostThemeKey(host)) end)
    local _, tag = C.parseHostTheme(ok and v or nil)
    if tag == C.modTag then pcall(function() ModRef:SetSharedVariable(C.hostThemeKey(host), "") end) end
    pcall(C.refreshHostTheme, host)
end

-- client.lua's OnUnload chain: every host this state owns is given up (its shared value cleared); core's state restores.
function GL._unload()
    local hosts = {}
    for host in pairs(C.ownTheme) do hosts[#hosts + 1] = host end
    for _, host in ipairs(hosts) do
        local ok, err = pcall(GL.disown, host)
        if not ok then C.warnOnce("game look disown " .. host, "game look %s: giving up the screen's theme failed: %s", host, firstLine(err)) end
    end
    for k in pairs(OWN) do OWN[k] = nil end
    for k in pairs(AUD) do AUD[k] = nil end
end

-- ---------------------------------------------------------------- core's own state: the single applier

-- env: { log, ref, deref, free, micros }. Binds common (core's own state has no connect) once, learns the screens of
-- every host with a look by NotifyOnNewObject (path and weak handle only), and runs a 100 ms game-thread loop
-- (GL._coreTick). Call once, on the game thread. Returns true when the loop runs.
-- Release 15 polish story 2: the pause menu's panel (Image_101, the game's strip behind RESUME / OPTIONS / LEAVE) is as wide as
-- its canvas slot (Overlay_0: 600 units in V8.3.8) while the three buttons beside each other (HorizontalBox_85) measure 576, so
-- it ends 24 units past LEAVE. The slot's width is set to the buttons' measured width, for the first PAUSE_TRIES ticks after a
-- pause menu appears (the game builds a new one on every open, so nothing is restored). Not a theme matter: every theme.
local PAUSE_PANEL, PAUSE_BUTTONS, PAUSE_TRIES = "Overlay_0", "HorizontalBox_85", 5
function GL._pausePanelWidth(slotW, wantW)
    slotW, wantW = tonumber(slotW), tonumber(wantW)
    if not (slotW and wantW) or slotW ~= slotW or wantW ~= wantW or wantW < 1 or wantW > 4096 then return nil, "bad" end
    if math.abs(slotW - wantW) < 0.5 then return nil, "same" end
    return wantW
end
-- Fits the strip once (true when it is done: fitted, or already as wide as the buttons) or says it is not ready yet (nil and
-- why), so the tick tries again on the next one (the buttons measure 0 until the menu is laid out).
local function pausePanel(s)
    local root = rootOf(s)
    if not root then return nil, "no root" end
    local f = findNamed(root, { [PAUSE_PANEL] = true, [PAUSE_BUTTONS] = true })
    local ov, bar = f[PAUSE_PANEL], f[PAUSE_BUTTONS]
    if not (ov and bar) then return nil, "'" .. PAUSE_PANEL .. "' or '" .. PAUSE_BUTTONS .. "' is not on the menu" end
    local done, why = false, nil
    local ok = try("pauseMenu", "fitting the panel to the buttons", function()
        local slot = ov.Slot
        if not (slot and classNameOf(slot) == "CanvasPanelSlot") then why = "'" .. PAUSE_PANEL .. "' is not in a canvas slot" return end
        bar:ForceLayoutPrepass()
        local want, state = GL._pausePanelWidth(slot:GetSize().X, bar:GetDesiredSize().X)
        if want then
            C.count(); slot:SetSize({ X = want, Y = slot:GetSize().Y })
            S.pauseFits = S.pauseFits + 1
            done = true
        elseif state == "same" then
            done = true
        else
            why = "the buttons' width could not be measured yet"
        end
    end)
    if not ok then return nil, "a widget call failed" end
    return done or nil, why
end
local FIXES = { pauseMenu = pausePanel }
local CORE = { started = false, stopped = false, screens = {}, loop = nil }
GL._core = CORE
function GL.startCore(env)
    if CORE.started then return true end
    if not C.bound then C.bind{ mod = C.NAME, log = env.log, ref = env.ref, deref = env.deref, free = env.free, micros = env.micros } end
    CORE.started = true
    local okS, errS = pcall(RS.start) -- story 13: the general restyler notices every user widget the game creates
    if not okS then C.warnOnce("game restyle start", "game restyle: starting failed: %s", firstLine(errS)) end
    local watched = {}
    for host, spec in pairs(C.LOOK_SCREENS) do if spec.look then watched[host] = { class = spec.class } end end
    for host, spec in pairs(C.FIX_SCREENS) do if FIXES[host] then watched[host] = { class = spec.class, fix = FIXES[host] } end end
    for host, spec in pairs(watched) do
        local st = { paths = {}, refs = {}, path = nil, forced = nil, fix = spec.fix, tries = 0 }
        CORE.screens[host] = st
        local okN, errN = pcall(NotifyOnNewObject, spec.class, function(obj)
            pcall(function()
                if CORE.stopped then return end
                local p = C.pathOf(obj)
                if p:find("Default__", 1, true) or st.refs[p] then return end
                if #st.paths >= 8 then local old = table.remove(st.paths, 1) pcall(C.free, st.refs[old]) st.refs[old] = nil end
                st.refs[p] = C.ref(obj)
                st.paths[#st.paths + 1] = p
                if not st.fix then GL._early(host, st, p) end -- release 15 polish story 6
            end)
            return false
        end)
        if not okN then C.warnOnce("game look notify " .. host, "game look %s: NotifyOnNewObject failed (%s); Nucleus doesn't restyle that screen", host, firstLine(errN)) end
    end
    local okL, h = pcall(LoopInGameThreadWithDelay, 100, function()
        if CORE.stopped then return true end
        local okT, errT = pcall(GL._coreTick)
        if not okT then C.warnOnce("game look core tick", "game look: core's tick failed: %s", firstLine(errT)) end
        return false
    end)
    if not okL then C.warnOnce("game look core loop", "game look: core's loop could not start: %s", firstLine(h)) return false end
    CORE.loop = h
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

-- What core's state applies (pure): forced (the setting as of this open, nil on Auto) and owner (C.readHostTheme: a
-- theme, false for an owner that named none, nil for no owner) -> the theme name or nil (nothing), and whether the
-- footer fit applies.
function GL._wanted(forced, owner)
    if owner ~= nil then return forced or owner or TH.DEFAULT, true end
    if forced then return forced, false end
    return nil, false
end

-- One host's share of the tick: its screen found, its fix or its look applied, restored or forgotten. defer is for GL.sync
-- (the early path's split of the first styling).
local function tickHost(host, st, defer)
    local s, p = coreScreen(st)
    if st.fix then
        -- a screen with no look table, only a fix (the pause menu): applied on its first ticks after it appears
        if s and st.path ~= p then st.path, st.tries = p, 0 end
        if s and st.tries < PAUSE_TRIES then
            st.tries = st.tries + 1
            local okF, done, why = pcall(st.fix, s)
            if not okF then
                C.warnOnce("game look fix " .. host, "game look %s: its fix failed: %s", host, firstLine(done))
            elseif done then
                st.tries = PAUSE_TRIES -- fitted: nothing more to do for this menu
            elseif st.tries >= PAUSE_TRIES then
                C.warnOnce("game look fix " .. host, "game look %s: its panel was left as the game draws it (%s)", host, tostring(why))
            end
        elseif not s then
            st.path = nil
        end
    elseif not s then
        -- the record's screen gone: its record goes (the widgets went with it); still alive but out of the viewport:
        -- the record stays, so a screen shown again is never recorded over its restyled look
        local r = R[host]
        local live = r and st.refs[r.path] ~= nil and deref(st.refs[r.path]) ~= nil
        if host == "menu" then LB.sync({ wanted = false }) GL._forget(LB.takeDropped()) end -- its stand-ins went with the menu
        if r and not live then pcall(GL.restore, host, nil) end
        if not live then st.path = nil end
    else
        -- the setting as of this open, read again every tick (story 11, CAP-8: a change applies live, in both directions):
        -- the host's themes are read again with it, and the sync below restores and applies on the changed theme
        local now = C.playerTheme()
        if st.path ~= p then st.path, st.forced = p, now
        elseif now ~= st.forced then
            st.forced = now
            S.liveChanges = S.liveChanges + 1
            pcall(C.refreshHostTheme, host)
        end
        local name, withFit = GL._wanted(st.forced, (C.readHostTheme(host)))
        if host == "menu" then
            -- story 21: the lobby buttons' stand-ins under a frame theme only; the screen's own record is told to style them
            local th = name and TH.themes[name] or nil
            local okL, errL = pcall(function()
                local changed = LB.sync({ menu = s, path = p, root = rootOf(s), wanted = th ~= nil and th.gameScreen.frame == true, findNamed = findNamed })
                GL._forget(LB.takeDropped()) -- story 30: the stand-ins that left are no record's any more
                if changed and R[host] then R[host].partial = true end
            end)
            if not okL then C.warnOnce("game look lobby", "game look menu: the lobby buttons failed: %s", firstLine(errL)) end
        end
        if not name then
            if R[host] then GL.restore(host, s) end
        else
            if not defer and st.earlyBusy and st.earlyPath == p and os.clock() < st.earlyBusy then return end -- the early steps are on it
            local r = R[host]
            local was = r and r.path == p and r.theme or nil
            GL.sync(host, s, name, not withFit, defer)
            if was ~= name then S.coreApplies = S.coreApplies + 1 end
            GL.focusTick(host, s)
        end
    end
end

-- Release 15 polish story 6: a screen is styled on the frames after it is constructed, not on the next 100 ms tick (21-131 ms
-- later, in one 21-55 ms tick). The record callback (game thread) schedules steps one game-thread tick apart: the screen in
-- the viewport (a few tries, it is added right after it is made), then the frame styling, then the pickers, then the fit.
-- The 100 ms tick stays: anything this misses, or a screen it has not finished, is styled there.
local EARLY_TRIES, EARLY_MORE, EARLY_DEFER, EARLY_BUSY_S = 20, 8, { "apply", "pickers", "fit" }, 0.6
function GL._early(host, st, p, step, tries, more)
    if CORE.stopped or not ExecuteInGameThreadWithDelay then return end
    step, tries, more = step or 1, tries or 0, more or 0
    if step == 1 and tries == 0 then st.earlyBusy, st.earlyPath = os.clock() + EARLY_BUSY_S, p end -- the tick leaves this screen to the steps
    local okE, errE = pcall(ExecuteInGameThreadWithDelay, 1, function()
        pcall(function()
            if CORE.stopped then return end
            local s, sp = coreScreen(st)
            if not (s and sp == p) then
                if tries < EARLY_TRIES then GL._early(host, st, p, step, tries + 1, more) elseif st.earlyPath == p then st.earlyBusy = nil end
                return
            end
            local okT, errT = pcall(tickHost, host, st, EARLY_DEFER[step])
            if not okT then
                if st.earlyPath == p then st.earlyBusy = nil end
                C.warnOnce("game look early " .. host, "game look %s: the early styling failed: %s", host, firstLine(errT))
                return
            end
            local r = R[host]
            if step == 2 and r and r.gpMore and more < EARLY_MORE then GL._early(host, st, p, 2, 0, more + 1) -- more pickers to draw
            elseif step < #EARLY_DEFER then GL._early(host, st, p, step + 1, 0)
            elseif st.earlyPath == p then st.earlyBusy = nil end
        end)
    end)
    if not okE then
        if st.earlyPath == p then st.earlyBusy = nil end
        C.warnOnce("game look early sched " .. host, "game look %s: the early styling could not be scheduled: %s", host, firstLine(errE)) end
end

function GL._coreTick()
    if CORE.stopped then return end
    for host, st in pairs(CORE.screens) do tickHost(host, st) end
    -- story 13: every other game window, by widget type and properties (never raises)
    local okR, errR = pcall(RS.tick)
    if not okR then C.warnOnce("game restyle tick", "game restyle: the tick failed: %s", firstLine(errR)) end
end

-- Core's OnUnload (main.lua): the loop stops, every open screen core styled goes back to the game's look (each restore
-- guarded), and the screens' weak handles are freed. Returns the number of properties put back. Never raises.
function GL.stopCore()
    if CORE.stopped then return 0 end
    CORE.stopped = true
    if CORE.loop ~= nil then pcall(CancelDelayedAction, CORE.loop) CORE.loop = nil end
    local n = 0
    -- story 21: the lobby buttons' stand-ins out and the game's host back, on the menu still in the viewport
    local stM = CORE.screens.menu
    local sM = stM and coreScreen(stM) or nil
    local okB, errB = pcall(LB.sync, { menu = sM, wanted = false })
    if not okB then C.warnOnce("game look lobby stop", "game look: giving the lobby buttons back at unload failed: %s", firstLine(errB)) end
    local okS, k = pcall(RS.stop) -- story 13: every restyled window back
    if okS then n = n + (tonumber(k) or 0) else C.warnOnce("game restyle stop", "game restyle: restoring at unload failed: %s", firstLine(k)) end
    for host, st in pairs(CORE.screens) do
        local r = R[host]
        if r then
            -- the record's own screen (its weak handle), in the viewport or not, when it is still alive
            local s = st.refs[r.path] ~= nil and deref(st.refs[r.path]) or nil
            local okR, k = pcall(GL.restore, host, s)
            if okR then n = n + (k or 0)
            else C.warnOnce("game look stop " .. host, "game look %s: restoring the screen at unload failed: %s", host, firstLine(k)) end
        end
        for _, ref in pairs(st.refs) do pcall(C.free, ref) end
        st.refs, st.paths, st.path = {}, {}, nil
    end
    for host in pairs(R) do pcall(GL.restore, host, nil) end
    return n
end

function GL.stats()
    local out = {}
    for k, v in pairs(S) do out[k] = v end
    return out
end
GL._R = R
-- Story 13: the helpers the general restyler (restyle.lua) reuses, so the rule is written once.
GL._x = { find = find, pathKey = pathKey, nameOf = nameOf, classNameOf = classNameOf, childCountOf = childCountOf, childAt = childAt,
    rootOf = rootOf, try = try, readFont = readFont, readTextColor = readTextColor, flatImage = flatImage, restoreOp = restoreOp,
    cdoOf = cdoOf, styleCheckBox = styleCheckBox, styleMenuButtons = styleMenuButtons, menuFocusTick = menuFocusTick, lin = lin, slate = slate, newRecord = GL._newRecord, record = GL._record }
RS.bind(GL._x)
function GL._reset() for k in pairs(R) do R[k] = nil end for k in pairs(OWN) do OWN[k] = nil end for k in pairs(AUD) do AUD[k] = nil end end
return GL
