### Fixed

- The checks on GitHub pass again: the generated `types/nucleus.d.lua` returns its module stubs, the pair scenarios' key job reads its values with `$using:`, and `settings_test` runs on a case-sensitive file system.
- Unused locals and dead assignments are gone; no behaviour change.
