#ifndef SHATTER_ZONE_H
#define SHATTER_ZONE_H

#include <stdint.h>

/* The fixed zone catalog, the same as VenueMap.zones / ZoneCatalog.standard in the Swift app
 * (Shared/Models.swift): change both sides together. Names are at most 16 characters (the LCD). */

#define SHATTER_ZONE_NONE 0u /* "no zone": drones, and the app's ZoneCatalog.unknownZoneID */
#define SHATTER_ZONE_COUNT 5u

/* The zone's name, or NULL for SHATTER_ZONE_NONE and ids outside the catalog. */
const char *shatter_zone_name(uint8_t zone_id);

#endif
