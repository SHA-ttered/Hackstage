import Foundation
import CoreBluetooth
import os

/// Medic scanner: publishes packet reports (relay and/or direct), drives the RSSI radar in Find mode,
/// and swaps UWB tokens over GATT once the attendee is close.
@MainActor
final class MedicScannerService: NSObject, MedicScanning {
    /// Smoothed RSSI at or above which the Medic connects to swap UWB tokens: as soon as it's "warm",
    /// so UWB is already running by the time the medic is close (it only reports once in range).
    static let tokenSwapRSSI: Double = -85
    /// Wait before trying the token swap again after an attempt that didn't complete.
    static let swapRetryInterval: TimeInterval = 3
    /// Minimum gap between two reads of the same advertiser.
    static let rereadInterval: TimeInterval = 2

    var onReport: ((PacketReport) -> Void)?
    var onRSSI: ((Double) -> Void)?
    var onAttendeeToken: ((Data) -> Void)?
    var onObservations: (([ObservationRecord]) -> Void)?
    var onSignalLost: (() -> Void)?
    var onOriginRSSI: ((Int) -> Void)?

    /// Find mode: with no advertisement from the followed beacon for this long, the radar is reset
    /// instead of staying on its last level (a locked phone advertises slowly, so not too short).
    static let signalTimeout: TimeInterval = 6

    private var signalWatchdog: Task<Void, Never>?
    private let logger = Logger(subsystem: "com.shatter.demo", category: "UWB")
    private let reader = BLEPacketReader()
    private var relayOnly = true
    private var isFinding = false
    private var medicToken: Data?
    private var radarFilter = RSSIFilter()
    /// The swap is done only once the attendee's token was read AND the attendee accepted ours;
    /// until then it is retried every `swapRetryInterval`.
    private var attendeeTokenDelivered = false
    /// The attendee token UWB was last started with; a different one (the SOS phone's UWB was reset) restarts it.
    private var deliveredAttendeeToken: Data?
    private var medicTokenWritten = false
    private var lastSwapAttempt: Date?
    private var tokensSwapped: Bool { attendeeTokenDelivered && medicTokenWritten }
    private var lastRead: [UUID: Date] = [:]
    private var lastRSSI: [UUID: Int] = [:]
    private var names: [UUID: String] = [:]
    /// SOS currently being found (nil = any), and which SOS each origin advertiser belongs to
    /// (learned from its packet reads).
    private var findTarget: UInt32?
    private var originSOSIDs: [UUID: UInt32] = [:]

    func start(relayOnly: Bool) {
        self.relayOnly = relayOnly
        isFinding = false
        reader.onDiscover = { [weak self] peripheral, service, name, rssi in
            self?.discovered(peripheral, service: service, name: name, rssi: rssi)
        }
        reader.onRead = { [weak self] peripheral, service, characteristic, value in
            self?.read(value, characteristic: characteristic, from: peripheral, service: service)
        }
        reader.onWrite = { [weak self] _, characteristic, succeeded in
            guard characteristic == CBUUID(string: GATTProfile.medicTokenCharacteristic) else { return }
            self?.logger.notice("Medic token write to attendee: \(succeeded ? "ok" : "failed", privacy: .public)")
            guard succeeded else { return }
            self?.medicTokenWritten = true
        }
        rescan()
    }

    func startFind(sosID: UInt32?) {
        isFinding = true
        signalWatchdog?.cancel()
        findTarget = sosID
        resetSwap()
        radarFilter = RSSIFilter()
        rescan()
    }

    func sendMedicToken(_ token: Data) {
        medicToken = token
    }

    func stop() {
        reader.stop()
        signalWatchdog?.cancel()
        signalWatchdog = nil
        isFinding = false
        findTarget = nil
        resetSwap()
        lastRead = [:]
    }

    /// Services to scan: relay-only and not finding → [relay]; otherwise [relay, origin].
    static func scanServices(relayOnly: Bool, finding: Bool) -> [String] {
        relayOnly && !finding
            ? [GATTProfile.sosRelayService]
            : [GATTProfile.sosRelayService, GATTProfile.sosOriginService]
    }

    /// Decodes a packet read from `service` into a report. `SOS_RELAY` → `.relay(stewardName: peerName)`,
    /// `SOS_ORIGIN` → `.direct`; unknown services or undecodable data → nil.
    static func report(
        from data: Data,
        service: String,
        peerName: String,
        rssi: Int8,
        at date: Date
    ) -> PacketReport? {
        let path: ReportPath
        switch CBUUID(string: service) {
        case CBUUID(string: GATTProfile.sosRelayService): path = .relay(stewardName: peerName)
        case CBUUID(string: GATTProfile.sosOriginService): path = .direct
        default: return nil
        }
        guard let packet = try? SOSPacket.decode(data) else { return nil }
        return PacketReport(packet: packet, via: path, rssi: rssi, receivedAt: date)
    }

    /// What to read from an advertiser: relays (steward posts) also serve their own listener record.
    /// `refreshingToken`: the followed SOS phone after the swap, whose UWB token is read again in case it changed.
    static func readCharacteristics(for service: CBUUID, refreshingToken: Bool = false) -> [CBUUID] {
        let packet = CBUUID(string: GATTProfile.packetCharacteristic)
        if service == CBUUID(string: GATTProfile.sosOriginService) {
            return refreshingToken ? [packet, CBUUID(string: GATTProfile.niTokenCharacteristic)] : [packet]
        }
        guard service == CBUUID(string: GATTProfile.sosRelayService) else { return [packet] }
        return [packet, CBUUID(string: GATTProfile.observationsCharacteristic)]
    }

    /// Whether a token read from the SOS phone should (re)start UWB: not empty and not the one already used.
    static func isNewAttendeeToken(_ value: Data, delivered: Data?) -> Bool {
        !value.isEmpty && value != delivered
    }

    /// A steward's `ObservationList`, or nil when it does not decode.
    static func records(fromObservations data: Data) -> [ObservationRecord]? {
        try? ObservationList.decode(data).records
    }

    /// Whether an origin advertiser drives the radar and token swap in Find mode: always when no SOS is
    /// targeted, otherwise only once its packet showed the targeted `sosID`.
    static func followsInFind(knownSOSID: UInt32?, target: UInt32?) -> Bool {
        guard let target else { return true }
        return knownSOSID == target
    }

    /// Whether a new swap attempt may start: never tried, or the last try is `swapRetryInterval` old.
    static func canRetrySwap(lastAttempt: Date?, now: Date) -> Bool {
        guard let lastAttempt else { return true }
        return now.timeIntervalSince(lastAttempt) >= swapRetryInterval
    }

    /// Whether the smoothed radar RSSI is close enough to connect and swap tokens.
    static func shouldSwapTokens(smoothedRSSI: Double?) -> Bool {
        guard let smoothedRSSI else { return false }
        return smoothedRSSI >= tokenSwapRSSI
    }

    // MARK: - Private

    private func resetSwap() {
        attendeeTokenDelivered = false
        deliveredAttendeeToken = nil
        medicTokenWritten = false
        lastSwapAttempt = nil
    }

    /// Restarted by every radar sample; fires once the followed beacon has been silent for `signalTimeout`.
    private func restartSignalWatchdog() {
        signalWatchdog?.cancel()
        signalWatchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.signalTimeout))
            guard !Task.isCancelled, let self, self.isFinding else { return }
            self.radarFilter = RSSIFilter()
            self.onSignalLost?()
        }
    }

    private func rescan() {
        reader.scan(for: Self.scanServices(relayOnly: relayOnly, finding: isFinding))
    }

    private func discovered(_ peripheral: CBPeripheral, service: CBUUID, name: String, rssi: Int) {
        let id = peripheral.identifier
        lastRSSI[id] = rssi
        names[id] = name
        let isOrigin = service == CBUUID(string: GATTProfile.sosOriginService)
        if isOrigin { onOriginRSSI?(rssi) }
        if isFinding && isOrigin && Self.followsInFind(knownSOSID: originSOSIDs[id], target: findTarget) {
            radarFilter = radarFilter.adding(Double(rssi))
            onRSSI?(Double(rssi))
            restartSignalWatchdog()
            if !tokensSwapped, let medicToken, Self.shouldSwapTokens(smoothedRSSI: radarFilter.value),
               Self.canRetrySwap(lastAttempt: lastSwapAttempt, now: Date()),
               !reader.isConnecting(peripheral) {
                lastSwapAttempt = Date()
                lastRead[id] = Date()
                reader.connect(peripheral, plan: BLEReadPlan(
                    service: service,
                    readCharacteristics: [CBUUID(string: GATTProfile.packetCharacteristic),
                                          CBUUID(string: GATTProfile.niTokenCharacteristic)],
                    write: (CBUUID(string: GATTProfile.medicTokenCharacteristic), medicToken)
                ))
                return
            }
        }
        guard !reader.isConnecting(peripheral) else { return }
        if let last = lastRead[id], Date().timeIntervalSince(last) < Self.rereadInterval { return }
        lastRead[id] = Date()
        let refreshesToken = isFinding && isOrigin && tokensSwapped
            && Self.followsInFind(knownSOSID: originSOSIDs[id], target: findTarget)
        reader.connect(peripheral, plan: BLEReadPlan(
            service: service,
            readCharacteristics: Self.readCharacteristics(for: service, refreshingToken: refreshesToken),
            write: nil
        ))
    }

    private func read(_ value: Data, characteristic: CBUUID, from peripheral: CBPeripheral, service: CBUUID) {
        if characteristic == CBUUID(string: GATTProfile.observationsCharacteristic) {
            if let records = Self.records(fromObservations: value) { onObservations?(records) }
            return
        }
        if characteristic == CBUUID(string: GATTProfile.niTokenCharacteristic) {
            // Start UWB once per token: a retry or a refresh read of the same token must not restart ranging,
            // but a new token (iOS reset UWB on the SOS phone during a long SOS) must.
            guard Self.isNewAttendeeToken(value, delivered: deliveredAttendeeToken) else { return }
            logger.notice("Medic read attendee UWB token (\(value.count) B), starting UWB")
            attendeeTokenDelivered = true
            deliveredAttendeeToken = value
            onAttendeeToken?(value)
            return
        }
        let id = peripheral.identifier
        guard let report = Self.report(
            from: value,
            service: service.uuidString,
            peerName: names[id] ?? "Steward",
            rssi: Int8(clamping: lastRSSI[id] ?? -100),
            at: Date()
        ) else { return }
        if report.via == .direct { originSOSIDs[id] = report.packet.sosID }
        onReport?(report)
    }
}
