#include "render/renderer.h"

#include <math.h>
#include <stddef.h>

static void renderer_recompute_viewport(Renderer *r) {
    float sw = (float)GetScreenWidth();
    float sh = (float)GetScreenHeight();
    float vw = (float)r->virtual_width;
    float vh = (float)r->virtual_height;

    if (sw <= 0.0f || sh <= 0.0f) {
        return;
    }

    float scale_x = sw / vw;
    float scale_y = sh / vh;
    float scale = (scale_x < scale_y) ? scale_x : scale_y;

    if (r->integer_scaling && scale >= 1.0f) {
        scale = floorf(scale);
    }

    float draw_w = vw * scale;
    float draw_h = vh * scale;

    r->scale = scale;
    r->dest_rect = (Rectangle){
        floorf((sw - draw_w) * 0.5f),
        floorf((sh - draw_h) * 0.5f),
        draw_w,
        draw_h
    };
}

bool renderer_init(Renderer *r, int virtual_w, int virtual_h) {
    r->virtual_width = virtual_w;
    r->virtual_height = virtual_h;
    r->integer_scaling = false;
    r->scale = 1.0f;
    r->shake_timer = 0.0f;
    r->shake_duration = 0.0f;
    r->shake_intensity = 0.0f;

    r->canvas = LoadRenderTexture(virtual_w, virtual_h);
    if (r->canvas.id == 0) {
        return false;
    }

    SetTextureFilter(r->canvas.texture, TEXTURE_FILTER_POINT);
    SetTextureWrap(r->canvas.texture, TEXTURE_WRAP_CLAMP);
    renderer_recompute_viewport(r);
    return true;
}

void renderer_shutdown(Renderer *r) {
    if (r->canvas.id != 0) {
        UnloadRenderTexture(r->canvas);
        r->canvas.id = 0;
    }
}

void renderer_update(Renderer *r, float dt) {
    renderer_recompute_viewport(r);

    if (r->shake_timer > 0.0f) {
        r->shake_timer -= dt;
        if (r->shake_timer <= 0.0f) {
            r->shake_timer = 0.0f;
            r->shake_duration = 0.0f;
            r->shake_intensity = 0.0f;
        }
    }
}

void renderer_add_shake(Renderer *r, float intensity_px, float duration_sec) {
    if (!r) return;
    /* Cap maximum shake so high-DPI / ultrawide monitors never violently thrash */
    if (intensity_px > 4.5f) intensity_px = 4.5f;
    if (duration_sec > 0.35f) duration_sec = 0.35f;

    if (intensity_px > r->shake_intensity) {
        r->shake_intensity = intensity_px;
    }
    if (duration_sec > r->shake_timer) {
        r->shake_timer = duration_sec;
        r->shake_duration = duration_sec;
    }
}

void renderer_reset_shake(Renderer *r) {
    if (!r) return;
    r->shake_timer = 0.0f;
    r->shake_duration = 0.0f;
    r->shake_intensity = 0.0f;
}

void renderer_toggle_integer_scaling(Renderer *r) {
    r->integer_scaling = !r->integer_scaling;
    renderer_recompute_viewport(r);
}

void renderer_begin_canvas(Renderer *r, Color clear_color) {
    BeginTextureMode(r->canvas);
    ClearBackground(clear_color);
}

void renderer_end_canvas(Renderer *r) {
    (void)r;
    EndTextureMode();
}

void renderer_present(const Renderer *r, const Shader *post_shader) {
    Rectangle src = {
        0.0f,
        0.0f,
        (float)r->canvas.texture.width,
        -(float)r->canvas.texture.height
    };

    Rectangle dst = r->dest_rect;
    if (r->shake_timer > 0.0f && r->shake_duration > 0.0f) {
        float decay = r->shake_timer / r->shake_duration;
        float mag = r->shake_intensity * decay * (r->scale < 3.0f ? r->scale : 3.0f);
        int range = (int)ceilf(mag);
        if (range > 12) range = 12;
        if (range > 0) {
            dst.x += (float)GetRandomValue(-range, range);
            dst.y += (float)GetRandomValue(-range, range);
        }
    }

    BeginDrawing();
    ClearBackground(BLACK);

    if (post_shader != NULL && post_shader->id > 0) {
        BeginShaderMode(*post_shader);
        DrawTexturePro(r->canvas.texture, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, WHITE);
        EndShaderMode();
    } else {
        DrawTexturePro(r->canvas.texture, src, dst, (Vector2){ 0.0f, 0.0f }, 0.0f, WHITE);
    }

    EndDrawing();
}

Vector2 renderer_screen_to_virtual(const Renderer *r, Vector2 screen_pos) {
    if (r->scale <= 0.0f) {
        return (Vector2){ 0.0f, 0.0f };
    }
    return (Vector2){
        (screen_pos.x - r->dest_rect.x) / r->scale,
        (screen_pos.y - r->dest_rect.y) / r->scale
    };
}