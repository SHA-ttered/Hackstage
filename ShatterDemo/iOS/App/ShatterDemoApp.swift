import SwiftUI

@main
struct ShatterDemoApp: App {
    @StateObject private var coordinator: AppCoordinator
    @StateObject private var engine = ShowTimelineEngine()
    @StateObject private var bridge = PresentationBridgeService()
    private let services: AppServices

    init() {
        let services = AppServices.make()
        self.services = services
        // Built and activated here, not in `onAppear`: when the watch's SOS launches the app in the
        // background (phone locked, app not running) no scene connects, so `onAppear` never runs and
        // the message would find no WCSession delegate.
        let coordinator = services.makeCoordinator()
        // The Medic and User apps run as one role only (see `AppEdition`); the demo build starts as Attendee.
        if let role = AppEdition.current.fixedRole, role != coordinator.role {
            coordinator.select(role: role)
        }
        services.activate(for: coordinator)
        _coordinator = StateObject(wrappedValue: coordinator)
    }

    var body: some Scene {
        WindowGroup {
            RootView(engine: engine, bridge: bridge)
                .environmentObject(coordinator)
                .onAppear {
                    engine.onCue = { [weak coordinator] in coordinator?.apply(cue: $0) }
                    bridge.onCue = { [weak coordinator] in coordinator?.apply(cue: $0) }
                    services.requestPermissions()
                }
                .onChange(of: coordinator.role, initial: true) { _, role in
                    // Stewards and Medics scan: a locked scanner can't see a locked Attendee's
                    // (overflow-area) advertisement and gets no repeat discoveries, so keep the screen on.
                    UIApplication.shared.isIdleTimerDisabled = role != .attendee
                }
        }
    }
}
