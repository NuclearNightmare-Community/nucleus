<#
.SYNOPSIS
  Tests the pad glyph code that needs no Steam (core story 58: <Core>_PadGlyph's key and family mapping and its
  absolute-path take with containment) through its console test build, without the game.
.DESCRIPTION
  Drives build/native-out/test/<name>PadGlyphTest.exe (build.ps1's native step makes it; test.ps1 runs this file):
    key      a b x y lb rb dpad -> EXboxOrigin 0 1 2 3 4 5 24; anything else (zz, A, lbrb, menu, "", 300 bytes) is bad
    family   every ESteamInputType 0..15 and a few out of range -> xbox, playstation, switch, steamdeck, steam, generic
    root     <Steam>\steamclient64.dll -> <Steam>\controller_base\images\api
    take     a temp folder laid out like Steam's (<tmp>\Steam\controller_base\images\api\light\) with
             test/SkelTest/img/make.ps1's generated PNGs: good files (64x64, 16x16, 256x128, forward slashes), and every
             path and file problem: relative, a "..", a ".", an empty segment, a stream (":"), a wildcard, not .png,
             outside the root (a sibling folder that shares the root's prefix, too), a junction out of the root, a hard
             link, a folder, missing, too large (300 KiB), too big (4096 px), not a PNG, a bad CRC; staging writes one
             copy per content.
  Prints ok:/FAIL: lines and exits 1 on any failure. Under NN_CI=1, or when the exe isn't built, it skips with one SKIP line.
.EXAMPLE
  pwsh -NoProfile -File native/test/padglyph.tests.ps1
#>
param([string] $TestExe)
$ErrorActionPreference = 'Stop'
if ($env:NN_CI -eq '1') { Write-Host 'SKIP: padglyph.tests.ps1 needs the native build (NN_CI=1)'; exit 0 }
$repo = Split-Path (Split-Path $PSScriptRoot)
$name = (Get-Content (Join-Path $repo 'mod.json') -Raw | ConvertFrom-Json).name
if (-not $TestExe) {
    $TestExe = Join-Path $repo "build\native-out\test\$($name)PadGlyphTest.exe"
    if (-not (Test-Path -LiteralPath $TestExe)) { Write-Host "SKIP: pad glyph tests ($($name)PadGlyphTest.exe not built; run build.ps1 -Steps native)"; exit 0 }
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

# ---------------------------------------------------------------- key and family mapping
$keys = [ordered]@{ a = 0; b = 1; x = 2; y = 3; lb = 4; rb = 5; dpad = 24 }
$l = Run (@('key') + @($keys.Keys))
$i = 0
foreach ($k in $keys.Keys) { Ok ($l[$i] -eq "origin $($keys[$k])") "key $k -> origin $($keys[$k])" $l[$i]; $i++ }
$bad = @('zz', 'A', 'B', 'lbrb', 'menu', 'view', 'start', 'a ', ' a', 'dpad_up', ('x' * 300))
$l = Run (@('key') + $bad)
for ($i = 0; $i -lt $bad.Count; $i++) { Ok ($l[$i] -eq 'bad') "key '$(if ($bad[$i].Length -gt 12) { "<$($bad[$i].Length) chars>" } else { $bad[$i] })' -> bad" $l[$i] }

$fam = [ordered]@{ '0' = 'generic'; '1' = 'steam'; '2' = 'xbox'; '3' = 'xbox'; '4' = 'generic'; '5' = 'playstation'; '6' = 'generic'; '7' = 'generic'
    '8' = 'switch'; '9' = 'switch'; '10' = 'switch'; '11' = 'generic'; '12' = 'playstation'; '13' = 'playstation'; '14' = 'steamdeck'; '15' = 'generic'
    '-1' = 'generic'; '255' = 'generic' }
$l = Run (@('family') + @($fam.Keys))
$i = 0
foreach ($t in $fam.Keys) { Ok ($l[$i] -eq $fam[$t]) "family $t -> $($fam[$t])" $l[$i]; $i++ }

$l = Run @('root', 'C:\Program Files (x86)\Steam\steamclient64.dll')
Ok ($l[0] -eq 'C:\Program Files (x86)\Steam\controller_base\images\api') 'root of steamclient64.dll' $l[0]
$l = Run @('root', 'steamclient64.dll')
Ok ($l[0] -eq 'none') 'root of a bare file name: none' $l[0]

# ---------------------------------------------------------------- the absolute-path take
$tmp = Join-Path ([IO.Path]::GetTempPath()) "$name-padglyph-$PID"
if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
$steam = Join-Path $tmp 'Steam'
$api = Join-Path $steam 'controller_base\images\api'
$light = Join-Path $api 'light'
$sibling = Join-Path $steam 'controller_base\images\api2'
$outside = Join-Path $tmp 'outside'
$stage = Join-Path $tmp 'stage'
try {
    & pwsh -NoProfile -File (Join-Path $repo 'test\SkelTest\img\make.ps1') -Out $light | Out-Null
    if ($LASTEXITCODE) { throw 'make.ps1 failed' }
    New-Item -ItemType Directory -Force $sibling, $outside | Out-Null
    Copy-Item (Join-Path $light 'ok-64.png') (Join-Path $sibling 'ok-64.png')
    Copy-Item (Join-Path $light 'ok-64.png') (Join-Path $outside 'ok-64.png')
    New-Item -ItemType Directory -Force (Join-Path $light 'adir.png') | Out-Null
    New-Item -ItemType Junction -Path (Join-Path $api 'junc') -Target $outside | Out-Null
    Copy-Item (Join-Path $light 'ok-64.png') (Join-Path $light 'hardsrc.png')
    New-Item -ItemType HardLink -Path (Join-Path $light 'hard.png') -Target (Join-Path $light 'hardsrc.png') | Out-Null
    Set-Content -LiteralPath (Join-Path $light 'note.txt') -Value 'not a png'

    function Take([string] $label, [string] $path, [string] $want) {
        $l = Run @('take', '--root', $api, '--stage', $stage, '--path', $path)
        Ok ($script:code -eq 0 -and $l.Count -eq 1 -and $l[0].StartsWith($want)) $label ($l -join ' | ')
        return , $l
    }
    # good
    $ok1 = Take 'ok 64x64 under light\' (Join-Path $light 'ok-64.png') 'ok 64 64 '
    Take 'ok 16x16 (min 1 px)' (Join-Path $light 'small-16.png') 'ok 16 16 ' | Out-Null
    Take 'ok 256x128 (max 256 px)' (Join-Path $light 'wide-256x128.png') 'ok 256 128 ' | Out-Null
    Take 'ok with forward slashes' ((Join-Path $light 'ok-64.png') -replace '\\', '/') 'ok 64 64 ' | Out-Null
    Take 'ok with a lower-case drive and root spelled differently' ((Join-Path $light 'ok-64.png').Substring(0, 1).ToLower() + (Join-Path $light 'ok-64.png').Substring(1)) 'ok 64 64 ' | Out-Null
    $l = Run @('take', '--root', ($api + '\'), '--stage', $stage, '--path', (Join-Path $light 'ok-64.png'))
    Ok ($l[0].StartsWith('ok 64 64 ')) 'ok with the root given with a trailing backslash' ($l -join ' | ')
    # path rule
    Take 'relative' 'light\ok-64.png' 'fail not an absolute .png path' | Out-Null
    Take 'empty' '' 'fail not an absolute .png path' | Out-Null
    Take 'UNC' '\\server\share\x.png' 'fail not an absolute .png path' | Out-Null
    Take 'long-path prefix' ('\\?\' + (Join-Path $light 'ok-64.png')) 'fail not an absolute .png path' | Out-Null
    Take 'a .. segment' (Join-Path $light '..\light\ok-64.png') 'fail not an absolute .png path' | Out-Null
    Take 'a . segment' (Join-Path $light '.\ok-64.png') 'fail not an absolute .png path' | Out-Null
    Take 'an empty segment' ($light + '\\ok-64.png') 'fail not an absolute .png path' | Out-Null
    Take 'a stream' ((Join-Path $light 'ok-64.png') + ':s.png') 'fail not an absolute .png path' | Out-Null
    Take 'a wildcard' (Join-Path $light 'ok-*.png') 'fail not an absolute .png path' | Out-Null
    Take 'not .png' (Join-Path $light 'note.txt') 'fail not an absolute .png path' | Out-Null
    Take 'control character' ((Join-Path $light 'ok-64') + "`t.png") 'fail not an absolute .png path' | Out-Null
    Take 'over 1024 bytes' ((Join-Path $light ('a' * 1100)) + '.png') 'fail not an absolute .png path' | Out-Null
    # containment
    Take 'outside the root' (Join-Path $outside 'ok-64.png') 'fail outside its folder' | Out-Null
    Take 'a sibling folder sharing the root''s prefix (api2)' (Join-Path $sibling 'ok-64.png') 'fail outside its folder' | Out-Null
    Take 'the root itself named as a file' ($api + '.png') 'fail outside its folder' | Out-Null
    Take 'a junction out of the root' (Join-Path $api 'junc\ok-64.png') 'fail outside its folder (a link?)' | Out-Null
    Take 'a hard link' (Join-Path $light 'hard.png') 'fail a file with more than one hard link' | Out-Null
    Take 'a folder' (Join-Path $light 'adir.png') 'fail a folder, not a file' | Out-Null
    Take 'missing' (Join-Path $light 'missing.png') 'fail not found' | Out-Null
    # file checks with Steam's bounds
    Take 'over 262144 bytes' (Join-Path $light 'big-300k.png') 'fail larger than 262144 bytes' | Out-Null
    Take 'over 256 px' (Join-Path $light 'px-4096.png') 'fail ' | Out-Null
    Take 'not a PNG' (Join-Path $light 'not-png.png') 'fail ' | Out-Null
    Take 'a bad CRC' (Join-Path $light 'bad-crc.png') 'fail ' | Out-Null
    # the root missing
    $l = Run @('take', '--root', (Join-Path $tmp 'nosteam\api'), '--stage', $stage, '--path', (Join-Path $tmp 'nosteam\api\light\a.png'))
    Ok ($l[0] -eq 'fail not found (its folder is missing)') 'the root missing' ($l -join ' | ')
    # staging: one session, two paths of one content -> one staged name; the copy is a PNG
    $l = Run @('take', '--root', $api, '--stage', $stage, '--path', (Join-Path $light 'ok-64.png'), '--path', ((Join-Path $light 'ok-64.png') -replace '\\', '/'))
    $n1 = ($l[0] -split ' ')[3]; $n2 = ($l[1] -split ' ')[3]
    Ok ($l.Count -eq 2 -and $n1 -and $n1 -eq $n2 -and $n1 -match '^[0-9a-f]{64}\.png$') 'one staged copy per content' ($l -join ' | ')
    $staged = Join-Path $stage $n1
    $bytes = [IO.File]::ReadAllBytes($staged)
    Ok ($bytes.Length -gt 8 -and $bytes[1] -eq 0x50 -and $bytes[2] -eq 0x4E -and $bytes[3] -eq 0x47) 'the staged copy is a PNG' $staged
    # the bad-argument exit code
    $l = Run @('take', '--root', $api)
    Ok ($script:code -eq 2) 'take without --stage and --path: exit 2' ($l -join ' | ')
} finally {
    Remove-Item -LiteralPath (Join-Path $api 'junc') -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "padglyph.tests: $script:passed passed, $script:failed failed"
if ($script:failed) { exit 1 }
