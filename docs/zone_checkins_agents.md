# Zone check-ins: agent handoff

Branch `feat/zone-checkins` (from `fix/uwb-ui`), 2026-12-13. Read this before changing anything in the zone,
check-in, Station, Medic overview or firmware code. `AGENTS.md` stays the authoritative rule file; this note
is the map of what this branch changed and why.

## In one paragraph

The app no longer computes an x/y position. A venue is split into **zones** (Pit A 1, Pit B 2, Floor 3, Bar 4,
Exit 5). ESP32 boards and Station phones are **anchors**, each tied to one zone. An attendee's zone is the zone
of the **closest anchor** (roaming with a 6 dB margin held for 3 s). The phone **checks in** (4-letter name,
zone, time) to the nearest ESP32, the boards **relay** check-ins to each other (newest wins), and every phone
that hears a board learns where everyone is. The Medic sees an always-on venue map with zones, anchors and
people, an SOS shows its **zone first**, and **UWB** takes over for the last metres. Attendees earn a
**Safety score** for sharing a fresh location.

## Decisions that are fixed (the user made them)

| Decision | Rule |
|---|---|
| Positioning | Zones only. Trilateration, fingerprints, path-loss, radar, RSSI test: deleted. Do not bring them back. |
| Attendee zone | The zone of the closest anchor. Before any anchor is heard: "Finding your area…", and an SOS carries zone `0` (unknown). Never a default zone. |
| Identity | A 4-letter uppercase name typed on first open (`UserName`, 4 bytes). No collision handling. |
| Freshness | A location never expires: always show the newest check-in with its age. |
| Conflicts | Newest time wins. Same time: higher zone id, then higher SOS id (C only). |
| Roles | "Station" replaces "Steward" in the UI. The enum case stays `AppRole.steward`. |
| Who sees whom | Everyone sees everyone by zone (demo: everyone is a friend). |
| Medic flow | Zone card first, UWB compass when close. No radar. |
| Fake data | None. No "Pretend I'm at…", no Simulator replay. The Simulator stays silent. |
| Process | No TDD (too slow). Build directly, keep all suites green. |
| Zone names | 16 characters max, hard-coded in firmware flash and in `ZoneCatalog`. Renaming comes later. |

## Data flow

```
ESP32 anchor (zone in flash)                 Station phone (zone picked in app)
  scan response: ZoneFrame Beacon              advert: service UUID 6E5A02zz-… (zz = zone)
        │                                              │
        └──────────────► AnchorScannerService ◄────────┘   (foreground, AllowDuplicates)
                          │ AnchorSightingFilter (1 per anchor per 0.5 s)
                          ▼
                     AppCoordinator.hear
                          │ attendee: AnchorTracker (EMA, settle 1.5 s, drop after 5 s)
                          │           → ZoneRoaming (6 dB / 3 s) → select(zone:) + checkInOwn
                          │ medic / station: stationHeard(zoneID:) heartbeat only
                          ▼
                   CheckInPusher ──► nearest ESP32 GATT inbox 6E5A0105 (write, then disconnect)
                                           │
                     ESP32 table (32 entries, newest wins) ──► other boards (hop + 1)
                                           │
                     ZoneFrame CheckIn in scan response ──► every phone's AnchorScannerService
                                                            → CheckInDedupe → AppCoordinator.receive(record:)
                                                            → CheckInStore → Friends, Medic overview
```

## Wire formats (change C and Swift together, golden bytes in `firmware/shatter-node/test/golden_vectors.md`)

**ZoneFrame**, in manufacturer data of the scan response (company id `0xFFFF`):
`[FF FF][5A][01][kind][anchorID][zoneID][seq][16-byte body]`
- kind 1 = Beacon, body[0] = anchor kind 2.
- kind 2 = CheckIn, body = one `CheckInRecord`.
- The main advert and the `0x53` `NodeAdvertisement` (SOS observation) are unchanged.

**CheckInRecord**, 16 bytes little-endian:
`[0-3] name A-Z · [4] zoneID · [5-8] seconds since SOSPacket.epoch · [9-12] sosID · [13] hopCount (drop ≥ 8) · [14] anchorID · [15] 0`

Golden record (ANNA, zone 4, 3600 s, sosID 0xC0FFEE, hop 2, anchor 1):
`41 4E 4E 41 04 10 0E 00 00 EE FF C0 00 02 01 00`

**GATT on the ESP32**: service `6E5A0004-5C7B-4D2A-9E61-3A8F0B2C4D10`, inbox `6E5A0105-…`, write with response,
one record or a batch `[01][count][count × 16]` (max 8). Advertising is connectable and restarts after each
connect or disconnect.

**Station phone advert**: service UUID `6E5A02zz-5C7B-4D2A-9E61-3A8F0B2C4D10`, zz = zone id in hex
(`GATTProfile.stationZoneService`). The scanner reports it as anchor `0x80 | zone`
(`GATTProfile.isStationAnchor`). Station phones have no check-in inbox, so `flushPush` skips them.

**Board timing**: one scan-response slot every 200 ms. Even slots = Beacon. Odd slots = CheckIn frames
(each new or replaced record at least 3 times, then all entries round-robin) and, only while an SOS is heard,
the `0x53` record.

## Key numbers

| Constant | Value | Where |
|---|---|---|
| Roaming margin / dwell | 6 dB / 3 s | `ZoneRoaming.switchMarginDB`, `dwellSeconds` |
| Tracker settle / silence | 1.5 s / 5 s | `AnchorTracker.settleSeconds`, `silenceSeconds` |
| Sighting throttle | 0.5 s per anchor | `AnchorSightingFilter.minInterval` |
| Station "silent" after | 15 s | `StationStatus.silentAfterSeconds` |
| SOS check-in refresh | 10 s | `AppCoordinator.sosCheckInInterval` |
| Refresh needs an anchor heard within | 15 s | `anchorFreshSeconds` |
| Periodic push while open | 30 s | `AppCoordinator` |
| Push timeout | 8 s | `CheckInPusher.timeoutSeconds` |
| Safety score | +10, max once per 300 s | `SafetyScore.pointsPerCheckIn`, `minInterval` |
| Board table | 32 entries, 3 sends min, 8 hops max | `shatter_checkin_table.h`, `shatter_checkin.h` |

## File map

**Shared (pure logic, Foundation only)**
- Zones: `ZoneCatalog` (`unknownZoneID = 0`), `ZoneRoaming`, `AnchorTracker` (+ `AnchorSightingFilter`), `ZoneFrame`.
- Check-ins: `CheckInRecord` (wire), `CheckInStore` (newest wins), `UserName`, `NameInput`.
- Venue: `VenueLayout`, `VenueLayoutStandard`, `VenueLayoutStorage`, `VenueEditor`, `VenueEditorSummary`, `VenueCanvasGeometry`.
- Presentation: `ZoneLocationPresentation`, `ZoneDirectoryPresentation`, `MedicZonePresentation`,
  `VenueOverviewPresentation`, `StationStatus`, `StationScreenPresentation`, `SafetyScore`.
- `GATTProfile` (station UUID helpers), `WatchMessage` (`sosStateSync(activeID:zoneName:)`).

**iOS**
- `App/AppCoordinator.swift`: check-ins, names, heartbeats, layout, own name, station zone, safety score, anchor tracker, push.
- `App/RepeatingScheduler.swift`: the 10 s SOS refresh (injectable).
- `Services/AnchorScannerService.swift`: Beacons, CheckIn frames, Station UUIDs.
- `Services/CheckInPusher.swift`: connect, write, disconnect.
- `Services/StewardRelayService.swift`: SOS relay plus `announceStation(zone:)`.
- Views: `NameEntryView`, `FriendsView`, `StationView`, `StationsPanel`, `ZoneCard`, `ZoneMapView`,
  `ZoneDirectoryView`, `MedicVenueOverview`, `VenueSetupView` + `VenueSizeStep` / `VenueZonesStep` /
  `VenueAnchorsStep` / `VenueCanvas`; changed `AttendeeView`, `MedicView`, `RootView`.

**watchOS**: `SOSHoldView` shows "At the Bar" during an active SOS (`WatchConnectivityManager.sosZoneName`).

**Firmware** (`firmware/shatter-node`)
- `lib/shatter_proto`: `shatter_zone` (catalog), `shatter_zone_frame`, `shatter_checkin`, `shatter_checkin_table`,
  `shatter_adv` (`shatter_adv_find_mfr`), `shatter_lcd_text` (zone name on the LCD).
- `src/node_ble.c`: connectable advert, GATT inbox, advert restart. `src/node_main.c`: slot rotation, table, merging other boards' frames.
- `platformio.ini`: `anchor` = A1, Bar (zone 4), LCD. `anchor2` = A2, Floor (zone 3).

**Deleted** (do not resurrect): `Trilateration*`, `Fingerprint`, `PathLossModel`, `Proximity`, `LocationPresentation`,
`ListenerStatus`, `RSSITestPlan`, `RSSILog`, `RSSITrack`, `RecordThrottle`, `ObservationStore`, `VenueConfig`,
`DemoReplay`, `ZoneReplay`, `NodeListenerService`, `RSSIRecorder`, `RadarView`, `LocationMapView`,
`RSSITestView`, `ListenersPanel`, `StewardView`, `WhosWhereView`, `ReplayScanner`.

## Invariants that bite

1. **Publish only on change.** Every BLE event must be throttled or deduped before it touches an `ObservableObject`
   (the hall "Medic freeze"). `ingest`, `receive`, `stationHeard` (repeats under 1 s ignored) and `safetyScore` follow this.
2. **No appearance effects in ImageRenderer smoke tests.** Views with `NavigationStack`, `.confirmationDialog`,
   swipe actions, `.task` or `.onAppear` crash the test host. Render the stateless `*Content` views instead.
   After a test run, check that the count of `~/Library/Logs/DiagnosticReports/ShatterDemo-*.ips` did not grow.
3. **Foreground only.** Anchor scanning, pushing and Station advertising run while the app is open
   (`setForeground` from scene phase). A locked or background iPhone cannot see live RSSI.
4. **Zone catalogs must match.** `ZoneCatalog` / `VenueMap.zones` in Swift and `shatter_zone.c` in C
   (`test_zone_catalog`).
5. **The SOS origin zone** is the own check-in's zone or `0`. Never invent one.
6. **No fake data.** Mocks are silent.

## How to verify

```bash
# iOS (541 tests) – look for "✔ Test run with N tests … passed"; "Executed 0 tests" is normal
xcodebuild test -project ShatterDemo/ShatterDemo.xcodeproj -scheme ShatterDemo \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' CODE_SIGNING_ALLOWED=NO -only-testing:ShatterDemoTests
# watch (37 tests)
xcodebuild test -project ShatterDemo/ShatterDemo.xcodeproj -scheme ShatterDemoWatch \
  -destination 'platform=watchOS Simulator,name=Apple Watch SE 3 (44mm)' CODE_SIGNING_ALLOWED=NO
# firmware (88 tests)
cd firmware/shatter-node && ~/.platformio/penv/bin/pio test -e native
# flash (retry: esptool sometimes fails the first time; close any serial monitor first)
~/.platformio/penv/bin/pio run -e anchor  -t upload --upload-port /dev/cu.usbserial-0001   # A1 Bar
~/.platformio/penv/bin/pio run -e anchor2 -t upload --upload-port /dev/cu.usbserial-0001   # A2 Floor
~/.platformio/penv/bin/python tools/serial_capture.py 3 /dev/cu.usbserial-0001             # expect "zone=4 (Bar)"
```

Device builds need a signing team: put `DEVELOPMENT_TEAM` and `SHATTER_BUNDLE_ID_PREFIX` in the gitignored
`ShatterDemo/LocalSigning.xcconfig`, or pass them to `xcodebuild` with `-allowProvisioningUpdates`.

## Field-tested vs not

- **Works on devices (user confirmed):** zone from A1/A2, check-in sharing between phones through the boards,
  Friends, Station phone as an anchor (Pit A), Medic overview and Safety score.
- **Known gaps:** no CoreBluetooth state restoration; a Station phone does not store or relay check-ins
  (phone-to-phone exchange, phase C, not built); attendees do not relay check-ins (phase E); zone names cannot
  be renamed at runtime; the firmware README still mentions `VenueConfig`.

## Ideas proposed, not built

Boards react to an SOS (LED, buzzer, LCD "SOS in Bar"); staff broadcast messages through the mesh;
crowd warning per zone on the Medic map; response-time stat after an SOS; Safety score leaderboard and badges.
