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
    [System.IO.File]::WriteAllText($full, $Content, $utf8NoBom)
    Write-Host "  [OK] $RelPath" -ForegroundColor Cyan
}

Write-Host "Applying Lumper Phase 5.1 (Sprite Auto-Scan Fix, Safe Spike Death & Player Death Animation)..." -ForegroundColor Yellow

# ------------------------------------------------------------------------------
# 1. src/render/renderer.h & src/render/renderer.c (clamped shake + reset API)
# ------------------------------------------------------------------------------
Write-ProjectFile "src/render/renderer.h" @'
#ifndef LUMPER_RENDERER_H
#define LUMPER_RENDERER_H

#include <raylib.h>
#include <stdbool.h>

typedef struct Renderer {
    RenderTexture2D canvas;
    int virtual_width;
    int virtual_height;
    bool integer_scaling;
    Rectangle dest_rect;
    float scale;

    /* Camera / impact screen shake */
    float shake_timer;
    float shake_duration;
    float shake_intensity;
} Renderer;

bool renderer_init(Renderer *r, int virtual_w, int virtual_h);
void renderer_shutdown(Renderer *r);
void renderer_update(Renderer *r, float dt);

void renderer_add_shake(Renderer *r, float intensity_px, float duration_sec);
void renderer_reset_shake(Renderer *r);
void renderer_toggle_integer_scaling(Renderer *r);

void renderer_begin_canvas(Renderer *r, Color clear_color);
void renderer_end_canvas(Renderer *r);
void renderer_present(const Renderer *r, const Shader *post_shader);

Vector2 renderer_screen_to_virtual(const Renderer *r, Vector2 screen_pos);

#endif /* LUMPER_RENDERER_H */
'@

Write-ProjectFile "src/render/renderer.c" @'
#include "render/renderer.h"

#include <math.h>
#include <stddef.h>

static void renderer_recompute_viewport(Renderer *r) {
    float sw = (float)GetScreenWidth();
    float sh = (float)GetScreenHeight();
    float vw = (float)r->virtual_width;
    float vh = (float)r->virtual_height;

    if (sw <= 0.0f || sh <= 0.0f) {
        return;
    }

    float scale_x = sw / vw;
    float scale_y = sh / vh;
    float scale = (scale_x < scale_y) ? scale_x : scale_y;

    if (r->integer_scaling && scale >= 1.0f) {
        scale = floorf(scale);
    }

    float draw_w = vw * scale;
    float draw_h = vh * scale;

    r->scale = scale;
    r->dest_rect = (Rectangle){
        floorf((sw - draw_w) * 0.5f),
        floorf((sh - draw_h) * 0.5f),
        draw_w,
        draw_h
    };
}

bool renderer_init(Renderer *r, int virtual_w, int virtual_h) {
    r->virtual_width = virtual_w;
    r->virtual_height = virtual_h;
    r->integer_scaling = false;
    r->scale = 1.0f;
    r->shake_timer = 0.0f;
    r->shake_duration = 0.0f;
    r->shake_intensity = 0.0f;

    r->canvas = LoadRenderTexture(virtual_w, virtual_h);
    if (r->canvas.id == 0) {
        return false;
    }

    SetTextureFilter(r->canvas.texture, TEXTURE_FILTER_POINT);
    SetTextureWrap(r->canvas.texture, TEXTURE_WRAP_CLAMP);
    renderer_recompute_viewport(r);
    return true;
}

void renderer_shutdown(Renderer *r) {
    if (r->canvas.id != 0) {
        UnloadRenderTexture(r->canvas);
        r->canvas.id = 0;
    }
}

void renderer_update(Renderer *r, float dt) {
    renderer_recompute_viewport(r);

    if (r->shake_timer > 0.0f) {
        r->shake_timer -= dt;
        if (r->shake_timer <= 0.0f) {
            r->shake_timer = 0.0f;
            r->shake_duration = 0.0f;
            r->shake_intensity = 0.0f;
        }
    }
}

void renderer_add_shake(Renderer *r, float intensity_px, float duration_sec) {
    if (!r) return;
    /* Cap maximum shake so high-DPI / ultrawide monitors never violently thrash */
    if (intensity_px > 4.5f) intensity_px = 4.5f;
    if (duration_sec > 0.35f) duration_sec = 0.35f;

    if (intensity_px > r->shake_intensity) {
        r->shake_intensity = intensity_px;
    }
    if (duration_sec > r->shake_timer) {
        r->shake_timer = duration_sec;
        r->shake_duration = duration_sec;
    }
}

void renderer_reset_shake(Renderer *r) {
    if (!r) return;
    r->shake_timer = 0.0f;
    r->shake_duration = 0.0f;
    r->shake_intensity = 0.0f;
}

void renderer_toggle_integer_scaling(Renderer *r) {
    r->integer_scaling = !r->integer_scaling;
    renderer_recompute_viewport(r);
}

void renderer_begin_canvas(Renderer *r, Color clear_color) {
    BeginTextureMode(r->canvas);
    ClearBackground(clear_color);
}

void renderer_end_canvas(Renderer *r) {
    (void)r;
    EndTextureMode();
}

void renderer_present(const Renderer *r, const Shader *post_shader) {
    Rectangle src = {
        0.0f,
        0.0f,
        (float)r->canvas.texture.width,
        -(float)r->canvas.texture.height
    };

    Rectangle dst = r->dest_rect;
    if (r->shake_timer > 0.0f && r->shake_duration > 0.0f) {
        float decay = r->shake_timer / r->shake_duration;
        float mag = r->shake_intensity * decay * (r->scale < 3.0f ? r->scale : 3.0f);
        int range = (int)ceilf(mag);
        if (range > 12) range = 12;
        if (range > 0) {
            dst.x += (float)GetRandomValue(-range, range);
            dst.y += (float)GetRandomValue(-range, range);
        }
    }

    BeginDrawing();
    ClearBackground(BLACK);

    if (post_shader != NULL && post_shader->id > 0) {
        BeginShaderMode(*post_shader);
        DrawTexturePro(r->canvas.texture, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, WHITE);
        EndShaderMode();
    } else {
        DrawTexturePro(r->canvas.texture, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, WHITE);
    }

    EndDrawing();
}

Vector2 renderer_screen_to_virtual(const Renderer *r, Vector2 screen_pos) {
    if (r->scale <= 0.0f) {
        return (Vector2){ 0.0f, 0.0f };
    }
    return (Vector2){
        (screen_pos.x - r->dest_rect.x) / r->scale,
        (screen_pos.y - r->dest_rect.y) / r->scale
    };
}
'@

# ------------------------------------------------------------------------------
# 2. src/core/assets.h & src/core/assets.c (auto-scans valid non-empty/non-flash frames)
# ------------------------------------------------------------------------------
Write-ProjectFile "src/core/assets.h" @'
#ifndef LUMPER_ASSETS_H
#define LUMPER_ASSETS_H

#include <raylib.h>
#include <stdbool.h>

#define ASSETS_MAX_ANIM_FRAMES 12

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

typedef struct SpriteAnimMeta {
    int frame_w;
    int frame_h;
    int frame_count;
    int col[ASSETS_MAX_ANIM_FRAMES];
    int row[ASSETS_MAX_ANIM_FRAMES];
} SpriteAnimMeta;

typedef struct Assets {
    Texture2D textures[TEX_COUNT];
    bool tex_loaded[TEX_COUNT];
    int tex_bottom_pad[TEX_COUNT];
    SpriteAnimMeta tex_anim[TEX_COUNT];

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
const SpriteAnimMeta *assets_get_anim(const Assets *a, TextureAssetId id);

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
'@

# ------------------------------------------------------------------------------
# 3. src/entities/player.h & src/entities/player.c (Player Death Animation + Safe Spikes)
# ------------------------------------------------------------------------------
Write-ProjectFile "src/entities/player.h" @'
#ifndef LUMPER_PLAYER_H
#define LUMPER_PLAYER_H

#include "audio/audio.h"
#include "core/assets.h"
#include "entities/projectile.h"
#include "input/input.h"
#include "levels/level.h"
#include "physics/physics.h"
#include "render/renderer.h"

#include <raylib.h>
#include <stdbool.h>
#include <stdint.h>

#define PLAYER_MAX_AFTERIMAGES 6
#define PLAYER_MAX_DUST        12
#define PLAYER_DEATH_ORBS      16
#define PLAYER_DEATH_DURATION  1.15f

#define PLAYER_CHARGE_T1_SEC   0.45f
#define PLAYER_CHARGE_T2_SEC   1.10f

typedef enum PlayerAnimState {
    PANIM_IDLE = 0,
    PANIM_RUN,
    PANIM_JUMP,
    PANIM_FALL,
    PANIM_WALL_SLIDE,
    PANIM_DASH,
    PANIM_HURT,
    PANIM_DEATH
} PlayerAnimState;

typedef struct DashGhost {
    bool active;
    float x;
    float y;
    int facing;
    float life;
    float max_life;
} DashGhost;

typedef struct DustBurst {
    bool active;
    float x;
    float y;
    float vx;
    float vy;
    float timer;
    float duration;
    int facing;
} DustBurst;

typedef struct DeathOrb {
    bool active;
    float x;
    float y;
    float vx;
    float vy;
    float radius;
} DeathOrb;

typedef struct Player {
    int slot; /* 0 = P1 Cyan, 1 = P2 Crimson */
    PhysicsBody body;
    Color tint;

    int hp;
    int max_hp;
    int facing;

    /* Mega Man X Movement Timers */
    float coyote_timer;
    float jump_buffer_timer;
    float wall_coyote_timer;
    int last_wall_dir;
    float wall_jump_lock_timer;
    bool wall_sliding;
    int wall_slide_dir;

    /* Dash & Air-Dash */
    bool is_dashing;
    bool is_air_dashing;
    bool air_dash_available;
    bool dash_jumping;
    float dash_timer;
    float dash_cooldown_timer;
    int dash_dir;
    float drop_oneway_timer;

    /* Buster & 2-Tier Charge Shot */
    float fire_cooldown;
    float charge_time;
    int charge_tier;
    float shoot_flash_timer;

    /* Damage, Death Animation & Respawn */
    float invuln_timer;
    float hurt_lock_timer;
    Vector2 safe_pos;
    bool reached_goal;
    bool dead;
    bool death_fx_started;
    float death_timer;
    DeathOrb death_orbs[PLAYER_DEATH_ORBS];

    /* Animation & VFX */
    PlayerAnimState anim;
    float anim_timer;
    float ghost_spawn_timer;
    float wall_dust_timer;
    DashGhost ghosts[PLAYER_MAX_AFTERIMAGES];
    DustBurst dust[PLAYER_MAX_DUST];
} Player;

void player_init(Player *p, int slot, Vector2 spawn_pos);
void player_kill(Player *p, ProjectilePool *proj, const AudioSystem *audio,
                 Renderer *renderer, const InputState *in);
bool player_death_anim_done(const Player *p);

void player_apply_damage(Player *p,
                         int dmg,
                         float knock_dir,
                         const AudioSystem *audio,
                         Renderer *renderer,
                         const InputState *in);
void player_update(Player *p,
                   const InputState *in,
                   const Level *lvl,
                   ProjectilePool *proj,
                   const AudioSystem *audio,
                   Renderer *renderer,
                   bool accept_input,
                   float dt);
void player_render(const Player *p, const Assets *assets, Vector2 cam_pos);

#endif /* LUMPER_PLAYER_H */
'@

Write-ProjectFile "src/entities/player.c" @'
#include "entities/player.h"

#include <math.h>
#include <string.h>

/* Mega Man X Movement Tuning */
#define P_HITBOX_W           12.0f
#define P_HITBOX_H           20.0f
#define P_GRAVITY            880.0f
#define P_MAX_FALL           350.0f
#define P_RUN_SPEED          134.0f
#define P_DASH_JUMP_SPEED    222.0f
#define P_GROUND_ACCEL       1650.0f
#define P_GROUND_DECEL       1850.0f
#define P_AIR_ACCEL          1550.0f
#define P_AIR_DECEL          420.0f

#define P_JUMP_VEL           -325.0f
#define P_JUMP_CUT_MULT      0.45f
#define P_COYOTE_SEC         0.09f
#define P_JUMP_BUFFER_SEC    0.10f

#define P_WALL_SLIDE_SPEED   50.0f
#define P_WALL_COYOTE_SEC    0.10f
#define P_WALL_JUMP_VX       148.0f
#define P_WALL_DASH_JUMP_VX  242.0f
#define P_WALL_JUMP_VY       -318.0f
#define P_WALL_JUMP_LOCK     0.075f

#define P_DASH_SPEED         278.0f
#define P_DASH_DURATION      0.22f
#define P_AIR_DASH_DURATION  0.16f
#define P_DASH_COOLDOWN      0.13f

#define P_PELLET_SPEED       395.0f
#define P_CHARGE1_SPEED      365.0f
#define P_CHARGE2_SPEED      340.0f
#define P_FIRE_COOLDOWN      0.11f

static float approach(float val, float target, float delta) {
    if (val < target) {
        val += delta;
        return (val > target) ? target : val;
    }
    if (val > target) {
        val -= delta;
        return (val < target) ? target : val;
    }
    return target;
}

static void spawn_dust(Player *p, float x, float y, float vx, float vy, int facing) {
    for (int i = 0; i < PLAYER_MAX_DUST; ++i) {
        if (!p->dust[i].active) {
            p->dust[i].active = true;
            p->dust[i].x = x;
            p->dust[i].y = y;
            p->dust[i].vx = vx;
            p->dust[i].vy = vy;
            p->dust[i].timer = 0.0f;
            p->dust[i].duration = 0.24f;
            p->dust[i].facing = facing;
            return;
        }
    }
}

static void spawn_ghost(Player *p) {
    for (int i = 0; i < PLAYER_MAX_AFTERIMAGES; ++i) {
        if (!p->ghosts[i].active) {
            p->ghosts[i].active = true;
            p->ghosts[i].x = p->body.x;
            p->ghosts[i].y = p->body.y;
            p->ghosts[i].facing = p->facing;
            p->ghosts[i].life = 0.16f;
            p->ghosts[i].max_life = 0.16f;
            return;
        }
    }
}

static void spawn_death_orbs(Player *p) {
    float cx = p->body.x + p->body.w * 0.5f;
    float cy = p->body.y + p->body.h * 0.5f;

    /* Classic Mega Man X dual-ring 16-orb radial plasma burst */
    for (int i = 0; i < PLAYER_DEATH_ORBS; ++i) {
        bool outer = (i < 8);
        int idx = i % 8;
        float angle = ((float)idx / 8.0f) * 6.2831853f + (outer ? 0.0f : 0.392699f);
        float speed = outer ? 115.0f : 62.0f;

        p->death_orbs[i].active = true;
        p->death_orbs[i].x = cx;
        p->death_orbs[i].y = cy;
        p->death_orbs[i].vx = cosf(angle) * speed;
        p->death_orbs[i].vy = sinf(angle) * speed;
        p->death_orbs[i].radius = outer ? 4.2f : 3.2f;
    }
}

void player_kill(Player *p, ProjectilePool *proj, const AudioSystem *audio,
                 Renderer *renderer, const InputState *in) {
    if (!p || p->death_fx_started) return;

    p->hp = 0;
    p->dead = true;
    p->death_fx_started = true;
    p->death_timer = 0.0f;
    p->anim = PANIM_DEATH;
    p->invuln_timer = 0.0f;
    p->hurt_lock_timer = 0.0f;
    p->is_dashing = false;
    p->is_air_dashing = false;
    p->wall_sliding = false;
    p->charge_time = 0.0f;
    p->charge_tier = 0;
    p->body.vx = 0.0f;
    p->body.vy = 0.0f;

    spawn_death_orbs(p);

    if (proj) {
        vfx_spawn(proj, VFX_EXPLOSION_BIG, p->body.x + p->body.w * 0.5f, p->body.y + p->body.h * 0.5f, p->facing);
    }

    /* Reset any stacked shake first, then apply one clean controlled impact jolt */
    renderer_reset_shake(renderer);
    renderer_add_shake(renderer, 2.2f, 0.16f);
    audio_play_sfx(audio, SFX_EXPLOSION_BIG);
    if (in) {
        input_trigger_rumble(in, 0.65f, 0.65f, 0.18f);
    }
}

bool player_death_anim_done(const Player *p) {
    return (p != NULL && p->dead && p->death_fx_started && p->death_timer >= PLAYER_DEATH_DURATION);
}

static void fire_buster_shot(Player *p,
                             ProjectilePool *proj,
                             ProjectileKind kind,
                             const AudioSystem *audio,
                             Renderer *renderer,
                             const InputState *in) {
    if (!proj) return;

    int aim_dir = p->wall_sliding ? (-p->wall_slide_dir) : p->facing;
    float muzzle_x = (aim_dir > 0) ? (p->body.x + p->body.w + 4.0f) : (p->body.x - 4.0f);
    float muzzle_y = p->body.y + 9.0f;

    float speed = P_PELLET_SPEED;
    if (kind == PROJ_PLAYER_CHARGE1) speed = P_CHARGE1_SPEED;
    else if (kind == PROJ_PLAYER_CHARGE2) speed = P_CHARGE2_SPEED;

    if (projectile_spawn(proj, kind, p->slot, muzzle_x, muzzle_y, (float)aim_dir * speed, 0.0f)) {
        vfx_spawn(proj, VFX_MUZZLE, muzzle_x, muzzle_y, aim_dir);
        p->fire_cooldown = P_FIRE_COOLDOWN;
        p->shoot_flash_timer = 0.12f;

        if (kind == PROJ_PLAYER_CHARGE2) {
            audio_play_sfx_pitch(audio, SFX_CHARGE_SHOT, 0.92f, 0.92f);
            renderer_add_shake(renderer, 2.6f, 0.11f);
            if (in) input_trigger_rumble(in, 0.55f, 0.70f, 0.11f);
        } else if (kind == PROJ_PLAYER_CHARGE1) {
            audio_play_sfx_pitch(audio, SFX_CHARGE_SHOT, 1.18f, 0.78f);
            renderer_add_shake(renderer, 1.4f, 0.07f);
            if (in) input_trigger_rumble(in, 0.25f, 0.42f, 0.06f);
        } else {
            audio_play_sfx_pitch(audio, SFX_BUSTER_SHOT, 1.0f + (float)GetRandomValue(-4, 4) * 0.015f, 0.65f);
            if (in) input_trigger_rumble(in, 0.08f, 0.18f, 0.03f);
        }
    }
}

void player_apply_damage(Player *p,
                         int dmg,
                         float knock_dir,
                         const AudioSystem *audio,
                         Renderer *renderer,
                         const InputState *in) {
    if (p->invuln_timer > 0.0f || p->dead) {
        return;
    }

    p->hp -= dmg;
    if (p->hp <= 0) {
        p->hp = 0;
        p->dead = true;
        p->body.vx = 0.0f;
        p->body.vy = 0.0f;
        return; /* player_kill() launches the death animation & controlled VFX */
    }

    p->invuln_timer = 1.15f;
    p->hurt_lock_timer = 0.20f;
    p->is_dashing = false;
    p->is_air_dashing = false;
    p->wall_sliding = false;
    p->body.vx = knock_dir * 110.0f;
    p->body.vy = -205.0f;

    audio_play_sfx(audio, SFX_PLAYER_HURT);
    renderer_add_shake(renderer, 2.0f, 0.10f);
    if (in) {
        input_trigger_rumble(in, 0.45f, 0.55f, 0.11f);
    }
}

void player_init(Player *p, int slot, Vector2 spawn_pos) {
    memset(p, 0, sizeof(*p));
    p->slot = slot;
    p->body.x = spawn_pos.x;
    p->body.y = spawn_pos.y;
    p->body.w = P_HITBOX_W;
    p->body.h = P_HITBOX_H;

    p->tint = (slot == 0) ? (Color){ 95, 225, 255, 255 } : (Color){ 255, 115, 130, 255 };
    p->hp = 28;
    p->max_hp = 28;
    p->facing = 1;
    p->air_dash_available = true;
    p->safe_pos = spawn_pos;
}

void player_update(Player *p,
                   const InputState *in,
                   const Level *lvl,
                   ProjectilePool *proj,
                   const AudioSystem *audio,
                   Renderer *renderer,
                   bool accept_input,
                   float dt) {
    for (int i = 0; i < PLAYER_MAX_AFTERIMAGES; ++i) {
        if (p->ghosts[i].active) {
            p->ghosts[i].life -= dt;
            if (p->ghosts[i].life <= 0.0f) p->ghosts[i].active = false;
        }
    }
    for (int i = 0; i < PLAYER_MAX_DUST; ++i) {
        if (p->dust[i].active) {
            p->dust[i].x += p->dust[i].vx * dt;
            p->dust[i].y += p->dust[i].vy * dt;
            p->dust[i].timer += dt;
            if (p->dust[i].timer >= p->dust[i].duration) p->dust[i].active = false;
        }
    }

    /* Player Death Animation Sequence (physics halted cleanly so hazards never loop) */
    if (p->dead) {
        if (!p->death_fx_started) {
            player_kill(p, proj, audio, renderer, in);
        }
        p->death_timer += dt;
        p->anim_timer += dt;
        p->anim = PANIM_DEATH;

        /* Start radial plasma orbs right as the death sprite finishes disintegrating */
        if (p->death_timer >= 0.22f) {
            for (int i = 0; i < PLAYER_DEATH_ORBS; ++i) {
                if (p->death_orbs[i].active) {
                    p->death_orbs[i].x += p->death_orbs[i].vx * dt;
                    p->death_orbs[i].y += p->death_orbs[i].vy * dt;
                }
            }
        }
        return;
    }

    if (p->coyote_timer > 0.0f)         p->coyote_timer -= dt;
    if (p->jump_buffer_timer > 0.0f)    p->jump_buffer_timer -= dt;
    if (p->wall_coyote_timer > 0.0f)    p->wall_coyote_timer -= dt;
    if (p->wall_jump_lock_timer > 0.0f) p->wall_jump_lock_timer -= dt;
    if (p->dash_cooldown_timer > 0.0f)  p->dash_cooldown_timer -= dt;
    if (p->drop_oneway_timer > 0.0f)    p->drop_oneway_timer -= dt;
    if (p->invuln_timer > 0.0f)         p->invuln_timer -= dt;
    if (p->hurt_lock_timer > 0.0f)      p->hurt_lock_timer -= dt;
    if (p->fire_cooldown > 0.0f)        p->fire_cooldown -= dt;
    if (p->shoot_flash_timer > 0.0f)    p->shoot_flash_timer -= dt;

    bool prev_on_ground = p->body.on_ground;

    float move_x = 0.0f;
    bool hold_down = false;
    bool jump_pressed = false;
    bool jump_released = false;
    bool dash_pressed = false;
    bool dash_held = false;
    bool shoot_pressed = false;
    bool shoot_held = false;
    bool shoot_released = false;

    if (accept_input && in != NULL && p->hurt_lock_timer <= 0.0f) {
        if (input_is_down(in, INPUT_LEFT))  move_x -= 1.0f;
        if (input_is_down(in, INPUT_RIGHT)) move_x += 1.0f;
        hold_down      = input_is_down(in, INPUT_DOWN);
        jump_pressed   = input_is_pressed(in, INPUT_JUMP);
        jump_released  = input_is_released(in, INPUT_JUMP);
        dash_pressed   = input_is_pressed(in, INPUT_DASH);
        dash_held      = input_is_down(in, INPUT_DASH);
        shoot_pressed  = input_is_pressed(in, INPUT_SHOOT);
        shoot_held     = input_is_down(in, INPUT_SHOOT);
        shoot_released = input_is_released(in, INPUT_SHOOT);
    }

    if (jump_pressed) {
        p->jump_buffer_timer = P_JUMP_BUFFER_SEC;
    }

    if (hold_down && jump_pressed && p->body.on_ground && p->body.on_oneway) {
        p->drop_oneway_timer = 0.18f;
        p->jump_buffer_timer = 0.0f;
        p->body.y += 2.0f;
        p->body.vy = 45.0f;
        p->body.on_ground = false;
        p->coyote_timer = 0.0f;
    }

    if (move_x != 0.0f && !p->is_dashing && p->wall_jump_lock_timer <= 0.0f) {
        p->facing = (move_x > 0.0f) ? 1 : -1;
    }

    /* --- Buster Tap-Fire & 2-Tier Hold-to-Charge --- */
    if (accept_input && in != NULL && proj != NULL && p->hurt_lock_timer <= 0.0f) {
        if (shoot_pressed && p->fire_cooldown <= 0.0f &&
            projectile_count_by_owner(proj, p->slot, true) < 3) {
            fire_buster_shot(p, proj, PROJ_PLAYER_PELLET, audio, renderer, in);
        }

        if (shoot_held) {
            int prev_tier = p->charge_tier;
            p->charge_time += dt;
            if (p->charge_time >= PLAYER_CHARGE_T2_SEC) {
                p->charge_tier = 2;
            } else if (p->charge_time >= PLAYER_CHARGE_T1_SEC) {
                p->charge_tier = 1;
            } else {
                p->charge_tier = 0;
            }

            if (prev_tier < 2 && p->charge_tier == 2) {
                audio_play_sfx_pitch(audio, SFX_CHARGE_READY, 1.05f, 0.72f);
                input_trigger_rumble(in, 0.20f, 0.35f, 0.06f);
            } else if (prev_tier < 1 && p->charge_tier == 1) {
                audio_play_sfx_pitch(audio, SFX_CHARGE_READY, 0.82f, 0.40f);
            }
        } else if (shoot_released) {
            if (p->charge_tier == 2) {
                fire_buster_shot(p, proj, PROJ_PLAYER_CHARGE2, audio, renderer, in);
            } else if (p->charge_tier == 1) {
                fire_buster_shot(p, proj, PROJ_PLAYER_CHARGE1, audio, renderer, in);
            }
            p->charge_time = 0.0f;
            p->charge_tier = 0;
        }
    } else if (!accept_input && p->charge_tier > 0) {
        if (p->charge_time > PLAYER_CHARGE_T2_SEC) p->charge_time = PLAYER_CHARGE_T2_SEC;
    }

    /* --- Ground & Air Dash Initiation --- */
    if (dash_pressed && !p->is_dashing && p->dash_cooldown_timer <= 0.0f) {
        bool can_ground_dash = p->body.on_ground;
        bool can_air_dash = (!p->body.on_ground && p->air_dash_available);

        if (can_ground_dash || can_air_dash) {
            p->is_dashing = true;
            p->is_air_dashing = !can_ground_dash;
            if (p->is_air_dashing) {
                p->air_dash_available = false;
                p->dash_timer = P_AIR_DASH_DURATION;
            } else {
                p->dash_timer = P_DASH_DURATION;
            }

            if (p->wall_sliding) {
                p->dash_dir = -p->wall_slide_dir;
            } else if (move_x != 0.0f) {
                p->dash_dir = (move_x > 0.0f) ? 1 : -1;
            } else {
                p->dash_dir = p->facing;
            }
            p->facing = p->dash_dir;
            p->wall_sliding = false;
            p->ghost_spawn_timer = 0.0f;

            spawn_dust(p, p->body.x + (p->dash_dir > 0 ? -4.0f : 6.0f),
                       p->body.y + p->body.h - 10.0f,
                       (float)(-p->dash_dir) * 28.0f, -6.0f, -p->dash_dir);
            audio_play_sfx_pitch(audio, SFX_DASH, p->is_air_dashing ? 1.18f : 1.0f, 0.72f);
            if (in) input_trigger_rumble(in, 0.30f, 0.18f, 0.06f);
        }
    }

    /* --- Active Dash Execution --- */
    if (p->is_dashing) {
        p->dash_timer -= dt;
        p->body.vx = (float)p->dash_dir * P_DASH_SPEED;
        if (p->is_air_dashing) {
            p->body.vy = 0.0f;
        }

        p->ghost_spawn_timer -= dt;
        if (p->ghost_spawn_timer <= 0.0f) {
            spawn_ghost(p);
            p->ghost_spawn_timer = 0.032f;
        }

        bool hit_wall = (p->dash_dir > 0 && p->body.on_wall_right) ||
                        (p->dash_dir < 0 && p->body.on_wall_left);
        if (p->dash_timer <= 0.0f || hit_wall ||
            (!p->is_air_dashing && !dash_held && p->dash_timer < (P_DASH_DURATION - 0.07f))) {
            p->is_dashing = false;
            p->is_air_dashing = false;
            p->dash_cooldown_timer = P_DASH_COOLDOWN;
            p->body.vx *= 0.55f;
        }
    }

    /* --- Jump, Dash-Jump & Wall-Jump Resolution --- */
    if (p->jump_buffer_timer > 0.0f) {
        if (p->coyote_timer > 0.0f) {
            bool boosted = (p->is_dashing || dash_held);
            p->is_dashing = false;
            p->is_air_dashing = false;
            p->dash_jumping = boosted;
            p->body.vy = P_JUMP_VEL;
            if (boosted && move_x != 0.0f) {
                p->body.vx = (move_x > 0.0f ? 1.0f : -1.0f) * P_DASH_JUMP_SPEED;
            }
            p->body.on_ground = false;
            p->coyote_timer = 0.0f;
            p->jump_buffer_timer = 0.0f;

            spawn_dust(p, p->body.x - 4.0f, p->body.y + p->body.h - 10.0f, 0.0f, -8.0f, p->facing);
            audio_play_sfx_pitch(audio, SFX_JUMP, boosted ? 1.12f : 1.0f, 0.72f);
        } else if (p->wall_sliding || p->wall_coyote_timer > 0.0f) {
            int wdir = p->wall_sliding ? p->wall_slide_dir : p->last_wall_dir;
            int kick_dir = -wdir;
            bool dash_wj = dash_held || p->is_dashing;

            p->is_dashing = false;
            p->is_air_dashing = false;
            p->wall_sliding = false;
            p->dash_jumping = dash_wj;
            p->facing = kick_dir;
            p->body.vx = (float)kick_dir * (dash_wj ? P_WALL_DASH_JUMP_VX : P_WALL_JUMP_VX);
            p->body.vy = P_WALL_JUMP_VY;
            p->wall_jump_lock_timer = dash_wj ? 0.11f : P_WALL_JUMP_LOCK;
            p->wall_coyote_timer = 0.0f;
            p->jump_buffer_timer = 0.0f;
            p->air_dash_available = true;

            spawn_dust(p, p->body.x + (wdir > 0 ? p->body.w - 6.0f : -6.0f),
                       p->body.y + 6.0f, (float)kick_dir * 20.0f, 12.0f, kick_dir);
            audio_play_sfx_pitch(audio, SFX_WALL_JUMP, dash_wj ? 1.14f : 1.0f, 0.75f);
            if (in) input_trigger_rumble(in, 0.22f, 0.35f, 0.05f);
        }
    }

    if (jump_released && p->body.vy < -60.0f) {
        p->body.vy *= P_JUMP_CUT_MULT;
    }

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

    if (p->dash_jumping && !p->is_dashing && !p->body.on_ground) {
        p->ghost_spawn_timer -= dt;
        if (p->ghost_spawn_timer <= 0.0f) {
            spawn_ghost(p);
            p->ghost_spawn_timer = 0.055f;
        }
    }

    if (!p->is_air_dashing) {
        p->body.vy += P_GRAVITY * dt;
        if (p->body.vy > P_MAX_FALL) {
            p->body.vy = P_MAX_FALL;
        }
    }

    p->body.drop_through_oneway = (p->drop_oneway_timer > 0.0f);
    physics_move_and_collide(&p->body, lvl, dt);

    if (p->body.on_ground) {
        if (!prev_on_ground) {
            audio_play_sfx_pitch(audio, SFX_LAND, 1.0f, 0.50f);
            spawn_dust(p, p->body.x - 4.0f, p->body.y + p->body.h - 10.0f, 0.0f, 0.0f, p->facing);
        }
        p->coyote_timer = P_COYOTE_SEC;
        p->air_dash_available = true;
        p->dash_jumping = false;
        p->wall_sliding = false;

        if (!p->body.touching_hazard) {
            p->safe_pos = (Vector2){ p->body.x, p->body.y - 2.0f };
        }
    } else {
        bool hug_left  = p->body.on_wall_left  && (move_x < 0.0f);
        bool hug_right = p->body.on_wall_right && (move_x > 0.0f);

        if (!p->is_dashing && p->body.vy >= -15.0f && (hug_left || hug_right)) {
            p->wall_sliding = true;
            p->wall_slide_dir = hug_left ? -1 : 1;
            p->last_wall_dir = p->wall_slide_dir;
            p->wall_coyote_timer = P_WALL_COYOTE_SEC;
            p->air_dash_available = true;
            p->dash_jumping = false;

            if (p->body.vy > P_WALL_SLIDE_SPEED) {
                p->body.vy = P_WALL_SLIDE_SPEED;
            }

            p->wall_dust_timer -= dt;
            if (p->wall_dust_timer <= 0.0f) {
                spawn_dust(p, p->body.x + (p->wall_slide_dir > 0 ? p->body.w - 4.0f : -8.0f),
                           p->body.y + 4.0f, 0.0f, -18.0f, -p->wall_slide_dir);
                p->wall_dust_timer = 0.14f;
            }
        } else {
            p->wall_sliding = false;
            if (p->body.on_wall_left) {
                p->last_wall_dir = -1;
                p->wall_coyote_timer = P_WALL_COYOTE_SEC;
            } else if (p->body.on_wall_right) {
                p->last_wall_dir = 1;
                p->wall_coyote_timer = P_WALL_COYOTE_SEC;
            }
        }
    }

    if (p->body.touching_hazard) {
        player_apply_damage(p, 4, (float)(-p->facing), audio, renderer, in);
        if (p->dead) {
            player_kill(p, proj, audio, renderer, in);
            return;
        }
    }

    if (p->body.y > level_pixel_height(lvl) + 32.0f) {
        player_apply_damage(p, 6, 0.0f, audio, renderer, in);
        if (p->dead) {
            /* Clamp death position to bottom of visible screen so animation is visible */
            p->body.y = level_pixel_height(lvl) - 24.0f;
            player_kill(p, proj, audio, renderer, in);
            return;
        }
        p->body.x = p->safe_pos.x;
        p->body.y = p->safe_pos.y;
        p->body.vx = 0.0f;
        p->body.vy = 0.0f;
    }

    if (p->body.touching_goal) {
        p->reached_goal = true;
    }

    p->anim_timer += dt;
    if (p->hurt_lock_timer > 0.0f) {
        p->anim = PANIM_HURT;
    } else if (p->is_dashing) {
        p->anim = PANIM_DASH;
    } else if (p->wall_sliding) {
        p->anim = PANIM_WALL_SLIDE;
    } else if (!p->body.on_ground) {
        p->anim = (p->body.vy < 0.0f) ? PANIM_JUMP : PANIM_FALL;
    } else if (fabsf(p->body.vx) > 12.0f) {
        p->anim = PANIM_RUN;
    } else {
        p->anim = PANIM_IDLE;
    }
}

static void draw_hunter_sprite(const Assets *assets, float sx, float sy,
                               int facing, PlayerAnimState anim, float anim_time,
                               Color tint) {
    TextureAssetId tex_id = TEX_PLAYER_IDLE;
    int frame_count = 6;
    int frame = 0;

    switch (anim) {
        case PANIM_RUN:
        case PANIM_DASH:
            tex_id = TEX_PLAYER_RUN;
            frame_count = 6;
            frame = (int)(anim_time * (anim == PANIM_DASH ? 18.0f : 12.0f)) % frame_count;
            break;
        case PANIM_JUMP:
            tex_id = TEX_PLAYER_JUMP;
            frame_count = 5;
            frame = 1;
            break;
        case PANIM_FALL:
            tex_id = TEX_PLAYER_JUMP;
            frame_count = 5;
            frame = 3;
            break;
        case PANIM_WALL_SLIDE:
            tex_id = TEX_PLAYER_JUMP;
            frame_count = 5;
            frame = 2;
            break;
        case PANIM_HURT:
            tex_id = TEX_PLAYER_JUMP;
            frame_count = 5;
            frame = 4;
            break;
        case PANIM_IDLE:
        default:
            tex_id = TEX_PLAYER_IDLE;
            frame_count = 6;
            frame = (int)(anim_time * 7.0f) % frame_count;
            break;
    }

    if (assets_has_texture(assets, tex_id)) {
        Texture2D tex = assets_get_texture(assets, tex_id);
        int foot_pad = assets_get_bottom_pad(assets, TEX_PLAYER_IDLE);
        Rectangle src = {
            (float)(frame * 24),
            0.0f,
            (facing < 0) ? -24.0f : 24.0f,
            24.0f
        };
        Rectangle dst = {
            floorf(sx - 6.0f),
            floorf(sy + P_HITBOX_H - 24.0f + (float)foot_pad),
            24.0f,
            24.0f
        };
        DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
    } else {
        DrawRectangle((int)sx, (int)sy, (int)P_HITBOX_W, (int)P_HITBOX_H, tint);
        DrawRectangleLines((int)sx, (int)sy, (int)P_HITBOX_W, (int)P_HITBOX_H, WHITE);
    }
}

static void draw_charge_aura(const Player *p, const Assets *assets, float cx, float cy) {
    if (p->charge_tier <= 0) return;

    float pulse = 0.5f + 0.5f * sinf(p->anim_timer * (p->charge_tier == 2 ? 28.0f : 16.0f));
    Color ring_col = (p->charge_tier == 2)
                         ? ((pulse > 0.5f) ? GOLD : (Color){ 90, 245, 255, 255 })
                         : (Color){ 56, 200, 255, 255 };

    if (assets_has_texture(assets, TEX_VFX_CHARGE_RING_1)) {
        Texture2D r1 = assets_get_texture(assets, TEX_VFX_CHARGE_RING_1);
        float sz = (p->charge_tier == 2) ? (28.0f + 5.0f * pulse) : (22.0f + 3.0f * pulse);
        Rectangle src = { 0.0f, 0.0f, (float)r1.width, (float)r1.height };
        Rectangle dst = { cx, cy, sz, sz };
        DrawTexturePro(r1, src, dst, (Vector2){ sz * 0.5f, sz * 0.5f },
                       p->anim_timer * 220.0f, Fade(ring_col, 0.45f + 0.30f * pulse));
    } else {
        DrawCircleLines((int)cx, (int)cy, 12.0f + 2.0f * pulse, ring_col);
    }

    if (p->charge_tier == 2 && assets_has_texture(assets, TEX_VFX_CHARGE_RING_2)) {
        Texture2D r2 = assets_get_texture(assets, TEX_VFX_CHARGE_RING_2);
        float sz2 = 34.0f - 4.0f * pulse;
        Rectangle src2 = { 0.0f, 0.0f, (float)r2.width, (float)r2.height };
        Rectangle dst2 = { cx, cy, sz2, sz2 };
        DrawTexturePro(r2, src2, dst2, (Vector2){ sz2 * 0.5f, sz2 * 0.5f },
                       -p->anim_timer * 300.0f, Fade(WHITE, 0.35f + 0.30f * pulse));
    }
}

void player_render(const Player *p, const Assets *assets, Vector2 cam_pos) {
    bool has_dust = assets_has_texture(assets, TEX_VFX_DUST);
    Texture2D dust_tex = has_dust ? assets_get_texture(assets, TEX_VFX_DUST) : (Texture2D){ 0 };

    for (int i = 0; i < PLAYER_MAX_DUST; ++i) {
        const DustBurst *d = &p->dust[i];
        if (!d->active) continue;
        float t = d->timer / d->duration;
        float dx = d->x - cam_pos.x;
        float dy = d->y - cam_pos.y;

        if (has_dust) {
            int f = (int)(t * 8.0f);
            if (f > 7) f = 7;
            Rectangle src = { (float)(f * 32), 0.0f, (d->facing < 0) ? -32.0f : 32.0f, 32.0f };
            Rectangle dst = { floorf(dx - 8.0f), floorf(dy - 8.0f), 20.0f, 20.0f };
            DrawTexturePro(dust_tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, Fade(WHITE, 1.0f - t));
        } else {
            DrawCircle((int)dx, (int)dy, 3.0f * (1.0f - t), Fade(LIGHTGRAY, 1.0f - t));
        }
    }

    /* Dedicated Player Death Animation (Astronaut_Death 4-frame + Mega Man X 16-orb burst) */
    if (p->dead) {
        float sx = p->body.x - cam_pos.x;
        float sy = p->body.y - cam_pos.y;

        /* Phase A (0.0s - 0.48s): 4-frame Astronaut_Death.png collapse/disintegration */
        if (p->death_timer < 0.48f) {
            float dt_norm = p->death_timer / 0.48f;
            Color dcol = (((int)(p->death_timer * 20.0f)) % 2 == 0) ? WHITE : p->tint;
            dcol = Fade(dcol, 1.0f - dt_norm * 0.35f);

            if (assets_has_texture(assets, TEX_PLAYER_DEATH)) {
                Texture2D tex = assets_get_texture(assets, TEX_PLAYER_DEATH);
                int f = (int)(dt_norm * 4.0f);
                if (f > 3) f = 3;
                int pad = assets_get_bottom_pad(assets, TEX_PLAYER_DEATH);
                Rectangle src = {
                    (float)(f * 32),
                    0.0f,
                    (p->facing < 0) ? -32.0f : 32.0f,
                    32.0f
                };
                Rectangle dst = {
                    floorf(sx - 10.0f),
                    floorf(sy + P_HITBOX_H - 32.0f + (float)pad),
                    32.0f,
                    32.0f
                };
                DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, dcol);
            } else {
                DrawCircle((int)(sx + p->body.w * 0.5f), (int)(sy + p->body.h * 0.5f),
                           10.0f * (1.0f - dt_norm), dcol);
            }
        }

        /* Phase B (0.22s - 1.15s): Mega Man X Expanding Radial Plasma Orbs */
        if (p->death_timer >= 0.22f) {
            float orb_t = (p->death_timer - 0.22f) / (PLAYER_DEATH_DURATION - 0.22f);
            if (orb_t > 1.0f) orb_t = 1.0f;
            float alpha = 1.0f - orb_t * orb_t;
            float pulse = 0.85f + 0.25f * sinf(p->death_timer * 32.0f);

            for (int i = 0; i < PLAYER_DEATH_ORBS; ++i) {
                const DeathOrb *o = &p->death_orbs[i];
                if (!o->active) continue;
                int ox = (int)floorf(o->x - cam_pos.x);
                int oy = (int)floorf(o->y - cam_pos.y);
                float r = o->radius * pulse * (1.0f - 0.35f * orb_t);
                DrawCircle(ox, oy, r + 2.0f, Fade(p->tint, alpha * 0.45f));
                DrawCircle(ox, oy, r, Fade(p->tint, alpha));
                DrawCircle(ox, oy, r * 0.52f, Fade(WHITE, alpha));
            }
        }
        return;
    }

    for (int i = 0; i < PLAYER_MAX_AFTERIMAGES; ++i) {
        const DashGhost *g = &p->ghosts[i];
        if (!g->active) continue;
        float alpha = (g->life / g->max_life) * 0.45f;
        draw_hunter_sprite(assets, g->x - cam_pos.x, g->y - cam_pos.y,
                           g->facing, PANIM_DASH, p->anim_timer, Fade(p->tint, alpha));
    }

    if (p->invuln_timer > 0.0f && ((int)(p->invuln_timer * 20.0f) % 2 == 0)) {
        return;
    }

    float sx = p->body.x - cam_pos.x;
    float sy = p->body.y - cam_pos.y;
    float cx = sx + p->body.w * 0.5f;
    float cy = sy + p->body.h * 0.5f;

    draw_charge_aura(p, assets, cx, cy);

    Color draw_tint = p->tint;
    if (p->hurt_lock_timer > 0.0f) {
        draw_tint = RED;
    } else if (p->charge_tier == 2 && ((int)(p->anim_timer * 24.0f) % 2 == 0)) {
        draw_tint = (Color){ 255, 245, 165, 255 };
    } else if (p->charge_tier == 1 && ((int)(p->anim_timer * 14.0f) % 2 == 0)) {
        draw_tint = (Color){ 175, 245, 255, 255 };
    }

    int render_facing = p->wall_sliding ? (-p->wall_slide_dir) : p->facing;
    draw_hunter_sprite(assets, sx, sy, render_facing, p->anim, p->anim_timer, draw_tint);

    const char *tag = (p->slot == 0) ? "P1" : "P2";
    assets_draw_text(assets, tag, (int)floorf(sx), (int)floorf(sy - 11.0f), 8, p->tint);
}
'@

# ------------------------------------------------------------------------------
# 4. src/entities/enemy.c (uses auto-scanned valid frames -> ZERO Spider/Boss flashing!)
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

/* Safe helper: draws only verified non-empty, non-flash frames from assets_get_anim() */
static void draw_scanned_sprite(const Assets *assets, TextureAssetId tid,
                                float anim_time, float fps, bool freeze_first,
                                int facing, Rectangle dst, Color tint) {
    Texture2D tex = assets_get_texture(assets, tid);
    const SpriteAnimMeta *meta = assets_get_anim(assets, tid);
    int idx = freeze_first ? 0 : (((int)(anim_time * fps)) % meta->frame_count);
    int col = meta->col[idx];
    int row = meta->row[idx];
    float fw = (float)meta->frame_w;
    float fh = (float)meta->frame_h;

    Rectangle src = {
        (float)col * fw,
        (float)row * fh,
        (facing < 0) ? -fw : fw,
        fh
    };
    DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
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

    float floor_y = 16.0f * (float)LUMPER_TILE_SIZE;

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
        case 1:
            spawn_enemy(pool, ENEMY_SPIDER, 13, 14, 34.0f);
            spawn_enemy(pool, ENEMY_WASP,   24, 12, 48.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 31, 14, 24.0f);
            spawn_enemy(pool, ENEMY_HORNET, 45,  6, 44.0f);
            spawn_enemy(pool, ENEMY_SPIDER, 48,  7, 30.0f);
            spawn_enemy(pool, ENEMY_WASP,   56,  9, 44.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 61, 14, 24.0f);
            break;
        case 2:
            spawn_enemy(pool, ENEMY_WASP,   16, 11, 48.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 27, 13, 28.0f);
            spawn_enemy(pool, ENEMY_HORNET, 42,  7, 46.0f);
            spawn_enemy(pool, ENEMY_SPIDER, 44,  9, 30.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 52,  9, 26.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  60, 13, 36.0f);
            break;
        case 3:
            spawn_enemy(pool, ENEMY_ALIEN,  19, 10, 32.0f);
            spawn_enemy(pool, ENEMY_WASP,   32,  5, 48.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 34,  6, 26.0f);
            spawn_enemy(pool, ENEMY_HORNET, 45,  7, 48.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  59, 13, 36.0f);
            spawn_enemy(pool, ENEMY_WASP,   62,  9, 40.0f);
            break;
        case 4:
            spawn_enemy(pool, ENEMY_SPIDER, 11, 13, 28.0f);
            spawn_enemy(pool, ENEMY_HORNET, 24,  9, 48.0f);
            spawn_enemy(pool, ENEMY_WASP,   36,  8, 48.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 48, 12, 26.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  60, 12, 34.0f);
            break;
        case 5:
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

    if (b->state == BOSS_STATE_DORMANT) {
        float trigger_x = (float)((lvl->boss_door_x + 2) * LUMPER_TILE_SIZE);
        if (!players[0].dead && players[0].body.x >= trigger_x) {
            b->state = BOSS_STATE_INTRO;
            b->state_timer = 1.45f;
            b->action_timer = 0.6f;
            lvl->boss_door_locked = true;
            audio_play_sfx(audio, SFX_BOSS_DOOR);
            renderer_add_shake(renderer, 2.5f, 0.18f);
            input_trigger_rumble(p1_in, 0.45f, 0.45f, 0.16f);

            if (active_players > 1 && players[1].body.x < b->arena_min_x + 8.0f) {
                players[1].body.x = b->arena_min_x + 14.0f;
                players[1].body.y = players[0].body.y;
                players[1].body.vx = 0.0f;
                players[1].body.vy = 0.0f;
            }
        }
        return;
    }

    if (b->state == BOSS_STATE_INTRO) {
        b->state_timer -= dt;
        if (b->state_timer <= 0.0f) {
            b->state = BOSS_STATE_ACTIVE;
            b->action_timer = 0.45f;
            b->pattern_step = 0;
        }
        return;
    }

    if (b->state == BOSS_STATE_DYING) {
        b->state_timer -= dt;
        b->death_blast_timer -= dt;
        if (b->death_blast_timer <= 0.0f) {
            b->death_blast_timer = 0.18f;
            float rx = b->body.x + (float)GetRandomValue(4, (int)b->body.w - 4);
            float ry = b->body.y + (float)GetRandomValue(4, (int)b->body.h - 4);
            vfx_spawn(proj, VFX_EXPLOSION_BIG, rx, ry, 1);
            audio_play_sfx_pitch(audio, SFX_EXPLOSION_BIG, 0.85f + (float)GetRandomValue(0, 3) * 0.08f, 0.80f);
            renderer_add_shake(renderer, 3.2f, 0.14f);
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
        bool was_air = !b->body.on_ground;
        b->body.vy += 860.0f * dt;
        if (b->body.vy > 360.0f) b->body.vy = 360.0f;
        physics_move_and_collide(&b->body, lvl, dt);

        if (was_air && b->body.on_ground) {
            b->body.vx = 0.0f;
            float wy = b->body.y + b->body.h - 6.0f;
            projectile_spawn(proj, PROJ_ENEMY_SHOCKWAVE, -1, bcx - 14.0f, wy, -155.0f * spd_mult, 0.0f);
            projectile_spawn(proj, PROJ_ENEMY_SHOCKWAVE, -1, bcx + 14.0f, wy,  155.0f * spd_mult, 0.0f);
            audio_play_sfx_pitch(audio, SFX_HIT_FRAME_HEAVY, 0.78f, 0.65f);
            renderer_add_shake(renderer, 2.8f, 0.13f);
        }

        if (b->body.on_ground) {
            b->facing = (tcx < bcx) ? -1 : 1;
            b->body.vx *= 0.85f;
            if (b->action_timer <= 0.0f && !target->dead) {
                if (b->pattern_step % 2 == 0) {
                    float dx = tcx - bcx;
                    if (dx > 180.0f) dx = 180.0f;
                    if (dx < -180.0f) dx = -180.0f;
                    b->body.vx = dx * 1.15f;
                    b->body.vy = -345.0f;
                    b->action_timer = enraged ? 1.15f : 1.55f;
                } else {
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
        b->body.vy += 860.0f * dt;
        physics_move_and_collide(&b->body, lvl, dt);

        if (b->pattern_step == 1) {
            b->shielded = true;
            b->body.vx = (float)b->facing * 205.0f * spd_mult;
            if ((b->facing < 0 && b->body.on_wall_left) ||
                (b->facing > 0 && b->body.on_wall_right) ||
                b->action_timer <= 0.0f) {
                b->body.vx = 0.0f;
                b->pattern_step = 2;
                b->action_timer = enraged ? 0.55f : 0.85f;
                renderer_add_shake(renderer, 2.6f, 0.13f);
            }
        } else {
            b->body.vx = 0.0f;
            b->facing = (tcx < bcx) ? -1 : 1;
            if (b->action_timer <= 0.0f && !target->dead) {
                if (b->pattern_step == 2) {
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

        if (b->action_timer <= 0.0f && !target->dead) {
            int mode = b->pattern_step % 3;
            if (mode == 0) {
                b->body.vx = (float)b->facing * 175.0f * spd_mult;
                b->body.vy = -340.0f;
                fire_aimed_orb(proj, audio, bcx, bcy, tcx, tcy, 185.0f * spd_mult, PROJ_ENEMY_LASER);
                b->action_timer = enraged ? 0.85f : 1.15f;
            } else if (mode == 1) {
                audio_play_sfx_pitch(audio, SFX_DASH, 1.1f, 0.65f);
                b->action_timer = 0.50f;
            } else {
                fire_aimed_orb(proj, audio, bcx, bcy - 6.0f, tcx, tcy, 210.0f * spd_mult, PROJ_ENEMY_LASER);
                fire_aimed_orb(proj, audio, bcx, bcy + 6.0f, tcx, tcy - 18.0f, 195.0f * spd_mult, PROJ_ENEMY_ORB);
                b->action_timer = enraged ? 0.70f : 1.05f;
            }
            b->pattern_step++;
        }
    } else if (b->type == BOSS_DRILL_TITAN) {
        b->facing = -1;
        float rest_x = b->arena_max_x - b->body.w - 4.0f;
        float surge_left_x = b->arena_min_x + 48.0f;

        if (b->pattern_step == 0) {
            b->body.x += (rest_x - b->body.x) * (4.0f * dt);
            if (b->action_timer <= 0.0f && !target->dead) {
                fire_aimed_orb(proj, audio, b->body.x + 8.0f, b->body.y + 30.0f, tcx, tcy, 180.0f * spd_mult, PROJ_ENEMY_LASER);
                fire_aimed_orb(proj, audio, b->body.x + 8.0f, b->body.y + 82.0f, tcx, tcy, 180.0f * spd_mult, PROJ_ENEMY_ORB);
                if (enraged) {
                    projectile_spawn(proj, PROJ_ENEMY_SHOCKWAVE, -1, b->body.x, b->body.y + b->body.h - 6.0f, -185.0f, 0.0f);
                }
                b->pattern_step = 1;
                b->action_timer = enraged ? 0.65f : 0.90f;
                renderer_add_shake(renderer, 2.2f, 0.25f);
            }
        } else if (b->pattern_step == 1) {
            if (b->action_timer <= 0.0f) {
                b->pattern_step = 2;
                audio_play_sfx_pitch(audio, SFX_DASH, 0.65f, 0.85f);
                renderer_add_shake(renderer, 3.0f, 0.30f);
            }
        } else if (b->pattern_step == 2) {
            b->body.x -= 215.0f * spd_mult * dt;
            if (b->body.x <= surge_left_x) {
                b->body.x = surge_left_x;
                b->pattern_step = 3;
                b->action_timer = 0.40f;
                renderer_add_shake(renderer, 3.5f, 0.18f);
                audio_play_sfx_pitch(audio, SFX_HIT_FRAME_HEAVY, 0.72f, 0.75f);
            }
        } else {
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
        float center_x = (b->arena_min_x + b->arena_max_x - b->body.w) * 0.5f;
        float span_x = (b->arena_max_x - b->arena_min_x - b->body.w) * 0.40f;
        float t = b->anim_time * (enraged ? 1.45f : 1.05f);

        float target_x = center_x + sinf(t) * span_x;
        float target_y = 128.0f + sinf(t * 2.0f) * 52.0f;

        b->body.x += (target_x - b->body.x) * (5.0f * dt);
        b->body.y += (target_y - b->body.y) * (5.0f * dt);
        b->facing = (tcx < bcx) ? -1 : 1;

        if (b->action_timer <= 0.0f && !target->dead) {
            if (b->pattern_step % 2 == 0) {
                fire_aimed_orb(proj, audio, bcx, bcy, tcx, tcy, 210.0f * spd_mult, PROJ_ENEMY_LASER);
                fire_aimed_orb(proj, audio, bcx, bcy, tcx, tcy - 34.0f, 195.0f * spd_mult, PROJ_ENEMY_ORB);
                fire_aimed_orb(proj, audio, bcx, bcy, tcx, tcy + 34.0f, 195.0f * spd_mult, PROJ_ENEMY_ORB);
            } else {
                int count = enraged ? 8 : 6;
                for (int k = 0; k < count; ++k) {
                    float ang = ((float)k / (float)count) * 6.2831853f + b->anim_time;
                    projectile_spawn(proj, PROJ_ENEMY_ORB, -1, bcx, bcy,
                                     cosf(ang) * 145.0f * spd_mult, sinf(ang) * 145.0f * spd_mult);
                }
                audio_play_sfx_pitch(audio, SFX_ENEMY_SHOT, 0.78f, 0.65f);
            }
            b->pattern_step++;
            b->action_timer = enraged ? 1.05f : 1.45f;
        }
    }

    if (b->body.x < b->arena_min_x) b->body.x = b->arena_min_x;
    if (b->body.x + b->body.w > b->arena_max_x) b->body.x = b->arena_max_x - b->body.w;

    for (int p = 0; p < active_players; ++p) {
        Player *pl = &players[p];
        if (pl->dead) continue;
        if (rects_overlap(b->body.x + 4.0f, b->body.y + 4.0f, b->body.w - 8.0f, b->body.h - 8.0f,
                          pl->body.x, pl->body.y, pl->body.w, pl->body.h)) {
            float kdir = (pl->body.x < bcx) ? -1.0f : 1.0f;
            player_apply_damage(pl, 4, kdir, audio, renderer, (p == 0) ? p1_in : NULL);
            if (pl->dead) player_kill(pl, proj, audio, renderer, (p == 0) ? p1_in : NULL);
        }
    }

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
            renderer_add_shake(renderer, 3.8f, 0.20f);
            input_trigger_rumble(p1_in, 0.85f, 0.90f, 0.16f);
            vfx_spawn(proj, VFX_SPARKS, hx, hy, hit_dir);
            if (b->shielded) {
                pop_text_spawn(proj, "PIERCED!", bcx, b->body.y - 10.0f, true);
            }
        } else if (charge1) {
            audio_play_sfx_pitch(audio, SFX_HIT_CONFIRM, 0.95f, 0.80f);
            renderer_add_shake(renderer, 1.8f, 0.09f);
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
            shaders_trigger_hit_frame(shaders, hit_screen, 1.45f, true, online_mode ? 0.09f : 0.18f);
            audio_play_sfx_pitch(audio, SFX_HIT_FRAME_HEAVY, 0.75f, 1.0f);
            renderer_add_shake(renderer, 4.5f, 0.30f);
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
                if (pl->dead) player_kill(pl, proj, audio, renderer, (p == 0) ? p1_in : NULL);
                vfx_spawn(proj, VFX_IMPACT, pr->x, pr->y, (int)kdir);
                pr->active = false;
                break;
            }
        }
    }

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
        if (pk->body.on_ground) pk->body.vx *= 0.80f;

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

    for (int i = 0; i < MAX_ENEMIES; ++i) {
        Enemy *e = &pool->items[i];
        if (!e->active) continue;

        e->anim_time += dt;
        if (e->hit_flash_timer > 0.0f) e->hit_flash_timer -= dt;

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
                e->body.x += e->body.vx * dt;
                e->body.y += e->body.vy * dt;
                e->body.vy -= 210.0f * dt;
                if (e->ai_timer <= 0.0f || e->body.y < e->home_y - 12.0f) {
                    e->ai_substate = 0;
                    e->ai_timer = 1.6f;
                }
            }
        } else if (e->kind == ENEMY_SCARAB) {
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
            e->body.vx = (float)e->facing * 26.0f;
            e->body.vy += 800.0f * dt;
            if (e->body.vy > 320.0f) e->body.vy = 320.0f;
            physics_move_and_collide(&e->body, lvl, dt);
            if (e->body.on_wall_left || e->body.x < e->home_x - e->patrol_span) e->facing = 1;
            else if (e->body.on_wall_right || e->body.x > e->home_x + e->patrol_span) e->facing = -1;
        }

        if (e->kind == ENEMY_WASP || e->kind == ENEMY_SPIDER || e->kind == ENEMY_ALIEN) {
            e->fire_timer -= dt;
            if (e->fire_timer <= 0.0f && best_dist < 210.0f && !target->dead) {
                float spd = (e->kind == ENEMY_WASP) ? 130.0f : 148.0f;
                fire_aimed_orb(proj, audio, ex, ey, tx, ty, spd, PROJ_ENEMY_ORB);
                e->fire_timer = (e->kind == ENEMY_ALIEN) ? 2.2f : 2.8f;
            }
        }

        for (int p = 0; p < active_players; ++p) {
            Player *pl = &players[p];
            if (pl->dead) continue;
            if (rects_overlap(e->body.x, e->body.y, e->body.w, e->body.h,
                              pl->body.x, pl->body.y, pl->body.w, pl->body.h)) {
                float kdir = (pl->body.x < e->body.x) ? -1.0f : 1.0f;
                player_apply_damage(pl, 3, kdir, audio, renderer, (p == 0) ? p1_in : NULL);
                if (pl->dead) player_kill(pl, proj, audio, renderer, (p == 0) ? p1_in : NULL);
            }
        }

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
                renderer_add_shake(renderer, 3.6f, 0.18f);
                input_trigger_rumble(p1_in, 0.88f, 0.92f, 0.16f);
                vfx_spawn(proj, VFX_SPARKS, ex, ey, hit_dir);
            } else if (charge1) {
                audio_play_sfx_pitch(audio, SFX_HIT_CONFIRM, 0.95f, 0.80f);
                renderer_add_shake(renderer, 2.0f, 0.09f);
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
                     : ((b->state == BOSS_STATE_DYING && ((int)(b->anim_time * 18.0f) % 2 == 0))
                            ? RED
                            : base_tint);

    if (b->type == BOSS_DRILL_TITAN) {
        bool has_front = assets_has_texture(assets, TEX_BOSS_DRILL_FRONT);
        bool has_back  = assets_has_texture(assets, TEX_BOSS_DRILL_BACK);
        float jitter_y = (b->pattern_step == 1 || b->pattern_step == 2)
                             ? (float)GetRandomValue(-1, 1)
                             : 0.0f;

        if (has_front && has_back) {
            Texture2D tb = assets_get_texture(assets, TEX_BOSS_DRILL_BACK);
            Rectangle src_b = { 0.0f, 0.0f, -64.0f, 120.0f };
            Rectangle dst_b = { floorf(sx + 30.0f), floorf(sy - 4.0f + jitter_y), 64.0f, 120.0f };
            DrawTexturePro(tb, src_b, dst_b, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);

            Rectangle dst_f = { floorf(sx - 2.0f), floorf(sy - 4.0f + jitter_y), 32.0f, 120.0f };
            draw_scanned_sprite(assets, TEX_BOSS_DRILL_FRONT, b->anim_time,
                                (b->pattern_step == 2 ? 32.0f : 20.0f), false, -1, dst_f, tint);
        } else {
            DrawRectangle((int)sx, (int)sy, (int)b->body.w, (int)b->body.h, ORANGE);
            DrawRectangleLines((int)sx, (int)sy, (int)b->body.w, (int)b->body.h, WHITE);
        }
    } else if (b->type == BOSS_ARACHNID && assets_has_texture(assets, TEX_ENEMY_SPIDER)) {
        Rectangle dst = { floorf(sx - 3.0f), floorf(sy - 8.0f), 48.0f, 48.0f };
        draw_scanned_sprite(assets, TEX_ENEMY_SPIDER, b->anim_time, 6.0f, false, b->facing, dst, tint);
    } else if (b->type == BOSS_FURNACE && assets_has_texture(assets, TEX_ENEMY_SCARAB)) {
        Rectangle dst = { floorf(sx - 2.0f), floorf(sy - 8.0f), 48.0f, 48.0f };
        draw_scanned_sprite(assets, TEX_ENEMY_SCARAB, b->anim_time, 6.0f, b->shielded, b->facing, dst, tint);
    } else if (b->type == BOSS_SENTINEL && assets_has_texture(assets, TEX_ENEMY_ALIEN_RUN)) {
        TextureAssetId tid = b->body.on_ground ? TEX_ENEMY_ALIEN_RUN : TEX_ENEMY_ALIEN_JUMP;
        Rectangle dst = { floorf(sx - 10.0f), floorf(sy - 8.0f), 48.0f, 48.0f };
        draw_scanned_sprite(assets, tid, b->anim_time, 10.0f, false, b->facing, dst, tint);
    } else if (b->type == BOSS_OVERLORD && assets_has_texture(assets, TEX_ENEMY_CENTIPEDE)) {
        Rectangle dst = { floorf(sx - 6.0f), floorf(sy - 8.0f), 64.0f, 64.0f };
        draw_scanned_sprite(assets, TEX_ENEMY_CENTIPEDE, b->anim_time, 8.0f, false, b->facing, dst, tint);
    } else {
        DrawRectangle((int)sx, (int)sy, (int)b->body.w, (int)b->body.h, MAROON);
        DrawRectangleLines((int)sx, (int)sy, (int)b->body.w, (int)b->body.h, GOLD);
    }

    if (b->shielded) {
        int sh_x = (b->facing < 0) ? (int)(sx - 5.0f) : (int)(sx + b->body.w + 1.0f);
        DrawRectangle(sh_x, (int)sy + 2, 4, (int)b->body.h - 4, Fade((Color){ 80, 240, 255, 255 }, 0.85f));
    }
}

void enemy_pool_render(const EnemyPool *pool, const Assets *assets, Vector2 cam_pos) {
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

    for (int i = 0; i < MAX_ENEMIES; ++i) {
        const Enemy *e = &pool->items[i];
        if (!e->active) continue;

        float sx = e->body.x - cam_pos.x;
        float sy = e->body.y - cam_pos.y;
        if (sx < -40.0f || sx > (float)(LUMPER_VIRTUAL_WIDTH + 40)) continue;

        Color tint = (e->hit_flash_timer > 0.0f) ? WHITE : (Color){ 255, 230, 230, 255 };

        if (e->kind == ENEMY_WASP && assets_has_texture(assets, TEX_ENEMY_WASP)) {
            Rectangle dst = { floorf(sx - 1.0f), floorf(sy - 2.0f), 16.0f, 16.0f };
            draw_scanned_sprite(assets, TEX_ENEMY_WASP, e->anim_time, 14.0f, false, e->facing, dst, tint);
        } else if (e->kind == ENEMY_HORNET && assets_has_texture(assets, TEX_ENEMY_HORNET)) {
            Rectangle dst = { floorf(sx - 3.0f), floorf(sy - 4.0f), 24.0f, 24.0f };
            draw_scanned_sprite(assets, TEX_ENEMY_HORNET, e->anim_time, 12.0f, false, e->facing, dst, tint);
        } else if (e->kind == ENEMY_SCARAB && assets_has_texture(assets, TEX_ENEMY_SCARAB)) {
            Rectangle dst = { floorf(sx - 2.0f), floorf(sy - 3.0f), 20.0f, 20.0f };
            draw_scanned_sprite(assets, TEX_ENEMY_SCARAB, e->anim_time, 6.0f, e->shielded, e->facing, dst, tint);
            if (e->shielded) {
                int sh_x = (e->facing < 0) ? (int)(sx - 3.0f) : (int)(sx + e->body.w + 1.0f);
                DrawRectangle(sh_x, (int)sy, 3, (int)e->body.h, (Color){ 80, 245, 255, 235 });
            }
        } else if (e->kind == ENEMY_ALIEN && assets_has_texture(assets, TEX_ENEMY_ALIEN_RUN)) {
            TextureAssetId tid = e->body.on_ground ? TEX_ENEMY_ALIEN_RUN : TEX_ENEMY_ALIEN_JUMP;
            int pad = assets_get_bottom_pad(assets, TEX_ENEMY_ALIEN_IDLE);
            Rectangle dst = { floorf(sx - 8.0f), floorf(sy + e->body.h - 32.0f + (float)pad), 32.0f, 32.0f };
            draw_scanned_sprite(assets, tid, e->anim_time, 10.0f, false, e->facing, dst, tint);
        } else if (assets_has_texture(assets, TEX_ENEMY_SPIDER)) {
            Rectangle dst = { floorf(sx - 2.0f), floorf(sy - 3.0f), 20.0f, 20.0f };
            draw_scanned_sprite(assets, TEX_ENEMY_SPIDER, e->anim_time, 6.0f, false, e->facing, dst, tint);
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

    render_boss(&pool->boss, assets, cam_pos);
}
'@

# ------------------------------------------------------------------------------
# 5. src/core/game_state.c & src/core/app.c (waits for death anim, clears shake cleanly)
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
        target_x = (float)(gs->level.boss_door_x * gs->level.tile_size);
        target_y = max_y;
    } else if (p->dead) {
        /* Hold camera steadily centered on the player during death animation */
        target_x = p->body.x - (float)LUMPER_VIRTUAL_WIDTH * 0.5f;
        target_y = p->body.y - (float)LUMPER_VIRTUAL_HEIGHT * 0.5f;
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
        if (input_is_pressed(in, INPUT_PAUSE) && !gs->players[0].dead) {
            gs->pause_menu_open = true;
            menu_pause_reset(&gs->pause_menu);
            audio_play_sfx(gs->audio, SFX_UI_PAUSE_OPEN);
            input_trigger_rumble(in, 0.20f, 0.20f, 0.05f);
        }
    } else {
        menu_pause_update(gs, in, renderer, dt);
        if (gs->screen != SCREEN_PLAYING || gs->quit_requested) {
            renderer_reset_shake(renderer);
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

    bool accept_p1 = (!gs->pause_menu_open && !gs->players[0].dead);
    int active_players = online ? 2 : 1;

    if (accept_p1 && IsKeyPressed(KEY_F7) && gs->level.boss_door_x > 0 && !gs->level.boss_door_locked) {
        gs->players[0].body.x = (float)((gs->level.boss_door_x - 2) * LUMPER_TILE_SIZE);
        gs->players[0].body.y = 13.0f * (float)LUMPER_TILE_SIZE;
        gs->players[0].body.vx = 0.0f;
        gs->players[0].body.vy = 0.0f;
        snap_camera_to_player(gs);
    }

    /* F6 triggers full Player Death Animation for quick testing */
    if (accept_p1 && IsKeyPressed(KEY_F6)) {
        player_kill(&gs->players[0], &gs->projectiles, gs->audio, renderer, in);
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

    if (!gs->players[0].dead && (gs->players[0].reached_goal || (accept_p1 && IsKeyPressed(KEY_F5)))) {
        renderer_reset_shake(renderer);
        audio_play_sfx(gs->audio, SFX_STAGE_CLEAR);
        game_state_enter_screen(gs, SCREEN_LEVEL_CLEAR);
        return;
    }

    /* Wait until the 1.15s Player Death Animation completes before showing Game Over */
    if (player_death_anim_done(&gs->players[0])) {
        renderer_reset_shake(renderer);
        input_trigger_rumble(in, 0.0f, 0.0f, 0.0f);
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

    if (gs->screen_timer >= 0.25f) {
        if (input_is_pressed(in, INPUT_CANCEL)) {
            audio_play_sfx(gs->audio, SFX_UI_CANCEL);
            game_state_enter_screen(gs, SCREEN_START_MENU);
            return;
        }
        if (input_is_pressed(in, INPUT_CONFIRM)) {
            audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
            if (gs->gameover_selected == 0) {
                game_state_start_campaign(gs, gs->session_mode, gs->current_level);
            } else {
                game_state_enter_screen(gs, SCREEN_START_MENU);
            }
        }
    }
}

static void render_game_over(const GameState *gs, const InputState *in) {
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

    const char *hint = (in->active_device == INPUT_DEVICE_KEYBOARD)
                           ? "[Enter/Z] Confirm   [Esc] Title"
                           : "[A] Confirm   [B] Title";
    int htw = assets_measure_text(gs->assets, hint, 9);
    assets_draw_text(gs->assets, hint, (LUMPER_VIRTUAL_WIDTH - htw) / 2, 212, 9, LIGHTGRAY);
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
            render_game_over(gs, in);
            break;
        case SCREEN_CREDITS:
            scene_credits_render(gs, in);
            break;
        default:
            break;
    }
}
'@

Write-ProjectFile "src/core/app.c" @'
#include "core/app.h"
#include "core/config.h"

#include <raylib.h>
#include <string.h>

bool app_init(App *app) {
    memset(app, 0, sizeof(*app));

    SetConfigFlags(FLAG_WINDOW_RESIZABLE | FLAG_VSYNC_HINT);
    InitWindow(LUMPER_WINDOW_WIDTH, LUMPER_WINDOW_HEIGHT, LUMPER_GAME_TITLE);
    if (!IsWindowReady()) {
        return false;
    }

    SetExitKey(KEY_NULL);
    SetTargetFPS(0);

    if (!renderer_init(&app->renderer, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT)) {
        CloseWindow();
        return false;
    }

    assets_init(&app->assets);
    audio_init(&app->audio);
    shaders_init(&app->shaders);
    input_init(&app->input);
    game_state_init(&app->game, &app->assets, &app->audio, &app->shaders);

    app->running = true;
    return true;
}

void app_run(App *app) {
    while (app->running && !WindowShouldClose()) {
        float frame_dt = GetFrameTime();
        if (frame_dt > LUMPER_MAX_FRAME_DT) {
            frame_dt = LUMPER_MAX_FRAME_DT;
        }

        if (IsKeyPressed(KEY_F2)) {
            renderer_toggle_integer_scaling(&app->renderer);
        }
        if (IsKeyPressed(KEY_F11) || (IsKeyDown(KEY_LEFT_ALT) && IsKeyPressed(KEY_ENTER))) {
            ToggleBorderlessWindowed();
        }

        input_poll_hardware(&app->input);

        app->accumulator += (double)frame_dt;
        while (app->accumulator >= (double)LUMPER_FIXED_DT) {
            input_step_tick(&app->input);
            game_state_update(&app->game, &app->input, &app->renderer, LUMPER_FIXED_DT);
            if (app->game.quit_requested) {
                app->running = false;
                break;
            }
            app->accumulator -= (double)LUMPER_FIXED_DT;
        }

        if (!app->running) {
            break;
        }

        /* Never allow camera shake to bleed into menus or Game Over */
        if (app->game.screen != SCREEN_PLAYING) {
            renderer_reset_shake(&app->renderer);
        }

        shaders_update(&app->shaders, frame_dt);
        renderer_update(&app->renderer, frame_dt);
        renderer_begin_canvas(&app->renderer, (Color){ 10, 14, 24, 255 });
        game_state_render(&app->game, &app->input, &app->renderer);
        renderer_end_canvas(&app->renderer);
        renderer_present(&app->renderer, shaders_get_post_shader(&app->shaders));
    }
}

void app_shutdown(App *app) {
    shaders_shutdown(&app->shaders);
    audio_shutdown(&app->audio);
    assets_shutdown(&app->assets);
    renderer_shutdown(&app->renderer);
    CloseWindow();
}
'@

Write-Host "`nPhase 5.1 fixes & Player Death Animation deployed! Rebuild and run 'lumper' in CLion." -ForegroundColor Green