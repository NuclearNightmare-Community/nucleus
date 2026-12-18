// Pausing mods (pause.hpp has the record, the builders and the mapping).
#include "pause.hpp"

#include <bcrypt.h>

#include <algorithm>
#include <optional>

#include "apply.hpp"

namespace core_stage::pause
{
    namespace
    {
        constexpr size_t k_max_mods_txt = 262144; // Mod Manager's modstxt.lua MAX (apply.cpp's too)

        char lo(char c) { return (c >= 'A' && c <= 'Z') ? static_cast<char>(c - 'A' + 'a') : c; }
        bool ieq(std::string_view a, std::string_view b)
        {
            if (a.size() != b.size()) return false;
            for (size_t i = 0; i < a.size(); ++i)
                if (lo(a[i]) != lo(b[i])) return false;
            return true;
        }
        std::vector<std::string> split(std::string_view s, char sep)
        {
            std::vector<std::string> out;
            size_t start = 0;
            while (true)
            {
                const size_t i = s.find(sep, start);
                if (i == std::string_view::npos)
                {
                    out.emplace_back(s.substr(start));
                    return out;
                }
                out.emplace_back(s.substr(start, i - start));
                start = i + 1;
            }
        }
        std::string parent_rel(const std::string& p)
        {
            const auto i = p.find_last_of('\\');
            return i == std::string::npos ? std::string{} : p.substr(0, i);
        }
        std::string leaf_rel(const std::string& p)
        {
            const auto i = p.find_last_of('\\');
            return i == std::string::npos ? p : p.substr(i + 1);
        }
        std::wstring abs_of(const Layout& l, const std::string& rel) { return l.root + L"\\" + widen(rel); }
        // A found ".disabled" leaf without its suffix.
        std::string plain_of(const std::string& disabled) { return disabled.size() > 9 ? disabled.substr(0, disabled.size() - 9) : disabled; }

        std::string new_txn()
        {
            uint8_t b[16]{};
            if (BCryptGenRandom(nullptr, b, sizeof b, BCRYPT_USE_SYSTEM_PREFERRED_RNG) != 0) return {};
            static const char* hex = "0123456789abcdef";
            std::string s;
            for (uint8_t c : b)
            {
                s += hex[c >> 4];
                s += hex[c & 15];
            }
            return s;
        }

        // The on-disk spelling of <dir>\<leaf> (a file, compared without case), or "" when there is none.
        std::string find_leaf(const std::wstring& dir, const std::string& leaf)
        {
            WIN32_FIND_DATAW fd{};
            const HANDLE h = FindFirstFileW((dir + L"\\" + widen(leaf)).c_str(), &fd);
            if (h == INVALID_HANDLE_VALUE) return {};
            FindClose(h);
            if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) return {};
            const std::string got = narrow(fd.cFileName);
            return ieq(got, leaf) ? got : std::string{};
        }

        // The names with an "on" line in mods.txt, the way UE4SS reads it (Mod Manager's inventory.lua parseModsTxt): a
        // line with ';' or of 4 characters or fewer is skipped; spaces removed; the name before the first ':', the value
        // after the last; on when the value starts with 1. Exact case.
        // want_on false (story 68): the names whose value does not start with 1 (the lines a mod-on turns on).
        std::vector<std::string> mods_txt_on(const std::string& text_in, bool want_on = true)
        {
            std::vector<std::string> on;
            std::string_view text = text_in;
            if (text.size() >= 3 && text.substr(0, 3) == "\xEF\xBB\xBF") text.remove_prefix(3);
            for (auto line : split(text, '\n'))
            {
                if (!line.empty() && line.back() == '\r') line.pop_back();
                if (line.find(';') != std::string::npos || line.size() <= 4) continue;
                std::string s;
                for (char c : line)
                    if (c != ' ') s.push_back(c);
                const size_t first = s.find(':'), last = s.rfind(':');
                if (first == std::string::npos) continue;
                const std::string value = s.substr(last + 1);
                if ((!value.empty() && value[0] == '1') == want_on) on.push_back(s.substr(0, first));
            }
            return on;
        }

        struct Lock
        {
            HANDLE h = INVALID_HANDLE_VALUE;
            ~Lock()
            {
                if (h != INVALID_HANDLE_VALUE) CloseHandle(h);
            }
        };

        // The refusals before anything is built: applying, interrupted, a staged plan.
        std::optional<std::string> busy(const Layout& l)
        {
            const StagedState st = staged_state(l);
            if (st == StagedState::Applying) return "applying";
            if (st == StagedState::Interrupted) return "interrupted";
            const std::string k = staged_kind(l);
            if (k == "pause" || k == "enable" || k == "mod") return "switch staged";
            if (k != "none") return "changes staged";
            return std::nullopt;
        }

        Outcome refuse(Outcome o, const std::string& code, const std::string& message)
        {
            o.outcome = code;
            o.message = message;
            return o;
        }

        DWORD write_file(const std::wstring& path, const std::string& data)
        {
            const HANDLE f = CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
            if (f == INVALID_HANDLE_VALUE) return GetLastError();
            DWORD w = 0, e = 0;
            if (!data.empty() && (!WriteFile(f, data.data(), static_cast<DWORD>(data.size()), &w, nullptr) || w != data.size())) e = GetLastError() ? GetLastError() : ERROR_WRITE_FAULT;
            if (!e && !FlushFileBuffers(f)) e = GetLastError();
            CloseHandle(f);
            if (e) DeleteFileW(path.c_str());
            return e;
        }

        // Under apply.lock: the checks again, then the staged record (if any) and plan.txt. Nothing remains on failure.
        Outcome commit(const Layout& l, Plan& plan, const std::string* record, Outcome o, std::optional<bool> want_record_absent)
        {
            if (!make_dirs(l.data)) return refuse(o, "error", "the data folder could not be created");
            Lock lock;
            lock.h = CreateFileW((l.data + L"\\apply.lock").c_str(), GENERIC_READ | GENERIC_WRITE | DELETE, 0, nullptr, OPEN_ALWAYS,
                                 FILE_ATTRIBUTE_NORMAL | FILE_FLAG_DELETE_ON_CLOSE, nullptr);
            if (lock.h == INVALID_HANDLE_VALUE) return refuse(o, "applying", "a staged change is being applied (apply.lock is held)");
            if (journal_interrupted(l)) return refuse(o, "interrupted", "an apply was cut short; it is rolled back first");
            if (plan_exists(l))
            {
                const std::string k = staged_kind(l);
                return refuse(o, (k == "pause" || k == "enable" || k == "mod") ? "switch staged" : "changes staged", "a change is staged already");
            }
            // a mod switch (story 68) leaves the pause record alone: nothing to compare
            if (want_record_absent && file_exists(record_path(l)) == *want_record_absent) return refuse(o, *want_record_absent ? "already paused" : "not paused", "the pause record changed");
            plan.txn = new_txn();
            if (plan.txn.empty()) return refuse(o, "error", "no random txn");
            const std::string text = serialize_plan(plan);
            {
                Plan check;
                std::string why, bad;
                if (!parse_plan(text, check, why, bad)) return refuse(o, plan.ops.size() > k_max_ops ? "too many" : "error", "the plan is refused: " + why);
            }
            const std::wstring staged = l.data + L"\\staged";
            const std::wstring files = staged + L"\\files";
            std::wstring created;
            if (record)
            {
                std::string sha;
                for (const auto& op : plan.ops)
                    if (op.kind == OpKind::PauseRec) sha = op.sha256;
                if (!make_dirs(files)) return refuse(o, "error", "the staged folder could not be created");
                const std::wstring final_path = files + L"\\" + widen(sha);
                uint64_t size = 0;
                std::string got;
                if (!(file_exists(final_path) && hash_file(final_path, size, got) && size == record->size() && got == sha))
                {
                    const std::wstring tmp = final_path + L".tmp";
                    if (DWORD e = write_file(tmp, *record)) return refuse(o, "error", "the staged record could not be written (error " + std::to_string(e) + ")");
                    if (!MoveFileExW(tmp.c_str(), final_path.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH))
                    {
                        const DWORD e = GetLastError();
                        DeleteFileW(tmp.c_str());
                        return refuse(o, "error", "the staged record could not be renamed into place (error " + std::to_string(e) + ")");
                    }
                    created = final_path;
                }
            }
            else if (!make_dirs(staged))
            {
                return refuse(o, "error", "the staged folder could not be created");
            }
            if (DWORD e = write_atomic(staged + L"\\plan.txt", text))
            {
                if (!created.empty()) DeleteFileW(created.c_str());
                return refuse(o, "error", "plan.txt could not be written (error " + std::to_string(e) + ")");
            }
            o.outcome = "ok";
            o.txn = plan.txn;
            o.details.push_back("txn: " + plan.txn);
            return o;
        }

        ModEntry* mod_of(Record& r, std::string_view name)
        {
            for (auto& m : r.mods)
                if (ieq(m.name, name)) return &m;
            return nullptr;
        }
        ModEntry& ensure_mod(Record& r, const std::string& name, bool& changed)
        {
            if (ModEntry* m = mod_of(r, name)) return *m;
            r.mods.push_back({name, false, false});
            changed = true;
            return r.mods.back();
        }
    } // namespace

    // ---------------------------------------------------------------- the record
    bool parse_record(std::string_view text, Record& out)
    {
        out = Record{};
        if (text.size() > k_max_record_bytes) return false;
        std::vector<std::string> lines;
        for (auto line : split(text, '\n'))
        {
            if (!line.empty() && line.back() == '\r') line.pop_back();
            for (char c : line)
            {
                const auto u = static_cast<unsigned char>(c);
                if (u != '\t' && (u < 0x20 || u > 0x7e)) return false;
            }
            lines.push_back(std::move(line));
        }
        if (!lines.empty() && lines.back().empty()) lines.pop_back(); // the trailing newline
        if (lines.empty() || lines.size() > k_max_record_lines || lines[0] != "nucleus-paused\t1") return false;
        for (size_t i = 1; i < lines.size(); ++i)
        {
            const auto f = split(lines[i], '\t');
            if (f[0] == "mod")
            {
                if (f.size() != 4 || !is_name(f[1]) || is_stock_mod(f[1]) || mod_of(out, f[1])) return false;
                if (f[2] != "modstxt=on" && f[2] != "modstxt=off") return false;
                if (f[3] != "enabledtxt=yes" && f[3] != "enabledtxt=no") return false;
                out.mods.push_back({f[1], f[2] == "modstxt=on", f[3] == "enabledtxt=yes"});
            }
            else if (f[0] == "pak")
            {
                Target t;
                std::string why;
                if (f.size() != 3 || !is_name(f[1]) || !parse_target(f[2], t, why)) return false;
                if ((t.kind != TargetKind::BasePak && t.kind != TargetKind::LogicPak) || t.disabled) return false;
                for (const auto& p : out.paks)
                    if (ieq(p.target, f[2])) return false;
                out.paks.push_back({f[1], f[2]});
            }
            else
            {
                return false;
            }
        }
        for (const auto& p : out.paks)
            if (!mod_of(out, p.name)) return false;
        return true;
    }

    std::string serialize_record(const Record& r)
    {
        std::string s = "nucleus-paused\t1\n";
        for (const auto& m : r.mods)
        {
            s += "mod\t" + m.name + "\tmodstxt=" + (m.modstxt ? "on" : "off") + "\tenabledtxt=" + (m.enabledtxt ? "yes" : "no") + "\n";
            for (const auto& p : r.paks)
                if (ieq(p.name, m.name)) s += "pak\t" + m.name + "\t" + p.target + "\n";
        }
        return s;
    }

    bool record_fits(const Record& r) { return 1 + r.mods.size() + r.paks.size() <= k_max_record_lines && serialize_record(r).size() <= k_max_record_bytes; }

    std::wstring record_path(const Layout& l) { return l.data + L"\\paused.txt"; }
    std::string record_rel(const Layout& l) { return "NuclearNightmare\\Binaries\\Win64\\ue4ss\\" + narrow(l.core_name) + "Data\\paused.txt"; }

    bool read_record(const Layout& l, Record& out, bool& exists)
    {
        out = Record{};
        exists = file_exists(record_path(l));
        if (!exists) return true;
        std::string text;
        if (!read_file(record_path(l), static_cast<size_t>(k_max_record_bytes), text)) return false;
        if (!parse_record(text, out))
        {
            out = Record{};
            return false;
        }
        return true;
    }

    bool is_base_name(const Layout& l, std::string_view name) { return ieq(name, narrow(l.core_name)) || ieq(name, "ModManager"); }

    // ---------------------------------------------------------------- status
    std::string staged_kind(const Layout& l)
    {
        const std::wstring plan_path = l.data + L"\\staged\\plan.txt";
        if (file_exists(plan_path))
        {
            std::string text, why, bad;
            Plan p;
            if (!read_file(plan_path, k_max_plan_bytes, text) || !parse_plan(text, p, why, bad)) return "other";
            if (p.sw == Switch::ModOff || p.sw == Switch::ModOn) return "mod";
            return p.sw == Switch::Pause ? "pause" : p.sw == Switch::Enable ? "enable" : "other";
        }
        return journal_interrupted(l) ? "other" : "none";
    }

    Status status(const Layout& l)
    {
        Status s;
        Record r;
        bool exists = false;
        s.readable = read_record(l, r, exists);
        s.paused = exists;
        for (const auto& m : r.mods) s.mods.push_back(m.name);
        s.staged = staged_kind(l);
        return s;
    }

    // ---------------------------------------------------------------- the builders
    Outcome run_pause(const Layout& l, const std::vector<std::string>& names)
    {
        Outcome o;
        try
        {
            if (names.empty() || names.size() > k_max_names) return refuse(o, "error", "1 to 256 names");
            for (size_t i = 0; i < names.size(); ++i)
            {
                const auto& n = names[i];
                if (!is_name(n) || is_stock_mod(n) || is_base_name(l, n)) return refuse(o, "error", "not a mod that can be paused: " + n.substr(0, 64));
                for (size_t k = 0; k < i; ++k)
                    if (ieq(names[k], n)) return refuse(o, "error", n + " is listed twice");
            }
            if (auto b = busy(l)) return refuse(o, *b, "refused: " + *b);
            if (file_exists(record_path(l))) return refuse(o, "already paused", "the mods are paused already");

            std::vector<std::string> on;
            {
                const std::wstring mt = l.mods + L"\\mods.txt";
                std::string text;
                if (file_exists(mt))
                {
                    if (!read_file(mt, k_max_mods_txt, text)) return refuse(o, "error", "mods.txt could not be read");
                    on = mods_txt_on(text);
                }
            }
            Plan plan;
            plan.sw = Switch::Pause;
            Record rec;
            const std::string mods_rel = "NuclearNightmare\\Binaries\\Win64\\ue4ss\\Mods\\";
            const std::string paks_rel = "NuclearNightmare\\Content\\Paks";
            for (const auto& n : names)
            {
                ModEntry m{n, false, false};
                std::vector<Op> ops;
                std::vector<PakEntry> paks;
                for (const auto& x : on)
                    if (x == n) m.modstxt = true;
                if (m.modstxt)
                {
                    Op op;
                    op.kind = OpKind::ModsTxt;
                    op.name = n;
                    op.mt = Mt::Off;
                    ops.push_back(std::move(op));
                }
                // a file and its .disabled name (on-disk spelling); false: a conflict
                auto rename = [&](const std::string& dir_rel, const std::string& leaf, bool& found) {
                    found = false;
                    const std::wstring dir = abs_of(l, dir_rel);
                    const std::string got = find_leaf(dir, leaf);
                    if (got.empty()) return true;
                    if (!find_leaf(dir, got + ".disabled").empty()) return false;
                    Op op;
                    op.kind = OpKind::Rename;
                    std::string why;
                    if (!parse_target(dir_rel + "\\" + got, op.target, why) || !parse_target(dir_rel + "\\" + got + ".disabled", op.to, why)) return true;
                    found = true;
                    ops.push_back(std::move(op));
                    return true;
                };
                bool found = false;
                if (!rename(mods_rel + n, "enabled.txt", found)) return refuse(o, "file conflict", "Mods/" + n + "/enabled.txt and enabled.txt.disabled both exist");
                m.enabledtxt = found;
                for (const auto& [dir, leaf] : {std::pair{paks_rel, n + "_P.pak"}, std::pair{paks_rel + "\\LogicMods", n + ".pak"}})
                {
                    if (!rename(dir, leaf, found)) return refuse(o, "file conflict", leaf + " and " + leaf + ".disabled both exist");
                    if (found) paks.push_back({n, ops.back().target.rel});
                }
                if (!m.modstxt && !m.enabledtxt && paks.empty())
                {
                    o.details.push_back("skipped: " + n + " (nothing on)");
                    continue;
                }
                o.details.push_back("pause: " + n + " modstxt=" + (m.modstxt ? "on" : "off") + " enabledtxt=" + (m.enabledtxt ? "yes" : "no") + " paks=" + std::to_string(paks.size()));
                rec.mods.push_back(m);
                for (auto& p : paks) rec.paks.push_back(std::move(p));
                for (auto& op : ops) plan.ops.push_back(std::move(op));
            }
            if (rec.mods.empty()) return refuse(o, "nothing to pause", "none of the named mods is on");
            if (!record_fits(rec)) return refuse(o, "too many", "the pause record would be over its limits");
            const std::string text = serialize_record(rec);
            Sha256 h;
            h.update(text.data(), text.size());
            Op pr;
            pr.kind = OpKind::PauseRec;
            pr.sha256 = h.hex();
            pr.size = text.size();
            if (pr.sha256.empty()) return refuse(o, "error", "SHA-256 is not available");
            plan.ops.push_back(std::move(pr));
            o.count = rec.mods.size();
            o = commit(l, plan, &text, o, true);
            if (o.outcome == "ok") o.message = std::to_string(o.count) + " mods paused at the next restart; the plan has " + std::to_string(plan.ops.size()) + " operations";
            return o;
        }
        catch (const std::exception& e)
        {
            return refuse(o, "error", std::string{"unexpected failure: "} + e.what());
        }
        catch (...)
        {
            return refuse(o, "error", "unexpected failure");
        }
    }

    Outcome run_enable(const Layout& l)
    {
        Outcome o;
        try
        {
            if (auto b = busy(l)) return refuse(o, *b, "refused: " + *b);
            Record rec;
            bool exists = false;
            if (!read_record(l, rec, exists)) return refuse(o, "record unreadable", "paused.txt can't be read");
            if (!exists) return refuse(o, "not paused", "nothing is paused");
            Plan plan;
            plan.sw = Switch::Enable;
            // back from the .disabled name (on-disk spelling) to the recorded name; a missing one is skipped
            auto back = [&](const std::string& canonical, const std::string& what) {
                const std::string dir_rel = parent_rel(canonical), leaf = leaf_rel(canonical);
                const std::wstring dir = abs_of(l, dir_rel);
                const std::string got = find_leaf(dir, leaf + ".disabled");
                if (got.empty())
                {
                    if (find_leaf(dir, leaf).empty())
                    {
                        ++o.missing;
                        o.details.push_back("missing: " + what);
                    }
                    return;
                }
                if (!find_leaf(dir, leaf).empty())
                {
                    ++o.missing;
                    o.details.push_back("kept: " + what + " (both names exist)");
                    return;
                }
                Op op;
                op.kind = OpKind::Rename;
                std::string why;
                if (!parse_target(dir_rel + "\\" + got, op.target, why) || !parse_target(canonical, op.to, why)) return;
                plan.ops.push_back(std::move(op));
            };
            for (const auto& m : rec.mods)
            {
                if (m.modstxt && !dir_exists(l.mods + L"\\" + widen(m.name)))
                {
                    // its folder deleted by hand: no line is turned on for a mod that isn't there
                    ++o.missing;
                    o.details.push_back("missing: Mods/" + m.name + "/");
                }
                else if (m.modstxt)
                {
                    Op op;
                    op.kind = OpKind::ModsTxt;
                    op.name = m.name;
                    op.mt = Mt::On;
                    plan.ops.push_back(std::move(op));
                }
                if (m.enabledtxt) back("NuclearNightmare\\Binaries\\Win64\\ue4ss\\Mods\\" + m.name + "\\enabled.txt", "Mods/" + m.name + "/enabled.txt");
                for (const auto& p : rec.paks)
                    if (ieq(p.name, m.name)) back(p.target, p.target);
            }
            Op pr;
            pr.kind = OpKind::PauseRec;
            plan.ops.push_back(std::move(pr));
            o.count = rec.mods.size();
            o = commit(l, plan, nullptr, o, false);
            if (o.outcome == "ok")
                o.message = std::to_string(o.count) + " mods enabled at the next restart (" + std::to_string(o.missing) + " missing); the plan has " + std::to_string(plan.ops.size()) +
                            " operations";
            return o;
        }
        catch (const std::exception& e)
        {
            return refuse(o, "error", std::string{"unexpected failure: "} + e.what());
        }
        catch (...)
        {
            return refuse(o, "error", "unexpected failure");
        }
    }

    // ---------------------------------------------------------------- story 68: one mod, apart from the global pause
    Outcome run_switch(const Layout& l, const std::string& name, bool on)
    {
        Outcome o;
        try
        {
            if (!is_name(name)) return refuse(o, "error", "not a mod name: " + name.substr(0, 64));
            if (is_stock_mod(name) || is_base_name(l, name)) return refuse(o, "error", "not a mod that can be switched: " + name);
            if (auto b = busy(l)) return refuse(o, *b, "refused: " + *b);
            {
                // a mod in the global pause is switched by ENABLE MODS, never here (the record would disagree with the disk)
                Record rec;
                bool exists = false;
                if (!read_record(l, rec, exists)) return refuse(o, "error", "paused.txt can't be read");
                if (mod_of(rec, name)) return refuse(o, "error", name + " is in the global pause; ENABLE MODS turns it on");
            }
            std::vector<std::string> lines;
            {
                const std::wstring mt = l.mods + L"\\mods.txt";
                std::string text;
                if (file_exists(mt))
                {
                    if (!read_file(mt, k_max_mods_txt, text)) return refuse(o, "error", "mods.txt could not be read");
                    lines = mods_txt_on(text, !on); // off: the lines that are on; on: the lines that are off
                }
            }
            Plan plan;
            plan.sw = on ? Switch::ModOn : Switch::ModOff;
            const std::string mods_rel = "NuclearNightmare\\Binaries\\Win64\\ue4ss\\Mods\\";
            const std::string paks_rel = "NuclearNightmare\\Content\\Paks";
            // the line's own spelling (mods.txt is read with exact case, the files without): a name in another case still
            // finds its line, and the plan's modstxt names it as written there
            std::string line;
            for (const auto& x : lines)
                if (ieq(x, name)) line = x;
            // turning on needs the folder: no line is turned on for a mod that isn't there (as ENABLE MODS)
            if (!line.empty() && (!on || dir_exists(l.mods + L"\\" + widen(name))))
            {
                Op op;
                op.kind = OpKind::ModsTxt;
                op.name = line;
                op.mt = on ? Mt::On : Mt::Off;
                plan.ops.push_back(std::move(op));
                o.details.push_back(std::string{"switch: "} + name + " modstxt=" + (on ? "on" : "off"));
            }
            // a file and its .disabled name (on-disk spelling); false: a conflict
            auto rename = [&](const std::string& dir_rel, const std::string& leaf) {
                const std::wstring dir = abs_of(l, dir_rel);
                const std::string plain = find_leaf(dir, leaf);
                const std::string off = find_leaf(dir, leaf + ".disabled");
                if (!plain.empty() && !off.empty()) return false;
                const std::string& from = on ? off : plain;
                if (from.empty()) return true;
                Op op;
                std::string why;
                op.kind = OpKind::Rename;
                const std::string to = on ? plain_of(from) : from + ".disabled";
                if (!parse_target(dir_rel + "\\" + from, op.target, why) || !parse_target(dir_rel + "\\" + to, op.to, why)) return true;
                o.details.push_back("switch: " + dir_rel + "\\" + from);
                plan.ops.push_back(std::move(op));
                return true;
            };
            if (!rename(mods_rel + name, "enabled.txt")) return refuse(o, "file conflict", "Mods/" + name + "/enabled.txt and enabled.txt.disabled both exist");
            for (const auto& [dir, leaf] : {std::pair{paks_rel, name + "_P.pak"}, std::pair{paks_rel + "\\LogicMods", name + ".pak"}})
                if (!rename(dir, leaf)) return refuse(o, "file conflict", leaf + " and " + leaf + ".disabled both exist");
            if (plan.ops.empty()) return refuse(o, "nothing to switch", std::string{"nothing of "} + name + (on ? " is off" : " is on"));
            o.count = plan.ops.size();
            o = commit(l, plan, nullptr, o, std::nullopt);
            if (o.outcome == "ok") o.message = name + (on ? " turns on" : " turns off") + " at the next restart; the plan has " + std::to_string(plan.ops.size()) + " operations";
            return o;
        }
        catch (const std::exception& e)
        {
            return refuse(o, "error", std::string{"unexpected failure: "} + e.what());
        }
        catch (...)
        {
            return refuse(o, "error", "unexpected failure");
        }
    }

    // ---------------------------------------------------------------- the helper's mapping (install while paused)
    bool map_paused(const Layout& l, Plan& plan, Record& rec, bool& changed, std::string& why)
    {
        changed = false;
        auto drop_paks = [&](const std::string& canonical) {
            const size_t before = rec.paks.size();
            rec.paks.erase(std::remove_if(rec.paks.begin(), rec.paks.end(), [&](const PakEntry& p) { return ieq(p.target, canonical); }), rec.paks.end());
            if (rec.paks.size() != before) changed = true;
        };
        auto to_disabled = [&](Target& t) {
            Target d;
            std::string w;
            if (parse_target(t.rel + ".disabled", d, w)) t = d;
        };
        for (auto& op : plan.ops)
        {
            if (op.kind == OpKind::ModsTxt)
            {
                if (is_base_name(l, op.name)) continue;
                if (op.mt == Mt::On)
                {
                    op.mt = Mt::Off;
                    ModEntry& m = ensure_mod(rec, op.name, changed);
                    if (!m.modstxt) m.modstxt = changed = true;
                }
                else if (op.mt == Mt::Remove)
                {
                    const size_t before = rec.mods.size() + rec.paks.size();
                    rec.paks.erase(std::remove_if(rec.paks.begin(), rec.paks.end(), [&](const PakEntry& p) { return ieq(p.name, op.name); }), rec.paks.end());
                    rec.mods.erase(std::remove_if(rec.mods.begin(), rec.mods.end(), [&](const ModEntry& m) { return ieq(m.name, op.name); }), rec.mods.end());
                    if (rec.mods.size() + rec.paks.size() != before) changed = true;
                }
                continue;
            }
            if (op.kind == OpKind::Put)
            {
                if (is_base_name(l, op.owner) || !is_switchable(op.target)) continue;
                const std::string canonical = op.target.rel;
                ModEntry& m = ensure_mod(rec, op.owner, changed);
                if (op.target.kind == TargetKind::ModFile)
                {
                    if (!m.enabledtxt) m.enabledtxt = changed = true;
                }
                else
                {
                    bool have = false;
                    for (const auto& p : rec.paks)
                        if (ieq(p.target, canonical)) have = true;
                    if (!have)
                    {
                        rec.paks.push_back({m.name, canonical});
                        changed = true;
                    }
                }
                to_disabled(op.target);
                continue;
            }
            if (op.kind == OpKind::Delete)
            {
                const std::string canonical = canonical_rel(op.target);
                if (op.target.kind == TargetKind::ModFile)
                {
                    Target c;
                    std::string w;
                    if (parse_target(canonical, c, w) && is_switchable(c))
                    {
                        if (ModEntry* m = mod_of(rec, c.name); m && m->enabledtxt)
                        {
                            m->enabledtxt = false;
                            changed = true;
                        }
                    }
                }
                else
                {
                    drop_paks(canonical);
                }
                if (!is_base_name(l, op.owner) && is_switchable(op.target) && !file_exists(abs_of(l, op.target.rel)) && file_exists(abs_of(l, op.target.rel + ".disabled")))
                    to_disabled(op.target);
            }
        }
        if (changed && !record_fits(rec)) return why = "the pause record would be over its limits", false;
        return true;
    }
} // namespace core_stage::pause
