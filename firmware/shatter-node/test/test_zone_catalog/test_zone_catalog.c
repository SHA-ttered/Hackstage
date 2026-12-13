#include <string.h>
#include <unity.h>

#include "shatter_lcd_text.h"
#include "shatter_zone.h"

void setUp(void) {}
void tearDown(void) {}

/* Must match VenueMap.zones / ZoneCatalog.standard in the Swift app (Shared/Models.swift). */
void test_catalog_matches_the_app(void) {
    TEST_ASSERT_EQUAL_STRING("Pit A", shatter_zone_name(1));
    TEST_ASSERT_EQUAL_STRING("Pit B", shatter_zone_name(2));
    TEST_ASSERT_EQUAL_STRING("Floor", shatter_zone_name(3));
    TEST_ASSERT_EQUAL_STRING("Bar", shatter_zone_name(4));
    TEST_ASSERT_EQUAL_STRING("Exit", shatter_zone_name(5));
}

void test_unknown_zones_have_no_name(void) {
    TEST_ASSERT_NULL(shatter_zone_name(SHATTER_ZONE_NONE));
    TEST_ASSERT_NULL(shatter_zone_name(6));
    TEST_ASSERT_NULL(shatter_zone_name(255));
}

void test_names_fit_the_lcd(void) {
    for (unsigned id = 1; id <= SHATTER_ZONE_COUNT; id++) {
        TEST_ASSERT_NOT_NULL(shatter_zone_name((uint8_t)id));
        TEST_ASSERT_LESS_OR_EQUAL_UINT(SHATTER_LCD_COLS, strlen(shatter_zone_name((uint8_t)id)));
    }
}

int main(void) {
    UNITY_BEGIN();
    RUN_TEST(test_catalog_matches_the_app);
    RUN_TEST(test_unknown_zones_have_no_name);
    RUN_TEST(test_names_fit_the_lcd);
    return UNITY_END();
}
