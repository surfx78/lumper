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
set(ENABLE_CJSON_UNINSTALL OFF CACHE BOOL "" FORCE)
set(ENABLE_CUSTOM_COMPILER_FLAGS OFF CACHE BOOL "" FORCE)
set(ENABLE_TARGET_EXPORT OFF CACHE BOOL "" FORCE)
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

target_compile_definitions(lumper PRIVATE
    $<$<CONFIG:Debug>:LUMPER_DEV_KEYS>
)

add_custom_command(TARGET lumper POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_directory
        "${CMAKE_CURRENT_SOURCE_DIR}/assets"
        "$<TARGET_FILE_DIR:lumper>/assets"
    COMMENT "Syncing Lumper assets to build directory..."
)
