<#
.SYNOPSIS
  Tests core's native catalog code (Mod Manager v2 story 2) through its console test build, without the game and
  without the live catalog.
.DESCRIPTION
  Drives build/native-out/test/<name>CatalogTest.exe (CORE_CATALOG_TEST; build.ps1's native step makes it):
    - the workspace's verify.ps1 fixture runners with -Verifier: tools/release/tests/run-tests.ps1 (every fixture
      decided as verify.ps1 decides it; only trust: embedded cases may show SKIP) and run-fetch-tests.ps1 (every fetch
      scenario over real HTTPS through the local fixture server, https-fixture-server.ps1)
    - the shared mod id cases (tools/release/tests/modid-cases.json) through -ModId (string inputs without a NUL byte;
      the others can't be passed on a command line)
    - -PrintBuiltIns equals verify.ps1's $BuiltInKeys, $BuiltInPrimary, $BuiltInFallback and $RedirectHosts
    - release-file downloads (-Download, the code <Core>_CatalogDownload runs), served by the fixture server: ok (and
      again: already downloaded), a redirect to objects.githubusercontent.com, truncated, grown, one byte changed, a
      redirect to another host, 6 redirects, unknown id or version, a revoked version (either action), an index size
      over 256 MiB, a downloads folder that would pass 512 MiB; after a failure nothing is left in the folder
    - icons (-Icon, what <Core>_CatalogIcon runs; Mod Manager v2 story 12): ok into <sha256>.png with payload cached=false,
      again cached=true without a request, a hash mismatch keeping nothing, a version without an icon ("no icon"), a
      revoked version, an unknown version, and a .png counting toward the 512 MiB folder cap
    - catalogs added by URL (-Added; catalogs-by-url story 3), the fixture catalog (tools/release/tests/fixtures/
      third-party-catalog) over the fixture server: bad URLs refused before any fetch, a preview that keeps nothing, preview
      failures, accept (key-changed refused, then ok: store entry pinned to the key id, copy, state, icon), refresh against
      the pinned key (re-keyed in three ways, serial rollback, unreachable with the verified copy), icon checks (hash, size,
      PNG header), a lookalike of the official name, the 16-entry cap, corrupt stores, remove, and schema 3 on the
      built-in path
    - finished-job lists (-Results, story 78): worker results and synchronous answers kept apart, an issued id that is gone
      answers evicted, a never-issued one unknown, polled worker results go first over the cap
    - bounds: an index nested 65 deep is invalid-index; an unpinned certificate (the fixture server's, without
      -PinCert, so Windows' own checks apply) makes every base unreachable
  Prints ok:/FAIL: lines and exits 1 on any failure. Needs minisign on PATH (winget install jedisct1.minisign) and this
  workspace; under NN_CI=1 it skips (the CI has neither the build nor the workspace). -Workspace names the workspace
  checkout to take the runners and fixtures from (for example a worktree of it); by default the first folder above this
  repo that has tools/launch.ps1.
.EXAMPLE
  pwsh -NoProfile -File native/test/catalog.tests.ps1
#>
param([string] $TestExe, [string] $Minisign, [string] $Workspace)
$ErrorActionPreference = 'Stop'
if ($env:NN_CI -eq '1') { Write-Host 'SKIP: catalog.tests.ps1 needs the native build and the workspace (NN_CI=1)'; exit 0 }
$repo = Split-Path (Split-Path $PSScriptRoot)
$name = (Get-Content (Join-Path $repo 'mod.json') -Raw | ConvertFrom-Json).name
if (-not $TestExe) { $TestExe = Join-Path $repo "build\native-out\test\$($name)CatalogTest.exe" }
if (-not (Test-Path -LiteralPath $TestExe)) { Write-Host "FAIL: $TestExe not found; run build.ps1 -Steps native first"; exit 1 }
$TestExe = (Resolve-Path -LiteralPath $TestExe).Path
$ws = if ($Workspace) { (Resolve-Path -LiteralPath $Workspace).Path } else { $repo }
while ($ws -and -not (Test-Path (Join-Path $ws 'tools\launch.ps1'))) { $ws = Split-Path $ws }
if (-not $ws) { Write-Host 'FAIL: the workspace (with tools/launch.ps1) was not found above this repo'; exit 1 }
$tests = Join-Path $ws 'tools\release\tests'
$verifyPs1 = Join-Path $ws 'tools\release\verify.ps1'
if (-not $Minisign) {
    $cmd = Get-Command minisign -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmd) { Write-Host 'FAIL: minisign not found on PATH (winget install jedisct1.minisign); or pass -Minisign'; exit 1 }
    $Minisign = $cmd.Source
}
$pwsh = (Get-Process -Id $PID).Path

$script:passed = 0; $script:failed = 0
function Ok([bool] $cond, [string] $label, $detail) {
    if ($cond) { $script:passed++; Write-Host "ok:   $label" } else { $script:failed++; Write-Host "FAIL: $label$(if ($null -ne $detail) { " -- $detail" })" }
}
function Run-Exe { $script:out = @(& $TestExe @args 2>&1 | ForEach-Object { "$_" }); $script:code = $LASTEXITCODE }
function Outcome { if ($script:out.Count) { $script:out[0] } else { '' } }
function Has-Line([string] $text) { [bool]($script:out | Where-Object { $_.Contains($text) }) }
function Shown { ($script:out | Select-Object -First 12) -join ' | ' }

$tmp = Join-Path ([IO.Path]::GetTempPath()) "$name-catalog-$PID"
if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
New-Item -ItemType Directory -Force $tmp | Out-Null
$server = $null
try {
    # ---------------------------------------------------------------- verify.ps1's fixture runners
    foreach ($runner in 'run-tests.ps1', 'run-fetch-tests.ps1') {
        $lines = @(& $pwsh -NoProfile -NonInteractive -File (Join-Path $tests $runner) -Verifier $TestExe -Minisign $Minisign 2>&1 | ForEach-Object { "$_" })
        $rc = $LASTEXITCODE
        $fails = @($lines | Where-Object { $_ -like 'FAIL *' })
        $skips = @($lines | Where-Object { $_ -like 'SKIP *' })
        $badSkips = @($skips | Where-Object { $_ -notlike '*(trust: embedded*' })
        $summary = $lines | Where-Object { $_ -match '^\d+/\d+ passed' } | Select-Object -Last 1
        Ok ($rc -eq 0 -and -not $fails -and -not $badSkips) "$runner -Verifier: every case passes ($summary)" "exit $rc; $($fails -join '; ')$($badSkips -join '; ')"
        if ($fails) { $lines | Where-Object { $_ -like '     *' } | Select-Object -First 40 | ForEach-Object { Write-Host "      $_" } }
    }

    # ---------------------------------------------------------------- the mod id normalizer's shared cases
    $cases = (Get-Content (Join-Path $tests 'modid-cases.json') -Raw | ConvertFrom-Json).cases
    $checked = 0; $wrong = @()
    foreach ($c in $cases) {
        if ($c.input -isnot [string] -or $c.input.Contains([char]0)) { continue }
        Run-Exe -ModId $c.input
        $want = if ($null -ne $c.id) { "id: $($c.id)" } else { "error: $($c.error)" }
        if ($script:out[0] -cne $want) { $wrong += "$($c.name): got '$($script:out[0])', want '$want'" }
        $checked++
    }
    Ok ($checked -ge 35 -and -not $wrong) "modid-cases.json: $checked string cases normalize as in verify.ps1" ($wrong -join '; ')

    # ---------------------------------------------------------------- built-ins equal verify.ps1's
    $src = Get-Content -LiteralPath $verifyPs1 -Raw
    $want = @()
    foreach ($m in [regex]::Matches($src, "(?m)^\s*@\{ role = '([a-z]+)'; name = '([^']+)'; key = '([^']+)' \}")) { $want += "key: $($m.Groups[1].Value) $($m.Groups[2].Value) $($m.Groups[3].Value)" }
    $want += 'primary: ' + [regex]::Match($src, "(?m)^\`$BuiltInPrimary = '([^']+)'").Groups[1].Value
    $want += 'fallback: ' + [regex]::Match($src, "(?m)^\`$BuiltInFallback = '([^']+)'").Groups[1].Value
    foreach ($h in ([regex]::Match($src, "(?m)^\`$RedirectHosts = (.+)$").Groups[1].Value -split ',')) { $want += "redirect: $($h.Trim().Trim("'"))" }
    Run-Exe -PrintBuiltIns
    Ok (($script:out -join "`n") -ceq ($want -join "`n") -and $want.Count -eq 8) 'built-in keys, endpoints and redirect hosts equal verify.ps1''s' "got [$($script:out -join ', ')] want [$($want -join ', ')]"

    # ---------------------------------------------------------------- keys, a signed catalog, the fixture server
    $keys = @{}
    foreach ($role in 'release', 'backup', 'revoke') {
        $pub = Join-Path $tmp "$role.pub"; $sec = Join-Path $tmp "$role.key"
        $null = & $Minisign -G -W -p $pub -s $sec 2>&1
        if ($LASTEXITCODE) { throw "minisign -G failed for $role" }
        $keys[$role] = @{ Pub = (Get-Content $pub)[1].Trim(); Sec = $sec }
    }
    $trustFile = Join-Path $tmp 'trusted-keys.json'
    ConvertTo-Json @(foreach ($role in 'release', 'backup', 'revoke') { [ordered]@{ role = $role; name = "fixture-$role"; key = $keys[$role].Pub } }) |
        Set-Content -LiteralPath $trustFile -Encoding utf8NoBOM
    function Sign([string] $file, [string] $role) {
        $o = & $Minisign -S -s $keys[$role].Sec -m $file -t 'catalog.tests' 2>&1
        if ($LASTEXITCODE) { throw "minisign -S failed: $o" }
    }
    $bytes = [byte[]]::new(8192)
    for ($i = 0; $i -lt $bytes.Length; $i++) { $bytes[$i] = ($i * 7) % 251 }
    $sha = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
    $site = Join-Path $tmp 'site'
    New-Item -ItemType Directory -Force $site | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $site 'ok.zip'), $bytes)
    [IO.File]::WriteAllBytes((Join-Path $site 'short.zip'), $bytes[0..($bytes.Length - 2)])
    [IO.File]::WriteAllBytes((Join-Path $site 'long.zip'), [byte[]]($bytes + [byte]0))
    $flip = [byte[]]$bytes.Clone(); $flip[4000] = $flip[4000] -bxor 0xFF
    [IO.File]::WriteAllBytes((Join-Path $site 'flip.zip'), $flip)
    $repo2 = 'NuclearNightmare-Community/markers'
    # Mod Manager v2 story 12: icon bytes (the native never decodes them; any bytes do) and one byte changed.
    $iconBytes = [byte[]]::new(1500)
    for ($i = 0; $i -lt $iconBytes.Length; $i++) { $iconBytes[$i] = ($i * 13 + 5) % 251 }
    $iconSha = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($iconBytes)).ToLowerInvariant()
    [IO.File]::WriteAllBytes((Join-Path $site 'icon.png'), $iconBytes)
    $iconFlip = [byte[]]$iconBytes.Clone(); $iconFlip[700] = $iconFlip[700] -bxor 0xFF
    [IO.File]::WriteAllBytes((Join-Path $site 'icon-flip.png'), $iconFlip)
    function Ver([string] $v, [long] $size = $bytes.Length, [string] $sha256 = $sha, [switch] $Icon) {
        $o = [ordered]@{ version = $v; scope = 'client'; url = "https://github.com/$repo2/releases/download/v$v/markers-$v.zip"; sha256 = $sha256; size = $size; published = '2026-11-20T10:00:00Z' }
        if ($Icon) { $o.icon = [ordered]@{ url = "https://github.com/$repo2/releases/download/v$v/icon.png"; sha256 = $iconSha.ToUpperInvariant(); size = $iconBytes.Length } }
        $o
    }
    $versions = @((Ver '0.1.0'), (Ver '0.1.1'), (Ver '0.1.2'), (Ver '0.1.3'), (Ver '0.1.4'), (Ver '0.1.5'), (Ver '0.1.6'), (Ver '0.1.7'), (Ver '0.1.8'), (Ver '0.1.9'), (Ver '0.2.0' -size 300MB), (Ver '0.3.0' -Icon), (Ver '0.3.1'),
                  (Ver '0.4.0' -Icon), (Ver '0.4.1' -Icon))
    $ix = [ordered]@{ schema = 2; serial = 5; issued = '2026-11-20T10:00:00Z'; packages = @([ordered]@{
                id = 'nuclearnightmare-community.markers'; name = 'Markers'; description = 'Shared map markers.'; categories = @('qol'); kind = 'mod'
                publisher = 'NuclearNightmare-Community'; repo = $repo2; versions = $versions }) }
    $ixFile = Join-Path $tmp 'index.json'
    $ix | ConvertTo-Json -Depth 16 | Set-Content -LiteralPath $ixFile -Encoding utf8NoBOM
    Sign $ixFile 'release'
    $rv = [ordered]@{ schema = 1; serial = 1; issued = '2026-11-20T10:00:00Z'; revoked = @(
            [ordered]@{ id = 'NuclearNightmare-Community.Markers'; version = '0.3.0'; sha256 = $sha.ToUpperInvariant(); reason = 'crash on map load'; action = 'disable' },
            [ordered]@{ id = 'nuclearnightmare-community.markers'; version = '0.3.1'; sha256 = $sha; reason = 'bad build'; action = 'block' }) }
    $rvFile = Join-Path $tmp 'revoked.json'
    $rv | ConvertTo-Json -Depth 16 | Set-Content -LiteralPath $rvFile -Encoding utf8NoBOM
    Sign $rvFile 'revoke'

    $gh = "https://github.com/$repo2/releases/download"
    $obj = 'https://objects.githubusercontent.com/x'
    $map = [ordered]@{
        "$gh/v0.1.0/markers-0.1.0.zip" = @{ status = 200; file = 'site/ok.zip' }
        "$gh/v0.1.1/markers-0.1.1.zip" = @{ status = 302; location = "$obj/m011" }
        "$obj/m011"                    = @{ status = 200; file = 'site/ok.zip' }
        "$gh/v0.1.2/markers-0.1.2.zip" = @{ status = 200; file = 'site/short.zip' }
        "$gh/v0.1.3/markers-0.1.3.zip" = @{ status = 200; file = 'site/long.zip' }
        "$gh/v0.1.4/markers-0.1.4.zip" = @{ status = 200; file = 'site/flip.zip' }
        "$gh/v0.1.5/markers-0.1.5.zip" = @{ status = 302; location = 'https://evil.example/m.zip' }
        'https://evil.example/m.zip'   = @{ status = 200; file = 'site/ok.zip' }
        "$gh/v0.1.6/markers-0.1.6.zip" = @{ status = 302; location = "$obj/r1" }
        "$gh/v0.1.7/markers-0.1.7.zip" = @{ status = 503 }
    }
    # 0.1.6: exactly 6 redirects (gh, r1..r5); 0.1.8: exactly 5 (gh, s1..s4), the most that is followed.
    for ($i = 1; $i -le 5; $i++) { $map["$obj/r$i"] = @{ status = 302; location = "$obj/r$($i + 1)" } }
    $map["$obj/r6"] = @{ status = 200; file = 'site/ok.zip' }
    $map["$gh/v0.1.8/markers-0.1.8.zip"] = @{ status = 302; location = "$obj/s1" }
    for ($i = 1; $i -le 4; $i++) { $map["$obj/s$i"] = @{ status = 302; location = "$obj/s$($i + 1)" } }
    $map["$obj/s5"] = @{ status = 200; file = 'site/ok.zip' }
    # Mod Manager v2 story 12: 0.4.0's icon is served right, 0.4.1's with one byte changed.
    $map["$gh/v0.4.0/icon.png"] = @{ status = 200; file = 'site/icon.png' }
    $map["$gh/v0.4.1/icon.png"] = @{ status = 200; file = 'site/icon-flip.png' }
    $map["$gh/v0.3.0/icon.png"] = @{ status = 200; file = 'site/icon.png' }
    # 0.1.9: the release host answers 429 Retry-After 120.
    $map["$gh/v0.1.9/markers-0.1.9.zip"] = @{ status = 429; retryAfter = 120 }
    $mapFile = Join-Path $tmp 'map.json'
    $map | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $mapFile -Encoding utf8NoBOM
    $control = Join-Path $tmp 'control.txt'
    Set-Content -LiteralPath $control -Value $mapFile -Encoding utf8NoBOM
    $serverLog = Join-Path $tmp 'server.log'
    $server = Start-Process $pwsh -PassThru -WindowStyle Hidden -RedirectStandardOutput $serverLog -RedirectStandardError (Join-Path $tmp 'server.err') -ArgumentList @(
        '-NoProfile', '-NonInteractive', '-File', (Join-Path $tests 'https-fixture-server.ps1'), '-ControlFile', $control, '-ParentPid', $PID)
    $port = $null; $cert = $null
    $deadline = [datetime]::UtcNow.AddSeconds(60)
    while (-not ($port -and $cert)) {
        if ([datetime]::UtcNow -gt $deadline -or $server.HasExited) { throw "the fixture server did not start: $(Get-Content $serverLog -Raw -ErrorAction SilentlyContinue)" }
        Start-Sleep -Milliseconds 200
        foreach ($l in @(Get-Content -LiteralPath $serverLog -ErrorAction SilentlyContinue)) {
            if ($l -match '^port: (\d+)$') { $port = $Matches[1] }
            if ($l -match '^cert: ([0-9a-f]{64})$') { $cert = $Matches[1] }
        }
    }
    $net = @('-Proxy', "127.0.0.1:$port", '-PinCert', $cert, '-TrustedKeys', $trustFile)

    # ---------------------------------------------------------------- downloads
    $dl = Join-Path $tmp 'downloads'
    function Download([string] $version, [string] $id = 'nuclearnightmare-community.markers', [string] $folder = $dl, [string] $state) {
        $extra = if ($state) { @('-StateFile', $state) } else { @() }
        Run-Exe -Download -Index $ixFile -Revoked $rvFile -Id $id -Version $version -OutDir $folder @net @extra
    }
    function Payload { $l = $script:out | Where-Object { $_.StartsWith('payload: ') } | Select-Object -First 1; if ($l) { $l.Substring(9) | ConvertFrom-Json -AsHashtable } }
    function Left([string] $folder = $dl) { @(Get-ChildItem -LiteralPath $folder -Force -ErrorAction SilentlyContinue | ForEach-Object Name) }
    $final = "$sha.zip"

    Download '0.1.0'
    $file = Join-Path $dl $final
    Ok ((Outcome) -eq 'outcome: ok' -and $script:code -eq 0 -and (Has-Line "file: $file") -and (Test-Path -LiteralPath $file) -and
        ((Get-FileHash -LiteralPath $file).Hash -eq $sha.ToUpperInvariant()) -and (Left).Count -eq 1) 'download ok: <sha256>.zip in the folder, its hash the index''s' (Shown)
    $pl = Payload
    Ok ($pl -and $pl.Count -eq 5 -and $pl.id -ceq 'nuclearnightmare-community.markers' -and $pl.version -ceq '0.1.0' -and $pl.sha256 -ceq $sha -and $pl.size -eq $bytes.Length -and
        $pl.file -ceq $file) 'download ok: payload {id, version, sha256, size, file}' (Shown)
    Download '0.1.0'
    Ok ((Outcome) -eq 'outcome: ok' -and (Has-Line 'already downloaded')) 'download again: the verified file is kept, nothing fetched' (Shown)
    # A file already in place that is not the index's (one byte changed, same size; truncated) is fetched again, never reused.
    foreach ($c in @(@{ what = 'one byte changed, same size'; bytes = { $b = [byte[]]$bytes.Clone(); $b[100] = $b[100] -bxor 0xFF; $b } },
                     @{ what = 'truncated'; bytes = { [byte[]]$bytes[0..($bytes.Length - 2)] } })) {
        [IO.File]::WriteAllBytes($file, (& $c.bytes))
        Download '0.1.0'
        Ok ((Outcome) -eq 'outcome: ok' -and -not (Has-Line 'already downloaded') -and ((Get-FileHash -LiteralPath $file).Hash -eq $sha.ToUpperInvariant()) -and (Left).Count -eq 1) "download over a wrong file in place ($($c.what)): fetched again, its hash the index's" (Shown)
    }
    Remove-Item -LiteralPath $file
    Download '0.1.1'
    Ok ((Outcome) -eq 'outcome: ok' -and (Test-Path -LiteralPath $file)) 'download through a redirect to objects.githubusercontent.com: ok' (Shown)
    Remove-Item -LiteralPath $file
    foreach ($c in @(@{ v = '0.1.2'; want = 'size-mismatch'; text = 'is 8191 bytes; the index says 8192'; what = 'truncated' },
                     @{ v = '0.1.3'; want = 'size-mismatch'; text = 'is more than 8192 bytes'; what = 'grown by a byte' },
                     @{ v = '0.1.4'; want = 'hash-mismatch'; text = "the index says $sha"; what = 'one byte changed' },
                     @{ v = '0.1.5'; want = 'url-not-allowed'; text = 'to https://evil.example/m.zip is not allowed'; what = 'redirect to another host' },
                     @{ v = '0.1.6'; want = 'unreachable'; text = 'more than 5 redirects'; what = '6 redirects' },
                     @{ v = '0.1.7'; want = 'unreachable'; text = 'HTTP 503'; what = 'HTTP 503' })) {
        Download $c.v
        $left = Left
        $pl = Payload
        Ok ((Outcome) -eq "outcome: $($c.want)" -and $script:code -eq 1 -and (Has-Line $c.text) -and $left.Count -eq 0 -and $pl -and $pl.Count -eq 2 -and $pl.version -ceq $c.v) "download $($c.what): $($c.want), nothing left in the folder, payload {id, version}" "$(Shown); left: $($left -join ', ')"
    }
    Download '0.1.8'
    Ok ((Outcome) -eq 'outcome: ok' -and (Test-Path -LiteralPath $file)) 'download through exactly 5 redirects: ok' (Shown)
    Remove-Item -LiteralPath $file
    # Back-off on the release host, under -StateFile (core's state.json): saved, then the next download is refused unasked.
    $boState = Join-Path $tmp 'bo\state.json'
    $url9 = "$gh/v0.1.9/markers-0.1.9.zip"
    Download '0.1.9' -state $boState
    $bo = if (Test-Path $boState) { (Get-Content $boState -Raw | ConvertFrom-Json -AsHashtable).backoff } else { $null }
    Ok ((Outcome) -eq 'outcome: unreachable' -and (Has-Line 'HTTP 429') -and (Has-Line 'github.com backed off until') -and $bo -and $bo.ContainsKey('github.com')) 'release host 429 Retry-After: unreachable, github.com backed off in the state file' (Shown)
    $seen = @(Get-Content $serverLog | Where-Object { $_.Contains($url9) }).Count
    Download '0.1.9' -state $boState
    $seen2 = @(Get-Content $serverLog | Where-Object { $_.Contains($url9) }).Count
    Ok ((Outcome) -eq 'outcome: unreachable' -and (Has-Line 'github.com is backed off until') -and $seen -eq 1 -and $seen2 -eq 1) 'a second download while backed off: refused without a request' "$(Shown); requests $seen, $seen2"
    Download '9.9.9'
    Ok ((Outcome) -eq 'outcome: refused' -and (Has-Line 'message: not in the catalog')) 'download of an unknown version: refused, not in the catalog' (Shown)
    Download '0.1.0' 'nuclearnightmare-community.other'
    Ok ((Outcome) -eq 'outcome: refused' -and (Has-Line 'message: not in the catalog')) 'download of an unknown id: refused, not in the catalog' (Shown)
    Download '0.3.0' 'GitHub.com/NuclearNightmare-Community.Markers'
    $pl = Payload
    Ok ((Outcome) -eq 'outcome: revoked' -and (Has-Line 'is revoked (disable): crash on map load') -and (Left).Count -eq 0 -and $pl -and $pl.Count -eq 2 -and
        $pl.id -ceq 'nuclearnightmare-community.markers' -and $pl.version -ceq '0.3.0') 'download of a revoked version (disable, id in another form): revoked, nothing fetched, payload {id, version}' (Shown)
    Download '0.3.1'
    Ok ((Outcome) -eq 'outcome: revoked' -and (Has-Line 'is revoked (block): bad build')) 'download of a revoked version (block): revoked' (Shown)
    Download '0.2.0'
    Ok ((Outcome) -eq 'outcome: refused' -and (Has-Line 'message: too large')) 'download of an index size over 256 MiB: refused, too large' (Shown)
    $full = Join-Path $tmp 'full'
    New-Item -ItemType Directory -Force $full | Out-Null
    $fs = [IO.File]::Create((Join-Path $full 'other.zip')); $fs.SetLength(512MB - 4096); $fs.Dispose()
    Download '0.1.0' -folder $full
    Ok ((Outcome) -eq 'outcome: refused' -and (Has-Line 'message: downloads folder full')) 'download that would pass 512 MiB in the folder: refused, downloads folder full' (Shown)
    Remove-Item -LiteralPath (Join-Path $full 'other.zip')
    # An interrupted download's leftover .part-* file doesn't count toward the cap, and the download removes it.
    $fs = [IO.File]::Create((Join-Path $full '.part-deadbeef')); $fs.SetLength(600MB); $fs.Dispose()
    Download '0.1.0' -folder $full
    Ok ((Outcome) -eq 'outcome: ok' -and -not (Test-Path -LiteralPath (Join-Path $full '.part-deadbeef'))) 'the same download once the folder has room (a 600 MiB .part-* leftover not counted): ok, leftover removed' (Shown)
    Run-Exe -Download -Index $ixFile -Id 'nucleus' -Version '0.1.0' -OutDir $dl @net
    Ok ((Outcome) -eq 'outcome: error' -and (Has-Line 'an id needs a namespace')) 'download with an id the normalizer refuses: error' (Shown)

    # ---------------------------------------------------------------- icons (Mod Manager v2 story 12)
    $idl = Join-Path $tmp 'icons'
    function Icon([string] $version, [string] $folder = $idl) {
        Run-Exe -Icon -Index $ixFile -Revoked $rvFile -Id 'nuclearnightmare-community.markers' -Version $version -OutDir $folder @net
    }
    $iconFile = Join-Path $idl "$iconSha.png"
    $iconUrl = "$gh/v0.4.0/icon.png"
    Icon '0.4.0'
    $pl = Payload
    Ok ((Outcome) -eq 'outcome: ok' -and $script:code -eq 0 -and (Has-Line "file: $iconFile") -and (Test-Path -LiteralPath $iconFile) -and
        ((Get-FileHash -LiteralPath $iconFile).Hash -eq $iconSha.ToUpperInvariant()) -and (Left $idl).Count -eq 1 -and (Has-Line 'message: icon of package nuclearnightmare-community.markers 0.4.0 downloaded')) 'icon ok: <sha256>.png (lower case) in the folder, its hash the index''s' (Shown)
    Ok ($pl -and $pl.Count -eq 6 -and $pl.sha256 -ceq $iconSha -and $pl.size -eq $iconBytes.Length -and $pl.file -ceq $iconFile -and $pl.cached -eq $false) 'icon ok: payload {id, version, sha256, size, file, cached=false}' (Shown)
    $seen = @(Get-Content $serverLog | Where-Object { $_.Contains($iconUrl) }).Count
    Icon '0.4.0'
    $pl = Payload
    $seen2 = @(Get-Content $serverLog | Where-Object { $_.Contains($iconUrl) }).Count
    Ok ((Outcome) -eq 'outcome: ok' -and (Has-Line 'cached: true') -and $pl -and $pl.cached -eq $true -and $pl.file -ceq $iconFile -and $seen -ge 1 -and $seen2 -eq $seen) 'icon again: a cached hit, ok with cached=true and no request' "$(Shown); requests $seen, $seen2"
    # A cached file that is not the index's (one byte changed) is fetched again, never answered as cached.
    [IO.File]::WriteAllBytes($iconFile, $iconFlip)
    Icon '0.4.0'
    $pl = Payload
    Ok ((Outcome) -eq 'outcome: ok' -and -not (Has-Line 'cached: true') -and $pl.cached -eq $false -and ((Get-FileHash -LiteralPath $iconFile).Hash -eq $iconSha.ToUpperInvariant())) 'icon over a wrong file in place: fetched again (cached=false), its hash the index''s' (Shown)
    Remove-Item -LiteralPath $iconFile
    Icon '0.4.1'
    $pl = Payload
    Ok ((Outcome) -eq 'outcome: hash-mismatch' -and (Has-Line "icon of package nuclearnightmare-community.markers 0.4.1 has SHA-256") -and (Left $idl).Count -eq 0 -and $pl.Count -eq 2) 'icon with one byte changed: hash-mismatch, nothing left in the folder, payload {id, version}' "$(Shown); left: $((Left $idl) -join ', ')"
    Icon '0.1.0'
    Ok ((Outcome) -eq 'outcome: refused' -and (Has-Line 'message: no icon')) 'icon of a version without one: refused, no icon' (Shown)
    Icon '9.9.9'
    Ok ((Outcome) -eq 'outcome: refused' -and (Has-Line 'message: not in the catalog')) 'icon of an unknown version: refused, not in the catalog' (Shown)
    Icon '0.3.0'
    $pl = Payload
    Ok ((Outcome) -eq 'outcome: revoked' -and (Has-Line 'is revoked (disable): crash on map load') -and (Left $idl).Count -eq 0 -and $pl -and $pl.Count -eq 2 -and -not $pl.ContainsKey('cached')) 'icon of a revoked version: revoked, nothing fetched, payload {id, version}' (Shown)
    # A file of another size in place is never hashed as cached: fetched again.
    Icon '0.4.0'
    [IO.File]::WriteAllBytes($iconFile, [byte[]]::new($iconBytes.Length + 10))
    Icon '0.4.0'
    $pl = Payload
    Ok ((Outcome) -eq 'outcome: ok' -and $pl.cached -eq $false -and ((Get-FileHash -LiteralPath $iconFile).Hash -eq $iconSha.ToUpperInvariant())) 'icon over a file of another size in place: fetched (cached=false)' (Shown)
    Icon '0.4.0'
    $pl = Payload
    Ok ((Outcome) -eq 'outcome: ok' -and $pl.cached -eq $true -and $pl.Count -eq 6) 'icon cached again: payload cached=true (the shared finished-job answer)' (Shown)
    Remove-Item -LiteralPath $iconFile
    # The .png counts toward the 512 MiB cap: room for the zip alone, but not with a 2000-byte icon already there.
    $capd = Join-Path $tmp 'cap'
    New-Item -ItemType Directory -Force $capd | Out-Null
    $fs = [IO.File]::Create((Join-Path $capd 'other.zip')); $fs.SetLength(512MB - $bytes.Length - 1000); $fs.Dispose()
    [IO.File]::WriteAllBytes((Join-Path $capd "$('0' * 64).png"), [byte[]]::new(2000))
    Download '0.1.0' -folder $capd
    Ok ((Outcome) -eq 'outcome: refused' -and (Has-Line 'message: downloads folder full')) 'a .png in the folder counts toward the 512 MiB cap: downloads folder full' (Shown)
    $capi = Join-Path $tmp 'cap-icon'
    New-Item -ItemType Directory -Force $capi | Out-Null
    $fs = [IO.File]::Create((Join-Path $capi 'other.zip')); $fs.SetLength(512MB - 1000); $fs.Dispose()
    Icon '0.4.0' -folder $capi
    Ok ((Outcome) -eq 'outcome: refused' -and (Has-Line 'message: downloads folder full')) 'an icon that would pass 512 MiB in the folder: refused, downloads folder full' (Shown)
    Remove-Item -LiteralPath (Join-Path $capd "$('0' * 64).png")
    Download '0.1.0' -folder $capd
    Ok ((Outcome) -eq 'outcome: ok') 'the same download without the .png: ok (control)' (Shown)

    # ---------------------------------------------------------------- catalogs added by URL (catalogs-by-url story 3)
    # The fixture catalog (tools/release/tests/fixtures/third-party-catalog: schema 3, its key's secret half committed on
    # purpose) served over the fixture server at https://catalogs.example/fixture/, in variants made and signed here.
    $fix = Join-Path $ws 'tools\release\tests\fixtures\third-party-catalog'
    $fixKey = Join-Path $fix 'owner\catalog.key'
    $fixPub = (Get-Content (Join-Path $fix 'owner\catalog.pub'))[1].Trim()
    # The key id as the verifier prints it (bytes 2-9 of the key in file order, index-format.md); the .pub comment's
    # FCB058D4CEA6B37E is the same 8 bytes reversed, which minisign shows.
    $fixId = '7EB3A6CED458B0FC'
    $base = 'https://catalogs.example/fixture/'
    $pubB = Join-Path $tmp 'other.pub'; $secB = Join-Path $tmp 'other.key'
    $null = & $Minisign -G -W -p $pubB -s $secB 2>&1
    $otherPub = (Get-Content $pubB)[1].Trim()
    $tp = Join-Path $tmp 'tp'
    function New-Hosted([string] $name, [scriptblock] $edit, [string] $signKey = $fixKey) {
        $d = Join-Path $tp $name
        New-Item -ItemType Directory -Force $d | Out-Null
        Copy-Item -Path (Join-Path $fix 'hosted\*') -Destination $d -Recurse
        if ($edit) {
            $ixp = Join-Path $d 'index.json'
            $j = Get-Content $ixp -Raw | ConvertFrom-Json -AsHashtable -Depth 32
            & $edit $j $d
            ($j | ConvertTo-Json -Depth 32) | Set-Content -LiteralPath $ixp -Encoding utf8NoBOM -NoNewline
            Remove-Item -LiteralPath "$ixp.minisig" -ErrorAction SilentlyContinue
            # The revoked list is signed by the same key, so a catalog re-signed with another key is whole.
            foreach ($f in 'index.json', 'revoked.json') {
                Remove-Item -LiteralPath (Join-Path $d "$f.minisig") -ErrorAction SilentlyContinue
                $o = & $Minisign -S -s $signKey -m (Join-Path $d $f) -t 'catalog.tests' 2>&1
                if ($LASTEXITCODE) { throw "minisign -S failed: $o" }
            }
        }
        $d
    }
    # Serves a hosted folder at $base (nothing else: any other URL is dropped, a network error).
    function Serve([string] $name, [string] $baseUrl = $base, [switch] $IconRedirect) {
        $m = [ordered]@{}
        foreach ($f in 'index.json', 'index.json.minisig', 'revoked.json', 'revoked.json.minisig', 'icon.png') {
            if (Test-Path -LiteralPath (Join-Path $tp "$name\$f")) { $m["$baseUrl$f"] = @{ status = 200; file = "tp/$name/$f" } }
        }
        if ($IconRedirect) { $m["${baseUrl}icon.png"] = @{ status = 302; location = 'https://evil.example/i.png' } }
        $mf = Join-Path $tmp "map-$name.json"
        $m | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $mf -Encoding utf8NoBOM
        Set-Content -LiteralPath $control -Value $mf -Encoding utf8NoBOM
    }
    function ServeNothing { $mf = Join-Path $tmp 'map-none.json'; '{}' | Set-Content -LiteralPath $mf -Encoding utf8NoBOM; Set-Content -LiteralPath $control -Value $mf -Encoding utf8NoBOM }
    $null = New-Hosted 'good' $null
    function Added([string] $mode, [string] $dd, [string[]] $more = @()) { Run-Exe -Added $mode -DataDir $dd @more @net }
    function Files([string] $dd) { @(if (Test-Path -LiteralPath $dd) { Get-ChildItem -LiteralPath $dd -Recurse -Force -File | ForEach-Object FullName }) }
    $ad = Join-Path $tmp 'added1'
    $fixUrl = "${base}index.json"
    $icoSha = (Get-FileHash -LiteralPath (Join-Path $fix 'hosted\icon.png')).Hash.ToLowerInvariant()

    # Refused before any fetch.
    Serve 'good'
    $seen0 = @(Get-Content $serverLog | Where-Object { $_.Contains('catalogs.example') }).Count
    foreach ($c in @(@{ n = 'http'; u = 'http://catalogs.example/fixture/' }, @{ n = 'no host'; u = 'https:///fixture/' }, @{ n = 'user info'; u = 'https://me@catalogs.example/fixture/' },
                     @{ n = 'query'; u = 'https://catalogs.example/fixture/?a=1' }, @{ n = 'fragment'; u = 'https://catalogs.example/fixture/#x' }, @{ n = 'over 256 bytes'; u = ('https://catalogs.example/' + ('a' * 260) + '/') },
                     @{ n = 'a space'; u = 'https://catalogs.example/fix ture/' }, @{ n = 'the official URL'; u = 'https://nuclearnightmare-community.github.io/catalog/index.json' },
                     @{ n = 'the official release URL'; u = 'https://github.com/NuclearNightmare-Community/catalog/releases/download/catalog/' }, @{ n = 'ftp'; u = 'ftp://catalogs.example/' })) {
        Added 'preview' $ad @('-Url', $c.u)
        Ok ((Outcome) -eq 'outcome: refused' -and (Has-Line 'message: bad url: ') -and (Files $ad).Count -eq 0) "added: preview of a URL with $($c.n) is refused before any fetch, nothing on disk" (Shown)
    }
    $seen1 = @(Get-Content $serverLog | Where-Object { $_.Contains('catalogs.example') }).Count
    Ok ($seen1 -eq $seen0) 'added: the refused URLs made no request at all' "requests $seen0 -> $seen1"

    # Preview: nothing is kept.
    Added 'preview' $ad @('-Url', $fixUrl)
    $pl = Payload
    Ok ((Outcome) -eq 'outcome: ok' -and $pl -and $pl.name -ceq 'Fixture Mods' -and $pl.owner -ceq 'Fixture Owner' -and $pl.key -ceq $fixPub -and $pl.fingerprint -ceq $fixId -and $pl.serial -eq 1 -and
        $pl.packages -eq 2 -and $pl.icon.size -eq 73 -and $pl.icon.width -eq 64 -and $pl.url -ceq $base) 'added: preview of the fixture catalog: name, owner, key, fingerprint, serial, packages, icon summary' (Shown)
    Ok ((Files $ad).Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $ad 'catalogs\.preview-*'))) 'added: a preview leaves nothing on disk' ((Files $ad) -join ', ')
    Added 'preview' $ad @('-Url', "${base}index.json")
    Ok ((Outcome) -eq 'outcome: ok') 'added: a pasted .../index.json names the same folder' (Shown)

    # Preview failures: nothing kept.
    ServeNothing
    Added 'preview' $ad @('-Url', $fixUrl)
    Ok ((Outcome) -eq 'outcome: unreachable' -and (Files $ad).Count -eq 0) 'added: preview of an unreachable URL: unreachable, nothing kept' (Shown)
    foreach ($c in @(
            @{ n = 'a schema 2 index'; want = 'invalid-index'; text = 'catalog block'; edit = { param($j) $j.schema = 2; $j.Remove('catalog') } },
            @{ n = 'a schema 3 index without a block'; want = 'invalid-index'; text = 'catalog block'; edit = { param($j) $j.Remove('catalog') } },
            @{ n = 'a bad block (name with a bidi override)'; want = 'invalid-index'; text = 'catalog.name'; edit = { param($j) $j.catalog.name = "Fixture$([char]0x202E)Mods" } },
            @{ n = 'a block with a name over 64 characters'; want = 'invalid-index'; text = 'catalog.name'; edit = { param($j) $j.catalog.name = ('n' * 65) } },
            @{ n = 'an icon that is not square'; want = 'invalid-index'; text = 'catalog.icon'; edit = { param($j) $j.catalog.icon.height = 32 } },
            @{ n = 'a built-in (official) key in the block'; want = 'invalid-index'; text = 'built-in'; edit = { param($j) $j.catalog.key = 'RWTMW3t2NIgJibv9elTEM/p2j9B2DrKzVoduupfCeEsSP0bWFXT5M8B3' } },
            @{ n = 'a block key that did not sign'; want = 'unknown-key'; text = 'not a trusted'; key = $secB; edit = { param($j) $j.serial = 2 } })) {
        $nm = 'pv-' + ($c.n -replace '[^a-z0-9]+', '-')
        $key = if ($c.key) { $c.key } else { $fixKey }
        $null = New-Hosted $nm $c.edit $key
        Serve $nm
        Added 'preview' $ad @('-Url', $fixUrl)
        Ok ((Outcome) -eq "outcome: $($c.want)" -and (Has-Line $c.text) -and (Files $ad).Count -eq 0) "added: preview of $($c.n): $($c.want), nothing kept" (Shown)
    }
    $null = New-Hosted 'pv-badsig' { param($j) $j.serial = 3 }
    $badIx = Join-Path $tp 'pv-badsig\index.json'
    [IO.File]::WriteAllText($badIx, ([IO.File]::ReadAllText($badIx) + ' '), [Text.UTF8Encoding]::new($false))
    Serve 'pv-badsig'
    Added 'preview' $ad @('-Url', $fixUrl)
    Ok ((Outcome) -eq 'outcome: bad-signature' -and (Files $ad).Count -eq 0) 'added: preview of an index changed after signing: bad-signature, nothing kept' (Shown)

    # The third-party URL rules (package, screenshot and icon urls) and the block checker's, each refused with nothing kept.
    $shot = { param($u) @(@{ url = $u; caption = 'x'; sha256 = ('ab' * 32); size = 1000; width = 640; height = 360 }) }
    foreach ($c in @(
            @{ n = 'http package url'; want = 'url-not-allowed'; text = 'url is'; edit = { param($j) $j.packages[0].versions[0].url = 'http://cdn.example/alpha-0.1.0.zip' } },
            @{ n = 'a package url with user info'; want = 'url-not-allowed'; text = 'url is'; edit = { param($j) $j.packages[0].versions[0].url = 'https://me@cdn.example/alpha-0.1.0.zip' } },
            @{ n = 'a package url with a space'; want = 'url-not-allowed'; text = 'url is'; edit = { param($j) $j.packages[0].versions[0].url = 'https://cdn.example/alpha 0.1.0.zip' } },
            @{ n = 'a screenshot ending .exe'; want = 'url-not-allowed'; text = 'screenshots[0]'; edit = { param($j) $j.packages[0].versions[0].screenshots = @(& $shot 'https://cdn.example/s.exe') }.GetNewClosure() },
            @{ n = 'a version icon not ending .png'; want = 'url-not-allowed'; text = 'not a .png'; edit = { param($j) $j.packages[0].versions[0].icon = @{ url = 'https://cdn.example/i.jpg'; sha256 = ('ab' * 32); size = 100 } } },
            @{ n = 'a block icon not ending .png'; want = 'invalid-index'; text = 'catalog.icon.url'; edit = { param($j) $j.catalog.icon.url = 'icon.jpg' } },
            @{ n = 'a malformed block key'; want = 'invalid-index'; text = 'catalog block'; edit = { param($j) $j.catalog.key = 'not-a-key' } })) {
        $nm = 'url-' + ($c.n -replace '[^a-z0-9]+', '-')
        $null = New-Hosted $nm $c.edit
        Serve $nm
        Added 'preview' $ad @('-Url', $fixUrl)
        Ok ((Outcome) -eq "outcome: $($c.want)" -and (Has-Line $c.text) -and (Files $ad).Count -eq 0) "added: preview of $($c.n): $($c.want), nothing kept" (Shown)
    }

    # Accept: key-changed first (nothing kept), then the real accept.
    Serve 'good'
    Added 'accept' $ad @('-Url', $fixUrl, '-PreviewKey', $otherPub)
    Ok ((Outcome) -eq 'outcome: key-changed' -and (Files $ad).Count -eq 0) 'added: accept when the catalog is signed by another key than the previewed one: key-changed, nothing kept' (Shown)
    Added 'accept' $ad @('-Url', $fixUrl, '-PreviewName', 'Another Name')
    Ok ((Outcome) -eq 'outcome: changed' -and (Has-Line 'name or owner changed since the preview') -and (Files $ad).Count -eq 0) 'added: accept when the name differs from the preview''s: changed, nothing kept' (Shown)
    Added 'accept' $ad @('-Url', $fixUrl)
    $pl = Payload
    $idir = Join-Path $ad "catalogs\$fixId"
    $iconPath = Join-Path $idir "icons\$icoSha.png"
    Ok ((Outcome) -eq 'outcome: ok' -and $pl -and $pl.catalog_id -ceq $fixId -and $pl.catalog_name -ceq 'Fixture Mods' -and $pl.catalog_owner -ceq 'Fixture Owner' -and $pl.source -ceq 'network' -and
        $pl.icon_file -ceq $iconPath -and (Test-Path -LiteralPath $iconPath) -and $pl.index.packages.Count -eq 2 -and $pl.revoked.revoked.Count -eq 1 -and -not $pl.ContainsKey('icon_problem')) 'added: accept: the payload holds the index, the revoked list, the catalog id, name, owner and icon file' (Shown)
    $st = Get-Content (Join-Path $ad 'catalogs\store.json') -Raw | ConvertFrom-Json
    Ok (@($st.catalogs).Count -eq 1 -and $st.catalogs[0].id -ceq $fixId -and $st.catalogs[0].key -ceq $fixPub -and $st.catalogs[0].url -ceq $base -and (Test-Path -LiteralPath (Join-Path $idir 'copy\index.json')) -and
        (Test-Path -LiteralPath (Join-Path $idir 'state.json')) -and (Test-Path -LiteralPath (Join-Path $idir 'copy\revoked.json'))) 'added: accept wrote the store entry pinned to the key id, the copy and the state' (Shown)
    Ok ((Get-FileHash -LiteralPath $iconPath).Hash.ToLowerInvariant() -eq $icoSha -and -not (Test-Path -LiteralPath (Join-Path $ad 'catalogs\.preview-*'))) 'added: the icon is kept under its SHA-256' ''
    Added 'accept' $ad @('-Url', $fixUrl)
    Ok ((Outcome) -eq 'outcome: refused' -and (Has-Line 'message: already added')) 'added: the same catalog again: refused, already added' (Shown)
    Added 'list' $ad
    $pl = Payload
    Ok ($pl.Count -eq 2 -and $pl[0].official -eq $true -and $pl[1].official -eq $false -and $pl[1].id -ceq $fixId -and $pl[1].name -ceq 'Fixture Mods') 'added: list: the official catalog first, flagged by the compiled record only' (Shown)

    # Refresh against the pinned key.
    Added 'refresh' $ad @('-Id', $fixId.ToLowerInvariant())
    $pl = Payload
    Ok ((Outcome) -eq 'outcome: ok' -and $pl.catalog_id -ceq $fixId -and $pl.index.packages.Count -eq 2 -and $pl.index.packages[0].versions.Count -ge 1 -and $pl.icon_file -ceq $iconPath -and $null -ne $pl.revoked_issued) 'added: refresh: ok with its two packages, its revoked list and the icon file' (Shown)
    $copyHash = (Get-FileHash -LiteralPath (Join-Path $idir 'copy\index.json')).Hash
    # Re-signed by another key (the block's key changed too, or not), or the block's key changed under the pinned signature.
    foreach ($c in @(
            @{ n = 'rekey-both'; what = 'signed by another key, block key changed too'; key = $secB; edit = { param($j) $j.serial = 2; $j.catalog.key = $otherPub } },
            @{ n = 'rekey-sig'; what = 'signed by another key, block key unchanged'; key = $secB; edit = { param($j) $j.serial = 2 } },
            @{ n = 'rekey-block'; what = 'block key changed under the pinned key''s signature'; key = $fixKey; edit = { param($j) $j.serial = 2; $j.catalog.key = $otherPub } })) {
        $null = New-Hosted $c.n $c.edit $c.key
        Serve $c.n
        Added 'refresh' $ad @('-Id', $fixId)
        $pl = Payload
        Ok ((Outcome) -eq 'outcome: re-keyed' -and (Has-Line 'Fixture Mods') -and (Has-Line 'another key') -and -not $pl.ContainsKey('index') -and -not $pl.ContainsKey('revoked') -and
            (Get-FileHash -LiteralPath (Join-Path $idir 'copy\index.json')).Hash -eq $copyHash) "added: refresh of a catalog $($c.what): re-keyed, names the catalog, no data of the earlier copy, copy untouched" (Shown)
    }
    # A malformed block key under the pinned signature is an invalid index, not a re-key.
    $null = New-Hosted 'badkey' { param($j) $j.serial = 2; $j.catalog.key = 'RWQnotakey' }
    Serve 'badkey'
    Added 'refresh' $ad @('-Id', $fixId)
    Ok ((Outcome) -eq 'outcome: invalid-index' -and (Has-Line 'catalog.key')) 'added: refresh with a malformed block key: invalid-index, not re-keyed' (Shown)
    # A lower serial under the pinned key: the rollback guard.
    $null = New-Hosted 'rollback' { param($j) $j.serial = 0 }
    Serve 'rollback'
    Added 'refresh' $ad @('-Id', $fixId)
    Ok ((Outcome) -eq 'outcome: serial-rollback' -and (Has-Line 'Fixture Mods')) 'added: refresh with a lower serial under the pinned key: serial-rollback' (Shown)
    # Unreachable: the last verified copy is used (verified again), outcome unreachable.
    ServeNothing
    Added 'refresh' $ad @('-Id', $fixId)
    $pl = Payload
    Ok ((Outcome) -eq 'outcome: unreachable' -and $pl.source -ceq 'copy' -and $pl.index.packages.Count -eq 2 -and (Has-Line 'unreachable') -and $pl.icon_file -ceq $iconPath) 'added: refresh while unreachable: outcome unreachable, the last verified copy still verifies and is carried' (Shown)
    Added 'refresh' $ad @('-Id', '0000000000000000')
    Ok ((Outcome) -eq 'outcome: refused' -and (Has-Line 'message: not added')) 'added: refresh of an id that is not added: refused, not added' (Shown)

    # An icon that can't be fetched (its host redirects to an unlisted host) keeps the icon already there; a catalog that
    # declares none any more has its icons removed.
    $null = New-Hosted 'icon-fail' { param($j) $j.catalog.icon.sha256 = ('ab' * 32) }
    Serve 'icon-fail' -IconRedirect
    Added 'refresh' $ad @('-Id', $fixId)
    $pl = Payload
    Ok ((Outcome) -eq 'outcome: ok' -and $null -eq $pl.icon_file -and $pl.icon_problem -like '*not allowed*' -and (Test-Path -LiteralPath $iconPath)) 'added: a failed icon fetch keeps the icon kept before, reports icon_problem' (Shown)
    $null = New-Hosted 'noicon' { param($j) $j.catalog.Remove('icon') }
    Serve 'noicon'
    Added 'refresh' $ad @('-Id', $fixId)
    $pl = Payload
    Ok ((Outcome) -eq 'outcome: ok' -and $null -eq $pl.icon_file -and -not $pl.ContainsKey('icon_problem') -and -not (Test-Path -LiteralPath (Join-Path $idir 'icons'))) 'added: a catalog with no icon any more: the old icon is removed' (Shown)
    Serve 'good' $base -IconRedirect
    $adr = Join-Path $tmp 'added-iconredirect'
    Added 'accept' $adr @('-Url', $fixUrl)
    $pl = Payload
    Ok ((Outcome) -eq 'outcome: ok' -and $null -eq $pl.icon_file -and $pl.icon_problem -like '*not allowed*') 'added: an icon redirected to an unlisted host: the catalog is added, no icon, icon_problem says why' (Shown)
    Serve 'good'

    # Icon checks: each failure keeps the catalog and shows no icon.
    $png = Get-Content -LiteralPath (Join-Path $fix 'hosted\icon.png') -AsByteStream -Raw
    $wrongDim = [byte[]]$png.Clone(); $wrongDim[19] = 32; $wrongDim[23] = 32   # IHDR 32x32 (the block says 64x64)
    $notPng = [Text.Encoding]::ASCII.GetBytes('this is not a png file at all')
    foreach ($c in @(
            @{ n = 'icon-hash'; what = 'a hash that does not match'; text = 'SHA-256'; bytes = { $b = [byte[]]$png.Clone(); $b[40] = $b[40] -bxor 0xFF; $b }; same = $true },
            @{ n = 'icon-size'; what = 'a size that does not match'; text = 'bytes'; bytes = { [byte[]]($png + [byte]0) }; same = $true },
            @{ n = 'icon-dim'; what = 'a PNG whose header is not the block''s 64x64'; text = '32x32'; bytes = { $wrongDim }; same = $false },
            @{ n = 'icon-nopng'; what = 'bytes that are not a PNG'; text = 'not a PNG'; bytes = { $notPng }; same = $false })) {
        $null = New-Hosted $c.n { param($j, $d)
            $b = & $c.bytes
            [IO.File]::WriteAllBytes((Join-Path $d 'icon.png'), $b)
            if (-not $c.same) { $j.catalog.icon.sha256 = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($b)).ToLowerInvariant(); $j.catalog.icon.size = $b.Length }
        }.GetNewClosure()
        Serve $c.n
        $adi = Join-Path $tmp "added-$($c.n)"
        Added 'accept' $adi @('-Url', $fixUrl)
        $pl = Payload
        Ok ((Outcome) -eq 'outcome: ok' -and $null -eq $pl.icon_file -and $pl.icon_problem -like "*$($c.text)*" -and (Test-Path -LiteralPath (Join-Path $adi "catalogs\$fixId\copy\index.json")) -and
            -not (Test-Path -LiteralPath (Join-Path $adi "catalogs\$fixId\icons\*.png"))) "added: an icon with $($c.what): the catalog is added, no icon file kept, icon_problem says why" (Shown)
    }

    # A catalog declaring the official name: no native result says official.
    $null = New-Hosted 'lookalike' { param($j) $j.catalog.name = 'Official catalog'; $j.catalog.owner = 'NuclearNightmare-Community' }
    Serve 'lookalike'
    $adl = Join-Path $tmp 'added-lookalike'
    Added 'accept' $adl @('-Url', $fixUrl)
    $pl1 = Payload
    Added 'list' $adl
    $pl = Payload
    Ok ((Outcome) -eq 'outcome: ok' -and $pl.Count -eq 2 -and $pl[1].name -ceq 'Official catalog' -and $pl[1].official -eq $false -and $pl[0].official -eq $true -and $pl[0].id -cne $pl[1].id -and -not $pl1.ContainsKey('official')) 'added: a catalog declaring the official name and owner is listed without the official flag' (Shown)

    # Store: 16 entries is the most; a corrupt store is refused and left alone.
    $ad16 = Join-Path $tmp 'added16'
    New-Item -ItemType Directory -Force (Join-Path $ad16 'catalogs') | Out-Null
    $entries = foreach ($i in 1..16) {
        $kb = [byte[]]::new(42); $kb[0] = 0x45; $kb[1] = 0x64; for ($k = 2; $k -lt 42; $k++) { $kb[$k] = ($i * 17 + $k * 5) % 251 }
        [ordered]@{ id = [Convert]::ToHexString($kb, 2, 8); url = "https://c$i.example/x/"; key = [Convert]::ToBase64String($kb); name = "C$i"; owner = 'O'; accepted = '2026-12-20T10:00:00Z' }
    }
    ([ordered]@{ schema = 1; catalogs = @($entries) } | ConvertTo-Json -Depth 8) | Set-Content -LiteralPath (Join-Path $ad16 'catalogs\store.json') -Encoding utf8NoBOM
    Added 'list' $ad16
    Ok ((Outcome) -eq 'outcome: ok' -and (Payload).Count -eq 17) 'added: a store of 16 catalogs lists 17 with the official one' (Shown)
    Serve 'good'
    Added 'accept' $ad16 @('-Url', $fixUrl)
    Ok ((Outcome) -eq 'outcome: refused' -and (Has-Line 'message: 16 catalogs are added') -and -not (Test-Path -LiteralPath (Join-Path $ad16 "catalogs\$fixId"))) 'added: the 17th catalog is refused, 16 catalogs are added, nothing kept' (Shown)
    $ad2 = Join-Path $tmp 'added-corrupt'
    New-Item -ItemType Directory -Force (Join-Path $ad2 'catalogs') | Out-Null
    $badStore = Join-Path $ad2 'catalogs\store.json'
    foreach ($c in @(@{ n = 'not JSON'; t = '{ nope' }, @{ n = 'a wrong schema'; t = '{"schema":2,"catalogs":[]}' },
                     @{ n = 'an entry whose id is not its key''s'; t = ('{"schema":1,"catalogs":[{"id":"0000000000000000","url":"https://a.example/x/","key":"' + $fixPub + '","name":"A","owner":"B","accepted":"2026-12-20T10:00:00Z"}]}') },
                     @{ n = 'a store over 64 KiB'; t = ('{"schema":1,"catalogs":[],"pad":"' + ('x' * 70000) + '"}') })) {
        Set-Content -LiteralPath $badStore -Value $c.t -Encoding utf8NoBOM -NoNewline
        $before = (Get-FileHash -LiteralPath $badStore).Hash
        Added 'list' $ad2
        $o1 = Outcome
        Added 'accept' $ad2 @('-Url', $fixUrl)
        $o2 = Outcome
        Added 'refresh' $ad2 @('-Id', $fixId)
        Ok ($o1 -eq 'outcome: refused' -and $o2 -eq 'outcome: refused' -and (Outcome) -eq 'outcome: refused' -and (Has-Line 'store.json is not usable') -and (Get-FileHash -LiteralPath $badStore).Hash -eq $before -and
            -not (Test-Path -LiteralPath (Join-Path $ad2 "catalogs\$fixId"))) "added: a store that is $($c.n): list, accept and refresh are refused, the file is left as it is" (Shown)
    }

    # The pending preview: one at a time, consumed only by a queued accept, ten minutes.
    $adp = Join-Path $tmp 'added-pending'
    function Pend([string] $dd, [string] $script) { Run-Exe -Added pending -DataDir $dd -Id $fixId -Script $script @net; @($script:out | Where-Object { $_ -like '*->*' }) }
    $r = Pend $adp 'set:1,accept:1,accept:1'
    Ok ($r[1] -ceq 'accept:1 -> queued' -and $r[2] -ceq 'accept:1 -> refused: no pending preview') 'added: pending: accept of the right job queues, a second accept is refused' ($r -join ' | ')
    $r = Pend $adp 'set:1,accept:2,accept:1'
    Ok ($r[1] -ceq 'accept:2 -> refused: no pending preview' -and $r[2] -ceq 'accept:1 -> queued') 'added: pending: a different job number leaves the real preview intact' ($r -join ' | ')
    $r = Pend $adp 'set:1,set:2,accept:1,accept:2'
    Ok ($r[2] -ceq 'accept:1 -> refused: no pending preview' -and $r[3] -ceq 'accept:2 -> queued') 'added: pending: a later preview replaces the earlier (the earlier job is refused)' ($r -join ' | ')
    $r = Pend $adp 'set:1,clear,accept:1'
    Ok ($r[2] -ceq 'accept:1 -> refused: no pending preview') 'added: pending: a failed preview clears the pending one' ($r -join ' | ')
    $r = Pend $adp 'set:1,advance:600,accept:1'
    Ok ($r[2] -ceq 'accept:1 -> queued') 'added: pending: still good at ten minutes' ($r -join ' | ')
    $r = Pend $adp 'set:1,advance:601,accept:1'
    Ok ($r[2] -ceq 'accept:1 -> refused: no pending preview') 'added: pending: stale after ten minutes' ($r -join ' | ')
    $r = Pend $ad16 'set:1,accept:1,accept:1'
    Ok ($r[1] -ceq 'accept:1 -> refused: 16 catalogs are added' -and $r[2] -ceq 'accept:1 -> refused: 16 catalogs are added') 'added: pending: a refusal that can be fixed (16 catalogs) keeps the preview' ($r -join ' | ')

    # Remove.
    Added 'remove' $ad @('-Id', $fixId)
    Ok ((Outcome) -eq 'outcome: ok' -and -not (Test-Path -LiteralPath $idir) -and @((Get-Content (Join-Path $ad 'catalogs\store.json') -Raw | ConvertFrom-Json).catalogs).Count -eq 0) 'added: remove deletes the entry and the catalog''s folder' (Shown)
    Added 'remove' $ad @('-Id', $fixId)
    Ok ((Outcome) -eq 'outcome: refused' -and (Has-Line 'message: not added')) 'added: remove of an id that is not added: refused, not added' (Shown)
    Added 'list' $ad
    $offId = @(Payload)[0].id
    Added 'remove' $ad @('-Id', $offId)
    Ok ((Outcome) -eq 'outcome: refused' -and (Has-Line 'message: official')) 'added: the official catalog cannot be removed' (Shown)
    # After a remove the catalog can be added again (the only way to accept a new key).
    Serve 'rekey-both'
    Added 'accept' $ad @('-Url', $fixUrl)
    Ok ((Outcome) -eq 'outcome: ok' -and (Payload).catalog_id -cne $fixId) 'added: after remove, the re-keyed catalog is added with its new key (a new id)' (Shown)

    # The official path reads schema 3 too: a valid block is accepted, a bad one refused (the key is not compared).
    $o3 = Join-Path $tmp 'official3'
    New-Item -ItemType Directory -Force $o3 | Out-Null
    foreach ($c in @(@{ n = 'good'; want = 'ok'; block = [ordered]@{ name = 'Official'; owner = 'NN'; key = $fixPub } },
                     @{ n = 'bad'; want = 'invalid-index'; block = [ordered]@{ name = ''; owner = 'NN'; key = $fixPub } })) {
        $f3 = Join-Path $o3 "$($c.n).json"
        ([ordered]@{ schema = 3; serial = 1; issued = '2026-12-20T10:00:00Z'; catalog = $c.block; packages = @() } | ConvertTo-Json -Depth 8) | Set-Content -LiteralPath $f3 -Encoding utf8NoBOM -NoNewline
        Sign $f3 'release'
        Run-Exe -Index $f3 -TrustedKeys $trustFile
        Ok ((Outcome) -eq "outcome: $($c.want)") "a schema 3 index with a $($c.n) block on the built-in path: $($c.want)" (Shown)
    }

    # ---------------------------------------------------------------- bounds
    $deep = Join-Path $tmp 'deep'
    New-Item -ItemType Directory -Force $deep | Out-Null
    $deepIx = Join-Path $deep 'index.json'
    $nest = ('[' * 64) + (']' * 64)
    Set-Content -LiteralPath $deepIx -Value "{`"schema`":1,`"serial`":1,`"issued`":`"2026-11-20T10:00:00Z`",`"packages`":[],`"x`":$nest}" -Encoding utf8NoBOM -NoNewline
    Sign $deepIx 'release'
    Run-Exe -Index $deepIx -TrustedKeys $trustFile
    Ok ((Outcome) -eq 'outcome: invalid-index' -and (Has-Line 'index is not valid JSON')) 'an index nested 65 deep is invalid-index (not valid JSON)' (Shown)
    $ok64 = Join-Path $deep 'index64.json'
    $nest = ('[' * 63) + (']' * 63)
    Set-Content -LiteralPath $ok64 -Value "{`"schema`":1,`"serial`":1,`"issued`":`"2026-11-20T10:00:00Z`",`"packages`":[],`"x`":$nest}" -Encoding utf8NoBOM -NoNewline
    Sign $ok64 'release'
    Run-Exe -Index $ok64 -TrustedKeys $trustFile
    Ok ((Outcome) -eq 'outcome: ok') 'an index nested 64 deep is read' (Shown)

    # The fixture server's certificate without -PinCert: Windows' own checks refuse it, so no base is reachable.
    $site2 = Join-Path $tmp 'unpinned'
    New-Item -ItemType Directory -Force $site2 | Out-Null
    Copy-Item $ixFile, "$ixFile.minisig" $site2
    $pmap = @{ 'https://nuclearnightmare-community.github.io/catalog/keys.json' = @{ status = 404 }
               'https://nuclearnightmare-community.github.io/catalog/index.json' = @{ status = 200; file = 'unpinned/index.json' }
               'https://nuclearnightmare-community.github.io/catalog/index.json.minisig' = @{ status = 200; file = 'unpinned/index.json.minisig' }
               'https://nuclearnightmare-community.github.io/catalog/revoked.json' = @{ status = 404 } }
    $pmapFile = Join-Path $tmp 'pinned-map.json'
    $pmap | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $pmapFile -Encoding utf8NoBOM
    Set-Content -LiteralPath $control -Value $pmapFile -Encoding utf8NoBOM
    Run-Exe -Fetch -OutDir (Join-Path $tmp 'fetch-pinned') -Proxy "127.0.0.1:$port" -PinCert $cert -TrustedKeys $trustFile
    Ok ((Outcome) -eq 'outcome: ok' -and (Has-Line 'endpoint: https://nuclearnightmare-community.github.io/catalog/ ok')) 'the same fetch with the pinned certificate: ok (control)' (Shown)
    Run-Exe -Fetch -OutDir (Join-Path $tmp 'fetch-unpinned') -Proxy "127.0.0.1:$port" -TrustedKeys $trustFile
    Ok ((Outcome) -eq 'outcome: error' -and (Has-Line 'no endpoint reachable and no verified copy') -and
        (Has-Line 'endpoint: https://nuclearnightmare-community.github.io/catalog/ unreachable: network error')) 'an unpinned self-signed certificate is refused by Windows'' checks: unreachable' (Shown)
    # Finished-job lists (story 78; catalog/results.hpp, what <Core>_CatalogPoll reads): a worker result is not pushed out by
    # synchronous answers, an id that was issued and is gone is "evicted", one never issued "unknown"
    Run-Exe -Results 'w:1,s:2-21,poll:1,poll:2,poll:13,poll:14,poll:21,poll:22'
    Ok ((Outcome) -eq 'outcome: ok' -and (Has-Line 'poll:1 -> done') -and (Has-Line 'poll:2 -> evicted') -and (Has-Line 'poll:13 -> evicted') -and (Has-Line 'poll:14 -> done') -and
        (Has-Line 'poll:21 -> done') -and (Has-Line 'poll:22 -> unknown')) '20 synchronous answers during a stage leave the stage result pollable; the oldest answers are evicted' (Shown)
    Run-Exe -Results 'w:1-32,poll:5,w:33,poll:5,poll:1,poll:33'
    Ok ((Outcome) -eq 'outcome: ok' -and (Has-Line 'w:33 -> kept') -and (Has-Line 'poll:5 -> evicted') -and (Has-Line 'poll:1 -> done') -and (Has-Line 'poll:33 -> done')) 'over the cap a polled worker result goes first, an unpolled one stays' (Shown)
    Run-Exe -Results 'w:1-33,poll:1,poll:2,poll:33,poll:99'
    Ok ((Outcome) -eq 'outcome: ok' -and (Has-Line 'w:1-33 -> dropped-unpolled') -and (Has-Line 'poll:1 -> evicted') -and (Has-Line 'poll:2 -> done') -and
        (Has-Line 'poll:99 -> unknown')) 'with nothing polled the oldest unpolled worker result is dropped (reported) and answers evicted' (Shown)
    Run-Exe -Results 'w:1,poll:1,poll:1'
    Ok ((Outcome) -eq 'outcome: ok' -and @($script:out | Where-Object { $_ -eq 'poll:1 -> done' }).Count -eq 2) 'a polled worker result can be polled again' (Shown)
    Run-Exe -Results 'x:1'
    Ok ((Outcome) -eq 'outcome: error') 'an unknown -Results op is an error' (Shown)
} catch {
    $script:failed++
    Write-Host "FAIL: runner failure: $($_.Exception.Message) at line $($_.InvocationInfo.ScriptLineNumber)"
} finally {
    if ($server -and -not $server.HasExited) { Stop-Process -Id $server.Id -Force -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "catalog.tests: $($script:passed) passed, $($script:failed) failed"
if ($script:failed) { exit 1 }
exit 0
