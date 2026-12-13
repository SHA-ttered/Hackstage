#include "shatter_zone_frame.h"

#include <string.h>

#include "shatter_zone.h"

#define AD_HEADER_LEN 2
#define AD_TYPE_MANUFACTURER 0xFF
#define COMPANY_LOW (SHATTER_COMPANY_ID & 0xFF)
#define COMPANY_HIGH ((SHATTER_COMPANY_ID >> 8) & 0xFF)

enum { OFF_MAGIC = 2, OFF_VERSION = 3, OFF_KIND = 4, OFF_ANCHOR = 5, OFF_ZONE = 6, OFF_SEQ = 7, OFF_BODY = 8 };

void shatter_zone_frame_beacon_payload(uint8_t anchor_id, uint8_t zone_id, uint8_t seq,
                                       uint8_t out[SHATTER_ZONE_FRAME_MFR_LEN]) {
    if (out == NULL) {
        return;
    }
    memset(out, 0, SHATTER_ZONE_FRAME_MFR_LEN);
    out[0] = COMPANY_LOW;
    out[1] = COMPANY_HIGH;
    out[OFF_MAGIC] = SHATTER_ZONE_FRAME_MAGIC;
    out[OFF_VERSION] = SHATTER_PROTOCOL_VERSION;
    out[OFF_KIND] = SHATTER_ZONE_FRAME_KIND_BEACON;
    out[OFF_ANCHOR] = anchor_id;
    out[OFF_ZONE] = zone_id;
    out[OFF_SEQ] = seq;
    out[OFF_BODY] = SHATTER_KIND_ANCHOR;
}

size_t shatter_build_beacon_scan_rsp(uint8_t anchor_id, uint8_t zone_id, uint8_t seq, uint8_t *out, size_t cap) {
    const size_t total = AD_HEADER_LEN + SHATTER_ZONE_FRAME_MFR_LEN;
    if (out == NULL || cap < total || shatter_zone_name(zone_id) == NULL) {
        return 0;
    }
    out[0] = SHATTER_ZONE_FRAME_MFR_LEN + 1;
    out[1] = AD_TYPE_MANUFACTURER;
    shatter_zone_frame_beacon_payload(anchor_id, zone_id, seq, &out[AD_HEADER_LEN]);
    return total;
}

bool shatter_zone_frame_parse(const uint8_t *mfr, size_t len, shatter_zone_frame_t *out) {
    if (mfr == NULL || out == NULL || len != SHATTER_ZONE_FRAME_MFR_LEN) {
        return false;
    }
    if (mfr[0] != COMPANY_LOW || mfr[1] != COMPANY_HIGH || mfr[OFF_MAGIC] != SHATTER_ZONE_FRAME_MAGIC ||
        mfr[OFF_VERSION] != SHATTER_PROTOCOL_VERSION || shatter_zone_name(mfr[OFF_ZONE]) == NULL) {
        return false;
    }
    out->kind = mfr[OFF_KIND];
    out->anchor_id = mfr[OFF_ANCHOR];
    out->zone_id = mfr[OFF_ZONE];
    out->seq = mfr[OFF_SEQ];
    memcpy(out->body, &mfr[OFF_BODY], SHATTER_ZONE_FRAME_BODY_LEN);
    return true;
}

bool shatter_zone_frame_send_beacon(uint8_t zone_id, bool has_target, uint8_t refresh_count) {
    if (shatter_zone_name(zone_id) == NULL) {
        return false;
    }
    return !has_target || (refresh_count % 2u) == 0u;
}

void shatter_zone_frame_checkin_payload(uint8_t anchor_id, uint8_t zone_id, uint8_t seq, const shatter_checkin_t *rec,
                                        uint8_t out[SHATTER_ZONE_FRAME_MFR_LEN]) {
    if (out == NULL || rec == NULL) {
        return;
    }
    shatter_zone_frame_beacon_payload(anchor_id, zone_id, seq, out);
    out[OFF_KIND] = SHATTER_ZONE_FRAME_KIND_CHECKIN;
    shatter_checkin_encode(rec, &out[OFF_BODY]);
}

size_t shatter_build_checkin_scan_rsp(uint8_t anchor_id, uint8_t zone_id, uint8_t seq, const shatter_checkin_t *rec,
                                      uint8_t *out, size_t cap) {
    const size_t total = AD_HEADER_LEN + SHATTER_ZONE_FRAME_MFR_LEN;
    if (out == NULL || rec == NULL || cap < total || shatter_zone_name(zone_id) == NULL) {
        return 0;
    }
    out[0] = SHATTER_ZONE_FRAME_MFR_LEN + 1;
    out[1] = AD_TYPE_MANUFACTURER;
    shatter_zone_frame_checkin_payload(anchor_id, zone_id, seq, rec, &out[AD_HEADER_LEN]);
    return total;
}

shatter_slot_t shatter_zone_frame_next_slot(uint8_t zone_id, bool has_target, bool has_checkin, uint8_t slot_count) {
    if (shatter_zone_name(zone_id) == NULL) {
        return SHATTER_SLOT_RECORD;
    }
    if ((slot_count % 2u) == 0u) {
        return SHATTER_SLOT_BEACON;
    }
    if (has_checkin && has_target) {
        return ((slot_count / 2u) % 2u) == 0u ? SHATTER_SLOT_CHECKIN : SHATTER_SLOT_RECORD;
    }
    if (has_checkin) {
        return SHATTER_SLOT_CHECKIN;
    }
    return has_target ? SHATTER_SLOT_RECORD : SHATTER_SLOT_BEACON;
}
