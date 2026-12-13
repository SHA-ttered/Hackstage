#include <string.h>
#include <unity.h>

#include "shatter_lcd_text.h"

static char top[SHATTER_LCD_COLS + 1];
static char bottom[SHATTER_LCD_COLS + 1];

void setUp(void) { memset(top, 'x', sizeof top); memset(bottom, 'x', sizeof bottom); }
void tearDown(void) {}

void test_no_sos_says_listening(void) {
    shatter_lcd_text(2, false, 0, 0, top, bottom);
    TEST_ASSERT_EQUAL_STRING("A2  no SOS      ", top);
    TEST_ASSERT_EQUAL_STRING("listening...    ", bottom);
}

void test_sos_shows_dbm_on_top(void) {
    shatter_lcd_text(2, true, -63, 12, top, bottom);
    TEST_ASSERT_EQUAL_STRING("A2 SOS  -63 dBm ", top);
}

void test_lines_are_always_16_chars(void) {
    shatter_lcd_text(2, true, -100, 999, top, bottom);
    TEST_ASSERT_EQUAL_UINT(SHATTER_LCD_COLS, strlen(top));
    TEST_ASSERT_EQUAL_UINT(SHATTER_LCD_COLS, strlen(bottom));
}

void test_bar_is_empty_at_minus_100_and_full_at_minus_40(void) {
    TEST_ASSERT_EQUAL_UINT(0, shatter_lcd_bar_cells(-100));
    TEST_ASSERT_EQUAL_UINT(0, shatter_lcd_bar_cells(-110));
    TEST_ASSERT_EQUAL_UINT(SHATTER_LCD_BAR_CELLS, shatter_lcd_bar_cells(-40));
    TEST_ASSERT_EQUAL_UINT(SHATTER_LCD_BAR_CELLS, shatter_lcd_bar_cells(-20));
    TEST_ASSERT_EQUAL_UINT(SHATTER_LCD_BAR_CELLS / 2, shatter_lcd_bar_cells(-70));
}

void test_bottom_line_is_bar_then_rate(void) {
    shatter_lcd_text(2, true, -70, 12, top, bottom);
    TEST_ASSERT_EQUAL_STRING("\xff\xff\xff\xff\xff" "       12/s", bottom);
}

void test_rate_over_99_is_capped(void) {
    shatter_lcd_text(2, true, -40, 250, top, bottom);
    TEST_ASSERT_EQUAL_STRING("\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff" "  99/s", bottom);
}

int main(void) {
    UNITY_BEGIN();
    RUN_TEST(test_no_sos_says_listening);
    RUN_TEST(test_sos_shows_dbm_on_top);
    RUN_TEST(test_lines_are_always_16_chars);
    RUN_TEST(test_bar_is_empty_at_minus_100_and_full_at_minus_40);
    RUN_TEST(test_bottom_line_is_bar_then_rate);
    RUN_TEST(test_rate_over_99_is_capped);
    return UNITY_END();
}
