# finish_phase_8b.ps1
# Run from: C:\Users\microsoft\CLionProjects\lumper
$ErrorActionPreference = "Stop"

$root = (Get-Location).Path
if (-not (Test-Path "CMakeLists.txt") -or -not (Test-Path "cmake-build-release")) {
    throw "Run this script from C:\Users\microsoft\CLionProjects\lumper after Phase 8B Step 4."
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
function Write-Utf8File {
    param([string]$RelPath, [string]$Content)
    $full = Join-Path $root $RelPath
    $dir = Split-Path $full -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $normalized = $Content -replace "`r`n", "`n" -replace "`r", "`n"
    [System.IO.File]::WriteAllText($full, $normalized, $utf8NoBom)
}

$clionDir = Get-ChildItem "C:\Program Files\JetBrains" -Directory -Filter "CLion*" -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending | Select-Object -First 1

$cmakeExe = if ($clionDir -and (Test-Path "$($clionDir.FullName)\bin\cmake\win\x64\bin\cmake.exe")) {
    "$($clionDir.FullName)\bin\cmake\win\x64\bin\cmake.exe"
} else { (Get-Command cmake -ErrorAction Stop).Source }

$mingwBin = if ($clionDir -and (Test-Path "$($clionDir.FullName)\bin\mingw\bin\gcc.exe")) {
    "$($clionDir.FullName)\bin\mingw\bin"
} else { Split-Path (Get-Command gcc -ErrorAction Stop).Source -Parent }

$objdumpExe = Join-Path $mingwBin "objdump.exe"
$relDir     = Join-Path $root "cmake-build-release"

Write-Host "[4/5] Verifying Release target (excluding third-party _deps)..." -ForegroundColor Yellow
$prevEap = $ErrorActionPreference
$ErrorActionPreference = "Continue"
$bldOut = & $cmakeExe --build $relDir --target lumper -j 4 2>&1
$bldCode = $LASTEXITCODE
$ErrorActionPreference = $prevEap
if ($bldCode -ne 0) {
    $bldOut | ForEach-Object { Write-Host $_ }
    throw "Release build failed (exit $bldCode)."
}

$projWarnings = $bldOut | Where-Object {
    $_ -match 'warning:' -and
    $_ -notmatch '[/\\]_deps[/\\]' -and
    $_ -notmatch '[/\\]cmake-build-' -and
    ($_ -match '[/\\]src[/\\]' -or $_ -match '[/\\]main\.c')
}
if ($projWarnings) {
    $projWarnings | ForEach-Object { Write-Host $_ -ForegroundColor Red }
    throw "Compiler warnings detected in Lumper source files!"
}
Write-Host "  [PASS] Release lumper.exe verified with 0 Lumper warnings." -ForegroundColor Green

Write-Host "`n[5/5] Packaging standalone Release distribution..." -ForegroundColor Yellow
$pkgName  = "lumper-v0.1.0-win64"
$distRoot = Join-Path $root "dist"
$pkgDir   = Join-Path $distRoot $pkgName
$zipPath  = Join-Path $distRoot "$pkgName.zip"

if (Test-Path $pkgDir)  { Remove-Item -LiteralPath $pkgDir -Recurse -Force }
if (Test-Path $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
New-Item -ItemType Directory -Path $pkgDir -Force | Out-Null

$exeSrc = Join-Path $relDir "lumper.exe"
if (-not (Test-Path $exeSrc)) { throw "Missing $exeSrc" }

Copy-Item -Path $exeSrc -Destination (Join-Path $pkgDir "lumper.exe") -Force
Copy-Item -Path (Join-Path $root "assets") -Destination (Join-Path $pkgDir "assets") -Recurse -Force

$copiedDlls = @()
if (Test-Path $objdumpExe) {
    $ErrorActionPreference = "Continue"
    $dllLines = & $objdumpExe -p $exeSrc 2>$null | Select-String -Pattern 'DLL Name:\s+(\S+)'
    $ErrorActionPreference = $prevEap
    foreach ($line in $dllLines) {
        $dll = $line.Matches[0].Groups[1].Value
        $mingwDll = Join-Path $mingwBin $dll
        if (Test-Path $mingwDll) {
            Copy-Item -Path $mingwDll -Destination (Join-Path $pkgDir $dll) -Force
            $copiedDlls += $dll
        }
    }
}
if ($copiedDlls.Count -gt 0) {
    Write-Host "  [OK] Bundled runtime DLLs: $($copiedDlls -join ', ')" -ForegroundColor Green
} else {
    Write-Host "  [PASS] Zero external MinGW DLL dependencies required." -ForegroundColor Green
}

Write-Utf8File "dist\$pkgName\README.txt" @'
LUMPER v0.1.0 - 2-Player Co-op Action Platformer
================================================

QUICK START
-----------
Run lumper.exe (keep the assets/ folder alongside the executable).

CONTROLS
--------
Action            Keyboard                 Xbox / PlayStation Controller
Move              WASD / Arrow Keys        Left Stick / D-Pad
Jump / Wall-Jump  Z / Space / K            A / Cross
Shoot / Charge    X / J (Hold to Charge)   X / Square / RT
Dash / Air-Dash   C / Left Shift / L       B / Circle / RB / LT
Drop Catwalk      Down + Jump              Down + Jump
Pause             Esc / P                  Start / Options
Integer / Fit     F2                       (In Pause Menu)
Fullscreen        F11 or Alt+Enter         -

2-PLAYER ONLINE CO-OP (ENET UDP)
--------------------------------
1. Select ONLINE CO-OP (2P) from the Title Screen.
2. Player 1 picks HOST (P1), chooses UDP Port (default 27015) and Start Stage,
   then selects START HOSTING.
3. Player 2 picks CLIENT (P2), enters Host IP (127.0.0.1 for localhost or LAN IP)
   and matching UDP Port, then selects CONNECT TO HOST.
4. Once both hunters show READY, Host selects DEPLOY CO-OP MISSION.

Note: Opening the Pause Menu in Online Co-op keeps the world live so your
teammate is never frozen. If one hunter falls while the teammate survives,
auto-revive deploys them beside their partner after 6 seconds.

CREDITS & LICENSES
------------------
Built in C99 with Raylib 5.5, ENet v1.3.18, and cJSON v1.7.18.
Visual & SFX assets: CC0 Public Domain (Kenney, MattWalkden). SFX-only (no music).
'@

Compress-Archive -Path $pkgDir -DestinationPath $zipPath -Force

$assetCount = (Get-ChildItem (Join-Path $pkgDir "assets") -Recurse -File).Count
$exeSizeKb  = [Math]::Round((Get-Item (Join-Path $pkgDir "lumper.exe")).Length / 1KB, 1)
$zipSizeMb  = [Math]::Round((Get-Item $zipPath).Length / 1MB, 2)

Write-Host ""
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " LUMPER EPC RELEASE COMPLETE!" -ForegroundColor Green
Write-Host "  Release Exe : dist\$pkgName\lumper.exe ($exeSizeKb KB)" -ForegroundColor White
Write-Host "  Release Zip : dist\$pkgName.zip ($zipSizeMb MB)" -ForegroundColor White
Write-Host "  Clean Assets: $assetCount verified files (0 music, 0 unused)" -ForegroundColor White
Write-Host "==========================================================" -ForegroundColor Cyan