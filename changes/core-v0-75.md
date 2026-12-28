### Fixed

- The first drop-down list, game choice list or confirm of a session is ready for a click outside from the click that opens it: the `Nucleus_OnBackdrop` hook is registered and the confirm card's material loaded on a UI tick, outside any hook, as soon as a drop-down, button or checkbox exists (`ui/screen.lua`). Before, the hook waited for the next UI tick after the open (60 to 450 ms), and a Nightmare confirm could show the flat card first.
  For players: the first list of a session closes at once on a click outside it.
