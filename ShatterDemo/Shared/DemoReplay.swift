import Foundation

/// Scripted listener records for a victim standing at `victim`: what every anchor and steward post would report,
/// plus a drone that dwells at each waypoint and then walks to the next. Drives the Simulator and is the demo
/// backup when Bluetooth misbehaves. Noise is deterministic (same time, same records).
struct DemoReplay: Sendable {
    static let dwellSeconds: TimeInterval = 6
    static let transitSeconds: TimeInterval = 3
    /// Records refresh twice a second; noise changes per tick.
    static let ticksPerSecond = 2.0
    private static let sampleCount: UInt8 = 20
    private static let spreadDB: UInt8 = 3

    let venue: VenueConfig
    let victim: Point2D
    let noiseDB: Double

    init(venue: VenueConfig, victim: Point2D, noiseDB: Double = 2) {
        self.venue = venue
        self.victim = victim
        self.noiseDB = noiseDB
    }

    func records(at elapsed: TimeInterval) -> [ObservationRecord] {
        let tick = UInt64(max(elapsed, 0) * Self.ticksPerSecond)
        let fixed = (venue.anchors + venue.stewardSpots).map { spot in
            record(kind: spot.kind, id: spot.id, at: spot.position, waypoint: ObservationRecord.waypointNotApplicable, tick: tick)
        }
        return fixed + [droneRecord(at: elapsed, tick: tick)].compactMap { $0 }
    }

    private func droneRecord(at elapsed: TimeInterval, tick: UInt64) -> ObservationRecord? {
        let keys = venue.droneWaypoints.keys.sorted()
        guard !keys.isEmpty else { return nil }
        let leg = Self.dwellSeconds + Self.transitSeconds
        let phase = max(elapsed, 0).truncatingRemainder(dividingBy: leg * Double(keys.count))
        let index = min(Int(phase / leg), keys.count - 1)
        let key = keys[index]
        guard let point = venue.droneWaypoints[key] else { return nil }
        if phase - Double(index) * leg < Self.dwellSeconds {
            return record(kind: .drone, id: 1, at: point, waypoint: key, tick: tick)
        }
        return ObservationRecord(
            sosID: 0, listenerKind: .drone, listenerID: 1, rssi: -100, rssiSpread: 0, sampleCount: 0,
            ageDeciseconds: 0, waypoint: ObservationRecord.waypointInTransit
        )
    }

    private func record(kind: ListenerKind, id: UInt8, at point: Point2D, waypoint: UInt8, tick: UInt64) -> ObservationRecord {
        let exact = PathLossModel.predictedRSSI(distance: point.distance(to: victim), profile: venue.profile(for: kind), bias: 0)
        let seed = UInt64(kind.rawValue) << 48 | UInt64(id) << 40 | UInt64(waypoint) << 32 | tick
        let noisy = (exact + Self.uniform(seed: seed) * noiseDB).rounded()
        return ObservationRecord(
            sosID: 0, listenerKind: kind, listenerID: id, rssi: Int8(clamping: Int(noisy)), rssiSpread: Self.spreadDB,
            sampleCount: Self.sampleCount, ageDeciseconds: 0, waypoint: waypoint
        )
    }

    /// Deterministic value in -1...1 (one LCG step, then the top 53 bits).
    private static func uniform(seed: UInt64) -> Double {
        let mixed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        let scrambled = (mixed ^ (mixed >> 29)) &* 0xBF58_476D_1CE4_E5B9
        return Double(scrambled >> 11) / Double(1 << 53) * 2 - 1
    }
}
