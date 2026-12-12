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

    static let allUUIDs = [
        sosOriginService, sosRelayService,
        packetCharacteristic, niTokenCharacteristic, medicTokenCharacteristic,
    ]
}
