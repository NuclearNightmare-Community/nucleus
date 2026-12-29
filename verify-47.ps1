<#
.SYNOPSIS
  Design language ticket 47 (the help line is drawn in the theme's text colour): the story's mechanical checks, one
  PASS/FAIL/SKIP line per step, each step's output under build/verify-47/.
.DESCRIPTION
  Steps: unit (test.ps1), worldhelp (check.ps1 over a VM run's log: -WorldHelpLog, SKIP when not given). The Blueprint
  cook and package are build.ps1. Exit code 1 when any step failed.
.EXAMPLE
  pwsh -NoProfile -File verify-47.ps1 -WorldHelpLog <...>\worldhelp.vm.log
#>
param([string] $WorldHelpLog)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$logs = Join-Path $here 'build\verify-47'
New-Item -ItemType Directory -Force $logs | Out-Null
$failed = 0
function Step([string] $name, [string] $skip, [string[]] $arguments) {
    if ($skip) { Write-Host "SKIP $name ($skip)"; return }
    $log = Join-Path $logs "$name.txt"
    & pwsh -NoProfile -NonInteractive @arguments *> $log
    if ($LASTEXITCODE -eq 0) { Write-Host "PASS $name" } else { Write-Host "FAIL $name (see $log)"; $script:failed++ }
}
Step 'unit' '' @('-File', (Join-Path $here 'test.ps1'))
Step 'worldhelp' $(if ($WorldHelpLog) { '' } else { 'no run log given' }) @('-File', (Join-Path $here 'check.ps1'), '-Log', $WorldHelpLog, '-Scenario', 'worldhelp', '-Target', 'vm')
if ($failed) { exit 1 }
