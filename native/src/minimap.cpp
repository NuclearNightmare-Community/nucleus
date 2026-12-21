// Game update V8.3.6 story 14: a HUD minimap row for map mods (minimap.hpp has the contract).
#include "minimap.hpp"

#include <excpt.h>

#include <array>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <cwchar>
#include <format>
#include <memory>
#include <mutex>
#include <string>
#include <string_view>

#include <Unreal/NameTypes.hpp>

#include "core_config.hpp"
#include "minimap/row.hpp"
#include "minimap/scan.hpp"
#include "minimap/unload.hpp"

// After the UE4SS headers, so their own Windows setup wins.
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <Windows.h>

#include <polyhook2/Detour/x64Detour.hpp>

using namespace RC;
using namespace RC::Unreal;

namespace core_native::minimap
{
    const std::string g_fn_row = std::string{CORE_NAME} + "_MinimapRow";
    const std::string g_fn_clear = std::string{CORE_NAME} + "_MinimapClear";
    const std::string g_fn_status = std::string{CORE_NAME} + "_MinimapStatus";

    namespace
    {
        // The game's row (V8.3.6, dumps/<build>/minimap-investigation/): 0x38 bytes. The lookup returns a pointer to one.
        struct Row
        {
            const wchar_t* package; // +0x00 the world's outermost package name
            const wchar_t* picture; // +0x08 the picture's object path
            double min_x;           // +0x10 the world rectangle in cm
            double min_y;           // +0x18
            double max_x;           // +0x20
            double max_y;           // +0x28
            uint8_t flag;           // +0x30
            uint8_t pad[7];
        };
        static_assert(sizeof(Row) == k_row_size);
        static_assert(offsetof(Row, picture) == 0x08 && offsetof(Row, min_x) == 0x10 && offsetof(Row, max_y) == 0x28 && offsetof(Row, flag) == 0x30);

        // A row with its strings, owned here and never freed or changed while it can still be in the game's hands: the
        // registrations rotate through k_slots slots, so a pointer the game kept stays valid for k_slots - 1 more calls.
        struct Slot
        {
            Row row{};
            // The package FName (index | number << 32) last found equal / not equal to the registered level.
            std::atomic<uint64_t> match_raw{0};
            std::atomic<uint64_t> miss_raw{0};
            wchar_t package[k_max_path + 1]{};
            wchar_t picture[k_max_path + 1]{};
        };
        constexpr size_t k_slots = 8;
        constexpr size_t k_name_offset = 0x18; // UObjectBase::NamePrivate (the lookup reads [outermost + 0x18])

        enum State : int
        {
            kNone = 0,       // not scanned
            kScanned = 1,    // the lookup is found; the detour goes in on the first tick
            kInstalling = 2,
            kInstalled = 3,
            kNoMatch = 4,    // the scan found nothing usable: the game stays stock
            kFailed = 5,     // the detour could not be installed
        };

        using LookupFn = const Row* (*)(void* ctx);
        using OuterFn = void* (*)(void* ctx);

        std::array<Slot, k_slots> g_slots;
        size_t g_next = 0; // game thread
        std::mutex g_mu;
        std::atomic<Slot*> g_active{nullptr};
        std::atomic<int> g_state{kNone};
        std::atomic<int> g_inflight{0};
        std::atomic<uint64_t> g_hits{0};
        std::atomic<uint64_t> g_tramp_addr{0};
        OuterFn g_outer = nullptr;
        ScanResult g_scan;
        uint64_t g_image_base = 0;      // where the exe is loaded
        // The exe's link-time base (the addresses in the notes: 0x1450E78C0 is RVA 0x50E78C0 here). The loader rewrites the header's
        // ImageBase to where ASLR put the image, so the notes' addresses are this plus the RVA, not read from memory.
        constexpr uint64_t g_preferred_base = 0x140000000ull;
        std::unique_ptr<PLH::x64Detour> g_det;
        // Game update V8.3.8 story 2: V8.3.8 inlined one caller of the lookup (InitializeFieldMapView's copy loops over the
        // table itself, a second lea site), which a detour on the lookup can't reach. So a registered row is also put into
        // the table's TutorialMap row (a stock map no map mod's session loads), and put back by clear and shutdown: every
        // reader of the table, inlined or not, then finds it. g_swap_row is that table row (null: not found, detour only);
        // g_swapped_row is it while ours is in (the hook counts a hit when the game's own lookup returns it).
        Row* g_swap_row = nullptr;
        Row g_swap_orig{};
        bool g_swap_saved = false;
        std::atomic<const Row*> g_swapped_row{nullptr};
        uint64_t g_tramp = 0;
        std::string g_why; // kNoMatch / kFailed

        // ------------------------------------------------------------------ the hook

        // The outermost object's FName as 8 raw bytes, under SEH. false when the helper or the read faults.
        bool outermost_name_raw(void* ctx, uint64_t* raw)
        {
            __try
            {
                void* o = g_outer(ctx);
                if (!o) return false;
                *raw = *reinterpret_cast<const uint64_t*>(static_cast<const uint8_t*>(o) + k_name_offset);
                return true;
            }
            __except (seh_filter(GetExceptionCode()))
            {
                return false;
            }
        }

        // Whether the package named by raw is the level. Catches everything; false on any problem.
        bool package_is(uint64_t raw, const wchar_t* level) noexcept
        {
            try
            {
                const FName name(static_cast<uint32_t>(raw & 0xFFFFFFFFu), static_cast<uint32_t>(raw >> 32));
                return name.ToString() == level;
            }
            catch (...)
            {
                return false;
            }
        }

        const Row* hook_body(void* ctx) noexcept
        {
            const uint64_t t = g_tramp_addr.load(std::memory_order_acquire);
            if (!t) return nullptr;
            // The game's own answer first: every stock map gets it back untouched.
            const Row* r = reinterpret_cast<LookupFn>(t)(ctx);
            if (r)
            {
                if (r == g_swapped_row.load(std::memory_order_relaxed)) g_hits.fetch_add(1, std::memory_order_relaxed);
                return r;
            }
            if (!ctx) return r;
            Slot* s = g_active.load(std::memory_order_acquire);
            if (!s) return r;
            uint64_t raw = 0;
            if (!outermost_name_raw(ctx, &raw) || raw == 0) return r;
            if (raw == s->match_raw.load(std::memory_order_relaxed))
            {
                g_hits.fetch_add(1, std::memory_order_relaxed);
                return &s->row;
            }
            if (raw == s->miss_raw.load(std::memory_order_relaxed)) return r;
            if (package_is(raw, s->package))
            {
                s->match_raw.store(raw, std::memory_order_relaxed);
                g_hits.fetch_add(1, std::memory_order_relaxed);
                return &s->row;
            }
            s->miss_raw.store(raw, std::memory_order_relaxed);
            return r;
        }

        struct Inflight
        {
            Inflight() { g_inflight.fetch_add(1, std::memory_order_acq_rel); }
            ~Inflight() { g_inflight.fetch_sub(1, std::memory_order_acq_rel); }
        };

        const Row* hook_lookup(void* ctx)
        {
            Inflight in;
            return hook_body(ctx);
        }

        // ------------------------------------------------------------------ the scan

        // The table's first rows, read under SEH: pointers into the image, the flag 0 or 1, finite rectangles.
        bool probe_table(const uint8_t* table, uint32_t rows, uint64_t lo, uint64_t hi)
        {
            __try
            {
                for (uint32_t i = 0; i < rows; ++i)
                {
                    const uint8_t* r = table + static_cast<size_t>(i) * k_row_size;
                    uint64_t p[2];
                    double d[4];
                    std::memcpy(p, r, 16);
                    std::memcpy(d, r + 0x10, 32);
                    if (p[0] < lo || p[0] >= hi || p[1] < lo || p[1] >= hi) return false;
                    if (r[0x30] > 1) return false;
                    for (double v : d)
                        if (!std::isfinite(v)) return false;
                    if (d[2] <= d[0] || d[3] <= d[1]) return false;
                }
                return true;
            }
            __except (seh_filter(GetExceptionCode()))
            {
                return false;
            }
        }

        // The table row whose package is the tutorial's (the last stock row on V8.3.6 to V8.3.8): the one core lends to a map
        // mod's row. Exactly one match, else none (the detour alone). Reads wide strings inside the image, under SEH.
        Row* find_swap_row(uint8_t* table, uint32_t rows)
        {
            constexpr std::wstring_view k_tail = L"/TutorialMap";
            Row* found = nullptr;
            __try
            {
                for (uint32_t i = 0; i < rows; ++i)
                {
                    Row* r = reinterpret_cast<Row*>(table + static_cast<size_t>(i) * k_row_size);
                    const std::wstring_view name{r->package, wcsnlen(r->package, 256)};
                    if (name.size() >= k_tail.size() && name.substr(name.size() - k_tail.size()) == k_tail)
                    {
                        if (found) return nullptr;
                        found = r;
                    }
                }
            }
            __except (seh_filter(GetExceptionCode()))
            {
                return nullptr;
            }
            return found;
        }

        // Writes one row into the table's swap row (the first time saving the game's own bytes). false: not possible.
        bool swap_in(const Row& row)
        {
            if (!g_swap_row) return false;
            DWORD old = 0;
            if (!VirtualProtect(g_swap_row, sizeof(Row), PAGE_READWRITE, &old)) return false;
            if (!g_swap_saved)
            {
                std::memcpy(&g_swap_orig, g_swap_row, sizeof(Row));
                g_swap_saved = true;
            }
            g_swapped_row.store(nullptr, std::memory_order_release);
            std::memcpy(g_swap_row, &row, sizeof(Row));
            g_swapped_row.store(g_swap_row, std::memory_order_release);
            DWORD ignored = 0;
            VirtualProtect(g_swap_row, sizeof(Row), old, &ignored);
            return true;
        }

        // Puts the game's own row back. true when ours was in.
        bool swap_out()
        {
            if (!g_swap_row || !g_swap_saved || !g_swapped_row.load(std::memory_order_acquire)) return false;
            g_swapped_row.store(nullptr, std::memory_order_release);
            DWORD old = 0;
            if (VirtualProtect(g_swap_row, sizeof(Row), PAGE_READWRITE, &old))
            {
                std::memcpy(g_swap_row, &g_swap_orig, sizeof(Row));
                DWORD ignored = 0;
                VirtualProtect(g_swap_row, sizeof(Row), old, &ignored);
            }
            else
                logf("ERROR minimap: the game's own table row could not be put back");
            return true;
        }

        void set_state(int state, std::string why)
        {
            g_why = std::move(why);
            g_state.store(state, std::memory_order_release);
        }

        std::string state_name(int s)
        {
            switch (s)
            {
            case kScanned: return "pending";
            case kInstalling: return "installing";
            case kInstalled: return "installed";
            case kNoMatch: return "nomatch";
            case kFailed: return "failed";
            default: return "none";
            }
        }

        // At most 200 printable bytes of text for an error message.
        std::string quote(std::string_view s)
        {
            std::string out;
            for (unsigned char c : s.substr(0, 200)) out += (c >= 0x20 && c <= 0x7E && c != '\'') ? static_cast<char>(c) : '?';
            if (s.size() > 200) out += std::format("... ({} bytes)", s.size());
            return out;
        }

        [[noreturn]] void refuse(const std::string& error)
        {
            logf("REFUSED {}", error);
            throw ArgError(error);
        }
    } // namespace

    void init()
    {
        try
        {
            if (g_state.load() != kNone) return;
            const HMODULE module = GetModuleHandleW(nullptr);
            const auto* base = reinterpret_cast<const uint8_t*>(module);
            const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
            if (!module || dos->e_magic != IMAGE_DOS_SIGNATURE) return set_state(kNoMatch, "the game's image can't be read");
            const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
            if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC)
                return set_state(kNoMatch, "the game's image is not a 64-bit PE");
            g_image_base = reinterpret_cast<uint64_t>(base);
            const IMAGE_SECTION_HEADER* sec = IMAGE_FIRST_SECTION(nt);
            const IMAGE_SECTION_HEADER* text = nullptr;
            for (WORD i = 0; i < nt->FileHeader.NumberOfSections; ++i)
                if (std::memcmp(sec[i].Name, ".text", 6) == 0) text = &sec[i];
            if (!text) return set_state(kNoMatch, "the game's image has no .text section");
            const ScanResult r = scan(base + text->VirtualAddress, text->Misc.VirtualSize, text->VirtualAddress);
            if (!r.ok)
            {
                logf("minimap: the game's minimap lookup was not found ({}); map mods get no HUD minimap, the game stays stock", r.why);
                return set_state(kNoMatch, r.why);
            }
            const uint64_t size = nt->OptionalHeader.SizeOfImage;
            if (r.table_end_rva > size || !probe_table(base + r.table_rva, r.rows, g_image_base, g_image_base + size))
            {
                const std::string why = "the table the lookup reads doesn't look like minimap rows";
                logf("minimap: the game's minimap lookup was found at 0x{:X}, but {}; map mods get no HUD minimap, the game stays stock", g_preferred_base + r.fn_rva, why);
                return set_state(kNoMatch, why);
            }
            g_scan = r;
            g_swap_row = find_swap_row(const_cast<uint8_t*>(base) + r.table_rva, r.rows);
            if (g_swap_row) logf("minimap: table row {} is the tutorial's, lent to a map mod's row", static_cast<size_t>(reinterpret_cast<uint8_t*>(g_swap_row) - (base + r.table_rva)) / k_row_size);
            else logf("minimap: no single tutorial row in the table; the lookup's hook alone answers (a reader that inlines the lookup is not served)");
            g_outer = reinterpret_cast<OuterFn>(g_image_base + r.outer_rva);
            logf("minimap: lookup at 0x{:X}, table at 0x{:X} ({} rows), outermost-object helper at 0x{:X} (addresses at the default image base 0x{:X}; the image is at 0x{:X})",
                 g_preferred_base + r.fn_rva, g_preferred_base + r.table_rva, r.rows, g_preferred_base + r.outer_rva, g_preferred_base, g_image_base);
            set_state(kScanned, "");
        }
        catch (const std::exception& e)
        {
            logf("ERROR minimap: scanning the game's code failed: {}", e.what());
            g_state.store(kNoMatch);
        }
        catch (...)
        {
            logf("ERROR minimap: scanning the game's code failed (unknown exception)");
            g_state.store(kNoMatch);
        }
    }

    void tick_pre(Hook::TCallbackIterationData<void>&, UEngine*, float, bool)
    {
        if (g_state.load(std::memory_order_acquire) != kScanned) return;
        try
        {
            int expect = kScanned;
            if (!g_state.compare_exchange_strong(expect, kInstalling)) return;
            auto det = std::make_unique<PLH::x64Detour>(g_image_base + g_scan.fn_rva, reinterpret_cast<uint64_t>(&hook_lookup), &g_tramp);
            if (!det->hook() || !g_tramp)
            {
                logf("ERROR minimap: the detour on the lookup could not be installed; map mods get no HUD minimap, the game stays stock");
                g_det.reset();
                set_state(kFailed, "the detour could not be installed");
                return;
            }
            g_det = std::move(det);
            g_tramp_addr.store(g_tramp, std::memory_order_release);
            logf("minimap: hook installed on the lookup (original continues at 0x{:X})", g_tramp);
            set_state(kInstalled, "");
        }
        catch (const std::exception& e)
        {
            logf("ERROR minimap: installing the hook failed: {}", e.what());
            set_state(kFailed, "installing the hook threw");
        }
        catch (...)
        {
            logf("ERROR minimap: installing the hook failed (unknown exception)");
            set_state(kFailed, "installing the hook threw");
        }
    }

    void shutdown()
    {
        try
        {
            g_active.store(nullptr, std::memory_order_release);
            {
                std::lock_guard guard{g_mu};
                swap_out(); // the table must not point into this DLL's memory after it unloads
            }
            {
                int expect = kScanned; // no install after shutdown
                g_state.compare_exchange_strong(expect, kNoMatch);
            }
            if (g_det)
            {
                if (!g_det->unHook())
                {
                    // The jump into this DLL may still be in the game's code: keep the detour object (never run its
                    // destructor, which would try again) and say so.
                    logf("ERROR minimap: the hook could not be removed; the game may crash when this DLL unloads");
                    (void)g_det.release();
                    return;
                }
                g_tramp_addr.store(0, std::memory_order_release);
                const UnloadWait wait = wait_inflight(g_inflight, 500, [] { Sleep(1); });
                if (!wait.free_detour)
                {
                    // Same as the unHook failure above: a call is still inside the hook, so keep the detour object (never free its
                    // trampoline). That saves the trampoline only; the DLL itself is not pinned. Release first: a throwing log must not free it.
                    (void)g_det.release();
                    logf("ERROR minimap: {}", wait.error);
                    return;
                }
                g_det.reset();
                logf("minimap: hook removed ({} hit(s) of the registered row)", g_hits.load());
            }
        }
        catch (...)
        {
            logf("ERROR minimap: removing the hook failed (unknown exception)");
        }
    }

    // ------------------------------------------------------------------ the natives

    namespace
    {
        std::string take_string(const Lua& lua, int arg, const char* name)
        {
            const std::string type{lua.get_type_string()};
            if (type != "string") refuse(std::format("{}: argument {} ({}) must be a string, got {}", g_fn_row, arg, name, describe_first_arg(lua)));
            return std::string{lua.get_string(1)}; // get_string removes it: copied at once
        }
        double take_number(const Lua& lua, int arg, const char* name)
        {
            const std::string type{lua.get_type_string()};
            if (type != "number") refuse(std::format("{}: argument {} ({}) must be a number, got {}", g_fn_row, arg, name, describe_first_arg(lua)));
            return lua.get_number(1);
        }
    } // namespace

    int l_row(const Lua& lua)
    {
        return guarded(lua, g_fn_row, [&]() -> Result {
            require_game_thread(g_fn_row);
            const int32_t n = lua.get_stack_size();
            if (n != 6 && n != 7)
                refuse(std::format("{}: expected 6 or 7 arguments (level, picture, minX, minY, maxX, maxY[, flag]), got {}", g_fn_row, n));
            const std::string level = take_string(lua, 1, "level");
            const std::string picture = take_string(lua, 2, "picture");
            const double min_x = take_number(lua, 3, "minX");
            const double min_y = take_number(lua, 4, "minY");
            const double max_x = take_number(lua, 5, "maxX");
            const double max_y = take_number(lua, 6, "maxY");
            int64_t flag = 1;
            if (n == 7)
            {
                const std::string type{lua.get_type_string()};
                if (type != "number" || !lua.is_integer(1)) refuse(std::format("{}: argument 7 (flag) must be an integer, got {}", g_fn_row, describe_first_arg(lua)));
                flag = lua.get_integer(1);
                if (flag != 0 && flag != 1) refuse(std::format("{}: flag must be 0 or 1, got {}", g_fn_row, flag));
            }
            if (const std::string why = check_level(level); !why.empty()) refuse(std::format("{}: {}, got '{}'", g_fn_row, why, quote(level)));
            if (const std::string why = check_picture(picture, level); !why.empty()) refuse(std::format("{}: {}, got '{}'", g_fn_row, why, quote(picture)));
            if (const std::string why = check_rect(min_x, min_y, max_x, max_y); !why.empty()) refuse(std::format("{}: {}", g_fn_row, why));

            bool swapped = false;
            {
                std::lock_guard guard{g_mu};
                Slot& s = g_slots[g_next++ % k_slots];
                for (size_t i = 0; i < level.size(); ++i) s.package[i] = static_cast<wchar_t>(static_cast<unsigned char>(level[i]));
                s.package[level.size()] = 0;
                for (size_t i = 0; i < picture.size(); ++i) s.picture[i] = static_cast<wchar_t>(static_cast<unsigned char>(picture[i]));
                s.picture[picture.size()] = 0;
                s.row.package = s.package;
                s.row.picture = s.picture;
                s.row.min_x = min_x;
                s.row.min_y = min_y;
                s.row.max_x = max_x;
                s.row.max_y = max_y;
                s.row.flag = static_cast<uint8_t>(flag);
                s.match_raw.store(0, std::memory_order_relaxed);
                s.miss_raw.store(0, std::memory_order_relaxed);
                g_active.store(&s, std::memory_order_release);
                swapped = swap_in(s.row);
            }
            const int st = g_state.load(std::memory_order_acquire);
            logf("minimap: row registered for {} (picture {}, rect ({}, {})-({}, {}), flag {}; hook {}; table row {})", quote(level), quote(picture), min_x, min_y, max_x, max_y, flag, state_name(st), swapped ? "swapped" : "not swapped");
            Result r;
            r.kind = Result::Kind::Bool;
            r.boolean = swapped || st == kInstalled || st == kScanned || st == kInstalling;
            return r;
        });
    }

    int l_clear(const Lua& lua)
    {
        return guarded(lua, g_fn_clear, [&]() -> Result {
            require_game_thread(g_fn_clear);
            require_args(lua, g_fn_clear, 0, "");
            Result r;
            r.kind = Result::Kind::Bool;
            r.boolean = g_active.exchange(nullptr, std::memory_order_acq_rel) != nullptr;
            {
                std::lock_guard guard{g_mu};
                swap_out();
            }
            if (r.boolean) logf("minimap: row cleared");
            return r;
        });
    }

    int l_status(const Lua& lua)
    {
        return guarded(lua, g_fn_status, [&]() -> Result {
            require_game_thread(g_fn_status);
            require_args(lua, g_fn_status, 0, "");
            const int st = g_state.load(std::memory_order_acquire);
            const Slot* s = g_active.load(std::memory_order_acquire);
            std::string level = "none";
            if (s)
            {
                level.clear();
                for (const wchar_t* c = s->package; *c; ++c) level += static_cast<char>(*c);
            }
            Result r;
            r.kind = Result::Kind::String;
            r.text = std::format("hook={} row={} hits={} swap={} lookup=0x{:X} table=0x{:X} rows={}{}{}", state_name(st), level, g_hits.load(), g_swapped_row.load(std::memory_order_acquire) ? "in" : "out",
                                 st >= kScanned && st != kNoMatch ? g_preferred_base + g_scan.fn_rva : 0, st >= kScanned && st != kNoMatch ? g_preferred_base + g_scan.table_rva : 0,
                                 g_scan.rows, g_why.empty() ? "" : " why=", g_why);
            return r;
        });
    }
} // namespace core_native::minimap
