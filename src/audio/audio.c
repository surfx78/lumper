#include "audio/audio.h"
#include "net/net.h"

#include <stdint.h>
#include <string.h>

static const char *k_sfx_paths[SFX_COUNT] = {
    "assets/sfx/ui/ui_move.ogg",
    "assets/sfx/ui/ui_confirm.ogg",
    "assets/sfx/ui/ui_cancel.ogg",
    "assets/sfx/ui/ui_pause_open.ogg",
    "assets/sfx/ui/ui_pause_close.ogg",
    "assets/sfx/ui/ui_error.ogg",
    "assets/sfx/digital/jump.ogg",
    "assets/sfx/digital/wall_jump.ogg",
    "assets/sfx/digital/dash.ogg",
    "assets/sfx/impact/land.ogg",
    "assets/sfx/digital/player_hurt.ogg",
    "assets/sfx/scifi/buster_shot.ogg",
    "assets/sfx/scifi/charge_shot.ogg",
    "assets/sfx/digital/charge_ready.ogg",
    "assets/sfx/scifi/enemy_shot.ogg",
    "assets/sfx/scifi/explosion_small.ogg",
    "assets/sfx/scifi/explosion_big.ogg",
    "assets/sfx/impact/hit_confirm.ogg",
    "assets/sfx/impact/hit_frame_heavy.ogg",
    "assets/sfx/digital/pickup.ogg",
    "assets/sfx/digital/stage_clear.ogg",
    "assets/sfx/digital/game_over.ogg",
    "assets/sfx/scifi/boss_door.ogg"
};

static bool audio_should_broadcast_sfx(SfxId id) {
    if (id <= SFX_UI_ERROR || id >= SFX_COUNT) {
        return false;
    }
    /* Stage Clear and Game Over jingles are triggered locally on screen transitions */
    if (id == SFX_STAGE_CLEAR || id == SFX_GAME_OVER) {
        return false;
    }
    return true;
}

void audio_init(AudioSystem *audio) {
    memset(audio, 0, sizeof(*audio));
    audio->master_volume = 0.70f;

    InitAudioDevice();
    if (!IsAudioDeviceReady()) {
        return;
    }

    SetMasterVolume(audio->master_volume);
    audio->ready = true;

    for (int i = 0; i < SFX_COUNT; ++i) {
        if (FileExists(k_sfx_paths[i])) {
            Sound s = LoadSound(k_sfx_paths[i]);
            if (s.frameCount > 0) {
                audio->sounds[i] = s;
                audio->loaded[i] = true;
            }
        }
    }
}

void audio_shutdown(AudioSystem *audio) {
    if (!audio->ready) {
        return;
    }
    for (int i = 0; i < SFX_COUNT; ++i) {
        if (audio->loaded[i]) {
            UnloadSound(audio->sounds[i]);
            audio->loaded[i] = false;
        }
    }
    CloseAudioDevice();
    audio->ready = false;
}

void audio_set_net_broadcast(AudioSystem *audio, struct NetSession *net) {
    if (!audio) return;
    audio->net_broadcast = net;
}

void audio_play_sfx(const AudioSystem *audio, SfxId id) {
    audio_play_sfx_pitch(audio, id, 1.0f, 0.80f);
}

void audio_play_sfx_pitch(const AudioSystem *audio, SfxId id, float pitch, float volume) {
    if (!audio || id < 0 || id >= SFX_COUNT) {
        return;
    }
    if (audio->net_broadcast && audio_should_broadcast_sfx(id)) {
        net_session_emit_sfx(audio->net_broadcast, (uint8_t)id, pitch, volume);
    }
    if (!audio->ready || !audio->loaded[id]) {
        return;
    }
    SetSoundPitch(audio->sounds[id], pitch);
    SetSoundVolume(audio->sounds[id], volume);
    PlaySound(audio->sounds[id]);
}