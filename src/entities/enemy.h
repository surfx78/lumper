#ifndef LUMPER_ENEMY_H
#define LUMPER_ENEMY_H

#include "audio/audio.h"
#include "core/assets.h"
#include "core/config.h"
#include "entities/player.h"
#include "entities/projectile.h"
#include "input/input.h"
#include "levels/level.h"
#include "physics/physics.h"
#include "render/renderer.h"
#include "render/shaders.h"

#include <raylib.h>
#include <stdbool.h>

#define MAX_ENEMIES 24

typedef enum EnemyKind {
    ENEMY_WASP = 0,       /* Hovering patrol drone (6 HP) */
    ENEMY_ARMOR_MECH = 1  /* Heavy grounded robot (14 HP - ideal Charge Shot target) */
} EnemyKind;

typedef struct Enemy {
    bool active;
    EnemyKind kind;
    PhysicsBody body;

    int hp;
    int max_hp;
    int facing;

    float home_x;
    float home_y;
    float patrol_span;
    float anim_time;
    float fire_timer;
    float hit_flash_timer;
} Enemy;

typedef struct EnemyPool {
    Enemy items[MAX_ENEMIES];
} EnemyPool;

void enemy_pool_init(EnemyPool *pool);
void enemy_pool_populate_level(EnemyPool *pool, const Level *lvl);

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
                       float dt);

void enemy_pool_render(const EnemyPool *pool, const Assets *assets, Vector2 cam_pos);

#endif /* LUMPER_ENEMY_H */