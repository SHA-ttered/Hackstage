#ifndef SHATTER_ADV_H
#define SHATTER_ADV_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define SHATTER_UUID128_LEN 16

/* AD type: incomplete / complete list of 128-bit service UUIDs. */
#define SHATTER_AD_TYPE_UUID128_INCOMPLETE 0x06
#define SHATTER_AD_TYPE_UUID128_COMPLETE 0x07

/* 6E5A0001-5C7B-4D2A-9E61-3A8F0B2C4D10 (sosOriginService) in on-air little-endian order. */
extern const uint8_t SHATTER_UUID_SOS_ORIGIN_LE[SHATTER_UUID128_LEN];
/* 6E5A0002-5C7B-4D2A-9E61-3A8F0B2C4D10 (sosRelayService), little-endian. */
extern const uint8_t SHATTER_UUID_SOS_RELAY_LE[SHATTER_UUID128_LEN];
/* 6E5A0003-5C7B-4D2A-9E61-3A8F0B2C4D10 (sosNodeService, advertised by anchor/drone nodes), little-endian. */
extern const uint8_t SHATTER_UUID_SOS_NODE_LE[SHATTER_UUID128_LEN];

/* Walks the AD structures in `adv` (len/type/data) and returns true when an AD type
 * 0x06 or 0x07 entry contains `uuid_le`. Malformed or truncated data yields false and
 * never reads outside [adv, adv + len). */
bool shatter_adv_find_uuid128(const uint8_t *adv, size_t len, const uint8_t uuid_le[SHATTER_UUID128_LEN]);

#endif
