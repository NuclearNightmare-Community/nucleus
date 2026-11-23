// The strict PNG check and the canonical copy (png.hpp has the rules).
#include "png.hpp"

#include <algorithm>
#include <cstring>
#include <memory>
#include <vector>

#include "miniz.h"

namespace core_image
{
    namespace
    {
        constexpr uint8_t k_sig[8] = {0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A};
        constexpr size_t k_max_chunks = 4096;

        uint32_t be32(const uint8_t* p)
        {
            return (static_cast<uint32_t>(p[0]) << 24) | (static_cast<uint32_t>(p[1]) << 16) | (static_cast<uint32_t>(p[2]) << 8) | static_cast<uint32_t>(p[3]);
        }
        void put32(std::string& o, uint32_t v)
        {
            o.push_back(static_cast<char>((v >> 24) & 0xFF));
            o.push_back(static_cast<char>((v >> 16) & 0xFF));
            o.push_back(static_cast<char>((v >> 8) & 0xFF));
            o.push_back(static_cast<char>(v & 0xFF));
        }
        uint32_t crc_of(const uint8_t* p, size_t n, uint32_t crc = MZ_CRC32_INIT)
        {
            return static_cast<uint32_t>(mz_crc32(crc, p, n));
        }
        void put_chunk(std::string& o, const char* type, const uint8_t* data, size_t n)
        {
            put32(o, static_cast<uint32_t>(n));
            o.append(type, 4);
            if (n) o.append(reinterpret_cast<const char*>(data), n);
            uint32_t crc = crc_of(reinterpret_cast<const uint8_t*>(type), 4);
            if (n) crc = crc_of(data, n, crc);
            put32(o, crc);
        }
        bool letter(uint8_t c) { return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z'); }
        bool is(const uint8_t* t, const char* name) { return t[0] == name[0] && t[1] == name[1] && t[2] == name[2] && t[3] == name[3]; }
        std::string name_of(const uint8_t* t) { return std::string(reinterpret_cast<const char*>(t), 4); }

        bool fail(std::string& reason, std::string why)
        {
            reason = std::move(why);
            return false;
        }
        bool damaged(std::string& reason, const std::string& what) { return fail(reason, "damaged PNG: " + what); }

        // Channels for a colour type with a valid bit depth; 0: the pair is invalid.
        int channels(uint8_t colour, uint8_t depth)
        {
            switch (colour)
            {
            case 0: return (depth == 1 || depth == 2 || depth == 4 || depth == 8 || depth == 16) ? 1 : 0;
            case 2: return (depth == 8 || depth == 16) ? 3 : 0;
            case 3: return (depth == 1 || depth == 2 || depth == 4 || depth == 8) ? 1 : 0;
            case 4: return (depth == 8 || depth == 16) ? 2 : 0;
            case 6: return (depth == 8 || depth == 16) ? 4 : 0;
            default: return 0;
            }
        }

        // The scanlines the inflated data must hold: (bytes per row including the filter byte, rows) per pass.
        struct Segment
        {
            uint64_t row = 0, rows = 0;
        };
        uint64_t row_bytes(uint64_t width, uint64_t bits_per_pixel) { return (width * bits_per_pixel + 7) / 8; }

        std::vector<Segment> layout(uint32_t w, uint32_t h, uint64_t bpp, bool interlaced)
        {
            std::vector<Segment> segs;
            if (!interlaced)
            {
                segs.push_back({1 + row_bytes(w, bpp), h});
                return segs;
            }
            static const uint32_t x0[7] = {0, 4, 0, 2, 0, 1, 0}, y0[7] = {0, 0, 4, 0, 2, 0, 1};
            static const uint32_t dx[7] = {8, 8, 4, 4, 2, 2, 1}, dy[7] = {8, 8, 8, 4, 4, 2, 2};
            for (int p = 0; p < 7; ++p)
            {
                const uint64_t pw = w > x0[p] ? (static_cast<uint64_t>(w) - x0[p] + dx[p] - 1) / dx[p] : 0;
                const uint64_t ph = h > y0[p] ? (static_cast<uint64_t>(h) - y0[p] + dy[p] - 1) / dy[p] : 0;
                if (pw && ph) segs.push_back({1 + row_bytes(pw, bpp), ph});
            }
            return segs;
        }

        // Walks the inflated bytes against the layout: every row starts with a filter byte 0..4.
        struct Walker
        {
            const std::vector<Segment>& segs;
            size_t seg = 0;
            uint64_t row = 0, pos = 0, total = 0, expected = 0;
            bool bad_filter = false, too_much = false;

            explicit Walker(const std::vector<Segment>& s) : segs(s)
            {
                for (const auto& g : segs) expected += g.row * g.rows;
            }
            void feed(const uint8_t* p, size_t n)
            {
                while (n > 0 && !bad_filter && !too_much)
                {
                    if (seg >= segs.size())
                    {
                        too_much = true;
                        return;
                    }
                    const Segment& g = segs[seg];
                    if (pos == 0 && p[0] > 4)
                    {
                        bad_filter = true;
                        return;
                    }
                    const uint64_t take = std::min<uint64_t>(n, g.row - pos);
                    p += take;
                    n -= static_cast<size_t>(take);
                    total += take;
                    pos += take;
                    if (pos == g.row)
                    {
                        pos = 0;
                        if (++row == g.rows)
                        {
                            row = 0;
                            ++seg;
                        }
                    }
                }
            }
        };

        // Inflates the zlib stream through a 32 KiB window, feeding the walker. "" when it holds exactly the expected
        // bytes; else what is wrong.
        std::string inflate_check(const std::string& z, Walker& walk)
        {
            auto d = std::make_unique<tinfl_decompressor>();
            tinfl_init(d.get());
            std::vector<uint8_t> dict(TINFL_LZ_DICT_SIZE);
            const auto* in = reinterpret_cast<const uint8_t*>(z.data());
            size_t in_left = z.size();
            size_t ofs = 0;
            for (;;)
            {
                size_t in_bytes = in_left;
                size_t out_bytes = dict.size() - ofs;
                const tinfl_status st = tinfl_decompress(d.get(), in, &in_bytes, dict.data(), dict.data() + ofs, &out_bytes, TINFL_FLAG_PARSE_ZLIB_HEADER);
                in += in_bytes;
                in_left -= in_bytes;
                if (out_bytes)
                {
                    walk.feed(dict.data() + ofs, out_bytes);
                    if (walk.bad_filter) return "a scanline has a filter byte above 4";
                    if (walk.too_much) return "more image data than its size needs";
                }
                ofs = (ofs + out_bytes) & (dict.size() - 1);
                if (st == TINFL_STATUS_DONE) break;
                if (st == TINFL_STATUS_HAS_MORE_OUTPUT) continue;
                if (st == TINFL_STATUS_ADLER32_MISMATCH) return "bad zlib data (Adler-32 mismatch)";
                if (st == TINFL_STATUS_NEEDS_MORE_INPUT || st == TINFL_STATUS_FAILED_CANNOT_MAKE_PROGRESS) return "bad zlib data (the stream ends early)";
                return "bad zlib data";
            }
            if (in_left != 0) return "data after the zlib stream";
            if (walk.total != walk.expected) return "less image data than its size needs";
            return {};
        }
    } // namespace

    bool check_png(const uint8_t* p, size_t n, const PngBounds& bounds, PngInfo& info, std::string& canonical, std::string& reason)
    {
        canonical.clear();
        info = {};
        try
        {
            if (n < 8 || std::memcmp(p, k_sig, 8) != 0) return fail(reason, "not a PNG");
            size_t pos = 8, chunks = 0;
            bool ihdr = false, plte = false, trns = false, idat = false, iend = false, prev_idat = false;
            uint8_t depth = 0, colour = 0, interlace = 0;
            uint32_t w = 0, h = 0, entries = 0;
            const uint8_t* ihdr_p = nullptr;
            const uint8_t* plte_p = nullptr;
            size_t plte_n = 0;
            const uint8_t* trns_p = nullptr;
            size_t trns_n = 0;
            std::string z;
            while (pos < n)
            {
                if (n - pos < 12) return damaged(reason, "truncated (a chunk header past the end)");
                const uint32_t len = be32(p + pos);
                if (len > 0x7FFFFFFFu || len > n - pos - 12) return damaged(reason, "truncated (a chunk longer than the file)");
                const uint8_t* type = p + pos + 4;
                const uint8_t* data = type + 4;
                for (int i = 0; i < 4; ++i)
                    if (!letter(type[i])) return damaged(reason, "a chunk name that isn't four letters");
                if (++chunks > k_max_chunks) return damaged(reason, "more than 4096 chunks");
                const uint32_t want = be32(data + len);
                if (crc_of(type, 4 + static_cast<size_t>(len)) != want) return damaged(reason, "bad CRC in " + name_of(type));
                const bool is_idat = is(type, "IDAT");
                if (!ihdr && !is(type, "IHDR")) return damaged(reason, "IHDR is not the first chunk");
                if (is(type, "IHDR"))
                {
                    if (ihdr) return damaged(reason, "IHDR twice");
                    if (len != 13) return damaged(reason, "IHDR is not 13 bytes");
                    ihdr = true;
                    ihdr_p = data;
                    w = be32(data);
                    h = be32(data + 4);
                    depth = data[8];
                    colour = data[9];
                    interlace = data[12];
                    if (w == 0 || h == 0 || w > 0x7FFFFFFFu || h > 0x7FFFFFFFu) return damaged(reason, "a zero or out-of-range size in IHDR");
                    if (channels(colour, depth) == 0) return damaged(reason, "an invalid bit depth / colour type pair");
                    if (data[10] != 0) return damaged(reason, "an unknown compression method");
                    if (data[11] != 0) return damaged(reason, "an unknown filter method");
                    if (interlace > 1) return damaged(reason, "an unknown interlace method");
                    if (w < bounds.min_px || w > bounds.max_px || h < bounds.min_px || h > bounds.max_px)
                        return fail(reason, std::to_string(w) + "x" + std::to_string(h) + " pixels, outside " + std::to_string(bounds.min_px) + " to " +
                                                std::to_string(bounds.max_px));
                }
                else if (is(type, "PLTE"))
                {
                    if (plte) return damaged(reason, "PLTE twice");
                    if (idat) return damaged(reason, "PLTE after IDAT");
                    if (trns) return damaged(reason, "PLTE after tRNS");
                    if (colour == 0 || colour == 4) return damaged(reason, "PLTE in a grey image");
                    if (len == 0 || len % 3 != 0 || len / 3 > 256) return damaged(reason, "a PLTE length that isn't 1 to 256 entries");
                    entries = len / 3;
                    if (colour == 3 && entries > (1u << depth)) return damaged(reason, "more PLTE entries than the bit depth allows");
                    plte = true;
                    plte_p = data;
                    plte_n = len;
                }
                else if (is(type, "tRNS"))
                {
                    if (trns) return damaged(reason, "tRNS twice");
                    if (idat) return damaged(reason, "tRNS after IDAT");
                    if (colour == 4 || colour == 6) return damaged(reason, "tRNS in an image with alpha");
                    if (colour == 0 && len != 2) return damaged(reason, "a grey tRNS that isn't 2 bytes");
                    if (colour == 2 && len != 6) return damaged(reason, "a colour tRNS that isn't 6 bytes");
                    if (colour == 3 && (!plte || len == 0 || len > entries)) return damaged(reason, "a palette tRNS without PLTE or longer than it");
                    trns = true;
                    trns_p = data;
                    trns_n = len;
                }
                else if (is_idat)
                {
                    if (idat && !prev_idat) return damaged(reason, "IDAT chunks that aren't consecutive");
                    if (colour == 3 && !plte) return damaged(reason, "a palette image without PLTE");
                    idat = true;
                    z.append(reinterpret_cast<const char*>(data), len);
                }
                else if (is(type, "IEND"))
                {
                    if (len != 0) return damaged(reason, "IEND is not empty");
                    if (!idat) return damaged(reason, "no IDAT before IEND");
                    iend = true;
                    if (pos + 12 != n) return damaged(reason, "data after IEND");
                }
                else if ((type[0] & 0x20) == 0)
                {
                    return damaged(reason, "an unknown critical chunk " + name_of(type));
                }
                prev_idat = is_idat;
                pos += 12 + static_cast<size_t>(len);
                if (iend) break;
            }
            if (!ihdr) return damaged(reason, "no IHDR");
            if (!idat) return damaged(reason, "no IDAT");
            if (!iend) return damaged(reason, "no IEND");
            const auto segs = layout(w, h, static_cast<uint64_t>(channels(colour, depth)) * depth, interlace == 1);
            Walker walk{segs};
            if (const std::string why = inflate_check(z, walk); !why.empty()) return damaged(reason, why);
            std::string o;
            o.reserve(8 + 25 + plte_n + trns_n + z.size() + 40);
            o.append(reinterpret_cast<const char*>(k_sig), 8);
            put_chunk(o, "IHDR", ihdr_p, 13);
            if (plte) put_chunk(o, "PLTE", plte_p, plte_n);
            if (trns) put_chunk(o, "tRNS", trns_p, trns_n);
            put_chunk(o, "IDAT", reinterpret_cast<const uint8_t*>(z.data()), z.size());
            put_chunk(o, "IEND", nullptr, 0);
            canonical = std::move(o);
            info.width = w;
            info.height = h;
            return true;
        }
        catch (const std::bad_alloc&)
        {
            canonical.clear();
            return fail(reason, "not enough memory to check it");
        }
    }
} // namespace core_image
