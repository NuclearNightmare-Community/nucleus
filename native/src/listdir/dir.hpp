// Read-only listing of the game's Saved logs and crashes folders, and the Saved/Desktop paths (core story 67; listdir.hpp
// has the natives). Pure helpers: Windows system libraries only, never UE4SS, so listdir_cli.cpp can test them.
//
// The caller never gives a path. A kind names the folder, and Saved comes from the process's own command line the way the
// engine reads it: -userdir=<dir> puts Saved at <dir>\Saved, otherwise it is %LOCALAPPDATA%\NuclearNightmare\Saved.
// Nothing here writes, deletes, reads file contents or follows a reparse point.
#pragma once

#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace core_listdir
{
    constexpr size_t k_max_entries = 64; // entries one listing returns
    constexpr size_t k_max_sub = 128;    // bytes of a <sub> name

    struct Entry
    {
        std::string name; // UTF-8
        bool is_dir = false;
        uint64_t size = 0; // bytes (0 for a folder)
        int64_t mtime = 0; // Unix seconds, last write
    };

    enum class Kind { SavedLogs, SavedCrashes };

    // The two listable kinds ("saved-logs", "saved-crashes"); anything else (desktop included) is false.
    bool parse_list_kind(std::string_view s, Kind& out);
    // The four path kinds, as an index: 0 "saved", 1 "saved-logs", 2 "saved-crashes", 3 "desktop".
    bool parse_path_kind(std::string_view s, int& out);

    // One name from a listing: 1..128 bytes of [A-Za-z0-9 ._-], not "." or "..", no trailing dot or space. No separator,
    // colon, wildcard or drive can pass.
    bool is_sub_name(std::string_view s);

    // The Saved folder from a command line and the LOCALAPPDATA value (both may be empty): "" when -userdir= is present but
    // not an absolute drive path (or LOCALAPPDATA is unusable), else the folder without a trailing separator. A repeated
    // -userdir= uses the last one.
    std::wstring saved_from(const std::wstring& command_line, const std::wstring& local_app_data);

    // The sub-folder of Saved a list kind names: Saved\Logs, Saved\Crashes.
    std::wstring kind_folder(const std::wstring& saved, Kind k);

    // The folder's entries, newest write first (then by name), at most k_max_entries; reparse points and "." / ".." are
    // left out. A missing folder is an empty list (true). false (with why) when the folder is a reparse point or can't be
    // read.
    bool list(const std::wstring& dir, std::vector<Entry>& out, std::string& why);

    // list(<saved folder of kind>) or, with a sub, list(<folder>\<sub>) after finding sub in the kind's listing as a plain
    // folder. why: "bad sub", "sub not in listing", "sub is not a folder", or list's.
    bool list_kind(const std::wstring& saved, Kind k, const std::string* sub, std::vector<Entry>& out, std::string& why);

    // "name\tdir|file\tsize\tmtime\n" per entry (a name can't hold a tab or a newline on Windows).
    std::string encode(const std::vector<Entry>& entries);

    std::string to_utf8(const std::wstring& w);
    std::wstring from_utf8(std::string_view s);

    // The shell's real Desktop folder (SHGetKnownFolderPath(FOLDERID_Desktop), OneDrive-redirected included), "" on failure.
    std::wstring desktop_dir();
} // namespace core_listdir
