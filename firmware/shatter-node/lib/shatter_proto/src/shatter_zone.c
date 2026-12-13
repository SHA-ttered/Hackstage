#include "shatter_zone.h"

#include <stddef.h>

static const char *const ZONE_NAMES[SHATTER_ZONE_COUNT] = {"Pit A", "Pit B", "Floor", "Bar", "Exit"};

const char *shatter_zone_name(uint8_t zone_id) {
    if (zone_id == SHATTER_ZONE_NONE || zone_id > SHATTER_ZONE_COUNT) {
        return NULL;
    }
    return ZONE_NAMES[zone_id - 1u];
}
