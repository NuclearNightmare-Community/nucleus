// <Core>WeakSerialTest.exe (core story 63; native/test/weakserial.tests.ps1, never packaged): weakserial.hpp, the decision
// logic of core's weak pointers, from a command line, with scripted slot readers instead of the engine.
//   acquire <read1> [<alloc> [<read2>]]
//       read1, read2: live:<serial> (the slot holds the target, with that serial), gone (it doesn't), fault (SEH fault 0xC0000005)
//       alloc: ok (the engine call ran), missing (the engine path is unavailable), fault
//       -> "<status> serial=<n> reads=<n> allocs=<n> fault=0x<code>"; a reader the logic calls without a script entry
//          is a usage error (the logic read more than the matrix allows)
//   live <flags>
//       flags in hex (0x...) or decimal -> "live" or "dead" (weakserial::slot_live, UE 5.6's EInternalObjectFlags)
//   resolve <index> <serial> <slot: none | <slot serial>> <object: yes|no> <flags>
//       -> the weakserial::Resolve name
// Exit 0 when the arguments were usable, 2 otherwise ("usage: <why>").
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>

#include "weakserial.hpp"

namespace
{
    using namespace core_native::weakserial;

    int usage(const char* why)
    {
        std::printf("usage: %s\n", why);
        return 2;
    }

    bool integer(const std::string& s, long long& v)
    {
        if (s.empty()) return false;
        char* end = nullptr;
        const bool hex = s.size() > 2 && s[0] == '0' && (s[1] == 'x' || s[1] == 'X');
        v = std::strtoll(s.c_str(), &end, hex ? 16 : 10);
        return end && *end == '\0';
    }

    struct Read
    {
        int result{};
        int32_t serial{};
        bool valid{};
    };

    Read parse_read(const std::string& s)
    {
        if (s == "gone") return {0, 0, true};
        if (s == "fault") return {-1, 0, true};
        if (s.rfind("live:", 0) == 0)
        {
            long long v{};
            if (!integer(s.substr(5), v) || v < INT32_MIN || v > INT32_MAX) return {};
            return {1, static_cast<int32_t>(v), true};
        }
        return {};
    }
} // namespace

int main(int argc, char** argv)
{
    if (argc < 2) return usage("acquire <read1> [<alloc> [<read2>]] | live <flags> | resolve <index> <serial> <slot> <object> <flags>");
    const std::string cmd = argv[1];
    if (cmd == "acquire")
    {
        if (argc < 3 || argc > 5) return usage("acquire takes 1 to 3 script entries");
        Read reads[2]{};
        int nreads = 0;
        int alloc = 2; // 2 = no script entry
        reads[nreads] = parse_read(argv[2]);
        if (!reads[nreads++].valid) return usage("read: live:<serial> | gone | fault");
        if (argc >= 4)
        {
            const std::string a = argv[3];
            if (a == "ok") alloc = 1;
            else if (a == "missing") alloc = 0;
            else if (a == "fault") alloc = -1;
            else return usage("alloc: ok | missing | fault");
        }
        if (argc == 5)
        {
            reads[nreads] = parse_read(argv[4]);
            if (!reads[nreads++].valid) return usage("read: live:<serial> | gone | fault");
        }
        int reads_done = 0, allocs_done = 0;
        bool overrun = false;
        const auto out = acquire_serial(
            [&](int32_t* serial, unsigned long* fault) {
                if (reads_done >= nreads)
                {
                    overrun = true;
                    return -1;
                }
                const Read& r = reads[reads_done++];
                if (r.result < 0) *fault = 0xC0000005;
                if (r.result > 0) *serial = r.serial;
                return r.result;
            },
            [&](unsigned long* fault) {
                ++allocs_done;
                if (alloc == 2)
                {
                    overrun = true;
                    return -1;
                }
                if (alloc < 0) *fault = 0xC0000005;
                return alloc;
            });
        if (overrun) return usage("the logic called a reader the script has no entry for");
        std::printf("%s serial=%d reads=%d allocs=%d fault=0x%08lX\n", name(out.status), out.serial, reads_done, allocs_done, out.fault);
        return 0;
    }
    if (cmd == "live")
    {
        long long v{};
        if (argc != 3 || !integer(argv[2], v) || v < 0 || v > 0xFFFFFFFFLL) return usage("live <flags, 0..0xFFFFFFFF>");
        std::printf("%s\n", slot_live(static_cast<int32_t>(static_cast<uint32_t>(v))) ? "live" : "dead");
        return 0;
    }
    if (cmd == "resolve")
    {
        long long index{}, serial{}, flags{};
        if (argc != 7 || !integer(argv[2], index) || !integer(argv[3], serial) || !integer(argv[6], flags)) return usage("resolve <index> <serial> <slot> <object> <flags>");
        const std::string slot = argv[4], object = argv[5];
        long long slot_serial = 0;
        const bool exists = slot != "none";
        if (exists && !integer(slot, slot_serial)) return usage("slot: none | <slot serial>");
        if (object != "yes" && object != "no") return usage("object: yes | no");
        const auto r = resolve(static_cast<int32_t>(index), static_cast<int32_t>(serial), exists, static_cast<int32_t>(slot_serial), object == "yes",
                               static_cast<int32_t>(static_cast<uint32_t>(flags)));
        std::printf("%s\n", name(r));
        return 0;
    }
    return usage("unknown command (acquire, live, resolve)");
}
