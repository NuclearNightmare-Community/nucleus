// Images from files (core story 50, CAP-15): taking a PNG from a mod's own folder or core's download cache and staging
// its canonical copy, the only file the engine ever gets. Windows and the C++ library (plus png.hpp); no UE4SS, so core's
// DLL (image.cpp, <Core>_ImageFile) and the console test exe (image_cli.cpp) share it. Nothing here spells core's name:
// the caller passes the folders.
//
// Path rule (a caller's file name, relative to its own mod folder; image.lua checks the same rule first):
//   1..240 bytes; segments split on "/" or "\", 1..8 of them, each non-empty, of [A-Za-z0-9 _.-], not "." or "..", not
//   ending in "." or a space, not a reserved device name (CON PRN AUX NUL COM1-9 LPT1-9, with or without extension);
//   the last ends in ".png" (any case). Absolute, drive, UNC, ":" and ".." paths all fail it.
// Cache name: exactly 64 hex digits (any case); the file is <downloads>\<lowercase>.png and its SHA-256 must equal it.
//
// take(): opens the file (following links), takes its final path (GetFinalPathNameByHandleW) and requires it under the
// root's final path ("outside its folder (a link?)"); refuses a folder and a file with more than one hard link; a size
// above maxBytes fails before anything is read; reads through the same handle; checks the PNG (png.hpp); writes the
// canonical copy as <staging>\<sha256 of the copy>.png.
//
// Absolute variant (core story 58: Steam's glyph PNGs): Request.absolute = true, name an absolute path (UTF-8) that must
// lie under root: "X:\..." (either slash), at most 1024 bytes, no ":" after the drive, no ?*"<>| or control characters,
// no empty, "." or ".." segment, ending in ".png" (any case) ("not an absolute .png path"); lexically under root
// ("outside its folder"), then by its final path as above ("outside its folder (a link?)"). The rest is the same.
//
// Staging (one Stager per process): the folder is emptied (its plain files) on the first take of the session; it holds
// at most max_files files and max_bytes bytes written this session ("too many images this session" beyond). A copy
// already written this session is not written or counted again.
#pragma once

#include <cstdint>
#include <mutex>
#include <set>
#include <string>
#include <string_view>

#include "png.hpp"

namespace core_image
{
    constexpr size_t k_max_name = 240;
    constexpr size_t k_max_segments = 8;
    constexpr uint64_t k_max_bytes_limit = 2097152;
    constexpr uint32_t k_max_px_limit = 2048;
    constexpr size_t k_stage_files = 512;
    constexpr uint64_t k_stage_bytes = 64ull << 20;

    // The path rule above; joined (when given) receives the segments joined with "\".
    bool valid_rel_path(std::string_view name, std::string* joined = nullptr);
    // 64 hex digits.
    bool valid_cache_name(std::string_view name);
    // A mod folder name: [A-Za-z0-9_-]{1,64}.
    bool valid_where(std::string_view where);
    // Core story 58: the absolute variant's path rule above; wide (when given) receives the path with "\" separators.
    constexpr size_t k_max_abs = 1024;
    bool valid_abs_png(std::string_view path, std::wstring* wide = nullptr);

    class Stager
    {
      public:
        explicit Stager(std::wstring dir, size_t max_files = k_stage_files, uint64_t max_bytes = k_stage_bytes)
            : m_dir(std::move(dir)), m_max_files(max_files), m_max_bytes(max_bytes)
        {
        }
        // Writes data as <dir>\<sha>.png (once per session). true: path set; false: reason set.
        bool stage(const std::string& data, std::wstring& path, std::string& reason);
        const std::wstring& dir() const { return m_dir; }

      private:
        void empty_once();
        std::mutex m_mu;
        std::wstring m_dir;
        size_t m_max_files;
        uint64_t m_max_bytes;
        bool m_emptied = false;
        std::set<std::string> m_names;
        uint64_t m_bytes = 0;
    };

    struct Request
    {
        std::wstring root;  // the folder the name is relative to (a mod folder, or the downloads folder)
        std::string name;   // a relative path (file), a 64-hex name (cache) or an absolute path (absolute)
        bool cache = false;
        bool absolute = false; // core story 58: name is an absolute path that must lie under root
        uint64_t max_bytes = 262144;
        PngBounds bounds;
    };

    struct Taken
    {
        bool ok = false;
        std::string reason;  // when not ok
        std::wstring staged; // when ok
        uint32_t width = 0, height = 0;
    };

    Taken take(const Request& req, Stager& stager);

    // UTF-8 <-> UTF-16 and a "\\?\" long-path form of an absolute path.
    std::wstring widen(std::string_view s);
    std::string narrow(std::wstring_view w);
    std::wstring long_path(const std::wstring& abs);
} // namespace core_image
