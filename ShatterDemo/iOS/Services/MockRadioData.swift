import Foundation

// Recording, scriptable stand-ins for the hardware services. Used by the Simulator build
// (no BLE/UWB there), SwiftUI previews, and the unit tests.

@MainActor
final class MockBeacon: SOSBeaconing {
    var onMedicToken: ((Data) -> Void)?
    private(set) var startedPackets: [SOSPacket] = []
    private(set) var updatedPackets: [SOSPacket] = []
    private(set) var attendeeTokens: [Data] = []
    private(set) var stopCount = 0

    func start(packet: SOSPacket) { startedPackets.append(packet) }
    func update(packet: SOSPacket) { updatedPackets.append(packet) }
    func setAttendeeToken(_ token: Data) { attendeeTokens.append(token) }
    func stop() { stopCount += 1 }
}

@MainActor
final class MockRelay: StewardRelaying {
    var onRelay: ((SOSPacket) -> Void)?
    var onOriginRSSI: ((Int) -> Void)?
    private(set) var starts: [(zone: UInt8, name: String)] = []
    private(set) var forwardingStarts: [(zone: UInt8, name: String)] = []
    private(set) var forwarded: [PacketReport] = []
    private(set) var stopCount = 0

    func start(zone: UInt8, name: String) { starts.append((zone, name)) }
    func startForwarding(zone: UInt8, name: String) { forwardingStarts.append((zone, name)) }
    func forward(_ report: PacketReport) { forwarded.append(report) }
    func stop() { stopCount += 1 }
}

@MainActor
final class MockScanner: MedicScanning {
    var onReport: ((PacketReport) -> Void)?
    var onRSSI: ((Double) -> Void)?
    var onAttendeeToken: ((Data) -> Void)?
    var onObservations: (([ObservationRecord]) -> Void)?
    var onSignalLost: (() -> Void)?
    var onOriginRSSI: ((Int) -> Void)?
    private(set) var starts: [Bool] = []          // relayOnly flag per start
    private(set) var findCount = 0
    private(set) var findTargets: [UInt32?] = []  // sosID per startFind
    private(set) var medicTokens: [Data] = []
    private(set) var stopCount = 0

    func start(relayOnly: Bool) { starts.append(relayOnly) }
    func startFind(sosID: UInt32?) {
        findCount += 1
        findTargets.append(sosID)
    }
    func sendMedicToken(_ token: Data) { medicTokens.append(token) }
    func stop() { stopCount += 1 }
}

/// Simulator scanner: reports the sample SOS (heard directly) as soon as it starts, so the Medic screen,
/// the location map (fed by `ReplayNodeListener`) and Find can be tried without Bluetooth.
@MainActor
final class ReplayScanner: MedicScanning {
    var onReport: ((PacketReport) -> Void)?
    var onRSSI: ((Double) -> Void)?
    var onAttendeeToken: ((Data) -> Void)?
    var onObservations: (([ObservationRecord]) -> Void)?
    var onSignalLost: (() -> Void)?
    var onOriginRSSI: ((Int) -> Void)?

    func start(relayOnly: Bool) {
        onReport?(PacketReport(packet: MockRadioData.activePacket, via: .direct, rssi: -78, receivedAt: Date()))
    }

    func startFind(sosID: UInt32?) {}
    func sendMedicToken(_ token: Data) {}
    func stop() {}
}

/// Records node listener starts and stops; tests push records through `onRecord`.
@MainActor
final class MockNodeListener: NodeListening {
    var onRecord: ((ObservationRecord) -> Void)?
    private(set) var startCount = 0
    private(set) var stopCount = 0

    func start() { startCount += 1 }
    func stop() { stopCount += 1 }
}

/// Plays `DemoReplay` while started: the Simulator's stand-in for the ESP32 nodes, and the demo backup.
@MainActor
final class ReplayNodeListener: NodeListening {
    static let defaultVictim = Point2D(x: 9.6, y: 7.8)

    var onRecord: ((ObservationRecord) -> Void)?
    private let replay: DemoReplay
    private var timer: Timer?
    private var startedAt = Date()

    init(replay: DemoReplay = DemoReplay(venue: .active, victim: ReplayNodeListener.defaultVictim)) {
        self.replay = replay
    }

    func start() {
        stop()
        startedAt = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1 / DemoReplay.ticksPerSecond, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        replay.records(at: Date().timeIntervalSince(startedAt)).forEach { onRecord?($0) }
    }
}

@MainActor
final class MockUWB: UWBFinding {
    var isSupported: Bool
    var onUpdate: ((UWBReading) -> Void)?
    var onCoaching: ((UWBCoaching?) -> Void)?
    var onLost: (() -> Void)?
    var token: Data?
    private(set) var runTokens: [Data] = []
    private(set) var runFindsDirection: [Bool] = []
    private(set) var prepareDirectionCount = 0
    private(set) var stopCount = 0

    init(isSupported: Bool = true, token: Data? = Data([0xAB, 0xCD])) {
        self.isSupported = isSupported
        self.token = token
    }

    func localToken() -> Data? { isSupported ? token : nil }

    @discardableResult
    func run(peerToken: Data, findsDirection: Bool) -> Bool {
        guard isSupported else { return false }
        runTokens.append(peerToken)
        runFindsDirection.append(findsDirection)
        return true
    }

    func prepareDirection() { prepareDirectionCount += 1 }

    func stop() { stopCount += 1 }
}

@MainActor
final class MockWatchSync: WatchSyncing {
    var onMessage: ((WatchMessage) -> Void)?
    var isReachable = true
    private(set) var sent: [WatchMessage] = []

    func send(_ message: WatchMessage) { sent.append(message) }
}

@MainActor
final class MockNotifier: LocalNotifying {
    private(set) var authorizationRequests = 0
    private(set) var medicNearbyPosts = 0

    func requestAuthorization() { authorizationRequests += 1 }
    func postMedicNearby() { medicNearbyPosts += 1 }
}

/// Sample data for previews and the Simulator.
enum MockRadioData {
    static let sampleTime = Date(timeIntervalSince1970: 1_767_225_600 + 3_600)

    static let activePacket = SOSPacket(
        sosID: 0xC0FFEE, status: .active, timestamp: 3_600, originZone: 2,
        hopCount: 1, finderZone: 2, finderRSSI: -62
    )

    static let sampleIncident = Incident(
        sosID: 0xC0FFEE, originZone: 2, isCancelled: false, lowestHop: 1,
        strongestDirectRSSI: nil,
        finders: [Finder(name: "Steward 3", zone: 2, rssi: -62)],
        firstSeen: sampleTime, lastUpdated: sampleTime
    )

    static let sampleReading = UWBReading(distance: 6.4, direction: Vector3(x: 0.3, y: 0, z: -0.9))

    /// A coordinator wired to mocks (Simulator builds and previews).
    @MainActor
    static func coordinator(defaults: UserDefaults = .standard) -> AppCoordinator {
        AppCoordinator(
            beacon: MockBeacon(), relay: MockRelay(), scanner: MockScanner(),
            uwb: MockUWB(), watch: MockWatchSync(), notifier: MockNotifier(),
            nodes: MockNodeListener(), defaults: defaults
        )
    }
}
