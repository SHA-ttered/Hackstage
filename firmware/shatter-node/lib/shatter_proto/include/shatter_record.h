#ifndef SHATTER_RECORD_H
#define SHATTER_RECORD_H

#include <stddef.h>
#include <stdint.h>

/* Mirrors ShatterDemo/Shared/ObservationRecord.swift (the source of truth). All multi-byte
 * fields are little-endian on the wire. */

#define SHATTER_RECORD_LEN 16
#define SHATTER_MFR_PAYLOAD_LEN 21 /* [company 2][magic][version][seq][record 16] */
#define SHATTER_ADV_MAX_LEN 31     /* legacy advertising / scan response payload limit */

#define SHATTER_COMPANY_ID 0xFFFF
#define SHATTER_MFR_MAGIC 0x53 /* 'S' */
#define SHATTER_PROTOCOL_VERSION 1

#define SHATTER_KIND_STEWARD 1
#define SHATTER_KIND_ANCHOR 2
#define SHATTER_KIND_DRONE 3

#define SHATTER_FLAG_HEARD_VIA_OVERFLOW 0x01
#define SHATTER_FLAG_CALIBRATING 0x02
#define SHATTER_FLAG_POSITION_VALID 0x04

#define SHATTER_POSITION_UNKNOWN 0xFFFF
#define SHATTER_WAYPOINT_IN_TRANSIT 0xFE
#define SHATTER_WAYPOINT_NOT_APPLICABLE 0xFF

typedef struct {
    uint32_t sos_id; /* 0 = unbound */
    uint8_t kind;
    uint8_t id;
    int8_t rssi;
    uint8_t spread;
    uint8_t sample_count;
    uint8_t age_ds;
    uint16_t x_dm;
    uint16_t y_dm;
    uint8_t waypoint;
    uint8_t flags;
} shatter_record_t;

/* Writes the 16-byte little-endian record. NULL arguments are ignored. */
void shatter_record_encode(const shatter_record_t *record, uint8_t out[SHATTER_RECORD_LEN]);

/* Writes the 21-byte manufacturer data (company ID included). NULL arguments are ignored. */
void shatter_mfr_payload(uint8_t seq, const shatter_record_t *record, uint8_t out[SHATTER_MFR_PAYLOAD_LEN]);

/* Main advertisement: Flags (0x06) + complete 128-bit list [sosNodeService] + complete local
 * name "SHN-A<id>" / "SHN-D<id>". Returns the byte count (<= 31), or 0 for an unsupported
 * kind (only anchor and drone advertise), NULL output or a buffer that is too small. */
size_t shatter_build_main_adv(uint8_t kind, uint8_t id, uint8_t *out, size_t cap);

/* Scan response: one manufacturer-specific AD (0xFF) carrying the 21-byte payload (23 bytes
 * total). Returns 0 for NULL arguments or a buffer that is too small. */
size_t shatter_build_scan_rsp(uint8_t seq, const shatter_record_t *record, uint8_t *out, size_t cap);

#endif
