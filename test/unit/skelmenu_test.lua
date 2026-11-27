-- Unit tests for game update V8.3 story 6, outside the game: the SkelTest menu scenario's fingerprint() and sevAfter()
-- fail cleanly without an entry (on V8.3 before the fix, fingerprint(nil) and sevAfter(nil, ...) threw Lua errors:
-- main.lua "attempt to index a nil value (upvalue 't')" and "attempt to perform arithmetic on a nil value (upvalue
-- 'since')"). Both functions are loaded from the scenario's own source text, so this tests the code the VM runs.
-- Run from the repo root with any standalone Lua 5.3 or 5.4:  lua test/unit/skelmenu_test.lua
local ROOT = (arg and arg[0] or ""):match("^(.*)[/\\]test[/\\]unit[/\\][^/\\]+$") or "."

local pass, fail = 0, 0
local function ok(cond, name, detail)
    if cond then pass = pass + 1 else fail = fail + 1; print("FAIL " .. name .. (detail ~= nil and (" -- " .. tostring(detail)) or "")) end
end

local f = assert(io.open(ROOT .. "/test/SkelTest/Scripts/main.lua", "r"))
local src = f:read("a")
f:close()

-- One local function's text: from its header to the first "end" at the header's own indentation.
local function extract(name)
    local indent, s = src:match("\n([ ]*)local function " .. name .. "%(")
    if not indent then return nil end
    local a = src:find("\n" .. indent .. "local function " .. name .. "%(", 1)
    local b = src:find("\n" .. indent .. "end\n", a + 1, true)
    return b and src:sub(a + 1, b + #indent + 4) or nil, s
end

-- fingerprint: only its nil branch runs here; the rest of its upvalues are stubs that must not be reached.
local fpSrc = extract("fingerprint")
ok(fpSrc ~= nil, "fingerprint found in SkelTest main.lua")
local COPY_PROPS = { "Button Type Selection", "Style" }
local env = setmetatable({
    v = function(o) return o ~= nil end,
    COPY_PROPS = COPY_PROPS,
    prop = function() error("prop reached on a nil widget") end,
}, { __index = _G })
local chunk = fpSrc and load(fpSrc .. "\nreturn fingerprint", "=fingerprint", "t", env)
local fingerprint = chunk and chunk()
local okF, fp = pcall(fingerprint or error, nil)
ok(okF and type(fp) == "table", "fingerprint(nil) returns a table, no Lua error", fp)
ok(okF and fp["text.Color"] == "nil" and fp.Style == "nil" and fp.desired == "nil", "fingerprint(nil): every key reads \"nil\"")

-- sevAfter: a nil since gives a waiter that is false (the step that sets it never ran); a number still scans MM.sev.
local saSrc = extract("sevAfter")
ok(saSrc ~= nil, "sevAfter found in SkelTest main.lua")
local MM = { sev = { { event = "closed", id = "A", reason = "close" } } }
local chunk2 = saSrc and load(saSrc .. "\nreturn sevAfter", "=sevAfter", "t", setmetatable({ MM = MM }, { __index = _G }))
local sevAfter = chunk2 and chunk2()
local okS, w = pcall(sevAfter or error, nil, "closed", "A", "close")
local okW, r = pcall(okS and w or error)
ok(okS and okW and r == false, "sevAfter(nil, ...) waits false, no Lua error", tostring(w) .. " " .. tostring(r))
ok(sevAfter and sevAfter(0, "closed", "A", "close")() == true and sevAfter(1, "closed", "A", "close")() == false, "sevAfter with a number unchanged")

print(string.format("skelmenu_test: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
