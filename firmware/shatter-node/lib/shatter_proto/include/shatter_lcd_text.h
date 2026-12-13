#ifndef SHATTER_LCD_TEXT_H
#define SHATTER_LCD_TEXT_H

#include <stdbool.h>
#include <stdint.h>

/* What a 16x2 character LCD on an anchor shows (pure text, testable natively):
 *   top:     the zone name ("Bar"), or "A3  no zone" when the board has none
 *   bottom:  "A1  listening..." with no SOS, "SOS  -63dBm 12/s" (signal and packets a second) during one
 * shatter_lcd_bar_cells maps RSSI to a 10-cell bar (-100 dBm empty .. -40 full) for other displays. */

#define SHATTER_LCD_COLS 16
#define SHATTER_LCD_BAR_CELLS 10
#define SHATTER_LCD_BAR_MIN_DBM (-100)
#define SHATTER_LCD_BAR_MAX_DBM (-40)
#define SHATTER_LCD_MAX_RATE 99u

unsigned shatter_lcd_bar_cells(int rssi);

/* Fills `top` and `bottom` with exactly SHATTER_LCD_COLS characters plus NUL. */
/* `zone_name` may be NULL (no zone). */
void shatter_lcd_text(uint8_t id, const char *zone_name, bool has_target, int8_t rssi, unsigned packets_per_s,
                      char top[SHATTER_LCD_COLS + 1], char bottom[SHATTER_LCD_COLS + 1]);

#endif
