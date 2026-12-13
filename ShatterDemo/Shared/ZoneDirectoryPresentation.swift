import Foundation

/// Names grouped by zone for Friends (attendee), Station and the Medic Venue overview.
struct ZoneDirectoryPresentation: Equatable, Sendable {
    struct Person: Equatable, Sendable {
        let name: String
        let isYou: Bool
        /// "ANAA · 12 s ago", or "ANAA (You) · 12 s ago".
        let text: String
    }

    struct Section: Equatable, Sendable {
        let zoneID: UInt8
        let zoneName: String
        let people: [Person]

        var count: Int { people.count }
        /// "Bar · 3"
        var header: String { "\(zoneName) · \(count)" }
    }

    let sections: [Section]

    /// The `preferredZoneID` (own or station zone) comes first; other zones keep catalog order.
    /// Empty zones and zone ids outside the catalog are left out.
    init(store: CheckInStore, catalog: ZoneCatalog, now: Date, ownName: UserName? = nil, preferredZoneID: UInt8? = nil) {
        let preferred = catalog.zones.filter { $0.id == preferredZoneID }
        let others = catalog.zones.filter { $0.id != preferredZoneID }
        let ordered = preferred + others
        sections = ordered.compactMap { zone in
            let people = store.checkIns(inZone: zone.id).map { Self.person($0, ownName: ownName, now: now) }
            return people.isEmpty ? nil : Section(zoneID: zone.id, zoneName: zone.name, people: people)
        }
    }

    private static func person(_ checkIn: CheckIn, ownName: UserName?, now: Date) -> Person {
        let isYou = checkIn.name == ownName
        let label = isYou ? "\(checkIn.name.letters) (You)" : checkIn.name.letters
        let age = AgeText.short(now.timeIntervalSince(checkIn.time))
        return Person(name: checkIn.name.letters, isYou: isYou, text: "\(label) · \(age)")
    }
}

/// The Station screen's connection line. Shown as text plus colour, never colour alone.
struct StationConnectionPresentation: Equatable, Sendable {
    let text: String
    let isConnected: Bool

    init(otherStations: Int) {
        isConnected = otherStations >= 1
        switch otherStations {
        case ..<1: text = "No other stations nearby"
        case 1: text = "Connected to 1 station"
        default: text = "Connected to \(otherStations) stations"
        }
    }
}
