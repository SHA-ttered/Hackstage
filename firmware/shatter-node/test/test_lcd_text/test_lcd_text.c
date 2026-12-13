#include <string.h>
#include <unity.h>

#include "shatter_lcd_text.h"

static char top[SHATTER_LCD_COLS + 1];
static char bottom[SHATTER_LCD_COLS + 1];

void setUp(void) { memset(top, 'x', sizeof top); memset(bottom, 'x', sizeof bottom); }
void tearDown(void) {}

void test_top_line_is_the_zone_name(void) {
    shatter_lcd_text(1, "Bar", false, 0, 0, top, bottom);
    TEST_ASSERT_EQUAL_STRING("Bar             ", top);
    TEST_ASSERT_EQUAL_STRING("A1  listening...", bottom);
}

void test_zone_name_stays_on_top_during_an_sos(void) {
    shatter_lcd_text(2, "Floor", true, -63, 12, top, bottom);
    TEST_ASSERT_EQUAL_STRING("Floor           ", top);
    TEST_ASSERT_EQUAL_STRING("SOS  -63dBm 12/s", bottom);
}

void test_without_a_zone_the_top_line_is_the_board_id(void) {
    shatter_lcd_text(3, NULL, false, 0, 0, top, bottom);
    TEST_ASSERT_EQUAL_STRING("A3  no zone     ", top);
    TEST_ASSERT_EQUAL_STRING("A3  listening...", bottom);
}

void test_lines_are_always_16_chars(void) {
    shatter_lcd_text(1, "Bar", true, -128, 999, top, bottom);
    TEST_ASSERT_EQUAL_UINT(SHATTER_LCD_COLS, strlen(top));
    TEST_ASSERT_EQUAL_UINT(SHATTER_LCD_COLS, strlen(bottom));
    TEST_ASSERT_EQUAL_STRING("SOS -128dBm 99/s", bottom);
}

void test_long_zone_names_are_cut_to_16(void) {
    shatter_lcd_text(1, "A very long zone name", false, 0, 0, top, bottom);
    TEST_ASSERT_EQUAL_STRING("A very long zone", top);
}

void test_bar_is_empty_at_minus_100_and_full_at_minus_40(void) {
    TEST_ASSERT_EQUAL_UINT(0, shatter_lcd_bar_cells(-100));
    TEST_ASSERT_EQUAL_UINT(0, shatter_lcd_bar_cells(-110));
    TEST_ASSERT_EQUAL_UINT(SHATTER_LCD_BAR_CELLS, shatter_lcd_bar_cells(-40));
    TEST_ASSERT_EQUAL_UINT(SHATTER_LCD_BAR_CELLS, shatter_lcd_bar_cells(-20));
    TEST_ASSERT_EQUAL_UINT(SHATTER_LCD_BAR_CELLS / 2, shatter_lcd_bar_cells(-70));
}

int main(void) {
    UNITY_BEGIN();
    RUN_TEST(test_top_line_is_the_zone_name);
    RUN_TEST(test_zone_name_stays_on_top_during_an_sos);
    RUN_TEST(test_without_a_zone_the_top_line_is_the_board_id);
    RUN_TEST(test_lines_are_always_16_chars);
    RUN_TEST(test_long_zone_names_are_cut_to_16);
    RUN_TEST(test_bar_is_empty_at_minus_100_and_full_at_minus_40);
    return UNITY_END();
}
