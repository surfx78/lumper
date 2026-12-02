#ifndef LUMPER_ENEMY_H
#define LUMPER_ENEMY_H

#include "audio/audio.h"
#include "core/assets.h"
#include "core/config.h"
#include "entities/player.h"
#include "entities/projectile.h"
#include "input/input.h"
#include "levels/level.h"
#include "net/net.h"
#include "physics/physics.h"
#include "render/renderer.h"
#include "render/shaders.h"

#include <raylib.h>
#include <stdbool.h>

#define MAX_ENEMIES 28
#define MAX_PICKUPS 16

typedef enum EnemyKind {
    ENEMY_WASP = 0,
    ENEMY_SPIDER,
    ENEMY_SCARAB,
    ENEMY_HORNET,
    ENEMY_ALIEN
} EnemyKind;

typedef enum BossType {
    BOSS_NONE = 0,
    BOSS_ARACHNID,
    BOSS_FURNACE,
    BOSS_SENTINEL,
    BOSS_DRILL_TITAN,
    BOSS_OVERLORD
} BossType;

typedef enum BossPhase {
    BOSS_STATE_DORMANT = 0,
    BOSS_STATE_INTRO,
    BOSS_STATE_ACTIVE,
    BOSS_STATE_DYING,
    BOSS_STATE_DEFEATED
} BossPhase;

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
    float ai_timer;
    float hit_flash_timer;

    bool shielded;
    int ai_substate;
} Enemy;

typedef struct EnergyPickup {
    bool active;
    PhysicsBody body;
    float life;
    float anim_time;
} EnergyPickup;

typedef struct Boss {
    BossType type;
    BossPhase state;
    char name[32];
    PhysicsBody body;

    int hp;
    int max_hp;
    int facing;
    bool shielded;

    float arena_min_x;
    float arena_max_x;
    float home_x;
    float home_y;

    float state_timer;
    float action_timer;
    float anim_time;
    float hit_flash_timer;
    float death_blast_timer;
    int pattern_step;
} Boss;

typedef struct EnemyPool {
    Enemy items[MAX_ENEMIES];
    EnergyPickup pickups[MAX_PICKUPS];
    Boss boss;
} EnemyPool;

void enemy_pool_init(EnemyPool *pool);
void enemy_pool_populate_level(EnemyPool *pool, const Level *lvl, bool coop_mode);
void enemy_pool_spawn_pickup(EnemyPool *pool, float x, float y);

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
                       float dt);

/* Phase 6B: Host pack & Client apply for Enemies, Pickups & Boss */
void enemy_pool_pack_net_snap(const EnemyPool *pool, NetWorldSnap *snap);
void enemy_pool_apply_net_snap(EnemyPool *pool, const NetWorldSnap *snap, const AudioSystem *audio);
void enemy_pool_update_client_visuals(EnemyPool *pool, float dt);

void enemy_pool_render(const EnemyPool *pool, const Assets *assets, Vector2 cam_pos);

#endif /* LUMPER_ENEMY_H */