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
    /// Station phones: advertise the area (`GATTProfile.stationZoneService`) so attendees use this phone as an
    /// anchor and the Medic sees it online. Nil stops announcing.
    func announceStation(zone: UInt8?)
    /// Medic mode: advertises as a relay but does no scanning of its own; packets come in through `forward(_:)`.
    func startForwarding(zone: UInt8, name: String)
    /// Relays a packet the Medic scanner read, with the same rules as a Steward's own reads.
    func forward(_ report: PacketReport)
    func stop()
}

/// Medic scanner and token swap (`MedicScannerService`, CBCentralManager).
@MainActor
protocol MedicScanning: AnyObject {
    var onReport: ((PacketReport) -> Void)? { get set }
    var onAttendeeToken: ((Data) -> Void)? { get set }
    func start(relayOnly: Bool)
    /// Enters Find mode. With an `sosID`, only that SOS's beacon drives the token swap;
    /// nil follows any SOS beacon (the original behaviour).
    func startFind(sosID: UInt32?)
    func sendMedicToken(_ token: Data)
    func stop()
}

/// ESP32 anchor Beacons (`AnchorScannerService`, CBCentralManager): which zone anchor is heard, how strongly.
/// Runs only while the app is in the foreground (a locked phone can't measure anchors).
@MainActor
protocol AnchorScanning: AnyObject {
    /// One decoded, throttled Beacon (about 2 per anchor per second at most).
    var onSighting: ((AnchorSighting) -> Void)? { get set }
    /// A CheckIn frame from the ESP32 mesh that is newer than the last one seen for that name.
    var onCheckIn: ((CheckInRecord) -> Void)? { get set }
    /// The Bluetooth identifier of the board last heard as `anchorID` (what `CheckInPushing` connects to).
    func peripheralID(forAnchor anchorID: UInt8) -> UUID?
    func start()
    func stop()
}

/// Writes the own check-in to an ESP32's `checkInInbox` (`CheckInPusher`): connect, write with response,
/// disconnect. Failures are quiet; the next trigger retries.
@MainActor
protocol CheckInPushing: AnyObject {
    func push(_ record: CheckInRecord, toPeripheral id: UUID)
}

/// UWB ranging (`UWBFinderService`, NISession).
@MainActor
protocol UWBFinding: AnyObject {
    var isSupported: Bool { get }
    var onUpdate: ((UWBReading) -> Void)? { get set }
    /// Camera Assistance coaching: what the user must do before direction is available; nil once it works.
    var onCoaching: ((UWBCoaching?) -> Void)? { get set }
    /// The peer stopped ranging (its phone was locked, it went out of range, or it ended the session):
    /// the last reading is stale.
    var onLost: (() -> Void)? { get set }
    /// The archived local `NIDiscoveryToken`, or nil when UWB is unsupported.
    func localToken() -> Data?
    /// Starts ranging with the peer's archived token. Returns false if unsupported or the token is invalid.
    /// `findsDirection`: turn on camera assistance, which newer iPhones need for a direction (the medic's
    /// arrow). The attendee only needs distance, so it ranges without the camera.
    @discardableResult func run(peerToken: Data, findsDirection: Bool) -> Bool
    /// Asks for the camera access that direction needs, ahead of the first SOS (no-op once answered).
    func prepareDirection()
    func stop()
}

/// What Camera Assistance needs from the medic before UWB can give a direction
/// (from `NIAlgorithmConvergenceStatus.notConverged` reasons).
enum UWBCoaching: Equatable, Sendable {
    case moreLight
    case sideToSide
    case upAndDown
    case moveAround

    /// One instruction at a time, most blocking first: light, then horizontal, vertical, general movement.
    /// Not converged with no known reason → `.moveAround`.
    static func from(lighting: Bool, horizontal: Bool, vertical: Bool, movement: Bool) -> UWBCoaching {
        if lighting { return .moreLight }
        if horizontal { return .sideToSide }
        if vertical { return .upAndDown }
        return .moveAround
    }

    var text: String {
        switch self {
        case .moreLight: "Need more light"
        case .sideToSide: "Move your phone side to side"
        case .upAndDown: "Move your phone up and down"
        case .moveAround: "Walk a few steps, phone up"
        }
    }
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
