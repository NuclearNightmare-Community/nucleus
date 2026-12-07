<#
.SYNOPSIS
  Release scripts story 2: build.ps1's dev stamp wiring. The stamp goes into the staged package copy only, and only when the
  workspace's tools/release/dev-stamp.ps1 is found from the repo's git common dir; a clone outside the workspace (CI, the
  release script's clone) builds unstamped. The stamp tool itself is tested in the workspace (tools/release/tests/run-version-tests.ps1).
#>
$ErrorActionPreference = 'Stop'
$here = Split-Path (Split-Path $PSScriptRoot)
$script:fail = 0
function Ok([bool] $c, [string] $name) { if ($c) { Write-Host "PASS $name" } else { $script:fail++; Write-Host "FAIL $name" } }

$src = Get-Content (Join-Path $here 'build.ps1') -Raw
Ok ($src -match 'Find-WorkspaceTool \$here ''dev-stamp\.ps1''') 'build.ps1 looks the stamp tool up from the repo'
Ok ($src -match '-ModJson \$stagedJson') 'build.ps1 stamps the staged package copy'
Ok ($src -notmatch '-ModJson \(Join-Path \$here ''mod\.json''\)' -and $src -notmatch '\$here ''mod\.json''\) -Value') 'build.ps1 never stamps the repo''s own mod.json'
Ok ($src -match 'devBuild' -and $src -match 'version\.lua') 'build.ps1 stamps the generated version.lua of a dev build too'
Ok ($src -match '-DCORE_VERSION=\$buildVersion' -and $src -notmatch '-DCORE_VERSION=\$version') 'build.ps1 compiles the native part with the stamped version (core refuses a DLL and a version.lua that disagree)'

# Find-WorkspaceTool, extracted from build.ps1 and run on fixture layouts.
$ast = [System.Management.Automation.Language.Parser]::ParseInput($src, [ref]$null, [ref]$null)
$fn = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Find-WorkspaceTool' }, $true) | Select-Object -First 1
Ok ($null -ne $fn) 'build.ps1 defines Find-WorkspaceTool'
if ($fn) {
    . ([scriptblock]::Create($fn.Extent.Text))
    $tmp = Join-Path ([IO.Path]::GetTempPath()) "nuc-devstamp-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
    try {
        $ws = Join-Path $tmp 'ws'
        $repo = Join-Path $ws 'mods/Nucleus'
        New-Item -ItemType Directory -Force $repo, (Join-Path $ws 'tools/release') | Out-Null
        Set-Content (Join-Path $ws 'tools/release/dev-stamp.ps1') '# stub'
        & git -C $repo init -q -b main 2>&1 | Out-Null
        & git -C $repo -c user.name=t -c user.email=t@example.org commit -q --allow-empty -m init 2>&1 | Out-Null
        $found = Find-WorkspaceTool $repo 'dev-stamp.ps1'
        Ok ($found -and (Split-Path $found -Leaf) -eq 'dev-stamp.ps1') 'found from the mod repo inside a workspace'
        & git -C $repo worktree add -q (Join-Path $repo '.worktrees/x') -b x 2>&1 | Out-Null
        $fromWt = Find-WorkspaceTool (Join-Path $repo '.worktrees/x') 'dev-stamp.ps1'
        Ok ($fromWt -eq $found) 'found from a worktree of it'
        $clone = Join-Path $tmp 'elsewhere/Nucleus-v1'
        New-Item -ItemType Directory -Force (Split-Path $clone) | Out-Null
        & git clone -q --no-hardlinks $repo $clone 2>&1 | Out-Null
        Ok ($null -eq (Find-WorkspaceTool $clone 'dev-stamp.ps1')) 'a clone outside the workspace builds unstamped'
        Ok ($null -eq (Find-WorkspaceTool (Join-Path $tmp 'nothing') 'dev-stamp.ps1')) 'not a git repo: no tool'
    } finally {
        Get-ChildItem -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object { try { $_.Attributes = 'Normal' } catch { $null = $_ } }
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}
if ($script:fail) { Write-Host "devstamp_test: $script:fail failed"; exit 1 }
Write-Host 'devstamp_test: all passed'
