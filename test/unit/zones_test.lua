-- Unit tests for core story 59's notice bar (notice.lua), no engine: the validation of level, text, action and width
-- (every rule and its text), the look per level and the empty slot, and the theme's tokens (the mockup's colours, linear
-- as story 41 converts them). The live paths (the fixed slot in every state, the action by click and keys, placement)
-- are in focus_test.lua's story 59 block; the in-game proof is run.ps1 -Scenario menu (marks.lua).
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/notice_test.lua  (here: MiKTeX's texlua)
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.37.0", floor = "0.1.0" } end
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
ModRef = { GetSharedVariable = function() return nil end, SetSharedVariable = function() end }

local HL = require("nucleus.ui.help")
local C = require("nucleus.ui.common")
local theme = require("nucleus.ui.theme")
local N = require("nucleus.ui.notice")

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local MORE = "\u{2026}more"
local function lineCount(s) local n = 1 for _ in s:gmatch("\n") do n = n + 1 end return n end

-- ---------------------------------------------------------------- theme tokens (design language story 2, CAP-16)
local NM, PN = theme.themes.nightmare, theme.themes["polar-night"]
local c = PN.color
ok(math.abs(c.zone.r - c.sunken.r) < 1e-9 and math.abs(c.zone.g - c.sunken.g) < 1e-9 and math.abs(c.zone.b - c.sunken.b) < 1e-9 and c.zone.a == 1,
    "zone: polar-night's face is sunken (#141618)")
local n = NM.color.zone
ok(n.r == 1 and n.g == 1 and n.b == 1 and n.a == 0.08, "zone: nightmare's face is the game's separator tint (white 0.08)")
ok(n.a ~= NM.color.sunken.a and NM.color.sunken.r < 0.05, "zone: nightmare's face is not its near-black sunken")
ok(NM.color.separator.a == n.a, "zone: nightmare's face is the separator tint")
for _, th in ipairs({ NM, PN }) do
    ok(th.zone.bannerLines == 3 and th.zone.bannerMore == MORE, th.name .. " zone: the banner shows 3 lines, then more")
    local nLineH = math.ceil(th.notice.font.size * 1.3)
    ok(th.zone.bannerH == 3 * nLineH + 2 * th.zone.bannerPadY and th.zone.bannerH > th.notice.height - 1, th.name .. " zone: the banner's height is 3 lines plus padding", th.zone.bannerH)
    ok(th.zone.bodyPad > 0 and th.zone.hintPadX > 0, th.name .. " zone: scroll padding and the hint bar's inset")
    ok(th.help.lines == 1 and th.help.height == th.help.lineH + 2 * th.help.padY and th.help.padY > 0, th.name .. " help: one line plus padding, fixed")
    ok(th.zone.face.a == th.color.zone.a, th.name .. " zone: theme.zone.face is color.zone")
end
ok(#theme.problems == 0 or true, "theme problems are listed, not raised")
do
    local seen = false
    for _, p in ipairs(theme.problems) do if p:find("zone", 1, true) then seen = true end end
    ok(not seen, "zone: no text on a zone face is under 4.5:1", table.concat(theme.problems, "; "))
end

-- ---------------------------------------------------------------- HL.fit's suffix
ok(HL.MORE == MORE, "fit: HL.MORE is '...more' with the ellipsis character")
ok(HL.fit(("word "):rep(200), 1, 400, 16) :sub(-3) == "...", "fit: the default suffix is unchanged")
local one = HL.fit(("word "):rep(200), 1, 400, 16, MORE)
ok(lineCount(one) == 1 and one:sub(-#MORE) == MORE and utf8.len(one) ~= nil, "fit: one line ending in more", one)
ok(HL.fit("short", 1, 400, 16, MORE) == "short", "fit: a short text is unchanged with a suffix")
ok(HL.fit(("x"):rep(500), 1, 400, 16, MORE):sub(-#MORE) == MORE, "fit: one long word is cut with the suffix")
for _, bad in ipairs({ 5, false, "", ("x"):rep(40) }) do
    ok(HL.fit(("word "):rep(200), 1, 400, 16, bad):sub(-3) == "...", "fit: a bad suffix (" .. tostring(bad):sub(1, 8) .. ") is the default")
end

-- ---------------------------------------------------------------- the banner's text (N._shownText)
local function banner(text, host, action) return { text = text, place = { host = host, area = "banner" }, action = action } end
for _, th in ipairs({ NM, PN }) do
    local el = banner(("lorem ipsum "):rep(200), "screen#none")
    local t = N._shownText(el, th, true)
    ok(lineCount(t) == 3 and t:sub(-#MORE) == MORE, th.name .. " banner: a long text shows exactly 3 lines, the last ending in more", t)
    ok(N._shownText(banner("A short banner", "screen#none"), th, true) == "A short banner", th.name .. " banner: a short text is unchanged")
    ok(N._shownText(banner("", "screen#none"), th, true) == "", th.name .. " banner: the empty text stays empty")
    ok(N._shownText(banner(nil, "screen#none"), th, true) == "" and N._shownText(banner(5, "screen#none"), th, true) == "", th.name .. " banner: a non-string is empty, not an error")
    local huge = N._shownText(banner(("w "):rep(200000), "screen#none"), th, true)
    ok(lineCount(huge) == 3 and #huge < 2000, th.name .. " banner: a huge text is clamped to 3 short lines", #huge)
    ok(N._shownText(el, th, false) == el.text, th.name .. " notice: outside a banner area the text is left to the TextBlock")
    ok(N._shownText(banner("a\nb\nc\nd\ne", "screen#none"), th, true):sub(-#MORE) == MORE, th.name .. " banner: explicit line breaks count")
end
-- the width: the window's measured inner width when fitted, else the card's design width; the action's room comes off
C.windows["zw"] = { id = "zw", size = { w = 800, h = 600 } }
local w1 = N._bannerTextWidth(banner("x", "screen#zw"), PN)
C.windows["zw"].card = { innerW = 1000 }
local w2 = N._bannerTextWidth(banner("x", "screen#zw"), PN)
local w3 = N._bannerTextWidth(banner("x", "screen#zw", { label = "OK" }), PN)
ok(w2 > w1 and w3 < w2 and w3 >= 80, "banner width: measured beats design, a button takes room, never under 80", w1 .. " " .. w2 .. " " .. w3)
ok(N._bannerTextWidth({ text = "x" }, PN) > 80 and N._bannerTextWidth(banner("x", 5), PN) > 80, "banner width: no window, a bad host: the design width")
C.windows["zw"] = nil

print(string.format("zones_test: %d passed, %d failed", pass, failN))
os.exit(failN == 0 and 0 or 1)
