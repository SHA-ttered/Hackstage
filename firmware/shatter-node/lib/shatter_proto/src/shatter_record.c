#include "shatter_record.h"

#include <stdio.h>
#include <string.h>

#include "shatter_adv.h"

#define AD_TYPE_FLAGS 0x01
#define AD_TYPE_COMPLETE_NAME 0x09
#define AD_TYPE_MANUFACTURER 0xFF
#define AD_FLAGS_LE_GENERAL_DISC_NO_BREDR 0x06
#define AD_HEADER_LEN 2 /* length byte + type byte */
#define AD_FLAGS_LEN (AD_HEADER_LEN + 1)
#define AD_UUID128_LEN (AD_HEADER_LEN + SHATTER_UUID128_LEN)
#define NAME_PREFIX_LEN 5 /* "SHN-A" / "SHN-D" */
#define NAME_MAX_LEN (NAME_PREFIX_LEN + 3)
#define BYTE_BITS 8

static void put_le16(uint8_t *out, uint16_t v) {
    out[0] = (uint8_t)(v & 0xFFu);
    out[1] = (uint8_t)(v >> BYTE_BITS);
}

static void put_le32(uint8_t *out, uint32_t v) {
    put_le16(out, (uint16_t)(v & 0xFFFFu));
    put_le16(out + 2, (uint16_t)(v >> (2 * BYTE_BITS)));
}

void shatter_record_encode(const shatter_record_t *r, uint8_t out[SHATTER_RECORD_LEN]) {
    if (r == NULL || out == NULL) {
        return;
    }
    put_le32(&out[0], r->sos_id);
    out[4] = r->kind;
    out[5] = r->id;
    out[6] = (uint8_t)r->rssi;
    out[7] = r->spread;
    out[8] = r->sample_count;
    out[9] = r->age_ds;
    put_le16(&out[10], r->x_dm);
    put_le16(&out[12], r->y_dm);
    out[14] = r->waypoint;
    out[15] = r->flags;
}

void shatter_mfr_payload(uint8_t seq, const shatter_record_t *r, uint8_t out[SHATTER_MFR_PAYLOAD_LEN]) {
    if (r == NULL || out == NULL) {
        return;
    }
    put_le16(&out[0], SHATTER_COMPANY_ID);
    out[2] = SHATTER_MFR_MAGIC;
    out[3] = SHATTER_PROTOCOL_VERSION;
    out[4] = seq;
    shatter_record_encode(r, &out[5]);
}

size_t shatter_build_main_adv(uint8_t kind, uint8_t id, uint8_t *out, size_t cap) {
    char letter = kind == SHATTER_KIND_ANCHOR ? 'A' : (kind == SHATTER_KIND_DRONE ? 'D' : '\0');
    if (out == NULL || letter == '\0') {
        return 0;
    }
    char name[NAME_MAX_LEN + 1];
    int name_len = snprintf(name, sizeof name, "SHN-%c%u", letter, (unsigned)id);
    size_t total = AD_FLAGS_LEN + AD_UUID128_LEN + AD_HEADER_LEN + (size_t)name_len;
    if (name_len <= 0 || total > SHATTER_ADV_MAX_LEN || total > cap) {
        return 0;
    }
    size_t pos = 0;
    out[pos++] = AD_FLAGS_LEN - 1;
    out[pos++] = AD_TYPE_FLAGS;
    out[pos++] = AD_FLAGS_LE_GENERAL_DISC_NO_BREDR;
    out[pos++] = AD_UUID128_LEN - 1;
    out[pos++] = SHATTER_AD_TYPE_UUID128_COMPLETE;
    memcpy(&out[pos], SHATTER_UUID_SOS_NODE_LE, SHATTER_UUID128_LEN);
    pos += SHATTER_UUID128_LEN;
    out[pos++] = (uint8_t)(1 + name_len);
    out[pos++] = AD_TYPE_COMPLETE_NAME;
    memcpy(&out[pos], name, (size_t)name_len);
    return pos + (size_t)name_len;
}

size_t shatter_build_scan_rsp(uint8_t seq, const shatter_record_t *record, uint8_t *out, size_t cap) {
    const size_t total = AD_HEADER_LEN + SHATTER_MFR_PAYLOAD_LEN;
    if (record == NULL || out == NULL || cap < total) {
        return 0;
    }
    out[0] = SHATTER_MFR_PAYLOAD_LEN + 1;
    out[1] = AD_TYPE_MANUFACTURER;
    shatter_mfr_payload(seq, record, &out[AD_HEADER_LEN]);
    return total;
}
