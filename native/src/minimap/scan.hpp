// Core's HUD minimap row for map mods (game update V8.3.6 story 14): the pure part that finds the game's minimap lookup
// in the executable's code. Header-only, no UE4SS and no Windows headers, so the test exe (minimap_cli.cpp) runs it over
// a real game exe on disk and a copy with its pattern broken.
//
// The lookup (V8.3.6 Shipping exe 0x1450e78c0, found by dumps/<build>/minimap-investigation/) takes a UObject* (rcx), walks
// to its outermost object (a call to a small helper), turns that package's FName into text, strips the PIE prefix and
// compares it with the first field of each row of a table in .data (5 rows of 0x38 bytes at 0x149a260e0), returning the
// matching row or null. It is the only reader of that table (one lea pair). The pattern below is the function's own
// code, with every displacement and call target wild: the prologue, four calls, then the two leas that take the table's
// start and end, and the compare loop with its 0x38 stride. The table and the helper are read from the function's own
// operands, so a patch that moves them doesn't break the scan; a patch that changes the code does, and then core logs
// once and installs nothing.
#pragma once

#include <cstddef>
#include <cstdint>
#include <cstring>
#include <string>

namespace core_native::minimap
{
    constexpr size_t k_row_size = 0x38; // the table's stride (row layout in minimap.cpp)

    struct ScanResult
    {
        bool ok = false;
        std::string why;            // when !ok
        uint32_t matches = 0;       // how many places matched the pattern (1 is the only good value)
        uint64_t fn_rva = 0;        // the lookup
        uint64_t outer_rva = 0;     // the outermost-object helper its first call goes to
        uint64_t table_rva = 0;     // first row
        uint64_t table_end_rva = 0; // one past the last row
        uint32_t rows = 0;
    };

    namespace scan_detail
    {
        // -1 is a wildcard byte.
        constexpr int16_t k_pattern[] = {
            // 0: mov [rsp+8], rbx; push rdi; sub rsp, 0x40; call <outermost>
            0x48, 0x89, 0x5C, 0x24, 0x08, 0x57, 0x48, 0x83, 0xEC, 0x40, 0xE8, -1, -1, -1, -1,
            // 15: lea rdx,[rsp+0x30]; mov rcx,[rax+0x18]; mov [rsp+0x58],rcx; lea rcx,[rsp+0x58]; call <FName::ToString>
            0x48, 0x8D, 0x54, 0x24, 0x30, 0x48, 0x8B, 0x48, 0x18, 0x48, 0x89, 0x4C, 0x24, 0x58, 0x48, 0x8D, 0x4C, 0x24, 0x58, 0xE8, -1, -1, -1, -1,
            // 39: xor r8d,r8d; lea rdx,[rsp+0x30]; lea rcx,[rsp+0x20]; call <strip the PIE prefix>
            0x45, 0x33, 0xC0, 0x48, 0x8D, 0x54, 0x24, 0x30, 0x48, 0x8D, 0x4C, 0x24, 0x20, 0xE8, -1, -1, -1, -1,
            // 57: mov rcx,[rsp+0x30]; test rcx,rcx; je +5; call <free>
            0x48, 0x8B, 0x4C, 0x24, 0x30, 0x48, 0x85, 0xC9, 0x74, 0x05, 0xE8, -1, -1, -1, -1,
            // 72: lea rbx,[rip+<table>]   79: lea rdi,[rip+<table end>]
            0x48, 0x8D, 0x1D, -1, -1, -1, -1, 0x48, 0x8D, 0x3D, -1, -1, -1, -1,
            // 86: the compare loop: nop; cmp dword [rsp+0x28],0; lea rcx,[rip+<empty>]; mov rdx,[rbx]; cmovne rcx,[rsp+0x20];
            //     call <wcscmp>; test eax,eax; je +0xB; add rbx,0x38; cmp rbx,rdi; jne loop
            0x66, 0x66, 0x0F, 0x1F, 0x84, 0x00, 0x00, 0x00, 0x00, 0x00, 0x83, 0x7C, 0x24, 0x28, 0x00, 0x48, 0x8D, 0x0D, -1, -1, -1, -1,
            0x48, 0x8B, 0x13, 0x48, 0x0F, 0x45, 0x4C, 0x24, 0x20, 0xE8, -1, -1, -1, -1, 0x85, 0xC0, 0x74, 0x0B, 0x48, 0x83, 0xC3, 0x38, 0x48, 0x3B, 0xDF, 0x75, 0xD9,
        };
        constexpr size_t k_len = sizeof(k_pattern) / sizeof(k_pattern[0]);
        constexpr size_t k_outer_call = 10; // the E8 of the first call
        constexpr size_t k_lea_start = 72;  // lea rbx
        constexpr size_t k_lea_end = 79;    // lea rdi
        constexpr uint32_t k_max_rows = 64;

        inline bool matches_at(const uint8_t* p)
        {
            for (size_t i = 0; i < k_len; ++i)
                if (k_pattern[i] >= 0 && p[i] != static_cast<uint8_t>(k_pattern[i])) return false;
            return true;
        }
        inline int32_t rel32(const uint8_t* p)
        {
            int32_t v;
            std::memcpy(&v, p, 4);
            return v;
        }
    } // namespace scan_detail

    // Scans text (len bytes at virtual address text_rva) for the lookup. Exactly one match is a result; none or several
    // is "not ok" with the reason. Never reads outside [text, text + len).
    inline ScanResult scan(const uint8_t* text, size_t len, uint64_t text_rva)
    {
        using namespace scan_detail;
        ScanResult r;
        if (!text || len < k_len)
        {
            r.why = "no code to scan";
            return r;
        }
        size_t first = 0;
        for (size_t i = 0; i + k_len <= len; ++i)
        {
            if (text[i] != 0x48 || text[i + 1] != 0x89 || !matches_at(text + i)) continue;
            if (r.matches++ == 0) first = i;
        }
        if (r.matches == 0)
        {
            r.why = "the lookup's code was not found (the game's code changed)";
            return r;
        }
        if (r.matches > 1)
        {
            r.why = "the lookup's code matched more than once";
            return r;
        }
        const uint8_t* p = text + first;
        const uint64_t fn = text_rva + first;
        const uint64_t outer = fn + k_outer_call + 5 + static_cast<int64_t>(rel32(p + k_outer_call + 1));
        const uint64_t start = fn + k_lea_start + 7 + static_cast<int64_t>(rel32(p + k_lea_start + 3));
        const uint64_t end = fn + k_lea_end + 7 + static_cast<int64_t>(rel32(p + k_lea_end + 3));
        if (end <= start || (end - start) % k_row_size != 0 || (end - start) / k_row_size > k_max_rows)
        {
            r.why = "the table's bounds are not a whole number of 0x38-byte rows (1.." + std::to_string(k_max_rows) + ")";
            return r;
        }
        if (outer < text_rva || outer >= text_rva + len)
        {
            r.why = "the outermost-object helper is outside the code section";
            return r;
        }
        r.ok = true;
        r.fn_rva = fn;
        r.outer_rva = outer;
        r.table_rva = start;
        r.table_end_rva = end;
        r.rows = static_cast<uint32_t>((end - start) / k_row_size);
        return r;
    }
} // namespace core_native::minimap
