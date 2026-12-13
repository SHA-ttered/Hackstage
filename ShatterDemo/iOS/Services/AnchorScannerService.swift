import Foundation
import CoreBluetooth
import os

/// Foreground scanner for the ESP32 anchors' Beacons. Scans for the node service UUID with
/// `AllowDuplicates` (a Beacon is in the scan response, refreshed every 200 ms), decodes the `ZoneFrame`
/// from the manufacturer data, and reports a sighting at most `AnchorSightingFilter.minInterval` apart per
/// anchor, so the coordinator is never flooded (Medic freeze lesson). Bluetooth off or not allowed is
/// handled by waiting: the scan starts when the radio is powered on.
@MainActor
final class AnchorScannerService: NSObject, AnchorScanning {
    var onSighting: ((AnchorSighting) -> Void)?
    var onCheckIn: ((CheckInRecord) -> Void)?

    private var central: CBCentralManager?
    private var wantsScan = false
    private var filter = AnchorSightingFilter()
    private var dedupe = CheckInDedupe()
    private var peripheralIDs: [UInt8: UUID] = [:]
    private let logger = Logger(subsystem: "com.shatter.demo", category: "Anchors")
    private let nodeService = CBUUID(string: GATTProfile.sosNodeService)
    /// The node service plus one Station UUID per catalog zone.
    private var scanServices: [CBUUID] {
        [nodeService] + ZoneCatalog.standard.zones.map { CBUUID(string: GATTProfile.stationZoneService($0.id)) }
    }

    func start() {
        wantsScan = true
        filter.reset()
        dedupe = CheckInDedupe()
        guard let central else {
            central = CBCentralManager(delegate: self, queue: .main)
            return   // scanning starts once powered on
        }
        scanIfReady(central)
    }

    func stop() {
        wantsScan = false
        central?.stopScan()
    }

    private func scanIfReady(_ central: CBCentralManager) {
        guard wantsScan, central.state == .poweredOn else { return }
        central.scanForPeripherals(
            withServices: scanServices,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
    }

    func peripheralID(forAnchor anchorID: UInt8) -> UUID? { peripheralIDs[anchorID] }

    /// A Station phone: its area is in the advertised service UUID; it counts as anchor `0x80 | zone`.
    private func handle(stationZone zoneID: UInt8, rssi: Int, at now: Date) {
        guard wantsScan else { return }
        let sighting = AnchorSighting(anchorID: GATTProfile.stationAnchorBase | zoneID, zoneID: zoneID, rssi: rssi)
        guard filter.admits(sighting, at: now) else { return }
        onSighting?(sighting)
    }

    private func handle(manufacturerData: Data?, peripheral: UUID, rssi: Int, at now: Date) {
        guard wantsScan, let manufacturerData, let frame = try? ZoneFrame.decode(manufacturerData) else { return }
        peripheralIDs[frame.anchorID] = peripheral
        switch frame.kind {
        case .beacon:
            let sighting = AnchorSighting(anchorID: frame.anchorID, zoneID: frame.zoneID, rssi: rssi)
            guard filter.admits(sighting, at: now) else { return }
            onSighting?(sighting)
        case .checkIn:
            guard let record = frame.checkIn else { return }
            let result = dedupe.admitting(record)
            dedupe = result.dedupe
            if result.admitted { onCheckIn?(record) }
        }
    }
}

extension AnchorScannerService: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            if central.state == .poweredOn {
                scanIfReady(central)
            } else {
                logger.notice("Bluetooth not ready for anchors: \(central.state.rawValue)")
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi RSSI: NSNumber
    ) {
        let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? [])
            + (advertisementData[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID] ?? [])
        let stationZone = services.lazy.compactMap { GATTProfile.zoneID(fromStationService: $0.uuidString) }.first
        let rssi = RSSI.intValue
        let id = peripheral.identifier
        MainActor.assumeIsolated {
            if let stationZone {
                handle(stationZone: stationZone, rssi: rssi, at: Date())
            } else {
                handle(manufacturerData: data, peripheral: id, rssi: rssi, at: Date())
            }
        }
    }
}
