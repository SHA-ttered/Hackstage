#include "shatter_adv.h"

#include <string.h>

const uint8_t SHATTER_UUID_SOS_ORIGIN_LE[SHATTER_UUID128_LEN] = {
    0x10, 0x4D, 0x2C, 0x0B, 0x8F, 0x3A, 0x61, 0x9E, 0x2A, 0x4D, 0x7B, 0x5C, 0x01, 0x00, 0x5A, 0x6E};

const uint8_t SHATTER_UUID_SOS_RELAY_LE[SHATTER_UUID128_LEN] = {
    0x10, 0x4D, 0x2C, 0x0B, 0x8F, 0x3A, 0x61, 0x9E, 0x2A, 0x4D, 0x7B, 0x5C, 0x02, 0x00, 0x5A, 0x6E};

const uint8_t SHATTER_UUID_SOS_NODE_LE[SHATTER_UUID128_LEN] = {
    0x10, 0x4D, 0x2C, 0x0B, 0x8F, 0x3A, 0x61, 0x9E, 0x2A, 0x4D, 0x7B, 0x5C, 0x03, 0x00, 0x5A, 0x6E};

static bool is_uuid128_list_type(uint8_t type) {
    return type == SHATTER_AD_TYPE_UUID128_INCOMPLETE || type == SHATTER_AD_TYPE_UUID128_COMPLETE;
}

/* True when any whole 16-byte entry of `data` equals `uuid_le`. */
static bool list_contains(const uint8_t *data, size_t data_len, const uint8_t *uuid_le) {
    for (size_t off = 0; off + SHATTER_UUID128_LEN <= data_len; off += SHATTER_UUID128_LEN) {
        if (memcmp(&data[off], uuid_le, SHATTER_UUID128_LEN) == 0) {
            return true;
        }
    }
    return false;
}

bool shatter_adv_find_uuid128(const uint8_t *adv, size_t len, const uint8_t uuid_le[SHATTER_UUID128_LEN]) {
    if (adv == NULL || uuid_le == NULL) {
        return false;
    }
    size_t pos = 0;
    while (pos < len) {
        size_t ad_len = adv[pos];
        if (ad_len == 0 || ad_len > len - pos - 1) {
            return false; /* terminator or length past the end of the buffer */
        }
        if (is_uuid128_list_type(adv[pos + 1]) && list_contains(&adv[pos + 2], ad_len - 1, uuid_le)) {
            return true;
        }
        pos += ad_len + 1;
    }
    return false;
}

bool shatter_adv_find_mfr(const uint8_t *adv, size_t len, const uint8_t **mfr, size_t *mfr_len) {
    if (adv == NULL || mfr == NULL || mfr_len == NULL) {
        return false;
    }
    size_t pos = 0;
    while (pos < len) {
        size_t ad_len = adv[pos];
        if (ad_len == 0 || ad_len > len - pos - 1) {
            return false;
        }
        if (adv[pos + 1] == 0xFF) {
            *mfr = &adv[pos + 2];
            *mfr_len = ad_len - 1;
            return true;
        }
        pos += ad_len + 1;
    }
    return false;
}
