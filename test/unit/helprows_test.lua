-- Unit tests for release 15 polish story 14 (lua/pkg/ui/game/helprows.lua: the game's own rows on World Settings feed a game
-- bar's help line): which bindings count, which "?" is in scope and which widget is hovered for it, the texts (read once
-- per screen open), hiding and putting back each "?", and the faults (a missing widget or binding function, a text that
-- can't be read or is empty: one WARN, that "?" stays). The fake screen uses invented strings only; the in-game proof is
-- run.ps1 -Scenario worldhelp and worldhelp-stock.
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/helprows_test.lua
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."

package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.57.0", floor = "0.1.0" } end
table.insert(package.searchers, 2, function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local f = io.open(path, "r")
    if not f then return "\n\tno file " .. path end
    f:close()
    return assert(loadfile(path)), path
end)

local C = require("nucleus.ui.common")
local warns = {}
C.alive = function(o) return type(o) == "table" and o.dead ~= true end
C.valid = C.alive
C.count = function() end
C.ref = function(o) return { o = o } end
C.deref = function(h) if h and h.o and not h.o.dead and not h.freed then return h.o end return nil end
C.free = function(h) h.freed = true end
local said = {}
C.warnOnce = function(key, fmt, ...) if not said[key] then said[key] = true; warns[#warns + 1] = string.format(fmt, ...) end end

local HR = require("nucleus.ui.game.helprows")

local pass, fail = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else fail = fail + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end

-- ---------------------------------------------------------------- a fake screen
local function ftext(s) return { ToString = function() return s end } end
local function widget(name, parent)
    local w = { name = name, kids = {}, vis = 0, sets = 0 }
    function w:GetFName() return ftext(self.name) end
    function w:GetParent() return self.parent end
    function w:GetChildrenCount() return #self.kids end
    function w:GetChildAt(i) return self.kids[i + 1] end
    function w:GetVisibility() return self.vis end
    function w:SetVisibility(v) self.vis = v; self.sets = self.sets + 1 end
    function w:IsHovered() return self.hovered == true end
    function w:HasFocusedDescendants() return self.focused == true end
    if parent then w.parent = parent; parent.kids[#parent.kids + 1] = w end
    return w
end

local function screenOf(o)
    local root = widget("Root")
    local panel = widget("Overlay_0", root)
    local body = widget("VerticalBox_202", panel)
    local s = { n = o and o.n or 1, calls = {}, w = {} }
    function s:GetFullName() return "CreateServer_C /Engine/Transient.CreateServer_C_" .. self.n end
    s.WidgetTree = { RootWidget = root }
    -- two rows, SAVE WORLD PRESET's block, a first-page "?" outside the panel
    local function row(name, q)
        local r = widget(name, body)
        local hb = widget("HorizontalBox_" .. name, r)
        s.w[name] = r
        s.w[q] = widget(q, hb)
    end
    row("Overlay_28", "TextBlock_57")
    row("Overlay_27", "TextBlock_56")
    local area = widget("NNWorldPresetArea", panel)
    local hb = widget("HorizontalBox_29", area)
    s.w.TextBlock_66 = widget("TextBlock_66", hb)
    widget("Create_1", area)
    s.w.area = area
    local outside = widget("Overlay_9x", root)
    s.w.TextBlock_20 = widget("TextBlock_20", outside)
    local bindings = o and o.bindings or {
        { "CheckBox", "CheckedState", "GetCheckedState" },
        { "TextBlock_57", "ToolTipWidget", "GetToolTipWidget_16" },
        { "TextBlock_56", "ToolTipWidget", "GetToolTipWidget_15" },
        { "TextBlock_66", "ToolTipWidget", "GetToolTipWidget_25" },
        { "TextBlock_20", "ToolTipWidget", "GetToolTipWidget_31" },
    }
    local arr = { GetArrayNum = function() return #bindings end }
    for i, b in ipairs(bindings) do arr[i] = { ObjectName = ftext(b[1]), PropertyName = ftext(b[2]), FunctionName = ftext(b[3]) } end
    s.GetClass = function() if o and o.noClass then error("no class") end return { Bindings = arr } end
    local texts = { GetToolTipWidget_16 = "Invented difficulty help.", GetToolTipWidget_15 = "Invented lobby help.",
        GetToolTipWidget_25 = "Invented preset help.", GetToolTipWidget_31 = "Invented first page help." }
    for k, v in pairs((o and o.texts) or {}) do texts[k] = v end
    for name, text in pairs(texts) do
        s[name] = function()
            s.calls[#s.calls + 1] = name
            if text == false then error("boom " .. name) end
            if text == "none" then return nil end
            -- Description is the English source; the tooltip draws Get_CostLabel_Text (the game's language)
            local drawn = type(text) == "string" and ftext((o and o.drawn and o.drawn[name]) or text) or text
            return { Description = type(text) == "string" and ftext(text) or text, Get_CostLabel_Text = function() return drawn end }
        end
    end
    for name, w in pairs(s.w) do if name:find("TextBlock") then s[name] = w end end
    return s
end
local function reset() HR._reset(); warns = {}; said = {} end
local function byName(entries, n) for _, e in ipairs(entries) do if e.name == n then return e end end end

-- ---------------------------------------------------------------- pure
ok(HR.clean("  a\r\nb\t c  ") == "a\nb  c", "clean", HR.clean("  a\r\nb\t c  "))
ok(HR.clean("") == nil and HR.clean("  \n ") == nil and HR.clean(5) == nil and HR.clean(nil) == nil, "clean refuses nothing")
local tb = HR.tooltipBindings({
    { ObjectName = "a", PropertyName = "ToolTipWidget", FunctionName = "GetToolTipWidget" },
    { ObjectName = "b", PropertyName = "ToolTipWidget", FunctionName = "Quit" },
    { ObjectName = "c", PropertyName = "Text", FunctionName = "GetToolTipWidget_1" },
    { ObjectName = "a", PropertyName = "ToolTipWidget", FunctionName = "GetToolTipWidget_2" },
})
ok(#tb == 1 and tb[1].name == "a" and tb[1].fn == "GetToolTipWidget", "only tooltip bindings to a tooltip getter, once per widget", #tb)

-- ---------------------------------------------------------------- scan, hide, hover, restore
reset()
local s = screenOf()
local e = HR.sync("createServer", s)
ok(#e == 3, "three in scope (the first page's ? is left out)", #e)
local d, l, p = byName(e, "TextBlock_57"), byName(e, "TextBlock_56"), byName(e, "TextBlock_66")
ok(d and d.row == "Overlay_28" and d.help.en == "Invented difficulty help.", "a row's text")
ok(p and p.row == nil and C.deref(p.area) == s.w.area, "SAVE WORLD PRESET's hover widget is the ancestor that holds the button")
ok(s.w.TextBlock_57.vis == 2 and s.w.TextBlock_56.vis == 2 and s.w.TextBlock_66.vis == 2, "their ? are Hidden")
ok(s.w.TextBlock_20.vis == 0, "the first page's ? stays")
s.w.Overlay_27.hovered = true
s.w.Overlay_28.focused = true
local f, h = HR.focusHover(e)
ok(f == d and h == l, "focus and hover by their rows")
local calls = #s.calls
ok(HR.sync("createServer", s) == e and #s.calls == calls, "one read per screen open (stable entries)")
s.w.TextBlock_57.vis = 0
HR.sync("createServer", s)
ok(s.w.TextBlock_57.vis == 0, "the fast tick doesn't look at the ? again")
HR.sync("createServer", s, true)
ok(s.w.TextBlock_57.vis == 2, "the slow tick hides a ? drawn again")
HR.restore("createServer")
ok(s.w.TextBlock_57.vis == 0 and s.w.TextBlock_56.vis == 0 and s.w.TextBlock_66.vis == 0, "restore puts them back as found")
HR.restore("createServer")
ok(s.w.TextBlock_57.sets == 3, "a second restore writes nothing", s.w.TextBlock_57.sets)
HR.sync("createServer", s)
ok(s.w.TextBlock_57.vis == 2 and #s.calls == calls, "the line back: hidden again, no new read")

-- a ? that was not drawn when we came is never written
reset()
s = screenOf()
s.w.TextBlock_57.vis = 1
HR.sync("createServer", s)
HR.restore("createServer")
ok(s.w.TextBlock_57.vis == 1 and s.w.TextBlock_57.sets == 0, "a collapsed ? stays collapsed")

-- a rebuilt screen is read again and the old handles are freed
reset()
local a, b = screenOf(), screenOf({ n = 2 })
local ea = HR.sync("createServer", a)
local oldQ = ea[1].q
local eb = HR.sync("createServer", b)
ok(eb ~= ea and #b.calls == 3 and oldQ.freed == true and b.w.TextBlock_57.vis == 2, "a new screen: read again, hidden again, stale handles dropped")

-- the line shows what the tooltip draws, not the Description behind it
reset()
e = HR.sync("createServer", screenOf({ drawn = { GetToolTipWidget_16 = "Translated difficulty help." } }))
ok(byName(e, "TextBlock_57").help.en == "Translated difficulty help.", "the drawn (localized) text", byName(e, "TextBlock_57").help.en)

-- the same path again after the old screen is gone (its class unloaded and loaded again): read again
reset()
a, b = screenOf(), screenOf()
ea = HR.sync("createServer", a)
oldQ = ea[1].q
ok(HR.entries("createServer") == ea, "entries: the scanned ones, no read")
a.dead = true
eb = HR.sync("createServer", b)
ok(eb ~= ea and #b.calls == 3 and oldQ.freed == true and b.w.TextBlock_57.vis == 2, "same path, another screen: read again", #b.calls)

-- ---------------------------------------------------------------- faults
reset()
s = screenOf({ texts = { GetToolTipWidget_16 = false, GetToolTipWidget_15 = "", GetToolTipWidget_25 = "none" } })
e = HR.sync("createServer", s)
ok(#e == 3 and not byName(e, "TextBlock_57").help and not byName(e, "TextBlock_56").help and not byName(e, "TextBlock_66").help, "unreadable texts give no help")
ok(s.w.TextBlock_57.vis == 0 and s.w.TextBlock_56.vis == 0 and s.w.TextBlock_66.vis == 0, "their ? stay")
ok(#warns == 3, "one WARN each", table.concat(warns, " | "))
HR.sync("createServer", s, true)
ok(#warns == 3 and #s.calls == 3, "no second read or WARN")

reset()
s = screenOf({ texts = { GetToolTipWidget_16 = 5 } })
e = HR.sync("createServer", s)
ok(not byName(e, "TextBlock_57").help and s.w.TextBlock_57.vis == 0 and #warns == 1, "a Description that is no text")

reset()
s = screenOf({ bindings = { { "TextBlock_57", "ToolTipWidget", "GetToolTipWidget_99" }, { "Gone_1", "ToolTipWidget", "GetToolTipWidget_16" },
    { "TextBlock_56", "ToolTipWidget", "GetToolTipWidget_15" } } })
e = HR.sync("createServer", s)
ok(#warns == 2 and s.w.TextBlock_57.vis == 0 and s.w.TextBlock_56.vis == 2, "a missing function and a missing widget: a WARN each, the others work", #warns)

reset()
s = screenOf({ noClass = true })
e = HR.sync("createServer", s)
ok(#e == 0 and #warns == 1 and s.w.TextBlock_57.vis == 0, "bindings unreadable: nothing hidden, one WARN")

reset()
ok(#HR.sync("pauseMenu", screenOf()) == 0, "a screen without a look has no rows")
HR.restore("nothing")

print(("helprows_test: %d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
