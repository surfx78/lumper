#ifndef LUMPER_RENDERER_H
#define LUMPER_RENDERER_H

#include <raylib.h>
#include <stdbool.h>

typedef struct Renderer {
    RenderTexture2D canvas;
    int virtual_width;
    int virtual_height;
    bool integer_scaling;
    Rectangle dest_rect;
    float scale;

    /* Camera / impact screen shake */
    float shake_timer;
    float shake_duration;
    float shake_intensity;
} Renderer;

bool renderer_init(Renderer *r, int virtual_w, int virtual_h);
void renderer_shutdown(Renderer *r);
void renderer_update(Renderer *r, float dt);

void renderer_add_shake(Renderer *r, float intensity_px, float duration_sec);
void renderer_toggle_integer_scaling(Renderer *r);

void renderer_begin_canvas(Renderer *r, Color clear_color);
void renderer_end_canvas(Renderer *r);

/* Pass NULL for post_shader when no full-screen shader (e.g. hit-frame) is active */
void renderer_present(const Renderer *r, const Shader *post_shader);

Vector2 renderer_screen_to_virtual(const Renderer *r, Vector2 screen_pos);

#endif /* LUMPER_RENDERER_H */