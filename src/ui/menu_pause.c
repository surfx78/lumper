#include "ui/menu_pause.h"
#include "audio/audio.h"
#include "core/assets.h"
#include "core/config.h"
#include "core/game_state.h"

#include <math.h>
#include <raylib.h>
#include <stdio.h>
#include <string.h>

#define PAUSE_ITEM_COUNT 5

static int pause_nav_step(const InputState *in, float *repeat_timer, float dt) {
    if (input_is_pressed(in, INPUT_UP)) {
        *repeat_timer = 0.28f;
        return -1;
    }
    if (input_is_pressed(in, INPUT_DOWN)) {
        *repeat_timer = 0.28f;
        return 1;
    }
    bool up = input_is_down(in, INPUT_UP);
    bool dn = input_is_down(in, INPUT_DOWN);
    if (up || dn) {
        *repeat_timer -= dt;
        if (*repeat_timer <= 0.0f) {
            *repeat_timer = 0.11f;
            return up ? -1 : 1;
        }
    } else {
        *repeat_timer = 0.0f;
    }
    return 0;
}

void menu_pause_init(PauseMenuState *pause) {
    memset(pause, 0, sizeof(*pause));
}

void menu_pause_reset(PauseMenuState *pause) {
    pause->selected = 0;
    pause->nav_repeat_timer = 0.0f;
}

void menu_pause_update(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    PauseMenuState *pause = &gs->pause_menu;
    pause->anim_time += dt;

    if (input_is_pressed(in, INPUT_PAUSE) || input_is_pressed(in, INPUT_CANCEL)) {
        gs->pause_menu_open = false;
        audio_play_sfx(gs->audio, SFX_UI_PAUSE_CLOSE);
        input_trigger_rumble(in, 0.15f, 0.15f, 0.04f);
        return;
    }

    int step = pause_nav_step(in, &pause->nav_repeat_timer, dt);
    if (step != 0) {
        pause->selected = (pause->selected + step + PAUSE_ITEM_COUNT) % PAUSE_ITEM_COUNT;
        audio_play_sfx(gs->audio, SFX_UI_MOVE);
    }

    if (input_is_pressed(in, INPUT_CONFIRM)) {
        switch (pause->selected) {
            case 0:
                gs->pause_menu_open = false;
                audio_play_sfx(gs->audio, SFX_UI_PAUSE_CLOSE);
                input_trigger_rumble(in, 0.15f, 0.20f, 0.05f);
                break;

            case 1:
                if (gs->session_mode != SESSION_ONLINE_CLIENT) {
                    game_state_restart_level(gs);
                    gs->pause_menu_open = false;
                    audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
                    input_trigger_rumble(in, 0.30f, 0.30f, 0.07f);
                } else {
                    audio_play_sfx(gs->audio, SFX_UI_ERROR);
                    input_trigger_rumble(in, 0.45f, 0.10f, 0.08f);
                }
                break;

            case 2:
                renderer_toggle_integer_scaling(renderer);
                audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
                input_trigger_rumble(in, 0.15f, 0.25f, 0.04f);
                break;

            case 3:
                gs->pause_menu_open = false;
                audio_play_sfx(gs->audio, SFX_UI_CANCEL);
                game_state_enter_screen(gs, SCREEN_START_MENU);
                break;

            case 4:
                gs->quit_requested = true;
                break;

            default:
                break;
        }
    }
}

void menu_pause_render(const GameState *gs, const InputState *in, const Renderer *renderer) {
    const PauseMenuState *pause = &gs->pause_menu;
    bool online = game_state_is_online(gs);

    DrawRectangle(0, 0, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT,
                  online ? (Color){ 6, 12, 22, 125 } : (Color){ 4, 8, 16, 185 });

    int pw = 248, ph = 160;
    int px = (LUMPER_VIRTUAL_WIDTH - pw) / 2;
    int py = (LUMPER_VIRTUAL_HEIGHT - ph) / 2;

    Color border = online ? (Color){ 56, 189, 248, 255 } : GOLD;

    DrawRectangle(px, py, pw, ph, (Color){ 10, 16, 28, 232 });
    DrawRectangleLines(px, py, pw, ph, border);
    DrawRectangle(px + 1, py + 1, pw - 2, 28,
                  online ? (Color){ 16, 46, 76, 255 } : (Color){ 52, 42, 14, 255 });

    if (online) {
        float pulse = 0.5f + 0.5f * sinf(pause->anim_time * 6.0f);
        DrawCircle(px + 14, py + 14, 4.0f, Fade((Color){ 255, 70, 90, 255 }, 0.45f + 0.55f * pulse));
        assets_draw_text(gs->assets, "ONLINE MENU (WORLD LIVE)", px + 24, py + 5, 10, WHITE);
        assets_draw_text(gs->assets, "Simulation continues during Co-op!", px + 24, py + 17, 8, SKYBLUE);
    } else {
        assets_draw_text(gs->assets, "GAME PAUSED", px + 12, py + 5, 10, GOLD);
        assets_draw_text(gs->assets, "Offline simulation frozen", px + 12, py + 17, 8, LIGHTGRAY);
    }

    char scale_label[40];
    snprintf(scale_label, sizeof(scale_label), "DISPLAY SCALE: %s",
             renderer->integer_scaling ? "INTEGER" : "FIT");

    const char *restart_label = (gs->session_mode == SESSION_ONLINE_CLIENT)
                                    ? "RESTART STAGE (HOST ONLY)"
                                    : "RESTART STAGE";

    const char *items[PAUSE_ITEM_COUNT] = {
        "RESUME",
        restart_label,
        scale_label,
        "RETURN TO TITLE",
        "EXIT GAME"
    };

    for (int i = 0; i < PAUSE_ITEM_COUNT; ++i) {
        int iy = py + 38 + i * 21;
        bool sel = (i == pause->selected);
        bool disabled = (i == 1 && gs->session_mode == SESSION_ONLINE_CLIENT);

        if (sel) {
            DrawRectangle(px + 10, iy - 3, pw - 20, 18, (Color){ 26, 62, 104, 255 });
            DrawRectangleLines(px + 10, iy - 3, pw - 20, 18, border);
            assets_draw_text(gs->assets, ">", px + 16, iy + 1, 10, GOLD);
        }

        Color col = disabled ? GRAY : (sel ? WHITE : (Color){ 170, 185, 205, 255 });
        assets_draw_text(gs->assets, items[i], px + 28, iy + 1, 9, col);
    }

    Color hcol = (Color){ 155, 180, 210, 255 };
    int w1 = assets_measure_prompt_item(gs->assets, "Resume",  12, 8);
    int w2 = assets_measure_prompt_item(gs->assets, "Confirm", 12, 8);
    int hx = (LUMPER_VIRTUAL_WIDTH - (w1 + 14 + w2)) / 2;
    int hy = py + ph - 15;
    hx += assets_draw_prompt_item(gs->assets, PROMPT_PAUSE,   in->active_device, "Resume",  hx, hy, 12, 8, hcol) + 14;
    assets_draw_prompt_item(gs->assets, PROMPT_CONFIRM, in->active_device, "Confirm", hx, hy, 12, 8, hcol);
}