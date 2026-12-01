#ifndef LUMPER_ASSETS_H
#define LUMPER_ASSETS_H

#include <raylib.h>
#include <stdbool.h>

typedef enum TextureAssetId {
    TEX_PLAYER_IDLE = 0,
    TEX_PLAYER_RUN,
    TEX_PLAYER_JUMP,
    TEX_PLAYER_DEATH,
    TEX_VFX_DUST,
    TEX_VFX_SPARKLE,
    TEX_VFX_EXPLOSION_SMALL,
    TEX_VFX_EXPLOSION_BIG,
    TEX_VFX_HIT_SPARKS,
    TEX_VFX_CHARGE_RING_1,
    TEX_VFX_CHARGE_RING_2,
    TEX_TILES_STONE,
    TEX_TILES_ROCK,
    TEX_TILES_MARBLE,
    TEX_TILES_INDUSTRIAL,
    TEX_TILES_RUNNER,
    TEX_UI_PROMPTS,
    TEX_PICKUP_ENERGY,
    TEX_COUNT
} TextureAssetId;

typedef struct Assets {
    Texture2D textures[TEX_COUNT];
    bool tex_loaded[TEX_COUNT];
    int tex_bottom_pad[TEX_COUNT];

    Font font_ui;
    Font font_title;
    bool font_ui_loaded;
    bool font_title_loaded;
} Assets;

void assets_init(Assets *a);
void assets_shutdown(Assets *a);
bool assets_has_texture(const Assets *a, TextureAssetId id);
Texture2D assets_get_texture(const Assets *a, TextureAssetId id);
int assets_get_bottom_pad(const Assets *a, TextureAssetId id);

#endif /* LUMPER_ASSETS_H */