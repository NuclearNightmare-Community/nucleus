// Catalogs added by URL (added.hpp).
#include "added.hpp"

#include <cstdio>
#include <random>

#include "minisig.hpp"
#include "text.hpp"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <Windows.h>

namespace catalog::added
{
    using json::Value;

    fs::path catalogs_dir(const fs::path& data) { return data / L"catalogs"; }
    fs::path entry_dir(const fs::path& data, const std::string& id) { return catalogs_dir(data) / widen(id); }

    std::string official_id()
    {
        const auto kid = sig::key_id(k_builtin_keys[0].key);
        return kid ? *kid : std::string{};
    }

    std::string normalize_id(std::string_view s)
    {
        if (!text::all_hex(s, 16)) return {};
        std::string o{s};
        for (auto& c : o)
        {
            if (c >= 'a' && c <= 'f') c = static_cast<char>(c - 32);
        }
        return o;
    }

    namespace
    {
        std::string random_hex()
        {
            static thread_local std::mt19937_64 rng{std::random_device{}()};
            char buf[17];
            snprintf(buf, sizeof buf, "%016llx", static_cast<unsigned long long>(rng()));
            return buf;
        }

        // Removes a folder and its content; a folder that can't be removed is not an error here (the caller says so).
        bool remove_tree(const fs::path& p)
        {
            std::error_code ec;
            fs::remove_all(p, ec);
            return !ec && !fs::exists(p, ec);
        }

        std::string host_path_lower(std::string_view u)
        {
            return text::lower(u);
        }
    } // namespace

    // ---------------------------------------------------------------- the URL
    std::string normalize_url(std::string_view in, std::string& problem)
    {
        problem.clear();
        auto bad = [&](const std::string& why) {
            problem = "bad url: " + why;
            return std::string{};
        };
        if (in.size() > 4 * k_max_url_bytes) return bad("longer than " + std::to_string(k_max_url_bytes) + " bytes");
        std::string u = text::trim(in);
        if (u.empty()) return bad("empty");
        if (u.size() > k_max_url_bytes) return bad("longer than " + std::to_string(k_max_url_bytes) + " bytes");
        for (const char c : u)
        {
            if (static_cast<unsigned char>(c) <= 0x20 || static_cast<unsigned char>(c) >= 0x7F) return bad("has a space, control or non-ASCII character");
        }
        if (!text::istarts(u, "https://")) return bad("not an https:// URL");
        u.replace(0, 8, "https://");
        if (u.find_first_of("?#@\\") != std::string::npos) return bad("has user info, a query, a fragment or a backslash");
        // The host in lower case; a URL with no path gets one.
        const size_t hs = 8;
        const size_t he = u.find('/', hs);
        for (size_t i = hs; i < (he == std::string::npos ? u.size() : he); ++i) u[i] = text::ascii_lower(u[i]);
        if (he == std::string::npos) u += "/";
        // A pasted index.json (or its folder) names the folder.
        constexpr std::string_view idx = "/index.json";
        if (u.size() > idx.size() && text::iequal(std::string_view{u}.substr(u.size() - idx.size()), idx)) u.resize(u.size() - idx.size() + 1);
        if (u.back() != '/') u += '/';
        if (u.size() > k_max_url_bytes) return bad("longer than " + std::to_string(k_max_url_bytes) + " bytes");
        if (auto p = endpoint_problem(u)) return bad(*p);
        const std::string low = host_path_lower(u);
        if (low == host_path_lower(k_builtin_primary) || low == host_path_lower(k_builtin_fallback))
            return bad("that is the official catalog, which is always present");
        return u;
    }

    // ---------------------------------------------------------------- the store
    const Entry* find(const Store& s, const std::string& id)
    {
        for (const auto& e : s.entries)
        {
            if (e.id == id) return &e;
        }
        return nullptr;
    }

    std::string load_store(const fs::path& data, Store& out)
    {
        out.entries.clear();
        const fs::path f = catalogs_dir(data) / L"store.json";
        if (!path_exists(f)) return {};
        const std::string head = "catalogs/store.json is not usable (" + std::string{"it is left as it is"} + "): ";
        std::vector<uint8_t> bytes;
        bool too_big = false;
        if (!read_file(f, k_max_store_bytes, bytes, &too_big)) return head + (too_big ? "over 64 KiB" : "it could not be read");
        Value j;
        std::string err;
        if (!json::parse(std::string_view{reinterpret_cast<const char*>(bytes.data()), bytes.size()}, j, err, 8) || !j.is_obj()) return head + "not a JSON object";
        const Value* schema = j.get("schema");
        if (!schema || !schema->is_int() || schema->i != 1) return head + "schema is not 1";
        const Value* list = j.get("catalogs");
        if (!list || !list->is_arr()) return head + "catalogs is not an array";
        if (list->items.size() > k_max_catalogs) return head + "more than 16 catalogs";
        Store s;
        for (size_t i = 0; i < list->items.size(); ++i)
        {
            const Value& x = list->items[i];
            const std::string at = head + "entry " + std::to_string(i) + ": ";
            if (!x.is_obj()) return at + "not an object";
            Entry e;
            for (const char* field : {"id", "url", "key", "name", "owner", "accepted"})
            {
                const Value* v = x.get(field);
                if (!v || !v->is_str()) return at + field + " is missing or not a string";
            }
            e.id = x.get("id")->s;
            e.url = x.get("url")->s;
            e.key = x.get("key")->s;
            e.name = x.get("name")->s;
            e.owner = x.get("owner")->s;
            e.accepted = x.get("accepted")->s;
            const auto kid = catalog_key_id(e.key);
            if (!kid || *kid != e.id || normalize_id(e.id) != e.id) return at + "id is not the id of its key";
            std::string why;
            if (normalize_url(e.url, why) != e.url) return at + "url is not a normalized https catalog URL";
            Value block = Value::object();
            block.set("name", Value::string(e.name));
            block.set("owner", Value::string(e.owner));
            block.set("key", Value::string(e.key));
            if (auto p = catalog_block_problem(&block)) return at + *p;
            if (!parse_iso(e.accepted)) return at + "accepted is not an ISO time";
            if (find(s, e.id)) return at + "id is listed twice";
            s.entries.push_back(std::move(e));
        }
        out = std::move(s);
        return {};
    }

    std::string save_store(const fs::path& data, const Store& s)
    {
        Value j = Value::object();
        j.set("schema", Value::integer(1));
        Value arr = Value::array();
        for (const auto& e : s.entries)
        {
            Value x = Value::object();
            x.set("id", Value::string(e.id));
            x.set("url", Value::string(e.url));
            x.set("key", Value::string(e.key));
            x.set("name", Value::string(e.name));
            x.set("owner", Value::string(e.owner));
            x.set("accepted", Value::string(e.accepted));
            arr.items.push_back(std::move(x));
        }
        j.set("catalogs", std::move(arr));
        const std::string text = json::write(j, true);
        if (text.size() > k_max_store_bytes) return "the store would be over 64 KiB";
        std::error_code ec;
        fs::create_directories(catalogs_dir(data), ec);
        const fs::path f = catalogs_dir(data) / L"store.json";
        const fs::path tmp = catalogs_dir(data) / widen(".store-" + random_hex() + ".tmp");
        if (!write_file(tmp, text.data(), text.size())) return "catalogs/store.json could not be written";
        if (!MoveFileExW(tmp.c_str(), f.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH))
        {
            DeleteFileW(tmp.c_str());
            return "catalogs/store.json could not be replaced";
        }
        return {};
    }

    std::string list_json(const Store& s)
    {
        auto item = [](const std::string& id, bool official, const std::string& url, const std::string& name, const std::string& owner, const std::string& key,
                       const std::string& accepted) {
            std::string o = "{\"id\":" + json::quote(id) + ",\"official\":" + (official ? "true" : "false") + ",\"url\":" + json::quote(url) +
                            ",\"name\":" + json::quote(name) + ",\"owner\":" + json::quote(owner) + ",\"key\":" + json::quote(key);
            if (!accepted.empty()) o += ",\"accepted\":" + json::quote(accepted);
            return o + "}";
        };
        // The official record is compiled: its flag comes from nowhere else.
        std::string out = "[" + item(official_id(), true, k_builtin_primary, "Official catalog", "NuclearNightmare-Community", k_builtin_keys[0].key, "");
        for (const auto& e : s.entries) out += "," + item(e.id, false, e.url, e.name, e.owner, e.key, e.accepted);
        return out + "]";
    }

    bool png_dimensions(const uint8_t* p, size_t n, int64_t& w, int64_t& h)
    {
        static const uint8_t sig_bytes[8] = {0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A};
        if (!p || n < 24) return false;
        for (int i = 0; i < 8; ++i)
        {
            if (p[i] != sig_bytes[i]) return false;
        }
        auto be = [&](size_t o) { return (static_cast<uint32_t>(p[o]) << 24) | (static_cast<uint32_t>(p[o + 1]) << 16) | (static_cast<uint32_t>(p[o + 2]) << 8) | p[o + 3]; };
        if (be(8) != 13 || p[12] != 'I' || p[13] != 'H' || p[14] != 'D' || p[15] != 'R') return false;
        w = be(16);
        h = be(20);
        return w >= 1 && h >= 1;
    }

    // ---------------------------------------------------------------- fetching one catalog
    namespace
    {
        std::string details_json(const std::vector<std::string>& details)
        {
            Value arr = Value::array();
            for (const auto& d : details) arr.items.push_back(Value::string(d));
            return json::write(arr);
        }
        std::string strip_bom(const std::string& s) { return s.rfind("\xEF\xBB\xBF", 0) == 0 ? s.substr(3) : s; }

        struct Icon
        {
            std::string file;    // a verified PNG's path
            std::string problem; // declared but failed a check
        };

        // The block's icon, best effort: its size, SHA-256 and PNG header are all checked, and a failure only means the
        // catalog's name shows instead (CAP-5). Only the verified SHA-256 becomes a file name.
        Icon fetch_icon(fetch::Transport& t, Verifier& v, const fs::path& dir, const std::string& base, const std::string& id, const Value& block,
                        const std::atomic<bool>& cancel)
        {
            Icon r;
            const Value* icon = block.get("icon");
            if (!icon)
            {
                remove_tree(dir / L"icons"); // the catalog declares none now
                return r;
            }
            const std::string raw = icon->get("url")->s;
            const std::string url = raw.rfind("https://", 0) == 0 ? raw : base + raw;
            const std::string sha = text::lower(icon->get("sha256")->s);
            const int64_t size = icon->get("size")->i, width = icon->get("width")->i, height = icon->get("height")->i;
            const fs::path icons = dir / L"icons";
            fetch::Plan plan;
            plan.id = id;
            plan.version = "icon";
            plan.ext = ".png";
            plan.url = url;
            plan.sha256 = sha;
            plan.size = static_cast<uint64_t>(size);
            plan.label = "the icon of catalog " + id;
            plan.hosts = {host_of(base), host_of(url)};
            fs::path file;
            try
            {
                file = fetch::run_download(v, t, plan, icons, cancel);
                std::vector<uint8_t> bytes;
                int64_t w = 0, h = 0;
                if (!read_file(file, k_catalog_icon_max_bytes, bytes) || !png_dimensions(bytes.data(), bytes.size(), w, h))
                {
                    r.problem = "the icon is not a PNG";
                }
                else if (w != h || w != width || h != height)
                {
                    r.problem = "the icon is " + std::to_string(w) + "x" + std::to_string(h) + " pixels; the catalog block says " + std::to_string(width) + "x" + std::to_string(height) + " (square)";
                }
                else
                {
                    r.file = shown(file);
                }
                if (r.file.empty())
                {
                    DeleteFileW(file.c_str());
                    file.clear();
                }
            }
            catch (const Reject& e)
            {
                r.problem = "the icon was refused (" + e.code + "): " + e.message;
            }
            catch (const Unreachable& e)
            {
                r.problem = "the icon could not be fetched: " + e.message;
            }
            catch (const std::exception& e)
            {
                r.problem = std::string{"the icon could not be fetched: "} + e.what();
            }
            // Only the current icon stays, and only once there is a new verified one: a failed fetch keeps what was there.
            if (!r.file.empty())
            {
                std::error_code ec;
                for (fs::directory_iterator it{icons, ec}, end; !ec && it != end; it.increment(ec))
                {
                    if (it->path() == file) continue;
                    std::error_code e2;
                    fs::remove(it->path(), e2);
                }
            }
            return r;
        }

        // The icon already kept for the block's declared icon (its SHA-256 names the file), when it is there and still a PNG of
        // the declared size; nothing is fetched.
        Icon kept_icon(const fs::path& dir, const Value& block)
        {
            Icon r;
            const Value* icon = block.get("icon");
            if (!icon) return r;
            const fs::path f = dir / L"icons" / widen(text::lower(icon->get("sha256")->s) + ".png");
            std::vector<uint8_t> bytes;
            int64_t w = 0, h = 0;
            if (read_file(f, k_catalog_icon_max_bytes, bytes) && png_dimensions(bytes.data(), bytes.size(), w, h) && w == icon->get("width")->i && h == icon->get("height")->i)
                r.file = shown(f);
            return r;
        }

        Outcome ok_outcome(Verifier& v, const fetch::RunResult& res, const Entry& e, const std::string& name, const std::string& owner, const Icon& icon, bool from_copy,
                           const std::string& url)
        {
            Outcome o;
            std::vector<std::string> what;
            what.push_back("index serial " + std::to_string(res.ix.get("serial")->i));
            if (res.rv) what.push_back("revoked list serial " + std::to_string(res.rv->get("serial")->i));
            std::string msg;
            for (size_t i = 0; i < what.size(); ++i) msg += (i ? " and " : "") + what[i];
            o.outcome = "ok";
            o.message = msg + " verified" + (from_copy ? " (verified copy)" : " from " + res.from);
            std::string p = "{\"source\":";
            p += from_copy ? "\"copy\",\"base\":null" : "\"network\",\"base\":" + json::quote(res.from);
            p += ",\"index_issued\":" + json::quote(res.ix.get("issued")->s);
            p += ",\"revoked_issued\":" + (res.rv ? json::quote(res.rv->get("issued")->s) : std::string{"null"});
            p += ",\"details\":" + details_json(v.details);
            p += ",\"index\":" + strip_bom(v.last_index_text);
            p += ",\"revoked\":" + (res.rv ? strip_bom(v.last_revoked_text) : std::string{"null"});
            p += ",\"catalog_id\":" + json::quote(e.id) + ",\"catalog_name\":" + json::quote(name) + ",\"catalog_owner\":" + json::quote(owner);
            p += ",\"icon_file\":" + (icon.file.empty() ? std::string{"null"} : json::quote(icon.file));
            if (!icon.problem.empty()) p += ",\"icon_problem\":" + json::quote(icon.problem);
            (void)url;
            o.payload = p + "}";
            return o;
        }

        // A verifier code that means "signed by another key than the pinned one".
        bool is_key_problem(const Reject& r)
        {
            // Only a key mismatch: a malformed block key or a built-in key is an invalid index, not a re-key.
            return r.code == "unknown-key" ||
                   (r.code == "invalid-index" && (r.message.find("is not the key that signed the index") != std::string::npos ||
                                                  r.message.find("is not the pinned key") != std::string::npos));
        }

        // The fetch shared by accept and refresh: the pinned key's files into dir. Throws what run_fetch throws.
        fetch::RunResult fetch_pinned(fetch::Transport& t, Verifier& v, const fs::path& dir, const std::string& url, const std::string& key)
        {
            v.state_file = dir / L"state.json";
            v.trust_catalog(key);
            v.note("trust: pinned catalog key " + v.pinned_key_id);
            const fs::path copy = dir / L"copy";
            std::error_code ec;
            fs::create_directories(copy, ec);
            if (ec) fail("error", "the catalog folder could not be created: " + shown(copy));
            return fetch::run_fetch(v, t, {copy, url, true});
        }
    } // namespace

    // ---------------------------------------------------------------- preview
    Outcome preview(fetch::Transport& t, const fs::path& data, const std::string& url, Pending& pending, const std::atomic<bool>& cancel)
    {
        (void)cancel;
        Verifier v;
        v.adopt_block_key = true;
        const fs::path tmp = catalogs_dir(data) / widen(".preview-" + random_hex());
        struct Cleanup
        {
            fs::path d, parent;
            ~Cleanup()
            {
                remove_tree(d);
                RemoveDirectoryW(parent.c_str()); // only when empty: a preview leaves nothing behind
            }
        } cleanup{tmp, catalogs_dir(data)};
        Outcome o;
        try
        {
            std::error_code ec;
            fs::create_directories(tmp, ec);
            if (ec) fail("error", "the preview folder could not be created");
            auto res = fetch::run_fetch(v, t, {tmp, url, true});
            const Value* block = res.ix.get("catalog");
            Pending p;
            p.url = url;
            p.key = text::trim(block->get("key")->s);
            p.key_id = v.pinned_key_id;
            p.name = block->get("name")->s;
            p.owner = block->get("owner")->s;
            size_t packages = res.ix.get("packages")->items.size();
            std::string icon = "null";
            if (const Value* ic = block->get("icon"))
            {
                icon = "{\"url\":" + json::quote(ic->get("url")->s) + ",\"size\":" + std::to_string(ic->get("size")->i) +
                       ",\"width\":" + std::to_string(ic->get("width")->i) + ",\"height\":" + std::to_string(ic->get("height")->i) + "}";
            }
            o.outcome = "ok";
            o.message = "catalog " + p.name + " by " + p.owner + " (key " + p.key_id + ") verified; " + std::to_string(packages) + " packages";
            o.payload = "{\"url\":" + json::quote(url) + ",\"name\":" + json::quote(p.name) + ",\"owner\":" + json::quote(p.owner) + ",\"key\":" + json::quote(p.key) +
                        ",\"fingerprint\":" + json::quote(p.key_id) + ",\"serial\":" + std::to_string(res.ix.get("serial")->i) +
                        ",\"issued\":" + json::quote(res.ix.get("issued")->s) + ",\"packages\":" + std::to_string(packages) + ",\"icon\":" + icon +
                        ",\"details\":" + details_json(v.details) + "}";
            pending = std::move(p);
            return o;
        }
        catch (const Reject& r)
        {
            o.outcome = r.code;
            o.message = r.message;
        }
        catch (const Unreachable& u)
        {
            o.outcome = "unreachable";
            o.message = u.message;
        }
        catch (const std::exception& e)
        {
            o.outcome = "error";
            o.message = std::string{"unexpected failure: "} + e.what();
        }
        o.payload = "{\"details\":" + details_json(v.details) + "}";
        return o;
    }

    // ---------------------------------------------------------------- accept
    std::string accept_problem(const fs::path& data, const Pending& p)
    {
        Store s;
        if (auto problem = load_store(data, s); !problem.empty()) return problem;
        for (const auto& k : k_builtin_keys)
        {
            if (catalog_key_id(k.key) == p.key_id) return "official key";
        }
        if (find(s, p.key_id)) return "already added";
        if (s.entries.size() >= k_max_catalogs) return "16 catalogs are added";
        return {};
    }

    void PendingPreview::set(int64_t job, Pending p, Time now)
    {
        m_set = true;
        m_job = job;
        m_pending = std::move(p);
        m_at = now;
    }
    const Pending* PendingPreview::peek(int64_t job, Time now) const
    {
        if (!m_set || m_job != job || now - m_at > k_ttl) return nullptr;
        return &m_pending;
    }
    std::optional<Pending> PendingPreview::take(int64_t job, Time now)
    {
        const Pending* p = peek(job, now);
        if (!p) return std::nullopt;
        std::optional<Pending> out = std::move(m_pending);
        m_set = false;
        return out;
    }
    std::string claim(PendingPreview& pending, int64_t job, PendingPreview::Time now, const fs::path& data, Pending& out)
    {
        const Pending* p = pending.peek(job, now);
        if (!p) return "no pending preview";
        if (std::string why = accept_problem(data, *p); !why.empty()) return why;
        out = *pending.take(job, now);
        return {};
    }

    Outcome accept(fetch::Transport& t, const fs::path& data, const Pending& p, const std::atomic<bool>& cancel)
    {
        Verifier v;
        Outcome o;
        const fs::path dir = entry_dir(data, p.key_id);
        bool keep = false;
        struct Cleanup
        {
            const fs::path& d;
            const bool& keep;
            ~Cleanup()
            {
                if (!keep) remove_tree(d);
            }
        } cleanup{dir, keep};
        try
        {
            if (catalog_key_id(p.key) != p.key_id) fail("error", "the previewed key is not a minisign public key");
            // Whatever an earlier, unfinished add left under this id goes first (the store has no entry for it): a stale
            // state.json would refuse the catalog's serial later.
            if (!remove_tree(dir)) fail("error", "an earlier folder for this catalog could not be removed: " + shown(dir));
            auto res = fetch_pinned(t, v, dir, p.url, p.key);
            const Value* block = res.ix.get("catalog");
            if (block->get("name")->s != p.name || block->get("owner")->s != p.owner)
                fail("changed", "the catalog's name or owner changed since the preview; nothing was added, preview it again");
            Entry e;
            e.id = p.key_id;
            e.url = p.url;
            e.key = p.key;
            e.name = block->get("name")->s;
            e.owner = block->get("owner")->s;
            e.accepted = iso(now_ticks());
            Store s;
            if (auto problem = load_store(data, s); !problem.empty()) fail("error", problem);
            if (find(s, e.id)) fail("error", "that catalog is already added");
            if (s.entries.size() >= k_max_catalogs) fail("error", "16 catalogs are added already");
            s.entries.push_back(e);
            if (auto problem = save_store(data, s); !problem.empty()) fail("error", problem);
            keep = true;
            const Icon icon = fetch_icon(t, v, dir, e.url, e.id, *block, cancel);
            o = ok_outcome(v, res, e, e.name, e.owner, icon, res.from.empty(), e.url);
            return o;
        }
        catch (const Reject& r)
        {
            // Another key than the one the player saw: refused, nothing kept.
            o.outcome = is_key_problem(r) ? "key-changed" : r.code;
            o.message = is_key_problem(r) ? "the catalog is signed by another key than the one that was shown; nothing was added (" + r.message + ")" : r.message;
        }
        catch (const Unreachable& u)
        {
            o.outcome = "unreachable";
            o.message = u.message;
        }
        catch (const std::exception& e)
        {
            o.outcome = "error";
            o.message = std::string{"unexpected failure: "} + e.what();
        }
        o.payload = "{\"details\":" + details_json(v.details) + "}";
        return o;
    }

    // ---------------------------------------------------------------- refresh
    Outcome refresh(fetch::Transport& t, const fs::path& data, const Entry& e, const std::atomic<bool>& cancel)
    {
        Verifier v;
        Outcome o;
        const fs::path dir = entry_dir(data, e.id);
        try
        {
            if (catalog_key_id(e.key) != e.id) fail("error", "the store entry's key does not match its id");
            auto res = fetch_pinned(t, v, dir, e.url, e.key);
            const Value* block = res.ix.get("catalog");
            const bool from_copy = res.from.empty();
            // From the verified copy (unreachable) nothing is fetched: an icon already kept is reported.
            const Icon icon = from_copy ? kept_icon(dir, *block) : fetch_icon(t, v, dir, e.url, e.id, *block, cancel);
            o = ok_outcome(v, res, e, block->get("name")->s, block->get("owner")->s, icon, from_copy, e.url);
            if (from_copy)
            {
                // Unreachable: the last verified copy still verifies, so it may be shown, but nothing newer is known.
                o.outcome = "unreachable";
                o.message = "catalog " + e.name + " is unreachable; its last verified copy is used (" + o.message + ")";
            }
            return o;
        }
        catch (const Reject& r)
        {
            if (is_key_problem(r))
            {
                o.outcome = "re-keyed";
                o.message = "catalog " + e.name + " (key " + e.id + ") is now signed by another key than the one you accepted; it is refused and its earlier copy is not used (" + r.message + ")";
            }
            else
            {
                o.outcome = r.code;
                o.message = "catalog " + e.name + ": " + r.message;
            }
        }
        catch (const Unreachable& u)
        {
            o.outcome = "unreachable";
            o.message = "catalog " + e.name + " is unreachable: " + u.message;
        }
        catch (const std::exception& ex)
        {
            o.outcome = "error";
            o.message = std::string{"unexpected failure: "} + ex.what();
        }
        o.payload = "{\"details\":" + details_json(v.details) + ",\"catalog_id\":" + json::quote(e.id) + "}";
        return o;
    }

    // ---------------------------------------------------------------- remove
    std::string remove(const fs::path& data, const std::string& id)
    {
        if (id == official_id()) return "official";
        Store s;
        if (auto problem = load_store(data, s); !problem.empty()) return problem;
        if (!find(s, id)) return "not added";
        std::erase_if(s.entries, [&](const Entry& e) { return e.id == id; });
        if (auto problem = save_store(data, s); !problem.empty()) return problem;
        remove_tree(entry_dir(data, id));
        return {};
    }
} // namespace catalog::added
