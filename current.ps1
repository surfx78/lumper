# apply_phase_6c2.ps1
# Run from: C:\Users\microsoft\CLionProjects\lumper
$ErrorActionPreference = "Stop"

if (-not (Test-Path "CMakeLists.txt") -or -not (Test-Path "src/entities/player.c")) {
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

Write-Host "Applying Lumper Phase 6C-2: Co-op Auto-Revive & Mid-Game Disconnect Recovery..." -ForegroundColor Cyan

# 1. src/entities/player.h
Write-Utf8File "src/entities/player.h" @'
#ifndef LUMPER_PLAYER_H
#define LUMPER_PLAYER_H

#include "audio/audio.h"
#include "core/assets.h"
#include "entities/projectile.h"
#include "input/input.h"
#include "levels/level.h"
#include "net/net.h"
#include "physics/physics.h"
#include "render/renderer.h"

#include <raylib.h>
#include <stdbool.h>
#include <stdint.h>

#define PLAYER_MAX_AFTERIMAGES 6
#define PLAYER_MAX_DUST        12
#define PLAYER_DEATH_ORBS      16
#define PLAYER_DEATH_DURATION  1.15f
#define PLAYER_COOP_REVIVE_SEC 6.00f
#define PLAYER_REVIVE_INVULN   2.00f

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
float player_revive_remaining(const Player *p);
bool player_revive(Player *fallen,
                   const Player *survivor,
                   const Level *lvl,
                   ProjectilePool *proj,
                   const AudioSystem *audio);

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

/* Client-side snapshot application & local trail/death visuals */
void player_pack_net_snap(const Player *p, NetPlayerSnap *out);
void player_apply_net_snap(Player *p, const NetPlayerSnap *snap, const AudioSystem *audio);
void player_update_client_visuals(Player *p, float dt);

void player_render(const Player *p, const Assets *assets, Vector2 cam_pos);

#endif /* LUMPER_PLAYER_H */
'@

# 2. src/entities/player.c
Write-Utf8File "src/entities/player.c" @'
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

float player_revive_remaining(const Player *p) {
    if (!p || !p->dead || !p->death_fx_started) {
        return 0.0f;
    }
    if (p->death_timer < PLAYER_DEATH_DURATION) {
        return PLAYER_COOP_REVIVE_SEC;
    }
    float rem = (PLAYER_DEATH_DURATION + PLAYER_COOP_REVIVE_SEC) - p->death_timer;
    return (rem > 0.0f) ? rem : 0.0f;
}

bool player_revive(Player *fallen,
                   const Player *survivor,
                   const Level *lvl,
                   ProjectilePool *proj,
                   const AudioSystem *audio) {
    if (!fallen || !survivor || !lvl || !fallen->dead || survivor->dead) {
        return false;
    }

    float rx = survivor->body.x;
    float ry = survivor->body.y - 10.0f;

    /* Clamp inside locked boss arena if shutter is closed */
    if (lvl->boss_door_locked && lvl->boss_door_x > 0) {
        float min_x = (float)((lvl->boss_door_x + 1) * lvl->tile_size);
        if (rx < min_x) {
            rx = min_x;
        }
    }

    /* Fall back to survivor's exact Y if overhead tile is solid */
    float ts = (float)lvl->tile_size;
    int tx0 = (int)floorf(rx / ts);
    int tx1 = (int)floorf((rx + fallen->body.w - 1.0f) / ts);
    int ty0 = (int)floorf(ry / ts);
    if (level_is_solid(lvl, tx0, ty0) || level_is_solid(lvl, tx1, ty0)) {
        ry = survivor->body.y;
    }

    fallen->body.x = rx;
    fallen->body.y = ry;
    fallen->body.vx = 0.0f;
    fallen->body.vy = -65.0f;
    fallen->body.on_ground = false;
    fallen->body.touching_hazard = false;
    fallen->body.touching_goal = false;

    fallen->hp = (fallen->max_hp + 1) / 2;
    fallen->dead = false;
    fallen->death_fx_started = false;
    fallen->death_timer = 0.0f;
    fallen->invuln_timer = PLAYER_REVIVE_INVULN;
    fallen->hurt_lock_timer = 0.0f;
    fallen->is_dashing = false;
    fallen->is_air_dashing = false;
    fallen->air_dash_available = true;
    fallen->dash_jumping = false;
    fallen->wall_sliding = false;
    fallen->charge_time = 0.0f;
    fallen->charge_tier = 0;
    fallen->reached_goal = false;
    fallen->facing = survivor->facing;
    fallen->safe_pos = survivor->safe_pos;
    fallen->anim = PANIM_JUMP;

    for (int i = 0; i < PLAYER_DEATH_ORBS; ++i) {
        fallen->death_orbs[i].active = false;
    }

    float cx = fallen->body.x + fallen->body.w * 0.5f;
    float cy = fallen->body.y + fallen->body.h * 0.5f;
    if (proj) {
        vfx_spawn(proj, VFX_EXPLOSION_SMALL, cx, cy, fallen->facing);
        vfx_spawn(proj, VFX_SPARKS, cx, cy, fallen->facing);
        pop_text_spawn(proj, "REVIVED!", cx, fallen->body.y - 10.0f, true);
    }
    audio_play_sfx_pitch(audio, SFX_CHARGE_READY, 1.25f, 0.90f);
    audio_play_sfx_pitch(audio, SFX_PICKUP, 1.12f, 0.85f);
    return true;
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
        return;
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

    if (p->dead) {
        if (!p->death_fx_started) {
            player_kill(p, proj, audio, renderer, in);
        }
        p->death_timer += dt;
        p->anim_timer += dt;
        p->anim = PANIM_DEATH;

        if (p->death_timer >= 0.22f && p->death_timer < PLAYER_DEATH_DURATION) {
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

void player_pack_net_snap(const Player *p, NetPlayerSnap *out) {
    memset(out, 0, sizeof(*out));
    out->x = p->body.x;
    out->y = p->body.y;
    out->vx = p->body.vx;
    out->vy = p->body.vy;
    out->hp = (uint8_t)(p->hp < 0 ? 0 : (p->hp > 255 ? 255 : p->hp));
    out->max_hp = (uint8_t)(p->max_hp < 1 ? 1 : (p->max_hp > 255 ? 255 : p->max_hp));
    out->anim = (uint8_t)p->anim;
    out->charge_tier = (uint8_t)p->charge_tier;

    float cp = p->charge_time / PLAYER_CHARGE_T2_SEC;
    if (cp < 0.0f) cp = 0.0f;
    if (cp > 1.0f) cp = 1.0f;
    out->charge_pct_u8 = (uint8_t)(cp * 255.0f);

    uint8_t fl = 0u;
    if (p->facing > 0)             fl |= NET_PFLAG_FACING_RIGHT;
    if (p->dead)                   fl |= NET_PFLAG_DEAD;
    if (p->air_dash_available)     fl |= NET_PFLAG_AIR_DASH;
    if (p->wall_sliding)           fl |= NET_PFLAG_WALL_SLIDING;
    if (p->wall_slide_dir > 0)     fl |= NET_PFLAG_WALL_DIR_R;
    if (p->invuln_timer > 0.0f)    fl |= NET_PFLAG_INVULN;
    if (p->hurt_lock_timer > 0.0f) fl |= NET_PFLAG_HURT;
    if (p->is_dashing || p->dash_jumping) fl |= NET_PFLAG_DASHING;
    out->flags = fl;
    out->death_timer = p->death_timer;
}

void player_apply_net_snap(Player *p, const NetPlayerSnap *snap, const AudioSystem *audio) {
    bool was_dead = p->dead;
    int prev_hp = p->hp;
    int prev_tier = p->charge_tier;

    p->body.x = snap->x;
    p->body.y = snap->y;
    p->body.vx = snap->vx;
    p->body.vy = snap->vy;
    p->hp = (int)snap->hp;
    p->max_hp = (int)snap->max_hp;
    p->anim = (PlayerAnimState)snap->anim;
    p->charge_tier = (int)snap->charge_tier;
    p->charge_time = ((float)snap->charge_pct_u8 / 255.0f) * PLAYER_CHARGE_T2_SEC;

    p->facing             = (snap->flags & NET_PFLAG_FACING_RIGHT) ? 1 : -1;
    p->dead               = (snap->flags & NET_PFLAG_DEAD) != 0;
    p->air_dash_available = (snap->flags & NET_PFLAG_AIR_DASH) != 0;
    p->wall_sliding       = (snap->flags & NET_PFLAG_WALL_SLIDING) != 0;
    p->wall_slide_dir     = (snap->flags & NET_PFLAG_WALL_DIR_R) ? 1 : -1;
    p->is_dashing         = (snap->flags & NET_PFLAG_DASHING) != 0;
    p->hurt_lock_timer    = (snap->flags & NET_PFLAG_HURT) ? 0.10f : 0.0f;

    if (snap->flags & NET_PFLAG_INVULN) {
        if (p->invuln_timer <= 0.0f) p->invuln_timer = 0.50f;
    } else {
        p->invuln_timer = 0.0f;
    }

    if (p->dead && !was_dead) {
        p->death_fx_started = true;
        p->death_timer = snap->death_timer;
        spawn_death_orbs(p);
        audio_play_sfx(audio, SFX_EXPLOSION_BIG);
    } else if (!p->dead && was_dead) {
        p->death_fx_started = false;
        p->death_timer = 0.0f;
        for (int i = 0; i < PLAYER_DEATH_ORBS; ++i) {
            p->death_orbs[i].active = false;
        }
    } else if (p->dead) {
        p->death_timer = snap->death_timer;
    }

    if (!p->dead && p->hp < prev_hp) {
        audio_play_sfx(audio, SFX_PLAYER_HURT);
    }
    if (p->slot == 1 && prev_tier < 2 && p->charge_tier == 2) {
        audio_play_sfx_pitch(audio, SFX_CHARGE_READY, 1.05f, 0.72f);
    }
}

void player_update_client_visuals(Player *p, float dt) {
    p->anim_timer += dt;

    if (p->invuln_timer > 0.0f) {
        p->invuln_timer -= dt;
    }

    for (int i = 0; i < PLAYER_MAX_AFTERIMAGES; ++i) {
        if (p->ghosts[i].active) {
            p->ghosts[i].life -= dt;
            if (p->ghosts[i].life <= 0.0f) p->ghosts[i].active = false;
        }
    }

    if (!p->dead && p->is_dashing) {
        p->ghost_spawn_timer -= dt;
        if (p->ghost_spawn_timer <= 0.0f) {
            spawn_ghost(p);
            p->ghost_spawn_timer = 0.045f;
        }
    }

    if (p->dead && p->death_timer >= 0.22f && p->death_timer < PLAYER_DEATH_DURATION) {
        for (int i = 0; i < PLAYER_DEATH_ORBS; ++i) {
            if (p->death_orbs[i].active) {
                p->death_orbs[i].x += p->death_orbs[i].vx * dt;
                p->death_orbs[i].y += p->death_orbs[i].vy * dt;
            }
        }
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

    if (p->dead) {
        float sx = p->body.x - cam_pos.x;
        float sy = p->body.y - cam_pos.y;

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

        if (p->death_timer >= 0.22f && p->death_timer < PLAYER_DEATH_DURATION) {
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

# 3. src/core/game_state.h
Write-Utf8File "src/core/game_state.h" @'
#ifndef LUMPER_GAME_STATE_H
#define LUMPER_GAME_STATE_H

#include "audio/audio.h"
#include "core/assets.h"
#include "core/config.h"
#include "entities/enemy.h"
#include "entities/player.h"
#include "entities/projectile.h"
#include "input/input.h"
#include "levels/level.h"
#include "net/net.h"
#include "render/renderer.h"
#include "render/shaders.h"
#include "ui/hud.h"
#include "ui/menu_pause.h"
#include "ui/menu_start.h"
#include "ui/scene_credits.h"

#include <raylib.h>
#include <stdbool.h>
#include <stdint.h>

typedef enum GameScreen {
    SCREEN_START_MENU = 0,
    SCREEN_LOBBY,
    SCREEN_PLAYING,
    SCREEN_LEVEL_CLEAR,
    SCREEN_GAME_OVER,
    SCREEN_CREDITS
} GameScreen;

typedef enum GameSessionMode {
    SESSION_OFFLINE_SOLO = 0,
    SESSION_ONLINE_HOST,
    SESSION_ONLINE_CLIENT
} GameSessionMode;

typedef struct GameState {
    GameScreen screen;
    GameSessionMode session_mode;

    bool pause_menu_open;
    bool sim_paused;
    bool quit_requested;

    int current_level;
    uint64_t world_tick;
    float stage_time_sec;
    float screen_timer;
    int gameover_selected;

    /* Tracks previous P2 remote input mask on Host for crisp edge detection */
    uint16_t prev_remote_mask;

    /* Phase 6C-2: Mid-Game Disconnect Recovery UI */
    bool client_disconnected;
    int disconnect_selected;
    float disconnect_timer;
    float net_banner_timer;
    char net_banner_text[96];

    /* Non-owning handles to engine subsystems */
    const Assets *assets;
    const AudioSystem *audio;
    ShaderSystem *shaders;
    NetSession *net;

    /* Active Stage & Combat Entities */
    Level level;
    Player players[LUMPER_MAX_PLAYERS];
    ProjectilePool projectiles;
    EnemyPool enemies;
    Vector2 cam_pos;

    /* UI Substates */
    StartMenuState start_menu;
    LobbyState lobby;
    PauseMenuState pause_menu;
    CreditsState credits;
} GameState;

void game_state_init(GameState *gs,
                     const Assets *assets,
                     const AudioSystem *audio,
                     ShaderSystem *shaders,
                     NetSession *net);
bool game_state_is_online(const GameState *gs);
int game_state_local_slot(const GameState *gs);
const char *game_state_level_name(const GameState *gs);

void game_state_enter_screen(GameState *gs, GameScreen next_screen);
void game_state_start_campaign(GameState *gs, GameSessionMode mode, int level_id);
void game_state_restart_level(GameState *gs);

void game_state_update(GameState *gs, const InputState *in, Renderer *renderer, float dt);
void game_state_render(const GameState *gs, const InputState *in, const Renderer *renderer);

#endif /* LUMPER_GAME_STATE_H */
'@

# 4. src/core/game_state.c
Write-Utf8File "src/core/game_state.c" @'
#include "core/game_state.h"
#include "net/net_protocol.h"

#include <math.h>
#include <raylib.h>
#include <stdio.h>
#include <string.h>

int game_state_local_slot(const GameState *gs) {
    return (gs->session_mode == SESSION_ONLINE_CLIENT) ? 1 : 0;
}

static void snap_camera_to_local_player(GameState *gs) {
    int slot = game_state_local_slot(gs);
    const Player *p = &gs->players[slot];

    float max_x = level_pixel_width(&gs->level) - (float)LUMPER_VIRTUAL_WIDTH;
    float max_y = level_pixel_height(&gs->level) - (float)LUMPER_VIRTUAL_HEIGHT;
    if (max_x < 0.0f) max_x = 0.0f;
    if (max_y < 0.0f) max_y = 0.0f;

    float tx = p->body.x - (float)LUMPER_VIRTUAL_WIDTH * 0.42f;
    float ty = p->body.y - (float)LUMPER_VIRTUAL_HEIGHT * 0.55f;

    if (tx < 0.0f) tx = 0.0f;
    if (tx > max_x) tx = max_x;
    if (ty < 0.0f) ty = 0.0f;
    if (ty > max_y) ty = max_y;

    gs->cam_pos = (Vector2){ tx, ty };
}

static void update_camera(GameState *gs, float dt) {
    int slot = game_state_local_slot(gs);
    const Player *p = &gs->players[slot];

    /* If local player died in Co-op while teammate is still alive, watch teammate */
    if (game_state_is_online(gs) && player_death_anim_done(p) && !gs->players[1 - slot].dead) {
        p = &gs->players[1 - slot];
    }

    float max_x = level_pixel_width(&gs->level) - (float)LUMPER_VIRTUAL_WIDTH;
    float max_y = level_pixel_height(&gs->level) - (float)LUMPER_VIRTUAL_HEIGHT;
    if (max_x < 0.0f) max_x = 0.0f;
    if (max_y < 0.0f) max_y = 0.0f;

    float target_x, target_y;
    if (gs->level.boss_door_locked && gs->level.boss_door_x > 0) {
        target_x = (float)(gs->level.boss_door_x * gs->level.tile_size);
        target_y = max_y;
    } else if (p->dead) {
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

void game_state_init(GameState *gs,
                     const Assets *assets,
                     const AudioSystem *audio,
                     ShaderSystem *shaders,
                     NetSession *net) {
    memset(gs, 0, sizeof(*gs));
    gs->assets = assets;
    gs->audio = audio;
    gs->shaders = shaders;
    gs->net = net;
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
    if (next_screen == SCREEN_START_MENU && gs->net) {
        net_session_disconnect(gs->net);
        gs->session_mode = SESSION_OFFLINE_SOLO;
    }
    gs->screen = next_screen;
    gs->pause_menu_open = false;
    gs->sim_paused = false;
    gs->client_disconnected = false;
    gs->disconnect_selected = 0;
    gs->disconnect_timer = 0.0f;
    gs->screen_timer = 0.0f;
    gs->gameover_selected = 0;
    if (next_screen == SCREEN_START_MENU || next_screen == SCREEN_LOBBY) {
        gs->net_banner_timer = 0.0f;
        gs->net_banner_text[0] = '\0';
    }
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
    gs->net_banner_timer = 0.0f;
    gs->net_banner_text[0] = '\0';
    setup_current_level(gs);
    gs->screen = SCREEN_PLAYING;
}

void game_state_restart_level(GameState *gs) {
    setup_current_level(gs);
    if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
        net_session_host_launch_game(gs->net, gs->current_level);
    }
}

/* Phase 6C-2: Detect mid-game disconnects cleanly for both Host and Client */
static bool handle_midgame_disconnect(GameState *gs, const InputState *in, Renderer *renderer) {
    if (gs->session_mode == SESSION_ONLINE_HOST) {
        if (!gs->net || !gs->net->peer_connected) {
            gs->session_mode = SESSION_OFFLINE_SOLO;
            projectile_pool_set_net_broadcast(&gs->projectiles, NULL);
            if (gs->net) {
                net_session_disconnect(gs->net);
            }
            snprintf(gs->net_banner_text, sizeof(gs->net_banner_text),
                     "P2 DISCONNECTED - CONTINUING SOLO");
            gs->net_banner_timer = 5.5f;
            audio_play_sfx(gs->audio, SFX_UI_ERROR);
        }
        return false;
    }

    if (gs->session_mode == SESSION_ONLINE_CLIENT) {
        if (!gs->net || !gs->net->peer_connected) {
            if (!gs->client_disconnected) {
                gs->client_disconnected = true;
                gs->disconnect_selected = 0;
                gs->disconnect_timer = 0.0f;
                gs->pause_menu_open = false;
                gs->sim_paused = false;
                renderer_reset_shake(renderer);
                if (in) {
                    input_trigger_rumble(in, 0.0f, 0.0f, 0.0f);
                }
                audio_play_sfx(gs->audio, SFX_UI_ERROR);
            }
            return true;
        }
    }

    return false;
}

static void update_client_disconnect_modal(GameState *gs, const InputState *in, float dt) {
    gs->disconnect_timer += dt;

    if (input_is_pressed(in, INPUT_UP) || input_is_pressed(in, INPUT_DOWN)) {
        gs->disconnect_selected = 1 - gs->disconnect_selected;
        audio_play_sfx(gs->audio, SFX_UI_MOVE);
    }

    if (gs->disconnect_timer < 0.25f) {
        return;
    }

    if (input_is_pressed(in, INPUT_CANCEL)) {
        audio_play_sfx(gs->audio, SFX_UI_CANCEL);
        game_state_enter_screen(gs, SCREEN_START_MENU);
        return;
    }

    if (input_is_pressed(in, INPUT_CONFIRM) || input_is_pressed(in, INPUT_JUMP)) {
        audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
        if (gs->disconnect_selected == 0) {
            /* Keep net->status_text intact in Lobby so user sees disconnect reason */
            gs->session_mode = SESSION_OFFLINE_SOLO;
            game_state_enter_screen(gs, SCREEN_LOBBY);
        } else {
            game_state_enter_screen(gs, SCREEN_START_MENU);
        }
    }
}

static void render_client_disconnect_modal(const GameState *gs, const InputState *in) {
    DrawRectangle(0, 0, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT, (Color){ 6, 8, 16, 205 });

    int bw = 308, bh = 132;
    int bx = (LUMPER_VIRTUAL_WIDTH - bw) / 2;
    int by = (LUMPER_VIRTUAL_HEIGHT - bh) / 2;

    DrawRectangle(bx, by, bw, bh, (Color){ 18, 12, 20, 246 });
    DrawRectangleLines(bx, by, bw, bh, (Color){ 255, 76, 96, 255 });

    const char *hdr = "CONNECTION TO HOST LOST";
    int hw = assets_measure_text(gs->assets, hdr, 14);
    assets_draw_text(gs->assets, hdr, (LUMPER_VIRTUAL_WIDTH - hw) / 2, by + 14, 14,
                     (Color){ 255, 86, 102, 255 });

    const char *sub = (gs->net && gs->net->status_text[0] != '\0')
                          ? gs->net->status_text
                          : "Host closed the session or timed out.";
    int sw = assets_measure_text(gs->assets, sub, 8);
    assets_draw_text(gs->assets, sub, (LUMPER_VIRTUAL_WIDTH - sw) / 2, by + 38, 8, LIGHTGRAY);

    const char *opts[2] = { "RETURN TO LOBBY", "RETURN TO TITLE" };
    for (int i = 0; i < 2; ++i) {
        bool sel = (i == gs->disconnect_selected);
        int ow = 166;
        int ox = (LUMPER_VIRTUAL_WIDTH - ow) / 2;
        int oy = by + 58 + i * 23;
        if (sel) {
            DrawRectangle(ox, oy - 3, ow, 19, (Color){ 76, 22, 34, 255 });
            DrawRectangleLines(ox, oy - 3, ow, 19, (Color){ 255, 118, 128, 255 });
            assets_draw_text(gs->assets, ">", ox + 8, oy + 1, 10, GOLD);
        }
        assets_draw_text(gs->assets, opts[i], ox + 22, oy + 1, 10, sel ? WHITE : GRAY);
    }

    const char *hint = (in->active_device == INPUT_DEVICE_KEYBOARD)
                           ? "[Enter/Z] Confirm   [Esc] Title"
                           : "[A] Confirm   [B] Title";
    int htw = assets_measure_text(gs->assets, hint, 8);
    assets_draw_text(gs->assets, hint, (LUMPER_VIRTUAL_WIDTH - htw) / 2, by + bh - 17, 8, SKYBLUE);
}

/* Pack Host's authoritative world into a single MTU-safe snapshot packet and flush */
static void host_broadcast_world_snap(GameState *gs, uint8_t screen_state) {
    if (!gs->net || !gs->net->peer_connected) return;

    NetWorldSnap snap;
    memset(&snap, 0, sizeof(snap));

    snap.tick           = (uint32_t)gs->world_tick;
    snap.stage_time_sec = gs->stage_time_sec;
    snap.level_id       = (uint8_t)gs->current_level;
    snap.screen_state   = screen_state;

    uint8_t wf = 0u;
    if (gs->level.boss_door_locked) wf |= NET_WFLAG_BOSS_LOCKED;
    if (gs->level.boss_defeated)    wf |= NET_WFLAG_BOSS_DEFEATED;
    snap.world_flags = wf;

    player_pack_net_snap(&gs->players[0], &snap.players[0]);
    player_pack_net_snap(&gs->players[1], &snap.players[1]);
    enemy_pool_pack_net_snap(&gs->enemies, &snap);

    uint8_t prc = 0;
    for (int i = 0; i < MAX_PROJECTILES && prc < NET_MAX_SNAP_PROJS; ++i) {
        const Projectile *pr = &gs->projectiles.items[i];
        if (!pr->active) continue;
        NetProjSnap *np = &snap.projs[prc++];
        np->kind       = (uint8_t)pr->kind;
        np->owner_slot = (int8_t)pr->owner_slot;
        np->x          = pr->x;
        np->y          = pr->y;
        np->vx         = pr->vx;
        np->vy         = pr->vy;
    }
    snap.proj_count = prc;

    net_session_send_world_snap(gs->net, &snap);
    net_session_flush(gs->net);
}

/* Drain synchronized Host VFX, Callouts, SFX & Hit-Frame Shader events on Client */
static void client_drain_fx_events(GameState *gs, const InputState *in, Renderer *renderer) {
    if (!gs->net) return;

    NetFxEvent ev;
    while (net_session_pop_fx_event(gs->net, &ev)) {
        switch (ev.type) {
            case NET_FX_VFX:
                if (ev.subtype <= (uint8_t)VFX_EXPLOSION_BIG) {
                    vfx_spawn(&gs->projectiles,
                              (VfxKind)ev.subtype,
                              ev.x,
                              ev.y,
                              (ev.flags & 1u) ? -1 : 1);
                }
                break;

            case NET_FX_POPTEXT:
                pop_text_spawn(&gs->projectiles,
                               ev.text,
                               ev.x,
                               ev.y,
                               (ev.flags & 1u) != 0);
                break;

            case NET_FX_HITFRAME: {
                float strength = ev.a;
                if (strength < 0.1f) strength = 0.1f;
                if (strength > 2.0f) strength = 2.0f;
                float hitstop = ev.b;
                if (hitstop < 0.0f) hitstop = 0.0f;
                if (hitstop > 0.25f) hitstop = 0.25f;
                bool inv = (ev.flags & 1u) != 0;

                Vector2 vpos = { ev.x - gs->cam_pos.x, ev.y - gs->cam_pos.y };
                shaders_trigger_hit_frame(gs->shaders, vpos, strength, inv, hitstop);

                renderer_add_shake(renderer,
                                   inv ? (5.0f * strength) : (2.6f * strength),
                                   inv ? 0.22f : 0.14f);
                input_trigger_rumble(in,
                                     inv ? 0.78f : 0.38f,
                                     inv ? 0.60f : 0.28f,
                                     inv ? 0.14f : 0.08f);
                break;
            }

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

            case NET_FX_NONE:
            default:
                break;
        }
    }
}

/* Apply Host snapshot cleanly on the Client */
static void client_apply_world_snap(GameState *gs, const NetWorldSnap *snap, Renderer *renderer) {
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
    enemy_pool_apply_net_snap(&gs->enemies, snap, NULL);

    for (int i = 0; i < MAX_PROJECTILES; ++i) {
        if (i < (int)snap->proj_count) {
            Projectile *pr = &gs->projectiles.items[i];
            const NetProjSnap *np = &snap->projs[i];
            bool fresh = (!pr->active || (uint8_t)pr->kind != np->kind);
            pr->active     = true;
            pr->kind       = (ProjectileKind)np->kind;
            pr->owner_slot = (int)np->owner_slot;
            pr->x          = np->x;
            pr->y          = np->y;
            pr->vx         = np->vx;
            pr->vy         = np->vy;
            if (fresh) {
                pr->anim_time = 0.0f;
            }
            switch (pr->kind) {
                case PROJ_PLAYER_CHARGE2:  pr->w = 22.0f; pr->h = 14.0f; break;
                case PROJ_PLAYER_CHARGE1:  pr->w = 14.0f; pr->h = 8.0f;  break;
                case PROJ_ENEMY_SHOCKWAVE: pr->w = 14.0f; pr->h = 12.0f; break;
                case PROJ_ENEMY_LASER:     pr->w = 18.0f; pr->h = 6.0f;  break;
                case PROJ_ENEMY_ORB:       pr->w = 7.0f;  pr->h = 7.0f;  break;
                default:                   pr->w = 8.0f;  pr->h = 5.0f;  break;
            }
        } else {
            gs->projectiles.items[i].active = false;
        }
    }

    if (snap->screen_state == NET_SCREEN_LEVEL_CLEAR && gs->screen == SCREEN_PLAYING) {
        renderer_reset_shake(renderer);
        audio_play_sfx(gs->audio, SFX_STAGE_CLEAR);
        game_state_enter_screen(gs, SCREEN_LEVEL_CLEAR);
    } else if (snap->screen_state == NET_SCREEN_GAME_OVER && gs->screen == SCREEN_PLAYING) {
        renderer_reset_shake(renderer);
        audio_play_sfx(gs->audio, SFX_GAME_OVER);
        game_state_enter_screen(gs, SCREEN_GAME_OVER);
    }
}

/* Check if Host reliably sent a stage change / restart / credits launch */
static bool check_client_host_launch(GameState *gs, Renderer *renderer) {
    if (gs->session_mode != SESSION_ONLINE_CLIENT || !gs->net) {
        return false;
    }
    int next_lvl = 1;
    if (!net_session_consume_start_game(gs->net, &next_lvl)) {
        return false;
    }
    renderer_reset_shake(renderer);
    audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
    if (next_lvl == (int)LUMPER_NET_LEVEL_CREDITS) {
        scene_credits_reset(&gs->credits);
        game_state_enter_screen(gs, SCREEN_CREDITS);
    } else {
        game_state_start_campaign(gs, SESSION_ONLINE_CLIENT, next_lvl);
    }
    return true;
}

static void update_playing_client(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    if (check_client_host_launch(gs, renderer)) {
        return;
    }

    /* 1. Stream P2 local inputs to Host at 60 Hz (zeroed while Pause Menu is open) */
    uint16_t send_mask = (!gs->pause_menu_open && !gs->players[1].dead)
                             ? input_get_tick_mask(in)
                             : 0u;
    net_session_send_client_input(gs->net, send_mask);
    net_session_flush(gs->net);

    /* 2. Apply latest authoritative snapshot from Host */
    NetWorldSnap snap;
    if (net_session_consume_world_snap(gs->net, &snap)) {
        client_apply_world_snap(gs, &snap, renderer);
        if (gs->screen != SCREEN_PLAYING) {
            return;
        }
    }

    /* 3. Drain synchronized combat FX, callouts, SFX & Hit-Frame Shader events */
    client_drain_fx_events(gs, in, renderer);

    /* 4. Advance local animations & transient FX unless frozen in Hit-Stop */
    if (!shaders_in_hitstop(gs->shaders)) {
        player_update_client_visuals(&gs->players[0], dt);
        player_update_client_visuals(&gs->players[1], dt);
        enemy_pool_update_client_visuals(&gs->enemies, dt);
        projectile_pool_update_fx_only(&gs->projectiles, dt);
        update_camera(gs, dt);
    }
}

static void update_playing(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    if (handle_midgame_disconnect(gs, in, renderer)) {
        update_client_disconnect_modal(gs, in, dt);
        return;
    }

    int local_slot = game_state_local_slot(gs);

    if (!gs->pause_menu_open) {
        if (input_is_pressed(in, INPUT_PAUSE) && !gs->players[local_slot].dead) {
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

    /* Online mode NEVER freezes simulation while Pause Menu is open */
    gs->sim_paused = (gs->pause_menu_open && !online);
    if (gs->sim_paused) {
        return;
    }

    /* Client branch: streams inputs + applies Host snapshots & FX */
    if (gs->session_mode == SESSION_ONLINE_CLIENT) {
        update_playing_client(gs, in, renderer, dt);
        return;
    }

    /* Host & Solo branch: authoritative 60 Hz simulation */
    if (shaders_in_hitstop(gs->shaders)) {
        if (gs->session_mode == SESSION_ONLINE_HOST) {
            host_broadcast_world_snap(gs, NET_SCREEN_PLAYING);
        }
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
        if (online && !gs->players[1].dead) {
            gs->players[1].body.x = (float)((gs->level.boss_door_x - 3) * LUMPER_TILE_SIZE);
            gs->players[1].body.y = 13.0f * (float)LUMPER_TILE_SIZE;
            gs->players[1].body.vx = 0.0f;
            gs->players[1].body.vy = 0.0f;
        }
        snap_camera_to_local_player(gs);
    }

    if (!gs->pause_menu_open && IsKeyPressed(KEY_F6)) {
        if (online && IsKeyDown(KEY_LEFT_SHIFT) && !gs->players[1].dead) {
            player_kill(&gs->players[1], &gs->projectiles, gs->audio, NULL, NULL);
        } else if (!gs->players[0].dead) {
            player_kill(&gs->players[0], &gs->projectiles, gs->audio, renderer, in);
        }
    }

    player_update(&gs->players[0], in, &gs->level, &gs->projectiles, gs->audio, renderer, accept_p1, dt);

    if (gs->session_mode == SESSION_ONLINE_HOST) {
        uint16_t cur_mask = net_session_get_remote_input_mask(gs->net);
        InputState p2_in;
        memset(&p2_in, 0, sizeof(p2_in));
        p2_in.gamepad_id = -1;
        p2_in.tick_mask     = cur_mask;
        p2_in.tick_pressed  = (uint16_t)(cur_mask & (uint16_t)(~gs->prev_remote_mask));
        p2_in.tick_released = (uint16_t)(gs->prev_remote_mask & (uint16_t)(~cur_mask));
        gs->prev_remote_mask = cur_mask;

        player_update(&gs->players[1], &p2_in, &gs->level, &gs->projectiles,
                      gs->audio, NULL, !gs->players[1].dead, dt);
    }

    projectile_pool_update(&gs->projectiles, &gs->level, dt);
    enemy_pool_update(&gs->enemies, &gs->level, gs->players, active_players,
                      &gs->projectiles, gs->audio, renderer, gs->shaders,
                      in, gs->cam_pos, online, dt);

    /* Phase 6C-2: Co-op Teammate Auto-Revive when one hunter falls & teammate survives */
    if (gs->session_mode == SESSION_ONLINE_HOST) {
        for (int i = 0; i < LUMPER_MAX_PLAYERS; ++i) {
            Player *fallen = &gs->players[i];
            const Player *mate = &gs->players[1 - i];
            if (player_death_anim_done(fallen) && !mate->dead &&
                player_revive_remaining(fallen) <= 0.0f) {
                if (player_revive(fallen, mate, &gs->level, &gs->projectiles, gs->audio) && i == 0) {
                    input_trigger_rumble(in, 0.35f, 0.50f, 0.10f);
                }
            }
        }
    }

    update_camera(gs, dt);

    bool goal_reached = (!gs->players[0].dead && gs->players[0].reached_goal) ||
                        (online && !gs->players[1].dead && gs->players[1].reached_goal) ||
                        (accept_p1 && IsKeyPressed(KEY_F5));

    if (goal_reached) {
        if (gs->session_mode == SESSION_ONLINE_HOST) {
            host_broadcast_world_snap(gs, NET_SCREEN_LEVEL_CLEAR);
        }
        renderer_reset_shake(renderer);
        audio_play_sfx(gs->audio, SFX_STAGE_CLEAR);
        game_state_enter_screen(gs, SCREEN_LEVEL_CLEAR);
        return;
    }

    bool all_dead = player_death_anim_done(&gs->players[0]) &&
                    (!online || player_death_anim_done(&gs->players[1]));

    if (all_dead) {
        if (gs->session_mode == SESSION_ONLINE_HOST) {
            host_broadcast_world_snap(gs, NET_SCREEN_GAME_OVER);
        }
        renderer_reset_shake(renderer);
        input_trigger_rumble(in, 0.0f, 0.0f, 0.0f);
        audio_play_sfx(gs->audio, SFX_GAME_OVER);
        game_state_enter_screen(gs, SCREEN_GAME_OVER);
        return;
    }

    if (gs->session_mode == SESSION_ONLINE_HOST) {
        host_broadcast_world_snap(gs, NET_SCREEN_PLAYING);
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

static void update_level_clear(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    gs->screen_timer += dt;

    if (handle_midgame_disconnect(gs, in, renderer)) {
        update_client_disconnect_modal(gs, in, dt);
        return;
    }

    if (gs->session_mode == SESSION_ONLINE_CLIENT) {
        check_client_host_launch(gs, renderer);
        return;
    }

    if (gs->session_mode == SESSION_ONLINE_HOST && (gs->world_tick % 10 == 0)) {
        host_broadcast_world_snap(gs, NET_SCREEN_LEVEL_CLEAR);
    }

    if (gs->screen_timer < 0.35f) {
        return;
    }

    if (input_is_pressed(in, INPUT_CONFIRM) || input_is_pressed(in, INPUT_JUMP)) {
        audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
        if (gs->current_level >= LUMPER_TOTAL_LEVELS) {
            if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
                net_session_host_launch_credits(gs->net);
            }
            scene_credits_reset(&gs->credits);
            game_state_enter_screen(gs, SCREEN_CREDITS);
        } else {
            int next_id = gs->current_level + 1;
            if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
                net_session_host_launch_game(gs->net, next_id);
            }
            game_state_start_campaign(gs, gs->session_mode, next_id);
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

    const char *next_msg = "Press Confirm for NEXT STAGE";
    if (gs->session_mode == SESSION_ONLINE_CLIENT) {
        next_msg = "Waiting for Host to launch next stage...";
    } else if (gs->current_level >= LUMPER_TOTAL_LEVELS) {
        next_msg = (in->active_device == INPUT_DEVICE_GAMEPAD_XBOX)
                       ? "Press [A] to view CREDITS"
                       : "Press Confirm to view CREDITS";
    } else if (in->active_device == INPUT_DEVICE_GAMEPAD_XBOX) {
        next_msg = "Press [A] for NEXT STAGE";
    }

    int mw = assets_measure_text(gs->assets, next_msg, 10);
    assets_draw_text(gs->assets, next_msg, (LUMPER_VIRTUAL_WIDTH - mw) / 2, by + 90, 10, SKYBLUE);

    if (gs->client_disconnected) {
        render_client_disconnect_modal(gs, in);
    }
}

static void update_game_over(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    gs->screen_timer += dt;

    if (handle_midgame_disconnect(gs, in, renderer)) {
        update_client_disconnect_modal(gs, in, dt);
        return;
    }

    if (gs->session_mode == SESSION_ONLINE_CLIENT) {
        if (check_client_host_launch(gs, renderer)) {
            return;
        }
        if (gs->screen_timer >= 0.25f && input_is_pressed(in, INPUT_CANCEL)) {
            audio_play_sfx(gs->audio, SFX_UI_CANCEL);
            game_state_enter_screen(gs, SCREEN_START_MENU);
        }
        return;
    }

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
                if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
                    net_session_host_launch_game(gs->net, gs->current_level);
                }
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

    if (gs->session_mode == SESSION_ONLINE_CLIENT) {
        const char *wait = "Waiting for Host to retry stage...";
        int ww = assets_measure_text(gs->assets, wait, 10);
        assets_draw_text(gs->assets, wait, (LUMPER_VIRTUAL_WIDTH - ww) / 2, 138, 10, GOLD);

        const char *hint = (in->active_device == INPUT_DEVICE_KEYBOARD)
                               ? "[Esc] Disconnect & Return to Title"
                               : "[B] Disconnect & Return to Title";
        int htw = assets_measure_text(gs->assets, hint, 9);
        assets_draw_text(gs->assets, hint, (LUMPER_VIRTUAL_WIDTH - htw) / 2, 212, 9, LIGHTGRAY);

        if (gs->client_disconnected) {
            render_client_disconnect_modal(gs, in);
        }
        return;
    }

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
    if (gs->net_banner_timer > 0.0f) {
        gs->net_banner_timer -= dt;
        if (gs->net_banner_timer < 0.0f) {
            gs->net_banner_timer = 0.0f;
        }
    }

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
            update_level_clear(gs, in, renderer, dt);
            break;
        case SCREEN_GAME_OVER:
            update_game_over(gs, in, renderer, dt);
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
            if (gs->client_disconnected) {
                render_client_disconnect_modal(gs, in);
            } else if (gs->pause_menu_open) {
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

# 5. src/ui/hud.c
Write-Utf8File "src/ui/hud.c" @'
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
    int local_slot = game_state_local_slot(gs);
    const Player *p1 = &gs->players[0];
    const Player *p2 = &gs->players[1];
    const Player *local_p = &gs->players[local_slot];
    const Player *mate_p  = &gs->players[1 - local_slot];
    const Boss *boss = &gs->enemies.boss;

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
        bool linked = (gs->net && gs->net->peer_connected);
        char badge[48];
        if (linked) {
            snprintf(badge, sizeof(badge), "%s %ums",
                     (gs->session_mode == SESSION_ONLINE_HOST) ? "HOST" : "CLIENT",
                     (unsigned int)gs->net->rtt_ms);
        } else {
            snprintf(badge, sizeof(badge), "LINK LOST");
        }
        int bw = assets_measure_text(gs->assets, badge, 10);
        int bx = LUMPER_VIRTUAL_WIDTH - bw - 18;
        float pulse = 0.5f + 0.5f * sinf(gs->stage_time_sec * 6.0f);
        Color dot = linked ? (Color){ 60, 255, 160, 255 } : (Color){ 255, 70, 90, 255 };
        DrawCircle(bx - 6, 11, 3.0f, Fade(dot, 0.45f + 0.55f * pulse));
        assets_draw_text(gs->assets, badge, bx, 6, 10, dot);
    } else {
        const char *badge = "OFFLINE SOLO";
        int bw = assets_measure_text(gs->assets, badge, 10);
        assets_draw_text(gs->assets, badge, LUMPER_VIRTUAL_WIDTH - bw - 8, 6, 10, SKYBLUE);
    }

    /* HP Bars: P1 on left, P2 on right in Co-op */
    draw_vertical_hp_bar(gs->assets, 10, 30, p1->hp, p1->max_hp, (Color){ 48, 200, 255, 255 }, "P1");
    if (online) {
        draw_vertical_hp_bar(gs->assets, LUMPER_VIRTUAL_WIDTH - 20, 30,
                             p2->hp, p2->max_hp, (Color){ 255, 92, 110, 255 }, "P2");
    }

    /* Local player's Buster Charge Gauge & Air-Dash Pip (left for Host/Solo, right for Client) */
    float charge_pct = local_p->charge_time / PLAYER_CHARGE_T2_SEC;
    if (charge_pct > 1.0f) charge_pct = 1.0f;
    int cx = (local_slot == 0) ? 24 : (LUMPER_VIRTUAL_WIDTH - 30);
    int cy = 30, ch = 56;
    DrawRectangle(cx - 1, cy - 1, 6, ch + 2, (Color){ 8, 14, 24, 200 });
    DrawRectangleLines(cx - 1, cy - 1, 6, ch + 2, (Color){ 64, 105, 145, 255 });
    if (charge_pct > 0.02f) {
        int fill_h = (int)(charge_pct * (float)ch);
        Color c_col = (local_p->charge_tier == 2)
                          ? (((int)(gs->stage_time_sec * 20.0f) % 2 == 0) ? GOLD : WHITE)
                          : ((local_p->charge_tier == 1) ? (Color){ 72, 230, 255, 255 } : (Color){ 60, 130, 180, 255 });
        DrawRectangle(cx, cy + (ch - fill_h), 4, fill_h, c_col);
    }

    int pip_x = (local_slot == 0) ? 8 : (LUMPER_VIRTUAL_WIDTH - 22);
    DrawRectangle(pip_x, 106, 14, 6, (Color){ 10, 16, 28, 210 });
    DrawRectangle(pip_x + 1, 107, 12, 4, local_p->air_dash_available ? (Color){ 80, 255, 180, 255 } : DARKGRAY);

    bool boss_banner_visible = (boss->state == BOSS_STATE_INTRO ||
                                boss->state == BOSS_STATE_ACTIVE ||
                                boss->state == BOSS_STATE_DYING);

    /* Boss HP Bar */
    if (boss_banner_visible) {
        int boss_bar_x = online ? (LUMPER_VIRTUAL_WIDTH - 46) : (LUMPER_VIRTUAL_WIDTH - 20);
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

        int nw = assets_measure_text(gs->assets, boss->name, 9);
        int nx = (LUMPER_VIRTUAL_WIDTH - nw) / 2;
        DrawRectangle(nx - 6, 25, nw + 12, 13, (Color){ 24, 10, 16, 210 });
        DrawRectangleLines(nx - 6, 25, nw + 12, 13, bcol);
        assets_draw_text(gs->assets, boss->name, nx, 27, 9, WHITE);
    }

    /* Phase 6C-2: Host Solo-Continuation Banner after P2 Disconnect */
    if (gs->net_banner_timer > 0.0f && gs->net_banner_text[0] != '\0') {
        float alpha = (gs->net_banner_timer < 0.8f) ? (gs->net_banner_timer / 0.8f) : 1.0f;
        int tw = assets_measure_text(gs->assets, gs->net_banner_text, 9);
        int bx = (LUMPER_VIRTUAL_WIDTH - tw - 18) / 2;
        int by = boss_banner_visible ? 42 : 26;
        DrawRectangle(bx, by, tw + 18, 16, Fade((Color){ 36, 22, 8, 235 }, alpha));
        DrawRectangleLines(bx, by, tw + 18, 16, Fade(GOLD, alpha));
        assets_draw_text(gs->assets, gs->net_banner_text, bx + 9, by + 4, 9, Fade(GOLD, alpha));
    }

    /* Phase 6C-2: Co-op Auto-Revive HUD (Fallen Banner + Survivor Pill) */
    if (online && !gs->client_disconnected) {
        if (player_death_anim_done(local_p) && !mate_p->dead) {
            float rem = player_revive_remaining(local_p);
            float pct = 1.0f - (rem / PLAYER_COOP_REVIVE_SEC);
            if (pct < 0.0f) pct = 0.0f;
            if (pct > 1.0f) pct = 1.0f;

            int bw = 248, bh = 36;
            int bx = (LUMPER_VIRTUAL_WIDTH - bw) / 2;
            int by = LUMPER_VIRTUAL_HEIGHT - 56;
            DrawRectangle(bx, by, bw, bh, (Color){ 10, 16, 28, 232 });
            DrawRectangleLines(bx, by, bw, bh, local_p->tint);

            char msg[64];
            snprintf(msg, sizeof(msg), "HUNTER DOWN // REVIVE IN %.1fs", rem);
            int mw = assets_measure_text(gs->assets, msg, 9);
            assets_draw_text(gs->assets, msg, (LUMPER_VIRTUAL_WIDTH - mw) / 2, by + 5, 9, WHITE);

            int bar_x = bx + 14;
            int bar_y = by + 17;
            int bar_w = bw - 28;
            DrawRectangle(bar_x, bar_y, bar_w, 5, (Color){ 24, 34, 52, 255 });
            DrawRectangle(bar_x, bar_y, (int)((float)bar_w * pct), 5, local_p->tint);

            const char *sub = (local_slot == 0)
                                  ? "SPECTATING P2 - STAY ALIVE!"
                                  : "SPECTATING P1 - STAY ALIVE!";
            int sw = assets_measure_text(gs->assets, sub, 8);
            assets_draw_text(gs->assets, sub, (LUMPER_VIRTUAL_WIDTH - sw) / 2, by + 25, 8, GOLD);
        } else if (!local_p->dead && player_death_anim_done(mate_p)) {
            float rem = player_revive_remaining(mate_p);
            float pct = 1.0f - (rem / PLAYER_COOP_REVIVE_SEC);
            if (pct < 0.0f) pct = 0.0f;
            if (pct > 1.0f) pct = 1.0f;

            char msg[48];
            snprintf(msg, sizeof(msg), "%s REVIVE IN %.1fs",
                     (mate_p->slot == 0) ? "P1" : "P2", rem);
            int mw = assets_measure_text(gs->assets, msg, 9);
            int bw = mw + 18;
            int bx = (LUMPER_VIRTUAL_WIDTH - bw) / 2;
            int by = boss_banner_visible ? 42 : 26;

            DrawRectangle(bx, by, bw, 18, (Color){ 10, 16, 28, 224 });
            DrawRectangleLines(bx, by, bw, 18, mate_p->tint);
            assets_draw_text(gs->assets, msg, bx + 9, by + 3, 9, WHITE);
            DrawRectangle(bx + 4, by + 14, (int)((float)(bw - 8) * pct), 2, mate_p->tint);
        }
    }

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

    DrawRectangle(0, LUMPER_VIRTUAL_HEIGHT - 16, LUMPER_VIRTUAL_WIDTH, 16, (Color){ 8, 12, 22, 195 });
    const char *controls = (in->active_device == INPUT_DEVICE_KEYBOARD)
                               ? "WASD/Arrows:Move  Z/Space:Jump  X/J:Shoot/Charge  C/Shift:Dash  Esc:Pause"
                               : "Stick/DPad:Move  A:Jump  X/RT:Shoot/Charge  B/RB/LT:Dash  Start:Pause";
    assets_draw_text(gs->assets, controls, 6, LUMPER_VIRTUAL_HEIGHT - 13, 8, (Color){ 165, 190, 220, 255 });
}
'@

Write-Host ""
Write-Host "Phase 6C-2 applied cleanly. Rebuild in CLion and run the Final Campaign Verification!" -ForegroundColor Cyan