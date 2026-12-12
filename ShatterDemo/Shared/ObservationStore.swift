import Foundation

/// Identifies the newest-wins slot an observation occupies.
struct ObservationKey: Hashable, Sendable {
    let kind: ListenerKind
    let id: UInt8
    let waypoint: UInt8
}

/// Recent per-listener observations. Immutable: every change returns a new store.
struct ObservationStore: Equatable, Sendable {
    static let defaultWindow: TimeInterval = 60
    static let minimumSampleCount: UInt8 = 5
    /// Anchors and stewards must have heard the SOS within this many seconds to count. A board keeps
    /// repeating its last reading (with a growing age) after the SOS goes quiet; that must not hold the dot
    /// in place. Drone waypoint readings keep the full window: the drone moved on, the victim did not.
    static let fixedListenerMaxAge: TimeInterval = 5

    private struct Entry: Equatable, Sendable {
        let record: ObservationRecord
        /// When the reading was taken: arrival time minus the record's reported age.
        let observedAt: Date
    }

    private let entries: [ObservationKey: Entry]

    init() {
        entries = [:]
    }

    private init(entries: [ObservationKey: Entry]) {
        self.entries = entries
    }

    var count: Int { entries.count }

    /// Newest reading per (kind, id, waypoint) wins; a tie goes to the new record.
    func adding(_ record: ObservationRecord, receivedAt: Date) -> ObservationStore {
        let key = ObservationKey(kind: record.listenerKind, id: record.listenerID, waypoint: record.waypoint)
        let entry = Entry(record: record, observedAt: receivedAt.addingTimeInterval(-record.ageSeconds))
        if let existing = entries[key], existing.observedAt > entry.observedAt { return self }
        return ObservationStore(entries: entries.merging([key: entry]) { _, new in new })
    }

    func pruned(now: Date, window: TimeInterval = ObservationStore.defaultWindow) -> ObservationStore {
        ObservationStore(entries: entries.filter { isFresh($0.value, now: now, window: window) })
    }

    /// Usable range observations for `sosID`.
    ///
    /// Records carrying `sosID` are used directly. Unbound records (sosID 0) are used only when exactly
    /// one SOS is active and it is `sosID`. In-transit, under-sampled, expired and unlocatable records are skipped.
    func observations(
        for sosID: UInt32, activeSOSIDs: Set<UInt32>, venue: VenueConfig, now: Date,
        window: TimeInterval = ObservationStore.defaultWindow
    ) -> [RangeObservation] {
        let bindsUnbound = activeSOSIDs.count == 1 && activeSOSIDs.contains(sosID)
        return entries
            .filter { isFresh($0.value, now: now, window: window) }
            .filter { $0.key.kind == .drone || isFresh($0.value, now: now, window: Self.fixedListenerMaxAge) }
            .filter { $0.value.record.sosID == sosID || ($0.value.record.sosID == 0 && bindsUnbound) }
            .filter { !$0.value.record.isInTransit && $0.value.record.sampleCount >= Self.minimumSampleCount }
            .sorted { ($0.key.kind.rawValue, $0.key.id, $0.key.waypoint) < ($1.key.kind.rawValue, $1.key.id, $1.key.waypoint) }
            .compactMap { rangeObservation(from: $0.value.record, venue: venue) }
    }

    private func isFresh(_ entry: Entry, now: Date, window: TimeInterval) -> Bool {
        now.timeIntervalSince(entry.observedAt) <= window
    }

    private func rangeObservation(from record: ObservationRecord, venue: VenueConfig) -> RangeObservation? {
        guard let position = venue.position(for: record) else { return nil }
        return RangeObservation(
            position: position, rssi: Double(record.rssi), rssiSpread: Double(record.rssiSpread),
            profile: venue.profile(for: record.listenerKind),
            listener: ListenerRef(kind: record.listenerKind, id: record.listenerID, waypoint: record.waypoint)
        )
    }
}
