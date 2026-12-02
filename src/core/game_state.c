#include "core/game_state.h"

#include <math.h>
#include <raylib.h>
#include <stdio.h>
#include <string.h>

static void snap_camera_to_player(GameState *gs) {
    float max_x = level_pixel_width(&gs->level) - (float)LUMPER_VIRTUAL_WIDTH;
    float max_y = level_pixel_height(&gs->level) - (float)LUMPER_VIRTUAL_HEIGHT;
    if (max_x < 0.0f) max_x = 0.0f;
    if (max_y < 0.0f) max_y = 0.0f;

    float tx = gs->players[0].body.x - (float)LUMPER_VIRTUAL_WIDTH * 0.42f;
    float ty = gs->players[0].body.y - (float)LUMPER_VIRTUAL_HEIGHT * 0.55f;

    if (tx < 0.0f) tx = 0.0f;
    if (tx > max_x) tx = max_x;
    if (ty < 0.0f) ty = 0.0f;
    if (ty > max_y) ty = max_y;

    gs->cam_pos = (Vector2){ tx, ty };
}

static void update_camera(GameState *gs, float dt) {
    const Player *p = &gs->players[0];
    float max_x = level_pixel_width(&gs->level) - (float)LUMPER_VIRTUAL_WIDTH;
    float max_y = level_pixel_height(&gs->level) - (float)LUMPER_VIRTUAL_HEIGHT;
    if (max_x < 0.0f) max_x = 0.0f;
    if (max_y < 0.0f) max_y = 0.0f;

    float target_x, target_y;
    if (gs->level.boss_door_locked && gs->level.boss_door_x > 0) {
        target_x = (float)(gs->level.boss_door_x * gs->level.tile_size);
        target_y = max_y;
    } else if (p->dead) {
        /* Hold camera steadily centered on the player during death animation */
        target_x = p->body.x - (float)LUMPER_VIRTUAL_WIDTH * 0.5f;
        target_y = p->body.y - (float)LUMPER_VIRTUAL_HEIGHT * 0.5f;
    } else {
        float lookahead = (float)p->facing * 36.0f;
        target_x = p->body.x + lookahead - (float)LUMPER_VIRTUAL_WIDTH * 0.45f;
        target_y = p->body.y - (float)LUMPER_VIRTUAL_HEIGHT * 0.54f;
    }

    if (target_x < 0.0f) target_x = 0.0f;
    if (target_x > max_x) target_x = max_x;
    if (target_y < 0.0f) target_y = 0.0f;
    if (target_y > max_y) target_y = max_y;

    float smooth = 1.0f - expf(-9.0f * dt);
    gs->cam_pos.x += (target_x - gs->cam_pos.x) * smooth;
    gs->cam_pos.y += (target_y - gs->cam_pos.y) * smooth;
}

static void setup_current_level(GameState *gs) {
    gs->world_tick = 0;
    gs->stage_time_sec = 0.0f;
    gs->screen_timer = 0.0f;
    gs->gameover_selected = 0;

    if (gs->shaders) {
        shaders_reset(gs->shaders);
    }

    level_load(&gs->level, gs->current_level);
    projectile_pool_init(&gs->projectiles);
    enemy_pool_populate_level(&gs->enemies, &gs->level);
    player_init(&gs->players[0], 0, gs->level.spawn_p1);
    player_init(&gs->players[1], 1, gs->level.spawn_p2);
    snap_camera_to_player(gs);
}

void game_state_init(GameState *gs, const Assets *assets, const AudioSystem *audio, ShaderSystem *shaders) {
    memset(gs, 0, sizeof(*gs));
    gs->assets = assets;
    gs->audio = audio;
    gs->shaders = shaders;
    gs->screen = SCREEN_START_MENU;
    gs->session_mode = SESSION_OFFLINE_SOLO;
    gs->current_level = 1;

    menu_start_init(&gs->start_menu);
    lobby_init(&gs->lobby);
    menu_pause_init(&gs->pause_menu);
    scene_credits_init(&gs->credits);
    setup_current_level(gs);
}

bool game_state_is_online(const GameState *gs) {
    return gs->session_mode == SESSION_ONLINE_HOST ||
           gs->session_mode == SESSION_ONLINE_CLIENT;
}

const char *game_state_level_name(const GameState *gs) {
    return gs->level.name;
}

void game_state_enter_screen(GameState *gs, GameScreen next_screen) {
    gs->screen = next_screen;
    gs->pause_menu_open = false;
    gs->sim_paused = false;
    gs->screen_timer = 0.0f;
    gs->gameover_selected = 0;
    if (gs->shaders) {
        shaders_reset(gs->shaders);
    }
}

void game_state_start_campaign(GameState *gs, GameSessionMode mode, int level_id) {
    if (level_id < 1) level_id = 1;
    if (level_id > LUMPER_TOTAL_LEVELS) level_id = LUMPER_TOTAL_LEVELS;

    gs->session_mode = mode;
    gs->current_level = level_id;
    gs->pause_menu_open = false;
    gs->sim_paused = false;
    setup_current_level(gs);
    gs->screen = SCREEN_PLAYING;
}

void game_state_restart_level(GameState *gs) {
    setup_current_level(gs);
}

static void simulate_p2_coop_preview(GameState *gs, Renderer *renderer, float dt) {
    Player *p1 = &gs->players[0];
    Player *p2 = &gs->players[1];

    InputState bot_in;
    memset(&bot_in, 0, sizeof(bot_in));

    float dx = (p1->body.x - 28.0f) - p2->body.x;
    if (dx > 18.0f)       bot_in.tick_mask |= INPUT_RIGHT;
    else if (dx < -18.0f) bot_in.tick_mask |= INPUT_LEFT;

    if (fabsf(dx) > 96.0f && p2->body.on_ground) {
        bot_in.tick_mask |= INPUT_DASH;
        bot_in.tick_pressed |= INPUT_DASH;
    }

    if ((p1->body.y < p2->body.y - 24.0f || p2->body.on_wall_right || p2->body.on_wall_left) &&
        (gs->world_tick % 24 == 0)) {
        bot_in.tick_mask |= INPUT_JUMP;
        bot_in.tick_pressed |= INPUT_JUMP;
    }

    if (gs->world_tick % 40 == 0) {
        bot_in.tick_mask |= INPUT_SHOOT;
        bot_in.tick_pressed |= INPUT_SHOOT;
    }

    if (fabsf(p1->body.x - p2->body.x) > 280.0f && !gs->level.boss_door_locked) {
        p2->body.x = p1->body.x - 16.0f;
        p2->body.y = p1->body.y - 12.0f;
        p2->body.vx = 0.0f;
        p2->body.vy = 0.0f;
    }

    player_update(p2, &bot_in, &gs->level, &gs->projectiles, NULL, renderer, true, dt);
}

static void update_playing(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    if (!gs->pause_menu_open) {
        if (input_is_pressed(in, INPUT_PAUSE) && !gs->players[0].dead) {
            gs->pause_menu_open = true;
            menu_pause_reset(&gs->pause_menu);
            audio_play_sfx(gs->audio, SFX_UI_PAUSE_OPEN);
            input_trigger_rumble(in, 0.20f, 0.20f, 0.05f);
        }
    } else {
        menu_pause_update(gs, in, renderer, dt);
        if (gs->screen != SCREEN_PLAYING || gs->quit_requested) {
            renderer_reset_shake(renderer);
            return;
        }
    }

    bool online = game_state_is_online(gs);

    gs->sim_paused = (gs->pause_menu_open && !online);
    if (gs->sim_paused) {
        return;
    }

    if (shaders_in_hitstop(gs->shaders)) {
        return;
    }

    gs->world_tick++;
    gs->stage_time_sec += dt;

    bool accept_p1 = (!gs->pause_menu_open && !gs->players[0].dead);
    int active_players = online ? 2 : 1;

    if (accept_p1 && IsKeyPressed(KEY_F7) && gs->level.boss_door_x > 0 && !gs->level.boss_door_locked) {
        gs->players[0].body.x = (float)((gs->level.boss_door_x - 2) * LUMPER_TILE_SIZE);
        gs->players[0].body.y = 13.0f * (float)LUMPER_TILE_SIZE;
        gs->players[0].body.vx = 0.0f;
        gs->players[0].body.vy = 0.0f;
        snap_camera_to_player(gs);
    }

    /* F6 triggers full Player Death Animation for quick testing */
    if (accept_p1 && IsKeyPressed(KEY_F6)) {
        player_kill(&gs->players[0], &gs->projectiles, gs->audio, renderer, in);
    }

    player_update(&gs->players[0], in, &gs->level, &gs->projectiles, gs->audio, renderer, accept_p1, dt);
    if (online) {
        simulate_p2_coop_preview(gs, renderer, dt);
    }

    projectile_pool_update(&gs->projectiles, &gs->level, dt);
    enemy_pool_update(&gs->enemies, &gs->level, gs->players, active_players,
                      &gs->projectiles, gs->audio, renderer, gs->shaders,
                      in, gs->cam_pos, online, dt);

    update_camera(gs, dt);

    if (!gs->players[0].dead && (gs->players[0].reached_goal || (accept_p1 && IsKeyPressed(KEY_F5)))) {
        renderer_reset_shake(renderer);
        audio_play_sfx(gs->audio, SFX_STAGE_CLEAR);
        game_state_enter_screen(gs, SCREEN_LEVEL_CLEAR);
        return;
    }

    /* Wait until the 1.15s Player Death Animation completes before showing Game Over */
    if (player_death_anim_done(&gs->players[0])) {
        renderer_reset_shake(renderer);
        input_trigger_rumble(in, 0.0f, 0.0f, 0.0f);
        audio_play_sfx(gs->audio, SFX_GAME_OVER);
        game_state_enter_screen(gs, SCREEN_GAME_OVER);
        return;
    }
}

static void render_playing_world(const GameState *gs) {
    level_render(&gs->level, gs->assets, gs->cam_pos, gs->stage_time_sec);
    enemy_pool_render(&gs->enemies, gs->assets, gs->cam_pos);

    if (game_state_is_online(gs)) {
        player_render(&gs->players[1], gs->assets, gs->cam_pos);
    }
    player_render(&gs->players[0], gs->assets, gs->cam_pos);
    projectile_pool_render(&gs->projectiles, gs->assets, gs->cam_pos);
}

static void update_level_clear(GameState *gs, const InputState *in, float dt) {
    gs->screen_timer += dt;
    if (gs->screen_timer < 0.35f) {
        return;
    }

    if (input_is_pressed(in, INPUT_CONFIRM) || input_is_pressed(in, INPUT_JUMP)) {
        audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
        if (gs->current_level >= LUMPER_TOTAL_LEVELS) {
            scene_credits_reset(&gs->credits);
            game_state_enter_screen(gs, SCREEN_CREDITS);
        } else {
            game_state_start_campaign(gs, gs->session_mode, gs->current_level + 1);
        }
    }
}

static void render_level_clear(const GameState *gs, const InputState *in) {
    render_playing_world(gs);
    DrawRectangle(0, 0, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT, (Color){ 6, 12, 24, 195 });

    int bw = 296, bh = 118;
    int bx = (LUMPER_VIRTUAL_WIDTH - bw) / 2;
    int by = (LUMPER_VIRTUAL_HEIGHT - bh) / 2;

    DrawRectangle(bx, by, bw, bh, (Color){ 12, 22, 38, 242 });
    DrawRectangleLines(bx, by, bw, bh, (Color){ 80, 255, 180, 255 });

    char hdr[64];
    snprintf(hdr, sizeof(hdr), "STAGE 0%d CLEARED!", gs->current_level);
    int hw = assets_measure_text(gs->assets, hdr, 18);
    assets_draw_text(gs->assets, hdr, (LUMPER_VIRTUAL_WIDTH - hw) / 2, by + 16, 18, (Color){ 80, 255, 180, 255 });

    int nw = assets_measure_text(gs->assets, gs->level.name, 10);
    assets_draw_text(gs->assets, gs->level.name, (LUMPER_VIRTUAL_WIDTH - nw) / 2, by + 46, 10, WHITE);

    char tbuf[48];
    snprintf(tbuf, sizeof(tbuf), "CLEAR TIME: %.1fs", gs->stage_time_sec);
    int tw = assets_measure_text(gs->assets, tbuf, 10);
    assets_draw_text(gs->assets, tbuf, (LUMPER_VIRTUAL_WIDTH - tw) / 2, by + 64, 10, GOLD);

    const char *next_msg = (gs->current_level >= LUMPER_TOTAL_LEVELS)
                               ? "Press Confirm to view CREDITS"
                               : "Press Confirm for NEXT STAGE";
    if (in->active_device == INPUT_DEVICE_GAMEPAD_XBOX) {
        next_msg = (gs->current_level >= LUMPER_TOTAL_LEVELS)
                       ? "Press [A] to view CREDITS"
                       : "Press [A] for NEXT STAGE";
    }
    int mw = assets_measure_text(gs->assets, next_msg, 10);
    assets_draw_text(gs->assets, next_msg, (LUMPER_VIRTUAL_WIDTH - mw) / 2, by + 90, 10, SKYBLUE);
}

static void update_game_over(GameState *gs, const InputState *in, float dt) {
    gs->screen_timer += dt;
    if (input_is_pressed(in, INPUT_UP) || input_is_pressed(in, INPUT_DOWN)) {
        gs->gameover_selected = 1 - gs->gameover_selected;
        audio_play_sfx(gs->audio, SFX_UI_MOVE);
    }

    if (gs->screen_timer >= 0.25f) {
        if (input_is_pressed(in, INPUT_CANCEL)) {
            audio_play_sfx(gs->audio, SFX_UI_CANCEL);
            game_state_enter_screen(gs, SCREEN_START_MENU);
            return;
        }
        if (input_is_pressed(in, INPUT_CONFIRM)) {
            audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
            if (gs->gameover_selected == 0) {
                game_state_start_campaign(gs, gs->session_mode, gs->current_level);
            } else {
                game_state_enter_screen(gs, SCREEN_START_MENU);
            }
        }
    }
}

static void render_game_over(const GameState *gs, const InputState *in) {
    DrawRectangle(0, 0, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT, (Color){ 16, 8, 12, 255 });

    const char *hdr = "MISSION FAILED";
    int hw = assets_measure_text(gs->assets, hdr, 22);
    assets_draw_text(gs->assets, hdr, (LUMPER_VIRTUAL_WIDTH - hw) / 2, 72, 22, (Color){ 245, 72, 88, 255 });

    const char *opts[2] = { "RETRY STAGE", "RETURN TO TITLE" };
    for (int i = 0; i < 2; ++i) {
        bool sel = (i == gs->gameover_selected);
        int oy = 128 + i * 24;
        int ow = 160;
        int ox = (LUMPER_VIRTUAL_WIDTH - ow) / 2;
        if (sel) {
            DrawRectangle(ox, oy - 4, ow, 20, (Color){ 78, 22, 32, 255 });
            DrawRectangleLines(ox, oy - 4, ow, 20, (Color){ 255, 110, 120, 255 });
            assets_draw_text(gs->assets, ">", ox + 8, oy + 1, 10, GOLD);
        }
        assets_draw_text(gs->assets, opts[i], ox + 22, oy + 1, 10, sel ? WHITE : GRAY);
    }

    const char *hint = (in->active_device == INPUT_DEVICE_KEYBOARD)
                           ? "[Enter/Z] Confirm   [Esc] Title"
                           : "[A] Confirm   [B] Title";
    int htw = assets_measure_text(gs->assets, hint, 9);
    assets_draw_text(gs->assets, hint, (LUMPER_VIRTUAL_WIDTH - htw) / 2, 212, 9, LIGHTGRAY);
}

void game_state_update(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    switch (gs->screen) {
        case SCREEN_START_MENU:
            menu_start_update(gs, in, dt);
            break;
        case SCREEN_LOBBY:
            lobby_update(gs, in, dt);
            break;
        case SCREEN_PLAYING:
            update_playing(gs, in, renderer, dt);
            break;
        case SCREEN_LEVEL_CLEAR:
            update_level_clear(gs, in, dt);
            break;
        case SCREEN_GAME_OVER:
            update_game_over(gs, in, dt);
            break;
        case SCREEN_CREDITS:
            scene_credits_update(gs, in, dt);
            break;
        default:
            break;
    }
}

void game_state_render(const GameState *gs, const InputState *in, const Renderer *renderer) {
    switch (gs->screen) {
        case SCREEN_START_MENU:
            menu_start_render(gs, in);
            break;
        case SCREEN_LOBBY:
            lobby_render(gs, in);
            break;
        case SCREEN_PLAYING:
            render_playing_world(gs);
            hud_render(gs, in);
            if (gs->pause_menu_open) {
                menu_pause_render(gs, in, renderer);
            }
            break;
        case SCREEN_LEVEL_CLEAR:
            render_level_clear(gs, in);
            break;
        case SCREEN_GAME_OVER:
            render_game_over(gs, in);
            break;
        case SCREEN_CREDITS:
            scene_credits_render(gs, in);
            break;
        default:
            break;
    }
}