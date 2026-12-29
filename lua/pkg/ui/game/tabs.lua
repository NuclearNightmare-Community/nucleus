-- Core story 60 (Custom Game Settings story 21, feature ui.game.tabs): a tab bar over a game screen's own rows. Exposed
-- as core.ui.game.tabs:
--   create{ id, host, container, tabs, groups, fallback, selected, onSelect, keys, onReset } -> handle
--   select(handle, id)          the selection (no onSelect); the box shows that tab now when the screen is open
--   selected(handle) -> id
--   setBadge(handle, id, text|nil)
--   setKeys(handle, bool)       LB/RB and Q/E on or off (a dependent's own key capture)
--   remove(handle)              the bar goes and every game row is back in the box in the game's order
--
-- host is a game screen ("createServer"); container names a VerticalBox of it (by widget name; a container that is
-- another class raises when the screen's class is loaded, else it is checked at the open, one WARN). tabs are 1 to 8
-- { id, label } with core 55's rules (ui/tabs.lua). groups[tabId] is an ordered list: each entry a game child's widget
-- name (a string) or the handle of one of this mod's elements placed in that container; groups.none lists the game
-- children kept out of every tab. An entry is listed once over all groups. fallback (default: the first tab) is the tab
-- that shows a game child named in no group (at its end, one WARN per name per Lua state) and an element of the
-- container in no group. selected is the tab shown at every open and whenever the bar is drawn again on the same screen (its panel
-- reopened: CONFIGURE after CONFIRM; seen by the 33 ms key tick, so with keys on), without onSelect; onSelect(id, how) runs after a switch the player made
-- ("click", "keys"), through C.callDependent.
--
-- Core places the bar (a core 55 tab bar, its own element) first in the container. At every open and every switch the
-- box holds the bar and the selected tab's entries in list order, and nothing else: every other game child and element
-- of the box waits in a collapsed VerticalBox core adds to the screen's root canvas (the stash), so each stays alive
-- and the game's own handlers keep working on it. Core never writes a game row's Visibility or IsEnabled: rows the game
-- collapses itself (Overlay_23, Overlay_12 on Nightmare) stay as the game sets them. A game child keeps the slot values
-- it had in the box at the open (padding, size, alignment), and its pickers (MultipleSelectBox_C) their selected index
-- across every move (read before, set again after; no broadcast). The scroll box around the container goes back to the
-- top at every switch. A switch reads only weak handles (the screen, the box, the stash): no StaticFindObject.
--
-- Keys (ui/tabs.lua, the native preprocessor): with keys on, LB/RB and Q/E select the previous / next tab with wrap from
-- any focus on the screen, never while a text box types, a core window is open, the bar is not drawn (its panel
-- closed: CONFIGURE) or setKeys(h, false). The bar's tabs are Slate buttons: Up from the first row reaches them, Left
-- and Right move focus, A, Enter or a click selects; the focus look follows Slate's keyboard focus (polled with the
-- keys, every 33 ms). A key switch that takes the focused row out of the box puts focus on the selected tab.
-- Up and Down stay inside the panel: the container's ancestor just below the screen's root widget (Overlay_0, the
-- CONFIGURE panel) gets the navigation rule Stop for Up and Down at every arrange, so Slate looks for the next widget
-- among the panel's own (the rows, then the preset row and CONFIRM below) and never under it (VM, CGS story 22: Down
-- from the enemy grid's last row went to the create screen's CONFIGURE button, Button_216, behind the panel).
--
-- CGS story 23 (core 0.41.0, feature ui.game.tabs.reset): onReset = fn(handle, tabId) | nil, a function or nil. It is
-- handed to the underlying core 55 bar, so X on the screen (the native preprocessor, ui/tabs.lua's drop rules) opens
-- core 59's confirm for the selected tab: a window over the screen with returnTo the selected tab, RESET TAB / CANCEL,
-- a click outside is CANCEL. RESET TAB runs onReset(handle, tabId) with this game tab bar's handle (through
-- C.callDependent; one WARN per bar on a throw). There is no game.tabs.reset: X is the only way to the confirm. The count
-- (ui/tabs.lua T.count) is what is drawn: the marker rows of the screen whose dot shows and whose widget chain is drawn
-- (a row in the collapsed stash, another tab's, isn't), plus the shown dots of the screen's game grids on drawn items
-- (ui/game/grid.lua's marker). With 0, X opens nothing.
--
-- UI design system story 3 (core 61; features ui.place.tab, ui.game.tabs.othersTab): another mod's rows. An element
-- another mod places in this container can name a tab with place.tab; its core.ui publishes the name in the shared
-- variable <core>.ui.gametab.<its mod tag>.<its id> (text.lua X._gameTabSync), read here from the widget's tag (GT._otherTab,
-- bounded and pattern-checked). The row shows on that tab only; a row naming no tab, or an unknown one (one WARN per
-- mod and id), joins othersTab (create's new option, a tab id; default the first tab). Other mods' rows a switch puts
-- aside wait in the stash like this mod's; one that joins the box after the last arrange (its own insert pass) is
-- moved to its tab on the screen's 500 ms tick (the box's child count changed). The container's ScrollBox shows its
-- bar only on overflow (SetAlwaysShowScrollbar(false), once per open), and the row holding keyboard focus is scrolled
-- into view (ScrollWidgetIntoView, no animation) on the key loop's tick.
--
-- UI design system story 5 (CAP-6, CAP-8; feature ui.game.tabs.theme): theme = <theme name> | nil. The bar's owner (this
-- mod) names the screen's theme once: one value per host (a create again with another theme raises, and so does a
-- host another mod already owns with another theme). Every element on the screen that names no style.theme draws in it
-- (other mods' rows too: the name is published in the shared variable <core>.ui.hosttheme.<host>), unless the player's
-- Theme setting is Nightmare or Polar Night, which wins (read at each open). Under a theme whose gameScreen.frame is on
-- (Polar Night) the screen is restyled in place from core's host table (ui/game/look.lua): the bar centred in a
-- panel.tabBar-high strip with a rule under it, the panel's flat background, the screen's texts on the type scale, the
-- rows' arrows and focus look; with an owner the body's bottom is fitted above the footer under every theme. Story 6:
-- core's own Lua state applies and restores every change to the game's widgets; this mod's state only publishes the
-- theme and draws its own pieces (the bar's frame, its own rows' band). remove and the dependent's unload clear the
-- published value, and core's next tick puts the open screen back to its look without this owner.
local BASE = (...):gsub("%.ui%.game%.tabs$", "")
local C = require(BASE .. ".ui.common")
local X = require(BASE .. ".ui.text")
local T = require(BASE .. ".ui.tabs")
local G = require(BASE .. ".ui.game")
local GL = require(BASE .. ".ui.game.look") -- UI design system story 5
local HL = require(BASE .. ".ui.help") -- UI design system story 50

---@class Nucleus.Ui.GameTabsCreateOpts
---@field id string the bar's element id
---@field host string a game screen name ("createServer")
---@field container string widget name of a VerticalBox of that screen
---@field tabs Nucleus.Ui.TabItem[] 1 to 8 tabs
---@field groups table<string, (string|table)[]> tab id (or "none") -> ordered game child names and handles of this mod's elements
---@field fallback? string the tab for a game child named in no group (default the first tab)
---@field selected string the tab shown at every open
---@field onSelect fun(id: string, how: string) runs after a switch the player made ("click", "keys")
---@field keys? boolean LB/RB and Q/E select (default true)
---@field onReset? fun(handle: table, tabId: string) runs after RESET TAB
---@field othersTab? string the tab other mods' rows join when they name none (default the first tab)
---@field theme? "nightmare"|"polar-night" the screen's theme, one value per host

---@class Nucleus.Ui.GameTabs
local GT = {}
-- EUINavigation Up / Down, EUINavigationRule Stop (SlateCore_enums, V8.2.3 dumps)
local NAV_UP, NAV_DOWN, NAV_STOP = 2, 3, 3

-- The container's ancestor just below the screen's root widget (a bounded walk up), or nil: Up and Down Stop on it.
function GT._panelRules(s, box)
    local okR, root = pcall(function() return s.WidgetTree.RootWidget end)
    if not (okR and C.valid(root)) then return nil end
    local ra = root:GetAddress()
    local w = box
    for _ = 1, 16 do
        local okP, par = pcall(function() return w:GetParent() end)
        if not (okP and C.valid(par)) then return nil end
        if par:GetAddress() == ra then
            pcall(function() C.count(); w:SetNavigationRuleBase(NAV_UP, NAV_STOP) end)
            pcall(function() C.count(); w:SetNavigationRuleBase(NAV_DOWN, NAV_STOP) end)
            return w
        end
        w = par
    end
    return nil
end
-- UI design system story 5: under a frame theme, the bar's own frame (barW: its live widget). Story 6: the game's
-- widgets (and the footer fit) are core's own state's (ui/game/look.lua's core tick), never this state's. Never raises.
function GT._look(rec, s, barW)
    if rec.removed or not barW then return end
    local ok, err = pcall(function()
        if rec.bar and not rec.bar.removed then GL.barFrame(barW, C.themeOf(rec.bar)) end
    end)
    if not ok then C.warnOnce("game tabs look " .. rec.id, "game tabs '%s': styling the screen failed: %s", rec.id, (tostring(err):match("^[^\n]*"))) end
end
-- UI design system story 5: with the bar centred (a frame theme), Slate's Up from the first row finds a tab only when
-- one lies above the focused control. So Up from the tab's first entry goes to the selected tab explicitly: on a game
-- row (an Overlay of the host table: one line), its navigation rule; on a game grid (Overlay_738), the grid's first row
-- (grid.lua asks X._gameUpTarget[host]). The rule moves with the first entry: the previous one goes back to Escape
-- (no game widget tree sets a navigation rule: docs/game-ui-components.md 3.16). ws: arrange's wanted list.
local NAV_ESCAPE = 0 -- EUINavigationRule Escape (Explicit is SetNavigationRuleExplicit's)
function GT._upTarget(rec)
    if rec.removed or not (rec.bar and not rec.bar.removed) then return nil end
    if not GL.styled(rec.host, G._poll(rec.host)) then return nil end
    local it = T.itemOf(rec.bar, rec.bar.selected)
    local tw = it and it.ref and C.deref(it.ref)
    local okB, btn = pcall(function() return tw and tw.Btn end)
    return okB and C.valid(btn) and btn or nil
end
function GT._upRule(rec, ws)
    local ok, err = pcall(function()
        X._gameUpTarget = X._gameUpTarget or {}
        X._gameUpTarget[rec.host] = function() return GT._upTarget(rec) end
        local look = C.GAME_SCREENS[rec.host] and C.GAME_SCREENS[rec.host].look
        local rows = {}
        for _, r in ipairs(look and look.rows or {}) do rows[r.row] = true end
        -- a new open: the rule went with the previous screen's widgets (no lookup of their paths: a miss is a scan)
        if rec.upRow and rec.upOpen ~= rec.screenPath then rec.upRow, rec.upRef, rec.upOpen = nil, nil, nil end
        local first = ws[1] and ws[1].key == "bar" and ws[2] or ws[1]
        local target = GT._upTarget(rec)
        local want = (first and first.name and rows[first.name] and target) and first.name or nil
        if rec.upRow and rec.upRow ~= want then
            local old = nil
            for _, e in ipairs(ws) do if e.name == rec.upRow then old = e.w end end
            if not old and rec.upRef then old = C.found(rec.upRef) end -- its path (no weak handle for a game widget)
            if old and not C.alive(old) then old = nil end -- story 30: never a call on one the game destroyed
            if old then pcall(function() C.count(); old:SetNavigationRuleBase(NAV_UP, NAV_ESCAPE) end) end
            rec.upRef = nil
            rec.upRow = nil
        end
        if want then
            C.count(); first.w:SetNavigationRuleExplicit(NAV_UP, target)
            if rec.upRow ~= want then
                rec.upRow, rec.upOpen = want, rec.screenPath
                local okR, p = pcall(C.pathOf, first.w)
                if okR then rec.upRef = p end
            end
        end
    end)
    if not ok then C.warnOnce("game tabs up " .. rec.id, "game tabs '%s': Up to the tabs was not set: %s", rec.id, (tostring(err):match("^[^\n]*"))) end
end
-- The key loop's tick: the band of this mod's own game-style rows (look.lua focusTick's owner mode, text.lua
-- X._gameRowBand draws it); the game rows' band and arrows are core's own state's (its 100 ms tick).
function GT._focusLook(rec)
    if rec.removed then return end
    rec.lookTick = ((rec.lookTick or 0) + 1) % 2 -- every second key tick (66 ms): the band needs no more
    if rec.lookTick ~= 0 then return end
    local s = G._poll(rec.host)
    if not s or rec.screenPath ~= C.pathOf(s) then return end
    GL.focusTick(rec.host, s, X._gameRowBand)
    HL.tickGame(rec.host) -- UI design system story 50: the screen's help line follows the same tick
end

-- theme: nil, or a theme name (pure). Raises "<p>: theme must be ...".
function GT._validTheme(v, p)
    if v == nil then return nil end
    if type(v) ~= "string" or not C.TH.themes[v] then
        C.fail("%s: theme must be one of %s or nil, got %s", p, table.concat(C.TH.names, ", "), C.describe(v))
    end
    return v
end
-- Whether this mod may name theme (nil: none) for host now (pure over C.ownTheme and the published owner): one value
-- per host. Returns nil, or the error text's tail.
function GT._themeConflict(host, theme, ownBars, published, publishedTag, myTag)
    local want = theme or false
    if ownBars > 0 and C.ownTheme[host] ~= nil and C.ownTheme[host] ~= want then
        return string.format("theme '%s' differs from the theme '%s' this mod already named for %s (one theme per screen)",
            tostring(theme or "none"), tostring(C.ownTheme[host] or "none"), host)
    end
    if published ~= nil and publishedTag ~= nil and publishedTag ~= myTag and published ~= want then
        return string.format("%s's theme is already '%s', named by %s (one theme per screen, chosen by its owner)", host,
            tostring(published or "none"), publishedTag)
    end
    return nil
end
local CREATE_KEYS = { id = true, host = true, container = true, tabs = true, groups = true, fallback = true, selected = true,
    onSelect = true, keys = true, onReset = true, -- onReset: CGS story 23
    othersTab = true, -- UI design system story 3 (core 61)
    theme = true } -- UI design system story 5
local KEY_LIST = "container, fallback, groups, host, id, keys, onReset, onSelect, othersTab, selected, tabs, theme"
local GROUP_MAX = 64
local NAME_MAX = 64

local recs = {}     -- id -> rec
local byBox = {}    -- host .. "|" .. container -> rec
GT.handleOf = setmetatable({}, { __mode = "k" })
local warnedName = {} -- "host|container|name" -> true: one WARN per name per Lua state
local warnedTab = {}  -- UI design system story 3: "mod|id" -> true: one WARN per other mod's element naming an unknown tab
local stashSeq = 0
local tickHosts = {} -- UI design system story 3: hosts whose 500 ms tick runs boxTick
local S = { arranges = 0, rebuilds = 0, moved = 0, switches = 0, stashes = 0, unknown = 0, focusRescues = 0 }

local function pre(fn) return C.UI .. ".game.tabs." .. fn end
-- A core 55 tabs error, with this module's prefix (core.ui.tabs.<fn>: -> core.ui.game.tabs.<fn>:).
function GT._rename(err, fn)
    local e = tostring(err)
    local from = C.UI .. ".tabs." .. fn .. ":"
    local i = e:find(from, 1, true)
    if i then e = e:sub(1, i - 1) .. pre(fn) .. ":" .. e:sub(i + #from) end
    return e
end
local function firstLine(e) return (tostring(e):match("^[^\n]*")) end

-- ---------------------------------------------------------------- validation (pure)

local function widgetName(v, what, p)
    if type(v) ~= "string" or v == "" or #v > NAME_MAX or not v:match("^[A-Za-z_][A-Za-z0-9_]*$") then
        C.fail("%s: %s must be a game widget's name (letters, digits and _, 1 to %d, not starting with a digit), got %s", p, what, NAME_MAX, C.describe(v))
    end
    return v
end

-- groups -> { [tabId|"none"] = { { name = <string> } | { el = <element> }, ... } }, validated. tabs: the validated
-- tabs; host, container: where elements must sit. Raises "<p>: ..." naming the key.
function GT._validGroups(v, tabs, host, container, p)
    if type(v) ~= "table" then C.fail("%s: groups must be a table { [tab id] = { entries }, none = { entries } }, got %s", p, C.describe(v)) end
    local ids, idList = {}, {}
    for _, t in ipairs(tabs) do ids[t.id] = true idList[#idList + 1] = t.id end
    idList[#idList + 1] = "none"
    local keys = {}
    for k in pairs(v) do
        if type(k) ~= "string" or not (ids[k] or k == "none") then
            C.fail("%s: groups has an unknown key %s (valid: %s)", p, C.describe(k), table.concat(idList, ", "))
        end
        keys[#keys + 1] = k
    end
    table.sort(keys) -- a stable order for the duplicate check's message
    local out, seen = {}, {}
    for _, k in ipairs(keys) do
        local list = v[k]
        local what = "groups." .. k
        if type(list) ~= "table" then C.fail("%s: %s must be a list of entries (widget names or element handles), got %s", p, what, C.describe(list)) end
        if C.handleOf[list] or C.removedHandle[list] then C.fail("%s: %s must be a list of entries, got an element handle (wrap it in { })", p, what) end
        local n = 0
        for i in pairs(list) do
            if math.type(i) ~= "integer" or i < 1 then C.fail("%s: %s must be a list (keys 1 to n), got key %s", p, what, C.describe(i)) end
            n = n + 1
        end
        for i = 1, n do if list[i] == nil then C.fail("%s: %s must be a sequence (keys 1 to %d without gaps), %s[%d] is missing", p, what, n, what, i) end end
        if n > GROUP_MAX then C.fail("%s: %s has %d entries, at most %d", p, what, n, GROUP_MAX) end
        local entries = {}
        for i = 1, n do
            local e = list[i]
            local ew = what .. "[" .. i .. "]"
            if type(e) == "string" then
                widgetName(e, ew, p)
                if seen[e] then C.fail("%s: %s '%s' is listed twice (also in %s)", p, ew, e, seen[e]) end
                seen[e] = ew
                entries[i] = { name = e }
            elseif type(e) == "table" then
                if C.removedHandle[e] then C.fail("%s: %s is the handle of a removed element ('%s')", p, ew, tostring(C.removedHandle[e])) end
                local el = C.handleOf[e]
                if not el then C.fail("%s: %s is neither a game widget's name nor an element handle of this mod", p, ew) end
                if el.panel or el.place.host ~= host or el.place.container ~= container then
                    C.fail("%s: %s: element '%s' is not placed in %s's '%s' (place it with { host = '%s', container = '%s', ... })", p, ew, el.id, host, container, host, container)
                end
                if k == "none" then C.fail("%s: %s: groups.none takes game widget names only (remove element '%s' instead)", p, ew, el.id) end
                local key = "#el:" .. el.id
                if seen[key] then C.fail("%s: %s: element '%s' is listed twice (also in %s)", p, ew, el.id, seen[key]) end
                seen[key] = ew
                entries[i] = { el = el }
            else
                C.fail("%s: %s must be a game widget's name or an element handle, got %s", p, ew, C.describe(e))
            end
        end
        out[k] = entries
    end
    for _, t in ipairs(tabs) do out[t.id] = out[t.id] or {} end
    out.none = out.none or {}
    return out
end

-- The container's class from the screen class's widget tree template, when that class is loaded: "VerticalBox", another
-- class name, false (not a widget of the screen), or nil (can't tell now). One StaticFindObject (create only).
local function templateClass(host, container)
    local spec = C.GAME_SCREENS[host]
    if not spec then return nil end
    local cls = C.found(spec.class)
    if not cls then return nil end
    local okT, w = pcall(StaticFindObject, spec.class .. ":WidgetTree." .. container)
    if not (okT and C.valid(w)) then return false end
    local okN, n = pcall(function() return w:GetClass():GetFName():ToString() end)
    return okN and n or nil
end
GT._templateClass = templateClass

-- The entries a tab shows, extras included: its group's, then (the fallback tab) the unknown game children and the
-- elements of the container in no group. rec.extraNames / rec.extraEls come from the last arrange.
function GT._entriesOf(rec, tabId)
    local out = {}
    for _, e in ipairs(rec.groups[tabId] or {}) do out[#out + 1] = e end
    if tabId == rec.fallback then
        for _, n in ipairs(rec.extraNames or {}) do out[#out + 1] = { name = n } end
        for _, el in ipairs(rec.extraEls or {}) do out[#out + 1] = { el = el } end
    end
    return out
end

-- The pure plan of an arrange: what the box should hold (keys, in order) given the box's game children and
-- elements now (names: game widget names in box and stash; els: this mod's elements of the container, not the bar).
-- Returns want (list of keys: "bar", "g:<name>", "e:<id>"), unknown (game names in no group or none), loose (elements
-- in no group). Pure: the unit tests drive it.
-- UI design system story 3 (core 61): others (optional) are the other mods' core widgets of the box and stash, in order,
-- each { key = "o:<n>", tab = <the tab it names, or nil>, mod, id }: each joins its named tab when that is one of
-- rec.tabs, else rec.othersTab (an unknown name is listed in the fourth result, badTabs, for one WARN per (mod, id)),
-- and shows at the end of that tab only. Returns want, unknown, loose, badTabs.
function GT._resolveOther(rec, o)
    if o.tab ~= nil then
        for _, t in ipairs(rec.tabs) do if t.id == o.tab then return o.tab, false end end
        return rec.othersTab, true
    end
    return rec.othersTab, false
end
function GT._plan(rec, names, els, selectedId, others)
    local known = {}
    for k, list in pairs(rec.groups) do
        for _, e in ipairs(list) do
            if e.name then known["g:" .. e.name] = k else known["e:" .. e.el.id] = k end
        end
    end
    local unknown, loose = {}, {}
    for _, n in ipairs(names) do if not known["g:" .. n] then unknown[#unknown + 1] = n end end
    for _, el in ipairs(els) do if not known["e:" .. el.id] then loose[#loose + 1] = el end end
    local present = {}
    for _, n in ipairs(names) do present["g:" .. n] = true end
    for _, el in ipairs(els) do present["e:" .. el.id] = true end
    local want = { "bar" }
    local function add(e)
        local key = e.name and ("g:" .. e.name) or ("e:" .. e.el.id)
        if present[key] then want[#want + 1] = key end
    end
    for _, e in ipairs(rec.groups[selectedId] or {}) do add(e) end
    if selectedId == rec.fallback then
        for _, n in ipairs(unknown) do add({ name = n }) end
        for _, el in ipairs(loose) do add({ el = el }) end
    end
    local badTabs = {}
    for _, o in ipairs(others or {}) do
        local tab, bad = GT._resolveOther(rec, o)
        if bad then badTabs[#badTabs + 1] = o end
        if tab == selectedId then want[#want + 1] = o.key end
    end
    return want, unknown, loose, badTabs
end

-- UI design system story 3: one WARN per other mod's element (mod, id) naming a tab this bar doesn't have.
function GT._warnBadTabs(rec, bad)
    for _, o in ipairs(bad) do
        local k = tostring(o.mod) .. "|" .. tostring(o.id)
        if not warnedTab[k] then
            warnedTab[k] = true
            S.badTabs = (S.badTabs or 0) + 1
            C.log.warn("game tabs '%s': %s's element '%s' names tab '%s', which is not one of this bar's; it shows on tab '%s'",
                rec.id, tostring(o.mod), tostring(o.id), tostring(o.tab), rec.othersTab)
        end
    end
end

-- UI design system story 3 (core 61): the tab another mod's core widget names, from its tag ("<core>:<mod>:<id>") and
-- the shared variable that mod's core.ui publishes (text.lua X._gameTabSync). Returns mod, id, tab (nil: none named).
-- Bounded and pattern-checked: the tag is a local widget's, never another player's; a malformed one names no tab.
local TAG_PREFIX = C.LOWER .. ":"
function GT._otherTab(tag)
    if type(tag) ~= "string" or #tag > 200 or tag:sub(1, #TAG_PREFIX) ~= TAG_PREFIX then return nil end
    local mod, id = tag:sub(#TAG_PREFIX + 1):match("^([%w_.%-]+):([%w_.%-#:]+)$")
    if not (mod and id) or #mod > 64 or #id > 64 then return nil end
    local ok, v = pcall(function() return ModRef:GetSharedVariable(X._gameTabKey(mod, id)) end)
    if not (ok and type(v) == "string" and #v >= 1 and #v <= 32 and v:match("^[%w_.%-]+$")) then return mod, id, nil end
    return mod, id, v
end

-- One WARN per unknown game child name per Lua state (host, container and name), naming it and the fallback tab.
function GT._warnUnknown(rec, unknown)
    for _, n in ipairs(unknown) do
        local k = rec.host .. "|" .. rec.container .. "|" .. n
        if not warnedName[k] then
            warnedName[k] = true
            S.unknown = S.unknown + 1
            C.log.warn("game tabs '%s': %s's '%s' has a child '%s' in no group; it shows at the end of tab '%s'", rec.id, rec.host, rec.container, n, rec.fallback)
        end
    end
end

-- ---------------------------------------------------------------- the box (game thread)

local function nameOf(w)
    local ok, n = pcall(function() return w:GetFName():ToString() end)
    return ok and type(n) == "string" and n or nil
end
local function classNameOf(w)
    local ok, n = pcall(function() return w:GetClass():GetFName():ToString() end)
    return ok and type(n) == "string" and n or nil
end
local function children(w)
    local out = {}
    if not w then return out end
    local okN, n = pcall(function() return w:GetChildrenCount() end)
    for i = 0, (okN and tonumber(n) or 0) - 1 do
        local okC, c = pcall(function() return w:GetChildAt(i) end)
        if okC and C.valid(c) then out[#out + 1] = c end
    end
    return out
end

-- Story 14: the Overlay holding the container's ScrollBox (the panel the body sits in), or nil. The tab bar is pinned
-- there, above the body, so the scrollbar moves the rows only.
local function overlayOf(box)
    local okS, sb = pcall(function() return box:GetParent() end)
    if not (okS and C.valid(sb) and classNameOf(sb) == "ScrollBox") then return nil end
    local okO, ov = pcall(function() return sb:GetParent() end)
    if okO and C.valid(ov) and classNameOf(ov) == "Overlay" then return ov end
    return nil
end
GT._overlayOf = overlayOf

-- Takes barW out of the box into the overlay, top and full width (core's look pads the body below it). True when it
-- sits there now. A failed move puts it back in the box and warns once per open; the bar then stays in the box as the
-- game's rows do (arrange keeps it in the order).
function GT._pin(rec, box, barW)
    if rec.pinFailed == rec.screenPath then return false end
    local function fail(msg)
        rec.pinFailed = rec.screenPath
        C.warnOnce("game tabs pin " .. rec.id, "game tabs '%s': the tab bar stays in '%s' and scrolls with its rows: %s", rec.id, rec.container, msg)
        return false
    end
    local ov = overlayOf(box)
    if not ov then return fail("its ScrollBox is not in an Overlay") end
    local okP, par = pcall(function() return barW:GetParent() end)
    local inOv = okP and C.valid(par) and par:GetAddress() == ov:GetAddress()
    if inOv then return true end
    local ok, err = pcall(function()
        if okP and C.valid(par) then C.count(); barW:RemoveFromParent() end
        C.count(); local slot = ov:AddChildToOverlay(barW)
        if not C.valid(slot) then error("no slot", 0) end
        C.count(); slot:SetHorizontalAlignment(0) -- fill
        C.count(); slot:SetVerticalAlignment(1) -- top
    end)
    if ok then return true end
    pcall(function() C.count(); barW:RemoveFromParent() end)
    pcall(function() C.count(); box:AddChild(barW) end)
    return fail(firstLine(err))
end

-- The stash of rec on the open screen s: a collapsed VerticalBox on the screen's root canvas (made once per open).
local function stashOf(rec, s)
    if rec.stashRef then
        local okD, w = pcall(C.deref, rec.stashRef)
        if okD and w then return w end
        pcall(C.free, rec.stashRef)
        rec.stashRef = nil
    end
    local canvas = G._canvasOf(rec.host, s)
    if not canvas then return nil end
    local cls = C.found("/Script/UMG.VerticalBox")
    if not cls then return nil end
    stashSeq = stashSeq + 1
    C.count()
    local st = StaticConstructObject(cls, s.WidgetTree, FName(C.NAME .. "TabStash_" .. tostring(C.modTag) .. "_" .. stashSeq))
    if not C.valid(st) then return nil end
    C.count(); st:SetVisibility(C.VIS.Collapsed) -- before it joins: never drawn, never hit
    C.count(); canvas:AddChildToCanvas(st)
    rec.stashRef = C.ref(st)
    S.stashes = S.stashes + 1
    return st
end
GT._stashOf = stashOf

-- The stash widget of rec if it exists on the open screen (no creation), or nil. text.lua's insert pass scans it.
function GT._stashIfAny(rec)
    if not rec.stashRef then return nil end
    local okD, w = pcall(C.deref, rec.stashRef)
    return okD and w or nil
end

-- Whether w or a descendant holds keyboard focus.
local function focusedIn(w)
    local ok, yes = pcall(function() return w:HasFocusedDescendants() or w:HasKeyboardFocus() end)
    return ok and yes == true
end

-- Puts the box in rec's wanted order for its selected tab (s: the open screen, box: the container; valid only in this
-- call). scrollTop: the scroll box goes back to its start. Returns whether anything moved.
local function arrange(rec, s, box, scrollTop)
    if rec.removed then return false end
    local sp = C.pathOf(s)
    if rec.screenPath ~= sp then
        -- A new open: the selection starts at `selected`, slots and the game's order are read again.
        rec.screenPath, rec.slots, rec.orig = sp, {}, nil
        if rec.stashRef then pcall(C.free, rec.stashRef) rec.stashRef = nil end
        if rec.bar and not rec.bar.removed and rec.bar.selected ~= rec.initial then T._choose(rec.bar, rec.initial, "api", false) end
        scrollTop = true
    end
    local cls = classNameOf(box)
    if cls ~= "VerticalBox" then
        C.warnOnce("game tabs class " .. rec.id, "game tabs '%s': %s's '%s' is a %s, not a VerticalBox; its rows are not put in tabs", rec.id, rec.host, rec.container, tostring(cls))
        return false
    end
    local stash = stashOf(rec, s)
    if not stash then
        C.warnOnce("game tabs stash " .. rec.id, "game tabs '%s': the stash for the rows out of view could not be made; the rows stay as the game has them", rec.id)
        return false
    end
    S.arranges = S.arranges + 1
    local barW = rec.bar and not rec.bar.removed and X._liveWidget(rec.bar) or nil
    if not barW then return false end
    local pinned = GT._pin(rec, box, barW)
    local cur = children(box)
    local inStash = children(stash)
    -- Game children (no core tag) by name; this mod's elements of the container by id; other widgets (another mod's)
    -- stay where they are and follow at the end of every tab.
    local game, names, mine, others, stay = {}, {}, {}, {}, {}
    local barAddr = barW:GetAddress()
    local function sort(c, where)
        local a = c:GetAddress()
        if a == barAddr then return end
        local tag = X._coreTagOf(c)
        if tag then
            local el = X._elOfTag(tag)
            if el and not el.removed and not el.panel and el.place.host == rec.host and el.place.container == rec.container then
                mine[el.id] = { el = el, w = c, where = where }
            elseif not el then
                -- UI design system story 3 (core 61): another mod's widget, in the box or put aside by an earlier switch
                local mod, oid, tab = GT._otherTab(tag)
                others[#others + 1] = { w = c, where = where, key = "o:" .. (#others + 1), mod = mod, id = oid, tab = tab }
            elseif where == "box" then
                stay[#stay + 1] = c -- this mod's widget of another place: left where it is, at the end (its insert pass moves it)
            end
            return
        end
        local n = nameOf(c)
        if n and not game[n] then game[n] = { w = c, where = where } names[#names + 1] = n end
    end
    for _, c in ipairs(cur) do sort(c, "box") end
    for _, c in ipairs(inStash) do sort(c, "stash") end
    if not rec.orig then
        rec.orig = {}
        for _, c in ipairs(cur) do
            local n = (not X._coreTagOf(c)) and nameOf(c) or nil
            if n then rec.orig[#rec.orig + 1] = n end
        end
    end
    for _, n in ipairs(names) do
        local g = game[n]
        if g.where == "box" and not rec.slots[n] then rec.slots[n] = X._saveSlot(g.w) end
    end
    local els = {}
    for _, e in pairs(mine) do els[#els + 1] = e.el end
    table.sort(els, function(a, b) return a.seq < b.seq end)
    -- Also the elements of the container that are attached somewhere else (a fresh widget not yet in either box).
    for _, el in ipairs(C.order) do
        if not el.removed and el ~= rec.bar and not el.panel and el.place.host == rec.host and el.place.container == rec.container and not mine[el.id] then
            local w = X._liveWidget(el)
            if w then mine[el.id] = { el = el, w = w, where = "loose" } els[#els + 1] = el end
        end
    end
    local want, unknown, loose, badTabs = GT._plan(rec, names, els, rec.bar.selected, others)
    rec.extraNames, rec.extraEls = unknown, loose
    GT._warnUnknown(rec, unknown)
    GT._warnBadTabs(rec, badTabs)
    local byKey = {}
    for _, o in ipairs(others) do byKey[o.key] = o end
    local ws = {}
    for _, key in ipairs(want) do
        if key == "bar" then
            if not pinned then ws[#ws + 1] = { w = barW, key = key } end
        elseif key:sub(1, 2) == "g:" then ws[#ws + 1] = { w = game[key:sub(3)].w, key = key, name = key:sub(3) }
        elseif key:sub(1, 2) == "o:" then ws[#ws + 1] = { w = byKey[key].w, key = key } -- UI design system story 3
        else local m = mine[key:sub(3)] ws[#ws + 1] = { w = m.w, key = key, el = m.el } end
    end
    for _, c in ipairs(stay) do ws[#ws + 1] = { w = c, key = "o" } end
    -- This mod's fresh widgets of the container that are in neither box and not wanted: into the stash (held there,
    -- so they live until their tab shows).
    do
        local wantedNow = {}
        for _, e in ipairs(ws) do wantedNow[e.w:GetAddress()] = true end
        for _, m in pairs(mine) do
            if m.where == "loose" and not wantedNow[m.w:GetAddress()] then
                local okL = pcall(function() C.count(); stash:AddChild(m.w) end)
                if okL then S.moved = S.moved + 1 end
            end
        end
    end
    local k = 1
    while k <= #cur and k <= #ws and cur[k]:GetAddress() == ws[k].w:GetAddress() do k = k + 1 end
    local moved = false
    if k <= #ws or k <= #cur then
        moved = true
        S.rebuilds = S.rebuilds + 1
        local wanted = {}
        for _, e in ipairs(ws) do wanted[e.w:GetAddress()] = true end
        local hadFocus = false
        -- Pickers of everything that will be added back, read before any move.
        local picks = {}
        for i = k, #ws do picks[i] = X._pickersOf(ws[i].w) end
        for i = k, #cur do
            local c = cur[i]
            if focusedIn(c) then hadFocus = true end -- unwanted, or wanted but taken out and added back
            local pk = (not wanted[c:GetAddress()]) and X._pickersOf(c) or nil
            local ok, err = pcall(function() C.count(); box:RemoveChild(c) end)
            if not ok then C.warnOnce("game tabs remove " .. rec.id, "game tabs '%s': taking a row out of '%s' failed: %s", rec.id, rec.container, firstLine(err)) end
            if ok and not wanted[c:GetAddress()] then
                local okA, errA = pcall(function() C.count(); stash:AddChild(c) end)
                if okA then
                    S.moved = S.moved + 1
                    if pk and #pk > 0 then X._restorePickers(pk, rec.container) end
                else
                    C.warnOnce("game tabs stash add " .. rec.id, "game tabs '%s': putting a row aside failed: %s", rec.id, firstLine(errA))
                end
            end
        end
        local stashAddr = stash:GetAddress()
        for i = k, #ws do
            local e = ws[i]
            local c = e.w
            local okP, par = pcall(function() return c:GetParent() end)
            if okP and C.valid(par) and par:GetAddress() == stashAddr then pcall(function() C.count(); stash:RemoveChild(c) end) end
            local ok, err = pcall(function() C.count(); box:AddChild(c) end)
            if ok then
                if e.name and rec.slots[e.name] then X._restoreSlot(c, rec.slots[e.name], rec.container) end
                -- CGS story 22: 4 below the bar (was 8), so ENEMIES with its 2 x 7 grid fits at 720p
                if e.key == "bar" then pcall(function() C.count(); c.Slot:SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = C.TH.themes.nightmare.gameBarGap }) end) end
                if picks[i] and #picks[i] > 0 then X._restorePickers(picks[i], rec.container) end
            else
                C.warnOnce("game tabs add " .. rec.id, "game tabs '%s': putting a row into '%s' failed: %s", rec.id, rec.container, firstLine(err))
            end
        end
        if hadFocus then
            -- The focused row left the box: focus goes to the selected tab (so the D-pad and Accept keep working).
            local it = T.itemOf(rec.bar, rec.bar.selected)
            local tw = it and it.ref and C.deref(it.ref)
            if tw then
                pcall(function() C.count(); tw.Btn:SetKeyboardFocus() end)
                S.focusRescues = S.focusRescues + 1
            end
        end
    end
    -- This mod's elements in the box: their like slots and visibility, as the insert pass does.
    for _, e in ipairs(ws) do
        if e.el then X._afterInsert(e.el, e.w, s) end
    end
    -- CGS story 22: Up and Down stay inside the panel (never to the screen's widgets behind it)
    pcall(GT._panelRules, s, box)
    -- UI design system story 5: the screen in its theme (the game's widgets restyled in place), the bar's frame, and Up
    -- from the tab's first row to the selected tab (centred tabs may not lie above a row's controls)
    GT._look(rec, s, barW)
    GT._upRule(rec, ws)
    -- CGS story 22: a game grid inside a moved row sets its rows' rules again (their Slate widgets are new)
    for _, f in ipairs(X._movedHooks) do
        local okH, errH = pcall(f, rec.host)
        if not okH then C.warnOnce("game tabs moved hook " .. rec.id, "game tabs '%s': a hook after the move failed: %s", rec.id, firstLine(errH)) end
    end
    if scrollTop then
        local okP, par = pcall(function() return box:GetParent() end)
        if okP and C.valid(par) and classNameOf(par) == "ScrollBox" then
            pcall(function() C.count(); par:ScrollToStart() end)
            -- UI design system story 3 (core 61): its bar only when the tab's rows overflow
            if rec.barShownFor ~= sp then
                local okA = pcall(function() C.count(); par:SetAlwaysShowScrollbar(false) end)
                if okA then rec.barShownFor = sp end
            end
        end
    end
    local okN, n = pcall(function() return box:GetChildrenCount() end)
    rec.lastCount = okN and tonumber(n) or nil -- UI design system story 3: the 500 ms tick re-arranges when it changes
    return moved
end
GT._arrange = arrange

-- UI design system story 3 (core 61): the screen's 500 ms tick: another mod's row that joined the box after the last
-- arrange (its own insert pass) goes to its named tab now, not to the end of the tab shown.
local function boxTick(rec, s)
    if rec.removed or rec.screenPath ~= C.pathOf(s) then return end
    local box = X._gameBox(rec.host, s, rec.container)
    if not box then return end
    local okN, n = pcall(function() return box:GetChildrenCount() end)
    if okN and rec.lastCount and tonumber(n) ~= rec.lastCount then
        S.lateArranges = (S.lateArranges or 0) + 1
        arrange(rec, s, box, false)
    end
end
GT._boxTick = boxTick

-- UI design system story 3 (core 61): focus moved by keys (Slate's own navigation on the game screen) scrolls the row
-- holding it into view in the container's ScrollBox (ScrollWidgetIntoView, no animation); polled on the key loop's
-- tick (33 ms), one HasFocusedDescendants call while nothing in the box holds focus.
local function focusScroll(rec)
    if rec.removed then return end
    local s = G._poll(rec.host)
    if not s or rec.screenPath ~= C.pathOf(s) then return end
    local box = X._gameBox(rec.host, s, rec.container)
    if not box then return end
    local okF, any = pcall(function() return box:HasFocusedDescendants() end)
    if not (okF and any == true) then rec.focusAddr = nil return end
    for _, c in ipairs(children(box)) do
        if focusedIn(c) then
            local a = c:GetAddress()
            if a ~= rec.focusAddr then
                rec.focusAddr = a
                local okP, par = pcall(function() return box:GetParent() end)
                if okP and C.valid(par) and classNameOf(par) == "ScrollBox" then
                    local okS = pcall(function() C.count(); par:ScrollWidgetIntoView(c, false, 0, 0) end)
                    if okS then S.focusScrolls = (S.focusScrolls or 0) + 1 end
                end
            end
            return
        end
    end
end
GT._focusScroll = focusScroll

-- text.lua's insert pass for a managed container (s, box: valid only in this call).
local function manager(rec)
    return {
        -- only this open's stash: a closed screen's (not collected yet) still holds that open's row widgets, which
        -- must never be reused on the new screen (VM, story 21's first screen run)
        stash = function(s)
            if not (s and rec.screenPath == C.pathOf(s)) then return nil end
            local st = GT._stashIfAny(rec)
            local list = { st }
            -- story 14: the pinned bar sits in the panel's Overlay, so the scan finds it and never makes a second one
            local box = X._gameBox(rec.host, s, rec.container)
            local ov = box and overlayOf(box)
            if ov and rec.pinFailed ~= rec.screenPath then list[#list + 1] = ov end
            return #list > 0 and list or nil
        end,
        arrange = function(s, box)
            local ok, res = pcall(arrange, rec, s, box, false)
            if not ok then C.warnOnce("game tabs arrange " .. rec.id, "game tabs '%s': arranging '%s' failed: %s", rec.id, rec.container, firstLine(res)) end
        end,
    }
end

-- The switch after a selection (a click, the keys, select): the live screen's box arranged now.
GT._manager = manager -- test seam: the insert pass's manager of rec
local function switchNow(rec)
    if rec.removed then return end
    local s = G._poll(rec.host)
    if not s then return end
    local box = X._gameBox(rec.host, s, rec.container)
    if not box then return end
    S.switches = S.switches + 1
    arrange(rec, s, box, true)
end
GT._switchNow = switchNow

-- Pure: the bar's drawn state now (drawn: boolean) after rec.drawn; true when it went from not drawn to drawn (the
-- panel opened again on the same screen: CONFIGURE after CONFIRM). Updates rec.drawn.
function GT._drawnStep(rec, drawn)
    local was = rec.drawn
    rec.drawn = drawn == true
    return rec.drawn and was == false
end

-- ui/tabs.lua's key tick (every 33 ms while the bar is keyed): the panel opened again: the bar back on `selected`
-- (no onSelect) and the box switched, the scroll at the top (the user's decision: CONFIGURE opens on MATCH every time).
local function onDrawn(rec, drawn)
    if rec.removed or not GT._drawnStep(rec, drawn) then return end
    if rec.bar and not rec.bar.removed then T._choose(rec.bar, rec.initial, "api", false) end
    switchNow(rec)
end
GT._onDrawn = onDrawn

-- ---------------------------------------------------------------- public

local function newHandle(id)
    return setmetatable({}, {
        __index = { id = id },
        __newindex = function() error(C.UI .. ".game.tabs: handles are read-only", 2) end,
        __metatable = "game tab bar handle",
        __tostring = function() return "game tab bar '" .. id .. "'" end,
    })
end

local function recOf(h, fn)
    if type(h) ~= "table" then C.fail("%s: expected a game tab bar handle, got %s", pre(fn), C.describe(h)) end
    local rec = GT.handleOf[h]
    if not rec then C.fail("%s: not a game tab bar handle (use the handle that game.tabs.create returned)", pre(fn)) end
    if rec.removed then C.fail("%s: game tab bar '%s' was removed", pre(fn), rec.id) end
    return rec
end

local function argc(fn, want, n, what)
    if n ~= want then C.fail("%s: expected %d argument%s (%s), got %d", pre(fn), want, want == 1 and "" or "s", what, n) end
end

local function onSelectOf(rec)
    return function(id, how)
        local ok, err = pcall(switchNow, rec)
        if not ok then C.warnOnce("game tabs switch " .. rec.id, "game tabs '%s': switching to '%s' failed: %s", rec.id, tostring(id), firstLine(err)) end
        if type(rec.onSelect) == "function" then
            local okD, errD = C.callDependent(rec.onSelect, id, how)
            if not okD and not rec.warnedSelect then
                rec.warnedSelect = true
                C.log.warn("game tab bar '%s' onSelect: %s", rec.id, firstLine(errD))
            end
        end
    end
end

-- CGS story 23: the core 55 bar's onReset (nil without the dependent's): the dependent's onReset with this game tab
-- bar's handle. Runs inside tabs.lua's C.callDependent, so a throw is that bar's one WARN.
local function onResetOf(rec)
    if type(rec.onReset) ~= "function" then return nil end
    return function(_, tabId)
        if rec.removed or type(rec.onReset) ~= "function" then return end
        return rec.onReset(rec.handle, tabId)
    end
end
GT._onResetOf = onResetOf

-- UI design system story 11 (CAP-8): the Theme setting changed while a screen with this state's bar is open: the
-- screen's themes are read again and the bar's rows arranged again in them (core's state restyles the game's own
-- widgets on its tick). One polling ticker per host, added at the first bar there. Never raises.
function GT._retheme()
    local done = {}
    for _, rec in pairs(recs) do
        local host = rec.host
        if host and not done[host] and G._openNow(host) then
            done[host] = true
            pcall(C.refreshHostTheme, host)
        end
    end
    for _, rec in pairs(recs) do
        local okS, errS = pcall(function()
            local s = G._poll(rec.host)
            local box = s and rec.container and X._gameBox(rec.host, s, rec.container)
            if box then arrange(rec, s, box, false) end
        end)
        if not okS then C.warnOnce("game tabs retheme " .. tostring(rec.id), "game tabs '%s': drawing the rows in the new theme failed: %s", tostring(rec.id), firstLine(errS)) end
    end
end
C.onThemeSetting(GT._retheme)
local pollers = {}
local function ensurePoller(host)
    if pollers[host] then return end
    pollers[host] = true
    G._ticker(host, function() C.pollThemeSetting() end)
end

---Creates (or replaces) a tab bar over a game screen's own rows (core.ui.game.tabs.create).
---@param opts Nucleus.Ui.GameTabsCreateOpts
---@param ... any ignored; extra arguments raise
---@return table handle
---@since 0.38.0
function GT.create(opts, ...)
    C.enter("game.tabs.create")
    local p = pre("create")
    if type(opts) ~= "table" then C.fail("%s: expected a table { %s }, got %s", p, KEY_LIST, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", p, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not CREATE_KEYS[k] then C.fail("%s: unknown key %s (valid: %s)", p, C.describe(k), KEY_LIST) end
    end
    local id = X._validId(opts.id, "game.tabs.create")
    local host = opts.host
    if not C.gameScreen(host) then C.fail("%s: host must be a game screen (%s), got %s", p, C.GAME_SCREEN_NAMES, C.describe(host)) end
    -- core story 62: the pause menu has no tab bar (LB / RB, Q and E would meet its own Escape and Start close)
    if not C.keyedScreen(host) then C.fail("%s: the %s screen has no tab bar (its keys stay the game's; use a window over it for key-driven UI; screens with a tab bar: %s)", p, host, C.KEYED_SCREEN_NAMES) end
    local container = widgetName(opts.container, "container", p)
    local tabs = T._validTabs(opts.tabs, p)
    local groups = GT._validGroups(opts.groups, tabs, host, container, p)
    local fallback = opts.fallback
    if fallback == nil then fallback = tabs[1].id end
    local okF = false
    for _, t in ipairs(tabs) do if t.id == fallback then okF = true end end
    if not okF then C.fail("%s: fallback must be one of the tab ids, got %s", p, C.describe(fallback)) end
    -- UI design system story 3 (core 61): the tab other mods' rows join when they name none (or an unknown one)
    local othersTab = opts.othersTab
    if othersTab == nil then othersTab = tabs[1].id end
    local okO = false
    for _, t in ipairs(tabs) do if t.id == othersTab then okO = true end end
    if not okO then C.fail("%s: othersTab must name one of its tabs, got %s", p, C.describe(othersTab)) end
    local sel = opts.selected
    if type(sel) ~= "string" then C.fail("%s: selected must be a tab id (a string), got %s", p, C.describe(sel)) end
    local st
    for _, t in ipairs(tabs) do if t.id == sel then st = t end end
    if not st then C.fail("%s: selected '%s' is not one of the tabs", p, (sel:sub(1, 32):gsub("[^%w%p ]", "?"))) end
    if st.disabled then C.fail("%s: selected '%s' is disabled (select an enabled tab)", p, sel) end
    if type(opts.onSelect) ~= "function" then C.fail("%s: onSelect must be a function, got %s", p, C.describe(opts.onSelect)) end
    if opts.keys ~= nil and type(opts.keys) ~= "boolean" then C.fail("%s: keys must be a boolean or nil, got %s", p, C.describe(opts.keys)) end
    local keys = opts.keys ~= false
    if opts.onReset ~= nil and type(opts.onReset) ~= "function" then C.fail("%s: onReset must be a function or nil, got %s", p, C.describe(opts.onReset)) end -- CGS story 23
    -- UI design system story 5: the screen's theme, one value per host
    local theme = GT._validTheme(opts.theme, p)
    do
        local ownBars = 0
        for _, r in pairs(recs) do if r.host == host and not r.removed then ownBars = ownBars + 1 end end
        local okP, pv = pcall(function() return ModRef:GetSharedVariable(C.hostThemeKey(host)) end)
        local pubTheme, pubTag = C.parseHostTheme(okP and pv or nil)
        local why = GT._themeConflict(host, theme, ownBars, pubTheme, pubTag, C.modTag)
        if why then C.fail("%s: %s", p, why) end
    end
    local other = byBox[host .. "|" .. container]
    if other and other.id ~= id and not other.removed then C.fail("%s: %s's '%s' already has game tab bar '%s' (one per container)", p, host, container, other.id) end
    local existing = recs[id]
    if existing and existing.removed then existing = nil end
    if existing and (existing.host ~= host or existing.container ~= container) then
        C.fail("%s: id '%s' is already the game tab bar of %s's '%s'", p, id, existing.host, existing.container)
    end
    local el = C.els[id]
    if el and not el.removed and not (existing and existing.bar == el) then
        C.fail("%s: id '%s' is already %s of this mod", p, id, C.ARTICLE[el.kind] or el.kind)
    end
    local tc = templateClass(host, container)
    if tc == false then C.fail("%s: container '%s' is not a widget of the %s screen", p, container, host) end
    if tc ~= nil and tc ~= "VerticalBox" then C.fail("%s: container '%s' is a %s, not a VerticalBox", p, container, tc) end
    -- Valid: register first (so the insert pass the bar's create queues finds the manager), then the bar.
    local rec = existing or { id = id, host = host, container = container }
    rec.tabs, rec.groups, rec.fallback, rec.initial, rec.onSelect, rec.keys = tabs, groups, fallback, sel, opts.onSelect, keys
    rec.onReset = opts.onReset -- CGS story 23
    rec.othersTab = othersTab -- UI design system story 3
    rec.onTick = function()
        focusScroll(rec) -- ui/tabs.lua's key loop: the focused row scrolled into view
        GT._focusLook(rec) -- UI design system story 5: the focused row's band and the hot arrows
    end
    if not tickHosts[host] then -- UI design system story 3: the screen's 500 ms tick (one per host and Lua state)
        tickHosts[host] = true
        pcall(G._ticker, host, function(s)
            for _, r in pairs(recs) do
                if r.host == host and not r.removed then
                    local okT, errT = pcall(boxTick, r, s)
                    if not okT then C.warnOnce("game tabs tick " .. r.id, "game tabs '%s': its tick failed: %s", r.id, firstLine(errT)) end
                end
            end
        end)
    end
    recs[id] = rec
    byBox[host .. "|" .. container] = rec
    X._setBoxManager(host, container, manager(rec))
    local tabsArg = {}
    for i, t in ipairs(tabs) do tabsArg[i] = { id = t.id, label = t.label, badge = t.badge ~= "" and t.badge or nil, disabled = t.disabled or nil } end
    local okB, bh = pcall(T.create, { id = id, place = { host = host, container = container, index = 1 }, tabs = tabsArg,
        selected = rec.bar and rec.bar.selected or sel, onSelect = onSelectOf(rec), keys = keys, onReset = onResetOf(rec) })
    if not okB then
        if not existing then
            recs[id] = nil
            byBox[host .. "|" .. container] = nil
            X._setBoxManager(host, container, nil)
        end
        error(GT._rename(bh, "create"), 0)
    end
    rec.bar = C.handleOf[bh]
    rec.bar.gameTabs = rec -- tabs.lua: the drawn check and the focus poll for a bar on a game screen
    -- UI design system story 5: this mod owns the screen's theme from now on (published for the other mods' states and
    -- core's); an open screen reads it again now (its next arrange draws it)
    rec.theme = theme
    GL.own(host, theme or false)
    ensurePoller(host)
    if G._openNow(host) then pcall(C.refreshHostTheme, host) end
    rec.onDrawn = function(drawn) onDrawn(rec, drawn) end
    if not rec.handle then
        rec.handle = newHandle(id)
        GT.handleOf[rec.handle] = rec
    end
    if existing then
        -- New groups on an open screen: the box follows now (the bar's own widgets were rebuilt by tabs.create).
        local okS, errS = pcall(function()
            local s = G._poll(host)
            local box = s and X._gameBox(host, s, container)
            if box then arrange(rec, s, box, false) end
        end)
        if not okS then C.warnOnce("game tabs regroup " .. id, "game tabs '%s': applying the new groups failed: %s", id, firstLine(errS)) end
    end
    return rec.handle
end

---Shows a tab now without running onSelect (core.ui.game.tabs.select).
---@param h table the bar handle
---@param id string an enabled tab's id
---@param ... any ignored; extra arguments raise
---@since 0.38.0
function GT.select(h, ...)
    C.enter("game.tabs.select")
    argc("select", 2, 1 + select("#", ...), "handle, id")
    local rec = recOf(h, "select")
    local id = (...)
    if type(id) ~= "string" then C.fail("%s: id must be a tab id (a string), got %s", pre("select"), C.describe(id)) end
    local t
    for _, x in ipairs(rec.tabs) do if x.id == id then t = x end end
    if not t then C.fail("%s: '%s' is not a tab of game tab bar '%s'", pre("select"), (id:sub(1, 32):gsub("[^%w%p ]", "?")), rec.id) end
    if t.disabled then C.fail("%s: tab '%s' is disabled", pre("select"), id) end
    if T._choose(rec.bar, id, "api", false) then
        local ok, err = pcall(switchNow, rec)
        if not ok then C.warnOnce("game tabs switch " .. rec.id, "game tabs '%s': switching to '%s' failed: %s", rec.id, id, firstLine(err)) end
    end
end

---The selected tab's id (core.ui.game.tabs.selected).
---@param h table the bar handle
---@param ... any ignored; extra arguments raise
---@return string id
---@since 0.38.0
function GT.selected(h, ...)
    C.enter("game.tabs.selected")
    argc("selected", 1, 1 + select("#", ...), "handle")
    local rec = recOf(h, "selected")
    return rec.bar.selected
end

---Sets or clears a tab's badge text (core.ui.game.tabs.setBadge).
---@param h table the bar handle
---@param id string the tab's id
---@param text? string 0 to 8 bytes; nil or "" shows none
---@param ... any ignored; extra arguments raise
---@since 0.38.0
function GT.setBadge(h, ...)
    C.enter("game.tabs.setBadge")
    local n = 1 + select("#", ...)
    if n ~= 3 and n ~= 2 then C.fail("%s: expected 2 or 3 arguments (handle, id, text or nil), got %d", pre("setBadge"), n) end
    local rec = recOf(h, "setBadge")
    local ok, err = pcall(T.setBadge, rec.bar.handle, ...)
    if not ok then error(GT._rename(err, "setBadge"), 0) end
end

---Turns the bar's LB/RB and Q/E keys on or off (core.ui.game.tabs.setKeys).
---@param h table the bar handle
---@param on boolean
---@param ... any ignored; extra arguments raise
---@since 0.38.0
function GT.setKeys(h, ...)
    C.enter("game.tabs.setKeys")
    argc("setKeys", 2, 1 + select("#", ...), "handle, on")
    local rec = recOf(h, "setKeys")
    local on = (...)
    if type(on) ~= "boolean" then C.fail("%s: on must be a boolean, got %s", pre("setKeys"), C.describe(on)) end
    rec.keys = on
    T.setKeys(rec.bar.handle, on)
end

-- UI design system story 39 (core 0.56.0, feature ui.game.tabs.askReset): askReset(handle) -> boolean opens the reset confirm
-- of a bar made with onReset, as X on the screen does (on the next UI tick: a click's hook can't open a window). false (and
-- nothing opens) when no custom value shows, or while a window of core is open, a text box types or the Settings overlay is
-- open (the key loop's drop rules). It raises for a bar without onReset. A hint bar's RESET TAB click calls it.
---Opens the bar's reset confirm as X does, on the next UI tick (core.ui.game.tabs.askReset); the bar needs onReset.
---@param h table the bar handle
---@param ... any ignored; extra arguments raise
---@return boolean asked false when no custom value shows or the key loop's drop rules apply (a core window open, a text box typing)
---@since 0.53.0
function GT.askReset(h, ...)
    C.enter("game.tabs.askReset")
    argc("askReset", 1, 1 + select("#", ...), "handle")
    local rec = recOf(h, "askReset")
    if type(rec.onReset) ~= "function" then C.fail("%s: game tab bar '%s' has no onReset (create it with onReset)", pre("askReset"), rec.id) end
    return T._askReset(rec.bar) == true
end

-- Every game child back in the box in the game's order (the open screen s), the stash emptied and removed.
local function restoreBox(rec, s, box)
    if not rec.orig then return end -- an arrange that stopped before reading the game's order: nothing moved
    local stash = GT._stashIfAny(rec)
    local byName = {}
    for _, c in ipairs(children(box)) do local n = nameOf(c) if n then byName[n] = c end end
    for _, c in ipairs(children(stash)) do local n = nameOf(c) if n then byName[n] = c end end
    local cur = children(box)
    -- UI design system story 3: other mods' widgets put aside by a switch come back too (at the end, with the rest)
    for _, c in ipairs(children(stash)) do if X._coreTagOf(c) then cur[#cur + 1] = c end end
    local picks = {}
    for _, n in ipairs(rec.orig or {}) do local c = byName[n] if c then picks[n] = X._pickersOf(c) end end
    for _, c in ipairs(cur) do pcall(function() C.count(); box:RemoveChild(c) end) end
    for _, c in ipairs(children(stash)) do pcall(function() C.count(); stash:RemoveChild(c) end) end
    for _, n in ipairs(rec.orig or {}) do
        local c = byName[n]
        if c then
            pcall(function() C.count(); box:AddChild(c) end)
            if rec.slots[n] then X._restoreSlot(c, rec.slots[n], rec.container) end
            if picks[n] and #picks[n] > 0 then X._restorePickers(picks[n], rec.container) end
        end
    end
    -- this mod's (and others') core widgets that were in the box: back at the end; the insert pass orders them
    for _, c in ipairs(cur) do
        local okP, par = pcall(function() return c:GetParent() end)
        if not (okP and C.valid(par)) and X._coreTagOf(c) then pcall(function() C.count(); box:AddChild(c) end) end
    end
    if stash then pcall(function() C.count(); stash:RemoveFromParent() end) end
end

---Removes the bar and puts every game row back in the box in the game's order (core.ui.game.tabs.remove).
---@param h table the bar handle
---@param ... any ignored; extra arguments raise
---@since 0.38.0
function GT.remove(h, ...)
    C.enter("game.tabs.remove")
    argc("remove", 1, 1 + select("#", ...), "handle")
    if type(h) == "table" and GT.handleOf[h] and GT.handleOf[h].removed then return end -- idempotent
    local rec = recOf(h, "remove")
    local s = G._poll(rec.host)
    local box = s and X._gameBox(rec.host, s, rec.container)
    if s and box and rec.screenPath == C.pathOf(s) then
        local ok, err = pcall(restoreBox, rec, s, box)
        if not ok then C.warnOnce("game tabs restore " .. rec.id, "game tabs '%s': putting the rows back failed: %s", rec.id, firstLine(err)) end
    end
    -- UI design system story 5: the first row's explicit Up (to a tab button that goes now) back to Escape
    if rec.upRef and s and rec.upOpen == rec.screenPath and rec.screenPath == C.pathOf(s) then
        local w = C.found(rec.upRef)
        if w and C.alive(w) then pcall(function() C.count(); w:SetNavigationRuleBase(NAV_UP, NAV_ESCAPE) end) end
    end
    rec.upRow, rec.upRef, rec.upOpen = nil, nil, nil
    rec.removed = true
    recs[rec.id] = nil
    -- UI design system story 5: the last bar of this mod on the host gives up the screen's theme; the open screen goes
    -- back to the look it has without this mod at core's next tick (story 6: core's own state restores, not this one)
    local left = 0
    for _, r in pairs(recs) do if r.host == rec.host and not r.removed then left = left + 1 end end
    if left == 0 then
        local okD, errD = pcall(GL.disown, rec.host)
        if not okD then C.warnOnce("game tabs disown " .. rec.id, "game tabs '%s': giving up the screen's theme failed: %s", rec.id, firstLine(errD)) end
    end
    if byBox[rec.host .. "|" .. rec.container] == rec then byBox[rec.host .. "|" .. rec.container] = nil end
    X._setBoxManager(rec.host, rec.container, nil)
    if rec.stashRef then pcall(C.free, rec.stashRef) rec.stashRef = nil end
    if rec.bar and not rec.bar.removed then pcall(T.remove, rec.bar.handle) end
    X._queueInsert(rec.host, rec.container) -- the elements back in their own places
end

function GT.stats()
    local out = {}
    for k, v in pairs(S) do out[k] = v end
    return out
end
GT._S, GT._recs = S, recs
function GT._reset() for k in pairs(recs) do recs[k] = nil end for k in pairs(byBox) do byBox[k] = nil end for k in pairs(warnedName) do warnedName[k] = nil end for k in pairs(warnedTab) do warnedTab[k] = nil end for k in pairs(C.ownTheme) do C.ownTheme[k] = nil end end
return GT
