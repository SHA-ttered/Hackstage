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

    static let connectionTimeout: TimeInterval = 4

    private var central: CBCentralManager?
    private var scanServices: [CBUUID] = []
    private var plans: [UUID: BLEReadPlan] = [:]
    private var pendingReads: [UUID: Set<CBUUID>] = [:]
    private var peripherals: [UUID: CBPeripheral] = [:]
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
        plans[peripheral.identifier] = plan
        pendingReads[peripheral.identifier] = Set(plan.readCharacteristics)
        peripherals[peripheral.identifier] = peripheral
        peripheral.delegate = self
        central.connect(peripheral)
        let id = peripheral.identifier
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.connectionTimeout))
            self?.finish(id, reason: "timeout")
        }
    }

    func stop() {
        central?.stopScan()
        for peripheral in peripherals.values { central?.cancelPeripheralConnection(peripheral) }
        plans = [:]
        pendingReads = [:]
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
        for characteristic in characteristics where plan.readCharacteristics.contains(characteristic.uuid) {
            peripheral.readValue(for: characteristic)
        }
        if let write = plan.write,
           let target = characteristics.first(where: { $0.uuid == write.characteristic }) {
            peripheral.writeValue(write.value, for: target, type: .withResponse)
        }
        if plan.readCharacteristics.isEmpty && plan.write == nil {
            finish(peripheral.identifier, reason: "done")
        }
    }

    fileprivate func didRead(_ peripheral: CBPeripheral, characteristic: CBCharacteristic) {
        guard let plan = plans[peripheral.identifier] else { return }
        if let value = characteristic.value {
            onRead?(peripheral, plan.service, characteristic.uuid, value)
        }
        pendingReads[peripheral.identifier]?.remove(characteristic.uuid)
        if pendingReads[peripheral.identifier]?.isEmpty == true, plan.write == nil {
            finish(peripheral.identifier, reason: "done")
        }
    }

    fileprivate func didWrite(_ peripheral: CBPeripheral) {
        guard pendingReads[peripheral.identifier]?.isEmpty ?? true else { return }
        finish(peripheral.identifier, reason: "done")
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
        MainActor.assumeIsolated { didWrite(peripheral) }
    }
}
