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
--   download(id, version)    -> job, or nil, reason
--       Starts downloading one release file named by the last verified catalog. id and version are strings; nothing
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
--       files, bytes }, ... }, ops }. reason: "unknown job", "bad job", "native part missing", "error: <message>".
--   stage(list)              -> job, or nil, reason                                   (Mod Manager v2 story 5)
--       Stages an install of every (id, version) in list = { { id = <string>, version = <string> }, ... } (1 to 16, in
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
--   unstage(id, version)     -> job, or nil, reason                                   (Mod Manager v2 story 6)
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
---@return integer|nil job the job number, or nil with a reason
---@return string? reason when nil: "busy", "no verified catalog", "not in the catalog", "too large", "downloads folder full", "data folder unknown", "bad arguments: <why>", "native part missing" or "error: <message>"
---@since 0.23.0
function M.download(id, version)
    local okId, whyId = textArg(id, "id", M.MAX_ID)
    if not okId then return nil, "bad arguments: " .. whyId end
    local okV, whyV = textArg(version, "version", M.MAX_VERSION)
    if not okV then return nil, "bad arguments: " .. whyV end
    local ok, job, why = call(KEY_DOWNLOAD, id, version)
    if not ok then return nil, job end
    if math.type(job) == "integer" then return job end
    return nil, type(why) == "string" and why or "error: no job"
end

-- Mod Manager v2 story 12: the same argument rules as download.
---Fetches a release's icon into core's download cache (core.ui.image shows it with { cache = <sha256> }). Never raises.
---@param id string the mod id (1 to 200 bytes)
---@param version string the release's version (1 to 128 bytes)
---@return integer|nil job the job number, or nil with a reason (download's, plus "no icon")
---@return string? reason when nil
---@since 0.33.0
function M.icon(id, version)
    local okId, whyId = textArg(id, "id", M.MAX_ID)
    if not okId then return nil, "bad arguments: " .. whyId end
    local okV, whyV = textArg(version, "version", M.MAX_VERSION)
    if not okV then return nil, "bad arguments: " .. whyV end
    local ok, job, why = call(KEY_ICON, id, version)
    if not ok then return nil, job end
    if math.type(job) == "integer" then return job end
    return nil, type(why) == "string" and why or "error: no job"
end

---Stages an install of the listed mods into the change core's helper applies when the game exits (core.apply). Never raises.
---@param list Nucleus.CatalogPair[] 1 to 16 { id, version } pairs, dependencies first
---@return integer|nil job the job number, or nil with a reason
---@return string? reason when nil: "busy", "no verified index", "applying", "interrupted", "data folder unknown", "bad arguments: <why>", "native part missing" or "error: <message>"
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
        args[#args + 1] = e.id
        args[#args + 1] = e.version
    end
    local ok, job, why = call(KEY_STAGE, table.unpack(args, 1, #args))
    if not ok then return nil, job end
    if math.type(job) == "integer" then return job end
    return nil, type(why) == "string" and why or "error: no job"
end

---Stages the removal of an installed (id, version) into the same change. Never raises.
---@param id string the installed mod's id (1 to 200 bytes)
---@param version string its installed version (1 to 128 bytes)
---@return integer|nil job the job number, or nil with a reason (stage's)
---@return string? reason when nil
---@since 0.27.0
function M.unstage(id, version)
    local okId, whyId = textArg(id, "id", M.MAX_ID)
    if not okId then return nil, "bad arguments: " .. whyId end
    local okV, whyV = textArg(version, "version", M.MAX_VERSION)
    if not okV then return nil, "bad arguments: " .. whyV end
    local ok, job, why = call(KEY_UNSTAGE, id, version)
    if not ok then return nil, job end
    if math.type(job) == "integer" then return job end
    return nil, type(why) == "string" and why or "error: no job"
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
---@return Nucleus.CatalogResult|string|nil result the result when done; the reason when state is nil ("unknown job", "bad job", "native part missing", "error: <message>")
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
