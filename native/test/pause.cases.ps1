# Mod Manager v2 story 11 (pausing mods): the switch cases of apply.tests.ps1, dot-sourced inside its try block (they
# use its layout, Stage/StageRaw, Apply, Snapshot and Ok). The builders run through the catalog test exe's -Pause,
# -Enable and -PauseStatus (core's <Core>_PauseStage/Enable/Status code) against the same temp layout; the helper's test
# build applies. Covered:
#   - pause then enable: mods.txt byte-identical, the same files under the same names (a pak in another case), the
#     settings untouched, paused.txt written then gone; status before, between and after
#   - a mod already off (named or not) isn't in the record and stays off; core and the Mod Manager never touched
#   - refusals: already paused, not paused, a second switch, other changes staged, a staged switch refusing the merge
#     (a plan staged by hand over a switch is never merged: the catalog stage's commit), bad names, nothing to pause, a
#     file and its .disabled name both there, limits (257 names, the record over 512 lines), an unreadable record
#   - --fail-after and --crash-after at every step of a pause and of an enable: rolled back to the old set, the record
#     included; a locked pak: failed (locked), rolled back, the plan still staged
#   - install, update and uninstall while paused (the helper's mapping): a 0 line, .disabled names, the record, the
#     canonical installed.txt; ENABLE turns the install on; the uninstall drops its record entries (the last one: paused.txt deleted)
#   - a recorded pak deleted by hand: missing=1, the rest restored
#   - review fixes: the install while paused cut short at every step (--fail-after, --crash-after), with a malformed
#     record (failed io-error, nothing written), and ENABLE with a pak under both names (kept, missing=1)
#   - grammar: every switch rule of plan.hpp refused as bad-plan before any write
#   - story 68: one mod's switch (kind switch mod-off|mod-on, -Switch <name> on|off): grammar, off and on byte-identical, a pak-only
#     mod, under a global pause (paused.txt untouched), refusals, rollback at every step, a locked pak
$PR = 'NuclearNightmare\Content\Paks'
$MR = 'NuclearNightmare\Binaries\Win64\ue4ss\Mods'
$recPath = Join-Path $data 'paused.txt'
$pauseTxt = "`u{FEFF}$name : 1`r`nModManager : 1`r`nHudClock : 1`r`nWhistleMute : 1`r`nModOff : 0`r`nBPModLoaderMod : 1`r`n; a comment line`r`nKeybinds : 1`r`n"
function Reset-Pause {
    Reset-Layout
    [IO.File]::WriteAllText($modsTxt, $pauseTxt, $utf8)
    foreach ($m in 'HudClock', 'WhistleMute', 'Waypoints', 'ModOff', 'ModManager') {
        New-Item -ItemType Directory -Force (Join-Path $mods "$m\Scripts") | Out-Null
        [IO.File]::WriteAllText((Join-Path $mods "$m\Scripts\main.lua"), "-- $m")
    }
    [IO.File]::WriteAllText((Join-Path $mods 'HudClock\settings.json'), '{"x":1}')
    [IO.File]::WriteAllText((Join-Path $mods 'ModManager\state.json'), '{}')
    [IO.File]::WriteAllText((Join-Path $mods 'ModManager\enabled.txt'), '')
    [IO.File]::WriteAllText((Join-Path $mods 'Waypoints\enabled.txt'), '')
    [IO.File]::WriteAllText((Join-Path $paks 'HudClock_P.pak'), 'pak H')
    [IO.File]::WriteAllText((Join-Path $logic 'whistleMute.pak'), 'pak W') # another case than the name: kept as spelled
    [IO.File]::WriteAllText((Join-Path $paks 'ModOff_P.pak.disabled'), 'pak O (off before)')
    Remove-Item $recPath -ErrorAction SilentlyContinue
}
function PauseCli([string[]] $a) {
    $out = @(& $CatalogExe -Root $root @a 2>&1 | ForEach-Object { "$_" })
    $code = $LASTEXITCODE
    $o = [ordered]@{ Code = $code; Out = $out; Outcome = ''; Count = $null; Missing = $null }
    foreach ($l in $out) {
        if ($l -match '^outcome: (.*)$') { $o.Outcome = $Matches[1] }
        elseif ($l -match '^count: (\d+)$') { $o.Count = [int]$Matches[1] }
        elseif ($l -match '^missing: (\d+)$') { $o.Missing = [int]$Matches[1] }
    }
    [pscustomobject]$o
}
function Status {
    $r = PauseCli @('-PauseStatus')
    $s = @{}
    foreach ($l in $r.Out) { if ($l -match '^(paused|readable|count|mods|staged): ?(.*)$') { $s[$Matches[1]] = $Matches[2] } }
    $s
}
function Plan { Text (Join-Path $data 'staged\plan.txt') }
function ModsBytes { [IO.File]::ReadAllBytes($modsTxt) }
function SameBytes($a, $b) { [Linq.Enumerable]::SequenceEqual([byte[]]$a, [byte[]]$b) }
$three = @('-Pause', 'HudClock', 'WhistleMute', 'Waypoints')
$wantRec = "nucleus-paused`t1`nmod`tHudClock`tmodstxt=on`tenabledtxt=no`npak`tHudClock`t$PR\HudClock_P.pak`n" +
    "mod`tWhistleMute`tmodstxt=on`tenabledtxt=no`npak`tWhistleMute`t$PR\LogicMods\whistleMute.pak`nmod`tWaypoints`tmodstxt=off`tenabledtxt=yes`n"

# ================================================================ pause, then enable
Reset-Pause
$s0 = Snapshot
$m0 = ModsBytes
$st = Status
Ok ($st.paused -eq 'false' -and $st.count -eq '0' -and $st.staged -eq 'none') 'pause status: not paused, nothing staged' ($st | ConvertTo-Json -Compress)
$r = PauseCli ($three + 'ModOff')
Ok ($r.Code -eq 0 -and $r.Outcome -eq 'ok' -and $r.Count -eq 3 -and ($r.Out -match '^skipped: ModOff')) 'pause: staged, count 3; ModOff (already off) left out' ($r.Out -join ' | ')
$plan = Plan
Ok ($plan -match "(?m)^kind`tswitch`tpause$" -and $plan -match "(?m)^modstxt`tHudClock`toff$" -and $plan -match "(?m)^rename`t$([regex]::Escape("$PR\LogicMods\whistleMute.pak"))`t$([regex]::Escape("$PR\LogicMods\whistleMute.pak.disabled"))$" -and
    $plan -match "(?m)^rename`t$([regex]::Escape("$MR\Waypoints\enabled.txt"))`t" -and $plan -match "(?m)^pauserec`t[0-9a-f]{64}`t\d+$" -and $plan -cnotmatch "ModOff|ModManager|`t$name`t") 'pause: the plan (kind line, modstxt off, renames in the on-disk spelling, pauserec; nothing of ModOff or the base pack)' $plan
$st = Status
Ok ($st.paused -eq 'false' -and $st.staged -eq 'pause') 'pause status: staged pause'
Ok ((Same $s0 (Snapshot)) -and -not (Test-Path $recPath)) 'pause staged: nothing on disk changed yet'
$r = PauseCli $three
Ok ($r.Outcome -eq 'switch staged') 'a second switch while one is staged: switch staged' $r.Outcome
$r = Apply
Ok ((ResultOf 'outcome') -eq 'applied') 'pause applied' (Result)
$want = "`u{FEFF}$name : 1`r`nModManager : 1`r`nHudClock : 0`r`nWhistleMute : 0`r`nModOff : 0`r`nBPModLoaderMod : 1`r`n; a comment line`r`nKeybinds : 1`r`n"
Ok ([IO.File]::ReadAllText($modsTxt, $utf8) -ceq $want) 'paused: the mods.txt lines 0, the rest byte for byte' ([IO.File]::ReadAllText($modsTxt))
$names = @(Get-ChildItem -LiteralPath $paks -File -Recurse | ForEach-Object Name) + @(Get-ChildItem -LiteralPath (Join-Path $mods 'Waypoints') -File | ForEach-Object Name)
Ok ($names -ccontains 'HudClock_P.pak.disabled' -and $names -ccontains 'whistleMute.pak.disabled' -and $names -ccontains 'enabled.txt.disabled' -and $names -ccontains "$name.pak" -and
    -not ($names -ccontains 'HudClock_P.pak') -and (Test-Path (Join-Path $mods 'ModManager\enabled.txt'))) 'paused: paks and enabled.txt renamed (spelling kept); core''s pak and the Mod Manager untouched' ($names -join ', ')
Ok ((Text $recPath) -ceq $wantRec) 'paused: paused.txt lists the 3 mods and the 2 paks' (Text $recPath)
Ok ((Text (Join-Path $mods 'HudClock\settings.json')) -ceq '{"x":1}' -and (Text (Join-Path $mods 'ModManager\state.json')) -ceq '{}') 'paused: settings and state untouched'
Ok (-not (Test-Path (Join-Path $data 'installed.txt'))) 'paused: a switch writes no installed.txt'
$st = Status
Ok ($st.paused -eq 'true' -and $st.count -eq '3' -and $st.mods -eq 'HudClock,WhistleMute,Waypoints' -and $st.staged -eq 'none') 'pause status: paused, 3, the names' ($st | ConvertTo-Json -Compress)
$sP = Snapshot
$mP = ModsBytes
$r = PauseCli $three
Ok ($r.Outcome -eq 'already paused' -and -not (Staged)) 'pause while paused: already paused, nothing staged' $r.Outcome
$r = PauseCli @('-Enable')
Ok ($r.Code -eq 0 -and $r.Outcome -eq 'ok' -and $r.Count -eq 3 -and $r.Missing -eq 0) 'enable: staged, count 3, missing 0' ($r.Out -join ' | ')
$plan = Plan
Ok ($plan -match "(?m)^kind`tswitch`tenable$" -and $plan -match "(?m)^modstxt`tHudClock`ton$" -and $plan -match "(?m)^pauserec`t-$" -and $plan -notmatch "modstxt`tWaypoints") 'enable: the plan (modstxt on only where the pause turned a line off, renames back, pauserec -)' $plan
$r = PauseCli @('-Enable')
Ok ($r.Outcome -eq 'switch staged') 'enable twice: switch staged' $r.Outcome
$r = Apply
Ok ((ResultOf 'outcome') -eq 'applied' -and (SameBytes $m0 (ModsBytes)) -and (Same $s0 (Snapshot)) -and -not (Test-Path $recPath)) 'enabled: mods.txt byte-identical, the same files and names, paused.txt gone' (Diff $s0 (Snapshot))
$st = Status
Ok ($st.paused -eq 'false' -and $st.staged -eq 'none') 'enable status: not paused'
$r = PauseCli @('-Enable')
Ok ($r.Outcome -eq 'not paused' -and -not (Staged)) 'enable when not paused: not paused' $r.Outcome

# ================================================================ refusals
$r = PauseCli @('-Pause', 'ModOff')
Ok ($r.Outcome -eq 'nothing to pause' -and -not (Staged)) 'pause of a mod that is off: nothing to pause' $r.Outcome
foreach ($c in @(@{ L = 'core'; A = @($name) }, @{ L = 'the Mod Manager (case)'; A = @('modmanager') }, @{ L = 'a stock mod'; A = @('Keybinds') },
                 @{ L = 'a path'; A = @('..\x') }, @{ L = 'twice'; A = @('HudClock', 'hudclock') }, @{ L = '257 names'; A = @(1..257 | ForEach-Object { "M$_" }) })) {
    $r = PauseCli (@('-Pause') + $c.A)
    Ok ($r.Outcome -eq 'error' -and -not (Staged)) "pause of $($c.L): error, nothing staged" ($r.Out -join ' | ')
}
$null = Stage @(@{ Op = 'put'; Owner = 'ModA'; Target = $A_LUA; Text = 'x' })
$r = PauseCli $three
Ok ($r.Outcome -eq 'changes staged' -and (Plan) -notmatch 'kind') 'pause while an install is staged: changes staged (RESTART FIRST), the plan as it was' $r.Outcome
$st = Status
Ok ($st.staged -eq 'other') 'pause status: other changes staged' $st.staged
Remove-Item (Join-Path $data 'staged') -Recurse -Force
[IO.File]::WriteAllText((Join-Path $paks 'HudClock_P.pak.disabled'), 'stray')
$r = PauseCli $three
Ok ($r.Outcome -eq 'file conflict' -and -not (Staged)) 'a pak and its .disabled name both there: file conflict' $r.Outcome
Remove-Item (Join-Path $paks 'HudClock_P.pak.disabled')
# the record over 512 lines (256 mods with two paks each), and the plan over 1024 operations
$many = 1..256 | ForEach-Object { "Z$_" }
$txtMany = $pauseTxt.Replace("Keybinds : 1`r`n", (($many | ForEach-Object { "$_ : 1`r`n" }) -join '') + "Keybinds : 1`r`n")
[IO.File]::WriteAllText($modsTxt, $txtMany, $utf8)
foreach ($z in $many) { [IO.File]::WriteAllText((Join-Path $paks "$($z)_P.pak"), 'z'); [IO.File]::WriteAllText((Join-Path $logic "$z.pak"), 'z') }
$r = PauseCli (@('-Pause') + $many)
Ok ($r.Outcome -eq 'too many' -and -not (Staged)) '256 mods with 2 paks each: too many (record over 512 lines), nothing staged' $r.Outcome
foreach ($z in $many) { Remove-Item (Join-Path $paks "$($z)_P.pak"), (Join-Path $logic "$z.pak") }
$r = PauseCli (@('-Pause') + $many)
Ok ($r.Outcome -eq 'ok' -and $r.Count -eq 256) '256 mods (lines only): the limits accepted' "$($r.Outcome) $($r.Count)"
Remove-Item (Join-Path $data 'staged') -Recurse -Force
[IO.File]::WriteAllText($modsTxt, $pauseTxt, $utf8)
# an unreadable record
[IO.File]::WriteAllText($recPath, "nucleus-paused`t1`nmod`tX`tmodstxt=maybe`tenabledtxt=no`n")
$st = Status
$r = PauseCli @('-Enable')
Ok ($st.paused -eq 'true' -and $st.readable -eq 'false' -and $r.Outcome -eq 'record unreadable' -and -not (Staged)) 'a malformed record: paused, unreadable; enable refused' "$($st | ConvertTo-Json -Compress) $($r.Outcome)"
[IO.File]::WriteAllText($recPath, "nucleus-paused`t1`n" + ((1..512 | ForEach-Object { "mod`tR$_`tmodstxt=on`tenabledtxt=no" }) -join "`n") + "`n")
$r = PauseCli @('-Enable')
Ok ($r.Outcome -eq 'record unreadable') 'a record over 512 lines: record unreadable' $r.Outcome
Remove-Item $recPath

# ================================================================ --fail-after / --crash-after at every step, a locked pak
# A pause of the three has 5 steps (3 renames, mods.txt, paused.txt); an enable 5 too.
foreach ($kind in 'pause', 'enable') {
    $allOk = $true; $detail = ''
    foreach ($mode in 'fail', 'crash') {
        foreach ($n in 0..4) {
            Reset-Pause
            if ($kind -eq 'enable') { $null = PauseCli $three; $null = Apply }
            $before = Snapshot; $mb = ModsBytes; $rb = Text $recPath
            $null = PauseCli $(if ($kind -eq 'pause') { $three } else { @('-Enable') })
            $r = Apply "--$mode-after $n"
            if ($mode -eq 'crash') { $null = Move-Item (Join-Path $data 'staged\plan.txt') (Join-Path $tmp 'plan.saved') -Force; $null = Apply }
            $ok = (Same $before (Snapshot)) -and (SameBytes $mb (ModsBytes)) -and (Text $recPath) -ceq $rb
            if ($mode -eq 'fail') { $ok = $ok -and (ResultOf 'outcome') -eq 'failed' -and (Staged) }
            if (-not $ok) { $allOk = $false; $detail += "[$mode $n $(ResultOf 'outcome')/$(ResultOf 'reason') $(Diff $before (Snapshot)) rec=$((Text $recPath) -ceq $rb)] " }
            if ($mode -eq 'crash') { Remove-Item (Join-Path $tmp 'plan.saved') -ErrorAction SilentlyContinue }
        }
    }
    Ok $allOk "$($kind): --fail-after and --crash-after 0..4 roll back to the old set (files, names, mods.txt, the record)" $detail
}
Reset-Pause
$before = Snapshot
$null = PauseCli $three
$fs = [IO.File]::Open((Join-Path $logic 'whistleMute.pak'), 'Open', 'Read', 'Read')
try { $r = Apply } finally { $fs.Dispose() }
Ok ((ResultOf 'outcome') -eq 'failed' -and (ResultOf 'reason') -eq 'locked' -and (Same $before (Snapshot)) -and -not (Test-Path $recPath) -and (Staged)) 'a locked pak: failed (locked), rolled back with the record, still staged' (Result)
$r = Apply
Ok ((ResultOf 'outcome') -eq 'applied' -and (Text $recPath) -ceq $wantRec) 'the pak unlocked: the pause applies at the next exit'

# ================================================================ install, update and uninstall while paused
$Y_LUA = "$MR\ModY\Scripts\main.lua"; $Y_EN = "$MR\ModY\enabled.txt"
$planY = @(@{ Op = 'put'; Owner = 'ModY'; Target = $Y_LUA; Text = 'y' }, @{ Op = 'put'; Owner = 'ModY'; Target = $Y_BASE; Text = 'pak Y' },
           @{ Op = 'put'; Owner = 'ModY'; Target = $Y_EN; Text = '' }, @{ Op = 'modstxt'; Name = 'ModY'; Value = 'on' },
           @{ Op = 'put'; Owner = $name; Target = "$MR\$name\Scripts\x.lua"; Text = 'core' }, @{ Op = 'modstxt'; Name = $name; Value = 'on' })
# The install while paused cut short at every step (4 puts, mods.txt, installed.txt, paused.txt): rolled back to the old
# set, the record included.
$allOk = $true; $detail = ''
foreach ($mode in 'fail', 'crash') {
    foreach ($n in 0..6) {
        $before = Snapshot; $mb = ModsBytes; $rb = Text $recPath
        $null = Stage $planY
        $r = Apply "--$mode-after $n"
        if ($mode -eq 'crash') { $null = Move-Item (Join-Path $data 'staged\plan.txt') (Join-Path $tmp 'plan.saved') -Force; $null = Apply }
        $ok = (Same $before (Snapshot)) -and (SameBytes $mb (ModsBytes)) -and (Text $recPath) -ceq $rb
        if ($mode -eq 'fail') { $ok = $ok -and (ResultOf 'outcome') -eq 'failed' -and (Staged) }
        if (-not $ok) { $allOk = $false; $detail += "[$mode $n $(ResultOf 'outcome')/$(ResultOf 'reason') $(Diff $before (Snapshot)) rec=$((Text $recPath) -ceq $rb)] " }
        Remove-Item (Join-Path $tmp 'plan.saved') -ErrorAction SilentlyContinue
        Remove-Item (Join-Path $data 'staged') -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Ok $allOk 'install while paused: --fail-after and --crash-after 0..6 roll back to the old set (files, names, mods.txt, the record)' $detail
# A malformed record: the install fails io-error on paused.txt, nothing written, the record as it was.
$goodRec = Text $recPath
[IO.File]::WriteAllText($recPath, "nucleus-paused`t1`nmod`tHudClock`tmodstxt=maybe`tenabledtxt=no`n")
$before = Snapshot; $mb = ModsBytes; $rb = Text $recPath
$null = Stage $planY
$r = Apply
Ok ((ResultOf 'outcome') -eq 'failed' -and (ResultOf 'reason') -eq 'io-error' -and (ResultOf 'path') -like "*\$($name)Data\paused.txt" -and (Same $before (Snapshot)) -and
    (SameBytes $mb (ModsBytes)) -and (Text $recPath) -ceq $rb -and ($r.Out -match 'paused mapping: paused\.txt unreadable')) 'install with a malformed record: failed io-error on paused.txt (the reason in the detail), nothing written, the record untouched' "$(Result) | $($r.Out)"
Remove-Item (Join-Path $data 'staged') -Recurse -Force
[IO.File]::WriteAllText($recPath, $goodRec)
$null = Stage $planY
$r = Apply
$txt = [IO.File]::ReadAllText($modsTxt, $utf8)
Ok ((ResultOf 'outcome') -eq 'applied' -and $txt.Contains("ModY : 0`r`nKeybinds : 1") -and $txt.Contains("$name : 1`r`n")) 'install while paused: a "ModY : 0" line above Keybinds; core''s line stays on' $txt
Ok ((Test-Path (Join-Path $root "$Y_BASE.disabled")) -and -not (Test-Path (Join-Path $root $Y_BASE)) -and (Test-Path (Join-Path $root "$Y_EN.disabled")) -and -not (Test-Path (Join-Path $root $Y_EN)) -and (Test-Path (Join-Path $root $Y_LUA))) 'install while paused: the pak and enabled.txt under their .disabled names, the script in place'
$inst = Text (Join-Path $data 'installed.txt')
Ok ($inst.Contains("`t$Y_BASE`n") -and $inst.Contains("`t$Y_EN`n") -and -not $inst.Contains('.disabled')) 'install while paused: installed.txt keeps the canonical names' $inst
$recNow = Text $recPath
Ok ($recNow.Contains("mod`tModY`tmodstxt=on`tenabledtxt=yes`npak`tModY`t$Y_BASE`n") -and $recNow -cnotmatch "`t$name`t") 'install while paused: ModY in the record (ENABLE turns it on); core never' $recNow
# update of a paused mod: the pak's new bytes under its .disabled name; the record as it was
$recBefore = $recNow
$null = Stage @(@{ Op = 'put'; Owner = 'HudClock'; Target = "$PR\HudClock_P.pak"; Text = 'pak H2' }, @{ Op = 'modstxt'; Name = 'HudClock'; Value = 'on' })
$r = Apply
Ok ((ResultOf 'outcome') -eq 'applied' -and (Text (Join-Path $paks 'HudClock_P.pak.disabled')) -ceq 'pak H2' -and -not (Test-Path (Join-Path $paks 'HudClock_P.pak')) -and
    [IO.File]::ReadAllText($modsTxt, $utf8).Contains("HudClock : 0") -and (Text $recPath) -ceq $recBefore) 'update while paused: the new pak under its .disabled name, the line 0, the record unchanged' (Text $recPath)
# uninstall of a paused mod (the stage names the canonical pak; the helper deletes its .disabled name)
$null = Stage @(@{ Op = 'delete'; Owner = 'WhistleMute'; Target = "$PR\LogicMods\whistleMute.pak" }, @{ Op = 'delete'; Owner = 'WhistleMute'; Target = "$MR\WhistleMute\Scripts\main.lua" },
                @{ Op = 'modstxt'; Name = 'WhistleMute'; Value = 'remove' })
$r = Apply
Ok ((ResultOf 'outcome') -eq 'applied' -and -not (Test-Path (Join-Path $logic 'whistleMute.pak.disabled')) -and -not (Test-Path (Join-Path $mods 'WhistleMute')) -and
    -not [IO.File]::ReadAllText($modsTxt, $utf8).Contains('WhistleMute') -and (Text $recPath) -notmatch 'WhistleMute') 'uninstall while paused: its .disabled pak, files and line gone, dropped from the record' (Text $recPath)
# a recorded file deleted by hand: missing=1, the rest restored
Remove-Item (Join-Path $paks 'HudClock_P.pak.disabled')
$r = PauseCli @('-Enable')
Ok ($r.Outcome -eq 'ok' -and $r.Count -eq 3 -and $r.Missing -eq 1 -and ($r.Out -match '^missing: .*HudClock_P\.pak')) 'enable with a recorded pak gone: missing=1' ($r.Out -join ' | ')
$r = Apply
$txt = [IO.File]::ReadAllText($modsTxt, $utf8)
Ok ((ResultOf 'outcome') -eq 'applied' -and $txt.Contains("HudClock : 1") -and $txt.Contains("ModY : 1") -and (Test-Path (Join-Path $root $Y_BASE)) -and (Test-Path (Join-Path $root $Y_EN)) -and
    (Test-Path (Join-Path $mods 'Waypoints\enabled.txt')) -and $txt.Contains('ModOff : 0') -and -not (Test-Path $recPath)) 'enabled: the rest restored (ModY installed while paused on, ModOff still off), paused.txt gone' $txt

# ================================================================ ENABLE with a pak under both names
# A HudClock_P.pak made by hand next to the paused HudClock_P.pak.disabled: ENABLE keeps both (kept:, counted in
# missing), renames nothing for that pak, and the rest applies.
Reset-Pause
$null = PauseCli $three; $null = Apply
[IO.File]::WriteAllText((Join-Path $paks 'HudClock_P.pak'), 'by hand')
$r = PauseCli @('-Enable')
$plan = Plan
Ok ($r.Outcome -eq 'ok' -and $r.Missing -eq 1 -and ($r.Out -match '^kept: .*HudClock_P\.pak') -and $plan -notmatch 'HudClock_P\.pak') 'enable with a pak under both names: missing=1, a kept: line, no rename of that pak' (($r.Out -join ' | ') + ' || ' + $plan)
$r = Apply
Ok ((ResultOf 'outcome') -eq 'applied' -and (Text (Join-Path $paks 'HudClock_P.pak')) -ceq 'by hand' -and (Test-Path (Join-Path $paks 'HudClock_P.pak.disabled')) -and
    (Test-Path (Join-Path $logic 'whistleMute.pak')) -and -not (Test-Path $recPath)) 'enable with a pak under both names: applied, both HudClock paks kept, the rest back, the record gone' (Result)

# ================================================================ uninstall of the last paused mod
# Review fix: the record's last entries dropped: paused.txt is deleted in that transaction (never a header-only record).
Reset-Pause
$null = PauseCli @('-Pause', 'HudClock'); $null = Apply
$null = Stage @(@{ Op = 'delete'; Owner = 'HudClock'; Target = "$PR\HudClock_P.pak" }, @{ Op = 'delete'; Owner = 'HudClock'; Target = "$MR\HudClock\Scripts\main.lua" },
                @{ Op = 'modstxt'; Name = 'HudClock'; Value = 'remove' })
$r = Apply
$st = Status
Ok ((ResultOf 'outcome') -eq 'applied' -and -not (Test-Path (Join-Path $paks 'HudClock_P.pak.disabled')) -and -not (Test-Path $recPath) -and $st.paused -eq 'false' -and $st.count -eq '0') 'uninstall of the last paused mod: paused.txt gone, status not paused' "$(Result) | $($st | ConvertTo-Json -Compress)"

# ================================================================ grammar: switch rules (each discarded bad-plan before any write)
Reset-Pause
$before = Snapshot
$sha0 = 'a' * 64
$hp = "$PR\HudClock_P.pak"
$head = "nucleus-plan`t1`ntxn`t$('c' * 32)`n"
$grammar = [ordered]@{
    'rename outside a switch'        = "$head" + "rename`t$hp`t$hp.disabled`n"
    'pauserec outside a switch'      = "$head" + "pauserec`t-`n"
    'kind line not third'            = "$head" + "modstxt`tHudClock`toff`nkind`tswitch`tpause`npauserec`t$sha0`t1`n"
    'bad kind'                       = "$head" + "kind`tswitch`tstop`npauserec`t-`n"
    'kind without switch'            = "$head" + "kind`tpause`npauserec`t-`n"
    'a put in a switch'              = "$head" + "kind`tswitch`tpause`nput`tHudClock`t$sha0`t1`t$hp`npauserec`t$sha0`t1`n"
    'a delete in a switch'           = "$head" + "kind`tswitch`tenable`ndelete`tHudClock`t-`t$hp`npauserec`t-`n"
    'no pauserec'                    = "$head" + "kind`tswitch`tpause`nrename`t$hp`t$hp.disabled`n"
    'two pauserec'                   = "$head" + "kind`tswitch`tenable`npauserec`t-`npauserec`t-`n"
    'pause pauserec -'               = "$head" + "kind`tswitch`tpause`npauserec`t-`n"
    'enable pauserec put'            = "$head" + "kind`tswitch`tenable`npauserec`t$sha0`t1`n"
    'pauserec over 64 KiB'           = "$head" + "kind`tswitch`tpause`npauserec`t$sha0`t65537`n"
    'pause renames back'             = "$head" + "kind`tswitch`tpause`nrename`t$hp.disabled`t$hp`npauserec`t$sha0`t1`n"
    'enable renames to .disabled'    = "$head" + "kind`tswitch`tenable`nrename`t$hp`t$hp.disabled`npauserec`t-`n"
    'pause sets modstxt on'          = "$head" + "kind`tswitch`tpause`nmodstxt`tHudClock`ton`npauserec`t$sha0`t1`n"
    'enable removes a line'          = "$head" + "kind`tswitch`tenable`nmodstxt`tHudClock`tremove`npauserec`t-`n"
    'rename to another pak'          = "$head" + "kind`tswitch`tpause`nrename`t$hp`t$PR\Other_P.pak.disabled`npauserec`t$sha0`t1`n"
    'rename across folders'          = "$head" + "kind`tswitch`tpause`nrename`t$hp`t$PR\LogicMods\HudClock_P.pak.disabled`npauserec`t$sha0`t1`n"
    'rename a script'                = "$head" + "kind`tswitch`tpause`nrename`t$MR\HudClock\Scripts\main.lua`t$MR\HudClock\Scripts\main.lua.disabled`npauserec`t$sha0`t1`n"
    'rename settings.json'           = "$head" + "kind`tswitch`tpause`nrename`t$MR\HudClock\settings.json`t$MR\HudClock\settings.json.disabled`npauserec`t$sha0`t1`n"
    'rename a stock mod'             = "$head" + "kind`tswitch`tpause`nrename`t$MR\Keybinds\enabled.txt`t$MR\Keybinds\enabled.txt.disabled`npauserec`t$sha0`t1`n"
    'rename outside the layout'      = "$head" + "kind`tswitch`tpause`nrename`tNuclearNightmare\Binaries\Win64\x.pak`tNuclearNightmare\Binaries\Win64\x.pak.disabled`npauserec`t$sha0`t1`n"
    'rename twice'                   = "$head" + "kind`tswitch`tpause`nrename`t$hp`t$hp.disabled`nrename`t$hp`t$hp.disabled`npauserec`t$sha0`t1`n"
    'rename, three fields'           = "$head" + "kind`tswitch`tpause`nrename`t$hp`npauserec`t$sha0`t1`n"
}
foreach ($k in $grammar.Keys) {
    StageRaw $grammar[$k]
    $r = Apply
    Ok ((ResultOf 'outcome') -eq 'discarded' -and (ResultOf 'reason') -eq 'bad-plan' -and (Same $before (Snapshot)) -and -not (Test-Path $recPath) -and -not (Staged)) "switch grammar ($k): discarded bad-plan, nothing written" (Result)
}
# a pauserec whose staged file doesn't match: discarded at once
$null = & $planTool -Data $data -Kind pause -Ops @(@{ Op = 'rename'; From = $hp; To = "$hp.disabled" }, @{ Op = 'pauserec'; Text = "nucleus-paused`t1`n" })
Get-ChildItem (Join-Path $data 'staged\files') | ForEach-Object { [IO.File]::AppendAllText($_.FullName, 'x') }
$r = Apply
Ok ((ResultOf 'outcome') -eq 'discarded' -and (ResultOf 'reason') -eq 'staged-file-mismatch' -and (Same $before (Snapshot)) -and -not (Test-Path $recPath)) 'a tampered staged record: discarded, nothing renamed' (Result)
# a rename whose new name exists by then: failed (target-changed), nothing renamed
$null = & $planTool -Data $data -Kind pause -Ops @(@{ Op = 'rename'; From = $hp; To = "$hp.disabled" }, @{ Op = 'pauserec'; Text = "nucleus-paused`t1`nmod`tHudClock`tmodstxt=off`tenabledtxt=no`n" })
[IO.File]::WriteAllText((Join-Path $paks 'HudClock_P.pak.disabled'), 'appeared')
$before = Snapshot
$r = Apply
Ok ((ResultOf 'outcome') -eq 'failed' -and (ResultOf 'reason') -eq 'target-changed' -and (Same $before (Snapshot)) -and -not (Test-Path $recPath)) 'a rename onto an existing name: failed target-changed, nothing written' (Result)
Remove-Item (Join-Path $data 'staged') -Recurse -Force


# ================================================================ story 68: one mod's switch (kind switch mod-off|mod-on), apart from the global pause
# Grammar: a mod switch is a pause or an enable of exactly one mod with no pauserec (each refused bad-plan before any write).
Reset-Pause
$before = Snapshot
$wp = "$PR\LogicMods\whistleMute.pak"
$msGrammar = [ordered]@{
    'mod-off with a pauserec'          = "$head" + "kind`tswitch`tmod-off`nrename`t$hp`t$hp.disabled`npauserec`t$sha0`t1`n"
    'mod-on with a pauserec -'         = "$head" + "kind`tswitch`tmod-on`nrename`t$hp.disabled`t$hp`npauserec`t-`n"
    'mod-off, only the kind line'      = "$head" + "kind`tswitch`tmod-off`n"
    'mod-off names two mods (rename)'  = "$head" + "kind`tswitch`tmod-off`nrename`t$hp`t$hp.disabled`nrename`t$wp`t$wp.disabled`n"
    'mod-off names two mods (modstxt)' = "$head" + "kind`tswitch`tmod-off`nmodstxt`tHudClock`toff`nmodstxt`tWhistleMute`toff`n"
    'mod-off, rename and another modstxt' = "$head" + "kind`tswitch`tmod-off`nrename`t$hp`t$hp.disabled`nmodstxt`tWhistleMute`toff`n"
    'mod-off sets modstxt on'          = "$head" + "kind`tswitch`tmod-off`nmodstxt`tHudClock`ton`n"
    'mod-on sets modstxt off'          = "$head" + "kind`tswitch`tmod-on`nmodstxt`tHudClock`toff`n"
    'mod-on removes a line'            = "$head" + "kind`tswitch`tmod-on`nmodstxt`tHudClock`tremove`n"
    'mod-off renames back'             = "$head" + "kind`tswitch`tmod-off`nrename`t$hp.disabled`t$hp`n"
    'mod-on renames to .disabled'      = "$head" + "kind`tswitch`tmod-on`nrename`t$hp`t$hp.disabled`n"
    'mod-off a put'                    = "$head" + "kind`tswitch`tmod-off`nput`tHudClock`t$sha0`t1`t$hp`n"
    'mod-on a delete'                  = "$head" + "kind`tswitch`tmod-on`ndelete`tHudClock`t-`t$hp`n"
    'mod-off a stock mod (modstxt)'    = "$head" + "kind`tswitch`tmod-off`nmodstxt`tKeybinds`toff`n"
    'mod-off a stock mod (rename)'     = "$head" + "kind`tswitch`tmod-off`nrename`t$MR\Keybinds\enabled.txt`t$MR\Keybinds\enabled.txt.disabled`n"
    'mod-off rename a script'          = "$head" + "kind`tswitch`tmod-off`nrename`t$MR\HudClock\Scripts\main.lua`t$MR\HudClock\Scripts\main.lua.disabled`n"
    'mod-on rename outside the layout' = "$head" + "kind`tswitch`tmod-on`nrename`tNuclearNightmare\Binaries\Win64\x.pak.disabled`tNuclearNightmare\Binaries\Win64\x.pak`n"
    'mod-off rename to another pak'    = "$head" + "kind`tswitch`tmod-off`nrename`t$hp`t$PR\Other_P.pak.disabled`n"
    'mod-off rename twice'             = "$head" + "kind`tswitch`tmod-off`nrename`t$hp`t$hp.disabled`nrename`t$hp`t$hp.disabled`n"
    'mod-on names two mods (rename)'   = "$head" + "kind`tswitch`tmod-on`nrename`t$hp.disabled`t$hp`nrename`t$wp.disabled`t$wp`n"
    'mod-on names two mods (modstxt)'  = "$head" + "kind`tswitch`tmod-on`nmodstxt`tHudClock`ton`nmodstxt`tWhistleMute`ton`n"
    'mod-on, a rename and another modstxt' = "$head" + "kind`tswitch`tmod-on`nrename`t$hp.disabled`t$hp`nmodstxt`tWhistleMute`ton`n"
    'mod-up, bad kind'                 = "$head" + "kind`tswitch`tmod-up`nmodstxt`tHudClock`toff`n"
}
foreach ($k in $msGrammar.Keys) {
    StageRaw $msGrammar[$k]
    $r = Apply
    Ok ((ResultOf 'outcome') -eq 'discarded' -and (ResultOf 'reason') -eq 'bad-plan' -and (Same $before (Snapshot)) -and -not (Test-Path $recPath) -and -not (Staged)) "mod switch grammar ($k): discarded bad-plan, nothing written" (Result)
}
# a good one parses and applies: a pak-only mod has rename lines only
StageRaw ("$head" + "kind`tswitch`tmod-off`nrename`t$hp`t$hp.disabled`n")
$r = Apply
Ok ((ResultOf 'outcome') -eq 'applied' -and (Test-Path (Join-Path $paks 'HudClock_P.pak.disabled')) -and -not (Test-Path $recPath) -and -not (Test-Path (Join-Path $data 'installed.txt'))) 'a mod switch of renames only (a pak-only mod): applied, no record, no installed.txt' (Result)

# Off, then on: the same bytes and names, paused.txt never written.
Reset-Pause
$s0 = Snapshot; $m0 = ModsBytes
$r = PauseCli @('-Switch', 'HudClock', 'off')
Ok ($r.Code -eq 0 -and $r.Outcome -eq 'ok' -and $r.Count -eq 2) 'switch off: staged, 2 operations (the line and the pak)' ($r.Out -join ' | ')
$plan = Plan
Ok ($plan -match "(?m)^kind`tswitch`tmod-off$" -and $plan -match "(?m)^modstxt`tHudClock`toff$" -and $plan -match "(?m)^rename`t$([regex]::Escape($hp))`t" -and $plan -notmatch 'pauserec|WhistleMute') 'switch off: kind switch mod-off, modstxt off, a rename, no pauserec' $plan
$st = Status
Ok ($st.paused -eq 'false' -and $st.staged -eq 'mod') 'switch status: staged mod, not paused' ($st | ConvertTo-Json -Compress)
Ok ((Same $s0 (Snapshot)) -and (SameBytes $m0 (ModsBytes))) 'switch staged: nothing on disk changed yet'
$r = PauseCli @('-Switch', 'WhistleMute', 'off')
Ok ($r.Outcome -eq 'switch staged') 'a second switch while one is staged: switch staged' $r.Outcome
$r = PauseCli $three
Ok ($r.Outcome -eq 'switch staged') 'a pause while a mod switch is staged: switch staged' $r.Outcome
$r = PauseCli @('-Switch', 'HudClock', 'on')
Ok ($r.Outcome -eq 'switch staged' -and (Plan) -match 'mod-off') 'a switch back while one is staged: switch staged, the plan as it was' $r.Outcome
$r = Apply
Ok ((ResultOf 'outcome') -eq 'applied') 'switch off applied' (Result)
$txt = [IO.File]::ReadAllText($modsTxt, $utf8)
Ok ($txt.Contains("HudClock : 0") -and $txt.Contains("WhistleMute : 1") -and (Test-Path (Join-Path $paks 'HudClock_P.pak.disabled')) -and -not (Test-Path (Join-Path $paks 'HudClock_P.pak')) -and
    (Test-Path (Join-Path $logic 'whistleMute.pak')) -and -not (Test-Path $recPath) -and -not (Test-Path (Join-Path $data 'installed.txt'))) 'switched off: the line 0, the pak .disabled, the others and paused.txt untouched' $txt
$st = Status
Ok ($st.paused -eq 'false' -and $st.staged -eq 'none') 'switch status after the apply: not paused, nothing staged'
$r = PauseCli @('-Switch', 'HudClock', 'off')
Ok ($r.Outcome -eq 'nothing to switch' -and -not (Staged)) 'switch off of a mod already off: nothing to switch' $r.Outcome
$r = PauseCli @('-Switch', 'HudClock', 'on')
Ok ($r.Outcome -eq 'ok' -and (Plan) -match "(?m)^kind`tswitch`tmod-on$" -and (Plan) -match "(?m)^modstxt`tHudClock`ton$" -and (Plan) -notmatch 'pauserec') 'switch on: kind switch mod-on, modstxt on, the rename back' ($r.Out -join ' | ')
$r = Apply
Ok ((ResultOf 'outcome') -eq 'applied' -and (Same $s0 (Snapshot)) -and (SameBytes $m0 (ModsBytes)) -and -not (Test-Path $recPath)) 'switched on: mods.txt byte-identical, the same names, no record'
$r = PauseCli @('-Switch', 'HudClock', 'on')
Ok ($r.Outcome -eq 'nothing to switch' -and -not (Staged)) 'switch on of a mod already on: nothing to switch' $r.Outcome

# A name in another case than the mods.txt line and the folder: the same mod (the line's spelling goes in the plan).
Reset-Pause
$m0 = ModsBytes
$r = PauseCli @('-Switch', 'hudclock', 'off')
Ok ($r.Outcome -eq 'ok' -and $r.Count -eq 2 -and (Plan) -cmatch "(?m)^modstxt`tHudClock`toff$") 'switch off by another case: the line found, the plan names it as in mods.txt' ($r.Out -join ' | ')
$null = Apply
Ok ((Test-Path (Join-Path $paks 'HudClock_P.pak.disabled')) -and ([IO.File]::ReadAllText($modsTxt, $utf8)).Contains('HudClock : 0')) 'switched off by another case: the line 0 and the pak .disabled'
$null = PauseCli @('-Switch', 'HUDCLOCK', 'on'); $null = Apply
Ok ((SameBytes $m0 (ModsBytes)) -and (Test-Path (Join-Path $paks 'HudClock_P.pak'))) 'switched on by another case: mods.txt byte-identical, the pak back'

# A pak-only mod (no Lua, no line, no enabled.txt) and a LogicMods-only one.
Reset-Pause
[IO.File]::WriteAllText((Join-Path $paks 'Solo_P.pak'), 'pak S')
[IO.File]::WriteAllText((Join-Path $logic 'Blue.pak'), 'pak B')
$s0 = Snapshot; $m0 = ModsBytes
$r = PauseCli @('-Switch', 'Solo', 'off')
Ok ($r.Outcome -eq 'ok' -and $r.Count -eq 1 -and (Plan) -notmatch 'modstxt') 'a pak-only mod: one rename, no modstxt line' ($r.Out -join ' | ')
$null = Apply
Ok ((Test-Path (Join-Path $paks 'Solo_P.pak.disabled')) -and -not (Test-Path (Join-Path $paks 'Solo_P.pak')) -and (SameBytes $m0 (ModsBytes))) 'a pak-only mod: its pak .disabled, mods.txt byte-identical'
$null = PauseCli @('-Switch', 'Blue', 'off'); $null = Apply
Ok ((Test-Path (Join-Path $logic 'Blue.pak.disabled')) -and -not (Test-Path (Join-Path $logic 'Blue.pak'))) 'a LogicMods pak: .disabled'
$null = PauseCli @('-Switch', 'Solo', 'on'); $null = Apply
$null = PauseCli @('-Switch', 'Blue', 'on'); $null = Apply
Ok (Same $s0 (Snapshot)) 'both turned back on: the same files and names'

# While the global pause exists: the switch works for a mod outside the record and never touches paused.txt.
Reset-Pause
$null = PauseCli @('-Pause', 'WhistleMute', 'Waypoints'); $null = Apply
$rb = Text $recPath
$m1 = ModsBytes; $s1 = Snapshot
Ok ($null -ne $rb -and $rb -match 'WhistleMute') 'a global pause of two mods is in place'
$r = PauseCli @('-Switch', 'HudClock', 'off')
Ok ($r.Outcome -eq 'ok') 'switch off while paused: staged' ($r.Out -join ' | ')
$null = Apply
Ok ((ResultOf 'outcome') -eq 'applied' -and (Text $recPath) -ceq $rb -and (Test-Path (Join-Path $paks 'HudClock_P.pak.disabled')) -and ([IO.File]::ReadAllText($modsTxt, $utf8)).Contains('HudClock : 0')) 'switched off while paused: paused.txt byte-identical' (Result)
$st = Status
Ok ($st.paused -eq 'true' -and $st.count -eq '2' -and $st.mods -eq 'WhistleMute,Waypoints') 'the pause status is the same after the switch' ($st | ConvertTo-Json -Compress)
$r = PauseCli @('-Switch', 'WhistleMute', 'on')
Ok ($r.Outcome -eq 'error' -and -not (Staged)) 'switch of a mod the global pause lists: error, nothing staged' ($r.Out -join ' | ')
$r = PauseCli @('-Switch', 'HudClock', 'on'); $null = Apply
Ok ((Text $recPath) -ceq $rb -and (SameBytes $m1 (ModsBytes)) -and (Same $s1 (Snapshot))) 'switched back on while paused: paused.txt, mods.txt and the files as before'
$r = PauseCli @('-Enable'); $null = Apply
Ok ((ResultOf 'outcome') -eq 'applied' -and -not (Test-Path $recPath) -and (Test-Path (Join-Path $paks 'HudClock_P.pak'))) 'ENABLE MODS afterwards: the rest comes back, HudClock still on'

# Refusals and bad input.
Reset-Pause
foreach ($c in @(@{ L = 'core'; N = $name }, @{ L = 'ModManager'; N = 'ModManager' }, @{ L = 'a stock mod'; N = 'Keybinds' }, @{ L = 'a path'; N = '..\x' }, @{ L = 'a slash'; N = 'a/b' },
        @{ L = 'a digit start'; N = '1Mod' }, @{ L = '65 bytes'; N = ('a' * 65) })) {
    $r = PauseCli @('-Switch', $c.N, 'off')
    Ok ($r.Outcome -eq 'error' -and -not (Staged)) "switch of $($c.L): error, nothing staged" ($r.Out -join ' | ')
}
$r = PauseCli @('-Switch', 'HudClock', 'maybe')
Ok ($r.Outcome -eq 'error' -and -not (Staged)) 'switch with a bad direction: error, nothing staged'
$r = PauseCli @('-Switch', 'Nothing', 'off')
Ok ($r.Outcome -eq 'nothing to switch' -and -not (Staged)) 'switch of a mod with no files and no line: nothing to switch' $r.Outcome
[IO.File]::WriteAllText((Join-Path $paks 'HudClock_P.pak.disabled'), 'both')
$r = PauseCli @('-Switch', 'HudClock', 'off')
Ok ($r.Outcome -eq 'file conflict' -and -not (Staged)) 'a pak under both names: file conflict, nothing staged' $r.Outcome
$r = PauseCli @('-Switch', 'HudClock', 'on')
Ok ($r.Outcome -eq 'file conflict' -and -not (Staged)) 'turning on with both names present: file conflict' $r.Outcome
Remove-Item (Join-Path $paks 'HudClock_P.pak.disabled')
Reset-Pause
$null = Stage @(@{ Op = 'put'; Owner = 'ModY'; Target = "$MR\ModY\Scripts\main.lua"; Text = '-- y' })
$r = PauseCli @('-Switch', 'HudClock', 'off')
Ok ($r.Outcome -eq 'changes staged' -and (Plan) -notmatch 'kind') 'switch while an install is staged: changes staged, the plan as it was' $r.Outcome
Remove-Item (Join-Path $data 'staged') -Recurse -Force

# --fail-after and --crash-after at every step of a switch (the line and the pak: 2 steps), off and on: rolled back.
foreach ($dir in 'off', 'on') {
    $allOk = $true; $detail = ''
    foreach ($mode in 'fail', 'crash') {
        foreach ($n in 0..1) {
            Reset-Pause
            if ($dir -eq 'on') { $null = PauseCli @('-Switch', 'HudClock', 'off'); $null = Apply }
            $before = Snapshot; $mb = ModsBytes
            $null = PauseCli @('-Switch', 'HudClock', $dir)
            $r = Apply "--$mode-after $n"
            if ($mode -eq 'crash') { $null = Move-Item (Join-Path $data 'staged\plan.txt') (Join-Path $tmp 'plan.saved') -Force; $null = Apply }
            $ok = (Same $before (Snapshot)) -and (SameBytes $mb (ModsBytes)) -and -not (Test-Path $recPath)
            if ($mode -eq 'fail') { $ok = $ok -and (ResultOf 'outcome') -eq 'failed' -and (Staged) }
            if (-not $ok) { $allOk = $false; $detail += "[$mode $n $(ResultOf 'outcome')/$(ResultOf 'reason') $(Diff $before (Snapshot))] " }
            if ($mode -eq 'crash') { Remove-Item (Join-Path $tmp 'plan.saved') -ErrorAction SilentlyContinue }
        }
    }
    Ok $allOk "mod switch $($dir): --fail-after and --crash-after 0..1 roll back to the old set (files, names, mods.txt), no record" $detail
}
Reset-Pause
$before = Snapshot
$null = PauseCli @('-Switch', 'HudClock', 'off')
$fs = [IO.File]::Open((Join-Path $paks 'HudClock_P.pak'), 'Open', 'Read', 'Read')
try { $r = Apply } finally { $fs.Dispose() }
Ok ((ResultOf 'outcome') -eq 'failed' -and (ResultOf 'reason') -eq 'locked' -and (Same $before (Snapshot)) -and (Staged)) 'a locked pak: the switch fails (locked), rolled back, still staged' (Result)
$r = Apply
Ok ((ResultOf 'outcome') -eq 'applied' -and (Test-Path (Join-Path $paks 'HudClock_P.pak.disabled'))) 'the pak unlocked: the switch applies at the next exit'
