-- Unit tests for UI design system story 49 (hint bars: every keyboard key as a glyph), no engine:
--   * theme.parseKb: one key, combos (case-insensitive), story 39's names, the short forms, and every refusal
--   * every glyph texture theme.lua names has its PNG in art/glyphs, every PNG is 128x128 and listed in the README
--   * the key list is complete for what the story promises (letters, digits, F1-F12, arrows, modifiers, editing keys)
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/hints_keys_test.lua  (here: MiKTeX's texlua)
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

local pass, failN = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else failN = failN + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end
local function keysOf(v) local k, why = TH.parseKb(v) return k and table.concat(k, "+") or nil, why end

-- parseKb: accepted
for v, want in pairs({
    del = "delete", DEL = "delete", f5 = "f5", F12 = "f12", k = "k", K = "k", ["9"] = "9",
    ["shift+del"] = "shift+delete", ["Shift+Del"] = "shift+delete", ["ctrl+f"] = "ctrl+f", ["ctrl+shift+k"] = "ctrl+shift+k",
    shiftdel = "shift+delete", ctrlf = "ctrl+f", f1 = "f1", f2 = "f2", esc = "escape", pgup = "page_up", page_down = "page_down",
    plus = "plus", ["shift+plus"] = "shift+plus", up = "arrow_up", numpad_enter = "numpad_enter", slash_back = "slash_back",
    ["alt+tab"] = "alt+tab", space = "space", ["ctrl+alt+delete"] = "ctrl+alt+delete",
}) do
    local got, why = keysOf(v)
    ok(got == want, "parseKb accepts " .. v, tostring(got) .. " / " .. tostring(why))
end
-- parseKb: refused, each with a reason
for _, bad in ipairs({ "", "+", "a+", "+a", "a++b", "a+b+c+d", "a+a", "shift+shift", "del+delete", "nope", "shiftdel+a", "del ", " del",
    "a b", "a-b", "shift+", "ctrl+x+", ("a"):rep(41), "a\0b", "é", "+++" }) do
    local got, why = keysOf(bad)
    ok(got == nil and type(why) == "string" and #why > 0, "parseKb refuses " .. string.format("%q", bad):sub(1, 24), got)
end
for _, bad in ipairs({ 5, true, {}, function() end }) do
    local got, why = TH.parseKb(bad)
    ok(got == nil and why == "not a string", "parseKb refuses type " .. type(bad))
end
ok(select(2, TH.parseKb("nope")) == "unknown key 'nope'", "parseKb names the unknown key", select(2, TH.parseKb("nope")))
ok(select(2, TH.parseKb("a\1b")) == "unknown key 'a?b'", "parseKb never echoes control bytes", select(2, TH.parseKb("a\1b")))
ok(select(2, TH.parseKb(("a"):rep(21))) == "unknown key '?'", "parseKb shortens a long unknown key", select(2, TH.parseKb(("a"):rep(21))))
ok(select(2, TH.parseKb("a+b+c+d")) == "at most 3 keys", "parseKb: too many keys", select(2, TH.parseKb("a+b+c+d")))
-- a result is a copy: changing it never changes the legacy table
local k1 = TH.parseKb("shiftdel") k1[1] = "x"
ok(keysOf("shiftdel") == "shift+delete", "parseKb returns a fresh list for a legacy name")

-- the key list is complete
local function has(k) return TH.keyGlyphs[k] ~= nil end
for c in ("abcdefghijklmnopqrstuvwxyz0123456789"):gmatch(".") do ok(has(c), "key list has " .. c) end
for i = 1, 12 do ok(has("f" .. i), "key list has f" .. i) end
for _, k in ipairs({ "arrow_up", "arrow_down", "arrow_left", "arrow_right", "shift", "ctrl", "alt", "tab", "space", "enter", "escape",
    "backspace", "delete", "insert", "home", "end", "page_up", "page_down", "capslock", "numpad_enter", "numpad_plus", "plus", "minus",
    "comma", "period", "slash_forward", "slash_back", "semicolon", "quote", "apostrophe", "bracket_open", "bracket_close", "tilde", "equals" }) do
    ok(has(k), "key list has " .. k)
end
for k, tex in pairs(TH.keyGlyphs) do ok(TH.keyLabels[k] ~= nil, "a chip label for " .. k) ok(tex:find("^keyboard_[%l%d_]+$") ~= nil, "texture name of " .. k, tex) end
for a, k in pairs(TH.keyAliases) do ok(has(k), "alias " .. a .. " -> a real key", k) ok(not has(a), "alias " .. a .. " is not also a key") end

-- the art folder
local function readAll(path) local f = io.open(path, "rb") if not f then return nil end local s = f:read("a") f:close() return s end
local readme = readAll(ROOT .. "/art/glyphs/README.md") or ""
for _, n in ipairs(TH.allGlyphNames) do
    local png = readAll(ROOT .. "/art/glyphs/" .. n .. ".png")
    ok(png ~= nil, "art/glyphs/" .. n .. ".png exists")
    if png then
        local w, h = string.unpack(">I4I4", png, 17)
        ok(png:sub(2, 4) == "PNG" and w == 128 and h == 128, n .. ".png is a 128x128 PNG", w .. "x" .. h)
    end
end
ok(readme:find("Keyboard & Mouse/Double", 1, true) and readme:find("`delete`", 1, true) ~= nil, "the README lists the keyboard set and where it came from")
ok(readme:find("CC0", 1, true) ~= nil, "the README names the licence")
ok(#TH.allGlyphNames >= 100, "the whole set ships", #TH.allGlyphNames)
local seen = {}
for _, n in ipairs(TH.allGlyphNames) do ok(not seen[n], "no duplicate glyph name " .. n) seen[n] = true end
for _, n in ipairs(TH.glyphNames) do ok(seen[n], "the core set is in allGlyphNames: " .. n) end
ok(#TH.glyphNames == 14, "only the core 14 are preloaded", #TH.glyphNames)

print(string.format("hints_keys_test: %d passed, %d failed", pass, failN))
if failN > 0 then os.exit(1) end
