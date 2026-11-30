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
local function pressedColor(el)
    local got
    B._pressedColor(el, { SetPressedColor = function(_, use, r, g, b, a) if use then got = { r = r, g = g, b = b, a = a } end end })
    return got
end
-- the content colour WBP_<Core>Button draws in each state (story 29's rule)
local function content(el, state, n, h)
    if state == "normal" then return n end
    if state == "hovered" then return h end
    return pressedColor(el) or h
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
                    check(th, what, content(el, state, n, h), face)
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
        end
    end
end

-- The rule itself, where it bit (story 29): nucleus's ticked box on its hover face. Drawn in the normal colour (the
-- accent, which SetContentColors drew while hovered before the fix) it is invisible; in the hover colour it reads.
do
    local th = theme.themes.nucleus
    local el = element("nucleus", "checkbox", { checked = true, icon = th.checkboxOn })
    local _, n, h = B._ownColors(el)
    local _, fh = B._faceColors(el)
    local under = over(fh, ground(th))
    ok(theme.contrast(over(n, under), under) < 1.5, "nucleus: the tick in its normal colour on the hover face is invisible (the bug)")
    ok(theme.contrast(over(h, under), under) >= MIN, "nucleus: the tick in its hover colour on the hover face reads")
end

print(string.format("contrast_test: %d passed, %d failed", pass, failN))
if failN > 0 then os.exit(1) end
