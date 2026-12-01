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