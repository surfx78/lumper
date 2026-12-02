#ifndef LUMPER_CONFIG_H
#define LUMPER_CONFIG_H

/* Build & Window Defaults */
#define LUMPER_GAME_TITLE        "LUMPER"
#define LUMPER_VERSION_STR       "0.6.1-phase6b"
#define LUMPER_WINDOW_WIDTH      1280
#define LUMPER_WINDOW_HEIGHT     720

/* Crisp 16:9 Virtual Pixel Canvas */
#define LUMPER_VIRTUAL_WIDTH     480
#define LUMPER_VIRTUAL_HEIGHT    270
#define LUMPER_TILE_SIZE         16

/* Deterministic Fixed Simulation Step */
#define LUMPER_FIXED_HZ          60
#define LUMPER_FIXED_DT          (1.0f / 60.0f)
#define LUMPER_MAX_FRAME_DT      0.10f

/* Campaign & Online Multiplayer Limits (Locked EPC Spec) */
#define LUMPER_TOTAL_LEVELS      5
#define LUMPER_MAX_PLAYERS       2
#define LUMPER_NET_DEFAULT_PORT  27015

/* Controller Tuning */
#define LUMPER_STICK_DEADZONE    0.25f
#define LUMPER_TRIGGER_THRESHOLD 0.50f

/* Level Grid Capacity */
#define LUMPER_MAX_LEVEL_W       128
#define LUMPER_MAX_LEVEL_H       32

#endif /* LUMPER_CONFIG_H */