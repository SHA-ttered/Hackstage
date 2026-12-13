#ifndef NODE_CONFIG_H
#define NODE_CONFIG_H

#include "shatter_record.h"
#include "shatter_zone.h"

/* Build-time identity. Set per environment in platformio.ini (-DNODE_KIND=2 -DNODE_ID=1 -DNODE_ZONE_ID=4 ...).
 * NODE_ID is the board id (A1, A2...); NODE_ZONE_ID is its zone from the catalog in shatter_zone.h
 * (the same ids as the Swift app's ZoneCatalog): 1 Pit A, 2 Pit B, 3 Floor, 4 Bar, 5 Exit; 0 = no zone. */
#ifndef NODE_KIND
#error "NODE_KIND must be defined: 2 = anchor, 3 = drone"
#endif
#ifndef NODE_ID
#error "NODE_ID must be defined (1..255, the board id: A1 = 1)"
#endif
#ifndef NODE_ZONE_ID
#define NODE_ZONE_ID 0
#endif
#if NODE_ZONE_ID > 5
#error "NODE_ZONE_ID must be 0 (no zone) or a catalog zone 1..5 (see shatter_zone.h)"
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

/* Optional 16x2 LCD (anchor env = A1: -DHAS_LCD=1). HD44780 in 4-bit mode:
 * VSS,RW,K -> GND; VDD,A -> 5V (VIN; A via 220 ohm if the module has no resistor); V0 -> pot wiper (contrast);
 * RS, E, D4..D7 -> the pins below; D0..D3 unconnected. */
#ifndef HAS_LCD
#define HAS_LCD 0
#endif
#ifndef PIN_LCD_RS
#define PIN_LCD_RS 18
#endif
#ifndef PIN_LCD_E
#define PIN_LCD_E 19
#endif
#ifndef PIN_LCD_D4
#define PIN_LCD_D4 21
#endif
#ifndef PIN_LCD_D5
#define PIN_LCD_D5 22
#endif
#ifndef PIN_LCD_D6
#define PIN_LCD_D6 23
#endif
#ifndef PIN_LCD_D7
#define PIN_LCD_D7 25
#endif

/* Timing. */
#define BLE_SCAN_ITVL_UNITS 160 /* 100 ms in 0.625 ms units */
#define BLE_SCAN_WINDOW_UNITS 128 /* 80 ms */
#define BLE_ADV_ITVL_MIN_UNITS 256 /* 160 ms */
#define BLE_ADV_ITVL_MAX_UNITS 320 /* 200 ms */
#define TICK_PERIOD_MS 10         /* button/LED/buzzer poll */
#define ADV_UPDATE_PERIOD_MS 200  /* record refresh */
#define LOG_PERIOD_MS 1000
#define LCD_PERIOD_MS 250         /* LCD refresh (only changed lines are written) */
#define RATE_PERIOD_MS 1000       /* packets-per-second window */

#endif
