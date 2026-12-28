### Fixed

- Polar Night: Create World's Expedition, Crew, Enemies and Supplies tabs no longer flash grey while the pointer moves, and the selected tab gets no plate when the pointer is elsewhere. The game's menu class rewrites the tabs' button brushes, so the plate is now the button's `BackgroundColor` over plain white brushes, updated every frame while the screen is open (`core.ui.game.worldTabs`).
  For players: the tabs on Create World stay still in the Polar Night theme; only the tab you point at or move to lights up.
