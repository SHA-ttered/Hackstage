import Foundation

/// Pure helpers for walking a cue list by show time.
enum ShowTimeline {
    /// Cues with `start <= at < end`, sorted by `at` then `id`. Consecutive ticks never repeat a cue.
    static func cues(_ cues: [ShowCue], from start: TimeInterval, to end: TimeInterval) -> [ShowCue] {
        sorted(cues).filter { $0.at >= start && $0.at < end }
    }

    /// The latest cue with `at <= time`, or nil before the first cue.
    static func currentCue(_ cues: [ShowCue], at time: TimeInterval) -> ShowCue? {
        sorted(cues).last { $0.at <= time }
    }

    /// The first cue with `at > time`, or nil after the last cue.
    static func nextCue(_ cues: [ShowCue], after time: TimeInterval) -> ShowCue? {
        sorted(cues).first { $0.at > time }
    }

    /// The first cue with `hapticDrop == true` and `at > time`, or nil.
    static func nextDrop(_ cues: [ShowCue], after time: TimeInterval) -> ShowCue? {
        sorted(cues).first { $0.hapticDrop && $0.at > time }
    }

    private static func sorted(_ cues: [ShowCue]) -> [ShowCue] {
        cues.sorted { ($0.at, $0.id) < ($1.at, $1.id) }
    }
}
