#ifndef NODE_BLE_H
#define NODE_BLE_H

#include <stddef.h>
#include <stdint.h>

/* Called in NimBLE host context for every advertisement carrying SOS_ORIGIN. */
typedef void (*node_ble_sos_cb)(const uint8_t addr[6], int8_t rssi);
/* Called once in host context after sync: scan started, advertising about to start
 * (set the first scan response here). */
typedef void (*node_ble_ready_cb)(void);

/* Initialises NVS + NimBLE and starts the host task. `main_adv` is fixed for the node's lifetime. */
void node_ble_start(const uint8_t *main_adv, size_t main_adv_len, node_ble_sos_cb on_sos,
                    node_ble_ready_cb on_ready);
/* Replaces the scan response (manufacturer data). Host context only. Returns 0 or a NimBLE rc. */
int node_ble_set_scan_rsp(const uint8_t *data, size_t len);

#endif
