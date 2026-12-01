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

#define PLAYER_CHARGE_T1_SEC   0.45f
#define PLAYER_CHARGE_T2_SEC   1.10f

typedef enum PlayerAnimState {
    PANIM_IDLE = 0,
    PANIM_RUN,
    PANIM_JUMP,
    PANIM_FALL,
    PANIM_WALL_SLIDE,
    PANIM_DASH,
    PANIM_HURT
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

typedef struct Player {
    int slot; /* 0 = P1 Cyan, 1 = P2 Crimson */
    PhysicsBody body;
    Color tint;

    int hp;
    int max_hp;
    int facing; /* +1 right, -1 left */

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
    int charge_tier; /* 0 = none, 1 = semi, 2 = full X-charge */
    float shoot_flash_timer;

    /* Damage & Respawn */
    float invuln_timer;
    float hurt_lock_timer;
    Vector2 safe_pos;
    bool reached_goal;
    bool dead;

    /* Animation & VFX */
    PlayerAnimState anim;
    float anim_timer;
    float ghost_spawn_timer;
    float wall_dust_timer;
    DashGhost ghosts[PLAYER_MAX_AFTERIMAGES];
    DustBurst dust[PLAYER_MAX_DUST];
} Player;

void player_init(Player *p, int slot, Vector2 spawn_pos);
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