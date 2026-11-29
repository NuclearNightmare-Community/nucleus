-- UI design system story 21 (DW-222): V8.3's CREATE LOBBY, INVITE FRIENDS and CLOSE LOBBY follow the Theme setting.
--
-- Decision (research, story 21): the three buttons are native Slate buttons inside NN_PartyActions, a NativeWidgetHost
-- in MainMenu_C with no WidgetTree. The Shipping exe exports no Slate symbol, UE4SS has no SWidget headers, and the
-- host's Slate content layout is not in any dump, so a native restyle would write engine memory with no verified
-- layout (docs/cpp-mods.md): refused. This module takes the other way in, which touches no engine memory: under a frame
-- theme (nucleus) the host is collapsed (SetVisibility, a UFunction) and three of the game's own UI_Button_Master_C
-- widgets, copied from START GAME the way core's menu entries are (entry.lua), stand in its box. They are styled by
-- look.lua's button pipeline like every other menu button and call the game's own UNNPartySubsystem
-- (CreateMenuParty, InviteFriends, LeaveParty: the reflected, argument-free functions the native buttons map to; the
-- mapping is checked in the game run, see the story's Auto Run Result). Under nightmare, on a setting change and at
-- unload, the buttons go and the host's own visibility returns.
--
-- Core's state only (look.lua's tick calls sync). Nothing is held across ticks but names and paths: the host, the box
-- and the subsystem are found again each time they are used and checked alive first (a UObject kept across a map
-- change can be another object). Every call is under pcall; a fault is one WARN per kind and the buttons stay as they
-- are (the host back when the stand-ins can't be built).
local BASE = (...):gsub("%.ui%.game%.lobby$", "")
local C = require(BASE .. ".ui.common")
local S = require(BASE .. ".ui.strings")

local L = {}
L.HOST = "NN_PartyActions"
L.SOURCE = "UI_Button_Master"     -- START GAME: the style and property source, as the menu's first button
L.SUBSYSTEM = "NNPartySubsystem"
L.COLLAPSED = 1                   -- ESlateVisibility::Collapsed
L.SYNC_EVERY = 5                  -- the party state is read every 5th tick (500 ms)
L.DEBOUNCE_US = 400000
-- key -> label, the subsystem function a click calls, and its order in the box
L.KEYS = { "create", "invite", "close" }
L.SPEC = {
    create = { label = { en = "CREATE LOBBY" }, call = "CreateMenuParty" },
    invite = { label = { en = "INVITE FRIENDS" }, call = "InviteFriends" },
    close = { label = { en = "CLOSE LOBBY" }, leave = { en = "LEAVE LOBBY" }, call = "LeaveParty" },
}

-- ---------------------------------------------------------------- pure: which buttons the party state shows
-- st = { has, host, busy, can } (booleans; nil counts as false) -> { create = { show, enabled, leave }, invite = ..., close = ... }.
-- No party: CREATE LOBBY (enabled when the game says one can be created and none is busy). A party: INVITE FRIENDS for
-- its host, and CLOSE LOBBY (LEAVE LOBBY for a member who is not the host); both disabled while the party is busy.
function L.plan(st)
    st = type(st) == "table" and st or {}
    local has, host, busy, can = st.has == true, st.host == true, st.busy == true, st.can == true
    return {
        create = { show = not has, enabled = can and not busy },
        invite = { show = has and host, enabled = not busy },
        close = { show = has, enabled = not busy, leave = not host },
    }
end

-- ---------------------------------------------------------------- state
local rec = nil                  -- the installed look: { path, hostPath, boxPath, hostVis, names = { key -> widget name }, shown = { key -> bool }, enabled, label }
local pending = nil              -- the key of a click the hook caught, run by the next sync
local lastClick = 0
local hooked = false
local n = 0
local T = { installs = 0, removes = 0, clicks = 0, failures = 0, rebuilds = 0 }
-- UI design system story 30: the stand-ins' names that left (removed, another menu, or the game rebuilt the box), for
-- look.lua to forget in its records (L.takeDropped); and the host's own visibility kept across a rebuild (the host is
-- still collapsed then, so reading it again would keep it collapsed under nightmare)
local dropped = {}
local keptVis, keptPath = nil, nil  -- the host's own visibility, and the menu path it belongs to
-- Story 30, review loop 1: the host must never stay collapsed with no stand-ins. After a rebuild dropped the record,
-- the host gets keptVis back when the next sync does not want stand-ins (nightmare on that tick) or when the next
-- install builds none. host: the host found this tick, or nil (found here from env).
local function giveBack(env, host)
    local vis, path = keptVis, keptPath
    keptVis, keptPath = nil, nil
    if vis == nil or path ~= env.path then return false end
    if not host and env.findNamed and env.root then
        local okF, found = pcall(env.findNamed, env.root, { [L.HOST] = true })
        host = okF and type(found) == "table" and found[L.HOST] or nil
    end
    if not C.alive(host) then return false end
    local ok = pcall(function() host:SetVisibility(vis) end)
    if ok and C.log then C.log.info("lobby buttons: no stand-ins after the rebuild; the game's %s has its visibility %d back", L.HOST, vis) end
    return ok
end
local function drop(r)
    for _, k in ipairs(L.KEYS) do
        local nm = r and r.names and r.names[k]
        if nm and #dropped < 64 then dropped[#dropped + 1] = nm end
    end
end
function L.takeDropped()
    local d = dropped
    dropped = {}
    return d
end

local function firstLine(e) return (tostring(e):match("^[^\n]*")) end
local function fname(o)
    if not C.valid(o) then return nil end
    local ok, v = pcall(function() return o:GetFName():ToString() end)
    return ok and v or nil
end
local function prop(o, k)
    local ok, v = pcall(C.prop, o, k)
    return ok and v or nil
end
local function sameObj(a, b)
    if not (C.valid(a) and C.valid(b)) then return false end
    local ok, yes = pcall(function() return a:GetAddress() == b:GetAddress() end)
    return ok and yes == true
end
-- Story 30: the box proved alive first (a box the game rebuilt may be one it is destroying); its children are reached
-- from it and are only named here.
local function childNamed(box, name)
    if not (name and C.alive(box)) then return nil end
    local okN, cnt = pcall(C.call0, box, "GetChildrenCount")
    cnt = okN and math.tointeger(tonumber(cnt)) or 0
    for i = 0, math.min(cnt, 64) - 1 do
        local ok, c = pcall(function() return box:GetChildAt(i) end)
        if ok and C.valid(c) and fname(c) == name then return c end
    end
    return nil
end

-- The party subsystem, found now (a game instance subsystem, alive), or nil.
local function subsystem()
    local ok, s = pcall(FindFirstOf, L.SUBSYSTEM)
    if ok and C.alive(s) then return s end
    return nil
end
-- The party state as plain booleans, or nil when the subsystem or a call is missing.
local function readState(sub)
    local out = {}
    for k, fn in pairs({ has = "HasParty", host = "IsPartyHost", busy = "IsPartyBusy", can = "CanCreateMenuParty" }) do
        local ok, v = pcall(function() return sub[fn](sub) end)
        if not ok then return nil, fn end
        out[k] = v == true
    end
    return out
end
L._plan_for = readState

local function slotOf(src)
    local ok, saved = pcall(function()
        local s, p = src.Slot, src.Slot.Padding
        return { pad = { Left = p.Left, Top = p.Top, Right = p.Right, Bottom = p.Bottom }, h = s.HorizontalAlignment,
            v = s.VerticalAlignment, rule = s.Size.SizeRule, value = s.Size.Value }
    end)
    return ok and saved or nil
end
local function writeSlot(saved, s)
    if not (saved and C.valid(s)) then return end
    pcall(function()
        s:SetPadding(saved.pad); s:SetHorizontalAlignment(saved.h); s:SetVerticalAlignment(saved.v)
        s:SetSize({ SizeRule = saved.rule, Value = saved.value })
    end)
end
local function setText(g, text, top)
    pcall(function() g["Button Text"] = FText(text) end)
    -- a button already drawn takes a changed label from its own unhover path (story 30: only one still on screen)
    if C.attached(g, top) then pcall(C.call0, g, "BP_OnUnhovered") end
end

-- ---------------------------------------------------------------- hook: a click only names the button
local function ensureHook()
    if hooked then return end
    hooked = true
    local fn = "/Script/CommonUI.CommonButtonBase:HandleButtonClicked"
    local ok, err = pcall(RegisterHook, fn, function(ctx)
        pcall(function()
            if not rec then return end
            local w = ctx:get()
            local nm = C.valid(w) and fname(w) or nil
            if not nm then return end
            for _, k in ipairs(L.KEYS) do
                if rec.names[k] == nm then pending = k return end
            end
        end)
    end)
    if not ok then C.warnOnce("lobby hook", "lobby buttons: RegisterHook(%s) failed: %s; the stand-in buttons would not react, so none is built", fn, firstLine(err)) hooked = "failed" end
end

-- ---------------------------------------------------------------- install / remove
-- Builds the stand-ins and collapses the host. menu: the live MainMenu_C; host: the NN_PartyActions widget.
-- Returns the record, or nil (with the host untouched) when anything is missing.
local function install(menu, path, host)
    ensureHook()
    if hooked ~= true then return nil end
    local box = (function() local ok, p = pcall(C.call0, host, "GetParent") return ok and C.valid(p) and p or nil end)()
    local cname = box and (function() local ok, v = pcall(function() return box:GetClass():GetFName():ToString() end) return ok and v or nil end)()
    if cname ~= "VerticalBox" then
        C.warnOnce("lobby box", "lobby buttons: %s's parent is %s, not a VerticalBox; the game's buttons stay (did a game patch move them?)", L.HOST, tostring(cname))
        return nil
    end
    local src = prop(menu, L.SOURCE)
    local cls = C.found(C.GAME_BUTTON_CLASS)
    local okO, owner = pcall(C.call0, menu, "GetOwningPlayer")
    if not (C.valid(src) and cls and okO and C.valid(owner)) then return nil end -- between worlds: the next tick tries again
    local okV, vis = pcall(C.call0, host, "GetVisibility")
    vis = okV and math.tointeger(tonumber(vis)) or nil
    -- story 30: after a rebuild the host is still collapsed by core: its own visibility is the one kept from before
    if vis == L.COLLAPSED and keptVis ~= nil and keptPath == path then vis = keptVis end
    if vis == nil then
        C.warnOnce("lobby vis", "lobby buttons: %s's visibility could not be read; the game's buttons stay", L.HOST)
        return nil
    end
    local saved = slotOf(src)
    local E = require(BASE .. ".ui.entry")
    local made, names = {}, {}
    local okAll, err = pcall(function()
        local lib = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
        for _, k in ipairs(L.KEYS) do
            local g = lib:Create(menu, cls, owner)
            if not C.valid(g) then error("creating " .. C.GAME_BUTTON_SHORT .. " failed") end
            made[#made + 1] = g
            for _, p in ipairs(E.COPY_PROPS) do pcall(function() g[p] = src[p] end) end
            g["Button Text"] = FText(S.pick(L.SPEC[k].label))
            local okA, slot = pcall(function() return box:AddChildToVerticalBox(g) end)
            if not okA then error("a button could not be added: " .. tostring(slot)) end
            writeSlot(saved, slot)
            pcall(function() g:SetVisibility(L.COLLAPSED) end) -- shown by the first plan
            local st = prop(src, "Style")
            if C.valid(st) then pcall(function() g:SetStyle(st) end) end
            pcall(C.call0, g, "BP_OnUnhovered")
            names[k] = fname(g)
        end
        host:SetVisibility(L.COLLAPSED)
    end)
    if not okAll then
        for _, g in ipairs(made) do pcall(C.call0, g, "RemoveFromParent") end
        pcall(function() host:SetVisibility(vis) end)
        T.failures = T.failures + 1
        C.warnOnce("lobby install", "lobby buttons: building the stand-ins failed: %s; the game's buttons stay", firstLine(err))
        return nil
    end
    T.installs = T.installs + 1
    keptVis, keptPath = nil, nil
    if C.log then C.log.info("lobby buttons: the game's %s is collapsed (was visibility %d) and %s stand in", L.HOST, vis, table.concat({ names.create or "?", names.invite or "?", names.close or "?" }, ", ")) end
    return { path = path, hostName = fname(host), boxName = fname(box), hostVis = vis, names = names, shown = {}, label = {}, enabled = {} }
end

-- Takes the stand-ins out and gives the host its visibility back. menu: the live menu or nil (gone: nothing to touch).
function L.remove(menu)
    local r = rec
    rec, pending, keptVis, keptPath = nil, nil, nil, nil
    if not r then return false end
    drop(r) -- story 30: look.lua forgets them too
    if not C.alive(menu) then return true end
    local ok, err = pcall(function()
        local root = menu.WidgetTree.RootWidget
        local find = L._findNamed
        local want = { [r.hostName or L.HOST] = true, [r.boxName or "?"] = true }
        local found = find and find(root, want) or {}
        local box = found[r.boxName or "?"]
        for _, k in ipairs(L.KEYS) do
            local g = box and childNamed(box, r.names[k]) or nil
            if g then pcall(C.call0, g, "RemoveFromParent") end
        end
        local host = found[r.hostName or L.HOST]
        if host and C.valid(host) then host:SetVisibility(r.hostVis) end
    end)
    if not ok then C.warnOnce("lobby remove", "lobby buttons: giving the game's buttons back failed: %s", firstLine(err)) end
    T.removes = T.removes + 1
    return ok
end

-- ---------------------------------------------------------------- tick
-- Called by look.lua's core tick once a tick for the title menu. env = { menu = <live MainMenu_C or nil>, path = <its
-- path>, root = <its widget tree root>, wanted = <true under a frame theme>, findNamed = <look.lua's walker> }.
-- Returns true when it changed the menu's tree (the caller restyles the new buttons at once). Never raises.
function L.sync(env)
    local ok, res = pcall(function()
        L._findNamed = env.findNamed or L._findNamed
        if not env.menu or not env.wanted then
            if rec then L.remove(env.menu) return true end
            -- story 30 loop 1: dropped by a rebuild and not wanted now: the host's own visibility back
            if keptVis ~= nil and env.menu then return giveBack(env, nil) end
            return false
        end
        if rec and rec.path ~= env.path then drop(rec) rec, pending, keptVis, keptPath = nil, nil, nil, nil end -- another menu: the old one's widgets went with it
        if keptVis ~= nil and keptPath ~= env.path then keptVis, keptPath = nil, nil end -- kept for a menu that is gone
        local changed = false
        local host = nil
        if env.findNamed and env.root then host = env.findNamed(env.root, { [L.HOST] = true })[L.HOST] end
        if not rec then
            if not host then return false end -- not a V8.3 menu (or between worlds): nothing to draw over
            rec = install(env.menu, env.path, host)
            if not rec then
                -- story 30 loop 1: no stand-ins built after a rebuild: the host's own visibility back (the next
                -- tick installs from it as from a fresh menu)
                if keptVis ~= nil then giveBack(env, host) end
                return false
            end
            n = 0
            changed = true
        elseif host and fname(host) == rec.hostName then
            -- the game may set its host visible again (a refresh of its own): keep it collapsed
            local okV, v = pcall(C.call0, host, "GetVisibility")
            if okV and math.tointeger(tonumber(v)) ~= L.COLLAPSED then pcall(function() host:SetVisibility(L.COLLAPSED) end) end
        end
        n = n + 1
        local due = pending ~= nil or changed or n % L.SYNC_EVERY == 1
        -- story 30: the stand-ins must still be in the host's box, on screen. When the game rebuilt the box (a party
        -- change) or took one out, the ones left are removed, every name is forgotten (here and in look.lua's records)
        -- and the next tick builds new ones; nothing of the old ones is touched again.
        if due and not changed then
            local box = host and (function() local okP, p = pcall(C.call0, host, "GetParent") return okP and C.valid(p) and p or nil end)() or nil
            if box and C.alive(box) then
                local left, gone = {}, false
                for _, k in ipairs(L.KEYS) do
                    local g = childNamed(box, rec.names[k])
                    if g and C.attached(g, env.menu) then left[#left + 1] = g else gone = true end
                end
                if gone then
                    for _, g in ipairs(left) do pcall(C.call0, g, "RemoveFromParent") end
                    keptVis, keptPath = rec.hostVis, rec.path
                    drop(rec)
                    rec, pending = nil, nil
                    T.rebuilds = T.rebuilds + 1
                    if C.log then C.log.info("lobby buttons: a stand-in left the box (the game rebuilt it?); %d removed, new ones on the next tick", #left) end
                    return true
                end
            end
        end
        local sub = due and subsystem() or nil
        if sub and pending then
            local k = pending
            pending = nil
            local now = C.micros()
            if now - lastClick >= L.DEBOUNCE_US then
                lastClick = now
                T.clicks = T.clicks + 1
                local spec = L.SPEC[k]
                local okC, ret = pcall(function() return sub[spec.call](sub) end)
                if C.log then C.log.info("lobby buttons: %s clicked: %s returned %s", k, spec.call, okC and tostring(ret) or ("raised " .. firstLine(ret))) end
                if not okC then C.warnOnce("lobby call " .. k, "lobby buttons: %s:%s failed: %s", L.SUBSYSTEM, spec.call, firstLine(ret)) end
                if okC and ret == false then
                    local okE, e = pcall(function() return sub:GetMenuError() end)
                    if C.log then C.log.info("lobby buttons: %s refused (GetMenuError %s)", spec.call, okE and tostring(e) or "unreadable") end
                end
                n = 0 -- read the new state at once
            end
        end
        if sub then
            local st, bad = readState(sub)
            if not st then
                C.warnOnce("lobby state", "lobby buttons: %s:%s could not be read; the stand-ins keep their last state", L.SUBSYSTEM, tostring(bad))
            else
                local plan = L.plan(st)
                local box = host and (function() local okP, p = pcall(C.call0, host, "GetParent") return okP and C.valid(p) and p or nil end)() or nil
                for _, k in ipairs(L.KEYS) do
                    local g = box and childNamed(box, rec.names[k]) or nil
                    local p = plan[k]
                    if g and C.attached(g, env.menu) then
                        local text = S.pick(p.leave and L.SPEC[k].leave or L.SPEC[k].label)
                        if rec.label[k] ~= text then
                            rec.label[k] = text
                            setText(g, text, env.menu)
                        end
                        if rec.shown[k] ~= p.show then
                            rec.shown[k] = p.show
                            pcall(function() g:SetVisibility(p.show and 0 or L.COLLAPSED) end)
                            changed = true
                        end
                        if rec.enabled[k] ~= p.enabled then
                            rec.enabled[k] = p.enabled
                            pcall(function() g:SetIsEnabled(p.enabled) end)
                        end
                    end
                end
            end
        end
        return changed
    end)
    if not ok then
        T.failures = T.failures + 1
        C.warnOnce("lobby sync", "lobby buttons: the tick failed: %s", firstLine(res))
        return false
    end
    return res == true
end

function L.stats()
    local o = { installed = rec ~= nil }
    for k, v in pairs(T) do o[k] = v end
    return o
end
function L._rec() return rec end
function L._reset() rec, pending, lastClick, n, keptVis, keptPath, dropped = nil, nil, 0, 0, nil, nil, {} end
function L._kept() return keptVis, keptPath end
return L
