import Foundation

/// "8 s ago" / "2 min ago" and the spoken form. Future times clamp to "just now".
enum AgeText {
    static let justNowSeconds: TimeInterval = 5
    private static let secondsPerMinute = 60
    private static let secondsPerHour = 3_600

    /// "just now", "8 s ago", "2 min ago", "3 h ago".
    static func short(_ age: TimeInterval) -> String {
        let seconds = whole(age)
        if isJustNow(age) { return "just now" }
        if seconds < secondsPerMinute { return "\(seconds) s ago" }
        if seconds < secondsPerHour { return "\(seconds / secondsPerMinute) min ago" }
        return "\(seconds / secondsPerHour) h ago"
    }

    /// "just now", "8 seconds ago", "1 minute ago", "2 hours ago".
    static func spoken(_ age: TimeInterval) -> String {
        let seconds = whole(age)
        if isJustNow(age) { return "just now" }
        if seconds < secondsPerMinute { return "\(unit(seconds, "second")) ago" }
        if seconds < secondsPerHour { return "\(unit(seconds / secondsPerMinute, "minute")) ago" }
        return "\(unit(seconds / secondsPerHour, "hour")) ago"
    }

    private static func whole(_ age: TimeInterval) -> Int {
        Int(max(0, age))
    }

    private static func isJustNow(_ age: TimeInterval) -> Bool {
        age < justNowSeconds
    }

    private static func unit(_ n: Int, _ word: String) -> String {
        n == 1 ? "1 \(word)" : "\(n) \(word)s"
    }
}

/// Where someone is and how fresh that is. No stale state: a location never expires.
struct ZoneLocationPresentation: Equatable, Sendable {
    static let unknownHeadline = "Area not known yet"

    let headline: String
    let subtitle: String?
    let accessibilityLabel: String
    let attendeeLine: String
    let sosLine: String

    init(zoneID: UInt8?, checkInTime: Date?, now: Date, catalog: ZoneCatalog) {
        guard let zoneName = zoneID.flatMap({ catalog.zone(id: $0) })?.name else {
            headline = Self.unknownHeadline
            subtitle = nil
            accessibilityLabel = Self.unknownHeadline
            attendeeLine = "Finding your area…"
            sosLine = "SOS sent"
            return
        }
        headline = zoneName
        attendeeLine = "You're at the \(zoneName)"
        sosLine = "SOS sent · \(zoneName)"
        if let checkInTime {
            let age = now.timeIntervalSince(checkInTime)
            subtitle = "Updated \(AgeText.short(age))"
            accessibilityLabel = "At the \(zoneName), updated \(AgeText.spoken(age))"
        } else {
            subtitle = nil
            accessibilityLabel = "At the \(zoneName)"
        }
    }
}
