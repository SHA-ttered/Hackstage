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
        _coordinator = StateObject(wrappedValue: services.makeCoordinator())
    }

    var body: some Scene {
        WindowGroup {
            RootView(engine: engine, bridge: bridge)
                .environmentObject(coordinator)
                .onAppear {
                    engine.onCue = { [weak coordinator] in coordinator?.apply(cue: $0) }
                    bridge.onCue = { [weak coordinator] in coordinator?.apply(cue: $0) }
                    services.activate(for: coordinator)
                }
        }
    }
}
