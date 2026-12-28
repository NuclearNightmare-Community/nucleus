#Requires -Version 7
<#
.SYNOPSIS
  Release 15 polish story 18: sweeps the pointer over Create World's World Settings tabs in the VM and judges the pixels.
.DESCRIPTION
  Starts `run.ps1 -Scenario createserver -Target vm`, drops tabsweep-hold.txt next to the test dependent (without it the
  scenario does not stop for this script), and for each theme the scenario announces (polar-night, then nightmare) runs a
  capture task on the VM's desktop: the pointer in small steps across the four tabs and back, resting on each tab, across
  CONFIRM WORLD SETTINGS; then arrow-key focus moves and Q/E tab changes, each with a burst of captures. The frames go to
  <workspace>\dumps\<copy>\<name>\tabhover\<Run>\<theme>\ and test\tabhover-judge.py prints one PASS/FAIL line per state
  and writes a contact sheet. The exit code is the judge's (1: a state failed); a run that stops short throws.
  Nothing is clicked here and no Windows prompt is touched; the scenario's own clicks go through run.ps1 as always.
.EXAMPLE
  ./test/tabhover-sweep.ps1 -Instance C:\...\nuclear-nightmare\game-instances\v8.3.8-build27470737 -Run after
  ./test/tabhover-sweep.ps1 -Instance C:\...\game-instances\v8.3.8-build27470737 -Run after -JudgeOnly -Baseline before
#>
param(
    [Parameter(Mandatory)] [string] $Instance,
    [ValidatePattern('^[A-Za-z0-9._-]{1,32}$')] [string] $Run = 'r1',
    [string] $Baseline = '',   # an earlier -Run of the unchanged build: Nightmare's tabs are compared with its frames
    [switch] $JudgeOnly
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot
$name = (Get-Content (Join-Path $repo 'mod.json') -Raw | ConvertFrom-Json).name
$testName = "${name}SkelTest"
$inst = (Resolve-Path $Instance).Path
$root = Split-Path (Split-Path $inst)
$copy = Split-Path $inst -Leaf
$base = Join-Path $root "dumps\$copy\$($name.ToLowerInvariant())\tabhover"
$out = Join-Path $base $Run

function Invoke-Judge {
    $a = @((Join-Path $PSScriptRoot 'tabhover-judge.py'), $out)
    if ($Baseline) { $a += @('--baseline', (Join-Path $base $Baseline)) }
    $a += @('--sheet-tool', (Join-Path $root 'tools\shots\contact-sheet.py'))
    & uv run --with pillow python @a
    $script:judged = $LASTEXITCODE
}
if ($JudgeOnly) { Invoke-Judge; exit $judged }

. (Join-Path $root 'tools\vm\vm-common.ps1')
if (Test-Path $out) { throw "$out exists already; pick another -Run" }
New-Item -ItemType Directory -Force $out | Out-Null
$paths = Get-NNBCopyPaths $copy
$scripts = Join-Path $paths.ModsDir "$testName\Scripts"

# Runs on the VM's desktop (Windows PowerShell 5.1): moves the pointer, posts keys, captures the tab strip.
$capture = @'
param([string] $Tabs, [string] $Btn, [string] $Dir, [string] $Root)
$ErrorActionPreference = 'Stop'
try {
    Add-Type -AssemblyName System.Drawing
    Add-Type -Namespace NNS -Name Win -MemberDefinition @"
[DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(System.IntPtr v);
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(System.IntPtr h);
[DllImport("user32.dll")] public static extern System.IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, System.UIntPtr extra);
[DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
[DllImport("user32.dll")] public static extern void mouse_event(uint flags, int dx, int dy, uint data, System.UIntPtr extra);
[DllImport("user32.dll")] public static extern bool PostMessage(System.IntPtr h, uint msg, System.IntPtr w, System.IntPtr l);
"@
    [void][NNS.Win]::SetProcessDpiAwarenessContext([IntPtr](-4))
    $g = Get-Process -Name 'NuclearNightmare-Win64-Shipping' | Where-Object { $_.Path.StartsWith($Root + '\', [StringComparison]::OrdinalIgnoreCase) -and $_.MainWindowHandle -ne [IntPtr]::Zero } | Select-Object -First 1
    if (-not $g) { throw 'no game window from the dev copy' }
    $h = $g.MainWindowHandle
    if ([NNS.Win]::GetForegroundWindow() -ne $h) {
        [NNS.Win]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero); [NNS.Win]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
        [void][NNS.Win]::SetForegroundWindow($h); Start-Sleep -Milliseconds 300
    }
    if ([NNS.Win]::GetForegroundWindow() -ne $h) { throw 'the game window is not in front' }
    $t = @($Tabs -split ';' | ForEach-Object { , [int[]]($_ -split ',') })
    $b = [int[]]($Btn -split ',')
    $x0 = [Math]::Max(0, $t[0][0] - 20); $y0 = [Math]::Max(0, $t[0][1] - 6)
    $w = $t[3][2] + 20 - $x0; $hh = $t[0][3] + 6 - $y0
    $cy = [int](($t[0][1] + $t[0][3]) / 2); $by = [int](($b[1] + $b[3]) / 2)
    $mid = @($t | ForEach-Object { [int](($_[0] + $_[2]) / 2) })
    $left = $t[0][0] - 15; $right = $t[3][2] + 15
    $script:frames = New-Object System.Collections.ArrayList
    $script:sw = [Diagnostics.Stopwatch]::StartNew()
    $script:cur = @($left, $cy)
    function Shot([string] $phase) {
        $bmp = New-Object System.Drawing.Bitmap $w, $hh
        $gr = [System.Drawing.Graphics]::FromImage($bmp)
        $ms = $script:sw.ElapsedMilliseconds
        $gr.CopyFromScreen($x0, $y0, 0, 0, $bmp.Size)
        $gr.Dispose()
        [void]$script:frames.Add(@($bmp, $ms, $script:cur[0], $script:cur[1], $phase))
    }
    function Go([int] $x, [int] $y, [string] $phase) {
        [void][NNS.Win]::SetCursorPos($x, $y)
        [NNS.Win]::mouse_event(0x0001, 1, 0, 0, [UIntPtr]::Zero); [NNS.Win]::mouse_event(0x0001, -1, 0, 0, [UIntPtr]::Zero)
        $script:cur = @($x, $y)
        Start-Sleep -Milliseconds 8
        Shot $phase
    }
    function Line($ax, $ay, $bx, $byy, $n, [string] $phase) { for ($i = 1; $i -le $n; $i++) { Go ([int]($ax + ($bx - $ax) * $i / $n)) ([int]($ay + ($byy - $ay) * $i / $n)) $phase } }
    function Rest([int] $n, [string] $phase) { for ($i = 0; $i -lt $n; $i++) { Start-Sleep -Milliseconds 10; Shot $phase } }
    function Key([int] $vk, [int] $scan, [int] $ext, [string] $phase) {
        $e = [int64]$ext -shl 24
        [void][NNS.Win]::PostMessage($h, 0x0100, [IntPtr]$vk, [IntPtr]([int64](1 -bor ($scan -shl 16)) -bor $e))
        Rest 2 $phase
        [void][NNS.Win]::PostMessage($h, 0x0101, [IntPtr]$vk, [IntPtr]([int64]0xC0000001 -bor ([int64]$scan -shl 16) -bor $e))
        Rest 18 $phase
    }
    Go $left $cy 'rest'; Rest 20 'rest'
    for ($k = 0; $k -lt 4; $k++) { Go $mid[$k] $cy "on$($k + 1)"; Rest 20 "on$($k + 1)" }
    Go $left $cy 'off'; Rest 15 'off'
    Line $left $cy $right $cy 90 'across'
    Line $right $cy $left $cy 90 'back'
    Line $left $cy $mid[2] $cy 20 'inside'
    for ($i = 1; $i -le 20; $i++) { Go ($mid[2] + ($i % 7) - 3) $cy 'inside' }
    Line $mid[2] $cy $b[0] $by 25 'button'
    Line $b[0] $by $b[2] $by 30 'button'
    Line $b[2] $by $b[2] ($b[1] - 30) 10 'button'
    Go $left $cy 'off'; Rest 20 'off'
    # keyboard focus starts on the first (shown) tab: the scenario put it there
    Key 0x27 0x4D 1 'right-2'; Key 0x27 0x4D 1 'right-3'; Key 0x25 0x4B 1 'left-2'; Key 0x25 0x4B 1 'left-1'
    Key 0x45 0x12 0 'e-2'; Key 0x45 0x12 0 'e-3'; Key 0x51 0x10 0 'q-2'; Key 0x51 0x10 0 'q-1'
    if (Test-Path $Dir) { Remove-Item $Dir -Recurse -Force }
    New-Item -ItemType Directory -Force $Dir | Out-Null
    $csv = New-Object System.Collections.ArrayList
    [void]$csv.Add("meta,$x0,$y0,$($Tabs.Replace(';', '|').Replace(',', ' '))")
    for ($i = 0; $i -lt $script:frames.Count; $i++) {
        $f = $script:frames[$i]
        $f[0].Save((Join-Path $Dir ('f{0:D3}.png' -f $i)), [System.Drawing.Imaging.ImageFormat]::Png); $f[0].Dispose()
        [void]$csv.Add("$i,$($f[1]),$($f[2]),$($f[3]),$($f[4])")
    }
    Set-Content (Join-Path $Dir 'index.csv') $csv
    Compress-Archive -Path (Join-Path $Dir '*') -DestinationPath "$Dir.zip" -Force
    Set-Content "$Dir.result" "ok frames=$($script:frames.Count) ms=$($script:sw.ElapsedMilliseconds)"
} catch { Set-Content "$Dir.result" "fail $($_.Exception.Message)" }
'@

$runArgs = @('-NoProfile', '-File', (Join-Path $repo 'run.ps1'), '-Instance', $inst, '-Scenario', 'createserver', '-Target', 'vm')
$started = (Get-Date).ToUniversalTime()
$proc = Start-Process pwsh -PassThru -WindowStyle Hidden -WorkingDirectory $repo -RedirectStandardOutput (Join-Path $out 'run.txt') -RedirectStandardError (Join-Path $out 'run.err.txt') -ArgumentList $runArgs
$session = $null
$seen = @{}
$held = $false
$modes = 0
try {
    $deadline = (Get-Date).AddMinutes(90)
    while ($modes -lt 2) {
        if ($proc.HasExited) { throw "run.ps1 ended before the sweep finished (see $out\run.txt)" }
        if ((Get-Date) -gt $deadline) { throw 'the sweep timed out' }
        Start-Sleep -Seconds 3
        $lines = @()
        # Only once this run serves a request of its own: until then the VM's game and log may be another run's, which
        # holds the VM lock while this one waits for it.
        if (-not $held -and -not (Select-String -Path (Join-Path $out 'run.txt') -Pattern 'request \d+: ' -Quiet -ErrorAction SilentlyContinue)) { continue }
        try {
            if (-not $session -or $session.State -ne 'Opened') { $session = New-NNBSession }
            # a log written since this run started means the stage is published and the game runs
            $got = Invoke-NNB -Session $session -ArgumentList $paths.UE4SS, $started, $testName -ScriptBlock {
                param($ue4ss, $since, $test)
                $f = Join-Path $ue4ss 'UE4SS.log'
                if ((Test-Path $f) -and (Get-Item $f).LastWriteTimeUtc -gt $since) {
                    [pscustomobject]@{ Test = [bool](Select-String -Path $f -SimpleMatch "[$test]" -Quiet)
                        Lines = @(Select-String -Path $f -Pattern 'TABSWEEP READY ' | ForEach-Object { $_.Line }) }
                }
            }
            if ($got -and $got.Test -and -not $held) {
                Invoke-NNB -Session $session -ArgumentList (Join-Path $scripts 'tabsweep-hold.txt') -ScriptBlock { param($f) Set-Content $f 'hold' }
                $held = $true
                Write-Host 'hold file in place'
            }
            if ($got) { $lines = @($got.Lines) }
        } catch { Write-Host "poll: $($_.Exception.Message)"; $session = $null; continue }
        foreach ($line in $lines) {
            if ($line -notmatch 'TABSWEEP READY (polar-night|nightmare) tabs=([0-9,;]+) btn=([0-9,]+)') { continue }
            $mode = $Matches[1]; $tabs = $Matches[2]; $btn = $Matches[3]
            if ($seen[$mode]) { continue }
            $seen[$mode] = $true
            Write-Host "$mode tabs=$tabs btn=$btn"
            $dir = "C:\nn\_tools\th-$mode"
            Invoke-NNB -Session $session -ArgumentList $capture, $dir -ScriptBlock { param($text, $d) New-Item -ItemType Directory -Force 'C:\nn\_tools' | Out-Null; Set-Content 'C:\nn\_tools\nn-tabhover.ps1' $text -Encoding UTF8; Remove-Item "$d.result", "$d.zip" -ErrorAction SilentlyContinue }
            $a = "--headless `"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe`" -NoProfile -ExecutionPolicy Bypass -File C:\nn\_tools\nn-tabhover.ps1 -Tabs `"$tabs`" -Btn `"$btn`" -Dir `"$dir`" -Root `"$($NNB.CopyRoot)`""
            Start-NNBInteractive -Session $session -TaskName "$($NNB.TaskPrefix)TabHover" -Exe 'C:\Windows\System32\conhost.exe' -Arguments $a
            $r = $null
            $until = (Get-Date).AddSeconds(240)
            while (-not $r -and (Get-Date) -lt $until) { Start-Sleep -Seconds 2; $r = Invoke-NNB -Session $session -ArgumentList "$dir.result" -ScriptBlock { param($f) if (Test-Path $f) { Get-Content $f -Raw } } }
            Write-Host "$mode capture: $r"
            if ("$r" -like 'ok*') {
                Copy-Item -FromSession $session -Path "$dir.zip" -Destination (Join-Path $out "$mode.zip") -Force
                Expand-Archive (Join-Path $out "$mode.zip") (Join-Path $out $mode) -Force
            }
            Invoke-NNB -Session $session -ArgumentList (Join-Path $scripts "tabsweep-done-$mode.txt") -ScriptBlock { param($f) Set-Content $f 'done' }
            if ("$r" -notlike 'ok*') { throw "$mode capture failed: $r" }
            $modes++
        }
    }
    $proc.WaitForExit()
    Write-Host "run.ps1 exit $($proc.ExitCode) (its check lines: $out\run.txt)"
} finally {
    if ($session) { Remove-PSSession $session }
    if (-not $proc.HasExited) { $proc.WaitForExit() } # run.ps1 restores the VM copy itself; never cut it off
}
$vmLog = Join-Path $root "dumps\$copy\$($name.ToLowerInvariant())\createserver.vm.log"
if (Test-Path $vmLog) { Copy-Item $vmLog (Join-Path $out 'ue4ss.log') -Force }
Invoke-Judge
exit $judged
