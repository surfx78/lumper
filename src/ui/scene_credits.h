#ifndef LUMPER_SCENE_CREDITS_H
#define LUMPER_SCENE_CREDITS_H

#include "input/input.h"

#include <stdbool.h>

struct GameState;

typedef struct CreditsState {
    float scroll_y;
    float elapsed;
    bool fast_forward;
} CreditsState;

void scene_credits_init(CreditsState *credits);
void scene_credits_reset(CreditsState *credits);
void scene_credits_update(struct GameState *gs, const InputState *in, float dt);
void scene_credits_render(const struct GameState *gs, const InputState *in);

#endif /* LUMPER_SCENE_CREDITS_H */