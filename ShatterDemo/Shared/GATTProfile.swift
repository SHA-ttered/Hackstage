import Foundation

/// BLE service and characteristic UUIDs (strings, wrapped in `CBUUID` by the iOS services).
enum GATTProfile {
    /// Advertised by the Attendee phone: "someone right here needs help".
    static let sosOriginService = "6E5A0001-5C7B-4D2A-9E61-3A8F0B2C4D10"
    /// Advertised by a Steward phone: "I'm carrying someone else's SOS".
    static let sosRelayService = "6E5A0002-5C7B-4D2A-9E61-3A8F0B2C4D10"
    /// Read + notify: the 16-byte `SOSPacket` (on both services).
    static let packetCharacteristic = "6E5A0101-5C7B-4D2A-9E61-3A8F0B2C4D10"
    /// Read + notify: the Attendee's archived `NIDiscoveryToken`.
    static let niTokenCharacteristic = "6E5A0102-5C7B-4D2A-9E61-3A8F0B2C4D10"
    /// Write: the Medic's archived `NIDiscoveryToken`.
    static let medicTokenCharacteristic = "6E5A0103-5C7B-4D2A-9E61-3A8F0B2C4D10"

    /// Advertised by ESP32 positioning nodes (anchors and drone payloads).
    static let sosNodeService = "6E5A0003-5C7B-4D2A-9E61-3A8F0B2C4D10"
    /// Read + notify: an `ObservationList` (up to 8 `ObservationRecord`s) served by a node.
    static let observationsCharacteristic = "6E5A0104-5C7B-4D2A-9E61-3A8F0B2C4D10"
    /// Bluetooth SIG company identifier placed in node manufacturer data (0xFFFF is the test ID).
    static let nodeManufacturerID: UInt16 = 0xFFFF

    static let allUUIDs = [
        sosOriginService, sosRelayService, sosNodeService,
        packetCharacteristic, niTokenCharacteristic, medicTokenCharacteristic,
        observationsCharacteristic,
    ]
}
