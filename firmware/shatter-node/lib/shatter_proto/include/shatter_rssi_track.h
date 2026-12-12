#ifndef SHATTER_RSSI_TRACK_H
#define SHATTER_RSSI_TRACK_H

#include <stdbool.h>
#include <stdint.h>

/* Per-target RSSI smoothing. Pure: every call takes the current millisecond timestamp.
 *
 * Per address: ring of the last SHATTER_RSSI_WINDOW samples -> median (mean of the two middle
 * values when the count is even) -> EMA (alpha 0.3, first median seeds it), the same EMA as
 * Swift's RSSIFilter, applied to the medians so a single -97 dBm outlier never reaches it.
 *
 * Spread: inter-quartile range of the ring (sorted s[0..n-1], s[ceil(3(n-1)/4)] - s[(n-1)/4]);
 * with fewer than 4 samples, max - min.
 *
 * iPhones rotate their address, so up to SHATTER_TRACK_SLOTS addresses are tracked and the most
 * recently heard one is the target. A slot unheard for SHATTER_TRACK_STALE_MS is dropped. */

#define SHATTER_RSSI_WINDOW 9
#define SHATTER_TRACK_SLOTS 4
#define SHATTER_TRACK_STALE_MS 5000u /* foreground iPhone is heard ~12x/s; 5 s silent = SOS gone */
#define SHATTER_BLE_ADDR_LEN 6

typedef struct {
    bool used;
    uint8_t addr[SHATTER_BLE_ADDR_LEN];
    int8_t ring[SHATTER_RSSI_WINDOW];
    uint8_t ring_len;
    uint8_t ring_next;
    bool has_ema;
    float ema;
    uint8_t sample_count; /* saturates at 255 */
    uint32_t last_ms;
    uint32_t order; /* recency rank, larger = more recent */
} shatter_rssi_slot_t;

typedef struct {
    shatter_rssi_slot_t slots[SHATTER_TRACK_SLOTS];
    uint32_t next_order;
} shatter_rssi_track_t;

typedef struct {
    int8_t rssi;
    uint8_t spread;
    uint8_t sample_count;
    uint8_t age_ds;
} shatter_rssi_snapshot_t;

void shatter_rssi_track_init(shatter_rssi_track_t *t);
/* Forgets every target (waypoint change). */
void shatter_rssi_track_reset(shatter_rssi_track_t *t);
void shatter_rssi_track_add(shatter_rssi_track_t *t, const uint8_t addr[SHATTER_BLE_ADDR_LEN], int8_t rssi,
                            uint32_t now_ms);
/* Drops stale slots, then fills `out` from the most recently heard one. False when none. */
bool shatter_rssi_track_snapshot(shatter_rssi_track_t *t, uint32_t now_ms, shatter_rssi_snapshot_t *out);

#endif
