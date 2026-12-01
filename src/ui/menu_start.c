#include "ui/menu_start.h"
#include "audio/audio.h"
#include "core/assets.h"
#include "core/config.h"
#include "core/game_state.h"

#include <math.h>
#include <raylib.h>
#include <stdio.h>
#include <string.h>

#define START_ITEM_COUNT 4
#define LOBBY_ROW_COUNT  6

static const char *k_start_items[START_ITEM_COUNT] = {
    "SOLO CAMPAIGN",
    "ONLINE CO-OP (2P)",
    "CREDITS",
    "QUIT"
};

static const uint8_t k_ip_presets[3][4] = {
    { 127, 0, 0, 1 },
    { 192, 168, 1, 2 },
    { 192, 168, 0, 2 }
};

static int nav_vertical_step(const InputState *in, float *repeat_timer, float dt) {
    bool up_now = input_is_pressed(in, INPUT_UP);
    bool dn_now = input_is_pressed(in, INPUT_DOWN);
    if (up_now) {
        *repeat_timer = 0.28f;
        return -1;
    }
    if (dn_now) {
        *repeat_timer = 0.28f;
        return 1;
    }

    bool up_held = input_is_down(in, INPUT_UP);
    bool dn_held = input_is_down(in, INPUT_DOWN);
    if (up_held || dn_held) {
        *repeat_timer -= dt;
        if (*repeat_timer <= 0.0f) {
            *repeat_timer = 0.11f;
            return up_held ? -1 : 1;
        }
    } else {
        *repeat_timer = 0.0f;
    }
    return 0;
}

static void draw_cyber_backdrop(float t) {
    DrawRectangleGradientV(0, 0, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT,
                           (Color){ 8, 12, 24, 255 },
                           (Color){ 16, 28, 48, 255 });

    int offset_x = (int)(t * 24.0f) % 24;
    for (int x = -offset_x; x < LUMPER_VIRTUAL_WIDTH; x += 24) {
        DrawLine(x, 0, x, LUMPER_VIRTUAL_HEIGHT, (Color){ 24, 42, 68, 120 });
    }
    for (int y = 0; y < LUMPER_VIRTUAL_HEIGHT; y += 24) {
        DrawLine(0, y, LUMPER_VIRTUAL_WIDTH, y, (Color){ 24, 42, 68, 120 });
    }

    int scan_y = (int)fmodf(t * 42.0f, (float)LUMPER_VIRTUAL_HEIGHT);
    DrawLine(0, scan_y, LUMPER_VIRTUAL_WIDTH, scan_y, (Color){ 56, 189, 248, 70 });
}

static const char *prompt_confirm_text(InputDeviceType dev) {
    switch (dev) {
        case INPUT_DEVICE_GAMEPAD_XBOX:        return "[A] Select";
        case INPUT_DEVICE_GAMEPAD_PLAYSTATION: return "[X] Select";
        case INPUT_DEVICE_GAMEPAD_GENERIC:     return "[Btn1] Select";
        default:                               return "[Enter/Z] Select";
    }
}

static const char *prompt_cancel_text(InputDeviceType dev) {
    switch (dev) {
        case INPUT_DEVICE_GAMEPAD_XBOX:        return "[B] Back";
        case INPUT_DEVICE_GAMEPAD_PLAYSTATION: return "[O] Back";
        case INPUT_DEVICE_GAMEPAD_GENERIC:     return "[Btn2] Back";
        default:                               return "[Esc/X] Back";
    }
}

void menu_start_init(StartMenuState *menu) {
    memset(menu, 0, sizeof(*menu));
}

void menu_start_update(GameState *gs, const InputState *in, float dt) {
    StartMenuState *menu = &gs->start_menu;
    menu->anim_time += dt;

    int step = nav_vertical_step(in, &menu->nav_repeat_timer, dt);
    if (step != 0) {
        menu->selected = (menu->selected + step + START_ITEM_COUNT) % START_ITEM_COUNT;
        audio_play_sfx(gs->audio, SFX_UI_MOVE);
    }

    if (input_is_pressed(in, INPUT_CONFIRM)) {
        audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
        input_trigger_rumble(in, 0.25f, 0.45f, 0.06f);
        switch (menu->selected) {
            case 0:
                game_state_start_campaign(gs, SESSION_OFFLINE_SOLO, 1);
                break;
            case 1:
                lobby_init(&gs->lobby);
                game_state_enter_screen(gs, SCREEN_LOBBY);
                break;
            case 2:
                scene_credits_reset(&gs->credits);
                game_state_enter_screen(gs, SCREEN_CREDITS);
                break;
            case 3:
                gs->quit_requested = true;
                break;
            default:
                break;
        }
    }
}

void menu_start_render(const GameState *gs, const InputState *in) {
    const StartMenuState *menu = &gs->start_menu;
    draw_cyber_backdrop(menu->anim_time);

    float pulse = 0.5f + 0.5f * sinf(menu->anim_time * 3.5f);
    Color accent = (Color){ 56, 189, 248, 255 };
    Color glow = Fade(accent, 0.25f + 0.25f * pulse);

    const char *title = "LUMPER";
    int tw = assets_measure_text(gs->assets, title, 32);
    int tx = (LUMPER_VIRTUAL_WIDTH - tw) / 2;

    DrawRectangle(tx - 16, 24, tw + 32, 46, (Color){ 10, 18, 34, 210 });
    DrawRectangleLines(tx - 16, 24, tw + 32, 46, accent);
    DrawRectangleLines(tx - 18, 22, tw + 36, 50, glow);

    assets_draw_text(gs->assets, title, tx + 2, 32, 32, (Color){ 14, 70, 120, 255 });
    assets_draw_text(gs->assets, title, tx, 30, 32, WHITE);

    const char *sub = "CO-OP X-BUSTER PLATFORMER // 5 STAGES";
    int sw = assets_measure_text(gs->assets, sub, 10);
    assets_draw_text(gs->assets, sub, (LUMPER_VIRTUAL_WIDTH - sw) / 2, 78, 10, (Color){ 148, 197, 235, 255 });

    int panel_w = 216;
    int panel_h = 112;
    int px = (LUMPER_VIRTUAL_WIDTH - panel_w) / 2;
    int py = 102;

    DrawRectangle(px, py, panel_w, panel_h, (Color){ 10, 16, 28, 225 });
    DrawRectangleLines(px, py, panel_w, panel_h, (Color){ 64, 110, 155, 255 });

    for (int i = 0; i < START_ITEM_COUNT; ++i) {
        int iy = py + 12 + i * 23;
        bool sel = (i == menu->selected);

        if (sel) {
            DrawRectangle(px + 8, iy - 3, panel_w - 16, 19, (Color){ 28, 72, 118, 255 });
            DrawRectangleLines(px + 8, iy - 3, panel_w - 16, 19, accent);
            assets_draw_text(gs->assets, ">", px + 14, iy + 1, 10, GOLD);
        }

        Color col = sel ? WHITE : (Color){ 160, 178, 200, 255 };
        assets_draw_text(gs->assets, k_start_items[i], px + 28, iy + 1, 10, col);
    }

    DrawRectangle(0, LUMPER_VIRTUAL_HEIGHT - 24, LUMPER_VIRTUAL_WIDTH, 24, (Color){ 8, 12, 22, 235 });
    DrawLine(0, LUMPER_VIRTUAL_HEIGHT - 24, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT - 24, (Color){ 48, 86, 128, 255 });

    char footer_left[96];
    snprintf(footer_left, sizeof(footer_left), "D-Pad/Arrows: Move   %s",
             prompt_confirm_text(in->active_device));
    assets_draw_text(gs->assets, footer_left, 8, LUMPER_VIRTUAL_HEIGHT - 16, 9, LIGHTGRAY);

    char footer_right[96];
    snprintf(footer_right, sizeof(footer_right), "%s | v%s",
             input_device_label(in->active_device), LUMPER_VERSION_STR);
    int rw = assets_measure_text(gs->assets, footer_right, 9);
    assets_draw_text(gs->assets, footer_right, LUMPER_VIRTUAL_WIDTH - rw - 8, LUMPER_VIRTUAL_HEIGHT - 16, 9,
                     in->gamepad_connected ? GREEN : GOLD);
}

void lobby_init(LobbyState *lobby) {
    memset(lobby, 0, sizeof(*lobby));
    lobby->role = LOBBY_ROLE_HOST;
    lobby->ip_octets[0] = 127;
    lobby->ip_octets[1] = 0;
    lobby->ip_octets[2] = 0;
    lobby->ip_octets[3] = 1;
    lobby->port = LUMPER_NET_DEFAULT_PORT;
    lobby->p2_ready = true;
    snprintf(lobby->status_msg, sizeof(lobby->status_msg),
             "Lobby ready (ENet live sync activates in Phase 6)");
}

void lobby_format_ip(const LobbyState *lobby, char *out_buf, size_t out_size) {
    snprintf(out_buf, out_size, "%u.%u.%u.%u",
             (unsigned int)lobby->ip_octets[0],
             (unsigned int)lobby->ip_octets[1],
             (unsigned int)lobby->ip_octets[2],
             (unsigned int)lobby->ip_octets[3]);
}

void lobby_update(GameState *gs, const InputState *in, float dt) {
    LobbyState *lobby = &gs->lobby;
    lobby->anim_time += dt;

    if (lobby->editing_ip) {
        if (input_is_pressed(in, INPUT_LEFT)) {
            lobby->selected_octet = (lobby->selected_octet + 3) % 4;
            audio_play_sfx(gs->audio, SFX_UI_MOVE);
        }
        if (input_is_pressed(in, INPUT_RIGHT)) {
            lobby->selected_octet = (lobby->selected_octet + 1) % 4;
            audio_play_sfx(gs->audio, SFX_UI_MOVE);
        }

        int vstep = nav_vertical_step(in, &lobby->nav_repeat_timer, dt);
        if (vstep != 0) {
            int val = (int)lobby->ip_octets[lobby->selected_octet] - vstep;
            if (val < 0) val = 255;
            if (val > 255) val = 0;
            lobby->ip_octets[lobby->selected_octet] = (uint8_t)val;
            audio_play_sfx(gs->audio, SFX_UI_MOVE);
        }

        if (input_is_pressed(in, INPUT_DASH)) {
            int val = ((int)lobby->ip_octets[lobby->selected_octet] + 10) % 256;
            lobby->ip_octets[lobby->selected_octet] = (uint8_t)val;
            audio_play_sfx(gs->audio, SFX_UI_MOVE);
        }

        if (input_is_pressed(in, INPUT_SPECIAL)) {
            lobby->preset_index = (lobby->preset_index + 1) % 3;
            for (int i = 0; i < 4; ++i) {
                lobby->ip_octets[i] = k_ip_presets[lobby->preset_index][i];
            }
            audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
        }

        if (input_is_pressed(in, INPUT_CONFIRM) || input_is_pressed(in, INPUT_CANCEL)) {
            lobby->editing_ip = false;
            audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
            snprintf(lobby->status_msg, sizeof(lobby->status_msg), "Target IP updated.");
        }
        return;
    }

    if (input_is_pressed(in, INPUT_CANCEL)) {
        audio_play_sfx(gs->audio, SFX_UI_CANCEL);
        game_state_enter_screen(gs, SCREEN_START_MENU);
        return;
    }

    int step = nav_vertical_step(in, &lobby->nav_repeat_timer, dt);
    if (step != 0) {
        lobby->selected_row = (lobby->selected_row + step + LOBBY_ROW_COUNT) % LOBBY_ROW_COUNT;
        audio_play_sfx(gs->audio, SFX_UI_MOVE);
    }

    bool left = input_is_pressed(in, INPUT_LEFT);
    bool right = input_is_pressed(in, INPUT_RIGHT);
    bool confirm = input_is_pressed(in, INPUT_CONFIRM);

    switch (lobby->selected_row) {
        case 0:
            if (left || right || confirm) {
                lobby->role = (lobby->role == LOBBY_ROLE_HOST) ? LOBBY_ROLE_CLIENT : LOBBY_ROLE_HOST;
                audio_play_sfx(gs->audio, SFX_UI_MOVE);
                snprintf(lobby->status_msg, sizeof(lobby->status_msg),
                         lobby->role == LOBBY_ROLE_HOST
                             ? "Hosting on UDP port %u (up to 2 players)"
                             : "Client mode: set Host IP then deploy",
                         (unsigned int)lobby->port);
            }
            break;

        case 1:
            if (confirm) {
                lobby->editing_ip = true;
                audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
                snprintf(lobby->status_msg, sizeof(lobby->status_msg),
                         "Octet Edit: L/R Pick | U/D +/-1 | Dash +10 | Spec Preset");
            } else if (left || right) {
                lobby->preset_index = (lobby->preset_index + (right ? 1 : 2)) % 3;
                for (int i = 0; i < 4; ++i) {
                    lobby->ip_octets[i] = k_ip_presets[lobby->preset_index][i];
                }
                audio_play_sfx(gs->audio, SFX_UI_MOVE);
            }
            break;

        case 2:
            if (left && lobby->port > 1024) {
                lobby->port--;
                audio_play_sfx(gs->audio, SFX_UI_MOVE);
            } else if (right && lobby->port < 65000) {
                lobby->port++;
                audio_play_sfx(gs->audio, SFX_UI_MOVE);
            } else if (input_is_pressed(in, INPUT_DASH) && lobby->port <= 64990) {
                lobby->port = (uint16_t)(lobby->port + 10);
                audio_play_sfx(gs->audio, SFX_UI_MOVE);
            }
            break;

        case 3:
            if (left || right || confirm) {
                lobby->p2_ready = !lobby->p2_ready;
                audio_play_sfx(gs->audio, SFX_UI_MOVE);
            }
            break;

        case 4:
            if (confirm) {
                audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
                input_trigger_rumble(in, 0.35f, 0.55f, 0.08f);
                GameSessionMode mode = (lobby->role == LOBBY_ROLE_HOST)
                                           ? SESSION_ONLINE_HOST
                                           : SESSION_ONLINE_CLIENT;
                game_state_start_campaign(gs, mode, 1);
            }
            break;

        case 5:
            if (confirm) {
                audio_play_sfx(gs->audio, SFX_UI_CANCEL);
                game_state_enter_screen(gs, SCREEN_START_MENU);
            }
            break;

        default:
            break;
    }
}

void lobby_render(const GameState *gs, const InputState *in) {
    const LobbyState *lobby = &gs->lobby;
    draw_cyber_backdrop(lobby->anim_time);

    Color accent = (Color){ 56, 189, 248, 255 };

    DrawRectangle(0, 0, LUMPER_VIRTUAL_WIDTH, 32, (Color){ 8, 14, 26, 235 });
    DrawLine(0, 32, LUMPER_VIRTUAL_WIDTH, 32, accent);
    assets_draw_text(gs->assets, "ONLINE CO-OP LOBBY // 2-PLAYER ENET SESSION", 12, 10, 10, accent);

    int lx = 14, ly = 42, lw = 278, lh = 166;
    DrawRectangle(lx, ly, lw, lh, (Color){ 10, 16, 28, 230 });
    DrawRectangleLines(lx, ly, lw, lh, (Color){ 58, 96, 138, 255 });

    char ip_str[32];
    lobby_format_ip(lobby, ip_str, sizeof(ip_str));

    const char *labels[LOBBY_ROW_COUNT] = {
        "SESSION ROLE",
        "HOST IP",
        "UDP PORT",
        "P2 SIM SLOT",
        "DEPLOY CO-OP MISSION",
        "BACK TO TITLE"
    };

    for (int i = 0; i < LOBBY_ROW_COUNT; ++i) {
        int ry = ly + 10 + i * 25;
        bool sel = (i == lobby->selected_row);

        if (sel) {
            Color bg = (i == 1 && lobby->editing_ip)
                           ? (Color){ 72, 54, 18, 255 }
                           : (Color){ 24, 62, 104, 255 };
            Color bd = (i == 1 && lobby->editing_ip) ? GOLD : accent;
            DrawRectangle(lx + 6, ry - 3, lw - 12, 20, bg);
            DrawRectangleLines(lx + 6, ry - 3, lw - 12, 20, bd);
        }

        Color lbl_col = sel ? WHITE : (Color){ 155, 175, 200, 255 };
        assets_draw_text(gs->assets, labels[i], lx + 14, ry + 2, 9, lbl_col);

        char val[64];
        val[0] = '\0';
        Color val_col = GOLD;

        if (i == 0) {
            snprintf(val, sizeof(val), "< %s >",
                     lobby->role == LOBBY_ROLE_HOST ? "HOST (P1)" : "CLIENT (P2)");
            val_col = (lobby->role == LOBBY_ROLE_HOST) ? SKYBLUE : (Color){ 255, 110, 110, 255 };
        } else if (i == 1) {
            if (lobby->editing_ip) {
                int ox = lx + 132;
                for (int o = 0; o < 4; ++o) {
                    char oct[8];
                    snprintf(oct, sizeof(oct), "%u", (unsigned int)lobby->ip_octets[o]);
                    bool active_oct = (o == lobby->selected_octet);
                    int ow = assets_measure_text(gs->assets, oct, 9);
                    if (active_oct) {
                        DrawRectangle(ox - 2, ry, ow + 4, 13, GOLD);
                        assets_draw_text(gs->assets, oct, ox, ry + 2, 9, BLACK);
                    } else {
                        assets_draw_text(gs->assets, oct, ox, ry + 2, 9, WHITE);
                    }
                    ox += ow + 2;
                    if (o < 3) {
                        assets_draw_text(gs->assets, ".", ox, ry + 2, 9, GRAY);
                        ox += 6;
                    }
                }
            } else {
                snprintf(val, sizeof(val), "%s", ip_str);
                val_col = WHITE;
            }
        } else if (i == 2) {
            snprintf(val, sizeof(val), "< %u >", (unsigned int)lobby->port);
            val_col = WHITE;
        } else if (i == 3) {
            snprintf(val, sizeof(val), "%s", lobby->p2_ready ? "CONNECTED & READY" : "WAITING...");
            val_col = lobby->p2_ready ? GREEN : GRAY;
        }

        if (val[0] != '\0') {
            assets_draw_text(gs->assets, val, lx + 132, ry + 2, 9, val_col);
        }
    }

    int rx = 302, ry = 42, rw = 164, rh = 166;
    DrawRectangle(rx, ry, rw, rh, (Color){ 10, 16, 28, 230 });
    DrawRectangleLines(rx, ry, rw, rh, (Color){ 58, 96, 138, 255 });
    assets_draw_text(gs->assets, "SQUAD (MAX 2)", rx + 10, ry + 8, 9, accent);

    bool has_astro = assets_has_texture(gs->assets, TEX_PLAYER_IDLE);
    Texture2D astro = has_astro ? assets_get_texture(gs->assets, TEX_PLAYER_IDLE) : (Texture2D){ 0 };
    int frame = ((int)(lobby->anim_time * 7.0f)) % 6;
    Rectangle src = { (float)(frame * 24), 0.0f, 24.0f, 24.0f };

    DrawRectangle(rx + 8, ry + 26, rw - 16, 56, (Color){ 16, 30, 50, 255 });
    DrawRectangleLines(rx + 8, ry + 26, rw - 16, 56, SKYBLUE);
    if (has_astro) {
        DrawTexturePro(astro, src, (Rectangle){ (float)(rx + 12), (float)(ry + 36), 32.0f, 32.0f },
                       (Vector2){ 0.0f, 0.0f }, 0.0f, (Color){ 95, 225, 255, 255 });
    } else {
        DrawRectangle(rx + 16, ry + 38, 18, 24, (Color){ 40, 180, 255, 255 });
    }
    assets_draw_text(gs->assets, "P1 // HOST", rx + 46, ry + 34, 9, WHITE);
    assets_draw_text(gs->assets, "CYAN HUNTER", rx + 46, ry + 48, 9, SKYBLUE);
    assets_draw_text(gs->assets, "READY", rx + 46, ry + 64, 9, GREEN);

    Color p2_border = lobby->p2_ready ? (Color){ 255, 95, 110, 255 } : (Color){ 70, 80, 96, 255 };
    DrawRectangle(rx + 8, ry + 92, rw - 16, 56, (Color){ 26, 18, 30, 255 });
    DrawRectangleLines(rx + 8, ry + 92, rw - 16, 56, p2_border);
    if (has_astro) {
        DrawTexturePro(astro, src, (Rectangle){ (float)(rx + 12), (float)(ry + 102), 32.0f, 32.0f },
                       (Vector2){ 0.0f, 0.0f }, 0.0f,
                       lobby->p2_ready ? (Color){ 255, 115, 130, 255 } : DARKGRAY);
    } else {
        DrawRectangle(rx + 16, ry + 104, 18, 24, lobby->p2_ready ? (Color){ 240, 75, 95, 255 } : DARKGRAY);
    }
    assets_draw_text(gs->assets, "P2 // CLIENT", rx + 46, ry + 100, 9, WHITE);
    assets_draw_text(gs->assets, "CRIMSON HUNTER", rx + 46, ry + 114, 9, p2_border);
    assets_draw_text(gs->assets, lobby->p2_ready ? "READY" : "OPEN SLOT", rx + 46, ry + 130, 9,
                     lobby->p2_ready ? GREEN : GRAY);

    DrawRectangle(14, 214, LUMPER_VIRTUAL_WIDTH - 28, 22, (Color){ 12, 20, 34, 235 });
    DrawRectangleLines(14, 214, LUMPER_VIRTUAL_WIDTH - 28, 22, (Color){ 50, 80, 115, 255 });
    assets_draw_text(gs->assets, lobby->status_msg, 22, 220, 9, GOLD);

    DrawRectangle(0, LUMPER_VIRTUAL_HEIGHT - 24, LUMPER_VIRTUAL_WIDTH, 24, (Color){ 8, 12, 22, 235 });
    DrawLine(0, LUMPER_VIRTUAL_HEIGHT - 24, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT - 24, (Color){ 48, 86, 128, 255 });

    char footer[128];
    snprintf(footer, sizeof(footer), "%s   %s   L/R: Change Value",
             prompt_confirm_text(in->active_device),
             prompt_cancel_text(in->active_device));
    assets_draw_text(gs->assets, footer, 8, LUMPER_VIRTUAL_HEIGHT - 16, 9, LIGHTGRAY);
}