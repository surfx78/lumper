#ifndef LUMPER_ASSETS_H
#define LUMPER_ASSETS_H

#include "input/input.h"

#include <raylib.h>
#include <stdbool.h>

typedef enum PromptGlyph {
    PROMPT_MOVE = 0,
    PROMPT_JUMP,
    PROMPT_SHOOT,
    PROMPT_DASH,
    PROMPT_SPECIAL,
    PROMPT_PAUSE,
    PROMPT_CONFIRM,
    PROMPT_CANCEL
} PromptGlyph;

#define ASSETS_MAX_ANIM_FRAMES 12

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
    TEX_VFX_BULLET_IMPACTS,
    TEX_VFX_MUZZLE_FLASHES,
    TEX_VFX_CHARGE_RING_1,
    TEX_VFX_CHARGE_RING_2,
    TEX_PROJ_BULLETS,
    TEX_PROJ_RPG,
    TEX_ENEMY_WASP,
    TEX_ENEMY_SPIDER,
    TEX_ENEMY_SCARAB,
    TEX_ENEMY_HORNET,
    TEX_ENEMY_CENTIPEDE,
    TEX_ENEMY_ALIEN_IDLE,
    TEX_ENEMY_ALIEN_RUN,
    TEX_ENEMY_ALIEN_JUMP,
    TEX_BOSS_DRILL_FRONT,
    TEX_BOSS_DRILL_BACK,
    TEX_TILES_STONE,
    TEX_TILES_ROCK,
    TEX_TILES_MARBLE,
    TEX_TILES_INDUSTRIAL,
    TEX_TILES_RUNNER,
    TEX_TILES_BASE,
    TEX_TILES_BG,
    TEX_UI_PROMPTS,
    TEX_PICKUP_ENERGY,
    TEX_COUNT
} TextureAssetId;

typedef struct SpriteAnimMeta {
    int frame_w;
    int frame_h;
    int frame_count;
    int col[ASSETS_MAX_ANIM_FRAMES];
    int row[ASSETS_MAX_ANIM_FRAMES];
} SpriteAnimMeta;

/* Auto-scanned guaranteed-opaque source rects for biome tilesets */
typedef struct TileAtlasMeta {
    bool valid;
    bool has_oneway;
    bool has_bg_strip;
    int cell_size;
    Rectangle top_src;
    Rectangle fill_src;
    Rectangle alt_fill_src;
    Rectangle accent_src;
    Rectangle oneway_src;
    Rectangle bg_src;
} TileAtlasMeta;

typedef struct Assets {
    Texture2D textures[TEX_COUNT];
    bool tex_loaded[TEX_COUNT];
    int tex_bottom_pad[TEX_COUNT];
    SpriteAnimMeta tex_anim[TEX_COUNT];
    TileAtlasMeta tex_tiles[TEX_COUNT];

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
const SpriteAnimMeta *assets_get_anim(const Assets *a, TextureAssetId id);
const TileAtlasMeta *assets_get_tile_atlas(const Assets *a, TextureAssetId id);

void assets_draw_text(const Assets *a, const char *text, int x, int y, int font_size, Color color);
int assets_measure_text(const Assets *a, const char *text, int font_size);

/* Crisp 16x16 input prompt icons synced dynamically to active device */
void assets_draw_prompt_glyph(const Assets *a, PromptGlyph glyph, InputDeviceType dev, int x, int y, int size);
int assets_draw_prompt_item(const Assets *a, PromptGlyph glyph, InputDeviceType dev,
                            const char *label, int x, int y, int icon_size, int font_size, Color text_col);
int assets_measure_prompt_item(const Assets *a, const char *label, int icon_size, int font_size);

#endif /* LUMPER_ASSETS_H */