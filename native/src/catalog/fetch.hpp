// Fetching the signed catalog and release files (Mod Manager v2 story 2): verify.ps1's fetch mode (Download, TryBase,
// CommitCopy, RunFetch) over a WinHTTP transport, and the download of one release file named by the verified index.
//
// Transport: HTTPS only (TLS 1.2+), 30 s timeouts, redirects never followed by WinHTTP (Download follows them by hand,
// only to allowed hosts), no cookies, no authentication, user agent "<Core>/<version>". The shipped DLL uses the
// system proxy and Windows' own certificate checks. The test build (CORE_CATALOG_TEST) can name a proxy and pin the
// server certificate's SHA-256 instead (the local HTTPS fixture server); the DLL never compiles that code.
// cancel() closes the request in flight (WinHTTP aborts it) and refuses every later request: core's destructor uses it
// before joining the worker.
#pragma once

#include <atomic>
#include <cstdint>
#include <filesystem>
#include <functional>
#include <memory>
#include <optional>
#include <string>
#include <vector>

#include "json.hpp"
#include "verify.hpp"

namespace catalog::fetch
{
    struct Head
    {
        int status = 0;
        std::string location;
        std::optional<double> retry_after; // seconds
        std::optional<uint64_t> content_length;
    };

    class Transport
    {
      public:
        virtual ~Transport() = default;
        // One GET of url without following redirects. For a 2xx, on_body(head) runs first (it may throw), then on_data
        // per chunk (it may throw to stop). Throws Unreachable on any network error, a timeout (total_ms for the whole
        // request) or after cancel().
        virtual Head get(const std::string& url, const std::function<void(const Head&)>& on_body, const std::function<void(const uint8_t*, size_t)>& on_data,
                         uint32_t total_ms) = 0;
        virtual void cancel() = 0;
    };

    struct Options
    {
        std::string user_agent;
#ifdef CORE_CATALOG_TEST
        std::string proxy;      // "127.0.0.1:<port>": a named proxy instead of the system's
        std::string pin_sha256; // the server certificate's SHA-256 (hex) instead of Windows' chain checks
#endif
    };
    std::unique_ptr<Transport> make_transport(const Options& o);

    // new Uri(base, ref).AbsoluteUri for an http(s) URL; false when the result isn't a usable URL.
    bool resolve(const std::string& base, const std::string& ref, std::string& absolute, std::string& scheme, std::string& host);

    // ---------------------------------------------------------------- the catalog (RunFetch)
    struct RunConfig
    {
        fs::path out_dir;  // the last verified copy (and the attempts' temporary folders)
        std::string url;   // -Url mode: only this base, no fallback, no restart
        // A catalog added by URL (catalogs-by-url story 3): no keys.json (never fetched), and when the base is unreachable
        // the last verified copy in out_dir is verified again and used (source "copy"), as the official catalog does;
        // with no copy the base is unreachable (Unreachable, not a Reject).
        bool added = false;
    };
    struct RunResult
    {
        std::optional<KeysResult> keys;
        json::Value ix;
        std::optional<json::Value> rv;
        std::string from; // the base the files came from; empty: the verified copy
    };
    RunResult run_fetch(Verifier& v, Transport& t, const RunConfig& cfg);

    // ---------------------------------------------------------------- one release file
    constexpr uint64_t k_max_release_bytes = 256ull * 1024 * 1024;  // per file
    constexpr uint64_t k_max_download_folder = 512ull * 1024 * 1024; // the downloads folder in all

    struct Plan
    {
        std::string id, version, url, sha256; // sha256 in lower case
        uint64_t size = 0;
        std::string revoked; // set: "package <id> <version> is revoked (<action>): <reason>"; nothing may be fetched
        // The kept file's extension: ".zip" for a release file, ".png" for a version's icon (Mod Manager v2 story 12).
        // The file is always downloads/<sha256><ext>; nothing else from the index becomes a path.
        std::string ext = ".zip";
        // Redirects of this file's download are also followed to these (https) hosts, besides GitHub's: an added
        // catalog's own host and its icon's host.
        std::vector<std::string> hosts;
        // For messages instead of "package <id> <version>" when set (a catalog's icon).
        std::string label;
        // "package <id> <version>" or "icon of package <id> <version>", for messages.
        std::string what() const
        {
            if (!label.empty()) return label;
            return (ext == ".png" ? "icon of package " : "package ") + id + " " + version;
        }
    };
    // downloads/<sha256><ext>.
    fs::path final_file(const Plan& plan, const fs::path& downloads);
    // What to download for (id, version) from the verified index (and revoked list). nullopt with a reason when it is
    // refused before anything is fetched: "not in the catalog", "too large", "downloads folder full".
    std::optional<Plan> plan_download(const json::Value& ix, const json::Value* rv, const std::string& id, const std::string& version,
                                      const fs::path& downloads, std::string& reason);
    // Mod Manager v2 story 12: the same for the version's icon {url, sha256, size} (the verifier has checked its shape,
    // its url and size <= 256 KiB). ext ".png"; revoked when the version's release file is revoked (as plan_download).
    // Reasons: "not in the catalog", "no icon" (the version has none), "downloads folder full".
    std::optional<Plan> plan_icon(const json::Value& ix, const json::Value* rv, const std::string& id, const std::string& version,
                                  const fs::path& downloads, std::string& reason);
    // True when final_file(plan) is a file whose size and SHA-256 equal the plan's (read synchronously: meant for icons,
    // at most 256 KiB; a file of another size is not hashed). Never throws; a file that can't be read is not there.
    bool already_there(const Plan& plan, const fs::path& downloads);
    // Mod Manager v2 story 12: an icon plan's answer that needs no worker, as <Core>_CatalogIcon and the test exe's -Icon
    // give it: revoked (outcome "revoked", the plan's message, payload {"id","version"}) or already there (outcome
    // "ok", "<what> already downloaded", payload with "cached":true); nullopt when it must be fetched.
    struct Finished
    {
        std::string outcome, message, payload;
    };
    std::optional<Finished> icon_without_worker(const Plan& plan, const fs::path& downloads);
    // Fetches the plan's file into downloads/<sha256><ext>: read to at most size + 1 bytes into a temporary file, kept
    // only when its size and SHA-256 equal the index's. Throws Reject (size-mismatch, hash-mismatch, url-not-allowed,
    // error) or Unreachable; the temporary file is always removed. Returns the file.
    fs::path run_download(Verifier& v, Transport& t, const Plan& plan, const fs::path& downloads, const std::atomic<bool>& cancel);
    // run_download as core's job and the test exe's -Download run it: state_file (may be empty) is read for back-off
    // only (an unreadable one is dropped, never written), and a 403/429 back-off is flushed to it when the download fails.
    fs::path download_with_state(Verifier& v, Transport& t, const Plan& plan, const fs::path& downloads, const fs::path& state_file, const std::atomic<bool>& cancel);
    // A download job's payload: {"id","version","sha256","size","file"} with file (ok), else {"id","version"}. An icon
    // job's ok payload also has "cached" (true: the file was already there, nothing was fetched).
    std::string download_payload(const Plan& plan, const fs::path* file, std::optional<bool> cached = std::nullopt);
} // namespace catalog::fetch
