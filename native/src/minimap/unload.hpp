// Core's HUD minimap row (architecture review 2026-12-20, story 77): what shutdown does once the detour is removed and a
// call may still be inside the hook. Header-only, no UE4SS, shared by core's DLL (minimap.cpp) and the test exe
// (minimap_cli.cpp), so the timeout branch can be driven without the game.
#pragma once

#include <atomic>
#include <string>

namespace core_native::minimap
{
    // The outcome of waiting for the calls inside the hook.
    struct UnloadWait
    {
        int remaining = 0;    // g_inflight after the wait
        bool free_detour = true; // false: the detour must leak (a call is still inside it)
        std::string error;    // the one ERROR line to log (without the "ERROR minimap: " prefix) when leaking, else empty
    };

    // Waits up to `max_ms` rounds of `sleep_one()` (1 ms in the DLL) for `inflight` to reach 0. If it is still above 0, the
    // detour is not freed (freeing it under a running call crashes the game) and the error line names the count.
    template <class SleepFn>
    inline UnloadWait wait_inflight(const std::atomic<int>& inflight, int max_ms, SleepFn&& sleep_one)
    {
        for (int i = 0; i < max_ms && inflight.load(std::memory_order_acquire) > 0; ++i) sleep_one();
        UnloadWait w;
        w.remaining = inflight.load(std::memory_order_acquire);
        if (w.remaining > 0)
        {
            w.free_detour = false;
            w.error = "the hook was still in use after " + std::to_string(max_ms) + " ms (" + std::to_string(w.remaining) +
                      " call(s) inside); the detour is kept, not freed, so a call in flight does not run freed code";
        }
        return w;
    }
} // namespace core_native::minimap
