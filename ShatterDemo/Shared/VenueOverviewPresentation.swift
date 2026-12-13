import Foundation

/// The Medic's always-on "Venue" overview: anchors on the plan with online/silent, a few names per zone
/// as chips, and the zones with an active SOS. Display only.
struct VenueOverviewPresentation: Equatable, Sendable {
    /// Names shown inside a zone area before "+N".
    static let maxNamesPerZone = 3

    struct AnchorMarker: Equatable, Sendable {
        /// "A1" for an ESP32, "S" for a station phone.
        let label: String
        let zoneID: UInt8
        let square: GridSquare
        let isOnline: Bool
        /// "A1 online", "S silent".
        let text: String
        /// "Anchor 1 in Bar, online".
        let accessibilityLabel: String
    }

    struct ZoneNames: Equatable, Sendable {
        let names: [String]
        let overflow: Int
        /// "ANNA", "BOB", "+2".
        var chips: [String] { names + (overflow > 0 ? ["+\(overflow)"] : []) }
    }

    let who: WhosWherePresentation
    let anchors: [AnchorMarker]
    let namesByZone: [UInt8: ZoneNames]
    let sosZoneIDs: Set<UInt8>

    init(
        layout: VenueLayout, store: CheckInStore, heartbeats: [UInt8: Date], sosZoneIDs: Set<UInt8>,
        catalog: ZoneCatalog, now: Date
    ) {
        who = WhosWherePresentation(store: store, catalog: catalog, now: now)
        anchors = layout.anchors.map { Self.marker($0, heardAt: heartbeats[$0.zoneID], catalog: catalog, now: now) }
        namesByZone = Dictionary(uniqueKeysWithValues: who.directory.sections.map { section in
            let names = section.people.map(\.name)
            return (section.zoneID, ZoneNames(
                names: Array(names.prefix(Self.maxNamesPerZone)),
                overflow: max(0, names.count - Self.maxNamesPerZone)
            ))
        })
        self.sosZoneIDs = sosZoneIDs
    }

    /// "A1 online · A2 silent"; nil when the plan has no anchors.
    var anchorsLine: String? {
        anchors.isEmpty ? nil : anchors.map(\.text).joined(separator: " · ")
    }

    /// The zone of each active SOS: the person's newest check-in, else the SOS's origin zone.
    static func sosZoneIDs(incidents: [Incident], checkIn: (UInt32) -> CheckIn?) -> Set<UInt8> {
        Set(incidents
            .filter { IncidentPresentation(incident: $0).isAlerting }
            .map { checkIn($0.sosID)?.zoneID ?? $0.originZone })
    }

    /// Online when the anchor's zone was heard within `StationStatus.silentAfterSeconds`.
    static func isOnline(heardAt: Date?, now: Date) -> Bool {
        guard let heardAt else { return false }
        return max(0, now.timeIntervalSince(heardAt)) <= StationStatus.silentAfterSeconds
    }

    private static func marker(_ anchor: VenueAnchor, heardAt: Date?, catalog: ZoneCatalog, now: Date) -> AnchorMarker {
        let label: String = switch anchor.kind {
        case .esp32(let id): "A\(id)"
        case .stationPhone: "S"
        }
        let online = isOnline(heardAt: heardAt, now: now)
        let state = online ? "online" : "silent"
        let zone = catalog.zone(id: anchor.zoneID)?.name ?? "zone \(anchor.zoneID)"
        return AnchorMarker(
            label: label, zoneID: anchor.zoneID, square: anchor.square, isOnline: online,
            text: "\(label) \(state)", accessibilityLabel: "\(anchor.label) in \(zone), \(state)"
        )
    }
}
