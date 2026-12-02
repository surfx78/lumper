#include "physics/physics.h"

#include <math.h>

#define PHYS_EPS 0.01f
#define PHYS_CONVEYOR_SPEED 58.0f

void physics_move_and_collide(PhysicsBody *b, const Level *lvl, float dt) {
    const float ts = (float)lvl->tile_size;

    b->on_ground = false;
    b->on_ceiling = false;
    b->on_wall_left = false;
    b->on_wall_right = false;
    b->on_oneway = false;
    b->on_ice = false;
    b->surface_vx = 0.0f;
    b->touching_hazard = false;
    b->touching_goal = false;
    b->touching_checkpoint = false;

    /* --- 1. Horizontal Sweep --- */
    b->x += b->vx * dt;

    int top_tile    = (int)floorf((b->y + PHYS_EPS) / ts);
    int bottom_tile = (int)floorf((b->y + b->h - PHYS_EPS) / ts);

    if (b->vx > 0.0f) {
        int right_tile = (int)floorf((b->x + b->w) / ts);
        for (int ty = top_tile; ty <= bottom_tile; ++ty) {
            if (level_is_solid(lvl, right_tile, ty)) {
                b->x = (float)right_tile * ts - b->w - PHYS_EPS;
                b->vx = 0.0f;
                b->on_wall_right = true;
                break;
            }
        }
    } else if (b->vx < 0.0f) {
        int left_tile = (int)floorf(b->x / ts);
        for (int ty = top_tile; ty <= bottom_tile; ++ty) {
            if (level_is_solid(lvl, left_tile, ty)) {
                b->x = (float)(left_tile + 1) * ts + PHYS_EPS;
                b->vx = 0.0f;
                b->on_wall_left = true;
                break;
            }
        }
    }

    /* --- 2. Vertical Sweep --- */
    float prev_bottom = b->y + b->h;
    b->y += b->vy * dt;

    int left_tile  = (int)floorf((b->x + PHYS_EPS) / ts);
    int right_tile = (int)floorf((b->x + b->w - PHYS_EPS) / ts);

    if (b->vy >= 0.0f) {
        int foot_tile = (int)floorf((b->y + b->h) / ts);
        for (int tx = left_tile; tx <= right_tile; ++tx) {
            if (level_is_solid(lvl, tx, foot_tile)) {
                b->y = (float)foot_tile * ts - b->h;
                b->vy = 0.0f;
                b->on_ground = true;
                break;
            }
            if (!b->drop_through_oneway && level_is_oneway(lvl, tx, foot_tile)) {
                float tile_top = (float)foot_tile * ts;
                if (prev_bottom <= tile_top + 2.5f) {
                    b->y = tile_top - b->h;
                    b->vy = 0.0f;
                    b->on_ground = true;
                    b->on_oneway = true;
                    break;
                }
            }
        }
    } else {
        int head_tile = (int)floorf(b->y / ts);
        for (int tx = left_tile; tx <= right_tile; ++tx) {
            if (level_is_solid(lvl, tx, head_tile)) {
                b->y = (float)(head_tile + 1) * ts + PHYS_EPS;
                b->vy = 0.0f;
                b->on_ceiling = true;
                break;
            }
        }
    }

    /* --- 2b. Ground Surface Modifiers (Conveyors & Cryo Ice) --- */
    if (b->on_ground && !b->on_oneway) {
        int mid_tx = (int)floorf((b->x + b->w * 0.5f) / ts);
        int f_ty   = (int)floorf((b->y + b->h + 0.5f) / ts);
        TileType ft = level_get_tile(lvl, mid_tx, f_ty);
        if (ft == TILE_CONVEYOR_L) {
            b->surface_vx = -PHYS_CONVEYOR_SPEED;
        } else if (ft == TILE_CONVEYOR_R) {
            b->surface_vx = PHYS_CONVEYOR_SPEED;
        } else if (ft == TILE_ICE) {
            b->on_ice = true;
        }
    }

    /* --- 3. Side Wall Probes (2.0px reach for reliable Mega Man X wall-slide & single-wall climb) --- */
    int w_top = (int)floorf((b->y + 3.0f) / ts);
    int w_bot = (int)floorf((b->y + b->h - 3.0f) / ts);

    int probe_l = (int)floorf((b->x - 2.0f) / ts);
    int probe_r = (int)floorf((b->x + b->w + 2.0f) / ts);

    for (int ty = w_top; ty <= w_bot; ++ty) {
        if (level_is_solid(lvl, probe_l, ty)) b->on_wall_left = true;
        if (level_is_solid(lvl, probe_r, ty)) b->on_wall_right = true;
    }

    /* --- 4. Overlap Probes (Hazards, Checkpoints & Stage Exit Portal) --- */
    int o_l = (int)floorf((b->x + 2.0f) / ts);
    int o_r = (int)floorf((b->x + b->w - 2.0f) / ts);
    int o_t = (int)floorf((b->y + 2.0f) / ts);
    int o_b = (int)floorf((b->y + b->h - 1.0f) / ts);

    for (int ty = o_t; ty <= o_b; ++ty) {
        for (int tx = o_l; tx <= o_r; ++tx) {
            if (level_is_hazard(lvl, tx, ty))     b->touching_hazard = true;
            if (level_is_goal(lvl, tx, ty))       b->touching_goal = true;
            if (level_is_checkpoint(lvl, tx, ty)) {
                b->touching_checkpoint = true;
                b->checkpoint_tx = tx;
                b->checkpoint_ty = ty;
            }
        }
    }
}