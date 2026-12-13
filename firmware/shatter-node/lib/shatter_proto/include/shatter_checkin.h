#ifndef SHATTER_CHECKIN_H
#define SHATTER_CHECKIN_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/* Mirrors ShatterDemo/Shared/CheckInRecord.swift. 16 bytes, little-endian:
 * [0-3] name A-Z · [4] zoneID (1..5) · [5-8] seconds since 2026-01-01Z · [9-12] sosID or 0 ·
 * [13] hopCount (< 8) · [14] anchorID · [15] 0. Golden bytes in test/golden_vectors.md. */

#define SHATTER_CHECKIN_LEN 16
#define SHATTER_CHECKIN_NAME_LEN 4
#define SHATTER_CHECKIN_MAX_HOPS 8       /* a record with hop_count >= 8 is dropped */
#define SHATTER_CHECKIN_INBOX_VERSION 1  /* batch: [ver][count][count x 16] */
#define SHATTER_CHECKIN_BATCH_MAX 8

typedef struct {
    char name[SHATTER_CHECKIN_NAME_LEN];
    uint8_t zone_id;
    uint32_t seconds;
    uint32_t sos_id;
    uint8_t hop_count;
    uint8_t anchor_id;
} shatter_checkin_t;

void shatter_checkin_encode(const shatter_checkin_t *rec, uint8_t out[SHATTER_CHECKIN_LEN]);

/* False for NULL, a name outside A-Z, a zone outside the catalog or hop_count >= 8. */
bool shatter_checkin_decode(const uint8_t *data, size_t len, shatter_checkin_t *out);

/* Newest wins: later seconds, then higher zone_id, then higher sos_id. */
bool shatter_checkin_is_newer(const shatter_checkin_t *a, const shatter_checkin_t *b);
bool shatter_checkin_same_name(const shatter_checkin_t *a, const shatter_checkin_t *b);

/* GATT inbox payload: one record (16 bytes) or a batch [ver 1][count 1..8][count x 16].
 * Returns the number of valid records written to `out` (cap `max`), 0 for a malformed payload. */
size_t shatter_checkin_parse_inbox(const uint8_t *data, size_t len, shatter_checkin_t *out, size_t max);

#endif
