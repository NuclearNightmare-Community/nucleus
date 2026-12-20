// Catalogs added by URL (catalogs-by-url story 3): the store of added catalogs under <Core>Data/catalogs/, the URL
// normalizer, and the preview, accept, refresh and remove logic. Everything here is native and Lua-free: core's DLL
// (catalog.cpp) and the test exe (catalog_cli.cpp) both build it.
//
// Layout (data = ue4ss/<Core>Data):
//   catalogs/store.json               { "schema": 1, "catalogs": [ {id, url, key, name, owner, accepted}, ... ] }, at most
//                                     64 KiB and 16 entries
//   catalogs/<keyid>/state.json       that catalog's verifier state (index_serial, revoked_serial), as the official one's
//   catalogs/<keyid>/copy/            its last verified copy (index.json, revoked.json and their signatures)
//   catalogs/<keyid>/icons/           its icon, <sha256>.png, once size, SHA-256 and the PNG header passed
// <keyid> is the catalog key's id (16 upper-case hex digits), derived by us from a verified key: the only things that
// become path parts are that and a verified SHA-256. Everything else a catalog says is data.
//
// The trust rule: an added catalog is verified by one key only, the one pinned when the player accepted it (its schema 3
// catalog block names it, and it must be the key that signed the index). A fetch signed by another key is "re-keyed"
// (refresh) or "key-changed" (accept): refused, and the earlier copy is not used. The official catalog is not here: its
// URL, keys and endpoints stay compiled (verify.cpp), and nothing here reads or writes its folder.
#pragma once

#include <atomic>
#include <chrono>
#include <optional>
#include <string>
#include <vector>

#include "fetch.hpp"
#include "json.hpp"
#include "verify.hpp"

namespace catalog::added
{
    constexpr size_t k_max_catalogs = 16;
    constexpr uint64_t k_max_store_bytes = 64 * 1024;
    constexpr size_t k_max_url_bytes = 256;

    struct Entry
    {
        std::string id;       // the key's id, 16 upper-case hex digits
        std::string url;      // normalized: https://<host>[:port]/<path>/
        std::string key;      // the pinned minisign public key (56 base64 characters)
        std::string name;     // as the player accepted it
        std::string owner;
        std::string accepted; // ISO time
    };
    struct Store
    {
        std::vector<Entry> entries;
    };

    // A preview that finished ok: what accept needs (the player saw name, owner and key).
    struct Pending
    {
        std::string url, key, key_id, name, owner;
    };

    struct Outcome
    {
        std::string outcome, message, payload;
    };

    // The one pending preview (a finished ok preview that accept may consume). Not thread-safe: the caller holds its lock.
    // The clock is a parameter (a time point), so tests can move it.
    class PendingPreview
    {
      public:
        using Time = std::chrono::steady_clock::time_point;
        static constexpr std::chrono::minutes k_ttl{10};
        // A new preview replaces the earlier one (the earlier job is refused from then on).
        void set(int64_t job, Pending p, Time now);
        void clear() { m_set = false; }
        // The pending info when job is the pending one and it is not older than the TTL; nullptr otherwise. Changes nothing.
        const Pending* peek(int64_t job, Time now) const;
        // peek, and consume it on a match.
        std::optional<Pending> take(int64_t job, Time now);

      private:
        bool m_set = false;
        int64_t m_job = 0;
        Pending m_pending;
        Time m_at;
    };

    fs::path catalogs_dir(const fs::path& data);
    fs::path entry_dir(const fs::path& data, const std::string& id);

    // The official catalog's id: its compiled release key's id (16 hex). Never in the store.
    std::string official_id();
    // 16 hex digits (any case) -> upper case; empty for anything else.
    std::string normalize_id(std::string_view s);

    // A catalog URL as the player typed it -> https://<host>[:port]/<path>/ (a trailing index.json removed, a trailing /
    // added), or empty with problem set ("bad url: ..."). Refuses non-https, user info, query, fragment, no host, more
    // than 256 bytes, and the official catalog's URLs. Only this text ever becomes a URL; it never becomes a path.
    std::string normalize_url(std::string_view in, std::string& problem);

    // The store: a missing file is an empty store; a corrupt, oversize or inconsistent one returns its problem and is
    // left alone (never deleted or rewritten).
    std::string load_store(const fs::path& data, Store& out);
    std::string save_store(const fs::path& data, const Store& s);
    const Entry* find(const Store& s, const std::string& id);

    // The list as JSON text: [{"id","official","url","name","owner","key","accepted"}, ...], the official catalog first
    // (only the compiled record says official).
    std::string list_json(const Store& s);

    // A PNG's width and height from its first bytes (signature, then an IHDR chunk); false for anything else.
    bool png_dimensions(const uint8_t* p, size_t n, int64_t& w, int64_t& h);

    // Preview: fetch the catalog at url (already normalized), verify it against the key its own block names (the index
    // can only be self-signed), keep nothing on disk. Outcomes: ok (payload: {"url","name","owner","key","fingerprint",
    // "serial","issued","packages","icon":{url,size,width,height}|null,"details"}), unreachable, invalid-index,
    // bad-signature, unknown-key, schema-too-new, url-not-allowed, error. fills pending on ok.
    Outcome preview(fetch::Transport& t, const fs::path& data, const std::string& url, Pending& pending, const std::atomic<bool>& cancel);
    // What accept refuses before any fetch ("" when it may go on): the store's problem, "already added", "16 catalogs are
    // added", "official key".
    std::string accept_problem(const fs::path& data, const Pending& p);
    // What <Core>_CatalogAccept does before it queues a job: "no pending preview" (job is not the pending one, or it is stale),
    // else accept_problem's reason; "" when accept may go on, with the preview consumed into out. A refusal keeps the preview.
    std::string claim(PendingPreview& pending, int64_t job, PendingPreview::Time now, const fs::path& data, Pending& out);
    // Accept: fetch again and verify with exactly the previewed key, then write the catalog's folder, state and entry
    // (the caller checked: not added, fewer than 16, not an official key). Outcomes as refresh, plus key-changed (the key
    // is not the previewed one) in place of re-keyed, and changed (the name or owner differs from the preview's: nothing is
    // kept). Nothing is kept on any other outcome.
    Outcome accept(fetch::Transport& t, const fs::path& data, const Pending& p, const std::atomic<bool>& cancel);
    // Refresh one added catalog against its pinned key. Outcomes: ok; re-keyed (signed by another key: naming the
    // catalog, its copy not used); unreachable (when the last verified copy still verifies the payload
    // carries it with "source":"copy", and an icon already kept is reported, none is fetched); any verifier code otherwise (its copy not used). Payload as the official
    // refresh's {"source","base","index_issued","revoked_issued","details","index","revoked"} plus "catalog_id",
    // "catalog_name", "catalog_owner", "icon_file" (a verified PNG's path, or null) and "icon_problem" (when an icon was
    // declared but failed a check).
    Outcome refresh(fetch::Transport& t, const fs::path& data, const Entry& e, const std::atomic<bool>& cancel);
    // Remove: "" when done (entry, folder), else "official", "not added" or the store's problem.
    std::string remove(const fs::path& data, const std::string& id);
} // namespace catalog::added
