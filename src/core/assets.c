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
    "assets/tilesets/base/tilemap_packed.png",
    "assets/tilesets/base/backgrounds_packed.png",
    "assets/ui/prompts/input_prompts_16x.png",
    "assets/sprites/spacerunner/EnergyPack.png"
};

static int detect_bottom_alpha_pad(const Color *pixels, int w, int h) {
    if (!pixels || w <= 0 || h <= 0) return 0;
    int pad = 0;
    for (int y = h - 1; y >= 0; --y) {
        bool row_empty = true;
        for (int x = 0; x < w; ++x) {
            if (pixels[y * w + x].a > 10) {
                row_empty = false;
                break;
            }
        }
        if (row_empty) pad++;
        else break;
    }
    return pad;
}

static void get_expected_cell_size(TextureAssetId id, int *fw, int *fh) {
    switch (id) {
        case TEX_ENEMY_WASP:
        case TEX_ENEMY_SPIDER:
        case TEX_ENEMY_SCARAB:
            *fw = 16; *fh = 16; break;
        case TEX_ENEMY_HORNET:
            *fw = 24; *fh = 24; break;
        case TEX_ENEMY_CENTIPEDE:
        case TEX_ENEMY_ALIEN_IDLE:
        case TEX_ENEMY_ALIEN_RUN:
        case TEX_ENEMY_ALIEN_JUMP:
        case TEX_PLAYER_DEATH:
            *fw = 32; *fh = 32; break;
        case TEX_BOSS_DRILL_FRONT:
            *fw = 32; *fh = 120; break;
        default:
            *fw = 0; *fh = 0; break;
    }
}

static int get_tileset_cell_size(TextureAssetId id) {
    switch (id) {
        case TEX_TILES_STONE:
        case TEX_TILES_ROCK:
        case TEX_TILES_MARBLE:
        case TEX_TILES_INDUSTRIAL:
        case TEX_TILES_BASE:
            return 18;
        case TEX_TILES_RUNNER:
            return 16;
        case TEX_TILES_BG:
            return 24;
        default:
            return 0;
    }
}

/* Scans a spritesheet grid to collect only valid non-empty, non-flash frames */
static void detect_sprite_anim(const Color *pixels, int img_w, int img_h,
                               int fw, int fh, SpriteAnimMeta *out) {
    memset(out, 0, sizeof(*out));
    out->frame_w = (fw > 0) ? fw : img_w;
    out->frame_h = (fh > 0) ? fh : img_h;
    out->frame_count = 1;
    out->col[0] = 0;
    out->row[0] = 0;

    if (!pixels || fw <= 0 || fh <= 0 || img_w < fw || img_h < fh) {
        return;
    }

    int cols = img_w / fw;
    int rows = img_h / fh;
    int best_row = -1;
    int best_count = 0;
    int best_cols[ASSETS_MAX_ANIM_FRAMES];

    for (int r = 0; r < rows; ++r) {
        int found = 0;
        int row_cols[ASSETS_MAX_ANIM_FRAMES];
        float base_luma = -1.0f;
        int base_opaque = 0;

        for (int c = 0; c < cols && found < ASSETS_MAX_ANIM_FRAMES; ++c) {
            int opaque = 0;
            int white_px = 0;
            double luma_sum = 0.0;

            for (int py = 0; py < fh; ++py) {
                int y = r * fh + py;
                for (int px = 0; px < fw; ++px) {
                    Color col = pixels[y * img_w + (c * fw + px)];
                    if (col.a > 16) {
                        opaque++;
                        float l = 0.299f * (float)col.r + 0.587f * (float)col.g + 0.114f * (float)col.b;
                        luma_sum += (double)l;
                        if (col.r > 225 && col.g > 225 && col.b > 225) {
                            white_px++;
                        }
                    }
                }
            }

            if (opaque < 14) continue;

            float avg_luma = (float)(luma_sum / (double)opaque);
            float white_ratio = (float)white_px / (float)opaque;
            if (white_ratio > 0.72f) continue;

            if (base_luma < 0.0f) {
                base_luma = avg_luma;
                base_opaque = opaque;
            } else {
                if (fabsf(avg_luma - base_luma) > 42.0f) continue;
                if (opaque < (base_opaque / 2)) continue;
            }

            row_cols[found++] = c;
        }

        if (found > best_count) {
            best_count = found;
            best_row = r;
            for (int k = 0; k < found; ++k) {
                best_cols[k] = row_cols[k];
            }
            if (r == 0 && found >= 2) break;
        }
    }

    if (best_row >= 0 && best_count > 0) {
        out->frame_count = best_count;
        for (int k = 0; k < best_count; ++k) {
            out->col[k] = best_cols[k];
            out->row[k] = best_row;
        }
    }
}

/* Auto-scans a tileset to pick guaranteed-opaque top/fill/accent/oneway rects */
static void detect_tile_atlas(TextureAssetId id, const Color *pixels,
                              int img_w, int img_h, TileAtlasMeta *out) {
    memset(out, 0, sizeof(*out));
    int cs = get_tileset_cell_size(id);
    if (!pixels || cs <= 0 || img_w < cs || img_h < cs) {
        return;
    }

    out->cell_size = cs;

    /* Preserve verified Kenney blocks/{stone,rock,marble}_packed.png layout */
    if ((id == TEX_TILES_STONE || id == TEX_TILES_ROCK || id == TEX_TILES_MARBLE) &&
        img_w >= 54 && img_h >= 36) {
        out->valid        = true;
        out->top_src      = (Rectangle){ 18.0f,  0.0f, 18.0f, 18.0f };
        out->fill_src     = (Rectangle){ 18.0f, 18.0f, 18.0f, 18.0f };
        out->alt_fill_src = (Rectangle){  0.0f, 18.0f, 18.0f, 18.0f };
        out->accent_src   = (Rectangle){ 36.0f, 18.0f, 18.0f, 18.0f };
        return;
    }

    int cols = img_w / cs;
    int rows = img_h / cs;
    int total_px = cs * cs;

    if (id == TEX_TILES_BG) {
        /* Pick a clean horizon ridge cell (solid bottom half, lighter/varied top) */
        float best_score = -1.0f;
        Rectangle best_r = { 0.0f, 0.0f, (float)cs, (float)cs };
        for (int r = 0; r < rows; ++r) {
            for (int c = 0; c < cols; ++c) {
                int bot_op = 0;
                double top_l = 0.0, bot_l = 0.0;
                int top_n = 0, bot_n = 0;
                for (int py = 0; py < cs; ++py) {
                    for (int px = 0; px < cs; ++px) {
                        Color col = pixels[(r * cs + py) * img_w + (c * cs + px)];
                        float l = 0.299f * (float)col.r + 0.587f * (float)col.g + 0.114f * (float)col.b;
                        if (py < cs / 2) {
                            top_l += (double)l;
                            top_n++;
                        } else {
                            if (col.a > 200) bot_op++;
                            bot_l += (double)l;
                            bot_n++;
                        }
                    }
                }
                float bot_ratio = (float)bot_op / (float)(total_px / 2);
                float contrast = fabsf((float)(top_l / (double)(top_n ? top_n : 1)) -
                                       (float)(bot_l / (double)(bot_n ? bot_n : 1)));
                if (bot_ratio > 0.85f && contrast > 18.0f) {
                    float score = contrast + (r == 1 ? 15.0f : 0.0f);
                    if (score > best_score) {
                        best_score = score;
                        best_r = (Rectangle){ (float)(c * cs), (float)(r * cs), (float)cs, (float)cs };
                    }
                }
            }
        }
        if (best_score > 0.0f) {
            out->valid = true;
            out->has_bg_strip = true;
            out->bg_src = best_r;
        }
        return;
    }

    int solid_count = 0;
    Rectangle best_top    = { 0.0f, 0.0f, (float)cs, (float)cs };
    Rectangle best_fill   = { 0.0f, 0.0f, (float)cs, (float)cs };
    Rectangle best_alt    = { 0.0f, 0.0f, (float)cs, (float)cs };
    Rectangle best_accent = { 0.0f, 0.0f, (float)cs, (float)cs };
    float top_score    = -1.0f;
    float fill_score   = -1.0f;
    float alt_score    = -1.0f;
    float accent_score = -1.0f;
    float oneway_score = -1.0f;

    for (int r = 0; r < rows; ++r) {
        for (int c = 0; c < cols; ++c) {
            int opaque = 0;
            int top_op = 0;
            int bot_op = 0;
            double luma_sum = 0.0;
            double luma_sq = 0.0;
            double top_luma = 0.0;
            int top_luma_n = 0;

            for (int py = 0; py < cs; ++py) {
                for (int px = 0; px < cs; ++px) {
                    Color col = pixels[(r * cs + py) * img_w + (c * cs + px)];
                    if (col.a > 200) {
                        opaque++;
                        float l = 0.299f * (float)col.r + 0.587f * (float)col.g + 0.114f * (float)col.b;
                        luma_sum += (double)l;
                        luma_sq  += (double)(l * l);
                        if (py < 4) {
                            top_luma += (double)l;
                            top_luma_n++;
                        }
                        if (py < cs / 2) top_op++;
                        if (py >= (cs * 3) / 5) bot_op++;
                    }
                }
            }

            float op_ratio = (float)opaque / (float)total_px;
            Rectangle rc = { (float)(c * cs), (float)(r * cs), (float)cs, (float)cs };

            /* Detect thin platform/catwalk tile (opaque top bar, open bottom) */
            float top_half_ratio = (float)top_op / (float)((cs / 2) * cs);
            float bot_tail_ratio = (float)bot_op / (float)((cs - (cs * 3) / 5) * cs);
            if (top_half_ratio >= 0.65f && bot_tail_ratio <= 0.22f) {
                float ow_sc = top_half_ratio * 100.0f - bot_tail_ratio * 80.0f;
                if (ow_sc > oneway_score) {
                    oneway_score = ow_sc;
                    out->has_oneway = true;
                    out->oneway_src = rc;
                }
            }

            if (op_ratio < 0.88f) {
                continue;
            }

            float mean_l = (float)(luma_sum / (double)opaque);
            float var_l  = (float)(luma_sq / (double)opaque) - (mean_l * mean_l);
            if (var_l < 0.0f) var_l = 0.0f;
            float std_l = sqrtf(var_l);
            float top_edge_l = (top_luma_n > 0) ? (float)(top_luma / (double)top_luma_n) : mean_l;

            /* Reject flat single-color blank fills and blown-out white boxes */
            if (std_l < 4.0f || mean_l > 235.0f || mean_l < 18.0f) {
                continue;
            }

            solid_count++;

            /* Top surface: crisp lit top rim with balanced texture detail */
            float s_top = (top_edge_l - mean_l) * 2.2f + std_l * 0.9f + (r < 4 ? 12.0f : 0.0f);
            if (s_top > top_score) {
                top_score = s_top;
                best_top = rc;
            }

            /* Interior fill: medium-dark steady texture without bright top strip */
            float s_fill = 100.0f - fabsf(mean_l - 95.0f) - fabsf(top_edge_l - mean_l) * 1.4f + std_l * 0.5f;
            if (s_fill > fill_score) {
                alt_score = fill_score;
                best_alt = best_fill;
                fill_score = s_fill;
                best_fill = rc;
            } else if (s_fill > alt_score) {
                alt_score = s_fill;
                best_alt = rc;
            }

            /* Accent pillar/trim: highest structural detail / contrast */
            float s_acc = std_l * 2.0f + (mean_l > 90.0f ? 10.0f : 0.0f);
            if (s_acc > accent_score && (rc.x != best_top.x || rc.y != best_top.y)) {
                accent_score = s_acc;
                best_accent = rc;
            }
        }
    }

    if (solid_count > 0) {
        out->valid        = true;
        out->top_src      = best_top;
        out->fill_src     = (fill_score > 0.0f) ? best_fill : best_top;
        out->alt_fill_src = (alt_score > 0.0f)  ? best_alt  : out->fill_src;
        out->accent_src   = (accent_score > 0.0f) ? best_accent : out->top_src;
    }
}

void assets_init(Assets *a) {
    memset(a, 0, sizeof(*a));

    for (int i = 0; i < TEX_COUNT; ++i) {
        a->tex_anim[i].frame_w = 16;
        a->tex_anim[i].frame_h = 16;
        a->tex_anim[i].frame_count = 1;

        if (FileExists(k_texture_paths[i])) {
            Image img = LoadImage(k_texture_paths[i]);
            if (img.data != NULL) {
                Color *pixels = LoadImageColors(img);
                a->tex_bottom_pad[i] = detect_bottom_alpha_pad(pixels, img.width, img.height);

                int fw = 0, fh = 0;
                get_expected_cell_size((TextureAssetId)i, &fw, &fh);
                detect_sprite_anim(pixels, img.width, img.height, fw, fh, &a->tex_anim[i]);
                detect_tile_atlas((TextureAssetId)i, pixels, img.width, img.height, &a->tex_tiles[i]);

                if (pixels) UnloadImageColors(pixels);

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
    if (!a || id < 0 || id >= TEX_COUNT) return false;
    return a->tex_loaded[id];
}

Texture2D assets_get_texture(const Assets *a, TextureAssetId id) {
    return a->textures[id];
}

int assets_get_bottom_pad(const Assets *a, TextureAssetId id) {
    if (!a || id < 0 || id >= TEX_COUNT || !a->tex_loaded[id]) return 0;
    return a->tex_bottom_pad[id];
}

const SpriteAnimMeta *assets_get_anim(const Assets *a, TextureAssetId id) {
    static const SpriteAnimMeta k_fallback = { 16, 16, 1, { 0 }, { 0 } };
    if (!a || id < 0 || id >= TEX_COUNT || !a->tex_loaded[id] || a->tex_anim[id].frame_count <= 0) {
        return &k_fallback;
    }
    return &a->tex_anim[id];
}

const TileAtlasMeta *assets_get_tile_atlas(const Assets *a, TextureAssetId id) {
    static const TileAtlasMeta k_empty = {
        false, false, false, 16,
        { 0.0f, 0.0f, 0.0f, 0.0f },
        { 0.0f, 0.0f, 0.0f, 0.0f },
        { 0.0f, 0.0f, 0.0f, 0.0f },
        { 0.0f, 0.0f, 0.0f, 0.0f },
        { 0.0f, 0.0f, 0.0f, 0.0f },
        { 0.0f, 0.0f, 0.0f, 0.0f }
    };
    if (!a || id < 0 || id >= TEX_COUNT || !a->tex_loaded[id]) {
        return &k_empty;
    }
    return &a->tex_tiles[id];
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

/* Kenney Input Prompts Pixel 16x (544x384 -> 34 cols x 24 rows, 16x16 cells) */
static int prompt_tile_index(PromptGlyph glyph, InputDeviceType dev, int *out_ps_shape) {
    *out_ps_shape = 0;

    if (dev == INPUT_DEVICE_KEYBOARD) {
        switch (glyph) {
            case PROMPT_MOVE:    return 166; /* Arrow key */
            case PROMPT_JUMP:
            case PROMPT_CONFIRM: return 155; /* Z */
            case PROMPT_SHOOT:   return 156; /* X */
            case PROMPT_DASH:    return 157; /* C */
            case PROMPT_SPECIAL: return 158; /* V */
            case PROMPT_PAUSE:
            case PROMPT_CANCEL:
            default:             return 17;  /* Esc */
        }
    }

    if (dev == INPUT_DEVICE_GAMEPAD_PLAYSTATION) {
        switch (glyph) {
            case PROMPT_MOVE:    return 170; /* D-Pad */
            case PROMPT_PAUSE:   return 617; /* Options/Menu */
            case PROMPT_JUMP:
            case PROMPT_CONFIRM: *out_ps_shape = 1; return 0; /* Cross */
            case PROMPT_DASH:
            case PROMPT_CANCEL:  *out_ps_shape = 2; return 0; /* Circle */
            case PROMPT_SHOOT:   *out_ps_shape = 3; return 0; /* Square */
            case PROMPT_SPECIAL:
            default:             *out_ps_shape = 4; return 0; /* Triangle */
        }
    }

    if (dev == INPUT_DEVICE_GAMEPAD_GENERIC) {
        switch (glyph) {
            case PROMPT_MOVE:    return 170;
            case PROMPT_PAUSE:   return 617;
            case PROMPT_JUMP:
            case PROMPT_CONFIRM: return 0;
            case PROMPT_DASH:
            case PROMPT_CANCEL:  return 1;
            case PROMPT_SHOOT:   return 2;
            case PROMPT_SPECIAL:
            default:             return 3;
        }
    }

    /* Xbox Controller */
    switch (glyph) {
        case PROMPT_MOVE:    return 170; /* D-Pad */
        case PROMPT_JUMP:
        case PROMPT_CONFIRM: return 4;   /* A */
        case PROMPT_DASH:
        case PROMPT_CANCEL:  return 5;   /* B */
        case PROMPT_SHOOT:   return 6;   /* X */
        case PROMPT_SPECIAL: return 7;   /* Y */
        case PROMPT_PAUSE:
        default:             return 617; /* Menu / Start */
    }
}

void assets_draw_prompt_glyph(const Assets *a, PromptGlyph glyph, InputDeviceType dev, int x, int y, int size) {
    if (size < 8) size = 12;

    int ps_shape = 0;
    int idx = prompt_tile_index(glyph, dev, &ps_shape);

    if (assets_has_texture(a, TEX_UI_PROMPTS)) {
        Texture2D tex = assets_get_texture(a, TEX_UI_PROMPTS);
        int cols = tex.width / 16;
        if (cols < 1) cols = 34;
        int col = idx % cols;
        int row = idx / cols;
        Rectangle src = { (float)(col * 16), (float)(row * 16), 16.0f, 16.0f };
        Rectangle dst = { (float)x, (float)y, (float)size, (float)size };
        Color tint = (ps_shape > 0) ? (Color){ 175, 188, 210, 255 } : WHITE;
        DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
    } else {
        DrawRectangle(x, y, size, size, (Color){ 36, 52, 74, 255 });
        DrawRectangleLines(x, y, size, size, SKYBLUE);
    }

    /* Composite crisp PlayStation face symbols onto the base button tile */
    if (ps_shape > 0) {
        int cx = x + size / 2;
        int cy = y + size / 2;
        int r = (size >= 12) ? 3 : 2;
        if (ps_shape == 1) {
            /* Cross */
            Color c = (Color){ 88, 175, 255, 255 };
            DrawLine(cx - r, cy - r, cx + r, cy + r, c);
            DrawLine(cx - r, cy + r, cx + r, cy - r, c);
        } else if (ps_shape == 2) {
            /* Circle */
            DrawCircleLines(cx, cy, (float)r, (Color){ 255, 102, 102, 255 });
        } else if (ps_shape == 3) {
            /* Square */
            DrawRectangleLines(cx - r, cy - r, r * 2 + 1, r * 2 + 1, (Color){ 255, 130, 215, 255 });
        } else if (ps_shape == 4) {
            /* Triangle */
            Color c = (Color){ 80, 245, 175, 255 };
            DrawLine(cx, cy - r, cx - r, cy + r, c);
            DrawLine(cx, cy - r, cx + r, cy + r, c);
            DrawLine(cx - r, cy + r, cx + r, cy + r, c);
        }
    }
}

int assets_measure_prompt_item(const Assets *a, const char *label, int icon_size, int font_size) {
    int tw = (label && *label) ? assets_measure_text(a, label, font_size) : 0;
    return icon_size + (tw > 0 ? (3 + tw) : 0);
}

int assets_draw_prompt_item(const Assets *a, PromptGlyph glyph, InputDeviceType dev,
                            const char *label, int x, int y, int icon_size, int font_size, Color text_col) {
    assets_draw_prompt_glyph(a, glyph, dev, x, y, icon_size);
    int w = icon_size;
    if (label && *label) {
        int ty = y + (icon_size - font_size) / 2 + 1;
        assets_draw_text(a, label, x + icon_size + 3, ty, font_size, text_col);
        w += 3 + assets_measure_text(a, label, font_size);
    }
    return w;
}