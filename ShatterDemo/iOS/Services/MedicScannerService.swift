import Foundation
import CoreBluetooth

/// Medic scanner: publishes packet reports (relay and/or direct), drives the RSSI radar in Find mode,
/// and swaps UWB tokens over GATT once the attendee is close.
@MainActor
final class MedicScannerService: NSObject, MedicScanning {
    /// Smoothed RSSI at or above which the Medic connects to swap UWB tokens (~10 m).
    static let tokenSwapRSSI: Double = -75
    /// Minimum gap between two reads of the same advertiser.
    static let rereadInterval: TimeInterval = 2

    var onReport: ((PacketReport) -> Void)?
    var onRSSI: ((Double) -> Void)?
    var onAttendeeToken: ((Data) -> Void)?

    private let reader = BLEPacketReader()
    private var relayOnly = true
    private var isFinding = false
    private var medicToken: Data?
    private var radarFilter = RSSIFilter()
    private var tokensSwapped = false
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
        rescan()
    }

    func startFind(sosID: UInt32?) {
        isFinding = true
        findTarget = sosID
        tokensSwapped = false
        radarFilter = RSSIFilter()
        rescan()
    }

    func sendMedicToken(_ token: Data) {
        medicToken = token
    }

    func stop() {
        reader.stop()
        isFinding = false
        findTarget = nil
        tokensSwapped = false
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

    /// Whether an origin advertiser drives the radar and token swap in Find mode: always when no SOS is
    /// targeted, otherwise only once its packet showed the targeted `sosID`.
    static func followsInFind(knownSOSID: UInt32?, target: UInt32?) -> Bool {
        guard let target else { return true }
        return knownSOSID == target
    }

    /// Whether the smoothed radar RSSI is close enough to connect and swap tokens.
    static func shouldSwapTokens(smoothedRSSI: Double?) -> Bool {
        guard let smoothedRSSI else { return false }
        return smoothedRSSI >= tokenSwapRSSI
    }

    // MARK: - Private

    private func rescan() {
        reader.scan(for: Self.scanServices(relayOnly: relayOnly, finding: isFinding))
    }

    private func discovered(_ peripheral: CBPeripheral, service: CBUUID, name: String, rssi: Int) {
        let id = peripheral.identifier
        lastRSSI[id] = rssi
        names[id] = name
        let isOrigin = service == CBUUID(string: GATTProfile.sosOriginService)
        if isFinding && isOrigin && Self.followsInFind(knownSOSID: originSOSIDs[id], target: findTarget) {
            radarFilter = radarFilter.adding(Double(rssi))
            onRSSI?(Double(rssi))
            if !tokensSwapped, let medicToken, Self.shouldSwapTokens(smoothedRSSI: radarFilter.value),
               !reader.isConnecting(peripheral) {
                tokensSwapped = true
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
        reader.connect(peripheral, plan: BLEReadPlan(
            service: service,
            readCharacteristics: [CBUUID(string: GATTProfile.packetCharacteristic)],
            write: nil
        ))
    }

    private func read(_ value: Data, characteristic: CBUUID, from peripheral: CBPeripheral, service: CBUUID) {
        if characteristic == CBUUID(string: GATTProfile.niTokenCharacteristic) {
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
