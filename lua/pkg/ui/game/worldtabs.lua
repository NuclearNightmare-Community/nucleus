-- Game update V8.3.3 story 13 (features ui.game.worldTabs, .badge, .reset, .keys, .theme): core.ui.game.worldTabs adopts the
-- game's own tab bar on Create World instead of drawing one. V8.3.3's screen has its own bar (UNNWorldSettingsBar
-- "NNWorldSettingsTabs": the tabs Expedition, Crew, Enemies and Supplies; Groups[i] is the VerticalBox shown for tab i, new
-- widgets with new names at every open), so core.ui.game.tabs, which draws a second bar and cannot name the groups, stays for
-- older screens and this module serves this one. Exposed as core.ui.game.worldTabs:
--   create{ id, onSelect, onReset, keys, theme, othersTab } -> handle
--   select(handle, id)          the game's own tab, without onSelect
--   selected(handle) -> id
--   setBadge(handle, id, text|nil)   a short text after the game's tab label (0 to 8 bytes)
--   setMarker(handle, id, on)   the changed marker: a dot in the theme's custom colour left of the tab's label (release 15 polish story 9)
--   setKeys(handle, bool)       LB/RB and Q/E on or off
--   askReset(handle) -> boolean core's reset confirm for the shown tab (X does the same)
--   remove(handle)
--   stats()
--
-- Tab ids are expedition, crew, enemies and supplies: the tab's index in the bar's Tabs and Groups. onSelect(id, how) runs
-- through C.callDependent after the player changed tab ("click": the game's own button, seen on a 100 ms poll of which
-- Groups[i] is drawn; "keys": LB/RB, Q/E); never for the open's first tab (the selection follows the game) and not for what select
-- asked for itself (a player's click right after still runs it). The bar is found by its name NNWorldSettingsTabs once per open
-- (a weak handle after that; never a group by name). With no bar on the open screen the calls that need it do nothing, and the
-- lookup (about every second after the first misses) logs one WARN per open after about twenty misses.
--
-- Placing (feature ui.place.tab): an element placed { host = "createServer", container = "VerticalBox_202", at = "end", tab = <id> }
-- is put into that tab's group box, after the game's rows there, in creation order (after, before and index name children of the
-- container, so inside a group they are ignored), shown only on that tab, on every open. An element naming no tab, or one that
-- is not a tab here (one WARN per element), joins othersTab when create names one, else stays after the groups in the container
-- (shown on every tab) as before. Another mod's element (its own Lua state) is moved the same way by the tab it publishes
-- (ui/game/tabs.lua GT._otherTab). The group boxes are the game's: core only adds and removes its own widgets in them; a game
-- row is never moved or hidden, and written only as the next paragraph says.
--
-- One left edge (game update V8.3.3 story 15): a marker row (row.create{ marker }) reserves the theme's marker column before its
-- label, which put its label right of the game's own labels in the same tab (the 43 stagger). While a group holds a marker
-- row, the left padding of each game row's label in that group (its slot's Padding.Left; the rows and labels are the host
-- table's, ui/common.lua CREATESERVER_LOOK) grows by that column, so the dots live in a left gutter and the labels of a
-- tab share one edge. A row that starts with a check box (Crew's, and some in the other tabs) is left alone: its label sits in the
-- check box's content slot (VM, story 15: no readable padding there) and its edge is the box's, so audit rule R11 judges such rows
-- among themselves. Each label's padding is recorded first (once per label, however often the group is polled) and written
-- back when the group holds no marker row, on remove, on a closed or lost screen and at unload; a group with no marker row
-- is never written. Audit rule R11 (ui/debug.lua) checks the result.
--
-- Badge: setBadge puts "<the game's label> <text>" on the game's tab label (its first TextBlock), the label's own text recorded
-- first and written back by setBadge(h, id, nil), remove, a closed or lost screen and the mod's unload.
--
-- Marker (release 15 polish story 9, feature ui.game.worldTabs.marker, DESIGN C25): setMarker(h, id, true) adds an Image widget of
-- core's (an 8-unit dot in the theme's marker.color) to the Overlay that holds the game's tab (label and selection marker), centred
-- in the theme.marker.column units just left of the label's text, in every theme. The label itself is never touched (its text
-- stays centred, as in the other tabs); the dot's own slot is padded to sit left of the text, from the label's desired width,
-- and follows a text change (a badge) at the next poll. It goes with setMarker(h, id, false), remove, a closed or lost screen
-- and unload. Drawn on the poll; a theme change recolours it.
--
-- Keys and reset (ui/tabs.lua, the native preprocessor): the bar registers there as a bar with no widgets of its own (T._virtual),
-- so LB/RB and Q/E step the game's tab with wrap (the game's bar takes neither: V8.3.3) and X or Shift+Delete asks the
-- confirm of core 59 for the shown tab, with the same drop rules (a core window open, a text box typing, the Settings
-- overlay). create's onReset(handle, tabId) runs after RESET TAB; with no custom value shown on the tab, nothing opens. The count is
-- the marker rows (row.create{ marker }) and game grid items whose dot shows and whose widget chain is drawn.
--
-- Focus follows the keys only (release 15 polish story 20; never a click or select): LB/RB or Q/E from a focused tab button
-- focuses the shown tab's button; from a row, the new tab's first setting that can take focus, on the following key ticks
-- (the shown tab's button when none does). Focus anywhere else stays.
--
-- Theme (feature ui.game.worldTabs.theme): theme = <theme name> | nil names the screen's theme once, as game.tabs.create's
-- does (ui/game/look.lua: GL.own); core's own state restyles the game's widgets. No tab bar of core is drawn.
local BASE = (...):gsub("%.ui%.game%.worldtabs$", "")
local C = require(BASE .. ".ui.common")
local X = require(BASE .. ".ui.text")
local T = require(BASE .. ".ui.tabs")
local G = require(BASE .. ".ui.game")
local GL = require(BASE .. ".ui.game.look")
local HL = require(BASE .. ".ui.help") -- UI design system story 50
local GT = require(BASE .. ".ui.game.tabs")
local A = require(BASE .. ".ui.assets")

---@class Nucleus.Ui.WorldTabsCreateOpts
---@field id string the bar's id (one per Lua state)
---@field onSelect? fun(id: string, how: string) runs after the player changed tab ("click", "keys"), never for the open's first tab
---@field onReset? fun(handle: table, tabId: string) runs after RESET TAB
---@field keys? boolean LB/RB and Q/E step the game's tab (default true)
---@field theme? "nightmare"|"polar-night" the screen's theme, one value per host
---@field othersTab? string "expedition", "crew", "enemies" or "supplies": the tab elements naming none join

---@class Nucleus.Ui.GameWorldTabs
local WT = {}
WT.HOST, WT.CONTAINER, WT.BAR = "createServer", "VerticalBox_202", "NNWorldSettingsTabs"
WT.TABS = { { id = "expedition", label = "EXPEDITION" }, { id = "crew", label = "CREW" },
    { id = "enemies", label = "ENEMIES" }, { id = "supplies", label = "SUPPLIES" } }
local HOST, CONTAINER, BAR = WT.HOST, WT.CONTAINER, WT.BAR
local TAB_N = #WT.TABS
local RETRY_MAX = 200 -- polls a skipped Select() is asked again (story 40)
local INDEX = {}
for i, t in ipairs(WT.TABS) do INDEX[t.id] = i end
local TAB_LIST = "expedition, crew, enemies, supplies"
local BADGE_MAX = 8
local POLL_MS = 100
local MISS_FAST, MISS_EVERY, MISS_WARN = 5, 10, 20 -- bar not found: tried every call at first, then every 10th; one WARN at the 20th
local EXPECT_POLLS = 8 -- a tab we asked the game for: polls to wait before following the game instead
local LABEL_WALK = 24  -- widgets looked at for a tab's label
local FOCUS_TICKS = 5  -- story 20: key ticks a new tab's first setting is tried before its tab button is focused
local FOCUS_WALK = 256 -- story 20: widgets looked at for that setting
-- story 20: the widget classes a setting is focused on (subclasses count: a CommonUI button's inner button is a Button)
local CONTROL_CLASSES = { "/Script/UMG.Button", "/Script/UMG.CheckBox", "/Script/UMG.Slider", "/Script/UMG.EditableText",
    "/Script/UMG.EditableTextBox", "/Script/UMG.SpinBox", "/Script/UMG.ComboBoxString" }

local CREATE_KEYS = { id = true, onSelect = true, onReset = true, keys = true, theme = true, othersTab = true }
local KEY_LIST = "id, keys, onReset, onSelect, othersTab, theme"

local recs = {}   -- id -> rec
WT.handleOf = setmetatable({}, { __mode = "k" })
local S = { dots = 0, dotRemoves = 0, polls = 0, syncs = 0, clicks = 0, keySelects = 0, arranges = 0, moved = 0, misses = 0, badges = 0, restores = 0, faces = 0, faceRestores = 0, edges = 0, edgeRestores = 0, skips = 0, frames = 0, frameMs = 0 }
local started = false -- the screen ticker, the open and close watcher and the poll loop of this Lua state
local loopHandle = nil
local frameHandle = nil -- story 18: the every-frame look loop, only while tab faces are recorded

local function pre(fn) return C.UI .. ".game.worldTabs." .. fn end
local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
local function nameOf(w)
    local ok, n = pcall(function() return w:GetFName():ToString() end)
    return ok and type(n) == "string" and n or nil
end
local function classNameOf(w)
    local ok, n = pcall(function() return w:GetClass():GetFName():ToString() end)
    return ok and type(n) == "string" and n or nil
end
local function childrenOf(w)
    local out = {}
    if not w then return out end
    local okN, n = pcall(function() return w:GetChildrenCount() end)
    for i = 0, (okN and tonumber(n) or 0) - 1 do
        local okC, c = pcall(function() return w:GetChildAt(i) end)
        if okC and C.valid(c) then out[#out + 1] = c end
    end
    return out
end
local function addrOf(w)
    local ok, a = pcall(function() return w:GetAddress() end)
    return ok and a or nil
end

-- ---------------------------------------------------------------- pure

-- Whether a bar search that missed `miss` times is tried again on this call (every call at first, then every 10th).
function WT._due(miss)
    return miss <= MISS_FAST or (miss - MISS_FAST) % MISS_EVERY == 0
end

-- The first group (1 to 4) that is drawn (not Collapsed, not Hidden), or nil. groups: index -> widget.
function WT._shownIndex(groups)
    for i = 1, TAB_N do
        local g = groups[i]
        if g ~= nil then
            local ok, v = pcall(function() return g:GetVisibility() end)
            if ok and C.drawn(tonumber(v) or 1) then return i end
        end
    end
    return nil
end

-- The text a tab label shows with a badge.
function WT._badgeText(orig, badge) return tostring(orig) .. " " .. tostring(badge) end

-- Where an element placed with place.tab (nil: none) goes: the group index (1 to 4), 0 for the container itself, and a flag
-- when the tab named is not one of ours (the element then follows othersTab). Pure.
function WT._targetOf(tab, othersTab)
    if tab ~= nil then
        local i = INDEX[tab]
        if i then return i, false end
        if othersTab then return INDEX[othersTab], true end
        return 0, true
    end
    if othersTab then return INDEX[othersTab], false end
    return 0, false
end

-- create's validation (pure; raises "<p>: ..."). Returns a table { id, onSelect, onReset, keys, theme, othersTab }.
function WT._validCreate(opts, extra, p)
    if type(opts) ~= "table" then C.fail("%s: expected a table { %s }, got %s", p, KEY_LIST, C.describe(opts)) end
    if extra > 0 then C.fail("%s: expected 1 argument (a table), got %d", p, 1 + extra) end
    for k in pairs(opts) do
        if not CREATE_KEYS[k] then C.fail("%s: unknown key %s (valid: %s)", p, C.describe(k), KEY_LIST) end
    end
    local id = X._validId(opts.id, "game.worldTabs.create")
    if opts.onSelect ~= nil and type(opts.onSelect) ~= "function" then C.fail("%s: onSelect must be a function or nil, got %s", p, C.describe(opts.onSelect)) end
    if opts.onReset ~= nil and type(opts.onReset) ~= "function" then C.fail("%s: onReset must be a function or nil, got %s", p, C.describe(opts.onReset)) end
    if opts.keys ~= nil and type(opts.keys) ~= "boolean" then C.fail("%s: keys must be a boolean or nil, got %s", p, C.describe(opts.keys)) end
    local theme = GT._validTheme(opts.theme, p)
    local others = opts.othersTab
    if others ~= nil and (type(others) ~= "string" or not INDEX[others]) then
        C.fail("%s: othersTab must be one of %s or nil, got %s", p, TAB_LIST, C.describe(others))
    end
    return { id = id, onSelect = opts.onSelect, onReset = opts.onReset, keys = opts.keys ~= false, theme = theme, othersTab = others }
end

-- setBadge's text: nil or "" (none) or a string of up to 8 bytes of valid UTF-8 (pure; raises).
function WT._validBadge(v, p)
    if v == nil then return nil end
    if type(v) ~= "string" then C.fail("%s: text must be a string or nil, got %s", p, C.describe(v)) end
    if #v > BADGE_MAX then C.fail("%s: text is %d bytes, 0 to %d allowed", p, #v, BADGE_MAX) end
    if not utf8.len(v) then C.fail("%s: text is not valid UTF-8", p) end
    if v:find("%c") then C.fail("%s: text must not hold control characters", p) end
    if v == "" then return nil end
    return v
end

-- ---------------------------------------------------------------- the game's bar (game thread)

-- Text read from another mod's shared variable, for a log line: at most 32 bytes, anything outside [%w_.-] shown as '?'.
local function safeLog(v)
    return (tostring(v):sub(1, 32):gsub("[^%w_.%-]", "?"))
end
WT._safeLog = safeLog

-- The number of entries of a TArray read from the bar (GetArrayNum, else counted up to 16).
local function arrayCount(arr)
    local ok, n = pcall(function() return arr:GetArrayNum() end)
    if ok and tonumber(n) then return tonumber(n) end
    local c = 0
    for i = 1, 16 do
        local okE, e = pcall(function() return arr[i] end)
        if okE and e ~= nil then c = i else break end
    end
    return c
end

-- The open's state is dropped when the screen is a new one (its widgets went with the old one).
local function newOpen(rec, sp)
    rec.openPath, rec.miss, rec.lastCount, rec.dirty = sp, 0, nil, true
    rec.retry, rec.retryN = nil, nil
    rec.expect, rec.focusMove = nil, nil
    if rec.items then
        for k, it in pairs(rec.items) do if k ~= "path" and it.ref then pcall(C.free, it.ref) end end
        rec.items = nil
    end
    for _, a in pairs(rec.applied) do if a.ref then pcall(C.free, a.ref) end end
    rec.applied = {}
    for _, a in pairs(rec.edge or {}) do if a.ref then pcall(C.free, a.ref) end end -- the old screen's labels went with it
    rec.edge, rec.edgeSt = {}, {}
end

-- The game's tab bar on the open screen s (valid only in this call), or nil. Found by its name once per open, then by its weak
-- handle; a miss is tried again later (throttled) and warned once per open.
local function barOf(rec, s)
    local sp = C.pathOf(s)
    if rec.openPath ~= sp then newOpen(rec, sp) end
    rec.miss = rec.miss or 0
    local walk = rec.miss == 0 or WT._due(rec.miss)
    if walk then
        local ok, w = pcall(X._namedOf, HOST, s, BAR, true)
        if ok and w and C.valid(w) then
            rec.miss = 0
            if rec.layoutOpen ~= sp then -- once per open: the bar must hold four tabs and four groups
                rec.layoutOpen = sp
                local okL, nG, nT = pcall(function() return arrayCount(w.Groups), arrayCount(w.Tabs) end)
                if okL and (nG ~= TAB_N or nT ~= TAB_N) then
                    C.warnOnce("worldtabs layout " .. rec.id .. "|" .. sp, "game world tab bar '%s': the game's bar has %s groups and %s tabs, not %d; the layout changed, tabs past the first %d are not served", rec.id, tostring(nG), tostring(nT), TAB_N, TAB_N)
                end
            end
            return w
        end
        S.misses = S.misses + 1
    end
    rec.miss = rec.miss + 1
    if rec.miss >= MISS_WARN then
        C.warnOnce("worldtabs bar " .. rec.id .. "|" .. sp, "game world tab bar '%s': the %s screen has no %s; its calls do nothing on this open", rec.id, HOST, BAR)
    end
    return nil
end
WT._barOf = barOf

-- The bar's four group boxes: index -> widget (a missing one is nil).
local function groupsOf(bar)
    local out = {}
    local ok, gs = pcall(function() return bar.Groups end)
    if not (ok and gs ~= nil) then return out end
    for i = 1, TAB_N do
        local okG, g = pcall(function() return gs[i] end)
        if okG and C.valid(g) then out[i] = g end
    end
    return out
end
WT._groupsOf = groupsOf

local function tabWidget(bar, i)
    local ok, t = pcall(function() return bar.Tabs[i] end)
    if ok and C.valid(t) then return t end
    return nil
end

-- Game update V8.3.3 story 40 (story 27's F27-2): the game's Select() runs a loop over the bar's Groups and Tabs that reads
-- through each element, and a null one crashed the game (access violation, V8.3.3). The bar is ready when it and every one
-- of its TAB_N groups and tabs is alive (KismetSystemLibrary:IsValid as a UFunction, via C.alive; a null entry reads as
-- nil). Returns true, or false and which part is not.
local function barReady(bar)
    if not C.alive(bar) then return false, "the bar" end
    local okG, gs = pcall(function() return bar.Groups end)
    local okT, ts = pcall(function() return bar.Tabs end)
    if not (okG and gs ~= nil and okT and ts ~= nil) then return false, "its Groups or Tabs" end
    -- the game's loop runs over the whole array, so a layout with more than TAB_N entries is checked to its end (at most 16)
    local n = math.min(16, math.max(TAB_N, arrayCount(gs), arrayCount(ts)))
    for i = 1, n do
        local okG, g = pcall(function() return gs[i] end)
        if not (okG and C.alive(g)) then return false, "Groups[" .. i .. "]" end
        local okT, t = pcall(function() return ts[i] end)
        if not (okT and C.alive(t)) then return false, "Tabs[" .. i .. "]" end
    end
    return true
end
WT._barReady = barReady

-- Asks the game for tab id (its own Select()). Returns true when the call went through; a bar that is not ready (being
-- opened or rebuilt) is skipped, logged once, and the id is kept in rec.retry for the next poll.
local function selectGame(rec, id)
    local s = G._poll(HOST)
    if not s then return false end
    local bar = barOf(rec, s)
    if not bar then return false end
    local ready, what = barReady(bar)
    if not ready then
        rec.retry = id
        S.skips = S.skips + 1
        C.warnOnce("worldtabs notready " .. rec.id .. "|" .. tostring(rec.openPath), "game world tab bar '%s': %s is not alive yet (the bar is being opened or rebuilt); the game's Select() is skipped and retried at the next poll", rec.id, what)
        return false
    end
    rec.retry, rec.retryN = nil, nil
    local tab = tabWidget(bar, INDEX[id])
    if not tab then
        C.warnOnce("worldtabs notab " .. rec.id, "game world tab bar '%s': the bar has no tab widget %d; the game's tab was not changed", rec.id, INDEX[id])
        return false
    end
    local ok, err = pcall(function() C.count(); tab:Select() end)
    if not ok then
        C.warnOnce("worldtabs select " .. rec.id, "game world tab bar '%s': the game's Select() failed: %s", rec.id, firstLine(err))
        return false
    end
    return true
end

local function fireSelect(rec, id, how)
    if type(rec.onSelect) ~= "function" then return end
    local ok, err = C.callDependent(rec.onSelect, id, how)
    if not ok and not rec.warnedSelect then
        rec.warnedSelect = true
        C.log.warn("game world tab bar '%s' onSelect: %s", rec.id, firstLine(err))
    end
end

-- ---------------------------------------------------------------- focus follows the keys (story 20)

-- A flag of a widget; one that can't be read counts as false.
local function flag(w, fn)
    local ok, v = pcall(C.call0, w, fn)
    return ok and v == true
end

local function isControl(w)
    for _, path in ipairs(CONTROL_CLASSES) do
        if C.isA(w, path) then
            local ok, v = pcall(C.prop, w, "IsFocusable")
            return not (ok and v == false)
        end
    end
    return false
end

-- The first drawn, enabled control under w, in child order (a panel's children, a user widget's tree), or nil. A row's
-- reset dot (MarkBtn) is never taken: A on it would reset the value.
local function firstControl(w, left)
    left[1] = left[1] - 1
    if left[1] < 0 or nameOf(w) == "MarkBtn" then return nil end
    local okV, vis = pcall(function() return tonumber(w:GetVisibility()) end)
    if not (okV and vis and C.drawn(vis)) then return nil end
    local okE, on = pcall(C.call0, w, "GetIsEnabled")
    if okE and on == false then return nil end
    if isControl(w) then return w end
    local kids = childrenOf(w)
    if #kids == 0 then
        local okT, root = pcall(function() return w.WidgetTree.RootWidget end)
        if okT and C.valid(root) then kids = { root } end
    end
    for _, c in ipairs(kids) do
        local found = firstControl(c, left)
        if found then return found end
    end
    return nil
end
WT._firstControl = function(w) return firstControl(w, { FOCUS_WALK }) end

local function setFocus(rec, w)
    local ok, err = pcall(function() C.count(); w:SetKeyboardFocus() end)
    if not ok then C.warnOnce("worldtabs focus " .. rec.id, "game world tab bar '%s': moving focus with the tab failed: %s", rec.id, firstLine(err)) end
end

-- Where keyboard or pad focus is, as far as the keys care: "tab" (one of the bar's buttons), "row" (inside one of its
-- groups) or nil.
local function focusPlace(bar)
    for i = 1, TAB_N do
        local t = tabWidget(bar, i)
        if t and flag(t, "HasKeyboardFocus") then return "tab" end
    end
    for _, g in pairs(groupsOf(bar)) do
        if flag(g, "HasFocusedDescendants") then return "row" end
    end
    return nil
end

local function placeNow(rec)
    local s = G._poll(HOST)
    local bar = s and barOf(rec, s)
    if not bar then return nil end
    return focusPlace(bar)
end

-- The keys showed tab idx: from a tab button focus moves to the new one at once; from a row it is left to moveFocus
-- (the new group has only just been made visible).
local function followKeys(rec, from, idx)
    rec.focusMove = nil
    if from == "row" then
        rec.focusMove = { idx = idx, path = rec.openPath, ticks = 0 }
    elseif from == "tab" then
        local s = G._poll(HOST)
        local bar = s and barOf(rec, s)
        local tab = bar and tabWidget(bar, idx)
        if tab then setFocus(rec, tab) end
    end
end

-- One key tick of a pending move from a row. Dropped when the screen went, or focus is no longer in a group (the player
-- moved it). After FOCUS_TICKS ticks with no setting focused, the shown tab's button takes it.
local function moveFocus(rec)
    local m = rec.focusMove
    if not m then return end
    local s = G._poll(HOST)
    local bar = s and m.path == C.pathOf(s) and barOf(rec, s)
    if not bar or focusPlace(bar) ~= "row" then rec.focusMove = nil return end
    local groups = groupsOf(bar)
    local shown = WT._shownIndex(groups)
    m.ticks = m.ticks + 1
    local g = shown == m.idx and groups[shown]
    if g then
        if flag(g, "HasFocusedDescendants") then rec.focusMove = nil return end
        local w = WT._firstControl(g)
        if w then
            setFocus(rec, w)
            -- the tabs share one scroll box: the old tab's offset may leave this setting out of sight
            local ok, err = pcall(function()
                local scroll = X._gameBox(HOST, s, CONTAINER):GetParent()
                if classNameOf(scroll) == "ScrollBox" then C.count(); scroll:ScrollWidgetIntoView(w, false, 0, 0) end
            end)
            if not ok then C.warnOnce("worldtabs focus scroll " .. rec.id, "game world tab bar '%s': scrolling the focused setting into view failed: %s", rec.id, firstLine(err)) end
            if flag(g, "HasFocusedDescendants") then rec.focusMove = nil return end
        end
    end
    if m.ticks >= FOCUS_TICKS then
        rec.focusMove = nil
        local tab = shown and tabWidget(bar, shown)
        if tab then setFocus(rec, tab) end
    end
end

-- ---------------------------------------------------------------- badges on the game's tab labels

-- The first TextBlock inside a tab button (a bounded walk), or nil.
local function labelOf(tabW)
    local queue, head = { tabW }, 1
    while queue[head] and head <= LABEL_WALK do
        local w = queue[head]
        head = head + 1
        if classNameOf(w) == "TextBlock" then return w end
        for _, c in ipairs(childrenOf(w)) do queue[#queue + 1] = c end
    end
    return nil
end

local function textOf(label)
    local ok, t = pcall(function() return label:GetText():ToString() end)
    return ok and type(t) == "string" and t or nil
end

-- Puts a label's original text back (when the label is still alive) and forgets the record.
local function restoreBadge(rec, id)
    local a = rec.applied[id]
    if not a then return end
    rec.applied[id] = nil
    local okD, w = pcall(C.deref, a.ref)
    if okD and w and C.alive(w) then
        local ok, err = pcall(function() C.count(); w:SetText(FText(a.orig)) end)
        if ok then S.restores = S.restores + 1
        else C.warnOnce("worldtabs restore " .. rec.id, "game world tab bar '%s': putting a tab's label back failed: %s", rec.id, firstLine(err)) end
    end
    if a.ref then pcall(C.free, a.ref) end
end
local function restoreBadges(rec)
    for _, t in ipairs(WT.TABS) do restoreBadge(rec, t.id) end
end
WT._restoreBadges = restoreBadges

-- Draws rec's badges on the open screen's tab labels (bar: the game's bar now); verify: also read each label back (a game that
-- wrote its label again is followed, not overwritten with a stale original).
local function applyBadges(rec, bar, verify)
    for i, t in ipairs(WT.TABS) do
        local want = rec.badges[t.id]
        local a = rec.applied[t.id]
        if a and a.path ~= rec.openPath then
            if a.ref then pcall(C.free, a.ref) end
            rec.applied[t.id], a = nil, nil
        end
        if want == nil then
            if a then restoreBadge(rec, t.id) end
        else
            local ok, err = pcall(function()
                local label = nil
                if not a or a.badge ~= want then
                    local tab = tabWidget(bar, i)
                    label = tab and labelOf(tab)
                    if not label then
                        C.warnOnce("worldtabs label " .. rec.id .. "|" .. t.id .. "|" .. tostring(rec.openPath), "game world tab bar '%s': tab '%s' has no label to put a badge on", rec.id, t.id)
                        return
                    end
                    local orig = a and a.orig or textOf(label)
                    if not orig then return end
                    local shown = WT._badgeText(orig, want)
                    C.count(); label:SetText(FText(shown))
                    if a and a.ref then pcall(C.free, a.ref) end
                    rec.applied[t.id] = { ref = C.ref(label), orig = orig, shown = shown, badge = want, path = rec.openPath }
                    S.badges = S.badges + 1
                elseif verify then
                    local w = C.deref(a.ref)
                    if w and C.alive(w) then
                        local cur = textOf(w)
                        if cur and cur ~= a.shown then -- the game wrote its label again: follow it
                            a.orig = cur
                            a.shown = WT._badgeText(cur, want)
                            C.count(); w:SetText(FText(a.shown))
                        end
                    end
                end
            end)
            if not ok then C.warnOnce("worldtabs badge " .. rec.id, "game world tab bar '%s': drawing a badge failed: %s", rec.id, firstLine(err)) end
        end
    end
end

-- ---------------------------------------------------------------- one left edge (story 15)

local EDGE_WALK = 16     -- widgets looked at for a game row's label
local MARKER_FALLBACK = 16 -- theme.marker.column when no theme can be read

-- ---------------------------------------------------------------- the changed marker (release 15 polish story 9)

local DOT = 8
local H_CENTER, V_CENTER = 2, 2
local ROUNDED, HALF_HEIGHT = 4, 1 -- ESlateBrushDrawType::RoundedBox, ESlateBrushRoundingType::HalfHeightRadius

local function markerStyle()
    local th = C.TH.themes[C.themeNameOfHost(HOST)]
    local m = th and th.marker
    local c = m and m.color
    if c and tonumber(c.r) and tonumber(c.g) and tonumber(c.b) and tonumber(c.a) then
        local col = tonumber(m.column)
        return c, (col and col > DOT and col < 200) and col or MARKER_FALLBACK, C.themeNameOfHost(HOST)
    end
    return nil
end


-- Takes a tab's dot off (a widget that is gone is skipped).
local function removeDot(rec, id)
    local d = rec.dots[id]
    if not d then return end
    rec.dots[id] = nil
    local okI, img = pcall(C.deref, d.img)
    if okI and img and C.alive(img) then
        local ok, err = pcall(function() C.count(); img:RemoveFromParent() end)
        if not ok then C.warnOnce("worldtabs dot remove " .. rec.id, "game world tab bar '%s': taking a tab's marker off failed: %s", rec.id, firstLine(err)) end
    end
    if d.img then pcall(C.free, d.img) end
    if d.label then pcall(C.free, d.label) end
    S.dotRemoves = S.dotRemoves + 1
end
local function removeDots(rec)
    for _, t in ipairs(WT.TABS) do removeDot(rec, t.id) end
end
WT._removeDots = removeDots

-- Makes the dot for tab i in the Overlay that holds the label; returns the record and the label.
local function makeDot(rec, bar, i, id)
    local tab = tabWidget(bar, i)
    local label = tab and labelOf(tab)
    if not label then
        C.warnOnce("worldtabs dot label " .. rec.id .. "|" .. id .. "|" .. tostring(rec.openPath), "game world tab bar '%s': tab '%s' has no label to put a marker beside", rec.id, id)
        return nil
    end
    -- the first Overlay above the label (at most 6 levels up) and the label's own branch of it: the widget that sits in that Overlay's slot
    local branch, parent, chain = label, nil, {}
    for _ = 1, 6 do
        local p = select(2, pcall(function() return branch:GetParent() end))
        if p == nil or type(p) == "string" or not C.valid(p) then break end
        local cn = classNameOf(p)
        chain[#chain + 1] = tostring(cn)
        if cn == "Overlay" then parent = p break end
        branch = p
    end
    if not parent then
        C.warnOnce("worldtabs dot parent " .. rec.id .. "|" .. id .. "|" .. tostring(rec.openPath), "game world tab bar '%s': tab '%s' label has no Overlay above it (%s); no marker drawn", rec.id, id, table.concat(chain, " > "))
        return nil
    end
    local cls = StaticFindObject("/Script/UMG.Image")
    if not C.valid(cls) then error("the Image class was not found", 0) end
    S.dots = S.dots + 1
    -- a name per widget: a removed dot may still be alive (not collected) when the next one is made in the same Overlay
    local img = StaticConstructObject(cls, parent, FName("NNTabDot_" .. id .. "_" .. S.dots))
    if not C.valid(img) then error("the dot widget could not be made", 0) end
    local d = { img = C.ref(img), label = C.ref(label), path = rec.openPath }
    local ok, err = pcall(function()
        C.count(); local slot = parent:AddChildToOverlay(img)
        C.count(); slot:SetHorizontalAlignment(H_CENTER)
        C.count(); slot:SetVerticalAlignment(V_CENTER)
        C.count(); img:SetDesiredSizeOverride({ X = DOT, Y = DOT })
        C.count(); img:SetVisibility(C.VIS.HitTestInvisible)
    end)
    if not ok then -- half made: off the Overlay again and not recorded, so the next poll tries from the start
        pcall(function() img:RemoveFromParent() end)
        pcall(C.free, d.img)
        pcall(C.free, d.label)
        error(err, 0)
    end
    rec.dots[id] = d
    if C.log then C.log.debug("worldtabs marker: tab '%s' label %s sits in an Overlay through %s", id, classNameOf(label) or "?", table.concat(chain, " > ")) end
    return d, label
end

-- Draws rec's markers on the open screen's tabs (bar: the game's bar now); read back at each poll.
local function applyDots(rec, bar)
    local c, col, name = markerStyle()
    for i, t in ipairs(WT.TABS) do
        local id = t.id
        local want = rec.markers[id] == true
        local d = rec.dots[id]
        if d and d.path ~= rec.openPath then -- a new open: the old widgets are gone with the old screen
            if d.img then pcall(C.free, d.img) end
            if d.label then pcall(C.free, d.label) end
            rec.dots[id], d = nil, nil
        end
        if not want then
            if d then removeDot(rec, id) end
        elseif not c then
            if d then removeDot(rec, id) end
            C.warnOnce("worldtabs dot colour " .. rec.id, "game world tab bar '%s': the theme has no readable marker colour; no marker drawn", rec.id)
        else
            local ok, err = pcall(function()
                local branch
                if not d then d, branch = makeDot(rec, bar, i, id) end
                if not d then return end
                local img = C.deref(d.img)
                branch = branch or C.deref(d.label)
                if not (img and C.alive(img) and branch and C.alive(branch)) then
                    if d.img then pcall(C.free, d.img) end
                    if d.label then pcall(C.free, d.label) end
                    rec.dots[id] = nil
                    return
                end
                if d.tint ~= (name or "?") then
                    C.count(); img:SetBrush({ DrawAs = ROUNDED, ImageSize = { X = DOT, Y = DOT },
                        TintColor = { SpecifiedColor = { R = c.r, G = c.g, B = c.b, A = c.a }, ColorUseRule = 0 },
                        OutlineSettings = { CornerRadii = { X = DOT / 2, Y = DOT / 2, Z = DOT / 2, W = DOT / 2 }, RoundingType = HALF_HEIGHT } })
                    d.tint = name or "?"
                end
                -- the label is untouched (its text stays centred, never wrapped by a narrower slot); the dot is centred in the column
                -- just left of the text: Fill-aligned label text is centred in the overlay, so the dot, centred there too, is shifted
                -- left by half of (the text's width + the column): a Right padding of that sum
                local okD, w = pcall(function() C.count(); local dz = branch:GetDesiredSize() return tonumber(dz.X) end)
                if not okD or not w or w <= 0 then return end -- not laid out yet: the next poll places it
                if d.w ~= w or d.col ~= col then
                    d.w, d.col = w, col
                    C.count(); img.Slot:SetPadding({ Left = 0, Top = 0, Right = w + col, Bottom = 0 })
                end
            end)
            if not ok then C.warnOnce("worldtabs dot " .. rec.id, "game world tab bar '%s': drawing a tab's marker failed: %s", rec.id, firstLine(err)) end
        end
    end
end
WT._applyDots = applyDots
-- A slot's padding as plain numbers { Left, Top, Right, Bottom }, or nil.
local function padOf(slot)
    local ok, p = pcall(function()
        local v = slot.Padding
        return { Left = tonumber(v.Left), Top = tonumber(v.Top), Right = tonumber(v.Right), Bottom = tonumber(v.Bottom) }
    end)
    if ok and p and p.Left and p.Top and p.Right and p.Bottom then return p end
    return nil
end



-- The marker column in units of a theme, from the host's theme when the row's own can't be read.
local function columnOf(el)
    local col
    if el then
        local ok, mt = pcall(X._themeOf, el)
        col = ok and type(mt) == "table" and type(mt.marker) == "table" and tonumber(mt.marker.column) or nil
    end
    if not col then
        local ok, th = pcall(function() return C.TH.themes[C.themeNameOfHost(HOST)] end)
        col = ok and type(th) == "table" and type(th.marker) == "table" and tonumber(th.marker.column) or nil
    end
    return (col and col > 0 and col < 200) and col or MARKER_FALLBACK
end

-- The marker column (units) of group child c when c is a core row that reserves one (this state's own row made with marker = true,
-- or another mod's row whose marker button is drawn), else nil.
local function markerColumnOf(c)
    local tag = X._coreTagOf(c)
    if not tag then return nil end
    local el = X._elOfTag(tag)
    if el then
        if el.removed or el.kind ~= "row" or el.marker ~= true then return nil end
        return columnOf(el)
    end
    local ok, v = pcall(function() return tonumber(c.MarkBtn:GetVisibility()) end)
    if ok and v and C.drawn(v) then return columnOf(nil) end
    return nil
end

-- The game rows of the host table: overlay name -> { label = <TextBlock name>, check = <the row's control is a check box> }.
local function gameRows()
    local out = {}
    local ok, look = pcall(C.lookOf, HOST)
    if not (ok and type(look) == "table") then return out end
    for _, r in ipairs(C.lookRows(look)) do
        if type(r.row) == "string" and type(r.label) == "string" then
            out[r.row] = { label = r.label, check = type(r.control) == "string" and r.control:find("^CheckBox") ~= nil }
        end
    end
    return out
end

-- A label's padding goes back (when the label is still alive) and the record is dropped.
local function restoreEdge(rec, key)
    local a = rec.edge[key]
    if not a then return end
    local okD, w = pcall(C.deref, a.ref)
    if okD and w and C.alive(w) then
        local ok, err = pcall(function() C.count(); w.Slot:SetPadding(a.orig) end)
        if not ok then -- the record stays: the next pass tries again
            C.warnOnce("worldtabs edge restore " .. rec.id, "game world tab bar '%s': putting a game label's padding back failed: %s", rec.id, firstLine(err))
            return
        end
        S.edgeRestores = S.edgeRestores + 1
    end
    rec.edge[key] = nil
    if a.ref then pcall(C.free, a.ref) end
end
local function restoreEdgesOf(rec, group)
    for key, a in pairs(rec.edge) do
        if group == nil or a.group == group then restoreEdge(rec, key) end
    end
    if group == nil then rec.edgeSt = {} else rec.edgeSt[group] = nil end
end
local function restoreEdges(rec) restoreEdgesOf(rec, nil) end
WT._restoreEdges = restoreEdges

-- Pads the game labels of group g (tab i) by col (recorded first, once per label). A label not found yet is retried on the next pass.
local function padGroup(rec, g, i, col, rows)
    local kids = childrenOf(g)
    local addrs = {}
    for k, c in ipairs(kids) do addrs[k] = tostring(addrOf(c)) end
    local sig = table.concat(addrs, ",") -- the group's children: a rebuilt row is looked at again
    local st = rec.edgeSt[i]
    if st and st.col == col and st.sig == sig and st.done then return end
    local done = true
    for _, c in ipairs(kids) do
        local row = rows[nameOf(c) or ""]
        if row and not row.check then
            local label = C.namedUnder(c, row.label, EDGE_WALK)
            local okK, key = pcall(function() return label and C.pathOf(label) end)
            if not (label and okK and key) then
                done = false
            else
                local a = rec.edge[key]
                if not (a and a.col == col) then
                    local orig = a and a.orig or padOf(label.Slot)
                    if not orig then
                        C.warnOnce("worldtabs edge pad " .. rec.id .. "|" .. i .. "|" .. tostring(rec.openPath), "game world tab bar '%s': tab '%s' has a game label whose padding can't be read; it keeps its place", rec.id, WT.TABS[i].id)
                    else
                        local okRef, ref = pcall(C.ref, label) -- the record first: a write is never made that can't be undone
                        local okW, err = false, "no weak handle for the label"
                        if okRef and ref then
                            okW, err = pcall(function()
                                C.count(); label.Slot:SetPadding({ Left = orig.Left + col, Top = orig.Top, Right = orig.Right, Bottom = orig.Bottom })
                            end)
                        end
                        if okW then
                            if a and a.ref then pcall(C.free, a.ref) end
                            rec.edge[key] = { ref = ref, orig = orig, col = col, group = i }
                            if not a then S.edges = S.edges + 1 end
                        else
                            if okRef and ref then pcall(C.free, ref) end
                            C.warnOnce("worldtabs edge write " .. rec.id .. "|" .. i .. "|" .. tostring(rec.openPath), "game world tab bar '%s': padding tab '%s's game labels failed: %s", rec.id, WT.TABS[i].id, firstLine(err))
                        end
                    end
                end
            end
        end
    end
    rec.edgeSt[i] = { col = col, sig = sig, done = done }
end

-- One pass over the bar's groups: a group that holds a marker row has its game labels padded, one that doesn't has them put back.
local function edgePass(rec, bar)
    if rec.removed then return end
    rec.edge, rec.edgeSt = rec.edge or {}, rec.edgeSt or {}
    local groups = groupsOf(bar)
    local rows
    for i = 1, TAB_N do
        local g = groups[i]
        local col
        if g then
            for _, c in ipairs(childrenOf(g)) do
                col = markerColumnOf(c)
                if col then break end
            end
        end
        if col then
            rows = rows or gameRows()
            local ok, err = pcall(padGroup, rec, g, i, col, rows)
            if not ok then C.warnOnce("worldtabs edge " .. rec.id .. "|" .. i .. "|" .. tostring(rec.openPath), "game world tab bar '%s': padding tab '%s's game labels failed: %s", rec.id, WT.TABS[i].id, firstLine(err)) end
        elseif next(rec.edge) ~= nil or rec.edgeSt[i] then
            restoreEdgesOf(rec, i)
        end
    end
end
WT._edgePass = edgePass

-- For the audit (ui/debug.lua R11): the tab group (a tab id) each game row (by its overlay's name) and each element of this
-- state sits in on the open screen, whether a game row starts with a check box (its label can't share the edge of a row that
-- starts with its label) and the tab shown now (a collapsed group keeps the boxes it was last drawn with, so only the shown tab is
-- judged). { rows = { [name] = { tab, check } }, els = { [id] = tab }, shown = tab id | nil }, or nil with no bar.
function WT._edgeGroups()
    local rec
    for _, r in pairs(recs) do if not r.removed then rec = r break end end
    local s = rec and G._poll(HOST)
    local bar = s and barOf(rec, s)
    if not bar then return nil end
    local rows, out = gameRows(), { rows = {}, els = {} }
    local groups = groupsOf(bar)
    local idx = WT._shownIndex(groups)
    out.shown = idx and WT.TABS[idx].id or nil
    for i, g in pairs(groups) do
        for _, c in ipairs(childrenOf(g)) do
            local row = rows[nameOf(c) or ""]
            if row then out.rows[nameOf(c)] = { tab = WT.TABS[i].id, check = row.check } end
            local tag = X._coreTagOf(c)
            local el = tag and X._elOfTag(tag)
            if el then out.els[el.id] = WT.TABS[i].id end
        end
    end
    return out
end

-- ---------------------------------------------------------------- the selection poll

-- Story 47: the game's tab faces under a frame theme (Polar Night) drawn as Mod Manager's tabs. V8.3.3's tabs draw their face as a Box
-- brush of the worn strip (M_NN_WornStrip); the screen's flat strips left those brushes without an image, and a Box with no image is
-- drawn as a white box (VM, game update story 28), which that story answered by putting the strip back. Each label has the tab
-- role's font and the ink of its state (idle, hot under the pointer or focused, selected on the shown tab), and the game's own
-- selection marker (an Image of the tab's Overlay, drawn on the selected tab) is the accent underline: bottom edge, underlineH high.
-- The face (release 15 polish story 18): the game's native menu class (UNNPolishedMenuWidget) writes one brush into each tab's
-- Normal, Hovered and Pressed states and fades its tint, so a look kept in those brushes flashes. Every state is therefore the
-- same plain white Box with no image, and the plate is the button's BackgroundColor, which only core writes and Slate multiplies
-- with the brush's tint: the theme's hover (pressed) plate while the pointer is on the tab, or while an unshown tab has the
-- keyboard or pad focus, else alpha 0. Whatever the game fades the tint to, no tab is lighter than the plate. A frame loop
-- keeps it up to date while faces are recorded (the 100 ms poll would leave a stale plate on screen).
-- Every value is recorded first, per tab widget, and written back by restoreFaces (a theme switch, a closed or lost screen, remove).
-- Never written under nightmare or auto.
local BOX, NO_DRAW = 1, 0
local V_BOTTOM, H_FILL = 3, 0
local TAB_STATES = { "Normal", "Hovered", "Pressed", "Disabled" } -- all drawn alike (a missing one is skipped)
local function colorOf(c)
    local r, g, b, a = tonumber(c.R), tonumber(c.G), tonumber(c.B), tonumber(c.A)
    if r and g and b and a then return { r = r, g = g, b = b, a = a } end
    return nil
end
local function sameColor(x, y) return x ~= nil and y ~= nil and math.abs(x.r - y.r) < 1e-3 and math.abs(x.g - y.g) < 1e-3 and math.abs(x.b - y.b) < 1e-3 and math.abs(x.a - y.a) < 1e-3 end
local function inkKey(c) return string.format("%.4f,%.4f,%.4f,%.4f", c.r, c.g, c.b, c.a) end

-- A tab's plate (nil: none): the pressed or hover colour under the pointer, or on a focused tab that isn't the shown one. Pure.
function WT._plateOf(tab, selected, hovered, focused, pressed)
    if not (hovered or (focused and not selected)) then return nil end
    return pressed and tab.pressed or tab.hover
end
-- A label's ink: the shown tab's selected one, else hot under the pointer, else idle. Pure.
function WT._inkOf(tab, selected, hovered)
    if selected then return tab.selected end
    return hovered and tab.hot or tab.idle
end

local function markerOf(bar, i)
    local ok, m = pcall(function() return bar.Markers[i] end)
    if ok and C.valid(m) then return m end
    return nil
end

-- Records tab i's values the first time this widget is seen (a new open has new widgets: the old record goes).
local function faceRecord(rec, i, tab, label, marker)
    local addr = addrOf(tab)
    local f = rec.faces[i]
    if f and f.addr == addr and f.tab == C.pathOf(tab) then return f end -- an address alone may be a new widget's
    f = { addr = addr, tab = C.pathOf(tab), brushes = {} }
    local okB, bg = pcall(function() return colorOf(tab.BackgroundColor) end)
    f.bg = okB and bg or nil
    for _, state in ipairs(TAB_STATES) do
        local ok, snap = pcall(function()
            local br = tab.WidgetStyle[state]
            local res = br.ResourceObject
            return { draw = tonumber(br.DrawAs), tint = colorOf(br.TintColor.SpecifiedColor), res = C.valid(res) and C.pathOf(res) or nil }
        end)
        if ok and snap.draw and snap.tint then f.brushes[state] = snap end
    end
    if label then
        f.label = { path = C.pathOf(label) }
        local okC, col = pcall(function() return colorOf(label.ColorAndOpacity.SpecifiedColor) end)
        f.label.color = okC and col or nil
        -- the game's font object by its path (its face may not be one of ours), size, letter spacing and typeface
        local okF, font = pcall(function()
            local fo = label.Font.FontObject
            return { path = C.valid(fo) and C.pathOf(fo) or nil, size = tonumber(label.Font.Size), spacing = tonumber(label.Font.LetterSpacing) or 0,
                typeface = label.Font.TypefaceFontName:ToString() }
        end)
        f.label.font = okF and font.path and font.size and font or nil
    end
    if marker then
        local okM, snap = pcall(function()
            local br, slot = marker.Brush, marker.Slot
            local res = br.ResourceObject
            return { path = C.pathOf(marker), color = colorOf(marker.ColorAndOpacity), res = C.valid(res) and C.pathOf(res) or nil,
                v = tonumber(slot.VerticalAlignment), h = tonumber(slot.HorizontalAlignment), x = tonumber(br.ImageSize.X), y = tonumber(br.ImageSize.Y) }
        end)
        if okM and snap.color then f.marker = snap end
    end
    rec.faces[i] = f
    return f
end

-- The plate first, then the white brushes: a white Box is never drawn without its background written. A tab whose background
-- can't be read (so couldn't be put back) or written keeps the game's brushes.
local function writeFace(rec, tab, f, plate)
    -- no plate: white at alpha 0 (nothing drawn); the brushes' own tint is theme.WHITE (untinted)
    local white = C.TH.WHITE
    local want = plate or { r = white.r, g = white.g, b = white.b, a = 0 }
    local okB, errB = pcall(function()
        if not f.bg then error("its background colour can't be read", 0) end
        if not sameColor(colorOf(tab.BackgroundColor), want) then
            C.count(); tab:SetBackgroundColor({ R = want.r, G = want.g, B = want.b, A = want.a })
            S.faces = S.faces + 1
        end
    end)
    if not okB then
        C.warnOnce("worldtabs background " .. rec.id, "game world tab bar '%s': drawing the face of the game's tab flat failed: %s", rec.id, firstLine(errB))
        return
    end
    for state in pairs(f.brushes) do
        local ok, err = pcall(function()
            local WHITE = C.TH.WHITE
            local br = tab.WidgetStyle[state]
            if C.valid(br.ResourceObject) then C.count(); br.ResourceObject = nil end
            if C.valid(br.ResourceObject) then -- the image would show through the tint: this state draws nothing
                C.count(); br.DrawAs = NO_DRAW
                error("its image stayed", 0)
            end
            local sc = br.TintColor.SpecifiedColor
            if tonumber(br.DrawAs) ~= BOX or not sameColor(colorOf(sc), WHITE) then
                C.count(); br.DrawAs = BOX
                sc.R, sc.G, sc.B, sc.A = WHITE.r, WHITE.g, WHITE.b, WHITE.a
                S.faces = S.faces + 1
            end
        end)
        if not ok then C.warnOnce("worldtabs face " .. rec.id .. state, "game world tab bar '%s': drawing the %s face of the game's tab flat failed: %s", rec.id, state, firstLine(err)) end
    end
end

local function writeLabel(rec, f, label, tabTheme, ink)
    if not (f.label and f.label.font and f.label.color) then return end
    local live = select(2, pcall(function() return colorOf(label.ColorAndOpacity.SpecifiedColor) end))
    if f.inkKey == inkKey(ink) and sameColor(live, ink) then return end -- the game may write the colour again: read it back
    local ok, err = pcall(function()
        if not f.fontSet then
            local font = tabTheme.font
            if not GL._setFont(label, font.font, font.size, font.tracking) then error("the font is not loaded yet", 0) end
            f.fontSet = true
        end
        C.count(); label:SetColorAndOpacity({ SpecifiedColor = { R = ink.r, G = ink.g, B = ink.b, A = ink.a }, ColorUseRule = 0 })
        f.inkKey = inkKey(ink)
    end)
    if not ok then C.warnOnce("worldtabs label " .. rec.id, "game world tab bar '%s': styling a tab's label failed: %s", rec.id, firstLine(err)) end
end

local function writeMarker(rec, f, marker, tabTheme)
    if not f.marker then return end
    local u = tabTheme.underline
    local liveC = select(2, pcall(function() return colorOf(marker.ColorAndOpacity) end))
    local liveV = select(2, pcall(function() return tonumber(marker.Slot.VerticalAlignment) end))
    if f.markerDone and sameColor(liveC, u) and liveV == V_BOTTOM then return end -- the game may draw its marker again: read it back
    local ok, err = pcall(function()
        C.count(); marker:SetBrushResourceObject(nil)
        C.count(); marker:SetColorAndOpacity({ R = u.r, G = u.g, B = u.b, A = u.a })
        C.count(); marker.Slot:SetVerticalAlignment(V_BOTTOM)
        C.count(); marker.Slot:SetHorizontalAlignment(H_FILL)
        C.count(); marker:SetDesiredSizeOverride({ X = f.marker.x or 8, Y = tabTheme.underlineH })
        f.markerDone = true
    end)
    if not ok then C.warnOnce("worldtabs marker " .. rec.id, "game world tab bar '%s': drawing a tab's selection marker as the underline failed: %s", rec.id, firstLine(err)) end
end

-- Story 18: the frame loop is cancelled once no bar has a recorded face.
local function stopFrameLoop()
    for _, rec in pairs(recs) do if not rec.removed and next(rec.faces) ~= nil then return end end
    local h = frameHandle
    frameHandle = nil
    if h and type(CancelDelayedAction) == "function" then pcall(CancelDelayedAction, h) end
end

-- Puts every recorded value back (a widget that is gone is skipped).
-- dropOnly: the screen is closed or lost, so its widgets are gone with it: the records go, nothing is looked up (a missed
-- StaticFindObject scans every live object).
local function restoreFaces(rec, dropOnly)
    if dropOnly then rec.faces = {} stopFrameLoop() return end
    for i, f in pairs(rec.faces) do
        rec.faces[i] = nil
        local tab = C.found(f.tab)
        if tab and C.alive(tab) then
            if f.bg then
                local ok, err = pcall(function() C.count(); tab:SetBackgroundColor({ R = f.bg.r, G = f.bg.g, B = f.bg.b, A = f.bg.a }) end)
                if not ok then C.warnOnce("worldtabs background restore " .. rec.id, "game world tab bar '%s': putting the game's tab background back failed: %s", rec.id, firstLine(err)) end
            end
            for state, old in pairs(f.brushes) do
                local ok, err = pcall(function()
                    local br = tab.WidgetStyle[state]
                    local res = old.res and C.found(old.res) or nil
                    if res then C.count(); br.ResourceObject = res end
                    local sc = br.TintColor.SpecifiedColor
                    sc.R, sc.G, sc.B, sc.A = old.tint.r, old.tint.g, old.tint.b, old.tint.a
                    C.count(); br.DrawAs = old.draw
                    if old.res and not res then error("its image could not be found; the draw type and tint are back", 0) end
                end)
                if not ok then C.warnOnce("worldtabs face restore " .. rec.id .. state, "game world tab bar '%s': putting the %s face of the game's tab back failed: %s", rec.id, state, firstLine(err)) end
            end
        end
        local label = f.label and C.found(f.label.path)
        if label and C.alive(label) and f.label.font and f.label.color then
            local ok, err = pcall(function()
                local fo = C.found(f.label.font.path)
                if not fo then error("its font could not be found", 0) end
                C.count(); label:SetFont({ FontObject = fo, Size = f.label.font.size, TypefaceFontName = FName(f.label.font.typeface or "Default"), LetterSpacing = f.label.font.spacing })
                local c = f.label.color
                C.count(); label:SetColorAndOpacity({ SpecifiedColor = { R = c.r, G = c.g, B = c.b, A = c.a }, ColorUseRule = 0 })
            end)
            if not ok then C.warnOnce("worldtabs label restore " .. rec.id, "game world tab bar '%s': putting a tab's label back failed: %s", rec.id, firstLine(err)) end
        end
        local m = f.marker and C.found(f.marker.path)
        if m and C.alive(m) then
            local ok, err = pcall(function()
                local old = f.marker
                local res = old.res and C.found(old.res) or nil
                if old.res and not res then error("its image could not be found", 0) end
                if res then C.count(); m:SetBrushResourceObject(res) end
                C.count(); m:SetColorAndOpacity({ R = old.color.r, G = old.color.g, B = old.color.b, A = old.color.a })
                if old.v then C.count(); m.Slot:SetVerticalAlignment(old.v) end
                if old.h then C.count(); m.Slot:SetHorizontalAlignment(old.h) end
                if old.x and old.y then C.count(); m:SetDesiredSizeOverride({ X = old.x, Y = old.y }) end
            end)
            if not ok then C.warnOnce("worldtabs marker restore " .. rec.id, "game world tab bar '%s': putting a tab's selection marker back failed: %s", rec.id, firstLine(err)) end
        end
        S.faceRestores = S.faceRestores + 1
    end
    stopFrameLoop()
end
WT._restoreFaces = restoreFaces

local startFrameLoop -- defined below (the frame loop calls keepFaces)
local function keepFaces(rec, bar)
    local th = C.TH.themes[C.themeNameOfHost(HOST)]
    local tabTheme = th and th.gameScreen and th.gameScreen.frame and th.gameScreen.tab
    if not tabTheme then
        if next(rec.faces) ~= nil then restoreFaces(rec) end -- the theme went back to the game's own look
        return
    end
    if rec.faceTheme ~= nil and rec.faceTheme ~= tabTheme then -- another frame theme: font, inks and underline are written again
        for _, f in pairs(rec.faces) do f.fontSet, f.inkKey, f.markerDone = false, nil, false end
    end
    rec.faceTheme = tabTheme
    local shown = WT._shownIndex(groupsOf(bar))
    for i = 1, TAB_N do
        local tab = tabWidget(bar, i)
        local style = tab and select(2, pcall(function() return tab.WidgetStyle end))
        if style ~= nil and type(style) ~= "string" then
            local label, marker = labelOf(tab), markerOf(bar, i)
            local f = faceRecord(rec, i, tab, label, marker)
            local hovered, focused = flag(tab, "IsHovered"), flag(tab, "HasKeyboardFocus")
            writeFace(rec, tab, f, WT._plateOf(tabTheme, shown == i, hovered, focused, flag(tab, "IsPressed")))
            if label then
                local ink = WT._inkOf(tabTheme, shown == i, hovered or focused)
                if ink then writeLabel(rec, f, label, tabTheme, ink) end
            end
            if marker then writeMarker(rec, f, marker, tabTheme) end
        end
    end
    if next(rec.faces) ~= nil then startFrameLoop() end
end
WT._keepFaces = keepFaces

-- Story 18: one frame of the look, for every bar with recorded faces on the open screen (reads for four tabs; a write only on a
-- change). A bar the last lookup missed is left to the slower loops, so the lookup's throttle counts their calls, not frames.
local function frameTick()
    local t0 = os.clock()
    for _, rec in pairs(recs) do
        if not rec.removed and next(rec.faces) ~= nil then
            local ok, err = pcall(function()
                local s = G._poll(HOST)
                if not s or (rec.openPath == C.pathOf(s) and (rec.miss or 0) > 0) then return end
                local bar = barOf(rec, s)
                if bar then keepFaces(rec, bar) end
            end)
            if not ok then C.warnOnce("worldtabs frame " .. rec.id, "game world tab bar '%s': drawing the game's tabs in the theme's look failed: %s", rec.id, firstLine(err)) end
        end
    end
    S.frames, S.frameMs = S.frames + 1, S.frameMs + (os.clock() - t0) * 1000
    stopFrameLoop()
end

function startFrameLoop()
    if frameHandle or type(LoopInGameThreadWithDelay) ~= "function" then return end
    local ok, h = pcall(LoopInGameThreadWithDelay, 1, frameTick)
    if ok then frameHandle = h else C.warnOnce("worldtabs frameloop", "game world tab bars: the look's frame loop could not start: %s", firstLine(h)) end
end

local function poll(rec)
    if rec.removed then return end
    local s = G._poll(HOST)
    if not s then return end
    local bar = barOf(rec, s)
    if not bar then return end
    S.polls = S.polls + 1
    pcall(applyDots, rec, bar)
    local okF, errF = pcall(keepFaces, rec, bar)
    if not okF then C.warnOnce("worldtabs keepfaces " .. rec.id, "game world tab bar '%s': drawing the game's tabs in the theme's look failed: %s", rec.id, firstLine(errF)) end
    local idx = WT._shownIndex(groupsOf(bar))
    if not idx then return end
    local id = WT.TABS[idx].id
    local vb = rec.vbar
    if rec.synced ~= rec.openPath then
        -- a new open: the game starts on its first tab; the selection follows it without onSelect
        rec.synced = rec.openPath
        rec.expect = nil
        rec.lastShown = id
        vb.selected = id
        S.syncs = S.syncs + 1
        pcall(applyBadges, rec, bar, false)
        return
    end
    local from = rec.lastShown
    rec.lastShown = id
    if rec.retry then -- a Select() the guard skipped (story 40): asked again once the bar is ready, at most RETRY_MAX polls
        local id0 = rec.retry
        rec.retryN = (rec.retryN or 0) + 1
        if rec.retryN > RETRY_MAX then
            rec.retry, rec.retryN = nil, nil
            C.warnOnce("worldtabs retrymax " .. rec.id .. "|" .. tostring(rec.openPath), "game world tab bar '%s': the bar stayed not ready for %d polls; the game's tab '%s' was not selected", rec.id, RETRY_MAX, id0)
        elseif selectGame(rec, id0) then
            rec.vbar.selected = id0
            rec.expect = { id = id0, from = id, polls = 0 }
            return
        end
    end
    if rec.expect then
        if rec.expect.id == id then
            rec.expect = nil -- the tab asked for: no onSelect
            return
        elseif id == rec.expect.from then
            -- still on the tab it left: the game may not have switched yet
            rec.expect.polls = rec.expect.polls + 1
            if rec.expect.polls <= EXPECT_POLLS then return end
            C.warnOnce("worldtabs expect " .. rec.id, "game world tab bar '%s': the game did not switch to '%s' when asked; following the game's tab", rec.id, rec.expect.id)
            rec.expect = nil
            vb.selected = id
            return
        end
        rec.expect = nil -- any other tab: the player's own click (below)
    end
    if id ~= vb.selected then
        rec.retry, rec.retryN = nil, nil -- the player's own click wins over a skipped Select()
        vb.selected = id
        S.clicks = S.clicks + 1
        fireSelect(rec, id, "click")
    end
end
WT._poll = poll

-- ---------------------------------------------------------------- the group boxes (the insert pass of the container)

local function moveInto(target, w)
    local okP, par = pcall(function() return w:GetParent() end)
    if okP and C.valid(par) and addrOf(par) == addrOf(target) then return false end
    if okP and C.valid(par) then pcall(function() C.count(); w:RemoveFromParent() end) end
    C.count(); target:AddChild(w)
    return true
end

-- One core widget of another mod moved into target: an older widget of the same tag already there is a duplicate its owner's insert
-- pass made (it scans the container only) and goes.
local function dedupe(target, w, tag)
    local a = addrOf(w)
    for _, c in ipairs(childrenOf(target)) do
        if addrOf(c) ~= a and X._coreTagOf(c) == tag then pcall(function() C.count(); c:RemoveFromParent() end) end
    end
end

local function warnBadTab(rec, who, tab)
    who, tab = safeLog(who), safeLog(tab) -- who and tab may come from another mod's shared variable
    C.warnOnce("worldtabs badtab " .. who, "game world tab bar '%s': %s names tab '%s', which is not one of %s; it %s", rec.id, who, tab, TAB_LIST,
        rec.othersTab and ("shows on tab '" .. rec.othersTab .. "'") or "shows on every tab")
end

-- Puts every element of the container where its tab says (s: the open screen, box: the container; valid only in this call).
-- Returns whether the bar was found.
local function arrange(rec, s, box)
    if rec.removed then return false end
    local bar = barOf(rec, s)
    if not bar then rec.dirty = true return false end
    rec.dirty = false
    local groups = groupsOf(bar)
    S.arranges = S.arranges + 1
    -- this mod's elements
    for _, el in ipairs(C.order) do
        if not el.removed and not el.panel and el.place.host == HOST and el.place.container == CONTAINER then
            local w = X._liveWidget(el)
            if w then
                local gi, bad = WT._targetOf(el.place.tab, rec.othersTab)
                if bad then warnBadTab(rec, "element '" .. el.id .. "'", el.place.tab) end
                local target = gi == 0 and box or groups[gi]
                if not target then
                    C.warnOnce("worldtabs nogroup " .. rec.id .. "|" .. tostring(gi), "game world tab bar '%s': the bar has no group %s; element '%s' stays where it is", rec.id, tostring(gi), safeLog(el.id))
                else
                    local ok, res = pcall(moveInto, target, w)
                    if ok then
                        if res then S.moved = S.moved + 1 end
                        pcall(X._afterInsert, el, w, s)
                    else
                        C.warnOnce("worldtabs add " .. rec.id, "game world tab bar '%s': putting element '%s' into its tab failed: %s", rec.id, el.id, firstLine(res))
                    end
                end
            end
        end
    end
    -- other mods' widgets left in the container by their own insert passes
    for _, c in ipairs(childrenOf(box)) do
        local tag = X._coreTagOf(c)
        if tag and not X._elOfTag(tag) then
            local mod, oid, tab = GT._otherTab(tag)
            local gi, bad = WT._targetOf(tab, rec.othersTab)
            if bad then warnBadTab(rec, safeLog(mod) .. "'s element '" .. safeLog(oid) .. "'", tab) end
            local target = groups[gi]
            if gi ~= 0 and not target then C.warnOnce("worldtabs nogroup " .. rec.id .. "|" .. tostring(gi), "game world tab bar '%s': the bar has no group %s; another mod's element stays where it is", rec.id, tostring(gi)) end
            if gi ~= 0 and target then
                local ok, res = pcall(function() dedupe(target, c, tag) return moveInto(target, c) end)
                if ok then
                    if res then S.moved = S.moved + 1 end
                else
                    C.warnOnce("worldtabs other " .. rec.id, "game world tab bar '%s': moving another mod's element into its tab failed: %s", rec.id, firstLine(res))
                end
            end
        end
    end
    local okN, n = pcall(function() return box:GetChildrenCount() end)
    rec.lastCount = okN and tonumber(n) or nil
    pcall(edgePass, rec, bar) -- the marker rows just placed: the game labels' gutter at once
    return true
end
WT._arrange = arrange

-- text.lua's insert pass for the container: the group boxes are scanned for this mod's widgets (so none is made twice), then the
-- elements are put in their tabs instead of the anchors.
local function manager(rec)
    return {
        stash = function(s)
            local bar = barOf(rec, s)
            if not bar then return nil end
            local groups, list = groupsOf(bar), {}
            for i = 1, TAB_N do if groups[i] then list[#list + 1] = groups[i] end end
            return #list > 0 and list or nil
        end,
        arrange = function(s, box)
            local ok, res = pcall(arrange, rec, s, box)
            if not ok then C.warnOnce("worldtabs arrange " .. rec.id, "game world tab bar '%s': arranging '%s' failed: %s", rec.id, CONTAINER, firstLine(res)) end
        end,
    }
end
WT._manager = manager

-- ---------------------------------------------------------------- ticks

-- The screen's 500 ms tick: a container that changed (another mod's row joined, a bar found late) is arranged again, the badges
-- are read back.
local function boxTick(rec, s)
    if rec.removed then return end
    local bar = barOf(rec, s)
    if not bar then
        if rec.edge and next(rec.edge) ~= nil then pcall(restoreEdges, rec) end -- a lost bar: the game labels go back
        if next(rec.faces) ~= nil then pcall(restoreFaces, rec, true) end -- the screen is gone: the records only
        return
    end
    local box = X._gameBox(HOST, s, CONTAINER)
    if box then
        local okN, n = pcall(function() return box:GetChildrenCount() end)
        if rec.dirty or (okN and tonumber(n) ~= rec.lastCount) then arrange(rec, s, box) end
    end
    applyBadges(rec, bar, true)
    local okE, errE = pcall(edgePass, rec, bar)
    if not okE then C.warnOnce("worldtabs edgetick " .. rec.id, "game world tab bar '%s': the left edge pass failed: %s", rec.id, firstLine(errE)) end
end
WT._boxTick = boxTick

-- The focused row's band for this mod's own game-style rows (the owner's mode of look.lua), every second key tick.
local function focusLook(rec)
    rec.lookTick = ((rec.lookTick or 0) + 1) % 2
    if rec.lookTick ~= 0 then return end
    local s = G._poll(HOST)
    if not s or rec.openPath ~= C.pathOf(s) then return end
    GL.focusTick(HOST, s, X._gameRowBand)
    HL.tickGame(HOST) -- UI design system story 50: the screen's help line follows the same tick
end

-- ui/tabs.lua's key loop (33 ms, only while the bar's keys are on): the selection first (so a press steps from what the game
-- shows), then the focus look.
local function keyTick(rec)
    if rec.removed then return end
    local okP, errP = pcall(poll, rec)
    if not okP then C.warnOnce("worldtabs keypoll " .. rec.id, "game world tab bar '%s': reading the game's tab failed: %s", rec.id, firstLine(errP)) end
    local okM, errM = pcall(moveFocus, rec)
    if not okM then
        rec.focusMove = nil
        C.warnOnce("worldtabs focusmove " .. rec.id, "game world tab bar '%s': moving focus with the tab failed: %s", rec.id, firstLine(errM))
    end
    local okF, errF = pcall(focusLook, rec)
    if not okF then C.warnOnce("worldtabs look " .. rec.id, "game world tab bar '%s': its focus look failed: %s", rec.id, firstLine(errF)) end
end

local function ensureStarted()
    if started then return end
    local ok1, err1 = pcall(G._ticker, HOST, function(s)
        C.pollThemeSetting()
        for _, rec in pairs(recs) do
            if not rec.removed then
                local ok, err = pcall(boxTick, rec, s)
                if not ok then C.warnOnce("worldtabs tick " .. rec.id, "game world tab bar '%s': its tick failed: %s", rec.id, firstLine(err)) end
            end
        end
    end)
    -- a closed or lost screen: the tab labels go back (the screen may still exist, closed)
    local ok2, err2 = pcall(G._watch, HOST, function(_, info)
        if info and info.event ~= "opened" then
            for _, rec in pairs(recs) do
                if not rec.removed then
                    pcall(restoreBadges, rec)
                    pcall(restoreEdges, rec)
                    pcall(restoreFaces, rec, true)
                    rec.openPath, rec.synced, rec.focusMove = nil, nil, nil
                end
            end
        end
    end)
    if ok1 and ok2 then started = true
    else C.warnOnce("worldtabs start", "game world tab bars: starting the screen tick or close watcher failed (%s); tried again at the next call", firstLine(ok1 and err2 or err1)) end
end

local function startLoop()
    if loopHandle or type(LoopInGameThreadWithDelay) ~= "function" then return end
    local ok, h = pcall(LoopInGameThreadWithDelay, POLL_MS, function()
        for _, rec in pairs(recs) do
            if not rec.removed then
                local okP, errP = pcall(poll, rec)
                if not okP then C.warnOnce("worldtabs poll " .. rec.id, "game world tab bar '%s': reading the game's tab failed: %s", rec.id, firstLine(errP)) end
            end
        end
    end)
    if ok then loopHandle = h else C.warnOnce("worldtabs loop", "game world tab bars: the poll loop could not start: %s", firstLine(h)) end
end
local function stopLoop()
    for _, rec in pairs(recs) do if not rec.removed then return end end
    local h = loopHandle
    loopHandle = nil
    if h and type(CancelDelayedAction) == "function" then pcall(CancelDelayedAction, h) end
end

-- The Theme setting changed while the screen is open: its themes are read again (core's state restyles the game's widgets).
C.onThemeSetting(function()
    for _, rec in pairs(recs) do
        if not rec.removed and G._openNow(HOST) then pcall(C.refreshHostTheme, HOST) break end
    end
end)

-- ---------------------------------------------------------------- public

local function newHandle(id)
    return setmetatable({}, {
        __index = { id = id },
        __newindex = function() error(C.UI .. ".game.worldTabs: handles are read-only", 2) end,
        __metatable = "game world tab bar handle",
        __tostring = function() return "game world tab bar '" .. id .. "'" end,
    })
end

local function recOf(h, fn)
    if type(h) ~= "table" then C.fail("%s: expected a game world tab bar handle, got %s", pre(fn), C.describe(h)) end
    local rec = WT.handleOf[h]
    if not rec then C.fail("%s: not a game world tab bar handle (use the handle that game.worldTabs.create returned)", pre(fn)) end
    if rec.removed then C.fail("%s: game world tab bar '%s' was removed", pre(fn), rec.id) end
    return rec
end

local function argc(fn, want, n, what)
    if n ~= want then C.fail("%s: expected %d argument%s (%s), got %d", pre(fn), want, want == 1 and "" or "s", what, n) end
end

local function tabIdArg(id, fn, rec)
    if type(id) ~= "string" then C.fail("%s: id must be a tab id (%s), got %s", pre(fn), TAB_LIST, C.describe(id)) end
    if not INDEX[id] then C.fail("%s: '%s' is not a tab of game world tab bar '%s' (valid: %s)", pre(fn), (id:sub(1, 32):gsub("[^%w%p ]", "?")), rec.id, TAB_LIST) end
    return id
end

local function freeItems(rec)
    if not rec.items then return end
    for k, it in pairs(rec.items) do if k ~= "path" and it.ref then pcall(C.free, it.ref) end end
    rec.items = nil
end

-- The bar record ui/tabs.lua's key loop and reset confirm work on (see T._virtual).
local function virtualBar(rec)
    local tabs = {}
    for i, t in ipairs(WT.TABS) do tabs[i] = { id = t.id, label = t.label, badge = rec.badges[t.id] or "", disabled = false } end
    return {
        id = rec.id, kind = "tabs", virtual = true, place = { host = HOST }, tabs = tabs, selected = tabs[1].id, keys = rec.keys,
        visible = true, removed = false, handle = rec.handle,
        gameTabs = { onTick = function() keyTick(rec) end },
        drawnFn = function()
            local s = G._poll(HOST)
            if not s then return false end
            local bar = barOf(rec, s)
            return bar ~= nil and T._drawnWidget(bar) == true
        end,
        itemFn = function(tabId)
            local s = G._poll(HOST)
            if not s then return nil end
            local sp = C.pathOf(s)
            if rec.items and rec.items.path ~= sp then freeItems(rec) end
            rec.items = rec.items or { path = sp }
            if rec.items[tabId] then return rec.items[tabId] end
            local bar = barOf(rec, s)
            local tab = bar and INDEX[tabId] and tabWidget(bar, INDEX[tabId])
            if not tab then return nil end
            local okR, h = pcall(C.ref, tab)
            if not okR or not h then return nil end
            rec.items[tabId] = { ref = h }
            return rec.items[tabId]
        end,
        -- LB/RB, Q/E: the game's own tab is asked for first; the dependent hears "keys" only when that went through
        onSelect = function(id, how)
            rec.retry, rec.retryN = nil, nil
            local okP, from = pcall(placeNow, rec) -- story 20: read before the game hides the old group
            local ok = selectGame(rec, id)
            if ok then
                local okM, errM = pcall(followKeys, rec, okP and from or nil, INDEX[id])
                if not okM then C.warnOnce("worldtabs follow " .. rec.id, "game world tab bar '%s': moving focus with the tab failed: %s", rec.id, firstLine(errM)) end
                rec.expect = { id = id, from = rec.lastShown, polls = 0 }
                S.keySelects = S.keySelects + 1
                fireSelect(rec, id, how)
            else
                rec.synced = nil -- the selection follows the game again at the next poll
            end
        end,
        onReset = type(rec.onReset) == "function" and function(_, tabId)
            if rec.removed or type(rec.onReset) ~= "function" then return end
            return rec.onReset(rec.handle, tabId)
        end or nil,
    }
end
WT._virtualBar = virtualBar

---Adopts the game's own World Settings tab bar on Create World (core.ui.game.worldTabs.create).
---@param opts Nucleus.Ui.WorldTabsCreateOpts
---@param ... any ignored; extra arguments raise
---@return table handle
---@since 0.53.0
function WT.create(opts, ...)
    C.enter("game.worldTabs.create")
    local p = pre("create")
    local v = WT._validCreate(opts, select("#", ...), p)
    local id = v.id
    local existing = recs[id]
    if existing and existing.removed then existing = nil end
    for _, r in pairs(recs) do
        if not r.removed and r.id ~= id then C.fail("%s: this mod already has game world tab bar '%s' (one per Lua state)", p, r.id) end
    end
    if not existing and X._boxManagers[HOST .. "|" .. CONTAINER] then
        C.fail("%s: %s's '%s' is already managed by a game tab bar of this mod (core.ui.game.tabs); remove it first", p, HOST, CONTAINER)
    end
    do
        local ownBars = existing and 1 or 0
        for _, r in pairs(GT._recs) do if r.host == HOST and not r.removed then ownBars = ownBars + 1 end end
        local okP, pv = pcall(function() return ModRef:GetSharedVariable(C.hostThemeKey(HOST)) end)
        local pubTheme, pubTag = C.parseHostTheme(okP and pv or nil)
        local why = GT._themeConflict(HOST, v.theme, ownBars, pubTheme, pubTag, C.modTag)
        if why then C.fail("%s: %s", p, why) end
    end
    local el = C.els[id]
    if el and not el.removed then C.fail("%s: id '%s' is already %s of this mod", p, id, C.ARTICLE[el.kind] or el.kind) end
    local rec = existing or { id = id, badges = {}, markers = {}, dots = {}, applied = {}, miss = 0, edge = {}, edgeSt = {}, faces = {} }
    rec.onSelect, rec.onReset, rec.keys, rec.othersTab, rec.theme = v.onSelect, v.onReset, v.keys, v.othersTab, v.theme
    if not rec.handle then
        rec.handle = newHandle(id)
        WT.handleOf[rec.handle] = rec
    end
    local old = rec.vbar
    rec.vbar = virtualBar(rec)
    if old then rec.vbar.selected = old.selected end
    recs[id] = rec
    T._virtual[id] = rec.vbar
    X._setBoxManager(HOST, CONTAINER, manager(rec))
    -- this mod owns the screen's theme from now on (published for the other mods' states and core's)
    GL.own(HOST, rec.theme or false)
    if G._openNow(HOST) then pcall(C.refreshHostTheme, HOST) end
    pcall(X._ensureGame, HOST) -- the screen's open event and tick (the insert pass of the container) run without an element of this mod
    ensureStarted()
    startLoop()
    X._queueInsert(HOST, CONTAINER) -- elements already placed move into their tabs now (an open screen)
    return rec.handle
end

---Shows one of the game's tabs without running onSelect (core.ui.game.worldTabs.select).
---@param h table the bar handle
---@param id "expedition"|"crew"|"enemies"|"supplies"
---@param ... any ignored; extra arguments raise
---@since 0.53.0
function WT.select(h, ...)
    C.enter("game.worldTabs.select")
    argc("select", 2, 1 + select("#", ...), "handle, id")
    local rec = recOf(h, "select")
    local id = tabIdArg((...), "select", rec)
    rec.retry, rec.retryN = nil, nil -- a newer request replaces a skipped one
    -- the stored selection is trusted only after this open's first poll (it may be the previous open's)
    if rec.openPath ~= nil and rec.synced == rec.openPath and rec.vbar.selected == id then return end
    if selectGame(rec, id) then
        rec.vbar.selected = id
        rec.expect = { id = id, from = rec.lastShown, polls = 0 }
    end
end

---The shown tab's id (core.ui.game.worldTabs.selected).
---@param h table the bar handle
---@param ... any ignored; extra arguments raise
---@return "expedition"|"crew"|"enemies"|"supplies" id
---@since 0.53.0
function WT.selected(h, ...)
    C.enter("game.worldTabs.selected")
    argc("selected", 1, 1 + select("#", ...), "handle")
    local rec = recOf(h, "selected")
    return rec.vbar.selected
end

---Sets or clears a short text after a game tab's label (core.ui.game.worldTabs.setBadge).
---@param h table the bar handle
---@param id "expedition"|"crew"|"enemies"|"supplies"
---@param text? string 0 to 8 bytes; nil or "" shows none
---@param ... any ignored; extra arguments raise
---@since 0.53.0
function WT.setBadge(h, ...)
    C.enter("game.worldTabs.setBadge")
    local n = 1 + select("#", ...)
    if n ~= 3 and n ~= 2 then C.fail("%s: expected 2 or 3 arguments (handle, id, text or nil), got %d", pre("setBadge"), n) end
    local rec = recOf(h, "setBadge")
    local id, text = ...
    tabIdArg(id, "setBadge", rec)
    local b = WT._validBadge(text, pre("setBadge"))
    if rec.badges[id] == b then return end
    rec.badges[id] = b
    rec.vbar.tabs[INDEX[id]].badge = b or ""
    local s = G._poll(HOST)
    local bar = s and barOf(rec, s) or nil
    if bar then pcall(applyBadges, rec, bar, false) end
end

---Shows or hides the changed marker, a dot in the theme's custom colour left of a game tab's label (core.ui.game.worldTabs.setMarker).
---@param h table the bar handle
---@param id "expedition"|"crew"|"enemies"|"supplies"
---@param on boolean
---@param ... any ignored; extra arguments raise
---@since 0.53.0
function WT.setMarker(h, ...)
    C.enter("game.worldTabs.setMarker")
    local n = 1 + select("#", ...)
    if n ~= 3 then C.fail("%s: expected 3 arguments (handle, id, on), got %d", pre("setMarker"), n) end
    local rec = recOf(h, "setMarker")
    local id, on = ...
    tabIdArg(id, "setMarker", rec)
    if type(on) ~= "boolean" then C.fail("%s: on must be a boolean, got %s", pre("setMarker"), C.describe(on)) end
    if (rec.markers[id] == true) == on then return end
    rec.markers[id] = on or nil
    local s = G._poll(HOST)
    local bar = s and barOf(rec, s) or nil
    if bar then pcall(applyDots, rec, bar) end
end

---Turns the bar's LB/RB and Q/E keys on or off (core.ui.game.worldTabs.setKeys).
---@param h table the bar handle
---@param on boolean
---@param ... any ignored; extra arguments raise
---@since 0.53.0
function WT.setKeys(h, ...)
    C.enter("game.worldTabs.setKeys")
    argc("setKeys", 2, 1 + select("#", ...), "handle, on")
    local rec = recOf(h, "setKeys")
    local on = (...)
    if type(on) ~= "boolean" then C.fail("%s: on must be a boolean, got %s", pre("setKeys"), C.describe(on)) end
    rec.keys, rec.vbar.keys, rec.focusMove = on, on, nil
end

---Opens core's reset confirm for the shown tab, as X does (core.ui.game.worldTabs.askReset); the bar needs onReset.
---@param h table the bar handle
---@param ... any ignored; extra arguments raise
---@return boolean asked false when keys are off or no custom value shows
---@since 0.53.0
function WT.askReset(h, ...)
    C.enter("game.worldTabs.askReset")
    argc("askReset", 1, 1 + select("#", ...), "handle")
    local rec = recOf(h, "askReset")
    if type(rec.onReset) ~= "function" then C.fail("%s: game world tab bar '%s' has no onReset (create it with onReset)", pre("askReset"), rec.id) end
    if not rec.keys then return false end -- the confirm opens from the key loop, which runs for a bar with keys on only
    pcall(poll, rec) -- the confirm is for the tab shown now
    return T._askReset(rec.vbar) == true
end

-- Every widget of this mod (and other mods') in the group boxes goes back into the container, so the container's insert pass
-- finds it there and none is made twice.
local function restoreGroups(rec, s)
    local bar = barOf(rec, s)
    local box = bar and X._gameBox(HOST, s, CONTAINER)
    if not (bar and box) then return end
    for _, g in pairs(groupsOf(bar)) do
        for _, c in ipairs(childrenOf(g)) do
            if X._coreTagOf(c) then pcall(function() moveInto(box, c) end) end
        end
    end
end

-- Takes rec's adoption off the screen: elements back in the container, labels back, registrations and the box manager gone, the
-- screen's theme given up (unless a game.tabs bar of this state is left on the host).
local function teardown(rec)
    local s = G._poll(HOST)
    if s then
        local ok, err = pcall(restoreGroups, rec, s)
        if not ok then C.warnOnce("worldtabs restore groups " .. rec.id, "game world tab bar '%s': putting the elements back failed: %s", rec.id, firstLine(err)) end
    end
    pcall(restoreBadges, rec)
    pcall(removeDots, rec)
    pcall(restoreEdges, rec)
    pcall(restoreFaces, rec, s == nil) -- with no screen open the widgets are gone: the records only
    rec.removed = true
    rec.vbar.removed = true
    recs[rec.id] = nil
    stopFrameLoop()
    T._virtual[rec.id] = nil
    freeItems(rec)
    for _, a in pairs(rec.applied) do if a.ref then pcall(C.free, a.ref) end end
    rec.applied = {}
    local left = 0
    for _, r in pairs(GT._recs) do if r.host == HOST and not r.removed then left = left + 1 end end
    if left == 0 then
        local okD, errD = pcall(GL.disown, HOST)
        if not okD then C.warnOnce("worldtabs disown " .. rec.id, "game world tab bar '%s': giving up the screen's theme failed: %s", rec.id, firstLine(errD)) end
    end
    X._setBoxManager(HOST, CONTAINER, nil)
    stopLoop()
    X._queueInsert(HOST, CONTAINER) -- the elements back in their own places
end

---Gives the game's tab bar back: elements, labels and theme restored (core.ui.game.worldTabs.remove).
---@param h table the bar handle
---@param ... any ignored; extra arguments raise
---@since 0.53.0
function WT.remove(h, ...)
    C.enter("game.worldTabs.remove")
    argc("remove", 1, 1 + select("#", ...), "handle")
    if type(h) == "table" and WT.handleOf[h] and WT.handleOf[h].removed then return end -- idempotent
    teardown(recOf(h, "remove"))
end

-- client.lua's OnUnload chain: what remove does (elements and labels back, box manager cleared, theme given up).
function WT._unload()
    local list = {}
    for _, rec in pairs(recs) do if not rec.removed then list[#list + 1] = rec end end
    for _, rec in ipairs(list) do pcall(teardown, rec) end
    stopLoop()
    stopFrameLoop()
end

---Diagnostic counters (core.ui.game.worldTabs.stats); not semver API.
---Unsupported: internal counters. It may change in any release.
---@param ... any ignored; extra arguments raise
---@return table<string, any> stats a copy
---@since 0.53.0
function WT.stats(...)
    C.enter("game.worldTabs.stats")
    if select("#", ...) > 0 then C.fail("%s: expected 0 arguments, got %d", pre("stats"), select("#", ...)) end
    local out = {}
    for k, v in pairs(S) do out[k] = v end
    return out
end
WT._S, WT._recs = S, recs
function WT._reset()
    for k in pairs(recs) do recs[k] = nil end
    for k in pairs(T._virtual) do T._virtual[k] = nil end
    X._setBoxManager(HOST, CONTAINER, nil)
    for k in pairs(C.ownTheme) do C.ownTheme[k] = nil end
    started, loopHandle, frameHandle = false, nil, nil
end
return WT
