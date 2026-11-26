-- <Core>SkelTest's part for core story 63 (weak handles never crash the game), loaded by main.lua's buildBadInput with
-- dofile (main.lua is at Lua's 200-locals limit). Takes main.lua's helpers and returns:
--   beforeTravel(phase)  300 handles to the current world's actors and components, taken just before travel
--   afterTravel(phase)   in the new world: every one of those handles derefs to nil
--   cases(phase)         the stress cases, each a CASE line counted in the summary:
--     deep      a TextBlock nested 60 deep under 1000-character names (a ~60 KB soft-path sub-path) with no serial
--               number yet: a handle that derefs to it (before the fix UE4SS's serial allocation over-read that path
--               and crashed the game here)
--     many      500 fresh TextBlocks referenced, dereferenced and freed in one tick: 500 distinct handles, each to its own
--     destroyed an actor after K2_DestroyActor (Garbage, not yet collected): Ref refuses "(being destroyed)"; a handle
--               taken before derefs to nil
--     gc        50 unheld TextBlocks under /Engine/Transient, a forced garbage collection: every handle derefs to nil,
--               while a handle to a held object still resolves
-- Keeps no UObject across steps: only handles, addresses and counts.
return function(X)
    local RS = {}
    local case, E, step, CORE, say = X.case, X.E, X.step, X.CORE, X.say
    local function REF(a) return _G[CORE .. "_Ref"](a) end
    local function DEREF(h) return _G[CORE .. "_Deref"](h) end
    local function FREE(h) return _G[CORE .. "_RefFree"](h) end
    local function v(o) return o ~= nil and o:IsValid() end
    local function addr(o) return o:GetAddress() end
    local function ksl() return StaticFindObject("/Script/Engine.Default__KismetSystemLibrary") end
    local function textBlock() return StaticFindObject("/Script/UMG.TextBlock") end
    local seq = 0
    local function uniq(prefix) seq = seq + 1 return prefix .. seq end

    -- Refs every object, derefs every handle, frees them all; how many derefs returned their own object.
    local function refDerefFree(objs)
        local hs, distinct, same = {}, {}, 0
        for i, o in ipairs(objs) do hs[i] = REF(addr(o)) end
        local nDistinct = 0
        for _, h in ipairs(hs) do if not distinct[h] then distinct[h] = true nDistinct = nDistinct + 1 end end
        for i, h in ipairs(hs) do
            local back = DEREF(h)
            if back ~= nil and addr(back) == addr(objs[i]) then same = same + 1 end
        end
        for _, h in ipairs(hs) do FREE(h) end
        return #hs, nDistinct, same
    end

    -- ------------------------------------------------------------------ map change
    local T = {}
    function RS.beforeTravel(phase)
        step(phase .. ": refstress 300 handles before travel", function()
            T.handles, T.from = {}, phase
            local world = X.pc():GetWorld():GetFullName():match("/Game/[^ :]+") or "?"
            local map = world:match("^[^%.]+") or world
            for _, kind in ipairs({ "Actor", "ActorComponent" }) do
                for _, o in ipairs(FindAllOf(kind) or {}) do
                    if #T.handles >= 300 then break end
                    if v(o) then
                        local ok, p = pcall(function() return o:GetFullName() end)
                        if ok and p:find(map, 1, true) and not p:find("Default__", 1, true) then
                            local okR, h = pcall(REF, addr(o))
                            if okR then T.handles[#T.handles + 1] = h end
                        end
                    end
                end
            end
            -- the menu has fewer than 300 (291 in the VM, V8.2.3): the rest are TextBlocks inside the world
            local found = #T.handles
            local w = X.pc():GetWorld()
            local base = uniq("NucleusRefWorld")
            for i = 1, 300 - found do
                local o = StaticConstructObject(textBlock(), w, FName(base .. "_" .. i))
                if v(o) then T.handles[#T.handles + 1] = REF(addr(o)) end
            end
            T.map = map
            say("REFSTRESS %s took %d handles to %s's objects before travel (%d actors and components, %d TextBlocks in the world)", phase, #T.handles, map,
                found, #T.handles - found)
        end)
    end

    function RS.afterTravel(phase)
        step(phase .. ": refstress handles after travel", function()
            local live = 0
            for _, h in ipairs(T.handles or {}) do if DEREF(h) ~= nil then live = live + 1 end end
            case(phase .. ".refstress-travel", string.format("%d handles to %s objects taken before travel, deref in the new world", #(T.handles or {}), tostring(T.map)),
                function() return #(T.handles or {}), live end,
                E.ret("300 handles, 0 still resolving", function(r) return r[1] == 300 and r[2] == 0 end))
            for _, h in ipairs(T.handles or {}) do FREE(h) end
            T.handles = nil
        end)
    end

    -- ------------------------------------------------------------------ the cases
    function RS.cases(phase)
        local P = phase .. ".refstress-"
        step(phase .. ": refstress deep long path", function()
            case(P .. "deep", CORE .. "_Ref(<TextBlock 60 deep under 1000-character names, ~60 KB sub-path, no serial yet>)", function()
                local cls, outer = textBlock(), StaticFindObject("/Engine/Transient")
                local chain = {}
                for i = 1, 60 do
                    local name = string.format("NucleusRefDeep%s_%02d_", uniq(""), i)
                    name = name .. string.rep("x", 1000 - #name)
                    outer = StaticConstructObject(cls, outer, FName(name))
                    if not v(outer) then error("could not make level " .. i) end
                    chain[i] = outer
                end
                local deepest = chain[60]
                local plen = #deepest:GetFullName()
                local h = REF(addr(deepest))
                local back = DEREF(h)
                local same = back ~= nil and addr(back) == addr(deepest)
                FREE(h)
                -- every level gets its own first handle too (each with a long sub-path)
                local n, distinct, all = refDerefFree(chain)
                return same, plen, n, distinct, all
            end, E.ret("true, a path over 59000 bytes, 60 distinct handles each to its own object", function(r)
                return r[1] == true and r[2] > 59000 and r[3] == 60 and r[4] == 60 and r[5] == 60
            end))
        end)
        step(phase .. ": refstress 500 in one tick", function()
            case(P .. "many", "500 fresh TextBlocks: " .. CORE .. "_Ref, _Deref, _RefFree in one tick", function()
                local cls, outer = textBlock(), StaticFindObject("/Engine/Transient")
                local objs = {}
                local base = uniq("NucleusRefMany")
                for i = 1, 500 do
                    local o = StaticConstructObject(cls, outer, FName(base .. "_" .. i))
                    if not v(o) then error("could not make object " .. i) end
                    objs[i] = o
                end
                return refDerefFree(objs)
            end, E.ret("500 handles, 500 distinct, 500 deref to their own object", function(r) return r[1] == 500 and r[2] == 500 and r[3] == 500 end))
        end)
        step(phase .. ": refstress destroyed actor", function()
            local cls = StaticFindObject("/Script/Engine.Actor")
            local a = X.pc():GetWorld():SpawnActor(cls, { X = 0, Y = 0, Z = -60000 }, { Pitch = 0, Yaw = 0, Roll = 0 })
            if not v(a) then
                case(P .. "destroyed-spawn", "spawn a plain Actor", function() error("SpawnActor returned nothing") end, E.none)
                return
            end
            local at = addr(a)
            local h = REF(at)
            local before = DEREF(h) ~= nil
            a:K2_DestroyActor()
            case(P .. "destroyed-ref", string.format("%s_Ref(0x%X) [actor after K2_DestroyActor, not yet collected]", CORE, at), function() return REF(at) end,
                E.err("(being destroyed)"))
            case(P .. "destroyed-deref", CORE .. "_Deref(<handle taken before K2_DestroyActor>)", function() return before, DEREF(h) end,
                E.ret("true, then nil", function(r) return r[1] == true and r.n == 2 and r[2] == nil end))
            FREE(h)
        end)
        step(phase .. ": refstress gc", function()
            local cls, outer = textBlock(), StaticFindObject("/Engine/Transient")
            T.gc = {}
            local base = uniq("NucleusRefGc")
            for i = 1, 50 do
                local o = StaticConstructObject(cls, outer, FName(base .. "_" .. i))
                if v(o) then T.gc[#T.gc + 1] = REF(addr(o)) end
            end
            -- a control that stays: the game instance (held by the engine)
            local gi = X.GS():GetGameInstance(X.pc())
            T.gcHeld = v(gi) and REF(addr(gi)) or nil
            ksl():CollectGarbage()
            return X.after(2), 5, "gc"
        end)
        step(phase .. ": refstress gc check", function()
            local live = 0
            for _, h in ipairs(T.gc or {}) do if DEREF(h) ~= nil then live = live + 1 end end
            local held = T.gcHeld ~= nil and DEREF(T.gcHeld) ~= nil
            case(P .. "gc", "50 unheld TextBlocks after a forced garbage collection, and the game instance", function() return #(T.gc or {}), live, held end,
                E.ret("50 handles, 0 resolving, the game instance's still resolving", function(r) return r[1] == 50 and r[2] == 0 and r[3] == true end))
            for _, h in ipairs(T.gc or {}) do FREE(h) end
            if T.gcHeld then FREE(T.gcHeld) end
            T.gc, T.gcHeld = nil, nil
        end)
    end

    return RS
end
