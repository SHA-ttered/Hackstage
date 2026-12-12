import Foundation

/// Pure relay and incident-merge rules (no state, no side effects).
enum RelayRules {
    static let maxHops: UInt8 = 4

    /// Whether a Steward should (re)advertise this packet, given what it already relayed (keyed by `sosID`).
    /// - `false` if `hopCount >= maxHops`.
    /// - `true` if the `sosID` is unseen.
    /// - A cancel always wins: an active copy never replaces a seen cancelled one; a cancelled copy
    ///   replaces a seen active one.
    /// - Same status: only a strictly newer `timestamp` is relayed.
    static func shouldRelay(_ packet: SOSPacket, seen: [UInt32: SOSPacket]) -> Bool {
        guard packet.hopCount < maxHops else { return false }
        guard let previous = seen[packet.sosID] else { return true }
        switch (previous.status, packet.status) {
        case (.cancelled, .active):
            return false
        case (.active, .cancelled):
            return true
        default:
            return packet.timestamp > previous.timestamp
        }
    }

    /// A new packet with `hopCount + 1`. `finderZone`/`finderRSSI` are set only if not stamped yet.
    static func stamped(_ packet: SOSPacket, zone: UInt8, rssi: Int8) -> SOSPacket {
        SOSPacket(
            sosID: packet.sosID,
            status: packet.status,
            timestamp: packet.timestamp,
            originZone: packet.originZone,
            hopCount: packet.hopCount &+ 1,
            finderZone: packet.isStamped ? packet.finderZone : zone,
            finderRSSI: packet.isStamped ? packet.finderRSSI : rssi,
            version: packet.version
        )
    }

    /// Returns a new incident list with the report merged in (input never mutated):
    /// - New `sosID` + active packet → append a Red incident.
    /// - New `sosID` + cancelled packet → ignored.
    /// - Known `sosID` → keep the lowest hop, the strongest *direct* RSSI, add the relay's Finder
    ///   (`stewardName`, `finderZone`, `finderRSSI`) once per name when the packet is stamped,
    ///   update `lastUpdated`; once cancelled it stays cancelled.
    static func merge(_ incidents: [Incident], _ report: PacketReport) -> [Incident] {
        guard let index = incidents.firstIndex(where: { $0.sosID == report.packet.sosID }) else {
            guard report.packet.status == .active else { return incidents }
            return incidents + [newIncident(from: report)]
        }
        let merged = merging(incidents[index], with: report)
        return incidents.enumerated().map { $0.offset == index ? merged : $0.element }
    }

    private static func newIncident(from report: PacketReport) -> Incident {
        Incident(
            sosID: report.packet.sosID,
            originZone: report.packet.originZone,
            isCancelled: false,
            lowestHop: report.packet.hopCount,
            strongestDirectRSSI: report.via == .direct ? report.rssi : nil,
            finders: finder(from: report).map { [$0] } ?? [],
            firstSeen: report.receivedAt,
            lastUpdated: report.receivedAt
        )
    }

    private static func merging(_ incident: Incident, with report: PacketReport) -> Incident {
        let directRSSI: Int8? = {
            guard report.via == .direct else { return incident.strongestDirectRSSI }
            return max(incident.strongestDirectRSSI ?? report.rssi, report.rssi)
        }()
        let finders: [Finder] = {
            guard let finder = finder(from: report),
                  !incident.finders.contains(where: { $0.name == finder.name }) else {
                return incident.finders
            }
            return incident.finders + [finder]
        }()
        return Incident(
            sosID: incident.sosID,
            originZone: incident.originZone,
            isCancelled: incident.isCancelled || report.packet.status == .cancelled,
            lowestHop: min(incident.lowestHop, report.packet.hopCount),
            strongestDirectRSSI: directRSSI,
            finders: finders,
            firstSeen: incident.firstSeen,
            lastUpdated: report.receivedAt
        )
    }

    private static func finder(from report: PacketReport) -> Finder? {
        guard case .relay(let name) = report.via, report.packet.isStamped else { return nil }
        return Finder(name: name, zone: report.packet.finderZone, rssi: report.packet.finderRSSI)
    }
}
