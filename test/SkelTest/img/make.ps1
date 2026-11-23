<#
.SYNOPSIS
  Generates the PNG fixtures of core story 50 (images from files): our own generated pictures, never game assets.
.DESCRIPTION
  Writes into -Out (default: this folder) good and bad PNGs, built here byte by byte (PNG chunks, CRC-32, zlib through
  .NET's ZLibStream), so nothing binary is committed:
    good  ok-64.png (64x64 RGBA), pal-64.png (64x64 palette + tRNS, Adam7 interlaced), grey-64.png (64x64 4-bit grey,
          interlaced), wide-256x128.png (RGB), small-16.png (16x16 RGBA), split-64.png (64x64, IDAT in 3 chunks),
          meta-64.png (64x64 with tEXt/zTXt/iCCP-like ancillary chunks, stripped from the staged copy)
    bad   not-png.png, truncated.png, bad-crc.png, bad-zlib.png, short-data.png, bad-filter.png, extra-data.png (bytes
          after the zlib stream), after-iend.png, unknown-critical.png, idat-gap.png (IDAT, tEXt, IDAT), plte-grey.png,
          no-plte.png (palette without PLTE), bad-depth.png (RGB 4-bit), big-300k.png (64x64 + 300 KiB tEXt: over the
          default 256 KiB, fine with maxBytes = 2097152), huge-2_5m.png (2.5 MiB), px-4096.png (4096x4096 1-bit grey)
  With -Cache <folder> it also writes the download-cache fixtures there: <sha256>.png of cache-64.png (64x64 RGBA) and
  a file named after another hash (its SHA-256 isn't its name), and cache.txt in -Out: "ok <sha>" and "bad <sha>".
  Deterministic for a given .NET version. The test dependent's image scenario reads them (deploy.ps1 -Scenario image
  runs this into the installed copy); native/test/image.tests.ps1 runs it into a temp folder.
.EXAMPLE
  pwsh -NoProfile -File test/SkelTest/img/make.ps1 -Out $env:TEMP\img -Cache $env:TEMP\downloads
#>
param([string] $Out = $PSScriptRoot, [string] $Cache)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $Out | Out-Null

# ---------------------------------------------------------------- PNG pieces
if (-not ('NucleusImgCrc' -as [type])) {
    Add-Type -TypeDefinition @'
public static class NucleusImgCrc {
    static readonly uint[] T = Make();
    static uint[] Make() { var t = new uint[256]; for (uint n = 0; n < 256; n++) { uint c = n; for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xEDB88320u ^ (c >> 1) : c >> 1; t[n] = c; } return t; }
    public static uint Of(byte[] b) { uint c = 0xFFFFFFFFu; foreach (var x in b) c = T[(c ^ x) & 0xFF] ^ (c >> 8); return c ^ 0xFFFFFFFFu; }
}
'@
}
function Get-Crc([byte[]] $b) { [NucleusImgCrc]::Of($b) }
function BE32([uint32] $v) { [byte[]]@((($v -shr 24) -band 0xFF), (($v -shr 16) -band 0xFF), (($v -shr 8) -band 0xFF), ($v -band 0xFF)) }
function Chunk([string] $type, [byte[]] $data, [switch] $BadCrc) {
    if ($null -eq $data) { $data = [byte[]]@() }
    $td = [byte[]]([Text.Encoding]::ASCII.GetBytes($type) + $data)
    $crc = Get-Crc $td
    if ($BadCrc) { $crc = [uint32]($crc -bxor 1) }
    return [byte[]]((BE32 ([uint32]$data.Length)) + $td + (BE32 $crc))
}
$sig = [byte[]]@(0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A)
function Ihdr([int] $w, [int] $h, [int] $depth, [int] $colour, [int] $interlace = 0) {
    Chunk 'IHDR' ([byte[]]((BE32 $w) + (BE32 $h) + @([byte]$depth, [byte]$colour, 0, 0, [byte]$interlace)))
}
function Zlib([byte[]] $raw) {
    $ms = [IO.MemoryStream]::new()
    $z = [IO.Compression.ZLibStream]::new($ms, [IO.Compression.CompressionLevel]::Optimal, $true)
    $z.Write($raw, 0, $raw.Length); $z.Dispose()
    return $ms.ToArray()
}
function Save([string] $name, [byte[]] $bytes) { [IO.File]::WriteAllBytes((Join-Path $Out $name), $bytes) }

# Raw scanlines (filter 0) for an image whose pixel (x, y) is px(x, y) -> samples; Adam7 when interlaced.
function Raw([int] $w, [int] $h, [int] $depth, [int] $ch, [scriptblock] $px, [bool] $interlaced) {
    $passes = [Collections.Generic.List[int[]]]::new()
    if ($interlaced) { foreach ($p in @(@(0,0,8,8), @(4,0,8,8), @(0,4,4,8), @(2,0,4,4), @(0,2,2,4), @(1,0,2,2), @(0,1,1,2))) { $passes.Add([int[]]$p) } }
    else { $passes.Add([int[]]@(0, 0, 1, 1)) }
    $out = [Collections.Generic.List[byte]]::new()
    foreach ($p in $passes) {
        $xs = @(for ($x = $p[0]; $x -lt $w; $x += $p[2]) { $x })
        if (-not $xs.Count) { continue }
        for ($y = $p[1]; $y -lt $h; $y += $p[3]) {
            $out.Add(0)
            if ($depth -lt 8) {
                $acc = 0; $bits = 0
                foreach ($x in $xs) {
                    $acc = ($acc -shl $depth) -bor ((& $px $x $y)[0] -band ((1 -shl $depth) - 1)); $bits += $depth
                    if ($bits -eq 8) { $out.Add([byte]$acc); $acc = 0; $bits = 0 }
                }
                if ($bits -gt 0) { $out.Add([byte](($acc -shl (8 - $bits)) -band 0xFF)) }
            } else {
                foreach ($x in $xs) { foreach ($s in (& $px $x $y)) { $out.Add([byte]$s) } }
            }
        }
    }
    return $out.ToArray()
}
function Png([int] $w, [int] $h, [int] $depth, [int] $colour, [byte[]] $raw, [int] $interlace = 0, [byte[]] $before = @(), [byte[]] $after = @()) {
    [byte[]]($sig + (Ihdr $w $h $depth $colour $interlace) + $before + (Chunk 'IDAT' (Zlib $raw)) + $after + (Chunk 'IEND'))
}

# ---------------------------------------------------------------- pictures (our own: gradients, rings, a frame)
$rgba = { param($x, $y) $d = [math]::Sqrt(($x - 31.5) * ($x - 31.5) + ($y - 31.5) * ($y - 31.5)); $a = if ($d -lt 30) { 255 } else { 0 }
          if ($x -lt 3 -or $y -lt 3 -or $x -gt 60 -or $y -gt 60) { $a = 255 }
          @([int](40 + $x * 3), [int](220 - $y * 2), [int](120 + [math]::Floor($d * 4) % 120), $a) }
$okRaw = Raw 64 64 8 4 $rgba $false
$ok = Png 64 64 8 6 $okRaw
Save 'ok-64.png' $ok

$cacheRaw = Raw 64 64 8 4 { param($x, $y) @([int](255 - $x * 3), [int](60 + $y * 2), 200, 255) } $false
$cachePng = Png 64 64 8 6 $cacheRaw
Save 'cache-64.png' $cachePng

$plte = [Collections.Generic.List[byte]]::new()
for ($i = 0; $i -lt 16; $i++) { $plte.Add([byte]($i * 16)); $plte.Add([byte](255 - $i * 12)); $plte.Add([byte](80 + $i * 8)) }
$trns = [byte[]](@(0) + @(for ($i = 1; $i -lt 16; $i++) { 255 }))
$palRaw = Raw 64 64 8 1 { param($x, $y) @([int](([math]::Floor($x / 8) + [math]::Floor($y / 8)) % 16)) } $true
Save 'pal-64.png' (Png 64 64 8 3 $palRaw 1 ([byte[]]((Chunk 'PLTE' $plte.ToArray()) + (Chunk 'tRNS' $trns))))

$greyRaw = Raw 64 64 4 1 { param($x, $y) @([int](($x + $y) % 16)) } $true
Save 'grey-64.png' (Png 64 64 4 0 $greyRaw 1)

$wideRaw = Raw 256 128 8 3 { param($x, $y) @([int]$x, [int]($y * 2), [int](($x + $y) % 256)) } $false
Save 'wide-256x128.png' (Png 256 128 8 2 $wideRaw)

$smallRaw = Raw 16 16 8 4 { param($x, $y) @([int]($x * 16), [int]($y * 16), 128, 255) } $false
Save 'small-16.png' (Png 16 16 8 6 $smallRaw)

$okZ = Zlib $okRaw
$third = [int]($okZ.Length / 3)
Save 'split-64.png' ([byte[]]($sig + (Ihdr 64 64 8 6) + (Chunk 'IDAT' $okZ[0..($third - 1)]) + (Chunk 'IDAT' $okZ[$third..(2 * $third - 1)]) +
    (Chunk 'IDAT' $okZ[(2 * $third)..($okZ.Length - 1)]) + (Chunk 'IEND')))
$text = [Text.Encoding]::ASCII.GetBytes("Comment`0generated by make.ps1")
Save 'meta-64.png' (Png 64 64 8 6 $okRaw 0 ([byte[]]((Chunk 'tEXt' $text) + (Chunk 'iCCP' ([byte[]](@(0x70, 0x00, 0x00) + (Zlib ([byte[]]::new(64)))))))) ([byte[]](Chunk 'zTXt' ([byte[]](@(0x6B, 0x00, 0x00) + (Zlib ([Text.Encoding]::ASCII.GetBytes('x'))))))))

# ---------------------------------------------------------------- bad ones
Save 'not-png.png' ([Text.Encoding]::ASCII.GetBytes("This is not a PNG file.`n"))
Save 'truncated.png' ([byte[]]$ok[0..([int]($ok.Length / 2))])
Save 'bad-crc.png' ([byte[]]($sig + (Ihdr 64 64 8 6) + (Chunk 'IDAT' $okZ -BadCrc) + (Chunk 'IEND')))
# A zlib header, then a final deflate block of the reserved type 3 (invalid), then filler.
$garbage = [byte[]](@(0x78, 0x9C, 0x07) + @(for ($i = 0; $i -lt 200; $i++) { [byte](($i * 37 + 11) % 256) }))
Save 'bad-zlib.png' ([byte[]]($sig + (Ihdr 64 64 8 6) + (Chunk 'IDAT' $garbage) + (Chunk 'IEND')))
Save 'short-data.png' (Png 64 64 8 6 ([byte[]]$okRaw[0..($okRaw.Length - 1 - 257)]))
$badFilter = [byte[]]$okRaw.Clone(); $badFilter[257 * 10] = 5
Save 'bad-filter.png' (Png 64 64 8 6 $badFilter)
Save 'extra-data.png' ([byte[]]($sig + (Ihdr 64 64 8 6) + (Chunk 'IDAT' ([byte[]]($okZ + @(1, 2, 3)))) + (Chunk 'IEND')))
Save 'after-iend.png' ([byte[]]($ok + @(0, 0, 0, 0)))
Save 'unknown-critical.png' (Png 64 64 8 6 $okRaw 0 ([byte[]](Chunk 'ABCD' ([byte[]]@(1, 2, 3)))))
Save 'idat-gap.png' ([byte[]]($sig + (Ihdr 64 64 8 6) + (Chunk 'IDAT' $okZ[0..($third - 1)]) + (Chunk 'tEXt' $text) +
    (Chunk 'IDAT' $okZ[$third..($okZ.Length - 1)]) + (Chunk 'IEND')))
Save 'plte-grey.png' (Png 64 64 4 0 $greyRaw 1 ([byte[]](Chunk 'PLTE' $plte.ToArray())))
Save 'no-plte.png' (Png 64 64 8 3 $palRaw 1)
Save 'bad-depth.png' ([byte[]]($sig + (Ihdr 64 64 4 2) + (Chunk 'IDAT' $okZ) + (Chunk 'IEND')))
Save 'big-300k.png' (Png 64 64 8 6 $okRaw 0 ([byte[]](Chunk 'tEXt' ([byte[]]([Text.Encoding]::ASCII.GetBytes("Comment`0") + [byte[]]::new(300 * 1024))))))
Save 'huge-2_5m.png' (Png 64 64 8 6 $okRaw 0 ([byte[]](Chunk 'tEXt' ([byte[]]([Text.Encoding]::ASCII.GetBytes("Comment`0") + [byte[]]::new(2560 * 1024))))))
$bigRaw = [byte[]]::new(4096 * 513) # 4096 rows of filter 0 + 512 zero bytes (1-bit grey)
Save 'px-4096.png' (Png 4096 4096 1 0 $bigRaw)

# ---------------------------------------------------------------- the download cache
if ($Cache) {
    New-Item -ItemType Directory -Force $Cache | Out-Null
    $sha = [Security.Cryptography.SHA256]::HashData($cachePng)
    $okSha = ([BitConverter]::ToString($sha) -replace '-', '').ToLowerInvariant()
    [IO.File]::WriteAllBytes((Join-Path $Cache "$okSha.png"), $cachePng)
    $other = [Security.Cryptography.SHA256]::HashData([Text.Encoding]::ASCII.GetBytes('not this file'))
    $badSha = ([BitConverter]::ToString($other) -replace '-', '').ToLowerInvariant()
    [IO.File]::WriteAllBytes((Join-Path $Cache "$badSha.png"), $cachePng)
    Set-Content -LiteralPath (Join-Path $Out 'cache.txt') "ok $okSha`nbad $badSha" -NoNewline
}
Write-Host "make.ps1: fixtures in $Out$(if ($Cache) { " and $Cache" })"
