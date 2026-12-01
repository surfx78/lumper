#ifndef LUMPER_HUD_H
#define LUMPER_HUD_H

#include "input/input.h"

struct GameState;

void hud_render(const struct GameState *gs, const InputState *in);

#endif /* LUMPER_HUD_H */