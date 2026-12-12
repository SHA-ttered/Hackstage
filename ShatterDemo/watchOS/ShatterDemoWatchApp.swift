import SwiftUI

@main
struct ShatterDemoWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var haptics: HapticService
    @StateObject private var manager: WatchConnectivityManager
    @StateObject private var extendedSession = ExtendedSessionService()
    private let transport: WCWatchTransport

    init() {
        let transport = WCWatchTransport()
        let haptics = HapticService()
        let mockEngine = ShowTimelineEngine(cues: ShowPackData.mockConcertCues, loops: true)
        self.transport = transport
        _haptics = StateObject(wrappedValue: haptics)
        _manager = StateObject(wrappedValue: WatchConnectivityManager(
            transport: transport,
            haptics: haptics,
            mockEngine: mockEngine
        ))
    }

    var body: some Scene {
        WindowGroup {
            LuminanceTrackingView(haptics: haptics) {
                ConcertTabView()
            }
            .environmentObject(manager)
            .onAppear {
                transport.activate()
                haptics.requestAuthorization()
                extendedSession.startIfNeeded()
                manager.startMockConcertIfNeeded()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    extendedSession.startIfNeeded()
                }
            }
        }
    }
}

/// Keeps `HapticService.isLuminanceReduced` in step with wrist-down / Always-On.
private struct LuminanceTrackingView<Content: View>: View {
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    let haptics: HapticService
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .onAppear { haptics.isLuminanceReduced = isLuminanceReduced }
            .onChange(of: isLuminanceReduced) { _, reduced in haptics.isLuminanceReduced = reduced }
    }
}
