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

static void apply_enemy_dimensions(Enemy *e, EnemyKind kind) {
    switch (kind) {
        case ENEMY_WASP:   e->body.w = 14.0f; e->body.h = 12.0f; break;
        case ENEMY_HORNET: e->body.w = 18.0f; e->body.h = 16.0f; break;
        case ENEMY_SCARAB: e->body.w = 16.0f; e->body.h = 16.0f; break;
        case ENEMY_ALIEN:  e->body.w = 16.0f; e->body.h = 22.0f; break;
        case ENEMY_SPIDER:
        default:           e->body.w = 16.0f; e->body.h = 16.0f; break;
    }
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
            apply_enemy_dimensions(e, kind);

            switch (kind) {
                case ENEMY_WASP:   e->hp = 1; e->max_hp = 1; break;
                case ENEMY_HORNET: e->hp = 2; e->max_hp = 2; e->ai_timer = 1.2f; break;
                case ENEMY_SCARAB: e->hp = 3; e->max_hp = 3; e->shielded = true; e->ai_timer = 1.4f; break;
                case ENEMY_ALIEN:  e->hp = 3; e->max_hp = 3; e->ai_timer = 0.9f; break;
                case ENEMY_SPIDER:
                default:           e->hp = 3; e->max_hp = 3; break;
            }
            return;
        }
    }
}

void enemy_pool_spawn_pickup(EnemyPool *pool, float x, float y) {
    if (!pool) return;
    spawn_pickup(pool, x, y);
}

static void init_stage_boss(Boss *b, const Level *lvl, bool coop_mode) {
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
            b->body.w = 42.0f; b->body.h = 38.0f;
            b->hp = 44; b->max_hp = 44;
            b->body.x = 87.0f * 16.0f;
            b->body.y = floor_y - b->body.h;
            break;
        case 2:
            b->type = BOSS_FURNACE;
            snprintf(b->name, sizeof(b->name), "FURNACE SCARAB");
            b->body.w = 44.0f; b->body.h = 38.0f;
            b->hp = 50; b->max_hp = 50;
            b->body.x = 87.0f * 16.0f;
            b->body.y = floor_y - b->body.h;
            break;
        case 3:
            b->type = BOSS_SENTINEL;
            snprintf(b->name, sizeof(b->name), "CRYO SENTINEL");
            b->body.w = 28.0f; b->body.h = 40.0f;
            b->hp = 54; b->max_hp = 54;
            b->body.x = 88.0f * 16.0f;
            b->body.y = floor_y - b->body.h;
            break;
        case 4:
            b->type = BOSS_DRILL_TITAN;
            snprintf(b->name, sizeof(b->name), "BORE TITAN MK-IV");
            b->body.w = 92.0f; b->body.h = 116.0f;
            b->hp = 64; b->max_hp = 64;
            b->body.x = 88.0f * 16.0f;
            b->body.y = floor_y - b->body.h;
            break;
        case 5:
        default:
            b->type = BOSS_OVERLORD;
            snprintf(b->name, sizeof(b->name), "CENTIPEDE OVERLORD");
            b->body.w = 52.0f; b->body.h = 46.0f;
            b->hp = 76; b->max_hp = 76;
            b->body.x = 86.0f * 16.0f;
            b->body.y = 118.0f;
            break;
    }

    if (coop_mode && b->max_hp > 0) {
        b->max_hp = (b->max_hp * 135 + 50) / 100;
        b->hp = b->max_hp;
    }

    b->home_x = b->body.x;
    b->home_y = b->body.y;
}

void enemy_pool_init(EnemyPool *pool) {
    memset(pool, 0, sizeof(*pool));
}

void enemy_pool_populate_level(EnemyPool *pool, const Level *lvl, bool coop_mode) {
    enemy_pool_init(pool);
    init_stage_boss(&pool->boss, lvl, coop_mode);

    switch (lvl->id) {
        case 1:
            spawn_enemy(pool, ENEMY_SPIDER, 13, 14, 32.0f);
            spawn_enemy(pool, ENEMY_WASP,   24, 10, 44.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 30, 14, 20.0f);
            spawn_enemy(pool, ENEMY_HORNET, 47,  6, 40.0f);
            spawn_enemy(pool, ENEMY_SPIDER, 48,  8, 28.0f);
            spawn_enemy(pool, ENEMY_WASP,   56,  9, 44.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 60, 14, 24.0f);
            break;
        case 2:
            spawn_enemy(pool, ENEMY_SPIDER, 12, 14, 28.0f);
            spawn_enemy(pool, ENEMY_WASP,   20, 11, 46.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 34, 14, 24.0f);
            spawn_enemy(pool, ENEMY_HORNET, 45,  7, 44.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 50,  9, 22.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  59, 14, 34.0f);
            spawn_enemy(pool, ENEMY_WASP,   62, 10, 38.0f);
            break;
        case 3:
            spawn_enemy(pool, ENEMY_ALIEN,  18, 14, 34.0f);
            spawn_enemy(pool, ENEMY_WASP,   26,  9, 46.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 35, 11, 22.0f);
            spawn_enemy(pool, ENEMY_HORNET, 45,  6, 46.0f);
            spawn_enemy(pool, ENEMY_SPIDER, 47, 13, 28.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  57, 14, 36.0f);
            spawn_enemy(pool, ENEMY_WASP,   62, 10, 40.0f);
            break;
        case 4:
            spawn_enemy(pool, ENEMY_SPIDER, 11, 14, 28.0f);
            spawn_enemy(pool, ENEMY_HORNET, 22,  8, 46.0f);
            spawn_enemy(pool, ENEMY_WASP,   34,  8, 44.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 46, 14, 26.0f);
            spawn_enemy(pool, ENEMY_HORNET, 53,  8, 42.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  59, 14, 34.0f);
            break;
        case 5:
        default:
            spawn_enemy(pool, ENEMY_HORNET, 15,  8, 42.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 21, 14, 22.0f);
            spawn_enemy(pool, ENEMY_WASP,   27,  9, 40.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  33, 14, 32.0f);
            spawn_enemy(pool, ENEMY_HORNET, 49,  6, 44.0f);
            spawn_enemy(pool, ENEMY_SCARAB, 52,  8, 24.0f);
            spawn_enemy(pool, ENEMY_ALIEN,  59, 14, 34.0f);
            break;
    }
}

static const Player *find_nearest_player(const Player players[LUMPER_MAX_PLAYERS],
                                         int active_players, float ex, float *out_dx) {
    const Player *best = &players[0];
    float best_d = players[0].dead ? 99999.0f : fabsf(players[0].body.x - ex);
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

    /* Either living Co-op player crossing the Boss Door triggers the fight */
    if (b->state == BOSS_STATE_DORMANT) {
        float trigger_x = (float)((lvl->boss_door_x + 2) * LUMPER_TILE_SIZE);
        bool triggered = false;
        int trigger_idx = 0;
        for (int p = 0; p < active_players; ++p) {
            if (!players[p].dead && players[p].body.x >= trigger_x) {
                triggered = true;
                trigger_idx = p;
                break;
            }
        }
        if (triggered) {
            b->state = BOSS_STATE_INTRO;
            b->state_timer = 1.45f;
            b->action_timer = 0.6f;
            lvl->boss_door_locked = true;
            audio_play_sfx(audio, SFX_BOSS_DOOR);
            renderer_add_shake(renderer, 2.5f, 0.18f);
            input_trigger_rumble(p1_in, 0.45f, 0.45f, 0.16f);

            /* Pull the other teammate cleanly inside the Boss Chamber */
            for (int p = 0; p < active_players; ++p) {
                if (p != trigger_idx && !players[p].dead && players[p].body.x < b->arena_min_x + 8.0f) {
                    players[p].body.x = b->arena_min_x + 14.0f;
                    players[p].body.y = players[trigger_idx].body.y;
                    players[p].body.vx = 0.0f;
                    players[p].body.vy = 0.0f;
                }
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
            player_apply_damage(pl, 4, kdir, audio, (p == 0) ? renderer : NULL, (p == 0) ? p1_in : NULL);
            if (pl->dead) player_kill(pl, proj, audio, (p == 0) ? renderer : NULL, (p == 0) ? p1_in : NULL);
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
                player_apply_damage(pl, pr->damage, kdir, audio, (p == 0) ? renderer : NULL, (p == 0) ? p1_in : NULL);
                if (pl->dead) player_kill(pl, proj, audio, (p == 0) ? renderer : NULL, (p == 0) ? p1_in : NULL);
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
                player_apply_damage(pl, 3, kdir, audio, (p == 0) ? renderer : NULL, (p == 0) ? p1_in : NULL);
                if (pl->dead) player_kill(pl, proj, audio, (p == 0) ? renderer : NULL, (p == 0) ? p1_in : NULL);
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

void enemy_pool_pack_net_snap(const EnemyPool *pool, NetWorldSnap *snap) {
    /* Pack Boss */
    const Boss *b = &pool->boss;
    snap->boss.type         = (uint8_t)b->type;
    snap->boss.state        = (uint8_t)b->state;
    snap->boss.hp           = (uint16_t)(b->hp < 0 ? 0 : b->hp);
    snap->boss.max_hp       = (uint16_t)(b->max_hp < 1 ? 1 : b->max_hp);
    snap->boss.x            = b->body.x;
    snap->boss.y            = b->body.y;
    snap->boss.pattern_step = (uint8_t)b->pattern_step;
    snap->boss.state_timer  = b->state_timer;

    uint8_t bf = 0u;
    if (b->facing > 0)           bf |= NET_EFLAG_FACING_RIGHT;
    if (b->shielded)             bf |= NET_EFLAG_SHIELDED;
    if (b->hit_flash_timer > 0.0f) bf |= NET_EFLAG_HIT_FLASH;
    if (b->body.on_ground)       bf |= NET_EFLAG_ON_GROUND;
    snap->boss.flags = bf;

    /* Pack Active Enemies */
    uint8_t ec = 0;
    for (int i = 0; i < MAX_ENEMIES && ec < NET_MAX_SNAP_ENEMIES; ++i) {
        const Enemy *e = &pool->items[i];
        if (!e->active) continue;
        NetEnemySnap *ne = &snap->enemies[ec++];
        ne->index  = (uint8_t)i;
        ne->kind   = (uint8_t)e->kind;
        ne->hp     = (uint8_t)(e->hp < 0 ? 0 : (e->hp > 255 ? 255 : e->hp));
        ne->max_hp = (uint8_t)(e->max_hp < 1 ? 1 : (e->max_hp > 255 ? 255 : e->max_hp));
        ne->x      = e->body.x;
        ne->y      = e->body.y;

        uint8_t ef = 0u;
        if (e->facing > 0)             ef |= NET_EFLAG_FACING_RIGHT;
        if (e->shielded)               ef |= NET_EFLAG_SHIELDED;
        if (e->hit_flash_timer > 0.0f) ef |= NET_EFLAG_HIT_FLASH;
        if (e->body.on_ground)         ef |= NET_EFLAG_ON_GROUND;
        ne->flags = ef;
    }
    snap->enemy_count = ec;

    /* Pack Active Energy Pickups */
    uint8_t pc = 0;
    for (int i = 0; i < MAX_PICKUPS && pc < NET_MAX_SNAP_PICKUPS; ++i) {
        const EnergyPickup *pk = &pool->pickups[i];
        if (!pk->active) continue;
        NetPickupSnap *np = &snap->pickups[pc++];
        np->x = pk->body.x;
        np->y = pk->body.y;
        float lf = pk->life * 20.0f;
        if (lf < 0.0f) lf = 0.0f;
        if (lf > 255.0f) lf = 255.0f;
        np->life_u8 = (uint8_t)lf;
    }
    snap->pickup_count = pc;
}

void enemy_pool_apply_net_snap(EnemyPool *pool, const NetWorldSnap *snap, const AudioSystem *audio) {
    /* Apply Boss */
    Boss *b = &pool->boss;
    BossPhase prev_bstate = b->state;
    b->type         = (BossType)snap->boss.type;
    b->state        = (BossPhase)snap->boss.state;
    b->hp           = (int)snap->boss.hp;
    b->max_hp       = (int)snap->boss.max_hp;
    b->body.x       = snap->boss.x;
    b->body.y       = snap->boss.y;
    b->facing       = (snap->boss.flags & NET_EFLAG_FACING_RIGHT) ? 1 : -1;
    b->shielded     = (snap->boss.flags & NET_EFLAG_SHIELDED) != 0;
    b->hit_flash_timer = (snap->boss.flags & NET_EFLAG_HIT_FLASH) ? 0.08f : 0.0f;
    b->body.on_ground  = (snap->boss.flags & NET_EFLAG_ON_GROUND) != 0;
    b->pattern_step = (int)snap->boss.pattern_step;
    b->state_timer  = snap->boss.state_timer;

    if (prev_bstate == BOSS_STATE_DORMANT && b->state == BOSS_STATE_INTRO) {
        audio_play_sfx(audio, SFX_BOSS_DOOR);
    } else if (prev_bstate != BOSS_STATE_DEFEATED && b->state == BOSS_STATE_DEFEATED) {
        audio_play_sfx(audio, SFX_STAGE_CLEAR);
    }

    /* Apply Enemies (preserve slot index so animation clock doesn't jitter) */
    bool seen[MAX_ENEMIES];
    memset(seen, 0, sizeof(seen));
    for (uint8_t i = 0; i < snap->enemy_count; ++i) {
        const NetEnemySnap *ne = &snap->enemies[i];
        if (ne->index >= MAX_ENEMIES) continue;
        Enemy *e = &pool->items[ne->index];
        seen[ne->index] = true;
        if (!e->active) {
            memset(e, 0, sizeof(*e));
            e->active = true;
        }
        e->kind = (EnemyKind)ne->kind;
        apply_enemy_dimensions(e, e->kind);
        e->hp = (int)ne->hp;
        e->max_hp = (int)ne->max_hp;
        e->body.x = ne->x;
        e->body.y = ne->y;
        e->facing = (ne->flags & NET_EFLAG_FACING_RIGHT) ? 1 : -1;
        e->shielded = (ne->flags & NET_EFLAG_SHIELDED) != 0;
        e->hit_flash_timer = (ne->flags & NET_EFLAG_HIT_FLASH) ? 0.08f : 0.0f;
        e->body.on_ground = (ne->flags & NET_EFLAG_ON_GROUND) != 0;
    }
    for (int i = 0; i < MAX_ENEMIES; ++i) {
        if (!seen[i]) {
            pool->items[i].active = false;
        }
    }

    /* Apply Pickups */
    for (int i = 0; i < MAX_PICKUPS; ++i) {
        if (i < (int)snap->pickup_count) {
            EnergyPickup *pk = &pool->pickups[i];
            pk->active = true;
            pk->body.x = snap->pickups[i].x;
            pk->body.y = snap->pickups[i].y;
            pk->body.w = 12.0f;
            pk->body.h = 12.0f;
            pk->life = (float)snap->pickups[i].life_u8 / 20.0f;
        } else {
            pool->pickups[i].active = false;
        }
    }
}

void enemy_pool_update_client_visuals(EnemyPool *pool, float dt) {
    pool->boss.anim_time += dt;
    for (int i = 0; i < MAX_ENEMIES; ++i) {
        if (pool->items[i].active) {
            pool->items[i].anim_time += dt;
        }
    }
    for (int i = 0; i < MAX_PICKUPS; ++i) {
        if (pool->pickups[i].active) {
            pool->pickups[i].anim_time += dt;
        }
    }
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