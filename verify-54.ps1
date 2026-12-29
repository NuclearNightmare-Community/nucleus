<#
.SYNOPSIS
  Design language ticket 54 (text and icon shadows): the story's mechanical checks, one PASS/FAIL/SKIP line per step,
  each step's output under build/verify-54/.
.DESCRIPTION
  Steps: unit (test.ps1), shadow / bad-input / image (check.ps1 over a VM run's log: -ShadowLog / -BadInputLog /
  -ImageLog, SKIP when not given). The Blueprint cook and package are build.ps1. Exit code 1 when any step failed.
.EXAMPLE
  pwsh -NoProfile -File verify-54.ps1 -ShadowLog <...>\shadow.vm.log -BadInputLog <...>\bad-input.vm.log -ImageLog <...>\image.vm.log
#>
param([string] $ShadowLog, [string] $BadInputLog, [string] $ImageLog)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$logs = Join-Path $here 'build\verify-54'
New-Item -ItemType Directory -Force $logs | Out-Null
$failed = 0
function Step([string] $name, [string] $skip, [string[]] $arguments) {
    if ($skip) { Write-Host "SKIP $name ($skip)"; return }
    $log = Join-Path $logs "$name.txt"
    & pwsh -NoProfile -NonInteractive @arguments *> $log
    if ($LASTEXITCODE -eq 0) { Write-Host "PASS $name" } else { Write-Host "FAIL $name (see $log)"; $script:failed++ }
}
Step 'unit' '' @('-File', (Join-Path $here 'test.ps1'))
foreach ($r in @(@('shadow', $ShadowLog), @('bad-input', $BadInputLog), @('image', $ImageLog))) {
    $name, $runLog = $r
    Step $name $(if ($runLog) { '' } else { 'no run log given' }) @('-File', (Join-Path $here 'check.ps1'), '-Log', $runLog, '-Scenario', $name, '-Target', 'vm')
}
if ($failed) { exit 1 }
