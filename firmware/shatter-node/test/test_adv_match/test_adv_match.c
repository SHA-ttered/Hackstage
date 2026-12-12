#include <string.h>
#include <unity.h>

#include "shatter_adv.h"

void setUp(void) {}
void tearDown(void) {}

static const uint8_t FLAGS[] = {0x02, 0x01, 0x06};

/* Builds [prefix][0x11 type uuid] in `out`, returns total length. */
static size_t build_uuid_ad(uint8_t *out, uint8_t type, const uint8_t *uuid) {
    out[0] = 0x11;
    out[1] = type;
    memcpy(&out[2], uuid, SHATTER_UUID128_LEN);
    return 2 + SHATTER_UUID128_LEN;
}

void test_matches_complete_list_after_flags(void) {
    uint8_t adv[3 + 18];
    memcpy(adv, FLAGS, sizeof FLAGS);
    build_uuid_ad(adv + 3, 0x07, SHATTER_UUID_SOS_ORIGIN_LE);
    TEST_ASSERT_TRUE(shatter_adv_find_uuid128(adv, sizeof adv, SHATTER_UUID_SOS_ORIGIN_LE));
}

void test_matches_real_looking_advert_bytes(void) {
    static const uint8_t adv[] = {
        0x02, 0x01, 0x06, 0x11, 0x07,
        0x10, 0x4D, 0x2C, 0x0B, 0x8F, 0x3A, 0x61, 0x9E,
        0x2A, 0x4D, 0x7B, 0x5C, 0x01, 0x00, 0x5A, 0x6E,
    };
    TEST_ASSERT_TRUE(shatter_adv_find_uuid128(adv, sizeof adv, SHATTER_UUID_SOS_ORIGIN_LE));
}

void test_matches_incomplete_list_0x06(void) {
    uint8_t adv[18];
    build_uuid_ad(adv, 0x06, SHATTER_UUID_SOS_ORIGIN_LE);
    TEST_ASSERT_TRUE(shatter_adv_find_uuid128(adv, sizeof adv, SHATTER_UUID_SOS_ORIGIN_LE));
}

void test_matches_when_uuid_is_second_in_list(void) {
    uint8_t adv[2 + 32];
    adv[0] = 0x21; /* 1 type byte + 32 data bytes */
    adv[1] = 0x07;
    memcpy(&adv[2], SHATTER_UUID_SOS_RELAY_LE, 16);
    memcpy(&adv[18], SHATTER_UUID_SOS_ORIGIN_LE, 16);
    TEST_ASSERT_TRUE(shatter_adv_find_uuid128(adv, 2 + 32, SHATTER_UUID_SOS_ORIGIN_LE));
}

void test_no_match_for_relay_uuid(void) {
    uint8_t adv[18];
    build_uuid_ad(adv, 0x07, SHATTER_UUID_SOS_RELAY_LE);
    TEST_ASSERT_FALSE(shatter_adv_find_uuid128(adv, sizeof adv, SHATTER_UUID_SOS_ORIGIN_LE));
}

void test_no_match_when_uuid_in_non_uuid128_ad_type(void) {
    uint8_t adv[18];
    build_uuid_ad(adv, 0xFF, SHATTER_UUID_SOS_ORIGIN_LE); /* manufacturer data */
    TEST_ASSERT_FALSE(shatter_adv_find_uuid128(adv, sizeof adv, SHATTER_UUID_SOS_ORIGIN_LE));
    build_uuid_ad(adv, 0x03, SHATTER_UUID_SOS_ORIGIN_LE); /* 16-bit list type */
    TEST_ASSERT_FALSE(shatter_adv_find_uuid128(adv, sizeof adv, SHATTER_UUID_SOS_ORIGIN_LE));
}

void test_empty_buffer_and_null(void) {
    uint8_t dummy = 0;
    TEST_ASSERT_FALSE(shatter_adv_find_uuid128(&dummy, 0, SHATTER_UUID_SOS_ORIGIN_LE));
    TEST_ASSERT_FALSE(shatter_adv_find_uuid128(NULL, 0, SHATTER_UUID_SOS_ORIGIN_LE));
    TEST_ASSERT_FALSE(shatter_adv_find_uuid128(&dummy, 1, NULL));
}

void test_zero_length_ad_terminates_without_match(void) {
    /* A zero length byte ends the significant part per the BLE spec. */
    uint8_t adv[3 + 1 + 18];
    memcpy(adv, FLAGS, 3);
    adv[3] = 0x00;
    build_uuid_ad(adv + 4, 0x07, SHATTER_UUID_SOS_ORIGIN_LE);
    TEST_ASSERT_FALSE(shatter_adv_find_uuid128(adv, sizeof adv, SHATTER_UUID_SOS_ORIGIN_LE));
}

void test_length_overflowing_buffer_is_rejected(void) {
    uint8_t adv[18];
    build_uuid_ad(adv, 0x07, SHATTER_UUID_SOS_ORIGIN_LE);
    adv[0] = 0xFF; /* claims far more than is present */
    TEST_ASSERT_FALSE(shatter_adv_find_uuid128(adv, sizeof adv, SHATTER_UUID_SOS_ORIGIN_LE));
}

void test_truncated_uuid_is_rejected(void) {
    uint8_t adv[18];
    build_uuid_ad(adv, 0x07, SHATTER_UUID_SOS_ORIGIN_LE);
    /* Buffer ends 1 byte short of the declared length. */
    TEST_ASSERT_FALSE(shatter_adv_find_uuid128(adv, sizeof adv - 1, SHATTER_UUID_SOS_ORIGIN_LE));
}

void test_single_trailing_length_byte(void) {
    static const uint8_t adv[] = {0x02, 0x01, 0x06, 0x11};
    TEST_ASSERT_FALSE(shatter_adv_find_uuid128(adv, sizeof adv, SHATTER_UUID_SOS_ORIGIN_LE));
}

void test_uuid_list_with_partial_trailing_entry(void) {
    /* 20 data bytes: one full UUID (relay) + 4 stray bytes; origin must not match. */
    uint8_t adv[2 + 20];
    adv[0] = 0x15;
    adv[1] = 0x07;
    memcpy(&adv[2], SHATTER_UUID_SOS_RELAY_LE, 16);
    memcpy(&adv[18], SHATTER_UUID_SOS_ORIGIN_LE, 4);
    TEST_ASSERT_FALSE(shatter_adv_find_uuid128(adv, sizeof adv, SHATTER_UUID_SOS_ORIGIN_LE));
}

int main(void) {
    UNITY_BEGIN();
    RUN_TEST(test_matches_complete_list_after_flags);
    RUN_TEST(test_matches_real_looking_advert_bytes);
    RUN_TEST(test_matches_incomplete_list_0x06);
    RUN_TEST(test_matches_when_uuid_is_second_in_list);
    RUN_TEST(test_no_match_for_relay_uuid);
    RUN_TEST(test_no_match_when_uuid_in_non_uuid128_ad_type);
    RUN_TEST(test_empty_buffer_and_null);
    RUN_TEST(test_zero_length_ad_terminates_without_match);
    RUN_TEST(test_length_overflowing_buffer_is_rejected);
    RUN_TEST(test_truncated_uuid_is_rejected);
    RUN_TEST(test_single_trailing_length_byte);
    RUN_TEST(test_uuid_list_with_partial_trailing_entry);
    return UNITY_END();
}
