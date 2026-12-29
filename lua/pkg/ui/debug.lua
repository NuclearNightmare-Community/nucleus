-- Story 12: overlap diagnostic (debug). Exposed as core.ui.debug on the connect API:
--   overlaps(handle) -> list, info | nil, reason
-- list: every drawn widget whose on-screen rectangle intersects the element's, as { path, class, rect = { l, t, r, b }
-- (screen pixels), element = "<core>:<mod>:<id>" for another Nucleus element (any mod's, this one's other elements
-- too) }; empty when nothing overlaps. info (diagnostic): { checked (widgets visited), drawn (drawn widgets on screen),
-- quadrant (of them in the screen's top-right quarter), fullScreen (overlapping backdrops skipped), errors, capped,
-- roots, via, screen = { w, h }, rect (the element's), nearby (up to 10 drawn widgets within 64 px that don't overlap,
-- same shape as list entries) }. nil plus a reason when it can't check (element hidden or not attached, no live HUD, HUD hidden, not
-- painted yet) or the walk failed (logged once).
--
-- Automatic check: while the dependent's logger has debug on (core.log.debugEnabled), every attach and re-place of an
-- element schedules a check DELAY_TICKS HUD ticks (about 1 s) later, which logs
--   WARN ui overlap '<id>': <widget path> (<class>) <rect>
-- once per element and widget path. With debug off nothing is scheduled, no ticker is registered and no check runs:
-- it costs one boolean read per attach or re-place.
--
-- What is walked (the manual mode's prototype, SkelTest overlapReport, moved here): the live HUD's OwningCanvas and the
-- other top-level viewport widgets (FindAllOf("UserWidget") in the viewport; never GetAllWidgetsOfClass's out array,
-- whose entries point into freed memory: story 17). Collapsed, Hidden and zero-opacity subtrees are pruned; a
-- switcher's active child only. Only widgets that draw something count (an Image or Border with a brush and alpha > 0,
-- non-empty text, buttons, bars, ...); full-screen ones (>= 90% of the screen both ways) are skipped. A Nucleus text
-- widget counts as one unit (its tag names it), never its inner Border/TextBlock. The element's own widget and its
-- subtree are skipped. At most CAP widgets per check. Rectangles come from <Core>_AbsTopLeft / _AbsBottomRight on
-- core's ModActor class default object (Slate's cached geometry: zero until the widget has been painted). Holds no
-- UObject between calls.
local BASE = (...):gsub("%.ui%.debug$", "")
local C = require(BASE .. ".ui.common")
local H = require(BASE .. ".ui.hud")
local J = require(BASE .. ".ui.journal")

---@class Nucleus.Ui.AuditOpts
---@field screen? table a window handle (exactly one of screen and host)
---@field host? string a game screen name ("createServer"); hud, journal and menu too
---@field label string 1 to 40 of A-Z a-z 0-9 . _ - , named in the log

---@class Nucleus.Ui.AuditFault
---@field rule string
---@field id string
---@field detail string

---@class Nucleus.Ui.AuditResult
---@field elements integer how many elements were walked
---@field faults Nucleus.Ui.AuditFault[]
---@field edgeLabels? integer

---@class Nucleus.Ui.Debug
local D = {}
D.CAP = 2000                   -- widgets visited per check
D.DELAY_TICKS = 2              -- automatic check: HUD ticks (500 ms each) after an attach or re-place
D.RETRY_TICKS = 2              -- not painted yet: retried this much later ...
D.RETRIES = 3                  -- ... this many times
D.MAX_PAIRS = 4096             -- remembered (element, widget) pairs before the memory is reset
D.FULL = 0.9                   -- a widget at least this share of the screen both ways is a backdrop, not an overlap
D.NEAR_PX = 64                 -- info.nearby: drawn widgets this close (screen pixels) that don't overlap ...
D.NEARBY = 10                  -- ... at most this many
local CDO = "/Game/Mods/" .. C.NAME .. "/ModActor.Default__ModActor_C"
local TAG_PREFIX = C.LOWER .. ":"
-- Widget classes that draw something themselves; containers (CanvasPanel, Overlay, SizeBox, ...) draw nothing.
D.DRAWN = { "Image", "TextBlock", "RichTextBlock", "ProgressBar", "Border", "Button", "CheckBox", "EditableText",
    "EditableTextBox", "MultiLineEditableText", "MultiLineEditableTextBox", "Slider", "SpinBox", "Throbber",
    "CircularThrobber", "ComboBoxString", "ComboBoxKey" }

-- ---------------------------------------------------------------- pure
function D.hasArea(r) return r.r > r.l and r.b > r.t end
function D.intersects(a, b) return math.min(a.r, b.r) > math.max(a.l, b.l) and math.min(a.b, b.b) > math.max(a.t, b.t) end
function D.isFull(r, sw, sh) return r.r - r.l >= D.FULL * sw and r.b - r.t >= D.FULL * sh end
function D.rectStr(r) return string.format("(%.0f,%.0f)-(%.0f,%.0f)", r.l, r.t, r.r, r.b) end

-- Depth-first walk from roots, last pushed first, at most cap visits. visit(x, push) may raise: the error is counted and
-- the walk goes on. Returns visited, whether the cap stopped it, the error count and the first error.
function D.walk(roots, visit, cap)
    local stack = {}
    for i = #roots, 1, -1 do stack[#stack + 1] = roots[i] end
    local function push(x) stack[#stack + 1] = x end
    local visited, errors, firstErr = 0, 0, nil
    while #stack > 0 and visited < cap do
        local x = table.remove(stack)
        visited = visited + 1
        local ok, err = pcall(visit, x, push)
        if not ok then errors = errors + 1; firstErr = firstErr or err end
    end
    return visited, #stack > 0, errors, firstErr
end

-- Sorts hits by area, smallest first (a small widget under the element is the likely collision; large panels last).
function D.sortHits(hits)
    table.sort(hits, function(a, b)
        local aa, ab = (a.rect.r - a.rect.l) * (a.rect.b - a.rect.t), (b.rect.r - b.rect.l) * (b.rect.b - b.rect.t)
        if aa ~= ab then return aa < ab end
        return a.path < b.path
    end)
    return hits
end

-- ---------------------------------------------------------------- engine (call inside one game-thread callback)
local function absRect(cdo, w)
    local tl = cdo[C.NAME .. "_AbsTopLeft"](cdo, w)
    local br = cdo[C.NAME .. "_AbsBottomRight"](cdo, w)
    return { l = tl.X, t = tl.Y, r = br.X, b = br.Y }
end

local function drawsSomething(w, kind)
    local ok, yes = pcall(function()
        if kind == "Border" then return tonumber(w.Background.DrawAs) ~= 0 and w.BrushColor.A > 0 end
        if kind == "Image" then return tonumber(w.Brush.DrawAs) ~= 0 and w.ColorAndOpacity.A > 0 end
        if kind == "TextBlock" then return w:GetText():ToString() ~= "" end
        return true
    end)
    return not ok or yes -- when in doubt, report it
end

local function readTag(w)
    local ok, t = pcall(function() return w.ToolTipText:ToString() end)
    return ok and type(t) == "string" and t or nil
end
-- Panels and buttons (stories 14-15) carry their tag in the Blueprint variable CoreTag (a tooltip would show on hover).
local function readCoreTag(w)
    local ok, t = pcall(function() return w.CoreTag:ToString() end)
    return ok and type(t) == "string" and t or nil
end

-- Top-level viewport widgets other than the HUD, pushed as roots. Returns how many and the method.
-- Map service story 17: no WidgetBlueprintLibrary:GetAllWidgetsOfClass. UE4SS hands its out array back as
-- RemoteUnrealParam entries that point into the call's freed parameter buffer (docs/custom-maps.md, "Story 16"), so
-- reading or unwrapping them reads freed memory. FindAllOf returns the UObjects themselves.
local function topLevel(hudAddr, add)
    local n = 0
    for _, x in ipairs(FindAllOf("UserWidget") or {}) do
        if C.alive(x) and x:IsInViewport() and x:GetAddress() ~= hudAddr then n = n + 1; add(x) end -- story 30: alive first
    end
    return n, "FindAllOf(UserWidget)"
end

-- The check for one widget w on the live HUD hud. Returns hits, info or nil, reason. Raises only on a broken engine
-- call outside the per-widget walk (callers pcall). journal: the open Journal instead of a HUD (story 13); then only
-- the Journal is walked (it covers the screen, so the HUD and other top-level widgets under it don't count), and the
-- screen is the Journal's own rectangle.
function D._check(hud, w, journal)
    C.stats.overlapChecks = (C.stats.overlapChecks or 0) + 1
    local cdo = C.found(CDO)
    if not cdo then return nil, "core's ModActor is not loaded" end
    local canvas = journal or hud.OwningCanvas
    if not C.valid(canvas) then return nil, journal and "the Journal is gone" or "the HUD has no OwningCanvas" end
    local mine = absRect(cdo, w)
    if not D.hasArea(mine) then return nil, "not painted yet (no on-screen geometry)" end
    local screen = absRect(cdo, canvas)
    local sw, sh = screen.r - screen.l, screen.b - screen.t
    if sw <= 0 or sh <= 0 then return nil, journal and "not painted yet (the Journal has no on-screen geometry)" or "not painted yet (the HUD canvas has no on-screen geometry)" end

    local classes = {}
    for _, n in ipairs(D.DRAWN) do
        local c = C.found("/Script/UMG." .. n)
        if c then classes[#classes + 1] = { name = n, cls = c } end
    end
    local UW, PANEL, SWITCH = C.found("/Script/UMG.UserWidget"), C.found("/Script/UMG.PanelWidget"), C.found("/Script/UMG.WidgetSwitcher")
    local ownAddr = w:GetAddress()

    local roots = { canvas }
    local tops, via = 0, "none"
    if UW and not journal then
        local okT, n, how = pcall(topLevel, hud:GetAddress(), function(x) roots[#roots + 1] = x end)
        if okT then tops, via = n, how end
    end

    local seen, hits, nearby = {}, {}, {}
    local drawn, quadrant, full = 0, 0, 0
    local topRight = { l = screen.l + sw / 2, t = screen.t, r = screen.r, b = screen.t + sh / 2 }
    -- Context, not overlaps: drawn widgets within NEAR_PX of the element (a near miss at another resolution).
    local near = { l = mine.l - D.NEAR_PX, t = mine.t - D.NEAR_PX, r = mine.r + D.NEAR_PX, b = mine.b + D.NEAR_PX }
    local function visit(x, push)
        if not C.valid(x) then return end
        local addr = x:GetAddress()
        if seen[addr] or addr == ownAddr then return end -- the element itself and everything inside it are skipped
        seen[addr] = true
        local vis = tonumber(x:GetVisibility())
        if vis == 1 or vis == 2 or x:GetRenderOpacity() <= 0 then return end -- not drawn, nor anything inside
        local clsName = x:GetClass():GetFName():ToString()
        local tag = (clsName == C.TEXT_SHORT and readTag(x)) or ((clsName == C.PANEL_SHORT or clsName == C.BUTTON_SHORT or clsName == C.CHOICE_SHORT or clsName == C.SLIDER_SHORT or clsName == C.TEXTBOX_SHORT) and readCoreTag(x)) or nil
        local element = tag and tag:sub(1, #TAG_PREFIX) == TAG_PREFIX and tag or nil
        local kind = element and "element" or nil
        if not kind then
            for _, c in ipairs(classes) do if x:IsA(c.cls) then kind = c.name break end end
        end
        if kind and (element or drawsSomething(x, kind)) then
            local r = absRect(cdo, x)
            if D.hasArea(r) then
                drawn = drawn + 1
                if D.intersects(r, topRight) then quadrant = quadrant + 1 end
                if D.intersects(r, mine) then
                    if D.isFull(r, sw, sh) then full = full + 1
                    else hits[#hits + 1] = { path = C.pathOf(x), class = clsName, rect = r, element = element } end
                elseif #nearby < D.NEARBY and D.intersects(r, near) and not D.isFull(r, sw, sh) then
                    nearby[#nearby + 1] = { path = C.pathOf(x), class = clsName, rect = r, element = element }
                end
            end
        end
        if element then return end -- another Nucleus element is one unit (a panel with everything in it, too)
        if UW and x:IsA(UW) then
            local tree = x.WidgetTree
            if C.valid(tree) then push(tree.RootWidget) end
        elseif SWITCH and x:IsA(SWITCH) then
            push(x:GetActiveWidget())
        elseif PANEL and x:IsA(PANEL) then
            for i = x:GetChildrenCount() - 1, 0, -1 do push(x:GetChildAt(i)) end
        end
    end
    local visited, capped, errors, firstErr = D.walk(roots, visit, D.CAP)
    if errors > 0 then C.warnOnce("overlap visit", "ui overlap: %d widget(s) could not be checked, first: %s (further failures not logged)", errors, tostring(firstErr):match("^[^\n]*")) end
    return D.sortHits(hits), { checked = visited, drawn = drawn, quadrant = quadrant, fullScreen = full, errors = errors,
        capped = capped, roots = 1 + tops, via = via, screen = { w = sw, h = sh }, rect = mine, nearby = D.sortHits(nearby) }
end

-- The check for an element, or nil and why not.
local function checkElement(el)
    if el.removed then return nil, "the element was removed" end
    if el.panel then return nil, "the element is inside panel '" .. el.panel.id .. "' (check the panel)" end
    if not el.visible then return nil, "the element is hidden (setVisible false)" end
    if el.nearAbsent then return nil, "the element is collapsed (its near target or journal region is not drawn)" end
    local w = el.ref and C.deref(el.ref)
    if el.place.host == "journal" then
        if not w then return nil, "the element is not attached (the Journal is closed)" end
        local j = J._poll()
        if not j then return nil, "the Journal is not open" end
        if not J._mapPageActive(j) then return nil, "the Journal is not on its map page" end
        local canvas = J._canvasOf(j)
        local okP, p = pcall(function() return w:GetParent() end)
        if not (okP and C.valid(p) and canvas and p:GetAddress() == canvas:GetAddress()) then return nil, "the element is not in the open Journal's map page" end
        return D._check(nil, w, j)
    end
    if not w then return nil, "the element is not attached to a HUD" end
    local hud, _, vis = H._poll()
    if not hud then return nil, "no live HUD" end
    if not C.drawn(vis) then return nil, "the HUD is hidden" end
    local okP, p = pcall(function() return w:GetParent() end)
    local canvas = hud.OwningCanvas
    if not (okP and C.valid(p) and C.valid(canvas) and p:GetAddress() == canvas:GetAddress()) then return nil, "the element is not in the live HUD canvas" end
    return D._check(hud, w)
end

-- Runs a check under pcall: a failure logs once and returns nil, reason; it never touches the element.
local function guarded(el)
    local r = table.pack(pcall(checkElement, el))
    if r[1] then return r[2], r[3] end
    local msg = tostring(r[2]):match("^[^\n]*")
    C.warnOnce("overlap", "ui overlap check failed: %s (further failures not logged)", msg)
    return nil, "the check failed: " .. msg
end

-- ---------------------------------------------------------------- automatic check (debug only)
local pending = {}               -- element -> { at = tick, why = string, tries = n }
local warnedPairs, nPairs = {}, 0
local dtick = 0
local ticking = false

local function onTick()
    dtick = dtick + 1
    if next(pending) == nil then return end
    -- Removed elements (no longer in C.order) are dropped; the rest go in creation order (deterministic, unlike
    -- pairs over table keys).
    for el in pairs(pending) do if el.removed then pending[el] = nil end end
    -- One check per tick at most: a check is a walk of tens to hundreds of widgets (milliseconds).
    for _, el in ipairs(C.order) do
        local p = pending[el]
        if p and dtick >= p.at then
            pending[el] = nil
            if not C.debugOn() then return end
            C.tickEvent = "overlap check" -- an event tick for the timing summary, not a steady one
            local hits, info = guarded(el)
            if hits == nil then
                if tostring(info):find("not painted", 1, true) and p.tries < D.RETRIES then
                    pending[el] = { at = dtick + D.RETRY_TICKS, why = p.why, tries = p.tries + 1 }
                else
                    C.log.debug("ui overlap '%s' not checked (%s): %s", el.id, p.why, tostring(info))
                end
                return
            end
            local new = 0
            for _, h in ipairs(hits) do
                local key = el.id .. "|" .. h.path
                if not warnedPairs[key] then
                    if nPairs >= D.MAX_PAIRS then warnedPairs, nPairs = {}, 0 end
                    warnedPairs[key], nPairs = true, nPairs + 1
                    new = new + 1
                    C.log.warn("ui overlap '%s': %s (%s) %s", el.id, h.path, h.class, D.rectStr(h.rect))
                end
            end
            C.log.debug("ui overlap '%s' checked (%s): %d overlap(s), %d new; %d widgets visited, %d drawn, screen %.0fx%.0f%s",
                el.id, p.why, #hits, new, info.checked, info.drawn, info.screen.w, info.screen.h, info.capped and ", capped" or "")
            return
        end
    end
end

-- Schedules the automatic check for one element (text.lua, on attach and re-place). Does nothing with debug off.
-- HUD elements only: a Journal is open for seconds and is a new one each time, so its elements are checked on demand
-- (overlaps(handle)) and never automatically.
function D.schedule(el, why)
    if not C.debugOn() or el == nil or el.removed or el.place.host ~= "hud" then return end
    if not ticking then
        ticking = true
        H._ticker(function() local ok, err = pcall(onTick) if not ok then C.warnOnce("overlap tick", "ui overlap tick failed: %s", tostring(err):match("^[^\n]*")) end end)
    end
    C.stats.overlapScheduled = (C.stats.overlapScheduled or 0) + 1
    local p = pending[el]
    if p then p.at, p.tries = dtick + D.DELAY_TICKS, 0 return end
    pending[el] = { at = dtick + D.DELAY_TICKS, why = why or "?", tries = 0 }
end

-- ---------------------------------------------------------------- public

---Lists the drawn widgets whose on-screen rectangle intersects an element's (core.ui.debug.overlaps).
---Unsupported: a layout diagnostic that walks a mod's widgets; milliseconds per call. It may change in any release.
---@param h table the element handle
---@param ... any ignored; extra arguments raise
---@return table[]? list entries { path, class, rect = { l, t, r, b }, element? }; empty when nothing overlaps; nil when it can't check
---@return table|string info a diagnostic table, or the reason when the first value is nil
---@since 0.2.0
function D.overlaps(h, ...)
    C.enter("debug.overlaps")
    local el = C.element(h, "debug.overlaps")
    if select("#", ...) > 0 then C.fail("%s.debug.overlaps: expected 1 argument (handle), got %d", C.UI, 1 + select("#", ...)) end
    return guarded(el)
end

-- For tests: the automatic check's state.
function D._state() return { pending = pending, warnedPairs = warnedPairs, tick = dtick, ticking = ticking } end

-- ---------------------------------------------------------------- UI design system story 3 (CAP-4): the UI audit
--
-- core.ui.debug.audit{ screen = <window> | host = "createServer", label = <^[A-Za-z0-9._-]{1,40}$> }
--   -> { elements = n, faults = { { rule, id, detail }, ... } }
-- Walks the window's elements (or this mod's elements on the open game screen) and logs, with the dependent's own log
-- tag, one line per drawn element and one per fault, then a summary:
--   AUDIT <label> el=<id> kind=<kind> role=<role> size=<n> color=#rrggbb box=l,t,r,b
--   AUDIT <label> FAULT <rule> el=<id> detail=<detail>
--   AUDIT <label> done elements=<n> faults=<n>
-- (FAULT, not FAIL: a driver's own !FAIL check isn't tripped by a report.) Boxes are canvas units: <Core>_AbsTopLeft /
-- _AbsBottomRight on core's ModActor class default object, less the window's own top left, divided by the viewport
-- scale. A text's role comes from its style.font (X._roleOf's mapping), its size and colour from its live TextBlock (the
-- role's when they can't be read); a control's value text is role "value", a hint's label "keyHint" and its glyphs
-- "glyph" boxes. A text's drawn box ends at its top plus its desired height (a TextBlock in a Fill slot draws from its
-- top). The rules (D._auditRules, pure; tolerance D.AUDIT_TOL = 2 units):
--   R1 in one row, a value text is larger than the row's title (rowTitle)
--   R2 a meta text isn't both smaller and dimmer (WCAG relative luminance) than the title of its row, else its panel or
--      window (rowTitle, else windowTitle)
--   R3 a text beside an image, icon or checkbox in a row: its drawn centre is off the nearest one's centre vertically
--   R4 a panel's title block intersects its card
--   R5 the widget drawing the focus or hover look (a band on a row that isn't a list row or a grip row) is wider than
--      the focused control
--   R6 a banner-area notice or row is narrower than the card's inner width
--   R7 the glyphs of one hint differ in drawn height
--   R11 (game update V8.3.3 story 15) the left edges of the row labels in one tab group of the game's World Settings differ
--       (items with an edge = <tab id> and edgeKind "label" or "check": a row that starts with a check box is judged
--       against the check-box rows only, its label can't share the edge of a row that starts with its label)
-- Errors (C.fail, "<core>.ui.debug.audit: "): not a table, an unknown key, not exactly one of screen and host, a bad
-- label, a screen that isn't a window handle or isn't open, a host that isn't a game screen or isn't open.
--
-- Requests from a driver mod (any Lua state): the shared variable <core>.ui.audit = "<seq> <label> <mod or *>" (at most
-- D.AUDIT_REQ_MAX bytes; seq 1 to 9 digits). Every core.ui state with an open window (screen.lua's UI tick) or a
-- game-host element (the game screen's tick) reads it; when seq differs from the last one that state saw (its first
-- read only records it) and the mod is its own (connect's mod or its tag) or *, it audits its open windows (each under
-- the label; with more than one open, "<label>/<window id>") or its elements on the open game screen. A malformed value
-- is ignored with one WARN per state. Parsed by pattern only, never used as a path.
D.AUDIT_TOL = 2
D.AUDIT_REQ_MAX = 80
D.AUDIT_KEY = C.LOWER .. ".ui.audit"
D.AUDIT_LABEL = "^[A-Za-z0-9._-]+$"
D.AUDIT_LABEL_MAX = 40

-- UI design system story 39: a driver's device request, for the VM (no pad input there): core's shared variable
-- "<core>.ui.devicetest" = "<seq> <device> <mod or *>" (device: keyboard, gamepad, gamepad:<family> or none, which ends the
-- override; at most 80 bytes). Read on the same ticks as the audit request: the first read only records the sequence number;
-- a new one for this mod (its connect name or tag, or *) calls core.ui.debug.device in this state. The same checks as the
-- audit's; malformed values are ignored with one WARN per state. Parsed by pattern only.
D.DEVICE_KEY = C.LOWER .. ".ui.devicetest"
function D._deviceRequest(v, mine, myTag)
    if v == nil or v == "" then return nil, nil end
    if type(v) ~= "string" then return nil, "not a string" end
    if #v > D.AUDIT_REQ_MAX then return nil, string.format("%d bytes, at most %d", #v, D.AUDIT_REQ_MAX) end
    local seq, dev, mod = v:match("^(%d+) ([a-z:]+) ([%w_.%-%*]+)$")
    if not seq then return nil, "not '<seq> <device> <mod or *>'" end
    if #seq > 9 then return nil, "seq has more than 9 digits" end
    if mod:find("*", 1, true) and mod ~= "*" then return nil, "mod is neither a name nor *" end
    local value = dev
    if dev == "none" then value = false
    elseif dev ~= "keyboard" and dev ~= "gamepad" and not dev:match("^gamepad:%l+$") then return nil, "device is not keyboard, gamepad, gamepad:<family> or none" end
    return { seq = seq, device = value, mod = mod, mine = mod == "*" or mod == mine or mod == myTag }
end

-- WCAG relative luminance of a linear colour.
local function lum(c) return 0.2126 * (c.r or 0) + 0.7152 * (c.g or 0) + 0.0722 * (c.b or 0) end
D._lum = lum
local function boxH(b) return b.b - b.t end
local function boxW(b) return b.r - b.l end
local function midY(b) return (b.t + b.b) / 2 end

-- items: { id, kind ("text" | "image" | "icon" | "checkbox" | "glyph" | "look" | "banner" | ...), role, size,
-- color = { r, g, b }, box = { l, t, r, b }, drawn = { l, t, r, b } (a text's drawn box), row = <row id>, group =
-- <row, panel or window id>, hint = <hint id> (a glyph), control = { l, t, r, b } (a look's focused control) }.
-- ctx: { title = <box>, card = <box>, inner = <the card's inner width>, windowTitle = <item> }. Returns the faults
-- { { rule, id, detail }, ... } in rule order.
function D._auditRules(items, ctx)
    ctx = ctx or {}
    local tol = D.AUDIT_TOL
    local faults = {}
    local function fault(rule, id, fmt, ...) faults[#faults + 1] = { rule = rule, id = id, detail = string.format(fmt, ...) } end
    local rowTitle, groupTitle = {}, {}
    for _, it in ipairs(items) do
        if it.kind == "text" and it.role == "rowTitle" then
            if it.row and not rowTitle[it.row] then rowTitle[it.row] = it end
            if it.group and not groupTitle[it.group] then groupTitle[it.group] = it end
        end
    end
    -- R1
    for _, it in ipairs(items) do
        if it.kind == "text" and it.role == "value" and it.row and rowTitle[it.row] then
            local t = rowTitle[it.row]
            -- a game picker the game's own ScaleBox scales up (base: its unscaled font size) is judged by that font size
            local vs = type(it.base) == "number" and it.base or it.size or 0
            if vs > (t.size or 0) then fault("R1", it.id, "value %g > rowTitle %g", vs, t.size) end
        end
    end
    -- R2
    for _, it in ipairs(items) do
        if it.kind == "text" and it.role == "meta" then
            local t = (it.row and rowTitle[it.row]) or (it.group and groupTitle[it.group]) or ctx.windowTitle
            if t and t ~= it then
                local smaller = (it.size or 0) < (t.size or 0)
                local dimmer = lum(it.color or {}) < lum(t.color or {})
                if not (smaller and dimmer) then
                    fault("R2", it.id, "meta %g %s vs %s %g %s (needs smaller and dimmer)", it.size or 0, smaller and "smaller" or "not smaller",
                        t.role or "title", t.size or 0, dimmer and "dimmer" or "not dimmer")
                end
            end
        end
    end
    -- R3
    local icons = {}
    for _, it in ipairs(items) do
        if it.row and (it.kind == "image" or it.kind == "icon" or it.kind == "checkbox") then
            icons[it.row] = icons[it.row] or {}
            table.insert(icons[it.row], it)
        end
    end
    for _, it in ipairs(items) do
        if it.kind == "text" and it.row and icons[it.row] then
            local d = it.drawn or it.box
            local best, bestDx = nil, math.huge
            for _, ic in ipairs(icons[it.row]) do
                local dx = math.min(math.abs(ic.box.l - d.r), math.abs(d.l - ic.box.r))
                if dx < bestDx then best, bestDx = ic, dx end
            end
            local off = math.abs(midY(d) - midY(best.box))
            if off > tol then fault("R3", it.id, "drawn centre %.1f off %s '%s' centre by %.1f", midY(d), best.kind, best.id, off) end
        end
    end
    -- R4 (UI design system story 5: and, with ctx.minGap, the title block at least that far above the card)
    if ctx.title and ctx.card and D.intersects(ctx.title, ctx.card) then
        fault("R4", ctx.titleId or "#title", "title block %s intersects card %s", D.rectStr(ctx.title), D.rectStr(ctx.card))
    elseif ctx.title and ctx.card and ctx.minGap and ctx.title.b <= ctx.card.t and ctx.card.t - ctx.title.b < ctx.minGap - tol then
        fault("R4", ctx.titleId or "#title", "title block bottom %.0f is %.0f above the card top %.0f (at least %g)", ctx.title.b,
            ctx.card.t - ctx.title.b, ctx.card.t, ctx.minGap)
    end
    -- R5
    for _, it in ipairs(items) do
        if it.kind == "look" and it.control and boxW(it.box) > boxW(it.control) + tol then
            fault("R5", it.id, "look %.0f wide > control %.0f", boxW(it.box), boxW(it.control))
        end
    end
    -- R6
    if ctx.inner then
        for _, it in ipairs(items) do
            if it.kind == "banner" and boxW(it.box) < ctx.inner - tol then
                fault("R6", it.id, "banner %.0f wide < card inner %.0f", boxW(it.box), ctx.inner)
            end
        end
    end
    -- R7
    local hints, order = {}, {}
    for _, it in ipairs(items) do
        if it.kind == "glyph" and it.hint then
            if not hints[it.hint] then hints[it.hint] = {} order[#order + 1] = it.hint end
            table.insert(hints[it.hint], it)
        end
    end
    for _, h in ipairs(order) do
        local lo, hi = math.huge, -math.huge
        for _, g in ipairs(hints[h]) do lo, hi = math.min(lo, boxH(g.box)), math.max(hi, boxH(g.box)) end
        if hi - lo > tol then fault("R7", h, "glyph heights %.1f and %.1f", lo, hi) end
    end
    -- R11 (story 15): one tab group's labels share a left edge
    local edgeSets, edgeOrder = {}, {}
    for _, it in ipairs(items) do
        if it.kind == "text" and it.edge and it.box and type(it.box.l) == "number" then
            local k = tostring(it.edge) .. "|" .. tostring(it.edgeKind or "label")
            if not edgeSets[k] then edgeSets[k] = { tab = it.edge, kind = it.edgeKind or "label" } edgeOrder[#edgeOrder + 1] = k end
            table.insert(edgeSets[k], it)
        end
    end
    for _, k in ipairs(edgeOrder) do
        local set = edgeSets[k]
        local lo, hi = set[1], set[1]
        for _, it in ipairs(set) do
            if it.box.l < lo.box.l then lo = it end
            if it.box.l > hi.box.l then hi = it end
        end
        if hi.box.l - lo.box.l > tol then
            fault("R11", tostring(set.tab), "%s labels start at %.1f ('%s') and %.1f ('%s') (within %g)", set.kind, lo.box.l, tostring(lo.id), hi.box.l, tostring(hi.id), tol)
        end
    end
    return faults
end

-- The request value v for a state whose mod is mine (connect's mod) and whose tag is myTag: { seq, label, mod } or nil,
-- why (pure). nil, nil for no request (nil, "", not a string).
function D._auditRequest(v, mine, myTag)
    if v == nil or v == "" then return nil, nil end
    if type(v) ~= "string" then return nil, "not a string" end
    if #v > D.AUDIT_REQ_MAX then return nil, string.format("%d bytes, at most %d", #v, D.AUDIT_REQ_MAX) end
    local seq, label, mod = v:match("^(%d+) ([A-Za-z0-9._%-]+) ([%w_.%-%*]+)$")
    if not seq then return nil, "not '<seq> <label> <mod or *>'" end
    if #seq > 9 then return nil, "seq has more than 9 digits" end
    if #label > D.AUDIT_LABEL_MAX then return nil, "label longer than " .. D.AUDIT_LABEL_MAX end
    if mod:find("*", 1, true) and mod ~= "*" then return nil, "mod is neither a name nor *" end
    return { seq = seq, label = label, mod = mod, mine = mod == "*" or mod == mine or mod == myTag }
end

-- ---- the live collector (game thread)

local function srgbHex(c)
    local function ch(x)
        x = math.max(0, math.min(1, tonumber(x) or 0))
        local s = x <= 0.0031308 and x * 12.92 or 1.055 * x ^ (1 / 2.4) - 0.055
        return math.floor(s * 255 + 0.5)
    end
    return string.format("#%02x%02x%02x", ch(c.r), ch(c.g), ch(c.b))
end
D._srgbHex = srgbHex

-- A frame: the origin (the window's or screen's top left, absolute pixels) and the viewport scale.
local function frameOf(cdo, root)
    local o = absRect(cdo, root)
    local sc = 1
    local ok, v = pcall(function() return StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary"):GetViewportScale(root) end)
    if ok and tonumber(v) and tonumber(v) > 0 then sc = tonumber(v) end
    return { x = o.l, y = o.t, s = sc }
end
local function boxIn(cdo, fr, w)
    local okR, r = pcall(absRect, cdo, w)
    if not (okR and r and D.hasArea(r)) then return nil end
    return { l = (r.l - fr.x) / fr.s, t = (r.t - fr.y) / fr.s, r = (r.r - fr.x) / fr.s, b = (r.b - fr.y) / fr.s }
end
local function drawnVisible(w)
    local ok, v = pcall(function() return tonumber(w:GetVisibility()) end)
    return ok and v ~= 1 and v ~= 2
end

-- One text item from a TextBlock tb (role name, default role table r for size and colour).
local function textItem(cdo, fr, tb, id, roleName, r, extra)
    if not (C.valid(tb) and drawnVisible(tb)) then return nil end
    local okS, txt = pcall(function() return tb:GetText():ToString() end)
    if okS and txt == "" then return nil end
    local box = boxIn(cdo, fr, tb)
    if not box then return nil end
    local size = r and r.size or 0
    local okF, fs = pcall(function() return tb.Font.Size end)
    if okF and tonumber(fs) then size = tonumber(fs) end
    local col = r and r.color or C.TH.WHITE
    local okC, cc = pcall(function() local s = tb.ColorAndOpacity.SpecifiedColor return { r = s.R, g = s.G, b = s.B, a = s.A } end)
    if okC and cc and tonumber(cc.r) then col = cc end
    local drawn = { l = box.l, t = box.t, r = box.r, b = box.b }
    local okD, ds = pcall(function() return tb:GetDesiredSize() end)
    local dy = okD and ds and tonumber(ds.Y) or nil
    if dy and dy > 0 then drawn.b = math.min(box.t + dy, box.b) end
    -- UI design system story 5: a game text inside a ScaleBox (a picker's value) is drawn at its font size times the
    -- box's scale: its laid-out height over its desired height (only a scale up counts)
    -- (CWAUDIT, story 69: the unscaled font size stays in base, so R1 judges what the font says, not what the game's own
    -- ScaleBox made of it)
    local base
    if extra and extra.scaled and dy and dy > 0 then
        local k = (box.b - box.t) / dy
        if k > 1.01 then base = size; size = math.floor(size * k * 10 + 0.5) / 10 end
    end
    local it = { id = id, kind = "text", role = roleName, size = size, base = base, color = col, box = box, drawn = drawn }
    for k, v in pairs(extra or {}) do if k ~= "scaled" and k ~= "base" then it[k] = v end end
    return it
end

-- The role name of a text element (its style.font, mapped as X._roleOf maps it).
local function roleName(el)
    local TH = C.TH
    local f = el.style and el.style.font or "body"
    return TH.fontAlias[f] or f
end

-- UI design system story 4: whether box b lies wholly inside clip (a list's box), within the audit's tolerance. A list
-- row outside its list's box is scrolled out of view, and Slate keeps the geometry it last drew it with: the audit
-- skips it (and its children) rather than judge a stale box.
function D._inClip(b, clip, tol)
    tol = tol or D.AUDIT_TOL
    return b.l >= clip.l - tol and b.t >= clip.t - tol and b.r <= clip.r + tol and b.b <= clip.b + tol
end

-- Items of one element (and its children) on the frame fr; group: the window's (or panel's) id for R2; clip: the box of
-- the list el sits in directly (story 4: a row scrolled out of it is skipped).
local function collectEl(cdo, fr, el, items, group, X, clip)
    if el.removed or not el.visible then return end
    local w = el.ref and C.deref(el.ref)
    if not w or not drawnVisible(w) then return end
    if clip then
        local ob = boxIn(cdo, fr, w)
        if not (ob and D._inClip(ob, clip)) then return end
    end
    local th = C.themeOf(el)
    local row = (el.panel and el.panel.kind == "row") and el.panel.id or nil
    local base = { row = row, group = row or group }
    local k = el.kind
    if k == "text" then
        local it = textItem(cdo, fr, w.Text, el.id, roleName(el), select(1, X._roleOf(el)), base)
        if it then items[#items + 1] = it end
    elseif k == "image" then
        local b = boxIn(cdo, fr, w)
        if b then items[#items + 1] = { id = el.id, kind = "image", box = b, row = row, group = base.group } end
    elseif k == "checkbox" or k == "button" then
        local okI, icon = pcall(function() return w.Icon end)
        if el.icon ~= nil or k == "checkbox" then
            local b = okI and C.valid(icon) and drawnVisible(icon) and boxIn(cdo, fr, icon) or nil
            if b then items[#items + 1] = { id = el.id, kind = k == "checkbox" and "checkbox" or "icon", box = b, row = row, group = base.group } end
        end
        if k == "button" and el.label and el.label ~= "" then
            local okL, lb = pcall(function() return w.Label end)
            local it = okL and textItem(cdo, fr, lb, el.id .. ".label", "button", th.type.button, base) or nil
            if it then items[#items + 1] = it end
        end
    elseif k == "row" and el.like then
        -- UI design system story 5: a game-style row's title (its label) for R1 against its control's value
        local parts = X._likeParts(w)
        local it = parts and textItem(cdo, fr, parts.label, el.id .. ".title", "rowTitle", th.type.rowTitle, { row = el.id, group = el.id }) or nil
        if it then items[#items + 1] = it end
    elseif k == "choice" or k == "gchoice" then
        local okV, v = pcall(function() return w.Value end)
        local it = okV and textItem(cdo, fr, v, el.id .. ".value", "value", th.type.value, base) or nil
        if it then items[#items + 1] = it end
    end
    if el.place and el.place.area == "banner" and not el.panel then
        local b = boxIn(cdo, fr, w)
        if b then items[#items + 1] = { id = el.id, kind = "banner", box = b } end
    end
    local own = boxIn(cdo, fr, w)
    if own and k ~= "text" and k ~= "choice" and k ~= "button" and k ~= "checkbox" and k ~= "image" then
        items[#items + 1] = { id = el.id, kind = k, box = own, row = row, group = base.group, frame = true }
    end
    for _, ch in ipairs(el.children or {}) do
        collectEl(cdo, fr, ch, items, (k == "panel") and el.id or group, X, (k == "list") and own or nil)
    end
end

-- A hint bar's glyphs and labels (bar: hints.lua's record) on the frame.
local function collectHints(cdo, fr, bar, items, th)
    for _, e in ipairs(bar.built or {}) do
        local hw = e.ref and C.deref(e.ref)
        if hw then
            local hid = bar.id .. ":" .. (e.back and "back" or tostring(e.item))
            local okI, icon = pcall(function() return hw.Icon end)
            local b = okI and C.valid(icon) and drawnVisible(icon) and boxIn(cdo, fr, icon) or nil
            if b then items[#items + 1] = { id = hid .. "." .. tostring(e.slot), kind = "glyph", hint = hid, box = b } end
            local okL, lb = pcall(function() return hw.Label end)
            local it = okL and textItem(cdo, fr, lb, hid .. ".label", "keyHint", th.type.keyHint, {}) or nil
            if it then items[#items + 1] = it end
        end
    end
end

local function logItems(label, items, faults)
    for _, it in ipairs(items) do
        local b = it.box
        C.log.info("AUDIT %s el=%s kind=%s role=%s size=%s color=%s box=%.0f,%.0f,%.0f,%.0f", label, tostring(it.id), it.kind,
            it.role or "-", it.size and string.format("%g", it.size) or "-", it.color and srgbHex(it.color) or "-", b.l, b.t, b.r, b.b)
    end
    for _, f in ipairs(faults) do C.log.info("AUDIT %s FAULT %s el=%s detail=%s", label, f.rule, tostring(f.id), f.detail) end
    C.log.info("AUDIT %s done elements=%d faults=%d", label, #items, #faults)
end

-- Audits one open window record (screen.lua's) under label. Returns the result table.
function D._auditWindow(rec, label)
    local X = require(BASE .. ".ui.text")
    local HI = require(BASE .. ".ui.hints")
    local cdo = C.found(CDO)
    if not cdo then error("core's ModActor is not loaded (no geometry)") end
    local w = D._screen and D._screen._widgetOf(rec)
    if not w then error("window '" .. rec.id .. "' has no live widget") end
    local fr = frameOf(cdo, w)
    local th = C.themeOfWindow(rec)
    local host = C.windowHost(rec.id)
    local items, ctx = {}, {}
    for _, el in ipairs(C.order) do
        if not el.panel and el.place.host == host then collectEl(cdo, fr, el, items, rec.id, X) end
    end
    local bar = HI._byWindow[rec.id]
    if bar then collectHints(cdo, fr, bar, items, th) end
    if rec.panelOn then
        local okT, tb = pcall(function() return w.TitleBlock end)
        ctx.title = okT and C.valid(tb) and drawnVisible(tb) and boxIn(cdo, fr, tb) or nil
        ctx.titleId = "#title"
        local okC, card = pcall(function() return w.Card end)
        ctx.card = okC and boxIn(cdo, fr, card) or nil
        if ctx.card then ctx.inner = (ctx.card.r - ctx.card.l) - 2 * th.window.padding end
        for _, p in ipairs({ { "Eyebrow", "eyebrow" }, { "Title", "windowTitle" } }) do
            local okW, t = pcall(function() return w[p[1]] end)
            local it = okW and textItem(cdo, fr, t, "#" .. p[1]:lower(), p[2], th.type[p[2]], {}) or nil
            if it then
                items[#items + 1] = it
                if p[2] == "windowTitle" then ctx.windowTitle = it end
            end
        end
    end
    -- R5: a band on a row that holds the focused control (a list row's or a grip row's band is the design's)
    local row = rec.lookRowId and C.els[rec.lookRowId]
    local focused = rec.lookId and C.els[rec.lookId]
    if row and focused and row ~= focused and not (row.panel and row.panel.kind == "list") then
        local rw, fw = row.ref and C.deref(row.ref), focused.ref and C.deref(focused.ref)
        local rb, fb = rw and boxIn(cdo, fr, rw), fw and boxIn(cdo, fr, fw)
        if rb and fb then items[#items + 1] = { id = row.id, kind = "look", box = rb, control = fb } end
    end
    local faults = D._auditRules(items, ctx)
    logItems(label, items, faults)
    return { elements = #items, faults = faults }
end

-- Game update V8.3.3 story 15 (R11): tags the row labels of the shown tab in items with edge (the tab id) and edgeKind ("label" or
-- "check") from eg (worldtabs' _edgeGroups: rows, els, shown); the label of a game-style marker row is its rowTitle item. Returns how
-- many were tagged. Pure.
function D._tagEdges(items, eg, els)
    local n = 0
    for _, it in ipairs(items) do
        local r = it.kind == "text" and it.role == "rowTitle" and it.game and it.row and eg.rows[it.row]
        if r and r.tab == eg.shown then
            it.edge, it.edgeKind = r.tab, r.check and "check" or "label"
            n = n + 1
        end
    end
    for _, el in ipairs(els) do
        local tab = not el.removed and not el.panel and el.kind == "row" and el.like and el.marker == true and eg.els[el.id]
        if tab and tab == eg.shown then
            for _, it in ipairs(items) do
                if it.kind == "text" and it.role == "rowTitle" and it.row == el.id then
                    it.edge, it.edgeKind = tab, "label"
                    n = n + 1
                    break
                end
            end
        end
    end
    return n
end

-- Audits this mod's elements on the open game screen host (s: the live screen) under label.
function D._auditGame(host, s, label)
    local X = require(BASE .. ".ui.text")
    local HI = require(BASE .. ".ui.hints")
    local cdo = C.found(CDO)
    if not cdo then error("core's ModActor is not loaded (no geometry)") end
    local fr = frameOf(cdo, s)
    local items, ctx = {}, {}
    for _, el in ipairs(C.order) do
        if not el.panel and el.place.host == host then collectEl(cdo, fr, el, items, host, X) end
    end
    local bar = HI._byGame[host]
    if bar then collectHints(cdo, fr, bar, items, C.themeOfHost(host)) end
    -- UI design system story 5: on a host this state restyled in place, the game's texts the host table names (its
    -- title block, each drawn row's title and value) and the context: the title block above the CONFIGURE panel's box
    -- as the card (R4, at least panel.titleGap above it), the card's inner width (R6)
    local GL = require(BASE .. ".ui.game.look")
    local TABS = require(BASE .. ".ui.tabs")
    local th = C.themeOfHost(host)
    local list, titles, panel = GL.auditTexts(host, s, TABS._drawnWidget)
    if list then
        for _, g in ipairs(list) do
            local it = textItem(cdo, fr, g.w, g.id, g.role, th.type[g.role], { row = g.row, group = g.row, scaled = g.scaled, game = true })
            if it then
                items[#items + 1] = it
                if g.role == "windowTitle" then ctx.windowTitle = it end
            end
        end
        -- story 7: the card, its inner width and the title block only on a screen whose table has a panel (Create
        -- World); the title menu, the HUD and the Journal run R1, R2 and R7 over their texts and the host's elements
        local look = C.lookOf(host) or {}
        local tb
        for _, t in ipairs(titles) do
            for _, it in ipairs(items) do
                if it.id == t.id and it.game then
                    local d = it.drawn or it.box
                    tb = tb and { l = math.min(tb.l, d.l), t = math.min(tb.t, d.t), r = math.max(tb.r, d.r), b = math.max(tb.b, d.b) } or { l = d.l, t = d.t, r = d.r, b = d.b }
                end
            end
        end
        if look.panel then
            ctx.title, ctx.titleId = tb, "#title"
            ctx.card = panel and boxIn(cdo, fr, panel) or nil
            if ctx.card then ctx.inner = (ctx.card.r - ctx.card.l) - 2 * th.window.padding end
            ctx.minGap = th.panel.titleGap
        end
    end
    -- Game update V8.3.3 story 15 (R11): on Create World's tab groups, each row label's tab (a game row's by its overlay, a game-style
    -- marker row of this state by its id), for the tab shown now, for the left-edge rule
    local edgeLabels = 0
    if host == "createServer" then
        local okW, WTm = pcall(require, BASE .. ".ui.game.worldtabs")
        local okG, eg = false, nil
        if okW and type(WTm._edgeGroups) == "function" then okG, eg = pcall(WTm._edgeGroups) end
        if okG and eg then edgeLabels = D._tagEdges(items, eg, C.order) end
    end
    local faults = D._auditRules(items, ctx)
    logItems(label, items, faults)
    return { elements = #items, faults = faults, edgeLabels = edgeLabels }
end

-- Story 7: the live screen of a host with a host table (valid only in this call): a game screen's (game.lua), the
-- title menu, the HUD's InventoryUI_C or the Journal_C.
function D._liveScreen(host)
    if C.gameScreen(host) then return (require(BASE .. ".ui.game")._poll(host)) end
    if host == "menu" then return (require(BASE .. ".ui.menu")._poll()) end
    if host == "hud" then return (require(BASE .. ".ui.hud")._poll()) end
    if host == "journal" then return (require(BASE .. ".ui.journal")._poll()) end
    return nil
end

local AUDIT_KEYS = { screen = true, host = true, label = true }
---Walks a window's (or a game screen's) elements, logs one line each and each rule fault (core.ui.debug.audit).
---Unsupported: the UI audit used by test drivers and screenshots. It may change in any release.
---@param opts Nucleus.Ui.AuditOpts
---@param ... any ignored; extra arguments raise
---@return Nucleus.Ui.AuditResult result
---@since 0.41.0
function D.audit(opts, ...)
    C.enter("debug.audit")
    local pre = C.UI .. ".debug.audit"
    if type(opts) ~= "table" then C.fail("%s: expected a table { screen = <window> | host = <game screen>, label = <label> }, got %s", pre, C.describe(opts)) end
    if select("#", ...) > 0 then C.fail("%s: expected 1 argument (a table), got %d", pre, 1 + select("#", ...)) end
    for k in pairs(opts) do
        if not AUDIT_KEYS[k] then C.fail("%s: unknown key %s (valid: host, label, screen)", pre, C.describe(k)) end
    end
    if (opts.screen == nil) == (opts.host == nil) then C.fail("%s: needs exactly one of screen (a window) or host (a game screen)", pre) end
    local label = opts.label
    if type(label) ~= "string" or #label < 1 or #label > D.AUDIT_LABEL_MAX or not label:match(D.AUDIT_LABEL) then
        C.fail("%s: label must be 1 to %d of A-Z a-z 0-9 . _ -, got %s", pre, D.AUDIT_LABEL_MAX, C.describe(label))
    end
    if opts.screen ~= nil then
        local rec = type(opts.screen) == "table" and C.windowOf[opts.screen] or nil
        if not rec then C.fail("%s: screen must be a window handle (the handle that screen.open returned), got %s", pre, C.describe(opts.screen)) end
        if not (rec.open and D._screen and D._screen._widgetOf(rec)) then C.fail("%s: window '%s' is not open", pre, rec.id) end
        local ok, res = pcall(D._auditWindow, rec, label)
        if not ok then C.fail("%s: auditing window '%s' failed: %s", pre, rec.id, tostring(res):match("^[^\n]*")) end
        return res
    end
    local host = opts.host
    if not C.lookOf(host) then C.fail("%s: host must be a game screen (%s), got %s", pre, C.LOOK_SCREEN_NAMES, C.describe(host)) end
    local s = D._liveScreen(host)
    if not s then C.fail("%s: the %s screen is not open", pre, host) end
    local ok, res = pcall(D._auditGame, host, s, label)
    if not ok then C.fail("%s: auditing the %s screen failed: %s", pre, host, tostring(res):match("^[^\n]*")) end
    return res
end

-- UI design system story 39: the device request's reader (same ticks as auditPoll). The override is this state's
-- (core.ui.debug.device); a bad family is refused there and logged once.
local devSeen = {}
function D.devicePoll(kind, host)
    local ok, v = pcall(function() return ModRef:GetSharedVariable(D.DEVICE_KEY) end)
    if not ok then return end
    local req, why = D._deviceRequest(v, C.mod, C.modTag)
    local key = kind == "game" and ("game:" .. tostring(host)) or "windows"
    if not req then
        if why then C.warnOnce("device request", "the device request %s is malformed (%s); ignored", C.describe(v), why) end
        if devSeen[key] == nil then devSeen[key] = "" end
        return
    end
    if devSeen[key] == nil then devSeen[key] = req.seq return end
    if devSeen[key] == req.seq then return end
    devSeen[key] = req.seq
    if not req.mine then return end
    local F = require(BASE .. ".ui.focus")
    local arg = req.device or nil
    local fam = type(arg) == "string" and arg:match("^gamepad:(.+)$")
    if fam and not F.isFamily(fam) then C.warnOnce("device request family", "the device request names no pad family: %s", fam) return end
    F._setDeviceOverride(arg)
end

-- The request reader (screen.lua's UI tick: kind "windows"; text.lua's game screen tick: kind "game" with its host).
local seen = {}
function D.auditPoll(kind, host)
    local ok, v = pcall(function() return ModRef:GetSharedVariable(D.AUDIT_KEY) end)
    if not ok then return end
    local req, why = D._auditRequest(v, C.mod, C.modTag)
    local key = kind == "game" and ("game:" .. tostring(host)) or "windows"
    if not req then
        if why then C.warnOnce("audit request", "the audit request %s is malformed (%s); ignored", C.describe(v), why) end
        if seen[key] == nil then seen[key] = "" end
        return
    end
    if seen[key] == nil then seen[key] = req.seq return end -- the first read only records it
    if seen[key] == req.seq then return end
    seen[key] = req.seq
    if not req.mine then return end
    if kind == "windows" then
        local recs = D._screen and D._screen._openRecs() or {}
        for _, rec in ipairs(recs) do
            local label = #recs > 1 and (req.label .. "/" .. rec.id) or req.label
            local okA, err = pcall(D._auditWindow, rec, label)
            if not okA then C.log.warn("AUDIT %s: window '%s' could not be audited: %s", label, rec.id, tostring(err):match("^[^\n]*")) end
        end
    else
        local G = require(BASE .. ".ui.game")
        local s = G._poll(host)
        if s then
            local okA, err = pcall(D._auditGame, host, s, req.label)
            if not okA then C.log.warn("AUDIT %s: the %s screen could not be audited: %s", req.label, host, tostring(err):match("^[^\n]*")) end
        end
    end
end
D._auditSeen = seen -- unit tests
return D
