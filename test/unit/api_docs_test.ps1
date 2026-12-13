# API docs story 2: every public function the manifest (api.json) lists is annotated (the workspace's tools/api-docs/check.ps1,
# pinned LuaLS) and types/nucleus.d.lua is what types/generate.ps1 makes from the annotations. Skips, with one SKIP line,
# when the workspace tools or the pinned LuaLS zip are missing and NN_CI=1 (CI and a release clone have neither).
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $here 'types/api-tools.ps1')
$tools = Find-ApiDocsTools $here
if (-not $tools) { Write-Host 'SKIP api_docs_test: the workspace tools/api-docs was not found'; exit 0 }
$fail = 0
$o = & pwsh -NoProfile -NonInteractive -File (Join-Path $tools 'check.ps1') -Root (Join-Path $here 'lua/pkg') -Public (Join-Path $here 'api.json') 2>&1
$code = $LASTEXITCODE
$o | ForEach-Object { Write-Host "$_" }
if ($code -eq 2 -and $env:NN_CI) { Write-Host 'SKIP api_docs_test: no pinned LuaLS zip (NN_CI=1)'; exit 0 }
if ($code -ne 0) { Write-Host "FAIL api_docs_test: check.ps1 exited $code"; $fail++ }
else {
    $o = & pwsh -NoProfile -NonInteractive -File (Join-Path $here 'types/generate.ps1') -Check 2>&1
    $o | ForEach-Object { Write-Host "$_" }
    if ($LASTEXITCODE -ne 0) { Write-Host "FAIL api_docs_test: generate.ps1 -Check exited $LASTEXITCODE"; $fail++ }
}
if ($fail) { exit 1 }
Write-Host 'PASS api_docs_test'
