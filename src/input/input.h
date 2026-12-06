#ifndef LUMPER_INPUT_H
#define LUMPER_INPUT_H

#include <stdbool.h>
#include <stdint.h>

/* Compact bitmask so local & ENet remote inputs share the exact same format */
typedef enum InputAction {
    INPUT_NONE    = 0,
    INPUT_LEFT    = 1 << 0,
    INPUT_RIGHT   = 1 << 1,
    INPUT_UP      = 1 << 2,
    INPUT_DOWN    = 1 << 3,
    INPUT_JUMP    = 1 << 4,  /* Mega Man X Jump / Wall-Jump */
    INPUT_SHOOT   = 1 << 5,  /* Buster Tap / Hold-to-Charge */
    INPUT_DASH    = 1 << 6,  /* Ground & Air Dash */
    INPUT_SPECIAL = 1 << 7,  /* Secondary / Sub-action */
    INPUT_PAUSE   = 1 << 8,  /* Pause Overlay (non-pausing online) */
    INPUT_CONFIRM = 1 << 9,  /* Menu Accept */
    INPUT_CANCEL  = 1 << 10  /* Menu Back */
} InputAction;

typedef enum InputDeviceType {
    INPUT_DEVICE_KEYBOARD = 0,
    INPUT_DEVICE_GAMEPAD_XBOX,
    INPUT_DEVICE_GAMEPAD_PLAYSTATION,
    INPUT_DEVICE_GAMEPAD_GENERIC
} InputDeviceType;

typedef struct InputState {
    /* Hardware-rate state (updated once per render frame) */
    uint16_t live_mask;
    uint16_t prev_live_mask;
    uint16_t latched_pressed;
    uint16_t latched_released;

    /* Fixed-tick state (consumed by 60 Hz gameplay simulation) */
    uint16_t tick_mask;
    uint16_t tick_pressed;
    uint16_t tick_released;

    /* Analog telemetry */
    float axis_x;
    float axis_y;
    float left_trigger;
    float right_trigger;
    bool lt_calibrated;
    bool rt_calibrated;

    /* Active controller tracking & hot-plug resilience */
    int gamepad_id;
    bool gamepad_connected;
    char gamepad_name[128];
    InputDeviceType active_device;

    float device_notice_timer;
    char device_notice_text[64];
} InputState;

void input_init(InputState *in);

/* Call once per render frame before the fixed-step loop */
void input_poll_hardware(InputState *in);

/* Call at the start of every 60 Hz simulation tick */
void input_step_tick(InputState *in);

/* Query fixed-tick actions */
bool input_is_down(const InputState *in, InputAction action);
bool input_is_pressed(const InputState *in, InputAction action);
bool input_is_released(const InputState *in, InputAction action);
uint16_t input_get_tick_mask(const InputState *in);

/* Raylib 5.5 gamepad haptic feedback */
void input_trigger_rumble(const InputState *in, float left_motor, float right_motor, float duration_sec);

const char *input_device_label(InputDeviceType device);

#endif /* LUMPER_INPUT_H */