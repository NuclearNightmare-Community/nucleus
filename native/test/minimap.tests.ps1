<#
.SYNOPSIS
  Tests the minimap lookup's signature scan and the minimap row's registration checks (game update V8.3.6 story 14:
  native/src/minimap/scan.hpp and row.hpp, what core's native part runs at start and in <Core>_MinimapRow) through
  <Core>MinimapTest.exe, without the game running.
.DESCRIPTION
  Drives build/native-out/test/<name>MinimapTest.exe (build.ps1's native step makes it; test.ps1 runs this file):
    scan, the game's exe on disk: a dev copy under game-instances/ (the mod.json game.build's, else the newest) is
      scanned: the lookup and its table are found (on V8.3.6 build 27286658 at exactly 0x1450E78C0 and 0x149A260E0, five
      rows; the helper it calls at 0x1415CD340). A copy of that exe with one byte of the lookup's code changed finds
      nothing ("fail matches=0"): core would log once and install nothing. A copy with one operand byte (the table's
      displacement) changed still matches, with another table: the scan reads the table from the function's own operands.
    level / picture / rect: the checks <Core>_MinimapRow runs before storing anything (path inside the map's own
      /Game/Mods/<Mod>/ folder, bounded, no "..", finite rectangle, at least 1 m).
    unload (story 77): the shutdown's wait for calls inside the hook (minimap/unload.hpp): freed once they leave, kept (leaked)
      with one ERROR line naming the count when 500 ms pass with one still inside.
  Prints ok:/FAIL: lines and exits 1 on any failure. Under NN_CI=1, or when the exe isn't built, it skips with one SKIP line;
  without a game copy the scan cases skip with one SKIP line (the row cases still run).
.EXAMPLE
  pwsh -NoProfile -File native/test/minimap.tests.ps1
#>
param([string] $TestExe, [string] $GameExe)
$ErrorActionPreference = 'Stop'
if ($env:NN_CI -eq '1') { Write-Host 'SKIP: minimap.tests.ps1 needs the native build (NN_CI=1)'; exit 0 }
$repo = Split-Path (Split-Path $PSScriptRoot)
$manifest = Get-Content (Join-Path $repo 'mod.json') -Raw | ConvertFrom-Json
$name = $manifest.name
if (-not $TestExe) {
    $TestExe = Join-Path $repo "build\native-out\test\$($name)MinimapTest.exe"
    if (-not (Test-Path -LiteralPath $TestExe)) { Write-Host "SKIP: minimap tests ($($name)MinimapTest.exe not built; run build.ps1 -Steps native)"; exit 0 }
}
if (-not (Test-Path -LiteralPath $TestExe)) { Write-Host "FAIL: $TestExe not found"; exit 1 }
$TestExe = (Resolve-Path -LiteralPath $TestExe).Path

$script:passed = 0; $script:failed = 0
function Ok([bool] $cond, [string] $label, $detail) {
    if ($cond) { $script:passed++; Write-Host "ok:   $label" } else { $script:failed++; Write-Host "FAIL: $label$(if ($null -ne $detail) { " -- $detail" })" }
}
function Mm([string[]] $a) {
    $l = @(& $TestExe @a 2>&1 | ForEach-Object { "$_" })
    $script:code = $LASTEXITCODE
    return ($l -join ' | ')
}
function Is([string] $label, [string[]] $a, [string] $want) {
    $got = Mm $a
    Ok ($script:code -eq 0 -and $got -eq $want) $label "got '$got' (exit $script:code), want '$want'"
}
function Bad([string] $label, [string[]] $a, [string] $part) {
    $got = Mm $a
    Ok ($script:code -eq 0 -and $got.StartsWith('bad ') -and $got.Contains($part)) $label "got '$got' (exit $script:code), want bad ... $part ..."
}

# ---- the checks <Core>_MinimapRow runs
$lv = '/Game/Mods/Bunker/Maps/L_BunkerOne'
$pic = '/Game/Mods/Bunker/Maps/T_BunkerPlan.T_BunkerPlan'
Is 'level: a map mod level' @('level', $lv) 'ok'
Is 'level: a deep package with - and _' @('level', '/Game/Mods/My-Map_2/a/b-c/L_x') 'ok'
Bad 'level: the game''s own level' @('level', '/Game/Maps/Gameplay') 'under /Game/Mods/<Mod>/'
Bad 'level: an object path (a dot)' @('level', "$lv.L_BunkerOne") 'package path'
Bad 'level: dot dot' @('level', '/Game/Mods/Bunker/../Maps/x') 'package path'
Bad 'level: only the mod folder' @('level', '/Game/Mods/Bunker/') 'package path'
Bad 'level: no mod name' @('level', '/Game/Mods//Maps/x') 'under /Game/Mods/<Mod>/'
Bad 'level: a double slash' @('level', '/Game/Mods/Bunker/Maps//x') 'single /'
Bad 'level: a trailing slash' @('level', '/Game/Mods/Bunker/Maps/') 'single /'
Bad 'level: a space' @('level', '/Game/Mods/Bunker/Maps/L x') 'package path'
Bad 'level: a backslash' @('level', '/Game/Mods/Bunker\Maps/x') 'package path'
Bad 'level: another case of /game/' @('level', '/game/Mods/Bunker/Maps/x') 'under /Game/Mods/<Mod>/'
Bad 'level: 257 characters' @('level', ('/Game/Mods/B/' + ('a' * 244))) 'cap 256'
Is 'level: 256 characters' @('level', ('/Game/Mods/B/' + ('a' * 243))) 'ok'
Bad 'level: empty' @('level', '') 'empty'
Is 'picture: the Journal picture of the same folder' @('picture', $pic, $lv) 'ok'
Is 'picture: another folder of the same mod' @('picture', '/Game/Mods/Bunker/Pics/T_a.T_a', $lv) 'ok'
Bad 'picture: another mod''s folder' @('picture', '/Game/Mods/Other/T_a.T_a', $lv) 'own folder'
Bad 'picture: the game''s own picture' @('picture', '/Game/Graphics/Journal/extra/MapHu4d.MapHu4d', $lv) 'under /Game/Mods/<Mod>/'
Bad 'picture: no object name (a package path)' @('picture', '/Game/Mods/Bunker/T_a', $lv) '/Game/<package>.<name>'
Bad 'picture: two dots' @('picture', '/Game/Mods/Bunker/T_a.T_a.T_a', $lv) '/Game/<package>.<name>'
Bad 'picture: dot dot in the package' @('picture', '/Game/Mods/Bunker/../T_a.T_a', $lv) 'package'
Bad 'picture: a sub-object path (colon)' @('picture', '/Game/Mods/Bunker/T_a.T_a:sub', $lv) 'object name'
Bad 'picture: an empty object name' @('picture', '/Game/Mods/Bunker/T_a.', $lv) 'object name is empty'
Bad 'picture: a dash in the object name' @('picture', '/Game/Mods/Bunker/T_a.T-a', $lv) 'object name'
Bad 'picture: 257 characters' @('picture', ('/Game/Mods/Bunker/' + ('a' * 100) + '.' + ('b' * 138)), $lv) 'cap 256'
Bad 'picture: empty' @('picture', '', $lv) 'empty'

# ---- the shutdown's wait (story 77): a call still inside the hook after the wait leaks the detour and logs one ERROR
Is 'unload: nothing inside the hook -> the detour is freed, no wait' @('unload', '0', '-1') 'free sleeps=0'
Is 'unload: a call leaves after 3 ms -> the detour is freed' @('unload', '2', '3') 'free sleeps=3'
$o = Mm @('unload', '2', '-1')
Ok ($script:code -eq 0 -and $o.StartsWith('leak remaining=2 sleeps=500 ') -and $o.Contains('2 call(s) inside') -and $o.Contains('500 ms') -and $o.Contains('kept, not freed')) 'unload: a call still inside after 500 ms -> the detour leaks, the line names the count' "got '$o' (exit $script:code)"
Bad 'picture: with a bad level' @('picture', $pic, '/Game/Maps/Gameplay') 'own folder'
Is 'rect: Bunker-sized' @('rect', '-9000', '-8000', '9000', '8000') 'ok'
Is 'rect: exactly 1 m on each axis' @('rect', '0', '0', '100', '100') 'ok'
Bad 'rect: 99 cm wide' @('rect', '0', '0', '99', '100') 'at least 1 m'
Bad 'rect: 99 cm high' @('rect', '0', '0', '100', '99') 'at least 1 m'
Bad 'rect: min above max' @('rect', '500', '0', '0', '500') 'at least 1 m'
Bad 'rect: nan' @('rect', 'nan', '0', '500', '500') 'finite'
Bad 'rect: inf' @('rect', '0', '0', 'inf', '500') 'finite'
Bad 'rect: -inf' @('rect', '-inf', '0', '500', '500') 'finite'
Bad 'rect: 1e9' @('rect', '0', '0', '1e9', '500') 'finite'
Is 'rect: just under 1e9' @('rect', '-999999999', '0', '999999999', '500') 'ok'
$o = Mm @('rect', '1')
Ok ($script:code -eq 2 -and $o.StartsWith('usage:')) 'rect: wrong argument count is a usage error' "got '$o' exit $script:code"

# ---- the scan, over a real game exe on disk
if (-not $GameExe) {
    $ws = $repo
    while ($ws -and -not (Test-Path -LiteralPath (Join-Path $ws 'game-instances') -PathType Container)) { $ws = Split-Path $ws }
    if ($ws) {
        $want = $manifest.game.build
        $inst = @(Get-ChildItem -LiteralPath (Join-Path $ws 'game-instances') -Directory | Where-Object { $_.Name -like "*-build$want" })
        if (-not $inst) { $inst = @(Get-ChildItem -LiteralPath (Join-Path $ws 'game-instances') -Directory | Where-Object { $_.Name -match '^v[\d.]+-build\d+$' } | Sort-Object Name -Descending) }
        foreach ($i in $inst) {
            $c = Join-Path $i.FullName 'NuclearNightmare\Binaries\Win64\NuclearNightmare-Win64-Shipping.exe'
            if (Test-Path -LiteralPath $c) { $GameExe = $c; break }
        }
    }
}
if (-not $GameExe -or -not (Test-Path -LiteralPath $GameExe)) {
    Write-Host 'SKIP: the scan cases need a game copy under game-instances/ (none found)'
} else {
    $GameExe = (Resolve-Path -LiteralPath $GameExe).Path
    $v836 = $GameExe -like '*v8.3.6-build27286658*'
    $o = Mm @('scan', $GameExe)
    if ($v836) {
        Ok ($script:code -eq 0 -and $o -eq 'ok lookup=0x1450E78C0 table=0x149A260E0 end=0x149A261F8 rows=5 outer=0x1415CD340') 'scan: V8.3.6 build 27286658: the lookup, its table (5 rows) and its helper' "got '$o' (exit $script:code)"
    } else {
        Ok ($script:code -eq 0 -and $o -match '^ok lookup=0x[0-9A-F]+ table=0x[0-9A-F]+ end=0x[0-9A-F]+ rows=\d+ outer=0x[0-9A-F]+$') "scan: $(Split-Path (Split-Path (Split-Path (Split-Path (Split-Path $GameExe)))) -Leaf): the lookup is found" "got '$o' (exit $script:code)"
    }
    $o = Mm @('scan', (Join-Path $PSScriptRoot 'minimap.tests.ps1'))
    Ok ($script:code -eq 3 -and $o.StartsWith('unreadable')) 'scan: a file that is not a PE is unreadable (exit 3)' "got '$o' exit $script:code"
    $o = Mm @('scan', (Join-Path $PSScriptRoot 'no-such-file.exe'))
    Ok ($script:code -eq 3 -and $o.StartsWith('unreadable')) 'scan: a missing file is unreadable (exit 3)' "got '$o' exit $script:code"

    # Scratch copies with one byte changed: where is the lookup in the file?
    if ((Mm @('scan', $GameExe)) -match '^ok lookup=0x([0-9A-F]+) table=0x([0-9A-F]+) ') {
        $lookupVa = [uint64]::Parse($Matches[1], 'HexNumber')
        $tableVa = [uint64]::Parse($Matches[2], 'HexNumber')
        $fs = [IO.File]::OpenRead($GameExe)
        try {
            $pe = [Reflection.PortableExecutable.PEReader]::new($fs)
            $base = $pe.PEHeaders.PEHeader.ImageBase
            $rva = $lookupVa - $base
            $sec = $pe.PEHeaders.SectionHeaders | Where-Object { $rva -ge $_.VirtualAddress -and $rva -lt $_.VirtualAddress + $_.VirtualSize } | Select-Object -First 1
            $fileOff = [int64]$sec.PointerToRawData + ($rva - $sec.VirtualAddress)
        } finally { $fs.Dispose() }
        $dir = Join-Path ([IO.Path]::GetTempPath()) ("minimap-test-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $dir | Out-Null
        try {
            # 1: one byte of the pattern's fixed prologue changed
            $bad = Join-Path $dir 'broken.exe'
            Copy-Item -LiteralPath $GameExe -Destination $bad
            $f = [IO.File]::Open($bad, 'Open', 'ReadWrite')
            try { $f.Position = $fileOff + 3; $b = $f.ReadByte(); $f.Position = $fileOff + 3; $f.WriteByte([byte]($b -bxor 1)) } finally { $f.Dispose() }
            $o = Mm @('scan', $bad)
            Ok ($script:code -eq 0 -and $o -match '^fail matches=0 ') 'scan: one code byte of the lookup changed -> nothing found (core logs once, installs nothing)' "got '$o' (exit $script:code)"
            # 2: the table's displacement (lea rbx operand, byte 75 of the function) changed: the scan follows the operand
            Copy-Item -LiteralPath $GameExe -Destination $bad -Force
            $f = [IO.File]::Open($bad, 'Open', 'ReadWrite')
            try { $f.Position = $fileOff + 75; $b = $f.ReadByte(); $f.Position = $fileOff + 75; $f.WriteByte([byte](($b + 0x40) -band 0xFF)) } finally { $f.Dispose() }
            $o = Mm @('scan', $bad)
            $moved = ($o -match '^ok lookup=0x([0-9A-F]+) table=0x([0-9A-F]+) ') -and ([uint64]::Parse($Matches[2], 'HexNumber') -ne $tableVa)
            Ok ($script:code -eq 0 -and ($moved -or $o -match '^fail ')) 'scan: the table operand changed -> the table found follows the operand (or the bounds are refused)' "got '$o' (exit $script:code)"
        } finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

Write-Host "minimap tests: $script:passed passed, $script:failed failed"
if ($script:failed) { exit 1 }
exit 0
