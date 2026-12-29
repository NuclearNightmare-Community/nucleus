<#
.SYNOPSIS
  Builds core's three parts and stages them as one package: C++ DLL, Lua, LogicMods pak.
.DESCRIPTION
  Every name-bearing identifier comes from mod.json "name" (and "version"). Steps, each timed, logs in build/logs/:
    native     VS 2026 + CMake + Ninja against the pinned UE4SS source (-Ue4ssSrc), Game__Shipping__Win64, targets
               CoreNative (main.dll) and CoreNativeTest (core's test-only DLL, test/SkelNative; build/native-out/test/,
               never packaged), <name>Restart (the relaunch helper, core story 45: build/native-out/bin/) and
               <name>RestartTest (its test build, build/native-out/test/, never packaged) and <name>CatalogTest (the
               catalog code's console test build, Mod Manager v2 story 2: build/native-out/test/, never packaged) and
               <name>ImageTest (the image file code's console test build, core story 50: build/native-out/test/, never
               packaged) and <name>EvacTest (the evac geometry's console test build, core story 57:
               build/native-out/test/, never packaged; test.ps1 runs native/test/evac.tests.ps1 over it) and
               <name>PadGlyphTest (the pad glyph code's console test build without Steam, core story 58:
               build/native-out/test/, never packaged; test.ps1 runs native/test/padglyph.tests.ps1 over it) and
               <name>WeakSerialTest (the weak pointers' decision logic, core story 63: build/native-out/test/, never
               packaged; test.ps1 runs native/test/weakserial.tests.ps1 over it) and <name>ListDirTest (the Saved folder listing's
               pure helpers, core story 67: build/native-out/test/, never packaged; test.ps1 runs native/test/listdir.tests.ps1
               over it). main.dll's PDB is kept beside it as
               build/native-out/main.pdb and, with that DLL, in build/symbols/<version>-<first 12 hex of main.dll's
               SHA-256>/ (UI design system story 30: a dump of any kept build can be symbolised; never packaged). Then
               mods/cpp-spike/abi-check.ps1 must report no missing imports for both DLLs, the helper and the catalog test
               exe may import only Windows system DLLs (dumpbin /dependents), and Windows Defender scans main.dll and the
               helper (MpCmdRun -Scan -ScanType 3 -File
               -DisableRemediation; exit 2, a threat, refuses the build; build/logs/defender.txt records each result).
    blueprint  UE 5.6 (-Engine): compile the editor-only generator, run -run=CoreGen -CoreName=<name>, cook,
               repak pack --version V11 (uncompressed) /Game/Mods/<name>/ as <name>.pak.
               Map markers (map service story 4): CoreGen also writes /Game/Mods/<name>/Map/ (the twenty-one
               BP_Marker_<Kind> and E_MarkerItem) and their layout (-Layout=build/logs/layout-generated.txt): per
               marker its components, its properties in order with their types, its functions, and the enum's
               entries. That layout must equal the committed golden file unreal/map-markers.layout line for line: the
               layout is frozen (cooked levels store a placed marker's values by position), so any difference fails.
               Author template (-Template; default the map kit's unreal/NuclearNightmare: $env:NN_MAP_KIT, else the
               workspace's git-ignored map-kit.json ({"kit": "<kit folder>"}), else C:\nn-maps\kit, else the old
               mods/map-spike/unreal/NuclearNightmare; the kit moved to C:\nn-maps on 2026-11-29): it carries
               committed copies of the 22 uncooked files at Content/Mods/<name>/Map/. -RefreshTemplate rewrites them
               from this build; without it they are left alone. Either way their layout is read back (CoreGen
               -LayoutOnly on the copies, swapped in for the generated files and swapped back) and must equal the
               golden file too; uncooked packages aren't byte-identical across runs, so layout, not bytes.
               Icons (core story 24): CoreGen imports art/icons/*.png (-IconDir) as /Game/Mods/<name>/Icons/T_<Key>;
               the pak must hold every icon ($iconAssets) and WBP_<name>Image (and every other widget, WBP_<name>Choice and
               WBP_<name>Slider since Mod Manager story 4, WBP_<name>Textbox since Mod Manager v2 story 4, WBP_<name>Tab
               since core story 55, WBP_<name>Notice and the icons info, error and dot since core story 59;
               WBP_<name>Dropdown, Option, FilterLine, Badge, Progress, Spinner and Tooltip and the art chevron, tick,
               glyph-r and glyph-rs since UI design system story 9; the 15 CommonUI style classes under UI/MenuButton/ since
               UI design system story 10).
               Glyphs (core story 55): CoreGen imports art/glyphs/*.png (-GlyphDir; Kenney's Input Prompts 1.5A subset, CC0,
               art/glyphs/README.md) as /Game/Mods/<name>/Glyphs/T_<file>; the pak must hold every glyph ($glyphAssets).
               Pack guard: the pak may hold only Content/Mods/<name>/ and must hold all 22; no staged file may name a
               /Game path outside /Game/Mods/<name>/, and no cooked marker may name BasicShapes, EngineDebugMaterials
               (Inside's translucent box, core story 52), _Preview, EditorResources or a component template <Name>_GEN_VARIABLE other than DefaultSceneRoot's (the one
               component that isn't editor-only): its editor-only preview slots and icon must be stripped.
    lua        Stage lua/main.lua and lua/pkg/ (with lua/pkg/ui/, lua/pkg/map/, lua/pkg/settings/, lua/pkg/net/ and lua/pkg/input/) as Scripts/main.lua and Scripts/<lowercase name>/, plus a generated
               Scripts/<lowercase name>/version.lua.
    package    build/package/Mods/<name>/{mod.json,dlls/main.dll,bin/<name>Restart.exe,Scripts/,LICENSES/monocypher.txt,
               LICENSES/miniz.txt,LICENSES/kenney-input-prompts.txt} and build/package/LogicMods/<name>.pak. LICENSES/monocypher.txt is Monocypher's
               LICENCE.md (main.dll contains Monocypher, CC0-1.0 OR BSD-2-Clause; native/third_party/monocypher-4.0.2/
               README.md); LICENSES/miniz.txt is miniz's LICENSE (main.dll contains miniz's inflate and CRC-32, MIT;
               native/third_party/miniz-3.0.2/README.md, Mod Manager v2 story 5).
  -TestCatalog (Mod Manager v2 story 6) runs only a native step that builds CoreNativeCatalogTest, the test flavour of
  main.dll (CORE_CATALOG_TEST: it reads <name>Data/catalog-test.json for test keys, a proxy and a pinned certificate),
  into native/build-test/main.dll with abi-check. It is never packaged: the package step refuses any main.dll carrying
  its marker.
  Never builds anything into or copies UE4SS.dll. Only our own generated assets go into the pak.
  -Ue4ssSrc defaults to ue4ss-src/ here, then ue4ss-src/ in this repo's main checkout. It must be the pinned
  commit with submodules (tools/README.md, "UE4SS C++ mods"); clone it as mods/cpp-spike/build.ps1 does.
.EXAMPLE
  ./build.ps1
  ./build.ps1 -Steps lua,package
#>
param(
    [ValidateSet('native', 'blueprint', 'lua', 'package')]
    [string[]] $Steps = @('native', 'blueprint', 'lua', 'package'),
    [string] $Ue4ssSrc,
    [string] $Engine = 'C:\Program Files\Epic Games\UE_5.6',
    # The author template project (an Unreal project folder) whose committed Content/Mods/<name>/Map/ copies are checked.
    [string] $Template,
    # Rewrite the template's 22 map files (21 markers and E_MarkerItem) from this build.
    [switch] $RefreshTemplate,
    # Mod Manager v2 story 6: build only the test flavour of main.dll (CoreNativeCatalogTest, CORE_CATALOG_TEST: it reads
    # <name>Data/catalog-test.json for test keys, a proxy and a pinned certificate) into native/build-test/main.dll, with
    # abi-check. Never packaged: the package step refuses any main.dll carrying its marker.
    [switch] $TestCatalog,
    [switch] $Clean
)
$ErrorActionPreference = 'Stop'
$here     = $PSScriptRoot
$manifest = Get-Content (Join-Path $here 'mod.json') -Raw | ConvertFrom-Json
$name     = $manifest.name
$lower    = $name.ToLowerInvariant()
$version  = $manifest.version
if ($name -notmatch '^[A-Za-z][A-Za-z0-9]{1,31}$') { throw "mod.json name '$name' must be letters and digits (it becomes C++, Lua and asset names)" }
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw "mod.json version '$version' is not plain semver" }
# Story 18: the compatibility floor, the oldest need (">=X.Y.Z") this core still serves; raised only in a breaking major.
$floor    = "$($manifest.compat.floor)"
if ($floor -notmatch '^\d+\.\d+\.\d+$') { throw "mod.json compat.floor '$floor' is not plain semver (story 18: the oldest need this core serves)" }
if ([version]$floor -gt [version]$version) { throw "mod.json compat.floor $floor is above version $version" }
# Map service story 29: the map floor, the oldest need a map mod may declare: maps built on older marker classes close
# the game, so core refuses them. Raised only with unreal/map-floor.ps1 -Raise (the marker classes' layout changed).
$mapFloor = "$($manifest.compat.mapFloor)"
if ($mapFloor -notmatch '^\d+\.\d+\.\d+$') { throw "mod.json compat.mapFloor '$mapFloor' is not plain semver (map service story 29: the oldest need a map may declare)" }

# Release scripts story 2: the workspace's tools/release/<tool>, found from this repo's git common dir
# (<ws>/mods/Nucleus/.git, also from a worktree): the main checkout sits in a folder named mods and the workspace is
# the folder above it. $null in CI or release.ps1's clone, which then build unstamped.
function Find-WorkspaceTool([string] $repo, [string] $tool, [string] $dir = 'release') {
    $c = & git -C $repo rev-parse --path-format=absolute --git-common-dir 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $c) { return $null }
    $mods = Split-Path (Split-Path ([IO.Path]::GetFullPath("$c".Trim())))
    if (-not $mods -or (Split-Path $mods -Leaf) -cne 'mods') { return $null }
    $p = Join-Path (Split-Path $mods) "tools/$dir/$tool"
    if (Test-Path -LiteralPath $p -PathType Leaf) { $p } else { $null }
}

$pinned   = '8333063595fa3c49ad307f3b0f732accbb760d25'   # v3.0.1-1181-g83330635
$vcvars   = 'C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat'
$out      = Join-Path $here 'build'
$logs     = Join-Path $out 'logs'
$nativeB  = Join-Path $out 'native'
$proj     = Join-Path $here 'unreal\NuclearNightmare'
$uproj    = Join-Path $proj 'NuclearNightmare.uproject'
# The version the native DLL and the Lua part must both report. A dev build stamps the pending version into the package,
# and core refuses to start when the DLL and version.lua disagree, so the DLL is compiled with the stamped version too:
# the stamp is worked out here on a scratch copy of mod.json (the same tool and rule the package step uses).
$stampTool    = Find-WorkspaceTool $here 'dev-stamp.ps1'
$buildVersion = $version
if ($stampTool) {
    New-Item -ItemType Directory -Force $out | Out-Null
    $probe = Join-Path $out 'stamp-probe.json'
    Copy-Item (Join-Path $here 'mod.json') $probe -Force
    $po = @(& (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File $stampTool -Repo $here -ModJson $probe 2>&1 | ForEach-Object { "$_" })
    if ($LASTEXITCODE -ne 0) { throw "dev-stamp.ps1 failed: $($po -join ' | ')" }
    $buildVersion = "$((Get-Content $probe -Raw | ConvertFrom-Json).version)"
    Remove-Item $probe -Force
    if ($buildVersion -notmatch '^\d+\.\d+\.\d+$') { throw "dev stamp gave version '$buildVersion'" }
}
# A map declaring the floor must be served by the version being built.
if ([version]$mapFloor -gt [version]$buildVersion) { throw "mod.json compat.mapFloor $mapFloor is above the version being built ($buildVersion): a raised floor needs a release with at least that version (a changes/ entry that bumps it)" }

# The workspace root holds tools/launch.ps1; this repo sits under its mods/ (possibly inside a worktree).
$root = $here
while ($root -and -not (Test-Path (Join-Path $root 'tools\launch.ps1'))) { $root = Split-Path $root }
if (-not $root) { throw "Workspace root (with tools/launch.ps1) not found above $here" }
$repak = Join-Path $root 'tools\repak\repak.exe'
if (-not (Test-Path $repak)) {
    $mainWs = (git -C $root worktree list --porcelain | Select-Object -First 1) -replace '^worktree ', ''
    $repak = Join-Path $mainWs 'tools\repak\repak.exe'
}
$abiCheck = Join-Path $root 'mods\cpp-spike\abi-check.ps1'
# The map kit's author template (the kit moved to C:\nn-maps on 2026-11-29, map kit story 22), in order:
# $env:NN_MAP_KIT; the workspace's map-kit.json ({"kit": "<kit folder>"}, git-ignored); C:\nn-maps\kit; the old
# mods\map-spike. The first kit folder that holds unreal\NuclearNightmare wins.
function Resolve-MapKitTemplate([string] $Root) {
    $kits = @()
    if ($env:NN_MAP_KIT) { $kits += $env:NN_MAP_KIT }
    $cfg = Join-Path $Root 'map-kit.json'
    if (Test-Path -LiteralPath $cfg) {
        try { $k = (Get-Content -LiteralPath $cfg -Raw | ConvertFrom-Json).kit; if ($k) { $kits += [string]$k } } catch { Write-Warning "map-kit.json could not be read: $($_.Exception.Message)" }
    }
    $kits += 'C:\nn-maps\kit'
    foreach ($k in $kits) { $t = Join-Path $k 'unreal\NuclearNightmare'; if (Test-Path -LiteralPath $t) { return $t } }
    return (Join-Path $Root 'mods\map-spike\unreal\NuclearNightmare')
}
# -RefreshTemplate writes files: only into a template named explicitly. From a Nucleus worktree the default is the main
# checkout's map-spike, which a refresh must never rewrite behind the user's back.
if ($RefreshTemplate -and -not $PSBoundParameters.ContainsKey('Template')) {
    throw "-RefreshTemplate rewrites the template's map files, so it needs -Template <the template project> passed explicitly (the default would be $(Resolve-MapKitTemplate $root)"
}
if (-not $Template) { $Template = Resolve-MapKitTemplate $root }
# The map markers' kinds (CoreGenCommandlet.cpp BuildMarkers) and the Item enum: the assets under /Game/Mods/<name>/Map/.
# Core story 51 appended ClassifiedLever, Door and ShowcaseHelicopter, core story 52 Inside, core story 54 Snowmobile, Snowcat
# FuelPump and (map service story 21) Scanner and (map service story 27) Weather (add-only, CoreGenCommandlet.cpp MarkerKinds' order).
$markerKinds = 'Start', 'Item', 'Intel', 'Computer', 'Generator', 'Lever', 'EnemySpawner', 'EnemyWaypoint', 'Landing', 'Map', 'Location', 'Sky',
               'ClassifiedLever', 'Door', 'ShowcaseHelicopter', 'Inside', 'Snowmobile', 'Snowcat', 'FuelPump', 'Scanner', 'Weather'
$mapAssets   = @($markerKinds | ForEach-Object { "BP_Marker_$_" }) + 'E_MarkerItem'
$golden      = Join-Path $here 'unreal\map-markers.layout'
# Core story 24: core's icons (art/icons/<file>.png -> Icons/T_<Asset>) and the widgets the pak must hold.
$iconDir     = Join-Path $here 'art\icons'
$iconAssets  = 'T_Gear', 'T_CheckboxOn', 'T_CheckboxOff', 'T_Lock', 'T_Warning', 'T_Restart',
               'T_ScopeHost', 'T_ScopeClient', 'T_ScopeHostPlus', 'T_ScopeBoth', 'T_ScopeUnknown',
               'T_Info', 'T_Error', 'T_Dot', # core story 59: the notice bar's icons and the row marker's dot
               'T_Chevron', 'T_Tick', 'T_GlyphR', 'T_GlyphRs' # UI design system story 9: core's art for the new kinds
$iconFiles   = 'gear', 'checkbox-on', 'checkbox-off', 'lock', 'warning', 'restart',
               'scope-host', 'scope-client', 'scope-host-plus', 'scope-both', 'scope-unknown',
               'info', 'error', 'dot', 'chevron', 'tick', 'glyph-r', 'glyph-rs'
# Core story 55: the key-hint glyphs (art/glyphs/<file>.png -> Glyphs/T_<file>), a subset of Kenney's Input Prompts.
$glyphDir    = Join-Path $here 'art\glyphs'
# UI design system story 49: every PNG in the folder (the pad glyphs and Kenney's whole keyboard set): CoreGen imports the
# folder, the pak check holds each one, and test/unit/hints_keys_test.lua holds every name theme.lua draws against the folder.
$glyphFiles  = @(Get-ChildItem -LiteralPath $glyphDir -Filter '*.png' | ForEach-Object BaseName | Sort-Object)
$glyphAssets = @($glyphFiles | ForEach-Object { "T_$_" })

# The layout lines of a CoreGen -Layout= file, or of the golden file: every line but blanks and # comments.
function Get-Layout([string] $file) { @(Get-Content $file | Where-Object { $_.Trim() -and -not $_.StartsWith('#') }) }
# Throws when $file's layout differs from the golden file's, naming the first differing lines and $hint.
function Assert-Layout([string] $file, [string] $what, [string] $hint) {
    if (-not (Test-Path $golden)) { throw "No golden layout file at $golden" }
    if (-not (Test-Path $file)) { throw "No layout written for $what ($file)" }
    $want = Get-Layout $golden
    $have = Get-Layout $file
    $diff = @()
    for ($i = 0; $i -lt [math]::Max($want.Count, $have.Count); $i++) {
        $w = if ($i -lt $want.Count) { $want[$i] } else { '(nothing)' }
        $h = if ($i -lt $have.Count) { $have[$i] } else { '(nothing)' }
        if ($w -cne $h) { $diff += "line $($i + 1): want '$w', have '$h'" }
    }
    if ($diff) {
        throw "The layout of $what differs from the golden file $golden ($($diff.Count) lines; full layout: $file):`n  $(($diff | Select-Object -First 12) -join "`n  ")`n$hint"
    }
    Write-Host "   layout of $what = golden ($($want.Count) lines): OK"
}

# Mod Manager v2 story 6: the bytes only the test flavour of main.dll carries (catalog.cpp k_test_marker).
$testMarker = 'NN-CORE-CATALOG-TEST-BUILD-NEVER-PACKAGE'
function Test-HasMarker([string] $file) {
    $bytes = [IO.File]::ReadAllBytes($file)
    [Text.Encoding]::ASCII.GetString($bytes).Contains($testMarker)
}
if ($TestCatalog) { $Steps = @('native') }

if ($Clean) { Remove-Item $out -Recurse -Force -ErrorAction SilentlyContinue }
New-Item -ItemType Directory -Force $logs | Out-Null

$timings = [ordered]@{}
function Step([string] $step, [scriptblock] $body) {
    if ($Steps -notcontains $step) { return }
    Write-Host "== $step"
    $sw = [Diagnostics.Stopwatch]::StartNew()
    & $body
    $timings[$step] = [math]::Round($sw.Elapsed.TotalSeconds, 1)
    Write-Host ("   {0} took {1} s" -f $step, $timings[$step])
}
function Run([string] $log, [string] $exe, [string[]] $argv) {
    & $exe @argv *> (Join-Path $logs $log)
    if ($LASTEXITCODE) {
        Get-Content (Join-Path $logs $log) | Select-String -Pattern 'error|Error|failed|FAILED' | Select-Object -Last 30 | ForEach-Object { Write-Host $_.Line }
        throw "$log failed with exit code $LASTEXITCODE (full log: build/logs/$log)"
    }
}

Step 'native' {
    if (-not $Ue4ssSrc) {
        $Ue4ssSrc = Join-Path $here 'ue4ss-src'
        if (-not (Test-Path $Ue4ssSrc)) {
            $mainRepo = (git -C $here worktree list --porcelain | Select-Object -First 1) -replace '^worktree ', ''
            $Ue4ssSrc = Join-Path $mainRepo 'ue4ss-src'
        }
    }
    $Ue4ssSrc = (Resolve-Path $Ue4ssSrc).Path
    $head = (& git -C $Ue4ssSrc rev-parse HEAD).Trim()
    if ($head -ne $pinned) { throw "$Ue4ssSrc is at $head, not the pinned $pinned" }
    if (-not (Test-Path (Join-Path $Ue4ssSrc 'deps\first\Unreal\CMakeLists.txt'))) { throw "$Ue4ssSrc has no submodules; run git submodule update --init --recursive there" }

    if (-not (Test-Path $vcvars)) { throw "VS 2026 Build Tools not found ($vcvars); see tools/README.md" }
    cmd /c "`"$vcvars`" >nul && set" | ForEach-Object { if ($_ -match '^([^=]+)=(.*)$') { Set-Item "env:$($Matches[1])" $Matches[2] } }
    $cargoBin = Join-Path $env:USERPROFILE '.cargo\bin'
    if ((Test-Path $cargoBin) -and ($env:PATH -notlike "*$cargoBin*")) { $env:PATH = "$cargoBin;$env:PATH" }
    foreach ($tool in 'cl', 'cmake', 'ninja', 'cargo') {
        if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) { throw "$tool is not on PATH; see tools/README.md" }
    }
    $src = Join-Path $here 'native'
    Run 'native-configure.log' cmake @('-S', $src, '-B', $nativeB, '-G', 'Ninja', '-DCMAKE_BUILD_TYPE=Game__Shipping__Win64',
        "-DUE4SS_SRC=$($Ue4ssSrc -replace '\\', '/')", "-DCORE_NAME=$name", "-DCORE_VERSION=$buildVersion")
    if ($TestCatalog) {
        Run 'native-build-test.log' cmake @('--build', $nativeB, '--target', 'CoreNativeCatalogTest')
        $dll = Get-ChildItem $nativeB -Recurse -Filter 'CoreNativeCatalogTest.dll' | Where-Object { $_.FullName -notlike '*\_deps\*' } | Select-Object -First 1
        if (-not $dll) { throw 'CoreNativeCatalogTest.dll was not produced' }
        $testOut = Join-Path $here 'native\build-test'
        New-Item -ItemType Directory -Force $testOut | Out-Null
        $dest = Join-Path $testOut 'main.dll'
        Copy-Item $dll.FullName $dest -Force
        if (-not (Test-HasMarker $dest)) { throw "$dest lacks the test marker $testMarker" }
        Write-Host ("   native/build-test/main.dll {0:N0} bytes (CoreNativeCatalogTest, the test flavour: never package it)" -f $dll.Length)
        & $abiCheck -Dll $dest
        if ($LASTEXITCODE) { throw 'abi-check.ps1 reports imports the shipped UE4SS.dll lacks (CoreNativeCatalogTest)' }
        return
    }
    Run 'native-build.log' cmake @('--build', $nativeB, '--target', 'CoreNative', 'CoreNativeTest', "$($name)Restart", "$($name)RestartTest", "$($name)CatalogTest", "$($name)ImageTest", "$($name)EvacTest", "$($name)PadGlyphTest", "$($name)WeakSerialTest", "$($name)MinimapTest", "$($name)ListDirTest")
    $staged = Join-Path $out 'native-out'
    # Core's DLL (shipped) and core's test-only DLL (test/SkelNative; deploy.ps1 -Test installs it, never packaged).
    foreach ($t in @(@{ Name = 'CoreNative'; Out = 'main.dll' }, @{ Name = 'CoreNativeTest'; Out = 'test\main.dll' })) {
        $dll = Get-ChildItem $nativeB -Recurse -Filter "$($t.Name).dll" | Where-Object { $_.FullName -notlike '*\_deps\*' } | Select-Object -First 1
        if (-not $dll) { throw "$($t.Name).dll was not produced" }
        $dest = Join-Path $staged $t.Out
        New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
        Copy-Item $dll.FullName $dest -Force
        Write-Host ("   {0} {1:N0} bytes ({2})" -f $t.Out, $dll.Length, $t.Name)
        & $abiCheck -Dll $dest
        if ($LASTEXITCODE) { throw "abi-check.ps1 reports imports the shipped UE4SS.dll lacks ($($t.Name))" }
        # UI design system story 30: main.dll's PDB beside it (build/native-out/main.pdb; it stays in the build tree too),
        # so a crash dump of a deployed build can be symbolised (docs/cpp-mods.md). /PDBALTPATH:%_PDB% keeps only its
        # file name in the DLL. Never packaged: the package step refuses any .pdb.
        if ($t.Name -eq 'CoreNative') {
            $pdb = [IO.Path]::ChangeExtension($dll.FullName, '.pdb')
            if (-not (Test-Path $pdb)) { throw "CoreNative.pdb was not produced next to $($dll.FullName)" }
            Copy-Item $pdb (Join-Path $staged 'main.pdb') -Force
            Write-Host ("   main.pdb {0:N0} bytes (CoreNative's symbols: never packaged)" -f (Get-Item $pdb).Length)
            # Story 30, review loop 1: each build's pair also kept under build/symbols/<version>-<first 12 hex of
            # main.dll's SHA-256>/ (main.dll, main.pdb), so a released build's symbols survive later rebuilds. The hash
            # names the exact DLL a dump loaded (docs/cpp-mods.md). Never packaged (build/package is separate).
            $sha = (Get-FileHash -Algorithm SHA256 -LiteralPath $dest).Hash.ToLowerInvariant()
            $symDir = Join-Path $out ("symbols\{0}-{1}" -f $version, $sha.Substring(0, 12))
            New-Item -ItemType Directory -Force $symDir | Out-Null
            Copy-Item $dest (Join-Path $symDir 'main.dll') -Force
            Copy-Item $pdb (Join-Path $symDir 'main.pdb') -Force
            Write-Host ("   symbols kept in build/symbols/{0}" -f (Split-Path $symDir -Leaf))
        }
    }
    # Core story 45: the relaunch helper (shipped as bin/<name>Restart.exe) and its test build (never packaged); Mod Manager
    # v2 story 2: the catalog test exe (never packaged; it may also import WinHTTP and CNG, as main.dll's catalog code does).
    foreach ($t in @(@{ Name = "$($name)Restart"; Out = "bin\$($name)Restart.exe" }, @{ Name = "$($name)RestartTest"; Out = "test\$($name)RestartTest.exe" },
                     @{ Name = "$($name)CatalogTest"; Out = "test\$($name)CatalogTest.exe"; Net = $true },
                     @{ Name = "$($name)ImageTest"; Out = "test\$($name)ImageTest.exe" }, # core story 50
                     @{ Name = "$($name)EvacTest"; Out = "test\$($name)EvacTest.exe" }, # core story 57
                     @{ Name = "$($name)PadGlyphTest"; Out = "test\$($name)PadGlyphTest.exe" }, # core story 58
                     @{ Name = "$($name)WeakSerialTest"; Out = "test\$($name)WeakSerialTest.exe" }, # core story 63
                     @{ Name = "$($name)ListDirTest"; Out = "test\$($name)ListDirTest.exe" }, # core story 67
                     @{ Name = "$($name)MinimapTest"; Out = "test\$($name)MinimapTest.exe" })) { # game update V8.3.6 story 14
        $exe = Get-ChildItem $nativeB -Recurse -Filter "$($t.Name).exe" | Where-Object { $_.FullName -notlike '*\_deps\*' } | Select-Object -First 1
        if (-not $exe) { throw "$($t.Name).exe was not produced" }
        $dest = Join-Path $staged $t.Out
        New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
        Copy-Item $exe.FullName $dest -Force
        Write-Host ("   {0} {1:N0} bytes ({2})" -f $t.Out, $exe.Length, $t.Name)
        # Windows system libraries only (the C runtime is linked in statically): never UE4SS, never anything of ours.
        $deps = @(& dumpbin /nologo /dependents $dest | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '\.dll$' })
        # Mod Manager v2 story 3: the helper applies staged changes and hashes them with Windows CNG (bcrypt).
        $allowed = if ($t.Net) { '^(?i:kernel32|user32|shell32|ole32|advapi32|winhttp|bcrypt|crypt32|api-ms-win-[a-z0-9-]+)\.dll$' } else { '^(?i:kernel32|user32|shell32|ole32|advapi32|bcrypt|api-ms-win-[a-z0-9-]+)\.dll$' }
        $foreign = @($deps | Where-Object { $_ -notmatch $allowed })
        if (-not $deps -or $foreign) { throw "$($t.Name).exe imports $(if ($foreign) { $foreign -join ', ' } else { 'nothing readable' }); only Windows system DLLs are allowed" }
        Write-Host "   $($t.Out) imports: $($deps -join ', ')"
    }
    # Windows Defender scans what ships (main.dll and the helper); a detection refuses the build. Never an exclusion,
    # never an online scanner (story 8).
    # build/logs/defender.txt: one line per scan, written as each result comes in (before any refusal), so a detection's
    # evidence is on record and no earlier build's file survives.
    $defLog = Join-Path $logs 'defender.txt'
    Remove-Item -LiteralPath $defLog -ErrorAction SilentlyContinue
    $scanner = Join-Path $env:ProgramFiles 'Windows Defender\MpCmdRun.exe'
    if (-not (Test-Path -LiteralPath $scanner -PathType Leaf)) { Add-Content $defLog "ERROR scanner not found: $scanner"; throw "Windows Defender's scanner not found: $scanner" }
    $ver = ''
    try {
        $st = Get-MpComputerStatus -ErrorAction Stop
        $ver = " signatures=$($st.AntivirusSignatureVersion) engine=$($st.AMEngineVersion) platform=$($st.AMProductVersion)"
    } catch { }
    foreach ($rel in 'main.dll', "bin\$($name)Restart.exe") {
        $f = Join-Path $staged $rel
        $sha = (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash
        $text = (@(& $scanner -Scan -ScanType 3 -File $f -DisableRemediation 2>&1 | ForEach-Object { "$_".Trim() } | Where-Object { $_ }) -join ' | ')
        $code = $LASTEXITCODE
        $same = (Test-Path -LiteralPath $f -PathType Leaf) -and (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash -eq $sha
        $result = if ($code -eq 2) { "THREAT (MpCmdRun exit 2): $text" } elseif ($code -ne 0) { "FAILED (MpCmdRun exit $code): $text" } elseif (-not $same) { "CHANGED or gone after the scan: $text" } else { 'no threats found' }
        $line = "SCAN $($rel -replace '\\', '/') sha256=$sha result=$result$ver"
        Add-Content $defLog $line
        Write-Host "   defender: $line"
        if ($code -eq 2) { throw "Windows Defender flagged $rel`: $text (story 8: stop, set the story blocked with this evidence; never add an exclusion)" }
        if ($code -ne 0) { throw "Windows Defender's scan of $rel failed (MpCmdRun exit $code): $text" }
        if (-not $same) { throw "$rel is gone or changed after the Windows Defender scan: $text" }
    }
}

Step 'blueprint' {
    # -Name="value" arguments go to the editor verbatim (FParse::Value reads a quoted value whole, so a path with a space
    # works); the standard argument mode would escape the quotes.
    $PSNativeCommandArgumentPassing = 'Legacy'
    $editor   = Join-Path $Engine 'Engine\Binaries\Win64\UnrealEditor-Cmd.exe'
    $buildBat = Join-Path $Engine 'Engine\Build\BatchFiles\Build.bat'
    if (-not (Test-Path $editor)) { throw "UE 5.6 not found at $Engine (pass -Engine)" }
    if (-not (Test-Path $repak)) { throw 'repak not found (tools/README.md)' }
    if ($uproj.Length -gt 140) { Write-Warning "Unreal project path is $($uproj.Length) characters; UBT may hit the 260-character limit" }
    # -NoHotReloadFromIDE: an editor of any project running with Live Coding (UnrealEditor.exe is the engine's, shared by
    # every project) would otherwise refuse this build ("Unable to build while Live Coding is active"); this target is
    # never loaded in such an editor, so there is nothing to hot reload.
    Run 'bp-compile.log' $buildBat @('NuclearNightmareEditor', 'Win64', 'Development', "-Project=$uproj", '-WaitMutex', '-NoHotReloadFromIDE')
    Remove-Item (Join-Path $proj 'Content\Mods') -Recurse -Force -ErrorAction SilentlyContinue
    $layoutGen = Join-Path $logs 'layout-generated.txt'
    Remove-Item $layoutGen -ErrorAction SilentlyContinue
    $noIcon = @($iconFiles | Where-Object { -not (Test-Path (Join-Path $iconDir "$_.png")) })
    if ($noIcon) { throw "Missing icon PNGs in $($iconDir): $($noIcon -join ', ') (art/icons/README.md)" }
    # The folder alone can't say what is missing: core's own fourteen must be there (hints_keys_test.lua holds the key set).
    $coreGlyphs = 'xbox_button_a', 'xbox_button_b', 'xbox_button_x', 'xbox_button_y', 'xbox_lb', 'xbox_rb', 'xbox_dpad',
                  'keyboard_enter', 'keyboard_escape', 'keyboard_x', 'keyboard_y', 'keyboard_q', 'keyboard_e', 'keyboard_arrows'
    $noGlyph = @($coreGlyphs | Where-Object { $glyphFiles -notcontains $_ })
    if ($glyphFiles.Count -lt 100) { throw "art/glyphs holds $($glyphFiles.Count) PNGs; the pad glyphs and Kenney's keyboard set are 100 or more (art/glyphs/README.md)" }
    if ($noGlyph) { throw "Missing glyph PNGs in $($glyphDir): $($noGlyph -join ', ') (art/glyphs/README.md)" }
    Run 'bp-generate.log' $editor @($uproj, '-run=CoreGen', "-CoreName=$name", "-Layout=`"$layoutGen`"", "-IconDir=`"$iconDir`"", "-GlyphDir=`"$glyphDir`"", '-unattended', '-nopause', '-nosplash', '-stdout', '-NoLogTimes')
    Select-String -Path (Join-Path $logs 'bp-generate.log') -Pattern 'ICON /Game' -CaseSensitive | ForEach-Object { Write-Host "   $($_.Line -replace '^.*?ICON', 'ICON')" }
    Select-String -Path (Join-Path $logs 'bp-generate.log') -Pattern 'GLYPH /Game' -CaseSensitive | ForEach-Object { Write-Host "   $($_.Line -replace '^.*?GLYPH', 'GLYPH')" }
    Select-String -Path (Join-Path $logs 'bp-generate.log') -Pattern 'MARKER .*(enum|markers and)' -CaseSensitive | ForEach-Object { Write-Host "   $($_.Line -replace '^.*?MARKER', 'MARKER')" }
    $mapSrc = Join-Path $proj "Content\Mods\$name\Map"
    $want = @($mapAssets | ForEach-Object { "$_.uasset" } | Sort-Object)
    $have = @(Get-ChildItem $mapSrc -File -ErrorAction SilentlyContinue | ForEach-Object Name | Sort-Object)
    if (($have -join '|') -cne ($want -join '|')) { throw "CoreGen wrote $($have -join ', ') under $mapSrc; want exactly $($want -join ', ')" }
    Assert-Layout $layoutGen "the generated markers (/Game/Mods/$name/Map/)" ("The markers' layout is frozen once released (map service story 4): restore it in CoreGenCommandlet.cpp BuildMarkers. " +
        "Only before the first release, and only for an intended change, copy $layoutGen over the golden file, then rebuild with -RefreshTemplate. " +
        "A changed layout also needs unreal/map-floor.ps1 -Raise <version>: maps built before it close the game.")

    # The author template's committed copies (never generated a second time there): rewritten only with -RefreshTemplate.
    $tplHint = "Rewrite them with: build.ps1 -Steps blueprint -RefreshTemplate -Template <the template project>, then commit them in the workspace."
    if (-not (Test-Path (Join-Path $Template 'NuclearNightmare.uproject'))) { throw "No template project at $Template (pass -Template <Unreal project folder>)" }
    $mapDst = Join-Path $Template "Content\Mods\$name\Map"
    if ($RefreshTemplate) {
        Remove-Item $mapDst -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -ItemType Directory -Force $mapDst | Out-Null
        Copy-Item (Join-Path $mapSrc '*.uasset') $mapDst
        Write-Host "   template: -RefreshTemplate wrote the $($want.Count) map files to $mapDst"
    }
    $dstNames = @(Get-ChildItem $mapDst -File -ErrorAction SilentlyContinue | ForEach-Object Name | Sort-Object)
    if (($dstNames -join '|') -cne ($want -join '|')) { throw "The template's $mapDst holds $(if ($dstNames) { $dstNames -join ', ' } else { 'nothing' }); want exactly $($want -join ', '). $tplHint" }
    # Read the copies' layout back in this project: swap them in for the generated files, then swap those back.
    $keep = Join-Path $out 'map-generated'
    Remove-Item $keep -Recurse -Force -ErrorAction SilentlyContinue
    Copy-Item $mapSrc $keep -Recurse
    $layoutTpl = Join-Path $logs 'layout-template.txt'
    Remove-Item $layoutTpl -ErrorAction SilentlyContinue
    try {
        Remove-Item (Join-Path $mapSrc '*') -Force
        Copy-Item (Join-Path $mapDst '*.uasset') $mapSrc
        Run 'bp-layout-template.log' $editor @($uproj, '-run=CoreGen', "-CoreName=$name", '-LayoutOnly', "-Layout=`"$layoutTpl`"", '-unattended', '-nopause', '-nosplash', '-stdout', '-NoLogTimes')
    } finally {
        Remove-Item (Join-Path $mapSrc '*') -Force -ErrorAction SilentlyContinue
        Copy-Item (Join-Path $keep '*') $mapSrc
    }
    Assert-Layout $layoutTpl "the template's copies ($mapDst)" $tplHint
    $cookedRoot = Join-Path $proj 'Saved\Cooked\Windows\NuclearNightmare\Content\Mods'
    Remove-Item $cookedRoot -Recurse -Force -ErrorAction SilentlyContinue
    Run 'bp-cook.log' $editor @($uproj, '-run=cook', '-targetplatform=Windows', '-unversioned', '-unattended', '-nopause', '-nosplash', '-stdout', '-NoLogTimes')
    $cooked = Join-Path $cookedRoot $name
    if (-not (Test-Path $cooked)) { throw "Nothing cooked at $cooked" }
    # Pak paths are relative to the mount point ../../../: stage as NuclearNightmare/Content/Mods/<name>/...
    $stage = Join-Path $out 'bp-stage'
    Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
    $dest = Join-Path $stage "NuclearNightmare\Content\Mods\$name"
    New-Item -ItemType Directory -Force $dest | Out-Null
    Copy-Item "$cooked\*" $dest -Recurse
    # Pack guard: no staged file names a /Game path outside our own folder, and the cooked markers carry no preview.
    function Text($f) { [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($f.FullName)) }
    foreach ($f in Get-ChildItem $stage -Recurse -File) {
        $g = @([regex]::Matches((Text $f), '/Game/[A-Za-z0-9_/\-]+') | ForEach-Object Value | Where-Object { $_ -notlike "/Game/Mods/$name/*" } | Sort-Object -Unique)
        if ($g) { throw "Refusing: the cooked $($f.Name) names /Game paths outside /Game/Mods/$($name): $($g -join ', ')" }
    }
    $cookedMap = Join-Path $dest 'Map'
    foreach ($a in $mapAssets) {
        $files = @(Get-ChildItem $cookedMap -File -Filter "$a.*" -ErrorAction SilentlyContinue)
        if (-not ($files | Where-Object Extension -eq '.uasset')) { throw "$a was not cooked (no $a.uasset under $cookedMap)" }
        if ($a -like 'BP_Marker_*') {
            $t = ($files | ForEach-Object { Text $_ }) -join ''
            # The root (not editor-only) keeps its template DefaultSceneRoot_GEN_VARIABLE; any other template is a slot or the icon.
            $hit = [regex]::Match($t, 'BasicShapes|EngineDebugMaterials|_Preview|EditorResources|\w*(?<!DefaultSceneRoot)_GEN_VARIABLE', 'IgnoreCase')
            if ($hit.Success) { throw "Refusing: the cooked $a names $($hit.Value) (its editor-only preview slots or icon were not stripped)" }
        }
    }
    Write-Host "   $($mapAssets.Count) map assets cooked; no preview or icon, no foreign /Game path: OK"
    $pak = Join-Path $out "$name.pak"
    & $repak pack --version V11 -q $stage $pak
    if ($LASTEXITCODE) { throw 'repak pack failed' }
    $list = @(& $repak list $pak)
    $foreign = @($list | Where-Object { $_ -notlike "NuclearNightmare/Content/Mods/$name/*" })
    if ($foreign) { Remove-Item $pak; throw "Refusing: $name.pak would hold files outside Content/Mods/$($name): $($foreign -join ', ')" }
    $missing = @($mapAssets | Where-Object { $list -notcontains "NuclearNightmare/Content/Mods/$name/Map/$_.uasset" })
    # Core story 24: every icon ($iconAssets; the scope icons since Mod Manager story 12) and every widget, the image's included. Mod Manager story 4: the choice and the slider.
    # Core story 38: the lift (a dragged row's copy). Mod Manager v2 story 4: the text box.
    $missing += @($iconAssets | Where-Object { $list -notcontains "NuclearNightmare/Content/Mods/$name/Icons/$_.uasset" } | ForEach-Object { "Icons/$_" })
    # Core story 55: every key-hint glyph and the tab widget.
    $missing += @($glyphAssets | Where-Object { $list -notcontains "NuclearNightmare/Content/Mods/$name/Glyphs/$_.uasset" } | ForEach-Object { "Glyphs/$_" })
    # Core story 59: the notice bar (and the three icons above).
    # UI design system story 9: the drop-down, its option, the filter line, the badge, progress, the spinner and the tooltip.
    $missing += @('Text', 'Panel', 'Button', 'List', 'Row', 'Lift', 'Screen', 'Image', 'Choice', 'Slider', 'Textbox', 'Tab', 'Notice',
        'Dropdown', 'Option', 'FilterLine', 'Badge', 'Progress', 'Spinner', 'Tooltip' | ForEach-Object { "WBP_$name$_" } |
        Where-Object { $list -notcontains "NuclearNightmare/Content/Mods/$name/$_.uasset" })
    # Core story 22: the replicated host state <name>Net; core story 23: the per-player <name>Presence (a missing class
    # must fail the build).
    $missing += @("$($name)Net", "$($name)Presence" | Where-Object { $list -notcontains "NuclearNightmare/Content/Mods/$name/$_.uasset" })
    # UI design system story 10: core's 15 CommonUI style classes for the game's menu buttons (UI/MenuButton/).
    $menuStyles = foreach ($f in 'Primary', 'Secondary', 'Tab') {
        "BP_$($name)MenuStyle_$f"; "BP_$($name)MenuStyle_$($f)_Focus"
        foreach ($s in 'Normal', 'Active', 'Disabled') { "BP_$($name)MenuText_$($f)_$s" }
    }
    $missing += @($menuStyles | Where-Object { $list -notcontains "NuclearNightmare/Content/Mods/$name/UI/MenuButton/$_.uasset" } | ForEach-Object { "UI/MenuButton/$_" })
    if ($missing) { Remove-Item $pak; throw "Refusing: $name.pak lacks $($missing -join ', ')" }
    Write-Host "   $name.pak:"; $list | ForEach-Object { Write-Host "     $_" }
}

Step 'lua' {
    # Story 75: lua/pkg/map/items.lua (the Item marker's names) is generated from the workspace's item catalogue; CI and a
    # release clone have no workspace and use the committed copy (the workspace's tools/tests/run-items-tests.ps1 runs tools/items/sync-nucleus.ps1 -Check on the committed copy).
    $itemsTool = Find-WorkspaceTool $here 'sync-nucleus.ps1' 'items'
    if ($itemsTool) {
        $io = @(& (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File $itemsTool -Repo $here 2>&1 | ForEach-Object { "$_" })
        if ($LASTEXITCODE -ne 0) { throw "sync-nucleus.ps1 failed: $($io -join ' | ')" }
        $io | ForEach-Object { Write-Host "   $_" }
    }
    $scripts = Join-Path $out 'lua-out\Scripts'
    Remove-Item (Split-Path $scripts) -Recurse -Force -ErrorAction SilentlyContinue
    $pkg = Join-Path $scripts $lower
    New-Item -ItemType Directory -Force $pkg | Out-Null
    Copy-Item (Join-Path $here 'lua\main.lua') $scripts
    Copy-Item (Join-Path $here 'lua\pkg\*.lua') $pkg
    # UI helpers: Scripts/<lowercase name>/ui/*.lua, required as <lowercase name>.ui.<module>
    New-Item -ItemType Directory -Force (Join-Path $pkg 'ui') | Out-Null
    Copy-Item (Join-Path $here 'lua\pkg\ui\*.lua') (Join-Path $pkg 'ui')
    # Core story 60: Scripts/<lowercase name>/ui/game/*.lua (core.ui.game.tabs; CGS story 22: core.ui.game.grid), required as <lowercase name>.ui.game.tabs
    New-Item -ItemType Directory -Force (Join-Path $pkg 'ui\game') | Out-Null
    Copy-Item (Join-Path $here 'lua\pkg\ui\game\*.lua') (Join-Path $pkg 'ui\game')
    # The map service: Scripts/<lowercase name>/map/*.lua, required as <lowercase name>.map.<module>
    New-Item -ItemType Directory -Force (Join-Path $pkg 'map') | Out-Null
    Copy-Item (Join-Path $here 'lua\pkg\map\*.lua') (Join-Path $pkg 'map')
    # The settings service (Mod Manager story 5): Scripts/<lowercase name>/settings/*.lua (store and schema run in core's
    # state, client in each dependent's); json.lua comes with lua/pkg/*.lua above.
    New-Item -ItemType Directory -Force (Join-Path $pkg 'settings') | Out-Null
    Copy-Item (Join-Path $here 'lua\pkg\settings\*.lua') (Join-Path $pkg 'settings')
    # Core story 22 (Net-1): Scripts/<lowercase name>/net/*.lua (state is pure; host runs in core's state, client in
    # each dependent's); modid.lua (the id normalizer) comes with lua/pkg/*.lua above.
    New-Item -ItemType Directory -Force (Join-Path $pkg 'net') | Out-Null
    Copy-Item (Join-Path $here 'lua\pkg\net\*.lua') (Join-Path $pkg 'net')
    # Core story 44: Scripts/<lowercase name>/input/*.lua (service and screen run in core's state; input.lua, the
    # dependent's API and the shared checks, comes with lua/pkg/*.lua above).
    New-Item -ItemType Directory -Force (Join-Path $pkg 'input') | Out-Null
    Copy-Item (Join-Path $here 'lua\pkg\input\*.lua') (Join-Path $pkg 'input')
    # Game update V8.3.3 story 44: Scripts/<lowercase name>/unverified/*.lua (the policy's service and the running game; the
    # pure decision table, unverified.lua, comes with lua/pkg/*.lua above).
    New-Item -ItemType Directory -Force (Join-Path $pkg 'unverified') | Out-Null
    Copy-Item (Join-Path $here 'lua\pkg\unverified\*.lua') (Join-Path $pkg 'unverified')
    # API docs story 2: the LuaLS definitions file mod authors add to their editor (types/generate.ps1 makes it from the annotations):
    # Scripts/<lowercase name>/types/nucleus.d.lua, never loaded by the game.
    . (Join-Path $here 'types\api-tools.ps1')
    if (Find-ApiDocsTools $here) {
        $io = & pwsh -NoProfile -NonInteractive -File (Join-Path $here 'types\generate.ps1') -Check 2>&1
        if ($LASTEXITCODE -ne 0) { throw "lua step: types/nucleus.d.lua is stale or can't be checked (run types/generate.ps1): $($io -join ' | ')" }
    }
    New-Item -ItemType Directory -Force (Join-Path $pkg 'types') | Out-Null
    Copy-Item (Join-Path $here 'types\nucleus.d.lua') (Join-Path $pkg 'types')
    foreach ($f in 'map\items.lua', 'unverified\service.lua', 'unverified\game.lua', 'unverified\prompt.lua', 'ui\game\tabs.lua', 'ui\game\grid.lua', 'ui\game\worldtabs.lua', 'json.lua', 'restart.lua', 'catalog.lua', 'apply.lua', 'pause.lua', 'fs.lua', 'debugstats.lua', 'input.lua', 'input\service.lua', 'input\screen.lua', 'settings\store.lua', 'settings\schema.lua', 'settings\client.lua', 'modid.lua', 'net\state.lua', 'net\host.lua', 'net\client.lua',
                'net\presence.lua', 'net\players.lua', 'net\hostmods.lua', 'types\nucleus.d.lua') {
        if (-not (Test-Path (Join-Path $pkg $f))) { throw "lua step: $f was not staged" }
    }
    Set-Content (Join-Path $pkg 'version.lua') "-- Generated by build.ps1 from mod.json; do not edit.`nreturn { name = `"$name`", version = `"$version`", floor = `"$floor`", mapFloor = `"$mapFloor`" }"
}

Step 'package' {
    $pkgRoot = Join-Path $out 'package'
    Remove-Item $pkgRoot -Recurse -Force -ErrorAction SilentlyContinue
    $modDir = Join-Path $pkgRoot "Mods\$name"
    New-Item -ItemType Directory -Force (Join-Path $modDir 'dlls'), (Join-Path $modDir 'bin'), (Join-Path $modDir 'LICENSES'), (Join-Path $pkgRoot 'LogicMods') | Out-Null
    $parts = @{
        'main.dll'    = Join-Path $out 'native-out\main.dll'
        'helper'      = Join-Path $out "native-out\bin\$($name)Restart.exe"
        'Scripts'     = Join-Path $out 'lua-out\Scripts'
        "$name.pak"   = Join-Path $out "$name.pak"
        'monocypher'  = Join-Path $here 'native\third_party\monocypher-4.0.2\LICENCE.md'
        'miniz'       = Join-Path $here 'native\third_party\miniz-3.0.2\LICENSE'
        'kenney'      = Join-Path $here 'art\glyphs\License.txt'
    }
    foreach ($p in $parts.GetEnumerator()) { if (-not (Test-Path $p.Value)) { throw "Missing $($p.Key) ($($p.Value)); run its build step" } }
    # Mod Manager v2 story 6: the test flavour of main.dll (build.ps1 -TestCatalog) never ships.
    if (Test-HasMarker $parts['main.dll']) { throw "$($parts['main.dll']) is the test flavour of main.dll (it carries $testMarker): rebuild with build.ps1 -Steps native; never package it" }
    Copy-Item (Join-Path $here 'mod.json') $modDir
    Copy-Item $parts['main.dll'] (Join-Path $modDir 'dlls\main.dll')
    Copy-Item $parts['helper'] (Join-Path $modDir "bin\$($name)Restart.exe")
    # Mod Manager v2 story 2: main.dll contains Monocypher; its licence notice ships with it.
    Copy-Item $parts['monocypher'] (Join-Path $modDir 'LICENSES\monocypher.txt')
    # Mod Manager v2 story 5: main.dll contains miniz (inflate and CRC-32); its licence notice ships with it.
    Copy-Item $parts['miniz'] (Join-Path $modDir 'LICENSES\miniz.txt')
    # UI design system story 49: the pak holds Kenney's Input Prompts (CC0, art/glyphs/README.md); Kenney's own licence file is credited next to the others.
    Copy-Item $parts['kenney'] (Join-Path $modDir 'LICENSES\kenney-input-prompts.txt')
    Copy-Item $parts['Scripts'] $modDir -Recurse
    # Release scripts story 2 (dev stamp): when the workspace's tools/release/dev-stamp.ps1 is found, the package's copy of
    # mod.json (never the repo's) and its generated version.lua carry the version the next release will get, plain
    # (a "-dev" suffix would sort below a dependent's ">=" need), plus "devBuild": "<commit>". release.ps1 and verify.ps1
    # refuse a package with devBuild, and CI or a release clone (no workspace) builds unstamped.
    $stamp = $stampTool
    if ($stamp) {
        $stagedJson = Join-Path $modDir 'mod.json'
        $o = @(& (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File $stamp -Repo $here -ModJson $stagedJson 2>&1 | ForEach-Object { "$_" })
        if ($LASTEXITCODE -ne 0) { throw "dev-stamp.ps1 failed: $($o -join ' | ')" }
        $o | ForEach-Object { Write-Host "   $_" }
        $staged = Get-Content $stagedJson -Raw | ConvertFrom-Json
        if ($staged.version -cne $buildVersion) { throw "dev stamp: the package says $($staged.version) but the native part was built as $buildVersion (a tag or [Unreleased] changed during the build); build again" }
        if ($staged.PSObject.Properties.Name -contains 'devBuild') {
            foreach ($vl in Get-ChildItem $modDir -Recurse -Filter 'version.lua') {
                $vt = [IO.File]::ReadAllText($vl.FullName)
                $vn = [regex]::Replace($vt, 'version = "[^"]*"', 'version = "' + $staged.version + '"')
                if ($vn -ceq $vt) { throw "dev stamp: $($vl.FullName) has no version to stamp" }
                [IO.File]::WriteAllText($vl.FullName, $vn)
            }
        }
    }
    Copy-Item $parts["$name.pak"] (Join-Path $pkgRoot 'LogicMods')
    # UI design system story 30: symbols stay beside the build output, never in the package or a release zip.
    $pdbs = @(Get-ChildItem $pkgRoot -Recurse -File -Filter '*.pdb')
    if ($pdbs) { throw "build/package holds a PDB ($($pdbs.FullName -join ', ')); symbols never ship" }
    Get-ChildItem $pkgRoot -Recurse -File | ForEach-Object {
        Write-Host ("   {0,-48} {1,10:N0} bytes" -f $_.FullName.Substring($pkgRoot.Length + 1), $_.Length)
    }
}

Write-Host '== timings (s)'
$timings.GetEnumerator() | ForEach-Object { Write-Host ("   {0,-9} {1}" -f $_.Key, $_.Value) }
