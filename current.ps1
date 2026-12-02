$files = @(
  "src/levels/level.h", "src/levels/level.c",
  "src/physics/physics.h", "src/physics/physics.c",
  "src/core/assets.h", "src/core/assets.c",
  "src/entities/enemy.h", "src/entities/enemy.c",
  "assets/levels/level_01.json"
)
$body = ($files | Where-Object { Test-Path $_ } | ForEach-Object {
  "===== $_ =====`r`n" + (Get-Content $_ -Raw)
}) -join "`r`n"

$tiles = Get-ChildItem -Path "assets/tilesets", "assets/sprites/spacerunner" -Recurse -File -ErrorAction SilentlyContinue |
  ForEach-Object { $_.FullName.Replace((Get-Location).Path + "\", "") }

$out = $body + "`r`n===== ASSET LIST (tilesets + spacerunner) =====`r`n" + ($tiles -join "`r`n")
Set-Content "$env:USERPROFILE\Desktop\phase7_context.txt" $out -Encoding UTF8
Write-Host "Saved phase7_context.txt to Desktop." -ForegroundColor Green