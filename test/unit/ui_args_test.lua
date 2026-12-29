-- Core story 83: every core.ui function refuses extra arguments. Loops over features.lua's UI table (never over a list
-- of its own) and calls the functions buildUi returns, over the real modules with a stubbed engine: one argument more
-- than a function accepts gets its count error, before any element is read or written. A new function needs nothing
-- here unless it has a `...` and accepts more than its named parameters: then a row in MORE, or this test fails on it.
-- Run from the repo root:  lua test/unit/ui_args_test.lua   (texlua.exe works)
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."
package.preload["nucleus.version"] = function() return { name = "Nucleus", version = "0.8.0", floor = "0.1.0" } end
table.insert(package.searchers, 2, function(name)
    local rest = name:match("^nucleus%.(.+)$")
    if not rest then return nil end
    local path = ROOT .. "/lua/pkg/" .. rest:gsub("%.", "/") .. ".lua"
    local f = io.open(path, "r")
    if not f then return "\n\tno file " .. path end
    f:close()
    return assert(loadfile(path)), path
end)

-- Just enough of UE4SS for the modules to load; no function under test gets as far as using any of it.
ModRef = { GetSharedVariable = function() return nil end, SetSharedVariable = function() end }
function RegisterHook() return 1, 1 end
function NotifyOnNewObject() end
function FindAllOf() return nil end
function StaticFindObject() return nil end
function FName(s) return s end
function FText(s) return { s = s } end
function LoopInGameThreadWithDelay() return 1 end
function CancelDelayedAction() end
function ExecuteInGameThread() end
function ExecuteInGameThreadWithDelay() end
function LoopAsync() end

local n, fails = 0, 0
local function ok(cond, name, detail)
    n = n + 1
    if not cond then fails = fails + 1; print("FAIL " .. name .. (detail ~= nil and (": " .. tostring(detail)) or "")) end
end

local F = require("nucleus.features")
local U = { common = require("nucleus.ui.common") }
local C = U.common
for _, e in ipairs(F.UI) do
    local okM, m = pcall(require, "nucleus.ui." .. e[2])
    ok(okM, "module nucleus.ui." .. e[2] .. " loads", m)
    if okM then U[e[2]] = m end
end

-- Any read or write of an element (or of an options table) is recorded, even if the function under test catches it.
local touched = false
local function guarded()
    local function raise() touched = true; error("touched an element", 0) end
    return setmetatable({}, { __index = raise, __newindex = raise, __len = raise, __pairs = raise })
end
local realElement = C.element
C.element = function() return guarded() end

local ui, missing = F.buildUi(U)
ok(#missing == 0, "buildUi builds every function", table.concat(missing, ", "))
local function get(path)
    local t = ui
    for part in path:gmatch("[^.]+") do t = t and t[part] end
    return t
end

C.bind{ mod = "ArgsTest", log = { info = function() end, warn = function() end, error = function() end,
    debug = function() end } }

-- What a `...` function accepts beyond its named parameters.
local MORE = {}
local function more(max, ...) for _, p in ipairs({ ... }) do MORE[p] = max end end
more(1, "debug.device", "elements")
more(3, "slider.setDefault", "game.tabs.setBadge", "game.grid.setMarker", "tabs.setBadge", "tabs.setDisabled",
    "game.worldTabs.setBadge", "game.worldTabs.setMarker", "dropdown.setOptions", "badge.set")
more(2, "text.setTooltip", "button.setTooltip", "image.setTooltip", "checkbox.setTooltip", "choice.setTooltip",
    "slider.setTooltip", "textbox.setTooltip", "button.setSelected", "row.setLabel", "row.setHelp", "row.setLocked",
    "row.setLabelAlign", "row.setMarker", "slider.set", "textbox.set", "game.tabs.select", "game.tabs.setKeys",
    "game.grid.marker", "tabs.select", "tabs.setKeys", "hints.set", "notice.set", "notice.setVisible",
    "game.worldTabs.select", "game.worldTabs.setKeys", "dropdown.set", "dropdown.setEnabled", "dropdown.setVisible",
    "filterline.set", "filterline.setVisible", "badge.setVisible", "progress.set", "progress.setVisible",
    "spinner.setVisible")

-- The call's arguments: each named parameter by its name, the rest nil.
local function argFor(name)
    if name == "fn" then return function() end end
    if name == "token" then return 1 end
    if name == "host" then return "createServer" end
    return guarded()
end

local function call(path, f, names, count)
    local args = {}
    for i = 1, math.min(count, #names) do args[i] = argFor(names[i]) end
    touched = false
    local okC, err = pcall(f, table.unpack(args, 1, count))
    return okC, tostring(err)
end
local function isCountError(path, okC, err, count)
    local prefix = "nucleus.ui." .. path .. ": expected "
    return not okC and err:sub(1, #prefix) == prefix and err:match(", got " .. count .. "$") ~= nil
end

local calls = 0
for _, e in ipairs(F.UI) do
    local path, mod, fn = e[1], e[2], e[3]
    local f, raw = get(path), U[mod] and U[mod][fn]
    if f and raw then
        local info = debug.getinfo(raw, "u")
        local names = {}
        for k = 1, info.nparams do names[k] = debug.getlocal(raw, k) end
        calls = calls + 1
        if not info.isvararg then
            local count = info.nparams + 1
            local okC, err = call(path, f, names, count)
            ok(isCountError(path, okC, err, count), path .. ": one argument too many gets the count error", err)
            ok(not touched, path .. ": refused before an element is read or written")
        else
            local max = MORE[path] or info.nparams
            local lowest
            for count = 12, 0, -1 do
                local okC, err = call(path, f, names, count)
                if not isCountError(path, okC, err, count) then break end
                ok(not touched, path .. ": refused with " .. count .. " arguments before an element is read or written")
                lowest = count
            end
            ok(lowest == max + 1, path .. ": accepts at most " .. max .. " arguments",
                lowest and ("lowest refused count is " .. lowest) or "12 arguments get no count error")
        end
    end
end
ok(calls == #F.UI, "every function in features.UI was called", calls .. " of " .. #F.UI)

-- A bad handle and an extra argument: the count is reported, not the handle (the real C.element, a forged handle first).
C.element = realElement
for _, e in ipairs(F.UI) do
    local path, f, raw = e[1], get(e[1]), U[e[2]] and U[e[2]][e[3]]
    if f and raw then
        local info = debug.getinfo(raw, "u")
        local max = info.isvararg and (MORE[path] or info.nparams) or info.nparams
        local first = debug.getlocal(raw, 1)
        local args = {}
        args[1] = (first == "fn" or first == "token" or first == "host") and argFor(first) or {}
        if debug.getlocal(raw, 2) == "fn" then args[2] = argFor("fn") end
        local okC, err = pcall(f, table.unpack(args, 1, max + 1))
        ok(isCountError(path, okC, tostring(err), max + 1), path .. ": bad handle and an extra argument gets the count error", err)
    end
end
C.element = function() return guarded() end

-- ---------------------------------------------------------------- the story's matrix
local function says(name, want, f, ...)
    touched = false
    local okC, err = pcall(f, ...)
    ok(not okC and err == want, name, okC and "no error" or err)
    ok(not touched, name .. ": nothing read or written")
end
says("an extra argument", "nucleus.ui.button.create: expected 1 argument (opts), got 2", ui.button.create, guarded(), 1)
says("a trailing nil counts", "nucleus.ui.button.setVisible: expected 2 arguments (h, visible), got 3",
    ui.button.setVisible, guarded(), false, nil)
says("no arguments allowed", "nucleus.ui.text.stats: expected 0 arguments, got 1", ui.text.stats, nil)
says("a claimed but missing check", "nucleus.ui.text.set: expected 2 arguments (h, text), got 3", ui.text.set, guarded(), "x", 1)
says("a removed handle and an extra argument", "nucleus.ui.button.remove: expected 1 argument (h), got 2",
    ui.button.remove, guarded(), 1)
says("a bad handle and an extra argument: the count is reported",
    "nucleus.ui.game.tabs.selected: expected 1 argument (handle), got 2", ui.game.tabs.selected, {}, 1)

-- Fewer or exact arguments go through unchanged, results and all; a `...` function is left as it is.
do
    local seen
    local function two(a, b) seen = { a, b } return "r1", "r2" end
    local w = F.exact("t.two", two, C)
    local r1, r2 = w(1)
    ok(seen[1] == 1 and seen[2] == nil and r1 == "r1" and r2 == "r2", "exact: fewer arguments reach the function")
    w(1, 2)
    ok(seen[2] == 2, "exact: the exact count reaches the function")
    local function va(...) return select("#", ...) end
    ok(F.exact("t.va", va, C) == va, "exact: a function with ... is returned as it is")
end

-- Off the game thread and before connect say so first, also with extra arguments: every function, as one with `...`
-- checks itself and has to keep the order (the full review of story 83 found one that didn't).
do
    local function everyFunction(what, want)
        for _, e in ipairs(F.UI) do
            local path, f, raw = e[1], get(e[1]), U[e[2]] and U[e[2]][e[3]]
            if f and raw then
                local info = debug.getinfo(raw, "u")
                local names = {}
                for k = 1, info.nparams do names[k] = debug.getlocal(raw, k) end
                local max = info.isvararg and (MORE[path] or info.nparams) or info.nparams
                local okC, err = call(path, f, names, max + 1)
                ok(not okC and err == want(path), path .. ": " .. what .. " comes before an extra argument", err)
            end
        end
    end
    Nucleus_Deref = function() error("Nucleus_Deref refused: called off the game thread", 0) end
    everyFunction("off the game thread", function(p) return "nucleus.ui." .. p .. " called off the game thread" end)
    Nucleus_Deref = nil
    C.bound = false
    everyFunction("before connect", function(p) return "nucleus.ui: " .. p .. " called before connect" end)
    C.bound = true
    Nucleus_Deref = function() error("Nucleus_Deref refused: called off the game thread", 0) end
    says("off the game thread", "nucleus.ui.text.stats called off the game thread", ui.text.stats, 1)
    Nucleus_Deref = nil
    C.bound = false
    says("before connect", "nucleus.ui: text.stats called before connect", ui.text.stats, 1)
    C.bound = true
end

print(string.format("ui_args_test: %d checks, %d failed, %d functions", n, fails, calls))
os.exit(fails == 0 and 0 or 1)
