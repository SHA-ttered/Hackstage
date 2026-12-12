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
    let nodes: NodeListening

    static func make() -> AppServices {
        #if targetEnvironment(simulator)
        AppServices(
            beacon: MockBeacon(), relay: MockRelay(), scanner: ReplayScanner(),
            uwb: MockUWB(), watch: MockWatchSync(), notifier: MockNotifier(),
            nodes: ReplayNodeListener()
        )
        #else
        AppServices(
            beacon: SOSBeaconService(), relay: StewardRelayService(), scanner: MedicScannerService(),
            uwb: UWBFinderService(), watch: WatchSyncService(), notifier: LocalNotificationService(),
            nodes: NodeListenerService()
        )
        #endif
    }

    /// The hall walk on a device; none in the Simulator, whose replayed records follow the path-loss model.
    private static var calibration: FingerprintCalibration? {
        #if targetEnvironment(simulator)
        nil
        #else
        .hall
        #endif
    }

    func makeCoordinator() -> AppCoordinator {
        AppCoordinator(
            beacon: beacon, relay: relay, scanner: scanner, uwb: uwb, watch: watch, notifier: notifier,
            nodes: nodes, calibration: Self.calibration,
            isAppActive: { UIApplication.shared.applicationState == .active }
        )
    }

    /// Launch-time wiring, safe in a background launch (no UI): activates WatchConnectivity and
    /// routes notification taps. Must run from `App.init`, not from a view.
    func activate(for coordinator: AppCoordinator) {
        (notifier as? LocalNotificationService)?.onMedicNearbyTapped = { [weak coordinator] in
            coordinator?.attendeeOpenedFromNotification()
        }
        (watch as? WatchSyncService)?.activate()
    }

    /// Foreground only: the prompts can't be shown while the phone is locked, so ask for
    /// notifications and Bluetooth up front instead of on the first (possibly locked) SOS.
    func requestPermissions() {
        notifier.requestAuthorization()
        (beacon as? SOSBeaconService)?.prepare()
    }
}
