<#
.SYNOPSIS
  Installs core (C++ DLL, Lua, LogicMods pak) into a dev copy of Nuclear Nightmare, or removes it.
.DESCRIPTION
  Installs build/package/ (run build.ps1 first): ue4ss/Mods/<name>/{mod.json,dlls/main.dll,Scripts/} and
  Content/Paks/LogicMods/<name>.pak, and writes "<name> : 1" as the first line of mods.txt. Any previous install of
  core (and of the test dependent) is removed first.
  Refuses unless the installed UE4SS.dll is byte-identical to the pinned zip's, and BPModLoaderMod is present.
  -Test also installs the walking-skeleton test dependent (test/SkelTest, installed as Mods/<name>SkelTest) above Keybinds,
  and for scenarios ui, bad-input, menu (Mod Manager story 4: a second mod's checkbox) and intercept (core story 43: a second mod's rule) the second test dependent (test/SkelPeer, as Mods/<name>SkelPeer; story 15: a button of
  another mod; Mod Manager story 5: a settings change from another Lua state, with a corrupt settings.json of its own).
  Each test dependent's mod.json (settings declarations) is installed with it.
  scope-host (distribution story 14) installs the second test dependent too, with its installed mod.json "scope" set to
  "host" (the source keeps "client"), so core's host gate keeps it dormant until the machine hosts.
  For scenario bad-input it also installs core's test-only C++ part (test/SkelNative, built by build.ps1 as
  build/native-out/test/main.dll, never packaged) as Mods/<name>SkelNative: the forced missing struct member case.
  -Scenario breaks one part on purpose: skeleton (all parts), no-native (no dlls/main.dll), no-pak (no LogicMods pak);
  bad-input, ui, journal, menu, createserver (core story 31), gameinsert (core story 32), pausemenu (core story 62), winmatch (core story 64), nativerow (core story 33), intercept
  (core story 43, with the second test dependent), controls and controls-restart (core story 44), image (core story 50), soak and manual install all parts like skeleton. The scenario goes to the test dependent's Scripts/scenario.txt.
  mapmod (map mods v1 story 2) also installs the fixture map mod: Mods/DemoMap/mod.json (test/SkelTest/fixture, with a
  map block), the map kit's build/paks/DemoMap_P.pak in the base Content/Paks and a "DemoMap : 1" line above Keybinds;
  the next deploy removes them again (only when the mod.json is the fixture's).
  image (core story 50) also generates the PNG fixtures (test/SkelTest/img/make.ps1) into the installed test dependent's
  img\ and the download-cache fixtures into ue4ss\<name>Data\downloads\, and makes the link fixtures
  (test/SkelTest/img/links.ps1: a junction, a file symlink when permitted, a hard link, all pointing into
  ue4ss\<name>Data\imgtest-out\); with -Staged the links are left to the VM run (run.ps1 makes them after publish).
  net-host and net-client (core story 22) are the pair-run roles of test/pair/nucleus-scenarios.ps1 (all parts, the
  test dependent only; its mod.json "id" is skeltest, the id its core.net keys use); they run in a pair.ps1 session.
  presence-host, presence-client and presence-vanilla-host (core story 23) are the presence pair-run roles, installed
  the same way (the test dependent's mod.json "version" 0.1.0 is what presence reports).
  manual is for hand testing: the test dependent never travels or presses keys, and keeps a text widget in the live
  HUD's top-right corner (README.md, "Hand testing").
  -Staged: $Instance is the host-side staging folder of a VM run (run.ps1 -Target vm, tools/vm/vm-sp.ps1), not a game
  copy; only the running-game check is skipped (no game runs from it, and the host's game may be in use meanwhile).
  Pass the main checkout's instance path when running from a worktree.
.EXAMPLE
  ./deploy.ps1 -Instance C:\...\nuclear-nightmare\game-instances\v8.1.2-build26193463 -Test
  ./deploy.ps1 -Instance C:\...\nuclear-nightmare\game-instances\v8.1.2-build26193463 -Test -Scenario manual
  ./deploy.ps1 -Instance C:\...\nuclear-nightmare\game-instances\v8.1.2-build26193463 -Remove
#>
param(
    [Parameter(Mandatory)] [string] $Instance,
    [switch] $Test,
    [ValidateSet('skeleton', 'no-native', 'no-pak', 'bad-input', 'ui', 'journal', 'themes', 'menu', 'kinds', 'createserver', 'mapmod', 'mapold', 'items', 'generators', 'gameinsert', 'pausemenu', 'winmatch', 'nativerow', 'worldhelp', 'worldhelp-stock', 'intercept', 'scope-host', 'unverified', 'controls', 'controls-restart', 'image', 'shadow', 'listsel', 'dropdown-gc', 'modswitch', 'orphan', 'dependents', 'soak', 'manual', 'net-host', 'net-client',
                 'presence-host', 'presence-client', 'presence-vanilla-host', 'mapjoin-host', 'mapjoin-client', 'mapjoin-client-old', 'mapjoin-client-missing', 'mapjoin-client-outdated')]
    [string] $Scenario = 'skeleton',
    [switch] $Remove,
    [switch] $Staged,
    [switch] $NoRegion # mapmod: stage the fixture map mod without its map.region (the no-region touchdown line)
)
$ErrorActionPreference = 'Stop'
$here      = $PSScriptRoot
$name      = (Get-Content (Join-Path $here 'mod.json') -Raw | ConvertFrom-Json).name
$testName  = "${name}SkelTest"
$peerName  = "${name}SkelPeer"
$nativeTestName = "${name}SkelNative"
$inst      = (Resolve-Path $Instance).Path
$root      = Split-Path (Split-Path $inst)
$win64     = Join-Path $inst 'NuclearNightmare\Binaries\Win64'
$ue4ss     = Join-Path $win64 'ue4ss'
$modsDir   = Join-Path $ue4ss 'Mods'
$modsTxt   = Join-Path $modsDir 'mods.txt'
$logicMods = Join-Path $inst 'NuclearNightmare\Content\Paks\LogicMods'
$pkg       = Join-Path $here 'build\package'

if (-not (Test-Path (Join-Path $win64 'NuclearNightmare-Win64-Shipping.exe'))) { throw "Not a game instance: $inst" }
if (-not (Test-Path (Join-Path $ue4ss 'UE4SS.dll'))) { throw "UE4SS is not installed in $win64" }
if (-not $Staged -and (Get-Process -Name 'NuclearNightmare*' -ErrorAction SilentlyContinue)) { throw 'Nuclear Nightmare is running; close it first (the DLL is locked while it runs).' }

# Game-update v8.3.3 story 24: a staged run (a VM run installs this package as it is) refuses a package built before
# mod.json changed: a V8.3 mod.json in a V8.3.3 checkout made Mod Manager raise its nucleus-build alert and fail 17 checks.
# Compared as parsed JSON, so line endings and spacing don't count.
if ($Staged) {
    $pkgJson = Join-Path $pkg "Mods\$name\mod.json"
    if (-not (Test-Path $pkgJson)) { throw "build/package/Mods/$name/mod.json is missing; run build.ps1 first" }
    $srcObj = Get-Content (Join-Path $here 'mod.json') -Raw | ConvertFrom-Json
    $pkgObj = Get-Content $pkgJson -Raw | ConvertFrom-Json
    # Release scripts story 2: a dev build's package carries the pending version and devBuild (build.ps1's dev stamp); those two
    # are the only fields allowed to differ, and the stamped file is what gets installed (dependents check it).
    if ($pkgObj.PSObject.Properties.Name -contains 'devBuild') { $pkgObj.PSObject.Properties.Remove('devBuild'); $pkgObj.version = $srcObj.version }
    if ($srcObj.PSObject.Properties.Name -contains 'devBuild') { $srcObj.PSObject.Properties.Remove('devBuild') }
    $srcNorm = $srcObj | ConvertTo-Json -Depth 50 -Compress
    $pkgNorm = $pkgObj | ConvertTo-Json -Depth 50 -Compress
    if ($srcNorm -cne $pkgNorm) { throw "build/package/Mods/$name/mod.json differs from mod.json (the package was built before the source changed); run build.ps1 again before a staged deploy" }
}

# Clean slate: no core or test files, no core or test lines.
# Core story 50: the image scenario's links go first (a junction or symlink is removed itself, never followed).
$oldImg = Join-Path $modsDir "$testName\img"
if (Test-Path -LiteralPath $oldImg) {
    Get-ChildItem -LiteralPath $oldImg -Force | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint } | ForEach-Object { $_.Delete() }
}
Remove-Item (Join-Path $modsDir $name), (Join-Path $modsDir $testName), (Join-Path $modsDir $peerName), (Join-Path $modsDir $nativeTestName) -Recurse -Force -ErrorAction SilentlyContinue
# Game update V8.3.3 story 44: the unverified scenario's fixture mods (folders only, never in mods.txt).
foreach ($uv in 'UvOld', 'UvOpt', 'UvOk', 'UvAsk') { Remove-Item (Join-Path $modsDir "$name$uv") -Recurse -Force -ErrorAction SilentlyContinue }
Remove-Item (Join-Path $logicMods "$name.pak") -ErrorAction SilentlyContinue
# Core story 68: the modswitch scenario's two fixture mods (Mods\<name>SkelSwitchA with Content\Paks\<name>SkelSwitchA_P.pak
# under either name, and Mods\<name>SkelSwitchB), removed here with their mods.txt lines.
$switchNames = @("${name}SkelSwitchA", "${name}SkelSwitchB")
$paksDir = Join-Path $inst 'NuclearNightmare\Content\Paks'
foreach ($sn in $switchNames) { Remove-Item (Join-Path $modsDir $sn) -Recurse -Force -ErrorAction SilentlyContinue }
foreach ($leaf in "${name}SkelSwitchA_P.pak", "${name}SkelSwitchA_P.pak.disabled") { Remove-Item (Join-Path $paksDir $leaf) -Force -ErrorAction SilentlyContinue }
# Core story 73: the orphan scenario's fixtures (Mods\<name>SkelOrphan, recorded in installed.txt; Mods\<name>SkelHand, not) and the
# records, removed with every deploy so no scenario sees them.
$orphanNames = @("${name}SkelOrphan", "${name}SkelHand")
foreach ($sn in $orphanNames) { Remove-Item (Join-Path $modsDir $sn) -Recurse -Force -ErrorAction SilentlyContinue }
$instTxt = Join-Path $ue4ss "${name}Data\installed.txt"
$instBak = "$instTxt.pre-orphan"
if (Test-Path -LiteralPath $instBak) {
    # the orphan scenario wrote its own installed.txt (below); put the one it replaced back
    Move-Item -LiteralPath $instBak -Destination $instTxt -Force
} elseif (Test-Path -LiteralPath $instTxt) {
    $keep = @(Get-Content -LiteralPath $instTxt | Where-Object { $_ -notlike "${name}SkelOrphan`t*" })
    if ($keep.Count -ne @(Get-Content -LiteralPath $instTxt).Count) { [IO.File]::WriteAllText($instTxt, (($keep -join "`n") + "`n"), [Text.UTF8Encoding]::new($false)) }
}
$pattern = '^\s*(' + [regex]::Escape($name) + '|' + [regex]::Escape($testName) + '|' + [regex]::Escape($peerName) + '|' + [regex]::Escape($nativeTestName) + ')\s*:'
$lines = @(Get-Content $modsTxt | Where-Object { $_ -notmatch $pattern -and $_ -notmatch ('^\s*(' + (($switchNames | ForEach-Object { [regex]::Escape($_) }) -join '|') + ')\s*:') })
# Map mods v1 story 2: the mapmod scenario's fixture map mod (Mods\DemoMap with the fixture's mod.json, and the kit's
# Content\Paks\DemoMap_P.pak) is removed here only when it is ours (the fixture's mod.json carries "_fixture").
$fixtureName = 'DemoMap'
$fixtureDir  = Join-Path $modsDir $fixtureName
$fixturePak  = Join-Path $inst 'NuclearNightmare\Content\Paks\DemoMap_P.pak'
$fixtureJson = Join-Path $fixtureDir 'mod.json'
if ((Test-Path -LiteralPath $fixtureJson) -and ((Get-Content -LiteralPath $fixtureJson -Raw) -match '"_fixture"\s*:\s*"nucleus-skeltest-mapmod"')) {
    Remove-Item -LiteralPath $fixtureDir -Recurse -Force
    Remove-Item -LiteralPath $fixturePak -Force -ErrorAction SilentlyContinue
    $lines = @($lines | Where-Object { $_ -notmatch ('^\s*' + $fixtureName + '\s*:') })
}
# Map service story 29: mapmod's second fixture, a map mod built for an older core (mapmod: listed nowhere), removed likewise.
$oldFixture    = 'DemoMapOld'
$oldFixtureDir = Join-Path $modsDir $oldFixture
$oldFixturePak = Join-Path $inst 'NuclearNightmare\Content\Paks\DemoMapOld_P.pak'
$oldFixtureJson = Join-Path $oldFixtureDir 'mod.json'
if ((Test-Path -LiteralPath $oldFixtureJson) -and ((Get-Content -LiteralPath $oldFixtureJson -Raw) -match '"_fixture"\s*:\s*"nucleus-skeltest-mapmod"')) {
    Remove-Item -LiteralPath $oldFixtureDir -Recurse -Force
    Remove-Item -LiteralPath $oldFixturePak -Force -ErrorAction SilentlyContinue
    $lines = @($lines | Where-Object { $_ -notmatch ('^\s*' + $oldFixture + '\s*:') })
}

if ($Remove) {
    Set-Content $modsTxt $lines
    Write-Host "$name removed (and $testName, $peerName and $nativeTestName, if they were installed)."
    return
}

# Core's C++ part must run on the shipped UE4SS.dll, never on one we built.
$zip = Join-Path $root 'tools\_downloads\ue4ss-1181-g83330635\UE4SS_v3.0.1-1181-g83330635.zip'
if (-not (Test-Path $zip)) { throw "Pinned UE4SS zip not found at $zip (is $inst inside the workspace's game-instances/?)" }
Add-Type -AssemblyName System.IO.Compression.FileSystem
$z = [IO.Compression.ZipFile]::OpenRead($zip)
try {
    $entry = $z.Entries | Where-Object FullName -eq 'ue4ss/UE4SS.dll'
    $sha = [Security.Cryptography.SHA256]::Create()
    $s = $entry.Open(); $zipHash = [BitConverter]::ToString($sha.ComputeHash($s)).Replace('-', ''); $s.Dispose()
} finally { $z.Dispose() }
$installedHash = (Get-FileHash (Join-Path $ue4ss 'UE4SS.dll') -Algorithm SHA256).Hash
if ($installedHash -ne $zipHash) { throw "UE4SS.dll in $ue4ss is not the shipped one from $zip" }
if (-not (Test-Path (Join-Path $modsDir 'BPModLoaderMod'))) { throw "BPModLoaderMod is missing from $modsDir" }
if (-not ($lines -match '^\s*BPModLoaderMod\s*:\s*1')) { Write-Warning 'BPModLoaderMod is disabled in mods.txt; core will load its Blueprint class itself.' }

foreach ($p in "Mods\$name\dlls\main.dll", "Mods\$name\Scripts\main.lua", "LogicMods\$name.pak") {
    if (-not (Test-Path (Join-Path $pkg $p))) { throw "build/package/$p is missing; run build.ps1 first" }
}

# Core's files.
Copy-Item (Join-Path $pkg "Mods\$name") $modsDir -Recurse -Force
New-Item -ItemType Directory -Force $logicMods | Out-Null
switch ($Scenario) {
    'no-native' { Remove-Item (Join-Path $modsDir "$name\dlls") -Recurse -Force }
    'no-pak'    { }
    default     { }
}
if ($Scenario -ne 'no-pak') { Copy-Item (Join-Path $pkg "LogicMods\$name.pak") $logicMods -Force }

# mods.txt: core is the very first line; the test dependent goes above the built-in Keybinds entry.
$lines = @("$name : 1") + $lines
if ($Test) {
    # The test takes core's name from its installed folder name (<name>SkelTest), so the source folder is name-free.
    Copy-Item (Join-Path $here 'test\SkelTest') (Join-Path $modsDir $testName) -Recurse -Force
    Set-Content (Join-Path $modsDir "$testName\Scripts\scenario.txt") $Scenario -NoNewline
    if ($Scenario -in 'mapmod', 'mapold') {
        # Map mods v1 story 2: a map mod installed the way the Mod Manager does (its folder with mod.json, its pak in the
        # base Content\Paks, a mods.txt line). The pak is the map kit's DemoMap_P.pak (NN_MAP_KIT, the workspace's
        # map-kit.json, C:\nn-maps\kit); never copied into this repo.
        $kits = @()
        if ($env:NN_MAP_KIT) { $kits += $env:NN_MAP_KIT }
        $cfg = Join-Path $root 'map-kit.json'
        if (Test-Path -LiteralPath $cfg) { try { $k = (Get-Content -LiteralPath $cfg -Raw | ConvertFrom-Json).kit; if ($k) { $kits += [string]$k } } catch { } }
        $kits += 'C:\nn-maps\kit'
        $srcPak = $kits | ForEach-Object { Join-Path $_ 'build\paks\DemoMap_P.pak' } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        if (-not $srcPak) { throw 'mapmod needs the map kit''s build\paks\DemoMap_P.pak (set NN_MAP_KIT, or map-kit.json, or C:\nn-maps\kit)' }
        # Map service story 29, mapold: the fixture's level cooked on older marker classes (the game would close while it
        # loaded), with a mod.json that says so. The pak is a local copy, never in a repo.
        if ($Scenario -eq 'mapold') {
            $srcPak = if ($env:NN_OLD_MAP_PAK) { $env:NN_OLD_MAP_PAK } else { Join-Path $root 'dumps\map-old\DemoMap_P.pak' }
            if (-not (Test-Path -LiteralPath $srcPak)) { throw "mapold needs a DemoMap_P.pak cooked on the markers before 0.56.0 at $srcPak (or NN_OLD_MAP_PAK)" }
        }
        New-Item -ItemType Directory -Force $fixtureDir | Out-Null
        Copy-Item (Join-Path $here 'test\SkelTest\fixture\DemoMap.mod.json') $fixtureJson -Force
        if ($Scenario -eq 'mapold') {
            $text = [IO.File]::ReadAllText($fixtureJson)
            $new = $text.Replace('"version": ">=0.56.0"', '"version": "^0.54.0"')
            if ($new -ceq $text) { throw 'the fixture mod.json has no need >=0.56.0 to make old' }
            [IO.File]::WriteAllText($fixtureJson, $new, [Text.UTF8Encoding]::new($false))
        }
        if ($NoRegion) { Set-Content -LiteralPath $fixtureJson ((Get-Content -LiteralPath $fixtureJson -Raw) -replace '(?m)^\s*"region"\s*:[^\r\n]*\r?\n', '') -NoNewline }
        New-Item -ItemType Directory -Force (Split-Path $fixturePak) | Out-Null
        Copy-Item -LiteralPath $srcPak $fixturePak -Force
    }
    if ($Scenario -eq 'mapmod') {
        # Map service story 29: a second map mod, on, its pak present, needing ^0.54.0: listed neither in Create World nor
        # in Next Location. Its pak holds only a text file (its level is never loaded).
        $repak = Join-Path $root 'tools\repak\repak.exe'
        if (-not (Test-Path -LiteralPath $repak)) { throw "repak not found at $repak (tools/README.md)" }
        New-Item -ItemType Directory -Force $oldFixtureDir | Out-Null
        [IO.File]::WriteAllText($oldFixtureJson, ('{ "_fixture": "nucleus-skeltest-mapmod", "id": "nuclearnightmare-community.demomapold", "name": "' + $oldFixture + '", "version": "0.0.1", "scope": "both", ' +
            '"dependsOn": [ { "id": "nuclearnightmare-community.' + $name.ToLowerInvariant() + '", "version": "^0.54.0" } ], "map": { "level": "/Game/Mods/' + $oldFixture + '/Maps/L_' + $oldFixture + '", "name": "Old Demo Map (test)" } }'), [Text.UTF8Encoding]::new($false))
        $packSrc = Join-Path ([IO.Path]::GetTempPath()) "$name-mapold-pak-$PID"
        try {
            New-Item -ItemType Directory -Force (Join-Path $packSrc "NuclearNightmare\Content\Mods\$oldFixture") | Out-Null
            Set-Content (Join-Path $packSrc "NuclearNightmare\Content\Mods\$oldFixture\readme.txt") 'fixture pak of the mapmod scenario'
            New-Item -ItemType Directory -Force (Split-Path $oldFixturePak) | Out-Null
            & $repak pack --version V11 $packSrc $oldFixturePak | Out-Null
            if ($LASTEXITCODE) { throw "repak pack failed ($LASTEXITCODE)" }
        } finally { Remove-Item $packSrc -Recurse -Force -ErrorAction SilentlyContinue }
    }
    if ($Scenario -eq 'modswitch') {
        # Core story 68: two fixture mods, both on: A with Lua, enabled.txt and a tiny pak (repak, uncompressed V11), B with Lua and enabled.txt.
        $repak = Join-Path $root 'tools\repak\repak.exe'
        if (-not (Test-Path -LiteralPath $repak)) { throw "repak not found at $repak (tools/README.md)" }
        foreach ($sn in $switchNames) {
            New-Item -ItemType Directory -Force (Join-Path $modsDir "$sn\Scripts") | Out-Null
            Set-Content (Join-Path $modsDir "$sn\Scripts\main.lua") "-- $sn (a fixture of core's modswitch scenario)"
            Set-Content (Join-Path $modsDir "$sn\enabled.txt") '' -NoNewline
        }
        $packSrc = Join-Path ([IO.Path]::GetTempPath()) "$name-modswitch-pak-$PID"
        try {
            New-Item -ItemType Directory -Force (Join-Path $packSrc "NuclearNightmare\Content\Mods\${name}SkelSwitchA") | Out-Null
            Set-Content (Join-Path $packSrc "NuclearNightmare\Content\Mods\${name}SkelSwitchA\readme.txt") 'fixture pak of the modswitch scenario'
            New-Item -ItemType Directory -Force $paksDir | Out-Null
            & $repak pack --version V11 $packSrc (Join-Path $paksDir "${name}SkelSwitchA_P.pak") | Out-Null
            if ($LASTEXITCODE) { throw "repak pack failed ($LASTEXITCODE)" }
        } finally { Remove-Item $packSrc -Recurse -Force -ErrorAction SilentlyContinue }
    }
    if ($Scenario -eq 'orphan') {
        # Core story 73: <name>SkelOrphan (an uncataloged mod: mod.json, Scripts\main.lua and the player's settings.json, all three
        # recorded in installed.txt with their hashes; "installed.txt" gets the header if it is missing) and <name>SkelHand (the same
        # kind of mod, hand-installed: no record). Neither is in mods.txt: nothing loads them.
        $orMods = 'NuclearNightmare\Binaries\Win64\ue4ss\Mods'
        $recs = @()
        foreach ($pair in @(@("${name}SkelOrphan", 'nuclearnightmare-community.skel-orphan'), @("${name}SkelHand", 'nuclearnightmare-community.skel-hand'))) {
            $d = Join-Path $modsDir $pair[0]
            New-Item -ItemType Directory -Force (Join-Path $d 'Scripts') | Out-Null
            [IO.File]::WriteAllText((Join-Path $d 'mod.json'), "{`"id`":`"$($pair[1])`",`"name`":`"$($pair[0])`",`"version`":`"1.0.0`"}", [Text.UTF8Encoding]::new($false))
            [IO.File]::WriteAllText((Join-Path $d 'Scripts\main.lua'), "-- fixture of core's orphan scenario", [Text.UTF8Encoding]::new($false))
            [IO.File]::WriteAllText((Join-Path $d 'settings.json'), '{"x":1}', [Text.UTF8Encoding]::new($false))
            if ($pair[0] -like '*Orphan') {
                foreach ($rel in 'mod.json', 'Scripts\main.lua', 'settings.json') {
                    $h = (Get-FileHash -LiteralPath (Join-Path $d $rel) -Algorithm SHA256).Hash.ToLowerInvariant()
                    $recs += "$($pair[0])`t$h`t$orMods\$($pair[0])\$rel"
                }
            }
        }
        New-Item -ItemType Directory -Force (Split-Path $instTxt) | Out-Null
        # The scenario's installed.txt holds only its own records, so what else a copy's installed.txt holds (any record the parser
        # refuses fails every unstage closed) cannot matter; the original is kept as installed.txt.pre-orphan until the next deploy.
        if (Test-Path -LiteralPath $instTxt) { Copy-Item -LiteralPath $instTxt -Destination $instBak -Force }
        [IO.File]::WriteAllText($instTxt, ((@("nucleus-installed`t1") + $recs) -join "`n") + "`n", [Text.UTF8Encoding]::new($false))
    }
    if ($Scenario -eq 'image') {
        # Core story 50: generated PNG fixtures (never committed), the cache fixtures, and (not staged) the links.
        $imgDir = Join-Path $modsDir "$testName\img"
        & pwsh -NoProfile -File (Join-Path $here 'test\SkelTest\img\make.ps1') -Out $imgDir -Cache (Join-Path $ue4ss "$($name)Data\downloads")
        if ($LASTEXITCODE) { throw 'test/SkelTest/img/make.ps1 failed' }
        if (-not $Staged) { & (Join-Path $here 'test\SkelTest\img\links.ps1') -Ue4ss $ue4ss -Core $name | Write-Host }
    }
    $i = [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($l) $l -match '^\s*Keybinds\s*:' })
    $lines = if ($i -ge 0) { @($lines[0..($i-1)]) + "$testName : 1" + @($lines[$i..($lines.Count-1)]) } else { @($lines) + "$testName : 1" }
    if ($Scenario -eq 'modswitch') {
        foreach ($sn in $switchNames) {
            $i = [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($l) $l -match '^\s*Keybinds\s*:' })
            $lines = if ($i -ge 0) { @($lines[0..($i-1)]) + "$sn : 1" + @($lines[$i..($lines.Count-1)]) } else { @($lines) + "$sn : 1" }
        }
    }
    if ($Scenario -in 'mapmod', 'mapold') {
        $mapFixtures = @($fixtureName)
        if ($Scenario -eq 'mapmod') { $mapFixtures += $oldFixture }
        foreach ($fx in $mapFixtures) {
            $i = [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($l) $l -match '^\s*Keybinds\s*:' })
            $lines = if ($i -ge 0) { @($lines[0..($i-1)]) + "$fx : 1" + @($lines[$i..($lines.Count-1)]) } else { @($lines) + "$fx : 1" }
        }
    }
    if ($Scenario -in 'ui', 'bad-input', 'menu', 'intercept', 'scope-host', 'unverified', 'dependents') {
        Copy-Item (Join-Path $here 'test\SkelPeer') (Join-Path $modsDir $peerName) -Recurse -Force
        Set-Content (Join-Path $modsDir "$peerName\Scripts\scenario.txt") $Scenario -NoNewline
        # Distribution story 14: the installed peer is a host-scoped mod (one "scope" line rewritten, the rest kept).
        if ($Scenario -eq 'scope-host') {
            $peerJson = Join-Path $modsDir "$peerName\mod.json"
            $text = [IO.File]::ReadAllText($peerJson)
            $rx = [regex] '"scope"\s*:\s*"client"'
            if ($rx.Matches($text).Count -ne 1) { throw "test/SkelPeer/mod.json has no single `"scope`": `"client`" to set to host" }
            [IO.File]::WriteAllText($peerJson, $rx.Replace($text, '"scope": "host"', 1))
        }
        # Game update V8.3.3 story 44: the unverified scenario. The peer's installed mod.json names another game (it
        # connects once the title menu is up); three fixture folders carry only a mod.json: UvOld (another game), UvOpt (another
        # game, game.unverified = "allow") and UvOk (this game, taken from the copy's folder name v<ver>-build<id>).
        if ($Scenario -eq 'unverified') {
            $peerJson = Join-Path $modsDir "$peerName\mod.json"
            $text = [IO.File]::ReadAllText($peerJson)
            $rx = [regex] '"scope"\s*:\s*"client",'
            if ($rx.Matches($text).Count -ne 1) { throw "test/SkelPeer/mod.json has no single `"scope`": `"client`", to add a game block after" }
            [IO.File]::WriteAllText($peerJson, $rx.Replace($text, '"scope": "client", "game": { "version": "V0.0.1", "build": "1" },', 1))
            $copyName = if ($env:NN_GAME_COPY) { $env:NN_GAME_COPY } else { Split-Path $inst -Leaf }
            if ($copyName -notmatch '^v(?<v>[\d\.]+)-build(?<b>\d+)') { throw "unverified needs a copy folder named v<version>-build<id> to know this game's version (run.ps1 sets NN_GAME_COPY; got '$copyName')" }
            $thisGame = '"game": { "version": "V' + $Matches.v + '", "build": "' + $Matches.b + '" }'
            $fixtures = @{
                UvOld = '"game": { "version": "V0.0.1", "build": "1" }'
                UvOpt = '"game": { "version": "V0.0.1", "build": "1", "unverified": "allow" }'
                UvOk  = $thisGame
                UvAsk = '"game": { "version": "V0.0.1", "build": "1" }'
            }
            foreach ($k in $fixtures.Keys) {
                $dir = Join-Path $modsDir "$name$k"
                New-Item -ItemType Directory -Force $dir | Out-Null
                [IO.File]::WriteAllText((Join-Path $dir 'mod.json'), "{ `"id`": `"nucleus-skel-$($k.ToLowerInvariant())`", `"name`": `"$name$k`", `"version`": `"0.0.0`", `"scope`": `"client`", $($fixtures[$k]), `"_fixture`": `"nucleus-skeltest-unverified`" }")
            }
        }
        # Mod Manager story 5: bad-input starts the peer with a corrupt settings.json (core must use the defaults and log
        # exactly one WARN for it). The test dependent starts with none (its folder was just replaced).
        if ($Scenario -eq 'bad-input') { [IO.File]::WriteAllText((Join-Path $modsDir "$peerName\settings.json"), '{"peer.level": ') }
        $i = [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($l) $l -match '^\s*Keybinds\s*:' })
        $lines = if ($i -ge 0) { @($lines[0..($i-1)]) + "$peerName : 1" + @($lines[$i..($lines.Count-1)]) } else { @($lines) + "$peerName : 1" }
    }
    if ($Scenario -eq 'bad-input') {
        $testDll = Join-Path $here 'build\native-out\test\main.dll'
        if (-not (Test-Path $testDll)) { throw "build/native-out/test/main.dll is missing; run build.ps1 first (its native step builds core's test-only DLL)" }
        New-Item -ItemType Directory -Force (Join-Path $modsDir "$nativeTestName\dlls") | Out-Null
        Copy-Item $testDll (Join-Path $modsDir "$nativeTestName\dlls\main.dll") -Force
        $i = [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($l) $l -match '^\s*Keybinds\s*:' })
        $lines = if ($i -ge 0) { @($lines[0..($i-1)]) + "$nativeTestName : 1" + @($lines[$i..($lines.Count-1)]) } else { @($lines) + "$nativeTestName : 1" }
    }
}
Set-Content $modsTxt $lines

Write-Host "$name deployed (scenario $Scenario) on the shipped UE4SS.dll (sha256 $($installedHash.Substring(0,12))...):"
Get-ChildItem (Join-Path $modsDir $name) -Recurse -File | ForEach-Object { Write-Host "  Mods/$name/$($_.FullName.Substring((Join-Path $modsDir $name).Length + 1)) ($($_.Length) bytes)" }
Get-ChildItem $logicMods -Filter "$name.pak" | ForEach-Object { Write-Host "  LogicMods/$($_.Name) ($($_.Length) bytes)" }
if ($Test) { Write-Host "  Mods/$testName (test dependent)$(if ($Scenario -in 'ui', 'bad-input', 'menu', 'intercept', 'scope-host', 'dependents') { " and Mods/$peerName (second test dependent)" })$(if ($Scenario -eq 'bad-input') { " and Mods/$nativeTestName (core's test-only DLL)" })" }
Write-Host "mods.txt: $(($lines | Where-Object { $_ -match '^\s*\w+\s*:\s*1' }) -join ', ')"
