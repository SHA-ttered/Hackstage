import Foundation

/// The newest record from one listener and when the Medic got it (any record, SOS heard or not).
struct HeardRecord: Equatable, Sendable {
    let record: ObservationRecord
    let receivedAt: Date
}

/// One row of the Medic's "Listeners" panel: is each node online, and does it hear the SOS?
/// Used to check the hardware (a board that never shows up, or shows up with the wrong id) and as network health.
struct ListenerStatus: Equatable, Identifiable, Sendable {
    enum State: Equatable, Sendable {
        /// Enough SOS samples to count towards the location.
        case hearing
        /// Broadcasting, but not hearing the SOS (yet).
        case noSOS
        /// Nothing received for `silentAfterSeconds`, or never.
        case silent
    }

    static let silentAfterSeconds: TimeInterval = 3

    let id: String
    let kind: ListenerKind
    let label: String
    let detail: String
    let state: State

    /// Anchors in the layout always get a row (so a missing board shows up); heard stewards and drones follow.
    static func rows(heard: [HeardRecord], venue: VenueConfig, now: Date) -> [ListenerStatus] {
        let byKey = Dictionary(heard.map { (Key(kind: $0.record.listenerKind, id: $0.record.listenerID), $0) }) { _, newest in newest }
        let expected = venue.anchors.map { Key(kind: .anchor, id: $0.id) }
        let keys = expected + byKey.keys.filter { !expected.contains($0) }.sorted()
        return keys.map { key in
            ListenerStatus(
                id: "\(key.kind)-\(key.id)", kind: key.kind, label: label(for: key, venue: venue),
                detail: byKey[key].map { detail(for: $0, now: now) } ?? "Never heard",
                state: byKey[key].map { state(for: $0, now: now) } ?? .silent
            )
        }
    }

    /// "2 of 3 online · 1 hears the SOS".
    static func summary(_ rows: [ListenerStatus]) -> String {
        let online = rows.filter { $0.state != .silent }.count
        let hearing = rows.filter { $0.state == .hearing }.count
        return "\(online) of \(rows.count) online · \(hearing) \(hearing == 1 ? "hears" : "hear") the SOS"
    }

    // MARK: - Private

    private struct Key: Hashable, Comparable {
        let kind: ListenerKind
        let id: UInt8

        static func < (lhs: Key, rhs: Key) -> Bool {
            (lhs.kind.order, lhs.id) < (rhs.kind.order, rhs.id)
        }
    }

    private static func label(for key: Key, venue: VenueConfig) -> String {
        switch key.kind {
        case .anchor:
            let known = venue.anchors.first { $0.id == key.id }
            return known?.name ?? "Anchor \(key.id) (not in layout)"
        case .steward:
            let known = venue.stewardSpots.first { $0.id == key.id }
            return known.map { "Steward · \($0.name)" } ?? "Steward \(key.id) (not in layout)"
        case .drone:
            return key.id == 1 ? "Drone" : "Drone \(key.id)"
        }
    }

    /// The board is online but its SOS reading is older than a fixed listener may use (it is repeating it).
    private static func lostSOS(_ heard: HeardRecord) -> Bool {
        heard.record.sampleCount > 0 && heard.record.ageSeconds > ObservationStore.fixedListenerMaxAge
    }

    private static func state(for heard: HeardRecord, now: Date) -> State {
        if now.timeIntervalSince(heard.receivedAt) > silentAfterSeconds { return .silent }
        if lostSOS(heard) { return .noSOS }
        return heard.record.sampleCount >= ObservationStore.minimumSampleCount ? .hearing : .noSOS
    }

    private static func detail(for heard: HeardRecord, now: Date) -> String {
        let record = heard.record
        let base: String
        switch state(for: heard, now: now) {
        case .silent:
            return "No signal for \(Int(now.timeIntervalSince(heard.receivedAt))) s"
        case .noSOS:
            base = lostSOS(heard)
                ? "Online · SOS lost \(Int(record.ageSeconds)) s ago"
                : "Online · no SOS heard"
        case .hearing:
            base = "\(record.rssi) dBm ±\(record.rssiSpread) · \(record.sampleCount) samples"
        }
        guard record.listenerKind == .drone else { return base }
        if record.isInTransit { return base + " · moving" }
        return record.waypoint == ObservationRecord.waypointNotApplicable ? base : base + " · WP \(record.waypoint)"
    }
}

private extension ListenerKind {
    /// Row order: anchors, stewards, drone.
    var order: Int {
        switch self {
        case .anchor: 0
        case .steward: 1
        case .drone: 2
        }
    }
}
