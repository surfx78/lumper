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

#define MAX_ENEMIES 28
#define MAX_PICKUPS 16

typedef enum EnemyKind {
    ENEMY_WASP = 0,   /* 1 HP hovering patrol shooter */
    ENEMY_SPIDER,     /* 3 HP grounded patrol mech */
    ENEMY_SCARAB,     /* 3 HP Mettaur-style front-shielded mech */
    ENEMY_HORNET,     /* 2 HP swooping dive-bomber */
    ENEMY_ALIEN       /* 3 HP agile running/jumping bio-hunter */
} EnemyKind;

typedef enum BossType {
    BOSS_NONE = 0,
    BOSS_ARACHNID,    /* Stage 01: Aegis Arachnid */
    BOSS_FURNACE,     /* Stage 02: Furnace Scarab */
    BOSS_SENTINEL,    /* Stage 03: Cryo Sentinel */
    BOSS_DRILL_TITAN, /* Stage 04: 120px Bore Titan Mk-IV */
    BOSS_OVERLORD     /* Stage 05: Centipede Overlord */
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

    /* Archetype-specific flags */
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
void enemy_pool_populate_level(EnemyPool *pool, const Level *lvl);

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

void enemy_pool_render(const EnemyPool *pool, const Assets *assets, Vector2 cam_pos);

#endif /* LUMPER_ENEMY_H */