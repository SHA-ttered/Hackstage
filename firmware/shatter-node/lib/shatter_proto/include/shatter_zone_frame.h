#ifndef SHATTER_ZONE_FRAME_H
#define SHATTER_ZONE_FRAME_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "shatter_checkin.h"
#include "shatter_record.h"

/* Mirrors ShatterDemo/Shared/ZoneFrame.swift. Manufacturer data (company ID included), 24 bytes:
 * [FF FF][5A][ver 01][kind][anchorID][zoneID][seq][16-byte body]. Golden bytes in
 * test/golden_vectors.md. Magic 0x5A is not the 0x53 of the ObservationRecord frame. */

#define SHATTER_ZONE_FRAME_MAGIC 0x5A /* 'Z' */
#define SHATTER_ZONE_FRAME_BODY_LEN 16
#define SHATTER_ZONE_FRAME_MFR_LEN 24 /* 2 + 1 + 1 + 1 + 1 + 1 + 1 + 16 */

#define SHATTER_ZONE_FRAME_KIND_BEACON 1
#define SHATTER_ZONE_FRAME_KIND_CHECKIN 2 /* body = one CheckInRecord */

typedef struct {
    uint8_t kind;
    uint8_t anchor_id;
    uint8_t zone_id;
    uint8_t seq;
    uint8_t body[SHATTER_ZONE_FRAME_BODY_LEN];
} shatter_zone_frame_t;

/* Beacon manufacturer data: body[0] = anchor kind (ESP32 = SHATTER_KIND_ANCHOR), rest 0. */
void shatter_zone_frame_beacon_payload(uint8_t anchor_id, uint8_t zone_id, uint8_t seq,
                                       uint8_t out[SHATTER_ZONE_FRAME_MFR_LEN]);

/* Scan response: one manufacturer AD (26 bytes). Returns 0 for NULL, a buffer that is too small, or a
 * zone that is not in the catalog (no zone = no Beacon). */
size_t shatter_build_beacon_scan_rsp(uint8_t anchor_id, uint8_t zone_id, uint8_t seq, uint8_t *out, size_t cap);

/* Which frame the next scan-response refresh carries: the Beacon, or the 0x53 ObservationRecord (the
 * tools read it only while an SOS is heard). No zone = never a Beacon (drone, anchor3); a zone without a
 * target = always the Beacon; with a target the two alternate, so the Beacon goes out at least every other
 * refresh. `refresh_count` is a uint8 counter (wraps at an even number). */
bool shatter_zone_frame_send_beacon(uint8_t zone_id, bool has_target, uint8_t refresh_count);

/* CheckIn frame (kind 2): body = the 16-byte record. `anchor_id`/`zone_id` are the sender board's. */
void shatter_zone_frame_checkin_payload(uint8_t anchor_id, uint8_t zone_id, uint8_t seq, const shatter_checkin_t *rec,
                                        uint8_t out[SHATTER_ZONE_FRAME_MFR_LEN]);
size_t shatter_build_checkin_scan_rsp(uint8_t anchor_id, uint8_t zone_id, uint8_t seq, const shatter_checkin_t *rec,
                                      uint8_t *out, size_t cap);

typedef enum { SHATTER_SLOT_BEACON, SHATTER_SLOT_RECORD, SHATTER_SLOT_CHECKIN } shatter_slot_t;

/* What the next 200 ms scan-response slot carries. Even slots are the Beacon (a zone board), so the Beacon
 * is at least every other slot. Odd slots go to CheckIn frames (when the table has something) and the 0x53
 * record (only while an SOS target is heard), alternating when both want them. No zone = never a Beacon or
 * CheckIn frame: always the record. */
shatter_slot_t shatter_zone_frame_next_slot(uint8_t zone_id, bool has_target, bool has_checkin, uint8_t slot_count);

/* Parses manufacturer data (company included). False for NULL, a wrong length, company, magic or
 * version, or a zone that is not in the catalog. */
bool shatter_zone_frame_parse(const uint8_t *mfr, size_t len, shatter_zone_frame_t *out);

#endif
