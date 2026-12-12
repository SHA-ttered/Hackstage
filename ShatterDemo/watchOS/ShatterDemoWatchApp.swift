import SwiftUI

@main
struct ShatterDemoWatchApp: App {
    @StateObject private var haptics: HapticService
    @StateObject private var manager: WatchConnectivityManager
    private let transport: WCWatchTransport

    init() {
        let transport = WCWatchTransport()
        let haptics = HapticService()
        self.transport = transport
        _haptics = StateObject(wrappedValue: haptics)
        _manager = StateObject(wrappedValue: WatchConnectivityManager(transport: transport, haptics: haptics))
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
