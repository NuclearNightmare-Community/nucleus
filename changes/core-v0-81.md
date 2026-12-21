### Changed
- Core saves the settings of every mod and the answers to the unverified-version check through one crash-safe write (`util.atomicWrite`: write a temporary file, read it back, keep the old file as `.bak` until the new one is in place). The unverified answers used to be saved by deleting the old file and then renaming the new one, so a game kill between the two lost them; now the next start finds the old or the new answers. File names and formats are unchanged, so existing saves load as before.

For players: your answers to "this mod was not tested with this game version" survive the game being closed or crashing while they are being saved.
