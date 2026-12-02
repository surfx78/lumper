#ifndef LUMPER_SHADERS_H
#define LUMPER_SHADERS_H

#include <raylib.h>
#include <stdbool.h>

struct NetSession;

typedef struct ShaderSystem {
    Shader hit_frame;
    bool loaded;

    int loc_invert;
    int loc_chroma;
    int loc_flash;
    int loc_center;
    int loc_resolution;

    /* Active impact & hit-stop timers */
    float invert_timer;
    float chroma_timer;
    float chroma_duration;
    float chroma_strength;
    float flash_timer;
    float flash_duration;
    float hitstop_timer;
    Vector2 impact_uv;

    /* Phase 6C-1: Host broadcast binding */
    struct NetSession *net_broadcast;
    const Vector2 *cam_pos_ref;
} ShaderSystem;

bool shaders_init(ShaderSystem *s);
void shaders_shutdown(ShaderSystem *s);
void shaders_reset(ShaderSystem *s);
void shaders_set_net_broadcast(ShaderSystem *s, struct NetSession *net, const Vector2 *cam_pos_ref);

/* Trigger full-screen impact inversion, radial chromatic burst, and combat hit-stop */
void shaders_trigger_hit_frame(ShaderSystem *s,
                               Vector2 virtual_pos,
                               float strength,
                               bool include_invert,
                               float hitstop_sec);

void shaders_update(ShaderSystem *s, float dt);
bool shaders_in_hitstop(const ShaderSystem *s);

const Shader *shaders_get_post_shader(const ShaderSystem *s);

#endif /* LUMPER_SHADERS_H */