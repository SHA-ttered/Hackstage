#include <string.h>
#include <unity.h>

#include "shatter_adv.h"
#include "shatter_record.h"

void setUp(void) {}
void tearDown(void) {}

/* Golden vectors: keep identical to test/golden_vectors.md and ObservationRecordTests.swift. */
static const uint8_t GOLDEN_A[16] = {0x44, 0x33, 0x22, 0x11, 0x02, 0x03, 0xC2, 0x04,
                                     0x0C, 0x05, 0x23, 0x00, 0x14, 0x00, 0xFF, 0x04};
static const uint8_t GOLDEN_B[16] = {0x00, 0x00, 0x00, 0x00, 0x01, 0x07, 0xB5, 0x06,
                                     0x14, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01};
static const uint8_t GOLDEN_C[16] = {0xEF, 0xBE, 0xAD, 0xDE, 0x03, 0x01, 0xA6, 0x0A,
                                     0x05, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFE, 0x02};
static const uint8_t GOLDEN_ADV_A[21] = {0xFF, 0xFF, 0x53, 0x01, 0x2A, 0x44, 0x33, 0x22, 0x11, 0x02, 0x03,
                                         0xC2, 0x04, 0x0C, 0x05, 0x23, 0x00, 0x14, 0x00, 0xFF, 0x04};

static shatter_record_t record_a(void) {
    shatter_record_t r = {.sos_id = 0x11223344u, .kind = 2, .id = 3, .rssi = -62, .spread = 4,
                          .sample_count = 12, .age_ds = 5, .x_dm = 35, .y_dm = 20,
                          .waypoint = 0xFF, .flags = SHATTER_FLAG_POSITION_VALID};
    return r;
}

void test_golden_a_anchor_explicit_position(void) {
    uint8_t out[16];
    shatter_record_t r = record_a();
    shatter_record_encode(&r, out);
    TEST_ASSERT_EQUAL_UINT8_ARRAY(GOLDEN_A, out, 16);
}

void test_golden_b_steward_unbound(void) {
    shatter_record_t r = {.sos_id = 0, .kind = 1, .id = 7, .rssi = -75, .spread = 6, .sample_count = 20,
                          .age_ds = 0, .x_dm = 0xFFFF, .y_dm = 0xFFFF, .waypoint = 0xFF,
                          .flags = SHATTER_FLAG_HEARD_VIA_OVERFLOW};
    uint8_t out[16];
    shatter_record_encode(&r, out);
    TEST_ASSERT_EQUAL_UINT8_ARRAY(GOLDEN_B, out, 16);
}

void test_golden_c_drone_in_transit(void) {
    shatter_record_t r = {.sos_id = 0xDEADBEEFu, .kind = 3, .id = 1, .rssi = -90, .spread = 10,
                          .sample_count = 5, .age_ds = 255, .x_dm = 0xFFFF, .y_dm = 0xFFFF,
                          .waypoint = SHATTER_WAYPOINT_IN_TRANSIT, .flags = SHATTER_FLAG_CALIBRATING};
    uint8_t out[16];
    shatter_record_encode(&r, out);
    TEST_ASSERT_EQUAL_UINT8_ARRAY(GOLDEN_C, out, 16);
}

void test_negative_rssi_is_twos_complement(void) {
    shatter_record_t r = record_a();
    uint8_t out[16];
    r.rssi = -128;
    shatter_record_encode(&r, out);
    TEST_ASSERT_EQUAL_HEX8(0x80, out[6]);
    r.rssi = -1;
    shatter_record_encode(&r, out);
    TEST_ASSERT_EQUAL_HEX8(0xFF, out[6]);
    r.rssi = 127;
    shatter_record_encode(&r, out);
    TEST_ASSERT_EQUAL_HEX8(0x7F, out[6]);
}

void test_mfr_payload_matches_golden_advertisement(void) {
    uint8_t out[21];
    shatter_record_t r = record_a();
    shatter_mfr_payload(0x2A, &r, out);
    TEST_ASSERT_EQUAL_UINT8_ARRAY(GOLDEN_ADV_A, out, 21);
}

void test_mfr_payload_length_constants(void) {
    TEST_ASSERT_EQUAL(16, SHATTER_RECORD_LEN);
    TEST_ASSERT_EQUAL(21, SHATTER_MFR_PAYLOAD_LEN);
}

void test_main_adv_layout_anchor(void) {
    uint8_t out[31];
    size_t n = shatter_build_main_adv(SHATTER_KIND_ANCHOR, 3, out, sizeof out);
    static const uint8_t expect[] = {0x02, 0x01, 0x06, 0x11, 0x07,
                                     0x10, 0x4D, 0x2C, 0x0B, 0x8F, 0x3A, 0x61, 0x9E,
                                     0x2A, 0x4D, 0x7B, 0x5C, 0x03, 0x00, 0x5A, 0x6E,
                                     0x07, 0x09, 'S', 'H', 'N', '-', 'A', '3'};
    TEST_ASSERT_EQUAL(sizeof expect, n);
    TEST_ASSERT_EQUAL_UINT8_ARRAY(expect, out, n);
}

void test_main_adv_drone_name(void) {
    uint8_t out[31];
    size_t n = shatter_build_main_adv(SHATTER_KIND_DRONE, 12, out, sizeof out);
    TEST_ASSERT_GREATER_THAN(0, n);
    TEST_ASSERT_EQUAL_HEX8(0x09, out[22]);
    TEST_ASSERT_EQUAL_MEMORY("SHN-D12", &out[23], 7);
    TEST_ASSERT_EQUAL_UINT8(8, out[21]);
}

void test_main_adv_uuid_is_little_endian_and_discoverable_by_matcher(void) {
    uint8_t out[31];
    size_t n = shatter_build_main_adv(SHATTER_KIND_ANCHOR, 1, out, sizeof out);
    TEST_ASSERT_TRUE(shatter_adv_find_uuid128(out, n, SHATTER_UUID_SOS_NODE_LE));
    TEST_ASSERT_FALSE(shatter_adv_find_uuid128(out, n, SHATTER_UUID_SOS_ORIGIN_LE));
    TEST_ASSERT_EQUAL_HEX8(0x03, out[17]);
    TEST_ASSERT_EQUAL_HEX8(0x00, out[18]);
    TEST_ASSERT_EQUAL_HEX8(0x6E, out[20]);
}

void test_main_adv_max_id_fits_31_bytes(void) {
    uint8_t out[31];
    size_t n = shatter_build_main_adv(SHATTER_KIND_DRONE, 255, out, sizeof out);
    TEST_ASSERT_GREATER_THAN(0, n);
    TEST_ASSERT_LESS_OR_EQUAL(31, n);
    TEST_ASSERT_EQUAL_MEMORY("SHN-D255", &out[23], 8);
}

void test_main_adv_rejects_unknown_kind_and_small_buffer(void) {
    uint8_t out[31];
    TEST_ASSERT_EQUAL(0, shatter_build_main_adv(1, 1, out, sizeof out));
    TEST_ASSERT_EQUAL(0, shatter_build_main_adv(9, 1, out, sizeof out));
    TEST_ASSERT_EQUAL(0, shatter_build_main_adv(SHATTER_KIND_ANCHOR, 1, out, 28));
    TEST_ASSERT_EQUAL(0, shatter_build_main_adv(SHATTER_KIND_ANCHOR, 1, NULL, 31));
}

void test_scan_rsp_layout(void) {
    uint8_t out[31];
    shatter_record_t r = record_a();
    size_t n = shatter_build_scan_rsp(0x2A, &r, out, sizeof out);
    TEST_ASSERT_EQUAL(23, n);
    TEST_ASSERT_EQUAL_HEX8(22, out[0]);
    TEST_ASSERT_EQUAL_HEX8(0xFF, out[1]);
    TEST_ASSERT_EQUAL_UINT8_ARRAY(GOLDEN_ADV_A, &out[2], 21);
}

void test_scan_rsp_rejects_small_buffer_and_null(void) {
    uint8_t out[31];
    shatter_record_t r = record_a();
    TEST_ASSERT_EQUAL(0, shatter_build_scan_rsp(1, &r, out, 22));
    TEST_ASSERT_EQUAL(0, shatter_build_scan_rsp(1, NULL, out, sizeof out));
    TEST_ASSERT_EQUAL(0, shatter_build_scan_rsp(1, &r, NULL, sizeof out));
}

void test_encode_null_is_safe(void) {
    uint8_t out[16] = {0};
    shatter_record_t r = record_a();
    shatter_record_encode(NULL, out);
    shatter_record_encode(&r, NULL);
    shatter_mfr_payload(1, NULL, out);
    TEST_PASS();
}

int main(void) {
    UNITY_BEGIN();
    RUN_TEST(test_golden_a_anchor_explicit_position);
    RUN_TEST(test_golden_b_steward_unbound);
    RUN_TEST(test_golden_c_drone_in_transit);
    RUN_TEST(test_negative_rssi_is_twos_complement);
    RUN_TEST(test_mfr_payload_matches_golden_advertisement);
    RUN_TEST(test_mfr_payload_length_constants);
    RUN_TEST(test_main_adv_layout_anchor);
    RUN_TEST(test_main_adv_drone_name);
    RUN_TEST(test_main_adv_uuid_is_little_endian_and_discoverable_by_matcher);
    RUN_TEST(test_main_adv_max_id_fits_31_bytes);
    RUN_TEST(test_main_adv_rejects_unknown_kind_and_small_buffer);
    RUN_TEST(test_scan_rsp_layout);
    RUN_TEST(test_scan_rsp_rejects_small_buffer_and_null);
    RUN_TEST(test_encode_null_is_safe);
    return UNITY_END();
}
