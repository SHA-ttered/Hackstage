import Foundation

// Small protocols in front of each Apple-hardware service so `AppCoordinator` can be unit-tested
// with the recording mocks in `MockRadioData.swift`. Services report back through closures.

/// Attendee beacon (`SOSBeaconService`, CBPeripheralManager).
@MainActor
protocol SOSBeaconing: AnyObject {
    var onMedicToken: ((Data) -> Void)? { get set }
    func start(packet: SOSPacket)
    /// Replaces the served packet and notifies subscribers (used for the cancel).
    func update(packet: SOSPacket)
    func setAttendeeToken(_ token: Data)
    func stop()
}

/// Steward finder/relay (`StewardRelayService`, central + peripheral).
@MainActor
protocol StewardRelaying: AnyObject {
    var onRelay: ((SOSPacket) -> Void)? { get set }
    func start(zone: UInt8, name: String)
    func stop()
}

/// Medic scanner, radar and token swap (`MedicScannerService`, CBCentralManager).
@MainActor
protocol MedicScanning: AnyObject {
    var onReport: ((PacketReport) -> Void)? { get set }
    var onRSSI: ((Double) -> Void)? { get set }
    var onAttendeeToken: ((Data) -> Void)? { get set }
    func start(relayOnly: Bool)
    /// Enters Find mode. With an `sosID`, only that SOS's beacon drives the radar and the token swap;
    /// nil follows any SOS beacon (the original behaviour).
    func startFind(sosID: UInt32?)
    func sendMedicToken(_ token: Data)
    func stop()
}

/// UWB ranging (`UWBFinderService`, NISession).
@MainActor
protocol UWBFinding: AnyObject {
    var isSupported: Bool { get }
    var onUpdate: ((UWBReading) -> Void)? { get set }
    /// The archived local `NIDiscoveryToken`, or nil when UWB is unsupported.
    func localToken() -> Data?
    /// Starts ranging with the peer's archived token. Returns false if unsupported or the token is invalid.
    @discardableResult func run(peerToken: Data) -> Bool
    func stop()
}

/// Phone side of WatchConnectivity (`WatchSyncService`).
@MainActor
protocol WatchSyncing: AnyObject {
    var onMessage: ((WatchMessage) -> Void)? { get set }
    var isReachable: Bool { get }
    func send(_ message: WatchMessage)
}

/// Local notifications (`LocalNotificationService`).
@MainActor
protocol LocalNotifying: AnyObject {
    func requestAuthorization()
    func postMedicNearby()
}
