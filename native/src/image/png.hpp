// Images from files (core story 50, CAP-15): the strict PNG check and the canonical copy core's image element hands to
// the engine. Pure C++ and miniz (zlib inflate, CRC-32); no Windows, no UE4SS, so core's DLL and the console test exe
// (<Core>ImageTest.exe) share it.
//
// The check (every rule must hold, else a reason):
//   - the PNG signature; every chunk's length within the file; every chunk's CRC-32; chunk names of four ASCII letters;
//     at most 4096 chunks
//   - IHDR first, 13 bytes, once: width and height within minPx..maxPx (checked before anything is inflated), a valid
//     bit depth / colour type pair, compression 0, filter 0, interlace 0 or 1
//   - PLTE only where allowed (colour types 2, 3, 6), required for type 3, before IDAT, once, 1..256 entries (type 3: at
//     most 2^depth); tRNS before IDAT, once, with the length its colour type allows (type 3: after PLTE, 1..entries; types
//     4 and 6: refused)
//   - IDAT chunks consecutive; IEND empty, last, nothing after it; an unknown critical chunk refused
//   - the IDAT data inflated (streamed through a 32 KiB window, miniz tinfl, zlib header and Adler-32 checked) to exactly
//     the scanline bytes the size, bit depth, colour type and interlace give, every filter byte 0..4, nothing after the
//     zlib stream
// The canonical copy holds only the signature, IHDR, PLTE, tRNS (each as read), one IDAT (the checked zlib stream) and
// IEND: ancillary chunks (iCCP, zTXt, ...) never reach the engine's decoder.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>

namespace core_image
{
    struct PngBounds
    {
        uint32_t min_px = 64;
        uint32_t max_px = 512;
    };

    struct PngInfo
    {
        uint32_t width = 0, height = 0;
    };

    // true: data is a PNG within bounds; info set and canonical filled. false: reason set ("not a PNG", "damaged PNG:
    // <what>", "<w>x<h> pixels, outside <min> to <max>").
    bool check_png(const uint8_t* data, size_t size, const PngBounds& bounds, PngInfo& info, std::string& canonical, std::string& reason);
} // namespace core_image
