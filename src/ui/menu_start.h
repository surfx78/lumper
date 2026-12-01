#ifndef LUMPER_MENU_START_H
#define LUMPER_MENU_START_H

#include "input/input.h"

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

struct GameState;

typedef enum LobbyRole {
    LOBBY_ROLE_HOST = 0,
    LOBBY_ROLE_CLIENT
} LobbyRole;

typedef struct StartMenuState {
    int selected;
    float anim_time;
    float nav_repeat_timer;
} StartMenuState;

typedef struct LobbyState {
    LobbyRole role;
    int selected_row;
    int selected_octet;
    bool editing_ip;
    uint8_t ip_octets[4];
    uint16_t port;
    int preset_index;
    bool p2_ready;
    float anim_time;
    float nav_repeat_timer;
    char status_msg[96];
} LobbyState;

void menu_start_init(StartMenuState *menu);
void menu_start_update(struct GameState *gs, const InputState *in, float dt);
void menu_start_render(const struct GameState *gs, const InputState *in);

void lobby_init(LobbyState *lobby);
void lobby_format_ip(const LobbyState *lobby, char *out_buf, size_t out_size);
void lobby_update(struct GameState *gs, const InputState *in, float dt);
void lobby_render(const struct GameState *gs, const InputState *in);

#endif /* LUMPER_MENU_START_H */