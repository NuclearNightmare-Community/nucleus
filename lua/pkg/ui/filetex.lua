-- Core story 50 (UI-19, CAP-15): images from files. Internal; image.lua is the public side.
--
-- A source { file = <path in the dependent's own mod folder> } or { cache = <sha256> } (core's download cache,
-- ue4ss/<Core>Data/downloads/<sha256>.png), each with optional bounds maxBytes (1..2097152, default 262144), minPx and
-- maxPx (1..2048; maxPx default 512, minPx default min(64, maxPx)). The native <Core>_ImageFile checks the file (path
-- rule, links, size, a strict PNG check) and writes a canonical copy into core's own ue4ss/<Core>Data/images/; only that
-- copy reaches the engine, through KismetRenderingLibrary:ImportFileAsTexture2D. Never inside a hook: there the
-- import waits for the next UI tick (image.lua's I._later), like a cached texture miss.
--
-- One cache per Lua state: key = where (the dependent's folder or ":cache") + the normalized lowercase path + the
-- bounds. An entry holds the outcome (ok, or failed and why), the staged path and size, a weak handle to the imported
-- texture and its user count. Every element using the source is one user; a source change or a remove drops the use;
-- at zero the handle is freed and the entry dropped (a failed entry is checked again only then). Two elements on one
-- file share one texture. A failure gives image.lua's placeholder and one WARN per Lua state per file and reason.
local BASE = (...):gsub("%.ui%.filetex$", "")
local C = require(BASE .. ".ui.common")
local A = require(BASE .. ".ui.assets")

local FT = {}
FT.MAX_BYTES, FT.DEF_BYTES = 2097152, 262144
FT.MAX_PX, FT.DEF_MAX_PX, FT.DEF_MIN_PX = 2048, 512, 64
FT.KRL = "/Script/Engine.Default__KismetRenderingLibrary"
FT.BAD_PATH = "not a relative path inside your mod folder"
FT.BAD_CACHE = "not a cache name (64 hex digits)"
FT.NO_DECODE = "the engine could not decode it"
FT.stats = { checks = 0, imports = 0, hits = 0 }

-- ---------------------------------------------------------------- the path rule (the native checks it again)

local RESERVED = { con = true, prn = true, aux = true, nul = true }
for i = 1, 9 do RESERVED["com" .. i] = true; RESERVED["lpt" .. i] = true end

-- The normalized path ("/" separators, lower case: the cache key) of a caller's relative path, or nil when it breaks
-- the rule; keepCase: the caller's segments as written, joined with "/" (what the native opens):
-- 1..240 bytes; segments split on "/" or "\", 1..8 of them, each non-empty, of [A-Za-z0-9 _.-], not "." or "..", not
-- ending in "." or a space, not a reserved device name (with or without extension); the last ends in ".png".
function FT.normPath(s, keepCase)
    if type(s) ~= "string" or #s < 1 or #s > 240 then return nil end
    local segs, start = {}, 1
    while true do
        local i = s:find("[/\\]", start)
        local seg = s:sub(start, (i or #s + 1) - 1)
        if seg == "" or seg == "." or seg == ".." or not seg:find("^[A-Za-z0-9 _%.%-]+$") then return nil end
        local last = seg:sub(-1)
        if last == "." or last == " " then return nil end
        local base = (seg:match("^[^.]*")):gsub(" +$", ""):lower()
        if RESERVED[base] then return nil end
        segs[#segs + 1] = keepCase and seg or seg:lower()
        if #segs > 8 then return nil end
        if not i then break end
        start = i + 1
    end
    local leaf = segs[#segs]
    if #leaf < 5 or leaf:sub(-4):lower() ~= ".png" then return nil end
    return table.concat(segs, "/")
end

-- A cache name: 64 hex digits, lower-cased; nil otherwise.
function FT.normCache(s)
    if type(s) ~= "string" or #s ~= 64 or not s:find("^%x+$") then return nil end
    return s:lower()
end

-- ---------------------------------------------------------------- the cache

local entries = {} -- key -> entry
local function where() return C.folder end

-- A caller's string for a WARN line: printable ASCII only, cut at 64 characters.
local function shown(v)
    local s = tostring(v):sub(1, 64):gsub("[^%w%p ]", "?")
    return s .. (#tostring(v) > 64 and "..." or "")
end

local function keyOf(src)
    local w = src.cache and ":cache" or (where() or "?")
    local p = src.cache and (FT.normCache(src.cache) or src.cache) or (FT.normPath(src.file) or src.file)
    return string.format("%s|%s|%d|%d|%d", w, p, src.maxBytes, src.minPx, src.maxPx)
end

local function warn(entry, id)
    C.warnOnce("imgfile:" .. entry.key .. ":" .. tostring(entry.reason),
        "image '%s': %s '%s' can't be shown (%s); showing a placeholder", id, entry.what, entry.shownPath, entry.reason)
end

-- Runs the check for a new entry: the path rule here, then the native (which checks it again and the file).
local function check(entry, src)
    local name, w
    if src.cache then
        name, w = FT.normCache(src.cache), ":cache"
        if not name then entry.reason = FT.BAD_CACHE return end
    else
        name, w = FT.normPath(src.file, true), where()
        if not name then entry.reason = FT.BAD_PATH return end
        if not w then entry.reason = "your mod folder is unknown" return end
    end
    local native = _G[C.NAME .. "_ImageFile"]
    if type(native) ~= "function" then entry.reason = C.NAME .. "'s native part has no image support (is main.dll current?)" return end
    FT.stats.checks = FT.stats.checks + 1
    local ok, a, b, c, d = pcall(native, w, name, src.maxBytes, src.minPx, src.maxPx)
    if not ok then entry.reason = "the check failed: " .. (tostring(a):match("^[^\n]*")) return end
    if a == true and type(b) == "string" then
        entry.ok, entry.staged, entry.w, entry.h = true, b, c, d
    else
        entry.reason = type(b) == "string" and b or "the check gave no reason"
    end
end

-- Takes el's use of src (a validated file or cache source), dropping its use of another one first. Never raises.
function FT.acquire(el, src, id)
    local key = keyOf(src)
    if el.fileKey == key then return end
    FT.release(el)
    local e = entries[key]
    if not e then
        e = { key = key, users = 0, what = src.cache and "cache" or "file", shownPath = shown(src.cache or src.file) }
        entries[key] = e
        local ok, err = pcall(check, e, src)
        if not ok then e.ok, e.reason = false, "the check failed: " .. (tostring(err):match("^[^\n]*")) end
    end
    e.users = e.users + 1
    el.fileKey = key
    if not e.ok then warn(e, id or el.id or "?") end
end

-- Core story 58: el's use of a copy the native already checked and staged (<Core>_PadGlyph: Steam's glyph PNG in
-- ue4ss/<Core>Data/images), the internal source kind "pad". No check here: the entry is ok from the start, shared by every
-- element on the same staged path; the import, the deferral inside hooks and the release are the file sources' own.
-- Never raises.
function FT.acquirePad(el, staged, w, h)
    local key = "pad|" .. tostring(staged)
    if el.fileKey == key then return end
    FT.release(el)
    local e = entries[key]
    if not e then
        e = { key = key, users = 0, what = "pad glyph", shownPath = shown(staged), ok = true, staged = staged, w = w, h = h }
        entries[key] = e
    end
    e.users = e.users + 1
    el.fileKey = key
end

-- Drops el's use; at zero users the texture's handle is freed and the entry dropped. Never raises.
function FT.release(el)
    local key = el.fileKey
    if not key then return end
    el.fileKey = nil
    local e = entries[key]
    if not e then return end
    e.users = e.users - 1
    if e.users <= 0 then
        if e.ref then pcall(C.free, e.ref) end
        e.ref = nil
        entries[key] = nil
    end
end

function FT.entryOf(el) return el.fileKey and entries[el.fileKey] or nil end

-- The texture for el's file source: tex | nil, "pending" (inside a hook: the next UI tick imports it) | nil, "failed",
-- reason. w: the element's live widget (the import's world context).
function FT.texture(el, w)
    local e = FT.entryOf(el)
    if not e then return nil, "failed", "no source" end
    if not e.ok then return nil, "failed", e.reason end
    if e.ref then
        local okD, o = pcall(C.deref, e.ref)
        if okD and o then FT.stats.hits = FT.stats.hits + 1 return o end
        pcall(C.free, e.ref)
        e.ref = nil
    end
    if A.hooked() then return nil, "pending" end
    local ok, tex = pcall(function()
        local lib = C.found(FT.KRL)
        if not lib then error("KismetRenderingLibrary is not there", 0) end
        C.count()
        return lib:ImportFileAsTexture2D(w, e.staged)
    end)
    FT.stats.imports = FT.stats.imports + 1
    if not ok or not C.valid(tex) then
        e.ok, e.reason = false, FT.NO_DECODE
        warn(e, el.id)
        return nil, "failed", e.reason
    end
    if C.ref then
        local okR, h = pcall(C.ref, tex)
        if okR then e.ref = h end
    end
    return tex
end

-- Unit tests and the image scenario: the number of entries, and a copy of each (key, users, ok, reason, staged, w, h,
-- ref).
function FT.count() local n = 0 for _ in pairs(entries) do n = n + 1 end return n end
function FT.list()
    local out = {}
    for k, e in pairs(entries) do out[#out + 1] = { key = k, users = e.users, ok = e.ok == true, reason = e.reason, staged = e.staged, w = e.w, h = e.h, ref = e.ref } end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end
function FT._reset() for k, e in pairs(entries) do if e.ref then pcall(C.free, e.ref) end entries[k] = nil end end

return FT
