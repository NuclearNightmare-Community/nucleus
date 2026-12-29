# API docs story 2: (1) every public function the manifest (api.json) lists is annotated (the workspace's
# tools/api-docs/check.ps1, pinned LuaLS); (2) the manifest covers every ui function core builds (features.lua M.UI);
# (3) types/nucleus.d.lua is what types/generate.ps1 makes from the annotations; (4) LuaLS loads it with no error and
# resolves core.ui.text.create; (core story 83) (2) also fails on an exported ui function that isn't in M.UI; (5) the
# functions marked "Unsupported:" in the export and in types/nucleus.d.lua are exactly the ones api-contract.md lists under
# "Unsupported functions" (that file is beside the tools folder; without it, one SKIP line under NN_CI=1). Skips, with one SKIP line, only under NN_CI=1 when the workspace tools or the pinned LuaLS
# zip are missing (CI and a release clone have neither); anywhere else a missing tool is a failure.
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $here 'types/api-tools.ps1')
$tools = Find-ApiDocsTools $here
if (-not $tools) {
    if ($env:NN_CI) { Write-Host 'SKIP api_docs_test: the workspace tools/api-docs was not found (NN_CI=1)'; exit 0 }
    Write-Host 'FAIL api_docs_test: the workspace tools/api-docs was not found (set NN_API_DOCS_TOOLS, or NN_CI=1 outside the workspace)'; exit 1
}
$fail = 0
$manifest = Join-Path $here 'api.json'
$o = & pwsh -NoProfile -NonInteractive -File (Join-Path $tools 'check.ps1') -Root (Join-Path $here 'lua/pkg') -Public $manifest 2>&1
$code = $LASTEXITCODE
$o | ForEach-Object { Write-Host "$_" }
if ($code -eq 2 -and $env:NN_CI) { Write-Host 'SKIP api_docs_test: no pinned LuaLS zip (NN_CI=1)'; exit 0 }
if ($code -ne 0) { Write-Host "FAIL api_docs_test: check.ps1 exited $code"; exit 1 }

# (2) the manifest covers features.lua's ui paths
$lua = @('lua', 'lua5.4', 'lua54', 'lua5.3', 'texlua') | Where-Object { Get-Command $_ -ErrorAction SilentlyContinue } | Select-Object -First 1
$tmp = Join-Path ([IO.Path]::GetTempPath()) "nn-apidocs-$PID"
New-Item -ItemType Directory -Force $tmp | Out-Null
try {
    $exportJson = Join-Path $tmp 'export.json'
    $o = & pwsh -NoProfile -NonInteractive -File (Join-Path $tools 'export.ps1') -Root (Join-Path $here 'lua/pkg') -Public $manifest -Out $exportJson 2>&1
    if ($LASTEXITCODE -ne 0) { $o | ForEach-Object { Write-Host "$_" }; Write-Host 'FAIL api_docs_test: export.ps1 failed'; exit 1 }
    $exp = Get-Content -LiteralPath $exportJson -Raw -Encoding utf8 | ConvertFrom-Json
    $man = Get-Content -LiteralPath $manifest -Raw -Encoding utf8 | ConvertFrom-Json
    $have = @{}
    foreach ($m in $exp.modules) {
        $mm = $man.modules | Where-Object { $_.module -eq $m.module }
        foreach ($f in $m.functions) {
            if ($mm.alias -and $mm.alias.PSObject.Properties[$f.name]) { $have[[string]$mm.alias.($f.name)] = 1 } else { $have[("$($mm.path).$($f.name)").TrimStart('.')] = 1 }
        }
    }
    if ($lua) {
        $script = Join-Path $tmp 'ui.lua'
        $here_l = $here.Replace('\', '/')
        Set-Content -LiteralPath $script -Value "package.path = '$here_l/lua/?.lua;$here_l/lua/pkg/?.lua;' .. package.path`nlocal f = dofile('$here_l/lua/pkg/features.lua')`nfor _, e in ipairs(f.UI) do print('ui.' .. e[1]) end"
        $want = @(& $lua $script 2>&1 | Where-Object { $_ -like 'ui.*' })
        $missing = @($want | Where-Object { -not $have.ContainsKey($_) })
        if ($want.Count -lt 100) { Write-Host "FAIL api_docs_test: read only $($want.Count) ui paths from features.lua"; $fail++ }
        foreach ($p in $missing) { Write-Host "FAIL api_docs_test: $p is built into core.ui (features.lua) but api.json has no annotated function for it"; $fail++ }
        # core story 83: and the other way, so the coverage test (test/unit/ui_args_test.lua, over M.UI) sees every one
        $extra = @($have.Keys | Where-Object { $_ -like 'ui.*' -and $want -cnotcontains $_ } | Sort-Object)
        foreach ($p in $extra) { Write-Host "FAIL api_docs_test: api.json has core.$p but features.lua's UI table doesn't"; $fail++ }
    } else { Write-Host 'FAIL api_docs_test: no Lua interpreter for the manifest coverage check'; $fail++ }

    # (5) core story 83: the unsupported list, the export and the definitions name the same functions
    $contract = Join-Path (Split-Path (Split-Path $tools)) '_bmad-output/initiative-nuclear-nightmare/tickets/epic-core-v0/api-contract.md'
    if (-not (Test-Path -LiteralPath $contract)) {
        if ($env:NN_CI) { Write-Host 'SKIP api_docs_test: no api-contract.md beside the tools (NN_CI=1); the unsupported marks are not compared' }
        else { Write-Host "FAIL api_docs_test: no api-contract.md at $contract"; $fail++ }
    } else {
        $section = [regex]::Match((Get-Content -LiteralPath $contract -Raw -Encoding utf8), '(?ms)^## Unsupported functions\s*$(.*?)(?=^## |\z)').Groups[1].Value
        $listed = @([regex]::Matches($section, '(?m)^\|\s*`core\.([A-Za-z0-9_.]+)`\s*\|') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
        if (-not $listed) { Write-Host "FAIL api_docs_test: read no function from the table under 'Unsupported functions'"; $fail++ }

        $inExport = @(foreach ($m in $exp.modules) {
            $mm = $man.modules | Where-Object { $_.module -eq $m.module }
            foreach ($f in $m.functions) {
                if ("$($f.description)" -cnotmatch '(?m)^Unsupported: ') { continue }
                if ($mm.alias -and $mm.alias.PSObject.Properties[$f.name]) { [string]$mm.alias.($f.name) } else { ("$($mm.path).$($f.name)").TrimStart('.') }
            }
        })
        # in the definitions a function sits on its class's variable: the class's core path, as generate.ps1 names it
        $pathOf = @{}
        foreach ($mm in ($man.modules | Sort-Object module)) {
            $v = '_' + ($mm.class -replace '\.', '_')
            if ($mm.core -ne $false -and $mm.path -and -not $pathOf.ContainsKey($v)) { $pathOf[$v] = $mm.path }
        }
        $marked = $false
        $inDefsFile = @(foreach ($line in (Get-Content -LiteralPath (Join-Path $here 'types/nucleus.d.lua') -Encoding utf8)) {
            if ($line -cmatch '^--- Unsupported: ') { $marked = $true }
            elseif ($line -cmatch '^function (\w+)[.:](\w+)\(') {
                if ($marked) { if ($pathOf.ContainsKey($Matches[1])) { "$($pathOf[$Matches[1]]).$($Matches[2])" } else { "$($Matches[1]).$($Matches[2])" } }
                $marked = $false
            } elseif ($line -notmatch '^---') { $marked = $false }
        })
        foreach ($pair in @(@{ name = 'the API export'; got = $inExport }, @{ name = 'types/nucleus.d.lua'; got = $inDefsFile })) {
            foreach ($p in ($pair.got | Where-Object { $listed -cnotcontains $_ })) { Write-Host "FAIL api_docs_test: core.$p is marked Unsupported in $($pair.name) but api-contract.md doesn't list it"; $fail++ }
            foreach ($p in ($listed | Where-Object { $pair.got -cnotcontains $_ })) { Write-Host "FAIL api_docs_test: api-contract.md lists core.$p as unsupported but it isn't marked in $($pair.name)"; $fail++ }
        }
        Write-Host "api_docs_test: unsupported functions: $($listed.Count) listed, $($inExport.Count) marked in the export, $($inDefsFile.Count) in the definitions"
    }

    # (3) the generated file is current
    $o = & pwsh -NoProfile -NonInteractive -File (Join-Path $here 'types/generate.ps1') -Check 2>&1
    $o | ForEach-Object { Write-Host "$_" }
    if ($LASTEXITCODE -ne 0) { Write-Host "FAIL api_docs_test: generate.ps1 -Check exited $LASTEXITCODE"; $fail++ }

    # (4) LuaLS loads the definitions and resolves a call through core
    . (Join-Path $tools 'luals-lib.ps1')
    $exe = Get-LuaLsExe
    $d = Join-Path $tmp 'consumer'
    New-Item -ItemType Directory -Force $d | Out-Null
    Copy-Item -LiteralPath (Join-Path $here 'types/nucleus.d.lua') $d
    Set-Content -LiteralPath (Join-Path $d 'use.lua') -Value "---@type Nucleus.Core`nlocal core = ...`ncore.ui.text.create({ id = 'a', text = 'hi' })`ncore.settings.get('x')`ncore.ui.noSuchFunction()"
    $o = & $exe "--check=$d" '--checklevel=Warning' "--logpath=$tmp/log" 2>&1 | Out-String
    $inDefs = @($o -split "`n" | Where-Object { $_ -match 'nucleus\.d\.lua:\d+' })
    if ($inDefs.Count -gt 0) { Write-Host "FAIL api_docs_test: LuaLS reports problems in nucleus.d.lua:`n$($inDefs -join "`n")"; $fail++ }
    if ($o -notmatch 'noSuchFunction') { Write-Host 'FAIL api_docs_test: LuaLS did not resolve core.ui (undefined-field expected for core.ui.noSuchFunction)'; $fail++ }
    if ($o -match 'use\.lua:3:') { Write-Host 'FAIL api_docs_test: LuaLS flags core.ui.text.create in the sample'; $fail++ }
}
finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
if ($fail) { exit 1 }
Write-Host 'PASS api_docs_test'
