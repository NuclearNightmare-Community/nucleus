-- core.net's host mod list (lobby sync story 1, Net-3): the HostMods wire format and the shared value. Pure (no UE4SS):
-- the one implementation the host (net/host.lua, before it writes), a client (net/host.lua, after it reads the net),
-- each dependent (net/client.lua, reading core's shared value) and the unit tests share.
--
-- HostMods (a replicated string on <Core>Net): comma-separated entries "<id>=<version>[/<netCompat>]@<scope>[#<KEYID>]".
-- KEYID (catalogs-by-url story 6, CAP-10) is the 16 upper-case hex digits of the key id of the added catalog the host
-- installed the mod from (core's own sources.json record); official mods carry no tag, so official entries read as before.
-- An older client (before this tag) rejects a tagged entry (one reject line) and so does not see that mod in the host's
-- list. The tag also shows the key ids of the host's added catalogs to every client in the lobby (public key ids; an
-- accepted trade-off). A tag is untrusted: exactly 16 [0-9A-F] digits or the entry is dropped; it is only ever compared
-- as a string with the receiver's own catalog ids. The part before the last "@" is a presence pair (net/presence.lua's parsePair: a normalized id, strict versions); scope
-- is exactly "both" or "host-plus" (a closed set). More than 32 entries or 8192 bytes rejects the whole list; a bad
-- entry is dropped and the rest kept; on a duplicate id the first wins.
--
-- The host lists its own local-list entries (net/players.lua) whose scope is both or host-plus; core's own entry
-- (scope client) is never listed (clients get the host's core version from CoreVersion).
--
-- The value core shares with its dependents (<core>.net.hostMods): "<status>|<coreVersion>|<HostMods>", status one of
-- self, host, waiting, version, rejected, no-world; coreVersion at most 32 characters of [A-Za-z0-9.+_-] or
-- "<n characters>"; HostMods only entries that passed decode.
local BASE = (...):gsub("%.net%.hostmods$", "")
local P = require(BASE .. ".net.presence")

local M = {}

M.SCOPE = { BOTH = "both", HOST_PLUS = "host-plus" }
-- The scopes that are listed (and accepted from the net).
M.LISTED = { both = true, ["host-plus"] = true }
-- The scopes net-mod's optional ";<scope>" takes (mod.json's scope values; "all" is retired).
M.MANIFEST = { client = true, host = true, ["host-plus"] = true, both = true }
M.MAX_ENTRIES = P.MAX_PAIRS
M.MAX_BYTES = P.MAX_REPORT
M.MAX_SCOPE = 9 -- "host-plus"
M.TAG_LEN = 16
M.MAX_TAG = 1 + M.TAG_LEN -- "#" and the key id
M.MAX_ENTRY = P.MAX_PAIR + 1 + M.MAX_SCOPE + M.MAX_TAG -- 251; 32 entries and 31 commas are 8,063 bytes, under 8,192
M.MAX_CORE_VERSION = 32
M.STATUS = { self = true, host = true, waiting = true, version = true, rejected = true, ["no-world"] = true }
M.MAX_SHARED = 16 + 1 + 32 + 1 + M.MAX_BYTES

local q = P.quote

-- checkScope(s) -> true | nil, why: one of net-mod's scopes (client, host, host-plus, both), exactly.
function M.checkScope(s)
    if type(s) ~= "string" then return nil, "scope must be a string, got " .. type(s) end
    if not M.MANIFEST[s] then return nil, "scope '" .. q(s) .. "' must be client, host, host-plus or both" end
    return true
end

-- isTag(t) -> true when t is exactly 16 upper-case hex digits (a catalog key id).
function M.isTag(t) return type(t) == "string" and #t == M.TAG_LEN and t:match("^[0-9A-F]+$") ~= nil end

-- encodeEntry(p) -> "<id>=<version>[/<netCompat>]@<scope>[#<KEYID>]" (p.catalog is written only when it is a key id;
-- "official" and anything else writes no tag)
function M.encodeEntry(p) return P.encodePair(p) .. "@" .. p.scope .. (M.isTag(p.catalog) and ("#" .. p.catalog) or "") end

-- encode(localList) -> HostMods string: the entries whose scope is both or host-plus, in list order (core's own
-- entry, with no scope, is never one of them).
function M.encode(list)
    local out = {}
    for _, p in ipairs(list or {}) do
        if type(p) == "table" and M.LISTED[p.scope] then out[#out + 1] = M.encodeEntry(p) end
    end
    return table.concat(out, ",")
end

-- parseEntry(e) -> { id, version, netCompat, scope, catalog? } | nil, why
function M.parseEntry(e)
    if type(e) ~= "string" then return nil, "an entry must be a string" end
    if #e > M.MAX_ENTRY then return nil, string.format("entry is %d bytes, cap %d", #e, M.MAX_ENTRY) end
    local pair, scope = e:match("^(.*)@([^@]*)$")
    if not pair then return nil, "entry '" .. q(e) .. "' has no '@<scope>'" end
    local tag
    local hash = scope:find("#", 1, true)
    if hash then
        tag = scope:sub(hash + 1)
        scope = scope:sub(1, hash - 1)
        if not M.isTag(tag) then return nil, "entry '" .. q(e) .. "': the catalog tag must be 16 upper-case hex digits" end
    end
    if not M.LISTED[scope] then return nil, "entry '" .. q(e) .. "': scope '" .. q(scope) .. "' is not both or host-plus" end
    local p, why = P.parsePair(pair)
    if not p then return nil, why end
    p.scope = scope
    p.catalog = tag
    return p
end

-- decode(s) -> list, rejects | nil, why. nil: the whole list was refused (not a string, over 8192 bytes or over 32
-- entries). rejects: { { key, why } } for dropped entries (key: the id when known, else "entry").
function M.decode(s)
    if type(s) ~= "string" then return nil, "HostMods is not a string (" .. type(s) .. ")" end
    if #s > M.MAX_BYTES then return nil, string.format("HostMods is %d bytes, cap %d", #s, M.MAX_BYTES) end
    local list, rejects = {}, {}
    if #s == 0 then return list, rejects end
    local _, commas = s:gsub(",", ",")
    if commas + 1 > M.MAX_ENTRIES then return nil, string.format("HostMods has %d entries, cap %d", commas + 1, M.MAX_ENTRIES) end
    local seen = {}
    for e in (s .. ","):gmatch("([^,]*),") do
        local p, why = M.parseEntry(e)
        if not p then
            rejects[#rejects + 1] = { key = "entry", why = why }
        elseif seen[p.id] then
            rejects[#rejects + 1] = { key = p.id, why = "duplicate id " .. p.id .. " (the first is kept)" }
        else
            seen[p.id] = true
            list[#list + 1] = p
        end
    end
    return list, rejects
end

-- coreVersion(raw, n) -> a short, safe form of a host's CoreVersion: "<n characters>" over 32 characters, otherwise the
-- string with anything outside [A-Za-z0-9.+_-] replaced by "?". n: its length (read before any copy), or nil.
function M.coreVersion(raw, n)
    n = n or (type(raw) == "string" and #raw or nil)
    if n ~= nil and n > M.MAX_CORE_VERSION then return "<" .. n .. " characters>" end
    if type(raw) ~= "string" then return "" end
    return (raw:gsub("[^%w%.%+_%-]", "?"))
end

-- encodeShared(status, coreVersion, hostMods) -> the shared value
function M.encodeShared(status, ver, mods)
    return tostring(status) .. "|" .. tostring(ver or "") .. "|" .. tostring(mods or "")
end

local function verOk(v)
    if v == "" then return true end
    if #v <= M.MAX_CORE_VERSION and v:match("^[%w%.%+_%-%?]+$") then return true end
    local n = v:match("^<(%d+) characters>$")
    return n ~= nil and #n <= 10
end

-- decodeShared(s) -> { status, coreVersion, list } | nil, why. Untrusted the same way (a dependent re-checks what core
-- shared): an unknown status, a bad core version or a refused list is an error; bad entries are dropped.
function M.decodeShared(s)
    if s == nil or s == "" then return { status = "no-world", coreVersion = "", list = nil } end
    if type(s) ~= "string" then return nil, "not a string" end
    if #s > M.MAX_SHARED then return nil, string.format("%d bytes, cap %d", #s, M.MAX_SHARED) end
    local status, ver, mods = s:match("^([%a%-]+)|([^|]*)|(.*)$")
    if not status or not M.STATUS[status] then return nil, "unknown status" end
    if not verOk(ver) then return nil, "bad core version" end
    local list = nil
    if status == "self" or status == "host" then
        local l, why = M.decode(mods)
        if not l then return nil, why end
        list = l
    end
    return { status = status, coreVersion = ver, list = list }
end

-- copyList(list) -> a fresh list of fresh items { id, version, netCompat?, scope, catalog? }
function M.copyList(list)
    local out = {}
    for i, p in ipairs(list or {}) do out[i] = { id = p.id, version = p.version, netCompat = p.netCompat, scope = p.scope, catalog = p.catalog } end
    return out
end

-- withCatalogs(list, catalogOf) -> the list itself when no entry gets a tag, else a fresh list of fresh items with
-- catalog = catalogOf[id] where that is a key id (anything else, "official" included, is no tag). Never mutates list.
function M.withCatalogs(list, catalogOf)
    if type(list) ~= "table" or type(catalogOf) ~= "table" then return list end
    local out
    for i, p in ipairs(list) do
        local k = type(p) == "table" and catalogOf[p.id] or nil
        if M.isTag(k) then
            out = out or M.copyList(list)
            out[i].catalog = k
        end
    end
    return out or list
end

-- catalogMap(rows) -> { [id] = keyId }: the added-catalog source of each installed row (core.catalog.installed()'s
-- rows). Rows that are not tables, have no string id, or whose catalog is not a key id are skipped.
function M.catalogMap(rows)
    local map = {}
    if type(rows) ~= "table" then return map end
    for _, r in ipairs(rows) do
        if type(r) == "table" and type(r.id) == "string" and M.isTag(r.catalog) then map[r.id] = r.catalog end
    end
    return map
end

-- tagger(installedFn) -> function(list) -> list with the catalog tags of the host's record. The record changes only
-- with an apply (a restart), so it is read once and again only when the list holds an id not seen before; a failed or
-- empty (but successful) read leaves them untagged. Ids count as seen only after a successful read (a table); a failed
-- read (an error, nil) keeps the previous map and is retried at the 20th call that needs it, not on every poll tick.
-- Never raises.
M.RETRY_CALLS = 20
function M.tagger(installedFn)
    local map, seen, wait = {}, {}, 0
    return function(list)
        if type(list) ~= "table" then return list end
        local fresh = false
        for _, p in ipairs(list) do
            if type(p) == "table" and type(p.id) == "string" and not seen[p.id] then fresh = true break end
        end
        if fresh then
            if wait > 0 then
                wait = wait - 1
            else
                local okR, rows = pcall(installedFn)
                if okR and type(rows) == "table" then
                    map = M.catalogMap(rows)
                    for _, p in ipairs(list) do
                        if type(p) == "table" and type(p.id) == "string" then seen[p.id] = true end
                    end
                else
                    wait = M.RETRY_CALLS - 1
                end
            end
        end
        return M.withCatalogs(list, map)
    end
end

return M
