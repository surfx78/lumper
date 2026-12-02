# apply_phase_7c.ps1
# Run from: C:\Users\microsoft\CLionProjects\lumper
$ErrorActionPreference = "Stop"

if (-not (Test-Path "CMakeLists.txt") -or -not (Test-Path "src/core/assets.c")) {
    throw "Run this script from the Lumper project root (C:\Users\microsoft\CLionProjects\lumper)."
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-Utf8File {
    param([string]$RelPath, [string]$Content)
    $full = Join-Path (Get-Location) $RelPath
    $normalized = $Content -replace "`r`n", "`n" -replace "`r", "`n"
    [System.IO.File]::WriteAllText($full, $normalized, $utf8NoBom)
    Write-Host "  [OK] $RelPath" -ForegroundColor Green
}

Write-Host "Applying Lumper Phase 7C: Zero-Warning Fix, 5-Stage Campaign Overhaul & Pacing..." -ForegroundColor Cyan

# 1. Silence -Wmissing-field-initializers in src/core/assets.c
$assetsPath = Join-Path (Get-Location) "src/core/assets.c"
$assetsText = ([System.IO.File]::ReadAllText($assetsPath)) -replace "`r`n", "`n" -replace "`r", "`n"
$oldInit = '    static const TileAtlasMeta k_empty = { false, false, false, 16, {0}, {0}, {0}, {0}, {0}, {0} };'
$newInit = @'
    static const TileAtlasMeta k_empty = {
        false, false, false, 16,
        { 0.0f, 0.0f, 0.0f, 0.0f },
        { 0.0f, 0.0f, 0.0f, 0.0f },
        { 0.0f, 0.0f, 0.0f, 0.0f },
        { 0.0f, 0.0f, 0.0f, 0.0f },
        { 0.0f, 0.0f, 0.0f, 0.0f },
        { 0.0f, 0.0f, 0.0f, 0.0f }
    };
'@
if ($assetsText.Contains($oldInit)) {
    $assetsText = $assetsText.Replace($oldInit, ($newInit -replace "`r`n", "`n"))
    [System.IO.File]::WriteAllText($assetsPath, $assetsText, $utf8NoBom)
    Write-Host "  [PATCH] src/core/assets.c (fixed -Wmissing-field-initializers)" -ForegroundColor Green
}

# 2. Deterministic 96x20 Stage Builder Helpers
function New-StageGrid {
    param([bool]$HasCeiling = $false)
    $g = New-Object 'char[,]' 20, 96
    for ($y = 0; $y -lt 20; $y++) {
        for ($x = 0; $x -lt 96; $x++) {
            $g[$y, $x] = '.'
        }
        $g[$y, 0]  = '#'
        $g[$y, 95] = '#'
    }
    if ($HasCeiling) {
        for ($x = 1; $x -le 94; $x++) { $g[0, $x] = '#' }
    }
    # Boss Shutter Header (x=66, y=0..2) & Arena Floor (x=66..94, y=16..19) + Portal G
    for ($y = 0; $y -le 2; $y++)   { $g[$y, 66] = 'B' }
    for ($y = 16; $y -le 19; $y++) {
        for ($x = 66; $x -le 94; $x++) { $g[$y, $x] = '#' }
    }
    $g[14, 92] = 'G'; $g[14, 93] = 'G'
    $g[15, 92] = 'G'; $g[15, 93] = 'G'
    return ,$g
}

function Fill-Rect {
    param([char[,]]$g, [int]$x0, [int]$y0, [int]$x1, [int]$y1, [char]$ch)
    for ($y = $y0; $y -le $y1; $y++) {
        for ($x = $x0; $x -le $x1; $x++) { $g[$y, $x] = $ch }
    }
}

function Save-StageJson {
    param([int]$Id, [int]$Biome, [string]$Name, [char[,]]$g)
    $rows = @()
    $hasC = $false; $hasX = $false; $hasG = $false
    for ($y = 0; $y -lt 20; $y++) {
        $sb = New-Object System.Text.StringBuilder 96
        for ($x = 0; $x -lt 96; $x++) {
            $c = $g[$y, $x]
            if ($c -eq 'C') { $hasC = $true }
            if ($c -eq 'X') { $hasX = $true }
            if ($c -eq 'G') { $hasG = $true }
            [void]$sb.Append($c)
        }
        $line = $sb.ToString()
        if ($line.Length -ne 96) { throw "Stage $Id row $y length mismatch." }
        $rows += $line
    }
    if (-not $hasC -or -not $hasX -or -not $hasG) {
        throw "Stage $Id missing required tile (C=$hasC X=$hasX G=$hasG)."
    }
    $obj = [ordered]@{
        id          = $Id
        biome       = $Biome
        name        = $Name
        width       = 96
        height      = 20
        boss_door_x = 66
        spawn_p1    = @(3, 14)
        spawn_p2    = @(5, 14)
        rows        = $rows
    }
    $json = $obj | ConvertTo-Json -Depth 4
    Write-Utf8File "assets/levels/level_0$Id.json" $json
}

# --- STAGE 01: OUTPOST PERIMETER (Intro + Wall-Jump Chimney + Cracked Cache) ---
$g1 = New-StageGrid -HasCeiling:$false
Fill-Rect $g1 1  16 18 19 '#'
Fill-Rect $g1 10 13 15 13 '='
Fill-Rect $g1 22 16 41 19 '#'
Fill-Rect $g1 26 15 28 15 '^'
Fill-Rect $g1 25 12 29 12 '='
$g1[15, 32] = 'X'
# Wall-jump chimney up to upper deck (walk under x=35..36, kick between x=36 & x=40)
Fill-Rect $g1 35 7  36 13 'B'
Fill-Rect $g1 40 10 41 19 'B'
Fill-Rect $g1 42 10 51 11 'B'
$g1[9, 44] = 'C'
Fill-Rect $g1 52 16 65 19 '#'
Fill-Rect $g1 53 12 57 12 '='
$g1[15, 63] = 'X'
# Boss Arena catwalks (Aegis Arachnid shockwave clearance)
Fill-Rect $g1 72 12 76 12 '='
Fill-Rect $g1 82 12 86 12 '='
Save-StageJson 1 1 "OUTPOST PERIMETER" $g1

# --- STAGE 02: INDUSTRIAL FOUNDRY (Conveyors + Smelter Gaps + Cracked Crates) ---
$g2 = New-StageGrid -HasCeiling:$false
Fill-Rect $g2 1  16 24 19 '#'
Fill-Rect $g2 16 16 24 16 '>'
Fill-Rect $g2 11 12 14 12 '='
Fill-Rect $g2 28 16 38 19 '#'
Fill-Rect $g2 29 15 30 15 '^'
Fill-Rect $g2 31 16 36 16 '<'
Fill-Rect $g2 30 12 36 12 '='
$g2[11, 35] = 'X'
Fill-Rect $g2 39 14 45 19 '#'
$g2[13, 41] = 'C'
Fill-Rect $g2 46 16 65 19 '#'
Fill-Rect $g2 48 16 54 16 '<'
Fill-Rect $g2 47 11 53 11 '='
Fill-Rect $g2 59 12 62 12 '='
$g2[15, 63] = 'X'
# Boss Arena catwalks (Furnace Scarab charge clearance)
Fill-Rect $g2 71 12 75 12 '='
Fill-Rect $g2 81 12 85 12 '='
Fill-Rect $g2 76 9  80 9  '='
Save-StageJson 2 2 "INDUSTRIAL FOUNDRY" $g2

# --- STAGE 03: CRYO-BIO LAB (Low-Friction Ice Runways + Cryo Spikes) ---
$g3 = New-StageGrid -HasCeiling:$false
Fill-Rect $g3 1  16 26 19 '#'
Fill-Rect $g3 15 16 26 16 'I'
Fill-Rect $g3 21 15 22 15 '^'
Fill-Rect $g3 19 12 24 12 '='
Fill-Rect $g3 30 13 39 19 '#'
Fill-Rect $g3 31 13 37 13 'I'
$g3[12, 33] = 'X'
$g3[12, 38] = 'C'
Fill-Rect $g3 43 15 51 19 '#'
Fill-Rect $g3 44 15 50 15 'I'
Fill-Rect $g3 44 10 50 10 '='
Fill-Rect $g3 52 16 65 19 '#'
Fill-Rect $g3 54 16 59 16 'I'
$g3[15, 63] = 'X'
# Boss Arena (Cryo Sentinel: central ice floor + grip edges + catwalks)
Fill-Rect $g3 73 16 87 16 'I'
Fill-Rect $g3 71 12 75 12 '='
Fill-Rect $g3 82 12 86 12 '='
Save-StageJson 3 3 "CRYO-BIO LAB" $g3

# --- STAGE 04: SUBTERRANEAN BORE (Mining Conveyors + Ore Veins + 120px Drill Arena) ---
$g4 = New-StageGrid -HasCeiling:$true
Fill-Rect $g4 1  16 28 19 '#'
$g4[15, 14] = 'X'
Fill-Rect $g4 18 16 25 16 '>'
Fill-Rect $g4 26 15 27 15 '^'
Fill-Rect $g4 21 12 27 12 '='
Fill-Rect $g4 29 13 36 19 '#'
$g4[12, 34] = 'X'
Fill-Rect $g4 37 13 40 13 '='
Fill-Rect $g4 41 16 52 19 '#'
$g4[15, 43] = 'C'
Fill-Rect $g4 53 13 55 13 '='
Fill-Rect $g4 56 16 65 19 '#'
$g4[15, 63] = 'X'
# Boss Arena (Bore Titan MK-IV: right side clear for 120px drill, left escape perches)
Fill-Rect $g4 69 12 73 12 '='
Fill-Rect $g4 73 9  77 9  '='
Save-StageJson 4 4 "SUBTERRANEAN BORE" $g4

# --- STAGE 05: LUMPER CITADEL (Final Gauntlet: Conveyor + Ice + Wall-Climb + Dual Cache) ---
$g5 = New-StageGrid -HasCeiling:$true
Fill-Rect $g5 1  16 25 19 '#'
Fill-Rect $g5 9  12 13 12 '='
$g5[15, 15] = '^'
Fill-Rect $g5 16 16 23 16 '<'
$g5[15, 24] = 'X'
Fill-Rect $g5 29 16 44 19 '#'
Fill-Rect $g5 30 16 35 16 'I'
Fill-Rect $g5 30 11 35 11 '='
$g5[15, 36] = 'C'
# Final wall-climb shaft onto citadel battlements
Fill-Rect $g5 40 7  41 13 'B'
Fill-Rect $g5 45 10 46 19 'B'
Fill-Rect $g5 47 10 56 11 'B'
Fill-Rect $g5 57 16 65 19 '#'
$g5[15, 62] = 'X'
$g5[15, 63] = 'X'
# Boss Arena (Centipede Overlord: multi-tier aerial combat decks)
Fill-Rect $g5 70 12 74 12 '='
Fill-Rect $g5 79 12 83 12 '='
Fill-Rect $g5 87 12 91 12 '='
Fill-Rect $g5 74 8  78 8  '='
Fill-Rect $g5 83 8  87 8  '='
Save-StageJson 5 5 "LUMPER CITADEL" $g5

# 3. Tune enemy_pool_populate_level() in src/entities/enemy.c to match Stage 01-05 layouts
$enemyPath = Join-Path (Get-Location) "src/entities/enemy.c"
$enemyText = ([System.IO.File]::ReadAllText($enemyPath)) -replace "`r`n", "`n" -replace "`r", "`n"
$oldPop = @'
    switch (lvl->id) {
        case 1:
            spawn_enemy(pool, ENEMY_SPIDER, 13, 14, 34.0f);
            spawn_enemy(pool, ENEMY_WASP,   24, 12, 48.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 31, 14, 24.0f);
            spawn_enemy(pool, ENEMY_HORNET, 45,  6, 44.0f);
            spawn_enemy(pool, ENEMY_SPIDER, 48,  7, 30.0f);
            spawn_enemy(pool, ENEMY_WASP,   56,  9, 44.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 61, 14, 24.0f);
            break;
        case 2:
            spawn_enemy(pool, ENEMY_WASP,   16, 11, 48.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 27, 13, 28.0f);
            spawn_enemy(pool, ENEMY_HORNET, 42,  7, 46.0f);
            spawn_enemy(pool, ENEMY_SPIDER, 44,  9, 30.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 52,  9, 26.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  60, 13, 36.0f);
            break;
        case 3:
            spawn_enemy(pool, ENEMY_ALIEN,  19, 10, 32.0f);
            spawn_enemy(pool, ENEMY_WASP,   32,  5, 48.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 34,  6, 26.0f);
            spawn_enemy(pool, ENEMY_HORNET, 45,  7, 48.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  59, 13, 36.0f);
            spawn_enemy(pool, ENEMY_WASP,   62,  9, 40.0f);
            break;
        case 4:
            spawn_enemy(pool, ENEMY_SPIDER, 11, 13, 28.0f);
            spawn_enemy(pool, ENEMY_HORNET, 24,  9, 48.0f);
            spawn_enemy(pool, ENEMY_WASP,   36,  8, 48.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 48, 12, 26.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  60, 12, 34.0f);
            break;
        case 5:
        default:
            spawn_enemy(pool, ENEMY_HORNET, 16,  9, 44.0f);
            spawn_enemy(pool, ENEMY_WASP,   26,  7, 40.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 39, 10, 26.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  56,  7, 32.0f);
            spawn_enemy(pool, ENEMY_HORNET, 61,  8, 44.0f);
            break;
    }
'@
$newPop = @'
    switch (lvl->id) {
        case 1:
            spawn_enemy(pool, ENEMY_SPIDER, 13, 14, 32.0f);
            spawn_enemy(pool, ENEMY_WASP,   24, 10, 44.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 30, 14, 20.0f);
            spawn_enemy(pool, ENEMY_HORNET, 47,  6, 40.0f);
            spawn_enemy(pool, ENEMY_SPIDER, 48,  8, 28.0f);
            spawn_enemy(pool, ENEMY_WASP,   56,  9, 44.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 60, 14, 24.0f);
            break;
        case 2:
            spawn_enemy(pool, ENEMY_SPIDER, 12, 14, 28.0f);
            spawn_enemy(pool, ENEMY_WASP,   20, 11, 46.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 34, 14, 24.0f);
            spawn_enemy(pool, ENEMY_HORNET, 45,  7, 44.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 50,  9, 22.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  59, 14, 34.0f);
            spawn_enemy(pool, ENEMY_WASP,   62, 10, 38.0f);
            break;
        case 3:
            spawn_enemy(pool, ENEMY_ALIEN,  18, 14, 34.0f);
            spawn_enemy(pool, ENEMY_WASP,   26,  9, 46.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 35, 11, 22.0f);
            spawn_enemy(pool, ENEMY_HORNET, 45,  6, 46.0f);
            spawn_enemy(pool, ENEMY_SPIDER, 47, 13, 28.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  57, 14, 36.0f);
            spawn_enemy(pool, ENEMY_WASP,   62, 10, 40.0f);
            break;
        case 4:
            spawn_enemy(pool, ENEMY_SPIDER, 11, 14, 28.0f);
            spawn_enemy(pool, ENEMY_HORNET, 22,  8, 46.0f);
            spawn_enemy(pool, ENEMY_WASP,   34,  8, 44.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 46, 14, 26.0f);
            spawn_enemy(pool, ENEMY_HORNET, 53,  8, 42.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  59, 14, 34.0f);
            break;
        case 5:
        default:
            spawn_enemy(pool, ENEMY_HORNET, 15,  8, 42.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 21, 14, 22.0f);
            spawn_enemy(pool, ENEMY_WASP,   27,  9, 40.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  33, 14, 32.0f);
            spawn_enemy(pool, ENEMY_HORNET, 49,  6, 44.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 52,  8, 24.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  59, 14, 34.0f);
            break;
    }
'@
$oldPopN = $oldPop -replace "`r`n", "`n"
$newPopN = $newPop -replace "`r`n", "`n"
if (-not $enemyText.Contains($oldPopN)) {
    throw "Could not locate enemy_pool_populate_level switch block in src/entities/enemy.c"
}
$enemyText = $enemyText.Replace($oldPopN, $newPopN)
[System.IO.File]::WriteAllText($enemyPath, $enemyText, $utf8NoBom)
Write-Host "  [PATCH] src/entities/enemy.c (tuned 5-stage enemy placements)" -ForegroundColor Green

Write-Host ""
Write-Host "Phase 7C complete! Rebuild in CLion (expect 0 warnings) and test Stages 01-05." -ForegroundColor Cyan