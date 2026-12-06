#include "ui/scene_credits.h"
#include "core/assets.h"
#include "core/config.h"
#include "core/game_state.h"

#include <raylib.h>
#include <stddef.h>
#include <string.h>

typedef enum CreditLineKind {
    CREDIT_SPACE = 0,
    CREDIT_TITLE,
    CREDIT_HEADER,
    CREDIT_ITEM
} CreditLineKind;

typedef struct CreditLine {
    CreditLineKind kind;
    const char *text;
} CreditLine;

static const CreditLine k_credit_lines[] = {
    { CREDIT_TITLE,  "LUMPER" },
    { CREDIT_ITEM,   "Co-op Action Platformer" },
    { CREDIT_SPACE,  "" },
    { CREDIT_HEADER, "ENGINEERING & ARCHITECTURE" },
    { CREDIT_ITEM,   "Lumper EPC Development Team" },
    { CREDIT_ITEM,   "Built in C99 with Modular Architecture" },
    { CREDIT_SPACE,  "" },
    { CREDIT_HEADER, "CORE LIBRARIES" },
    { CREDIT_ITEM,   "Raylib 5.5 (Ramon Santamaria & Contributors)" },
    { CREDIT_ITEM,   "ENet v1.3.18 (Lee Salzman)" },
    { CREDIT_ITEM,   "cJSON v1.7.18 (Dave Gamble)" },
    { CREDIT_SPACE,  "" },
    { CREDIT_HEADER, "VISUAL ASSETS (CC0 PUBLIC DOMAIN)" },
    { CREDIT_ITEM,   "Kenney (kenney.nl) - Pixel Platformer Series" },
    { CREDIT_ITEM,   "Kenney - Industrial Expansion & Blocks" },
    { CREDIT_ITEM,   "Kenney - Pixel Shmup & Particle Pack" },
    { CREDIT_ITEM,   "Kenney - UI Pack Sci-Fi & Input Prompts 16x" },
    { CREDIT_ITEM,   "Kenney - Kenney Fonts" },
    { CREDIT_ITEM,   "MattWalkden - Free Robot Warfare Pack" },
    { CREDIT_ITEM,   "MattWalkden - Free Space Runner Pack" },
    { CREDIT_SPACE,  "" },
    { CREDIT_HEADER, "AUDIO SFX (CC0 PUBLIC DOMAIN)" },
    { CREDIT_ITEM,   "Kenney - Sci-Fi Sounds & Impact Sounds" },
    { CREDIT_ITEM,   "Kenney - Digital Audio & Interface Sounds" },
    { CREDIT_SPACE,  "" },
    { CREDIT_HEADER, "CAMPAIGN STAGES" },
    { CREDIT_ITEM,   "01 Outpost Perimeter  |  02 Iron Foundry" },
    { CREDIT_ITEM,   "03 Cryo-Bio Lab       |  04 Subterranean Bore" },
    { CREDIT_ITEM,   "05 Lumper Citadel" },
    { CREDIT_SPACE,  "" },
    { CREDIT_SPACE,  "" },
    { CREDIT_TITLE,  "THANK YOU FOR PLAYING!" },
    { CREDIT_ITEM,   "Press Cancel or Pause to return to Title" }
};

#define CREDIT_LINE_COUNT ((int)(sizeof(k_credit_lines) / sizeof(k_credit_lines[0])))
#define CREDIT_LINE_STEP  18

void scene_credits_init(CreditsState *credits) {
    scene_credits_reset(credits);
}

void scene_credits_reset(CreditsState *credits) {
    memset(credits, 0, sizeof(*credits));
    credits->scroll_y = (float)(LUMPER_VIRTUAL_HEIGHT + 16);
}

void scene_credits_update(GameState *gs, const InputState *in, float dt) {
    CreditsState *c = &gs->credits;
    c->elapsed += dt;

    if (input_is_pressed(in, INPUT_CANCEL) || input_is_pressed(in, INPUT_PAUSE)) {
        game_state_enter_screen(gs, SCREEN_START_MENU);
        return;
    }

    c->fast_forward = input_is_down(in, INPUT_CONFIRM) ||
                      input_is_down(in, INPUT_JUMP) ||
                      input_is_down(in, INPUT_DOWN);

    float speed = c->fast_forward ? 115.0f : 30.0f;
    c->scroll_y -= speed * dt;

    float total_height = (float)(CREDIT_LINE_COUNT * CREDIT_LINE_STEP);
    if (c->scroll_y + total_height < -24.0f) {
        game_state_enter_screen(gs, SCREEN_START_MENU);
    }
}

void scene_credits_render(const GameState *gs, const InputState *in) {
    const CreditsState *c = &gs->credits;

    DrawRectangleGradientV(0, 0, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT,
                           (Color){ 6, 10, 20, 255 },
                           (Color){ 14, 22, 38, 255 });

    for (int i = 0; i < 36; ++i) {
        int sx = (i * 73 + 19) % LUMPER_VIRTUAL_WIDTH;
        int sy = ((i * 41) + (int)(c->elapsed * (8.0f + (float)(i % 3) * 6.0f))) % LUMPER_VIRTUAL_HEIGHT;
        DrawPixel(sx, sy, (i % 3 == 0) ? SKYBLUE : (Color){ 140, 160, 195, 180 });
    }

    for (int i = 0; i < CREDIT_LINE_COUNT; ++i) {
        float y = c->scroll_y + (float)(i * CREDIT_LINE_STEP);
        if (y < -28.0f || y > (float)(LUMPER_VIRTUAL_HEIGHT + 24)) {
            continue;
        }

        const CreditLine *line = &k_credit_lines[i];
        if (line->kind == CREDIT_SPACE) {
            continue;
        }

        int font_size = (line->kind == CREDIT_TITLE) ? 18 : 10;
        Color col = WHITE;
        if (line->kind == CREDIT_TITLE) {
            col = (Color){ 56, 189, 248, 255 };
        } else if (line->kind == CREDIT_HEADER) {
            col = GOLD;
        } else {
            col = (Color){ 210, 222, 238, 255 };
        }

        int w = assets_measure_text(gs->assets, line->text, font_size);
        assets_draw_text(gs->assets, line->text, (LUMPER_VIRTUAL_WIDTH - w) / 2, (int)y, font_size, col);
    }

    DrawRectangle(0, LUMPER_VIRTUAL_HEIGHT - 22, LUMPER_VIRTUAL_WIDTH, 22, (Color){ 6, 10, 18, 220 });
    DrawLine(0, LUMPER_VIRTUAL_HEIGHT - 22, LUMPER_VIRTUAL_WIDTH, LUMPER_VIRTUAL_HEIGHT - 22, (Color){ 42, 74, 112, 255 });

    int fx = 10;
    int fy = LUMPER_VIRTUAL_HEIGHT - 17;
    assets_draw_text(gs->assets, "Hold", fx, fy + 2, 9, LIGHTGRAY);
    fx += assets_measure_text(gs->assets, "Hold", 9) + 4;
    fx += assets_draw_prompt_item(gs->assets, PROMPT_CONFIRM, in->active_device, "Fast-Forward",    fx, fy, 12, 9, LIGHTGRAY) + 14;
    assets_draw_prompt_item(gs->assets, PROMPT_CANCEL,  in->active_device, "Return to Title", fx, fy, 12, 9, LIGHTGRAY);

    if (c->fast_forward) {
        assets_draw_text(gs->assets, "3.5x >>", LUMPER_VIRTUAL_WIDTH - 52, LUMPER_VIRTUAL_HEIGHT - 15, 9, GOLD);
    }
}