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
    lvl->width = 60;
    lvl->height = 17;
    lvl->tile_size = LUMPER_TILE_SIZE;
    snprintf(lvl->name, sizeof(lvl->name), "FALLBACK SECTOR 0%d", level_id);

    for (int x = 0; x < lvl->width; ++x) {
        lvl->tiles[15][x] = TILE_SOLID;
        lvl->tiles[16][x] = TILE_SOLID;
    }
    for (int y = 0; y < lvl->height; ++y) {
        lvl->tiles[y][0] = TILE_SOLID;
        lvl->tiles[y][lvl->width - 1] = TILE_SOLID;
    }
    lvl->tiles[13][lvl->width - 3] = TILE_GOAL;
    lvl->tiles[14][lvl->width - 3] = TILE_GOAL;
    lvl->spawn_p1 = (Vector2){ 48.0f, 180.0f };
    lvl->spawn_p2 = (Vector2){ 72.0f, 180.0f };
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

    const cJSON *j_w = cJSON_GetObjectItemCaseSensitive(root, "width");
    const cJSON *j_h = cJSON_GetObjectItemCaseSensitive(root, "height");
    lvl->width  = cJSON_IsNumber(j_w) ? j_w->valueint : 60;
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
        return TILE_SOLID; /* Solid world side walls */
    }
    if (ty < 0) {
        return TILE_EMPTY; /* Open sky above */
    }
    if (ty >= lvl->height) {
        return TILE_EMPTY; /* Bottomless pit detection handled by player bounds */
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

    /* 1. Parallax Sky & Cyber Structures (Screen-space) */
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

    /* 2. Visible Tile Range */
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
                    /* Kenney Blocks 9x9 packed sheets (18x18 tiles): pick clean top/mid block */
                    int sx = solid_up ? 18 : 18;
                    int sy = solid_up ? 18 : 0;
                    if (t == TILE_SOLID_ACCENT) {
                        sx = 36;
                        sy = 18;
                    }
                    Rectangle src = { (float)sx, (float)sy, 18.0f, 18.0f };
                    Rectangle dst = { (float)ix, (float)iy, (float)ts, (float)ts };
                    Color tint = (t == TILE_SOLID_ACCENT) ? accent_col : tile_tint;
                    DrawTexturePro(sheet, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
                } else {
                    Color fill = (t == TILE_SOLID_ACCENT) ? (Color){ 48, 64, 88, 255 } : (Color){ 32, 46, 66, 255 };
                    DrawRectangle(ix, iy, ts, ts, fill);
                    DrawRectangleLines(ix, iy, ts, ts, (Color){ 54, 78, 108, 255 });
                }

                /* High-readability Mega Man X edge highlights (top floor + wall-jump rails) */
                if (!solid_up) {
                    DrawRectangle(ix, iy, ts, 2, accent_col);
                }
                if (!solid_left) {
                    DrawLine(ix, iy, ix, iy + ts - 1, Fade(accent_col, 0.55f));
                }
                if (!solid_right) {
                    DrawLine(ix + ts - 1, iy, ix + ts - 1, iy + ts - 1, Fade(accent_col, 0.55f));
                }
            } else if (t == TILE_ONEWAY) {
                /* Sci-fi drop-through catwalk */
                DrawRectangle(ix, iy, ts, 5, (Color){ 36, 52, 74, 240 });
                DrawRectangle(ix, iy, ts, 2, (Color){ 110, 235, 255, 255 });
                DrawLine(ix + 2, iy + 5, ix + 5, iy + 8, Fade(accent_col, 0.5f));
                DrawLine(ix + ts - 3, iy + 5, ix + ts - 6, iy + 8, Fade(accent_col, 0.5f));
            } else if (t == TILE_HAZARD) {
                /* High-contrast crimson energy spikes */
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
                /* Glowing Stage Exit Teleport Gate */
                float pulse = 0.5f + 0.5f * sinf(time_sec * 5.0f);
                DrawRectangle(ix + 2, iy, ts - 4, ts, Fade((Color){ 60, 255, 190, 255 }, 0.25f + 0.35f * pulse));
                DrawRectangleLines(ix + 1, iy, ts - 2, ts, (Color){ 90, 255, 210, 255 });
                DrawLine(ix + ts / 2, iy, ix + ts / 2, iy + ts, Fade(WHITE, 0.4f + 0.5f * pulse));
            }
        }
    }
}