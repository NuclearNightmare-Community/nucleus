<#
.SYNOPSIS
  The map floor check (map service story 29): a marker class's layout may only change with mod.json compat.mapFloor.
.DESCRIPTION
  Cooked levels are unversioned: a placed marker's values are stored by their position in its class's property list,
  inherited AActor values after them. So a member added (also appended), removed, reordered or retyped makes a map
  cooked before it close the game. unreal/map-markers.floor holds the floor (the oldest Nucleus a map may be built
  for) and, per marker class, the structural lines of the golden layout unreal/map-markers.layout: its parent and its
  members (index, name, type). A new class shifts nothing and is not a floor raise.

  Default: check. Fails (exit 1) when the floor differs from mod.json's compat.mapFloor, when a class in the snapshot
  is missing or its lines differ, or when the layout has a class the snapshot lacks.
  -Update adds the new classes to the snapshot; it never changes a class already in it.
  -Raise <version> records the changed layout: the version must be above the current floor and above mod.json
  "version" (maps built for a released Nucleus must be refused); rewrites the snapshot and mod.json compat.mapFloor.
.EXAMPLE
  pwsh -File unreal/map-floor.ps1
  pwsh -File unreal/map-floor.ps1 -Update
  pwsh -File unreal/map-floor.ps1 -Raise 0.58.0
#>
param(
    [string] $Layout = (Join-Path $PSScriptRoot 'map-markers.layout'),
    [string] $Floor = (Join-Path $PSScriptRoot 'map-markers.floor'),
    [string] $ModJson = (Join-Path (Split-Path $PSScriptRoot) 'mod.json'),
    [switch] $Update,
    [string] $Raise
)
$ErrorActionPreference = 'Stop'

function Fail([string] $msg) { Write-Host "map floor: $msg"; exit 1 }

# class -> its structural lines, in file order
function Read-Classes([string[]] $lines) {
    $classes = [ordered]@{}
    foreach ($l in $lines) {
        $line = $null
        if ($l -cmatch '^(BP_Marker_\S+) (parent \S+)\s*$') { $line = "$($Matches[1]) $($Matches[2])" }
        elseif ($l -cmatch '^(BP_Marker_\S+) (member \d+ .+?) edit=\d') { $line = "$($Matches[1]) $($Matches[2])" }
        elseif ($l -cmatch '^(BP_Marker_\S+) member ') { $line = $l.TrimEnd() }
        if ($line) {
            $c = $line.Substring(0, $line.IndexOf(' '))
            if (-not $classes.Contains($c)) { $classes[$c] = [Collections.Generic.List[string]]::new() }
            $classes[$c].Add($line)
        }
    }
    $classes
}

function Write-Floor([string] $version, $classes) {
    $out = @(
        '# The map floor (unreal/map-floor.ps1, map service story 29): the oldest Nucleus a map may be built for, and the marker',
        '# classes'' structural layout at that floor (parent and members of map-markers.layout). Written by the script only.',
        "floor $version")
    foreach ($c in $classes.Keys) { $out += $classes[$c] }
    [IO.File]::WriteAllText($Floor, (($out -join "`n") + "`n"), [Text.UTF8Encoding]::new($false))
}

$manifest = Get-Content -LiteralPath $ModJson -Raw | ConvertFrom-Json
$mapFloor = "$($manifest.compat.mapFloor)"
if ($mapFloor -notmatch '^\d+\.\d+\.\d+$') { Fail "mod.json compat.mapFloor '$mapFloor' is not plain semver" }
$now = Read-Classes (Get-Content -LiteralPath $Layout)
if ($now.Count -eq 0) { Fail "$Layout holds no marker class" }

$snapFloor = $null
$snap = [ordered]@{}
if (Test-Path -LiteralPath $Floor) {
    $lines = @(Get-Content -LiteralPath $Floor)
    $f = @($lines | Where-Object { $_ -cmatch '^floor ' })
    if ($f.Count -ne 1 -or $f[0] -notmatch '^floor (\d+\.\d+\.\d+)\s*$') { Fail "$Floor has no single 'floor X.Y.Z' line" }
    $snapFloor = $Matches[1]
    $snap = Read-Classes $lines
}

if ($Raise) {
    if ($Raise -notmatch '^\d+\.\d+\.\d+$') { Fail "-Raise '$Raise' is not plain semver" }
    $current = if ($snapFloor -and [version]$snapFloor -gt [version]$mapFloor) { $snapFloor } else { $mapFloor }
    if ([version]$Raise -le [version]$current) { Fail "-Raise $Raise is not above the current floor $current" }
    if ([version]$Raise -le [version]"$($manifest.version)") { Fail "-Raise $Raise is not above mod.json version $($manifest.version): maps built for a released version would still be let in" }
    $text = [IO.File]::ReadAllText($ModJson)
    $new = [regex]::Replace($text, '("mapFloor"\s*:\s*")[^"]*(")', "`${1}$Raise`${2}")
    if ($new -ceq $text) { Fail "mod.json has no mapFloor to rewrite" }
    [IO.File]::WriteAllText($ModJson, $new, [Text.UTF8Encoding]::new($false))
    Write-Floor $Raise $now
    Write-Host "map floor: raised to $Raise ($($now.Count) classes). Add a changes/ entry: maps built for an older Nucleus are refused from that version."
    exit 0
}

if (-not $snapFloor) {
    if (-not $Update) { Fail "no snapshot at $Floor (run unreal/map-floor.ps1 -Update)" }
    Write-Floor $mapFloor $now
    Write-Host "map floor: snapshot written at $mapFloor ($($now.Count) classes)."
    exit 0
}
if ($snapFloor -cne $mapFloor) { Fail "the snapshot's floor $snapFloor differs from mod.json compat.mapFloor $mapFloor (raise it with -Raise)" }

$changed = @()
foreach ($c in $snap.Keys) {
    if (-not $now.Contains($c)) { $changed += "$c (gone)" }
    elseif (($snap[$c] -join "`n") -cne ($now[$c] -join "`n")) { $changed += $c }
}
if ($changed) {
    Fail ("the layout of $($changed -join ', ') changed while the floor stayed $mapFloor. A map cooked before the change closes the game. " +
        "Restore the class, or raise the floor to the release that carries the change: pwsh -File unreal/map-floor.ps1 -Raise <that version>.")
}
$added = @($now.Keys | Where-Object { -not $snap.Contains($_) })
if ($added) {
    if (-not $Update) { Fail "new marker class(es) $($added -join ', ') not in the snapshot: pwsh -File unreal/map-floor.ps1 -Update (a new class is no floor raise)" }
    foreach ($c in $added) { $snap[$c] = $now[$c] }
    Write-Floor $mapFloor $snap
    Write-Host "map floor: added $($added -join ', ') to the snapshot; the floor stays $mapFloor."
    exit 0
}
Write-Host "map floor: OK ($($now.Count) marker classes, floor $mapFloor)."
exit 0
