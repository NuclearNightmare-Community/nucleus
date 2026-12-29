<#
.SYNOPSIS
  The map floor check (map service story 29, unreal/map-floor.ps1): the repo's own layout against its snapshot, and
  synthetic changes to a copy (the story's "layout change" row), which must fail naming the class and how to raise.
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot)
$tool = Join-Path $root 'unreal\map-floor.ps1'
$script:failed = 0
function Ok($cond, [string] $name, [string] $detail = '') { if (-not $cond) { $script:failed++; Write-Host "FAIL $name$(if ($detail) { " -- $detail" })" } }

function Invoke-Floor([string[]] $more) {
    $o = & pwsh -NoProfile -NonInteractive -File $tool @more 2>&1 | ForEach-Object { "$_" }
    [pscustomobject]@{ Code = $LASTEXITCODE; Out = ($o -join "`n") }
}

$r = Invoke-Floor @()
Ok ($r.Code -eq 0) 'the repo layout matches its floor snapshot' $r.Out

$tmp = Join-Path ([IO.Path]::GetTempPath()) "nn-mapfloor-$PID"
New-Item -ItemType Directory -Force $tmp | Out-Null
try {
    $layout = Join-Path $tmp 'layout'; $floor = Join-Path $tmp 'floor'; $mod = Join-Path $tmp 'mod.json'
    $base = @(
        '# comment',
        'BP_Marker_A parent /Script/Engine.Actor',
        'BP_Marker_A component 0 Root SceneComponent parent=None editoronly=0',
        'BP_Marker_A member 0 Count IntProperty edit=1 transient=0 default="0"',
        'BP_Marker_A member 1 Name StrProperty edit=1 transient=0 default=""',
        'BP_Marker_B parent /Script/Engine.Actor',
        'BP_Marker_B member 0 Flag BoolProperty edit=1 transient=0 default="false"',
        'E_MarkerItem entry 0 NewEnumerator0 0 "Axe"')
    $json = '{ "version": "0.57.1", "compat": { "floor": "0.1.0", "mapFloor": "0.56.0" } }'
    function Reset-Files([string[]] $lines = $base) {
        Set-Content -LiteralPath $layout $base
        Set-Content -LiteralPath $mod $json -NoNewline
        Remove-Item -LiteralPath $floor -ErrorAction SilentlyContinue
        $null = Invoke-Floor @('-Layout', $layout, '-Floor', $floor, '-ModJson', $mod, '-Update')
        Set-Content -LiteralPath $layout $lines
    }
    $args0 = @('-Layout', $layout, '-Floor', $floor, '-ModJson', $mod)

    Reset-Files
    Ok ((Invoke-Floor $args0).Code -eq 0) 'synthetic: unchanged layout passes'
    Reset-Files (@($base | ForEach-Object { $_ -replace 'default="0"', 'default="5"' -replace 'editoronly=0', 'editoronly=1' }) + 'E_MarkerItem entry 1 NewEnumerator1 1 "Saw"')
    Ok ((Invoke-Floor $args0).Code -eq 0) 'synthetic: defaults, components and a new item are not the layout'

    $cases = [ordered]@{
        'member appended'  = @($base[0..4] + 'BP_Marker_A member 2 Extra IntProperty edit=1 transient=0 default="0"' + $base[5..7])
        'member removed'   = @($base[0..3] + $base[5..7])
        'member reordered' = @($base[0..2] + 'BP_Marker_A member 0 Name StrProperty edit=1 transient=0 default=""' + 'BP_Marker_A member 1 Count IntProperty edit=1 transient=0 default="0"' + $base[5..7])
        'member retyped'   = @($base | ForEach-Object { $_ -replace 'Count IntProperty', 'Count FloatProperty' })
        'parent changed'   = @($base | ForEach-Object { $_ -replace 'BP_Marker_A parent /Script/Engine\.Actor', 'BP_Marker_A parent /Script/Engine.Pawn' })
        'class gone'       = @($base[0..4] + $base[7])
    }
    foreach ($c in $cases.GetEnumerator()) {
        Reset-Files $c.Value
        $r = Invoke-Floor $args0
        $class = if ($c.Key -eq 'class gone') { 'BP_Marker_B' } else { 'BP_Marker_A' }
        Ok ($r.Code -eq 1 -and $r.Out -match $class -and $r.Out -match '-Raise') "synthetic: $($c.Key) fails, naming the class and -Raise" $r.Out
        $u = Invoke-Floor ($args0 + '-Update')
        Ok ($u.Code -eq 1) "synthetic: $($c.Key): -Update does not take a changed class" $u.Out
    }

    $added = @($base[0..6] + 'BP_Marker_C parent /Script/Engine.Actor' + 'BP_Marker_C member 0 X IntProperty edit=1 transient=0 default="0"' + $base[7])
    Reset-Files $added
    $r = Invoke-Floor $args0
    Ok ($r.Code -eq 1 -and $r.Out -match 'BP_Marker_C' -and $r.Out -match '-Update') 'synthetic: a new class asks for -Update' $r.Out
    Ok ((Invoke-Floor ($args0 + '-Update')).Code -eq 0 -and (Invoke-Floor $args0).Code -eq 0) 'synthetic: -Update adds it and the floor stays'
    Ok ((Get-Content -LiteralPath $floor) -contains 'floor 0.56.0') 'synthetic: -Update keeps the floor'

    Reset-Files $cases['member appended']
    foreach ($v in '0.56.0', '0.57.0', '0.57.1', '0.1.0', 'x') {
        $r = Invoke-Floor ($args0 + @('-Raise', $v))
        Ok ($r.Code -eq 1) "synthetic: -Raise $v is refused (not above the floor and mod.json's version)" $r.Out
    }
    $r = Invoke-Floor ($args0 + @('-Raise', '0.58.0'))
    Ok ($r.Code -eq 0) 'synthetic: -Raise 0.58.0' $r.Out
    Ok ((Get-Content -LiteralPath $mod -Raw) -match '"mapFloor": "0\.58\.0"' -and (Get-Content -LiteralPath $mod -Raw) -match '"floor": "0\.1\.0"') 'synthetic: -Raise rewrites mapFloor only'
    Ok ((Invoke-Floor $args0).Code -eq 0) 'synthetic: after -Raise the check passes'

    Reset-Files
    Set-Content -LiteralPath $mod ($json -replace '0\.56\.0', '0.55.0') -NoNewline
    Ok ((Invoke-Floor $args0).Code -eq 1) 'synthetic: a lowered mod.json floor differs from the snapshot'
}
finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }

if ($script:failed) { Write-Host "map_floor_test: $($script:failed) failed"; exit 1 }
Write-Host 'map_floor_test: OK'
