### Fixed

- `core.has` now answers true for every function on the api table. The hand-kept feature list had lagged behind it, so `core.has("pause.switch")` and the functions of `core.settings`, `core.apply`, `core.fs`, `core.input`, `core.restart`, `core.fn`, `core.catalog`, `core.clock` and the older `core.ui` modules (`ui.button.create`, `ui.list.create`, `ui.screen.open`, ...) returned false. The 125 missing names are added; no name is renamed or removed. A unit test builds the api table through `connect` and fails on any function path `core.has` does not know, so a new function can't be left out again.

For players: nothing changes in game.
