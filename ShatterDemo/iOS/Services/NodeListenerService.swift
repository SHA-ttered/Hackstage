import Foundation
import CoreBluetooth
import os

/// Listens to the ESP32 anchors and drone. Each node advertises the `sosNodeService` UUID and puts its
/// latest 16-byte `ObservationRecord` in the scan response (manufacturer data, company 0xFFFF), refreshed
/// 5 times a second. The Medic is in the foreground, so a duplicate-allowing scan sees every refresh.
@MainActor
final class NodeListenerService: NSObject, NodeListening {
    var onRecord: ((ObservationRecord) -> Void)?

    private static let log = Logger(subsystem: "ShatterDemo", category: "NodeListener")
    private var central: CBCentralManager?
    private var wantsScan = false
    private var throttle = RecordThrottle()

    func start() {
        wantsScan = true
        if let central {
            scanIfReady(central)
        } else {
            central = CBCentralManager(delegate: self, queue: .main)
        }
    }

    func stop() {
        wantsScan = false
        central?.stopScan()
    }

    /// The record inside a node's manufacturer data, or nil for missing, foreign or malformed data.
    nonisolated static func record(fromManufacturerData data: Data?) -> ObservationRecord? {
        guard let data else { return nil }
        return try? NodeAdvertisement.decode(data).record
    }

    private func scanIfReady(_ central: CBCentralManager) {
        guard wantsScan, central.state == .poweredOn else { return }
        central.scanForPeripherals(
            withServices: [CBUUID(string: GATTProfile.sosNodeService)],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
    }

    private func received(_ data: Data?) {
        guard let data else { return }   // main advertisement without the scan response: nothing to read yet
        guard let record = Self.record(fromManufacturerData: data) else {
            Self.log.debug("Ignored node manufacturer data (\(data.count) bytes)")
            return
        }
        let (next, passes) = throttle.passing(record, at: Date())
        throttle = next
        if passes { onRecord?(record) }
    }
}

extension NodeListenerService: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            if central.state != .poweredOn {
                Self.log.info("Bluetooth not ready for node scanning (state \(central.state.rawValue))")
            }
            scanIfReady(central)
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi RSSI: NSNumber
    ) {
        let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        MainActor.assumeIsolated { received(data) }
    }
}
