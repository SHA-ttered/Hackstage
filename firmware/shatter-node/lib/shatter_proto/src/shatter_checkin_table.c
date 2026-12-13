#include "shatter_checkin_table.h"

#include <string.h>

void shatter_checkin_table_init(shatter_checkin_table_t *t) {
    if (t != NULL) {
        memset(t, 0, sizeof *t);
    }
}

size_t shatter_checkin_table_count(const shatter_checkin_table_t *t) {
    size_t n = 0;
    for (size_t i = 0; t != NULL && i < SHATTER_CHECKIN_TABLE_CAPACITY; i++) {
        n += t->entries[i].used ? 1 : 0;
    }
    return n;
}

static void store(shatter_checkin_entry_t *e, const shatter_checkin_t *rec) {
    e->rec = *rec;
    e->used = true;
    e->pending_sends = SHATTER_CHECKIN_MIN_SENDS;
}

/* Index of a free slot, else of the entry with the oldest time. */
static size_t slot_for_new(const shatter_checkin_table_t *t) {
    size_t oldest = 0;
    for (size_t i = 0; i < SHATTER_CHECKIN_TABLE_CAPACITY; i++) {
        if (!t->entries[i].used) {
            return i;
        }
        if (shatter_checkin_is_newer(&t->entries[oldest].rec, &t->entries[i].rec)) {
            oldest = i;
        }
    }
    return oldest;
}

shatter_merge_result_t shatter_checkin_table_merge(shatter_checkin_table_t *t, const shatter_checkin_t *rec) {
    if (t == NULL || rec == NULL) {
        return SHATTER_MERGE_UNCHANGED;
    }
    for (size_t i = 0; i < SHATTER_CHECKIN_TABLE_CAPACITY; i++) {
        if (t->entries[i].used && shatter_checkin_same_name(&t->entries[i].rec, rec)) {
            if (!shatter_checkin_is_newer(rec, &t->entries[i].rec)) {
                return SHATTER_MERGE_UNCHANGED;
            }
            store(&t->entries[i], rec);
            return SHATTER_MERGE_REPLACED;
        }
    }
    size_t slot = slot_for_new(t);
    if (t->entries[slot].used && !shatter_checkin_is_newer(rec, &t->entries[slot].rec)) {
        return SHATTER_MERGE_UNCHANGED; /* full of newer entries */
    }
    store(&t->entries[slot], rec);
    return SHATTER_MERGE_ADDED;
}

bool shatter_checkin_table_next(shatter_checkin_table_t *t, shatter_checkin_t *out) {
    if (t == NULL || out == NULL) {
        return false;
    }
    for (int pass = 0; pass < 2; pass++) {
        for (size_t k = 0; k < SHATTER_CHECKIN_TABLE_CAPACITY; k++) {
            size_t i = (t->cursor + k) % SHATTER_CHECKIN_TABLE_CAPACITY;
            shatter_checkin_entry_t *e = &t->entries[i];
            if (!e->used || (pass == 0 && e->pending_sends == 0)) {
                continue;
            }
            if (e->pending_sends > 0) {
                e->pending_sends--;
            }
            t->cursor = (uint8_t)((i + 1) % SHATTER_CHECKIN_TABLE_CAPACITY);
            *out = e->rec;
            return true;
        }
    }
    return false;
}
