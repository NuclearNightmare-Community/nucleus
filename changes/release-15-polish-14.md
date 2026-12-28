### Fixed

- The help line on Create World's World Settings now covers the game's own rows and SAVE WORLD PRESET: it shows their help for the hovered or focused row, and their "?" popups are hidden while the line is there (`ui/game/helprows.lua`).
  For players: with a mod that adds a help line, every row on World Settings now explains itself in that line, the game's own rows included.
- World Settings no longer leaves a blank band above CONFIRM WORLD SETTINGS under a restyled screen: the list was padded for a footer the game now stacks below it (`ui/game/look.lua` `fit`).
  For players: the World Settings list is taller, without the empty space above CONFIRM WORLD SETTINGS.
