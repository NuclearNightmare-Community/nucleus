// Core story 57: the evac helicopter arrives over its landing point (evac.hpp has the contract).
#include "evac.hpp"

#include <excpt.h>

#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <format>
#include <mutex>
#include <stdexcept>
#include <string>
#include <vector>

#define RC_UNREAL_DISABLE_PROPERTY_DEPRECATION_WARNINGS
#include <Unreal/CoreUObject/UObject/Class.hpp>
#include <Unreal/CoreUObject/UObject/UnrealType.hpp>
#include <Unreal/FFrame.hpp>
#include <Unreal/FWeakObjectPtr.hpp>
#include <Unreal/UObjectArray.hpp>
#include <Unreal/UObjectGlobals.hpp>

#include "core_config.hpp"

// After the UE4SS headers, so their own Windows setup wins.
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <Windows.h>

using namespace RC;
using namespace RC::Unreal;

namespace core_native::evac
{
    const std::string g_fn_map_evac = std::string{CORE_NAME} + "_MapEvac";

    namespace
    {
        // ------------------------------------------------------------------ fixed paths (tools/diff-dumps.watch.json)
        constexpr const char* k_radio_event = "/Game/Gameplay/ClassifiedMaterials/BP_Radio.BP_Radio_C:HeliEventALL";
        constexpr const char* k_heli_begin =
            "/Game/VigilanteContent/Vehicles/West_Heli_UH60A/BP_West_Heli_UH60A_Showcase.BP_West_Heli_UH60A_Showcase_C:ReceiveBeginPlay";
        constexpr const char* k_get_loc = "/Script/Engine.Actor:K2_GetActorLocation";
        constexpr const char* k_set_loc = "/Script/Engine.Actor:K2_SetActorLocation";

        constexpr size_t k_max_pairs = 64;
        constexpr double k_max_abs = 1e7;
        constexpr double k_match = 100.0;  // a radio belongs to the nearest registered computer within this distance
        constexpr double k_back = 5000.0;  // the start: this far from the Landing, horizontally, on the game's side
        constexpr double k_up = 25000.0;   // and this far above it (the stock spawn's offsets)
        constexpr size_t k_parms = 1024;   // the largest parameter block called here (K2_SetActorLocation's, with FHitResult)

        struct Vec
        {
            double x{}, y{}, z{};
        };
        struct Pair
        {
            Vec computer;
            Vec landing;
        };

        // Everything the callbacks need, resolved and type-checked at registration (game thread).
        struct Layout
        {
            UFunction* radio_fn{};         // compared on the hot path only
            UFunction* heli_fn{};
            FWeakObjectPtr radio_fn_w{};   // re-checked on a match
            FWeakObjectPtr heli_fn_w{};
            FWeakObjectPtr radio_cls_w{};  // the radio's and the helicopter's classes (the functions' outers)
            FWeakObjectPtr heli_cls_w{};
            int32_t heli_loc{};            // BP_Radio_C.HelicopterLocation, a 24-byte Vector
            UFunction* get_loc{};          // /Script functions: never unloaded
            int32_t get_size{};
            int32_t get_ret{};
            UFunction* set_loc{};
            int32_t set_size{};
            int32_t set_new{};
            int32_t set_sweep{};
            int32_t set_teleport{};
        };

        std::mutex g_mutex;               // g_pairs, g_layout and the arm; never held across an engine call
        std::vector<Pair> g_pairs;
        Layout g_layout{};
        bool g_armed{};
        Vec g_arm_landing{};
        uint64_t g_arm_frame{};

        std::atomic<size_t> g_count{0};                  // g_pairs.size(), for the hot path
        std::atomic<UFunction*> g_radio_fn{nullptr};     // the two functions matched on the hot path
        std::atomic<UFunction*> g_heli_fn{nullptr};
        std::atomic<uint64_t> g_frame{0};                // engine ticks while pairs are registered
        std::atomic<bool> g_warned_callback{false};
        std::atomic<bool> g_warned_fault{false};

        auto vtext(const Vec& v) -> std::string { return std::format("({:.1f},{:.1f},{:.1f})", v.x, v.y, v.z); }

        // ------------------------------------------------------------------ SEH guards (plain values only)

        // A weak pointer for an object a StaticFindObject hit just returned: built from its own index, checked against
        // its GUObjectArray slot. 1 = built, 0 = the slot doesn't hold obj, -1 = SEH fault.
        int make_weak_raw(UObject* obj, int32_t* index, int32_t* serial, unsigned long* fault)
        {
            *fault = 0;
            __try
            {
                const int32_t i = obj->GetInternalIndex();
                if (i < 0) return 0;
                auto* item = FUObjectArray::IndexToObject(i);
                if (!item || item->GetUObject() != obj) return 0;
                *index = i;
                *serial = FUObjectArray::AllocateSerialNumber(i);
                return 1;
            }
            __except (seh_filter(GetExceptionCode()))
            {
                *fault = GetExceptionCode();
                return -1;
            }
        }

        unsigned long process_event_raw(UObject* obj, UFunction* function, void* parms)
        {
            __try
            {
                obj->ProcessEvent(function, parms);
                return 0;
            }
            __except (seh_filter(GetExceptionCode()))
            {
                return GetExceptionCode();
            }
        }

        unsigned long write_vec_raw(uint8_t* at, double x, double y, double z)
        {
            __try
            {
                auto* d = reinterpret_cast<double*>(at);
                d[0] = x;
                d[1] = y;
                d[2] = z;
                return 0;
            }
            __except (seh_filter(GetExceptionCode()))
            {
                return GetExceptionCode();
            }
        }

        // 1 = obj is an instance of cls (or a subclass), 0 = not, -1 = SEH fault.
        int is_a_raw(UObject* obj, UClass* cls, unsigned long* fault)
        {
            *fault = 0;
            __try
            {
                return obj->IsA(cls) ? 1 : 0;
            }
            __except (seh_filter(GetExceptionCode()))
            {
                *fault = GetExceptionCode();
                return -1;
            }
        }

        void fault_once(const char* what, unsigned long code)
        {
            if (!g_warned_fault.exchange(true)) logf("evac: WARN SEH fault 0x{:08X} while {}; the game's evac runs as it would (logged once)", code, what);
        }

        // ------------------------------------------------------------------ engine calls (game thread)

        // An actor's location through K2_GetActorLocation; false on a fault (logged once).
        bool actor_location(const Layout& L, UObject* actor, Vec* out)
        {
            alignas(16) uint8_t parms[k_parms]{};
            const unsigned long f = process_event_raw(actor, L.get_loc, parms);
            if (f)
            {
                fault_once("reading an actor's location", f);
                return false;
            }
            const auto* d = reinterpret_cast<const double*>(parms + L.get_ret);
            *out = {d[0], d[1], d[2]};
            return std::isfinite(out->x) && std::isfinite(out->y) && std::isfinite(out->z);
        }

        // K2_SetActorLocation(at, bSweep false, out hit, bTeleport true); false on a fault (logged once).
        bool set_actor_location(const Layout& L, UObject* actor, const Vec& at)
        {
            // The out FHitResult is assigned by the native over zeroed memory (it holds no heap data).
            alignas(16) uint8_t parms[k_parms]{};
            auto* d = reinterpret_cast<double*>(parms + L.set_new);
            d[0] = at.x;
            d[1] = at.y;
            d[2] = at.z;
            parms[L.set_sweep] = 0;
            parms[L.set_teleport] = 1;
            const unsigned long f = process_event_raw(actor, L.set_loc, parms);
            if (f)
            {
                fault_once("moving the helicopter", f);
                return false;
            }
            return true;
        }

        // The weak pointer still names node (no other function took over its address), and obj is of the class.
        bool still_ours(const FWeakObjectPtr& fn_w, UFunction* node, const FWeakObjectPtr& cls_w, UObject* obj)
        {
            unsigned long fault{};
            UObject* f = weak_get(&fn_w, &fault);
            if (fault) return fault_once("checking a function", fault), false;
            if (f != node) return false;
            UObject* c = weak_get(&cls_w, &fault);
            if (fault) return fault_once("checking a class", fault), false;
            if (!c) return false;
            const int is = is_a_raw(obj, static_cast<UClass*>(c), &fault);
            if (is < 0) return fault_once("checking an object's class", fault), false;
            return is == 1;
        }

        // ------------------------------------------------------------------ the two matches

        void on_radio(UObject* radio, UFunction* node)
        {
            Layout L{};
            std::vector<Pair> pairs;
            {
                std::lock_guard lock(g_mutex);
                L = g_layout;
                pairs = g_pairs;
            }
            if (pairs.empty() || node != L.radio_fn || !still_ours(L.radio_fn_w, node, L.radio_cls_w, radio)) return;
            Vec at{};
            if (!actor_location(L, radio, &at)) return;
            const Pair* best = nullptr;
            double bd = 0;
            for (const auto& p : pairs)
            {
                const double d = std::sqrt((p.computer.x - at.x) * (p.computer.x - at.x) + (p.computer.y - at.y) * (p.computer.y - at.y) +
                                           (p.computer.z - at.z) * (p.computer.z - at.z));
                if (d <= k_match && (!best || d < bd)) best = &p, bd = d;
            }
            if (!best)
            {
                logf("evac: the radio at {} is more than {:.0f} uu from every registered computer; the game's own target", vtext(at), k_match);
                return;
            }
            const Vec land = best->landing;
            const unsigned long f = write_vec_raw(reinterpret_cast<uint8_t*>(radio) + L.heli_loc, land.x, land.y, land.z);
            if (f) return fault_once("writing the radio's HelicopterLocation", f);
            {
                std::lock_guard lock(g_mutex);
                g_armed = true;
                g_arm_landing = land;
                g_arm_frame = g_frame.load(std::memory_order_acquire);
            }
            logf("evac: radio at {} (computer {:.1f} uu away): HelicopterLocation = {}; armed for the helicopter", vtext(at), bd, vtext(land));
        }

        void on_heli(UObject* heli, UFunction* node)
        {
            Layout L{};
            Vec land{};
            {
                std::lock_guard lock(g_mutex);
                if (!g_armed) return;
                g_armed = false; // used once, or dropped as stale
                if (g_arm_frame != g_frame.load(std::memory_order_acquire)) return;
                L = g_layout;
                land = g_arm_landing;
            }
            if (node != L.heli_fn || !still_ours(L.heli_fn_w, node, L.heli_cls_w, heli)) return;
            Vec from{};
            if (!actor_location(L, heli, &from)) return;
            double ux = from.x - land.x, uy = from.y - land.y;
            const double len = std::sqrt(ux * ux + uy * uy);
            if (len < 1.0) ux = 1.0, uy = 0.0;
            else ux /= len, uy /= len;
            const Vec start{land.x + ux * k_back, land.y + uy * k_back, land.z + k_up};
            if (!set_actor_location(L, heli, start)) return;
            logf("OK EVAC heli start={} target={} from={}", vtext(start), vtext(land), vtext(from));
        }

        // ------------------------------------------------------------------ registration (game thread)

        auto find_fn(const char* path) -> UFunction*
        {
            try
            {
                return UObjectGlobals::StaticFindObject<UFunction*>(nullptr, nullptr, ensure_str(std::string{path}));
            }
            catch (const std::exception&)
            {
                return nullptr;
            }
        }

        // A struct property named name in s whose struct is want, of exactly bytes (any size when bytes < 0); else a
        // reason.
        auto struct_prop(UStruct* s, const CharType* name, const CharType* want, int32_t bytes, std::string* why) -> FStructProperty*
        {
            auto* p = CastField<FStructProperty>(s->FindProperty(FName(name, FNAME_Find)));
            if (!p)
            {
                *why = std::format("has no struct property {}", to_string(StringType{name}));
                return nullptr;
            }
            UScriptStruct* st = p->GetStruct().Get();
            const std::string st_name = st ? to_string(st->GetName()) : std::string{"?"};
            if (st_name != to_string(StringType{want}) || (bytes >= 0 && p->GetElementSize() != bytes) || p->GetElementSize() <= 0 || p->GetOffset_Internal() < 0)
            {
                *why = std::format("{} is a {} of {} bytes (want a {} of {})", to_string(StringType{name}), st_name, p->GetElementSize(), to_string(StringType{want}), bytes);
                return nullptr;
            }
            return p;
        }

        auto byte_prop(UStruct* s, const CharType* name, std::string* why) -> FProperty*
        {
            FProperty* p = s->FindProperty(FName(name, FNAME_Find));
            if (!p || p->GetElementSize() != 1 || p->GetOffset_Internal() < 0)
            {
                *why = std::format("has no one-byte parameter {}", to_string(StringType{name}));
                return nullptr;
            }
            return p;
        }

        auto weak_of(UObject* obj, FWeakObjectPtr* out, std::string* why) -> bool
        {
            int32_t i{}, s{};
            unsigned long fault{};
            const int made = make_weak_raw(obj, &i, &s, &fault);
            if (made < 0)
            {
                log_fault(g_fn_map_evac, "making a weak pointer", fault, 0);
                *why = "internal fault while reading a function (logged)";
                return false;
            }
            if (made == 0)
            {
                *why = "a function is not live (being unloaded?)";
                return false;
            }
            out->ObjectIndex = i;
            out->ObjectSerialNumber = s;
            return true;
        }

        // Fills L, or returns why not ("<path> is not loaded", "<what> <why>").
        auto resolve(Layout* L) -> std::string
        {
            std::string why;
            L->radio_fn = find_fn(k_radio_event);
            if (!L->radio_fn) return std::format("{} is not loaded", k_radio_event);
            L->heli_fn = find_fn(k_heli_begin);
            if (!L->heli_fn) return std::format("{} is not loaded", k_heli_begin);
            L->get_loc = find_fn(k_get_loc);
            if (!L->get_loc) return std::format("{} is not loaded", k_get_loc);
            L->set_loc = find_fn(k_set_loc);
            if (!L->set_loc) return std::format("{} is not loaded", k_set_loc);

            auto* radio_cls = static_cast<UClass*>(L->radio_fn->GetOuterPrivate());
            auto* heli_cls = static_cast<UClass*>(L->heli_fn->GetOuterPrivate());
            if (!radio_cls || !heli_cls) return "a function has no class";
            if (!weak_of(L->radio_fn, &L->radio_fn_w, &why) || !weak_of(L->heli_fn, &L->heli_fn_w, &why) || !weak_of(radio_cls, &L->radio_cls_w, &why) ||
                !weak_of(heli_cls, &L->heli_cls_w, &why))
            {
                return why;
            }

            auto* heli_loc = struct_prop(radio_cls, STR("HelicopterLocation"), STR("Vector"), 24, &why);
            if (!heli_loc) return "BP_Radio_C " + why;
            if (heli_loc->GetOffset_Internal() <= 0) return "BP_Radio_C.HelicopterLocation has no offset";
            L->heli_loc = heli_loc->GetOffset_Internal();

            L->get_size = L->get_loc->GetParmsSize();
            auto* ret = struct_prop(L->get_loc, STR("ReturnValue"), STR("Vector"), 24, &why);
            if (!ret) return "Actor:K2_GetActorLocation " + why;
            L->get_ret = ret->GetOffset_Internal();
            if (L->get_size <= 0 || L->get_size > static_cast<int32_t>(k_parms) || L->get_ret + 24 > L->get_size) return "Actor:K2_GetActorLocation has an unexpected parameter block";

            L->set_size = L->set_loc->GetParmsSize();
            auto* nl = struct_prop(L->set_loc, STR("NewLocation"), STR("Vector"), 24, &why);
            if (!nl) return "Actor:K2_SetActorLocation " + why;
            auto* hit = struct_prop(L->set_loc, STR("SweepHitResult"), STR("HitResult"), -1, &why);
            if (!hit) return "Actor:K2_SetActorLocation " + why;
            auto* sweep = byte_prop(L->set_loc, STR("bSweep"), &why);
            if (!sweep) return "Actor:K2_SetActorLocation " + why;
            auto* tele = byte_prop(L->set_loc, STR("bTeleport"), &why);
            if (!tele) return "Actor:K2_SetActorLocation " + why;
            L->set_new = nl->GetOffset_Internal();
            L->set_sweep = sweep->GetOffset_Internal();
            L->set_teleport = tele->GetOffset_Internal();
            if (L->set_size <= 0 || L->set_size > static_cast<int32_t>(k_parms) || L->set_new + 24 > L->set_size || L->set_sweep >= L->set_size ||
                L->set_teleport >= L->set_size || hit->GetOffset_Internal() + hit->GetElementSize() > L->set_size)
            {
                return "Actor:K2_SetActorLocation has an unexpected parameter block";
            }
            return {};
        }

        void publish_locked(std::vector<Pair>&& pairs, const Layout& L)
        {
            g_pairs = std::move(pairs);
            g_layout = L;
            g_armed = false;
            g_radio_fn.store(g_pairs.empty() ? nullptr : L.radio_fn, std::memory_order_release);
            g_heli_fn.store(g_pairs.empty() ? nullptr : L.heli_fn, std::memory_order_release);
            g_count.store(g_pairs.size(), std::memory_order_release);
        }
    } // namespace

    // ------------------------------------------------------------------ the callbacks

    void plsf_pre(Hook::TCallbackIterationData<void>&, UObject* context, FFrame& stack, void*)
    {
        if (g_count.load(std::memory_order_acquire) == 0) return;
        try
        {
            if (!g_game_thread_known.load(std::memory_order_acquire) || std::this_thread::get_id() != g_game_thread || !context) return;
            UFunction* node = stack.Node();
            if (!node) return;
            if (node == g_radio_fn.load(std::memory_order_acquire)) on_radio(context, node);
            else if (node == g_heli_fn.load(std::memory_order_acquire)) on_heli(context, node);
        }
        catch (const std::exception& e)
        {
            if (!g_warned_callback.exchange(true)) logf("evac: WARN the callback caught a C++ exception ({}); the game's evac runs as it would (logged once)", e.what());
        }
        catch (...)
        {
            if (!g_warned_callback.exchange(true)) logf("evac: WARN the callback caught an unknown C++ exception; the game's evac runs as it would (logged once)");
        }
    }

    void tick_pre(Hook::TCallbackIterationData<void>&, UEngine*, float, bool)
    {
        if (g_count.load(std::memory_order_acquire) == 0) return;
        g_frame.fetch_add(1, std::memory_order_acq_rel); // nothing here can throw
    }

    size_t clear()
    {
        try
        {
            std::lock_guard lock(g_mutex);
            const size_t n = g_pairs.size();
            publish_locked({}, Layout{});
            return n;
        }
        catch (...)
        {
            logf("ERROR evac: clearing the pairs failed (unknown exception)");
            return 0;
        }
    }

    // ------------------------------------------------------------------ the native

    // <Core>_MapEvac(x1, y1, z1, lx1, ly1, lz1, ...) -> n | nil, reason
    int l_map_evac(const Lua& lua)
    {
        const std::string& fn = g_fn_map_evac;
        return guarded(lua, fn, [&] {
            require_game_thread(fn);
            const int32_t n = lua.get_stack_size();
            if (n % 6 != 0)
            {
                throw ArgError(std::format("{}: expected a multiple of 6 arguments (per pair: the computer's x, y, z, then its landing's x, y, z), got {}", fn, n));
            }
            if (static_cast<size_t>(n / 6) > k_max_pairs)
            {
                throw ArgError(std::format("{}: at most {} pairs ({} arguments), got {} arguments", fn, k_max_pairs, k_max_pairs * 6, n));
            }
            std::vector<double> v;
            v.reserve(static_cast<size_t>(n));
            // Arguments are taken from the bottom of the stack: each read removes argument 1.
            for (int32_t i = 1; i <= n; ++i)
            {
                if (lua.get_type_string() != "number") throw ArgError(std::format("{}: argument {} must be a number, got {}", fn, i, describe_first_arg(lua)));
                const double d = lua.get_number(1);
                if (!std::isfinite(d)) throw ArgError(std::format("{}: argument {} is not a finite number ({})", fn, i, d));
                if (std::fabs(d) > k_max_abs) throw ArgError(std::format("{}: argument {} is out of range ({}; |v| <= 10000000)", fn, i, d));
                v.push_back(d);
            }
            Result r;
            if (n == 0)
            {
                clear();
                r.kind = Result::Kind::Integer;
                r.integer = 0;
                return r;
            }
            std::vector<Pair> pairs;
            for (size_t i = 0; i + 5 < v.size(); i += 6) pairs.push_back({{v[i], v[i + 1], v[i + 2]}, {v[i + 3], v[i + 4], v[i + 5]}});
            Layout L{};
            const std::string why = resolve(&L);
            if (!why.empty())
            {
                clear(); // the game's behaviour, unchanged
                r.kind = Result::Kind::NilText;
                r.text = why;
                return r;
            }
            {
                std::lock_guard lock(g_mutex);
                publish_locked(std::move(pairs), L);
                r.integer = static_cast<int64_t>(g_pairs.size());
            }
            r.kind = Result::Kind::Integer;
            return r;
        });
    }
} // namespace core_native::evac
