-- Unit tests for UI design system story 3's UI audit (debug.lua): the pure rules D._auditRules (R1 to R7, each failing
-- and passing, at the 2-unit tolerance) and the request reader D._auditRequest ("<seq> <label> <mod or *>", bounded,
-- pattern-parsed, never a path), plus the per-state reader D.auditPoll's first-read and seq rules. No engine.
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/audit_test.lua  (here: MiKTeX's texlua)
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
local shared = {}
ModRef = { GetSharedVariable = function(_, k) return shared[k] end, SetSharedVariable = function(_, k, v) shared[k] = v end }

local C = require("nucleus.ui.common")
local D = require("nucleus.ui.debug")
local theme = require("nucleus.ui.theme")
local logs = {}
C.log = { info = function(f, ...) logs[#logs + 1] = string.format(f, ...) end, warn = function(f, ...) logs[#logs + 1] = "WARN " .. string.format(f, ...) end,
    debug = function() end, error = function() end }

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function box(l, t, r, b) return { l = l, t = t, r = r, b = b } end
local function rules(faults)
    local out = {}
    for _, f in ipairs(faults) do out[#out + 1] = f.rule end
    return table.concat(out, ",")
end

local NU = theme.themes.nucleus
local T = NU.type
local function text(id, role, row, size, color, b, drawn, group)
    return { id = id, kind = "text", role = role, row = row, group = group or row, size = size or T[role].size, color = color or T[role].color,
        box = b or box(0, 0, 100, 24), drawn = drawn or b or box(0, 0, 100, 24) }
end

-- R1: in one row a value text larger than its row title
ok(rules(D._auditRules({ text("t", "rowTitle", "r1"), text("v", "value", "r1") })) == "", "R1 passes: value 22 = rowTitle 22")
ok(rules(D._auditRules({ text("t", "rowTitle", "r1"), text("v", "value", "r1", 24) })) == "R1", "R1 fails: value 24 > rowTitle 22")
ok(rules(D._auditRules({ text("t", "rowTitle", "r1"), text("v", "value", "r2", 30) })) == "", "R1: a value in another row isn't compared")
local f1 = D._auditRules({ text("t", "rowTitle", "r1"), text("v", "value", "r1", 24) })[1]
ok(f1 and f1.id == "v" and f1.detail == "value 24 > rowTitle 22", "R1: the fault names the value and both sizes", f1 and f1.detail)

-- R1 (game update V8.3.3 story 68, CWAUDIT): a game picker's value the game's own ScaleBox enlarged is judged at its unscaled size
local function pv(size, extra)
    local v = text("v", "value", "r1", size)
    v.game = true
    for k, x in pairs(extra or {}) do v[k] = x end
    return v
end
ok(rules(D._auditRules({ text("t", "rowTitle", "r1"), pv(28, { scaled = true, unscaled = 22, factor = 28 / 22 }) })) == "",
    "R1 passes: a game value 28 that the game's ScaleBox scaled up from 22 (factor 1.27)")
ok(rules(D._auditRules({ text("t", "rowTitle", "r1"), text("v", "value", "r1", 28) })) == "R1", "R1 fails: a mod's value 28 against rowTitle 22, not game-scaled")
ok(rules(D._auditRules({ text("t", "rowTitle", "r1"), pv(28) })) == "R1", "R1 fails: a game value 28 with no ScaleBox scale (factor 1)")
ok(rules(D._auditRules({ text("t", "rowTitle", "r1"), pv(28, { scaled = true, unscaled = 28, factor = 1 }) })) == "R1", "R1 fails: a game value whose recorded factor is 1")
ok(rules(D._auditRules({ text("t", "rowTitle", "r1"), pv(33.6, { scaled = true, unscaled = 28, factor = 1.2 }) })) == "R1", "R1 fails: a scaled game value whose unscaled size 28 is already above rowTitle 22")
ok(rules(D._auditRules({ text("t", "rowTitle", "r1"), text("v", "value", "r1", 28, nil, nil, nil, nil) })) == "R1" and
    rules(D._auditRules({ text("t", "rowTitle", "r1"), (function() local v = text("v", "value", "r1", 28) v.scaled, v.unscaled, v.factor = true, 22, 1.3 return v end)() })) == "R1",
    "R1 fails: a mod's value (not a game text) is never excused by a scale field")

-- R2: meta both smaller and dimmer than its row's (or panel's, or the window's) title
ok(rules(D._auditRules({ text("t", "rowTitle", "r1"), text("m", "meta", "r1") })) == "", "R2 passes: nucleus meta 16 #9aa3ab under rowTitle 22 #eaeeed")
ok(rules(D._auditRules({ text("t", "rowTitle", "r1"), text("m", "meta", "r1", 22) })) == "R2", "R2 fails: meta not smaller")
ok(rules(D._auditRules({ text("t", "rowTitle", "r1"), text("m", "meta", "r1", 16, T.rowTitle.color) })) == "R2", "R2 fails: meta not dimmer")
ok(rules(D._auditRules({ text("m", "meta", nil, 16, nil, nil, nil, "w") }, { windowTitle = text("#title", "windowTitle") })) == "",
    "R2: a meta outside a row is compared with the window title (smaller and dimmer: passes)")
ok(rules(D._auditRules({ text("m", "meta", nil, 44, nil, nil, nil, "w") }, { windowTitle = text("#title", "windowTitle") })) == "R2",
    "R2: a meta larger than the window title fails")
ok(rules(D._auditRules({ text("m", "meta", "r9") })) == "", "R2: a meta with no title anywhere isn't judged")

-- R3: a text beside an icon or checkbox: its drawn centre on the icon's (2 units)
local icon = { id = "cb", kind = "checkbox", row = "r1", box = box(0, 10, 28, 38) }
ok(rules(D._auditRules({ icon, text("l", "body", "r1", nil, nil, box(36, 0, 200, 48), box(36, 13, 200, 35)) })) == "", "R3 passes: drawn centre 24 = icon centre 24")
ok(rules(D._auditRules({ icon, text("l", "body", "r1", nil, nil, box(36, 0, 200, 48), box(36, 0, 200, 22)) })) == "R3", "R3 fails: drawn from the row's top (centre 11 vs 24)")
ok(rules(D._auditRules({ icon, text("l", "body", "r1", nil, nil, box(36, 0, 200, 48), box(36, 15, 200, 37)) })) == "", "R3: 2 units off is within the tolerance")
ok(rules(D._auditRules({ icon, text("l", "body", "r2", nil, nil, box(36, 0, 200, 48), box(36, 0, 200, 22)) })) == "", "R3: a text in another row isn't compared")

-- R4: the title block intersects the card
ok(rules(D._auditRules({}, { title = box(72, 42, 400, 138), card = box(210, 168, 1710, 1044) })) == "", "R4 passes: the card 30 under the title")
ok(rules(D._auditRules({}, { title = box(72, 42, 400, 180), card = box(210, 168, 1710, 1044) })) == "R4", "R4 fails: the title block reaches into the card")

-- R4 with a minimum gap (UI design system story 5: a game screen's title block at least panel.titleGap above its card)
ok(rules(D._auditRules({}, { title = box(88, 42, 400, 124), card = box(320, 160, 1600, 920), minGap = 30 })) == "", "R4 gap passes: 36 >= 30")
ok(rules(D._auditRules({}, { title = box(88, 42, 400, 140), card = box(320, 160, 1600, 920), minGap = 30 })) == "R4", "R4 gap fails: 20 < 30")
ok(rules(D._auditRules({}, { title = box(88, 42, 400, 131), card = box(320, 160, 1600, 920), minGap = 30 })) == "", "R4 gap: within the 2-unit tolerance")
ok(rules(D._auditRules({}, { title = box(88, 42, 400, 140), card = box(320, 160, 1600, 920) })) == "", "R4 gap: no minGap, no gap rule (windows)")
local fg = D._auditRules({}, { title = box(88, 42, 400, 140), card = box(320, 160, 1600, 920), minGap = 30 })[1]
ok(fg and fg.detail == "title block bottom 140 is 20 above the card top 160 (at least 30)", "R4 gap: the detail", fg and fg.detail)

-- R5: the look's widget wider than the focused control
ok(rules(D._auditRules({ { id = "row", kind = "look", box = box(0, 0, 120, 40), control = box(0, 0, 120, 40) } })) == "", "R5 passes: the look is the control")
ok(rules(D._auditRules({ { id = "row", kind = "look", box = box(0, 0, 900, 40), control = box(0, 0, 120, 40) } })) == "R5", "R5 fails: a band 900 wide on a 120-wide control")

-- R6: a banner narrower than the card's inner width
ok(rules(D._auditRules({ { id = "n", kind = "banner", box = box(0, 0, 1452, 40) } }, { inner = 1452 })) == "", "R6 passes: the banner spans the card")
ok(rules(D._auditRules({ { id = "n", kind = "banner", box = box(0, 0, 320, 40) } }, { inner = 1452 })) == "R6", "R6 fails: a 320-wide banner")
ok(rules(D._auditRules({ { id = "n", kind = "banner", box = box(0, 0, 320, 40) } }, {})) == "", "R6: no card (a game screen): not judged")

-- R7: the glyphs of one hint differ in drawn height
ok(rules(D._auditRules({ { id = "q", kind = "glyph", hint = "h:1", box = box(0, 0, 28, 28) }, { id = "e", kind = "glyph", hint = "h:1", box = box(30, 0, 58, 28) } })) == "",
    "R7 passes: Q and E both 28")
ok(rules(D._auditRules({ { id = "q", kind = "glyph", hint = "h:1", box = box(0, 0, 24, 24) }, { id = "e", kind = "glyph", hint = "h:1", box = box(30, 0, 58, 28) } })) == "R7",
    "R7 fails: Q 24, E 28 (MM note 8)")
ok(rules(D._auditRules({ { id = "q", kind = "glyph", hint = "h:1", box = box(0, 0, 24, 24) }, { id = "e", kind = "glyph", hint = "h:2", box = box(30, 0, 58, 28) } })) == "",
    "R7: glyphs of two hints aren't compared")

-- R11 (game update V8.3.3 story 15): the labels of one tab group share a left edge
local function lbl(id, tab, kind, l) return { id = id, kind = "text", role = "rowTitle", edge = tab, edgeKind = kind, box = box(l, 0, l + 100, 20) } end
ok(rules(D._auditRules({ lbl("Difficulty", "expedition", "label", 100), lbl("cold", "expedition", "label", 100), lbl("Lobby", "expedition", "label", 101.5) })) == "",
    "R11 passes: three labels of Expedition at 100, 100 and 101.5 (within 2)")
local r11 = D._auditRules({ lbl("Difficulty", "expedition", "label", 100), lbl("cold", "expedition", "label", 116) })
ok(#r11 == 1 and r11[1].rule == "R11" and r11[1].id == "expedition" and r11[1].detail:find("100.0", 1, true) and r11[1].detail:find("116.0", 1, true)
    and r11[1].detail:find("Difficulty", 1, true) and r11[1].detail:find("cold", 1, true), "R11 fails: the stagger of 16 names the group and both edges", r11[1] and r11[1].detail)
ok(rules(D._auditRules({ lbl("Difficulty", "expedition", "label", 100), lbl("Friendly", "crew", "label", 116) })) == "", "R11: two tab groups aren't compared with each other")
ok(rules(D._auditRules({ lbl("Friendly", "crew", "check", 116), lbl("wt-r", "crew", "label", 100) })) == "", "R11: a row that starts with a check box is judged against check-box rows only")
ok(rules(D._auditRules({ lbl("Friendly", "crew", "check", 116), lbl("Radios", "crew", "check", 100) })) == "R11", "R11 fails: two check-box rows 16 apart")
ok(rules(D._auditRules({ { id = "x", kind = "text", role = "rowTitle", box = box(0, 0, 10, 10) }, { id = "y", kind = "text", role = "rowTitle", box = box(50, 0, 60, 10) } })) == "",
    "R11: items with no edge are not judged")

-- story 15: the tagging of D._auditGame (D._tagEdges) feeding R11
do
    local function ti(id, role, row, l, game) return { id = id, kind = "text", role = role, row = row, game = game, box = box(l, 0, l + 100, 20) } end
    local eg = { rows = { Overlay_28 = { tab = "expedition", check = false }, Overlay_9 = { tab = "crew", check = true } }, els = { mk = "expedition" }, shown = "expedition" }
    local items = { ti("TextBlock_8", "rowTitle", "Overlay_28", 100, true), ti("TextBlock_5", "rowTitle", "Overlay_9", 114, true),
        ti("mk.other", "body", "mk", 50), ti("mk.title", "rowTitle", "mk", 100) }
    local n = D._tagEdges(items, eg, { { id = "mk", kind = "row", like = "Overlay_28", marker = true } })
    ok(n == 2 and items[1].edge == "expedition" and items[1].edgeKind == "label" and items[4].edge == "expedition" and items[4].edgeKind == "label"
        and items[2].edge == nil and items[3].edge == nil, "tag: the shown tab's game label and the marker row's rowTitle (not its first text) are tagged; another tab's is not", n)
    ok(rules(D._auditRules(items)) == "", "tag: labels at 100 and 100 pass R11")
    items[4].box = box(116, 0, 216, 20)
    ok(rules(D._auditRules(items)) == "R11", "tag: a 16-unit offset raises R11")
    items[4].box = { l = "x" }
    ok(rules(D._auditRules(items)) == "", "R11: an item whose box.l is not a number is skipped")
end

-- all seven at once, in rule order
local all = D._auditRules({
    text("t", "rowTitle", "r1"), text("v", "value", "r1", 24), text("m", "meta", "r1", 22),
    icon, text("l", "body", "r1", nil, nil, box(36, 0, 200, 48), box(36, 0, 200, 22)),
    { id = "row", kind = "look", box = box(0, 0, 900, 40), control = box(0, 0, 120, 40) },
    { id = "n", kind = "banner", box = box(0, 0, 320, 40) },
    { id = "q", kind = "glyph", hint = "h:1", box = box(0, 0, 24, 24) }, { id = "e", kind = "glyph", hint = "h:1", box = box(30, 0, 58, 28) },
}, { title = box(72, 42, 400, 180), card = box(210, 168, 1710, 1044), inner = 1452 })
local seen = {}
for _, f in ipairs(all) do seen[f.rule] = true end
ok(seen.R1 and seen.R2 and seen.R3 and seen.R4 and seen.R5 and seen.R6 and seen.R7, "the broken set: R1 to R7 each reported", rules(all))
-- UI design system story 4: a list row is audited only while it lies inside its list's box (2 units): one scrolled out
-- of the list keeps the box Slate last drew it with
local list = box(100, 200, 900, 700)
ok(D._inClip(box(110, 210, 890, 260), list), "clip: a row inside the list")
ok(D._inClip(box(98, 198, 902, 702), list), "clip: within 2 units")
ok(not D._inClip(box(110, 170, 890, 220), list), "clip: a row cut at the list's top is skipped")
ok(not D._inClip(box(110, 680, 890, 730), list), "clip: a row cut at the list's bottom is skipped")
ok(not D._inClip(box(110, 120, 890, 170), list), "clip: a row scrolled out above is skipped")

-- the hex and luminance helpers
ok(D._srgbHex(theme.srgb("#eaeeed")) == "#eaeeed" and D._srgbHex(theme.srgb("#9aa3ab")) == "#9aa3ab", "srgbHex: the mockup colours round-trip")
ok(D._lum(T.meta.color) < D._lum(T.rowTitle.color), "nucleus meta is dimmer than rowTitle (luminance)")

-- ---------------------------------------------------------------- the request reader
local function req(v) return D._auditRequest(v, "SkelTest", "SkelTest") end
local r = req("12 mm-main ModManager")
ok(r and r.seq == "12" and r.label == "mm-main" and r.mod == "ModManager" and r.mine == false, "request: parsed, another mod's")
r = req("3 x SkelTest")
ok(r and r.mine, "request: this mod's")
r = req("4 cw.match_1 *")
ok(r and r.mine and r.label == "cw.match_1", "request: * is every mod's")
ok(req(nil) == nil and select(2, req(nil)) == nil and req("") == nil and select(2, req("")) == nil, "request: none (nil, \"\") is silent")
for _, bad in ipairs({ "zz", "1", "1 a", "a b c", "1 a b c", "1 a b/c", "1 a ../x", "1 bad label x", "1 a$ x", "1234567890 a x", "1 a **", "1 a x*" }) do
    local rr, why = req(bad)
    ok(rr == nil and type(why) == "string", "request: malformed refused: " .. bad, why)
end
local long = "1 " .. string.rep("a", 41) .. " *"
ok(req(long) == nil, "request: a label longer than 40 refused")
ok(req(string.rep("1", 200)) == nil and select(2, req(string.rep("1", 200))):find("200 bytes", 1, true), "request: 200 bytes refused by length first")
ok(req(5) == nil and select(2, req(5)) == "not a string", "request: a number refused")

-- D.auditPoll: the first read records, a new seq audits (here: no window open, nothing to audit, no error), a
-- malformed value logs one WARN per state
C.mod, C.modTag = "SkelTest", "SkelTest"
D._screen = { _openRecs = function() return {} end, _widgetOf = function() return nil end }
shared[D.AUDIT_KEY] = "1 a *"
D.auditPoll("windows")
ok(D._auditSeen.windows == "1", "poll: the first read records seq 1")
shared[D.AUDIT_KEY] = "2 b *"
D.auditPoll("windows")
ok(D._auditSeen.windows == "2", "poll: a new seq is taken")
logs = {}
shared[D.AUDIT_KEY] = "zz"
D.auditPoll("windows")
D.auditPoll("windows")
local warns = 0
for _, l in ipairs(logs) do if l:find("^WARN") then warns = warns + 1 end end
ok(warns == 1 and D._auditSeen.windows == "2", "poll: a malformed value is ignored with one WARN per state", warns)

-- UI design system story 7: debug.audit takes every screen with a host table (the title menu, the HUD, the Journal),
-- and the title menu's nucleus roles pass R2 (its meta under its windowTitle, no card or title block there)
do
    C.bound = true
    local r1, e1 = pcall(D.audit, { host = "screen", label = "x" })
    ok(not r1 and tostring(e1):find("nucleus.ui.debug.audit: host must be a game screen (createServer, hud, journal, menu), got 'screen'", 1, true),
        "story 7: audit refuses a host without a host table, naming the four", e1)
    for _, h in ipairs({ "menu", "hud", "journal" }) do
        local r2, e2 = pcall(D.audit, { host = h, label = "x" })
        ok(not r2 and tostring(e2):find("nucleus.ui.debug.audit: the " .. h .. " screen is not open", 1, true), "story 7: audit takes " .. h .. " (not open here)", e2)
    end
    local items = { text("#h", "windowTitle", nil), text("#m", "meta", nil) }
    ok(rules(D._auditRules(items, { windowTitle = items[1] })) == "", "story 7: the menu's meta under its windowTitle passes R2 (nucleus)")
    C.bound = false
end

-- UI design system story 39: the device request ("<seq> <device> <mod or *>"): parsed by pattern, bounded, this mod's only
do
    local function dreq(v) return D._deviceRequest(v, "SkelTest", "SkelTest") end
    local r5 = dreq("7 gamepad ModManager")
    ok(r5 and r5.seq == "7" and r5.device == "gamepad" and r5.mine == false, "device request: parsed, another mod's")
    r5 = dreq("8 keyboard SkelTest")
    ok(r5 and r5.device == "keyboard" and r5.mine, "device request: this mod's keyboard")
    r5 = dreq("9 gamepad:xbox *")
    ok(r5 and r5.device == "gamepad:xbox" and r5.mine, "device request: a pad family for every mod")
    r5 = dreq("10 none SkelTest")
    ok(r5 and r5.device == false and r5.mine, "device request: none ends the override")
    ok(dreq(nil) == nil and select(2, dreq(nil)) == nil and dreq("") == nil and select(2, dreq("")) == nil, "device request: none (nil, \"\") is silent")
    for _, bad in ipairs({ "zz", "1", "1 gamepad", "1 mouse x", "1 gamepad:Xbox x", "1 gamepad: x", "1 keyboard b/c", "1 keyboard ../x", "1234567890 keyboard x", "1 keyboard **", "1 keyboard x*" }) do
        local rr, why = dreq(bad)
        ok(rr == nil and type(why) == "string", "device request: malformed refused: " .. bad, why)
    end
    ok(dreq(string.rep("1", 200)) == nil and select(2, dreq(string.rep("1", 200))):find("200 bytes", 1, true), "device request: 200 bytes refused by length first")
    ok(dreq({}) == nil and select(2, dreq({})) == "not a string", "device request: a table refused")
    -- D.devicePoll: the first read records, a new seq for this mod sets the override, another mod's does not, a bad family warns once
    local F = require("nucleus.ui.focus")
    C.mod, C.modTag = "SkelTest", "SkelTest"
    F._setDeviceOverride(nil)
    shared[D.DEVICE_KEY] = "1 gamepad SkelTest"
    D.devicePoll("windows")
    ok(F._deviceOverride() == nil, "device poll: the first read only records the seq")
    shared[D.DEVICE_KEY] = "2 gamepad SkelTest"
    D.devicePoll("windows")
    ok(F._deviceOverride() == "gamepad", "device poll: a new seq for this mod sets the override")
    shared[D.DEVICE_KEY] = "3 keyboard Other"
    D.devicePoll("windows")
    ok(F._deviceOverride() == "gamepad", "device poll: another mod's request changes nothing")
    shared[D.DEVICE_KEY] = "4 none *"
    D.devicePoll("windows")
    ok(F._deviceOverride() == nil, "device poll: none clears the override")
    shared[D.DEVICE_KEY] = "5 gamepad:nosuch *"
    D.devicePoll("windows")
    ok(F._deviceOverride() == nil, "device poll: an unknown pad family is refused")
    shared[D.DEVICE_KEY] = nil
end

print(string.format("audit_test: %d passed, %d failed", pass, failN))
if failN > 0 then os.exit(1) end
