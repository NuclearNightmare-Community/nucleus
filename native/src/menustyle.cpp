// UI design system story 10: <Core>_MenuStyle (menustyle.hpp has the contract).
#include "menustyle.hpp"

#include <excpt.h>

#include <array>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <format>
#include <mutex>
#include <set>
#include <string>
#include <string_view>

#include <Unreal/CoreUObject/UObject/Class.hpp>
#include <Unreal/CoreUObject/UObject/UnrealType.hpp>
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

namespace core_native::menustyle
{
    const std::string g_fn = std::string{CORE_NAME} + "_MenuStyle";

    namespace
    {
        using RC::LuaMadeSimple::LuaTableReference;

        // ------------------------------------------------------------------ the allowlist (CoreGen's 15 classes)
        enum class Kind { Button, Text };
        struct Target
        {
            std::string path;
            Kind kind;
        };
        auto targets() -> const std::array<Target, 15>&
        {
            static const std::array<Target, 15> t = [] {
                const std::string core{CORE_NAME};
                const std::string dir = "/Game/Mods/" + core + "/UI/MenuButton/";
                auto cls = [&](const std::string& name) { return dir + name + "." + name + "_C"; };
                std::array<Target, 15> out{};
                size_t i = 0;
                for (const char* f : {"Primary", "Secondary", "Tab"})
                {
                    out[i++] = {cls("BP_" + core + "MenuStyle_" + f), Kind::Button};
                    out[i++] = {cls("BP_" + core + "MenuStyle_" + f + "_Focus"), Kind::Button};
                    for (const char* s : {"Normal", "Active", "Disabled"}) out[i++] = {cls("BP_" + core + "MenuText_" + f + "_" + s), Kind::Text};
                }
                return out;
            }();
            return t;
        }

        // The seven states and the brush each writes, in UCommonButtonStyle's order.
        struct State
        {
            const char* key;
            const CharType* brush;
        };
        constexpr std::array<State, 7> k_states{{
            {"normal", STR("NormalBase")},
            {"hover", STR("NormalHovered")},
            {"pressed", STR("NormalPressed")},
            {"selected", STR("SelectedBase")},
            {"selectedHover", STR("SelectedHovered")},
            {"selectedPressed", STR("SelectedPressed")},
            {"disabled", STR("Disabled")},
        }};
        constexpr const char* k_state_names = "normal, hover, pressed, disabled, selected, selectedHover, selectedPressed";
        // Never copied from the source: the brushes (written per state, or CoreGen's), the text-style references (ours) and
        // bSingleMaterial (CoreGen bakes false: on, every state would draw the untinted SingleMaterialBrush).
        constexpr std::array<std::string_view, 14> k_not_copied{
            "bSingleMaterial", "SingleMaterialBrush", "NormalBase", "NormalHovered", "NormalPressed", "SelectedBase", "SelectedHovered", "SelectedPressed", "Disabled",
            "NormalTextStyle", "NormalHoveredTextStyle", "SelectedTextStyle", "SelectedHoveredTextStyle", "DisabledTextStyle"};
        constexpr int32_t k_max_entries = 16; // per spec table: more is refused (bounded work on untrusted input)
        constexpr double k_max_width = 8.0;
        constexpr size_t k_max_path = 512;

        // ------------------------------------------------------------------ messages

        std::mutex g_log_mu;
        std::set<std::string> g_logged;
        // Logs a refusal once per text (the first 64), then raises it.
        [[noreturn]] void refuse(const std::string& error)
        {
            bool log = false;
            {
                std::lock_guard g{g_log_mu};
                if (g_logged.size() < 64) log = g_logged.insert(error).second;
            }
            if (log) logf("REFUSED {}", error);
            throw ArgError(error);
        }
        void log_once(const std::string& line)
        {
            {
                std::lock_guard g{g_log_mu};
                if (g_logged.size() >= 128 || !g_logged.insert(line).second) return;
            }
            logf("{}", line);
        }

        // At most 200 printable bytes of untrusted text, for an error message (every path core passes fits whole).
        auto quote(std::string_view s) -> std::string
        {
            std::string out;
            for (unsigned char c : s.substr(0, 200)) out += (c >= 0x20 && c <= 0x7E && c != '\'') ? static_cast<char>(c) : '?';
            if (s.size() > 200) out += std::format("... ({} bytes)", s.size());
            return out;
        }

        auto take_path(const Lua& lua, int32_t index, const char* name) -> std::string
        {
            if (!lua.is_string(1)) refuse(std::format("{}: argument {} ({}) must be a string, got {}", g_fn, index, name, describe_first_arg(lua)));
            std::string s{lua.get_string(1)}; // get_string removes it: copied at once
            if (s.empty() || s.size() > k_max_path) refuse(std::format("{}: argument {} ({}) must be 1..{} characters, got {}", g_fn, index, name, k_max_path, s.size()));
            return s;
        }

        // ------------------------------------------------------------------ the spec table (read without raising)
        // LuaMadeSimple's for_each_in_table keeps an iteration counter in the Lua object: a C++ exception thrown inside a
        // callback would leave it raised and break the next call. So the callbacks only record the first problem and stop
        // (return true: the iteration cleans its stack up); the problem is raised after the outermost iteration ends.

        struct Rgba
        {
            double v[4]{};
            bool have[4]{};
        };
        struct StateSpec
        {
            Rgba face, outline;
            double width = -1;
            bool has_face = false, has_outline = false, has_width = false, seen = false;
        };
        struct Spec
        {
            std::array<StateSpec, 7> states{};
            Rgba color;
            bool has_color = false;
            std::string err;
        };

        // The key of the current entry: a string key's text, or a description.
        auto key_text(LuaTableReference& t) -> std::string
        {
            if (t.key.is_string()) return std::string{t.key.get_string()};
            if (t.key.is_integer()) return std::format("[{}]", t.key.get_integer());
            if (t.key.is_number()) return "a float key";
            if (t.key.is_bool()) return "a boolean key";
            if (t.key.is_table()) return "a table key";
            return "a key of another type";
        }
        auto value_type(LuaTableReference& t) -> std::string
        {
            if (t.value.is_string()) return "a string";
            if (t.value.is_integer()) return "an integer";
            if (t.value.is_number()) return "a float";
            if (t.value.is_bool()) return "a boolean";
            if (t.value.is_table()) return "a table";
            if (t.value.is_nil()) return "nil";
            return "a value of another type";
        }
        // A plain number (never a numeric string: lua_isnumber accepts those).
        bool number_of(LuaTableReference& t, double* out)
        {
            if (t.value.is_string() || !t.value.is_number()) return false;
            *out = t.value.get_number();
            return true;
        }

        // The table at the current entry's value as a colour; problems into s.err (where names the table).
        void read_rgba(const Lua& lua, const std::string& where, Rgba* c, Spec& s)
        {
            int32_t n = 0;
            lua.for_each_in_table([&](LuaTableReference t) -> bool {
                if (++n > k_max_entries)
                {
                    s.err = std::format("{} has more than {} entries", where, k_max_entries);
                    return true;
                }
                if (!t.key.is_string() && t.key.is_integer())
                {
                    const int64_t k = t.key.get_integer();
                    if (k >= 1 && k <= 4)
                    {
                        double v = 0;
                        if (!number_of(t, &v))
                        {
                            s.err = std::format("{}[{}] must be a number, got {}", where, k, value_type(t));
                            return true;
                        }
                        if (!(v >= 0.0 && v <= 1.0)) // NaN fails too
                        {
                            s.err = std::format("{}[{}] must be in 0..1, got {}", where, k, v);
                            return true;
                        }
                        c->v[k - 1] = v;
                        c->have[k - 1] = true;
                        return false;
                    }
                }
                s.err = std::format("{} must be {{r, g, b, a}} (keys 1..4), got key {}", where, quote(key_text(t)));
                return true;
            });
            if (s.err.empty())
            {
                for (int i = 0; i < 4; ++i)
                    if (!c->have[i]) s.err = std::format("{} must hold four numbers (r, g, b, a); [{}] is missing", where, i + 1);
            }
        }

        void read_state(const Lua& lua, const std::string& where, StateSpec* st, Spec& s)
        {
            int32_t n = 0;
            lua.for_each_in_table([&](LuaTableReference t) -> bool {
                if (++n > k_max_entries)
                {
                    s.err = std::format("{} has more than {} entries", where, k_max_entries);
                    return true;
                }
                const std::string k = t.key.is_string() ? std::string{t.key.get_string()} : std::string{};
                if (k == "face" || k == "outline")
                {
                    if (!t.value.is_table())
                    {
                        s.err = std::format("{}.{} must be a table {{r, g, b, a}}, got {}", where, k, value_type(t));
                        return true;
                    }
                    read_rgba(lua, where + "." + k, k == "face" ? &st->face : &st->outline, s);
                    (k == "face" ? st->has_face : st->has_outline) = true;
                    return !s.err.empty();
                }
                if (k == "width")
                {
                    double v = 0;
                    if (!number_of(t, &v))
                    {
                        s.err = std::format("{}.width must be a number, got {}", where, value_type(t));
                        return true;
                    }
                    if (!(v >= 0.0 && v <= k_max_width))
                    {
                        s.err = std::format("{}.width must be in 0..{}, got {}", where, k_max_width, v);
                        return true;
                    }
                    st->width = v;
                    st->has_width = true;
                    return false;
                }
                s.err = std::format("{} has an unknown key {} (face, outline, width)", where, quote(t.key.is_string() ? k : key_text(t)));
                return true;
            });
            if (s.err.empty() && !(st->has_face && st->has_outline && st->has_width))
                s.err = std::format("{} must have face, outline and width", where);
        }

        auto read_spec(const Lua& lua, Kind kind) -> Spec
        {
            Spec s;
            int32_t n = 0;
            lua.for_each_in_table([&](LuaTableReference t) -> bool {
                if (++n > k_max_entries)
                {
                    s.err = std::format("spec has more than {} entries", k_max_entries);
                    return true;
                }
                const std::string k = t.key.is_string() ? std::string{t.key.get_string()} : std::string{};
                if (kind == Kind::Text)
                {
                    if (k != "color")
                    {
                        s.err = std::format("spec of a text style has an unknown key {} (color)", quote(t.key.is_string() ? k : key_text(t)));
                        return true;
                    }
                    if (!t.value.is_table())
                    {
                        s.err = std::format("spec.color must be a table {{r, g, b, a}}, got {}", value_type(t));
                        return true;
                    }
                    read_rgba(lua, "spec.color", &s.color, s);
                    s.has_color = true;
                    return !s.err.empty();
                }
                for (size_t i = 0; i < k_states.size(); ++i)
                {
                    if (k != k_states[i].key) continue;
                    if (!t.value.is_table())
                    {
                        s.err = std::format("spec.{} must be a table, got {}", k, value_type(t));
                        return true;
                    }
                    s.states[i].seen = true;
                    read_state(lua, "spec." + k, &s.states[i], s);
                    return !s.err.empty();
                }
                s.err = std::format("spec of a button style has an unknown key {} ({})", quote(t.key.is_string() ? k : key_text(t)), k_state_names);
                return true;
            });
            if (s.err.empty())
            {
                if (kind == Kind::Text && !s.has_color) s.err = "spec of a text style must have color";
                if (kind == Kind::Button)
                {
                    for (size_t i = 0; i < k_states.size(); ++i)
                        if (!s.states[i].seen)
                        {
                            s.err = std::format("spec of a button style must have all seven states ({}); {} is missing", k_state_names, k_states[i].key);
                            break;
                        }
                }
            }
            return s;
        }

        // ------------------------------------------------------------------ the engine side

        auto find_class(const std::string& path) -> UClass*
        {
            try
            {
                // Found as an object, then cast: a path naming something else (a default object, a package) is no class.
                UObject* o = UObjectGlobals::StaticFindObject<UObject*>(nullptr, nullptr, ensure_str(path));
                return o ? Cast<UClass>(o) : nullptr;
            }
            catch (const std::exception&)
            {
                return nullptr;
            }
        }
        auto lower(std::string s) -> std::string
        {
            for (char& c : s) c = static_cast<char>(c >= 'A' && c <= 'Z' ? c - 'A' + 'a' : c);
            return s;
        }

        // A plain write plan (no members with destructors: it runs inside a __try frame).
        struct CopyOp
        {
            FProperty* prop;
            void* dst;
            const void* src;
        };
        struct PutOp
        {
            void* dst;
            uint8_t bytes[16];
            int32_t n;
        };
        struct Plan
        {
            CopyOp copies[64];
            int32_t nc;
            PutOp puts[64];
            int32_t np;
            FBoolProperty* clear_bool;
            void* bool_container;
        };

        unsigned long run_raw(const Plan* p)
        {
            __try
            {
                for (int32_t i = 0; i < p->nc; ++i) p->copies[i].prop->CopyCompleteValue(p->copies[i].dst, p->copies[i].src);
                for (int32_t i = 0; i < p->np; ++i) std::memcpy(p->puts[i].dst, p->puts[i].bytes, static_cast<size_t>(p->puts[i].n));
                if (p->clear_bool) p->clear_bool->SetPropertyValueInContainer(p->bool_container, false);
                return 0;
            }
            __except (seh_filter(GetExceptionCode()))
            {
                return GetExceptionCode();
            }
        }

        void add_copy(Plan& p, FProperty* prop, void* dst, const void* src)
        {
            if (p.nc >= 64) throw std::runtime_error("write plan full (copies)");
            p.copies[p.nc++] = {prop, dst, src};
        }
        void add_put(Plan& p, void* dst, const void* bytes, int32_t n)
        {
            if (p.np >= 64 || n <= 0 || n > 16) throw std::runtime_error("write plan full (puts)");
            PutOp& o = p.puts[p.np++];
            o.dst = dst;
            o.n = n;
            std::memcpy(o.bytes, bytes, static_cast<size_t>(n));
        }

        // A member of struct st by name, of exactly bytes (any size when bytes < 0); an internal error when the engine's
        // layout isn't what the writer was built for.
        auto member(UStruct* st, const CharType* name, int32_t bytes) -> FProperty*
        {
            FProperty* p = st ? st->FindProperty(FName(name, FNAME_Find)) : nullptr;
            if (!p || p->GetOffset_Internal() < 0 || p->GetElementSize() <= 0 || (bytes >= 0 && p->GetElementSize() != bytes))
            {
                throw std::runtime_error(std::format("{} has no member {}{}", st ? to_string(st->GetName()) : std::string{"?"}, to_string(StringType{name}),
                                                     bytes >= 0 ? std::format(" of {} bytes", bytes) : std::string{}));
            }
            return p;
        }
        auto struct_of(FProperty* p) -> UScriptStruct*
        {
            auto* sp = CastField<FStructProperty>(p);
            UScriptStruct* st = sp ? sp->GetStruct().Get() : nullptr;
            if (!st) throw std::runtime_error(std::format("{} is not a struct", to_string(p->GetName())));
            return st;
        }
        // An FSlateColor at value: SpecifiedColor = c (as floats), ColorUseRule = 0 (UseColor_Specified).
        void put_slate_color(Plan& p, UScriptStruct* slate_color, void* value, const Rgba& c)
        {
            FProperty* spec = member(slate_color, STR("SpecifiedColor"), 16);
            FProperty* rule = member(slate_color, STR("ColorUseRule"), 1);
            const float f[4]{static_cast<float>(c.v[0]), static_cast<float>(c.v[1]), static_cast<float>(c.v[2]), static_cast<float>(c.v[3])};
            add_put(p, spec->ContainerPtrToValuePtr<void>(value), f, 16);
            const uint8_t zero = 0;
            add_put(p, rule->ContainerPtrToValuePtr<void>(value), &zero, 1);
        }

        void plan_button(Plan& p, UClass* base, UObject* dst, UObject* src, const Spec& s)
        {
            for (FProperty* prop : TFieldRange<FProperty>(base, EFieldIterationFlags::None))
            {
                const std::string name = to_string(prop->GetName());
                bool skip = false;
                for (auto n : k_not_copied) skip = skip || name == n;
                if (skip) continue;
                add_copy(p, prop, prop->ContainerPtrToValuePtr<void>(dst), prop->ContainerPtrToValuePtr<void>(src));
            }
            for (size_t i = 0; i < k_states.size(); ++i)
            {
                FProperty* bp = member(base, k_states[i].brush, -1);
                UScriptStruct* brush = struct_of(bp);
                void* db = bp->ContainerPtrToValuePtr<void>(dst);
                const void* sb = bp->ContainerPtrToValuePtr<void>(src);
                for (const CharType* keep : {STR("ImageSize"), STR("Margin")})
                {
                    FProperty* m = member(brush, keep, -1);
                    add_copy(p, m, m->ContainerPtrToValuePtr<void>(db), m->ContainerPtrToValuePtr<void>(sb));
                }
                FProperty* tint = member(brush, STR("TintColor"), -1);
                put_slate_color(p, struct_of(tint), tint->ContainerPtrToValuePtr<void>(db), s.states[i].face);
                FProperty* os = member(brush, STR("OutlineSettings"), -1);
                UScriptStruct* outline = struct_of(os);
                void* ov = os->ContainerPtrToValuePtr<void>(db);
                FProperty* oc = member(outline, STR("Color"), -1);
                put_slate_color(p, struct_of(oc), oc->ContainerPtrToValuePtr<void>(ov), s.states[i].outline);
                FProperty* w = member(outline, STR("Width"), 4);
                if (!CastField<FFloatProperty>(w)) throw std::runtime_error("SlateBrushOutlineSettings.Width is not a float");
                const float wf = static_cast<float>(s.states[i].width);
                add_put(p, w->ContainerPtrToValuePtr<void>(ov), &wf, 4);
            }
        }

        void plan_text(Plan& p, UClass* base, UObject* dst, UObject* src, const Spec& s)
        {
            for (FProperty* prop : TFieldRange<FProperty>(base, EFieldIterationFlags::None))
                add_copy(p, prop, prop->ContainerPtrToValuePtr<void>(dst), prop->ContainerPtrToValuePtr<void>(src));
            FProperty* color = member(base, STR("Color"), 16);
            const float f[4]{static_cast<float>(s.color.v[0]), static_cast<float>(s.color.v[1]), static_cast<float>(s.color.v[2]), static_cast<float>(s.color.v[3])};
            add_put(p, color->ContainerPtrToValuePtr<void>(dst), f, 16);
            auto* shadow = CastField<FBoolProperty>(member(base, STR("bUsesDropShadow"), -1));
            if (!shadow) throw std::runtime_error("CommonTextStyle.bUsesDropShadow is not a bool");
            p.clear_bool = shadow;
            p.bool_container = dst;
        }
    } // namespace

    int l_menu_style(const Lua& lua)
    {
        return guarded(lua, g_fn, [&] {
            require_game_thread(g_fn);
            require_args(lua, g_fn, 3, " (target, source, spec)");
            const std::string target = take_path(lua, 1, "target");
            const std::string source = take_path(lua, 2, "source");
            if (!lua.is_table(1)) refuse(std::format("{}: argument 3 (spec) must be a table, got {}", g_fn, describe_first_arg(lua)));
            // 1. the target: exactly one of core's classes (a game class, a path with other case or spacing: refused)
            const Target* tgt = nullptr;
            for (const Target& t : targets())
                if (t.path == target) tgt = &t;
            if (!tgt)
            {
                refuse(std::format("{}: argument 1 (target) must be one of {}'s 15 menu style classes (/Game/Mods/{}/UI/MenuButton/...), got '{}'", g_fn, CORE_NAME, CORE_NAME, quote(target)));
            }
            // 2. the spec, read whole (no engine object touched yet)
            const Spec spec = read_spec(lua, tgt->kind);
            if (!spec.err.empty()) refuse(std::format("{}: {}", g_fn, spec.err));
            // 3. the classes
            UClass* base = find_class(tgt->kind == Kind::Button ? "/Script/CommonUI.CommonButtonStyle" : "/Script/CommonUI.CommonTextStyle");
            if (!base) refuse(std::format("{}: CommonUI's {} class is not loaded", g_fn, tgt->kind == Kind::Button ? "CommonButtonStyle" : "CommonTextStyle"));
            UClass* dst_cls = find_class(tgt->path);
            if (!dst_cls) refuse(std::format("{}: argument 1 (target) '{}' is not loaded (load it through the asset registry first)", g_fn, quote(target)));
            if (!dst_cls->IsChildOf(base)) refuse(std::format("{}: argument 1 (target) '{}' is not a {} subclass (a broken pak?)", g_fn, quote(target), to_string(base->GetName())));
            UClass* src_cls = find_class(source);
            if (!src_cls) refuse(std::format("{}: argument 2 (source) '{}' is not a loaded class", g_fn, quote(source)));
            const std::string src_path = to_string(src_cls->GetPathName());
            if (lower(src_path).starts_with(lower("/Game/Mods/" + std::string{CORE_NAME} + "/")))
                refuse(std::format("{}: argument 2 (source) '{}' is one of {}'s own classes; the source must be the game's", g_fn, quote(src_path), CORE_NAME));
            if (src_cls == base || !src_cls->IsChildOf(base)) // the abstract base itself is no game style
                refuse(std::format("{}: argument 2 (source) '{}' is not a {} subclass", g_fn, quote(src_path), to_string(base->GetName())));
            UObject* dst = dst_cls->GetClassDefaultObject().Get();
            UObject* src = src_cls->GetClassDefaultObject().Get();
            if (!dst || !src) refuse(std::format("{}: a class default object is missing ({})", g_fn, !dst ? "target" : "source"));
            // 4. the plan, then the writes (under SEH)
            static Plan plan; // game thread only; large, so not on the stack
            std::memset(&plan, 0, sizeof(plan));
            if (tgt->kind == Kind::Button) plan_button(plan, base, dst, src, spec);
            else plan_text(plan, base, dst, src, spec);
            if (const unsigned long code = run_raw(&plan))
            {
                log_fault(g_fn, "writing a style class", code, 0);
                throw std::runtime_error(std::format("fault 0x{:08X} while writing {} (logged)", code, quote(target)));
            }
            log_once(std::format("menustyle: {} filled from {}", quote(target), quote(src_path)));
            Result r;
            r.kind = Result::Kind::Bool;
            r.boolean = true;
            return r;
        });
    }
} // namespace core_native::menustyle
