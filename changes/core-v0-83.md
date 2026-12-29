### Changed

- Every `core.ui` function refuses more arguments than it documents, with one error naming the function and the count; before, most ignored them. An explicit `nil` counts. For mod authors: a call that passed too much used to work and now raises. Look for a last argument that returns two values (`text.set(h, s:gsub(a, b))`: put it in parentheses), a parameter passed on as `nil`, and a `core.ui` function handed over as a callback that gets more arguments. The API reference and `types/nucleus.d.lua` mark the functions that exist for tests and diagnostics `Unsupported:`.
  For players: nothing changes.
