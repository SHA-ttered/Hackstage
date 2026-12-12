# AGENTS.md

Instructions and context for AI coding agents working on **Shatter Demo** (smartwatch-first concert safety & crowd-ambient companion app).

## Project Overview

- **Pitch:** *"Find My for people in a crowd."*
- **Current Scope:** 24-hour Hackathon MVP — 100% native **Swift / SwiftUI** (`iOS` + `watchOS` + `Shared/`), **zero external dependencies**, and compatible with a **Free Personal Apple ID** (no paid capabilities like `MusicKit` or `Time Sensitive Notifications`).
- **Design Pattern:** **Service-Driven Reactive UI** (`@MainActor ObservableObject` `AppCoordinator` + `ObservableObject` Services using Apple Delegates + SwiftUI Views). Keep the structure flat and avoid Redux/SPM boilerplate unless explicitly requested.

## Authoritative Documentation (`docs/`)

Before writing code or changing architecture, read the relevant document in `docs/`:

1. **[Hackathon Architecture (`docs/hackathon_architecture.md`)](docs/hackathon_architecture.md)** — **Start here for implementation.** Covers the Service-Based + CoreBluetooth architecture, `Shared/` models, BLE GATT profile, 16-byte `SOSPacket`, all iOS/watchOS Services and Views, Fitness-style 2D Watch paging (`ConcertTabView`), `Info.plist` keys, and Free Apple ID guardrails.
2. **[Interactive Architecture Diagram (`docs/architecture.html`)](docs/architecture.html)** — Visual component & radio-flow diagram (`Attendee [Locked]` → `Steward [Foreground]` → `Medic [Projected]`) and service/view inspector.
3. **[Hackathon Presentation Plan (`docs/hackathon_presentation_plan.md`)](docs/hackathon_presentation_plan.md)** — Offline HTML slide deck + Coldplay `<video>`-to-Watch sync (hotspot WebSocket primary + 1-tap timestamp backup).
4. **[System & Hackathon Brief (`docs/concert_safety_app_brief.md`)](docs/concert_safety_app_brief.md)** — High-level summary of production vs. MVP scope.
5. **[Full Living Spec & Issue Log (`docs/concert_safety_app_spec.md`)](docs/concert_safety_app_spec.md)** — Full product vision, RF/watchOS/AOD constraints, and resolved/open engineering issues.

## Key Guardrails for Agents

- **Transport is CoreBluetooth (not `MultipeerConnectivity`):** Attendee iPhone stays locked in a pocket (`bluetooth-peripheral`); foreground **Steward** iPhones relay 16-byte `SOSPacket`s to the **Medic** iPhone.
- **Last-Meter Pinpointing:** BLE RSSI Hot/Cold Radar works while the Attendee iPhone is locked; UWB (`NearbyInteraction`) starts after the Attendee taps a standard `.active` local notification (*"Medic is close — tap"*).
- **Watch UX (`ConcertTabView`):** Mirrors Apple's Fitness/Workout 2D paging — vertical `.verticalPage` between buttonless `AmbientVisualPage` and `NowPlayingPage` (with 1-tap local Save Song), and swipe left to `SOSHoldView`.
- **No Unsolicited Dependencies:** Stick to built-in Apple frameworks (`SwiftUI`, `Combine`, `CoreBluetooth`, `NearbyInteraction`, `WatchConnectivity`, `WatchKit`, `UserNotifications`, `Foundation`).
