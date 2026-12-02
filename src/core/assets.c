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

            /* Reject empty / transparent cells and tiny debris cells */
            if (opaque < 14) {
                continue;
            }

            /* Reject pure-white baked hit-flash silhouette cells */
            float avg_luma = (float)(luma_sum / (double)opaque);
            float white_ratio = (float)white_px / (float)opaque;
            if (white_ratio > 0.72f) {
                continue;
            }

            /* Reject sudden brightness/size outlier frames in the same row */
            if (base_luma < 0.0f) {
                base_luma = avg_luma;
                base_opaque = opaque;
            } else {
                if (fabsf(avg_luma - base_luma) > 42.0f) {
                    continue;
                }
                if (opaque < (base_opaque / 2)) {
                    continue;
                }
            }

            row_cols[found++] = c;
        }

        if (found > best_count) {
            best_count = found;
            best_row = r;
            for (int k = 0; k < found; ++k) {
                best_cols[k] = row_cols[k];
            }
            /* Prefer the top animation row if it already has a clean >= 2 frame cycle */
            if (r == 0 && found >= 2) {
                break;
            }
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