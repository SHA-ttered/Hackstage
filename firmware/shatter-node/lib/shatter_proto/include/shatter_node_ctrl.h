#ifndef SHATTER_NODE_CTRL_H
#define SHATTER_NODE_CTRL_H

#include <stdbool.h>
#include <stdint.h>

/* Pure button + mode state machine for anchor and drone nodes, driven by (now_ms, pressed)
 * samples; no GPIO, timers or RTOS.
 *
 * Drone: starts "in transit" (waypoint 0xFE). A short press (released before
 * SHATTER_LONG_PRESS_MS) advances to the next waypoint 1..waypoint_count, wrapping from the last
 * back to 1, and asks for a tracker reset plus a double beep. A long press fires while still held:
 * waypoint becomes 0xFE (tracker reset) until the next short press, which goes to last visited + 1.
 * Anchor: ignores the button, waypoint is always 0xFF.
 * Button changes are accepted only after the raw level has been stable for SHATTER_DEBOUNCE_MS. */

#define SHATTER_DEBOUNCE_MS 30u
#define SHATTER_LONG_PRESS_MS 1000u
#define SHATTER_READY_SAMPLE_COUNT 10
#define SHATTER_LED_BLINK_PERIOD_MS 500u
#define SHATTER_BEEP_MS 80u

typedef enum { SHATTER_LED_OFF = 0, SHATTER_LED_BLINK, SHATTER_LED_SOLID } shatter_led_mode_t;
typedef enum { SHATTER_BEEP_NONE = 0, SHATTER_BEEP_READY, SHATTER_BEEP_DOUBLE } shatter_beep_t;

typedef struct {
    uint8_t kind;
    uint8_t waypoint_count;
    uint8_t waypoint; /* current: 1..count, 0xFE in transit, 0xFF n/a */
    uint8_t last_waypoint;
    bool raw_pressed;
    bool stable_pressed;
    bool long_fired;
    bool was_ready;
    uint32_t raw_since_ms;
    uint32_t press_start_ms;
} shatter_ctrl_t;

typedef struct {
    uint8_t waypoint;
    shatter_led_mode_t led;
    shatter_beep_t beep;  /* one-shot: non-NONE only on the update that triggers it */
    bool reset_tracker;   /* one-shot */
} shatter_ctrl_out_t;

void shatter_ctrl_init(shatter_ctrl_t *c, uint8_t kind, uint8_t waypoint_count);

/* `target_present`: tracker has a target; `sample_count`: its sampleCount. */
void shatter_ctrl_update(shatter_ctrl_t *c, uint32_t now_ms, bool pressed, bool target_present,
                         uint8_t sample_count, shatter_ctrl_out_t *out);

/* LED level for a mode at a time (blink: on for the first half of each period). */
bool shatter_led_level(shatter_led_mode_t mode, uint32_t now_ms);
/* Buzzer level `elapsed_ms` after a beep pattern started. Double = on, off, on, each BEEP_MS. */
bool shatter_beep_level(shatter_beep_t beep, uint32_t elapsed_ms);
uint32_t shatter_beep_duration_ms(shatter_beep_t beep);

#endif
