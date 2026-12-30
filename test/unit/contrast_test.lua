-- Unit tests for UI design system story 29: content is chosen against the face it is drawn on. For every state of a
-- checkbox (ticked / unticked x normal / hovered / pressed x chipped / not x dimmed / not), a labelled plain button and
-- a flat (StyleFlat) button, in both themes, the content colour (its label or icon) reaches at least 3:1 on the face
-- under it, composited over the theme's panel. The content follows WBP_<Core>Button's rule (CoreGenCommandlet.cpp):
-- NormalTextColor unless the pointer is on the button or FocusLook is on (then HoverTextColor), and while pressed the
-- PressedTextColor when SetPressedColor gave one (a checkbox), else the hover colour (a mouse press is hovered). The
-- colours come from core's own rules (button.lua B._ownColors, B._pressedColor, B._faceColors, theme.lua), never from a
-- copy here. The in-game proof is Mod Manager's screen scenario (CBHOVER / CBAWAY).
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/contrast_test.lua  (here: MiKTeX's texlua)
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.52.1", floor = "0.1.0" } end
table.insert(package.searchers, 2, function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local f = io.open(path, "r")
    if not f then return "\n\tno file " .. path end
    f:close()
    return assert(loadfile(path)), path
end)
-- the UE4SS globals the modules touch while loading
function NotifyOnNewObject() end
function RegisterHook() return 1, 1 end
function RegisterLoadMapPostHook() end
function StaticFindObject() return { IsValid = function() return false end } end
function FindAllOf() return {} end
function LoopInGameThreadWithDelay() return 1 end
function FName(s) return s end
function FText(s) return { s = s } end
ModRef = { GetSharedVariable = function() return nil end, SetSharedVariable = function() end }

local C = require("nucleus.ui.common")
local X = require("nucleus.ui.text")
local B = require("nucleus.ui.button")
require("nucleus.ui.checkbox")
local theme = require("nucleus.ui.theme")

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local L = { debugEnabled = false }
function L.info() end
function L.debug() end
function L.warn() end
function L.error() end
C.bind{ mod = "TestMod", log = L, ref = function() return 1 end, deref = function() return nil end, free = function() end, micros = function() return 0 end }

local MIN = 3.0
-- a over b (linear colours; the result opaque when b is)
local function over(a, b)
    local aa = a.a or 1
    return { r = a.r * aa + b.r * (1 - aa), g = a.g * aa + b.g * (1 - aa), b = a.b * aa + b.b * (1 - aa), a = 1 }
end
local BLACK = { r = 0, g = 0, b = 0, a = 1 }
-- the colour under a control: the theme's panel (the window's card) over the black backdrop
local function ground(th) return over(th.color.panel, BLACK) end
local function check(th, what, content, face)
    local under = over(face, ground(th))
    local ratio = theme.contrast(over(content, under), under)
    ok(ratio >= MIN, string.format("%s: %s", th.name, what), string.format("%.2f:1 (at least %.1f:1 wanted)", ratio, MIN))
    return ratio
end

-- an element as core builds it (checkbox.lua K.create / button.lua B.create), in theme name
local function element(name, kind, fields, style)
    local s = X.resolveStyle(style, "button")
    s.theme = name
    X._respaceStyle(theme.themes[name], s)
    local el = { kind = kind, id = kind, label = "", style = s, enabled = true, dimmed = false }
    for k, v in pairs(fields or {}) do el[k] = v end
    return el
end
-- the PressedTextColor B._pressedColor gives the widget (nil: none, the press keeps the hover colour)
local function pressedColor(el, chipped)
    local got
    B._pressedColor(el, { SetPressedColor = function(_, use, r, g, b, a) if use then got = { r = r, g = g, b = b, a = a } end end }, chipped)
    return got
end
-- the content colour WBP_<Core>Button draws in each state (story 29's rule)
-- chipped (a flat checkbox, B._chip): the icon sits on IconBack, so it keeps its normal colour hovered and pressed
local function content(el, state, n, h, chipped)
    if state == "normal" then return n end
    if chipped then n, h = n, n end
    if state == "hovered" then return h end
    return pressedColor(el, chipped) or h
end
local STATES = { "normal", "hovered", "pressed" }

for _, name in ipairs(theme.names) do
    local th = theme.themes[name]
    -- ---------------------------------------------------------------- checkboxes
    for _, checked in ipairs({ true, false }) do
        for _, dimmed in ipairs({ false, true }) do
            for _, chipped in ipairs({ false, true }) do
                local el = element(name, "checkbox", { checked = checked, dimmed = dimmed, icon = th.checkboxOn })
                local _, n, h = B._ownColors(el)
                local fn, fh, fp = B._faceColors(el)
                local faces = { normal = fn, hovered = fh, pressed = fp }
                for _, state in ipairs(STATES) do
                    -- chipped: B._chip shows IconBack (focusChipBack, filling the icon's box) behind the icon, the chip
                    -- around it; the content keeps the checkbox's own colours (core story 42)
                    local face = chipped and th.focusChipBack or faces[state]
                    local what = string.format("checkbox %s, %s, %s%s", checked and "ticked" or "unticked", state,
                        chipped and "chipped" or "not chipped", dimmed and ", dimmed" or "")
                    check(th, what, content(el, state, n, h, chipped and th.flat), face)
                end
            end
        end
    end
    -- ---------------------------------------------------------------- a labelled plain button (its own background)
    for _, dimmed in ipairs({ false, true }) do
        local el = element(name, "button", { label = "OK", dimmed = dimmed }, { background = "dim" })
        ok(not B._flatStyled(el), name .. ": a plain button isn't drawn by StyleFlat")
        local _, n, h = B._ownColors(el)
        local fn, fh, fp = B._faceColors(el)
        local faces = { normal = fn, hovered = fh, pressed = fp }
        for _, state in ipairs(STATES) do
            check(th, string.format("plain button, %s%s", state, dimmed and ", dimmed" or ""), content(el, state, n, h), faces[state])
        end
    end
    -- ---------------------------------------------------------------- a flat (StyleFlat) button, both variants
    if th.controlFrames then
        local el = element(name, "button", { label = "OK" })
        ok(B._flatStyled(el), name .. ": a theme-face labelled button is drawn by StyleFlat")
        for variant, bs in pairs(th.buttonStyle) do
            for _, state in ipairs({ "normal", "hover", "pressed", "focused" }) do
                check(th, string.format("flat %s button, %s", variant, state), bs[state].label, bs[state].face)
            end
            -- design language story 49: what Slate draws of a disabled label (the foreground StyleFlat gets, at 0.45 of
            -- its alpha over the face, in sRGB) is the label's token and reaches 3:1
            local function enc(v) return v <= 0.0031308 and v * 12.92 or 1.055 * v ^ (1 / 2.4) - 0.055 end
            local function dec(v) return v <= 0.04045 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
            local args, face, want = theme.flatArgs(bs, false), bs.disabled.face, bs.disabled.label
            local at = 3 * 13 + 9 -- the fourth state's foreground: after its face, outline and width
            local drawn, off = { a = 1 }, 0
            for i, k in ipairs({ "r", "g", "b" }) do
                drawn[k] = dec(enc(face[k]) + 0.45 * (enc(args[at + i]) - enc(face[k])))
                off = math.max(off, math.abs(enc(drawn[k]) - enc(want[k])))
            end
            ok(off < 0.005, string.format("%s: flat %s button, disabled: drawn as the label token", name, variant), off)
            local r = theme.contrast(drawn, face)
            ok(r >= MIN, string.format("%s: flat %s button, disabled: drawn label on its face", name, variant), string.format("%.2f:1", r))
        end
    end
end

-- The rule itself, where it bit (story 29): polar-night's ticked box on its hover face. Drawn in the normal colour (the
-- accent, which SetContentColors drew while hovered before the fix) it is invisible; in the hover colour it reads.
do
    local th = theme.themes["polar-night"]
    local el = element("polar-night", "checkbox", { checked = true, icon = th.checkboxOn })
    local _, n, h = B._ownColors(el)
    local _, fh = B._faceColors(el)
    local under = over(fh, ground(th))
    ok(theme.contrast(over(n, under), under) < 1.5, "polar-night: the tick in its normal colour on the hover face is invisible (the bug)")
    ok(theme.contrast(over(h, under), under) >= MIN, "polar-night: the tick in its hover colour on the hover face reads")
end

-- design language v1 CAP-2: Polar Night's cyan accent, its ink and the control-frame role
do
    local th = theme.themes["polar-night"]
    local c = th.color
    local function atLeast(what, a, b, min)
        local r = theme.contrast(a, b)
        ok(r >= min, what, string.format("%.2f:1 (at least %.1f:1 wanted)", r, min))
    end
    -- the accent (focus, ticks, current tab, frames) reads 3:1 on every face it sits on
    for _, face in ipairs({ "panel", "surface", "plate", "rowFocus", "sunken" }) do
        atLeast("polar-night: the cyan accent on " .. face, c.accent, c[face], 3.0)
    end
    atLeast("polar-night: accent-ink on the accent (text 4.5:1)", c.accentInk, c.accent, 4.5)
    -- an input's frame: control-frame on the faces it is drawn on is 3:1 or more ...
    atLeast("polar-night: control-frame on panel", c["control-frame"], c.panel, 3.0)
    atLeast("polar-night: control-frame on surface", c["control-frame"], c.surface, 3.0)
    -- ... but only 2.54:1 on plate and the focused row band, where the frame is drawn in strong instead
    ok(theme.contrast(c["control-frame"], c.plate) < 3.0, "polar-night: control-frame on plate is under 3:1 (the reason for the strong frame there)")
    for _, face in ipairs({ "plate", "rowFocus" }) do
        atLeast("polar-night: an input's strong frame on " .. face, c.strong, c[face], 3.0)
    end
    local ob = th.textboxStyle.frameOnBand.outline
    ok(math.abs(ob.r - c.strong.r) < 1e-6 and math.abs(ob.g - c.strong.g) < 1e-6 and math.abs(ob.b - c.strong.b) < 1e-6, "polar-night: the text box's frame on a plate or the focus band is strong")
    local fr = th.textboxStyle.frame.outline
    ok(math.abs(fr.r - c["control-frame"].r) < 1e-6 and th.buttonStyle.standard.normal.outline.r == fr.r, "polar-night: the text box and standard button frames are control-frame")
    -- design language ticket 56: an unticked check box's frame (its icon tint) reads 3:1 on every face it sits on
    local off = th.checkboxTints.off
    ok(off.r == c.dim.r and off.g == c.dim.g and off.b == c.dim.b and off.a == c.dim.a, "polar-night: an unticked box is drawn in `dim`")
    for _, face in ipairs({ "panel", "surface", "plate", "rowFocus" }) do
        atLeast("polar-night: the unticked box on " .. face, off, c[face], 3.0)
    end
    -- the error banner stays red
    local e = c.banner.error
    ok(e.border.r > e.border.g and e.border.r > e.border.b and e.ink.r > e.ink.b, "polar-night: the error banner is still red")
end


-- design language story 2 (CAP-16): text on a fixed zone's face (the tab bar's and the footer's) reads 4.5:1 in both themes;
-- Nightmare's face is a translucent white 0.08 over the worn panel, Polar Night's is sunken
do
    for _, name in ipairs({ "nightmare", "polar-night" }) do
        local th = theme.themes[name]
        local under = over(th.color.zone, ground(th))
        local texts = { ["help line"] = th.help.font.color, ["idle tab"] = th.type.tab.color, ["key hint"] = th.hints.ink,
            ["selected tab"] = th.type.tab.selected, ["hovered tab"] = th.type.tab.hot, ["body text"] = th.color.text }
        for what, ink in pairs(texts) do
            local r = theme.contrast(over(ink, under), under)
            ok(r >= 4.5, name .. ": " .. what .. " on the zone face (text 4.5:1)", string.format("%.2f:1", r))
        end
    end
end

-- design language story 47 (DESIGN C36): the help line's body is the theme's `text` colour, 4.5:1 on the panel
for name, th in pairs(theme.themes) do
    local ink, want = th.help.font.color, th.color.text
    ok(ink.r == want.r and ink.g == want.g and ink.b == want.b and ink.a == want.a, name .. ": the help line is drawn in `text`")
    local r = theme.contrast(over(ink, ground(th)), ground(th))
    ok(r >= 4.5, name .. ": the help line on the panel (text 4.5:1)", string.format("%.2f:1", r))
end

print(string.format("contrast_test: %d passed, %d failed", pass, failN))
if failN > 0 then os.exit(1) end
