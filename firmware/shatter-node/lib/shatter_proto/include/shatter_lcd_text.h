#ifndef SHATTER_LCD_TEXT_H
#define SHATTER_LCD_TEXT_H

#include <stdbool.h>
#include <stdint.h>

/* What a 16x2 character LCD on an anchor shows (pure text, testable natively):
 *   no SOS:  "A2  no SOS      " / "listening...    "
 *   SOS:     "A2 SOS  -63 dBm " / 10-cell signal bar (-100 dBm empty .. -40 full) + "  12/s" packets a second
 * Bar cells use 0xFF, the full block in the HD44780 character ROM. */

#define SHATTER_LCD_COLS 16
#define SHATTER_LCD_BAR_CELLS 10
#define SHATTER_LCD_BAR_MIN_DBM (-100)
#define SHATTER_LCD_BAR_MAX_DBM (-40)
#define SHATTER_LCD_MAX_RATE 99u

unsigned shatter_lcd_bar_cells(int rssi);

/* Fills `top` and `bottom` with exactly SHATTER_LCD_COLS characters plus NUL. */
void shatter_lcd_text(uint8_t id, bool has_target, int8_t rssi, unsigned packets_per_s,
                      char top[SHATTER_LCD_COLS + 1], char bottom[SHATTER_LCD_COLS + 1]);

#endif
