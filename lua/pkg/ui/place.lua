-- UI-3 (story 9): placement by intent. Exposed as core.ui.place(handle, intent) and core.ui.elements([host]).
--
--   { host = "hud" | "journal", corner = "top-left" | "top-right" | "bottom-left" | "bottom-right",
--     gap = "tight" | "normal" | "loose", offset = { x = <number>, y = <number> } }
--   { host = "journal", corner = <corner>, region = <region>, inset = <gap>, gap = <gap>, offset = { x, y } }
--   { host = "hud", near = "crosshair", side = "right" | "left" | "above" | "below",
--     align = "center" | "start" | "end", gap = <gap>, offset = { x, y } }
--   { host = "journal", near = <region>, side = ..., align = ..., gap = <gap>, offset = { x, y } }
--   { host = "hud" | "journal", absolute = { anchor = <corner> | "center", x = <number>, y = <number> } }
--
--   { panel = <panel handle> }        (story 14) inside a panel: the panel arranges it; no other key goes with it
--   { host = <game screen>, container = <game widget name>, after = <name> | before = <name> | index = n | at = "end" }
--                                     (core story 32) inside one of the game's own boxes on a game screen (createServer):
--                                     after or before a named game child, before the game's n-th child, or at the end
--
-- host "journal" (story 13) is the Journal's map page (journal.lua). Story 19 (core 0.6.0, CAP-10): named regions of
-- the open Journal (REGIONS below). A journal corner sits inside a region (a plain journal corner means "cover"), and
-- a journal near names a region. Exact regions (cover, page-left, page-right, binder) come from their stretched canvas
-- slots: the element gets a point anchor on the region's edge, valid before the first paint and at any resolution.
-- Measured regions (map, map-header, match, tasks, ammo) sit inside box panels: their rectangle comes from core's
-- ModActor helper <Core>_RectIn after the first paint; until it is valid the element stays collapsed. They are re-read
-- every journal tick until valid, then every REGION_TICKS ticks, and re-placed only when the rectangle changes.
--
-- All numbers are canvas units (screen pixels / the game's DPI scale). Defaults: host "hud", gap "normal",
-- side "right", align "center", absolute anchor "top-left", inset = gap. Elements of one mod in the same corner (of
-- the same host and region) stack in creation order: the first sits inset from both edges, each later one gap after
-- the previous; absolute elements and hidden ones take no space. No cross-mod stacking in v0.
--
-- UI design system story 3: { screen = <panel window>, area = "tabs" | "banner" } (a window opened with a title; area
-- goes with screen only, exclusive with corner, near and absolute): the element joins the panel's top bar (centred) or
-- banner area (the card's inner width) instead of the canvas (screen.lua X._areaBoxOf). A game container intent takes
-- tab = <tab id> (1-32 bytes of %w_.-): the tab of the container's game tab bar the element joins (core 61).
local BASE = (...):gsub("%.ui%.place$", "")
local C = require(BASE .. ".ui.common")

---@class Nucleus.Ui.PlaceOffset
---@field x number
---@field y number

---@class Nucleus.Ui.PlaceAbsolute
---@field anchor "top-left"|"top-right"|"bottom-left"|"bottom-right"|"center"
---@field x number
---@field y number

---A placement intent: exactly one of corner, near, absolute (or panel, list, row, container, screen+area).
---@class Nucleus.Ui.PlaceIntent
---@field host? string "hud", "journal", "menu", "screen" or a game screen ("createServer"); default "hud"
---@field corner? "top-left"|"top-right"|"bottom-left"|"bottom-right"
---@field near? string "crosshair" (hud) or a Journal region name
---@field absolute? Nucleus.Ui.PlaceAbsolute
---@field gap? string "tight", "normal" or "loose" ("compact" in a list)
---@field offset? Nucleus.Ui.PlaceOffset
---@field side? "right"|"left"|"above"|"below" with near
---@field align? "center"|"start"|"end" with near
---@field region? string a Journal region, with corner (host "journal")
---@field inset? string a gap name, with region
---@field panel? table a panel handle: the element goes inside it
---@field list? table a list handle: the element goes inside it
---@field row? table a row handle: the element goes inside it
---@field fill? number weight 0.1 to 16 inside a row
---@field screen? table a window handle (host "screen")
---@field area? "tabs"|"banner" a panel window's top bar or banner area (with screen)
---@field container? string a game screen box's widget name (host a game screen)
---@field after? string a game child's name, with container
---@field before? string a game child's name, with container
---@field index? integer insert before the game's n-th child, with container
---@field at? "end" with container
---@field tab? string a tab id of the container's game tab bar, with container

---@class Nucleus.Ui
local P = {}

-- Gap names (story 9: tight, normal, loose) on the default theme's space scale (theme.gap: s, l, xxl); an element's
-- own theme's units are put in on every attach and placement (text.lua X._respace), since its window's theme is decided
-- when it opens.
local TH = C.TH
local DEF = TH.resolve().gap
local GAP = { tight = DEF.tight, normal = DEF.normal, loose = DEF.loose }
local GAP_NAMES = "tight, normal, loose"
-- Core story 27: a list's and a row's gap between children also takes "compact" (xs; a list's default). Placement
-- intents and panels keep GAP.
local LIST_GAP = { compact = DEF.compact, tight = DEF.tight, normal = DEF.normal, loose = DEF.loose }
local LIST_GAP_NAMES = "compact, tight, normal, loose"
local CORNERS = {
    ["top-left"]     = { ax = 0, ay = 0, sx = 1,  sy = 1 },
    ["top-right"]    = { ax = 1, ay = 0, sx = -1, sy = 1 },
    ["bottom-left"]  = { ax = 0, ay = 1, sx = 1,  sy = -1 },
    ["bottom-right"] = { ax = 1, ay = 1, sx = -1, sy = -1 },
}
local CORNER_NAMES = "top-left, top-right, bottom-left, bottom-right"
local ANCHORS = {
    ["top-left"] = { 0, 0 }, ["top-right"] = { 1, 0 }, ["bottom-left"] = { 0, 1 }, ["bottom-right"] = { 1, 1 },
    center = { 0.5, 0.5 },
}
local ANCHOR_NAMES = "top-left, top-right, bottom-left, bottom-right, center"
local SIDES = { right = true, left = true, above = true, below = true }
local SIDE_NAMES = "right, left, above, below"
local ALIGNS = { center = true, start = true, ["end"] = true }
local ALIGN_NAMES = "center, start, end"
local OFFSET_MAX, ABSOLUTE_MAX = 4096, 8192

-- Elements a `near` intent can name: short name -> { description, the HUD property it reads }.
local ELEMENTS = {
    crosshair = { desc = "the HUD crosshair (inside the HUD canvas)", prop = "Crosshair" },
}
local ELEMENT_NAMES = "crosshair"

-- Story 19: regions of the open Journal, reached from Journal_C.MapWidget (V8.2.1 tree). kind "exact": a direct child
-- of the host canvas with stretched anchors (its slot gives the edges); "union": binder, edge by edge from the two page
-- papers; "measured": a widget inside box panels (prop, then GetParent ups times, of class cls when given), measured
-- with <Core>_RectIn after the first paint; "computed" (story 20, map only): computed from the live slots before the
-- first paint (P.mapRect), measured once painted (verify-once), measured throughout when it can't be computed.
local REGIONS = {
    cover = { kind = "exact", prop = "NN_BinderCover", path = "MapWidget.NN_BinderCover",
        desc = "the dark binder cover the pages sit on (NN_BinderCover); exact" },
    ["page-left"] = { kind = "exact", prop = "NN_LeftFieldPaper", path = "MapWidget.NN_LeftFieldPaper",
        desc = "the left page paper, with the map (NN_LeftFieldPaper); exact" },
    ["page-right"] = { kind = "exact", prop = "NN_RightFieldPaper", path = "MapWidget.NN_RightFieldPaper",
        desc = "the right page paper: match, tasks, ammo (NN_RightFieldPaper); exact" },
    binder = { kind = "union", path = "MapWidget.NN_LeftFieldPaper + NN_RightFieldPaper",
        desc = "both pages with the spine: the outer edges of the two page papers; exact" },
    map = { kind = "computed", prop = "MapUI", ups = 0, path = "MapWidget.MapUI",
        desc = "the map square (MapUI in NN_FieldMapPlane, 736x611 at scale 1; zoom and pan never move it); computed, verified once by measuring" },
    ["map-header"] = { kind = "measured", prop = "TextBlock_86", ups = 2, cls = "Border", path = "MapWidget.TextBlock_86 parent parent (Border)",
        desc = "the MAP / time / DAY bar above the map; measured" },
    match = { kind = "measured", prop = "StackBox_1", ups = 2, cls = "VerticalBox", path = "MapWidget.StackBox_1 parent parent (VerticalBox)",
        desc = "the MATCH block with the player list; measured" },
    tasks = { kind = "measured", prop = "GraphicsScroll", ups = 3, cls = "HorizontalBox", path = "MapWidget.GraphicsScroll parent parent parent (HorizontalBox)",
        desc = "the CLASSIFIED MATERIALS block (tasks); measured" },
    ammo = { kind = "measured", prop = "NN_AmmoCarbonBacking", ups = 0, path = "MapWidget.NN_AmmoCarbonBacking",
        desc = "the dark AMMO box (NN_AmmoCarbonBacking); measured" },
}
local REGION_NAMES = "ammo, binder, cover, map, map-header, match, page-left, page-right, tasks"
local JOURNAL_CORNER_REGION = "cover" -- a plain journal corner (no region) is a corner of the cover (0.6.0)

local KEYS = {
    corner = { host = true, corner = true, gap = true, offset = true, region = true, inset = true, screen = true },
    near = { host = true, near = true, side = true, align = true, gap = true, offset = true, screen = true },
    absolute = { host = true, absolute = true, screen = true },
}

local ALL_KEYS = { host = true, corner = true, near = true, absolute = true, gap = true, side = true, align = true, offset = true, panel = true,
    region = true, inset = true, list = true, row = true, fill = true, screen = true,
    container = true, after = true, before = true, index = true, at = true, -- core story 32
    area = true, tab = true } -- UI design system story 3
local ALL_KEY_NAMES = "absolute, after, align, area, at, before, container, corner, fill, gap, host, index, inset, list, near, offset, panel, region, row, screen, side, tab"
-- Core story 31: and the game screens (createServer).
local HOSTS = { hud = true, journal = true, menu = true, screen = true }
for k in pairs(C.GAME_SCREENS) do HOSTS[k] = true end
-- Story 21: the containers an intent can name (one of them, alone; fill only with row) and a row child's fill weight.
local CONTAINER_KEYS = { "panel", "list", "row" }
local FILL_MIN, FILL_MAX = 0.1, 16

P.DEFAULT = { host = "hud", corner = "top-right", gap = "normal", gapUnits = GAP.normal, offset = { x = 0, y = 0 } }

local function bad(fmt, ...) C.fail("%s.place: " .. fmt, C.UI, ...) end

local function finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end

local function number(v, what, max)
    if v == nil then return 0 end
    if type(v) ~= "number" then bad("%s must be a number, got %s", what, C.describe(v)) end
    if not finite(v) then bad("%s must be a finite number, got %s", what, C.describe(v)) end
    if v < -max or v > max then bad("%s %s is out of range (within +-%d canvas units)", what, C.describe(v), max) end
    return v + 0.0
end

local function sortedKeys(t)
    local ks = {}
    for k in pairs(t) do ks[#ks + 1] = tostring(k) end
    table.sort(ks)
    return table.concat(ks, ", ")
end

-- Story 14: the container element an intent names (story 21: a panel, a list or a row), or a clean error.
local function containerOf(key, ph)
    local art = C.ARTICLE[key]
    if type(ph) ~= "table" then bad("%s must be %s handle, got %s", key, art, C.describe(ph)) end
    local rid = C.removedHandle[ph]
    if rid then C.fail("%s.%s: handle '%s' was removed", C.UI, C.removedKind[ph] or key, rid) end
    local pel = C.handleOf[ph]
    if not pel then bad("%s is not %s handle (use the handle that %s.create returned)", key, art, key) end
    if pel.kind ~= key then bad("%s is %s ('%s'), not %s", key, C.ARTICLE[pel.kind], pel.id, art) end
    return pel
end

-- Story 21: the window record an intent's screen = <window handle> names, or a clean error.
local function windowOf(wh)
    local rec = type(wh) == "table" and C.windowOf[wh] or nil
    if not rec then bad("screen must be a window handle, got %s", C.describe(wh)) end
    return rec
end

-- Core story 32: a game container intent. container and anchors are widget names inside the open screen's tree (names,
-- never paths); exactly one position; index 1-based over the game's children only (1..INDEX_MAX here; past the live
-- container's end: the end, one WARN at attach).
local INSERT_KEYS = { host = true, container = true, after = true, before = true, index = true, at = true, tab = true }
local INSERT_KEY_NAMES = "after, at, before, container, host, index, tab"
local POSITIONS = { "after", "before", "index", "at" }
local NAME_MAX, INDEX_MAX = 64, 256
P.INSERT_INDEX_MAX = INDEX_MAX

local function widgetName(v, what)
    if type(v) ~= "string" then bad("%s must be a game widget's name (a string), got %s", what, C.describe(v)) end
    if v == "" then bad("%s must not be empty", what) end
    if #v > NAME_MAX then bad("%s is %d characters, at most %d", what, #v, NAME_MAX) end
    if not v:match("^[A-Za-z_][A-Za-z0-9_]*$") then
        bad("%s %s is not a widget name (letters, digits and _, not starting with a digit)", what, C.describe(v))
    end
    return v
end

local function validateInsert(intent)
    local got = {}
    for _, k in ipairs(POSITIONS) do if intent[k] ~= nil then got[#got + 1] = k end end
    if intent.container == nil then bad("%s %s container = <game widget name>", table.concat(got, " and "), #got == 1 and "needs" or "need") end
    for k in pairs(intent) do
        if not INSERT_KEYS[k] then bad("%s is not allowed with container (valid keys: %s)", k, INSERT_KEY_NAMES) end
    end
    local host = intent.host
    if host == nil then host = "hud" end
    if type(host) ~= "string" or not HOSTS[host] then bad("unknown host %s (valid: %s)", C.describe(host), C.HOST_NAMES) end
    if not C.gameScreen(host) then bad("container is not available on host '%s' (game screens only: %s)", host, C.GAME_SCREEN_NAMES) end
    local out = { host = host, container = widgetName(intent.container, "container") }
    if intent.tab ~= nil then out.tab = P._validTab(intent.tab) end -- UI design system story 3 (core 61)
    if #got ~= 1 then
        bad("container needs exactly one of after, before, index or at (got %s)", #got == 0 and "none" or table.concat(got, " and "))
    end
    local k = got[1]
    if k == "after" or k == "before" then
        out[k] = widgetName(intent[k], k)
    elseif k == "index" then
        local i = intent.index
        if type(i) ~= "number" or not finite(i) or i ~= math.floor(i) then bad("index must be a whole number from 1 to %d, got %s", INDEX_MAX, C.describe(i)) end
        if i < 1 or i > INDEX_MAX then bad("index %s is out of range (1 to %d)", C.describe(i), INDEX_MAX) end
        out.index = math.tointeger(i)
    else
        if intent.at ~= "end" then bad("unknown at %s (valid: end)", C.describe(intent.at)) end
        out.at = "end"
    end
    return out
end

-- Whether two normalized intents put an element at the same place in the same game container (story 32).
function P.sameInsert(a, b)
    return a.host == b.host and a.container == b.container and a.after == b.after and a.before == b.before
        and a.index == b.index and a.at == b.at and a.tab == b.tab
end

-- UI design system story 3 (CAP-2): a panel window's areas. { screen = <window>, area = "tabs" } puts an element (a tab
-- bar) in the card's top bar, centred; "banner" (a notice or a row) under the tab divider, at the card's inner width.
-- area goes with screen (and host = "screen") only; the window must be a panel (opened with a title).
local AREAS = { tabs = true, banner = true }
P.AREA_NAMES = "tabs, banner"
local function validateArea(intent)
    for _, k in ipairs({ "corner", "near", "absolute" }) do
        if intent[k] ~= nil then bad("area and %s are exclusive", k) end
    end
    for k in pairs(intent) do
        if k ~= "area" and k ~= "screen" and k ~= "host" then bad("%s is not allowed with area (valid keys: area, host, screen)", k) end
    end
    local a = intent.area
    if type(a) ~= "string" or not AREAS[a] then bad("area must be one of %s, got %s", P.AREA_NAMES, C.describe(a)) end
    if intent.host ~= nil and intent.host ~= "screen" then bad("area needs a panel window (place = { screen = <window>, area = '%s' }), got host %s", a, C.describe(intent.host)) end
    if intent.screen == nil then bad("area needs a panel window (place = { screen = <window>, area = '%s' })", a) end
    local rec = windowOf(intent.screen)
    if not rec.title then bad("area needs a panel window (window '%s' was opened without a title)", rec.id) end
    return { host = C.windowHost(rec.id), window = rec.id, area = a }
end
P._validateArea = validateArea

-- UI design system story 3 (core 61): place.tab, the tab of the container's game tab bar an element joins: a tab id
-- (1 to 32 bytes of letters, digits, _ . -; the bar's owner checks that it is one of its tabs). Raises.
P.TAB_MAX = 32
function P._validTab(v)
    if type(v) ~= "string" or #v < 1 or #v > P.TAB_MAX or not v:match("^[%w_.%-]+$") then
        bad("tab must be a tab id (1 to %d bytes of letters, digits, _ . -), got %s", P.TAB_MAX, C.describe(v))
    end
    return v
end

-- Validates an intent and returns a normalized copy (plain values only). Raises nucleus.ui.place: <problem>.
-- A container intent comes back as { panelEl = <the container element>, fill = <weight|nil> } (the caller checks the
-- container's limits and the nesting rules).
function P.validate(intent)
    if type(intent) ~= "table" then bad("intent must be a table, got %s", C.describe(intent)) end
    for k in pairs(intent) do
        if type(k) ~= "string" or not ALL_KEYS[k] then bad("unknown key %s in an intent (valid keys: %s)", C.describe(k), ALL_KEY_NAMES) end
    end
    if intent.fill ~= nil and intent.row == nil then bad("fill is allowed only with row") end
    for _, ck in ipairs(CONTAINER_KEYS) do
        if intent[ck] ~= nil then
            for k in pairs(intent) do
                if k ~= ck and not (ck == "row" and k == "fill") then
                    bad("%s is not allowed with %s (the %s arranges its children; valid keys: %s)", k, ck, ck, ck == "row" and "fill, row" or ck)
                end
            end
            local out = { panelEl = containerOf(ck, intent[ck]) }
            if ck == "row" and intent.fill ~= nil then
                local f = intent.fill
                if type(f) ~= "number" or not finite(f) or f < FILL_MIN or f > FILL_MAX then
                    bad("fill must be a number from 0.1 to 16, got %s", C.describe(f))
                end
                out.fill = f + 0.0
            end
            return out
        end
    end
    -- Core story 32: a game container, validated before the corner / near / absolute kinds.
    if intent.container ~= nil or intent.after ~= nil or intent.before ~= nil or intent.index ~= nil or intent.at ~= nil then
        return validateInsert(intent)
    end
    -- UI design system story 3: tab belongs to a game container; area to a panel window
    if intent.tab ~= nil then bad("tab needs a game host (place = { host = <game screen>, container = <name>, at = 'end', tab = <tab id> })") end
    if intent.area ~= nil then return validateArea(intent) end
    local kinds = {}
    if intent.corner ~= nil then kinds[#kinds + 1] = "corner" end
    if intent.near ~= nil then kinds[#kinds + 1] = "near" end
    if intent.absolute ~= nil then kinds[#kinds + 1] = "absolute" end
    if #kinds ~= 1 then
        bad("an intent needs exactly one of corner, near or absolute (got %s)", #kinds == 0 and "none" or table.concat(kinds, " and "))
    end
    local kind = kinds[1]
    for k in pairs(intent) do
        if not KEYS[kind][k] then bad("%s is not allowed with %s (valid keys: %s)", k, kind, sortedKeys(KEYS[kind])) end
    end
    local host = intent.host
    local win = nil
    if intent.screen ~= nil then
        if host ~= nil and host ~= "screen" then bad("screen is not allowed with host '%s' (a window is on host 'screen')", tostring(host)) end
        win = windowOf(intent.screen)
        host = "screen"
    end
    if host == nil then host = "hud" end
    if type(host) ~= "string" or not HOSTS[host] then bad("unknown host %s (valid: %s)", C.describe(host), C.HOST_NAMES) end
    if host == "screen" and not win then bad("host 'screen' needs screen = <window handle> (the handle that screen.open returned)") end
    if kind == "corner" and host ~= "journal" then
        if intent.region ~= nil then bad("region is not available on host '%s' (journal only)", host) end
        if intent.inset ~= nil then bad("inset is not available on host '%s' (journal only)", host) end
    end
    if kind == "near" and (host == "menu" or host == "screen" or C.gameScreen(host)) then bad("near is not available on host '%s' (corner or absolute)", host) end

    -- Story 21: each window is a host of its own ("screen#<id>"), so its corners stack apart from other windows'.
    local out = { host = win and C.windowHost(win.id) or host, window = win and win.id or nil }
    if kind ~= "absolute" then
        local gap = intent.gap
        if gap == nil then gap = "normal" end
        if type(gap) ~= "string" or not GAP[gap] then bad("unknown gap %s (valid: %s)", C.describe(gap), GAP_NAMES) end
        out.gap, out.gapUnits = gap, GAP[gap]
        local off = intent.offset
        if off == nil then
            out.offset = { x = 0, y = 0 }
        else
            if type(off) ~= "table" then bad("offset must be a table { x = <number>, y = <number> }, got %s", C.describe(off)) end
            for k in pairs(off) do
                if k ~= "x" and k ~= "y" then bad("unknown key %s in offset (valid keys: x, y)", C.describe(k)) end
            end
            out.offset = { x = number(off.x, "offset.x", OFFSET_MAX), y = number(off.y, "offset.y", OFFSET_MAX) }
        end
    end
    if kind == "corner" then
        local c = intent.corner
        if type(c) ~= "string" or not CORNERS[c] then bad("unknown corner %s (valid: %s)", C.describe(c), CORNER_NAMES) end
        out.corner = c
        -- Story 19: the region (journal only; a plain journal corner is the cover's) and the inset (default: the gap).
        out.inset, out.insetUnits = out.gap, out.gapUnits
        if host == "journal" then
            local r = intent.region
            if r == nil then r = JOURNAL_CORNER_REGION end
            if type(r) ~= "string" or not REGIONS[r] then bad("unknown region %s (valid: %s)", C.describe(r), REGION_NAMES) end
            out.region = r
            local ins = intent.inset
            if ins ~= nil then
                if type(ins) ~= "string" or not GAP[ins] then bad("unknown inset %s (valid: %s)", C.describe(ins), GAP_NAMES) end
                out.inset, out.insetUnits = ins, GAP[ins]
            end
        end
    elseif kind == "near" then
        local n = intent.near
        if host == "journal" then
            if type(n) ~= "string" or not REGIONS[n] then bad("unknown near region %s (valid: %s)", C.describe(n), REGION_NAMES) end
        elseif type(n) ~= "string" or not ELEMENTS[n] then bad("unknown near element %s (valid: %s)", C.describe(n), ELEMENT_NAMES) end
        local side, align = intent.side, intent.align
        if side == nil then side = "right" end
        if align == nil then align = "center" end
        if type(side) ~= "string" or not SIDES[side] then bad("unknown side %s (valid: %s)", C.describe(side), SIDE_NAMES) end
        if type(align) ~= "string" or not ALIGNS[align] then bad("unknown align %s (valid: %s)", C.describe(align), ALIGN_NAMES) end
        out.near, out.side, out.align = n, side, align
    else
        local a = intent.absolute
        if type(a) ~= "table" then bad("absolute must be a table { anchor = <anchor>, x = <number>, y = <number> }, got %s", C.describe(a)) end
        for k in pairs(a) do
            if k ~= "anchor" and k ~= "x" and k ~= "y" then bad("unknown key %s in absolute (valid keys: anchor, x, y)", C.describe(k)) end
        end
        local anchor = a.anchor
        if anchor == nil then anchor = "top-left" end
        if type(anchor) ~= "string" or not ANCHORS[anchor] then bad("unknown anchor %s (valid: %s)", C.describe(anchor), ANCHOR_NAMES) end
        out.absolute = { anchor = anchor, x = number(a.x, "absolute.x", ABSOLUTE_MAX), y = number(a.y, "absolute.y", ABSOLUTE_MAX) }
    end
    return out
end

-- ---- pure layout math (unit-tested without the game)

-- Corner stack: items = list of { gap = <units>, inset = <units|nil>, height = <canvas units>, offset = {x,y} } in
-- creation order, all visible and in one corner. The first item sits inset from both edges, each later one gap after
-- the previous; each item's cross-axis distance is its own inset (story 19; inset defaults to gap, which gives the
-- story 9 numbers). Returns, per item, the slot's anchors/alignment (one point) and position from that corner.
function P.stack(corner, items)
    local c = CORNERS[corner]
    local out, along = {}, 0
    for i, it in ipairs(items) do
        local inset = it.inset or it.gap
        along = along + (i == 1 and inset or it.gap)
        out[i] = { ax = c.ax, ay = c.ay, alx = c.ax, aly = c.ay,
            x = c.sx * inset + it.offset.x, y = c.sy * along + it.offset.y }
        along = along + it.height
    end
    return out
end

-- Near an element: rect = { l, t, r, b } of the element in its anchor's frame (slot position minus alignment * size).
-- Returns our slot's alignment and position in the same frame; the caller copies the element's anchors.
function P.near(rect, side, align, gap, offset)
    local alx, aly, x, y
    local cx, cy = (rect.l + rect.r) / 2, (rect.t + rect.b) / 2
    if side == "right" or side == "left" then
        if side == "right" then alx, x = 0, rect.r + gap else alx, x = 1, rect.l - gap end
        if align == "center" then aly, y = 0.5, cy elseif align == "start" then aly, y = 0, rect.t else aly, y = 1, rect.b end
    else
        if side == "below" then aly, y = 0, rect.b + gap else aly, y = 1, rect.t - gap end
        if align == "center" then alx, x = 0.5, cx elseif align == "start" then alx, x = 0, rect.l else alx, x = 1, rect.r end
    end
    return { alx = alx, aly = aly, x = x + offset.x, y = y + offset.y }
end

function P.absolute(a)
    local an = ANCHORS[a.anchor]
    return { ax = an[1], ay = an[2], alx = an[1], aly = an[2], x = a.x, y = a.y }
end

-- Story 19: a region rectangle is four edges, each { a = <anchor fraction>, o = <canvas units> }: the edge sits at
-- a * (canvas size) + o. Exact regions have the slot's anchors; measured ones have a = 0 and the measured position.
local ZERO = { x = 0, y = 0 }

-- A corner stack's slots inside region r: each item's anchor moves to the region's corner and its position by that
-- edge's offset. s = P.stack(corner, items).
function P.inRegion(corner, s, r)
    local c = CORNERS[corner]
    local ex = c.ax == 0 and r.l or r.r
    local ey = c.ay == 0 and r.t or r.b
    local out = {}
    for i, it in ipairs(s) do
        out[i] = { ax = ex.a, ay = ey.a, alx = it.alx, aly = it.aly, x = it.x + ex.o, y = it.y + ey.o }
    end
    return out
end

-- Near a region: P.near on the edges' anchors (zero gap and offset) gives the anchor point, P.near on their offsets
-- the position; both are linear in the edges, so the result is exact at any aspect. Returns the slot (alx, aly, x, y)
-- and its anchor point.
function P.nearRegion(r, side, align, gap, offset)
    local A = P.near({ l = r.l.a, t = r.t.a, r = r.r.a, b = r.b.a }, side, align, 0, ZERO)
    local O = P.near({ l = r.l.o, t = r.t.o, r = r.r.o, b = r.b.o }, side, align, gap, offset)
    return O, A.x, A.y
end

function P.rectKey(r)
    return string.format("%g,%g,%g,%g,%g,%g,%g,%g", r.l.a, r.l.o, r.t.a, r.t.o, r.r.a, r.r.o, r.b.a, r.b.o)
end

-- binder: per edge, the outer edge of the two page papers (left of page-left, right of page-right, the smaller top,
-- the larger bottom). Each edge comes from one paper and edges compare by anchor, then by offset: exact while the
-- papers share an edge's anchor or have zero offsets (V8.2.1: both); with different anchors and non-zero offsets the
-- anchor comparison can pick the inner edge at some aspects.
local function less(e, f) return e.a < f.a or (e.a == f.a and e.o < f.o) end
function P.union(L, R)
    return { l = L.l, r = R.r, t = less(R.t, L.t) and R.t or L.t, b = less(L.b, R.b) and R.b or L.b }
end

-- A measured rectangle is valid when every value is finite and it is more than 1 unit wide and tall.
function P.validRect(l, t, r, b)
    for _, v in ipairs({ l, t, r, b }) do if not finite(v) then return false end end
    return r - l > 1 and b - t > 1
end

-- Story 20: the map square computed before the first paint, from the live slots of the left page's layout and the
-- map box's shrink-only rule (one formula at every aspect). i = {
--   W, H        canvas size (canvas units)
--   an, off     HorizontalBox_1's stretched CanvasPanelSlot: an = { minX, minY, maxX, maxY }, off = { L, T, R, B }
--   p3, f3      VerticalBox_3's HorizontalBoxSlot padding { L, T, R, B } and fill value
--   p4, f4      the other HorizontalBox_1 child's padding and fill value
--   ph          the header's VerticalBoxSlot padding { T, B }; hdr the header's desired height
--   pm          the ScaleBox's VerticalBoxSlot padding { L, T, R, B }
--   w0, h0      the SizeBox's width and height overrides }
-- Returns the rect as edges (a = 0, absolute canvas units, like a measured one), or nil and why.
function P.mapRect(i)
    if type(i) ~= "table" then return nil, "no inputs" end
    -- dw, dh (V8.3.5): the desired size of the sheet Overlay the SizeBox sits in; absent when the SizeBox is the ScaleBox's child.
    local nums = { W = i.W, H = i.H, hdr = i.hdr, w0 = i.w0, h0 = i.h0, f3 = i.f3, f4 = i.f4 }
    if i.dw ~= nil or i.dh ~= nil then nums.dw, nums.dh = i.dw, i.dh end
    if i.fw ~= nil or i.fh ~= nil then nums.fw, nums.fh = i.fw, i.fh end
    for k, v in pairs(nums) do
        if not finite(v) then return nil, k .. " is not a finite number" end
        if v <= 0 then return nil, string.format("%s is %g (must be over 0)", k, v) end
    end
    local groups = { an = { "minX", "minY", "maxX", "maxY" }, off = { "L", "T", "R", "B" }, p3 = { "L", "T", "R", "B" },
        p4 = { "L", "T", "R", "B" }, ph = { "T", "B" }, pm = { "L", "T", "R", "B" } }
    for g, ks in pairs(groups) do
        if type(i[g]) ~= "table" then return nil, g .. " is missing" end
        for _, k in ipairs(ks) do
            if not finite(i[g][k]) then return nil, g .. "." .. k .. " is not a finite number" end
        end
    end
    local an, off, p3, p4, ph, pm = i.an, i.off, i.p3, i.p4, i.ph, i.pm
    local L = an.minX * i.W + off.L
    local T = an.minY * i.H + off.T
    local R = an.maxX * i.W - off.R
    local B = an.maxY * i.H - off.B
    local free = (R - L) - (p3.L + p3.R + p4.L + p4.R)
    local colW = free * i.f3 / (i.f3 + i.f4)
    local colL, colT, colB = L + p3.L, T + p3.T, B - p3.B
    local aL, aR = colL + pm.L, colL + colW - pm.R
    local aT, aB = colT + ph.T + i.hdr + ph.B + pm.T, colB - pm.B
    local aw, ah = aR - aL, aB - aT
    if not (aw > 0 and ah > 0) then return nil, string.format("no room for the map (%gx%g)", aw, ah) end
    local s = math.min(1, aw / (i.dw or i.w0), ah / (i.dh or i.h0))
    local cx, cy = (aL + aR) / 2, (aT + aB) / 2
    local hw, hh = (i.fw or i.w0) * s / 2, (i.fh or i.h0) * s / 2 -- Fill in the sheet: the plane is the Overlay's size less the padding
    return { l = { a = 0, o = cx - hw }, t = { a = 0, o = cy - hh }, r = { a = 0, o = cx + hw }, b = { a = 0, o = cy + hh } }, nil, s
end

-- V8.3.5 (story 13): the map sheet's outer rectangle, for panels placed near the map. r is the plane (the SizeBox, as
-- edges, a = 0); sheet = { L, T, R, B, pw, ph }: the SizeBox's padding in the sheet Overlay and the plane's size at
-- scale 1. The sheet's backing and shadow images reach the padding times the scale beyond the plane. Returns r itself
-- when there is no sheet (V8.3.4's direct link) or the numbers are unusable.
function P.mapOuter(r, sheet)
    if type(sheet) ~= "table" or type(r) ~= "table" then return r end
    for _, k in ipairs({ "L", "T", "R", "B", "pw", "ph" }) do
        if not finite(sheet[k]) then return r end
    end
    if sheet.pw <= 0 or sheet.ph <= 0 or sheet.L < 0 or sheet.T < 0 or sheet.R < 0 or sheet.B < 0 then return r end
    local sx, sy = (r.r.o - r.l.o) / sheet.pw, (r.b.o - r.t.o) / sheet.ph
    if not (finite(sx) and finite(sy) and sx > 0 and sy > 0) then return r end
    return { l = { a = r.l.a, o = r.l.o - sheet.L * sx }, t = { a = r.t.a, o = r.t.o - sheet.T * sy },
        r = { a = r.r.a, o = r.r.o + sheet.R * sx }, b = { a = r.b.a, o = r.b.o + sheet.B * sy } }
end

-- Core story 32: the wanted order of a game container. gameNames: the game's children's names, in order; items: the
-- elements in creation order, each { after = name } | { before = name } | { index = n } | { at = "end" }. Positions
-- count the game's children only: after / before a named child, before the game's n-th child, or the end. Several
-- items at one position keep their creation order. A missing anchor and an index past the end go to the end.
-- Returns order (a list of { game = i } and { item = k }), missing (item numbers whose anchor isn't a game child) and
-- pastEnd (item numbers whose index is past the game's last child).
function P.insertOrder(gameNames, items)
    local n = #gameNames
    local pos = {}
    for i, nm in ipairs(gameNames) do if pos[nm] == nil then pos[nm] = i end end
    local gaps, missing, pastEnd = {}, {}, {}
    for k, it in ipairs(items) do
        local g = n + 1 -- before game child g; n + 1 is the end
        if it.after ~= nil then
            if pos[it.after] then g = pos[it.after] + 1 else missing[#missing + 1] = k end
        elseif it.before ~= nil then
            if pos[it.before] then g = pos[it.before] else missing[#missing + 1] = k end
        elseif it.index ~= nil then
            if it.index <= n then g = it.index else pastEnd[#pastEnd + 1] = k end
        end
        local list = gaps[g]
        if not list then list = {}; gaps[g] = list end
        list[#list + 1] = k
    end
    local order = {}
    for g = 1, n + 1 do
        for _, k in ipairs(gaps[g] or {}) do order[#order + 1] = { item = k } end
        if g <= n then order[#order + 1] = { game = g } end
    end
    return order, missing, pastEnd
end

-- ---- reading regions (game thread). A context is one journal callback's view: the live Journal, the host canvas
-- (or nil: looked up on first use), and the regions read so far (each region is read at most once per context, so at
-- most once per tick). Nothing in it outlives the callback.
-- prepaint (story 20): the context of the Journal's Construct, before its first paint; measured regions read as not
-- painted yet without measuring.
function P.journalCtx(j, canvas, prepaint) return { j = j, canvas = canvas, rects = {}, why = {}, prepaint = prepaint == true } end

local function className(o)
    local ok, n = pcall(function() return o:GetClass():GetFName():ToString() end)
    return ok and n or nil
end

local function ctxMap(ctx)
    if ctx.mw == nil then
        local ok, m = pcall(C.prop, ctx.j, "MapWidget")
        ctx.mw = ok and C.valid(m) and m or false
    end
    return ctx.mw or nil
end

local function ctxCanvas(ctx)
    if not ctx.canvas then
        local mw = ctxMap(ctx)
        local ok, c = false, nil
        if mw then ok, c = pcall(function() return mw.WidgetTree.RootWidget end) end
        ctx.canvas = ok and C.valid(c) and c or false
    end
    return ctx.canvas or nil
end

local function missing(name, what)
    C.warnOnce("region:" .. name, "journal region '%s': %s (%s); its elements stay collapsed", name, what, REGIONS[name].path)
    return nil, "missing"
end

-- An exact region: its widget's CanvasPanelSlot, stretched on both axes; the edges from the live anchors and offsets.
local function exactRegion(ctx, name)
    local spec = REGIONS[name]
    local mw = ctxMap(ctx)
    if not mw then return nil, "no map page" end
    local okW, w = pcall(C.prop, mw, spec.prop)
    if not (okW and C.valid(w)) then return missing(name, "its widget is missing") end
    local okS, slot = pcall(C.prop, w, "Slot")
    if not (okS and slot ~= nil and className(slot) == "CanvasPanelSlot") then return missing(name, "its widget is not in a CanvasPanelSlot") end
    local okR, an, off = pcall(function() return slot:GetAnchors(), slot:GetOffsets() end)
    if not (okR and an and off) then return missing(name, "its slot could not be read") end
    local nx, ny, xx, xy = an.Minimum.X, an.Minimum.Y, an.Maximum.X, an.Maximum.Y
    local L, T, R, B = off.Left, off.Top, off.Right, off.Bottom
    for _, v in ipairs({ nx, ny, xx, xy, L, T, R, B }) do
        if not finite(v) then return missing(name, "its slot has a non-number anchor or offset") end
    end
    if nx == xx or ny == xy then return missing(name, "its slot is not stretched on both axes") end
    return { l = { a = nx, o = L }, t = { a = ny, o = T }, r = { a = xx, o = -R }, b = { a = xy, o = -B } }
end

-- Core's ModActor CDO, kept as a weak handle. A miss is remembered until the next Journal open, so a missing pak
-- never turns into a StaticFindObject miss (a full object scan) on every tick.
local CDO_PATH = "/Game/Mods/" .. C.NAME .. "/ModActor.Default__ModActor_C"
local cdoRef, cdoMissed = nil, false
local function cdoOf()
    if cdoRef then
        local okD, o = pcall(C.deref, cdoRef)
        if okD and o then return o end
        pcall(C.free, cdoRef)
        cdoRef = nil
    end
    if cdoMissed then return nil end
    local o = C.found(CDO_PATH)
    if not o then cdoMissed = true return nil end
    local okR, h = pcall(C.ref, o)
    if okR then cdoRef = h end
    return o
end

-- A measured region: its widget (prop, then GetParent ups times, of class cls), measured in the host canvas's units
-- with <Core>_RectIn. nil, "not painted yet" until the rectangle is valid.
local function measuredRegion(ctx, name)
    local spec = REGIONS[name]
    local mw = ctxMap(ctx)
    if not mw then return nil, "no map page" end
    local okW, w = pcall(C.prop, mw, spec.prop)
    if not (okW and C.valid(w)) then return missing(name, "its widget is missing") end
    for _ = 1, spec.ups do
        local okP, p = pcall(C.call0, w, "GetParent")
        if not (okP and C.valid(p)) then return missing(name, "its widget's parent is missing") end
        w = p
    end
    if spec.cls and className(w) ~= spec.cls then return missing(name, "found a " .. tostring(className(w)) .. ", not a " .. spec.cls) end
    return P._rectIn(ctx, w)
end

-- A widget's drawn rectangle in the host canvas's units (<Core>_RectIn), as edges; nil, "not painted yet" until it is
-- valid. A pre-paint context (story 20: inside the Journal's Construct) never measures: nothing is painted there, and
-- the ModActor lookup could miss.
function P._rectIn(ctx, w)
    if ctx.prepaint then return nil, "not painted yet" end
    local canvas = ctxCanvas(ctx)
    if not canvas then return nil, "no host canvas" end
    local cdo = cdoOf()
    if not cdo then
        C.warnOnce("region-cdo", "journal regions: %s's ModActor is not loaded; measured regions stay collapsed", C.NAME)
        return nil, "core's ModActor is not loaded"
    end
    local okM, tl, br = pcall(function()
        local fn = cdo[C.NAME .. "_RectIn"]
        return fn(cdo, canvas, w, { X = 0, Y = 0 }), fn(cdo, canvas, w, { X = 1, Y = 1 })
    end)
    if not okM then
        C.warnOnce("region-rectin", "journal regions: %s_RectIn failed (is %s's pak current?): %s", C.NAME, C.NAME, tostring(tl):match("^[^\n]*"))
        return nil, "measuring failed"
    end
    local okV, l, t, r, b = pcall(function() return tl.X, tl.Y, br.X, br.Y end)
    if not (okV and P.validRect(l, t, r, b)) then return nil, "not painted yet" end
    return { l = { a = 0, o = l }, t = { a = 0, o = t }, r = { a = 0, o = r }, b = { a = 0, o = b } }
end

-- Story 20: the computed map's inputs, read live from the chain MapWidget.MapUI -> SizeBox (NN_FieldMapPlane) ->
-- ScaleBox (NN_FieldMapViewport) -> VerticalBox (VerticalBox_3) -> HorizontalBox (HorizontalBox_1, stretched in the
-- host canvas), plus the map page canvas's size (canvasSize). Every link and the layout's shape are checked (Design Notes
-- of story 20); anything else returns nil and what was off. Never calls <Core>_RectIn, never a StaticFindObject miss.
local SIZE_AUTO, SIZE_FILL = 0, 1           -- ESlateSizeRule
local ALIGN_FILL, ALIGN_CENTER = 0, 2       -- EHorizontalAlignment / EVerticalAlignment
local STRETCH_TO_FIT, DOWN_ONLY = 2, 1      -- EStretch::ScaleToFit, EStretchDirection::DownOnly
local WLL_PATH = "/Script/UMG.Default__WidgetLayoutLibrary"

local function parentOf(w, cls)
    local okP, p = pcall(C.call0, w, "GetParent")
    if not (okP and C.valid(p)) then return nil, "the parent of a " .. tostring(className(w)) .. " is missing" end
    local n = className(p)
    if n ~= cls then return nil, string.format("found a %s where the chain needs a %s", tostring(n), cls) end
    return p
end
local function pad(m)
    return { L = tonumber(m.Left), T = tonumber(m.Top), R = tonumber(m.Right), B = tonumber(m.Bottom) }
end
-- A box slot in Fill size with Fill alignment both ways: its padding and fill value, or nil and why.
local function fillSlot(w, slotCls, what)
    local okS, s = pcall(C.prop, w, "Slot")
    if not (okS and s ~= nil and className(s) == slotCls) then return nil, what .. " is not in a " .. slotCls end
    local ok, rule, val, ha, va, p = pcall(function()
        local sz = s.Size
        return tonumber(sz.SizeRule), tonumber(sz.Value), tonumber(s.HorizontalAlignment), tonumber(s.VerticalAlignment), pad(s.Padding)
    end)
    if not ok then return nil, what .. "'s slot could not be read" end
    if rule ~= SIZE_FILL then return nil, string.format("%s's size rule is %s, not Fill", what, tostring(rule)) end
    if ha ~= ALIGN_FILL or va ~= ALIGN_FILL then return nil, string.format("%s's alignment is %s/%s, not Fill", what, tostring(ha), tostring(va)) end
    return p, val
end

-- The map page canvas's size (story 20): the viewport's size over its scale, reduced by every slot between the
-- Journal's root widget and the MapWidget, read live (V8.2.1: WidgetSwitcher_0's stretched CanvasPanelSlot, offsets
-- about 6.1 x 2.0 units, and the switcher's own slot). The MapWidget's root canvas fills the MapWidget. A stretched
-- CanvasPanelSlot takes its anchor span minus its offsets; a WidgetSwitcherSlot or OverlaySlot with Fill alignment its
-- padding; any other slot, a non-stretched one or a chain that doesn't end at the Journal's root is not computable.
local MAX_FRAMES = 8
local function canvasSize(ctx, mw)
    local okR, root = pcall(function() return ctx.j.WidgetTree.RootWidget end)
    if not (okR and C.valid(root)) then return nil, nil, "the Journal has no root widget" end
    local rootAddr = root:GetAddress()
    local frames, w = {}, mw
    while w:GetAddress() ~= rootAddr do
        if #frames >= MAX_FRAMES then return nil, nil, "the MapWidget is more than " .. MAX_FRAMES .. " widgets below the Journal's root" end
        local okS, s = pcall(C.prop, w, "Slot")
        local cls = okS and s ~= nil and className(s) or nil
        local f
        if cls == "CanvasPanelSlot" then
            local okA, an, off = pcall(function() return s:GetAnchors(), s:GetOffsets() end)
            if not (okA and an and off) then return nil, nil, "a " .. tostring(className(w)) .. "'s CanvasPanelSlot could not be read" end
            f = { kind = "canvas", ax = an.Maximum.X - an.Minimum.X, ay = an.Maximum.Y - an.Minimum.Y,
                dx = off.Left + off.Right, dy = off.Top + off.Bottom }
            if not (finite(f.ax) and finite(f.ay) and f.ax > 0 and f.ay > 0) then
                return nil, nil, "a " .. tostring(className(w)) .. " between the Journal's root and the map page is not stretched on both axes"
            end
        elseif cls == "WidgetSwitcherSlot" or cls == "OverlaySlot" then
            local okP, ha, va, p = pcall(function() return tonumber(s.HorizontalAlignment), tonumber(s.VerticalAlignment), pad(s.Padding) end)
            if not okP then return nil, nil, "a " .. cls .. " could not be read" end
            if ha ~= ALIGN_FILL or va ~= ALIGN_FILL then return nil, nil, string.format("a %s's alignment is %s/%s, not Fill", cls, tostring(ha), tostring(va)) end
            f = { kind = "pad", ax = 1, ay = 1, dx = p.L + p.R, dy = p.T + p.B }
        else
            return nil, nil, "a " .. tostring(className(w)) .. " between the Journal's root and the map page is in a " .. tostring(cls) .. ", not a stretched slot"
        end
        frames[#frames + 1] = f
        local okP, p = pcall(C.call0, w, "GetParent")
        if not (okP and C.valid(p)) then return nil, nil, "the map page's chain doesn't reach the Journal's root widget" end
        w = p
    end
    local wll = C.found(WLL_PATH)
    if not wll then return nil, nil, "WidgetLayoutLibrary not found" end
    local okW, vs, sc = pcall(function() return wll:GetViewportSize(ctx.j), wll:GetViewportScale(ctx.j) end)
    if not (okW and vs) then return nil, nil, "the viewport size could not be read" end
    sc = tonumber(sc)
    if not finite(sc) or sc <= 0 then return nil, nil, "the viewport scale is " .. tostring(sc) end
    local W, H = tonumber(vs.X) / sc, tonumber(vs.Y) / sc
    for k = #frames, 1, -1 do -- from the Journal's root down to the MapWidget
        local f = frames[k]
        W, H = f.ax * W - f.dx, f.ay * H - f.dy
    end
    if not (finite(W) and finite(H)) then return nil, nil, "the canvas size is not finite" end
    return W, H
end

-- The sheet's padding and plane size of the last full read of the map's inputs (false: no sheet); see P.mapOuter.
local mapSheet = false

local function readMapInputs(ctx)
    local mw = ctxMap(ctx)
    if not mw then return nil, "no map page" end
    local okU, mu = pcall(C.prop, mw, "MapUI")
    if not (okU and C.valid(mu)) then return nil, "MapWidget.MapUI is missing" end
    local sb, why = parentOf(mu, "SizeBox")
    if not sb then return nil, why end
    -- V8.3.5: the SizeBox sits in the NN_FieldMapSheet Overlay, which is the ScaleBox's child.
    local sheet
    local okPS, psb = pcall(C.call0, sb, "GetParent")
    if okPS and C.valid(psb) and className(psb) == "Overlay" then sheet = psb end
    local sc; sc, why = parentOf(sheet or sb, "ScaleBox")
    if not sc then return nil, why end
    local vb; vb, why = parentOf(sc, "VerticalBox")
    if not vb then return nil, why end
    local hb; hb, why = parentOf(vb, "HorizontalBox")
    if not hb then return nil, why end
    local i = {}
    -- HorizontalBox_1: stretched on both axes in a CanvasPanelSlot; two children, VerticalBox_3 first.
    local okS, hs = pcall(C.prop, hb, "Slot")
    if not (okS and hs ~= nil and className(hs) == "CanvasPanelSlot") then return nil, "the HorizontalBox is not in a CanvasPanelSlot" end
    local okR, an, off = pcall(function() return hs:GetAnchors(), hs:GetOffsets() end)
    if not (okR and an and off) then return nil, "the HorizontalBox's slot could not be read" end
    i.an = { minX = an.Minimum.X, minY = an.Minimum.Y, maxX = an.Maximum.X, maxY = an.Maximum.Y }
    i.off = { L = off.Left, T = off.Top, R = off.Right, B = off.Bottom }
    if i.an.minX == i.an.maxX or i.an.minY == i.an.maxY then return nil, "the HorizontalBox is not stretched on both axes" end
    local okC, n, c0, c1 = pcall(function() return hb:GetChildrenCount(), hb:GetChildAt(0), hb:GetChildAt(1) end)
    if not (okC and n == 2 and C.valid(c0) and C.valid(c1)) then return nil, "the HorizontalBox has " .. tostring(n) .. " children, not 2" end
    if c0:GetAddress() ~= vb:GetAddress() then return nil, "the map's VerticalBox is not the HorizontalBox's first child" end
    i.p3, i.f3 = fillSlot(vb, "HorizontalBoxSlot", "the map's column")
    if not i.p3 then return nil, i.f3 end
    i.p4, i.f4 = fillSlot(c1, "HorizontalBoxSlot", "the right column")
    if not i.p4 then return nil, i.f4 end
    -- VerticalBox_3: the header (Auto) then the ScaleBox (Fill).
    local okV, vn, h0w, h1w = pcall(function() return vb:GetChildrenCount(), vb:GetChildAt(0), vb:GetChildAt(1) end)
    if not (okV and vn == 2 and C.valid(h0w) and C.valid(h1w)) then return nil, "the map's VerticalBox has " .. tostring(vn) .. " children, not 2" end
    if h1w:GetAddress() ~= sc:GetAddress() then return nil, "the ScaleBox is not the VerticalBox's second child" end
    local okH, hsl = pcall(C.prop, h0w, "Slot")
    if not (okH and hsl ~= nil and className(hsl) == "VerticalBoxSlot") then return nil, "the header is not in a VerticalBoxSlot" end
    local okHR, hrule, hp = pcall(function() return tonumber(hsl.Size.SizeRule), pad(hsl.Padding) end)
    if not okHR then return nil, "the header's slot could not be read" end
    if hrule ~= SIZE_AUTO then return nil, string.format("the header's size rule is %s, not Auto", tostring(hrule)) end
    i.ph = { T = hp.T, B = hp.B }
    local pm, why2 = fillSlot(sc, "VerticalBoxSlot", "the ScaleBox")
    if not pm then return nil, why2 end
    i.pm = pm
    -- ScaleBox: ScaleToFit, DownOnly; its SizeBox centred, with both overrides set.
    local okB, st, dir = pcall(function() return tonumber(sc.Stretch), tonumber(sc.StretchDirection) end)
    if not (okB and st == STRETCH_TO_FIT and dir == DOWN_ONLY) then
        return nil, string.format("the ScaleBox is stretch %s direction %s, not ScaleToFit/DownOnly", tostring(st), tostring(dir))
    end
    local okSS, ss = pcall(C.prop, sheet or sb, "Slot")
    if not (okSS and ss ~= nil and className(ss) == "ScaleBoxSlot") then return nil, "the " .. (sheet and "sheet Overlay" or "SizeBox") .. " is not in a ScaleBoxSlot" end
    local okA, ha, va = pcall(function() return tonumber(ss.HorizontalAlignment), tonumber(ss.VerticalAlignment) end)
    if not (okA and ha == ALIGN_CENTER and va == ALIGN_CENTER) then return nil, string.format("the SizeBox is aligned %s/%s, not centred", tostring(ha), tostring(va)) end
    local okO, ow, oh, w0, h0 = pcall(function() return sb.bOverride_WidthOverride, sb.bOverride_HeightOverride, sb.WidthOverride, sb.HeightOverride end)
    if not (okO and ow == true and oh == true) then return nil, "the SizeBox's width and height overrides are not both set" end
    i.w0, i.h0 = tonumber(w0), tonumber(h0)
    local sheetPad
    if sheet then
        -- The Overlay's desired size is what the ScaleBox fits; the SizeBox, centred in it, keeps its own size, or fills it.
        local okOS, os = pcall(C.prop, sb, "Slot")
        if not (okOS and os ~= nil and className(os) == "OverlaySlot") then return nil, "the SizeBox is not in an OverlaySlot" end
        local okOA, oha, ova, op = pcall(function() return tonumber(os.HorizontalAlignment), tonumber(os.VerticalAlignment), pad(os.Padding) end)
        if not (okOA and ((oha == ALIGN_CENTER and ova == ALIGN_CENTER) or (oha == ALIGN_FILL and ova == ALIGN_FILL))) then
            return nil, string.format("the SizeBox is aligned %s/%s in the sheet Overlay, not centred or Fill", tostring(oha), tostring(ova))
        end
        sheetPad = op
        i.fill = oha == ALIGN_FILL -- in Fill, the plane is the Overlay's size less the SizeBox's padding (V8.3.5: 772x645 less 18/17 each side = 736x611)
        if not (finite(op.L) and finite(op.R) and finite(op.T) and finite(op.B)) then return nil, "the SizeBox's padding in the sheet Overlay is not a number" end
        if op.L ~= op.R or op.T ~= op.B then return nil, "the SizeBox's padding in the sheet Overlay is not symmetric" end
        local okOD, dw, dh = pcall(function() sheet:ForceLayoutPrepass() local d = sheet:GetDesiredSize() return d.X, d.Y end)
        if not okOD then return nil, "the sheet Overlay's desired size could not be read" end
        i.dw, i.dh = tonumber(dw), tonumber(dh)
        if not (finite(i.dw) and finite(i.dh)) then return nil, "the sheet Overlay's desired size is not a number" end
        if i.fill then i.fw, i.fh = i.dw - op.L - op.R, i.dh - op.T - op.B end
    end
    -- The header's height: a layout prepass, then its desired size.
    local okD, hdr = pcall(function() h0w:ForceLayoutPrepass() return h0w:GetDesiredSize().Y end)
    if not okD then return nil, "the header's height could not be read" end
    i.hdr = tonumber(hdr)
    -- The canvas size: the map page canvas's own frame (below).
    local W, H, whyC = canvasSize(ctx, mw)
    if not W then return nil, whyC end
    i.W, i.H = W, H
    mapSheet = sheetPad and { L = sheetPad.L, T = sheetPad.T, R = sheetPad.R, B = sheetPad.B, pw = i.fw or i.w0, ph = i.fh or i.h0 } or false
    return i
end

-- The computed map rect (edges) for this context, or nil and why. ctx.mapInputs keeps the inputs (the probe's line).
local function computedMap(ctx)
    local i, why = readMapInputs(ctx)
    ctx.mapInputs = i
    if not i then return nil, why end
    return P.mapRect(i)
end
P._computedMap = computedMap

-- Per open: which measured regions have been valid (re-read every tick until then), and the journal tick counter.
local regionOk = {}
local jtickNo = 0
-- Story 20, per open: how the map region is read. "computed" until the drawn rect was valid and equal on two
-- consecutive journal ticks (mapLastDrawn: the previous tick's drawn key), then "measured" (the drawn rect, story 19's
-- cadence); "measured" at once when it can't be computed.
local mapMode, mapLastDrawn = "computed", nil

local function rectStr(r)
    return string.format("(%.1f,%.1f)-(%.1f,%.1f)", r.l.o, r.t.o, r.r.o, r.b.o)
end
P._rectStr = rectStr

local function readRegion(ctx, name)
    local kind = REGIONS[name].kind
    if kind == "exact" then return exactRegion(ctx, name) end
    if kind == "union" then
        local L, wl = P.region("page-left", ctx)
        if not L then return nil, wl end
        local R, wr = P.region("page-right", ctx)
        if not R then return nil, wr end
        return P.union(L, R)
    end
    if kind == "computed" and mapMode == "computed" then
        local okC, r, why = pcall(computedMap, ctx)
        if not okC then r, why = nil, tostring(r):match("^[^\n]*") end -- a raise is not computable either
        if r then return r end
        C.warnOnce("region-compute:" .. name, "journal region '%s' can't be computed (%s); it is measured instead (collapsed until painted)", name, tostring(why))
        mapMode = "measured"
    end
    local r, why = measuredRegion(ctx, name)
    regionOk[name] = r ~= nil or nil
    return r, why
end

-- Story 20: the computed map checked once against the drawn one. Called on every journal tick while the map is still
-- computed and an element uses it: once the drawn rect is valid and equal on two consecutive ticks, it becomes the
-- region (one WARN per Lua state when an edge differs by more than 1 unit) and this context's cached rect is replaced,
-- so the tick re-places what it moves.
local function verifyMap(ctx)
    if mapMode ~= "computed" or ctx.prepaint then return end
    local comp = P.region("map", ctx)
    if mapMode ~= "computed" then return end -- it just turned out not computable
    local okD, drawn = pcall(measuredRegion, ctx, "map")
    if not (okD and drawn) then mapLastDrawn = nil return end
    local key = P.rectKey(drawn)
    if key ~= mapLastDrawn then mapLastDrawn = key return end
    mapMode = "measured"
    regionOk.map = true
    if comp then
        local off = math.max(math.abs(comp.l.o - drawn.l.o), math.abs(comp.t.o - drawn.t.o), math.abs(comp.r.o - drawn.r.o), math.abs(comp.b.o - drawn.b.o))
        if off > 1 then
            C.warnOnce("region-verify:map", "journal region 'map' computed %s but drawn %s (%.1f units apart); following the drawn rect", rectStr(comp), rectStr(drawn), off)
        end
    end
    ctx.rects.map, ctx.why.map = drawn, nil
end

-- The region's rectangle in this context, or nil and why. Read once per context; never raises.
function P.region(name, ctx)
    if not ctx then return nil, "no Journal" end
    local got = ctx.rects[name]
    if got == nil then
        local t = C.pt()
        local ok, r, why = pcall(readRegion, ctx, name)
        C.pa("place.region", t)
        if not ok then
            C.warnOnce("region-fail:" .. name, "journal region '%s' could not be read: %s", name, tostring(r):match("^[^\n]*"))
            r, why = nil, "failed"
        end
        got = r or false
        ctx.rects[name], ctx.why[name] = got, why
    end
    return got or nil, ctx.why[name]
end

-- ---- applying to widgets (game thread; called by text.lua)

local function setSlot(el, w, s, ax, ay)
    local key = string.format("%g,%g,%g,%g,%g,%g", ax, ay, s.alx, s.aly, s.x, s.y)
    if el.slotKey == key then return end
    local t = C.pt()
    local slot = w.Slot
    C.count(); slot:SetAutoSize(true)
    C.count(); slot:SetAnchors({ Minimum = { X = ax, Y = ay }, Maximum = { X = ax, Y = ay } })
    C.count(); slot:SetAlignment({ X = s.alx, Y = s.aly })
    C.count(); slot:SetPosition({ X = s.x, Y = s.y })
    el.slotKey = key
    C.pa("place.slot", t)
end

-- The near element's rectangle in its anchor's frame, and its anchors; nil when it is absent or not drawn.
local function nearTarget(hud, name)
    local spec = ELEMENTS[name]
    local target = hud[spec.prop]
    if not C.valid(target) then return nil, "absent" end
    local vis = tonumber(target:GetVisibility()) or 0
    if not C.drawn(vis) then return nil, "collapsed" end
    if name == "crosshair" then
        local okH, hiding = pcall(function() return hud.HidingCrosshair end)
        if okH and hiding == true then return nil, "hidden by the game" end
    end
    local slot = target.Slot
    local an, al, pos = slot:GetAnchors(), slot:GetAlignment(), slot:GetPosition()
    local size
    local okA, auto = pcall(function() return slot:GetAutoSize() end)
    if okA and auto then size = target:GetDesiredSize() else size = slot:GetSize() end
    local l, t = pos.X - al.X * size.X, pos.Y - al.Y * size.Y
    return { l = l, t = t, r = l + size.X, b = t + size.Y,
        ax = an.Minimum.X, ay = an.Minimum.Y, stretched = an.Minimum.X ~= an.Maximum.X or an.Minimum.Y ~= an.Maximum.Y }
end

-- The visibility an element's widget should have: hidden by setVisible, or collapsed because its near element is
-- absent; otherwise SelfHitTestInvisible (shown, and never hit-tested, so its tag tooltip never shows).
function P.wantedVisibility(el)
    if not el.visible or el.nearAbsent then return C.VIS.Collapsed end
    -- Story 21: a host that is hidden now (the menu under Create Server) collapses its elements, so a transparent
    -- button can't take a click; a container's children go with it.
    if not el.panel and C.hostHidden[el.place.host] then return C.VIS.Collapsed end
    return C.VIS.SelfHitTestInvisible
end

function P.applyVisibility(el, w)
    local want = P.wantedVisibility(el)
    if el.appliedVis == want then return end
    local t = C.pt()
    C.count(); w:SetVisibility(want)
    el.appliedVis = want
    C.pa("place.vis", t)
end

-- Places one near or absolute element (corner elements go through restack). ctx: the journal context (journal only).
local function placeSingle(el, w, hud, ctx)
    local pl = el.place
    if pl.absolute then
        local s = P.absolute(pl.absolute)
        setSlot(el, w, s, s.ax, s.ay)
        el.nearAbsent = false
    elseif pl.near and pl.host == "journal" then
        local r, why = P.region(pl.near, ctx)
        el.nearAbsent = r == nil
        el.nearWhy = why
        if r then
            -- V8.3.5: a panel near the map clears the paper sheet, not just the plane (story 13); the key stays the plane's
            local target = pl.near == "map" and P.mapOuter(r, mapSheet) or r
            local s, ax, ay = P.nearRegion(target, pl.side, pl.align, pl.gapUnits, pl.offset)
            setSlot(el, w, s, ax, ay)
            el.nearRect = P.rectKey(r)
        else
            el.nearRect = nil
        end
    elseif pl.near then
        local r, why = nearTarget(hud, pl.near)
        if r and r.stretched then
            r, why = nil, "stretched anchors (not supported)"
            C.warnOnce("near-stretch:" .. pl.near, "place '%s': %s has stretched anchors; near placement needs point anchors, so the element stays collapsed", el.id, pl.near)
        end
        el.nearAbsent = r == nil
        el.nearWhy = why
        if r then
            local s = P.near(r, pl.side, pl.align, pl.gapUnits, pl.offset)
            setSlot(el, w, s, r.ax, r.ay)
            el.nearRect = string.format("%g,%g,%g,%g,%g,%g", r.l, r.t, r.r, r.b, r.ax, r.ay)
        else
            el.nearRect = nil
        end
    end
    P.applyVisibility(el, w)
end

-- Height of a live widget for stacking (desired size after a layout prepass when asked).
local function heightOf(w, prepass)
    local t = C.pt()
    if prepass then pcall(function() C.count(); w:ForceLayoutPrepass() end) end
    C.pa("place.prepass", t)
    t = C.pt()
    local ds = w:GetDesiredSize()
    C.pa("place.measure", t)
    return tonumber(ds.Y) or 0
end

-- The key of a corner stack: (region, corner); the host is the settle table's. Interned, so ticks allocate nothing.
local SKEYS = {}
local function skeyOf(corner, region)
    local byR = SKEYS[region or ""]
    if not byR then byR = {}; SKEYS[region or ""] = byR end
    local k = byR[corner]
    if not k then k = (region or "") .. "|" .. corner; byR[corner] = k end
    return k
end
P.skeyOf = skeyOf
local stackRect = {} -- journal stack key -> the region rectangle key it was last placed in (measured regions)

-- Re-stacks one corner of this mod on one host (story 19: of one region, on the journal). live(el) -> widget or nil
-- (text.lua: live in that host's canvas). ctx: the journal context (journal only). When the region isn't available
-- (missing, or a measured one not painted yet), the stack's elements are collapsed.
function P.restack(host, corner, live, prepass, region, ctx)
    local items, ws, els = {}, {}, {}
    local r, why = nil, nil
    if region then r, why = P.region(region, ctx) end
    local absent = region ~= nil and r == nil
    for _, el in ipairs(C.order) do
        if not el.removed and el.place.corner == corner and el.place.host == host and el.place.region == region then
            local w = live(el)
            if w then
                el.nearAbsent, el.nearWhy = absent, why
                P.applyVisibility(el, w)
                if el.visible and not absent then
                    items[#items + 1] = { gap = el.place.gapUnits, inset = el.place.insetUnits, offset = el.place.offset, height = 0 }
                    ws[#ws + 1], els[#els + 1] = w, el
                end
            end
        end
    end
    if region then stackRect[skeyOf(corner, region)] = r and P.rectKey(r) or nil end
    if absent then return end
    -- Only elements with a successor are measured: the last one's height moves nothing.
    for i = 1, #items do
        if i < #items then
            items[i].height = heightOf(ws[i], prepass)
            els[i].stackHeight = items[i].height
        else
            els[i].stackHeight = nil
        end
    end
    local out = P.stack(corner, items)
    if r then out = P.inRegion(corner, out, r) end
    for i, s in ipairs(out) do setSlot(els[i], ws[i], s, s.ax, s.ay) end
    P.settle(host, corner, region) -- Slate may measure later than this: re-check the heights for a few ticks
end

-- Places an element whose widget is live now. Corner elements re-stack their whole corner (on their host, in their
-- region). hostObj is the live HUD or Journal (near elements read the HUD's named elements from it); ctx the journal
-- context (journal only).
function P.apply(el, w, hostObj, live, prepass, ctx)
    if el.place.corner then
        el.nearAbsent = false
        P.restack(el.place.host, el.place.corner, live, prepass, el.place.region, ctx)
    else
        placeSingle(el, w, hostObj, ctx)
    end
end

-- Per tick (text.lua). Steady state must cost next to nothing (story 7: a tick under 0.5 ms), so:
-- * near elements: every tick only whether their element is drawn (three reads; story 9 re-checks presence every
--   tick); its rectangle is re-read every NEAR_RECT_TICKS ticks, or at once when it comes back;
-- * corner stacks: heights are re-measured only for SETTLE_TICKS ticks after the corner was stacked (an attach, a
--   HUD shown, a set or setStyle), which is when Slate's measure arrives. Text changes go through set/setStyle,
--   which re-stack on their own; nothing else changes an element's height;
-- * journal regions (story 19): a measured region is re-read every journal tick until it is valid, then every
--   REGION_TICKS journal ticks (a window resize); its elements are re-placed only when its rectangle changed. Exact
--   regions are anchors: nothing to follow.
local NEAR_RECT_TICKS = 4
local REGION_TICKS = 4
local SETTLE_TICKS = 4
-- host -> stack key (region|corner) -> ticks left to re-measure. Story 21: one table per host met (menu, each window).
local settle = setmetatable({ hud = {}, journal = {} }, { __index = function(t, k)
    if type(k) ~= "string" then return nil end
    local v = {}
    rawset(t, k, v)
    return v
end })
local tickNo = 0

-- Marks one stack of a host (corner and region), or every stack of the host (corner nil), for re-measuring on the
-- next SETTLE_TICKS ticks.
function P.settle(host, corner, region)
    local s = settle[host]
    if not s then return end
    if corner then s[skeyOf(corner, region)] = SETTLE_TICKS return end
    if host == "hud" then
        for c in pairs(CORNERS) do s[skeyOf(c, nil)] = SETTLE_TICKS end
        return
    end
    for _, el in ipairs(C.order) do
        if not el.removed and el.place.host == host and el.place.corner then s[skeyOf(el.place.corner, el.place.region)] = SETTLE_TICKS end
    end
end

-- Story 19: a new Journal (or none): measured regions are unknown again (zero until its first paint), the journal
-- tick counter restarts, and a missing ModActor is looked for again.
function P.journalReset()
    for k in pairs(regionOk) do regionOk[k] = nil end
    for k in pairs(stackRect) do stackRect[k] = nil end
    jtickNo = 0
    cdoMissed = false
    mapMode, mapLastDrawn = "computed", nil -- story 20: computed again until verified on the new Journal
    mapSheet = false
end

local function nearDrawn(hud, name)
    local target = hud[ELEMENTS[name].prop]
    if not C.valid(target) then return false end
    if not C.drawn(tonumber(target:GetVisibility()) or 0) then return false end
    if name == "crosshair" then
        local okH, hiding = pcall(function() return hud.HidingCrosshair end)
        if okH and hiding == true then return false end
    end
    return true
end

-- Regions read on journal ticks: measured ones, and the computed map (re-read every tick until verified, then measured).
local function isMeasured(name)
    local spec = name ~= nil and REGIONS[name] or nil
    return spec ~= nil and (spec.kind == "measured" or spec.kind == "computed")
end

-- Journal regions on one journal tick: re-reads the measured regions that are due (each at most once: ctx caches) and
-- re-places what a changed rectangle moves. Story 20: first, the computed map's one check against the drawn rect.
local function regionTick(j, live, ctx)
    jtickNo = jtickNo + 1
    local due = jtickNo % REGION_TICKS == 0
    local restacks = nil -- stack key -> an element of that stack
    if mapMode == "computed" then
        for _, el in ipairs(C.order) do
            if not el.removed and el.place.host == "journal" and (el.place.near == "map" or el.place.region == "map") then
                verifyMap(ctx)
                break
            end
        end
    end
    for _, el in ipairs(C.order) do
        if not el.removed and el.place.host == "journal" then
            local pl = el.place
            local name = pl.near or pl.region
            -- due, not valid yet, or already read this tick (an earlier element of this tick may just have made it valid)
            if isMeasured(name) and (due or not regionOk[name] or ctx.rects[name] ~= nil) then
                local r = P.region(name, ctx)
                local key = r and P.rectKey(r) or nil
                if pl.near then
                    local w = live(el)
                    if w and (key ~= el.nearRect or (key == nil) ~= (el.nearAbsent == true)) then
                        local ok, err = pcall(placeSingle, el, w, j, ctx)
                        if not ok then C.warnOnce("place:" .. el.id, "place '%s' failed: %s", el.id, tostring(err):match("^[^\n]*")) end
                    end
                elseif pl.corner then
                    local k = skeyOf(pl.corner, pl.region)
                    if key ~= stackRect[k] and live(el) then restacks = restacks or {}; restacks[k] = el end
                end
            end
        end
    end
    if not restacks then return end
    for k, el in pairs(restacks) do
        local ok, err = pcall(P.restack, "journal", el.place.corner, live, true, el.place.region, ctx)
        if not ok then C.warnOnce("stack:journal" .. k, "stacking journal %s failed: %s", k, tostring(err):match("^[^\n]*")) end
    end
end

-- One host's per-tick work: host is "hud" or "journal", hostObj the live HUD or Journal. ctx (journal only, optional):
-- the journal context; made here when not given (its canvas is looked up only when a measured region is read).
function P.tick(host, hostObj, live, ctx)
    if host == "hud" then tickNo = tickNo + 1
    elseif host == "journal" then
        ctx = ctx or P.journalCtx(hostObj, nil)
        regionTick(hostObj, live, ctx)
    end
    local hs = settle[host]
    local stacks = nil -- stack key -> list of { el, w } (visible, live), only for stacks still settling; made on demand
    for _, el in ipairs(C.order) do
        if not el.removed and el.place.host == host then
            local pl = el.place
            if pl.near and host == "hud" then
                local w = live(el)
                if w then
                    local t = C.pt()
                    local okD, drawn = pcall(nearDrawn, hostObj, pl.near)
                    drawn = okD and drawn
                    C.pa("place.nearCheck", t)
                    local wasAbsent = el.nearAbsent == true
                    if drawn == wasAbsent or (drawn and tickNo % NEAR_RECT_TICKS == 0) then
                        t = C.pt()
                        local okR, r = pcall(nearTarget, hostObj, pl.near)
                        local key = okR and r and not r.stretched and string.format("%g,%g,%g,%g,%g,%g", r.l, r.t, r.r, r.b, r.ax, r.ay) or nil
                        if (key == nil) ~= wasAbsent or key ~= el.nearRect then placeSingle(el, w, hostObj) end
                        C.pa("place.nearRect", t)
                    end
                end
            elseif pl.corner and el.visible and not el.nearAbsent then
                local k = skeyOf(pl.corner, pl.region)
                if (hs[k] or 0) > 0 then
                    local w = live(el)
                    if w then
                        stacks = stacks or {}
                        local list = stacks[k] or {}
                        stacks[k] = list
                        list[#list + 1] = { el = el, w = w }
                    end
                end
            end
        end
    end
    for k, n in pairs(hs) do hs[k] = n > 1 and n - 1 or nil end
    -- Only a stack holding two or more elements can be pushed around by a height change.
    if not stacks then return end
    for _, list in pairs(stacks) do
        if #list >= 2 then
            local dirty = false
            for i = 1, #list - 1 do
                if heightOf(list[i].w, false) ~= list[i].el.stackHeight then dirty = true end
            end
            local pl = list[1].el.place
            if dirty then P.restack(host, pl.corner, live, false, pl.region, ctx) end
        end
    end
end

-- ---- public

-- elements([host]) -> { <name> = <description> } (a fresh table each call): no argument or "hud", the HUD's named
-- elements (story 9); "journal", the Journal's regions (story 19).
---The named placement targets of a host (core.ui.elements): the HUD's elements or the Journal's regions.
---@param host? string "hud" (default), "journal", "menu", "screen" or a game screen
---@param ... any ignored; extra arguments raise
---@return table<string, string> elements name -> description (a fresh table; empty for hosts without named elements)
---@since 0.2.0
function P.elements(...)
    C.enter("elements")
    local n = select("#", ...)
    if n > 1 then C.fail("%s.elements: expected 0 or 1 arguments, got %d", C.UI, n) end
    local host = ...
    if host == nil then host = "hud" end
    if type(host) ~= "string" or not HOSTS[host] then C.fail("%s.elements: unknown host %s (valid: %s)", C.UI, C.describe(host), C.HOST_NAMES) end
    local out = {}
    if host == "menu" or host == "screen" or C.gameScreen(host) then return out end -- story 21, 31: no named elements there (corner, absolute)
    for k, v in pairs(host == "hud" and ELEMENTS or REGIONS) do out[k] = v.desc end
    return out
end

-- place(handle, intent): stores the intent; re-places now when the element is live. Set by text.lua (it needs the
-- element registry and attach).
P.place = nil

P._GAP, P._CORNERS, P._GAP_NAMES, P._ANCHORS = GAP, CORNERS, GAP_NAMES, ANCHORS
P._LIST_GAP, P._LIST_GAP_NAMES = LIST_GAP, LIST_GAP_NAMES
P._REGIONS, P._REGION_NAMES, P._regionOk = REGIONS, REGION_NAMES, regionOk
function P._jtick() return jtickNo end
function P._mapMode() return mapMode end
return P
