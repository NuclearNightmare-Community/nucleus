-- Unit tests for UI design system story 28 (a widget's first draw is its final look): A.preloadTheme / A.preloadThemes
-- (assets.lua) and the redraw of a tab bar whose font or sound was not cached (tabs.lua), no engine.
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/assets_test.lua  (here: MiKTeX's texlua)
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
function NotifyOnNewObject() end
function RegisterHook() return 1, 1 end
function RegisterLoadMapPostHook() end
function FindAllOf() return {} end
function LoopInGameThreadWithDelay() return 1 end
function FName(s) return s end
ModRef = { GetSharedVariable = function() return nil end, SetSharedVariable = function() end }

-- the engine's side: GetAsset answers every path except the ones in `missing`; objects know IsValid
local loaded, missing = {}, {}
local getAssets = 0
local objects = {}
local function obj(path, t) t.IsValid = function() return true end objects[path] = t return t end
obj("/Script/AssetRegistry.Default__AssetRegistryHelpers", {
    GetAsset = function(_, a)
        getAssets = getAssets + 1
        local p = a.PackageName .. "." .. a.AssetName
        if missing[p] then return { IsValid = function() return false end } end
        loaded[p] = (loaded[p] or 0) + 1
        return { IsValid = function() return true end, path = p }
    end,
})
local INVALID = { IsValid = function() return false end }
function StaticFindObject(p) return objects[p] or INVALID end

local C = require("nucleus.ui.common")
local A = require("nucleus.ui.assets")
local theme = require("nucleus.ui.theme")
local X = require("nucleus.ui.text")
local I = require("nucleus.ui.image")
local T = require("nucleus.ui.tabs")
local HI = require("nucleus.ui.hints")
-- strong references stand in for core's weak handles
C.ref, C.deref, C.free = function(o) return { o = o } end, function(h) return h.o end, function() end
C.valid = function(o) return type(o) == "table" and o.IsValid() end
C.isUObject = function(v) return type(v) == "table" end

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function reset() A._reset() loaded = {} missing = {} getAssets = 0 end

-- ---------------------------------------------------------------- A.preloadTheme
for _, name in ipairs({ "nightmare", "polar-night" }) do
    reset()
    local th = theme.themes[name]
    ok(A.preloadTheme(th) == true, name .. ": preloadTheme returns true outside a hook")
    for k in pairs(th.fonts) do
        local s = A.SPEC["font:" .. k]
        ok(loaded[s.pkg .. "." .. s.name] == 1, name .. ": font " .. k .. " loaded once")
    end
    ok(loaded["/Engine/EngineFonts/Roboto.Roboto"] == 1, name .. ": the engine font loaded")
    local sp = th.sound.pressed and A.SPEC["snd:" .. th.sound.pressed]
    ok(sp == nil or loaded[sp.pkg .. "." .. sp.name] == 1, name .. ": the pressed sound loaded")
    local n = getAssets
    A.preloadTheme(th)
    ok(getAssets == n, name .. ": a second preload is cache hits only (no load)")
    ok(A.get("font:" .. th.tabs.font.font, true) ~= nil, name .. ": the tab font is cached for a cache-only read")
end

-- bad input: false, nothing loaded, no raise
reset()
local bads = { { "nil", nil }, { "5", 5 }, { "{}", {} }, { "string", "nightmare" }, { "fonts only", { fonts = {} } },
    { "sound not a table", { fonts = {}, sound = 3 } } }
for _, b in ipairs(bads) do
    local okc, r = pcall(A.preloadTheme, b[2])
    ok(okc and r == false, "bad input " .. b[1] .. ": false, no raise", tostring(r))
end
ok(getAssets == 0, "bad input: nothing loaded")
-- a non-string font key and a non-string sound name are skipped
reset()
ok(A.preloadTheme({ fonts = { [1] = true }, sound = { pressed = 7, hovered = false } }) == true and getAssets == 1, "odd keys: only the engine font loads", getAssets)

-- inside a hook: a no-op returning false
reset()
A.setHookCheck(function() return true end)
ok(A.preloadTheme(theme.themes["polar-night"]) == false and getAssets == 0, "inside a hook: false, nothing loaded")
ok(A.preloadThemes() == false and getAssets == 0, "preloadThemes inside a hook: false, nothing loaded")
A.setHookCheck(function() return false end)
C.inDispatch = 1
ok(A.preloadTheme(theme.themes["polar-night"]) == false and getAssets == 0, "inside core's dispatch: false, nothing loaded")
C.inDispatch = 0

-- a font that can't be loaded: no raise, the rest loads
reset()
local f1 = A.SPEC["font:Medium"]
missing[f1.pkg .. "." .. f1.name] = true
ok(pcall(A.preloadTheme, theme.themes["polar-night"]) and loaded["/Engine/EngineFonts/Roboto.Roboto"] == 1, "a missing font: no raise, the others still load")

-- ---------------------------------------------------------------- a tab bar whose font was not cached
X._liveWidget = function(el) return el.widget end -- the tick redraws on the element's live widget
local function fakeBar(id, themeName)
    local w = {}
    function w:SetTabLook() end
    function w:SetTabText() end
    function w:SetTabEnabled() end
    function w:SetTabFont(f, s) self.font = { f, s } end
    function w:SetSounds(p, h) self.sounds = { p, h } end
    w.Badge = { SetVisibility = function() end }
    w.Plate = { SetPadding = function() end }
    w.Underline = { SetDesiredSizeOverride = function() end }
    local el = { id = id, kind = "tabs", style = { theme = themeName }, selected = "a", tabs = { { id = "a", label = "A", badge = "" } }, items = {} }
    el.items[1] = { tabId = "a", bar = el, ref = { o = w } }
    el.widget = w
    return el, w
end
for _, name in ipairs({ "nightmare", "polar-night" }) do
    local tt = theme.themes[name]
    -- drawn inside a hook with nothing cached: no font yet, a redraw scheduled; the next tick (outside) draws it
    reset()
    local el, w = fakeBar("tb-" .. name, name)
    A.setHookCheck(function() return true end)
    T._restyle(el)
    A.setHookCheck(function() return false end)
    ok(w.font == nil, name .. ": in a hook, not cached: no font on the first draw")
    ok(I._laterKeep() ~= nil, name .. ": a redraw is waiting")
    I._flushLater()
    ok(w.font ~= nil and w.font[2] == tt.tabs.font.size, name .. ": the next UI tick draws the font and size without a hover", w.font and w.font[2])
    ok(w.sounds ~= nil or not tt.sound.pressed, name .. ": and the sounds")
    local first = w.font
    -- a hover (a restyle) leaves the font and size the same
    T._restyle(el)
    ok(w.font == first, name .. ": a restyle after the tick draws the same font and size")
    -- preloaded before the first draw (what create does): the first draw is already final, nothing waits
    reset()
    local el2, w2 = fakeBar("tb2-" .. name, name)
    A.preloadThemes()
    T._restyle(el2)
    ok(w2.font ~= nil and w2.font[2] == tt.tabs.font.size, name .. ": preloaded: the first draw has the final font and size")
    ok(w2.sounds ~= nil or not tt.sound.pressed, name .. ": preloaded: the first draw has the sounds")
    ok(I._laterKeep() == nil, name .. ": nothing left waiting")
end
-- a font that can't be loaded: bounded retries, no loop
reset()
for _, f in pairs(theme.themes["polar-night"].fonts) do missing[f.pkg .. "." .. f.name] = true end
local el3, w3 = fakeBar("tb3", "polar-night")
T._restyle(el3)
for _ = 1, 10 do I._flushLater() end
ok(w3.font == nil and I._laterKeep() == nil and el3.assetTries == 3, "an unloadable font: three redraws, then it stops", tostring(el3.assetTries))

-- ---------------------------------------------------------------- a hint bar whose label font was not cached
do
    reset()
    local bar, built = { id = "hb", fontMiss = true }, 0
    local function rebuild() built = built + 1 end
    HI._fontRetry(bar, rebuild)
    ok(built == 1 and bar.fontMiss == false and bar.fontTries == nil and loaded["/Engine/EngineFonts/Roboto.Roboto"] == 1,
        "hint bar: the tick loads the fonts and builds it again; a clean build resets the tries")
    -- a build that misses again (the font can't be loaded): three tries, then it stops
    local again = { id = "hb2", fontMiss = true }
    local n = 0
    local function rebuildMiss() n = n + 1 again.fontMiss = true end
    for _ = 1, 8 do if again.fontMiss then HI._fontRetry(again, rebuildMiss) end end
    ok(n == 3, "hint bar: an unloadable font is retried three times, then left", n)
    -- a raising rebuild is caught (one WARN), never escapes
    local raiser = { id = "hb3", fontMiss = true }
    ok(pcall(HI._fontRetry, raiser, function() error("boom") end), "hint bar: a raising rebuild is caught")
end

print(string.format("assets_test: %d passed, %d failed", pass, failN))
if failN > 0 then os.exit(1) end
