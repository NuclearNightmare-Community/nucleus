<#
.SYNOPSIS
  Tests core's image file code (core story 50: <Core>_ImageFile's path rule, links, size bound, strict PNG check and
  staging) through its console test build, without the game.
.DESCRIPTION
  Drives build/native-out/test/<name>ImageTest.exe (build.ps1's native step makes it) over a temp folder laid out like
  ue4ss\: Mods\ImgMod\img\ (test/SkelTest/img/make.ps1's fixtures), <Core>Data\downloads\ (the cache fixtures),
  <Core>Data\imgtest-out\ (a link target outside the mod folder), Mods\Other\ (another mod's folder).
  Every matrix row: good files (RGBA, palette + tRNS interlaced, 4-bit grey interlaced, split IDAT, ancillary chunks
  stripped, the wide picture), bounds (16x16 by default and with minPx 16, 4096x4096, 300 KiB by default and with maxBytes
  2097152, 2.5 MiB), bad files (not a PNG, truncated, bad CRC, bad zlib, short data, bad filter, data after the stream,
  data after IEND, unknown critical chunk, IDAT not consecutive, PLTE in grey, palette without PLTE, bad depth), path
  escapes, a folder, a junction, a file symlink (skipped when Windows doesn't permit one), hard links, the cache (ok,
  upper case, mismatch, not hex, missing) and staging (emptied on the first call, one copy per content, the file and byte caps,
  the staged copy checks again to itself and decodes with System.Drawing).
  Prints ok:/FAIL:/SKIP: lines and exits 1 on any failure. Under NN_CI=1 it skips (the CI has no native build).
.EXAMPLE
  pwsh -NoProfile -File native/test/image.tests.ps1
#>
param([string] $TestExe)
$ErrorActionPreference = 'Stop'
if ($env:NN_CI -eq '1') { Write-Host 'SKIP: image.tests.ps1 needs the native build (NN_CI=1)'; exit 0 }
$repo = Split-Path (Split-Path $PSScriptRoot)
$name = (Get-Content (Join-Path $repo 'mod.json') -Raw | ConvertFrom-Json).name
if (-not $TestExe) { $TestExe = Join-Path $repo "build\native-out\test\$($name)ImageTest.exe" }
if (-not (Test-Path -LiteralPath $TestExe)) { Write-Host "FAIL: $TestExe not found; run build.ps1 -Steps native first"; exit 1 }
$TestExe = (Resolve-Path -LiteralPath $TestExe).Path

$script:passed = 0; $script:failed = 0; $script:skipped = 0
function Ok([bool] $cond, [string] $label, $detail) {
    if ($cond) { $script:passed++; Write-Host "ok:   $label" } else { $script:failed++; Write-Host "FAIL: $label$(if ($null -ne $detail) { " -- $detail" })" }
}
function Skip([string] $label, [string] $why) { $script:skipped++; Write-Host "SKIP: $label ($why)" }
# Runs the exe; returns its output lines.
function Img([string[]] $names, [string] $where = 'ImgMod', [string[]] $more = @()) {
    $a = @('--root', $ue4ss, '--where', $where) + @($names | ForEach-Object { '--name', $_ }) + $more
    $lines = @(& $TestExe @a 2>&1 | ForEach-Object { "$_" })
    $script:code = $LASTEXITCODE
    return , $lines
}
# One name, one session: the line must start with $want.
function Expect([string] $label, [string] $nameArg, [string] $want, [string] $where = 'ImgMod', [string[]] $more = @()) {
    $l = Img @($nameArg) $where $more
    Ok ($script:code -eq 0 -and $l.Count -eq 1 -and $l[0].StartsWith($want)) $label ($l -join ' | ')
    return , $l
}

$tmp = Join-Path ([IO.Path]::GetTempPath()) "$name-image-$PID"
if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
$ue4ss = Join-Path $tmp 'ue4ss'
$mod = Join-Path $ue4ss 'Mods\ImgMod'
$img = Join-Path $mod 'img'
$data = Join-Path $ue4ss "$($name)Data"
$downloads = Join-Path $data 'downloads'
$images = Join-Path $data 'images'
$outside = Join-Path $data 'imgtest-out'
try {
    & pwsh -NoProfile -File (Join-Path $repo 'test\SkelTest\img\make.ps1') -Out $img -Cache $downloads | Out-Null
    if ($LASTEXITCODE) { throw 'make.ps1 failed' }
    New-Item -ItemType Directory -Force $outside, (Join-Path $ue4ss 'Mods\Other'), $images | Out-Null
    Copy-Item (Join-Path $img 'ok-64.png') (Join-Path $outside 'x.png')
    Copy-Item (Join-Path $img 'ok-64.png') (Join-Path $ue4ss 'Mods\Other\x.png')
    $cacheLines = Get-Content (Join-Path $img 'cache.txt')
    $okSha = ($cacheLines | Where-Object { $_ -like 'ok *' }) -replace '^ok ', ''
    $badSha = ($cacheLines | Where-Object { $_ -like 'bad *' }) -replace '^bad ', ''

    # ---------------------------------------------------------------- staging is emptied on the first call
    Set-Content (Join-Path $images 'stale.png') 'old'
    New-Item -ItemType Directory -Force (Join-Path $images 'keep') | Out-Null
    $l = Expect 'good: ok-64.png (64x64 RGBA)' 'img/ok-64.png' 'ok 64 64 '
    Ok (-not (Test-Path (Join-Path $images 'stale.png'))) 'staging: a stale file is gone after the first call'
    Ok (Test-Path (Join-Path $images 'keep')) 'staging: a folder in it is left alone'
    $staged = Join-Path $images (($l[0] -split ' ')[3])
    Ok (Test-Path -LiteralPath $staged) 'staging: the copy is <sha256>.png in images' $staged
    if (Test-Path -LiteralPath $staged) {
        $sha = (Get-FileHash -LiteralPath $staged -Algorithm SHA256).Hash.ToLowerInvariant()
        Ok ((Split-Path $staged -Leaf) -eq "$sha.png") 'staging: its name is its own SHA-256'
        Add-Type -AssemblyName System.Drawing
        $b = [Drawing.Bitmap]::new($staged); Ok ($b.Width -eq 64 -and $b.Height -eq 64) 'staging: the copy decodes (System.Drawing) at 64x64'; $b.Dispose()
        Copy-Item -LiteralPath $staged (Join-Path $img 'restaged.png')
        $again = Expect 'staging: the copy checks again' 'img/restaged.png' 'ok 64 64 '
        Ok (($again[0] -split ' ')[3] -eq (Split-Path $staged -Leaf)) 'staging: the canonical copy of the copy is itself'
    }

    # ---------------------------------------------------------------- good files
    Expect 'good: backslash separators' 'img\ok-64.png' 'ok 64 64 ' | Out-Null
    Expect 'good: upper-case .PNG and folder case' 'IMG/OK-64.PNG' 'ok 64 64 ' | Out-Null
    Expect 'good: palette + tRNS, Adam7' 'img/pal-64.png' 'ok 64 64 ' | Out-Null
    Expect 'good: 4-bit grey, Adam7' 'img/grey-64.png' 'ok 64 64 ' | Out-Null
    Expect 'good: IDAT in three chunks' 'img/split-64.png' 'ok 64 64 ' | Out-Null
    $m = Expect 'good: ancillary chunks' 'img/meta-64.png' 'ok 64 64 '
    $mStaged = Join-Path $images (($m[0] -split ' ')[3])
    if (Test-Path -LiteralPath $mStaged) {
        $text = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($mStaged))
        Ok (-not ($text.Contains('tEXt') -or $text.Contains('zTXt') -or $text.Contains('iCCP'))) 'good: the staged copy has no tEXt, zTXt or iCCP'
        Ok (($m[0] -split ' ')[3] -eq ($l[0] -split ' ')[3]) 'good: the same pixels stage to the same copy as ok-64.png'
    }
    Expect 'good: 256x128 with maxPx 1024' 'img/wide-256x128.png' 'ok 256 128 ' 'ImgMod' @('--max-px', '1024') | Out-Null

    # ---------------------------------------------------------------- bounds
    Expect 'bounds: 16x16 by default' 'img/small-16.png' 'fail 16x16 pixels, outside 64 to 512' | Out-Null
    Expect 'bounds: 16x16 with minPx 16' 'img/small-16.png' 'ok 16 16 ' 'ImgMod' @('--min-px', '16') | Out-Null
    Expect 'bounds: 4096x4096' 'img/px-4096.png' 'fail 4096x4096 pixels, outside 64 to 512' | Out-Null
    Expect 'bounds: 4096x4096 with maxPx 2048' 'img/px-4096.png' 'fail 4096x4096 pixels, outside 64 to 2048' 'ImgMod' @('--max-px', '2048') | Out-Null
    Expect 'bounds: 300 KiB by default' 'img/big-300k.png' 'fail larger than 262144 bytes' | Out-Null
    $big = Expect 'bounds: 300 KiB with maxBytes 2097152 (the tEXt is stripped)' 'img/big-300k.png' 'ok 64 64 ' 'ImgMod' @('--max-bytes', '2097152')
    if ($big[0] -like 'ok *') { Ok ((Get-Item (Join-Path $images (($big[0] -split ' ')[3]))).Length -lt 20000) 'bounds: the staged copy of the 300 KiB file is small' }
    Expect 'bounds: 2.5 MiB with maxBytes 2097152' 'img/huge-2_5m.png' 'fail larger than 2097152 bytes' 'ImgMod' @('--max-bytes', '2097152') | Out-Null

    # ---------------------------------------------------------------- bad files
    Expect 'bad: missing' 'img/missing.png' 'fail not found' | Out-Null
    Expect 'bad: missing folder' 'nope/missing.png' 'fail not found' | Out-Null
    Expect 'bad: not a PNG' 'img/not-png.png' 'fail not a PNG' | Out-Null
    Expect 'bad: truncated' 'img/truncated.png' 'fail damaged PNG: truncated' | Out-Null
    Expect 'bad: bad CRC' 'img/bad-crc.png' 'fail damaged PNG: bad CRC in IDAT' | Out-Null
    Expect 'bad: bad zlib' 'img/bad-zlib.png' 'fail damaged PNG: bad zlib data' | Out-Null
    Expect 'bad: short data' 'img/short-data.png' 'fail damaged PNG: less image data than its size needs' | Out-Null
    Expect 'bad: filter byte 5' 'img/bad-filter.png' 'fail damaged PNG: a scanline has a filter byte above 4' | Out-Null
    Expect 'bad: data after the zlib stream' 'img/extra-data.png' 'fail damaged PNG: data after the zlib stream' | Out-Null
    Expect 'bad: data after IEND' 'img/after-iend.png' 'fail damaged PNG: data after IEND' | Out-Null
    Expect 'bad: unknown critical chunk' 'img/unknown-critical.png' 'fail damaged PNG: an unknown critical chunk ABCD' | Out-Null
    Expect 'bad: IDAT not consecutive' 'img/idat-gap.png' "fail damaged PNG: IDAT chunks that aren't consecutive" | Out-Null
    Expect 'bad: PLTE in a grey image' 'img/plte-grey.png' 'fail damaged PNG: PLTE in a grey image' | Out-Null
    Expect 'bad: palette without PLTE' 'img/no-plte.png' 'fail damaged PNG: a palette image without PLTE' | Out-Null
    Expect 'bad: RGB at 4 bits' 'img/bad-depth.png' 'fail damaged PNG: an invalid bit depth / colour type pair' | Out-Null

    # ---------------------------------------------------------------- path rule
    $rel = 'fail not a relative path inside your mod folder'
    foreach ($p in @('../Other/x.png', 'img/../img/ok-64.png', './img/ok-64.png', 'C:\x.png', 'C:x.png', '\\srv\x.png', '/img/ok-64.png', 'img/a.png:s',
                     'img/CON.png', 'img/con', 'img/LPT1.x.png', 'img/aux .png', 'img//a.png', 'img/ok-64.png.', 'img/ok-64.png ', 'img /ok-64.png',
                     'img/ok-64.txt', 'img/.png', 'img/a*.png', 'img/a?.png', "img/a`tb.png", 'img/é.png', '', 'a/b/c/d/e/f/g/h/i.png', ('a' * 237 + '.png'))) {
        Expect "path: '$p'" $p $rel | Out-Null
    }
    Expect 'path: 8 segments' 'a/b/c/d/e/f/g/x.png' 'fail not found' | Out-Null
    Expect 'path: 240 bytes' ('a' * 236 + '.png') 'fail not found' | Out-Null
    New-Item -ItemType Directory -Force (Join-Path $img 'dir.png') | Out-Null
    Expect 'path: a folder' 'img/dir.png' 'fail a folder, not a file' | Out-Null

    # ---------------------------------------------------------------- links
    New-Item -ItemType Junction -Path (Join-Path $img 'junc') -Target $outside | Out-Null
    Expect 'link: through a junction to outside' 'img/junc/x.png' 'fail outside its folder (a link?)' | Out-Null
    $symOk = $true
    try { New-Item -ItemType SymbolicLink -Path (Join-Path $img 'sym.png') -Target (Join-Path $outside 'x.png') -ErrorAction Stop | Out-Null } catch { $symOk = $false }
    if ($symOk) { Expect 'link: a file symlink to outside' 'img/sym.png' 'fail outside its folder (a link?)' | Out-Null }
    else { Skip 'link: a file symlink to outside' 'Windows does not permit creating symbolic links here (Developer Mode or admin)' }
    Copy-Item (Join-Path $img 'ok-64.png') (Join-Path $outside 'h.png')
    New-Item -ItemType HardLink -Path (Join-Path $img 'hard.png') -Target (Join-Path $outside 'h.png') | Out-Null
    Expect 'link: a hard link to a file outside' 'img/hard.png' 'fail a file with more than one hard link' | Out-Null
    Copy-Item (Join-Path $img 'ok-64.png') (Join-Path $img 'own.png')
    New-Item -ItemType HardLink -Path (Join-Path $img 'own2.png') -Target (Join-Path $img 'own.png') | Out-Null
    Expect 'link: two hard links inside the folder' 'img/own2.png' 'fail a file with more than one hard link' | Out-Null
    # The mod folder itself through a junction: files under where it leads are inside.
    New-Item -ItemType Junction -Path (Join-Path $ue4ss 'Mods\JuncMod') -Target $mod | Out-Null
    Expect 'link: a mod folder that is a junction' 'img/ok-64.png' 'ok 64 64 ' 'JuncMod' | Out-Null

    # ---------------------------------------------------------------- the cache
    Expect 'cache: ok' $okSha 'ok 64 64 ' ':cache' | Out-Null
    Expect 'cache: upper-case name' $okSha.ToUpperInvariant() 'ok 64 64 ' ':cache' | Out-Null
    Expect 'cache: name mismatch' $badSha 'fail not the file its name says' ':cache' | Out-Null
    Expect 'cache: not hex' ('g' * 64) 'fail not a cache name (64 hex digits)' ':cache' | Out-Null
    Expect 'cache: 63 digits' ('a' * 63) 'fail not a cache name (64 hex digits)' ':cache' | Out-Null
    Expect 'cache: missing' ('0' * 64) 'fail not found' ':cache' | Out-Null
    Expect 'cache: a path' "../images/$okSha" 'fail not a cache name (64 hex digits)' ':cache' | Out-Null

    # ---------------------------------------------------------------- staging caps (one session)
    $s = Img @('img/ok-64.png', 'img/pal-64.png', 'img/grey-64.png', 'img/ok-64.png') 'ImgMod' @('--max-files', '2')
    Ok ($s.Count -eq 4 -and $s[0] -like 'ok *' -and $s[1] -like 'ok *' -and $s[2] -eq 'fail too many images this session' -and $s[3] -like 'ok *') 'staging: the file cap; a copy already written still works' ($s -join ' | ')
    # The byte cap: just above one ok-64 canonical copy; a second distinct file passes it.
    Img @('img/ok-64.png') 'ImgMod' | Out-Null
    $okCopy = (Get-ChildItem -LiteralPath $images -File | Select-Object -First 1).Length
    $s = Img @('img/ok-64.png', 'img/pal-64.png', 'img/ok-64.png') 'ImgMod' @('--max-stage-bytes', "$($okCopy + 1)")
    Ok ($s.Count -eq 3 -and $s[0] -like 'ok *' -and $s[1] -eq 'fail too many images this session' -and $s[2] -like 'ok *') "staging: the byte cap ($($okCopy + 1) bytes); a copy already written still works" ($s -join ' | ')
    $s = Img @('img/ok-64.png', 'img/meta-64.png', 'img/split-64.png') 'ImgMod'
    Ok ($s.Count -eq 3 -and (@($s | ForEach-Object { ($_ -split ' ')[3] } | Select-Object -Unique)).Count -eq 1) 'staging: one copy for the same pixels in one session' ($s -join ' | ')
    Ok (@(Get-ChildItem -LiteralPath $images -File).Count -eq 1) 'staging: the folder holds that one copy' ((Get-ChildItem -LiteralPath $images -File).Name -join ', ')
    Ok (@(Get-ChildItem -LiteralPath $images -Filter '*.tmp').Count -eq 0) 'staging: no temp file is left'
} finally {
    # Links first, so removing the tree never follows one.
    foreach ($p in @((Join-Path $img 'junc'), (Join-Path $ue4ss 'Mods\JuncMod'), (Join-Path $img 'sym.png'))) {
        if (Test-Path -LiteralPath $p) { (Get-Item -LiteralPath $p -Force).Delete() }
    }
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}
Write-Host "image.tests.ps1: $script:passed passed, $script:failed failed, $script:skipped skipped"
if ($script:failed) { exit 1 }
