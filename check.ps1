<#
.SYNOPSIS
  Judges one run of core from UE4SS.log.
.DESCRIPTION
  Prints core's, the test dependent's and UE4SS's relevant lines, then checks the patterns the scenario needs.
  A pattern must match somewhere; "!pattern" must match nowhere; "#N|pattern" must match exactly N lines;
  "?pattern" is a soft check: reported as "warn:" when it does not match, without failing the run; "?!pattern" is a soft
  check that it matches nowhere.
  Exit code 1 when any check fails; otherwise prints "All checks passed."
  Core's name, the test dependent's name (<name>SkelTest) and the version come from mod.json.
.EXAMPLE
  ./check.ps1 -Log C:\...\nuclear-nightmare\dumps\v8.1.2-build26193463\nucleus\skeleton.log -Scenario skeleton
  ./check.ps1 -Instance C:\...\nuclear-nightmare\game-instances\v8.1.2-build26193463 -Scenario bad-input
  ./check.ps1 -Log C:\...\my-hand-test.log -Scenario manual
  ./check.ps1 -Instance C:\...\nuclear-nightmare\game-instances\v8.1.2-build26193463 -Scenario ui
  ./check.ps1 -Log C:\...\nuclear-nightmare\dumps\v8.1.2-build26193463\nucleus\ui.vm.log -Scenario ui -Target vm
.NOTES
  -Target vm (a log from run.ps1 -Target vm): the VM's game shares the CPU with the host, so the one timing assertion
  inside a functional scenario, ui's "no steady-state hud tick over 1 ms" (hud slow tick ... steady state), is a soft
  check there; soak judges only timing and is refused.
#>
param(
    [string] $Instance,
    [string] $Log,
    [ValidateSet('skeleton', 'no-native', 'no-pak', 'bad-input', 'ui', 'journal', 'themes', 'menu', 'kinds', 'createserver', 'mapmod', 'mapold', 'items', 'generators', 'gameinsert', 'pausemenu', 'winmatch', 'nativerow', 'worldhelp', 'worldhelp-stock', 'intercept', 'scope-host', 'unverified', 'controls', 'controls-restart', 'image', 'shadow', 'listsel', 'dropdown-gc', 'modswitch', 'orphan', 'dependents', 'soak', 'manual', 'net-host', 'net-client', 'net-vanilla-host',
                 'presence-host', 'presence-client', 'presence-vanilla-host', 'mapjoin-host', 'mapjoin-client', 'mapjoin-client-old', 'mapjoin-client-missing', 'mapjoin-client-outdated')]
    [string] $Scenario = 'skeleton',
    [ValidateSet('host', 'vm')] [string] $Target = 'host',
    [switch] $NoRegion # mapmod: the fixture had no map.region
)
if ($Target -eq 'vm' -and $Scenario -eq 'soak') { Write-Host 'FAIL: soak judges tick timing and is valid only on the host (run.ps1 without -Target vm).'; exit 1 }
# Timing inside functional scenarios: hard on the host, soft in the VM (its game shares the CPU with the host's).
$hard = if ($Target -eq 'vm') { '?!' } else { '!' }
$slowWarnOk = if ($Target -eq 'vm') { 'hud slow tick ' } else { 'hud slow tick .*(; HUD event: |steady state, a Lua GC step ran inside it)' }
$manifest = Get-Content (Join-Path $PSScriptRoot 'mod.json') -Raw | ConvertFrom-Json
$name = $manifest.name
$version = $manifest.version
# A dev build (build.ps1 from the workspace) stamps the version the next release will get; the repo's mod.json stays at the last release.
$nextTool = & git -C $PSScriptRoot rev-parse --path-format=absolute --git-common-dir 2>$null | ForEach-Object { Join-Path (Split-Path (Split-Path (Split-Path $_))) 'tools/release/next-version.ps1' }
if ($nextTool -and (Test-Path -LiteralPath $nextTool) -and -not $env:NN_CI) {
    $nv = @(& (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File $nextTool -Repo $PSScriptRoot -Offline 2>$null)
    if ($LASTEXITCODE -eq 0 -and $nv.Count -eq 1 -and "$($nv[0])" -match '^\d+\.\d+\.\d+$') { $version = "$($nv[0])" }
}
$t = "${name}SkelTest"
$N = [regex]::Escape($name); $T = [regex]::Escape($t); $Ver = [regex]::Escape($version)
$Floor = [regex]::Escape("$($manifest.compat.floor)")   # story 18: core's compatibility floor, in its READY line
$Peer = [regex]::Escape("${name}SkelPeer")   # story 15's second test dependent (scenario ui)
if (-not $Log) { $Log = Join-Path (Resolve-Path $Instance) 'NuclearNightmare\Binaries\Win64\ue4ss\UE4SS.log' }
if (-not (Test-Path $Log)) { Write-Host "FAIL: no log at $Log"; exit 1 }

$lines = @(Get-Content $Log)
Write-Host "--- $name lines ($Scenario) ---"
$lines | Where-Object {
    $_ -match "\[$N\]|\[$T\]|$N|BPModLoaderMod\] Loading mod: $N" -or
    $_ -match 'Error executing script|threw an exception|removing hook|Unhandled Exception|Failed to load dll|stack traceback|\[script_hook\]'
} | ForEach-Object { $_ -replace '^\[[^\]]+\]\s*', '' -replace '^\[Lua\]\s*', '' }

# No scenario may show an error escaping into UE4SS (a Lua error UE4SS caught and printed with a traceback, a hook
# callback that threw), an SEH fault or C++ exception inside core's natives, or a channel request failing inside core.
$always = @(
    '!Unhandled Exception'
    '!Error executing script'
    '!removing hook'
    '!stack traceback'
    '!\[script_hook\]'
    "!\[$N\] WARN feature list unavailable"   # story 18: the READY line must list the features
    "!\[$N\] native: FAULT"
    "!\[$N\] native: ERROR"
    "!internal error"
    "!\[$N\] WARN CHANNEL request failed(?!.*debug-fault-test)"   # core story 65: only the stats case's own test op may fault
    "!\[$T\] .*STEP '.*' threw"
    # UE4SS calling a registry value that is not the callback it queued (the cross-thread ExecuteInGameThread race,
    # lua/pkg/ui/hud.lua), and the old poller's lost-tick watchdog: neither may happen any more.
    '!A function requiring userdata as param #1 was called without userdata'
    '!hud tick callback still not run'
    # A successful attach is logged at DEBUG only (lua/pkg/ui/text.lua); INFO is for elements left pending.
    "!\[$T\] ui attach '"
)
$started = @(
    "\[$N\] native: loaded, version $Ver for UE4SS v3\.0\.1-1181-g83330635"
    "\[$N\] READY version=$Ver native=$Ver ue4ss=v3\.0\.1-1181-g83330635 boot=\d+ floor=$Floor features=[a-z][\w.,]*\s*$"
    "\[$N\] CHANNEL hooked .*ModActor_C:${N}_Call"
    "\[$T\] NATIVE main\.lua ${N}_NativeVersion ok=true version=$Ver ue4ss=v3\.0\.1-1181-g83330635"
    "\[$T\] NATIVE main\.lua ${N}_ClockMicros ok=true type=integer"
    "\[$T\] CONNECT ok $N $Ver \(pong $Ver boot=\d+\)"
    "\[$N\] native: GUObjectArray layout: .* scan mode contiguous chunks"
    "\[$N\] native: REF_COST calls=1 "
    "!\[$T\] FAIL "
    "!\[$N\] ERROR"
)
$skeleton = $started + @("\[$T\] SCENARIO skeleton ", "\[$T\] END result=PASS", "!\[$T\] DEBUG ui attach")
# Story 8 AC 11: the Border around the text (alpha 0, padding 0) must not change the unstyled size. 283.8x29.2 canvas
# units is what "Nucleus skeleton: match1" measured with the bare TextBlock (V8.0, 2026-10-23); soft, since another
# core name or font changes it.
$skeleton += "?\[$T\] GEOM match1 .* desired=\(283\.8x29\.2\)"
foreach ($p in 'menu1', 'match1', 'menu2', 'match2') {
    $skeleton += "\[$T\] OK REFIND $p widget by handle -> .*WBP_${N}Text_C"
    $skeleton += "\[$T\] OK PARENT $p widget is in the live HUD canvas \(.*InventoryUI_C.*OwningCanvas\)"
    # The menu's HUD is hidden (nothing of InventoryUI_C is drawn there); every match must put the widget in the
    # canvas's top-right corner.
    $skeleton += if ($p -like 'match*') { "\[$T\] OK CORNER $p widget is in the canvas's top-right corner" } else { "\[$T\] OK (CORNER|HIDDENHUD) $p " }
    if ($p -like 'match*') {
        $skeleton += "\[$T\] REFCOST $p n=200 "
        # Story 12 AC 6: the top-right widget overlaps no drawn game widget (a FAIL line names the widget).
        $skeleton += "\[$T\] OK OVERLAP $p none: "
    }
    if ($p -ne 'menu1') {
        $skeleton += "\[$T\] OK DEREF $p previous widget from \w+ -> nil"
        $skeleton += "\[$T\] OK PATH $p previous widget path resolves=false"
    }
}
$badInput = $started + @(
    "\[$T\] SCENARIO bad-input "
    "!\[$T\] DEBUG ui attach"
    "\[$T\] OK DEREF match1 previous widget from menu1 -> nil"
    "\[$T\] OK CASE match1\.ref-destroyed "
    "\[$T\] OK CASES total=\d+ passed=\d+ failed=0"
    "\[$T\] REFCOST match1 n=200 "
    "\[$T\] OK CLOCKRT match1 "
    "\[$T\] CLOCKCOST match1 n=10000 "
    "\[$T\] END result=PASS"
)
# Every case of each group, in both worlds: the menu and the match after a map change.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'nv-ok', 'nv-arg', 'clock-ok', 'clock-mono', 'clock-arg', 'clock-nil', 'clock-str', 'clock-table', 'clock-two',
                    'wrap-clock', 'off-clock', 'ref-nil', 'ref-true', 'ref-table', 'ref-str', 'ref-float', 'ref-2\^53f', 'ref-0', 'ref--1',
                    'ref-2\^53', 'ref-interior', 'ref-misaligned', 'ref-unmappedlo', 'ref-unmappedhi', 'ref-live', 'ref-rand8',
                    'ref-rand64-6', 'deref-live', 'free-1', 'free-2', 'deref-freed', 'deref-nil', 'deref-0', 'deref-2\^53',
                    'deref-rand8', 'free-nil', 'free-0', 'free-rand8', 'wrap-ref-nil', 'ch-ping', 'ch-nil', 'ch-long-client',
                    'chd-long', 'chd-cap', 'chd-cap\+1', 'chd-empty', 'chd-unknown', 'chd-space', 'chd-longop', 'chd-garbage-ascii',
                    'chd-number', 'chd-table', 'chd-bool', 'chd-nil', 'off-nv', 'off-ref', 'off-deref', 'off-free', 'off-freed-deref',
                    # core story 45: the restart natives (no arguments; "direct" on the dev copy; start never called)
                    'restart-mode', 'wrap-restart-mode', 'has-restart', 'off-restart-mode', 'off-restart-start-1',
                    'restart-mode-1', 'restart-mode-nil', 'restart-mode-str', 'restart-mode-table', 'restart-mode-true', 'restart-mode-two',
                    'restart-start-1', 'restart-start-nil', 'restart-start-str', 'restart-start-table', 'restart-start-true', 'restart-start-two') {
        $badInput += "\[$T\] OK CASE $p\.$id "
    }
}
# Core story 83: every core.ui function, found by walking core.ui, refuses extra arguments (one extra-<path> case each, as
# many as features.lua's UI table), and the elements and window made for them are unchanged.
foreach ($p in 'menu1', 'match1') {
    $badInput += "\[$T\] OK EXTRAARGS $p cases=(\d+) of \1\b", "\[$T\] OK EXTRAKEPT $p "
    foreach ($id in 'button\.create', 'button\.setVisible', 'text\.stats', 'text\.set', 'button\.remove', 'game\.tabs\.selected',
                    'screen\.close', 'hints\.set', 'game\.worldTabs\.stats', 'debug\.audit', 'text\.tagOf') {
        $badInput += "\[$T\] OK CASE $p\.extra-$id "
    }
}
# Release 15 polish story 17: <Core>_Keep, in both worlds and off the game thread.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'none', 'one', 'three', 'object-nil', 'object-str', 'object-float', 'object-uobject', 'gi-nil', 'gi-table', 'object-0',
                    'object-neg', 'gi-huge', 'object-unknown', 'object-freed', 'gi-freed', 'context-asset', 'context-world', 'world', 'level',
                    'package', 'cdo', 'script', 'gi-object', 'class', 'again', 'font') {
        $badInput += "\[$T\] OK CASE $p\.keep-$id "
    }
    $badInput += "\[$T\] OK CASE $p\.off-keep "
}
# Map service story 17: core's map setup alive() against real UE4SS values (refused: a missing member's placeholder, a
# struct value, a TArray, an out-array entry, nil, a number, a string, a table; live: actor, class, function, world, object).
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'alive-trivial', 'alive-struct', 'alive-tarray', 'alive-remote', 'alive-nil', 'alive-num', 'alive-str', 'alive-table',
                    'alive-actor', 'alive-class', 'alive-func', 'alive-world', 'alive-obj') {
        $badInput += "\[$T\] OK CASE $p\.$id "
    }
}
# Map service story 22: the Generator marker's Lights and Doors pure checks (M.checkLights, M.checkDoors), the light sorter
# and the listing count, with hostile values, in both worlds.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'gl-lights-nil', 'gl-lights-num', 'gl-lights-func', 'gl-lights-junk', 'gl-lights-pathnum', 'gl-lights-pathfn', 'gl-lights-world',
                    'gl-lights-cap', 'gl-lights-total', 'gl-lights-twice', 'gl-lights-two-gens', 'gl-lights-ok', 'gl-doors-nil', 'gl-doors-str',
                    'gl-doors-junk', 'gl-doors-kindnum', 'gl-doors-lever', 'gl-doors-nospawn', 'gl-doors-cap', 'gl-doors-ok', 'gl-sort-nil',
                    'gl-sort-junk', 'gl-listed-nil', 'gl-listed-junk') {
        $badInput += "\[$T\] OK CASE $p\.alive-$id "
    }
}
# Map service story 20: the one-way door's pure checks (M.checkOneWay, M.checkDoorGeometry, M.doorSide, M.oneWayBlocks) and the hook
# gate (M.gateCan, M.gateEnd) with hostile values, in both worlds.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'ow-check-nil', 'ow-check-str', 'ow-check-num', 'ow-check-func', 'ow-check-ok', 'ow-geo-nil', 'ow-geo-nan', 'ow-geo-inf',
                    'ow-geo-inverse', 'ow-geo-zero', 'ow-geo-func', 'ow-side-pos', 'ow-side-nan', 'ow-side-str', 'ow-side-out', 'ow-side-in',
                    'ow-blocks-nil', 'ow-blocks-junk', 'ow-blocks-badgeo', 'ow-blocks-open', 'ow-blocks-yes', 'ow-blocks-call1', 'ow-blocks-call2',
                    'ow-blocks-callx', 'ow-gate-can-nil', 'ow-gate-can-junk', 'ow-gate-can-func', 'ow-gate-can-obj', 'ow-gate-end-nil', 'ow-gate-end-junk') {
        $badInput += "\[$T\] OK CASE $p\.alive-$id "
    }
}
# Map service story 27: the Weather marker's six settings (M.checkLook) with hostile values, in both worlds.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'alive-lk-fog-nan', 'alive-lk-fog-inf', 'alive-lk-fog-neginf', 'alive-lk-fog-str', 'alive-lk-fog-table',
                    'alive-lk-fog-func', 'alive-lk-fog-bool', 'alive-lk-fog-neg', 'alive-lk-fog-high', 'alive-lk-fog-big',
                    'alive-lk-cloud-high', 'alive-lk-cloud-str', 'alive-lk-snow-neg', 'alive-lk-snow-high', 'alive-lk-snow-nan',
                    'alive-lk-rand-num', 'alive-lk-rand-str', 'alive-lk-rand-table', 'alive-lk-rand-func', 'alive-lk-season-high',
                    'alive-lk-season-neg', 'alive-lk-season-bool', 'alive-lk-speed-high', 'alive-lk-speed-neg', 'alive-lk-speed-str',
                    'alive-lk-speed-inf', 'alive-lk-fog-nil', 'alive-lk-fog-low', 'alive-lk-fog-top', 'alive-lk-rand-false',
                    'alive-lk-rand-nil', 'alive-lk-trivial', 'alive-lk-actor') {
        $badInput += "\[$T\] OK CASE $p\.$id "
    }
}
# The UI helpers' cases (stories 7-10), in both worlds, and the calls made before connect.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'ui-watch-nil', 'ui-watch-str', 'ui-watch-two', 'ui-unwatch-str', 'ui-unwatch-float', 'ui-unwatch-unknown', 'ui-find-arg',
                    'ui-find-ok', 'ui-isvisible-arg', 'ui-watch-ok', 'ui-elements-ok', 'ui-elements-arg', 'ui-create-none', 'ui-create-noid',
                    'ui-create-emptyid', 'ui-create-numid', 'ui-create-65', 'ui-create-space', 'ui-create-text-table', 'ui-create-text-bool',
                    'ui-create-text-func', 'ui-create-place-str', 'ui-create-unknown', 'ui-style-str', 'ui-style-purple', 'ui-style-r-neg',
                    'ui-style-r-2', 'ui-style-r-str', 'ui-style-pad5', 'ui-style-bg',
                    # core story 47: wrap
                    'ui-wrap-str', 'ui-wrap-0', 'ui-wrap-31', 'ui-wrap-4097', 'ui-wrap-nan', 'ui-wrap-inf', 'ui-wrap-table',
                    'ui-wrap-overflow', 'ui-wrap-ok', 'ui-wrap-change', 'ui-wrap-drop', 'ui-wrap-setstyle', 'ui-wrap-same',
                    'ui-create-ok', 'ui-create-64', 'ui-create-num',
                    'ui-handle-write', 'ui-set-text-table', 'ui-setvis-none', 'ui-setvis-yes', 'ui-setvis-1', 'ui-set-h-forged',
                    'ui-setvis-h-table', 'ui-remove-h-nil', 'ui-isshown-h-num', 'ui-place-h-str', 'ui-place-str', 'ui-place-empty',
                    'ui-place-corner-abs', 'ui-place-typo', 'ui-place-corner-bad', 'ui-place-gap-bad', 'ui-place-off-a', 'ui-place-off-huge',
                    'ui-place-off-nan', 'ui-place-off-5000', 'ui-place-off-key', 'ui-place-off-max', 'ui-place-near-mic', 'ui-place-abs-str',
                    'ui-place-abs-anchor', 'ui-place-abs-9000', 'ui-place-abs-offset', 'ui-place-abs-ok', 'ui-remove-ok', 'ui-remove-again',
                    'ui-removed-set', 'ui-removed-isshown', 'ui-removed-setvis', 'ui-removed-place', 'ui-recreate', 'ui-stats', 'ui-hud-stats',
                    'off-ui-create', 'off-ui-set', 'off-ui-setstyle', 'off-ui-setvis', 'off-ui-remove', 'off-ui-isshown', 'off-ui-place',
                    'off-ui-elements', 'off-ui-find', 'off-ui-watch', 'off-ui-unwatch', 'off-ui-isvisible', 'off-ui-after',
                    'ui-overlaps-two', 'ui-overlaps-hidden', 'ui-overlaps-h-table', 'ui-overlaps-h-nil', 'ui-overlaps-h-num',
                    'ui-overlaps-h-str', 'ui-overlaps-h-forged', 'ui-removed-overlaps', 'off-ui-overlaps',
                    # story 13: the journal watcher and the journal host
                    'ui-journal-watch-nil', 'ui-journal-watch-1', 'ui-journal-watch-str', 'ui-journal-watch-table', 'ui-journal-watch-two',
                    'ui-journal-unwatch-forged', 'ui-journal-unwatch-hudtoken', 'ui-journal-unwatch-str', 'ui-journal-unwatch-float',
                    'ui-journal-unwatch-nil', 'ui-journal-unwatch-table', 'ui-journal-unwatch-two', 'ui-journal-isopen-arg',
                    'ui-journal-isopen-ok', 'ui-journal-find-arg', 'ui-journal-find-ok', 'ui-journal-watch-ok', 'ui-journal-stats',
                    'ui-create-journal-near', 'ui-place-host', 'ui-place-host-num', 'ui-place-host-journal-near', 'ui-place-host-journal-ok',
                    'ui-isshown-journal', 'off-ui-journal-watch', 'off-ui-journal-unwatch', 'off-ui-journal-isopen', 'off-ui-journal-find',
                    # story 19: journal regions (the I/O matrix's error rows; a corner in and near each region), elements(host)
                    'ui-elements-bogus', 'ui-elements-two', 'ui-elements-hud', 'ui-elements-journal',
                    'ui-place-region-hud', 'ui-place-inset-hud', 'ui-place-region-spine', 'ui-place-region-num', 'ui-place-inset-huge',
                    'ui-place-inset-num', 'ui-place-near-region-key', 'ui-place-near-inset-key', 'ui-place-abs-region-key', 'ui-place-abs-inset-key',
                    'ui-place-near-hud-map', 'ui-place-journal-near-corner',
                    'ui-place-region-ammo', 'ui-place-region-binder', 'ui-place-region-cover', 'ui-place-region-map',
                    'ui-place-region-map-header', 'ui-place-region-match', 'ui-place-region-page-left', 'ui-place-region-page-right',
                    'ui-place-region-tasks', 'ui-place-near-ammo', 'ui-place-near-binder', 'ui-place-near-cover', 'ui-place-near-map',
                    'ui-place-near-map-header', 'ui-place-near-match', 'ui-place-near-page-left', 'ui-place-near-page-right',
                    'ui-place-near-tasks',
                    # story 14: panels and their reordering (AC 5), and the panel functions off the game thread
                    'ui-panel-create-none', 'ui-panel-create-unknown', 'ui-panel-create-noid', 'ui-panel-layout-grid', 'ui-panel-layout-num',
                    'ui-panel-gap-3', 'ui-panel-gap-huge', 'ui-panel-place-str', 'ui-panel-style-purple', 'ui-panel-create-ok', 'ui-panel-in-panel',
                    'ui-panel-place-in-panel', 'ui-panel-child-num', 'ui-panel-child-str', 'ui-panel-child-forged', 'ui-panel-child-text',
                    'ui-panel-child-corner', 'ui-panel-child-33', 'ui-panel-setvis-yes', 'ui-panel-setstyle-str', 'ui-text-set-on-panel',
                    'ui-panel-id-taken', 'ui-panel-setorder-missing', 'ui-panel-setorder-dup', 'ui-panel-setorder-other', 'ui-panel-setorder-removed',
                    'ui-panel-setorder-nonhandle', 'ui-panel-setorder-forged', 'ui-panel-setorder-nontable', 'ui-panel-setorder-nil',
                    'ui-panel-setorder-holes', 'ui-panel-setorder-two', 'ui-panel-move-0', 'ui-panel-move-n1', 'ui-panel-move-float',
                    'ui-panel-move-str', 'ui-panel-move-nil', 'ui-panel-move-other', 'ui-panel-move-removed', 'ui-panel-move-forged',
                    'ui-panel-order-unchanged', 'ui-panel-move-ok', 'ui-panel-setorder-ok', 'ui-panel-order-arg', 'ui-panel-remove-ok',
                    'ui-panel-remove-again', 'ui-panel-removed-child', 'ui-panel-removed-order', 'ui-panel-removed-intent',
                    'off-ui-panel-create', 'off-ui-panel-setstyle', 'off-ui-panel-setvis', 'off-ui-panel-remove', 'off-ui-panel-isshown',
                    'off-ui-panel-order', 'off-ui-panel-setorder', 'off-ui-panel-move',
                    # story 15: buttons (AC 7) and the button functions off the game thread
                    'ui-button-create-none', 'ui-button-create-unknown', 'ui-button-create-noid', 'ui-button-onclick-missing',
                    'ui-button-onclick-str', 'ui-button-onclick-num', 'ui-button-onclick-table', 'ui-button-label-table',
                    'ui-button-label-bool', 'ui-button-label-65', 'ui-button-host-hud', 'ui-button-host-default', 'ui-button-enabled-yes',
                    'ui-button-enabled-num', 'ui-button-style-pink', 'ui-button-place-str', 'ui-button-in-hud-panel', 'ui-button-create-ok',
                    'ui-button-isshown-closed', 'ui-button-place-hud', 'ui-button-panel-to-hud', 'ui-button-setlabel-table',
                    'ui-button-setlabel-65', 'ui-button-setenabled-yes', 'ui-button-setenabled-nil', 'ui-button-setvis-1',
                    'ui-button-remove-ok', 'ui-button-remove-again', 'ui-button-removed-setlabel', 'ui-button-removed-isshown', 'ui-button-stats',
                    'off-ui-button-create', 'off-ui-button-setlabel', 'off-ui-button-setenabled', 'off-ui-button-setvis',
                    'off-ui-button-remove', 'off-ui-button-isshown',
                    # UI design system story 8: button.create's variant (a number, a table, an unknown name, 300 characters, off-thread)
                    'ui-button-variant-num', 'ui-button-variant-table', 'ui-button-variant-unknown', 'ui-button-variant-300',
                    'off-ui-button-variant-off') {
        $badInput += "\[$T\] OK CASE $p\.$id "
    }
    foreach ($fn in 'setstyle', 'setvis', 'remove', 'isshown', 'order', 'setorder', 'move') {
        foreach ($h in 'nil', 'num', 'forged', 'text') { $badInput += "\[$T\] OK CASE $p\.ui-panel-$fn-h-$h " }
    }
    foreach ($fn in 'setlabel', 'setenabled', 'setvis', 'remove', 'isshown') {
        foreach ($h in 'nil', 'num', 'forged', 'text') { $badInput += "\[$T\] OK CASE $p\.ui-button-$fn-h-$h " }
    }
}
# Story 21 (Mod Manager story 2, core 0.7.0): the menu entry, the menu and screen hosts, lists, rows and the game look
# with bad values, in both worlds (no title-screen menu is open in either, so screen.open refuses), and every new
# function off the game thread.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'mm-entry-none', 'mm-entry-str', 'mm-entry-unknown', 'mm-entry-noid', 'mm-entry-space', 'mm-entry-65', 'mm-label-nil',
                    'mm-label-str', 'mm-label-noen', 'mm-label-lower', 'mm-label-17', 'mm-label-empty', 'mm-label-65', 'mm-label-num',
                    'mm-label-key-digit', 'mm-label-key-long', 'mm-label-key-num', 'mm-onclick-nil', 'mm-onclick-str', 'mm-style-preset',
                    'mm-style-num', 'mm-style-tpreset', 'mm-style-key', 'mm-style-font-500', 'mm-style-font-15', 'mm-style-font-float',
                    'mm-style-color-2', 'mm-style-color-str', 'mm-style-bold', 'mm-style-italic', 'mm-entry-ok', 'mm-entry-second',
                    'mm-remove-nil', 'mm-remove-num', 'mm-remove-forged', 'mm-remove-ok', 'mm-remove-again', 'mm-entry-after-remove',
                    'mm-isopen-arg', 'mm-isopen-ok', 'mm-watch-nil', 'mm-watch-str', 'mm-unwatch-forged', 'mm-unwatch-str', 'mm-watch-ok',
                    'mm-screen-open-none', 'mm-screen-open-unknown', 'mm-screen-open-noid', 'mm-screen-open-close', 'mm-screen-open-nomenu',
                    'mm-screen-close-nil', 'mm-screen-close-num', 'mm-screen-close-forged', 'mm-screen-isopen-nil', 'mm-screen-isopen-num',
                    'mm-screen-isopen-forged', 'mm-screen-top-arg', 'mm-screen-top-ok', 'mm-screen-watch-nil', 'mm-screen-unwatch-forged',
                    'mm-screen-unwatch-float', 'mm-screen-watch-ok', 'mm-elements-menu', 'mm-elements-screen', 'mm-place-screen-num',
                    'mm-place-screen-forged', 'mm-place-menu-near', 'mm-place-menu-region', 'mm-place-fill-alone', 'mm-text-menu-ok',
                    'mm-look-bad', 'mm-font-bad', 'mm-font-plain', 'mm-font-game-ok', 'mm-list-none', 'mm-list-unknown', 'mm-list-size-nil',
                    'mm-list-size-str', 'mm-list-size-w31', 'mm-list-size-h4097', 'mm-list-size-nan', 'mm-list-hud', 'mm-list-hud-default',
                    'mm-list-ok', 'mm-list-in-list', 'mm-list-in-panel', 'mm-row-unknown', 'mm-row-hud', 'mm-row-ok', 'mm-row-in-panel-ok',
                    'mm-row-in-row', 'mm-list-in-row', 'mm-fill-0', 'mm-fill-17', 'mm-fill-str', 'mm-fill-list', 'mm-row-child-17',
                    'mm-button-in-row-ok', 'mm-row-setvis-yes', 'mm-row-isshown-ok', 'mm-list-child-257', 'mm-list-setvis-1',
                    'mm-list-setstyle-game', 'mm-list-isshown-ok', 'mm-list-h-text', 'mm-list-h-forged', 'mm-list-remove-ok',
                    'mm-list-remove-again', 'mm-list-removed-row') {
        $badInput += "\[$T\] OK CASE $p\.ui-$id "
    }
    foreach ($id in 'menu-entry', 'menu-removeentry', 'menu-isopen', 'menu-watch', 'menu-unwatch', 'screen-open', 'screen-close', 'screen-isopen',
                    'screen-top', 'screen-watch', 'screen-unwatch', 'list-create', 'list-setstyle', 'list-setvis', 'list-remove', 'list-isshown',
                    'row-create', 'row-setstyle', 'row-setvis', 'row-remove', 'row-isshown') {
        $badInput += "\[$T\] OK CASE $p\.off-ui-$id "
    }
}
foreach ($id in 'pre-create', 'pre-watch', 'pre-find', 'pre-elements', 'pre-overlaps', 'pre-journal-watch', 'pre-journal-isopen', 'pre-panel-create', 'pre-panel-move', 'pre-button-create', 'pre-game-watch', 'pre-game-unwatch', 'pre-game-isopen',
            'pre-th-get', 'pre-th-names') { $badInput += "\[$T\] OK CASE $id " }   # pre-th-*: UI design system story 1
$badInput += "\[$T\] OK CASES before-connect recorded=12"
$badInput += "\[$T\] OK CASES game before-connect recorded=3"   # core story 31
# Story 18: versioning. connect's bad needs (AC 5), the compatibility rule on this core (AC 1-3), core.has and
# core.features (AC 4) and the deprecated op (AC 8), in both worlds.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'ver-need-missing', 'ver-need-empty', 'ver-need-ge', 'ver-need-gex', 'ver-need-short', 'ver-need-lt', 'ver-need-tilde',
                    'ver-need-300', 'ver-need-num', 'ver-need-table', 'ver-need-space', 'ver-need-10digits', 'ver-opts-nil', 'ver-opts-mod-num',
                    'ver-accept-1', 'ver-accept-2', 'ver-accept-3', 'ver-accept-4', 'ver-accept-5', 'ver-accept-6', 'ver-accept-7', 'ver-accept-8',
                    'ver-core-old', 'ver-core-old-caret', 'ver-floor', 'ver-features-declared', 'ver-features-copy',
                    'ver-has-known-ui\.text', 'ver-has-known-ui\.panel', 'ver-has-known-ui\.button', 'ver-has-known-ui\.journal',
                    'ver-has-known-call', 'ver-has-known-ref', 'ver-has-unknown', 'ver-has-fn', 'ver-has-num', 'ver-has-empty', 'ver-has-300',
                    'ver-has-nil', 'ver-has-none', 'ver-has-table', 'ver-has-bool', 'ver-has-skip', 'ver-deprecated-1', 'ver-deprecated-2',
                    'modid-require', 'modid-nil', 'modid-none', 'modid-num', 'modid-table', 'modid-10k', 'modid-prefix', 'modid-ok') {
        $badInput += "\[$T\] OK CASE $p\.$id "
    }
}
$Probe = [regex]::Escape("${t}Need")
$badInput += @(
    # Each bad need is one clean line from the probe (12 per world), and nothing else from it.
    "#24|\[$Probe\] ERROR connect: need .* will not run\.\s*$"
    "#24|\[$Probe\] "
    "\[$T\] FEATURES [a-z][\w.,]*\s*$"
    # AC 8: one DEPRECATED line for this dependent in the whole session (four calls, two worlds).
    "#1|\[$T\] WARN DEPRECATED channel op 'deprecated-test'; use 'version' instead\."
)
# Map service story 3: the objectives natives. Their bad values in both worlds and off the game thread; the writers
# refused in the standalone menu; in the match a manager of the test's own filled, read back, refused a second fill,
# and one task's TraitorState set and cleared; the forced missing struct member through core's test-only DLL
# (<name>SkelNative); a destroyed manager; and the three called during main.lua, before the first engine tick.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'obj-set-noargs', 'obj-set-one', 'obj-set-0tasks', 'obj-set-odd', 'obj-set-65', 'obj-set-64', 'obj-set-path-num',
                    'obj-set-path-float', 'obj-set-area-nil', 'obj-set-id-num', 'obj-set-text-table', 'obj-set-text-bool', 'obj-set-text-func',
                    'obj-set-path-obj', 'obj-set-path-empty', 'obj-set-path-513', 'obj-set-path-512', 'obj-set-path-noslash', 'obj-set-path-utf8',
                    'obj-set-path-ctrl', 'obj-set-area-empty', 'obj-set-area-129', 'obj-set-area-128', 'obj-set-area-utf8', 'obj-set-area-tab',
                    'obj-set-text-empty', 'obj-set-text-257', 'obj-set-text-256', 'obj-set-text-utf8', 'obj-set-id-empty', 'obj-set-id-65',
                    'obj-set-id-64', 'obj-set-id-space', 'obj-set-id-slash', 'obj-set-id-utf8', 'obj-set-dup', 'obj-set-dup-later',
                    'obj-set-missing', 'obj-set-nonmanager', 'obj-set-class', 'obj-set-cdo',
                    'obj-desc-noargs', 'obj-desc-two', 'obj-desc-num', 'obj-desc-nil', 'obj-desc-table', 'obj-desc-empty-path', 'obj-desc-513',
                    'obj-desc-noslash', 'obj-desc-utf8', 'obj-desc-missing', 'obj-desc-nonmanager', 'obj-desc-cdo',
                    'obj-trait-noargs', 'obj-trait-two', 'obj-trait-four', 'obj-trait-path-num', 'obj-trait-id-num', 'obj-trait-id-nil',
                    'obj-trait-state-str', 'obj-trait-state-int', 'obj-trait-state-nil', 'obj-trait-state-table', 'obj-trait-noslash',
                    'obj-trait-id-empty', 'obj-trait-id-65', 'obj-trait-id-space', 'obj-trait-missing', 'obj-trait-nonmanager', 'obj-trait-cdo',
                    'off-obj-set', 'off-obj-set-bad', 'off-obj-desc', 'off-obj-desc-bad', 'off-obj-trait', 'off-obj-trait-bad') {
        $badInput += "\[$T\] OK CASE $p\.$id "
    }
}
foreach ($id in 'obj-set-standalone', 'obj-trait-standalone', 'obj-desc-standalone') { $badInput += "\[$T\] OK CASE menu1\.$id " }
foreach ($id in 'obj-desc-empty', 'obj-trait-unfilled', 'obj-set-ok', 'obj-desc-filled', 'obj-set-second', 'obj-desc-unchanged', 'obj-trait-unknown',
                'obj-desc-after-unknown', 'obj-trait-ok', 'obj-desc-trait', 'obj-trait-off', 'obj-desc-trait-off', 'obj-game-tick', 'obj-desc-game-tick',
                'obj-missing-Actors', 'obj-missing-Tasks', 'obj-missing-State', 'obj-missing-Description', 'obj-missing-UniqueIdentifier',
                'obj-missing-TraitorDescription', 'obj-missing-TraitorState', 'obj-missing-key', 'obj-missing-nowrite', 'obj-missing-control',
                'obj-set-destroyed', 'obj-desc-destroyed', 'obj-trait-destroyed') {
    $badInput += "\[$T\] OK CASE match1\.$id "
}
foreach ($id in 'pre-obj-set', 'pre-obj-desc', 'pre-obj-trait') { $badInput += "\[$T\] OK CASE $id " }
# Map service story 9: the map setup signal (<name>.map.setup) read from the test's own Lua state during main.lua, in
# the menu and in the stock match (listen host): exactly "none" each time.
foreach ($id in 'pre-map-signal', 'menu1.map-signal', 'match1.map-signal') { $badInput += "\[$T\] OK CASE $([regex]::Escape($id)) " }
# Mod Manager story 5: the settings service. core.settings and the ops with bad values in both worlds and off the game
# thread; the title-screen window (test.mode); the cross-state change (SkelPeer sets test.count, this test's watcher
# sees it within 1 s, rev +1); the restart setting; SkelPeer's corrupt settings.json (one WARN), SkelTest's missing one
# (one info line). After the run (with -Instance) the test dependent's settings.json is read back below.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'set-get-ok', 'set-get-nil', 'set-get-num', 'set-get-table', 'set-get-empty', 'set-get-unknown', 'set-get-preset', 'set-getall-ok',
                    'set-getall-arg', 'set-set-unknown', 'set-set-keynum', 'set-set-float', 'set-set-61', 'set-set-enum-x', 'set-set-nan', 'set-set-inf',
                    'set-set-bool-str', 'set-set-nilval', 'set-set-table', 'set-set-three', 'set-set-readonly', 'set-set-lobby', 'set-set-flag-ok',
                    'set-get-flag', 'set-set-flag-back', 'set-set-ratio-ok', 'set-set-ratio-back', 'set-set-menu', 'set-watch-nil', 'set-watch-str',
                    'set-unwatch-str', 'set-unwatch-float', 'set-unwatch-unknown', 'set-watch-ok', 'set-describe-dots', 'set-describe-65',
                    'set-describe-nil', 'set-describe-unknown', 'set-describe-core', 'set-describe-own', 'set-setfor-dots', 'set-setfor-65',
                    'set-setfor-unknown', 'set-setfor-core', 'set-setfor-peer-99', 'set-setfor-num', 'ch-set-get-num', 'ch-set-get-table',
                    'chd-set-get-none', 'chd-set-get-empty', 'chd-set-get-dots', 'chd-set-get-slash', 'chd-set-get-65', 'chd-set-get-unknown',
                    'chd-set-get-core', 'chd-set-get-own', 'chd-set-set-none', 'chd-set-set-brace', 'chd-set-set-array', 'chd-set-set-deep',
                    'chd-set-set-long', 'chd-set-set-dup', 'chd-set-set-nomod', 'chd-set-set-dots', 'chd-set-set-novalue', 'chd-set-set-unknownkey',
                    'chd-set-set-badvalue', 'chd-set-set-nan', 'chd-set-set-readonly', 'chd-set-set-unknownmod', 'chd-set-set-garbage',
                    'set-restart-get', 'set-restart-pending',
                    'off-set-get', 'off-set-getall', 'off-set-set', 'off-set-setfor', 'off-set-describe', 'off-set-watch', 'off-set-unwatch') {
        $badInput += "\[$T\] OK CASE $p\.$id "
    }
}
$badInput += @(
    "\[$T\] OK CASE menu1\.set-restart "
    "\[$N\] READY .* features=(\S*,)?settings(,\S*)?\s*$"
    "#1|\[$N\] settings: ${T}: no settings\.json; using the declared defaults\s*$"
    "#1|\[$N\] WARN settings: ${Peer}: settings\.json is corrupt "
    "!\[$N\] WARN settings: $T"
    "!\[$N\] WARN settings: .*could not write"
    "!\[$N\] (WARN|ERROR) settings: ${N}: "   # UI design system story 1: core declares its own Theme setting; its values file is never a problem
    "\[$Peer\] PEERGET peer\.level ok=true value=2\s*$"
    "#1|\[$Peer\] PEERSET $T test\.count=42 ok=true result=true\s*$"
    "#1|\[$T\] SETWATCH menu1 key=test\.count value=42 "
    "\[$T\] OK SETX menu1 watcher saw test\.count=42"
    "\[$T\] OK SETX menu1 within 1 s of the peer's set"
    "\[$T\] OK SETX menu1 rev rose by one"
    "\[$T\] OK SETX menu1 get\('test\.count'\) = 42"
    "!\[$T\] WARN settings"
    "!\[$Peer\] (FAIL|ERROR|WARN)"
)
# Core story 22: core.net. Every bad publish/read/watch/unwatch and channel-op row in both worlds and off the game
# thread; the standalone and no-state results and no <name>Net in the menu; in the host match: publish then read at
# once, out of bounds (one line), absent, the namespaced fixture through the channel, exactly one <name>Net
# (replicated, always relevant, authority, no owner, this core's version, the published State), the caps.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'net-role', 'net-role-arg', 'net-pub-other', 'net-pub-nodot', 'net-pub-name33', 'net-pub-badchars', 'net-pub-10k', 'net-pub-keynum',
                    'net-pub-nil', 'net-pub-str', 'net-pub-2.5', 'net-pub-nan', 'net-pub-inf', 'net-pub-2^31', 'net-pub-2^53', 'net-pub-three',
                    'net-read-keynum', 'net-read-nodot', 'net-read-badid', 'net-read-minfloat', 'net-read-maxstr', 'net-read-minmax', 'net-read-four',
                    'net-watch-fn', 'net-watch-key', 'net-watch-minmax', 'net-unwatch-str', 'net-unwatch-unknown', 'net-watch-ok', 'net-unwatch-ok',
                    'net-unwatch-again', 'net-watch-65', 'net-ch-noeq', 'net-ch-badid', 'net-ch-badval', 'net-ch-big', 'net-ch-long', 'net-ch-none',
                    'net-modactor', 'net-count', 'off-net-publish', 'off-net-read', 'off-net-watch', 'off-net-unwatch', 'off-net-role') {
        $badInput += "\[$T\] OK CASE $p\.$([regex]::Escape($id)) "
    }
}
foreach ($id in 'net-pub-standalone', 'net-ch-standalone', 'net-read-nostate') { $badInput += "\[$T\] OK CASE menu1\.$([regex]::Escape($id)) " }
foreach ($id in 'net-pub-ok', 'net-read-ok', 'net-pub-dmg', 'net-read-oob', 'net-read-absent', 'net-ch-ns', 'net-read-ns', 'net-actor-rep', 'net-actor-owner',
                'net-actor-version', 'net-actor-state', 'net-pub-17', 'net-ch-65', 'net-pub-65') {
    $badInput += "\[$T\] OK CASE match1\.$([regex]::Escape($id)) "
}
# Core story 23: player presence. Every bad-args row of presence, watchPresence, compatible and versionsCompatible in
# both worlds and off the game thread; the local player's record (the local list) in the menu and the host match;
# absent for PlayerId 999999; the direct net-mod / net-mod-off cases (oversized, no '=', bad id, version and netCompat,
# core's own id, the 33rd entry, an unknown id, the namespaced fixture with netCompat); no <name>Presence in either
# world; the watch's "joined" for the local player; no-world (menu1, through the client's test hook).
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'pid', 'local-pid', 'local-ps', 'local-core', 'absent-pid', 'absent-mod', 'mod-33', 'compat-local', 'compat-absent', 'compat-nomod',
                    'player-str', 'player-nil', 'player-float', 'player-bool', 'player-table', 'player-2^40', 'player-notps', 'player-dead',
                    'mod-num', 'mod-empty', 'mod-badid', 'mod-65', 'mod-201', 'three', 'watch-fn', 'watch-mod', 'watch-badid', 'watch-three', 'watch-65',
                    'compat-player', 'compat-mod', 'compat-three', 'vc-1', 'vc-2', 'vc-3', 'vc-4', 'vc-short', 'vc-1000', 'vc-num', 'vc-ncnum', 'vc-above',
                    'vc-five', 'ch-big', 'ch-noeq', 'ch-badid', 'ch-badver', 'ch-ncabove', 'ch-core', 'ch-none', 'ch-long', 'ch-33', 'ch-off-unknown',
                    'ch-off-badid', 'ch-off-none', 'ch-ns', 'ns-read', 'ch-ns-off', 'ns-gone', 'count', 'watch-ok', 'watch-joined', 'unwatch', 'unwatch-again') {
        $badInput += "\[$T\] OK CASE $p\.net-presence-$([regex]::Escape($id)) "
    }
    foreach ($id in 'off-net-presence', 'off-net-watchPresence', 'off-net-compatible', 'off-net-versionsCompatible') { $badInput += "\[$T\] OK CASE $p\.$([regex]::Escape($id)) " }
}
foreach ($id in 'noworld', 'compat-noworld') { $badInput += "\[$T\] OK CASE menu1\.net-presence-$([regex]::Escape($id)) " }
# Lobby sync story 1: the host's mod list. In both worlds (standalone and the host match: this machine's own list,
# "self"): SCOPE's constants, hostMods() and watchHostMods() bad calls (an argument, a non-function, an extra argument,
# the 65th watch) and both off the game thread; net-mod's ";<scope>" refused for all, BOTH, an empty scope, two scopes and
# no pair; skeltest-both (both) and skeltest-hp (host-plus) registered, listed in order with their scopes, a watch that
# fires with them and unwatches cleanly, both removed again; no-world (menu1, through the client's test hook).
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'scope', 'self', 'arg', 'watch-fn', 'watch-nil', 'watch-extra', 'watch-65', 'ch-all', 'ch-upper', 'ch-empty', 'ch-two', 'ch-noid',
                    'ch-unlisted', 'ch-both', 'ch-hp', 'ch-same', 'listed', 'watch-ok', 'watch-fired', 'unwatch', 'unwatch-again', 'off-both', 'off-hp', 'gone') {
        $badInput += "\[$T\] OK CASE $p\.net-hostmods-$([regex]::Escape($id)) "
    }
    foreach ($id in 'off-net-hostMods', 'off-net-watchHostMods') { $badInput += "\[$T\] OK CASE $p\.$([regex]::Escape($id)) " }
}
$badInput += "\[$T\] OK CASE menu1\.net-hostmods-noworld "
$badInput += @(
    "\[$N\] READY .* features=(\S*,)?net,net\.compatible,net\.hostMods,net\.presence,net\.publish,net\.read,net\.role,net\.unwatch,net\.versionsCompatible,net\.watch,net\.watchHostMods,net\.watchPresence(,\S*)?\s*$"
    # lobby sync story 1: the test dependent's mod.json scope (client) rides net-mod
    "\[$T\] $N\.net presence: registered skeltest=0\.1\.0;client\s*$"
    "!\[$T\] WARN $N\.net presence: mod\.json "
    "\[$N\] NET HostMods written on ${N}Net_C_\d+: skeltest-both=1\.0\.0@both,skeltest-hp=1\.0\.0@host-plus\s*$"
    "!\[$N\] WARN NET could not set HostMods"
    "\[$N\] PRESENCE local player -?\d+ \(standalone\): $([regex]::Escape($name.ToLower()))=$Ver,"
    "\[$N\] PRESENCE local player -?\d+ \(host\): $([regex]::Escape($name.ToLower()))=$Ver,"
    "!\[$N\] PRESENCE spawned"
    "!\[$N\] (WARN|ERROR) PRESENCE"
    "\[$N\] NET world .*NewMainMenu.* role=standalone"
    "\[$N\] NET world .*SmallMap.* role=host"
    "#1|\[$N\] NET spawned ${N}Net_C_\d+ in .* replicates=true alwaysRelevant=true owner=none "
    "#1|\[$T\] WARN $N\.net: skeltest\.enemyDamage = 250 is outside this mod's bounds 0\.\.200"
)
$NT = [regex]::Escape("${name}SkelNative")
$badInput += @(
    "\[$T\] OK CASES main\.lua objectives recorded=3"
    "\[$NT\] native: loaded \(test only\)"
    "!\[$NT\] native: (ERROR|FAULT)"
    "#1|\[$N\] native: SET .* area='NN Area' objectives=1 tasks=2 \(Objectives replicates=1\)"
    "\[$N\] native: TRAITOR .* task 'nn_b' TraitorState=1 \(1 task\)"
    # A bad manager is one log line, besides the Lua error (story 3's matrix).
    "\[$N\] native: REFUSED ${N}_SetObjectives: .* isn't an ObjectiveManager_C"
    "\[$N\] native: REFUSED ${N}_SetObjectives: no object at /Game/NoSuch/NNNoManager\.NNNoManager"
    "\[$N\] native: REFUSED ${N}_SetObjectives: \S*Default__ObjectiveManager_C is a class default object or archetype"
    "\[$N\] native: REFUSED ${N}_SetObjectives: \S*ObjectiveManager_C_\d+ is being destroyed \(flagged Garbage\)"
    "\[$N\] native: REFUSED ${N}_DescribeObjectives: (\S*ObjectiveManager_C_\d+ is being destroyed|no object at \S*ObjectiveManager_C_\d+)"
    "\[$NT\] native: REFUSED ${N}_SetObjectives: member Description \(name prefix 'Description_'\) is missing from STaskProperties"
    "\[$N\] native: REFUSED ${N}_SetObjectives: .* isn't in the host's world \(net mode: standalone\)"
)
# Core story 84: core.world and core.alive. skeleton and the net roles log a WORLD watch line per world (judged against
# core's NET world lines below); bad-input runs every world-* and alive-* case in the menu and the match.
$world = @("\[$T\] WORLD watching", "!\[$T\] WORLD watch MISSED", "!\[$N\] WARN WORLD ", "!\[$T\] (WARN|ERROR) $N\.world")
$skeleton += $world
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'world-get', 'world-get-arg', 'world-watch-none', 'world-watch-str', 'world-watch-two', 'world-unwatch-str',
                    'world-unwatch-none', 'world-unwatch-two', 'world-unwatch-unknown', 'world-watch-ok', 'world-unwatch-ok',
                    'world-unwatch-again', 'world-watch-65', 'off-world-get', 'off-world-watch', 'off-world-unwatch',
                    'alive-none', 'alive-nil', 'alive-number', 'alive-string', 'alive-table', 'alive-function', 'alive-handle',
                    'alive-freed', 'alive-pc', 'off-alive') {
        $badInput += "\[$T\] OK CASE $p\.$([regex]::Escape($id)) "
    }
}
$badInput += @(
    "\[$T\] OK CASE pre-world-get "
    "\[$T\] OK CASE match1\.world-faulty "
    "\[$T\] OK CASE match1\.alive-spawned "
    "\[$T\] OK CASE match1\.alive-destroyed "
    "#1|\[$T\] ERROR $N\.world watch \d+ failed: world watcher raises on purpose"
    "#1|\[$T\] WARN $N\.alive: called off the game thread"
    "!\[$N\] WARN WORLD "
    "!\[$T\] WARN $N\.world"
)
# UI helpers in game (stories 7-10): what run.ps1 -Scenario ui proves unattended. END result=PASS already means every
# check the test made passed; these name the ones the stories' acceptance criteria rest on, plus core's own lines.
$ui = $started + @(
    "\[$T\] SCENARIO ui "
    "\[$T\] END result=PASS"
    "#1|\[$T\] hud seed FindAllOf\(InventoryUI_C\) call 1 "
    "!\[$T\] hud seed FindAllOf\(InventoryUI_C\) call [2-9]"
    "\[$T\] OK UIFINDALL match2 FindAllOf ran 1 time"
    "\[$T\] DEBUG ui attach (.*, )?'pre' created "
    "\[$T\] DEBUG ui attach (.*, )?'pre' reused .*\(HUD back in the viewport\)"
    "\[$T\] EVENT \d+ attached reason=HUD appeared"
    "\[$T\] EVENT \d+ shown "
    "\[$T\] EVENT \d+ lost reason=HUD gone from the viewport"
    "\[$T\] EVENT \d+ attached reason=HUD back in the viewport"
    "#1|\[$T\] WARN hud watcher \d+: "
    "#1|\[$T\] WARN text 'long': text is longer than 256 characters"
    # Story 12: with debug on, the automatic overlap check WARNs per overlapping widget (a diagnostic, allowed here); a
    # check or a widget that fails ("ui overlap check failed", "ui overlap: ... could not be checked") is not.
    "!\[$T\] WARN (?!hud watcher \d+: |text 'long': |ui overlap '|button 'b2' onClick: |DEPRECATED channel op 'deprecated-test'|$slowWarnOk)"
    "\[$T\] OK UIOVERLAP match1 'xcross' \(near the crosshair, offset x=-24\) reports the crosshair "
    "\[$T\] WARN ui overlap 'xcross': \S+[.:]Crosshair \(Image\) "
    "\[$T\] OK UIOVERLAP match1 automatic checks were scheduled"
    "!\[$T\] ERROR"
    "\[$T\] DEBUG hud tick n=\d+ "
    "\[$T\] DEBUG ui (widget\(s\) gone with the HUD; freed handle\(s\) .*'pre' |'pre': new widget .*; freed the handle)"
    # Story 7: steady-state ticks never pass 1 ms. Soft: a tick that handles a HUD event (attach after a new HUD), and
    # a steady tick a step of the Lua collector landed in (that work belongs to the whole Lua state, not to the tick).
    # Soft in the VM (-Target vm).
    "$hard\[$T\] WARN hud slow tick .*steady state\)"
    "?!\[$T\] WARN hud slow tick .*steady state, a Lua GC step"
    "?!\[$T\] WARN hud slow tick .*HUD event"
    "\[$T\] DEBUG hud prof event=attached "
    "?\[$T\] hud tick summary n="
    "\[$T\] UITICK ticks=\d+ "
    "\[$T\] OK UIDEREF match1 "
    "\[$T\] OK UIDEREF menu2 "
    "\[$T\] OK UITAG match1 "
    "\[$T\] OK UIVIS match1 "
    "\[$T\] OK UICORNER match1 'pre' top-right gap=16: "
    "\[$T\] OK UICORNER match1 'c-tl' top-left gap=8: "
    "\[$T\] OK UICORNER match1 'c-bl' bottom-left gap=32: "
    "\[$T\] OK UICORNER match1 'c-br' bottom-right gap=16: "
    "\[$T\] OK UICORNER match1 'pre' top-right gap=16 offsetX=40: "
    "\[$T\] OK UICORNER match2 'pre' top-right gap=16: "
    "\[$T\] OK UISAME match1 one widget"
    "\[$T\] OK UINOOP match1 a second set"
    "\[$T\] OK UILONG match1 "
    "\[$T\] OK UIREMOVE match1 its weak handle was freed"
    "\[$T\] OK UISTYLE match1 dim/normal is 8 units larger"
    "\[$T\] OK UISTYLE match1 background none"
    "\[$T\] OK UIHIDE match1 setVisible\(h, false\)"
    "\[$T\] OK UIABS match1 absolute centre"
    "\[$T\] OK UISTACK match1 pre, s1, s2, s3 stack 16 apart"
    "\[$T\] OK UISTACK match1 an absolute element in top-right moves nothing"
    "\[$T\] OK UISTACK match1 offset \{ x = -40 \} on s2 moves only s2"
    "\[$T\] OK UISTACK match1 hiding s2 closes the gap"
    "\[$T\] OK UISTACK match1 a two-line first element pushes the others down"
    "\[$T\] OK UISTACK match1 removing s2 closes the gap"
    "\[$T\] OK UINEAR match1 right of the crosshair, centred"
    "\[$T\] OK UINEAR match1 HideCrosshair\(true\) collapses the element"
    "\[$T\] OK UINEAR match1 HideCrosshair\(false\) brings it back"
    "\[$T\] OK UILATE match1 "
    "\[$T\] OK UIRAW match1 'pre' reused, not duplicated"
    "\[$T\] OK UIHID match2 'hid' is still hidden on the new HUD"
    "\[$T\] OK UIEVENTS "
    "\[$T\] OK UICLEAN match2 "
    # Story 14: panels on the HUD (AC 1-4, 6), through the RemoveAllWidgets re-add and the map change (AC 3).
    "\[$T\] OK UIPANEL match1 'pv' has exactly one widget"
    "\[$T\] OK UIPANEL match1 the three texts sit in its VBox in creation order"
    "\[$T\] OK UIPANEL match1 shown in order, top to bottom, 8 units"
    "\[$T\] OK UIPANEL match1 one dim box around all three"
    "\[$T\] OK UIPANEL match1 the panel stacks under 'pre'"
    "\[$T\] OK UIHPANEL match1 a horizontal panel lays its children out left to right"
    "\[$T\] OK UIPREMOVE match1 removing a panel removes its children"
    "\[$T\] OK UIPHIDE match1 hiding the middle child closes the gap"
    "\[$T\] OK UIPHIDE match1 hiding the panel hides all three"
    "\[$T\] OK UIPORDER match1 move\(panel, third, 1\) shows the third first"
    "\[$T\] OK UIPORDER match1 setOrder with the reversed list reverses them"
    "\[$T\] OK UIPORDER match1 the same three widgets"
    "\[$T\] OK UIPORDER match1 shown reversed"
    "\[$T\] OK UIPREBUILD match1 "
    "\[$T\] OK UIPMAP match2 "
    "\[$T\] OK UIPREMOVE match2 "
    # Story 15 (end of match2, on the Journal): real OS clicks, Enter, a throwing onClick, a disabled button, another
    # dependent's button (SkelPeer: its callback runs, exactly once; ours don't), two calls in a row.
    "\[$Peer\] CONNECT ok $N $Ver "
    "\[$Peer\] PEER ready: button 'peer' created"
    "#1|\[$Peer\] PEERCLICK \d+ 'peer'"
    "\[$Peer\] PEERCLICK 1 'peer'"
    "!\[$Peer\] (ERROR|WARN (?!DEPRECATED channel op 'deprecated-test'|$slowWarnOk))"
    # Story 18 AC 8: the test-only deprecated op works, and logs one DEPRECATED line per dependent (two calls each).
    "#1|\[$T\] WARN DEPRECATED channel op 'deprecated-test'; use 'version' instead\."
    "#1|\[$Peer\] WARN DEPRECATED channel op 'deprecated-test'; use 'version' instead\."
    "#2|\[$T\] DEPRECATED-OP call \d ok=true reply=$Ver\s*$"
    "#2|\[$Peer\] DEPRECATED-OP call \d ok=true reply=$Ver\s*$"
    "\[$T\] OK BHOOK match2 "
    "\[$T\] OK BPENDING match2 "
    "\[$T\] OK BMAP match2 "
    "\[$T\] OK BTAG match2 "
    "\[$T\] OK BPEER match2 "
    "\[$T\] OK BCLICK match2 a real mouse click on 'b1' ran its onClick exactly once"
    "\[$T\] OK BCLICK match2 a real mouse click on 'b2' ran its onClick exactly once"
    "#1|\[$T\] WARN button 'b2' onClick: .*b2 throws on its first click"
    "\[$T\] OK BTHROW match2 "
    "\[$T\] OK BENTER match2 "
    "\[$T\] OK BDISABLED match2 'b1' looks disabled"
    "\[$T\] OK BDISABLED match2 a real click on the disabled 'b1' ran nothing"
    "\[$T\] OK BENABLED match2 "
    "\[$T\] OK BOWNER match2 "
    "\[$T\] OK BDOUBLE match2 "
    "\[$T\] OK BCLOSED match2 "
    "\[$T\] OK BCLEAN match2 "
)
# Story 13 unattended (run.ps1 -Scenario journal): the Journal's map page as a host, opened and closed with the real
# map key twelve times (ten in a row, after a revive, after a map change). END result=PASS already means every check
# passed; these name what the acceptance criteria rest on. Timing (AC 4 and 6) is judged on the host; soft in the VM.
$soft = if ($Target -eq 'vm') { '?' } else { '' }
$journal = $started + @(
    "\[$T\] SCENARIO journal "
    "\[$T\] END result=PASS"
    "\[$T\] OK MAPKEY IA_Map is bound to the letter [A-Z] in IMC_Default"
    "\[$T\] JTREE open1 journal="
    "\[$T\] JTREE open1 MapWidget="
    "#14|\[$T\] OK JKEY \S+ the real [A-Z] key press opened the map"
    "#14|\[$T\] OK JKEY \S+ the real [A-Z] key press closed the map"
    "#14|\[$T\] OK JNEW \S+ open \d+ is a new Journal_C instance"
    "#14|\[$T\] OK JONE \S+ one widget per element in the map canvas, the panel's two in its box \(jt=1 jpanel=1 jb1=1 jb2=1\)"
    # Story 14 AC 6: the panel's order on every open; reversed while open 5 is open, kept on open 6, back on open 7.
    "#12|\[$T\] OK JORDER (open|revive|match2)\S* the panel's children in the expected order"
    "\[$T\] OK JORDER open5 applies while the map is open: box jb2,jb1"
    "\[$T\] OK JORDER open6 the panel's children in the expected order jb2,jb1"
    "\[$T\] OK JORDER open7 the panel's children in the expected order jb1,jb2"
    "#14|\[$T\] OK JPSHOWN "
    # Story 15 AC 5: one real click on 'jb1' per open (ten in a row, after a revive, after a map change), each once.
    "#14|\[$T\] OK JCLICK \S+ a real click on 'jb1' ran its onClick exactly once"
    "\[$T\] OK JCLICKALL 14 real clicks on 'jb1' over 14 opens"
    "\[$T\] JSTEPS 12 opens, average per step: canvas \d+; "
    "#13|\[$T\] OK JCORNER \S+ 'jt' in the cover's top-right, 16 inward"
    "\[$T\] OK JCORNER pn-open 'jt' in the cover's top-right, 24 inward under Polar Night"
    "#14|\[$T\] OK JCLOSED "
    # Story 19: the Journal regions, created after the ten opens and checked on the revive and map-change opens.
    "\[$T\] OK JRPENDING the region elements are created while the map is closed \(11\)"
    # Story 20: exact- and map-region elements are drawn before the poll's opened; content-sized ones stay collapsed.
    "#2|\[$T\] OK JRFIRST (revive|match2)-open 7 of 7 exact- and map-region elements shown with a valid drawn rect at the opened event"
    "#2|\[$T\] OK JRCOLLAPSE (revive|match2)-open no content-sized-region element shown while its region was not painted"
    "#2|\[$T\] OK JRSHOWN (revive|match2)-open every region element shown "
    "#2|\[$T\] JREGION (revive|match2)-open canvas \(0,0\)-\(\d+,10\d\d\)"
    "#18|\[$T\] JREGION (revive|match2)-open region \S+ \(-?\d+,-?\d+\)-\(\d+,\d+\)"
    "#2|\[$T\] OK JRNEAR (revive|match2)-open 'jn' under the map square"
    "#2|\[$T\] OK JRCOVER (revive|match2)-open 'jc' at the cover's bottom-right"
    "#2|\[$T\] OK JRCORNERS (revive|match2)-open 9 of 9 'jr-<region>' texts"
    "\[$T\] OK JEVENTS 10 opens \(and 2 theme reopens\): opened=12 closed=12 lost=0"
    "\[$T\] OK JONE revive-open "
    "\[$T\] OK JONE match2-open "
    "\[$T\] OK JGC opens "
    "\[$T\] OK JGC end "
    "\[$T\] OK JEVENTS all: opened=14 closed=14 lost=0"
    "\[$T\] OK JNEWALL 14 opens, 14 distinct"
    "\[$T\] OK JKEYALL 14 of 14 opens by the real"
    "\[$T\] OK JTRACK "
    "#1|\[$T\] WARN journal watcher \d+: "
    "\[$T\] DEBUG ui journal attach n=4 in \d+ us \(canvas \d+; 'jt' \d+ \(create \d+\); 'jb1' \d+ \(create \d+, in 'jpanel'\); 'jb2' \d+ \(create \d+, in 'jpanel'\); 'jpanel' \d+ \(create \d+, own -?\d+\); place \d+\): 'jt' created .*\(construct\)"
    # Story 20: every open's elements were attached in the Journal's Construct, none at the poll's opened.
    "!\[$T\] DEBUG ui journal attach .*\(Journal opened\)"
    "\[$T\] DEBUG ui journal closed: freed 4 widget handle\(s\)"
    "!\[$T\] ui journal attach left "
    "!\[$T\] WARN (?!journal watcher \d+: |$slowWarnOk)"
    "!\[$T\] ERROR"
    "\[$T\] DEBUG hud tick n=\d+ "
    "\[$T\] JTICK ticks=\d+ "
    "$soft\[$T\] OK JCOSTS "
    "$hard\[$T\] WARN hud slow tick .*steady state\)"
    "?!\[$T\] WARN hud slow tick .*steady state, a Lua GC step"
)
# Story 7 AC 7 unattended: 10 minutes idle in one match with one element and one watcher. The one-minute DEBUG lines
# are judged against story 7's targets below the pattern checks (every event-free window after "SOAK idle": poll
# average under 100 us, steady maximum under 500 us leaving out ticks a Lua collector step landed in; those are
# reported), with the profiler on, so the numbers include its probes.
$soak = $started + @(
    "\[$T\] SCENARIO soak "
    "\[$T\] END result=PASS"
    "#1|\[$T\] hud seed FindAllOf\(InventoryUI_C\) call 1 "
    "\[$T\] SOAK idle "
    "\[$T\] SOAKTICK ticks=\d+ .*findAll=1$"
    "\[$T\] OK SOAKONE "
    "\[$T\] DEBUG ui attach 'soak' created "
    "!\[$T\] WARN (?!ui overlap '|hud slow tick .*(; HUD event: |steady state, a Lua GC step ran inside it))"
    "!\[$T\] ERROR"
    "!\[$T\] WARN hud slow tick .*steady state\)"
    "?!\[$T\] WARN hud slow tick .*steady state, a Lua GC step"
    "?!\[$T\] WARN hud slow tick .*HUD event"
    "?\[$T\] OK SOAKEVENTS "
    "\[$T\] DEBUG hud tick n=\d+ "
    "\[$T\] DEBUG hud prof steady n=\d+ "
)
# Hand testing: only that nothing broke. What the player did (where they went, whether the HUD showed) is not judged;
# the manual test's own caught errors are soft (warn) checks.
# Story 21 (Mod Manager story 2): the menu entry, the menu host and the window stack, one launch written for the VM at
# 1280x720 (run.ps1 -Scenario menu -Target vm). END result=PASS already means every check the test made passed; these
# name the ones the acceptance criteria rest on, plus core's own lines (logged with the test's logger).
$menuChecks = $started + @(
    "\[$T\] SCENARIO menu "
    "\[$T\] OK MSETUP entry and corner text created before any key"
    "\[$T\] OK STARTUP before key: MainMenu_C in viewport=0 "
    "\[$T\] OK STARTUP menu\.isOpen=false, corner text isShown=false"
    # Core registers its menu hooks once, from a poll tick after the first MainMenu_C exists (line order checked below).
    "#1|\[$T\] ui menu hooks registered \(CommonButtonBase:HandleButtonClicked\) after the first menu "
    # Story 34: every menu gets its entry from the poll's opened (within about a second of appearing), the two
    # menus after a map change too; no Lua runs inside MainMenu_C:Construct, so UE4SS never registers a hook on it.
    "#3|\[$T\] ui menu entry 'skel-entry' inserted between OPTIONS and QUIT in \S+ \(poll\), column grew "
    "!\[$T\] ui menu entry 'skel-entry' inserted .*\(construct\)"
    "!Registered script hook .*MainMenu_C:Construct"
    "!\[$T\] WARN ui menu entry"
    "\[$T\] OK MOPEN menu\.isOpen\(\)=true"
    "\[$T\] OK MTEXT corner text isShown on the menu"
    # AC 1 and AC 4: order, pitch, x/width, look (0 fingerprint differences, like OPTIONS vs QUIT) and the backing.
    "\[$T\] OK MORDER menu1 column=\[START GAME, JOIN GAME, CUSTOMIZE, OPTIONS, SKEL ENTRY, QUIT\]"
    "\[$T\] OK MORDER menu2 column=\[START GAME, JOIN GAME, CUSTOMIZE, OPTIONS, SKEL ENTRY, QUIT\]"
    "\[$T\] OK MPITCH menu1 "
    "\[$T\] OK MPITCH menu2 "
    "\[$T\] OK MXW menu1 "
    "\[$T\] OK MXW menu2 "
    "\[$T\] OK MFP menu1 fingerprint diffs entry-vs-OPTIONS=0 \(OPTIONS vs QUIT: 0\)"
    "\[$T\] OK MFP menu2 fingerprint diffs entry-vs-OPTIONS=0 \(OPTIONS vs QUIT: 0\)"
    "\[$T\] OK MGROW menu1 "
    "\[$T\] OK MGROW menu2 "
    "\[$T\] OK MCOVER menu1 "
    "\[$T\] OK MCOVER menu2 "
    "\[$T\] OK MEXTRA menu1 "
    "\[$T\] OK MEXTRA menu2 "
    "\[$T\] OK MEXTRA menu3 "
    # The window stack's limits (I/O matrix: nested windows, a ninth window).
    "\[$T\] OK CASE menu1\.mm-screen-open-ok "
    "\[$T\] OK CASE menu1\.mm-screen-open-again "
    "\[$T\] OK CASE menu1\.mm-screen-handle-write "
    "\[$T\] OK CASE menu1\.mm-screen-open-9 "
    "\[$T\] OK CASE menu1\.mm-screen-top-8 "
    "\[$T\] OK CASE menu1\.mm-screen-isopen-w3 "
    "\[$T\] OK CASE menu1\.mm-screen-close-w1 "
    "\[$T\] OK CASE menu1\.mm-screen-top-none "
    "\[$T\] OK CASE menu1\.mm-screen-isopen-w5 "
    "\[$T\] OK CASE menu1\.mm-screen-close-again "
    "\[$T\] OK MSTACK closed w1 reason api=true, w2\.\.w8 reason parent=7 of 7"
    "\[$T\] OK MSTACK the menu holds keyboard focus"
    # AC 2: keys, hover, the real click.
    "\[$T\] OK MKEY focus on OPTIONS"
    "\[$T\] OK MKEY 1 DOWN: OPTIONS -> SKEL ENTRY"
    "\[$T\] OK MKEY 2 DOWN: SKEL ENTRY -> QUIT"
    "\[$T\] OK MKEY 3 UP: QUIT -> SKEL ENTRY"
    "\[$T\] OK MKEY 4 UP: SKEL ENTRY -> OPTIONS"
    "\[$T\] OK MHOVER "
    "\[$T\] OK MENTRY real click ran onClick exactly once \(1\)"
    "\[$T\] OK MENTRY nothing of the game's opened"
    "#1|\[$T\] MCLICK entry "
    # AC 5-7: the windows.
    "\[$T\] OK MWINA window A open and on top"
    "\[$T\] OK MWINA A's screen widget .* has keyboard focus"
    "\[$T\] OK MWINA A's list holds 40 rows"
    "\[$T\] OK MLOOKGAME fonts: "
    "\[$T\] OK MLOOKGAME brushes: "
    "\[$T\] OK MWINB A's button opened B"
    "\[$T\] OK MWINB B has keyboard focus, A doesn't"
    "\[$T\] OK MWINB A is HitTestInvisible under B"
    "\[$T\] OK MUNDERB "
    "\[$T\] OK MCLOSEB B closed \(reason api\)"
    "\[$T\] OK MCLOSEB A has keyboard focus again"
    "\[$T\] OK MWHEEL scroll offset "
    "\[$T\] OK MCOLS "
    "\[$T\] OK MROW "
    "\[$T\] OK MENTER "
    "\[$T\] OK MCLOSEA Close closed A \(reason close\)"
    "\[$T\] OK MCLOSEA the menu holds keyboard focus"
    "\[$T\] OK MCLOSEA DOWN after the close moves focus into the column"
    # AC 3: OPTIONS and START GAME as without the entry; the menu hidden; no onClick at the entry's last rect.
    "\[$T\] OK MSETTINGS a real click on OPTIONS opened Settings"
    "\[$T\] OK MSETTINGS Settings closed"
    "\[$T\] OK MSTART "
    "\[$T\] OK MHIDDEN the menu's hidden event fired"
    "\[$T\] OK MHIDDEN corner text isShown=false"
    "\[$T\] OK MLASTRECT "
    # The map changes: the menu lost; a window open across a reload lost.
    "\[$T\] OK MLOST "
    "\[$T\] OK MWINC window C lost with the map change"
    "\[$T\] SEVENT \d+ lost id=C "
    # Core story 24 (core 0.8.0): text fitting, images and icons, tooltips, on window IC over the third menu.
    "\[$T\] OK ICWIN window IC open with the icon rows"
    "\[$T\] OK ICCASES ran 70 cases"
    "\[$T\] OK ICHAS core\.has: ui\.image\.create, ui\.overflow, ui\.button\.icon"
    "\[$T\] OK ICROW the five cells of row 1 "
    # IMG: core's icons from core's pak, the five allow-listed game textures loaded by path, the spacer empty.
    "\[$T\] OK IMG ic\.on tex=T_CheckboxOn tint=1\.00,1\.00,1\.00,1\.00"
    "\[$T\] OK IMG ic\.gap tex=none tint=1\.00,1\.00,1\.00,0\.00"
    "\[$T\] OK IMG ic\.g1 tex=checkbox_ticked "
    "\[$T\] OK IMG ic\.g2 tex=checkbox_unticked "
    "\[$T\] OK IMG ic\.g3 tex=T_Settings "
    "\[$T\] OK IMG ic\.g4 tex=reset-icon "
    "\[$T\] OK IMG ic\.g5 tex=T_Question "
    "\[$T\] OK IMG ic\.cfg icon tex=T_Gear tint=0\.36,0\.41,0\.43,0\.55 \(dimmed\)"
    "\[$T\] OK IMG ic\.cfg hover colour 0\.36,0\.41,0\.43,0\.55 "
    # MEASURE: the name cut inside its column, the gear's box exactly 28x28, the image of the same size.
    "\[$T\] OK MEASURE name allotted="
    "\[$T\] OK MEASURE name right="
    "\[$T\] OK MEASURE overflow name policy=1 clipping=1; version \(none\) policy=0 clipping=0"
    "\[$T\] OK MEASURE gear box "
    "\[$T\] OK MEASURE checkbox image "
    "\[$T\] OK MEASURE spacer "
    # TIP: tooltips on the inner widgets, tags unchanged, hit-testable only with a tooltip.
    "\[$T\] OK TIP ic\.cfg Btn tooltip=CONFIGURE, CoreTag "
    "\[$T\] OK TIP ic\.on Img tooltip=ON, Img visibility 0 "
    "\[$T\] OK TIP ic\.ver Text tooltip=VERSION, root ToolTipText=\S+:ic\.ver \(the tag\), Text 0, Background 4"
    "\[$T\] OK TIP ic\.name no tooltip: Text 4, Background 3 "
    "\[$T\] OK TIP ic\.gap no tooltip: Img visibility 3 "
    "\[$T\] OK TIP ic\.dis disabled button: tooltip DISABLED TIP, icon T_Restart, opacity 1\.00, the disabled strip at 0\.20"
    "\[$T\] ICDISABLED hovered the disabled button"
    # The dimmed gear still clicks, exactly once.
    "\[$T\] OK ICCLICK the dimmed gear's real click ran onClick exactly once \(1\)"
    "#1|\[$T\] ICCLICK gear "
    "!\[$T\] ICCLICK disabled"
    "\[$T\] OK ICCLOSE window IC closed"
    "!\[$T\] WARN .*(texture|icon|tooltip|overflow)"
    # Core story 47 (core 0.30.0): a wrapped 420-character body text on window IC, measured as Slate laid it out (wrapped at
    # 360, at least three body lines, inside the card, no later resize, the same font and colour as a one-line body text),
    # and a 1,100-character wrapped text cut at 1,024 with exactly one WARN (a create and a set with the same text).
    "\[$T\] OK ICHAS core\.has: .*ui\.text\.wrap"
    "\[$T\] OK ICWRAP the wrapped text and the one-line body text are on window IC"
    "\[$T\] OK MEASURE wrap WrapTextAt=360(\.0)? \(360\)"
    "\[$T\] OK MEASURE wrap desired width "
    "\[$T\] OK MEASURE wrap desired height "
    "\[$T\] OK MEASURE wrap hug: "
    "\[$T\] OK LOOK wrap font "
    "\[$T\] OK MEASURE wrap no later resize: "
    "\[$T\] OK ICWRAP2 a 1,100-character wrapped text shows 1024 characters"
    "#1|\[$T\] WARN text 'ic\.wrap2': text is longer than 1024 characters; showing the first 1024"
    "!\[$T\] WARN text '[^']*': wrap .* not applied"
    # Mod Manager story 4 (core 0.10.0, UI-11): checkbox, choice and slider-with-number controls on window CT over the
    # third menu, driven by real clicks, a drag and typing (the I/O matrix rows), then SkelPeer's checkbox on the menu.
    "\[$T\] OK CTWIN window CT open with the controls"
    # Mod Manager v2 story 4 (core 0.25.0): 26 tb-* cases (the text box's bad input) join the 85. Mod Manager v2 story 9
    # (core 0.28.0, UI-18): 36 lr-* cases (35 bad inputs and the lr-ok control) join the 111. Design language v1 story 33 (core 0.55.0, UI-28): 10 more lr-* cases (lr-entry-*, lr-rowheight-* and the
    # lr-entry-ok control) join the 148. CTCASES is logged at the end of
    # "ct: cases", so the 6 lr-off-* cases (off the game thread, in the next step) are not in it.
    "\[$T\] OK CTCASES ran 158 cases"
    "\[$T\] OK CTHAS core\.has: ui\.slider\.create, ui\.choice\.range, ui\.checkbox\.create"
    "\[$T\] OK CTHAS core\.has: ui\.textbox, ui\.textbox\.create, ui\.textbox\.set"
    "\[$T\] OK CTHAS core\.has: ui\.focus, ui\.list\.onFocus, ui\.list\.side, ui\.screen\.actions, ui\.button\.selected, ui\.button\.setSelected, ui\.text\.minWidth, ui\.text\.align, ui\.panel\.row"
    # Mod Manager v2 story 9 (UI-18) round trips on window LR: a tile at least 56 wide, the row's vertical panel, onFocus
    # on open and on DOWN (once each), RIGHT into the side panel and LEFT back (no onFocus), key X runs the action, typing
    # x into the text box doesn't, core.ui.focus on the box and on row 3 (onFocus once), no new fault.
    "\[$T\] OK LRTILE a tile with minWidth 56 measures "
    "\[$T\] OK LRPANEL row 1 holds its vertical panel with the name and the description"
    "\[$T\] OK LROPEN open: onFocus once with lr\.r1 \(1, lr\.r1\), lr\.b1 focused"
    "\[$T\] OK LRFOCUS DOWN: onFocus once more with lr\.r2 \(2, lr\.r2\), lr\.b2 focused"
    "\[$T\] OK LRSIDE RIGHT on the row's last focusable: the side panel's first action \(focus lr\.p1\), no onFocus \(2\)"
    "\[$T\] OK LRBACK LEFT on the panel's first action: back to row 2 \(focus lr\.b2\), no onFocus \(2\)"
    "\[$T\] OK LRACTX key X: no action \(x 0\), the window open, focus kept"
    # UI design system story 32: the keyboard map's keys on a window (the two chords need the VM's real Ctrl and Shift).
    "\[$T\] OK LRKDET key F2: action details once \(1\)"
    "\[$T\] OK LRKFULL key F1: action fulltext once \(1\)"
    "\[$T\] OK LRKSEARCH key Ctrl\+F: action search once \(1\)"
    "\[$T\] OK LRKROW key Delete: action resetRow once \(1\)"
    "\[$T\] OK LRKTAB key Shift\+Delete: action resetTab once \(1\)"
    "\[$T\] OK LRKBOX F2, F1 and Delete in the typing box run nothing "
    # The Blueprint's NavKey end to end for the other three keys: Y, Q (LB) and E (RB).
    "\[$T\] OK LRACTY key Y: no action \(y 0\)"
    "\[$T\] OK LRACTQ key Q: action lb once \(1\)"
    "\[$T\] OK LRACTE key E: action rb once \(1\)"
    "\[$T\] OK LRAPI core\.ui\.focus\(text box\): true, focus lr\.q"
    "\[$T\] OK LRTYPE typing x into the box: the letter goes in \(x\), action x not run \(0\)"
    "\[$T\] OK LRESC ESCAPE leaves the box"
    "\[$T\] OK LRAPI core\.ui\.focus\(row 3\): true, focus lr\.b3, onFocus 3 with lr\.r3"
    "\[$T\] OK LRAPI core\.ui\.focus\(a text\): nil, not focusable"
    "\[$T\] OK LRSTATS no new fault \(faults 0, onFocus throws 0, action throws 0; "
    "!\[$T\] LRCB x "
    "!\[$T\] LRCB y "
    "\[$T\] OK CTROW every control is in its row"
    "\[$T\] OK CTCLASS checkbox WBP_${N}Button_C, choice WBP_${N}Choice_C, slider WBP_${N}Slider_C"
    "\[$T\] OK CT checkbox unchecked shows checkbox_unticked"
    "\[$T\] OK CT choice first frame shows ONE, prev enabled=false, next enabled=true"
    "\[$T\] OK CT range shows Default first"
    "\[$T\] OK CT slider s1 bar=150 box=150 hint=DEFAULT \(100\)"
    "\[$T\] OK CT slider s2 bar=5 box=5"
    "\[$T\] OK CT disabled row dimmed "
    "\[$T\] CTSTYLE template="
    "\[$T\] OK CTSTYLE the slider bar matches"
    "\[$T\] OK CT isShown true for the controls"
    # Checkbox click (onChange(h, true) once) and set (no callback).
    "\[$T\] OK CT checkbox click value=true calls=1 shows checkbox_ticked"
    "\[$T\] OK CT checkbox set false then true: no callback \(calls=1\)"
    # Choice arrows: next, next, prev -> option 2, three callbacks; no wrap at 1; the range's next.
    "\[$T\] OK CT choice next next prev value=2 TWO calls=3 shows TWO"
    "\[$T\] OK CT range next value=2 0 calls=1"
    "\[$T\] OK CT choice set\(1\): no callback, prev disabled"
    "\[$T\] OK CT choice prev at option 1 does nothing"
    # Slider: a drag (one callback at its end, the box followed it), typing 57, 999, abc, empty; step 0.5 typed 2.3.
    "\[$T\] OK CT slider drag value=\d+ calls=1"
    "\[$T\] OK CT slider drag box="
    "\[$T\] OK CT slider drag: Lua heard one drag end, no drag frames \(1\)"
    "\[$T\] OK CT slider typed 57 value=57 calls=2 box=57"
    "\[$T\] OK CT slider typed 999 value=200 calls=3 box=200"
    "\[$T\] OK CT slider typed abc value=200 calls=3 box=200"
    "\[$T\] OK CT slider emptied value=nil calls=4 box='' hint=DEFAULT \(100\) bar=100"
    "\[$T\] OK CT slider setDefault\(120\) moved the Default slider to 120"
    "\[$T\] OK CT slider step 0\.5 typed 2\.3 value=2\.5 calls=1"
    # Mod Manager v2 story 4: the text box. A click into its box, "type abc", ENTER: onChange (a, ab, abc) then onCommit
    # with abc once, focus back on the field; ENTER (Accept: typing again), "type x", ESCAPE: the field, abcx kept and
    # committed, the window open.
    "\[$T\] OK CTTB the text box is in row 8 \(WBP_${N}Textbox_C\)"
    "\[$T\] OK CTTB empty with its hint \(TYPE HERE\)"
    "\[$T\] OK CTTB typed abc: get=abc box=abc onChange calls=3 last=abc"
    "\[$T\] OK CTTB ENTER: onCommit once with abc, after onChange "
    "\[$T\] OK CTTB after ENTER keyboard focus is back on the field"
    "\[$T\] OK CTTB Accept, x, ESCAPE: open=true get=abcx box=abcx field focused=true"
    "\[$T\] OK CTTB ESCAPE committed abcx by the focus loss \(commits=2\)"
    "#4|\[$T\] CTCB ct\.tb "
    "#2|\[$T\] CTCB ct\.tbc "
    # Disabled: dimmed; a click, a drag and typing change nothing, no callback.
    "\[$T\] OK CT disabled click/drag/type: values unchanged \(true, 3, 4; box 4\), calls=0"
    "!\[$T\] CTCB ct\.d"
    # Reopen: values and enabled state kept; the new widget takes clicks, the old ones are gone.
    "\[$T\] OK CTREOPEN the controls are back"
    "\[$T\] OK CTREOPEN values kept: "
    "\[$T\] OK CTREOPEN the disabled row is still disabled"
    "\[$T\] OK CTREOPEN get\(\) unchanged"
    "\[$T\] OK CTREOPEN the new choice widget takes clicks"
    # onChange exactly once per real change: the callback lines this test logged, in all.
    "#1|\[$T\] CTCB ct\.cb "
    "#4|\[$T\] CTCB ct\.ch "
    "#1|\[$T\] CTCB ct\.rg "
    "#4|\[$T\] CTCB ct\.s1 "
    "#1|\[$T\] CTCB ct\.s2 "
    # Two mods: SkelPeer's checkbox heard its own click only; this mod's callbacks didn't run for it.
    "\[$Peer\] PEER ready: checkbox 'peer\.cb' created"
    "#1|\[$Peer\] PEERCB \d+ "
    "\[$Peer\] PEERCB 1 'peer\.cb' true"
    "!\[$Peer\] (ERROR|WARN (?!$slowWarnOk|button 'peer\.bound': action refused for target 'peer-target' ))"   # story 27: the two expected refusals
    "\[$T\] OK CTPEER a click on SkelPeer's checkbox ran none of this mod's callbacks"
    # The controls' own failures: none.
    "!\[$T\] WARN (checkbox|choice|slider) "
    "!\[$T\] WARN .*(click handling failed|RegisterHook failed|can't be hooked)"
    "#1|\[$T\] (OK|FAIL) CTSTYLE "
    # Core story 27 (UI-12): the card, BACK, the compact gap, keyboard and gamepad focus (window KB), then story 26's
    # window and a Mod-Manager-shaped one in the card (CARD, GEOM). Each KFOCUS line: the model and HasKeyboardFocus agree.
    "\[$T\] OK KBCASES ran 18 cases"
    "\[$T\] OK KNOCLOSE Escape on a close = false window: it stays open"
    "\[$T\] OK KFOCUS KB kb\.t1 "
    "\[$T\] OK KLOOK the focused TOGGLE shows its focus look"
    "\[$T\] OK KLOOK off: the TOGGLE that lost focus shows its own normal brush again "
    "\[$T\] OK KLOOK repeat: after a UI tick the focused TOGGLE keeps its own style saved "
    "\[$T\] OK CARD KB centred: "
    "\[$T\] OK CARD KB hugs: "
    "\[$T\] OK CARD KB contains: "
    "\[$T\] OK CARD KB padding "
    "\[$T\] OK CARD KB BACK bottom-left "
    "#3|\[$T\] OK KFOCUS KB kb\.t2 "
    "#2|\[$T\] OK KFOCUS KB kb\.g2 "
    "\[$T\] OK KCLICK Enter on the focused TOGGLE ran its onClick exactly once \(1\)"
    "#1|\[$T\] KCB kb\.t2 "
    "!\[$T\] KCB kb\.(t[13-9]|t1[0-2]|g)"
    "\[$T\] OK KFOCUS KB kb\.t10 "
    "\[$T\] OK KSCROLL row 10 "
    "\[$T\] OK KFOCUS KB kb\.t12 "
    "#2|\[$T\] OK KFOCUS KB kb\.ch "
    "\[$T\] OK KCHOICE Right on the focused choice: option 2, onChange 1"
    "\[$T\] OK KCHOICE Enter on the focused choice: nothing changes"
    "#1|\[$T\] KCB kb\.ch "
    "#2|\[$T\] OK KFOCUS KB kb\.sl "
    "\[$T\] OK KSLIDER Right on the Default slider: 6 \(defaultValue \+ step\), onChange 1"
    "\[$T\] OK KSLIDER Left: 5, onChange 2"
    "#2|\[$T\] KCB kb\.sl "
    "\[$T\] OK KFOCUS KB #close:KB "
    "\[$T\] OK KFOCUS KB2 #close:KB2 "
    "\[$T\] OK KCLOSE reason=close Escape closed the top window KB2 only"
    "\[$T\] OK KRETURN KB got its last-focused element back \(#close:KB\)"
    "\[$T\] OK KCLOSE reason=close Escape closed KB, no window left"
    "\[$T\] OK KRETURN the menu holds keyboard focus again"
    "\[$T\] SEVENT \d+ closed id=KB2 reason=close"
    "\[$T\] SEVENT \d+ closed id=KB reason=close"
    "!\[$T\] SEVENT \d+ closed id=KBN reason=close"
    "\[$T\] GEOM CT list box "
    "\[$T\] GEOM CT row ct\.row1 "
    "\[$T\] OK GEOM CT no-clip: "
    "\[$T\] OK GEOM CT-checkbox no-clip: "
    "\[$T\] OK GEOM CT-checkbox fixed-size last children arranged at their desired size"
    "\[$T\] OK CARD CT centred: "
    "\[$T\] OK CARD CT hugs: "
    "\[$T\] OK CARD CT contains: "
    "\[$T\] GEOM KBM row kbm\.r1 "
    "\[$T\] OK GEOM KBM no-clip: "
    "\[$T\] OK GEOM KBM fixed-size last children arranged at their desired size"
    "\[$T\] OK CARD KBM centred: "
    "\[$T\] OK CARD KBM hugs: "
    "\[$T\] OK CARD KBM contains: "
    "\[$T\] OK CARD KBM BACK bottom-left "
    "\[$T\] OK KFOCUS KBM kbm\.g1 "
    # Core story 28: the focused row shows the selection, the others their worn strip; the focused dimmed icon-only gear
    # has a focus face; after DOWN both move to row 2. Core story 30: the strong selection (an instance of it with the
    # theme's fill colours). UI design system story 1: KBM is nightmare (the default), whose band is alpha 0: the focused
    # row keeps its own worn strip and only the gear shows the selection (the strong look's path is in focus_test.lua).
    "\[$T\] OK KLOOK row: the focused row kbm\.r1 shows no band, its own worn strip "
    "\[$T\] OK KLOOK row: the unfocused row kbm\.r2 shows its worn strip "
    "\[$T\] OK KLOOK face: the focused gear kbm\.g1 shows a focus face "
    "\[$T\] OK KLOOK face off: the unfocused gear kbm\.g2 has no face "
    "\[$T\] OK KFOCUS KBM kbm\.g2 "
    "\[$T\] OK KLOOK row: the focused row kbm\.r2 shows no band, its own worn strip "
    "\[$T\] OK KLOOK row: the unfocused row kbm\.r1 shows its worn strip "
    "\[$T\] OK KLOOK face: the focused gear kbm\.g2 shows a focus face "
    "\[$T\] OK KLOOK face off: the unfocused gear kbm\.g1 has no face "
    # Core story 36: the pointer moves onto row 4: focus, face and band there, row 2 its worn strip (its second OK line:
    # the first is the opening step's); a DOWN key continues to row 5.
    "\[$T\] OK KFOCUS KBM kbm\.g4 "
    "\[$T\] OK KLOOK row: the focused row kbm\.r4 shows no band, its own worn strip "
    "#2|\[$T\] OK KLOOK row: the unfocused row kbm\.r2 shows its worn strip "
    "\[$T\] OK KLOOK face: the pointer rests on row kbm\.r4, not on the gear, so kbm\.g4 shows no hover look "
    "#2|\[$T\] OK KLOOK face off: the unfocused gear kbm\.g2 has no face "
    "\[$T\] OK KFOCUS KBM kbm\.g5 "
    "\[$T\] OK KLOOK row: the focused row kbm\.r5 shows no band, its own worn strip "
    "\[$T\] OK KLOOK row: the unfocused row kbm\.r4 shows its worn strip "
    "\[$T\] OK KLOOK face: the focused gear kbm\.g5 shows a focus face "
    "\[$T\] OK KLOOK face off: the unfocused gear kbm\.g4 has no face "
    "\[$T\] OK KHOVER the band followed the mouse \(hooked true, hovers [1-9]"
    "\[$T\] OK KBEND every window closed"
    # UI design system story 1 (review loop 1): window KBN in polar-night, focused with keys: the band and the chip drawn.
    "\[$T\] OK KFOCUS KBN kbn\.g2 "
    "\[$T\] OK KLOOK polar-night row: the focused row kbn\.r2 shows the solid rowFocus band "
    "\[$T\] OK KLOOK polar-night chip: the focused gear kbn\.g2 shows the accent chip "
    "\[$T\] OK KBNEND every window closed"
    # Core story 55: windows pcf and pcb log their expected card WARNs (checked below), so they are left out here.
    "!\[$T\] WARN (?!window 'pcf': 'pcf\.t\d+' reaches past the card's inner box |window 'pcb': its size \(3840 x 2160\) is larger than the viewport allows; ).*(window key|focus look|focus face|focus highlight|restoring its own|focus window|focus tick|focusing it failed|focused row|keyboard focus|input mode|clicked element|card|re-fit|BACK button|NavHandled|window rows|hover handling|focus chip|list row)"
    # Core story 38 (UI-16): window RO, drag to reorder. The ro-* group (below), then the real mouse (r3 between r5 and
    # r6, the locked barrier, three cancels, auto-scroll) and real keys (Enter held on r6's gear: Down, Down, release;
    # Enter, Down, Escape; Up at the segment top; a hover during a carry; a short Enter).
    "\[$T\] OK ROCASES ran 21 cases"
    "\[$T\] OK ROREADY hooks registered \(drag true, drop true, key release true\)"
    "\[$T\] OK ROORDER start 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16"
    "\[$T\] OK ROMCLICK a real click on r6's gear in its Draggable row \(true\) clicks it once "
    "\[$T\] OK RODRAG r3 dragged: source opacity 0\.40, line visible 3, the lift WBP_$($N)Lift_C"
    "\[$T\] OK ROORDER mouse r3 between r5 and r6: 1 2 4 5 3 6 7 8 9 10 11 12 13 14 15 16"
    "\[$T\] OK ROCB mouse 1 onReorder call\(s\) \(want 1\), last ids 1 2 4 5 3 6 "
    "\[$T\] OK ROCB inside a dependent callback"
    "#1|\[$T\] ROCB 1 1 2 4 5 3 6 7 8 9 10 11 12 13 14 15 16 inDispatch=[1-9]\d* same-handle=true"
    "\[$T\] OK RODROP the line hidden, r3 opaque again"
    "\[$T\] OK ROFOCUS RO ro\.r3 "
    "\[$T\] OK ROORDER barrier r4 at index 2, under the locked r1: 1 4 2 5 3 6 "
    "\[$T\] OK ROCB barrier 2 onReorder"
    "\[$T\] OK ROCANCEL escape: "
    "\[$T\] OK ROCANCEL right: "
    "\[$T\] OK ROCANCEL outside: "
    "\[$T\] OK ROSCROLL the offset grew "
    "\[$T\] OK ROORDER scroll r2 dropped at index "
    "\[$T\] OK ROCB scroll 3 onReorder"
    "\[$T\] OK ROFOCUS RO ro\.g6 "
    "\[$T\] OK ROFOCUS RO ro\.r6 carried"
    "\[$T\] OK ROCARRY r6 lifted 8\.0 units in the carry band"
    "\[$T\] OK ROORDER carry down 1: "
    "\[$T\] OK ROORDER carry down 2: "
    "\[$T\] OK RODROP keys: dropped, the gear not clicked"
    "\[$T\] OK ROORDER carry r6 two down: "
    "\[$T\] OK ROCB carry 4 onReorder"
    "#4|\[$T\] ROCB \d+ "
    "\[$T\] OK ROCANCEL keys: Escape restores "
    "\[$T\] OK ROCB after escape 4 onReorder"
    "\[$T\] OK ROESCCLICK the release after Escape doesn't click the gear"
    "\[$T\] OK ROEDGE Up at the segment top: handled, nothing moves"
    "\[$T\] OK ROCB edge 4 onReorder"
    "\[$T\] OK ROHOVER a hover during a carry is ignored"
    "\[$T\] OK ROTAP a short Enter clicks the gear once"
    "\[$T\] OK ROSTATS "
    "\[$T\] OK ROEND every window closed"
    "!\[$T\] WARN .*(drag handling|reorder handling|row drag|insertion line|lifted copy|carry look|carry focus|picking a row up|reorder|drag flags|row focusable|onReorder|key release)"
    "\[$T\] END result=PASS"
)
# Core story 55 (core 0.36.0): fixed windows, tabs, key hints and popups (test/SkelTest/Scripts/pieces.lua), at the end
# of the menu scenario: every matrix row a logged check; one clip WARN for pcf and one clamp WARN for pcb, nothing else.
$menuChecks += @(
    "\[$T\] OK FIXSIZE before \("
    "\[$T\] OK FIXSIZE before=\(\S+\) after=\(\S+\) equal "
    "#1|\[$T\] WARN window 'pcf': 'pcf\.t\d+' reaches past the card's inner box "
    "\[$T\] OK FIXBIG 3840x2160 clamped to the viewport less the margin"
    "#1|\[$T\] WARN window 'pcb': its size \(3840 x 2160\) is larger than the viewport allows; the card is clamped"
    "\[$T\] OK TABBUILT "
    "\[$T\] OK TABLOOK the selected tab shows the plate"
    "\[$T\] OK TABKEY 3 1 3 "
    "\[$T\] OK TABTYPE nochange "
    "\[$T\] OK TABOFF nochange "
    "\[$T\] OK TABFOCUS underline=2 selected=1 "
    "\[$T\] OK TABACCEPT "
    "\[$T\] OK HINTDEV keyboard \(T_keyboard_enter,T_keyboard_f2,T_keyboard_q,T_keyboard_e,T_keyboard_ctrl,T_keyboard_shift,T_keyboard_k,T_keyboard_escape\)"
    "\[$T\] OK HINTKB the keyboard hint shows its F2 glyph and no chip"
    "\[$T\] OK HINTCOMBO the three-key combo's label sits after its last glyph"
    "\[$T\] OK HINTNOBACK "
    "\[$T\] OK HINTDEV gamepad \(T_xbox_button_a,T_xbox_button_x,T_xbox_lb,T_xbox_rb,T_xbox_button_b\)"
    # Core story 58: debug.device("gamepad:xbox") with no pad in the VM: PadGlyph answers "no controller" for every key
    # (the native logs it once), and Kenney's Xbox glyphs stay. A host run with a pad Steam Input manages logs the other
    # form (PGANSWER ok, Steam's glyphs instead), and the "no controller" line isn't required then.
    "\[$T\] OK PGDEVICE gamepad xbox "
    if (@($lines | Where-Object { $_ -match "\[$T\] OK PGANSWER ok, a Steam pad is connected " }).Count -gt 0) {
        "\[$T\] OK PGKENNEY a Steam pad is connected: Steam's glyphs \("
        "\[$T\] OK PGANSWER ok, a Steam pad is connected "
    } else {
        "\[$T\] OK PGKENNEY Kenney's Xbox glyphs stay \(T_xbox_button_a,T_xbox_button_x,T_xbox_lb,T_xbox_rb,T_xbox_button_b\)"
        "\[$T\] OK PGANSWER no controller "
        "#1|\[$N\] native: padglyph: no controller \(Kenney's glyphs show\)"
        "!\[$N\] native: padglyph: WARN "
    }
    "\[$T\] OK HINTDEV keyboard again"
    "\[$T\] OK HINTCLICK "
    "\[$T\] OK HINTCLICKCOMBO "
    "\[$T\] OK HINTBACK close"
    "\[$T\] OK DISMISS close "
    "\[$T\] OK DISMISSCARD open "
    "\[$T\] OK DISMISSCOMMIT commit-before-close "
    "\[$T\] OK NODISMISS open "
    "\[$T\] OK PCSTATS "
    # The Spec Change Log entry of 2026-11-23: a keyed tab bar on createServer through core's native input preprocessor.
    "#1|\[$N\] native: tab keys: armed on the CommonInput preprocessor \(key names Q true LB true E true RB true FaceTop true FaceLeft true Escape true FaceRight true Delete true F true F2 true F1 true\)"
    "\[$T\] OK GAMEARM armed=true "
    "\[$T\] OK GAMETABKEY 3 1 3 "
    "\[$T\] OK GAMETABTYPE nochange \(Q while the text box types: no switch; dropped because a text box is typing"
    "\[$T\] OK GAMEDONE "
    "!\[$T\] WARN .*(LB/RB and Q/E on the|tab keys|game-screen key)"
    "!\[$T\] FAIL PCWIN"
    "!\[$T\] WARN .*(tab bar|tab look|tab hook|tab dispatch|tab .* handling|hint bar|hint box|hint swap|hint tick|hint build|backdrop|device|HintBox|committing it before)"
)
# Core story 59 (core 0.37.0): the notice bar, markers and tab reset (test/SkelTest/Scripts/marks.lua), after story 55's
# steps: every matrix row a logged check, and no WARN of the new paths.
$menuChecks += @(
    "\[$T\] OK NOTICEBUILT "
    "\[$T\] OK NOTICEFOCUS "
    "\[$T\] OK NOTICEACT 2 "
    "\[$T\] OK NOTICESIZE equal \(\S+\) \(\S+\) \(\S+\) "
    "\[$T\] OK MARKCLICK click then nothing "
    "\[$T\] OK MARKY keys noaction "
    "\[$T\] OK MARKYELSE noaction "
    "\[$T\] OK MARKTYPE nochange "
    "\[$T\] OK TABCONFIRM RESET EVERY ENEMIES SETTING TO DEFAULT\? / 2 CUSTOM VALUES IN THIS TAB GO BACK TO DEFAULT\. "
    "\[$T\] OK TABRESET 2 reset "
    "\[$T\] OK TABCANCEL none none none "
    "\[$T\] OK TABRESET0 false "
    "\[$T\] OK MKSTATS "
    "\[$T\] OK MKGAMEFOCUS "
    "\[$T\] OK GAMEMARKY keys "
    "\[$T\] OK GAMETABRESET 1 "
    # UI design system story 50: the help line in a window (test/SkelTest/Scripts/help.lua HP.steps)
    "\[$T\] OK HLWSLOT "
    "\[$T\] OK HLWKEYS "
    "\[$T\] OK HLWLONG "
    "\[$T\] OK HLWNONE "
    "\[$T\] OK HLWSTILL "
    "\[$T\] OK HLWPAD "
    "\[$T\] OK HLWMOUSE "
    "\[$T\] OK HLWMOUSE2 "
    "\[$T\] OK HLWMOUSE3 "
    "\[$T\] OK HLWTHEME "
    "\[$T\] OK CASE pieces\.pc-helpline-hints-window "
    "\[$T\] OK CASE pieces\.pc-helpline-sethelp-num "
    "\[$T\] OK CASE pieces\.pc-helpline-sethelp-ok "
    "\[$T\] OK GAMECONFIRMCLOSE "
    "\[$T\] OK MKGAMEDONE "
    "!\[$T\] FAIL (PCMWIN|MKPOINT)"
    "!\[$T\] WARN .*(notice '|marker column|row markers|marker click|onReset|reset confirm)"
)
# Core story 55: the pc-* cases at the menu scenario's phase "pieces" (PC.cases("pieces") runs the whole group there too,
# but bad-input already judges the window-free ones in both worlds). Checked here: a sample of window-free ones
# (tabs-notable, tabs-unknown, tabs-nine, tabs-hud, hints-nowin, size-w, dismiss-close, has: the group ran at the menu)
# and every case that needs an open window, which only this phase has (tabs-inlist ... hints-back-noclose).
foreach ($id in 'tabs-notable', 'tabs-unknown', 'tabs-nine', 'tabs-hud', 'hints-nowin', 'size-w', 'dismiss-close', 'has',
                'tabs-inlist', 'tabs-second-keyed', 'tabs-dis-selected', 'tabs-select-unknown', 'tabs-setbadge-long', 'tabs-setkeys-str',
                'tabs-setbadge-four', 'open-rb-keyed', 'hints-key-z', 'hints-gap', 'hints-corner', 'hints-nine', 'open-lb-hiddenkeyed',
                'hints-back-noclose') {
    $menuChecks += "\[$T\] OK CASE pieces\.pc-$id "
}
# Core story 59: the pc-* cases that need an open window (marks.lua MK.cases("pieces")), and a sample of the others.
foreach ($id in 'notice-notable', 'notice-level', 'row-onreset-nomarker', 'tabs-reset-forged', 'has59',
                'notice-inrow', 'notice-inlist', 'notice-set-empty', 'notice-set-width', 'notice-set-level', 'notice-set-one', 'notice-place-row',
                'notice-setvisible-num', 'notice-removed', 'row-setmarker-plain', 'row-marker-plain', 'row-setmarker-str', 'row-setmarker-one',
                'row-marker-ok', 'tabs-second-reset', 'open-x-resetbar', 'tabs-reset-zero', 'tabs-reset-two', 'tabs-reset-noonreset', 'tabs-reset-removed',
                'tabs-onreset-actionsx') {
    $menuChecks += "\[$T\] OK CASE pieces\.pc-$id "
}
# UI design system story 1: the theme switch (test/SkelTest/Scripts/themes.lua TH.steps), after story 59's steps: one
# window with one element of each kind read back in polar-night, then nightmare, then polar-night forced by the player setting;
# every kind changed and matched its theme's tokens (review loop 1: every field read, the slider's and text box's
# typed-text tint too, and the window card's colour); the th-* cases again; one WARN for the bad shared setting.
$menuChecks += @(
    "\[$T\] OK THEMEPUBLISHED the shared Theme setting auto equals core's described value auto"   # review loop 2: publishTheme at start
    "\[$T\] THEMESW polar-night text "
    "\[$T\] THEMESW nightmare list "
    "\[$T\] OK THEMEFORCED polar-night \(asked nightmare; setting polar-night, via settings\)"   # review loop 1: a real settings write
    "\[$T\] OK THEMEKEEP "
    "\[$T\] THEMESW polar-night card "
    "\[$T\] OK THEMESWITCH every kind changed and matches its theme's tokens \(16 kinds\)$"   # UI design system story 9: 11 + the five placed new kinds
    # Design language v1 story 1 (CAP-2): Polar Night's cyan where you are and what is on, read back against core's theme; red only on the error banner
    "\[$T\] OK PNFOCUSROW polar-night: the focused row shows the rowFocus band "
    "\[$T\] OK PNACCENT the theme's accent is cyan "
    "\[$T\] OK PNTICK polar-night: a ticked box is drawn in the accent "
    "\[$T\] OK PNTAB polar-night: the current tab's underline is the accent "
    "\[$T\] OK PNBANNER polar-night: the error banner stays red "
    # core story 53: no solid chip behind a button StyleFlat doesn't draw in a Polar Night row; shots pn-53-*, nm-53-name
    "\[$T\] OK PNFOCUS53 name: "
    "\[$T\] OK PNFOCUS53 checkbox: "
    "\[$T\] OK PNFOCUS53 dimmed: "
    "\[$T\] OK PNFOCUS53 selected: "
    "\[$T\] OK PNFOCUS53 panel: "
    "\[$T\] OK NMFOCUS53 name: "
    # UI design system story 27 (bound actions across Lua states): SkelPeer's button with a target and a check reading a
    # shared flag: its handler ran once (check true, the target handed over), and a false check, then a raising one, refused
    # the click with one core WARN each and no handler run
    "\[$Peer\] PEER ready: bound button 'peer\.bound' created"
    "\[$T\] OK BOUNDPEER SkelPeer's bound button is on the menu"
    "#1|\[$Peer\] PEERBOUND \d+ "
    "\[$Peer\] PEERBOUND 1 'peer\.bound' target=peer-target"
    "\[$T\] OK BOUNDPEER the handler ran once while the check was true \(runs 1\)"
    "\[$T\] OK BOUNDPEER a false check refused the click \(runs 1\)"
    "\[$T\] OK BOUNDPEER a raising check refused the click \(runs 1\)"
    "#1|\[$Peer\] WARN button 'peer\.bound': action refused for target 'peer-target' \(target is gone\)"
    "#1|\[$Peer\] WARN button 'peer\.bound': action refused for target 'peer-target' \(check raised: .*peer check raised on purpose"
    "#2|\[$Peer\] WARN button 'peer\.bound': action refused "
    # UI design system story 2 (CAP-7): the fidelity looks read back from the widgets, per theme (polar-night first, its
    # reopen after nightmare too), and the game's Settings opened for the side-by-side shot
    "\[$T\] FIDELITY nightmare thickness=5(\.0+)? .*card=M_NN_WornPanel1/Box button=Box/.* row=Box/.* arrows=arrow_left,arrow_right left=Collapsed sound=mouse_click_pressed,mouse_click_pressed,mouse_click_pressed$"
    "#2|\[$T\] OK FIDELITY polar-night the flat card and faces, the choice as a drop-down, its own scrollbar, the pressed sound$"
    "\[$T\] OK FIDELITY nightmare Box brushes, the worn panel, the Settings scrollbar, texture arrows collapsed at the ends, the pressed sound$"
    "\[$T\] OK THSETTINGS the game's Settings opened for the side-by-side shot"
    "#1|\[$T\] WARN the Theme setting 'dark' is not one of auto, nightmare, polar-night; using auto"
    "#1|\[$T\] WARN the Theme setting 'nucleus' is not one of auto, nightmare, polar-night; using auto"
    "!\[$T\] WARN .*(its theme's look failed|its theme's sizes were not applied|theme [a-z-]+: no ink reaches|per-state tints|the theme setter [A-Za-z]+ failed|the selection look failed)"
    # UI design system story 8 (CAP-1): the states window per theme (TH.statesSteps), every button and text box style read
    # back against the theme's buttonStyle and textboxStyle; shots th-states-<theme> and th-states-<theme>-box
    "\[$T\] OK BTNLOOK polar-night standard and primary normal, key-focused and disabled read back as the theme's buttonStyle$"
    "\[$T\] OK BTNLOOK nightmare standard and primary normal, key-focused and disabled read back as the theme's buttonStyle$"
    "\[$T\] OK BOXLOOK polar-night empty \(placeholder\), typed and focused, selected, disabled read back as the theme's textboxStyle$"
    "\[$T\] OK BOXLOOK nightmare empty \(placeholder\), typed and focused, selected, disabled read back as the theme's textboxStyle$"
    "!\[$T\] WARN .*(its state style failed|its focused state failed|its text colour failed|placeholder can't be drawn)"
)
foreach ($id in 'open-unknown', 'open-num', 'open-table', 'open-bool', 'open-long', 'style-unknown', 'style-num', 'style-long', 'style-both',
                'none-made', 'get-nil', 'get-num', 'get-x', 'get-two', 'names-arg', 'get-copy', 'names', 'setting-bad', 'setting-nucleus', 'setting-long', 'has', 'open-nucleus', 'style-nucleus', 'get-nucleus') {
    $menuChecks += "\[$T\] OK CASE pieces\.th-$id "
}
# UI design system story 3: the standard panel (test/SkelTest/Scripts/panel.lua PN.steps), after story 1's steps: a
# polar-night panel, then the same window reopened in nightmare, each matrix row a logged check in both themes; the audit on
# the good fixture (0 faults) and on the broken one (R1 to R7 each); the pn-* cases with the window ones; one WARN for
# the malformed audit request, no clip or clamp WARN for a panel, no WARN of the new paths.
foreach ($th in 'polar-night', 'nightmare') {
    $menuChecks += @(
        "\[$T\] OK PANELGAP $th "
        "\[$T\] OK TABCENTER $th "
        "\[$T\] OK RULES $th "
        "\[$T\] OK TABFACE $th "
        "\[$T\] OK FOOTERFACE $th "
        "\[$T\] OK LASTROW $th "
        "\[$T\] OK BANNERW $th "
        "\[$T\] OK GLYPHS $th "
        "\[$T\] OK SCROLL $th bar on overflow "
        "\[$T\] OK SCROLL $th focus on the last row scrolled the body"
        "\[$T\] OK SCROLL $th none after shortening "
        "\[$T\] OK ESCBACK $th escape=1 back=1 "
    )
}
$menuChecks += @(
    "\[$T\] OK BANNER3 a long banner: 3 line\(s\)" # design language story 2: once, in polar-night
    "\[$T\] OK BANNERFIXED "
    "\[$T\] OK AUDITGOOD ran elements=\d+ faults=0"
    "\[$T\] AUDIT pn-good el=\S+ kind=text role=rowTitle size=\d+ color=#[0-9a-f]{6} box=\S+"
    "\[$T\] AUDIT pn-good done elements=\d+ faults=0"
    "\[$T\] OK AUDITBROKEN R1 R2 R3 R4 R5 R6 R7 "
    "\[$T\] AUDIT pn-broken done elements=\d+ faults=[1-9]\d*"
    "\[$T\] OK PNDONE "
    "#1|\[$T\] WARN the audit request 'zz' is malformed"
    "!\[$T\] FAIL (PNWIN|PNPOINT)"
    "!\[$T\] WARN window 'pnb?': .*(reaches past|is larger than the viewport)"
    "!\[$T\] WARN .*(panel size|its panel|title block|is not a panel now|audit poll|game tabs tick|focus scroll|scrolling the focused row|game screen's back|theme setter (SetPanelMode|SetTitleBlock|SetTabBar|ScrollIntoView|SetUnderline))"
)
foreach ($id in 'title-num', 'title-empty', 'title-long', 'title-noen', 'eyebrow-notitle', 'eyebrow-num', 'area-side', 'area-corner', 'area-absolute',
                'area-nowin', 'area-gap', 'tab-num', 'tab-empty', 'tab-long', 'tab-path', 'tab-nogame', 'otherstab', 'otherstab-num', 'audit-notable',
                'audit-unknown', 'audit-notarget', 'audit-both', 'audit-label', 'audit-label-long', 'audit-forged', 'audit-host', 'audit-hostclosed',
                'request-bad', 'none-made', 'has', 'area-nopanel', 'area-host', 'audit-closed') {
    $menuChecks += "\[$T\] OK CASE pieces\.pn-$id "
}
# UI design system story 9 (kinds.lua KD.steps), after story 3's steps, in each theme: the drop-down by mouse, keys and a
# click outside, the filter line and CLEAR on R, the confirm dialog, the themed tooltip; the kd-* cases with the window
# ones; shots th-dd-open-<theme>, th-confirm-<theme>, th-tip-<theme> (and themes.lua's th-kinds-<theme>); no WARN of
# the new paths.
$kindsChecks = @()
foreach ($th in 'polar-night', 'nightmare') {
    $kindsChecks += @(
        "\[$T\] OK DDMOUSE $th opened true under true, option 6 chosen \(6 OPTION 6\), closed shows 'OPTION 6', onChange 1 "
        "\[$T\] OK DDPAD $th Enter opened \(focus #dd:o6\), Down x2, Enter chose 8 \(onChange 2\); Enter, Escape: no change \(8\), focus back on kd9\.dd"
        "\[$T\] OK DDOUTSIDE $th closed, no change \(8\), onChange 2"
        "\[$T\] OK FILTERLINE $th 'Showing 2 of 6' 1 plate, CLEAR true, R onClear 0; none: 'Showing 6 of 6' 0 plates, CLEAR hidden, R 0"
        "\[$T\] OK CONFIRM $th opened in $th, CANCEL focused \(#confirm:cancel\), Enter: onCancel 1 after the close, onConfirm 0"
        "\[$T\] OK TIPLOOK $th "
        "\[$T\] OK KDFOCUS $th keys at the open: "
        "\[$T\] OK KDFOCUS $th keys after a second: "
        "\[$T\] OK KDFOCUS $th keys after RIGHT: "
        "\[$T\] OK KDFOCUS $th pad at the open: "
        "\[$T\] OK KDFOCUS $th pad after a second: "
        "\[$T\] OK KDFOCUS $th pad after RIGHT: "
        "\[$T\] OK KDFOCUS $th one at the open: "
        "\[$T\] OK KDFOCUS $th one after a second: "
        "\[$T\] OK KDFOCUS $th mouse: "
    )
}
$kindsChecks += @(
    "\[$T\] OK KDSTATS drop-down opens \d+, chooses \d+, changes 4, placed \d+, flipped \d+, throws 0"
    "!\[$T\] FAIL (KDWIN|KDPOINT)"
    "!\[$T\] WARN .*(drop-down|filter line|badge '|progress '|spinner '|tooltip widget|confirm on|card place|close callback|theme setter (StyleBox|SetOutline|SetPlates|SetBadgeLook|SetBarLook|SetThrobberLook|SetTipLook|SetCardFlat|ViewportBox))"
)
foreach ($id in 'dd-notable', 'dd-65', 'fl-gt', 'fl-nine', 'bg-level', 'pg-nan', 'cf-text401', 'none-made', 'has',
                'cf-twice', 'cf-first-kept', 'fl-inlist', 'dd-set-range', 'dd-setopt-sel', 'dd-place-in') {
    $kindsChecks += "\[$T\] OK CASE pieces\.kd-$id "
}
$kindsChecks += "\[$T\] OK KDFOCUS polar-night trust: "
$menuChecks += $kindsChecks
# Core story 24: the ic-* group, on window IC (menu3), and every new function off the game thread.
foreach ($id in 'style-key', 'overflow-bad', 'overflow-num', 'overflow-button', 'overflow-panel', 'overflow-list', 'overflow-row', 'overflow-clip-ok',
                'img-none', 'img-args', 'img-unknown', 'img-id', 'img-kindid', 'img-src-path', 'img-src-long', 'img-src-icon', 'img-src-two',
                'img-src-empty', 'img-src-str', 'img-src-key', 'img-size-3', 'img-size-600', 'img-size-str', 'img-size-inf', 'img-size-key',
                'img-tint', 'img-style-key', 'img-dimmed', 'img-tip-hud', 'img-hud-ok', 'set-empty', 'set-unknown', 'set-dimmed', 'set-src',
                'set-str', 'set-args', 'set-forged', 'set-text', 'set-ok', 'setvis-num', 'setvis-ok', 'isshown-text', 'isshown-ok',
                'remove-forged', 'remove-ok', 'remove-again', 'removed', 'tip-empty', 'tip-513', 'tip-noen', 'tip-ctrl', 'tip-num', 'tip-tag',
                'tip-17', 'tip-args', 'tip-forged', 'btip-text', 'itip-button', 'tip-newline-ok', 'tip-hud', 'tip-place-hud', 'tip-clear-ok',
                'btn-icon-star', 'btn-icon-path', 'btn-iconsize-600', 'btn-iconsize-noicon', 'btn-dimmed', 'btn-tip-empty', 'btn-size',
                'btn-icon-ok',
                'off-image-create', 'off-image-set', 'off-image-setvis', 'off-image-remove', 'off-image-isshown', 'off-image-settip',
                'off-text-settip', 'off-button-settip') {
    $menuChecks += "\[$T\] OK CASE menu3\.ic-$id "
}
# Mod Manager story 4: the ct-* group, on window CT (menu3), and every new function off the game thread.
foreach ($id in 'cb-none', 'cb-args', 'cb-unknown', 'cb-onchange', 'cb-size-8', 'cb-size-65', 'cb-checked', 'cb-enabled', 'cb-focusable', 'cb-hud', 'cb-kindid',
                'cb-set-num', 'cb-get-choice', 'cb-get-forged', 'cb-setenabled', 'cb-setvis', 'cb-isshown-slider', 'cb-tip', 'cb-tip-create', 'cb-place', 'cb-remove-forged', 'cb-remove-slider', 'cb-label-button', 'cb-ok',
                'ch-none', 'ch-unknown', 'ch-empty', 'ch-65', 'ch-nonstring', 'ch-long', 'ch-sel-7', 'ch-sel-0', 'ch-onchange', 'ch-game', 'ch-widget',
                'ch-hud', 'ch-enabled', 'ch-tip-create', 'ch-place', 'ch-hole', 'ch-key', 'ch-setvis', 'ch-remove-forged', 'ch-isshown-checkbox',
                'ch-tip', 'ch-set-7', 'ch-get-slider', 'ch-get-forged', 'ch-setenabled', 'ch-ok',
                'rg-65', 'rg-extra-65', 'rg-step-0', 'rg-minmax', 'rg-inf', 'rg-extra', 'rg-unknown', 'rg-ok',
                'sl-none', 'sl-unknown', 'sl-minmax', 'sl-step-0', 'sl-steps', 'sl-value-out', 'sl-value-nan', 'sl-default-out', 'sl-default-inf',
                'sl-hint-65', 'sl-onchange', 'sl-hud', 'sl-enabled', 'sl-tip-create', 'sl-place', 'sl-setenabled', 'sl-setvis',
                'sl-remove-choice', 'sl-isshown-forged', 'sl-tip', 'sl-set-out', 'sl-set-noarg', 'sl-setdefault-nil', 'sl-setdefault-hint', 'sl-get-checkbox',
                'sl-get-forged', 'sl-ok', 'removed',
                'off-cb-create', 'off-cb-get', 'off-cb-set', 'off-cb-setenabled', 'off-cb-setvis', 'off-cb-remove', 'off-cb-isshown', 'off-cb-settip',
                'off-ch-create', 'off-ch-get', 'off-ch-set', 'off-ch-range', 'off-ch-setenabled', 'off-ch-setvis', 'off-ch-remove', 'off-ch-isshown',
                'off-ch-settip', 'off-sl-create', 'off-sl-get', 'off-sl-set', 'off-sl-setdefault', 'off-sl-setenabled', 'off-sl-setvis', 'off-sl-remove',
                'off-sl-isshown', 'off-sl-settip') {
    $menuChecks += "\[$T\] OK CASE menu3\.ct-$id "
}
# Core story 27: the kb-* group, on window KB (menu3): gap values and texts, every hook-noise row, an off-thread nav call,
# focus with nothing focusable, the feature names.
foreach ($id in 'gap-compact', 'gap-default', 'gap-row-compact', 'gap-tiny', 'gap-row-tiny', 'gap-place-compact', 'gap-panel-compact',
                'nav-dir-99', 'nav-act-neg', 'nav-handled', 'nav-foreign', 'nav-stale', 'nav-throwing-tag', 'nav-closed', 'nofocus', 'nofocus-keys',
                'has-focus', 'nav-offthread') {
    $menuChecks += "\[$T\] OK CASE menu3\.kb-$id "
}
# Core story 38: the ro-* group, on window RO (menu3): the new keys and row.setLocked, hook noise, off the game thread,
# the feature names.
foreach ($id in 'reorderable-str', 'onreorder-str', 'onreorder-noflag', 'list-key', 'locked-str', 'row-key', 'setlocked-args', 'setlocked-str',
                'setlocked-list', 'setlocked-forged', 'setlocked-ok', 'setlocked-removed', 'has', 'drag-foreign', 'drag-stale', 'drop-foreign',
                'navup-foreign', 'rowclick-foreign', 'rowclick-stale', 'off-setlocked', 'off-dragstart') {
    $menuChecks += "\[$T\] OK CASE menu3\.ro-$id "
}
# Core story 31 (UI-13, core 0.13.0): core.ui.game's bad-input group, in both worlds and off the game thread.
$gameCaseIds = @('watch-nope', 'watch-num', 'watch-nil', 'watch-menu', 'watch-case', 'isopen-menu', 'isopen-nil', 'isopen-table', 'isopen-two',
                 'watch-fn5', 'watch-nofn', 'watch-fnstr', 'watch-three', 'unwatch-forged', 'unwatch-menutoken', 'unwatch-float', 'unwatch-str',
                 'unwatch-nil', 'unwatch-two', 'place-near', 'place-region', 'elements', 'isopen-ok', 'watch-ok', 'unwatch-ok', 'unwatch-again', 'has')
foreach ($p in 'menu1', 'match1') {
    foreach ($id in $gameCaseIds) { $badInput += "\[$T\] OK CASE $p\.ui-game-$id " }
    foreach ($id in 'watch', 'unwatch', 'isopen') { $badInput += "\[$T\] OK CASE $p\.off-ui-game-$id " }
}
# Core story 46 (core 0.29.0): screen.open's over and returnTo with bad values (gamescreen.lua GS.overCases), in the
# game group's worlds; over-closed only where the create-server screen isn't open.
$overCaseIds = @('open-unknown46', 'over-num', 'over-menu', 'over-pause', 'ret-noover', 'ret-table', 'ret-num', 'ret-dead', 'ret-cdo', 'over-has')
foreach ($p in 'menu1', 'match1') {
    foreach ($id in $overCaseIds + 'over-closed') { $badInput += "\[$T\] OK CASE $p\.ui-screen-$id " }
}
# Core story 32 (UI-14, core 0.14.0): the game-container intent's bad-input group (gameinsert.lua), in both worlds.
$insCaseIds = @('cont-num', 'cont-empty', 'cont-65', 'cont-path', 'cont-digit', 'anchor-num', 'anchor-empty', 'anchor-65', 'anchor-name',
                'anchor-table', 'two', 'two-at', 'none', 'index-0', 'index-frac', 'index-257', 'index-nan', 'index-str', 'at-start', 'corner',
                'gap', 'near', 'absolute', 'offset', 'hud', 'menu', 'journal', 'screen', 'key', 'nocont', 'panel', 'list', 'row', 'ok', 'place-bad', 'place-hud',
                'isshown', 'remove', 'has')
foreach ($p in 'menu1', 'match1') {
    foreach ($id in $insCaseIds) { $badInput += "\[$T\] OK CASE $p\.ui-ins-$id " }
}
# Core story 62 (the pause menu as a game screen): the pm-* bad-input group (pausemenu.lua) in both worlds and, off the game
# thread, its three paths.
$pmCaseIds = @('watch-bad', 'isopen-bad', 'isopen-closed', 'watch-closed', 'unwatch-ok', 'over-closed', 'ret-table', 'ret-num', 'ret-dead', 'ret-cdo',
               'tabs', 'hints', 'place-near', 'place-region', 'container-num', 'container-missing', 'elements', 'has')
foreach ($p in 'menu1', 'match1') {
    foreach ($id in $pmCaseIds) { $badInput += "\[$T\] OK CASE $p\.pm-$id " }
    foreach ($id in 'watch', 'isopen', 'over') { $badInput += "\[$T\] OK CASE $p\.off-pm-$id " }
}
# Core story 64 (windows in a match): the wm-* bad-input group (winmatch.lua), the same cases in both worlds and, off the game thread, its one path.
$wmCaseIds = @('over-case', 'over-num', 'over-pause', 'ret-noover', 'ret-table', 'ret-num', 'ret-cdo', 'watch', 'isopen', 'place', 'tabs', 'has')
foreach ($p in 'menu1', 'match1') {
    foreach ($id in $wmCaseIds) { $badInput += "\[$T\] OK CASE $p\.wm-$id " }
    $badInput += "\[$T\] OK CASE $p\.off-wm-over "
}
# Core story 33 (UI-15, core 0.15.0): game-style rows' and the game choice's bad-input group (nativerow.lua), in both worlds.
$nrCaseIds = @('key', 'like-num', 'like-empty', 'like-65', 'like-space', 'like-digit', 'like-table', 'label-nolike', 'qm-nolike', 'two-nolike', 'qm-num', 'qm-str', 'help-plain-num', 'sethelp-plain-num',
               'label-num', 'label-empty', 'label-65', 'label-nl', 'label-noen', 'label-lang', 'help-num', 'help-513', 'help-9', 'help-de9', 'help-tab',
               'help-noen', 'host-menu', 'host-journal', 'host-hud', 'ctl-num', 'ctl-forged', 'in-list', 'in-panel', 'ctl-text', 'ctl-list', 'ctl-removed',
               'ctl-nolike', 'setlabel-plain', 'sethelp-plain', 'setlabel-num', 'setlabel-nil', 'setlabel-65', 'setlabel-none', 'setlabel-three',
               'sethelp-9', 'sethelp-513', 'sethelp-none', 'setlabel-text', 'sethelp-forged', 'place-menu', 'place-list', 'same-id', 'ok', 'setlabel-ok',
               'sethelp-ok', 'sethelp-nil', 'isshown', 'remove', 'setlabel-removed', 'gc-menu', 'gc-hud', 'gc-tooltip', 'gc-dup', 'gc-widget', 'gc-list',
               'gc-settooltip', 'gc-settooltip-nil', 'gc-sameid', 'gc-place-menu', 'gc-place-row', 'gc-get', 'gc-set', 'gc-ctl',
               'has-row-like', 'has-row-setLabel', 'has-row-setHelp', 'has-choice-game')
foreach ($p in 'menu1', 'match1') {
    foreach ($id in $nrCaseIds) { $badInput += "\[$T\] OK CASE $p\.ui-nr-$id " }
}
# Core story 43 (CAP-13, core 0.18.0): function interception's bad-input group (intercept.lua), in both worlds and off
# the game thread: the four natives' arguments, the allowlist, not loaded, and the core.fn wrappers.
$fnCaseIds = @('i-noargs', 'i-three', 'i-five', 'i-path-nil', 'i-path-num', 'i-path-table', 'i-target-str', 'i-target-float', 'i-target-nil',
               'i-target-bool', 'i-action-nil', 'i-action-num', 'i-value-str', 'i-value-float', 'i-value-table', 'i-path-empty', 'i-path-513',
               'i-path-4k', 'i-offlist', 'i-offlist-case', 'i-offlist-space', 'i-offlist-native', 'i-offlist-ctrl', 'i-offlist-512',
               'i-offlist-class', 'i-target-neg', 'i-target-2\^53', 'i-target-minint', 'i-action-bad', 'i-action-empty', 'i-skip-value',
               'i-replace-noreturn', 'i-replace-novalue', 'i-replace-value0', 'i-replace-valueneg', 'i-notloaded',
               'r-noargs', 'r-two', 'r-nil', 'r-str', 'r-float', 'r-0', 'r-neg', 'r-2\^53', 'r-maxint', 'r-unknown', 'r-rand4',
               's-noargs', 's-one', 's-three', 's-id-str', 's-id-0', 's-on-nil', 's-on-int', 's-on-str', 's-unknown',
               'l-arg', 'l-nil', 'l-ok',
               'w-nil', 'w-nofn', 'w-target-num', 'w-value-str', 'w-oncall-num', 'w-mod', 'w-offlist', 'w-action', 'w-release-str',
               'w-release-unknown', 'w-run-nil', 'w-run-unknown', 'w-list-arg', 'w-list-ok', 'w-has',
               # core story 48 (core 0.31.0): core.fn.enemyTooltip and a tip's set and free
               'tip-noargs', 'tip-two', 'tip-nil', 'tip-str', 'tip-unknown', 'tip-uobject', 'tip-threat-neg', 'tip-threat-4',
               'tip-threat-frac', 'tip-threat-2\^53', 'tip-threat-str', 'tip-threat-nan', 'tip-status-int', 'tip-status-str',
               'tip-name-num', 'tip-name-129', 'tip-name-128', 'tip-text-bool', 'tip-text-1025', 'tip-text-1024', 'tip-ok',
               'tip-set-self', 'tip-set-noargs', 'tip-set-two', 'tip-set-num', 'tip-set-key', 'tip-set-threat', 'tip-set-text',
               'tip-set-ok', 'tip-free-self', 'tip-free-arg', 'tip-value-num', 'tip-free', 'tip-free-again', 'tip-set-freed',
               'tip-value-freed', 'tip-has')
foreach ($p in 'menu1', 'match1') {
    foreach ($id in $fnCaseIds) { $badInput += "\[$T\] OK CASE $p\.fn-$id " }
    foreach ($id in 'intercept', 'release', 'suspend', 'list', 'w-intercept', 'w-release', 'w-run', 'w-tip', 'w-tipset', 'w-tipfree') { $badInput += "\[$T\] OK CASE $p\.off-fn-$id " }
}
# Core story 43: function interception on the create-world screen's enemy cards, one launch written for the VM at
# 1280x720 (run.ps1 -Scenario intercept -Target vm), two passes around a Ctrl+R hot reload. END result=PASS (pass 2)
# and no FAIL line (pass 1, "!... FAIL" in $started) mean every check the test made passed; these name the matrix rows.
$intercept = $started + @(
    "\[$N\] native: intercept: callback registered "
    "#2|\[$T\] SCENARIO intercept "
    "\[$T\] FNPASS 1"
    "\[$T\] FNPASS 2"
    "\[$T\] OK FNCARDS "
    # Skip a click: a real click, Enter on the focused card (the gamepad-style press) and a Lua call, each skipped with
    # seen/applied +1 and onCall(A) once, on the next frame.
    "\[$T\] OK FNSKIP rule \d+ on card A's click"
    "\[$T\] OK FNSKIPPED real-click: "
    "\[$T\] OK FNFOCUS "
    "\[$T\] OK FNSKIPPED enter: "
    "\[$T\] OK FNLUACALL "
    "\[$T\] OK FNSKIPPED lua: "
    # the three skipped calls, the real click after runOriginal, the Lua call after the raising one and the one after
    # the tick cleared a suspension; never a call runOriginal let through (the same-key rule's onCall logs nothing)
    "#6|\[$T\] FNONCALL \d+ "
    # Other card; replace the tooltip (Lua call, card B unchanged, a real hover); any vs exact.
    "\[$T\] OK FNOTHER a real click on card B toggled it"
    "\[$T\] OK FNOTHERBACK "
    "\[$T\] OK FNTIPA "
    "\[$T\] OK FNTIPB card B's GetToolTipWidget\(\) -> W_ToolTip_EnemySelect_C"
    "\[$T\] OK FNHOVER a real hover over card A"
    # The replacement survives a forced garbage collection (an unheld control TextBlock does not), after install and after the hover.
    "#1|\[$T\] OK FNGC install: "
    "#1|\[$T\] OK FNGC hover: "
    "\[$T\] OK FNANY "
    "\[$T\] OK FNANYREL "
    # runOriginal: toggles, no onCall for it, the next real click skipped again, a raising f re-raised and resumed.
    "\[$T\] OK FNRUNORIG "
    "\[$T\] OK FNRUNORIGQUIET "
    "\[$T\] OK FNAGAIN "
    "\[$T\] OK FNRAISE "
    "\[$T\] OK FNTICKCLEAR "
    "\[$T\] OK FNABACK "
    # The same key with a new replacement keeps the rule, holds the new one and lets the old go; a game-thread release
    # lets the last one go (forced GCs); the tooltip rule installed again for the reload.
    "\[$T\] OK FNSWAPVAL "
    "\[$T\] OK FNRELFREE "
    "\[$T\] OK FNTIPAGAIN "
    # A rule whose target is gone (a spare card, collected) is dropped by the next install, once, and stops counting.
    "#1|\[$N\] native: intercept: dropped 1 rule\(s\) whose function or target is gone"
    "\[$T\] OK FNPRUNE "
    # Core story 48 (core 0.31.0): a core.fn tip as card A's tooltip value: the game's enemy panel with our fields and
    # card B's threat label (FNETIP); set without a reinstall (FNETIPSET); kept through forced GCs after the install and
    # after a real hover (FNETIPGC, FNETIPHOVER, shot fn-etip); the same panel reused (FNETIPREUSE), remade once gone
    # (FNETIPREMADE), refused once freed (FNETIPFREE); every rule made there released (FNETIPDONE).
    "\[$T\] OK FNETIP card A's GetToolTipWidget\(\) -> W_ToolTip_EnemySelect_C, outer the game instance true; name line ours true, description ours true; .* \(ok\) its threat label equals card B's original true "
    "\[$T\] OK FNETIPSET "
    "#1|\[$T\] OK FNETIPGC install: "
    "#1|\[$T\] OK FNETIPGC hover: "
    "\[$T\] OK FNETIPHOVER "
    "\[$T\] OK FNETIPREUSE "
    "\[$T\] OK FNETIPREMADE "
    "\[$T\] OK FNETIPFREE "
    "\[$T\] OK FNETIPDONE "
    # Two mods: the peer's any skip on the Bat click; its refusal of card A's click (held by the test dependent).
    "\[$Peer\] PEERFN bat any skip id=\d+"
    "\[$Peer\] PEERFN refused: fn\.intercept: .*EnemySlot_Button_C:BndEvt__EnemySlot_Button_Button_48_.* is already intercepted by $T"
    "!\[$Peer\] PEERFN (UNEXPECTED|failed)"
    "\[$T\] OK FNPEER "
    "\[$T\] OK FNPEERBAT "
    "\[$T\] OK FNCAP 16 rules of $T "
    "\[$T\] OK FNCAPREL "
    # Dependent stops: the peer's rule released with its Lua (one line), the Bat card toggles.
    "\[$T\] FNUNINSTALL $Peer"
    "#1|\[$N\] native: intercept: released 1 rule\(s\) of $Peer \(Lua stopped\)"
    "\[$T\] OK FNPEERGONE "
    # Core reload with two rules installed: UE4SS stops every Lua mod before it unloads core's DLL, so the test
    # dependent's two rules go with its Lua (story spec change log, 2026-11-19), and the old instance's unloading line
    # follows; after the reload FnList is empty and the cards toggle.
    "\[$T\] OK FNPRERELOAD 2 rules of $T and 0 of others installed"
    "\[$T\] FNRELOAD "
    "\[$N\] native: intercept: released 2 rule\(s\) of $T \(Lua stopped\)"
    # Game update V8.3.6 story 14: six hooks since the minimap's install tick (was 5; core story 57: five since the evac's two callbacks).
    "\[$N\] native: unloading: unregistered 6 hooks, dropped \d+ handles, released 0 intercepts"
    "#2|\[$N\] native: loaded, version $Ver "
    "\[$T\] OK FN2EMPTY after the reload FnList is empty \(0 bytes, 0 rules\)"
    "\[$T\] OK FN2TOGGLE card A toggles again"
    "\[$T\] OK FN2TOGGLE card bat toggles again"
    # The reload releases the tooltip rule off the game thread: its entry stays in the game instance (one line), and
    # a forced GC in pass 2 leaves that TextBlock.
    "#1|\[$N\] native: intercept: kept 1 replacement\(s\) referenced by the game instance \(released off the game thread\)"
    "\[$T\] OK FN2KEPT "
    "\[$T\] OK FNWORLDREL "
    "\[$T\] END result=PASS"
    # The hook stays: no callback removed, no fault, no WARN from the interception.
    "!\[$N\] native: intercept: WARN"
)
# The fn-live-* group: the cases that need the screen (target and value handles and classes, the cap, another mod's rule).
foreach ($id in 'target-class', 'target-freed', 'target-unknown', 'value-dead', 'value-class', 'value-nogi', 'value-world', 'noreturn', 'tip-bat-class', 'other-release',
                'other-suspend', 'other-wrelease', 'other-key', 'same-key', 'cap-mod', 'tip-freed', 'tip-click', 'tip-skip') {
    $intercept += "\[$T\] OK CASE cs\.fn-live-$id "
}
# Core story 44 (CAP-14, core 0.22.0): core.input's bad-input group (controls.lua), in both worlds, off the game thread
# and before connect: every error row of the story's matrix, each input-* channel op malformed, the caps.
$inCaseIds = @('c-nil', 'c-str', 'c-two', 'c-unknown', 'c-id-nil', 'c-id-num', 'c-id-upper', 'c-id-33', 'c-id-colon', 'c-label-nil',
               'c-label-empty', 'c-label-49', 'c-label-nl', 'c-label-utf8', 'c-action-num', 'c-action-noslash', 'c-action-colon',
               'c-action-257', 'c-key-num', 'c-key-space', 'c-key-unknown', 'c-key-gamepad', 'c-gp-keyboard', 'c-gp-mouse',
               'c-gp-unknown', 'c-near-num', 'c-near-empty', 'c-near-65', 'c-dup-first', 'c-dup-again', 'c-dup-other', 'r-dup',
               'c-cap-1', 'c-cap-2', 'c-cap-3', 'c-cap-4', 'c-cap-5', 'c-cap-6', 'c-cap-7', 'c-cap-8', 'c-cap-9', 'r-cap',
               'c-cap-all', 'c-cap-65', 'r-cap-all', 'chd-none', 'chd-brace', 'chd-array', 'chd-deep', 'chd-nomod', 'chd-badmod',
               'chd-unknown', 'chd-nearnull', 'chd-keyclass', 'chd-rel-noid', 'chd-rel-all-false', 'chd-rel-unknown',
               'chd-state-none', 'chd-state-unknown', 'chd-state-badid', 'chd-list-none', 'chd-list-extra', 'chd-garbage',
               'chd-long', 'r-none', 'r-two', 'r-num', 'r-bad', 'r-unknown', 's-none', 's-nil', 's-table', 's-unknown', 'l-arg',
               'l-ok', 'has')
foreach ($p in 'menu1', 'match1') {
    foreach ($id in $inCaseIds) { $badInput += "\[$T\] OK CASE $p\.in-$id " }
    foreach ($id in 'control', 'release', 'state', 'list') { $badInput += "\[$T\] OK CASE $p\.off-in-$id " }
}
foreach ($id in 'control', 'release', 'state', 'list') { $badInput += "\[$T\] OK CASE pre-in-$id " }
$badInput += "\[$T\] OK CASES before-connect input recorded=4 "
# Game update V8.3.3 story 44: the unverified-version ops' malformed payloads, in both worlds (core.call).
foreach ($p in 'menu1', 'match1') { foreach ($tag in 'check', 'state', 'reset') { foreach ($id in 'none', 'table', 'dots', 'colon', 'slash', 'space', '65') { $badInput += "\[$T\] OK CASE $p\.ch-uv-$tag-$id " } } }
# Mod Manager v2 story 2 (core 0.23.0): the catalog natives' bad-input group (catalog.lua), in both worlds and off the
# game thread: every native's argument checks and the core.catalog wrappers; at menu1 one refresh polled until done (any
# well-formed outcome: the live catalog or the network decide it, no case depends on them) with the game thread ticking.
$catCaseIds = @('refresh-1', 'refresh-nil', 'refresh-str', 'refresh-table', 'refresh-two', 'dl-none', 'dl-one', 'dl-three', 'dl-id-int',
                'dl-id-nil', 'dl-id-table', 'dl-ver-int', 'dl-ver-float', 'dl-ver-bool', 'dl-id-bare', 'dl-id-url', 'dl-id-empty',
                'dl-id-201', 'dl-id-huge', 'dl-ver-semver', 'dl-ver-empty', 'dl-ver-lead0', 'dl-ver-ctrl', 'dl-ver-129', 'poll-none',
                'poll-two', 'poll-nil', 'poll-float', 'poll-1\.0', 'poll-numstr', 'poll-0', 'poll--1', 'poll-2\^53', 'poll-minint', 'poll-max')
# Catalogs-by-url story 4 (core 0.57.0): Download's (and Icon's, below) optional catalog argument.
$catCaseIds += @('dl-four', 'dl-cat-bad', 'dl-cat-huge', 'dl-cat-unknown')
# Mod Manager v2 story 5 (core 0.26.0): <Core>_CatalogStage's argument checks, in both worlds and off the game thread.
$catCaseIds += @('stage-none', 'stage-one', 'stage-two', 'stage-odd', 'stage-17', 'stage-49', 'stage-id-int', 'stage-ver-nil', 'stage-id3-table', 'stage-ver4-float',
                 'stage-ver-bool', 'stage-id-bare', 'stage-id-empty', 'stage-id-201', 'stage-id-huge', 'stage-ver-semver', 'stage-ver2-semver',
                 'stage-ver-129', 'stage-ver-ctrl', 'stage-dup')
# Mod Manager v2 story 6 (core 0.27.0): <Core>_CatalogUnstage's argument checks, in both worlds and off the game thread.
$catCaseIds += @('unstage-none', 'unstage-one', 'unstage-three', 'unstage-id-int', 'unstage-id-nil', 'unstage-id-table', 'unstage-ver-float', 'unstage-ver-bool',
                 'unstage-id-bare', 'unstage-id-empty', 'unstage-id-201', 'unstage-id-huge', 'unstage-ver-semver', 'unstage-ver-empty', 'unstage-ver-129',
                 'unstage-ver-ctrl')
# Catalogs-by-url story 4 (core 0.57.0): Stage's (id, version, catalog) triples, Unstage's optional catalog and <Core>_CatalogInstalled.
$catCaseIds += @('stage-cat-int', 'stage-cat-nil', 'stage-cat-bad', 'stage-cat-2nd', 'stage-cat-huge', 'stage-cat-unknown', 'stage-not-official', 'unstage-four', 'unstage-cat-int',
                 'unstage-wrong-source', 'installed-arg', 'installed')
# Catalogs-by-url story 3 (core 0.57.0): refresh's optional id, <Core>_CatalogList, _CatalogPreview, _CatalogAccept and _CatalogRemove, in both
# worlds and off the game thread.
$catCaseIds += @('refresh-nothex', 'refresh-long', 'refresh-unknown', 'list-arg', 'list', 'preview-none', 'preview-two', 'preview-int', 'preview-nil',
                 'preview-table', 'preview-http', 'preview-empty', 'preview-nohost', 'preview-userinfo', 'preview-query', 'preview-fragment', 'preview-long',
                 'preview-official', 'preview-huge', 'accept-none', 'accept-two', 'accept-nil', 'accept-float', 'accept-str', 'accept-0',
                 'accept-neg', 'accept-2\^53', 'accept-nopending', 'remove-none', 'remove-two', 'remove-int', 'remove-nil', 'remove-short', 'remove-long',
                 'remove-unknown', 'remove-official')
# Mod Manager v2 story 12 (core 0.33.0): <Core>_CatalogIcon's argument checks (Download's, under its name), in both worlds
# and off the game thread.
foreach ($id in @($catCaseIds | Where-Object { $_ -like 'dl-*' })) { $catCaseIds += ($id -replace '^dl-', 'icon-') }
foreach ($p in 'menu1', 'match1') {
    foreach ($id in $catCaseIds) { $badInput += "\[$T\] OK CASE $p\.cat-$id "; $badInput += "\[$T\] OK CASE $p\.off-cat-$id " }
    foreach ($id in 'has', 'wrap-poll-float', 'wrap-poll-max', 'wrap-dl-nul', 'wrap-dl-bare', 'wrap-stage-empty', 'wrap-stage-str', 'wrap-stage-nul',
                    'wrap-stage-dup', 'wrap-unstage-nul', 'wrap-unstage-num', 'wrap-unstage-bare', 'has-icon', 'wrap-icon-nul', 'wrap-icon-bare',
                    'has-list', 'wrap-list', 'wrap-preview-num', 'wrap-preview-nul', 'wrap-preview-http', 'wrap-accept-float', 'wrap-accept-nopending',
                    'wrap-remove-short', 'wrap-refresh-short', 'wrap-refresh-unknown', 'has-installed', 'wrap-installed', 'wrap-dl-cat',
                    'wrap-stage-cat', 'wrap-unstage-cat', 'wrap-resolve-bad',
                    'has-lobby', 'lobby-str', 'lobby-nil', 'lobby-entry', 'lobby-id', 'lobby-version', 'lobby-tag', 'lobby-lower', 'lobby-states',
                    'lobby-many', 'lobby-sparse', 'lobby-official', 'lobby-untrusted') { $badInput += "\[$T\] OK CASE $p\.cat-$id " }
}
# Mod Manager v2 story 3 (core 0.24.0): the staged-change natives' bad-input group (apply.lua), in both worlds and off
# the game thread: argument checks, and on the dev copy (nothing staged, no result) status "none none", start "nothing
# staged" (no helper is started), ack "no result"; the core.apply wrappers.
$applyCaseIds = @('status', 'start', 'ack', 'ack-none', 'ack-two', 'ack-nil', 'ack-int', 'ack-table', 'ack-short', 'ack-long', 'ack-upper', 'ack-path',
                  'ack-nul', 'ack-huge')
foreach ($b in '1', 'nil', 'str', 'table', 'true', 'two') { $applyCaseIds += "status-$b"; $applyCaseIds += "start-$b" }
foreach ($p in 'menu1', 'match1') {
    foreach ($id in $applyCaseIds) { $badInput += "\[$T\] OK CASE $p\.apply-$id "; $badInput += "\[$T\] OK CASE $p\.off-apply-$id " }
    foreach ($id in 'has', 'wrap-status', 'wrap-start', 'wrap-ack-bad', 'wrap-ack') { $badInput += "\[$T\] OK CASE $p\.apply-$id " }
}
# Mod Manager v2 story 11 (core 0.34.0): the pause natives' argument checks and their answers on the dev copy (not paused,
# nothing staged; a stage of a name that doesn't exist is "nothing to pause"), in both worlds and off the game thread, and
# the core.pause wrappers (test/SkelTest/Scripts/pause.lua).
$pauseCaseIds = @('status', 'enable', 'stage', 'stage-none', 'stage-257', 'stage-nil', 'stage-int', 'stage-table', 'stage-second', 'stage-path', 'stage-empty',
                  'stage-digit', 'stage-nul', 'stage-long', 'stage-stock', 'stage-core', 'stage-mm', 'stage-twice')
foreach ($b in '1', 'nil', 'str', 'table', 'true', 'two') { $pauseCaseIds += "status-$b"; $pauseCaseIds += "enable-$b" }
# Core story 68 (core 0.57.0): <Core>_PauseSwitch's argument checks, in both worlds and off the game thread, and core.pause.switch's.
$pauseCaseIds += @('switch', 'switch-on', 'switch-none', 'switch-one', 'switch-three', 'switch-nil', 'switch-int', 'switch-table', 'switch-path', 'switch-empty',
                   'switch-digit', 'switch-nul', 'switch-long', 'switch-stock', 'switch-core', 'switch-mm', 'switch-str', 'switch-nilon', 'switch-numon')
foreach ($p in 'menu1', 'match1') {
    foreach ($id in $pauseCaseIds) { $badInput += "\[$T\] OK CASE $p\.pause-$id "; $badInput += "\[$T\] OK CASE $p\.off-pause-$id " }
    foreach ($id in 'has', 'wrap-status', 'wrap-enable', 'wrap-stage', 'wrap-str', 'wrap-nil', 'wrap-empty', 'wrap-257', 'wrap-hole', 'wrap-path', 'wrap-nul', 'wrap-twice',
                    'wrap-stock', 'wrap-core', 'wrap-switch', 'wrap-switch-nil', 'wrap-switch-tbl', 'wrap-switch-path', 'wrap-switch-nul', 'wrap-switch-on',
                    'wrap-switch-noon', 'wrap-switch-stock', 'wrap-switch-core') { $badInput += "\[$T\] OK CASE $p\.pause-$id " }
}
# Core story 67 (core 0.57.0): <Core>_ListDir and <Core>_Path's bad-input group (test/SkelTest/Scripts/fsdir.lua), in both
# worlds and off the game thread (the natives touch no UObject), and the core.fs wrappers; in menu1 the Saved listing it
# prints: the four paths, the engine's own Saved folder equal to the native's, and each listed file's size read back by
# opening it. The listing is compared with the disk below, when the run is on this PC.
$fsCaseIds = @('list-logs', 'list-crashes', 'list-none', 'list-three', 'list-nil', 'list-int', 'list-table', 'list-bool', 'list-desktop', 'list-saved',
               'list-unknown', 'list-empty', 'list-case', 'list-sub-nil', 'list-sub-int', 'list-sub-table', 'list-sub-slash', 'list-sub-back',
               'list-sub-dotdot', 'list-sub-dot', 'list-sub-up', 'list-sub-drive', 'list-sub-abs', 'list-sub-star', 'list-sub-empty', 'list-sub-nul',
               'list-sub-long', 'list-sub-absent', 'list-sub-logs', 'path-saved', 'path-logs', 'path-crashes', 'path-desktop', 'path-none', 'path-two',
               'path-nil', 'path-int', 'path-table', 'path-unknown', 'path-empty', 'path-case', 'path-path')
foreach ($p in 'menu1', 'match1') {
    foreach ($id in $fsCaseIds) { $badInput += "\[$T\] OK CASE $p\.fs-$id "; $badInput += "\[$T\] OK CASE $p\.off-fs-$id " }
    foreach ($id in 'has', 'wrap-logs', 'wrap-nokind', 'wrap-desktop', 'wrap-num', 'wrap-sub-slash', 'wrap-sub-dotdot', 'wrap-sub-num', 'wrap-sub-nul',
                    'wrap-sub-long', 'wrap-sub-absent', 'wrap-path', 'wrap-path-desktop', 'wrap-path-bad', 'wrap-path-nil') { $badInput += "\[$T\] OK CASE $p\.fs-$id " }
}
foreach ($k in 'saved', 'saved-logs', 'saved-crashes', 'desktop') { $badInput += "\[$T\] FSPATH $k [A-Za-z]:\\" }
$badInput += "\[$T\] FSPATH saved .*\\Saved\s*$"
$badInput += "\[$T\] FSENGINE saved=.* engine=.* match=true"
$badInput += "\[$T\] FSLIST saved-logs - n=\d+"
$badInput += "\[$T\] FSLIST saved-crashes - n=\d+"
$badInput += "\[$T\] FSSIZES saved-logs - ok=true"
$badInput += "\[$T\] FSSIZES saved-crashes - ok=true"
$badInput += "!\[$T\] FSSIZES .* ok=false"
$badInput += "!\[$T\] FSLIST .* error="
# Core story 65 (core 0.55.0): core.debug.stats (test/SkelTest/Scripts/stats.lua): the native's argument checks, the wrapper's shape and
# refusals, and the counts moving (a handle, a call, a deliberate fault, a slow tick), in both worlds; the native also off the game
# thread. The one faulting request logs exactly one CHANNEL request failed WARN per world.
$statsCaseIds = @('native')
foreach ($b in '1', 'nil', 'str', 'table', 'true', 'two') { $statsCaseIds += "native-$b" }
foreach ($p in 'menu1', 'match1') {
    foreach ($id in $statsCaseIds) { $badInput += "\[$T\] OK CASE $p\.stats-$id "; $badInput += "\[$T\] OK CASE $p\.off-stats-$id " }
    foreach ($id in 'has', 'shape', 'fresh', 'arg-1', 'arg-table', 'arg-nils', 'arg-nochange', 'payload', 'handles', 'calls', 'fault', 'slow', 'slow-payload', 'slow-hud') { $badInput += "\[$T\] OK CASE $p\.stats-$id " }
}
$badInput += "\[$N\] WARN CHANNEL request failed inside ${N}: err:internal .*debug-fault-test"
# Core story 55 (core 0.36.0): the pc-* group (test/SkelTest/Scripts/pieces.lua PC.cases): every new function's bad
# shapes in both worlds.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'tabs-notable', 'tabs-unknown', 'tabs-nine', 'tabs-dup', 'tabs-seldis', 'tabs-selnone', 'tabs-id', 'tabs-label', 'tabs-badge',
                    'tabs-tabkey', 'tabs-onselect', 'tabs-keys', 'tabs-hud', 'tabs-none-made', 'tabs-select-forged', 'tabs-selected-nil',
                    'tabs-setkeys-forged', 'tabs-remove-forged', 'tabs-remove-two', 'tabs-gap', 'hints-notable', 'hints-nowin', 'hints-menu', 'hints-unknown', 'hints-forgedwin',
                    'hints-set-forged', 'hints-remove-forged', 'hints-remove-two', 'device-arg', 'device-ok', 'debugdevice-bad', 'debugdevice-two', 'size-w', 'size-h',
                    'size-key', 'dismiss-x', 'dismiss-close', 'open-unknown', 'has',
                    'arm-none', 'arm-two', 'arm-str', 'arm-float', 'arm-nil', 'arm-0', 'arm-2^53', 'arm-unknown', 'arm-notsub', 'count-arg', 'count-ok') {
        $badInput += "\[$T\] OK CASE $p\.pc-$([regex]::Escape($id)) "
    }
    foreach ($id in 'arm', 'count') { $badInput += "\[$T\] OK CASE $p\.off-pc-$id " }
    # Core story 59 (core 0.37.0): the notice bar, markers and tab reset (test/SkelTest/Scripts/marks.lua MK.cases).
    foreach ($id in 'notice-notable', 'notice-unknown', 'notice-level', 'notice-text161', 'notice-textnum', 'notice-textctl', 'notice-width', 'notice-widthf',
                    'notice-action', 'notice-actionfn', 'notice-actionlong', 'notice-actionfalse', 'notice-actionkey', 'notice-hud', 'notice-none-made',
                    'notice-set-forged', 'notice-setvisible-nil', 'notice-remove-forged', 'notice-remove-two', 'notice-isshown-forged',
                    'row-onreset-nomarker', 'row-marker-num', 'row-onreset-num', 'row-unknown', 'row-setmarker-forged', 'row-marker-nil',
                    'tabs-onreset-num', 'tabs-unknown59', 'tabs-reset-forged', 'tabs-reset-nil', 'has59') {
        $badInput += "\[$T\] OK CASE $p\.pc-$id "
    }
    # UI design system story 50: the help line's fields (marks.lua MK.cases)
    foreach ($id in 'helpline-open-num', 'helpline-open-str', 'helpline-hints-num', 'helpline-hints-unknown', 'helpline-qm-nolike', 'helpline-qm-num',
                    'helpline-help-num', 'helpline-has') {
        $badInput += "\[$T\] OK CASE $p\.pc-$id "
    }
    foreach ($id in 'notice', 'setmarker', 'reset') { $badInput += "\[$T\] OK CASE $p\.off-pc-$id " }
    # Core story 60 (core 0.38.0): tabs over a game screen's own rows (test/SkelTest/Scripts/gametabs.lua GT.cases); the
    # container-class case needs the create-server screen's class, loaded with the title menu (menu1 only).
    foreach ($id in 'notable', 'unknown', 'nine', 'dup', 'entry', 'groupkey', 'twice', 'host', 'fallback', 'onselect', 'none-made',
                    'select-forged', 'selected-nil', 'setbadge-forged', 'setkeys-forged', 'remove-forged', 'remove-two',
                    'hints-back', 'hints-noback', 'gb-empty', 'gb-long', 'gb-num', 'gb-none', 'gb-fallback', 'gb-key', 'hints-at', 'hints-host', 'hints-key', 'hints-none-made', 'tip-nostatus', 'tip-status-num', 'has',
                    'onreset-num', 'onreset-str', 'has-reset') { # onreset-*, has-reset: CGS story 23 (core 0.41.0)
        $badInput += "\[$T\] OK CASE $p\.gt-$id "
    }
}
$badInput += "\[$T\] OK CASE menu1\.gt-container "
# Core story 57 (core 0.43.0): <Core>_MapEvac's bad-input group (test/SkelTest/Scripts/evac.lua EV.cases), in both
# worlds: every argument check is one clean error, a well-formed pair arms or is refused as not loaded, then the table
# is cleared; off the game thread it is refused. Its two callbacks are registered once at start.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'count-1', 'count-5', 'count-6', 'count-7', 'count-11', 'count-520', 'count-8000', 'type-str', 'type-numstr', 'type-nil', 'type-bool',
                    'type-table', 'type-func', 'type-obj', 'type-second', 'nan', 'inf', 'neginf', 'big', 'bigneg', 'maxint', 'start-h-low', 'start-h-zero', 'start-h-neg', 'start-h-high', 'start-d-neg', 'start-d-high', 'start-second', 'start-edges', 'start-edges-high',
                    'pair', 'clear', 'clear-again') { # start-*: map service story 26
        $badInput += "\[$T\] OK CASE $p\.evac-$id "
    }
    foreach ($id in 'clear', 'bad') { $badInput += "\[$T\] OK CASE $p\.off-evac-$id " }
}
$badInput += "\[$N\] native: evac: callbacks registered"
# Game update V8.3.6 story 14 : the minimap row natives' bad-input group (test/SkelTest/Scripts/minimap.lua
# MN.cases), in both worlds: every argument check is one clean "<Core>_MinimapRow: " error and nothing is stored, a valid row
# for a level no world has registers, is replaced and cleared again; off the game thread all three natives are refused
# before any argument check. At start the scan finds the game's minimap lookup and the hook goes in (a game build whose code
# changed logs one "was not found" line instead, and the run fails here until the pattern is updated).
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'count-0', 'count-5', 'count-8', 'type-level-nil', 'type-level-num', 'type-level-table', 'type-picture-bool', 'type-picture-func',
                    'type-minx-str', 'type-miny-nil', 'type-maxx-table', 'type-maxy-bool', 'type-flag-str', 'type-flag-float', 'type-flag-nil',
                    'flag-2', 'flag-neg', 'level-empty', 'level-game', 'level-object', 'level-dotdot', 'level-slashes', 'level-long', 'level-ctl',
                    'picture-empty', 'picture-game', 'picture-other-mod', 'picture-nodot', 'picture-dotdot', 'picture-sub', 'picture-long',
                    'rect-nan', 'rect-inf', 'rect-neginf', 'rect-big', 'rect-maxint', 'rect-tiny', 'rect-flat', 'rect-reversed',
                    'status-none', 'status-args', 'clear-args', 'clear-none', 'ok', 'status-row', 'ok-flag0', 'status-replaced', 'clear',
                    'clear-again', 'status-clean') {
        $badInput += "\[$T\] OK CASE $p\.minimap-$id "
    }
    foreach ($id in 'row', 'row-bad', 'clear', 'status') { $badInput += "\[$T\] OK CASE $p\.off-minimap-$id " }
}
$badInput += "\[$N\] native: minimap: lookup at 0x[0-9A-F]+, table at 0x[0-9A-F]+ \(\d+ rows\), outermost-object helper at 0x[0-9A-F]+ "
$badInput += "\[$N\] native: minimap: hook installed on the lookup "
$badInput += "!\[$N\] native: (ERROR|FAULT) minimap"
$badInput += "!\[$N\] native: minimap: the game's minimap lookup was not found"
# Map mods v1 story 2 (core 0.53.0): installed map mods in Create World's MAP choice, the bad-input group
# (story 3, core 0.55.0, adds the join check's mm-join-* cases: map.join worldPackage/hostEntry/judge/text/note/onLoadMap/start)
# (story 6, core 0.57.0, adds mm-mt-* cases: map.title shownName/touchdownText/onCountdown/onFade/start)
# (test/SkelTest/Scripts/mapmod.lua MM.cases), in both worlds: hostile map blocks, file systems and names through core's pure
# modules (map.mods validate/scan/gameFs, map.choice pick/missing/start); none raises, none lists a map.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'validate-ok', 'validate-nofolder', 'validate-badfolder', 'validate-longfolder', 'validate-noroot', 'validate-numroot',
                    'validate-funcroot', 'validate-noblock', 'validate-strblock', 'validate-outside', 'validate-gamelevel', 'validate-dotdot',
                    'validate-option', 'validate-levelnum', 'validate-leveltable', 'validate-levellong', 'validate-namenum', 'validate-namectl',
                    'validate-namelong', 'validate-namebad8', 'validate-creditspath', 'validate-creditsnum', 'scan-nil', 'scan-junkfs',
                    'scan-hostile', 'scan-stockname', 'gamefs', 'pick-ok', 'pick-stock', 'pick-level', 'pick-case', 'pick-nil', 'pick-num',
                    'pick-table', 'pick-long', 'pick-nomaps', 'pick-junkmaps', 'missing-ok', 'missing-twice', 'missing-early', 'missing-nil',
                    'missing-junk', 'start-nomaps', 'start-nonsense',
                    'join-pkg-ok', 'join-pkg-nil', 'join-pkg-num', 'join-pkg-long', 'join-entry-ok', 'join-entry-stock', 'join-entry-nil',
                    'join-entry-junk', 'join-judge-ok', 'join-judge-old', 'join-judge-absent', 'join-judge-stock', 'join-judge-junk',
                    'join-judge-junklist', 'join-text-ok', 'join-text-badver', 'join-text-badfolder', 'join-text-junk', 'join-note-unstarted',
                    'join-load-unstarted', 'join-start-nonsense', 'join-start-nomaps',
                    'mt-shown-ok', 'mt-shown-stock', 'mt-shown-unknown', 'mt-shown-hostile', 'mt-shown-long', 'mt-shown-nil', 'mt-shown-num', 'mt-shown-nomaps',
                    'mt-shown-junkmaps', 'mt-text-ok', 'mt-text-dated', 'mt-text-nostock', 'mt-text-badname', 'mt-text-junk', 'mt-text-long', 'mt-hook-junk', 'mt-tick-junk', 'mt-start-nonsense',
                    'mt-start-nomaps',
                    # map service story 29: the guard natives, the judge and the refused-map messages
                    'guard-none', 'guard-two', 'guard-nil', 'guard-str', 'guard-num', 'guard-entrynum', 'guard-entrytable', 'guard-keyed',
                    'guard-65', 'guard-long', 'guard-stock', 'guard-nofolder', 'guard-dotdot', 'guard-option', 'guard-nul', 'guard-emptystr', 'guard-second', 'guard-ok',
                    'guard-empty', 'take-none', 'take-arg', 'judge-nil', 'judge-junk', 'judge-nocore', 'refused-text-ok', 'refused-text-junk',
                    'refused-text-nomaps', 'refused-unknown', 'notice-unstarted') {
        $badInput += "\[$T\] OK CASE $p\.mm-$id "
    }
    foreach ($id in 'guard', 'guard-bad', 'take') { $badInput += "\[$T\] OK CASE $p\.off-mm-$id " }
}
$badInput += "!\[$N\] native: mapguard: "
$badInput += "\[$T\] OK MMVALID "
$badInput += "!\[$N\] (WARN|ERROR) (MAPCHOICE|MAPMODS)"   # no map mod is installed in this run: nothing to start, nothing to warn about
# Core story 58 (core 0.45.0): <Core>_PadGlyph and <Core>_PadFamily's bad-input group (test/SkelTest/Scripts/padglyph.lua
# PG.cases), in both worlds: every argument check is one clean error before Steam Input starts (nothing here starts it,
# so no padglyph line is logged), the features, device()'s shape and debug.device's family check; off the game thread
# both are refused before any argument check.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'glyph-none', 'glyph-two', 'glyph-zz', 'glyph-upper', 'glyph-lbrb', 'glyph-empty', 'glyph-long', 'glyph-nul', 'glyph-int',
                    'glyph-float', 'glyph-nil', 'glyph-bool', 'glyph-table', 'glyph-func', 'glyph-obj', 'family-arg', 'family-two', 'has', 'device',
                    'debugdevice-family', 'debugdevice-num') {
        $badInput += "\[$T\] OK CASE $p\.pg-$id "
    }
    foreach ($id in 'glyph', 'glyph-bad', 'family') { $badInput += "\[$T\] OK CASE $p\.off-pg-$id " }
}
$badInput += "!\[$N\] native: padglyph: "
# UI design system story 10: the core-internal <Core>_MenuStyle's bad-input group (test/SkelTest/Scripts/menustyle.lua
# MS.cases), in both worlds: every argument check is one clean "<Core>_MenuStyle: " error and nothing is written; off the
# game thread it is refused before any argument check. No fault is ever logged.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'none', 'two', 'four', 'target-nil', 'target-int', 'target-table', 'target-obj', 'target-empty', 'target-long', 'source-bool',
                    'source-float', 'spec-str', 'spec-nil', 'target-actor', 'target-game', 'target-case', 'target-space', 'target-pkg', 'color-1.5',
                    'color-neg', 'color-nan', 'color-str', 'color-short', 'color-five', 'color-named', 'text-key', 'text-empty', 'width-9', 'width-str',
                    'face-1.5', 'state-missing', 'state-unknown', 'state-field', 'state-nowidth', 'too-many', 'source-ours', 'source-ours-text',
                    'source-actor', 'source-kind', 'source-base', 'source-cdo', 'source-none') {
        $badInput += "\[$T\] OK CASE $p\.menustyle-$([regex]::Escape($id)) "
    }
    foreach ($id in 'menustyle', 'menustyle-bad') { $badInput += "\[$T\] OK CASE $p\.off-$id " }
}
$badInput += "!\[$N\] native: FAULT .*$($N)_MenuStyle"
$badInput += "!\[$N\] native: ERROR $($N)_MenuStyle"
# Core story 63 (core 0.45.1): weak handles under stress (test/SkelTest/Scripts/refstress.lua): 300 handles to the menu's
# objects all nil after travel; in match1 a 60-deep 1000-character-name path (the crash's repro), 500 in one tick, a
# destroyed actor (Garbage: refused, an earlier handle nil) and a forced GC. The engine path for serials is logged once
# and never reported missing.
$badInput += "\[$T\] OK CASE match1\.refstress-travel "
foreach ($id in 'deep', 'many', 'destroyed-ref', 'destroyed-deref', 'gc') { $badInput += "\[$T\] OK CASE match1\.refstress-$id " }
$badInput += "#1|\[$N\] native: weak pointers: new serial numbers come from the engine "
$badInput += "!\[$N\] native: ERROR weak pointers: "
$badInput += "!\[$N\] native: WARN weak pointers: "
# UI design system story 1 (themes.lua TH.cases): screen.open's theme, style.theme, ui.theme.get / names and a bad
# shared Theme setting, in both worlds, and core.ui.theme off the game thread; one WARN for the bad setting.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'open-unknown', 'open-num', 'open-table', 'open-bool', 'open-long', 'style-unknown', 'style-num', 'style-long', 'style-both',
                    'none-made', 'get-nil', 'get-num', 'get-x', 'get-two', 'names-arg', 'get-copy', 'names', 'setting-bad', 'setting-nucleus', 'setting-long', 'has', 'open-nucleus', 'style-nucleus', 'get-nucleus') {
        $badInput += "\[$T\] OK CASE $p\.th-$id "
    }
    foreach ($id in 'get', 'names') { $badInput += "\[$T\] OK CASE $p\.off-th-$id " }
}
$badInput += "#1|\[$T\] WARN the Theme setting 'dark' is not one of auto, nightmare, polar-night; using auto"
$badInput += "#1|\[$T\] WARN the Theme setting 'nucleus' is not one of auto, nightmare, polar-night; using auto"
# UI design system story 9 (kinds.lua KD.cases): every new entry point's bad input (types, ranges, sizes, unknown keys,
# handles: each refused with its exact message, nothing created), in both worlds, and each off the game thread.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'dd-notable', 'dd-unknown', 'dd-empty', 'dd-65', 'dd-countneg', 'dd-countfloat', 'dd-sel99', 'dd-onchange', 'dd-text300', 'dd-optkey',
        'dd-optnum', 'dd-textctl', 'dd-width', 'dd-enabled', 'dd-tip', 'dd-hud', 'dd-get-forged', 'dd-set-nil', 'dd-setopt-forged',
        'dd-isopen-forged', 'dd-close-forged', 'dd-remove-two', 'fl-notable', 'fl-unknown', 'fl-gt', 'fl-float', 'fl-big', 'fl-65',
        'fl-onclear', 'fl-nine', 'fl-set-forged', 'bg-notable', 'bg-unknown', 'bg-level', 'bg-text33', 'bg-textnil', 'bg-set-forged',
        'pg-notable', 'pg-unknown', 'pg-15', 'pg-nan', 'pg-steps11', 'pg-stepsfrac', 'pg-width', 'pg-set-forged', 'sp-notable',
        'sp-unknown', 'sp-place', 'sp-remove-forged', 'cf-notable', 'cf-unknown', 'cf-title65', 'cf-text401', 'cf-label65', 'cf-noconfirm',
        'cf-oncancel', 'cf-screen', 'cf-titlectl', 'cf-close-arg', 'cf-isopen-arg', 'none-made', 'has',
        'bg-cyr33', 'bg-utf8', 'cf-textbig') {
        $badInput += "\[$T\] OK CASE $p\.kd-$id "
    }
    # the handle functions, each with a forged ({}) and a wrong-type (5) handle
    foreach ($fn in 'fl-setvisible', 'fl-isshown', 'bg-setvisible', 'bg-remove', 'bg-isshown', 'pg-setvisible', 'pg-remove', 'pg-isshown',
        'sp-setvisible', 'sp-isshown', 'dd-setenabled', 'dd-setvisible', 'dd-isshown') {
        foreach ($k in 'forged', 'type') { $badInput += "\[$T\] OK CASE $p\.kd-$fn-$k " }
    }
    foreach ($id in 'dd', 'ddset', 'fl', 'bg', 'pg', 'sp', 'cf', 'cfopen') { $badInput += "\[$T\] OK CASE $p\.off-kd-$id " }
}
# UI design system story 3 (panel.lua PN.cases): screen.open's title and eyebrow, place's area and tab, game.tabs'
# othersTab, debug.audit and a malformed audit request, in both worlds; debug.audit off the game thread; one WARN for
# the malformed request (one per Lua state).
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'title-num', 'title-empty', 'title-long', 'title-noen', 'eyebrow-notitle', 'eyebrow-num', 'area-side', 'area-corner', 'area-absolute',
                    'area-nowin', 'area-gap', 'tab-num', 'tab-empty', 'tab-long', 'tab-path', 'tab-nogame', 'otherstab', 'otherstab-num', 'audit-notable',
                    'audit-unknown', 'audit-notarget', 'audit-both', 'audit-label', 'audit-label-long', 'audit-forged', 'audit-host', 'audit-hostclosed',
                    'request-bad', 'none-made', 'has') {
        $badInput += "\[$T\] OK CASE $p\.pn-$id "
    }
    $badInput += "\[$T\] OK CASE $p\.off-pn-audit "
}
$badInput += "#1|\[$T\] WARN the audit request 'zz' is malformed"
# CGS story 22 (core 0.39.0): a game screen's HorizontalBox laid out as rows (test/SkelTest/Scripts/gamegrid.lua
# GG.cases); the container-class case needs the create-server screen's class (menu1 only).
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'notable', 'unknown', 'rows0', 'rows9', 'rowsfrac', 'gapneg', 'gapbig', 'host', 'name', 'id', 'other-id', 'replace',
                    'none-made', 'remove-forged', 'remove-nil', 'remove-two', 'has',
                    # CGS story 23 (core 0.41.0): marker, setMarker, marker
                    'marker-str', 'marker-num', 'sm-pos0', 'sm-pos65', 'sm-posfrac', 'sm-on', 'sm-argc', 'sm-nomarker', 'mk-nomarker', 'mk-pos',
                    'mk-removed', 'sm-removed', 'sm-forged', 'mk-nil', 'sm-good', 'has-marker',
                    # UI design system story 6: a first card without Button_48 (one WARN for the state, below)
                    'frame-nobrush') {
        $badInput += "\[$T\] OK CASE $p\.gg-$id "
    }
}
$badInput += "#1|\[$T\] WARN game grid 'ggnb': createServer's first game child in 'SkelNoCardBox' has no card frame "
$badInput += "\[$T\] OK CASE menu1\.gg-container "
# Game update V8.3.3 story 13: the adopted World Settings tab bar (test/SkelTest/Scripts/worldtabs.lua WT.cases), in both worlds.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'notable', 'two', 'unknown', 'host', 'id-nil', 'id-chars', 'onselect-num', 'onreset-str', 'keys-str', 'theme-bad', 'theme-num',
                    'theme-table', 'others-bad', 'others-num', 'theme-twice', 'second', 'id-clash', 'none-made', 'select-forged', 'select-nil',
                    'selected-nil', 'selected-forged', 'setbadge-forged', 'setkeys-forged', 'askreset-forged', 'askreset-nil', 'remove-forged',
                    'remove-two', 'select-unknown', 'select-num', 'select-argc', 'selected-two', 'selected-first', 'setbadge-unknown',
                    'setbadge-long', 'setbadge-num', 'setbadge-utf8', 'setbadge-argc', 'setbadge-ok', 'setkeys-str', 'askreset-noreset',
                    'askreset-closed', 'removed', 'has', 'setbadge-ctl', 'setkeys-argc', 'askreset-keysoff', 'stats', 'stats-arg',
                    'removed-select', 'removed-setbadge', 'removed-askreset', 'removed-setkeys') {
        $badInput += "\[$T\] OK CASE $p\.wt-$id "
    }
}
# The cases that need a window run in the menu scenario (bad-input never shows the title-screen menu): $menuChecks.
# Core story 50 (core 0.33.0): the image group (test/SkelTest/Scripts/image.lua IMG.cases), in both worlds, and the
# native and image.status off the game thread. The image scenario runs the same group at menu1.
$imgCaseIds = @('file-num', 'cache-bool', 'file-cache', 'file-icon', 'bytes-0', 'bytes-big', 'bytes-frac', 'maxpx-4096', 'minpx-0', 'min-above-max',
                'maxpx-icon', 'bytes-game', 'unknown', 'none-made', 'btn-file', 'btn-cache', 'nat-none', 'nat-six', 'nat-where-int', 'nat-name-nil',
                'nat-bytes-float', 'nat-bytes-0', 'nat-bytes-big', 'nat-min-str', 'nat-max-2049', 'nat-min-max', 'nat-where-dots', 'nat-where-slash',
                'nat-where-empty', 'nat-missing', 'nat-nofolder', 'nat-cache-short', 'nat-cache-path', 'nat-cache-missing', 'status-escape',
                'status-removed', 'status-two', 'status-text', 'has')
foreach ($i in 1..10) { $imgCaseIds += "nat-path-$i" }
foreach ($p in 'menu1', 'match1') {
    foreach ($id in $imgCaseIds) { $badInput += "\[$T\] OK CASE $p\.img-$id " }
    foreach ($id in 'nat-path', 'nat-args', 'status') { $badInput += "\[$T\] OK CASE $p\.off-img-$id " }
}
# Design language ticket 54: style.shadow (shadow.lua), in both worlds.
foreach ($p in 'menu1', 'match1') {
    foreach ($id in 'text-str', 'text-num', 'text-table', 'image-str', 'image-num', 'image-table', 'none-made', 'setstyle', 'panel', 'button', 'list', 'has') {
        $badInput += "\[$T\] OK CASE $p\.shadow-$id "
    }
}
foreach ($id in 'dl-unverified', 'refresh', 'refresh-busy', 'dl-busy', 'wrap-refresh-busy', 'poll-gap', 'poll-done', 'wrap-poll-done', 'dl-after', 'poll-again',
                'stage-unverified', 'stage-busy', 'stage-after', 'unstage-unverified', 'unstage-busy', 'unstage-after', 'icon-unverified', 'icon-busy') {
    $badInput += "\[$T\] OK CASE menu1\.cat-$id "
}
$badInput += "\[$N\] native: catalog: refresh job \d+ started"
$badInput += "\[$N\] native: catalog: refresh job \d+ done: (ok|error|bad-signature|unknown-key|serial-rollback|schema-too-new|invalid-index|url-not-allowed): "
$badInput += "\[$T\] CATALOG refresh outcome="
# Core story 44: mod controls in the game's Controls menu, written for the VM (run.ps1 -Scenario controls, then
# controls-restart, -Target vm). END result=PASS and no FAIL line mean every check the test made passed; these name the
# acceptance criteria. notia (an object that isn't an InputAction) and owned (an action that belongs to another row)
# are the two ERRORs the run may log.
$controlsBase = @($started | Where-Object { $_ -ne "!\[$N\] ERROR" })
$controls = $controlsBase + @(
    "\[$T\] SCENARIO controls "
    "#1|\[$N\] ERROR INPUT skeltest:notia: /Script/Engine\.Default__GameplayStatics is a GameplayStatics, not an InputAction"
    "#1|\[$N\] ERROR INPUT skeltest:owned: /Engine/Transient\.IA_SkelTestOwned already belongs to the Controls row 'SkelTestOwner'"
    "!\[$N\] ERROR (?!INPUT skeltest:(notia|owned): )"
    "\[$T\] OK CTOWNED menu1 owned inactive and its action's row name unchanged"
    # A released control's action, declared again under another id, is taken back; a control whose action appears
    # before a travel is activated by the map load's retry.
    "\[$N\] INPUT skeltest:far2 active: "
    "\[$T\] OK CTRECLAIM match1 far's action now belongs to far2"
    "\[$T\] OK CTRETRY match1 later2 active after the map load"
    "#1|\[$N\] WARN INPUT skeltest:far: near 'NoSuchRow' names no game row in the Controls menu; the row goes at the end of General"
    "#1|\[$N\] WARN INPUT skeltest:later: action /Engine/Transient\.IA_SkelTestLater is not loaded \(tried 2 times\)"
    "\[$N\] INPUT skeltest:toggle active: 'Skel Toggle' F9 / Gamepad_FaceButton_Right in Movement after Sprint"
    "\[$N\] INPUT skeltest:later active: "
    "\[$N\] INPUT Controls page \(opened\): \d+ rows, [1-9]\d* of core .* [1-9]\d* dead row\(s\) hidden"
    "\[$N\] INPUT skeltest:far released"
    # A registry change while the page is open: one "controls changed" pass hides far after its release, another shows
    # it again once it is declared again and active.
    "\[$N\] INPUT Controls page \(controls changed\): "
    "\[$T\] OK CTLIVE menu1 far's row collapsed by the next pass"
    "\[$T\] OK CTLIVE menu1 far's row visible again once active"
    # Row placement (title screen twice, then the page opened in the match as the pause menu does)
    "\[$T\] OK CTPLACE menu1 toggle directly after Sprint in Movement"
    "\[$T\] OK CTPLACE menu1 far at the end of General"
    "\[$T\] OK CTKEYS menu1 toggle shows F9 and Gamepad_FaceButton_Right"
    "\[$T\] OK CTGAMEPAD menu1 toggle's selectors allow gamepad keys \(true, true\)"
    "\[$T\] OK CTGAMEPAD menu1 Sprint's selectors don't \(false, false\)"
    "\[$T\] OK CTDEAD menu1 no visible row of an undeclared control and no unlabeled row"
    "\[$T\] OK CTDEAD menu1 skeltest:gone is on the page and collapsed"
    "\[$T\] OK CTPLACE menu1b toggle directly after Sprint in Movement"
    "\[$T\] OK CTPLACE match1 toggle directly after Sprint in Movement"
    "\[$T\] OK CTGAMEPAD match1 toggle's selectors allow gamepad keys \(true, true\)"
    "\[$T\] OK CTDEAD match1 skeltest:far is on the page and collapsed"
    # Keyboard and gamepad capture
    "\[$T\] OK CTCAPKEY menu1 list\(\) reports key K"
    "\[$T\] OK CTCAPKEY menu1 QueryKeysMappedToAction holds K and not F9"
    "\[$T\] OK CTCAPPAD menu1 list\(\) reports gamepad Gamepad_FaceButton_Top"
    "\[$T\] OK CTCAPPAD menu1 the replaced button is no longer live"
    "\[$T\] OK CTKEYS menu1b toggle shows K and Gamepad_FaceButton_Top"
    # Fires in a match
    "\[$T\] OK CTMATCH match1 toggle's context added again"
    "\[$T\] OK CTSTATE match1 K held: true"
    "\[$T\] OK CTSTATE match1 K released: false"
    "\[$T\] OK CTSAV match1 the \.sav holds skeltest:toggle and skeltest:gone"
    "\[$T\] CTSURPRISE far: "
    "\[$T\] END result=PASS"
)
$controlsRestart = $started + @(
    "\[$T\] SCENARIO controls-restart "
    "\[$N\] INPUT skeltest:toggle active: "
    "\[$N\] INPUT Controls page \(opened\): \d+ rows, [1-9]\d* of core .* [1-9]\d* dead row\(s\) hidden"
    "\[$T\] OK CTSAV restart the \.sav from controls holds skeltest:toggle and skeltest:gone"
    "\[$T\] OK CTRESTART list\(\) reports K / Gamepad_FaceButton_Top"
    "\[$T\] OK CTRESTART QueryKeysMappedToAction holds K and not F9"
    "\[$T\] OK CTPLACE restart toggle directly after Sprint in Movement"
    "\[$T\] OK CTKEYS restart toggle shows K and Gamepad_FaceButton_Top"
    "\[$T\] OK CTDEAD restart no visible row of an undeclared control and no unlabeled row"
    "\[$T\] OK CTDEAD restart skeltest:gone is on the page and collapsed"
    "\[$T\] OK CTSAV restart the \.sav still holds skeltest:gone"
    "\[$T\] END result=PASS"
)
# Core story 31: the create-server screen as a host, one launch written for the VM at 1280x720 (run.ps1 -Scenario
# createserver -Target vm). END result=PASS already means every check the test made passed; these name the ones the
# acceptance criteria rest on.
# Core story 50 (core 0.33.0): images from files at the title screen (image.lua's build). The good images: a Texture2D of
# the file's size, the box its requested size, status ok; one texture for one file; the bad rows: the placeholder,
# failed with the reason, one WARN per file and reason (the group's escape image at menu1 shares e1's file and reason, so
# that line may name either); the cache empty after removal and after 200 cycles; the churn's textures gone after a GC.
$image = $started + @(
    "\[$T\] SCENARIO image "
    "\[$T\] OK IMGFIX cache\.txt names the cache fixtures"
    "\[$T\] IMGLINKS junc=true .* hard=true"
    "\[$T\] OK IMGSHARED "
    "\[$T\] OK IMGIMPORTS 5 imports for 6 images over 5 files"
    "\[$T\] OK IMGHAS "
    "\[$T\] OK IMGEMPTY after removing every image the file cache holds 0 entries"
    "\[$T\] OK IMGCHURN 200 cycles: the file cache holds 0 entries"
    "\[$T\] OK IMGSTAGED the churn's three files staged as [1-3] canonical copies"
    "\[$T\] OK IMGGC after a garbage collection 0 of the churn's \d+ textures are still alive"
    "\[$T\] OK IMGGC the file cache is empty"
    "!\[$T\] OK IMGBAD .* status ok"
    "\[$T\] END result=PASS"
)
foreach ($id in $imgCaseIds) { $image += "\[$T\] OK CASE menu1\.img-$id " }
foreach ($id in 'img\.a ok-64', 'img\.b pal-64', 'img\.a2 ok-64 \(shared\)', 'img\.wide wide-256x128', 'img\.cache cache [0-9a-f]{64}', 'img\.small small-16 \(minPx 16\)') {
    $image += "\[$T\] OK IMGOK $id`: brush Texture2D "
}
$rel = 'not a relative path inside your mod folder'
$imgBad = @(
    , @('e1', "../$($name)SkelPeer/x.png", $rel)
    , @('e1b', "../$($name)SkelPeer/x.png", $rel)
    , @('e2', 'img/../img/ok-64.png', $rel)
    , @('e3', 'C:\Windows\x.png', $rel)
    , @('e4', '\\srv\x.png', $rel)
    , @('e5', '/img/ok-64.png', $rel)
    , @('e6', 'img/a.png:s', $rel)
    , @('e7', 'img/CON.png', $rel)
    , @('e8', 'img//a.png', $rel)
    , @('l1', 'img/junc/x.png', 'outside its folder (a link?)')
    , @('l3', 'img/hard.png', 'a file with more than one hard link')
    , @('b1', 'img/missing.png', 'not found')
    , @('b2', 'img/not-png.png', 'not a PNG')
    , @('b3', 'img/truncated.png', 'damaged PNG: truncated (a chunk longer than the file)')
    , @('b4', 'img/bad-crc.png', 'damaged PNG: bad CRC in IDAT')
    , @('b5', 'img/bad-zlib.png', 'damaged PNG: bad zlib data')
    , @('b6', 'img/short-data.png', 'damaged PNG: less image data than its size needs')
    , @('b7', 'img/bad-filter.png', 'damaged PNG: a scanline has a filter byte above 4')
    , @('b8', 'img/big-300k.png', 'larger than 262144 bytes')
    , @('b9', 'img/huge-2_5m.png', 'larger than 2097152 bytes')
    , @('b10', 'img/px-4096.png', '4096x4096 pixels, outside 64 to 512')
    , @('b11', 'img/small-16.png', '16x16 pixels, outside 64 to 512')
)
foreach ($b in $imgBad) {
    $image += "\[$T\] OK IMGBAD $($b[0]) $([regex]::Escape($b[1])): placeholder T_Warning "
    if ($b[0] -ne 'e1b') { $image += "#1|\[$T\] WARN image '[^']+': file '$([regex]::Escape($b[1]))' can't be shown \($([regex]::Escape($b[2]))\); showing a placeholder" }
}
# The file symlink needs Windows' permission to make one (soft); the cache name mismatch (the name is generated).
$image += "?\[$T\] OK IMGBAD l2 img/sym\.png: placeholder T_Warning "
$image += "\[$T\] OK IMGBAD b12 cache [0-9a-f]+: placeholder T_Warning "
$image += "#1|\[$T\] WARN image 'img\.b12': cache '[0-9a-f]{64}' can't be shown \(not the file its name says\); showing a placeholder"

$createServer = $started + @(
    "\[$T\] SCENARIO createserver "
    "\[$T\] OK CSSETUP watcher, text and checkbox on host createServer before any key"
    "\[$T\] OK CSNONE no create-server screen yet"
    # AC 1: ten real opens and Backs: ten opened (each with the text and the checkbox in CanvasPanel_21, a new text
    # widget each time), ten closed, ten distinct screens, no lost.
    "#10|\[$T\] OK CSOPENED \d+ menu1: "
    "#10|\[$T\] OK CSCLOSED-BACK \d+ closed "
    "\[$T\] OK CSEVENTS 10 opens: opened=10 closed=10 lost=0"
    "\[$T\] OK CSDISTINCT 10 opens, 10 distinct paths"
    "\[$T\] OK CSNEWTEXT 10 opens, 10 distinct text widgets"
    "\[$T\] OK CSNOLOST no lost before Create"
    "\[$T\] OK CSCHECK a real click on the checkbox "
    "#1|\[$T\] CSCHANGE 1 true"
    # Poll-first (story 34): no hook on the screen's class.
    "!Registered script hook .*CreateServer_C"
    # AC 2: Create (friends-only only), the map change: closed or lost, no error after it; the next menu works.
    # Core story 46: a window over the screen (the 11th open). Escape, BACK and screen.close hand focus back (the card,
    # then the screen); Enter then toggles the card, a second Enter restores it; the screen's Back closes it (parent).
    "\[$T\] OK CSOPENED 11 over: "
    "\[$T\] OK OVVIEW the stalker card scrolled into view"
    "\[$T\] OK OVCARD the stalker card "
    "\[$T\] OK OVOPEN window OV over createServer open, top=OV, focus=ov-check"
    "\[$T\] OK OVESC closed reason=close returned=returnTo(-button)? card focused=true DiscordButton_2 focused=false"
    "\[$T\] OK OVENTER Enter on the focused card toggled its Available (true -> false|false -> true) \(DiscordButton_2 focused=false\)"
    "\[$T\] OK OVRESTORE a second Enter restored "
    "\[$T\] OK OVBACK closed reason=close returned=returnTo(-button)? card focused=true DiscordButton_2 focused=false"
    "\[$T\] OK OVNONE screen.close without returnTo: reason=api returned=screen DiscordButton_2 focused=false"
    "\[$T\] OK OVBACKFN the screen's Back handler ran"
    "\[$T\] OK OVPARENT the screen's Back closed the window: reason=parent after [0-9.]+ s, isOpen=false, returned=menu"
    "!\[$T\] FAIL OV"
    "\[$T\] OK CSOPENED 12 create: "
    "\[$T\] OK CSFRIENDS the screen is set to Friends-Only \(FriendsOnly=true, "
    "\[$T\] WORLD match "
    "\[$T\] OK CSCREATE after Create and the map change: (closed|lost) for the screen "
    "\[$T\] OK CSMATCHNONE "
    "\[$T\] CSMATCH window 1 "
    "\[$T\] CSMATCH end "
    "\[$T\] WORLD menu2 "
    "\[$T\] OK CSOPENED 13 menu2: "
    "\[$T\] OK CSTHEME "   # UI design system story 5: the Theme setting on Nucleus, no owner: core restyles Create World
    # UI design system story 8: Create World's buttons and preset box as core's (UPDATE and DELETE on the hidden page
    # too), SAVE key-focused in its focused state (shot cs-states); then Auto with an owner styled, and restored from
    # the archetypes when the owner leaves on that open
    "\[$T\] OK CSBTN SAVE WORLD PRESET, UPDATE, DELETE \(hidden page\) standard, CONFIRM WORLD SETTINGS primary and the preset box read back as core's polar-night tokens$"
    # Game-update V8.3.3 story 50: a game bar's back presses the game's own button (gamescreen.lua GBBACK)
    "\[$T\] OK GBBACK the probe bar is created on the open screen$"
    "\[$T\] OK GBBACK a click on the bar's BACK pressed Create_3: the screen draws in full "
    "\[$T\] OK GBESC core ran nothing for Escape \(the fallback did not run\)$"
    "\[$T\] OK CSBTNFOCUS SAVE WORLD PRESET key-focused \(true\) shows the focused state \(the accent frame\)$"
    # Release 15 polish story 2: the session name box never scaled under Polar Night; the Public dialog drawn in the theme
    "\[$T\] OK CSBOXHOLD rest "
    "\[$T\] OK CSBOXHOLD hover "
    "\[$T\] OK CSBOXHOLD away "
    "\[$T\] OK CSPUBLOOK the Public dialog under Polar Night draws no worn material "
    "\[$T\] OK CSMENU2 closed "
    "\[$T\] OK CSOPENED 14 menu2: "
    "\[$T\] OK CSBTNOWNER Auto with an owner on polar-night: the buttons and the box drawn as core's$"
    # Release 15 polish story 10: one frame around each text box under Polar Night, the game's border back after
    "\[$T\] OK CSBOXFRAME both text boxes' own thin borders are drawn as nothing under Polar Night \(core's frame is the only one\)$"
    "\[$T\] OK CSBOXHOVER with the pointer on the session name box both thin borders are still drawn as nothing$"
    "\[$T\] OK CSBOXINSET Polar Night: the preset box's hint sits level with the typed text: hint -?[0-9.]+ px, text -?[0-9.]+ px from the frame's left edge \(right edges -?[0-9.]+ and -?[0-9.]+\)$"
    "\[$T\] OK CSBOXINSETRESTORE the owner left: the preset box's hint back at the game's own inset: hint -?[0-9.]+ px, text -?[0-9.]+ px from the frame's left edge \(right edges -?[0-9.]+ and -?[0-9.]+\)$"
    "\[$T\] OK CSBOXRESTORE the owner left: both text boxes' own thin borders are drawn again \(RoundedBox\)$"
    "\[$T\] OK CSBTNRESTORE the owner left on the open: every button and the preset box back from its archetype \(the worn strip, the labels' own colours\)$"
    # Game update V8.3.3 story 13: the game's own World Settings tab bar adopted (worldtabs.lua WT.steps)
    "\[$T\] OK WTSETUP "
    "\[$T\] OK CSOPENED 15 wt: "
    "\[$T\] OK WTPLACED "
    "\[$T\] OK WTOPEN "
    "\[$T\] OK WTCLICK crew: "
    "\[$T\] OK WTCLICK enemies: "
    "\[$T\] OK WTCLICK supplies: "
    "\[$T\] OK WTCLICK expedition: "
    "\[$T\] OK WTBADGE "
    "\[$T\] OK WTMARKER "
    "\[$T\] OK WTMARKERPOS "
    "\[$T\] OK WTMARKEROTHER "
    "\[$T\] OK WTHOVERMOVE "
    "\[$T\] OK WTTABPLATE "
    "\[$T\] OK WTTABRESTORE "
    "\[$T\] OK WTMARKERSTOCK "
    "\[$T\] OK WTMARKEROFF "
    "\[$T\] OK WTRESET askReset "
    "\[$T\] OK WTCANCEL "
    "\[$T\] OK WTRESET2 "
    "\[$T\] OK WTRESETRUN "
    "\[$T\] OK WTRESET0 "
    "\[$T\] OK WTKEYS E "
    "\[$T\] OK WTKEYSWRAP "
    "\[$T\] OK WTKEYSQ "
    # Design language ticket 46: the game's check boxes (worldtabs.lua WTCHECK...)
    "\[$T\] OK WTCHECK polar-night: "
    "\[$T\] OK WTCHECKHOVER "
    "\[$T\] OK WTCHECKFOCUS "
    "\[$T\] OK WTCHECKSTOCK live nightmare: "
    "\[$T\] OK WTCHECK polar-night again: "
    "\[$T\] OK WTCHECKSTOCK stock open: "
    # Release 15 polish story 20: focus follows LB/RB and Q/E (worldtabs.lua WTFOCUS..., once per theme)
    "\[$T\] OK WTFOCUSTAB polar-night E: "
    "\[$T\] OK WTFOCUSTAB polar-night Q: "
    "\[$T\] OK WTFOCUSTAB polar-night Q wrap: "
    "\[$T\] OK WTFOCUSTAB polar-night E wrap: "
    "\[$T\] OK WTFOCUSTAB polar-night E again: "
    "\[$T\] OK WTFOCUSENTER polar-night "
    "\[$T\] OK WTFOCUSDOWN polar-night "
    "\[$T\] OK WTFOCUSROW polar-night "
    "\[$T\] OK WTFOCUSTYPE polar-night "
    "\[$T\] OK WTFOCUSTAB nightmare E: "
    "\[$T\] OK WTFOCUSTAB nightmare Q: "
    "\[$T\] OK WTFOCUSTAB nightmare Q wrap: "
    "\[$T\] OK WTFOCUSTAB nightmare E wrap: "
    "\[$T\] OK WTFOCUSTAB nightmare E again: "
    "\[$T\] OK WTFOCUSENTER nightmare "
    "\[$T\] OK WTFOCUSDOWN nightmare "
    "\[$T\] OK WTFOCUSROW nightmare "
    "\[$T\] OK WTFOCUSTYPE nightmare "
    "#4|\[$T\] OK WTFOCUSROW "
    "\[$T\] OK WTTHEME "
    "\[$T\] OK WTREMOVE "
    # Game update V8.3.3 story 15: one left edge on the game's World Settings (worldtabs.lua WTEDGE ...)
    "\[$T\] OK WTEDGE crew: "
    "\[$T\] OK WTEDGE enemies: "
    "\[$T\] OK WTEDGE supplies: "
    "\[$T\] OK WTEDGE expedition: "
    "\[$T\] OK WTEDGEBACK "
    "\[$T\] OK WTEDGEPAD "
    "\[$T\] OK WTEDGESTOCK "
    # Game update V8.3.3 story 53: the row look inside the tab groups (worldtabs.lua)
    "\[$T\] OK ROWARROWHOT "
    "\[$T\] OK ROWBANDFOCUS "
    "\[$T\] OK ROWARROWIDLE "
    "\[$T\] OK ROWBANDIDLE "
    "!\[$T\] WARN .*(left edge pass failed|padding can't be read|game labels failed|game label's padding back failed)"
    # AC 4: the bad-input group (before connect, on the game thread, off it).
    "\[$T\] OK CASES game before-connect recorded=3"
    "\[$T\] DEBUG hud tick n=\d+ "
    "!\[$T\] WARN (?!$slowWarnOk)"
    "!\[$T\] ERROR"
    "\[$T\] END result=PASS"
)
foreach ($id in 'pre-game-watch', 'pre-game-unwatch', 'pre-game-isopen') { $createServer += "\[$T\] OK CASE $id " }
foreach ($id in $gameCaseIds) { $createServer += "\[$T\] OK CASE menu1\.ui-game-$id " }
foreach ($id in 'watch', 'unwatch', 'isopen') { $createServer += "\[$T\] OK CASE menu1\.off-ui-game-$id " }
foreach ($id in $overCaseIds + 'over-closed') { $createServer += "\[$T\] OK CASE menu1\.ui-screen-$id " }   # core story 46
foreach ($id in $overCaseIds) { $createServer += "\[$T\] OK CASE over\.ui-screen-$id " }
# Core story 32: elements inside the create-server screen's settings list (VerticalBox_202), one launch written for the
# VM at 1280x720 (run.ps1 -Scenario gameinsert -Target vm). END result=PASS already means every check the test made
# passed; these name the ones the acceptance criteria rest on. No session is made (Create is never clicked).
$gameInsert = $started + @(
    "\[$T\] SCENARIO gameinsert "
    "\[$T\] OK GISETUP "
    "\[$T\] OK GISNAP VerticalBox_202 before any container element: \d+ game rows, none of ours \(0\)"
    # Review loop 1 (Design Note 8): made while open, attached on the next tick, one rebuild for all of them.
    "\[$T\] OK GICREATE 21 texts and a checkbox made while the screen is open: none attached in the call \(true\), .*; 1 rebuild\(s\) for all"
    # AC 1-2: five after Overlay_28 (children 2-6), fourteen after Overlay_738, in creation order; every game row's order
    # and slot values against the snapshot; one widget per element. Made while open, ten opens, the final open, after
    # the picker clicks, after the preset and after the late creates.
    "#15|\[$T\] OK GIORDER "
    "#15|\[$T\] OK GISLOTS .*: \d+ game rows in their order with the snapshot's slot values"
    "#15|\[$T\] OK GIONE "
    # Every game picker in the rebuilt list shows its option from before the rebuild (created, ten opens, final, late).
    "#13|\[$T\] OK GIPICKS .*: \d+ game pickers in the rebuilt list show their options from before the rebuild"
    # Ten opens by real clicks: one rebuild per open, new widgets each time.
    "#10|\[$T\] OK GIREBUILD open \d+: VerticalBox_202 rebuilt 1 time\(s\)"
    "#10|\[$T\] OK GINEW open \d+: "
    "\[$T\] OK GITEN 10 opens by real clicks: .*; 10 distinct screens, 10 distinct knob widgets, lost=0"
    "#12|\[$T\] OK GIOPENED \d+ "
    "#12|\[$T\] OK GICLOSED \d+ "
    "\[$T\] OK GIEVENTS opened=12 closed=12 lost=0"
    # AC 3: the unknown anchor (last) and the unknown container (not attached): one WARN each in the whole run.
    "#1|\[$T\] WARN ui createServer: anchor 'Overlay_NOPE' is not a child of 'VerticalBox_202'"
    "#1|\[$T\] WARN ui createServer: container 'VerticalBox_NOPE' is missing"
    # AC 4: the game's own controls after the rebuild.
    "\[$T\] OK GICONFIG "
    "\[$T\] OK GIDIFF a real click on the Difficulty picker's arrow changed it"
    "\[$T\] OK GILOBBY a real click on Lobby Time's arrow"
    "\[$T\] OK GIPNAME "
    "\[$T\] OK GISAVE a real click on SAVE WORLD PRESET saved "
    "\[$T\] OK GILOBBY2 "
    "\[$T\] OK GILOAD loading "
    "\[$T\] OK GIDELETE a real click on DELETE removed "
    # AC 5 (review loop 1): the checkbox in the list takes a real click; two creates while open with Lobby Time changed:
    # one rebuild on the next tick, Lobby Time (a rebuilt row) keeps the player's value.
    "\[$T\] OK GICB a real click on the checkbox in VerticalBox_202 \(at end\) ran onChange once with true \(1 call"
    "\[$T\] OK GILATELOBBY "
    "\[$T\] OK GILATE two texts made while open: not attached in the call \(true\), .*, 1 rebuild\(s\) for both"
    "\[$T\] OK GILATEKEEP "
    "\[$T\] OK GIRESTORE core put back [1-9]\d* game picker option"
    # Poll-first (story 34): no hook on the screen's class.
    "!Registered script hook .*CreateServer_C"
    "!\[$T\] WARN (?!$slowWarnOk|ui createServer: anchor 'Overlay_NOPE' |ui createServer: container 'VerticalBox_NOPE' )"
    "!\[$T\] ERROR"
    "\[$T\] END result=PASS"
)
foreach ($id in $insCaseIds) { $gameInsert += "\[$T\] OK CASE menu1\.ui-ins-$id " }
# Core story 62: the pause menu as a game screen, one launch written for the VM at 1280x720 (run.ps1 -Scenario pausemenu
# -Target vm; a local listen map, no session). END result=PASS already means every check the test made passed; these name
# the ones the acceptance criteria rest on. PMSTOCK: the pause menu with nothing on it has the stock tree's child count and
# no core widget; PMKEYS: Tab, the arrows and Enter give the same focus sequence with core's elements on it. Lobby and match.
$pauseMenu = $started + @(
    "\[$T\] SCENARIO pausemenu "
    "\[$T\] OK PMNONE "
    "\[$T\] OK PMSTOCK with nothing on pauseMenu the root has 16 child\(ren\) \(stock 16\) and 0 core widget\(s\) under it"
    "\[$T\] OK PMSETUP "
    "\[$T\] OK PMOPENED first 1: "
    "\[$T\] OK PMKEYS the focus sequence with core's elements on the pause menu equals the stock one "
    # Release 15 polish story 2: the strip behind RESUME / OPTIONS / LEAVE ends at the buttons, stock and Polar Night
    "\[$T\] OK PMFIT stock "
    "\[$T\] OK PMFIT polar-night "
    "#3|\[$T\] OK PMOPENED lobby \d: "
    "#3|\[$T\] OK PMOPENED match \d: "
    "\[$T\] OK PMCYCLES lobby "
    "\[$T\] OK PMCYCLES match "
    "\[$T\] OK PMBACKSPACE lobby "
    "\[$T\] OK PMBACKSPACE match "
    "\[$T\] OK PMWFOCUS lobby "
    "\[$T\] OK PMWFOCUS match "
    "\[$T\] OK PMWESC lobby "
    "\[$T\] OK PMWESC match "
    "\[$T\] OK PMWESC2 lobby "
    "\[$T\] OK PMWESC2 match "
    "\[$T\] OK PMPARENT lobby "
    "\[$T\] OK PMPARENT match "
    "\[$T\] OK PMGAMEINPUT lobby "
    "\[$T\] OK PMGAMEINPUT match "
    "\[$T\] OK PMNOLOST "
    "\[$T\] PMDONE "
    # a container missing from the pause menu: hidden, one WARN in the whole run (story 32's behaviour)
    "#1|\[$T\] WARN ui pauseMenu: container 'Nope_1' is missing"
    # Poll-first (story 34): no hook on the screen's class.
    "!Registered script hook .*UI_NuclearPauseMenu_C"
    "!\[$T\] FAIL "
    "!\[$T\] WARN (?!$slowWarnOk|ui pauseMenu: container 'Nope_1' )"
    "!\[$T\] ERROR"
    "\[$T\] END result=PASS"
)
foreach ($p in 'lobby', 'match') {
    foreach ($id in $pmCaseIds) { $pauseMenu += "\[$T\] OK CASE $p\.pm-$id " }
    foreach ($id in 'watch', 'isopen', 'over') { $pauseMenu += "\[$T\] OK CASE $p\.off-pm-$id " }
}
# Core story 64: windows over the HUD in the lobby and in a match, one launch written for the VM at 1280x720 (run.ps1
# -Scenario winmatch -Target vm; a local listen map, no session). END result=PASS already means every check the test made
# passed; these name the ones the acceptance criteria rest on, lobby and match. WMPARENT: the lobby's window closed once with
# reason parent when the match loaded.
$winMatch = $started + @(
    "\[$T\] SCENARIO winmatch "
    "\[$T\] OK WMMENU "
    "\[$T\] OK WMOPEN lobby "
    "\[$T\] OK WMOPEN match "
    "\[$T\] OK WMESC lobby "
    "\[$T\] OK WMESC match "
    "\[$T\] OK WMGAME lobby "
    "\[$T\] OK WMGAME match "
    "\[$T\] OK WMRET lobby "
    "\[$T\] OK WMRET match "
    "\[$T\] OK WMPAUSEOPEN lobby "
    "\[$T\] OK WMPAUSEOPEN match "
    "\[$T\] OK WMPAUSE lobby "
    "\[$T\] OK WMPAUSE match "
    "\[$T\] OK WMPAUSE2 lobby "
    "\[$T\] OK WMPAUSE2 match "
    "\[$T\] OK WMPARENTOPEN "
    "\[$T\] OK WMPARENT "
    "\[$T\] OK WMPARENTCURSOR "
    "\[$T\] WMDONE "
    # design language ticket 55: a drop-down in a window over something opens its list
    "\[$T\] OK WMDDTITLE "
    "\[$T\] OK WMDDOPEN lobby "
    "\[$T\] OK WMDDOPEN match "
    "\[$T\] OK WMDDMOUSE lobby "
    "\[$T\] OK WMDDMOUSE match "
    "\[$T\] OK WMDDKEYS lobby "
    "\[$T\] OK WMDDKEYS match "
    "\[$T\] OK WMDDESC lobby "
    "\[$T\] OK WMDDESC match "
    "\[$T\] OK WMDDOUT lobby "
    "\[$T\] OK WMDDOUT match "
    "\[$T\] OK WMDDGONE lobby "
    "\[$T\] OK WMDDGONE match "
    "\[$T\] OK WMDDGAME lobby "
    "\[$T\] OK WMDDGAME match "
    "\[$T\] OK WMDDPMWIN lobby "
    "\[$T\] OK WMDDPMWIN match "
    "\[$T\] OK WMDDPM lobby "
    "\[$T\] OK WMDDPM match "
    "\[$T\] OK WMDDMAP "
    "!its list could not open"
    "!\[$T\] FAIL "
    "!\[$T\] WARN (?!$slowWarnOk)"
    "!\[$T\] ERROR"
    "\[$T\] END result=PASS"
)
foreach ($p in 'lobby', 'match') {
    foreach ($id in $wmCaseIds) { $winMatch += "\[$T\] OK CASE $p\.wm-$id " }
    $winMatch += "\[$T\] OK CASE $p\.off-wm-over "
}
# Core story 33: game-style rows and the game's picker in the create-server screen's settings list, one launch written
# for the VM at 1280x720 (run.ps1 -Scenario nativerow -Target vm). END result=PASS already means every check the test
# made passed; these name the ones the acceptance criteria rest on. No session is made (Create is never clicked).
$nativeRow = $started + @(
    "\[$T\] SCENARIO nativerow "
    "\[$T\] OK NRSETUP "
    # AC 1-2: on every open each like row's copied values (background brush and tint, the Border's padding and alignment,
    # label and "?" font, colour and justification, every inner slot, the row's own slot) equal the live Difficulty
    # row's; one widget and one set of parts per row; the game choice shows its option; a new widget each open.
    "#22|\[$T\] OK NRLOOK open \d+ nr-r[12]: copied values equal the Difficulty row's"
    "#11|\[$T\] OK NRONE open \d+: one widget per row \(r1 at child 2, right after Overlay_28\)"
    "#11|\[$T\] OK NRPICK open \d+: the game choice shows its option \(Low; selected Low, default Low\)"
    "#11|\[$T\] OK NRFALLBACK open \d+: "
    "#11|\[$T\] OK NRNEW open \d+: "
    "\[$T\] OK NRTEN 10 opens by real clicks: .*; 10 distinct screens, 10 distinct row widgets, lost=0"
    "#23|\[$T\] OK NROPENED \d+ "
    "\[$T\] OK NREVENTS opened=23 closed=23 lost=0"
    # story 71: 12 more opens with a help line bar; no open reuses a box left in the old panel's layers
    "#12|\[$T\] HLSTALE open \d+: "
    "!\[$T\] HLSTALE open \d+: .* STALE"
    "\[$T\] OK HLSTALE 12 opens "
    # AC 3: like = Overlay_NOPE: core's game look, exactly one WARN in the whole run.
    "#1|\[$T\] WARN ui createServer: row 'nr-r3' is like 'Overlay_NOPE', which is not a game row on the open screen"
    # AC 1 (the tooltip) and AC 4 (the arrow): the game's tooltip widget with three lines; a real click, onChange once.
    "\[$T\] OK NRCONFIG "
    "\[$T\] OK NRTIP the .\?.'s ToolTipWidget is a W_ToolTip3_C whose Description has 3 lines \(Visible true\)"
    "\[$T\] OK NRARROW a real click on the game choice's next arrow ran onChange once with 4 \(Medium; 1 call\(s\); the picker shows Medium\)"
    "#1|\[$T\] NRCHANGE 4 Medium"
    "\[$T\] OK NRSET set\(h, 2\) shows Off with no callback \(0 call\(s\)\)"
    # UI design system story 50: the help line over World Settings (nativerow.lua)
    "\[$T\] OK HLGQ "
    "\[$T\] OK HLGSLOT "
    "\[$T\] OK HLGKEYS "
    "\[$T\] OK HLGLONG "
    "\[$T\] OK HLGPAD "
    "\[$T\] OK HLGMOUSE "
    "\[$T\] OK HLGMOUSE2 "
    "\[$T\] OK HLGMOUSE3 "
    "\[$T\] OK HLGSTILL "
    "\[$T\] OK HLGTHEME2 "
    "\[$T\] OK HLGBACK "
    # Poll-first (story 34): no hook on the screen's class; the picker's arrows are the only new hooks.
    "!Registered script hook .*CreateServer_C"
    "!\[$T\] WARN (?!$slowWarnOk|ui createServer: row 'nr-r3' is like 'Overlay_NOPE', )"
    "!\[$T\] ERROR"
    "\[$T\] END result=PASS"
)
foreach ($id in $nrCaseIds) { $nativeRow += "\[$T\] OK CASE menu1\.ui-nr-$id " }
$manual = @(
    "\[$T\] SCENARIO manual "
    "\[$T\] CONNECT ok $N $Ver "
    "\[$T\] ATTACH 1 "
    "\[$T\] DEBUG ui attach 'manual' (created|reused) "
    "!\[$T\] FAIL "
    "!\[$T\] ERROR"
    "!\[$N\] ERROR"
    "?!\[$T\] WARN manual "
)
# Core story 22: the pair-run roles (test/pair/nucleus-scenarios.ps1). net-host / net-vanilla-host judge the host's log
# (the host can't tell a modded B from a vanilla one, so both are the same checks), net-client B's.
$netHost = $started + @(
    "\[$T\] SCENARIO net-host "
    "\[$T\] NETROLE net-host "
    "\[$N\] NET world .* role=host"
    "\[$N\] NET spawned ${N}Net_C_\d+ in .* replicates=true alwaysRelevant=true owner=none "
    "\[$T\] NETPUB skeltest\.revivesN=8 ok=true result=true server=\S+ us=\d+ players=[01]\s*$"
    "\[$T\] NETPUB skeltest\.enemyDamage=250 ok=true result=true server=\S+ us=\d+ players=[01]\s*$"
    "\[$T\] NETPUB nuclearnightmare-community\.skeltest-ns\.x=1 ok=true result=published "
    "\[$T\] NETHOST PlayerArray holds 2 players "
    "\[$T\] NETPUB skeltest\.enemyDamage=260 ok=true result=true server=\S+ us=\d+ players=2\s*$"
    "\[$T\] OK NETHOST ${N}Net count=1 authority=true"
    "\[$T\] END result=PASS"
    "!\[$N\] (ERROR|WARN) NET"
)
$netClient = $started + @(
    "\[$T\] SCENARIO net-client "
    "\[$T\] NETROLE net-client "
    "\[$N\] NET world .* role=client"
    "\[$N\] NET holding ${N}Net_C_\d+ \(NotifyOnNewObject\) "
    "!\[$N\] NET spawned"
    "\[$T\] NETWATCH skeltest\.revivesN value=8 why=nil role=client "
    "\[$T\] NETWATCH skeltest\.enemyDamage value=250 why=nil role=client "
    "\[$T\] NETWATCH skeltest\.enemyDamage value=260 why=nil role=client "
    "\[$T\] NETWATCH nuclearnightmare-community\.skeltest-ns\.x value=1 why=nil role=client "
    "\[$T\] OK NETCLIENT read enemyDamage 0\.\.200 -> nil, out-of-bounds"
    "#1|\[$T\] WARN $N\.net: skeltest\.enemyDamage = \d+ is outside this mod's bounds 0\.\.200"
    "\[$T\] OK NETCLIENT publish raised: $([regex]::Escape($name.ToLower()))\.net\.publish: only the host publishes \(this machine is a client\)"
    "\[$T\] OK NETCLIENT channel op on a client -> err:client "
    "\[$T\] OK NETCLIENT ${N}Net count=1 authority=false"
    "\[$T\] OK NETCLIENT after the match started: revivesN=8 enemyDamage=2[56]0 "
    "\[$T\] OK NETCLIENT watch saw enemyDamage=260"
    "\[$T\] END result=PASS"
    "!\[$N\] WARN NET (ignoring|dropped)"
    "!\[$N\] ERROR"
)
# Core story 84: the host's and the joined machine's WORLD watch lines (the two maps are compared by the story's verify script).
$netHost += $world + "\[$T\] WORLD watch role=host map=/Game/\S+ sameFrame=true "
$netClient += $world + "\[$T\] WORLD watch role=client map=/Game/\S+ sameFrame=true "
# Core story 23: the presence pair-run roles (test/pair/nucleus-scenarios.ps1). presence-host judges the host's log of
# the presence run (join, the forge sequence, B's leave), presence-client B's, presence-vanilla-host the host's log with
# an unmodded B. The cross-machine timings (join within 2 s of the controller, leave within 2 s) are computed by the
# scenario's Check from both logs.
$Lo = [regex]::Escape($name.ToLower())
$presenceCommon = $started + @(
    "\[$N\] NET world .* role=host"
    "\[$N\] PRESENCE hooked .*${N}Presence_C:${N}_PresenceIn"
    "\[$N\] PRESENCE saw controller \S+ \(player \S+\) server=[\d.]+ "
    "#1|\[$N\] PRESENCE spawned ${N}Presence_C_\d+ for \S+ \(player \S+, try 1\) replicates=true alwaysRelevant=true owner=\S+ server="
    "!\[$N\] PRESENCE spawned ${N}Presence_C_\d+ .* owner=none "
    "\[$T\] OK PRESENCE host record pid=-?\d+ $Lo=$Ver,skeltest=0\.1\.0 "
    # lobby sync story 1: the host's two test entries, written on its <name>Net and listed as its own
    "\[$T\] OK HOSTMODS registered skeltest-both=1\.0\.0;both: registered"
    "\[$T\] OK HOSTMODS registered skeltest-hp=1\.0\.0;host-plus: registered"
    "\[$T\] OK HOSTMODS self source=self list=skeltest-both=1\.0\.0@both,skeltest-hp=1\.0\.0@host-plus\s*$"
    "\[$N\] NET HostMods written on ${N}Net_C_\d+: skeltest-both=1\.0\.0@both,skeltest-hp=1\.0\.0@host-plus\s*$"
    "!\[$N\] WARN NET could not set HostMods"
    "\[$T\] END result=PASS"
    "!\[$N\] ERROR"
)
$presenceHost = $presenceCommon + @(
    "\[$T\] SCENARIO presence-host "
    # catalogs-by-url story 6: the fixture entry, recorded as from the fake catalog A1B2C3D4E5F60718, is tagged on the host
    "\[$T\] OK HOSTCAT registered nuclearnightmare-community\.skeltest-cat: registered"
    "\[$T\] OK HOSTCAT self list=skeltest-both=1\.0\.0@both,skeltest-hp=1\.0\.0@host-plus,nuclearnightmare-community\.skeltest-cat=1\.0\.0@both catalog=A1B2C3D4E5F60718 others-untagged=true"
    "\[$N\] NET HostMods written on ${N}Net_C_\d+: skeltest-both=1\.0\.0@both,skeltest-hp=1\.0\.0@host-plus,nuclearnightmare-community\.skeltest-cat=1\.0\.0@both#A1B2C3D4E5F60718\s*$"
    "!\[$T\] FAIL HOSTCAT"
    "\[$T\] PRESENCEROLE presence-host "
    "\[$T\] PRESENCEEV joined pid=-?\d+ mod=skeltest version=0\.1\.0 previous=nil local=false server=[\d.]+"
    "\[$T\] OK PRESENCE joined b=-?\d+ $Lo=$Ver,skeltest=0\.1\.0 "
    "\[$T\] OK PRESENCE step=0 host=$Lo=$Ver,skeltest=0\.1\.0 b=$Lo=$Ver,skeltest=0\.1\.0 "
    "\[$T\] OK PRESENCE step=1 host=$Lo=$Ver,skeltest=0\.1\.0 b=$Lo=$Ver,skeltest=0\.1\.0 "
    "\[$T\] OK PRESENCE step=2 host=$Lo=$Ver,skeltest=0\.1\.0 b=$Lo=$Ver,skeltest=0\.1\.0 "
    "\[$T\] OK PRESENCE step=3 host=$Lo=$Ver,skeltest=0\.1\.0 b=$Lo=$Ver,skeltest-forge=1\.0\.0 "
    "\[$T\] OK PRESENCE step=4 host=$Lo=$Ver,skeltest=0\.1\.0 b=$Lo=$Ver,skeltest=7\.7\.7 "
    "\[$T\] OK COMPAT b=true\s*$"
    "\[$T\] OK COMPAT b=false incompatible\s*$"
    "\[$T\] PRESENCE forge-done "
    "#1|\[$N\] WARN PRESENCE (rejected|dropped) "
    "\[$T\] PRESENCEEV left pid=-?\d+ mod=$Lo version=nil previous=$Ver local=false "
    "\[$T\] PRESENCEEV left pid=-?\d+ mod=skeltest version=nil previous=7\.7\.7 local=false "
    "\[$T\] OK PRESENCE b-left mods=$Lo,skeltest presence=nil,absent "
    "\[$N\] PRESENCE player -?\d+ left \(\S+\): 2 mod\(s\) removed \($Lo=$Ver,skeltest=7\.7\.7\); destroyed ${N}Presence_C_\d+ "
    "\[$T\] OK PRESENCE ${N}Presence count=0 after B left "
)
$presenceVanillaHost = $presenceCommon + @(
    "\[$T\] SCENARIO presence-vanilla-host "
    "\[$T\] PRESENCEROLE presence-vanilla-host "
    "\[$T\] OK PRESENCE vanilla: ${N}Presence count=1 owned by another player's controller=true"
    "\[$T\] OK PRESENCE vanilla: no event for another player \(0\)"
    "!\[$N\] PRESENCE record player "
    "!\[$T\] PRESENCEEV joined .* local=false "
)
$presenceClient = $started + @(
    "\[$T\] SCENARIO presence-client "
    "\[$T\] PRESENCEROLE presence-client "
    "\[$N\] NET world .* role=client"
    "\[$N\] PRESENCE holding ${N}Presence_C_\d+ \((NotifyOnNewObject|FindAllOf)\) "
    "#1|\[$N\] PRESENCE report sent \(first\) on ${N}Presence_C_\d+: $Lo=$Ver,skeltest=0\.1\.0 server="
    "!\[$N\] PRESENCE spawned"
    "!\[$N\] WARN PRESENCE ignoring"
    "\[$T\] OK PRESENCECL presence raised: $Lo\.net\.presence: only the host knows presence \(this machine is a client\)"
    "\[$T\] OK PRESENCECL watchPresence raised: $Lo\.net\.watchPresence: only the host knows presence \(this machine is a client\)"
    "\[$T\] OK PRESENCECL compatible raised: $Lo\.net\.compatible: only the host knows presence \(this machine is a client\)"
    # lobby sync story 1: A's two test entries with source host and A's core version, within 5 s of becoming a client
    # (world 1, the lobby; it runs on the match map, so the match starts with no map change, docs/networking.md)
    # (catalogs-by-url story 6: plus the fixture mod's entry, tagged with the fake catalog B has not added)
    "\[$T\] OK HOSTMODS world=1 source=host core=$Ver list=skeltest-both=1\.0\.0@both,skeltest-hp=1\.0\.0@host-plus,nuclearnightmare-community\.skeltest-cat=1\.0\.0@both after="
    "\[$N\] NET host mods: host \(host core $Ver\): skeltest-both=1\.0\.0@both,skeltest-hp=1\.0\.0@host-plus,nuclearnightmare-community\.skeltest-cat=1\.0\.0@both#A1B2C3D4E5F60718\s*$"
    "\[$T\] LOBBYCAT world=1 id=skeltest-both source=official catalog=official syncable=true\s*$"
    "\[$T\] LOBBYCAT world=1 id=skeltest-hp source=official catalog=official syncable=true\s*$"
    "\[$T\] LOBBYCAT world=1 id=nuclearnightmare-community\.skeltest-cat source=untrusted catalog=A1B2C3D4E5F60718 syncable=false\s*$"
    "\[$T\] OK LOBBYCAT world=1 rows=3 official=2 untrusted=1"
    "\[$T\] OK LOBBYCAT store unchanged catalogs=\S* added=false"
    "!\[$T\] FAIL (HOSTMODS|LOBBYCAT)"
    "!\[$N\] WARN NET (rejected|dropped) .*HostMods"
    "\[$T\] PRESENCECL holding ${N}Presence_C_\d+ "
    "\[$T\] OK PRESENCECL forge step=0 sent=1 "
    "\[$T\] OK PRESENCECL forge step=1 sent=1 "
    "\[$T\] OK PRESENCECL forge step=2 sent=1 bytes=9000 "
    "\[$T\] OK PRESENCECL forge step=3 sent=1 "
    "\[$T\] OK PRESENCECL forge step=4 sent=50 "
    "\[$T\] PRESENCECL leaving server=[\d.]+"
    "\[$T\] OK PRESENCECL back in the menu"
    "\[$T\] END result=PASS"
    "!\[$N\] ERROR"
)
# Core story 83 (VM only): the five mods that use core.ui (as checked out in mods/) connect and open their UI,
# with no extra-argument error in the log. An error a mod catches with pcall and doesn't log can't show here.
$dependents = $started + @(
    "\[$T\] SCENARIO dependents "
    "\[ModManager\] CONNECT ok $N "
    "\[Waypoints\] CONNECT ok $N "
    "\[CustomGameSettings\] CONNECT ok $N "
    "\[HudClock\] CONNECT ok $N "
    "\[DevTools\] CONNECT ok $N "
    "\[$T\] OK DEPSHOWN ModManager Manage Mods window"
    "\[$T\] OK DEPSHOWN CustomGameSettings World Settings rows"
    "\[$T\] OK DEPSHOWN CustomGameSettings enemy popup"
    "\[$T\] OK DEPSHOWN HudClock clock on the HUD"
    "\[$T\] OK DEPSHOWN Waypoints panel in the Journal"
    "\[$T\] OK DEPSHOWN DevTools window"
    "\[${N}SkelPeer\] PEERLOAD create ok=true hook=true"
    "\[${N}SkelPeer\] PEERLOAD shown"
    "\[$T\] OK DEPLOAD "
    "!\.ui\.[\w.]+: expected .*argument"
    "!expected (at most )?\d+ arguments?"
    "!PEERLOAD (failed|create ok=false)"
    "!\[${N}SkelPeer\] ERROR"
    "!native: FAULT"
    "\[$T\] END result=PASS"
)
# UI design system story 7: the Theme setting on the title menu, the HUD and the Journal (thscreens.lua). With the
# setting on Nucleus core's own state restyles each at its next open (MENUTHEME, HUDTHEME, JTHEME) and the elements
# there resolve polar-night, a pinned nightmare one too (MENUPIN, JTHEME); on Auto the next Journal keeps the game's look
# (JAUTO). Every th-* audit has no fault, the shots are taken, and no game look piece is missing or failing. The pause
# menu's PTHEME waits for core story 62 (its skip line). Story 10 adds the menu buttons' lines (below).
$themes = $started + @(
    "\[$T\] SCENARIO themes "
    "\[$T\] OK MENUTHEME "
    "\[$T\] OK MENUPIN "
    # UI design system story 24: only the top window takes input, after a live Theme change both ways (real mouse)
    "#4|\[$T\] OK TOPINPUT (opened|after nightmare|after polar-night|end): the lower window reads HitTestInvisible and the upper Visible"
    "#3|\[$T\] OK TOPINPUT (centre|corner) after (n\w+|polar-night): the lower button is not hovered"
    "#2|\[$T\] OK TOPINPUT centre after (n\w+|polar-night): no click reached the lower button"
    "\[$T\] OK TOPINPUT corner after polar-night: no click reached the lower button"
    "\[$T\] OK TOPINPUT the upper window still takes its own click"
    "!\[$T\] FAIL TOPINPUT"
    "!\[$T\] TOPINPUT lower (centre|corner) clicked"
    "\[$T\] OK HUDTHEME "
    "\[$T\] OK HUDPIN "
    "\[$T\] OK JTHEME "
    "\[$T\] OK JAUTO "
    "\[$T\] PTHEME skipped: "
    "\[$T\] OK THAUDIT th-menu on menu faults=0 "
    "\[$T\] OK THAUDIT th-hud on hud faults=0 "
    "\[$T\] OK THAUDIT th-journal on journal faults=0 "
    "\[$T\] AUDIT th-menu done elements=\d+ faults=0"
    "\[$T\] AUDIT th-hud done elements=\d+ faults=0"
    "\[$T\] AUDIT th-journal done elements=\d+ faults=0"
    "\[$T\] OK MAPKEY IA_Map is bound to the letter [A-Z] in IMC_Default"
    # UI design system story 10: the title menu's buttons and the SkelTest entry on core's classes (MENUBTN: the classes,
    # three slot tints, three labels), the focus variant on and off (MENUBTNFOCUS), the pause part skipped without core
    # story 62 (PBTN), and at the Auto title the game's classes, label colour and unchanged sizes (MENUBTNRESTORE); no
    # <Core>_MenuStyle refusal or fault in game
    "\[$T\] THENTRY the menu entry added"
    "#1|\[$T\] OK MENUBTN the eleven buttons and the entry "
    "#3|\[$T\] OK MENUBTN BP_$($N)MenuStyle_\w+_C's normal tint "
    "#3|\[$T\] OK MENUBTN \w+'s label "
    "#6|\[$T\] OK MENUBTNSTATES BP_$($N)MenuStyle_\w+_C: all seven state brushes "
    "#3|\[$T\] OK MENUBTNTEXT \w+: Active "
    "!\[$T\] FAIL MENUBTNSTATES"
    "!\[$T\] FAIL MENUBTNTEXT"
    "!\[$T\] FAIL MENUBTN"
    "\[$T\] OK MENUBTNFOCUS OPTIONS with key focus "
    "\[$T\] OK MENUBTNFOCUS focus moved to QUIT"
    "!\[$T\] FAIL MENUBTNFOCUS"
    "\[$T\] PBTN skipped: "
    "\[$T\] OK MENUBTNRESTORE every button and the entry on the game's class"
    "\[$T\] OK MENUBTNRESTORE each desired size equals the styled one"
    "\[$T\] OK MENUBTNRESTORE OPTIONS's label "
    "!\[$N\] native: REFUSED $($N)_MenuStyle"
    "!\[$N\] native: FAULT .*$($N)_MenuStyle"
    # UI design system story 46: the game's own pickers on Create World's first page are core drop-downs under polar-night (each
    # picker collapsed behind one) and the arrows again, with no drop-down left, under nightmare and auto (P46PICK, at the
    # open, after each live change); a real click opens the session type's list, which holds the picker's options (P46LIST),
    # a real click on the next option changes the real picker, and one on the first brings it back (P46CHOICE)
    "#2|\[$T\] OK P46PICK menu1 (polar-night|live polar-night): every game picker is a drop-down, its picker collapsed "
    "#2|\[$T\] OK P46PICK menu1 live (nightmare|auto): the arrows are back on every picker and no drop-down is left "
    "#1|\[$T\] OK P46LIST the open list shows the picker's \d+ options "
    "#2|\[$T\] OK P46CHOICE a real click on the drop-down's "
    "\[$T\] OK P46KEY the drop-down shows the real picker's option after the key "
    "#2|\[$T\] OK P46KEYLIST (other option|original back): Enter on the focused drop-down opened its list "
    "#2|\[$T\] OK P46KEYLIST (other option|original back): Enter chose the option, the real picker moved "
    "\[$T\] OK P46MAP a real click on the MAP drop-down's option "
    "\[$T\] OK P46ROW a real click on the Difficulty drop-down's option "
    "\[$T\] OK P46MAPBACK a real click on the MAP \(back\) drop-down's option "
    "\[$T\] OK P46ROWBACK a real click on the Difficulty \(back\) drop-down's option "
    "!\[$T\] FAIL P46"
    # UI design system story 48: nothing on Create World's first page moves when the pointer or key focus lands on a group
    # (HVSTILL: the five groups' pieces keep their rectangles and render transforms) under polar-night; under nightmare the
    # game's own hover scale is only reported
    "#5|\[$T\] OK HVSTILL menu1 polar-night [a-z ]+: nothing moves on hover "
    "#5|\[$T\] OK HVSTILL menu1 polar-night [a-z ]+: nothing moves on keyboard focus "
    "#10|\[$T\] OK HVSTILL menu1 nightmare [a-z ]+: the game's own (hover|focus look), reported only "
    "!\[$T\] FAIL HVSTILL"
    "!\] WARN game look"
    # Design language ticket 46: the OPTIONS tabs' check boxes (thscreens.lua P37CHECK)
    "#5|\[$T\] OK P37CHECK menu1 tab \d polar-night: "
    "\[$T\] OK P37CHECK menu1 live nightmare: "
    "\[$T\] END result=PASS"
)
# UI design system story 30: the user's crash path by real clicks in both themes (thscreens.lua lobbyMM): a live theme
# change, CREATE LOBBY, INVITE FRIENDS (Steam's dialog shot and closed), CLOSE LOBBY, then the SkelTest entry's window;
# in the VM (which stages Mod Manager) also Mod Manager's real MANAGE MODS, its window open and closed again. A click
# that missed and needed the Lua fallback fails.
foreach ($th in 'nightmare', 'polar-night') {
    $themes += @(
        "\[$T\] LOBBYMM $th the live change "
        "\[$T\] OK LOBBYMM $th no Mod Manager window is open before the lobby-button click"
        "\[$T\] OK LOBBYMM $th a real click on CREATE LOBBY: party has=true"
        "\[$T\] LOBBYMM $th Escape for Steam's invite dialog"
        "\[$T\] OK LOBBYMM $th a real click on CLOSE LOBBY: party has=false"
        "\[$T\] OK LOBBYMM $th the game runs and the test entry opened its window"
        "\[$T\] OK LOBBYMM $th the test entry's window closed before MANAGE MODS"
    )
    if ($Target -eq 'vm') {
        $themes += @(
            "\[$T\] OK LOBBYMM $th the game runs and Mod Manager's window opened"
            "\[$T\] OK LOBBYMM $th Mod Manager's window closed with Escape"
        )
    }
}
$themes += @(
    "!\[$T\] FAIL LOBBYMM"
    "!\[$T\] LOBBYMM \w+ fallback: "
    "!\[$T\] LOBBYMM the test entry's window did not open"
)
# Story 30, review loop 1: in the VM, Mod Manager's two opens (one per theme) read every mod's settings and the running
# game's version: no reply lost to the Blueprint default (a channel call inside the click hook while core's own
# HandleButtonClicked pre-hook waits on core's hook thread; docs/blueprint-mods.md pitfall 18), and a version on both.
if ($Target -eq 'vm') {
    $themes += @(
        "!\[ModManager\] WARN the settings of .* could not be read: call-failed bp-default"
        "#2|\[ModManager\] OPEN rows=\d+ total=\d+ lang=\w+ game=V\d"
    )
}
# Distribution story 14: the host gate. SkelPeer, installed with scope host, stays dormant at the title (one CONNECT
# dormant line, no onReady) and gets CONNECT ok and onReady exactly once after the test dependent hosts Tower Island;
# the order is checked below.
$scopeHost = $started + @(
    "\[$T\] SCENARIO scope-host "
    "#1|\[$Peer\] CONNECT dormant $Peer`: scope host, waiting until this machine hosts"
    "#1|\[$Peer\] CONNECT ok $N $Ver "
    "#1|\[$Peer\] PEERSCOPE ready 1 role=host"
    "!\[$Peer\] PEERSCOPE ready [02-9]"
    "\[$T\] OK SCOPEHOST menu1 role="
    "\[$T\] OK SCOPEHOST menu1 the host-scoped peer had no onReady at the title \(0\)"
    "\[$T\] OK SCOPEHOST match1 role=host"
    "\[$T\] OK SCOPEHOST match1 the peer had onReady exactly once after hosting \(1\)"
    "!\[$Peer\] (ERROR|WARN)"
    "\[$T\] END result=PASS"
)
# Map mods v1 story 2 (core 0.53.0): a fixture map mod (Mods/DemoMap with a map block, the kit's DemoMap_P.pak) listed in Create
# World's MAP choice after the game's four maps, picked with the box's own arrow, and hosted through Create (a Friends-Only
# session): the host lands in the fixture's level and <core>.map.setup reaches done. One launch written for the VM at 1280x720
# (run.ps1 -Scenario mapmod -Target vm); END result=PASS already means every check the test made passed.
$mapMod = $started + @(
    "\[$T\] SCENARIO mapmod "
    "\[$N\] MAPCHOICE 1 map mod\(s\) will be listed in Create World: Demo Map \(test\)"
    "\[$N\] MAPCHOICE hooked the game instance's create-session success"
    "\[$N\] MAPCHOICE hooked the game's hosted-map travel \(OpenHostedMap\)"
    "\[$N\] MAPCHOICE Create World's MAP choice: 1 map mod\(s\) added after the stock maps \(now 5 option\(s\)\)"
    "\[$T\] OK MMSTOCK "
    "\[$T\] OK MMLISTED "
    "\[$T\] OK MMFRIENDS "
    "\[$T\] MMDDPICK ok: the fixture map chosen by real clicks on the MAP drop-down"
    "!\[$T\] MMDDFALLBACK"
    "\[$T\] OK MMSELECT "
    "\[$N\] MAPCHOICE the session was created on map mod 'Demo Map \(test\)' \(DemoMap\): the game's hosted-map travel now opens /Game/Mods/DemoMap/Maps/L_DemoMap"
    "\[$N\] MAPCHOICE OpenHostedMap's map is now /Game/Mods/DemoMap/Maps/L_DemoMap\.L_DemoMap"
    "\[$T\] OK MMLEVEL "
    "\[$T\] OK MMSETUP "
    "\[$T\] OK MMMINIMAP "
    "\[$T\] OK MMVIEW "
    "\[$N\] MAP HUD minimap row registered for /Game/Mods/DemoMap/Maps/L_DemoMap"
    "\[$N\] RELEVANT \w+ bAlwaysRelevant=true"
    "\[$N\] MAPSETUP always relevant \(map-wide objectives\): [1-9]\d* objects"
    "!\[$N\] RELEVANT \w+ bAlwaysRelevant=(false|nil)"
    "\[$T\] OK MMOUTAGE-GEN "
    "\[$T\] OK MMOUTAGE-ON "
    "\[$T\] OK MMOUTAGE-CUT "
    "\[$T\] OK MMSTAY "
    "\[$T\] OK MMTOUCH "
    "\[$T\] OK MMOUTAGE-END "
    # Map service story 24: the end screen's Next Location (a stock choice travels as the game does, then the fixture map is chosen from the stock map's end screen)
    "\[$N\] MAPCHOICE 1 map mod\(s\) will be listed in the end screen's Next Location"
    "\[$T\] OK MMENDLIST stock "
    "#2|\[$N\] MAPCHOICE the end screen's Next Location: 1 map mod\(s\) added after the stock maps \(now 5 option\(s\)\)"
    "\[$T\] OK MMENDPICK stock "
    "\[$T\] OK MMENDSHOWN stock "
    "\[$T\] OK MMENDRETRY stock "
    "\[$T\] OK MMENDLEVEL stock "
    "\[$T\] OK MMENDLIST mod "
    "\[$T\] OK MMENDPICK mod "
    "\[$T\] OK MMENDSHOWN mod "
    "\[$T\] OK MMENDRETRY mod "
    "#2|\[$N\] MAPCHOICE OpenHostedMap's map is now /Game/Mods/DemoMap/Maps/L_DemoMap\.L_DemoMap"
    "#2|\[$N\] MAPCHOICE the session was created on map mod 'Demo Map \(test\)' \(DemoMap\): the game's hosted-map travel now opens /Game/Mods/DemoMap/Maps/L_DemoMap"
    "\[$T\] OK MMENDLEVEL mod "
    "\[$T\] OK MMENDSETUP "
    "\[$N\] MAPTITLE countdown title set to 'Demo Map \(test\)'"
    "\[$N\] MAPTITLE touchdown text '.*' -> 'Demo Map \(test\), Test Region \(.*\)'"
    # Map service story 29: the second fixture (built for an older core) is refused, said on the title menu and listed nowhere
    "#1|\[$N\] WARN MAPMODS skipped DemoMapOld: not offered: built for nuclearnightmare-community\.$($name.ToLowerInvariant()) 0\.54\.0"
    "\[$N\] MAPMODS 1 refused level\(s\) are guarded"
    "#1|\[$N\] JOIN message shown: Map needs an update"
    "\[$T\] OK MMNOTICE "
    "\[$T\] OK MMOLDLISTED "
    "\[$T\] OK MMENDOLD stock "
    "\[$T\] OK MMENDOLD mod "
    "!\[$N\] native: mapguard: "
    "!\[$N\] (WARN|ERROR) (MAPCHOICE|MAPMODS(?! skipped DemoMapOld: ))"
    "!\[$T\] FAIL MM"
    "!\[$T\] ERROR"
    "\[$T\] END result=PASS"
)
# Map service story 29: the fixture map mod with its level cooked on older marker classes and a mod.json needing ^0.54.0
# (run.ps1 -Scenario mapold -Target vm): the title menu says why, the map isn't offered, OpenLevel to its level (listen,
# solo and another spelling) is stopped by the native guard with the game still on the menu, and a stock world is created afterwards.
$mapOld = $started + @(
    "\[$T\] SCENARIO mapold "
    "#1|\[$N\] WARN MAPMODS skipped DemoMap: not offered: built for nuclearnightmare-community\.$($name.ToLowerInvariant()) 0\.54\.0"
    "\[$N\] MAPMODS 1 refused level\(s\) are guarded"
    "#3|\[$N\] native: mapguard: /Game/Mods/DemoMap/Maps/L_DemoMap not loaded"
    "#3|\[$N\] WARN MAPMODS a refused level was not loaded: /Game/Mods/DemoMap/Maps/L_DemoMap"
    "#4|\[$N\] JOIN message shown: Map needs an update"
    "!\[$N\] JOIN message shown: (Couldn't join|Map mod missing)"
    "\[$T\] OK MONOTICE "
    "\[$T\] OK MOSTAY listen "
    "\[$T\] OK MOSTAY solo "
    "\[$T\] OK MOSTAY spelled "
    "\[$T\] OK MOREFUSED listen "
    "\[$T\] OK MOREFUSED solo "
    "\[$T\] OK MOREFUSED spelled "
    "\[$T\] OK MOLISTED "
    "\[$T\] OK MOSTOCKWORLD "
    "!\[$T\] FAIL MO"
    "\[$T\] END result=PASS"
)
# Game update V8.3.3 story 75: the Item marker's names. One launch written for the VM (run.ps1 -Scenario items -Target vm): Shotgun and
# Buckshot spawned from BP_Marker_Item actors by core's items section, picked up, the shotgun fired and reloaded; then every
# catalogued item from a grid of markers beside a direct-spawn grid, shots of both, each picked up. END result=PASS already means
# every check the test made passed; the lines below also fail the run when a check never ran.
$itemCount = ([regex]::Matches([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'lua/pkg/map/items.lua')), '(?m)^      class = ')).Count
$items = $started + @(
    "\[$T\] SCENARIO items "
    "\[$T\] OK ITA-MARKERS "
    "\[$T\] OK ITA-RUN "
    "\[$T\] OK ITA-SPAWN Shotgun spawned"
    "\[$T\] OK ITA-SPAWN Buckshot spawned"
    "\[$T\] OK ITA-CLASS "
    "\[$T\] OK ITA-AMMO "
    "\[$T\] OK ITA-PICK the shotgun was picked up"
    "\[$T\] OK ITA-PICKB "
    "\[$T\] OK ITA-EQUIP "
    "\[$T\] OK ITA-FIRE "
    "\[$T\] OK ITA-RELOAD "
    "\[$T\] OK ITB-MARKERS "
    "\[$T\] OK ITB-RUN "
    "\[$T\] OK ITB-SPAWN "
    "\[$T\] OK ITB-DIRECT "
    "\[$T\] OK ITB-REST "
    "#$itemCount|\[$T\] OK ITB-PICK "
    "#$itemCount|\[$T\] OK ITB-PHOTO "
    "\[$T\] OK WPC-WIRE 520 "
    "\[$T\] OK WPC-WIRE 8192 "
    "\[$T\] OK WPC-WIRE 8193 "
    "\[$T\] OK ITEMSDONE "
    "!\[$T\] FAIL "
    "!\[$N\] (WARN|ERROR) MAPSETUP"
    "\[$T\] END result=PASS"
)
# Core story 89: a map's generator can power anything, or nothing. One launch written for the VM (run.ps1 -Scenario generators
# -Target vm): four Generator markers spawned at run time (lights only, a door only, nothing, a computer), core's sections run
# on them, then each generator run with a real interaction.
$generators = $started + @(
    "\[$T\] SCENARIO generators "
    "\[$T\] OK GEN-MARKERS "
    "\[$T\] OK GEN-RUN "
    "\[$T\] OK GEN-SPAWN 4 of 4 "
    "\[$T\] OK GEN-EQUIPMENT "
    "\[$T\] OK GEN-DARK "
    "\[$T\] OK GEN-LOCKED "
    "\[$T\] OK GEN-OFF "
    "#4|\[$T\] OK GEN-POWERED "
    "\[$T\] OK GEN-LIT "
    "\[$T\] OK GEN-OTHERS "
    "\[$T\] OK GEN-UNLOCKED "
    "\[$T\] OK GEN-EMPTY "
    "\[$T\] OK GEN-RADIO "
    "\[$T\] OK GENDONE "
    "#4|\[$T\] MAPLOG OK WIRE BP_GeneratorGameplayNew_C `"Story89 "
    "!\[$T\] MAPLOG FAIL "
    "!\[$T\] FAIL "
    "!\[$N\] (WARN|ERROR) MAPSETUP"
    "\[$T\] END result=PASS"
)
if ($NoRegion) { # game-update V8.3.3 story 78: the fixture without map.region gives the plain "<name> (<date>)" line
    $mapMod = @($mapMod | ForEach-Object { if ($_ -like "*Test Region*") { "\[$N\] MAPTITLE touchdown text '.*' -> 'Demo Map \(test\) \(.*\)'"; "!\[$N\] MAPTITLE touchdown text '.*' -> '.*, Test Region" } else { $_ } })
}
# Map mods v1 story 3 (core 0.55.0): the join check's pair-run roles (test/pair/nucleus-scenarios.ps1; the fixture map mod
# DemoMap 1.0.0 on the host, on the matching client, at 0.9.0 on the old client, absent on the missing client).
$mjId = 'nuclearnightmare-community\.demomap'
$mjHost = $started + @(
    "\[$T\] SCENARIO mapjoin-host "
    "\[$T\] MAPJOINROLE mapjoin-host "
    "\[$T\] MAPJOIN host OpenHostedMap map rewritten to /Game/Mods/DemoMap/Maps/L_DemoMap"
    "\[$N\] JOIN the host lists map mod '$mjId' 1\.0\.0 \(ok:registered\)"
    "\[$N\] NET HostMods written on ${N}Net_C_\d+: .*$mjId=1\.0\.0@both"
    "\[$T\] OK MAPJOIN hostmods in the level carry the map mod "
    "!\[$T\] FAIL MAPJOIN"
    "\[$T\] END result=PASS"
)
$mjClientCommon = $started + @(
    "\[$T\] MAPJOINROLE mapjoin-client"
    "!\[$T\] FAIL MAPJOIN"
    "\[$T\] END result=PASS"
)
$mjClient = $mjClientCommon + @(
    "\[$T\] SCENARIO mapjoin-client "
    "\[$N\] NET world .* role=client"
    "\[$T\] OK MAPJOIN hostmods in the level carry the map mod "
    "\[$N\] JOIN map mod 'Demo Map \(test\)' matches the host \(host 1\.0\.0, here 1\.0\.0\)"
    "\[$T\] OK MAPJOIN client stayed in the fixture's level for \d+ s"
    "!\[$N\] (WARN|ERROR) JOIN"
    "!\[$N\] JOIN message shown"
    "!\[$N\] JOIN .*leaving to the main menu"
)
$mjClientOld = $mjClientCommon + @(
    "\[$T\] SCENARIO mapjoin-client-old "
    "\[$N\] NET world .* role=client"
    "\[$N\] WARN JOIN map mod 'Demo Map \(test\)': the host has version 1\.0\.0, this machine 0\.9\.0; leaving to the main menu"
    "\[$N\] JOIN message shown: Different map version"
    "\[$T\] OK MAPJOIN client is back on the title menu after the map "
    "!\[$N\] (WARN|ERROR) JOIN (?!map mod)"
)
# Map service story 29: B holds the old DemoMap (old pak, need ^0.54.0), A the current one: B keeps running and is told.
$mjClientOutdated = $mjClientCommon + @(
    "\[$T\] SCENARIO mapjoin-client-outdated "
    "\[$N\] WARN MAPMODS skipped DemoMap: not offered: built for "
    "\[$N\] native: mapguard: /Game/Mods/DemoMap/Maps/L_DemoMap not loaded"
    "\[$N\] JOIN message shown: Map needs an update \(its level was not loaded\)"   # not the start notice B shows before it joins
    "!\[$N\] JOIN message shown: (Couldn't join|Map mod missing)"
    "!\[$N\] WARN JOIN the join message was not shown"
    "\[$T\] OK MAPJOIN the outdated-map client is back on the title menu "
    "\[$T\] OK MAPJOIN the outdated-map client never loaded the fixture's level"
)
$mjClientMissing = $mjClientCommon + @(
    "\[$T\] SCENARIO mapjoin-client-missing "
    "\[$T\] OK MAPJOIN the missing-map client is back on the title menu "
    "\[$N\] JOIN a join from the title menu ended in the default map as a client"
    "\[$T\] OK MAPJOIN the missing-map client never loaded the fixture's level"
    "!\[$N\] (WARN|ERROR) JOIN (?!the join message was not shown)"   # V8.3: the game's own CONNECTION NOTICE (modal) keeps the title menu from opening, so core's message waits; see README
)
# Game update V8.3.3 story 44: the unverified-version policy. SkelPeer's installed mod.json names another game and it connects
# once the title menu is up: under Ask core queues one prompt (a screenshot in the VM run), the test presses Enter
# (KEEP IT OFF), core remembers it and the peer's connect fails saying so; then every setting x fixture and the bad input.
$unverified = $started + @(
    "\[$T\] SCENARIO unverified "
    "#1|\[$Peer\] PEERUV the title menu is up; connecting"
    "#1|\[$N\] UNVERIFIED $Peer is unverified for this game .*asking the player"
    "#1|\[$Peer\] CONNECT waiting $Peer`: its game version is not verified; $N is asking the player"
    "#1|\[$N\] UNVERIFIED $Peer answered off"
    "#1|\[$Peer\] PEER could not connect: $Peer is held back: you chose to keep it off on this game\."
    "!\[$Peer\] PEERUV ready"
    "\[$T\] OK UV the title menu is up"
    "\[$T\] OK UV peer under ask, not answered: "
    "\[$T\] OK UV the shown prompt is still unanswered: "
    "\[$T\] OK UV held: "
    "\[$T\] OK UV theme=polar-night ok=true"
    "\[$T\] OK UV a second mod waits for its own prompt: "
    "\[$T\] OK UV theme=auto ok=true"
    "\[$T\] OK UV the answered mod is held before the reset: "
    "\[$T\] OK UV unverified-reset forgets the answer: "
    "\[$T\] OK UV the next check asks again: "
    "\[$T\] OK UV a second reset forgets nothing: "
    "\[$T\] OK UV core's own folder has nothing to forget: "
    "\[$T\] OK UV asked again after the reset: "
    "\[$T\] OK UV settings-set forget=true ok=true"
    "\[$T\] OK UV KEEP forgot nothing: "
    "\[$T\] OK UV settings-set forget=true \(2\) ok=true"
)
foreach ($setting in 'allow', 'block', 'ask') {
    foreach ($k in 'old', 'opt', 'ok') { $unverified += "\[$T\] OK UV $setting $k`: " }
    $unverified += "\[$T\] OK UV $setting core is never held: "
}
$unverified += @(
    "\[$T\] OK UV unverified-state queued no prompt and kept no answer: "
    "\[$T\] OK UV unverified-check under block: "
    "\[$T\] OK UV unverified-check under allow: "
    "\[$T\] OK UV unverified-check on core: "
    "\[$T\] OK UV unverified-check no payload refused: "
    "\[$T\] OK UV unverified-state no payload refused: "
    "\[$T\] OK UV unverified-reset no payload refused: "
    "\[$T\] OK UV unverified-check unknown folder is judged unknown and runs: "
    "\[$T\] OK UV unverified-state unknown folder is judged unknown and runs: "
    "\[$T\] END result=PASS"
)
# Design language story 33 (CAP-17, UI-28): the listsel scenario, once per theme (test/SkelTest/Scripts/listsel.lua).
$listsel = $started + @("\[$T\] SCENARIO listsel ")
foreach ($th in 'nightmare', 'polar-night') {
    foreach ($id in 'LSROWH', 'LSOPEN', 'LSHOVER', 'LSCLICK', 'LSKEYUP', 'LSENTER', 'LSBACK', 'LSRIGHT', 'LSNOENTRY', 'LSSTATS', 'LSROWCLICK', 'LSDRAG', 'LSRCLICK', 'LSBDHOOK', 'LSOUTSIDE') {
        $listsel += "\[$T\] OK $id $([regex]::Escape($th))[: ]"
    }
}
$listsel += "\[$T\] OK LSGAP polar-night: " # design language story 41: Polar Night only
$listsel += @("!\[$T\] FAIL LS","\[$T\] END result=PASS")
# Release 15 polish story 17: a drop-down's list after a garbage collection (test/SkelTest/Scripts/dropgc.lua).
$dropdownGc = $started + @(
    "\[$T\] SCENARIO dropdown-gc "
    "\[$T\] OK DDGC kept "
    "#23|\[$T\] OK DDGC open \d+ "
    "\[$T\] OK DDGC realclick "
    "\[$T\] OK DDGC second "
    "\[$T\] OK DDGC summary 23/23 "
    "\[$T\] OK DDGC time "
    "\[$T\] OK DDGC modmanager after a collection"
    "\[$T\] OK DDGC createworld after a collection"
    "\[$T\] OK DDGC modmanager outside: "
    "\[$T\] OK DDGC createworld outside: "
    "\[$T\] OK DDGC modmanager-nightmare outside: "
    "ui window backdrop hook registered on "
    "!\[$T\] FAIL "
    "!ui screen##dd attach left "
    "!WARN drop-downs: their lists"
    "\[$T\] END result=PASS"
)
# Core story 68: the modswitch scenario (test/SkelTest/Scripts/modswitch.lua), seven sessions in one VM run: the MS* lines of
# every session (the numbers are the session) and one END at the end.
$modswitch = $started + @("\[$T\] SCENARIO modswitch ")
foreach ($s in 1..7) { $modswitch += "\[$T\] MODSWITCH session $s$" }
$msIds = @{ 1 = 'FIX', 'FIXB', 'NOREC', 'STAGE', 'STAGED', 'TWICE', 'PAUSEWHILE'; 2 = 'OFF', 'NOREC', 'STATUS', 'NOTHING', 'STAGE'; 3 = 'BACK', 'NOREC', 'PAUSE'
    4 = 'BPAUSED', 'REC', 'SAVE', 'AON', 'INREC', 'NOTSTAGED', 'STAGE'; 5 = 'OFF', 'BSTILL', 'RECSAME', 'STATUS', 'STAGE'; 6 = 'BACK', 'RECSAME', 'ENABLE'
    7 = 'AON', 'BON', 'NOREC', 'NONE' }
foreach ($s in 1..7) { foreach ($id in $msIds[$s]) { $modswitch += "\[$T\] OK MS$id s$s " } }
foreach ($s in 1..6) { $modswitch += "\[$T\] OK MSSTART s$s " }
$modswitch += @("!\[$T\] FAIL MS", "\[$T\] END result=PASS")
# Core story 73: the orphan scenario (CAT.orphan in test/SkelTest/Scripts/catalog.lua), one VM session: an uncataloged mod with
# installed.txt records is unstaged ok (two recorded files, never settings.json, and its mods.txt line), a hand-installed one is
# refused not-in-catalog (no installed record), another version is changed, and nothing stays staged.
$orphan = $started + @("\[$T\] SCENARIO orphan ")
foreach ($id in 'ORPHSTART', 'ORPHREFRESH', 'ORPHFIX', 'ORPHJOBok', 'ORPHOK', 'ORPHPAYLOAD', 'ORPHPLAN', 'ORPHLINE', 'ORPHKEEP', 'ORPHCLEAN',
                'ORPHJOBhand', 'ORPHHAND', 'ORPHHANDPLAN', 'ORPHJOBver', 'ORPHVER', 'ORPHVERPLAN') { $orphan += "\[$T\] OK $id " }
$orphan += @("!\[$T\] FAIL ORPH", "\[$T\] END result=PASS")
# Release 15 polish story 14: the game's own rows in the help line (worldhelp.lua; VM). END result=PASS already means every
# check the test made passed; these name the ones the acceptance criteria rest on.
$worldHelp = $started + @(
    "\[$T\] SCENARIO worldhelp "
    "\[$T\] OK WHREAD "
    "\[$T\] OK WHHOVER nightmare tab "
    "\[$T\] OK WHFOCUS nightmare tab "
    "\[$T\] OK WHHOVER polar-night tab "
    "\[$T\] OK WHFOCUS polar-night tab "
    "\[$T\] OK WHHOVER polar-night SAVE WORLD PRESET"
    "\[$T\] OK WHNOQ polar-night tab 4"
    "\[$T\] OK WHCOVER "
    "\[$T\] OK WHBAND polar-night tab4"
    "!\] WARN .*help of the game"
    "!\] WARN .*row help can't be read"
    "\[$T\] END result=PASS"
)
$worldHelpStock = $started + @(
    "\[$T\] SCENARIO worldhelp-stock "
    "#2|\[$T\] OK WHTIP "
    "#8|\[$T\] OK WHALLQ "
    "\[$T\] OK WHNOQ own bar"
    "\[$T\] OK WHHOVER own bar"
    "\[$T\] END result=PASS"
)
# Design language ticket 54: style.shadow on the HUD over the sky (shadow.lua's build): the alpha read from the widgets under
# each theme. The shots are judged by eye.
$shadow = $started + @(
    "\[$T\] SCENARIO shadow "
    "\[$T\] OK SHADOWSKY time of day frozen"
    "#3|\[$T\] OK SHADOWTEXT "
    "#3|\[$T\] OK SHADOWICON "
    "#3|\[$T\] OK SHADOWLAYER "
    "\[$T\] OK SHADOWTEXT polar-night "
    "\[$T\] OK SHADOWTEXT nightmare back "
    "\[$T\] END result=PASS"
)
$expect = @{
    'shadow' = $shadow
    'orphan' = $orphan
    'modswitch' = $modswitch
    'mapmod' = $mapMod
    'items' = $items
    'generators' = $generators
    'unverified' = $unverified
    'scope-host' = $scopeHost
    'presence-host' = $presenceHost
    'presence-vanilla-host' = $presenceVanillaHost
    'presence-client' = $presenceClient
    'mapjoin-host' = $mjHost
    'mapjoin-client' = $mjClient
    'mapjoin-client-old' = $mjClientOld
    'mapjoin-client-missing' = $mjClientMissing
    'mapjoin-client-outdated' = $mjClientOutdated
    'mapold' = $mapOld
    'net-host'  = $netHost
    'net-vanilla-host' = $netHost
    'net-client' = $netClient
    'skeleton'  = $skeleton
    'ui'        = $ui
    'journal'   = $journal
    'themes'    = $themes
    'dependents' = $dependents
    'menu'      = $menuChecks
    'kinds'     = $started + @("\[$T\] SCENARIO kinds ") + $kindsChecks + @("\[$T\] END result=PASS")
    'createserver' = $createServer
    'gameinsert' = $gameInsert
    'pausemenu' = $pauseMenu
    'winmatch' = $winMatch
    'nativerow' = $nativeRow
    'worldhelp' = $worldHelp
    'worldhelp-stock' = $worldHelpStock
    'intercept' = $intercept
    'controls' = $controls
    'controls-restart' = $controlsRestart
    'image'     = $image
    'listsel'   = $listsel
    'dropdown-gc' = $dropdownGc
    'soak'      = $soak
    'manual'    = $manual
    'bad-input' = $badInput
    'no-native' = @(
        "#1|\[$N\] "
        "\[$N\] ERROR native part is not loaded"
        "\[$T\] NATIVE main\.lua ${N}_NativeVersion missing"
        "\[$T\] ERROR $N's native part is not loaded .* $T will not run\."
        "!\[$N\] CHANNEL hooked"
        "\[$T\] SIGNAL $([regex]::Escape($name.ToLower()))\.map\.setup=none\s*$" # map service story 9: the signal stays none
        "\[$T\] END result=FAIL .*reason=connect"
    )
    'no-pak' = @(
        "\[$N\] READY version=$Ver"
        "#1|\[$N\] ERROR MISSING $N's Blueprint content is not installed"
        "\[$T\] ERROR $N's Blueprint content is not installed \(Content/Paks/LogicMods/$N\.pak\)\. $T will not run\."
        "!\[$N\] CHANNEL hooked"
        "\[$T\] SIGNAL $([regex]::Escape($name.ToLower()))\.map\.setup=none\s*$" # map service story 9: the signal stays none
        "\[$T\] END result=FAIL .*reason=connect"
    )
}

$failed = 0
$warned = 0
Write-Host "--- checks ($Scenario) ---"
foreach ($pattern in ($always + $expect[$Scenario])) {
    if ($pattern.StartsWith('#')) {
        $count, $p = $pattern.Substring(1) -split '\|', 2
        $hits = @($lines | Where-Object { $_ -match $p }).Count
        $ok = $hits -eq [int]$count
        $label = "$pattern (found $hits)"
    } elseif ($pattern.StartsWith('?!')) {
        if ($lines | Where-Object { $_ -match $pattern.Substring(2) }) { Write-Host "warn: $pattern"; $warned++ } else { Write-Host "ok:   $pattern" }
        continue
    } elseif ($pattern.StartsWith('?')) {
        if ($lines | Where-Object { $_ -match $pattern.Substring(1) }) { Write-Host "ok:   $pattern" } else { Write-Host "warn: $pattern"; $warned++ }
        continue
    } elseif ($pattern.StartsWith('!')) {
        $ok = -not ($lines | Where-Object { $_ -match $pattern.Substring(1) })
        $label = $pattern
    } else {
        $ok = [bool]($lines | Where-Object { $_ -match $pattern })
        $label = $pattern
    }
    if ($ok) { Write-Host "ok:   $label" } else { Write-Host "FAIL: $label"; $failed++ }
}
if ($Scenario -eq 'bad-input') {
    # Story 18 AC 4: core.features() in the test dependent equals the list core's READY line shows.
    $ready = @($lines | Where-Object { $_ -match "\[$N\] READY .* features=(\S+)" } | ForEach-Object { $Matches[1] }) | Select-Object -Last 1
    $seen = @($lines | Where-Object { $_ -match "\[$T\] FEATURES (\S+)" } | ForEach-Object { $Matches[1] }) | Select-Object -Last 1
    if ($ready -and $ready -eq $seen) { Write-Host "ok:   core.features() equals the READY line's features ($ready)" }
    else { Write-Host "FAIL: core.features() ($seen) differs from the READY line's features ($ready)"; $failed++ }
}
if ($Scenario -eq 'bad-input') {
    # Core story 67 AC 3: the listing the game printed (FSROW) against the files on disk: names, isDir, size and mtime. Done
    # when the run was on this PC (a host run: the printed Saved is <Instance>\_userdir\Saved, which also proves the native
    # derived it from -userdir); a VM run's disk is not reachable from here (its listing is checked in game: FSSIZES, FSENGINE).
    # The live NuclearNightmare.log kept growing after the listing, so it may be larger and newer now.
    $fsSaved = $null
    foreach ($l in $lines) { if ($l -match "\[$T\] FSPATH saved (.+?)\s*$") { $fsSaved = $Matches[1] } }
    $ownSaved = if ($Instance) { Join-Path (Resolve-Path $Instance) '_userdir\Saved' } else { $null }
    if ($Target -ne 'vm' -and $fsSaved -and $ownSaved -and $fsSaved -ieq $ownSaved -and (Test-Path -LiteralPath $fsSaved)) {
        $epoch = [datetime]::new(1970, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
        $fsGroups = [ordered]@{}
        foreach ($l in $lines) {
            if ($l -match "\[$T\] FSLIST (\S+) (\S+) n=(\d+)") { $fsGroups["$($Matches[1])|$($Matches[2])"] = @{ n = [int]$Matches[3]; rows = [System.Collections.Generic.List[string]]::new() } }
            elseif ($l -match "\[$T\] FSROW ((\S+?)\|(\S+?)\|.+)$") {
                $gk = "$($Matches[2])|$($Matches[3])"
                if ($fsGroups.Contains($gk)) { $fsGroups[$gk].rows.Add($Matches[1].TrimEnd()) }
                else { Write-Host "FAIL: fs listing: an FSROW line for $gk has no FSLIST header before it"; $failed++ }
            }
        }
        if ($fsGroups.Count -lt 2) { Write-Host 'FAIL: fs listing: fewer than two FSLIST groups in the log'; $failed++ }
        foreach ($g in $fsGroups.Keys) {
            $kind, $sub = $g -split '\|', 2
            $dir = Join-Path $fsSaved (@{ 'saved-logs' = 'Logs'; 'saved-crashes' = 'Crashes' }[$kind])
            if ($sub -ne '-') { $dir = Join-Path $dir $sub }
            $disk = @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue | Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } |
                ForEach-Object { [pscustomobject]@{ Name = $_.Name; Dir = [bool]$_.PSIsContainer; Size = if ($_.PSIsContainer) { 0 } else { $_.Length }; Mtime = [DateTimeOffset]::new($_.LastWriteTimeUtc).ToUnixTimeSeconds() } })
            $disk = @($disk | Sort-Object -Property @{ Expression = 'Mtime'; Descending = $true }, @{ Expression = 'Name'; Ascending = $true } | Select-Object -First 64)
            $got = @($fsGroups[$g].rows)
            $bad = [System.Collections.Generic.List[string]]::new()
            if ($got.Count -ne $fsGroups[$g].n) { $bad.Add("header says $($fsGroups[$g].n) rows, log has $($got.Count)") }
            # Order may differ only among entries the live log touched; compare as sets keyed by name.
            $gotByName = @{}
            foreach ($r in $got) { $f = $r -split '\|'; $gotByName[$f[2]] = $f }
            if ($disk.Count -ne $got.Count) { $bad.Add("disk has $($disk.Count) entries, the game listed $($got.Count)") }
            foreach ($d in $disk) {
                $f = $gotByName[$d.Name]
                if (-not $f) { $bad.Add("$($d.Name) is on disk but not listed"); continue }
                $live = $d.Name -ceq 'NuclearNightmare.log'
                $sameSize = if ($live) { [int64]$f[4] -le $d.Size } else { [int64]$f[4] -eq $d.Size }
                $sameTime = if ($live) { [int64]$f[5] -le $d.Mtime } else { [int64]$f[5] -eq $d.Mtime }
                $kindOk = $f[3] -eq $(if ($d.Dir) { 'dir' } else { 'file' })
                if (-not ($sameSize -and $sameTime -and $kindOk)) { $bad.Add("$($d.Name): listed $($f[3]) $($f[4]) $($f[5]), disk $(if ($d.Dir) { 'dir' } else { 'file' }) $($d.Size) $($d.Mtime)") }
            }
            if ($bad.Count -eq 0) { Write-Host "ok:   fs listing $kind $sub matches the disk ($($got.Count) entries)" }
            else { Write-Host "FAIL: fs listing $kind $sub differs from the disk: $($bad -join '; ')"; $failed++ }
        }
    } elseif ($fsSaved) { Write-Host "note: fs listing not compared with the disk (printed Saved $fsSaved is not this instance's _userdir\Saved, or a VM run)" }
}
if ($Scenario -eq 'bad-input') {
    # Mod Manager story 5 AC 1: the test dependent's settings.json after the run holds the values set during it
    # (SkelPeer's test.count, the title-screen test.mode, the restart test.boot) and nothing else, with no .tmp or .bak.
    if ($Instance) {
        $sdir = Join-Path (Resolve-Path $Instance) "NuclearNightmare\Binaries\Win64\ue4ss\Mods\$t"
        $sfile = Join-Path $sdir 'settings.json'
        $vals = $null
        try { $vals = Get-Content $sfile -Raw -ErrorAction Stop | ConvertFrom-Json -AsHashtable } catch { }
        $want = [ordered]@{ 'test.count' = 42; 'test.mode' = 'b'; 'test.boot' = 77 }
        $okVals = $vals -and $vals.Count -eq $want.Count -and -not @($want.Keys | Where-Object { $vals[$_] -ne $want[$_] })
        $raw = if (Test-Path $sfile) { (Get-Content $sfile -Raw) } else { '(missing)' }
        if ($okVals) { Write-Host "ok:   $t's settings.json holds test.count=42, test.mode=b, test.boot=77 and nothing else ($raw)" }
        else { Write-Host "FAIL: $t's settings.json should hold test.count=42, test.mode=b, test.boot=77 and nothing else; it holds $raw"; $failed++ }
        $left = @('settings.json.tmp', 'settings.json.bak' | Where-Object { Test-Path (Join-Path $sdir $_) })
        if (-not $left) { Write-Host "ok:   no settings.json.tmp or .bak left in Mods/$t" }
        else { Write-Host "FAIL: left in Mods/$($t): $($left -join ', ')"; $failed++ }
    } else { Write-Host "warn: no -Instance: $t's settings.json not read back"; $warned++ }
}
if ($Scenario -eq 'net-client') {
    # Core story 22 AC 1: B reads both values within 1 s of core first holding the host's <name>Net (one clock: core's
    # ClockMicros, read by core's state and by the test dependent in the same process).
    $hold = @($lines | Where-Object { $_ -match "\[$N\] NET holding .* us=(\d+)" } | ForEach-Object { [int64]$Matches[1] }) | Select-Object -First 1
    foreach ($k in @(@('revivesN', '8'), @('enemyDamage', '250'))) {
        $at = @($lines | Where-Object { $_ -match "\[$T\] NETWATCH skeltest\.$($k[0]) value=$($k[1]) .* us=(\d+)" } | ForEach-Object { [int64]$Matches[1] }) | Select-Object -First 1
        if ($null -ne $hold -and $null -ne $at -and ($at - $hold) -le 1000000) { Write-Host ("ok:   B read {0}={1} {2:N0} us after core first held the actor (limit 1 s)" -f $k[0], $k[1], ($at - $hold)) }
        else { Write-Host "FAIL: B's read of $($k[0])=$($k[1]) (us=$at) is not within 1 s of core first holding the actor (us=$hold)"; $failed++ }
    }
}
if ($Scenario -in 'skeleton', 'net-host', 'net-client') {
    # Core story 84: after the watch began, one WORLD watch line per core NET world line, same order, role and map, each
    # from the frame of the load. (The line for the world already loaded at watch time is first=true.)
    $watching = -1
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match "\[$T\] WORLD watching\s*$") { $watching = $i; break } }
    $after = if ($watching -ge 0) { @($lines | Select-Object -Skip ($watching + 1)) } else { @() }
    $net = @($after | ForEach-Object { if ($_ -match "\[$N\] NET world (/\S+?)\.\S+ role=(\S+)") { "$($Matches[2]) $($Matches[1])" } })
    $loads = @($after | ForEach-Object { if ($_ -match "\[$T\] WORLD watch role=(\S+) map=(\S+) sameFrame=\S+ first=false") { "$($Matches[1]) $($Matches[2])" } })
    $late = @($after | Where-Object { $_ -match "\[$T\] WORLD watch .* sameFrame=false first=false" })
    if ($net.Count -gt 0 -and ($net -join '|') -ceq ($loads -join '|') -and $late.Count -eq 0) { Write-Host "ok:   one WORLD watch line per NET world line, in order, in the load's frame ($($net.Count))" }
    else { Write-Host "FAIL: WORLD watch lines ($($loads -join ' | '); $($late.Count) late) differ from NET world lines ($($net -join ' | '))"; $failed++ }
}
if ($Scenario -eq 'skeleton') {
    $all = @($lines | ForEach-Object { if ($_ -match "\[$T\] WORLD watch role=(\S+) map=(\S+) ") { "$($Matches[1]) $($Matches[2])" } })
    $want = 'standalone /Game/Maps/NewMainMenu', 'host /Game/Maps/SmallLoweIsland/SmallMap', 'standalone /Game/Maps/NewMainMenu', 'host /Game/Maps/SmallLoweIsland/SmallMap'
    $tail = @($all | Select-Object -Last 4)
    if (($tail -join '|') -ceq ($want -join '|')) { Write-Host 'ok:   the last four WORLD watch lines are menu, Tower Island, menu, Tower Island' }
    else { Write-Host "FAIL: the last four WORLD watch lines are $($tail -join ' | ')"; $failed++ }
}
if ($Scenario -eq 'menu') {
    # Story 21: no menu hook before a MainMenu_C exists. The test logs STARTUP while none is in the viewport, just before
    # it presses Enter; core's one hooks line must come after it.
    $startup = [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($l) $l -match "\[$T\] OK STARTUP before key: MainMenu_C in viewport=0 " })
    $hooks = [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($l) $l -match "\[$T\] ui menu hooks registered " })
    if ($startup -ge 0 -and $hooks -gt $startup) { Write-Host "ok:   core's menu hooks registered after the startup screen (line $($hooks + 1) > $($startup + 1))" }
    else { Write-Host "FAIL: core's menu hooks line ($($hooks + 1)) is not after the STARTUP line ($($startup + 1))"; $failed++ }
}
if ($Scenario -eq 'createserver') {
    # Core story 31 AC 3: the poll's cost in the match after Create (no create-server screen, the game host still
    # polled): the one-minute hud tick lines between "CSMATCH window 1" (logged after the first line in the match, which
    # can hold ticks from before it) and "CSMATCH end" lie wholly in the match. UI-1's targets: poll avg < 100 us,
    # steady max without a Lua GC step < 500 us; hard on the host, soft (warn) in the VM like the other timing checks.
    $from = [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($l) $l -match "\[$T\] CSMATCH window 1 " })
    $to = [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($l) $l -match "\[$T\] CSMATCH end " })
    $windows = 0
    if ($from -ge 0 -and $to -gt $from) {
        foreach ($l in $lines[$from..$to]) {
            if ($l -match "\[$T\] DEBUG hud tick n=(\d+) .*poll avg ([\d.]+) max (\d+), .*steady n=(\d+) avg ([\d.]+) max (\d+) us \(max (\d+) us without a Lua GC step; (\d+) tick\(s\) with one\), events n=(\d+)") {
                $windows++
                $ok = ([double]$Matches[2] -lt 100) -and ([int]$Matches[7] -lt 500)
                $tag = if ($ok) { 'ok:  ' } elseif ($Target -eq 'vm') { 'warn:' } else { 'FAIL:' }
                Write-Host ("{0} match window {1}: poll avg {2} max {3} us; steady n={4} avg {5} max {6} us, {7} us without a Lua GC step ({8} tick(s) with one); events n={9} (targets: poll avg < 100, steady max without GC < 500)" -f $tag, $windows, $Matches[2], $Matches[3], $Matches[4], $Matches[5], $Matches[6], $Matches[7], $Matches[8], $Matches[9])
                if (-not $ok) { if ($Target -eq 'vm') { $warned++ } else { $failed++ } }
            }
        }
    }
    if ($windows -lt 1) { Write-Host "FAIL: no whole hud tick window in the match (between CSMATCH window 1 and CSMATCH end)"; $failed++ }
}
if ($Scenario -eq 'scope-host') {
    # Distribution story 14: dormant at the title, then the travel to Tower Island, then CONNECT ok and onReady.
    $at = { param($rx) [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($l) $l -match $rx }) }
    $dormant = & $at "\[$Peer\] CONNECT dormant "
    $travel = & $at "\[$T\] TRAVEL match1 OpenLevel "
    $okLine = & $at "\[$Peer\] CONNECT ok "
    $ready = & $at "\[$Peer\] PEERSCOPE ready 1 "
    if ($dormant -ge 0 -and $travel -gt $dormant -and $okLine -gt $travel -and $ready -gt $okLine) {
        Write-Host "ok:   order: CONNECT dormant (line $($dormant + 1)) < TRAVEL (line $($travel + 1)) < CONNECT ok (line $($okLine + 1)) < onReady (line $($ready + 1))"
    } else {
        Write-Host "FAIL: order: CONNECT dormant (line $($dormant + 1)), TRAVEL (line $($travel + 1)), CONNECT ok (line $($okLine + 1)), onReady (line $($ready + 1)) are not in that order"; $failed++
    }
}
if ($Scenario -eq 'soak') {
    # Story 7 AC 7: the one-minute windows that lie wholly in the idle match (the first one after "SOAK idle" may
    # still hold the touchdown's HUD events, so only windows with no event tick count).
    $idle = [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($l) $l -match "\[$T\] SOAK idle " })
    $windows = 0
    if ($idle -ge 0) {
        foreach ($l in $lines[$idle..($lines.Count - 1)]) {
            if ($l -match "\[$T\] DEBUG hud tick n=(\d+) .*poll avg ([\d.]+) max (\d+), .*steady n=(\d+) avg ([\d.]+) max (\d+) us \(max (\d+) us without a Lua GC step; (\d+) tick\(s\) with one\), events n=(\d+)") {
                if ([int]$Matches[9] -gt 0) { continue }
                $windows++
                $ok = ([double]$Matches[2] -lt 100) -and ([int]$Matches[7] -lt 500)
                Write-Host ("{0} window {1}: steady n={2} avg {3} max {4} us, {5} us without a Lua GC step ({6} tick(s) with one); poll avg {7} max {8} us (targets: poll avg < 100, max without GC < 500)" -f $(if ($ok) { 'ok:  ' } else { 'FAIL:' }), $windows, $Matches[4], $Matches[5], $Matches[6], $Matches[7], $Matches[8], $Matches[2], $Matches[3])
                if (-not $ok) { $failed++ }
            }
        }
    }
    if ($windows -lt 8) { Write-Host "FAIL: only $windows event-free one-minute window(s) in the idle match (expected at least 8)"; $failed++ }
}
if ($failed) { Write-Host "$failed check(s) failed."; exit 1 }
Write-Host ("All checks passed{0}." -f $(if ($warned) { " ($warned soft check(s) not met)" } else { '' }))
