#include "core/game_state.h"
#include "net/net_protocol.h"

#include <math.h>
#include <raylib.h>
#include <stdio.h>
#include <string.h>

int game_state_local_slot(const GameState *gs) {
    return (gs->session_mode == SESSION_ONLINE_CLIENT) ? 1 : 0;
}

static void snap_camera_to_local_player(GameState *gs) {
    int slot = game_state_local_slot(gs);
    const Player *p = &gs->players[slot];

    float max_x = level_pixel_width(&gs->level) - (float)LUMPER_VIRTUAL_WIDTH;
    float max_y = level_pixel_height(&gs->level) - (float)LUMPER_VIRTUAL_HEIGHT;
    if (max_x < 0.0f) max_x = 0.0f;
    if (max_y < 0.0f) max_y = 0.0f;

    float tx = p->body.x - (float)LUMPER_VIRTUAL_WIDTH * 0.42f;
    float ty = p->body.y - (float)LUMPER_VIRTUAL_HEIGHT * 0.55f;

    if (tx < 0.0f) tx = 0.0f;
    if (tx > max_x) tx = max_x;
    if (ty < 0.0f) ty = 0.0f;
    if (ty > max_y) ty = max_y;

    gs->cam_pos = (Vector2){ tx, ty };
}

static void update_camera(GameState *gs, float dt) {
    int slot = game_state_local_slot(gs);
    const Player *p = &gs->players[slot];

    /* If local player died in Co-op while teammate is still alive, watch teammate */
    if (game_state_is_online(gs) && player_death_anim_done(p) && !gs->players[1 - slot].dead) {
        p = &gs->players[1 - slot];
    }

    float max_x = level_pixel_width(&gs->level) - (float)LUMPER_VIRTUAL_WIDTH;
    float max_y = level_pixel_height(&gs->level) - (float)LUMPER_VIRTUAL_HEIGHT;
    if (max_x < 0.0f) max_x = 0.0f;
    if (max_y < 0.0f) max_y = 0.0f;

    float target_x, target_y;
    if (gs->level.boss_door_locked && gs->level.boss_door_x > 0) {
        target_x = (float)(gs->level.boss_door_x * gs->level.tile_size);
        target_y = max_y;
    } else if (p->dead) {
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

static void setup_current_level(GameState *gs, bool use_checkpoint) {
    gs->world_tick = 0;
    gs->stage_time_sec = 0.0f;
    gs->screen_timer = 0.0f;
    gs->gameover_selected = 0;
    gs->prev_remote_mask = 0;
    gs->client_disconnected = false;
    gs->disconnect_selected = 0;
    gs->disconnect_timer = 0.0f;

    if (gs->shaders) {
        shaders_reset(gs->shaders);
    }

    level_load(&gs->level, gs->current_level);
    projectile_pool_init(&gs->projectiles);
    projectile_pool_set_net_broadcast(
        &gs->projectiles,
        (gs->session_mode == SESSION_ONLINE_HOST) ? gs->net : NULL);
    enemy_pool_populate_level(&gs->enemies, &gs->level, game_state_is_online(gs));

    Vector2 sp1 = gs->level.spawn_p1;
    Vector2 sp2 = gs->level.spawn_p2;
    if (use_checkpoint && gs->checkpoint_reached && gs->checkpoint_level == gs->current_level) {
        gs->level.checkpoint_active = true;
        gs->level.checkpoint_pos = gs->checkpoint_pos;
        sp1 = gs->checkpoint_pos;
        sp2 = gs->checkpoint_pos;
        int tx_r = (int)floorf((sp1.x + 16.0f) / (float)gs->level.tile_size);
        int ty_c = (int)floorf((sp1.y + 8.0f) / (float)gs->level.tile_size);
        if (!level_is_solid(&gs->level, tx_r, ty_c)) {
            sp2.x += 14.0f;
        }
    } else {
        gs->checkpoint_reached = false;
        gs->checkpoint_level = gs->current_level;
    }

    player_init(&gs->players[0], 0, sp1);
    player_init(&gs->players[1], 1, sp2);
    snap_camera_to_local_player(gs);
}

void game_state_init(GameState *gs,
                     const Assets *assets,
                     const AudioSystem *audio,
                     ShaderSystem *shaders,
                     NetSession *net) {
    memset(gs, 0, sizeof(*gs));
    gs->assets = assets;
    gs->audio = audio;
    gs->shaders = shaders;
    gs->net = net;
    gs->screen = SCREEN_START_MENU;
    gs->session_mode = SESSION_OFFLINE_SOLO;
    gs->current_level = 1;

    menu_start_init(&gs->start_menu);
    lobby_init(&gs->lobby);
    menu_pause_init(&gs->pause_menu);
    scene_credits_init(&gs->credits);
    setup_current_level(gs, false);
}

bool game_state_is_online(const GameState *gs) {
    return gs->session_mode == SESSION_ONLINE_HOST ||
           gs->session_mode == SESSION_ONLINE_CLIENT;
}

const char *game_state_level_name(const GameState *gs) {
    return gs->level.name;
}

void game_state_enter_screen(GameState *gs, GameScreen next_screen) {
    if (next_screen == SCREEN_START_MENU && gs->net) {
        net_session_disconnect(gs->net);
        gs->session_mode = SESSION_OFFLINE_SOLO;
    }
    gs->screen = next_screen;
    gs->pause_menu_open = false;
    gs->sim_paused = false;
    gs->client_disconnected = false;
    gs->disconnect_selected = 0;
    gs->disconnect_timer = 0.0f;
    gs->screen_timer = 0.0f;
    gs->gameover_selected = 0;
    if (next_screen == SCREEN_START_MENU || next_screen == SCREEN_LOBBY) {
        gs->net_banner_timer = 0.0f;
        gs->net_banner_text[0] = '\0';
        gs->checkpoint_reached = false;
    } else if (next_screen == SCREEN_LEVEL_CLEAR) {
        gs->checkpoint_reached = false;
    }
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
    gs->net_banner_timer = 0.0f;
    gs->net_banner_text[0] = '\0';
    setup_current_level(gs, false);
    gs->screen = SCREEN_PLAYING;
}

void game_state_restart_level(GameState *gs) {
    setup_current_level(gs, false);
    if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
        net_session_host_launch_game(gs->net, gs->current_level);
    }
}

/* Phase 6C-2: Detect mid-game disconnects cleanly for both Host and Client */
static bool handle_midgame_disconnect(GameState *gs, const InputState *in, Renderer *renderer) {
    if (gs->session_mode == SESSION_ONLINE_HOST) {
        if (!gs->net || !gs->net->peer_connected) {
            gs->session_mode = SESSION_OFFLINE_SOLO;
            projectile_pool_set_net_broadcast(&gs->projectiles, NULL);
            if (gs->net) {
                net_session_disconnect(gs->net);
            }
            snprintf(gs->net_banner_text, sizeof(gs->net_banner_text),
                     "P2 DISCONNECTED - CONTINUING SOLO");
            gs->net_banner_timer = 5.5f;
            audio_play_sfx(gs->audio, SFX_UI_ERROR);
        }
        return false;
    }

    if (gs->session_mode == SESSION_ONLINE_CLIENT) {
        if (!gs->net || !gs->net->peer_connected) {
            if (!gs->client_disconnected) {
                gs->client_disconnected = true;
                gs->disconnect_selected = 0;
                gs->disconnect_timer = 0.0f;
                gs->pause_menu_open = false;
                gs->sim_paused = false;
                renderer_reset_shake(renderer);
                if (in) {
                    input_trigger_rumble(in, 0.0f, 0.0f, 0.0f);
                }
                audio_play_sfx(gs->audio, SFX_UI_ERROR);
            }
            return true;
        }
    }

    return false;
}

static void update_client_disconnect_modal(GameState *gs, const InputState *in, float dt) {
    gs->disconnect_timer += dt;

    if (input_is_pressed(in, INPUT_UP) || input_is_pressed(in, INPUT_DOWN)) {
        gs->disconnect_selected = 1 - gs->disconnect_selected;
        audio_play_sfx(gs->audio, SFX_UI_MOVE);
    }

    if (gs->disconnect_timer < 0.25f) {
        return;
    }

    if (input_is_pressed(in, INPUT_CANCEL)) {
        audio_play_sfx(gs->audio, SFX_UI_CANCEL);
        game_state_enter_screen(gs, SCREEN_START_MENU);
        return;
    }

    if (input_is_pressed(in, INPUT_CONFIRM) || input_is_pressed(in, INPUT_JUMP)) {
        audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
        if (gs->disconnect_selected == 0) {
            /* Keep net->status_text intact in Lobby so user sees disconnect reason */
            gs->session_mode = SESSION_OFFLINE_SOLO;
            game_state_enter_screen(gs, SCREEN_LOBBY);
        } else {
            game_state_enter_screen(gs, SCREEN_START_MENU);
        }
    }
}

static void render_client_disconnect_modal(const GameState *gs, const InputState *in) {
    DrawRectangle(0, 0, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT, (Color){ 6, 8, 16, 205 });

    int bw = 308, bh = 132;
    int bx = (LUMPER_VIRTUAL_WIDTH - bw) / 2;
    int by = (LUMPER_VIRTUAL_HEIGHT - bh) / 2;

    DrawRectangle(bx, by, bw, bh, (Color){ 18, 12, 20, 246 });
    DrawRectangleLines(bx, by, bw, bh, (Color){ 255, 76, 96, 255 });

    const char *hdr = "CONNECTION TO HOST LOST";
    int hw = assets_measure_text(gs->assets, hdr, 14);
    assets_draw_text(gs->assets, hdr, (LUMPER_VIRTUAL_WIDTH - hw) / 2, by + 14, 14,
                     (Color){ 255, 86, 102, 255 });

    const char *sub = (gs->net && gs->net->status_text[0] != '\0')
                          ? gs->net->status_text
                          : "Host closed the session or timed out.";
    int sw = assets_measure_text(gs->assets, sub, 8);
    assets_draw_text(gs->assets, sub, (LUMPER_VIRTUAL_WIDTH - sw) / 2, by + 38, 8, LIGHTGRAY);

    const char *opts[2] = { "RETURN TO LOBBY", "RETURN TO TITLE" };
    for (int i = 0; i < 2; ++i) {
        bool sel = (i == gs->disconnect_selected);
        int ow = 166;
        int ox = (LUMPER_VIRTUAL_WIDTH - ow) / 2;
        int oy = by + 58 + i * 23;
        if (sel) {
            DrawRectangle(ox, oy - 3, ow, 19, (Color){ 76, 22, 34, 255 });
            DrawRectangleLines(ox, oy - 3, ow, 19, (Color){ 255, 118, 128, 255 });
            assets_draw_text(gs->assets, ">", ox + 8, oy + 1, 10, GOLD);
        }
        assets_draw_text(gs->assets, opts[i], ox + 22, oy + 1, 10, sel ? WHITE : GRAY);
    }

    const char *hint = (in->active_device == INPUT_DEVICE_KEYBOARD)
                           ? "[Enter/Z] Confirm   [Esc] Title"
                           : "[A] Confirm   [B] Title";
    int htw = assets_measure_text(gs->assets, hint, 8);
    assets_draw_text(gs->assets, hint, (LUMPER_VIRTUAL_WIDTH - htw) / 2, by + bh - 17, 8, SKYBLUE);
}

/* Pack Host's authoritative world into a single MTU-safe snapshot packet and flush */
static void host_broadcast_world_snap(GameState *gs, uint8_t screen_state) {
    if (!gs->net || !gs->net->peer_connected) return;

    NetWorldSnap snap;
    memset(&snap, 0, sizeof(snap));

    snap.tick           = (uint32_t)gs->world_tick;
    snap.stage_time_sec = gs->stage_time_sec;
    snap.level_id       = (uint8_t)gs->current_level;
    snap.screen_state   = screen_state;

    uint8_t wf = 0u;
    if (gs->level.boss_door_locked)  wf |= NET_WFLAG_BOSS_LOCKED;
    if (gs->level.boss_defeated)     wf |= NET_WFLAG_BOSS_DEFEATED;
    if (gs->level.checkpoint_active) wf |= NET_WFLAG_CHECKPOINT;
    snap.world_flags = wf;

    player_pack_net_snap(&gs->players[0], &snap.players[0]);
    player_pack_net_snap(&gs->players[1], &snap.players[1]);
    enemy_pool_pack_net_snap(&gs->enemies, &snap);

    uint8_t prc = 0;
    for (int i = 0; i < MAX_PROJECTILES && prc < NET_MAX_SNAP_PROJS; ++i) {
        const Projectile *pr = &gs->projectiles.items[i];
        if (!pr->active) continue;
        NetProjSnap *np = &snap.projs[prc++];
        np->kind       = (uint8_t)pr->kind;
        np->owner_slot = (int8_t)pr->owner_slot;
        np->x          = pr->x;
        np->y          = pr->y;
        np->vx         = pr->vx;
        np->vy         = pr->vy;
    }
    snap.proj_count = prc;

    net_session_send_world_snap(gs->net, &snap);
    net_session_flush(gs->net);
}

/* Drain synchronized Host VFX, Callouts, SFX & Hit-Frame Shader events on Client */
static void client_drain_fx_events(GameState *gs, const InputState *in, Renderer *renderer) {
    if (!gs->net) return;

    NetFxEvent ev;
    while (net_session_pop_fx_event(gs->net, &ev)) {
        switch (ev.type) {
            case NET_FX_VFX:
                if (ev.subtype <= (uint8_t)VFX_EXPLOSION_BIG) {
                    vfx_spawn(&gs->projectiles,
                              (VfxKind)ev.subtype,
                              ev.x,
                              ev.y,
                              (ev.flags & 1u) ? -1 : 1);
                }
                break;

            case NET_FX_POPTEXT:
                pop_text_spawn(&gs->projectiles,
                               ev.text,
                               ev.x,
                               ev.y,
                               (ev.flags & 1u) != 0);
                break;

            case NET_FX_HITFRAME: {
                float strength = ev.a;
                if (strength < 0.1f) strength = 0.1f;
                if (strength > 2.0f) strength = 2.0f;
                float hitstop = ev.b;
                if (hitstop < 0.0f) hitstop = 0.0f;
                if (hitstop > 0.25f) hitstop = 0.25f;
                bool inv = (ev.flags & 1u) != 0;

                Vector2 vpos = { ev.x - gs->cam_pos.x, ev.y - gs->cam_pos.y };
                shaders_trigger_hit_frame(gs->shaders, vpos, strength, inv, hitstop);

                renderer_add_shake(renderer,
                                   inv ? (5.0f * strength) : (2.6f * strength),
                                   inv ? 0.22f : 0.14f);
                input_trigger_rumble(in,
                                     inv ? 0.78f : 0.38f,
                                     inv ? 0.60f : 0.28f,
                                     inv ? 0.14f : 0.08f);
                break;
            }

            case NET_FX_SFX:
                if (ev.subtype < (uint8_t)SFX_COUNT) {
                    float pitch = ev.a;
                    float vol = ev.b;
                    if (pitch < 0.25f) pitch = 0.25f;
                    if (pitch > 3.0f)  pitch = 3.0f;
                    if (vol < 0.0f)    vol = 0.0f;
                    if (vol > 1.5f)    vol = 1.5f;
                    audio_play_sfx_pitch(gs->audio, (SfxId)ev.subtype, pitch, vol);
                }
                break;

            case NET_FX_TILE_BREAK:
                level_break_tile(&gs->level, (int)ev.subtype, (int)ev.flags);
                break;

            case NET_FX_NONE:
            default:
                break;
        }
    }
}

/* Apply Host snapshot cleanly on the Client */
static void client_apply_world_snap(GameState *gs, const NetWorldSnap *snap, Renderer *renderer) {
    if ((int)snap->level_id >= 1 && (int)snap->level_id <= LUMPER_TOTAL_LEVELS &&
        (int)snap->level_id != gs->current_level) {
        gs->current_level = (int)snap->level_id;
        setup_current_level(gs, false);
    }

    gs->world_tick     = (uint64_t)snap->tick;
    gs->stage_time_sec = snap->stage_time_sec;
    gs->level.boss_door_locked  = (snap->world_flags & NET_WFLAG_BOSS_LOCKED) != 0;
    gs->level.boss_defeated     = (snap->world_flags & NET_WFLAG_BOSS_DEFEATED) != 0;
    gs->level.checkpoint_active = (snap->world_flags & NET_WFLAG_CHECKPOINT) != 0;

    player_apply_net_snap(&gs->players[0], &snap->players[0], NULL);
    player_apply_net_snap(&gs->players[1], &snap->players[1], NULL);
    if (snap->tick <= 5u && fabsf(gs->players[1].body.x - gs->cam_pos.x) > 360.0f) {
        snap_camera_to_local_player(gs);
    }
    enemy_pool_apply_net_snap(&gs->enemies, snap, NULL);

    for (int i = 0; i < MAX_PROJECTILES; ++i) {
        if (i < (int)snap->proj_count) {
            Projectile *pr = &gs->projectiles.items[i];
            const NetProjSnap *np = &snap->projs[i];
            bool fresh = (!pr->active || (uint8_t)pr->kind != np->kind);
            pr->active     = true;
            pr->kind       = (ProjectileKind)np->kind;
            pr->owner_slot = (int)np->owner_slot;
            pr->x          = np->x;
            pr->y          = np->y;
            pr->vx         = np->vx;
            pr->vy         = np->vy;
            if (fresh) {
                pr->anim_time = 0.0f;
            }
            switch (pr->kind) {
                case PROJ_PLAYER_CHARGE2:  pr->w = 22.0f; pr->h = 14.0f; break;
                case PROJ_PLAYER_CHARGE1:  pr->w = 14.0f; pr->h = 8.0f;  break;
                case PROJ_ENEMY_SHOCKWAVE: pr->w = 14.0f; pr->h = 12.0f; break;
                case PROJ_ENEMY_LASER:     pr->w = 18.0f; pr->h = 6.0f;  break;
                case PROJ_ENEMY_ORB:       pr->w = 7.0f;  pr->h = 7.0f;  break;
                default:                   pr->w = 8.0f;  pr->h = 5.0f;  break;
            }
        } else {
            gs->projectiles.items[i].active = false;
        }
    }

    if (snap->screen_state == NET_SCREEN_LEVEL_CLEAR && gs->screen == SCREEN_PLAYING) {
        renderer_reset_shake(renderer);
        audio_play_sfx(gs->audio, SFX_STAGE_CLEAR);
        game_state_enter_screen(gs, SCREEN_LEVEL_CLEAR);
    } else if (snap->screen_state == NET_SCREEN_GAME_OVER && gs->screen == SCREEN_PLAYING) {
        renderer_reset_shake(renderer);
        audio_play_sfx(gs->audio, SFX_GAME_OVER);
        game_state_enter_screen(gs, SCREEN_GAME_OVER);
    }
}

/* Check if Host reliably sent a stage change / restart / credits launch */
static bool check_client_host_launch(GameState *gs, Renderer *renderer) {
    if (gs->session_mode != SESSION_ONLINE_CLIENT || !gs->net) {
        return false;
    }
    int next_lvl = 1;
    if (!net_session_consume_start_game(gs->net, &next_lvl)) {
        return false;
    }
    renderer_reset_shake(renderer);
    audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
    if (next_lvl == (int)LUMPER_NET_LEVEL_CREDITS) {
        scene_credits_reset(&gs->credits);
        game_state_enter_screen(gs, SCREEN_CREDITS);
    } else {
        game_state_start_campaign(gs, SESSION_ONLINE_CLIENT, next_lvl);
    }
    return true;
}

static void update_playing_client(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    if (check_client_host_launch(gs, renderer)) {
        return;
    }

    /* 1. Stream P2 local inputs to Host at 60 Hz (zeroed while Pause Menu is open) */
    uint16_t send_mask = (!gs->pause_menu_open && !gs->players[1].dead)
                             ? input_get_tick_mask(in)
                             : 0u;
    net_session_send_client_input(gs->net, send_mask);
    net_session_flush(gs->net);

    /* 2. Apply latest authoritative snapshot from Host */
    NetWorldSnap snap;
    if (net_session_consume_world_snap(gs->net, &snap)) {
        client_apply_world_snap(gs, &snap, renderer);
        if (gs->screen != SCREEN_PLAYING) {
            return;
        }
    }

    /* 3. Drain synchronized combat FX, callouts, SFX & Hit-Frame Shader events */
    client_drain_fx_events(gs, in, renderer);

    /* 4. Advance local animations & transient FX unless frozen in Hit-Stop */
    if (!shaders_in_hitstop(gs->shaders)) {
        player_update_client_visuals(&gs->players[0], dt);
        player_update_client_visuals(&gs->players[1], dt);
        enemy_pool_update_client_visuals(&gs->enemies, dt);
        projectile_pool_update_fx_only(&gs->projectiles, dt);
        update_camera(gs, dt);
    }
}

static void update_playing(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    if (handle_midgame_disconnect(gs, in, renderer)) {
        update_client_disconnect_modal(gs, in, dt);
        return;
    }

    int local_slot = game_state_local_slot(gs);

    if (!gs->pause_menu_open) {
        if (input_is_pressed(in, INPUT_PAUSE) && !gs->players[local_slot].dead) {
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

    /* Online mode NEVER freezes simulation while Pause Menu is open */
    gs->sim_paused = (gs->pause_menu_open && !online);
    if (gs->sim_paused) {
        return;
    }

    /* Client branch: streams inputs + applies Host snapshots & FX */
    if (gs->session_mode == SESSION_ONLINE_CLIENT) {
        update_playing_client(gs, in, renderer, dt);
        return;
    }

    /* Host & Solo branch: authoritative 60 Hz simulation */
    if (shaders_in_hitstop(gs->shaders)) {
        if (gs->session_mode == SESSION_ONLINE_HOST) {
            host_broadcast_world_snap(gs, NET_SCREEN_PLAYING);
        }
        return;
    }

    gs->world_tick++;
    gs->stage_time_sec += dt;

    bool accept_p1 = (!gs->pause_menu_open && !gs->players[0].dead);
    int active_players = online ? 2 : 1;

#ifdef LUMPER_DEV_KEYS
    if (accept_p1 && IsKeyPressed(KEY_F7) && gs->level.boss_door_x > 0 && !gs->level.boss_door_locked) {
        gs->players[0].body.x = (float)((gs->level.boss_door_x - 2) * LUMPER_TILE_SIZE);
        gs->players[0].body.y = 13.0f * (float)LUMPER_TILE_SIZE;
        gs->players[0].body.vx = 0.0f;
        gs->players[0].body.vy = 0.0f;
        if (online && !gs->players[1].dead) {
            gs->players[1].body.x = (float)((gs->level.boss_door_x - 3) * LUMPER_TILE_SIZE);
            gs->players[1].body.y = 13.0f * (float)LUMPER_TILE_SIZE;
            gs->players[1].body.vx = 0.0f;
            gs->players[1].body.vy = 0.0f;
        }
        snap_camera_to_local_player(gs);
    }

    if (!gs->pause_menu_open && IsKeyPressed(KEY_F6)) {
        if (online && IsKeyDown(KEY_LEFT_SHIFT) && !gs->players[1].dead) {
            player_kill(&gs->players[1], &gs->projectiles, gs->audio, NULL, NULL);
        } else if (!gs->players[0].dead) {
            player_kill(&gs->players[0], &gs->projectiles, gs->audio, renderer, in);
        }
    }
#endif

    player_update(&gs->players[0], in, &gs->level, &gs->projectiles, gs->audio, renderer, accept_p1, dt);

    if (gs->session_mode == SESSION_ONLINE_HOST) {
        uint16_t cur_mask = net_session_get_remote_input_mask(gs->net);
        InputState p2_in;
        memset(&p2_in, 0, sizeof(p2_in));
        p2_in.gamepad_id = -1;
        p2_in.tick_mask     = cur_mask;
        p2_in.tick_pressed  = (uint16_t)(cur_mask & (uint16_t)(~gs->prev_remote_mask));
        p2_in.tick_released = (uint16_t)(gs->prev_remote_mask & (uint16_t)(~cur_mask));
        gs->prev_remote_mask = cur_mask;

        player_update(&gs->players[1], &p2_in, &gs->level, &gs->projectiles,
                      gs->audio, NULL, !gs->players[1].dead, dt);
    }

    /* Phase 7A: Activate Mid-Stage Checkpoint when either living hunter touches C tile */
    if (!gs->level.checkpoint_active) {
        for (int i = 0; i < active_players; ++i) {
            if (!gs->players[i].dead && gs->players[i].body.touching_checkpoint) {
                float cpx = (float)(gs->players[i].body.checkpoint_tx * gs->level.tile_size);
                float cpy = (float)((gs->players[i].body.checkpoint_ty + 1) * gs->level.tile_size) - 20.0f;
                if (cpy < 16.0f) cpy = 16.0f;
                gs->level.checkpoint_active = true;
                gs->level.checkpoint_pos = (Vector2){ cpx, cpy };
                gs->checkpoint_reached = true;
                gs->checkpoint_level = gs->current_level;
                gs->checkpoint_pos = gs->level.checkpoint_pos;
                vfx_spawn(&gs->projectiles, VFX_SPARKS, cpx + 8.0f, cpy + 10.0f, 1);
                pop_text_spawn(&gs->projectiles, "CHECKPOINT!", cpx + 8.0f, cpy - 10.0f, true);
                audio_play_sfx(gs->audio, SFX_PICKUP);
                audio_play_sfx_pitch(gs->audio, SFX_CHARGE_READY, 1.18f, 0.72f);
                break;
            }
        }
    }

    projectile_pool_update(&gs->projectiles, &gs->level, dt);

    /* Phase 7A: Spawn hidden Energy Packs & sync broken Cracked Blocks to Client */
    for (int i = 0; i < gs->projectiles.broken_tile_count; ++i) {
        int btx = gs->projectiles.broken_tiles[i].tx;
        int bty = gs->projectiles.broken_tiles[i].ty;
        float bx = ((float)btx + 0.5f) * (float)gs->level.tile_size;
        float by = ((float)bty + 0.5f) * (float)gs->level.tile_size;
        enemy_pool_spawn_pickup(&gs->enemies, bx, by);
        audio_play_sfx_pitch(gs->audio, SFX_EXPLOSION_SMALL, 1.12f, 0.82f);
        renderer_add_shake(renderer, 1.8f, 0.08f);
        if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
            net_session_emit_tile_break(gs->net, (uint8_t)btx, (uint8_t)bty);
        }
    }

    enemy_pool_update(&gs->enemies, &gs->level, gs->players, active_players,
                      &gs->projectiles, gs->audio, renderer, gs->shaders,
                      in, gs->cam_pos, online, dt);

    /* Phase 6C-2: Co-op Teammate Auto-Revive when one hunter falls & teammate survives */
    if (gs->session_mode == SESSION_ONLINE_HOST) {
        for (int i = 0; i < LUMPER_MAX_PLAYERS; ++i) {
            Player *fallen = &gs->players[i];
            const Player *mate = &gs->players[1 - i];
            if (player_death_anim_done(fallen) && !mate->dead &&
                player_revive_remaining(fallen) <= 0.0f) {
                if (player_revive(fallen, mate, &gs->level, &gs->projectiles, gs->audio) && i == 0) {
                    input_trigger_rumble(in, 0.35f, 0.50f, 0.10f);
                }
            }
        }
    }

    update_camera(gs, dt);

    bool goal_reached = (!gs->players[0].dead && gs->players[0].reached_goal) ||
                        (online && !gs->players[1].dead && gs->players[1].reached_goal)
#ifdef LUMPER_DEV_KEYS
                        || (accept_p1 && IsKeyPressed(KEY_F5))
#endif
                        ;

    if (goal_reached) {
        if (gs->session_mode == SESSION_ONLINE_HOST) {
            host_broadcast_world_snap(gs, NET_SCREEN_LEVEL_CLEAR);
        }
        renderer_reset_shake(renderer);
        audio_play_sfx(gs->audio, SFX_STAGE_CLEAR);
        game_state_enter_screen(gs, SCREEN_LEVEL_CLEAR);
        return;
    }

    bool all_dead = player_death_anim_done(&gs->players[0]) &&
                    (!online || player_death_anim_done(&gs->players[1]));

    if (all_dead) {
        if (gs->session_mode == SESSION_ONLINE_HOST) {
            host_broadcast_world_snap(gs, NET_SCREEN_GAME_OVER);
        }
        renderer_reset_shake(renderer);
        input_trigger_rumble(in, 0.0f, 0.0f, 0.0f);
        audio_play_sfx(gs->audio, SFX_GAME_OVER);
        game_state_enter_screen(gs, SCREEN_GAME_OVER);
        return;
    }

    if (gs->session_mode == SESSION_ONLINE_HOST) {
        host_broadcast_world_snap(gs, NET_SCREEN_PLAYING);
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

static void update_level_clear(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    gs->screen_timer += dt;

    if (handle_midgame_disconnect(gs, in, renderer)) {
        update_client_disconnect_modal(gs, in, dt);
        return;
    }

    if (gs->session_mode == SESSION_ONLINE_CLIENT) {
        check_client_host_launch(gs, renderer);
        return;
    }

    if (gs->session_mode == SESSION_ONLINE_HOST && (gs->world_tick % 10 == 0)) {
        host_broadcast_world_snap(gs, NET_SCREEN_LEVEL_CLEAR);
    }

    if (gs->screen_timer < 0.35f) {
        return;
    }

    if (input_is_pressed(in, INPUT_CONFIRM) || input_is_pressed(in, INPUT_JUMP)) {
        audio_play_sfx(gs->audio, SFX_UI_CONFIRM);
        if (gs->current_level >= LUMPER_TOTAL_LEVELS) {
            if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
                net_session_host_launch_credits(gs->net);
            }
            scene_credits_reset(&gs->credits);
            game_state_enter_screen(gs, SCREEN_CREDITS);
        } else {
            int next_id = gs->current_level + 1;
            if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
                net_session_host_launch_game(gs->net, next_id);
            }
            game_state_start_campaign(gs, gs->session_mode, next_id);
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

    const char *next_msg = "Press Confirm for NEXT STAGE";
    if (gs->session_mode == SESSION_ONLINE_CLIENT) {
        next_msg = "Waiting for Host to launch next stage...";
    } else if (gs->current_level >= LUMPER_TOTAL_LEVELS) {
        next_msg = (in->active_device == INPUT_DEVICE_GAMEPAD_XBOX)
                       ? "Press [A] to view CREDITS"
                       : "Press Confirm to view CREDITS";
    } else if (in->active_device == INPUT_DEVICE_GAMEPAD_XBOX) {
        next_msg = "Press [A] for NEXT STAGE";
    }

    int mw = assets_measure_text(gs->assets, next_msg, 10);
    assets_draw_text(gs->assets, next_msg, (LUMPER_VIRTUAL_WIDTH - mw) / 2, by + 90, 10, SKYBLUE);

    if (gs->client_disconnected) {
        render_client_disconnect_modal(gs, in);
    }
}

static void update_game_over(GameState *gs, const InputState *in, Renderer *renderer, float dt) {
    gs->screen_timer += dt;

    if (handle_midgame_disconnect(gs, in, renderer)) {
        update_client_disconnect_modal(gs, in, dt);
        return;
    }

    if (gs->session_mode == SESSION_ONLINE_CLIENT) {
        if (check_client_host_launch(gs, renderer)) {
            return;
        }
        if (gs->screen_timer >= 0.25f && input_is_pressed(in, INPUT_CANCEL)) {
            audio_play_sfx(gs->audio, SFX_UI_CANCEL);
            game_state_enter_screen(gs, SCREEN_START_MENU);
        }
        return;
    }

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
                if (gs->session_mode == SESSION_ONLINE_HOST && gs->net) {
                    net_session_host_launch_game(gs->net, gs->current_level);
                }
                gs->pause_menu_open = false;
                gs->sim_paused = false;
                setup_current_level(gs, true);
                gs->screen = SCREEN_PLAYING;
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

    if (gs->session_mode == SESSION_ONLINE_CLIENT) {
        const char *wait = "Waiting for Host to retry stage...";
        int ww = assets_measure_text(gs->assets, wait, 10);
        assets_draw_text(gs->assets, wait, (LUMPER_VIRTUAL_WIDTH - ww) / 2, 138, 10, GOLD);

        const char *hint = (in->active_device == INPUT_DEVICE_KEYBOARD)
                               ? "[Esc] Disconnect & Return to Title"
                               : "[B] Disconnect & Return to Title";
        int htw = assets_measure_text(gs->assets, hint, 9);
        assets_draw_text(gs->assets, hint, (LUMPER_VIRTUAL_WIDTH - htw) / 2, 212, 9, LIGHTGRAY);

        if (gs->client_disconnected) {
            render_client_disconnect_modal(gs, in);
        }
        return;
    }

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
    if (gs->net_banner_timer > 0.0f) {
        gs->net_banner_timer -= dt;
        if (gs->net_banner_timer < 0.0f) {
            gs->net_banner_timer = 0.0f;
        }
    }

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
            update_level_clear(gs, in, renderer, dt);
            break;
        case SCREEN_GAME_OVER:
            update_game_over(gs, in, renderer, dt);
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
            if (gs->client_disconnected) {
                render_client_disconnect_modal(gs, in);
            } else if (gs->pause_menu_open) {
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