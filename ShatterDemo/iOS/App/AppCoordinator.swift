import Foundation
import Combine

/// Single source of truth on iOS. Owns role, SOS state, incidents, radar/UWB state and saved songs,
/// and wires the services together (they report back through closures).
@MainActor
final class AppCoordinator: ObservableObject {
    static let savedSongsKey = "savedSongIDs"

    @Published private(set) var role: AppRole = .attendee
    @Published private(set) var sosState: SOSState = .idle
    @Published private(set) var showCancelledBanner = false
    @Published private(set) var incidents: [Incident] = []
    @Published private(set) var relayedPackets: [SOSPacket] = []
    @Published private(set) var proximity: ProximityLevel = .lost
    @Published private(set) var uwbReading: UWBReading?
    /// What the medic must do so UWB can give a direction (Camera Assistance); nil when nothing is needed.
    @Published private(set) var uwbCoaching: UWBCoaching?
    @Published private(set) var isFinding = false
    /// The SOS the medic is finding (nil = any SOS beacon).
    @Published private(set) var findTarget: UInt32?
    @Published private(set) var medicIsNearby = false
    /// Off by default: the Medic hears SOS phones directly as well as Stewards.
    @Published private(set) var relayOnlyMode = false
    @Published private(set) var currentCue: ShowCue?
    @Published private(set) var savedSongIDs: [Int] = []
    @Published private(set) var lastPollVote: (pollID: Int, option: Int)?
    @Published private(set) var zoneID: UInt8 = 2

    let beacon: SOSBeaconing
    let relay: StewardRelaying
    let scanner: MedicScanning
    let uwb: UWBFinding
    let watch: WatchSyncing
    let notifier: LocalNotifying

    private let defaults: UserDefaults
    private let idGenerator: () -> UInt32
    private let clock: () -> Date
    /// Whether the app is on screen. Then a medic token starts UWB at once, without the "Medic is close"
    /// tap, so ranging and the camera calibration start while the medic is still walking over.
    private let isAppActive: @MainActor () -> Bool
    /// The medic token UWB was last started with, so a repeated token write doesn't restart ranging.
    private var autoRunToken: Data?
    private var activePacket: SOSPacket?
    private var medicToken: Data?
    private var rssiFilter = RSSIFilter()

    init(
        beacon: SOSBeaconing,
        relay: StewardRelaying,
        scanner: MedicScanning,
        uwb: UWBFinding,
        watch: WatchSyncing,
        notifier: LocalNotifying,
        defaults: UserDefaults = .standard,
        idGenerator: @escaping () -> UInt32 = { UInt32.random(in: 1...UInt32.max) },
        clock: @escaping () -> Date = Date.init,
        isAppActive: @escaping @MainActor () -> Bool = { false }
    ) {
        self.beacon = beacon
        self.relay = relay
        self.scanner = scanner
        self.uwb = uwb
        self.watch = watch
        self.notifier = notifier
        self.defaults = defaults
        self.idGenerator = idGenerator
        self.clock = clock
        self.isAppActive = isAppActive
        savedSongIDs = defaults.array(forKey: Self.savedSongsKey) as? [Int] ?? []
        wireServices()
    }

    private func wireServices() {
        beacon.onMedicToken = { [weak self] token in self?.medicArrived(token: token) }
        relay.onRelay = { [weak self] packet in self?.upsertRelayed(packet) }
        scanner.onReport = { [weak self] report in
            guard let self else { return }
            incidents = RelayRules.merge(incidents, report)
            if role == .medic { relay.forward(report) }
        }
        scanner.onRSSI = { [weak self] rssi in self?.updateProximity(rssi) }
        scanner.onAttendeeToken = { [weak self] token in self?.uwb.run(peerToken: token) }
        uwb.onUpdate = { [weak self] reading in self?.uwbReading = reading }
        uwb.onCoaching = { [weak self] coaching in self?.uwbCoaching = coaching }
        watch.onMessage = { [weak self] message in self?.receive(message) }
    }

    /// Stops every radio, then starts the ones the role needs:
    /// attendee → nothing (beacon starts on SOS); steward → `relay.start(zone:name: "Steward <zoneID>")`;
    /// medic → `scanner.start(relayOnly:)` + `relay.startForwarding(zone:name: "Medic")`, so the Medic
    /// also relays every SOS its scanner hears.
    func select(role: AppRole) {
        stopAllRadios()
        self.role = role
        switch role {
        case .attendee:
            break
        case .steward:
            relay.start(zone: zoneID, name: "Steward \(zoneID)")
        case .medic:
            scanner.start(relayOnly: relayOnlyMode)
            relay.startForwarding(zone: zoneID, name: "Medic")
        }
    }

    /// Attendee / Steward zone for the simulated floorplan.
    func select(zone: UInt8) {
        zoneID = zone
    }

    /// Phone SOS button events. Applies `SOSFlow`:
    /// `.trigger(id)` → `beacon.start` (active packet, origin = zoneID, timestamp = clock), local UWB token → beacon,
    /// `watch.send(.sosStateSync(activeID: id))`.
    /// `.cancel(id)` → `beacon.update(cancelled packet)`, `watch.send(.sosStateSync(activeID: nil))`, cancelled banner.
    func handle(_ event: SOSFlow.Event) {
        let result = SOSFlow.next(sosState, event, newID: idGenerator)
        sosState = result.state
        for effect in result.effects {
            switch effect {
            case .trigger(let sosID):
                startBeacon(sosID: sosID)
                watch.send(.sosStateSync(activeID: sosID))
            case .cancel(let sosID):
                cancelBeacon(sosID: sosID)
                watch.send(.sosStateSync(activeID: nil))
            case .haptic:
                break   // the phone button gives its own visual feedback
            }
        }
    }

    /// Messages from the paired watch:
    /// `.sosTriggered(id)` → active + beacon start (no echo back to the watch);
    /// `.sosCancelled(id)` → idle + beacon cancel + banner; `.saveSong` → `saveSong`;
    /// `.pollVote` → `lastPollVote`; `.demoReset` → local reset without echo.
    func receive(_ message: WatchMessage) {
        switch message {
        case .sosTriggered(let sosID):
            sosState = .active(sosID: sosID)
            startBeacon(sosID: sosID)
        case .sosCancelled(let sosID):
            sosState = .idle
            cancelBeacon(sosID: sosID)
        case .saveSong(let songID):
            saveSong(songID)
        case .pollVote(let pollID, let option):
            lastPollVote = (pollID, option)
        case .demoReset:
            resetLocalState()
        case .sosStateSync, .medicNearby, .niTokenFromMedic, .niTokenFromWatch, .showCue:
            break   // phone → watch messages, or unused on the phone
        }
    }

    /// Medic only: restarts the scanner with the new mode.
    func setRelayOnly(_ isOn: Bool) {
        relayOnlyMode = isOn
        guard role == .medic else { return }
        scanner.stop()
        scanner.start(relayOnly: isOn)
    }

    /// Medic "Find": `isFinding = true`, `scanner.startFind(sosID:)`, and hands the local UWB token to the scanner.
    /// Switching to another SOS while finding stops UWB and clears the old reading and heat first.
    func startFind(sosID: UInt32? = nil) {
        if isFinding {
            uwb.stop()
            clearFindState()
        }
        isFinding = true
        findTarget = sosID
        rssiFilter = RSSIFilter()
        scanner.startFind(sosID: sosID)
        if let token = uwb.localToken() {
            scanner.sendMedicToken(token)
        }
    }

    /// Medic leaves Find mode: stops UWB, clears reading/proximity, restarts normal scanning.
    func stopFind() {
        isFinding = false
        findTarget = nil
        uwb.stop()
        clearFindState()
        guard role == .medic else { return }
        scanner.stop()
        scanner.start(relayOnly: relayOnlyMode)
    }

    /// Attendee tapped "Medic is close": runs UWB with the stored medic token, clears `medicIsNearby`.
    func attendeeOpenedFromNotification() {
        medicIsNearby = false
        guard let medicToken else { return }
        uwb.run(peerToken: medicToken)
    }

    /// A show cue from `ShowTimelineEngine` / `PresentationBridgeService`: store it and forward to the watch.
    func apply(cue: ShowCue) {
        currentCue = cue
        watch.send(.showCue(cue))
    }

    /// Adds a song once and persists the list in `UserDefaults` under `savedSongsKey`.
    func saveSong(_ songID: Int) {
        guard !savedSongIDs.contains(songID) else { return }
        savedSongIDs = savedSongIDs + [songID]
        defaults.set(savedSongIDs, forKey: Self.savedSongsKey)
    }

    func clearCancelledBanner() {
        showCancelledBanner = false
    }

    /// Clears all SOS, medic, steward and UWB state, stops beacon and UWB, and tells the watch.
    func demoReset() {
        resetLocalState()
        watch.send(.demoReset)
    }

    // MARK: - Private

    private func startBeacon(sosID: UInt32) {
        let packet = SOSPacket(
            sosID: sosID,
            status: .active,
            timestamp: SOSPacket.timestamp(for: clock()),
            originZone: zoneID
        )
        activePacket = packet
        showCancelledBanner = false
        beacon.start(packet: packet)
        if let token = uwb.localToken() {
            beacon.setAttendeeToken(token)
        }
    }

    private func cancelBeacon(sosID: UInt32) {
        let timestamp = SOSPacket.timestamp(for: clock())
        let base = activePacket?.sosID == sosID
            ? activePacket
            : SOSPacket(sosID: sosID, status: .active, timestamp: timestamp, originZone: zoneID)
        guard let base else { return }
        let cancelled = base.cancelled(at: timestamp)
        activePacket = cancelled
        beacon.update(packet: cancelled)
        showCancelledBanner = true
    }

    private func medicArrived(token: Data) {
        medicToken = token
        if case .active(let sosID) = sosState {
            watch.send(.medicNearby(sosID: sosID))
        }
        if isAppActive() {
            // On screen: no tap needed. Start UWB now, once per token.
            medicIsNearby = false
            guard autoRunToken != token else { return }
            autoRunToken = token
            uwb.run(peerToken: token)
            return
        }
        medicIsNearby = true
        notifier.postMedicNearby()
    }

    private func upsertRelayed(_ packet: SOSPacket) {
        guard relayedPackets.contains(where: { $0.sosID == packet.sosID }) else {
            relayedPackets = relayedPackets + [packet]
            return
        }
        relayedPackets = relayedPackets.map { $0.sosID == packet.sosID ? packet : $0 }
    }

    private func updateProximity(_ rssi: Double) {
        rssiFilter = rssiFilter.adding(rssi)
        proximity = ProximityLevel.level(forRSSI: rssiFilter.value, previous: proximity)
    }

    private func clearFindState() {
        uwbReading = nil
        uwbCoaching = nil
        proximity = .lost
        rssiFilter = RSSIFilter()
    }

    private func stopAllRadios() {
        beacon.stop()
        relay.stop()
        scanner.stop()
        uwb.stop()
    }

    private func resetLocalState() {
        beacon.stop()
        uwb.stop()
        sosState = .idle
        activePacket = nil
        medicToken = nil
        autoRunToken = nil
        medicIsNearby = false
        showCancelledBanner = false
        incidents = []
        relayedPackets = []
        isFinding = false
        findTarget = nil
        clearFindState()
        currentCue = nil
        lastPollVote = nil
    }
}
