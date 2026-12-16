<#
.SYNOPSIS
  UI design system story 35 (the emotes window themed in real play): the story's verification, one PASS/FAIL line per step.
.DESCRIPTION
  Each step logs to its own file under -LogDir (default build\verify-ds35\); read a log only when its step fails.
    unit      test.ps1 (every unit test)
    check     check.ps1
    themes    run.ps1 -Scenario themes -Target vm: the VM game is busy now and then (other runs share it), so a run that
              could not start is tried again after a minute, up to -Attempts times; a run that started is judged as it ended
    emotes    the themes log's THPAGE lines: every one OK (the real click opened the page, no worn material left in
              polar-night, the game's back in nightmare, both ways live, the back button, the page opened again), none FAIL,
              and the scenario's END line PASS
  -Instance is the main checkout's game-instances/<copy> (an absolute path).
#>
param(
    [Parameter(Mandatory)] [string] $Instance,
    [string] $LogDir = (Join-Path $PSScriptRoot '..\build\verify-ds35'),
    [int] $Attempts = 12,
    [switch] $SkipRun
)
$ErrorActionPreference = 'Continue'
$mod = Split-Path $PSScriptRoot
New-Item -ItemType Directory -Force $LogDir | Out-Null
$results = @()
function Step([string] $name, [scriptblock] $body) {
    $log = Join-Path $LogDir "$name.log"
    try { & $body *>&1 | Out-File -LiteralPath $log -Encoding utf8; $ok = ($LASTEXITCODE -eq 0 -or $null -eq $LASTEXITCODE) } catch { "$_" | Out-File -LiteralPath $log -Encoding utf8 -Append; $ok = $false }
    $script:results += [pscustomobject]@{ Name = $name; Ok = $ok }
    Write-Host ("{0} {1} ({2})" -f ($(if ($ok) { 'PASS' } else { 'FAIL' })), $name, $log)
}
Step 'unit' { & (Join-Path $mod 'test.ps1') }
Step 'check' { & (Join-Path $mod 'check.ps1') }
if (-not $SkipRun) {
    $runLog = Join-Path $LogDir 'themes-run.log'
    Step 'themes' {
        $launched = $false
        for ($i = 1; $i -le $Attempts -and -not $launched; $i++) {
            try { & (Join-Path $mod 'run.ps1') -Instance $Instance -Scenario themes -Target vm *>&1 | Tee-Object -FilePath $runLog | Out-Null } catch { "$_" | Add-Content -LiteralPath $runLog }
            $launched = Select-String -Path $runLog -Pattern '^--- checks \(themes\)' -Quiet
            if (-not $launched) { "attempt ${i}: the VM run did not reach its checks (the VM is shared: busy, or its game was closed by another run); trying again in a minute"; Start-Sleep 60 }
        }
        if (-not $launched) { throw 'the VM run never started' }
        $global:LASTEXITCODE = 0
        if (-not (Select-String -Path $runLog -Pattern '^--- checks \(themes\)' -Quiet)) { throw 'the run did not reach its check' }
        if (Select-String -Path $runLog -Pattern 'check\(s\) failed' -Quiet) { throw 'check.ps1 reported failed checks' }
    }
    Step 'emotes' {
        $inst = (Resolve-Path $Instance).Path
        $log = Join-Path (Split-Path (Split-Path $inst)) "dumps\$(Split-Path $inst -Leaf)\polar-night\themes.vm.log"
        $lines = Select-String -Path $log -Pattern 'THPAGE' | ForEach-Object { $_.Line }
        $lines | Select-Object -Last 60
        $ok = ($lines | Where-Object { $_ -match '\] OK THPAGE(THEME|LIVE)?' }).Count
        $bad = ($lines | Where-Object { $_ -match '\] FAIL THPAGE' }).Count
        $end = Select-String -Path $log -Pattern 'END result=PASS' -Quiet
        "ok=$ok fail=$bad end=$end"
        if ($ok -lt 14 -or $bad -gt 0 -or -not $end) { throw "emotes: $ok OK, $bad FAIL, END pass=$end" }
        $global:LASTEXITCODE = 0
    }
}
$failed = @($results | Where-Object { -not $_.Ok }).Count
Write-Host ("{0}: {1} step(s), {2} failed" -f ($(if ($failed -eq 0) { 'ALL PASS' } else { 'FAIL' })), $results.Count, $failed)
exit ([int]($failed -gt 0))
