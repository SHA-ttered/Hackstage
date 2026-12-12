import Foundation
import UIKit

/// Picks real radios on a device and recording mocks in the Simulator (no Bluetooth/UWB there),
/// and does the one-time activation the live services need.
@MainActor
struct AppServices {
    let beacon: SOSBeaconing
    let relay: StewardRelaying
    let scanner: MedicScanning
    let uwb: UWBFinding
    let watch: WatchSyncing
    let notifier: LocalNotifying

    static func make() -> AppServices {
        #if targetEnvironment(simulator)
        AppServices(
            beacon: MockBeacon(), relay: MockRelay(), scanner: MockScanner(),
            uwb: MockUWB(), watch: MockWatchSync(), notifier: MockNotifier()
        )
        #else
        AppServices(
            beacon: SOSBeaconService(), relay: StewardRelayService(), scanner: MedicScannerService(),
            uwb: UWBFinderService(), watch: WatchSyncService(), notifier: LocalNotificationService()
        )
        #endif
    }

    func makeCoordinator() -> AppCoordinator {
        AppCoordinator(
            beacon: beacon, relay: relay, scanner: scanner, uwb: uwb, watch: watch, notifier: notifier,
            isAppActive: { UIApplication.shared.applicationState == .active }
        )
    }

    /// Activates WatchConnectivity, asks for notification permission, and routes notification taps.
    func activate(for coordinator: AppCoordinator) {
        (watch as? WatchSyncService)?.activate()
        notifier.requestAuthorization()
        (notifier as? LocalNotificationService)?.onMedicNearbyTapped = { [weak coordinator] in
            coordinator?.attendeeOpenedFromNotification()
        }
    }
}
