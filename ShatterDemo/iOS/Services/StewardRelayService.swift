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
    private var lastRead: [UUID: Date] = [:]
    private var lastRSSI: [UUID: Int] = [:]
    private var isRunning = false
    /// Steward mode only: this phone's smoothed view of the SOS beacon, served to the Medic as a listener
    /// record (`observationsCharacteristic`). The Medic relaying (`startForwarding`) is not a fixed post.
    private var originTrack = RSSITrack()
    var onOriginRSSI: ((Int) -> Void)?
    private var servesObservations = false
    private let logger = Logger(subsystem: "com.shatter.demo", category: "StewardRelay")

    func start(zone: UInt8, name: String) {
        self.zone = zone
        self.name = name
        isRunning = true
        servesObservations = true
        originTrack = RSSITrack()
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
        servesObservations = false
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

    func stop() {
        isRunning = false
        reader.stop()
        peripheralManager?.stopAdvertising()
        peripheralManager?.removeAllServices()
        relayService = nil
        advertised = nil
        originTrack = RSSITrack()
        servesObservations = false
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

    /// The steward's listener record for the Medic: a one-record `ObservationList` (steward kind, id = zone).
    static func observationsPayload(track: RSSITrack, zone: UInt8, now: Date) -> Data {
        let record = track.record(kind: .steward, id: zone, now: now)
        return (try? ObservationList(records: [record]))?.encoded() ?? Data()
    }

    /// Random backoff in `0...maxBackoff` from the given unit value (0...1).
    static func backoff(unit: Double) -> TimeInterval {
        min(max(unit, 0), 1) * maxBackoff
    }

    // MARK: - Private

    private func discovered(_ peripheral: CBPeripheral, service: CBUUID, rssi: Int) {
        let id = peripheral.identifier
        lastRSSI[id] = rssi
        if servesObservations, service == CBUUID(string: GATTProfile.sosOriginService) {
            originTrack = originTrack.adding(rssi, at: Date())
            onOriginRSSI?(rssi)
        }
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
            let observations = CBMutableCharacteristic(
                type: CBUUID(string: GATTProfile.observationsCharacteristic),
                properties: [.read], value: nil, permissions: [.readable]
            )
            service.characteristics = servesObservations ? [packet, observations] : [packet]
            relayService = service
            manager.add(service)
        }
        if let characteristic = relayService?.characteristics?.first(where: {
            $0.uuid == CBUUID(string: GATTProfile.packetCharacteristic)
        }) as? CBMutableCharacteristic {
            manager.updateValue(packet.encoded(), for: characteristic, onSubscribedCentrals: nil)
        }
        if !manager.isAdvertising {
            manager.startAdvertising([
                CBAdvertisementDataServiceUUIDsKey: [CBUUID(string: GATTProfile.sosRelayService)],
                CBAdvertisementDataLocalNameKey: name,
            ])
        }
    }
}

extension StewardRelayService: CBPeripheralManagerDelegate {
    nonisolated func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        MainActor.assumeIsolated {
            guard peripheral.state == .poweredOn else {
                relayService = nil
                return
            }
            if let advertised { advertise(advertised) }
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        MainActor.assumeIsolated {
            let wantsObservations = request.characteristic.uuid == CBUUID(string: GATTProfile.observationsCharacteristic)
            let current = wantsObservations
                ? Self.observationsPayload(track: originTrack, zone: zone, now: Date())
                : advertised?.encoded()
            guard let value = current, request.offset <= value.count else {
                peripheral.respond(to: request, withResult: .attributeNotFound)
                return
            }
            request.value = value.subdata(in: request.offset..<value.count)
            peripheral.respond(to: request, withResult: .success)
        }
    }
}
