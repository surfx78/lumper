#ifndef LUMPER_PROJECTILE_H
#define LUMPER_PROJECTILE_H

#include "core/assets.h"
#include "levels/level.h"

#include <raylib.h>
#include <stdbool.h>

struct NetSession;

#define MAX_PROJECTILES        80
#define MAX_VFX_BURSTS         64
#define MAX_POP_TEXTS          24
#define MAX_BROKEN_TILE_EVENTS 8

typedef enum ProjectileKind {
    PROJ_PLAYER_PELLET = 0,
    PROJ_PLAYER_CHARGE1,
    PROJ_PLAYER_CHARGE2,
    PROJ_ENEMY_ORB,
    PROJ_ENEMY_SHOCKWAVE,
    PROJ_ENEMY_LASER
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
    int owner_slot; /* 0/1 for players, -1 for enemies/bosses */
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

typedef struct BrokenTileEvent {
    int tx;
    int ty;
} BrokenTileEvent;

typedef struct ProjectilePool {
    Projectile items[MAX_PROJECTILES];
    VfxBurst vfx[MAX_VFX_BURSTS];
    PopText popups[MAX_POP_TEXTS];
    BrokenTileEvent broken_tiles[MAX_BROKEN_TILE_EVENTS];
    int broken_tile_count;
    struct NetSession *net_broadcast;
} ProjectilePool;

void projectile_pool_init(ProjectilePool *pool);
void projectile_pool_set_net_broadcast(ProjectilePool *pool, struct NetSession *net);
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

void projectile_pool_update(ProjectilePool *pool, Level *lvl, float dt);
void projectile_pool_update_fx_only(ProjectilePool *pool, float dt);
void projectile_pool_render(const ProjectilePool *pool, const Assets *assets, Vector2 cam_pos);

#endif /* LUMPER_PROJECTILE_H */