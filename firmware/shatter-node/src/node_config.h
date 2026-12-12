#ifndef NODE_CONFIG_H
#define NODE_CONFIG_H

#include "shatter_record.h"

/* Build-time identity. Set per environment in platformio.ini (-DNODE_KIND=2 -DNODE_ID=1 ...).
 * NODE_ID and DRONE_WAYPOINT_COUNT MUST match VenueConfig.demoRoom in the Swift app. */
#ifndef NODE_KIND
#error "NODE_KIND must be defined: 2 = anchor, 3 = drone"
#endif
#ifndef NODE_ID
#error "NODE_ID must be defined (1..255, matches VenueConfig anchor id)"
#endif
#ifndef DRONE_WAYPOINT_COUNT
#define DRONE_WAYPOINT_COUNT 0
#endif

#if NODE_KIND != SHATTER_KIND_ANCHOR && NODE_KIND != SHATTER_KIND_DRONE
#error "NODE_KIND must be 2 (anchor) or 3 (drone)"
#endif
#if NODE_ID < 1 || NODE_ID > 255
#error "NODE_ID must be in 1..255"
#endif
#if NODE_KIND == SHATTER_KIND_DRONE && (DRONE_WAYPOINT_COUNT < 1 || DRONE_WAYPOINT_COUNT > 250)
#error "Drone builds need DRONE_WAYPOINT_COUNT in 1..250 (waypoints 0xFE/0xFF are reserved)"
#endif

/* Pins for the Plusivo ESP32 devkit (ESP32-WROOM-32). Override with -D if wired differently.
 * Avoid strapping pins 0/2/12/15 for the button. GPIO 2 is only mirrored (onboard LED output). */
#ifndef PIN_BUTTON
#define PIN_BUTTON 4 /* button between GPIO and GND, internal pull-up */
#endif
#ifndef PIN_LED_EXT
#define PIN_LED_EXT 16 /* external LED anode via 220-330 ohm, cathode to GND */
#endif
#ifndef PIN_LED_ONBOARD
#define PIN_LED_ONBOARD 2
#endif
#ifndef PIN_BUZZER
#define PIN_BUZZER 17 /* active buzzer (or passive with -DBUZZER_PASSIVE=1) */
#endif
#ifndef BUZZER_PASSIVE
#define BUZZER_PASSIVE 0
#endif
#define BUZZER_PASSIVE_FREQ_HZ 2700

/* Timing. */
#define BLE_SCAN_ITVL_UNITS 160 /* 100 ms in 0.625 ms units */
#define BLE_SCAN_WINDOW_UNITS 128 /* 80 ms */
#define BLE_ADV_ITVL_MIN_UNITS 256 /* 160 ms */
#define BLE_ADV_ITVL_MAX_UNITS 320 /* 200 ms */
#define TICK_PERIOD_MS 10         /* button/LED/buzzer poll */
#define ADV_UPDATE_PERIOD_MS 200  /* record refresh */
#define LOG_PERIOD_MS 1000

#endif
