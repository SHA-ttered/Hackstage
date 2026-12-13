import Foundation

/// One person's newest known zone. Locations never expire.
struct CheckIn: Hashable, Sendable {
    let name: UserName
    let zoneID: UInt8
    let time: Date
}

enum CheckInMergeResult: Equatable, Sendable {
    case added
    case replaced
    case unchanged
    /// The incoming check-in is older than `newest`; the sender should delete its obsolete entry.
    case rejectedStale(newest: CheckIn)
}

/// Newest time wins, per name (same time: higher zone id).
struct CheckInStore: Equatable, Sendable {
    private let entries: [UserName: CheckIn]

    init() {
        entries = [:]
    }

    private init(entries: [UserName: CheckIn]) {
        self.entries = entries
    }

    var count: Int { entries.count }
    var isEmpty: Bool { entries.isEmpty }

    func checkIn(for name: UserName) -> CheckIn? {
        entries[name]
    }

    func merging(_ incoming: CheckIn) -> (store: CheckInStore, result: CheckInMergeResult) {
        guard let current = entries[incoming.name] else {
            return (with(incoming), .added)
        }
        if Self.isNewer(incoming, than: current) { return (with(incoming), .replaced) }
        if incoming.time < current.time { return (self, .rejectedStale(newest: current)) }
        return (self, .unchanged)
    }

    /// Later time wins; the same time goes to the higher zone id (the ESP32 table also breaks a further
    /// tie with the higher SOS id, which `CheckIn` does not carry).
    static func isNewer(_ a: CheckIn, than b: CheckIn) -> Bool {
        a.time != b.time ? a.time > b.time : a.zoneID > b.zoneID
    }

    /// Check-ins in a zone, sorted by name.
    func checkIns(inZone zoneID: UInt8) -> [CheckIn] {
        entries.values.filter { $0.zoneID == zoneID }.sorted { $0.name < $1.name }
    }

    func count(inZone zoneID: UInt8) -> Int {
        entries.values.filter { $0.zoneID == zoneID }.count
    }

    /// Zone ids that hold at least one person, ascending.
    var zoneIDs: [UInt8] {
        Set(entries.values.map(\.zoneID)).sorted()
    }

    private func with(_ checkIn: CheckIn) -> CheckInStore {
        CheckInStore(entries: entries.merging([checkIn.name: checkIn]) { _, new in new })
    }
}
