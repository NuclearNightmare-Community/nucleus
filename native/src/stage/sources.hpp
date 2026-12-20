// Which catalog an installed mod came from (catalogs-by-url story 4; CAP-7, CAP-8, CAP-9).
//
// The record is <Core>Data\sources.json, written by Nucleus's own stage job (never by the relaunch helper, never by
// Lua): { "schema": 1, "mods": [ { "id", "version", "catalog" }, ... ] } with at most 256 KiB and 1024 entries, at
// most 2 entries per id (the installed version and a staged one). "catalog" is "official" or an added catalog's key id
// (16 upper-case hex digits). A stage writes the entry before it touches the plan, so an install that was staged has
// its source recorded; an entry is believed only when its version equals the version in Mods\<Name>\mod.json, so a
// staged update that was never applied, or a mod changed by hand, never lends its source to the wrong files.
//
// A mod with no entry (installed before this record existed, or by hand) is read as "official" with recorded=false:
// the rule that updates and revocations come only from the source catalog then means the official one, exactly as
// before. Nothing here trusts a catalog's text: ids and versions are validated, "catalog" is one of the two fixed
// shapes, and only a verified key id ever becomes a path elsewhere.
//
// A corrupt record is moved aside (sources.json.bad-<tick>) by a writer and read as empty; a reader leaves it alone.
// Windows and the C++ library only (core's DLL and the test exe build it).
#pragma once

#include <string>
#include <string_view>
#include <vector>

#include "plan.hpp"

namespace core_stage::sources
{
    inline constexpr const char* k_official = "official";
    inline constexpr size_t k_max_bytes = 256 * 1024;
    inline constexpr size_t k_max_entries = 1024;
    inline constexpr size_t k_max_per_id = 2;
    inline constexpr size_t k_max_folders = 1024;

    struct Entry
    {
        std::string id, version, catalog;
    };
    struct Record
    {
        std::vector<Entry> entries;
        bool corrupt = false; // the file was there but unusable (read as empty)
    };

    // "official" or 16 upper-case hex digits.
    bool is_catalog(std::string_view s);

    // Reads the record: a missing file is an empty record; an unusable one is an empty record with corrupt set.
    Record load(const Layout& l);
    // Moves a corrupt record aside (sources.json.bad-<tick>); true when there was none or it was moved.
    bool quarantine(const Layout& l);
    // Writes the record through a tmp file and a rename. "" on success, else why.
    std::string save(const Layout& l, const Record& r);
    // Adds (id, version, catalog) as the newest entry of the id: an entry with the same id and version is replaced, at most
    // k_max_per_id entries per id are kept (the oldest dropped, but never the entry of keep_version, the version installed
    // now), and the whole record is capped at k_max_entries (the oldest dropped).
    void put(Record& r, const std::string& id, const std::string& version, const std::string& catalog, const std::string& keep_version = {});
    // Drops the entries of ids that are not installed (ids: the installed ids) unless a plan is staged.
    void prune(Record& r, const std::vector<std::string>& installed_ids, bool plan_staged);

    struct Installed
    {
        std::string folder;  // Mods\<folder>
        std::string id;      // normalized, "" when mod.json holds no valid id
        std::string version; // as written, "" when none
        std::string catalog; // "official" or a key id
        bool recorded = false; // the record named it (false: read as official)
    };
    // The mods under Mods\: every folder (not a stock UE4SS mod) holding a readable mod.json, with the source the
    // record names for its (id, version). At most k_max_folders folders are looked at.
    std::vector<Installed> scan(const Layout& l, const Record& r);
    // The source of an installed (id, version): the entry matching both, else "official" with recorded false.
    std::string source_of(const Record& r, const std::string& id, const std::string& version, bool& recorded);
} // namespace core_stage::sources
