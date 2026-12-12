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
- **Watch UX (`ConcertTabView`):** Mirrors Apple's Fitness/Workout 2D paging — vertical `.verticalPage` between buttonless `AmbientVisualPage` and `NowPlayingPage` (album art + 1-tap local Save Song), and swipe left to `SOSHoldView`. `ExtendedSessionService` (`WKExtendedRuntimeSession`, `mindfulness` mode in `watchOS/Info.plist`) keeps the app frontmost in AOD, resting on `NowPlayingPage` (black background, large thumbnail + title only) and jumping back to `AmbientVisualPage` on wake.
- **No Unsolicited Dependencies:** Stick to built-in Apple frameworks (`SwiftUI`, `Combine`, `CoreBluetooth`, `NearbyInteraction`, `WatchConnectivity`, `WatchKit`, `UserNotifications`, `Foundation`).
- **Keep this file current:** Any change to architecture, guardrails, build/test setup, or a lesson learned from a bug fix must be reflected here in the same change.

## Implementation Notes & Lessons Learned

- **UWB direction arrow (`iOS/Services/UWBFinderService.swift`, `Shared/Presentation.swift`):** On newer iPhones `NINearbyObject.direction` is `nil` unless `NINearbyPeerConfiguration.isCameraAssistanceEnabled = true` (gated on `NISession.deviceCapabilities.supportsCameraAssistance`). This needs `NSCameraUsageDescription` in `iOS/Info.plist` (the iOS target uses a real `Info.plist` via `INFOPLIST_FILE`, not `INFOPLIST_KEY_` settings). `CompassPresentation.arrowRadians` uses `atan2(x, -z)` of `direction`, falling back to `horizontalAngle`; the "?" shows only when both are `nil`. The direction can only be tested on two physical UWB iPhones, with the medic phone upright and its camera unobstructed.
- **SOS hold (`Shared/SOSHoldGesture.swift`, shared by watch `SOSHoldView` and phone `PhoneSOSButton`):** Track the press with `onLongPressGesture(minimumDuration: .infinity, maximumDistance: .infinity, perform: {}, onPressingChanged:)`, because it reports `false` on both lift-off and system cancellation. Do **not** use `DragGesture.onEnded`, which misses cancellation (watch paging), so a single tap ran the ring to 100%. Do **not** use `@GestureState` in this modifier either: it crashed the app at launch (`Fatal error: no current update to enqueue action to`). The 3 s timing lives in `SOSHoldDriver` (`SOSFlow.holdDuration`). In `watchOS/Views/SOSHoldView.swift`, keep `holdLayer` permanently mounted (hidden and `.allowsHitTesting(false)` during `.countdown`/`.active`) so `SOSHoldGesture`'s 20 Hz ticker stays alive through `5 → 1` instead of stalling at 5; hide the watchOS status clock only during `.countdown` via `.toolbar(isCountdown ? .hidden : .visible, for: .navigationBar)` inside `NavigationStack`.
- **Watch polls & AOD (`watchOS/Views/ConcertTabView.swift`, `watchOS/Services/WatchConnectivityManager.swift`):** Gate the poll `.sheet(item:)` on `!isLuminanceReduced`, `page != .sos`, and `sosState == .idle` (never stack two `.sheet` modifiers on the same view, and never present a sheet in AOD or on the SOS tab). A cue with `pollID == nil` clears `activePoll`. `Shared/ShowTimelineEngine.swift` supports `loops: Bool` and drives both the iOS backup and the standalone Watch mock concert fallback (which auto-stops on the first live `.showCue` from iPhone).
- **Tests:** Tests use **Swift Testing** (`@Suite`/`@Test`), not XCTest. The `ShatterDemo` scheme runs `ShatterDemoTests` (251 tests) and the `ShatterDemoWatch` scheme runs `ShatterDemoWatchTests` (32 tests). The XCTest summary line `Executed 0 tests` is expected and misleading; look for `✔ Test run with N tests … passed` instead. Example: `xcodebuild test -project ShatterDemo.xcodeproj -scheme ShatterDemo -destination 'platform=iOS Simulator,name=iPhone 18 Pro' CODE_SIGNING_ALLOWED=NO`.
