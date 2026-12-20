// The signed catalog's natives (Mod Manager v2 story 2; api-contract.md "C++ natives", README "Catalog").
//
// Fetching and verification run in C++ on one background worker thread; Lua only starts jobs and polls results. The
// rules are verify.ps1's (catalog/verify.cpp, catalog/fetch.cpp): built-in trust roots and endpoints, keys.json first,
// serial rollback guards, at most 2 endpoint restarts and 5 redirects (by hand, to allowed hosts only), 4 MiB per catalog
// file and 4096 bytes per .minisig, 403/429 back-off, an unreachable base falls through, a rejected one is the outcome
// and the last verified copy is then not used.
//
// Data (from main.dll's own path Mods/<Core>/dlls/main.dll, never from Lua): ue4ss/<Core>Data/catalog/state.json (the
// state, verify.ps1's keys), ue4ss/<Core>Data/catalog/copy/ (the last verified copy) and ue4ss/<Core>Data/downloads/
// (verified release files, <sha256>.zip). Outside Mods/, so updating or removing a mod never touches them.
//
//   <Core>_CatalogRefresh() -> job
//     Fetches and verifies the catalog (RunFetch with the state file and the copy). Outcomes: verify.ps1's codes (ok,
//     bad-signature, unknown-key, serial-rollback, schema-too-new, invalid-index, url-not-allowed, error). Payload of ok:
//     {"source":"network"|"copy","base":<url>|null,"index_issued","revoked_issued"|null,"details":[...],
//      "index":<the verified index>,"revoked":<the verified list>|null}; otherwise {"details":[...]}. An ok refresh
//     makes its index and revoked list the ones downloads use; any other outcome forgets them.
//   <Core>_CatalogDownload(id, version) -> job, or nil, reason before anything is fetched:
//     "busy", "no verified catalog" (no ok refresh in this session), "not in the catalog", "too large" (index size over
//     256 MiB), "downloads folder full" (512 MiB with this file), "data folder unknown". A version the revoked list
//     names (either action) gives a finished job with outcome "revoked". Otherwise the job downloads the index's url
//     (redirects only to github.com and GitHub's release-asset hosts), reads at most size + 1 bytes and keeps the file as
//     downloads/<sha256>.zip only when size and SHA-256 equal the index's. Outcomes: ok, size-mismatch, hash-mismatch,
//     url-not-allowed, unreachable, error. Payload of ok: {"id","version","sha256","size","file"}.
//   <Core>_CatalogIcon(id, version) -> job, or nil, reason before anything is fetched (Mod Manager v2 story 12):
//     the same argument checks and texts as Download. Reasons: "busy", "no verified catalog", "not in the catalog",
//     "no icon" (the version has no icon), "downloads folder full", "data folder unknown" (the verifier already bounds
//     the icon at 262144 bytes). A revoked version gives a finished job with outcome "revoked". When
//     downloads/<sha256>.png is already there with the index's size and SHA-256 (hashed synchronously, at most 256 KiB)
//     it gives a finished ok job without the worker, even while another job runs. Otherwise the worker fetches the
//     icon's url with Download's rules (redirect hosts, size + 1 read, .part-* then rename, a size or hash mismatch
//     keeps nothing) into downloads/<sha256>.png, which counts toward the 512 MiB cap. Outcomes are Download's. Payload
//     of ok: {"id","version","sha256","size","file","cached":true|false}. Only the verified 64-hex sha becomes a path.
//   <Core>_CatalogPoll(job) -> "running" | "done", outcome, message, payloadJson; nil, "unknown job" for a job that
//     never existed or is no longer kept (the last 8 finished jobs are).
//   <Core>_CatalogStage(id1, v1, c1, ..., idN, vN, cN) -> job, or nil, reason before anything is fetched (Mod Manager v2 story 5;
//     catalogs-by-url story 4: each c is "official" or an added catalog's key id and the pair resolves against that catalog only):
//     N 1..16 (id, version) pairs, each id through the normalizer (at most 200 bytes), each version semver (at most 128
//     bytes), no id twice. Reasons: "busy", "no verified index" (no ok refresh in this session), "applying" (apply.lock
//     held), "interrupted" (a journal without "done"), "data folder unknown". The job downloads, verifies, reads and maps
//     each pair's zip and merges it into story 3's staged plan (stage/install.hpp has the rules and outcomes). Payload
//     of ok: {"txn","owners":[{"id","version","name","files","bytes"}],"ops"}; otherwise {"failed":<id>|null}.
//     Story 6: an installed owner makes it an update (delete lines for the installed version's files the new zip
//     lacks; a downgrade only away from an installed version this catalog's revoked list names).
//   <Core>_CatalogUnstage(id, version) -> job, or nil, reason before anything is fetched (Mod Manager v2 story 6):
//     the same argument checks as one Stage pair (exactly 2 arguments) and the same reasons. The job stages the
//     removal of the installed (id, version): delete lines for its owned files and modstxt <Name> remove, merged by
//     owner (stage/install.hpp). Outcomes: ok, not-installed, changed, not-in-catalog, base-pack, story 2's download
//     outcomes, applying, interrupted, error. Payload of ok: {"txn","owners":[{"id","version","name","files","kept"}],
//     "ops"}; otherwise {"failed":<id>}.
// Catalogs added by URL (catalogs-by-url story 3; catalog/added.hpp has the layout and rules). Data: ue4ss/<Core>Data/
// catalogs/store.json (at most 64 KiB, 16 entries {id, url, key, name, owner, accepted}) and catalogs/<keyid>/ (state.json,
// copy/, icons/). The player's own text is the only source of a URL or key; each added catalog is verified by the one key
// it was accepted with (its schema 3 catalog block names it, and it must be the key that signed the index). The official
// catalog stays compiled and never touches these. Still one job at a time ("busy").
//   <Core>_CatalogList() -> json text | nil, reason: [{"id","official","url","name","owner","key","accepted"?}, ...], the
//     official catalog first (its flag comes from the compiled record only). Reasons: "data folder unknown", the store's
//     problem when catalogs/store.json is corrupt (it is left alone).
//   <Core>_CatalogPreview(url) -> job | nil, reason: url is the player's text (a string). Reasons: "bad url: <why>" (not
//     https, no host, user info, query or fragment, over 256 bytes, the official catalog's URL), "busy", "data folder
//     unknown". The job fetches the catalog and verifies it against the key its own block names; it keeps nothing on disk
//     and one pending preview in memory (a later preview replaces it; it goes stale after 10 minutes). Outcomes: ok,
//     unreachable, invalid-index (also: no or bad catalog block, schema 1 or 2, a built-in key), bad-signature,
//     unknown-key (the block key is not the signer), schema-too-new, url-not-allowed, error. Payload of ok: {"url","name",
//     "owner","key","fingerprint","serial","issued","packages","icon":{url,size,width,height}|null,"details"}.
//   <Core>_CatalogAccept(previewJob) -> job | nil, reason: previewJob is the number of a finished ok preview that is still
//     pending. Reasons: "no pending preview" (any other number, a second accept, a stale preview), "already added",
//     "16 catalogs are added", "official key", "busy", "data folder unknown", or the store's problem. The job fetches
//     again, verifies with exactly the previewed key and writes the catalog's folder and entry; a key other than the
//     previewed one is refused as outcome "key-changed" and nothing is kept. Payload of ok: refresh's.
//   <Core>_CatalogRefresh([id]) -> job | nil, reason: no id is the official catalog (as before; schema 3 is read too); id
//     is an added catalog's key id (16 hex digits, any case), "not added" for another. Verified against the pinned key
//     only. Outcomes: ok, re-keyed (signed by another key: the message names the catalog, its copy is not used),
//     unreachable (the last verified copy still verifies: the payload carries it, "source":"copy"), the verifier's codes.
//     Payload of ok: the official refresh's plus "catalog_id", "catalog_name", "catalog_owner", "icon_file" (path of a
//     verified PNG | null) and, when a declared icon failed a check, "icon_problem". Its revoked.json (signed by the same
//     key) applies to its own entries only.
//   <Core>_CatalogRemove(id) -> true | nil, reason: id is 16 hex digits. Deletes the entry and its folder. Reasons: "not
//     added", "official", "busy", "data folder unknown".
// Install, update and revoke by source catalog (catalogs-by-url story 4; stage/sources.hpp, stage/install.hpp). Download and Icon take an
// optional third argument and Unstage an optional third (the catalog: "official" or 16 hex digits), Stage a catalog per pair. A
// catalog with no verified index in this session is "catalog not refreshed" (or "catalog <status>": unreachable, re-keyed, rejected;
// an ok refresh or accept of an added catalog keeps its verified index and revoked list in memory, any other outcome and remove
// forget them). An installed mod is staged only against the catalog it was installed from ("wrong-source: ...") and only while
// that catalog is ok ("catalog-unavailable: ..."); core and the Mod Manager only from the official one (outcome not-official).
//   <Core>_CatalogInstalled() -> json text | nil, reason: [{"folder","id","version","catalog","recorded","state","catalog_name"?,
//     "updates"}, ...], the mods under Mods/ with a valid id and where each came from (sources.json; no record reads as official).
//     state: official | ok | unreachable | re-keyed | rejected | removed | unknown; updates: official or ok. Reasons: "data
//     folder unknown", the store's problem.
// Test build (CORE_CATALOG_TEST, build.ps1 -TestCatalog: native/build-test/main.dll, never packaged; build.ps1's package
// step refuses a main.dll carrying k_test_marker): only it reads ue4ss/<Core>Data/catalog-test.json, at most 64 KiB:
// {"keys": [{"role","name","key"}, ...] (story 2's -TrustedKeys list, trusted instead of the built-in keys),
//  "proxy": "<host>:<port>" (a named proxy instead of the system's), "pinCert": "<64 hex>" (the server certificate's
// SHA-256 instead of Windows' chain checks)}. Every field is optional; a file that is there but malformed fails every
// job with "error". Without the file the test build behaves like the shipped one.
// One job at a time: a start while one is queued or running answers nil, "busy" (but a cached or revoked icon, which
// needs no worker). Arguments: Refresh takes none; Download and Icon
// two strings (id through the mod id normalizer, at most 200 bytes; version semver, at most 128 bytes); Poll one
// integer 1..2^53-1. Anything else raises "<fn>: <problem>". The worker never touches Lua or a UObject; it catches
// everything.
#include "catalog.hpp"

#include <atomic>
#include <condition_variable>
#include <deque>
#include <format>
#include <memory>
#include <mutex>
#include <chrono>
#include <map>
#include <optional>
#include <thread>

#include "catalog/added.hpp"
#include "catalog/fetch.hpp"
#include "catalog/json.hpp"
#include "catalog/verify.hpp"
#include "core_config.hpp"
#include "stage/install.hpp"
#include "stage/sources.hpp"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <Windows.h>

namespace core_native::catalog_natives
{
    const std::string g_fn_refresh = std::string{CORE_NAME} + "_CatalogRefresh";
    const std::string g_fn_download = std::string{CORE_NAME} + "_CatalogDownload";
    const std::string g_fn_icon = std::string{CORE_NAME} + "_CatalogIcon";
    const std::string g_fn_poll = std::string{CORE_NAME} + "_CatalogPoll";
    const std::string g_fn_stage = std::string{CORE_NAME} + "_CatalogStage";
    const std::string g_fn_unstage = std::string{CORE_NAME} + "_CatalogUnstage";
    const std::string g_fn_list = std::string{CORE_NAME} + "_CatalogList";
    const std::string g_fn_preview = std::string{CORE_NAME} + "_CatalogPreview";
    const std::string g_fn_accept = std::string{CORE_NAME} + "_CatalogAccept";
    const std::string g_fn_remove = std::string{CORE_NAME} + "_CatalogRemove";
    const std::string g_fn_installed = std::string{CORE_NAME} + "_CatalogInstalled";

    namespace
    {
        namespace cat = ::catalog;
        namespace fs = std::filesystem;
        using cat::json::Value;

        constexpr int64_t k_max_job = (int64_t{1} << 53) - 1;
        constexpr size_t k_kept = 8;
        constexpr size_t k_max_version = 128;

        // The verified catalog downloads and stages use (an ok refresh's).
        struct Verified
        {
            Value ix;
            std::optional<Value> rv;
        };

        struct Job
        {
            enum class Kind
            {
                Refresh,
                Download,
                Stage,
                Unstage,
                Icon,
                Preview,      // catalogs added by URL
                Accept,
                RefreshAdded
            } kind = Kind::Refresh;
            int64_t id = 0;
            std::string url;                 // Preview
            cat::added::Pending pending;     // Accept
            cat::added::Entry entry;         // RefreshAdded
            cat::fetch::Plan plan;
            std::vector<core_stage::install::Item> items; // Stage
            std::shared_ptr<const Verified> verified;     // Unstage: the catalog it was asked against (an empty index when it has none)
            std::vector<std::shared_ptr<const Verified>> verifieds; // Stage: each pair's own catalog, in items' order
            std::string outcome, message, payload;
        };

        std::mutex g_mu;
        std::condition_variable g_cv;
        std::thread* g_thread = nullptr; // never a static std::thread: one left joinable at process exit would terminate
        bool g_stop = false;
        std::optional<Job> g_pending;
        int64_t g_running = 0;
        std::deque<Job> g_finished;
        int64_t g_next = 1;
        std::shared_ptr<const Verified> g_verified;
        // Catalogs-by-url story 4: each added catalog's verified index and revoked list (key id -> verified; set by an ok or
        // unreachable-with-copy refresh, forgotten by any rejection and by remove) and what its last refresh said (key id ->
        // "ok" | "unreachable" | "re-keyed" | "rejected"), so installed mods can be marked. Under g_mu.
        std::map<std::string, std::shared_ptr<const Verified>> g_added_verified;
        std::map<std::string, std::string> g_status;
        // The one pending preview (catalog/added.hpp): set by a finished ok preview, consumed by an accept that is queued.
        cat::added::PendingPreview g_preview;
        std::atomic<bool> g_cancel{false};
        cat::fetch::Transport* g_transport = nullptr; // the running job's, under g_mu

        // ue4ss/<Core>Data from this DLL's path ue4ss/Mods/<Core>/dlls/main.dll; empty when the layout differs.
        fs::path data_dir()
        {
            HMODULE self = nullptr;
            if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, reinterpret_cast<LPCWSTR>(&data_dir),
                                    &self))
            {
                return {};
            }
            std::vector<wchar_t> buf(MAX_PATH);
            std::wstring dll;
            while (buf.size() <= 32768)
            {
                const DWORD n = GetModuleFileNameW(self, buf.data(), static_cast<DWORD>(buf.size()));
                if (n == 0) return {};
                if (n < buf.size())
                {
                    dll.assign(buf.data(), n);
                    break;
                }
                buf.resize(buf.size() * 2);
            }
            const fs::path dlls = fs::path{dll}.parent_path();
            const fs::path mod = dlls.parent_path();
            const fs::path mods = mod.parent_path();
            const fs::path ue4ss = mods.parent_path();
            auto same = [](const fs::path& p, const std::wstring& name) {
                const std::wstring leaf = p.filename().wstring();
                return CompareStringOrdinal(leaf.c_str(), static_cast<int>(leaf.size()), name.c_str(), static_cast<int>(name.size()), TRUE) == CSTR_EQUAL;
            };
            if (ue4ss.empty() || !same(dlls, L"dlls") || !same(mod, cat::widen(CORE_NAME)) || !same(mods, L"Mods")) return {};
            return ue4ss / cat::widen(std::string{CORE_NAME} + "Data");
        }

        Result nil_reason(std::string why)
        {
            Result r;
            r.kind = Result::Kind::NilText;
            r.text = std::move(why);
            return r;
        }
        Result integer(int64_t v)
        {
            Result r;
            r.kind = Result::Kind::Integer;
            r.integer = v;
            return r;
        }

        // At most 64 printable bytes of what a caller passed, for an error message.
        std::string echo(std::string_view s)
        {
            std::string out;
            for (const unsigned char c : s.substr(0, 64)) out += (c >= 0x20 && c <= 0x7E) ? static_cast<char>(c) : '?';
            if (s.size() > 64) out += "...";
            return out;
        }

        std::string strip_bom(const std::string& s)
        {
            return s.rfind("\xEF\xBB\xBF", 0) == 0 ? s.substr(3) : s;
        }

        std::string details_json(const std::vector<std::string>& details)
        {
            Value arr = Value::array();
            for (const auto& d : details) arr.items.push_back(Value::string(d));
            return cat::json::write(arr);
        }

#ifdef CORE_CATALOG_TEST
        // build.ps1's package step refuses any main.dll holding these bytes (Mod Manager v2 story 6).
        const char k_test_marker[] = "NN-CORE-CATALOG-TEST-BUILD-NEVER-PACKAGE";
        // catalog-test.json, read by the worker before each job (worker thread only).
        struct TestConfig
        {
            bool present = false;
            std::optional<Value> keys;
            std::string proxy, pin;
        };
        TestConfig g_test;

        // "" when the file is absent or good (g_test set), else why it is refused.
        std::string read_test_config(const fs::path& data)
        {
            g_test = TestConfig{};
            const fs::path f = data / L"catalog-test.json";
            if (!cat::is_file(f)) return {};
            std::vector<uint8_t> bytes;
            bool too_big = false;
            if (!cat::read_file(f, 64 * 1024, bytes, &too_big)) return too_big ? "catalog-test.json is over 64 KiB" : "catalog-test.json could not be read";
            Value j;
            std::string err;
            if (!cat::json::parse(std::string_view{reinterpret_cast<const char*>(bytes.data()), bytes.size()}, j, err, 8) || !j.is_obj()) return "catalog-test.json is not a JSON object";
            TestConfig c;
            c.present = true;
            for (size_t m = 0; m < j.keys.size(); ++m)
            {
                const std::string& k = j.keys[m];
                const Value& v = j.vals[m];
                if (k == "keys")
                {
                    if (!v.is_arr() || v.items.empty() || v.items.size() > 8) return "catalog-test.json: keys must be an array of 1 to 8 keys";
                    c.keys = v;
                }
                else if (k == "proxy")
                {
                    if (!v.is_str() || v.s.empty() || v.s.size() > 64 || v.s.find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-:") != std::string::npos)
                        return "catalog-test.json: proxy must be <host>:<port> (at most 64 bytes)";
                    c.proxy = v.s;
                }
                else if (k == "pinCert")
                {
                    if (!v.is_str() || !cat::is_sha256(v.s)) return "catalog-test.json: pinCert must be 64 hex digits";
                    c.pin = v.s;
                }
                else
                {
                    return "catalog-test.json: unknown field " + echo(k);
                }
            }
            g_test = std::move(c);
            logf("catalog: {}: catalog-test.json read (keys {}, proxy {}, pinned certificate {})", k_test_marker, g_test.keys ? std::to_string(g_test.keys->items.size()) : std::string{"built-in"},
                 g_test.proxy.empty() ? std::string{"system"} : g_test.proxy, g_test.pin.empty() ? "no" : "yes");
            return {};
        }
#endif

        cat::fetch::Options transport_options()
        {
            cat::fetch::Options o;
            o.user_agent = std::string{CORE_NAME} + "/" + CORE_VERSION;
#ifdef CORE_CATALOG_TEST
            o.proxy = g_test.proxy;
            o.pin_sha256 = g_test.pin;
#endif
            return o;
        }

        // Runs t's job with a transport the destructor can cancel.
        template <typename Body>
        void with_transport(Body&& body)
        {
            auto t = cat::fetch::make_transport(transport_options());
            {
                std::lock_guard g{g_mu};
                g_transport = t.get();
                if (g_cancel.load()) t->cancel();
            }
            struct Clear
            {
                ~Clear()
                {
                    std::lock_guard g{g_mu};
                    g_transport = nullptr;
                }
            } clear;
            body(*t);
        }

        constexpr const char* k_official = "official";

        // The verified index of a catalog ("official" or a key id), or null. Under g_mu.
        std::shared_ptr<const Verified> verified_of(const std::string& catalog)
        {
            if (catalog == k_official) return g_verified;
            const auto it = g_added_verified.find(catalog);
            return it == g_added_verified.end() ? nullptr : it->second;
        }
        // Why a catalog has no verified index. Under g_mu.
        std::string unavailable(const std::string& catalog)
        {
            if (catalog == k_official) return "no verified index";
            const auto it = g_status.find(catalog);
            return it == g_status.end() ? "catalog not refreshed" : "catalog " + it->second;
        }
        // An optional catalog argument: "" or "official" is the official catalog; 16 hex digits an added one (upper-cased).
        std::string catalog_arg(const std::string& fn, int position, const std::string& in)
        {
            if (in.empty() || in == k_official) return k_official;
            const std::string id = cat::added::normalize_id(in);
            if (id.empty()) throw ArgError(std::format("{}: argument {} (catalog) must be 'official' or 16 hex digits, got '{}'", fn, position, echo(in)));
            return id == cat::added::official_id() ? std::string{k_official} : id;
        }

        // Whether each pair may be staged against its catalog now, from what is installed: "" when it may. A mod installed
        // from an added catalog is not updated while that catalog is unreachable, re-keyed or removed (CAP-8: no
        // updates), and a mod is never updated from a catalog other than its source (core's stage checks that again against
        // its verified record). Reads sources.json and the Mods folder; never throws.
        std::string stage_source_problem(const core_stage::Layout& l, const std::vector<core_stage::install::Item>& items)
        {
            try
            {
                const auto rec = core_stage::sources::load(l);
                const auto installed = core_stage::sources::scan(l, rec);
                for (const auto& it : items)
                {
                    for (const auto& i : installed)
                    {
                        if (i.id != it.id) continue;
                        if (i.catalog != it.catalog) return "wrong-source: " + it.id + " is installed from " + (i.catalog == k_official ? std::string{"the official catalog"} : "catalog " + i.catalog);
                        if (i.catalog != k_official)
                        {
                            std::lock_guard g{g_mu};
                            const auto st = g_status.find(i.catalog);
                            if (st == g_status.end() || st->second != "ok") return "catalog-unavailable: " + it.id + " is installed from catalog " + i.catalog + ", which is " + (st == g_status.end() ? std::string{"not refreshed"} : st->second);
                        }
                    }
                }
            }
            catch (const std::exception& e)
            {
                return std::string{"error: "} + e.what();
            }
            return {};
        }

        // After an added catalog's refresh or accept: remember its status and (ok, or unreachable with its verified copy)
        // its verified index and revoked list from the payload; any other outcome forgets them (a re-keyed catalog's
        // earlier copy is not used, CAP-2).
        void keep_added(const std::string& id, const cat::added::Outcome& o)
        {
            if (id.empty()) return;
            std::shared_ptr<const Verified> v;
            if (o.outcome == "ok" || o.outcome == "unreachable")
            {
                Value p;
                std::string err;
                if (cat::json::parse(o.payload, p, err, 64) && p.is_obj())
                {
                    const Value* ix = p.get("index");
                    const Value* rv = p.get("revoked");
                    if (ix && ix->is_obj())
                    {
                        auto nv = std::make_shared<Verified>();
                        nv->ix = *ix;
                        if (rv && rv->is_obj()) nv->rv = *rv;
                        v = std::move(nv);
                    }
                }
            }
            const std::string status = o.outcome == "ok" ? "ok" : o.outcome == "unreachable" ? "unreachable" : o.outcome == "re-keyed" ? "re-keyed" : "rejected";
            std::lock_guard g{g_mu};
            g_status[id] = status;
            if (v) g_added_verified[id] = std::move(v);
            else g_added_verified.erase(id);
        }

        void run_refresh(Job& job, const fs::path& data)
        {
            cat::Verifier v;
            try
            {
                v.state_file = data / L"catalog" / L"state.json";
#ifdef CORE_CATALOG_TEST
                if (g_test.keys)
                {
                    v.note("trust: catalog-test.json (test build, " + std::to_string(g_test.keys->items.size()) + " keys)");
                    v.trust_list(*g_test.keys);
                }
                else
#endif
                {
                    v.note("trust: built-in (3 keys)");
                    v.trust_builtin();
                }
                v.trust_saved_next();
                const fs::path copy = data / L"catalog" / L"copy";
                std::error_code ec;
                fs::create_directories(copy, ec);
                if (ec) cat::fail("error", "the catalog folder could not be created: " + cat::shown(copy));
                std::optional<cat::fetch::RunResult> res;
                with_transport([&](cat::fetch::Transport& t) { res = cat::fetch::run_fetch(v, t, {copy, ""}); });
                auto verified = std::make_shared<Verified>();
                verified->ix = res->ix;
                verified->rv = res->rv;
                std::vector<std::string> what;
                if (res->keys) what.push_back("keys.json serial " + std::to_string(res->keys->doc.get("serial")->i));
                what.push_back("index serial " + std::to_string(res->ix.get("serial")->i));
                if (res->rv) what.push_back("revoked list serial " + std::to_string(res->rv->get("serial")->i));
                std::string msg;
                for (size_t i = 0; i < what.size(); ++i) msg += (i ? " and " : "") + what[i];
                job.outcome = "ok";
                job.message = msg + " verified" + (res->from.empty() ? " (verified copy in " + cat::shown(copy) + ")" : " from " + res->from);
                std::string p = "{\"source\":";
                p += res->from.empty() ? "\"copy\",\"base\":null" : "\"network\",\"base\":" + cat::json::quote(res->from);
                p += ",\"index_issued\":" + cat::json::quote(res->ix.get("issued")->s);
                p += ",\"revoked_issued\":" + (res->rv ? cat::json::quote(res->rv->get("issued")->s) : std::string{"null"});
                p += ",\"details\":" + details_json(v.details);
                p += ",\"index\":" + strip_bom(v.last_index_text);
                p += ",\"revoked\":" + (res->rv ? strip_bom(v.last_revoked_text) : std::string{"null"});
                p += "}";
                job.payload = std::move(p);
                std::lock_guard g{g_mu};
                g_verified = std::move(verified);
                return;
            }
            catch (const cat::Reject& r)
            {
                job.outcome = r.code;
                job.message = r.message;
            }
            catch (const cat::Unreachable& u)
            {
                job.outcome = "error";
                job.message = "unexpected failure: " + u.message;
            }
            catch (const std::exception& e)
            {
                job.outcome = "error";
                job.message = std::string{"unexpected failure: "} + e.what();
            }
            job.payload = "{\"details\":" + details_json(v.details) + "}";
            // A rejected (or failed) refresh: what an earlier one verified is no longer used.
            std::lock_guard g{g_mu};
            g_verified.reset();
        }

        void finish_added(Job& job, const cat::added::Outcome& o)
        {
            job.outcome = o.outcome;
            job.message = o.message;
            job.payload = o.payload;
        }

        void run_preview(Job& job, const fs::path& data)
        {
            cat::added::Pending pending;
            cat::added::Outcome o;
            with_transport([&](cat::fetch::Transport& t) { o = cat::added::preview(t, data, job.url, pending, g_cancel); });
            job.outcome = o.outcome;
            job.message = o.message;
            job.payload = o.payload;
            std::lock_guard g{g_mu};
            g_preview.clear(); // a failed preview leaves nothing pending
            if (o.outcome == "ok") g_preview.set(job.id, std::move(pending), std::chrono::steady_clock::now());
        }

        void run_accept(Job& job, const fs::path& data)
        {
            cat::added::Outcome o;
            with_transport([&](cat::fetch::Transport& t) { o = cat::added::accept(t, data, job.pending, g_cancel); });
            finish_added(job, o);
            if (o.outcome == "ok") keep_added(job.pending.key_id, o);
        }

        void run_refresh_added(Job& job, const fs::path& data)
        {
            cat::added::Outcome o;
            with_transport([&](cat::fetch::Transport& t) { o = cat::added::refresh(t, data, job.entry, g_cancel); });
            finish_added(job, o);
            keep_added(job.entry.id, o);
        }

        void run_download(Job& job, const fs::path& data)
        {
            cat::Verifier v;
            const auto& plan = job.plan;
            try
            {
                fs::path file;
                with_transport([&](cat::fetch::Transport& t) {
                    file = cat::fetch::download_with_state(v, t, plan, data / L"downloads", data / L"catalog" / L"state.json", g_cancel);
                });
                job.outcome = "ok";
                job.message = plan.what() + " downloaded";
                job.payload = job.kind == Job::Kind::Icon ? cat::fetch::download_payload(plan, &file, false) : cat::fetch::download_payload(plan, &file);
                return;
            }
            catch (const cat::Reject& r)
            {
                job.outcome = r.code;
                job.message = r.message;
            }
            catch (const cat::Unreachable& u)
            {
                job.outcome = "unreachable";
                job.message = u.message;
            }
            catch (const std::exception& e)
            {
                job.outcome = "error";
                job.message = std::string{"unexpected failure: "} + e.what();
            }
            job.payload = cat::fetch::download_payload(plan, nullptr);
        }

        // The layout from this DLL's own path (Mods/<Core>/dlls/main.dll); false when it differs.
        bool own_layout(core_stage::Layout& l)
        {
            HMODULE self = nullptr;
            if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, reinterpret_cast<LPCWSTR>(&own_layout),
                                    &self))
            {
                return false;
            }
            return core_stage::layout_from_module(core_stage::module_file(self), cat::widen(CORE_NAME), l);
        }

        void run_stage(Job& job, const fs::path& data)
        {
            core_stage::Layout l;
            if (!own_layout(l) || job.verifieds.size() != job.items.size() || job.items.empty())
            {
                job.outcome = "error";
                job.message = "data folder unknown";
                job.payload = "{\"failed\":null}";
                return;
            }
            // Each pair resolves against its own catalog's verified index (catalogs-by-url story 4).
            for (size_t k = 0; k < job.items.size(); ++k)
            {
                job.items[k].ix = &job.verifieds[k]->ix;
                job.items[k].rv = job.verifieds[k]->rv ? &*job.verifieds[k]->rv : nullptr;
            }
            core_stage::install::Outcome o;
            with_transport([&](cat::fetch::Transport& t) {
                o = core_stage::install::run_stage(l, job.verifieds[0]->ix, job.verifieds[0]->rv ? &*job.verifieds[0]->rv : nullptr, job.items, t,
                                                   data / L"catalog" / L"state.json", g_cancel);
            });
            for (const auto& d : o.details) logf("catalog: stage job {}: {}", job.id, d);
            job.outcome = o.outcome;
            job.message = o.message;
            job.payload = o.payload;
        }

        // Story 6: the removal of one installed (id, version).
        void run_unstage(Job& job, const fs::path& data)
        {
            core_stage::Layout l;
            if (!own_layout(l) || !job.verified || job.items.size() != 1)
            {
                job.outcome = "error";
                job.message = "data folder unknown";
                job.payload = "{\"failed\":null}";
                return;
            }
            core_stage::install::Outcome o;
            with_transport([&](cat::fetch::Transport& t) {
                o = core_stage::install::run_unstage(l, job.verified->ix, job.items[0], t, data / L"catalog" / L"state.json", g_cancel);
            });
            for (const auto& d : o.details) logf("catalog: unstage job {}: {}", job.id, d);
            job.outcome = o.outcome;
            job.message = o.message;
            job.payload = o.payload;
        }

        void worker()
        {
            while (true)
            {
                Job job;
                {
                    std::unique_lock lk{g_mu};
                    g_cv.wait(lk, [] { return g_stop || g_pending.has_value(); });
                    if (g_stop) return;
                    job = std::move(*g_pending);
                    g_pending.reset();
                    g_running = job.id;
                }
                const char* what = job.kind == Job::Kind::Refresh    ? "refresh"
                                   : job.kind == Job::Kind::Download ? "download"
                                   : job.kind == Job::Kind::Icon     ? "icon"
                                   : job.kind == Job::Kind::Stage    ? "stage"
                                   : job.kind == Job::Kind::Preview  ? "preview"
                                   : job.kind == Job::Kind::Accept   ? "accept"
                                   : job.kind == Job::Kind::RefreshAdded ? "refresh-added"
                                                                     : "unstage";
                try
                {
                    const fs::path data = data_dir();
#ifdef CORE_CATALOG_TEST
                    const std::string bad_test = data.empty() ? std::string{} : read_test_config(data);
#else
                    const std::string bad_test;
#endif
                    if (data.empty())
                    {
                        job.outcome = "error";
                        job.message = "data folder unknown";
                        job.payload = "{}";
                    }
                    else if (!bad_test.empty())
                    {
                        job.outcome = "error";
                        job.message = bad_test;
                        job.payload = "{}";
                    }
                    else if (job.kind == Job::Kind::Refresh)
                    {
                        run_refresh(job, data);
                    }
                    else if (job.kind == Job::Kind::Preview)
                    {
                        run_preview(job, data);
                    }
                    else if (job.kind == Job::Kind::Accept)
                    {
                        run_accept(job, data);
                    }
                    else if (job.kind == Job::Kind::RefreshAdded)
                    {
                        run_refresh_added(job, data);
                    }
                    else if (job.kind == Job::Kind::Stage)
                    {
                        run_stage(job, data);
                    }
                    else if (job.kind == Job::Kind::Unstage)
                    {
                        run_unstage(job, data);
                    }
                    else
                    {
                        // Download and Icon: the same path; the plan's extension names the kept file.
                        run_download(job, data);
                    }
                }
                catch (const std::exception& e)
                {
                    job.outcome = "error";
                    job.message = std::string{"unexpected failure: "} + e.what();
                    job.payload = "{}";
                }
                catch (...)
                {
                    job.outcome = "error";
                    job.message = "unexpected failure (unknown C++ exception)";
                    job.payload = "{}";
                }
                logf("catalog: {} job {} done: {}: {}", what, job.id, job.outcome, job.message);
                std::lock_guard g{g_mu};
                g_running = 0;
                g_finished.push_back(std::move(job));
                while (g_finished.size() > k_kept) g_finished.pop_front();
            }
        }

        // Under g_mu: queues job and starts the worker on first use.
        int64_t queue(Job job)
        {
            job.id = g_next++;
            const int64_t id = job.id;
            g_pending = std::move(job);
            if (!g_thread) g_thread = new std::thread(&worker);
            g_cv.notify_all();
            return id;
        }
        bool busy() { return g_pending.has_value() || g_running != 0; }
    } // namespace

    int l_refresh(const Lua& lua)
    {
        return guarded(lua, g_fn_refresh, [&] {
            const int n = lua.get_stack_size();
            if (n > 1) throw ArgError(std::format("{}: takes no argument or an id", g_fn_refresh));
            std::string added_id;
            if (n == 1)
            {
                if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 1 (id) must be a string, got {}", g_fn_refresh, describe_first_arg(lua)));
                const std::string in{lua.get_string(1)};
                added_id = cat::added::normalize_id(in);
                if (added_id.empty()) throw ArgError(std::format("{}: argument 1 (id) must be 16 hex digits, got '{}'", g_fn_refresh, echo(in)));
                if (added_id == cat::added::official_id()) added_id.clear(); // the official catalog's own id means the official one
            }
            const fs::path data = data_dir();
            if (data.empty()) return nil_reason("data folder unknown");
            cat::added::Entry entry;
            if (!added_id.empty())
            {
                cat::added::Store store;
                if (auto problem = cat::added::load_store(data, store); !problem.empty()) return nil_reason(problem);
                const auto* e = cat::added::find(store, added_id);
                if (!e) return nil_reason("not added");
                entry = *e;
            }
            std::lock_guard g{g_mu};
            if (g_stop) return nil_reason("busy");
            if (busy()) return nil_reason("busy");
            Job job;
            if (!added_id.empty())
            {
                job.kind = Job::Kind::RefreshAdded;
                job.entry = std::move(entry);
                const int64_t jid = queue(std::move(job));
                logf("catalog: refresh job {} started (added catalog {})", jid, added_id);
                return integer(jid);
            }
            job.kind = Job::Kind::Refresh;
            const int64_t id = queue(std::move(job));
            logf("catalog: refresh job {} started", id);
            return integer(id);
        });
    }

    int l_download(const Lua& lua)
    {
        return guarded(lua, g_fn_download, [&] {
            const std::string& fn = g_fn_download;
            const int n = lua.get_stack_size();
            if (n < 2 || n > 3) throw ArgError(std::format("{}: expected 2 or 3 arguments (id, version[, catalog]), got {}", fn, n));
            // Arguments are taken from the bottom of the stack: each read removes argument 1.
            if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 1 (id) must be a string, got {}", fn, describe_first_arg(lua)));
            const std::string id_in{lua.get_string(1)};
            if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 2 (version) must be a string, got {}", fn, describe_first_arg(lua)));
            const std::string version{lua.get_string(1)};
            std::string catalog = k_official;
            if (n == 3)
            {
                if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 3 (catalog) must be a string, got {}", fn, describe_first_arg(lua)));
                catalog = catalog_arg(fn, 3, std::string{lua.get_string(1)});
            }
            const auto nid = cat::modid::normalize(id_in);
            if (!nid.error.empty()) throw ArgError(std::format("{}: argument 1 (id): {}", fn, nid.error));
            if (version.size() > k_max_version) throw ArgError(std::format("{}: argument 2 (version) must be at most {} bytes, got {}", fn, k_max_version, version.size()));
            if (!cat::is_semver(version)) throw ArgError(std::format("{}: argument 2 (version) is not semver: '{}'", fn, echo(version)));
            const fs::path data = data_dir();
            if (data.empty()) return nil_reason("data folder unknown");
            std::shared_ptr<const Verified> verified;
            {
                std::lock_guard g{g_mu};
                if (g_stop || busy()) return nil_reason("busy");
                verified = verified_of(catalog);
                if (!verified) return nil_reason(catalog == k_official ? std::string{"no verified catalog"} : unavailable(catalog));
            }
            std::string reason;
            const auto plan = cat::fetch::plan_download(verified->ix, verified->rv ? &*verified->rv : nullptr, nid.id, version, data / L"downloads", reason);
            if (!plan) return nil_reason(reason);
            std::lock_guard g{g_mu};
            if (g_stop || busy()) return nil_reason("busy");
            if (!plan->revoked.empty())
            {
                // Revoked (either action): a finished job, nothing fetched.
                Job job;
                job.kind = Job::Kind::Download;
                job.id = g_next++;
                job.plan = *plan;
                job.outcome = "revoked";
                job.message = plan->revoked;
                job.payload = cat::fetch::download_payload(*plan, nullptr);
                const int64_t id = job.id;
                logf("catalog: download job {} refused: {}", id, plan->revoked);
                g_finished.push_back(std::move(job));
                while (g_finished.size() > k_kept) g_finished.pop_front();
                return integer(id);
            }
            Job job;
            job.kind = Job::Kind::Download;
            job.plan = *plan;
            const int64_t id = queue(std::move(job));
            logf("catalog: download job {} started ({} {})", id, plan->id, plan->version);
            return integer(id);
        });
    }

    // Mod Manager v2 story 12: a version's icon, through Download's path (the plan's extension ".png").
    int l_icon(const Lua& lua)
    {
        return guarded(lua, g_fn_icon, [&] {
            const std::string& fn = g_fn_icon;
            const int n = lua.get_stack_size();
            if (n < 2 || n > 3) throw ArgError(std::format("{}: expected 2 or 3 arguments (id, version[, catalog]), got {}", fn, n));
            // Arguments are taken from the bottom of the stack: each read removes argument 1.
            if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 1 (id) must be a string, got {}", fn, describe_first_arg(lua)));
            const std::string id_in{lua.get_string(1)};
            if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 2 (version) must be a string, got {}", fn, describe_first_arg(lua)));
            const std::string version{lua.get_string(1)};
            std::string catalog = k_official;
            if (n == 3)
            {
                if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 3 (catalog) must be a string, got {}", fn, describe_first_arg(lua)));
                catalog = catalog_arg(fn, 3, std::string{lua.get_string(1)});
            }
            const auto nid = cat::modid::normalize(id_in);
            if (!nid.error.empty()) throw ArgError(std::format("{}: argument 1 (id): {}", fn, nid.error));
            if (version.size() > k_max_version) throw ArgError(std::format("{}: argument 2 (version) must be at most {} bytes, got {}", fn, k_max_version, version.size()));
            if (!cat::is_semver(version)) throw ArgError(std::format("{}: argument 2 (version) is not semver: '{}'", fn, echo(version)));
            const fs::path data = data_dir();
            if (data.empty()) return nil_reason("data folder unknown");
            std::shared_ptr<const Verified> verified;
            bool was_busy = false;
            std::string why_none;
            {
                std::lock_guard g{g_mu};
                if (g_stop) return nil_reason("busy");
                was_busy = busy();
                verified = verified_of(catalog);
                if (!verified) why_none = catalog == k_official ? std::string{"no verified catalog"} : unavailable(catalog);
            }
            // While a job runs only a cached or revoked icon is answered (no worker needed); the rest is "busy".
            if (!verified) return nil_reason(was_busy ? "busy" : why_none);
            std::string reason;
            const fs::path downloads = data / L"downloads";
            const auto plan = cat::fetch::plan_icon(verified->ix, verified->rv ? &*verified->rv : nullptr, nid.id, version, downloads, reason);
            if (!plan) return nil_reason(reason);
            // Revoked, or already there (the check reads at most 256 KiB: the verifier's icon bound), outside the lock.
            const auto fin = cat::fetch::icon_without_worker(*plan, downloads);
            std::lock_guard g{g_mu};
            if (g_stop) return nil_reason("busy");
            if (fin)
            {
                // A finished job, nothing fetched (the test exe's -Icon gives the same answer).
                Job job;
                job.kind = Job::Kind::Icon;
                job.id = g_next++;
                job.plan = *plan;
                job.outcome = fin->outcome;
                job.message = fin->message;
                job.payload = fin->payload;
                logf("catalog: icon job {} done without the worker: {}: {}", job.id, job.outcome, job.message);
                const int64_t id = job.id;
                g_finished.push_back(std::move(job));
                while (g_finished.size() > k_kept) g_finished.pop_front();
                return integer(id);
            }
            if (busy()) return nil_reason("busy");
            Job job;
            job.kind = Job::Kind::Icon;
            job.plan = *plan;
            const int64_t id = queue(std::move(job));
            logf("catalog: icon job {} started ({} {})", id, plan->id, plan->version);
            return integer(id);
        });
    }

    int l_stage(const Lua& lua)
    {
        return guarded(lua, g_fn_stage, [&] {
            const std::string& fn = g_fn_stage;
            constexpr size_t max_pairs = core_stage::install::k_max_pairs;
            const int n = lua.get_stack_size();
            if (n < 3 || n > static_cast<int>(3 * max_pairs))
                throw ArgError(std::format("{}: expected 1 to {} (id, version, catalog) triples (3 to {} arguments), got {}", fn, max_pairs, 3 * max_pairs, n));
            if (n % 3 != 0) throw ArgError(std::format("{}: expected (id, version, catalog) triples, got {} arguments", fn, n));
            std::vector<core_stage::install::Item> items;
            // Arguments are taken from the bottom of the stack: each read removes argument 1.
            for (int k = 1; k <= n; k += 3)
            {
                if (!lua.is_string(1)) throw ArgError(std::format("{}: argument {} (id) must be a string, got {}", fn, k, describe_first_arg(lua)));
                const std::string id_in{lua.get_string(1)};
                if (!lua.is_string(1)) throw ArgError(std::format("{}: argument {} (version) must be a string, got {}", fn, k + 1, describe_first_arg(lua)));
                const std::string version{lua.get_string(1)};
                if (!lua.is_string(1)) throw ArgError(std::format("{}: argument {} (catalog) must be a string, got {}", fn, k + 2, describe_first_arg(lua)));
                const std::string catalog = catalog_arg(fn, k + 2, std::string{lua.get_string(1)});
                const auto nid = cat::modid::normalize(id_in);
                if (!nid.error.empty()) throw ArgError(std::format("{}: argument {} (id): {}", fn, k, nid.error));
                if (version.size() > k_max_version) throw ArgError(std::format("{}: argument {} (version) must be at most {} bytes, got {}", fn, k + 1, k_max_version, version.size()));
                if (!cat::is_semver(version)) throw ArgError(std::format("{}: argument {} (version) is not semver: '{}'", fn, k + 1, echo(version)));
                for (const auto& it : items)
                    if (it.id == nid.id) throw ArgError(std::format("{}: argument {} (id): {} is listed twice", fn, k, nid.id));
                items.push_back({nid.id, version, catalog});
            }
            core_stage::Layout l;
            if (data_dir().empty() || !own_layout(l)) return nil_reason("data folder unknown");
            std::vector<std::shared_ptr<const Verified>> verifieds;
            {
                std::lock_guard g{g_mu};
                if (g_stop || busy()) return nil_reason("busy");
                for (const auto& it : items)
                {
                    auto v = verified_of(it.catalog);
                    if (!v) return nil_reason(unavailable(it.catalog));
                    verifieds.push_back(std::move(v));
                }
            }
            if (const std::string b = core_stage::install::blocked(l); !b.empty()) return nil_reason(b);
            // An installed mod is updated only from the catalog it came from, and only while that catalog is usable (CAP-7, CAP-8).
            if (const std::string why = stage_source_problem(l, items); !why.empty()) return nil_reason(why);
            std::lock_guard g{g_mu};
            if (g_stop || busy()) return nil_reason("busy");
            Job job;
            job.kind = Job::Kind::Stage;
            job.items = std::move(items);
            job.verifieds = std::move(verifieds);
            std::string list;
            for (const auto& it : job.items) list += (list.empty() ? "" : ", ") + it.id + " " + it.version + (it.catalog == k_official ? "" : " @" + it.catalog);
            const int64_t id = queue(std::move(job));
            logf("catalog: stage job {} started ({})", id, list);
            return integer(id);
        });
    }

    int l_unstage(const Lua& lua)
    {
        return guarded(lua, g_fn_unstage, [&] {
            const std::string& fn = g_fn_unstage;
            const int n = lua.get_stack_size();
            if (n < 2 || n > 3) throw ArgError(std::format("{}: expected 2 or 3 arguments (id, version[, catalog]), got {}", fn, n));
            // Arguments are taken from the bottom of the stack: each read removes argument 1.
            if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 1 (id) must be a string, got {}", fn, describe_first_arg(lua)));
            const std::string id_in{lua.get_string(1)};
            if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 2 (version) must be a string, got {}", fn, describe_first_arg(lua)));
            const std::string version{lua.get_string(1)};
            std::string catalog;
            if (n == 3)
            {
                if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 3 (catalog) must be a string, got {}", fn, describe_first_arg(lua)));
                catalog = catalog_arg(fn, 3, std::string{lua.get_string(1)});
            }
            const auto nid = cat::modid::normalize(id_in);
            if (!nid.error.empty()) throw ArgError(std::format("{}: argument 1 (id): {}", fn, nid.error));
            if (version.size() > k_max_version) throw ArgError(std::format("{}: argument 2 (version) must be at most {} bytes, got {}", fn, k_max_version, version.size()));
            if (!cat::is_semver(version)) throw ArgError(std::format("{}: argument 2 (version) is not semver: '{}'", fn, echo(version)));
            core_stage::Layout l;
            if (data_dir().empty() || !own_layout(l)) return nil_reason("data folder unknown");
            // The catalog is the one the mod was installed from (its record), unless the caller names one: a name that is not
            // the source is refused. A source with no verified index (removed, unreachable, re-keyed) is unstaged from
            // installed.txt with an empty index (catalogs-by-url story 4, CAP-8; story 73's path).
            std::string source = k_official;
            bool found = false; // a folder under Mods/ holds the id (the removal itself checks the version)
            try
            {
                const auto rec = core_stage::sources::load(l);
                for (const auto& i : core_stage::sources::scan(l, rec))
                    if (i.id == nid.id)
                    {
                        source = i.catalog;
                        found = true;
                    }
            }
            catch (const std::exception&)
            {
                return nil_reason("error: the installed mods could not be read");
            }
            if (!found && !catalog.empty()) source = catalog; // nothing installed: the removal reports not-installed against that catalog
            if (found && !catalog.empty() && catalog != source) return nil_reason("wrong-source: " + nid.id + " is installed from " + (source == k_official ? std::string{"the official catalog"} : "catalog " + source));
            std::shared_ptr<const Verified> verified;
            {
                std::lock_guard g{g_mu};
                if (g_stop || busy()) return nil_reason("busy");
                verified = verified_of(source);
            }
            if (!verified)
            {
                if (source == k_official)
                {
                    std::lock_guard g{g_mu};
                    return nil_reason(unavailable(source));
                }
                auto empty = std::make_shared<Verified>();
                empty->ix = Value::object();
                empty->ix.set("packages", Value::array());
                verified = std::move(empty);
            }
            if (const std::string b = core_stage::install::blocked(l); !b.empty()) return nil_reason(b);
            std::lock_guard g{g_mu};
            if (g_stop || busy()) return nil_reason("busy");
            Job job;
            job.kind = Job::Kind::Unstage;
            job.items = {{nid.id, version, source}};
            job.verified = std::move(verified);
            const int64_t id = queue(std::move(job));
            logf("catalog: unstage job {} started ({} {})", id, nid.id, version);
            return integer(id);
        });
    }

    // Catalogs-by-url story 4: the installed mods and where each came from. Reads sources.json, Mods/*/mod.json and the
    // store; never the network.
    int l_installed(const Lua& lua)
    {
        return guarded(lua, g_fn_installed, [&] {
            if (lua.get_stack_size() != 0) throw ArgError(std::format("{}: takes no arguments", g_fn_installed));
            const fs::path data = data_dir();
            core_stage::Layout l;
            if (data.empty() || !own_layout(l)) return nil_reason("data folder unknown");
            cat::added::Store store;
            if (auto problem = cat::added::load_store(data, store); !problem.empty())
            {
                logf("catalog: {}", problem);
                return nil_reason(problem);
            }
            std::map<std::string, std::string> status;
            {
                std::lock_guard g{g_mu};
                status = g_status;
            }
            const auto rec = core_stage::sources::load(l);
            Value rows = Value::array();
            for (const auto& i : core_stage::sources::scan(l, rec))
            {
                if (i.id.empty()) continue;
                std::string state = "official";
                std::string name;
                if (i.catalog != k_official)
                {
                    const auto* e = cat::added::find(store, i.catalog);
                    if (!e) state = "removed";
                    else
                    {
                        name = e->name;
                        const auto st = status.find(i.catalog);
                        state = st == status.end() ? "unknown" : st->second;
                    }
                }
                Value o = Value::object();
                o.set("folder", Value::string(i.folder));
                o.set("id", Value::string(i.id));
                o.set("version", Value::string(i.version));
                o.set("catalog", Value::string(i.catalog));
                o.set("recorded", Value::boolean(i.recorded));
                o.set("state", Value::string(state));
                if (!name.empty()) o.set("catalog_name", Value::string(name));
                o.set("updates", Value::boolean(state == "official" || state == "ok"));
                rows.items.push_back(std::move(o));
            }
            Result r;
            r.kind = Result::Kind::String;
            r.text = cat::json::write(rows);
            return r;
        });
    }

    int l_list(const Lua& lua)
    {
        return guarded(lua, g_fn_list, [&] {
            if (lua.get_stack_size() != 0) throw ArgError(std::format("{}: takes no arguments", g_fn_list));
            const fs::path data = data_dir();
            if (data.empty()) return nil_reason("data folder unknown");
            cat::added::Store store;
            if (auto problem = cat::added::load_store(data, store); !problem.empty())
            {
                logf("catalog: {}", problem);
                return nil_reason(problem);
            }
            Result r;
            r.kind = Result::Kind::String;
            r.text = cat::added::list_json(store);
            return r;
        });
    }

    int l_preview(const Lua& lua)
    {
        return guarded(lua, g_fn_preview, [&] {
            const std::string& fn = g_fn_preview;
            require_args(lua, fn, 1, " (url)");
            if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 1 (url) must be a string, got {}", fn, describe_first_arg(lua)));
            const std::string in{lua.get_string(1)};
            std::string problem;
            const std::string url = cat::added::normalize_url(in, problem);
            if (url.empty()) return nil_reason(problem);
            const fs::path data = data_dir();
            if (data.empty()) return nil_reason("data folder unknown");
            std::lock_guard g{g_mu};
            if (g_stop || busy()) return nil_reason("busy");
            g_preview.clear(); // a new preview replaces the old one at once
            Job job;
            job.kind = Job::Kind::Preview;
            job.url = url;
            const int64_t id = queue(std::move(job));
            logf("catalog: preview job {} started ({})", id, echo(url));
            return integer(id);
        });
    }

    int l_accept(const Lua& lua)
    {
        return guarded(lua, g_fn_accept, [&] {
            const std::string& fn = g_fn_accept;
            require_args(lua, fn, 1, " (previewJob)");
            if (!lua.is_integer(1)) throw ArgError(std::format("{}: argument 1 (previewJob) must be an integer, got {}", fn, describe_first_arg(lua)));
            const int64_t pj = lua.get_integer(1);
            if (pj < 1 || pj > k_max_job) throw ArgError(std::format("{}: previewJob {} is out of range (1..{})", fn, pj, k_max_job));
            const fs::path data = data_dir();
            if (data.empty()) return nil_reason("data folder unknown");
            std::lock_guard g{g_mu};
            if (g_stop || busy()) return nil_reason("busy");
            // The preview is only looked at here: it is consumed once the job is queued, so a wrong job number or a refusal
            // that can be fixed (16 catalogs, already added) keeps it.
            cat::added::Pending claimed;
            if (const std::string why = cat::added::claim(g_preview, pj, std::chrono::steady_clock::now(), data, claimed); !why.empty()) return nil_reason(why);
            Job job;
            job.kind = Job::Kind::Accept;
            job.pending = std::move(claimed);
            const std::string kid = job.pending.key_id;
            const int64_t id = queue(std::move(job));
            logf("catalog: accept job {} started (catalog {})", id, kid);
            return integer(id);
        });
    }

    int l_remove(const Lua& lua)
    {
        return guarded(lua, g_fn_remove, [&] {
            const std::string& fn = g_fn_remove;
            require_args(lua, fn, 1, " (id)");
            if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 1 (id) must be a string, got {}", fn, describe_first_arg(lua)));
            const std::string in{lua.get_string(1)};
            const std::string id = cat::added::normalize_id(in);
            if (id.empty()) throw ArgError(std::format("{}: argument 1 (id) must be 16 hex digits, got '{}'", fn, echo(in)));
            const fs::path data = data_dir();
            if (data.empty()) return nil_reason("data folder unknown");
            std::lock_guard g{g_mu};
            if (g_stop || busy()) return nil_reason("busy");
            if (const std::string why = cat::added::remove(data, id); !why.empty()) return nil_reason(why);
            // Its verified index and status go with it: mods installed from it stay installed, marked "removed" (CAP-8).
            g_added_verified.erase(id);
            g_status.erase(id);
            logf("catalog: removed added catalog {}", id);
            Result r;
            r.kind = Result::Kind::Bool;
            r.boolean = true;
            return r;
        });
    }

    int l_poll(const Lua& lua)
    {
        return guarded(lua, g_fn_poll, [&] {
            const std::string& fn = g_fn_poll;
            require_args(lua, fn, 1, " (job)");
            if (!lua.is_integer(1)) throw ArgError(std::format("{}: argument 1 (job) must be an integer, got {}", fn, describe_first_arg(lua)));
            const int64_t job = lua.get_integer(1);
            if (job < 1 || job > k_max_job) throw ArgError(std::format("{}: job {} is out of range (1..{})", fn, job, k_max_job));
            std::lock_guard g{g_mu};
            if (job == g_running || (g_pending && g_pending->id == job))
            {
                Result r;
                r.kind = Result::Kind::String;
                r.text = "running";
                return r;
            }
            for (const auto& j : g_finished)
            {
                if (j.id != job) continue;
                Result r;
                r.kind = Result::Kind::Texts;
                r.texts = {"done", j.outcome, j.message, j.payload};
                return r;
            }
            return nil_reason("unknown job");
        });
    }

    void shutdown()
    {
        try
        {
            std::thread* t = nullptr;
            {
                std::lock_guard g{g_mu};
                g_stop = true;
                g_cancel = true;
                if (g_transport) g_transport->cancel();
                t = g_thread;
                g_thread = nullptr;
            }
            g_cv.notify_all();
            if (t)
            {
                if (t->joinable()) t->join();
                delete t;
                logf("unloading: catalog worker stopped");
            }
        }
        catch (...)
        {
            logf("ERROR stopping the catalog worker (unknown exception)");
        }
    }
} // namespace core_native::catalog_natives
