import Foundation

extension StationConnectionPresentation {
    /// The line for a station in `ownZoneID`: other catalog zones whose station was heard within
    /// `StationStatus.silentAfterSeconds`. The own zone never counts; a heartbeat dated in the future is fresh.
    init(heartbeats: [UInt8: Date], ownZoneID: UInt8?, now: Date, catalog: ZoneCatalog = .standard) {
        let others = heartbeats.filter { zoneID, heardAt in
            zoneID != ownZoneID
                && catalog.zone(id: zoneID) != nil
                && now.timeIntervalSince(heardAt) <= StationStatus.silentAfterSeconds
        }
        self.init(otherStations: others.count)
    }
}

/// The red block at the top of the Station screen: "SOS · ANAA · Bar". Name and area are left out when unknown.
/// Plain words only: no signal strength, hops or radio terms.
struct StationSOSPresentation: Equatable, Sendable {
    let text: String
    let accessibilityLabel: String

    init(packet: SOSPacket, name: UserName?, checkInZoneID: UInt8?, catalog: ZoneCatalog) {
        let zoneName = [checkInZoneID, packet.originZone].lazy
            .compactMap { $0.flatMap { catalog.zone(id: $0) }?.name }
            .first
        text = (["SOS"] + [name?.letters, zoneName].compactMap { $0 }).joined(separator: " · ")
        let who = name?.letters
        let place = zoneName.map { "at the \($0)" }
        accessibilityLabel = who == nil && place == nil
            ? "SOS"
            : "SOS. " + [who, place].compactMap { $0 }.joined(separator: ", ")
    }

    /// Cancelled SOS are not shown on the Station screen.
    static func isShown(_ packet: SOSPacket) -> Bool {
        packet.status == .active
    }
}
