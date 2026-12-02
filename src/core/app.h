#ifndef LUMPER_APP_H
#define LUMPER_APP_H

#include "audio/audio.h"
#include "core/assets.h"
#include "core/game_state.h"
#include "input/input.h"
#include "net/net.h"
#include "render/renderer.h"
#include "render/shaders.h"

#include <stdbool.h>

typedef struct App {
    Renderer renderer;
    Assets assets;
    AudioSystem audio;
    ShaderSystem shaders;
    NetSession net;
    InputState input;
    GameState game;

    double accumulator;
    bool running;
} App;

bool app_init(App *app);
void app_run(App *app);
void app_shutdown(App *app);

#endif /* LUMPER_APP_H */