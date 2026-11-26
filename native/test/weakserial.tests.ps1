<#
.SYNOPSIS
  Tests the weak pointers' decision logic (core story 63: native/src/weakserial.hpp, what Nucleus_Ref, the evac and the
  function interception use to get an object's serial number and to tell a live object) through its console test
  build, without the game.
.DESCRIPTION
  Drives build/native-out/test/<name>WeakSerialTest.exe (build.ps1's native step makes it; test.ps1 runs this file).
  The story's matrix rows that live in the decision logic:
    existing        a serial already in the slot: used, no engine call
    allocated       serial 0: one engine call, then the slot read again
    still_zero      the engine call ran, the serial is still 0
    slot_changed    the slot no longer holds the target (before or after the engine call)
    fault           an SEH fault reading the slot or in the engine call
    engine_missing  the engine path is unavailable: no second read
  and UE 5.6's flags: RefCounted (bit 29) alone is live; Garbage (21) and Unreachable (28) are dead; and how a weak
  pointer resolves (serial 0, no slot, reused slot, empty slot, dead object, live object).
  Prints ok:/FAIL: lines and exits 1 on any failure. Under NN_CI=1, or when the exe isn't built, it skips with one SKIP line.
.EXAMPLE
  pwsh -NoProfile -File native/test/weakserial.tests.ps1
#>
param([string] $TestExe)
$ErrorActionPreference = 'Stop'
if ($env:NN_CI -eq '1') { Write-Host 'SKIP: weakserial.tests.ps1 needs the native build (NN_CI=1)'; exit 0 }
$repo = Split-Path (Split-Path $PSScriptRoot)
$name = (Get-Content (Join-Path $repo 'mod.json') -Raw | ConvertFrom-Json).name
if (-not $TestExe) {
    $TestExe = Join-Path $repo "build\native-out\test\$($name)WeakSerialTest.exe"
    if (-not (Test-Path -LiteralPath $TestExe)) { Write-Host "SKIP: weak serial tests ($($name)WeakSerialTest.exe not built; run build.ps1 -Steps native)"; exit 0 }
}
if (-not (Test-Path -LiteralPath $TestExe)) { Write-Host "FAIL: $TestExe not found"; exit 1 }
$TestExe = (Resolve-Path -LiteralPath $TestExe).Path

$script:passed = 0; $script:failed = 0
function Ok([bool] $cond, [string] $label, $detail) {
    if ($cond) { $script:passed++; Write-Host "ok:   $label" } else { $script:failed++; Write-Host "FAIL: $label$(if ($null -ne $detail) { " -- $detail" })" }
}
function Ws([string[]] $a) {
    $l = @(& $TestExe @a 2>&1 | ForEach-Object { "$_" })
    $script:code = $LASTEXITCODE
    return ($l -join ' | ')
}
function Is([string] $label, [string[]] $argv, [string] $want) {
    $out = Ws $argv
    Ok ($script:code -eq 0 -and $out -ceq $want) $label "got '$out' (exit $script:code), want '$want'"
}

# acquire_serial: <status> serial=<n> reads=<n> allocs=<n> fault=0x<code>
Is 'existing: serial 17 in the slot -> used as is, no engine call' @('acquire', 'live:17') 'existing serial=17 reads=1 allocs=0 fault=0x00000000'
Is 'existing: a negative serial is still a serial' @('acquire', 'live:-5') 'existing serial=-5 reads=1 allocs=0 fault=0x00000000'
Is 'first handle: serial 0 -> the engine allocates 4242, read back' @('acquire', 'live:0', 'ok', 'live:4242') 'allocated serial=4242 reads=2 allocs=1 fault=0x00000000'
Is 'still zero: the engine call ran, the serial is still 0' @('acquire', 'live:0', 'ok', 'live:0') 'still_zero serial=0 reads=2 allocs=1 fault=0x00000000'
Is 'slot changed before: the slot no longer holds the target -> no engine call' @('acquire', 'gone') 'slot_changed serial=0 reads=1 allocs=0 fault=0x00000000'
Is 'slot changed after: the engine call ran, then the slot holds another object' @('acquire', 'live:0', 'ok', 'gone') 'slot_changed serial=0 reads=2 allocs=1 fault=0x00000000'
Is 'fault: reading the slot faults -> no engine call' @('acquire', 'fault') 'fault serial=0 reads=1 allocs=0 fault=0xC0000005'
Is 'fault: the engine call faults -> no second read' @('acquire', 'live:0', 'fault') 'fault serial=0 reads=1 allocs=1 fault=0xC0000005'
Is 'fault: the second read faults' @('acquire', 'live:0', 'ok', 'fault') 'fault serial=0 reads=2 allocs=1 fault=0xC0000005'
Is 'engine missing: no engine path -> no second read' @('acquire', 'live:0', 'missing') 'engine_missing serial=0 reads=1 allocs=1 fault=0x00000000'

# slot_live: UE 5.6's EInternalObjectFlags
Is 'live: no flags' @('live', '0') 'live'
Is 'live: RefCounted (bit 29) alone is live (UE4SS reads it as PendingKill)' @('live', '0x20000000') 'live'
Is 'live: RootSet (bit 30) and RefCounted' @('live', '0x60000000') 'live'
Is 'live: Native, Async, cluster bits, PendingConstruction (31)' @('live', '0x87800000') 'live'
Is 'live: reachability bits 14-16' @('live', '0x0001C000') 'live'
Is 'dead: Garbage (bit 21)' @('live', '0x00200000') 'dead'
Is 'dead: Unreachable (bit 28)' @('live', '0x10000000') 'dead'
Is 'dead: Garbage and RefCounted' @('live', '0x20200000') 'dead'
Is 'dead: Unreachable and RefCounted' @('live', '0x30000000') 'dead'
Is 'dead: every bit' @('live', '0xFFFFFFFF') 'dead'

# resolve: <index> <serial> <slot serial | none> <object yes|no> <flags>
Is 'resolve: a live object with the same serial' @('resolve', '100', '7', '7', 'yes', '0') 'object'
Is 'resolve: RefCounted alone still resolves' @('resolve', '100', '7', '7', 'yes', '0x20000000') 'object'
Is 'resolve: Garbage (a destroyed actor before GC) -> nil' @('resolve', '100', '7', '7', 'yes', '0x00200000') 'dead'
Is 'resolve: Unreachable -> nil' @('resolve', '100', '7', '7', 'yes', '0x10000000') 'dead'
Is 'resolve: slot reused (another serial) -> nil' @('resolve', '100', '7', '8', 'yes', '0') 'reused'
Is 'resolve: slot freed (serial 0 now) -> nil' @('resolve', '100', '7', '0', 'no', '0') 'reused'
Is 'resolve: same serial, no object -> nil' @('resolve', '100', '7', '7', 'no', '0') 'empty'
Is 'resolve: index past the array -> nil' @('resolve', '9999999', '7', 'none', 'no', '0') 'no_slot'
Is 'resolve: serial 0 -> nil without reading' @('resolve', '100', '0', '0', 'yes', '0') 'null_handle'
Is 'resolve: negative index -> nil' @('resolve', '-1', '7', 'none', 'no', '0') 'null_handle'

# the exe refuses what it can't read, and a script the logic outruns
$out = Ws @('acquire', 'live:0')
Ok ($script:code -eq 2 -and $out.StartsWith('usage:')) 'usage: serial 0 without an alloc entry (the logic calls the engine)' $out
$out = Ws @('acquire', 'live:0', 'ok')
Ok ($script:code -eq 2 -and $out.StartsWith('usage:')) 'usage: the logic reads again after the engine call' $out
$out = Ws @('acquire', 'maybe')
Ok ($script:code -eq 2 -and $out.StartsWith('usage:')) 'usage: an unknown read' $out
$out = Ws @('live', 'x')
Ok ($script:code -eq 2 -and $out.StartsWith('usage:')) 'usage: flags that are not a number' $out

Write-Host "weak serial tests: $($script:passed) passed, $($script:failed) failed"
if ($script:failed) { exit 1 }
