### Changed
- Core's Lua keeps one copy of its small helpers (`lua/pkg/util.lua` and `lua/pkg/native.lua`) instead of one per file: the first-line, quote, off-game-thread, native-call, count, try and game-thread loop helpers, and the liveness check. Every liveness check in core's services and map now shares one implementation: a value is alive only when it is a UE4SS object of a known type, valid, and not marked for garbage collection (core.net's and the host/player checks accept a few more wrapper types than before). A unit test fails when a copy comes back.

### Fixed
- The title-screen mod name, the map choice and the unverified-version footer check that a value is an object before asking the game whether it is alive; the other liveness checks already did.

