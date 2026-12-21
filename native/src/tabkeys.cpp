// Core story 55: the game-screen tab keys (tabkeys.hpp has the contract).
#include "tabkeys.hpp"

#include <excpt.h>

#include <atomic>
#include <cstdint>
#include <cstring>
#include <format>
#include <mutex>

#include <Unreal/CoreUObject/UObject/Class.hpp>
#include <Unreal/FWeakObjectPtr.hpp>
#include <Unreal/NameTypes.hpp>
#include <Unreal/UObjectGlobals.hpp>

#include "core_config.hpp"
#include "intercept.hpp" // handle_weak: the weak-handle table lives in dllmain.cpp

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <Windows.h>

using namespace RC;
using namespace RC::Unreal;

namespace core_native::tabkeys
{
    const std::string g_fn_arm = std::string{CORE_NAME} + "_TabKeysArm";
    const std::string g_fn_count = std::string{CORE_NAME} + "_TabKeysCount";

    namespace
    {
        // UE 5.6 layouts (tabkeys.hpp): UCommonInputSubsystem::CommonInputPreprocessor; IInputProcessor's vtable
        // (MSVC, declaration order: 0 the deleting destructor, 1 Tick, 2 HandleKeyDownEvent, ..., 11 GetDebugName);
        // FKeyEvent::Key's FName at 40 (FInputEvent: vptr 8, FModifierKeysState 2, bIsRepeat at 10, UserIndex 12,
        // FInputDeviceId 16, EventPath 24, EventTimestamp 32) and bIsRepeat at 10.
        constexpr size_t k_member = 0x48;
        constexpr int k_slot_keydown = 2;
        constexpr int k_slot_debugname = 11;
        constexpr int k_slots = 12;
        // Slots past IInputProcessor's 12 copied as they are (no check, never called by core): UE 5.6's
        // FCommonInputPreprocessor declares no virtual of its own, but a game subclass (MakeInputProcessor is virtual)
        // could: up to 20 such slots still reach the game's code (a subclass with more would call past core's table).
        // A read that faults ends the copy.
        constexpr int k_extra = 20;
        constexpr size_t k_key_name = 40;
        constexpr size_t k_repeat = 10;
        constexpr size_t k_modifiers = 8; // FModifierKeysState: bit 0 left Shift, 1 right Shift, 2 left Control, 3 right Control
        constexpr uint16_t k_shift_bits = 0x3, k_ctrl_bits = 0xC;
        const wchar_t* const k_debug_name = L"CommonInput";

        using KeyDownFn = bool (*)(void*, void*, const void*);
        using DebugNameFn = const wchar_t* (*)(const void*);

        std::mutex g_mutex;                   // arm and disarm (game thread and the unloading thread)
        void* g_obj = nullptr;                // the patched preprocessor object
        void** g_orig_vt = nullptr;           // its own vtable
        void* g_table[k_slots + k_extra + 1]{}; // [0] the RTTI locator (vt[-1]), [1..] the copied slots
        std::atomic<KeyDownFn> g_orig_keydown{nullptr};
        std::atomic<bool> g_armed{false};
        std::atomic<bool> g_warned_disarm{false};
        std::atomic<uint64_t> g_prev{0}, g_next{0}, g_keys_seen{0};
        std::atomic<uint64_t> g_y{0}, g_x{0}; // core story 59: Y / Gamepad_FaceButton_Top, X / Gamepad_FaceButton_Left
        std::atomic<uint64_t> g_back{0};      // UI design system story 3: Escape / Gamepad_FaceButton_Right
        // UI design system story 38 (one keyboard map): Delete (Shift up), Delete with Shift, F with Control, F2, F1
        std::atomic<uint64_t> g_del{0}, g_shift_del{0}, g_ctrl_f{0}, g_f2{0}, g_f1{0};
        // FName (ComparisonIndex | Number << 32) of Q, Gamepad_LeftShoulder, E, Gamepad_RightShoulder, (core story 59) Y,
        // Gamepad_FaceButton_Top, X, Gamepad_FaceButton_Left, and (UI design system story 3) Escape,
        // Gamepad_FaceButton_Right; 0 = unknown.
        // Story 32: [10] Delete, [11] F, [12] F2, [13] F1. The keyboard's X and Y are no action keys any more: slots 4 and 6
        // stay 0 (never equal to a key's name), so only the pad's Y and X count there.
        constexpr int k_names = 14;
        std::atomic<uint64_t> g_name[k_names]{};

        // ---------------------------------------------------------------- SEH-guarded raw reads (plain values only)
        int read_u64(const void* at, uint64_t* out, unsigned long* fault)
        {
            __try
            {
                *out = *static_cast<const volatile uint64_t*>(at);
                return 1;
            }
            __except (seh_filter(*fault = GetExceptionCode()))
            {
                return -1;
            }
        }

        // Calls GetDebugName through slot k_slot_debugname and compares it with "CommonInput". 1 = it is, 0 = it isn't,
        // -1 = a fault.
        int debug_name_is(const void* obj, void* fn, unsigned long* fault)
        {
            __try
            {
                const wchar_t* name = reinterpret_cast<DebugNameFn>(fn)(obj);
                if (!name) return 0;
                for (size_t i = 0;; ++i)
                {
                    if (name[i] != k_debug_name[i]) return 0;
                    if (name[i] == 0) return 1;
                    if (i > 32) return 0;
                }
            }
            __except (seh_filter(*fault = GetExceptionCode()))
            {
                return -1;
            }
        }

        // Writes the object's vtable pointer when it still holds expect. 1 = written, 0 = it held something else, -1 = fault.
        int swap_vptr(void* obj, void* expect, void* want, unsigned long* fault)
        {
            __try
            {
                auto* slot = static_cast<void* volatile*>(obj);
                if (*slot != expect) return 0;
                *slot = want;
                return 1;
            }
            __except (seh_filter(*fault = GetExceptionCode()))
            {
                return -1;
            }
        }

        // Counts a key event (no C++ object here: __try).
        void count_key(const void* ev)
        {
            __try
            {
                const auto* p = static_cast<const unsigned char*>(ev);
                if (p[k_repeat] != 0) return; // a held key's repeats are not presses
                const uint64_t name = *reinterpret_cast<const uint64_t*>(p + k_key_name);
                g_keys_seen.fetch_add(1, std::memory_order_relaxed);
                if (name == 0) return;
                if (name == g_name[0].load(std::memory_order_relaxed) || name == g_name[1].load(std::memory_order_relaxed))
                    g_prev.fetch_add(1, std::memory_order_relaxed);
                else if (name == g_name[2].load(std::memory_order_relaxed) || name == g_name[3].load(std::memory_order_relaxed))
                    g_next.fetch_add(1, std::memory_order_relaxed);
                else if (name == g_name[4].load(std::memory_order_relaxed) || name == g_name[5].load(std::memory_order_relaxed))
                    g_y.fetch_add(1, std::memory_order_relaxed);
                else if (name == g_name[6].load(std::memory_order_relaxed) || name == g_name[7].load(std::memory_order_relaxed))
                    g_x.fetch_add(1, std::memory_order_relaxed);
                else if (name == g_name[8].load(std::memory_order_relaxed) || name == g_name[9].load(std::memory_order_relaxed))
                    g_back.fetch_add(1, std::memory_order_relaxed);
                else if (name == g_name[10].load(std::memory_order_relaxed) || name == g_name[11].load(std::memory_order_relaxed)
                         || name == g_name[12].load(std::memory_order_relaxed) || name == g_name[13].load(std::memory_order_relaxed))
                {
                    const uint16_t mods = *reinterpret_cast<const uint16_t*>(p + k_modifiers);
                    const bool shift = (mods & k_shift_bits) != 0, ctrl = (mods & k_ctrl_bits) != 0;
                    if (name == g_name[10].load(std::memory_order_relaxed)) (shift ? g_shift_del : g_del).fetch_add(1, std::memory_order_relaxed);
                    else if (name == g_name[11].load(std::memory_order_relaxed)) { if (ctrl) g_ctrl_f.fetch_add(1, std::memory_order_relaxed); }
                    else if (name == g_name[12].load(std::memory_order_relaxed)) g_f2.fetch_add(1, std::memory_order_relaxed);
                    else g_f1.fetch_add(1, std::memory_order_relaxed);
                }
            }
            __except (seh_filter(GetExceptionCode()))
            {
                // A malformed event: not counted. The original still runs below.
            }
        }

        // The preprocessor's HandleKeyDownEvent while armed: count, then the original's answer unchanged. Never throws
        // (count_key is SEH-guarded and touches only atomics; the original is the engine's own code).
        bool hk_keydown(void* self, void* app, const void* ev)
        {
            count_key(ev);
            const KeyDownFn f = g_orig_keydown.load(std::memory_order_acquire);
            return f ? f(self, app, ev) : false;
        }

        auto image_range() -> std::pair<uintptr_t, uintptr_t>
        {
            const auto base = reinterpret_cast<uintptr_t>(GetModuleHandleW(nullptr));
            if (!base) return {0, 0};
            const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
            const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS*>(base + dos->e_lfanew);
            return {base, base + nt->OptionalHeader.SizeOfImage};
        }

        auto name_key(const CharType* s) -> uint64_t
        {
            FName n(s, FNAME_Find);
            if (n.IsNone()) return 0;
            return static_cast<uint64_t>(n.GetComparisonIndex().ToUnstableInt()) | (static_cast<uint64_t>(static_cast<uint32_t>(n.GetNumber())) << 32);
        }

        constexpr int64_t k_max_handle = (int64_t{1} << 53) - 1;

        auto nil_text(std::string text) -> Result
        {
            Result r;
            r.kind = Result::Kind::NilText;
            r.text = std::move(text);
            return r;
        }
    } // namespace

    int l_arm(const Lua& lua)
    {
        return guarded(lua, g_fn_arm, [&]() -> Result {
            require_game_thread(g_fn_arm);
            require_args(lua, g_fn_arm, 1, " (handle)");
            if (!lua.is_integer(1)) throw ArgError(std::format("{}: argument 1 (handle) must be an integer, got {}", g_fn_arm, describe_first_arg(lua)));
            const int64_t handle = lua.get_integer(1);
            if (handle < 1 || handle > k_max_handle) throw ArgError(std::format("{}: handle {} is out of range (1..{})", g_fn_arm, handle, k_max_handle));
            FWeakObjectPtr weak{};
            if (!handle_weak(handle, &weak)) throw ArgError(std::format("{}: handle {} is not a live object (unknown or freed)", g_fn_arm, handle));
            unsigned long fault{};
            UObject* sub = weak_get(&weak, &fault);
            if (fault)
            {
                log_fault(g_fn_arm, "resolving the handle", fault, static_cast<uint64_t>(handle));
                throw ArgError(std::format("{}: internal fault while resolving handle {} (logged)", g_fn_arm, handle));
            }
            if (!sub) throw ArgError(std::format("{}: handle {} is not a live object (gone)", g_fn_arm, handle));
            auto* cls = UObjectGlobals::StaticFindObject<UClass*>(nullptr, nullptr, STR("/Script/CommonInput.CommonInputSubsystem"));
            if (!cls) return nil_text("CommonInputSubsystem is not loaded");
            if (!sub->IsA(cls)) return nil_text("not a CommonInputSubsystem");

            std::lock_guard guard{g_mutex};
            // The member: the preprocessor object.
            uint64_t raw{};
            if (read_u64(reinterpret_cast<const unsigned char*>(sub) + k_member, &raw, &fault) < 0)
            {
                log_fault(g_fn_arm, "reading CommonInputPreprocessor", fault, 0);
                return nil_text("reading the preprocessor faulted (logged)");
            }
            void* obj = reinterpret_cast<void*>(raw);
            if (!obj || raw % 8 != 0 || raw < 0x10000 || raw > 0x7FFFFFFFFFFF) return nil_text("no preprocessor at the expected member");
            if (g_armed.load() && obj == g_obj)
            {
                uint64_t cur{};
                if (read_u64(obj, &cur, &fault) == 1 && reinterpret_cast<void*>(cur) == static_cast<void*>(&g_table[1]))
                {
                    Result r;
                    r.kind = Result::Kind::String;
                    r.text = "already";
                    return r;
                }
            }
            uint64_t vt{};
            if (read_u64(obj, &vt, &fault) < 0)
            {
                log_fault(g_fn_arm, "reading the preprocessor's vtable", fault, raw);
                return nil_text("reading the preprocessor's vtable faulted (logged)");
            }
            const auto [lo, hi] = image_range();
            if (vt < lo || vt >= hi) return nil_text("the preprocessor's vtable is not in the game's image");
            void** orig = reinterpret_cast<void**>(vt);
            void* slots[k_slots + 1]{};
            for (int i = -1; i < k_slots; ++i)
            {
                uint64_t v{};
                if (read_u64(orig + i, &v, &fault) < 0)
                {
                    log_fault(g_fn_arm, "reading a vtable slot", fault, static_cast<uint64_t>(i));
                    return nil_text("reading the preprocessor's vtable faulted (logged)");
                }
                if (i >= 0 && (v < lo || v >= hi)) return nil_text(std::format("vtable slot {} is not in the game's image", i));
                slots[i + 1] = reinterpret_cast<void*>(v);
            }
            const int named = debug_name_is(obj, slots[k_slot_debugname + 1], &fault);
            if (named < 0)
            {
                log_fault(g_fn_arm, "calling GetDebugName", fault, raw);
                return nil_text("calling the preprocessor's GetDebugName faulted (logged)");
            }
            if (named == 0) return nil_text("the preprocessor is not CommonInput's");
            // The key names (FNAME_Find: names the engine has; a missing one is never matched).
            g_name[0] = name_key(STR("Q"));
            g_name[1] = name_key(STR("Gamepad_LeftShoulder"));
            g_name[2] = name_key(STR("E"));
            g_name[3] = name_key(STR("Gamepad_RightShoulder"));
            g_name[4] = 0; // story 38: the Y key is no action (the pad's Y below)
            g_name[5] = name_key(STR("Gamepad_FaceButton_Top")); // core story 59
            g_name[6] = 0; // story 38: the X key is no action (the pad's X below)
            g_name[7] = name_key(STR("Gamepad_FaceButton_Left"));
            g_name[8] = name_key(STR("Escape")); // UI design system story 3: a game screen's BACK
            g_name[9] = name_key(STR("Gamepad_FaceButton_Right"));
            g_name[10] = name_key(STR("Delete")); // UI design system story 38
            g_name[11] = name_key(STR("F"));
            g_name[12] = name_key(STR("F2"));
            g_name[13] = name_key(STR("F1"));
            // A previous object (a new subsystem) gets its own vtable back first.
            if (g_obj && g_obj != obj && g_orig_vt) swap_vptr(g_obj, &g_table[1], g_orig_vt, &fault);
            std::memset(g_table, 0, sizeof(g_table));
            std::memcpy(g_table, slots, sizeof(slots));
            for (int i = k_slots; i < k_slots + k_extra; ++i)
            {
                uint64_t v{};
                unsigned long extra_fault{};
                if (read_u64(orig + i, &v, &extra_fault) < 0) break; // the end of readable memory: nothing more to copy
                g_table[i + 1] = reinterpret_cast<void*>(v);
            }
            g_orig_keydown.store(reinterpret_cast<KeyDownFn>(slots[k_slot_keydown + 1]), std::memory_order_release);
            g_table[k_slot_keydown + 1] = reinterpret_cast<void*>(&hk_keydown);
            const int sw = swap_vptr(obj, orig, &g_table[1], &fault);
            if (sw <= 0)
            {
                if (sw < 0) log_fault(g_fn_arm, "writing the vtable pointer", fault, raw);
                return nil_text("the preprocessor changed while arming");
            }
            g_obj = obj;
            g_orig_vt = orig;
            g_armed = true;
            logf("tab keys: armed on the CommonInput preprocessor (key names Q {} LB {} E {} RB {} FaceTop {} FaceLeft {} Escape {} FaceRight {} Delete {} F {} F2 {} F1 {})",
                 g_name[0].load() != 0, g_name[1].load() != 0, g_name[2].load() != 0, g_name[3].load() != 0, g_name[5].load() != 0,
                 g_name[7].load() != 0, g_name[8].load() != 0, g_name[9].load() != 0, g_name[10].load() != 0, g_name[11].load() != 0,
                 g_name[12].load() != 0, g_name[13].load() != 0);
            Result r;
            r.kind = Result::Kind::String;
            r.text = "armed";
            return r;
        });
    }

    int l_count(const Lua& lua)
    {
        return guarded(lua, g_fn_count, [&]() -> Result {
            require_args(lua, g_fn_count, 0, "");
            Result r;
            r.kind = Result::Kind::Texts;
            r.texts = {std::to_string(g_prev.load()), std::to_string(g_next.load()), g_armed.load() ? "true" : "false",
                       std::to_string(g_keys_seen.load()), std::to_string(g_y.load()), std::to_string(g_x.load()), // core story 59: y, x appended
                       std::to_string(g_back.load()), // UI design system story 3: back appended after y and x
                       std::to_string(g_del.load()), std::to_string(g_shift_del.load()), std::to_string(g_ctrl_f.load()), // story 38 (core 0.54.0): appended
                       std::to_string(g_f2.load()), std::to_string(g_f1.load())};
            return r;
        });
    }

    void disarm()
    {
        try
        {
            std::lock_guard guard{g_mutex};
            if (!g_obj || !g_orig_vt) return;
            unsigned long fault{};
            const int sw = swap_vptr(g_obj, &g_table[1], g_orig_vt, &fault);
            logf("tab keys: disarmed ({})", sw == 1 ? "vtable restored" : (sw == 0 ? "the object no longer carried core's vtable" : "fault"));
            g_obj = nullptr;
            g_orig_vt = nullptr;
            g_armed = false;
        }
        catch (...)
        {
            // Disarm runs before the DLL unloads: say so, once, if the vtable may not have been restored.
            if (!g_warned_disarm.exchange(true)) logf("ERROR tab keys: disarming threw; the vtable may not have been restored (logged once)");
        }
    }
} // namespace core_native::tabkeys
