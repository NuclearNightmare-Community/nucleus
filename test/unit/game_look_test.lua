-- Unit tests for UI design system story 5 (CAP-6, CAP-8): a game screen restyled in place (ui/game/look.lua) and the
-- host theme. No engine: the theme resolution on a game host (the player setting beating the owner's theme and a pinned
-- style.theme, Auto leaving it to the owner, no owner and no setting unchanged), the shared owner value's parsing, the
-- createServer host table (every row's widget-to-role entry, the texts' roles), game.tabs.create's theme (its
-- validation and the one-theme-per-host rule), the pure helpers (font face, footer fit), and the record and restore of
-- every restyled property on a fake widget tree (applied, restored newest first, a gone widget skipped, a theme change
-- restoring first). Story 6: core's own state as the single applier (GL._coreTick: owner Auto, owner leaving under Auto
-- and forced, forced with no owner, a malformed owner value, a freed widget neither set nor restored, GL.stopCore), the
-- owner's state recording nothing (its focus mode, disown, unload), the audit from the resolved theme, C.alive's gate.
-- The live look (shots, the audit with the game texts) is the VM's: Custom Game Settings' screen
-- scenario (CWTHEME, ROWLOOK, TABCENTRE, TABRULE, FOOTRULE, the cw-* audits).
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/game_look_test.lua  (here: MiKTeX's texlua)
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.41.0", floor = "0.1.0" } end
table.insert(package.searchers, 2, function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local f = io.open(path, "r")
    if not f then return "\n\tno file " .. path end
    f:close()
    return assert(loadfile(path)), path
end)
function NotifyOnNewObject() end
function RegisterHook() return 1, 1 end
function RegisterLoadMapPostHook() end
local FONTS = {} -- asset name -> fake font
local helpers = { ok = true, GetAsset = function(_, spec)
    local n = spec.AssetName
    FONTS[n] = FONTS[n] or { ok = true, name = n, GetFName = function(self) return { ToString = function() return self.name end } end }
    -- story 10: a class has a full name (look.lua records a class by its path)
    FONTS[n].pkg = FONTS[n].pkg or spec.PackageName
    FONTS[n].GetFullName = function(self) return "BlueprintGeneratedClass " .. self.pkg .. "." .. self.name end
    -- story 8: a class's default object (core's widget classes), by its path in OBJ
    FONTS[n].GetCDO = function() return StaticFindObject(spec.PackageName .. ".Default__" .. n) end
    return FONTS[n]
end }
local OBJ = {} -- path -> fake widget (look.lua keeps the game's widgets by path)
function StaticFindObject(path)
    if path == "/Script/AssetRegistry.Default__AssetRegistryHelpers" then return helpers end
    return OBJ[path] or { ok = false }
end
function FindAllOf() return {} end
function LoopInGameThreadWithDelay() return 1 end
function FName(s) return s end
local shared = {}
ModRef = { GetSharedVariable = function(_, k) return shared[k] end, SetSharedVariable = function(_, k, v) shared[k] = v end }

local C = require("nucleus.ui.common")
local TH = require("nucleus.ui.theme")
local GL = require("nucleus.ui.game.look")
local GT = require("nucleus.ui.game.tabs")
GL._gpEnv = false -- story 46: the picker drop-downs are off in every test but their own block (the end of this file)
C.valid = function(o) return type(o) == "table" and o.ok == true end
local realAlive = C.alive
-- story 6: liveness through KismetSystemLibrary:IsValid in game; here a fake: a widget the game destroyed (dead) is
-- still found by path and passes C.valid, but is not alive
C.alive = function(o) return C.valid(o) and not o.dead end
-- story 30: on the screen's tree in game (C.attached walks the parent chain; attach_test.lua); here a fake: a widget
-- taken out of its parent (detached) is still alive but not attached
C.attached = function(o, top) return C.alive(o) and not o.detached and (top == nil or C.alive(top)) end
C.bound, C.mod, C.modTag = true, "Test", "Test"
local warns = {}
C.log = { warn = function(f, ...) warns[#warns + 1] = string.format(f, ...) end, info = function() end, debug = function() end }
C.ref = function(o) return o end
-- UI design system story 10: core's native <Core>_MenuStyle (fake): each call recorded; failNext makes the next one raise
local MS = { calls = {}, failNext = nil }
_G[C.NAME .. "_MenuStyle"] = function(target, source, spec)
    if MS.failNext then local e = MS.failNext MS.failNext = nil error(e) end
    MS.calls[#MS.calls + 1] = { target = target, source = source, spec = spec }
    return true
end
C.deref = function(r) if type(r) == "table" and r.ok then return r end return nil end
C.free = function() end

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function raises(f, text, name)
    local r, e = pcall(f)
    ok(not r and tostring(e):find(text, 1, true) ~= nil, name, r and "no error" or e)
end
local HOST = "createServer"
local KEY = C.hostThemeKey(HOST)

-- ---------------------------------------------------------------- C.alive's gate (story 6)
ok(realAlive({ ok = true }) == false and realAlive(nil) == false and realAlive("x") == false, "alive: a non-userdata is never alive")
ok(realAlive(io.stdout) == false, "alive: a userdata without UE4SS's type() (not a UObject wrapper) never reaches the UFunction")
-- The UFunction path: file handles stand in for UE4SS userdata (their shared metatable gets type() and IsValid() for
-- this block), StaticFindObject hands out a fake KismetSystemLibrary:IsValid and its class default object.
do
    local fileIdx = debug.getmetatable(io.stdout).__index
    local u1, u2 = io.tmpfile(), io.tmpfile()
    local typeOf = { [u1] = "UObject", [u2] = "TArray" }
    fileIdx.type = function(self) return typeOf[self] end
    fileIdx.IsValid = function() return true end
    local answer, calls = true, 0
    local cdo = { ok = true }
    local fn = setmetatable({ ok = true }, { __call = function(_, self, o)
        calls = calls + 1
        if self ~= cdo or o ~= u1 then error("called with the wrong arguments") end
        if answer == "raise" then error("boom") end
        return answer
    end })
    local prevSFO, prevValid = StaticFindObject, C.valid
    StaticFindObject = function(p)
        if p == "/Script/Engine.KismetSystemLibrary:IsValid" then return fn end
        if p == "/Script/Engine.Default__KismetSystemLibrary" then return cdo end
        return prevSFO(p)
    end
    C.valid = function(o) if io.type(o) then return true end return prevValid(o) end
    ok(realAlive(u1) == true and calls == 1, "alive: the UFunction answers true: alive", calls)
    answer = false
    ok(realAlive(u1) == false and calls == 2, "alive: the UFunction answers false: not alive", calls)
    ok(realAlive(u2) == false and calls == 2, "alive: a type() not allow-listed (TArray) never calls the UFunction", calls)
    answer = "raise"
    warns = {}
    local r1, r2 = realAlive(u1), realAlive(u1)
    local n = 0
    for _, m in ipairs(warns) do if m:find("KismetSystemLibrary:IsValid raised for a UObject", 1, true) then n = n + 1 end end
    ok(r1 == false and r2 == false and calls == 4 and n == 1 and #warns == 1, "alive: a raising UFunction is not alive, with exactly one WARN", table.concat(warns, " | "))
    StaticFindObject, C.valid = prevSFO, prevValid
    fileIdx.type, fileIdx.IsValid = nil, nil
    u1:close() u2:close()
end

-- ---------------------------------------------------------------- the host theme
ok(KEY == "nucleus.ui.hosttheme.createServer", "the shared key", KEY)
local function parse(v) return table.pack(C.parseHostTheme(v)) end
ok(parse("polar-night CustomGameSettings")[1] == "polar-night" and parse("polar-night CustomGameSettings")[2] == "CustomGameSettings", "parse: theme and owner")
ok(parse("none Mod")[1] == false and parse("none Mod")[2] == "Mod", "parse: an owner with no theme")
for _, bad in ipairs({ "", "polar-night", "bogus Mod", "polar-night Mod extra", "polar-night ../x", 5, string.rep("a", 120) .. " M" }) do
    ok(parse(bad)[1] == nil, "parse: malformed " .. tostring(bad):sub(1, 20) .. " is no owner")
end

local function el(style, host) return { kind = "text", style = style or {}, place = { host = host or HOST } } end
local function setting(v) shared[C.THEME_KEY] = v end
local function owner(v) shared[KEY] = v end
local function fresh() C.hostThemes = {} C.ownTheme = {} end

setting("auto") owner(nil) fresh()
ok(C.themeNameOf(el()) == "nightmare", "Auto, no owner: the game's look (nightmare)")
ok(C.themeNameOfHost(HOST) == "nightmare", "Auto, no owner: the host's own pieces nightmare")
owner("polar-night CustomGameSettings") fresh()
ok(C.themeNameOf(el()) == "polar-night", "Auto, owner polar-night: an unpinned element (another mod's row) is polar-night")
ok(C.themeNameOf(el({ theme = "nightmare" })) == "nightmare", "Auto, owner polar-night: a pinned row keeps its own theme")
ok(C.themeNameOfHost(HOST) == "polar-night", "Auto, owner polar-night: the host's pieces polar-night")
setting("nightmare") fresh()
ok(C.themeNameOf(el()) == "nightmare" and C.themeNameOf(el({ theme = "polar-night" })) == "nightmare", "setting Nightmare beats the owner's theme and a pin")
ok(C.themeNameOfHost(HOST) == "nightmare", "setting Nightmare: the host's pieces nightmare")
setting("polar-night") owner(nil) fresh()
ok(C.themeNameOf(el()) == "polar-night" and C.themeNameOf(el({ theme = "nightmare" })) == "polar-night", "setting Nucleus, no owner: every element polar-night, pinned too")
ok(C.themeNameOfHost(HOST) == "polar-night", "setting Nucleus, no owner: the host's pieces polar-night")
-- story 7: the title menu, the HUD and the Journal take the setting as of their open too, over a pin (no owner there)
for _, h in ipairs({ "menu", "hud", "journal" }) do
    ok(C.themeNameOf(el({}, h)) == "polar-night" and C.themeNameOf(el({ theme = "nightmare" }, h)) == "polar-night",
        "story 7: setting Nucleus on " .. h .. ": every element polar-night, pinned nightmare included")
end
ok(C.themeNameOf(el({}, "screen#w1")) == "nightmare", "story 7: a window host is not a screen with a host table (its own rules)")
-- story 7, matrix row 3: setting Nightmare there beats an element pinned polar-night (read at each host's next open)
setting("nightmare")
for _, h in ipairs({ "menu", "hud", "journal" }) do
    C.refreshHostTheme(h)
    ok(C.themeNameOf(el({}, h)) == "nightmare" and C.themeNameOf(el({ theme = "polar-night" }, h)) == "nightmare",
        "story 7: setting Nightmare on " .. h .. ": every element nightmare, pinned polar-night included")
end
setting("polar-night")
for _, h in ipairs({ "menu", "hud", "journal" }) do C.refreshHostTheme(h) end
-- read at the open: a later change waits for the next open (refreshHostTheme)
setting("nightmare")
ok(C.themeNameOf(el()) == "polar-night", "a setting change applies at the next open, not before")
C.refreshHostTheme(HOST)
ok(C.themeNameOf(el()) == "nightmare", "... and at the next open it does")
setting("auto") owner(nil) fresh()
C.ownTheme[HOST] = "polar-night"
ok(C.themeNameOfHost(HOST) == "polar-night" and C.hostThemeOf(HOST).owned == true, "this state's own bar's theme (no shared read)")
C.ownTheme[HOST] = false
fresh()
C.ownTheme[HOST] = false
ok(C.themeNameOfHost(HOST) == "nightmare" and C.hostThemeOf(HOST).hasOwner == true, "an owner that named no theme: nightmare, but owned (core's own state stays out)")
fresh()

-- ---------------------------------------------------------------- the createServer host table
local look = C.GAME_SCREENS.createServer.look
ok(type(look) == "table" and look.panel == "Overlay_0" and look.background == "Image_264" and look.scroll == "ScrollBox_54"
    and look.body == "VerticalBox_202" and look.footer == "VerticalBox_1" and look.save == "Create_1", "host table: the panel's widgets")
ok(#look.rows == 27, "host table: 27 option rows (V8.2.3: 29 children less the header and the enemy cards)", #look.rows)
local names, dup = {}, nil
for _, r in ipairs(look.rows) do
    for _, k in ipairs({ "row", "label", "strip", "control" }) do
        local v = r[k]
        if type(v) ~= "string" or not v:match("^[A-Za-z_][A-Za-z0-9_]*$") then dup = "bad " .. k .. " in " .. tostring(r.row) end
        if names[v] then dup = dup or ("twice: " .. v) end
        names[v] = true
    end
end
ok(dup == nil, "host table: every row names its row, title, strip and control once", dup)
local roles = {}
for _, t in ipairs(look.texts) do roles[t[1]] = t[2] ok(TH.themes["polar-night"].type[t[2]] ~= nil, "host table: text role " .. t[2] .. " is a theme role") end
ok(roles.NN_ScreenEyebrow == "eyebrow" and roles.TextBlock_74 == "windowTitle", "host table: the eyebrow and the title")
ok(look.picker.value == "TextBlock_55" and look.picker.arrows[1] == "Button_60" and look.picker.arrows[2] == "Button" and look.picker.scale == "ScaleBox_0",
    "host table: the picker's value, scale and arrows")
local gameChildren = { "Overlay_10", "Overlay_28", "Overlay_27", "Overlay_29", "Overlay_30", "Overlay_32", "Overlay_9", "Overlay_11",
    "Overlay_12", "Overlay_13", "Overlay_738", "Overlay_33", "Overlay", "Overlay_14", "Overlay_21", "Overlay_25", "Overlay_17",
    "Overlay_15", "Overlay_22", "Overlay_16", "Overlay_18", "Overlay_19", "Overlay_20", "Overlay_23", "Overlay_24", "Overlay_31",
    "Overlay_34", "Overlay_35", "Overlay_36" }
local listed = {}
for _, r in ipairs(look.rows) do listed[r.row] = true end
local missingRows = {}
for _, n in ipairs(gameChildren) do if not listed[n] and n ~= "Overlay_10" and n ~= "Overlay_738" then missingRows[#missingRows + 1] = n end end
ok(#missingRows == 0, "host table: every option row of VerticalBox_202 is listed", table.concat(missingRows, ","))

-- ---------------------------------------------------------------- the theme tokens
ok(TH.themes.nightmare.gameScreen.frame == false and TH.themes["polar-night"].gameScreen.frame == true, "gameScreen.frame: nightmare off (today's look), polar-night on")
local ngs = TH.themes["polar-night"].gameScreen
ok(ngs.ruleH == 1 and ngs.tabBar == 78 and ngs.strip.a == 0 and ngs.rowFocus.a == 1 and ngs.panel.a == 1, "polar-night gameScreen: rule 1, bar 78, no strip, a solid band, an opaque panel")
ok(ngs.arrowHot.r == TH.themes["polar-night"].color.accent.r and ngs.rule.r == TH.themes["polar-night"].color.divider.r, "polar-night gameScreen: the arrows' hot look is the accent, the rule the divider")

-- ---------------------------------------------------------------- game.tabs.create's theme
local P = "nucleus.ui.game.tabs.create"
ok(GT._validTheme(nil, P) == nil and GT._validTheme("polar-night", P) == "polar-night", "theme: nil or a theme name")
raises(function() GT._validTheme("bogus", P) end, P .. ": theme must be one of nightmare, polar-night or nil, got 'bogus'", "theme: an unknown name")
raises(function() GT._validTheme(5, P) end, P .. ": theme must be one of nightmare, polar-night or nil, got 5", "theme: a number")
raises(function() GT._validTheme({}, P) end, P .. ": theme must be one of nightmare, polar-night or nil, got table", "theme: a table")
fresh()
ok(GT._themeConflict(HOST, "polar-night", 0, nil, nil, "Test") == nil, "theme: the first owner")
C.ownTheme[HOST] = "polar-night"
ok(GT._themeConflict(HOST, "polar-night", 1, "polar-night", "Test", "Test") == nil, "theme: the same theme again is fine")
local why = GT._themeConflict(HOST, "nightmare", 1, "polar-night", "Test", "Test")
ok(why and why:find("theme 'nightmare' differs from the theme 'polar-night' this mod already named for createServer", 1, true), "theme: set twice with different values", why)
ok(GT._themeConflict(HOST, nil, 1, "polar-night", "Test", "Test") ~= nil, "theme: polar-night then none is a second value")
fresh()
why = GT._themeConflict(HOST, "nightmare", 0, "polar-night", "OtherMod", "Test")
ok(why and why:find("createServer's theme is already 'polar-night', named by OtherMod", 1, true), "theme: another mod owns the host with another theme", why)
ok(GT._themeConflict(HOST, "polar-night", 0, "polar-night", "OtherMod", "Test") == nil, "theme: another owner with the same theme is fine")
ok(GT._themeConflict(HOST, "nightmare", 0, "polar-night", "Test", "Test") == nil, "theme: a stale value of this very mod (a reload) is replaced")

-- ---------------------------------------------------------------- pure helpers
ok(GL._faceOf("AlumniSans-Medium_Font") == "Medium" and GL._faceOf("AlumniSans-ExtraBold_Font") == "ExtraBold", "font face from the asset name")
ok(GL._faceOf("Roboto") == nil and GL._faceOf("AlumniSans-Light_Font") == nil and GL._faceOf(nil) == nil, "an unknown face is none")
ok(GL._fitPad(154, 160, 16, 8) == 184, "fit: footer 160 + 16 + 8")
ok(GL._fitPad(154, 100, 16, 8) == 154, "fit: never less than the game's own padding")
ok(GL._fitPad(154, nil, nil, nil) == 154, "fit: nothing measured keeps the padding")
local rr = GL._newRecord("p", HOST)
ok(GL._record(rr, { key = "a" }) and not GL._record(rr, { key = "a" }) and #rr.saved == 1, "record: one entry per key")

-- ---------------------------------------------------------------- record and restore on a fake screen
local seqW = 0
local function W(name, cls, kids, extra)
    seqW = seqW + 1
    local w = { ok = true, name = name, cls = cls, kids = kids or {}, log = {} }
    local path = "/Engine/Transient.T_" .. seqW .. "." .. name
    OBJ[path] = w
    w.GetFullName = function() return cls .. " " .. path end
    w.GetFName = function(self) return { ToString = function() return self.name end } end
    w.GetClass = function(self) return { GetFName = function() return { ToString = function() return self.cls end } end } end
    w.GetChildrenCount = function(self) return #self.kids end
    w.GetChildAt = function(self, i) return self.kids[i + 1] end
    w.IsValid = function() return true end
    w.Slot = { Padding = { Left = 12, Top = 0, Right = 12, Bottom = 154 }, SetPadding = function(self, p) self.Padding = p end,
        SetHorizontalAlignment = function() end, SetVerticalAlignment = function() end }
    for k, v in pairs(extra or {}) do w[k] = v end
    return w
end
local function TB(name, face, size, col)
    local t = W(name, "TextBlock")
    t.Font = { Size = size, LetterSpacing = 0, FontObject = { GetFName = function() return { ToString = function() return "AlumniSans-" .. face .. "_Font" end } end } }
    t.ColorAndOpacity = { SpecifiedColor = { R = col, G = col, B = col, A = 1 } }
    t.SetFont = function(self, f) self.Font = { Size = f.Size, LetterSpacing = f.LetterSpacing, FontObject = f.FontObject } end
    t.SetColorAndOpacity = function(self, c) self.ColorAndOpacity = c end
    t.ForceLayoutPrepass = function() end
    t.GetDesiredSize = function() return { X = 300, Y = 20 } end
    t.Slot.Position = { X = 88, Y = name == "TextBlock_74" and 74 or 42 }
    t.Slot.GetPosition = function(self) return { X = self.Position.X, Y = self.Position.Y } end
    t.Slot.SetPosition = function(self, p) self.Position = { X = p.X, Y = p.Y } end
    return t
end
local function IMG(name, a)
    local i = W(name, "Image")
    i.ColorAndOpacity = { R = 1, G = 1, B = 1, A = a }
    -- its own material, a distinct object reachable by path (look.lua records that path and restores that object)
    local mat = W("Mat_" .. name, "MaterialInstanceConstant")
    i.res, i.origRes, i.Brush = mat, mat, { ResourceObject = mat }
    i.SetColorAndOpacity = function(self, c) self.ColorAndOpacity = c end
    i.SetBrushResourceObject = function(self, o) self.res = o self.Brush.ResourceObject = o end
    return i
end
-- story 14 (V8.3.3): a Border with its own material, and the frame (a SizeBox, GetContent) that holds it; a choice button whose Normal brush
-- draws a worn strip (DrawAs 4, Hovered and Pressed draw nothing)
local function BORDER(name, a)
    local b = W(name, "Border")
    local mat = W("M_NN_WornPanel_" .. name, "MaterialInstanceConstant")
    b.res, b.origRes, b.Background = mat, mat, { ResourceObject = mat }
    b.BrushColor = { R = 1, G = 1, B = 1, A = a }
    b.SetBrushFromMaterial = function(self, o) self.res = o self.Background.ResourceObject = o end
    b.SetBrushColor = function(self, c) self.BrushColor = c end
    return b
end
local function CHOICE(name)
    local b = W(name, "NNStartGameChoice")
    local mat = W("M_NN_WornStrip_" .. name, "MaterialInstanceConstant")
    b.WidgetStyle = { Normal = { ResourceObject = mat, DrawAs = 4 }, Hovered = { ResourceObject = mat, DrawAs = 4 }, Pressed = { DrawAs = 0 } }
    b.BackgroundColor = { R = 1, G = 1, B = 1, A = 1 }
    return b
end
local function BTN(name)
    local b = W(name, "Button")
    b.BackgroundColor = { R = 1, G = 1, B = 1, A = 1 }
    b.SetBackgroundColor = function(self, c) self.BackgroundColor = c end
    b.IsHovered = function() return false end
    b.HasKeyboardFocus = function() return false end
    return b
end
-- UI design system story 10: the game's CommonUI menu button (UI_Button_Master_C) on a style class (a class object the
-- asset registry fake hands out too, so the game's and core's classes are one object each)
local function styleClass(pkg, short)
    return StaticFindObject("/Script/AssetRegistry.Default__AssetRegistryHelpers"):GetAsset({ PackageName = pkg, AssetName = short })
end
local GAME_STYLE_OF = { UI_Button_Master = "Primary", UI_Button_Master_1 = "Primary", UI_Button_Master_104 = "Tab", UI_Button_Master_7 = "Tab" }
local function GBTN(name, slot)
    local b = W(name, "UI_Button_Master_C")
    local pkg, short = C.gameMenuStyleClass(slot or GAME_STYLE_OF[name] or "Secondary")
    b.Style, b.sets, b.unhov, b.focus, b.bad = styleClass(pkg, short), 0, 0, false, 0
    b.SetStyle = function(self, cls) if cls ~= self.Style then self.Style = cls self.sets = self.sets + 1 end self.lastSet = cls end
    b.BP_OnUnhovered = function(self) self.unhov = self.unhov + 1 self.unhovAfter = self.Style end
    b.HasFocusedDescendants = function(self) return self.focus end
    -- the BFL_UI colour events: never called (they set colours the style class should own)
    b.OnUnhovered = function(self) self.bad = self.bad + 1 end
    b["On Hovered"] = function(self) self.bad = self.bad + 1 end
    b.ButtonText = TB(name .. "_Label", "SemiBold", 22, 0.82)
    return b
end
local function styleOf(b) return b.Style and b.Style.name end
local function screen(path)
    local value = TB("TextBlock_55", "Medium", 22, 0.82)
    local sb = W("ScaleBox_0", "ScaleBox", { W("HorizontalBox_0", "HorizontalBox", { BTN("Button_60"), value, BTN("Button") }) })
    sb.StretchDirection = 0
    sb.SetStretchDirection = function(self, n) self.StretchDirection = n end
    local msb = W("MultipleSelectBox_6", "MultipleSelectBox_C", {}, { WidgetTree = { RootWidget = sb } })
    local row = W("Overlay_28", "Overlay", { W("HorizontalBox_4", "HorizontalBox", { TB("TextBlock_8", "Medium", 22, 0.82),
        W("HorizontalBox_53", "HorizontalBox", { msb }) }), IMG("Image_23", 0.72) })
    local body = W("VerticalBox_202", "VerticalBox", { row })
    body.HasFocusedDescendants = function() return false end
    local footer = W("VerticalBox_1", "VerticalBox", {}, { ForceLayoutPrepass = function() end, GetDesiredSize = function() return { X = 1200, Y = 170 } end })
    footer.Slot.Padding = { Left = 20, Top = 0, Right = 20, Bottom = 16 }
    local scroll = W("ScrollBox_54", "ScrollBox", { body })
    local panel = W("Overlay_0", "Overlay", { IMG("Image_264", 1), scroll, footer })
    local root = W("CanvasPanel_21", "CanvasPanel", { TB("NN_ScreenEyebrow", "SemiBold", 16, 0.36), panel, TB("TextBlock_74", "ExtraBold", 40, 0.82) })
    local s = { ok = true, WidgetTree = { RootWidget = root }, GetFullName = function() return "CreateServer_C " .. path end }
    local by = {}
    local function index(w) by[w.name] = w for _, k in ipairs(w.kids) do index(k) end end
    index(root) index(sb)
    return s, by
end

do -- release 15 polish story 14: body and footer stacked in one VerticalBox (World Settings): no room is reserved for the footer
    local s0, w0 = screen("/Engine/Transient.CreateServer_C_9")
    local box = W("VerticalBox_9", "VerticalBox", { w0.ScrollBox_54, w0.VerticalBox_1 })
    w0.ScrollBox_54.GetParent = function() return box end
    w0.VerticalBox_1.GetParent = function() return box end
    GL._reset()
    GL.sync(HOST, s0, "polar-night")
    ok(w0.ScrollBox_54.Slot.Padding.Bottom == 154, "stacked: the body keeps the game's padding", w0.ScrollBox_54.Slot.Padding.Bottom)
    GL.restore(HOST, s0)
    GL._reset()
end
local s1, w1 = screen("/Engine/Transient.CreateServer_C_1")
warns = {}
GL._reset()
local r1 = GL.sync(HOST, s1, "polar-night")
local NT = TH.themes["polar-night"]
ok(r1 and r1.theme == "polar-night" and r1.frame == true, "sync polar-night: a frame record")
ok(w1.Image_264.res == nil and math.abs(w1.Image_264.ColorAndOpacity.R - NT.color.panel.r) < 1e-6, "polar-night: the panel's worn material off, the flat panel colour on")
ok(w1.TextBlock_74.Font.Size == NT.type.windowTitle.size and w1.TextBlock_74.Font.LetterSpacing == NT.type.windowTitle.tracking, "polar-night: the title in windowTitle (size, tracking)")
ok(w1.NN_ScreenEyebrow.Font.Size == NT.type.eyebrow.size, "polar-night: the eyebrow in eyebrow", w1.NN_ScreenEyebrow.Font.Size)
ok(w1.TextBlock_8.Font.FontObject.name == "AlumniSans-SemiBold_Font" and w1.TextBlock_8.Font.Size == NT.type.rowTitle.size, "polar-night: a row title in rowTitle (SemiBold)")
ok(w1.TextBlock_55.Font.Size <= w1.TextBlock_8.Font.Size, "polar-night: a value never larger than its title (R1)")
ok(w1.ScaleBox_0.StretchDirection == 1, "polar-night: the picker's ScaleBox only scales down")
ok(w1.Image_23.res == nil and w1.Image_23.ColorAndOpacity.A == 0, "polar-night: the row's worn strip off")
ok(math.abs(w1.Button_60.BackgroundColor.R - NT.gameScreen.arrow.r) < 1e-6, "polar-night: the arrows in the idle arrow colour")
ok(w1.ScrollBox_54.Slot.Padding.Bottom == 170 + 16 + NT.gameScreen.footerGap, "every theme: the body's bottom fitted above the footer", w1.ScrollBox_54.Slot.Padding.Bottom)
ok(GL.styled(HOST, s1) == "polar-night", "styled: the audit's styled host")
local PN = NT.panel
ok(w1.NN_ScreenEyebrow.Slot.Position.Y == PN.titleTop and w1.TextBlock_74.Slot.Position.Y == PN.titleTop + 20 + PN.eyebrowGap
    and w1.TextBlock_74.Slot.Position.X == 88, "polar-night: the eyebrow at panel.titleTop, the title eyebrowGap under it, each at its own left",
    w1.TextBlock_74.Slot.Position.Y)
local n1 = #r1.saved
GL.sync(HOST, s1, "polar-night")
ok(#GL._R[HOST].saved == n1, "sync again: nothing recorded twice")
-- story 68 (CWAUDIT): a picker value the game drew back in its own font (28, its colour) is styled again within FIT_EVERY syncs
w1.TextBlock_55.Font.Size = 28
w1.TextBlock_55.ColorAndOpacity.SpecifiedColor = { R = 0.863, G = 0.863, B = 0.831, A = 1 }
for _ = 1, 5 do GL.sync(HOST, s1, "polar-night") end
ok(w1.TextBlock_55.Font.Size == NT.type.value.size and math.abs(w1.TextBlock_55.ColorAndOpacity.SpecifiedColor.R - NT.type.value.color.r) < 1e-6,
    "story 68: a picker value back at the game's font 28 is styled again (size and colour)", w1.TextBlock_55.Font.Size)
ok(#GL._R[HOST].saved == n1, "story 68: the second styling records nothing again")

-- restore: every value back, a gone widget skipped
w1.Image_264.ok = false -- gone (a GC)
local restored = GL.restore(HOST, s1)
ok(restored == n1, "restore: every recorded property tried", restored .. "/" .. n1)
ok(w1.TextBlock_74.Font.Size == 40 and w1.TextBlock_74.Font.FontObject.name == "AlumniSans-ExtraBold_Font", "restore: the title's font back")
ok(w1.TextBlock_8.Font.Size == 22 and w1.TextBlock_8.Font.FontObject.name == "AlumniSans-Medium_Font" and w1.TextBlock_8.ColorAndOpacity.SpecifiedColor.R == 0.82, "restore: a row title's font and colour back")
ok(w1.ScaleBox_0.StretchDirection == 0 and w1.Image_23.ColorAndOpacity.A == 0.72 and w1.Image_23.res == w1.Image_23.origRes, "restore: the scale and the strip (its own material object, and alpha) back")
ok(w1.Button.BackgroundColor.R == 1 and w1.ScrollBox_54.Slot.Padding.Bottom == 154, "restore: the arrows and the body's padding back")
ok(w1.NN_ScreenEyebrow.Slot.Position.Y == 42 and w1.TextBlock_74.Slot.Position.Y == 74, "restore: the title block back where the game put it")
ok(w1.Image_264.res == nil, "restore: a widget already gone is skipped (no call on it)")
ok(GL._R[HOST] == nil and GL.styled(HOST, s1) == nil, "restore: the record goes")
-- story 68: a picker value never styled (its font unreadable at the apply, so no record) that reads font 28 and the game's colour
-- later is styled within the sync cadence, and a restore puts the game's values back
local s12, w12 = screen("/Engine/Transient.CreateServer_C_68")
local v12 = w12.TextBlock_55
local font12, col12 = v12.Font, v12.ColorAndOpacity
v12.Font = nil
GL.sync(HOST, s12, "polar-night")
ok(v12.Font == nil, "story 68: a value whose font can't be read is left alone at the apply")
v12.Font = { Size = 28, LetterSpacing = 0, FontObject = font12.FontObject }
v12.ColorAndOpacity = { SpecifiedColor = { R = 0.863, G = 0.863, B = 0.831, A = 1 } }
for _ = 1, 5 do GL.sync(HOST, s12, "polar-night") end
ok(v12.Font.Size == NT.type.value.size and math.abs(v12.ColorAndOpacity.SpecifiedColor.R - NT.type.value.color.r) < 1e-6,
    "story 68: a never-styled picker value at font 28 is styled within the sync cadence", v12.Font.Size)
GL.restore(HOST, s12)
ok(v12.Font.Size == 28 and v12.ColorAndOpacity.SpecifiedColor.R == 0.863, "story 68: restore puts the game's font 28 and colour back on it", v12.Font.Size)

-- nightmare: no look changes, the fit only
local s2, w2 = screen("/Engine/Transient.CreateServer_C_2")
local r2 = GL.sync(HOST, s2, "nightmare")
ok(r2 and r2.frame == false and w2.Image_264.res == w2.Image_264.origRes and w2.TextBlock_8.Font.Size == 22 and w2.ScaleBox_0.StretchDirection == 0, "nightmare: the game's look stays")
ok(w2.ScrollBox_54.Slot.Padding.Bottom == 170 + 16 + TH.themes.nightmare.gameScreen.footerGap, "nightmare: the footer fit still applies")
ok(GL.styled(HOST, s2) == nil, "nightmare: not a styled host (the audit stays as before)")
-- a theme change on the same open: the old look back first, then the new one
GL.sync(HOST, s2, "polar-night")
ok(w2.TextBlock_8.Font.FontObject.name == "AlumniSans-SemiBold_Font" and GL.styled(HOST, s2) == "polar-night", "nightmare -> polar-night on the same open")
GL.sync(HOST, s2, "nightmare")
ok(w2.TextBlock_8.Font.FontObject.name == "AlumniSans-Medium_Font" and w2.Image_23.ColorAndOpacity.A == 0.72, "polar-night -> nightmare: the game's look back")
-- story 14: the pinned tab bar (a WBP_<Core>Panel among the panel's children): the body's top padding is the bar's height
-- plus the theme's gameBarGap above the game's own top, the bar sits at the body's left, right and top, and the restore
-- puts the padding back; without a pinned bar the top stays the game's.
for _, nm in ipairs({ "nightmare", "polar-night" }) do
    GL._reset()
    local sp, wp = screen("/Engine/Transient.CreateServer_C_P" .. nm)
    local bar = W("Bar", C.PANEL_SHORT, {}, { ForceLayoutPrepass = function() end, GetDesiredSize = function() return { X = 1200, Y = 78 } end })
    wp.Overlay_0.kids[#wp.Overlay_0.kids + 1] = bar
    GL.sync(HOST, sp, nm)
    local pad, bp = wp.ScrollBox_54.Slot.Padding, bar.Slot.Padding
    local gap = TH.themes[nm].gameBarGap
    ok(pad.Top == 78 + gap and pad.Left == 12 and pad.Right == 12, nm .. ": the body's top is the pinned bar's height plus gameBarGap", pad.Top)
    ok(bp.Left == 12 and bp.Top == 0 and bp.Right == 12 and bp.Bottom == 0, nm .. ": the bar at the body's left, right and top", bp.Top)
    GL.restore(HOST, sp)
    ok(wp.ScrollBox_54.Slot.Padding.Top == 0 and wp.ScrollBox_54.Slot.Padding.Bottom == 154, nm .. ": restore: the body's padding back")
    local sq, wq = screen("/Engine/Transient.CreateServer_C_Q" .. nm)
    GL.sync(HOST, sq, nm)
    ok(wq.ScrollBox_54.Slot.Padding.Top == 0, nm .. ": no pinned bar: the top stays the game's")
    GL.restore(HOST, sq)
end
GL._reset()
-- a new open: a new record (the old screen's widgets are not touched)
local s3, w3 = screen("/Engine/Transient.CreateServer_C_3")
GL.sync(HOST, s3, "polar-night")
ok(GL._R[HOST].path == C.pathOf(s3) and w3.TextBlock_8.Font.Size == NT.type.rowTitle.size and w2.TextBlock_8.Font.FontObject.name == "AlumniSans-Medium_Font", "a new open: its own record")
-- a missing widget: skipped with one WARN, the rest styled
GL._reset()
local s4, w4 = screen("/Engine/Transient.CreateServer_C_4")
w4.TextBlock_74.name = "Renamed_74"
warns = {}
GL.sync(HOST, s4, "polar-night")
local missingWarn = 0
for _, m in ipairs(warns) do if m:find("'TextBlock_74' is not on the open screen", 1, true) then missingWarn = missingWarn + 1 end end
ok(missingWarn == 1 and w4.TextBlock_8.Font.FontObject.name == "AlumniSans-SemiBold_Font", "a missing widget: one WARN, the rest styled", table.concat(warns, " | "))
local function fontName(tb) local f = tb.Font.FontObject return f.name or f:GetFName():ToString() end
-- disown (story 6): the owner's bar goes; only its shared value is cleared (only its own), nothing restored in its
-- state (core's next tick restores)
do
    GL._reset()
    local s4b, w4b = screen("/Engine/Transient.CreateServer_C_4b")
    GL.sync(HOST, s4b, "polar-night") -- as if core had styled it in this state
    C.ownTheme[HOST] = "polar-night"
    shared[KEY] = "polar-night Test"
    GL.disown(HOST, s4b)
    ok(shared[KEY] == "" and C.ownTheme[HOST] == nil and fontName(w4b.TextBlock_8) == "AlumniSans-SemiBold_Font" and GL._R[HOST] ~= nil,
        "disown: the value cleared, no restore in the owner's state")
    C.ownTheme[HOST] = "polar-night"
    shared[KEY] = "polar-night OtherMod"
    GL.disown(HOST)
    ok(shared[KEY] == "polar-night OtherMod", "disown: another mod's value is left")
    -- the owner unloads with the screen open (client.lua's OnUnload chain): its value cleared, nothing set
    GL._reset()
    local s5, w5 = screen("/Engine/Transient.CreateServer_C_5")
    C.ownTheme[HOST] = "polar-night"
    shared[KEY] = "polar-night Test"
    GL._unload()
    ok(shared[KEY] == "" and C.ownTheme[HOST] == nil and GL._R[HOST] == nil and w5.TextBlock_74.Font.Size == 40,
        "unload: the shared value cleared, the owner's state records and sets nothing")
end

-- restore with the recorded material gone: the theme key's material; with neither, the Image stays flat (colour too)
do
    GL._reset()
    local s6, w6 = screen("/Engine/Transient.CreateServer_C_6")
    GL.sync(HOST, s6, "polar-night")
    w6.Image_23.origRes.ok = false -- its own material gone: the panel / strip key's asset instead
    local prevGet = helpers.GetAsset
    helpers.GetAsset = function() return nil end -- and the theme key's can't load either for Image_264
    w6.Image_264.origRes.ok = false
    warns = {}
    GL.restore(HOST, s6)
    helpers.GetAsset = prevGet
    ok(w6.Image_264.res == nil and w6.Image_264.ColorAndOpacity.A == 1 and math.abs(w6.Image_264.ColorAndOpacity.R - NT.color.panel.r) < 1e-6,
        "restore, no material at all: the Image stays flat, its colour not put back (no white panel)")
    local w0 = 0
    for _, m in ipairs(warns) do if m:find("Image_264", 1, true) and m:find("material could not be found", 1, true) then w0 = w0 + 1 end end
    ok(w0 == 1, "restore, no material: one WARN", table.concat(warns, " | "))
end
do
    GL._reset()
    local s7, w7 = screen("/Engine/Transient.CreateServer_C_7")
    GL.sync(HOST, s7, "polar-night")
    w7.Image_23.origRes.ok = false
    GL.restore(HOST, s7)
    ok(w7.Image_23.res ~= nil and w7.Image_23.res ~= w7.Image_23.origRes and w7.Image_23.ColorAndOpacity.A == 0.72, "restore, its own material gone: the theme key's material and the colour")
end

-- the focus tick, game mode (core's tick): the focused game row's strip in rowFocus; a focused body child that isn't a
-- host-table row is left alone (never rowLook)
do
    GL._reset()
    local s8, w8 = screen("/Engine/Transient.CreateServer_C_8")
    local focus = "core"
    local coreRow = W("WBP_NucleusRow_C_1", "WBP_NucleusRow_C")
    coreRow.HasFocusedDescendants = function() return focus == "core" end
    w8.Overlay_28.HasFocusedDescendants = function() return focus == "game" end
    local body = w8.VerticalBox_202
    body.kids[#body.kids + 1] = coreRow
    body.HasFocusedDescendants = function() return focus ~= nil end
    GL.sync(HOST, s8, "polar-night")
    GL.focusTick(HOST, s8)
    ok(math.abs(w8.Image_23.ColorAndOpacity.A - NT.gameScreen.strip.a) < 1e-6, "focus tick, game mode: a core row focused, no game strip on")
    focus = "game"
    GL.focusTick(HOST, s8)
    ok(math.abs(w8.Image_23.ColorAndOpacity.A - NT.gameScreen.rowFocus.a) < 1e-6 and math.abs(w8.Image_23.ColorAndOpacity.R - NT.gameScreen.rowFocus.r) < 1e-6,
        "focus tick, game mode: the focused game row's strip in rowFocus")
    focus = nil
    GL.focusTick(HOST, s8)
    ok(math.abs(w8.Image_23.ColorAndOpacity.A - NT.gameScreen.strip.a) < 1e-6, "focus tick, game mode: focus gone, the strip back to the idle strip")

    -- owner mode (the owner's key tick): only its own rows through rowLook, from the host's resolved theme, no record
    GL._reset()
    C.hostThemes = {} C.ownTheme = {}
    setting("auto") GL.own(HOST, "polar-night")
    local before = w8.Image_23.ColorAndOpacity.A
    local calls = {}
    local rowLook = function(w, on) calls[#calls + 1] = { w = w, on = on } return w == coreRow end
    focus = "core"
    GL.focusTick(HOST, s8, rowLook)
    ok(#calls == 1 and calls[1].w == coreRow and calls[1].on == true, "focus tick, owner mode: this mod's focused row draws its band (rowLook true)")
    GL.focusTick(HOST, s8, rowLook)
    ok(#calls == 1, "focus tick, owner mode: the same focus, no call again")
    focus = "game"
    GL.focusTick(HOST, s8, rowLook)
    ok(#calls == 3 and calls[2].w == coreRow and calls[2].on == false and calls[3].w == w8.Overlay_28 and calls[3].on == true,
        "focus tick, owner mode: focus moved on, its band off; the game row offered (rowLook says no)")
    GL.focusTick(HOST, s8, rowLook)
    ok(#calls == 3, "focus tick, owner mode: a game row is not offered every tick")
    ok(GL._R[HOST] == nil and w8.Image_23.ColorAndOpacity.A == before, "focus tick, owner mode: no record, no game strip set (the owner state records nothing)")
    GT._look({ host = HOST }, s8, nil)
    ok(GL._R[HOST] == nil, "game.tabs' look in the owner's state: no sync (bar frame only)")
    -- the audit and the Up rule in the owner's state: styled from the host's resolved theme, the widgets by a walk
    ok(GL.styled(HOST, s8) == "polar-night", "styled in the owner's state: the resolved theme (no record)")
    local list, titles, panel = GL.auditTexts(HOST, s8, function() return true end)
    local roles2 = {}
    for _, g in ipairs(list or {}) do roles2[g.role] = (roles2[g.role] or 0) + 1 end
    ok(list and roles2.windowTitle == 1 and roles2.eyebrow == 1 and roles2.rowTitle == 1 and roles2.value == 1 and #titles == 2 and panel == w8.Overlay_0,
        "auditTexts in the owner's state: the title block, the row's title and value, the card, found by a walk")
    ok(GL._R[HOST] == nil, "auditTexts in the owner's state: still no record")
    -- under nightmare (no frame) nothing is offered
    GL._reset() calls = {}
    GL.own(HOST, "nightmare") C.hostThemes = {}
    focus = "core"
    GL.focusTick(HOST, s8, rowLook)
    ok(#calls == 0, "focus tick, owner mode: no frame theme, no band")
    ok(GL.styled(HOST, s8) == nil and GL.auditTexts(HOST, s8, function() return true end) == nil, "owner nightmare: not styled, no audit texts")
    GL.disown(HOST)
    shared[KEY] = nil
end

-- story 53 (V8.3.3): the rows sit in the tab groups, one level inside the body; the band and the arrows find them there
do
    GL._reset()
    local sg, wg = screen("/Engine/Transient.CreateServer_C_53")
    local row = wg.Overlay_28
    local body = wg.VerticalBox_202
    local focus = nil
    local vis = 0
    local tabBar = W("NNTabBar_0", "HorizontalBox")
    local group = W("VerticalBox_G1", "VerticalBox", { row }, { GetVisibility = function() return vis end })
    local hiddenRow = W("Overlay_H", "Overlay", { IMG("Image_H", 0.72) })
    local hidden = W("VerticalBox_G2", "VerticalBox", { hiddenRow }, { GetVisibility = function() return 1 end })
    body.kids = { tabBar, group, hidden }
    row.HasFocusedDescendants = function() return focus == "row" end
    group.HasFocusedDescendants = function() return focus == "row" end
    body.HasFocusedDescendants = function() return focus ~= nil end
    local hover = false
    wg.Button_60.IsHovered = function() return hover end
    GL.sync(HOST, sg, "polar-night")
    local gs = NT.gameScreen
    GL.focusTick(HOST, sg)
    ok(math.abs(wg.Button_60.BackgroundColor.R - gs.arrow.r) < 1e-6, "grouped: the arrow idle with no pointer")
    hover = true
    GL.focusTick(HOST, sg)
    ok(math.abs(wg.Button_60.BackgroundColor.R - gs.arrowHot.r) < 1e-6 and math.abs(wg.Button_60.BackgroundColor.G - gs.arrowHot.g) < 1e-6,
        "grouped: a hovered arrow in a drawn group takes arrowHot")
    hover = false
    GL.focusTick(HOST, sg)
    ok(math.abs(wg.Button_60.BackgroundColor.R - gs.arrow.r) < 1e-6, "grouped: idle again when the pointer leaves")
    focus = "row"
    GL.focusTick(HOST, sg)
    ok(math.abs(wg.Image_23.ColorAndOpacity.A - gs.rowFocus.a) < 1e-6, "grouped: the focused row's strip in rowFocus")
    focus = nil
    GL.focusTick(HOST, sg)
    ok(math.abs(wg.Image_23.ColorAndOpacity.A - gs.strip.a) < 1e-6, "grouped: focus gone, the idle strip")
    -- a group that is not drawn: its rows are not read
    vis = 2 hover = true focus = "row"
    GL.focusTick(HOST, sg)
    ok(math.abs(wg.Button_60.BackgroundColor.R - gs.arrow.r) < 1e-6 and math.abs(wg.Image_23.ColorAndOpacity.A - gs.strip.a) < 1e-6,
        "grouped: a hidden group's rows are not read (arrow and strip idle)")
    -- a group gone between ticks: skipped, no WARN
    vis = 0 group.dead = true warns = {}
    GL.focusTick(HOST, sg)
    ok(math.abs(wg.Button_60.BackgroundColor.R - gs.arrow.r) < 1e-6 and #warns == 0, "grouped: a dead group is skipped, no WARN", table.concat(warns, " | "))
    group.dead = nil hover = false focus = nil
    GL.focusTick(HOST, sg)
    -- the old layout unchanged: the row back in the body
    body.kids = { row }
    hover = true
    GL.focusTick(HOST, sg)
    ok(math.abs(wg.Button_60.BackgroundColor.R - gs.arrowHot.r) < 1e-6, "old layout: a row in the body still takes the arrow's hot look")
end

-- core's own state (GL._coreTick), the single applier: matrix rows 1-6
ok(GL._wanted(nil, nil) == nil, "wanted: Auto, no owner: nothing")
ok(GL._wanted("polar-night", nil) == "polar-night" and select(2, GL._wanted("polar-night", nil)) == false, "wanted: forced, no owner: the setting, no fit")
ok(GL._wanted(nil, "polar-night") == "polar-night" and select(2, GL._wanted(nil, "polar-night")) == true, "wanted: owner polar-night, Auto: its theme, the fit")
ok(GL._wanted(nil, false) == "nightmare" and select(2, GL._wanted(nil, false)) == true, "wanted: an owner that named none: nightmare, the fit")
ok(GL._wanted("nightmare", "polar-night") == "nightmare", "wanted: the setting beats the owner's theme")
do
    GL._reset()
    local s9, w9 = screen("/Engine/Transient.CreateServer_C_9")
    s9.IsInViewport = function() return true end
    local P9 = C.pathOf(s9) -- core keeps each screen by its path (NotifyOnNewObject)
    local st = { paths = { P9 }, refs = { [P9] = s9 }, path = nil, forced = nil }
    local prevScreens = GL._core.screens
    GL._core.screens = { [HOST] = st }
    C.ownTheme = {} C.hostThemes = {}
    local FIT = 170 + 16 + NT.gameScreen.footerGap
    -- Auto, no owner: nothing
    setting("auto") owner(nil)
    GL._coreTick()
    ok(GL._R[HOST] == nil and w9.ScrollBox_54.Slot.Padding.Bottom == 154, "core tick, Auto, no owner: nothing recorded, the padding unchanged")
    -- a malformed shared value is no owner
    owner("polar-night ../../x")
    GL._coreTick()
    ok(GL._R[HOST] == nil, "core tick, a malformed owner value: no owner (nothing applied, no raise)")
    -- row 1: an owner (polar-night), Auto: core applies the look and the fit
    owner("polar-night CustomGameSettings")
    GL._coreTick()
    ok(GL.styled(HOST, s9) == "polar-night" and fontName(w9.TextBlock_8) == "AlumniSans-SemiBold_Font" and w9.ScrollBox_54.Slot.Padding.Bottom == FIT
        and GL._R[HOST].fit == true, "core tick, owner polar-night, Auto: core's state styles the screen and fits the body", w9.ScrollBox_54.Slot.Padding.Bottom)
    local n = #GL._R[HOST].saved
    for _ = 1, 6 do GL._coreTick() end
    ok(#GL._R[HOST].saved == n and GL._R[HOST].fitN == 7, "core tick: nothing recorded twice; the fit re-measured at most every 5 ticks")
    s9.IsInViewport = function() return false end
    GL._coreTick()
    ok(GL._R[HOST] ~= nil and #GL._R[HOST].saved == n, "core tick: the screen alive but out of the viewport: the record stays")
    s9.IsInViewport = function() return true end
    GL._coreTick()
    local rec1 = nil
    for _, op in ipairs(GL._R[HOST].saved) do if op.key == "TextBlock_8" then rec1 = op end end
    ok(rec1 and rec1.font.face == "Medium", "core tick: shown again, nothing recorded over the restyled look (the original font kept)")
    -- row 2: the owner leaves (Auto): the game's look back within one tick, the fit padding too
    owner("")
    GL._coreTick()
    ok(GL._R[HOST] == nil and fontName(w9.TextBlock_8) == "AlumniSans-Medium_Font" and w9.ScrollBox_54.Slot.Padding.Bottom == 154
        and w9.Image_264.res == w9.Image_264.origRes, "core tick, the owner leaves (Auto): every property back, the padding too")
    -- row 3: forced Nucleus at the open, an owner: the setting with the fit; the owner leaves: still polar-night, no fit
    st.path = nil setting("polar-night") owner("nightmare CustomGameSettings")
    GL._coreTick()
    ok(GL.styled(HOST, s9) == "polar-night" and w9.ScrollBox_54.Slot.Padding.Bottom == FIT, "core tick, forced Nucleus beats the owner's nightmare, with the fit")
    owner(nil)
    GL._coreTick()
    ok(GL.styled(HOST, s9) == "polar-night" and fontName(w9.TextBlock_8) == "AlumniSans-SemiBold_Font" and w9.ScrollBox_54.Slot.Padding.Bottom == 154
        and GL._R[HOST].fit == false, "core tick, the owner leaves (forced): the screen stays polar-night and loses only the fit")
    -- row 4: forced, no owner (CSTHEME): as story 5
    ok(w9.Image_23.ColorAndOpacity.A == 0, "core tick, forced and no owner: the strips off")
    -- story 11 (CAP-8): a setting change while the screen is open applies live, both ways, without a new open
    local lc = GL.stats().liveChanges
    setting("auto")
    GL._coreTick()
    ok(GL._R[HOST] == nil and fontName(w9.TextBlock_8) == "AlumniSans-Medium_Font" and GL.stats().liveChanges == lc + 1,
        "core tick, story 11: the setting back to Auto while open: the game's look back at once")
    GL._coreTick()
    ok(GL.stats().liveChanges == lc + 1, "core tick, story 11: an unchanged setting is no change")
    setting("polar-night")
    GL._coreTick()
    ok(GL.styled(HOST, s9) == "polar-night" and fontName(w9.TextBlock_8) == "AlumniSans-SemiBold_Font" and GL.stats().liveChanges == lc + 2,
        "core tick, story 11: the setting to Nucleus while open: styled at once")
    setting("nightmare")
    GL._coreTick()
    ok(GL.styled(HOST, s9) ~= "polar-night" and fontName(w9.TextBlock_8) == "AlumniSans-Medium_Font", "core tick, story 11: the setting to Nightmare while open: the look comes off")
    -- row 6: a freed widget (the game destroyed it, GC not yet): neither set nor restored
    st.path = nil setting("auto") owner(nil)
    GL._coreTick()
    ok(GL._R[HOST] == nil, "core tick: next open on Auto with no owner, the look restored")
    w9.TextBlock_74.dead = true
    owner("polar-night CustomGameSettings")
    GL._coreTick()
    ok(w9.TextBlock_74.Font.Size == 40 and fontName(w9.TextBlock_8) == "AlumniSans-SemiBold_Font", "a freed widget: not set (the rest styled)")
    w9.TextBlock_74.dead = false
    GL._coreTick()
    w9.TextBlock_8.dead = true
    local tb8 = w9.TextBlock_8.Font.Size
    owner(nil)
    GL._coreTick()
    ok(w9.TextBlock_8.Font.Size == tb8 and GL._R[HOST] == nil and w9.Image_23.ColorAndOpacity.A == 0.72, "a freed widget: not restored (the rest restored)")
    w9.TextBlock_8.dead = false
    -- release 15 polish story 6: the early path styles the screen on the frames after it is made, the first styling split in three
    do
        local q = {}
        ExecuteInGameThreadWithDelay = function(_, fn) q[#q + 1] = fn end
        local function runNext() local f = table.remove(q, 1) if f then f() end return f ~= nil end
        st.path = nil setting("auto") owner(nil)
        GL._coreTick()
        owner("polar-night CustomGameSettings")
        s9.IsInViewport = function() return false end
        GL._early(HOST, st, P9)
        for _ = 1, 40 do if not runNext() then break end end
        ok(#q == 0 and GL._R[HOST] == nil, "early: a screen that never reaches the viewport is tried a few frames, then left to the tick")
        s9.IsInViewport = function() return true end
        GL._early(HOST, st, P9)
        ok(#q == 1 and GL._R[HOST] == nil, "early: scheduled for the next frame, nothing styled yet")
        GL._coreTick()
        ok(GL._R[HOST] == nil, "early: the 100 ms tick leaves a screen to the early steps while they run")
        runNext()
        ok(GL.styled(HOST, s9) == "polar-night" and fontName(w9.TextBlock_8) == "AlumniSans-SemiBold_Font" and w9.ScrollBox_54.Slot.Padding.Bottom == 154
            and GL._R[HOST].fitN == nil and GL._R[HOST].valueN == nil, "early step 1: the frame styled, the pickers and the fit held back")
        ok(#q == 1, "early step 1: the next step scheduled")
        runNext()
        ok(GL._R[HOST].valueN == 1 and GL._R[HOST].fitN == nil and w9.ScrollBox_54.Slot.Padding.Bottom == 154, "early step 2: the pickers' pass, the fit still held back")
        runNext()
        ok(GL._R[HOST].fitN == 1 and w9.ScrollBox_54.Slot.Padding.Bottom == FIT and #q == 0, "early step 3: the fit, and no further step")
        local n6 = GL.stats().applies
        GL._coreTick()
        ok(GL.stats().applies == n6, "early: the next 100 ms tick styles nothing a second time")
        -- a stopped core and a missing scheduler do nothing
        GL.restore(HOST, s9)
        GL._early(HOST, st, "/Engine/Transient.Nothing_0")
        ok(#q == 1, "early: a path the state does not hold is scheduled and then found missing")
        for _ = 1, 40 do if not runNext() then break end end
        ok(#q == 0 and GL._R[HOST] == nil, "early: a missing screen is given up on after a few tries")
        ExecuteInGameThreadWithDelay = nil
        GL._early(HOST, st, P9)
        ok(#q == 0, "early: no scheduler, nothing raised and nothing scheduled")
        st.path = nil setting("auto") owner(nil)
        GL._coreTick()
    end
    -- row 5: core unloads with the screen styled: the game's look back, the loop stops
    st.path = nil setting("polar-night")
    GL._coreTick()
    ok(GL.styled(HOST, s9) == "polar-night", "stopCore: styled first")
    -- the screen alive but out of the viewport (its record kept): stopCore still restores it through its weak handle
    s9.IsInViewport = function() return false end
    GL._coreTick()
    ok(GL._R[HOST] ~= nil, "stopCore: the screen out of the viewport, its record kept")
    local cancelled = nil
    CancelDelayedAction = function(h) cancelled = h end
    GL._core.loop = 42
    local back = GL.stopCore()
    ok(back > 0 and GL._R[HOST] == nil and w9.TextBlock_74.Font.Size == 40 and w9.Image_264.res == w9.Image_264.origRes,
        "stopCore: every property back before the state goes (the screen out of the viewport, by its weak handle)", back)
    ok(cancelled == 42 and GL._core.stopped == true and GL._core.loop == nil, "stopCore: the loop cancelled")
    GL._coreTick()
    ok(GL._R[HOST] == nil and w9.TextBlock_74.Font.Size == 40, "stopCore: a tick after it does nothing")
    ok(GL.stopCore() == 0, "stopCore: twice is fine")
    GL._core.stopped = false
    GL._core.screens = prevScreens
    setting("auto") owner(nil)
end

-- ---------------------------------------------------------------- story 7: the title menu, the HUD and the Journal
do
    -- the host tables: every name a plain widget name, every text role a theme role, the classes, no game button
    for _, h in ipairs({ "menu", "hud", "journal" }) do
        local spec = C.LOOK_SCREENS[h]
        ok(spec and spec.look and type(spec.class) == "string", "story 7: " .. h .. " has a host table and a class")
        local bad = nil
        for _, t in ipairs(spec.look.texts or {}) do
            if not (type(t[1]) == "string" and t[1]:match("^[A-Za-z_][A-Za-z0-9_]*$")) then bad = "name " .. tostring(t[1]) end
            if not (TH.themes["polar-night"].type[t[2]] and TH.themes.nightmare.type[t[2]]) then bad = "role " .. tostring(t[2]) end
            if t[1]:find("Button", 1, true) then bad = "a button " .. t[1] end
        end
        ok(bad == nil, "story 7: " .. h .. "'s texts are names with theme roles, no button", bad)
        ok(spec.look.rows == nil and spec.look.picker == nil and spec.look.titleMove == nil and spec.look.scroll == nil,
            "story 7: " .. h .. " has no rows, picker, title move or scroll (texts, panels and rules only)")
    end
    ok(C.LOOK_SCREENS.createServer.look == C.CREATESERVER_LOOK and C.CREATESERVER_LOOK.titleMove == true, "story 7: Create World's table is the same, with titleMove")
    ok(C.LOOK_SCREENS.menu.class == C.MENU_CLASS and C.LOOK_SCREENS.hud.class == C.HUD_CLASS and C.LOOK_SCREENS.journal.class == C.JOURNAL_CLASS,
        "story 7: the classes")
    ok(C.JOURNAL_LOOK.inner == "MapWidget" and #C.HUD_LOOK.texts == 5 and #C.MENU_LOOK.texts == 5 and C.MENU_LOOK.panels[1] == "NN_FieldNavigationBacking"
        and C.MENU_LOOK.rules[1] == "NN_MenuDivider", "story 7: D1-D3 as planned")
    ok(C.LOOK_SCREENS.pauseMenu == nil or C.GAME_SCREENS.pauseMenu ~= nil, "story 7: no pause-menu table without core story 62's host")
    local sn = GL._screenNames(C.JOURNAL_LOOK)
    local k = 0
    for _ in pairs(sn) do k = k + 1 end
    ok(sn.MapWidget and k == 1, "story 7: an inner look walks the screen for its inner widget only")

    -- a fake title menu: texts, a worn backing (its material), a divider (no material), a game button left alone
    local NT7, MENU = TH.themes["polar-night"], "menu"
    local function menuScreen(path)
        local divider = IMG("NN_MenuDivider", 0.3)
        divider.res, divider.origRes, divider.Brush.ResourceObject = nil, nil, nil
        -- story 10: the eleven game buttons (the column holds START GAME, JOIN GAME, CUSTOMIZE, OPTIONS, QUIT)
        local col = W("VerticalBox_104", "VerticalBox", { GBTN("UI_Button_Master"), GBTN("UI_Button_Master_1"), GBTN("UI_Button_Master_6"),
            GBTN("UI_Button_Master_2"), GBTN("UI_Button_Master_3") })
        local more = W("CanvasPanel_5", "CanvasPanel", { GBTN("UI_Button_Master_4"), GBTN("UI_Button_Master_5"), GBTN("UI_Button_Master_8"),
            GBTN("UI_Button_Master_89"), W("HorizontalBox_7", "HorizontalBox", { GBTN("UI_Button_Master_104"), GBTN("UI_Button_Master_7") }) })
        local page = W("CanvasPanel_17", "CanvasPanel", { TB("NN_PolarStatus", "SemiBold", 18, 0.5), TB("NN_MenuContext", "SemiBold", 18, 0.5),
            TB("NN_MainFooter", "SemiBold", 16, 0.4), TB("NN_ModeHeader", "SemiBold", 16, 0.9), TB("NN_ModeSubline", "SemiBold", 16, 0.6),
            IMG("NN_FieldNavigationBacking", 0.9), divider, col, more })
        local root = W("WidgetSwitcher_1", "WidgetSwitcher", { page })
        local s = { ok = true, WidgetTree = { RootWidget = root }, GetFullName = function() return "MainMenu_C " .. path end }
        local by = {}
        local function index(w) by[w.name] = w for _, c in ipairs(w.kids) do index(c) end end
        index(root)
        return s, by
    end
    GL._reset()
    local sm, wm = menuScreen("/Engine/Transient.MainMenu_C_1")
    warns = {}
    local rm = GL.sync(MENU, sm, "polar-night", true)
    ok(rm and rm.frame == true and rm.fit == false, "story 7 menu: a frame record, no fit")
    ok(fontName(wm.NN_MenuContext) == "AlumniSans-" .. NT7.type.eyebrow.font .. "_Font" and wm.NN_MenuContext.Font.Size == NT7.type.eyebrow.size
        and math.abs(wm.NN_MenuContext.ColorAndOpacity.SpecifiedColor.R - NT7.type.eyebrow.color.r) < 1e-6, "story 7 menu: NN_MenuContext in polar-night's eyebrow (MENUTHEME)")
    ok(wm.NN_ModeHeader.Font.Size == NT7.type.windowTitle.size and wm.NN_MainFooter.Font.Size == NT7.type.caption.size and wm.NN_ModeSubline.Font.Size == NT7.type.meta.size,
        "story 7 menu: the title, caption and meta roles")
    ok(wm.NN_FieldNavigationBacking.res == nil and math.abs(wm.NN_FieldNavigationBacking.ColorAndOpacity.R - NT7.gameScreen.panel.r) < 1e-6,
        "story 7 menu: the backing flat in the panel colour, no brush resource")
    ok(math.abs(wm.NN_MenuDivider.ColorAndOpacity.R - NT7.gameScreen.rule.r) < 1e-6 and math.abs(wm.NN_MenuDivider.ColorAndOpacity.A - NT7.gameScreen.rule.a) < 1e-6,
        "story 7 menu: the divider in the divider colour")
    ok(styleOf(wm.UI_Button_Master) == "BP_" .. C.NAME .. "MenuStyle_Primary_C", "story 7 menu (story 10): the game's button on core's style class")
    ok(wm.NN_PolarStatus.Slot.Position.Y == 42, "story 7 menu: no title move")
    ok(#warns == 0, "story 7 menu: no WARN", table.concat(warns, " | "))
    local nm = #rm.saved
    ok(GL.restore(MENU, sm) == nm and fontName(wm.NN_MenuContext) == "AlumniSans-SemiBold_Font" and wm.NN_MenuContext.Font.Size == 18
        and wm.NN_MenuContext.ColorAndOpacity.SpecifiedColor.R == 0.5, "story 7 menu: restored (the eyebrow's font, size and colour)")
    ok(wm.NN_FieldNavigationBacking.res == wm.NN_FieldNavigationBacking.origRes and wm.NN_FieldNavigationBacking.ColorAndOpacity.A == 0.9,
        "story 7 menu: the backing's own material and colour back")
    ok(wm.NN_MenuDivider.res == nil and wm.NN_MenuDivider.ColorAndOpacity.A == 0.3, "story 7 menu: the divider's colour back, still no material")
    ok(#warns == 0 and GL._R[MENU] == nil, "story 7 menu: the restore warned nothing, the record went", table.concat(warns, " | "))
    -- in game an empty ResourceObject reads as an invalid UObject wrapper, not nil: the divider still restores its colour
    -- only, with no WARN
    do
        GL._reset()
        local smI, wmI = menuScreen("/Engine/Transient.MainMenu_C_inv")
        local bad = { ok = false }
        wmI.NN_MenuDivider.Brush.ResourceObject, wmI.NN_MenuDivider.res = bad, bad
        warns = {}
        GL.sync(MENU, smI, "polar-night", true)
        GL.restore(MENU, smI)
        ok(wmI.NN_MenuDivider.res == nil and wmI.NN_MenuDivider.ColorAndOpacity.A == 0.3 and #warns == 0,
            "story 7 menu: a divider whose brush resource is an invalid wrapper gets its colour back, no WARN", table.concat(warns, " | "))
        GL._reset()
    end
    -- nightmare: nothing changes on the game's widgets
    local sm2, wm2 = menuScreen("/Engine/Transient.MainMenu_C_2")
    GL.sync(MENU, sm2, "nightmare", true)
    ok(fontName(wm2.NN_MenuContext) == "AlumniSans-SemiBold_Font" and wm2.NN_FieldNavigationBacking.res == wm2.NN_FieldNavigationBacking.origRes
        and #GL._R[MENU].saved == 0, "story 7 menu: nightmare changes no game widget")
    GL._reset()

    -- a fake Journal: the texts inside its MapWidget (inner), kept as MapWidget/<name>
    local JOURNAL = "journal"
    local function journalScreen(path, drop)
        local kids = {}
        for _, t in ipairs(C.JOURNAL_LOOK.texts) do
            if t[1] ~= drop then kids[#kids + 1] = TB(t[1], "SemiBold", 19, 0.1) end
        end
        kids[#kids + 1] = IMG("Image_paper", 1)
        local mroot = W("CanvasPanel_0", "CanvasPanel", kids)
        local mw = W("MapWidget", "MapWidget_C", {}, { WidgetTree = { RootWidget = mroot } })
        local root = W("CanvasPanel_9", "CanvasPanel", { W("WidgetSwitcher_0", "WidgetSwitcher", { mw }) })
        local s = { ok = true, WidgetTree = { RootWidget = root }, GetFullName = function() return "Journal_C " .. path end }
        local by = {}
        local function index(w) by[w.name] = w for _, c in ipairs(w.kids) do index(c) end end
        index(root) index(mroot)
        return s, by
    end
    local sj, wj = journalScreen("/Engine/Transient.Journal_C_1")
    warns = {}
    local rj = GL.sync(JOURNAL, sj, "polar-night", true)
    ok(wj.TextBlock_2.Font.Size == NT7.type.tab.size and fontName(wj.TextBlock_2) == "AlumniSans-" .. NT7.type.tab.font .. "_Font"
        and wj.TextBlock_86.Font.Size == NT7.type.meta.size, "story 7 journal: the inner MapWidget's texts in tab and meta (JTHEME)")
    ok(rj.refs["MapWidget/TextBlock_2"] ~= nil and rj.refs.TextBlock_2 == nil, "story 7 journal: an inner part kept as MapWidget/<name>")
    ok(wj.Image_paper.ColorAndOpacity.A == 1 and wj.Image_paper.res == wj.Image_paper.origRes and #warns == 0, "story 7 journal: the paper untouched, no WARN")
    local sav = 0
    for _, op in ipairs(rj.saved) do if op.key:find("^MapWidget/") then sav = sav + 1 end end
    ok(sav == #C.JOURNAL_LOOK.texts and #rj.saved == sav, "story 7 journal: every text recorded under its inner key")
    GL.restore(JOURNAL, sj)
    ok(wj.TextBlock_2.Font.Size == 19 and fontName(wj.TextBlock_2) == "AlumniSans-SemiBold_Font" and wj.TextBlock_86.ColorAndOpacity.SpecifiedColor.R == 0.1,
        "story 7 journal: restored (JAUTO's SemiBold 19)")
    -- a missing inner name: one WARN, the rest styled
    GL._reset()
    local sj2, wj2 = journalScreen("/Engine/Transient.Journal_C_2", "TextBlock_9")
    warns = {}
    GL.sync(JOURNAL, sj2, "polar-night", true)
    GL.sync(JOURNAL, sj2, "polar-night", true)
    local nw = 0
    for _, m in ipairs(warns) do if m:find("game look journal: 'MapWidget/TextBlock_9' is not on the open screen", 1, true) then nw = nw + 1 end end
    ok(nw == 1 and #warns == 1 and wj2.TextBlock_2.Font.Size == NT7.type.tab.size, "story 7 journal: a missing name, one WARN, the rest styled", table.concat(warns, " | "))
    -- the inner widget itself missing: one WARN for it
    GL._reset()
    local sj3, wj3 = journalScreen("/Engine/Transient.Journal_C_3")
    wj3.MapWidget.name = "MapWidget_Renamed"
    warns = {}
    GL.sync(JOURNAL, sj3, "polar-night", true)
    nw = 0
    for _, m in ipairs(warns) do if m:find("game look journal: 'MapWidget' is not on the open screen", 1, true) then nw = nw + 1 end end
    ok(nw == 1 and #warns == 1 and wj3.TextBlock_2.Font.Size == 19, "story 7 journal: the inner widget missing, one WARN, nothing styled", table.concat(warns, " | "))
    -- the audit's texts (no card, no title block)
    GL._reset()
    local sj4 = journalScreen("/Engine/Transient.Journal_C_4")
    GL.sync(JOURNAL, sj4, "polar-night", true)
    local list, titles, panel = GL.auditTexts(JOURNAL, sj4, function() return true end)
    ok(list and #list == #C.JOURNAL_LOOK.texts and #titles == 0 and panel == nil and list[1].id == "MapWidget/TextBlock_2",
        "story 7 journal: the audit's texts, no title block, no card")
    GL._reset()

    -- core's tick over several hosts: Auto nothing, forced applied, a change held until the next open, a gone screen's
    -- record dropped, stopCore restoring every host
    local prevScreens = GL._core.screens
    GL._core.stopped = false
    local smA, wmA = menuScreen("/Engine/Transient.MainMenu_C_10")
    local sjA, wjA = journalScreen("/Engine/Transient.Journal_C_10")
    local alive = { m = true, j = true }
    smA.IsInViewport = function() return alive.m end
    sjA.IsInViewport = function() return alive.j end
    local PM, PJ = C.pathOf(smA), C.pathOf(sjA)
    local stM = { paths = { PM }, refs = { [PM] = smA }, path = nil, forced = nil }
    local stJ = { paths = { PJ }, refs = { [PJ] = sjA }, path = nil, forced = nil }
    GL._core.screens = { menu = stM, journal = stJ }
    C.hostThemes = {} C.ownTheme = {}
    setting("auto") shared[C.hostThemeKey("menu")] = nil shared[C.hostThemeKey("journal")] = nil
    for _ = 1, 3 do GL._coreTick() end
    ok(GL._R.menu == nil and GL._R.journal == nil and fontName(wmA.NN_MenuContext) == "AlumniSans-SemiBold_Font" and wjA.TextBlock_2.Font.Size == 19,
        "story 7 core tick, Auto: nothing recorded on the menu or the Journal (the game's look)")
    -- story 11 (supersedes story 7's "waits for the next open"): the change applies to the open screens at once
    setting("polar-night")
    GL._coreTick()
    ok(GL._R.menu ~= nil and GL._R.journal ~= nil and GL._R.menu.theme == "polar-night", "story 11 core tick: a change while open applies to every open screen")
    alive.j = false
    GL._coreTick()
    local sjB, wjB = journalScreen("/Engine/Transient.Journal_C_11")
    sjB.IsInViewport = function() return true end
    local PJB = C.pathOf(sjB)
    stJ.paths[#stJ.paths + 1] = PJB
    stJ.refs[PJB] = sjB
    GL._coreTick()
    ok(GL._R.journal ~= nil and GL._R.journal.path == PJB and wjB.TextBlock_2.Font.Size == NT7.type.tab.size and GL._R.menu ~= nil,
        "story 7 core tick: the next Journal open takes Nucleus; the menu stays styled")
    -- story 11: a setting change with the Journal open applies at once
    setting("auto")
    GL._coreTick()
    ok(wjB.TextBlock_2.Font.Size ~= NT7.type.tab.size and GL._R.journal == nil, "story 11 core tick: Auto while the Journal is open: its look comes off at once")
    -- the Journal closes and is destroyed: its record dropped, nothing set on the gone widgets
    sjB.IsInViewport = function() return false end
    sjB.ok = false
    for _, w in pairs(wjB) do w.ok = false end
    local before = wjB.TextBlock_2.Font.Size
    GL._coreTick()
    ok(GL._R.journal == nil and wjB.TextBlock_2.Font.Size == before, "story 7 core tick: a gone Journal's record dropped, nothing set on its widgets")
    -- the menu reopened (a return to the title) with Nucleus; then core unloads with it and a Journal styled
    setting("polar-night")
    alive.m = false
    GL._coreTick()
    local smB, wmB = menuScreen("/Engine/Transient.MainMenu_C_11")
    smB.IsInViewport = function() return true end
    local PMB = C.pathOf(smB)
    stM.paths[#stM.paths + 1] = PMB
    stM.refs[PMB] = smB
    local sjC, wjC = journalScreen("/Engine/Transient.Journal_C_12")
    sjC.IsInViewport = function() return true end
    local PJC = C.pathOf(sjC)
    stJ.paths[#stJ.paths + 1] = PJC
    stJ.refs[PJC] = sjC
    GL._coreTick()
    ok(GL.styled(MENU, smB) == "polar-night" and GL.styled(JOURNAL, sjC) == "polar-night" and wmB.NN_FieldNavigationBacking.res == nil,
        "story 7 core tick: the next menu and Journal opens styled")
    CancelDelayedAction = function() end
    local back = GL.stopCore()
    ok(back > 0 and GL._R.menu == nil and GL._R.journal == nil and fontName(wmB.NN_MenuContext) == "AlumniSans-SemiBold_Font"
        and wmB.NN_FieldNavigationBacking.res == wmB.NN_FieldNavigationBacking.origRes and wjC.TextBlock_2.Font.Size == 19,
        "story 7 stopCore: every styled screen restored (the title menu and the Journal)", back)
    GL._core.stopped = false
    GL._core.screens = prevScreens
    setting("auto")
    C.hostThemes = {}
end

-- ---------------------------------------------------------------- UI design system story 8: Create World's buttons and box
-- The host table's buttons (SAVE WORLD PRESET, UPDATE, DELETE, CONFIRM WORLD SETTINGS) and the preset-name box drawn by
-- core's CoreGen functions on its classes' default objects (fakes here), each recorded as its archetype and restored
-- from it; nightmare and no frame change nothing; a missing archetype or name one WARN each, the rest styled; the focus
-- tick's focused state and hint swap.
do
    ok(look.buttons and #look.buttons == 7 and look.buttons[4][1] == "Create_3" and look.buttons[4].variant == "primary"
        and look.boxes and look.boxes[1].frame == "Button" and look.boxes[1].text == "EditableText", "story 8 host table: four buttons (CONFIRM primary) and the preset box (story 37 adds the first page's after them)")
    local hasName = false
    for _, t in ipairs(look.texts) do if t[1] == "TextBlock_34" and t[2] == "value" then hasName = true end end
    ok(hasName, "story 8 host table: the preset name in the value role")
    local sn = GL._screenNames(look)
    ok(sn.Create_1 and sn.TextBlock_32 and sn.Create_3 and sn.TextBlock_12 and sn.Create_2 and sn.Create_4 and sn.Button and sn.EditableText,
        "story 8 screenNames: the buttons, their labels and the box are looked for")
    ok(sn.NNWorldPresetNameField and sn.NNStartNameField and look.boxes[1].border == "NNWorldPresetNameField" and look.boxes[2].border == "NNStartNameField",
        "release 15 story 10 screenNames: each box's own thin border (the Border around the preset box, inside the session name box) is looked for")
    ok(sn.NNWorldPresetNameHint and look.boxes[1].hint == "NNWorldPresetNameHint" and look.boxes[2].hint == nil,
        "release 15 story 11 screenNames: the preset box's hint TextBlock is looked for; the session name box has none")
    local NT8, NM8 = TH.themes["polar-night"], TH.themes.nightmare
    -- core's classes' default objects (fakes): what each CoreGen function did, per target
    local calls = {}
    local BCDO = { ok = true }
    function BCDO.StyleFlat(_, btn, ...) btn.flat = { ... } btn.flatN = (btn.flatN or 0) + 1 calls[#calls + 1] = "flat " .. btn.name end
    function BCDO.CopyButtonStyle(_, from, to) to.copiedFrom = from to.flat = nil calls[#calls + 1] = "copy " .. to.name end
    function BCDO.LabelUsesForeground(_, lb) lb.ColorAndOpacity = { SpecifiedColor = { R = 1, G = 1, B = 1, A = 1 }, ColorUseRule = 1 } lb.fg = true end
    local TCDO = { ok = true }
    function TCDO.StyleBoxText(_, tx, ...) tx.boxText = { ... } calls[#calls + 1] = "box " .. tx.name end
    function TCDO.CopyBoxStyle(_, from, to) to.boxFrom = from to.boxText = nil calls[#calls + 1] = "boxcopy " .. to.name end
    local BCDO_PATH = C.BUTTON_PKG .. ".Default__" .. C.BUTTON_SHORT
    local TCDO_PATH = C.TEXTBOX_PKG .. ".Default__" .. C.TEXTBOX_SHORT
    OBJ[BCDO_PATH], OBJ[TCDO_PATH] = BCDO, TCDO
    local ARCH = {}
    for _, n in ipairs({ "Create_1", "Create_2", "Create_3", "Create_4", "Button", "EditableText" }) do
        ARCH[n] = { ok = true, name = "arch_" .. n }
        OBJ[C.CREATESERVER_CLASS .. ":WidgetTree." .. n] = ARCH[n]
    end
    local function FBTN(name, label)
        local b = BTN(name)
        b.kids = { label }
        return b
    end
    local function ET(name, text)
        local e = W(name, "EditableText")
        e.text, e.focused = text or "", false
        e.GetText = function(self) return { ToString = function() return self.text end } end
        e.HasKeyboardFocus = function(self) return self.focused end
        return e
    end
    -- the footer as V8.2.3's: page 0 SAVE WORLD PRESET and the name box, page 1 (hidden) the name with UPDATE and DELETE
    local function screen8(path)
        local s, by = screen(path)
        local l1, l2, l4, l3 = TB("TextBlock_32", "ExtraBold", 22, 0.82), TB("TextBlock_35", "ExtraBold", 22, 0.82),
            TB("TextBlock_36", "ExtraBold", 22, 0.82), TB("TextBlock_12", "ExtraBold", 22, 0.82)
        local c1, c2, c4, c3 = FBTN("Create_1", l1), FBTN("Create_2", l2), FBTN("Create_4", l4), FBTN("Create_3", l3)
        local et = ET("EditableText")
        local frame = BTN("Button")
        frame.kids = { et }
        local name = TB("TextBlock_34", "Medium", 22, 0.82)
        local page0 = W("HorizontalBox_29", "HorizontalBox", { c1, frame })
        local page1 = W("VerticalBox_9", "VerticalBox", { name, W("HorizontalBox_63", "HorizontalBox", { c2, c4 }) })
        local sw = W("WidgetSwitcher_Preset", "WidgetSwitcher", { page0, page1 })
        by.Footer = by.VerticalBox_1
        by.VerticalBox_1.kids = { sw, c3 }
        for _, w in ipairs({ l1, l2, l3, l4, c1, c2, c3, c4, et, name }) do by[w.name] = w end
        by.Frame = frame
        return s, by
    end
    local function near8(a, b) return a ~= nil and b ~= nil and math.abs(a - b) < 1e-6 end
    local function count(pat) local n = 0 for _, m in ipairs(warns) do if m:find(pat, 1, true) then n = n + 1 end end return n end

    -- polar-night: every button and the box drawn as core's, recorded as archetypes
    GL._reset()
    local s9, w9 = screen8("/Engine/Transient.CreateServer_C_80")
    warns, calls = {}, {}
    local r9 = GL.sync(HOST, s9, "polar-night")
    local S8, P8 = NT8.buttonStyle.standard, NT8.buttonStyle.primary
    for _, n in ipairs({ "Create_1", "Create_2", "Create_4" }) do
        local f = w9[n].flat
        ok(f and #f == 53 and near8(f[1], S8.normal.face.r) and near8(f[5], S8.normal.outline.r) and f[9] == 1 and near8(f[10], S8.normal.label.r)
            and near8(f[18], S8.hover.outline.r) and f[22] == 2 and f[53] == 1, "story 8 polar-night: " .. n .. " drawn standard (StyleFlat: surface, divider 1; hover the accent 2; shift 1)")
    end
    local f3 = w9.Create_3.flat
    ok(f3 and near8(f3[1], P8.normal.face.r) and f3[8] == 0 and near8(f3[10], NT8.color.primaryInk.r), "story 8 polar-night: CONFIRM (Create_3) drawn primary, primaryInk")
    ok(w9.Create_2.flat ~= nil and w9.Create_4.flat ~= nil, "story 8 hidden page: UPDATE and DELETE styled though page 1 isn't shown")
    for _, n in ipairs({ "TextBlock_32", "TextBlock_35", "TextBlock_36", "TextBlock_12" }) do
        ok(w9[n].fg == true and w9[n].Font.Size == NT8.type.button.size and fontName(w9[n]) == "AlumniSans-" .. NT8.type.button.font .. "_Font",
            "story 8 polar-night: " .. n .. " in the button role, its colour the style's foreground")
    end
    local fr = w9.Frame.flat
    local TS = NT8.textboxStyle
    ok(fr and near8(fr[4], 0) and near8(fr[5], TS.frame.outline.r) and fr[9] == 1 and near8(fr[18], TS.frame.outline.r) and fr[22] == 1
        and near8(fr[44], TS.frameDisabled.outline.r) and fr[53] == 0, "story 8 polar-night: the box's frame Button: no fill, divider 1, no hover look, disabled the separator")
    local bt = w9.EditableText.boxText
    ok(bt and near8(bt[1], TS.hintInk.r) and near8(bt[3], TS.hintInk.b) and near8(bt[5], TS.caret.r) and near8(bt[12], TS.selection.a),
        "story 8 polar-night: the empty box's text in hintInk (the placeholder's colour at the engine's 0.35), white caret, the accent selection")
    ok(w9.TextBlock_34.Font.Size == NT8.type.value.size and fontName(w9.TextBlock_34) == "AlumniSans-" .. NT8.type.value.font .. "_Font", "story 8 polar-night: the preset name in the value role")
    local recs = {}
    for _, op in ipairs(r9.saved) do if op.kind == "bstyle" or op.kind == "tstyle" then recs[op.name] = op end end
    ok(recs.Create_1 and recs.Create_1.archetype == C.CREATESERVER_CLASS .. ":WidgetTree.Create_1" and recs.Create_3 and recs.Button and recs.Button.kind == "bstyle"
        and recs.EditableText and recs.EditableText.kind == "tstyle", "story 8 records: each button, the frame and the text recorded as their archetypes' paths")
    ok(count("game look") == 0, "story 8 polar-night: no game look WARN", table.concat(warns, " | "))

    -- the focus tick: a focused button and the box in their focused state, back when focus leaves; the hint swap
    w9.Create_1.HasKeyboardFocus = function() return true end
    GL.focusTick(HOST, s9)
    local ff = w9.Create_1.flat
    ok(near8(ff[1], S8.focused.face.r) and near8(ff[5], S8.focused.outline.r) and ff[9] == 2, "story 8 focus: a key-focused SAVE WORLD PRESET shows its focused state (plate, the accent 2)")
    local nflat = w9.Create_1.flatN
    GL.focusTick(HOST, s9)
    ok(w9.Create_1.flatN == nflat, "story 8 focus: no call while nothing changes")
    w9.Create_1.HasKeyboardFocus = function() return false end
    GL.focusTick(HOST, s9)
    ok(near8(w9.Create_1.flat[1], S8.normal.face.r) and w9.Create_1.flat[9] == 1, "story 8 focus: focus leaves, the normal state back")
    -- the game's menu widget animates the hover brush away: a hovered button is drawn in its focused state (= hover)
    w9.Create_3.IsHovered = function() return true end
    GL.focusTick(HOST, s9)
    ok(near8(w9.Create_3.flat[1], P8.focused.face.r) and w9.Create_3.flat[9] == 2, "story 8 hover: the hovered CONFIRM in its focused state (the accent frame)")
    w9.Create_3.IsHovered = function() return false end
    GL.focusTick(HOST, s9)
    ok(near8(w9.Create_3.flat[1], P8.normal.face.r) and w9.Create_3.flat[9] == 0, "story 8 hover: the pointer leaves, its normal state back")
    w9.EditableText.focused = true
    GL.focusTick(HOST, s9)
    ok(near8(w9.Frame.flat[5], TS.frameFocused.outline.r) and w9.Frame.flat[9] == 1, "story 8 focus: the focused box's frame is the accent, 1 unit like normal")
    w9.EditableText.text = "MY PRESET"
    GL.focusTick(HOST, s9)
    ok(near8(w9.EditableText.boxText[1], TS.text.r) and near8(w9.EditableText.boxText[2], TS.text.g), "story 8 hint swap: with text, the value colour")
    w9.EditableText.text = ""
    GL.focusTick(HOST, s9)
    ok(near8(w9.EditableText.boxText[1], TS.hintInk.r), "story 8 hint swap: empty again, hintInk")
    w9.EditableText.focused = false
    GL.focusTick(HOST, s9)
    ok(near8(w9.Frame.flat[5], TS.frame.outline.r) and w9.Frame.flat[9] == 1, "story 8 focus: the box unfocused, the divider frame back")

    -- restore: every style from its archetype, the labels' colours back
    calls = {}
    GL.restore(HOST, s9)
    ok(w9.Create_1.copiedFrom == ARCH.Create_1 and w9.Create_3.copiedFrom == ARCH.Create_3 and w9.Create_2.copiedFrom == ARCH.Create_2
        and w9.Frame.copiedFrom == ARCH.Button and w9.EditableText.boxFrom == ARCH.EditableText, "story 8 restore: each button, the frame and the box from its archetype")
    ok(w9.TextBlock_32.ColorAndOpacity.SpecifiedColor.R == 0.82 and w9.TextBlock_32.ColorAndOpacity.ColorUseRule == 0 and fontName(w9.TextBlock_32) == "AlumniSans-ExtraBold_Font",
        "story 8 restore: a label's own colour (specified again) and font back")
    ok(w9.TextBlock_34.Font.Size == 22 and fontName(w9.TextBlock_34) == "AlumniSans-Medium_Font", "story 8 restore: the preset name's font back")

    -- nightmare (and Auto with no owner: GL._wanted gives nothing) change nothing
    GL._reset()
    local s10, w10 = screen8("/Engine/Transient.CreateServer_C_81")
    calls = {}
    GL.sync(HOST, s10, "nightmare")
    ok(#calls == 0 and w10.Create_1.flat == nil and w10.EditableText.boxText == nil and w10.TextBlock_32.fg == nil, "story 8 nightmare: no button or box is restyled")
    ok(GL._wanted(nil, nil) == nil, "story 8 Auto with no owner: nothing wanted (nothing styled)")

    -- a missing archetype: that widget unstyled with one WARN (nothing recorded for it); the rest styled
    GL._reset()
    OBJ[C.CREATESERVER_CLASS .. ":WidgetTree.Create_4"] = nil
    C.forgetWarning("game look archetype " .. HOST .. "|Create_4")
    local s11, w11 = screen8("/Engine/Transient.CreateServer_C_82")
    warns = {}
    local r11 = GL.sync(HOST, s11, "polar-night")
    local rec4 = false
    for _, op in ipairs(r11.saved) do if op.key == "Create_4#style" then rec4 = true end end
    ok(count("'Create_4' has no archetype") == 1 and w11.Create_4.flat == nil and w11.TextBlock_36.fg == nil and not rec4 and w11.Create_2.flat ~= nil,
        "story 8 no archetype: one WARN, that button not styled or recorded, the rest styled", table.concat(warns, " | "))
    GL.sync(HOST, s11, "polar-night")
    ok(count("'Create_4' has no archetype") == 1, "story 8 no archetype: the WARN once")
    OBJ[C.CREATESERVER_CLASS .. ":WidgetTree.Create_4"] = ARCH.Create_4
    GL.restore(HOST, s11)

    -- a missing name: one WARN, the rest styled
    GL._reset()
    local s12, w12 = screen8("/Engine/Transient.CreateServer_C_83")
    w12.Create_2.name = "Renamed_2"
    C.forgetWarning("game look missing " .. HOST .. "|Create_2")
    warns = {}
    GL.sync(HOST, s12, "polar-night")
    ok(count("'Create_2' is not on the open screen") == 1 and w12.Create_2.flat == nil and w12.Create_1.flat ~= nil and w12.EditableText.boxText ~= nil,
        "story 8 missing name: one WARN, the rest styled", table.concat(warns, " | "))
    -- core's class missing: one WARN, nothing styled
    GL._reset()
    OBJ[BCDO_PATH] = nil
    C.forgetWarning("game look class button")
    local s13, w13 = screen8("/Engine/Transient.CreateServer_C_84")
    warns = {}
    GL.sync(HOST, s13, "polar-night")
    ok(count("button class could not be loaded") == 1 and w13.Create_1.flat == nil and w13.EditableText.boxText == nil, "story 8 core's class missing: one WARN, the game's buttons keep their look",
        table.concat(warns, " | "))
    OBJ[BCDO_PATH] = BCDO
    GL._reset()
    -- the audit: the buttons' labels in the button role
    local s14 = screen8("/Engine/Transient.CreateServer_C_85")
    GL.sync(HOST, s14, "polar-night")
    local out = GL.auditTexts(HOST, s14, function() return true end)
    local roles8 = {}
    for _, t in ipairs(out or {}) do roles8[t.id] = t.role end
    ok(roles8.TextBlock_32 == "button" and roles8.TextBlock_12 == "button" and roles8.TextBlock_34 == "value", "story 8 audit: the buttons' labels (button) and the preset name (value)")
    GL.restore(HOST, s14)
    GL._reset()

    -- ------------------------------------------------------------ story 37: the first page (Overlay_2) in the same table
    ok(look.page and look.page.surface == "NNStartSurface" and look.page.background == nil and #look.pageRows == 5 and look.pageRows[5].control == nil and look.pageRows[1].choice == "NNStartSessionType",
        "story 37 host table (story 14, V8.3.3): the first page's surface frame and five rows, four of them choice buttons (CONFIGURE's has no picker)")
    ok(#C.lookRows(look) == #look.rows + 5 and C.lookRows(look)[#look.rows + 1].row == "NNStartSessionType" and #C.lookRows(C.MENU_LOOK) == 0 and #C.lookRows(nil) == 0,
        "story 37 lookRows: the body's rows, then the page's; a table without rows has none")
    local bnames = {}
    for _, b in ipairs(look.buttons) do if type(b) == "table" then bnames[b[1]] = b end end
    ok(bnames.Button_216 and bnames.Back and bnames.Back.relabel and bnames.Create and bnames.Create.variant == "primary" and bnames.Create.relabel,
        "story 37 host table: CONFIGURE, BACK and CONFIRM (the last two relabelled, CONFIRM primary)")
    local sn37 = GL._screenNames(look)
    ok(sn37.NNStartSurface and sn37.NNStartMap and sn37.Button_216 and sn37.TextBlock_219 and sn37.Button_136 and sn37.EditableText_0 and sn37.MultipleSelectBox_11,
        "story 37 screenNames: the page's panel, rows, buttons and the session name box are looked for")
    for _, n in ipairs({ "Button_216", "Back", "Create", "Button_136", "EditableText_0" }) do
        ARCH[n] = { ok = true, name = "arch_" .. n }
        OBJ[C.CREATESERVER_CLASS .. ":WidgetTree." .. n] = ARCH[n]
    end
    local function picker(name)
        local value = TB("TextBlock_55", "Medium", 22, 0.82)
        local sb = W("ScaleBox_0", "ScaleBox", { W("HorizontalBox_0", "HorizontalBox", { BTN("Button_60"), value, BTN("Button") }) })
        sb.StretchDirection = 0
        sb.SetStretchDirection = function(self, n) self.StretchDirection = n end
        return W(name, "MultipleSelectBox_C", {}, { WidgetTree = { RootWidget = sb } }), sb, value
    end
    local function page37(path)
        local s, by = screen8(path)
        local rows, picks = {}, {}
        local defs = { { "NNStartSessionType", "TextBlock_3", true, "MultipleSelectBox_4" }, { "NNStartMode", "TextBlock_72", true, "MultipleSelectBox_13" },
            { "NNStartMap", "TextBlock_37", true, "MultipleSelectBox_12" }, { "NNStartPreset", "TextBlock_31", true, "MultipleSelectBox_11" },
            { "Overlay_7", "TextBlock_6", false, nil } }
        for _, d in ipairs(defs) do
            local lb = TB(d[2], "Medium", 21, 0.82)
            by[d[2]] = lb
            local kids = { lb }
            if d[4] then
                local p, sb, v = picker(d[4])
                kids[#kids + 1] = p
                by[d[4]] = p
                picks[d[4]] = { box = sb, value = v, up = sb.kids[1].kids[1], down = sb.kids[1].kids[3] }
            else
                local cl = TB("TextBlock_219", "ExtraBold", 22, 0.82)
                local cb = FBTN("Button_216", cl)
                kids[#kids + 1] = W("Overlay_1", "Overlay", { cl, cb })
                cb.RenderTransform = { Scale = { X = 1, Y = 1 } } -- (story 48)
                cb.SetRenderScale = function(self, sc) self.RenderTransform.Scale = { X = sc.X, Y = sc.Y } end
                by.TextBlock_219, by.Button_216 = cl, cb
            end
            if d[3] then
                rows[#rows + 1] = CHOICE(d[1])
                rows[#rows].kids = { W("HorizontalBox_x", "HorizontalBox", kids) }
            else
                rows[#rows + 1] = W(d[1], "Overlay", { W("HorizontalBox_x", "HorizontalBox", kids) })
            end
            rows[#rows].RenderTransform = { Scale = { X = 1, Y = 1 } } -- (story 48: the focus tick reads the scale of each row's button)
            rows[#rows].SetRenderScale = function(self, sc) self.RenderTransform.Scale = { X = sc.X, Y = sc.Y } end
            by[d[1]] = rows[#rows]
        end
        local et2 = ET("EditableText_0")
        local nm = BTN("Button_136")
        nm.kids = { et2 }
        local bl, cl2 = TB("TextBlock_1", "ExtraBold", 22, 0.82), TB("TextBlock", "ExtraBold", 22, 0.82)
        local back, create = FBTN("Back", bl), FBTN("Create", cl2)
        local vb = W("VerticalBox_0", "VerticalBox", { nm, table.unpack(rows) })
        local panel = BORDER("Border_2147476556", 0.9)
        panel.kids = { vb }
        local surf = W("NNStartSurface", "NNStartGameFrame", { panel })
        surf.GetContent = function(self) return self.kids[1] end
        local pg = W("Overlay_2", "Overlay", { surf, W("HorizontalBox_1", "HorizontalBox", { back, create }) })
        by.Border_2147476556, by.NNStartSurface, by.Overlay_2 = panel, surf, pg
        for _, w in ipairs({ nm, et2, bl, cl2, back, create }) do by[w.name] = w end
        local root = s.WidgetTree.RootWidget
        root.kids[#root.kids + 1] = pg
        return s, by, picks
    end
    GL._reset()
    local s37, w37, p37 = page37("/Engine/Transient.CreateServer_C_90")
    warns, calls = {}, {}
    local r37 = GL.sync(HOST, s37, "polar-night")
    ok(w37.Border_2147476556.res == nil and near8(w37.Border_2147476556.BrushColor.R, NT8.color.panel.r), "story 37 polar-night: the first page's worn panel off, the flat panel colour on")
    for _, n in ipairs({ "TextBlock_3", "TextBlock_72", "TextBlock_37", "TextBlock_31", "TextBlock_6" }) do
        ok(w37[n].Font.Size == NT8.type.rowTitle.size and fontName(w37[n]) == "AlumniSans-" .. NT8.type.rowTitle.font .. "_Font", "story 37 polar-night: " .. n .. " in rowTitle")
    end
    for _, n in ipairs({ "NNStartSessionType", "NNStartMode", "NNStartMap", "NNStartPreset" }) do
        ok(w37[n].WidgetStyle.Normal.DrawAs == 0 and w37[n].WidgetStyle.Hovered.DrawAs == 0 and w37[n].WidgetStyle.Pressed.DrawAs == 0, "story 37 polar-night: " .. n .. " the worn strip off (NoDrawType; Normal and the worn Hovered, Pressed already nothing)")
    end
    for k, p in pairs(p37) do
        ok(p.value.Font.Size == NT8.type.value.size and p.box.StretchDirection == 1 and near8(p.up.BackgroundColor.R, NT8.gameScreen.arrow.r) and near8(p.down.BackgroundColor.R, NT8.gameScreen.arrow.r),
            "story 37 polar-night: picker " .. k .. " value, scale and arrows")
    end
    ok(w37.Back.flat and w37.Create.flat and near8(w37.Create.flat[1], P8.normal.face.r) and near8(w37.Back.flat[1], S8.normal.face.r),
        "story 37 polar-night: BACK standard, CONFIRM primary")
    ok(w37.Button_216.flat and near8(w37.Button_216.flat[4], 0) and near8(w37.Button_216.flat[5], TS.frame.outline.r) and w37.Button_216.flat[53] == 0
        and w37.TextBlock_219.fg == nil and w37.TextBlock_219.Font.Size == NT8.type.button.size,
        "story 37 polar-night: CONFIGURE drawn as a frame (no fill, so its label below it shows), its label in the button role with its own colour")
    w37.Button_216.IsHovered = function() return true end
    GL.focusTick(HOST, s37)
    ok(near8(w37.Button_216.flat[5], TS.frameFocused.outline.r), "story 37 hover: CONFIGURE's frame takes the accent under the pointer")
    w37.Button_216.IsHovered = function() return false end
    GL.focusTick(HOST, s37)
    ok(w37.TextBlock_219.fg == nil and w37.TextBlock_1.fg and w37.TextBlock_1.Font.Size == NT8.type.button.size, "story 37 polar-night: BACK's label in the button role, the style's foreground")
    ok(w37.TextBlock.fg and w37.TextBlock_1.fg and w37.TextBlock.Font.Size == NT8.type.button.size and w37.TextBlock_1.Font.Size == NT8.type.button.size, "story 37 polar-night: BACK and CONFIRM labels in the button role, the style's foreground")
    ok(w37.Button_136.flat ~= nil and w37.EditableText_0.boxText ~= nil and near8(w37.EditableText_0.boxText[1], TS.hintInk.r), "story 37 polar-night: the session name box (frame and text)")
    ok(count("game look") == 0, "story 37 polar-night: no game look WARN", table.concat(warns, " | "))
    -- the pointer on BACK: the game's hover handler recoloured its label; the tick draws the focused state and puts the foreground rule back
    w37.TextBlock_1.fg = false
    w37.Back.IsHovered = function() return true end
    GL.focusTick(HOST, s37)
    ok(near8(w37.Back.flat[1], S8.focused.face.r) and w37.TextBlock_1.fg == true, "story 37 hover: BACK in its focused state and its label's foreground rule again")
    w37.TextBlock_1.fg = false
    w37.Back.IsHovered = function() return false end
    GL.focusTick(HOST, s37)
    ok(near8(w37.Back.flat[1], S8.normal.face.r) and w37.TextBlock_1.fg == true, "story 37 hover: the pointer leaves, normal and the foreground rule again")
    -- a first-page arrow under the pointer gets the accent, then the idle colour
    local pk4 = p37.MultipleSelectBox_4
    pk4.up.IsHovered = function() return true end
    GL.focusTick(HOST, s37)
    ok(near8(pk4.up.BackgroundColor.R, NT8.gameScreen.arrowHot.r), "story 37 arrows: a hovered first-page arrow takes the accent")
    pk4.up.IsHovered = function() return false end
    GL.focusTick(HOST, s37)
    ok(near8(pk4.up.BackgroundColor.R, NT8.gameScreen.arrow.r), "story 37 arrows: the idle colour back when the pointer leaves")
    -- the audit sees the page's titles and values
    local out37 = GL.auditTexts(HOST, s37, function() return true end)
    local seen37 = {}
    for _, t in ipairs(out37 or {}) do seen37[t.id] = t.role end
    ok(seen37.TextBlock_3 == "rowTitle" and seen37["MultipleSelectBox_4.TextBlock_55"] == "value" and seen37.TextBlock_1 == "button", "story 37 audit: a page title, a picker value and BACK's label")
    -- the restore: every part back (the theme changed to nightmare, live)
    local nrec = #r37.saved
    ok(GL.restore(HOST, s37) == nrec, "story 37 restore: every recorded property tried")
    ok(w37.Border_2147476556.res == w37.Border_2147476556.origRes and near8(w37.Border_2147476556.BrushColor.A, 0.9), "story 37 restore: the panel's own material and colour back")
    ok(w37.NNStartSessionType.WidgetStyle.Normal.DrawAs == 4 and w37.NNStartSessionType.WidgetStyle.Hovered.DrawAs == 4 and w37.NNStartSessionType.WidgetStyle.Pressed.DrawAs == 0 and fontName(w37.TextBlock_3) == "AlumniSans-Medium_Font" and w37.TextBlock_3.Font.Size == 21, "story 37 restore: a strip and a title back")
    ok(pk4.box.StretchDirection == 0 and near8(pk4.down.BackgroundColor.R, 1), "story 37 restore: a picker's scale and arrows back")
    ok(w37.Back.copiedFrom == ARCH.Back and w37.Create.copiedFrom == ARCH.Create and w37.Button_216.copiedFrom == ARCH.Button_216 and w37.Button_136.copiedFrom == ARCH.Button_136
        and w37.EditableText_0.boxFrom == ARCH.EditableText_0, "story 37 restore: each button and the session name box from its archetype")
    ok(w37.TextBlock_1.ColorAndOpacity.ColorUseRule == 0 and fontName(w37.TextBlock_1) == "AlumniSans-ExtraBold_Font", "story 37 restore: BACK's label colour and font back")
    -- nightmare: nothing of the page changes
    GL._reset()
    local s38, w38 = page37("/Engine/Transient.CreateServer_C_91")
    calls = {}
    GL.sync(HOST, s38, "nightmare")
    ok(#calls == 0 and w38.Back.flat == nil and w38.Border_2147476556.res == w38.Border_2147476556.origRes and w38.NNStartSessionType.WidgetStyle.Normal.DrawAs == 4 and w38.TextBlock_3.Font.Size == 21, "story 37 nightmare: the first page keeps the game's look")
    -- a name missing on the page: one WARN, the rest styled
    GL._reset()
    local s39, w39 = page37("/Engine/Transient.CreateServer_C_92")
    w39.NNStartSurface.name = "Renamed_Surface"
    C.forgetWarning("game look missing " .. HOST .. "|NNStartSurface")
    warns = {}
    GL.sync(HOST, s39, "polar-night")
    ok(count("'NNStartSurface' is not on the open screen") == 1 and w39.Back.flat ~= nil and w39.NNStartSessionType.WidgetStyle.Normal.DrawAs == 0, "story 37 missing name: one WARN, the rest styled", table.concat(warns, " | "))
    GL.restore(HOST, s39)
    -- a page widget freed mid-pass: skipped, no error
    GL._reset()
    local s40, w40 = page37("/Engine/Transient.CreateServer_C_93")
    GL.sync(HOST, s40, "polar-night")
    w40.Back.ok = false
    w40.NNStartSessionType.ok = false
    local okT = pcall(GL.focusTick, HOST, s40)
    ok(okT and GL.restore(HOST, s40) > 0, "story 37 freed widget: the tick and the restore skip it without an error")
    GL._reset()
    -- story 48: the game's menu widget scales a hovered or focused choice to 1.014; under a frame theme the tick puts it back to 1
    -- (nothing to restore), under nightmare and auto it is never touched
    local function scaled(w) w.RenderTransform = { Scale = { X = 1.014, Y = 1.014 } } w.SetRenderScale = function(self, sc) self.RenderTransform.Scale = { X = sc.X, Y = sc.Y } end end
    local CH = { "NNStartSessionType", "NNStartMode", "NNStartMap", "NNStartPreset" }
    local s48, w48 = page37("/Engine/Transient.CreateServer_C_94")
    GL.sync(HOST, s48, "polar-night")
    for _, n in ipairs(CH) do scaled(w48[n]) end
    GL.focusTick(HOST, s48)
    local still = true
    for _, n in ipairs(CH) do still = still and w48[n].RenderTransform.Scale.X == 1 and w48[n].RenderTransform.Scale.Y == 1 end
    ok(still, "story 48 polar-night: a scaled choice is back at scale 1 after the tick")
    w48.NNStartMode.RenderTransform.Scale = { X = 1.0001, Y = 1 }
    w48.NNStartMode.SetRenderScale = function() error("must not be called within 0.0005 of 1") end
    ok(pcall(GL.focusTick, HOST, s48), "story 48: a scale within 0.0005 of 1 is left alone")
    w48.NNStartMap.SetRenderScale = function() error("boom") end
    w48.NNStartMap.RenderTransform.Scale = { X = 1.014, Y = 1.014 }
    ok(pcall(GL.focusTick, HOST, s48), "story 48: a failing SetRenderScale is guarded (one WARN, no error)")
    GL.restore(HOST, s48)
    GL._reset()
    -- release 15 polish story 2: the session name box (Button_136) and the preset name box's frame are held at scale 1 too
    local s2b, w2b = page37("/Engine/Transient.CreateServer_C_96")
    GL.sync(HOST, s2b, "polar-night")
    scaled(w2b.Button_136)
    GL.focusTick(HOST, s2b)
    ok(w2b.Button_136.RenderTransform.Scale.X == 1 and w2b.Button_136.RenderTransform.Scale.Y == 1, "story 2 polar-night: the session name box scaled by the game's focus is back at 1 after the tick")
    w2b.Button_136.SetRenderScale = function() error("must not be called at scale 1") end
    ok(pcall(GL.focusTick, HOST, s2b), "story 2: a box at scale 1 is left alone")
    GL.restore(HOST, s2b)
    GL._reset()
    local s2n, w2n = page37("/Engine/Transient.CreateServer_C_97")
    GL.sync(HOST, s2n, "nightmare")
    scaled(w2n.Button_136)
    pcall(GL.focusTick, HOST, s2n)
    ok(w2n.Button_136.RenderTransform.Scale.X == 1.014, "story 2 nightmare: the session name box keeps the game's own scale")
    GL._reset()
    -- release 15 polish story 2: the pause menu's panel width (pure)
    ok(GL._pausePanelWidth(600, 576) == 576, "story 2: a slot wider than the buttons takes the buttons' width")
    ok(GL._pausePanelWidth(576, 576) == nil and GL._pausePanelWidth(576.3, 576) == nil, "story 2: a slot within half a unit of the buttons is left alone")
    ok(GL._pausePanelWidth(500, 576) == 576, "story 2: a slot narrower than the buttons takes their width too")
    for _, bad in ipairs({ { nil, 576 }, { 600, nil }, { "x", 576 }, { 600, 0 }, { 600, -5 }, { 600, 1 / 0 }, { 600, 0 / 0 }, { 0 / 0, 576 }, { 600, 5000 }, { {}, 576 } }) do
        ok(GL._pausePanelWidth(bad[1], bad[2]) == nil, "story 2: a bad measure (" .. tostring(bad[1]) .. ", " .. tostring(bad[2]) .. ") changes nothing")
    end
    local s49, w49 = page37("/Engine/Transient.CreateServer_C_95")
    GL.sync(HOST, s49, "nightmare")
    for _, n in ipairs(CH) do scaled(w49[n]) end
    pcall(GL.focusTick, HOST, s49)
    ok(w49.NNStartSessionType.RenderTransform.Scale.X == 1.014 and w49.NNStartMap.RenderTransform.Scale.Y == 1.014, "story 48 nightmare: the game's own scale is not touched")
    GL._reset()
end

-- ---------------------------------------------------------------- UI design system story 10: the menu's own buttons
-- The title menu's eleven UI_Button_Master_C and core's entries in VerticalBox_104 on core's CommonUI style classes under a
-- frame theme (polar-night): the slots filled through <Core>_MenuStyle from the theme's buttonStyle.standard, SetStyle then
-- BP_OnUnhovered, each recorded as its original class; the focus variant on a change of key focus; an entry added after
-- the styling; Auto and nightmare changing nothing; the restore (a theme change, stopCore); a missing name and an unknown
-- style class one WARN each. No hook is registered and the BFL_UI colour events are never called.
do
    local NT, MENU = TH.themes["polar-night"], "menu"
    local BS = NT.buttonStyle.standard
    local function count(pat) local n = 0 for _, m in ipairs(warns) do if m:find(pat, 1, true) then n = n + 1 end end return n end
    local function near(a, b) return a ~= nil and b ~= nil and math.abs(a - b) < 1e-6 end
    local function sameRgba(t, c) return type(t) == "table" and near(t[1], c.r) and near(t[2], c.g) and near(t[3], c.b) and near(t[4], c.a) end
    local function ours(slot, focus) local _, short = C.menuStyleClass(slot, focus) return short end
    local NAMES = C.MENU_LOOK.buttons
    -- the host table
    ok(#NAMES == 11 and NAMES.byClass == true, "story 10 host table: eleven buttons (exceptions) and the by-class discovery (story 11)")
    local sn = GL._screenNames(C.MENU_LOOK)
    local all = true
    for _, n in ipairs(NAMES) do all = all and sn[n] == true end
    ok(all, "story 10 screenNames: the buttons are looked for")
    ok(C.MENU_STYLE_SLOTS.BP_NNRemasterMenuPrimary_C == "Primary" and C.MENU_STYLE_SLOTS.BP_NNRemasterMenuSecondary_C == "Secondary"
        and C.MENU_STYLE_SLOTS.BP_NNRemasterMenuTab_C == "Tab", "story 10 slots: the game's three style classes")
    ok(C.menuSlotOf(ours("Tab", true)) == "Tab" and select(2, C.menuSlotOf(ours("Tab", true))) == true and select(3, C.menuSlotOf(ours("Tab", true))) == true
        and C.menuSlotOf("BP_SomethingElse_C") == nil and C.menuSlotOf(nil) == nil, "story 10 slots: core's own classes map back to their slot")
    local _, _, p1 = C.menuStyleClass("Secondary", false)
    ok(p1 == "/Game/Mods/" .. C.NAME .. "/UI/MenuButton/BP_" .. C.NAME .. "MenuStyle_Secondary.BP_" .. C.NAME .. "MenuStyle_Secondary_C",
        "story 10 paths: core's class path (the native's allowlist form)", p1)

    -- a fake title menu: the story 7 texts and the eleven buttons, the column holding OPTIONS, QUIT and one entry
    local function menu10(path, opts)
        opts = opts or {}
        local function G(n, slot) return GBTN(n, slot) end
        local entry = G("UI_Button_Master_C_2147482001", "Secondary") -- core's entry (MANAGE MODS), unnamed in the table
        local colKids = { G("UI_Button_Master"), G("UI_Button_Master_1"), G("UI_Button_Master_6"), G("UI_Button_Master_2"), entry, G("UI_Button_Master_3") }
        if opts.wrap then -- game update V8.3 story 6: the native groups, VerticalBox_104 > Border > VerticalBox > buttons
            colKids = { W("Border_2147476971", "Border", { W("NN_PlayActions", "VerticalBox", { colKids[1], colKids[2] }) }),
                W("Border_2147476968", "Border", { W("NN_SecondaryActions", "VerticalBox", { colKids[3], colKids[4], entry, colKids[6] }) }) }
        end
        local col = W("VerticalBox_104", "VerticalBox", colKids)
        local tabs = W("HorizontalBox_7", "HorizontalBox", { G("UI_Button_Master_104"), G("UI_Button_Master_7") })
        local more = W("CanvasPanel_5", "CanvasPanel", { G("UI_Button_Master_4"), G("UI_Button_Master_5"), G("UI_Button_Master_8"), G("UI_Button_Master_89"), tabs })
        local page = W("CanvasPanel_17", "CanvasPanel", { TB("NN_PolarStatus", "SemiBold", 18, 0.5), TB("NN_MenuContext", "SemiBold", 18, 0.5),
            TB("NN_MainFooter", "SemiBold", 16, 0.4), TB("NN_ModeHeader", "SemiBold", 16, 0.9), TB("NN_ModeSubline", "SemiBold", 16, 0.6),
            IMG("NN_FieldNavigationBacking", 0.9), IMG("NN_MenuDivider", 0.3), col, more })
        local root = W("WidgetSwitcher_1", "WidgetSwitcher", { page })
        local sc = { ok = true, WidgetTree = { RootWidget = root }, GetFullName = function() return "MainMenu_C " .. path end }
        local by = {}
        local function index(w) by[w.name] = w for _, c in ipairs(w.kids) do index(c) end end
        index(root)
        OBJ[path] = sc -- story 11: the buttons are found by class from the screen's tree (found again by its path)
        by.Entry, by.Column = entry, col
        return sc, by
    end
    local hooks = 0
    local prevHook = RegisterHook
    RegisterHook = function(...) hooks = hooks + 1 return prevHook(...) end

    GL.scanEvery = 1 -- story 11: the tree is looked at on every call here; the throttle has its own test below
    -- row 1: forced polar-night
    GL._reset()
    MS.calls = {}
    local s1, w1 = menu10("/Engine/Transient.MainMenu_C_100")
    warns = {}
    local r1 = GL.sync(MENU, s1, "polar-night", true)
    local allOn, unhovAfter = true, true
    for _, n in ipairs(NAMES) do
        local want = ours(GAME_STYLE_OF[n] or "Secondary", false)
        allOn = allOn and styleOf(w1[n]) == want
        unhovAfter = unhovAfter and w1[n].unhov >= 1 and w1[n].unhovAfter == w1[n].Style
    end
    ok(allOn, "story 10 polar-night: every listed button on its slot's class (Primary: START/JOIN, Tab: ONLINE/LAN, Secondary: the rest)")
    ok(unhovAfter, "story 10 polar-night: BP_OnUnhovered after each SetStyle (the label for the live state)")
    ok(styleOf(w1.Entry) == ours("Secondary", false), "story 10 polar-night: core's entry in the column styled too (mods name nothing)")
    local recs = {}
    for _, op in ipairs(r1.saved) do if op.kind == "mstyle" then recs[op.name] = op end end
    local _, _, gPrim = C.gameMenuStyleClass("Primary")
    local _, _, gSec = C.gameMenuStyleClass("Secondary")
    local _, _, gTab = C.gameMenuStyleClass("Tab")
    ok(recs.UI_Button_Master and recs.UI_Button_Master.orig == gPrim and recs.UI_Button_Master_2.orig == gSec and recs.UI_Button_Master_104.orig == gTab
        and recs.UI_Button_Master_C_2147482001 and recs.UI_Button_Master_C_2147482001.orig == gSec,
        "story 10 records: each button's original class path before the first SetStyle", recs.UI_Button_Master and recs.UI_Button_Master.orig)
    -- the fills: 15 classes, each from the game's class it mirrors, the spec from the tokens
    local byTarget = {}
    for _, c in ipairs(MS.calls) do byTarget[c.target] = c end
    local n15 = 0
    for _, slot in ipairs(C.MENU_STYLE_SLOT_NAMES) do
        for _, f in ipairs({ false, true }) do local _, _, t = C.menuStyleClass(slot, f) if byTarget[t] then n15 = n15 + 1 end end
        for _, st in ipairs(C.MENU_TEXT_STATES) do local _, _, t = C.menuTextClass(slot, st) if byTarget[t] then n15 = n15 + 1 end end
    end
    ok(n15 == 15, "story 10 fill: all 15 of core's classes filled at the styled open", n15)
    local _, _, tSec = C.menuStyleClass("Secondary", false)
    local _, _, tSecF = C.menuStyleClass("Secondary", true)
    local cs, cf = byTarget[tSec], byTarget[tSecF]
    ok(cs and cs.source == gSec and sameRgba(cs.spec.normal.face, BS.normal.face) and sameRgba(cs.spec.normal.outline, BS.normal.outline)
        and cs.spec.normal.width == BS.normal.outlineW, "story 10 fill: Secondary from the game's class, normal = surface in the divider frame (1)")
    ok(cs and sameRgba(cs.spec.hover.face, BS.hover.face) and sameRgba(cs.spec.hover.outline, BS.hover.outline) and cs.spec.hover.width == 2
        and sameRgba(cs.spec.pressed.face, BS.pressed.face) and sameRgba(cs.spec.disabled.face, BS.disabled.face) and sameRgba(cs.spec.disabled.outline, BS.disabled.outline),
        "story 10 fill: hover plate + the accent 2, pressed sunken, disabled sunken + separator")
    ok(cs and sameRgba(cs.spec.selected.face, BS.hover.face) and sameRgba(cs.spec.selectedHover.outline, BS.hover.outline)
        and sameRgba(cs.spec.selectedPressed.face, BS.pressed.face), "story 10 fill: selected (the ONLINE / LAN tab) the hover look (D4)")
    ok(cf and sameRgba(cf.spec.normal.face, BS.hover.face) and sameRgba(cf.spec.normal.outline, BS.hover.outline) and cf.spec.normal.width == 2,
        "story 10 fill: the focus variant's normal is the hover look")
    local _, _, tN = C.menuTextClass("Primary", "Normal")
    local _, _, tA = C.menuTextClass("Primary", "Active")
    local _, _, tD = C.menuTextClass("Tab", "Disabled")
    local _, _, gTN = C.gameMenuTextClass("Primary", "Normal")
    ok(byTarget[tN] and byTarget[tN].source == gTN and sameRgba(byTarget[tN].spec.color, BS.normal.label) and sameRgba(byTarget[tA].spec.color, BS.hover.label)
        and sameRgba(byTarget[tD].spec.color, BS.disabled.label), "story 10 fill: the labels (normal, active #ffffff, disabled) from the game's text styles")
    local bad = 0
    for _, w in pairs(w1) do if type(w) == "table" and w.bad then bad = bad + w.bad end end
    ok(bad == 0 and hooks == 0, "story 10: no OnUnhovered / On Hovered call and no hook registered (clicks, focus order and sounds untouched)", bad .. " " .. hooks)
    ok(count("game look") == 0, "story 10 polar-night: no game look WARN", table.concat(warns, " | "))
    local list = GL.auditTexts(MENU, s1, function() return true end)
    local labels = 0
    for _, t in ipairs(list or {}) do if t.role == "button" then labels = labels + 1 end end
    ok(labels == 12, "story 10 audit: the 11 buttons' and the entry's labels in the button role", labels)

    -- row 2: key focus on OPTIONS -> its focus variant within a tick, back when it leaves; no SetStyle without a change
    MS.calls = {}
    w1.UI_Button_Master_2.focus = true
    GL.focusTick(MENU, s1)
    ok(styleOf(w1.UI_Button_Master_2) == ours("Secondary", true) and w1.UI_Button_Master_2.unhovAfter == w1.UI_Button_Master_2.Style,
        "story 10 focus: key focus on OPTIONS -> the focus variant (hover look), its label again")
    ok(#MS.calls == 1 and MS.calls[1].target == tSecF, "story 10 focus: the focus variant filled again before it is set (it may have been collected)", #MS.calls)
    local sets = w1.UI_Button_Master_2.sets
    GL.focusTick(MENU, s1)
    ok(w1.UI_Button_Master_2.sets == sets and #MS.calls == 1, "story 10 focus: nothing set while nothing changes")
    w1.UI_Button_Master_2.focus = false
    GL.focusTick(MENU, s1)
    ok(styleOf(w1.UI_Button_Master_2) == ours("Secondary", false), "story 10 focus: focus leaves, the normal class back")
    ok(styleOf(w1.UI_Button_Master_3) == ours("Secondary", false), "story 10 focus: QUIT (never focused) untouched by the swap")

    -- row 3: an entry added after the styling, its style copied from the styled OPTIONS: styled at the next sync, its
    -- original the game class OPTIONS's slot mirrors
    local late = GBTN("UI_Button_Master_C_2147482002", "Secondary")
    late.Style = w1.UI_Button_Master_2.Style -- entry.lua copies OPTIONS's Style (core's class now)
    table.insert(w1.Column.kids, 5, late)
    ok(GL._entriesChanged(GL._R[MENU], C.MENU_LOOK) == true, "story 10 entry: the column's growth is seen")
    GL.sync(MENU, s1, "polar-night", true)
    local lrec
    for _, op in ipairs(GL._R[MENU].saved) do if op.name == late.name then lrec = op end end
    ok(lrec and lrec.orig == gSec and styleOf(late) == ours("Secondary", false) and late.unhov >= 1,
        "story 10 entry: MANAGE MODS styled on the next tick, its recorded original OPTIONS's game class", lrec and lrec.orig)
    ok(GL._entriesChanged(GL._R[MENU], C.MENU_LOOK) == false, "story 10 entry: the column count taken again")
    -- an entry added while OPTIONS holds key focus: OPTIONS stays on its focus variant (no flicker), still focused
    w1.UI_Button_Master_2.focus = true
    GL.focusTick(MENU, s1)
    local setsF = w1.UI_Button_Master_2.sets
    local late2 = GBTN("UI_Button_Master_C_2147482003", "Secondary")
    table.insert(w1.Column.kids, 5, late2)
    GL.sync(MENU, s1, "polar-night", true)
    GL.focusTick(MENU, s1)
    ok(styleOf(w1.UI_Button_Master_2) == ours("Secondary", true) and w1.UI_Button_Master_2.sets == setsF and styleOf(late2) == ours("Secondary", false),
        "story 10 entry: added while OPTIONS holds focus, OPTIONS keeps its focus variant (no SetStyle), the entry styled", w1.UI_Button_Master_2.sets - setsF)
    w1.UI_Button_Master_2.focus = false
    GL.focusTick(MENU, s1)
    ok(styleOf(w1.UI_Button_Master_2) == ours("Secondary", false), "story 10 entry: focus leaves after the partial restyle, the normal class back")

    -- UI design system story 30: a styled entry taken out of its parent (alive, not attached) is touched no more: the
    -- focus tick gives it no SetStyle and drops it from the focus list and the record; GL._forget drops the names the
    -- lobby buttons gave up from refs and the focus list
    late2.detached = true
    late2.focus = true
    local sets30 = late2.sets
    GL.focusTick(MENU, s1)
    local function listed(nm) for _, c in ipairs(GL._R[MENU].mbuttons or {}) do if c.name == nm then return true end end return false end
    ok(late2.sets == sets30 and not listed(late2.name) and GL._R[MENU].refs[late2.name] == nil,
        "story 30 focus: a detached button gets no SetStyle and leaves the focus list and the record", late2.sets - sets30)
    local late3 = GBTN("UI_Button_Master_C_2147482004", "Secondary")
    table.insert(w1.Column.kids, 5, late3)
    GL.sync(MENU, s1, "polar-night", true)
    for i, k in ipairs(w1.Column.kids) do if k == late2 then table.remove(w1.Column.kids, i) break end end
    ok(listed(late3.name) and GL._R[MENU].refs[late3.name] ~= nil, "story 30 forget: a stand-in styled and listed first")
    local nF = GL._forget({ late3.name, 42 })
    ok(nF == 1 and not listed(late3.name) and GL._R[MENU].refs[late3.name] == nil, "story 30 forget: the name leaves refs and the focus list (a non-string ignored)", nF)
    ok(GL._forget(nil) == 0 and GL._forget({}) == 0, "story 30 forget: nothing to forget is a no-op")
    for i, k in ipairs(w1.Column.kids) do if k == late3 then table.remove(w1.Column.kids, i) break end end
    late3.detached = true

    -- row 4: nightmare on the same open restores (a theme change), and on a new open changes nothing; Auto wants nothing
    GL.sync(MENU, s1, "nightmare", true)
    local back = true
    for _, n in ipairs(NAMES) do back = back and C.MENU_STYLE_SLOTS[styleOf(w1[n])] ~= nil and w1[n].unhovAfter == w1[n].Style end
    ok(back and styleOf(w1.Entry) == "BP_NNRemasterMenuSecondary_C" and styleOf(late) == "BP_NNRemasterMenuSecondary_C",
        "story 10 nightmare: a previously styled menu gets its game classes back (BP_OnUnhovered after each)")
    GL._reset()
    local s2, w2 = menu10("/Engine/Transient.MainMenu_C_101")
    MS.calls = {}
    GL.sync(MENU, s2, "nightmare", true)
    local sets2 = 0
    for _, n in ipairs(NAMES) do sets2 = sets2 + w2[n].sets end
    ok(sets2 == 0 and #MS.calls == 0, "story 10 nightmare: no button's Style changes, nothing filled")
    ok(GL._wanted(nil, nil) == nil, "story 10 Auto: nothing wanted on the menu (no owner)")

    -- row 4b (game update V8.3 story 6): V8.3's grouped column (Border > VerticalBox > buttons): the listed buttons and
    -- core's entry in NN_SecondaryActions styled as on V8.2.3; an entry added there later is the column's growth
    GL._reset()
    local s6, w6 = menu10("/Engine/Transient.MainMenu_C_106", { wrap = true })
    GL.sync(MENU, s6, "polar-night", true)
    local allOn6 = true
    for _, n in ipairs(NAMES) do allOn6 = allOn6 and styleOf(w6[n]) == ours(GAME_STYLE_OF[n] or "Secondary", false) end
    ok(allOn6 and styleOf(w6.Entry) == ours("Secondary", false), "V8.3 grouped column: every listed button and the nested entry styled")
    ok(GL._entriesChanged(GL._R[MENU], C.MENU_LOOK) == false, "V8.3 grouped column: no growth right after the styling")
    local late6 = GBTN("UI_Button_Master_C_2147482006", "Secondary")
    late6.Style = w6.UI_Button_Master_2.Style
    table.insert(w6.NN_SecondaryActions.kids, 3, late6)
    ok(GL._entriesChanged(GL._R[MENU], C.MENU_LOOK) == true, "V8.3 grouped column: an entry added in the nested box is seen")
    GL.sync(MENU, s6, "polar-night", true)
    ok(styleOf(late6) == ours("Secondary", false) and GL._entriesChanged(GL._R[MENU], C.MENU_LOOK) == false,
        "V8.3 grouped column: the late entry styled on the next sync, the count taken again")

    -- release 15 polish story 6: Nucleus's own drop-down (a picker drawn as one) added to the tree is no change of the game's
    -- buttons: the signature ignores it, whatever it holds
    do
        local before6 = select(2, GL._findByClass(w6.NN_SecondaryActions, C.GAME_BUTTON_SHORT))
        local dd6 = W("WBP_Dd_C_1", C.DROPDOWN_SHORT)
        dd6.kids = { W("WBP_Dd_Inner_1", "SizeBox") }
        table.insert(w6.NN_SecondaryActions.kids, 1, dd6)
        local after6 = select(2, GL._findByClass(w6.NN_SecondaryActions, C.GAME_BUTTON_SHORT))
        ok(after6 == before6, "story 6: a Nucleus drop-down in the tree leaves the signature as it was", before6, after6)
        table.remove(w6.NN_SecondaryActions.kids, 1)
    end

    -- story 11: a button found by class anywhere (a new branch of the tree: V8.3's lobby buttons), looked at again only every
    -- scanEvery-th call, styled by its slot like any entry; a button whose style class is neither the game's nor core's skipped
    GL._reset()
    GL.scanEvery = 3
    local s7, w7 = menu10("/Engine/Transient.MainMenu_C_107")
    GL.sync(MENU, s7, "polar-night", true)
    local lobby = GBTN("UI_Button_Master_C_2147482010", "Secondary")
    local alien = GBTN("UI_Button_Master_C_2147482011", "Secondary")
    alien.Style = styleClass("/Game/Other/BP_Other", "BP_Other_C")
    table.insert(w7.CanvasPanel_5.kids, W("VerticalBox_Lobby", "VerticalBox", { W("Border_Lobby", "Border", { lobby, alien }) }))
    GL.sync(MENU, s7, "polar-night", true)
    GL.sync(MENU, s7, "polar-night", true)
    ok(styleOf(lobby) == "BP_NNRemasterMenuSecondary_C", "story 11 throttle: a changed tree is not looked at between scans")
    GL.sync(MENU, s7, "polar-night", true)
    ok(styleOf(lobby) == ours("Secondary", false) and styleOf(alien) == "BP_Other_C",
        "story 11 by class: the scan sees the new branch; its button styled, a foreign style class skipped", tostring(styleOf(lobby)) .. " / " .. tostring(styleOf(alien)))
    GL.scanEvery = 1

    -- story 11 bad input: the setting listener takes only a function; a listener that raises is caught, the rest still run;
    -- the class walk gives nothing for a missing root and never raises
    ok(not pcall(C.onThemeSetting, "x") and not pcall(C.onThemeSetting, nil) and not pcall(C.onThemeSetting, 5), "story 11 onThemeSetting: a non-function is refused")
    do
        local seen, was = {}, C._settingSeen
        local keep = C.themeListeners
        C.themeListeners = {}
        C.onThemeSetting(function() error("boom") end)
        C.onThemeSetting(function(now) seen[#seen + 1] = now or "auto" end)
        C._settingSeen = "auto"
        setting("polar-night")
        ok(C.pollThemeSetting() == true and seen[1] == "polar-night", "story 11 pollThemeSetting: a change reaches every listener, a faulty one caught")
        ok(C.pollThemeSetting() == false and #seen == 1, "story 11 pollThemeSetting: no change, no call")
        C.themeListeners, C._settingSeen = keep, was
        setting("auto")
    end
    ok(#GL._findByClass(nil, "UI_Button_Master_C") == 0, "story 11 findByClass: a nil root gives no buttons, no raise")

    -- row 5: core unloads with the menu styled: stopCore puts every live button back, then BP_OnUnhovered
    GL._reset()
    local prevScreens = GL._core.screens
    GL._core.stopped = false
    local s3, w3 = menu10("/Engine/Transient.MainMenu_C_102")
    s3.IsInViewport = function() return true end
    local P3 = C.pathOf(s3)
    GL._core.screens = { menu = { paths = { P3 }, refs = { [P3] = s3 }, path = nil, forced = nil } }
    C.hostThemes = {} C.ownTheme = {}
    setting("polar-night")
    shared[C.hostThemeKey("menu")] = nil
    GL._coreTick()
    ok(styleOf(w3.UI_Button_Master_6) == ours("Secondary", false) and styleOf(w3.UI_Button_Master_7) == ours("Tab", false), "story 10 core tick: forced polar-night styles the menu")
    -- a widget gone (destroyed) is neither set nor restored
    w3.UI_Button_Master_89.dead = true
    local s89 = w3.UI_Button_Master_89.sets
    CancelDelayedAction = function() end
    local n = GL.stopCore()
    local restored = true
    for _, nm in ipairs(NAMES) do
        if nm ~= "UI_Button_Master_89" then restored = restored and C.MENU_STYLE_SLOTS[styleOf(w3[nm])] ~= nil and w3[nm].unhovAfter == w3[nm].Style end
    end
    ok(n > 0 and restored and C.MENU_STYLE_SLOTS[styleOf(w3.Entry)] ~= nil, "story 10 stopCore: every live button back on its game class, then BP_OnUnhovered", n)
    ok(w3.UI_Button_Master_89.sets == s89, "story 10 stopCore: a destroyed button is not touched")
    GL._core.stopped = false
    GL._core.screens = prevScreens
    setting("auto")
    C.hostThemes = {}

    -- UI design system story 30, review loop 1 (c): a restore (a theme change to nightmare) leaves an alive but
    -- detached mstyle button untouched (no SetStyle, no BP_OnUnhovered); the attached ones go back
    GL._reset()
    local sC, wC = menu10("/Engine/Transient.MainMenu_C_130")
    GL.sync(MENU, sC, "polar-night", true)
    local det = wC.UI_Button_Master_2
    ok(styleOf(det) == ours("Secondary", false), "story 30 (c): OPTIONS styled first")
    det.detached = true
    local setsC, unhovC = det.sets, det.unhov
    GL.sync(MENU, sC, "nightmare", true)
    ok(det.sets == setsC and det.unhov == unhovC and styleOf(det) == ours("Secondary", false),
        "story 30 (c): the detached OPTIONS gets no SetStyle and no BP_OnUnhovered from the restore", (det.sets - setsC) .. " " .. (det.unhov - unhovC))
    ok(C.MENU_STYLE_SLOTS[styleOf(wC.UI_Button_Master_3)] ~= nil, "story 30 (c): an attached button (QUIT) is restored")
    det.detached = nil

    -- UI design system story 30, review loop 1 (a): core's tick with the V8.3 lobby host on the menu and the real
    -- lobby.lua: its stand-ins are styled and listed like any menu button; when the game rebuilds the box (a stand-in
    -- leaves it), lobby.lua drops the record and the tick hands the names to GL._forget: none stays in R.menu.refs or
    -- R.menu.mbuttons
    do
        local LB = require("nucleus.ui.game.lobby")
        GL._reset()
        LB._reset()
        local prevScreens = GL._core.screens
        GL._core.stopped = false
        local sA, wA = menu10("/Engine/Transient.MainMenu_C_131")
        sA.IsInViewport = function() return true end
        local col = wA.Column
        local host = W("NN_PartyActions", "NativeWidgetHost")
        host.vis = 0
        host.GetVisibility = function(self) return self.vis end
        host.SetVisibility = function(self, v) self.vis = v end
        col.kids[#col.kids + 1] = host
        -- parent links for the lobby's GetParent and RemoveFromParent
        local function link(w) for _, c in ipairs(w.kids or {}) do c.parent = w link(c) end end
        local function parentOf(self) return self.parent or { ok = false } end
        local function withParent(w) w.GetParent = parentOf for _, c in ipairs(w.kids or {}) do withParent(c) end end
        link(sA.WidgetTree.RootWidget)
        withParent(sA.WidgetTree.RootWidget)
        col.AddChildToVerticalBox = function(self, g)
            g.parent = self
            self.kids[#self.kids + 1] = g
            return g.Slot
        end
        sA.UI_Button_Master = wA.UI_Button_Master
        sA.GetOwningPlayer = function() return { ok = true } end
        local nMade = 0
        local function standIn()
            nMade = nMade + 1
            local g = GBTN("UI_Button_Master_C_21474830" .. string.format("%02d", nMade), "Secondary")
            g.GetParent = parentOf
            g.SetVisibility = function(self, v) self.vis = v end
            g.SetIsEnabled = function() end
            g.RemoveFromParent = function(self)
                local p = self.parent
                if p then for i, k in ipairs(p.kids) do if k == self then table.remove(p.kids, i) break end end end
                self.parent = nil
            end
            return g
        end
        local prevLib, prevCls = OBJ["/Script/UMG.Default__WidgetBlueprintLibrary"], OBJ[C.GAME_BUTTON_CLASS]
        OBJ["/Script/UMG.Default__WidgetBlueprintLibrary"] = { ok = true, Create = function() return standIn() end }
        OBJ[C.GAME_BUTTON_CLASS] = { ok = true }
        local prevFFO, prevFText = FindFirstOf, FText
        FText = FText or function(s) return s end
        FindFirstOf = function() return nil end -- no party subsystem: the stand-ins keep their first state
        local PA = C.pathOf(sA)
        GL._core.screens = { menu = { paths = { PA }, refs = { [PA] = sA }, path = nil, forced = nil } }
        C.hostThemes = {} C.ownTheme = {}
        setting("polar-night")
        shared[C.hostThemeKey("menu")] = nil
        GL._coreTick()
        GL._coreTick()
        local names = LB._rec() and LB._rec().names or {}
        local function listedA(nm) for _, c in ipairs(GL._R[MENU] and GL._R[MENU].mbuttons or {}) do if c.name == nm then return true end end return false end
        ok(host.vis == LB.COLLAPSED and names.create and GL._R[MENU] and GL._R[MENU].refs[names.create] ~= nil and listedA(names.create),
            "story 30 (a): the stand-ins are installed, styled and listed by the menu's record", tostring(names.create))
        -- the game rebuilds the box: one stand-in leaves it
        local gone = nil
        for _, k in ipairs(col.kids) do if k.name == names.invite then gone = k end end
        if gone then gone:RemoveFromParent() end
        local old = { names.create, names.invite, names.close }
        for _ = 1, 6 do GL._coreTick() if LB._rec() == nil or LB._rec().names.create ~= old[1] then break end end
        local left = 0
        for _, nm in ipairs(old) do
            if GL._R[MENU] and (GL._R[MENU].refs[nm] ~= nil or listedA(nm)) then left = left + 1 end
        end
        ok(gone ~= nil and left == 0, "story 30 (a): after the rebuild no old stand-in name is in R.menu.refs or mbuttons", left)
        ok(#LB.takeDropped() == 0, "story 30 (a): the tick took the dropped names (nothing left over)")
        OBJ["/Script/UMG.Default__WidgetBlueprintLibrary"], OBJ[C.GAME_BUTTON_CLASS] = prevLib, prevCls
        FindFirstOf, FText = prevFFO, prevFText
        GL._core.screens = prevScreens
        setting("auto")
        C.hostThemes = {}
        LB._reset()
        GL._reset()
    end

    -- row 7: a missing name, the column missing, an unknown style class: one WARN each, the rest styled
    GL._reset()
    local s4, w4 = menu10("/Engine/Transient.MainMenu_C_103")
    w4.UI_Button_Master_8.name = "UI_Button_Master_8_Renamed"
    w4.UI_Button_Master_5.Style = styleClass("/Game/Hyper/UI/CommonUI/Style/Button_Style/BP_ButtonStyle-Home", "BP_ButtonStyle-Home_C")
    C.forgetWarning("game look missing " .. MENU .. "|UI_Button_Master_8")
    C.forgetWarning("game look menu style " .. MENU .. "|BP_ButtonStyle-Home_C")
    warns = {}
    GL.sync(MENU, s4, "polar-night", true)
    GL.sync(MENU, s4, "polar-night", true)
    ok(count("'UI_Button_Master_8' is not on the open screen") == 1 and count("BP_ButtonStyle-Home_C, which " .. C.NAME .. " has no slot for") == 1 and #warns == 2,
        "story 10 game patch: a missing name and an unknown style class, one WARN each", table.concat(warns, " | "))
    ok(styleOf(w4.UI_Button_Master_5) == "BP_ButtonStyle-Home_C" and w4.UI_Button_Master_5.sets == 0 and styleOf(w4.UI_Button_Master_2) == ours("Secondary", false),
        "story 10 game patch: the unknown one unstyled, the rest styled")
    GL.restore(MENU, s4)
    -- the native refusing (or missing): those slots unstyled with one WARN, nothing recorded for them
    GL._reset()
    local s5, w5 = menu10("/Engine/Transient.MainMenu_C_104")
    local prevNative = _G[C.NAME .. "_MenuStyle"]
    _G[C.NAME .. "_MenuStyle"] = nil
    C.forgetWarning("game look menustyle native")
    warns = {}
    local r5 = GL.sync(MENU, s5, "polar-night", true)
    local m5 = 0
    for _, op in ipairs(r5.saved) do if op.kind == "mstyle" then m5 = m5 + 1 end end
    ok(count("_MenuStyle is missing") == 1 and m5 == 0 and styleOf(w5.UI_Button_Master_2) == "BP_NNRemasterMenuSecondary_C",
        "story 10 no native: one WARN, the buttons keep the game's look, nothing recorded", table.concat(warns, " | "))
    _G[C.NAME .. "_MenuStyle"] = prevNative
    GL._reset()
    RegisterHook = prevHook
end

-- ---------------------------------------------------------------- story 41: the enemy cards' hover frame
do
    local function near8(a, b) return a ~= nil and b ~= nil and math.abs(a - b) < 1e-6 end
    local function count(pat) local n = 0 for _, m in ipairs(warns) do if m:find(pat, 1, true) then n = n + 1 end end return n end
    local function brush(draw, w)
        return { DrawAs = draw, TintColor = { SpecifiedColor = { R = 1, G = 1, B = 1, A = 1 }, ColorUseRule = 0 },
            OutlineSettings = { Color = { SpecifiedColor = { R = 0.2, G = 0.3, B = 0.4, A = 0.5 }, ColorUseRule = 0 }, Width = w,
                RoundingType = 1, CornerRadii = { X = 4, Y = 4, Z = 4, W = 4 } } }
    end
    -- a card: a user widget of class cls whose own tree holds Button_48 (stock: Normal off, Hovered and Pressed no drawing) and the icon
    local function card(name, cls)
        local btn = W("Button_48", "Button", {}, { WidgetStyle = { Normal = brush(0, 0), Hovered = brush(0, 0), Pressed = brush(0, 0) } })
        local icon = IMG("Image_168", 1)
        local root = W("Overlay", "Overlay", { btn, icon })
        return W(name, cls, {}, { WidgetTree = { RootWidget = root } }), btn, icon
    end
    local function withCards(path, n)
        local sc, ws = screen(path)
        OBJ[path] = sc -- the cards are found by class from the screen's tree (found again by its path)
        local cs = {}
        for i = 1, n do
            local c, b, ic = card("EnemySlot_Button_" .. i, i == n and "BatSlot_Button1_C" or "EnemySlot_Button_C")
            ws.VerticalBox_202.kids[#ws.VerticalBox_202.kids + 1] = c
            cs[i] = { card = c, btn = b, icon = ic }
        end
        return sc, ws, cs
    end
    local function frameOk(b, gs)
        local o = b.OutlineSettings
        return b.DrawAs == 4 and b.TintColor.SpecifiedColor.A == 0 and near8(o.Color.SpecifiedColor.R, gs.accent.r) and near8(o.Color.SpecifiedColor.A, gs.accent.a)
            and o.Width == gs.frameW and o.Width == 2 and o.RoundingType == 0 and o.CornerRadii.X == 3 and o.CornerRadii.W == 3
    end
    local function same(b, o)
        return b.DrawAs == o.DrawAs and b.TintColor.SpecifiedColor.A == 1 and b.OutlineSettings.Width == o.OutlineSettings.Width
            and b.OutlineSettings.Color.SpecifiedColor.R == 0.2 and b.OutlineSettings.RoundingType == 1 and b.OutlineSettings.CornerRadii.X == 4
    end
    local look41 = C.lookOf(HOST)
    ok(look41.cards and look41.cards.button == "Button_48" and look41.cards.classes[1] == "EnemySlot_Button_C" and look41.cards.classes[2] == "BatSlot_Button1_C",
        "story 41 host table: the cards' classes and their button part")
    ok(NT.gameScreen.accent and near8(NT.gameScreen.accent.r, NT.color.accent.r) and NT.gameScreen.frameW == NT.buttonStyle.standard.hover.outlineW and NT.gameScreen.frameW == 2,
        "story 41 theme: the card frame is the accent at the 2-unit hover frame width")
    local STOCK = brush(0, 0)
    -- polar-night: Hovered and Pressed become an outline-only accent frame; Normal, the icon and the fill are untouched
    GL._reset()
    local sc, ws, cs = withCards("/Engine/Transient.CreateServer_C_41a", 3)
    warns = {}
    local rc = GL.sync(HOST, sc, "polar-night")
    local allFrame, normalKept, iconKept = true, true, true
    for _, c in ipairs(cs) do
        allFrame = allFrame and frameOk(c.btn.WidgetStyle.Hovered, NT.gameScreen) and frameOk(c.btn.WidgetStyle.Pressed, NT.gameScreen)
        normalKept = normalKept and same(c.btn.WidgetStyle.Normal, STOCK)
        iconKept = iconKept and c.icon.ColorAndOpacity.A == 1 and c.icon.res == c.icon.origRes
    end
    ok(allFrame, "story 41 polar-night: every card's Hovered and Pressed brush is the accent outline (rounded box, fill alpha 0, 2 units)")
    ok(normalKept and iconKept, "story 41 polar-night: the Normal brush and the icon are as the game has them (never filled)")
    ok(count("game look") == 0, "story 41 polar-night: no WARN", table.concat(warns, " | "))
    local nOps = 0
    for _, op in ipairs(rc.saved) do if op.kind == "cardhover" then nOps = nOps + 1 end end
    ok(nOps == 3, "story 41 polar-night: one recorded op per card", nOps)
    GL.sync(HOST, sc, "polar-night")
    local nOps2 = 0
    for _, op in ipairs(GL._R[HOST].saved) do if op.kind == "cardhover" then nOps2 = nOps2 + 1 end end
    ok(nOps2 == 3, "story 41: syncing again records nothing twice")
    -- live change polar-night -> nightmare: the first-open values back
    GL.sync(HOST, sc, "nightmare")
    local back = true
    for _, c in ipairs(cs) do back = back and same(c.btn.WidgetStyle.Hovered, STOCK) and same(c.btn.WidgetStyle.Pressed, STOCK) end
    ok(back, "story 41 live change to nightmare: the brushes equal their first-open values")
    GL.sync(HOST, sc, "polar-night")
    ok(frameOk(cs[1].btn.WidgetStyle.Hovered, NT.gameScreen), "story 41 live change back to polar-night: the frame again")
    local nBack = GL.restore(HOST, sc)
    ok(same(cs[2].btn.WidgetStyle.Hovered, STOCK) and same(cs[2].btn.WidgetStyle.Pressed, STOCK) and nBack > 0, "story 41 restore: the brushes equal the first-open values")
    -- nightmare: nothing recorded or set
    GL._reset()
    local sn, wn, cn = withCards("/Engine/Transient.CreateServer_C_41b", 2)
    local rn = GL.sync(HOST, sn, "nightmare")
    local anyOp = false
    for _, op in ipairs(rn.saved) do if op.kind == "cardhover" then anyOp = true end end
    ok(not anyOp and same(cn[1].btn.WidgetStyle.Hovered, STOCK) and same(cn[2].btn.WidgetStyle.Pressed, STOCK), "story 41 nightmare: the game's brushes, nothing recorded or set")
    -- a card freed before the restore is skipped, the others restored
    GL._reset()
    local sg, wg, cg = withCards("/Engine/Transient.CreateServer_C_41c", 3)
    GL.sync(HOST, sg, "polar-night")
    cg[2].btn.ok = false
    GL.restore(HOST, sg)
    ok(same(cg[1].btn.WidgetStyle.Hovered, STOCK) and same(cg[3].btn.WidgetStyle.Pressed, STOCK), "story 41 restore: a freed card is skipped, the others restored")
    -- a card freed while the screen stays open: the next syncs skip it (no write, no error), the others are kept
    GL._reset()
    local sf, wf, cf = withCards("/Engine/Transient.CreateServer_C_41i", 2)
    GL.sync(HOST, sf, "polar-night")
    cf[1].btn.ok = false
    cf[2].btn.WidgetStyle.Hovered = brush(2, 0)
    local okF = pcall(GL.sync, HOST, sf, "polar-night")
    okF = okF and pcall(GL.sync, HOST, sf, "polar-night")
    ok(okF and frameOk(cf[2].btn.WidgetStyle.Hovered, NT.gameScreen), "story 41: a card freed mid-open is skipped by the keeper, the other is kept")
    -- a card without its button: one WARN, the others styled
    GL._reset()
    local sm, wm, cm = withCards("/Engine/Transient.CreateServer_C_41d", 3)
    cm[1].btn.name = "Renamed_48"
    warns = {}
    GL.sync(HOST, sm, "polar-night")
    GL.sync(HOST, sm, "polar-night")
    ok(count("EnemySlot_Button_1' has no 'Button_48'") == 1 and same(cm[1].btn.WidgetStyle.Hovered, STOCK) and frameOk(cm[2].btn.WidgetStyle.Hovered, NT.gameScreen)
        and frameOk(cm[3].btn.WidgetStyle.Pressed, NT.gameScreen), "story 41 missing button: one WARN, the other cards styled", table.concat(warns, " | "))
    GL.restore(HOST, sm)
    -- an unreadable brush: that card untouched with one WARN, the other styled
    GL._reset()
    local sb, wb, cb = withCards("/Engine/Transient.CreateServer_C_41e", 2)
    cb[1].btn.WidgetStyle.Hovered.OutlineSettings = nil
    C.forgetWarning("game look " .. HOST .. "|card EnemySlot_Button_1")
    warns = {}
    GL.sync(HOST, sb, "polar-night")
    ok(count("brush could not be read") == 1 and cb[1].btn.WidgetStyle.Pressed.DrawAs == 0 and frameOk(cb[2].btn.WidgetStyle.Hovered, NT.gameScreen),
        "story 41 bad brush: that card untouched with one WARN, the other styled", table.concat(warns, " | "))
    GL.restore(HOST, sb)
    -- a write that fails: one WARN, the rest of the screen still styled
    GL._reset()
    local sw, ww, cw = withCards("/Engine/Transient.CreateServer_C_41f", 1)
    cw[1].btn.WidgetStyle.Hovered = setmetatable({}, { __index = brush(0, 0), __newindex = function() error("read-only") end })
    warns = {}
    GL.sync(HOST, sw, "polar-night")
    ok(count("styling the card EnemySlot_Button_1 failed") == 1 and ww.TextBlock_8.Font.Size == NT.type.rowTitle.size, "story 41 failing write: one WARN, the rest of the screen styled", table.concat(warns, " | "))
    GL._reset()
    -- the game puts a card's style back at a hover change: the next sync writes the frame again, and the restore still gives the
    -- first-open values (the record is never made twice)
    GL._reset()
    local sk, wk, ck = withCards("/Engine/Transient.CreateServer_C_41h", 2)
    GL.sync(HOST, sk, "polar-night")
    ck[1].btn.WidgetStyle.Hovered = brush(2, 0) -- the game's hover: its own Border
    ck[2].btn.WidgetStyle.Pressed = brush(0, 0)
    GL.sync(HOST, sk, "polar-night")
    ok(frameOk(ck[1].btn.WidgetStyle.Hovered, NT.gameScreen) and frameOk(ck[2].btn.WidgetStyle.Pressed, NT.gameScreen) and frameOk(ck[2].btn.WidgetStyle.Hovered, NT.gameScreen),
        "story 41: a brush the game put back is the frame again at the next sync")
    local kOps = 0
    for _, op in ipairs(GL._R[HOST].saved) do if op.kind == "cardhover" then kOps = kOps + 1 end end
    ok(kOps == 2, "story 41: the frame written again records nothing new")
    GL.restore(HOST, sk)
    ok(same(ck[1].btn.WidgetStyle.Hovered, STOCK) and same(ck[2].btn.WidgetStyle.Pressed, STOCK), "story 41: and the restore gives the first-open values")
    GL._reset()
    -- a card that arrives after the first styling is styled at the next scan, and put back with the rest
    local sl, wl = withCards("/Engine/Transient.CreateServer_C_41g", 1)
    GL.sync(HOST, sl, "polar-night")
    local c2, b2 = card("EnemySlot_Button_Late", "EnemySlot_Button_C")
    wl.VerticalBox_202.kids[#wl.VerticalBox_202.kids + 1] = c2
    local prevScan = GL.scanEvery
    GL.scanEvery = 1
    GL.sync(HOST, sl, "polar-night")
    GL.scanEvery = prevScan
    ok(frameOk(b2.WidgetStyle.Hovered, NT.gameScreen), "story 41: a card that arrives late is styled at the next scan")
    GL.restore(HOST, sl)
    ok(same(b2.WidgetStyle.Hovered, STOCK), "story 41: and put back with the rest")
    GL._reset()
end

-- ---------------------------------------------------------------- story 46: the game's pickers as drop-downs
do
    -- pure: Items -> options
    local o1 = GL._pickerOptions({ "Easy", "Normal", "Hard" })
    ok(o1 and #o1 == 3 and o1[2] == "Normal", "story 46: the options are the picker's Items")
    ok(GL._pickerOptions({}) == nil and GL._pickerOptions(nil) == nil and GL._pickerOptions("x") == nil, "story 46: no options, or none read, is refused")
    local many = {}
    for i = 1, 65 do many[i] = "o" .. i end
    ok(GL._pickerOptions(many) == nil, "story 46: more than 64 options is refused (the arrows stay)")
    many[65] = nil
    ok(GL._pickerOptions(many) ~= nil, "story 46: 64 options are fine (the drop-down scrolls past 12)")
    ok(GL._pickerOptions({ "a", "" }) == nil and GL._pickerOptions({ "a", ("x"):rep(65) }) == nil and GL._pickerOptions({ "a", "b\nc" }) == nil
        and GL._pickerOptions({ "a", 5 }) == nil and GL._pickerOptions({ "a", "\xff" }) == nil, "story 46: an empty, long, multi-line, non-text or invalid-UTF-8 option is refused")

    -- the drive: one arrow step per index, no wrap
    local function accOf(state)
        return { index = function() return state.i end,
            next = function() if state.fail then error("boom") end state.i = state.i + 1 state.n = state.n + 1 end,
            prev = function() state.i = state.i - 1 state.n = state.n + 1 end }
    end
    local st = { i = 0, n = 0 }
    local reached, steps = GL._driveTo({}, 4, accOf(st))
    ok(reached and steps == 3 and st.i == 3, "story 46: drive: three next steps from the first to the fourth", steps)
    reached, steps = GL._driveTo({}, 2, accOf(st))
    ok(reached and steps == 2 and st.i == 1, "story 46: drive: two previous steps back to the second", steps)
    reached, steps = GL._driveTo({}, 2, accOf(st))
    ok(reached and steps == 0, "story 46: drive: already there is no step")
    st = { i = -1, n = 0 }
    reached = GL._driveTo({}, 1, accOf(st))
    ok(reached and st.i == 0, "story 46: drive: a picker with no selection takes its first option")
    -- a step that leaves the index where it was (a game refusing it) is the last call
    st = { i = 0, n = 0 }
    local stuck = accOf(st)
    stuck.next = function() st.n = st.n + 1 end
    reached, steps = GL._driveTo({}, 4, stuck)
    ok(not reached and steps == 1 and st.n == 1, "story 46: drive: a step that doesn't move the index stops it", steps)
    st = { i = 0, n = 0, fail = true }
    reached, steps = GL._driveTo({}, 3, accOf(st))
    ok(not reached and steps == 1, "story 46: drive: a raising step stops it")
    ok(GL._driveTo({}, 0, accOf({ i = 0, n = 0 })) == false and GL._driveTo({}, 99, accOf({ i = 0, n = 0 })) == false and GL._driveTo({}, "2", accOf({ i = 0, n = 0 })) == false
        and GL._driveTo({}, 1.5, accOf({ i = 0, n = 0 })) == false, "story 46: drive: an index out of 1..64 or not an integer is refused")
    st = { i = 0, n = 0 }
    local acc2 = accOf(st)
    acc2.index = function() return nil end
    ok(GL._driveTo({}, 2, acc2) == false and st.n == 0, "story 46: drive: an unreadable selection stops it before any step")

    -- the overlay on a fake screen
    local nextName = C.MSB_NEXT_FN:match(":([^:]+)$")
    local prevName = C.MSB_PREV_FN:match(":([^:]+)$")
    local ENV = { made = {}, removed = {}, sets = {}, setOpts = {}, enabled = {}, live = {}, slotSets = {} }
    local seqH = 0
    local function resetEnv()
        ENV.made, ENV.removed, ENV.sets, ENV.setOpts, ENV.enabled, ENV.live, ENV.slotSets = {}, {}, {}, {}, {}, {}, {}
        ENV.failCreate = nil
    end
    local ENV_FAKE
    ENV_FAKE = {
        create = function(spec)
            if ENV.failCreate then error("create refused") end
            seqH = seqH + 1
            local h = { id = spec.id, spec = spec, index = spec.selected, options = spec.options, n = seqH }
            ENV.made[#ENV.made + 1] = h
            return h
        end,
        get = function(h) return h.index end,
        set = function(h, i) h.index = i ENV.sets[#ENV.sets + 1] = i end,
        setOptions = function(h, opts, i) h.options, h.index = opts, i ENV.setOpts[#ENV.setOpts + 1] = { opts = opts, i = i } end,
        setEnabled = function(h, v) ENV.enabled[#ENV.enabled + 1] = v end,
        remove = function(h) ENV.removed[#ENV.removed + 1] = h.id end,
        live = function(id) return ENV.live[id] end,
        saveSlot = function() return { size = { SizeRule = 1, Value = 1 }, va = 2 } end,
        restoreSlot = function(w, v, name) ENV.slotSets[#ENV.slotSets + 1] = { w = w, v = v, name = name } end,
    }
    GL._gpEnv = ENV_FAKE
    local function pickerScreen(path, parentCls)
        local s, by = screen(path)
        local m = by.MultipleSelectBox_6
        m.itemList, m.sel, m.vis, m.enabled, m.broadcasts = { "Easy", "Normal", "Hard", "Nightmare" }, 1, 0, true, 0
        m.Items = { ForEach = function(_, f) for i, t in ipairs(m.itemList) do f(i, t) end end }
        m.GetSelectedIndex = function(self) return self.sel end
        local function step(self, d)
            local n = self.sel + d
            if n < 0 or n >= #self.itemList then return end
            self.sel = n
            self.broadcasts = self.broadcasts + 1
        end
        m[nextName] = function(self) step(self, 1) end
        m[prevName] = function(self) step(self, -1) end
        m.SetSelectedOption = function(self, i) self.sel = i end
        m.GetVisibility = function(self) return self.vis end
        m.SetVisibility = function(self, v) self.vis = v end
        m.GetIsEnabled = function(self) return self.enabled end
        local box = by.HorizontalBox_53
        if parentCls then box.cls = parentCls end
        m.GetParent = function() return box end
        return s, by, m
    end
    local function syncN(s, name, n) for _ = 1, n or 1 do GL.sync(HOST, s, name or "polar-night") end end

    -- made once, in the picker's box after the picker, with its options and selection; the picker collapsed only once it is on screen
    GL._reset() resetEnv() warns = {}
    local sP, byP, mP = pickerScreen("/Engine/Transient.CreateServer_C_46a")
    syncN(sP)
    local h = ENV.made[1]
    ok(#ENV.made == 1 and h and h.id == "gp-MultipleSelectBox_6", "story 46: one drop-down for the one picker on the screen", #ENV.made)
    ok(h and h.spec.place.host == HOST and h.spec.place.container == "HorizontalBox_53" and h.spec.place.after == "MultipleSelectBox_6",
        "story 46: placed in the picker's box, after the picker")
    ok(h and #h.options == 4 and h.options[4] == "Nightmare" and h.spec.selected == 2, "story 46: it lists the picker's options and shows its selection (Normal)")
    ok(mP.vis == 0, "story 46: the picker stays visible while its drop-down is not on screen yet")
    ENV.live[h.id] = { ok = true, name = "dropdown-widget", GetAddress = function() return 7 end }
    syncN(sP, "polar-night", 5)
    ok(mP.vis == 1, "story 46: once the drop-down is on screen the picker is collapsed (kept, not removed)", mP.vis)
    ok(#ENV.slotSets == 1 and ENV.slotSets[1].name == "HorizontalBox_53" and ENV.slotSets[1].v.size.SizeRule == 1, "story 46: the picker's slot values are copied onto the drop-down once")
    ok(#ENV.made == 1 and #ENV.removed == 0, "story 46: syncing again makes and removes nothing")

    -- a choice in the drop-down drives the real picker like arrow clicks
    h.spec.onChange(h, 4, "Nightmare")
    ok(mP.sel == 3 and mP.broadcasts == 2, "story 46: a choice two options on is two next-arrow steps (the game's handler runs each time)", mP.sel .. "/" .. mP.broadcasts)
    h.spec.onChange(h, 1, "Easy")
    ok(mP.sel == 0 and mP.broadcasts == 5, "story 46: a choice back to the first is three previous-arrow steps", mP.sel .. "/" .. mP.broadcasts)
    h.index = 1
    syncN(sP, "polar-night", 5)
    ok(#ENV.sets == 0, "story 46: the drop-down and picker agree: nothing is set back")

    -- a change the game made (a preset load) shows in the drop-down; options the game or a mod added follow
    mP.sel = 2
    syncN(sP, "polar-night", 5)
    ok(#ENV.sets == 1 and ENV.sets[1] == 3 and h.index == 3, "story 46: a selection the game changed shows in the drop-down", h.index)
    mP.itemList[#mP.itemList + 1] = "Bunker"
    syncN(sP, "polar-night", 5)
    ok(#ENV.setOpts == 1 and #ENV.setOpts[1].opts == 5 and ENV.setOpts[1].opts[5] == "Bunker" and ENV.setOpts[1].i == 3, "story 46: a map mod added to the picker's Items joins the drop-down", #ENV.setOpts)
    ok(#ENV.made == 1, "story 46: still one drop-down")
    mP.enabled = false
    syncN(sP, "polar-night", 5)
    ok(#ENV.enabled == 1 and ENV.enabled[1] == false, "story 46: a picker the game disabled disables its drop-down")

    -- a choice after the record went does nothing to a picker
    local stale = h.spec.onChange
    -- the restore: the drop-down removed, the picker visible again
    GL.restore(HOST, sP)
    ok(#ENV.removed == 1 and ENV.removed[1] == "gp-MultipleSelectBox_6", "story 46: the restore removes the drop-down")
    ok(mP.vis == 0, "story 46: and shows the picker again")
    local selBefore = mP.sel
    stale(h, 1, "Easy")
    ok(mP.sel == selBefore, "story 46: a late choice from a removed drop-down does not touch the picker")

    -- a theme switch on the open screen: the drop-down goes, the arrows are back
    GL._reset() resetEnv()
    local sQ, byQ, mQ = pickerScreen("/Engine/Transient.CreateServer_C_46b")
    syncN(sQ)
    ENV.live["gp-MultipleSelectBox_6"] = { ok = true, GetAddress = function() return 8 end }
    syncN(sQ, "polar-night", 5)
    ok(mQ.vis == 1, "story 46: (switch) collapsed under polar-night")
    syncN(sQ, "nightmare")
    ok(mQ.vis == 0 and #ENV.removed == 1, "story 46: switching to nightmare removes the drop-down and shows the picker", mQ.vis .. "/" .. #ENV.removed)
    syncN(sQ, "nightmare", 6)
    ok(#ENV.made == 1, "story 46: nightmare makes no drop-down")
    syncN(sQ, "polar-night")
    ok(#ENV.made == 2, "story 46: and back to polar-night makes it again")
    -- a new open of the screen: the old record's drop-down goes
    GL._reset() resetEnv()
    local sR = pickerScreen("/Engine/Transient.CreateServer_C_46c")
    syncN(sR)
    local sR2, _, mR2 = pickerScreen("/Engine/Transient.CreateServer_C_46d")
    syncN(sR2)
    ok(#ENV.removed == 1 and #ENV.made == 2, "story 46: a screen that was replaced loses its old drop-down, the new one gets its own", #ENV.removed .. "/" .. #ENV.made)

    -- a picker the drop-down can't be made for keeps its arrows, with one WARN
    GL._reset() resetEnv() warns = {}
    local sS, _, mS = pickerScreen("/Engine/Transient.CreateServer_C_46e", "Overlay")
    syncN(sS, "polar-night", 11)
    local n = 0
    for _, m in ipairs(warns) do if m:find("keeps its arrows", 1, true) then n = n + 1 end end
    ok(#ENV.made == 0 and mS.vis == 0 and n == 1, "story 46: a picker whose parent is no box keeps its arrows, one WARN", #ENV.made .. "/" .. n .. " " .. table.concat(warns, " | "))
    GL._reset() resetEnv() warns = {}
    local sT, _, mT = pickerScreen("/Engine/Transient.CreateServer_C_46f")
    mT.itemList = {}
    syncN(sT, "polar-night", 6)
    ok(#ENV.made == 0 and mT.vis == 0, "story 46: a picker with no options yet has no drop-down yet")
    mT.itemList = { "A", "B" }
    syncN(sT, "polar-night", 5)
    ok(#ENV.made == 1, "story 46: it gets one once its options are there")
    GL._reset() resetEnv() warns = {}
    ENV.failCreate = true
    C.forgetWarning("game look gp " .. HOST .. "|MultipleSelectBox_6")
    local sU, _, mU = pickerScreen("/Engine/Transient.CreateServer_C_46g")
    syncN(sU, "polar-night", 11)
    n = 0
    for _, m in ipairs(warns) do if m:find("keeps its arrows", 1, true) then n = n + 1 end end
    ok(mU.vis == 0 and n == 1, "story 46: a refused create keeps the arrows, one WARN, not retried every sync", n)
    GL._reset() resetEnv()
    -- the real environment's mark flags the element (no game needed)
    do
        GL._gpEnv = nil
        local okE, realEnv = pcall(GL._gpEnvReal)
        C.els["gp-marktest"] = { id = "gp-marktest" }
        if okE and realEnv then realEnv.mark("gp-marktest") end
        ok(okE and C.els["gp-marktest"].gamePicker == true, "story 46: the real environment's mark sets el.gamePicker", okE and "" or realEnv)
        C.els["gp-marktest"] = nil
        GL._gpEnv = false
    end
    -- a picker given up on is tried again after GP_RETRY passes
    GL._reset() resetEnv() warns = {}
    GL._gpEnv = ENV_FAKE
    ENV.failCreate = true
    C.forgetWarning("game look gp " .. HOST .. "|MultipleSelectBox_6")
    local sW = pickerScreen("/Engine/Transient.CreateServer_C_46i")
    syncN(sW, "polar-night", 11)
    ok(#ENV.made == 0, "story 46: a refused create makes nothing")
    ENV.failCreate = nil
    syncN(sW, "polar-night", 100)
    ok(#ENV.made == 1, "story 46: and the picker is tried again later, once the create works", #ENV.made)
    GL._reset() resetEnv()
    -- the overlay off (every other test): nothing made
    GL._gpEnv = false
    local sV = pickerScreen("/Engine/Transient.CreateServer_C_46h")
    syncN(sV)
    ok(#ENV.made == 0, "story 46: with the overlay off nothing is made")
    GL._reset()
end

-- ---------------------------------------------------------------- release 15 polish story 8: the Journal's paper inks and Hide minimap
do
    local NTJ, NMJ = TH.themes["polar-night"], TH.themes.nightmare
    local function near(a, b) return a ~= nil and b ~= nil and math.abs(a - b) < 1e-6 end
    local function count(pat) local n = 0 for _, m in ipairs(warns) do if m:find(pat, 1, true) then n = n + 1 end end return n end
    local function brush(draw, r)
        return { DrawAs = draw, TintColor = { SpecifiedColor = { R = r, G = 0.06, B = 0.07, A = 1 }, ColorUseRule = 0 },
            OutlineSettings = { Color = { SpecifiedColor = { R = 0, G = 0, B = 0, A = 0 }, ColorUseRule = 0 }, Width = 0,
                RoundingType = 1, CornerRadii = { X = 0, Y = 0, Z = 0, W = 0 } } }
    end
    local calls = {}
    local BCDO = { ok = true }
    function BCDO.StyleFlat(_, btn, ...)
        btn.flat = { ... }
        for _, st in ipairs({ "Normal", "Hovered", "Pressed", "Disabled" }) do btn.WidgetStyle[st].DrawAs = 4 btn.WidgetStyle[st].OutlineSettings.Width = 1 end
        btn.WidgetStyle.PressedPadding.Top = 99
        calls[#calls + 1] = "flat"
    end
    function BCDO.LabelUsesForeground(_, lb) lb.ColorAndOpacity = { SpecifiedColor = { R = 1, G = 1, B = 1, A = 1 }, ColorUseRule = 1 } lb.fg = true end
    OBJ[C.BUTTON_PKG .. ".Default__" .. C.BUTTON_SHORT] = BCDO
    local function journalWith(path, withButton)
        local kids = {}
        for _, t in ipairs(C.JOURNAL_LOOK.texts) do kids[#kids + 1] = TB(t[1], "SemiBold", 19, 0.1) end
        local mroot = W("CanvasPanel_0", "CanvasPanel", kids)
        local label = TB("TextBlock_2147476208", "SemiBold", 16, 0.88)
        local btn = W("Button_2147476209", "Button", { label }, { WidgetStyle = { Normal = brush(3, 0.038), Hovered = brush(3, 0.095), Pressed = brush(3, 0.023),
            Disabled = brush(0, 1), NormalPadding = { Left = 10, Top = 3, Right = 10, Bottom = 3 }, PressedPadding = { Left = 10, Top = 4, Right = 10, Bottom = 2 } } })
        local mw = W("MapWidget", "MapWidget_C", {}, { WidgetTree = { RootWidget = mroot } })
        if withButton then mw.FieldMinimapButton = btn end
        local root = W("CanvasPanel_9", "CanvasPanel", { W("WidgetSwitcher_0", "WidgetSwitcher", { mw }) })
        local s = { ok = true, WidgetTree = { RootWidget = root }, GetFullName = function() return "Journal_C " .. path end }
        local by = {}
        local function index(w) by[w.name] = w for _, c in ipairs(w.kids) do index(c) end end
        index(root) index(mroot)
        return s, by, btn, label
    end
    ok(C.JOURNAL_LOOK.nativeButtons[1] == "FieldMinimapButton", "story 8 host table: Hide minimap named as a native button of the inner widget")
    for _, t in ipairs(C.JOURNAL_LOOK.texts) do
        -- TextBlock_9 is AMMO, drawn on the dark ammo panel: no paper ink
        local want = t[2] == "tab" and "ink" or "quiet"
        if t[1] == "TextBlock_9" then want = nil end
        ok(t[3] == want, "story 8 host table: " .. t[1] .. " takes " .. tostring(want) .. " as its paper ink")
    end
    ok(NTJ.gameScreen.paper and NMJ.gameScreen.paper and NTJ.color["paper-ink"].r < NTJ.color["paper-ink-quiet"].r, "story 8 theme: both themes hold the paper-ink and paper-ink-quiet roles, quiet the lighter")
    for _, role in ipairs({ "paper-ink", "paper-ink-quiet" }) do
        ok(TH.contrast(NTJ.color[role], TH.paper.lightest) >= 4.5 and TH.contrast(NTJ.color[role], TH.paper.worn) >= 4.5, "story 8 theme: " .. role .. " reaches 4.5:1 on the lightest and on worn paper")
    end
    GL._reset()
    local sj, wj, btn, label = journalWith("/Engine/Transient.Journal_C_8a", true)
    warns = {}
    local rj = GL.sync("journal", sj, "polar-night", true)
    ok(near(wj.TextBlock_2.ColorAndOpacity.SpecifiedColor.R, NTJ.gameScreen.paper.ink.r) and wj.TextBlock_2.Font.Size == NTJ.type.tab.size,
        "story 8 journal: a title takes paper-ink at the tab role's size")
    ok(near(wj.TextBlock_9.ColorAndOpacity.SpecifiedColor.R, NTJ.type.tab.color.r) and wj.TextBlock_9.Font.Size == NTJ.type.tab.size,
        "story 8 journal: the AMMO heading (on the dark ammo panel) keeps the screen role's light ink")
    ok(near(wj.TextBlock_86.ColorAndOpacity.SpecifiedColor.R, NTJ.gameScreen.paper.quiet.r) and wj.TextBlock_86.Font.Size == NTJ.type.meta.size,
        "story 8 journal: a meta line (DAY 0) takes paper-ink-quiet at the meta role's size")
    ok(btn.flat ~= nil and #btn.flat == #TH.flatArgs(NTJ.buttonStyle.standard, false) and near(btn.flat[1], NTJ.buttonStyle.standard.normal.face.r) and label.fg == true,
        "story 8 journal: Hide minimap is drawn as C9 (StyleFlat with the standard button's states, its label on the foreground)")
    ok(btn.WidgetStyle.Normal.DrawAs == 4 and label.Font.Size == 16, "story 8 journal: its own size and font stay the game's")
    ok(btn.WidgetStyle.PressedPadding.Top == 4 and btn.WidgetStyle.PressedPadding.Bottom == 2 and btn.WidgetStyle.NormalPadding.Left == 10,
        "story 8 journal: the game's paddings are written back after StyleFlat (its pressed shift is not kept)")
    local nops = 0
    for _, op in ipairs(rj.saved) do if op.kind == "nbutton" then nops = nops + 1 end end
    ok(nops == 1 and rj.refs["MapWidget/FieldMinimapButton"] ~= nil and #calls == 1, "story 8 journal: one recorded op for the button, styled once", nops)
    GL.sync("journal", sj, "polar-night", true)
    ok(#calls == 1, "story 8 journal: syncing again styles nothing twice")
    GL.sync("journal", sj, "nightmare", true)
    local b = btn.WidgetStyle
    ok(b.Normal.DrawAs == 3 and b.Hovered.DrawAs == 3 and b.Disabled.DrawAs == 0 and near(b.Normal.TintColor.SpecifiedColor.R, 0.038) and near(b.Pressed.TintColor.SpecifiedColor.R, 0.023)
        and b.Normal.OutlineSettings.Width == 0 and b.PressedPadding.Top == 4 and b.PressedPadding.Bottom == 2 and b.NormalPadding.Left == 10,
        "story 8 journal: a theme change puts Hide minimap's brushes and paddings back from the record")
    ok(label.ColorAndOpacity.ColorUseRule == 0 and near(label.ColorAndOpacity.SpecifiedColor.R, 0.88) and near(wj.TextBlock_2.ColorAndOpacity.SpecifiedColor.R, 0.1) and wj.TextBlock_2.Font.Size == 19,
        "story 8 journal: its label colour and the paper texts back too")
    ok(count("game look") == 0, "story 8 journal: no WARN", table.concat(warns, " | "))
    -- the screen's close (GL.restore) puts everything back too, and a button the game makes a few syncs late is styled when it appears
    GL._reset()
    local sl, wl, btnL, labelL = journalWith("/Engine/Transient.Journal_C_8d", true)
    local mwL = wl.MapWidget
    mwL.FieldMinimapButton = nil
    GL.sync("journal", sl, "polar-night", true)
    GL.sync("journal", sl, "polar-night", true)
    ok(btnL.flat == nil, "story 8 journal: no button yet, nothing styled")
    mwL.FieldMinimapButton = btnL
    GL.sync("journal", sl, "polar-night", true)
    ok(btnL.flat ~= nil and labelL.fg == true, "story 8 journal: a button the game makes some syncs late is styled when it appears")
    GL.restore("journal", sl)
    ok(btnL.WidgetStyle.Normal.DrawAs == 3 and near(btnL.WidgetStyle.Hovered.TintColor.SpecifiedColor.R, 0.095) and btnL.WidgetStyle.PressedPadding.Top == 4
        and labelL.ColorAndOpacity.ColorUseRule == 0 and GL._R.journal == nil, "story 8 journal: the screen's restore puts the button and its label back and drops the record")
    -- nightmare from the start: nothing is styled
    GL._reset()
    local sn, _, btn2 = journalWith("/Engine/Transient.Journal_C_8b", true)
    GL.sync("journal", sn, "nightmare", true)
    ok(btn2.flat == nil and #GL._R.journal.saved == 0, "story 8 journal: nightmare changes nothing")
    -- a map with no minimap button (a kit map): the texts are styled, no WARN, no op, no error
    GL._reset()
    local sk, wk = journalWith("/Engine/Transient.Journal_C_8c", false)
    warns = {}
    local rk = GL.sync("journal", sk, "polar-night", true)
    local kops = 0
    for _, op in ipairs(rk.saved) do if op.kind == "nbutton" then kops = kops + 1 end end
    ok(kops == 0 and near(wk.TextBlock_2.ColorAndOpacity.SpecifiedColor.R, NTJ.gameScreen.paper.ink.r) and count("game look") == 0, "story 8 journal: no Hide minimap button, the texts are styled and nothing warned", table.concat(warns, " | "))
    GL._reset()
end

-- ---------------------------------------------------------------- design language ticket 46: the game's check boxes
do
    local BCDO_PATH = C.BUTTON_PKG .. ".Default__" .. C.BUTTON_SHORT
    local BCDO = { ok = true }
    function BCDO.StyleFlat(_, btn, ...) btn.flat = { ... } end
    function BCDO.CopyButtonStyle() end
    function BCDO.LabelUsesForeground() end
    function BCDO.StyleCheckBox(_, box, off, on, ...) box.styled = { off = off, on = on, c = { ... } } end
    function BCDO.CopyCheckBoxStyle(_, from, to) to.styled = nil to.copiedFrom = from end
    local prev = OBJ[BCDO_PATH]
    OBJ[BCDO_PATH] = BCDO
    local A = require("nucleus.ui.assets")
    local ARCH = { ok = true, name = "arch_CheckBox" }
    local ARCH_PATH = C.CREATESERVER_CLASS .. ":WidgetTree.CheckBox"
    local n = 0
    local function boxScreen()
        n = n + 1
        local s, by = screen("/Engine/Transient.CreateServer_C_46" .. n)
        local box = W("CheckBox", "CheckBox")
        local row = W("Overlay_9", "Overlay", { TB("TextBlock_5", "Medium", 22, 0.82), IMG("Image", 0.72), box })
        by.VerticalBox_202.kids[#by.VerticalBox_202.kids + 1] = row
        return s, box
    end
    local function count(pat) local k = 0 for _, m in ipairs(warns) do if m:find(pat, 1, true) then k = k + 1 end end return k end
    local function same(a, i, col) return math.abs(a[i] - col.r) < 1e-6 and math.abs(a[i + 1] - col.g) < 1e-6 and math.abs(a[i + 2] - col.b) < 1e-6 and math.abs(a[i + 3] - col.a) < 1e-6 end
    local col = TH.themes["polar-night"].color

    OBJ[ARCH_PATH] = ARCH
    GL._reset() A._reset() warns = {}
    local s, box = boxScreen()
    GL.sync(HOST, s, "polar-night")
    local st = box.styled
    ok(st and st.off.name == "T_CheckboxOff" and st.on.name == "T_CheckboxOn", "ticket 46: a game check box takes core's checkbox-off and checkbox-on icons", table.concat(warns, " | "))
    ok(st and #st.c == 12 and same(st.c, 1, col["control-frame"]) and same(st.c, 5, col.accent) and same(st.c, 9, col.accent),
        "ticket 46: unticked control-frame; hovered, pressed and ticked the accent")
    GL.sync(HOST, s, "nightmare")
    ok(box.styled == nil and box.copiedFrom == ARCH, "ticket 46: Nightmare puts the archetype's style back")
    GL.sync(HOST, s, "polar-night")
    ok(box.styled ~= nil, "ticket 46: Polar Night again styles it again")
    OBJ[ARCH_PATH] = nil
    C.forgetWarning("game look restore " .. HOST .. "|CheckBox#checkbox")
    warns = {}
    GL.restore(HOST, s)
    ok(count("putting 'CheckBox#checkbox' back failed") == 1, "ticket 46: the archetype gone at the restore: one WARN", table.concat(warns, " | "))

    -- no archetype at styling: left alone
    GL._reset() warns = {}
    C.forgetWarning("game look archetype " .. HOST .. "|CheckBox")
    local s2, box2 = boxScreen()
    local r2 = GL.sync(HOST, s2, "polar-night")
    ok(box2.styled == nil and r2.savedKey["CheckBox#checkbox"] == nil and count("'CheckBox' has no archetype") == 1, "ticket 46: no archetype: the game's box stays, one WARN")
    GL.restore(HOST, s2)
    OBJ[ARCH_PATH] = ARCH

    -- a stale pak (no StyleCheckBox): one WARN, nothing recorded, the rest of the screen styled
    local styleFn = BCDO.StyleCheckBox
    BCDO.StyleCheckBox = nil
    GL._reset() warns = {}
    C.forgetWarning("game look " .. HOST .. "|styling the game's check boxes")
    local s3, box3 = boxScreen()
    local r3
    local okS = pcall(function() r3 = GL.sync(HOST, s3, "polar-night") GL.sync(HOST, s3, "polar-night") end)
    ok(okS and r3 and r3.savedKey["CheckBox#checkbox"] == nil and box3.styled == nil and count("styling the game's check boxes failed") == 1 and #r3.saved > 0,
        "ticket 46: a pak without StyleCheckBox: one WARN, the game's box stays, the tick goes on", table.concat(warns, " | "))
    warns = {}
    GL.restore(HOST, s3)
    ok(count("CheckBox#checkbox") == 0, "ticket 46: nothing to put back for it")
    BCDO.StyleCheckBox = styleFn

    -- an icon that can't be loaded: one WARN, the game's box stays
    local fake = FONTS.T_CheckboxOff
    FONTS.T_CheckboxOff = { ok = false }
    GL._reset() A._reset() warns = {}
    C.forgetWarning("asset:tex:checkbox-off")
    local s4, box4 = boxScreen()
    local r4 = GL.sync(HOST, s4, "polar-night")
    ok(box4.styled == nil and r4.savedKey["CheckBox#checkbox"] == nil and count("could not be loaded") == 1, "ticket 46: no icon: the game's box stays, one WARN", table.concat(warns, " | "))
    GL.restore(HOST, s4)
    FONTS.T_CheckboxOff = fake
    OBJ[BCDO_PATH] = prev
    GL._reset() A._reset()
end

print(string.format("game_look_test: %d passed, %d failed", pass, failN))
os.exit(failN == 0 and 0 or 1)
