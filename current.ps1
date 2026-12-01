# Run from inside C:\Users\microsoft\CLionProjects\lumper
param(
    [string]$ProjectPath = "."
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path $ProjectPath).Path
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-ProjectFile {
    param([string]$RelPath, [string]$Content)
    $full = Join-Path $root $RelPath
    $dir = Split-Path $full -Parent
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($full, $Content, $utf8NoBom)
    Write-Host "  [OK] $RelPath" -ForegroundColor Cyan
}

Write-Host "Deploying Lumper Phase 5 (Full Enemy Roster, Pickups, Boss Doors & 5 Stage Bosses)..." -ForegroundColor Yellow

# ------------------------------------------------------------------------------
# 1. src/core/config.h
# ------------------------------------------------------------------------------
Write-ProjectFile "src/core/config.h" @'
#ifndef LUMPER_CONFIG_H
#define LUMPER_CONFIG_H

/* Build & Window Defaults */
#define LUMPER_GAME_TITLE        "LUMPER"
#define LUMPER_VERSION_STR       "0.5.0-phase5"
#define LUMPER_WINDOW_WIDTH      1280
#define LUMPER_WINDOW_HEIGHT     720

/* Crisp 16:9 Virtual Pixel Canvas */
#define LUMPER_VIRTUAL_WIDTH     480
#define LUMPER_VIRTUAL_HEIGHT    270
#define LUMPER_TILE_SIZE         16

/* Deterministic Fixed Simulation Step */
#define LUMPER_FIXED_HZ          60
#define LUMPER_FIXED_DT          (1.0f / 60.0f)
#define LUMPER_MAX_FRAME_DT      0.10f

/* Campaign & Online Multiplayer Limits (Locked EPC Spec) */
#define LUMPER_TOTAL_LEVELS      5
#define LUMPER_MAX_PLAYERS       2
#define LUMPER_NET_DEFAULT_PORT  27015

/* Controller Tuning */
#define LUMPER_STICK_DEADZONE    0.25f
#define LUMPER_TRIGGER_THRESHOLD 0.50f

/* Level Grid Capacity */
#define LUMPER_MAX_LEVEL_W       128
#define LUMPER_MAX_LEVEL_H       32

#endif /* LUMPER_CONFIG_H */
'@

# ------------------------------------------------------------------------------
# 2. src/core/assets.h & src/core/assets.c (adds full enemy & 120px Drill Boss)
# ------------------------------------------------------------------------------
Write-ProjectFile "src/core/assets.h" @'
#ifndef LUMPER_ASSETS_H
#define LUMPER_ASSETS_H

#include <raylib.h>
#include <stdbool.h>

typedef enum TextureAssetId {
    TEX_PLAYER_IDLE = 0,
    TEX_PLAYER_RUN,
    TEX_PLAYER_JUMP,
    TEX_PLAYER_DEATH,
    TEX_VFX_DUST,
    TEX_VFX_SPARKLE,
    TEX_VFX_EXPLOSION_SMALL,
    TEX_VFX_EXPLOSION_BIG,
    TEX_VFX_HIT_SPARKS,
    TEX_VFX_BULLET_IMPACTS,
    TEX_VFX_MUZZLE_FLASHES,
    TEX_VFX_CHARGE_RING_1,
    TEX_VFX_CHARGE_RING_2,
    TEX_PROJ_BULLETS,
    TEX_PROJ_RPG,
    TEX_ENEMY_WASP,
    TEX_ENEMY_SPIDER,
    TEX_ENEMY_SCARAB,
    TEX_ENEMY_HORNET,
    TEX_ENEMY_CENTIPEDE,
    TEX_ENEMY_ALIEN_IDLE,
    TEX_ENEMY_ALIEN_RUN,
    TEX_ENEMY_ALIEN_JUMP,
    TEX_BOSS_DRILL_FRONT,
    TEX_BOSS_DRILL_BACK,
    TEX_TILES_STONE,
    TEX_TILES_ROCK,
    TEX_TILES_MARBLE,
    TEX_TILES_INDUSTRIAL,
    TEX_TILES_RUNNER,
    TEX_UI_PROMPTS,
    TEX_PICKUP_ENERGY,
    TEX_COUNT
} TextureAssetId;

typedef struct Assets {
    Texture2D textures[TEX_COUNT];
    bool tex_loaded[TEX_COUNT];
    int tex_bottom_pad[TEX_COUNT];

    Font font_ui;
    Font font_title;
    bool font_ui_loaded;
    bool font_title_loaded;
} Assets;

void assets_init(Assets *a);
void assets_shutdown(Assets *a);
bool assets_has_texture(const Assets *a, TextureAssetId id);
Texture2D assets_get_texture(const Assets *a, TextureAssetId id);
int assets_get_bottom_pad(const Assets *a, TextureAssetId id);

void assets_draw_text(const Assets *a, const char *text, int x, int y, int font_size, Color color);
int assets_measure_text(const Assets *a, const char *text, int font_size);

#endif /* LUMPER_ASSETS_H */
'@

Write-ProjectFile "src/core/assets.c" @'
#include "core/assets.h"

#include <math.h>
#include <stddef.h>
#include <string.h>

static const char *k_texture_paths[TEX_COUNT] = {
    "assets/sprites/spacerunner/Astronaut_Idle.png",
    "assets/sprites/spacerunner/Astronaut_Run.png",
    "assets/sprites/spacerunner/Astronaut_Jump.png",
    "assets/sprites/spacerunner/Astronaut_Death.png",
    "assets/sprites/vfx/dust.png",
    "assets/sprites/vfx/sparkle.png",
    "assets/sprites/vfx/small_explosion.png",
    "assets/sprites/vfx/big_explosion.png",
    "assets/sprites/vfx/hit_sparks.png",
    "assets/sprites/vfx/bullet_impacts.png",
    "assets/sprites/vfx/muzzle_flashes.png",
    "assets/sprites/vfx/charge_ring_01.png",
    "assets/sprites/vfx/charge_ring_02.png",
    "assets/sprites/projectiles/bullets_plasma.png",
    "assets/sprites/projectiles/rpg_round.png",
    "assets/sprites/warfare/Wasp.png",
    "assets/sprites/warfare/Spider.png",
    "assets/sprites/warfare/Scarab.png",
    "assets/sprites/warfare/Hornet.png",
    "assets/sprites/warfare/Centipede.png",
    "assets/sprites/spacerunner/Alien_idle.png",
    "assets/sprites/spacerunner/Alien_run.png",
    "assets/sprites/spacerunner/Alien_jump.png",
    "assets/sprites/spacerunner/Drill_Front.png",
    "assets/sprites/spacerunner/Drill_Back.png",
    "assets/tilesets/blocks/stone_packed.png",
    "assets/tilesets/blocks/rock_packed.png",
    "assets/tilesets/blocks/marble_packed.png",
    "assets/tilesets/industrial/tilemap_packed.png",
    "assets/sprites/spacerunner/RunnerTileSet.png",
    "assets/ui/prompts/input_prompts_16x.png",
    "assets/sprites/spacerunner/EnergyPack.png"
};

static int detect_bottom_alpha_pad(Image img) {
    if (img.data == NULL || img.width <= 0 || img.height <= 0) {
        return 0;
    }
    Color *pixels = LoadImageColors(img);
    if (!pixels) {
        return 0;
    }
    int pad = 0;
    for (int y = img.height - 1; y >= 0; --y) {
        bool row_empty = true;
        for (int x = 0; x < img.width; ++x) {
            if (pixels[y * img.width + x].a > 10) {
                row_empty = false;
                break;
            }
        }
        if (row_empty) {
            pad++;
        } else {
            break;
        }
    }
    UnloadImageColors(pixels);
    return pad;
}

void assets_init(Assets *a) {
    memset(a, 0, sizeof(*a));

    for (int i = 0; i < TEX_COUNT; ++i) {
        if (FileExists(k_texture_paths[i])) {
            Image img = LoadImage(k_texture_paths[i]);
            if (img.data != NULL) {
                a->tex_bottom_pad[i] = detect_bottom_alpha_pad(img);
                Texture2D tex = LoadTextureFromImage(img);
                UnloadImage(img);
                if (tex.id > 0) {
                    SetTextureFilter(tex, TEXTURE_FILTER_POINT);
                    a->textures[i] = tex;
                    a->tex_loaded[i] = true;
                }
            }
        }
    }

    if (FileExists("assets/fonts/mini_square.ttf")) {
        a->font_ui = LoadFontEx("assets/fonts/mini_square.ttf", 10, NULL, 0);
        if (a->font_ui.texture.id > 0) {
            SetTextureFilter(a->font_ui.texture, TEXTURE_FILTER_POINT);
            a->font_ui_loaded = true;
        }
    }

    if (FileExists("assets/fonts/future.ttf")) {
        a->font_title = LoadFontEx("assets/fonts/future.ttf", 32, NULL, 0);
        if (a->font_title.texture.id > 0) {
            SetTextureFilter(a->font_title.texture, TEXTURE_FILTER_POINT);
            a->font_title_loaded = true;
        }
    }
}

void assets_shutdown(Assets *a) {
    for (int i = 0; i < TEX_COUNT; ++i) {
        if (a->tex_loaded[i] && a->textures[i].id > 0) {
            UnloadTexture(a->textures[i]);
            a->tex_loaded[i] = false;
        }
    }

    if (a->font_ui_loaded) {
        UnloadFont(a->font_ui);
        a->font_ui_loaded = false;
    }
    if (a->font_title_loaded) {
        UnloadFont(a->font_title);
        a->font_title_loaded = false;
    }
}

bool assets_has_texture(const Assets *a, TextureAssetId id) {
    if (!a || id < 0 || id >= TEX_COUNT) {
        return false;
    }
    return a->tex_loaded[id];
}

Texture2D assets_get_texture(const Assets *a, TextureAssetId id) {
    return a->textures[id];
}

int assets_get_bottom_pad(const Assets *a, TextureAssetId id) {
    if (!a || id < 0 || id >= TEX_COUNT || !a->tex_loaded[id]) {
        return 0;
    }
    return a->tex_bottom_pad[id];
}

void assets_draw_text(const Assets *a, const char *text, int x, int y, int font_size, Color color) {
    if (!text) return;

    if (a != NULL) {
        if (font_size >= 16 && a->font_title_loaded) {
            DrawTextEx(a->font_title, text, (Vector2){ (float)x, (float)y }, (float)font_size, 1.0f, color);
            return;
        }
        if (a->font_ui_loaded) {
            DrawTextEx(a->font_ui, text, (Vector2){ (float)x, (float)y }, (float)font_size, 1.0f, color);
            return;
        }
    }
    DrawText(text, x, y, font_size, color);
}

int assets_measure_text(const Assets *a, const char *text, int font_size) {
    if (!text) return 0;

    if (a != NULL) {
        if (font_size >= 16 && a->font_title_loaded) {
            Vector2 sz = MeasureTextEx(a->font_title, text, (float)font_size, 1.0f);
            return (int)ceilf(sz.x);
        }
        if (a->font_ui_loaded) {
            Vector2 sz = MeasureTextEx(a->font_ui, text, (float)font_size, 1.0f);
            return (int)ceilf(sz.x);
        }
    }
    return MeasureText(text, font_size);
}
'@

# ------------------------------------------------------------------------------
# 3. src/levels/level.h & src/levels/level.c (Boss Shutter Door + Sealed Portal)
# ------------------------------------------------------------------------------
Write-ProjectFile "src/levels/level.h" @'
#ifndef LUMPER_LEVEL_H
#define LUMPER_LEVEL_H

#include "core/assets.h"
#include "core/config.h"

#include <raylib.h>
#include <stdbool.h>
#include <stdint.h>

typedef enum TileType {
    TILE_EMPTY = 0,
    TILE_SOLID = 1,
    TILE_ONEWAY = 2,
    TILE_HAZARD = 3,
    TILE_GOAL = 4,
    TILE_SOLID_ACCENT = 5
} TileType;

typedef struct Level {
    int id;
    int biome;
    char name[64];

    int width;
    int height;
    int tile_size;

    Vector2 spawn_p1;
    Vector2 spawn_p2;

    /* Boss Arena Door & Progression Lock */
    int boss_door_x; /* tile column of boss shutter (-1 if none) */
    bool boss_door_locked;
    bool boss_defeated;

    uint8_t tiles[LUMPER_MAX_LEVEL_H][LUMPER_MAX_LEVEL_W];
} Level;

bool level_load(Level *lvl, int level_id);
TileType level_get_tile(const Level *lvl, int tx, int ty);
bool level_is_solid(const Level *lvl, int tx, int ty);
bool level_is_oneway(const Level *lvl, int tx, int ty);
bool level_is_hazard(const Level *lvl, int tx, int ty);
bool level_is_goal(const Level *lvl, int tx, int ty);

float level_pixel_width(const Level *lvl);
float level_pixel_height(const Level *lvl);

void level_render(const Level *lvl, const Assets *assets, Vector2 cam_pos, float time_sec);

#endif /* LUMPER_LEVEL_H */
'@

Write-ProjectFile "src/levels/level.c" @'
#include "levels/level.h"

#include <cJSON.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static uint8_t char_to_tile(char ch) {
    switch (ch) {
        case '#': return (uint8_t)TILE_SOLID;
        case 'B': return (uint8_t)TILE_SOLID_ACCENT;
        case '=': return (uint8_t)TILE_ONEWAY;
        case '^': return (uint8_t)TILE_HAZARD;
        case 'G': return (uint8_t)TILE_GOAL;
        default:  return (uint8_t)TILE_EMPTY;
    }
}

static void level_build_fallback(Level *lvl, int level_id) {
    memset(lvl, 0, sizeof(*lvl));
    lvl->id = level_id;
    lvl->biome = level_id;
    lvl->width = 96;
    lvl->height = 20;
    lvl->tile_size = LUMPER_TILE_SIZE;
    lvl->boss_door_x = 66;
    snprintf(lvl->name, sizeof(lvl->name), "FALLBACK SECTOR 0%d", level_id);

    for (int x = 0; x < lvl->width; ++x) {
        lvl->tiles[16][x] = TILE_SOLID;
        lvl->tiles[17][x] = TILE_SOLID;
        lvl->tiles[18][x] = TILE_SOLID;
        lvl->tiles[19][x] = TILE_SOLID;
    }
    for (int y = 0; y < lvl->height; ++y) {
        lvl->tiles[y][0] = TILE_SOLID;
        lvl->tiles[y][lvl->width - 1] = TILE_SOLID;
    }
    lvl->tiles[14][lvl->width - 4] = TILE_GOAL;
    lvl->tiles[15][lvl->width - 4] = TILE_GOAL;
    lvl->spawn_p1 = (Vector2){ 48.0f, 200.0f };
    lvl->spawn_p2 = (Vector2){ 72.0f, 200.0f };
}

bool level_load(Level *lvl, int level_id) {
    char path[128];
    snprintf(path, sizeof(path), "assets/levels/level_0%d.json", level_id);

    if (!FileExists(path)) {
        level_build_fallback(lvl, level_id);
        return false;
    }

    char *raw = LoadFileText(path);
    if (!raw) {
        level_build_fallback(lvl, level_id);
        return false;
    }

    cJSON *root = cJSON_Parse(raw);
    UnloadFileText(raw);
    if (!root) {
        level_build_fallback(lvl, level_id);
        return false;
    }

    memset(lvl, 0, sizeof(*lvl));
    lvl->id = level_id;
    lvl->biome = level_id;
    lvl->tile_size = LUMPER_TILE_SIZE;
    lvl->boss_door_x = 66;
    lvl->boss_door_locked = false;
    lvl->boss_defeated = false;

    const cJSON *j_name = cJSON_GetObjectItemCaseSensitive(root, "name");
    if (cJSON_IsString(j_name) && j_name->valuestring) {
        strncpy(lvl->name, j_name->valuestring, sizeof(lvl->name) - 1);
    } else {
        snprintf(lvl->name, sizeof(lvl->name), "STAGE 0%d", level_id);
    }

    const cJSON *j_biome = cJSON_GetObjectItemCaseSensitive(root, "biome");
    if (cJSON_IsNumber(j_biome)) {
        lvl->biome = j_biome->valueint;
    }

    const cJSON *j_door = cJSON_GetObjectItemCaseSensitive(root, "boss_door_x");
    if (cJSON_IsNumber(j_door)) {
        lvl->boss_door_x = j_door->valueint;
    }

    const cJSON *j_w = cJSON_GetObjectItemCaseSensitive(root, "width");
    const cJSON *j_h = cJSON_GetObjectItemCaseSensitive(root, "height");
    lvl->width  = cJSON_IsNumber(j_w) ? j_w->valueint : 96;
    lvl->height = cJSON_IsNumber(j_h) ? j_h->valueint : 20;

    if (lvl->width > LUMPER_MAX_LEVEL_W)  lvl->width = LUMPER_MAX_LEVEL_W;
    if (lvl->height > LUMPER_MAX_LEVEL_H) lvl->height = LUMPER_MAX_LEVEL_H;
    if (lvl->width < 20)  lvl->width = 20;
    if (lvl->height < 12) lvl->height = 12;

    lvl->spawn_p1 = (Vector2){ 48.0f, 128.0f };
    lvl->spawn_p2 = (Vector2){ 72.0f, 128.0f };

    const cJSON *j_sp1 = cJSON_GetObjectItemCaseSensitive(root, "spawn_p1");
    if (cJSON_IsArray(j_sp1) && cJSON_GetArraySize(j_sp1) >= 2) {
        lvl->spawn_p1.x = (float)cJSON_GetArrayItem(j_sp1, 0)->valuedouble * (float)lvl->tile_size;
        lvl->spawn_p1.y = (float)cJSON_GetArrayItem(j_sp1, 1)->valuedouble * (float)lvl->tile_size;
    }

    const cJSON *j_sp2 = cJSON_GetObjectItemCaseSensitive(root, "spawn_p2");
    if (cJSON_IsArray(j_sp2) && cJSON_GetArraySize(j_sp2) >= 2) {
        lvl->spawn_p2.x = (float)cJSON_GetArrayItem(j_sp2, 0)->valuedouble * (float)lvl->tile_size;
        lvl->spawn_p2.y = (float)cJSON_GetArrayItem(j_sp2, 1)->valuedouble * (float)lvl->tile_size;
    }

    const cJSON *j_rows = cJSON_GetObjectItemCaseSensitive(root, "rows");
    if (cJSON_IsArray(j_rows)) {
        int row_count = cJSON_GetArraySize(j_rows);
        if (row_count > lvl->height) row_count = lvl->height;
        for (int y = 0; y < row_count; ++y) {
            const cJSON *j_row = cJSON_GetArrayItem(j_rows, y);
            if (!cJSON_IsString(j_row) || !j_row->valuestring) continue;
            const char *s = j_row->valuestring;
            size_t len = strlen(s);
            for (int x = 0; x < lvl->width && (size_t)x < len; ++x) {
                lvl->tiles[y][x] = char_to_tile(s[x]);
            }
        }
    }

    cJSON_Delete(root);
    return true;
}

TileType level_get_tile(const Level *lvl, int tx, int ty) {
    if (tx < 0 || tx >= lvl->width) {
        return TILE_SOLID;
    }
    if (ty < 0) {
        return TILE_EMPTY;
    }
    if (ty >= lvl->height) {
        return TILE_EMPTY;
    }
    /* Locked Boss Shutter seals the entire column so players & bosses stay inside */
    if (lvl->boss_door_locked && lvl->boss_door_x > 0 && tx == lvl->boss_door_x && ty < 16) {
        return TILE_SOLID_ACCENT;
    }
    return (TileType)lvl->tiles[ty][tx];
}

bool level_is_solid(const Level *lvl, int tx, int ty) {
    TileType t = level_get_tile(lvl, tx, ty);
    return (t == TILE_SOLID || t == TILE_SOLID_ACCENT);
}

bool level_is_oneway(const Level *lvl, int tx, int ty) {
    return level_get_tile(lvl, tx, ty) == TILE_ONEWAY;
}

bool level_is_hazard(const Level *lvl, int tx, int ty) {
    return level_get_tile(lvl, tx, ty) == TILE_HAZARD;
}

bool level_is_goal(const Level *lvl, int tx, int ty) {
    /* Exit Teleport Portal only activates once the Stage Boss is defeated! */
    if (lvl->boss_door_x > 0 && !lvl->boss_defeated) {
        return false;
    }
    return level_get_tile(lvl, tx, ty) == TILE_GOAL;
}

float level_pixel_width(const Level *lvl) {
    return (float)(lvl->width * lvl->tile_size);
}

float level_pixel_height(const Level *lvl) {
    return (float)(lvl->height * lvl->tile_size);
}

static void get_biome_palette(int biome,
                              Color *sky_top, Color *sky_bot,
                              Color *tile_tint, Color *accent_col,
                              TextureAssetId *sheet_id) {
    switch (biome) {
        case 2: /* Iron Foundry */
            *sky_top    = (Color){ 18, 10, 12, 255 };
            *sky_bot    = (Color){ 56, 24, 16, 255 };
            *tile_tint  = (Color){ 210, 160, 130, 255 };
            *accent_col = (Color){ 255, 132, 48, 255 };
            *sheet_id   = TEX_TILES_ROCK;
            break;
        case 3: /* Cryo-Bio Lab */
            *sky_top    = (Color){ 6, 18, 24, 255 };
            *sky_bot    = (Color){ 16, 52, 62, 255 };
            *tile_tint  = (Color){ 150, 220, 235, 255 };
            *accent_col = (Color){ 72, 245, 220, 255 };
            *sheet_id   = TEX_TILES_MARBLE;
            break;
        case 4: /* Subterranean Bore */
            *sky_top    = (Color){ 14, 10, 22, 255 };
            *sky_bot    = (Color){ 40, 24, 54, 255 };
            *tile_tint  = (Color){ 185, 155, 215, 255 };
            *accent_col = (Color){ 210, 120, 255, 255 };
            *sheet_id   = TEX_TILES_ROCK;
            break;
        case 5: /* Lumper Citadel */
            *sky_top    = (Color){ 16, 6, 14, 255 };
            *sky_bot    = (Color){ 54, 16, 30, 255 };
            *tile_tint  = (Color){ 195, 170, 195, 255 };
            *accent_col = (Color){ 255, 72, 105, 255 };
            *sheet_id   = TEX_TILES_STONE;
            break;
        case 1:
        default: /* Outpost Perimeter */
            *sky_top    = (Color){ 8, 14, 26, 255 };
            *sky_bot    = (Color){ 20, 38, 66, 255 };
            *tile_tint  = (Color){ 165, 200, 230, 255 };
            *accent_col = (Color){ 56, 189, 248, 255 };
            *sheet_id   = TEX_TILES_STONE;
            break;
    }
}

void level_render(const Level *lvl, const Assets *assets, Vector2 cam_pos, float time_sec) {
    Color sky_top, sky_bot, tile_tint, accent_col;
    TextureAssetId sheet_id;
    get_biome_palette(lvl->biome, &sky_top, &sky_bot, &tile_tint, &accent_col, &sheet_id);

    DrawRectangleGradientV(0, 0, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT, sky_top, sky_bot);

    int par_far = ((int)(cam_pos.x * 0.20f)) % 64;
    for (int x = -par_far; x < LUMPER_VIRTUAL_WIDTH + 64; x += 64) {
        int pillar_h = 70 + ((x + par_far) * 13 % 55);
        DrawRectangle(x, LUMPER_VIRTUAL_HEIGHT - pillar_h, 28, pillar_h, Fade(accent_col, 0.08f));
        DrawLine(x, LUMPER_VIRTUAL_HEIGHT - pillar_h, x, LUMPER_VIRTUAL_HEIGHT, Fade(accent_col, 0.16f));
    }

    int par_mid = ((int)(cam_pos.x * 0.45f)) % 40;
    for (int x = -par_mid; x < LUMPER_VIRTUAL_WIDTH + 40; x += 40) {
        DrawLine(x, 0, x, LUMPER_VIRTUAL_HEIGHT, Fade(WHITE, 0.04f));
    }

    int ts = lvl->tile_size;
    int x0 = (int)floorf(cam_pos.x / (float)ts) - 1;
    int x1 = (int)ceilf((cam_pos.x + (float)LUMPER_VIRTUAL_WIDTH) / (float)ts) + 1;
    int y0 = (int)floorf(cam_pos.y / (float)ts) - 1;
    int y1 = (int)ceilf((cam_pos.y + (float)LUMPER_VIRTUAL_HEIGHT) / (float)ts) + 1;

    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 >= lvl->width)  x1 = lvl->width - 1;
    if (y1 >= lvl->height) y1 = lvl->height - 1;

    bool has_sheet = assets_has_texture(assets, sheet_id);
    Texture2D sheet = has_sheet ? assets_get_texture(assets, sheet_id) : (Texture2D){ 0 };

    for (int ty = y0; ty <= y1; ++ty) {
        for (int tx = x0; tx <= x1; ++tx) {
            TileType t = (TileType)lvl->tiles[ty][tx];
            if (t == TILE_EMPTY) continue;

            float wx = (float)(tx * ts) - cam_pos.x;
            float wy = (float)(ty * ts) - cam_pos.y;
            int ix = (int)floorf(wx);
            int iy = (int)floorf(wy);

            if (t == TILE_SOLID || t == TILE_SOLID_ACCENT) {
                bool solid_up    = level_is_solid(lvl, tx, ty - 1);
                bool solid_left  = level_is_solid(lvl, tx - 1, ty);
                bool solid_right = level_is_solid(lvl, tx + 1, ty);

                if (has_sheet) {
                    int sx = (t == TILE_SOLID_ACCENT) ? 36 : 18;
                    int sy = (t == TILE_SOLID_ACCENT) ? 18 : (solid_up ? 18 : 0);
                    Rectangle src = { (float)sx, (float)sy, 18.0f, 18.0f };
                    Rectangle dst = { (float)ix, (float)iy, (float)ts, (float)ts };
                    Color tint = (t == TILE_SOLID_ACCENT) ? accent_col : tile_tint;
                    DrawTexturePro(sheet, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
                } else {
                    Color fill = (t == TILE_SOLID_ACCENT) ? (Color){ 48, 64, 88, 255 } : (Color){ 32, 46, 66, 255 };
                    DrawRectangle(ix, iy, ts, ts, fill);
                    DrawRectangleLines(ix, iy, ts, ts, (Color){ 54, 78, 108, 255 });
                }

                if (!solid_up)    DrawRectangle(ix, iy, ts, 2, accent_col);
                if (!solid_left)  DrawLine(ix, iy, ix, iy + ts - 1, Fade(accent_col, 0.55f));
                if (!solid_right) DrawLine(ix + ts - 1, iy, ix + ts - 1, iy + ts - 1, Fade(accent_col, 0.55f));
            } else if (t == TILE_ONEWAY) {
                DrawRectangle(ix, iy, ts, 5, (Color){ 36, 52, 74, 240 });
                DrawRectangle(ix, iy, ts, 2, (Color){ 110, 235, 255, 255 });
                DrawLine(ix + 2, iy + 5, ix + 5, iy + 8, Fade(accent_col, 0.5f));
                DrawLine(ix + ts - 3, iy + 5, ix + ts - 6, iy + 8, Fade(accent_col, 0.5f));
            } else if (t == TILE_HAZARD) {
                float glow = 0.65f + 0.35f * sinf(time_sec * 8.0f + (float)tx);
                Color spk = (Color){ 255, 64, 84, 255 };
                Color tip = Fade(GOLD, glow);
                for (int s = 0; s < 2; ++s) {
                    float bx = (float)(ix + s * 8);
                    Vector2 p1 = { bx + 4.0f, (float)(iy + 2) };
                    Vector2 p2 = { bx,        (float)(iy + ts) };
                    Vector2 p3 = { bx + 8.0f, (float)(iy + ts) };
                    DrawTriangle(p1, p2, p3, spk);
                    DrawPixel((int)(bx + 4.0f), iy + 2, tip);
                }
                DrawRectangle(ix, iy + ts - 2, ts, 2, (Color){ 140, 20, 38, 255 });
            } else if (t == TILE_GOAL) {
                bool open = (lvl->boss_door_x <= 0 || lvl->boss_defeated);
                float pulse = 0.5f + 0.5f * sinf(time_sec * 5.0f);
                if (open) {
                    DrawRectangle(ix + 2, iy, ts - 4, ts, Fade((Color){ 60, 255, 190, 255 }, 0.25f + 0.35f * pulse));
                    DrawRectangleLines(ix + 1, iy, ts - 2, ts, (Color){ 90, 255, 210, 255 });
                    DrawLine(ix + ts / 2, iy, ix + ts / 2, iy + ts, Fade(WHITE, 0.4f + 0.5f * pulse));
                } else {
                    /* Sealed exit portal until Boss is defeated */
                    DrawRectangle(ix + 2, iy, ts - 4, ts, (Color){ 42, 18, 26, 175 });
                    DrawRectangleLines(ix + 1, iy, ts - 2, ts, (Color){ 165, 50, 68, 210 });
                }
            }
        }
    }

    /* Render Mega Man X Boss Shutter Door at lvl->boss_door_x */
    if (lvl->boss_door_x > 0) {
        int dx = (int)floorf((float)(lvl->boss_door_x * ts) - cam_pos.x);
        if (dx >= -24 && dx <= LUMPER_VIRTUAL_WIDTH + 24) {
            int top_y = (int)floorf((float)(3 * ts) - cam_pos.y);
            int bot_y = (int)floorf((float)(16 * ts) - cam_pos.y);
            int door_h = bot_y - top_y;
            float pulse = 0.5f + 0.5f * sinf(time_sec * 8.0f);

            if (lvl->boss_door_locked) {
                /* Sealed Crimson Blast Shutter */
                DrawRectangle(dx, top_y, ts, door_h, (Color){ 44, 16, 26, 245 });
                DrawRectangleLines(dx, top_y, ts, door_h, (Color){ 255, 72, 95, 255 });
                for (int sy = top_y + 8; sy < bot_y - 8; sy += 16) {
                    DrawRectangle(dx + 3, sy, ts - 6, 6, Fade((Color){ 255, 75, 95, 255 }, 0.45f + 0.45f * pulse));
                }
                DrawLine(dx + ts - 1, top_y, dx + ts - 1, bot_y, GOLD);
            } else {
                /* Open Boss Gate Threshold */
                Color gate_col = lvl->boss_defeated ? (Color){ 80, 255, 180, 255 } : (Color){ 255, 180, 60, 255 };
                DrawRectangle(dx + 6, top_y, 4, door_h, Fade(gate_col, 0.14f + 0.10f * pulse));
                DrawRectangle(dx, top_y, ts, 10, (Color){ 32, 42, 60, 255 });
                DrawRectangleLines(dx, top_y, ts, 10, gate_col);
                if (!lvl->boss_defeated) {
                    assets_draw_text(assets, "BOSS", dx - 6, top_y - 11, 8, GOLD);
                }
            }
        }
    }
}
'@

# ------------------------------------------------------------------------------
# 4. src/entities/projectile.h & src/entities/projectile.c (adds Shockwave & Laser)
# ------------------------------------------------------------------------------
Write-ProjectFile "src/entities/projectile.h" @'
#ifndef LUMPER_PROJECTILE_H
#define LUMPER_PROJECTILE_H

#include "core/assets.h"
#include "levels/level.h"

#include <raylib.h>
#include <stdbool.h>

#define MAX_PROJECTILES 80
#define MAX_VFX_BURSTS  64
#define MAX_POP_TEXTS   24

typedef enum ProjectileKind {
    PROJ_PLAYER_PELLET = 0,
    PROJ_PLAYER_CHARGE1,
    PROJ_PLAYER_CHARGE2,
    PROJ_ENEMY_ORB,
    PROJ_ENEMY_SHOCKWAVE,
    PROJ_ENEMY_LASER
} ProjectileKind;

typedef enum VfxKind {
    VFX_MUZZLE = 0,
    VFX_IMPACT,
    VFX_SPARKS,
    VFX_EXPLOSION_SMALL,
    VFX_EXPLOSION_BIG
} VfxKind;

typedef struct Projectile {
    bool active;
    ProjectileKind kind;
    int owner_slot; /* 0/1 for players, -1 for enemies/bosses */
    float x;
    float y;
    float vx;
    float vy;
    float w;
    float h;
    int damage;
    float life;
    float anim_time;
    bool piercing_on_kill;
} Projectile;

typedef struct VfxBurst {
    bool active;
    VfxKind kind;
    float x;
    float y;
    int facing;
    float timer;
    float duration;
} VfxBurst;

typedef struct PopText {
    bool active;
    char text[24];
    float x;
    float y;
    float vy;
    float timer;
    float duration;
    bool heavy;
} PopText;

typedef struct ProjectilePool {
    Projectile items[MAX_PROJECTILES];
    VfxBurst vfx[MAX_VFX_BURSTS];
    PopText popups[MAX_POP_TEXTS];
} ProjectilePool;

void projectile_pool_init(ProjectilePool *pool);
bool projectile_spawn(ProjectilePool *pool,
                      ProjectileKind kind,
                      int owner_slot,
                      float x,
                      float y,
                      float vx,
                      float vy);
int projectile_count_by_owner(const ProjectilePool *pool, int owner_slot, bool pellets_only);
void vfx_spawn(ProjectilePool *pool, VfxKind kind, float x, float y, int facing);
void pop_text_spawn(ProjectilePool *pool, const char *text, float x, float y, bool heavy);

void projectile_pool_update(ProjectilePool *pool, const Level *lvl, float dt);
void projectile_pool_render(const ProjectilePool *pool, const Assets *assets, Vector2 cam_pos);

#endif /* LUMPER_PROJECTILE_H */
'@

Write-ProjectFile "src/entities/projectile.c" @'
#include "entities/projectile.h"

#include <math.h>
#include <string.h>

void projectile_pool_init(ProjectilePool *pool) {
    memset(pool, 0, sizeof(*pool));
}

bool projectile_spawn(ProjectilePool *pool,
                      ProjectileKind kind,
                      int owner_slot,
                      float x,
                      float y,
                      float vx,
                      float vy) {
    for (int i = 0; i < MAX_PROJECTILES; ++i) {
        if (!pool->items[i].active) {
            Projectile *p = &pool->items[i];
            memset(p, 0, sizeof(*p));
            p->active = true;
            p->kind = kind;
            p->owner_slot = owner_slot;
            p->vx = vx;
            p->vy = vy;

            switch (kind) {
                case PROJ_PLAYER_CHARGE2:
                    p->w = 22.0f;
                    p->h = 14.0f;
                    p->damage = 8;
                    p->life = 1.15f;
                    p->piercing_on_kill = true;
                    break;
                case PROJ_PLAYER_CHARGE1:
                    p->w = 14.0f;
                    p->h = 8.0f;
                    p->damage = 3;
                    p->life = 0.95f;
                    break;
                case PROJ_ENEMY_SHOCKWAVE:
                    p->w = 14.0f;
                    p->h = 12.0f;
                    p->damage = 4;
                    p->life = 2.40f;
                    break;
                case PROJ_ENEMY_LASER:
                    p->w = 18.0f;
                    p->h = 6.0f;
                    p->damage = 4;
                    p->life = 2.20f;
                    break;
                case PROJ_ENEMY_ORB:
                    p->w = 7.0f;
                    p->h = 7.0f;
                    p->damage = 3;
                    p->life = 2.40f;
                    break;
                case PROJ_PLAYER_PELLET:
                default:
                    p->w = 8.0f;
                    p->h = 5.0f;
                    p->damage = 1;
                    p->life = 0.72f;
                    break;
            }

            p->x = x - p->w * 0.5f;
            p->y = y - p->h * 0.5f;
            return true;
        }
    }
    return false;
}

int projectile_count_by_owner(const ProjectilePool *pool, int owner_slot, bool pellets_only) {
    int count = 0;
    for (int i = 0; i < MAX_PROJECTILES; ++i) {
        const Projectile *p = &pool->items[i];
        if (!p->active || p->owner_slot != owner_slot) continue;
        if (pellets_only && p->kind != PROJ_PLAYER_PELLET) continue;
        count++;
    }
    return count;
}

void vfx_spawn(ProjectilePool *pool, VfxKind kind, float x, float y, int facing) {
    for (int i = 0; i < MAX_VFX_BURSTS; ++i) {
        if (!pool->vfx[i].active) {
            VfxBurst *v = &pool->vfx[i];
            v->active = true;
            v->kind = kind;
            v->x = x;
            v->y = y;
            v->facing = (facing < 0) ? -1 : 1;
            v->timer = 0.0f;
            switch (kind) {
                case VFX_MUZZLE:          v->duration = 0.10f; break;
                case VFX_IMPACT:          v->duration = 0.22f; break;
                case VFX_SPARKS:          v->duration = 0.20f; break;
                case VFX_EXPLOSION_SMALL: v->duration = 0.34f; break;
                case VFX_EXPLOSION_BIG:   v->duration = 0.48f; break;
                default:                  v->duration = 0.20f; break;
            }
            return;
        }
    }
}

void pop_text_spawn(ProjectilePool *pool, const char *text, float x, float y, bool heavy) {
    if (!pool || !text) return;

    int slot = -1;
    for (int i = 0; i < MAX_POP_TEXTS; ++i) {
        if (!pool->popups[i].active) {
            slot = i;
            break;
        }
    }
    if (slot < 0) {
        slot = 0;
    }

    PopText *pt = &pool->popups[slot];
    memset(pt, 0, sizeof(*pt));
    pt->active = true;
    strncpy(pt->text, text, sizeof(pt->text) - 1);
    pt->x = x;
    pt->y = y;
    pt->vy = heavy ? -46.0f : -34.0f;
    pt->timer = 0.0f;
    pt->duration = heavy ? 0.85f : 0.62f;
    pt->heavy = heavy;
}

void projectile_pool_update(ProjectilePool *pool, const Level *lvl, float dt) {
    const float ts = (float)lvl->tile_size;

    for (int i = 0; i < MAX_PROJECTILES; ++i) {
        Projectile *p = &pool->items[i];
        if (!p->active) continue;

        p->x += p->vx * dt;
        p->y += p->vy * dt;
        p->life -= dt;
        p->anim_time += dt;

        if (p->life <= 0.0f) {
            p->active = false;
            continue;
        }

        float cx = p->x + p->w * 0.5f;
        float cy = p->y + p->h * 0.5f;
        int tx = (int)floorf(cx / ts);
        int ty = (int)floorf(cy / ts);
        if (level_is_solid(lvl, tx, ty)) {
            int dir = (p->vx >= 0.0f) ? 1 : -1;
            vfx_spawn(pool, (p->kind == PROJ_PLAYER_CHARGE2) ? VFX_EXPLOSION_SMALL : VFX_IMPACT, cx, cy, dir);
            p->active = false;
        }
    }

    for (int i = 0; i < MAX_VFX_BURSTS; ++i) {
        VfxBurst *v = &pool->vfx[i];
        if (!v->active) continue;
        v->timer += dt;
        if (v->timer >= v->duration) {
            v->active = false;
        }
    }

    for (int i = 0; i < MAX_POP_TEXTS; ++i) {
        PopText *pt = &pool->popups[i];
        if (!pt->active) continue;
        pt->timer += dt;
        pt->y += pt->vy * dt;
        pt->vy *= 0.90f;
        if (pt->timer >= pt->duration) {
            pt->active = false;
        }
    }
}

void projectile_pool_render(const ProjectilePool *pool, const Assets *assets, Vector2 cam_pos) {
    /* 1. Active Projectiles */
    for (int i = 0; i < MAX_PROJECTILES; ++i) {
        const Projectile *p = &pool->items[i];
        if (!p->active) continue;

        float sx = p->x - cam_pos.x;
        float sy = p->y - cam_pos.y;
        int dir = (p->vx < 0.0f) ? -1 : 1;

        if (p->kind == PROJ_PLAYER_CHARGE2) {
            float pulse = 0.85f + 0.15f * sinf(p->anim_time * 42.0f);
            float cx = sx + p->w * 0.5f;
            float cy = sy + p->h * 0.5f;

            DrawEllipse((int)cx, (int)cy, 14.0f * pulse, 9.0f * pulse, Fade((Color){ 56, 220, 255, 255 }, 0.45f));
            DrawEllipse((int)(cx - (float)dir * 4.0f), (int)cy, 11.0f, 6.5f, (Color){ 90, 235, 255, 240 });
            DrawEllipse((int)(cx + (float)dir * 2.0f), (int)cy, 8.0f, 4.5f, WHITE);

            if (assets_has_texture(assets, TEX_PROJ_RPG)) {
                Texture2D tex = assets_get_texture(assets, TEX_PROJ_RPG);
                int f = ((int)(p->anim_time * 18.0f)) % 3;
                Rectangle src = { (float)(f * 16), 0.0f, (dir < 0) ? -16.0f : 16.0f, 16.0f };
                Rectangle dst = { floorf(cx - 10.0f), floorf(cy - 8.0f), 20.0f, 16.0f };
                DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, (Color){ 160, 250, 255, 255 });
            }
        } else if (p->kind == PROJ_PLAYER_CHARGE1) {
            float cx = sx + p->w * 0.5f;
            float cy = sy + p->h * 0.5f;
            DrawEllipse((int)cx, (int)cy, 9.0f, 5.5f, Fade((Color){ 64, 210, 255, 255 }, 0.55f));
            DrawEllipse((int)cx, (int)cy, 6.5f, 3.5f, (Color){ 255, 240, 120, 255 });
            DrawEllipse((int)(cx + (float)dir * 1.5f), (int)cy, 4.0f, 2.0f, WHITE);
        } else if (p->kind == PROJ_ENEMY_SHOCKWAVE) {
            float pulse = 0.8f + 0.2f * sinf(p->anim_time * 32.0f);
            DrawRectangle((int)sx, (int)(sy + 2.0f), (int)p->w, (int)(p->h - 2.0f), Fade((Color){ 255, 110, 40, 255 }, 0.75f * pulse));
            DrawTriangle(
                (Vector2){ sx + p->w * 0.5f, sy - 2.0f },
                (Vector2){ sx, sy + p->h },
                (Vector2){ sx + p->w, sy + p->h },
                (Color){ 255, 215, 70, 255 }
            );
            DrawRectangle((int)sx + 3, (int)sy + 6, (int)p->w - 6, 4, WHITE);
        } else if (p->kind == PROJ_ENEMY_LASER) {
            DrawRectangle((int)sx - 1, (int)sy - 1, (int)p->w + 2, (int)p->h + 2, Fade((Color){ 255, 50, 90, 255 }, 0.55f));
            DrawRectangle((int)sx, (int)sy, (int)p->w, (int)p->h, (Color){ 255, 70, 105, 255 });
            DrawRectangle((int)sx + 2, (int)sy + 2, (int)p->w - 4, 2, WHITE);
        } else if (p->kind == PROJ_ENEMY_ORB) {
            float cx = sx + p->w * 0.5f;
            float cy = sy + p->h * 0.5f;
            DrawCircle((int)cx, (int)cy, 4.5f, Fade((Color){ 255, 65, 85, 255 }, 0.50f));
            DrawCircle((int)cx, (int)cy, 3.0f, (Color){ 255, 110, 80, 255 });
            DrawCircle((int)cx, (int)cy, 1.5f, (Color){ 255, 245, 200, 255 });
        } else {
            if (assets_has_texture(assets, TEX_PROJ_BULLETS)) {
                Texture2D tex = assets_get_texture(assets, TEX_PROJ_BULLETS);
                int f = ((int)(p->anim_time * 18.0f)) % 3;
                Rectangle src = { (float)(f * 8), 0.0f, (dir < 0) ? -8.0f : 8.0f, 8.0f };
                Rectangle dst = { floorf(sx - 1.0f), floorf(sy - 1.5f), 10.0f, 8.0f };
                DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, (Color){ 255, 240, 110, 255 });
            } else {
                DrawRectangle((int)sx, (int)sy, (int)p->w, (int)p->h, GOLD);
                DrawRectangle((int)sx + 1, (int)sy + 1, (int)p->w - 2, (int)p->h - 2, WHITE);
            }
        }
    }

    /* 2. Transient Combat VFX Bursts */
    for (int i = 0; i < MAX_VFX_BURSTS; ++i) {
        const VfxBurst *v = &pool->vfx[i];
        if (!v->active) continue;

        float t = v->timer / v->duration;
        if (t > 0.999f) t = 0.999f;
        float sx = v->x - cam_pos.x;
        float sy = v->y - cam_pos.y;

        TextureAssetId tid = TEX_VFX_BULLET_IMPACTS;
        int frames = 10;
        int fw = 8;
        int fh = 8;
        float draw_sz = 12.0f;
        Color tint = WHITE;

        switch (v->kind) {
            case VFX_MUZZLE:
                tid = TEX_VFX_MUZZLE_FLASHES;
                frames = 4; fw = 8; fh = 8; draw_sz = 12.0f;
                tint = (Color){ 255, 245, 160, 255 };
                break;
            case VFX_IMPACT:
                tid = TEX_VFX_BULLET_IMPACTS;
                frames = 10; fw = 8; fh = 8; draw_sz = 12.0f;
                break;
            case VFX_SPARKS:
                tid = TEX_VFX_HIT_SPARKS;
                frames = 6; fw = 8; fh = 8; draw_sz = 16.0f;
                tint = (Color){ 120, 245, 255, 255 };
                break;
            case VFX_EXPLOSION_SMALL:
                tid = TEX_VFX_EXPLOSION_SMALL;
                frames = 9; fw = 24; fh = 24; draw_sz = 26.0f;
                break;
            case VFX_EXPLOSION_BIG:
                tid = TEX_VFX_EXPLOSION_BIG;
                frames = 11; fw = 32; fh = 32; draw_sz = 40.0f;
                break;
            default:
                break;
        }

        if (assets_has_texture(assets, tid)) {
            Texture2D tex = assets_get_texture(assets, tid);
            int f = (int)(t * (float)frames);
            if (f >= frames) f = frames - 1;
            Rectangle src = {
                (float)(f * fw),
                0.0f,
                (v->facing < 0) ? -(float)fw : (float)fw,
                (float)fh
            };
            Rectangle dst = {
                floorf(sx - draw_sz * 0.5f),
                floorf(sy - draw_sz * 0.5f),
                draw_sz,
                draw_sz
            };
            DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
        } else {
            DrawCircle((int)sx, (int)sy, (draw_sz * 0.35f) * (1.0f - t), Fade(GOLD, 1.0f - t));
        }
    }

    /* 3. Flashing Arcade Kill Callout Texts */
    static const Color k_heavy_flash[4] = {
        { 255, 230,  60, 255 },
        { 255, 255, 255, 255 },
        {  72, 245, 255, 255 },
        { 255,  72, 115, 255 }
    };
    static const Color k_light_flash[2] = {
        { 255, 240, 110, 255 },
        { 255, 255, 255, 255 }
    };

    for (int i = 0; i < MAX_POP_TEXTS; ++i) {
        const PopText *pt = &pool->popups[i];
        if (!pt->active) continue;

        float t = pt->timer / pt->duration;
        float alpha = (t < 0.72f) ? 1.0f : (1.0f - (t - 0.72f) / 0.28f);
        if (alpha < 0.0f) alpha = 0.0f;

        int font_sz = pt->heavy ? 12 : 10;
        int tw = assets_measure_text(assets, pt->text, font_sz);
        int jx = (pt->heavy && pt->timer < 0.12f) ? GetRandomValue(-1, 1) : 0;
        int jy = (pt->heavy && pt->timer < 0.12f) ? GetRandomValue(-1, 1) : 0;
        int px = (int)floorf(pt->x - cam_pos.x) - tw / 2 + jx;
        int py = (int)floorf(pt->y - cam_pos.y) + jy;

        Color fg = pt->heavy
                       ? k_heavy_flash[((int)(pt->timer * 26.0f)) % 4]
                       : k_light_flash[((int)(pt->timer * 20.0f)) % 2];
        Color outline = Fade(BLACK, alpha);
        Color main_col = Fade(fg, alpha);

        assets_draw_text(assets, pt->text, px - 1, py,     font_sz, outline);
        assets_draw_text(assets, pt->text, px + 1, py,     font_sz, outline);
        assets_draw_text(assets, pt->text, px,     py - 1, font_sz, outline);
        assets_draw_text(assets, pt->text, px,     py + 1, font_sz, outline);
        assets_draw_text(assets, pt->text, px,     py,     font_sz, main_col);
    }
}
'@

# ------------------------------------------------------------------------------
# 5. src/entities/enemy.h (Full 5-Enemy Roster, Pickups & All 5 Stage Bosses)
# ------------------------------------------------------------------------------
Write-ProjectFile "src/entities/enemy.h" @'
#ifndef LUMPER_ENEMY_H
#define LUMPER_ENEMY_H

#include "audio/audio.h"
#include "core/assets.h"
#include "core/config.h"
#include "entities/player.h"
#include "entities/projectile.h"
#include "input/input.h"
#include "levels/level.h"
#include "physics/physics.h"
#include "render/renderer.h"
#include "render/shaders.h"

#include <raylib.h>
#include <stdbool.h>

#define MAX_ENEMIES 28
#define MAX_PICKUPS 16

typedef enum EnemyKind {
    ENEMY_WASP = 0,   /* 1 HP hovering patrol shooter */
    ENEMY_SPIDER,     /* 3 HP grounded patrol mech */
    ENEMY_SCARAB,     /* 3 HP Mettaur-style front-shielded mech */
    ENEMY_HORNET,     /* 2 HP swooping dive-bomber */
    ENEMY_ALIEN       /* 3 HP agile running/jumping bio-hunter */
} EnemyKind;

typedef enum BossType {
    BOSS_NONE = 0,
    BOSS_ARACHNID,    /* Stage 01: Aegis Arachnid */
    BOSS_FURNACE,     /* Stage 02: Furnace Scarab */
    BOSS_SENTINEL,    /* Stage 03: Cryo Sentinel */
    BOSS_DRILL_TITAN, /* Stage 04: 120px Bore Titan Mk-IV */
    BOSS_OVERLORD     /* Stage 05: Centipede Overlord */
} BossType;

typedef enum BossPhase {
    BOSS_STATE_DORMANT = 0,
    BOSS_STATE_INTRO,
    BOSS_STATE_ACTIVE,
    BOSS_STATE_DYING,
    BOSS_STATE_DEFEATED
} BossPhase;

typedef struct Enemy {
    bool active;
    EnemyKind kind;
    PhysicsBody body;

    int hp;
    int max_hp;
    int facing;

    float home_x;
    float home_y;
    float patrol_span;
    float anim_time;
    float fire_timer;
    float ai_timer;
    float hit_flash_timer;

    /* Archetype-specific flags */
    bool shielded;
    int ai_substate;
} Enemy;

typedef struct EnergyPickup {
    bool active;
    PhysicsBody body;
    float life;
    float anim_time;
} EnergyPickup;

typedef struct Boss {
    BossType type;
    BossPhase state;
    char name[32];
    PhysicsBody body;

    int hp;
    int max_hp;
    int facing;
    bool shielded;

    float arena_min_x;
    float arena_max_x;
    float home_x;
    float home_y;

    float state_timer;
    float action_timer;
    float anim_time;
    float hit_flash_timer;
    float death_blast_timer;
    int pattern_step;
} Boss;

typedef struct EnemyPool {
    Enemy items[MAX_ENEMIES];
    EnergyPickup pickups[MAX_PICKUPS];
    Boss boss;
} EnemyPool;

void enemy_pool_init(EnemyPool *pool);
void enemy_pool_populate_level(EnemyPool *pool, const Level *lvl);

void enemy_pool_update(EnemyPool *pool,
                       Level *lvl,
                       Player players[LUMPER_MAX_PLAYERS],
                       int active_players,
                       ProjectilePool *proj,
                       const AudioSystem *audio,
                       Renderer *renderer,
                       ShaderSystem *shaders,
                       const InputState *p1_in,
                       Vector2 cam_pos,
                       bool online_mode,
                       float dt);

void enemy_pool_render(const EnemyPool *pool, const Assets *assets, Vector2 cam_pos);

#endif /* LUMPER_ENEMY_H */
'@

# ------------------------------------------------------------------------------
# 6. src/entities/enemy.c (5 Archetypes, Shield Logic, Pickups & 5 Boss Fights)
# ------------------------------------------------------------------------------
Write-ProjectFile "src/entities/enemy.c" @'
#include "entities/enemy.h"

#include <math.h>
#include <stdio.h>
#include <string.h>

static const char *k_kill_callouts[] = {
    "BOOM!",
    "DAMN!",
    "DOWN!",
    "KILL!",
    "CRUSH!",
    "BLAST!",
    "ZAP!",
    "WRECKED!"
};

#define KILL_CALLOUT_COUNT ((int)(sizeof(k_kill_callouts) / sizeof(k_kill_callouts[0])))
static int s_last_callout = -1;

static const char *pick_kill_callout(void) {
    int idx = GetRandomValue(0, KILL_CALLOUT_COUNT - 1);
    if (idx == s_last_callout) {
        idx = (idx + 1) % KILL_CALLOUT_COUNT;
    }
    s_last_callout = idx;
    return k_kill_callouts[idx];
}

static bool rects_overlap(float ax, float ay, float aw, float ah,
                          float bx, float by, float bw, float bh) {
    return (ax < bx + bw) && (ax + aw > bx) && (ay < by + bh) && (ay + ah > by);
}

static void spawn_pickup(EnemyPool *pool, float x, float y) {
    for (int i = 0; i < MAX_PICKUPS; ++i) {
        if (!pool->pickups[i].active) {
            EnergyPickup *pk = &pool->pickups[i];
            memset(pk, 0, sizeof(*pk));
            pk->active = true;
            pk->body.x = x - 6.0f;
            pk->body.y = y - 6.0f;
            pk->body.w = 12.0f;
            pk->body.h = 12.0f;
            pk->body.vx = (float)GetRandomValue(-35, 35);
            pk->body.vy = -145.0f;
            pk->life = 10.0f;
            return;
        }
    }
}

static void spawn_enemy(EnemyPool *pool, EnemyKind kind, int tile_x, int tile_y, float span_px) {
    for (int i = 0; i < MAX_ENEMIES; ++i) {
        if (!pool->items[i].active) {
            Enemy *e = &pool->items[i];
            memset(e, 0, sizeof(*e));
            e->active = true;
            e->kind = kind;
            e->body.x = (float)(tile_x * LUMPER_TILE_SIZE);
            e->body.y = (float)(tile_y * LUMPER_TILE_SIZE);
            e->home_x = e->body.x;
            e->home_y = e->body.y;
            e->patrol_span = span_px;
            e->facing = -1;
            e->fire_timer = 1.6f + (float)(i % 3) * 0.45f;

            switch (kind) {
                case ENEMY_WASP:
                    e->body.w = 14.0f; e->body.h = 12.0f;
                    e->hp = 1; e->max_hp = 1;
                    break;
                case ENEMY_HORNET:
                    e->body.w = 18.0f; e->body.h = 16.0f;
                    e->hp = 2; e->max_hp = 2;
                    e->ai_timer = 1.2f;
                    break;
                case ENEMY_SCARAB:
                    e->body.w = 16.0f; e->body.h = 16.0f;
                    e->hp = 3; e->max_hp = 3;
                    e->shielded = true;
                    e->ai_timer = 1.4f;
                    break;
                case ENEMY_ALIEN:
                    e->body.w = 16.0f; e->body.h = 22.0f;
                    e->hp = 3; e->max_hp = 3;
                    e->ai_timer = 0.9f;
                    break;
                case ENEMY_SPIDER:
                default:
                    e->body.w = 16.0f; e->body.h = 16.0f;
                    e->hp = 3; e->max_hp = 3;
                    break;
            }
            return;
        }
    }
}

static void init_stage_boss(Boss *b, const Level *lvl) {
    memset(b, 0, sizeof(*b));
    b->state = BOSS_STATE_DORMANT;
    b->facing = -1;
    b->arena_min_x = (float)((lvl->boss_door_x + 1) * LUMPER_TILE_SIZE);
    b->arena_max_x = (float)((lvl->width - 1) * LUMPER_TILE_SIZE);

    float floor_y = 16.0f * (float)LUMPER_TILE_SIZE; /* y = 256 */

    switch (lvl->id) {
        case 1:
            b->type = BOSS_ARACHNID;
            snprintf(b->name, sizeof(b->name), "AEGIS ARACHNID");
            b->body.w = 42.0f;
            b->body.h = 38.0f;
            b->hp = 44; b->max_hp = 44;
            b->body.x = 87.0f * 16.0f;
            b->body.y = floor_y - b->body.h;
            break;
        case 2:
            b->type = BOSS_FURNACE;
            snprintf(b->name, sizeof(b->name), "FURNACE SCARAB");
            b->body.w = 44.0f;
            b->body.h = 38.0f;
            b->hp = 50; b->max_hp = 50;
            b->body.x = 87.0f * 16.0f;
            b->body.y = floor_y - b->body.h;
            break;
        case 3:
            b->type = BOSS_SENTINEL;
            snprintf(b->name, sizeof(b->name), "CRYO SENTINEL");
            b->body.w = 28.0f;
            b->body.h = 40.0f;
            b->hp = 54; b->max_hp = 54;
            b->body.x = 88.0f * 16.0f;
            b->body.y = floor_y - b->body.h;
            break;
        case 4:
            b->type = BOSS_DRILL_TITAN;
            snprintf(b->name, sizeof(b->name), "BORE TITAN MK-IV");
            /* Massive 96x120 towering spinning Drill Boss! */
            b->body.w = 92.0f;
            b->body.h = 116.0f;
            b->hp = 64; b->max_hp = 64;
            b->body.x = 88.0f * 16.0f;
            b->body.y = floor_y - b->body.h;
            break;
        case 5:
        default:
            b->type = BOSS_OVERLORD;
            snprintf(b->name, sizeof(b->name), "CENTIPEDE OVERLORD");
            b->body.w = 52.0f;
            b->body.h = 46.0f;
            b->hp = 76; b->max_hp = 76;
            b->body.x = 86.0f * 16.0f;
            b->body.y = 118.0f;
            break;
    }

    b->home_x = b->body.x;
    b->home_y = b->body.y;
}

void enemy_pool_init(EnemyPool *pool) {
    memset(pool, 0, sizeof(*pool));
}

void enemy_pool_populate_level(EnemyPool *pool, const Level *lvl) {
    enemy_pool_init(pool);
    init_stage_boss(&pool->boss, lvl);

    switch (lvl->id) {
        case 1: /* Outpost Perimeter */
            spawn_enemy(pool, ENEMY_SPIDER, 13, 14, 34.0f);
            spawn_enemy(pool, ENEMY_WASP,   24, 12, 48.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 31, 14, 24.0f);
            spawn_enemy(pool, ENEMY_HORNET, 45,  6, 44.0f);
            spawn_enemy(pool, ENEMY_SPIDER, 48,  7, 30.0f);
            spawn_enemy(pool, ENEMY_WASP,   56,  9, 44.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 61, 14, 24.0f);
            break;
        case 2: /* Iron Foundry */
            spawn_enemy(pool, ENEMY_WASP,   16, 11, 48.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 27, 13, 28.0f);
            spawn_enemy(pool, ENEMY_HORNET, 42,  7, 46.0f);
            spawn_enemy(pool, ENEMY_SPIDER, 44,  9, 30.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 52,  9, 26.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  60, 13, 36.0f);
            break;
        case 3: /* Cryo-Bio Lab */
            spawn_enemy(pool, ENEMY_ALIEN,  19, 10, 32.0f);
            spawn_enemy(pool, ENEMY_WASP,   32,  5, 48.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 34,  6, 26.0f);
            spawn_enemy(pool, ENEMY_HORNET, 45,  7, 48.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  59, 13, 36.0f);
            spawn_enemy(pool, ENEMY_WASP,   62,  9, 40.0f);
            break;
        case 4: /* Subterranean Bore */
            spawn_enemy(pool, ENEMY_SPIDER, 11, 13, 28.0f);
            spawn_enemy(pool, ENEMY_HORNET, 24,  9, 48.0f);
            spawn_enemy(pool, ENEMY_WASP,   36,  8, 48.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 48, 12, 26.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  60, 12, 34.0f);
            break;
        case 5: /* Lumper Citadel */
        default:
            spawn_enemy(pool, ENEMY_HORNET, 16,  9, 44.0f);
            spawn_enemy(pool, ENEMY_WASP,   26,  7, 40.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 39, 10, 26.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  56,  7, 32.0f);
            spawn_enemy(pool, ENEMY_HORNET, 61,  8, 44.0f);
            break;
    }
}

static const Player *find_nearest_player(const Player players[LUMPER_MAX_PLAYERS],
                                         int active_players, float ex, float *out_dx) {
    const Player *best = &players[0];
    float best_d = fabsf(players[0].body.x - ex);
    for (int p = 1; p < active_players; ++p) {
        if (players[p].dead) continue;
        float d = fabsf(players[p].body.x - ex);
        if (d < best_d) {
            best_d = d;
            best = &players[p];
        }
    }
    if (out_dx) *out_dx = best_d;
    return best;
}

static void fire_aimed_orb(ProjectilePool *proj, const AudioSystem *audio,
                           float ox, float oy, float tx, float ty, float speed, ProjectileKind kind) {
    float dx = tx - ox;
    float dy = ty - oy;
    float len = sqrtf(dx * dx + dy * dy);
    if (len > 1.0f) {
        projectile_spawn(proj, kind, -1, ox, oy, (dx / len) * speed, (dy / len) * speed);
        audio_play_sfx_pitch(audio, SFX_ENEMY_SHOT, (kind == PROJ_ENEMY_LASER) ? 1.25f : 1.0f, 0.48f);
    }
}

static void update_boss(Boss *b,
                        Level *lvl,
                        Player players[LUMPER_MAX_PLAYERS],
                        int active_players,
                        ProjectilePool *proj,
                        const AudioSystem *audio,
                        Renderer *renderer,
                        ShaderSystem *shaders,
                        const InputState *p1_in,
                        Vector2 cam_pos,
                        bool online_mode,
                        float dt) {
    if (b->type == BOSS_NONE || b->state == BOSS_STATE_DEFEATED) {
        return;
    }

    b->anim_time += dt;
    if (b->hit_flash_timer > 0.0f) {
        b->hit_flash_timer -= dt;
    }

    /* 1. Trigger Boss Intro when P1 steps past the Boss Door */
    if (b->state == BOSS_STATE_DORMANT) {
        float trigger_x = (float)((lvl->boss_door_x + 2) * LUMPER_TILE_SIZE);
        if (players[0].body.x >= trigger_x) {
            b->state = BOSS_STATE_INTRO;
            b->state_timer = 1.45f;
            b->action_timer = 0.6f;
            lvl->boss_door_locked = true;
            audio_play_sfx(audio, SFX_BOSS_DOOR);
            renderer_add_shake(renderer, 3.0f, 0.20f);
            input_trigger_rumble(p1_in, 0.45f, 0.45f, 0.16f);

            /* Bring Co-op P2 inside the arena so nobody gets locked behind the door */
            if (active_players > 1 && players[1].body.x < b->arena_min_x + 8.0f) {
                players[1].body.x = b->arena_min_x + 14.0f;
                players[1].body.y = players[0].body.y;
                players[1].body.vx = 0.0f;
                players[1].body.vy = 0.0f;
            }
        }
        return;
    }

    /* 2. Dramatic Boss Intro Warning */
    if (b->state == BOSS_STATE_INTRO) {
        b->state_timer -= dt;
        if (b->state_timer <= 0.0f) {
            b->state = BOSS_STATE_ACTIVE;
            b->action_timer = 0.45f;
            b->pattern_step = 0;
        }
        return;
    }

    /* 3. Dramatic Multi-Explosion Death Sequence -> Unlocks Exit Portal */
    if (b->state == BOSS_STATE_DYING) {
        b->state_timer -= dt;
        b->death_blast_timer -= dt;
        if (b->death_blast_timer <= 0.0f) {
            b->death_blast_timer = 0.18f;
            float rx = b->body.x + (float)GetRandomValue(4, (int)b->body.w - 4);
            float ry = b->body.y + (float)GetRandomValue(4, (int)b->body.h - 4);
            vfx_spawn(proj, VFX_EXPLOSION_BIG, rx, ry, 1);
            audio_play_sfx_pitch(audio, SFX_EXPLOSION_BIG, 0.85f + (float)GetRandomValue(0, 3) * 0.08f, 0.80f);
            renderer_add_shake(renderer, 4.5f, 0.15f);
            input_trigger_rumble(p1_in, 0.60f, 0.70f, 0.12f);
        }
        if (b->state_timer <= 0.0f) {
            b->state = BOSS_STATE_DEFEATED;
            lvl->boss_door_locked = false;
            lvl->boss_defeated = true;
            audio_play_sfx(audio, SFX_STAGE_CLEAR);
            pop_text_spawn(proj, "PORTAL OPEN!", b->body.x + b->body.w * 0.5f, b->body.y, true);
        }
        return;
    }

    /* 4. Active Boss AI State Machine */
    bool enraged = (b->hp * 2 <= b->max_hp);
    float spd_mult = enraged ? 1.28f : 1.0f;
    const Player *target = find_nearest_player(players, active_players, b->body.x + b->body.w * 0.5f, NULL);
    float bcx = b->body.x + b->body.w * 0.5f;
    float bcy = b->body.y + b->body.h * 0.5f;
    float tcx = target->body.x + target->body.w * 0.5f;
    float tcy = target->body.y + target->body.h * 0.5f;

    b->action_timer -= dt;
    b->shielded = false;

    if (b->type == BOSS_ARACHNID) {
        /* Stage 1: Heavy Jump Slam + Twin Ground Shockwaves + Aimed Volley */
        bool was_air = !b->body.on_ground;
        b->body.vy += 860.0f * dt;
        if (b->body.vy > 360.0f) b->body.vy = 360.0f;
        physics_move_and_collide(&b->body, lvl, dt);

        if (was_air && b->body.on_ground) {
            /* Landing shockwaves left & right */
            b->body.vx = 0.0f;
            float wy = b->body.y + b->body.h - 6.0f;
            projectile_spawn(proj, PROJ_ENEMY_SHOCKWAVE, -1, bcx - 14.0f, wy, -155.0f * spd_mult, 0.0f);
            projectile_spawn(proj, PROJ_ENEMY_SHOCKWAVE, -1, bcx + 14.0f, wy,  155.0f * spd_mult, 0.0f);
            audio_play_sfx_pitch(audio, SFX_HIT_FRAME_HEAVY, 0.78f, 0.65f);
            renderer_add_shake(renderer, 3.2f, 0.14f);
        }

        if (b->body.on_ground) {
            b->facing = (tcx < bcx) ? -1 : 1;
            b->body.vx *= 0.85f;
            if (b->action_timer <= 0.0f) {
                if (b->pattern_step % 2 == 0) {
                    /* High leap toward player */
                    float dx = tcx - bcx;
                    if (dx > 180.0f) dx = 180.0f;
                    if (dx < -180.0f) dx = -180.0f;
                    b->body.vx = dx * 1.15f;
                    b->body.vy = -345.0f;
                    b->action_timer = enraged ? 1.15f : 1.55f;
                } else {
                    /* Triple aimed plasma burst */
                    fire_aimed_orb(proj, audio, bcx, bcy - 4.0f, tcx, tcy, 175.0f * spd_mult, PROJ_ENEMY_ORB);
                    fire_aimed_orb(proj, audio, bcx, bcy - 4.0f, tcx, tcy - 36.0f, 165.0f * spd_mult, PROJ_ENEMY_ORB);
                    if (enraged) {
                        fire_aimed_orb(proj, audio, bcx, bcy - 4.0f, tcx, tcy + 28.0f, 165.0f * spd_mult, PROJ_ENEMY_ORB);
                    }
                    b->action_timer = enraged ? 0.95f : 1.30f;
                }
                b->pattern_step++;
            }
        }
    } else if (b->type == BOSS_FURNACE) {
        /* Stage 2: Shielded Dash Charge + Open-Core 5-Orb Molten Fan */
        b->body.vy += 860.0f * dt;
        physics_move_and_collide(&b->body, lvl, dt);

        if (b->pattern_step == 1) {
            /* Shielded charge across foundry floor */
            b->shielded = true;
            b->body.vx = (float)b->facing * 205.0f * spd_mult;
            if ((b->facing < 0 && b->body.on_wall_left) ||
                (b->facing > 0 && b->body.on_wall_right) ||
                b->action_timer <= 0.0f) {
                b->body.vx = 0.0f;
                b->pattern_step = 2;
                b->action_timer = enraged ? 0.55f : 0.85f;
                renderer_add_shake(renderer, 3.0f, 0.14f);
            }
        } else {
            b->body.vx = 0.0f;
            b->facing = (tcx < bcx) ? -1 : 1;
            if (b->action_timer <= 0.0f) {
                if (b->pattern_step == 2) {
                    /* Vulnerable core fan volley */
                    for (int k = -2; k <= 2; ++k) {
                        float ang = (b->facing < 0 ? 3.14159f : 0.0f) + (float)k * 0.24f;
                        projectile_spawn(proj, PROJ_ENEMY_ORB, -1, bcx, bcy,
                                         cosf(ang) * 155.0f * spd_mult, sinf(ang) * 155.0f * spd_mult);
                    }
                    audio_play_sfx_pitch(audio, SFX_ENEMY_SHOT, 0.85f, 0.65f);
                    b->pattern_step = 0;
                    b->action_timer = enraged ? 0.95f : 1.35f;
                } else {
                    b->pattern_step = 1;
                    b->action_timer = 1.65f;
                    audio_play_sfx_pitch(audio, SFX_DASH, 0.75f, 0.70f);
                }
            }
        }
    } else if (b->type == BOSS_SENTINEL) {
        /* Stage 3: Fast Mega Man X Agile Hunter Boss */
        b->body.vy += 880.0f * dt;
        physics_move_and_collide(&b->body, lvl, dt);

        if (b->body.on_ground) {
            b->facing = (tcx < bcx) ? -1 : 1;
            if (b->pattern_step == 1 && b->action_timer > 0.0f) {
                b->body.vx = (float)b->facing * 235.0f * spd_mult;
            } else {
                b->body.vx *= 0.82f;
            }
        }

        if (b->action_timer <= 0.0f) {
            int mode = b->pattern_step % 3;
            if (mode == 0) {
                /* High acrobatic leap + air burst */
                b->body.vx = (float)b->facing * 175.0f * spd_mult;
                b->body.vy = -340.0f;
                fire_aimed_orb(proj, audio, bcx, bcy, tcx, tcy, 185.0f * spd_mult, PROJ_ENEMY_LASER);
                b->action_timer = enraged ? 0.85f : 1.15f;
            } else if (mode == 1) {
                /* Floor dash */
                audio_play_sfx_pitch(audio, SFX_DASH, 1.1f, 0.65f);
                b->action_timer = 0.50f;
            } else {
                /* Rapid laser double-tap */
                fire_aimed_orb(proj, audio, bcx, bcy - 6.0f, tcx, tcy, 210.0f * spd_mult, PROJ_ENEMY_LASER);
                fire_aimed_orb(proj, audio, bcx, bcy + 6.0f, tcx, tcy - 18.0f, 195.0f * spd_mult, PROJ_ENEMY_ORB);
                b->action_timer = enraged ? 0.70f : 1.05f;
            }
            b->pattern_step++;
        }
    } else if (b->type == BOSS_DRILL_TITAN) {
        /* Stage 4: Towering 120px Spinning Drill Boss! */
        b->facing = -1; /* Drill faces left toward the hunters */
        float rest_x = b->arena_max_x - b->body.w - 4.0f;
        float surge_left_x = b->arena_min_x + 48.0f;

        if (b->pattern_step == 0) {
            /* Revving drill at right side & firing twin laser barrages */
            b->body.x += (rest_x - b->body.x) * (4.0f * dt);
            if (b->action_timer <= 0.0f) {
                fire_aimed_orb(proj, audio, b->body.x + 8.0f, b->body.y + 30.0f, tcx, tcy, 180.0f * spd_mult, PROJ_ENEMY_LASER);
                fire_aimed_orb(proj, audio, b->body.x + 8.0f, b->body.y + 82.0f, tcx, tcy, 180.0f * spd_mult, PROJ_ENEMY_ORB);
                if (enraged) {
                    projectile_spawn(proj, PROJ_ENEMY_SHOCKWAVE, -1, b->body.x, b->body.y + b->body.h - 6.0f, -185.0f, 0.0f);
                }
                b->pattern_step = 1;
                b->action_timer = enraged ? 0.65f : 0.90f;
                renderer_add_shake(renderer, 2.5f, 0.35f);
            }
        } else if (b->pattern_step == 1) {
            /* Telegraph rumble right before drill surge */
            if (b->action_timer <= 0.0f) {
                b->pattern_step = 2;
                audio_play_sfx_pitch(audio, SFX_DASH, 0.65f, 0.85f);
                renderer_add_shake(renderer, 4.0f, 0.45f);
            }
        } else if (b->pattern_step == 2) {
            /* Full-speed drill lunge across the bore chamber! */
            b->body.x -= 215.0f * spd_mult * dt;
            if (b->body.x <= surge_left_x) {
                b->body.x = surge_left_x;
                b->pattern_step = 3;
                b->action_timer = 0.40f;
                renderer_add_shake(renderer, 5.0f, 0.20f);
                audio_play_sfx_pitch(audio, SFX_HIT_FRAME_HEAVY, 0.72f, 0.75f);
            }
        } else {
            /* Retract back to right wall while raining ceiling debris orbs */
            b->body.x += 125.0f * spd_mult * dt;
            if (b->action_timer <= 0.0f) {
                float drop_x = b->arena_min_x + (float)GetRandomValue(28, 280);
                projectile_spawn(proj, PROJ_ENEMY_ORB, -1, drop_x, 56.0f, 0.0f, 155.0f * spd_mult);
                b->action_timer = enraged ? 0.32f : 0.48f;
            }
            if (b->body.x >= rest_x) {
                b->body.x = rest_x;
                b->pattern_step = 0;
                b->action_timer = enraged ? 0.75f : 1.15f;
            }
        }
    } else if (b->type == BOSS_OVERLORD) {
        /* Stage 5: Aerial Figure-8 Citadel Final Boss */
        float center_x = (b->arena_min_x + b->arena_max_x - b->body.w) * 0.5f;
        float span_x = (b->arena_max_x - b->arena_min_x - b->body.w) * 0.40f;
        float t = b->anim_time * (enraged ? 1.45f : 1.05f);

        float target_x = center_x + sinf(t) * span_x;
        float target_y = 128.0f + sinf(t * 2.0f) * 52.0f;

        b->body.x += (target_x - b->body.x) * (5.0f * dt);
        b->body.y += (target_y - b->body.y) * (5.0f * dt);
        b->facing = (tcx < bcx) ? -1 : 1;

        if (b->action_timer <= 0.0f) {
            if (b->pattern_step % 2 == 0) {
                /* Aimed laser triple burst */
                fire_aimed_orb(proj, audio, bcx, bcy, tcx, tcy, 210.0f * spd_mult, PROJ_ENEMY_LASER);
                fire_aimed_orb(proj, audio, bcx, bcy, tcx, tcy - 34.0f, 195.0f * spd_mult, PROJ_ENEMY_ORB);
                fire_aimed_orb(proj, audio, bcx, bcy, tcx, tcy + 34.0f, 195.0f * spd_mult, PROJ_ENEMY_ORB);
            } else {
                /* Radial ring burst */
                int count = enraged ? 8 : 6;
                for (int k = 0; k < count; ++k) {
                    float ang = ((float)k / (float)count) * 6.28318f + b->anim_time;
                    projectile_spawn(proj, PROJ_ENEMY_ORB, -1, bcx, bcy,
                                     cosf(ang) * 145.0f * spd_mult, sinf(ang) * 145.0f * spd_mult);
                }
                audio_play_sfx_pitch(audio, SFX_ENEMY_SHOT, 0.78f, 0.65f);
            }
            b->pattern_step++;
            b->action_timer = enraged ? 1.05f : 1.45f;
        }
    }

    /* Keep boss clamped inside arena */
    if (b->body.x < b->arena_min_x) b->body.x = b->arena_min_x;
    if (b->body.x + b->body.w > b->arena_max_x) b->body.x = b->arena_max_x - b->body.w;

    /* 5. Boss Body Contact vs Players */
    for (int p = 0; p < active_players; ++p) {
        Player *pl = &players[p];
        if (pl->dead) continue;
        if (rects_overlap(b->body.x + 4.0f, b->body.y + 4.0f, b->body.w - 8.0f, b->body.h - 8.0f,
                          pl->body.x, pl->body.y, pl->body.w, pl->body.h)) {
            float kdir = (pl->body.x < bcx) ? -1.0f : 1.0f;
            player_apply_damage(pl, 4, kdir, audio, renderer, (p == 0) ? p1_in : NULL);
        }
    }

    /* 6. Player Projectiles vs Boss */
    for (int j = 0; j < MAX_PROJECTILES; ++j) {
        Projectile *pr = &proj->items[j];
        if (!pr->active || pr->owner_slot < 0) continue;

        if (!rects_overlap(pr->x, pr->y, pr->w, pr->h,
                           b->body.x, b->body.y, b->body.w, b->body.h)) {
            continue;
        }

        int hit_dir = (pr->vx >= 0.0f) ? 1 : -1;
        float hx = pr->x + pr->w * 0.5f;
        float hy = pr->y + pr->h * 0.5f;
        Vector2 hit_screen = { hx - cam_pos.x, hy - cam_pos.y };

        bool charge2 = (pr->kind == PROJ_PLAYER_CHARGE2);
        bool charge1 = (pr->kind == PROJ_PLAYER_CHARGE1);

        /* Shielded Boss deflects normal pellets, but Tier 2 Charge pierces! */
        if (b->shielded && !charge2) {
            vfx_spawn(proj, VFX_SPARKS, hx, hy, -hit_dir);
            audio_play_sfx_pitch(audio, SFX_HIT_CONFIRM, 1.75f, 0.55f);
            pr->active = false;
            continue;
        }

        b->hp -= pr->damage;
        b->hit_flash_timer = 0.075f;
        pr->active = false;

        if (charge2) {
            float freeze = online_mode ? 0.055f : 0.095f;
            shaders_trigger_hit_frame(shaders, hit_screen, 1.15f, true, freeze);
            audio_play_sfx_pitch(audio, SFX_HIT_FRAME_HEAVY, 0.92f, 0.95f);
            renderer_add_shake(renderer, 6.0f, 0.22f);
            input_trigger_rumble(p1_in, 0.85f, 0.90f, 0.16f);
            vfx_spawn(proj, VFX_SPARKS, hx, hy, hit_dir);
            if (b->shielded) {
                pop_text_spawn(proj, "PIERCED!", bcx, b->body.y - 10.0f, true);
            }
        } else if (charge1) {
            audio_play_sfx_pitch(audio, SFX_HIT_CONFIRM, 0.95f, 0.80f);
            renderer_add_shake(renderer, 2.2f, 0.09f);
            input_trigger_rumble(p1_in, 0.32f, 0.48f, 0.07f);
            vfx_spawn(proj, VFX_SPARKS, hx, hy, hit_dir);
        } else {
            audio_play_sfx_pitch(audio, SFX_HIT_CONFIRM, 1.25f, 0.50f);
            vfx_spawn(proj, VFX_IMPACT, hx, hy, hit_dir);
        }

        if (b->hp <= 0) {
            b->hp = 0;
            b->state = BOSS_STATE_DYING;
            b->state_timer = 1.45f;
            b->death_blast_timer = 0.0f;
            /* Grand Boss Finisher Hit-Frame Inversion + Impact Pause! */
            shaders_trigger_hit_frame(shaders, hit_screen, 1.45f, true, online_mode ? 0.09f : 0.18f);
            audio_play_sfx_pitch(audio, SFX_HIT_FRAME_HEAVY, 0.75f, 1.0f);
            renderer_add_shake(renderer, 8.0f, 0.40f);
            input_trigger_rumble(p1_in, 1.0f, 1.0f, 0.28f);
            pop_text_spawn(proj, "BOSS DOWN!", bcx, b->body.y - 12.0f, true);
            break;
        }
    }
}

void enemy_pool_update(EnemyPool *pool,
                       Level *lvl,
                       Player players[LUMPER_MAX_PLAYERS],
                       int active_players,
                       ProjectilePool *proj,
                       const AudioSystem *audio,
                       Renderer *renderer,
                       ShaderSystem *shaders,
                       const InputState *p1_in,
                       Vector2 cam_pos,
                       bool online_mode,
                       float dt) {
    /* 1. Enemy / Boss Projectiles vs Players */
    for (int i = 0; i < MAX_PROJECTILES; ++i) {
        Projectile *pr = &proj->items[i];
        if (!pr->active || pr->owner_slot >= 0) continue;

        for (int p = 0; p < active_players; ++p) {
            Player *pl = &players[p];
            if (pl->dead) continue;
            if (rects_overlap(pr->x, pr->y, pr->w, pr->h,
                              pl->body.x, pl->body.y, pl->body.w, pl->body.h)) {
                float kdir = (pr->vx >= 0.0f) ? 1.0f : -1.0f;
                player_apply_damage(pl, pr->damage, kdir, audio, renderer, (p == 0) ? p1_in : NULL);
                vfx_spawn(proj, VFX_IMPACT, pr->x, pr->y, (int)kdir);
                pr->active = false;
                break;
            }
        }
    }

    /* 2. Energy Pack Pickups */
    for (int i = 0; i < MAX_PICKUPS; ++i) {
        EnergyPickup *pk = &pool->pickups[i];
        if (!pk->active) continue;

        pk->life -= dt;
        pk->anim_time += dt;
        if (pk->life <= 0.0f) {
            pk->active = false;
            continue;
        }

        pk->body.vy += 680.0f * dt;
        physics_move_and_collide(&pk->body, lvl, dt);
        if (pk->body.on_ground) {
            pk->body.vx *= 0.80f;
        }

        for (int p = 0; p < active_players; ++p) {
            Player *pl = &players[p];
            if (pl->dead) continue;
            if (rects_overlap(pk->body.x, pk->body.y, pk->body.w, pk->body.h,
                              pl->body.x, pl->body.y, pl->body.w, pl->body.h)) {
                pl->hp += 6;
                if (pl->hp > pl->max_hp) pl->hp = pl->max_hp;
                audio_play_sfx(audio, SFX_PICKUP);
                pop_text_spawn(proj, "+6 HP", pl->body.x + 6.0f, pl->body.y - 8.0f, false);
                pk->active = false;
                break;
            }
        }
    }

    /* 3. Regular Enemies */
    for (int i = 0; i < MAX_ENEMIES; ++i) {
        Enemy *e = &pool->items[i];
        if (!e->active) continue;

        e->anim_time += dt;
        if (e->hit_flash_timer > 0.0f) {
            e->hit_flash_timer -= dt;
        }

        float best_dist = 9999.0f;
        const Player *target = find_nearest_player(players, active_players, e->body.x, &best_dist);
        float ex = e->body.x + e->body.w * 0.5f;
        float ey = e->body.y + e->body.h * 0.5f;
        float tx = target->body.x + target->body.w * 0.5f;
        float ty = target->body.y + target->body.h * 0.5f;

        if (e->kind == ENEMY_WASP) {
            e->body.vx = (float)e->facing * 46.0f;
            e->body.x += e->body.vx * dt;
            e->body.y = e->home_y + sinf(e->anim_time * 3.4f) * 10.0f;
            if (e->body.x < e->home_x - e->patrol_span) { e->body.x = e->home_x - e->patrol_span; e->facing = 1; }
            else if (e->body.x > e->home_x + e->patrol_span) { e->body.x = e->home_x + e->patrol_span; e->facing = -1; }
        } else if (e->kind == ENEMY_HORNET) {
            e->ai_timer -= dt;
            if (e->ai_substate == 0) {
                /* Patrol & stalk overhead */
                e->body.x += (float)e->facing * 56.0f * dt;
                e->body.y += (e->home_y + sinf(e->anim_time * 4.5f) * 8.0f - e->body.y) * (5.0f * dt);
                if (e->body.x < e->home_x - e->patrol_span) e->facing = 1;
                if (e->body.x > e->home_x + e->patrol_span) e->facing = -1;
                if (best_dist < 140.0f && e->ai_timer <= 0.0f && !target->dead) {
                    e->ai_substate = 1;
                    e->facing = (tx < ex) ? -1 : 1;
                    e->body.vx = (float)e->facing * 125.0f;
                    e->body.vy = 115.0f;
                    e->ai_timer = 0.65f;
                }
            } else {
                /* Dive swoop */
                e->body.x += e->body.vx * dt;
                e->body.y += e->body.vy * dt;
                e->body.vy -= 210.0f * dt; /* Pull back upward */
                if (e->ai_timer <= 0.0f || e->body.y < e->home_y - 12.0f) {
                    e->ai_substate = 0;
                    e->ai_timer = 1.6f;
                }
            }
        } else if (e->kind == ENEMY_SCARAB) {
            /* Mettaur-style Shield Guard / Pop-Up Spread */
            e->body.vx = 0.0f;
            e->body.vy += 800.0f * dt;
            physics_move_and_collide(&e->body, lvl, dt);
            e->facing = (tx < ex) ? -1 : 1;
            e->ai_timer -= dt;
            if (e->ai_timer <= 0.0f) {
                e->shielded = !e->shielded;
                if (!e->shielded && best_dist < 220.0f && !target->dead) {
                    float dir = (float)e->facing;
                    projectile_spawn(proj, PROJ_ENEMY_ORB, -1, ex + dir * 6.0f, ey, dir * 140.0f, 0.0f);
                    projectile_spawn(proj, PROJ_ENEMY_ORB, -1, ex + dir * 6.0f, ey, dir * 130.0f, -45.0f);
                    audio_play_sfx_pitch(audio, SFX_ENEMY_SHOT, 0.92f, 0.45f);
                    e->ai_timer = 1.15f;
                } else {
                    e->ai_timer = 1.60f;
                }
            }
        } else if (e->kind == ENEMY_ALIEN) {
            /* Agile running & leaping Bio-Hunter */
            e->body.vy += 840.0f * dt;
            if (e->body.vy > 320.0f) e->body.vy = 320.0f;
            if (best_dist < 230.0f && !target->dead) {
                e->facing = (tx < ex) ? -1 : 1;
                e->body.vx = (float)e->facing * 72.0f;
                e->ai_timer -= dt;
                if (e->body.on_ground && (e->ai_timer <= 0.0f || e->body.on_wall_left || e->body.on_wall_right)) {
                    e->body.vy = -255.0f;
                    e->ai_timer = 1.45f;
                }
            } else {
                e->body.vx = (float)e->facing * 42.0f;
                if (e->body.x < e->home_x - e->patrol_span) e->facing = 1;
                if (e->body.x > e->home_x + e->patrol_span) e->facing = -1;
            }
            physics_move_and_collide(&e->body, lvl, dt);
        } else {
            /* Grounded Spider Mech */
            e->body.vx = (float)e->facing * 26.0f;
            e->body.vy += 800.0f * dt;
            if (e->body.vy > 320.0f) e->body.vy = 320.0f;
            physics_move_and_collide(&e->body, lvl, dt);
            if (e->body.on_wall_left || e->body.x < e->home_x - e->patrol_span) e->facing = 1;
            else if (e->body.on_wall_right || e->body.x > e->home_x + e->patrol_span) e->facing = -1;
        }

        /* Ranged fire for Wasp, Spider, Alien */
        if (e->kind == ENEMY_WASP || e->kind == ENEMY_SPIDER || e->kind == ENEMY_ALIEN) {
            e->fire_timer -= dt;
            if (e->fire_timer <= 0.0f && best_dist < 210.0f && !target->dead) {
                float spd = (e->kind == ENEMY_WASP) ? 130.0f : 148.0f;
                fire_aimed_orb(proj, audio, ex, ey, tx, ty, spd, PROJ_ENEMY_ORB);
                e->fire_timer = (e->kind == ENEMY_ALIEN) ? 2.2f : 2.8f;
            }
        }

        /* Body Contact vs Players */
        for (int p = 0; p < active_players; ++p) {
            Player *pl = &players[p];
            if (pl->dead) continue;
            if (rects_overlap(e->body.x, e->body.y, e->body.w, e->body.h,
                              pl->body.x, pl->body.y, pl->body.w, pl->body.h)) {
                float kdir = (pl->body.x < e->body.x) ? -1.0f : 1.0f;
                player_apply_damage(pl, 3, kdir, audio, renderer, (p == 0) ? p1_in : NULL);
            }
        }

        /* Player Projectiles vs This Enemy */
        for (int j = 0; j < MAX_PROJECTILES; ++j) {
            Projectile *pr = &proj->items[j];
            if (!pr->active || pr->owner_slot < 0) continue;

            if (!rects_overlap(pr->x, pr->y, pr->w, pr->h,
                               e->body.x, e->body.y, e->body.w, e->body.h)) {
                continue;
            }

            int hit_dir = (pr->vx >= 0.0f) ? 1 : -1;
            bool charge2 = (pr->kind == PROJ_PLAYER_CHARGE2);
            bool charge1 = (pr->kind == PROJ_PLAYER_CHARGE1);

            /* Shield Scarab blocks frontal non-Tier-2 shots */
            bool hit_from_front = (hit_dir != e->facing);
            if (e->kind == ENEMY_SCARAB && e->shielded && hit_from_front && !charge2) {
                vfx_spawn(proj, VFX_SPARKS, pr->x + pr->w * 0.5f, pr->y + pr->h * 0.5f, -hit_dir);
                audio_play_sfx_pitch(audio, SFX_HIT_CONFIRM, 1.85f, 0.52f);
                pop_text_spawn(proj, "CLANG!", ex, e->body.y - 8.0f, false);
                pr->active = false;
                continue;
            }

            e->hp -= pr->damage;
            e->hit_flash_timer = 0.085f;
            Vector2 hit_screen = { ex - cam_pos.x, ey - cam_pos.y };
            bool killed = (e->hp <= 0);

            if (charge2) {
                float freeze = online_mode ? 0.055f : 0.095f;
                shaders_trigger_hit_frame(shaders, hit_screen, 1.15f, true, freeze);
                audio_play_sfx_pitch(audio, SFX_HIT_FRAME_HEAVY, 0.94f, 0.95f);
                renderer_add_shake(renderer, 6.0f, 0.22f);
                input_trigger_rumble(p1_in, 0.88f, 0.92f, 0.16f);
                vfx_spawn(proj, VFX_SPARKS, ex, ey, hit_dir);
            } else if (charge1) {
                audio_play_sfx_pitch(audio, SFX_HIT_CONFIRM, 0.95f, 0.80f);
                renderer_add_shake(renderer, 2.5f, 0.10f);
                input_trigger_rumble(p1_in, 0.35f, 0.50f, 0.08f);
                vfx_spawn(proj, VFX_SPARKS, ex, ey, hit_dir);
                if (killed) {
                    shaders_trigger_hit_frame(shaders, hit_screen, 0.72f, false, online_mode ? 0.030f : 0.048f);
                }
            } else {
                audio_play_sfx_pitch(audio, SFX_HIT_CONFIRM, 1.25f, 0.52f);
                vfx_spawn(proj, VFX_IMPACT, pr->x + pr->w * 0.5f, pr->y + pr->h * 0.5f, hit_dir);
            }

            if (killed) {
                bool big = (e->kind != ENEMY_WASP || charge2);
                vfx_spawn(proj, big ? VFX_EXPLOSION_BIG : VFX_EXPLOSION_SMALL, ex, ey, hit_dir);
                audio_play_sfx(audio, big ? SFX_EXPLOSION_BIG : SFX_EXPLOSION_SMALL);

                if (charge2 || charge1) {
                    const char *word = (e->kind == ENEMY_SCARAB && e->shielded && charge2)
                                           ? "SHATTER!"
                                           : pick_kill_callout();
                    pop_text_spawn(proj, word, ex, e->body.y - 10.0f, charge2);
                }

                /* 35% chance to drop an Energy Pack health pickup */
                if (GetRandomValue(1, 100) <= 35) {
                    spawn_pickup(pool, ex, ey);
                }

                e->active = false;
                if (!pr->piercing_on_kill) {
                    pr->active = false;
                }
                break;
            } else {
                pr->active = false;
            }
        }
    }

    /* 4. Update Stage Boss */
    update_boss(&pool->boss, lvl, players, active_players, proj,
                audio, renderer, shaders, p1_in, cam_pos, online_mode, dt);
}

static void render_boss(const Boss *b, const Assets *assets, Vector2 cam_pos) {
    if (b->type == BOSS_NONE || b->state == BOSS_STATE_DEFEATED) {
        return;
    }

    float sx = b->body.x - cam_pos.x;
    float sy = b->body.y - cam_pos.y;
    if (sx < -120.0f || sx > (float)(LUMPER_VIRTUAL_WIDTH + 120)) {
        return;
    }

    bool enraged = (b->hp * 2 <= b->max_hp);
    Color base_tint = enraged ? (Color){ 255, 165, 165, 255 } : WHITE;
    Color tint = (b->hit_flash_timer > 0.0f)
                     ? WHITE
                     : ((b->state == BOSS_STATE_DYING && ((int)(b->anim_time * 24.0f) % 2 == 0))
                            ? RED
                            : base_tint);

    if (b->type == BOSS_DRILL_TITAN) {
        /* 120px Tall Towering Drill Boss (Drill_Front 224x120 = 7x 32x120 + Drill_Back 64x120) */
        bool has_front = assets_has_texture(assets, TEX_BOSS_DRILL_FRONT);
        bool has_back  = assets_has_texture(assets, TEX_BOSS_DRILL_BACK);
        float jitter_y = (b->pattern_step == 1 || b->pattern_step == 2)
                             ? (float)GetRandomValue(-1, 1)
                             : 0.0f;

        if (has_front && has_back) {
            Texture2D tf = assets_get_texture(assets, TEX_BOSS_DRILL_FRONT);
            Texture2D tb = assets_get_texture(assets, TEX_BOSS_DRILL_BACK);
            int f = ((int)(b->anim_time * (b->pattern_step == 2 ? 36.0f : 22.0f))) % 7;

            /* Facing left: spinning drill cone on LEFT (32x120), back chassis on RIGHT (64x120) */
            Rectangle src_f = { (float)(f * 32), 0.0f, -32.0f, 120.0f };
            Rectangle dst_f = { floorf(sx - 2.0f), floorf(sy - 4.0f + jitter_y), 32.0f, 120.0f };

            Rectangle src_b = { 0.0f, 0.0f, -64.0f, 120.0f };
            Rectangle dst_b = { floorf(sx + 30.0f), floorf(sy - 4.0f + jitter_y), 64.0f, 120.0f };

            DrawTexturePro(tb, src_b, dst_b, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
            DrawTexturePro(tf, src_f, dst_f, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
        } else {
            DrawRectangle((int)sx, (int)sy, (int)b->body.w, (int)b->body.h, ORANGE);
            DrawRectangleLines((int)sx, (int)sy, (int)b->body.w, (int)b->body.h, WHITE);
        }
    } else if (b->type == BOSS_ARACHNID && assets_has_texture(assets, TEX_ENEMY_SPIDER)) {
        Texture2D tex = assets_get_texture(assets, TEX_ENEMY_SPIDER);
        int f = ((int)(b->anim_time * 10.0f)) % 4;
        Rectangle src = { (float)(f * 16), 0.0f, (b->facing < 0) ? -16.0f : 16.0f, 16.0f };
        Rectangle dst = { floorf(sx - 3.0f), floorf(sy - 8.0f), 48.0f, 48.0f };
        DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
    } else if (b->type == BOSS_FURNACE && assets_has_texture(assets, TEX_ENEMY_SCARAB)) {
        Texture2D tex = assets_get_texture(assets, TEX_ENEMY_SCARAB);
        int f = ((int)(b->anim_time * 10.0f)) % 4;
        Rectangle src = { (float)(f * 16), 0.0f, (b->facing < 0) ? -16.0f : 16.0f, 16.0f };
        Rectangle dst = { floorf(sx - 2.0f), floorf(sy - 8.0f), 48.0f, 48.0f };
        DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
    } else if (b->type == BOSS_SENTINEL && assets_has_texture(assets, TEX_ENEMY_ALIEN_RUN)) {
        TextureAssetId tid = b->body.on_ground ? TEX_ENEMY_ALIEN_RUN : TEX_ENEMY_ALIEN_JUMP;
        Texture2D tex = assets_get_texture(assets, tid);
        int f = ((int)(b->anim_time * 12.0f)) % 6;
        Rectangle src = { (float)(f * 32), 0.0f, (b->facing < 0) ? -32.0f : 32.0f, 32.0f };
        Rectangle dst = { floorf(sx - 10.0f), floorf(sy - 8.0f), 48.0f, 48.0f };
        DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
    } else if (b->type == BOSS_OVERLORD && assets_has_texture(assets, TEX_ENEMY_CENTIPEDE)) {
        Texture2D tex = assets_get_texture(assets, TEX_ENEMY_CENTIPEDE);
        int f = ((int)(b->anim_time * 12.0f)) % 4;
        Rectangle src = { (float)(f * 32), 0.0f, (b->facing < 0) ? -32.0f : 32.0f, 32.0f };
        Rectangle dst = { floorf(sx - 6.0f), floorf(sy - 8.0f), 64.0f, 64.0f };
        DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
    } else {
        DrawRectangle((int)sx, (int)sy, (int)b->body.w, (int)b->body.h, MAROON);
        DrawRectangleLines((int)sx, (int)sy, (int)b->body.w, (int)b->body.h, GOLD);
    }

    /* Glowing Front Energy Shield when Furnace Scarab charges */
    if (b->shielded) {
        int sh_x = (b->facing < 0) ? (int)(sx - 5.0f) : (int)(sx + b->body.w + 1.0f);
        DrawRectangle(sh_x, (int)sy + 2, 4, (int)b->body.h - 4, Fade((Color){ 80, 240, 255, 255 }, 0.85f));
    }
}

void enemy_pool_render(const EnemyPool *pool, const Assets *assets, Vector2 cam_pos) {
    /* 1. Energy Pack Pickups */
    bool has_pk = assets_has_texture(assets, TEX_PICKUP_ENERGY);
    Texture2D pk_tex = has_pk ? assets_get_texture(assets, TEX_PICKUP_ENERGY) : (Texture2D){ 0 };

    for (int i = 0; i < MAX_PICKUPS; ++i) {
        const EnergyPickup *pk = &pool->pickups[i];
        if (!pk->active) continue;
        if (pk->life < 2.0f && ((int)(pk->life * 16.0f) % 2 == 0)) continue;

        float sx = pk->body.x - cam_pos.x;
        float sy = pk->body.y - cam_pos.y + sinf(pk->anim_time * 6.0f) * 1.5f;
        if (has_pk) {
            DrawTexturePro(pk_tex, (Rectangle){ 0.0f, 0.0f, 16.0f, 16.0f },
                           (Rectangle){ floorf(sx - 2.0f), floorf(sy - 2.0f), 16.0f, 16.0f },
                           (Vector2){ 0.0f, 0.0f }, 0.0f, WHITE);
        } else {
            DrawRectangle((int)sx, (int)sy, 10, 10, LIME);
        }
    }

    /* 2. Regular Enemies */
    for (int i = 0; i < MAX_ENEMIES; ++i) {
        const Enemy *e = &pool->items[i];
        if (!e->active) continue;

        float sx = e->body.x - cam_pos.x;
        float sy = e->body.y - cam_pos.y;
        if (sx < -40.0f || sx > (float)(LUMPER_VIRTUAL_WIDTH + 40)) continue;

        Color tint = (e->hit_flash_timer > 0.0f) ? WHITE : (Color){ 255, 230, 230, 255 };

        if (e->kind == ENEMY_WASP && assets_has_texture(assets, TEX_ENEMY_WASP)) {
            Texture2D tex = assets_get_texture(assets, TEX_ENEMY_WASP);
            int f = ((int)(e->anim_time * 16.0f)) % 8;
            Rectangle src = { (float)(f * 16), 0.0f, (e->facing < 0) ? -16.0f : 16.0f, 16.0f };
            Rectangle dst = { floorf(sx - 1.0f), floorf(sy - 2.0f), 16.0f, 16.0f };
            DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
        } else if (e->kind == ENEMY_HORNET && assets_has_texture(assets, TEX_ENEMY_HORNET)) {
            Texture2D tex = assets_get_texture(assets, TEX_ENEMY_HORNET);
            int f = ((int)(e->anim_time * 14.0f)) % 8;
            Rectangle src = { (float)(f * 24), 0.0f, (e->facing < 0) ? -24.0f : 24.0f, 24.0f };
            Rectangle dst = { floorf(sx - 3.0f), floorf(sy - 4.0f), 24.0f, 24.0f };
            DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
        } else if (e->kind == ENEMY_SCARAB && assets_has_texture(assets, TEX_ENEMY_SCARAB)) {
            Texture2D tex = assets_get_texture(assets, TEX_ENEMY_SCARAB);
            int f = e->shielded ? 0 : (((int)(e->anim_time * 10.0f)) % 4);
            Rectangle src = { (float)(f * 16), 0.0f, (e->facing < 0) ? -16.0f : 16.0f, 16.0f };
            Rectangle dst = { floorf(sx - 2.0f), floorf(sy - 3.0f), 20.0f, 20.0f };
            DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
            if (e->shielded) {
                int sh_x = (e->facing < 0) ? (int)(sx - 3.0f) : (int)(sx + e->body.w + 1.0f);
                DrawRectangle(sh_x, (int)sy, 3, (int)e->body.h, (Color){ 80, 245, 255, 235 });
            }
        } else if (e->kind == ENEMY_ALIEN && assets_has_texture(assets, TEX_ENEMY_ALIEN_RUN)) {
            TextureAssetId tid = e->body.on_ground ? TEX_ENEMY_ALIEN_RUN : TEX_ENEMY_ALIEN_JUMP;
            Texture2D tex = assets_get_texture(assets, tid);
            int f = ((int)(e->anim_time * 11.0f)) % 6;
            int pad = assets_get_bottom_pad(assets, TEX_ENEMY_ALIEN_IDLE);
            Rectangle src = { (float)(f * 32), 0.0f, (e->facing < 0) ? -32.0f : 32.0f, 32.0f };
            Rectangle dst = { floorf(sx - 8.0f), floorf(sy + e->body.h - 32.0f + (float)pad), 32.0f, 32.0f };
            DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
        } else if (assets_has_texture(assets, TEX_ENEMY_SPIDER)) {
            Texture2D tex = assets_get_texture(assets, TEX_ENEMY_SPIDER);
            int f = ((int)(e->anim_time * 9.0f)) % 4;
            Rectangle src = { (float)(f * 16), 0.0f, (e->facing < 0) ? -16.0f : 16.0f, 16.0f };
            Rectangle dst = { floorf(sx - 2.0f), floorf(sy - 3.0f), 20.0f, 20.0f };
            DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
        } else {
            DrawRectangle((int)sx, (int)sy, (int)e->body.w, (int)e->body.h, RED);
        }

        if (e->hp < e->max_hp && e->max_hp > 1) {
            int bw = 16;
            int bx = (int)floorf(sx + (e->body.w - (float)bw) * 0.5f);
            int by = (int)floorf(sy - 6.0f);
            int fill = (e->hp * bw) / e->max_hp;
            DrawRectangle(bx - 1, by - 1, bw + 2, 4, (Color){ 8, 12, 20, 220 });
            DrawRectangle(bx, by, fill, 2, GOLD);
        }
    }

    /* 3. Stage Boss */
    render_boss(&pool->boss, assets, cam_pos);
}
'@

# ------------------------------------------------------------------------------
# 7. src/core/game_state.c (Boss Arena Camera Lock + F7 Boss Warp shortcut)
# ------------------------------------------------------------------------------
Write-ProjectFile "src/core/game_state.c" @'
#include "core/game_state.h"

#include <math.h>
#include <raylib.h>
#include <stdio.h>
#include <string.h>

static void snap_camera_to_player(GameState *gs) {
    float max_x = level_pixel_width(&gs->level) - (float)LUMPER_VIRTUAL_WIDTH;
    float max_y = level_pixel_height(&gs->level) - (float)LUMPER_VIRTUAL_HEIGHT;
    if (max_x < 0.0f) max_x = 0.0f;
    if (max_y < 0.0f) max_y = 0.0f;

    float tx = gs->players[0].body.x - (float)LUMPER_VIRTUAL_WIDTH * 0.42f;
    float ty = gs->players[0].body.y - (float)LUMPER_VIRTUAL_HEIGHT * 0.55f;

    if (tx < 0.0f) tx = 0.0f;
    if (tx > max_x) tx = max_x;
    if (ty < 0.0f) ty = 0.0f;
    if (ty > max_y) ty = max_y;

    gs->cam_pos = (Vector2){ tx, ty };
}

static void update_camera(GameState *gs, float dt) {
    const Player *p = &gs->players[0];
    float max_x = level_pixel_width(&gs->level) - (float)LUMPER_VIRTUAL_WIDTH;
    float max_y = level_pixel_height(&gs->level) - (float)LUMPER_VIRTUAL_HEIGHT;
    if (max_x < 0.0f) max_x = 0.0f;
    if (max_y < 0.0f) max_y = 0.0f;

    float target_x, target_y;
    if (gs->level.boss_door_locked && gs->level.boss_door_x > 0) {
        /* Smoothly lock camera cleanly onto the 480px Boss Arena */
        target_x = (float)(gs->level.boss_door_x * gs->level.tile_size);
        target_y = max_y;
    } else {
        float lookahead = (float)p->facing * 36.0f;
        target_x = p->body.x + lookahead - (float)LUMPER_VIRTUAL_WIDTH * 0.45f;
        target_y = p->body.y - (float)LUMPER_VIRTUAL_HEIGHT * 0.54f;
    }

    if (target_x < 0.0f) target_x = 0.0f;
    if (target_x > max_x) target_x = max_x;
    if (target_y < 0.0f) target_y = 0.0f;
    if (target_y > max_y) target_y = max_y;

    float smooth = 1.0f - expf(-9.0f * dt);
    gs->cam_pos.x += (target_x - gs->cam_pos.x) * smooth;
    gs->cam_pos.y += (target_y - gs->cam_pos.y) * smooth;
}

static void setup_current_level(GameState *gs) {
    gs->world_tick = 0;
    gs->stage_time_sec = 0.0f;
    gs->screen_timer = 0.0f;
    gs->gameover_selected = 0;

    if (gs->shaders) {
        shaders_reset(gs->shaders);
    }

    level_load(&gs->level, gs->current_level);
    projectile_pool_init(&gs->projectiles);
    enemy_pool_populate_level(&gs->enemies, &gs->level);
    player_init(&gs->players[0], 0, gs->level.spawn_p1);
    player_init(&gs->players[1], 1, gs->level.spawn_p2);
    snap_camera_to_player(gs);
}

void game_state_init(GameState *gs, const Assets *assets, const AudioSystem *audio, ShaderSystem *shaders) {
    memset(gs, 0, sizeof(*gs));
    gs->assets = assets;
    gs->audio = audio;
    gs->shaders = shaders;
    gs->screen = SCREEN_START_MENU;
    gs->session_mode = SESSION_OFFLINE_SOLO;
    gs->current_level = 1;

    menu_start_init(&gs->start_menu);
    lobby_init(&gs->lobby);
    menu_pause_init(&gs->pause_menu);
    scene_credits_init(&gs->credits);
    setup_current_level(gs);
}

bool game_state_is_online(const GameState *gs) {
    return gs->session_mode == SESSION_ONLINE_HOST ||
           gs->session_mode == SESSION_ONLINE_CLIENT;
}

const char *game_state_level_name(const GameState *gs) {
    return gs->level.name;
}

void game_state_enter_screen(GameState *gs, GameScreen next_screen) {
    gs->screen = next_screen;
    gs->pause_menu_open = false;
    gs->sim_paused = false;
    gs->screen_timer = 0.0f;
    gs->gameover_selected = 0;
    if (gs->shaders) {
        shaders_reset(gs->shaders);
    }
}

void game_state_start_campaign(GameState *gs, GameSessionMode mode, int level_id) {
    if (level_id < 1) level_id = 1;
    if (level_id > LUMPER_TOTAL_LEVELS) level_id = LUMPER_TOTAL_LEVELS;

    gs->session_mode = mode;
    gs->current_level = level_id;
    gs->pause_menu_open = false;
    gs->sim_paused = false;
    setup_current_level(gs);
    gs->screen = SCREEN_PLAYING;
}

void game_state_restart_level(GameState *gs) {
    setup_current_level(gs);
}

/* Phase 5 Co-op P2 Preview AI (replaced by ENet peer packets in Phase 6) */
static void simulate_p2_coop_preview(GameState *gs, Renderer *renderer, float dt) {
    Player *p1 = &gs->players[0];
    Player *p2 = &gs->players[1];

    InputState bot_in;
    memset(&bot_in, 0, sizeof(bot_in));

    float dx = (p1->body.x - 28.0f) - p2->body.x;
    if (dx > 18.0f)       bot_in.tick_mask |= INPUT_RIGHT;
    else if (dx < -18.0f) bot_in.tick_mask |= INPUT_LEFT;

    if (fabsf(dx) > 96.0f && p2->body.on_ground) {
        bot_in.tick_mask |= INPUT_DASH;
        bot_in.tick_pressed |= INPUT_DASH;
    }

    if ((p1->body.y < p2->body.y - 24.0f || p2->body.on_wall_right || p2->body.on_wall_left) &&
        (gs->world_tick % 24 == 0)) {
        bot_in.tick_mask |= INPUT_JUMP;
        bot_in.tick_pressed |= INPUT_JUMP;
    }

    if (gs->world_tick % 40 == 0) {
        bot_in.tick_mask |= INPUT_SHOOT;
        bot_in.tick_pressed |= INPUT_SHOOT;
    }

    if (fabsf(p1->body.x - p2->body.x) > 280.0f && !gs->level.boss_door_locked) {
        p2->body.x = p1->body.x - 16.0f;
        p2->body.y = p1->body.y - 12.0f;
        p2->body.vx = 0.0f;
        p2->body.vy = 0.0f;
    }

    player_update(p2, &bot_in, &gs->level, &gs->projectiles, NULL, renderer, true, dt);
}

static void update_playing(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    if (!gs->pause_menu_open) {
        if (input_is_pressed(in, INPUT_PAUSE)) {
            gs->pause_menu_open = true;
            menu_pause_reset(&gs->pause_menu);
            audio_play_sfx(gs->audio, SFX_UI_PAUSE_OPEN);
            input_trigger_rumble(in, 0.20f, 0.20f, 0.05f);
        }
    } else {
        menu_pause_update(gs, in, renderer, dt);
        if (gs->screen != SCREEN_PLAYING || gs->quit_requested) {
            return;
        }
    }

    bool online = game_state_is_online(gs);

    gs->sim_paused = (gs->pause_menu_open && !online);
    if (gs->sim_paused) {
        return;
    }

    if (shaders_in_hitstop(gs->shaders)) {
        return;
    }

    gs->world_tick++;
    gs->stage_time_sec += dt;

    bool accept_p1 = !gs->pause_menu_open;
    int active_players = online ? 2 : 1;

    /* F7 Developer Quick-Warp straight to the current stage's Boss Door! */
    if (accept_p1 && IsKeyPressed(KEY_F7) && gs->level.boss_door_x > 0 && !gs->level.boss_door_locked) {
        gs->players[0].body.x = (float)((gs->level.boss_door_x - 2) * LUMPER_TILE_SIZE);
        gs->players[0].body.y = 13.0f * (float)LUMPER_TILE_SIZE;
        gs->players[0].body.vx = 0.0f;
        gs->players[0].body.vy = 0.0f;
        snap_camera_to_player(gs);
    }

    player_update(&gs->players[0], in, &gs->level, &gs->projectiles, gs->audio, renderer, accept_p1, dt);
    if (online) {
        simulate_p2_coop_preview(gs, renderer, dt);
    }

    projectile_pool_update(&gs->projectiles, &gs->level, dt);
    enemy_pool_update(&gs->enemies, &gs->level, gs->players, active_players,
                      &gs->projectiles, gs->audio, renderer, gs->shaders,
                      in, gs->cam_pos, online, dt);

    update_camera(gs, dt);

    if (gs->players[0].reached_goal || (accept_p1 && IsKeyPressed(KEY_F5))) {
        audio_play_sfx(gs->audio, SFX_STAGE_CLEAR);
        game_state_enter_screen(gs, SCREEN_LEVEL_CLEAR);
        return;
    }

    if (gs->players[0].dead || (accept_p1 && IsKeyPressed(KEY_F6))) {
        audio_play_sfx(gs->audio, SFX_GAME_OVER);
        game_state_enter_screen(gs, SCREEN_GAME_OVER);
        return;
    }
}

static void render_playing_world(const GameState *gs) {
    level_render(&gs->level, gs->assets, gs->cam_pos, gs->stage_time_sec);
    enemy_pool_render(&gs->enemies, gs->assets, gs->cam_pos);

    if (game_state_is_online(gs)) {
        player_render(&gs->players[1], gs->assets, gs->cam_pos);
    }
    player_render(&gs->players[0], gs->assets, gs->cam_pos);
    projectile_pool_render(&gs->projectiles, gs->assets, gs->cam_pos);
}

static void update_level_clear(GameState *gs, const InputState *in, float dt) {
    gs->screen_timer += dt;
    if (gs->screen_timer < 0.35f) {
        return;
    }

    if (input_is_pressed(in, INPUT_CONFIRM) || input_is_pressed(in, INPUT_JUMP)) {
        audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
        if (gs->current_level >= LUMPER_TOTAL_LEVELS) {
            scene_credits_reset(&gs->credits);
            game_state_enter_screen(gs, SCREEN_CREDITS);
        } else {
            game_state_start_campaign(gs, gs->session_mode, gs->current_level + 1);
        }
    }
}

static void render_level_clear(const GameState *gs, const InputState *in) {
    render_playing_world(gs);
    DrawRectangle(0, 0, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT, (Color){ 6, 12, 24, 195 });

    int bw = 296, bh = 118;
    int bx = (LUMPER_VIRTUAL_WIDTH - bw) / 2;
    int by = (LUMPER_VIRTUAL_HEIGHT - bh) / 2;

    DrawRectangle(bx, by, bw, bh, (Color){ 12, 22, 38, 242 });
    DrawRectangleLines(bx, by, bw, bh, (Color){ 80, 255, 180, 255 });

    char hdr[64];
    snprintf(hdr, sizeof(hdr), "STAGE 0%d CLEARED!", gs->current_level);
    int hw = assets_measure_text(gs->assets, hdr, 18);
    assets_draw_text(gs->assets, hdr, (LUMPER_VIRTUAL_WIDTH - hw) / 2, by + 16, 18, (Color){ 80, 255, 180, 255 });

    int nw = assets_measure_text(gs->assets, gs->level.name, 10);
    assets_draw_text(gs->assets, gs->level.name, (LUMPER_VIRTUAL_WIDTH - nw) / 2, by + 46, 10, WHITE);

    char tbuf[48];
    snprintf(tbuf, sizeof(tbuf), "CLEAR TIME: %.1fs", gs->stage_time_sec);
    int tw = assets_measure_text(gs->assets, tbuf, 10);
    assets_draw_text(gs->assets, tbuf, (LUMPER_VIRTUAL_WIDTH - tw) / 2, by + 64, 10, GOLD);

    const char *next_msg = (gs->current_level >= LUMPER_TOTAL_LEVELS)
                               ? "Press Confirm to view CREDITS"
                               : "Press Confirm for NEXT STAGE";
    if (in->active_device == INPUT_DEVICE_GAMEPAD_XBOX) {
        next_msg = (gs->current_level >= LUMPER_TOTAL_LEVELS)
                       ? "Press [A] to view CREDITS"
                       : "Press [A] for NEXT STAGE";
    }
    int mw = assets_measure_text(gs->assets, next_msg, 10);
    assets_draw_text(gs->assets, next_msg, (LUMPER_VIRTUAL_WIDTH - mw) / 2, by + 90, 10, SKYBLUE);
}

static void update_game_over(GameState *gs, const InputState *in, float dt) {
    gs->screen_timer += dt;
    if (input_is_pressed(in, INPUT_UP) || input_is_pressed(in, INPUT_DOWN)) {
        gs->gameover_selected = 1 - gs->gameover_selected;
        audio_play_sfx(gs->audio, SFX_UI_MOVE);
    }

    if (gs->screen_timer >= 0.25f && input_is_pressed(in, INPUT_CONFIRM)) {
        audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
        if (gs->gameover_selected == 0) {
            game_state_start_campaign(gs, gs->session_mode, gs->current_level);
        } else {
            game_state_enter_screen(gs, SCREEN_START_MENU);
        }
    }
}

static void render_game_over(const GameState *gs) {
    DrawRectangle(0, 0, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT, (Color){ 16, 8, 12, 255 });

    const char *hdr = "MISSION FAILED";
    int hw = assets_measure_text(gs->assets, hdr, 22);
    assets_draw_text(gs->assets, hdr, (LUMPER_VIRTUAL_WIDTH - hw) / 2, 72, 22, (Color){ 245, 72, 88, 255 });

    const char *opts[2] = { "RETRY STAGE", "RETURN TO TITLE" };
    for (int i = 0; i < 2; ++i) {
        bool sel = (i == gs->gameover_selected);
        int oy = 128 + i * 24;
        int ow = 160;
        int ox = (LUMPER_VIRTUAL_WIDTH - ow) / 2;
        if (sel) {
            DrawRectangle(ox, oy - 4, ow, 20, (Color){ 78, 22, 32, 255 });
            DrawRectangleLines(ox, oy - 4, ow, 20, (Color){ 255, 110, 120, 255 });
            assets_draw_text(gs->assets, ">", ox + 8, oy + 1, 10, GOLD);
        }
        assets_draw_text(gs->assets, opts[i], ox + 22, oy + 1, 10, sel ? WHITE : GRAY);
    }
}

void game_state_update(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    switch (gs->screen) {
        case SCREEN_START_MENU:
            menu_start_update(gs, in, dt);
            break;
        case SCREEN_LOBBY:
            lobby_update(gs, in, dt);
            break;
        case SCREEN_PLAYING:
            update_playing(gs, in, renderer, dt);
            break;
        case SCREEN_LEVEL_CLEAR:
            update_level_clear(gs, in, dt);
            break;
        case SCREEN_GAME_OVER:
            update_game_over(gs, in, dt);
            break;
        case SCREEN_CREDITS:
            scene_credits_update(gs, in, dt);
            break;
        default:
            break;
    }
}

void game_state_render(const GameState *gs, const InputState *in, const Renderer *renderer) {
    switch (gs->screen) {
        case SCREEN_START_MENU:
            menu_start_render(gs, in);
            break;
        case SCREEN_LOBBY:
            lobby_render(gs, in);
            break;
        case SCREEN_PLAYING:
            render_playing_world(gs);
            hud_render(gs, in);
            if (gs->pause_menu_open) {
                menu_pause_render(gs, in, renderer);
            }
            break;
        case SCREEN_LEVEL_CLEAR:
            render_level_clear(gs, in);
            break;
        case SCREEN_GAME_OVER:
            render_game_over(gs);
            break;
        case SCREEN_CREDITS:
            scene_credits_render(gs, in);
            break;
        default:
            break;
    }
}
'@

# ------------------------------------------------------------------------------
# 8. src/ui/hud.c (Adds Vertical Mega Man Boss HP Bar & WARNING Intro Banner)
# ------------------------------------------------------------------------------
Write-ProjectFile "src/ui/hud.c" @'
#include "ui/hud.h"
#include "core/assets.h"
#include "core/config.h"
#include "core/game_state.h"

#include <math.h>
#include <raylib.h>
#include <stdio.h>

static void draw_vertical_hp_bar(const Assets *assets, int x, int y,
                                 int hp, int max_hp, Color fill_col, const char *tag) {
    const int segments = 14;
    const int seg_w = 8;
    const int seg_h = 3;
    const int gap = 1;
    const int bar_h = segments * (seg_h + gap) + 3;

    DrawRectangle(x - 2, y - 2, seg_w + 4, bar_h + 14, (Color){ 8, 14, 24, 210 });
    DrawRectangleLines(x - 2, y - 2, seg_w + 4, bar_h + 14, (Color){ 64, 105, 145, 255 });

    int filled = 0;
    if (max_hp > 0 && hp > 0) {
        filled = (hp * segments + max_hp - 1) / max_hp;
        if (filled > segments) filled = segments;
    }

    for (int i = 0; i < segments; ++i) {
        int sy = y + (segments - 1 - i) * (seg_h + gap);
        Color c = (i < filled) ? fill_col : (Color){ 28, 36, 52, 255 };
        DrawRectangle(x, sy, seg_w, seg_h, c);
    }

    assets_draw_text(assets, tag, x - 1, y + bar_h + 2, 8, WHITE);
}

void hud_render(const GameState *gs, const InputState *in) {
    bool online = game_state_is_online(gs);
    const Player *p1 = &gs->players[0];
    const Boss *boss = &gs->enemies.boss;

    /* Top Stage Banner */
    DrawRectangle(0, 0, LUMPER_VIRTUAL_WIDTH, 22, (Color){ 8, 14, 24, 215 });
    DrawLine(0, 22, LUMPER_VIRTUAL_WIDTH, 22, (Color){ 46, 98, 142, 255 });

    char stage_hdr[96];
    snprintf(stage_hdr, sizeof(stage_hdr), "0%d // %s",
             gs->current_level, game_state_level_name(gs));
    assets_draw_text(gs->assets, stage_hdr, 8, 6, 10, WHITE);

    int total_tenths = (int)(gs->stage_time_sec * 10.0f);
    int mins = total_tenths / 600;
    int secs = (total_tenths / 10) % 60;
    int tenths = total_tenths % 10;
    char clock_buf[32];
    snprintf(clock_buf, sizeof(clock_buf), "%02d:%02d.%d", mins, secs, tenths);
    int cw = assets_measure_text(gs->assets, clock_buf, 10);
    assets_draw_text(gs->assets, clock_buf, (LUMPER_VIRTUAL_WIDTH - cw) / 2, 6, 10, GOLD);

    if (online) {
        const char *badge = (gs->session_mode == SESSION_ONLINE_HOST) ? "ONLINE HOST" : "ONLINE CLIENT";
        int bw = assets_measure_text(gs->assets, badge, 10);
        int bx = LUMPER_VIRTUAL_WIDTH - bw - 18;
        float pulse = 0.5f + 0.5f * sinf(gs->stage_time_sec * 6.0f);
        DrawCircle(bx - 6, 11, 3.0f, Fade((Color){ 60, 255, 160, 255 }, 0.45f + 0.55f * pulse));
        assets_draw_text(gs->assets, badge, bx, 6, 10, (Color){ 80, 255, 180, 255 });
    } else {
        const char *badge = "OFFLINE SOLO";
        int bw = assets_measure_text(gs->assets, badge, 10);
        assets_draw_text(gs->assets, badge, LUMPER_VIRTUAL_WIDTH - bw - 8, 6, 10, SKYBLUE);
    }

    /* Player Vertical HP Bars */
    draw_vertical_hp_bar(gs->assets, 10, 30, p1->hp, p1->max_hp, (Color){ 48, 200, 255, 255 }, "P1");
    if (online) {
        const Player *p2 = &gs->players[1];
        draw_vertical_hp_bar(gs->assets, LUMPER_VIRTUAL_WIDTH - 20, 30,
                             p2->hp, p2->max_hp, (Color){ 255, 92, 110, 255 }, "P2");
    }

    /* Vertical Buster Charge Gauge beside P1 HP */
    float charge_pct = p1->charge_time / PLAYER_CHARGE_T2_SEC;
    if (charge_pct > 1.0f) charge_pct = 1.0f;
    int cx = 24, cy = 30, ch = 56;
    DrawRectangle(cx - 1, cy - 1, 6, ch + 2, (Color){ 8, 14, 24, 200 });
    DrawRectangleLines(cx - 1, cy - 1, 6, ch + 2, (Color){ 64, 105, 145, 255 });
    if (charge_pct > 0.02f) {
        int fill_h = (int)(charge_pct * (float)ch);
        Color c_col = (p1->charge_tier == 2)
                          ? (((int)(gs->stage_time_sec * 20.0f) % 2 == 0) ? GOLD : WHITE)
                          : ((p1->charge_tier == 1) ? (Color){ 72, 230, 255, 255 } : (Color){ 60, 130, 180, 255 });
        DrawRectangle(cx, cy + (ch - fill_h), 4, fill_h, c_col);
    }

    /* Air-Dash Pip under P1 HP */
    DrawRectangle(8, 106, 14, 6, (Color){ 10, 16, 28, 210 });
    DrawRectangle(9, 107, 12, 4, p1->air_dash_available ? (Color){ 80, 255, 180, 255 } : DARKGRAY);

    /* Boss Vertical HP Bar (Mega Man style, fills dramatically during Intro) */
    if (boss->state == BOSS_STATE_INTRO || boss->state == BOSS_STATE_ACTIVE || boss->state == BOSS_STATE_DYING) {
        int boss_bar_x = online ? (LUMPER_VIRTUAL_WIDTH - 36) : (LUMPER_VIRTUAL_WIDTH - 20);
        int shown_hp = boss->hp;
        if (boss->state == BOSS_STATE_INTRO) {
            float fill_t = 1.0f - (boss->state_timer / 1.45f);
            if (fill_t < 0.0f) fill_t = 0.0f;
            if (fill_t > 1.0f) fill_t = 1.0f;
            shown_hp = (int)((float)boss->max_hp * fill_t);
        }
        Color bcol = (boss->hp * 2 <= boss->max_hp && boss->state == BOSS_STATE_ACTIVE)
                         ? (Color){ 255, 70, 90, 255 }
                         : (Color){ 255, 175, 45, 255 };
        draw_vertical_hp_bar(gs->assets, boss_bar_x, 30, shown_hp, boss->max_hp, bcol, "BS");

        /* Boss Nameplate at top-center under clock */
        int nw = assets_measure_text(gs->assets, boss->name, 9);
        int nx = (LUMPER_VIRTUAL_WIDTH - nw) / 2;
        DrawRectangle(nx - 6, 25, nw + 12, 13, (Color){ 24, 10, 16, 210 });
        DrawRectangleLines(nx - 6, 25, nw + 12, 13, bcol);
        assets_draw_text(gs->assets, boss->name, nx, 27, 9, WHITE);
    }

    /* Flashing WARNING // BOSS APPROACHING Banner during Intro */
    if (boss->state == BOSS_STATE_INTRO) {
        float flash = 0.45f + 0.55f * fabsf(sinf(boss->anim_time * 16.0f));
        int by = 92;
        DrawRectangle(0, by, LUMPER_VIRTUAL_WIDTH, 48, Fade((Color){ 32, 6, 14, 255 }, 0.85f));
        DrawLine(0, by, LUMPER_VIRTUAL_WIDTH, by, Fade(RED, flash));
        DrawLine(0, by + 48, LUMPER_VIRTUAL_WIDTH, by + 48, Fade(RED, flash));

        const char *warn = "WARNING // BOSS APPROACHING";
        int ww = assets_measure_text(gs->assets, warn, 16);
        assets_draw_text(gs->assets, warn, (LUMPER_VIRTUAL_WIDTH - ww) / 2, by + 8, 16,
                         Fade((Color){ 255, 75, 95, 255 }, flash));

        int nw = assets_measure_text(gs->assets, boss->name, 10);
        assets_draw_text(gs->assets, boss->name, (LUMPER_VIRTUAL_WIDTH - nw) / 2, by + 30, 10, GOLD);
    }

    /* Bottom Combat Hint Strip */
    DrawRectangle(0, LUMPER_VIRTUAL_HEIGHT - 16, LUMPER_VIRTUAL_WIDTH, 16, (Color){ 8, 12, 22, 195 });
    const char *controls = (in->active_device == INPUT_DEVICE_KEYBOARD)
                               ? "WASD/Arrows:Move  Z/Space:Jump  X/J:Shoot/Charge  C/Shift:Dash  F7:BossWarp  Esc:Pause"
                               : "Stick/DPad:Move  A:Jump  X/RT:Shoot/Charge  B/RB/LT:Dash  F7:BossWarp  Start:Pause";
    assets_draw_text(gs->assets, controls, 6, LUMPER_VIRTUAL_HEIGHT - 13, 8, (Color){ 165, 190, 220, 255 });
}
'@

# ------------------------------------------------------------------------------
# 9. Upgrade all 5 JSON Levels to 96x20 with dedicated 480px Boss Chambers
# ------------------------------------------------------------------------------
function New-TileGrid {
    param([int]$W, [int]$H)
    $grid = @()
    for ($y = 0; $y -lt $H; $y++) {
        $grid += ,(New-Object char[] $W)
        for ($x = 0; $x -lt $W; $x++) { $grid[$y][$x] = '.' }
    }
    return $grid
}

function Set-Rect {
    param($Grid, [int]$X0, [int]$Y0, [int]$X1, [int]$Y1, [char]$Ch)
    for ($y = $Y0; $y -le $Y1; $y++) {
        for ($x = $X0; $x -le $X1; $x++) {
            if ($y -ge 0 -and $y -lt $Grid.Count -and $x -ge 0 -and $x -lt $Grid[0].Count) {
                $Grid[$y][$x] = $Ch
            }
        }
    }
}

function Add-BossChamber {
    param($Grid, [bool]$AddSideCatwalks, [bool]$AddHighDrillCatwalks)
    # Clean flat boss arena floor (x=64..95, y=16..19) + right arena wall (x=95)
    Set-Rect $Grid 64 16 95 19 '#'
    Set-Rect $Grid 95 0  95 19 '#'
    # Exit Teleport Gate (sealed until Boss dies)
    Set-Rect $Grid 92 14 93 15 'G'

    if ($AddSideCatwalks) {
        Set-Rect $Grid 71 12 75 12 '='
        Set-Rect $Grid 84 12 88 12 '='
    }
    if ($AddHighDrillCatwalks) {
        # High safety catwalks for clearing the 120px tall Bore Titan Drill Boss!
        Set-Rect $Grid 70 11 74 11 '='
        Set-Rect $Grid 77  8 82  8 '='
        Set-Rect $Grid 70  7 73  7 '='
    }
}

function Save-LevelJson {
    param([int]$Id, [int]$Biome, [string]$Name, $Grid, [int[]]$Sp1, [int[]]$Sp2)
    $rows = @()
    for ($y = 0; $y -lt $Grid.Count; $y++) {
        $rows += -join $Grid[$y]
    }
    $obj = [ordered]@{
        id          = $Id
        biome       = $Biome
        name        = $Name
        width       = $Grid[0].Count
        height      = $Grid.Count
        boss_door_x = 66
        spawn_p1    = $Sp1
        spawn_p2    = $Sp2
        rows        = $rows
    }
    $json = $obj | ConvertTo-Json -Depth 4
    Write-ProjectFile "assets/levels/level_0$Id.json" $json
}

# Stage 01: Outpost Perimeter -> Aegis Arachnid
$g1 = New-TileGrid 96 20
Set-Rect $g1 0 0 0 19 '#'
Set-Rect $g1 0 16 17 19 '#'
Set-Rect $g1 12 13 15 13 '='
Set-Rect $g1 21 16 34 19 '#'
Set-Rect $g1 26 15 28 15 '^'
Set-Rect $g1 34 9 35 19 'B'
Set-Rect $g1 39 5 40 16 'B'
Set-Rect $g1 36 18 42 19 '#'
Set-Rect $g1 41 9 50 10 'B'
Set-Rect $g1 44 13 48 13 '='
Set-Rect $g1 53 12 58 12 '='
Set-Rect $g1 59 16 64 19 '#'
Add-BossChamber $g1 $true $false
Save-LevelJson 1 1 "OUTPOST PERIMETER" $g1 @(3,14) @(5,14)

# Stage 02: Iron Foundry -> Furnace Scarab
$g2 = New-TileGrid 96 20
Set-Rect $g2 0 0 0 19 '#'
Set-Rect $g2 0 16 12 19 '#'
Set-Rect $g2 13 18 22 19 '#'
Set-Rect $g2 14 17 21 17 '^'
Set-Rect $g2 15 14 18 14 '='
Set-Rect $g2 23 15 31 19 '#'
Set-Rect $g2 31 7 32 19 'B'
Set-Rect $g2 36 10 37 19 'B'
Set-Rect $g2 33 18 35 18 '^'
Set-Rect $g2 38 11 47 12 'B'
Set-Rect $g2 50 11 55 11 '='
Set-Rect $g2 58 16 64 19 '#'
Add-BossChamber $g2 $true $false
Save-LevelJson 2 2 "IRON FOUNDRY" $g2 @(3,14) @(5,14)

# Stage 03: Cryo-Bio Lab -> Cryo Sentinel
$g3 = New-TileGrid 96 20
Set-Rect $g3 0 0 0 19 '#'
Set-Rect $g3 0 17 15 19 '#'
Set-Rect $g3 10 14 14 14 '='
Set-Rect $g3 16 12 22 19 '#'
Set-Rect $g3 22 6 23 19 'B'
Set-Rect $g3 27 4 28 15 'B'
Set-Rect $g3 24 18 35 19 '#'
Set-Rect $g3 29 8 38 9 'B'
Set-Rect $g3 41 10 46 10 '='
Set-Rect $g3 49 12 54 12 '='
Set-Rect $g3 57 16 64 19 '#'
Add-BossChamber $g3 $true $false
Save-LevelJson 3 3 "CRYO-BIO LAB" $g3 @(3,15) @(5,15)

# Stage 04: Subterranean Bore -> 120px Bore Titan Mk-IV Drill Boss!
$g4 = New-TileGrid 96 20
Set-Rect $g4 0 0 0 19 '#'
Set-Rect $g4 0 0 95 2 '#'
Set-Rect $g4 0 15 14 19 '#'
Set-Rect $g4 19 15 26 19 '#'
Set-Rect $g4 22 14 23 14 '^'
Set-Rect $g4 30 13 34 13 '='
Set-Rect $g4 38 11 42 11 '='
Set-Rect $g4 46 14 55 19 '#'
Set-Rect $g4 50 7 51 14 'B'
Set-Rect $g4 58 16 64 19 '#'
Add-BossChamber $g4 $false $true
Save-LevelJson 4 4 "SUBTERRANEAN BORE" $g4 @(3,13) @(5,13)

# Stage 05: Lumper Citadel -> Centipede Overlord
$g5 = New-TileGrid 96 20
Set-Rect $g5 0 0 0 19 '#'
Set-Rect $g5 0 16 10 19 '#'
Set-Rect $g5 14 14 18 14 '='
Set-Rect $g5 22 12 24 19 'B'
Set-Rect $g5 29 9 31 19 'B'
Set-Rect $g5 36 12 42 12 '='
Set-Rect $g5 46 8 47 18 'B'
Set-Rect $g5 51 6 52 15 'B'
Set-Rect $g5 48 18 55 19 '#'
Set-Rect $g5 48 17 50 17 '^'
Set-Rect $g5 53 9 60 10 'B'
Set-Rect $g5 60 16 64 19 '#'
Add-BossChamber $g5 $true $false
Save-LevelJson 5 5 "LUMPER CITADEL" $g5 @(3,14) @(5,14)

Write-Host "`nPhase 5 deployment complete! Rebuild and run 'lumper' in CLion." -ForegroundColor Green