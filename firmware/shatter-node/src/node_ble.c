#include "node_ble.h"

/* Node firmware only; the Phase 0 sniffer env compiles this file as empty. */
#if !SHATTER_MODE_SNIFFER

#include <string.h>

#include "esp_log.h"
#include "host/ble_hs.h"
#include "nimble/nimble_port.h"
#include "nimble/nimble_port_freertos.h"
#include "nvs_flash.h"
#include "services/gap/ble_svc_gap.h"
#include "services/gatt/ble_svc_gatt.h"

#include "node_config.h"
#include "shatter_adv.h"
#include "shatter_checkin.h"

static const char *TAG = "node-ble";

static uint8_t s_main_adv[SHATTER_ADV_MAX_LEN];
static size_t s_main_adv_len;
static node_ble_callbacks_t s_cb;
static uint8_t s_own_addr_type;

static int gap_event(struct ble_gap_event *event, void *arg) {
    (void)arg;
    if (event->type == BLE_GAP_EVENT_DISC) {
        const struct ble_gap_disc_desc *d = &event->disc;
        if (s_cb.on_sos != NULL && shatter_adv_find_uuid128(d->data, d->length_data, SHATTER_UUID_SOS_ORIGIN_LE)) {
            s_cb.on_sos(d->addr.val, d->rssi);
        }
        const uint8_t *mfr;
        size_t mfr_len;
        if (s_cb.on_mfr != NULL && shatter_adv_find_mfr(d->data, d->length_data, &mfr, &mfr_len)) {
            s_cb.on_mfr(mfr, mfr_len);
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

static int start_advertising(void);

/* NimBLE stops advertising when a phone connects: start again after every connect attempt and disconnect. */
static int adv_event(struct ble_gap_event *event, void *arg) {
    (void)arg;
    if (event->type == BLE_GAP_EVENT_CONNECT && event->connect.status == 0) {
        ESP_LOGI(TAG, "phone connected (inbox)");
        start_advertising(); /* a second phone may connect; fails quietly when no slot is free */
    } else if (event->type == BLE_GAP_EVENT_CONNECT || event->type == BLE_GAP_EVENT_DISCONNECT ||
               event->type == BLE_GAP_EVENT_ADV_COMPLETE) {
        int rc = start_advertising();
        if (rc != 0 && rc != BLE_HS_EALREADY) {
            ESP_LOGW(TAG, "advertising restart failed rc=%d", rc);
        }
    }
    return 0;
}

/* Legacy connectable + scannable advertising (ADV_IND): the main advert content is unchanged; a phone can
 * connect to write the checkInInbox. */
static int start_advertising(void) {
    int rc = ble_gap_adv_set_data(s_main_adv, (int)s_main_adv_len);
    if (rc != 0) {
        return rc;
    }
    struct ble_gap_adv_params params = {
        .conn_mode = BLE_GAP_CONN_MODE_UND,
        .disc_mode = BLE_GAP_DISC_MODE_GEN,
        .itvl_min = BLE_ADV_ITVL_MIN_UNITS,
        .itvl_max = BLE_ADV_ITVL_MAX_UNITS,
    };
    return ble_gap_adv_start(s_own_addr_type, NULL, BLE_HS_FOREVER, &params, adv_event, NULL);
}

/* GATT checkInService: one write-with-response characteristic, a record or a batch (<= 2 + 8 x 16 bytes). */
#define INBOX_MAX_LEN (2 + SHATTER_CHECKIN_BATCH_MAX * SHATTER_CHECKIN_LEN)

static const ble_uuid128_t s_service_uuid = BLE_UUID128_INIT(SHATTER_UUID_CHECKIN_SERVICE_BYTES);
static const ble_uuid128_t s_inbox_uuid = BLE_UUID128_INIT(SHATTER_UUID_CHECKIN_INBOX_BYTES);

static int inbox_access(uint16_t conn_handle, uint16_t attr_handle, struct ble_gatt_access_ctxt *ctxt, void *arg) {
    (void)conn_handle;
    (void)attr_handle;
    (void)arg;
    if (ctxt->op != BLE_GATT_ACCESS_OP_WRITE_CHR) {
        return BLE_ATT_ERR_UNLIKELY;
    }
    uint8_t buf[INBOX_MAX_LEN];
    uint16_t len = 0;
    if (OS_MBUF_PKTLEN(ctxt->om) > sizeof buf || ble_hs_mbuf_to_flat(ctxt->om, buf, sizeof buf, &len) != 0) {
        return BLE_ATT_ERR_INVALID_ATTR_VALUE_LEN;
    }
    return s_cb.on_inbox != NULL && s_cb.on_inbox(buf, len) > 0 ? 0 : BLE_ATT_ERR_INVALID_ATTR_VALUE_LEN;
}

static const struct ble_gatt_chr_def s_chars[] = {
    {.uuid = &s_inbox_uuid.u, .access_cb = inbox_access, .flags = BLE_GATT_CHR_F_WRITE},
    {0},
};
static const struct ble_gatt_svc_def s_services[] = {
    {.type = BLE_GATT_SVC_TYPE_PRIMARY, .uuid = &s_service_uuid.u, .characteristics = s_chars},
    {0},
};

static int register_gatt(void) {
    ble_svc_gap_init();
    ble_svc_gatt_init();
    int rc = ble_gatts_count_cfg(s_services);
    return rc != 0 ? rc : ble_gatts_add_svcs(s_services);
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
    if (s_cb.on_ready != NULL) {
        s_cb.on_ready(); /* sets the first scan response before advertising starts */
    }
    rc = start_advertising();
    if (rc != 0) {
        ESP_LOGE(TAG, "advertising start failed rc=%d", rc);
    }
    ESP_LOGI(TAG, "scanning (100/80 ms) and advertising (160-200 ms, scannable, connectable for the check-in inbox)");
}

static void host_task(void *param) {
    (void)param;
    nimble_port_run();
    nimble_port_freertos_deinit();
}

void node_ble_start(const uint8_t *main_adv, size_t main_adv_len, const node_ble_callbacks_t *callbacks) {
    if (main_adv_len > sizeof s_main_adv) {
        ESP_LOGE(TAG, "main advertisement too long");
        return;
    }
    memcpy(s_main_adv, main_adv, main_adv_len);
    s_main_adv_len = main_adv_len;
    s_cb = *callbacks;

    esp_err_t err = nvs_flash_init();
    if (err == ESP_ERR_NVS_NO_FREE_PAGES || err == ESP_ERR_NVS_NEW_VERSION_FOUND) {
        ESP_ERROR_CHECK(nvs_flash_erase());
        err = nvs_flash_init();
    }
    ESP_ERROR_CHECK(err);
    ESP_ERROR_CHECK(nimble_port_init());
    int rc = register_gatt();
    if (rc != 0) {
        ESP_LOGE(TAG, "GATT registration failed rc=%d", rc);
    }
    ble_hs_cfg.sync_cb = on_sync;
    nimble_port_freertos_init(host_task);
}

#endif /* !SHATTER_MODE_SNIFFER */
