import Foundation

/// Lets at most one record per listener through every `minInterval`.
///
/// ESP32 nodes refresh their record 5 times a second and a duplicate-allowing scan delivers each refresh
/// several times; publishing every one re-rendered the whole Medic screen dozens of times a second and
/// froze menus and buttons in the hall (2026-12-12). Locations are smoothed over ~2 s, so 2 records a
/// second per listener lose nothing. Hearing the SOS or losing it always goes through at once.
struct RecordThrottle: Equatable, Sendable {
    static let minInterval: TimeInterval = 0.5

    private struct Passed: Equatable, Sendable {
        let at: Date
        let hearing: Bool
    }

    private let last: [ListenerRef: Passed]

    init() {
        self.init(last: [:])
    }

    private init(last: [ListenerRef: Passed]) {
        self.last = last
    }

    /// Whether `record` should be forwarded now, and the throttle to use next.
    func passing(_ record: ObservationRecord, at now: Date) -> (throttle: RecordThrottle, passes: Bool) {
        let key = ListenerRef(kind: record.listenerKind, id: record.listenerID)
        let hearing = record.sampleCount > 0
        if let previous = last[key], previous.hearing == hearing, now.timeIntervalSince(previous.at) < Self.minInterval {
            return (self, false)
        }
        var next = last
        next[key] = Passed(at: now, hearing: hearing)
        return (RecordThrottle(last: next), true)
    }
}
