# Shatter Demo — Hackathon Implementation Plan (Service-Based + CoreBluetooth)

> **Pitch:** *"Find My for people in a crowd."*
> **Pattern:** **Service-Driven Reactive UI** (`AppCoordinator` + `ObservableObject` Services + Apple Delegates).
> **Stack:** 100% native Swift / SwiftUI: 1 Xcode project with an `iOS` target, a `watchOS` target and a `Shared/` folder. 0 external dependencies; works with a free personal Apple ID.
> **Basis:** [hackathon_architecture.md](hackathon_architecture.md) and [architecture.html](architecture.html). This document keeps that architecture and adds the build plan: SOS flow rules, relay and merge rules, a 24h build order, testing, risks, the demo script and the team split.

---

## 1. Core Architectural Decisions

| Area | Decision | Why |
| :--- | :--- | :--- |
| **Design Pattern** | **Service-Based Reactive UI** (`AppCoordinator` + `ObservableObject` Services) | Flat, idiomatic SwiftUI with no Redux or SPM boilerplate. Services own the Apple hardware delegates and publish `@Published` state. `AppCoordinator` wires them together with no circular dependencies. The few rules worth unit-testing (packet codec, relay, merge) are plain `static` functions in `Shared/`, not a reducer framework. |
| **Transport** | **CoreBluetooth (BLE beacon + GATT relay).** `MultipeerConnectivity` is dropped. | Multipeer disconnects when the iPhone locks. CoreBluetooth with `bluetooth-peripheral` keeps advertising and serving GATT reads while the Attendee iPhone stays **locked in a pocket**. No server, Wi-Fi or cell is needed for the safety path. |
| **Roles** | **`Attendee`**, **`Steward`** (foreground finder/relay), **`Medic`** | iOS moves background BLE UUIDs into Apple's overflow area, which only foreground scanners discover reliably. A screen-on **Steward** phone relays from the Attendee to the Medic. Venue receivers do the same job in production. |
| **SOS Trigger & Triage** | **Watch and iPhone** (3s hold → 5s stop window → immediately **Red**). One SOS type (no "for me / for someone else"). `"I'm OK"` cancel works from either device. | Keeps the 24h demo crisp, supports attendees without a watch, and shows false-alarm prevention live. No Yellow state, no bystander confirmation. |
| **Medic Actions** | **None in the MVP** (no acknowledge or resolve) | An incident clears only on the attendee's `"I'm OK"` or a Demo Reset. |
| **Last-Meter Pinpointing** | **BLE RSSI hot/cold radar** (works locked), then **UWB arrow + distance** (`NearbyInteraction`) after 1 tap | Peer-to-peer `NISession` suspends when the phone locks. The Medic writes `medicToken` over GATT (within ~10m), the Attendee gets a standard local notification, taps it, and the live UWB arrow starts (`6.4m → 0.4m`). |
| **Watch UX** | **Apple Fitness/Workout-style 2D paging** (`ConcertTabView`) | Starts on a vertical `TabView` (`.verticalPage`). **Tab 1** is buttonless full-screen visuals and artwork. **Tab 2** is Now Playing + 1-tap Save Song. Swipe left to reveal `SOSHoldView`. |
| **Watch Limits** | The **paired iPhone is always the BLE beacon** | watchOS can't advertise as a BLE peripheral. Optional **Spike F** tests the watch as a UWB target (foreground only, distance only). |
| **Show Sync & Presentation** | Local `ShowTimelineEngine` + optional `PresentationBridgeService` (HTML Coldplay deck) | The offline HTML deck on the projector sends ShowCues over a hotspot WebSocket, with a timestamp-matched 1-tap fallback (see [hackathon_presentation_plan.md](hackathon_presentation_plan.md)). The show runs **Attendee phone → its own watch** only; there's no cross-phone show sync. |
| **Save Song** | Local list (`UserDefaults` + toast) | `MusicKit` needs a paid $99 Apple Developer account. Local persistence works offline and on a free Apple ID. |
| **Watch on Screen** | **Document camera** | The audience sees the real wrist; Watch Mirroring would tie up the Attendee phone screen. |
| **Hardware** | 1 Apple Watch + **3 iPhones** (Attendee, Steward, Medic), **all iPhone 11 or later** | Every phone has UWB. Direction support still gets checked per model in hour 0. |
| **Team** | **6 people, 4 MacBooks** | 4 coders, plus 1 person on content and QA and 1 on pitch and demo (see §12). |

---

## 2. Project Layout (1 Xcode Project, 2 Targets, 1 `Shared/` Folder)

```text
ShatterDemo/
├── Shared/                              # Target Membership: iOS + watchOS (+ ShatterDemoTests)
│   ├── Models.swift                     # AppRole, SOSState, SOSPacket (16B codec), ShowCue, Incident, WatchMessage
│   ├── RelayRules.swift                 # Pure static funcs: shouldRelay, stamped(packet), merge(incidents, report)
│   ├── GATTProfile.swift                # BLE Service & Characteristic UUID constants
│   └── ShowPackData.swift               # Bundled 3-4 song Show Pack + Coldplay video cue timestamps
├── iOS/
│   ├── App/
│   │   ├── ShatterDemoApp.swift         # @main entry point, injects AppCoordinator & Services
│   │   └── AppCoordinator.swift         # @MainActor ObservableObject central router & state owner
│   ├── Services/
│   │   ├── SOSBeaconService.swift       # CBPeripheralManager (locked-phone Attendee beacon)
│   │   ├── StewardRelayService.swift    # CBCentralManager + CBPeripheralManager (foreground Steward relay)
│   │   ├── MedicScannerService.swift    # CBCentralManager (Medic scanner, EMA RSSI radar, GATT token swap)
│   │   ├── UWBFinderService.swift       # NISession (UWB distance + simd_float3 direction)
│   │   ├── WatchSyncService.swift       # WCSession (wakes locked phone on Watch SOS, syncs ShowCues)
│   │   ├── ShowTimelineEngine.swift     # Scripted local Show Pack timer + manual demo controls
│   │   ├── PresentationBridgeService.swift # Optional URLSessionWebSocketTask for HTML deck sync
│   │   └── MockRadioData.swift          # Scripted incidents / RSSI / UWB readings for Simulator & Previews
│   ├── Views/
│   │   ├── RootView.swift               # Role Switcher (Attendee / Steward / Medic) + Status & Demo Reset
│   │   ├── AttendeeView.swift           # PhoneSOSButton, Show Mode controls, Saved Songs list
│   │   ├── StewardView.swift            # Screen-on Steward UI ("Relayed SOS · hop 1", Zone, RSSI)
│   │   ├── MedicView.swift              # Floorplan Canvas, Red pin, Relay-Only Mode toggle
│   │   ├── RadarView.swift              # BLE RSSI Hot/Cold meter (works while Attendee phone is locked)
│   │   └── UWBCompassView.swift         # Find My-style UWB directional arrow + live distance
│   ├── Intents/
│   │   └── ConcertSOSIntent.swift       # (Nice-to-have) AppIntent → Action button / Control Center → SOS hold screen
│   └── Info.plist
├── watchOS/
│   ├── Services/
│   │   ├── WatchConnectivityManager.swift # WCSession (Watch-side ObservableObject hub)
│   │   ├── HapticService.swift          # WKInterfaceDevice Taptic Engine + AOD local notifications
│   │   └── WatchUWBResponder.swift      # (Spike F only) Watch-side NISession as UWB target
│   └── Views/
│       ├── ConcertTabView.swift         # Horizontal TabView (Left: SOSHoldView | Right: Vertical TabView)
│       ├── AmbientVisualPage.swift      # Tab 1: 100% buttonless full-screen visuals (AOD vs 60 Hz)
│       ├── NowPlayingPage.swift         # Tab 2: Song title, artist, 1-tap Save to Library
│       ├── SOSHoldView.swift            # Left page: 3s hold ring -> 5s cancel -> Active Red + "I'm OK"
│       └── PollSheetView.swift          # (Nice-to-have) 2-button live crowd poll
└── ShatterDemoTests/                    # Swift Testing unit tests over Shared/ (no radios needed)
    ├── SOSPacketTests.swift
    ├── RelayRulesTests.swift
    ├── SOSFlowTests.swift
    └── ShowTimelineTests.swift
```

- Use Xcode 16 **synchronized folders**. New files then don't touch `project.pbxproj`, which keeps merge conflicts down with 4 coders. One person (D) owns target and build-setting changes.
- `Shared/` imports **Foundation only**. UUIDs are `String`s, wrapped in `CBUUID` inside the iOS services; NI tokens travel as `Data`.

---

## 3. Service & Radio Interaction Diagram

```text
[Laptop HTML Deck] --(Optional WS)--> [PresentationBridgeService]
                                                 |
                                                 v
[ShowTimelineEngine] -------------------> [AppCoordinator] <------> [WatchSyncService] <==(WCSession)==> [WatchConnectivityManager]
                                           |            |                                                   |          |          ^
                           (Start/Cancel)  |            | (On medicToken -> Local Notif -> Tap)             v          v          |
                                           v            v                                        [ConcertTabView] [HapticSvc] [SOSHoldView]
[Attendee iPhone - LOCKED]      [SOSBeaconService]  [UWBFinderService]
                                    |         ^             ^
           (BLE: SOS_ORIGIN + 16B)  |         |             |
                                    v         | (GATT       | (Direct UWB Radio:
[Steward iPhone - FOREGROUND] [StewardRelay]  |  Token      |  distance + simd_float3)
                                    |         |  Swap &     |
           (BLE: SOS_RELAY + 16B)   |         |  Radar)     |
                                    v         v             v
[Medic iPhone - PROJECTED]    [MedicScannerService] --> [UWBFinderService]
                                 |          |                  |
                                 v          v                  v
                            [MedicView] [RadarView]    [UWBCompassView]
```

### 3.1 End-to-End SOS Flow
1. **Trigger (0–8s).** The user holds SOS for 3s, then the 5s stop window runs, on the **watch** (`SOSHoldView`) or the **phone** (`PhoneSOSButton`).
   - From the watch: `WatchConnectivityManager` sends `sosTriggered`, which wakes the locked iPhone in the background through `WatchSyncService`.
   - From the phone: `AppCoordinator` triggers it locally and mirrors the state to the watch.
   - `AppCoordinator` **owns the active incident**; both UIs mirror it.
2. **Beacon.** `SOSBeaconService` advertises `SOS_ORIGIN` and serves the 16-byte `packet`. iOS doesn't allow a payload in the advertisement, so the advertisement is only a flag and finders read the data over GATT.
3. **Find + relay (about 1–3s).** `StewardRelayService` hears `SOS_ORIGIN`, waits a random 0–500ms, connects, reads `packet` and disconnects. It then applies `RelayRules`: dedupe by `sosID`, stamp `finderZone`/`finderRSSI` once, `hopCount + 1`, and drop above `maxHops = 4`. Finally it re-advertises the packet as `SOS_RELAY`.
4. **Medic (about 10–15s after the hold started).** `MedicScannerService` scans `SOS_RELAY` (plus `SOS_ORIGIN` unless **Relay-Only** is on). Merged reports produce a Red pin: *"near Steward · Zone Pit B · hop 1"*.
5. **Last meters.**
   - **Radar:** with `RadarView` open, the Medic scans `SOS_ORIGIN` with `AllowDuplicates` and EMA smoothing. This works while the Attendee phone is locked.
   - **UWB:** within about 10m, the Medic connects, writes `medicToken` and reads `niToken`. The Attendee phone receives the write in the background and posts *"Medic is close — tap"*, which mirrors to the watch. On tap, the app comes to the foreground, `UWBFinderService` ranges, and `UWBCompassView` shows the arrow.
   - If nobody taps, the Medic finishes with the radar.
6. **Cancel.** `"I'm OK"` on either device sets `status = cancelled` and sends a GATT notify. Stewards re-advertise the cancelled packet, the Medic shows *"Cancelled by attendee"*, and the beacon stops after 30s.

### 3.2 What Works With the Attendee Phone Locked
| Piece | Locked? | How |
| :--- | :--- | :--- |
| Watch → phone SOS | ✅ | `WCSession.sendMessage` wakes the iOS app in the background |
| Beacon + Steward reads it | ✅ | `bluetooth-peripheral` background mode (advertise UUID + serve GATT) |
| Relay → Medic Red pin | ✅ | Steward and Medic phones are in the foreground |
| BLE hot/cold radar | ✅ | Medic scans the Attendee's `SOS_ORIGIN` |
| **UWB arrow** | ⚠️ 1 tap | Peer `NISession` suspends when locked, so the attendee taps the "Medic is close" notification. Spike F (watch as UWB target) might move that tap to the watch. |

### 3.3 What the Apple Watch Can and Can't Do
| Capability | Watch | Consequence |
| :--- | :--- | :--- |
| SOS hold, stop window, `"I'm OK"` | ✅ | Primary UX. The app must be frontmost; set Return to Clock to 1h for the demo. |
| Act as the BLE beacon | ❌ (no peripheral role on watchOS) | The paired iPhone is always the beacon. A watch without its phone nearby isn't findable; this goes on the slides as a cellular-watch fallback. |
| Act as the UWB target | ❓ Spike F | watchOS NI peer sessions run only in the foreground and report distance only on the watch side |
| Haptics with the wrist down | Limited | `HapticService` falls back to local notifications |

---

## 4. Services Breakdown

### iOS Services (`ObservableObject` + Apple Delegate Pattern)
1. **`AppCoordinator`** *(`@MainActor ObservableObject`)*: The single source of truth. It owns `role`, `currentCue`, `sosState`, `activeIncidents`, `savedSongs` and `relayOnlyMode`.
   - Wires all the services together without circular references, and owns the active incident for SOS from both the watch and the phone.
   - Applies the SOS flow rules (§4.1) and mirrors state to the watch.
   - Posts the standard `.active` local notification (*"Medic is close — tap"*) when `medicToken` arrives.
   - Handles Demo Reset.
2. **`SOSBeaconService`** *(`CBPeripheralManager`)*: Runs while the Attendee iPhone is locked (`bluetooth-peripheral`).
   - Advertises `SOS_ORIGIN`, serves the 16-byte `packet` and `niToken`, and accepts `medicToken` writes, which it reports to `AppCoordinator`.
   - On `"I'm OK"`, sends a GATT notify and keeps advertising for 30s. State: `isAdvertising`, `lastReadAt`.
3. **`StewardRelayService`** *(`CBCentralManager` + `CBPeripheralManager`)*: Runs on the foreground **Steward** iPhone.
   - Scans `SOS_ORIGIN` and `SOS_RELAY` and waits a random 0–500ms before each connection.
   - Connects with a short timeout to read the 16B packet, then applies `RelayRules`: dedupe by `sosID`, stamp `finderZone`/`finderRSSI` once, `hopCount + 1` (max 4), and cancel always wins.
   - Re-advertises `SOS_RELAY`. Each `sosID` is read once and re-read only on notify.
   - State: `relayedPackets`, `isScanning`.
4. **`MedicScannerService`** *(`CBCentralManager`)*: Scans `SOS_RELAY` (and `SOS_ORIGIN` unless Relay-Only is on) and merges reports into Red incidents (§4.2).
   - In Find mode, scans `SOS_ORIGIN` with `AllowDuplicates` and EMA RSSI smoothing for `RadarView`.
   - Within about 10m, connects to write `medicToken` and read the Attendee's `niToken`.
   - State: `incidents`, `smoothedRSSI`, `relayOnlyMode`.
5. **`UWBFinderService`** *(`NearbyInteraction` + `simd`)*: Archives `NIDiscoveryToken` (`NSKeyedArchiver`, secure coding) for the GATT exchange.
   - Runs `NINearbyPeerConfiguration` once the Attendee taps the notification and the app comes to the foreground.
   - Handles `sessionWasSuspended`, `sessionSuspensionEnded` (re-runs the configuration) and `didInvalidateWith` (new session, re-exchanges tokens).
   - Publishes `distance: Float?`, `direction: simd_float3?` and `isRanging`.
6. **`WatchSyncService`** *(`WatchConnectivity`)*: Wakes the locked Attendee iPhone when the watch sends an SOS trigger (`sendMessage`).
   - Pushes `ShowCue` via `sendMessage` + `updateApplicationContext`, and mirrors phone-triggered SOS and `"I'm OK"` back to the watch.
   - Falls back to `transferUserInfo` when the watch isn't reachable.
7. **`ShowTimelineEngine`** *(`Combine`)*: Runs the Show Pack locally, timestamp-matched to the Coldplay clip (Attendee → its own watch).
   - Has Pause/Resume, Next Cue and Trigger Drop buttons as a 1-tap backup to the HTML presentation.
   - Takes an injected clock so it can be unit-tested.
8. **`PresentationBridgeService`** *(`URLSessionWebSocketTask`)*: A dependency-free WebSocket client that syncs live `ShowCue` JSON from the laptop's HTML Coldplay video deck over Personal Hotspot. It is optional: `ShowTimelineEngine` takes over if it disconnects.

### watchOS Services
9. **`WatchConnectivityManager`** *(`WatchConnectivity`)*: The watch-side `ObservableObject`.
   - Receives `ShowCue` updates and mirrored SOS state.
   - Sends SOS triggers, `"I'm OK"` cancels and 1-tap Save Song taps to the paired iPhone, with a `transferUserInfo` fallback.
   - Runs the watch side of the SOS flow rules (§4.1).
10. **`HapticService`** *(`WatchKit` + `UserNotifications`)*: Plays escalating Taptic Engine clicks during the 3s SOS hold and on chorus drops while the wrist is up. With the wrist down (AOD), it uses standard local notifications instead. It respects the Haptics On/Off toggle and never abuses `HKWorkoutSession`.
11. **`WatchUWBResponder`** *(Spike F only, `NearbyInteraction`)*: If the spike passes, the "Medic is close — tap" prompt is answered **on the watch**. The watch runs its own `NISession` with the Medic token (relayed phone → watch over WC) and returns its own token. The phone stays locked.

### 4.1 SOS Flow Rules (shared by the watch and the iPhone)
Uses the `SOSState` from `Models.swift` (`idle`, `holding(progress)`, `countdown(secondsLeft)`, `active(sosID)`).

| From | Event | To | Side effects |
| :--- | :--- | :--- | :--- |
| `idle` | press begins | `holding(0)` | click haptic |
| `holding` | 1s / 2s elapsed | `holding(progress)` | escalating haptics |
| `holding` | released before 3s | `idle` | nothing sent |
| `holding` | 3s reached | `countdown(5)` | start haptic |
| `countdown` | Cancel tapped | `idle` | **nothing sent** (the false-alarm guard) |
| `countdown` | reaches 0 | `active(sosID)` | start beacon (phone) / `sosTriggered` (watch); notification haptic |
| `idle` | remote device triggered | `active(sosID)` | none (mirror only) |
| `active` | `"I'm OK"` (local or remote) | `idle` + 3s "Cancelled" banner | cancel beacon / `sosCancelled` |
| any | Demo Reset | `idle` | none |

### 4.2 Incident Merge Rules (Medic, pure `RelayRules.merge`)
- A new `sosID` adds a **Red** incident.
- A known `sosID` merges the report: keep the strongest direct RSSI and the lowest hop count, and list every finder that heard it (used later for the location estimate).
- `status == cancelled` marks the incident cancelled; **a cancel always wins** over a later active copy.
- Demo Reset clears the list. Merges return new arrays and never mutate the input.

---

## 5. Views Breakdown

### iOS Views
- **`RootView`**: Segmented role switcher (`Attendee` / `Steward` / `Medic`), 1-tap Demo Reset, live BLE/Watch/UWB status pills, and a toggleable debug strip (scan hits, last packet, NI state, `buildID`).
- **`AttendeeView`**: Phone-side **`PhoneSOSButton`** (same 3s → 5s flow, for users without a watch), Show Mode controls (WebSocket status, Play/Pause, Next Cue, Drop), and the Saved Songs list (`UserDefaults`).
- **`StewardView`**: Foreground Steward screen with scanning status, a Zone tag, and live *"Relayed SOS · hop 1"* cards with RSSI and a Cancelled badge. This is the visual proof that the Steward relayed the alert.
- **`MedicView`**: Venue floorplan `Canvas` with a pulsing Red pin (*"near Steward · Zone Pit B · hop 1"*), an alert sound, the **Relay-Only Mode** toggle, a *"Cancelled by attendee"* state, and a `"Find"` button.
- **`RadarView` & `UWBCompassView`**: A smooth BLE RSSI hot/cold meter (works while the Attendee phone is locked) that turns into the Find My-style UWB arrow (`atan2(x, -z)`) with live meters (`6.4m → 0.4m`). When `direction == nil`, it shows a *"Sweep phone slowly"* hint.

### watchOS Views
- **`ConcertTabView` (Fitness-App 2D Layout)**:
  - Outer horizontal `TabView`, starting on page `1`. **Swipe left** to reveal `SOSHoldView`.
  - Main vertical `TabView` (`.verticalPage`, Digital Crown or swipe up/down):
    - **Tab 1 (`AmbientVisualPage`):** Buttonless, edge-to-edge Show Pack visuals and artwork. A dark minimal ring in AOD (`isLuminanceReduced`); 60 Hz when the wrist is raised.
    - **Tab 2 (`NowPlayingPage`):** Song title, artist, and a large 1-tap **"Save to Library"** button with a haptic checkmark.
- **`SOSHoldView`**: 3s press-and-hold ring (release early and nothing is sent), then the 5s stop window, then the Active Red SOS screen with a persistent `"I'm OK"` button. It syncs both ways with the phone and shows the *"Medic is close — tap"* prompt when it's mirrored from the phone.
- **`PollSheetView`** *(Nice-to-have)*: 2-button crowd poll triggered by a Show Pack cue. Results show on the Attendee phone.

---

## 6. BLE GATT Profile & 16-Byte `SOSPacket`

### GATT Profile (`Shared/GATTProfile.swift`)
| UUID | Kind | Host | Purpose |
| :--- | :--- | :--- | :--- |
| `SOS_ORIGIN` | Service (advertised) | Attendee | Locked-phone distress flag; the Medic radar locks onto this |
| `SOS_RELAY` | Service (advertised) | Steward | Relayed SOS; Medic "relay-only" mode scans only this |
| `packet` | Characteristic (read + notify) | Both | 16-byte binary `SOSPacket` |
| `niToken` | Characteristic (read + notify) | Attendee | Attendee `NIDiscoveryToken` (from the watch if Spike F passes) |
| `medicToken` | Characteristic (write) | Attendee | Medic writes its `NIDiscoveryToken` here (`<10m`) |

### `SOSPacket` Layout (16 bytes, little-endian)
| Field | Bytes | Notes |
| :--- | :--- | :--- |
| `sosID` | 4 | Random `UInt32` per incident |
| `status` | 1 | `1` = active, `2` = cancelled (cancel always wins) |
| `timestamp` | 4 | Seconds since 2026-01-01 (updated on cancel) |
| `originZone` | 1 | Attendee's simulated zone ID |
| `hopCount` | 1 | `+1` per Steward relay; dropped above `maxHops = 4` |
| `finderZone`, `finderRSSI` | 2 | Stamped once by the hop-1 Steward (`Int8` RSSI) |
| `version`, `reserved` | 3 | `version = 1`, `reserved = 0` |

### Relay Rules (`Shared/RelayRules.swift`, pure)
| Function | Rule |
| :--- | :--- |
| `shouldRelay(packet, seen:)` | `false` if `hopCount >= maxHops`, or if the same `sosID` was already seen with the same status and an equal or newer timestamp |
| `stamped(packet, zone:, rssi:)` | Returns a **new** packet with `hopCount + 1`; sets `finderZone`/`finderRSSI` only if they are empty |
| `merge(incidents, report)` | See §4.2 |

### `WatchMessage` (`Shared/Models.swift`, JSON over `WCSession`)
```swift
enum WatchMessage: Codable {
  case sosTriggered(sosID: UInt32), sosCancelled(sosID: UInt32), sosStateSync(activeID: UInt32?)  // both directions
  case medicNearby(sosID: UInt32)                                                                // phone → watch prompt
  case niTokenFromMedic(Data), niTokenFromWatch(Data)                                            // Spike F only
  case showCue(ShowCue), saveSong(songID: Int), pollVote(pollID: Int, option: Int), demoReset
}
```

---

## 7. Required `Info.plist` Keys & Free Apple ID Guardrails

- **Required `Info.plist` Keys:**
  - `NSBluetoothAlwaysUsageDescription` *(iOS)*: "Lets your phone send and relay emergency alerts without internet."
  - `UIBackgroundModes`: `bluetooth-peripheral`, `bluetooth-central` *(iOS)*
  - `NSNearbyInteractionUsageDescription` *(iOS; also watchOS if Spike F passes)*
  - `WKRunsIndependentlyOfCompanionApp = NO` *(watchOS)*
  - `WKBackgroundModes` *(watchOS, only if Spike D adopts a `WKExtendedRuntimeSession`; set it through the Xcode capability UI)*
  - The Multipeer keys (`NSLocalNetworkUsageDescription`, `NSBonjourServices`) are **removed**.
- **Free Personal Apple ID Guardrails:**
  - Use standard `.active` local notifications instead of `Time Sensitive Notifications`, which needs a paid entitlement and fails signing.
  - Skip Live Activity background UWB: it doesn't keep an iPhone↔iPhone `NISession` running while locked. Rely on the BLE radar (works locked) + the 1-tap notification → UWB.
  - Keep the Steward and Medic iPhones screen-on (Auto-Lock: Never) during the demo, so foreground BLE scanning reliably finds the locked Attendee's overflow-area advertisement.
  - Free-account provisioning profiles expire after **7 days**, and the number of app IDs is limited. Sign everything with **one** team account and reinstall the morning of the demo.
  - **Keep it service-based:** no SPM package and no reducer store. Only the codec and the rule functions in `Shared/` are pure, so they can be unit-tested.

---

## 8. Build Order (24h Hackathon, 4 Coders in Parallel)

| Hours | Phase | Tasks | Owner | Done when (verified on physical devices) |
| :--- | :--- | :--- | :--- | :--- |
| **0–3** | **P0 Setup + spikes** | Project + 2 targets + `Shared/` + test target. One signing team. Developer Mode on every device; **start the watch first** (it can take 30+ min). **Spike A:** a locked iPhone advertises `SOS_ORIGIN` + GATT `packet`, and a foreground phone discovers and reads it. **Spike B:** NI token swap over GATT + live distance. **Spike C:** WC ping both ways + a phone-triggered watch haptic. **Spike D:** wrist-down haptic methods. | D: setup · B: A, B · A: C, D | A: latency recorded with the phone **locked**. B: distance changes while walking. C: the watch buzzes. D: result noted in the team doc. |
| **0–3** | **P1 Shared core** (parallel) | `Models.swift`, `SOSPacket` codec, `RelayRules`, `GATTProfile`, `ShowPackData` schema + unit tests. **Freeze the API at hour 3.** | D (E fills in the show content) | Tests green; `MockRadioData` available to A and C |
| **3–10** | **P2 SOS → beacon → relay → medic** | `SOSBeaconService`, `StewardRelayService`, `MedicScannerService`, `AppCoordinator` SOS ownership, `StewardView`, `MedicView` + Red pin + sound + Relay-Only toggle | B + D (radio), C (views) | With the Attendee phone **locked**, a phone SOS makes the Steward show *"Relayed SOS · hop 1"* and the relay-only Medic show a Red pin within ~15s |
| **3–10** | **P3 Watch UI + show** (parallel) | `ConcertTabView`, `AmbientVisualPage`, `NowPlayingPage`, `SOSHoldView`, `HapticService`, `WatchConnectivityManager`; `ShowTimelineEngine` + `WatchSyncService` cues | A (watch), C (show controls) | The show changes the watch's song, colors and artwork; wrist down gives the dark face; the drop buzzes with the wrist up |
| **10–14** | **P4 Two-way SOS + last meters** | Watch ↔ phone SOS sync (trigger and `"I'm OK"` from either device). `RadarView`, GATT token swap, `.active` notification, `UWBFinderService`, `UWBCompassView`. | A + B (sync), B + C (last meters) | Trigger from the watch: the phone shows active, and the reverse. Radar reacts while the phone is locked. After the tap, the arrow takes the Medic from about 6m to under 0.5m. |
| **14–17** | **P5 Integration + hardening** | Demo Reset on every device, debug strip, full demo runs in the hackathon hall, bug fixes | all | The full demo script (§11) passes 3 times in a row |
| **17** | **CODE FREEZE** | Install the known-good build on every device | D | — |
| **17–20** | **P6 Nice-to-haves** (only if the freeze build is solid) | Local Save Song list + toast, `PollSheetView`, `PresentationBridgeService` WebSocket, `ConcertSOSIntent`, **Spike F** (watch as UWB target) | A, C, B | Each one is merged only after a full demo run still passes |
| **20–24** | **Rehearsal + buffer** | 3+ rehearsals, record the fallback video, sleep, recharge devices | all | Reset checklist takes under 2 min |

**Cut (slides only):** multi-hop beyond 1 live relay (the code supports `maxHops`; it's untested at scale), venue BLE receivers, internet uplink, Android, venue-signed tokens, ultrasound, Crowd Shapes, `CMAltimeter` multi-tier.

---

## 9. Testing Strategy

### Unit Tests (`ShatterDemoTests`, Swift Testing, `Shared/` only, 80%+ coverage of `Shared/`)
| Area | Cases |
| :--- | :--- |
| `SOSPacket` | Encodes to exactly 16 bytes; round-trips; rejects the wrong length or version; signed RSSI survives |
| `RelayRules` | Hop increments; drops at `maxHops`; dedupes the same `sosID` + status; cancelled beats active; newer timestamp beats older; doesn't overwrite `finderZone`; `merge` keeps the strongest RSSI and lowest hop; cancel wins even if an active copy arrives later; input never mutated |
| SOS flow | Release at 2.9s → idle; 3s → countdown; cancel in the countdown sends nothing; countdown end sends exactly one trigger; remote trigger and remote cancel mirror correctly; reset works from every state |
| `ShowTimelineEngine` / `ShowPackData` | Each cue fires once across tick boundaries; Next Cue and Drop overrides; cue timestamps match the presentation's cue table; every referenced song and scene exists |

Radio and UI code is tested on devices. `MockRadioData` drives the views in the Simulator and in Previews, since the Simulator has no real Bluetooth or UWB.

### Device Test Checklist (E runs it in the hackathon hall, not somewhere quiet)
- [ ] Beacon with the phone **locked**: the Steward discovers and reads it; record the latency (target under 5s).
- [ ] The Relay-Only Medic gets the alert only through the Steward. Turn the Steward's Bluetooth off and the Medic gets nothing.
- [ ] Two Stewards relay the same SOS: the Medic shows **one** incident with both finders listed.
- [ ] SOS from the watch and from the phone; `"I'm OK"` from each; state matches on both.
- [ ] Radar at 1, 5, 10 and 20m, and with people in between.
- [ ] Token swap + notification on the locked phone; tap; arrow and distance appear. Record whether direction is non-nil on each iPhone model.
- [ ] Wrist-up and wrist-down haptics; AOD face; Return to Clock set to 1h.
- [ ] 30-minute battery run with the beacon and scanning active.

---

## 10. Risks & Fallbacks

| Risk | Fallback |
| :--- | :--- |
| **Locked-phone beacon not discovered, or slow** | The Steward always scans in the foreground with the screen on. The debug strip shows scan hits. Last resort: the Attendee phone unlocked in the pocket with the app open. |
| **Several finders connecting at once** | Random 0–500ms backoff, short connection timeout, and each `sosID` read once (re-read only on notify) |
| **2.4 GHz congestion in the hall** | Test in the hall. Packets are tiny and advertisements repeat. For the demo, keep the Medic within about 10m of the Steward. |
| **UWB needs the Attendee app awake** | The radar works locked; then the 1-tap prompt. Spike F may move the tap to the watch. The Medic holds the phone upright in portrait. |
| **Watch can't act as a beacon** | The phone is the beacon by design; the slides cover the cellular-watch fallback |
| **Watch haptics blocked with the wrist down** | Local notifications; a `WKExtendedRuntimeSession` only if Spike D shows it helps |
| **WatchConnectivity not reachable** | `transferUserInfo` queue + an *"Open the app on your phone"* message; the show keeps running from the last cue |
| **Presentation WebSocket fails** | `ShowTimelineEngine` 1-tap start, timestamp-matched to the video |
| **Simulator has no BLE or UWB** | `MockRadioData` for UI work; real tests only on devices |
| **Signing / watch Developer Mode / 7-day profiles** | One team account; watch setup starts at minute 0; a known-good build stays installed on every device |
| **Anyone can read or write the GATT characteristics** | No auth in the MVP; venue-signed tokens and rotating IDs go on the slides |

---

## 11. Demo Script (about 5 minutes)

**Devices:**
- Watch on the presenter's wrist, under the document camera.
- **Attendee iPhone locked in the presenter's pocket.**
- **Steward iPhone** held by a teammate about 5m away.
- **Medic iPhone** (Relay-Only on) held by F about 10m away, mirrored to the projector.
- HTML deck with the Coldplay clip on the laptop.

| Time | Watch | Attendee (locked) | Steward | Medic (projected) |
| :--- | :--- | :--- | :--- | :--- |
| 0:00 | Dark AOD face | Locked in pocket | "Scanning" | Idle, floorplan |
| 0:20 | Coldplay clip plays; wrist up shows color flood | Show running (WS or 1-tap) | — | — |
| 1:00 | Chorus drop: burst + haptic | — | — | — |
| 1:30 | *(Nice)* Save Song checkmark / poll | — | — | — |
| 2:00 | Accidental press: hold, stop window, **Cancel** | Nothing sent | Nothing | Nothing (point this out) |
| 2:30 | Real SOS: hold 3s, 5s stop window, Active Red | Beacon on, **still locked** | *"Relayed SOS · hop 1"* | **Red pin "near Steward"** + sound |
| 3:00 | — | — | — | Taps Find: **radar** heats up while walking |
| 3:30 | *"Medic is close — tap"* → presenter taps the phone (or the watch, if Spike F passed) | UWB starts | — | **Arrow + 6.4m → 0.4m** |
| 4:15 | `"I'm OK"` | Cancel sent | "Cancelled" | *"Cancelled by attendee"* |
| 4:30 | Slides: Find My comparison, venue receivers, multi-hop, iOS limits and how receivers solve them, roadmap | | | |

Optional 20s bonus: trigger SOS from the **phone** to show that phone-only attendees are covered.

### Pre-Demo Reset Checklist
- [ ] Demo Reset on all 3 phones and the watch. Force-quit and relaunch each in the right role. Same `buildID` everywhere.
- [ ] Bluetooth on everywhere. Attendee **locked**. Steward and Medic on Auto-Lock Never with max brightness. Medic not silenced.
- [ ] Watch: Developer Mode on, Return to Clock 1h, Prominent Haptic on, app frontmost on the Visuals tab.
- [ ] Laptop hotspot or WebSocket connected, or the 1-tap backup ready.
- [ ] Battery above 80%. One SOS → cancel dry run before going on stage.
- [ ] Clear walking path for the Medic; fallback video ready.

---

## 12. Team Split (6 People, 4 MacBooks)

| Person | Mac | Owns |
| :--- | :--- | :--- |
| **A — Watch** | ✅ | `ConcertTabView` + pages, `SOSHoldView`, `HapticService`, `WatchConnectivityManager`, Spikes C/D/F, `WatchUWBResponder`. Develops on the Mac that the Attendee iPhone (the watch's paired phone) plugs into. |
| **B — Radio** | ✅ | `SOSBeaconService`, `StewardRelayService`, `MedicScannerService`, GATT token swap, `UWBFinderService`, Spikes A/B |
| **C — Phone UI** | ✅ | `RootView`, `AttendeeView` + `PhoneSOSButton`, `StewardView`, `MedicView`, `RadarView`, `UWBCompassView`, `ShowTimelineEngine` controls, `PresentationBridgeService`, `ConcertSOSIntent` |
| **D — Core → Radio** | ✅ | Project setup, `Shared/` + tests by hour 3, `AppCoordinator`, `WatchSyncService`; then **pairs with B** on the relay. Owns builds on every device. |
| **E — Content + QA** | ❌ | Show Pack content (songs, scenes, cue timestamps matched to the clip), artwork, floorplan image, the device test checklist, spike notes |
| **F — Pitch + Medic** | ❌ | HTML deck + Coldplay clip + local WS server (see [hackathon_presentation_plan.md](hackathon_presentation_plan.md)), slides (Find My comparison, venue receivers, multi-hop, iOS background limits, cut features), document camera, fallback video. Plays the Medic in the demo. |

**Integration contracts (agreed by hour 3):** `Shared/Models.swift` + `RelayRules` API (D) · `GATTProfile` + `SOSPacket` layout (B + D) · `UWBFinderService` published state (B → C) · `WatchMessage` (A + D) · `MockRadioData` so A and C never wait on hardware · `ShowPackData` cue schema (D → E, F).

---

## 13. Open Questions & Success Criteria

| # | Question | Proposed default |
| :--- | :--- | :--- |
| Q1 | Show Pack via `transferFile` or bundled in the app? | Bundled; `transferFile` on the slides |
| Q2 | Wrist-down haptics: local notifications or `WKExtendedRuntimeSession`? | Decide from Spike D |
| Q3 | Keep `"I'm OK"` available after the stop window? | Yes, from the watch or the phone |
| Q4 | If Spike F passes, should the watch be the **default** UWB target (no phone tap)? | Yes |
| Q5 | Should all attendee phones also act as relays, not just Stewards, even though locked↔locked discovery is weak? | Build it as a bonus layer; don't show it in the demo |

**Confirm on devices in hour 0:** background advertising discovered by a foreground scanner; NI direction on each iPhone model; whether the watch has no BLE peripheral role.

### Success Criteria
- [ ] With the Attendee phone **locked**, a watch SOS reaches the Relay-Only Medic through the Steward as a Red pin within about 15s.
- [ ] SOS can be triggered and cancelled from **both the watch and the phone**, and the two stay in sync.
- [ ] The radar works on a locked phone; the UWB arrow guides the Medic to under 0.5m after one tap.
- [ ] The Coldplay show (WebSocket or 1-tap) drives the watch's visuals and haptic drop.
- [ ] `Shared/` unit tests are green with 80%+ coverage.
- [ ] The demo runs 3 times in a row after the reset checklist.
