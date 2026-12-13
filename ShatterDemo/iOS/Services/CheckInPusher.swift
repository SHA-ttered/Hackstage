import Foundation
import CoreBluetooth
import os

/// Writes the own check-in to an ESP32's `checkInInbox`: find the board (known identifier, else a short
/// scan), connect, discover the service, write with response, disconnect. One push at a time; a push while
/// busy is dropped, and every failure or timeout is only logged: the next trigger retries.
@MainActor
final class CheckInPusher: NSObject, CheckInPushing {
    /// A push that has not finished by then is abandoned (seconds).
    static let timeoutSeconds: TimeInterval = 8

    private var central: CBCentralManager?
    private var target: UUID?
    private var payload: Data?
    private var peripheral: CBPeripheral?
    private var timeout: Task<Void, Never>?
    private let logger = Logger(subsystem: "com.shatter.demo", category: "CheckIn")
    private let nodeService = CBUUID(string: GATTProfile.sosNodeService)
    private let checkInService = CBUUID(string: GATTProfile.checkInService)
    private let inbox = CBUUID(string: GATTProfile.checkInInbox)

    func push(_ record: CheckInRecord, toPeripheral id: UUID) {
        guard payload == nil else { return }
        payload = record.encoded()
        target = id
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.timeoutSeconds))
            if !Task.isCancelled { self?.finish("timed out") }
        }
        guard let central else {
            central = CBCentralManager(delegate: self, queue: .main)
            return   // continues once powered on
        }
        begin(central)
    }

    private func begin(_ central: CBCentralManager) {
        guard payload != nil, let target, central.state == .poweredOn else { return }
        if let known = central.retrievePeripherals(withIdentifiers: [target]).first {
            connect(known, with: central)
        } else {
            central.scanForPeripherals(withServices: [nodeService])
        }
    }

    private func connect(_ found: CBPeripheral, with central: CBCentralManager) {
        peripheral = found
        found.delegate = self
        central.connect(found)
    }

    private func finish(_ outcome: String) {
        guard payload != nil else { return }
        logger.notice("check-in push: \(outcome)")
        timeout?.cancel()
        timeout = nil
        central?.stopScan()
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        payload = nil
        target = nil
    }
}

extension CheckInPusher: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated { begin(central) }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi RSSI: NSNumber
    ) {
        MainActor.assumeIsolated {
            guard peripheral.identifier == target, self.peripheral == nil else { return }
            central.stopScan()
            connect(peripheral, with: central)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated { peripheral.discoverServices([checkInService]) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { finish("connect failed") }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { finish("disconnected early") }
    }
}

extension CheckInPusher: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard error == nil, let service = peripheral.services?.first else { return finish("no inbox service") }
            peripheral.discoverCharacteristics([inbox], for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            guard error == nil, let characteristic = service.characteristics?.first, let payload else {
                return finish("no inbox characteristic")
            }
            peripheral.writeValue(payload, for: characteristic, type: .withResponse)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated { finish(error == nil ? "written" : "write refused") }
    }
}
