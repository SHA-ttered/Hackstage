import Foundation

/// One row of the Medic's Stations panel: is each station (anchor phone or ESP32) online, and how many people
/// have it as their area. Replaces the old Listeners rows.
struct StationStatus: Equatable, Identifiable, Sendable {
    enum State: Equatable, Sendable {
        case online
        case silent
        case neverHeard
    }

    /// Stations announce themselves every few seconds; this is a few missed announcements.
    static let silentAfterSeconds: TimeInterval = 15

    let zoneID: UInt8
    let zoneName: String
    let state: State
    /// "Bar · online · 4 people", "Bar · silent 40 s", "Bar · never heard".
    let text: String
    let accessibilityLabel: String

    var id: UInt8 { zoneID }

    /// A row for every expected station and every heard one, in catalog order. Zones outside the catalog are left out.
    static func rows(
        heartbeats: [UInt8: Date], expectedZoneIDs: [UInt8], store: CheckInStore, catalog: ZoneCatalog, now: Date
    ) -> [StationStatus] {
        let wanted = Set(expectedZoneIDs).union(heartbeats.keys)
        return catalog.zones.filter { wanted.contains($0.id) }.map { zone in
            row(zone: zone, heardAt: heartbeats[zone.id], people: store.count(inZone: zone.id), now: now)
        }
    }

    /// "2 of 3 stations online".
    static func summary(_ rows: [StationStatus]) -> String {
        guard !rows.isEmpty else { return "No stations yet" }
        let online = rows.filter { $0.state == .online }.count
        return "\(online) of \(rows.count) \(rows.count == 1 ? "station" : "stations") online"
    }

    private static func row(zone: Zone, heardAt: Date?, people: Int, now: Date) -> StationStatus {
        guard let heardAt else {
            return StationStatus(zoneID: zone.id, zoneName: zone.name, state: .neverHeard,
                                 text: "\(zone.name) · never heard",
                                 accessibilityLabel: "\(zone.name) station, never heard")
        }
        let silence = max(0, now.timeIntervalSince(heardAt))
        guard silence > silentAfterSeconds else {
            let count = "\(people) \(people == 1 ? "person" : "people")"
            return StationStatus(zoneID: zone.id, zoneName: zone.name, state: .online,
                                 text: "\(zone.name) · online · \(count)",
                                 accessibilityLabel: "\(zone.name) station, online, \(count)")
        }
        return StationStatus(zoneID: zone.id, zoneName: zone.name, state: .silent,
                             text: "\(zone.name) · silent \(duration(silence))",
                             accessibilityLabel: "\(zone.name) station, silent for \(spokenDuration(silence))")
    }

    private static func duration(_ seconds: TimeInterval) -> String {
        let text = AgeText.short(seconds)
        return text.hasSuffix(" ago") ? String(text.dropLast(" ago".count)) : text
    }

    private static func spokenDuration(_ seconds: TimeInterval) -> String {
        let text = AgeText.spoken(seconds)
        return text.hasSuffix(" ago") ? String(text.dropLast(" ago".count)) : text
    }
}
