-- UI design system story 50 (feature ui.helpLine): a help line, the place where a row's help shows (it replaces the "?"
-- popup). Internal, no public functions of its own: it is switched on by
--   screen.open{ ..., helpLine = true }                       a window's line, above its key-hint bar
--   hints.create{ ..., place = { host, container, at }, helpLine = true }   a game screen's line, above core's hint bar
-- (both a boolean or nil). A row gives its text through help (row.create{ help = ... }, row.setHelp; a game-style row's
-- help always, a plain row's now too). Rows of a host with a help line show no "?" (and so no popup) unless they were made
-- with questionMark = true (a game-style row only).
--
-- What the line shows (HL.pick, pure): in the keys mode the row holding keyboard or pad focus, else the row under the
-- pointer; in the mouse mode the row under the pointer. A row without help, or no row, gives an empty line. Only the top
-- window's line is live (focus.lua feeds it from its one focus choke point, its hover hooks and its tick).
--
-- The slot: a SizeBox (WBP_<Core>Screen's CardBox, between Inner and HintBox; a game bar's WBP_<Core>Panel Layers overlay,
-- above its hints) theme.help.height high (design language story 2: ONE line of theme.help.font plus padY above and below it)
-- whatever the text, theme.help.gap above it, holding one wrapping TextBlock; text over one line is cut with "..." and
-- "more" (HL.fit, pure: a word wrap on an estimated character width, conservative on purpose, and the slot clips). Both are made in Lua (StaticConstructObject) at each fresh widget:
-- no change to core's pak.
local BASE = (...):gsub("%.ui%.help$", "")
local C = require(BASE .. ".ui.common")
local St = require(BASE .. ".ui.strings")
local A = require(BASE .. ".ui.assets")

local HL = {}
HL.ELLIPSIS = "..."
HL.MORE = "\u{2026}more" -- design language story 2: a help line's and a banner's cut ends with this
HL.CHAR_W = 0.6        -- an estimated character's width as a fraction of the font size (wide on purpose)
HL.GAME_WIDTH = 760    -- a game bar's text width estimate (units) for the cut; the TextBlock wraps at its real width
HL.GAME_MAX_DESIRED = 1200

-- ---------------------------------------------------------------- pure

-- A boolean or nil. Raises "<p>: <name> must be a boolean or nil, got ...".
function HL.validFlag(v, p, name)
    if v ~= nil and type(v) ~= "boolean" then C.fail("%s: %s must be a boolean or nil, got %s", p, name, C.describe(v)) end
    return v == true
end

-- The row whose help shows: mode "keys" | "mouse"; focusRow, hoverRow: a row or nil.
function HL.pick(mode, focusRow, hoverRow)
    if mode == "mouse" then return hoverRow end
    return focusRow or hoverRow
end

-- Game screens have no input mode of their own: the last thing that moved decides. st: { hover, focus, pointer } (kept
-- by the caller); a pointer that arrives on a new row makes it the mouse mode until the focused row changes. Returns
-- "keys" or "mouse" (fmode: core's own mode, the answer while nothing moved).
function HL.gameMode(st, focusRow, hoverRow, fmode)
    if hoverRow ~= st.hover then
        st.hover = hoverRow
        if hoverRow ~= nil then st.pointer = true end
    end
    if focusRow ~= st.focus then
        st.focus = focusRow
        st.pointer = false
    end
    if st.pointer then return "mouse" end
    return fmode == "mouse" and "mouse" or "keys"
end

-- The row's help text in the current language ("" for none).
function HL.text(row)
    if not (row and row.help) then return "" end
    return St.pick(row.help) or ""
end

local function ulen(s) return utf8.len(s) or #s end
-- The first n characters of s (bytes when s isn't UTF-8).
local function usub(s, n)
    if n <= 0 then return "" end
    if not utf8.len(s) then return s:sub(1, n) end
    local off = utf8.offset(s, n + 1)
    if not off then return s end
    return s:sub(1, off - 1)
end

-- text cut to at most maxLines lines of about width / (fontSize * CHAR_W) characters: unchanged when it fits, else the
-- first maxLines wrapped lines joined with "\n", the last one ending in suffix (default "..."; design language story 2: the
-- help line and the banner pass HL.MORE). Never raises on a bad argument (an empty line is the answer for a non-string; a
-- suffix that isn't a short string is the default).
function HL.fit(text, maxLines, width, fontSize, suffix)
    if type(text) ~= "string" or text == "" then return "" end
    if type(suffix) ~= "string" or suffix == "" or #suffix > 16 then suffix = HL.ELLIPSIS end
    maxLines = math.max(math.floor(tonumber(maxLines) or 2), 1)
    local per = 40
    if type(width) == "number" and type(fontSize) == "number" and width > 0 and fontSize > 0 then
        per = math.max(math.floor(width / (fontSize * HL.CHAR_W)), 8)
    end
    local lines = {}
    text = text:gsub("\n+$", "") -- trailing newlines are no lines
    if text == "" then return "" end
    for para in (text .. "\n"):gmatch("([^\n]*)\n") do
        local cur, curLen = "", 0
        for word in para:gmatch("%S+") do
            while ulen(word) > per do -- a word longer than a line is split
                if cur ~= "" then lines[#lines + 1] = cur cur, curLen = "", 0 end
                local head = usub(word, per)
                lines[#lines + 1] = head
                word = word:sub(#head + 1)
            end
            local wl = ulen(word)
            if cur == "" then cur, curLen = word, wl
            elseif curLen + 1 + wl <= per then cur, curLen = cur .. " " .. word, curLen + 1 + wl
            else lines[#lines + 1] = cur cur, curLen = word, wl end
        end
        lines[#lines + 1] = cur
    end
    if #lines <= maxLines then return text end
    local out = {}
    for i = 1, maxLines do out[i] = lines[i] end
    local last = usub(out[maxLines], per - ulen(suffix)):gsub("%s+$", "")
    out[maxLines] = last .. suffix
    return table.concat(out, "\n")
end

-- ---------------------------------------------------------------- state shared with the other modules

HL.lines = {}      -- game host -> true while its hint bar has a help line (hints.lua)
HL.tickers = {}    -- game host -> fn(): refresh that bar's line (hints.lua); tabs.lua's key loops call HL.tickGame
HL.refresher = nil -- fn(rec): a window's line again (focus.lua)

function HL.hostHasLine(host)
    return type(host) == "string" and HL.lines[host] == true
end

-- Whether el's "?" popup is replaced by the line: its host has a help line and the row didn't ask for the "?".
function HL.hidesQuestion(el)
    return el.questionMark ~= true and HL.hostHasLine(C.hostOf(el))
end

function HL.tickGame(host)
    local fn = HL.tickers[host]
    if fn then
        local ok, err = pcall(fn)
        if not ok then C.warnOnce("help game tick " .. tostring(host), "help line on %s: its tick failed: %s", tostring(host), (tostring(err):match("^[^\n]*"))) end
    end
end

-- A row's help changed (row.setHelp, a re-create): its host's line is read again.
function HL.rowChanged(el)
    local host = C.hostOf(el)
    if type(host) ~= "string" then return end
    if host:sub(1, 7) == "screen#" then
        local rec = C.windows[host:sub(8)]
        if rec and rec.open and rec.helpLine and HL.refresher then pcall(HL.refresher, rec) end
    elseif HL.tickers[host] then
        HL.tickGame(host)
    end
end

-- ---------------------------------------------------------------- widgets (game thread)

local UMG_SIZEBOX, UMG_TEXT = "/Script/UMG.SizeBox", "/Script/UMG.TextBlock"
local seq = 0
local function construct(outer, path, base)
    local cls = C.found(path)
    if not cls then error(path .. " is not there", 0) end
    seq = seq + 1
    C.count()
    local o = StaticConstructObject(cls, outer, FName(C.NAME .. base .. tostring(C.modTag) .. "_" .. seq))
    if not C.valid(o) then error("constructing " .. path .. " failed", 0) end
    return o
end

-- The text's font, colour and wrapping from theme.help. Returns whether the font was cached (else the tick retries).
local function look(text, th)
    local f = th.font
    local font = A.get("font:" .. f.font, true)
    if font then C.count(); text:SetFont({ FontObject = font, Size = f.size, TypefaceFontName = FName("Default"), LetterSpacing = f.tracking or 0 }) end
    local c = f.color
    C.count(); text:SetColorAndOpacity({ SpecifiedColor = { R = c.r, G = c.g, B = c.b, A = c.a }, ColorUseRule = 0 })
    C.count(); text:SetJustification(0)
    C.count(); text:SetAutoWrapText(true)
    return font ~= nil
end

local function newParts(w, th)
    local okT, tree = pcall(C.prop, w, "WidgetTree")
    local outer = (okT and C.valid(tree)) and tree or w
    local box = construct(outer, UMG_SIZEBOX, "HelpBox_")
    local text = construct(outer, UMG_TEXT, "HelpText_")
    C.count(); box:SetHeightOverride(th.height)
    C.count(); box:SetVisibility(C.VIS.SelfHitTestInvisible)
    C.count(); box:SetClipping(1) -- ClipToBounds: a third line never shows
    C.count(); text:SetVisibility(C.VIS.HitTestInvisible)
    local fontOk = look(text, th)
    C.count(); box:AddChild(text)
    -- design language story 2: the line's inset from the face's edge and its place centred in the padded slot
    pcall(function()
        C.count(); text.Slot:SetPadding({ Left = th.padX or 0, Top = 0, Right = th.padX or 0, Bottom = 0 })
        C.count(); text.Slot:SetHorizontalAlignment(0)
        C.count(); text.Slot:SetVerticalAlignment(2)
    end)
    return box, text, fontOk
end

local function freeParts(h)
    if not h then return end
    if h.box then pcall(C.free, h.box) end
    if h.text then pcall(C.free, h.text) end
end

local function setText(h, th, text, width)
    local inner = type(width) == "number" and math.max(width - 2 * (th.padX or 0), 1) or width
    local fitted = HL.fit(text, th.lines, inner, th.font.size, HL.MORE)
    h.raw, h.width = text, width
    if fitted == h.shown then return false end
    local t = h.text and C.deref(h.text)
    if not t then return false end
    local ok = pcall(function() C.count(); t:SetText(FText(fitted)) end)
    if ok then h.shown = fitted end
    return ok
end

-- ---- a window's line

-- The space the line takes below the window's content (layout units), 0 without one.
function HL.heightOf(rec)
    if not (rec and rec.helpLine) then return 0 end
    local th = C.themeOfWindow(rec).help
    return th.height + th.gap
end

-- A fresh window widget w: the slot goes between Inner and HintBox (HintBox is taken out and added again after it).
function HL.attach(rec, w)
    freeParts(rec.helpParts)
    rec.helpParts = nil
    if not rec.helpLine then return end
    local built, removed, cardRef
    local ok, err = pcall(function()
        local wth = C.themeOfWindow(rec)
        local th = wth.help
        local cardBox, hintBox = w.CardBox, w.HintBox
        if not (C.valid(cardBox) and C.valid(hintBox)) then error("its widget has no CardBox and HintBox", 0) end
        cardRef = cardBox
        local box, text, fontOk = newParts(w, th)
        built = { box = box, text = text }
        C.count(); cardBox:RemoveChild(hintBox)
        removed = hintBox
        C.count(); cardBox:AddChild(box)
        pcall(function()
            C.count(); box.Slot:SetPadding({ Left = 0, Top = th.gap, Right = 0, Bottom = 0 })
            C.count(); box.Slot:SetHorizontalAlignment(0)
            C.count(); box.Slot:SetVerticalAlignment(0)
        end)
        C.count(); cardBox:AddChild(hintBox)
        pcall(function()
            C.count(); hintBox.Slot:SetPadding({ Left = 0, Top = wth.hints.gap, Right = 0, Bottom = 0 })
            C.count(); hintBox.Slot:SetHorizontalAlignment(0)
            C.count(); hintBox.Slot:SetVerticalAlignment(0)
        end)
        rec.helpParts = { box = C.ref(box), text = C.ref(text), fontMiss = not fontOk }
    end)
    if not ok then
        -- the key-hint bar must survive a failure after it was taken out: put it back when it has no parent
        if removed and cardRef then
            local okP, parent = pcall(function() return removed:GetParent() end)
            if not (okP and C.valid(parent)) then pcall(function() C.count(); cardRef:AddChild(removed) end) end
        end
        freeParts(built)
        rec.helpParts = nil
        C.warnOnce("help attach " .. rec.id, "window '%s': its help line could not be made (%s)", rec.id, (tostring(err):match("^[^\n]*"))) end
end

function HL.detach(rec)
    freeParts(rec.helpParts)
    rec.helpParts = nil
end

-- The slot as wide as the card's inner area (called by screen.lua's fit when the size changed).
function HL.sized(rec, width)
    local h = rec.helpParts
    if not h then return end
    local box = C.deref(h.box)
    if box then pcall(function() C.count(); box:SetWidthOverride(width) end) end
    rec.helpW = width
    if h.raw ~= nil then setText(h, C.themeOfWindow(rec).help, h.raw, width) end
end

-- The line's text now (what HL.pick chose, via HL.text). Never raises.
function HL.windowShow(rec, text)
    local h = rec.helpParts
    if not h then return end
    local ok, err = pcall(setText, h, C.themeOfWindow(rec).help, text or "", rec.helpW)
    if not ok then C.warnOnce("help show " .. rec.id, "window '%s': its help line was not drawn: %s", rec.id, (tostring(err):match("^[^\n]*"))) end
end

-- The UI tick: a font that wasn't cached is loaded and applied (outside hooks).
function HL.tick(rec)
    local h = rec.helpParts
    if not (h and h.fontMiss) then return end
    pcall(A.preloadThemes)
    local t = C.deref(h.text)
    if t and pcall(look, t, C.themeOfWindow(rec).help) and A.get("font:" .. C.themeOfWindow(rec).help.font.font, true) then h.fontMiss = false end
end

-- The window followed a theme change: its slot's height, gap and look again.
function HL.retheme(rec)
    local h = rec.helpParts
    if not h then return end
    pcall(function()
        local wth = C.themeOfWindow(rec)
        local th = wth.help
        local box, t = C.deref(h.box), C.deref(h.text)
        if box then C.count(); box:SetHeightOverride(th.height); pcall(function() C.count(); box.Slot:SetPadding({ Left = 0, Top = th.gap, Right = 0, Bottom = 0 }) end) end
        if t then h.fontMiss = not look(t, th) end
        h.shown = nil
        if h.raw ~= nil then setText(h, th, h.raw, rec.helpW) end
    end)
end

-- ---- a game bar's line

-- The room the line takes above the bar's panel: its height and gap. Story 52: the panel's own size never changes (padding
-- on its HBox and VBox slots grew it, and the game's Fill layout paid for that with World Settings' scroll box, 239 px to
-- 128 px at 1280x720): the line sits in the panel's Layers overlay with a negative top padding, in the empty band above
-- the panel, and the slots keep the padding the bar has without a line (HBox: ruleExtra, VBox: 0).
function HL.gameHeight(th) return th.help.height + th.help.gap end

-- True when box's parent is layers. A parent that cannot be read counts as not layers (the box is then built again).
function HL._inLayers(box, layers)
    local ok, same = pcall(function()
        local p = box:GetParent()
        return C.valid(p) and p:GetAddress() == layers:GetAddress()
    end)
    return ok and same == true
end

-- Builds (once per widget) the line into the panel w of bar, puts its slot above the panel (negative top padding, story 52)
-- and sets the HBox and VBox slots to the padding the bar has without a line. ruleExtra: the HBox's top padding without a
-- line (the rule and its gap under a frame theme, else 0). Raises.
function HL.attachGame(bar, w, th, ruleExtra)
    local ht = th.help
    local hb, vb = w.HBox, w.VBox
    if not (C.valid(hb) and C.valid(vb)) then error("its panel has no HBox and VBox", 0) end
    local layers = hb:GetParent()
    if not C.valid(layers) then error("its panel has no layers", 0) end
    local h = bar.helpParts
    local box = h and h.box and C.deref(h.box)
    -- Story 71 (story 53's HELPDIAG, GC timing): the bar outlives the panel, and after a rebuild the old panel's box can still
    -- resolve (not collected yet) while it hangs in the old layers. Reuse it only in this panel's layers.
    if box and not HL._inLayers(box, layers) then box = nil end
    if box then
        pcall(function() C.count(); box:SetHeightOverride(ht.height) end)
        -- design language story 47: a theme change keeps this box, so its text takes the new theme's font and colour here
        local t = C.deref(h.text)
        if t then
            local okL, miss = pcall(function() return not look(t, ht) end)
            if okL then h.fontMiss = miss
            else C.warnOnce("help game look " .. tostring(bar.id), "hint bar '%s': its help line kept its old look (%s)", tostring(bar.id), (tostring(miss):match("^[^\n]*"))) end
        end
    else
        freeParts(h)
        local text, fontOk
        box, text, fontOk = newParts(w, ht)
        C.count(); box:SetMaxDesiredWidth(HL.GAME_MAX_DESIRED)
        C.count(); layers:AddChild(box)
        pcall(function()
            C.count(); box.Slot:SetHorizontalAlignment(0)
            C.count(); box.Slot:SetVerticalAlignment(1) -- top
        end)
        h = { box = C.ref(box), text = C.ref(text), fontMiss = not fontOk }
        bar.helpParts = h
    end
    local total = HL.gameHeight(th)
    -- the slot sits above the panel's top edge, its gap above it (a theme change re-runs this with the new height)
    local okP, errP = pcall(function() C.count(); box.Slot:SetPadding({ Left = 0, Top = -total, Right = 0, Bottom = 0 }) end)
    if not okP then C.warnOnce("help game pad " .. tostring(bar.id), "hint bar '%s': its help line could not be placed above the panel (%s)", tostring(bar.id), (tostring(errP):match("^[^\n]*"))) end
    pcall(function() C.count(); hb.Slot:SetPadding({ Left = 0, Top = ruleExtra or 0, Right = 0, Bottom = 0 }) end)
    pcall(function() C.count(); vb.Slot:SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = 0 }) end)
    h.shown = nil
    if h.raw ~= nil then setText(h, ht, h.raw, HL.GAME_WIDTH) end
end

function HL.gameShow(bar, th, text)
    local h = bar.helpParts
    if not h then return end
    local ok, err = pcall(setText, h, th.help, text or "", HL.GAME_WIDTH)
    if not ok then C.warnOnce("help game show " .. tostring(bar.id), "hint bar '%s': its help line was not drawn: %s", tostring(bar.id), (tostring(err):match("^[^\n]*"))) end
end

function HL.gameTickFont(bar, th)
    local h = bar.helpParts
    if not (h and h.fontMiss) then return end
    pcall(A.preloadThemes)
    local t = C.deref(h.text)
    if t and pcall(look, t, th.help) and A.get("font:" .. th.help.font.font, true) then h.fontMiss = false end
end

-- w, ruleExtra (optional): the bar's panel and the top padding its HBox had without a line; given, a line that was
-- attached hands the slots' padding back (HBox: ruleExtra, VBox: 0).
function HL.freeGame(bar, w, ruleExtra)
    local had = bar.helpParts ~= nil
    freeParts(bar.helpParts)
    bar.helpParts = nil
    if had and w then
        pcall(function()
            C.count(); w.HBox.Slot:SetPadding({ Left = 0, Top = ruleExtra or 0, Right = 0, Bottom = 0 })
            C.count(); w.VBox.Slot:SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = 0 })
        end)
    end
end

return HL
