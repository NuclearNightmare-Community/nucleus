# Shared by types/generate.ps1 and test/unit/api_docs_test.ps1: finds the workspace's tools/api-docs (story 1 of the API
# docs spec). NN_API_DOCS_TOOLS names the folder directly (a worktree of the workspace); otherwise it is found from this
# repo's place under the workspace's mods/ folder, like build.ps1's Find-WorkspaceTool. Returns $null when absent.
function Find-ApiDocsTools([string] $repo) {
    if ($env:NN_API_DOCS_TOOLS) { if (Test-Path -LiteralPath (Join-Path $env:NN_API_DOCS_TOOLS 'check.ps1')) { return $env:NN_API_DOCS_TOOLS } else { return $null } }
    $c = & git -C $repo rev-parse --path-format=absolute --git-common-dir 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $c) { return $null }
    $mods = Split-Path (Split-Path ([IO.Path]::GetFullPath("$c".Trim())))
    if (-not $mods -or (Split-Path $mods -Leaf) -cne 'mods') { return $null }
    $d = Join-Path (Split-Path $mods) 'tools/api-docs'
    if (Test-Path -LiteralPath (Join-Path $d 'check.ps1')) { $d } else { $null }
}
