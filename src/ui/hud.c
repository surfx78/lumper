#include "ui/hud.h"
#include "core/assets.h"
#include "core/config.h"
#include "core/game_state.h"

#include <math.h>
#include <raylib.h>
#include <stdio.h>

static void draw_vertical_hp_bar(const Assets *assets, int x, int y,
                                 int hp, int max_hp, Color fill_col, const char *tag) {
    const int segments = 14;
    const int seg_w = 8;
    const int seg_h = 3;
    const int gap = 1;
    const int bar_h = segments * (seg_h + gap) + 3;

    DrawRectangle(x - 2, y - 2, seg_w + 4, bar_h + 14, (Color){ 8, 14, 24, 210 });
    DrawRectangleLines(x - 2, y - 2, seg_w + 4, bar_h + 14, (Color){ 64, 105, 145, 255 });

    int filled = 0;
    if (max_hp > 0 && hp > 0) {
        filled = (hp * segments + max_hp - 1) / max_hp;
        if (filled > segments) filled = segments;
    }

    for (int i = 0; i < segments; ++i) {
        int sy = y + (segments - 1 - i) * (seg_h + gap);
        Color c = (i < filled) ? fill_col : (Color){ 28, 36, 52, 255 };
        DrawRectangle(x, sy, seg_w, seg_h, c);
    }

    assets_draw_text(assets, tag, x - 1, y + bar_h + 2, 8, WHITE);
}

void hud_render(const GameState *gs, const InputState *in) {
    bool online = game_state_is_online(gs);
    int local_slot = game_state_local_slot(gs);
    const Player *p1 = &gs->players[0];
    const Player *p2 = &gs->players[1];
    const Player *local_p = &gs->players[local_slot];
    const Boss *boss = &gs->enemies.boss;

    DrawRectangle(0, 0, LUMPER_VIRTUAL_WIDTH, 22, (Color){ 8, 14, 24, 215 });
    DrawLine(0, 22, LUMPER_VIRTUAL_WIDTH, 22, (Color){ 46, 98, 142, 255 });

    char stage_hdr[96];
    snprintf(stage_hdr, sizeof(stage_hdr), "0%d // %s",
             gs->current_level, game_state_level_name(gs));
    assets_draw_text(gs->assets, stage_hdr, 8, 6, 10, WHITE);

    int total_tenths = (int)(gs->stage_time_sec * 10.0f);
    int mins = total_tenths / 600;
    int secs = (total_tenths / 10) % 60;
    int tenths = total_tenths % 10;
    char clock_buf[32];
    snprintf(clock_buf, sizeof(clock_buf), "%02d:%02d.%d", mins, secs, tenths);
    int cw = assets_measure_text(gs->assets, clock_buf, 10);
    assets_draw_text(gs->assets, clock_buf, (LUMPER_VIRTUAL_WIDTH - cw) / 2, 6, 10, GOLD);

    if (online) {
        bool linked = (gs->net && gs->net->peer_connected);
        char badge[48];
        if (linked) {
            snprintf(badge, sizeof(badge), "%s %ums",
                     (gs->session_mode == SESSION_ONLINE_HOST) ? "HOST" : "CLIENT",
                     (unsigned int)gs->net->rtt_ms);
        } else {
            snprintf(badge, sizeof(badge), "LINK LOST");
        }
        int bw = assets_measure_text(gs->assets, badge, 10);
        int bx = LUMPER_VIRTUAL_WIDTH - bw - 18;
        float pulse = 0.5f + 0.5f * sinf(gs->stage_time_sec * 6.0f);
        Color dot = linked ? (Color){ 60, 255, 160, 255 } : (Color){ 255, 70, 90, 255 };
        DrawCircle(bx - 6, 11, 3.0f, Fade(dot, 0.45f + 0.55f * pulse));
        assets_draw_text(gs->assets, badge, bx, 6, 10, dot);
    } else {
        const char *badge = "OFFLINE SOLO";
        int bw = assets_measure_text(gs->assets, badge, 10);
        assets_draw_text(gs->assets, badge, LUMPER_VIRTUAL_WIDTH - bw - 8, 6, 10, SKYBLUE);
    }

    /* HP Bars: P1 on left, P2 on right in Co-op */
    draw_vertical_hp_bar(gs->assets, 10, 30, p1->hp, p1->max_hp, (Color){ 48, 200, 255, 255 }, "P1");
    if (online) {
        draw_vertical_hp_bar(gs->assets, LUMPER_VIRTUAL_WIDTH - 20, 30,
                             p2->hp, p2->max_hp, (Color){ 255, 92, 110, 255 }, "P2");
    }

    /* Local player's Buster Charge Gauge & Air-Dash Pip (left for Host/Solo, right for Client) */
    float charge_pct = local_p->charge_time / PLAYER_CHARGE_T2_SEC;
    if (charge_pct > 1.0f) charge_pct = 1.0f;
    int cx = (local_slot == 0) ? 24 : (LUMPER_VIRTUAL_WIDTH - 30);
    int cy = 30, ch = 56;
    DrawRectangle(cx - 1, cy - 1, 6, ch + 2, (Color){ 8, 14, 24, 200 });
    DrawRectangleLines(cx - 1, cy - 1, 6, ch + 2, (Color){ 64, 105, 145, 255 });
    if (charge_pct > 0.02f) {
        int fill_h = (int)(charge_pct * (float)ch);
        Color c_col = (local_p->charge_tier == 2)
                          ? (((int)(gs->stage_time_sec * 20.0f) % 2 == 0) ? GOLD : WHITE)
                          : ((local_p->charge_tier == 1) ? (Color){ 72, 230, 255, 255 } : (Color){ 60, 130, 180, 255 });
        DrawRectangle(cx, cy + (ch - fill_h), 4, fill_h, c_col);
    }

    int pip_x = (local_slot == 0) ? 8 : (LUMPER_VIRTUAL_WIDTH - 22);
    DrawRectangle(pip_x, 106, 14, 6, (Color){ 10, 16, 28, 210 });
    DrawRectangle(pip_x + 1, 107, 12, 4, local_p->air_dash_available ? (Color){ 80, 255, 180, 255 } : DARKGRAY);

    /* Boss HP Bar */
    if (boss->state == BOSS_STATE_INTRO || boss->state == BOSS_STATE_ACTIVE || boss->state == BOSS_STATE_DYING) {
        int boss_bar_x = online ? (LUMPER_VIRTUAL_WIDTH - 46) : (LUMPER_VIRTUAL_WIDTH - 20);
        int shown_hp = boss->hp;
        if (boss->state == BOSS_STATE_INTRO) {
            float fill_t = 1.0f - (boss->state_timer / 1.45f);
            if (fill_t < 0.0f) fill_t = 0.0f;
            if (fill_t > 1.0f) fill_t = 1.0f;
            shown_hp = (int)((float)boss->max_hp * fill_t);
        }
        Color bcol = (boss->hp * 2 <= boss->max_hp && boss->state == BOSS_STATE_ACTIVE)
                         ? (Color){ 255, 70, 90, 255 }
                         : (Color){ 255, 175, 45, 255 };
        draw_vertical_hp_bar(gs->assets, boss_bar_x, 30, shown_hp, boss->max_hp, bcol, "BS");

        int nw = assets_measure_text(gs->assets, boss->name, 9);
        int nx = (LUMPER_VIRTUAL_WIDTH - nw) / 2;
        DrawRectangle(nx - 6, 25, nw + 12, 13, (Color){ 24, 10, 16, 210 });
        DrawRectangleLines(nx - 6, 25, nw + 12, 13, bcol);
        assets_draw_text(gs->assets, boss->name, nx, 27, 9, WHITE);
    }

    if (boss->state == BOSS_STATE_INTRO) {
        float flash = 0.45f + 0.55f * fabsf(sinf(boss->anim_time * 16.0f));
        int by = 92;
        DrawRectangle(0, by, LUMPER_VIRTUAL_WIDTH, 48, Fade((Color){ 32, 6, 14, 255 }, 0.85f));
        DrawLine(0, by, LUMPER_VIRTUAL_WIDTH, by, Fade(RED, flash));
        DrawLine(0, by + 48, LUMPER_VIRTUAL_WIDTH, by + 48, Fade(RED, flash));

        const char *warn = "WARNING // BOSS APPROACHING";
        int ww = assets_measure_text(gs->assets, warn, 16);
        assets_draw_text(gs->assets, warn, (LUMPER_VIRTUAL_WIDTH - ww) / 2, by + 8, 16,
                         Fade((Color){ 255, 75, 95, 255 }, flash));

        int nw = assets_measure_text(gs->assets, boss->name, 10);
        assets_draw_text(gs->assets, boss->name, (LUMPER_VIRTUAL_WIDTH - nw) / 2, by + 30, 10, GOLD);
    }

    DrawRectangle(0, LUMPER_VIRTUAL_HEIGHT - 16, LUMPER_VIRTUAL_WIDTH, 16, (Color){ 8, 12, 22, 195 });
    const char *controls = (in->active_device == INPUT_DEVICE_KEYBOARD)
                               ? "WASD/Arrows:Move  Z/Space:Jump  X/J:Shoot/Charge  C/Shift:Dash  Esc:Pause"
                               : "Stick/DPad:Move  A:Jump  X/RT:Shoot/Charge  B/RB/LT:Dash  Start:Pause";
    assets_draw_text(gs->assets, controls, 6, LUMPER_VIRTUAL_HEIGHT - 13, 8, (Color){ 165, 190, 220, 255 });
}