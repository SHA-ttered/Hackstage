#ifndef NODE_LCD_H
#define NODE_LCD_H

/* Optional 16x2 HD44780 character LCD (parallel, 4-bit, RW tied to GND), built with -DHAS_LCD=1.
 * Without HAS_LCD both functions do nothing. Wiring: see node_config.h (PIN_LCD_*). */
void node_lcd_init(void);

/* Writes two 16-character lines (from shatter_lcd_text). Skips the bus when nothing changed. */
void node_lcd_show(const char *top, const char *bottom);

#endif
