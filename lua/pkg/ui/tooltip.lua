-- UI design system story 9 (CAP-1, feature ui.tooltip.themed): every element's tooltip (text, button, image, checkbox,
-- choice, slider, text box, drop-down: their tooltip option and setTooltip) shows in its element's theme's tooltip
-- widget instead of Slate's plain text: nightmare the game's own W_ToolTip3_C (its Description; the worn-panel card,
-- docs/game-ui-components.md 3.12), Polar Night core's WBP_<Core>Tooltip (theme.tooltip: the flat card in its divider frame,
-- padding 11/9, at most 281 wide, Regular 17). Text only, no title, Slate's own delay (Design Notes decision 6).
-- Internal: no public function; text.lua's applyTooltip calls X._themedTip.
--
-- A new widget is made at each apply: text.lua applies a tooltip again only when the string it shows changes (a new
-- text or language) or the element's widget is fresh (its appliedTip), so the same string is never remade. It is set as
-- the inner widget's ToolTipWidget, which holds it: nothing here keeps a reference, so it
-- goes with the element's widget. When the theme's widget class can't be made (the game's class missing, an old pak) the
-- tooltip is plain text with one WARN per theme (today's fallback). Inside a hook a class not cached yet: plain text now
-- and the widget on the next UI tick. A game-style row's "?" help keeps its own path (text.lua applyHelp).
local BASE = (...):gsub("%.ui%.tooltip$", "")
local C = require(BASE .. ".ui.common")
local X = require(BASE .. ".ui.text")
local A = require(BASE .. ".ui.assets")

local TT = {}
local S = { made = 0, plain = 0, cleared = 0 }
local WBL = "/Script/UMG.Default__WidgetBlueprintLibrary"
local KSL = "/Script/Engine.Default__KismetSystemLibrary"

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end

-- The theme's tooltip class: cls, why ("uncached": try again outside the hook; else it can't be made).
local function classFor(th)
    if th.tooltip.widget == "game" then return A.get("cls:tooltip3") end
    local cls = X._classOf("tooltip")
    if cls then return cls end
    return nil, X._inHook() and "uncached" or "missing"
end

-- A new tooltip widget for s in theme th (raises).
local function make(th, cls, w, s)
    local t = C.found(WBL):Create(w, cls, X._ownerFor(w))
    if not C.valid(t) then error("creating the tooltip widget failed", 0) end
    if th.tooltip.widget == "game" then
        local okK = pcall(function() C.count(); C.found(KSL):SetTextPropertyByName(t, FName("Description"), FText(s)) end)
        if not okK then C.count(); t.Description = FText(s) end
        return t
    end
    local tp = th.tooltip
    local f, o, r = tp.fill, tp.outline, tp.font
    C.count(); t:SetTipLook(f.r, f.g, f.b, f.a, o.r, o.g, o.b, o.a, tp.outlineW)
    C.count(); t.Frame:SetMaxDesiredWidth(tp.maxWidth)
    C.count(); t.Background:SetPadding({ Left = tp.padX, Top = tp.padY, Right = tp.padX, Bottom = tp.padY })
    C.count(); t.Text:SetText(FText(s))
    local font = A.get("font:" .. r.font)
    if font then C.count(); t.Text:SetFont({ FontObject = font, Size = r.size, TypefaceFontName = FName("Default"), LetterSpacing = r.tracking }) end
    local c = r.color
    C.count(); t.Text:SetColorAndOpacity({ SpecifiedColor = { R = c.r, G = c.g, B = c.b, A = c.a }, ColorUseRule = 0 })
    return t
end

-- X._themedTip(el, w, inner, s) (after text.lua set the plain ToolTipText s) -> true when the themed widget shows s, false
-- when it stays plain text (s nil: any widget taken off). Raises only when the inner widget can't take a ToolTipWidget.
function TT.apply(el, w, inner, s)
    if s == nil then
        -- reached only when a tip was shown (text.lua returns early when nothing changed)
        pcall(function() C.count(); inner:SetToolTip(nil) end)
        S.cleared = S.cleared + 1
        return false -- the caller clears the plain text too
    end
    local th = X._themeOf(el)
    local cls, why = classFor(th)
    if not cls then
        if why == "uncached" then
            X._laterAlso(el, function(e, ww) e.appliedTip = nil X._applyTooltip(e, ww, false) end)
        elseif th.tooltip.widget ~= "game" then -- the game's class: assets.lua's one WARN already said so
            C.warnOnce("tooltip class " .. th.name, "the %s tooltip widget %s can't be made (is %s's pak current?); tooltips show as plain text",
                th.name, C.TOOLTIP_SHORT, C.NAME)
        end
        S.plain = S.plain + 1
        pcall(function() C.count(); inner:SetToolTip(nil) end) -- an earlier widget would win over the text
        return false
    end
    local ok, t = pcall(make, th, cls, w, s)
    if not ok then
        C.warnOnce("tooltip make " .. th.name, "the %s tooltip widget could not be made: %s; tooltips show as plain text", th.name, firstLine(t))
        S.plain = S.plain + 1
        pcall(function() C.count(); inner:SetToolTip(nil) end)
        return false
    end
    C.count(); inner:SetToolTip(t)
    S.made = S.made + 1
    C.stats.themedTips = (C.stats.themedTips or 0) + 1
    return true
end
X._themedTip = TT.apply

function TT.stats()
    local out = {}
    for k, v in pairs(S) do out[k] = v end
    return out
end
TT._S = S
return TT
