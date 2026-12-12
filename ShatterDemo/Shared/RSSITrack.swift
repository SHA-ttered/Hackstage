import Foundation

/// A phone's own smoothing of the SOS beacon's RSSI, so a steward phone reports like an ESP32 anchor:
/// median of the last 9 samples, then EMA 0.3 over the medians (first median seeds it); spread is the
/// inter-quartile range of the window; silent for `staleAfter` = SOS lost (no samples). Mirrors the
/// firmware's `shatter_rssi_track` so steward and anchor records mean the same thing.
struct RSSITrack: Equatable, Sendable {
    static let window = 9
    static let staleAfter = ObservationStore.fixedListenerMaxAge
    private static let alpha = 0.3
    private static let maxCount = Int(UInt8.max)
    private static let decisecondsPerSecond = 10.0

    private let samples: [Int]
    private let smoothed: Double?
    private let count: Int
    private let lastHeard: Date?

    init() {
        self.init(samples: [], smoothed: nil, count: 0, lastHeard: nil)
    }

    private init(samples: [Int], smoothed: Double?, count: Int, lastHeard: Date?) {
        self.samples = samples
        self.smoothed = smoothed
        self.count = count
        self.lastHeard = lastHeard
    }

    /// Adds a raw RSSI sample; non-negative values (iOS reports 127 for "unavailable") are ignored.
    func adding(_ rssi: Int, at time: Date) -> RSSITrack {
        guard rssi < 0 else { return self }
        let window = Array((samples + [rssi]).suffix(Self.window))
        let median = Self.median(window)
        let next = smoothed.map { Self.alpha * median + (1 - Self.alpha) * $0 } ?? median
        return RSSITrack(samples: window, smoothed: next, count: min(count + 1, Self.maxCount), lastHeard: time)
    }

    /// This listener's record now. Unheard or silent for `staleAfter`: zero samples (online, no SOS).
    func record(kind: ListenerKind, id: UInt8, now: Date) -> ObservationRecord {
        guard let lastHeard, let smoothed, now.timeIntervalSince(lastHeard) < Self.staleAfter else {
            return ObservationRecord(sosID: 0, listenerKind: kind, listenerID: id, rssi: 0, rssiSpread: 0, sampleCount: 0, ageDeciseconds: 0)
        }
        let age = (now.timeIntervalSince(lastHeard) * Self.decisecondsPerSecond).rounded(.down)
        return ObservationRecord(
            sosID: 0, listenerKind: kind, listenerID: id, rssi: Int8(clamping: Int(smoothed.rounded())),
            rssiSpread: UInt8(clamping: Self.spread(samples)), sampleCount: UInt8(clamping: count),
            ageDeciseconds: UInt8(clamping: Int(max(age, 0)))
        )
    }

    private static func median(_ values: [Int]) -> Double {
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2)
            ? Double(sorted[middle - 1] + sorted[middle]) / 2
            : Double(sorted[middle])
    }

    /// IQR as in the firmware: `s[ceil(3(n-1)/4)] - s[(n-1)/4]`, or max - min below 4 samples.
    private static func spread(_ values: [Int]) -> Int {
        let sorted = values.sorted()
        guard let low = sorted.first, let high = sorted.last else { return 0 }
        guard sorted.count >= 4 else { return high - low }
        let n = sorted.count - 1
        return sorted[(3 * n + 3) / 4] - sorted[n / 4]
    }
}
