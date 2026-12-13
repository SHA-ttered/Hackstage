# Zone Check-in UI Plan

Status: implemented Phases 1–6 (UI); radio layer pending. Agreed with the team on 2026-12-13. This plan covers the app UI and the shared logic behind it. The radio layer (BLE check-in packet format, mesh relay, firmware) needs its own plan; see "Not in this plan".

## What changes

ESP32 boards no longer measure where a person stands. They mark **zones**. Every person checks in to the closest anchor (an ESP32 or a phone) with `(time, zone, name)`. The check-in hops through the mesh to every anchor. **The newest time wins:** an anchor that holds a newer entry for that name rejects the older check-in and tells the sender to delete its stale entry. Attendees relay packets too, so the mesh reaches further.

## Decisions

| Topic | Decision |
|---|---|
| User id | The person's name: exactly 4 letters, typed on first open |
| Zone names | A fixed list (id + name, 16 characters or fewer for the ESP32 LCD), the same in the app and in the ESP32 flash. Renaming comes later |
| Zone choice | Works like Wi-Fi roaming: stay on the current anchor until another is clearly better (hysteresis) |
| Check-in timing | When the app opens, then on a regular schedule while it is open. An active SOS updates every 10 s |
| Age | A location never expires. Always show the last one with its age, never greyed out as "too old" |
| History | Only the newest zone is shown. No "moved from" |
| Attendee | Sees their own zone and their friends by zone (everyone is a friend in the demo) |
| Station | The anchor phone. Replaces the Steward role and shows everyone by zone |
| Medic | Sees everything: zone, then UWB arrow when close (no radar, decision 2026-12-13) |
| Venue layout | Built only on the Medic phone and used only for display. Stations and ESP32s know only zone names |
| Anchor radius | A planning aid only (Wi-Fi access-point style coverage). It never decides a zone |
| Old positioning | Delete it: trilateration, fingerprint, RSSI test, x/y map, replay listeners |

## Screens

### Attendee (USER edition, DEMO Attendee tab)
- **First open:** "Your name", a 4-letter field. Saved and changeable from the ⋯ menu (DEMO only).
- **SOS screen** (main):
  - "You're at the **Bar**" under the SOS button. Before the first check-in: "Finding your area…".
  - After an SOS: "SOS sent · Bar".
  - **Safety score** under the zone line: a green `shield.checkered` and "Safety score · 120", with the caption "Open the app to share where you are and earn points." (VoiceOver: "Safety score 120 points"). Hidden during an SOS (countdown and active) so it never competes with the SOS button. Rule (`Shared/SafetyScore.swift`): +10 when the app shares a **fresh** location (an own check-in made from a live anchor sighting, or the periodic push to the nearest heard board while the app is on screen), at most once every 5 minutes. Saved on the phone; Demo Reset sets it to 0. The number rolls to its new value (no animation with Reduce Motion).
- **Friends screen** (second page): names grouped by zone, e.g. "Bar · 3": "ANA · 12 s ago". Your own name is marked "You".
- Never shown: check-ins, rejections, relays, anchors, signal.
- **Watch:** "At the Bar" under "Help is on the way" during an SOS. The idle pages stay free of text.

### Station (replaces Steward)
- **First open:** "Which area is this phone?", a list of the fixed zones. "Change area" lives in the ⋯ menu.
- **Screen:**
  - the zone name, large
  - everyone by zone, with this station's zone first
  - a connection line: green "Connected to 3 stations" or orange "No other stations nearby", always text plus colour
  - "Keep this screen on" (the idle timer stays disabled)
- **SOS:** a red block at the top, "SOS · ANA · Bar". Red is used only for this.

### Medic (MEDIC edition, DEMO Medic tab)
- **SOS list card:** "**ANA** · Bar · SOS 2 min ago · Go".
- **SOS page:**
  - a small venue map with the victim's zone outlined and named
  - "Updated 8 s ago"
  - no radar. Until UWB connects: the full zone card and one plain line, "Go to the Bar. The arrow appears when you're close."
  - once UWB connects: the zone card shrinks to one line and the UWB arrow and distance fill the page
  - before the first check-in: "Area not known yet"
- **Venue overview (home, always, even with no SOS):** under the SOS cards (or "No emergencies"), a "Venue" section:
  - the venue map: each zone area labelled "Bar · 3" with up to 3 name chips and "+N"; anchors on their square, "A1"/"A2" for ESP32s and "S" for station phones, a filled green `#30D158` dot when online and a grey ring when silent (heard within 15 s by the anchor's zone), plus a text line "Anchors: A1 online · A2 silent";
  - zones with an active SOS are outlined in SOS red `#FF453A` and labelled "SOS" (red only for emergencies);
  - under the map, everyone by zone with ages ("ANNA · 2 min ago"); with no check-ins the map still shows zones and anchors and the list says "No one has checked in yet".
  - It replaced the ⋯ "Who's where" sheet (removed).
- **Stations (⋯):** replaces Listeners. Each station is online or silent, with its people count.
- **Venue setup (⋯, Medic only, stored on this phone):**
  1. **Size:** width × length in metres. Squares are 2 m.
  2. **Zones:** drag a rectangle that snaps to the grid, then pick its zone from the fixed list. Squares left empty are not part of the venue.
  3. **Anchors:**
     - Tap a square to place an ESP32 (1–3) or a station phone.
     - Radius slider: 2–15 m, 6 m by default, drawn as a circle.
     - Coverage: squares no anchor reaches are marked "Not covered", plus "Venue 88% covered".
     - Warnings: "Bar has no anchor", and "Anchor 1 is set to Bar but sits in Floor".
- **Radius default:** a crowd absorbs 2.4 GHz signals, and in the hall the signal stopped changing beyond a few metres. Keep anchors at most 10–12 m apart, with circles that just touch.

### DEMO edition and Simulator
- Tabs: Attendee / Station / Medic.
- No fake data: "Pretend I'm at…" and the Simulator replay were removed on 2026-12-13. Only the radio layer fills check-ins.
- Demo Reset clears the check-ins, the name and the station zone.

## Edge cases

| State | Attendee | Station | Medic |
|---|---|---|---|
| No check-in yet | "Finding your area…" | Person not listed | "Area not known yet", "Look around. The arrow appears when you're close." |
| Old location | Shown with its age | Shown with its age | Shown with its age |
| Older check-in rejected | Not shown | Not shown | Not shown (the newest wins) |
| Station offline | Not shown | Orange "No other stations nearby" | Stations: "Bar · silent 40 s" |
| Between two anchors | Current zone kept (roaming) | Listed in one zone | One zone |
| Clock ahead ("in the future") | "Just now" | "Just now" | "Updated just now" |
| Zone id not in the list | Not shown | Not listed | "Area not known yet" |
| Zone with no rectangle in the layout | Not affected | Not affected | Name shown, no map outline |

Colour rules: zones differ by label, never by hue alone. Fresh means a green `#30D158` dot plus text. Red is for SOS only.

## Shared logic to test first (Swift Testing)

1. `Zone` / `ZoneCatalog`: the fixed list, lookup by id, names of 16 characters or fewer.
2. `UserName`: exactly 4 letters, uppercased, and 4 bytes on the wire.
3. `CheckIn` + `CheckInStore`: newest wins, an older check-in is rejected and reported as stale, grouping by zone, counts.
4. `ZoneRoaming`: hysteresis between anchors.
5. `ZoneLocationPresentation`: headline, "Updated … ago", age clamped at zero, unknown zone, accessibility label.
6. `FriendsPresentation` / `StationPresentation`: sections by zone, own zone first, "You" marker, connection line.
7. `VenueLayout`: size in metres, a 2 m grid, rectangular zones that snap to the grid, anchors with radius, coverage percentage, warnings. Codable for local storage.

## Phases (tests first in each)

1. Shared logic above.
2. Medic: zone card, names on SOS cards, Who's where (now the home Venue overview), Stations panel.
3. Station role (replaces Steward), the attendee's first-open name screen, the Friends screen, the zone line, the DEMO tabs, the Simulator replay.
4. Venue setup editor (Medic).
5. Watch: "At the Bar" during an SOS.
6. Delete the old positioning code and update AGENTS.md.

## Not in this plan
- BLE check-in packet format, mesh relay, reject/delete messages, attendee relaying, firmware changes. The UI reads from `CheckInStore`, which the radio layer will fill. Until it exists, nothing fills it.
- Renaming zones in the app or over the air.
