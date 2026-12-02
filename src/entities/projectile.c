#include "entities/projectile.h"
#include "net/net.h"

#include <math.h>
#include <stdint.h>
#include <string.h>

void projectile_pool_init(ProjectilePool *pool) {
    struct NetSession *saved_net = pool->net_broadcast;
    memset(pool, 0, sizeof(*pool));
    pool->net_broadcast = saved_net;
}

void projectile_pool_set_net_broadcast(ProjectilePool *pool, struct NetSession *net) {
    if (!pool) return;
    pool->net_broadcast = net;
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
                    p->life = 1.15f;
                    p->piercing_on_kill = true;
                    break;
                case PROJ_PLAYER_CHARGE1:
                    p->w = 14.0f;
                    p->h = 8.0f;
                    p->damage = 3;
                    p->life = 0.95f;
                    break;
                case PROJ_ENEMY_SHOCKWAVE:
                    p->w = 14.0f;
                    p->h = 12.0f;
                    p->damage = 4;
                    p->life = 2.40f;
                    break;
                case PROJ_ENEMY_LASER:
                    p->w = 18.0f;
                    p->h = 6.0f;
                    p->damage = 4;
                    p->life = 2.20f;
                    break;
                case PROJ_ENEMY_ORB:
                    p->w = 7.0f;
                    p->h = 7.0f;
                    p->damage = 3;
                    p->life = 2.40f;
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
    if (!pool) return;

    if (pool->net_broadcast) {
        net_session_emit_vfx(pool->net_broadcast, (uint8_t)kind, x, y, facing);
    }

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

    if (pool->net_broadcast) {
        net_session_emit_poptext(pool->net_broadcast, text, x, y, heavy);
    }

    int slot = -1;
    for (int i = 0; i < MAX_POP_TEXTS; ++i) {
        if (!pool->popups[i].active) {
            slot = i;
            break;
        }
    }
    if (slot < 0) {
        slot = 0;
    }

    PopText *pt = &pool->popups[slot];
    memset(pt, 0, sizeof(*pt));
    pt->active = true;
    size_t len = strlen(text);
    if (len >= sizeof(pt->text)) {
        len = sizeof(pt->text) - 1;
    }
    memcpy(pt->text, text, len);
    pt->text[len] = '\0';
    pt->x = x;
    pt->y = y;
    pt->vy = heavy ? -46.0f : -34.0f;
    pt->timer = 0.0f;
    pt->duration = heavy ? 0.85f : 0.62f;
    pt->heavy = heavy;
}

static void update_transient_fx(ProjectilePool *pool, float dt) {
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
        pt->vy *= 0.90f;
        if (pt->timer >= pt->duration) {
            pt->active = false;
        }
    }
}

void projectile_pool_update(ProjectilePool *pool, Level *lvl, float dt) {
    const float ts = (float)lvl->tile_size;
    pool->broken_tile_count = 0;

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
            if (level_is_cracked(lvl, tx, ty)) {
                if (p->kind == PROJ_PLAYER_CHARGE1 || p->kind == PROJ_PLAYER_CHARGE2) {
                    if (level_break_tile(lvl, tx, ty)) {
                        float bx = ((float)tx + 0.5f) * ts;
                        float by = ((float)ty + 0.5f) * ts;
                        vfx_spawn(pool, VFX_EXPLOSION_SMALL, bx, by, dir);
                        vfx_spawn(pool, VFX_SPARKS, bx, by, dir);
                        pop_text_spawn(pool, "CRACK!", bx, (float)(ty * lvl->tile_size) - 6.0f,
                                       (p->kind == PROJ_PLAYER_CHARGE2));
                        if (pool->broken_tile_count < MAX_BROKEN_TILE_EVENTS) {
                            pool->broken_tiles[pool->broken_tile_count].tx = tx;
                            pool->broken_tiles[pool->broken_tile_count].ty = ty;
                            pool->broken_tile_count++;
                        }
                    }
                    if (p->kind != PROJ_PLAYER_CHARGE2) {
                        p->active = false;
                    }
                } else {
                    vfx_spawn(pool, VFX_SPARKS, cx, cy, -dir);
                    p->active = false;
                }
            } else {
                vfx_spawn(pool, (p->kind == PROJ_PLAYER_CHARGE2) ? VFX_EXPLOSION_SMALL : VFX_IMPACT, cx, cy, dir);
                p->active = false;
            }
        }
    }

    update_transient_fx(pool, dt);
}

void projectile_pool_update_fx_only(ProjectilePool *pool, float dt) {
    if (!pool) return;

    for (int i = 0; i < MAX_PROJECTILES; ++i) {
        if (pool->items[i].active) {
            pool->items[i].anim_time += dt;
        }
    }

    update_transient_fx(pool, dt);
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
        } else if (p->kind == PROJ_ENEMY_SHOCKWAVE) {
            float pulse = 0.8f + 0.2f * sinf(p->anim_time * 32.0f);
            DrawRectangle((int)sx, (int)(sy + 2.0f), (int)p->w, (int)(p->h - 2.0f), Fade((Color){ 255, 110, 40, 255 }, 0.75f * pulse));
            DrawTriangle(
                (Vector2){ sx + p->w * 0.5f, sy - 2.0f },
                (Vector2){ sx, sy + p->h },
                (Vector2){ sx + p->w, sy + p->h },
                (Color){ 255, 215, 70, 255 }
            );
            DrawRectangle((int)sx + 3, (int)sy + 6, (int)p->w - 6, 4, WHITE);
        } else if (p->kind == PROJ_ENEMY_LASER) {
            DrawRectangle((int)sx - 1, (int)sy - 1, (int)p->w + 2, (int)p->h + 2, Fade((Color){ 255, 50, 90, 255 }, 0.55f));
            DrawRectangle((int)sx, (int)sy, (int)p->w, (int)p->h, (Color){ 255, 70, 105, 255 });
            DrawRectangle((int)sx + 2, (int)sy + 2, (int)p->w - 4, 2, WHITE);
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
                frames = 11; fw = 32; fh = 32; draw_sz = 40.0f;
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

    /* 3. Flashing Arcade Kill Callout Texts */
    static const Color k_heavy_flash[4] = {
        { 255, 230,  60, 255 },
        { 255, 255, 255, 255 },
        {  72, 245, 255, 255 },
        { 255,  72, 115, 255 }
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
        int jx = (pt->heavy && pt->timer < 0.12f) ? GetRandomValue(-1, 1) : 0;
        int jy = (pt->heavy && pt->timer < 0.12f) ? GetRandomValue(-1, 1) : 0;
        int px = (int)floorf(pt->x - cam_pos.x) - tw / 2 + jx;
        int py = (int)floorf(pt->y - cam_pos.y) + jy;

        Color fg = pt->heavy
                       ? k_heavy_flash[((int)(pt->timer * 26.0f)) % 4]
                       : k_light_flash[((int)(pt->timer * 20.0f)) % 2];
        Color outline = Fade(BLACK, alpha);
        Color main_col = Fade(fg, alpha);

        assets_draw_text(assets, pt->text, px - 1, py,     font_sz, outline);
        assets_draw_text(assets, pt->text, px + 1, py,     font_sz, outline);
        assets_draw_text(assets, pt->text, px,     py - 1, font_sz, outline);
        assets_draw_text(assets, pt->text, px,     py + 1, font_sz, outline);
        assets_draw_text(assets, pt->text, px,     py,     font_sz, main_col);
    }
}