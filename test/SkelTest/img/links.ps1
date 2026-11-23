<#
.SYNOPSIS
  Makes the link fixtures of core story 50's image scenario in an installed copy (deploy.ps1 -Scenario image on the
  host; in the VM run.ps1 runs this text inside the VM after publish, since links don't survive the copy there).
.DESCRIPTION
  In <Ue4ss>\<Core>Data\imgtest-out\ (a test-only folder outside the test dependent's mod folder): x.png and h.png
  (copies of the fixture ok-64.png). In <Ue4ss>\Mods\<Core>SkelTest\img\: a junction junc\ -> imgtest-out, a file
  symbolic link sym.png -> imgtest-out\x.png (skipped when Windows doesn't permit one) and a hard link hard.png ->
  imgtest-out\h.png. links.txt there lists the links made, one per line (the scenario skips a row whose link is missing).
  Every target is test data the run removes again, so a clean-up that follows a link harms nothing else.
  Windows PowerShell 5.1 and PowerShell 7. Prints one line naming the links made.
#>
param([Parameter(Mandatory)] [string] $Ue4ss, [Parameter(Mandatory)] [string] $Core)
$ErrorActionPreference = 'Stop'
$img = Join-Path $Ue4ss "Mods\$($Core)SkelTest\img"
$out = Join-Path $Ue4ss "$($Core)Data\imgtest-out"
if (-not (Test-Path -LiteralPath (Join-Path $img 'ok-64.png'))) { throw "links.ps1: $img\ok-64.png is missing (make.ps1 first)" }
New-Item -ItemType Directory -Force $out | Out-Null
Copy-Item -LiteralPath (Join-Path $img 'ok-64.png') (Join-Path $out 'x.png') -Force
Copy-Item -LiteralPath (Join-Path $img 'ok-64.png') (Join-Path $out 'h.png') -Force
$made = @()
foreach ($l in @(@{ Name = 'junc'; Path = 'junc'; Type = 'Junction'; Target = $out },
                 @{ Name = 'sym'; Path = 'sym.png'; Type = 'SymbolicLink'; Target = (Join-Path $out 'x.png') },
                 @{ Name = 'hard'; Path = 'hard.png'; Type = 'HardLink'; Target = (Join-Path $out 'h.png') })) {
    $p = Join-Path $img $l.Path
    if (Test-Path -LiteralPath $p) { (Get-Item -LiteralPath $p -Force).Delete() }
    try { New-Item -ItemType $l.Type -Path $p -Target $l.Target -ErrorAction Stop | Out-Null; $made += $l.Name } catch { }
}
Set-Content -LiteralPath (Join-Path $img 'links.txt') ($made -join "`n") -NoNewline
"image links in $img`: $(if ($made) { $made -join ', ' } else { 'none' })"
