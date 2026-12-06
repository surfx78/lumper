#include "core/app.h"
#include "core/config.h"

#include <raylib.h>
#include <string.h>

bool app_init(App *app) {
    memset(app, 0, sizeof(*app));

    SetConfigFlags(FLAG_WINDOW_RESIZABLE | FLAG_VSYNC_HINT);
    InitWindow(LUMPER_WINDOW_WIDTH, LUMPER_WINDOW_HEIGHT, LUMPER_GAME_TITLE);
    if (!IsWindowReady()) {
        return false;
    }

    SetExitKey(KEY_NULL);
    SetTargetFPS(0);

    if (!renderer_init(&app->renderer, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT)) {
        CloseWindow();
        return false;
    }

    net_session_global_init();
    net_session_init(&app->net);

    assets_init(&app->assets);
    audio_init(&app->audio);
    shaders_init(&app->shaders);
    input_init(&app->input);
    game_state_init(&app->game, &app->assets, &app->audio, &app->shaders, &app->net);

    /* Phase 6C-1: Bind central Host broadcast hooks (no-ops unless Host + connected) */
    audio_set_net_broadcast(&app->audio, &app->net);
    shaders_set_net_broadcast(&app->shaders, &app->net, &app->game.cam_pos);

    app->running = true;
    return true;
}

void app_run(App *app) {
    while (app->running && !WindowShouldClose()) {
        float frame_dt = GetFrameTime();
        if (frame_dt > LUMPER_MAX_FRAME_DT) {
            frame_dt = LUMPER_MAX_FRAME_DT;
        }

        if (IsKeyPressed(KEY_F2)) {
            renderer_toggle_integer_scaling(&app->renderer);
        }
        if (IsKeyPressed(KEY_F11) || (IsKeyDown(KEY_LEFT_ALT) && IsKeyPressed(KEY_ENTER))) {
            ToggleBorderlessWindowed();
        }

        input_poll_hardware(&app->input);

        app->accumulator += (double)frame_dt;
        while (app->accumulator >= (double)LUMPER_FIXED_DT) {
            /* Poll ENet every tick regardless of Pause Menu or hit-stop */
            net_session_update(&app->net);

            input_step_tick(&app->input);
            game_state_update(&app->game, &app->input, &app->renderer, LUMPER_FIXED_DT);
            if (app->game.quit_requested) {
                app->running = false;
                break;
            }
            app->accumulator -= (double)LUMPER_FIXED_DT;
        }

        if (!app->running) {
            break;
        }

        if (app->game.screen != SCREEN_PLAYING) {
            renderer_reset_shake(&app->renderer);
        }

        shaders_update(&app->shaders, frame_dt);
        renderer_update(&app->renderer, frame_dt);
        renderer_begin_canvas(&app->renderer, (Color){ 10, 14, 24, 255 });
        game_state_render(&app->game, &app->input, &app->renderer);
        renderer_end_canvas(&app->renderer);
        renderer_present(&app->renderer, shaders_get_post_shader(&app->shaders));
    }
}

void app_shutdown(App *app) {
    input_trigger_rumble(&app->input, 0.0f, 0.0f, 0.0f);
    net_session_disconnect(&app->net);
    net_session_global_shutdown();
    shaders_shutdown(&app->shaders);
    audio_shutdown(&app->audio);
    assets_shutdown(&app->assets);
    renderer_shutdown(&app->renderer);
    CloseWindow();
}