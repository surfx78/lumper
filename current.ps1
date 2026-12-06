# create_build_release_bat.ps1
# Run from: C:\Users\microsoft\CLionProjects\lumper
$ErrorActionPreference = "Stop"

$root = (Get-Location).Path
if (-not (Test-Path "CMakeLists.txt") -or -not (Test-Path "main.c")) {
    throw "Run this script from the Lumper project root (C:\Users\microsoft\CLionProjects\lumper)."
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

$batContent = @'
@echo off
setlocal EnableExtensions EnableDelayedExpansion

set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"

if not exist "%ROOT%\CMakeLists.txt" (
    echo [ERROR] Run build_release.bat from the Lumper project root.
    exit /b 1
)

set "FORCE_LOCAL=0"
if /I "%~1"=="--portable" set "FORCE_LOCAL=1"
if /I "%~1"=="--force-local" set "FORCE_LOCAL=1"

set "PKG_NAME=lumper-v0.1.0-win64"
set "TOOLS_DIR=%ROOT%\.tools"
set "DL_DIR=%TOOLS_DIR%\.dl"
set "LOCAL_TMP=%TOOLS_DIR%\.tmp"
set "BUILD_DIR=%ROOT%\build-release"
set "DIST_DIR=%ROOT%\dist"
set "PKG_DIR=%DIST_DIR%\%PKG_NAME%"
set "ZIP_PATH=%DIST_DIR%\%PKG_NAME%.zip"

if not exist "%LOCAL_TMP%" mkdir "%LOCAL_TMP%" >nul 2>&1

REM Strictly isolate temp files, Git config, and CMake package registries to this process
set "TEMP=%LOCAL_TMP%"
set "TMP=%LOCAL_TMP%"
set "GIT_CONFIG_NOSYSTEM=1"
set "GIT_CONFIG_GLOBAL=NUL"
set "GIT_TERMINAL_PROMPT=0"

echo ========================================================================
echo   LUMPER RELEASE BUILD ^& PORTABLE TOOLCHAIN BOOTSTRAPPER
echo   Project Root : %ROOT%
echo   Local Tools  : %TOOLS_DIR%
echo   Host Impact  : Zero registry, PATH, AppData, or system changes
echo ========================================================================
echo.

REM ------------------------------------------------------------------------
REM [1/5] Detect Existing Toolchain (Local .tools -> PATH -> CLion Bundle)
REM ------------------------------------------------------------------------
echo [1/5] Checking build software...

set "GCC_EXE="
set "CMAKE_EXE="
set "NINJA_EXE="
set "GIT_EXE="

call :find_gcc
call :find_cmake
call :find_ninja
call :find_git

if not defined GCC_EXE (
    echo   [MISS] GCC / MinGW-w64 not found. Downloading portable WinLibs MinGW-w64...
    call :bootstrap_tool mingw "%TOOLS_DIR%\mingw"
    if errorlevel 1 goto :fail
    call :find_gcc
)
if not defined GCC_EXE (
    echo [ERROR] Portable MinGW-w64 install succeeded but gcc.exe was not found.
    goto :fail
)

if not defined CMAKE_EXE (
    echo   [MISS] CMake not found. Downloading portable CMake x64...
    call :bootstrap_tool cmake "%TOOLS_DIR%\cmake"
    if errorlevel 1 goto :fail
    call :find_cmake
)
if not defined CMAKE_EXE (
    echo [ERROR] Portable CMake install succeeded but cmake.exe was not found.
    goto :fail
)

if not defined NINJA_EXE (
    echo   [MISS] Ninja not found. Downloading portable Ninja...
    call :bootstrap_tool ninja "%TOOLS_DIR%\ninja"
    if errorlevel 1 goto :fail
    call :find_ninja
)
if not defined NINJA_EXE (
    echo [ERROR] Portable Ninja install succeeded but ninja.exe was not found.
    goto :fail
)

if not defined GIT_EXE (
    echo   [MISS] Git not found. Downloading portable MinGit x64...
    call :bootstrap_tool git "%TOOLS_DIR%\git"
    if errorlevel 1 goto :fail
    call :find_git
)
if not defined GIT_EXE (
    echo [ERROR] Portable Git install succeeded but git.exe was not found.
    goto :fail
)

call :dir_of "%GCC_EXE%" GCC_DIR
call :dir_of "%CMAKE_EXE%" CMAKE_DIR
call :dir_of "%NINJA_EXE%" NINJA_DIR
call :dir_of "%GIT_EXE%" GIT_DIR

echo   [OK] GCC   : %GCC_EXE%
echo   [OK] CMake : %CMAKE_EXE%
echo   [OK] Ninja : %NINJA_EXE%
echo   [OK] Git   : %GIT_EXE%
echo.

REM Scope toolchain directories strictly to this batch process PATH
set "PATH=%GCC_DIR%;%CMAKE_DIR%;%NINJA_DIR%;%GIT_DIR%;%PATH%"

REM ------------------------------------------------------------------------
REM [2/5] Configure Release Build (Zero Host Registry Writes)
REM ------------------------------------------------------------------------
echo [2/5] Configuring Release CMake build...

set "GCC_CM=%GCC_EXE:\=/%"
set "NINJA_CM=%NINJA_EXE:\=/%"
set "GIT_CM=%GIT_EXE:\=/%"

set "DEP_ARGS="
if "%FORCE_LOCAL%"=="0" (
    if exist "%ROOT%\cmake-build-debug\_deps\raylib-src\CMakeLists.txt" (
        set "D_RAYLIB=%ROOT%\cmake-build-debug\_deps\raylib-src"
        set "DEP_ARGS=!DEP_ARGS! -DFETCHCONTENT_SOURCE_DIR_RAYLIB="!D_RAYLIB:\=/!""
    )
    if exist "%ROOT%\cmake-build-debug\_deps\enet-src\CMakeLists.txt" (
        set "D_ENET=%ROOT%\cmake-build-debug\_deps\enet-src"
        set "DEP_ARGS=!DEP_ARGS! -DFETCHCONTENT_SOURCE_DIR_ENET="!D_ENET:\=/!""
    )
    if exist "%ROOT%\cmake-build-debug\_deps\cjson-src\CMakeLists.txt" (
        set "D_CJSON=%ROOT%\cmake-build-debug\_deps\cjson-src"
        set "DEP_ARGS=!DEP_ARGS! -DFETCHCONTENT_SOURCE_DIR_CJSON="!D_CJSON:\=/!""
    )
)

"%CMAKE_EXE%" -S "%ROOT%" -B "%BUILD_DIR%" -G Ninja ^
    -DCMAKE_BUILD_TYPE=Release ^
    -DCMAKE_MAKE_PROGRAM="%NINJA_CM%" ^
    -DCMAKE_C_COMPILER="%GCC_CM%" ^
    -DGIT_EXECUTABLE="%GIT_CM%" ^
    -DCMAKE_EXPORT_NO_PACKAGE_REGISTRY=ON ^
    -DCMAKE_FIND_USE_PACKAGE_REGISTRY=OFF ^
    -DCMAKE_FIND_USE_SYSTEM_PACKAGE_REGISTRY=OFF ^
    %DEP_ARGS%
if errorlevel 1 (
    echo [ERROR] CMake configuration failed.
    goto :fail
)

findstr /C:"LUMPER_DEV_KEYS" "%BUILD_DIR%\build.ninja" >nul 2>&1
if not errorlevel 1 (
    echo [ERROR] LUMPER_DEV_KEYS leaked into Release build.ninja.
    goto :fail
)
echo   [PASS] Release configured with LUMPER_DEV_KEYS stripped.
echo.

REM ------------------------------------------------------------------------
REM [3/5] Compile Release Target & Audit Lumper Warnings
REM ------------------------------------------------------------------------
echo [3/5] Building Release lumper.exe...

set "BUILD_LOG=%LOCAL_TMP%\release_build.log"
"%CMAKE_EXE%" --build "%BUILD_DIR%" --target lumper --clean-first -j %NUMBER_OF_PROCESSORS% > "%BUILD_LOG%" 2>&1
set "BLD_RC=%ERRORLEVEL%"
type "%BUILD_LOG%"

if not "%BLD_RC%"=="0" (
    echo [ERROR] Release compilation failed with exit code %BLD_RC%.
    goto :fail
)

if not exist "%BUILD_DIR%\lumper.exe" (
    echo [ERROR] Expected binary missing: %BUILD_DIR%\lumper.exe
    goto :fail
)

call :check_lumper_warnings "%BUILD_LOG%"
if errorlevel 1 goto :fail
echo   [PASS] Release lumper.exe built with 0 Lumper compiler warnings.
echo.

REM ------------------------------------------------------------------------
REM [4/5] Stage Standalone Distribution Folder & Bundle Runtime DLLs
REM ------------------------------------------------------------------------
echo [4/5] Staging distribution folder and checking runtime DLLs...

if exist "%PKG_DIR%" rmdir /s /q "%PKG_DIR%"
if exist "%ZIP_PATH%" del /f /q "%ZIP_PATH%"
mkdir "%PKG_DIR%" >nul 2>&1

copy /y "%BUILD_DIR%\lumper.exe" "%PKG_DIR%\lumper.exe" >nul
if errorlevel 1 goto :fail

xcopy /e /i /y /q "%ROOT%\assets" "%PKG_DIR%\assets" >nul
if errorlevel 1 goto :fail

set "OBJDUMP_EXE=%GCC_DIR%\objdump.exe"
call :bundle_dlls_and_package
if errorlevel 1 goto :fail

REM ------------------------------------------------------------------------
REM [5/5] Clean Transient Scratch Folders & Print Summary
REM ------------------------------------------------------------------------
echo.
echo [5/5] Cleaning temporary scratch directories...
if exist "%DL_DIR%" rmdir /s /q "%DL_DIR%" >nul 2>&1
if exist "%LOCAL_TMP%" rmdir /s /q "%LOCAL_TMP%" >nul 2>&1

echo.
echo ========================================================================
echo   LUMPER RELEASE DISTRIBUTION READY
echo   Folder : %PKG_DIR%
echo   Zip    : %ZIP_PATH%
echo ========================================================================
endlocal
exit /b 0

REM ========================================================================
REM SUBROUTINES
REM ========================================================================

:dir_of
for %%I in ("%~1") do set "_D=%%~dpI"
if "%_D:~-1%"=="\" set "_D=%_D:~0,-1%"
set "%~2=%_D%"
exit /b 0

:find_gcc
set "GCC_EXE="
if exist "%TOOLS_DIR%\mingw" (
    for /r "%TOOLS_DIR%\mingw" %%F in (gcc.exe) do if not defined GCC_EXE set "GCC_EXE=%%~fF"
)
if defined GCC_EXE exit /b 0
if "%FORCE_LOCAL%"=="1" exit /b 0
for /f "delims=" %%F in ('where gcc.exe 2^>nul') do if not defined GCC_EXE set "GCC_EXE=%%~fF"
if defined GCC_EXE exit /b 0
for /d %%D in ("C:\Program Files\JetBrains\CLion*") do (
    if exist "%%~fD\bin\mingw\bin\gcc.exe" set "GCC_EXE=%%~fD\bin\mingw\bin\gcc.exe"
)
exit /b 0

:find_cmake
set "CMAKE_EXE="
if exist "%TOOLS_DIR%\cmake" (
    for /r "%TOOLS_DIR%\cmake" %%F in (cmake.exe) do if not defined CMAKE_EXE set "CMAKE_EXE=%%~fF"
)
if defined CMAKE_EXE exit /b 0
if "%FORCE_LOCAL%"=="1" exit /b 0
for /f "delims=" %%F in ('where cmake.exe 2^>nul') do if not defined CMAKE_EXE set "CMAKE_EXE=%%~fF"
if defined CMAKE_EXE exit /b 0
for /d %%D in ("C:\Program Files\JetBrains\CLion*") do (
    if exist "%%~fD\bin\cmake\win\x64\bin\cmake.exe" set "CMAKE_EXE=%%~fD\bin\cmake\win\x64\bin\cmake.exe"
)
exit /b 0

:find_ninja
set "NINJA_EXE="
if exist "%TOOLS_DIR%\ninja" (
    for /r "%TOOLS_DIR%\ninja" %%F in (ninja.exe) do if not defined NINJA_EXE set "NINJA_EXE=%%~fF"
)
if defined NINJA_EXE exit /b 0
if "%FORCE_LOCAL%"=="1" exit /b 0
for /f "delims=" %%F in ('where ninja.exe 2^>nul') do if not defined NINJA_EXE set "NINJA_EXE=%%~fF"
if defined NINJA_EXE exit /b 0
for /d %%D in ("C:\Program Files\JetBrains\CLion*") do (
    if exist "%%~fD\bin\ninja\win\x64\ninja.exe" set "NINJA_EXE=%%~fD\bin\ninja\win\x64\ninja.exe"
)
exit /b 0

:find_git
set "GIT_EXE="
if exist "%TOOLS_DIR%\git\cmd\git.exe" set "GIT_EXE=%TOOLS_DIR%\git\cmd\git.exe"
if not defined GIT_EXE if exist "%TOOLS_DIR%\git" (
    for /r "%TOOLS_DIR%\git" %%F in (git.exe) do if not defined GIT_EXE set "GIT_EXE=%%~fF"
)
if defined GIT_EXE exit /b 0
if "%FORCE_LOCAL%"=="1" exit /b 0
for /f "delims=" %%F in ('where git.exe 2^>nul') do if not defined GIT_EXE set "GIT_EXE=%%~fF"
if defined GIT_EXE exit /b 0
if exist "C:\Program Files\Git\cmd\git.exe" set "GIT_EXE=C:\Program Files\Git\cmd\git.exe"
exit /b 0

:bootstrap_tool
setlocal DisableDelayedExpansion
set "BT_TOOL=%~1"
set "BT_DEST=%~2"
if not exist "%DL_DIR%" mkdir "%DL_DIR%" >nul 2>&1
if not exist "%BT_DEST%" mkdir "%BT_DEST%" >nul 2>&1

powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command ^
    "$ErrorActionPreference='Stop';" ^
    "[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12;" ^
    "$tool=$env:BT_TOOL; $dest=$env:BT_DEST; $dl=$env:DL_DIR;" ^
    "$hdr=@{'User-Agent'='Lumper-Portable-Bootstrap'};" ^
    "$url=$null;" ^
    "if($tool -eq 'ninja'){" ^
    "  $url='https://github.com/ninja-build/ninja/releases/latest/download/ninja-win.zip';" ^
    "}elseif($tool -eq 'cmake'){" ^
    "  $rel=Invoke-RestMethod -Uri 'https://api.github.com/repos/Kitware/CMake/releases/latest' -Headers $hdr;" ^
    "  $url=($rel.assets | Where-Object {$_.name -match '^cmake-[0-9.]+-windows-x86_64\.zip$'} | Select-Object -First 1).browser_download_url;" ^
    "}elseif($tool -eq 'git'){" ^
    "  $rel=Invoke-RestMethod -Uri 'https://api.github.com/repos/git-for-windows/git/releases/latest' -Headers $hdr;" ^
    "  $url=($rel.assets | Where-Object {$_.name -match '^MinGit-[0-9.]+-64-bit\.zip$'} | Select-Object -First 1).browser_download_url;" ^
    "}elseif($tool -eq 'mingw'){" ^
    "  $rels=Invoke-RestMethod -Uri 'https://api.github.com/repos/brechtsanders/winlibs_mingw/releases?per_page=8' -Headers $hdr;" ^
    "  foreach($r in $rels){" ^
    "    $a=$r.assets | Where-Object {$_.name -match '^winlibs-x86_64-posix-seh-gcc-.*-mingw-w64ucrt-.*\.zip$' -and $_.name -notmatch 'llvm'} | Select-Object -First 1;" ^
    "    if(-not $a){$a=$r.assets | Where-Object {$_.name -match '^winlibs-x86_64-posix-seh-gcc-.*\.zip$' -and $_.name -notmatch 'llvm'} | Select-Object -First 1;}" ^
    "    if($a){$url=$a.browser_download_url; break;}" ^
    "  }" ^
    "}" ^
    "if(-not $url){throw ('Could not resolve portable download URL for ' + $tool);}" ^
    "$zip=Join-Path $dl ($tool + '.zip');" ^
    "Write-Host ('    GET ' + $url);" ^
    "if(Get-Command curl.exe -ErrorAction SilentlyContinue){" ^
    "  & curl.exe -fL --retry 3 -o $zip $url; if($LASTEXITCODE -ne 0){throw 'curl download failed';}" ^
    "}else{" ^
    "  Invoke-WebRequest -UseBasicParsing -Headers $hdr -Uri $url -OutFile $zip;" ^
    "}" ^
    "Write-Host ('    Extracting into ' + $dest + ' ...');" ^
    "$ok=$false;" ^
    "if(Get-Command tar.exe -ErrorAction SilentlyContinue){" ^
    "  & tar.exe -xf $zip -C $dest; if($LASTEXITCODE -eq 0){$ok=$true;}" ^
    "}" ^
    "if(-not $ok){Expand-Archive -LiteralPath $zip -DestinationPath $dest -Force;}" ^
    "Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue;"
set "BT_RC=%ERRORLEVEL%"
endlocal & exit /b %BT_RC%

:check_lumper_warnings
setlocal DisableDelayedExpansion
set "LOG_FILE=%~1"
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command ^
    "$lines=Get-Content -LiteralPath $env:LOG_FILE;" ^
    "$bad=$lines | Where-Object {$_ -match 'warning:' -and $_ -notmatch '[/\\]_deps[/\\]' -and $_ -notmatch '[/\\]cmake-build-' -and $_ -notmatch '[/\\]build-release[/\\]' -and ($_ -match '[/\\]src[/\\]' -or $_ -match '[/\\]main\.c')};" ^
    "if($bad){$bad | ForEach-Object {Write-Host $_ -ForegroundColor Red}; exit 1;}"
set "W_RC=%ERRORLEVEL%"
endlocal & exit /b %W_RC%

:bundle_dlls_and_package
setlocal DisableDelayedExpansion
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command ^
    "$ErrorActionPreference='Stop';" ^
    "$exe=Join-Path $env:PKG_DIR 'lumper.exe';" ^
    "$dlls=@();" ^
    "if(Test-Path $env:OBJDUMP_EXE){" ^
    "  $m=& $env:OBJDUMP_EXE -p $exe 2>$null | Select-String -Pattern 'DLL Name:\s+(\S+)';" ^
    "  foreach($l in $m){" ^
    "    $n=$l.Matches[0].Groups[1].Value;" ^
    "    $src=Join-Path $env:GCC_DIR $n;" ^
    "    if(Test-Path $src){Copy-Item -LiteralPath $src -Destination (Join-Path $env:PKG_DIR $n) -Force; $dlls+=$n;}" ^
    "  }" ^
    "}" ^
    "if($dlls.Count -gt 0){Write-Host ('  [OK]   Bundled runtime DLLs: ' + ($dlls -join ', '));}" ^
    "else{Write-Host '  [PASS] Zero external MinGW DLL dependencies required.';}" ^
    "$readme=@('" ^
    "'LUMPER v0.1.0 - 2-Player Co-op Action Platformer'," ^
    "'================================================'," ^
    "''," ^
    "'Run lumper.exe (keep the assets/ folder alongside the executable).'," ^
    "''," ^
    "'CONTROLS'," ^
    "'--------'," ^
    "'Move             : WASD / Arrows         | Left Stick / D-Pad'," ^
    "'Jump / Wall-Jump : Z / Space / K         | A / Cross'," ^
    "'Shoot / Charge   : X / J (Hold=Charge)   | X / Square / RT'," ^
    "'Dash / Air-Dash  : C / Left Shift / L    | B / Circle / RB / LT'," ^
    "'Drop Catwalk     : Down + Jump           | Down + Jump'," ^
    "'Pause            : Esc / P               | Start / Options'," ^
    "'Int/Fit / Full   : F2 / F11 / Alt+Enter'," ^
    "''," ^
    "'2-PLAYER ONLINE CO-OP (ENET UDP)'," ^
    "'--------------------------------'," ^
    "'1. Title -> ONLINE CO-OP (2P).'," ^
    "'2. P1 selects HOST (P1), Port (27015), Start Stage -> START HOSTING.'," ^
    "'3. P2 selects CLIENT (P2), Host IP and Port -> CONNECT TO HOST.'," ^
    "'4. Host selects DEPLOY CO-OP MISSION once both show READY.'," ^
    "''," ^
    "'Built in C99 with Raylib 5.5, ENet v1.3.18, and cJSON v1.7.18.'," ^
    "'Visual & SFX assets: CC0 Public Domain (Kenney, MattWalkden). SFX-only.'" ^
    "') -join [Environment]::NewLine;" ^
    "[System.IO.File]::WriteAllText((Join-Path $env:PKG_DIR 'README.txt'), $readme, (New-Object System.Text.UTF8Encoding($false)));" ^
    "Compress-Archive -Path $env:PKG_DIR -DestinationPath $env:ZIP_PATH -Force;" ^
    "$exeKb=[Math]::Round((Get-Item $exe).Length/1KB,1);" ^
    "$zipMb=[Math]::Round((Get-Item $env:ZIP_PATH).Length/1MB,2);" ^
    "$ac=(Get-ChildItem (Join-Path $env:PKG_DIR 'assets') -Recurse -File).Count;" ^
    "Write-Host ('  [OK]   lumper.exe : ' + $exeKb + ' KB');" ^
    "Write-Host ('  [OK]   Zip Archive: ' + $zipMb + ' MB (' + $ac + ' assets)');"
set "P_RC=%ERRORLEVEL%"
endlocal & exit /b %P_RC%

:fail
if exist "%DL_DIR%" rmdir /s /q "%DL_DIR%" >nul 2>&1
if exist "%LOCAL_TMP%" rmdir /s /q "%LOCAL_TMP%" >nul 2>&1
echo.
echo [FAILED] Lumper Release build did not complete.
endlocal
exit /b 1
'@

# Windows .bat files require CRLF and NO UTF-8 BOM
$batCrlf = ($batContent -replace "`r`n", "`n" -replace "`r", "`n") -replace "`n", "`r`n"
[System.IO.File]::WriteAllText((Join-Path $root "build_release.bat"), $batCrlf, $utf8NoBom)
Write-Host "  [OK] Created build_release.bat (CRLF, UTF-8 no BOM)" -ForegroundColor Green

# Update .gitignore so portable toolchain & build-release stay untracked
$giPath = Join-Path $root ".gitignore"
$giText = if (Test-Path $giPath) { ([System.IO.File]::ReadAllText($giPath)) -replace "`r`n", "`n" } else { "" }
$changed = $false
foreach ($entry in @(".tools/", "build-release/", "dist/")) {
    if ($giText -notmatch "(?m)^$([regex]::Escape($entry))$") {
        if ($giText.Length -gt 0 -and -not $giText.EndsWith("`n")) { $giText += "`n" }
        $giText += "$entry`n"
        $changed = $true
    }
}
if ($changed) {
    [System.IO.File]::WriteAllText($giPath, $giText, $utf8NoBom)
    Write-Host "  [OK] Updated .gitignore (.tools/, build-release/, dist/)" -ForegroundColor Green
}

Write-Host ""
Write-Host "Ready! Run .\build_release.bat (or .\build_release.bat --portable to force local .tools\ downloads)." -ForegroundColor Cyan