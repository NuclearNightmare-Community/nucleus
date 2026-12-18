<#
.SYNOPSIS
  Tests the evac's pure geometry (core story 57: native/src/evac/geom.hpp, what core's HeliEventALL and ReceiveBeginPlay
  callbacks compute) through its console test build, without the game.
.DESCRIPTION
  Drives build/native-out/test/<name>EvacTest.exe (build.ps1's native step makes it; test.ps1 runs this file).
  The story's matrix rows that live only inside the callbacks:
    PLAYER_AT_PAD  the spawn point 0 and 0.5 uu horizontally from the Landing, and straight above it at a big Z: the
                   direction falls back to (1, 0, 0); 1 uu and more use the real direction.
    the normal case  demo-evac's numbers (Landing (-1000, 56000, 0), spawn (6380, 0, 25100)): start (-346.7, 51042.9, 25000).
    NO_MATCH       a radio 100.1 uu from the only computer: no match; exactly 100 uu: a match; the nearer of two wins (and
                   the first of two at equal distance); the Z component counts in the distance.
  Prints ok:/FAIL: lines and exits 1 on any failure. Under NN_CI=1, or when the exe isn't built, it skips with one SKIP line.
.EXAMPLE
  pwsh -NoProfile -File native/test/evac.tests.ps1
#>
param([string] $TestExe)
$ErrorActionPreference = 'Stop'
if ($env:NN_CI -eq '1') { Write-Host 'SKIP: evac.tests.ps1 needs the native build (NN_CI=1)'; exit 0 }
$repo = Split-Path (Split-Path $PSScriptRoot)
$name = (Get-Content (Join-Path $repo 'mod.json') -Raw | ConvertFrom-Json).name
# test.ps1 runs this without a native build too: the built exe missing is a visible SKIP, not a failure. An exe named
# with -TestExe must exist.
if (-not $TestExe) {
    $TestExe = Join-Path $repo "build\native-out\test\$($name)EvacTest.exe"
    if (-not (Test-Path -LiteralPath $TestExe)) { Write-Host "SKIP: evac tests ($($name)EvacTest.exe not built; run build.ps1 -Steps native)"; exit 0 }
}
if (-not (Test-Path -LiteralPath $TestExe)) { Write-Host "FAIL: $TestExe not found"; exit 1 }
$TestExe = (Resolve-Path -LiteralPath $TestExe).Path

$script:passed = 0; $script:failed = 0
function Ok([bool] $cond, [string] $label, $detail) {
    if ($cond) { $script:passed++; Write-Host "ok:   $label" } else { $script:failed++; Write-Host "FAIL: $label$(if ($null -ne $detail) { " -- $detail" })" }
}
function Evac([string[]] $a) {
    $l = @(& $TestExe @a 2>&1 | ForEach-Object { "$_" })
    $script:code = $LASTEXITCODE
    return ($l -join ' | ')
}
$inv = [Globalization.CultureInfo]::InvariantCulture
function N([double] $v) { $v.ToString('R', $inv) }
# The start for Landing L and spawn F must be want (each component within 0.05 uu).
function Start-Is([string] $label, [double[]] $L, [double[]] $F, [double[]] $want) {
    $out = Evac (@('start') + @($L + $F | ForEach-Object { N $_ }))
    $good = $script:code -eq 0 -and $out -match '^start (-?[\d.]+) (-?[\d.]+) (-?[\d.]+)$'
    if ($good) {
        $got = [double[]]@([double]::Parse($Matches[1], $inv), [double]::Parse($Matches[2], $inv), [double]::Parse($Matches[3], $inv))
        foreach ($i in 0..2) { if ([math]::Abs($got[$i] - $want[$i]) -gt 0.05) { $good = $false } }
    }
    Ok $good $label "got '$out', want start $($want -join ' ')"
}
# The start with the Landing's own height and distance (uu; map service story 26). Output 'badstart' when out of range.
function Start-With([string] $label, [double[]] $L, [double[]] $F, [double] $up, [double] $back, [string] $want) {
    $out = Evac (@('start') + @($L + $F + @($up, $back) | ForEach-Object { N $_ }))
    $good = $script:code -eq 0 -and (($out -ceq $want) -or (($out -match '^start ') -and ($want -match '^start ') -and (Near $out $want)))
    Ok $good $label "got '$out', want '$want'"
}
function Near([string] $a, [string] $b) {
    $x = $a.Split(' ')[1..3] | ForEach-Object { [double]::Parse($_, $inv) }
    $y = $b.Split(' ')[1..3] | ForEach-Object { [double]::Parse($_, $inv) }
    foreach ($i in 0..2) { if ([math]::Abs($x[$i] - $y[$i]) -gt 0.05) { return $false } }
    return $true
}
# The radio at A against the computers: want 'nomatch' or 'match <n>'.
function Match-Is([string] $label, [double[]] $Radio, [double[][]] $computers, [string] $want) {
    $argv = @('match') + @($Radio | ForEach-Object { N $_ })
    foreach ($c in $computers) { $argv += @($c | ForEach-Object { N $_ }) }
    $out = Evac $argv
    $good = $script:code -eq 0 -and ($out -ceq $want -or $out.StartsWith("$want "))
    Ok $good $label "got '$out', want '$want'"
}

# PLAYER_AT_PAD: no horizontal direction under 1 uu, so (1, 0, 0)
Start-Is 'player at pad: the spawn exactly at the Landing -> +X' @(-1000, 56000, 0) @(-1000, 56000, 0) @(4000, 56000, 25000)
Start-Is 'player at pad: 0.5 uu off horizontally -> +X' @(-1000, 56000, 0) @(-1000.3, 56000.4, 0) @(4000, 56000, 25000)
Start-Is 'player at pad: straight above the Landing at Z 25100 -> +X, 250 m over the Landing' @(1500, -200, 50) @(1500, -200, 25100) @(6500, -200, 25050)
Start-Is 'player at pad: 0.999 uu off -> still +X' @(0, 0, 0) @(0, -0.999, 9000) @(5000, 0, 25000)
Start-Is 'player near pad: 1 uu off -> its own direction (-Y)' @(0, 0, 0) @(0, -1, 9000) @(0, -5000, 25000)
# The normal case: demo-evac's VM run (core's OK EVAC heli line)
Start-Is 'demo-evac: Landing (-1000,56000,0), spawn (6380,0,25100) -> (-346.7,51042.9,25000)' @(-1000, 56000, 0) @(6380, 0, 25100) @(-346.7, 51042.9, 25000)
Start-Is 'the start: 5000 uu toward the spawn on a diagonal, the spawn Z ignored' @(100, 100, 300) @(3100, 4100, -700) @(3100, 4100, 25300)
# Story 26: the Landing's StartHeight and StartDistance (60 m and 40 m = 6000 and 4000 uu; the stock 25000 and 5000)
Start-With 'story 26: 60 m up, 40 m out (the demo-evac spawn)' @(-1000, 56000, 0) @(6380, 0, 25100) 6000 4000 'start -477.4 52034.3 6000'
Start-With 'story 26: the stock values given explicitly equal the default start' @(-1000, 56000, 0) @(6380, 0, 25100) 25000 5000 'start -346.7 51042.9 25000'
Start-With 'story 26: 0 distance starts straight above the Landing' @(100, 200, 50) @(9000, 200, 100) 1000 0 'start 100 200 1050'
Start-With 'story 26: 10 m up is the lowest accepted' @(0, 0, 0) @(100, 0, 0) 1000 500 'start 500 0 1000'
Start-With 'story 26: 1000 m up and 1000 m out is the highest accepted' @(0, 0, 0) @(0, 100, 0) 100000 100000 'start 0 100000 100000'
Start-With 'story 26: 9.99 m up is refused' @(0, 0, 0) @(100, 0, 0) 999 500 'badstart'
Start-With 'story 26: 1000.01 m up is refused' @(0, 0, 0) @(100, 0, 0) 100001 500 'badstart'
Start-With 'story 26: a negative distance is refused' @(0, 0, 0) @(100, 0, 0) 5000 -1 'badstart'
Start-With 'story 26: 1000.01 m out is refused' @(0, 0, 0) @(100, 0, 0) 5000 100001 'badstart'
# NO_MATCH and the edges of the 100 uu rule
Match-Is 'no match: the only computer 100.1 uu away' @(100.1, 0, 0) @(, [double[]]@(0, 0, 0)) 'nomatch'
Match-Is 'match: the only computer exactly 100 uu away' @(100, 0, 0) @(, [double[]]@(0, 0, 0)) 'match 1'
Match-Is 'match: the same radio, computer at the radio' @(1500, 0, 0) @(, [double[]]@(1500, 0, 0)) 'match 1'
Match-Is 'nearest of two wins (the second, 30 uu, over the first, 60 uu)' @(0, 0, 0) @([double[]]@(60, 0, 0), [double[]]@(0, 30, 0)) 'match 2'
Match-Is 'nearest of two wins (the first, 10 uu)' @(0, 0, 0) @([double[]]@(10, 0, 0), [double[]]@(0, 90, 0)) 'match 1'
Match-Is 'a tie at equal distance: the first wins' @(0, 0, 0) @([double[]]@(50, 0, 0), [double[]]@(0, 50, 0)) 'match 1'
Match-Is 'only the computer within 100 uu matches (the other at 500)' @(0, 0, 0) @([double[]]@(500, 0, 0), [double[]]@(0, 0, 99)) 'match 2'
Match-Is 'Z counts: 80 uu across and 80 uu up is 113 uu -> no match' @(0, 0, 0) @(, [double[]]@(80, 0, 80)) 'nomatch'
Match-Is 'Z counts: straight up 100.1 uu -> no match' @(0, 0, 0) @(, [double[]]@(0, 0, 100.1)) 'nomatch'
Match-Is 'Z counts: 60 across and 80 up is exactly 100 -> match' @(0, 0, 0) @(, [double[]]@(60, 0, 80)) 'match 1'
Match-Is 'no computers near: both over 100 uu' @(0, 0, 0) @([double[]]@(0, 101, 0), [double[]]@(-101, 0, 0)) 'nomatch'
# the exe refuses what it can't read
$out = Evac @('start', '1', '2', '3', '4', '5', '6', '7')
Ok ($script:code -eq 2 -and $out.StartsWith('usage:')) 'usage: start with 7 numbers' $out
$out = Evac @('start', '1', '2')
Ok ($script:code -eq 2 -and $out.StartsWith('usage:')) 'usage: start with 2 numbers' $out
$out = Evac @('match', '0', '0', 'x', '1', '1', '1')
Ok ($script:code -eq 2 -and $out.StartsWith('usage:')) 'usage: a number that isn''t one' $out

Write-Host "evac tests: $($script:passed) passed, $($script:failed) failed"
if ($script:failed) { exit 1 }
