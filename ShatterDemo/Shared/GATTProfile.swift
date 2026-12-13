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
    /// Served by ESP32 nodes: the check-in inbox (not advertised; found after connecting).
    static let checkInService = "6E5A0004-5C7B-4D2A-9E61-3A8F0B2C4D10"
    /// Write with response: one `CheckInRecord` (16 bytes) or a batch `[ver 1][count][count x 16]`.
    static let checkInInbox = "6E5A0105-5C7B-4D2A-9E61-3A8F0B2C4D10"
    /// Bluetooth SIG company identifier placed in node manufacturer data (0xFFFF is the test ID).
    static let nodeManufacturerID: UInt16 = 0xFFFF

    /// Advertised by a Station phone for its area: `6E5A02zz-…`, zz = zone id (01–05). Hearing it makes the
    /// station an anchor for that zone (attendee roaming) and is its heartbeat (Medic Stations panel).
    static func stationZoneService(_ zoneID: UInt8) -> String {
        String(format: "6E5A02%02X-5C7B-4D2A-9E61-3A8F0B2C4D10", zoneID)
    }

    /// The zone a Station UUID announces, or nil for any other UUID or a zone outside the catalog.
    static func zoneID(fromStationService uuid: String) -> UInt8? {
        let upper = uuid.uppercased()
        guard upper.hasPrefix("6E5A02"), upper.hasSuffix("-5C7B-4D2A-9E61-3A8F0B2C4D10"),
              let zone = UInt8(upper.dropFirst(6).prefix(2), radix: 16),
              ZoneCatalog.standard.zone(id: zone) != nil else { return nil }
        return zone
    }

    /// Station phones appear as anchors `0x80 | zone` (ESP32 boards use their board ids 1…).
    static let stationAnchorBase: UInt8 = 0x80

    static func isStationAnchor(_ anchorID: UInt8) -> Bool { anchorID & stationAnchorBase != 0 }

    static let allUUIDs = [
        sosOriginService, sosRelayService, sosNodeService,
        packetCharacteristic, niTokenCharacteristic, medicTokenCharacteristic,
        observationsCharacteristic, checkInService, checkInInbox,
    ]
}
