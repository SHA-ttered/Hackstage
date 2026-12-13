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
