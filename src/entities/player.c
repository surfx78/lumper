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
#define P_ICE_ACCEL          380.0f
#define P_ICE_DECEL          190.0f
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
        p->body.vx = (float)p->dash_dir * P_DASH_SPEED + (p->body.on_ground ? p->body.surface_vx * 0.5f : 0.0f);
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