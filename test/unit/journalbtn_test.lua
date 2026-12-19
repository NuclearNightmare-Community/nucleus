-- Unit tests for release 15 polish story 5 (CAP-3): the Journal button look (ui/journalbtn.lua), outside the game.
-- A fake Journal holds MapWidget.FieldMinimapButton as the game builds it (V8.3.8: Image brushes with slate tints, padding
-- 10 / 3, a TextBlock in Alumni Sans SemiBold 16). Checked: a good reading becomes the snapshot (every value copied),
-- JB.get falls back to theme.journalButton before any reading and after a bad one (a missing button, a box brush, a tint
-- out of range, NaN, an unknown font name, no label), the fallback is a copy (callers can't change the theme), JB.sig
-- tells two readings apart, JB.wants picks only labelled, auto-faced, undimmed, unselected buttons on the Journal, and
-- the opened watcher reads, warns once per problem and redraws the Journal's buttons only when the look changed.
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/journalbtn_test.lua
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
function StaticFindObject() return { IsValid = function() return false end } end
function FindAllOf() return {} end
function LoopInGameThreadWithDelay() return 1 end
function FName(s) return s end
local SHARED = {}
ModRef = { GetSharedVariable = function(_, k) return SHARED[k] end, SetSharedVariable = function(_, k, v) SHARED[k] = v end }

local TH = require("nucleus.ui.theme")
local C = require("nucleus.ui.common")
local J = require("nucleus.ui.journal")

-- the opened watcher is captured from the journal module
local watchers = {}
J._watch = function(fn) watchers[#watchers + 1] = fn return #watchers end
local JB = require("nucleus.ui.journalbtn")

C.valid = function(o) return type(o) == "table" and o.IsValid ~= nil and o:IsValid() == true end -- table fakes
local warns = {}
C.warnOnce = function(key, fmt, ...) warns[#warns + 1] = key end

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end

-- ---------------------------------------------------------------- fake game objects
local function live(o) o.IsValid = function() return true end return o end
local function col(r, g, b, a) return { R = r, G = g, B = b, A = a } end
local function brush(draw, c) return { DrawAs = draw, TintColor = { SpecifiedColor = c } } end
local function good(over)
    over = over or {}
    local text = live({ ColorAndOpacity = { SpecifiedColor = over.label or col(0.9, 0.88, 0.79, 1) },
        Font = { Size = over.size or 16, FontObject = { GetFName = function() return { ToString = function() return over.font or "AlumniSans-SemiBold_Font" end } end } },
        GetClass = function() return { GetFName = function() return { ToString = function() return "TextBlock" end } end } end,
        GetChildrenCount = function() return 0 end })
    if not over.noSlot then text.Slot = { Padding = { Left = 4, Top = 2, Right = 4, Bottom = 2 } } end
    local btn = live({
        WidgetStyle = { Normal = brush(over.draw or 3, over.normal or col(0.038, 0.063, 0.068, 1)), Hovered = brush(3, col(0.095, 0.135, 0.14, 1)),
            Pressed = brush(3, col(0.023, 0.039, 0.04, 1)), NormalPadding = over.pad or { Left = 10, Top = 3, Right = 10, Bottom = 3 } },
        GetChildrenCount = function() return over.noLabel and 0 or 1 end,
        GetChildAt = function() return text end,
        GetClass = function() return { GetFName = function() return { ToString = function() return "Button" end } end } end,
    })
    local mw = live({})
    if not over.noButton then mw.FieldMinimapButton = btn end
    return live({ MapWidget = mw })
end

-- ---------------------------------------------------------------- before any reading: the fallback
local f = JB.get()
ok(f.src == "fallback" and f.font == "SemiBold" and f.size == 16 and f.pad.l == 14 and f.pad.t == 5, "fallback is the theme's journalButton", f.src)
f.face.normal.r = 0.5
ok(TH.journalButton.face.normal.r == 0.038, "the fallback is a copy: the theme's table is untouched")

-- ---------------------------------------------------------------- reading
local s, why = JB.read(good())
ok(s ~= nil and why == nil, "a good reading succeeds", why)
ok(s.src == "game" and s.font == "SemiBold" and s.size == 16, "font face and size read", s.font)
ok(s.pad.l == 14 and s.pad.t == 5 and s.pad.r == 14 and s.pad.b == 5, "padding read: the style's plus the label slot's")
ok(s.face.normal.r == 0.038 and s.face.hover.g == 0.135 and s.face.pressed.b == 0.04, "the three faces read")
ok(s.label.r == 0.9 and s.label.a == 1, "label colour read")
ok(JB.sig(s) == JB.sig(select(1, JB.read(good()))), "sig is equal for equal readings")
ok(JB.sig(s) ~= JB.sig(select(1, JB.read(good({ size = 18 })))), "sig differs when the size differs")
ok(JB.sig(s) ~= JB.sig(select(1, JB.read(good({ normal = col(0.2, 0.2, 0.2, 1) })))), "sig differs when a face differs")

local function bad(over, what)
    local r, w = JB.read(good(over))
    ok(r == nil and type(w) == "string" and w ~= "", "bad reading refused: " .. what, w)
end
bad({ noButton = true }, "no button")
-- story 8: a button drawn as C9 by look.lua (outlined brushes) keeps the last faces and label colour; size and padding still read
local rs, rwhy = JB.read(good({ draw = 4, normal = col(0.9, 0.9, 0.9, 1), label = col(0.1, 0.1, 0.1, 1) }))
ok(rs ~= nil and rs.face.normal.r == 0.038 and rs.label.r == 0.9 and rs.size == 16 and rs.pad.l == 14, "a restyled button keeps the fallback faces and label colour", rwhy)
bad({ normal = col(2, 0, 0, 1) }, "tint out of range")
bad({ normal = col(0 / 0, 0, 0, 1) }, "NaN tint")
bad({ size = 0 }, "size 0")
bad({ size = 500 }, "size 500")
bad({ font = "Roboto" }, "not an Alumni Sans font")
bad({ pad = { Left = -1, Top = 3, Right = 10, Bottom = 3 } }, "negative padding")
bad({ pad = { Left = 10, Top = 3, Right = 10, Bottom = 99 } }, "huge padding")
bad({ noLabel = true }, "no label")
do
    local r = JB.read(good({ noSlot = true }))
    ok(r ~= nil and r.pad.l == 10 and r.pad.t == 3, "an unreadable label slot adds nothing", r and r.pad.l)
end
do
    local r, w = JB.read(nil)
    ok(r == nil and w == "no Journal", "no Journal", w)
    r, w = JB.read(setmetatable({ IsValid = function() return true end }, { __index = function() error("boom") end }))
    ok(r == nil, "a failing property read is an error value, not a raise", w)
end

-- ---------------------------------------------------------------- wants
local function el(over)
    local e = { kind = "button", label = "MARK ALL", style = { autoFace = true }, place = { host = "journal" } }
    for k, v in pairs(over or {}) do e[k] = v end
    return e
end
C.hostOf = function(e) return e.place and e.place.host or "hud" end
ok(JB.wants(el()), "a labelled button on the Journal is drawn")
ok(not JB.wants(el({ place = { host = "menu" } })), "a button on another host is not")
ok(not JB.wants(el({ kind = "checkbox" })), "a checkbox is not")
ok(not JB.wants(el({ label = "" })), "an icon-only button is not")
do local e = el() e.label = nil ok(not JB.wants(e), "a button with no label is not") end
ok(not JB.wants(el({ dimmed = true })), "a dimmed button is not")
ok(not JB.wants(el({ selected = true })), "a selected button is not")
ok(not JB.wants(el({ style = { autoFace = false } })), "a button with its own background is not")
ok(not JB.wants(el({ style = { autoFace = true, hoverNone = true } })), "a hover-less button is not")

-- ---------------------------------------------------------------- the opened watcher
local X
X = { _rethemeEl = function(e) X.redrawn[#X.redrawn + 1] = e.id end, redrawn = {} }
C.order = { el({ id = "a" }), el({ id = "b", place = { host = "menu" } }), el({ id = "c", kind = "checkbox" }) }
JB._reset()
JB.watch(X)
JB.watch(X)
ok(#watchers == 1, "the watcher registers once", #watchers)
local function opened(j) watchers[1](j, { event = "opened" }) end
warns = {}
opened(good())
ok(JB.get().src == "game", "an opened Journal's reading becomes the look")
ok(#X.redrawn == 0, "the first reading redraws nothing (nothing was drawn before)")
JB.noteApplied()
opened(good())
ok(#X.redrawn == 0, "the same reading redraws nothing")
opened(good({ size = 18 }))
ok(#X.redrawn == 1 and X.redrawn[1] == "a", "a changed reading redraws the Journal's buttons only", table.concat(X.redrawn, ","))
ok(JB.get().size == 18, "the new reading is kept")
opened(good({ noButton = true }))
ok(JB.get().size == 18 and #warns == 1, "an unreadable button keeps the last reading and warns once", #warns)
opened(good({ noButton = true }))
ok(#warns == 2, "warnOnce is asked for each failure (it dedupes by key)", #warns)
ok(warns[1] == warns[2], "the same problem has the same warn key")
watchers[1](good(), { event = "closed" })
ok(#X.redrawn == 1, "closed events are ignored")

print(string.format("journalbtn_test: %d passed, %d failed", pass, failN))
os.exit(failN == 0 and 0 or 1)
