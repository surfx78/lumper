#ifndef LUMPER_GAME_STATE_H
#define LUMPER_GAME_STATE_H

#include "audio/audio.h"
#include "core/assets.h"
#include "core/config.h"
#include "entities/enemy.h"
#include "entities/player.h"
#include "entities/projectile.h"
#include "input/input.h"
#include "levels/level.h"
#include "net/net.h"
#include "render/renderer.h"
#include "render/shaders.h"
#include "ui/hud.h"
#include "ui/menu_pause.h"
#include "ui/menu_start.h"
#include "ui/scene_credits.h"

#include <raylib.h>
#include <stdbool.h>
#include <stdint.h>

typedef enum GameScreen {
    SCREEN_START_MENU = 0,
    SCREEN_LOBBY,
    SCREEN_PLAYING,
    SCREEN_LEVEL_CLEAR,
    SCREEN_GAME_OVER,
    SCREEN_CREDITS
} GameScreen;

typedef enum GameSessionMode {
    SESSION_OFFLINE_SOLO = 0,
    SESSION_ONLINE_HOST,
    SESSION_ONLINE_CLIENT
} GameSessionMode;

typedef struct GameState {
    GameScreen screen;
    GameSessionMode session_mode;

    bool pause_menu_open;
    bool sim_paused;
    bool quit_requested;

    int current_level;
    uint64_t world_tick;
    float stage_time_sec;
    float screen_timer;
    int gameover_selected;

    /* Tracks previous P2 remote input mask on Host for crisp edge detection */
    uint16_t prev_remote_mask;

    /* Phase 6C-2: Mid-Game Disconnect Recovery UI */
    bool client_disconnected;
    int disconnect_selected;
    float disconnect_timer;
    float net_banner_timer;
    char net_banner_text[96];

    /* Phase 7A: Mid-Stage Checkpoint Persistence across Retries */
    bool checkpoint_reached;
    int checkpoint_level;
    Vector2 checkpoint_pos;

    /* Non-owning handles to engine subsystems */
    const Assets *assets;
    const AudioSystem *audio;
    ShaderSystem *shaders;
    NetSession *net;

    /* Active Stage & Combat Entities */
    Level level;
    Player players[LUMPER_MAX_PLAYERS];
    ProjectilePool projectiles;
    EnemyPool enemies;
    Vector2 cam_pos;

    /* UI Substates */
    StartMenuState start_menu;
    LobbyState lobby;
    PauseMenuState pause_menu;
    CreditsState credits;
} GameState;

void game_state_init(GameState *gs,
                     const Assets *assets,
                     const AudioSystem *audio,
                     ShaderSystem *shaders,
                     NetSession *net);
bool game_state_is_online(const GameState *gs);
int game_state_local_slot(const GameState *gs);
const char *game_state_level_name(const GameState *gs);

void game_state_enter_screen(GameState *gs, GameScreen next_screen);
void game_state_start_campaign(GameState *gs, GameSessionMode mode, int level_id);
void game_state_restart_level(GameState *gs);

void game_state_update(GameState *gs, const InputState *in, Renderer *renderer, float dt);
void game_state_render(const GameState *gs, const InputState *in, const Renderer *renderer);

#endif /* LUMPER_GAME_STATE_H */