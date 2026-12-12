#include <unity.h>

#include "shatter_node_ctrl.h"
#include "shatter_record.h"

#define WAYPOINTS 4
#define STEP_MS 10

static shatter_ctrl_t ctrl;
static shatter_ctrl_out_t out;
static uint32_t now;
static int resets;
static int ready_beeps;
static int double_beeps;

void setUp(void) {
    now = 1000;
    resets = ready_beeps = double_beeps = 0;
    shatter_ctrl_init(&ctrl, SHATTER_KIND_DRONE, WAYPOINTS);
}
void tearDown(void) {}

/* Advances time by `ms` in STEP_MS ticks with constant inputs, tallying one-shot events. */
static void run(uint32_t ms, bool pressed, bool present, uint8_t count) {
    for (uint32_t elapsed = 0; elapsed < ms; elapsed += STEP_MS) {
        now += STEP_MS;
        shatter_ctrl_update(&ctrl, now, pressed, present, count, &out);
        resets += out.reset_tracker ? 1 : 0;
        ready_beeps += out.beep == SHATTER_BEEP_READY ? 1 : 0;
        double_beeps += out.beep == SHATTER_BEEP_DOUBLE ? 1 : 0;
    }
}

static void short_press(void) {
    run(200, true, false, 0);
    run(200, false, false, 0);
}

static void long_press(void) {
    run(1200, true, false, 0);
    run(200, false, false, 0);
}

void test_drone_starts_in_transit_with_led_off(void) {
    run(100, false, false, 0);
    TEST_ASSERT_EQUAL_UINT8(SHATTER_WAYPOINT_IN_TRANSIT, out.waypoint);
    TEST_ASSERT_EQUAL(SHATTER_LED_OFF, out.led);
    TEST_ASSERT_EQUAL(SHATTER_BEEP_NONE, out.beep);
}

void test_first_short_press_goes_to_waypoint_1(void) {
    short_press();
    TEST_ASSERT_EQUAL_UINT8(1, out.waypoint);
    TEST_ASSERT_EQUAL(1, resets);
    TEST_ASSERT_EQUAL(1, double_beeps);
}

void test_waypoint_does_not_change_until_release(void) {
    run(200, true, false, 0);
    TEST_ASSERT_EQUAL_UINT8(SHATTER_WAYPOINT_IN_TRANSIT, out.waypoint);
    run(100, false, false, 0);
    TEST_ASSERT_EQUAL_UINT8(1, out.waypoint);
}

void test_short_presses_advance_and_wrap(void) {
    for (uint8_t expected = 1; expected <= WAYPOINTS; expected++) {
        short_press();
        TEST_ASSERT_EQUAL_UINT8(expected, out.waypoint);
    }
    short_press();
    TEST_ASSERT_EQUAL_UINT8(1, out.waypoint);
    TEST_ASSERT_EQUAL(WAYPOINTS + 1, resets);
    TEST_ASSERT_EQUAL(WAYPOINTS + 1, double_beeps);
}

void test_long_press_enters_transit_while_still_held(void) {
    short_press();
    run(900, true, false, 0);
    TEST_ASSERT_EQUAL_UINT8(1, out.waypoint);
    run(200, true, false, 0);
    TEST_ASSERT_EQUAL_UINT8(SHATTER_WAYPOINT_IN_TRANSIT, out.waypoint);
}

void test_long_press_release_does_not_advance_and_resets_tracker_once(void) {
    short_press();
    resets = 0;
    long_press();
    TEST_ASSERT_EQUAL_UINT8(SHATTER_WAYPOINT_IN_TRANSIT, out.waypoint);
    TEST_ASSERT_EQUAL(1, resets);
}

void test_short_press_after_transit_goes_to_next_waypoint(void) {
    short_press();
    short_press();
    TEST_ASSERT_EQUAL_UINT8(2, out.waypoint);
    long_press();
    short_press();
    TEST_ASSERT_EQUAL_UINT8(3, out.waypoint);
}

void test_press_just_under_one_second_is_short(void) {
    run(950, true, false, 0); /* debounce 30 ms eats part of the hold */
    run(100, false, false, 0);
    TEST_ASSERT_EQUAL_UINT8(1, out.waypoint);
}

void test_bounce_shorter_than_debounce_is_ignored(void) {
    run(100, false, false, 0);
    run(STEP_MS, true, false, 0);
    run(100, false, false, 0);
    TEST_ASSERT_EQUAL_UINT8(SHATTER_WAYPOINT_IN_TRANSIT, out.waypoint);
    TEST_ASSERT_EQUAL(0, resets);
}

void test_contact_bounce_then_stable_press_counts_once(void) {
    for (int i = 0; i < 4; i++) {
        run(STEP_MS, true, false, 0);
        run(STEP_MS, false, false, 0);
    }
    run(200, true, false, 0);
    run(200, false, false, 0);
    TEST_ASSERT_EQUAL_UINT8(1, out.waypoint);
    TEST_ASSERT_EQUAL(1, resets);
}

void test_release_bounce_does_not_double_advance(void) {
    run(200, true, false, 0);
    run(STEP_MS, false, false, 0);
    run(STEP_MS, true, false, 0);
    run(STEP_MS, false, false, 0);
    run(STEP_MS, true, false, 0);
    run(200, false, false, 0);
    TEST_ASSERT_EQUAL_UINT8(1, out.waypoint);
    TEST_ASSERT_EQUAL(1, resets);
}

void test_anchor_ignores_button_and_reports_not_applicable(void) {
    shatter_ctrl_init(&ctrl, SHATTER_KIND_ANCHOR, 0);
    short_press();
    long_press();
    TEST_ASSERT_EQUAL_UINT8(SHATTER_WAYPOINT_NOT_APPLICABLE, out.waypoint);
    TEST_ASSERT_EQUAL(0, resets);
    TEST_ASSERT_EQUAL(0, double_beeps);
}

void test_led_off_without_target(void) {
    run(100, false, false, 0);
    TEST_ASSERT_EQUAL(SHATTER_LED_OFF, out.led);
}

void test_led_blinks_below_ready_count(void) {
    run(100, false, true, 1);
    TEST_ASSERT_EQUAL(SHATTER_LED_BLINK, out.led);
    run(100, false, true, SHATTER_READY_SAMPLE_COUNT - 1);
    TEST_ASSERT_EQUAL(SHATTER_LED_BLINK, out.led);
}

void test_led_solid_at_ready_count(void) {
    run(100, false, true, SHATTER_READY_SAMPLE_COUNT);
    TEST_ASSERT_EQUAL(SHATTER_LED_SOLID, out.led);
}

void test_ready_beep_fires_once_at_waypoint(void) {
    short_press();
    double_beeps = 0;
    run(100, false, true, 5);
    TEST_ASSERT_EQUAL(0, ready_beeps);
    run(500, false, true, SHATTER_READY_SAMPLE_COUNT);
    run(500, false, true, 40);
    TEST_ASSERT_EQUAL(1, ready_beeps);
}

void test_ready_beep_not_fired_while_in_transit(void) {
    run(500, false, true, 40);
    TEST_ASSERT_EQUAL(0, ready_beeps);
}

void test_ready_beep_rearms_after_waypoint_change(void) {
    short_press();
    run(300, false, true, 12);
    short_press();
    run(300, false, true, 12);
    TEST_ASSERT_EQUAL(2, ready_beeps);
}

void test_ready_beep_rearms_when_target_lost(void) {
    short_press();
    run(300, false, true, 12);
    run(300, false, false, 0);
    run(300, false, true, 12);
    TEST_ASSERT_EQUAL(2, ready_beeps);
}

void test_anchor_does_not_beep_when_ready(void) {
    shatter_ctrl_init(&ctrl, SHATTER_KIND_ANCHOR, 0);
    run(300, false, true, 30);
    TEST_ASSERT_EQUAL(0, ready_beeps);
    TEST_ASSERT_EQUAL(SHATTER_LED_SOLID, out.led);
}

void test_waypoint_change_wins_over_ready_beep_same_tick(void) {
    short_press();
    run(300, false, true, 12);
    ready_beeps = double_beeps = 0;
    run(200, true, true, 12);
    run(100, false, true, 12);
    TEST_ASSERT_EQUAL(1, double_beeps);
}

void test_led_level_off_solid_blink(void) {
    TEST_ASSERT_FALSE(shatter_led_level(SHATTER_LED_OFF, 0));
    TEST_ASSERT_TRUE(shatter_led_level(SHATTER_LED_SOLID, 12345));
    TEST_ASSERT_TRUE(shatter_led_level(SHATTER_LED_BLINK, 0));
    TEST_ASSERT_FALSE(shatter_led_level(SHATTER_LED_BLINK, SHATTER_LED_BLINK_PERIOD_MS / 2));
    TEST_ASSERT_TRUE(shatter_led_level(SHATTER_LED_BLINK, SHATTER_LED_BLINK_PERIOD_MS));
}

void test_beep_level_ready_is_one_short_beep(void) {
    TEST_ASSERT_TRUE(shatter_beep_level(SHATTER_BEEP_READY, 0));
    TEST_ASSERT_TRUE(shatter_beep_level(SHATTER_BEEP_READY, SHATTER_BEEP_MS - 1));
    TEST_ASSERT_FALSE(shatter_beep_level(SHATTER_BEEP_READY, SHATTER_BEEP_MS));
    TEST_ASSERT_FALSE(shatter_beep_level(SHATTER_BEEP_NONE, 0));
}

void test_beep_level_double_is_two_beeps(void) {
    TEST_ASSERT_TRUE(shatter_beep_level(SHATTER_BEEP_DOUBLE, 0));
    TEST_ASSERT_FALSE(shatter_beep_level(SHATTER_BEEP_DOUBLE, SHATTER_BEEP_MS));
    TEST_ASSERT_TRUE(shatter_beep_level(SHATTER_BEEP_DOUBLE, 2 * SHATTER_BEEP_MS));
    TEST_ASSERT_FALSE(shatter_beep_level(SHATTER_BEEP_DOUBLE, 3 * SHATTER_BEEP_MS));
    TEST_ASSERT_EQUAL(3 * SHATTER_BEEP_MS, shatter_beep_duration_ms(SHATTER_BEEP_DOUBLE));
    TEST_ASSERT_EQUAL(SHATTER_BEEP_MS, shatter_beep_duration_ms(SHATTER_BEEP_READY));
}

int main(void) {
    UNITY_BEGIN();
    RUN_TEST(test_drone_starts_in_transit_with_led_off);
    RUN_TEST(test_first_short_press_goes_to_waypoint_1);
    RUN_TEST(test_waypoint_does_not_change_until_release);
    RUN_TEST(test_short_presses_advance_and_wrap);
    RUN_TEST(test_long_press_enters_transit_while_still_held);
    RUN_TEST(test_long_press_release_does_not_advance_and_resets_tracker_once);
    RUN_TEST(test_short_press_after_transit_goes_to_next_waypoint);
    RUN_TEST(test_press_just_under_one_second_is_short);
    RUN_TEST(test_bounce_shorter_than_debounce_is_ignored);
    RUN_TEST(test_contact_bounce_then_stable_press_counts_once);
    RUN_TEST(test_release_bounce_does_not_double_advance);
    RUN_TEST(test_anchor_ignores_button_and_reports_not_applicable);
    RUN_TEST(test_led_off_without_target);
    RUN_TEST(test_led_blinks_below_ready_count);
    RUN_TEST(test_led_solid_at_ready_count);
    RUN_TEST(test_ready_beep_fires_once_at_waypoint);
    RUN_TEST(test_ready_beep_not_fired_while_in_transit);
    RUN_TEST(test_ready_beep_rearms_after_waypoint_change);
    RUN_TEST(test_ready_beep_rearms_when_target_lost);
    RUN_TEST(test_anchor_does_not_beep_when_ready);
    RUN_TEST(test_waypoint_change_wins_over_ready_beep_same_tick);
    RUN_TEST(test_led_level_off_solid_blink);
    RUN_TEST(test_beep_level_ready_is_one_short_beep);
    RUN_TEST(test_beep_level_double_is_two_beeps);
    return UNITY_END();
}
