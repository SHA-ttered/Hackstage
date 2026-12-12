#include "shatter_rssi_track.h"

#include <string.h>

#define EMA_ALPHA 0.3f
#define MIN_SAMPLES_FOR_IQR 4
#define QUARTILE_NUM 3
#define QUARTILE_DEN 4
#define MS_PER_DECISECOND 100u
#define U8_MAX 255u

static void expire_stale(shatter_rssi_track_t *t, uint32_t now_ms) {
    for (int i = 0; i < SHATTER_TRACK_SLOTS; i++) {
        if (t->slots[i].used && (uint32_t)(now_ms - t->slots[i].last_ms) >= SHATTER_TRACK_STALE_MS) {
            t->slots[i].used = false;
        }
    }
}

void shatter_rssi_track_reset(shatter_rssi_track_t *t) {
    if (t != NULL) {
        memset(t, 0, sizeof *t);
    }
}

void shatter_rssi_track_init(shatter_rssi_track_t *t) { shatter_rssi_track_reset(t); }

/* Existing slot for `addr`, else a free one, else the least recently heard. */
static shatter_rssi_slot_t *claim_slot(shatter_rssi_track_t *t, const uint8_t *addr, bool *is_new) {
    shatter_rssi_slot_t *free_slot = NULL;
    shatter_rssi_slot_t *oldest = &t->slots[0];
    for (int i = 0; i < SHATTER_TRACK_SLOTS; i++) {
        shatter_rssi_slot_t *s = &t->slots[i];
        if (s->used && memcmp(s->addr, addr, SHATTER_BLE_ADDR_LEN) == 0) {
            *is_new = false;
            return s;
        }
        if (!s->used && free_slot == NULL) {
            free_slot = s;
        }
        if (s->order < oldest->order) {
            oldest = s;
        }
    }
    *is_new = true;
    return free_slot != NULL ? free_slot : oldest;
}

static void sorted_copy(const shatter_rssi_slot_t *s, int8_t *sorted) {
    for (uint8_t i = 0; i < s->ring_len; i++) {
        int8_t v = s->ring[i];
        uint8_t j = i;
        while (j > 0 && sorted[j - 1] > v) {
            sorted[j] = sorted[j - 1];
            j--;
        }
        sorted[j] = v;
    }
}

static float median_of_sorted(const int8_t *sorted, uint8_t n) {
    if (n % 2 == 1) {
        return (float)sorted[n / 2];
    }
    return ((float)sorted[n / 2 - 1] + (float)sorted[n / 2]) / 2.0f;
}

static uint8_t spread_of_sorted(const int8_t *sorted, uint8_t n) {
    int lo = 0;
    int hi = n - 1;
    if (n >= MIN_SAMPLES_FOR_IQR) {
        lo = (n - 1) / QUARTILE_DEN;
        hi = (QUARTILE_NUM * (n - 1) + QUARTILE_DEN - 1) / QUARTILE_DEN;
    }
    int spread = sorted[hi] - sorted[lo];
    return (uint8_t)(spread > (int)U8_MAX ? U8_MAX : spread);
}

void shatter_rssi_track_add(shatter_rssi_track_t *t, const uint8_t addr[SHATTER_BLE_ADDR_LEN], int8_t rssi,
                            uint32_t now_ms) {
    if (t == NULL || addr == NULL) {
        return;
    }
    expire_stale(t, now_ms);
    bool is_new = false;
    shatter_rssi_slot_t *s = claim_slot(t, addr, &is_new);
    if (is_new) {
        memset(s, 0, sizeof *s);
        s->used = true;
        memcpy(s->addr, addr, SHATTER_BLE_ADDR_LEN);
    }
    s->ring[s->ring_next] = rssi;
    s->ring_next = (uint8_t)((s->ring_next + 1) % SHATTER_RSSI_WINDOW);
    if (s->ring_len < SHATTER_RSSI_WINDOW) {
        s->ring_len++;
    }
    int8_t sorted[SHATTER_RSSI_WINDOW];
    sorted_copy(s, sorted);
    float median = median_of_sorted(sorted, s->ring_len);
    s->ema = s->has_ema ? EMA_ALPHA * median + (1.0f - EMA_ALPHA) * s->ema : median;
    s->has_ema = true;
    if (s->sample_count < U8_MAX) {
        s->sample_count++;
    }
    s->last_ms = now_ms;
    s->order = ++t->next_order;
}

static int8_t round_to_int8(float v) {
    int r = (int)(v < 0.0f ? v - 0.5f : v + 0.5f);
    return (int8_t)(r < -128 ? -128 : (r > 127 ? 127 : r));
}

bool shatter_rssi_track_snapshot(shatter_rssi_track_t *t, uint32_t now_ms, shatter_rssi_snapshot_t *out) {
    if (t == NULL || out == NULL) {
        return false;
    }
    expire_stale(t, now_ms);
    const shatter_rssi_slot_t *best = NULL;
    for (int i = 0; i < SHATTER_TRACK_SLOTS; i++) {
        if (t->slots[i].used && (best == NULL || t->slots[i].order > best->order)) {
            best = &t->slots[i];
        }
    }
    if (best == NULL) {
        return false;
    }
    int8_t sorted[SHATTER_RSSI_WINDOW];
    sorted_copy(best, sorted);
    uint32_t age_ds = (uint32_t)(now_ms - best->last_ms) / MS_PER_DECISECOND;
    out->rssi = round_to_int8(best->ema);
    out->spread = spread_of_sorted(sorted, best->ring_len);
    out->sample_count = best->sample_count;
    out->age_ds = (uint8_t)(age_ds > U8_MAX ? U8_MAX : age_ds);
    return true;
}
