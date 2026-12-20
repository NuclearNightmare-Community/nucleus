// Which catalog an installed mod came from (sources.hpp has the rules).
#include "sources.hpp"

#include <algorithm>

#include "../catalog/json.hpp"
#include "../catalog/verify.hpp"
#include "apply.hpp"
#include "pause.hpp"

namespace core_stage::sources
{
    namespace
    {
        namespace cat = ::catalog;
        using cat::json::Value;

        std::wstring record_path(const Layout& l) { return l.data + L"\\sources.json"; }

        bool is_upper_hex16(std::string_view s)
        {
            if (s.size() != 16) return false;
            for (const char c : s)
                if (!((c >= '0' && c <= '9') || (c >= 'A' && c <= 'F'))) return false;
            return true;
        }
    } // namespace

    bool is_catalog(std::string_view s) { return s == k_official || is_upper_hex16(s); }

    Record load(const Layout& l)
    {
        Record r;
        const std::wstring path = record_path(l);
        if (!file_exists(path)) return r;
        auto bad = [&] {
            Record c;
            c.corrupt = true;
            return c;
        };
        std::string text;
        if (!read_file(path, k_max_bytes, text)) return bad();
        Value j;
        std::string err;
        if (!cat::json::parse(text, j, err, 8) || !j.is_obj()) return bad();
        const Value* mods = j.get("mods");
        if (!mods || !mods->is_arr() || mods->items.size() > k_max_entries) return bad();
        for (const auto& m : mods->items)
        {
            if (!m.is_obj()) return bad();
            const Value* id = m.get("id");
            const Value* ver = m.get("version");
            const Value* c = m.get("catalog");
            if (!id || !ver || !c || !id->is_str() || !ver->is_str() || !c->is_str()) return bad();
            const auto n = cat::modid::normalize(id->s);
            if (!n.error.empty() || n.id != id->s || !cat::is_semver(ver->s) || !is_catalog(c->s)) return bad();
            r.entries.push_back({n.id, ver->s, c->s});
        }
        return r;
    }

    bool quarantine(const Layout& l)
    {
        const std::wstring path = record_path(l);
        if (!file_exists(path)) return true;
        const Record r = load(l);
        if (!r.corrupt) return true;
        const std::wstring stamp = std::to_wstring(GetTickCount64());
        for (int n = 0; n < 8; ++n)
            if (MoveFileExW(path.c_str(), (path + L".bad-" + stamp + (n ? L"-" + std::to_wstring(n) : std::wstring{})).c_str(), 0)) return true;
        return false;
    }

    std::string save(const Layout& l, const Record& r)
    {
        Value mods = Value::array();
        for (const auto& e : r.entries)
        {
            Value o = Value::object();
            o.set("id", Value::string(e.id));
            o.set("version", Value::string(e.version));
            o.set("catalog", Value::string(e.catalog));
            mods.items.push_back(std::move(o));
        }
        Value j = Value::object();
        j.set("schema", Value::integer(1));
        j.set("mods", std::move(mods));
        const std::string text = cat::json::write(j, true) + "\n";
        if (text.size() > k_max_bytes) return "sources.json would be over 256 KiB";
        if (!make_dirs(l.data)) return "the data folder could not be created";
        if (const DWORD e = write_atomic(record_path(l), text)) return "sources.json could not be written (Windows error " + std::to_string(e) + ")";
        return {};
    }

    void put(Record& r, const std::string& id, const std::string& version, const std::string& catalog, const std::string& keep_version)
    {
        std::erase_if(r.entries, [&](const Entry& e) { return e.id == id && e.version == version; });
        // Newest last. Make room for the new entry: drop this id's oldest entries, but never the installed version's.
        size_t same = 0;
        for (const auto& e : r.entries)
            if (e.id == id) ++same;
        for (auto it = r.entries.begin(); same >= k_max_per_id && it != r.entries.end();)
        {
            if (it->id == id && !(!keep_version.empty() && it->version == keep_version))
            {
                it = r.entries.erase(it);
                --same;
            }
            else
            {
                ++it;
            }
        }
        r.entries.push_back({id, version, catalog});
        while (r.entries.size() > k_max_entries) r.entries.erase(r.entries.begin());
    }

    void prune(Record& r, const std::vector<std::string>& installed_ids, bool plan_staged)
    {
        if (plan_staged) return;
        std::erase_if(r.entries, [&](const Entry& e) { return std::find(installed_ids.begin(), installed_ids.end(), e.id) == installed_ids.end(); });
    }

    std::string source_of(const Record& r, const std::string& id, const std::string& version, bool& recorded)
    {
        recorded = false;
        for (auto it = r.entries.rbegin(); it != r.entries.rend(); ++it)
        {
            if (it->id == id && it->version == version)
            {
                recorded = true;
                return it->catalog;
            }
        }
        return k_official;
    }

    std::vector<Installed> scan(const Layout& l, const Record& r)
    {
        std::vector<Installed> out;
        WIN32_FIND_DATAW fd{};
        const HANDLE h = FindFirstFileW((l.mods + L"\\*").c_str(), &fd);
        if (h == INVALID_HANDLE_VALUE) return out;
        size_t seen = 0;
        do
        {
            if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) || (fd.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)) continue;
            if (++seen > k_max_folders) break;
            const std::string folder = narrow(fd.cFileName);
            if (!is_name(folder) || is_stock_mod(folder)) continue;
            std::string text;
            if (!read_file(l.mods + L"\\" + fd.cFileName + L"\\mod.json", 64 * 1024, text)) continue;
            Value j;
            std::string err;
            if (!cat::json::parse(text, j, err, 16) || !j.is_obj()) continue;
            Installed i;
            i.folder = folder;
            const auto n = cat::modid::normalize(j.get("id"));
            if (n.error.empty()) i.id = n.id;
            const Value* v = j.get("version");
            if (v && v->is_str() && v->s.size() <= 128) i.version = v->s;
            i.catalog = k_official;
            if (!i.id.empty()) i.catalog = source_of(r, i.id, i.version, i.recorded);
            out.push_back(std::move(i));
        } while (FindNextFileW(h, &fd));
        FindClose(h);
        // Core and the Mod Manager come with the base pack: always official, whatever a record says.
        for (auto& i : out)
        {
            if (pause::is_base_name(l, i.folder))
            {
                i.catalog = k_official;
                i.recorded = false;
            }
        }
        return out;
    }
} // namespace core_stage::sources
