import Foundation
import CoreBluetooth
import os

/// Foreground Steward: scans `SOS_ORIGIN` + `SOS_RELAY`, reads each packet over GATT after a random
/// 0–500ms backoff, applies `RelayRules`, and re-advertises the result as `SOS_RELAY`.
/// A Medic uses the same relay through `startForwarding` + `forward(_:)`, fed by its own scanner.
@MainActor
final class StewardRelayService: NSObject, StewardRelaying {
    static let maxBackoff: TimeInterval = 0.5
    static let connectionTimeout: TimeInterval = 4
    /// Minimum gap between two reads of the same advertiser (so cancels are still picked up).
    static let rereadInterval: TimeInterval = 2

    var onRelay: ((SOSPacket) -> Void)?

    private let reader = BLEPacketReader()
    private var peripheralManager: CBPeripheralManager?
    private var relayService: CBMutableService?
    private var zone: UInt8 = SOSPacket.emptyZone
    private var name = ""
    private var seen: [UInt32: SOSPacket] = [:]
    private var advertised: SOSPacket?
    private var stationZone: UInt8?
    private var advertisedUUIDs: [CBUUID] = []
    private var lastRead: [UUID: Date] = [:]
    private var lastRSSI: [UUID: Int] = [:]
    private var isRunning = false
    private let logger = Logger(subsystem: "com.shatter.demo", category: "StewardRelay")

    func start(zone: UInt8, name: String) {
        self.zone = zone
        self.name = name
        isRunning = true
        reader.onDiscover = { [weak self] peripheral, service, _, rssi in
            self?.discovered(peripheral, service: service, rssi: rssi)
        }
        reader.onRead = { [weak self] peripheral, service, _, value in
            self?.read(value, from: peripheral, service: service)
        }
        reader.scan(for: [GATTProfile.sosOriginService, GATTProfile.sosRelayService])
        if peripheralManager == nil {
            peripheralManager = CBPeripheralManager(delegate: self, queue: .main)
        }
    }

    /// Medic mode: same relay advertising as a Steward, but no scan of its own. The Medic scanner already
    /// reads every SOS nearby and hands each packet to `forward(_:)`, so the phone isn't scanning twice.
    func startForwarding(zone: UInt8, name: String) {
        self.zone = zone
        self.name = name
        isRunning = true
        if peripheralManager == nil {
            peripheralManager = CBPeripheralManager(delegate: self, queue: .main)
        }
    }

    func forward(_ report: PacketReport) {
        guard isRunning else { return }
        let service: String
        switch report.via {
        case .direct: service = GATTProfile.sosOriginService
        case .relay: service = GATTProfile.sosRelayService
        }
        relay(report.packet, fromService: service, rssi: report.rssi)
    }

    func announceStation(zone: UInt8?) {
        stationZone = zone.flatMap { ZoneCatalog.standard.zone(id: $0) != nil ? $0 : nil }
        if stationZone != nil, peripheralManager == nil {
            peripheralManager = CBPeripheralManager(delegate: self, queue: .main)
        }
        refreshAdvertising()
    }

    func stop() {
        isRunning = false
        stationZone = nil
        advertisedUUIDs = []
        reader.stop()
        peripheralManager?.stopAdvertising()
        peripheralManager?.removeAllServices()
        relayService = nil
        advertised = nil
        seen = [:]
        lastRead = [:]
    }

    /// Pure relay decision. Returns the packet to advertise or nil:
    /// a packet read from `SOS_ORIGIN` is stamped with this Steward's zone and the measured RSSI;
    /// a packet read from `SOS_RELAY` only gets `hopCount + 1`. Nil when `RelayRules.shouldRelay` says no.
    static func relayed(
        _ packet: SOSPacket,
        fromService service: String,
        rssi: Int8,
        zone: UInt8,
        seen: [UInt32: SOSPacket]
    ) -> SOSPacket? {
        let uuid = CBUUID(string: service)
        let next: SOSPacket
        switch uuid {
        case CBUUID(string: GATTProfile.sosOriginService):
            next = RelayRules.stamped(packet, zone: zone, rssi: rssi)
        case CBUUID(string: GATTProfile.sosRelayService):
            next = SOSPacket(
                sosID: packet.sosID, status: packet.status, timestamp: packet.timestamp,
                originZone: packet.originZone, hopCount: packet.hopCount &+ 1,
                finderZone: packet.finderZone, finderRSSI: packet.finderRSSI, version: packet.version
            )
        default:
            return nil
        }
        // hop limit applies to the packet as received; status/timestamp are unchanged by relaying.
        guard RelayRules.shouldRelay(packet, seen: seen) else { return nil }
        return next
    }

    /// Random backoff in `0...maxBackoff` from the given unit value (0...1).
    static func backoff(unit: Double) -> TimeInterval {
        min(max(unit, 0), 1) * maxBackoff
    }

    // MARK: - Private

    private func discovered(_ peripheral: CBPeripheral, service: CBUUID, rssi: Int) {
        let id = peripheral.identifier
        lastRSSI[id] = rssi
        guard isRunning, !reader.isConnecting(peripheral) else { return }
        if let last = lastRead[id], Date().timeIntervalSince(last) < Self.rereadInterval { return }
        lastRead[id] = Date()
        let delay = Self.backoff(unit: Double.random(in: 0...1))
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, self.isRunning else { return }
            self.reader.connect(peripheral, plan: BLEReadPlan(
                service: service,
                readCharacteristics: [CBUUID(string: GATTProfile.packetCharacteristic)],
                write: nil
            ))
        }
    }

    private func read(_ value: Data, from peripheral: CBPeripheral, service: CBUUID) {
        let packet: SOSPacket
        do {
            packet = try SOSPacket.decode(value)
        } catch {
            logger.notice("Ignoring malformed packet: \(String(describing: error), privacy: .public)")
            return
        }
        let rssi = Int8(clamping: lastRSSI[peripheral.identifier] ?? -100)
        relay(packet, fromService: service.uuidString, rssi: rssi)
    }

    /// Applies `relayed(...)` and, if it says yes, remembers and advertises the result.
    private func relay(_ packet: SOSPacket, fromService service: String, rssi: Int8) {
        guard let next = Self.relayed(packet, fromService: service, rssi: rssi, zone: zone, seen: seen) else {
            return
        }
        seen[next.sosID] = next
        advertise(next)
        onRelay?(next)
    }

    private func advertise(_ packet: SOSPacket) {
        advertised = packet
        guard let manager = peripheralManager, manager.state == .poweredOn else { return }
        if relayService == nil {
            let service = CBMutableService(type: CBUUID(string: GATTProfile.sosRelayService), primary: true)
            let packet = CBMutableCharacteristic(
                type: CBUUID(string: GATTProfile.packetCharacteristic),
                properties: [.read, .notify], value: nil, permissions: [.readable]
            )
            service.characteristics = [packet]
            relayService = service
            manager.add(service)
        }
        if let characteristic = relayService?.characteristics?.first(where: {
            $0.uuid == CBUUID(string: GATTProfile.packetCharacteristic)
        }) as? CBMutableCharacteristic {
            manager.updateValue(packet.encoded(), for: characteristic, onSubscribedCentrals: nil)
        }
        refreshAdvertising()
    }

    /// One advert for everything this phone announces: its station area first (so it lands in the main
    /// advert), then the relay service once it carries an SOS. Restarted only when the set changes.
    private func refreshAdvertising() {
        guard let manager = peripheralManager, manager.state == .poweredOn else { return }
        var uuids: [CBUUID] = []
        if let stationZone { uuids.append(CBUUID(string: GATTProfile.stationZoneService(stationZone))) }
        if advertised != nil { uuids.append(CBUUID(string: GATTProfile.sosRelayService)) }
        guard uuids != advertisedUUIDs || !manager.isAdvertising else { return }
        manager.stopAdvertising()
        advertisedUUIDs = uuids
        guard !uuids.isEmpty else { return }
        manager.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: uuids,
            CBAdvertisementDataLocalNameKey: name,
        ])
        logger.info("Advertising \(uuids.map(\.uuidString).joined(separator: ","), privacy: .public)")
    }
}

extension StewardRelayService: CBPeripheralManagerDelegate {
    nonisolated func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        MainActor.assumeIsolated {
            guard peripheral.state == .poweredOn else {
                relayService = nil
                advertisedUUIDs = []
                return
            }
            if let advertised { advertise(advertised) } else { refreshAdvertising() }
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        MainActor.assumeIsolated {
            guard let value = advertised?.encoded(), request.offset <= value.count else {
                peripheral.respond(to: request, withResult: .attributeNotFound)
                return
            }
            request.value = value.subdata(in: request.offset..<value.count)
            peripheral.respond(to: request, withResult: .success)
        }
    }
}
