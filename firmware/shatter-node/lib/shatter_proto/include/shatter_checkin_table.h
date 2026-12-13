#ifndef SHATTER_CHECKIN_TABLE_H
#define SHATTER_CHECKIN_TABLE_H

#include "shatter_checkin.h"

/* Static store-and-forward table: newest record per name, oldest evicted when full. Not thread safe
 * (the node uses it from the NimBLE host task only). */

#define SHATTER_CHECKIN_TABLE_CAPACITY 32
#define SHATTER_CHECKIN_MIN_SENDS 3 /* a new or replaced record is broadcast at least this often */

typedef enum {
    SHATTER_MERGE_ADDED,
    SHATTER_MERGE_REPLACED,
    SHATTER_MERGE_UNCHANGED, /* same or older than what is stored (or dropped: table full of newer ones) */
} shatter_merge_result_t;

typedef struct {
    shatter_checkin_t rec;
    bool used;
    uint8_t pending_sends;
} shatter_checkin_entry_t;

typedef struct {
    shatter_checkin_entry_t entries[SHATTER_CHECKIN_TABLE_CAPACITY];
    uint8_t cursor;
} shatter_checkin_table_t;

void shatter_checkin_table_init(shatter_checkin_table_t *t);
shatter_merge_result_t shatter_checkin_table_merge(shatter_checkin_table_t *t, const shatter_checkin_t *rec);
size_t shatter_checkin_table_count(const shatter_checkin_table_t *t);
/* Next record to broadcast: entries with pending sends first, then every entry round-robin. False if empty. */
bool shatter_checkin_table_next(shatter_checkin_table_t *t, shatter_checkin_t *out);

#endif
