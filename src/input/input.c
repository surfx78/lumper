#include "input/input.h"
#include "core/config.h"

#include <ctype.h>
#include <math.h>
#include <raylib.h>
#include <stdio.h>
#include <string.h>

#define MAX_GAMEPAD_SLOTS 4

static bool contains_icase(const char *haystack, const char *needle) {
    if (!haystack || !needle || !*needle) {
        return false;
    }
    size_t nlen = strlen(needle);
    for (const char *p = haystack; *p != '\0'; ++p) {
        size_t i = 0;
        while (i < nlen && p[i] != '\0' &&
               tolower((unsigned char)p[i]) == tolower((unsigned char)needle[i])) {
            ++i;
        }
        if (i == nlen) {
            return true;
        }
    }
    return false;
}

static InputDeviceType classify_gamepad(const char *name) {
    if (!name) {
        return INPUT_DEVICE_GAMEPAD_GENERIC;
    }
    if (contains_icase(name, "xbox") ||
        contains_icase(name, "xinput") ||
        contains_icase(name, "360")) {
        return INPUT_DEVICE_GAMEPAD_XBOX;
    }
    if (contains_icase(name, "playstation") ||
        contains_icase(name, "dualshock") ||
        contains_icase(name, "dualsense") ||
        contains_icase(name, "ps4") ||
        contains_icase(name, "ps5") ||
        contains_icase(name, "sony") ||
        contains_icase(name, "wireless controller")) {
        return INPUT_DEVICE_GAMEPAD_PLAYSTATION;
    }
    return INPUT_DEVICE_GAMEPAD_GENERIC;
}

static float apply_deadzone(float value, float deadzone) {
    float mag = fabsf(value);
    if (mag < deadzone) {
        return 0.0f;
    }
    float scaled = (mag - deadzone) / (1.0f - deadzone);
    if (scaled > 1.0f) {
        scaled = 1.0f;
    }
    return (value < 0.0f) ? -scaled : scaled;
}

static float normalize_trigger(float raw, bool *calibrated) {
    if (raw < -0.5f) {
        *calibrated = true;
    }
    if (*calibrated) {
        float norm = (raw + 1.0f) * 0.5f;
        if (norm < 0.0f) return 0.0f;
        if (norm > 1.0f) return 1.0f;
        return norm;
    }
    if (raw > 0.05f) {
        return (raw > 1.0f) ? 1.0f : raw;
    }
    return 0.0f;
}

static void refresh_gamepad_connection(InputState *in, bool emit_notice) {
    if (in->gamepad_connected && in->gamepad_id >= 0 && IsGamepadAvailable(in->gamepad_id)) {
        return;
    }

    bool was_connected = in->gamepad_connected;
    in->gamepad_connected = false;
    in->gamepad_id = -1;
    in->gamepad_name[0] = '\0';
    in->lt_calibrated = false;
    in->rt_calibrated = false;

    for (int i = 0; i < MAX_GAMEPAD_SLOTS; ++i) {
        if (IsGamepadAvailable(i)) {
            in->gamepad_id = i;
            in->gamepad_connected = true;
            const char *name = GetGamepadName(i);
            if (name) {
                snprintf(in->gamepad_name, sizeof(in->gamepad_name), "%s", name);
            } else {
                snprintf(in->gamepad_name, sizeof(in->gamepad_name), "Unknown Gamepad");
            }
            SetGamepadVibration(i, 0.0f, 0.0f, 0.0f);
            if (!was_connected && emit_notice) {
                in->active_device = classify_gamepad(in->gamepad_name);
                snprintf(in->device_notice_text, sizeof(in->device_notice_text),
                         "%s CONNECTED", input_device_label(in->active_device));
                in->device_notice_timer = 3.0f;
            }
            return;
        }
    }

    if (was_connected) {
        /* Guarantee clean fallback with zero stuck buttons/triggers */
        in->active_device = INPUT_DEVICE_KEYBOARD;
        in->axis_x = 0.0f;
        in->axis_y = 0.0f;
        in->left_trigger = 0.0f;
        in->right_trigger = 0.0f;
        if (emit_notice) {
            snprintf(in->device_notice_text, sizeof(in->device_notice_text),
                     "CONTROLLER UNPLUGGED - KEYBOARD ACTIVE");
            in->device_notice_timer = 3.5f;
        }
    }
}

void input_init(InputState *in) {
    memset(in, 0, sizeof(*in));
    in->gamepad_id = -1;
    in->active_device = INPUT_DEVICE_KEYBOARD;
    refresh_gamepad_connection(in, false);
    if (in->gamepad_connected) {
        in->active_device = classify_gamepad(in->gamepad_name);
    }
}

void input_poll_hardware(InputState *in) {
    refresh_gamepad_connection(in, true);

    uint16_t kb_mask = 0;
    uint16_t pad_mask = 0;

    in->axis_x = 0.0f;
    in->axis_y = 0.0f;
    in->left_trigger = 0.0f;
    in->right_trigger = 0.0f;

    /* Prevent stuck inputs across Alt+Tab / multi-window focus switches */
    if (IsWindowFocused()) {
        if (IsKeyDown(KEY_LEFT)  || IsKeyDown(KEY_A)) kb_mask |= INPUT_LEFT;
        if (IsKeyDown(KEY_RIGHT) || IsKeyDown(KEY_D)) kb_mask |= INPUT_RIGHT;
        if (IsKeyDown(KEY_UP)    || IsKeyDown(KEY_W)) kb_mask |= INPUT_UP;
        if (IsKeyDown(KEY_DOWN)  || IsKeyDown(KEY_S)) kb_mask |= INPUT_DOWN;

        if (IsKeyDown(KEY_Z) || IsKeyDown(KEY_SPACE) || IsKeyDown(KEY_K))      kb_mask |= INPUT_JUMP;
        if (IsKeyDown(KEY_X) || IsKeyDown(KEY_J))                              kb_mask |= INPUT_SHOOT;
        if (IsKeyDown(KEY_C) || IsKeyDown(KEY_LEFT_SHIFT) || IsKeyDown(KEY_L)) kb_mask |= INPUT_DASH;
        if (IsKeyDown(KEY_V))                                                  kb_mask |= INPUT_SPECIAL;
        if (IsKeyDown(KEY_ESCAPE) || IsKeyDown(KEY_P))                         kb_mask |= INPUT_PAUSE;

        if (IsKeyDown(KEY_ENTER) || IsKeyDown(KEY_Z) || IsKeyDown(KEY_SPACE))  kb_mask |= INPUT_CONFIRM;
        if (IsKeyDown(KEY_ESCAPE) || IsKeyDown(KEY_BACKSPACE) || IsKeyDown(KEY_X)) kb_mask |= INPUT_CANCEL;

        if (in->gamepad_connected && in->gamepad_id >= 0) {
            int id = in->gamepad_id;

            float raw_x = GetGamepadAxisMovement(id, GAMEPAD_AXIS_LEFT_X);
            float raw_y = GetGamepadAxisMovement(id, GAMEPAD_AXIS_LEFT_Y);
            in->axis_x = apply_deadzone(raw_x, LUMPER_STICK_DEADZONE);
            in->axis_y = apply_deadzone(raw_y, LUMPER_STICK_DEADZONE);

            float raw_lt = GetGamepadAxisMovement(id, GAMEPAD_AXIS_LEFT_TRIGGER);
            float raw_rt = GetGamepadAxisMovement(id, GAMEPAD_AXIS_RIGHT_TRIGGER);
            in->left_trigger = normalize_trigger(raw_lt, &in->lt_calibrated);
            in->right_trigger = normalize_trigger(raw_rt, &in->rt_calibrated);

            if (IsGamepadButtonDown(id, GAMEPAD_BUTTON_LEFT_FACE_LEFT)  || in->axis_x < -0.1f) pad_mask |= INPUT_LEFT;
            if (IsGamepadButtonDown(id, GAMEPAD_BUTTON_LEFT_FACE_RIGHT) || in->axis_x >  0.1f) pad_mask |= INPUT_RIGHT;
            if (IsGamepadButtonDown(id, GAMEPAD_BUTTON_LEFT_FACE_UP)    || in->axis_y < -0.1f) pad_mask |= INPUT_UP;
            if (IsGamepadButtonDown(id, GAMEPAD_BUTTON_LEFT_FACE_DOWN)  || in->axis_y >  0.1f) pad_mask |= INPUT_DOWN;

            if (IsGamepadButtonDown(id, GAMEPAD_BUTTON_RIGHT_FACE_DOWN)) {
                pad_mask |= INPUT_JUMP | INPUT_CONFIRM;
            }
            if (IsGamepadButtonDown(id, GAMEPAD_BUTTON_RIGHT_FACE_LEFT) ||
                IsGamepadButtonDown(id, GAMEPAD_BUTTON_RIGHT_TRIGGER_2) ||
                in->right_trigger >= LUMPER_TRIGGER_THRESHOLD) {
                pad_mask |= INPUT_SHOOT;
            }
            if (IsGamepadButtonDown(id, GAMEPAD_BUTTON_RIGHT_FACE_RIGHT) ||
                IsGamepadButtonDown(id, GAMEPAD_BUTTON_RIGHT_TRIGGER_1) ||
                IsGamepadButtonDown(id, GAMEPAD_BUTTON_LEFT_TRIGGER_2) ||
                in->left_trigger >= LUMPER_TRIGGER_THRESHOLD) {
                pad_mask |= INPUT_DASH;
            }
            if (IsGamepadButtonDown(id, GAMEPAD_BUTTON_RIGHT_FACE_RIGHT)) {
                pad_mask |= INPUT_CANCEL;
            }
            if (IsGamepadButtonDown(id, GAMEPAD_BUTTON_RIGHT_FACE_UP) ||
                IsGamepadButtonDown(id, GAMEPAD_BUTTON_LEFT_TRIGGER_1)) {
                pad_mask |= INPUT_SPECIAL;
            }
            if (IsGamepadButtonDown(id, GAMEPAD_BUTTON_MIDDLE_RIGHT)) {
                pad_mask |= INPUT_PAUSE;
            }
        }
    }

    if (pad_mask != 0) {
        in->active_device = classify_gamepad(in->gamepad_name);
    } else if (kb_mask != 0) {
        in->active_device = INPUT_DEVICE_KEYBOARD;
    }

    uint16_t merged = (uint16_t)(kb_mask | pad_mask);
    in->latched_pressed  |= (uint16_t)(merged & (uint16_t)(~in->live_mask));
    in->latched_released |= (uint16_t)(in->live_mask & (uint16_t)(~merged));
    in->prev_live_mask = in->live_mask;
    in->live_mask = merged;
}

void input_step_tick(InputState *in) {
    in->tick_mask     = in->live_mask;
    in->tick_pressed  = in->latched_pressed;
    in->tick_released = in->latched_released;

    in->latched_pressed = 0;
    in->latched_released = 0;

    if (in->device_notice_timer > 0.0f) {
        in->device_notice_timer -= LUMPER_FIXED_DT;
        if (in->device_notice_timer < 0.0f) {
            in->device_notice_timer = 0.0f;
        }
    }
}

bool input_is_down(const InputState *in, InputAction action) {
    return (in->tick_mask & (uint16_t)action) != 0;
}

bool input_is_pressed(const InputState *in, InputAction action) {
    return (in->tick_pressed & (uint16_t)action) != 0;
}

bool input_is_released(const InputState *in, InputAction action) {
    return (in->tick_released & (uint16_t)action) != 0;
}

uint16_t input_get_tick_mask(const InputState *in) {
    return in->tick_mask;
}

void input_trigger_rumble(const InputState *in, float left_motor, float right_motor, float duration_sec) {
    if (!in || !in->gamepad_connected || in->gamepad_id < 0) {
        return;
    }
    if (left_motor < 0.0f) left_motor = 0.0f;
    if (left_motor > 1.0f) left_motor = 1.0f;
    if (right_motor < 0.0f) right_motor = 0.0f;
    if (right_motor > 1.0f) right_motor = 1.0f;
    if (duration_sec < 0.0f) duration_sec = 0.0f;

    SetGamepadVibration(in->gamepad_id, left_motor, right_motor, duration_sec);
}

const char *input_device_label(InputDeviceType device) {
    switch (device) {
        case INPUT_DEVICE_GAMEPAD_XBOX:        return "Xbox Controller";
        case INPUT_DEVICE_GAMEPAD_PLAYSTATION: return "PlayStation Controller";
        case INPUT_DEVICE_GAMEPAD_GENERIC:     return "Generic Gamepad";
        case INPUT_DEVICE_KEYBOARD:
        default:                               return "Keyboard";
    }
}