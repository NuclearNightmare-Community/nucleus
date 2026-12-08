<#
.SYNOPSIS
  Makes a contact sheet (one PNG, a labelled grid) from screenshots: game update V8.3.3 story 75's items scenario shots.
.EXAMPLE
  ./contact-sheet.ps1 -Dir <dumps>\v8.3.3-build27145386\vm -Out items-sheet.png
#>
param(
    [Parameter(Mandatory)] [string] $Dir,
    [Parameter(Mandatory)] [string] $Out,
    [string[]] $Labels = @('items-a-spawned', 'items-a-after', 'items-b-markers-1', 'items-b-direct-1', 'items-b-markers-2', 'items-b-direct-2', 'items-b-markers-3', 'items-b-direct-3', 'items-b-after'),
    [string] $Prefix = 'sp-',
    # Appended to each caption (the items photos: 'left: marker, right: direct').
    [string] $Suffix = '',
    [int] $Columns = 2,
    [int] $Width = 960,
    # The game's window inside the VM desktop screenshot (x, y, width, height in source pixels); 0 0 0 0 keeps the whole screen.
    [int[]] $Crop = @(214, 140, 856, 490)
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$imgs = foreach ($l in $Labels) {
    $f = Join-Path $Dir "$Prefix$l.png"
    if (Test-Path -LiteralPath $f) { [pscustomobject]@{ Label = $l; Path = $f } } else { Write-Host "SKIP missing $f" }
}
if (-not $imgs) { throw 'no screenshots found' }
$first = [System.Drawing.Image]::FromFile($imgs[0].Path)
$cw = if ($Crop[2] -gt 0) { $Crop[2] } else { $first.Width }
$ch = if ($Crop[3] -gt 0) { $Crop[3] } else { $first.Height }
$h = [int]($Width * $ch / $cw)
$first.Dispose()
$rows = [math]::Ceiling($imgs.Count / $Columns)
$cap = 28
$bmp = New-Object System.Drawing.Bitmap ($Width * $Columns), (($h + $cap) * $rows)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.Clear([System.Drawing.Color]::FromArgb(24, 24, 24))
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$font = New-Object System.Drawing.Font('Consolas', 14)
$i = 0
foreach ($e in $imgs) {
    $x = ($i % $Columns) * $Width
    $y = [math]::Floor($i / $Columns) * ($h + $cap)
    $im = [System.Drawing.Image]::FromFile($e.Path)
    $dst = New-Object System.Drawing.Rectangle $x, ($y + $cap), $Width, $h
    $src = if ($Crop[2] -gt 0) { New-Object System.Drawing.Rectangle $Crop[0], $Crop[1], $Crop[2], $Crop[3] } else { New-Object System.Drawing.Rectangle 0, 0, $im.Width, $im.Height }
    $g.DrawImage($im, $dst, $src, [System.Drawing.GraphicsUnit]::Pixel)
    $im.Dispose()
    $g.DrawString(($e.Label + $Suffix), $font, [System.Drawing.Brushes]::White, $x + 6, $y + 3)
    $i++
}
$g.Dispose()
$bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
Write-Host "contact sheet: $Out ($($imgs.Count) shots)"
