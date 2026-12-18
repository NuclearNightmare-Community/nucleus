// Pausing mods (Mod Manager v2 story 11; README "Pausing mods"): DISABLE MODS stages one switch plan that turns off
// every named mod (its mods.txt lines to 0, Mods\<Name>\enabled.txt and its paks renamed to their ".disabled" names) and
// writes the pause record <Core>Data\paused.txt in the same transaction; ENABLE MODS stages the exact inverse, built
// from that record. Story 3's helper applies either after the game exits (stage/apply.hpp), with its journal and
// rollback, so the disk holds the old set or the new set, never a mix. Shared by core's DLL (native/src/pause.cpp: the
// natives), the catalog test exe (-Pause, -Enable, -PauseStatus) and the helper (the record format and the mapping
// below). Windows and the C++ library only; never throws.
//
// The record (<Core>Data\paused.txt; at most 64 KiB and 512 lines, printable ASCII, "\n" lines, tab-separated):
//   nucleus-paused\t1
//   mod\t<Name>\tmodstxt=on|off\tenabledtxt=yes|no     per mod: whether the pause turned its mods.txt line off, and
//                                                      whether it renamed its enabled.txt
//   pak\t<Name>\t<canonical pak target>                each pak the pause renamed (its name without .disabled)
// Every pak line's <Name> has a mod line; names are unique without case; it lists only what the pause changed.
//
// run_pause(names): 1-256 mod names (plan.hpp's <Name> rule; never a stock UE4SS mod, core or the Mod Manager:
// is_base_name). Every path comes from the fixed layout and what is on disk, never from the input: per name, its mods.txt
// lines when any is on (UE4SS's rule: the value after ':' starts with 1; names exact case), Mods\<Name>\enabled.txt
// when it exists, and Content\Paks\<Name>_P.pak and Content\Paks\LogicMods\<Name>.pak when they exist (their on-disk
// spelling). A name with none of these is left out. Refused (nothing written): "changes staged" (another plan is
// staged), "switch staged", "applying", "interrupted", "already paused", "nothing to pause", "file conflict" (a file and
// its .disabled name both exist), "too many" (plan or record limits), "error: <why>". On ok: staged\files\<sha256> (the
// new record) and staged\plan.txt (kind switch pause), written under apply.lock.
// run_enable(): from the record: modstxt <Name> on for modstxt=on, enabled.txt.disabled -> enabled.txt for
// enabledtxt=yes, each <pak>.disabled -> <pak>, and pauserec - (the record deleted). A recorded file whose .disabled name
// is gone (deleted by hand) is skipped and counted as missing, so is a modstxt=on mod whose Mods\<Name>\ folder is gone
// (no line is turned on for it); one whose plain name already exists is skipped (counted too). Refused:
// "not paused", "record unreadable", and the staged/applying/interrupted refusals above.
//
// map_paused (the helper, for a plan that is not a switch while the record exists; story 11's install while paused):
// for an owner that is not core or the Mod Manager, modstxt on becomes off and puts of a pak or enabled.txt go to their
// .disabled names, and the record gains them (so ENABLE MODS turns them on); a delete of a pak or enabled.txt whose
// plain file is gone but whose .disabled name exists goes to that name; deletes and modstxt remove drop their record
// entries (no entries left: paused.txt is deleted in that transaction). installed.txt keeps the canonical names (stage/apply.cpp).
#pragma once

#include <string>
#include <vector>

#include "plan.hpp"

namespace core_stage::pause
{
    inline constexpr size_t k_max_names = 256;
    inline constexpr size_t k_max_record_lines = 512;

    struct ModEntry
    {
        std::string name;
        bool modstxt = false;    // its mods.txt line was on (the pause set it to 0)
        bool enabledtxt = false; // enabled.txt was renamed
    };
    struct PakEntry
    {
        std::string name;   // the mod (a mod line has it)
        std::string target; // canonical pak target (plan.hpp)
    };
    struct Record
    {
        std::vector<ModEntry> mods;
        std::vector<PakEntry> paks;
    };
    bool parse_record(std::string_view text, Record& out);
    std::string serialize_record(const Record& r);
    // false when the record breaks a limit (bytes, lines).
    bool record_fits(const Record& r);

    std::wstring record_path(const Layout& l); // <data>\paused.txt
    std::string record_rel(const Layout& l);   // relative to <root>
    // exists false: no record. false: a record that can't be read or parsed (out empty).
    bool read_record(const Layout& l, Record& out, bool& exists);

    // Core and the Mod Manager (the base pack): never paused, compared without case.
    bool is_base_name(const Layout& l, std::string_view name);

    struct Outcome
    {
        std::string outcome = "error"; // ok, or the refusal (above)
        std::string message;
        size_t count = 0;   // mods in the plan (pause) or in the record (enable)
        size_t missing = 0; // enable: recorded files whose .disabled name is gone
        std::string txn;
        std::vector<std::string> details;
    };
    Outcome run_pause(const Layout& l, const std::vector<std::string>& names);
    Outcome run_enable(const Layout& l);
    // Story 68: turns ONE mod off (on false) or on (on true) at the next start, apart from the global pause: its mods.txt
    // line, Mods\<Name>\enabled.txt and its two paks, found as run_pause finds them (on: the .disabled names back). One
    // switch plan of kind mod-off or mod-on with no pauserec; paused.txt is only read, to refuse a mod the record lists
    // ("error"). Refused like a pause (changes staged, switch staged, applying, interrupted, file conflict) plus "nothing
    // to switch"; core, the Mod Manager and stock mods are refused ("error"). count: operations in the plan.
    Outcome run_switch(const Layout& l, const std::string& name, bool on);

    struct Status
    {
        bool paused = false;          // the record exists
        bool readable = true;         // false: it exists but can't be read or parsed
        std::vector<std::string> mods; // the record's mods, in its order
        std::string staged = "none";  // none | pause | enable | mod | other (a plan that is not a switch, or one cut short)
    };
    Status status(const Layout& l);
    // The staged plan's kind: "none", "pause", "enable", "mod" (a story 68 mod switch) or "other" (a plan that isn't a switch or doesn't parse, or an
    // apply cut short).
    std::string staged_kind(const Layout& l);

    // The helper's mapping (above). changed: the record changed (the caller writes it in the transaction). false (why
    // set) when the mapped record breaks its limits.
    bool map_paused(const Layout& l, Plan& plan, Record& rec, bool& changed, std::string& why);
} // namespace core_stage::pause
