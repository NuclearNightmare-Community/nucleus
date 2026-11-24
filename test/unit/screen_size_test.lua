-- Unit tests for core story 55's fixed card (screen.lua SC._fixed, SC._overflowing, with SC._hug and SC._clamp), no
-- engine: Inner from the outer size at 1280x720, 1920x1080 and 3440x1440 (the canvas is 1080 units high: the viewport
-- in layout units is size / scale), the clamp to the viewport less theme.window.margin, the key-hint bar's height taken
-- from Inner, and the element named when content reaches past the inner box. The live refit (a fixed card stays as
-- content grows, one clip WARN per open, one clamp WARN per window id) is in focus_test.lua's story 55 block.
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/screen_size_test.lua  (here: MiKTeX's texlua)
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.36.0", floor = "0.1.0" } end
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
ModRef = { GetSharedVariable = function() return nil end, SetSharedVariable = function() end }

local SC = require("nucleus.ui.screen")
local theme = require("nucleus.ui.theme")

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local pad, margin, hint = theme.window.padding, theme.window.margin, theme.hints.height + theme.hints.gap
ok(pad == 24 and margin == 32 and hint == 48, "theme: padding 24, margin 32, hint bar 40 + 8")

-- The viewport in layout units at the three sizes (the game's DPI curve scales to a 1080-high canvas).
local VP = { { "1280x720", 1280 / (720 / 1080), 1080 }, { "1920x1080", 1920, 1080 }, { "3440x1440", 3440 / (1440 / 1080), 1080 } }
for _, v in ipairs(VP) do
    local name, vw, vh = v[1], v[2], v[3]
    local iw, ih, cl, ow, oh = SC._fixed({ w = 1500, h = 900 }, vw, vh, pad, margin, 0)
    ok(not cl and iw == 1500 - 48 and ih == 900 - 48 and ow == 1500 and oh == 900, "fixed 1500x900 at " .. name .. ": fits, Inner = size - padding", iw .. "x" .. ih)
    iw, ih = SC._fixed({ w = 1500, h = 900 }, vw, vh, pad, margin, hint)
    ok(iw == 1452 and ih == 900 - 48 - 48, "fixed 1500x900 with hints at " .. name .. ": the bar's height comes off Inner", ih)
    iw, ih, cl, ow, oh = SC._fixed({ w = 3840, h = 2160 }, vw, vh, pad, margin, 0)
    ok(cl and ow == vw - 2 * margin and oh == vh - 2 * margin and iw == ow - 48 and ih == oh - 48, "fixed 3840x2160 at " .. name .. ": clamped to the viewport less the margin", ow .. "x" .. oh)
end
-- the VM's own case: 1280x720 at scale 1 (the run's layout units)
local iw, ih, cl, ow, oh = SC._fixed({ w = 3840, h = 2160 }, 1280, 720, pad, margin, 0)
ok(cl and ow == 1216 and oh == 656 and iw == 1168 and ih == 608, "fixed 3840x2160 at 1280x720 (scale 1): 1216x656", ow .. "x" .. oh)
iw, ih, cl = SC._fixed({ w = 1000, h = 580 }, 1280, 720, pad, margin, 0)
ok(not cl and iw == 952 and ih == 532, "fixed 1000x580 at 1280x720: 952x532 inside")
iw, ih, cl = SC._fixed({ w = 320, h = 240 }, 1280, 720, pad, margin, hint)
ok(iw == 272 and ih == 144 and not cl, "the smallest fixed card with a hint bar", iw .. "x" .. ih)
iw, ih = SC._fixed({ w = 320, h = 240 }, 300, 200, pad, margin, hint)
ok(iw >= 0 and ih >= 0, "a viewport smaller than the margins never gives a negative Inner")
-- a hugging card with a hint bar: the clamp counts the bar too (screen.lua refit: H + hintH, then less the bar)
local cw, ch, c2 = SC._clamp(600, 400 + hint, 1280, 720, pad, margin)
ok(not c2 and cw == 600 and ch - hint == 400, "hug with hints: fits, the bar's height added and taken off again")
cw, ch, c2 = SC._clamp(600, 700 + hint, 1280, 720, pad, margin)
ok(c2 and ch == 720 - 2 * margin - 2 * pad and ch - hint == 560, "hug with hints: clamped, Inner keeps the rest")

-- the element named when content reaches past the inner box
local items = {}
for i = 1, 20 do items[i] = { id = "t" .. i, corner = "top-left", w = 100, h = 24 } end
local over = SC._overflowing(items, theme.window.stackGap, 952, 532)
local W, H = SC._hug(items, theme.window.stackGap)
ok(H == 480 and over == nil, "20 lines of 24 fit 532 high: no overflow", H)
items[21] = { id = "t21", corner = "top-left", w = 100, h = 60 }
over = SC._overflowing(items, theme.window.stackGap, 952, 532)
ok(over and over.id == "t21", "the 21st line reaches past: it is the one named", over and over.id)
over = SC._overflowing({ { id = "wide", absolute = { anchor = "top-left", x = 0, y = 0 }, w = 2000, h = 10 } }, 16, 952, 532)
ok(over and over.id == "wide", "an absolute element wider than Inner is named")
ok(SC._overflowing({}, 16, 10, 10) == nil, "no items: nothing overflows")
local _ = W

print(string.format("screen_size_test: %d passed, %d failed", pass, failN))
if failN > 0 then os.exit(1) end
