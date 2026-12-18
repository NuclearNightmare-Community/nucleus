<#
.SYNOPSIS
  Tests the Saved folder listing's pure helpers (core story 67: native/src/listdir/dir.hpp, what <Core>_ListDir and
  <Core>_Path use) through its console test build, without the game.
.DESCRIPTION
  Drives build/native-out/test/<name>ListDirTest.exe (build.ps1's native step makes it; test.ps1 runs this file):
    sub      the name rule: real log and crash names pass; "", ".", "..", "a/b", "a\b", "C:", "C:x", wildcards, a stream,
             a trailing dot or space, a NUL-free control character and a 129-byte name are bad
    kind     the list kinds are saved-logs and saved-crashes only (desktop, "", case changes are bad); the path kinds add
             saved and desktop
    saved    the Saved folder from a command line: -userdir=<dir> (quoted or not, last one wins, any case) -> <dir>\Saved;
             none -> <LOCALAPPDATA>\NuclearNightmare\Saved; a relative or unterminated -userdir is none
    list     a temp folder: newest first, folders and files with sizes, at most 64 of 70 files (the newest 64), a missing
             folder is empty, a file as the folder and a junction as the folder are errors, a junction inside is not listed
    kindlist a temp Saved: logs and crashes, a sub one level into a crash folder, and every bad sub
    desktop  an absolute path that exists
  Prints ok:/FAIL: lines and exits 1 on any failure. Under NN_CI=1, or when the exe isn't built, it skips with one SKIP line.
.EXAMPLE
  pwsh -NoProfile -File native/test/listdir.tests.ps1
#>
param([string] $TestExe)
$ErrorActionPreference = 'Stop'
if ($env:NN_CI -eq '1') { Write-Host 'SKIP: listdir.tests.ps1 needs the native build (NN_CI=1)'; exit 0 }
$repo = Split-Path (Split-Path $PSScriptRoot)
$name = (Get-Content (Join-Path $repo 'mod.json') -Raw | ConvertFrom-Json).name
if (-not $TestExe) {
    $TestExe = Join-Path $repo "build\native-out\test\$($name)ListDirTest.exe"
    if (-not (Test-Path -LiteralPath $TestExe)) { Write-Host "SKIP: list dir tests ($($name)ListDirTest.exe not built; run build.ps1 -Steps native)"; exit 0 }
}
if (-not (Test-Path -LiteralPath $TestExe)) { Write-Host "FAIL: $TestExe not found"; exit 1 }
$TestExe = (Resolve-Path -LiteralPath $TestExe).Path

$script:passed = 0; $script:failed = 0
function Ok([bool] $cond, [string] $label, $detail) {
    if ($cond) { $script:passed++; Write-Host "ok:   $label" } else { $script:failed++; Write-Host "FAIL: $label$(if ($null -ne $detail) { " -- $detail" })" }
}
function Run([string[]] $a) {
    $l = @(& $TestExe @a 2>&1 | ForEach-Object { "$_" })
    $script:code = $LASTEXITCODE
    return , $l
}

# ---------------------------------------------------------------- the name rule
$good = @('NuclearNightmare-backup-2026.12.16-10.20.30.log', 'NuclearNightmare.log', 'UECC-Windows-0123456789ABCDEF0123456789ABCDEF_0000', 'a', 'my file.txt', ('x' * 128))
$l = Run (@('sub') + $good)
for ($i = 0; $i -lt $good.Count; $i++) { Ok ($l[$i] -eq 'ok') "sub '$(if ($good[$i].Length -gt 20) { "<$($good[$i].Length) chars>" } else { $good[$i] })' passes" $l[$i] }
$bad = @('.', '..', 'a/b', 'a\b', 'C:', 'C:x', '..\x', 'x*', 'x?', 'a:b', 'a.', 'a ', "a`tb", ('x' * 129), 'a"b', 'a|b', 'a<b', '%TEMP%', 'ü')
$l = Run (@('sub') + $bad)
for ($i = 0; $i -lt $bad.Count; $i++) { Ok ($l[$i] -eq 'bad') "sub '$(if ($bad[$i].Length -gt 20) { "<$($bad[$i].Length) chars>" } else { $bad[$i] })' is bad" $l[$i] }

# ---------------------------------------------------------------- kinds
$l = Run @('kind', 'list', 'saved-logs', 'saved-crashes', 'desktop', 'saved', 'x', 'Saved-Logs', 'saved-logs ')
Ok (($l -join ',') -eq 'saved-logs,saved-crashes,bad,bad,bad,bad,bad') 'list kinds: logs and crashes only' ($l -join ',')
$l = Run @('kind', 'path', 'saved', 'saved-logs', 'saved-crashes', 'desktop', 'x', 'Desktop', '')
Ok (($l -join ',') -eq 'path 0,path 1,path 2,path 3,bad,bad,bad') 'path kinds: the four' ($l -join ',')

# ---------------------------------------------------------------- Saved from the command line
$la = 'C:\Users\Someone\AppData\Local'
$l = Run @('saved', $la, 'game.exe -log')
Ok ($l[0] -eq "$la\NuclearNightmare\Saved") 'no -userdir: LOCALAPPDATA' $l[0]
$l = Run @('saved', $la, 'game.exe -userdir="D:\games\copy one\_userdir" -log')
Ok ($l[0] -eq 'D:\games\copy one\_userdir\Saved') '-userdir quoted' $l[0]
$l = Run @('saved', $la, 'game.exe -USERDIR=D:\u\ -log')
Ok ($l[0] -eq 'D:\u\Saved') '-USERDIR unquoted, trailing separator' $l[0]
$l = Run @('saved', $la, 'game.exe -userdir=D:\a -userdir=E:\b')
Ok ($l[0] -eq 'E:\b\Saved') 'the last -userdir wins' $l[0]
$l = Run @('saved', $la, 'game.exe -userdir=rel\dir')
Ok ($l[0] -eq 'none') 'relative -userdir is none' $l[0]
$l = Run @('saved', $la, 'game.exe -userdir="D:\open')
Ok ($l[0] -eq 'none') 'unterminated quote is none' $l[0]
$l = Run @('saved', $la, 'game.exe x-userdir=D:\a')
Ok ($l[0] -eq "$la\NuclearNightmare\Saved") '-userdir inside another word is ignored' $l[0]
$l = Run @('saved', 'rel', 'game.exe')
Ok ($l[0] -eq 'none') 'relative LOCALAPPDATA is none' $l[0]
$l = Run @('saved', 'D:\', 'game.exe -userdir=D:\')
Ok ($l[0] -eq 'D:\Saved') 'drive root' $l[0]
$l = Run @('saved', $la, 'game.exe "-userdir=D:\a b\x" -log')
Ok ($l[0] -eq 'D:\a b\x\Saved') 'quote before the dash' $l[0]
$l = Run @('saved', $la, 'game.exe "-userdir=D:\a b\x')
Ok ($l[0] -eq 'none') 'quote before the dash, unterminated, is none' $l[0]
$l = Run @('saved', $la, 'game.exe -userdir=D:\a" -log')
Ok ($l[0] -eq 'D:\a\Saved') 'an unquoted value stops at a quote' $l[0]
$l = Run @('saved', $la, 'game.exe x"-userdir=D:\a"')
Ok ($l[0] -eq "$la\NuclearNightmare\Saved") 'a quote inside another word does not open an argument' $l[0]

# ---------------------------------------------------------------- listing
$tmp = Join-Path ([IO.Path]::GetTempPath()) ("nn-listdir-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
    $saved = Join-Path $tmp 'Saved'
    $logs = Join-Path $saved 'Logs'
    $crashes = Join-Path $saved 'Crashes'
    New-Item -ItemType Directory -Path $logs | Out-Null
    $now = [datetime]::UtcNow
    for ($i = 1; $i -le 70; $i++) {
        $f = Join-Path $logs ("log-{0:D2}.log" -f $i)
        Set-Content -LiteralPath $f -Value ('x' * $i) -NoNewline
        (Get-Item -LiteralPath $f).LastWriteTimeUtc = $now.AddMinutes(-$i)
    }
    $l = Run @('list', $logs)
    Ok ($l[0] -eq '64 entries' -and $l.Count -eq 65) 'list: 70 files give exactly 64' ($l[0])
    Ok ($l[1].StartsWith('log-01.log|file|1|')) 'list: newest first' $l[1]
    Ok ($l[64].StartsWith('log-64.log|file|64|')) 'list: the 64th is the 64th newest' $l[64]
    $secs = [int64](([datetimeoffset](Get-Item -LiteralPath (Join-Path $logs 'log-01.log')).LastWriteTimeUtc).ToUnixTimeSeconds())
    Ok ($l[1].EndsWith("|$secs")) 'list: mtime in Unix seconds' "$($l[1]) vs $secs"

    # 300 files (more than the interim 256-entry trim) with distinct mtimes, the newest scattered by name.
    $many = Join-Path $tmp 'many'
    New-Item -ItemType Directory -Path $many | Out-Null
    $byAge = @{}
    for ($i = 0; $i -lt 300; $i++) {
        $age = ($i * 7) % 300 + 1
        $f = Join-Path $many ("f{0:D3}.txt" -f $i)
        Set-Content -LiteralPath $f -Value 'x' -NoNewline
        (Get-Item -LiteralPath $f).LastWriteTimeUtc = $now.AddMinutes(-$age)
        $byAge[$age] = "f{0:D3}.txt" -f $i
    }
    $l = Run @('list', $many)
    $want = @(1..64 | ForEach-Object { $byAge[$_] })
    $got = @($l[1..($l.Count - 1)] | ForEach-Object { ($_ -split '\|')[0] })
    Ok ($l[0] -eq '64 entries' -and $got.Count -eq 64) 'list: 300 files give exactly 64' $l[0]
    Ok (($got -join ',') -eq ($want -join ',')) 'list: they are the 64 newest, newest first' (($got | Select-Object -First 5) -join ',')

    $l = Run @('list', (Join-Path $tmp 'nothing-here'))
    Ok ($l[0] -eq '0 entries' -and $l.Count -eq 1) 'list: a missing folder is empty' ($l -join ';')
    $l = Run @('list', (Join-Path $logs 'log-01.log'))
    Ok ($l[0] -eq 'error not a folder') 'list: a file is not a folder' $l[0]

    # Crashes: two crash folders with a file each, a plain file, and a junction that must not be listed.
    $c1 = 'UECC-Windows-0123456789ABCDEF0123456789ABCDEF_0000'
    $c2 = 'UECC-Windows-FEDCBA9876543210FEDCBA9876543210_0000'
    foreach ($c in @($c1, $c2)) {
        New-Item -ItemType Directory -Path (Join-Path $crashes $c) -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $crashes "$c\CrashContext.runtime-xml") -Value '<x/>' -NoNewline
    }
    (Get-Item -LiteralPath (Join-Path $crashes $c1)).LastWriteTimeUtc = $now.AddHours(-2)
    (Get-Item -LiteralPath (Join-Path $crashes $c2)).LastWriteTimeUtc = $now.AddHours(-1)
    Set-Content -LiteralPath (Join-Path $crashes 'stray.txt') -Value 'z' -NoNewline
    (Get-Item -LiteralPath (Join-Path $crashes 'stray.txt')).LastWriteTimeUtc = $now.AddHours(-3)
    New-Item -ItemType Junction -Path (Join-Path $crashes 'link') -Target $logs | Out-Null

    $l = Run @('kindlist', $saved, 'crashes')
    Ok ($l[0] -eq '3 entries') 'crashes: two folders and a file; the junction is not listed' ($l -join ';')
    Ok ($l[1].StartsWith("$c2|dir|0|") -and $l[2].StartsWith("$c1|dir|0|") -and $l[3].StartsWith('stray.txt|file|1|')) 'crashes: newest first, isDir, size' ($l -join ';')
    $l = Run @('kindlist', $saved, 'crashes', $c2)
    Ok ($l[0] -eq '1 entries' -and $l[1].StartsWith('CrashContext.runtime-xml|file|4|')) 'crashes: one level into a crash folder' ($l -join ';')
    $l = Run @('kindlist', $saved, 'logs')
    Ok ($l[0] -eq '64 entries') 'logs by kind' $l[0]

    foreach ($b in @('..', 'a/b', 'a\b', 'C:', ('x' * 129), '.')) {
        $l = Run @('kindlist', $saved, 'crashes', $b)
        Ok ($l[0] -eq 'error bad sub') "bad sub '$(if ($b.Length -gt 20) { '<long>' } else { $b })'" $l[0]
    }
    $l = Run @('kindlist', $saved, 'crashes', 'UECC-Windows-00000000000000000000000000000000_0000')
    Ok ($l[0] -eq 'error sub not in listing') 'a well-formed sub that is not in the listing' $l[0]
    $l = Run @('kindlist', $saved, 'crashes', 'link')
    Ok ($l[0] -eq 'error sub not in listing') 'a junction is not in the listing' $l[0]
    $l = Run @('kindlist', $saved, 'crashes', 'stray.txt')
    Ok ($l[0] -eq 'error sub is not a folder') 'a file as sub' $l[0]
    $l = Run @('kindlist', $saved, 'logs', $c2)
    Ok ($l[0] -eq 'error sub not in listing') 'a crash name under logs' $l[0]

    # A listed folder that is itself a junction is refused.
    $lk = Join-Path $tmp 'Saved2'
    New-Item -ItemType Directory -Path $lk | Out-Null
    New-Item -ItemType Junction -Path (Join-Path $lk 'Crashes') -Target $crashes | Out-Null
    $l = Run @('kindlist', $lk, 'crashes')
    Ok ($l[0] -eq 'error folder is a link') 'Saved\Crashes as a junction is refused' $l[0]
    $l = Run @('kindlist', (Join-Path $tmp 'nope'), 'crashes')
    Ok ($l[0] -eq '0 entries') 'missing Saved\Crashes is empty' $l[0]
}
finally {
    foreach ($j in @((Join-Path $tmp 'Saved\Crashes\link'), (Join-Path $tmp 'Saved2\Crashes'))) {
        if (Test-Path -LiteralPath $j) { (Get-Item -LiteralPath $j -Force).Delete() }
    }
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

# ---------------------------------------------------------------- desktop
$l = Run @('desktop')
Ok ($l[0] -match '^[A-Za-z]:\\' -and (Test-Path -LiteralPath $l[0])) 'desktop: an absolute path that exists' $l[0]
$l = Run @('bogus')
Ok ($script:code -eq 2) 'unknown test command exits 2' $script:code

Write-Host ("listdir.tests: {0} passed, {1} failed" -f $script:passed, $script:failed)
if ($script:failed -gt 0) { exit 1 }
exit 0
