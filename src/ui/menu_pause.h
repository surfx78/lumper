#ifndef LUMPER_MENU_PAUSE_H
#define LUMPER_MENU_PAUSE_H

#include "input/input.h"
#include "render/renderer.h"

#include <stdbool.h>

struct GameState;

typedef struct PauseMenuState {
    int selected;
    float anim_time;
    float nav_repeat_timer;
} PauseMenuState;

void menu_pause_init(PauseMenuState *pause);
void menu_pause_reset(PauseMenuState *pause);
void menu_pause_update(struct GameState *gs, const InputState *in, Renderer *renderer, float dt);
void menu_pause_render(const struct GameState *gs, const InputState *in, const Renderer *renderer);

#endif /* LUMPER_MENU_PAUSE_H */