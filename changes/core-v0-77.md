### Fixed

- Native unload no longer frees a hook that is still in use, and no longer fails silently (core story 77, from the architecture review 2026-12-20). If a call is still inside the minimap lookup's hook 500 ms after the detour is removed, core logs one `ERROR minimap:` line naming the count and keeps the detour (a leak on purpose, like the failed-unhook branch) instead of freeing it. A fault while the tab keys are disarmed, and in the intercept tick callback, is now logged once instead of swallowed. No other behaviour changes. New minimap test cases drive the timeout branch.
