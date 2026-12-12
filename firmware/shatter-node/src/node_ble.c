#include "node_ble.h"

/* Node firmware only; the Phase 0 sniffer env compiles this file as empty. */
#if !SHATTER_MODE_SNIFFER

#include <string.h>

#include "esp_log.h"
#include "host/ble_hs.h"
#include "nimble/nimble_port.h"
#include "nimble/nimble_port_freertos.h"
#include "nvs_flash.h"

#include "node_config.h"
#include "shatter_adv.h"

static const char *TAG = "node-ble";

static uint8_t s_main_adv[SHATTER_ADV_MAX_LEN];
static size_t s_main_adv_len;
static node_ble_sos_cb s_on_sos;
static node_ble_ready_cb s_on_ready;
static uint8_t s_own_addr_type;

static int gap_event(struct ble_gap_event *event, void *arg) {
    (void)arg;
    if (event->type == BLE_GAP_EVENT_DISC) {
        const struct ble_gap_disc_desc *d = &event->disc;
        if (s_on_sos != NULL && shatter_adv_find_uuid128(d->data, d->length_data, SHATTER_UUID_SOS_ORIGIN_LE)) {
            s_on_sos(d->addr.val, d->rssi);
        }
    } else if (event->type == BLE_GAP_EVENT_DISC_COMPLETE) {
        ESP_LOGW(TAG, "scan ended (reason %d), restarting", event->disc_complete.reason);
        struct ble_gap_disc_params params = {.itvl = BLE_SCAN_ITVL_UNITS, .window = BLE_SCAN_WINDOW_UNITS};
        ble_gap_disc(s_own_addr_type, BLE_HS_FOREVER, &params, gap_event, NULL);
    }
    return 0;
}

static int start_scan(void) {
    struct ble_gap_disc_params params = {
        .itvl = BLE_SCAN_ITVL_UNITS,
        .window = BLE_SCAN_WINDOW_UNITS,
        .filter_policy = 0,
        .limited = 0,
        .passive = 0, /* active scan, matches Phase 0 */
        .filter_duplicates = 0,
    };
    return ble_gap_disc(s_own_addr_type, BLE_HS_FOREVER, &params, gap_event, NULL);
}

/* Legacy scannable, non-connectable advertising (ADV_SCAN_IND): conn NON + disc GEN. */
static int start_advertising(void) {
    int rc = ble_gap_adv_set_data(s_main_adv, (int)s_main_adv_len);
    if (rc != 0) {
        return rc;
    }
    struct ble_gap_adv_params params = {
        .conn_mode = BLE_GAP_CONN_MODE_NON,
        .disc_mode = BLE_GAP_DISC_MODE_GEN,
        .itvl_min = BLE_ADV_ITVL_MIN_UNITS,
        .itvl_max = BLE_ADV_ITVL_MAX_UNITS,
    };
    return ble_gap_adv_start(s_own_addr_type, NULL, BLE_HS_FOREVER, &params, NULL, NULL);
}

int node_ble_set_scan_rsp(const uint8_t *data, size_t len) { return ble_gap_adv_rsp_set_data(data, (int)len); }

static void on_sync(void) {
    int rc = ble_hs_id_infer_auto(0, &s_own_addr_type);
    if (rc != 0) {
        ESP_LOGE(TAG, "address inference failed rc=%d", rc);
        return;
    }
    rc = start_scan();
    if (rc != 0) {
        ESP_LOGE(TAG, "scan start failed rc=%d", rc);
    }
    if (s_on_ready != NULL) {
        s_on_ready(); /* sets the first scan response before advertising starts */
    }
    rc = start_advertising();
    if (rc != 0) {
        ESP_LOGE(TAG, "advertising start failed rc=%d", rc);
    }
    ESP_LOGI(TAG, "scanning (100/80 ms) and advertising (160-200 ms, scannable non-connectable)");
}

static void host_task(void *param) {
    (void)param;
    nimble_port_run();
    nimble_port_freertos_deinit();
}

void node_ble_start(const uint8_t *main_adv, size_t main_adv_len, node_ble_sos_cb on_sos,
                    node_ble_ready_cb on_ready) {
    if (main_adv_len > sizeof s_main_adv) {
        ESP_LOGE(TAG, "main advertisement too long");
        return;
    }
    memcpy(s_main_adv, main_adv, main_adv_len);
    s_main_adv_len = main_adv_len;
    s_on_sos = on_sos;
    s_on_ready = on_ready;

    esp_err_t err = nvs_flash_init();
    if (err == ESP_ERR_NVS_NO_FREE_PAGES || err == ESP_ERR_NVS_NEW_VERSION_FOUND) {
        ESP_ERROR_CHECK(nvs_flash_erase());
        err = nvs_flash_init();
    }
    ESP_ERROR_CHECK(err);
    ESP_ERROR_CHECK(nimble_port_init());
    ble_hs_cfg.sync_cb = on_sync;
    nimble_port_freertos_init(host_task);
}

#endif /* !SHATTER_MODE_SNIFFER */
