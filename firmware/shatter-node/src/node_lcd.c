#include "node_lcd.h"

#if HAS_LCD && !SHATTER_MODE_SNIFFER

#include <string.h>

#include "driver/gpio.h"
#include "esp_log.h"
#include "esp_rom_sys.h"

#include "node_config.h"
#include "shatter_lcd_text.h"

/* HD44780 timings (datasheet, with margin) and commands. */
#define LCD_POWER_UP_US 50000
#define LCD_SLOW_CMD_US 4500
#define LCD_CMD_US 100
#define LCD_ENABLE_PULSE_US 1
#define LCD_CLEAR_US 2000
#define LCD_FUNCTION_8BIT 0x3
#define LCD_FUNCTION_4BIT 0x2
#define LCD_FUNCTION_4BIT_2LINE 0x28
#define LCD_DISPLAY_ON 0x0C
#define LCD_CLEAR 0x01
#define LCD_ENTRY_LEFT 0x06
#define LCD_LINE1 0x80
#define LCD_LINE2 0xC0

static const char *TAG = "node-lcd";
static const int DATA_PINS[4] = {PIN_LCD_D4, PIN_LCD_D5, PIN_LCD_D6, PIN_LCD_D7};
static char s_shown[2][SHATTER_LCD_COLS + 1];

static void write_nibble(uint8_t nibble) {
    for (int bit = 0; bit < 4; bit++) {
        gpio_set_level(DATA_PINS[bit], (nibble >> bit) & 1);
    }
    gpio_set_level(PIN_LCD_E, 1);
    esp_rom_delay_us(LCD_ENABLE_PULSE_US);
    gpio_set_level(PIN_LCD_E, 0);
    esp_rom_delay_us(LCD_CMD_US);
}

static void write_byte(uint8_t value, bool is_data) {
    gpio_set_level(PIN_LCD_RS, is_data ? 1 : 0);
    write_nibble(value >> 4);
    write_nibble(value & 0x0F);
}

static void write_line(uint8_t address, const char *text) {
    write_byte(address, false);
    for (int i = 0; i < SHATTER_LCD_COLS && text[i] != '\0'; i++) {
        write_byte((uint8_t)text[i], true);
    }
}

void node_lcd_init(void) {
    const int pins[] = {PIN_LCD_RS, PIN_LCD_E, PIN_LCD_D4, PIN_LCD_D5, PIN_LCD_D6, PIN_LCD_D7};
    for (size_t i = 0; i < sizeof pins / sizeof pins[0]; i++) {
        gpio_config_t cfg = {.pin_bit_mask = 1ULL << pins[i], .mode = GPIO_MODE_OUTPUT};
        ESP_ERROR_CHECK(gpio_config(&cfg));
        gpio_set_level(pins[i], 0);
    }
    esp_rom_delay_us(LCD_POWER_UP_US);
    /* Datasheet "initialization by instruction": three 8-bit function sets, then switch to 4-bit. */
    gpio_set_level(PIN_LCD_RS, 0);
    write_nibble(LCD_FUNCTION_8BIT);
    esp_rom_delay_us(LCD_SLOW_CMD_US);
    write_nibble(LCD_FUNCTION_8BIT);
    esp_rom_delay_us(LCD_SLOW_CMD_US);
    write_nibble(LCD_FUNCTION_8BIT);
    write_nibble(LCD_FUNCTION_4BIT);
    write_byte(LCD_FUNCTION_4BIT_2LINE, false);
    write_byte(LCD_DISPLAY_ON, false);
    write_byte(LCD_CLEAR, false);
    esp_rom_delay_us(LCD_CLEAR_US);
    write_byte(LCD_ENTRY_LEFT, false);
    memset(s_shown, 0, sizeof s_shown);
    ESP_LOGI(TAG, "lcd ready: rs=%d e=%d d4..d7=%d,%d,%d,%d", PIN_LCD_RS, PIN_LCD_E, PIN_LCD_D4, PIN_LCD_D5,
             PIN_LCD_D6, PIN_LCD_D7);
}

void node_lcd_show(const char *top, const char *bottom) {
    if (strcmp(top, s_shown[0]) != 0) {
        write_line(LCD_LINE1, top);
        strncpy(s_shown[0], top, SHATTER_LCD_COLS);
    }
    if (strcmp(bottom, s_shown[1]) != 0) {
        write_line(LCD_LINE2, bottom);
        strncpy(s_shown[1], bottom, SHATTER_LCD_COLS);
    }
}

#else

void node_lcd_init(void) {}
void node_lcd_show(const char *top, const char *bottom) {
    (void)top;
    (void)bottom;
}

#endif
