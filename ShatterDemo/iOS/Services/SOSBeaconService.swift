import Foundation
import CoreBluetooth
import os

/// Attendee beacon: advertises `SOS_ORIGIN` and serves `packet`, `niToken` and writable `medicToken`.
/// Works while the phone is locked (`UIBackgroundModes = bluetooth-peripheral`).
@MainActor
final class SOSBeaconService: NSObject, SOSBeaconing {
    /// How long the beacon keeps advertising a cancelled packet so Stewards propagate the cancel.
    static let cancelLinger: TimeInterval = 30

    var onMedicToken: ((Data) -> Void)?

    private var manager: CBPeripheralManager?
    private var service: CBMutableService?
    private var packet: SOSPacket?
    private var attendeeToken: Data?
    private var lingerTask: Task<Void, Never>?
    private let logger = Logger(subsystem: "com.shatter.demo", category: "Beacon")

    /// Creates the peripheral manager ahead of the first SOS. Call it in the foreground: the Bluetooth
    /// permission prompt can't appear on a locked phone, so a manager first created by a watch-triggered
    /// SOS would stay `.unauthorized` and never advertise.
    func prepare() {
        guard manager == nil else { return }
        manager = CBPeripheralManager(delegate: self, queue: .main)
    }

    func start(packet: SOSPacket) {
        lingerTask?.cancel()
        self.packet = packet
        guard let manager else {
            manager = CBPeripheralManager(delegate: self, queue: .main)
            return   // advertising starts once the manager powers on
        }
        if manager.state == .poweredOn { publish() }
    }

    func update(packet: SOSPacket) {
        self.packet = packet
        notify(packet.encoded(), on: GATTProfile.packetCharacteristic)
        guard packet.status == .cancelled else { return }
        lingerTask?.cancel()
        lingerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.cancelLinger))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    func setAttendeeToken(_ token: Data) {
        attendeeToken = token
        notify(token, on: GATTProfile.niTokenCharacteristic)
    }

    func stop() {
        lingerTask?.cancel()
        lingerTask = nil
        manager?.stopAdvertising()
        manager?.removeAllServices()
        service = nil
        packet = nil
        attendeeToken = nil
    }

    /// The GATT service: primary `SOS_ORIGIN` with `packet` (read + notify),
    /// `niToken` (read + notify) and `medicToken` (write) characteristics.
    static func makeService() -> CBMutableService {
        let service = CBMutableService(type: CBUUID(string: GATTProfile.sosOriginService), primary: true)
        service.characteristics = [
            CBMutableCharacteristic(
                type: CBUUID(string: GATTProfile.packetCharacteristic),
                properties: [.read, .notify], value: nil, permissions: [.readable]
            ),
            CBMutableCharacteristic(
                type: CBUUID(string: GATTProfile.niTokenCharacteristic),
                properties: [.read, .notify], value: nil, permissions: [.readable]
            ),
            CBMutableCharacteristic(
                type: CBUUID(string: GATTProfile.medicTokenCharacteristic),
                properties: [.write], value: nil, permissions: [.writeable]
            ),
        ]
        return service
    }

    /// Value for a read request on `characteristic`: the encoded packet, the attendee token, or nil.
    static func readValue(for characteristic: String, packet: SOSPacket?, token: Data?) -> Data? {
        switch CBUUID(string: characteristic) {
        case CBUUID(string: GATTProfile.packetCharacteristic): packet?.encoded()
        case CBUUID(string: GATTProfile.niTokenCharacteristic): token
        default: nil
        }
    }

    // MARK: - Private

    private func publish() {
        guard let manager, packet != nil else { return }
        if service == nil {
            let service = Self.makeService()
            self.service = service
            manager.add(service)
        }
        if !manager.isAdvertising {
            // Background advertising only carries the service UUID; the payload is read over GATT.
            manager.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [CBUUID(string: GATTProfile.sosOriginService)]])
        }
    }

    private func notify(_ value: Data, on uuid: String) {
        guard let manager,
              let characteristic = service?.characteristics?
                .first(where: { $0.uuid == CBUUID(string: uuid) }) as? CBMutableCharacteristic else { return }
        manager.updateValue(value, for: characteristic, onSubscribedCentrals: nil)
    }

    fileprivate func handleRead(_ request: CBATTRequest, on manager: CBPeripheralManager) {
        guard let value = Self.readValue(for: request.characteristic.uuid.uuidString, packet: packet, token: attendeeToken) else {
            manager.respond(to: request, withResult: .attributeNotFound)
            return
        }
        guard request.offset <= value.count else {
            manager.respond(to: request, withResult: .invalidOffset)
            return
        }
        request.value = value.subdata(in: request.offset..<value.count)
        manager.respond(to: request, withResult: .success)
    }

    fileprivate func handleWrites(_ requests: [CBATTRequest], on manager: CBPeripheralManager) {
        let medicUUID = CBUUID(string: GATTProfile.medicTokenCharacteristic)
        for request in requests where request.characteristic.uuid == medicUUID {
            if let token = request.value, !token.isEmpty { onMedicToken?(token) }
        }
        if let first = requests.first { manager.respond(to: first, withResult: .success) }
    }
}

extension SOSBeaconService: CBPeripheralManagerDelegate {
    nonisolated func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        MainActor.assumeIsolated {
            guard peripheral.state == .poweredOn else {
                logger.notice("Bluetooth not powered on (state \(peripheral.state.rawValue))")
                service = nil
                return
            }
            publish()
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        guard let error else { return }
        MainActor.assumeIsolated {
            logger.error("Adding SOS service failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        MainActor.assumeIsolated { handleRead(request, on: peripheral) }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        MainActor.assumeIsolated { handleWrites(requests, on: peripheral) }
    }
}
