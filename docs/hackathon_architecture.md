# Shatter Demo — Hackathon Architecture (Service-Based + CoreBluetooth)

> **Pitch:** *"Find My for people in a crowd."*  
> **Pattern:** **Service-Driven Reactive UI** (`AppCoordinator` + `ObservableObject` Services + Apple Delegates).  
> **Stack:** 100% Native Swift / SwiftUI (1 Xcode project: `iOS` + `watchOS` + `Shared/` folder, 0 external dependencies, Free Personal Apple ID compatible).

---

## 1. Core Architectural Decisions

| Area | Decision | Why |
| :--- | :--- | :--- |
| **Design Pattern** | **Service-Based Reactive UI** (`AppCoordinator` + `ObservableObject` Services) | Flat, idiomatic SwiftUI with zero Redux/SPM boilerplate. Services own Apple hardware delegates and publish `@Published` state; `AppCoordinator` wires them together with no circular dependencies. |
| **Transport** | **CoreBluetooth (BLE Beacon + GATT Relay)** — *MultipeerConnectivity dropped* | `MultipeerConnectivity` disconnects when the iPhone locks. `CoreBluetooth` (`bluetooth-peripheral`) keeps advertising and serving GATT reads while the Attendee iPhone stays **locked in a pocket**. |
| **Roles** | **`Attendee`**, **`Steward`** (foreground relay), **`Medic`** | iOS background BLE UUIDs move to Apple's overflow area, which foreground scanners reliably discover. A screen-on **Steward** phone bridges Attendee → Medic cleanly. |
| **SOS Trigger & Triage** | **Watch + iPhone** (3s hold → 5s cancel window → immediate **Red**), `"I'm OK"` cancel | Keeps the 24h demo crisp, supports phone-only attendees, and proves false-alarm prevention cleanly. |
| **Last-Meter Pinpointing** | **BLE RSSI Hot/Cold Radar** (works locked) → **UWB Arrow + Distance** (`NearbyInteraction`) after 1 tap | Peer-to-peer `NISession` suspends when locked. Medic writes `medicToken` over GATT (`<10m`) → Attendee gets a standard local notification → taps to start live UWB arrow (`6.4m → 0.4m`). |
| **Watch UX** | **Exact Apple Fitness/Workout 2D Paging** (`ConcertTabView`) | Starts on vertical `TabView` (`.verticalPage`): **Tab 1** is 100% buttonless full-screen visuals/artwork; **Tab 2** is Now Playing + 1-tap Save Song. Swipe left to reveal `SOSHoldView`. |
| **Show Sync & Presentation** | Local `ShowTimelineEngine` + optional `PresentationBridgeService` (HTML Coldplay deck) | Offline HTML deck on projector triggers ShowCues via hotspot WebSocket, with exact timestamp-matched 1-tap fallback (see [hackathon_presentation_plan.md](hackathon_presentation_plan.md)). |
| **Save Song** | Local list (`UserDefaults` + toast) | `MusicKit` requires a paid \$99 Apple Developer account; local persistence works offline and on a Free Apple ID. |

---

## 2. Project Layout (1 Xcode Project, 2 Targets, 1 `Shared/` Folder)

```text
ShatterDemo/
├── Shared/                              # Target Membership: iOS + watchOS
│   ├── Models.swift                     # AppRole, SOSState, SOSPacket (16B codec), ShowCue, Incident, WatchMessage
│   ├── GATTProfile.swift                # BLE Service & Characteristic UUID constants
│   ├── ShowPackData.swift               # Bundled Show Pack + Coldplay video cue timestamps
│   ├── ShowTimelineEngine.swift         # Scripted local Show Pack timer (iOS backup + Watch mock fallback)
│   └── ShowPackAssets.xcassets/         # Bundled song cover art (e.g. YellowCover)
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
│   │   └── PresentationBridgeService.swift # Optional URLSessionWebSocketTask for HTML deck sync
│   ├── Views/
│   │   ├── RootView.swift               # Role Switcher (Attendee / Steward / Medic) + Status & Demo Reset
│   │   ├── AttendeeView.swift           # PhoneSOSButton, Show Mode controls, Saved Songs list
│   │   ├── StewardView.swift            # Screen-on Steward UI ("Relayed SOS · hop 1", Zone, RSSI)
│   │   ├── MedicView.swift              # Floorplan Canvas, Red pin, Relay-Only Mode toggle
│   │   ├── RadarView.swift              # BLE RSSI Hot/Cold meter (works while Attendee phone is locked)
│   │   └── UWBCompassView.swift         # Find My-style UWB directional arrow + live distance
│   └── Info.plist
└── watchOS/
    ├── Services/
    │   ├── WatchConnectivityManager.swift # WCSession (Watch-side ObservableObject hub + mock concert fallback)
    │   ├── ExtendedSessionService.swift   # WKExtendedRuntimeSession (mindfulness mode for frontmost AOD)
    │   └── HapticService.swift          # WKInterfaceDevice Taptic Engine + AOD local notifications
    ├── Views/
    │   ├── ConcertTabView.swift         # Horizontal TabView (Left: SOSHoldView | Right: Vertical TabView)
    │   ├── AmbientVisualPage.swift      # Tab 1: 100% buttonless full-screen visuals (AOD ring vs 60 Hz)
    │   ├── NowPlayingPage.swift         # Tab 2: Album thumbnail, song/artist, Add to Library (AOD: large art + title)
    │   ├── SOSHoldView.swift            # Left page: expanding red SOS circle -> 5s cancel -> dark Active + "I'm OK"
    │   └── PollSheetView.swift          # 2-button live crowd poll (suppressed on SOS tab & in AOD)
    └── Info.plist                       # WKBackgroundModes = ["mindfulness"]
```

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

---

## 4. Services Breakdown

### iOS Services (`ObservableObject` + Apple Delegate Pattern)
1. **`AppCoordinator`** *(`@MainActor ObservableObject`)*: Single source of truth owning `role`, `currentCue`, `sosState`, `activeIncidents`, and `savedSongs`. Wires all services together without circular references and posts the standard `.active` local notification (*"Medic is close — tap"*) when `medicToken` arrives.
2. **`SOSBeaconService`** *(`CBPeripheralManager`)*: Runs while the Attendee iPhone is locked (`bluetooth-peripheral`). Advertises `SOS_ORIGIN`, serves the 16-byte `packet` and `niToken`, accepts `medicToken` writes, and sends a GATT notify on `"I'm OK"` cancel (lingering 30s).
3. **`StewardRelayService`** *(`CBCentralManager` + `CBPeripheralManager`)*: Runs on the foreground **Steward** iPhone. Scans `SOS_ORIGIN`/`SOS_RELAY`, applies 0–500ms random backoff, connects to read the 16B packet, dedupes by `sosID`, stamps `finderZone`/`finderRSSI` once (`hopCount + 1`, max 4), and re-advertises `SOS_RELAY`.
4. **`MedicScannerService`** *(`CBCentralManager`)*: Scans `SOS_RELAY` (and `SOS_ORIGIN` unless Relay-Only mode is enabled) to publish Red incidents (cancel always wins). In Find mode, scans `SOS_ORIGIN` with `AllowDuplicates` + EMA RSSI smoothing for `RadarView`, and connects `<10m` to write `medicToken` and read Attendee's `niToken`. A watchdog (`signalTimeout`, 6s without an advertisement from the followed beacon) fires `onSignalLost`, which resets the radar to `.lost` ("Searching…") instead of holding the last level.
5. **`UWBFinderService`** *(`NearbyInteraction` + `simd`)*: Archives `NIDiscoveryToken` for BLE GATT exchange, runs `NINearbyPeerConfiguration` once the Attendee taps the notification to foreground the app, and publishes `distance: Float?` and `direction: simd_float3?`. When the peer stops ranging (`didRemove`, e.g. the Attendee locks the phone) or the local session is suspended, it fires `onLost` so the stale reading is cleared, and re-runs the stored configuration on `.timeout` / `sessionSuspensionEnded`.
6. **`WatchSyncService`** *(`WatchConnectivity`)*: Wakes the locked Attendee iPhone on Watch SOS trigger (`sendMessage`), pushes `ShowCue` via `sendMessage` + `updateApplicationContext`, and mirrors phone-triggered SOS back to the Watch.
7. **`ShowTimelineEngine`** *(`Combine`)*: Local timestamp-matched Show Pack runner (Attendee → its own Watch) with Pause/Resume, Next Cue, and Trigger Drop buttons as a 1-tap backup to the HTML presentation.
8. **`PresentationBridgeService`** *(`URLSessionWebSocketTask`)*: Zero-dependency WebSocket client syncing live `ShowCue` JSON events from the laptop's HTML Coldplay video deck over Personal Hotspot.

### watchOS Services
9. **`WatchConnectivityManager`** *(`WatchConnectivity`)*: Watch-side `ObservableObject` receiving `ShowCue` updates and sending SOS triggers, `"I'm OK"` cancels, and 1-tap Save Song taps to the paired iPhone.
10. **`HapticService`** *(`WatchKit` + `UserNotifications`)*: Plays escalating Taptic Engine clicks during 3s SOS hold and chorus drops when wrist is up, and standard local notifications when wrist is down (AOD).

---

## 5. Views Breakdown

### iOS Views
- **`RootView`**: Segmented Role Switcher (`Attendee` / `Steward` / `Medic`), 1-tap Demo Reset, live BLE/Watch/UWB status pills, and toggleable debug strip.
- **`AttendeeView`**: Phone-side SOS hold button (same 3s → 5s flow), Show Mode controls (WebSocket status, Play/Pause/Next Cue/Drop), and Saved Songs list (`UserDefaults`).
- **`StewardView`**: Foreground Steward screen showing scanning status, Zone tag, and live `"Relayed SOS · hop 1"` cards with RSSI and Cancelled state.
- **`MedicView`**: Venue floorplan Canvas with pulsing Red pin (`"near Steward · Zone Pit B · hop 1"`), alert sound, **Relay-Only Mode** toggle, and `"Find"` button.
- **`RadarView` & `UWBCompassView`**: Smooth BLE RSSI Hot/Cold meter (works while Attendee phone is locked) transitioning into the Find My–style UWB directional arrow + live meters (`6.4m → 0.4m`).

### watchOS Views
- **`ConcertTabView` (Fitness-App 2D Layout)**:
  - Outer horizontal `TabView` starting on page `1`; **swipe left** reveals `SOSHoldView`.
  - Main vertical `TabView` (`.verticalPage`, Digital Crown or swipe up/down):
    - **Tab 1 (`AmbientVisualPage`):** 100% buttonless, edge-to-edge Show Pack visuals/artwork (dark minimal ring in AOD; 60 Hz when wrist is raised).
    - **Tab 2 (`NowPlayingPage`):** Apple Music–inspired layout with song thumbnail, title, artist, and 1-tap **"Add to Library"** button; in AOD (`isLuminanceReduced`), switches to pure black with a larger thumbnail and title only.
  - `ExtendedSessionService` keeps the app frontmost in AOD (`NowPlayingPage` on wrist-down, jumping back to `AmbientVisualPage` on wake unless SOS is active).
- **`SOSHoldView`**: Compact red **SOS** circle that expands to fill the screen over the 3s hold → full-red 5s cancel countdown (clock hidden) → dark OLED Active state with `"Help is on the way"` and `"I'm OK"` button.
- **`PollSheetView`**: 2-button live crowd poll triggered by a Show Pack cue (never presented on the SOS tab or in AOD; cleared when a subsequent cue has `pollID == nil`).

---

## 6. BLE GATT Profile & 16-Byte `SOSPacket`

### GATT Profile (`Shared/GATTProfile.swift`)
| UUID | Kind | Host | Purpose |
| :--- | :--- | :--- | :--- |
| `SOS_ORIGIN` | Service (advertised) | Attendee | Locked-phone distress flag; Medic radar locks onto this |
| `SOS_RELAY` | Service (advertised) | Steward | Relayed SOS; Medic "relay-only" mode scans only this |
| `packet` | Characteristic (read + notify) | Both | 16-byte binary `SOSPacket` |
| `niToken` | Characteristic (read + notify) | Attendee | Attendee `NIDiscoveryToken` |
| `medicToken` | Characteristic (write) | Attendee | Medic writes its `NIDiscoveryToken` here (`<10m`) |

### `SOSPacket` Layout (16 bytes, little-endian)
| Field | Bytes | Notes |
| :--- | :--- | :--- |
| `sosID` | 4 | Random `UInt32` per incident |
| `status` | 1 | `1` = active, `2` = cancelled (cancel always wins) |
| `timestamp` | 4 | Seconds since 2026-01-01 (updated on cancel) |
| `originZone` | 1 | Attendee simulated zone ID |
| `hopCount` | 1 | `+1` per Steward relay; dropped above `maxHops = 4` |
| `finderZone`, `finderRSSI` | 2 | Stamped once by Hop-1 Steward (`Int8` RSSI) |
| `version`, `reserved` | 3 | `version = 1`, `reserved = 0` |

---

## 7. Required `Info.plist` Keys & Free Apple ID Guardrails

- **Required `Info.plist` Keys:**
  - `NSBluetoothAlwaysUsageDescription` *(iOS)*
  - `UIBackgroundModes`: `bluetooth-peripheral`, `bluetooth-central` *(iOS)*
  - `NSNearbyInteractionUsageDescription` *(iOS)*
  - `WKRunsIndependentlyOfCompanionApp = NO` *(watchOS)*
- **Free Personal Apple ID Guardrails:**
  - Use standard `.active` local notifications instead of `Time Sensitive Notifications` (avoids paid entitlement signing failure).
  - Skip Live Activity background UWB (does not keep iPhone↔iPhone `NISession` running while locked); rely on BLE Radar (locked) + 1-tap notification → UWB.
  - Keep Steward and Medic iPhones screen-on (Auto-Lock: Never) during the demo so iOS foreground BLE scanning discovers the locked Attendee's overflow-area advertisement reliably. The app also sets `isIdleTimerDisabled` for these two roles.

---

## 8. Locked Attendee Phone: Finder Fallback (branch `SOS-signal-fix`)

**Problem.** With the Medic close ("Hot") and the Attendee phone then locked, the Medic's finder froze on its last reading while the Attendee moved away.

**Cause.**
1. `FinderReadout` shows `UWBCompassView` whenever `uwbReading != nil`. Locking the Attendee phone suspends its `NISession`; the Medic stopped receiving updates but never cleared the last reading, so a frozen compass covered the live `RadarView`.
2. The radar level only changed when an RSSI sample arrived, so a silent beacon (out of range, or sparse locked-phone advertising) left it on the last level.

**Behaviour now.**

| Event | Medic finder shows |
|---|---|
| Attendee app on screen, in UWB range | UWB arrow + distance |
| Attendee locks the phone | UWB reading dropped after iOS reports the peer timeout → BLE Hot/Cold radar |
| Attendee walks away, still advertising | Radar cools down (Hot → Warm → Cold) |
| No advertisement for 6s | "Searching…" |
| Attendee reopens the app | UWB resumes by itself (configuration re-run on both sides) |

**Wiring.** `UWBFinding.onLost` → `AppCoordinator` clears `uwbReading` / `uwbCoaching`. `MedicScanning.onSignalLost` → `AppCoordinator` resets the RSSI filter and sets `proximity = .lost`.

**Related locked-phone fixes in the same change.**
- `AppServices.activate(for:)` (WatchConnectivity + notification-tap routing) runs from `App.init`, because a Watch SOS that launches the app in the background never triggers `onAppear`.
- `AppServices.requestPermissions()` runs in the foreground and calls `SOSBeaconService.prepare()`, so the Bluetooth prompt appears at first launch rather than on a first, locked SOS where it cannot be shown.

**How to test (two physical UWB iPhones).** Trigger SOS on the Attendee, start Find on the Medic and get the UWB arrow. Lock the Attendee phone and walk away: the arrow should give way to the radar within a few seconds and cool down. Unlock and reopen the app: the arrow should return. If the radar flickers to "Searching…" while still in range, raise `MedicScannerService.signalTimeout`.
