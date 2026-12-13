import Foundation

/// The attendee's "Safety score": points for sharing a fresh location (an own check-in made while a nearby
/// anchor was heard). +`pointsPerCheckIn`, at most once every `minInterval`. Immutable: `awarding` returns a new value.
struct SafetyScore: Codable, Equatable, Sendable {
    static let pointsPerCheckIn = 10
    /// Five minutes between two awards.
    static let minInterval: TimeInterval = 300

    let points: Int
    let lastAwarded: Date?

    init(points: Int = 0, lastAwarded: Date? = nil) {
        self.points = max(0, points)
        self.lastAwarded = lastAwarded
    }

    /// True when no award was made yet, the last one is at least `minInterval` old, or the clock went back.
    func canAward(at now: Date) -> Bool {
        guard let lastAwarded else { return true }
        let elapsed = now.timeIntervalSince(lastAwarded)
        return elapsed >= Self.minInterval || elapsed < 0
    }

    /// The score after a fresh location share at `now`; unchanged when it is too soon.
    func awarding(at now: Date) -> SafetyScore {
        guard canAward(at: now) else { return self }
        return SafetyScore(points: points + Self.pointsPerCheckIn, lastAwarded: now)
    }

    /// "Safety score · 120"
    var line: String { "Safety score · \(points)" }
    /// "Safety score 120 points"
    var accessibilityLabel: String { "Safety score \(points) \(points == 1 ? "point" : "points")" }
    static let caption = "Open the app to share where you are and earn points."

    // MARK: Storage

    /// The saved score, or zero when nothing (or something unreadable) is saved.
    static func load(from defaults: UserDefaults, key: String) -> SafetyScore {
        guard let data = defaults.data(forKey: key),
              let score = try? JSONDecoder().decode(SafetyScore.self, from: data) else { return SafetyScore() }
        return SafetyScore(points: score.points, lastAwarded: score.lastAwarded)
    }

    func save(to defaults: UserDefaults, key: String) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: key)
    }
}
