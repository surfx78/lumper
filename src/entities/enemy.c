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