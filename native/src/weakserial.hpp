// The decision logic of core's weak pointers (core story 63), engine-free so it is unit-tested by <Core>WeakSerialTest.exe
// (weakserial_cli.cpp, native/test/weakserial.tests.ps1). core_shared.cpp supplies the engine readers.
//
// Why it exists: UE4SS's own serial allocator (FUObjectArray's) gives an object without a serial number one by calling the
// engine's KismetSystemLibrary:Conv_ObjectToSoftObjectReference and copying the returned soft pointer with UE4SS's own
// types. On UE 5.6 FSoftObjectPath::SubPathString is an FUtf8String, which UE4SS copies as UTF-16: it reads twice the
// buffer and crashes when that runs past a page edge (the Nucleus_Ref crash, UI design system story 5). Core never
// calls it: acquire_serial() reads the slot's own serial and, only when it is 0, lets the engine allocate one (core's
// own ProcessEvent of the same UFunction, whose return value the engine itself destroys), then reads the slot again.
//
// Liveness: UE4SS's FUObjectItem::IsPendingKill tests bit 29, which UE 5.6 calls RefCounted (ObjectMacros.h,
// EInternalObjectFlags); destruction is Garbage (bit 21). slot_live() uses UE 5.6's real flags.
#pragma once

#include <cstdint>

namespace core_native::weakserial
{
    // UE 5.6 EInternalObjectFlags (Engine/Source/Runtime/CoreUObject/Public/UObject/ObjectMacros.h).
    constexpr int32_t k_garbage = 1 << 21;     // Garbage: destroyed from a logical point of view (K2_DestroyActor, MarkAsGarbage)
    constexpr int32_t k_unreachable = 1 << 28; // Unreachable: found unreachable by GC, about to be freed
    constexpr int32_t k_refcounted = 1 << 29;  // RefCounted: has ref-counts; UE4SS's enum calls this bit PendingKill
    // The flags core reads from a slot (the others don't decide anything here).
    constexpr int32_t k_read_mask = k_garbage | k_unreachable | k_refcounted;

    // A slot's object is live unless it is garbage or unreachable. RefCounted (bit 29) alone is a live object.
    constexpr bool slot_live(int32_t flags) { return (flags & (k_garbage | k_unreachable)) == 0; }

    enum class Status
    {
        existing,       // the slot already had a serial number; no engine call
        allocated,      // the engine allocated one (one ProcessEvent), read back from the slot
        still_zero,     // the engine call ran but the slot's serial is still 0
        slot_changed,   // the slot no longer holds the target (before or after the engine call)
        fault,          // an SEH fault reading the slot or running the engine call
        engine_missing, // the engine's path (function, its class default object, its parameters) is unavailable
    };

    constexpr bool ok(Status s) { return s == Status::existing || s == Status::allocated; }

    constexpr const char* name(Status s)
    {
        switch (s)
        {
        case Status::existing: return "existing";
        case Status::allocated: return "allocated";
        case Status::still_zero: return "still_zero";
        case Status::slot_changed: return "slot_changed";
        case Status::fault: return "fault";
        case Status::engine_missing: return "engine_missing";
        }
        return "?";
    }

    struct Outcome
    {
        int32_t serial{};       // non-zero exactly when ok(status)
        Status status{Status::fault};
        unsigned long fault{};  // the SEH code when status == fault
    };

    // read_slot(int32_t* serial, unsigned long* fault) -> int: 1 = the slot still holds the target (serial set),
    //   0 = it doesn't, -1 = SEH fault (fault set).
    // allocate(unsigned long* fault) -> int: 1 = the engine call ran, 0 = the engine path is unavailable,
    //   -1 = SEH fault (fault set).
    // allocate runs at most once, and only when the first read finds the target with serial 0.
    template <typename ReadSlot, typename Allocate>
    Outcome acquire_serial(ReadSlot&& read_slot, Allocate&& allocate)
    {
        int32_t serial = 0;
        unsigned long fault = 0;
        int r = read_slot(&serial, &fault);
        if (r < 0) return {0, Status::fault, fault};
        if (r == 0) return {0, Status::slot_changed, 0};
        if (serial != 0) return {serial, Status::existing, 0};

        fault = 0;
        r = allocate(&fault);
        if (r < 0) return {0, Status::fault, fault};
        if (r == 0) return {0, Status::engine_missing, 0};

        serial = 0;
        fault = 0;
        r = read_slot(&serial, &fault);
        if (r < 0) return {0, Status::fault, fault};
        if (r == 0) return {0, Status::slot_changed, 0};
        if (serial == 0) return {0, Status::still_zero, 0};
        return {serial, Status::allocated, 0};
    }

    // What a weak pointer (index, serial) resolves to, given what its slot holds now. Mirrors the engine's
    // FWeakObjectPtr::Get() with UE 5.6's flags: serial 0 or a negative index is "no object"; the slot must exist, carry
    // the same serial and a live object.
    enum class Resolve
    {
        object,      // the live object
        null_handle, // serial 0 or index < 0
        no_slot,     // index beyond the array
        reused,      // the slot's serial differs (the object is gone, its slot reused or emptied)
        empty,       // same serial, no object
        dead,        // same serial, but Garbage or Unreachable
    };

    constexpr Resolve resolve(int32_t index, int32_t serial, bool slot_exists, int32_t slot_serial, bool has_object, int32_t slot_flags)
    {
        if (serial == 0 || index < 0) return Resolve::null_handle;
        if (!slot_exists) return Resolve::no_slot;
        if (slot_serial != serial) return Resolve::reused;
        if (!has_object) return Resolve::empty;
        if (!slot_live(slot_flags)) return Resolve::dead;
        return Resolve::object;
    }

    constexpr const char* name(Resolve r)
    {
        switch (r)
        {
        case Resolve::object: return "object";
        case Resolve::null_handle: return "null_handle";
        case Resolve::no_slot: return "no_slot";
        case Resolve::reused: return "reused";
        case Resolve::empty: return "empty";
        case Resolve::dead: return "dead";
        }
        return "?";
    }
} // namespace core_native::weakserial
