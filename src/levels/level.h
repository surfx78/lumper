#ifndef LUMPER_LEVEL_H
#define LUMPER_LEVEL_H

#include "core/assets.h"
#include "core/config.h"

#include <raylib.h>
#include <stdbool.h>
#include <stdint.h>

typedef enum TileType {
    TILE_EMPTY = 0,
    TILE_SOLID = 1,
    TILE_ONEWAY = 2,
    TILE_HAZARD = 3,
    TILE_GOAL = 4,
    TILE_SOLID_ACCENT = 5,
    TILE_CONVEYOR_L = 6,
    TILE_CONVEYOR_R = 7,
    TILE_ICE = 8,
    TILE_CRACKED = 9,
    TILE_CHECKPOINT = 10
} TileType;

typedef struct Level {
    int id;
    int biome;
    char name[64];

    int width;
    int height;
    int tile_size;

    Vector2 spawn_p1;
    Vector2 spawn_p2;

    /* Mid-stage Checkpoint (C tile) */
    bool has_checkpoint;
    bool checkpoint_active;
    Vector2 checkpoint_pos;

    /* Boss Arena Door & Progression Lock */
    int boss_door_x; /* tile column of boss shutter (-1 if none) */
    bool boss_door_locked;
    bool boss_defeated;

    uint8_t tiles[LUMPER_MAX_LEVEL_H][LUMPER_MAX_LEVEL_W];
} Level;

bool level_load(Level *lvl, int level_id);
TileType level_get_tile(const Level *lvl, int tx, int ty);
bool level_is_solid(const Level *lvl, int tx, int ty);
bool level_is_oneway(const Level *lvl, int tx, int ty);
bool level_is_hazard(const Level *lvl, int tx, int ty);
bool level_is_goal(const Level *lvl, int tx, int ty);
bool level_is_cracked(const Level *lvl, int tx, int ty);
bool level_is_checkpoint(const Level *lvl, int tx, int ty);
bool level_break_tile(Level *lvl, int tx, int ty);

float level_pixel_width(const Level *lvl);
float level_pixel_height(const Level *lvl);

void level_render(const Level *lvl, const Assets *assets, Vector2 cam_pos, float time_sec);

#endif /* LUMPER_LEVEL_H */