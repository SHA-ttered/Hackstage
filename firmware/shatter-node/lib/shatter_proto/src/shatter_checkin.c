#include "shatter_checkin.h"

#include <string.h>

#include "shatter_zone.h"

enum { OFF_ZONE = 4, OFF_SECONDS = 5, OFF_SOS = 9, OFF_HOPS = 13, OFF_ANCHOR = 14 };

static void put_u32(uint8_t *p, uint32_t v) {
    for (int i = 0; i < 4; i++) {
        p[i] = (uint8_t)(v >> (8 * i));
    }
}

static uint32_t get_u32(const uint8_t *p) {
    return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}

void shatter_checkin_encode(const shatter_checkin_t *rec, uint8_t out[SHATTER_CHECKIN_LEN]) {
    if (rec == NULL || out == NULL) {
        return;
    }
    memset(out, 0, SHATTER_CHECKIN_LEN);
    memcpy(out, rec->name, SHATTER_CHECKIN_NAME_LEN);
    out[OFF_ZONE] = rec->zone_id;
    put_u32(&out[OFF_SECONDS], rec->seconds);
    put_u32(&out[OFF_SOS], rec->sos_id);
    out[OFF_HOPS] = rec->hop_count;
    out[OFF_ANCHOR] = rec->anchor_id;
}

bool shatter_checkin_decode(const uint8_t *data, size_t len, shatter_checkin_t *out) {
    if (data == NULL || out == NULL || len != SHATTER_CHECKIN_LEN) {
        return false;
    }
    for (int i = 0; i < SHATTER_CHECKIN_NAME_LEN; i++) {
        if (data[i] < 'A' || data[i] > 'Z') {
            return false;
        }
    }
    if (shatter_zone_name(data[OFF_ZONE]) == NULL || data[OFF_HOPS] >= SHATTER_CHECKIN_MAX_HOPS) {
        return false;
    }
    memcpy(out->name, data, SHATTER_CHECKIN_NAME_LEN);
    out->zone_id = data[OFF_ZONE];
    out->seconds = get_u32(&data[OFF_SECONDS]);
    out->sos_id = get_u32(&data[OFF_SOS]);
    out->hop_count = data[OFF_HOPS];
    out->anchor_id = data[OFF_ANCHOR];
    return true;
}

bool shatter_checkin_same_name(const shatter_checkin_t *a, const shatter_checkin_t *b) {
    return memcmp(a->name, b->name, SHATTER_CHECKIN_NAME_LEN) == 0;
}

bool shatter_checkin_is_newer(const shatter_checkin_t *a, const shatter_checkin_t *b) {
    if (a->seconds != b->seconds) {
        return a->seconds > b->seconds;
    }
    if (a->zone_id != b->zone_id) {
        return a->zone_id > b->zone_id;
    }
    return a->sos_id > b->sos_id;
}

size_t shatter_checkin_parse_inbox(const uint8_t *data, size_t len, shatter_checkin_t *out, size_t max) {
    if (data == NULL || out == NULL || max == 0) {
        return 0;
    }
    if (len == SHATTER_CHECKIN_LEN) {
        return shatter_checkin_decode(data, len, &out[0]) ? 1 : 0;
    }
    if (len < 2 || data[0] != SHATTER_CHECKIN_INBOX_VERSION) {
        return 0;
    }
    size_t count = data[1];
    if (count == 0 || count > SHATTER_CHECKIN_BATCH_MAX || len != 2 + count * SHATTER_CHECKIN_LEN) {
        return 0;
    }
    size_t written = 0;
    for (size_t i = 0; i < count && written < max; i++) {
        if (shatter_checkin_decode(&data[2 + i * SHATTER_CHECKIN_LEN], SHATTER_CHECKIN_LEN, &out[written])) {
            written++;
        }
    }
    return written;
}
