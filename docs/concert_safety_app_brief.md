# Concert Safety & Crowd Ambient App — System & Hackathon Brief

> **Core Concept:** A smartwatch-first safety & crowd-ambient companion app for concerts and festivals. Phones stay in pockets as radio/compute hubs; the smartwatch is the primary interface.

---

## 1. System Features

### Primary: Crowd Safety & Pinpoint Rescue
- **Wrist-First SOS Trigger:** 3-second press-and-hold with escalating haptics + 5-second cancel countdown, *"For me / For someone next to me"* mode, and an *"I'm OK"* cancel broadcast.
- **False-Alarm Triage:** Single trigger = *Yellow (Unconfirmed)*; 2+ nearby triggers or bystander confirmation = *Red (Confirmed / Instant Dispatch)*.
- **Zero-Signal Crowd Mesh Relay:** Fixed-size (~20–24 byte) BLE distress packets (`SOS_ID`, `Origin_Loc/Anchors + floor_id`, `Severity`, `Hop_Count`, `Timestamp`) hop outward (TTL 4–5) through pocketed phones until hitting cellular signal or a venue BLE gateway.
- **3D Coarse Positioning (`x, y, z`):**
  - *Outdoors:* RSSI-weighted centroid of Hop-1 bystander GPS fixes.
  - *Indoors / Multi-Tier Stadiums:* Venue BLE anchors `(x, y, z / floor_id)` fused with phone/watch barometric altitude (`CMAltimeter`) to separate floors/tiers cleanly.
- **Nearby Bystander Haptic Alert:** Phones within ~3–5m (strong direct BLE RSSI) trigger a subtle Watch local notification (*"Medical emergency nearby — make space"*).
- **Last-Meter Paramedic Pinpointing:** Authorised responders (verified via venue-signed cryptographic token) initiate an Apple **UWB (`NearbyInteraction`)** handshake over BLE to get a Find My–style 3D directional arrow and live distance (`6.4m → 0.4m`), with BLE RSSI Hot/Cold fallback.

### Secondary: Crowd Ambient & Fan Engagement
- **Pre-Loaded "Show Pack":** Before the show, the app downloads a 2–10 MB pack (colors, small vector/WebP artwork, song metadata, beat maps) to the Watch; live FOH cues only send 1–2 byte `scene_id` triggers.
- **AOD-Aware Watch Visuals:** Minimal dark face when wrist is down (respecting watchOS AOD ~1/min throttle); instant 60 Hz full-brightness colors/artwork when wrist is raised.
- **Selective Haptic Drops:** Taptic Engine cues for big chorus drops, countdowns, and waves (avoiding continuous BPM buzzing to save battery and prevent drift).
- **1-Tap Fan Micro-Interactions:** FOH-cued 1-tap *"Add Current Song"* to Spotify/Apple Music and 2-button live crowd polls.
- *(Future / Maybe)*: Crowd splitting & shapes via global cues filtered locally by ticket `(Section, Row, Seat)` or BLE anchor `(x, y, z)`; ultrasonic sync (pending pocket-muffling & PA roll-off testing).
- **Finding Friends \*** *(To be explored)*: Locate friends inside the crowd/venue.

---

## 2. Brief Implementation Strategy (Production)

| Layer | Approach |
| :--- | :--- |
| **Client Stack** | **KMP ("Shared Brain, Native Faces")** for iOS + Android + Apple Watch + Wear OS: shared Kotlin core (SOS state machine, packet codec, Show Pack logic) + native **SwiftUI** (watchOS/iOS) and **Jetpack Compose** (Wear OS/Android). |
| **Watch ↔ Phone** | `WatchConnectivity` (`transferFile` for Show Packs; `sendMessage` with future execution timestamps to eliminate Bluetooth jitter; `UNUserNotificationCenter` for AOD haptics). |
| **Crowd Sync (FOH)** | Stage/FOH lighting/timecode cues broadcast via **Venue BLE Beacons** (pocket-friendly, no mic needed) + cellular/Wi-Fi fallback. |
| **Safety Transport** | Background BLE advertising/scanning (`App_Service_UUID`) with dual-path iOS↔iOS / Android↔Android relaying + venue BLE gateways + `CMAltimeter` + `NearbyInteraction` (UWB). |
| **Distribution** | B2B2C partnerships with festivals, promoters, and ticketing apps, paired with a Venue Medical/Security Command Dashboard. |

---

## 3. Hackathon MVP Strategy

> **Hardware:** 1 Apple Watch + 2 UWB-capable iPhones (iPhone 11+, non-SE) minimum — no laptop needed on stage.  
> **Stack:** **100% Native Swift / SwiftUI** (1 Xcode project, `iOS` + `watchOS` targets) to avoid KMP/Gradle overhead and access `NearbyInteraction`, `WatchConnectivity`, and `MultipeerConnectivity` directly.

### Zero-Server Role-Switcher Architecture
Install the same app on every iPhone with a built-in **Role Switcher** (`Attendee` / `Medic` / `Bystander`) connected over **`MultipeerConnectivity`** (local P2P Wi-Fi + BLE, immune to bad venue Wi-Fi):

1. **Must Build (Core Live Demo):**
   - **Watch SOS + False-Alarm Guard:** 3s hold ring with haptics, *"For me / Someone else"*, 5s cancel countdown, and *"I'm OK"* cancel.
   - **Scripted FOH Show Mode:** Automated in-app timeline firing pre-loaded Show Pack songs, Watch color/artwork scenes, and a haptic drop (fits any pitch length).
   - **Medic iPhone Alert + Live UWB Finder:** Receives `SOSAlert` → shows simulated venue floorplan pin + Yellow/Red status → auto-exchanges `NIDiscoveryToken` → displays **live UWB distance + directional arrow**.
2. **Nice to Have (If Time Permits):**
   - Watch 1-tap *"Save Current Song"* + 2-button crowd poll.
   - 3rd+ iPhone in `Bystander` role showing *"Make space"* alert + *"Confirm Emergency"* button (live Yellow → Red upgrade).
3. **Cut (Pitch Slides Only):**
   - Separate laptop FOH/Medic web dashboard, multi-hop BLE background mesh, physical BLE anchor trilateration, ultrasound sync, crowd shapes, and Android/Wear OS.

### Day-1 Technical Checklist
- Test `NearbyInteraction` on **physical UWB iPhones** early (does not work in Simulator).
- Add required `Info.plist` keys immediately: `NSNearbyInteractionUsageDescription`, `NSLocalNetworkUsageDescription`, and `NSBonjourServices`.
