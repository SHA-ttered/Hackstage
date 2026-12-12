#include "shatter_node_ctrl.h"

#include <string.h>

#include "shatter_record.h"

#define BEEP_SLOTS_DOUBLE 3u /* on, gap, on */

static bool is_drone(const shatter_ctrl_t *c) { return c->kind == SHATTER_KIND_DRONE; }

void shatter_ctrl_init(shatter_ctrl_t *c, uint8_t kind, uint8_t waypoint_count) {
    if (c == NULL) {
        return;
    }
    memset(c, 0, sizeof *c);
    c->kind = kind;
    c->waypoint_count = waypoint_count;
    c->waypoint = is_drone(c) ? SHATTER_WAYPOINT_IN_TRANSIT : SHATTER_WAYPOINT_NOT_APPLICABLE;
}

static void debounce(shatter_ctrl_t *c, uint32_t now_ms, bool pressed, bool *press_edge, bool *release_edge) {
    if (pressed != c->raw_pressed) {
        c->raw_pressed = pressed;
        c->raw_since_ms = now_ms;
    }
    if (c->raw_pressed != c->stable_pressed && (uint32_t)(now_ms - c->raw_since_ms) >= SHATTER_DEBOUNCE_MS) {
        c->stable_pressed = c->raw_pressed;
        *press_edge = c->stable_pressed;
        *release_edge = !c->stable_pressed;
    }
}

static void advance_waypoint(shatter_ctrl_t *c, shatter_ctrl_out_t *out) {
    if (c->waypoint_count == 0) {
        return;
    }
    c->last_waypoint = (c->last_waypoint >= c->waypoint_count) ? 1 : (uint8_t)(c->last_waypoint + 1);
    c->waypoint = c->last_waypoint;
    out->reset_tracker = true;
    out->beep = SHATTER_BEEP_DOUBLE;
}

void shatter_ctrl_update(shatter_ctrl_t *c, uint32_t now_ms, bool pressed, bool target_present,
                         uint8_t sample_count, shatter_ctrl_out_t *out) {
    if (c == NULL || out == NULL) {
        return;
    }
    memset(out, 0, sizeof *out);
    bool press_edge = false;
    bool release_edge = false;
    debounce(c, now_ms, pressed, &press_edge, &release_edge);

    if (is_drone(c)) {
        if (press_edge) {
            c->press_start_ms = now_ms;
            c->long_fired = false;
        }
        if (release_edge && !c->long_fired) {
            advance_waypoint(c, out);
        }
        if (c->stable_pressed && !c->long_fired && (uint32_t)(now_ms - c->press_start_ms) >= SHATTER_LONG_PRESS_MS) {
            c->long_fired = true;
            c->waypoint = SHATTER_WAYPOINT_IN_TRANSIT;
            out->reset_tracker = true;
        }
    }

    bool ready = target_present && sample_count >= SHATTER_READY_SAMPLE_COUNT;
    bool at_waypoint = is_drone(c) && c->waypoint != SHATTER_WAYPOINT_IN_TRANSIT;
    bool beep_on_ready = ready && at_waypoint;
    if (out->reset_tracker) {
        /* Inputs still describe the old waypoint; stay quiet until the new one dips below ready. */
        c->was_ready = beep_on_ready;
    } else {
        if (beep_on_ready && !c->was_ready) {
            out->beep = SHATTER_BEEP_READY;
        }
        c->was_ready = beep_on_ready;
    }
    out->waypoint = c->waypoint;
    out->led = !target_present ? SHATTER_LED_OFF : (ready ? SHATTER_LED_SOLID : SHATTER_LED_BLINK);
}

bool shatter_led_level(shatter_led_mode_t mode, uint32_t now_ms) {
    if (mode == SHATTER_LED_SOLID) {
        return true;
    }
    if (mode == SHATTER_LED_BLINK) {
        return (now_ms % SHATTER_LED_BLINK_PERIOD_MS) < (SHATTER_LED_BLINK_PERIOD_MS / 2u);
    }
    return false;
}

uint32_t shatter_beep_duration_ms(shatter_beep_t beep) {
    switch (beep) {
    case SHATTER_BEEP_READY:
        return SHATTER_BEEP_MS;
    case SHATTER_BEEP_DOUBLE:
        return BEEP_SLOTS_DOUBLE * SHATTER_BEEP_MS;
    default:
        return 0;
    }
}

bool shatter_beep_level(shatter_beep_t beep, uint32_t elapsed_ms) {
    if (elapsed_ms >= shatter_beep_duration_ms(beep)) {
        return false;
    }
    uint32_t slot = elapsed_ms / SHATTER_BEEP_MS;
    return beep == SHATTER_BEEP_READY || slot % 2u == 0u;
}
