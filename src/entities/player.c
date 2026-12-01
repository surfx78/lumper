#include "entities/player.h"

#include <math.h>
#include <string.h>

/* Mega Man X Movement Tuning (16px tile scale, 60 Hz deterministic) */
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

/* 60px (~3.75 tiles) max jump height: clears 3-tile catwalks cleanly */
#define P_JUMP_VEL           -325.0f
#define P_JUMP_CUT_MULT      0.45f
#define P_COYOTE_SEC         0.09f
#define P_JUMP_BUFFER_SEC    0.10f

/* Tuned for smooth single-wall climbing + snappy two-wall / dash-wall leaps */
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

static void apply_damage(Player *p, int dmg, float knock_dir, const AudioSystem *audio,
                         Renderer *renderer, const InputState *in) {
    if (p->invuln_timer > 0.0f || p->dead) {
        return;
    }
    p->hp -= dmg;
    if (p->hp <= 0) {
        p->hp = 0;
        p->dead = true;
    }
    p->invuln_timer = 1.10f;
    p->hurt_lock_timer = 0.22f;
    p->is_dashing = false;
    p->is_air_dashing = false;
    p->wall_sliding = false;
    p->body.vx = knock_dir * 120.0f;
    p->body.vy = -175.0f;

    audio_play_sfx(audio, SFX_PLAYER_HURT);
    renderer_add_shake(renderer, 3.5f, 0.14f);
    if (in) {
        input_trigger_rumble(in, 0.55f, 0.70f, 0.14f);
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
        p->anim_timer += dt;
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

    bool prev_on_ground = p->body.on_ground;

    float move_x = 0.0f;
    bool hold_down = false;
    bool jump_pressed = false;
    bool jump_released = false;
    bool dash_pressed = false;
    bool dash_held = false;

    if (accept_input && in != NULL && p->hurt_lock_timer <= 0.0f) {
        if (input_is_down(in, INPUT_LEFT))  move_x -= 1.0f;
        if (input_is_down(in, INPUT_RIGHT)) move_x += 1.0f;
        hold_down     = input_is_down(in, INPUT_DOWN);
        jump_pressed  = input_is_pressed(in, INPUT_JUMP);
        jump_released = input_is_released(in, INPUT_JUMP);
        dash_pressed  = input_is_pressed(in, INPUT_DASH);
        dash_held     = input_is_down(in, INPUT_DASH);
    }

    if (jump_pressed) {
        p->jump_buffer_timer = P_JUMP_BUFFER_SEC;
    }

    /* Drop through one-way catwalk with Down + Jump */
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

    /* --- Standard Horizontal Control --- */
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

    /* --- Gravity --- */
    if (!p->is_air_dashing) {
        p->body.vy += P_GRAVITY * dt;
        if (p->body.vy > P_MAX_FALL) {
            p->body.vy = P_MAX_FALL;
        }
    }

    /* --- Swept Tilemap Collision --- */
    p->body.drop_through_oneway = (p->drop_oneway_timer > 0.0f);
    physics_move_and_collide(&p->body, lvl, dt);

    /* --- Ground & Wall-Slide State --- */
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
        apply_damage(p, 4, (float)(-p->facing), audio, renderer, in);
    }

    if (p->body.y > level_pixel_height(lvl) + 32.0f) {
        apply_damage(p, 6, 0.0f, audio, renderer, in);
        if (!p->dead) {
            p->body.x = p->safe_pos.x;
            p->body.y = p->safe_pos.y;
            p->body.vx = 0.0f;
            p->body.vy = 0.0f;
        }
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
        /* Lock boots pixel-flush to the hitbox bottom using measured transparent padding */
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
    Color draw_tint = (p->hurt_lock_timer > 0.0f) ? RED : p->tint;
    int render_facing = p->wall_sliding ? (-p->wall_slide_dir) : p->facing;

    draw_hunter_sprite(assets, sx, sy, render_facing, p->anim, p->anim_timer, draw_tint);

    const char *tag = (p->slot == 0) ? "P1" : "P2";
    DrawText(tag, (int)floorf(sx), (int)floorf(sy - 10.0f), 10, p->tint);
}