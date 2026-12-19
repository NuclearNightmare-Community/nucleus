<#
.SYNOPSIS
  Design language v1 story 2 (window zones): one script for the story's mechanical checks, one PASS/FAIL/SKIP line per
  step, each step's output in its own log under build/verify-2/.
.DESCRIPTION
  Steps: unit (test.ps1 -Only lua), luacheck (SKIP without luacheck on PATH), analyzer (PSScriptAnalyzer over this script,
  SKIP without the module), blueprint (build.ps1 -Steps blueprint: the CoreGen compile, the cook and the pack guard; give
  -Template when the map kit's committed copies are behind the generated markers, with -RefreshTemplate on a scratch
  template), package (build.ps1 -Steps native,lua,package, only with -Package), menu and bad-input (check.ps1 over a log of a
  VM run: -MenuLog / -BadInputLog, SKIP when not given). Exit code 1 when any step failed.
.EXAMPLE
  pwsh -NoProfile -File verify-2.ps1
  pwsh -NoProfile -File verify-2.ps1 -Template C:\scratch\tpl -MenuLog <...>\menu.vm.log -BadInputLog <...>\bad-input.vm.log
#>
param(
    [string] $Template,
    [switch] $RefreshTemplate,
    [switch] $Package,
    [string] $MenuLog,
    [string] $BadInputLog
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$logs = Join-Path $here 'build\verify-2'
New-Item -ItemType Directory -Force $logs | Out-Null
$failed = 0

function Step([string] $name, [scriptblock] $body, [string] $skip) {
    if ($skip) { Write-Host "SKIP $name ($skip)"; return }
    $log = Join-Path $logs "$name.txt"
    try {
        $global:LASTEXITCODE = 0 # a stale native exit code must not fail a PowerShell-only step
        & $body *> $log
        if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { throw "exit code $LASTEXITCODE" }
        Write-Host "PASS $name"
    } catch {
        $script:failed++
        Write-Host "FAIL $name ($($_.Exception.Message); see $log)"
    }
}

Push-Location $here
try {
    Step 'unit' { & pwsh -NoProfile -File (Join-Path $here 'test.ps1') -Only lua }
    $lc = Get-Command luacheck -ErrorAction SilentlyContinue
    Step 'luacheck' { & luacheck (Join-Path $here 'lua') (Join-Path $here 'test/unit') } $(if (-not $lc) { 'luacheck is not on PATH' })
    $psa = Get-Module -ListAvailable PSScriptAnalyzer
    Step 'analyzer' {
        $r = Invoke-ScriptAnalyzer -Path (Join-Path $here 'verify-2.ps1') -Severity Error, Warning
        $r | Format-Table -AutoSize | Out-String | Write-Host
        if ($r) { throw "$(@($r).Count) finding(s)" }
    } $(if (-not $psa) { 'PSScriptAnalyzer is not installed' })
    Step 'blueprint' {
        $a = @('-Steps', 'blueprint')
        if ($Template) { $a += @('-Template', $Template) }
        if ($RefreshTemplate) { $a += '-RefreshTemplate' }
        & pwsh -NoProfile -File (Join-Path $here 'build.ps1') @a
    }
    Step 'package' { & pwsh -NoProfile -Command "& '$here\build.ps1' -Steps native,lua,package" } $(if (-not $Package) { 'pass -Package' })
    Step 'menu' { & pwsh -NoProfile -File (Join-Path $here 'check.ps1') -Log $MenuLog -Scenario menu -Target vm } $(if (-not $MenuLog) { 'no -MenuLog' })
    Step 'bad-input' { & pwsh -NoProfile -File (Join-Path $here 'check.ps1') -Log $BadInputLog -Scenario bad-input -Target vm } $(if (-not $BadInputLog) { 'no -BadInputLog' })
} finally { Pop-Location }
if ($failed) { Write-Host "verify-2: $failed step(s) failed"; exit 1 }
Write-Host 'verify-2: all steps passed or skipped'
