#include <string.h>
#include <unity.h>

#include "shatter_checkin.h"
#include "shatter_zone_frame.h"

void setUp(void) {}
void tearDown(void) {}

/* Golden vectors: keep identical to test/golden_vectors.md and CheckInRecordTests.swift.
 * ANNA, zone 4, 3600 s, sos 0xC0FFEE, hop 2, anchor 1. */
static const uint8_t GOLDEN_RECORD[16] = {0x41, 0x4E, 0x4E, 0x41, 0x04, 0x10, 0x0E, 0x00,
                                          0x00, 0xEE, 0xFF, 0xC0, 0x00, 0x02, 0x01, 0x00};
/* Frame from board 1, zone 4, seq 0x2A. */
static const uint8_t GOLDEN_FRAME[24] = {0xFF, 0xFF, 0x5A, 0x01, 0x02, 0x01, 0x04, 0x2A, 0x41, 0x4E, 0x4E, 0x41,
                                         0x04, 0x10, 0x0E, 0x00, 0x00, 0xEE, 0xFF, 0xC0, 0x00, 0x02, 0x01, 0x00};

void test_record_and_frame_match_golden(void) {
    shatter_checkin_t rec = {.name = {'A', 'N', 'N', 'A'}, .zone_id = 4, .seconds = 3600, .sos_id = 0xC0FFEE,
                             .hop_count = 2, .anchor_id = 1};
    uint8_t out[24];
    shatter_checkin_encode(&rec, out);
    TEST_ASSERT_EQUAL_UINT8_ARRAY(GOLDEN_RECORD, out, 16);
    shatter_zone_frame_checkin_payload(1, 4, 0x2A, &rec, out);
    TEST_ASSERT_EQUAL_UINT8_ARRAY(GOLDEN_FRAME, out, 24);

    shatter_zone_frame_t f;
    shatter_checkin_t back;
    TEST_ASSERT_TRUE(shatter_zone_frame_parse(GOLDEN_FRAME, 24, &f));
    TEST_ASSERT_EQUAL_UINT8(SHATTER_ZONE_FRAME_KIND_CHECKIN, f.kind);
    TEST_ASSERT_TRUE(shatter_checkin_decode(f.body, 16, &back));
    TEST_ASSERT_EQUAL_UINT8_ARRAY(rec.name, back.name, 4);
    TEST_ASSERT_EQUAL_UINT32(rec.sos_id, back.sos_id);
    TEST_ASSERT_EQUAL_UINT32(rec.seconds, back.seconds);
}

int main(void) {
    UNITY_BEGIN();
    RUN_TEST(test_record_and_frame_match_golden);
    return UNITY_END();
}
