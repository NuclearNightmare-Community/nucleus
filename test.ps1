<#
.SYNOPSIS
  Runs Nucleus's unit tests, no game needed: every test/unit/*_test.lua (core's pure modules and its UI, map, net,
  settings and restart code against stubbed UE4SS and game objects) and every test/unit/*_test.ps1 (build.ps1's package refusal, run.ps1's run
  guard), and (core story 57) native/test/evac.tests.ps1 over the evac geometry's console test build and (core story 58) native/test/padglyph.tests.ps1 over the pad glyph code's and (core story 63) native/test/weakserial.tests.ps1 over the weak pointers' decision logic's and (core story 67) native/test/listdir.tests.ps1 over the Saved folder listing's pure helpers and (V8.3.6 story 14) native/test/minimap.tests.ps1 over the minimap lookup scan and row checks. The other C++ tests, the Blueprint cook and the in-game scenarios are not unit tests (README.md).
  (API docs story 2) test/unit/api_docs_test.ps1 runs the workspace's tools/api-docs/check.ps1 over api.json and types/generate.ps1 -Check (skips under NN_CI=1 without the LuaLS zip).
  Lua: the first of lua, lua5.4, lua54, lua5.3, texlua (MiKTeX's texlua.exe is Lua 5.3) found on PATH; -Lua picks one.
.EXAMPLE
  ./test.ps1
  ./test.ps1 -Only lua
#>
param([string] $Lua, [ValidateSet('all', 'lua', 'ps')] [string] $Only = 'all')
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
if (-not $Lua) { $Lua = @('lua', 'lua5.4', 'lua54', 'lua5.3', 'texlua') | Where-Object { Get-Command $_ -ErrorAction SilentlyContinue } | Select-Object -First 1 }
$failed = @()
Push-Location $here
try {
    if ($Only -in 'all', 'lua') {
        if (-not $Lua) { Write-Host 'FAIL: no Lua 5.3/5.4 interpreter on PATH (lua, texlua, ...); pass -Lua'; $failed += 'lua' }
        else {
            foreach ($t in Get-ChildItem -LiteralPath 'test/unit' -Filter '*_test.lua' | Sort-Object Name) {
                # stderr is kept (a crash's message and traceback); only texlua's MiKTeX update reminder is dropped.
                $out = & $Lua "test/unit/$($t.Name)" 2>&1 | ForEach-Object { "$_" } | Where-Object { $_ -notmatch '^texlua: .*MiKTeX' }
                $code = $LASTEXITCODE
                $out | ForEach-Object { Write-Host $_ }
                if ($code -ne 0) { $failed += $t.BaseName }
            }
        }
    }
    if ($Only -in 'all', 'ps') {
        foreach ($t in Get-ChildItem -LiteralPath 'test/unit' -Filter '*_test.ps1' | Sort-Object Name) {
            & pwsh -NoProfile -NonInteractive -File "test/unit/$($t.Name)"
            if ($LASTEXITCODE -ne 0) { $failed += $t.BaseName }
        }
        # Core story 57: the evac geometry through its console test build (build.ps1's native step makes it; skips
        # under NN_CI=1 and, with one visible SKIP line, when the exe isn't built).
        & pwsh -NoProfile -NonInteractive -File 'native/test/evac.tests.ps1'
        if ($LASTEXITCODE -ne 0) { $failed += 'evac.tests' }
        # Core story 58: the pad glyph key and family mapping and the absolute-path take, through its console test build
        # (skips like evac.tests.ps1).
        & pwsh -NoProfile -NonInteractive -File 'native/test/padglyph.tests.ps1'
        if ($LASTEXITCODE -ne 0) { $failed += 'padglyph.tests' }
        # Core story 63: the weak pointers' decision logic (serial acquisition, UE 5.6's liveness flags, resolution),
        # through its console test build (skips like evac.tests.ps1).
        & pwsh -NoProfile -NonInteractive -File 'native/test/weakserial.tests.ps1'
        if ($LASTEXITCODE -ne 0) { $failed += 'weakserial.tests' }
        # Core story 67: the Saved folder listing's name rule, kinds, Saved derivation and 64-entry cap, through its console test
        # build (skips like evac.tests.ps1).
        & pwsh -NoProfile -NonInteractive -File 'native/test/listdir.tests.ps1'
        if ($LASTEXITCODE -ne 0) { $failed += 'listdir.tests' }
        # Game update V8.3.6 story 14: the minimap lookup's signature scan (over a game exe under game-instances/, and copies with
        # one byte changed) and the minimap row's registration checks, through its console test build (skips like evac.tests.ps1).
        & pwsh -NoProfile -NonInteractive -File 'native/test/minimap.tests.ps1'
        if ($LASTEXITCODE -ne 0) { $failed += 'minimap.tests' }
    }
} finally { Pop-Location }
if ($failed) { Write-Host "Unit tests failed: $($failed -join ', ')"; exit 1 }
Write-Host 'All unit tests passed.'
