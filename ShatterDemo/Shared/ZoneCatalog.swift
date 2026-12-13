import Foundation

/// The fixed zone list, identical in the app and in the ESP32 flash. Reuses `VenueMap.zones` and its `Zone`.
struct ZoneCatalog: Equatable, Sendable {
    /// The ESP32 LCD is 16 characters wide.
    static let maxNameLength = 16
    /// Sent as an SOS origin before any anchor was heard; never a real zone.
    static let unknownZoneID: UInt8 = 0

    static let standard = ZoneCatalog(zones: VenueMap.zones)

    let zones: [Zone]

    func zone(id: UInt8) -> Zone? {
        zones.first { $0.id == id }
    }

    var hasOnlyValidNames: Bool {
        zones.allSatisfy { Self.isValidName($0.name) }
    }

    static func isValidName(_ name: String) -> Bool {
        (1...maxNameLength).contains(name.count)
    }
}
