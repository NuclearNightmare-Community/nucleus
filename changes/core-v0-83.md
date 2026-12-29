### Changed

- Every `core.ui` function refuses more arguments than it documents, with one error naming the function and the count; before, most ignored them. An explicit `nil` counts. The API reference and `types/nucleus.d.lua` mark the functions that exist for tests and diagnostics `Unsupported:`.
  For players: nothing changes.
