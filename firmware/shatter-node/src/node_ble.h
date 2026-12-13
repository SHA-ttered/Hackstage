#ifndef NODE_BLE_H
#define NODE_BLE_H

#include <stddef.h>
#include <stdint.h>

/* Called in NimBLE host context for every advertisement carrying SOS_ORIGIN. */
typedef void (*node_ble_sos_cb)(const uint8_t addr[6], int8_t rssi);
/* Called once in host context after sync: scan started, advertising about to start
 * (set the first scan response here). */
typedef void (*node_ble_ready_cb)(void);

/* Called in host context for the manufacturer data (company ID first) of every advertisement or scan
 * response heard: other nodes' ZoneFrames. */
typedef void (*node_ble_mfr_cb)(const uint8_t *mfr, size_t len);
/* Called in host context for a write to the checkInInbox. Returns how many records were accepted
 * (0 = malformed, answered with an ATT error). */
typedef size_t (*node_ble_inbox_cb)(const uint8_t *data, size_t len);

typedef struct {
    node_ble_sos_cb on_sos;
    node_ble_mfr_cb on_mfr;
    node_ble_inbox_cb on_inbox;
    node_ble_ready_cb on_ready;
} node_ble_callbacks_t;

/* Initialises NVS + NimBLE (GATT checkInService, connectable advertising) and starts the host task.
 * `main_adv` is fixed for the node's lifetime. */
void node_ble_start(const uint8_t *main_adv, size_t main_adv_len, const node_ble_callbacks_t *callbacks);
/* Replaces the scan response (manufacturer data). Host context only. Returns 0 or a NimBLE rc. */
int node_ble_set_scan_rsp(const uint8_t *data, size_t len);

#endif
