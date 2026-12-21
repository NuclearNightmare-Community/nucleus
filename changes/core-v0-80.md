### Changed
- Core's Lua keeps one copy of its small helpers (`lua/pkg/util.lua` and `lua/pkg/native.lua`) instead of one per file: the first-line, quote, off-game-thread, native-call, count, try and game-thread loop helpers, and the liveness check. The three liveness checks now agree: a value is alive only when it is a real game object, valid, and not marked for garbage collection. A unit test fails when a copy comes back.

### Fixed
- The liveness checks in the title-screen mod name, the map choice and the unverified-version footer no longer pass a non-object value to the game's own check.
