#include <string.h>
#include <unity.h>

#include "shatter_rssi_track.h"

static shatter_rssi_track_t track;
static shatter_rssi_snapshot_t snap;

static const uint8_t ADDR_1[6] = {1, 2, 3, 4, 5, 6};
static const uint8_t ADDR_2[6] = {9, 8, 7, 6, 5, 4};

void setUp(void) { shatter_rssi_track_init(&track); memset(&snap, 0, sizeof snap); }
void tearDown(void) {}

static void feed(const uint8_t *addr, int8_t rssi, uint32_t t) { shatter_rssi_track_add(&track, addr, rssi, t); }

void test_empty_tracker_has_no_snapshot(void) {
    TEST_ASSERT_FALSE(shatter_rssi_track_snapshot(&track, 0, &snap));
}

void test_first_sample_becomes_value(void) {
    feed(ADDR_1, -64, 1000);
    TEST_ASSERT_TRUE(shatter_rssi_track_snapshot(&track, 1000, &snap));
    TEST_ASSERT_EQUAL_INT8(-64, snap.rssi);
    TEST_ASSERT_EQUAL_UINT8(1, snap.sample_count);
    TEST_ASSERT_EQUAL_UINT8(0, snap.spread);
    TEST_ASSERT_EQUAL_UINT8(0, snap.age_ds);
}

void test_median_rejects_single_outlier(void) {
    uint32_t t = 0;
    for (int i = 0; i < 4; i++) feed(ADDR_1, -64, t += 80);
    feed(ADDR_1, -97, t += 80);
    for (int i = 0; i < 4; i++) feed(ADDR_1, -64, t += 80);
    TEST_ASSERT_TRUE(shatter_rssi_track_snapshot(&track, t, &snap));
    TEST_ASSERT_EQUAL_INT8(-64, snap.rssi);
}

void test_ema_converges_toward_new_level(void) {
    uint32_t t = 0;
    for (int i = 0; i < 9; i++) feed(ADDR_1, -60, t += 80);
    for (int i = 0; i < 30; i++) feed(ADDR_1, -80, t += 80);
    shatter_rssi_track_snapshot(&track, t, &snap);
    TEST_ASSERT_INT8_WITHIN(1, -80, snap.rssi);
}

void test_ema_smooths_step_with_alpha_0_3(void) {
    /* ring full of -60 then five -80: median flips at the 5th new sample.
       Medians: -60 x4, then -80. EMA after flip = 0.3*-80 + 0.7*-60 = -66. */
    uint32_t t = 0;
    for (int i = 0; i < 9; i++) feed(ADDR_1, -60, t += 80);
    for (int i = 0; i < 5; i++) feed(ADDR_1, -80, t += 80);
    shatter_rssi_track_snapshot(&track, t, &snap);
    TEST_ASSERT_EQUAL_INT8(-66, snap.rssi);
}

void test_even_count_median_averages_middle_pair(void) {
    feed(ADDR_1, -60, 0);
    feed(ADDR_1, -70, 80); /* median -65; EMA: 0.3*-65 + 0.7*-60 = -61.5 */
    shatter_rssi_track_snapshot(&track, 80, &snap);
    TEST_ASSERT_INT8_WITHIN(1, -62, snap.rssi);
}

void test_spread_is_iqr_for_nine_samples(void) {
    /* sorted: -70 -68 -66 -64 -64 -62 -60 -58 -56 ; idx 2 and 6 -> -66 and -60 = 6 */
    const int8_t v[9] = {-64, -70, -56, -66, -60, -68, -58, -64, -62};
    for (int i = 0; i < 9; i++) feed(ADDR_1, v[i], (uint32_t)i * 80);
    shatter_rssi_track_snapshot(&track, 640, &snap);
    TEST_ASSERT_EQUAL_UINT8(6, snap.spread);
}

void test_spread_is_iqr_ignores_single_outlier(void) {
    uint32_t t = 0;
    for (int i = 0; i < 4; i++) feed(ADDR_1, -64, t += 80);
    feed(ADDR_1, -97, t += 80);
    for (int i = 0; i < 4; i++) feed(ADDR_1, -64, t += 80);
    shatter_rssi_track_snapshot(&track, t, &snap);
    TEST_ASSERT_EQUAL_UINT8(0, snap.spread);
}

void test_spread_is_max_minus_min_below_four_samples(void) {
    feed(ADDR_1, -60, 0);
    feed(ADDR_1, -97, 80);
    feed(ADDR_1, -64, 160);
    shatter_rssi_track_snapshot(&track, 160, &snap);
    TEST_ASSERT_EQUAL_UINT8(37, snap.spread);
}

void test_spread_full_int8_range_fits_uint8(void) {
    feed(ADDR_1, 127, 0);
    feed(ADDR_1, -128, 80); /* range 255 is the maximum and fits */
    shatter_rssi_track_snapshot(&track, 80, &snap);
    TEST_ASSERT_EQUAL_UINT8(255, snap.spread);
}

void test_sample_count_counts_all_samples_and_saturates(void) {
    for (int i = 0; i < 300; i++) feed(ADDR_1, -64, (uint32_t)i * 10);
    shatter_rssi_track_snapshot(&track, 3000, &snap);
    TEST_ASSERT_EQUAL_UINT8(255, snap.sample_count);
}

void test_sample_count_is_exact_below_saturation(void) {
    for (int i = 0; i < 12; i++) feed(ADDR_1, -64, (uint32_t)i * 80);
    shatter_rssi_track_snapshot(&track, 960, &snap);
    TEST_ASSERT_EQUAL_UINT8(12, snap.sample_count);
}

void test_age_in_deciseconds(void) {
    feed(ADDR_1, -64, 1000);
    shatter_rssi_track_snapshot(&track, 1550, &snap);
    TEST_ASSERT_EQUAL_UINT8(5, snap.age_ds);
}

void test_age_just_before_the_stale_timeout(void) {
    feed(ADDR_1, -64, 0);
    shatter_rssi_track_snapshot(&track, 4990, &snap); /* 49 ds, still within 5 s */
    TEST_ASSERT_EQUAL_UINT8(49, snap.age_ds);
}

void test_age_survives_millisecond_wraparound(void) {
    feed(ADDR_1, -64, 0xFFFFFF00u);
    shatter_rssi_track_snapshot(&track, 0x00000200u, &snap);
    TEST_ASSERT_EQUAL_UINT8(7, snap.age_ds); /* 0x300 ms = 768 ms */
}

void test_reset_clears_everything(void) {
    for (int i = 0; i < 5; i++) feed(ADDR_1, -64, (uint32_t)i * 80);
    shatter_rssi_track_reset(&track);
    TEST_ASSERT_FALSE(shatter_rssi_track_snapshot(&track, 400, &snap));
    feed(ADDR_1, -80, 500);
    shatter_rssi_track_snapshot(&track, 500, &snap);
    TEST_ASSERT_EQUAL_INT8(-80, snap.rssi);
    TEST_ASSERT_EQUAL_UINT8(1, snap.sample_count);
}

void test_stale_track_is_dropped_after_5_s(void) {
    /* A stopped or cancelled SOS must disappear quickly: an iPhone in the foreground is heard
       ~12 times a second, so 5 s of silence means it is gone (or locked). */
    feed(ADDR_1, -64, 0);
    TEST_ASSERT_TRUE(shatter_rssi_track_snapshot(&track, 4999, &snap));
    TEST_ASSERT_FALSE(shatter_rssi_track_snapshot(&track, 5000, &snap));
    TEST_ASSERT_FALSE(shatter_rssi_track_snapshot(&track, 5001, &snap));
}

void test_new_address_after_expiry_starts_fresh(void) {
    feed(ADDR_1, -50, 0);
    feed(ADDR_2, -80, 40000);
    TEST_ASSERT_TRUE(shatter_rssi_track_snapshot(&track, 40000, &snap));
    TEST_ASSERT_EQUAL_INT8(-80, snap.rssi);
    TEST_ASSERT_EQUAL_UINT8(1, snap.sample_count);
}

void test_most_recently_heard_address_wins(void) {
    for (int i = 0; i < 6; i++) feed(ADDR_1, -50, (uint32_t)i * 80);
    feed(ADDR_2, -80, 600);
    shatter_rssi_track_snapshot(&track, 600, &snap);
    TEST_ASSERT_EQUAL_INT8(-80, snap.rssi);
    TEST_ASSERT_EQUAL_UINT8(1, snap.sample_count);
    /* old address heard again becomes active again, its history intact */
    feed(ADDR_1, -50, 700);
    shatter_rssi_track_snapshot(&track, 700, &snap);
    TEST_ASSERT_EQUAL_INT8(-50, snap.rssi);
    TEST_ASSERT_EQUAL_UINT8(7, snap.sample_count);
}

void test_same_address_keeps_accumulating(void) {
    feed(ADDR_1, -64, 0);
    feed(ADDR_1, -64, 80);
    shatter_rssi_track_snapshot(&track, 80, &snap);
    TEST_ASSERT_EQUAL_UINT8(2, snap.sample_count);
}

void test_more_addresses_than_slots_evicts_oldest(void) {
    for (uint8_t i = 0; i < SHATTER_TRACK_SLOTS + 2; i++) {
        uint8_t addr[6] = {i, 0, 0, 0, 0, 1};
        shatter_rssi_track_add(&track, addr, -60, (uint32_t)i * 100);
    }
    TEST_ASSERT_TRUE(shatter_rssi_track_snapshot(&track, 1000, &snap));
    TEST_ASSERT_EQUAL_UINT8(1, snap.sample_count);
}

void test_null_arguments_are_safe(void) {
    shatter_rssi_track_add(NULL, ADDR_1, -64, 0);
    shatter_rssi_track_add(&track, NULL, -64, 0);
    TEST_ASSERT_FALSE(shatter_rssi_track_snapshot(&track, 0, NULL));
    TEST_ASSERT_FALSE(shatter_rssi_track_snapshot(NULL, 0, &snap));
    shatter_rssi_track_reset(NULL);
    TEST_PASS();
}

int main(void) {
    UNITY_BEGIN();
    RUN_TEST(test_empty_tracker_has_no_snapshot);
    RUN_TEST(test_first_sample_becomes_value);
    RUN_TEST(test_median_rejects_single_outlier);
    RUN_TEST(test_ema_converges_toward_new_level);
    RUN_TEST(test_ema_smooths_step_with_alpha_0_3);
    RUN_TEST(test_even_count_median_averages_middle_pair);
    RUN_TEST(test_spread_is_iqr_for_nine_samples);
    RUN_TEST(test_spread_is_iqr_ignores_single_outlier);
    RUN_TEST(test_spread_is_max_minus_min_below_four_samples);
    RUN_TEST(test_spread_full_int8_range_fits_uint8);
    RUN_TEST(test_sample_count_counts_all_samples_and_saturates);
    RUN_TEST(test_sample_count_is_exact_below_saturation);
    RUN_TEST(test_age_in_deciseconds);
    RUN_TEST(test_age_just_before_the_stale_timeout);
    RUN_TEST(test_age_survives_millisecond_wraparound);
    RUN_TEST(test_reset_clears_everything);
    RUN_TEST(test_stale_track_is_dropped_after_5_s);
    RUN_TEST(test_new_address_after_expiry_starts_fresh);
    RUN_TEST(test_most_recently_heard_address_wins);
    RUN_TEST(test_same_address_keeps_accumulating);
    RUN_TEST(test_more_addresses_than_slots_evicts_oldest);
    RUN_TEST(test_null_arguments_are_safe);
    return UNITY_END();
}
