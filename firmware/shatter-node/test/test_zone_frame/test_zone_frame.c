#include <string.h>
#include <unity.h>

#include "shatter_zone_frame.h"

void setUp(void) {}
void tearDown(void) {}

/* Golden vector: keep identical to test/golden_vectors.md and ZoneFrameTests.swift.
 * Beacon from anchor 1, zone 4 (Bar), seq 0x2A. */
static const uint8_t GOLDEN_BEACON[24] = {0xFF, 0xFF, 0x5A, 0x01, 0x01, 0x01, 0x04, 0x2A, 0x02, 0x00, 0x00, 0x00,
                                          0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00};

void test_beacon_payload_matches_golden(void) {
    uint8_t out[SHATTER_ZONE_FRAME_MFR_LEN];
    shatter_zone_frame_beacon_payload(1, 4, 0x2A, out);
    TEST_ASSERT_EQUAL_UINT8_ARRAY(GOLDEN_BEACON, out, 24);
}

void test_beacon_scan_rsp_has_ad_header_and_fits(void) {
    uint8_t out[SHATTER_ADV_MAX_LEN];
    size_t len = shatter_build_beacon_scan_rsp(1, 4, 0x2A, out, sizeof out);
    TEST_ASSERT_EQUAL_UINT(26, len);
    TEST_ASSERT_LESS_OR_EQUAL_UINT(SHATTER_ADV_MAX_LEN, len);
    TEST_ASSERT_EQUAL_UINT8(25, out[0]);
    TEST_ASSERT_EQUAL_UINT8(0xFF, out[1]);
    TEST_ASSERT_EQUAL_UINT8_ARRAY(GOLDEN_BEACON, &out[2], 24);
}

void test_scan_rsp_rejects_small_buffer_null_and_no_zone(void) {
    uint8_t out[SHATTER_ADV_MAX_LEN];
    TEST_ASSERT_EQUAL_UINT(0, shatter_build_beacon_scan_rsp(1, 4, 0, out, 25));
    TEST_ASSERT_EQUAL_UINT(0, shatter_build_beacon_scan_rsp(1, 4, 0, NULL, 31));
    TEST_ASSERT_EQUAL_UINT(0, shatter_build_beacon_scan_rsp(1, 0, 0, out, sizeof out));
    TEST_ASSERT_EQUAL_UINT(0, shatter_build_beacon_scan_rsp(1, 6, 0, out, sizeof out));
}

void test_parse_golden(void) {
    shatter_zone_frame_t f;
    TEST_ASSERT_TRUE(shatter_zone_frame_parse(GOLDEN_BEACON, sizeof GOLDEN_BEACON, &f));
    TEST_ASSERT_EQUAL_UINT8(SHATTER_ZONE_FRAME_KIND_BEACON, f.kind);
    TEST_ASSERT_EQUAL_UINT8(1, f.anchor_id);
    TEST_ASSERT_EQUAL_UINT8(4, f.zone_id);
    TEST_ASSERT_EQUAL_UINT8(0x2A, f.seq);
    TEST_ASSERT_EQUAL_UINT8(2, f.body[0]);
}

void test_parse_rejects_bad_input(void) {
    shatter_zone_frame_t f;
    uint8_t b[24];
    TEST_ASSERT_FALSE(shatter_zone_frame_parse(NULL, 24, &f));
    TEST_ASSERT_FALSE(shatter_zone_frame_parse(GOLDEN_BEACON, 24, NULL));
    TEST_ASSERT_FALSE(shatter_zone_frame_parse(GOLDEN_BEACON, 23, &f));
    TEST_ASSERT_FALSE(shatter_zone_frame_parse(GOLDEN_BEACON, 25, &f));
    memcpy(b, GOLDEN_BEACON, 24); b[2] = 0x53;
    TEST_ASSERT_FALSE(shatter_zone_frame_parse(b, 24, &f));
    memcpy(b, GOLDEN_BEACON, 24); b[3] = 2;
    TEST_ASSERT_FALSE(shatter_zone_frame_parse(b, 24, &f));
    memcpy(b, GOLDEN_BEACON, 24); b[6] = 0;
    TEST_ASSERT_FALSE(shatter_zone_frame_parse(b, 24, &f));
    memcpy(b, GOLDEN_BEACON, 24); b[6] = 6;
    TEST_ASSERT_FALSE(shatter_zone_frame_parse(b, 24, &f));
    memcpy(b, GOLDEN_BEACON, 24); b[0] = 0x00;
    TEST_ASSERT_FALSE(shatter_zone_frame_parse(b, 24, &f));
}

void test_beacon_choice_alternates_only_while_a_target_is_heard(void) {
    for (uint8_t n = 0; n < 6; n++) {
        TEST_ASSERT_TRUE(shatter_zone_frame_send_beacon(4, false, n));
        TEST_ASSERT_FALSE(shatter_zone_frame_send_beacon(0, false, n));
        TEST_ASSERT_FALSE(shatter_zone_frame_send_beacon(0, true, n));
        TEST_ASSERT_EQUAL(n % 2 == 0, shatter_zone_frame_send_beacon(4, true, n));
    }
    /* the counter wraps at 256 (even), so the alternation survives it */
    TEST_ASSERT_TRUE(shatter_zone_frame_send_beacon(4, true, 254));
    TEST_ASSERT_TRUE(shatter_zone_frame_send_beacon(4, true, 0));
}

int main(void) {
    UNITY_BEGIN();
    RUN_TEST(test_beacon_payload_matches_golden);
    RUN_TEST(test_beacon_scan_rsp_has_ad_header_and_fits);
    RUN_TEST(test_scan_rsp_rejects_small_buffer_null_and_no_zone);
    RUN_TEST(test_parse_golden);
    RUN_TEST(test_parse_rejects_bad_input);
    RUN_TEST(test_beacon_choice_alternates_only_while_a_target_is_heard);
    return UNITY_END();
}
