### Fixed

- A map built for marker classes older than the ones Nucleus ships no longer closes the game while its level loads. Nucleus has a map floor (`mod.json` `compat.mapFloor`, 0.56.0): a map mod whose `dependsOn` minimum for Nucleus is below it, or above the running version, or missing or unreadable, is not offered in Create World or Next Location, the title menu says why, and its level is stopped from loading (new natives `Nucleus_MapGuard` / `Nucleus_MapGuardTake`). `unreal/map-floor.ps1` fails the tests when a marker class layout changes without the floor raised.
  The start notice about such a map no longer hides or delays the message of a join that failed for another reason.
  For players: a map that was made for an older Nucleus no longer crashes the game. It isn't listed, and the title menu tells you to install a newer version of the map. Maps made before this version need an update.
