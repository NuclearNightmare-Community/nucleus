<#
.SYNOPSIS
  Core's two-player scenarios for tools/vm/pair.ps1 (the workspace's pair tooling): core.net (core story 22, Net-1),
  the host's replicated values reaching a modded client, and an unmodded client left alone; player presence (core
  story 23, Net-2): a modded client reported, forged reports changing nothing, leaving clearing it, and an unmodded
  client unaffected by its per-player actor.
.DESCRIPTION
  A -ScenarioFile for pair.ps1: dot-sourced by it after its own pair-scenarios.ps1, in the same shape (Summary,
  Prereq, VMSetup, VMRestore, BeforeJoin, AfterJoin, PlaySec, LobbyMinutes, Check, HostModPaths), and adds net and
  net-vanilla to its $PairScenarios (the last lines of this file).
    HostModPaths  core's package (build/package: Mods\<Core> and LogicMods\<Core>.pak) and the test dependent staged
                  with its role, installed into the HOST copy for this run only (core first in mods.txt), removed after.
  Roles (the test dependent's scenario.txt; test/SkelTest/Scripts/net.lua):
    host (A, both scenarios): core + <Core>SkelTest "net-host": publishes skeltest.revivesN = 8 and
               skeltest.enemyDamage = 250 when its host world starts (before B can join), the namespaced fixture key
               through the channel op, and skeltest.enemyDamage = 260 5 s after the game state's PlayerArray first holds
               2 players; logs GetServerWorldTimeSeconds() at each publish.
    net:         B (VM) = core + <Core>SkelTest "net-client": watches both keys, logs the same clock at each watch call,
               reads out of bounds, tries to publish, counts <Core>Net, reads again after the match started.
    net-vanilla: B (VM) = Restore-VMBaseline (UE4SS off, no paks): must stay in the session through PlaySec.
    presence:    host = core + <Core>SkelTest "presence-host"; B (VM) = core + <Core>SkelTest "presence-client" (the
               join, the forge sequence on B's own <Core>Presence, then B leaves with OpenLevel; LeaveAllowed lets the
               run end with one player once the host logged "PRESENCE forge-done").
    presence-vanilla: host = core + <Core>SkelTest "presence-vanilla-host"; B (VM) = Restore-VMBaseline: must stay in
               the session; the host spawns one <Core>Presence owned by B's controller and B never gets a record.
    Lobby sync story 1 (the host's mod list): in both presence scenarios the host first registers skeltest-both 1.0.0
               (both) and skeltest-hp 1.0.0 (host-plus) through the channel, so its <Core>Net carries a HostMods; in
               presence B logs core.net.hostMods() within 5 s of becoming a client (check.ps1 presence-client: A's two
               entries, source host, A's core version). The lobby runs on the match map, so the match starts with no
               map change (docs/networking.md); a client map change is covered by the unit tests only.
    Catalogs-by-url story 6 (lobby sync across catalogs): presence also installs the fixture mod <Core>SkelCat
               (id nuclearnightmare-community.skeltest-cat) on the host with a NucleusData\sources.json record naming
               it as installed from a fake catalog A1B2C3D4E5F60718; the host lists it with a "#A1B2C3D4E5F60718" tag
               (HOSTCAT lines), and B, which never added that catalog, logs LOBBYCAT lines from core.net.hostMods() and
               core.catalog.lobbyLookup: the two skeltest entries source=official, the fixture source=untrusted with the
               key as text and syncable=false, and that its catalog list is unchanged (check.ps1 presence-host / -client).
    (test/SkelTest/Scripts/presence.lua)
  Friends-only lobbies only (AGENTS.md "Networking"): pair.ps1's PairDriver creates them and stops the run if the
  flags ever say otherwise. Nothing is sent to anyone but the two test accounts.
  Judging: net -> check.ps1 -Scenario net-host on the host log, -Scenario net-client -Target vm on the VM log, and the
  latency (B's server clock at the 260 watch at most 1.0 s after the host's at the publish); net-vanilla -> pair.ps1's
  own outcome (B at every player-count sample) and check.ps1 -Scenario net-vanilla-host on the host log.
  presence -> check.ps1 -Scenario presence-host / presence-client, the join time (the host's joined event for B at most
  20.0 s of server time after core first saw B's controller) and the leave time (the host's left event at most 20.0 s
  after B's server clock at its OpenLevel); presence-vanilla -> pair.ps1's outcome and check.ps1 presence-vanilla-host.
.EXAMPLE
  # from the workspace's main checkout (core built: mods/Nucleus/build.ps1; dumps\vm.lock held; no game running):
  ./tools/vm/pair.ps1 -Scenario net -ScenarioFile mods/Nucleus/test/pair/nucleus-scenarios.ps1
  ./tools/vm/pair.ps1 -Scenario net-vanilla -ScenarioFile mods/Nucleus/test/pair/nucleus-scenarios.ps1
  ./tools/vm/pair.ps1 -Scenario presence -ScenarioFile mods/Nucleus/test/pair/nucleus-scenarios.ps1
  ./tools/vm/pair.ps1 -Scenario presence-vanilla -ScenarioFile mods/Nucleus/test/pair/nucleus-scenarios.ps1
  # after an aborted run: both games closed, host and VM copies put back
  ./tools/vm/pair.ps1 -Stop -Scenario net -ScenarioFile mods/Nucleus/test/pair/nucleus-scenarios.ps1
#>

$script:NucleusRepo = Split-Path (Split-Path $PSScriptRoot)
$script:NucleusName = (Get-Content (Join-Path $NucleusRepo 'mod.json') -Raw | ConvertFrom-Json).name
$script:NucleusPairPackage = Join-Path $NucleusRepo 'build\package'

# Where Get-NucleusNetStage stages a role (no checks, no side effects).
function Get-NucleusNetStagePath([Parameter(Mandatory)] [ValidateSet('net-host', 'net-client', 'presence-host', 'presence-client', 'presence-vanilla-host', 'mapjoin-host', 'mapjoin-client', 'mapjoin-client-old', 'mapjoin-client-missing', 'mapjoin-client-outdated')] [string] $Role) {
    Join-Path (Join-Path ([IO.Path]::GetTempPath()) "nn-nucleus-stage-$Role") "${NucleusName}SkelTest"
}

# For VMRestore and -Stop: placeholders named like core, its pak and the test dependent (vm-deploy -Remove uses only
# the names), so cleanup works without build/package and without staging anything.
function Get-NucleusNetRemovePaths {
    $r = Join-Path ([IO.Path]::GetTempPath()) 'nn-nucleus-remove'
    New-Item -ItemType Directory -Force (Join-Path $r $NucleusName), (Join-Path $r "${NucleusName}SkelTest") | Out-Null
    $pak = Join-Path $r "$NucleusName.pak"
    if (-not (Test-Path $pak)) { Set-Content $pak '' -NoNewline }
    @((Join-Path $r "${NucleusName}SkelTest"), (Join-Path $r $NucleusName), $pak)
}

# The test dependent staged with its role: a copy of test/SkelTest named <Core>SkelTest (it takes core's name from its
# folder) with scenario.txt, exactly what deploy.ps1 -Test -Scenario <role> installs. Returns the folder.
function Get-NucleusNetStage([Parameter(Mandatory)] [ValidateSet('net-host', 'net-client', 'presence-host', 'presence-client', 'presence-vanilla-host', 'mapjoin-host', 'mapjoin-client', 'mapjoin-client-old', 'mapjoin-client-missing', 'mapjoin-client-outdated')] [string] $Role, [int] $Stay = 0) {
    if (-not (Test-Path (Join-Path $NucleusPairPackage "Mods\$NucleusName\mod.json"))) { throw "No $NucleusName package at $NucleusPairPackage; build it with build.ps1 (not while a game runs)." }
    if (-not (Test-Path (Join-Path $NucleusPairPackage "LogicMods\$NucleusName.pak"))) { throw "No $NucleusName.pak in $NucleusPairPackage\LogicMods; rebuild." }
    $dest = Get-NucleusNetStagePath -Role $Role
    $stage = Split-Path $dest
    Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force $stage | Out-Null
    Copy-Item (Join-Path $NucleusRepo 'test\SkelTest') $dest -Recurse
    Remove-Item (Join-Path $dest 'Scripts\request.txt'), (Join-Path $dest 'Scripts\done.txt'), (Join-Path $dest 'settings.json') -ErrorAction SilentlyContinue
    Set-Content (Join-Path $dest 'Scripts\scenario.txt') $Role -NoNewline
    # mapjoin.lua: how long the host stays in the level (the matching client 10 s less); the maptitle scenario needs the whole lobby
    if ($Stay -gt 0) { Set-Content (Join-Path $dest 'Scripts\stay.txt') $Stay -NoNewline }
    $dest
}

# Catalogs-by-url story 6 (lobby sync across catalogs): the fixture mod the host lists with a catalog tag, and the record that
# says it was installed from a catalog B has not added. Ids and key must equal presence.lua's CATID and CATKEY.
$script:NucleusCatId = 'nuclearnightmare-community.skeltest-cat'
$script:NucleusCatKey = 'A1B2C3D4E5F60718'   # a fake key id: no catalog has it, nothing is ever fetched from it
function Get-NucleusCatDataPath {
    # Called from pair.ps1's scope ($win64: the host copy's Win64 folder); core's data folder is ue4ss\NucleusData.
    if (-not $win64) { throw 'Get-NucleusCatDataPath: no $win64 (the host copy); call it from pair.ps1.' }
    Join-Path $win64 'ue4ss\NucleusData\sources.json'
}
# A UE4SS mod folder <Core>SkelCat (mod.json id = NucleusCatId, version 1.0.0, nothing to run), staged in the temp folder, and
# the host's NucleusData\sources.json naming it as installed from NucleusCatKey, written before the host game starts (core
# reads it when the host first lists the mod). An existing record that is not ours is never overwritten.
function Get-NucleusCatStageRoot { Join-Path ([IO.Path]::GetTempPath()) 'nn-nucleus-stage-catfix' }
function Get-NucleusCatFixStage {
    $dest = Join-Path (Get-NucleusCatStageRoot) "${NucleusName}SkelCat"
    Remove-Item (Get-NucleusCatStageRoot) -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force (Join-Path $dest 'Scripts') | Out-Null
    Set-Content (Join-Path $dest 'Scripts\main.lua') '-- catalogs-by-url story 6 fixture: nothing to run; its mod.json is what core.catalog.installed() reads' -NoNewline
    $mod = [ordered]@{ id = $NucleusCatId; name = "${NucleusName}SkelCat"; version = '1.0.0'; scope = 'both' }
    Set-Content (Join-Path $dest 'mod.json') ($mod | ConvertTo-Json) -NoNewline
    $rec = Get-NucleusCatDataPath
    if ((Test-Path $rec) -and -not (Select-String -Path $rec -SimpleMatch $NucleusCatKey -Quiet)) { throw "$rec exists and is not this fixture's record; not overwriting it." }
    New-Item -ItemType Directory -Force (Split-Path $rec) | Out-Null
    $r = [ordered]@{ schema = 1; mods = @([ordered]@{ id = $NucleusCatId; version = '1.0.0'; catalog = $NucleusCatKey }) }
    Set-Content $rec ($r | ConvertTo-Json -Depth 4) -NoNewline
    $dest
}
# Removes what the scenario created: the staged fixture folder (the one Get-NucleusCatFixStage made, named nn-nucleus-stage-catfix)
# and the record (only a file that is the fixture's own), and the data folder when that leaves it empty.
function Remove-NucleusCatRecord {
    $root = Get-NucleusCatStageRoot
    if ((Split-Path $root -Leaf) -eq 'nn-nucleus-stage-catfix' -and (Test-Path $root)) { Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue }
    $rec = Get-NucleusCatDataPath
    if ((Test-Path $rec) -and (Select-String -Path $rec -SimpleMatch $NucleusCatKey -Quiet)) {
        Remove-Item $rec -Force
        $d = Split-Path $rec
        if (-not (Get-ChildItem $d -Force)) { Remove-Item $d -Force }
    }
}

# check.ps1 on one machine's log.
function Get-NucleusNetCheck([string] $Log, [string] $Scenario, [ValidateSet('host', 'vm')] [string] $Target = 'host') {
    if (-not ($Log -and (Test-Path $Log))) { return [ordered]@{ Scenario = $Scenario; Verdict = 'FAIL'; Note = "no log ($Log)" } }
    $out = & pwsh -NoProfile -NonInteractive -File (Join-Path $NucleusRepo 'check.ps1') -Log $Log -Scenario $Scenario -Target $Target 2>&1 | Out-String
    [ordered]@{ Scenario = $Scenario; Verdict = $(if ($LASTEXITCODE -eq 0) { 'PASS' } else { 'FAIL' }); Failures = @($out -split "`r?`n" | Where-Object { $_ -match '^FAIL' }) }
}

# AC 2: B's GetServerWorldTimeSeconds() when its watch saw enemyDamage = 260, against the host's at the publish.
function Get-NucleusNetLatency([string] $HostLog, [string] $VMLog) {
    $T = [regex]::Escape("${NucleusName}SkelTest")
    $h = Select-String -Path $HostLog -Pattern "\[$T\] NETPUB skeltest\.enemyDamage=260 ok=true .* server=([\d.]+) " -ErrorAction SilentlyContinue | Select-Object -First 1
    $c = Select-String -Path $VMLog -Pattern "\[$T\] NETWATCH skeltest\.enemyDamage value=260 .* server=([\d.]+) " -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $h -or -not $c) { return [ordered]@{ Verdict = 'FAIL'; Note = "missing: host NETPUB 260 $([bool]$h), client NETWATCH 260 $([bool]$c)" } }
    $hs = [double]::Parse($h.Matches[0].Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture)
    $cs = [double]::Parse($c.Matches[0].Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture)
    $d = $cs - $hs
    [ordered]@{ Verdict = $(if ($d -le 1.0) { 'PASS' } else { 'FAIL' }); HostServerSec = $hs; ClientServerSec = $cs; DeltaSec = [math]::Round($d, 3); Limit = 1.0 }
}

# Story 23 AC (join): the host's PRESENCEEV joined for B (skeltest) against core's first 'saw controller' line, both
# on the host's GetServerWorldTimeSeconds(); at most 20.0 s (user 2026-11-14: the VM's map-load stall alone is 5-6 s), logged as DeltaSec.
function Get-NucleusPresenceJoin([string] $HostLog) {
    $N = [regex]::Escape($NucleusName); $T = [regex]::Escape("${NucleusName}SkelTest")
    $s = Select-String -Path $HostLog -Pattern "\[$N\] PRESENCE saw controller \S+ \(player \S+\) server=([\d.]+) " -ErrorAction SilentlyContinue | Select-Object -First 1
    $j = Select-String -Path $HostLog -Pattern "\[$T\] PRESENCEEV joined pid=-?\d+ mod=skeltest version=0\.1\.0 previous=nil local=false server=([\d.]+)" -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $s -or -not $j) { return [ordered]@{ Verdict = 'FAIL'; Note = "missing: saw controller $([bool]$s), joined $([bool]$j)" } }
    $a = [double]::Parse($s.Matches[0].Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture)
    $b = [double]::Parse($j.Matches[0].Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture)
    $d = $b - $a
    [ordered]@{ Verdict = $(if ($d -ge 0 -and $d -le 20.0) { 'PASS' } else { 'FAIL' }); SawControllerSec = $a; JoinedSec = $b; DeltaSec = [math]::Round($d, 3); Limit = 20.0 }
}

# Story 23 AC (leave): the host's PRESENCEEV left for B's skeltest 7.7.7 (B's real leave, after forge step 4; step 3's
# left of skeltest 0.1.0 doesn't count) against B's server clock as it called OpenLevel; at most 20.0 s (the host's connection close after OpenLevel took 6-11 s), and never earlier
# than B's leaving line.
function Get-NucleusPresenceLeave([string] $HostLog, [string] $VMLog) {
    $T = [regex]::Escape("${NucleusName}SkelTest")
    $c = Select-String -Path $VMLog -Pattern "\[$T\] PRESENCECL leaving server=([\d.]+)" -ErrorAction SilentlyContinue | Select-Object -First 1
    $h = Select-String -Path $HostLog -Pattern "\[$T\] PRESENCEEV left pid=-?\d+ mod=skeltest version=nil previous=7\.7\.7 local=false server=([\d.]+)" -ErrorAction SilentlyContinue | Select-Object -Last 1
    if (-not $c -or -not $h) { return [ordered]@{ Verdict = 'FAIL'; Note = "missing: client leaving $([bool]$c), host left $([bool]$h)" } }
    $cs = [double]::Parse($c.Matches[0].Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture)
    $hs = [double]::Parse($h.Matches[0].Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture)
    $d = $hs - $cs
    [ordered]@{ Verdict = $(if ($d -ge 0 -and $d -le 20.0) { 'PASS' } else { 'FAIL' }); ClientLeavingSec = $cs; HostLeftSec = $hs; DeltaSec = [math]::Round($d, 3); Limit = 20.0 }
}

function Get-NucleusNetNotJoined {
    if ($result -and -not $result.Joined) {
        [ordered]@{ Verdict = 'FAIL'; Note = "not judged: B never joined (pair outcome: $($result.Outcome))" }
    }
}

$script:NucleusNetPrereq = {
    # The host copy must not have core or its test dependent of its own (pair.ps1 installs them for the run).
    $own = @($NucleusName, "${NucleusName}SkelTest", "${NucleusName}SkelPeer", "${NucleusName}SkelNative" | Where-Object { Test-Path (Join-Path $modsDir $_) }) +
        @("$NucleusName.pak" | Where-Object { Test-Path (Join-Path $inst "NuclearNightmare\Content\Paks\LogicMods\$_") })
    if ($own.Count) { throw "The net scenarios need a host copy without $NucleusName; found $($own -join ', ') in $inst. Remove them first (deploy.ps1 -Remove)." }
}

$script:NucleusPairScenarios = @{
    'net' = @{
        Summary = "Core story 22: A (host) = $NucleusName + SkelTest net-host publishes revivesN=8 and enemyDamage=250 before B joins and enemyDamage=260 5 s after 2 players; B (VM) = $NucleusName + SkelTest net-client reads both within 1 s of holding the actor, sees 260 within 1.0 s of server time, reads 0..200 as out-of-bounds, can't publish, never spawns the actor"
        Prereq = $NucleusNetPrereq
        HostModPaths = { @($NucleusPairPackage, (Get-NucleusNetStage -Role 'net-host')) }
        VMSetup = {
            $client = Get-NucleusNetStage -Role 'net-client'
            Restore-VMBaseline
            Invoke-VMDeploy -UE4SS On
            # Core first in mods.txt, then the test dependent (vm-deploy adds each above Keybinds in turn).
            & (Join-Path $Workspace 'tools/vm/vm-deploy.ps1') -Path $NucleusPairPackage -First
            Invoke-VMDeploy -Path $client
        }
        VMRestore = {
            Invoke-VMDeploy -Remove -Path (Get-NucleusNetRemovePaths)
            Restore-VMBaseline
        }
        AfterJoin = {
            Wait-HostLine "\[$([regex]::Escape("${NucleusName}SkelTest"))\] NETPUB skeltest\.enemyDamage=260 " 120 | Out-Null
            $script:LastAction = @{ Name = 'host published 260'; Time = Get-Date }
            Save-ShotAt -Seconds 3 -Name 'net-260' -Expect 'B in the lobby as normal; no error dialog'
        }
        PlaySec = 60; LobbyMinutes = 1
        Check = {
            $nj = Get-NucleusNetNotJoined; if ($nj) { return $nj }
            $hostLog = Join-Path $outDir "$Label.host.UE4SS.log"
            $r = [ordered]@{
                Host = (Get-NucleusNetCheck $hostLog 'net-host')
                Client = (Get-NucleusNetCheck $vmLogPath 'net-client' -Target vm)
                Latency = (Get-NucleusNetLatency $hostLog $vmLogPath)
                Session = $result.Outcome
            }
            $r.Verdict = if ($r.Host.Verdict -eq 'PASS' -and $r.Client.Verdict -eq 'PASS' -and $r.Latency.Verdict -eq 'PASS' -and $result.Outcome -eq 'PASS') { 'PASS' } else { 'FAIL' }
            $r
        }
    }
    'net-vanilla' = @{
        Summary = "Core story 22: A (host) = $NucleusName + SkelTest net-host (spawns ${NucleusName}Net, publishes as in net); B (VM) vanilla (UE4SS off, no paks) stays in the session at every sample through PlaySec"
        Prereq = $NucleusNetPrereq
        HostModPaths = { @($NucleusPairPackage, (Get-NucleusNetStage -Role 'net-host')) }
        VMSetup = { Restore-VMBaseline }
        VMRestore = { Restore-VMBaseline }
        AfterJoin = {
            Wait-HostLine "\[$([regex]::Escape("${NucleusName}SkelTest"))\] NETPUB skeltest\.enemyDamage=260 " 120 | Out-Null
            $script:LastAction = @{ Name = 'host published 260'; Time = Get-Date }
            Save-ShotAt -Seconds 3 -Name 'vanilla-260' -Expect 'B (vanilla) in the lobby as normal; no error dialog, no disconnect message'
        }
        PlaySec = 60; LobbyMinutes = 1
        Check = {
            $nj = Get-NucleusNetNotJoined; if ($nj) { return $nj }
            $r = [ordered]@{
                Host = (Get-NucleusNetCheck (Join-Path $outDir "$Label.host.UE4SS.log") 'net-vanilla-host')
                Session = $result.Outcome
                PlayersDuringPlay = ($result.PlayersDuringPlay -join ',')
            }
            $r.Verdict = if ($r.Host.Verdict -eq 'PASS' -and $result.Outcome -eq 'PASS') { 'PASS' } else { 'FAIL' }
            $r
        }
    }
}

# Core story 23: player presence.
$script:NucleusPairScenarios['presence'] = @{
    Summary = "Core story 23: A (host) = $NucleusName + SkelTest presence-host; B (VM) = $NucleusName + SkelTest presence-client: B reported with skeltest=0.1.0 within 2 s of its controller, the forge sequence (33 pairs, 9000 characters, bad pairs, a 50-report flood) changes nothing else and logs once, compatible true then false, B leaves (OpenLevel) and its record and actor go. Lobby sync story 1: B reads A's two test entries (both, host-plus) from core.net.hostMods() with source host within 5 s"
    Prereq = $NucleusNetPrereq
    HostModPaths = { @($NucleusPairPackage, (Get-NucleusNetStage -Role 'presence-host'), (Get-NucleusCatFixStage)) }
    VMSetup = {
        $client = Get-NucleusNetStage -Role 'presence-client'
        Restore-VMBaseline
        Invoke-VMDeploy -UE4SS On
        & (Join-Path $Workspace 'tools/vm/vm-deploy.ps1') -Path $NucleusPairPackage -First
        Invoke-VMDeploy -Path $client
    }
    VMRestore = {
        Invoke-VMDeploy -Remove -Path (Get-NucleusNetRemovePaths)
        Restore-VMBaseline
    }
    AfterJoin = {
        $T = [regex]::Escape("${NucleusName}SkelTest")
        Wait-HostLine "\[$T\] PRESENCE forge-done " 120 | Out-Null
        $script:LastAction = @{ Name = 'forge done'; Time = Get-Date }
        Save-ShotAt -Seconds 2 -Name 'presence-forged' -Expect 'B in the lobby as normal; no error dialog'
        Wait-HostLine "\[$T\] END result=" 60 | Out-Null
    }
    # B leaves on purpose 10 s after the last forge step: from the host's forge-done line on, one player is fine.
    LeaveAllowed = { [bool](Find-HostLine "\[$([regex]::Escape("${NucleusName}SkelTest"))\] PRESENCE forge-done") }
    PlaySec = 30; LobbyMinutes = 1
    Check = {
        # catalogs-by-url story 6: the fixture's sources.json and staged folder go away however this returns (an early
        # return when B never joined, or an error); a run aborted before Check leaves them for the next run to reuse.
        try {
            $nj = Get-NucleusNetNotJoined; if ($nj) { return $nj }
            $hostLog = Join-Path $outDir "$Label.host.UE4SS.log"
            $r = [ordered]@{
                Host = (Get-NucleusNetCheck $hostLog 'presence-host')
                Client = (Get-NucleusNetCheck $vmLogPath 'presence-client' -Target vm)
                Join = (Get-NucleusPresenceJoin $hostLog)
                Leave = (Get-NucleusPresenceLeave $hostLog $vmLogPath)
                Session = $result.Outcome
            }
            $r.Verdict = if ($r.Host.Verdict -eq 'PASS' -and $r.Client.Verdict -eq 'PASS' -and $r.Join.Verdict -eq 'PASS' -and $r.Leave.Verdict -eq 'PASS' -and $result.Outcome -eq 'PASS') { 'PASS' } else { 'FAIL' }
            $r
        }
        finally { Remove-NucleusCatRecord }
    }
}
$script:NucleusPairScenarios['presence-vanilla'] = @{
    Summary = "Core story 23: A (host) = $NucleusName + SkelTest presence-vanilla-host (spawns one ${NucleusName}Presence owned by B's controller; lobby sync story 1: its ${NucleusName}Net carries a HostMods with two entries); B (VM) vanilla (UE4SS off, no paks) stays in the session at every sample through PlaySec and never gets a record"
    Prereq = $NucleusNetPrereq
    HostModPaths = { @($NucleusPairPackage, (Get-NucleusNetStage -Role 'presence-vanilla-host')) }
    VMSetup = { Restore-VMBaseline }
    VMRestore = { Restore-VMBaseline }
    AfterJoin = {
        Wait-HostLine "\[$([regex]::Escape("${NucleusName}SkelTest"))\] END result=" 120 | Out-Null
        $script:LastAction = @{ Name = 'presence-vanilla-host done'; Time = Get-Date }
        Save-ShotAt -Seconds 2 -Name 'presence-vanilla' -Expect 'B (vanilla) in the lobby as normal; no error dialog, no disconnect message'
    }
    PlaySec = 60; LobbyMinutes = 1
    Check = {
        $nj = Get-NucleusNetNotJoined; if ($nj) { return $nj }
        $r = [ordered]@{
            Host = (Get-NucleusNetCheck (Join-Path $outDir "$Label.host.UE4SS.log") 'presence-vanilla-host')
            Session = $result.Outcome
            PlayersDuringPlay = ($result.PlayersDuringPlay -join ',')
        }
        $r.Verdict = if ($r.Host.Verdict -eq 'PASS' -and $result.Outcome -eq 'PASS') { 'PASS' } else { 'FAIL' }
        $r
    }
}


# Map mods v1 story 3 (core 0.55.0): the join check for map-mod lobbies. The fixture map mod DemoMap (test/SkelTest/fixture
# at the version asked for, with a placeholder Scripts\main.lua so pair.ps1 takes the folder as a mod; the map kit's
# DemoMap_P.pak, never copied into the repo) goes onto the host (1.0.0) and, per scenario, onto B. The host's test
# dependent rewrites the map of the game's own OpenHostedMap travel to the fixture's level (there is no Create World
# screen in a pair run); B joins by lobby id.
function Get-NucleusMapPak {
    $kits = @()
    if ($env:NN_MAP_KIT) { $kits += $env:NN_MAP_KIT }
    $cfg = Join-Path $Workspace 'map-kit.json'
    if (Test-Path -LiteralPath $cfg) { try { $k = (Get-Content -LiteralPath $cfg -Raw | ConvertFrom-Json).kit; if ($k) { $kits += [string]$k } } catch { } }
    $kits += 'C:\nn-maps\kit'
    $pak = $kits | ForEach-Object { Join-Path $_ 'build\paks\DemoMap_P.pak' } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $pak) { throw 'the mapjoin scenarios need the map kit''s build\paks\DemoMap_P.pak (set NN_MAP_KIT, or map-kit.json, or C:\nn-maps\kit)' }
    $pak
}
# Map service story 29 (mapjoin-outdated): B's DemoMap cooked on the marker classes before 0.56.0 (a local copy, never in a repo).
function Get-NucleusOldMapPak {
    $paks = @()
    if ($env:NN_OLD_MAP_PAK) { $paks += $env:NN_OLD_MAP_PAK }
    foreach ($w in $Workspace, $MainCheckout) { if ($w) { $paks += Join-Path $w 'dumps\map-old\DemoMap_P.pak' } }
    $pak = $paks | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $pak) { throw 'mapjoin-outdated needs a DemoMap_P.pak cooked on the markers before 0.56.0 at dumps\map-old\DemoMap_P.pak (or NN_OLD_MAP_PAK)' }
    $pak
}
# -Old: the fixture's mod.json needs ^0.54.0 instead (an older map mod).
function Get-NucleusMapStage([Parameter(Mandatory)] [ValidatePattern('^\d+\.\d+\.\d+$')] [string] $Version, [switch] $Old) {
    $dest = Join-Path (Join-Path ([IO.Path]::GetTempPath()) "nn-nucleus-stage-map-$Version") 'DemoMap'
    Remove-Item (Split-Path $dest) -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force (Join-Path $dest 'Scripts') | Out-Null
    $json = Get-Content (Join-Path $NucleusRepo 'test\SkelTest\fixture\DemoMap.mod.json') -Raw
    # the first "version" only: the mod's own; dependsOn's (the Nucleus need) stays
    $new = ([regex]'"version"\s*:\s*"[^"]*"').Replace($json, "`"version`": `"$Version`"", 1)
    if ($new -eq $json -and $Version -ne '0.0.1') { throw 'the fixture mod.json has no version to set' }
    if ($Old) {
        $older = $new.Replace('"version": ">=0.56.0"', '"version": "^0.54.0"')
        if ($older -ceq $new) { throw 'the fixture mod.json has no need >=0.56.0 to make old' }
        $new = $older
    }
    Set-Content (Join-Path $dest 'mod.json') $new -NoNewline
    Set-Content (Join-Path $dest 'Scripts\main.lua') '-- placeholder: a map mod has no Lua; this file only lets pair.ps1 treat the folder as a mod' -NoNewline
    $dest
}
function Get-NucleusMapRemovePaths {
    $r = Join-Path ([IO.Path]::GetTempPath()) 'nn-nucleus-remove-map'
    New-Item -ItemType Directory -Force (Join-Path $r 'DemoMap') | Out-Null
    $pak = Join-Path $r 'DemoMap_P.pak'
    if (-not (Test-Path $pak)) { Set-Content $pak '' -NoNewline }
    @((Join-Path $r 'DemoMap'), $pak)
}
function Get-NucleusMapJoinPlayers {
    # the matching client must stay: every sample at 2 players
    $s = @($result.PlayersDuringPlay)
    [ordered]@{ Verdict = $(if ($result.Joined -and $s.Count -gt 0 -and -not ($s | Where-Object { $_ -lt 2 })) { 'PASS' } else { 'FAIL' }); Samples = ($s -join ',') }
}
# B returns to NewMainMenu with the game's "press any key" screen up (a client that joined by lobby id never passed it), and
# core's message needs the title menu behind it: a background job watches B's log and presses Enter once, when the
# menu world has loaded a second time. Only the scenarios whose B ends on the menu use it.
# -Outdated (mapjoin-client-outdated): that client's refused level load leaves it on the press-any-key screen, where one posted
# Enter did nothing, so the job clicks in the game window (which also brings it to the front), and presses Enter only if that
# didn't do it, until core's stopped-load message is logged; then it sends nothing more (the message is a modal confirm over
# the game's own CONNECTION NOTICE, and a key would answer it) and takes the <Label>-message screenshot (B never joins, so
# AfterJoin doesn't run). Each step goes to <Label>-keyjob.keys.log next to the VM log. Points are for the VM's game window.
function Start-NucleusMenuKeyJob([switch] $ClickNotice, [switch] $Outdated) {
    $ws = $Workspace
    $label = "$Label-keyjob"
    $script:NucleusKeyJob = Start-Job -ScriptBlock {
        $ws = $using:ws
        $label = $using:label
        # Strings, so both are always true: what the argument list this replaces passed ([bool]$x is text in argument mode).
        $click = "[bool]$using:ClickNotice"
        $outdated = "[bool]$using:Outdated"
        $runLabel = $using:Label # this function's $label (names ignore case)
        $core = $using:NucleusName
        $deadline = (Get-Date).AddMinutes(8)
        while ((Get-Date) -lt $deadline) {
            Start-Sleep 4
            try { & (Join-Path $ws 'tools\vm\vm-log.ps1') -Label $label *> $null } catch { continue }
            $path = Get-ChildItem -Path (Join-Path $env:NN_MAIN_CHECKOUT 'dumps') -Recurse -Filter "$label.UE4SS.log" -ErrorAction SilentlyContinue | Select-Object -First 1
            if (-not $path) { continue }
            $n = @(Select-String -Path $path.FullName -Pattern 'MAPJOIN world \d+ /Game/Maps/NewMainMenu').Count
            if ($n -ge 2 -and $outdated) {
                $keys = Join-Path $path.DirectoryName "$label.keys.log"
                function Note([string] $t) { Add-Content -LiteralPath $keys "$(Get-Date -Format 'HH:mm:ss') $t" }
                function Send([string] $script, [hashtable] $a) {
                    try { Note "$(& (Join-Path $ws "tools\vm\$script") @a 6>&1 | Out-String)".Trim() } catch { Note "$script failed: $_" }
                }
                $shown = "\[$([regex]::Escape($core))\] JOIN message shown: .* \(its level was not loaded\)"
                Note "second menu load seen ($n)"
                function Test-Shown {
                    try { & (Join-Path $ws 'tools\vm\vm-log.ps1') -Label $label *> $null } catch { Note "vm-log failed: $_" }
                    Select-String -Path $path.FullName -Pattern $shown -Quiet
                }
                for ($i = 1; $i -le 8; $i++) {
                    Start-Sleep 8
                    $up = Test-Shown
                    if (-not $up) {
                        Note "try ${i}: not shown yet; click the window's centre"
                        Send 'vm-click.ps1' @{ X = 642; Y = 383 }
                        # the click alone can open the title menu, and Enter would then answer the message's button
                        Start-Sleep 5
                        $up = Test-Shown
                        if (-not $up) { Note "try ${i}: still not shown; Enter"; Send 'vm-key.ps1' @{ Key = 'ENTER'; Foreground = $true } }
                    }
                    if ($up) {
                        Note "try ${i}: the message is logged as shown; nothing more is sent"
                        Start-Sleep 3
                        Send 'vm-screenshot.ps1' @{ Label = "$runLabel-message" }
                        return 'message shown'
                    }
                }
                Note 'gave up: the message was never logged'
                Send 'vm-screenshot.ps1' @{ Label = "$runLabel-gaveup" }
                return 'message not shown'
            }
            if ($n -ge 2) { Start-Sleep 6; & (Join-Path $ws 'tools\vm\vm-key.ps1') -Key ENTER; if ($click) { Start-Sleep 12; & (Join-Path $ws 'tools\vm\vm-click.ps1') -X 1152 -Y 585; 1..3 | ForEach-Object { Start-Sleep 8; & (Join-Path $ws 'tools\vm\vm-key.ps1') -Key ENTER } }; return "enter sent" }
        }
        'no second menu load seen'
    }
}
function Stop-NucleusMenuKeyJob {
    if ($script:NucleusKeyJob) { Stop-Job $script:NucleusKeyJob -ErrorAction SilentlyContinue; Remove-Job $script:NucleusKeyJob -Force -ErrorAction SilentlyContinue; $script:NucleusKeyJob = $null }
}
function New-NucleusMapJoinScenario([string] $Summary, [string] $ClientRole, [string] $ClientMapVersion, [int] $Stay = 0) {
    # $Stay > 0 (the maptitle scenario): how long the host stays in the level, and PlaySec / LobbyMinutes to match, with the arrival screens' name checked in both logs
    # $ClientMapVersion: the version of B's fixture map mod, or '' for B without the map. The scriptblocks are made from
    # text (not closures): pair.ps1 runs them in its own scope, where $result, $outDir and $Label live.
    $block = { param([string] $Text) [scriptblock]::Create($Text) }
    $sc = @{
        Summary = $Summary
        Prereq = $NucleusNetPrereq
        HostModPaths = (& $block "@(`$NucleusPairPackage, (Get-NucleusNetStage -Role 'mapjoin-host' -Stay $Stay), (Get-NucleusMapStage -Version '1.0.0'), (Get-NucleusMapPak))")
        VMSetup = (& $block @"
`$client = Get-NucleusNetStage -Role '$ClientRole' -Stay $Stay
Restore-VMBaseline
Invoke-VMDeploy -UE4SS On
& (Join-Path `$Workspace 'tools/vm/vm-deploy.ps1') -Path `$NucleusPairPackage -First
Invoke-VMDeploy -Path `$client
if ('$ClientRole' -eq 'mapjoin-client-outdated') {
    Invoke-VMDeploy -Path (Get-NucleusMapStage -Version '$ClientMapVersion' -Old)
    Invoke-VMDeploy -Path (Get-NucleusOldMapPak)
} elseif ('$ClientMapVersion') {
    Invoke-VMDeploy -Path (Get-NucleusMapStage -Version '$ClientMapVersion')
    Invoke-VMDeploy -Path (Get-NucleusMapPak)
}
"@)
        BeforeJoin = (& $block $(if ($ClientRole -eq 'mapjoin-client') { '$null' } else { '$env:NN_MAIN_CHECKOUT = $MainCheckout; Start-NucleusMenuKeyJob' + $(if ($ClientRole -eq 'mapjoin-client-missing') { ' -ClickNotice' } elseif ($ClientRole -eq 'mapjoin-client-outdated') { ' -Outdated' } else { '' }) }))
        VMRestore = (& $block @'
Stop-NucleusMenuKeyJob
Invoke-VMDeploy -Remove -Path (Get-NucleusNetRemovePaths)
Invoke-VMDeploy -Remove -Path (Get-NucleusMapRemovePaths)
Restore-VMBaseline
'@)
        AfterJoin = (& $block @'
$T = [regex]::Escape("${NucleusName}SkelTest")
Save-ShotAt -Seconds 12 -Name 'mapjoin-12s' -Expect 'B in the map level (same version), or on the main menu with the join message (other version)'
Wait-HostLine "\[$T\] END result=" 120 | Out-Null
Save-ShotAt -Seconds 25 -Name 'mapjoin-after' -Expect 'B on the main menu with core''s confirm naming the map and both versions (other version); in the level (same version)'
'@)
        PlaySec = $(if ($Stay -gt 0) { $Stay + 10 } else { 40 }); LobbyMinutes = $(if ($Stay -gt 0) { 1 } else { 2 })
        Check = (& $block @"
`$hostLog = Join-Path `$outDir "`$Label.host.UE4SS.log"
`$r = [ordered]@{
    Host = (Get-NucleusNetCheck `$hostLog 'mapjoin-host')
    Client = (Get-NucleusNetCheck `$vmLogPath '$ClientRole' -Target vm)
    Session = `$result.Outcome
    Joined = `$result.Joined
}
`$ok = `$r.Host.Verdict -eq 'PASS' -and `$r.Client.Verdict -eq 'PASS'
if ($Stay -gt 0) {
    # map mods v1 story 6: both machines show the map mod's own name on the arrival screens (core's MAPTITLE lines)
    `$nm = [regex]::Escape(`$NucleusName)
    `$r.Title = [ordered]@{}
    foreach (`$side in @(@('Host', `$hostLog), @('Client', `$vmLogPath))) {
        `$lines = if (`$side[1] -and (Test-Path `$side[1])) { @(Get-Content `$side[1] | Where-Object { `$_ -match "\[`$nm\] MAPTITLE" }) } else { @() }
        `$r.Title[`$side[0]] = [ordered]@{
            Countdown = [bool](`$lines -match "countdown title set to 'Demo Map \(test\)'")
            Touchdown = [bool](`$lines -match "touchdown text '.*' -> '.*Demo Map \(test\).*'")
            Lines = `$lines
        }
        `$ok = `$ok -and `$r.Title[`$side[0]].Countdown -and `$r.Title[`$side[0]].Touchdown
    }
}
if ('$ClientRole' -eq 'mapjoin-client') { `$r.Players = (Get-NucleusMapJoinPlayers); `$ok = `$ok -and `$r.Players.Verdict -eq 'PASS' }
`$r.Verdict = if (`$ok) { 'PASS' } else { 'FAIL' }
`$r
"@)
    }
    # B leaves or never arrives on purpose in the other two scenarios
    if ($ClientRole -ne 'mapjoin-client') { $sc.LeaveAllowed = { $true } }
    $sc
}
$script:NucleusPairScenarios['mapjoin'] = New-NucleusMapJoinScenario -ClientRole 'mapjoin-client' -ClientMapVersion '1.0.0' `
    -Summary "Map mods v1 story 3: A (host) = $NucleusName + SkelTest mapjoin-host on the fixture map mod DemoMap 1.0.0; B (VM) has DemoMap 1.0.0: it joins, spawns in the level, stays, no message."
$script:NucleusPairScenarios['mapjoin-old'] = New-NucleusMapJoinScenario -ClientRole 'mapjoin-client-old' -ClientMapVersion '0.9.0' `
    -Summary "Map mods v1 story 3: as mapjoin, but B's DemoMap mod.json says 0.9.0: B is taken to the main menu with a message naming the map, 1.0.0 and 0.9.0."
$script:NucleusPairScenarios['mapjoin-missing'] = New-NucleusMapJoinScenario -ClientRole 'mapjoin-client-missing' -ClientMapVersion '' `
    -Summary "Map mods v1 story 3: as mapjoin, but B has no DemoMap: the join fails, B ends on the main menu with a message (the game's failure events are logged: the README's measurement)."
$script:NucleusPairScenarios['mapjoin-outdated'] = New-NucleusMapJoinScenario -ClientRole 'mapjoin-client-outdated' -ClientMapVersion '1.0.0' `
    -Summary 'B holds the fixture map built for an older core: B keeps running and is told on the title menu (map service story 29)'
$script:NucleusPairScenarios['maptitle'] = New-NucleusMapJoinScenario -ClientRole 'mapjoin-client' -ClientMapVersion '1.0.0' -Stay 120 `
    -Summary "Map mods v1 story 6: as mapjoin (A host, B VM, both with DemoMap 1.0.0, friends-only, 1 minute lobby), staying to the touchdown line: both logs show core's MAPTITLE lines: the countdown title and the touchdown text carry the fixture's map.name 'Demo Map (test)' instead of Low Island."
# Into pair.ps1's table (it checks that no built-in scenario is replaced); a test may dot-source this file without it.
if ($script:PairScenarios -is [hashtable]) { foreach ($k in $NucleusPairScenarios.Keys) { $script:PairScenarios[$k] = $NucleusPairScenarios[$k] } }
