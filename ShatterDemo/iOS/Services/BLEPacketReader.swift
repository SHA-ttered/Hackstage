import Foundation
import CoreBluetooth
import os

/// What a one-shot GATT read session should fetch from a peer.
struct BLEReadPlan {
    let service: CBUUID
    let readCharacteristics: [CBUUID]
    /// Optional value written to this characteristic after the reads.
    let write: (characteristic: CBUUID, value: Data)?
}

/// Shared central helper for Stewards and the Medic: discovers SOS advertisers and runs short
/// connect → discover → read (→ write) → disconnect sessions with a timeout.
@MainActor
final class BLEPacketReader: NSObject {
    /// An advertisement seen while scanning: peer, which SOS service it carries, local name, RSSI.
    var onDiscover: ((CBPeripheral, CBUUID, String, Int) -> Void)?
    /// A completed read: peer, service, characteristic, value.
    var onRead: ((CBPeripheral, CBUUID, CBUUID, Data) -> Void)?
    /// A finished write: peer, characteristic, whether the peer accepted it.
    var onWrite: ((CBPeripheral, CBUUID, Bool) -> Void)?

    static let connectionTimeout: TimeInterval = 4

    private var central: CBCentralManager?
    private var scanServices: [CBUUID] = []
    private var plans: [UUID: BLEReadPlan] = [:]
    private var pendingReads: [UUID: Set<CBUUID>] = [:]
    private var peripherals: [UUID: CBPeripheral] = [:]
    /// Peers whose planned write hasn't been answered yet.
    private var pendingWrites: Set<UUID> = []
    /// One id per connect, so a timeout left over from an earlier session can't end a newer one.
    private var sessions: [UUID: UUID] = [:]
    private let logger = Logger(subsystem: "com.shatter.demo", category: "BLEReader")

    var isBusy: Bool { !plans.isEmpty }

    func scan(for services: [String]) {
        scanServices = services.map { CBUUID(string: $0) }
        guard let central else {
            central = CBCentralManager(delegate: self, queue: .main)
            return   // scanning starts once powered on
        }
        startScanIfReady(central)
    }

    func isConnecting(_ peripheral: CBPeripheral) -> Bool {
        plans[peripheral.identifier] != nil
    }

    func connect(_ peripheral: CBPeripheral, plan: BLEReadPlan) {
        guard let central, central.state == .poweredOn, plans[peripheral.identifier] == nil else { return }
        let id = peripheral.identifier
        let session = UUID()
        plans[id] = plan
        pendingReads[id] = Set(plan.readCharacteristics)
        if plan.write != nil { pendingWrites.insert(id) } else { pendingWrites.remove(id) }
        sessions[id] = session
        peripherals[id] = peripheral
        peripheral.delegate = self
        central.connect(peripheral)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.connectionTimeout))
            // Only this session's timeout may end it (reads every 2 s used to leave stale timers behind
            // that cut the Medic's token swap short).
            guard let self, self.sessions[id] == session else { return }
            self.finish(id, reason: "timeout")
        }
    }

    func stop() {
        central?.stopScan()
        for peripheral in peripherals.values { central?.cancelPeripheralConnection(peripheral) }
        plans = [:]
        pendingReads = [:]
        pendingWrites = []
        sessions = [:]
        peripherals = [:]
        scanServices = []
    }

    // MARK: - Private

    private func startScanIfReady(_ central: CBCentralManager) {
        guard central.state == .poweredOn, !scanServices.isEmpty else { return }
        central.scanForPeripherals(
            withServices: scanServices,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
    }

    private func finish(_ id: UUID, reason: String) {
        guard plans[id] != nil else { return }
        if reason != "done" { logger.debug("GATT session ended: \(reason, privacy: .public)") }
        plans[id] = nil
        pendingReads[id] = nil
        pendingWrites.remove(id)
        sessions[id] = nil
        if let peripheral = peripherals.removeValue(forKey: id) {
            central?.cancelPeripheralConnection(peripheral)
        }
    }

    /// The SOS service an advertisement carries (foreground list or background overflow area).
    private func advertisedService(in data: [String: Any]) -> CBUUID? {
        let listed = (data[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? [])
            + (data[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID] ?? [])
        let relay = CBUUID(string: GATTProfile.sosRelayService)
        let origin = CBUUID(string: GATTProfile.sosOriginService)
        if listed.contains(relay) { return relay }
        if listed.contains(origin) { return origin }
        // Some backgrounded advertisers hide the UUID; we only scan for SOS services, so assume origin.
        return scanServices.count == 1 ? scanServices.first : origin
    }

    fileprivate func didDiscover(_ peripheral: CBPeripheral, data: [String: Any], rssi: Int) {
        guard let service = advertisedService(in: data) else { return }
        let name = data[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? "Unknown"
        onDiscover?(peripheral, service, name, rssi)
    }

    fileprivate func didConnect(_ peripheral: CBPeripheral) {
        guard let plan = plans[peripheral.identifier] else { return }
        peripheral.discoverServices([plan.service])
    }

    fileprivate func didDiscoverServices(_ peripheral: CBPeripheral) {
        guard let plan = plans[peripheral.identifier],
              let service = peripheral.services?.first(where: { $0.uuid == plan.service }) else {
            finish(peripheral.identifier, reason: "service missing")
            return
        }
        let wanted = plan.readCharacteristics + (plan.write.map { [$0.characteristic] } ?? [])
        peripheral.discoverCharacteristics(wanted, for: service)
    }

    fileprivate func didDiscoverCharacteristics(_ peripheral: CBPeripheral, service: CBService) {
        guard let plan = plans[peripheral.identifier] else { return }
        let characteristics = service.characteristics ?? []
        // A planned read this peripheral does not offer (an older steward app) must not hold the session open.
        pendingReads[peripheral.identifier] = Self.remainingReads(
            wanted: pendingReads[peripheral.identifier] ?? [], discovered: Set(characteristics.map(\.uuid))
        )
        for characteristic in characteristics where plan.readCharacteristics.contains(characteristic.uuid) {
            peripheral.readValue(for: characteristic)
        }
        if let write = plan.write {
            if let target = characteristics.first(where: { $0.uuid == write.characteristic }) {
                peripheral.writeValue(write.value, for: target, type: .withResponse)
            } else {
                pendingWrites.remove(peripheral.identifier)
                onWrite?(peripheral, write.characteristic, false)
            }
        }
        finishIfComplete(peripheral)
    }

    /// The planned reads the peripheral can actually answer.
    nonisolated static func remainingReads(wanted: Set<CBUUID>, discovered: Set<CBUUID>) -> Set<CBUUID> {
        wanted.intersection(discovered)
    }

    fileprivate func didRead(_ peripheral: CBPeripheral, characteristic: CBCharacteristic) {
        guard let plan = plans[peripheral.identifier] else { return }
        if let value = characteristic.value {
            onRead?(peripheral, plan.service, characteristic.uuid, value)
        }
        pendingReads[peripheral.identifier]?.remove(characteristic.uuid)
        finishIfComplete(peripheral)
    }

    fileprivate func didWrite(_ peripheral: CBPeripheral, characteristic: CBUUID, succeeded: Bool) {
        guard plans[peripheral.identifier] != nil else { return }
        pendingWrites.remove(peripheral.identifier)
        onWrite?(peripheral, characteristic, succeeded)
        finishIfComplete(peripheral)
    }

    /// Ends the session once every planned read and the planned write (if any) have been answered.
    private func finishIfComplete(_ peripheral: CBPeripheral) {
        let id = peripheral.identifier
        guard plans[id] != nil,
              pendingReads[id]?.isEmpty ?? true,
              !pendingWrites.contains(id) else { return }
        finish(id, reason: "done")
    }
}

extension BLEPacketReader: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated { startScanIfReady(central) }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let rssi = RSSI.intValue
        guard rssi < 0 else { return }   // 127 = unavailable
        MainActor.assumeIsolated { didDiscover(peripheral, data: advertisementData, rssi: rssi) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated { didConnect(peripheral) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { finish(peripheral.identifier, reason: "connect failed") }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { finish(peripheral.identifier, reason: "disconnected") }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated { didDiscoverServices(peripheral) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated { didDiscoverCharacteristics(peripheral, service: service) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated { didRead(peripheral, characteristic: characteristic) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        let succeeded = error == nil
        MainActor.assumeIsolated { didWrite(peripheral, characteristic: characteristic.uuid, succeeded: succeeded) }
    }
}
