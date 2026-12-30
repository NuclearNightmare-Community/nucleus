# Changelog

All notable changes to Nucleus are recorded here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/). From 0.5.0 a dependent's `need` and `dependsOn` are minimum versions (`>=0.5.0`), so a newer Nucleus never asks dependents to raise them. Up to 0.3.0, below 1.0.0 a dependent connected only to the same minor version (`need = "0.3.0"` accepted 0.3.x).

## [Unreleased]

## [0.58.0] - 2026-12-30

### Added

- `core.world`: `get()` tells a mod its role and the level it is in (the level's package path), and `watch(fn)` calls `fn(role, map)` once for every loaded world, the current one included; `unwatch(id)` stops it (features `world`, `world.get`, `world.watch`, `world.unwatch`).
- `core.alive(value)`: tells whether a value is a live game object (feature `alive`).

For players: nothing changes. This is for mod authors only.
- `style.shadow = true` on `core.ui.text` and `core.ui.image`: a dark shadow behind the text or icon, off by default and drawn only in the Nightmare theme (features `ui.text.shadow`, `ui.image.shadow`).

For players: mods that ask for it get HUD text and icons that stay readable over a bright sky or snow.

### Changed

- Every `core.ui` function refuses more arguments than it documents, with one error naming the function and the count; before, most ignored them. An explicit `nil` counts. For mod authors: a call that passed too much used to work and now raises. Look for a last argument that returns two values (`text.set(h, s:gsub(a, b))`: put it in parentheses), a parameter passed on as `nil`, and a `core.ui` function handed over as a callback that gets more arguments. The API reference and `types/nucleus.d.lua` mark the functions that exist for tests and diagnostics `Unsupported:`.
  For players: nothing changes.

### Fixed

- The first drop-down list, game choice list or confirm of a session is ready for a click outside from the click that opens it: the `Nucleus_OnBackdrop` hook is registered and the confirm card's material loaded on a UI tick, outside any hook, as soon as a drop-down or another element with a callback exists (button, checkbox, choice, row, slider, text box, notice, filter line; `ui/screen.lua`). The registration is now logged at info level. Before, the hook waited for the next UI tick after the open (60 to 450 ms), and a Nightmare confirm could show the flat card first.
  For players: the first list of a session closes at once on a click outside it.
- Map setup: a Generator marker with an empty `Equipment` list is no longer refused. It spawns, can be run, and drives whatever `Lights` and `Doors` it lists, or nothing. One whose `Equipment` named only levers the lever pick left out now also spawns when it has lights or doors.

For players: a map's generator that only powers lights or doors now appears, so those lights start off and those doors locked until you run it.
- Polar Night draws an unticked check box's frame in `dim` instead of `control-frame`, in Nucleus windows and on the game's own check boxes: 3:1 or more on every face, the focused row's band included (design language ticket 56).

For players: in Polar Night, empty check boxes are easier to see, also on the highlighted row.
- Under Polar Night and Midnight Sun, the game's own check boxes (Create World's World Settings, and those in other game
  windows Nucleus restyles) are drawn with Nucleus's flat check box icons and accent, not with the game's red fill. Nightmare
  and Auto keep the game's boxes.

For players: the game's ticked check boxes no longer show red in Polar Night and Midnight Sun; they use the accent colour.
- The help line's text is drawn in the theme's text colour, on game screens and in mod windows. It used to be dim grey and hard to read under Polar Night (design language ticket 47).
- A game screen's help line now takes the new theme's font and colour when the Theme setting is changed while the screen is open.

For players: the help line at the bottom of a screen or window is easier to read in the Polar Night theme, and on game screens it now follows a theme change.
- Polar Night, keys mode: a labelled dimmed or selected button in a row now shows the accent frame (accent-ink on a selected one) instead of its old focus look, and a labelled faceless button (background and hover "none") in a row no longer gets the solid cyan chip: nothing extra in a list row, whose band and bar mark it, or the frame elsewhere. For players: moving with the keyboard or a controller no longer paints a solid cyan block behind a mod's name in the list.
- A drop-down in a window opened during a match (or in the lobby, or over the pause menu) now opens its list: the list opens over whatever its window is over. It used to log `its list could not open: ... the title-screen menu is not open` (design language ticket 55).

For players: drop-downs in mod windows opened during a match now open.
- A map built for marker classes older than the ones Nucleus ships no longer closes the game while its level loads. Nucleus has a map floor (`mod.json` `compat.mapFloor`, 0.56.0): a map mod whose `dependsOn` minimum for Nucleus is below it, or above the running version, or missing or unreadable, is not offered in Create World or Next Location, the title menu says why, and its level is stopped from loading (new natives `Nucleus_MapGuard` / `Nucleus_MapGuardTake`). `unreal/map-floor.ps1` fails the tests when a marker class layout changes without the floor raised.
  The start notice about such a map no longer hides or delays the message of a join that failed for another reason.
  For players: a map that was made for an older Nucleus no longer crashes the game. It isn't listed, and the title menu tells you to install a newer version of the map. Maps made before this version need an update.
- `core.ui.game.worldTabs`: LB/RB and Q/E on Create World's World Settings now move keyboard and controller focus with the tab: from a tab button to the shown tab's button, from a setting to the new tab's first setting. For players: the highlight follows the tab you switch to, instead of staying on the old tab or on a setting you can no longer see.

## [0.57.1] - 2026-12-27

### Fixed

- Polar Night: a disabled standard or primary button's label is drawn in its state's token (`disabled`, on a primary button `placeholder`; at least 3:1 on its face). Slate draws the text of a disabled widget at 0.45 of its alpha, which left it at about 1.8:1; the theme now gives the button a foreground that draws as the token (`theme.disabledForeground`, `buttonStyle.*.disabled.foreground`).
  For players: the text on greyed-out buttons in the Polar Night theme is readable again.
- The help line on Create World's World Settings now covers the game's own rows and SAVE WORLD PRESET: it shows their help for the hovered or focused row, and their "?" popups are hidden while the line is there (`ui/game/helprows.lua`).
  For players: with a mod that adds a help line, every row on World Settings now explains itself in that line, the game's own rows included.
- World Settings no longer leaves a blank band above CONFIRM WORLD SETTINGS under a restyled screen: the list was padded for a footer the game now stacks below it (`ui/game/look.lua` `fit`).
  For players: the World Settings list is taller, without the empty space above CONFIRM WORLD SETTINGS.
- A drop-down's list is drawn by the click that opens it, after a garbage collection too: the list and option widget classes and every asset the open list draws are now referenced by the game instance (new native `Nucleus_Keep`; `ui/dropdown.lua`). Before, a collection unloaded them, the list opened empty until the next UI tick, a second click closed it and keyboard or pad focus was lost.
  For players: drop-down lists open at once every time.
- Polar Night: Create World's Expedition, Crew, Enemies and Supplies tabs no longer flash grey while the pointer moves, and the selected tab gets no plate when the pointer is elsewhere. The game's menu class rewrites the tabs' button brushes, so the plate is now the button's `BackgroundColor` over plain white brushes, updated every frame while the screen is open (`core.ui.game.worldTabs`).
  For players: the tabs on Create World stay still in the Polar Night theme; only the tab you point at or move to lights up.

## [0.57.0] - 2026-12-27

### Added

- Catalogs added by URL, in core's native part (catalogs-by-url story 3, CAP-1, CAP-2, CAP-3 and CAP-5; native, Lua and docs, no UI yet). A player can add a third-party catalog by its HTTPS URL and core pins its key. New natives `Nucleus_CatalogList()`, `Nucleus_CatalogPreview(url)`, `Nucleus_CatalogAccept(previewJob)` and `Nucleus_CatalogRemove(id)`, and `Nucleus_CatalogRefresh([id])` (no id is the official catalog, unchanged; an added catalog's key id refreshes that one), with `core.catalog.list`, `preview`, `accept`, `remove` and `refresh(id)`. Added catalogs live under `ue4ss/NucleusData/catalogs/` (`store.json` of at most 64 KiB and 16 entries, per catalog a state file, its last verified copy and its icon). A preview fetches the catalog and verifies it against the key its own schema 3 `catalog` block names (so the index can only be self-signed), shows name, owner, key, serial and package count, and keeps nothing on disk; accept re-fetches and verifies with exactly the previewed key and writes the entry. From then on only that key verifies the catalog's `index.json` and `revoked.json` (its revoked list applies to its own entries only); another key is `re-keyed` on refresh or `key-changed` on accept, named by the catalog, and the earlier copy is not used. There is no rotation: remove and add again. The official catalog's URL, keys and endpoints stay compiled and untouched (it has no remove, and a catalog that declares the official name or icon is listed without the official flag, which only the compiled record sets). An added catalog's package, screenshot and icon urls may be on any https host (the "under the id's repo" rule stays the official catalog's); limits are today's. Its icon (at most 64 KiB, square, 16 to 128 pixels, size, SHA-256 and PNG header checked) is kept under `icons/<sha256>.png`. The verifier reads index schema 3 on the official path too (the block is validated, its key not compared). A URL is refused before any fetch unless it is `https://<host>[:port]/<path>/` of at most 256 bytes without user info, query or fragment and not the official catalog's; a corrupt store is refused and left alone. Bad input raises `<fn>: <problem>`; bad-input cases `cat-list*`, `cat-preview-*`, `cat-accept-*`, `cat-remove-*` and `cat-refresh-*`. The key id of a catalog is the verifier's (bytes 2-9 of the key in file order; minisign's `.pub` comment shows them reversed). `Nucleus_CatalogRefresh` and `core.catalog.refresh` now take an optional id: with no argument they are the official catalog's refresh as before, a first argument that is not a 16-hex-digit id string is refused (`bad arguments` from the wrapper, a raised `<fn>: argument 1 (id) ...` from the native; more than one argument raises from the native), where an argument used to be ignored by the wrapper. New job outcomes for catalogs added by URL: `re-keyed` (refresh signed by another key), `key-changed` (accept signed by another key than the previewed one) and `changed` (accept whose name or owner differs from the preview's). `list()` shows name and owner as accepted; a refresh payload carries the current text. A URL over 1024 bytes is refused by the Lua wrapper, one over 256 bytes after trimming by the native part. A wrong job number or a fixable refusal does not discard the pending preview. For players: none yet, the Mod Manager adds the catalogs screen in its own change.
- `core.ui.confirm.open{ cancel = false }` (design language v1 story 42): a one-button confirm for a dialog that only informs (Mod Manager's full-description box uses it, spec-mod-manager-v2 story 20). Only the confirm button is drawn (its label, e.g. `CLOSE`) and focused; the button, Enter / A, B / Escape, a click outside and `close()` all run `onConfirm` (optional then) once; `onCancel` is refused with `cancel = false`; the hint bar shows one entry, ESC CLOSE. `cancel` of a type other than string, nil or false now raises a clear error, and `onConfirm` is required with a cancel button as before. Without `cancel = false` nothing changes. Lua only, no pak change.
- A click anywhere on a row of a list with a side panel selects it, and Polar Night's selection bar no longer touches the row's first control (design language v1 story 41, CAP-17, C24). Story 33 selected a row only through a click on one of its controls; a click on a row's tile, version text or empty part selected nothing, and the 2-unit bar sat against the first control. The row Blueprint gets an `OnMouseButtonUp` override (left button) that calls a new `<Core>_OnRowClick` (returns Unhandled), post-hooked in Lua: it selects the row through `F.used` like a control's click, bound to the row drawn (a stale, recycled, removed or foreign row is ignored, counted), only in the top window, never while the list is frozen, for lists with `side` only. A press that becomes a drag still drags and never fires the row click (the drag's own pickup focus is unchanged); a click on a control is still the control's. In a flat theme with a selection bar, a side list's rows start their content 8 units in from the left edge (`Outer`'s slot padding, `max(0, 8 - listRowPadX)`; the bar moves to the row's true left edge by a negative left padding on `SelBar`'s slot); heights are unchanged and Nightmare has no inset. Needs a new pak: on an old one a click on a control selects as before, with one WARN. For players: in Mod Manager, clicking anywhere on a mod's row (its icon, version or empty part) selects it, and the highlight bar in Polar Night no longer touches the first checkbox or icon (needs a new pak).
- `core.ui.game.worldTabs.setMarker(handle, id, on)` (release 15 polish story 9, feature `ui.game.worldTabs.marker`): the changed marker on one of Create World's own tabs, an 8-unit dot in the theme's `custom` colour in a column left of the tab's label (DESIGN C25), in every theme. Core adds an Image widget to the Overlay that holds the tab's label, centred in the marker column just left of the label's text (the label itself is not touched, so its text stays centred like the other tabs'); it follows a text change such as a badge, takes the new theme's colour on a theme change, and goes with `setMarker(h, id, false)`, `remove`, a closed screen and at unload. Hovering a tab or a button on Create World was checked for the reported highlight flicker (eight samples of every tab's label ink with the pointer resting on a tab, in the VM, in four runs): none seen, so no hover change is made. For players: nothing yet; Custom Game Settings will show the dot on a tab that holds a changed setting. `setBadge` still works and draws its text suffix. Bad input (a non-handle, an unknown id, a non-boolean, extra arguments) raises `game.worldTabs.setMarker: ...`; bad-input cases `wt-setmarker-*`. For players: nothing yet; Custom Game Settings will show the dot on a tab that holds a changed setting.
- Window zones (design language v1 story 2, CAP-16): a panel window is now fixed zones and one scrolling body. The tab bar and the footer (help line and key-hint bar) sit on a zone face, a divider rule separates each from the body, and under a help line a fainter separator sits between it and the hint bar; a window with no help line has the hint bar alone on its face under the divider, and a window with no tabs has no tab bar zone. The face is the new theme colour `color.zone` (Polar Night `#141618`, the sunken colour; Nightmare the game's separator tint, white at 8%, not Nightmare's near-black sunken); new `theme.zone` tokens hold the banner's lines and height and the body's scroll padding. The banner area's notice is a fixed zone of three lines (`theme.zone.bannerH`, the same height whatever the text) and a longer text ends in an ellipsis and "more"; an overflowing body ends in scroll padding, so its last row scrolls fully clear of the footer divider; the scrollbar stays as tall as the body only. `WBP_NucleusScreen` gains the widgets `CardStack`, `FooterBox`, `FooterCol`, `FooterRule`, `FooterFace`, `TabStack` and `TabFace` (Lua tints them with the widgets' own setters, no new function; an older pak logs one WARN and keeps the old look). Dependents' windows get the zones through core with no change of their own. For players: windows now show their tab bar and footer on a darker band with a line between them and the list, and a long banner is cut at three lines.
- `labels` for an enum setting in `mod.json` (core story 72): an object mapping a value to the text a settings screen shows, so a choice reads `Polar Night` instead of `Polar-night`. Core validates it with the other declaration keys (enum only; each label 1 to 64 bytes without control characters; a key that is not one of `values`, or a bad label, is dropped with one `WARN settings: <folder>: setting '<key>': label for '<value>' dropped: <why>` and the setting is kept; `labels` on a setting that isn't an enum, or not an object, is ignored with one WARN) and `core.settings.describe` returns it as `labels` after `values`. The stored value and `onChange` are unchanged; a value without a label is shown as its Title Case. Nucleus's own `theme` (Auto, Nightmare, Polar Night) and `unverified` (Ask, Allow, Block) declare labels. For players: Configure shows `Polar Night` for the Theme choice once the Mod Manager adopts it (Mod Manager v2 story 17).
- `core.fs.list(kind [, sub])` and `core.fs.path(kind)`: a read-only look at the game's Saved logs and crashes, and the Saved and Desktop paths (core story 67, feature `fs`). Lua can list only the game folder, but Mod Manager's problem report (Mod Manager v2 story 15) needs the previous session's `Saved/Logs/NuclearNightmare-backup-<timestamp>.log` and the newest `Saved/Crashes/UECC-Windows-<32 hex>_0000` folder, whose names can't be guessed and which live outside the game folder. The natives `Nucleus_ListDir(kind [, sub])` and `Nucleus_Path(kind)` take no path from Lua: `kind` is `saved-logs` or `saved-crashes` for a listing (at most 64 entries `{ name, isDir, size, mtime }`, newest write first, so the 64 are the newest; `sub` is one name from a listing of the same kind, one level into a crash folder, else a clean error), and `saved`, `saved-logs`, `saved-crashes` or `desktop` for a path (the shell's real Desktop, OneDrive-redirected included). Saved is derived like the engine does (`-userdir=<dir>` gives `<dir>\Saved`, else `%LOCALAPPDATA%\NuclearNightmare\Saved`) and the `bad-input` scenario compares it with the engine's own `GetProjectSavedDirectory`. Nothing is written, deleted or read from a file, and links are never followed or listed. Desktop is a path kind only, never listed: a deliberate narrowing of Mod Manager v2 story 15's proposal (`Nucleus_ListDir("desktop")`), because that story only writes its report to the Desktop and listing a player's Desktop is more than it needs. For players: none yet, the Mod Manager's problem report uses it in its own change.
- `core.pause.switch(name, on)`: turn one mod with paks off or on at the next start, apart from the global pause (core story 68). A mounted pak can't be renamed while the game runs, so the change is staged for the apply helper like a pause: the plan gains the kinds `mod-off` and `mod-on` (the same `modstxt` and `rename` lines as a pause and an enable, for exactly one mod, and no `pauserec`), and the helper renames the paks and edits `mods.txt` in one transaction that rolls back on failure. `core.pause` returns `{ ops = n }` or `nil, reason` (`"changes staged"`, `"switch staged"`, `"applying"`, `"interrupted"`, `"nothing to switch"`, `"file conflict"`, `"bad name: ..."`, `"bad on: a boolean is needed"`, `"error: ..."`). The native `Nucleus_PauseSwitch(name, on)` derives every path from the install layout and what is on disk (`Content/Paks/<Name>_P.pak`, `Content/Paks/LogicMods/<Name>.pak`, `Mods/<Name>/enabled.txt`, the `mods.txt` line), never from the name, and refuses core, the Mod Manager and stock UE4SS mods. It works while a global pause exists, never touches `paused.txt`, and refuses a mod the pause record lists. `core.pause.status().staged` can now be `"mod"`. For players: none yet, the Mod Manager adopts it in its own change (turning off maps and other mods that include paks).
- Install, update and revoke by source catalog (catalogs-by-url story 4, CAP-7, CAP-8 and CAP-9; native, Lua and docs, no UI yet). Core records which catalog each mod was installed from (`NucleusData/sources.json`, written by the stage job before it touches the plan) and `core.catalog.installed()` lists the mods with their source, its state (`official`, `ok`, `unreachable`, `re-keyed`, `rejected`, `removed`, `unknown`) and whether updates may come from it. `core.catalog.stage` takes a `catalog` per entry, and `download`, `icon` and `unstage` an optional third argument: a pair resolves against that catalog's index only, an installed mod is updated only from the catalog it came from and only while that catalog is `ok` (`wrong-source`, `catalog-unavailable`), and core and the Mod Manager come only from the official catalog (`not-official`). A mod from a removed, unreachable or re-keyed catalog stays installed and running, loses only its updates, and can still be uninstalled from `installed.txt`. `core.catalog.resolve` works out the install order: a dependency from the mod's own catalog first, then the official one, and a dependency in neither refuses the install with a report. A mod installed before the record existed is read as official. The new entry points have `bad-input` cases (`Nucleus_CatalogInstalled`, the catalog argument of download, icon, stage and unstage).
- Lobby sync across catalogs (catalogs-by-url story 6, CAP-10; Nucleus half, no UI yet). The host's mod list (`HostMods`) names the added catalog a mod was installed from: an entry ends in `#<KEYID>` (the 16 upper-case hex digits of the catalog's key id, from core's own `sources.json` record); official mods carry no tag and read as before. An older client rejects a tagged entry (one reject line), so it does not see that mod in the host's list; the tag also shows the key ids of the host's added catalogs to every client in the lobby (public key ids, an accepted trade-off). `core.net.hostMods()` items gain an optional `catalog`. New `core.catalog.lobbyLookup(entries[, states])` classifies the host's entries against the player's own accepted catalogs: official or accepted catalogs are `syncable` through the existing `stage(id, version, catalog)`; a catalog the player has not added is only reported (`source = "untrusted"`, its key id as plain text) and never added, fetched or installed. A malformed tag drops its entry and keeps the rest; 32 entries with tags stay within the 8,192 byte lobby value. The new entry point has `bad-input` cases and the feature `catalog.lobbyLookup`.

For players: a lobby host's mods from a third-party catalog can be told apart from official ones; the sync button comes with the Mod Manager story that uses this.

### Changed

- The help line is exactly one line (design language v1 story 2, DESIGN C36 `help-lines: 1`; user decision 2026-12-18): `theme.help.lines` is 1 (was 2) and `theme.help.height` is one line of the help font plus `padY` above and below it, the same in both themes and for every window and game screen that has a help line (`HL.fit` cuts to one line ending in an ellipsis and "more"). `HL.fit` takes an optional suffix (default unchanged, three dots). For players: a long row help now ends in an ellipsis and "more" after one line instead of two lines.
- A labelled button on the Journal (a dependent's `core.ui.button` with a Journal `place`, such as Waypoints' MARK ALL and CLEAR ALL) now wears the look and size of the game's own Hide minimap button in every theme (release 15 polish story 5): its flat slate faces for normal, hover and pressed, its label font, size and colour, and its padding, read from the game's button each time the Journal opens (`ui/journalbtn.lua`), so it follows a game update. When that button can't be read (a map without a minimap, an unreadable value) the last reading is kept, or the built-in copy of the V8.3.8 values (`theme.journalButton`), with one WARN. Icon-only, dimmed, selected and own-background buttons, and buttons on other hosts, draw as before. No new option. For players: the Journal's extra buttons now look like the game's own Hide minimap button, same size and colours, in both themes.
- `Nucleus_CatalogStage` takes `(id, version, catalog)` triples (it took `(id, version)` pairs): a caller of the native itself breaks, and the only one is `core.catalog.stage`, whose entries keep `{ id, version }` and gain an optional `catalog`, so every caller of the Lua wrapper (the Mod Manager included) is not affected.
- Core's Lua keeps one copy of its small helpers (`lua/pkg/util.lua` and `lua/pkg/native.lua`) instead of one per file: the first-line, quote, off-game-thread, native-call, count, try and game-thread loop helpers, and the liveness check. Every liveness check in core's services and map now shares one implementation: a value is alive only when it is a UE4SS object of a known type, valid, and not marked for garbage collection (core.net's and the host/player checks accept a few more wrapper types than before). A unit test fails when a copy comes back.
- Core saves the settings of every mod and the answers to the unverified-version check through one crash-safe write (`util.atomicWrite`: write a temporary file, read it back, keep the old file as `.bak` until the new one is in place). The unverified answers used to be saved by deleting the old file and then renaming the new one, so a game kill between the two lost them; now the next start finds the old or the new answers. File names and formats are unchanged, so existing saves load as before.

For players: your answers to "this mod was not tested with this game version" survive the game being closed or crashing while they are being saved.

### Fixed

- Under Polar Night the hint "TYPE PRESET NAME HERE" in Create World's preset name box sits level with the text you type, in from the frame's left edge, no longer at the edge (release 15 polish story 11). The hint is its own TextBlock over the frame's whole width, so once story 10 drew the game's outer border as nothing it sat at the frame's edge while typed text sat 12 units (8 px at 720p) in. Core now pads that TextBlock's slot left and right by the typed text's own inset (the frame Button's `NormalPadding` plus the EditableText's slot padding, read as the game has them; the theme's `textboxPad.x` when they can't be read), top and bottom and the box's height unchanged. It records the whole original padding (op `pad`) and puts it back with the other restores (theme change, owner leaving, close). The session name box has no separate hint and is not touched; Nightmare and Auto keep the game's padding. Scenario checks `CSBOXINSET` and `CSBOXINSETRESTORE` measure the hint's and the text's edges to the frame's. For players: in Polar Night the preset name hint no longer touches the left edge of its box and lines up with what you type.
- Under Polar Night each of Create World's two text boxes (the preset name and the session name) shows one frame, core's, not two (release 15 polish story 10). Since V8.3.8 the game wraps each box in a Border of its own with a thin outline (`NNWorldPresetNameField` around the preset box's frame Button, `NNStartNameField` inside the session name Button_136); core's frame is drawn on the Button, so the two showed as nested boxes a few units apart (Nightmare shows only the game's, because its worn strip covers the Border). `look.lua` now draws that Border as nothing (its brush set to NoDrawType in place, the old draw type recorded as op `boxborder`) when it styles a box, and the restore (a theme change, an owner leaving, the screen's close) draws it again; the box's text, hint and caret are unchanged, and Nightmare and Auto keep the game's look. `C.CREATESERVER_LOOK.boxes[i].border` names it. Scenario checks `CSBOXFRAME`, `CSBOXHOVER` and `CSBOXRESTORE` (createserver). For players: with the Polar Night theme Create World's text boxes have one clean frame instead of a box inside a box.
- Under Polar Night the Journal's controls and printed text follow the theme (release 15 polish story 8). The game's Hide minimap button and a mod's button on the Journal (Waypoints' MARK ALL and CLEAR ALL) draw Polar Night's button (C9: flat face, frame, light label, hover and pressed faces), at Hide minimap's own height and label size; the text printed on the paper takes two new inks, `paper-ink` (`#1b2226`, headings and values) and `paper-ink-quiet` (`#3a454b`, meta lines such as DAY 0), each at least 4.5:1 on the lightest and on the worn paper (DAY 0 was faint in the screen roles, made for dark panels). The paper is unchanged. Hide minimap has no archetype (the game makes it at run time), so `look.lua` records its four brushes, both paddings and label colour and puts them back from that record on a theme change and at unload. Under Nightmare and Auto the Journal is the game's and a mod's button keeps story 5's look. `theme.gameScreen.paper`, `theme.paper` and `C.JOURNAL_LOOK.nativeButtons` are new. For players: with the Polar Night theme the Journal's buttons match the rest of Nucleus's screens and DAY 0 and the page headings are easy to read.
- Three of Nucleus's own bugs on game screens (release 15 polish story 2). (1) Under Polar Night the Create World session name box zoomed to 1.014 (the game's focus scale, held while it has focus, so also after a drop-down pick) and its left edge slipped under the window border; the hold that story 48 put on the first page's choices now covers every text box frame of the look (`holdStill`, look.lua). (2) The "Attention! This session is set to Public" dialog (`PublicMenu_C`) drew the game's worn look under Polar Night: the general restyler styled a window only after the backlog of a theme switch (every widget noticed so far, about two thousand on the title menu) was worked off; a window made while a backlog is pending now goes in front of it. (3) The pause menu's strip behind RESUME / OPTIONS / LEAVE was 600 units wide for three buttons that measure 576: its canvas slot is now set to the buttons' measured width on the first ticks after the menu opens (`pausePanel`, a fix-only screen in `C.FIX_SCREENS`, so the general restyler still styles the pause menu). The game's own borders and CONFIGURE stay as the game draws them. Scenario checks `CSBOXHOLD`, `CSPUBLOOK` (createserver) and `PMFIT` (pausemenu). For players: with Polar Night the session name box no longer zooms or clips, the Public warning looks like the rest of Create World, and the pause menu's panel ends at its buttons.
- A game screen Nucleus restyles (Create World first) now shows in the theme on its first frame, with no second pass (release 15 polish story 6). It was found only on core's 100 ms tick (created to restyled 66-113 ms in the VM, then one 21-55 ms tick), so the first frames drew the game's look; and a second restyle ran about 1.1 s after every open, because the tree signature counted Nucleus's own picker drop-downs (16 widgets, added a few hundred ms later) as buttons the game had added. Now the NotifyOnNewObject record schedules game-thread steps one tick apart (`GL._early`: the frame styling, the pickers in passes of about 8 ms, the fit) while the 100 ms tick leaves that screen to them; the signature (`findByClass`) ignores Nucleus's own drop-downs (`C.DROPDOWN_SHORT`); and the pickers are tried on every sync while they are being drawn (`GP_EAGER`), not every fifth. VM, Create World under Polar Night: created to styled 113-129 ms before, 44-65 ms after (the first frame the log samples is already styled; pickers drawn at +50-82 ms, were 141 ms or more); no `partial: entriesChanged` or `cardsChanged` pass after an open; longest frame gap in the first 500 ms 76 ms before, 32 ms after. For players: Create World no longer flashes the game's plain look and then snaps into Polar Night and its final sizes a moment later, and its drop-downs appear sooner.
- A mod that is no longer in the catalog can be uninstalled (story 73). `Nucleus_CatalogUnstage` (`core.catalog.unstage`) refused `not-in-catalog` for an id the verified index lacks, because the folder name came from the index package, so a mod the catalog dropped (Bunker) had no way out. When the index has no package for the id, the owner folder now comes from core's own `NucleusData/installed.txt`: the record owners whose `Mods/<owner>/mod.json` holds the id (an owner that is not a mod folder name, a stock mod, Nucleus or the Mod Manager never counts). Only the recorded files whose hash still matches are deleted (player data never), plus the `mods.txt` line; nothing is downloaded and the release zip is never consulted. No record (a hand-installed mod): `not-in-catalog`, with a message that there is no installed record. No folder holds the id: `not-installed` (before: `not-in-catalog`); two record owners hold it: `not-installed` (ambiguous, nothing removed); another version on disk: `changed`. The Lua signature is unchanged. The owner check that refuses core and the Mod Manager (`base-pack`) now also applies to the catalog path: an index package whose `name` is one of their folders is refused as well. A record owner whose own `mod.json` cannot be read is skipped, so one broken mod never blocks another's uninstall; an unreadable `installed.txt` ends `error`. Tests: `native/test/stage.tests.ps1` covers the orphan uninstall and apply, the hand-installed refusal, a record owned by core, the Mod Manager or a stock mod, a corrupt `installed.txt`, an unrelated broken owner, an ambiguous id and a version mismatch; the new `orphan` scenario (`run.ps1 -Scenario orphan -Target vm`) installs two fixture mods and proves an `ok` unstage, the hand-installed refusal and `changed` in game. For players: once the Mod Manager adopts it, a mod the catalog no longer lists can be uninstalled from its list.
- A game screen's help line no longer goes missing after the screen is opened again (story 71). A game bar outlives its panel, and `HL.attachGame` reused the bar's cached help box whenever it still resolved; after a rebuild the old panel's box is not collected yet, so it was reused while hanging in the old panel's layers and the new panel had no help line (HELPDIAG `no help text widget`; it depends on GC timing). The box is now reused only when its parent is this panel's layers, else its parts are freed and new ones built into the new layers; a parent that cannot be read counts as not this panel's. Proof before the fix: the `nativerow` scenario's new `HLSTALE` step (12 opens of World Settings with a help line bar) found a live box in the wrong layers on 10 of 12 opens (V8.3.8, Tower Island); it now fails on any stale reuse. For players: the row help line no longer goes missing after reopening a game screen.
- `check.ps1`'s `menu` scenario expects `CTCASES ran 158 cases` (was 148): design language v1 story 33 (0.55.0) added 10 `lr-*` cases (`ui.list.create` `entry` and `rowHeight`) to the `ct: cases` step without updating the count, so every `menu` run since has failed that one check. Test expectation only. For players: none.
- The UI audit's rule R1 no longer faults a game picker that the game's own ScaleBox scales up (story 69, CWAUDIT). `AUDIT cw-expedition FAULT R1 ... value 28 > rowTitle 22` was the game's own preset picker on the Create World Expedition tab: the audit multiplies a scaled game text's font size by the ScaleBox's scale, and R1 took the result for a value drawn too large. A scaled item now keeps its unscaled font size (`base`) and R1 compares that, so a mod's own oversized value still faults. Rules R2 to R7 still use the drawn size. For players: none (the audit is a developer check).
- Docs and comments name where the workspace keeps its planning files since 2026-12-22 (BMad v7 migration entry 13). No behaviour change.
- Native unload no longer frees a hook that is still in use, and no longer fails silently (core story 77, from the architecture review 2026-12-20). If a call is still inside the minimap lookup's hook 500 ms after the detour is removed, core logs one `ERROR minimap:` line naming the count and keeps the detour (a leak on purpose, like the failed-unhook branch) instead of freeing it. A fault while the tab keys are disarmed, and in the intercept tick callback, is now logged once instead of swallowed. No other behaviour changes. New minimap test cases drive the timeout branch.
- Catalog results are kept until Lua polls them (core story 78, from the architecture review 2026-12-20). Finished worker jobs (refresh, download, stage, unstage, add a catalog) and the synchronous answers (a cached icon, a revoked version) are now held in separate lists, so more than 8 cached-icon answers while a stage runs can no longer push the stage's result out before it is polled. A worker result stays until it is polled, or until 32 are held (polled ones go first; dropping an unpolled one is logged once). `core.catalog.poll` answers `nil, "evicted"` for a job that was issued but whose result is gone, apart from `nil, "unknown job"` for one that never existed; both are the same kind of refusal as before (`state == nil` and a reason string).
- `core.has` now answers true for every function on the api table. The hand-kept feature list had lagged behind it, so `core.has("pause.switch")` and the functions of `core.settings`, `core.apply`, `core.fs`, `core.input`, `core.restart`, `core.fn`, `core.catalog`, `core.clock` and the older `core.ui` modules (`ui.button.create`, `ui.list.create`, `ui.screen.open`, ...) returned false. The 125 missing names are added; no name is renamed or removed. A unit test builds the api table through `connect` and fails on any function path `core.has` does not know, so a new function can't be left out again.

For players: nothing changes in game.
- The title-screen mod name, the map choice and the unverified-version footer check that a value is an object before asking the game whether it is alive; the other liveness checks already did.

## [0.56.0] - 2026-12-18

### Added

- A Journal line of its own for a classified-lever group (map service story 25). `BP_Marker_ClassifiedLever` gains an optional `TaskText`, appended to the frozen marker layout (+1 line), with the Intel marker's rules (at most 256 printable ASCII characters; empty or unset keeps the text derived from the id). A group takes the first non-empty valid `TaskText` among its levers by marker name: differing texts in one group are allowed and the first wins (the levers must agree on `AreaName` because that picks the objective, but a text is only prose). It is the group's task in the Journal and in the `OK OBJECTIVES ... read back` line. A bad text is one `FAIL WIRE classified marker=<m>: TaskText <why>; using the derived text` and never skips the lever or its group. A map cooked before this version must be recooked against the refreshed template, as for the Landing settings (story 26). For players: a map that sets it shows its own lever task line in the Journal instead of "Recover the classified material: ...".
- The evac helicopter's start height and distance on the Landing marker (map service story 26). `BP_Marker_Landing` gains two optional settings, `StartHeight` (10..1000 m, default 250) and `StartDistance` (0..1000 m, default 50), appended to the frozen marker layout (+2 lines): where the helicopter starts over that Landing, so a map whose computer stands next to its pad can bring it in from 60 m up and 40 m out instead of 250 m and 50 m. A Landing without the settings starts it exactly as before. Out-of-range or non-numeric values are one `FAIL EVAC Landing marker=<name>: ...; using <default> m` line per Landing and setting, that setting is its default, the evac still arms. The core-internal `Nucleus_MapEvac` takes 8 numbers per pair (the start's height and distance in uu after the two locations) and checks them. Tests: `native/test/evac.tests.ps1` (the start with its own height and distance and the limits), `map_setup_test` (the pairs, the limits, every kind of bad value, a shared Landing, the whole flow), the `evac-start-*` and the reworked `evac-*` `bad-input` cases (`test/SkelTest/Scripts/evac.lua`). The author template's map copies need `build.ps1 -RefreshTemplate` before a map can set them. **A map cooked before this change must be recooked:** the V8.3.7 VM run with the kit's earlier `DemoMap_P.pak` (cooked against the Landing class without the settings) and this core's pak stopped at the level load (`LowLevelFatalError ... AsyncLoading2.cpp: Loading is stuck, flush will never finish`, 40 s after the start), while the same level recooked against the refreshed template loaded and played (`OK EVAC heli start=` 60 m up and 40 m out); the unchanged core pak rebuilt from main loads the old level. The appended-only layout did not make an old cooked level safe here. For players: none directly; a map can have its helicopter land closer, and a map mod cooked before this version has to be updated by its maker.
- Fog, weather and sky for a map, Tower Island's look by default (map service story 27). A new optional marker, `BP_Marker_Weather` (the 21st kind, appended to the frozen layout; a new class, so levels cooked before it keep loading), holds six settings with Tower Island's V8.3.7 values as defaults: `Fog` 5.8 (0..10; the Forest is 8.1), `CloudCoverage` 5 (0..10), `SnowDepth` 27 (0..100), `RandomWeather` true, `Season` 2.857 (0..4, mid winter) and `TimeSpeed` 1.5 (0..10). When the map service spawns the sky it now applies the look to it and spawns one `Ultra_Dynamic_Weather_C` beside it (the stock maps have one; a level with its own sky or weather keeps it), and every other machine applies the non-replicated values (the sky's Base Fog Density, lengths and volumetric fog, the weather's snow depth and wind) to its replicated copies once. A level without the marker gets every default, so it looks like Tower Island. A bad value is one `FAIL LOOK Weather marker=<name>: ...; using <default>` line and that setting's default. Fixed at Tower Island's values in code: the sky's Base Fog Density 0.0048, Foggy Density Contribution 0.78, volumetric fog (on, distance 9000, extinction 7, shadows 0.7), Fog Snow Contribution 5, Fog Start Distance when Clear 2200, Extra Fog Start Distance in Interior 5000, Fog Noise Scale 900 and Intensity 0.8, Fog Vertical Velocity 0.00125, Foggy Height Fog Falloff 0.04, sun and moon volumetric scattering 0.42 and 0.25, Cloud Speed 0.1, Night Brightness 0, Stars Intensity 0, no moon, Sky Light Intensity 0.15 (mode 2, no real-time capture), Day and Night Length 10, Wind Speed Multiplier 0.7, Latitude 32.34 and Longitude -19; and the weather's Snow Wind Velocity 3000, Snow Velocity Randomization 2, Snow Flakes Alpha 3, Snow Coverage Lights Up Height Fog 5, Wind Whistling Volume 2, Wind Directional Source Speed Scale 30, no lightning flashes, screen droplets on, Max Material Wetness 0, Snow Melt Duration 350 and Tower Island's weather probabilities per season (snow and blizzard, no rain). The sky's Time Speed is set only on a level with the marker, and the game's own night cycle option still sets it at the match start. The weather also gets Season Mode manual (the weather's own season follows the sky's date otherwise: 3.78 instead of Tower Island's 2.857, found in the first VM run), Cloud Coverage and Fog manual overrides on, Begin Play Weather is Random on and Random Weather Variation 3 (0 when `RandomWeather` is off); the sky's Time Speed is set only on the host. A client starts its replicated weather and connects it to its sky once both have arrived (`Set UDS Reference` and `Initialize Weather`: the weather starts only when the sky starts and finds it, so one that arrives first never drove the sky), then applies the look to it. If that client's weather still drives its sky's Fog away from the look's value (as it did in the V8.3.7 pair run), the client's sky is cut loose from the weather and held at the look's Fog and Cloud Coverage, with one WARN line. Map makers: refresh the author template (the kit's New Level template carries 22 uncooked marker files now) to place `BP_Marker_Weather`; a level cooked before this release, without the class, still loads (the kit's DemoMap loaded and ran in the VM). For players: a custom map with a Sky marker now has the stock maps' fog, falling snow and wind, and a map maker can make it foggier, clearer or snowier.

### Fixed

- The HUD minimap for map mods on V8.3.8 (game update V8.3.8 story 2). V8.3.8 inlined one caller of the game's minimap lookup (the Journal map view's `InitializeFieldMapView`), so the table is now read by two `lea` sites (`0x14517e058`, `0x145185e30`; the lookup is at `0x14517e010`, the table at `0x149aa46d0`, still five rows of `0x38` bytes) and a detour on the lookup alone no longer reaches that reader. Core still detours the lookup (the signature scan finds it unchanged), and a registered map mod's row is now also lent to the table's TutorialMap row (found by its package name; exactly one, else core logs it and the detour alone answers), so every reader of the table finds it, inlined or not; `Nucleus_MinimapClear`, a world change and the DLL unloading put the game's own row back. The game's other four rows are never touched and the lend only exists while a map mod's world has registered a row. `Nucleus_MinimapStatus` gains `swap=in|out`; the `mapmod` scenario's new `MMVIEW` checks the Journal's map view (`InitializeFieldMapView` true, the five `Field*` members live). Also `lua/pkg/map/items.lua` regenerated from the V8.3.8 catalogue (the build stamp and the Painkillers bounds changed). For players: on a map mod's map the Journal's map view and the HUD minimap work on game version V8.3.8 as they did on V8.3.7.

## [0.55.0] - 2026-12-17

### Fixed

- The selected list row's accent bar now draws over the row's content (design language v1 story 40). Story 39's bar was the first child of the row's layout box, so a row that starts with a checkbox or a solid-background tile at its left edge (Mod Manager's rows) painted over it and no bar showed. The bar is now an overlay layer above the row's content in the row Blueprint (`Stack` holds `Outer` and `SelBar`); the row's size and content position don't change. The `listsel` scenario has a row built like Mod Manager's (checkbox, solid tile, name button with hover none) and checks the bar's arranged rectangle (visible, at the row's left edge, width > 0) in both themes; the story's verify script reads the shot's pixels there for the accent (LSBAR5). Needs a new pak. For players: with Polar Night the selected row of Mod Manager's lists shows the thin accent bar at its left edge.
- A game screen's help line no longer shrinks the screen's scroll area (UI design system story 52). The line's room came from padding on the hint panel's slots, which grew the panel and which the game's layout paid for with the scroll box: World Settings' scroll area went from 239 px to 128 px at 1280x720, cutting off the Enemies grid's second row and leaving a blank band. The panel's slots now keep the padding a bar has without a line and the line sits above the panel, in the empty band (a negative top padding on its own slot), so it takes no room: the scroll box has the height it has with the same bar and no line. The `nativerow` scenario checks the scroll box's height against that bar without the line, with the line on (no help row, a focused help row) and against the stock height once the bar is gone (HLGSCROLL0, HLGSCROLL, HLGSCROLL2). For players: on Create World's World Settings the list of settings keeps its full height when a mod shows row help in the help line.
- Under the Nucleus theme no option group on Create World's first page moves when the pointer or keyboard focus lands on it (UI design system story 48). The game's own menu code (a native widget) scales a hovered or focused choice button (SESSION TYPE, GAME MODE, MAP, PRESET) and CONFIGURE to 1.014 about its centre, which moved the label and the picker by about 2 px (read in the VM from each piece's rectangle and render transform: the button's scale 1.0 to 1.014 on hover and on focus; the rest unchanged). Under a frame theme core's focus tick now puts that scale back to 1 (within 100 ms, so a very short jump of about 2 px can still show as the pointer arrives; no restore needed. BACK and CONFIRM are not changed); the colour change stays. Nightmare and Auto keep the game's own scale. For players: the Create World option groups stay put when you point at them or move between them with the keyboard or a pad.

### Added

- The selected row of a list (side panel or not) draws a 2-unit accent bar at its left in Polar Night (design language v1 story 39, C24, UI-28). The row Blueprint gets an Image `SelBar` at its left edge (it takes no layout room: a right padding of -2); `rowLook` shows it, tinted by the new theme token `rowSelectBar` (`{ color = accent, w = 2 }` in a flat theme, width 0 in Nightmare), whenever it draws a flat theme's band on a list row, also while focus is in the side panel, and every path that redraws or drops the band (a re-style, the selection moving, the hover light, the widget going) hides it again. Hover never shows it, a grip row and Nightmare (solid dark red) draw none. A pak from before this change has no `SelBar`: one WARN, the band only. Needs a new pak (rebuild `WBP_NucleusRow`). For players: in Polar Night the selected row in a list with a details panel (Mod Manager) now has a thin cyan bar on its left edge, so it reads clearly against the hovered row.
- A side list's selection stays visible, hover is quieter than it, and a button can drop its hover face (design language v1 story 38, C24, UI-28). The selected row of a list with `side` keeps its band while focus is in that list's side panel (before, moving focus to the panel button cleared it); in Nightmare, which draws no band, that row is now a solid dark-red fill (new theme token `rowSelectSolid`; the game's selection material is only a faint line on a row that wide), clearly not the grey hover light. A hovered row's light (`rowHoverSolid`) is the theme's `plate` in Polar Night, clearly lighter than the band (`rowFocus`). `style = { hover = "none" }` on `ui.button.create` / `setStyle` keeps a button's face and label as they are under the pointer (no cyan plate in Polar Night; Nightmare keeps its brighter label; the button is drawn with the plain face, so in Polar Night it has no frame state style, and a keyboard or pad focus on it shows no hover face either: use it where something else marks the focus, like a list row's band). New bad-input cases (`button-style-hover-*`, `text-style-hover`), unit tests and the `listsel` checks LSPANEL and LSNOHOVER. For players: in Mod Manager's list the chosen mod stays marked while you work in its details panel, and pointing at another mod shows a lighter row than the chosen one.
- One selection for a list with a side panel (design language v1 story 33, CAP-17, UI-28). A list created with `side` now selects only by focus: a click on a row's control, or the pad or keys, selects a row and the panel follows; hovering a row only lights it with the new theme token `rowHoverSolid` (a `surface` fill, never the focus band) and no longer moves the selection, `onFocus` or the panel. After the pad or keys move focus the light is hidden until the mouse moves. `list.create` takes two new keys: `entry` (a control on the side panel: A, Enter or Right on a row moves focus to it, B or Escape returns to the same row, which keeps its band) and `rowHeight` (the row height in units, 16 to 200, from the measured content). A list without `side` keeps hover-focuses. Mod Manager's list (it sets `side`) becomes select-only on hover with this release; it adopts `entry` and `rowHeight` in its own story. New bad-input cases (`lr-entry-*`, `lr-rowheight-*`), the `listsel` scenario, unit tests. For players: pointing at a mod in Mod Manager's list lights the row but no longer swaps the details panel as the pointer sweeps; click a row, or use the keys or the pad, to choose it.
- Windows in a match (core story 64, feature `ui.screen.overMatch`). `screen.open{ id, over = "match" }` opens a free-standing window over the HUD where no title-screen menu exists, in the lobby and in a match (the window's base is the local player controller, not a widget; it is not a game screen: `game.watch`, `isOpen`, `place` hosts, `game.tabs` and `hints` do not take it, and their valid-name texts are unchanged; `over`'s error text now reads `(valid: createServer, pauseMenu, match)`). It opens only with no title-screen menu and a live local player controller, else it raises "the match is not open (a window over it opens only in the lobby or in a match: no title-screen menu, a local player)". While any such window is open the mouse cursor is on and input is UI-only (core's existing focus path); core remembers the cursor's state from before the first one and, when the last window closes while the same map is up, gives it back with game-only input (unless the pause menu is open: it set its own input, and core leaves it). A map change closes every window over the match with reason `parent` (a LoadMap post-hook per Lua state, with the window tick checking the controller's world as a backstop), touching neither the input mode nor the cursor: the game set them for the new map. `returnTo` is accepted and ignored at close (there is no screen to hand focus back to); a non-widget still raises. With the pause menu open under it the window works as any (its parent is the map). Windows without `over`, or over a game screen, are unchanged. Tests: `test/unit/game_test.lua` (`matchTests`); the `wm-*` bad-input cases (both worlds, plus one off-thread) and the `winmatch` scenario (`WMMENU`, `WMOPEN`, `WMESC`, `WMGAME`, `WMRET`, `WMPAUSEOPEN`, `WMPAUSE`, `WMPAUSE2`, `WMPARENT`; lobby and match; VM only). For players: nothing changes by itself; mods can now open windows during a match (Dev Tools, for one).
- The pause menu as a game screen (core story 62, features `ui.game.pauseMenu` and `ui.screen.overPause`). `core.ui.game.watch` / `isOpen`, element placement (`place = { host = "pauseMenu", corner | absolute }` into its root `CanvasPanel_21`), `place.container` inserts (any named widget of its tree; the useful ones are `VerticalBox_74`, the CONNECTED PERSONNEL list the game fills once in Construct, and `Overlay_30`, the empty side panel INVITE FRIENDS fills and clears: a row put there is put back at the next tick), `game.grid` and `debug.audit` take `pauseMenu` wherever they take `createServer`, and the lists of valid names in error texts now read `createServer, pauseMenu` (hosts: `createServer, hud, journal, menu, pauseMenu, screen`). The game builds the pause menu new on every open (Escape or the pad's Start, in the lobby and in a match), so every open is a fresh `opened` with fresh widgets. Detection stays in the shared poll (no hook on its class); it is `opened` only for the local player's controller; with no dependent touching it core adds no widget to it and changes neither its input mode nor its focus. Elements on it follow the Theme setting like the other game screens (the setting when it is not Auto, else the element's `style.theme`, else nightmare). `screen.open{ over = "pauseMenu", returnTo = <widget> }` opens a window over it where no title-screen menu exists (the lobby and a match): the window's owner, tick, input mode and focus come from the pause menu itself; the pause menu's `closed` or `lost` closes the windows over it with reason `parent` and core then touches neither the input mode nor the cursor (the game sets game-only input and no cursor when it closes); the last close hands focus to `returnTo`, else the pause menu's RESUME, else the pause menu; a window opened from the first `opened` keeps keyboard focus after the game's own delayed (0.2 s) RESUME focus. Escape and the pad's B close the top window and leave the pause menu open; a second Escape closes it as stock. The game keeps its own Escape, BackSpace and Start close on the pause menu and core adds no key handling there: `game.tabs.create` and a game hint bar (`hints.create` with `place.host`) refuse `pauseMenu` with a clean error (use a window over it for key-driven UI), and a keyed tab bar or a marker row with `onReset` placed on it takes none of LB / RB / Q / E / Y. Windows without `over`, or over `createServer`, are unchanged (including the title-screen-menu error outside the title screen). Tests: `test/unit/game_test.lua` (the registry, the refusals, the window base, the delayed-focus guard), `game_tabs_test.lua` and `tabs_test.lua`; the `pm-*` bad-input cases (both worlds, plus three off-thread) and the `pausemenu` scenario (`PMSTOCK`, `PMKEYS`, `PMOPENED`, `PMCYCLES`, `PMWFOCUS`, `PMWESC`, `PMPARENT`, `PMGAMEINPUT`; lobby and match). For players: nothing changes by itself; mods can now add lines and windows to the pause menu (Mod Manager's lobby list, for one).
- `core.debug.stats()`, read-only counts for Dev Tools (story 65, feature `debug.stats`): a fresh table `{ faults, handles, calls, slowTicks }` of non-negative integers each call, from core's Lua state over the new channel op `debug-stats` (no payload) plus one new native, `Nucleus_DebugStats()` (live weak handles and native-caught faults, any thread, no arguments). `faults` counts channel handlers that threw (the `CHANNEL request failed` warning) and C++ exceptions or SEH faults caught at a native boundary, one per fault; `handles` is the weak-handle store's size (`Nucleus_Ref` +1, `Nucleus_RefFree` -1); `calls` counts channel requests that reached core's hook (the read itself counts); `slowTicks` counts every HUD tick over 1000 us, reported by each dependent's HUD through the new channel op `debug-slow` (no payload; one with a payload is refused) before the warning's once-a-minute limit. Counts only: no objects, names, paths or request contents, no reset and no setters. Any argument returns `nil, "takes no arguments"` (one WARN per dependent, never a raise); a native part without the count function gives `handles = 0` and `nativeMissing = true`. The test-only op `debug-fault-test` throws inside the handler so the `bad-input` scenario can check the fault count. For players: none, a developer tool.

- LuaLS annotations on the whole public API (API docs story 2): `---@class`, `---@param`, `---@return` and `---@since` on every function dependents reach through `core` and the `nucleus.*` modules, `api.json` (the manifest the workspace's `tools/api-docs/check.ps1` and `export.ps1` read) and a generated definitions file, `types/nucleus.d.lua`, shipped in the package as `Scripts/nucleus/types/nucleus.d.lua`. For mod authors: add its folder to `workspace.library` in `.luarc.json` for completions and parameter help (README "API reference and editor support"). No behaviour change. For players: nothing changes.
- A help line for row help (UI design system story 50, feature `ui.helpLine`). `screen.open{ helpLine = true }` gives a window a fixed-height slot (`theme.help`: two lines of the theme's `meta` font, a gap above it) between its content and its key-hint bar; `hints.create{ place = { host, container, at }, helpLine = true }` does the same above a game screen's hint bar (Create World's World Settings). The line shows the `help` text of the row holding keyboard or pad focus, else the row under the pointer (in the mouse mode: the pointer's), and is empty otherwise; its height never changes, and text over two lines is cut with "...". `row.create{ help }` and `row.setHelp` now take a plain row's help too (it only feeds the line). On a screen with a help line a game-style row's help no longer shows in the "?" popup: the "?" is hidden unless the row is made with `questionMark = true` (game-style rows only; a bad value is refused). Windows and screens without `helpLine` are unchanged. The line is built in Lua (no change to core's pak). For players: a row's help text now shows in a line above the key hints instead of a popup from a "?".
- Every keyboard key as a hint-bar glyph, for any mod (UI design system story 49). A hint item's `kb` is now a key name or up to 3 keys joined by `+` (`"del"`, `"f5"`, `"k"`, `"shift+del"`, `"ctrl+shift+k"`; any case), checked against the shipped key list and drawn as Kenney's key glyphs side by side while the keyboard is current, the label after the last one, as Enter, Q and E already were; the pad's glyph still shows on a pad. Core's pak now holds Kenney's whole Input Prompts keyboard set (CC0: letters, digits, F1 to F12, arrows, modifiers, editing keys, the numpad's Enter and Plus and the punctuation keys; `art/glyphs/README.md`, licence in `LICENSES/kenney-input-prompts.txt`), loaded only once a bar names a key. Story 39's `del`, `shiftdel`, `ctrlf`, `f1` and `f2` keep working. An unknown name, an empty part, a repeated key or more than three keys is refused with core's usual error, never drawn as a path. The text chip (`[Shift+Del] RESET TAB`) shows only when a glyph can't be loaded (one WARN). The key names are in the README (hints row). Needs a new pak (a build), so Nucleus must be released with its pak. For players: the Del, Shift+Del and other keyboard hints on Custom Game Settings and Mod Manager now show key pictures like Enter, Q and E instead of bracketed text.

- A HUD minimap for map mods (game update V8.3.6 story 14). The game's field minimap (the Journal's minimap button, the route layer, `IsJournalMinimapVisible`) is gated by one lookup in the game's exe that knows only the five stock maps by their package path; a map mod such as Bunker got none. Core's native part now finds that lookup by signature at start (`native: minimap: lookup at 0x1450E78C0, table at 0x149A260E0 (5 rows), outermost-object helper at 0x1415CD340` on V8.3.6; no match: one `was not found` line and the game stays stock), detours it (PolyHook, removed again when the DLL unloads) and, for the one level a map mod registered, answers with a row of its own built from the Map marker's picture and rectangle (`MAP HUD minimap row registered for <level>`); the game's own answer is returned untouched for every other world and the stock table is never written. New core-internal natives `Nucleus_MinimapRow`, `Nucleus_MinimapClear`, `Nucleus_MinimapStatus` (checked at the boundary: picture inside the map's own `/Game/Mods/<Mod>/` folder, bounded paths, finite rectangle of at least 1 m, flag 0 or 1), the `minimap-*` bad-input cases, `native/test/minimap.tests.ps1` (the scan over a game exe and over copies with a byte changed) and the `mapmod` scenario's `MMMINIMAP`. Core's native part now has six engine hooks (was five). Flag byte 1 (the minimap view stays on the picture; 0 shows blank paper past the edge) and the picture aspect (the game fits the picture to the rectangle, so a map's rectangle should have the picture's aspect) were settled in game on Bunker. The game's own default for whether the minimap shows at start (hidden in a hosted match once the drop is over) is unchanged; the minimap button turns it on. For players: on a map mod's map (Bunker), the Journal shows the minimap button and the HUD minimap like on the game's own maps.
- Under the Nucleus theme the game's World Settings tabs on Create World (Expedition, Crew, Enemies, Supplies; `core.ui.game.worldTabs`) draw in the Nucleus tab look instead of the game's worn strip (UI design system story 47). Each tab's three face brushes become a flat tint of the theme (`gameScreen.tab`: clear at rest, a plate tint on hover and press, never an empty brush, so no white boxes), the labels take the tab role's font and inks (idle, hot under the pointer, selected on the shown tab) and the game's own selection marker is drawn as the accent underline at the tab's bottom edge. Every value is recorded first and written back on a theme switch, a closed screen and `remove`; Nightmare and Auto are not written. This replaces story 28's put-back of the strip for the Nucleus look. The createserver driver's `WTTABLOOK` now expects the worn strip only under the game's own look, and new `WTTABFLAT` and `WTTABHOVER` steps check the flat faces. For players: with a mod that adopts `worldTabs` (Custom Game Settings), Create World's World Settings tabs look like Mod Manager's tabs under the Nucleus theme.

- Under the Nucleus theme the game's own pickers on Create World draw as drop-downs, as Nucleus's own choices do (UI design system story 46). The MAP picker (`MultipleSelectBox_12`), the preset, the Start Game page's choices and every world-setting row hide their `< value >` arrows (the real picker stays, collapsed) and a core drop-down takes their place in the picker's own box, listing the picker's own options (map mods too) and moving the real picker one arrow step at a time, so the game's handler and the map choice see what an arrow click gives (`lua/pkg/ui/game/look.lua`, `GL._syncPickers`); a preset load or reset by the game shows in the drop-downs within half a second, and a list of more than twelve options scrolls. On Create World (a game screen) core has no Left / Right key path: Enter or A opens the list of a focused drop-down, Up / Down move in it, Enter or A picks, B or Esc closes. A picker whose options the drop-down can't show (none, more than 64, or a text over 64 characters) or whose parent isn't a box keeps its arrows, with one WARN. Nightmare and Auto, and a switch back, put the arrows back and remove every drop-down. For players: with the Nucleus theme on Create World, the game's arrow pickers (map, preset, difficulty and the other settings) are drop-downs now: click one to open the list, or focus one and press Enter (A on a pad), Up / Down to move, Enter (A) to pick, Esc (B) to close.

- Map mods in the end screen's Next Location (map service story 24). The game's end screens create one `MapSelectButton_C` (a selector holding the four stock maps, preselected to the current one); `lua/pkg/map/choice.lua` now follows it like Create World's MAP choice (`NotifyOnNewObject`, weak handle, 250 ms loop, registered again at each map load until the class exists) and adds each installed map mod's name after the stock four (`MAPCHOICE the end screen's Next Location: <n> map mod(s) added after the stock maps`). The host's Retry runs the game's `TempReplaySystem`, which calls the same native `OpenHostedMap` that Create World's travel does; its existing pre-hook swaps in the chosen map mod's level (a name matched exactly against the local list, nothing from another player), so the game's own travel opens it with the party kept and the map setup runs as on a first start. A stock choice, and a screen with no map mod installed, are untouched. A client without the map mod is in Create World's case (the host travels the party; the join check tells the client why it can't load the level). The `mapmod` scenario ends with two end screens (`MMEND*`): a stock choice travels unrewritten, then the fixture map is chosen from the stock map's end screen and lands with its setup done; unit cases in `map_mods_test.lua`. For players: after a match on any map the host can pick an installed map such as Bunker under Next Location and press Retry to play it with the lobby.

### Changed

- Behaviour change for lists created with `side` (design language v1 story 33): hover no longer focuses the control under the pointer in such a list. It only lights the row (`rowHoverSolid`, a `surface` fill; invisible on a list whose own fill is `surface`, the default, so give the list another background such as `dark`), and the selection, `onFocus` and the side panel follow clicks, keys and the pad only. This is not add-only: Mod Manager's list sets `side`, so once this core ships it stops following the pointer. For players: in Mod Manager, pointing at a mod no longer switches the details panel; click the row, or use the keys or the pad.
- The flat theme `nucleus` is now Polar Night, id `polar-night` (design language v1 story 1, CAP-1 and CAP-2), so no theme shares the mod's name. The Theme setting's choices are `auto`, `nightmare`, `polar-night`; `screen.open{ theme }`, `style.theme`, `game.tabs.create{ theme }`, `theme.get` and `theme.names` take `polar-night` and refuse `nucleus` like any unknown theme (`... must be one of nightmare, polar-night`); `style.look = "plain"` is `polar-night`. There is no alias: a saved Theme of `nucleus` falls back to Auto with the usual one WARN (`the Theme setting "nucleus" is not one of auto, nightmare, polar-night; using auto`). Dependents that name `nucleus` (Mod Manager, Dev Tools, Custom Game Settings) must move to `polar-night` and release with this version. For players: the Theme setting reads Auto, Nightmare, Polar Night; a saved Nucleus choice becomes Auto.
- Polar Night's accent is cyan `#6dd5ed` (was red `#d0443a`), with ink `#101418`, so focus, ticks and the current tab are cyan and red is only for errors (the error banner stays red). New colour role `control-frame` `#666d74` for the frame of an input (text box, closed drop-down, unticked checkbox, standard button), 3:1 or more on the panel and surface; for an input on `plate` or the focused row band (where `control-frame` is 2.54:1) the theme provides the token `textboxStyle.frameOnBand` (`strong`); core does not draw it yet. Nightmare is unchanged. For players: focus and selection in Nucleus's own windows are cyan instead of red, and the frames of input boxes are easier to see.
- `mod.json` `game` names V8.3.7 and 27332074 (game update V8.3.7 story 2; the checks are in `### Verified` once they have run). For players: none.
- Item catalogue copy (`lua/pkg/map/items.lua`) regenerated from the V8.3.7 catalogue (build 27332074): item data unchanged, only the build stamp differs. For players: none.

### Verified

- Checked on V8.3.7 (build 27332074, 2026-12-13; game-update V8.3.7 story 2), all in the VM: skeleton, no-native, no-pak, bad-input, mapmod (with the kit's V8.3.5-cook `DemoMap_P.pak`; Bunker's own pak cannot stand in for the fixture, whose level is DemoMap's), ui and journal pass. soak is host-only and was not run. The engine changelist is unchanged (44394996), so core's Blueprint pak was not re-cooked. Nothing broke on V8.3.7. For players: none.

## [0.54.0] - 2026-12-11

### Changed

- `mod.json` `game` names V8.3.6 and 27286658 (game update V8.3.6 story 2; the checks are in `### Verified` once they have run). For players: none.
- Item catalogue copy (`lua/pkg/map/items.lua`) regenerated from the V8.3.6 catalogue (build 27286658): item data unchanged, only the build stamp differs. For players: none.

### Verified

- Checked on V8.3.6 (build 27286658, 2026-12-10; game-update V8.3.6 story 2), all in the VM (the host is reserved): skeleton, no-native, no-pak, bad-input, mapmod (with the kit's V8.3.5-cook DemoMap pak) and journal pass (journal `JRFIRST` 7 of 7). soak is host-only and was not run. `mod.json` `game` names V8.3.6 and 27286658. For players: none.

### Fixed

- Panels placed near the journal's map clear the paper sheet on V8.3.5 (game update V8.3.5 story 13): the sheet's backing and shadow images reach the SizeBox's padding (18 and 17 units, times the map's scale) beyond the map square, so `side = "below"` with a tight gap put a panel 6 px over the paper (Waypoints `buttons-revive`, `PANELFIT` partial=2). A `near = "map"` element now sides against the sheet's outer rectangle (the plane plus the padding at the drawn scale); corner stacks inside the map region keep the plane, and V8.3.4's direct link is unchanged. For players: panels beside the journal map no longer overlap the paper.

## [0.53.0] - 2026-12-10

Game: Nuclear Nightmare V8.3.5 (build 27253792). UE4SS: v3.0.1-1181-g83330635. Map service story 20 (the map workspace request of 2026-11-26, one-way emergency exit doors).

### Changed

- `mod.json` `game.unverified` is `allow`: the mod keeps running on game builds it hasn't been verified on yet (V8.3.6, build 27286658, came out 2026-12-10) instead of being held back. For players: the mod keeps working right after a game update, before it has been re-checked.

- Map service: the objects a map-wide objective needs (satellite and classified levers, intel computers, generators, the evac radio, scanners) are set `bAlwaysRelevant` on the host right after they are spawned, so every player receives them wherever they stand (game update V8.3.5 story 10). The game's own maps place these in the level on every machine; ours are spawned at run time, and a client far away never got them (Bunker pair run: 23 of 285 doors, no satellite lever, no intel). Doors and items keep the default relevancy. Each setup logs `MAPSETUP always relevant (map-wide objectives): <n> objects (<class>=<n>, ...)`. For players: objectives in custom maps now reach every player.

- Map service: every count cap (markers of each kind, PlayerStarts, a generator's equipment, lights and doors, intel tasks) is 8192, so large maps load every marker (game update V8.3.4 story 10). For players: big maps load all their doors, items and markers.
- EnemyWaypoint markers have their own cap of 8192 per level (was the generic 256, which failed Bunker's 520 with `FAIL WIRE 520 EnemyWaypoint markers in the level, cap 256` and the setup signal `failed 1`); every other marker kind keeps 256. Still a hard cap with one FAIL line (game update V8.3.3 story 69). Wiring time on the VM (V8.3.3, Tower Island, markers spawned at run time, the waypoints section run as the map load runs it): 520 markers 0.09 s, 8192 markers 1.65 to 1.81 s (two runs), so no speed-up was needed. For players: none (map makers: a level may hold up to 8192 EnemyWaypoint markers).

- The `mapmod` scenario ends with a generator outage check on the fixture's level (game-update V8.3.4 story 7): the host forces the Generator marker's generator on, cuts it through the game's `GeneratorPowerCut`, and the scenario reads `PoweredOn?`, the two-minute backup window and the wired light and door (`MMOUTAGE-*` lines judged by `check.ps1`). No change to the map service itself: on V8.3.4 a kit map's Inside boxes keep their heat through an outage (the Inside marker's `Heated` is core's own flag, independent of any generator), and a stock `Generator_Flashlights_C` beacon follows a generator only when the generator's `Equipment` names it, which no Generator marker can do yet (proposed kit and core story).

### Fixed

- The journal's computed map region works on V8.3.5 again (game update V8.3.5 story 6): the map's SizeBox now sits in the new `NN_FieldMapSheet` Overlay inside the ScaleBox, so `readMapInputs` accepts that link (the SizeBox centred or filling it), reads the Overlay's desired size for the ScaleBox's fit scale and takes the SizeBox's overrides (centred) or the Overlay's size less the SizeBox's padding (Fill, as on V8.3.5) as the drawn size; the V8.3.4 layout (SizeBox directly in the ScaleBox) still works and anything else is still measured. For players: things placed on the journal map appear with it, not a frame late.

### Verified

- Checked on V8.3.5 (build 27253792, 2026-12-10; game-update V8.3.5 stories 2 and 6): skeleton, no-native, no-pak and bad-input pass on the host; `mapmod` passes in the VM (with the V8.3.4 cook of the fixture DemoMap pak; the older V8.3.3 cook crashed the game on travel); `journal` passes in the VM (184 checks, `JRFIRST` 7 of 7) after the map region fix above (before it, `JRFIRST revive-open` and `match2-open` failed at 5 of 7 because the map's SizeBox moved into the new `NN_FieldMapSheet` Overlay). `mod.json` `game` names V8.3.5 and 27253792. For players: none.

- Re-verified on V8.3.4 (build 27195472, 2026-12-08; game-update V8.3.4 story 2): skeleton, no-native, no-pak and bad-input pass on the host, and ui and journal (the combined scenarios) pass in the VM, despite the generator parents changing (`BP_GeneratorGameplayNew_C` now under `NNFacilityGenerator`, `Generator_Flashlights_C` under `NNGeneratorBeacon`). `mod.json` `game` names V8.3.4 and 27195472. For players: none.

- Re-verified on V8.3.3 (build 27145386, 2026-12-05; game-update spec story 2): skeleton, no-native, no-pak, bad-input, ui and journal pass on the host (journal failed three timing checks once under load, then passed on the rerun). `mod.json` `game` names V8.3.3 and 27145386. For players: none.

- Unit tests pass. The widget hook behaviour and the `TouchdownStatus` texts were measured on V8.3 in the VM; after the final rewrite the VM runs `bad-input` and `mapmod` and the `maptitle` pair run (host A, VM client B, friends-only lobby, both with the fixture DemoMap) passed: both machines log the countdown title and the touchdown line with the map's name (README "Map mods: the arrival screens' name").

For players: A custom map's own name shows on the lobby countdown and touchdown screens, instead of "Low Island".

- VM + host pair runs on V8.3 (friends-only): `mapjoin` PASS, `mapjoin-old` PASS (message names the map and both versions); `mapjoin-missing`: detection and the game's own notice only, core's confirm was not seen (README "Map mods: the join check").

For players: Joining a lobby that uses a custom map you don't have now tells you so.

### Added

- Game update V8.3.3 story 75: the Item marker spawns any catalogued game item by name. New setting `ItemName` on `BP_Marker_Item` (a text, appended to the frozen layout; `unreal/map-markers.layout` gains `BP_Marker_Item member 13 ItemName StrProperty`, every other line unchanged), for example `Shotgun` (Ammo 6) or `Buckshot`; all 24 items in the catalogue (`lua/pkg/map/items.lua`, generated by the workspace's `tools/items/sync-nucleus.ps1` from the item catalogue, never edited) can be placed. On the host the item spawns at its marker, lifted onto the surface by the catalogue's mesh bounds (the OK line states the lift), its default Ammo or Fuel is set through the game's `UpdateAmmoAmount` or `UpdateItemFuel` and read back, and a position check follows. An empty, unknown, test, over-long or non-ASCII `ItemName`, or a marker that still sets the retired `Item` setting, is one bounded `FAIL WIRE item marker=<m>: ...` line and nothing spawns. Every catalogued item class is preloaded at each world load. For players: Map makers can now place any of the game's items, such as shotguns and buckshot, on their maps.
- Game-update V8.3.3 story 78: a map mod can name the place's region on the touchdown line. The optional `map.region` in `mod.json` (same rules as `map.name`) is read by `map/mods.lua` (a bad one skips that map mod with `map.region: <why>`), passed through `title.shownName` (second result) to `title.touchdownText(stockText, name, region)`, which writes `"<name>, <region> (<date>)"` and keeps the game's date; with no region the line is `"<name> (<date>)"` as before. The countdown text is unchanged. Tests: `map_mods_test`, `map_title_test`, bad-input `mm-validate-region-*`, `mm-mt-text-*region*`. For players: a custom map's touchdown screen can now show where it is, such as `The Bunker, Antarctica (December 7)`.

- Game-update V8.3.3 story 52: a remembered RUN IT / KEEP IT OFF answer can now be forgotten in game. New channel op `unverified-reset:<Folder>` forgets that mod's answers on every game build (replies `ok:forgot <n> <Folder>`; nothing to forget or core's own folder is `ok:forgot 0`; bad input `err:bad-request`; a queued or open prompt is kept), so core asks again at the next connect. New core setting **Forget my answers** (`forget`, bool, default off): turned on, core shows a confirm (FORGET / KEEP) once the title menu is up; FORGET clears every answer, and either way the setting returns to off. The answers file is saved atomically; a failed save logs one WARN and keeps the change in memory. Tests: `unverified_service_test` (reset, case, save failure, forgetAll, confirm options), bad-input `ch-uv-reset-*`, scenario `unverified`. Mod Manager's per-mod button is a later Mod Manager story. For players: Nucleus's settings page has a new switch, Forget my answers, to make Nucleus ask again about mods on unverified game versions.

- Game-update V8.3.3 story 50: `ui.hints.create{ back = { gameButton = <property name | resolver(screen)>, fallback = fn } }` on a game screen (feature `ui.hints.gameButton`, add-only). A click on BACK presses the game's own button: core resolves the widget on the live screen at the press, proves it alive and drawn and broadcasts its `OnClicked` under `pcall`; on any failure one WARN per bar, then `fallback(handle)` when given. `back` as a function and `back = true` are unchanged. Every press logs a debug line, and Escape or pad B on a game screen, which stay the game's own, log the reason they are dropped (`game back dropped`). Tests: `tabs_test` (validation, resolver by name and function, missing, dead, hidden, throwing, fallback, WARN once), bad-input `gt-hints-gb-*`, createserver `GBBACK`. For players: none.

- Game-update V8.3.3 story 44: the unverified-version policy. A mod made for another game build (its `mod.json` `game`) is judged when it connects: verified mods run; with the new setting **Run mods on unverified game versions** on Ask (default) a mod whose author set `game.unverified = "allow"` runs and any other is asked about once per mod and game version (core's themed confirm on the title menu, RUN IT / KEEP IT OFF, the answer kept in `Mods/Nucleus/unverified.txt`), Allow runs everything and Block runs only verified mods; a held mod's `connect` fails saying why. Nucleus is never held, and a mod that never calls `connect` cannot be held by core. New channel ops `unverified-check:<Folder>` and the read-only `unverified-state:<Folder>`, with bad-input cases and the `unverified` scenario. For players: after a game update, mods made for the old version no longer all start silently: you are asked about each one once (Esc or KEEP IT OFF keeps it off for that game version; change the default in Nucleus's settings).

- Game update V8.3.3 story 13: `core.ui.game.worldTabs`, which adopts the game's own World Settings tab bar on Create World (`UNNWorldSettingsBar` `NNWorldSettingsTabs`: Expedition, Crew, Enemies, Supplies) instead of drawing a second one over it (features `ui.game.worldTabs`, `.badge`, `.reset`, `.keys`, `.theme`; add-only, `core.ui.game.tabs` is unchanged and stays for older screens). `create{ id, onSelect, onReset, keys, theme, othersTab }` finds the bar by its name once per open (a weak handle after that) and gives the tabs the ids `expedition`, `crew`, `enemies` and `supplies` (their index in the bar's `Tabs` and `Groups`). `onSelect(id, how)` runs after the player changed tab (`"click"`: the game's own button, seen on a 100 ms poll of which group is drawn; `"keys"`), never for the open's first tab (the selection follows the game without it) and not for what `select` asked for itself; a click the player makes right after still runs it. An element placed `{ host = "createServer", container = "VerticalBox_202", at = "end", tab = "crew" }` is put into that tab's group box (the bar's `Groups[2]`), after the game's rows, shown only on that tab, at every open; an element naming no tab, or an unknown one (one WARN), joins `othersTab` when given, else stays after the groups as before; another mod's element is moved by the tab it publishes. `setBadge(h, id, text|nil)` writes the game's own tab label plus the badge (0 to 8 bytes; the label's text is recorded first and written back by `setBadge(nil)`, `remove`, a closed screen and the mod's unload). Keys and reset reuse core's key loop (ui/tabs.lua keeps the adopted bar as a bar with no widgets of its own, `T._virtual`): LB/RB and Q/E step the game's tab with wrap (the game's bar takes neither), X or Shift+Delete (or `askReset(h)`) opens core's reset confirm for the shown tab with its count of custom values (`onReset(handle, id)` after RESET TAB; with none, nothing opens), under the same drop rules as `game.tabs`. `theme` names the screen's theme as `game.tabs.create{ theme }` does, with no tab bar of core drawn. One bar per Lua state; `select`, `selected`, `setBadge`, `setKeys`, `askReset`, `remove` and `stats` complete the module. With no bar on the open screen every call that needs it does nothing (`selected` still answers; a badge asked for waits), and the per-open lookup, tried again about every second, logs one WARN per open after about twenty misses; nothing is logged while no screen is open. Custom Game Settings is not changed (dropping its 100 ms follower is a later story). Lua only: no Blueprint, no native change. For players: none yet (a mod must adopt it); Create World's tabs are the game's own again for mods that do.
- Game update V8.3.3 story 28: under the Nucleus theme, Create World's unselected World Settings tabs (Expedition, Crew, Enemies, Supplies) drew as light boxes with faint text, because the Nucleus look left the game's tab faces (a Box brush of `M_NN_WornStrip`) without an image and Slate draws a Box with no image white. `core.ui.game.worldTabs` now puts the strip back on a drawn tab face that has none (each poll, Normal, Hovered and Pressed), so the tabs read as in the game's own look; nightmare is untouched (a `faces` counter in `stats()`). The createserver driver's closing wait clicked Back with the World Settings panel still open (Back is on the page behind it) and timed out; it confirms the panel first, and a new `WTTABLOOK` step compares the tab faces under the Nucleus theme with the game's own look. For players: none yet (a mod must adopt `worldTabs`).
- one setting appended to the Door marker (add-only: the golden layout gains `member 12 OneWay` on `BP_Marker_Door`, nothing else changes; the template asset and the Blueprint pak follow): `OneWay` (bool, default false). A Door marker without it behaves exactly as in 0.59.0. A one-way door is an emergency exit: it opens only from the side its leaf does not swing into (the game's door swings its leaf `SM_Door_1_L` to relative yaw +90, -90 with `Inverse`, so "outside" is the side the open leaf swings into, measured from the leaf's own location and bounds centre, never set by the author) and closes from both sides. The game's native `UNNBrokenDoorPhysicsLibrary:CanInteractDoor(door)` is asked first by every interaction function of the door (and once more by the host right before the toggle); a pre-hook on it answers false for a character on the outside of a closed one-way door, so the game's own early return runs: the host opens nothing and a client predicts nothing. Nothing is written to the door (no override, nothing to restore, nothing replicates). On the host the gate is the second call of `PrimaryInteractionServer` (the game has set the door's `Character` to the interacting character by then; the AI sets none); the first call of each sequence is never judged, and a sequence ends with the late Lua callback of one of the four Blueprint functions that call it (a Lua hook on a Blueprint function runs only after its body, measured on V8.3). On a client every call is judged against the local pawn. There is no locked-handle animation (the game's `SetPlayerAnimState` is cut off with the call). An open door closes from both sides as stock; a call without a live character (the AI) is left alone. Each machine finds its one-way doors from its own level's Door markers (the host by the spawned door, a client by position, loop part `ONEWAY`, one plain line after 30 s without a door). A bad `OneWay` (not a boolean, unreadable) is one `FAIL WIRE door DoorOffice_C marker=<m> OneWay ...; skipped`, unreadable leaf geometry or hooks that cannot be installed one `FAIL WIRE door ... OneWay: ...; the door is not one-way`; the door still spawns in each case. New public Lua: `M.checkOneWay`, `M.checkDoorGeometry`, `M.doorSide`, `M.oneWayBlocks` (pure), `M.gateCan`, `M.gateEnd`. Tests: `map_setup_test` cases and the `ow-*` bad-input cases. The watch list gains the door's `Inverse` and `SM_Door_1_L`.
- The in-game proof (VM demo-solo, the pair run) is recorded in the story result; the side maths comes from the decompile and was confirmed there (a stock door, same class and yaw, open: its leaf lies along the outside direction).

- Two settings on the Generator marker (add-only: appended after `Equipment`, so the golden layout gains `member 14 Lights` and `member 15 Doors` on `BP_Marker_Generator`, and nothing else changes; the template asset and the Blueprint pak follow): `Lights` (array of Actor: the map's SpotLight, PointLight and RectLight actors, or any actor with light components) and `Doors` (array of Actor: Door markers). On the host the generator section sorts each light by class into the spawned generator's `Spotlights` (ASpotLight), `Pointlights` (APointLight), `RecLights` (ARectLight) and `Actors` (anything else), sets its `Doors` to the spawned doors, then starts the unpowered state: it calls the generator's own `OnRep_PoweredOn?` once (PoweredOn? is false at spawn; only when Lights or Doors is non-empty), which locks every listed door (Locked? true, marked dirty and flushed so it replicates) and hides every listed light; it also calls `ToggleEquipment(false)` on Equipment, which is the unpowered start and changes nothing for a generator with empty Lights and Doors. The door itself has no `ToggleEquipment` (the VM run proved it); a light's components are read through its typed `LightComponent` (`K2_GetComponentsByClass` alone found none), and for other actors through `K2_GetComponentsByClass` read as a TArray. Read back: each door `Locked?=true`, every light component hidden. The game's own `OnRep_PoweredOn?` then switches them when the generator runs or loses power. The generator's arrays don't replicate, so each client fills the same light arrays from its own level's markers in the 1 s loop (part `LIGHTS`, nothing read from the host): it finds the generator standing at the marker (distance 0) and calls the game's `OnRep_PoweredOn?` locally (a light still not as `PoweredOn?` says is set directly). One `OK WIRE BP_GeneratorGameplayNew_C marker=<m> Spotlights=<n> Pointlights=<n> RecLights=<n> Actors=<n> Doors=<n> locked=<n> light components hidden=<n>` line per generator with lights or doors; a level without them logs exactly as 0.58.0.
- A bad list (`M.checkLights`, `M.checkDoors`: an empty or dead slot, an actor of another level, a duplicate, a light listed by two generators, a Door entry that isn't a Door marker or has no spawned door, more than 64 entries) is one `FAIL WIRE BP_GeneratorGameplayNew_C marker=<m>: <why>; skipped` and skips that generator's lights and doors only; the generator and its Equipment still spawn. A Door entry whose door section is deferred at BeginPlay defers the generator too. On a client the same checks give a plain `LIGHTS` line (a client isn't judged), and a client keeps looking for its generator each second for the whole world (a generator replicates only when the client lands), says once after 30 s that it still looks, and fills a generator that comes back as a new object again.
- The watch list gains the generator's `Spotlights`, `Pointlights`, `RecLights`, `Actors`, `Doors` and `OnRep_PoweredOn?`, the door's `Locked?`, and the `SpotLight`, `PointLight` and `RectLight` classes (`LightComponent`) and `LocalLightComponent` (`SetVisibility`, `IsVisible`), with `K2_GetComponentsByClass` on `Actor`.
- Tests: `map_setup_test` cases (the pure checks and the sorter, a valid generator, lights only, doors only, a light on two generators, every bad-entry row, a lock that does not apply, a throwing `OnRep_PoweredOn?`, a light without components, a deferred door section, the client fill and its direct-set fallback, a powered generator, a generator that arrives late or never) and the `gl-*` bad-input cases (both worlds).
- Not done: the optional per-light "emergency" flag (it needs more than the copy).

For players: Custom maps can have lights and doors powered by a generator.

- A map marker kind, `BP_Marker_Scanner` (add-only; appended after FuelPump: the golden layout gains its block, nothing else changes, and the author template's committed copies go from 20 to 21 files). One setting, `Door`: an Actor reference to a Door marker in the same level. On the host the map service spawns the game's hand scanner (`bp_keypad_C`) at the marker after the doors, made to replicate when it doesn't as spawned, sets its `Door` to the spawned door and locks that door with the game's own `ToggleEquipment(false)` (which marks `Locked?` dirty for replication), then `ToggleEquipment(true)`. The game's own scan then plays its animation and sound, changes the material, hurts an infected player and unlocks the door for everyone. A Scanner whose `Door` is empty, not a live Door marker of the level or without a spawned door is one `FAIL WIRE scanner ...` line and is skipped; the other markers still spawn. The Door marker and every existing marker are unchanged. `bp_keypad_C` is on the watch list.
- Tests: `map_setup_test` cases for the Scanner (two scanners with two doors, no `Door`, a non-Door marker, a door in another level, a door that did not spawn, a dead door, two scanners on one door, a lock that is not applied, a throwing `ToggleEquipment`, a scanner that does not replicate as spawned, the class not loading, the deferral with the door section, a client and a standalone game).

For players: Custom maps can have hand-scanner doors.

- A map mod's own name on the arrival screens (feature `map.title`; `lua/pkg/map/title.lua`). With a map mod installed, the map mod's `map.name` is written over the lobby countdown's title (`LobbyCountDown_C` `TextBlock_1`) and the touchdown line (`LobbyFade_C` `StatusReportString`: the game's text `"<place>, <region> (<date>)"` becomes `"<name> (<date>)"`), instead of the game's "Low Island", on the host and on every client with the mod. Hooks on those widgets never fire on V8.3 (measured), so `NotifyOnNewObject` on the two classes arms a 1 s poll that finds the widgets by class. `GameState.LevelName` (untrusted) is only compared with the last segment of each installed map's `level`; stock maps, an unknown level, an ambiguous match or an invalid name keep the game's text (an unknown level logs one `MAPTITLE` line). With no map mod installed nothing is watched. No public API.
- Tests: `map_title_test` (every row of the story's I/O matrix over fakes) and the `mm-mt-*` bad-input cases.

- Hint items take `kb = "del" | "shiftdel" | "ctrlf" | "f1" | "f2"` (a string or nil): while the keyboard is the current device the item shows that key as a text chip (`[Shift+Del] RESET TAB`, our own text, no game art); while the pad is current its pad glyph shows, as before. New hint key `kb` (no pad glyph, the chip only). A bar with such an item is built again when the device changes, so the bar redraws without the window reopening. An item with `onClick` is a button unless `disabled`; a disabled item is greyed, never hidden, and nothing runs on a click (as since 0.50.0). A malformed `kb` raises with the valid names.
- `core.ui.row.resetFocused(where)` (feature `ui.row.resetFocused`): `where` is a window handle or a game screen's name; runs `onReset(handle, "keys")` of the row that last held focus there (on a game screen the key loop remembers the focused marker row) and returns whether one ran. A hint's RESET ROW click uses it.
- `core.ui.game.tabs.askReset(handle)` (feature `ui.game.tabs.askReset`): opens a game tab bar's reset confirm as the pad's X and Shift+Delete do (on the next UI tick), false while nothing is custom or a core window is open or a text box types; raises for a bar without `onReset`. A hint's RESET TAB click uses it.
- A test driver can switch another mod's device from outside (the VM sends no pad input): the shared variable `<core>.ui.devicetest` = `<seq> <device> <mod or *>` (`keyboard`, `gamepad`, `gamepad:<family>` or `none`), read on the same ticks as the audit request (`<core>.ui.audit`): the first read only records the sequence number, a new one for the named mod calls `core.ui.debug.device` in that mod's state; at most 80 bytes, parsed by pattern, a malformed value is ignored with one WARN. No public API.
- Tests: `focus_test` (chips on both devices, device swap, enabled and greyed clicks, a throwing action, bad `kb`, `resetFocused`), `tabs_test` (`resetLastRow`, `askReset`), the bad-input cases `kb-hint-*`, `rr-*` and `gt-askreset-*`.

- The join check for map-mod lobbies (feature `map.join`; `lua/pkg/map/join.lua`). Host: when the loaded world's package equals an installed map's `level`, core lists that map mod (its `mod.json` id and version, scope `both`) in its own local list, so presence and `core.net.hostMods` carry it; the entry is removed on the next map load. Client: when the loaded world is an installed map mod's level, core waits at most 15 s for `<core>.net.hostMods` to say `host`, then compares the host's entry for that id with the local version (`presence.compatible`, the netCompat rule). Same or compatible: nothing. Another version: the client leaves through the game's own main-menu travel (`OpenLevel "NewMainMenu"`, as the pause menu does) and core's confirm names the map, the host's version and its own. A host list with no entry, an unreadable list or none within 15 s: the client stays, one `JOIN` log line. A client without the map: the game's `HandleTravelError` / `HandleNetworkError` on the title menu queues a confirm that says the lobby couldn't be joined and that a map mod may be missing (it names the map folder only when a validated one is known; the game's failure carries none). Everything from the host is only compared with locally installed map mods; the only outside text shown is a strict version. With no map mod installed the host lists nothing and a client only watches for the failed join. No public API.
- Tests: `map_join_test` (every row of the story's I/O matrix and the service over fakes) and the `mm-join-*` bad-input cases.

- One keyboard map, the same on every page. Reset row **Delete**, reset tab **Shift+Delete** (opens the confirm), search **Ctrl+F**, details **F2**, full text **F1**, tabs **Q / E**; no other printable key is an action. `WBP_<name>Screen`'s `OnPreviewKeyDown` reads the key event with its Shift and Control state (never text): `NavKey` 6 Delete (Shift up), 7 Shift+Delete, 8 Ctrl+F, 9 F2, 10 F1; 1 to 5 are the pad's (X, Y, LB or Q, RB or E, R3). `focus.lua` maps them: 6 resets the focused marker row (`onReset(handle, "keys")`, as the pad's Y), 7 opens the window's tab-reset confirm (as X), 8 to 10 run the window's new `actions.search`, `actions.details` and `actions.fulltext`. A window without marker rows or a reset bar takes `actions.resetRow` and `actions.resetTab` for 6 and 7. Each is left to the text box while one types (the keys are the box's); an unbound key does nothing (one debug line). Q and E still step the keyed tabs and type while a text box types. `screen.open{ actions }` accepts the five new names (`details, fulltext, resetRow, resetTab, search`).
- The keyboard's X, Y and R no longer act: NavKey 1, 2 and 5 come from the pad only (`Gamepad_FaceButton_Left`, `Gamepad_FaceButton_Top`, `Gamepad_RightThumbstick`). The hint glyphs and the filter line's CLEAR glyph on the keyboard still show the old X, Y and R tiles until the key chips of story 39 replace them (they are drawn, not actions).
- Game screens: `<Core>_TabKeysCount` returns five more values (Delete, Shift+Delete, Ctrl+F, F2, F1 first presses; the modifiers are read from the key event's `FModifierKeysState`), and no longer counts the X and Y keys as y and x. `tabs.lua`'s key loop runs Delete as the pad's Y and Shift+Delete as X.
- Tests: `focus_test` (every key of the matrix: each action key, the keys inside a text box, the pad's X and Y unchanged, unbound keys, Q / E in and out of a text box), `tabs_test` (Delete, Shift+Delete), the bad-input cases `kb-action-*`.

For players: The same keyboard shortcuts (Delete, Shift+Delete, Ctrl+F, F1, F2) work on every Nucleus page.

- Installed map mods in Create World's MAP choice (feature `map.mods`; `lua/pkg/map/mods.lua`, `lua/pkg/map/choice.lua`). A mod whose `mod.json` has a `map` block (`level` under its own `/Game/Mods/<Folder>/`, `name`, optional `credits`), is turned on and has its `<Folder>_P.pak` enabled is added to the MAP choice after the game's four maps; creating the session with it selected opens its level (solo included) by replacing the map of the game's own `OpenHostedMap` travel (the pre-hook rewrites its argument; an `OpenLevel` on top of it was undone by the game), and the map service sets it up as for any level. The block is validated (types, sizes, charsets, a level outside the mod's folder, a stock or repeated name each skip that mod with one `MAPMODS skipped` line); with no map mod installed nothing is registered and nothing changes. The option is matched only against the local list (nothing from another player is used). No public API.
- Tests: `map_mods_test` (every row of the story's I/O matrix), the `mm-*` bad-input cases, the `mapmod` scenario (a fixture map mod from the map kit's `DemoMap_P.pak`; VM) and `deploy.ps1 -Scenario mapmod`.

For players: Installed custom maps appear in Create World's map choice.

### Fixed

- Game-update V8.3.3 story 68 (CWAUDIT): the game's restyle now keeps a picker's value in the theme's font. On Create World's first tab the Start Game page's preset picker value (`MultipleSelectBox_11`) stayed in the game's own font (28, the game's colour) at the open while every other picker read the theme's 22; it was restyled only after a tab change, and the UI audit's R1 rightly faulted it (`AUDIT cw-expedition FAULT R1 ... value 28 > rowTitle 22`, Custom Game Settings' `screen-tabs`). Core's tick now checks each styled picker's value font every 500 ms and styles it again when it is not the theme's (`GL._fixValues`); the game's ScaleBox factor was not the cause (1.00 in both looks, VM `createserver` `WTPRESET` and `WTPICKER` lines). Unit case in `test/unit/game_look_test.lua`. For players: the preset picker value on Create World's first tab now matches the other pickers' size and colour.

- `check.ps1` expects the version a dev build stamps (`next-version.ps1`, when the workspace tool is found), not the repo's `mod.json`, which stays at the last release (found in the story 4 VM run).

- Game-update V8.3.3 story 53: the game rows' look inside V8.3.3's World Settings tab groups. Core's focus tick read only the direct children of the body (`VerticalBox_202`), but V8.3.3 puts the rows in the four tab groups inside it, so under the Nucleus theme no row was found: a hovered or focused picker arrow stayed idle and a focused row's strip stayed off (known failures ROWLOOK, ROWARROW, ROWBAND). The tick now also reads the host-table rows one level inside a body child that is not itself a row, only in a group that is alive and drawn, re-found by child walk every tick (no object kept); a hidden or gone group is skipped without a WARN. Rows directly in the body, the first page's `pageRows` and the owner's mode are unchanged. Tests: `game_look_test` (grouped screen: arrow hot and idle, band, hidden group, dead group, old layout), createserver `ROWARROWHOT`, `ROWARROWIDLE`, `ROWBANDFOCUS`, `ROWBANDIDLE` and the shots `wt-rowfocus-nucleus`, `wt-rowfocus-stock`. Lua only. For players: in the Nucleus theme the World Settings rows light up again: a picker's arrows take the accent under the pointer and the row you are on with the keyboard or pad gets its band.
- Game-update V8.3.3 story 40 (story 27's F27-2): `core.ui.game.worldTabs` asks the game's own `Select()` on a World Settings tab only when the bar and all four of its `Groups` and `Tabs` entries are alive (`KismetSystemLibrary:IsValid` as a UFunction, via `C.alive`). On V8.3.3 the game's group-show loop read through a null element of `Groups` and crashed the game (access violation, called from Lua inside a hook, story 27's dump; rare, 1 in about 14 runs). A bar that is being opened or rebuilt now skips the call, logs one WARN per open (`... is not alive yet ...`), keeps the wanted tab and asks again at the next poll (`stats().skips`); a new open drops it. The older `core.ui.game.tabs` code never calls the game's `Select()` and is unchanged. Tests: `worldtabs_test` (null/dead group, missing/dead tab, dead bar, retry once, new open), bad-input `wt-select-noscreen`, createserver `WTGUARD` (selects during the open). The cause of the crash stays hypothesized (story 27). For players: none (a rare crash opening the match setup is less likely).
- Game-update V8.3.3 story 30 (test driver only, no player-visible change): the `themes` driver's LOBBYMM steps handle Mod Manager's nucleus-build alert: when a second window is open after MANAGE MODS it logs `LOBBYMM <theme> version alert` and dismisses it with Escape before the open and close checks, and before each lobby-button click it asserts no Mod Manager window is open (`LOBBYMM <theme> no Mod Manager window is open before the lobby-button click`), so a left-open window fails with its own cause, not as a party result. `check.ps1` expects the new line. For players: none.
- Game-update V8.3.3 story 15: one left edge on the game's World Settings. A marker row (`row.create{ marker = true }`, which Custom Game Settings places in the Expedition, Crew and Enemies tabs) reserves `theme.marker.column` (16 units, about 7 px at 720p) before its label, so its label sat right of the game's own labels in the same tab (the 43 stagger of story 7's shots). `core.ui.game.worldTabs` now pads the left of each game row's label in a tab group that holds a marker row by that column (the label's slot `Padding.Left`, recorded first, once per label however often the group is polled, and written back when the group holds no marker row, on `remove`, on a closed or lost screen and at unload; a tab with no marker row is never written), so the dots live in a left gutter and the labels of a tab share one edge. A game row that starts with a check box (all of Crew's, some in the other tabs) is left alone: its label sits in the check box's content slot, where `Padding` can't be read (VM), so Crew keeps the game's own two edges (check-box labels 414 and the marker rows' labels 403 canvas units, VM): the one-edge result holds in Expedition and Enemies, not in Crew, and R11 judges check-box rows among themselves; aligning Crew is a follow-up. Audit rule R11 (`core.ui.debug.audit`): the left edges of the row labels in one tab group of the game's World Settings agree within `D.AUDIT_TOL` (game labels and the game-style marker rows' labels of the shown tab, tagged `edge`/`edgeKind`; a fault names the group and both edges); R8 to R10 (design-system story 34, branch `ds34`) are untouched. Tests: `audit_test` (R11 pass and fail), `worldtabs_test` (the padding, once, check-box rows never written, restored on a lost marker row, a closed screen and remove, an unreadable slot), createserver `WTEDGE`, `WTEDGEBACK`, `WTEDGEPAD`, `WTEDGESTOCK` and the shots `wt-tab0..3`. Lua only. For players: with a mod that adds rows with a custom-value dot to the World Settings tabs (Custom Game Settings), those rows' labels line up with the game's own labels in the same tab; nothing changes in a tab without such rows.
- Game-update V8.3.3 story 16 (test driver only, no player-visible change): the `menu` scenario has a perk menu step (`kinds.lua`, `KD.perkMenu`). Per theme (nucleus, then nightmare) it opens `W_MainFrame_C`, the perk tree window (parent `NNPerkMenuWidget` on V8.3.3), with a real click on the title menu's PERKS button (CUSTOMIZE first when PERKS has no rect), reads it (`PERKMENU`: one in the viewport, its parent, visible, a rect), takes the shot `th-perkmenu-<theme>` and closes it with ESC (`PERKCLOSE`); the Theme setting is put back afterwards. Nothing in core changed. For players: none.
- Game-update V8.3.3 story 14: the Start Game page (Create World's first page) under the Nucleus theme again. V8.3.3 rebuilt the page (`UNNStartGameFrame` `NNStartSurface` holds the panel Border, each choice is a `UNNStartGameChoice` button whose own brush draws the worn strip), so the restyle's names (`Image_177`, `Image_158`, `Overlay_3`..., `VerticalBox_0`) matched nothing: one WARN each, the panel and the four strips stayed worn, and the picker arrows never took the accent under the pointer. `CREATESERVER_LOOK.page` now names the surface frame (its content Border, whose name changes between builds, is found through `GetContent`) and `pageRows` the four choice buttons by name; the panel Border is drawn flat in the theme's panel colour (material off, old colour and material path recorded, `border` op) and each worn brush of a choice button (Normal, Hovered, Pressed) is switched to NoDrawType (`choice` op, the old draw types put back at restore); the arrows of the page's pickers are read from the rows directly, not from the children of one body. Tests: `game_look_test` (the page rebuilt as in V8.3.3), `thscreens.lua` (P37PAGE reads the new panel and strip and expects the game's 21 title, a `P37TREE` dump of the page). For players: the Start Game page's panel and rows are flat in the Nucleus theme as on the other windows, and the arrows light up under the pointer.
- Game-update V8.3.3 story 18 (test driver only, no player-visible change): the menu scenario's `THEMEKEEP` check expected an open window to keep nucleus after the Theme setting went back to auto, which contradicts the live follow of UI design system story 11 (an open window draws in its own theme on auto). It now expects the window's own theme (nightmare), waits up to 8 s for the retheme, and prints both the setting and the window's text-element theme. For players: none.
- Game-update V8.3.3 story 19: a choice kept by its window across a close and a reopen in another theme is drawn in the kind that theme gives (a drop-down under nucleus, the game-style choice under nightmare). Before, only a live retheme swapped it, so a nucleus window reopened as nightmare kept the drop-down. The menu scenario's `THEMESWITCH` and `FIDELITY` checks read the choice as what is drawn (the drop-down's value and face under nucleus, the real choice's `Background`, `Prev` and `Next` under nightmare) instead of the choice layout on a drop-down (the old reads answered nothing, so both failed since V8.3). For players: a window that is closed and opened again under another theme shows that theme's picker.
- Game-update V8.3.3 story 24 (tooling only): `deploy.ps1 -Staged` refuses a package whose `mod.json` differs from the source's (compared as parsed JSON), so a core built before the source moved to V8.3.3 is never installed in a VM run. The staged core package that carried the V8.3 `mod.json` made Mod Manager raise its nucleus-build alert and fail 17 checks. For players: none.
- UI design system story 45 (test driver only, no player-visible change): the menu scenario ended the game after `TABACCEPT` (every run since story 39). `pieces.lua`'s `glyphNames` read `Icon.Brush.ResourceObject:GetFName()` on the keyboard hint chip, whose icon is collapsed with no texture: `GetFName()` on that null object is a native crash no `pcall` catches. It proves the object (`IsValid()`) first. `themes.lua` no longer throws on a non-colour struct (`fmt`), the `KLOOK` check for a gear focused by a real pointer move onto its row expects no hover look (story 33 drops it while the pointer is off the control; the old check expected a face), and `run.ps1`'s `menu` timeout is 1800 s (the scenario needs about 23 minutes in the VM once it gets past the tabs step). `check.ps1` also expects the pointer wording of the KLOOK `kbm.g4` line now.

- UI design system story 41: under the `nucleus` theme a hovered or pressed enemy card on Create World's ENEMIES tab (`EnemySlot_Button_C`, `BatSlot_Button1_C`) shows the DESIGN.md hover look, the 2-unit accent frame, outline only. Cause: the card button (`Button_48`) has `NoDrawType` Hovered and Pressed brushes in the stock game, and story 36 keeps the cards out of the general restyler, so a hovered card showed no frame at all. The Create World table (`CREATESERVER_LOOK`) gains `cards`; the screen's applier sets each card button's Hovered and Pressed brush to a RoundedBox with a transparent tint (alpha 0, so the sibling icon `Image_168` is never covered), an accent outline (`gameScreen.accent`, new, with `gameScreen.frameW`, the hover frame width of `buttonStyle.standard`) and square corners, each old brush recorded first (draw type, tint, outline colour and width, rounding) and put back on a theme change, close and unload; a card that arrives later is styled at the next scan; a gone card is skipped, a card without its button or with an unreadable brush is one WARN per name. The game puts a card button's whole style back at each hover change (VM: while the pointer is on a card its Hovered brush is the game's own Border, and the stock brush returns when it leaves; the Bat card also copies its Hovered brush into Normal while hovered) and once shortly after the screen opens, which undid a single write, so each sync (100 ms) looks at every styled card and writes the frame again where a brush is no longer ours (never a new record: the first-open values stay). The outline is a `FixedRadius` rounding (0) with radius 3 (`HalfHeightRadius`, which is 1, drew a circle in the first VM shot, and all radii 0 drew nothing of the accent). `nightmare` records and sets nothing (Auto follows the screen owner's theme, nucleus on Custom Game Settings' screen): the game's own brushes (stock: the card under the pointer draws the game's Border while hovered, the other cards nothing). Tests: `game_look_test` (apply, live change both ways, restore, nightmare, a freed card, a missing button, a bad brush, a failing write, a late card, a style the game put back).

- UI design system story 37: Create World's first page (the START GAME page, `Overlay_2` of `CreateServer_C`) takes the Theme setting. Cause: the general restyler skips every class with a host table, and Create World's table styled only the CONFIGURE panel (`Overlay_0`). The table (`CREATESERVER_LOOK`) gains `page` and `pageRows` (the panel, the session type, gamemode, map and preset rows with their pickers, the arrows' hover accent), the session name box, and CONFIGURE (drawn as a text box frame: its label lies under the button), BACK and CONFIRM (`relabel`: the game's hover handlers recolour their labels, so the focus tick puts the foreground rule back). All of it is recorded, put back live on a theme change and at unload; `C.lookRows` returns the rows of both. Left as the game draws them, named in `docs/game-ui-survey.md` 4b: the Audio tab's Record and Play buttons (a native widget builds them in code: no archetype to restore from). OPTIONS (five tabs) and the match end screen were found already themed by the general restyler in the VM; the `themes` scenario now checks both, and the Start Game page in nucleus, nightmare and Auto, live, with real mouse and keyboard (`P37*` lines, shots `cs-page-*`, `op-tab*-nucleus`, `end-nucleus`). Tests: `game_look_test` (the page's table, styling, hover, restore, nightmare, a missing name, a freed widget).

For players: Enemy cards on Create World's Enemies tab keep the Nucleus look when hovered or pressed.

- The emotes page (and any other game window reached after the title menu loaded) could stay in the game's look under the Nucleus theme. The restyler's list of noticed widgets held 256 paths and dropped the oldest first, but the title menu loads hundreds of widget templates (a class's WidgetTree archetypes, under `/Game/`, which `FindAllOf` returns too) that filled it and pushed the menu's own pages out, at the first look and again at every live theme change. Archetype paths are no longer kept; the list holds 4096; the tick works a backlog off within a 5 ms budget (at least four paths); a class whose instances turned out three times not to be windows is skipped unseen. Verified in the VM with the EMOTES button's real click: the page takes the theme, follows nucleus to nightmare to nucleus live (before the fix it stayed worn after the switch back), and still does when opened again. Unit-tested.
- The themes scenario opens the emotes page by the player's path (real clicks on CUSTOMIZE, EMOTES and the back button) on the first and the third title menu.

For players: The emotes page and other game windows now take the Nucleus theme too.

- A button (or checkbox) kept its hover look (the accent frame in nucleus, the hover face in nightmare) after the pointer left it for an area with no control. In mouse mode the button's own Btn OnUnhovered now drops the look at once (a post-hook, registered once from the poll), and the window tick drops it as a backstop when no control of the window is under the pointer (also with an old pak that lacks the event). The model focus stays, so a key press continues from it; the look comes back with the pointer (row enter or tick). Keys and pad focus keep their look. Unit-tested; in-game (VM) check pending.

For players: Buttons no longer keep their hover look after the mouse moves away.

### Changed

- Release scripts story 2 (version tooling): a dev build of core (`build.ps1` run from the workspace, so `tools/release/dev-stamp.ps1` is found from the repo's git common dir) stamps the version the next release will get (`tools/release/next-version.ps1 -Repo mods/Nucleus`: plain, no -dev suffix) plus `devBuild: <commit>` into the package's `mod.json` and generated `version.lua` only; `mod.json` in the repo stays at the last release. A dependent that names an unreleased core version in `dependsOn` therefore passes its check in dev and VM runs. The native DLL is compiled with the stamped version too, because core refuses to start when the DLL and `version.lua` disagree (found in the VM menu run). `deploy.ps1 -Staged` (the VM runs) accepts a stamped package: its stale-package check ignores `devBuild` and the stamped `version`. `release.ps1` and `verify.ps1` refuse any package with `devBuild`; CI and the release clone have no workspace and build unstamped.

- The hint glyphs `x` and `y` have no keyboard glyph any more (story 38's keys are not X and Y), and the filter line's CLEAR shows no key glyph on the keyboard (the right stick's on a pad). An item without `kb` shows no key on the keyboard. Pad glyphs are unchanged.

For players: Hints show which key to press when you're using the keyboard.

## [0.52.4] - 2026-12-01

### Fixed

- UI design system story 36 (the create-world enemy cards lost their images under the Nucleus theme): the general restyler (CAP-9) treated each enemy card (EnemySlot_Button_C, BatSlot_Button1_C) as a game window, found its button's resting brush still on the worn strip material (Custom Game Settings only sets that brush's draw type to none) and gave the button core's flat button style, whose filled rounded box draws over the card's icon (a sibling Image): the icons went dark within about a minute of opening and came back when a theme change rebuilt the cards. Both card classes are on the restyler's keep list now, so the cards are never restyled under any theme setting. Unit tests: game_restyle_test (isKept for both cards).

## [0.52.3] - 2026-11-30

Game: Nuclear Nightmare V8.3 (build 26967657). UE4SS: v3.0.1-1181-g83330635. Everything below, up to the 0.45.1 section, is new since 0.45.1 and ships with 0.52.3: 0.46.0 to 0.52.2 were not released on their own, and 0.51.1 (tagged locally, never sent) is replaced by 0.52.3.


### Added

- UI design system story 25 (core 0.52.0; bound actions): `button.create`, `checkbox.create` and `row.create` (with `onReset`) take `target` (a string of 1-128 bytes or an integer) and an optional `check = function(target) -> boolean`. The handler then gets the target appended: `onClick(handle, target)`, `onChange(handle, checked, target)`, `onReset(handle, how, target)`. At click time `check(target)` runs through `C.callDependent`; false, a throw or a non-boolean refuses the action: the handler does not run, a refused checkbox keeps its state, and exactly one WARN names the element id, kind, target (capped at 64 bytes) and the reason (`target is gone` or `check raised: <first line>`). Without `target` nothing changes. Creating the same id again replaces target and check. Shared code: `C.validBinding` and `C.bindingGate` in `ui/common.lua`. Features `ui.bound`.
- `core.ui.list.setFrozen(handle, frozen)`, `core.ui.list.isFrozen(handle)` and `list.create{ freezeWhenCovered }`: a frozen list does not call `onFocus` (focus moves are recorded); on the thaw one catch-up `onFocus` runs for the current row when it differs from the last one fired. With `freezeWhenCovered` the list counts as frozen while its window is not the top window across every mod's windows (`isGlobalTop`), re-evaluated on the UI tick and on every focus move. `isFrozen` answers for either cause. Features `ui.list.freeze`, `ui.list.setFrozen`, `ui.list.isFrozen`.
- Tests (UI design system story 27; no code change): `<Core>SkelPeer`'s `peer.bound` button on the title menu (menu scenario) has a target and a check that reads a shared flag; the themes steps click it through the OS with the check true (the handler runs once and gets the target), false and raising (refused, one WARN each, the handler does not run); `check.ps1` counts the PEERBOUND line and the two WARNs.
- Tests: `focus_test` (every I/O matrix row), the bad-input cases `button-target-*`, `mm-row-target-*`, `mm-cb-*` and `mm-list-*` for each new key and function, off the game thread included. Also: `core.ui.row.setLabelAlign` (story 19) was missing from the public API table and is exposed now. The valid-key lists of the button, checkbox, row and list create errors name the new keys.

### Fixed

- UI design system story 24 (core 0.52.3): only the top window takes input, always. Tester report: after a live Theme change in Mod Manager's Configure, hover and clicks reached the Mod Manager window below Configure. `screen.lua` set a window's input state (Visible on top, HitTestInvisible below) only at open and close, only for the windows of its own Lua state, and wrote it without looking at the widget. Now one check (`SC._enforceTop`) keeps it: an open window is Visible only when it is the global top (the largest Z in the shared registry across every mod's windows) and HitTestInvisible otherwise, read from the real widget and written only on a mismatch; a covered window loses its focus look, and the global top takes focus when something had to be put right. It runs after open, every close (including lost and parent), a live retheme, a re-fit, an element change (`hostChanged`, `_rethemeEl`), the card look (`SetCardBox`, `SetCardSolid`, `SetPanelMode`, the panel look) and on every UI tick as a backstop. A window found changed by something other than this check is repaired with one WARN naming the window and the path that was running (`window 'x': it was ... (only the top window takes input); put right (path: ...)`); it never raises. The root cause was not reproduced in the VM with real mouse input on Nucleus's own test windows (a drop-down Theme row, both directions); the check is the invariant and its WARN names the path should a drift ever happen.
- Tests: `focus_test` (open, close of the top and of a middle window, a drift repaired with one WARN and a second pass logging none, no write when already right, a live retheme with and without a popup above, a re-fit and an element change, two states through the shared Z registry, a throwing widget, `loseAll`); the `themes` scenario's TOPINPUT checks (real mouse hover and click over the lower window through the upper one, after a live Theme change both ways).
- UI design system story 28 (core 0.52.2; a widget's first draw is its final look): Mod Manager's tabs changed height (and, in nightmare, typeface) on the first hover. `tabs.lua` `applyTab`, `hints.lua` `addHint` and `focus.lua`'s choice chip read their font from the cache only, and nothing had loaded it: `A.preload` ran only on a LoadMap. New internal `A.preloadTheme(th)` in `ui/assets.lua` (and `A.preloadThemes()` for every theme): loads, outside hooks, every font of the theme, the engine font and the theme's pressed and hovered sounds; a no-op returning false inside a hook or core's dispatch, and for anything but a theme table (`nil`, `5`, `{}`); never raises. It runs when a window opens (`screen.open`), when the Theme setting changes a window live (`_rethemeWindow`, before the retheme), and when a tab bar or a hint bar is created. A font or sound still missing at draw time is drawn again on the next UI tick, outside hooks (`X._laterAlso`; a hint bar rebuilds on its tick), never waiting for a hover; a font that can't be loaded stops after three tries. No new public API. Tests: `assets_test` (new: both themes, bad input, hooks, a tab bar drawn in a hook and on the tick, preloaded first draw, bounded retries, a hint bar's retry) and the bad-input cases `preloadtheme-*`; `focus_test` (a chipped choice with its font uncached: solid, a redraw queued, strong after the tick, three tries for an unloadable font; a hint bar built with its font uncached, drawn with it on the tick; a button's label and a text's font and size equal after a restyle in both themes). The chip's retry counts a try only when it redraws and clears it when the chip completes; a hint bar clears a stale `fontMiss` when a build finds the font cached.

- UI design system story 29 (core 0.52.1; content stays visible on every face): in Mod Manager (nucleus) a click that ticked a row checkbox left a red box under the pointer, the tick (the accent) drawn on the accent hover face until the pointer left. `WBP_<name>Button` `SetContentColors(N, H)` drew the label and the icon in N unless the focus look was on, ignoring the pointer; the click's re-colour came after `OnHovered`. It now draws them in H while `Btn.IsHovered()` or `FocusLook`, else N (the rule `OnReleased` already used), so every caller during hover (a checkbox's tick, a re-style, the chip branch) gets the face it is on. A dimmed button in a flat theme (nucleus) keeps its normal face when pressed, as it already did on hover (`B._faceColors` in `ui/button.lua`, which `styleBase` now draws from): the dimmed colour on the accent was 1.8:1. Nightmare is unchanged. No new entry point; a pak older than 0.52.1 keeps the old widget rule and the Lua depends on nothing in the new graph.
- Tests: `contrast_test` (new): both themes x checkbox ticked / unticked x normal / hovered / pressed x chipped / not x dimmed / not, a labelled plain button and the flat (StyleFlat) button variants; every content colour reaches 3:1 on the face under it, composited over the panel. `focus_test`: a clicked `focusable = false` checkbox is never chipped (click, ticks, keys), a focusable one beside it is. Mod Manager's screen scenario checks the tick on the hover face and after the pointer leaves (`CBHOVER`, `CBAWAY`) with two screenshots.
- UI design system story 30 (the user's test pass 2026-11-29: CREATE LOBBY, INVITE FRIENDS and CLOSE LOBBY after a live theme change, then MANAGE MODS crashed the game; the minidump: `FName::ToString` reading 0x0 under UE4SS's Lua `__index`; the cause, a member read on a freed UObject inside the click hook, is inferred from that minidump: the VM never reproduced the crash). Game widgets are touched only while alive and attached. New gate in `ui/common.lua`: `C.attached(w, top)` (alive through `KismetSystemLibrary:IsValid` as a UFunction, then the parent chain through each widget tree reaches a user widget in the viewport, or the given `top`; bounded, guarded, a raise is false and one WARN) and `C.liveWidget(w, top)`; `C.alive`'s type gate goes through `C.isUObject`. The lobby stand-ins: their label pass, the plan's calls and the box lookup go through the gate; a stand-in that left the box, died or left the menu's tree drops the record (the ones left are removed, the host's own visibility is kept for the rebuild) and every dropped name is forgotten by the game look's records (`GL._forget`: refs and the focus list). The game look: a menu button's focus swap and its style restore run only while it is on the record's screen; a widget whose path no longer resolves leaves the record (no repeated StaticFindObject miss). `FindAllOf` results are proved alive before any read (the menu seed, the general restyler's seed, the overlap audit), and so are the enemy tooltip's panel (`fn.lua`) and a game tab's first row found again by path.
- The VM themes scenario repeats the user's path with real mouse clicks in both themes (LOBBYMM: a live theme change, CREATE LOBBY, INVITE FRIENDS with Steam's dialog shot and closed, CLOSE LOBBY, the SkelTest entry's window, and Mod Manager's real MANAGE MODS, which the VM run now stages; `run.ps1 -ModManager <checkout>`).
- Tests: `attach_test` (live, destroyed, freed, detached, out of the viewport, another top, a cycle, not a UObject, a raise), and `lobby_test` and `game_look_test` cases for dropped and rebuilt stand-ins.
- Story 30, review loop 1: `C.attached` goes up from a widget tree's root to the tree's user widget only when the tree's `RootWidget` is that root (same address): a designer widget taken out with `RemoveFromParent` keeps its tree as its outer and no longer counts as attached. After the game rebuilt the lobby buttons' box, the host (`NN_PartyActions`) gets its own visibility back when the next tick wants no stand-ins (a change to nightmare) or builds none, so it is never left collapsed with no stand-ins (and never given another menu's visibility). The HUD, Journal and game-screen `FindAllOf` seeds prove each result alive (`C.alive`) before reading its path, as the menu seed does. The LOBBYMM steps check that the test entry's window closed before MANAGE MODS is clicked. Tests: a removed designer widget, a tree with no or another `RootWidget` (`attach_test`); the label pass with a dead or detached stand-in on the install tick, the real `C.attached`, the host's visibility back in each case (`lobby_test`); `_coreTick` with the real lobby module forgetting a rebuilt stand-in's names from `R.menu.refs` and `mbuttons`, a restore leaving a detached menu button untouched (`game_look_test`); the four seeds skipping a dead `FindAllOf` result (`ui_test`); a dead first row given no `SetNavigationRuleBase` (`game_tabs_test`).

### Changed

- `build.ps1` keeps main.dll's symbols beside it as `build/native-out/main.pdb` (and in the build tree); the package step refuses any `.pdb`. Symbolising a dump: the workspace's `docs/cpp-mods.md`, "Symbolising a crash dump".
- `build.ps1` also keeps every build's `main.dll` and `main.pdb` under `build/symbols/<version>-<first 12 hex of main.dll's SHA-256>/`, so a released build's symbols survive later rebuilds (never packaged).

## [0.51.1] - not released on its own (ships with 0.52.3)

Game: Nuclear Nightmare V8.3 (build 26967657). UE4SS: v3.0.1-1181-g83330635. This section and the ones below it, down to the 0.45.1 section, ship with 0.52.3.


### Added

- UI design system story 23 (core 0.51.1): `core.ui.checkbox.create{ focusable = false }` makes a checkbox mouse-only: keys and the pad skip it, a click still toggles it. A click on it gives keyboard focus back to the window's focused element (Slate focuses the clicked button, which would read as typing and stop the hover from moving the band). Unit tests in `focus_test` and `controls_test`; bad-input case `cb-focusable`.


### Changed

- UI design system story 21 (DW-222; core 0.51.0): V8.3's CREATE LOBBY, INVITE FRIENDS and CLOSE LOBBY follow the Theme setting live. They are native Slate buttons in `NN_PartyActions`, a `NativeWidgetHost` with no widget tree. Decision: no native restyle (the Shipping exe exports no Slate symbol, UE4SS has no `SWidget` headers and the host's Slate layout is in no dump, so it would write engine memory with no verified layout). Instead, under a frame theme (`nucleus`) `game/lobby.lua` (ticked from `look.lua`'s core loop) collapses the host (`SetVisibility`, a UFunction) and puts three of the game's own `UI_Button_Master_C` widgets in its box, copied from START GAME the way menu entries are; the nucleus look styles them like every other menu button. A click is named by a `HandleButtonClicked` hook and run on the next tick through the game's own `NNPartySubsystem` (`CreateMenuParty`, `InviteFriends`, `LeaveParty`); which buttons show follows `HasParty`, `IsPartyHost`, `IsPartyBusy` and `CanCreateMenuParty` (read every 500 ms; a member who is not the host sees LEAVE LOBBY). Nightmare, a setting change back, and unload remove the stand-ins and restore the host's own visibility; a layout that does not match (the host's parent is not a VerticalBox) or a failing build leaves the game's buttons with one WARN. Nothing is held across ticks but names. Verified in the VM (V8.3, account B, a real lobby): `themes` scenario LOBBYHOST, LOBBYSTAND, LOBBYNONE, LOBBYSTYLE, LOBBYCREATE, LOBBYPARTY, LOBBYRESTORE, LOBBYLIVE, LOBBYINVITE, LOBBYCLOSE, LOBBYCLOSED; shots `th-lobby-*`. Alternative kept for later: a native restyle through the host's Slate widget, if a layout for the pinned engine build is ever verified.
- Tests: `lobby_test` (the plan for every party state, install, click, live state, remove, refused layout, a faulting call, a failed build, a gone menu, unload).

- UI design system story 19 (user test pass 2026-11-28, items 5 and 8; core 0.50.0): two options for Custom Game Settings, and any mod. (1) `core.ui.row.create{ like = ..., labelAlign = "left" | "center" | "right" }` and `core.ui.row.setLabelAlign(handle, align | nil)` set a game-style row's label alignment: its justification and its slot's horizontal alignment, applied over the copied (or fallback) look at every attach; nil copies the like row's own again (a live change re-applies the look). A row without `like` refuses it. (2) A hint-bar item takes `disabled = true` (`hints.create`, `hints.set`): its label draws in the theme's new `hints.disabledInk` (the dim colour) and its glyph at `hints.disabledGlyphA` (0.4) opacity, it has no face and is hit-test invisible, and its `onClick` never runs. Core handles no keys for hint items, so the dependent ignores the key itself while the item is disabled. New entry points and keys get `bad-input` cases (`SkelTest` `nativerow`, `pieces`).
- Tests: `likerow_test` (the three alignments, nil, create's labelAlign, the bad input), `focus_test` (a disabled item: dim, not clickable, set again), `menu_test`, `tabs_test` (the key lists).

- UI design system story 18 (one capitalization rule, user test pass 2026-11-28, item 10; core 0.49.0): changed: core's own strings follow the rule (`docs/ui-style.md` in the workspace): buttons and key hints stay upper case (`BACK`, `CLOSE`, `CANCEL`, `CHOOSE`, `CONFIRM`, `CLEAR`, `RESET TAB`), the reset confirm's title is Title Case (`Reset Every {label} Setting to Default?`, the tab's label still shown as the tab shows it, upper case) and its body sentence case, and the filter line reads `Showing {n} of {total}`. In the `nucleus` theme the `windowTitle` and `caption` roles no longer upper-case their text (`case = "none"`: a window's title and a caption are drawn as written, in Title Case); the eyebrow, badges and everything in `nightmare` (the game's own look) keep their upper case. The `theme` setting's help is sentence case and says a change applies at once. No public entry point is added or changed, so there are no new `bad-input` cases; `validateLabel` still requires an upper-case `en` menu-entry label.
- Tests: `theme_test` (the `nucleus` title and caption roles as written), `focus_test` (the eyebrow role still upper-cases, the title role does not in a nucleus window; the reset confirm and filter line texts), `kinds_test` (the filter line), `notice_test` (the core strings by the rule).
- UI design system story 16 (user test pass 2026-11-28, item 7; core 0.48.0): changed: the checkbox look is two theme tokens, `checkboxOn` and `checkboxOff` (a source each). `nightmare` keeps the game's ticked / unticked textures (22, the Settings tints, unchanged); `nucleus` draws core's own flat `checkbox-on` / `checkbox-off` icons (28) tinted by the theme's accent when ticked and its dim colour when not. A checkbox takes its source from its element's theme and is drawn again on a live Theme change, its state kept; its API is unchanged and no new public entry point was added (no `bad-input` case). Game-hosted checkboxes on game screens stay the game's own.
- UI design system story 15 (user test pass 2026-11-28; core 0.47.0): choices draw as drop-downs in the Nucleus theme. A `core.ui.choice` whose resolved theme is `nucleus`, that sits in a Nucleus window (not the menu, HUD, Journal or a game screen) and has at most 12 options (the list's visible count) is made as the story 9 drop-down: the same element changes kind in place (`dropdown`, flagged `fromChoice`; `text.lua` `X._swapKind`), keeping its id, handle, place and order in its panel or row, visibility, enabled state and index; `choice.lua` `CH._fit` decides it on create, on a create with the same id (13 or more options swap back to arrows, fewer swap to a drop-down), and on a live Theme change (`X._rethemeEl`, both ways). The choice keeps its API: `choice.get` returns `index, option` (strings, kept as `el.sopts`), `onChange(handle, index, option)` runs once per real change, `set` never calls back, the choice handle is refused by `dropdown.*` (and a drop-down's id by `choice.create` and the other way round) with a clean error, and `choice.range` of more than 12 options stays a stepper. Left / Right on a focused drop-down from a choice steps one option, no wrap, with the choice's 250 ms debounce per direction (`dropdown.lua` `DD._stepEl`, called through `CH._stepEl` by `focus.lua`). A swap that fails (its widget class isn't loaded outside a hook) leaves the element as it was with one `WARN` and is tried again on the next ticks (up to 30). Nightmare output, game-hosted choices (`widget = "game"`), the menu, HUD and Journal are unchanged; no Blueprint or cook change. No public entry point is added or changed, so there are no new `bad-input` cases. Deferred: the VM screenshot of Mod Manager's configure popup under `nucleus` (not taken in the unattended run).
- Tests: `focus_test` (create, get / set, onChange, pad steps and their end, the setting both ways with enabled, hidden and panel order kept, re-create across 12, 13 options and a nightmare window staying arrows, the refused handles) and `kinds_test` (the options conversion and the handle rules).

- UI design system story 13 (CAP-9): the general restyler. Under the Theme setting `nucleus`, every other game window (the emotes page, the clothing pages, popups, tooltips, ...) is restyled by widget type and properties, with no table of window names (`game/restyle.lua`, ticked by core's 100 ms loop in `game/look.lua`; survey `docs/game-ui-survey.md` section 1). A worn-material `Border` is drawn flat in the theme's panel colour; a worn-material `Image` flat (the rule colour when its smaller brush side is 6 or less, else the panel colour); a UMG `Button` whose Normal brush is worn takes core's button style (`StyleFlat` on core's button class, recorded with its archetype); an AlumniSans `TextBlock` takes the colour of the type role whose size is nearest (colour only: font and size stay the game's). Each change is recorded first and put back when the setting becomes Auto or Nightmare (live), and at unload. New user widgets are noticed by `NotifyOnNewObject` (paths only, cap 256) plus one `FindAllOf` seed at start and whenever the theme turns to nucleus; at most 4 new paths are handled per tick, and a styled window is walked again about once a second for late children. A widget with no worn panel, strip or button is not a window and keeps its look (HUD lines, toasts). Never touched: core's and mods' widgets (`/Game/Mods/`), the Journal, the host-table screens (their tables apply), the survey's keep list (fuel gauges, nameplates, waypoints, interaction prompts, computer screens, fades, the perk hex) and a widget whose outer is a WidgetComponent. Every `UI_Button_Master_C` in such a window is found by class and takes core's menu button style, as on the title menu (story 11; focus variant on the tick). An Image with an unset size is a panel, not a rule. Nothing is queued under Auto or Nightmare; a switch to nucleus handles every path noticed and seeds the live ones. A button without an archetype stays unstyled with one `WARN`. `look.lua` gains a `border` restore op (material by path, brush colour) and hands its helpers to the restyler (`GL._x`). Not restyled yet: check boxes, sliders, scroll boxes, progress bars, selectors (CAP-1 component styles). No public entry point is added or changed.
- Tests: `game_restyle_test` (the classifiers with bad input, a fake window styled and restored, the setting live both ways, the exclusions, a gone widget, a late child, a missing archetype, a fault in a set, the cap).

- UI design system story 14 (user test pass 2026-11-28; core 0.46.0): panel polish. (1) On a game screen with `core.ui.game.tabs` (Create World, Custom Game Settings) the tab bar is pinned above the body: `game/tabs.lua` moves it out of the game's ScrollBox into the Overlay around it (top, full width; the insert pass's scan finds it there through the box manager's `stash`, so no second bar is made), and `game/look.lua` `fit` raises the body's top padding by the bar's height plus the theme's `gameBarGap` (recorded with the bottom padding and put back by the restore), so the scrollbar moves only the rows. A failed move puts the bar back in the box with one `WARN` (it then scrolls with the rows as before). (2) A `nucleus` text box keeps its size on hover: the frame, focused and disabled frames share one 1-unit width (hover only changes the colour; it was 2 units focused). (3) New theme tokens `rowPadY` and `rowGap` (nightmare 4 / 4, the game's own spacing, unchanged; nucleus 2 / 3): `listRowPadY` (a list row's extra padding above and below) and `gridGap` (a game grid's default gap, now read from the host screen's theme instead of nightmare's) come from them. No public entry point is added or changed.
- Tests: `theme_test` (the tokens, nightmare's old values, nucleus tighter, one frame width), `game_tabs_test` (the pin, a second arrange, a failed move, no Overlay), `game_look_test` (the top padding with a pinned bar in both themes, restore, no bar) and `focus_test` / `game_look_test` (the focused frame width).

- UI design system story 11 (CAP-8, user 2026-11-28): the Theme setting applies live. Core's tick reads it every 100 ms (`game/look.lua` `GL._coreTick`; it read it only when a screen opened) and restores and applies the open title menu, Create World, HUD and Journal on a change, both ways, with no restart. Every state follows for its own pieces: an open Nucleus window re-draws its card, elements and key-hint bar in the new theme (`screen.lua` `SC._liveTheme`, `X._rethemeEl`, `HI.retheme`; core's own popups, which open in an exact theme, keep it), and a mod's rows on a game screen are arranged again (`GT._retheme`, through `C.onThemeSetting` / `C.pollThemeSetting`). This replaces 2026-11-24's "applies at the next window open".
- The game's menu buttons are found by class: every `UI_Button_Master_C` in the whole tree of the title menu and Create World (`common.lua` `byClass` in the host tables; `look.lua` `findByClass`), so V8.3's CREATE LOBBY, INVITE FRIENDS and CLOSE LOBBY, which exist only once a lobby does, and anything a patch adds take the nucleus button style with no code change. The name list stays for exceptions. The tree is walked on open and again at most about once a second (a signature of the widgets seen plus every panel's child count), and only a change styles the new buttons. A button whose style class is neither the game's nor core's stays skipped, with one WARN.
- Known gap (V8.3 game run, 2026-11-28): CREATE LOBBY, INVITE FRIENDS and CLOSE LOBBY are not `UI_Button_Master_C` widgets. They live in `NN_PartyActions`, a `NativeWidgetHost` with no UMG tree (`FindAllOf` for `UI_Button_Master_C` and `CommonButtonBase` lists only the widgets by name, none of these three), so no Lua walk reaches them and they keep the game's look under nucleus. Closed by story 21 below.
- Note for core story 62 (the pause menu): give its host table `buttons = { ..., byClass = true }` (RESUME, OPTIONS and LEAVE are found by class anyway); nothing else changes.
- Tests: `game_look_test` (live setting both ways on Create World, the menu and the Journal; the class walk and its throttle with a new nested branch and a foreign style class; the listener bad-input cases) and `focus_test` (a window follows the setting).

## [0.45.1] - 2026-11-27

Game: Nuclear Nightmare V8.3 (build 26967657). UE4SS: v3.0.1-1181-g83330635.

For players: fixes a crash that could happen when a mod window or a mod using Nucleus picked up many game screens or widgets at once, and brings back mods' title-menu entries (such as MANAGE MODS) on V8.3.

### Fixed

- Game update V8.3 story 6: on V8.3 no dependent's title-menu entry was added (one `WARN ui menu entry: OPTIONS ... or QUIT ... is missing`). The menu's native parent now groups the column at runtime: `VerticalBox_104` holds two `Border`s, each around a `VerticalBox` (`NN_PlayActions`: START GAME, JOIN GAME and the native CREATE LOBBY; `NN_SecondaryActions`: CUSTOMIZE, OPTIONS, QUIT), so OPTIONS and QUIT were no longer children of `VerticalBox_104`. One rule now covers both layouts (`common.lua` `C.buttonBox`, `C.columnButtons`): the entry goes in directly above QUIT in the box that holds QUIT and OPTIONS, which is `VerticalBox_104` itself (V8.2.3, unchanged) or a `VerticalBox` at most two panels inside it (V8.3); QUIT is a direct child of that box in both, so the entry goes in bare with QUIT's slot, as before. `removeEntry`, unload and the late growth find the entry in either layout; the backing still grows by the column's growth. A column that matches neither still gives one `WARN` (it now names QUIT's parent and class) and adds nothing. The nucleus look styles core's entries in a nested box too (`game/look.lua` `entriesOf`, `entriesChanged` counting the column's buttons). Core logs the column's tree and the backing's sizes once per Lua state at its first insert or failure (INFO), so a patch that moves the buttons again shows in the log.
- Tests: `menu_test` V8.3 grouped-column cases (the entry above QUIT in `NN_SecondaryActions` with QUIT's slot, the backing grown and shrunk back, `removeEntry` and unload, a mixed column with one `WARN` and nothing added) and `game_look_test` row 4b (the nested entry styled, a later one seen as growth); the V8.2.3 cases are unchanged. The `menu` scenario reads the column's buttons in either layout (`MORDER`, `MPITCH` per box, `MEXTRA`, the key focus), checks `MGROW` against each layout's stock sizes (V8.3: `Overlay_0` 112, `NN_FieldNavigationBacking` 282, both collapsed) and `MCOVER` against QUIT's group `Border` on V8.3, and fails cleanly without an entry (no Lua error from `fingerprint` or `sevAfter`); `thscreens.lua` finds the entry in either layout.
- Core story 63: `Nucleus_Ref` could crash the game (seen with Custom Game Settings' `presets` in the VM). The first weak handle to an object without a serial number went through UE4SS's own serial allocation, which calls the engine's `KismetSystemLibrary:Conv_ObjectToSoftObjectReference` and copies the returned soft pointer with UE4SS's types: UE 5.6's `FSoftObjectPath::SubPathString` is an `FUtf8String`, which UE4SS copies as UTF-16, reading twice its buffer. Every first handle to an object with a sub-path (any widget under the game instance) over-read; it crashed when the buffer ended at an unmapped page. Core now never calls that allocation: a slot's own serial is used when it has one; otherwise core runs the same engine function through `ProcessEvent` on its own zeroed parameter block, the engine's return property destroys the result (`DestroyValue`, as UE4SS's Lua UFunction calls do), and the serial is read back from the slot. One helper (`core_shared` `make_weak`) serves `Nucleus_Ref`, the evac and function interception.
- Weak handles judged liveness by UE4SS's "pending kill" bit, which UE 5.6 defines as `RefCounted` (bit 29); destruction is `Garbage` (bit 21). So a destroyed actor (after `K2_DestroyActor`, before GC) was still referenced and dereferenced, and a ref-counted live object was refused. `Nucleus_Ref`, `Nucleus_Deref` and every weak pointer core resolves now use UE 5.6's flags (`Unreachable` bit 28, `Garbage` bit 21) and core's own index + serial check: `Nucleus_Ref` refuses a destroyed actor (`... (being destroyed)`) and an earlier handle to it derefs to `nil`.
- The public API is unchanged. New error texts only for cases that couldn't be reported before: `Nucleus_Ref: internal error: no serial number for address ... (the engine's path is unavailable; logged)` and `Nucleus_Ref: internal fault while getting the object's serial number (logged); ...`. A slot whose serial is still 0 after the engine call gets the existing `... (slot changed while referencing)` text, and a `WARN weak pointers:` line once.

### Added

- Tests: `<name>WeakSerialTest.exe` (`weakserial_cli.cpp`, never packaged) and `native/test/weakserial.tests.ps1` (run by `test.ps1`): every serial-acquisition outcome (existing, allocated, still zero, slot changed before or after, faults, engine path missing) and the flag combinations (bit 29 alone live, bits 21 and 28 dead). The `bad-input` scenario's `refstress` cases (`test/SkelTest/Scripts/refstress.lua`): a TextBlock 60 deep under 1000-character names (a ~60 KB sub-path, the crash's repro), 500 fresh objects referenced, dereferenced and freed in one tick, a destroyed actor, a forced GC, and 300 handles to the menu's objects checked after travel.

## [0.45.0] - not released on its own (ships with 0.45.1)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: with a pad that Steam Input manages (a PlayStation, Switch Pro or Steam Deck pad, or an Xbox pad with Steam's "Enable Steam Input for Xbox controllers" on), mod windows show that pad's own button glyphs, taken from your Steam install. Everything else keeps the Xbox and keyboard glyphs. So far only an Xbox-layout pad in Steam Input mode has been tried; PlayStation, Switch and Steam Deck pads are untested.

### Added

- Core story 58: Steam Input glyphs for the connected pad. `core.ui.device()` returns a second value while the gamepad is current: the first Steam Input pad's family (`xbox`, `playstation`, `switch`, `steamdeck`, `steam`, `generic`), or `nil` when Steam Input manages no pad, is unavailable or the natives are missing; its first value and the keyboard's single value are unchanged. `core.ui.debug.device("gamepad:<family>")` overrides both (plain `"gamepad"` overrides the family to none). A change of family fires the device listeners. Key-hint bars (windows and game screens) show Steam's glyph PNG per key (medium, light; `theme.hints.steamStyle` records that style and is not read: changing it has no effect) through the internal file-texture source kind `pad` (`filetex.lua` `FT.acquirePad`: imported outside hooks only, shared, released with the hint), and Kenney's glyph for any key Steam can't give. Lua calls the natives only outside hooks; `PadFamily` at most every 250 ms, `PadGlyph` once per key per family (answers and failures kept until the family changes). Features `ui.device.family`, `ui.hints.steamglyphs`.
- `Nucleus_PadGlyph(key) -> true, stagedPath, width, height, family | nil, reason` and `Nucleus_PadFamily() -> family | nil, reason` (`native/src/padglyph.hpp`, game thread only). They reach the game's already-loaded `steam_api64.dll` (Steamworks 1.57) through `GetModuleHandleW`/`GetProcAddress` and core's own minimal declarations (`native/src/padglyph/steam_input.hpp`; no Steamworks headers or libraries, no `LoadLibrary`, no `FreeLibrary`), start Steam Input lazily with `Init(true)` once per process, call `RunFrame` at most every 100 ms, and use only `GetConnectedControllers`, `GetInputTypeForHandle`, `GetActionOriginFromXboxOrigin` and `GetGlyphPNGForActionOrigin` (no manifest, no action sets, no input read); every Steam call is SEH-guarded and a fault turns Steam Input off for the session. Steam's path is checked as an untrusted file: absolute, `.png`, under `<Steam>\controller_base\images\api\` (the folder of the loaded `steamclient64.dll`) lexically and by its final path, then the image checks (hard links, 262144 bytes, strict PNG at 1..256 px), and staged as a canonical copy in `NucleusData/images` through the same staging folder as `Nucleus_ImageFile`. Answers are cached per (pad, key). One INFO line for "no controller", one WARN per cause for "steam input unavailable: <cause>", one WARN per key and reason for a path or file problem. The destructor calls `Shutdown` only if core called `Init`. Before the first engine tick both answer `nil, "steam input not started (before the first engine tick)"`.
- `native/src/image/file.hpp`: `take()`'s absolute-path variant (`Request.absolute`: the path rule `valid_abs_png`, lexical containment under `root`, then the existing final-path containment and checks); `image.hpp` `shared_stager()`; `core_shared.hpp` result kind `TrueTextIntsText`.
- Tests: `<name>PadGlyphTest.exe` (`padglyph_cli.cpp`, never packaged) and `native/test/padglyph.tests.ps1` (run by `test.ps1`; skipped under `NN_CI=1` or without the build): the key -> EXboxOrigin and type -> family mapping, the glyph root, and the absolute take over generated PNGs (good files, every path rule, outside the root and a prefix-sharing sibling, a junction, a hard link, a folder, missing, too large, too big, not a PNG, a bad CRC, one staged copy per content). `focus_test`'s story 58 block (the I/O matrix with stubbed natives and import: the override, a Steam pad, a bad path and an import failure per key, no Steam API, plain gamepad, keyboard, the real CommonInput read, a pad swap, no controller, the 250 ms throttle, inside a hook, a raising or missing native). The `pg-*` and `off-pg-*` bad-input cases (`test/SkelTest/Scripts/padglyph.lua`) and the menu scenario's `PGDEVICE`, `PGKENNEY` and `PGANSWER` steps (`pieces.lua`).

## [0.44.0] - not released on its own (ships with 0.45.1)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For map makers: the satellite levers can move between matches, as on stock maps.

### Added

- Core story 56: satellite lever spots picked at random. Settings appended to two marker kinds (`unreal/map-markers.layout` gains their lines; every existing line is unchanged): the Start marker's `LeversMin`, `LeversMax` and `LeverGroupMin` (integers, clamped 0..64 in the editor, default 0) and the Lever marker's `Group` (a string). The rule is off while `LeversMax` is 0: every lever spawns and the log is unchanged. With it on, once per match the host keeps k Lever markers, k = lo + pick(hi - lo + 1) - 1 with lo = max(`LeversMin`, 1, groups x `LeverGroupMin`) and hi = min(`LeversMax`, markers), at least `LeverGroupMin` from every named group (groups in name order, drawn without replacement, then the rest from every lever not yet kept), and spawns only those (`OK PICK levers kept <k> of <N> (min <a> max <b> groupMin <c>): <names>`, an `OK SKIP Lever marker=<m> group=<g> not picked` per unpicked marker). Nothing is destroyed and no RPC or replicated state is added: the game's `AllHavePoweredOn?` (`GetAllActorsOfClass`), the Journal's lever count and clients see only the spawned levers. A rule that can't be met (a value that isn't an integer 0..64, `LeversMin` > `LeversMax`, a group with fewer than `LeverGroupMin` levers, groups x `LeverGroupMin` > `LeversMax`, `LeversMin` > the markers) is one `FAIL PICK levers: <why>; kept all <N>` and every lever spawns. A bad `Group` (not printable ASCII of at most 128 characters) is one `FAIL PICK Lever marker=<m>: Group <why>; treated as no group`. A generator's `Equipment` entry naming an unpicked lever is left out with an `OK PICK` line; a generator whose `Equipment` names only unpicked levers is skipped with `OK SKIP ... Equipment only names unpicked levers` (no FAIL). New internal functions `M.planLevers` and `M.checkLeverRule` in `lua/pkg/map/setup.lua`; `M.checkEquipment` takes the unpicked set (no public API change).
- Tests: `map_setup_test`'s story 56 block: every row of the story's matrix through `M.planLevers` with `pick` injected (rule off, no Start marker, no markers, every pick outcome of the 8-marker case with its group minimum, 500 default picks reaching k 2, 3 and 4, the group draws in name order, max above the marker count, each infeasible rule and bad value, a bad or non-string `Group`, an out-of-range pick), `checkEquipment` with unpicked levers, and the lever section in a level: only kept levers spawn, one pick per world (a doubled LoadMap, the BeginPlay deferral), a client never picks, the FAIL PICK cases spawn all, the generator's Equipment left out or skipped.

## [0.43.0] - not released on its own (ships with 0.45.1)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For map makers: the evac helicopter comes in over a computer's Landing, wherever the computer stands. Proven on the host; clients get the same fix, unconfirmed until a pair run.

### Fixed

- Core story 57: on a kit level the evac helicopter arrived from the computer's side and short of a distant Landing (the game starts it 50 m in front of the calling player and 250 m up), and on clients it, its waypoint and the game state's `HelicopterEvacLocation` went to the world origin (`BP_Radio_C.HelicopterLocation` isn't replicated). In every world with the Start marker, on every machine, the map service now hands the computer -> Landing pairs to core's native part (`OK EVAC armed <n> computer(s)`, or one `FAIL EVAC <why>` per world, after which the game's own evac runs); every other world clears them, so stock maps are untouched. Two read-only `ProcessLocalScriptFunction` pre-callbacks then write the Landing into the calling radio's `HelicopterLocation` before its `HeliEventALL` body runs (the radio matched to the nearest registered computer within 100 uu), and move the new showcase helicopter, in its `ReceiveBeginPlay` in the same frame, to the Landing + 50 m toward where the game spawned it + 250 m up (`native: OK EVAC heli start=... target=... from=...`). Its speed, tick, rotation, the radius and its timers and the reinforcement flight stay the game's. Proven on the host (the VM's demo-evac); clients get the same fix, unconfirmed until a pair run.

### Added

- `Nucleus_MapEvac(x1, y1, z1, lx1, ly1, lz1, ...)`, core-internal (`native/src/evac.hpp`): plain-number pairs (a multiple of 6, at most 64 pairs, finite, |v| <= 1e7, game thread), no arguments clears; a function not loaded or a property of the wrong type is `nil, reason` with the table cleared. Its two callbacks are registered once and unregistered in the destructor (the unloading line now counts 5 hooks); core's own Lua stopping clears the pairs (`evac: cleared <n> pair(s) (Nucleus Lua stopped)`).
- Tests: `map_setup_test`'s evac block (the pairs on the demo level with a computer without a Landing skipped, the cap, the host and the client, a client armed from the LoadMap alone, a stock world cleared, a failed travel, the native's `nil, why`, a raising native, a refused clear, the helicopter's class not loading, the native missing); the `evac-*` and `off-evac-*` bad-input cases (`test/SkelTest/Scripts/evac.lua`); map-spike's `demo-evac` scenario.
- Tests (story 57 matrix audit): the evac's geometry (the nearest computer within 100 uu, the helicopter's start with its (1, 0, 0) fallback under 1 uu) moved unchanged into the header-only `native/src/evac/geom.hpp` (no UE4SS), which `evac.cpp` uses; its console test build `<name>EvacTest.exe` (`evac_cli.cpp`, never packaged) and `native/test/evac.tests.ps1` (run by `test.ps1`; skipped under `NN_CI=1`) cover PLAYER_AT_PAD (0, 0.5 and 0.999 uu, straight above the pad; 1 uu uses its own direction), demo-evac's numbers, NO_MATCH (100.1 uu none, exactly 100 uu a match, the nearer of two, the first of a tie) and the Z component in the match distance.

## [0.42.0] - not released on its own (ships with 0.45.1)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For map makers: snowmobiles, snowcats, fuel pumps and gas cans on custom maps.

### Added

- Core story 54: the map marker kinds `BP_Marker_Snowmobile`, `BP_Marker_Snowcat` and `BP_Marker_FuelPump`, appended to the frozen layout (`unreal/map-markers.layout` gains their blocks and `E_MarkerItem` gains `2 NewEnumerator2 "GasCan"`, its `E_MAX` entry moving to 3; every other line is unchanged). Both vehicle kinds have `Fuel` (a real, 0..100, default 100, set on the class default object so the golden layout shows `default="100.000000"`) and `InfiniteFuel` (a boolean). On the host a vehicle spawns at its marker + 100 Z with the marker's yaw only; right after `SpawnActor` (whose BeginPlay rolls a random fuel) the game's silent reliable multicast sets the marker's `Fuel` (`SetFuelLevelMulti` on `BP_Snowmobile_C`, `SetFuel` on `BP_Snowcat_C`), read back as `OK WIRE <kind> <class> marker=<m> at <loc> fuel=<f> infinite=<bool> bReplicates=true` with an `OK POS` against the lifted, yaw-only transform. A bad `Fuel` or `InfiniteFuel` is `FAIL WIRE <kind> <marker>: ...; skipped`; a setter that isn't callable is `FAIL WIRE ... fuel setter: ...` (the vehicle keeps the game's random fuel). An `InfiniteFuel` vehicle is kept full from the 1 s loop (new part `FUEL`, host only, one core weak handle per vehicle): below 99 it gets the setter with 100 (`OK FUEL kept ...` once per vehicle), a perk's 200 is left alone, a gone vehicle is dropped and its handle freed. A fuel pump is `GasPump_Interactable_C` at the marker's full transform (`OK WIRE pump ... bReplicates=true Fuel=<f> NN_GasPump=ok`; its BeginPlay rolls its own fuel, as on stock maps, so any 0..100 passes). Item value 2 is the gas can (`Item_GasCanster_C`, its class default `Fuel` 100). No class is made to replicate.
  - The `map_setup` unit cases: lift and yaw-only placement, the fuel held after BeginPlay's roll, the pump's full transform, the gas can, the keeper (refills below 99, ignores 99 and 200, a vehicle without InfiniteFuel untouched, a gone one dropped once with its handle freed, a throwing setter, handles freed on a new world), every bad `Fuel` and `InfiniteFuel`, a missing setter, a readback off by 0.5, a missing snowcat or pump class (only that kind fails), the BeginPlay deferral, a client.
- CoreGen: a marker setting's real class default (`FMarkerVar.DefaultReal`, logged `MARKER ... default <name>=<value>`).

### Changed

- The `ORDER game state BeginPlay` line's section list names `pump` and `vehicle` too (after `inside`, before `generator`); the preload loads 19 game classes.
- `build.ps1`'s blueprint step expects 20 map files (19 markers and `E_MarkerItem`).

## [0.41.0] - not released on its own (ships with 0.45.1)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: on Create World, a mod can mark the settings that differ from Default (a dot on a row, on an enemy card,
and after a tab's name) and reset a whole tab with X.

Also for players: with the Theme setting on Nucleus, the title menu's own buttons (and Mod Manager's MANAGE MODS) take the
flat Nucleus button look too; they keep the game's font and size, and do exactly what they did.

Also for players: a Theme setting for Nucleus (Auto, Nightmare, Nucleus) picks the look of every mod window. Mod windows
that name no look now match the game's own screens more closely (its fonts and button tints, the game's selection
highlight on the focused control, no red band or chip).

Also for players: in the Nightmare look, mod windows now look like the game's Settings menu: its worn panel behind the
window, its slim scrollbar, the game's worn strips drawn without stretching, and the game's arrows on option pickers
(hidden at the first and last option, as the game's). Mod buttons, checkboxes, option arrows and tabs click with the
game's own sound, in both looks. Nucleus windows keep their flat look and get a slim flat scrollbar. The new looks need the
recooked Nucleus pak that ships with this version.

Also for players: Create World now has the clean Nucleus look when Custom Game Settings asks for it or the Theme setting is Nucleus (centred tabs with a line under them, a flat panel, option titles and values on one type scale), and the Theme setting reaches Create World too. Rows no longer slide under SAVE WORLD PRESET: the list scrolls.

Also for players: ESC (and B on a pad) now goes back on Create World's CONFIGURE panel, as its footer says. Mod windows
can use a standard frame (a title outside the window, centred tabs, dividers, a scrolling body, a key-hint footer);
only the focused control highlights now (not its whole row), labels sit centred on their checkboxes and icons, and the
Q and E key glyphs are the same size.

Also for players: the Theme setting now reaches the title menu, the match HUD and the Journal too. On Nightmare or
Nucleus every mod element there takes that look, and on Nucleus the game's own texts, the title menu's backing and its
divider are drawn in the clean look (the game's buttons and art keep theirs). Auto keeps the game's look there. A change
shows at the screen's next open (the HUD at the next map).

Also for players: in the Nucleus look, buttons and text boxes have a look for every state: a flat face with a thin
frame, a red frame when hovered or focused with the keyboard or a pad (no red block any more), pressed a little lower,
and a dimmed disabled look; the main action of a screen can be a light "primary" button. Text boxes show their
placeholder, caret and selection in the Nucleus colours. On Create World with the Nucleus look, the game's own SAVE WORLD
PRESET, UPDATE, DELETE and CONFIRM WORLD SETTINGS buttons and the preset name box look the same (except that the game
animates their press itself, so they don't sink when pressed), and go back to the game's look with it. In the Nightmare look a disabled mod button now looks like the game's (a faint strip, not faded).

Also for players: mods can now show drop-down lists, a "SHOWING 2 OF 6" line with the active filters and a CLEAR (R
on the keyboard, the right stick pressed on a pad), status badges, progress bars, a busy spinner and confirm dialogs,
all in the Nightmare and Nucleus looks. Tooltips on mod windows now look like the game's own (Nightmare) or the
Nucleus card. Create World's "reset this tab" question (X on a tab) now has the new dialog look in each theme.

### Added

- UI design system story 9 (CAP-1; features `ui.dropdown`, `ui.filterline`, `ui.badge`, `ui.progress`, `ui.spinner`,
  `ui.confirm` and every function of them, `ui.tooltip.themed`): the new kinds, each a `core.ui` module reading only
  theme tokens (`t.dropdown`, `t.filterline`, `t.badge`, `t.tooltip`, `t.progress`, `t.spinner`, `t.confirm`; colours
  `badge.<level>.{ink,border,fill}`, `track`, `fill`; assets `M_NN_WornPanel`, `hp_bar`, `hp_bar_fill`, the Bold face).
  - `dropdown.create{ id, options (1-64; a string or { text, count 0..999999 }), selected, onChange, place, enabled,
    tooltip, width (96-1024) }`, `get`, `set`, `setOptions(h, options[, selected])`, `setEnabled`, `setVisible`,
    `remove`, `isShown`, `isOpen`, `close`. The open list is core's internal window `#dd` under the control (above it
    near the screen's bottom; `WBP_<name>Dropdown` `ViewportBox`), at most 12 options high (it scrolls past), closed by a
    choice, B, Escape or a click outside; A or Enter opens and chooses, the D-pad or arrows move; `onChange(handle,
    index, text)` once per real change. nightmare: the worn strip with the selection material on hover, focus and while
    open, the game's `arrow_right` turned down, the list on `M_NN_WornPanel`; nucleus: story 8's flat face and accent
    frame, core's chevron (up while open), the list in its divider frame with the rowFocus band and an accent bar.
  - `filterline.create{ id, place, shown, total, filters (up to 64; 8 plates, then +N), onClear }`, `set`, `setVisible`,
    `remove`, `isShown`: SHOWING {n} OF {total} (core strings), the plates, CLEAR (a core button with core's R / right
    stick glyph) while a filter is set; a click on it, R or the right stick pressed (the window's `NavKey` 5) runs
    `onClear`.
  - `badge.create{ id, text (1-32), level = neutral | info | warn | error | off, place }`, `set(h, text[, level])`,
    `setVisible`, `remove`, `isShown` (nightmare derived: outline-only caption plates in the banner inks).
  - `progress.create{ id, value, steps (2-10), place, width }`, `set`, `setVisible`, `remove`, `isShown`: a bar (0..1)
    or step progress (done steps); nightmare the HUD's `hp_bar` track with the fill flat in the light text colour
    (`hp_bar_fill` is red; theme `progress.fillTexture` off).
  - `spinner.create{ id, place }`, `setVisible`, `remove`, `isShown` (a `CircularThrobber`: nightmare the menus', nucleus
    8 flat dots).
  - `confirm.open{ title (1-64), text (1-400), confirm, cancel (1-64), onConfirm, onCancel, screen }`, `close()`,
    `isOpen()`: one at a time (`<core>.ui.confirm.open: a confirm is already open`), in `screen`'s theme, CANCEL focused,
    `onConfirm` or `onCancel` once after the close. The tab reset confirm (core story 59, window `#reset`) uses the same
    dialog with its strings, counts and RESET TAB focus kept.
  - Every element's tooltip shows in its theme's tooltip widget (nightmare `W_ToolTip3_C`, nucleus `WBP_<name>Tooltip`);
    a class that can't be made: plain text with one `WARN`.
  - The recooked pak: `WBP_<name>Dropdown`, `Option`, `FilterLine`, `Badge`, `Progress`, `Spinner`, `Tooltip`, core's art
    `T_Chevron`, `T_Tick`, `T_GlyphR`, `T_GlyphRs`, `WBP_<name>Screen` `SetCardFlat` and `NavKey` 5 (R,
    `Gamepad_RightThumbstick`). `build.ps1`'s editor build passes `-NoHotReloadFromIDE` (another project's editor with
    Live Coding no longer blocks it).
  - Tests: `kinds_test` (every validation text, the list's place and size, the filter line's parts, the segments, every
    entry point off the game thread), `theme_test` (the new tokens, inks, the setters' lint, an accent swap),
    `focus_test` (the drop-down by mouse, keys, outside and `setOptions` while open, the flip, NavKey 5, the confirm, the
    themed tooltips), `versioning_test`; SkelTest `kinds.lua` (`kd-*` cases, `DDMOUSE`, `DDPAD`, `DDOUTSIDE`,
    `FILTERLINE`, `CONFIRM`, `TIPLOOK`; shots `th-dd-open-*`, `th-confirm-*`, `th-tip-*`) and `THEMESWITCH` over 16 kinds
    (shots `th-kinds-*`).
  Review fixes: text limits count characters (UTF-8 code points; more than 4 bytes per character refused unread); a
  drop-down list or confirm whose widget went closes (its old callbacks) before the next open sets new ones; a
  progress segment with no texture for its state draws flat (nightmare's done segments no longer keep `hp_bar`); an
  internal window's flat card falls back to the theme's panel colour when its spec's fill is clear; `kd-*` cases for
  every handle function (forged and wrong-type handles).

- UI design system story 10 (CAP-8): the game's menu buttons in the nucleus look. No new public API or feature.
  - With the Theme setting on Nucleus, the title menu's eleven buttons (START GAME, JOIN GAME, CUSTOMIZE, OPTIONS, QUIT,
    PERKS, BACK, EMOTES, SKINS, the ONLINE / LAN tabs; the game's `UI_Button_Master_C`, a CommonUI button) and every
    other button in its column (core's menu entries: Mod Manager's MANAGE MODS; mods name nothing) draw story 8's
    standard button look: surface face in the divider frame, hover and key or pad focus the plate in the 2-unit accent
    frame with a white label, pressed sunken, disabled sunken in the separator frame; the selected tab shows the hover
    look. Labels keep the game's font, size and spacing; padding, sizes and sounds are the game's, so nothing moves.
    Auto and Nightmare change nothing; a change applies at the next open; the buttons go back to the game's look at the
    next open on Auto / Nightmare and when core unloads (hot reload).
  - How: a CommonUI button draws every brush and label colour of every state from its style class's default object.
    CoreGen generates core's own 15 style classes (`/Game/Mods/<Core>/UI/MenuButton/`: per game style slot Primary,
    Secondary and Tab a `BP_<Core>MenuStyle_F`, its focus variant `_Focus` whose normal look is the hover look, and
    three text styles `BP_<Core>MenuText_F_{Normal,Active,Disabled}`; the CommonUI plugin is enabled in the generator
    project). The new core-internal native `<Core>_MenuStyle(target, source, spec)` fills their default objects (the
    game style's layout, sounds and font through the engine's own property copy; the theme's colours), and core's
    single applier calls `SetStyle(<core's class>)` and `BP_OnUnhovered` on each button; the game's own hover, select
    and disable paths then draw the nucleus look. No game function is hooked or replaced, no game default object is
    written, nothing runs per frame. Key focus (CommonUI draws nothing for it) swaps a button to its slot's focus
    variant on core's 100 ms tick, only on a change. Restore is `SetStyle(<the recorded game class>)`.
  - The native validates everything before writing: the target exactly one of the 15 class paths, the source a loaded
    CommonUI style class of the same kind that isn't core's, every colour four numbers in 0..1, a width in 0..8, no
    unknown key; game thread only; refusals raise `<Core>_MenuStyle: ...`; engine memory under SEH. `bad-input`
    `menustyle-*` cases (41 per world, two off-thread).
  - The pause menu's RESUME, OPTIONS and LEAVE follow when core story 62 adds the pause menu as a host (skipped and
    recorded until then: `PBTN`).
  - Tests: `game_look_test`'s story 10 block (the fill arguments from the tokens, apply and restore, an entry's recorded
    original, the focus swap only on a change, Auto and nightmare, stopCore, a missing name and an unknown style class
    one WARN each, the native missing); the `themes` scenario's MENUBTN, MENUBTNFOCUS, PBTN (skip) and MENUBTNRESTORE
    with a SkelTest menu entry, shot `th-menu-buttons`.

- UI design system story 8 (CAP-1, feature `ui.button.variant`): button and text box styles.
  - `button.create{ variant = "standard" | "primary" }` (default standard); anything else is refused with
    `<core>.ui.button.create: variant must be one of standard, primary, got <value>` (cut to 32 characters).
  - Theme tokens `buttonStyle[variant][state]` (normal, hover, pressed, focused, disabled: `{ material, face, outline,
    outlineW, label, shift }`), `textboxStyle` (`frame`, `frameFocused`, `frameDisabled`, `text`, `caret`, `selection`,
    `disabled`, `hint`, `hintInk`) and `controlFrames`; colours `sunken`, `disabled`, `primary`, `primaryHover`,
    `primaryPressed`, derived `primaryInk` (at least 4.5:1, as `accentInk`) and `hintInk` (the colour that, at the
    engine's fixed hint alpha 0.35, `theme.HINT_ALPHA`, over the panel draws `color.placeholder`). Story 15's plain faces,
    `disabledOpacity`, `textboxWidth` and `textboxPad` are theme tokens now (values unchanged).
  - nucleus: a labelled button with the theme's face is drawn by the new CoreGen `WBP_<name>Button` `StyleFlat` (every
    state a flat RoundedBox, radius 0, with its outline; pressed 1 unit lower; its own disabled state) with its label in
    the style's foreground colours (`SetLabelForeground`, `LabelUsesForeground`); a text box by `WBP_<name>Textbox`
    `SetFrame` and `StyleBoxText` (the text colour hintInk while empty, the value colour with text). Keyboard and pad
    focus on them is their focused state (the 2-unit accent frame) in both input modes, never the focus chip or the
    underline; checkboxes, choices and sliders keep the chip. Dimmed, selected, icon-only and explicitly styled buttons
    keep story 15's faces.
  - Create World under nucleus (core's host table `buttons` and `boxes`): `Create_1`, `Create_2`, `Create_4` standard,
    `Create_3` primary, the preset box's frame `Button` and its `EditableText` drawn by the same CoreGen functions (called
    on the classes' default objects; each game button keeps its own image size and padding), the labels in the button
    role, `TextBlock_34` in the value role. Each is recorded as its archetype (`CreateServer_C:WidgetTree.<name>`) and
    restored from it (`CopyButtonStyle`, `CopyBoxStyle`); a widget without an archetype stays unstyled with one `WARN`.
    The focus tick draws a key-focused or hovered one in its focused state (the game's screen, a native
    `UNNPolishedMenuWidget`, animates hover and press itself and copies `Normal` over its buttons' `Hovered` and
    `Pressed` brushes, seen in the VM) and swaps the box's text colour on empty and filled. Known limit: for the same
    reason the pressed look (sunken, 1 unit lower) never shows on Create World's game buttons; they match core's
    normal, hovered, focused and disabled looks only.
  - The recooked pak (CoreGen `StyleFlat`, `CopyButtonStyle`, `LabelUsesForeground`, `SetLabelForeground`,
    `StyleBoxText`, `CopyBoxStyle`, `SetFrame`; the defaults unchanged); an older pak keeps story 15's faces with the one
    `theme setters` `WARN`.
  - Tests: `theme_test` (the token table, both inks' round trips, an accent swap, the lint's setter list with
    `StyleFlat`, `SetFrame`, `StyleBoxText`, `SetFaceTints`, `SetPressedColor`, `SetIconBack`, `SetMaterials`),
    `ui_test` (bad variants), `focus_test` (every state in both themes, the focused frame, the hint swap),
    `game_look_test` (Create World's buttons and box: records, restore, a missing archetype or name, the focus and hint
    ticks); SkelTest `button-variant-*`, the menu scenario's `BTNLOOK` / `BOXLOOK` (shots `th-states-*`), createserver's
    `CSBTN`, `CSBTNFOCUS`, `CSBTNOWNER`, `CSBTNRESTORE` (shot `cs-states`).

- UI design system story 1 (features `ui.theme`, `ui.screen.theme`, `ui.style.theme`): themes.
  - Two token sets with identical keys in `lua/pkg/ui/theme.lua`: `nightmare`, the game's own UI from the game
    measurements (the default for every window and element that names no theme, on every host), and `nucleus`, the
    approved mockups' flat look. Tokens: `font` (Alumni Sans by path, Medium added), `type` roles (windowTitle, eyebrow,
    tab, rowTitle, value, body, meta, caption, button, keyHint as `{ font, size, color, case, tracking }`), `color`
    (one accent `#d0443a` in nucleus, its ink computed for at least 4.5:1, banners), `space`, `focus`, `hover`,
    `pressed`, and every component table. Every `core.ui` component draws from its element's resolved theme.
  - `core.ui.screen.open{ ..., theme = "nightmare" | "nucleus" }` and any element's `style.theme` (inherited by what a
    container holds). `style.look` stays as an alias (`game` = nightmare, `plain` = nucleus); both raise
    `style.theme and style.look are exclusive`. A text's `style.font` also takes a role name.
  - Core's own setting `theme` (`auto`, `nightmare`, `nucleus`; mod.json `settings`), published as the shared variable
    `<core>.ui.theme`; read when a window opens, it overrides every window's theme (game screens too: story 5); a bad
    value is `auto` with one WARN.
  - `core.ui.theme.get(name)` (a deep copy) and `core.ui.theme.names()`.
  - CoreGen setters for looks no engine function reaches (the generated defaults unchanged): `WBP_<core>Button`
    `SetFaceTints(N, H, P)` (each state's face tint its own: nightmare's strip at 0.72, the selection at 1.0 hovered and
    selected, 0.82 pressed) and `SetPressedColor(Use, R, G, B, A)` (a checkbox's pressed tint, the Settings menu's);
    `WBP_<core>Choice` `SetArrowTints(H, P)` (the arrows' hover and pressed brushes apart: nucleus's accent at 0.35 and
    0.6). An older pak without them logs one WARN and keeps one tint for every state.
  - Nightmare's keyboard and pad focus on a choice, slider or text box in a row: the game's selection material
    (`M_NN_CinematicSelection` at the theme's `selectionTint`) as its background, no chip padding and no red; leaving
    focus puts its own look back.
  - Tests: `theme_test` (key sets, the mockup and game values, the resolution order, the ink, the accent swap, a lint
    for look literals in `lua/pkg/ui`), theme blocks in `focus_test` and `tabs_test`, the `th-*` bad-input cases and
    the menu scenario's `THEMESWITCH` (themes.lua: every field judged, the window card included), the `pre-th-get` /
    `pre-th-names` before-connect cases, and a nucleus pass of the keyboard focus looks (`KLOOK nucleus`: the band and
    the chip drawn).
- UI design system story 2 (CAP-7): nightmare's fidelity looks, which no token value could reach. They need the
  recooked pak; an older pak keeps the old look with the one `theme setters` WARN, and a game asset that can't be
  loaded keeps that look with one WARN for the asset (assets by path at runtime, loaded lazily, never shipped; each in
  the workspace's `tools/diff-dumps.watch.json`).
  - Tokens (both themes, same keys; read through `core.ui.theme.get`): `scroll`, `window.material`, `brush`, `choice`,
    `sound`, with `theme.sounds` and `theme.arrows` (the paths).
  - Nightmare: a list's scrollbar is the Settings menu's `GraphicsScroll` (a faint RoundedBox track, a 5-unit thumb
    (0.35, 0.43, 0.44, 0.70), hovered 0.90, dragged 1.0, the outline colour, no texture); a window's card is
    `M_NN_WornPanel1` as a 9-slice Box 128 x 128, margin 0.22, white, over the backdrop; every `M_NN_WornStrip` and
    `M_NN_CinematicSelection` face (buttons, the checkbox, rows, the slider's and text box's faces, the choice's value,
    focus faces, a carried row, the lifted copy) is a 9-slice Box 128 x 44, margin 0.24; a choice shows the game's
    `arrow_left` / `arrow_right` (14 x 27.57, (0.88, 0.94, 0.94) at 0.72 / 1.0 / 0.9, padding 6/4/6/4, pressed
    6/5/6/3) collapsed at the ends, its value Medium 22 padded 12/0/12/0 on no background.
  - Nucleus: its own scrollbar (a flat 4-unit thumb in the divider colour, hovered dim, dragged the accent, no track);
    the card, faces, glyph arrows and dimmed ends as before.
  - Both: `mouse_click_pressed` when a core button, checkbox, choice arrow or tab is pressed; no hover sound (as the
    game's screen buttons and selector arrows).
  - CoreGen setters (the generator's defaults unchanged): `SetBackgroundBox(Material, R, G, B, A, Padding, SizeX, SizeY,
    Margin)` on every widget with `SetBackgroundMaterial`; `WBP_<core>Button` `SetMaterialsBox(...)` and
    `SetSounds(Pressed, Hovered)` (kept by every later `SetColors` / `SetMaterials`); `WBP_<core>List`
    `SetScrollLook(T, N, H, D, O, Size, Thickness, SlotA)`; `WBP_<core>Screen` `SetCardBox` and `SetCardSolid`;
    `WBP_<core>Choice` `SetArrowTextures`, `SetArrowGlyphs`, `SetEndMode(Collapse)`, `SetValuePadding` and `SetSounds`;
    `WBP_<core>Tab` `SetSounds`. The CoreGen log lists them per widget (`SETTERS`). Every one is set again when a
    window opens, so a window reopened in another theme shows that theme's looks.
  - Tests: `theme_test` (the nightmare and nucleus values, the carry colours, a lint pattern per new setter),
    `focus_test` (a nightmare window's card, scrollbar, Box faces, texture arrows collapsed at index 1 and the sounds;
    its nucleus reopen with `SetCardSolid` and `SetArrowGlyphs`; an old pak; a missing arrow texture and panel); the
    menu scenario's `FIDELITY` lines read back from the widgets (`OK FIDELITY nightmare`, `OK FIDELITY nucleus`) and
    the shot `th-game-settings` of the game's Settings next to `th-nightmare`.
- Custom Game Settings story 23: custom-value dots and tab reset on a game screen (features `ui.game.tabs.reset`,
  `ui.game.grid.marker`).
  - `core.ui.game.tabs.create{ ..., onReset = fn(handle, tabId) | nil }`: handed to the underlying core 55 bar, so X on
    the screen opens core 59's confirm for the selected tab (over the screen, `returnTo` the selected tab, RESET TAB /
    CANCEL, an outside click is CANCEL). RESET TAB runs `onReset` with the game tab bar's handle through
    `C.callDependent` (one WARN per bar on a throw). There is no `game.tabs.reset`: X is the only way in.
  - `core.ui.game.grid.create{ ..., marker = true | nil }`: each item sits in a core Overlay with a dot above it (core's
    `T_Dot` in `#e8b84a`, 10 units, top-right, hit-test invisible, collapsed until set); the item's click, tooltip and
    focus stay its own. `core.ui.game.grid.setMarker(h, pos, on)` and `core.ui.game.grid.marker(h, pos) -> bool`, `pos`
    the 1-based grid position (1 to 64), kept per position and drawn at every pass and open. Both raise on a grid made
    without `marker` and on a removed grid. `remove` and a fallback take the game children out of the overlays.
  - `theme.marker.gridDot` (10) and `gridDotPad` (4).
  - Tests: `game_grid_test` (wrap and unwrap, dots across passes and opens, the count, validation), `game_tabs_test`
    (`onReset` reaches the dependent with the game handle and tab id), `tabs_test` (the game-bar count); the
    `gg-marker-*`, `gg-sm-*`, `gg-mk-*`, `gt-onreset-*` and `has` bad-input cases.
- UI design system story 3 (CAP-2, CAP-3, CAP-4, core 61; features `ui.screen.title`, `ui.place.area`, `ui.place.tab`,
  `ui.game.tabs.othersTab`, `ui.hints.gameBack`, `ui.debug.audit`). Needs the recooked pak and the rebuilt DLL that
  ship with this version.
  - The standard panel: `core.ui.screen.open{ ..., title = <text>, eyebrow = <text> }` (a string or a per-language table,
    1 to 64 bytes; `eyebrow` needs `title`; a fresh open). The title block (eyebrow above the title, the theme's
    `eyebrow` and `windowTitle` roles) sits at the screen's top left outside the card; the card is centred across, its
    top 30 units under the title block, its outer size `size` (default 1500 x 876), shrunk on a short screen so 36 units
    stay under it. Inside: a 78-unit top bar with a tab bar placed `{ screen = w, area = "tabs" }` centred in it and a
    divider under it (shown while it holds one), a banner area (`area = "banner"`: a notice or a row at the card's inner
    width), a scrolling body (its bar only on overflow, theme.scroll's look; focus moved by keys scrolls the element
    into view; never the clip WARN) and the key-hint footer with its rule. A panel always has the footer: with no hint
    bar of the dependent's, core's own with only B BACK (when `close ~= false`). BACK, Escape and B are one action.
  - Tokens: `theme.panel` (titleLeft 72, titleTop 42, titleGap 30, w 1500, h 876, tabBar 78, rule 1, bottomMargin 36,
    eyebrowGap) and `theme.textbox.underline` / `underlineH` (the nucleus accent, 2 units; alpha 0 in nightmare).
  - CoreGen: `WBP_<core>Screen` gains the Collapsed `TitleBlock` (Eyebrow, Title), `TabArea` (TabRow), `TabRule`,
    `BannerArea`, `BodyBox` (Body, a ScrollBox) and the setters `SetPanelMode(On)`, `SetTitleBlock(...)`,
    `SetCardTop(Top, MaxHeight)`, `SetTabBar(Height, Rule RGBA, RuleH)`, `ScrollIntoView(Widget)` and `SetScrollLook`;
    `WBP_<core>Textbox` gains an Overlay `Layers` and a Collapsed Image `Underline` with `SetUnderline(R, G, B, A,
    Height)`. A window without a title is laid out exactly as before.
  - Named Create World tabs (core 61): an element another mod places in a game container that holds a game tab bar can
    name its tab with `place.tab = <tab id>`; it is published in the shared variable `<core>.ui.gametab.<mod>.<id>`
    (cleared at remove), and the bar's owner shows the row on that tab only. A row that names no tab, or an unknown one
    (one WARN per mod and id), joins the new `game.tabs.create{ othersTab = <tab id> }` (default: the first tab). A
    row joining after the open goes to its tab on the screen's next tick. The container's ScrollBox shows its bar only on
    overflow and scrolls the row holding keyboard focus into view.
  - ESC and B on a game screen: the native preprocessor also counts first presses of Escape and
    Gamepad_FaceButton_Right (`<core>_TabKeysCount` appends `back` after y and x). While a game screen's hint bar with
    `back` is drawn, a new press calls `back` once (through `C.callDependent`), never while a text box types or a core
    window is open (on the tick before it as well), nor while the Settings overlay is open. This fixes Create World's
    dead ESC BACK (CW 1) through Custom Game Settings' existing back.
  - `core.ui.debug.audit{ screen = <window> | host = "createServer", label }` -> `{ elements, faults }`: logs `AUDIT
    <label> el=... kind=... role=... size=... color=#... box=l,t,r,b` per drawn element, `AUDIT <label> FAULT <rule>
    ...` per fault and a `done` line, and judges R1 to R7 (value larger than its row title, meta not smaller and dimmer
    than its title, a text off its icon's centre, the title block on the card, a focus look wider than its control, a
    banner narrower than the card, unequal glyphs in one hint). Driver mods ask any mod's state for it through the
    shared variable `<core>.ui.audit` = `"<seq> <label> <mod or *>"` (bounded, pattern-parsed; a malformed value is
    ignored with one WARN per state).
  - Tests: `screen_size_test` (`SC._panelLayout` at 1920x1080 and 1280x720, with and without an eyebrow), the new
    `audit_test` (each rule failing and passing, the request reader), story 3 blocks in `focus_test`, `game_tabs_test`,
    `tabs_test` and `theme_test` (pins, key sets, the lint over the new setters); the `pn-*` bad-input cases and the menu
    scenario's `PANELGAP`, `TABCENTER`, `RULES`, `BANNERW`, `SCROLL`, `GLYPHS`, `ESCBACK` (both themes), `AUDITGOOD` and
    `AUDITBROKEN` (test/SkelTest/Scripts/panel.lua).
- UI design system story 5 (CAP-6, CAP-8; features `ui.game.tabs.theme`, `ui.game.grid.align`): Create World restyled
  in place. Lua only.
  - `core.ui.game.tabs.create{ ..., theme = "nightmare" | "nucleus" | nil }`: the bar's owner names the screen's theme,
    one value per screen (a second value, or a screen another mod owns with another theme, raises). Published in the
    shared variable `<core>.ui.hosttheme.<host>` (`"<theme or none> <mod>"`), cleared at the owner's `remove` and unload.
  - Resolution on a game screen, read when it opens: the player's Theme setting when not Auto (it beats the owner's
    theme and a pinned `style.theme`), else the element's `style.theme`, else the owner's theme, else `nightmare`. Other
    mods' rows there follow the owner's theme unless they pin one. Core's own Lua state is the only one that changes the
    game's widgets (`lua/pkg/ui/game/look.lua` `startCore`, from main.lua; its 100 ms loop): with an owner published it
    applies the owner's theme (or the setting) with the footer fit, with no owner and the setting on Nightmare or
    Nucleus the setting without the fit, otherwise nothing. The owner's state only publishes its theme and draws its own
    pieces (its bar's frame, its hint bar's rule, its own rows' focus band).
  - Core's host table for Create World (`C.GAME_SCREENS.createServer.look`: the CONFIGURE panel and its background, the
    body, the footer, the eyebrow and title, the 27 option rows' titles, strips and controls, the picker's value, scale
    and arrows), by widget name only. Under nucleus (`theme.gameScreen.frame`): the flat panel, the texts on the type
    scale (a picker's value never drawn larger than its title), no worn strips, the arrows in the text colour and the
    accent while hovered or focused, the focus band on the focused row (the owner's game-style rows too), the game tab
    bar centred with a rule under it, and a rule above the key-hint footer, the title block placed as the standard
    panel's (the eyebrow at `panel.titleTop`, at least `titleGap` above the panel). With the tabs centred, Up from the
    shown tab's first row (a game row's navigation rule, or a game grid's first row) goes to the selected tab
    explicitly; the rule moves with the first row (back to Escape). nightmare keeps the game's look.
  - With an owner, under every theme: the scrolling body's bottom padding grows to the footer's height, so no row draws
    under SAVE WORLD PRESET (CW note 4); the body scrolls.
  - Every restyled property is recorded and put back (newest first) in core's own state: on a change of the wanted
    theme or of the owner's presence on the same open (restore, then apply again), within one tick (100 ms) after the
    owner's `remove` or unload (which only clear its shared value), and at core's own unload (`GL.stopCore`, from
    main.lua's OnUnload). A widget is kept by its object path and counts only when `KismetSystemLibrary:IsValid` (the
    UFunction, behind story 17's gate: `C.alive`) says it is alive, so one the game destroyed before GC is neither set
    nor restored; a missing widget name is one WARN.
    An Image gets back its own material (recorded by path; the theme's key only when that is gone; with neither it
    stays flat, one WARN). The explicit Up rule is dropped at a new
    open and put back to Escape by `remove`; a grid's first row goes back to Escape when no tab target is left.
  - `core.ui.game.grid.create{ ..., align = "left" | "center" | nil, frame = boolean | nil }`: `center` centres the grid
    in its box; `frame` puts this mod's elements in the first card's own frame brush at the card's size (none: one WARN).
  - Tokens: `theme.gameScreen` (`frame`, `panel`, `rule`, `ruleH`, `tabBar`, `strip`, `rowFocus`, `arrow`, `arrowHot`,
    `footerGap`) in both themes.
  - The audit on a restyled game host also judges the game's texts the host table names (drawn ones; a picker's value
    at its ScaleBox's scale), a game-style row's title as `rowTitle`, and R4 with the CONFIGURE panel as the card and at
    least `panel.titleGap` between them.
  - Tests: the new `game_look_test` (the resolution, the owner value, the host table, the record and restore on a fake
    screen, the footer fit), story 5 blocks in `game_tabs_test`, `game_grid_test` and `audit_test`; bad-input cases
    `gt-theme-*`, `gg-align-*`, `gg-frame-*` and `ui-game-hosttheme-bad-*`. Story 6: `game_look_test`'s core tick
    (owner Auto, the owner leaving under Auto and forced, forced with no owner, a freed widget, `stopCore`), the owner's
    mode recording nothing and `C.alive`'s gate; bad-input `gg-frame-nobrush` (a first card without `Button_48`: no
    brush, one WARN).
- UI design system story 7 (CAP-8): the Theme setting on the title menu, the HUD and the Journal. Lua only.
  - Core's host tables for screens without an owner (`common.lua` `C.LOOK_SCREENS`, with Create World's): the title
    menu (`MainMenu_C`: `NN_PolarStatus` and `NN_MenuContext` eyebrow, `NN_MainFooter` caption, `NN_ModeHeader`
    windowTitle, `NN_ModeSubline` meta, the backing `NN_FieldNavigationBacking`, the rule `NN_MenuDivider`), the HUD
    (`InventoryUI_C`: `TextBlock_3`, `TextBlock_2` value; `TextBlock_1`, `TextBlock`, `TextBlock_0` caption) and the
    Journal (`Journal_C`, inside its `MapWidget`: `TextBlock_2`, `TextBlock_3`, `TextBlock_9`, `TextBlock_91`,
    `TextBlock_41` tab; `TextBlock_4`, `TextBlock_86`, `TextBlock` meta). A look's keys are all optional now: `inner`
    (a nested user widget holding the names, each kept as `<inner>/<name>`), `texts` with any type role, `panels` (flat
    in `gameScreen.panel`), `rules` (in the divider colour); `titleMove` marks Create World's title block.
  - Core's single applier (story 6) covers every host with a look: no owner there, so Auto changes nothing and
    Nightmare or Nucleus (read at the screen's open) is applied without the footer fit; under nucleus the texts,
    panels and rules above are restyled and restored like Create World's; nightmare changes none of the game's widgets.
    The game's buttons and art are never in a table.
  - `core.ui.debug.audit{ host }` takes `hud`, `journal` and `menu`: R1, R2 and R7 over the host table's texts and the
    host's elements (the card and title block only where the table has a panel).
  - Tests: `game_look_test`'s story 7 block (the tables, a texts/panels/rules look applied and restored, an inner part,
    a missing name and a missing inner widget each one WARN, Auto applying nothing, a change held until the next open,
    a gone Journal's record dropped, `stopCore` restoring the title menu and the Journal), `theme_test`'s HUD cases,
    `audit_test`'s host cases; the new `themes` scenario (`thscreens.lua`: `MENUTHEME`, `MENUPIN`, `HUDTHEME`,
    `JTHEME`, `JAUTO`, the `th-*` audits and shots).

### Changed

- UI design system story 8: a nightmare button disabled is the game's worn strip at 0.20 (its disabled state), no
  longer the 45% fade; a nucleus text box shows focus as its 2-unit accent frame, no longer story 3's underline (the
  underline token is alpha 0 in both themes); a nucleus button's hover is its plate face and accent frame, not the
  accent fill. Changed text: `button.create`'s unknown-key list adds `variant`.
- UI design system story 5 (CAP-8, amended 2026-11-25): the player's Theme setting applies on game screens too (it
  reached only `screen.open` windows). A game screen's hint bar draws in the screen's theme (it was always nightmare).
  Changed texts: `game.tabs.create`'s unknown-key list adds `theme`; `game.grid.create`'s adds `align` and `frame`.
- UI design system story 7 (CAP-8): on the title menu, the HUD and the Journal the player's Theme setting (read at the
  host's open: the HUD per map, the Journal per open, the title menu per return to it) beats an element's
  `style.theme`; on Auto they resolve as before. Changed texts: `debug.audit`'s `host must be a game screen (...)` lists
  `createServer, hud, journal, menu`; the setting's help says "mod windows and the game screens Nucleus styles" and
  "Applies when a window or screen next opens"; main.lua's look-start error names the game screens.

- UI design system story 4: while a window is open above a panel (another panel, or a plain dialog), the panel's
  title block is hidden, so two titles never overlap at the screen's top left; it shows again when the panel is the top
  window again. The card stays where it was. Lua only.
- UI design system story 4: the UI audit skips a list row scrolled (wholly or partly) out of its list: Slate keeps the
  box it last drew such a row with, and the audit judged that stale box (a false R3 on Mod Manager's list).
- UI design system story 3 (CAP-3), in both themes: hovering a row focuses the control under the pointer (never the
  row's current column), and in mouse mode focus follows the pointer between the controls of a row; the focused-row
  band is drawn only on list rows and grip rows (never a layout row of buttons); a layout row (not in a list, not
  game-style) draws no default worn strip; a text in a row keeps its own height, vertically centred on the row (it was
  drawn from the row's top beside a checkbox or icon); an icon-only hint's box includes the item padding, so lbrb's Q
  draws as large as E; a hint bar's glyph swap reads its window's theme; a nucleus text box shows focus as a 2-unit
  accent underline and never fills (nightmare keeps the game's selection look). Changed texts: `screen.open`'s
  unknown-key list adds `eyebrow` and `title`; place's adds `area` and `tab` (and its container list `tab`);
  `game.tabs.create`'s adds `othersTab`. The native `tab keys: armed` line names Escape and FaceRight too.

- UI design system story 2: a nightmare row carried with keys or a pad is the plain selection material at
  `selectionTint` (the game's own selection look; no carry instance), so it has no red band; `carryRowColors` and
  `carrySolid` are the game's strong text colour (0.91, 0.94, 0.94). The theme setters' WARN names the setter
  (`the theme setter <name> failed ...`).
- UI design system story 1: an element or window that names no theme is `nightmare`, the game's measured look, on
  every host: body text Medium 22 (was Regular 22), `title` ExtraBold 40 (was 34), core buttons ExtraBold 22 labels on
  the worn strip at 0.72 (was SemiBold on 0.52), checkboxes 22 with the Settings menu's tints (was 28), the key-hint
  labels and the notice text in the theme's colours. Nightmare draws none of the Nucleus additions: the focused-row
  band, the focus chip, the tab underline and the drag line are alpha 0, and keyboard and pad focus shows the
  control's own focus look (the game's selection material). HUD and Journal texts are in the game's font too.
- The focus chip's colour is the nucleus accent `#d0443a` with white ink (was `#6dd5ed` with near-black ink);
  `theme.focusChipColors.CinematicBaseColor` keeps its shape. In nucleus a ticked checkbox is the accent too (an on state).
- Roles with `case = "upper"` (windowTitle, eyebrow, caption) draw their text in upper case, so existing text with
  `style.font = "title"` now shows in upper case (ASCII letters only).
- A key-hint bar sits its theme's `hints.gap` below the window's content (nightmare 8 as before, nucleus 12), the space
  core reserves for it. A tab bar's reset confirm opens in the bar's window's theme.
- On the accent face in nucleus the label and icon are the accent's ink: a ticked checkbox hovered, a selected (UI-18)
  button. In nightmare a grip row (a reorderable list's row) focused with keys or a pad shows the game's selection
  material at `selectionTint` as its background; a row that only holds the focused control keeps no band.
- On a face that isn't the game's in a non-flat theme (a nightmare button with its own background, a dimmed plain
  one), the hover label is the button role's hot colour, not the accent's ink.
- `style.look = "plain"` is now `nucleus` (Alumni Sans in the mockups' colours on flat faces), not the engine font; a
  `style.font` with `look = "plain"` is allowed. Changed texts: `unknown style key` lists `theme`; `screen.open`'s
  unknown-key list adds `theme`; `unknown font` lists the roles.
- Gap and padding names are units of the element's theme's space scale (nightmare keeps 4, 8, 16, 32 and 0, 4, 8, 12).
- A game tab bar's reset count is what is drawn: a marker row in core's collapsed stash (another tab's) no longer
  counts, and the shown dots of the screen's game grids on drawn items do. Window bars count as before.

## [0.40.0] - not released on its own (ships with 0.45.1)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: nothing visible yet. A modded client now learns which mods (and versions) the host runs, the groundwork
for the lobby mod warnings that come next.

### Added

- Lobby sync story 1 (Net-3): the host's mod list for clients (features `net.hostMods`, `net.watchHostMods`).
  - `core.net.hostMods() -> list, "self" | list, "host", hostCoreVersion | nil, "waiting" | nil, "version", hostCoreVersion
    | nil, "rejected" | nil, "no-world"`. `list` holds fresh items `{ id, version, netCompat?, scope }`, `scope` being
    `core.net.SCOPE.BOTH` (`"both"`) or `core.net.SCOPE.HOST_PLUS` (`"host-plus"`), in the host's registration order.
    The host and standalone answer with their own list (`"self"`); a client with the host's (`"host"`, within a few
    seconds of joining and after each map change), `"waiting"` until the host's `NucleusNet` and its `CoreVersion` have
    arrived, `"version"` when the host's core version differs (over 32 characters it reads `"<n characters>"`) and
    `"rejected"` when the host's list was refused whole.
  - `core.net.watchHostMods(fn) -> id`: `fn(list | nil, sourceOrReason, coreVersion)` under `pcall` on the game thread at
    the first poll and on each change; at most 64 per mod; the id works with `core.net.unwatch`.
  - `NucleusNet_C` gains one replicated string `HostMods` (no RepNotify), written only through
    `Nucleus_NetSetHostMods(HostMods)`: comma-separated `<id>=<version>[/<netCompat>]@<scope>` entries, the host's own
    connected mods of scope `both` and `host-plus` (core itself, scope `client`, is never listed). A client reads its
    length before copying it; over 32 entries or 8,192 bytes rejects the whole list, bad entries are dropped and the
    first of a duplicate id is kept (one `WARN` per minute for dropped entries). It rides `NucleusNet`'s spawn, find and core-version
    gate: a client whose core version differs ignores it as it ignores `State`.
  - Channel op `net-mod:<id>=<version>[/<netCompat>][;<scope>]`: the optional scope is exactly `client`, `host`,
    `host-plus` or `both` (anything else, `all` included, is `err:bad-request`); a re-registration replaces it (none
    when left out). `connect` sends the dependent's `mod.json` scope; a missing or unknown one gets one `WARN` and the
    mod is left out of the host's list. Payloads without a scope stay valid; the presence report is unchanged.
  - Shared variables `nucleus.net.hostMods` (`<status>|<coreVersion>|<HostMods>`, only checked values) and
    `nucleus.net.hostMods.gen`.
  - Tests: `test/unit/net_hostmods_test.lua`; the `net-hostmods-*` bad-input cases; the `presence` pair run (B reads the
    host's two test entries).

### Changed

- The feature rule skips constants (api keys in capitals, like `net.SCOPE`): they are data, never features, and leave
  `core.net` a module.

## [0.39.0] - not released on its own (ships with 0.45.1)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: a mod can lay a game screen's row of cards out as a grid (Custom Game Settings' enemy cards in two rows),
with the D-pad moving along and between the rows.

### Added

- Custom Game Settings story 22: a game screen's HorizontalBox laid out as rows (feature `ui.game.grid`).
  - `core.ui.game.grid`: `create{ id, host = "createServer", container = <a HorizontalBox's name>, rows = 1..8, gap = 0..32 (default 4) }`,
    `remove(h)`. At every open, after the insert pass has attached this mod's elements placed in the box, core puts
    the box's game children (in the game's order) and then those elements (in creation order) into `rows` rows of
    `ceil(n / rows)` items inside one VerticalBox, the box's first child. This mod's elements sit in a frame the size
    of the first game child (128 x 128 for an enemy card). Each row stops Left and Right at its ends (a navigation rule
    on core's own row box, set again after every pass and every game tab switch, since Slate makes a moved row box
    again without it); Up and Down are Slate's own. A pass that finds the grid as wanted (a reopen) changes
    nothing. Core never writes a game child's `Visibility` or `IsEnabled`; the boxes are held by a weak handle per open.
    With fewer than 2 items, a box of another class or a missing box, the box is left as it is (one WARN per
    container). `remove` puts every game child back in the game's order with its slot values. One grid per container
    per mod; the same id again replaces it (same handle). Errors read `nucleus.ui.game.grid.<fn>: `; a container that
    isn't a HorizontalBox raises when the screen's class is loaded.
  - Tests: `test/unit/game_grid_test.lua`; the `gg-*` bad-input cases (`test/SkelTest/Scripts/gamegrid.lua`). The live
    proof is Custom Game Settings' `screen` scenario (VM).

### Changed

- The game tab bar keeps Up and Down inside its panel: the container's ancestor just below the screen's root widget
  (`Overlay_0`, the CONFIGURE panel) gets the navigation rule Stop for Up and Down at every arrange, so the D-pad never
  lands on the create screen's widgets behind the panel (Down from the enemy grid's last row went to `Button_216`).
- The insert pass visits a box a manager owns (a game grid) even when none of the mod's elements is placed in it, and a
  manager's stash is a list of widgets to scan (the game tab bar's stash, or a grid's rows and frames).
- The game tab bar keeps 4 canvas units below itself (was 8), so a tab holding a 2-row grid of enemy cards (Custom
  Game Settings' ENEMIES) fits the create-world panel at 1280x720.
- A button label may already hold a line break (`\n`, as before; nothing changed in its check), so a tile shows two
  lines; no new feature name was needed.

## [0.38.0] - not released on its own (ships with 0.45.1)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: a mod can put a game screen's own settings into tabs (Custom Game Settings' CONFIGURE panel), switched by
a click or LB / RB, with key hints under them.

### Added

- Core story 60 (Custom Game Settings story 21): tabs over a game screen's own rows (features `ui.game.tabs`,
  `ui.game.keys`, `ui.hints.game`, `fn.enemyTooltip.optionalStatus`).
  - `core.ui.game.tabs`: `create{ id, host, container, tabs, groups, fallback, selected, onSelect, keys }`, `select`,
    `selected`, `setBadge`, `setKeys`, `remove`. The bar is core 55's tab bar, placed first in the game's VerticalBox;
    at every open and every switch the box holds only the selected tab's entries (game widget names, or this mod's
    elements of that box) in list order; every other row waits in a collapsed VerticalBox core adds to the screen's
    root canvas (so core's own row widgets live on). Core never writes a game row's `Visibility` or `IsEnabled`; slot
    values and the game pickers' indices are kept across moves; the scroll box goes to the top at every switch; a
    switch reads weak handles only. A game child in no group goes to the end of `fallback` (one WARN per name);
    `groups.none` keeps children out of every tab. The selection is `selected` at every open and whenever the bar is drawn again (its panel reopened, keys on), without `onSelect`. Errors read
    `nucleus.ui.game.tabs.<fn>: `; a container that isn't a VerticalBox raises when the screen's class is loaded.
  - Game-screen keys for that bar: LB/RB and Q/E with wrap through story 55's native preprocessor, dropped while a text
    box types, a core window is open, the bar isn't drawn (its panel closed) or `setKeys(h, false)`; the tabs are Slate
    buttons the game's own navigation reaches (Up from the first row, Left/Right, A/Enter), and their focus look
    follows Slate's keyboard focus (polled every 33 ms). A key switch that takes the focused row away puts focus on
    the selected tab.
  - `core.ui.hints.create{ ..., place = { host = "createServer", container, at = "end" }, back = fn(h) }`: a hint bar
    at the end of a game container (its own element, a panel; one per game screen); `back` must be a function there
    and a click on B BACK calls it. Glyphs follow the device on the screen's 500 ms tick.
  - `core.fn.enemyTooltip{ ... }` without `status`: the STATUS line (`CostLabel_7`'s line) is collapsed; a boolean
    shows it as before.
  - Tests: `test/unit/game_tabs_test.lua`; the `gt-*` bad-input cases (`test/SkelTest/Scripts/gametabs.lua`). The live
    proof is Custom Game Settings' `screen` scenario (VM).

### Changed

- `fn.enemyTooltip`'s left-out `status` is `nil` (no STATUS line), was `true`: an accepted exception to "core only
  ever adds", because no released dependent used the default.
- `hints.create`'s "hints need a window" text names the game-container place too.
- `ui.game` is a namespace now (it holds `ui.game.tabs`): `core.features()` lists `ui.game.watch`, `ui.game.unwatch`
  and `ui.game.isOpen` too.

## [0.37.0] - not released on its own (ships with 0.45.1)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: mod settings can show a status line, a yellow dot next to each setting you changed, and reset one setting (Y, or a click on the dot) or a whole tab (X, after a confirm).

### Added

- Core story 59: notice bar, custom-value markers and reset (features `ui.notice`, `ui.row.marker`, `ui.tabs.reset`).
  - `core.ui.notice`: `create{ id, place, level = "info" | "warn" | "error", text, action = { label, onClick }, width }`, `set(h, { level?, text?, action? })` (only the keys given; `action = false` removes the button; `{}` raises), `setVisible`, `remove`, `isShown`. A slot 40 units high whatever its content (`theme.notice`), `width` (160..3840) or the hug of its content with at least 320; one line of 0..160 bytes cut with an ellipsis; the text `""` with no action keeps the slot and draws nothing. Looks per level from the mockup (info `#14283b` / `#b8d8f3`, warn `#3b2f14` / `#f3dfa8`, error `#3b1614` / `#f3b4aa`) with a 24-unit icon (`info`, `warning`, `error`). The action is a core game-look button (`onClick(h)` through `C.callDependent`, one WARN per notice on a throw) and, in a window, a focus line of its own. `place` must name a host with a cursor or a panel there (never a row or a list); without `place` it raises the cursor-host error.
  - `core.ui.row.create{ ..., marker = true, onReset = fn(h, how) }`, `row.setMarker(h, bool)`, `row.marker(h)`: a 16-unit column at the row's left edge (plain and game-style rows; before the label or the first child) whose 8-unit dot (`#e8b84a`, the badge colour) shows on `setMarker(h, true)`. A click on a shown dot runs `onReset(h, "click")`; Y on the focused row (a window, or a game screen) runs `onReset(h, "keys")` before `actions.y`. Core changes nothing itself.
  - `core.ui.tabs.create{ ..., onReset = fn(h, tabId) }` and `tabs.reset(h) -> boolean`: X (or `reset`) opens core's confirm for the selected tab when any row on the bar's host shows its dot ("RESET EVERY <LABEL> SETTING TO DEFAULT?", "<n> CUSTOM VALUES IN THIS TAB GO BACK TO DEFAULT.", RESET TAB focused, CANCEL; no BACK, no hint bar; a click outside cancels). RESET TAB closes it, then runs `onReset(h, tabId)`. The confirm is the first window core opens itself (id `#reset`, unseen by `screen.watch`); on a game screen it opens over the screen with `returnTo` the selected tab. One reset bar per window; `onReset` and `actions.x` refuse each other.
  - `Nucleus_TabKeysCount()` appends two values, the first presses of Y / `Gamepad_FaceButton_Top` and X / `Gamepad_FaceButton_Left` (the first four unchanged); on a game screen Y and X follow story 55's drop rules, the confirm opening on the next UI tick.
  - Core strings `resetTab`, `cancel`, `resetTabTitle`, `resetTabBody1`, `resetTabBodyN`; core icons `info`, `error` (placeholders, `art/icons/draw.ps1 -Only`) and `T_Dot`.
  - `WBP_NucleusNotice`; `WBP_NucleusRow`'s `Outer` box holds `MarkBtn` -> `MarkBox` -> `Dot` beside `HBox`, and `MarkBtn.OnClicked` calls `Nucleus_OnMarker`. `build.ps1` refuses a pak without them.
  - Tests: `test/unit/notice_test.lua`, focus_test's, tabs_test's and likerow_test's story 59 blocks; the menu scenario's marks steps (`NOTICESIZE`, `NOTICEACT`, `MARKCLICK`, `MARKY`, `MARKYELSE`, `MARKTYPE`, `TABRESET`, `TABCANCEL`, `TABRESET0`, `GAMEMARKY`, `GAMETABRESET`; shots `pc-notice`, `pc-markers`, `pc-markers-game`, `pc-confirm`) and the `pc-*` bad-input cases (`test/SkelTest/Scripts/marks.lua`).

### Changed

- `row.create`'s unknown-key text adds `marker` and `onReset`, and `tabs.create`'s adds `onReset`; `image`'s unknown-icon text lists `error` and `info`.
- The game-screen key loop also runs while a Lua state has a marker row with `onReset` on a game screen; its missing-native WARN names tab bars and row markers.

## [0.36.0] - not released on its own (ships with 0.45.1)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: mod windows can keep a fixed size, show tabs you switch with LB/RB (Q/E), and show key hints with the buttons of the controller or keyboard you last used; a small popup closes when you click outside it.

### Added

- Core story 55: shared UI pieces (features `ui.screen.size`, `ui.screen.dismiss`, `ui.tabs`, `ui.hints`, `ui.device`).
  - `core.ui.screen.open{ size = { w = 320..3840, h = 240..2160 } }` (integers, canvas units): the card's outer size, kept while the window is open (content changes, re-fits and the UI tick never resize or move it). A viewport less `theme.window.margin` that is smaller clamps it, with one WARN per window id; content reaching past the card's inner box is clipped, with one WARN per window open naming the element.
  - `core.ui.screen.open{ dismiss = "outside" }` (needs `close = true`): a left click on the backdrop outside the card closes the top window with reason `close`, as B and Escape do; a text box of the window that is typing commits first (its `onCommit` runs before `closed`). A click on the card changes nothing; without `dismiss` the backdrop keeps swallowing clicks.
  - `core.ui.tabs`: `create{ id, place, tabs, selected, onSelect, keys }`, `select`, `selected`, `setBadge`, `setDisabled`, `setKeys`, `remove`. A tab bar is its own element (`WBP_NucleusTab` per tab in a panel widget), never the focus band or the chip. Looks from the approved mockups (`theme.tabs`): idle dim text; hover or focus a 2-unit red underline (#d0443a) and bright text; selected a plate (#2c3034) and white text; disabled dimmed with no hover look; a badge after the label (#e8b84a). In a window it is one focus line (before the lists): Left/Right move focus without selecting, A, Enter or a click select (`onSelect(id, "keys" | "click")`, after the new look is drawn). With `keys` (default) LB/RB and Q/E select the previous / next enabled tab with wrap from any focus, also when nothing in the window has focus, except while a core text box types or after `setKeys(h, false)`. At most one keyed bar per window, and none on a window with `actions.lb` or `actions.rb`.
  - `core.ui.hints`: `create{ id, place = { screen = <window> }, items, back }`, `set`, `remove`. A key-hint bar at the bottom of a window's card (full width, 40 high, under a rule): items (`a`, `x`, `y`, `lb`, `rb`, `lbrb`, `dpad`) left, each a glyph and its label, clickable with `onClick`; B BACK at the right (default; needs `close = true`), whose click closes the window with reason `close`, and the window then shows no BACK button of core's own.
  - LB/RB and Q/E for a keyed tab bar placed on a game screen (`createServer`; the story's Spec Change Log entry of 2026-11-23): core's native part arms a Slate input preprocessor. The game's CommonUI already registers one (`UCommonInputSubsystem::CommonInputPreprocessor`, UE 5.6 member offset 0x48, checked against the dumped layout); `Nucleus_TabKeysArm(handle)` (a `Nucleus_Ref` handle of the local player's `CommonInputSubsystem`) validates it (live object, class, the vtable in the game's image, `GetDebugName()` = `CommonInput`, all under SEH guards) and gives that object a copy of its vtable whose `HandleKeyDownEvent` counts first presses of Q / `Gamepad_LeftShoulder` and E / `Gamepad_RightShoulder`, then calls the original and returns its answer (nothing is consumed). The slots past IInputProcessor's twelve are copied too (unchecked, never called by core), so a subclass's own virtuals still reach the game's code. `Nucleus_TabKeysCount()` returns the totals, whether it is armed and the presses seen. The object's own vtable is put back when the DLL unloads. A 33 ms game-thread loop in `tabs.lua` (only while the Lua state has a keyed bar on a game screen) arms it and steps the bar with wrap, except while the screen is closed, a core window is open, the game's Settings overlay (its key rebinding) is open, or any text box holds keyboard focus. Anything that doesn't validate (a game patch) is one WARN and the bar stays click-only.
  - `core.ui.device()` -> `"gamepad"` or `"keyboard"` (CommonInput's current input type; read again on every navigation key, every click and the UI tick; key hints swap their glyphs when it changes) and `core.ui.debug.device(nil | "gamepad" | "keyboard")` (an override for tests: the VM sends no pad input).
  - The glyphs: 14 PNGs from Kenney's Input Prompts 1.5A (`Double` 128x128, Xbox Series and Keyboard & Mouse; CC0 1.0), in `art/glyphs/` with Kenney's `License.txt` and a `README.md` (source, version, zip SHA-256, date), imported as `/Game/Mods/Nucleus/Glyphs/T_<name>` and drawn untinted. Credit: Kenney (www.kenney.nl).
  - `WBP_NucleusScreen`: Card holds `CardBox` (Inner, then `HintBox` with `HintRule`, `HintLeft`, `HintRight`); an `OnMouseButtonDown` override calls `Nucleus_OnBackdrop` for a left press outside the card (`BackdropHandled`).
  - Tests: `test/unit/tabs_test.lua`, `test/unit/screen_size_test.lua`, focus_test's story 55 block; the menu scenario's pieces steps (`FIXSIZE`, `FIXBIG`, `TABKEY`, `TABTYPE`, `TABOFF`, `TABFOCUS`, `HINTDEV`, `HINTBACK`, `DISMISS`, `DISMISSCARD`, `DISMISSCOMMIT`, `NODISMISS`; shots `pc-tabs`, `pc-hints-kb`, `pc-hints-pad`) and the `pc-*` bad-input cases (`test/SkelTest/Scripts/pieces.lua`).
- The natives `Nucleus_TabKeysArm` and `Nucleus_TabKeysCount` (bad-input cases `pc-arm-*`, `pc-count-*`, off the game thread `off-pc-*`).
- `build.ps1` passes `-GlyphDir` and refuses a pak without every glyph and `WBP_NucleusTab`.

### Changed

- `screen.open`'s unknown-key text lists `dismiss` and `size`: `(valid: actions, close, dismiss, id, over, returnTo, size)`.
- A window's card clips to its bounds (only content larger than the card, which the clamp already warned about, is affected).
- A tab bar placed directly on a window is the first focus line (before the lists), so a window that holds one opens with focus on its first enabled tab; a dependent moves it with `core.ui.focus`.

## [0.35.0] - not released on its own (ships with 0.45.1)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For map makers: buildings that count as indoors, so players stop freezing inside them.

### Added

- Core story 52: the map marker kind `BP_Marker_Inside` (`Heated`, a boolean, default true), appended to the frozen layout (`unreal/map-markers.layout` gains its block; every existing line is unchanged). Its box is a translucent 100 uu cube resting on the marker (`Preview_S0`, the engine's `M_SimpleTranslucent`, editor-only), sized by the marker actor's scale: Scale X/Y/Z is the room in metres. On the host, one `BP_Inside_C` (the game's indoor volume) per marker, centred on the box (the marker's location + its up vector x 50 x Scale Z) with the marker's full rotation and actor scale 1. In one call: `NoHeater` = not `Heated`, then `NearbyInside` (the box itself first, then every box it overlaps or touches, with up to 50 uu between them: an oriented-box separating-axis test, symmetric, pairwise), then `Box:SetBoxExtent(50 x scale, true)` last (each scale axis must be over 0: a mirrored, negative scale is refused). `OK WIRE inside <marker> heated=<bool> nearby=<n> extent=<x,y,z>` and `OK POS BP_Inside_C ...`. A scale axis that is 0 or less or not finite, a half extent over 25,000 uu, or a `Heated` that isn't a boolean is one `FAIL WIRE inside <marker>: ...; skipped` line. Not replicated (stock boxes are level actors; the host runs the overlaps for every pawn).
  - The `map_setup` unit cases: the box's centre and extent, every bad size, the links (touching, a 40 and a 60 uu gap, rotated boxes, bounds that overlap while the boxes don't, pairwise only), the write order, a bad `Heated`, a refused `SetBoxExtent`, the BeginPlay deferral, the missing class, a client.

### Changed

- The `ORDER game state BeginPlay` line's section list names `inside` too; the preload loads 15 game classes.
- `build.ps1`'s blueprint step expects 17 map files (16 markers and `E_MarkerItem`); the pack guard also refuses a cooked marker that names `EngineDebugMaterials`.
- `main.dll` no longer holds the build folder's path: miniz is compiled with `NDEBUG`, so its `assert()`s (which embedded `__FILE__`) are gone; the map kit's zip guard refused base packs for it.

## [0.34.0] - not released on its own (ships with 0.45.1)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: the Mod Manager can turn every mod off for the next start (DISABLE MODS) and put back exactly the same set later (ENABLE MODS). Blueprint mods (paks) are switched too, by core's helper after the game has closed.

### Added

- Mod Manager v2 story 11: pausing mods (feature `pause`, README "Pausing mods"):
  - Natives `<name>_PauseStage(name, ...)`, `<name>_PauseEnable()` and `<name>_PauseStatus()` (any thread) and `core.pause.stage(names)`, `enable()` and `status()` (never raise).
  - Switch plans for the apply helper: a `kind<TAB>switch<TAB>pause|enable` line and the operations `modstxt <Name> off`, `rename <pak> <pak>.disabled` (or `enabled.txt`, either way) and `pauserec <sha256> <size>|-`. The pause record `<name>Data/paused.txt` is written or deleted in the same transaction as the files, so a failure rolls the record back too.
  - Install, update and uninstall while paused: the helper keeps the new files of a paused mod off (a `0` line, `.disabled` names), adds them to the record so ENABLE MODS turns them on, and removes a paused mod's files under their `.disabled` names. `installed.txt` keeps the plain names.
  - Tests: `native/test/pause.cases.ps1` (in `apply.tests.ps1`; `-OnlyPause`), the catalog test exe's `-Pause`, `-Enable` and `-PauseStatus`, new `stage.tests.ps1` cases, `test/unit/pause_test.lua`, the `pause-*` bad-input cases.

### Changed

- A staged pause or enable refuses installs, updates and uninstalls (`switch-staged`) until the restart; `modstxt` also takes `off`; the plan's pak targets also take a `.disabled` name.

## [0.33.0] - not released on its own (ships with 0.45.1)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: mods can show their own pictures (PNG files from their own folder, checked by core before the game sees them), and the Mod Manager can later show mod icons.

### Added

- Core story 50 (UI-19, CAP-15): images from files (features `ui.image.file`, `ui.image.status`):
  - `core.ui.image` sources `{ file = <path in the mod's own folder> }` and `{ cache = <sha256> }` (core's download cache, `<name>Data/downloads/<sha256>.png`), each with optional `maxBytes` (1..2097152, default 262144), `minPx` and `maxPx` (1..2048; `maxPx` default 512, `minPx` default `min(64, maxPx)`). Shape errors raise; a file problem shows a placeholder (core's `warning` icon, dimmed, at the image's size), `status` says why and one `WARN` per file and reason is logged. A file image tints and dims like an icon.
  - `core.ui.image.status(h)`: `"ok"`, `"pending"`, `"none"` or `"failed", reason`.
  - Native `<Core>_ImageFile(where, name, maxBytes, minPx, maxPx)` (any thread): the path rule, the final path under the folder's (links out refused), no folder or hard-linked file, the size before reading, the cache file's SHA-256, a strict PNG check (miniz inflate to exactly the scanline bytes), and a canonical copy in `<name>Data/images/` (emptied per session, at most 512 files and 64 MiB). Only that copy is imported (`KismetRenderingLibrary:ImportFileAsTexture2D`), never inside a hook. One texture per file and bounds per Lua state, released when no image uses it.
  - Tests: `native/test/image.tests.ps1` and the test exe `<name>ImageTest.exe` (built by `build.ps1`'s native step, never packaged); `test/SkelTest/img/make.ps1` (generated PNG fixtures, never committed) and `links.ps1`; the `img-*` bad-input group; the `image` scenario (VM).
- Mod Manager v2 story 12: `core.catalog.icon(id, version)` and the native `<name>_CatalogIcon` (feature `catalog.icon`): fetches a catalog version's icon through the release-file download's rules into `<name>Data/downloads/<sha256>.png` (counted in the 512 MiB cap), for `core.ui.image`'s `{ cache = <sha256> }`. Reasons before fetching: `busy`, `no verified catalog`, `not in the catalog`, `no icon`, `downloads folder full`, `data folder unknown`; a revoked version is a finished `revoked` job; a file already there with the right size and SHA-256 is a finished `ok` job (`cached: true`) even while another job runs. Tests: `catalog.tests.ps1` `-Icon` cases, `catalog_test.lua`, the `cat-icon-*` bad-input cases.
- Mod Manager v2 story 10: the catalog verifier checks each version's optional icon (`icon = { url, sha256, size }`: a release URL of a `.png` file, a 64-hex SHA-256 and a size of 1 to 262144 bytes); a bad shape is `invalid-index`, a URL outside the release rule `url-not-allowed`.

### Changed

- `image.create`/`image.set`'s source errors name the new keys: `image must be { icon = <key> }, { game = <path> }, { file = <path> } or { cache = <sha256> }`, `image must have exactly one of icon, game, file or cache (got ...)`, `unknown key ... in image (valid: cache, file, game, icon, maxBytes, maxPx, minPx)`. A button's `icon` keeps its 0.8.0 texts and refuses `file` and `cache` (`icon: file and cache images are available on image only`).
- Removing an element runs its kind's own clean-up (an image drops its file's use), also when its container is removed.

## [0.32.0] - not released on its own (ships with 0.45.1)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For map makers: classified lever objectives, working doors and the helicopter the game shows at the match start.

### Added

- Core story 51: three map marker kinds, appended to the frozen layout (`unreal/map-markers.layout` gains their three blocks; every existing line is unchanged):
  - `BP_Marker_ClassifiedLever` (`AreaName`, `UniqueIdentifier`): one `Lever_Classified_C`. Levers that share a `UniqueIdentifier` are one group and one task in their `AreaName`'s objective (the text derived from the id); a group of one is valid. The intel section builds one `ObjectiveManager_C` per `AreaName` from Intel markers and lever groups together (one fill with N tasks; the native is unchanged). Each lever gets `ObjectiveManager`, `Unique Identifier`, `Levers` (the other levers of its group) and replicates; levers never go into an objective's `Actors`. Levers of one id with different `AreaName`s, an id an Intel marker uses, or a bad `AreaName`/`UniqueIdentifier` is one `FAIL WIRE classified ...; skipped` line; a group whose levers don't all spawn gets no task.
  - `BP_Marker_Door`: one `DoorOffice_C` (unlocked by its class defaults; it replicates as spawned).
  - `BP_Marker_ShowcaseHelicopter`: one `Helicopter_BP_Showcase_Landing_C`, made to replicate so the game's opening pan (`UpdateHeliVis`) resolves on clients. Shown as an editor icon: the helicopter is invisible until the pan.
  - A client sets the Area Name of an area that has only levers, from its local markers.
  - The `map_setup` unit cases for every new row (groups, shared and own areas, disagreeing fields, id collisions, bad strings, a lever that doesn't spawn, each class missing, the BeginPlay deferral, the client's Area Name).

### Changed

- The `ORDER game state BeginPlay` line's section list names `door` and `showcase` too.
- `build.ps1`'s blueprint step expects 16 map files (15 markers and `E_MarkerItem`).

## [0.31.0] - not released on its own (ships with 0.45.1)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: a mod can show its own text in the game's enemy tooltip.

### Added

- Core story 48: the game's enemy tooltip panel as a replacement value (feature `fn.enemyTooltip`; Lua only, no native change):
  - `core.fn.enemyTooltip{ name, threat, status, text } -> tip`: `name` 0-128 bytes, `threat` an integer 0-3 (`EDiffculty`), `status` a boolean, `text` 0-1024 bytes (`\n` breaks a line); defaults `""`, `2`, `true`, `""`; any other key refused. Plain data in the dependent's state; it loads nothing and makes no widget.
  - `core.fn.intercept{ ..., action = "replace", value = tip }`: core makes the game's `W_ToolTip_EnemySelect_C` (outer: the game instance), writes the four fields and passes it to the native as the replacement, keeping only a weak handle. A live panel is passed again; a gone one is remade with the tip's current values. Inside a hook or a dependent callback the class comes from core's cache or one `StaticFindObject`; a miss is refused (`the game's enemy tooltip (W_ToolTip_EnemySelect_C) is not loaded (open the screen that uses it first)`). A fill that doesn't take refuses the intercept.
  - `tip:set{ ... }`: any of the four keys, all or nothing; a live panel shows the new values on its next paint without reinstalling the rule (same id, `seen`, `applied`).
  - `tip:free()`: a freed tip is refused as a value and by `set` (`... is a freed tip`); rules already holding its panel keep it until released; a second `free` does nothing.
  - The `intercept` scenario's enemy-tip block (`FNETIP`, `FNETIPSET`, `FNETIPGC`, `FNETIPHOVER`, `FNETIPREUSE`, `FNETIPREMADE`, `FNETIPFREE`, `FNETIPDONE`, screenshot `fn-etip`, the `fn-live-tip-*` cases) and the `fn-tip-*` bad-input cases (and `enemyTooltip`, `set` and `free` off the game thread).

### Changed

- `core.fn.intercept`'s value error reads `fn.intercept: value must be a UObject, a tip (fn.enemyTooltip) or nil, got <x>` (was `value must be a UObject or nil`).

## [0.30.0] - not released on its own (ships with 0.45.1)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: mods can show long descriptions wrapped over several lines.

### Added

- Core story 47: wrapped long text. `text.create{ ..., wrap = <width> }` (feature `ui.text.wrap`):
  - `wrap` is a width in canvas units, a finite number from 32 to 4096; the text breaks into lines at that width, in its own style (the game look and its fonts where the host has them). Every host and container that takes a text takes a wrapped one; the width is the text's own and doesn't follow its slot.
  - A wrapped text holds up to 1,024 characters (256 without `wrap`, as before), counted in UTF-8 characters, in bytes when the text is not valid UTF-8; a longer one shows the first 1,024 with one `WARN` per element (`text '<id>': text is longer than 1024 characters; showing the first 1024`), on `create` and on `set`. Only the first `cap * 4` bytes of a text are looked at, so an oversized input costs bounded work.
  - The width is the TextBlock's `WrapTextAt`, written on a fresh widget before it joins its container, so Slate measures it wrapped on the first layout pass (a window hugs it from its first frame). A widget reused from before a hot reload at another width is replaced by a fresh one. If the write fails, one `WARN` names the element and the text shows unwrapped.
  - The width is fixed per element: a re-create with the same id and another `wrap` (nil counts as no wrap) raises `<core>.ui.text.create: text '<id>' has wrap <old>; remove it first to change wrap` (`<old>` is `none` for an unwrapped text) and changes nothing.
  - `wrap` and `style.overflow` exclude each other: `text.create` with both, or `text.setStyle` with `overflow` on a wrapped text, raises `<core>.ui.text: style key overflow can't be used with wrap`.
  - New error: `<core>.ui.text.create: wrap must be a number from 32 to 4096 (canvas units), got <x>`.
  - The `menu` scenario's wrapped 420-character text on window `IC` (`MEASURE wrap`, `LOOK wrap`, `ICWRAP2`) and the `ui-wrap-*` bad-input cases.

### Changed

- `text.create`'s unknown-key text lists `wrap`: `(valid: id, text, place, style, wrap)`.
- The bounded `cap * 4`-byte prefix applies to texts without `wrap` too: a text whose only invalid UTF-8 byte lies past its first 1,024 bytes is now cut in characters, not bytes. Otherwise texts without `wrap` behave as in 0.29.0.

## [0.29.0] - 2026-11-22

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: a mod's window over the Create World screen now hands focus back to it.

### Added

- Core story 46: windows over a game screen. `screen.open{ id, close, over = "createServer", returnTo = <widget> }` (feature `ui.screen.over`; `returnTo` needs `over`; both apply to a fresh open only: an already-open id returns its handle unchanged):
  - The window opens only while that game screen is open for the local player (`the createServer screen is not open (a window over it opens only while it is)`).
  - `returnTo` is kept as a weak handle and freed at every close (any reason).
  - When it closes and no window is open anywhere: with the screen still open, input mode UI-only on the screen and keyboard focus on `returnTo`; if neither it nor a descendant then holds focus and it is a UserWidget, its first focusable `Button` (at most 64 widgets walked); else the screen itself, with one `WARN` per window id when `returnTo` was given. Each focus is read a game-thread frame (100 ms) after it is asked for, so the outcome is known within about 200 ms; a widget scrolled out of view takes no focus. With the screen gone, the menu as before. This mod's next window down, or another mod's open window, takes focus as before.
  - The screen's `closed` or `lost` (the game's Back) closes the mod's windows over it with reason `parent` (a watcher hears the upper windows' `closed` first), within about a second; a map change still gives `lost` (the menu's loss).
  - Internal diagnostic, not dependent API (`screen.stats` isn't on `core.ui`; core's tests and scenarios read it): `screen.stats().returned`, the last close's focus outcome (`window`, `returnTo`, `returnTo-button`, `screen`, `menu`, or nil).
  - New errors: `over must be a game screen name or nil (valid: createServer), got <x>`, `returnTo needs over (a window over a game screen)`, `returnTo must be a widget or nil, got <x>`, `returnTo is not a live object`, `returnTo is not a widget`.
  - The `createserver` scenario's `OV*` steps and the `ui-screen-*` bad-input cases; `game_test.lua` covers every row of the story's matrix.

### Changed

- `screen.open`'s unknown-key text lists `over` and `returnTo`: `(valid: actions, close, id, over, returnTo)`. Windows opened without `over` behave as in 0.28.0.

## [0.28.0] - 2026-11-21

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: the Mod Manager shows one screen with one row per mod and a details panel beside the list. With a gamepad, X shows or hides the details, Y jumps to the search box, and LB and RB switch tabs (on a keyboard: X, Y, Q and E).

### Added

- UI-18 (Mod Manager v2 story 9; `ui-helpers-contract.md` UI-18), add-only:
  - `list.create{ onFocus = fn(list, row) }`: called once each time the window's focus moves into a different row of the list (keys, a hover, `core.ui.focus`, a click, a fresh window open), never for a move within the row (a window returning to the row it left is no move) and never re-entrantly (a move made inside the callback is reported after it returns), through core's dependent-callback path (a throw is logged once per list) and under the hook constraints, as a control's `onChange` (cached assets and widget classes only, no hook registered). Re-creating the list replaces or clears it.
  - `list.create{ side = <panel> }`: a panel on the same window, inside nothing (a list that isn't on a window can't have one). Right on the last focusable of one of the list's rows moves to the panel's first visible focusable line; Left on the first element of a line in the panel returns to the row that last held focus, else the first row. With nothing focusable there, nothing moves.
  - `screen.open{ actions = { x = fn, y = fn, lb = fn, rb = fn } }` (any subset; each open sets or replaces them): the gamepad's X, Y, LB and RB, and the keys X, Y, Q and E, run `fn(window)` on the window, Handled, under the same hook constraints as `onFocus`. While a text box in the window is being typed in, the key goes to the box; during a row carry or a drag it runs nothing. An `open` without `actions` clears the window's actions. An action key counts as keyboard input (the focus chip) only when the window has that action and no text box types.
  - `core.ui.focus(handle) -> true | nil, reason`: focus to an element (a row: its first focusable) on the mod's top open window, with the current input mode's looks. Reasons `not focusable` and `not on top window`; a bad handle raises.
  - `button.create{ selected = bool }` and `button.setSelected(h, bool)`: a tab's look (the selection material, or the hover colours on a plain button) until it is unselected; focus and clicks are unchanged.
  - A text's `style.minWidth` (an integer 0-1024, `SetMinDesiredWidth`) and `style.align` (`left`, `center`, `right`, `SetJustification`), on text only.
  - A `layout = "vertical"` panel inside a row (`place = { row = h, fill = n }`, one of the row's 16 children) holding only text and images, at most 8. Focus never walks into it.
  - `WBP_<Core>Screen` stores `NavKey` (1 X / `Gamepad_FaceButton_Left`, 2 Y / `Gamepad_FaceButton_Top`, 3 Q / `Gamepad_LeftShoulder`, 4 E / `Gamepad_RightShoulder`, else 0) in its key overrides (the Blueprint change; rebuild the pak).
  - Features: `ui.focus`, `ui.list.onFocus`, `ui.list.side`, `ui.screen.actions`, `ui.button.selected`, `ui.button.setSelected`, `ui.text.minWidth`, `ui.text.align`, `ui.panel.row`.
  - `lr-*` cases in the `menu` scenario (35 bad inputs and a control on the game thread, 6 off it) and the LR round trips (X, Y, Q and E included); `focus_test.lua` covers every core row of the story's matrix.

### Changed

- Error texts that list valid keys: `unknown style key` lists `align, background, font, look, minWidth, overflow, padding`; `list.create`'s unknown key lists `onFocus` and `side`; `button.create`'s lists `selected`; `screen.open`'s lists `actions`. A panel placed in a list now raises `a panel can't go inside a list (only a vertical one inside a row)` (was `a panel can't go inside a list or row`).

## [0.27.0] - 2026-11-21

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: the Mod Manager can now update and uninstall mods from the community catalog, Nucleus and the Mod Manager included for updates. An update removes the old version's files the new one no longer has, and an uninstall removes a mod's files and its `mods.txt` line, both when the game closes. Only files that are exactly what that version installed are removed: a file you changed is kept. A version the catalog has revoked can be replaced by an older good version.

### Added

- `Nucleus_CatalogUnstage(id, version)` (Mod Manager v2 story 6; README "Updates and removals"): stages the removal of an installed catalog mod on the catalog worker; the argument checks of one `Nucleus_CatalogStage` pair (exactly 2 arguments) and the same `nil, reason` answers up front. A `delete` line for each file the installed version owns and `modstxt <Name> remove`, merged by owner into the staged plan under `apply.lock` (a pending install of the same mod is replaced; staged files nothing references any more are removed). Outcomes `ok`, `not-installed`, `changed`, `not-in-catalog`, `base-pack` (Nucleus and Mod Manager: the installer removes those), the download outcomes, `applying`, `interrupted`, `error`; payload of `ok` `{"txn","owners":[{"id","version","name","files","kept"}],"ops"}`, else `{"failed":<id>}`.
- "Files of the installed version" (`native/src/stage/install.cpp`, shared by update and removal): `installed.txt`'s records for the owner when it has any, else the installed (id, version)'s release named by the verified index (any game build), downloaded and verified like an install even when revoked (only read, never staged) and mapped like an install, else `not-in-catalog`. A listed file counts as owned only when it is on disk with that SHA-256; another hash is kept (counted as `kept`), a missing one skipped; player data is never listed.
- `core.catalog.unstage(id, version)` (also `require("nucleus.catalog").unstage`): checks its arguments before any native call; never raises.
- The test flavour of `main.dll` (`build.ps1 -TestCatalog`, target `CoreNativeCatalogTest`, built with `CORE_CATALOG_TEST` into `native/build-test/main.dll`, never packaged): only it reads `NucleusData\catalog-test.json` (`keys`, `proxy`, `pinCert`: story 2's test-exe options) so the VM can run against a fixture catalog signed with test keys. `build.ps1`'s package step refuses any `main.dll` carrying its marker.
- The catalog test exe's `-Unstage <id> <version>`; `stage.tests.ps1` gains the update, revocation and removal cases (63 checks); `cat-unstage-*` bad-input cases on and off the game thread and one unstage of an id no catalog has; `catalog_test.lua` covers `unstage`.

### Changed

- `Nucleus_CatalogStage` with an installed owner is an update: the installed version's files (above) that the new release doesn't put get `delete` lines, also for a mod the installer put there (before, only `installed.txt`'s records did). An installed version neither `installed.txt` nor the catalog knows gets no deletes. A `downgrade` is now allowed when the installed (id, version) is revoked: a verified `revoked.json` entry with its normalized id and version whose sha256 is the index's for that version (any case), or whose version the index no longer lists. Both revocation actions only flag; nothing is turned off.

## [0.26.0] - 2026-11-21

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: the Mod Manager can now install mods from the community catalog. When you confirm an install, Nucleus downloads each mod (and any mod it needs that you don't have, or have in too old a version), checks it against the signed catalog, opens it and checks every file's place before anything is kept; the files are put in place by Nucleus's helper when the game closes. A download that doesn't match the catalog, or a zip with anything unexpected in it, is refused and nothing changes.

### Added

- `Nucleus_CatalogStage(id1, v1, ..., idN, vN)` (Mod Manager v2 story 5; README "Installing from the catalog"): stages 1 to 16 catalog mods in one change on the catalog worker; `nil, reason` up front: `busy`, `no verified index`, `applying`, `interrupted`, `data folder unknown`. Each pair is downloaded through the catalog download (a still-valid `downloads/<sha256>.zip` reused), checked again in memory, read with core's own strict zip reader (`native/src/stage/zip.cpp`: no zip64, multi-disk, encryption or methods other than stored and Deflate; counts, bounds and local headers must agree; safe UTF-8 `/` names, none twice without case; 1024 entries, 256 MiB per entry, 512 MiB in all; inflating capped at the declared size + 1 and the CRC-32 checked), mapped to install-layout targets (`Mods/<Name>/...`, `LogicMods/<Name>.pak`, `<Name>_P.pak` only, through story 3's target rule; one `<Name>`, equal to the index name; never UE4SS, `dwmapi.dll` or player data), checked against the zip's and the disk's `mod.json` (`id-mismatch`, `folder-in-use`, `downgrade`), and merged into the staged plan by owner under `apply.lock` (staged files written as `<sha256>.tmp` and renamed, a fresh txn, unreferenced staged files and the used downloads removed; `delete` lines for files `installed.txt` records that the new version lacks). On any failure the staged plan and files stay byte-identical. Outcomes `ok`, `not-in-catalog`, `not-a-mod`, `revoked`, `too-large`, `downloads-full`, `size-mismatch`, `hash-mismatch`, `url-not-allowed`, `unreachable`, `bad-zip`, `bad-layout`, `name-mismatch`, `id-mismatch`, `folder-in-use`, `downgrade`, `applying`, `interrupted`, `error`; payload of `ok` `{"txn","owners":[{"id","version","name","files","bytes"}],"ops"}`.
- `core.catalog.stage(list)` (`list = { { id, version }, ... }`, also `require("nucleus.catalog").stage`): checks the list before any native call; never raises.
- miniz 3.0.2 (MIT, `native/third_party/miniz-3.0.2/`): only `tinfl_decompress` and `mz_crc32` are used. The package gains `LICENSES/miniz.txt`.
- The catalog test exe's `-Stage <id> <version> ... -Root <dir>` and `native/test/stage.tests.ps1` (fixture zips built at run time, a signed test index, the HTTPS fixture server, then story 3's helper applies the staged plan); `cat-stage-*` bad-input cases on and off the game thread and one stage of a pair no catalog has; `catalog_test.lua` covers `stage`.

## [0.25.0] - 2026-11-21

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: mods can now show a text box in their windows, such as the Mod Manager's search box. Click it and type, or move to it with the arrow keys and press Enter to type; Enter finishes, and Escape leaves the box and keeps what you typed (a second Escape closes the window). Typing needs a keyboard; the rest of a window still works with a gamepad.

### Added

- `core.ui.textbox` (Mod Manager v2 story 4): a single-line text box. `create{ id, text, hint, place, width, maxChars, tooltip, enabled, onChange, onCommit }` (width 64-1024 canvas units, default 320; maxChars 1-256, default 64; hint at most 64 bytes; text at most maxChars characters, valid UTF-8, no control characters), `set(h, text)`, `get(h) -> text`, `setEnabled`, `setVisible`, `setTooltip`, `remove`, `isShown`. Text read from the widget loses its control bytes and is cut to maxChars (then written back); `onChange(h, text)` runs only when the cleaned text changed, `onCommit(h, text)` on Enter or when the box loses focus (Enter and the focus clear it causes are one commit); both through `C.callDependent` in `pcall`, a throw logged once per box; `set` never calls back. Features `ui.textbox` and the path of every function (`ui.textbox.create` ... `ui.textbox.setTooltip`).
- `WBP_NucleusTextbox` (CoreGen `BuildTextbox`): SizeBox `Frame` -> Border `Background` -> EditableText `Box` (RevertTextOnEscape off, ClearKeyboardFocusOnCommit on, SelectAllTextWhenFocused off), the slider's number-box look; `Box.OnTextChanged` and `OnTextCommitted` call the hookable counters `Nucleus_OnTextboxChanged` and `Nucleus_OnTextboxCommit`; the class default is focusable. `build.ps1` requires the widget in the pak.
- Focus: a text box is focusable and gets the focus chip in a row. Accept on it gives the EditableText keyboard focus; Enter commits and hands focus back to the field; Escape while typing leaves the box for the field and keeps the text (the next Escape closes the window); a mouse click types directly. Typing and committing move the window's focus model to the text box without moving keyboard focus.
- Tests: `controls_test.lua` and `focus_test.lua` cover the text box; the `menu` scenario gains 26 `tb-*` bad-input cases (CTCASES 111), the off-thread `tb-*` cases and a typed round trip (`type abc`, ENTER, then ENTER, `type x`, ESCAPE).

### Changed

- The error texts that list control kinds name the text box: `row.create`'s `control` ("a checkbox, choice, slider, text box or button handle") and a panel moved to the HUD ("holds controls (checkboxes, choices, sliders or text boxes)").

## [0.24.0] - 2026-11-21

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: when the Mod Manager installs, updates or removes a mod while the game runs (coming in its next versions), Nucleus now finishes the job after the game closes, however it closes: quitting from the menu, Alt+F4, or the game being ended. If anything goes wrong (for example a file another program holds open), every file is put back as it was and the change is tried again the next time the game closes, up to three times before it is dropped (a damaged download is dropped at once); the Mod Manager tells you what happened when you next open it. Nucleus's small helper `NucleusRestart.exe` does this; it only ever writes mod files, the Blueprint and `_P` paks of mods, `mods.txt` lines, and its own `NucleusData` folder, never UE4SS or the game's own files.

### Added

- Staged changes (Mod Manager v2 story 3; README "Staged changes"). A change is a plan `ue4ss/NucleusData/staged/plan.txt` plus staged files named by their SHA-256 (`native/src/stage/plan.cpp`: the format, the allowed targets, the install layout from the module path, SHA-256 through Windows CNG). The relaunch helper gains an apply mode (`--apply`, `--mode none`; no time limit): it waits for the game to exit, then (`native/src/stage/apply.cpp`) checks the plan, every target (only mod files under `Mods/<Name>/`, `LogicMods/<Name>.pak` and `Paks/<Name>_P.pak`; never a stock UE4SS mod, a reparse point or anything else) and every staged file's size and SHA-256, takes `NucleusData/apply.lock`, and applies with a journal and backups: new files written beside their target and renamed into place, `mods.txt` edited with the Mod Manager's rule, `NucleusData/installed.txt` recording the owner, SHA-256 and target of every file, and on any failure every step undone in reverse order, byte for byte. An interrupted apply is rolled back by the next helper first. A failed change stays staged (`failed`) and is discarded after 3 attempts, or at once for a bad plan or a staged file that doesn't match (`NucleusData/failed/`). The result is `NucleusData/apply-result.txt`. A plan may update the helper itself (the running copy is renamed to `bin/NucleusRestart.<txn>.old`, deleted by a later helper). The helper relaunches the game after applying only when `relaunch.txt` asks for it.
- New natives `Nucleus_ApplyStatus()` (`staged, result, txn, reason, path, attempts, changes`), `Nucleus_ApplyStart()` (starts the helper in apply mode: `true` or `nil, "nothing staged" | "already started" | "applying" | "helper missing" | "command line too long" | "start failed: <code>"`) and `Nucleus_ApplyAck(txn)` (`true` or `nil, "no result" | "txn mismatch" | "delete failed: <code>"`), any thread. `core.apply` (`status`, `start`, `ack`; never raises) and `require("nucleus.apply")`; feature `apply`.
- Tests: `native/test/apply.tests.ps1` (every case against the helper's test build and a temporary install layout; the test build gains `--root`, `--fail-after` and `--crash-after`), `native/test/New-StagedPlan.ps1` (writes plans), `test/unit/apply_test.lua`, and `bad-input`'s `apply-*` cases.

### Changed

- `Nucleus_RestartStart`: while this session's apply helper waits, it writes `NucleusData/relaunch.txt` (the game's and the helper's process ids) and answers `true` instead of starting a second helper, so Restart now applies the staged change and then starts the game. Without a waiting apply helper it is unchanged.
- The helper now links Windows CNG (`bcrypt.dll`); `build.ps1` allows it in the helper's imports and still scans `main.dll` and the helper with Windows Defender.
- Review of story 3: the helper waits only for game exes (in the game folder or under `NuclearNightmare\Binaries\`), so the crash reporter a crashed game leaves open no longer delays a change by 60 s; an `installed.txt` it can't read or parse fails the apply instead of being rewritten without the other mods' entries; a self-update writes the new copy before renaming the running one aside. New tests for each, and for a self-update cut short.

## [0.23.0] - 2026-11-20

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: Nucleus can now download and check the community mod catalog itself, inside the game, so the Mod Manager can later show what is available. It only does so when a mod asks (the Mod Manager will, at startup), only over HTTPS from the catalog's own addresses on GitHub, and it trusts only files signed with the catalog's keys built into Nucleus. What it fetches is kept in `ue4ss/NucleusData/` beside your mods.

### Added

- The signed catalog in core's native part (Mod Manager v2 story 2; README "Catalog"). New natives `Nucleus_CatalogRefresh()` (fetch and verify keys.json, index.json and revoked.json: `job` or `nil, "busy" | "data folder unknown"`), `Nucleus_CatalogDownload(id, version)` (one release file the verified index names, kept as `ue4ss/NucleusData/downloads/<sha256>.zip` only when its size and SHA-256 match: `job` or `nil, "busy" | "no verified catalog" | "not in the catalog" | "too large" | "downloads folder full" | "data folder unknown"`) and `Nucleus_CatalogPoll(job)` (`"running"`, or `"done", outcome, message, payloadJson`, or `nil, "unknown job"`), running on one background worker that never touches Lua or a UObject; any thread may call them. The rules, outcome codes and messages are `tools/release/verify.ps1`'s (trust roots and endpoints compiled in, keys.json first, serial rollback guards, at most 2 endpoint restarts and 5 redirects to allowed hosts, 4 MiB and 4096-byte caps, 403/429 back-off, the last verified copy only when every base is unreachable). WinHTTP (TLS 1.2+, the system proxy, Windows' certificate checks), Windows CNG for SHA-256, and Monocypher 4.0.2 (CC0-1.0 OR BSD-2-Clause, `native/third_party/`) for minisign's Ed25519 and BLAKE2b. State and the last verified copy in `ue4ss/NucleusData/catalog/`. Core's destructor cancels a request in flight and joins the worker. `core.catalog` (`refresh`, `download`, `poll`, the payload decoded; never raises) and `require("nucleus.catalog")`; feature `catalog`. Log lines `native: catalog: refresh job <n> started` and `native: catalog: <kind> job <n> done: <outcome>: <message>`.
- The package has `Mods/Nucleus/LICENSES/monocypher.txt`. `build.ps1` builds the never-packaged test exe `NucleusCatalogTest.exe` (verify.ps1's parameters and output; a named proxy and a pinned certificate for the workspace's local HTTPS fixture server) and checks it imports only Windows system DLLs. Tests: `native/test/catalog.tests.ps1` (verify.ps1's own fixture runners against the test exe, every fixture and fetch scenario; mod id cases; built-ins; downloads and bounds; an unpinned certificate refused), `test/unit/catalog_test.lua`, and `bad-input`'s `cat-*` cases with one refresh polled until done.

## [0.22.0] - 2026-11-20

- Catalog listing: the display name "Nucleus (Mod Core)", a description and categories.

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: mods can now add their own controls to the game's Controls menu (Settings, Controls). You bind them there like any game control, with a key or a gamepad button, and the game saves them with your other bindings. When you uninstall such a mod its row disappears, and your binding comes back if you install the mod again. That needs Nucleus itself installed: without Nucleus, such saved rows show unlabeled at the bottom of the Controls page.

### Added

- Mod controls in the game's Controls menu (core story 44, CAP-14; README "Mod controls"). `core.input.control{ id, action, label, key, gamepad, near } -> true`, `release(id) -> boolean`, `list()` and `state(id) -> boolean`; features `input` and `input.control`; errors `nucleus.input.<fn>: <problem>`. Core's own Lua state registers each control with the engine's Enhanced Input user settings (mapping name `<mod id>:<id>`, a `PlayerMappableKeySettings` on the dependent's action, one mapping context per control at priority 0, added again after every map load), so the game draws the row, captures keys and saves them in its own `EnhancedInputUserSettings.sav`. On each Controls page core moves its rows after the `near` row, lets their key selectors take gamepad buttons, and hides the rows of controls no loaded mod declares (never erasing them). Caps: 8 controls per mod, 64 in all. An action whose key settings already name another row (a game action) is refused with one ERROR; a name core gave an action for a released control is taken over when the action is declared again under another id. New channel ops `input-control`, `input-release`, `input-state` and `input-list`. The Settings overlay (`SettingsMenu_draggable_C`) is polled by core's own state as an internal host; it isn't a placement host for dependents. Tests: `test/unit/input_test.lua`, `bad-input`'s `in-*` cases, VM scenarios `controls` and `controls-restart`.

## [0.21.0] - 2026-11-20

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: Nucleus has five new icons that show where a mod runs (the host, each player, both, or unknown). The Mod Manager uses them.

### Added

- Five icon keys for `{ icon = <key> }` (Mod Manager story 12): `scope-host`, `scope-client`, `scope-host-plus`, `scope-both` and `scope-unknown`, white 128x128 placeholders drawn by `art/icons/draw.ps1` (our own shapes) and packed as `/Game/Mods/Nucleus/Icons/T_ScopeHost`, `T_ScopeClient`, `T_ScopeHostPlus`, `T_ScopeBoth` and `T_ScopeUnknown`. Add-only: no existing behaviour changes; the only changed text is the valid-key list of `unknown icon '<key>'`. `build.ps1` refuses a pak without them.

## [0.20.0] - 2026-11-20

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: the Mod Manager can now restart the game for you. Its RESTART NOW button closes the game and starts it again: through Steam on a normal install, with your Steam launch options (even if you started the game some other way). Nucleus has a new small program for this, `Mods/Nucleus/bin/NucleusRestart.exe`; it runs only when you press the button, waits for the game to close, starts it again and exits.

### Added

- Restart now (core story 45, Mod Manager story 8; README "Restart"). New natives `Nucleus_RestartMode()` (`"steam"` when Steam's `appmanifest_2909110.acf` sits two folders above the game folder, else `"direct"` when `steam_appid.txt` is beside the exe, else `nil, "unsupported launch"`) and `Nucleus_RestartStart()` (`true`, or `nil, "unsupported launch" | "helper missing" | "already started" | "command line too long" | "start failed: <code>"`; at most one waiting helper at a time, a new one once the last has exited; it never quits the game). Both take no arguments (`<fn>: takes no arguments`) and touch no UObject. `core.restart` (`mode`, `start`; never raises; `nil, "native part missing"` without the natives) and `require("nucleus.restart")`; feature `restart`. The relaunch helper `bin/NucleusRestart.exe` (a GUI-subsystem program with no window, no shell, no network and no file writes; Windows system libraries and the static C runtime only, never UE4SS): it gets a `SYNCHRONIZE` handle to the game (its only inherited handle) and the game's own exe, working folder and command line, waits up to 120 s for the game to exit, then opens `steam://rungameid/2909110` (`steam`) or starts the same exe with the original command line byte for byte (`direct`, so a dev copy keeps its `-userdir`); a timeout or a bad argument launches nothing. Log lines `native: restart: helper started (mode=<m>, pid=<n>)` and `native: restart: not started: <reason>`.
- The package has `Mods/Nucleus/bin/`. `build.ps1` builds the helper and its never-shipped test build `<name>RestartTest.exe`, refuses a helper importing anything but Windows system DLLs, and scans `main.dll` and the helper with Windows Defender (a detection refuses the build; results in `build/logs/defender.txt`). Tests: `native/test/restart-helper.tests.ps1`, `test/unit/restart_test.lua`, and `bad-input`'s `restart-*` cases.

## [0.19.0] - 2026-11-19

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: a mod made only for the host (`scope` `host`) now waits until you host a game before it starts, so it does nothing while you play in someone else's lobby. Other mods load as before.

### Added

- The host gate (distribution story 14; README "Versioning"). `connect` reads the dependent's own `mod.json` `scope` (`nucleus.net.client` `ownManifest` now returns it) and holds back a `host` mod's `onReady` until this machine hosts a world (`<core>.net.role` is `host`): one `CONNECT dormant <mod>: scope host, waiting until this machine hosts` line, no timeout while it waits, no channel calls; then `CONNECT ok` and `onReady` once. `connect{ ..., dormant = false }` opts out; a non-boolean `dormant` logs one WARN and is ignored. `client`, `host-plus`, `both`, and a missing or unknown scope (the retired `all` included) load everywhere as before. Dormancy only delays `onReady`, once per machine: core never refuses or stops a mod because of its scope. Pure decision `C._dormant(scope, role, optOut)`, unit-tested in `test/unit/versioning_test.lua`. New test scenario `scope-host` (VM).

### Changed

- A setting's `scope` in `mod.json` `settings` is `client | host | both`; `all` is left out with `WARN settings: ... left out: scope must be client, host or both`. Setting scope `all` is removed without a deprecation period, an accepted exception to "core only ever adds" because no mod using it was ever released (distribution story 14); a dependent still declaring it loses that setting with one WARN.
- Core's own `mod.json` `scope` is `client` (was `all`, which the release tools now refuse).

## [0.18.0] - 2026-11-19

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: nothing changes by itself. Mods can now take over a few of the game's own buttons, starting with the enemy cards on the create-world screen (Difficulty uses this).

### Added

- Function interception (core story 43, CAP-13; README "Function interception"). Core's native part can cancel a Blueprint function or replace what it returns, which Lua can't (UE4SS hooks on Blueprint functions run after the body). A dependent installs a rule as data with `core.fn.intercept{ fn, target, action = "skip" | "replace", value, onCall } -> id` on a function of a compiled-in allowlist (the enemy cards' click and `GetToolTipWidget` on `EnemySlot_Button_C` and `BatSlot_Button1_C`, each pinned to its signature and re-validated at install), for one target object or any instance; `release(id)`, `runOriginal(id, f, ...)` (the game's function runs for every call `f` makes) and `list()`. One `ProcessLocalScriptFunction` pre-callback, registered once, applies the rules on the game thread for every caller (delegate broadcasts, UMG bindings and Lua calls proven in game; Blueprint bytecode not yet, since none calls these functions) and never calls Lua; with no rule it costs one atomic load per Blueprint call. An exact-target rule beats an `any` rule; one owner per (function, target), another mod is refused by name. `onCall(obj)` hears about each applied call on the next frame through the mod's own post-hook. Replacement objects are kept alive while held by an entry in the game instance's `ReferencedObjects` (UE 5.6 ignores a root flag set from outside the engine's `AddToRoot`). A rule on a target ends with its target or function (dropped at the next install), so a dependent installs again on each screen open. A mod's rules go when its Lua stops (`native: intercept: released <n> rule(s) of <Mod> (Lua stopped)`), and whatever is left when core unloads (`unloading: ... released <n> intercepts`); a replacement released off the game thread (hot reload, unload) stays referenced by the game instance until the game exits. New natives `Nucleus_FnIntercept`, `Nucleus_FnRelease`, `Nucleus_FnSuspend` and `Nucleus_FnList`, each with bad-input cases (`fn-*`, `fn-live-*`). `core.has`: `fn`, `fn.intercept`. New test scenario `intercept` (VM, two passes around a Ctrl+R; `run.ps1` serves a `hotreload` request).

## [0.17.1] - 2026-11-19

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: with a keyboard or a gamepad, a focused checkbox now looks as it does unfocused inside a light blue ring: a ticked one keeps its tick, an unticked one stays dark and empty, so ticked and unticked no longer look swapped. Pressing A or another gamepad button no longer drops the focus chip: only the mouse itself switches to the mouse look.

### Fixed

- A chipped checkbox's icon keeps its own colours (core story 42). Story 41's dark ink (`theme.game.focusChipInk`) tinted the checkbox's ticked / unticked texture, so a focused ticked box became a dark filled square and an unticked one showed blue through it. Now a checkbox on the chip draws its icon in the colours its own style gives it unfocused (dimmed, the game's text / text hover, or white; `button.lua` `ownColors`); every other chipped control keeps the ink. Behind a chipped checkbox's icon a dark box now shows (`WBP_<name>Button`'s new `Image "IconBack"` in an `Overlay "IconStack"` inside `IconBox`, set by the new `SetIconBack(Show, R, G, B, A)`; collapsed by default) in `theme.game.focusChipBack` (the panel's dark, sRGB #101418), so the box's transparent inside no longer shows the light chip: an unticked box is dark and empty inside the chip's ring. It is hidden when the chip leaves and never shown on another kind. With a pak older than 0.17.1 (no `SetIconBack`) one WARN names the focus chip and it is not called again in that Lua state. The chip's colour, size and scale and every button's layout are unchanged.
- The focus chip stays after a gamepad press (core story 42). The game runs CommonUI: on gamepad input its analog cursor moves or hides the platform cursor and can turn the Accept button into a simulated mouse click, which core took for a real pointer move (a hover) or a mouse click and so switched to mouse mode. A hover or a click now switches to mouse mode only when the game's `CommonInputSubsystem` (the window's player controller's local player, `SubsystemBlueprintLibrary:GetLocalPlayerSubsystem`) does not report gamepad input: a hover while `GetCurrentInputType() == Gamepad` is ignored (counted in `hoverIgnored`, the pointer re-recorded); a click while it is Gamepad or `bIsGamepadSimulatedClick` is set keeps the mode. Only clicks read the simulated-click flag, so a flag left set after a simulated click never blocks a real mouse hover. Without CommonInput (class missing, no subsystem, a failing call, which logs one WARN naming the focus chip) story 39's rules apply; after a miss the class is not looked up again in that Lua state. Every valid navigation key now records the pointer (also one left to the focused widget, such as Accept), so content moving under a still pointer after it is not a hover. The Accept key's own click stays the key's (story 39). No public API change; Lua and the pak (the button widget's `IconBack`). Verified in the VM (Mod Manager `screen`, keyboard); the gamepad check by hand is pending (the VM has no gamepad).

## [0.17.0] - 2026-11-19

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: a custom map can now have several start spots, like the stock maps. At each match start the team begins together at one of them, picked at random with even odds. Maps with one start spot play as before.

### Added

- Start zones for kit levels (core story 40). A PlayerStart whose Player Start Tag is `Zone<n>` (n = 1 or more, digits only, leading zeros allowed, any case: `Zone2`, `zone02` and `ZONE2` are zone 2) belongs to start zone n. When a level has any zone tag, the host picks one zone at the match start with equal odds (`math.random`) and fills all ten `GameStartService_C` `*Starts` arrays with that zone's starts, sorted by name, so the game's own pick of an array no longer decides. Untagged starts in a zoned level are left out of the arrays (one can still be a Computer's Reinforcement Start). Every zone needs 20 starts, as a single cluster does, since any zone can be picked. The OK line names the zones and the pick: `OK WIRE GameStartService_C at <loc>, <k> start zones (Zone1 x20, Zone2 x20), picked Zone<n>: 10 *Starts arrays x <m> PlayerStarts (<c> Corrective lobby start left out, <u> untagged left out); ...` (at most 16 zones listed, then `+N more`). A zone under 20 starts, a `zone`-prefixed tag that isn't a zone (`Zone0`, `Zone`, `ZoneA`, over 9 significant digits; that start is left out) and a Corrective count other than 1 go into the one `FAIL WIRE PlayerStarts:` line, and the arrays are still filled. A level without zone tags is filled exactly as before.

### Changed

- The `Corrective` lobby start's tag is matched case-insensitively, as the game's own FName comparison does, for the start arrays and the cabin sound (`corrective` was a ground start before).

## [0.16.0] - 2026-11-18

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: in a mod's window whose list allows it (Mod Manager's load order, in a later release), drag a row with the mouse to move it: the row dims, a copy of it follows the pointer, a light line shows where it will land, and the list scrolls when you hold the pointer near its top or bottom; let go to drop it, Escape or a right click puts it back. With a keyboard or a gamepad, hold Enter or A on a row for a moment to pick it up (it shifts right on a hotter band), move it with Up and Down while you hold, let go to drop it, B or Escape puts it back. A short press does what it always did (a checkbox still toggles). Locked rows stay where they are.

### Added

- Drag to reorder rows in a list (core story 38, UI-16). `core.ui.list.create{ ..., reorderable = <boolean|nil>, onReorder = <function(list, ids)|nil> }` (`onReorder` needs `reorderable = true`), `core.ui.row.create{ ..., locked = <boolean|nil> }` and `core.ui.row.setLocked(h, locked)`; the same-id `create` updates them. Only visible, unlocked rows (not game-style rows) of a reorderable list move, and only while the list sits in the mod's global top open window; a locked row and every other visible child (a text, a button, a lone control) never change index and bound the move (a row moves within the run of children between them); hidden children keep their place among their neighbours. Core moves the rows (one rebuild of the list's box) and calls `onReorder(list, ids)` once per finished move that changed the order, inside a dependent callback (cached assets only); `ids` is a new array of every child's id in the new order. `panel.setOrder` / `move` never call it. Any change a dependent makes to the list (its order, a child added, removed, shown or hidden, a lock, `reorderable`, its removal) cancels a move in progress first, with no callback. `core.has`: `ui.list.reorderable`, `ui.row.setLocked`.
  - Mouse: UMG's drag and drop. `WBP_<name>Row` gets `Draggable` (Lua sets it on movable rows of an active list on the UI tick), an `OnMouseButtonDown` override (a left press on the row's own area starts Slate's drag detection, its dead zone; a press on a control stays the control's), `OnDragDetected` (a new `DragDropOperation`; `<name>_OnDragStart` lets Lua accept it) and `OnDragCancelled` (`<name>_OnDragCancel`). The dragged row stays at 40% (`theme.reorder.sourceOpacity`) while `WBP_<name>Lift` (new: the row's size, the band's look, copies of its texts where they sit, not its images or controls) follows the pointer from the grab point. `WBP_<name>List` gets an Overlay `Layer` with an insertion line `Line` (2 units, `theme.game.accent`) and an `OnDrop` override (`<name>_OnDrop`). A 16 ms game-thread loop runs during a drag, a hold or a carry: in a drag it moves the line (hidden while the pointer is outside the list) and auto-scrolls within 32 units of the list's top or bottom (`theme.reorder.edge`), proportionally to depth up to 600 units/s (`theme.reorder.speed`), also with the pointer held still. A left release over the list drops (focus on the moved row); Escape, a right release, a release elsewhere, B / Back, the window or the list going, or an API change cancels.
  - Keyboard and gamepad: holding Accept (Enter, A) for 0.4 s (`theme.reorder.holdMs`) on a movable row's control, or on a movable row without controls (now a focus stop itself), picks the row up: keyboard focus goes to the row's own widget (a held button is released, so it doesn't click), the row shows the carry band (a third instance of the selection material, `theme.game.carryRowColors`; the strong band until the UI tick can make it) and shifts 8 units right (`theme.reorder.lift`). While held, Up / Down move it one visible slot (one rebuild per step, scrolled into view; at its segment's edge nothing moves), Left / Right and the key's repeats do nothing, B / Escape puts the pickup order back (the window stays open). Releasing the key drops it: `WBP_<name>Screen` gets an `OnKeyUp` override calling `<name>_OnNavUp`. A shorter press is a tap: the control's own action, as before. A click, a hover-free focus change, a covered or closed window, or an API change cancels a carry; hovers are ignored during a hold, a carry or a drag.
  - Story 37's rules hold: the new hooks are registered once per Lua state, by full path, from the UI poll, while it has a reorderable list; their bodies run under `pcall` with `C.inDispatch` raised, a fault is one `WARN`, another mod's or a stale widget is ignored and counted; the lift class and the carry instance are kept warm by the UI tick. An old pak: one `WARN`, no mouse drag (and without `<name>_OnNavUp` no keyboard pickup).

## [0.15.5] - 2026-11-18

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: the focus chip (keyboard or gamepad) is now light blue instead of red, so it can't be mistaken for a ticked checkbox's red tick; the focused icon or text on it is dark (white read poorly on the light blue), so a focused ticked checkbox shows a dark filled box inside the blue frame.

### Changed

- The focus chip's colour (core story 41): one theme value, `theme.game.focusChipColor`, #6dd5ed in linear (0.1529, 0.6654, 0.8469), drives every chip (button, checkbox, choice, slider; the instance's `CinematicBaseColor` and `CinematicWearColor` in `focusChipColors` and the solid `focusChipSolid`, both derived from it, same table shape). What is drawn on the chip (icon, label, a choice's value, a slider's number) is one theme value too, `theme.game.focusChipInk`, near-black, sRGB #101418 (the panel as drawn in the VM shot), linear, because white read poorly on the light blue in the VM shot (a white gear on #6dd5ed, contrast about 1.7:1). No public API change; Lua only (no new pak).

## [0.15.4] - 2026-11-18

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: in a mod's window (Mod Manager's list), with the keyboard or a gamepad you now see which control of the highlighted row is focused: it sits on a bright red chip, its icon or text white. Using the mouse (moving onto a row or clicking) shows only the row's band, as before. List rows are a little taller.

### Added

- A focus chip on the focused control (core story 39). One input mode per Lua state, keys or mouse, set by the last input: a navigation key on a window gives keys (also when the key is left to the focused widget; the click the Accept key, Enter or gamepad A, makes a focused button do is the key's); a real pointer move into a row of the top window and every click (an element on any host, a window's BACK, the menu entry) give mouse. Opening a window keeps the mode, so a window opened by a mouse click shows no chip. Every focus look is decided in one place from the mode: in keys mode the focused button, checkbox, choice or slider inside a row of a core window draws its own face (button, checkbox) or background (choice, slider) with a second unnamed, transient instance of the game's selection material whose fill is brighter than the band (`theme.game.focusChipColors`, tint `focusChipTint`), its icon, label or value white (a slider's number through its box's content tint). An icon-only control's chip reaches up to 4 units beyond its icon (`focusChipPad`, at most half the row's gap and the row's own padding) through a render scale, so the layout never moves; a labelled one keeps the padding and minimum height of its own style. In mouse mode only the band and the 0.12.1 looks show. The instance follows the band's rules (one per Lua state behind a weak handle, never made inside core's key and click handling or a dispatch); until it can be had the chip is the solid `focusChipSolid` and the UI tick upgrades it; a creation failure keeps the solid chip for the session with one `WARN` (a game-look labelled button keeps its focus face then). A change of mode shows or removes the chip at once. Lone controls and BACK keep their 0.12.1 looks; the band's switch `focusRowStrong` doesn't affect the chip. Any failure is one `WARN` naming the focus chip; focus keeps working. No public API change; Lua only (no new pak).

### Changed

- A row in a list is a little taller and narrower inside (core story 39): its background padding grows by `theme.listRowPadY` (4) above and below and `theme.listRowPadX` (4) on each side, so a 28-unit icon no longer fills its row and the focus chip has room inside the list's clipped area. Rows outside a list and game-style rows are unchanged.

## [0.15.3] - 2026-11-17

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: a mod's title-menu entry (Mod Manager's MANAGE MODS) no longer pops in: the menu's button column stays invisible until the entry is in, so QUIT no longer jumps down a moment after the menu appears, on the first menu and on every return from a match.

### Fixed

- The menu entry's pop-in since 0.12.3 (core story 35). When a dependent with an entry learns of a new title menu (its creation callback, which only records the path and schedules), it hides the game's button column (`VerticalBox_104`) on the next engine tick (`ExecuteInGameThreadAfterFrames(1)`) with one write, its render opacity to 0, while the game still keeps the column's `Overlay_0` collapsed (0.25 s after the menu's Construct). The 500 ms poll writes the saved opacity back right after the entry's insert (or a failed one). Still no Lua inside `MainMenu_C:Construct`. Several dependents share one hold through a UE4SS shared variable (`nucleus.ui.menuHold`); the last one to insert shows the column. A hold older than 2 s on the open menu is shown anyway with one `WARN` (`... column ... still hidden ...`) naming the mods still waiting. Without `ExecuteInGameThreadAfterFrames` (no EngineTick hook) one `WARN` and the old behaviour. With debug on, a line for the hide (time since the menu's creation, `Overlay_0`'s visibility) and one for the show (ms hidden). No public API change; Lua only (no new pak).

## [0.15.2] - 2026-11-17

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: a mod's checkbox, choice, slider or button can no longer freeze the game by drawing an icon or a control for the first time when it is clicked (Mod Manager 0.2.0's first toggle hung on the restart icon). A mod's title-menu entry is not covered yet.

### Fixed

- A dependent's `onChange` (checkbox, choice, slider; also from Left / Right keys and slider nudges) and `onClick` (button) now run as "inside a hook" (core story 37, DW-69): core raises its dispatch flag around the callback (`C.callDependent`), so whatever the callback does there reads only cached textures and widget classes, registers no hook and no LoadMap hook. An uncached texture is applied on the next 500 ms UI tick; an element whose class isn't cached yet is attached on the next tick (a new deferred-attach queue, no "pak not installed" `WARN`); hooks and a LoadMap hook asked for there are registered by the next tick. Both pending queues keep the UI loop running until they are drained (DW-71). The window class is reloaded on each UI tick while the mod has elements on the menu, a window or a game screen, so a button's `onClick` can usually open a window (it is a weak handle: a garbage collection between ticks can still drop it); when it is cold there, `screen.open` raises an error that names the cause, before any window record is made. Behaviour, counts, debounce and `WARN` texts of every control are unchanged; the menu entry's `onClick` is not affected. No public API change; Lua only (no new pak).

### Changed

What a dependent sees inside a control's `onChange` or a button's `onClick`:

- An element created there whose widget class isn't cached yet attaches on the next UI tick (`isShown` is false until then).
- A texture set there (`image.set`, a button icon) may appear up to 500 ms later.
- `screen.open` there can raise when the window class is cold; call it again after the callback returns (for example on the next UI tick).

## [0.15.1] - 2026-11-17

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: in a mod's window (Mod Manager's list, for example) the focus band now follows the mouse: moving the pointer onto a row moves the highlight and keyboard focus there, and the arrow keys or the gamepad continue from that row.

### Changed

- The full-row focus band of core's windows (0.12.1, 0.12.2) follows the mouse (core story 36). `WBP_NucleusRow` overrides `OnMouseEnter` and calls its new hookable counter `Nucleus_OnHover`; the row's `Background` is now hit-testable (`Visible`, it answers no click or wheel), so the whole row counts. Each dependent's Lua state post-hooks it once, by full path, from the UI poll. A real pointer move into a row of its top open window moves focus, the focus look and the band to that row's focusable in the current column (clamped, as Up and Down do), without scrolling the list; keys continue from there. Whichever input moved last owns the band: an enter at the cursor position recorded at the last handled key, window focus, click or hover (a window opening or a list scrolling under a still pointer) is ignored. A hover does nothing while a text box of the window (the slider's number box) or anything outside the window holds keyboard focus, and ignores another mod's rows, covered windows, rows without a focusable, lone controls, BACK and rows outside windows. Inside the hook only cached assets are used; the 500 ms UI tick completes the strong band or a focus face. The internal focus stats (`focus.lua`) gain `hovers` and `hoverIgnored`. An older pak without `Nucleus_OnHover`: one `WARN`, keys and clicks unchanged. No public API change. Needs the new pak (`LogicMods/Nucleus.pak`).

## [0.15.0] - 2026-11-17

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: nothing changes on its own. A mod's own setting rows on the create-server screen can now look like the game's rows (the same background, fonts and spacing, a "?" with the game's own tooltip) and use the game's own "< value >" picker.

### Added

- Game-style rows (core story 33, UI-15): `core.ui.row.create` takes four new optional keys. `like = "<game row name>"` (a widget name in the open game screen, for example `Overlay_28`, the Difficulty row) makes the row copy that game row's look at every attach: the background image's brush, tint and height, the label's and the "?"'s font, colour and justification, every inner slot (label, inner box, control, "?"), and, in a game container, the row's own slot. The row stays core's tagged row widget; core builds native UMG widgets inside it (a label, a holder for the control, a "?"). A row with `like` sits directly on a game screen (its canvas or a game container: `place = { host = "createServer", container = "VerticalBox_202", after = "Overlay_28" }`), never inside a core panel, list or row. `label` (a string or a table of strings by language, 1 to 64 bytes each) is its label; `help` (a string or a language table, 1 to 512 bytes and at most 8 lines each) shows when the player hovers the "?", in the game's own tooltip widget (`W_ToolTip3_C`, its `Description`; one widget per attach and per change, never per hover); `control` (a checkbox, choice, slider or button handle of this mod) is placed into the row where the game row's control sits, the same as `place(control, { row = h })`. `label`, `help` and `control` need `like`.
- `core.ui.row.setLabel(h, label)` and `core.ui.row.setHelp(h, help | nil)` for rows made with `like` (nil hides the "?").
- `core.ui.choice.create{ widget = "game" }` now works on game-screen hosts (directly, or in a row, panel or list there): the game's own picker (`MultipleSelectBox_C`) inside a core-tagged wrapper. Its options must be distinct (the picker selects by text); with no `place` it starts on the createServer screen's canvas, so a row's `control = <handle>` moves it into the row. It shows its option from its first frame and after every rebuild of the list (the picker's `DefaultOption`). A real click on its arrows runs `onChange` once (post-hooks on the picker's two arrow handlers, registered from the UI poll and filtered to this mod's live pickers; the same 250 ms repeat rule as core's choice); `set` shows the option with no callback; `enabled = false` disables it. `tooltip` is refused (help belongs on the row's "?").
- Fallbacks: a `like` name that isn't a game row on the open screen (missing, or not an Overlay holding an Image and a HorizontalBox with a label, an inner box, a control and a "?") gives core's game look (the worn strip, the body font in the menu's text colour), with one `WARN` naming it per Lua state; when the tooltip widget's class can't be loaded the "?" gets plain tooltip text (one `WARN`).
- `core.ui.text.stats()` counts `likeCopies`, `likeFallbacks` and `gameTips`; `core.ui.choice.stats()` counts the game choices' clicks (`gameClicks`, `gameDropped`, `gameDebounced`, `gameIgnored`, `gameThrows`, `gameHooked`). Features `ui.row.like`, `ui.row.setLabel`, `ui.row.setHelp` and `ui.choice.game` (`core.has`).

### Changed

- `row.create`'s unknown-key error lists the new keys: `valid: control, gap, help, id, label, like, place, style`.
- `choice.create{ widget = "game" }` no longer raises "not available yet"; off a game-screen host it raises `nucleus.ui.choice.create: widget 'game' needs a game screen host (createServer), got '<host>'`. The unknown-widget text is unchanged (`valid: core`). No other text changes.
- The insert pass (0.14.0) no longer reads or restores the pickers inside another mod's core widgets in a game box (a game-style row's game choice restores itself).

## [0.14.0] - 2026-11-17

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: nothing changes on its own. Mods can now put their own rows inside the create-server screen's world settings list, among the game's rows (for example right after Difficulty), instead of over the screen.

### Added

- A placement intent inside one of the game's own boxes on a game screen (core story 32, UI-14): `{ host = "createServer", container = "<game widget name>", after = "<name>" | before = "<name>" | index = n | at = "end" }`, for every element kind. `container` names a `VerticalBox`, `HorizontalBox` or `ScrollBox` in the open screen's widget tree by its widget name (never a path; for example `VerticalBox_202`, the world settings list); anchors name a direct child of it. Positions count the game's children only: `after` and `before` a named game child, `index = n` before the game's n-th child (1-based, 1 to 256), `at = "end"` after the last; several elements at one position keep their creation order, and another mod's core widgets in the box stay right after the game child they followed.
- How it is done: box panels only append, so at the poll's `opened` core attaches the elements of each box and rebuilds the box once: from the first child out of order, every child is removed and added back in the wanted order, each game child with its own slot values (padding, size, alignment) copied back. Nothing is rebuilt when the order is already right. The game's rows are removed and re-added once per open that way. A re-added row's game pickers (`MultipleSelectBox_C`) run their PreConstruct again, which shows their default option, so core reads each picker's selected index before the row is taken out and sets it back afterwards (`SetSelectedOption`, which runs no game handler): the rows keep the values the game or the player set. The rows are otherwise never changed.
- A create or place of a container element while the screen is open never rebuilds the game's box inside the call (a place that moves an attached container element only takes its own widget out of the box at once): the container is queued and its insert pass runs on the host's next poll tick (within about half a second), one pass per container however many calls. So a dependent calling from one of the game's hooks never rebuilds the list inside it, and several creates give one rebuild. `isShown` is false until then.
- Fallbacks: an anchor that isn't a child of the box puts the element at the end of the box, and an index past the box's last game child does the same; a container that isn't found leaves the element unattached until the next open (`isShown` false), and so does a widget of that name that isn't one of the three box classes (its `WARN` says what it is: `'X' is a <class>, not a VerticalBox, HorizontalBox or ScrollBox`). Each logs one `WARN` naming it, once per Lua state.
- `isShown` of a container element means it is in its container on the open, drawn screen and not hidden by `setVisible`; the game may still hide the list itself (the create-server screen's settings list stays hidden until CONFIGURE).
- `core.ui.text.stats()` counts `containerRebuilds` and `pickerRestores` (game pickers put back after a rebuild). Feature `ui.place.container` (`core.has`).

### Changed

- The `unknown key` error of an intent lists the new keys: `valid keys: absolute, after, align, at, before, container, corner, fill, gap, host, index, inset, list, near, offset, panel, region, row, screen, side`. No other text changes. A `container` on the `hud`, `journal`, `menu` or `screen` host, with a corner, near or absolute key, or inside a core panel, list or row raises a clean `nucleus.ui.place: ...` error.

## [0.13.0] - 2026-11-17

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: nothing changes on its own. Mods can now add their own text, buttons and controls to the game's create-server screen (START GAME), for example extra world settings.

### Added

- `core.ui.game`, the game's own menu screens as hosts, keyed by host name (core story 31, UI-13). The first and only one is `"createServer"`, the create-server screen that START GAME builds new on every open. `watch(host, fn)` returns a token; `fn(screen, info)` gets `info = { event, host, path, reason }` with `event` one of `opened` (the first 500 ms tick that sees a local player's screen in the viewport), `closed` (the screen left the viewport but still exists, as after Back) and `lost` (its object is gone, as after Create's map change, or a newer screen replaced it). The screen is passed only with `opened` and is valid only during that callback. A watcher added while a screen is open hears a synthetic `opened` on the next tick; a watcher that never heard `opened` hears no `closed` or `lost`; at most one event per host per tick; a throwing watcher is logged once and the others still run. `unwatch(token)` raises for a token `game.watch` never issued (an issued one again does nothing); `isOpen(host)` reads the viewport directly, so it can turn true up to one 500 ms tick before watchers hear `opened` (elements attach only at `opened`). Every function refuses before `connect` and off the game thread, and an unknown host raises `nucleus.ui.game.<fn>: unknown game screen <host> (valid: createServer)`.
- The placement host `"createServer"`: text, buttons, panels, lists, rows, images, checkboxes, choices and sliders go on it with `corner` or `absolute` intents (`near` and `region` raise, `elements("createServer")` is empty). Every open gets new widgets in the screen's root canvas (`CanvasPanel_21`), in the game's look by default; on `closed` and `lost` only their handles are freed. Like the menu since 0.12.3, nothing is done inside one of the game's hooks: core registers no hook on the screen's class, and the elements arrive with `opened`, within about a second (one or two ticks) of the screen appearing. The createServer host has no keyboard or gamepad focus navigation yet (the mouse only; windows keep theirs).
- Features `ui.game` and `ui.game.createServer` (`core.has`).

### Changed

- The `unknown host` error lists of `core.ui.place` and `core.ui.elements` now read `valid: createServer, hud, journal, menu, screen`. No other text changes (the "need a host with a cursor (journal, menu, screen)" texts stay as they were, although `createServer` has a cursor too).

## [0.12.3] - 2026-11-17

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: removes the cause of a rare crash on the return to the title menu after a match, with a mod that adds a menu entry (Mod Manager's MANAGE MODS) or menu elements. After a match, the entry now appears a moment after the menu shows (QUIT moves down one row then).

### Fixed

- The menu entry and menu elements are no longer added inside `MainMenu_C:Construct`; this removes the path of a rare crash on the return to the menu after a match (core story 34, Lua only, no pak change). Since 0.7.0 every menu after the first got its entry (and its menu elements) inside the menu's `Construct` post-hook, changing the menu's widget tree while the game was still creating it, right after a world teardown and a garbage collection; rarely (about one return in six or rarer), a property read there returned a freed object and the game crashed (`EXCEPTION_ACCESS_VIOLATION` in UE4SS's `IsA`). Now every menu gets them the way the first menu always did, from the 500 ms poll's `opened`, within about a second (one or two ticks) of the menu appearing, and core no longer registers a hook on `MainMenu_C:Construct` at all: no Lua runs in that hook, so the crash path is gone (one test run can't show a crash this rare is fixed; the fix is that its code no longer runs). On a return from a match the entry appears a moment after the menu shows, and QUIT moves down one row then. The entry's look, position, backing growth and clicks are unchanged; the Journal's Construct hooks are unchanged.

## [0.12.2] - 2026-11-17

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: in a mod's window, the row you are on with the keyboard or a gamepad is now a clearly visible full-row band.

### Changed

- The focused row's highlight is a full-row band (core story 30, Lua only, no pak change). In 0.12.1 the focused row showed the game's selection material `M_NN_CinematicSelection`, whose own fill is near-black, so on a window's dark card it read only as a thin red line under the row. Now the row shows an instance of that material (`MaterialInstanceDynamic`, its parent `M_NN_CinematicSelection`, the game's grain, wear and red selection line kept) with its fill colours `CinematicBaseColor` and `CinematicWearColor` lifted to a dark red band, at full opacity. One instance per mod's Lua state, shared by every row, kept only as a weak handle and made again after a map change or a garbage collection that took it. It is never made inside core's own key and click handling, control dispatch or a Construct hook, so a key or click that comes first while none exists shows 0.12.1's look until the next UI tick (500 ms). The switch is theme data, not an option or a setting: turning the strong look off means editing `focusRowStrong` in core's `lua/pkg/ui/theme.lua` (default `true`; `false` gives 0.12.1's look exactly), with the colours `focusRowColors` and the tint `focusRowTint` beside it. If the instance can't be made, focused rows keep 0.12.1's look and one `WARN` is logged. Focus faces, buttons, unfocused rows and mouse hover are unchanged.

## [0.12.1] - 2026-11-16

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: in a mod's window, the keyboard and gamepad focus can now be seen on every row: the focused row and icon buttons are highlighted.

### Fixed

- The focused row and icon buttons are highlighted (core story 28, Lua only, no pak change). In 0.12.0 focus moved, but on a row whose only focusable is a dimmed or icon-only button (Mod Manager's gear) nothing showed it: the button's focus look (`SetFocusLook`: the hover brush and the hover colours) changes nothing on a dimmed button (hover = normal) or on a game-look icon-only one (no face). Now, while an element holds keyboard focus, the row holding it shows the game's selection material (`M_NN_CinematicSelection`, in the row tint) instead of its own background, at most one row per window; a dimmed button is drawn like its undimmed self (the hover brush and the hover colours) and a game-look icon-only button or checkbox gets the selection material as its face. Both go back to the row's and the element's own style when focus leaves them (focus moves, the window takes it, the element is removed, hidden or disabled, another window covers this one, the window closes), and the UI tick puts them back after a dependent re-styles the focused element or its row. Mouse hover is unchanged (hovering a dimmed button still doesn't light it up; a click focuses it, and while focused it is drawn undimmed); other buttons keep 0.12.0's focus look. A failed widget call logs one `WARN` and focus keeps working; without the game's selection material there is no highlight (`assets.lua`'s one `WARN`).

## [0.12.0] - 2026-11-14

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: in a hosted match, the host's mods can tell which other players run the same mods, and in which version, so they only rely on a player's own machine when it can play along. Players without Nucleus are not affected.

For players: a mod's window on the title screen now sits on one panel in the middle of the screen, just big enough for what it shows; its button bottom-left reads BACK; and the keyboard and a gamepad work in it: the arrow keys or the D-pad move between its buttons and controls (the one you are on is highlighted, and a list scrolls to it), Left and Right change a choice or a slider, Enter or A presses a button, and Escape or B closes the window.

### Added

- Player presence in `core.net` (core story 23, Net-2, CAP-12; README, "Player presence"): `presence(player, modId) -> version | nil, "absent" | nil, "no-world"`, `watchPresence(modId, fn) -> id` with `fn(event, playerId, version, previous)` for `"joined"`, `"changed"` and `"left"` (the id works with `core.net.unwatch`), `compatible(player, modId) -> true | false, "absent" | "incompatible" | "no-world"`, and the pure `versionsCompatible(aVersion, aNetCompat, bVersion, bNetCompat) -> boolean`. `player` is a `PlayerState` or its integer `PlayerId`. Presence, its watches and `compatible` are host-side (also in the menu, where only the local player exists) and raise on a client. The local player's record is this machine's own list.
- The optional `mod.json` field `netCompat`: the oldest version of the same mod this version works with over the network (strict `x.y.z`, not above `version`). Without it the default is `0.<minor>.0` for 0.x and `<major>.0.0` from 1.0. Two machines are compatible for a mod when each version is at least the other's `netCompat`; that is the one rule `compatible` and `versionsCompatible` apply.
- `NucleusPresence` in Nucleus's pak (generated by CoreGen; `build.ps1`'s pack guard requires it): replicated, always relevant, a replicated `CoreVersion` set only through `Nucleus_PresenceSetVersion`, and one reliable server event `Nucleus_SV_Report(Report)` whose Blueprint body checks the report's length before any Lua copies it (over 8,192 characters it calls `Nucleus_PresenceIn("", Len)`, otherwise `Nucleus_PresenceIn(Report, Len)`). On the host Nucleus spawns one per client player controller, owned by that controller; none for the host's own controller, none on a client or in the menu. A player leaving loses its record and its actor.
- What a machine reports: Nucleus itself plus every connected dependent, each with its `mod.json` `id`, `version` and `netCompat`, registered at `connect` and removed when the mod unloads. A modded client sends the list once it holds its own `NucleusPresence` and again 2 s after the list changes.
- The channel ops `net-mod:<id>=<version>[/<netCompat>]` and `net-mod-off:<id>`, and the shared variables `nucleus.net.presence` (the snapshot) and `nucleus.net.presence.gen`.
- Features: `net.presence`, `net.watchPresence`, `net.compatible`, `net.versionsCompatible`.
- Windows on a panel (core story 27, UI-12, CAP-7; README, "UI helpers"): a window's content sits on one card (`WBP_NucleusScreen`: the scrim, then a centred Border `Card` with theme colour (0.012, 0.016, 0.020, 0.92) and padding 24 around a SizeBox `Inner` and the window's `Canvas`), sized to the hug of its elements (each corner stack with its inset, stacks side by side or one above the other plus 16 between them, an absolute element where its anchor puts it) before the window's first frame, again whenever an element on the window is created, removed, shown, hidden, re-texted, re-styled or moved, and on the 500 ms tick when a measured size changed. It is clamped to the viewport less 32 units on each side; larger content logs one `WARN` per window id. Not settable by dependents.
- BACK (core's string `back`, English `BACK`; `close` stays in the strings table): core's button on a `close = true` window, the first element of the card's bottom-left corner (a dependent's bottom-left elements stack after it). Its tag stays `...:#close:<id>` and its close's reason stays `close`, so drivers that find it by tag keep working.
- Keyboard and gamepad focus on windows (core story 27; `lua/pkg/ui/focus.lua`): `WBP_NucleusScreen` overrides `OnPreviewKeyDown` (Slate's navigation direction and Accept / Back action, Escape and the gamepad's B always Back; the preview pass, because a focused Button answers the arrow keys in `OnKeyDown` with Slate's own navigation, so they never bubble to the window) and calls the hookable `Nucleus_OnNav`; a key is left to the focused widget for Accept on a button (its own click) and while a text box (the slider's number box) holds focus; each dependent's Lua state post-hooks it once, by full path, from the UI poll, and answers only for its own window. Focus moves over lines of focusable elements (button, checkbox, choice, slider; enabled, visible): a list's rows (a row's focusables left to right), then the window's own, then BACK. Up / Down move between lines (nearest column, no wrap), Left / Right within a line, or step a focused choice (`onChange` once, the end arrow inert) or slider (`value` +- `step`, a Default slider from `defaultValue`); Enter / A clicks the focused button through its own click path; Escape / B closes the top window (reason `close`) when it was opened with `close = true`. Opening a window focuses its first element (also when the dependent builds the window right after `screen.open`); the focused one shows its hover look (`SetFocusLook` on the button, choice and slider widgets); a focused row is scrolled into view; a focused element that is removed, hidden or disabled hands focus to the nearest in its line, else the next line, else BACK; a mouse click moves the focus too; after a close the window below gets its last-focused element back; the UI tick takes focus back when it left the top window. Choice and slider widgets are focusable now (their arrows and bar are not); the window's root stops Slate's own navigation at its edges.
- The list and row gap `compact` (4 units), for `ui.list.create` and `ui.row.create` only.
- Features: `ui.screen.panel`, `ui.screen.focus`, `ui.gap.compact`.
- `nucleus.modid` (distribution story 13; README, "Versioning"): `normalize(id) -> id | nil, message`, the mod id normalizer of `mod-ids.md` (lowercase, `github.com/<owner>.<mod>` -> `<owner>.<mod>`, `[a-z0-9-]` parts, at most 200 bytes; URLs, other hosts and bare ids refused; never raises; messages don't echo the input). It runs the shared cases `test/unit/fixtures/modid-cases.json`, a byte-identical copy of the workspace's `tools/release/tests/modid-cases.json`, with the same results and messages as the release tools' PowerShell normalizer (`test/unit/modid_test.lua`). Pure, so a dependent can `require` it. Its refusal messages changed from the 0.11.0 module's; `netId` and `isNetId` are unchanged. Bad-input cases `modid-*` in the `bad-input` scenario (written; not yet run in the game).

### Fixed

- The right-end checkbox of a row (story 26's controls window) and Mod Manager's gears were cut at the right (core story 27, measured in the VM: each sat 4 units past its row's right edge, inside the list's clipping). Cause: a fixed-size row child (checkbox, icon-only button, image) is centred in its slot, and Slate centres a child at (allotted - size) / 2 + left - right padding, so a gap carried as left padding alone pushed it half a gap (4 units at `tight`) past its slot's right edge. The gap before such a child is now split 3/4 left, 1/4 right (the same total space; the child sits centred in its slot less the gap, also in a `fill` column), and a list's children keep 4 units clear of the list's right edge (`theme.listInset`). Every row's last child now ends 4 units inside the list's visible area, arranged at its own size.

### Changed

- A window's `corner` and `absolute` intents resolve inside its card's inner area, no longer the full-screen canvas (core story 27; windows made for 0.7.0-0.11.0 that placed elements far from the corners, like Mod Manager 0.1.0's `absolute` x 360, now push the card wide: place them by corner, and size lists from the card).
- A list's default gap is `compact` (4 units; was `tight`, 8); a row's stays `tight`. The list and row unknown-gap message lists `(valid: compact, tight, normal, loose)`; placement intents and panels keep `(valid: tight, normal, loose)` and refuse `compact`.
- BACK replaces CLOSE on windows (same tag, same reason `close`), bottom-left on the card instead of top-right on the screen; Escape and the gamepad's B close the top window.
- Nucleus's id is now `nuclearnightmare-community.nucleus` (was `nucleus`), the namespaced form every released mod takes before the first public release (distribution story 13, `mod-ids.md`). Dependents name it in `dependsOn`; the test dependents `SkelTest` and `SkelPeer` do. The folder, `mods.txt` line, `name` and core's own presence entry (its lowercase name) are unchanged.

### Notes

- Presence (core story 23) is add-only: no existing function, channel op or class changed; `compat.floor` is unchanged. Distribution story 13 changes only `nucleus.modid`'s refusal messages and the id (above).
- Everything a client sends is checked on the host: the player is the actor's owner's `PlayerState` (never anything in the report); at most 32 pairs and 8192 bytes (more rejects the whole report); ids normalized (namespaced, or a legacy bare id), versions strict `x.y.z` with each part 0..999 (a bad pair is dropped, the rest kept; on a duplicate id the first wins); at most 1 report per player per second and 10 per minute. Rejects log at most one line per player per minute. A client whose Nucleus version differs from the host's never reports (one line per world). The host keeps at most 64 client records per world.
- A `mod.json` `version` that isn't strict `x.y.z` keeps that mod out of presence (one line at `connect`); an invalid `netCompat`, or one above `version`, is left out (one line at `connect`).
- Test dependent: `test/SkelTest/mod.json`'s `version` is now `0.1.0`.

## [0.11.0] - not released on its own (ships with 0.12.0)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: in a hosted match, mods on the host can pass a few numbers (a difficulty setting, say) to the same mods on the other players' machines. Players without Nucleus are not affected.

### Added

- `core.net` (core story 22, Net-1, CAP-11): `publish(key, value)`, `read(key, min, max)`, `watch(key, min, max, fn)`, `unwatch(id)`, `role()` (README, "Host replicated state"). A key is `<mod id>.<name>`: the mod's own `mod.json` `id` (normalized; namespaced or a legacy bare id) and a name of `[A-Za-z0-9_]{1,32}`; a value is a 32-bit integer. Only the host publishes (`publish` raises on a client, returns `false, "standalone"` in the menu and `false, "no-world"` before the first world); every machine reads, each read with the reader's own bounds (`nil, "out-of-bounds"`, `"absent"`, `"no-state"` or `"version"`). Caps: 16 keys per mod, 64 in all, 16 publishing mods per world. Values belong to the world they were published in.
- `NucleusNet` in Nucleus's pak (generated by CoreGen; `build.ps1`'s pack guard requires it): Nucleus's first replicated class (always relevant, two replicated strings `State` and `CoreVersion`, set only through `Nucleus_NetSetState` and `Nucleus_NetSetVersion`). Nucleus spawns one per hosted world, with no owner, never on a client or in the menu. `ModActor` stays local.
- The channel op `net-publish:<key>=<value>` and the shared variables `nucleus.net.role`, `.status`, `.snapshot`, `.gen`.
- `nucleus.modid`, the mod id normalizer (`spec-distribution-v0/mod-ids.md`), with the Mod Manager's test cases.
- Features: `net` and `net.publish`, `net.read`, `net.watch`, `net.unwatch`, `net.role`.

### Notes

- Add-only: no existing function, channel op or class changed.
- A client reads the host's values only when both run exactly the same Nucleus version (the replicated `CoreVersion`); otherwise reads say `"version"` and the client logs one line per world. Everything that arrives is checked again on the client (size, numbers, ids, names, caps) before any mod sees it; bad entries are dropped with at most one log line per key per minute.
- Test dependent: `test/SkelTest/mod.json`'s `id` is now `skeltest` (the id its `core.net` keys use).

## [0.10.0] - not released on its own (ships with 0.12.0)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: mods' screens can now have checkboxes, pickers with arrows (one value of a list, or a number) and sliders with a number box you can type into, drawn in the game's own style. A greyed-out control shows a setting you can't change from there.

### Added

- `core.ui.checkbox` (UI-11, core story 26, Mod Manager story 4): `create{ id, checked, onChange, place, enabled, tooltip, size }`, `get`, `set`, `setEnabled`, `setVisible`, `remove`, `isShown`, `setTooltip`. The game's ticked and unticked checkbox textures (loaded by path at runtime, never shipped; Nucleus's `checkbox-on` / `checkbox-off` icons when they can't be loaded), 16 to 64 units (default 28), lit on hover. A real click toggles it and calls `onChange(handle, checked)` once; `set` never calls back.
- `core.ui.choice`: `create{ id, options, selected, onChange, place, enabled, tooltip, widget }`, `get(h) -> index, option`, `set(h, index)`, `setEnabled`, `setVisible`, `remove`, `isShown`, `setTooltip`, and `range{ id, min, max, step, extra }` (at most 64 option strings, `extra` first). 1 to 64 options of 1 to 64 bytes; prev/next arrows step one option without wrapping, the arrow at its end dimmed and inert; the first option shows from the widget's first frame. `onChange(handle, index, option)` once per arrow click. `widget = "game"` (the game's own picker) raises "not available yet"; `"core"` is accepted.
- `core.ui.slider`: `create{ id, min, max, step, value, defaultValue, hint, onChange, place, enabled, tooltip }`, `get(h) -> value | nil`, `set(h, value | nil)`, `setDefault(h, defaultValue[, hint])` (an omitted hint keeps the current one, `nil` clears it), `setEnabled`, `setVisible`, `remove`, `isShown`, `setTooltip`. A slider and a number box synced inside the Blueprint (no Lua per drag frame); Lua hears the end of a drag and the box's commit, parses the text (`.` or `,`), clamps it to `min..max` and rounds it to `min + k * step`; unparsable text restores the last value; an empty box is Default (`nil`: the hint shows, the slider sits at `defaultValue`). `onChange(handle, value)` once per real change, never for `set`, `setDefault` or an unchanged commit. `min < max`, `step > 0`, at most 10,000 steps; the hint at most 64 bytes (the box widens while it shows one). `value` and `defaultValue` are snapped to `min + k * step` on create, `set` and `setDefault`. The bar and handle are copied from the game's Settings menu slider (read live), else the widget's generated copy of that style with one `WARN`.
- `enabled = false` on all three keeps the control visible, dimmed and deaf to input. They go on hosts with a cursor (journal, menu, screen) and in panels, lists and rows (`fill` allowed; a checkbox keeps its size); values and enabled state are re-applied whenever a window or host opens again.
- `WBP_NucleusChoice` and `WBP_NucleusSlider` in Nucleus's pak (generated by CoreGen; `build.ps1`'s pack guard requires them). The checkbox is an icon-only `WBP_NucleusButton`: its click hook routes by element kind.
- Features: the path of every new function (`ui.checkbox.create` ... `ui.slider.setTooltip`, `ui.choice.range`), so `core.has("ui.slider.create")` is true on 0.10.0 and false on 0.9.0.

### Notes

- Add-only: no existing function's behaviour changed. The new functions' error texts follow the usual `nucleus.ui.<fn>: <problem>` form; moving a panel holding a control onto the HUD raises `... holds controls (checkboxes, choices or sliders), which need a host with a cursor ...`.
- Each dependent's Lua state registers the new Blueprint hooks (`Nucleus_OnPrev`, `Nucleus_OnNext`, `Nucleus_OnSliderEnd`, `Nucleus_OnSliderCommit`, and the button click hook for checkboxes) once, from the UI poll, never inside a hook: a control is live for input within about half a second of its creation.
- The slider is not focusable; keyboard edits go through its box. No gamepad pass yet.

## [0.9.0] - not released on its own (ships with 0.12.0)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: mods' settings are kept by Nucleus in each mod's own folder (`Mods/<Mod>/settings.json`), checked every time they're read, and a change reaches the mod while the game runs (the Mod Manager will edit them). A missing settings file means the mod's defaults; a damaged one is ignored with one warning in `UE4SS.log`.

### Added

- The settings service: Nucleus reads each mod's declared settings from its `mod.json` (`settings`: `bool`, `int`, `number`, `enum`, with `default`, `min`, `max`, `step`, `values`, `label`, `help`, `changeable`, `scope`, `source`), keeps their values in `Mods/<Folder>/settings.json` (only values that differ from the defaults; written through `.tmp` and `.bak` so a crash never leaves a half-written file), checks every value against its declaration, and refuses changes outside their window (`menu` outside the title screen; `lobby` always, for now; `restart` saved for the next start; `source` read-only).
- `core.settings`: `get`, `getAll`, `set`, `setFor`, `describe`, `watch`, `unwatch` (README, "Settings service"). `core.has("settings")` is true; `settings` is a listed feature.
- Channel ops `settings-get:<Folder>` and `settings-set:{"mod","key","value"}`, and the shared integer `nucleus.settings.rev` (+1 after every successful write).
- `nucleus.json`, a strict, bounded JSON reader and writer (input 65,536 bytes, depth 16, 4,096 values, strings 1,024 bytes; never runs data as code).

### Notes

- Nothing changes for 0.8.0 callers: every existing call, op, shared variable and test case is as before.

## [0.8.0] - not released on its own (ships with 0.12.0)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: mods' screens can show small icons (a checkbox, a gear, a lock, a warning sign, a restart arrow), cut long names with "…" so they stay in their column, grey out a control, and show a tooltip when you hover over something (the Mod Manager's rows use all of these). The icons are placeholders for now; real art replaces them later.

### Added

- `core.ui.image`: `create{ id, place, image, size, style = { tint }, dimmed, tooltip }`, `set(h, { image, dimmed })`, `setVisible`, `remove`, `isShown`, `setTooltip`. An image shows one of Nucleus's own icons (`{ icon = "gear" | "checkbox-on" | "checkbox-off" | "lock" | "warning" | "restart" }`, white textures in Nucleus's pak, tinted at runtime) or one of five allow-listed game textures (`{ game = <path> }`, loaded by path at runtime, never shipped); anything else raises. `size` is a number or `{ w, h }` (4 to 512 units, default 32); an image without a source is an empty cell (a spacer). Images go on every host and in panels, lists and rows, where they keep their size (in a row, centred; with `fill`, centred in their column). A texture that can't be loaded: one `WARN`, the image keeps its size and shows Nucleus's icon for the same meaning (or nothing).
- A text's `style.overflow = "ellipsis" | "clip"`: the text is cut to its box, with `…` for `ellipsis` (where the box is narrower than the text: a row cell with `fill`, a fixed-size parent).
- Buttons take `icon`, `iconSize` (default 24), `dimmed` and `tooltip`. With no label the button is only its icon and its box is exactly `iconSize`; with a label the icon sits left of it. `dimmed` draws the label and icon at the game's disabled colour; hover doesn't brighten it and it still clicks.
- Tooltips: `tooltip` on `button.create` and `image.create`, and `setTooltip(h, tooltip | nil)` on text, buttons and images. A string or a per-language table (`en` required, at most 16 languages, 1 to 512 bytes, plain text), in the engine's tooltip look, on hosts with a cursor only (journal, menu, screen). A text's tag stays in its root `ToolTipText` and never shows on hover.
- `core.has("ui.overflow")`, `core.has("ui.button.icon")` and the path of every new function (`ui.image.create`, `ui.image.set`, `ui.image.setVisible`, `ui.image.remove`, `ui.image.isShown`, `ui.image.setTooltip`, `ui.text.setTooltip`, `ui.button.setTooltip`) are true; `ui.image` is a listed feature.
- Blueprint `WBP_NucleusImage`, Nucleus's icons `Icons/T_Gear`, `T_CheckboxOn`, `T_CheckboxOff`, `T_Lock`, `T_Warning`, `T_Restart` (placeholders drawn by `art/icons/draw.ps1`; `art/icons/README.md` says how real art replaces them), and the button's icon (`SetIcon`, `ClearIcon`, `SetContentColors`).

### Changed

- `unknown style key` now lists `background, font, look, overflow, padding`, and `button.create`'s unknown-key error lists its new keys. Nothing else changes for 0.7.0 callers: a button without an icon, a text without `overflow` and elements without tooltips make the same calls and look the same.

### Notes

- A disabled button (`enabled = false`) shows its tooltip too (seen in the VM).

## [0.7.0] - not released on its own (ships with 0.12.0)

Game: Nuclear Nightmare V8.2.3 (build 26601774). UE4SS: v3.0.1-1181-g83330635.

For players: mods can add a button to the title screen's own menu, between OPTIONS and QUIT, that looks like the game's buttons, and open full-screen windows over the menu with scrolling lists in the game's look (the Mod Manager uses this).

### Added

- `core.ui.menu`, the title-screen menu as a host (`host = "menu"`, corner or absolute): `isOpen()`, `watch(fn)` with the events `opened`, `hidden`, `shown` and `lost`, and `unwatch(token)`. While the menu is hidden (Create Server, Server List, another page) its elements are collapsed.
- `core.ui.menu.entry{ id, label, onClick, style }` and `removeEntry(handle)`: one of the game's own buttons in the menu's column, directly above QUIT, styled like OPTIONS (`"options"`, the default) or like the column's first button (`"primary"`), with optional `textColor`, `hoverColor`, `fontSize` (16 to 28), `bold` and `italic`. One per mod; several mods' entries stack above QUIT in the order they attach, and the column's backing grows to fit. The label is a per-language table (`en` required, upper case); the game's language picks the string (tags match in any case).
- `core.ui.screen`: full-screen windows over the menu that form a stack (`open{ id, close }`, `close`, `isOpen`, `top`, `watch`, `unwatch`). Only the top window takes input and keyboard focus; closing a window closes the ones above it and gives focus back to the next window down or the menu. A Close button (`CLOSE`, in the game's language) by default. Elements go on a window with `place = { screen = <window>, corner | absolute }`.
- `core.ui.list` (a scrolling list of a fixed size; children with `place = { list = h }`, at most 256) and `core.ui.row` (a horizontal row in a list, a panel or on a host; children with `place = { row = h, fill = <weight> }`, at most 16; equal weights line up as columns).
- The game's look: `style.look = "game" | "plain"` (the game's look is the default on the menu and windows), and a text's `style.font = "title" | "heading" | "body" | "small"`. The game's fonts and materials are used by path at runtime; nothing of the game's is shipped. If one can't be loaded the element keeps the plain look (one `WARN`).
- Lists, rows and buttons on the menu and on windows (hosts with a cursor). `panel.setStyle`, `setVisible`, `remove`, `isShown`, `order`, `setOrder` and `move` also take a list or a row.
- `core.has("ui.look")` is true; `ui.menu`, `ui.screen`, `ui.list` and `ui.row` are listed features.
- Blueprint widgets `WBP_NucleusList`, `WBP_NucleusRow` and `WBP_NucleusScreen`, and setters on the text, panel and button widgets that take a font or material object.

### Changed

- Error texts that list the hosts now read `valid: hud, journal, menu, screen`, and a button on the HUD raises `buttons need a host with a cursor (journal, menu, screen); ...`. `unknown style key` now lists `background, font, look, padding`, and the valid keys of an intent include `fill, list, row, screen`.
- `WBP_NucleusButton`'s root is now a SizeBox (for the game look's minimum height); its functions are unchanged.

## [0.6.0] - 2026-11-11

Soft release to a few testers, not released publicly. Game: Nuclear Nightmare V8.2.1 (build 26512322). UE4SS: v3.0.1-1181-g83330635.

For players: mods that put buttons or text on the map (the Journal) can now place them on the binder itself, on a page, under the map square or beside the match, task and ammo panels, instead of in the corners of the screen around it.

### Added

- Named Journal regions for `core.ui.place`: `cover`, `binder`, `page-left`, `page-right`, `map`, `map-header`, `match`, `tasks` and `ammo`. A journal intent can put an element in a corner of a region (`{ host = "journal", corner = ..., region = ..., inset = ... }`) or next to one (`{ host = "journal", near = <region>, side, align, gap }`). `inset` takes the gap names (`tight`, `normal`, `loose`) and defaults to `gap`; the first element of a region corner sits `inset` from both edges and each later one stacks `gap` after it.
- The cover, the two pages and the binder are exact: they follow the binder's own anchors, so they hold at any resolution and before the map is drawn. The map square is computed from the binder's own layout before the map is drawn, at any aspect ratio (the map shrinks just below 16:9 and the region with it), and checked once against the drawn map; if the game's layout changes so it can't be computed, it is measured instead, with one `WARN`. The header bar and the match, task and ammo panels are measured once the map is drawn; an element placed by one of them stays hidden until then (at most about 2 s after the map opens) and follows the panel when it moves.
- Journal elements appear with the Journal: they are attached while the game builds it, before its first frame, instead of up to about 1.5 s after it opens. Elements on the cover, the pages, the binder and the map square are drawn in the Journal's first frame. The `opened` event of `core.ui.journal.watch` still comes when core sees the open Journal, as before.
- `core.ui.elements(host)`: `elements("journal")` lists the nine regions; `elements()` and `elements("hud")` return the HUD's elements as before.
- `core.has("ui.journal.regions")` is true.
- The Blueprint helper `Nucleus_RectIn(Canvas, Widget, Frac)` on Nucleus's ModActor: a point of a widget's rectangle in a canvas's local units.
- A region whose widget is missing or has changed after a game patch logs one `WARN` naming it, and its elements stay hidden; nothing raises.

### Changed

- A plain journal `corner` (no `region`) is now a corner of `cover`, the dark binder cover, instead of a corner of the screen outside the binder. Mods that used a journal corner need no change; their elements move onto the binder. Keep wide elements out of `cover`'s bottom corners: the strip under the pages holds the player's perks.
- A journal `near` names a region: `{ host = "journal", near = "crosshair" }` now raises `unknown near region 'crosshair' (valid: ...)` instead of `near is not available on host 'journal'`, and `elements(1)` raises `unknown host 1 (valid: hud, journal)` instead of `expected 0 arguments, got 1`. HUD placement is unchanged.

## [0.5.0] - 2026-11-09

Built for the soft release but never handed out: 0.6.0 replaced it before any files were sent. Not released publicly. Game: Nuclear Nightmare V8.2.1 (build 26512322). UE4SS: v3.0.1-1181-g83330635.

For players: nothing changes on the game's own maps. On a custom map built with Nucleus's map markers, Nucleus now does the setup the map needs on its own: the lobby countdown, the start positions, the game's real objects and enemies, the Journal's tasks and map, and day and night. A custom map is a pak and a `mod.json`, with no Lua of its own.

### Added

- The map service. A level that places Nucleus's Start marker gets the game's start setup on its own: the start service before the game state begins, the ten player-start lists filled from the level's PlayerStarts, and every player teleported to the map's ground starts when the lobby countdown ends. Stock maps are untouched.
- Twelve map markers for map authors, `BP_Marker_<Kind>` under `/Game/Mods/Nucleus/Map/` in Nucleus's pak: Start, Item, Intel, Computer, Generator, Lever, EnemySpawner, EnemyWaypoint, Landing, Map, Location and Sky, plus the Item marker's list `E_MarkerItem` (Painkillers, Flashlight). On the host Nucleus spawns the game's real class at each marker and wires them together: items, intel areas and intel, the nuke computer and its landing, the generator and its equipment, the lever, the game's own enemy spawner and the enemy waypoints. Clients get them by replication. A map's pak only refers to the markers and never carries them.
- Each marker carries 8 static and 2 skeletal editor-only preview slots and an editor icon, for the authoring kit's previews. They are stripped from the cooked pak.
- Intel tasks: on the host each intel area's task list is filled from its Intel markers (`TaskText`, or a text derived from the id), so the Journal lists every area and its tasks on every machine and ticks them through the game's own pickup flow. The imposter's task rows are kept in step with everyone else's.
- Fixes for what the game doesn't replicate on a custom map: each client sets the intel areas' Area Name from its own level, and every machine plays the lobby cabin's sound.
- The Journal map on custom maps: the map's own picture and world rectangle from the Map marker, pre-zoomed to it, the game's icons centred on their spots, and clickable area flags from Location markers, on every machine.
- Real day and night on custom maps: the host spawns the game's sky at the Sky marker at its `StartHour` (never a second one if the level has its own sky), so the Journal clock works.
- Natives `Nucleus_SetObjectives`, `Nucleus_DescribeObjectives` and `Nucleus_SetTraitorTaskState` in Nucleus's own DLL: they replace the separate `MapObjectives` C++ mod. They run on the game thread only, refuse a client or standalone world, and prove the task manager is a live object before touching it.
- The map setup signal for dependents, the shared variable `nucleus.map.setup`: `none`, `pending <world>`, `done <world>` or `failed <n> <world>`, on every machine. A dependent learns that the setup on its machine finished, and whether it succeeded, without reading core's internals. `nucleus.map` reports whether the map service itself started, and `core.has("map.setup")` is true.
- Feature checks for optional features: `core.has(name)` and `core.features()`, generated from the API that `connect`'s `onReady` receives, and the `READY` log line lists the same names (`floor=` and `features=`).
- Every bad marker value (an unknown item, a bad area name or id, a missing landing, a bad picture path or rectangle, and so on) is one `FAIL` line in the log and that marker is skipped; the game keeps running. Ids that arrive from the host on a client are used only as length-checked lookup keys.
- `LICENSE` (MIT) and this changelog.

### Changed

- Dependents declare a minimum version, `"dependsOn": [{ "id": "nucleus", "version": ">=0.5.0" }]` and `connect{ need = ">=0.5.0" }`; any newer Nucleus satisfies it. Older `^0.2.0` and `^0.3.0` strings (and a bare `"0.3.0"`) are read as `>=` and keep loading, so clock and markers need no re-release. Any other form is refused at once with one log line; `connect` returns `false, message` and never raises. The refusal message names the side that is too old: `Update Nucleus.` or, below core's floor (`mod.json` `compat.floor`, 0.1.0), `Update <mod>.`
- Core only ever adds public API; a replaced API keeps working and logs one `DEPRECATED` line per dependent per session.
- Nucleus's pak now holds `/Game/Mods/Nucleus/Map/` as well. The name Nucleus is final: released maps name these paths, so it can't change.
- The markers' layout is frozen: settings and `E_MarkerItem` values are only ever appended, never renamed, removed or reordered (cooked levels store a marker's values by position).

### Fixed

- `alive()` in core's map code no longer hands values that aren't UObjects (a missing member's placeholder, a struct, an array, an out-array entry) to the game's validity check, which read them as objects and could crash the game. They now count as not alive, with no call into the game.
- `core.ui.debug.overlaps` no longer reads `GetAllWidgetsOfClass`'s out array, whose entries point into freed memory in the pinned UE4SS; it walks the viewport's widgets instead.

### Known limits

- The map service is verified in solo matches on the demo map. A two-player match on a custom map with this version is not verified yet (map service story 11); more than two players and enemies other than the Psycho are not verified at all.
- A custom map can't be chosen from the game's menu or lobby yet.
- On a client the helicopter and its waypoint fly to the world origin (the game doesn't replicate their target).
- Late joiners and respawned players appear in the cabin, high above the map.
- By day the game's enemy spawner places no enemy on Easy, on stock maps too; enemies come at night.

## [0.4.0] - Not released

Skipped: the versioning planned as 0.4.0 (core story 18) ships in 0.5.0.

## [0.3.0] - 2026-10-27

Not released publicly. Game: Nuclear Nightmare V8.1.5 (build 26357084). UE4SS: v3.0.1-1181-g83330635.

### Added

- `core.ui.journal`: the Journal's map page as a host for UI elements (`host = "journal"`), with `watch`, `unwatch`, `isOpen` and `find`.
- `core.ui.panel`: panels that hold other elements (`place = { panel = ... }`), vertical or horizontal, with `order`, `setOrder` and `move` for reordering.
- `core.ui.button`: buttons with click callbacks (`onClick`), on hosts with a cursor (the Journal).

### Changed

- The native part carries the version too; core refuses to start when `main.dll` and the Lua differ.
- Dependents need `need = "0.3.0"` (and `dependsOn` `^0.3.0`); a dependent asking for 0.2.0 is refused with one log line.

## [0.2.0] - 2026-10-24

Not released publicly.

### Added

- `core.ui`: HUD UI helpers (`hud`, `text`, `place`, `debug.overlaps`) that re-attach elements whenever the game rebuilds the HUD.
- `Nucleus_ClockMicros` and `core.clock.micros()`: a monotonic microsecond clock usable from any thread.

### Changed

- Dependents need `need = "0.2.0"`.

## [0.1.0] - 2026-10-23

Not released publicly.

### Added

- The core: a C++ DLL with weak object handles (`Nucleus_Ref`, `Nucleus_Deref`, `Nucleus_RefFree`), a LogicMods Blueprint pak with the `Nucleus_Call` channel, and Lua with the dependent bootstrap, `connect` and logging.

[0.6.0]: https://github.com/NuclearNightmare-Community/nucleus/releases/tag/v0.6.0
[0.5.0]: https://github.com/NuclearNightmare-Community/nucleus/releases/tag/v0.5.0
