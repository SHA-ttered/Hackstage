<div align="center">

# Shatter

**Smartwatch-first concert safety & crowd-ambient companion for iOS, watchOS, and ESP32 zone anchors.**

*"Find My for people in a crowd."*

[![iOS 17+](https://img.shields.io/badge/iOS-17.0%2B-0A84FF?logo=apple&logoColor=white)](ShatterDemo/ShatterDemo.xcodeproj)
[![watchOS 10+](https://img.shields.io/badge/watchOS-10.0%2B-0A84FF?logo=apple&logoColor=white)](ShatterDemo/ShatterDemo.xcodeproj)
[![Swift 5](https://img.shields.io/badge/Swift-5%20%2F%20SwiftUI-F05138?logo=swift&logoColor=white)](ShatterDemo)
[![Zero Dependencies](https://img.shields.io/badge/Dependencies-Zero-30D158)](docs/hackathon_architecture.md)
[![Free Apple ID](https://img.shields.io/badge/Signing-Free%20Apple%20ID-30D158)](ShatterDemo/Signing.xcconfig)
[![ESP32 Firmware](https://img.shields.io/badge/ESP32-PlatformIO-E7352C?logo=espressif&logoColor=white)](firmware/shatter-node)

</div>

---

## Overview

**Shatter** is a native, offline-first SwiftUI application for **iOS** and **watchOS** paired with optional **ESP32 BLE zone anchors**. Built for packed concerts and festivals where cellular networks collapse, it keeps the attendee's phone in their pocket while turning the Apple Watch into a wrist-first SOS trigger and crowd-ambient companion.

Venues are divided into named **zones** (e.g., *Pit A*, *Pit B*, *Floor*, *Bar*, *Exit*). ESP32 boards act as zone anchors, attendee phones automatically check in to the closest zone over Bluetooth Low Energy, and anchors relay check-ins across the venue with zero internet, Wi-Fi, or backend servers. When an SOS is triggered, medics see the victim's zone on a live venue map and switch to an Apple **Ultra Wideband (`NearbyInteraction`)** directional arrow and live distance readout for the final meters.

---

## Key Features

* **Wrist-First SOS & False-Alarm Guard:** 3-second hold with escalating Taptic Engine haptics and a 5-second cancel countdown on both Apple Watch and iPhone, plus a persistent *"I'm OK"* cancel broadcast. Works even while the attendee's iPhone stays locked in a pocket (`CoreBluetooth` peripheral mode).
* **Offline Zone Check-ins & BLE Mesh:** Attendee phones lock onto the nearest anchor using Wi-Fi-style roaming hysteresis (6 dB margin / 3 s dwell) and push compact 16-byte check-ins to the nearest ESP32 GATT inbox. Boards relay check-ins to each other (newest timestamp wins, up to 8 hops) so every phone in range sees where people are.
* **Friends & Safety Score:** Attendees see their current zone, browse friends grouped by zone with live check-in ages, and earn a **Safety Score** (+10 points per fresh location share) for keeping the app active in the venue.
* **Medic Venue Map & Last-Meter UWB:** Always-on Medic overview showing venue zones, occupancy, anchor health (*online* / *silent*), and active emergencies. Tapping an SOS opens the victim's zone card and automatically hands off to a Find My–style **UWB directional arrow + live distance** (`NearbyInteraction` with camera assistance) once the medic is close.
* **Apple Watch Ambient Companion:** Full-screen Show Pack visuals (`AmbientVisualPage`), Now Playing + 1-tap local Save Song (`NowPlayingPage`), Always-On Display frontmost persistence (`WKExtendedRuntimeSession`), live crowd polls, and live stage sync via WebSocket.

---

## Architecture at a Glance

```text
ESP32 Zone Anchors (zone in flash, BLE ZoneFrame Beacons & GATT Inbox)
                                  │
                                  ▼
                         AnchorScannerService
                                  │
                                  ▼
                           AppCoordinator
            ┌─────────────────────┴─────────────────────┐
            ▼                                           ▼
     Attendee Phone & Watch                       Medic Phone
  • Roaming → closest zone                     • Always-on Venue Map & occupancy
  • Push CheckIn → ESP32 GATT inbox            • SOS alert → victim's zone
  • 3s SOS hold → locked BLE SOS_ORIGIN        • Close range → GATT UWB token swap
                                                 → Live UWB arrow + distance
```

---

## Getting Started

### Prerequisites

* **Xcode 16+** (iOS 17.0+ / watchOS 10.0+ SDKs)
* **Apple ID** (Free Personal Apple ID works — zero paid entitlements or third-party packages required)
* **Physical UWB iPhones** (iPhone 11+, non-SE) to test BLE + Ultra Wideband direction finding on hardware
* *(Optional)* **[PlatformIO](https://platformio.org/)** for building and flashing the ESP32 zone anchors

### 1. Clone the Repository

```bash
git clone https://github.com/SHA-ttered/analytical-model.git
cd analytical-model
```

### 2. Configure Local Signing (Device Builds)

Copy the example signing config and set your own Apple Developer Team ID and bundle prefix (the file is gitignored):

```bash
cp ShatterDemo/LocalSigning.xcconfig.example ShatterDemo/LocalSigning.xcconfig
```

Edit `ShatterDemo/LocalSigning.xcconfig`:

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
SHATTER_BUNDLE_ID_PREFIX = com.yourname.shatter
```

### 3. Open & Build in Xcode

```bash
open ShatterDemo/ShatterDemo.xcodeproj
```

1. Select the **ShatterDemo** scheme (includes the embedded **ShatterDemoWatch** app).
2. Choose your target device or Simulator and press **Run** (`⌘R`).

> **Tip for UWB device demos:** Open the app once on each physical iPhone before a demo and accept the Bluetooth, Local Notification, Nearby Interaction, and Camera prompts. Keep the Medic phone screen-on (`isIdleTimerDisabled` is enabled automatically).

### 4. Run Tests

All Swift tests use **Swift Testing** (`@Suite` / `@Test`). Look for `✔ Test run with N tests … passed` in the output (`Executed 0 tests` from XCTest is expected).

```bash
# iOS unit & presentation tests
xcodebuild test -project ShatterDemo/ShatterDemo.xcodeproj -scheme ShatterDemo \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  CODE_SIGNING_ALLOWED=NO -only-testing:ShatterDemoTests

# watchOS tests
xcodebuild test -project ShatterDemo/ShatterDemo.xcodeproj -scheme ShatterDemoWatch \
  -destination 'platform=watchOS Simulator,name=Apple Watch SE 3 (44mm)' \
  CODE_SIGNING_ALLOWED=NO

# ESP32 protocol native tests
cd firmware/shatter-node && ~/.platformio/penv/bin/pio test -e native
```

### 5. Flash ESP32 Zone Anchors

```bash
cd firmware/shatter-node

# Anchor A1 — Bar (zone 4, optional 16x2 HD44780 LCD)
~/.platformio/penv/bin/pio run -e anchor  -t upload --upload-port /dev/cu.usbserial-0001

# Anchor A2 — Floor (zone 3)
~/.platformio/penv/bin/pio run -e anchor2 -t upload --upload-port /dev/cu.usbserial-0001
```

---

## Documentation

### Zone Check-ins (`feat/zone-checkins`)
* **[Zone Check-ins Handoff & File Map](docs/zone_checkins_agents.md)** — Complete overview of the zone check-in architecture, data flow, wire formats, constants, and verification commands.
* **[Zone Check-in Radio Plan](docs/zone_checkin_radio_plan.md)** — BLE `ZoneFrame` & `CheckInRecord` binary format, GATT inbox (`6E5A0004` / `6E5A0105`), Station UUID heartbeats, and iOS radio limits.
* **[Zone Check-in UI Plan](docs/zone_checkin_ui_plan.md)** — Screen-by-screen UX specification for Attendee, Friends, Safety Score, Station, Medic Venue Map, and Venue Setup editor.
* **[Zone Check-ins Feature Showcase (HTML)](docs/zone_checkins_features.html)** — Visual walkthrough of the zone check-in feature set.

### Core App Architecture & Product Specs
* **[Hackathon Architecture](docs/hackathon_architecture.md)** — Service-Driven Reactive UI design, CoreBluetooth GATT profile, 16-byte `SOSPacket`, Watch 2D paging, and Free Apple ID guardrails.
* **[Interactive Architecture Diagram (HTML)](docs/architecture.html)** — Visual component and radio-flow explorer (`Attendee → Station → Medic`).
* **[System & Hackathon Brief](docs/concert_safety_app_brief.md)** — High-level summary comparing the production vision against the hackathon MVP.
* **[Full Living Spec & Issue Log](docs/concert_safety_app_spec.md)** — End-to-end product specification, RF/watchOS/AOD constraints, and resolved engineering issues.
* **[Hackathon Presentation Plan](docs/hackathon_presentation_plan.md)** — Offline HTML slide deck and Coldplay `<video>`-to-Watch WebSocket sync guide.

### Hardware & Contributor Guides
* **[ESP32 Node Firmware README](firmware/shatter-node/README.md)** — PlatformIO environments, wiring, and ESP32 node details.
* **[Binary Wire Golden Vectors](firmware/shatter-node/test/golden_vectors.md)** — Shared Swift/C byte-level test vectors for `SOSPacket`, `ZoneFrame`, and `CheckInRecord`.
* **[Engineering Guardrails & Field Lessons (`AGENTS.md`)](AGENTS.md)** — UI design rules, UWB camera-assistance notes, locked-phone BLE behavior, and lessons learned from hall testing.
