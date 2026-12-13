import Foundation

struct AnchorReading: Equatable, Sendable {
    let anchorID: UInt8
    let zoneID: UInt8
    let rssi: Int
}

/// Wi-Fi-style roaming: stay on the current anchor until another is better by `switchMarginDB`
/// for `dwellSeconds`. The first reading picks the strongest anchor at once.
struct ZoneRoaming: Equatable, Sendable {
    static let switchMarginDB = 6
    static let dwellSeconds: TimeInterval = 3

    private struct Challenge: Equatable, Sendable {
        let anchorID: UInt8
        let since: Date
    }

    private let current: AnchorReading?
    private let challenge: Challenge?

    init() {
        self.init(current: nil, challenge: nil)
    }

    private init(current: AnchorReading?, challenge: Challenge?) {
        self.current = current
        self.challenge = challenge
    }

    var currentAnchorID: UInt8? { current?.anchorID }
    var currentZoneID: UInt8? { current?.zoneID }

    func observing(_ readings: [AnchorReading], at now: Date) -> ZoneRoaming {
        guard let strongest = readings.max(by: { $0.rssi < $1.rssi }) else { return self }
        guard let current else { return ZoneRoaming(current: strongest, challenge: nil) }

        let currentRSSI = readings.first { $0.anchorID == current.anchorID }
        let isClearlyBetter = currentRSSI.map { strongest.rssi - $0.rssi >= Self.switchMarginDB } ?? true
        guard isClearlyBetter, strongest.anchorID != current.anchorID else {
            return ZoneRoaming(current: currentRSSI ?? current, challenge: nil)
        }

        let since = challenge?.anchorID == strongest.anchorID ? challenge!.since : now
        if now.timeIntervalSince(since) >= Self.dwellSeconds {
            return ZoneRoaming(current: strongest, challenge: nil)
        }
        return ZoneRoaming(current: currentRSSI ?? current, challenge: Challenge(anchorID: strongest.anchorID, since: since))
    }
}
