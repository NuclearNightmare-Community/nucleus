<#
.SYNOPSIS
  Ticket 56 checks that need no game: one PASS/FAIL/SKIP line per step, each step logged to its own file.
#>
$ErrorActionPreference = 'Continue'
$here = $PSScriptRoot
$logs = Join-Path $here 'build\logs\verify-56'
New-Item -ItemType Directory -Force $logs | Out-Null
$failed = 0
function Invoke-Step([string] $Name, [scriptblock] $Body) {
    $log = Join-Path $logs "$Name.log"
    $global:LASTEXITCODE = 0
    try { & $Body *> $log; $ok = $LASTEXITCODE -eq 0 } catch { $_ | Out-File -Append $log; $ok = $false }
    if ($ok) { Write-Host "PASS $Name" } else { $script:failed++; Write-Host "FAIL $Name ($log)" }
}
Push-Location $here
try {
    Invoke-Step 'unit' { pwsh -NoProfile -File test.ps1 }
    Invoke-Step 'lua-package' { pwsh -NoProfile -Command './build.ps1 -Steps lua,package' }
    Invoke-Step 'no-mod-manager-change' {
        $root = (git rev-parse --path-format=absolute --git-common-dir) | Split-Path | Split-Path | Split-Path
        $d = git -C (Join-Path $root 'mods\mod-manager') status --porcelain -uno
        if ($d) { $d; $global:LASTEXITCODE = 1 }
    }
    Invoke-Step 'no-version-change' { git diff --exit-code f5224fe -- mod.json }
    Invoke-Step 'changes-fragment' { if (-not (Select-String -Quiet -Path changes\design-language-56.md -Pattern '^For players:')) { $global:LASTEXITCODE = 1 } }
    Invoke-Step 'whitespace' { git diff --check f5224fe }
} finally { Pop-Location }
exit $failed
