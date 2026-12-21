-- core.catalog (Mod Manager v2 story 2; README "Catalog"): the signed mod catalog, fetched and verified by core's native
-- part on a background worker (native/src/catalog.cpp). Lua only starts jobs and reads their results: no crypto and no
-- HTTP here, and no loop of its own (the caller polls, for example from a LoopInGameThreadWithDelay it already runs).
-- Runs in any Lua state (a dependent's core.catalog, or require("<core>.catalog") directly); holds nothing. Never raises.
--
--   refresh([id])            -> job, or nil, reason
--       Starts fetching and verifying a catalog. With no id it is the official catalog (compiled into core; its index
--       may be schema 1, 2 or 3). With the key id of an added catalog (16 hex digits) it is that catalog, verified against
--       the key the player accepted for it (catalogs-by-url story 3). reason: "busy" (a job is queued or running), "data
--       folder unknown", "not added" (an id that is not an added catalog's), the store's problem when the file of added
--       catalogs is corrupt, "bad arguments: <why>" (an argument that is not a 16-hex-digit id string is refused), "native part missing", "error: <message>".
--       An added catalog's outcomes (poll): ok; re-keyed (signed by another key than the accepted one: refused, naming the
--       catalog, its earlier copy is not used); unreachable (when its last verified copy still verifies the payload holds
--       it with source = "copy"); the verifier's codes. Its ok payload is the official one's plus catalog_id,
--       catalog_name, catalog_owner, icon_file (a verified PNG's path, or nil) and icon_problem (a declared icon that
--       failed a check). Its revoked list applies to its own entries only.
--   list()                   -> { entry, ... }, or nil, reason                          (catalogs-by-url story 3)
--       The official catalog first, then the added ones: entry = { id, official, url, name, owner, key, accepted }. The
--       official flag comes only from core's compiled record, never from a name or icon a catalog declares. name and owner
--       are untrusted text (shown as plain text) and are the ones the player accepted; a refresh payload's catalog_name and
--       catalog_owner carry the catalog's current text. reason: "data folder unknown", the store's problem, "native part
--       missing", "error: <message>".
--   preview(url)             -> job, or nil, reason                                     (catalogs-by-url story 3)
--       Fetches the catalog at the player's own https URL and verifies it against the key its catalog block names. Keeps
--       nothing on disk; one preview stays pending in memory for accept (10 minutes). The URL is the text the player typed
--       (never one from another player). At most 1024 bytes pass the Lua check (else "bad arguments"); the native part then
--       refuses a URL over 256 bytes after trimming. reason: "bad url: <why>" (not https, no host, user info, query, fragment,
--       over 256 bytes, the official catalog), "busy", "data folder unknown", "bad arguments: <why>", "native part missing".
--       Payload of ok: { url, name, owner, key, fingerprint, serial, issued, packages, icon = { url, size, width, height }
--       | nil, details }.
--   accept(previewJob)       -> job, or nil, reason                                     (catalogs-by-url story 3)
--       Adds the catalog a finished ok preview showed, pinned to the key shown. reason: "no pending preview" (another job
--       number, a second accept, a stale preview), "already added", "16 catalogs are added", "official key", "busy",
--       "data folder unknown", "bad arguments: <why>". The job's outcome key-changed means the catalog is now signed by
--       another key, and changed that its name or owner differs from the preview's: nothing was added either way. A refusal
--       that can be fixed ("already added", "16 catalogs are added", "busy") keeps the pending preview; a wrong job number does
--       not touch it.
--   remove(id)               -> true, or nil, reason                                    (catalogs-by-url story 3)
--       Removes an added catalog (its entry, pinned key and files). reason: "not added", "official" (the official catalog
--       has no remove), "busy", "data folder unknown", "bad arguments: <why>".
--   installed()              -> { row, ... }, or nil, reason                          (catalogs-by-url story 4)
--       The mods under Mods/ and the catalog each came from: row = { folder, id, version, catalog = "official" | <16 upper-case
--       hex key id>, recorded = true | false (false: no record, read as official, which is what every mod installed before
--       this record existed is), state = "official" | "ok" | "unreachable" | "re-keyed" | "rejected" | "removed" |
--       "unknown" (what the last refresh of an added catalog said; "removed": the player removed it; "unknown": not
--       refreshed yet this session), catalog_name (untrusted text, an added catalog's accepted name), updates = true when
--       updates, installs over it and revocations may come from its catalog now (official, or an added catalog whose last
--       refresh was ok) }. Rows with no valid id are left out. Mods from a removed, unreachable or re-keyed catalog stay
--       installed and running: they only lose their updates (stage refuses them) and can still be uninstalled (unstage).
--       reason: "data folder unknown", the store's problem, "native part missing", "error: <message>".
--   resolve(target, catalogs, installed[, opts]) -> set, or nil, why, info       (catalogs-by-url story 4, CAP-9)
--       The install order for one mod and its dependencies, from the catalogs' verified indexes (pure Lua; core's native
--       stage checks every pair again against its own verified index): see the function. Never raises.
--   lobbyLookup(entries[, states]) -> rows, or nil, why                        (catalogs-by-url story 6, CAP-10)
--       Classifies the host's mod entries (core.net.hostMods() items, up to 32) against this player's own catalogs: official
--       (no tag), added (a catalog this player added; syncable through stage(id, version, catalog) while states[key id] is
--       "ok") or untrusted (a catalog this player has not added: reported with its key id as text, never fetched). Pure
--       Lua; the only native it reads is list(), and only when an entry carries a tag. why: "bad arguments: <why>",
--       "catalog list unavailable: <why>".
--   download(id, version[, catalog]) -> job, or nil, reason
--       Starts downloading one release file named by the last verified catalog (catalog: "official", the default, or an
--       added catalog's 16-hex key id; reason then also "catalog not refreshed" or "catalog <status>"). id and version are strings; nothing
--       else reaches the native part. reason: "busy", "no verified catalog", "not in the catalog", "too large",
--       "downloads folder full", "data folder unknown", "bad arguments: <why>", "native part missing",
--       "error: <message>" (for example an id the normalizer refuses).
--   icon(id, version)        -> job, or nil, reason                                   (Mod Manager v2 story 12)
--       Fetches the version's icon (the index's icon {url, sha256, size}) into core's download cache as
--       <Core>Data/downloads/<sha256>.png, with download's rules; core.ui.image's { cache = <sha256> } shows it. A file
--       already there with the right size and SHA-256 gives a job that is done at once (cached), even while another
--       job runs. reason: download's, plus "no icon" (the version has none). A revoked version: a done job, outcome
--       "revoked". Payload of ok: { id, version, sha256, size, file, cached = true | false }.
--   poll(job)                -> "running" | "done", result | nil, reason
--       result = { outcome = <code>, message = <text>, payload = <decoded table, or nil>, payloadError = <why, or nil> }.
--       outcome "ok" for success, else verify.ps1's codes and, for catalogs added by URL, re-keyed (a refresh signed by another key
--       than the one accepted), key-changed (an accept whose catalog is signed by another key than the previewed one) and changed
--       (an accept whose name or owner differs from the preview's) (bad-signature, unknown-key, serial-rollback, schema-too-new,
--       invalid-index, url-not-allowed, size-mismatch, hash-mismatch, revoked, error) and, for downloads, unreachable.
--       A refresh's ok payload: { source = "network" | "copy", base, index_issued, revoked_issued, details, index,
--       revoked }; a download's: { id, version, sha256, size, file }; a stage's: { txn, owners = { { id, version, name,
--       files, bytes }, ... }, ops }. reason: "unknown job", "evicted", "bad job", "native part missing", "error: <message>".
--   stage(list)              -> job, or nil, reason                                   (Mod Manager v2 story 5)
--       Stages an install of every (id, version) in list = { { id = <string>, version = <string>, catalog = <string> }, ... }
--       (catalog: "official", the default, or an added catalog's key id: each pair is resolved against that catalog only,
--       core and the Mod Manager only against the official one; an installed mod is updated only from the catalog it came
--       from and only while that catalog is usable: reasons "wrong-source: ...", "catalog-unavailable: ...", and the
--       outcomes wrong-source and not-official) (1 to 16, in
--       order: dependencies first) into the change core's helper applies when the game exits (core.apply): core's
--       native part downloads and verifies each release zip, reads it, maps its files to install-layout paths and
--       merges them into the staged plan. Only the ids and versions reach the native part; nothing from Lua becomes a
--       path, a name or a hash. Outcomes (poll): ok, not-in-catalog, not-a-mod, revoked, too-large, downloads-full,
--       size-mismatch, hash-mismatch, url-not-allowed, unreachable, bad-zip, bad-layout, name-mismatch, id-mismatch,
--       folder-in-use, downgrade, applying, interrupted, error. reason: "busy", "no verified index", "applying",
--       "interrupted", "data folder unknown", "bad arguments: <why>", "native part missing", "error: <message>" (for
--       example an id the normalizer refuses, or an id listed twice).
--       Story 6: an installed owner makes a pair an update (the installed version's files the new release lacks are
--       deleted; a downgrade only away from an installed version the verified revoked list names).
--   unstage(id, version[, catalog]) -> job, or nil, reason                            (Mod Manager v2 story 6)
--       catalog (optional) must be the catalog the mod was installed from (its record), else "wrong-source: ..."; with none
--       the record decides. A mod whose catalog was removed, is unreachable or was re-keyed is removed from installed.txt's
--       record like a mod gone from the catalog (story 73), so it can always be uninstalled.
--       Stages the removal of the installed (id, version) into the same change: a delete for each file the installed
--       version owns (a file changed on disk is kept and counted) and its mods.txt line removed. Only the id and version
--       reach the native part. Outcomes (poll): ok, not-installed, changed, not-in-catalog, base-pack (core or Mod
--       Manager: the installer removes those), story 2's download outcomes, applying, interrupted, error. Payload of ok:
--       { txn, owners = { { id, version, name, files, kept } }, ops }. reason: as stage's.
local BASE = (...):gsub("%.catalog$", "")
local V = require(BASE .. ".version")
local json = require(BASE .. ".json")

---@class Nucleus.Catalog
---@field CAPS table the reader's caps for a job payload
---@field MAX_ID integer longest mod id, in bytes
---@field MAX_VERSION integer longest version, in bytes
---@field MAX_JOB integer largest job number
---@field MAX_PAIRS integer most (id, version) pairs one stage call takes
local M = {}
local KEY_REFRESH, KEY_DOWNLOAD, KEY_POLL = V.name .. "_CatalogRefresh", V.name .. "_CatalogDownload", V.name .. "_CatalogPoll"
local KEY_STAGE, KEY_UNSTAGE = V.name .. "_CatalogStage", V.name .. "_CatalogUnstage"
local KEY_ICON = V.name .. "_CatalogIcon"
local KEY_LIST, KEY_PREVIEW = V.name .. "_CatalogList", V.name .. "_CatalogPreview"
local KEY_ACCEPT, KEY_REMOVE = V.name .. "_CatalogAccept", V.name .. "_CatalogRemove"
local KEY_INSTALLED = V.name .. "_CatalogInstalled"
local MID = require(BASE .. ".modid")
local SV = require(BASE .. ".semver")

-- What a payload may hold: two 4 MiB catalog files and the detail lines, nested at most 64 deep inside one wrapper.
M.CAPS = { maxBytes = 9 * 1024 * 1024, maxDepth = 66, maxValues = 2000000, maxString = 4 * 1024 * 1024 }
M.MAX_ID, M.MAX_VERSION = 200, 128
M.MAX_JOB = (1 << 53) - 1
M.MAX_PAIRS = 16
M.MAX_URL = 1024 -- what preview takes at most (the native part refuses over 256 bytes after trimming)

-- The native is looked up on every call (never cached): a hot reload registers a new one.
local function call(key, ...)
    local fn = _G[key]
    if type(fn) ~= "function" then return false, "native part missing" end
    local res = table.pack(pcall(fn, ...))
    if not res[1] then return false, "error: " .. (tostring(res[2]):match("^[^\n]*") or "?") end
    return true, table.unpack(res, 2, res.n)
end

-- An optional catalog argument: nil is the official catalog; else "official" or 16 hex digits.
local function catalogArg(v, name)
    if v == nil or v == "official" then return "official" end
    if type(v) ~= "string" or not v:match("^%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x$") then
        return nil, ("%s must be 'official' or an added catalog's 16 hex digit id"):format(name)
    end
    return v:upper()
end

-- A string argument the native can take whole: no NUL byte (the native reads C strings) and at most max bytes.
local function textArg(v, name, max)
    if type(v) ~= "string" then return nil, ("%s must be a string"):format(name) end
    if #v == 0 or #v > max then return nil, ("%s must be 1 to %d bytes"):format(name, max) end
    if v:find("\0", 1, true) then return nil, ("%s must not contain a NUL byte"):format(name) end
    return v
end

---One (id, version) pair of a catalog mod
---@class Nucleus.CatalogPair
---@field id string the mod id
---@field version string the release's version
---@field catalog? string "official" (default) or the added catalog's 16-hex key id the pair comes from (catalogs-by-url story 4)

---Starts fetching and verifying a catalog on core's worker; read the result with poll. Never raises.
---@param id? string an added catalog's key id (16 hex digits); none is the official catalog
---@return integer|nil job the job number, or nil with a reason
---@return string? reason when nil: "busy", "data folder unknown", "not added", "bad arguments: <why>", "native part missing" or "error: <message>"
---@since 0.23.0
function M.refresh(id)
    local ok, job, why
    if id == nil then
        ok, job, why = call(KEY_REFRESH)
    else
        if type(id) ~= "string" or not id:match("^%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x$") then return nil, "bad arguments: id must be 16 hex digits" end
        ok, job, why = call(KEY_REFRESH, id)
    end
    if not ok then return nil, job end
    if math.type(job) == "integer" then return job end
    return nil, type(why) == "string" and why or "error: no job"
end

---One catalog of the list: the official one first, then the ones the player added
---@class Nucleus.CatalogEntry
---@field id string the catalog key's id (16 upper-case hex digits)
---@field official boolean true only for the compiled official catalog
---@field url string the catalog's base URL
---@field name string its name (untrusted text for an added catalog)
---@field owner string its owner (untrusted text for an added catalog)
---@field key string the pinned minisign public key
---@field accepted string|nil when the player accepted it (nil for the official catalog)

---Lists the official catalog and the catalogs the player added. Never raises.
---@return Nucleus.CatalogEntry[]|nil entries the official catalog first, or nil with a reason
---@return string? reason when nil: "data folder unknown", the store's problem, "native part missing" or "error: <message>"
---@since 0.57.0
function M.list()
    local ok, text, why = call(KEY_LIST)
    if not ok then return nil, text end
    if type(text) ~= "string" then return nil, type(why) == "string" and why or "error: no list" end
    local value, err = json.decode(text, M.CAPS)
    if type(value) ~= "table" then return nil, "error: " .. tostring(err) end
    return value
end

---Starts fetching a catalog the player typed the URL of, verified against the key its own catalog block names. Keeps nothing on disk. Never raises.
---@param url string the player's own text (1 to 1024 bytes); never a URL from another player
---@return integer|nil job the job number, or nil with a reason
---@return string? reason when nil: "bad url: <why>", "busy", "data folder unknown", "bad arguments: <why>", "native part missing" or "error: <message>"
---@since 0.57.0
function M.preview(url)
    local okU, whyU = textArg(url, "url", M.MAX_URL)
    if not okU then return nil, "bad arguments: " .. whyU end
    local ok, job, why = call(KEY_PREVIEW, url)
    if not ok then return nil, job end
    if math.type(job) == "integer" then return job end
    return nil, type(why) == "string" and why or "error: no job"
end

---Adds the catalog a finished ok preview showed, pinned to the key shown. Never raises.
---@param previewJob integer the number of the finished ok preview
---@return integer|nil job the job number, or nil with a reason
---@return string? reason when nil: "no pending preview", "already added", "16 catalogs are added", "official key", "busy", "data folder unknown", "bad arguments: <why>", "native part missing" or "error: <message>"
---@since 0.57.0
function M.accept(previewJob)
    if math.type(previewJob) ~= "integer" or previewJob < 1 or previewJob > M.MAX_JOB then return nil, "bad arguments: previewJob must be a job number" end
    local ok, job, why = call(KEY_ACCEPT, previewJob)
    if not ok then return nil, job end
    if math.type(job) == "integer" then return job end
    return nil, type(why) == "string" and why or "error: no job"
end

---Removes an added catalog: its entry, pinned key and files. Never raises.
---@param id string the catalog key's id (16 hex digits)
---@return true|nil removed true, or nil with a reason
---@return string? reason when nil: "not added", "official", "busy", "data folder unknown", "bad arguments: <why>", "native part missing" or "error: <message>"
---@since 0.57.0
function M.remove(id)
    if type(id) ~= "string" or not id:match("^%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x$") then return nil, "bad arguments: id must be 16 hex digits" end
    local ok, done, why = call(KEY_REMOVE, id)
    if not ok then return nil, done end
    if done == true then return true end
    return nil, type(why) == "string" and why or "error: not removed"
end

---Starts downloading one release file named by the last verified catalog. Never raises.
---@param id string the mod id (1 to 200 bytes)
---@param version string the release's version (1 to 128 bytes)
---@param catalog? string "official" (default) or an added catalog's 16-hex key id (catalogs-by-url story 4)
---@return integer|nil job the job number, or nil with a reason
---@return string? reason when nil: "busy", "no verified catalog", "catalog not refreshed", "catalog <status>", "not in the catalog", "too large", "downloads folder full", "data folder unknown", "bad arguments: <why>", "native part missing" or "error: <message>"
---@since 0.23.0
function M.download(id, version, catalog)
    local okId, whyId = textArg(id, "id", M.MAX_ID)
    if not okId then return nil, "bad arguments: " .. whyId end
    local okV, whyV = textArg(version, "version", M.MAX_VERSION)
    if not okV then return nil, "bad arguments: " .. whyV end
    local ok, job, why
    if catalog == nil then
        ok, job, why = call(KEY_DOWNLOAD, id, version)
    else
        local cat, whyC = catalogArg(catalog, "catalog")
        if not cat then return nil, "bad arguments: " .. whyC end
        ok, job, why = call(KEY_DOWNLOAD, id, version, cat)
    end
    if not ok then return nil, job end
    if math.type(job) == "integer" then return job end
    return nil, type(why) == "string" and why or "error: no job"
end

-- Mod Manager v2 story 12: the same argument rules as download.
---Fetches a release's icon into core's download cache (core.ui.image shows it with { cache = <sha256> }). Never raises.
---@param id string the mod id (1 to 200 bytes)
---@param version string the release's version (1 to 128 bytes)
---@param catalog? string "official" (default) or an added catalog's 16-hex key id
---@return integer|nil job the job number, or nil with a reason (download's, plus "no icon")
---@return string? reason when nil
---@since 0.33.0
function M.icon(id, version, catalog)
    local okId, whyId = textArg(id, "id", M.MAX_ID)
    if not okId then return nil, "bad arguments: " .. whyId end
    local okV, whyV = textArg(version, "version", M.MAX_VERSION)
    if not okV then return nil, "bad arguments: " .. whyV end
    local ok, job, why
    if catalog == nil then
        ok, job, why = call(KEY_ICON, id, version)
    else
        local cat, whyC = catalogArg(catalog, "catalog")
        if not cat then return nil, "bad arguments: " .. whyC end
        ok, job, why = call(KEY_ICON, id, version, cat)
    end
    if not ok then return nil, job end
    if math.type(job) == "integer" then return job end
    return nil, type(why) == "string" and why or "error: no job"
end

---Stages an install of the listed mods into the change core's helper applies when the game exits (core.apply). Never raises.
---@param list Nucleus.CatalogPair[] 1 to 16 { id, version } pairs, dependencies first
---@return integer|nil job the job number, or nil with a reason
---@return string? reason when nil: "busy", "no verified index", "catalog not refreshed", "catalog <status>", "wrong-source: <why>", "catalog-unavailable: <why>", "applying", "interrupted", "data folder unknown", "bad arguments: <why>", "native part missing" or "error: <message>"
---@since 0.26.0
function M.stage(list)
    if type(list) ~= "table" then return nil, "bad arguments: list must be a table of { id, version }" end
    local n = 0
    for k in pairs(list) do
        if math.type(k) ~= "integer" or k < 1 then return nil, "bad arguments: list must be a sequence" end
        n = n + 1
        if n > M.MAX_PAIRS then return nil, "bad arguments: at most " .. M.MAX_PAIRS .. " entries" end
    end
    if n == 0 then return nil, "bad arguments: list must not be empty" end
    if #list ~= n then return nil, "bad arguments: list must be a sequence" end
    local args = {}
    for i = 1, n do
        local e = list[i]
        if type(e) ~= "table" then return nil, ("bad arguments: entry %d must be a table"):format(i) end
        local okId, whyId = textArg(e.id, ("entry %d's id"):format(i), M.MAX_ID)
        if not okId then return nil, "bad arguments: " .. whyId end
        local okV, whyV = textArg(e.version, ("entry %d's version"):format(i), M.MAX_VERSION)
        if not okV then return nil, "bad arguments: " .. whyV end
        local cat, whyC = catalogArg(e.catalog, ("entry %d's catalog"):format(i))
        if not cat then return nil, "bad arguments: " .. whyC end
        args[#args + 1] = e.id
        args[#args + 1] = e.version
        args[#args + 1] = cat
    end
    local ok, job, why = call(KEY_STAGE, table.unpack(args, 1, #args))
    if not ok then return nil, job end
    if math.type(job) == "integer" then return job end
    return nil, type(why) == "string" and why or "error: no job"
end

---Stages the removal of an installed (id, version) into the same change. Never raises.
---@param id string the installed mod's id (1 to 200 bytes)
---@param version string its installed version (1 to 128 bytes)
---@param catalog? string the catalog it was installed from ("official" or a 16-hex key id); none: its record decides
---@return integer|nil job the job number, or nil with a reason (stage's, plus "wrong-source: <why>")
---@return string? reason when nil
---@since 0.27.0
function M.unstage(id, version, catalog)
    local okId, whyId = textArg(id, "id", M.MAX_ID)
    if not okId then return nil, "bad arguments: " .. whyId end
    local okV, whyV = textArg(version, "version", M.MAX_VERSION)
    if not okV then return nil, "bad arguments: " .. whyV end
    local ok, job, why
    if catalog == nil then
        ok, job, why = call(KEY_UNSTAGE, id, version)
    else
        local cat, whyC = catalogArg(catalog, "catalog")
        if not cat then return nil, "bad arguments: " .. whyC end
        ok, job, why = call(KEY_UNSTAGE, id, version, cat)
    end
    if not ok then return nil, job end
    if math.type(job) == "integer" then return job end
    return nil, type(why) == "string" and why or "error: no job"
end

---One installed mod and where it came from (catalogs-by-url story 4)
---@class Nucleus.CatalogInstalled
---@field folder string the mod's folder under Mods/
---@field id string the mod's id (normalized)
---@field version string the installed version ("" when mod.json has none)
---@field catalog string "official" or the 16 upper-case hex digit key id of the added catalog it was installed from
---@field recorded boolean false when no record names the source (read as official, as for a mod installed before the record existed)
---@field state string "official" | "ok" | "unreachable" | "re-keyed" | "rejected" | "removed" | "unknown"
---@field catalog_name? string the added catalog's name as the player accepted it (untrusted text)
---@field updates boolean true when updates, installs over it and revocations may come from its catalog now

---Lists the installed mods and the catalog each came from. Never raises.
---@return Nucleus.CatalogInstalled[]|nil rows the mods with a valid id, or nil with a reason
---@return string? reason when nil: "data folder unknown", the store's problem, "native part missing" or "error: <message>"
---@since 0.57.0
function M.installed()
    local ok, text, why = call(KEY_INSTALLED)
    if not ok then return nil, text end
    if type(text) ~= "string" then return nil, type(why) == "string" and why or "error: no list" end
    local value, err = json.decode(text, M.CAPS)
    if type(value) ~= "table" then return nil, "error: " .. tostring(err) end
    return value
end

---One host mod entry, classified against this player's own catalogs (catalogs-by-url story 6)
---@class Nucleus.CatalogLobbyRow
---@field id string the host entry's id
---@field version string the host entry's version
---@field source "official"|"added"|"untrusted" official: no tag, or the official catalog's own id; added: a catalog this player added and accepted; untrusted: a catalog this player has not added
---@field catalog? string "official", or the added catalog's key id (the argument for stage); nil for untrusted
---@field catalog_name? string an added catalog's name as this player accepted it (untrusted text)
---@field catalog_text? string untrusted only: the key id the host named, as plain text to show (never fetched, never a path)
---@field state string "official", the added catalog's state from `states` ("unknown" when none), or "not-added"
---@field syncable boolean eligible by catalog state only: true for official, and for an added catalog whose state is "ok"; always false for untrusted. It does not promise an install: stage still refuses a mod the catalog does not list, a revoked release and one for another game build

local LOBBY_MAX = 32

---Classifies the host's mod entries against this player's own accepted catalogs, for lobby sync (CAP-10). Pure: the only
---native it reads is list(), and only when an entry carries a catalog tag. Nothing from the host adds, fetches or accepts a
---catalog; a tag is compared as a string with the player's own catalog ids. Never raises.
---@param entries { id: string, version: string, catalog?: string }[] up to 32 host entries (core.net.hostMods() items; catalog is nil, "official" or 16 upper-case hex digits)
---@param states? table<string, string> the added catalogs' states by key id (a refresh's outcome, or installed()'s `state`); a catalog with none is "unknown" and not syncable
---@return Nucleus.CatalogLobbyRow[]|nil rows one per entry, in order, or nil with a reason
---@return string? reason when nil: "bad arguments: <why>", "catalog list unavailable: <why>" or "error: <message>"
---@since 0.57.0
function M.lobbyLookup(entries, states)
    local ok, a, b = pcall(function()
        if type(entries) ~= "table" then return nil, "bad arguments: entries must be a table" end
        if states ~= nil and type(states) ~= "table" then return nil, "bad arguments: states must be a table or nil" end
        local n = 0
        for _ in pairs(entries) do
            n = n + 1
            if n > LOBBY_MAX then return nil, ("bad arguments: more than %d entries"):format(LOBBY_MAX) end
        end
        for k in pairs(entries) do
            if math.type(k) ~= "integer" or k < 1 or k > n then return nil, "bad arguments: entries must be a list (keys 1 to n, no gaps)" end
        end
        local tagged = false
        for i = 1, n do
            local e = entries[i]
            if type(e) ~= "table" then return nil, ("bad arguments: entry %d must be a table"):format(i) end
            local _, why = textArg(e.id, "id", M.MAX_ID)
            if why then return nil, ("bad arguments: entry %d: %s"):format(i, why) end
            _, why = textArg(e.version, "version", M.MAX_VERSION)
            if why then return nil, ("bad arguments: entry %d: %s"):format(i, why) end
            local c = e.catalog
            if c ~= nil and c ~= "official" then
                if type(c) ~= "string" or #c ~= 16 or not c:match("^[0-9A-F]+$") then
                    return nil, ("bad arguments: entry %d: catalog must be nil, 'official' or 16 upper-case hex digits"):format(i)
                end
                tagged = true
            end
        end
        local byId, officialId = {}, nil
        if tagged then
            local rows, why = M.list()
            if not rows then return nil, "catalog list unavailable: " .. tostring(why) end
            for _, r in ipairs(rows) do
                if type(r) == "table" and type(r.id) == "string" then
                    if r.official == true then officialId = r.id else byId[r.id] = r end
                end
            end
        end
        local out = {}
        for i = 1, n do
            local e = entries[i]
            local c = e.catalog
            local row = { id = e.id, version = e.version }
            if c == nil or c == "official" or c == officialId then
                row.source, row.catalog, row.state, row.syncable = "official", "official", "official", true
            elseif byId[c] then
                local st = type(states) == "table" and type(states[c]) == "string" and states[c] or "unknown"
                row.source, row.catalog, row.state, row.syncable = "added", c, st, st == "ok"
                if type(byId[c].name) == "string" then row.catalog_name = byId[c].name end
            else
                row.source, row.catalog_text, row.state, row.syncable = "untrusted", c, "not-added", false
            end
            out[i] = row
        end
        return out
    end)
    if not ok then return nil, "error: " .. (tostring(a):match("^[^\n]*") or "?") end
    return a, b
end

M.MAX_DEPTH = 16
local BASE_NS = "nuclearnightmare-community"

-- The ids of core and the Mod Manager (the base pack): only the official catalog ever supplies them.
local function isBaseId(id)
    return id == BASE_NS .. "." .. V.name:lower() or id == BASE_NS .. ".mod-manager"
end

local function findPackage(index, id)
    local packages = type(index) == "table" and index.packages
    if type(packages) ~= "table" then return nil end
    for i, p in ipairs(packages) do
        if i > 4096 then return nil end
        if type(p) == "table" and MID.normalize(p.id) == id then return p end
    end
    return nil
end

-- The version of package p to offer: the exact one asked for, else the newest that meets need (nil: any) and, with
-- opts.build, was released for that game build. Returns the version entry.
local function isRevoked(revoked, id, v)
    local list = type(revoked) == "table" and revoked.revoked
    if type(list) ~= "table" then return false end
    for i, e in ipairs(list) do
        if i > 4096 then break end
        if type(e) == "table" and e.version == v.version and MID.normalize(e.id) == id
            and type(e.sha256) == "string" and type(v.sha256) == "string" and e.sha256:lower() == v.sha256:lower() then
            return true
        end
    end
    return false
end

local function pickVersion(p, id, want, need, build, revoked)
    local best
    for i, v in ipairs(type(p.versions) == "table" and p.versions or {}) do
        if i > 4096 then break end
        if type(v) == "table" and SV.parse(v.version) then
            local okBuild = build == nil or (type(v.game) == "table" and v.game.build == build)
            local okVer = want == nil and (need == nil or SV.satisfies(v.version, need)) or v.version == want
            if okBuild and okVer and not isRevoked(revoked, id, v) and (not best or SV.compare(v.version, best.version) > 0) then best = v end
        end
    end
    return best
end

---Works out what to stage to install target and its dependencies, each from the right catalog (CAP-9): the mod's own
---catalog first, then the official one; core and the Mod Manager only from the official one; a dependency installed
---already is kept when it meets the need, else updated, and only from the catalog it was installed from (CAP-7). Pure
---Lua over verified data; the native stage verifies every pair again. Never raises.
---@param target { id: string, catalog?: string, version?: string } the mod to install (no version: the newest for opts.build)
---@param catalogs table<string, table> each usable catalog's verified index (a refresh payload's index) by catalog id ("official" or a 16-hex key id)
---@param installed Nucleus.CatalogInstalled[] installed()'s rows
---@param opts? { build?: string, revoked?: table<string, table> } the game build whose releases are offered (none: any); revoked: each catalog's verified revoked list by catalog id (a refresh payload's revoked), whose revoked releases are never offered
---@return { id: string, version: string, catalog: string, flag: string, from: string|nil, name: string }[]|nil set dependencies first, ready for stage (id, version, catalog), or nil
---@return string? why "unsatisfiable", "wrong-source", "catalog-unavailable", "downgrade" (the installed target is newer than the catalog's), "installed" (the same version is installed), "too-many", "bad arguments" or "error"
---@return table? info { name, dep?, need?, catalog? } (names are untrusted text)
---@since 0.57.0
function M.resolve(target, catalogs, installed, opts)
    local ok, a, b, c = pcall(function()
        if type(target) ~= "table" or type(catalogs) ~= "table" or type(installed) ~= "table" then return nil, "bad arguments", { name = "-" } end
        local tid = MID.normalize(target.id)
        if not tid then return nil, "bad arguments", { name = "-" } end
        local own = catalogArg(target.catalog, "catalog")
        if not own then return nil, "bad arguments", { name = tid } end
        local build = type(opts) == "table" and type(opts.build) == "string" and opts.build or nil
        local revokedBy = type(opts) == "table" and type(opts.revoked) == "table" and opts.revoked or nil
        local byId = {}
        for _, r in ipairs(installed) do
            local rid = type(r) == "table" and MID.normalize(r.id)
            if rid and not byId[rid] then byId[rid] = r end
        end
        local set, chosen, visiting = {}, {}, {}
        local function nameOf(p, id) return type(p) == "table" and type(p.name) == "string" and #p.name <= 64 and p.name or id end
        local function fail(why, info) return nil, why, info end

        -- Chooses, for id, the catalog and version: wantVersion exact, else the newest meeting need.
        local function choose(id, from, wantVersion, need, byTarget)
            local row = byId[id]
            local candidates
            if isBaseId(id) then candidates = { "official" }
            elseif row then
                -- installed: only its own source can update it (CAP-7), and only while that catalog is usable (CAP-8)
                if row.catalog ~= from and byTarget then return nil, "wrong-source", { name = id, catalog = row.catalog } end
                candidates = { row.catalog }
            elseif from == "official" then candidates = { "official" }
            else candidates = { from, "official" } end
            if row and row.updates == false then return nil, "catalog-unavailable", { name = id, catalog = row.catalog } end
            for _, cid in ipairs(candidates) do
                local p = findPackage(catalogs[cid], id)
                if p then
                    local v = pickVersion(p, id, wantVersion, need, build, revokedBy and revokedBy[cid])
                    if v then return { pkg = p, ver = v, catalog = cid } end
                end
            end
            return nil, "unsatisfiable", { name = id }
        end

        local function visit(id, from, wantVersion, need, byTarget, depth)
            if depth > M.MAX_DEPTH then return fail("unsatisfiable", { name = id }) end
            local pick, why, info = choose(id, from, wantVersion, need, byTarget)
            if not pick then return fail(why, info) end
            if byTarget and byId[id] then
                -- the target is installed: only a newer release from its source is an update
                local order = SV.compare(pick.ver.version, byId[id].version)
                if order and order < 0 then return fail("downgrade", { name = nameOf(pick.pkg, id), catalog = pick.catalog }) end
                if order == 0 then return fail("installed", { name = nameOf(pick.pkg, id), catalog = pick.catalog }) end
            end
            visiting[id] = true
            for _, d in ipairs(type(pick.ver.dependsOn) == "table" and pick.ver.dependsOn or {}) do
                local did = type(d) == "table" and MID.normalize(d.id)
                if not did or type(d.version) ~= "string" then return fail("unsatisfiable", { name = nameOf(pick.pkg, id) }) end
                local have = byId[did]
                local haveVer = have and have.version
                if chosen[did] then
                    if not SV.satisfies(chosen[did].version, d.version) then return fail("unsatisfiable", { name = nameOf(pick.pkg, id), dep = did, need = d.version }) end
                elseif visiting[did] then
                    return fail("unsatisfiable", { name = nameOf(pick.pkg, id), dep = did, need = d.version })
                elseif haveVer and SV.satisfies(haveVer, d.version) then
                    -- the installed copy does
                else
                    local r1, r2, r3 = visit(did, pick.catalog, nil, d.version, false, depth + 1)
                    if r1 == nil and r2 then return fail(r2, r3 and r3.dep == nil and { name = nameOf(pick.pkg, id), dep = did, need = d.version, catalog = r3.catalog } or r3) end
                end
            end
            visiting[id] = nil
            if not chosen[id] then
                local row = byId[id]
                local e = { id = id, version = pick.ver.version, catalog = pick.catalog, name = nameOf(pick.pkg, id),
                    flag = row and "update" or "new", from = row and row.version or nil }
                set[#set + 1] = e
                chosen[id] = e
            end
            return true
        end

        local r1, r2, r3 = visit(tid, own, target.version, nil, true, 0)
        if r1 == nil then return nil, r2, r3 end
        if #set > M.MAX_PAIRS then return nil, "too-many", { name = set[#set].name } end
        return set
    end)
    if not ok then return nil, "error", { name = "-" } end
    return a, b, c
end

---A finished job's result
---@class Nucleus.CatalogResult
---@field outcome string "ok" or an error code (re-keyed, key-changed and changed for catalogs added by URL; bad-signature, unknown-key, serial-rollback, schema-too-new, invalid-index, url-not-allowed, size-mismatch, hash-mismatch, revoked, unreachable, error, ...)
---@field message string a readable text ("" when none)
---@field payload? table the decoded payload of the job (its shape depends on the job)
---@field payloadError? string why there is no payload

---Asks how a job is going. Never raises.
---@param job integer a job number from refresh, download, icon, stage or unstage
---@return "running"|"done"|nil state "running", "done", or nil with a reason
---@return Nucleus.CatalogResult|string|nil result the result when done; the reason when state is nil ("unknown job", "evicted", "bad job", "native part missing", "error: <message>")
---@since 0.23.0
function M.poll(job)
    if math.type(job) ~= "integer" or job < 1 or job > M.MAX_JOB then return nil, "bad job" end
    local ok, state, outcome, message, payload = call(KEY_POLL, job)
    if not ok then return nil, state end
    if state == "running" then return "running" end
    if state == "done" and type(outcome) == "string" then
        local result = { outcome = outcome, message = type(message) == "string" and message or "" }
        if type(payload) == "string" then
            local value, err = json.decode(payload, M.CAPS)
            if value ~= nil then result.payload = value else result.payloadError = err end
        else
            result.payloadError = "no payload"
        end
        return "done", result
    end
    if state == nil and type(outcome) == "string" then return nil, outcome end
    return nil, "error: unexpected answer"
end

return M
