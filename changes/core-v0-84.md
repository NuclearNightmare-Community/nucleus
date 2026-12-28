### Added

- `core.world`: `get()` tells a mod its role and the level it is in (the level's package path), and `watch(fn)` calls `fn(role, map)` once for every loaded world, the current one included; `unwatch(id)` stops it (features `world`, `world.get`, `world.watch`, `world.unwatch`).
- `core.alive(value)`: tells whether a value is a live game object (feature `alive`).

For players: nothing changes. This is for mod authors only.
