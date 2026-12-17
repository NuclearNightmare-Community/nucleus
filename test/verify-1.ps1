<#
.SYNOPSIS
  Design language v1 story 1 (Polar Night, id polar-night, cyan accent, the control-frame role): the story's verification,
  one PASS/FAIL/SKIP line per step.
.DESCRIPTION
  Each step logs to its own file under -LogDir (default build\verify-1\); read a log only when its step fails.
    unit      test.ps1 (every unit test; theme_test, contrast_test and focus_test carry the new values and pairs)
    check     check.ps1 and this script parse, and check.ps1 lists the new Polar Night lines (it judges a run's log: the VM steps feed it)
    pssa      PSScriptAnalyzer over check.ps1 and this script (SKIP when the module is missing)
    luacheck  luacheck over lua/ (SKIP when it is not installed)
    grep      no live theme called nucleus and no #d0443a accent outside the tests that swap it and the history entries
    badinput  run.ps1 -Scenario bad-input -Target vm  (-Instance needed; -SkipRun leaves the VM runs out)
    themes    run.ps1 -Scenario themes -Target vm  (known failures LOBBYMM, PTHEME, THPAGETHEME)
    menu      run.ps1 -Scenario menu -Target vm  (the PNFOCUSROW, PNTICK, PNTAB and PNBANNER lines and the shots pn-*)
  -Instance is the main checkout's game-instances/<copy> (an absolute path).
#>
param(
    [string] $Instance,
    [string] $LogDir = (Join-Path $PSScriptRoot '..\build\verify-1'),
    [int] $Attempts = 12,
    [switch] $SkipRun
)
$ErrorActionPreference = 'Continue'
$mod = Split-Path $PSScriptRoot
New-Item -ItemType Directory -Force $LogDir | Out-Null
$results = @()
function Step([string] $name, [scriptblock] $body) {
    $log = Join-Path $LogDir "$name.log"
    $global:LASTEXITCODE = 0
    try { & $body *>&1 | Out-File -LiteralPath $log -Encoding utf8; $ok = ($LASTEXITCODE -eq 0 -or $null -eq $LASTEXITCODE) } catch { "$_" | Out-File -LiteralPath $log -Encoding utf8 -Append; $ok = $false }
    $script:results += [pscustomobject]@{ Name = $name; Ok = $ok }
    Write-Host ("{0} {1} ({2})" -f ($(if ($ok) { 'PASS' } else { 'FAIL' })), $name, $log)
}
function Skip([string] $name, [string] $why) { Write-Host "SKIP $name ($why)" }

Step 'unit' { & (Join-Path $mod 'test.ps1') }
Step 'check' {
    # check.ps1 judges a run's log (the VM steps below feed it); here it must parse and still list the new Polar Night lines
    foreach ($n in 'check.ps1', 'verify-1.ps1') {
        $errs = $null; $tok = $null
        $p = if ($n -eq 'check.ps1') { Join-Path $mod $n } else { Join-Path $PSScriptRoot $n }
        [void][System.Management.Automation.Language.Parser]::ParseFile($p, [ref]$tok, [ref]$errs)
        if ($errs) { $errs | ForEach-Object { "$n : $_" }; throw "$n does not parse" }
    }
    $c = Get-Content -Raw (Join-Path $mod 'check.ps1')
    foreach ($id in 'PNFOCUSROW', 'PNTICK', 'PNTAB', 'PNBANNER', "Theme setting 'nucleus' is not one of auto, nightmare, polar-night") {
        if ($c -notmatch [regex]::Escape($id)) { throw "check.ps1 lacks $id" }
    }
}

if (Get-Module -ListAvailable PSScriptAnalyzer) {
    Step 'pssa' {
        $r = Invoke-ScriptAnalyzer -Path (Join-Path $mod 'check.ps1'), (Join-Path $PSScriptRoot 'verify-1.ps1') -Severity Error, Warning -ExcludeRule PSAvoidUsingWriteHost, PSUseDeclaredVarsMoreThanAssignments
        $r | Format-Table -AutoSize | Out-String
        if ($r) { throw "$(@($r).Count) PSScriptAnalyzer finding(s)" }
    }
} else { Skip 'pssa' 'PSScriptAnalyzer is not installed' }

if (Get-Command luacheck -ErrorAction SilentlyContinue) {
    Step 'luacheck' { Push-Location $mod; try { & luacheck lua --no-color --codes } finally { Pop-Location } }
} else { Skip 'luacheck' 'luacheck is not installed' }

Step 'grep' {
    $bad = @()
    $files = Get-ChildItem -LiteralPath $mod -Recurse -File -Include *.lua, *.ps1, *.json -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '[\\/](\.git|\.worktrees|build|ue4ss-src|art|native)[\\/]' -and $_.Name -ne 'verify-1.ps1' }
    # a theme called nucleus: the key, a theme argument, a names list or a quoted theme value
    $theme = "themes\.nucleus\b|themes\[['""]nucleus|theme\s*=\s*['""]nucleus|nightmare['""]?,\s*['""]?nucleus|\bNUCLEUS\b\s*=|'nucleus'\s*,\s*'nightmare'"
    foreach ($f in $files) {
        foreach ($m in (Select-String -LiteralPath $f.FullName -Pattern $theme)) {
            # the tests that name the retired id on purpose (it must be refused like any unknown value)
            if ($m.Line -match 'retired id|the old id|old id') { continue }
            if ($m.Line -match "nucleus['""]\s*\)?\s*,?\s*'?['""]?\s*nucleus\.ui\.|must be one of nightmare, polar-night") { continue }
            $bad += "$($f.FullName):$($m.LineNumber): $($m.Line.Trim())"
        }
        # the red accent: only the tests that swap it in (to prove one value recolours everything) and the old ink case
        if ($f.Name -notin 'theme_test.lua') {
            foreach ($m in (Select-String -LiteralPath $f.FullName -Pattern 'd0443a')) { $bad += "$($f.FullName):$($m.LineNumber): $($m.Line.Trim())" }
        }
    }
    $mj = Get-Content -Raw (Join-Path $mod 'mod.json')
    if ($mj -match '"values":\s*\[\s*"auto",\s*"nightmare",\s*"polar-night"\s*\]') { 'mod.json: Theme choices are auto, nightmare, polar-night' } else { $bad += 'mod.json: the Theme setting values are not auto, nightmare, polar-night' }
    $th = Get-Content -Raw (Join-Path $mod 'lua\pkg\ui\theme.lua')
    foreach ($want in 'srgb\("#6dd5ed"\)', '"control-frame"\] = srgb\("#666d74"\)', 'name = "polar-night"') {
        if ($th -notmatch $want) { $bad += "theme.lua lacks $want" }
    }
    $bad
    if ($bad.Count) { throw "$($bad.Count) leftover(s)" }
}

if ($SkipRun) { Skip 'badinput' '-SkipRun'; Skip 'themes' '-SkipRun'; Skip 'menu' '-SkipRun' }
elseif (-not $Instance) { Skip 'badinput' 'no -Instance'; Skip 'themes' 'no -Instance'; Skip 'menu' 'no -Instance' }
else {
    foreach ($sc in 'bad-input', 'themes', 'menu') {
        Step ($sc -replace '-', '') {
            $runLog = Join-Path $LogDir "$sc-run.log"
            $launched = $false
            for ($i = 1; $i -le $Attempts -and -not $launched; $i++) {
                try { & (Join-Path $mod 'run.ps1') -Instance $Instance -Scenario $sc -Target vm *>&1 | Tee-Object -FilePath $runLog | Out-Null } catch { "$_" | Add-Content -LiteralPath $runLog }
                $launched = Select-String -Path $runLog -Pattern "^--- checks \($sc\)" -Quiet
                if (-not $launched) { "attempt ${i}: the VM run did not reach its checks (the VM is shared); trying again in a minute"; Start-Sleep 60 }
            }
            if (-not $launched) { throw 'the VM run never started' }
            $global:LASTEXITCODE = 0
            # failed checks minus the ids in known-failures.json (THPAGETHEME names the old id and is known)
            $kf = Join-Path (Split-Path (Split-Path (Split-Path $mod))) 'known-failures.json'
            $known = @(); if (Test-Path $kf) { $known = @((Get-Content -Raw $kf | ConvertFrom-Json).failures | Where-Object { $_.scenario -eq $sc } | ForEach-Object { $_.id }) }
            $failedLines = @(Select-String -Path $runLog -Pattern '^\[\w+\] FAIL ' | ForEach-Object { $_.Line })
            $unknown = @($failedLines | Where-Object { $l = $_; -not ($known | Where-Object { $l -match [regex]::Escape($_) }) })
            "failed checks: $($failedLines.Count); known: $($known -join ',' ); not known: $($unknown.Count)"
            $unknown
            if ($unknown.Count) { throw "$($unknown.Count) failed check(s) not in known-failures.json" }
        }
    }
}
$failed = @($results | Where-Object { -not $_.Ok }).Count
if ($failed) { Write-Host "$failed step(s) failed"; exit 1 }
Write-Host 'all steps passed'
