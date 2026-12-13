/* Shatter node (anchor / drone): scans for the attendee's SOS_ORIGIN advertisement, smooths its RSSI
 * and re-advertises the result as a 16-byte ObservationRecord in the scan response.
 *
 * Threading: everything that touches the tracker, the controller or the advertising data runs in the
 * NimBLE host task (scan callback + a 10 ms ble_npl_callout), so no locks are needed. */
#if !SHATTER_MODE_SNIFFER

#include "esp_log.h"
#include "esp_timer.h"
#include "nimble/nimble_npl.h"
#include "nimble/nimble_port.h"

#include "node_ble.h"
#include "node_config.h"
#include "node_io.h"
#include "node_lcd.h"
#include "shatter_checkin_table.h"
#include "shatter_lcd_text.h"
#include "shatter_node_ctrl.h"
#include "shatter_record.h"
#include "shatter_rssi_track.h"
#include "shatter_zone_frame.h"

#define US_PER_MS 1000

static const char *TAG = "shatter-node";

static shatter_rssi_track_t s_track;
static shatter_ctrl_t s_ctrl;
static shatter_ctrl_out_t s_out;
static shatter_checkin_table_t s_table; /* host task only */
static struct ble_npl_callout s_tick;
static uint8_t s_seq;
static uint8_t s_refresh_count; /* scan-response slot counter; wraps at 256 (even) */
static uint32_t s_last_adv_ms;
static uint32_t s_last_log_ms;
static uint32_t s_last_lcd_ms;
static uint32_t s_rate_start_ms;
static unsigned s_packets_this_window; /* on_sos and tick both run on the NimBLE host task */
static unsigned s_packets_per_s;

static uint32_t now_ms(void) { return (uint32_t)(esp_timer_get_time() / US_PER_MS); }

static const char *led_name(shatter_led_mode_t mode) {
    return mode == SHATTER_LED_SOLID ? "solid" : (mode == SHATTER_LED_BLINK ? "blink" : "off");
}

/* Every heard SOS advert, raw, for receiver comparison (tools/rssi_log.py); ~10-30 lines a second. */
static void on_sos(const uint8_t addr[6], int8_t rssi) {
    ESP_LOGI(TAG, "raw %s id=%d rssi=%d", NODE_KIND == SHATTER_KIND_DRONE ? "drone" : "anchor", NODE_ID, rssi);
    shatter_rssi_track_add(&s_track, addr, rssi, now_ms());
    s_packets_this_window++;
}

/* SOS adverts heard per second, over the last full RATE_PERIOD_MS window. */
static void update_rate(uint32_t now) {
    if ((uint32_t)(now - s_rate_start_ms) < RATE_PERIOD_MS) {
        return;
    }
    s_packets_per_s = s_packets_this_window * 1000u / (uint32_t)(now - s_rate_start_ms);
    s_packets_this_window = 0;
    s_rate_start_ms = now;
}

static void update_lcd(uint32_t now, bool has_target, const shatter_rssi_snapshot_t *snap) {
    if ((uint32_t)(now - s_last_lcd_ms) < LCD_PERIOD_MS) {
        return;
    }
    s_last_lcd_ms = now;
    char top[SHATTER_LCD_COLS + 1];
    char bottom[SHATTER_LCD_COLS + 1];
    shatter_lcd_text(NODE_ID, shatter_zone_name(NODE_ZONE_ID), has_target, snap->rssi, s_packets_per_s, top, bottom);
    node_lcd_show(top, bottom);
}

static shatter_record_t build_record(bool has_target, const shatter_rssi_snapshot_t *snap) {
    shatter_record_t record = {
        .sos_id = 0, /* unbound: the phone's SOS ID needs GATT, single active SOS assumed */
        .kind = NODE_KIND,
        .id = NODE_ID,
        .rssi = has_target ? snap->rssi : 0,
        .spread = has_target ? snap->spread : 0,
        .sample_count = has_target ? snap->sample_count : 0,
        .age_ds = has_target ? snap->age_ds : 0,
        .x_dm = SHATTER_POSITION_UNKNOWN,
        .y_dm = SHATTER_POSITION_UNKNOWN,
        .waypoint = s_out.waypoint,
        .flags = 0, /* heardViaOverflow 0 (foreground phone), not calibrating, position looked up */
    };
    return record;
}

static void log_merge(const char *via, const shatter_checkin_t *rec, shatter_merge_result_t result) {
    if (result != SHATTER_MERGE_UNCHANGED) {
        ESP_LOGI(TAG, "check-in via %s: %.4s zone=%u t=%lu hop=%u (%s), table=%u", via, rec->name, (unsigned)rec->zone_id,
                 (unsigned long)rec->seconds, (unsigned)rec->hop_count,
                 result == SHATTER_MERGE_ADDED ? "added" : "replaced", (unsigned)shatter_checkin_table_count(&s_table));
    }
}

/* Another node's CheckIn frame (hear it in its scan response): merge with one more hop. */
static void on_mfr(const uint8_t *mfr, size_t len) {
    shatter_zone_frame_t frame;
    shatter_checkin_t rec;
    if (!shatter_zone_frame_parse(mfr, len, &frame) || frame.kind != SHATTER_ZONE_FRAME_KIND_CHECKIN ||
        !shatter_checkin_decode(frame.body, SHATTER_ZONE_FRAME_BODY_LEN, &rec)) {
        return;
    }
    rec.hop_count++;
    if (rec.hop_count >= SHATTER_CHECKIN_MAX_HOPS) {
        return;
    }
    log_merge("node", &rec, shatter_checkin_table_merge(&s_table, &rec));
}

/* A phone wrote the checkInInbox (a record or a batch). Returns how many records were valid. */
static size_t on_inbox(const uint8_t *data, size_t len) {
    shatter_checkin_t recs[SHATTER_CHECKIN_BATCH_MAX];
    size_t n = shatter_checkin_parse_inbox(data, len, recs, SHATTER_CHECKIN_BATCH_MAX);
    for (size_t i = 0; i < n; i++) {
        log_merge("phone", &recs[i], shatter_checkin_table_merge(&s_table, &recs[i]));
    }
    return n;
}

/* The scan response is one frame per 200 ms slot: the ZoneFrame Beacon (the app's zone check-in and station
 * heartbeat) in every other slot, CheckIn frames (store and forward) and the 0x53 ObservationRecord for the
 * tools (only while an SOS is heard) in the rest. */
static size_t build_scan_rsp(bool has_target, const shatter_rssi_snapshot_t *snap, uint8_t *out, size_t cap) {
    bool has_checkin = NODE_ZONE_ID != 0 && shatter_checkin_table_count(&s_table) > 0;
    shatter_slot_t slot = shatter_zone_frame_next_slot(NODE_ZONE_ID, has_target, has_checkin, s_refresh_count++);
    shatter_checkin_t rec;
    if (slot == SHATTER_SLOT_CHECKIN && shatter_checkin_table_next(&s_table, &rec)) {
        return shatter_build_checkin_scan_rsp(NODE_ID, NODE_ZONE_ID, s_seq++, &rec, out, cap);
    }
    if (slot != SHATTER_SLOT_RECORD) {
        return shatter_build_beacon_scan_rsp(NODE_ID, NODE_ZONE_ID, s_seq++, out, cap);
    }
    shatter_record_t record = build_record(has_target, snap);
    return shatter_build_scan_rsp(s_seq++, &record, out, cap);
}

static void refresh_advertisement(bool has_target, const shatter_rssi_snapshot_t *snap) {
    uint8_t scan_rsp[SHATTER_ADV_MAX_LEN];
    size_t len = build_scan_rsp(has_target, snap, scan_rsp, sizeof scan_rsp);
    int rc = len > 0 ? node_ble_set_scan_rsp(scan_rsp, len) : -1;
    if (rc != 0) {
        ESP_LOGW(TAG, "scan response update failed rc=%d", rc);
    }
}

static void tick(struct ble_npl_event *ev) {
    (void)ev;
    uint32_t now = now_ms();
    shatter_rssi_snapshot_t snap = {0};
    bool has_target = shatter_rssi_track_snapshot(&s_track, now, &snap);

    shatter_ctrl_update(&s_ctrl, now, node_io_button_pressed(), has_target, snap.sample_count, &s_out);
    if (s_out.reset_tracker) {
        shatter_rssi_track_reset(&s_track);
        has_target = false;
        snap = (shatter_rssi_snapshot_t){0};
    }
    if (s_out.beep != SHATTER_BEEP_NONE) {
        node_io_beep(s_out.beep, now);
    }
    node_io_poll_buzzer(now);
    node_io_set_led(shatter_led_level(s_out.led, now));

    update_rate(now);
    update_lcd(now, has_target, &snap);
    if ((uint32_t)(now - s_last_adv_ms) >= ADV_UPDATE_PERIOD_MS) {
        s_last_adv_ms = now;
        refresh_advertisement(has_target, &snap);
    }
    if ((uint32_t)(now - s_last_log_ms) >= LOG_PERIOD_MS) {
        s_last_log_ms = now;
        ESP_LOGI(TAG, "%s id=%d wp=%u led=%s %s rssi=%d n=%u spread=%u age=%u.%us seq=%u",
                 NODE_KIND == SHATTER_KIND_DRONE ? "drone" : "anchor", NODE_ID, (unsigned)s_out.waypoint,
                 led_name(s_out.led), has_target ? "target" : "no-target", snap.rssi, (unsigned)snap.sample_count,
                 (unsigned)snap.spread, (unsigned)(snap.age_ds / 10), (unsigned)(snap.age_ds % 10), (unsigned)s_seq);
    }
    ble_npl_callout_reset(&s_tick, ble_npl_time_ms_to_ticks32(TICK_PERIOD_MS));
}

static void on_ready(void) {
    ble_npl_callout_init(&s_tick, nimble_port_get_dflt_eventq(), tick, NULL);
    refresh_advertisement(false, NULL);
    ble_npl_callout_reset(&s_tick, ble_npl_time_ms_to_ticks32(TICK_PERIOD_MS));
}

void app_main(void) {
    const char *zone = shatter_zone_name(NODE_ZONE_ID);
    ESP_LOGI(TAG, "booting %s id=%d zone=%d (%s) waypoints=%d", NODE_KIND == SHATTER_KIND_DRONE ? "drone" : "anchor",
             NODE_ID, NODE_ZONE_ID, zone != NULL ? zone : "none", DRONE_WAYPOINT_COUNT);
    shatter_rssi_track_init(&s_track);
    shatter_ctrl_init(&s_ctrl, NODE_KIND, DRONE_WAYPOINT_COUNT);
    s_out.waypoint = s_ctrl.waypoint;
    node_io_init();
    node_lcd_init();

    uint8_t main_adv[SHATTER_ADV_MAX_LEN];
    size_t len = shatter_build_main_adv(NODE_KIND, NODE_ID, main_adv, sizeof main_adv);
    if (len == 0) {
        ESP_LOGE(TAG, "cannot build advertisement for kind=%d id=%d", NODE_KIND, NODE_ID);
        return;
    }
    shatter_checkin_table_init(&s_table);
    const node_ble_callbacks_t callbacks = {.on_sos = on_sos, .on_mfr = on_mfr, .on_inbox = on_inbox, .on_ready = on_ready};
    node_ble_start(main_adv, len, &callbacks);
}

#endif /* !SHATTER_MODE_SNIFFER */
