#include "shatter_lcd_text.h"

#include <stdio.h>
#include <string.h>

#define FULL_BLOCK '\xff'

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

void shatter_lcd_text(uint8_t id, bool has_target, int8_t rssi, unsigned packets_per_s,
                      char top[SHATTER_LCD_COLS + 1], char bottom[SHATTER_LCD_COLS + 1]) {
    char buf[SHATTER_LCD_COLS * 2];
    if (!has_target) {
        snprintf(buf, sizeof buf, "A%u  no SOS", (unsigned)id);
        pad(top, buf);
        pad(bottom, "listening...");
        return;
    }
    snprintf(buf, sizeof buf, "A%u SOS  %d dBm", (unsigned)id, (int)rssi);
    pad(top, buf);
    unsigned cells = shatter_lcd_bar_cells(rssi);
    unsigned rate = packets_per_s > SHATTER_LCD_MAX_RATE ? SHATTER_LCD_MAX_RATE : packets_per_s;
    char bar[SHATTER_LCD_BAR_CELLS + 1];
    memset(bar, ' ', SHATTER_LCD_BAR_CELLS);
    memset(bar, FULL_BLOCK, cells);
    bar[SHATTER_LCD_BAR_CELLS] = '\0';
    snprintf(buf, sizeof buf, "%s  %2u/s", bar, rate);
    pad(bottom, buf);
}
