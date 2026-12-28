-- Release 15 polish story 14: the game's own rows on Create World's World Settings feed a game bar's help line (ui/help.lua,
-- ui/hints.lua). Their "?" shows its help in a tooltip the game builds on demand: the screen class's Bindings pair the "?"
-- TextBlock (ObjectName, PropertyName "ToolTipWidget") with a function GetToolTipWidget[_N] (FunctionName) that returns a
-- W_ToolTip3_C that draws Get_CostLabel_Text() (its Description in the game's language). Read at runtime, so no game text or pinned name table is kept here (a game
-- patch that renumbers the functions moves the pairs with them). One scan per screen open: the "?"s under the World
-- Settings panel (look.panel; the first page's are left alone), the widget a pointer or focus rests on (the row's overlay,
-- look.rows; for one outside a row, SAVE WORLD PRESET's, the nearest ancestor that also holds look.save) and the text.
-- While the line shows, a "?" whose text was read is Hidden (it keeps its layout space); restore() puts back what was
-- found. A "?" whose text can't be read stays as it is, with one WARN. No UObject is kept: weak handles and strings.
local BASE = (...):gsub("%.ui%.game%.helprows$", "")
local C = require(BASE .. ".ui.common")

local HR = {}
local TOOLTIP_PROPERTY = "ToolTipWidget"
local FUNCTION_PATTERN = "^GetToolTipWidget_?%d*$" -- only the tooltip getters are ever called, whatever a binding names
local BINDINGS_MAX = 256
local UP_MAX = 16
local TEXT_MAX = 2000

HR.screens = {} -- host -> { path, screen (weak handle), entries, hidden }

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end

local function str(v)
    if type(v) == "string" then return v end
    if v == nil then return nil end
    local ok, s = pcall(function() return v:ToString() end)
    return ok and type(s) == "string" and s or nil
end

local function nameOf(w)
    local ok, n = pcall(function() return w:GetFName():ToString() end)
    return ok and type(n) == "string" and n or nil
end

local function alive(o)
    local ok, yes = pcall(C.alive, o)
    return ok and yes == true
end

-- ---------------------------------------------------------------- pure

-- A tooltip text made ready for the line: nil when it isn't a string with something in it.
function HR.clean(s)
    if type(s) ~= "string" then return nil end
    s = s:sub(1, TEXT_MAX):gsub("\r\n?", "\n"):gsub("%c", function(c) return c == "\n" and c or " " end)
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then return nil end
    return s
end

-- The bindings that give a "?" its tooltip: { { name = <TextBlock>, fn = <function> }, ... }. list: the class's bindings as
-- plain { ObjectName, PropertyName, FunctionName } (strings or FName / FString values).
function HR.tooltipBindings(list)
    local out, seen = {}, {}
    for _, b in ipairs(list) do
        local name, prop, fn = str(b.ObjectName), str(b.PropertyName), str(b.FunctionName)
        if prop == TOOLTIP_PROPERTY and name and name ~= "" and not seen[name] and fn and fn:find(FUNCTION_PATTERN) then
            seen[name] = true
            out[#out + 1] = { name = name, fn = fn }
        end
    end
    return out
end

-- chain: the "?"'s ancestors, nearest first, as names. look: the screen's look table. holdsSave(i): whether the i-th
-- ancestor also holds look.save. Returns in scope (under look.panel), the index of the hover/focus ancestor, the row's name.
function HR.place(chain, look, holdsSave)
    local rows = {}
    for _, r in ipairs(look.rows or {}) do rows[r.row] = true end
    local panelAt, rowAt
    for i, n in ipairs(chain) do
        if not rowAt and rows[n] then rowAt = i end
        if n == look.panel then panelAt = i break end
    end
    if not panelAt then return false end
    if rowAt then return true, rowAt, chain[rowAt] end
    for i = 1, panelAt - 1 do
        if holdsSave(i) then return true, i end
    end
    return true, 1
end

-- ---------------------------------------------------------------- the live screen (game thread)

local function readBindings(screen)
    local arr = screen:GetClass().Bindings
    local n = arr:GetArrayNum()
    if type(n) ~= "number" or n < 1 or n > BINDINGS_MAX then error("its class has " .. tostring(n) .. " bindings", 0) end
    local list = {}
    for i = 1, n do
        local b = arr[i]
        list[i] = { ObjectName = str(b.ObjectName), PropertyName = str(b.PropertyName), FunctionName = str(b.FunctionName) }
    end
    return list
end

local function findWidget(screen, name)
    local ok, w = pcall(C.prop, screen, name)
    if ok and alive(w) then return w end
    local okR, root = pcall(function() return screen.WidgetTree.RootWidget end)
    if not (okR and alive(root)) then return nil end
    return C.namedUnder(root, name)
end

local function ancestors(w)
    local widgets, names = {}, {}
    for _ = 1, UP_MAX do
        local ok, p = pcall(function() return w:GetParent() end)
        if not (ok and alive(p)) then break end
        w = p
        widgets[#widgets + 1] = p
        names[#names + 1] = nameOf(p) or ""
    end
    return widgets, names
end

local function readText(screen, fn)
    C.count()
    local tip = C.call0(screen, fn)
    if not alive(tip) then error("it returned no widget", 0) end
    -- what the tooltip draws: LocalizedText(Description), so other game languages keep their translation
    local s = HR.clean(str(C.call0(tip, "Get_CostLabel_Text")))
    if not s then error("its text is empty or no text", 0) end
    return s
end

local function free(entries)
    for _, e in ipairs(entries or {}) do
        if e.q then pcall(C.free, e.q) end
        if e.area then pcall(C.free, e.area) end
    end
end

-- The entries of the open screen. An entry: { name, row (nil for SAVE WORLD PRESET), help = { en = text } | nil,
-- q, area (weak handles), was (the "?"'s visibility as found, while we hide it) }.
function HR.scan(host, screen)
    local look = C.lookOf(host)
    if not look then return {} end
    local ok, list = pcall(readBindings, screen)
    if not ok then
        C.warnOnce("helprows bindings " .. host, "%s: the game's row help can't be read (%s); its \"?\" stay", host, firstLine(list))
        return {}
    end
    local entries = {}
    for _, b in ipairs(HR.tooltipBindings(list)) do
        local okE, err = pcall(function()
            local q = findWidget(screen, b.name)
            if not q then error("the widget is not there", 0) end
            local widgets, names = ancestors(q)
            local inScope, at, row = HR.place(names, look, function(i) return C.namedUnder(widgets[i], look.save) ~= nil end)
            if not inScope then return end
            local e = { name = b.name, row = row, area = C.ref(widgets[at]), q = C.ref(q) }
            entries[#entries + 1] = e
            local okT, text = pcall(readText, screen, b.fn)
            if not okT then error(text, 0) end
            e.help = { en = text }
        end)
        if not okE then
            C.warnOnce("helprows text " .. host .. " " .. b.name, "%s: the help of the game's \"?\" %s can't be read (%s); it stays", host, b.name, firstLine(err))
        end
    end
    return entries
end

local function hide(e)
    local q = C.deref(e.q)
    if not (q and alive(q)) then return end
    local v = tonumber(q:GetVisibility())
    if v == nil or not C.drawn(v) then return end -- not drawn already: not ours to put back
    C.count(); q:SetVisibility(C.VIS.Hidden)
    e.was = e.was or v
end

-- The entries of host's open screen (screen: the live one), scanned once per screen open, with each readable "?" hidden.
-- again: also hide a "?" drawn again since (the slower tick).
function HR.sync(host, screen, again)
    local ok, path = pcall(C.pathOf, screen)
    if not ok then return {} end
    local st = HR.screens[host]
    -- the path alone can repeat (the class unloaded and loaded again restarts its numbering): the old handle must still resolve
    local fresh = not (st and st.path == path and st.screen and C.deref(st.screen) ~= nil)
    if fresh then
        if st then
            free(st.entries)
            if st.screen then pcall(C.free, st.screen) end
        end
        st = { path = path, screen = C.ref(screen), entries = HR.scan(host, screen), hidden = false }
        HR.screens[host] = st
    end
    if again or not st.hidden then
        for _, e in ipairs(st.entries) do
            if e.help then
                local okH, err = pcall(hide, e)
                if not okH then C.warnOnce("helprows hide " .. host, "%s: hiding a game \"?\" failed: %s", host, firstLine(err)) end
            end
        end
        st.hidden = true
    end
    return st.entries
end

-- The entries already scanned for host (none before a sync); reads nothing, so it is safe inside a hook.
function HR.entries(host)
    local st = HR.screens[host]
    return st and st.entries or {}
end

-- The entries holding keyboard or pad focus, and the one under the pointer (nil for none).
function HR.focusHover(entries)
    local focus, hover
    for _, e in ipairs(entries) do
        local w = C.deref(e.area)
        if w and alive(w) then
            if not focus then
                local ok, yes = pcall(C.call0, w, "HasFocusedDescendants")
                if ok and yes == true then focus = e end
            end
            if not hover then
                local ok, yes = pcall(C.call0, w, "IsHovered")
                if ok and yes == true then hover = e end
            end
        end
    end
    return focus, hover
end

-- Every "?" we hid goes back as it was found (the line or its bar is gone). The texts stay for the next sync.
function HR.restore(host)
    local st = HR.screens[host]
    if not st then return end
    for _, e in ipairs(st.entries) do
        if e.was then
            local ok, err = pcall(function()
                local q = C.deref(e.q)
                if q and alive(q) and tonumber(q:GetVisibility()) == C.VIS.Hidden then C.count(); q:SetVisibility(e.was) end
            end)
            if ok then e.was = nil
            else C.warnOnce("helprows restore " .. host, "%s: putting a game \"?\" back failed: %s", host, firstLine(err)) end
        end
    end
    st.hidden = false
end

function HR._reset() for k in pairs(HR.screens) do HR.screens[k] = nil end end -- unit tests
return HR
