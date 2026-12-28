### Fixed

- A drop-down's list is drawn by the click that opens it, after a garbage collection too: the list and option widget classes and every asset the open list draws are now referenced by the game instance (new native `Nucleus_Keep`; `ui/dropdown.lua`). Before, a collection unloaded them, the list opened empty until the next UI tick, a second click closed it and keyboard or pad focus was lost.
  For players: drop-down lists open at once every time.
