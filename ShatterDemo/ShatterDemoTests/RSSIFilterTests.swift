import Foundation
import Testing
@testable import ShatterDemo

@Suite("RSSIFilter")
struct RSSIFilterTests {
    @Test("a new filter has no value and the default alpha")
    func initialState() {
        let filter = RSSIFilter()
        #expect(filter.value == nil)
        #expect(filter.alpha == 0.3)
    }

    @Test("the first sample becomes the value")
    func firstSample() {
        let filter = RSSIFilter().adding(-70)
        #expect(filter.value == -70)
    }

    @Test("later samples use alpha * sample + (1 - alpha) * value")
    func emaMath() throws {
        let filter = RSSIFilter(alpha: 0.3).adding(-70).adding(-60)
        let value = try #require(filter.value)
        #expect(abs(value - (-67)) < 1e-9)
    }

    @Test("EMA with a custom alpha", arguments: [(0.5, -65.0), (1.0, -60.0), (0.0, -70.0)])
    func customAlpha(alpha: Double, expected: Double) throws {
        let filter = RSSIFilter(alpha: alpha).adding(-70).adding(-60)
        let value = try #require(filter.value)
        #expect(abs(value - expected) < 1e-9)
    }

    @Test("a constant signal stays constant")
    func constantSignal() throws {
        var filter = RSSIFilter()
        for _ in 0..<20 { filter = filter.adding(-80) }
        let value = try #require(filter.value)
        #expect(abs(value + 80) < 1e-9)
    }

    @Test("adding returns a new filter and leaves the original untouched")
    func immutability() {
        let original = RSSIFilter(alpha: 0.3, value: -70)
        let updated = original.adding(-50)
        #expect(original.value == -70)
        #expect(updated.value != original.value)
    }

    @Test("adding preserves alpha")
    func preservesAlpha() {
        #expect(RSSIFilter(alpha: 0.8).adding(-60).adding(-70).alpha == 0.8)
    }
}

@Suite("ProximityLevel")
struct ProximityLevelTests {
    @Test("RSSI maps to buckets with exclusive upper bounds", arguments: [
        (nil, ProximityLevel.lost),
        (-120.0, .cold),
        (-85.01, .cold),
        (-85.0, .warm),
        (-70.01, .warm),
        (-70.0, .hot),
        (-55.01, .hot),
        (-55.0, .onTop),
        (-30.0, .onTop),
        (0.0, .onTop),
    ] as [(Double?, ProximityLevel)])
    func levelBoundaries(rssi: Double?, expected: ProximityLevel) {
        #expect(ProximityLevel.level(forRSSI: rssi) == expected)
    }

    @Test("with a previous level, changes need 4 dB past the boundary", arguments: [
        // previous, rssi, expected
        (ProximityLevel.lost, -72.0, ProximityLevel.warm),   // first reading applies at once
        (.warm, nil, .lost),                               // losing the signal applies at once
        (.warm, -68.0, .warm),                             // 2 dB into hot: stays warm
        (.warm, -66.0, .hot),                              // 4 dB into hot: hot
        (.hot, -72.0, .hot),                               // 2 dB into warm: stays hot
        (.hot, -75.0, .warm),                              // 5 dB into warm: warm
        (.cold, -86.0, .cold),                             // still cold
        (.cold, -60.0, .hot),                              // a big jump skips levels
        (.onTop, -57.0, .onTop),                           // 2 dB below right-here: stays
        (.warm, -72.0, .warm),                             // same level
    ] as [(ProximityLevel, Double?, ProximityLevel)])
    func hysteresis(previous: ProximityLevel, rssi: Double?, expected: ProximityLevel) {
        #expect(ProximityLevel.level(forRSSI: rssi, previous: previous) == expected)
    }

    @Test("labels", arguments: [
        (ProximityLevel.lost, "Searching…"),
        (.cold, "Cold"),
        (.warm, "Warm"),
        (.hot, "Hot"),
        (.onTop, "Right here"),
    ])
    func labels(level: ProximityLevel, expected: String) {
        #expect(level.label == expected)
    }

    @Test("levels are ordered from lost to onTop")
    func ordering() {
        #expect(ProximityLevel.lost < .cold)
        #expect(ProximityLevel.cold < .warm)
        #expect(ProximityLevel.warm < .hot)
        #expect(ProximityLevel.hot < .onTop)
        #expect(ProximityLevel.allCases.count == 5)
    }
}
