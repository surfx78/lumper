#ifndef LUMPER_PHYSICS_H
#define LUMPER_PHYSICS_H

#include "levels/level.h"

#include <stdbool.h>

typedef struct PhysicsBody {
    float x;
    float y;
    float w;
    float h;
    float vx;
    float vy;

    bool on_ground;
    bool on_ceiling;
    bool on_wall_left;
    bool on_wall_right;
    bool on_oneway;
    bool on_ice;
    float surface_vx;

    bool touching_hazard;
    bool touching_goal;
    bool touching_checkpoint;
    int checkpoint_tx;
    int checkpoint_ty;
    bool drop_through_oneway;
} PhysicsBody;

/* Deterministic axis-separated swept AABB vs. tilemap solver */
void physics_move_and_collide(PhysicsBody *body, const Level *lvl, float dt);

#endif /* LUMPER_PHYSICS_H */