#include "levels/level.h"

#include <cJSON.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

typedef struct BiomeStyle {
    Color sky_top;
    Color sky_bot;
    Color tile_tint;
    Color accent_tint;
    Color rim_col;
    Color spike_col;
    TextureAssetId main_sheet;
    TextureAssetId accent_sheet;
} BiomeStyle;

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

static BiomeStyle get_biome_style(int biome) {
    BiomeStyle s;
    switch (biome) {
        case 2: /* Industrial Foundry */
            s.sky_top      = (Color){ 18, 10, 12, 255 };
            s.sky_bot      = (Color){ 68, 26, 14, 255 };
            s.tile_tint    = (Color){ 225, 178, 148, 255 };
            s.accent_tint  = (Color){ 255, 152, 72, 255 };
            s.rim_col      = (Color){ 255, 140, 48, 255 };
            s.spike_col    = (Color){ 255, 92, 42, 255 };
            s.main_sheet   = TEX_TILES_INDUSTRIAL;
            s.accent_sheet = TEX_TILES_ROCK;
            break;
        case 3: /* Cryo-Bio Lab */
            s.sky_top      = (Color){ 5, 18, 26, 255 };
            s.sky_bot      = (Color){ 14, 58, 72, 255 };
            s.tile_tint    = (Color){ 165, 228, 242, 255 };
            s.accent_tint  = (Color){ 110, 245, 232, 255 };
            s.rim_col      = (Color){ 72, 245, 225, 255 };
            s.spike_col    = (Color){ 90, 235, 255, 255 };
            s.main_sheet   = TEX_TILES_MARBLE;
            s.accent_sheet = TEX_TILES_RUNNER;
            break;
        case 4: /* Subterranean Bore */
            s.sky_top      = (Color){ 13, 9, 22, 255 };
            s.sky_bot      = (Color){ 42, 22, 54, 255 };
            s.tile_tint    = (Color){ 195, 162, 222, 255 };
            s.accent_tint  = (Color){ 235, 155, 255, 255 };
            s.rim_col      = (Color){ 210, 128, 255, 255 };
            s.spike_col    = (Color){ 255, 76, 145, 255 };
            s.main_sheet   = TEX_TILES_ROCK;
            s.accent_sheet = TEX_TILES_INDUSTRIAL;
            break;
        case 5: /* Lumper Citadel */
            s.sky_top      = (Color){ 16, 5, 14, 255 };
            s.sky_bot      = (Color){ 58, 14, 30, 255 };
            s.tile_tint    = (Color){ 210, 180, 205, 255 };
            s.accent_tint  = (Color){ 255, 108, 132, 255 };
            s.rim_col      = (Color){ 255, 72, 105, 255 };
            s.spike_col    = (Color){ 255, 52, 84, 255 };
            s.main_sheet   = TEX_TILES_RUNNER;
            s.accent_sheet = TEX_TILES_INDUSTRIAL;
            break;
        case 1:
        default: /* Outpost Perimeter */
            s.sky_top      = (Color){ 8, 14, 28, 255 };
            s.sky_bot      = (Color){ 22, 44, 78, 255 };
            s.tile_tint    = (Color){ 178, 210, 238, 255 };
            s.accent_tint  = (Color){ 95, 210, 255, 255 };
            s.rim_col      = (Color){ 56, 195, 255, 255 };
            s.spike_col    = (Color){ 255, 64, 84, 255 };
            s.main_sheet   = TEX_TILES_BASE;
            s.accent_sheet = TEX_TILES_STONE;
            break;
    }
    return s;
}

static void render_biome_backdrop(const Level *lvl, const Assets *assets,
                                  const BiomeStyle *st, Vector2 cam_pos, float time_sec) {
    DrawRectangleGradientV(0, 0, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT, st->sky_top, st->sky_bot);

    /* Subtle horizon strip sampled from assets/tilesets/base/backgrounds_packed.png */
    const TileAtlasMeta *bg_meta = assets_get_tile_atlas(assets, TEX_TILES_BG);
    if (bg_meta->valid && bg_meta->has_bg_strip && (lvl->biome == 1 || lvl->biome == 3 || lvl->biome == 5)) {
        Texture2D bg_tex = assets_get_texture(assets, TEX_TILES_BG);
        int step = 48;
        int off = ((int)(cam_pos.x * 0.12f)) % step;
        if (off < 0) off += step;
        Color ridge_tint = Fade(st->rim_col, (lvl->biome == 1) ? 0.22f : 0.15f);
        for (int x = -off; x < LUMPER_VIRTUAL_WIDTH + step; x += step) {
            Rectangle dst = { (float)x, (float)(LUMPER_VIRTUAL_HEIGHT - 84), (float)step, 48.0f };
            DrawTexturePro(bg_tex, bg_meta->bg_src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, ridge_tint);
        }
    }

    if (lvl->biome == 1) {
        /* Outpost Perimeter: stars, radar towers & blinking beacons */
        for (int i = 0; i < 24; ++i) {
            int sx = ((i * 73 + 19) - (int)(cam_pos.x * 0.05f)) % LUMPER_VIRTUAL_WIDTH;
            if (sx < 0) sx += LUMPER_VIRTUAL_WIDTH;
            int sy = 26 + (i * 29) % 92;
            float tw = 0.35f + 0.65f * fabsf(sinf(time_sec * 2.2f + (float)i));
            DrawPixel(sx, sy, Fade(WHITE, tw * 0.65f));
        }
        int par = ((int)(cam_pos.x * 0.22f)) % 88;
        if (par < 0) par += 88;
        for (int x = -par; x < LUMPER_VIRTUAL_WIDTH + 88; x += 88) {
            int idx = (x + par + (int)(cam_pos.x * 0.22f)) / 88;
            int h = 76 + ((idx * 37) & 47);
            int top = LUMPER_VIRTUAL_HEIGHT - h;
            DrawRectangle(x, top, 26, h, Fade(st->rim_col, 0.09f));
            DrawRectangleLines(x, top, 26, h, Fade(st->rim_col, 0.18f));
            DrawLine(x + 13, top - 16, x + 13, top, Fade(st->rim_col, 0.35f));
            if (((int)(time_sec * 3.0f) + idx) % 2 == 0) {
                DrawCircle(x + 13, top - 16, 1.5f, (Color){ 255, 80, 96, 200 });
            }
        }
    } else if (lvl->biome == 2) {
        /* Industrial Foundry: furnace glow, steel trusses & rising embers */
        DrawRectangleGradientV(0, LUMPER_VIRTUAL_HEIGHT - 96, LUMPER_VIRTUAL_WIDTH, 96,
                               Fade(ORANGE, 0.0f), Fade((Color){ 255, 95, 24, 255 }, 0.32f));
        int par = ((int)(cam_pos.x * 0.24f)) % 72;
        if (par < 0) par += 72;
        for (int x = -par; x < LUMPER_VIRTUAL_WIDTH + 72; x += 72) {
            DrawRectangle(x, 22, 14, LUMPER_VIRTUAL_HEIGHT, Fade((Color){ 20, 8, 6, 255 }, 0.42f));
            for (int y = 26; y < LUMPER_VIRTUAL_HEIGHT; y += 22) {
                DrawLine(x, y, x + 14, y + 14, Fade(st->rim_col, 0.16f));
                DrawLine(x + 14, y, x, y + 14, Fade(st->rim_col, 0.16f));
            }
        }
        for (int i = 0; i < 18; ++i) {
            int ex = ((i * 59 + (int)(sinf(time_sec + (float)i) * 8.0f)) - (int)(cam_pos.x * 0.30f)) % LUMPER_VIRTUAL_WIDTH;
            if (ex < 0) ex += LUMPER_VIRTUAL_WIDTH;
            int ey = LUMPER_VIRTUAL_HEIGHT - (((int)(time_sec * (24.0f + (float)(i % 5) * 6.0f)) + i * 31) % 190);
            DrawRectangle(ex, ey, 2, 2, Fade(GOLD, 0.65f));
        }
    } else if (lvl->biome == 3) {
        /* Cryo-Bio Lab: containment tubes, pulsing fluid levels & frost motes */
        int par = ((int)(cam_pos.x * 0.25f)) % 76;
        if (par < 0) par += 76;
        for (int x = -par; x < LUMPER_VIRTUAL_WIDTH + 76; x += 76) {
            DrawRectangle(x + 12, 30, 22, LUMPER_VIRTUAL_HEIGHT - 50, Fade(st->rim_col, 0.07f));
            DrawRectangleLines(x + 12, 30, 22, LUMPER_VIRTUAL_HEIGHT - 50, Fade(st->rim_col, 0.22f));
            int by = LUMPER_VIRTUAL_HEIGHT - 30 - (((int)(time_sec * 22.0f) + x) % 150);
            DrawCircleLines(x + 23, by, 3.0f, Fade(WHITE, 0.32f));
        }
        for (int i = 0; i < 18; ++i) {
            int fx = ((i * 67 + (int)(time_sec * 10.0f)) - (int)(cam_pos.x * 0.20f)) % LUMPER_VIRTUAL_WIDTH;
            if (fx < 0) fx += LUMPER_VIRTUAL_WIDTH;
            int fy = 26 + ((int)(time_sec * 16.0f) + i * 37) % (LUMPER_VIRTUAL_HEIGHT - 40);
            DrawPixel(fx, fy, Fade((Color){ 195, 250, 255, 255 }, 0.70f));
        }
    } else if (lvl->biome == 4) {
        /* Subterranean Bore: cavern ribs, stalactites & mining floodlamps */
        int par = ((int)(cam_pos.x * 0.22f)) % 64;
        if (par < 0) par += 64;
        for (int x = -par; x < LUMPER_VIRTUAL_WIDTH + 64; x += 64) {
            int sh = 26 + ((x + par) * 17) % 34;
            DrawTriangle((Vector2){ (float)x, 22.0f },
                         (Vector2){ (float)(x + 18), (float)(22 + sh) },
                         (Vector2){ (float)(x + 36), 22.0f },
                         Fade((Color){ 18, 10, 28, 255 }, 0.55f));
            DrawRectangle(x + 28, 22, 6, LUMPER_VIRTUAL_HEIGHT, Fade(st->rim_col, 0.08f));
            DrawCircle(x + 31, 68, 2.0f, Fade(GOLD, 0.55f));
        }
    } else {
        /* Lumper Citadel: fortress spires & crackling reactor conduits */
        int par = ((int)(cam_pos.x * 0.22f)) % 80;
        if (par < 0) par += 80;
        float pulse = 0.45f + 0.55f * fabsf(sinf(time_sec * 4.5f));
        for (int x = -par; x < LUMPER_VIRTUAL_WIDTH + 80; x += 80) {
            DrawRectangle(x + 8, 46, 30, LUMPER_VIRTUAL_HEIGHT - 46, Fade((Color){ 24, 6, 16, 255 }, 0.55f));
            DrawTriangle((Vector2){ (float)(x + 23), 24.0f },
                         (Vector2){ (float)(x + 8), 46.0f },
                         (Vector2){ (float)(x + 38), 46.0f },
                         Fade(st->rim_col, 0.16f));
            DrawLine(x + 23, 30, x + 23, LUMPER_VIRTUAL_HEIGHT, Fade(st->rim_col, 0.20f * pulse));
        }
    }

    /* Mid-ground structural parallax beams */
    int par_mid = ((int)(cam_pos.x * 0.45f)) % 48;
    if (par_mid < 0) par_mid += 48;
    for (int x = -par_mid; x < LUMPER_VIRTUAL_WIDTH + 48; x += 48) {
        DrawLine(x, 22, x, LUMPER_VIRTUAL_HEIGHT, Fade(WHITE, 0.04f));
    }
}

void level_render(const Level *lvl, const Assets *assets, Vector2 cam_pos, float time_sec) {
    BiomeStyle st = get_biome_style(lvl->biome);
    render_biome_backdrop(lvl, assets, &st, cam_pos, time_sec);

    int ts = lvl->tile_size;
    int x0 = (int)floorf(cam_pos.x / (float)ts) - 1;
    int x1 = (int)ceilf((cam_pos.x + (float)LUMPER_VIRTUAL_WIDTH) / (float)ts) + 1;
    int y0 = (int)floorf(cam_pos.y / (float)ts) - 1;
    int y1 = (int)ceilf((cam_pos.y + (float)LUMPER_VIRTUAL_HEIGHT) / (float)ts) + 1;

    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 >= lvl->width)  x1 = lvl->width - 1;
    if (y1 >= lvl->height) y1 = lvl->height - 1;

    TextureAssetId main_id = st.main_sheet;
    const TileAtlasMeta *main_meta = assets_get_tile_atlas(assets, main_id);
    if (!main_meta->valid) {
        main_id = TEX_TILES_STONE;
        main_meta = assets_get_tile_atlas(assets, main_id);
    }
    Texture2D main_tex = main_meta->valid ? assets_get_texture(assets, main_id) : (Texture2D){ 0 };

    TextureAssetId acc_id = st.accent_sheet;
    const TileAtlasMeta *acc_meta = assets_get_tile_atlas(assets, acc_id);
    if (!acc_meta->valid) {
        acc_id = main_id;
        acc_meta = main_meta;
    }
    Texture2D acc_tex = acc_meta->valid ? assets_get_texture(assets, acc_id) : (Texture2D){ 0 };

    for (int ty = y0; ty <= y1; ++ty) {
        for (int tx = x0; tx <= x1; ++tx) {
            TileType t = (TileType)lvl->tiles[ty][tx];
            if (t == TILE_EMPTY) continue;

            float wx = (float)(tx * ts) - cam_pos.x;
            float wy = (float)(ty * ts) - cam_pos.y;
            int ix = (int)floorf(wx);
            int iy = (int)floorf(wy);
            Rectangle dst = { (float)ix, (float)iy, (float)ts, (float)ts };

            if (t == TILE_SOLID || t == TILE_SOLID_ACCENT) {
                bool solid_up    = level_is_solid(lvl, tx, ty - 1);
                bool solid_down  = level_is_solid(lvl, tx, ty + 1);
                bool solid_left  = level_is_solid(lvl, tx - 1, ty);
                bool solid_right = level_is_solid(lvl, tx + 1, ty);

                if (t == TILE_SOLID_ACCENT && acc_meta->valid) {
                    Rectangle src = (!solid_up) ? acc_meta->top_src : acc_meta->accent_src;
                    DrawTexturePro(acc_tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, st.accent_tint);
                } else if (main_meta->valid) {
                    Rectangle src;
                    if (!solid_up) {
                        src = main_meta->top_src;
                    } else if (((tx * 7 + ty * 13) & 3) == 0) {
                        src = main_meta->alt_fill_src;
                    } else {
                        src = main_meta->fill_src;
                    }
                    DrawTexturePro(main_tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, st.tile_tint);
                } else {
                    Color fill = (t == TILE_SOLID_ACCENT) ? (Color){ 48, 64, 88, 255 } : (Color){ 32, 46, 66, 255 };
                    DrawRectangle(ix, iy, ts, ts, fill);
                    DrawRectangleLines(ix, iy, ts, ts, (Color){ 54, 78, 108, 255 });
                }

                if (!solid_up)    DrawRectangle(ix, iy, ts, 2, st.rim_col);
                if (!solid_left)  DrawLine(ix, iy, ix, iy + ts - 1, Fade(st.rim_col, 0.55f));
                if (!solid_right) DrawLine(ix + ts - 1, iy, ix + ts - 1, iy + ts - 1, Fade(st.rim_col, 0.55f));
                if (!solid_down)  DrawLine(ix, iy + ts - 1, ix + ts - 1, iy + ts - 1, Fade(BLACK, 0.45f));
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
                if (main_meta->valid) {
                    DrawTexturePro(main_tex, main_meta->top_src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f,
                                   (Color){ 135, 232, 255, 255 });
                }
                DrawRectangle(ix, iy, ts, ts, Fade((Color){ 110, 220, 255, 255 }, 0.48f));
                DrawRectangle(ix, iy, ts, 3, (Color){ 220, 252, 255, 255 });
                DrawLine(ix + 2, iy + 11, ix + 8, iy + 5, Fade(WHITE, 0.78f));
                DrawLine(ix + 8, iy + 13, ix + 14, iy + 7, Fade(WHITE, 0.60f));
                DrawRectangleLines(ix, iy, ts, ts, (Color){ 165, 245, 255, 255 });
            } else if (t == TILE_CRACKED) {
                float pulse = 0.55f + 0.45f * sinf(time_sec * 6.0f + (float)tx);
                if (acc_meta->valid) {
                    DrawTexturePro(acc_tex, acc_meta->accent_src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f,
                                   (Color){ 165, 132, 110, 255 });
                } else {
                    DrawRectangle(ix, iy, ts, ts, (Color){ 54, 44, 48, 255 });
                }
                DrawRectangleLines(ix, iy, ts, ts, (Color){ 210, 165, 95, 255 });
                Color crack = Fade((Color){ 255, 210, 72, 255 }, pulse);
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
                if (main_meta->valid && main_meta->has_oneway) {
                    DrawTexturePro(main_tex, main_meta->oneway_src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, st.tile_tint);
                    DrawRectangle(ix, iy, ts, 2, st.rim_col);
                } else {
                    DrawRectangle(ix, iy, ts, 5, (Color){ 36, 52, 74, 240 });
                    DrawRectangle(ix, iy, ts, 2, st.rim_col);
                    DrawLine(ix + 2, iy + 5, ix + 5, iy + 8, Fade(st.rim_col, 0.5f));
                    DrawLine(ix + ts - 3, iy + 5, ix + ts - 6, iy + 8, Fade(st.rim_col, 0.5f));
                }
            } else if (t == TILE_HAZARD) {
                float glow = 0.65f + 0.35f * sinf(time_sec * 8.0f + (float)tx);
                Color tip = Fade(GOLD, glow);
                for (int s = 0; s < 2; ++s) {
                    float bx = (float)(ix + s * 8);
                    Vector2 p1 = { bx + 4.0f, (float)(iy + 2) };
                    Vector2 p2 = { bx,        (float)(iy + ts) };
                    Vector2 p3 = { bx + 8.0f, (float)(iy + ts) };
                    DrawTriangle(p1, p2, p3, st.spike_col);
                    DrawPixel((int)(bx + 4.0f), iy + 2, tip);
                }
                DrawRectangle(ix, iy + ts - 2, ts, 2, (Color){ 90, 18, 32, 255 });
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