<#
.SYNOPSIS
  Design language ticket 55 (a drop-down in a window opened during a match opens its list): the story's mechanical
  checks, one PASS/FAIL/SKIP line per step, each step's output under build/verify-55/.
.DESCRIPTION
  Steps: unit (test.ps1), winmatch / bad-input (check.ps1 over a VM run's log: -WinMatchLog / -BadInputLog, SKIP when not
  given). The Blueprint cook and package are build.ps1. Exit code 1 when any step failed.
.EXAMPLE
  pwsh -NoProfile -File verify-55.ps1 -WinMatchLog <...>\winmatch.vm.log -BadInputLog <...>\bad-input.vm.log
#>
param([string] $WinMatchLog, [string] $BadInputLog)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$logs = Join-Path $here 'build\verify-55'
New-Item -ItemType Directory -Force $logs | Out-Null
$failed = 0
function Step([string] $name, [string] $skip, [string[]] $arguments) {
    if ($skip) { Write-Host "SKIP $name ($skip)"; return }
    $log = Join-Path $logs "$name.txt"
    & pwsh -NoProfile -NonInteractive @arguments *> $log
    if ($LASTEXITCODE -eq 0) { Write-Host "PASS $name" } else { Write-Host "FAIL $name (see $log)"; $script:failed++ }
}
Step 'unit' '' @('-File', (Join-Path $here 'test.ps1'))
foreach ($r in @(@('winmatch', $WinMatchLog), @('bad-input', $BadInputLog))) {
    $name, $runLog = $r
    Step $name $(if ($runLog) { '' } else { 'no run log given' }) @('-File', (Join-Path $here 'check.ps1'), '-Log', $runLog, '-Scenario', $name, '-Target', 'vm')
}
if ($failed) { exit 1 }
