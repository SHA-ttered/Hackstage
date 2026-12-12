/* Shatter node, Phase 0 sniffer: active-scans BLE and logs every advertisement,
 * flagging those that carry the sosOrigin service UUID. Used to measure how well
 * an attendee phone's advertisement can be heard and how RSSI varies with distance. */
#include <stdio.h>

#if SHATTER_MODE_SNIFFER

#include "esp_log.h"
#include "host/ble_hs.h"
#include "nimble/nimble_port.h"
#include "nimble/nimble_port_freertos.h"
#include "nvs_flash.h"

#include "shatter_adv.h"

#define SCAN_INTERVAL_UNITS 160 /* 100 ms in 0.625 ms units */
#define SCAN_WINDOW_UNITS 128   /* 80 ms in 0.625 ms units */
#define HEX_BUF_LEN (BLE_HS_ADV_MAX_SZ * 2 + 1)

static const char *TAG = "shatter-sniffer";

static void format_hex(const uint8_t *data, size_t len, char *out, size_t out_size) {
    size_t used = 0;
    for (size_t i = 0; i < len && used + 3 <= out_size; i++) {
        used += (size_t)snprintf(out + used, out_size - used, "%02X", data[i]);
    }
    if (used == 0 && out_size > 0) {
        out[0] = '\0';
    }
}

static void log_advert(const struct ble_gap_disc_desc *d) {
    char hex[HEX_BUF_LEN];
    format_hex(d->data, d->length_data, hex, sizeof hex);
    ESP_LOGI(TAG, "ADV %02X:%02X:%02X:%02X:%02X:%02X rssi=%d type=%u data=%s", d->addr.val[5], d->addr.val[4],
             d->addr.val[3], d->addr.val[2], d->addr.val[1], d->addr.val[0], d->rssi, d->event_type, hex);
    if (shatter_adv_find_uuid128(d->data, d->length_data, SHATTER_UUID_SOS_ORIGIN_LE)) {
        ESP_LOGW(TAG, "MATCH SOS_ORIGIN rssi=%d", d->rssi);
    }
}

static int gap_event(struct ble_gap_event *event, void *arg) {
    (void)arg;
    switch (event->type) {
    case BLE_GAP_EVENT_DISC:
        log_advert(&event->disc);
        break;
    case BLE_GAP_EVENT_DISC_COMPLETE:
        ESP_LOGW(TAG, "scan complete, reason=%d", event->disc_complete.reason);
        break;
    default:
        break;
    }
    return 0;
}

static void start_scan(void) {
    uint8_t own_addr_type;
    int rc = ble_hs_id_infer_auto(0, &own_addr_type);
    if (rc != 0) {
        ESP_LOGE(TAG, "address inference failed rc=%d", rc);
        return;
    }
    struct ble_gap_disc_params params = {
        .itvl = SCAN_INTERVAL_UNITS,
        .window = SCAN_WINDOW_UNITS,
        .filter_policy = 0,
        .limited = 0,
        .passive = 0, /* active scan: also request scan responses */
        .filter_duplicates = 0,
    };
    rc = ble_gap_disc(own_addr_type, BLE_HS_FOREVER, &params, gap_event, NULL);
    if (rc != 0) {
        ESP_LOGE(TAG, "ble_gap_disc failed rc=%d", rc);
        return;
    }
    ESP_LOGI(TAG, "active scan started");
}

static void host_task(void *param) {
    (void)param;
    nimble_port_run();
    nimble_port_freertos_deinit();
}

void app_main(void) {
    esp_err_t err = nvs_flash_init();
    if (err == ESP_ERR_NVS_NO_FREE_PAGES || err == ESP_ERR_NVS_NEW_VERSION_FOUND) {
        ESP_ERROR_CHECK(nvs_flash_erase());
        err = nvs_flash_init();
    }
    ESP_ERROR_CHECK(err);
    ESP_ERROR_CHECK(nimble_port_init());
    ble_hs_cfg.sync_cb = start_scan;
    nimble_port_freertos_init(host_task);
}

#endif /* SHATTER_MODE_SNIFFER */
