Add-Type -AssemblyName System.Drawing
$files = @(
  "CMakeLists.txt",
  "src/input/input.h", "src/input/input.c",
  "src/ui/menu_start.h", "src/ui/menu_start.c",
  "src/ui/menu_pause.h", "src/ui/menu_pause.c",
  "src/ui/scene_credits.h", "src/ui/scene_credits.c"
)
$body = ($files | Where-Object { Test-Path $_ } | ForEach-Object {
  "===== $_ =====`r`n" + (Get-Content $_ -Raw)
}) -join "`r`n"

$promptInfo = "NOT FOUND"
$promptPath = Join-Path (Get-Location) "assets\ui\prompts\input_prompts_16x.png"
if (Test-Path $promptPath) {
  $img = [System.Drawing.Image]::FromFile($promptPath)
  $promptInfo = "$($img.Width)x$($img.Height) (cols=$($img.Width/16), rows=$($img.Height/16))"
  $img.Dispose()
}

$rootItems = (Get-ChildItem -Force | Select-Object -ExpandProperty Name) -join "`r`n"
$allAssets = (Get-ChildItem -Path "assets" -Recurse -File | ForEach-Object {
  $_.FullName.Replace((Get-Location).Path + "\", "")
}) -join "`r`n"

$out = $body +
  "`r`n===== PROMPT SHEET DIMENSIONS =====`r`n$promptInfo`r`n" +
  "`r`n===== ROOT DIRECTORY =====`r`n$rootItems`r`n" +
  "`r`n===== ALL ASSETS =====`r`n$allAssets"

Set-Content "$env:USERPROFILE\Desktop\phase8_context.txt" $out -Encoding UTF8
Write-Host "Saved phase8_context.txt to Desktop." -ForegroundColor Green