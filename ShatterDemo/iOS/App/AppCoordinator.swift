import Foundation
import Combine
import os

/// Single source of truth on iOS. Owns role, SOS state, incidents, radar/UWB state and saved songs,
/// and wires the services together (they report back through closures).
@MainActor
final class AppCoordinator: ObservableObject {
    static let savedSongsKey = "savedSongIDs"
    /// `UserDefaults` keys for who this phone is (cleared by Demo Reset).
    static let userNameKey = "userName"
    static let stationZoneKey = "stationZoneID"
    /// The own check-in (name, zone, time), kept so a relaunch in the background (a watch SOS) still sends the right origin zone.
    static let ownCheckInKey = "ownCheckIn"
    /// The own check-in is re-stamped during an SOS only if an anchor was heard this recently (seconds).
    static let anchorFreshSeconds: TimeInterval = 15
    /// While an SOS is active the own check-in is refreshed this often (seconds).
    static let sosCheckInInterval: TimeInterval = 10
    /// While the app is on screen the own check-in is pushed to the nearest board this often (seconds).
    static let checkInPushInterval: TimeInterval = 30
    /// `UserDefaults` key of the attendee's Safety score (cleared by Demo Reset).
    static let safetyScoreKey = "safetyScore"

    @Published private(set) var role: AppRole = .attendee
    @Published private(set) var sosState: SOSState = .idle
    private var lastWatchSync: WatchSOSSync?
    @Published private(set) var showCancelledBanner = false
    @Published private(set) var incidents: [Incident] = []
    @Published private(set) var relayedPackets: [SOSPacket] = []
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
    /// The zone the anchors put this phone in (or `select(zone:)`); nil until one was heard. No default.
    @Published private(set) var zoneID: UInt8?
    /// Everyone's newest zone. Filled by the radio layer (and tests).
    @Published private(set) var checkIns = CheckInStore()
    /// Which person sent which SOS. Filled by the radio layer and tests.
    @Published private(set) var sosNames: [UInt32: UserName] = [:]
    /// When each station (by zone) was last heard, for the Medic's Stations panel.
    @Published private(set) var stationHeartbeats: [UInt8: Date] = [:]
    /// The attendee's own name, typed on first open. Nil until then.
    @Published private(set) var userName: UserName?
    /// The area this phone is a Station for. Nil until the Station is set up.
    @Published private(set) var stationZoneID: UInt8?
    /// The Medic's own venue plan (display only); nil until one is set up in Venue setup (saved in `UserDefaults`, kept by Demo Reset).
    @Published private(set) var venueLayout: VenueLayout?
    /// Points for sharing a fresh location (`SafetyScore`): +10 at most every 5 min. Saved in `UserDefaults`.
    @Published private(set) var safetyScore: SafetyScore

    let beacon: SOSBeaconing
    let relay: StewardRelaying
    let scanner: MedicScanning
    let uwb: UWBFinding
    let watch: WatchSyncing
    let notifier: LocalNotifying
    let anchorScanner: AnchorScanning
    let checkInPusher: CheckInPushing

    private let defaults: UserDefaults
    private let idGenerator: () -> UInt32
    let clock: () -> Date
    private let scheduleRepeating: RepeatingScheduler
    /// Stops the 10 s own check-in refresh; non-nil while one is running.
    private var cancelCheckInRefresh: (() -> Void)?
    /// Whether the app is on screen. Then a medic token starts UWB at once, without the "Medic is close"
    /// tap, so ranging and the camera calibration start while the medic is still walking over.
    private let isAppActive: @MainActor () -> Bool
    private let uwbLogger = Logger(subsystem: "com.shatter.demo", category: "UWB")
    /// The medic token UWB was last started with, so a repeated token write doesn't restart ranging.
    private var autoRunToken: Data?
    /// The attendee UWB token the beacon serves right now (what the medic reads).
    private var servedToken: Data?
    private var activePacket: SOSPacket?
    private var medicToken: Data?
    /// Not `@Published`: Beacons arrive several times a second; only a zone change reaches the views.
    private var anchorTracker = AnchorTracker()
    private var lastAnchorHeard: Date?
    private var isForeground = false
    /// The anchor the own check-in was first made at (0 = unknown); goes into the record.
    private var ownAnchorID: UInt8 = 0
    /// A push to the nearest board is wanted and waits for a heard anchor.
    private var pushPending = false
    private var cancelPushTimer: (() -> Void)?

    init(
        beacon: SOSBeaconing,
        relay: StewardRelaying,
        scanner: MedicScanning,
        uwb: UWBFinding,
        watch: WatchSyncing,
        notifier: LocalNotifying,
        anchorScanner: AnchorScanning,
        checkInPusher: CheckInPushing? = nil,
        defaults: UserDefaults = .standard,
        idGenerator: @escaping () -> UInt32 = { UInt32.random(in: 1...UInt32.max) },
        clock: @escaping () -> Date = Date.init,
        isAppActive: @escaping @MainActor () -> Bool = { false },
        scheduleRepeating: @escaping RepeatingScheduler = RepeatingTimer.schedule
    ) {
        self.beacon = beacon
        self.relay = relay
        self.scanner = scanner
        self.uwb = uwb
        self.watch = watch
        self.notifier = notifier
        self.anchorScanner = anchorScanner
        self.checkInPusher = checkInPusher ?? MockCheckInPusher()
        self.defaults = defaults
        self.idGenerator = idGenerator
        self.clock = clock
        self.isAppActive = isAppActive
        self.scheduleRepeating = scheduleRepeating
        safetyScore = SafetyScore.load(from: defaults, key: Self.safetyScoreKey)
        userName = defaults.string(forKey: Self.userNameKey).flatMap { UserName($0) }
        stationZoneID = Self.storedStationZone(in: defaults)
        savedSongIDs = defaults.array(forKey: Self.savedSongsKey) as? [Int] ?? []
        venueLayout = VenueLayoutStorage.load(from: defaults)
        restoreOwnCheckIn()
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
        scanner.onAttendeeToken = { [weak self] token in self?.uwb.run(peerToken: token, findsDirection: true) }
        uwb.onUpdate = { [weak self] reading in self?.uwbReading = reading }
        uwb.onCoaching = { [weak self] coaching in self?.uwbCoaching = coaching }
        // A stale UWB reading would keep the compass frozen on screen.
        uwb.onLost = { [weak self] in
            self?.uwbReading = nil
            self?.uwbCoaching = nil
            self?.refreshAttendeeToken()
        }
        watch.onMessage = { [weak self] message in self?.receive(message) }
        anchorScanner.onSighting = { [weak self] sighting in self?.hear(sighting) }
        anchorScanner.onCheckIn = { [weak self] record in self?.receive(record: record) }
    }

    /// Stops every radio, then starts the ones the role needs:
    /// attendee → nothing (beacon starts on SOS); steward (the "Station" screen) → `relay.start(zone:name: "Steward <zone>")`
    /// in the station area (the attendee zone until one is chosen);
    /// medic → `scanner.start(relayOnly:)` + `relay.startForwarding(zone:name: "Medic")`, so the Medic
    /// also relays every SOS its scanner hears.
    func select(role: AppRole) {
        stopAllRadios()
        self.role = role
        switch role {
        case .attendee:
            break
        case .steward:
            relay.start(zone: relayZoneID, name: relayZoneID == SOSPacket.emptyZone ? "Steward" : "Steward \(relayZoneID)")
            relay.announceStation(zone: stationZoneID)
        case .medic:
            uwb.prepareDirection()
            scanner.start(relayOnly: relayOnlyMode)
            relay.startForwarding(zone: relayZoneID, name: "Medic")
        }
        updateAnchorScanning()
    }

    // MARK: - Zone from the ESP32 anchors

    /// The app is on screen (scene phase active) or not. The anchor scanner runs only in the foreground:
    /// a locked or backgrounded phone can't measure anchors, so it keeps its last zone.
    func setForeground(_ isForeground: Bool) {
        guard isForeground != self.isForeground else { return }
        self.isForeground = isForeground
        updateAnchorScanning()
        cancelPushTimer?()
        cancelPushTimer = nil
        guard isForeground else { return }
        cancelPushTimer = scheduleRepeating(Self.checkInPushInterval) { [weak self] in self?.requestPush() }
        requestPush()
    }

    // MARK: - Check-ins through the ESP32 mesh

    /// A CheckIn frame from the mesh (any role). Newest wins, so an older record never replaces a newer one
    /// (the own entry included); a record with an SOS id also names that SOS.
    private func receive(record: CheckInRecord) {
        let result = ingest(checkIn: record.checkIn)
        if record.sosID != 0 { link(sos: record.sosID, to: record.name) }
        if record.name == userName, result == .added || result == .replaced { saveOwnCheckIn() }
    }

    private var ownRecord: CheckInRecord? {
        ownCheckIn.map { CheckInRecord($0, sosID: activePacket?.sosID ?? 0, anchorID: ownAnchorID) }
    }

    /// Triggers (zone change, app active, every 30 s, SOS refresh) ask for a push; it goes out as soon as an
    /// anchor is heard (at once if one is).
    private func requestPush() {
        pushPending = true
        flushPush()
    }

    private func flushPush() {
        guard pushPending, isForeground, let record = ownRecord else { return }
        // Only ESP32 boards have a check-in inbox; station phones are anchors for the zone only.
        let nearest = anchorTracker.liveReadings(at: clock())
            .filter { !GATTProfile.isStationAnchor($0.anchorID) }
            .max { $0.rssi < $1.rssi }
        guard let nearest, let peripheral = anchorScanner.peripheralID(forAnchor: nearest.anchorID) else { return }
        pushPending = false
        checkInPusher.push(record, toPeripheral: peripheral)
        // A live anchor is heard and the app is on screen: a fresh location share.
        awardSafetyPoints()
    }

    /// +`SafetyScore.pointsPerCheckIn` for a fresh location share, at most once per `SafetyScore.minInterval`.
    /// Publishes and saves only when the score changes.
    private func awardSafetyPoints() {
        let next = safetyScore.awarding(at: clock())
        guard next != safetyScore else { return }
        safetyScore = next
        next.save(to: defaults, key: Self.safetyScoreKey)
    }

    private func updateAnchorScanning() {
        anchorScanner.stop()
        anchorTracker = AnchorTracker()
        guard isForeground else { return }
        anchorScanner.start()
    }

    /// One throttled Beacon. Medic and Station only count it as that station's heartbeat; the attendee feeds
    /// the tracker, and a changed zone becomes `select(zone:)` plus the own check-in.
    private func hear(_ sighting: AnchorSighting) {
        guard isForeground else { return }
        guard role == .attendee else {
            stationHeard(zoneID: sighting.zoneID)
            return
        }
        let now = clock()
        lastAnchorHeard = now
        let result = anchorTracker.hearing(sighting, at: now)
        anchorTracker = result.tracker
        defer { flushPush() }
        guard let zone = result.changedZone else { return }
        ownAnchorID = sighting.anchorID
        select(zone: zone)
        // The own check-in comes from a live anchor sighting: a fresh location share.
        if checkInOwn(zoneID: zone) != nil { awardSafetyPoints() }
    }

    private func wholeSeconds(_ date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }

    private func saveOwnCheckIn() {
        guard let checkIn = ownCheckIn else { return }
        defaults.set(
            ["name": checkIn.name.letters, "zone": Int(checkIn.zoneID), "time": checkIn.time.timeIntervalSince1970],
            forKey: Self.ownCheckInKey
        )
    }

    /// Brings back the saved own check-in when it is the current name's and its zone is in the catalog.
    private func restoreOwnCheckIn() {
        guard let userName, let saved = defaults.dictionary(forKey: Self.ownCheckInKey),
              saved["name"] as? String == userName.letters,
              let zone = (saved["zone"] as? Int).flatMap({ UInt8(exactly: $0) }),
              ZoneCatalog.standard.zone(id: zone) != nil,
              let time = saved["time"] as? Double else { return }
        checkIns = checkIns.merging(CheckIn(name: userName, zoneID: zone, time: Date(timeIntervalSince1970: time))).store
        zoneID = zone
    }

    /// Station heartbeats closer together than this are ignored (no re-render for each one).
    static let stationHeartbeatMinInterval: TimeInterval = 1

    /// A check-in from the radio layer. Publishes only when the store changes; the result tells the caller
    /// whether the check-in was stale (the sender should delete its obsolete entry).
    @discardableResult
    func ingest(checkIn: CheckIn) -> CheckInMergeResult {
        let merged = checkIns.merging(checkIn)
        switch merged.result {
        case .added, .replaced:
            checkIns = merged.store
            syncWatchSOS()
        case .unchanged, .rejectedStale: break
        }
        return merged.result
    }

    /// Says whose SOS this is. A repeat changes nothing.
    func link(sos sosID: UInt32, to name: UserName) {
        guard sosNames[sosID] != name else { return }
        sosNames = sosNames.merging([sosID: name]) { _, new in new }
    }

    func name(forSOS sosID: UInt32) -> UserName? {
        sosNames[sosID]
    }

    /// The newest check-in of the person who sent this SOS.
    func checkIn(forSOS sosID: UInt32) -> CheckIn? {
        sosNames[sosID].flatMap { checkIns.checkIn(for: $0) }
    }

    /// A station (anchor phone or ESP32) in `zoneID` was heard now. Unknown zones and rapid repeats are ignored.
    func stationHeard(zoneID: UInt8) {
        let now = clock()
        guard ZoneCatalog.standard.zone(id: zoneID) != nil else { return }
        if let last = stationHeartbeats[zoneID], now.timeIntervalSince(last) < Self.stationHeartbeatMinInterval { return }
        stationHeartbeats = stationHeartbeats.merging([zoneID: now]) { _, new in new }
    }

    func setVenueLayout(_ layout: VenueLayout?) {
        guard layout != venueLayout else { return }
        venueLayout = layout
        VenueLayoutStorage.save(layout, to: defaults)
    }

    /// The Medic's layout, or the default one built from the zone list.
    var displayLayout: VenueLayout {
        venueLayout ?? .standard()
    }

    /// Attendee / Steward zone for the simulated floorplan.
    func select(zone: UInt8) {
        guard zone != zoneID else { return }
        zoneID = zone
    }

    /// The zone the relay announces: the Station's area, else the own check-in zone, else unknown (never a default).
    private var relayZoneID: UInt8 { stationZoneID ?? ownCheckIn?.zoneID ?? zoneID ?? SOSPacket.emptyZone }

    // MARK: - Identity and own check-in

    func set(userName name: UserName) {
        guard name != userName else { return }
        userName = name
        defaults.set(name.letters, forKey: Self.userNameKey)
    }

    /// Chooses the Station's area (zones outside the catalog are refused) and restarts the relay when running.
    func setStationZone(_ zone: UInt8) {
        guard ZoneCatalog.standard.zone(id: zone) != nil, zone != stationZoneID else { return }
        stationZoneID = zone
        defaults.set(Int(zone), forKey: Self.stationZoneKey)
        if role == .steward { select(role: .steward) }
    }

    /// This person's newest check-in.
    var ownCheckIn: CheckIn? {
        userName.flatMap { checkIns.checkIn(for: $0) }
    }

    /// The attendee's own zone line ("You're at the Bar", "SOS sent · Bar"); "Finding your area…" before the first check-in.
    var ownLocation: ZoneLocationPresentation {
        ZoneLocationPresentation(zoneID: ownCheckIn?.zoneID, checkInTime: ownCheckIn?.time, now: clock(), catalog: .standard)
    }

    /// "I'm at zone X now" for the own name, with the time now. Nil when there is no name or no such zone.
    /// The radio layer's roaming result calls this.
    @discardableResult
    func checkInOwn(zoneID: UInt8) -> CheckInMergeResult? {
        guard let userName, ZoneCatalog.standard.zone(id: zoneID) != nil else { return nil }
        let result = ingest(checkIn: CheckIn(name: userName, zoneID: zoneID, time: wholeSeconds(clock())))
        saveOwnCheckIn()
        if result == .added || result == .replaced { requestPush() }
        return result
    }

    /// Repeats the newest own check-in with the time now. Never invents an area, and only while an
    /// anchor was heard in the last `anchorFreshSeconds` (otherwise the phone may have left the area).
    private func refreshOwnCheckIn() {
        guard let zone = ownCheckIn?.zoneID, let heard = lastAnchorHeard,
              clock().timeIntervalSince(heard) <= Self.anchorFreshSeconds else { return }
        checkInOwn(zoneID: zone)
    }

    /// An SOS began: name it, and keep the own check-in fresh every `sosCheckInInterval` until it ends.
    private func beginOwnSOS(sosID: UInt32) {
        guard let userName else { return }
        link(sos: sosID, to: userName)
        refreshOwnCheckIn()
        guard cancelCheckInRefresh == nil else { return }
        cancelCheckInRefresh = scheduleRepeating(Self.sosCheckInInterval) { [weak self] in self?.refreshOwnCheckIn() }
    }

    /// The own zone's name, for the watch caption. Nil before the first check-in.
    private var ownZoneName: String? {
        ownCheckIn.flatMap { ZoneCatalog.standard.zone(id: $0.zoneID) }?.name
    }

    /// Mirrors the active SOS and the own zone name to the watch, only when they differ from what it last got.
    /// `force` sends even with no zone (the first message of a phone-started SOS).
    private func syncWatchSOS(force: Bool = false) {
        guard case .active(let sosID) = sosState else { return }
        let sync = WatchSOSSync(sosID: sosID, zoneName: ownZoneName)
        guard sync != lastWatchSync, force || sync.zoneName != nil else { return }
        lastWatchSync = sync
        watch.send(.sosStateSync(activeID: sosID, zoneName: sync.zoneName))
    }

    private struct WatchSOSSync: Equatable {
        let sosID: UInt32
        let zoneName: String?
    }

    private func endOwnSOS() {
        lastWatchSync = nil
        cancelCheckInRefresh?()
        cancelCheckInRefresh = nil
    }

    private static func storedStationZone(in defaults: UserDefaults) -> UInt8? {
        (defaults.object(forKey: stationZoneKey) as? Int)
            .flatMap { UInt8(exactly: $0) }
            .flatMap { ZoneCatalog.standard.zone(id: $0) }?.id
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
                syncWatchSOS(force: true)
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
    /// Switching to another SOS while finding stops UWB and clears the old reading first.
    func startFind(sosID: UInt32? = nil) {
        if isFinding {
            uwb.stop()
            clearFindState()
        }
        isFinding = true
        findTarget = sosID
        scanner.startFind(sosID: sosID)
        if let token = uwb.localToken() {
            scanner.sendMedicToken(token)
        }
    }

    /// Medic leaves Find mode: stops UWB, clears the reading, restarts normal scanning.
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
        refreshAttendeeToken()
        guard let medicToken else { return }
        uwb.run(peerToken: medicToken, findsDirection: false)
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

    /// The attendee's zone is the closest anchor's zone (the own check-in); unknown until an anchor was heard.
    private var sosOriginZone: UInt8 { ownCheckIn?.zoneID ?? ZoneCatalog.unknownZoneID }

    private func startBeacon(sosID: UInt32) {
        let packet = SOSPacket(
            sosID: sosID,
            status: .active,
            timestamp: SOSPacket.timestamp(for: clock()),
            originZone: sosOriginZone
        )
        activePacket = packet
        showCancelledBanner = false
        beginOwnSOS(sosID: sosID)
        syncWatchSOS()
        beacon.start(packet: packet)
        if let token = uwb.localToken() {
            servedToken = token
            beacon.setAttendeeToken(token)
        }
    }

    private func cancelBeacon(sosID: UInt32) {
        endOwnSOS()
        let timestamp = SOSPacket.timestamp(for: clock())
        let base = activePacket?.sosID == sosID
            ? activePacket
            : SOSPacket(sosID: sosID, status: .active, timestamp: timestamp, originZone: sosOriginZone)
        guard let base else { return }
        let cancelled = base.cancelled(at: timestamp)
        activePacket = cancelled
        beacon.update(packet: cancelled)
        showCancelledBanner = true
    }

    private func medicArrived(token: Data) {
        uwbLogger.notice("Attendee got medic UWB token (\(token.count) B), app active \(self.isAppActive())")
        medicToken = token
        refreshAttendeeToken()
        if case .active(let sosID) = sosState {
            watch.send(.medicNearby(sosID: sosID))
        }
        if isAppActive() {
            // On screen: no tap needed. Start UWB now, once per token.
            medicIsNearby = false
            guard autoRunToken != token else { return }
            autoRunToken = token
            uwb.run(peerToken: token, findsDirection: false)
            return
        }
        medicIsNearby = true
        notifier.postMedicNearby()
    }

    /// Attendee with an SOS on: iOS can end the UWB session while the SOS stays on (a long SOS), and the
    /// next session has a new token. Then the beacon must serve the new token (the medic re-reads it), and
    /// ranging must run again with the medic's token. No change while the session is the same one.
    private func refreshAttendeeToken() {
        guard case .active = sosState, let token = uwb.localToken(), token != servedToken else { return }
        servedToken = token
        beacon.setAttendeeToken(token)
        autoRunToken = nil
        guard let medicToken, isAppActive() else { return }
        autoRunToken = medicToken
        uwb.run(peerToken: medicToken, findsDirection: false)
    }

    private func upsertRelayed(_ packet: SOSPacket) {
        guard relayedPackets.contains(where: { $0.sosID == packet.sosID }) else {
            relayedPackets = relayedPackets + [packet]
            return
        }
        relayedPackets = relayedPackets.map { $0.sosID == packet.sosID ? packet : $0 }
    }

    private func clearFindState() {
        uwbReading = nil
        uwbCoaching = nil
    }

    private func stopAllRadios() {
        beacon.stop()
        relay.stop()
        scanner.stop()
        uwb.stop()
    }

    private func resetLocalState() {
        endOwnSOS()
        userName = nil
        stationZoneID = nil
        zoneID = nil
        defaults.removeObject(forKey: Self.userNameKey)
        defaults.removeObject(forKey: Self.ownCheckInKey)
        anchorTracker = AnchorTracker()
        lastAnchorHeard = nil
        ownAnchorID = 0
        pushPending = false
        defaults.removeObject(forKey: Self.stationZoneKey)
        safetyScore = SafetyScore()
        defaults.removeObject(forKey: Self.safetyScoreKey)
        beacon.stop()
        uwb.stop()
        sosState = .idle
        activePacket = nil
        medicToken = nil
        autoRunToken = nil
        servedToken = nil
        medicIsNearby = false
        showCancelledBanner = false
        incidents = []
        relayedPackets = []
        isFinding = false
        findTarget = nil
        clearFindState()
        currentCue = nil
        lastPollVote = nil
        checkIns = CheckInStore()
        sosNames = [:]
        stationHeartbeats = [:]
    }
}
