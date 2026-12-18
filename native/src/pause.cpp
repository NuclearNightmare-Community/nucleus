// Pausing mods in core's DLL (Mod Manager v2 story 11; pause.hpp; api-contract.md "C++ natives").
//
// Every folder comes from this DLL's own path (Mods\<Core>\dlls\main.dll, checked against the install layout; never
// from Lua); every file the plan names comes from the fixed layout and what is on disk (stage/pause.hpp). Lua gives only
// mod names, checked here with the plan grammar's name rule.
//
//   <Core>_PauseStage(name, ...) -> "<n>", or nil, "changes staged" | "switch staged" | "applying" | "interrupted" |
//     "already paused" | "nothing to pause" | "file conflict" | "too many" | "data folder unknown" | "error: <why>".
//     1 to 256 strings, each [A-Za-z][A-Za-z0-9_-]{0,63}, never a stock UE4SS mod, core or ModManager, none twice
//     (without case); otherwise a Lua error "<fn>: ...". A string arrives as a C string (LuaMadeSimple's get_string): its
//     part before a NUL byte is the name checked; core.pause refuses a NUL byte before calling this.
//   <Core>_PauseEnable() -> "<n>", "<missing>", or nil, "not paused" | "record unreadable" | "data folder unknown" | the refusals
//     above.
//   <Core>_PauseSwitch(name, on) -> "<n>", or nil, "changes staged" | "switch staged" | "applying" | "interrupted" |
//     "nothing to switch" | "file conflict" | "data folder unknown" | "error: <why>" (story 68). One string [A-Za-z][A-Za-z0-9_-]{0,63}
//     (the part before a NUL byte), never a stock UE4SS mod, core or ModManager, and a boolean; otherwise a Lua error
//     "<fn>: ...". Stages one mod's switch (plan kind mod-off or mod-on, no pause record); a mod the pause record lists
//     is refused ("error: ..."). n: the plan's operations.
//   <Core>_PauseStatus() -> paused, count, mods, staged (four strings; pause.hpp).
// Enable and Status take no arguments ("<fn>: takes no arguments"). Faults never pass the boundary (guarded()). Neither
// starts the helper: the caller does (core.apply.start), as after a catalog stage.
#include <atomic>
#include <format>
#include <string>

#include "core_config.hpp"
#include "core_shared.hpp"
#include "pause.hpp"
#include "restart.hpp"
// After the UE4SS headers (core_shared.hpp), so their own Windows setup wins.
#include "stage/pause.hpp"

namespace core_native::pause
{
    const std::string g_fn_stage = std::string{CORE_NAME} + "_PauseStage";
    const std::string g_fn_enable = std::string{CORE_NAME} + "_PauseEnable";
    const std::string g_fn_status = std::string{CORE_NAME} + "_PauseStatus";
    const std::string g_fn_switch = std::string{CORE_NAME} + "_PauseSwitch";

    namespace
    {
        void no_args(const Lua& lua, const std::string& fn)
        {
            if (lua.get_stack_size() != 0) throw ArgError(std::format("{}: takes no arguments", fn));
        }
        Result nil_reason(std::string why)
        {
            Result r;
            r.kind = Result::Kind::NilText;
            r.text = std::move(why);
            return r;
        }
        Result texts(std::vector<std::string> t)
        {
            Result r;
            r.kind = Result::Kind::Texts;
            r.texts = std::move(t);
            return r;
        }
        // At most 64 printable bytes of a caller's value.
        std::string echo(std::string_view s)
        {
            std::string out;
            for (const unsigned char c : s.substr(0, 64)) out += (c >= 0x20 && c <= 0x7E) ? static_cast<char>(c) : '?';
            if (s.size() > 64) out += "...";
            return out;
        }
        bool ieq(std::string_view a, std::string_view b)
        {
            if (a.size() != b.size()) return false;
            for (size_t i = 0; i < a.size(); ++i)
            {
                auto lo = [](char c) { return (c >= 'A' && c <= 'Z') ? static_cast<char>(c - 'A' + 'a') : c; };
                if (lo(a[i]) != lo(b[i])) return false;
            }
            return true;
        }
        std::string reason_of(const core_stage::pause::Outcome& o)
        {
            if (o.outcome == "error") return "error: " + echo(o.message);
            return o.outcome;
        }
    } // namespace

    int l_stage(const Lua& lua)
    {
        return guarded(lua, g_fn_stage, [&] {
            const std::string& fn = g_fn_stage;
            constexpr size_t max = core_stage::pause::k_max_names;
            const int n = lua.get_stack_size();
            if (n < 1 || n > static_cast<int>(max)) throw ArgError(std::format("{}: expected 1 to {} mod names, got {}", fn, max, n));
            std::vector<std::string> names;
            // Arguments are taken from the bottom of the stack: each read removes argument 1.
            for (int k = 1; k <= n; ++k)
            {
                if (!lua.is_string(1)) throw ArgError(std::format("{}: argument {} must be a string, got {}", fn, k, describe_first_arg(lua)));
                const std::string name{lua.get_string(1)};
                if (!core_stage::is_name(name)) throw ArgError(std::format("{}: argument {} is not a mod name: '{}'", fn, k, echo(name)));
                if (core_stage::is_stock_mod(name)) throw ArgError(std::format("{}: argument {} ({}) is a stock UE4SS mod", fn, k, name));
                if (ieq(name, CORE_NAME) || ieq(name, "ModManager")) throw ArgError(std::format("{}: argument {} ({}) is never paused", fn, k, name));
                for (const auto& other : names)
                    if (ieq(other, name)) throw ArgError(std::format("{}: argument {} ({}) is listed twice", fn, k, name));
                names.push_back(name);
            }
            core_stage::Layout layout;
            restart::Guard guard;
            if (!restart::own_layout(layout)) return nil_reason("data folder unknown");
            const auto o = core_stage::pause::run_pause(layout, names);
            if (o.outcome != "ok")
            {
                logf("pause: not staged: {}: {}", o.outcome, o.message);
                return nil_reason(reason_of(o));
            }
            for (const auto& d : o.details) logf("pause: {}", d);
            logf("pause: staged n={} txn={}", o.count, o.txn);
            return texts({std::to_string(o.count)});
        });
    }

    int l_enable(const Lua& lua)
    {
        return guarded(lua, g_fn_enable, [&] {
            no_args(lua, g_fn_enable);
            core_stage::Layout layout;
            restart::Guard guard;
            if (!restart::own_layout(layout)) return nil_reason("data folder unknown");
            const auto o = core_stage::pause::run_enable(layout);
            if (o.outcome != "ok")
            {
                logf("pause: enable not staged: {}: {}", o.outcome, o.message);
                return nil_reason(reason_of(o));
            }
            for (const auto& d : o.details) logf("pause: {}", d);
            logf("pause: enable staged n={} missing={} txn={}", o.count, o.missing, o.txn);
            return texts({std::to_string(o.count), std::to_string(o.missing)});
        });
    }

    int l_switch(const Lua& lua)
    {
        return guarded(lua, g_fn_switch, [&] {
            const std::string& fn = g_fn_switch;
            const int n = lua.get_stack_size();
            if (n != 2) throw ArgError(std::format("{}: expected 2 arguments (name, on), got {}", fn, n));
            // Arguments are taken from the bottom of the stack: each read removes argument 1.
            if (!lua.is_string(1)) throw ArgError(std::format("{}: argument 1 (name) must be a string, got {}", fn, describe_first_arg(lua)));
            const std::string name{lua.get_string(1)};
            if (!core_stage::is_name(name)) throw ArgError(std::format("{}: argument 1 is not a mod name: '{}'", fn, echo(name)));
            if (core_stage::is_stock_mod(name)) throw ArgError(std::format("{}: argument 1 ({}) is a stock UE4SS mod", fn, name));
            if (ieq(name, CORE_NAME) || ieq(name, "ModManager")) throw ArgError(std::format("{}: argument 1 ({}) is never switched", fn, name));
            if (!lua.is_bool(1)) throw ArgError(std::format("{}: argument 2 (on) must be a boolean, got {}", fn, describe_first_arg(lua)));
            const bool on = lua.get_bool(1);
            core_stage::Layout layout;
            restart::Guard guard;
            if (!restart::own_layout(layout)) return nil_reason("data folder unknown");
            const auto o = core_stage::pause::run_switch(layout, name, on);
            if (o.outcome != "ok")
            {
                logf("pause: switch not staged: {}: {}", o.outcome, o.message);
                return nil_reason(reason_of(o));
            }
            for (const auto& d : o.details) logf("pause: {}", d);
            logf("pause: switch staged name={} on={} ops={} txn={}", name, on, o.count, o.txn);
            return texts({std::to_string(o.count)});
        });
    }

    int l_status(const Lua& lua)
    {
        return guarded(lua, g_fn_status, [&] {
            no_args(lua, g_fn_status);
            core_stage::Layout layout;
            restart::Guard guard;
            if (!restart::own_layout(layout)) return texts({"false", "0", "", "none"});
            const auto s = core_stage::pause::status(layout);
            std::string mods;
            for (const auto& m : s.mods) mods += (mods.empty() ? "" : ",") + m;
            static std::atomic<bool> warned{false};
            if (!s.readable && !warned.exchange(true)) logf("pause: paused.txt can't be read; ENABLE MODS answers \"record unreadable\"");
            return texts({s.paused ? "true" : "false", std::to_string(s.mods.size()), mods, s.staged});
        });
    }
} // namespace core_native::pause
