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

Write-Host "Applying Lumper Phase 4.1 (Hit-Stop Impact Freeze, Snappy Enemy HP & Flashing Kill Callouts)..." -ForegroundColor Yellow

# ------------------------------------------------------------------------------
# 1. src/render/shaders.h
# ------------------------------------------------------------------------------
Write-ProjectFile "src/render/shaders.h" @'
#ifndef LUMPER_SHADERS_H
#define LUMPER_SHADERS_H

#include <raylib.h>
#include <stdbool.h>

typedef struct ShaderSystem {
    Shader hit_frame;
    bool loaded;

    int loc_invert;
    int loc_chroma;
    int loc_flash;
    int loc_center;
    int loc_resolution;

    /* Active impact & hit-stop timers */
    float invert_timer;
    float chroma_timer;
    float chroma_duration;
    float chroma_strength;
    float flash_timer;
    float flash_duration;
    float hitstop_timer;
    Vector2 impact_uv;
} ShaderSystem;

bool shaders_init(ShaderSystem *s);
void shaders_shutdown(ShaderSystem *s);
void shaders_reset(ShaderSystem *s);

/* Trigger full-screen impact inversion, radial chromatic burst, and combat hit-stop */
void shaders_trigger_hit_frame(ShaderSystem *s,
                               Vector2 virtual_pos,
                               float strength,
                               bool include_invert,
                               float hitstop_sec);

void shaders_update(ShaderSystem *s, float dt);
bool shaders_in_hitstop(const ShaderSystem *s);

const Shader *shaders_get_post_shader(const ShaderSystem *s);

#endif /* LUMPER_SHADERS_H */
'@

# ------------------------------------------------------------------------------
# 2. src/render/shaders.c
# ------------------------------------------------------------------------------
Write-ProjectFile "src/render/shaders.c" @'
#include "render/shaders.h"
#include "core/config.h"

#include <stddef.h>
#include <string.h>

bool shaders_init(ShaderSystem *s) {
    memset(s, 0, sizeof(*s));
    s->impact_uv = (Vector2){ 0.5f, 0.5f };

    if (!FileExists("assets/shaders/hit_frame.fs")) {
        return false;
    }

    s->hit_frame = LoadShader(NULL, "assets/shaders/hit_frame.fs");
    if (s->hit_frame.id == 0) {
        return false;
    }

    s->loaded         = true;
    s->loc_invert     = GetShaderLocation(s->hit_frame, "u_invert");
    s->loc_chroma     = GetShaderLocation(s->hit_frame, "u_chroma");
    s->loc_flash      = GetShaderLocation(s->hit_frame, "u_flash");
    s->loc_center     = GetShaderLocation(s->hit_frame, "u_center");
    s->loc_resolution = GetShaderLocation(s->hit_frame, "u_resolution");

    float res[2] = { (float)LUMPER_VIRTUAL_WIDTH, (float)LUMPER_VIRTUAL_HEIGHT };
    if (s->loc_resolution >= 0) {
        SetShaderValue(s->hit_frame, s->loc_resolution, res, SHADER_UNIFORM_VEC2);
    }
    return true;
}

void shaders_shutdown(ShaderSystem *s) {
    if (s->loaded && s->hit_frame.id > 0) {
        UnloadShader(s->hit_frame);
        s->hit_frame.id = 0;
        s->loaded = false;
    }
}

void shaders_reset(ShaderSystem *s) {
    s->invert_timer = 0.0f;
    s->chroma_timer = 0.0f;
    s->chroma_duration = 0.0f;
    s->chroma_strength = 0.0f;
    s->flash_timer = 0.0f;
    s->flash_duration = 0.0f;
    s->hitstop_timer = 0.0f;
}

void shaders_trigger_hit_frame(ShaderSystem *s,
                               Vector2 virtual_pos,
                               float strength,
                               bool include_invert,
                               float hitstop_sec) {
    if (!s) return;

    float ux = virtual_pos.x / (float)LUMPER_VIRTUAL_WIDTH;
    float uy = 1.0f - (virtual_pos.y / (float)LUMPER_VIRTUAL_HEIGHT);
    if (ux < 0.05f) ux = 0.05f;
    if (ux > 0.95f) ux = 0.95f;
    if (uy < 0.05f) uy = 0.05f;
    if (uy > 0.95f) uy = 0.95f;
    s->impact_uv = (Vector2){ ux, uy };

    if (include_invert) {
        /* ~3 crisp frames (48ms) of stark impact inversion inside the hit-stop window */
        if (s->invert_timer < 0.048f) {
            s->invert_timer = 0.048f;
        }
    }

    float c_dur = 0.28f * strength;
    if (c_dur > s->chroma_timer) {
        s->chroma_timer = c_dur;
        s->chroma_duration = c_dur;
    }
    if (strength > s->chroma_strength) {
        s->chroma_strength = strength;
    }

    float f_dur = 0.090f * strength;
    if (f_dur > s->flash_timer) {
        s->flash_timer = f_dur;
        s->flash_duration = f_dur;
    }

    if (hitstop_sec > s->hitstop_timer) {
        s->hitstop_timer = hitstop_sec;
    }
}

void shaders_update(ShaderSystem *s, float dt) {
    if (!s) return;

    if (s->invert_timer > 0.0f) {
        s->invert_timer -= dt;
        if (s->invert_timer < 0.0f) s->invert_timer = 0.0f;
    }
    if (s->chroma_timer > 0.0f) {
        s->chroma_timer -= dt;
        if (s->chroma_timer <= 0.0f) {
            s->chroma_timer = 0.0f;
            s->chroma_strength = 0.0f;
        }
    }
    if (s->flash_timer > 0.0f) {
        s->flash_timer -= dt;
        if (s->flash_timer < 0.0f) s->flash_timer = 0.0f;
    }
    if (s->hitstop_timer > 0.0f) {
        s->hitstop_timer -= dt;
        if (s->hitstop_timer < 0.0f) s->hitstop_timer = 0.0f;
    }

    if (!s->loaded) return;

    float inv_val = (s->invert_timer > 0.0f) ? 1.0f : 0.0f;
    float chr_val = 0.0f;
    if (s->chroma_timer > 0.0f && s->chroma_duration > 0.0f) {
        float t = s->chroma_timer / s->chroma_duration;
        chr_val = t * t * s->chroma_strength;
    }
    float fls_val = 0.0f;
    if (s->flash_timer > 0.0f && s->flash_duration > 0.0f) {
        fls_val = s->flash_timer / s->flash_duration;
    }

    float center[2] = { s->impact_uv.x, s->impact_uv.y };
    if (s->loc_invert >= 0) SetShaderValue(s->hit_frame, s->loc_invert, &inv_val, SHADER_UNIFORM_FLOAT);
    if (s->loc_chroma >= 0) SetShaderValue(s->hit_frame, s->loc_chroma, &chr_val, SHADER_UNIFORM_FLOAT);
    if (s->loc_flash  >= 0) SetShaderValue(s->hit_frame, s->loc_flash,  &fls_val, SHADER_UNIFORM_FLOAT);
    if (s->loc_center >= 0) SetShaderValue(s->hit_frame, s->loc_center, center,   SHADER_UNIFORM_VEC2);
}

bool shaders_in_hitstop(const ShaderSystem *s) {
    return (s != NULL && s->hitstop_timer > 0.0f);
}

const Shader *shaders_get_post_shader(const ShaderSystem *s) {
    if (!s || !s->loaded) return NULL;
    if (s->invert_timer > 0.0f || s->chroma_timer > 0.0f || s->flash_timer > 0.0f) {
        return &s->hit_frame;
    }
    return NULL;
}
'@

# ------------------------------------------------------------------------------
# 3. src/entities/projectile.h (adds Flashing Arcade Callout Pop-Text Pool)
# ------------------------------------------------------------------------------
Write-ProjectFile "src/entities/projectile.h" @'
#ifndef LUMPER_PROJECTILE_H
#define LUMPER_PROJECTILE_H

#include "core/assets.h"
#include "levels/level.h"

#include <raylib.h>
#include <stdbool.h>

#define MAX_PROJECTILES 64
#define MAX_VFX_BURSTS  48
#define MAX_POP_TEXTS   24

typedef enum ProjectileKind {
    PROJ_PLAYER_PELLET = 0,
    PROJ_PLAYER_CHARGE1,
    PROJ_PLAYER_CHARGE2,
    PROJ_ENEMY_ORB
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
    int owner_slot; /* 0/1 for players, -1 for enemies */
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

# ------------------------------------------------------------------------------
# 4. src/entities/projectile.c (fixed TEX_VFX_BULLET_IMPACTS + flashing callouts)
# ------------------------------------------------------------------------------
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
                    p->life = 1.10f;
                    p->piercing_on_kill = true;
                    break;
                case PROJ_PLAYER_CHARGE1:
                    p->w = 14.0f;
                    p->h = 8.0f;
                    p->damage = 3;
                    p->life = 0.95f;
                    break;
                case PROJ_ENEMY_ORB:
                    p->w = 7.0f;
                    p->h = 7.0f;
                    p->damage = 3;
                    p->life = 2.20f;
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
        slot = 0; /* Recycle oldest slot if full */
    }

    PopText *pt = &pool->popups[slot];
    memset(pt, 0, sizeof(*pt));
    pt->active = true;
    strncpy(pt->text, text, sizeof(pt->text) - 1);
    pt->x = x;
    pt->y = y;
    pt->vy = heavy ? -46.0f : -34.0f;
    pt->timer = 0.0f;
    pt->duration = heavy ? 0.82f : 0.62f;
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
        pt->vy *= 0.90f; /* Crisp upward pop then hover */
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
                frames = 11; fw = 32; fh = 32; draw_sz = 38.0f;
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

    /* 3. Flashing Arcade Kill Callout Texts ("BOOM!", "DAMN!", "DOWN!", "KILL!") */
    static const Color k_heavy_flash[4] = {
        { 255, 230,  60, 255 }, /* Electric Gold */
        { 255, 255, 255, 255 }, /* Pure White */
        {  72, 245, 255, 255 }, /* Neon Cyan */
        { 255,  72, 115, 255 }  /* Arcade Crimson */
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
        /* Tiny impact jitter during the first 120ms for extra arcade punch */
        int jx = (pt->heavy && pt->timer < 0.12f) ? GetRandomValue(-1, 1) : 0;
        int jy = (pt->heavy && pt->timer < 0.12f) ? GetRandomValue(-1, 1) : 0;
        int px = (int)floorf(pt->x - cam_pos.x) - tw / 2 + jx;
        int py = (int)floorf(pt->y - cam_pos.y) + jy;

        Color fg = pt->heavy
                       ? k_heavy_flash[((int)(pt->timer * 26.0f)) % 4]
                       : k_light_flash[((int)(pt->timer * 20.0f)) % 2];
        Color outline = Fade(BLACK, alpha);
        Color main_col = Fade(fg, alpha);

        /* Crisp 1px pixel outline */
        assets_draw_text(assets, pt->text, px - 1, py,     font_sz, outline);
        assets_draw_text(assets, pt->text, px + 1, py,     font_sz, outline);
        assets_draw_text(assets, pt->text, px,     py - 1, font_sz, outline);
        assets_draw_text(assets, pt->text, px,     py + 1, font_sz, outline);
        assets_draw_text(assets, pt->text, px,     py,     font_sz, main_col);
    }
}
'@

# ------------------------------------------------------------------------------
# 5. src/entities/enemy.c (1-HP Wasps, 3-HP Spiders, Hit-Stop & Callouts)
# ------------------------------------------------------------------------------
Write-ProjectFile "src/entities/enemy.c" @'
#include "entities/enemy.h"

#include <math.h>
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
            e->fire_timer = 1.8f + (float)(i % 3) * 0.5f;

            if (kind == ENEMY_ARMOR_MECH) {
                /* Ground small fry: 3 pellets or 1 charged shot */
                e->body.w = 16.0f;
                e->body.h = 16.0f;
                e->hp = 3;
                e->max_hp = 3;
            } else {
                /* Flying small fry: 1-shot pop */
                e->body.w = 14.0f;
                e->body.h = 12.0f;
                e->hp = 1;
                e->max_hp = 1;
            }
            return;
        }
    }
}

void enemy_pool_init(EnemyPool *pool) {
    memset(pool, 0, sizeof(*pool));
}

void enemy_pool_populate_level(EnemyPool *pool, const Level *lvl) {
    enemy_pool_init(pool);

    switch (lvl->id) {
        case 1: /* Outpost Perimeter */
            spawn_enemy(pool, ENEMY_ARMOR_MECH, 13, 14, 36.0f);
            spawn_enemy(pool, ENEMY_WASP,       24, 12, 48.0f);
            spawn_enemy(pool, ENEMY_ARMOR_MECH, 31, 14, 28.0f);
            spawn_enemy(pool, ENEMY_WASP,       45,  6, 44.0f);
            spawn_enemy(pool, ENEMY_ARMOR_MECH, 48,  7, 32.0f);
            spawn_enemy(pool, ENEMY_WASP,       64, 11, 48.0f);
            spawn_enemy(pool, ENEMY_ARMOR_MECH, 70, 13, 40.0f);
            break;
        case 2: /* Iron Foundry */
            spawn_enemy(pool, ENEMY_WASP,       16, 11, 48.0f);
            spawn_enemy(pool, ENEMY_ARMOR_MECH, 27, 13, 36.0f);
            spawn_enemy(pool, ENEMY_WASP,       42,  8, 42.0f);
            spawn_enemy(pool, ENEMY_ARMOR_MECH, 44,  9, 32.0f);
            spawn_enemy(pool, ENEMY_WASP,       55,  8, 52.0f);
            spawn_enemy(pool, ENEMY_ARMOR_MECH, 67, 12, 34.0f);
            break;
        case 3: /* Cryo-Bio Lab */
            spawn_enemy(pool, ENEMY_ARMOR_MECH, 19, 10, 28.0f);
            spawn_enemy(pool, ENEMY_WASP,       32,  5, 48.0f);
            spawn_enemy(pool, ENEMY_ARMOR_MECH, 34,  6, 32.0f);
            spawn_enemy(pool, ENEMY_WASP,       45,  7, 46.0f);
            spawn_enemy(pool, ENEMY_ARMOR_MECH, 61, 13, 30.0f);
            spawn_enemy(pool, ENEMY_WASP,       70, 10, 44.0f);
            break;
        case 4: /* Subterranean Bore */
            spawn_enemy(pool, ENEMY_ARMOR_MECH, 11, 13, 28.0f);
            spawn_enemy(pool, ENEMY_WASP,       24, 10, 50.0f);
            spawn_enemy(pool, ENEMY_WASP,       36,  8, 48.0f);
            spawn_enemy(pool, ENEMY_ARMOR_MECH, 48, 12, 26.0f);
            spawn_enemy(pool, ENEMY_WASP,       62,  9, 46.0f);
            spawn_enemy(pool, ENEMY_ARMOR_MECH, 69, 12, 36.0f);
            break;
        case 5: /* Lumper Citadel */
        default:
            spawn_enemy(pool, ENEMY_WASP,       16, 10, 44.0f);
            spawn_enemy(pool, ENEMY_WASP,       26,  7, 40.0f);
            spawn_enemy(pool, ENEMY_WASP,       39,  8, 46.0f);
            spawn_enemy(pool, ENEMY_ARMOR_MECH, 56,  7, 32.0f);
            spawn_enemy(pool, ENEMY_WASP,       66, 11, 48.0f);
            spawn_enemy(pool, ENEMY_ARMOR_MECH, 70, 13, 40.0f);
            break;
    }
}

void enemy_pool_update(EnemyPool *pool,
                       const Level *lvl,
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
    /* 1. Enemy Orbs vs Players */
    for (int i = 0; i < MAX_PROJECTILES; ++i) {
        Projectile *pr = &proj->items[i];
        if (!pr->active || pr->kind != PROJ_ENEMY_ORB) continue;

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

    /* 2. Update Each Enemy & Resolve Player Shots */
    for (int i = 0; i < MAX_ENEMIES; ++i) {
        Enemy *e = &pool->items[i];
        if (!e->active) continue;

        e->anim_time += dt;
        if (e->hit_flash_timer > 0.0f) {
            e->hit_flash_timer -= dt;
        }

        const Player *target = &players[0];
        float best_dist = fabsf(players[0].body.x - e->body.x);
        for (int p = 1; p < active_players; ++p) {
            if (players[p].dead) continue;
            float d = fabsf(players[p].body.x - e->body.x);
            if (d < best_dist) {
                best_dist = d;
                target = &players[p];
            }
        }

        if (e->kind == ENEMY_WASP) {
            e->body.vx = (float)e->facing * 46.0f;
            e->body.x += e->body.vx * dt;
            e->body.y = e->home_y + sinf(e->anim_time * 3.4f) * 10.0f;
            if (e->body.x < e->home_x - e->patrol_span) {
                e->body.x = e->home_x - e->patrol_span;
                e->facing = 1;
            } else if (e->body.x > e->home_x + e->patrol_span) {
                e->body.x = e->home_x + e->patrol_span;
                e->facing = -1;
            }
        } else {
            e->body.vx = (float)e->facing * 26.0f;
            e->body.vy += 800.0f * dt;
            if (e->body.vy > 320.0f) e->body.vy = 320.0f;
            physics_move_and_collide(&e->body, lvl, dt);

            if (e->body.on_wall_left || e->body.x < e->home_x - e->patrol_span) {
                e->facing = 1;
            } else if (e->body.on_wall_right || e->body.x > e->home_x + e->patrol_span) {
                e->facing = -1;
            }
        }

        /* Ranged Attack when on-screen near a player */
        e->fire_timer -= dt;
        if (e->fire_timer <= 0.0f && best_dist < 210.0f && !target->dead) {
            float ex = e->body.x + e->body.w * 0.5f;
            float ey = e->body.y + e->body.h * 0.5f;
            float tx = target->body.x + target->body.w * 0.5f;
            float ty = target->body.y + target->body.h * 0.5f;
            float dx = tx - ex;
            float dy = ty - ey;
            float len = sqrtf(dx * dx + dy * dy);
            if (len > 1.0f) {
                float spd = (e->kind == ENEMY_WASP) ? 130.0f : 145.0f;
                projectile_spawn(proj, PROJ_ENEMY_ORB, -1, ex, ey, (dx / len) * spd, (dy / len) * spd);
                audio_play_sfx_pitch(audio, SFX_ENEMY_SHOT, 1.0f, 0.42f);
            }
            e->fire_timer = (e->kind == ENEMY_WASP) ? 2.6f : 3.0f;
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

            e->hp -= pr->damage;
            e->hit_flash_timer = 0.085f;
            int hit_dir = (pr->vx >= 0.0f) ? 1 : -1;
            float hx = e->body.x + e->body.w * 0.5f;
            float hy = e->body.y + e->body.h * 0.5f;
            Vector2 hit_screen = { hx - cam_pos.x, hy - cam_pos.y };

            bool killed = (e->hp <= 0);
            bool charge2 = (pr->kind == PROJ_PLAYER_CHARGE2);
            bool charge1 = (pr->kind == PROJ_PLAYER_CHARGE1);

            if (charge2) {
                /* FULL-SCREEN HIT-FRAME INVERSION + CRISP IMPACT FREEZE (HIT-STOP) */
                float freeze = online_mode ? 0.055f : 0.095f;
                shaders_trigger_hit_frame(shaders, hit_screen, 1.15f, true, freeze);
                audio_play_sfx_pitch(audio, SFX_HIT_FRAME_HEAVY, 0.94f, 0.95f);
                renderer_add_shake(renderer, 6.0f, 0.22f);
                input_trigger_rumble(p1_in, 0.88f, 0.92f, 0.16f);
                vfx_spawn(proj, VFX_SPARKS, hx, hy, hit_dir);
            } else if (charge1) {
                audio_play_sfx_pitch(audio, SFX_HIT_CONFIRM, 0.95f, 0.80f);
                renderer_add_shake(renderer, 2.5f, 0.10f);
                input_trigger_rumble(p1_in, 0.35f, 0.50f, 0.08f);
                vfx_spawn(proj, VFX_SPARKS, hx, hy, hit_dir);
                if (killed) {
                    float freeze = online_mode ? 0.030f : 0.048f;
                    shaders_trigger_hit_frame(shaders, hit_screen, 0.72f, false, freeze);
                }
            } else {
                audio_play_sfx_pitch(audio, SFX_HIT_CONFIRM, 1.25f, 0.52f);
                vfx_spawn(proj, VFX_IMPACT, pr->x + pr->w * 0.5f, pr->y + pr->h * 0.5f, hit_dir);
            }

            if (killed) {
                bool big = (e->kind == ENEMY_ARMOR_MECH || charge2);
                vfx_spawn(proj, big ? VFX_EXPLOSION_BIG : VFX_EXPLOSION_SMALL, hx, hy, hit_dir);
                audio_play_sfx(audio, big ? SFX_EXPLOSION_BIG : SFX_EXPLOSION_SMALL);

                /* Flashing Arcade Callout Text above enemies destroyed by a Charged Blast */
                if (charge2 || charge1) {
                    pop_text_spawn(proj, pick_kill_callout(), hx, e->body.y - 10.0f, charge2);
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
}

void enemy_pool_render(const EnemyPool *pool, const Assets *assets, Vector2 cam_pos) {
    for (int i = 0; i < MAX_ENEMIES; ++i) {
        const Enemy *e = &pool->items[i];
        if (!e->active) continue;

        float sx = e->body.x - cam_pos.x;
        float sy = e->body.y - cam_pos.y;
        if (sx < -32.0f || sx > (float)(LUMPER_VIRTUAL_WIDTH + 32)) continue;

        Color tint = (e->hit_flash_timer > 0.0f) ? WHITE : (Color){ 255, 225, 225, 255 };

        if (e->kind == ENEMY_WASP) {
            if (assets_has_texture(assets, TEX_ENEMY_WASP)) {
                Texture2D tex = assets_get_texture(assets, TEX_ENEMY_WASP);
                int f = ((int)(e->anim_time * 16.0f)) % 8;
                Rectangle src = { (float)(f * 16), 0.0f, (e->facing < 0) ? -16.0f : 16.0f, 16.0f };
                Rectangle dst = { floorf(sx - 1.0f), floorf(sy - 2.0f), 16.0f, 16.0f };
                DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
            } else {
                DrawRectangle((int)sx, (int)sy, (int)e->body.w, (int)e->body.h, ORANGE);
            }
        } else {
            if (assets_has_texture(assets, TEX_ENEMY_SPIDER)) {
                Texture2D tex = assets_get_texture(assets, TEX_ENEMY_SPIDER);
                int f = ((int)(e->anim_time * 9.0f)) % 4;
                Rectangle src = { (float)(f * 16), 0.0f, (e->facing < 0) ? -16.0f : 16.0f, 16.0f };
                Rectangle dst = { floorf(sx - 2.0f), floorf(sy - 3.0f), 20.0f, 20.0f };
                DrawTexturePro(tex, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, tint);
            } else {
                DrawRectangle((int)sx, (int)sy, (int)e->body.w, (int)e->body.h, RED);
            }
        }

        if (e->hp < e->max_hp && e->max_hp > 1) {
            int bw = 16;
            int bx = (int)floorf(sx + (e->body.w - (float)bw) * 0.5f);
            int by = (int)floorf(sy - 6.0f);
            int fill = (e->hp * bw) / e->max_hp;
            DrawRectangle(bx - 1, by - 1, bw + 2, 4, (Color){ 8, 12, 20, 220 });
            DrawRectangle(bx, by, fill, 2, (e->kind == ENEMY_ARMOR_MECH) ? GOLD : (Color){ 255, 80, 95, 255 });
        }
    }
}
'@

# ------------------------------------------------------------------------------
# 6. src/core/game_state.c (cleanly honors combat hit-stop pause on heavy impact)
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
    float lookahead = (float)p->facing * 36.0f;
    float target_x = p->body.x + lookahead - (float)LUMPER_VIRTUAL_WIDTH * 0.45f;
    float target_y = p->body.y - (float)LUMPER_VIRTUAL_HEIGHT * 0.54f;

    float max_x = level_pixel_width(&gs->level) - (float)LUMPER_VIRTUAL_WIDTH;
    float max_y = level_pixel_height(&gs->level) - (float)LUMPER_VIRTUAL_HEIGHT;
    if (max_x < 0.0f) max_x = 0.0f;
    if (max_y < 0.0f) max_y = 0.0f;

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

/* Phase 4 Co-op P2 Preview AI (replaced by ENet peer packets in Phase 6) */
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

    if (gs->world_tick % 45 == 0) {
        bot_in.tick_mask |= INPUT_SHOOT;
        bot_in.tick_pressed |= INPUT_SHOOT;
    }

    if (fabsf(p1->body.x - p2->body.x) > 300.0f) {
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

    /* Online mode NEVER freezes simulation while Pause Menu is open */
    gs->sim_paused = (gs->pause_menu_open && !online);
    if (gs->sim_paused) {
        return;
    }

    /* Crisp combat impact freeze (hit-stop) during charged hit-frame */
    if (shaders_in_hitstop(gs->shaders)) {
        return;
    }

    gs->world_tick++;
    gs->stage_time_sec += dt;

    bool accept_p1 = !gs->pause_menu_open;
    int active_players = online ? 2 : 1;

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

    int bw = 296;
    int bh = 118;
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

Write-Host "`nPhase 4.1 applied! Rebuild and run 'lumper' in CLion." -ForegroundColor Green
