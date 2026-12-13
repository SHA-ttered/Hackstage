# Zone Check-in Radio Plan

Status: agreed on 2026-12-13. Phases A and B-lite are built (2026-12-13), waiting for the device test. It follows `docs/zone_checkin_ui_plan.md`, whose screens are built.

## Decisions

| Topic | Decision |
|---|---|
| Boards | A1 = Bar (zone 4, LCD, env `anchor`), A2 = Floor (zone 3, env `anchor2`). Zone in flash (`-DNODE_ZONE_ID`), catalog in `lib/shatter_proto/src/shatter_zone.c` = Swift `ZoneCatalog` |
| Attendee zone | The zone of the closest anchor (smoothed RSSI → `ZoneRoaming`, 6 dB / 3 s). Only while the app is open; when locked, the last zone is kept |
| SOS zone | `originZone` = own check-in zone, or 0 (unknown). Never a default |
| SOS refresh | Re-stamp the check-in time only if an anchor was heard in the last 15 s |
| Scale | 1 attendee for the demo |
| Relaying | ESP32s and phones both store and relay check-ins (phases C–E) |
| Names | No collision handling. No SOS↔name link needed ("we help anyone") |
| Stations out of range | May show "silent" |
| Stale entry | "Delete" means replace with the newer entry |

## Wire format (shared by Swift and C, golden vectors in `firmware/shatter-node/test/golden_vectors.md`)

The ESP32 main advert (Flags, node service UUID, name "SHN-A1") is unchanged. The scan response carries manufacturer data with company `FF FF`, and the magic byte tells the two formats apart:
- `0x53` = the existing `NodeAdvertisement` (16-byte `ObservationRecord`). Unchanged, no longer read by the app. It is sent only while an SOS is being heard, for the tools.
- `0x5A` = **ZoneFrame**: `[FF FF][5A][ver 01][kind][anchorID][zoneID][seq][16-byte body]` (24 bytes of manufacturer data).
  - kind 1 = **Beacon**: body `[0] anchorKind (2 = ESP32)`, the rest 0 for now.
  - kind 2 = **CheckIn** (phase C/D): body = one CheckInRecord.

CheckInRecord (16 bytes, little-endian, phase C): `[0-3] name A–Z · [4] zoneID · [5-8] seconds since SOSPacket.epoch · [9-12] sosID or 0 · [13] hopCount (max 8) · [14] anchorID · [15] 0`. A tie (same name and time) goes to the higher zoneID, then the higher sosID.

Station phones advertise the service UUID `6E5A02zz-5C7B-4D2A-9E61-3A8F0B2C4D10` (zz = zone id). Hearing it is the station's heartbeat.

## Phases
- **A. Wire formats (done):** ZoneFrame (Beacon) codec, both sides, golden vectors.
- **B-lite (done, device test pending):**
  - ESP32 Beacon in the scan response (0x53 only while an SOS is heard).
  - iOS `AnchorScannerService` + `AnchorTracker` → `ZoneRoaming` → `select(zone:)` + `checkInOwn` (time rounded to whole seconds), attendee in the foreground only.
  - Medic and stations: the beacon counts as a heartbeat (`stationHeard`).
  - Save the own check-in. The Medic/relay zone is never the default 2.
  - Device demo: open the app near A1 and see "You're at the Bar". Send an SOS and the Medic shows "Bar".
- **B-rest:** station phones advertise their zone UUID (needs one shared peripheral manager, SOS_ORIGIN first).
- **C:** check-ins between phones (GATT `checkInService`: inbox / reply / table, `ownCheckIn` on SOS_ORIGIN). Who's where and Friends fill.
- **D (done 2026-12-13, device test pending):** ESP32 store and forward: connectable advert, GATT `checkInService` 6E5A0004 with write-only `checkInInbox` 6E5A0105, table of 32, CheckIn frames (kind 2), board-to-board merge; iOS `CheckInRecord`, receive in `AnchorScannerService`, `CheckInPusher` (zone change, app active, every 30 s, SOS refresh). Phone-to-phone GATT (C) is not built; the boards carry everything.
- **E:** attendee relaying. **F:** hardening and field test.

## Known iOS limits
- A locked phone can't measure anchors.
- ESP32s can't hear a locked phone's SOS (it is in the overflow area).
- iPhones can't broadcast manufacturer data, so phone-to-phone exchange needs GATT.
- Only a foreground scanner gets live RSSI.
