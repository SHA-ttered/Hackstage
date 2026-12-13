#include "shatter_lcd_text.h"

#include <stdio.h>
#include <string.h>

unsigned shatter_lcd_bar_cells(int rssi) {
    if (rssi <= SHATTER_LCD_BAR_MIN_DBM) {
        return 0;
    }
    if (rssi >= SHATTER_LCD_BAR_MAX_DBM) {
        return SHATTER_LCD_BAR_CELLS;
    }
    return (unsigned)((rssi - SHATTER_LCD_BAR_MIN_DBM) * SHATTER_LCD_BAR_CELLS /
                      (SHATTER_LCD_BAR_MAX_DBM - SHATTER_LCD_BAR_MIN_DBM));
}

/* Copies `text` into a SHATTER_LCD_COLS line, padding with spaces (truncating if longer). */
static void pad(char line[SHATTER_LCD_COLS + 1], const char *text) {
    size_t len = strlen(text);
    if (len > SHATTER_LCD_COLS) {
        len = SHATTER_LCD_COLS;
    }
    memset(line, ' ', SHATTER_LCD_COLS);
    memcpy(line, text, len);
    line[SHATTER_LCD_COLS] = '\0';
}

void shatter_lcd_text(uint8_t id, const char *zone_name, bool has_target, int8_t rssi, unsigned packets_per_s,
                      char top[SHATTER_LCD_COLS + 1], char bottom[SHATTER_LCD_COLS + 1]) {
    char buf[SHATTER_LCD_COLS * 2];
    if (zone_name != NULL) {
        pad(top, zone_name);
    } else {
        snprintf(buf, sizeof buf, "A%u  no zone", (unsigned)id);
        pad(top, buf);
    }
    if (!has_target) {
        snprintf(buf, sizeof buf, "A%u  listening...", (unsigned)id);
        pad(bottom, buf);
        return;
    }
    unsigned rate = packets_per_s > SHATTER_LCD_MAX_RATE ? SHATTER_LCD_MAX_RATE : packets_per_s;
    snprintf(buf, sizeof buf, "SOS %4ddBm %2u/s", (int)rssi, rate);
    pad(bottom, buf);
}
