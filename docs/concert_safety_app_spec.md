# Concert Safety & Crowd Ambient App — Living Architecture & Issue Log

> **Core Concept:** A smartwatch + companion phone app for concerts and festivals.
> - **Primary Purpose:** Crowd safety — fast SOS reporting from the wrist, zero-signal resilient crowd-relay location, and last-meter paramedic pinpointing.
> - **Secondary Purpose:** Crowd ambient & fan engagement — wrist-up watch visuals, haptic cues, FOH-driven setlist song saving, lyrics, and live crowd polls.
> - **Key UX Constraint:** Phones stay in pockets during the show; the smartwatch is the primary user-facing interface.

---

## 1. Safety & Location Architecture

### End-to-End Pipeline
1. **Trigger (Watch → Phone):** User holds SOS on the watch (choosing *"For me"* or *"For someone next to me"*). Watch wakes the paired phone in the pocket via Bluetooth (standalone cellular watch acts as fallback).
2. **BLE Distress Beacon (Phone):** Victim's (or reporter's) phone advertises a compact BLE packet (`[App_Service_UUID | Ephemeral_SOS_ID | Location/Anchors | Severity | Hop_Count | Timestamp]`).
3. **Crowd Mesh Relay & Coarse Positioning (~3–8m):**
   - Nearby phones in "Concert Mode" passively scan for `App_Service_UUID` in the background.
   - **Outdoors:** Multiple Hop-1 bystander phones report their GPS + direct BLE RSSI to the victim → backend computes an RSSI-weighted centroid.
   - **Indoors:** Venue perimeter/truss BLE anchors provide known `(x, y, z / floor_id)` coordinates → phones report anchor RSSI + **barometric altitude (`CMAltimeter`)** (calibrated to ground-floor pressure) → backend trilaterates onto the exact floor/tier of the 3D venue map.
   - **Zero-Signal Multi-Hop:** If Hop-1 phones have no cell/Wi-Fi, they forward a **fixed-size** relay packet (TTL 3–5 hops) outward until it hits any phone with signal or a venue BLE gateway.
4. **Local Crowd Haptic Alert (~3–5m):** Devices measuring a very strong direct BLE RSSI from the victim trigger a subtle watch haptic + message (*"Medical emergency nearby — please make space"*).
5. **Last-Meter Pinpointing (UWB / Nearby Interaction):**
   - When a paramedic's Responder App comes within ~10–20m, it connects to the victim's phone over BLE using a **venue-signed cryptographic token**.
   - Both devices exchange Apple `NIDiscoveryToken`s → Responder App switches to a **Find My–style 3D directional arrow + live distance** (`6.4m → 0.4m`; `NISession` provides a 3D `simd_float3(x, y, z)` vector, helping on sloped stadium tiers).
   - Non-UWB fallback: BLE RSSI "Hot/Cold" radar + optional audio/haptic chirp on the victim's device at <2m.

### Multi-Hop Packet Design (Fixed Size, No Growing Arrays)
Hop `n` does **not** carry the locations of hops `1..n-1`. Only **Hop 0 (victim)** and **Hop 1 (direct witnesses)** are physically near the incident; relaying intermediate hop locations wastes scarce BLE bytes and adds noise.

| Field | Size | Purpose |
| :--- | :--- | :--- |
| `SOS_ID` | 4 bytes | Ephemeral incident ID for deduplication & privacy |
| `Origin_Loc / Top_Anchors` | 9–11 bytes | Quantized GPS or top 2 venue anchor IDs + RSSI + **1-byte `z` / `floor_id`** (stamped at Hop 0/1) |
| `Severity / Mode` | 1 byte | Medical / Crush / Security / "For someone else" |
| `Hop_Count (TTL)` | 1 byte | Incremented each hop; dropped after max 4–5 hops |
| `Timestamp` | 2–4 bytes | Seconds since show start (expiry & ordering) |

---

## 2. False-Alarm Prevention

| Layer | Mechanism |
| :--- | :--- |
| **Trigger Friction (UX)** | 3-second press-and-hold with escalating haptics + 5-second cancel countdown before the beacon goes live. |
| **Quick Cancel** | Persistent *"False Alarm / I'm OK"* button on watch that broadcasts an `SOS_CANCEL` packet to clear responder screens. |
| **Triage & Corroboration** | Single-user alert = *Yellow (Unconfirmed)*; 2+ nearby SOS triggers or a bystander tapping *"Confirm emergency"* = *Red (Confirmed / Instant Dispatch)*. |
| **Accountability** | Tie sessions to ticket/device ID. Repeat pranksters are flagged on the dispatcher dashboard (*"Prior false alarm"*) rather than hard-blocked. |

---

## 3. Watch-Only Visuals, Haptics, Sync & Crowd Shapes

### Pre-Loaded "Show Pack" (Artwork & Scenes)
- **Never stream artwork live** during a show (BLE/ultrasound/congested cell cannot carry images).
- Before the concert (on Wi-Fi/cellular), the app downloads a **2–10 MB Show Pack** (transferred to the watch via `WatchConnectivity` `transferFile`) containing:
  - Small vector/WebP/Lottie artwork & artist motifs per song
  - Pre-defined color palettes, shape masks, and venue coordinate maps
- Live during the show, FOH only transmits **1–2 byte scene/artwork IDs** (`scene_id`, `color_id`, `start_timestamp`).

### Haptic Beat Sync
- **Avoid continuous beat buzzing:** Buzzing at 120 BPM for 2 hours drains watch battery rapidly, numbs the wrist, and drifts out of phase on live bands without click tracks.
- **Selective high-impact moments only:** Trigger haptics for chorus drops, 3-2-1 countdowns, wave cues, or short 8–16 bar climaxes (always with a user Haptics On/Off toggle).
- **Sync strategy:**
  - *Click-track / timecode shows (pop, EDM, arena tours):* Pre-bake beat maps per song in the Show Pack and trigger with `[song_id, start_timestamp]` (or send `[start_timestamp, bpm, duration_bars]`).
  - *Free-tempo live bands:* No fixed BPM (will drift); FOH manually triggers big impact cues only.

### Crowd Splitting & Shapes (Coldplay / PixMob Effect) — *[Status: Maybe / Future]*
- **Why pure Ultrasound can't project shapes:** Unlike PixMob's directional Infrared (IR) projectors, sound/ultrasound is omnidirectional and bounces off stadium walls—everyone hears the same cue.
- **Future Option — Global Cue + Local Coordinate Filtering:**
  - Broadcast **one** global cue (e.g., `EFFECT_HEART` or `WAVE_LEFT_TO_RIGHT @ timestamp`) and let each device filter locally using ticket `(Section, Row, Seat)` coordinates `(x, y, z)` (seated) or venue BLE Anchor `(x, y, z)` position (standing pit/tiers).

### Sync Delivery & Ultrasound Catch — *[Ultrasound: Future Consideration]*
- **No ShazamKit:** Live acoustics/crowd noise break acoustic fingerprinting.
- **FOH / Stage Staff Cues:** Lighting/stage staff (or DMX/MIDI/SMPTE timecode) emit tiny cue triggers.
- **The Catch with Ultrasound (for later consideration):**
  1. **Pocket muffling:** 18–20 kHz audio is heavily attenuated when phones are in jeans/jacket pockets or bags.
  2. **Watch mic battery & privacy:** Keeping the Apple Watch mic open for 2+ hours drains battery rapidly and displays the orange mic indicator.
  3. **PA speaker roll-off:** Many stadium PA systems roll off sharply above ~18 kHz, and sound engineers resist injecting high-frequency tones.
- **Recommended Production Hybrid:** Use **Venue BLE Beacons** (penetrate pockets, no mic permission, low power) + pre-loaded Show Packs as primary cue transport, with cellular/Wi-Fi fallback and optional ultrasound only if PA-tested.

### Watch UX Design ("Hands-Up Moments + Haptic Rhythm")
- **Wrist Down (AOD):** Dark, minimal, battery-safe UI — current song title, thin ambient color ring, discreet SOS indicator. Does not fight watchOS AOD throttling.
- **Wrist Up (60 Hz Full Brightness):** Instant transition to vibrant crowd color floods, pre-loaded artwork, or wave patterns synced to the FOH cue.
- **1-Tap Micro-Interactions:**
  - One-tap **Add Current Song** to Spotify / Apple Music library.
  - **Fast Crowd Polls** (2 large tap targets on watch, live results on venue screens).
  - Always-accessible **SOS** hold trigger from any screen.
- **Finding Friends \*** *(To be explored)*: Locate friends inside the crowd/venue.

---

## 4. Master Log: Issues Encountered & Proposed Fixes

| Area | Issue / Constraint | Proposed Fix / Mitigation | Status |
| :--- | :--- | :--- | :--- |
| **Watch Hardware / OS** | watchOS throttles 3rd-party apps in Always-On Display (AOD) to ~1 update/min and heavily dims the screen. | Embrace wrist-down minimal AOD; trigger bright 60 Hz visuals on wrist-raise + use Taptic Engine haptics. Never abuse `HKWorkoutSession` (App Store rejection risk). | Resolved |
| **Crowd Visuals UX** | Attendees won't hold their phones in their hands all concert. | Keep phones in pockets as background compute/radio hubs; keep all user interaction and ambient visuals on the watch. | Resolved |
| **Networking** | Venue Wi-Fi blocks/throttles UDP broadcast/multicast (client isolation) and requires captive portal login; Apple Watch routes traffic through iPhone anyway. | Abandon Wi-Fi broadcast. Use pre-loaded show scripts + tiny clock-synced FOH triggers via cellular, venue BLE beacons, or ultrasonic audio watermarks. | Resolved |
| **Song Detection** | ShazamKit fails frequently on live performances due to crowd noise and acoustics. | Drive setlist/song-save features via direct FOH/stage-staff cues (or lighting/timecode integration). | Resolved |
| **Safety / Location** | Apple's Find My network is closed to 3rd-party apps; standard GPS fails indoors and drifts 5–15m outdoors. | Build an in-app BLE Distress Beacon + Crowd Mesh Relay (with venue BLE anchors indoors) + Apple Nearby Interaction (UWB) for last-meter medic guidance. | In Progress |
| **Crowd Visual Alert** | Broadcasting an emergency light-up to the whole stadium would be useless to paramedics. | Restrict nearby alerts to direct short-range BLE RSSI (~3–5m) and use **watch haptics** (*"Make space"*) instead of phone lights. | Resolved |
| **Multi-Hop Payload** | BLE advertising packets are tiny (~31 bytes); appending every hop's location won't fit and adds noise. | Use a fixed-size packet carrying only Hop 0/1 location/anchors + incremented `Hop_Count` (TTL 3–5). | Resolved |
| **RF Physics** | Human bodies (water) heavily attenuate BLE (2.4 GHz) and UWB (6.5–8 GHz), shrinking UWB range to ~8–15m in dense pits. | Coach medics to hold Responder iPhone above shoulder height; fall back to BLE RSSI Hot/Cold radar + short-range audio/haptic chirp. | Open (Needs Field Testing) |
| **iOS Background BLE** | Locked iPhones move custom BLE Service UUIDs into Apple's proprietary overflow area, which Android can't parse without connecting. | Design dual-path relaying (iOS↔iOS + Android↔Android + venue BLE gateways) and test background wake behavior thoroughly. | Open |
| **Privacy / Security** | Malicious users in the crowd could try to use UWB to track other attendees. | Use rotating ephemeral `SOS_ID`s and require a **venue-signed cryptographic token** before accepting any UWB handshake. | Resolved |
| **Product / Distribution** | Both safety mesh and crowd visuals require high crowd adoption (cold-start problem) + venue dispatch integration & liability handling. | Pursue B2B2C distribution (festivals, promoters, ticketing apps) bundled with a venue Medical/Security Command Dashboard. | Open |
| **Live Artwork** | Cannot stream images/animations live over BLE, ultrasound, or congested cellular networks. | Pre-download a 2–10 MB "Show Pack" before the concert (cached on watch via `WatchConnectivity`); trigger live via 1–2 byte `scene_id`. | Resolved |
| **Haptic Beat Sync** | Continuous 120 BPM haptics kill watch battery, numb wrists, and drift on live bands without click tracks. | Use haptics only for big moments (drops, countdowns, waves) with a user toggle; use pre-baked beat maps for click-track shows and manual FOH hits for free-tempo bands. | Resolved |
| **Crowd Shapes (Coldplay Effect)** | Ultrasound is omnidirectional and cannot project directional beams/shapes like PixMob IR projectors. | Broadcast one global cue + filter locally via ticket `(Section, Row, Seat)` or BLE Anchor `(x, y)` position. | Maybe / Later |
| **Ultrasound + Pockets** | 18–20 kHz ultrasound is muffled in pockets, stadium PAs often roll off above 18 kHz, and open watch mics drain watch battery. | Use **Venue BLE Beacons** (pocket-friendly, no mic) as primary offline transport; revisit ultrasound only with PA testing. | Later Consideration |
| **Xcode / UWB Setup** | `NearbyInteraction` does not work on Simulator (requires iPhone 11+, non-SE), and `MultipeerConnectivity` + UWB silently fail without specific `Info.plist` keys. | Test on physical UWB iPhones early; declare `NSNearbyInteractionUsageDescription`, `NSLocalNetworkUsageDescription`, and `NSBonjourServices` in `Info.plist`. | Resolved |
| **AOD Watch Haptics** | Standard `WKInterfaceDevice.current().play(_:)` is **blocked** by watchOS when the wrist is down (AOD / inactive). `WKExtendedRuntimeSession` works for prototypes but is restricted by App Store Review categories. | **Wrist down (AOD):** Use `UNUserNotificationCenter` local notifications for Nearby SOS alerts & Crowd Polls (100% App Store–safe, guaranteed buzz). **Wrist up (Active):** Use `WKInterfaceDevice.current().play(_:)` for zero-latency music/SOS haptics. *(For hackathon demos, `WKExtendedRuntimeSession` can also be used.)* | Resolved |
| **Multi-Floor Stadiums (Z-Axis)** | Stadiums have multiple tiers/levels; 2D `(x, y)` fails vertically and BLE signals bleed between open tiers. | Tag venue BLE anchors with `(x, y, z / floor_id)`, fuse with the phone/watch **barometric altimeter (`CMAltimeter`)** calibrated to ground-floor pressure (accurate to ~0.3–1m vertically), add a 1-byte `floor_id/z` to the SOS packet, and leverage UWB's 3D `simd_float3` vector on sloped rows. | Resolved |

---

## 5. Hackathon MVP Scope & Demo Plan

> **Goal:** Deliver a reliable, zero-laptop-juggling prototype using **1 Apple Watch + 2 iPhones (Attendee + Medic)**, with FOH show cues scripted/automated so the demo fits any presentation length.

### Feature Triage

| Priority | Feature | Hackathon Implementation |
| :--- | :--- | :--- |
| **MUST BUILD** | **Watch SOS Trigger + False-Alarm Guard** | 3s press-and-hold with haptic countdown + 5s cancel window + *"For me / For someone else"* toggle + *"I'm OK"* cancel. |
| **MUST BUILD** | **Scripted FOH Show Mode (No Live Laptop Needed)** | Automated timeline script (or in-app "Demo Show" timer) that fires pre-loaded Show Pack songs, color/artwork scenes, and a selective haptic drop automatically—no manual FOH clicking on stage. |
| **MUST BUILD** | **Medic iPhone Alert + UWB Precision Finder** | Medic iPhone receives the SOS alert directly (showing a venue floorplan pin + Yellow/Red status) and transitions straight into real **Apple Nearby Interaction (`NearbyInteraction` + `MultipeerConnectivity`)** live distance & directional arrow. *(Biggest live demo "wow" factor!)* |
| **MUST BUILD** | **Pre-Loaded Show Pack + Watch Visuals** | Bundle 3–4 songs + small artwork/colors directly inside the Watch/iOS app. Watch updates visuals + optional haptic drop on scripted cues. |
| **NICE TO HAVE** | **1-Tap Save Song & Live Crowd Poll** | Watch 1-tap "Save Current Song" (local saved list/toast, or Spotify API if time permits) + 2-button poll triggered by the scripted show timeline. |
| **NICE TO HAVE** | **Nearby Watch Haptic Alert** | If you have a 2nd Watch/Phone, trigger the *"Medical alert nearby — make space"* alert when SOS fires. |
| **CUT / SLIDES ONLY** | **Separate Laptop FOH/Medic Web Dashboard** | Skip building a full web app for the hackathon; show the Medic view on the Medic iPhone (and optionally show a mocked/scripted venue dashboard mockup on slides). |
| **CUT / SLIDES ONLY** | **Multi-Hop BLE Mesh & iOS Background Overflow** | Too fragile to debug in 24–48h. Explain architecture in pitch deck. |
| **CUT / SLIDES ONLY** | **Physical BLE Anchor Trilateration** | Simulate the coarse venue map pin on the Medic iPhone; let real UWB prove last-meter accuracy live. |
| **CUT / SLIDES ONLY** | **Ultrasound Cueing & Crowd Shapes** | Mention as future stadium-scale transport & effects. |
| **CUT / SLIDES ONLY** | **Android / Wear OS** | Stick to iOS + watchOS for speed and clean iPhone-to-iPhone UWB. |

---

## 6. Hackathon Technical Stack & Architecture (Native SwiftUI)

### Language Choice: **Swift (SwiftUI)** for Hackathon; **KMP** Viable for Production
- **How Kotlin works on Apple Watch:** Core **Kotlin Multiplatform (KMP)** *does* compile to watchOS (`watchosArm64`, `watchosDeviceArm64`, `watchosSimulatorArm64`) as an `.xcframework` for **shared business logic** (models, SOS state machine, packet encoding). However, **Compose Multiplatform does not support watchOS UI**, so Apple Watch screens must still be written in **SwiftUI**, and Apple hardware APIs (`NearbyInteraction`, `WatchConnectivity`, `MultipeerConnectivity`) are Swift-first.
- **Why pure Swift for the hackathon:** In a 24–48h hackathon with only Apple hardware, ~85% of the work is UI + Apple hardware frameworks—skipping KMP/Gradle/XCFramework setup saves hours. *(For production with Android + Wear OS later, KMP "Shared Brain, Native Faces" is a strong fit.)*

### Single-Project, Zero-Server Architecture (Scales Automatically With Extra Devices)
Build **1 Xcode project** with **2 targets** (`iOS` + `watchOS`) and install the same app on every iPhone using a built-in **Role Switcher** (`Attendee` / `Medic` / `Bystander`):

1. **Peer Transport (`MultipeerConnectivity`):**
   - Connects all iPhones over local P2P Wi-Fi + Bluetooth with **zero backend server and zero internet dependency** (immune to bad hackathon Wi-Fi).
   - Carries 3 tiny Codable JSON message types: `ShowCue`, `SOSAlert` (with `SOSCancel` & `SOSConfirm`), and `NIDiscoveryToken` (for UWB handshake).
2. **iOS App (Role-Based):**
   - **Attendee Role:** Runs (or receives) the Scripted Show Timeline → forwards `ShowCue` to paired Apple Watch via `WatchConnectivity`. When Watch triggers SOS, broadcasts `SOSAlert` to all peers and starts `NISession` (UWB) to exchange tokens with the Medic.
   - **Medic Role:** Listens for `SOSAlert` → shows Venue Floorplan Pin + Yellow/Red status → auto-exchanges `NIDiscoveryToken` → displays **live UWB distance + directional arrow**.
   - **Bystander Role (if 3+ iPhones available):** Receives `SOSAlert` → triggers *"Medical emergency nearby — make space"* alert + **"Confirm Emergency"** button (upgrades Medic screen from Yellow → Red live!).
3. **watchOS Companion App (SwiftUI):**
   - **Concert Face:** Dark minimal AOD when wrist down (`isLuminanceReduced`); bright 60 Hz Show Pack color/artwork when wrist up; current song + 1-tap **Save Song** + persistent **SOS** corner button.
   - **SOS Flow:** 3s hold ring + escalating haptics → *"For me / Someone else"* → 5s cancel countdown → active state with *"I'm OK"* cancel.
   - **Overlays:** 2-button Crowd Poll sheet & Nearby Emergency haptic alert.
