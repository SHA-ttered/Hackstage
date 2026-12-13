import Foundation

/// The Medic's SOS list card: "ANAA · Bar · SOS 2 min ago". Without a known name it keeps the old zone label.
struct SOSCardPresentation: Equatable, Sendable {
    static let unknownZoneName = "Unknown zone"

    /// "ANAA · Bar", or the zone label ("Bar", "Bar #00FF") when no name is known.
    let title: String
    /// "SOS 2 min ago"
    let subtitle: String
    /// "ANAA · Bar · SOS 2 min ago"
    let line: String
    let accessibilityLabel: String

    /// `checkIn` is the newest check-in of the person linked to this SOS (nil = none known).
    init(incident: Incident, among incidents: [Incident], name: UserName?, checkIn: CheckIn?, now: Date, catalog: ZoneCatalog) {
        let age = max(0, now.timeIntervalSince(incident.firstSeen))
        let zoneID = checkIn?.zoneID ?? incident.originZone
        let zoneName = catalog.zone(id: zoneID)?.name ?? Self.unknownZoneName
        title = name.map { "\($0.letters) · \(zoneName)" } ?? Self.fallbackLabel(for: incident, among: incidents, catalog: catalog)
        subtitle = "SOS \(AgeText.short(age))"
        line = "\(title) · \(subtitle)"
        let who = name.map { "SOS from \($0.letters) in \(zoneName)" } ?? "SOS in \(title)"
        accessibilityLabel = "\(who), \(AgeText.spoken(age))"
    }

    /// Zone name, plus the SOS number when two active SOS share a zone.
    static func fallbackLabel(for incident: Incident, among incidents: [Incident], catalog: ZoneCatalog) -> String {
        let zone = catalog.zone(id: incident.originZone)?.name ?? unknownZoneName
        let sameZone = incidents.filter { $0.originZone == incident.originZone }.count > 1
        guard sameZone else { return zone }
        return zone + " " + IncidentPresentation(incident: incident).title.replacingOccurrences(of: "SOS ", with: "")
    }
}

/// The zone part of the Medic's SOS page. Latest check-in of the person, else the SOS's origin zone and time.
struct SOSZonePresentation: Equatable, Sendable {
    /// The catalog zone to outline on the map; nil when the zone is not in the catalog.
    let zoneID: UInt8?
    /// The zone's name; nil when it is not in the catalog.
    let zoneName: String?
    let location: ZoneLocationPresentation
    /// "Bar · 8 s ago" for the one-line form.
    let compactLine: String

    init(incident: Incident, checkIn: CheckIn?, now: Date, catalog: ZoneCatalog) {
        let id = checkIn?.zoneID ?? incident.originZone
        let time = checkIn?.time ?? incident.firstSeen
        let known = catalog.zone(id: id)
        zoneID = known?.id
        zoneName = known?.name
        location = ZoneLocationPresentation(zoneID: id, checkInTime: time, now: now, catalog: catalog)
        compactLine = known.map { "\($0.name) · \(AgeText.short(now.timeIntervalSince(time)))" }
            ?? ZoneLocationPresentation.unknownHeadline
    }

    /// The card shrinks to one line once UWB ranges (the arrow then fills the page).
    static func isCompact(uwbReading: UWBReading?) -> Bool {
        uwbReading != nil
    }

    /// Plain words under the zone card while there is no UWB reading; nil once the arrow is up.
    func guidanceLine(uwbReading: UWBReading?) -> String? {
        guard uwbReading == nil else { return nil }
        let tail = "The arrow appears when you're close."
        guard zoneID != nil, let name = zoneName else { return "Look around. \(tail)" }
        return "Go to the \(name). \(tail)"
    }
}

/// The Medic Venue overview: a count per zone for the map and the names by zone below it.
struct WhosWherePresentation: Equatable, Sendable {
    let zoneCounts: [UInt8: Int]
    let directory: ZoneDirectoryPresentation
    let summary: String

    var isEmpty: Bool { directory.sections.isEmpty }

    init(store: CheckInStore, catalog: ZoneCatalog, now: Date) {
        directory = ZoneDirectoryPresentation(store: store, catalog: catalog, now: now)
        zoneCounts = Dictionary(uniqueKeysWithValues: directory.sections.map { ($0.zoneID, $0.count) })
        summary = Self.summary(people: directory.sections.map(\.count).reduce(0, +), areas: directory.sections.count)
    }

    private static func summary(people: Int, areas: Int) -> String {
        guard people > 0 else { return "No one has checked in yet" }
        return "\(people) \(people == 1 ? "person" : "people") in \(areas) \(areas == 1 ? "area" : "areas")"
    }
}
