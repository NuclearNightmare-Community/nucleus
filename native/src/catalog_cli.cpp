// <Core>CatalogTest.exe (Mod Manager v2 story 2): a console build of core's catalog code (CORE_CATALOG_TEST), never
// packaged. It takes verify.ps1's parameters and prints verify.ps1's output ("outcome: <code>", "message: ...", then the
// detail lines; exit 0 ok, 1 rejected, 2 error), so tools/release/tests/run-tests.ps1 and run-fetch-tests.ps1 can run
// it in place of verify.ps1 (-Verifier). Test-only parameters:
//   -Proxy <host:port>    send every request through this proxy (the HTTPS fixture server)
//   -PinCert <sha256>     accept only this server certificate (by the SHA-256 of its DER bytes) instead of Windows' checks
//   -Transport <map>      checked and reported as verify.ps1 does ("transport: <map> (fixture)"); the requests still go
//                         over HTTPS through -Proxy, to the fixture server serving that map
//   -ModId <s>            print "id: <normalized>" or "error: <message>" (the normalizer, for modid-cases.json)
//   -PrintBuiltIns        print the compiled-in trust roots, endpoints and redirect hosts
//   -Download             with -Index [-Revoked] -Id -Version -OutDir <downloads folder>: the release-file download core's
//                         <Core>_CatalogDownload runs; outcome refused (message: the reason) when it is refused up front
//   -Icon                 with -Index [-Revoked] -Id -Version -OutDir <downloads folder>: what <Core>_CatalogIcon does (Mod
//                         Manager v2 story 12): refused (no icon, ...), revoked, a cached hit (ok, "cached: true", nothing
//                         fetched) or the download of the version's icon into <sha256>.png
//   -Stage <id> <version> [<id> <version> ...]
//                         with -Root <dir> -Index [-Revoked] [-StateFile]: the stage <Core>_CatalogStage runs (Mod Manager v2
//                         story 5; stage/install.hpp), against the install layout under <dir> (story 3's --root: a temp
//                         folder holding NuclearNightmare\...); prints the outcome, the message, the detail lines and
//                         "payload: <json>"; downloads go to <dir>'s <Core>Data\downloads
//   -Unstage <id> <version>
//                         with -Root <dir> -Index [-Revoked] [-StateFile]: the removal <Core>_CatalogUnstage stages (Mod
//                         Manager v2 story 6), printed like -Stage
//   -NoPrecheck           with -Stage or -Unstage: skip the applying/interrupted checks made before the downloads (here and in
//                         run_stage), so the ones made once apply.lock is held answer (stage.tests.ps1)
//   -Added <mode>         catalogs added by URL (catalogs-by-url story 3; catalog/added.hpp), with -DataDir <dir> (the folder
//                         that holds catalogs/, as <Core>Data does): list; preview -Url <u> (nothing is kept); accept -Url <u>
//                         [-PreviewKey <key>] (a preview, then the accept <Core>_CatalogAccept starts; -PreviewKey replaces the
//                         previewed key, as a catalog re-keyed between the two would; -PreviewName <text> likewise replaces the
//                         previewed name, as a catalog renamed between the two would); refresh -Id <keyid>; remove -Id <keyid>;
//                         pending -Script <ops> [-Id <keyid>]: the pending preview's rules with a clock the script moves. ops are
//                         comma-separated: set:<job> (a finished ok preview of the catalog -Id), accept:<job> (what
//                         <Core>_CatalogAccept checks before it queues a job, over -DataDir's store), clear (a preview that
//                         failed or a new one started), advance:<seconds>; each prints "<op> -> <result>"
//                         Prints the outcome ("refused" when refused before any fetch), the message, the detail lines and
//                         "payload: <json>" (list: the list)
//   -Results <ops>        the finished-job lists (catalog/results.hpp, story 78), a job being just an id: comma-separated ops
//                         w:<id> (a worker job finished), s:<id> (a synchronous answer), poll:<id>; poll prints
//                         "poll:<id> -> done|evicted|unknown" (the next id to issue is the highest id added + 1); w and s print
//                         "dropped-unpolled" when a result nobody polled was dropped; the op "w:<a>-<b>" adds a range
// -Minisign is accepted and ignored (signatures are checked in process).
#include <cstdio>
#include <map>
#include <string>
#include <vector>

#include "catalog/added.hpp"
#include "catalog/fetch.hpp"
#include "catalog/minisig.hpp"
#include "catalog/registry.hpp"
#include "catalog/results.hpp"
#include "catalog/text.hpp"
#include "catalog/verify.hpp"
#include "core_config.hpp"
#include "stage/install.hpp"
#include "stage/sources.hpp"
#include "stage/pause.hpp"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <Windows.h>

using namespace catalog;

namespace
{
    // Writes UTF-8 text as the console's output code page (what the parent PowerShell decodes with), or UTF-8.
    void out(const std::string& line)
    {
        const std::string s = line + "\n";
        HANDLE h = GetStdHandle(STD_OUTPUT_HANDLE);
        const UINT cp = GetConsoleOutputCP();
        std::string bytes = s;
        if (cp != 0 && cp != CP_UTF8)
        {
            const std::wstring w = widen(s);
            const int n = WideCharToMultiByte(cp, 0, w.data(), static_cast<int>(w.size()), nullptr, 0, nullptr, nullptr);
            if (n > 0)
            {
                bytes.assign(static_cast<size_t>(n), '\0');
                WideCharToMultiByte(cp, 0, w.data(), static_cast<int>(w.size()), bytes.data(), n, nullptr, nullptr);
            }
        }
        DWORD put = 0;
        WriteFile(h, bytes.data(), static_cast<DWORD>(bytes.size()), &put, nullptr);
    }

    int finish(const std::string& code, const std::string& message, const std::vector<std::string>& details)
    {
        out("outcome: " + code);
        if (!message.empty()) out("message: " + message);
        for (const auto& d : details) out(d);
        return code == "ok" ? 0 : code == "error" ? 2 : 1;
    }

    struct Args
    {
        std::map<std::string, std::string> values; // lower-case name -> value
        std::vector<std::string> switches;
        std::vector<std::string> stage;   // -Stage's id, version pairs
        std::vector<std::string> unstage; // -Unstage's id and version
        std::vector<std::string> pause;   // -Pause's mod names
        std::string bad;
        std::string get(const char* n) const
        {
            const auto it = values.find(n);
            return it == values.end() ? std::string{} : it->second;
        }
        bool sw(const char* n) const
        {
            for (const auto& s : switches)
            {
                if (s == n) return true;
            }
            return false;
        }
    };

    Args parse_args(int argc, wchar_t** argv)
    {
        static const char* valued[] = {"index", "signature", "revoked", "revokedsignature", "keys", "keyssignature", "url", "outdir", "transport",
                                       "statefile", "package", "id", "version", "trustedkeys", "minisign", "proxy", "pincert", "modid", "root", "added", "datadir", "previewkey",
                                       "previewname", "script", "catalog", "results"};
        static const char* flags[] = {"fetch", "printbuiltins", "download", "icon", "noprecheck", "enable", "pausestatus", "installed", "registry"};
        Args a;
        for (int i = 1; i < argc; ++i)
        {
            const std::string arg = narrow(argv[i]);
            if (arg.size() < 2 || arg[0] != '-')
            {
                a.bad = "unexpected argument: " + arg;
                return a;
            }
            const std::string name = text::lower(arg.substr(1));
            bool known = false;
            if (name == "stage")
            {
                a.switches.push_back(name);
                while (i + 1 < argc && !(argv[i + 1][0] == L'-' && argv[i + 1][1] != L'\0' && !(argv[i + 1][1] >= L'0' && argv[i + 1][1] <= L'9'))) a.stage.push_back(narrow(argv[++i]));
                continue;
            }
            if (name == "pause" || name == "switch") // -Switch <name> on|off (story 68) takes its two words the same way
            {
                a.switches.push_back(name);
                while (i + 1 < argc && argv[i + 1][0] != L'-') a.pause.push_back(narrow(argv[++i]));
                continue;
            }
            if (name == "unstage")
            {
                a.switches.push_back(name);
                for (int k = 0; k < 2 && i + 1 < argc; ++k) a.unstage.push_back(narrow(argv[++i]));
                continue;
            }
            for (const char* f : flags)
            {
                if (name == f)
                {
                    a.switches.push_back(name);
                    known = true;
                }
            }
            for (const char* v : valued)
            {
                if (name == v)
                {
                    if (i + 1 >= argc)
                    {
                        a.bad = "missing a value for " + arg;
                        return a;
                    }
                    a.values[name] = narrow(argv[++i]);
                    known = true;
                }
            }
            if (!known)
            {
                a.bad = "unknown parameter: " + arg;
                return a;
            }
        }
        return a;
    }

    fetch::Options transport_options(const Args& a)
    {
        fetch::Options o;
        o.user_agent = std::string{CORE_NAME} + "CatalogTest/" + CORE_VERSION;
        o.proxy = a.get("proxy");
        o.pin_sha256 = a.get("pincert");
        return o;
    }

    void trust(Verifier& v, const Args& a, std::string trusted_keys)
    {
        if (!trusted_keys.empty())
        {
            if (!is_file(full_path(trusted_keys))) fail("error", "trusted keys file not found: " + trusted_keys);
            const fs::path tk = full_path(trusted_keys);
            std::vector<uint8_t> bytes;
            json::Value list;
            std::string err;
            if (!read_file(tk, 1u << 20, bytes) || !json::parse(std::string_view{reinterpret_cast<const char*>(bytes.data()), bytes.size()}, list, err))
            {
                fail("error", "trusted keys file is not JSON: " + shown(tk));
            }
            v.note("trust: " + shown(tk) + " (override)");
            v.trust_list(list);
        }
        else
        {
            v.note("trust: built-in (3 keys)");
            v.trust_builtin();
        }
        (void)a;
    }

    int print_builtins()
    {
        for (const auto& k : k_builtin_keys) out(std::string{"key: "} + k.role + " " + k.name + " " + k.key);
        out(std::string{"primary: "} + k_builtin_primary);
        out(std::string{"fallback: "} + k_builtin_fallback);
        for (const char* h : k_redirect_hosts) out(std::string{"redirect: "} + h);
        return 0;
    }

    // -Download: verify the index (and revoked list) files, then the same download as <Core>_CatalogDownload. -Icon: the
    // same for the version's icon, as <Core>_CatalogIcon (a cached file answers ok without fetching).
    int run_download_mode(const Args& a, bool icon)
    {
        const char* mode = icon ? "-Icon" : "-Download";
        Verifier v;
        std::optional<fetch::Plan> planned;
        try
        {
            const std::string index = a.get("index"), revoked = a.get("revoked"), id_in = a.get("id"), version = a.get("version"), dir = a.get("outdir");
            if (index.empty() || id_in.empty() || version.empty() || dir.empty()) fail("error", std::string{mode} + " needs -Index, -Id, -Version and -OutDir");
            const auto nid = modid::normalize(id_in);
            if (!nid.error.empty()) fail("error", "-Id: " + nid.error);
            if (!is_semver(version)) fail("error", "-Version: not semver");
            const fs::path state_file = a.get("statefile").empty() ? fs::path{} : full_path(a.get("statefile"));
            trust(v, a, a.get("trustedkeys"));
            const fs::path ixf = full_path(index);
            const json::Value ix = v.check_index_file(ixf, fs::path{ixf} += L".minisig");
            std::optional<json::Value> rv;
            if (!revoked.empty())
            {
                const fs::path rvf = full_path(revoked);
                rv = v.check_revoked_file(rvf, fs::path{rvf} += L".minisig");
            }
            const fs::path downloads = full_path(dir);
            std::string reason;
            const auto plan = icon ? fetch::plan_icon(ix, rv ? &*rv : nullptr, nid.id, version, downloads, reason)
                                   : fetch::plan_download(ix, rv ? &*rv : nullptr, nid.id, version, downloads, reason);
            if (!plan) return finish("refused", reason, v.details);
            planned = *plan;
            if (icon)
            {
                // the same decision and answer as <Core>_CatalogIcon's finished job
                if (const auto fin = fetch::icon_without_worker(*plan, downloads))
                {
                    if (fin->outcome == "ok") v.note("cached: true");
                    v.note("payload: " + fin->payload);
                    return finish(fin->outcome, fin->message, v.details);
                }
            }
            else if (!plan->revoked.empty())
            {
                v.note("payload: " + fetch::download_payload(*plan, nullptr));
                return finish("revoked", plan->revoked, v.details);
            }
            auto t = fetch::make_transport(transport_options(a));
            std::atomic<bool> cancel{false};
            // The index and revoked list are verified without a state file (as core's job has them in memory); the state
            // file serves back-off only, as in core's download job.
            const fs::path file = fetch::download_with_state(v, *t, *plan, downloads, state_file, cancel);
            v.note("file: " + shown(file));
            v.note("payload: " + (icon ? fetch::download_payload(*plan, &file, false) : fetch::download_payload(*plan, &file)));
            return finish("ok", plan->what() + " downloaded", v.details);
        }
        catch (const Reject& r)
        {
            if (planned) v.note("payload: " + fetch::download_payload(*planned, nullptr));
            return finish(r.code, r.message, v.details);
        }
        catch (const Unreachable& u)
        {
            if (planned) v.note("payload: " + fetch::download_payload(*planned, nullptr));
            return finish("unreachable", u.message, v.details);
        }
        catch (const std::exception& e)
        {
            if (planned) v.note("payload: " + fetch::download_payload(*planned, nullptr));
            return finish("error", std::string{"unexpected failure: "} + e.what(), v.details);
        }
    }
    // -Registry (catalogs-by-url story 4): checks catalog/registry.hpp's rules (what core remembers about the added catalogs)
    // on payloads like a refresh's; prints one "ok: ..." or "FAIL: ..." line per check and ends ok only when none failed.
    // -Results <ops>: the finished-job lists (catalog/results.hpp) driven by a script of ids.
    int run_results_mode(const Args& a)
    {
        struct J
        {
            int64_t id = 0;
        };
        ::catalog::results::Results<J> r;
        int64_t next = 1;
        std::vector<std::string> lines;
        const std::string ops = a.get("results");
        size_t pos = 0;
        while (pos <= ops.size())
        {
            size_t comma = ops.find(',', pos);
            if (comma == std::string::npos) comma = ops.size();
            const std::string op = ops.substr(pos, comma - pos);
            pos = comma + 1;
            if (op.empty()) continue;
            const size_t colon = op.find(':');
            if (colon == std::string::npos) return finish("error", "-Results: bad op " + op, {});
            const std::string name = op.substr(0, colon), arg = op.substr(colon + 1);
            int64_t lo = 0, hi = 0;
            try
            {
                const size_t dash = arg.find('-');
                lo = std::stoll(arg.substr(0, dash));
                hi = dash == std::string::npos ? lo : std::stoll(arg.substr(dash + 1));
            }
            catch (...)
            {
                return finish("error", "-Results: bad id in " + op, {});
            }
            if (lo < 1 || hi < lo || hi - lo > 1000) return finish("error", "-Results: bad id range in " + op, {});
            if (name == "w" || name == "s")
            {
                bool dropped = false;
                for (int64_t id = lo; id <= hi; ++id)
                {
                    if (name == "w") dropped = r.add_worker(J{id}) || dropped;
                    else r.add_sync(J{id});
                    next = std::max(next, id + 1);
                }
                lines.push_back(op + " -> " + (dropped ? "dropped-unpolled" : "kept"));
            }
            else if (name == "poll")
            {
                const auto f = r.find(lo, next);
                lines.push_back(op + " -> " + (f.job ? "done" : f.evicted ? "evicted" : "unknown"));
            }
            else return finish("error", "-Results: unknown op " + op, {});
        }
        return finish("ok", "", lines);
    }

    int run_registry_mode()
    {
        std::vector<std::string> lines;
        int failed = 0;
        auto check = [&](bool cond, const std::string& what) {
            lines.push_back((cond ? "ok: " : "FAIL: ") + what);
            if (!cond) ++failed;
        };
        const std::string K1 = "FCB058D4CEA6B37E", K2 = "0123456789ABCDEF";
        const std::string with_copy = "{\"source\":\"network\",\"index\":{\"schema\":3,\"packages\":[{\"id\":\"a.b\"}]},\"revoked\":{\"serial\":1,\"revoked\":[]}}";
        const std::string no_revoked = "{\"index\":{\"schema\":3,\"packages\":[]},\"revoked\":null}";
        const std::string only_details = "{\"details\":[],\"catalog_id\":\"FCB058D4CEA6B37E\"}";
        registry::Registry r;
        check(r.status(K1).empty() && !r.verified(K1), "a catalog never refreshed has no status and no index");
        check(registry::state_for(true, r.status(K1)) == "unknown" && !registry::updates_allowed("unknown"), "in the store and never refreshed: unknown, no updates");
        r.record(K1, "ok", with_copy);
        check(r.status(K1) == "ok" && r.verified(K1) && r.verified(K1)->rv.has_value() && r.verified(K1)->ix.get("packages") != nullptr, "ok keeps the verified index and revoked list");
        check(registry::state_for(true, "ok") == "ok" && registry::updates_allowed("ok") && registry::updates_allowed("official"), "ok and official allow updates");
        r.record(K2, "ok", no_revoked);
        check(r.verified(K2) && !r.verified(K2)->rv.has_value(), "a null revoked list is no revoked list");
        check(r.verified(K1)->ix.get("packages")->items.size() == 1 && r.verified(K2)->ix.get("packages")->items.empty(), "each catalog keeps its own index");
        r.record(K1, "unreachable", with_copy);
        check(r.status(K1) == "unreachable" && r.verified(K1), "unreachable with its verified copy keeps the index, status unreachable");
        check(!registry::updates_allowed(registry::state_for(true, r.status(K1))), "unreachable allows no updates");
        r.record(K1, "unreachable", only_details);
        check(r.status(K1) == "unreachable" && !r.verified(K1), "unreachable without a copy has no index");
        r.record(K1, "ok", with_copy);
        r.record(K1, "re-keyed", only_details);
        check(r.status(K1) == "re-keyed" && !r.verified(K1), "re-keyed forgets the earlier copy (CAP-2)");
        check(!registry::updates_allowed("re-keyed") && !registry::updates_allowed("rejected") && !registry::updates_allowed("removed"), "re-keyed, rejected and removed allow no updates");
        r.record(K1, "ok", with_copy);
        r.record(K1, "bad-signature", only_details);
        check(r.status(K1) == "rejected" && !r.verified(K1), "a verdict against the catalog (bad-signature) forgets the index");
        r.record(K1, "ok", with_copy);
        r.record(K1, "error", "{}");
        check(r.status(K1) == "ok" && r.verified(K1), "a failure that is no verdict (error) changes nothing");
        r.record(K1, "ok", "not json");
        check(r.status(K1) == "ok" && !r.verified(K1), "an ok whose payload is not JSON keeps no index");
        r.record(K1, "ok", "{\"index\":5}");
        check(!r.verified(K1), "an index that is not an object is no index");
        r.record("", "ok", with_copy);
        check(r.statuses().size() == 2, "an empty id records nothing");
        r.record(K1, "ok", with_copy);
        r.forget(K1);
        check(r.status(K1).empty() && !r.verified(K1) && r.verified(K2), "remove forgets one catalog and leaves the others");
        check(registry::state_for(false, "ok") == "removed", "a catalog not in the store is removed whatever it said");
        return finish(failed ? "error" : "ok", std::to_string(lines.size()) + " checks, " + std::to_string(failed) + " failed", lines);
    }

    // -Catalog <id> (catalogs-by-url story 4): the catalog the -Stage pairs (or the -Unstage pair) come from, "official" when
    // absent; the test exe has one verified index, so this only labels it (the source record, the wrong-source check).
    std::string stage_catalog(const Args& a)
    {
        const std::string c = a.get("catalog");
        return c.empty() ? std::string{"official"} : c;
    }

    // -Installed: the installed mods under -Root and the catalog each came from (stage/sources.hpp), one line each:
    // <folder> <id> <version> <catalog> recorded|inferred.
    int run_installed_mode(const Args& a)
    {
        const std::string root = a.get("root");
        if (root.empty()) return finish("error", "-Installed needs -Root", {});
        core_stage::Layout l;
        if (!core_stage::layout_from_root(full_path(root).wstring(), widen(CORE_NAME), l)) return finish("error", "-Root is not an absolute folder", {});
        const auto rec = core_stage::sources::load(l);
        std::vector<std::string> lines;
        if (rec.corrupt) lines.push_back("sources.json: corrupt");
        for (const auto& i : core_stage::sources::scan(l, rec))
            lines.push_back("installed: " + i.folder + " " + (i.id.empty() ? "-" : i.id) + " " + (i.version.empty() ? "-" : i.version) + " " + i.catalog + " " + (i.recorded ? "recorded" : "inferred"));
        return finish("ok", std::to_string(lines.size()) + " lines", lines);
    }

    // -Unstage: verify the index (and revoked list) files, then the same removal as <Core>_CatalogUnstage, under -Root.
    int run_unstage_mode(const Args& a)
    {
        Verifier v;
        try
        {
            const std::string index = a.get("index"), revoked = a.get("revoked"), root = a.get("root");
            if (index.empty() || root.empty()) fail("error", "-Unstage needs -Root and -Index");
            if (a.unstage.size() != 2) fail("error", "-Unstage takes <id> <version>");
            const auto nid = modid::normalize(a.unstage[0]);
            if (!nid.error.empty()) fail("error", "-Unstage id " + a.unstage[0] + ": " + nid.error);
            if (!is_semver(a.unstage[1])) fail("error", "-Unstage version " + a.unstage[1] + ": not semver");
            core_stage::Layout l;
            if (!core_stage::layout_from_root(full_path(root).wstring(), widen(CORE_NAME), l)) fail("error", "-Root is not an absolute folder");
            const fs::path state_file = a.get("statefile").empty() ? fs::path{} : full_path(a.get("statefile"));
            trust(v, a, a.get("trustedkeys"));
            const fs::path ixf = full_path(index);
            const json::Value ix = v.check_index_file(ixf, fs::path{ixf} += L".minisig");
            if (!revoked.empty())
            {
                const fs::path rvf = full_path(revoked);
                (void)v.check_revoked_file(rvf, fs::path{rvf} += L".minisig");
            }
            const bool precheck = !a.sw("noprecheck");
            if (const std::string b = precheck ? core_stage::install::blocked(l) : std::string{}; !b.empty()) return finish(b, "refused before the job: " + b, v.details);
            auto t = fetch::make_transport(transport_options(a));
            std::atomic<bool> cancel{false};
            const auto o = core_stage::install::run_unstage(l, ix, {nid.id, a.unstage[1], stage_catalog(a)}, *t, state_file, cancel, precheck);
            for (const auto& d : o.details) v.note(d);
            v.note("payload: " + o.payload);
            return finish(o.outcome, o.message, v.details);
        }
        catch (const Reject& r)
        {
            return finish(r.code, r.message, v.details);
        }
        catch (const std::exception& e)
        {
            return finish("error", std::string{"unexpected failure: "} + e.what(), v.details);
        }
    }

    // -Stage: verify the index (and revoked list) files, then the same stage as <Core>_CatalogStage, under -Root.
    int run_stage_mode(const Args& a)
    {
        Verifier v;
        try
        {
            const std::string index = a.get("index"), revoked = a.get("revoked"), root = a.get("root");
            if (index.empty() || root.empty()) fail("error", "-Stage needs -Root and -Index");
            if (a.stage.empty() || a.stage.size() % 2 != 0) fail("error", "-Stage takes <id> <version> pairs");
            std::vector<core_stage::install::Item> items;
            for (size_t k = 0; k < a.stage.size(); k += 2)
            {
                const auto nid = modid::normalize(a.stage[k]);
                if (!nid.error.empty()) fail("error", "-Stage id " + a.stage[k] + ": " + nid.error);
                if (!is_semver(a.stage[k + 1])) fail("error", "-Stage version " + a.stage[k + 1] + ": not semver");
                for (const auto& it : items)
                    if (it.id == nid.id) fail("error", "-Stage: " + nid.id + " is listed twice");
                items.push_back({nid.id, a.stage[k + 1], stage_catalog(a)});
            }
            if (items.size() > core_stage::install::k_max_pairs) fail("error", "-Stage: at most 16 pairs");
            core_stage::Layout l;
            if (!core_stage::layout_from_root(full_path(root).wstring(), widen(CORE_NAME), l)) fail("error", "-Root is not an absolute folder");
            const fs::path state_file = a.get("statefile").empty() ? fs::path{} : full_path(a.get("statefile"));
            trust(v, a, a.get("trustedkeys"));
            const fs::path ixf = full_path(index);
            const json::Value ix = v.check_index_file(ixf, fs::path{ixf} += L".minisig");
            std::optional<json::Value> rv;
            if (!revoked.empty())
            {
                const fs::path rvf = full_path(revoked);
                rv = v.check_revoked_file(rvf, fs::path{rvf} += L".minisig");
            }
            // -NoPrecheck (test only): no check here nor before the downloads, so run_stage's checks under apply.lock answer.
            const bool precheck = !a.sw("noprecheck");
            if (const std::string b = precheck ? core_stage::install::blocked(l) : std::string{}; !b.empty()) return finish(b, "refused before the job: " + b, v.details);
            auto t = fetch::make_transport(transport_options(a));
            std::atomic<bool> cancel{false};
            const auto o = core_stage::install::run_stage(l, ix, rv ? &*rv : nullptr, items, *t, state_file, cancel, precheck);
            for (const auto& d : o.details) v.note(d);
            v.note("payload: " + o.payload);
            return finish(o.outcome, o.message, v.details);
        }
        catch (const Reject& r)
        {
            return finish(r.code, r.message, v.details);
        }
        catch (const std::exception& e)
        {
            return finish("error", std::string{"unexpected failure: "} + e.what(), v.details);
        }
    }

    // -Added <mode> (catalogs-by-url story 3): the same code <Core>_CatalogList, _CatalogPreview, _CatalogAccept,
    // _CatalogRefresh and _CatalogRemove run, over -DataDir.
    int run_added_mode(const Args& a)
    {
        const std::string mode = text::lower(a.get("added"));
        const std::string dd = a.get("datadir");
        if (dd.empty()) return finish("error", "-Added needs -DataDir", {});
        const fs::path data = full_path(dd);
        const std::atomic<bool> cancel{false};
        std::vector<std::string> details;
        // One line: the payload holds the verified files as they are (with their line breaks), written compact here.
        auto payload = [&](const std::string& p) {
            json::Value pv;
            std::string perr;
            details.push_back("payload: " + (json::parse(p, pv, perr, 70) ? json::write(pv) : p));
        };
        try
        {
            if (mode == "list")
            {
                added::Store s;
                if (const auto problem = added::load_store(data, s); !problem.empty()) return finish("refused", problem, {});
                payload(added::list_json(s));
                return finish("ok", "", details);
            }
            if (mode == "remove")
            {
                const std::string id = added::normalize_id(a.get("id"));
                if (id.empty()) return finish("error", "-Id must be 16 hex digits", {});
                const std::string why = added::remove(data, id);
                return why.empty() ? finish("ok", "removed", {}) : finish("refused", why, {});
            }
            if (mode == "refresh")
            {
                const std::string id = added::normalize_id(a.get("id"));
                if (id.empty()) return finish("error", "-Id must be 16 hex digits", {});
                added::Store s;
                if (const auto problem = added::load_store(data, s); !problem.empty()) return finish("refused", problem, {});
                const added::Entry* e = added::find(s, id);
                if (!e) return finish("refused", "not added", {});
                auto t = fetch::make_transport(transport_options(a));
                const auto o = added::refresh(*t, data, *e, cancel);
                payload(o.payload);
                return finish(o.outcome, o.message, details);
            }
            if (mode == "pending")
            {
                added::PendingPreview pp;
                added::PendingPreview::Time now = std::chrono::steady_clock::now();
                const std::string id = added::normalize_id(a.get("id"));
                std::string script = a.get("script");
                size_t pos = 0;
                while (pos <= script.size())
                {
                    size_t comma = script.find(',', pos);
                    if (comma == std::string::npos) comma = script.size();
                    const std::string op = script.substr(pos, comma - pos);
                    pos = comma + 1;
                    if (op.empty()) continue;
                    const size_t colon = op.find(':');
                    const std::string name = op.substr(0, colon);
                    const int64_t arg = colon == std::string::npos ? 0 : std::stoll(op.substr(colon + 1));
                    std::string result;
                    if (name == "set")
                    {
                        added::Pending p;
                        p.key_id = id;
                        p.name = "n";
                        pp.set(arg, p, now);
                        result = "pending";
                    }
                    else if (name == "clear")
                    {
                        pp.clear();
                        result = "cleared";
                    }
                    else if (name == "advance")
                    {
                        now += std::chrono::seconds(arg);
                        result = "advanced";
                    }
                    else if (name == "accept")
                    {
                        added::Pending claimed;
                        const std::string why = added::claim(pp, arg, now, data, claimed);
                        result = why.empty() ? "queued" : "refused: " + why;
                    }
                    else
                    {
                        return finish("error", "-Script: unknown op " + op, {});
                    }
                    details.push_back(op + " -> " + result);
                }
                return finish("ok", "", details);
            }
            if (mode == "preview" || mode == "accept")
            {
                std::string problem;
                const std::string url = added::normalize_url(a.get("url"), problem);
                if (url.empty()) return finish("refused", problem, {});
                auto t = fetch::make_transport(transport_options(a));
                added::Pending pending;
                const auto po = added::preview(*t, data, url, pending, cancel);
                if (mode == "preview" || po.outcome != "ok")
                {
                    payload(po.payload);
                    return finish(po.outcome, po.message, details);
                }
                if (!a.get("previewkey").empty())
                {
                    pending.key = a.get("previewkey");
                    pending.key_id = catalog_key_id(pending.key).value_or("");
                }
                if (!a.get("previewname").empty()) pending.name = a.get("previewname");
                if (const std::string why = added::accept_problem(data, pending); !why.empty()) return finish("refused", why, {});
                const auto o = added::accept(*t, data, pending, cancel);
                payload(o.payload);
                return finish(o.outcome, o.message, details);
            }
            return finish("error", "-Added takes list, preview, accept, refresh or remove", {});
        }
        catch (const Reject& r)
        {
            return finish(r.code, r.message, details);
        }
        catch (const std::exception& e)
        {
            return finish("error", std::string{"unexpected failure: "} + e.what(), details);
        }
    }

    // -Pause <name> ..., -Enable, -PauseStatus (Mod Manager v2 story 11): the switch builders and the status core's
    // <Core>_PauseStage, <Core>_PauseEnable and <Core>_PauseStatus run, under -Root. Prints the outcome, the message,
    // "count: <n>", "missing: <n>" and the detail lines (-PauseStatus: "paused:", "count:", "mods:", "staged:").
    int run_pause_mode(const Args& a)
    {
        const std::string root = a.get("root");
        if (root.empty()) return finish("error", "-Pause, -Enable and -PauseStatus need -Root", {});
        core_stage::Layout l;
        if (!core_stage::layout_from_root(full_path(root).wstring(), widen(CORE_NAME), l)) return finish("error", "-Root is not an absolute folder", {});
        if (a.sw("pausestatus"))
        {
            const auto s = core_stage::pause::status(l);
            std::string mods;
            for (const auto& m : s.mods) mods += (mods.empty() ? "" : ",") + m;
            return finish("ok", "", {std::string{"paused: "} + (s.paused ? "true" : "false"), "readable: " + std::string{s.readable ? "true" : "false"},
                                     "count: " + std::to_string(s.mods.size()), "mods: " + mods, "staged: " + s.staged});
        }
        if (a.sw("switch"))
        {
            if (a.pause.size() != 2 || (a.pause[1] != "on" && a.pause[1] != "off")) return finish("error", "-Switch takes a mod name and on or off", {});
            const auto so = core_stage::pause::run_switch(l, a.pause[0], a.pause[1] == "on");
            std::vector<std::string> sd{"count: " + std::to_string(so.count)};
            for (const auto& x : so.details) sd.push_back(x);
            return finish(so.outcome, so.message, sd);
        }
        const auto o = a.sw("enable") ? core_stage::pause::run_enable(l) : core_stage::pause::run_pause(l, a.pause);
        std::vector<std::string> d{"count: " + std::to_string(o.count), "missing: " + std::to_string(o.missing)};
        for (const auto& x : o.details) d.push_back(x);
        return finish(o.outcome, o.message, d);
    }
} // namespace

int wmain(int argc, wchar_t** argv)
{
    const Args a = parse_args(argc, argv);
    if (!a.bad.empty()) return finish("error", a.bad, {});
    if (a.values.count("modid"))
    {
        const auto n = modid::normalize(a.get("modid"));
        out(n.error.empty() ? "id: " + n.id : "error: " + n.error);
        return 0;
    }
    if (a.sw("printbuiltins")) return print_builtins();
    if (a.values.count("added")) return run_added_mode(a);
    if (a.sw("download")) return run_download_mode(a, false);
    if (a.sw("icon")) return run_download_mode(a, true);
    if (a.sw("stage")) return run_stage_mode(a);
    if (a.sw("unstage")) return run_unstage_mode(a);
    if (a.sw("installed")) return run_installed_mode(a);
    if (a.sw("registry")) return run_registry_mode();
    if (a.values.count("results")) return run_results_mode(a);
    if (a.sw("pause") || a.sw("enable") || a.sw("pausestatus") || a.sw("switch")) return run_pause_mode(a);

    Verifier v;
    std::string code, message;
    try
    {
        std::string index = a.get("index"), signature = a.get("signature"), revoked = a.get("revoked"), revoked_sig = a.get("revokedsignature"),
                    keys = a.get("keys"), keys_sig = a.get("keyssignature"), url = a.get("url"), out_dir = a.get("outdir"), transport = a.get("transport"),
                    state_file = a.get("statefile"), package = a.get("package"), id = a.get("id"), version = a.get("version");
        const bool fetch_flag = a.sw("fetch");
        // --- usage and trust roots
        const bool fetch_mode = fetch_flag || !url.empty();
        fs::path out_path, transport_path;
        if (fetch_mode)
        {
            if (fetch_flag && !url.empty()) fail("error", "-Fetch and -Url do not go together");
            if (!index.empty() || !revoked.empty() || !keys.empty() || !signature.empty() || !revoked_sig.empty() || !keys_sig.empty())
            {
                fail("error", "-Fetch and -Url do not combine with -Index, -Revoked or -Keys (or their signatures)");
            }
            if (out_dir.empty()) fail("error", "-Fetch and -Url need -OutDir");
            if (!url.empty())
            {
                if (auto problem = endpoint_problem(url)) fail("error", "-Url: " + *problem);
            }
            out_path = full_path(out_dir);
            if (is_file(out_path)) fail("error", "-OutDir is a file: " + shown(out_path));
            if (!transport.empty())
            {
                if (!is_file(full_path(transport))) fail("error", "transport file not found: " + transport);
                transport_path = full_path(transport);
                std::vector<uint8_t> bytes;
                json::Value tj;
                std::string err;
                if (!read_file(transport_path, 16u << 20, bytes) ||
                    !json::parse(std::string_view{reinterpret_cast<const char*>(bytes.data()), bytes.size()}, tj, err, 16))
                {
                    fail("error", "transport file is not JSON: " + shown(transport_path));
                }
                if (!tj.is_obj()) fail("error", "transport file is not a JSON object: " + shown(transport_path));
            }
        }
        else
        {
            if (!out_dir.empty()) fail("error", "-OutDir needs -Fetch or -Url");
            if (!transport.empty()) fail("error", "-Transport needs -Fetch or -Url");
            if (index.empty() && revoked.empty() && keys.empty()) fail("error", "pass -Index, -Revoked or both (or -Keys, -Fetch, -Url)");
        }
        fs::path keys_path, keys_sig_path, index_path, sig_path, revoked_path, revoked_sig_path, package_path;
        if (!keys.empty())
        {
            if (!is_file(full_path(keys))) fail("error", "keys.json not found: " + keys);
            keys_path = full_path(keys);
            keys_sig_path = keys_sig.empty() ? fs::path{keys_path} += L".minisig" : full_path(keys_sig);
        }
        else if (!keys_sig.empty()) fail("error", "-KeysSignature needs -Keys");
        if (!index.empty())
        {
            if (!is_file(full_path(index))) fail("error", "index not found: " + index);
            index_path = full_path(index);
            sig_path = signature.empty() ? fs::path{index_path} += L".minisig" : full_path(signature);
        }
        else if (!signature.empty()) fail("error", "-Signature needs -Index");
        if (!revoked.empty())
        {
            if (!is_file(full_path(revoked))) fail("error", "revoked list not found: " + revoked);
            revoked_path = full_path(revoked);
            revoked_sig_path = revoked_sig.empty() ? fs::path{revoked_path} += L".minisig" : full_path(revoked_sig);
        }
        else if (!revoked_sig.empty()) fail("error", "-RevokedSignature needs -Revoked");
        const bool with_package = !package.empty() || !id.empty() || !version.empty();
        if (with_package)
        {
            if (package.empty() || id.empty() || version.empty()) fail("error", "-Package, -Id and -Version go together");
            const auto nid = modid::normalize(id);
            if (!nid.error.empty()) fail("error", "-Id: " + nid.error);
            id = nid.id;
            if (index.empty() && !fetch_mode) fail("error", "-Package, -Id and -Version need -Index (or -Fetch, -Url)");
            if (!is_file(full_path(package))) fail("error", "package not found: " + package);
            package_path = full_path(package);
        }
        if (!state_file.empty()) v.state_file = full_path(state_file);
        trust(v, a, a.get("trustedkeys"));
        // The next release key accepted from an earlier keys.json.
        v.trust_saved_next();
        if (!transport_path.empty()) v.note("transport: " + shown(transport_path) + " (fixture)");

        std::optional<KeysResult> kr;
        std::optional<json::Value> ix, rv;
        std::string hash, from;
        if (fetch_mode)
        {
            std::error_code ec;
            if (!path_exists(out_path)) fs::create_directories(out_path, ec);
            auto t = fetch::make_transport(transport_options(a));
            auto f = fetch::run_fetch(v, *t, {out_path, url});
            kr = std::move(f.keys);
            ix = std::move(f.ix);
            rv = std::move(f.rv);
            from = f.from.empty() ? " (verified copy in " + shown(out_path) + ")" : " from " + f.from;
            if (with_package)
            {
                hash = v.check_package_file(*ix, package_path, id, version);
                if (rv) v.check_revoked_match(*rv, id, version, hash);
            }
        }
        else
        {
            if (!keys.empty()) kr = v.check_keys_file(keys_path, keys_sig_path);
            if (!index.empty())
            {
                ix = v.check_index_file(index_path, sig_path);
                if (with_package) hash = v.check_package_file(*ix, package_path, id, version);
            }
            if (!revoked.empty())
            {
                rv = v.check_revoked_file(revoked_path, revoked_sig_path);
                if (with_package) v.check_revoked_match(*rv, id, version, hash);
            }
        }
        std::vector<std::string> what;
        if (kr) what.push_back("keys.json serial " + std::to_string(kr->doc.get("serial")->i));
        if (ix) what.push_back("index serial " + std::to_string(ix->get("serial")->i));
        if (rv) what.push_back("revoked list serial " + std::to_string(rv->get("serial")->i));
        code = "ok";
        message = text::join(what, " and ") + " verified" + from;
    }
    catch (const Reject& r)
    {
        code = r.code;
        message = r.message;
    }
    catch (const Unreachable& u)
    {
        code = "error";
        message = "unexpected failure: " + u.message;
    }
    catch (const std::exception& e)
    {
        code = "error";
        message = std::string{"unexpected failure: "} + e.what();
    }
    return finish(code, message, v.details);
}
