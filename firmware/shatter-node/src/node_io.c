#include "node_io.h"

/* Node firmware only; the Phase 0 sniffer env compiles this file as empty. */
#if !SHATTER_MODE_SNIFFER

#include "driver/gpio.h"
#include "driver/ledc.h"
#include "esp_log.h"

#include "node_config.h"

#define LEDC_DUTY_RES LEDC_TIMER_8_BIT
#define LEDC_DUTY_HALF 128 /* 50% of 8 bits */
#define LEDC_DUTY_OFF 0

static const char *TAG = "node-io";
static shatter_beep_t s_pattern = SHATTER_BEEP_NONE;
static uint32_t s_pattern_start_ms;
static bool s_buzzer_on;

static void buzzer_write(bool on) {
#if BUZZER_PASSIVE
    ledc_set_duty(LEDC_LOW_SPEED_MODE, LEDC_CHANNEL_0, on ? LEDC_DUTY_HALF : LEDC_DUTY_OFF);
    ledc_update_duty(LEDC_LOW_SPEED_MODE, LEDC_CHANNEL_0);
#else
    gpio_set_level(PIN_BUZZER, on ? 1 : 0);
#endif
    s_buzzer_on = on;
}

static void output_pin(int pin) {
    gpio_config_t cfg = {
        .pin_bit_mask = 1ULL << pin,
        .mode = GPIO_MODE_OUTPUT,
        .pull_up_en = GPIO_PULLUP_DISABLE,
        .pull_down_en = GPIO_PULLDOWN_DISABLE,
        .intr_type = GPIO_INTR_DISABLE,
    };
    ESP_ERROR_CHECK(gpio_config(&cfg));
    ESP_ERROR_CHECK(gpio_set_level(pin, 0));
}

void node_io_init(void) {
    gpio_config_t button = {
        .pin_bit_mask = 1ULL << PIN_BUTTON,
        .mode = GPIO_MODE_INPUT,
        .pull_up_en = GPIO_PULLUP_ENABLE,
        .pull_down_en = GPIO_PULLDOWN_DISABLE,
        .intr_type = GPIO_INTR_DISABLE,
    };
    ESP_ERROR_CHECK(gpio_config(&button));
    output_pin(PIN_LED_EXT);
    output_pin(PIN_LED_ONBOARD);
#if BUZZER_PASSIVE
    ledc_timer_config_t timer = {
        .speed_mode = LEDC_LOW_SPEED_MODE,
        .duty_resolution = LEDC_DUTY_RES,
        .timer_num = LEDC_TIMER_0,
        .freq_hz = BUZZER_PASSIVE_FREQ_HZ,
        .clk_cfg = LEDC_AUTO_CLK,
    };
    ESP_ERROR_CHECK(ledc_timer_config(&timer));
    ledc_channel_config_t channel = {
        .gpio_num = PIN_BUZZER,
        .speed_mode = LEDC_LOW_SPEED_MODE,
        .channel = LEDC_CHANNEL_0,
        .timer_sel = LEDC_TIMER_0,
        .duty = LEDC_DUTY_OFF,
        .hpoint = 0,
    };
    ESP_ERROR_CHECK(ledc_channel_config(&channel));
#else
    output_pin(PIN_BUZZER);
#endif
    ESP_LOGI(TAG, "io ready: button=%d led=%d/%d buzzer=%d (%s)", PIN_BUTTON, PIN_LED_EXT, PIN_LED_ONBOARD,
             PIN_BUZZER, BUZZER_PASSIVE ? "passive/LEDC" : "active");
}

bool node_io_button_pressed(void) { return gpio_get_level(PIN_BUTTON) == 0; }

void node_io_set_led(bool on) {
    gpio_set_level(PIN_LED_EXT, on ? 1 : 0);
    gpio_set_level(PIN_LED_ONBOARD, on ? 1 : 0);
}

void node_io_beep(shatter_beep_t pattern, uint32_t now_ms) {
    s_pattern = pattern;
    s_pattern_start_ms = now_ms;
}

void node_io_poll_buzzer(uint32_t now_ms) {
    bool want = shatter_beep_level(s_pattern, (uint32_t)(now_ms - s_pattern_start_ms));
    if (want != s_buzzer_on) {
        buzzer_write(want);
    }
}

#endif /* !SHATTER_MODE_SNIFFER */
