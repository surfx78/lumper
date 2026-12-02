# apply_phase_7a.ps1
# Run from: C:\Users\microsoft\CLionProjects\lumper
$ErrorActionPreference = "Stop"

if (-not (Test-Path "CMakeLists.txt") -or -not (Test-Path "src/levels/level.c")) {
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

function Patch-Utf8File {
    param(
        [string]$RelPath,
        [array]$Replacements
    )
    $full = Join-Path (Get-Location) $RelPath
    $text = ([System.IO.File]::ReadAllText($full)) -replace "`r`n", "`n" -replace "`r", "`n"
    foreach ($rep in $Replacements) {
        $find = ($rep.Find) -replace "`r`n", "`n" -replace "`r", "`n"
        $with = ($rep.With) -replace "`r`n", "`n" -replace "`r", "`n"
        if (-not $text.Contains($find)) {
            throw "Patch anchor not found in $RelPath : $($find.Substring(0, [Math]::Min(80, $find.Length)))"
        }
        $text = $text.Replace($find, $with)
    }
    [System.IO.File]::WriteAllText($full, $text, $utf8NoBom)
    Write-Host "  [PATCH] $RelPath" -ForegroundColor Green
}

Write-Host "Applying Lumper Phase 7A: Checkpoints, Cracked Blocks, Conveyors/Ice & Co-op Boss Scaling..." -ForegroundColor Cyan

# 1. src/net/net_protocol.h (Protocol v4)
Patch-Utf8File "src/net/net_protocol.h" @(
    @{
        Find = '#define LUMPER_NET_PROTOCOL_VER  3u'
        With = '#define LUMPER_NET_PROTOCOL_VER  4u'
    }
)

# 2. src/net/net.h (NET_WFLAG_CHECKPOINT + NET_FX_TILE_BREAK)
Patch-Utf8File "src/net/net.h" @(
    @{
        Find = @'
#define NET_WFLAG_BOSS_LOCKED   (1u << 0)
#define NET_WFLAG_BOSS_DEFEATED (1u << 1)
'@
        With = @'
#define NET_WFLAG_BOSS_LOCKED   (1u << 0)
#define NET_WFLAG_BOSS_DEFEATED (1u << 1)
#define NET_WFLAG_CHECKPOINT    (1u << 2)
'@
    },
    @{
        Find = @'
    NET_FX_HITFRAME,
    NET_FX_SFX
} NetFxType;
'@
        With = @'
    NET_FX_HITFRAME,
    NET_FX_SFX,
    NET_FX_TILE_BREAK
} NetFxType;
'@
    },
    @{
        Find = @'
void net_session_emit_sfx(NetSession *s, uint8_t sfx_id, float pitch, float volume);
bool net_session_pop_fx_event(NetSession *s, NetFxEvent *out_ev);
'@
        With = @'
void net_session_emit_sfx(NetSession *s, uint8_t sfx_id, float pitch, float volume);
void net_session_emit_tile_break(NetSession *s, uint8_t tx, uint8_t ty);
bool net_session_pop_fx_event(NetSession *s, NetFxEvent *out_ev);
'@
    }
)

# 3. src/net/net_session.c (Reliable NET_FX_TILE_BREAK emit & parse)
Patch-Utf8File "src/net/net_session.c" @(
    @{
        Find = @'
        case NET_FX_SFX:
            if (len < 11) return;
            ev.subtype = net_rd_u8(data, &off);
            ev.a       = net_rd_f32(data, &off);
            ev.b       = net_rd_f32(data, &off);
            fx_queue_push(s, &ev);
            break;
'@
        With = @'
        case NET_FX_SFX:
            if (len < 11) return;
            ev.subtype = net_rd_u8(data, &off);
            ev.a       = net_rd_f32(data, &off);
            ev.b       = net_rd_f32(data, &off);
            fx_queue_push(s, &ev);
            break;

        case NET_FX_TILE_BREAK:
            if (len < 4) return;
            ev.subtype = net_rd_u8(data, &off);
            ev.flags   = net_rd_u8(data, &off);
            fx_queue_push(s, &ev);
            break;
'@
    },
    @{
        Find = @'
bool net_session_pop_fx_event(NetSession *s, NetFxEvent *out_ev) {
'@
        With = @'
void net_session_emit_tile_break(NetSession *s, uint8_t tx, uint8_t ty) {
    if (!can_host_emit_fx(s)) return;

    uint8_t buf[8];
    size_t off = 0;
    net_wr_u8(buf, &off, (uint8_t)NET_PKT_FX_EVENT);
    net_wr_u8(buf, &off, (uint8_t)NET_FX_TILE_BREAK);
    net_wr_u8(buf, &off, tx);
    net_wr_u8(buf, &off, ty);

    if (net_transport_send(s->transport, NET_CH_RELIABLE, buf, off, true)) {
        s->packets_sent++;
    }
}

bool net_session_pop_fx_event(NetSession *s, NetFxEvent *out_ev) {
'@
    }
)

# 4. src/levels/level.h
Write-Utf8File "src/levels/level.h" @'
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
    TILE_SOLID_ACCENT = 5,
    TILE_CONVEYOR_L = 6,
    TILE_CONVEYOR_R = 7,
    TILE_ICE = 8,
    TILE_CRACKED = 9,
    TILE_CHECKPOINT = 10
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

    /* Mid-stage Checkpoint (C tile) */
    bool has_checkpoint;
    bool checkpoint_active;
    Vector2 checkpoint_pos;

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
bool level_is_cracked(const Level *lvl, int tx, int ty);
bool level_is_checkpoint(const Level *lvl, int tx, int ty);
bool level_break_tile(Level *lvl, int tx, int ty);

float level_pixel_width(const Level *lvl);
float level_pixel_height(const Level *lvl);

void level_render(const Level *lvl, const Assets *assets, Vector2 cam_pos, float time_sec);

#endif /* LUMPER_LEVEL_H */
'@

# 5. src/levels/level.c
Write-Utf8File "src/levels/level.c" @'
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
        case '<': return (uint8_t)TILE_CONVEYOR_L;
        case '>': return (uint8_t)TILE_CONVEYOR_R;
        case 'I': return (uint8_t)TILE_ICE;
        case 'X': return (uint8_t)TILE_CRACKED;
        case 'C': return (uint8_t)TILE_CHECKPOINT;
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
        snprintf(lvl->name, sizeof(lvl->name), "%s", j_name->valuestring);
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
                uint8_t tile = char_to_tile(s[x]);
                lvl->tiles[y][x] = tile;
                if (tile == (uint8_t)TILE_CHECKPOINT) {
                    lvl->has_checkpoint = true;
                    float cpy = (float)((y + 1) * lvl->tile_size) - 20.0f;
                    if (cpy < 16.0f) cpy = 16.0f;
                    lvl->checkpoint_pos = (Vector2){ (float)(x * lvl->tile_size), cpy };
                }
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
    if (ty < 0 || ty >= lvl->height) {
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
    return (t == TILE_SOLID ||
            t == TILE_SOLID_ACCENT ||
            t == TILE_CONVEYOR_L ||
            t == TILE_CONVEYOR_R ||
            t == TILE_ICE ||
            t == TILE_CRACKED);
}

bool level_is_oneway(const Level *lvl, int tx, int ty) {
    return level_get_tile(lvl, tx, ty) == TILE_ONEWAY;
}

bool level_is_hazard(const Level *lvl, int tx, int ty) {
    return level_get_tile(lvl, tx, ty) == TILE_HAZARD;
}

bool level_is_goal(const Level *lvl, int tx, int ty) {
    /* Exit Teleport Portal only activates once the Stage Boss is defeated */
    if (lvl->boss_door_x > 0 && !lvl->boss_defeated) {
        return false;
    }
    return level_get_tile(lvl, tx, ty) == TILE_GOAL;
}

bool level_is_cracked(const Level *lvl, int tx, int ty) {
    return level_get_tile(lvl, tx, ty) == TILE_CRACKED;
}

bool level_is_checkpoint(const Level *lvl, int tx, int ty) {
    return level_get_tile(lvl, tx, ty) == TILE_CHECKPOINT;
}

bool level_break_tile(Level *lvl, int tx, int ty) {
    if (!lvl || tx < 0 || tx >= lvl->width || ty < 0 || ty >= lvl->height) {
        return false;
    }
    if ((TileType)lvl->tiles[ty][tx] != TILE_CRACKED) {
        return false;
    }
    lvl->tiles[ty][tx] = (uint8_t)TILE_EMPTY;
    return true;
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
            } else if (t == TILE_CONVEYOR_L || t == TILE_CONVEYOR_R) {
                int dir = (t == TILE_CONVEYOR_R) ? 1 : -1;
                DrawRectangle(ix, iy, ts, ts, (Color){ 36, 40, 48, 255 });
                DrawRectangle(ix, iy, ts, 5, (Color){ 58, 64, 76, 255 });
                DrawRectangle(ix, iy, ts, 1, (Color){ 255, 178, 62, 255 });
                DrawRectangleLines(ix, iy, ts, ts, (Color){ 90, 96, 110, 255 });

                int shift = ((int)(time_sec * 36.0f)) % 8;
                if (dir < 0) shift = 7 - shift;
                for (int k = -1; k <= 2; ++k) {
                    int cx = ix + k * 8 + shift;
                    if (cx >= ix + 1 && cx <= ix + ts - 2) {
                        DrawLine(cx, iy + 2, cx - dir * 2, iy + 4, GOLD);
                        DrawLine(cx, iy + 2, cx - dir * 2, iy + 1, GOLD);
                    }
                }
                DrawCircle(ix + 4, iy + 11, 2.0f, (Color){ 130, 140, 155, 255 });
                DrawCircle(ix + ts - 4, iy + 11, 2.0f, (Color){ 130, 140, 155, 255 });
            } else if (t == TILE_ICE) {
                DrawRectangle(ix, iy, ts, ts, (Color){ 95, 205, 238, 235 });
                DrawRectangle(ix, iy, ts, 3, (Color){ 215, 250, 255, 255 });
                DrawLine(ix + 2, iy + 11, ix + 8, iy + 5, Fade(WHITE, 0.72f));
                DrawLine(ix + 8, iy + 13, ix + 14, iy + 7, Fade(WHITE, 0.55f));
                DrawRectangleLines(ix, iy, ts, ts, (Color){ 155, 240, 255, 255 });
            } else if (t == TILE_CRACKED) {
                float pulse = 0.55f + 0.45f * sinf(time_sec * 6.0f + (float)tx);
                DrawRectangle(ix, iy, ts, ts, (Color){ 54, 44, 48, 255 });
                DrawRectangleLines(ix, iy, ts, ts, (Color){ 135, 112, 92, 255 });
                Color crack = Fade((Color){ 255, 200, 72, 255 }, pulse);
                DrawLine(ix + 2, iy + 3, ix + 8, iy + 8, crack);
                DrawLine(ix + 8, iy + 8, ix + 13, iy + 5, crack);
                DrawLine(ix + 8, iy + 8, ix + 5, iy + 14, crack);
                DrawLine(ix + 8, iy + 8, ix + 13, iy + 13, crack);
                DrawPixel(ix + 8, iy + 8, WHITE);
            } else if (t == TILE_CHECKPOINT) {
                float pulse = 0.5f + 0.5f * sinf(time_sec * 7.0f);
                Color col = lvl->checkpoint_active
                                ? (Color){ 72, 255, 190, 255 }
                                : (Color){ 180, 145, 70, 255 };
                /* Pedestal & holographic beacon pole */
                DrawRectangle(ix + 2, iy + ts - 4, ts - 4, 4, (Color){ 46, 58, 76, 255 });
                DrawRectangle(ix + 7, iy - 12, 2, ts + 8, (Color){ 120, 145, 175, 255 });
                DrawCircle(ix + 8, iy - 12, 4.0f + (lvl->checkpoint_active ? pulse * 1.5f : 0.0f),
                           Fade(col, lvl->checkpoint_active ? (0.55f + 0.45f * pulse) : 0.65f));
                DrawCircle(ix + 8, iy - 12, 2.0f, lvl->checkpoint_active ? WHITE : col);
                if (lvl->checkpoint_active) {
                    DrawLine(ix + 8, iy - 12, ix + 8, iy + ts - 4, Fade(col, 0.6f));
                    assets_draw_text(assets, "CP", ix + 2, iy - 24, 8, col);
                }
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
                DrawRectangle(dx, top_y, ts, door_h, (Color){ 44, 16, 26, 245 });
                DrawRectangleLines(dx, top_y, ts, door_h, (Color){ 255, 72, 95, 255 });
                for (int sy = top_y + 8; sy < bot_y - 8; sy += 16) {
                    DrawRectangle(dx + 3, sy, ts - 6, 6, Fade((Color){ 255, 75, 95, 255 }, 0.45f + 0.45f * pulse));
                }
                DrawLine(dx + ts - 1, top_y, dx + ts - 1, bot_y, GOLD);
            } else {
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

# 6. src/physics/physics.h
Write-Utf8File "src/physics/physics.h" @'
#ifndef LUMPER_PHYSICS_H
#define LUMPER_PHYSICS_H

#include "levels/level.h"

#include <stdbool.h>

typedef struct PhysicsBody {
    float x;
    float y;
    float w;
    float h;
    float vx;
    float vy;

    bool on_ground;
    bool on_ceiling;
    bool on_wall_left;
    bool on_wall_right;
    bool on_oneway;
    bool on_ice;
    float surface_vx;

    bool touching_hazard;
    bool touching_goal;
    bool touching_checkpoint;
    int checkpoint_tx;
    int checkpoint_ty;
    bool drop_through_oneway;
} PhysicsBody;

/* Deterministic axis-separated swept AABB vs. tilemap solver */
void physics_move_and_collide(PhysicsBody *body, const Level *lvl, float dt);

#endif /* LUMPER_PHYSICS_H */
'@

# 7. src/physics/physics.c
Write-Utf8File "src/physics/physics.c" @'
#include "physics/physics.h"

#include <math.h>

#define PHYS_EPS 0.01f
#define PHYS_CONVEYOR_SPEED 58.0f

void physics_move_and_collide(PhysicsBody *b, const Level *lvl, float dt) {
    const float ts = (float)lvl->tile_size;

    b->on_ground = false;
    b->on_ceiling = false;
    b->on_wall_left = false;
    b->on_wall_right = false;
    b->on_oneway = false;
    b->on_ice = false;
    b->surface_vx = 0.0f;
    b->touching_hazard = false;
    b->touching_goal = false;
    b->touching_checkpoint = false;

    /* --- 1. Horizontal Sweep --- */
    b->x += b->vx * dt;

    int top_tile    = (int)floorf((b->y + PHYS_EPS) / ts);
    int bottom_tile = (int)floorf((b->y + b->h - PHYS_EPS) / ts);

    if (b->vx > 0.0f) {
        int right_tile = (int)floorf((b->x + b->w) / ts);
        for (int ty = top_tile; ty <= bottom_tile; ++ty) {
            if (level_is_solid(lvl, right_tile, ty)) {
                b->x = (float)right_tile * ts - b->w - PHYS_EPS;
                b->vx = 0.0f;
                b->on_wall_right = true;
                break;
            }
        }
    } else if (b->vx < 0.0f) {
        int left_tile = (int)floorf(b->x / ts);
        for (int ty = top_tile; ty <= bottom_tile; ++ty) {
            if (level_is_solid(lvl, left_tile, ty)) {
                b->x = (float)(left_tile + 1) * ts + PHYS_EPS;
                b->vx = 0.0f;
                b->on_wall_left = true;
                break;
            }
        }
    }

    /* --- 2. Vertical Sweep --- */
    float prev_bottom = b->y + b->h;
    b->y += b->vy * dt;

    int left_tile  = (int)floorf((b->x + PHYS_EPS) / ts);
    int right_tile = (int)floorf((b->x + b->w - PHYS_EPS) / ts);

    if (b->vy >= 0.0f) {
        int foot_tile = (int)floorf((b->y + b->h) / ts);
        for (int tx = left_tile; tx <= right_tile; ++tx) {
            if (level_is_solid(lvl, tx, foot_tile)) {
                b->y = (float)foot_tile * ts - b->h;
                b->vy = 0.0f;
                b->on_ground = true;
                break;
            }
            if (!b->drop_through_oneway && level_is_oneway(lvl, tx, foot_tile)) {
                float tile_top = (float)foot_tile * ts;
                if (prev_bottom <= tile_top + 2.5f) {
                    b->y = tile_top - b->h;
                    b->vy = 0.0f;
                    b->on_ground = true;
                    b->on_oneway = true;
                    break;
                }
            }
        }
    } else {
        int head_tile = (int)floorf(b->y / ts);
        for (int tx = left_tile; tx <= right_tile; ++tx) {
            if (level_is_solid(lvl, tx, head_tile)) {
                b->y = (float)(head_tile + 1) * ts + PHYS_EPS;
                b->vy = 0.0f;
                b->on_ceiling = true;
                break;
            }
        }
    }

    /* --- 2b. Ground Surface Modifiers (Conveyors & Cryo Ice) --- */
    if (b->on_ground && !b->on_oneway) {
        int mid_tx = (int)floorf((b->x + b->w * 0.5f) / ts);
        int f_ty   = (int)floorf((b->y + b->h + 0.5f) / ts);
        TileType ft = level_get_tile(lvl, mid_tx, f_ty);
        if (ft == TILE_CONVEYOR_L) {
            b->surface_vx = -PHYS_CONVEYOR_SPEED;
        } else if (ft == TILE_CONVEYOR_R) {
            b->surface_vx = PHYS_CONVEYOR_SPEED;
        } else if (ft == TILE_ICE) {
            b->on_ice = true;
        }
    }

    /* --- 3. Side Wall Probes (2.0px reach for reliable Mega Man X wall-slide & single-wall climb) --- */
    int w_top = (int)floorf((b->y + 3.0f) / ts);
    int w_bot = (int)floorf((b->y + b->h - 3.0f) / ts);

    int probe_l = (int)floorf((b->x - 2.0f) / ts);
    int probe_r = (int)floorf((b->x + b->w + 2.0f) / ts);

    for (int ty = w_top; ty <= w_bot; ++ty) {
        if (level_is_solid(lvl, probe_l, ty)) b->on_wall_left = true;
        if (level_is_solid(lvl, probe_r, ty)) b->on_wall_right = true;
    }

    /* --- 4. Overlap Probes (Hazards, Checkpoints & Stage Exit Portal) --- */
    int o_l = (int)floorf((b->x + 2.0f) / ts);
    int o_r = (int)floorf((b->x + b->w - 2.0f) / ts);
    int o_t = (int)floorf((b->y + 2.0f) / ts);
    int o_b = (int)floorf((b->y + b->h - 1.0f) / ts);

    for (int ty = o_t; ty <= o_b; ++ty) {
        for (int tx = o_l; tx <= o_r; ++tx) {
            if (level_is_hazard(lvl, tx, ty))     b->touching_hazard = true;
            if (level_is_goal(lvl, tx, ty))       b->touching_goal = true;
            if (level_is_checkpoint(lvl, tx, ty)) {
                b->touching_checkpoint = true;
                b->checkpoint_tx = tx;
                b->checkpoint_ty = ty;
            }
        }
    }
}
'@

# 8. src/entities/player.c (Conveyor belt carry + Cryo Ice low friction)
Patch-Utf8File "src/entities/player.c" @(
    @{
        Find = @'
#define P_GROUND_ACCEL       1650.0f
#define P_GROUND_DECEL       1850.0f
'@
        With = @'
#define P_GROUND_ACCEL       1650.0f
#define P_GROUND_DECEL       1850.0f
#define P_ICE_ACCEL          380.0f
#define P_ICE_DECEL          190.0f
'@
    },
    @{
        Find = @'
    if (p->is_dashing) {
        p->dash_timer -= dt;
        p->body.vx = (float)p->dash_dir * P_DASH_SPEED;
'@
        With = @'
    if (p->is_dashing) {
        p->dash_timer -= dt;
        p->body.vx = (float)p->dash_dir * P_DASH_SPEED + (p->body.on_ground ? p->body.surface_vx * 0.5f : 0.0f);
'@
    },
    @{
        Find = @'
    if (!p->is_dashing && p->hurt_lock_timer <= 0.0f) {
        if (p->wall_jump_lock_timer <= 0.0f) {
            float max_spd = (p->dash_jumping && !p->body.on_ground) ? P_DASH_JUMP_SPEED : P_RUN_SPEED;
            float target_vx = move_x * max_spd;
            float accel = p->body.on_ground
                              ? ((move_x != 0.0f) ? P_GROUND_ACCEL : P_GROUND_DECEL)
                              : ((move_x != 0.0f) ? P_AIR_ACCEL    : P_AIR_DECEL);
            p->body.vx = approach(p->body.vx, target_vx, accel * dt);
        }
    }
'@
        With = @'
    if (!p->is_dashing && p->hurt_lock_timer <= 0.0f) {
        if (p->wall_jump_lock_timer <= 0.0f) {
            float max_spd = (p->dash_jumping && !p->body.on_ground) ? P_DASH_JUMP_SPEED : P_RUN_SPEED;
            float target_vx = move_x * max_spd + (p->body.on_ground ? p->body.surface_vx : 0.0f);
            float accel;
            if (p->body.on_ground) {
                if (p->body.on_ice) {
                    accel = (move_x != 0.0f) ? P_ICE_ACCEL : P_ICE_DECEL;
                } else {
                    accel = (move_x != 0.0f) ? P_GROUND_ACCEL : P_GROUND_DECEL;
                }
            } else {
                accel = (move_x != 0.0f) ? P_AIR_ACCEL : P_AIR_DECEL;
            }
            p->body.vx = approach(p->body.vx, target_vx, accel * dt);
        }
    }
'@
    }
)

# 9. src/entities/projectile.h & src/entities/projectile.c (Cracked block breaking via Charge Shots)
Patch-Utf8File "src/entities/projectile.h" @(
    @{
        Find = @'
#define MAX_PROJECTILES 80
#define MAX_VFX_BURSTS  64
#define MAX_POP_TEXTS   24
'@
        With = @'
#define MAX_PROJECTILES        80
#define MAX_VFX_BURSTS         64
#define MAX_POP_TEXTS          24
#define MAX_BROKEN_TILE_EVENTS 8
'@
    },
    @{
        Find = @'
typedef struct ProjectilePool {
    Projectile items[MAX_PROJECTILES];
    VfxBurst vfx[MAX_VFX_BURSTS];
    PopText popups[MAX_POP_TEXTS];
    struct NetSession *net_broadcast;
} ProjectilePool;
'@
        With = @'
typedef struct BrokenTileEvent {
    int tx;
    int ty;
} BrokenTileEvent;

typedef struct ProjectilePool {
    Projectile items[MAX_PROJECTILES];
    VfxBurst vfx[MAX_VFX_BURSTS];
    PopText popups[MAX_POP_TEXTS];
    BrokenTileEvent broken_tiles[MAX_BROKEN_TILE_EVENTS];
    int broken_tile_count;
    struct NetSession *net_broadcast;
} ProjectilePool;
'@
    },
    @{
        Find = 'void projectile_pool_update(ProjectilePool *pool, const Level *lvl, float dt);'
        With = 'void projectile_pool_update(ProjectilePool *pool, Level *lvl, float dt);'
    }
)

Patch-Utf8File "src/entities/projectile.c" @(
    @{
        Find = @'
void projectile_pool_update(ProjectilePool *pool, const Level *lvl, float dt) {
    const float ts = (float)lvl->tile_size;

    for (int i = 0; i < MAX_PROJECTILES; ++i) {
'@
        With = @'
void projectile_pool_update(ProjectilePool *pool, Level *lvl, float dt) {
    const float ts = (float)lvl->tile_size;
    pool->broken_tile_count = 0;

    for (int i = 0; i < MAX_PROJECTILES; ++i) {
'@
    },
    @{
        Find = @'
        if (level_is_solid(lvl, tx, ty)) {
            int dir = (p->vx >= 0.0f) ? 1 : -1;
            vfx_spawn(pool, (p->kind == PROJ_PLAYER_CHARGE2) ? VFX_EXPLOSION_SMALL : VFX_IMPACT, cx, cy, dir);
            p->active = false;
        }
'@
        With = @'
        if (level_is_solid(lvl, tx, ty)) {
            int dir = (p->vx >= 0.0f) ? 1 : -1;
            if (level_is_cracked(lvl, tx, ty)) {
                if (p->kind == PROJ_PLAYER_CHARGE1 || p->kind == PROJ_PLAYER_CHARGE2) {
                    if (level_break_tile(lvl, tx, ty)) {
                        float bx = ((float)tx + 0.5f) * ts;
                        float by = ((float)ty + 0.5f) * ts;
                        vfx_spawn(pool, VFX_EXPLOSION_SMALL, bx, by, dir);
                        vfx_spawn(pool, VFX_SPARKS, bx, by, dir);
                        pop_text_spawn(pool, "CRACK!", bx, (float)(ty * lvl->tile_size) - 6.0f,
                                       (p->kind == PROJ_PLAYER_CHARGE2));
                        if (pool->broken_tile_count < MAX_BROKEN_TILE_EVENTS) {
                            pool->broken_tiles[pool->broken_tile_count].tx = tx;
                            pool->broken_tiles[pool->broken_tile_count].ty = ty;
                            pool->broken_tile_count++;
                        }
                    }
                    if (p->kind != PROJ_PLAYER_CHARGE2) {
                        p->active = false;
                    }
                } else {
                    vfx_spawn(pool, VFX_SPARKS, cx, cy, -dir);
                    p->active = false;
                }
            } else {
                vfx_spawn(pool, (p->kind == PROJ_PLAYER_CHARGE2) ? VFX_EXPLOSION_SMALL : VFX_IMPACT, cx, cy, dir);
                p->active = false;
            }
        }
'@
    }
)

# 10. src/entities/enemy.h & src/entities/enemy.c (Co-op 1.35x Boss HP scaling + public pickup spawn)
Patch-Utf8File "src/entities/enemy.h" @(
    @{
        Find = @'
void enemy_pool_init(EnemyPool *pool);
void enemy_pool_populate_level(EnemyPool *pool, const Level *lvl);
'@
        With = @'
void enemy_pool_init(EnemyPool *pool);
void enemy_pool_populate_level(EnemyPool *pool, const Level *lvl, bool coop_mode);
void enemy_pool_spawn_pickup(EnemyPool *pool, float x, float y);
'@
    }
)

Patch-Utf8File "src/entities/enemy.c" @(
    @{
        Find = @'
static void init_stage_boss(Boss *b, const Level *lvl) {
'@
        With = @'
void enemy_pool_spawn_pickup(EnemyPool *pool, float x, float y) {
    if (!pool) return;
    spawn_pickup(pool, x, y);
}

static void init_stage_boss(Boss *b, const Level *lvl, bool coop_mode) {
'@
    },
    @{
        Find = @'
    b->home_x = b->body.x;
    b->home_y = b->body.y;
}

void enemy_pool_init(EnemyPool *pool) {
    memset(pool, 0, sizeof(*pool));
}

void enemy_pool_populate_level(EnemyPool *pool, const Level *lvl) {
    enemy_pool_init(pool);
    init_stage_boss(&pool->boss, lvl);
'@
        With = @'
    if (coop_mode && b->max_hp > 0) {
        b->max_hp = (b->max_hp * 135 + 50) / 100;
        b->hp = b->max_hp;
    }

    b->home_x = b->body.x;
    b->home_y = b->body.y;
}

void enemy_pool_init(EnemyPool *pool) {
    memset(pool, 0, sizeof(*pool));
}

void enemy_pool_populate_level(EnemyPool *pool, const Level *lvl, bool coop_mode) {
    enemy_pool_init(pool);
    init_stage_boss(&pool->boss, lvl, coop_mode);
'@
    }
)

# 11. src/core/game_state.h & src/core/game_state.c (Checkpoint persistence, broken block sync, Co-op Boss scaling)
Patch-Utf8File "src/core/game_state.h" @(
    @{
        Find = @'
    /* Phase 6C-2: Mid-Game Disconnect Recovery UI */
    bool client_disconnected;
    int disconnect_selected;
    float disconnect_timer;
    float net_banner_timer;
    char net_banner_text[96];
'@
        With = @'
    /* Phase 6C-2: Mid-Game Disconnect Recovery UI */
    bool client_disconnected;
    int disconnect_selected;
    float disconnect_timer;
    float net_banner_timer;
    char net_banner_text[96];

    /* Phase 7A: Mid-Stage Checkpoint Persistence across Retries */
    bool checkpoint_reached;
    int checkpoint_level;
    Vector2 checkpoint_pos;
'@
    }
)

Patch-Utf8File "src/core/game_state.c" @(
    @{
        Find = @'
static void setup_current_level(GameState *gs) {
    gs->world_tick = 0;
    gs->stage_time_sec = 0.0f;
    gs->screen_timer = 0.0f;
    gs->gameover_selected = 0;
    gs->prev_remote_mask = 0;
    gs->client_disconnected = false;
    gs->disconnect_selected = 0;
    gs->disconnect_timer = 0.0f;

    if (gs->shaders) {
        shaders_reset(gs->shaders);
    }

    level_load(&gs->level, gs->current_level);
    projectile_pool_init(&gs->projectiles);
    projectile_pool_set_net_broadcast(
        &gs->projectiles,
        (gs->session_mode == SESSION_ONLINE_HOST) ? gs->net : NULL);
    enemy_pool_populate_level(&gs->enemies, &gs->level);
    player_init(&gs->players[0], 0, gs->level.spawn_p1);
    player_init(&gs->players[1], 1, gs->level.spawn_p2);
    snap_camera_to_local_player(gs);
}
'@
        With = @'
static void setup_current_level(GameState *gs, bool use_checkpoint) {
    gs->world_tick = 0;
    gs->stage_time_sec = 0.0f;
    gs->screen_timer = 0.0f;
    gs->gameover_selected = 0;
    gs->prev_remote_mask = 0;
    gs->client_disconnected = false;
    gs->disconnect_selected = 0;
    gs->disconnect_timer = 0.0f;

    if (gs->shaders) {
        shaders_reset(gs->shaders);
    }

    level_load(&gs->level, gs->current_level);
    projectile_pool_init(&gs->projectiles);
    projectile_pool_set_net_broadcast(
        &gs->projectiles,
        (gs->session_mode == SESSION_ONLINE_HOST) ? gs->net : NULL);
    enemy_pool_populate_level(&gs->enemies, &gs->level, game_state_is_online(gs));

    Vector2 sp1 = gs->level.spawn_p1;
    Vector2 sp2 = gs->level.spawn_p2;
    if (use_checkpoint && gs->checkpoint_reached && gs->checkpoint_level == gs->current_level) {
        gs->level.checkpoint_active = true;
        gs->level.checkpoint_pos = gs->checkpoint_pos;
        sp1 = gs->checkpoint_pos;
        sp2 = gs->checkpoint_pos;
        int tx_r = (int)floorf((sp1.x + 16.0f) / (float)gs->level.tile_size);
        int ty_c = (int)floorf((sp1.y + 8.0f) / (float)gs->level.tile_size);
        if (!level_is_solid(&gs->level, tx_r, ty_c)) {
            sp2.x += 14.0f;
        }
    } else {
        gs->checkpoint_reached = false;
        gs->checkpoint_level = gs->current_level;
    }

    player_init(&gs->players[0], 0, sp1);
    player_init(&gs->players[1], 1, sp2);
    snap_camera_to_local_player(gs);
}
'@
    },
    @{
        Find = @'
    scene_credits_init(&gs->credits);
    setup_current_level(gs);
}
'@
        With = @'
    scene_credits_init(&gs->credits);
    setup_current_level(gs, false);
}
'@
    },
    @{
        Find = @'
    if (next_screen == SCREEN_START_MENU || next_screen == SCREEN_LOBBY) {
        gs->net_banner_timer = 0.0f;
        gs->net_banner_text[0] = '\0';
    }
'@
        With = @'
    if (next_screen == SCREEN_START_MENU || next_screen == SCREEN_LOBBY) {
        gs->net_banner_timer = 0.0f;
        gs->net_banner_text[0] = '\0';
        gs->checkpoint_reached = false;
    } else if (next_screen == SCREEN_LEVEL_CLEAR) {
        gs->checkpoint_reached = false;
    }
'@
    },
    @{
        Find = @'
    setup_current_level(gs);
    gs->screen = SCREEN_PLAYING;
}

void game_state_restart_level(GameState *gs) {
    setup_current_level(gs);
    if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
        net_session_host_launch_game(gs->net, gs->current_level);
    }
}
'@
        With = @'
    setup_current_level(gs, false);
    gs->screen = SCREEN_PLAYING;
}

void game_state_restart_level(GameState *gs) {
    setup_current_level(gs, false);
    if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
        net_session_host_launch_game(gs->net, gs->current_level);
    }
}
'@
    },
    @{
        Find = @'
    uint8_t wf = 0u;
    if (gs->level.boss_door_locked) wf |= NET_WFLAG_BOSS_LOCKED;
    if (gs->level.boss_defeated)    wf |= NET_WFLAG_BOSS_DEFEATED;
    snap.world_flags = wf;
'@
        With = @'
    uint8_t wf = 0u;
    if (gs->level.boss_door_locked)  wf |= NET_WFLAG_BOSS_LOCKED;
    if (gs->level.boss_defeated)     wf |= NET_WFLAG_BOSS_DEFEATED;
    if (gs->level.checkpoint_active) wf |= NET_WFLAG_CHECKPOINT;
    snap.world_flags = wf;
'@
    },
    @{
        Find = @'
            case NET_FX_SFX:
                if (ev.subtype < (uint8_t)SFX_COUNT) {
                    float pitch = ev.a;
                    float vol = ev.b;
                    if (pitch < 0.25f) pitch = 0.25f;
                    if (pitch > 3.0f)  pitch = 3.0f;
                    if (vol < 0.0f)    vol = 0.0f;
                    if (vol > 1.5f)    vol = 1.5f;
                    audio_play_sfx_pitch(gs->audio, (SfxId)ev.subtype, pitch, vol);
                }
                break;
'@
        With = @'
            case NET_FX_SFX:
                if (ev.subtype < (uint8_t)SFX_COUNT) {
                    float pitch = ev.a;
                    float vol = ev.b;
                    if (pitch < 0.25f) pitch = 0.25f;
                    if (pitch > 3.0f)  pitch = 3.0f;
                    if (vol < 0.0f)    vol = 0.0f;
                    if (vol > 1.5f)    vol = 1.5f;
                    audio_play_sfx_pitch(gs->audio, (SfxId)ev.subtype, pitch, vol);
                }
                break;

            case NET_FX_TILE_BREAK:
                level_break_tile(&gs->level, (int)ev.subtype, (int)ev.flags);
                break;
'@
    },
    @{
        Find = @'
    if ((int)snap->level_id >= 1 && (int)snap->level_id <= LUMPER_TOTAL_LEVELS &&
        (int)snap->level_id != gs->current_level) {
        gs->current_level = (int)snap->level_id;
        setup_current_level(gs);
    }

    gs->world_tick     = (uint64_t)snap->tick;
    gs->stage_time_sec = snap->stage_time_sec;
    gs->level.boss_door_locked = (snap->world_flags & NET_WFLAG_BOSS_LOCKED) != 0;
    gs->level.boss_defeated    = (snap->world_flags & NET_WFLAG_BOSS_DEFEATED) != 0;

    player_apply_net_snap(&gs->players[0], &snap->players[0], NULL);
    player_apply_net_snap(&gs->players[1], &snap->players[1], NULL);
'@
        With = @'
    if ((int)snap->level_id >= 1 && (int)snap->level_id <= LUMPER_TOTAL_LEVELS &&
        (int)snap->level_id != gs->current_level) {
        gs->current_level = (int)snap->level_id;
        setup_current_level(gs, false);
    }

    gs->world_tick     = (uint64_t)snap->tick;
    gs->stage_time_sec = snap->stage_time_sec;
    gs->level.boss_door_locked  = (snap->world_flags & NET_WFLAG_BOSS_LOCKED) != 0;
    gs->level.boss_defeated     = (snap->world_flags & NET_WFLAG_BOSS_DEFEATED) != 0;
    gs->level.checkpoint_active = (snap->world_flags & NET_WFLAG_CHECKPOINT) != 0;

    player_apply_net_snap(&gs->players[0], &snap->players[0], NULL);
    player_apply_net_snap(&gs->players[1], &snap->players[1], NULL);
    if (snap->tick <= 5u && fabsf(gs->players[1].body.x - gs->cam_pos.x) > 360.0f) {
        snap_camera_to_local_player(gs);
    }
'@
    },
    @{
        Find = @'
    projectile_pool_update(&gs->projectiles, &gs->level, dt);
    enemy_pool_update(&gs->enemies, &gs->level, gs->players, active_players,
                      &gs->projectiles, gs->audio, renderer, gs->shaders,
                      in, gs->cam_pos, online, dt);
'@
        With = @'
    /* Phase 7A: Activate Mid-Stage Checkpoint when either living hunter touches C tile */
    if (!gs->level.checkpoint_active) {
        for (int i = 0; i < active_players; ++i) {
            if (!gs->players[i].dead && gs->players[i].body.touching_checkpoint) {
                float cpx = (float)(gs->players[i].body.checkpoint_tx * gs->level.tile_size);
                float cpy = (float)((gs->players[i].body.checkpoint_ty + 1) * gs->level.tile_size) - 20.0f;
                if (cpy < 16.0f) cpy = 16.0f;
                gs->level.checkpoint_active = true;
                gs->level.checkpoint_pos = (Vector2){ cpx, cpy };
                gs->checkpoint_reached = true;
                gs->checkpoint_level = gs->current_level;
                gs->checkpoint_pos = gs->level.checkpoint_pos;
                vfx_spawn(&gs->projectiles, VFX_SPARKS, cpx + 8.0f, cpy + 10.0f, 1);
                pop_text_spawn(&gs->projectiles, "CHECKPOINT!", cpx + 8.0f, cpy - 10.0f, true);
                audio_play_sfx(gs->audio, SFX_PICKUP);
                audio_play_sfx_pitch(gs->audio, SFX_CHARGE_READY, 1.18f, 0.72f);
                break;
            }
        }
    }

    projectile_pool_update(&gs->projectiles, &gs->level, dt);

    /* Phase 7A: Spawn hidden Energy Packs & sync broken Cracked Blocks to Client */
    for (int i = 0; i < gs->projectiles.broken_tile_count; ++i) {
        int btx = gs->projectiles.broken_tiles[i].tx;
        int bty = gs->projectiles.broken_tiles[i].ty;
        float bx = ((float)btx + 0.5f) * (float)gs->level.tile_size;
        float by = ((float)bty + 0.5f) * (float)gs->level.tile_size;
        enemy_pool_spawn_pickup(&gs->enemies, bx, by);
        audio_play_sfx_pitch(gs->audio, SFX_EXPLOSION_SMALL, 1.12f, 0.82f);
        renderer_add_shake(renderer, 1.8f, 0.08f);
        if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
            net_session_emit_tile_break(gs->net, (uint8_t)btx, (uint8_t)bty);
        }
    }

    enemy_pool_update(&gs->enemies, &gs->level, gs->players, active_players,
                      &gs->projectiles, gs->audio, renderer, gs->shaders,
                      in, gs->cam_pos, online, dt);
'@
    },
    @{
        Find = @'
            if (gs->gameover_selected == 0) {
                if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
                    net_session_host_launch_game(gs->net, gs->current_level);
                }
                game_state_start_campaign(gs, gs->session_mode, gs->current_level);
            } else {
'@
        With = @'
            if (gs->gameover_selected == 0) {
                if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
                    net_session_host_launch_game(gs->net, gs->current_level);
                }
                gs->pause_menu_open = false;
                gs->sim_paused = false;
                setup_current_level(gs, true);
                gs->screen = SCREEN_PLAYING;
            } else {
'@
    }
)

Write-Host ""
Write-Host "Phase 7A applied cleanly. Rebuild in CLion to verify zero warnings!" -ForegroundColor Cyan