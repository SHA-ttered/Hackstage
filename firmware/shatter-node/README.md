# shatter-node (ESP32 positioning firmware)

PlatformIO + ESP-IDF + NimBLE for classic ESP32-WROOM-32 boards (`board = esp32dev`). This folder lives outside
`ShatterDemo/` so Xcode never sees it.

## Phase 0: sniffer

`[env:sniffer]` active-scans BLE (100 ms interval, 80 ms window, no duplicate filtering) and logs every advertisement:
address, RSSI, raw bytes. When the advertisement carries the `sosOriginService` UUID
(`6E5A0001-5C7B-4D2A-9E61-3A8F0B2C4D10`, AD type 0x06/0x07) it also prints `MATCH SOS_ORIGIN rssi=<dBm>`.
Goal: learn how reliably, and at what RSSI, an open attendee phone can be heard before building anything on top.

The UUID matcher is pure C in `lib/shatter_proto/` and is unit-tested on the host (no board needed).

`pio` is not on PATH here; use `~/.platformio/penv/bin/pio` (shown as `pio` below).

```bash
cd firmware/shatter-node
pio test -e native                  # host-side Unity tests of the pure C code
pio run -e sniffer                  # build (first run downloads the ESP-IDF toolchain)
pio run -e sniffer -t upload        # flash
pio device monitor -b 115200        # watch the log
```

## Manual check

1. Flash the sniffer and open the monitor.
2. On the attendee phone, open the app in the foreground and trigger an SOS (it stays active).
3. Watch for `MATCH SOS_ORIGIN rssi=...` lines. If none appear, look at the raw `ADV` lines for the phone's
   address to see whether the UUID is in the scan response or missing.
4. Hold the board and phone at 1 m, 2 m and 4 m (line of sight, same height) and note the typical RSSI at each
   distance (about 20 samples). Those numbers calibrate `CalibrationProfile.esp32` in `Shared/PathLossModel.swift`.

## Layout

| Path | Purpose |
|------|---------|
| `platformio.ini` | `anchor`, `drone`, `sniffer` (ESP-IDF) and `native` (host tests) environments |
| `sdkconfig.defaults` | BLE-only NimBLE configuration |
| `src/node_main.c` | Anchor/drone app: 10 ms tick (button, LED, buzzer), 200 ms record refresh, 1 s log |
| `src/node_ble.c` | NimBLE scan + scannable non-connectable advertising |
| `src/node_io.c`, `src/node_config.h` | GPIO/LEDC glue; pins, timing and build-flag checks |
| `src/sniffer_main.c` | Phase 0 sniffer (only built when `SHATTER_MODE_SNIFFER=1`) |
| `lib/shatter_proto/` | Pure C: `shatter_adv` (UUID matcher), `shatter_record` (wire encoding, adverts), `shatter_rssi_track` (median + EMA), `shatter_node_ctrl` (button/LED/beep state machine) |
| `test/test_adv_match/`, `test_record/`, `test_rssi_track/`, `test_node_ctrl/` | Unity suites (72 tests) |
| `test/golden_vectors.md` | Wire-format fixtures shared with the Swift tests |

## Phase 2: anchor and drone nodes

Both roles scan (active, 100 ms interval / 80 ms window, no duplicate filter) for the attendee's `SOS_ORIGIN`
advertisement, smooth its RSSI (median of the last 9 samples, then EMA alpha 0.3; spread = IQR) and advertise the
result as a 16-byte `ObservationRecord` in the scan response (manufacturer data, company `0xFFFF`, 21 bytes). The
main advertisement carries the `sosNodeService` UUID and the name `SHN-A<id>` / `SHN-D<id>`. It is legacy scannable
and non-connectable (160-200 ms interval) and the record refreshes every 200 ms, while scanning continues.

Fixed choices: `sosID` is always 0 (unbound; the Swift side binds it to the single active SOS), `heardViaOverflow` 0,
x/y `0xFFFF` (Swift looks the position up in `VenueConfig`), `positionValid` 0. There is no on-board calibration:
`CalibrationProfile` lives in Swift.

| Env | Flags | Role |
|-----|-------|------|
| `anchor` | `-DNODE_KIND=2 -DNODE_ID=1` | Fixed beacon listener, waypoint `0xFF`, ignores the button |
| `anchor2`, `anchor3` | `-DNODE_KIND=2 -DNODE_ID=2` / `3` | The other two fixed anchors (same firmware) |
| `drone` | `-DNODE_KIND=3 -DNODE_ID=1 -DDRONE_WAYPOINT_COUNT=4` | Hand-carried listener, waypoints 1..4 |

`NODE_ID` must equal the anchor id in `VenueConfig.hackathonHalf` (anchors 1..3) and `DRONE_WAYPOINT_COUNT` must equal
the number of `droneWaypoints` (keys 1..4). Change both sides together. Build with a wrong or missing value fails
with a `#error` from `src/node_config.h`.

```bash
cd firmware/shatter-node
pio test -e native                                              # all four suites, no board needed
pio run -e anchor -t upload --upload-port /dev/cu.usbserial-0001 # flash an anchor
pio run -e drone  -t upload --upload-port /dev/cu.usbserial-0001 # flash the drone
pio device monitor -b 115200
```

Flash one board per anchor id: `pio run -e anchor2 -t upload` (and `anchor3`). The id shows in the boot log and in
the `SHN-A<id>` name. Label each board with its id: the app places it by id at the spot in `VenueConfig.hackathonHalf`.
Passive buzzer: add `-DBUZZER_PASSIVE=1` (LEDC square wave, 2.7 kHz).

### Wiring (Plusivo ESP32 devkit, GPIO numbers)

| Part | Pin | Notes |
|------|-----|-------|
| Push button | GPIO 4 to GND | Internal pull-up, no resistor. Drone only (anchor ignores it) |
| External LED | GPIO 16 -> 220-330 ohm -> LED anode, cathode to GND | Onboard LED (GPIO 2) mirrors it |
| Buzzer | GPIO 17 to buzzer +, buzzer - to GND | Use a 3.3 V-compatible active buzzer; a 5 V one needs a transistor. Passive: `-DBUZZER_PASSIVE=1` |

Override pins with `-DPIN_BUTTON=..`, `-DPIN_LED_EXT=..`, `-DPIN_BUZZER=..`. Do not use the strapping pins 0/2/12/15 for the
button.

### Drone usage

1. Power the drone. It starts "in transit" (waypoint `0xFE`, nothing reported).
2. At each pre-measured spot, short press (< 1 s): the drone moves to the next waypoint (1, 2, 3, 4, then back to 1),
   clears its RSSI history and double-beeps.
3. LED: off = SOS beacon not heard, blinking = heard but fewer than 10 samples, solid = 10 or more samples. One short
   beep when it turns solid: ready, move on.
4. Long press (>= 1 s, fires while held): "in transit" while you walk. The next short press goes to the following waypoint.

Serial log (once per second): `anchor id=1 wp=255 led=solid target rssi=-64 n=12 spread=3 age=0.1s seq=42`.
