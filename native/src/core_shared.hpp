// What core's natives share (dllmain.cpp, objectives.cpp, and the test-only DLL in test/SkelNative): logging, the
// game-thread rule, argument checks, the guard every Lua-facing function runs in, and the live-object proof
// (GUObjectArray scan and slot state under SEH). Definitions in core_shared.cpp; nothing here spells core's name.
#pragma once

#include <atomic>
#include <cstdint>
#include <format>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>

#include <DynamicOutput/DynamicOutput.hpp>
#include <Helpers/String.hpp>
#include <LuaMadeSimple/LuaMadeSimple.hpp>
#include <LuaType/LuaUObject.hpp>
#include <Unreal/FWeakObjectPtr.hpp>
#include <Unreal/Hooks/Hooks.hpp>
#include <Unreal/UObject.hpp>

#include "weakserial.hpp"

namespace core_native
{
    using Lua = RC::LuaMadeSimple::Lua;

    // The tag in front of every log line: "[<tag>] native: ...". CORE_NAME unless a DLL sets another one.
    extern std::string g_log_tag;

    template <typename... Args>
    void logf(std::format_string<Args...> fmt, Args&&... args)
    {
        try
        {
            auto line = std::format(fmt, std::forward<Args>(args)...);
            RC::Output::send<RC::LogLevel::Normal>(STR("[{}] native: {}\n"), RC::ensure_str(g_log_tag), RC::ensure_str(line));
        }
        catch (...)
        {
            // Logging must never take the caller down; there is nowhere left to report this.
        }
    }

    // A problem with what the caller passed (or did). Its text is the whole Lua error message.
    struct ArgError : std::runtime_error
    {
        using std::runtime_error::runtime_error;
    };

    // ------------------------------------------------------------------ the game thread
    // The game thread is the one that runs engine ticks. Before the first tick (every main.lua) it is unknown and
    // UObject calls are allowed: all Lua mods load one after another on one thread then.
    extern std::atomic<bool> g_game_thread_known;
    extern std::thread::id g_game_thread;
    // Engine tick pre-callback (registered once): records the game thread. Catches everything.
    void engine_tick_pre(RC::Unreal::Hook::TCallbackIterationData<void>&, RC::Unreal::UEngine*, float, bool);
    // Throws "<fn> refused: called off the game thread" off the game thread (once it is known).
    void require_game_thread(const std::string& fn);

    // ------------------------------------------------------------------ arguments
    // Argument 1 by its Lua type ("an integer", "a float", "nil", "a boolean", "a string", "a table", ...).
    auto describe_first_arg(const Lua& lua) -> std::string;
    // Exactly want arguments, else "<fn>: expected <want> argument(s)<what>, got <n>".
    void require_args(const Lua& lua, const std::string& fn, int32_t want, const char* what);

    // ------------------------------------------------------------------ SEH last-resort guards and the live-object proof
    // Functions with __try may not hold C++ objects that need unwinding, so these take and return plain values only.
    int seh_filter(unsigned long code);

    struct ScanResult
    {
        int32_t index;   // slot index when found
        int32_t scanned; // slots compared
        unsigned long fault;
    };
    // Finds once how to read FUObjectItem::Object quickly (logs the layout); call before scan_object_array.
    void probe_object_array();
    // 1 = found, 0 = not in the array, -1 = SEH fault (fault code set). Compares pointers only: never reads *target.
    int scan_object_array(const void* target, ScanResult* out);
    // Slot state after a successful scan: 1 = live, 0 = slot no longer holds target or is Garbage/Unreachable (UE 5.6's
    // flags, weakserial::slot_live; not UE4SS's IsPendingKill, which reads UE 5.6's RefCounted bit), -1 = SEH fault.
    int slot_state(int32_t index, const void* target, unsigned long* fault);

    // ------------------------------------------------------------------ weak pointers (core story 63)
    // Never UE4SS's own serial allocator (FUObjectArray's): it copies the engine's soft path with UE4SS's own types and
    // over-reads UE 5.6's UTF-8 sub-path (weakserial.hpp). Every weak pointer core builds goes through make_weak.

    // The slot's serial number (UE4SS's FUObjectItem accessor), under SEH. 1 = the slot holds target (serial set),
    // 0 = it doesn't, -1 = SEH fault.
    int slot_serial_raw(int32_t index, const void* target, int32_t* serial, unsigned long* fault);
    // The slot's internal flags (only weakserial::k_read_mask's bits), under SEH. 1/0/-1 as slot_serial_raw.
    int slot_flags_raw(int32_t index, const void* target, int32_t* flags, unsigned long* fault);
    // Lets the engine allocate target's serial number: KismetSystemLibrary:Conv_ObjectToSoftObjectReference run through
    // ProcessEvent on core's own zeroed parameter block, whose return value the engine's property then destroys. Game
    // thread. 1 = ran, 0 = the engine path is unavailable (logged once per kind), -1 = SEH fault (fault set).
    int engine_allocate_serial(RC::Unreal::UObject* target, unsigned long* fault);
    // A weak pointer to the object in slot index, which the caller proved holds target (a GUObjectArray scan, or the
    // object's own index checked against its slot). Fills *out only when weakserial::ok(result). Game thread.
    weakserial::Status make_weak(int32_t index, const void* target, RC::Unreal::FWeakObjectPtr* out, unsigned long* fault);
    // The same for an object pointer the caller holds and knows to be an object (a StaticFindObject hit): its
    // InternalIndex is read under SEH and checked against its slot first (slot_changed when it doesn't match).
    weakserial::Status make_weak_for(RC::Unreal::UObject* obj, RC::Unreal::FWeakObjectPtr* out, unsigned long* fault);
    // The weak pointer's object, or nullptr (weakserial::resolve with UE 5.6's flags). No SEH of its own: call it inside
    // a __try frame (weak_get does). Reads only GUObjectArray, never the object.
    RC::Unreal::UObject* weak_resolve_raw(int32_t index, int32_t serial);

    // Flags of a proven-live object (bits of ObjectFlagBits), read under SEH. 1 = read, 0 = the slot no longer holds
    // target, -1 = SEH fault.
    enum ObjectFlagBits : uint32_t
    {
        OF_ClassDefaultObject = 1u << 0, // RF_ClassDefaultObject
        OF_Archetype = 1u << 1,          // RF_ArchetypeObject
        OF_Garbage = 1u << 2,            // UE5: EInternalObjectFlags::Garbage (1 << 21) or RF_MirroredGarbage (0x40000000)
    };
    // UE5's EInternalObjectFlags::Garbage, which UE4SS's UE4-era enum doesn't name.
    constexpr int32_t k_internal_garbage = 1 << 21;
    int object_flags(int32_t index, const void* target, uint32_t* bits, unsigned long* fault);

    // Resolves a weak pointer under SEH with core's own index + serial + UE 5.6 flags check (weak_resolve_raw; not UE4SS's
    // FWeakObjectPtr::Get, which treats RefCounted as pending kill and Garbage as live). Reads only GUObjectArray (by the
    // stored index), never the object. nullptr when the object is gone, destroyed or its slot was reused, or on a fault
    // (*fault set).
    RC::Unreal::UObject* weak_get(const RC::Unreal::FWeakObjectPtr* weak, unsigned long* fault);

    // Faults caught at a native boundary (a C++ exception in guarded(), an SEH fault in log_fault()), one per fault, for
    // the debug stats (core story 65). Counts only; never reset.
    extern std::atomic<uint64_t> g_native_faults;

    // One log line per fault (the first 16; then every 256th), so a fault is never silent and never floods the log.
    void log_fault(const std::string& fn, const char* what, unsigned long code, uint64_t detail);

    // ------------------------------------------------------------------ the guard every Lua-facing function uses
    // What a body hands back; guarded() pushes it onto the Lua stack after leaving the try block.
    struct Result
    {
        enum class Kind { None, Integer, Object, Nil, Strings, String, Bool, NilText, Texts, TrueTextInts, TrueTextIntsText, TwoIntegers } kind = Kind::None;
        int64_t integer{};
        int64_t integer2{}; // Kind::TrueTextInts: true, text, integer, integer2 (core story 50)
                            // Kind::TrueTextIntsText: the same, then s1 (a static string; core story 58)
        bool boolean{}; // Kind::Bool
        RC::Unreal::UObject* object{};
        const char* s1{};
        const char* s2{};
        std::string text; // Kind::String; Kind::NilText: nil, then this text (a "nil, reason" answer)
        std::vector<std::string> texts; // Kind::Texts: several strings, in order
    };

    // Runs body. An ArgError becomes the Lua error "<its text>"; any other C++ exception becomes "<fn>: internal
    // error ..." and is logged. Lua is only touched (results pushed, errors raised) outside the try block, so a Lua
    // error never meets our catch clauses.
    template <typename Body>
    int guarded(const Lua& lua, const std::string& fn, Body&& body)
    {
        Result r{};
        std::string error;
        try
        {
            r = body();
        }
        catch (const ArgError& e)
        {
            error = e.what();
        }
        catch (const std::exception& e)
        {
            ++g_native_faults;
            error = std::format("{}: internal error: {}", fn, e.what());
            logf("ERROR {}", error);
        }
        catch (...)
        {
            ++g_native_faults;
            error = std::format("{}: internal error (unknown C++ exception)", fn);
            logf("ERROR {}", error);
        }
        if (!error.empty())
        {
            lua.throw_error(error); // raises the Lua error; does not return
            return 0;
        }
        switch (r.kind)
        {
        case Result::Kind::Integer:
            lua.set_integer(r.integer);
            return 1;
        case Result::Kind::Object:
            // auto_construct_object(nullptr) pushes an invalid wrapper, not nil; only live objects get here.
            RC::LuaType::auto_construct_object(lua, r.object);
            return 1;
        case Result::Kind::Nil:
            lua.set_nil();
            return 1;
        case Result::Kind::Strings:
            lua.set_string(r.s1);
            lua.set_string(r.s2);
            return 2;
        case Result::Kind::String:
            lua.set_string(std::string_view{r.text});
            return 1;
        case Result::Kind::Bool:
            lua.set_bool(r.boolean);
            return 1;
        case Result::Kind::NilText:
            lua.set_nil();
            lua.set_string(std::string_view{r.text});
            return 2;
        case Result::Kind::TrueTextInts:
            lua.set_bool(true);
            lua.set_string(std::string_view{r.text});
            lua.set_integer(r.integer);
            lua.set_integer(r.integer2);
            return 4;
        case Result::Kind::TrueTextIntsText:
            lua.set_bool(true);
            lua.set_string(std::string_view{r.text});
            lua.set_integer(r.integer);
            lua.set_integer(r.integer2);
            lua.set_string(r.s1 ? r.s1 : "");
            return 5;
        case Result::Kind::TwoIntegers:
            lua.set_integer(r.integer);
            lua.set_integer(r.integer2);
            return 2;
        case Result::Kind::Texts:
            for (const auto& t : r.texts) lua.set_string(std::string_view{t});
            return static_cast<int>(r.texts.size());
        default:
            return 0;
        }
    }
} // namespace core_native
