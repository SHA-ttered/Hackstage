import Foundation

/// One ESP32 Beacon heard by the phone.
struct AnchorSighting: Equatable, Sendable {
    let anchorID: UInt8
    let zoneID: UInt8
    let rssi: Int
}

/// Turns a stream of Beacon sightings into "the phone is now in zone X". Per anchor it smooths the RSSI,
/// forgets anchors unheard for `silenceSeconds`, waits `settleSeconds` after the first sighting so the first
/// roaming decision sees every anchor in range (not just the one heard first), and then lets `ZoneRoaming`
/// (6 dB margin, 3 s dwell) pick the zone. Immutable: each sighting returns the next tracker.
struct AnchorTracker: Equatable, Sendable {
    /// Wait after the first sighting before the first zone decision.
    static let settleSeconds: TimeInterval = 1.5
    /// An anchor not heard for this long no longer counts.
    static let silenceSeconds: TimeInterval = 5

    private struct Entry: Equatable, Sendable {
        let zoneID: UInt8
        let filter: RSSIFilter
        let lastHeard: Date
    }

    private let entries: [UInt8: Entry]
    private let firstSighting: Date?
    private let roaming: ZoneRoaming
    private let reportedZone: UInt8?

    init() {
        self.init(entries: [:], firstSighting: nil, roaming: ZoneRoaming(), reportedZone: nil)
    }

    private init(entries: [UInt8: Entry], firstSighting: Date?, roaming: ZoneRoaming, reportedZone: UInt8?) {
        self.entries = entries
        self.firstSighting = firstSighting
        self.roaming = roaming
        self.reportedZone = reportedZone
    }

    /// The smoothed readings of the anchors heard within `silenceSeconds` of `now`.
    func liveReadings(at now: Date) -> [AnchorReading] {
        entries
            .filter { now.timeIntervalSince($0.value.lastHeard) < Self.silenceSeconds }
            .sorted { $0.key < $1.key }
            .compactMap { id, entry in
                entry.filter.value.map { AnchorReading(anchorID: id, zoneID: entry.zoneID, rssi: Int($0.rounded())) }
            }
    }

    /// The next tracker, and the zone when (and only when) it differs from the one reported before.
    func hearing(_ sighting: AnchorSighting, at now: Date) -> (tracker: AnchorTracker, changedZone: UInt8?) {
        let live = entries.filter { now.timeIntervalSince($0.value.lastHeard) < Self.silenceSeconds }
        let previous = live[sighting.anchorID]?.filter ?? RSSIFilter()
        let updated = live.merging([
            sighting.anchorID: Entry(
                zoneID: sighting.zoneID, filter: previous.adding(Double(sighting.rssi)), lastHeard: now
            )
        ]) { _, new in new }
        let first = live.isEmpty ? now : (firstSighting ?? now)
        let base = AnchorTracker(entries: updated, firstSighting: first, roaming: roaming, reportedZone: reportedZone)
        return base.decided(at: now)
    }

    private func decided(at now: Date) -> (tracker: AnchorTracker, changedZone: UInt8?) {
        guard let firstSighting, now.timeIntervalSince(firstSighting) >= Self.settleSeconds else { return (self, nil) }
        let next = roaming.observing(liveReadings(at: now), at: now)
        let zone = next.currentZoneID
        let changed = zone != reportedZone ? zone : nil
        let tracker = AnchorTracker(
            entries: entries, firstSighting: firstSighting, roaming: next, reportedZone: changed ?? reportedZone
        )
        return (tracker, changed)
    }
}

/// Throttles sightings before they reach the coordinator: ignores impossible RSSI values and repeats of
/// the same anchor inside `minInterval` (a board sends about 5 Beacons a second, the phone hears each
/// several times with `AllowDuplicates`).
struct AnchorSightingFilter: Equatable, Sendable {
    static let minInterval: TimeInterval = 0.5
    /// RSSI of a heard advertisement is negative dBm; 0 and 127 mean "not available".
    private static let maxValidRSSI = -1

    private var lastAdmitted: [UInt8: Date] = [:]

    mutating func admits(_ sighting: AnchorSighting, at now: Date) -> Bool {
        guard sighting.rssi <= Self.maxValidRSSI else { return false }
        if let last = lastAdmitted[sighting.anchorID], now.timeIntervalSince(last) < Self.minInterval { return false }
        lastAdmitted[sighting.anchorID] = now
        return true
    }

    mutating func reset() {
        lastAdmitted = [:]
    }
}
