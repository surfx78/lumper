#ifndef LUMPER_AUDIO_H
#define LUMPER_AUDIO_H

#include <raylib.h>
#include <stdbool.h>

struct NetSession;

typedef enum SfxId {
    SFX_UI_MOVE = 0,
    SFX_UI_CONFIRM,
    SFX_UI_CANCEL,
    SFX_UI_PAUSE_OPEN,
    SFX_UI_PAUSE_CLOSE,
    SFX_UI_ERROR,
    SFX_JUMP,
    SFX_WALL_JUMP,
    SFX_DASH,
    SFX_LAND,
    SFX_PLAYER_HURT,
    SFX_BUSTER_SHOT,
    SFX_CHARGE_SHOT,
    SFX_CHARGE_READY,
    SFX_ENEMY_SHOT,
    SFX_EXPLOSION_SMALL,
    SFX_EXPLOSION_BIG,
    SFX_HIT_CONFIRM,
    SFX_HIT_FRAME_HEAVY,
    SFX_PICKUP,
    SFX_STAGE_CLEAR,
    SFX_GAME_OVER,
    SFX_BOSS_DOOR,
    SFX_COUNT
} SfxId;

typedef struct AudioSystem {
    bool ready;
    float master_volume;
    Sound sounds[SFX_COUNT];
    bool loaded[SFX_COUNT];
    struct NetSession *net_broadcast;
} AudioSystem;

void audio_init(AudioSystem *audio);
void audio_shutdown(AudioSystem *audio);
void audio_set_net_broadcast(AudioSystem *audio, struct NetSession *net);
void audio_play_sfx(const AudioSystem *audio, SfxId id);
void audio_play_sfx_pitch(const AudioSystem *audio, SfxId id, float pitch, float volume);

#endif /* LUMPER_AUDIO_H */