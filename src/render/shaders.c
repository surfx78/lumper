#include "render/shaders.h"
#include "core/config.h"
#include "net/net.h"

#include <stddef.h>
#include <string.h>

bool shaders_init(ShaderSystem *s) {
    memset(s, 0, sizeof(*s));
    s->impact_uv = (Vector2){ 0.5f, 0.5f };

    if (!FileExists("assets/shaders/hit_frame.fs")) {
        return false;
    }

    s->hit_frame = LoadShader(NULL, "assets/shaders/hit_frame.fs");
    if (s->hit_frame.id == 0) {
        return false;
    }

    s->loaded         = true;
    s->loc_invert     = GetShaderLocation(s->hit_frame, "u_invert");
    s->loc_chroma     = GetShaderLocation(s->hit_frame, "u_chroma");
    s->loc_flash      = GetShaderLocation(s->hit_frame, "u_flash");
    s->loc_center     = GetShaderLocation(s->hit_frame, "u_center");
    s->loc_resolution = GetShaderLocation(s->hit_frame, "u_resolution");

    float res[2] = { (float)LUMPER_VIRTUAL_WIDTH, (float)LUMPER_VIRTUAL_HEIGHT };
    if (s->loc_resolution >= 0) {
        SetShaderValue(s->hit_frame, s->loc_resolution, res, SHADER_UNIFORM_VEC2);
    }
    return true;
}

void shaders_shutdown(ShaderSystem *s) {
    if (s->loaded && s->hit_frame.id > 0) {
        UnloadShader(s->hit_frame);
        s->hit_frame.id = 0;
        s->loaded = false;
    }
}

void shaders_reset(ShaderSystem *s) {
    s->invert_timer = 0.0f;
    s->chroma_timer = 0.0f;
    s->chroma_duration = 0.0f;
    s->chroma_strength = 0.0f;
    s->flash_timer = 0.0f;
    s->flash_duration = 0.0f;
    s->hitstop_timer = 0.0f;
}

void shaders_set_net_broadcast(ShaderSystem *s, struct NetSession *net, const Vector2 *cam_pos_ref) {
    if (!s) return;
    s->net_broadcast = net;
    s->cam_pos_ref = cam_pos_ref;
}

void shaders_trigger_hit_frame(ShaderSystem *s,
                               Vector2 virtual_pos,
                               float strength,
                               bool include_invert,
                               float hitstop_sec) {
    if (!s) return;

    if (s->net_broadcast) {
        float wx = virtual_pos.x + (s->cam_pos_ref ? s->cam_pos_ref->x : 0.0f);
        float wy = virtual_pos.y + (s->cam_pos_ref ? s->cam_pos_ref->y : 0.0f);
        net_session_emit_hitframe(s->net_broadcast, wx, wy, strength, include_invert, hitstop_sec);
    }

    float ux = virtual_pos.x / (float)LUMPER_VIRTUAL_WIDTH;
    float uy = 1.0f - (virtual_pos.y / (float)LUMPER_VIRTUAL_HEIGHT);
    if (ux < 0.05f) ux = 0.05f;
    if (ux > 0.95f) ux = 0.95f;
    if (uy < 0.05f) uy = 0.05f;
    if (uy > 0.95f) uy = 0.95f;
    s->impact_uv = (Vector2){ ux, uy };

    if (include_invert) {
        /* ~3 crisp frames (48ms) of stark impact inversion inside the hit-stop window */
        if (s->invert_timer < 0.048f) {
            s->invert_timer = 0.048f;
        }
    }

    float c_dur = 0.28f * strength;
    if (c_dur > s->chroma_timer) {
        s->chroma_timer = c_dur;
        s->chroma_duration = c_dur;
    }
    if (strength > s->chroma_strength) {
        s->chroma_strength = strength;
    }

    float f_dur = 0.090f * strength;
    if (f_dur > s->flash_timer) {
        s->flash_timer = f_dur;
        s->flash_duration = f_dur;
    }

    if (hitstop_sec > s->hitstop_timer) {
        s->hitstop_timer = hitstop_sec;
    }
}

void shaders_update(ShaderSystem *s, float dt) {
    if (!s) return;

    if (s->invert_timer > 0.0f) {
        s->invert_timer -= dt;
        if (s->invert_timer < 0.0f) s->invert_timer = 0.0f;
    }
    if (s->chroma_timer > 0.0f) {
        s->chroma_timer -= dt;
        if (s->chroma_timer <= 0.0f) {
            s->chroma_timer = 0.0f;
            s->chroma_strength = 0.0f;
        }
    }
    if (s->flash_timer > 0.0f) {
        s->flash_timer -= dt;
        if (s->flash_timer < 0.0f) s->flash_timer = 0.0f;
    }
    if (s->hitstop_timer > 0.0f) {
        s->hitstop_timer -= dt;
        if (s->hitstop_timer < 0.0f) s->hitstop_timer = 0.0f;
    }

    if (!s->loaded) return;

    float inv_val = (s->invert_timer > 0.0f) ? 1.0f : 0.0f;
    float chr_val = 0.0f;
    if (s->chroma_timer > 0.0f && s->chroma_duration > 0.0f) {
        float t = s->chroma_timer / s->chroma_duration;
        chr_val = t * t * s->chroma_strength;
    }
    float fls_val = 0.0f;
    if (s->flash_timer > 0.0f && s->flash_duration > 0.0f) {
        fls_val = s->flash_timer / s->flash_duration;
    }

    float center[2] = { s->impact_uv.x, s->impact_uv.y };
    if (s->loc_invert >= 0) SetShaderValue(s->hit_frame, s->loc_invert, &inv_val, SHADER_UNIFORM_FLOAT);
    if (s->loc_chroma >= 0) SetShaderValue(s->hit_frame, s->loc_chroma, &chr_val, SHADER_UNIFORM_FLOAT);
    if (s->loc_flash  >= 0) SetShaderValue(s->hit_frame, s->loc_flash,  &fls_val, SHADER_UNIFORM_FLOAT);
    if (s->loc_center >= 0) SetShaderValue(s->hit_frame, s->loc_center, center,   SHADER_UNIFORM_VEC2);
}

bool shaders_in_hitstop(const ShaderSystem *s) {
    return (s != NULL && s->hitstop_timer > 0.0f);
}

const Shader *shaders_get_post_shader(const ShaderSystem *s) {
    if (!s || !s->loaded) return NULL;
    if (s->invert_timer > 0.0f || s->chroma_timer > 0.0f || s->flash_timer > 0.0f) {
        return &s->hit_frame;
    }
    return NULL;
}