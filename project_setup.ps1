
# Run from inside your /lumper project directory
param(
    [string]$ProjectPath = "."
)

$ErrorActionPreference = "Stop"
$root = Resolve-Path $ProjectPath

# 1. Directory Structure
$dirs = @(
    "src/core",
    "src/input",
    "src/physics",
    "src/entities",
    "src/levels",
    "src/render",
    "src/net",
    "src/audio",
    "src/ui",
    "assets/fonts",
    "assets/levels",
    "assets/shaders",
    "assets/sfx/scifi",
    "assets/sfx/impact",
    "assets/sfx/digital",
    "assets/sfx/ui",
    "assets/sprites/warfare",
    "assets/sprites/spacerunner",
    "assets/sprites/projectiles",
    "assets/sprites/vfx",
    "assets/tilesets/base",
    "assets/tilesets/industrial",
    "assets/tilesets/blocks",
    "assets/ui/scifi",
    "assets/ui/prompts",
    "docs"
)

foreach ($d in $dirs) {
    $full = Join-Path $root $d
    if (-not (Test-Path $full)) {
        New-Item -ItemType Directory -Path $full -Force | Out-Null
    }
}

# Helper to create file only if it doesn't already exist
function New-StubFile {
    param([string]$RelPath, [string]$Content)
    $full = Join-Path $root $RelPath
    if (-not (Test-Path $full)) {
        Set-Content -Path $full -Value $Content -Encoding UTF8
        Write-Host "  [+] Created $RelPath" -ForegroundColor Cyan
    } else {
        Write-Host "  [=] Kept existing $RelPath" -ForegroundColor DarkGray
    }
}

# 2. Header-only files
$headerOnly = @(
    @{ Path = "src/core/config.h";      Guard = "LUMPER_CONFIG_H" },
    @{ Path = "src/net/net.h";          Guard = "LUMPER_NET_H" },
    @{ Path = "src/net/net_protocol.h"; Guard = "LUMPER_NET_PROTOCOL_H" }
)

foreach ($h in $headerOnly) {
    $content = @"
#ifndef $($h.Guard)
#define $($h.Guard)

/* Lumper EPC Module Header - To be implemented in assigned phase */

#endif /* $($h.Guard) */
"@
    New-StubFile -RelPath $h.Path -Content $content
}

# 3. Paired .h / .c modules
$modules = @(
    @{ Base = "src/core/app";           Guard = "LUMPER_APP_H";           Sym = "lumper_app_stub" },
    @{ Base = "src/core/game_state";    Guard = "LUMPER_GAME_STATE_H";    Sym = "lumper_game_state_stub" },
    @{ Base = "src/core/assets";        Guard = "LUMPER_ASSETS_H";        Sym = "lumper_assets_stub" },
    @{ Base = "src/input/input";        Guard = "LUMPER_INPUT_H";         Sym = "lumper_input_stub" },
    @{ Base = "src/physics/physics";    Guard = "LUMPER_PHYSICS_H";       Sym = "lumper_physics_stub" },
    @{ Base = "src/entities/player";    Guard = "LUMPER_PLAYER_H";        Sym = "lumper_player_stub" },
    @{ Base = "src/entities/enemy";     Guard = "LUMPER_ENEMY_H";         Sym = "lumper_enemy_stub" },
    @{ Base = "src/entities/projectile";Guard = "LUMPER_PROJECTILE_H";    Sym = "lumper_projectile_stub" },
    @{ Base = "src/levels/level";       Guard = "LUMPER_LEVEL_H";         Sym = "lumper_level_stub" },
    @{ Base = "src/render/renderer";    Guard = "LUMPER_RENDERER_H";      Sym = "lumper_renderer_stub" },
    @{ Base = "src/render/shaders";     Guard = "LUMPER_SHADERS_H";       Sym = "lumper_shaders_stub" },
    @{ Base = "src/audio/audio";        Guard = "LUMPER_AUDIO_H";         Sym = "lumper_audio_stub" },
    @{ Base = "src/ui/menu_start";      Guard = "LUMPER_MENU_START_H";    Sym = "lumper_menu_start_stub" },
    @{ Base = "src/ui/menu_pause";      Guard = "LUMPER_MENU_PAUSE_H";    Sym = "lumper_menu_pause_stub" },
    @{ Base = "src/ui/hud";             Guard = "LUMPER_HUD_H";           Sym = "lumper_hud_stub" },
    @{ Base = "src/ui/scene_credits";   Guard = "LUMPER_SCENE_CREDITS_H"; Sym = "lumper_scene_credits_stub" }
)

foreach ($m in $modules) {
    $hdrName = Split-Path "$($m.Base).h" -Leaf
    $hContent = @"
#ifndef $($m.Guard)
#define $($m.Guard)

void $($m.Sym)(void);

#endif /* $($m.Guard) */
"@
    $cContent = @"
#include "$hdrName"

void $($m.Sym)(void) {
    /* Implemented in assigned EPC phase */
}
"@
    New-StubFile -RelPath "$($m.Base).h" -Content $hContent
    New-StubFile -RelPath "$($m.Base).c" -Content $cContent
}

# 4. Isolated ENet & Net Session C files (prevents windows.h / raylib.h conflicts)
New-StubFile -RelPath "src/net/net_transport.c" -Content @"
#include "net/net.h"
#include <enet/enet.h>

int lumper_net_transport_stub(void) {
    return (int)ENET_VERSION;
}
"@

New-StubFile -RelPath "src/net/net_session.c" -Content @"
#include "net/net.h"
#include "net/net_protocol.h"

int lumper_net_session_stub(void) {
    return 0;
}
"@

# 5. Placeholder Shaders & Level JSON files
New-StubFile -RelPath "assets/shaders/hit_frame.fs" -Content @"
#version 330
in vec2 fragTexCoord;
in vec4 fragColor;
uniform sampler2D texture0;
out vec4 finalColor;
void main() {
    finalColor = texture(texture0, fragTexCoord) * fragColor;
}
"@

for ($i = 1; $i -le 5; $i++) {
    $lvlFile = "assets/levels/level_0$i.json"
    New-StubFile -RelPath $lvlFile -Content @"
{
  "id": $i,
  "name": "Stage 0$i",
  "tile_size": 16,
  "width": 60,
  "height": 17,
  "tiles": []
}
"@
}

# 6. Write CMakeLists.txt (backing up existing file if present)
$existingCmake = Get-ChildItem -Path $root -File | Where-Object { $_.Name -ieq "CMakeLists.txt" } | Select-Object -First 1
if ($existingCmake) {
    Copy-Item -Path $existingCmake.FullName -Destination (Join-Path $root "CMakeLists.txt.bak") -Force
    Write-Host "  [!] Backed up existing $($existingCmake.Name) -> CMakeLists.txt.bak" -ForegroundColor Yellow
    if ($existingCmake.Name -cne "CMakeLists.txt") {
        Remove-Item -Path $existingCmake.FullName -Force
    }
}

$cmakeContent = @'
cmake_minimum_required(VERSION 3.20)
project(lumper VERSION 0.1.0 LANGUAGES C)

set(CMAKE_C_STANDARD 99)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS OFF)

set(CMAKE_POLICY_VERSION_MINIMUM 3.5 CACHE STRING "" FORCE)

include(FetchContent)
set(FETCHCONTENT_QUIET OFF)

# --- 1. Raylib 5.5 ---
set(BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(BUILD_GAMES OFF CACHE BOOL "" FORCE)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)

FetchContent_Declare(
    raylib
    GIT_REPOSITORY https://github.com/raysan5/raylib.git
    GIT_TAG        5.5
    GIT_SHALLOW    TRUE
)

# --- 2. ENet v1.3.18 ---
FetchContent_Declare(
    enet
    GIT_REPOSITORY https://github.com/lsalzman/enet.git
    GIT_TAG        v1.3.18
    GIT_SHALLOW    TRUE
)

# --- 3. cJSON v1.7.18 ---
set(ENABLE_CJSON_TEST OFF CACHE BOOL "" FORCE)
set(ENABLE_CJSON_UTILS OFF CACHE BOOL "" FORCE)
set(CJSON_OVERRIDE_BUILD_SHARED_LIBS ON CACHE BOOL "" FORCE)
set(CJSON_BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)

FetchContent_Declare(
    cjson
    GIT_REPOSITORY https://github.com/DaveGamble/cJSON.git
    GIT_TAG        v1.7.18
    GIT_SHALLOW    TRUE
)

FetchContent_MakeAvailable(raylib enet cjson)

set(LUMPER_SOURCES
    main.c
    src/core/app.c
    src/core/game_state.c
    src/core/assets.c
    src/input/input.c
    src/physics/physics.c
    src/entities/player.c
    src/entities/enemy.c
    src/entities/projectile.c
    src/levels/level.c
    src/render/renderer.c
    src/render/shaders.c
    src/net/net_transport.c
    src/net/net_session.c
    src/audio/audio.c
    src/ui/menu_start.c
    src/ui/menu_pause.c
    src/ui/hud.c
    src/ui/scene_credits.c
)

add_executable(lumper ${LUMPER_SOURCES})

target_include_directories(lumper PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/src
    ${enet_SOURCE_DIR}/include
    ${cjson_SOURCE_DIR}
)

target_link_libraries(lumper PRIVATE
    raylib
    enet
    cjson
)

if(WIN32)
    target_link_libraries(lumper PRIVATE ws2_32 winmm)
elseif(UNIX AND NOT APPLE)
    target_link_libraries(lumper PRIVATE m pthread dl rt X11)
endif()

if(MSVC)
    target_compile_options(lumper PRIVATE /W4)
else()
    target_compile_options(lumper PRIVATE -Wall -Wextra -Wpedantic)
endif()

add_custom_command(TARGET lumper POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_directory
        "${CMAKE_CURRENT_SOURCE_DIR}/assets"
        "$<TARGET_FILE_DIR:lumper>/assets"
    COMMENT "Syncing Lumper assets to build directory..."
)
'@

Set-Content -Path (Join-Path $root "CMakeLists.txt") -Value $cmakeContent -Encoding UTF8
Write-Host "`nLumper EPC scaffold complete! Reload the CMake project in CLion to fetch Raylib, ENet, and cJSON." -ForegroundColor Green
