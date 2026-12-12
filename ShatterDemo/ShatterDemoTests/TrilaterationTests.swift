import Foundation
import Testing
@testable import ShatterDemo

/// Tiny deterministic LCG so the noisy tests are reproducible (no system randomness).
private struct SeededNoise {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    /// Uniform value in -amplitude...amplitude.
    mutating func next(amplitude: Double) -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        let unit = Double(state >> 11) / Double(1 << 53)
        return (unit * 2 - 1) * amplitude
    }
}

@Suite("Trilateration")
struct TrilaterationTests {
    private let geometry = VenueGeometry(width: 8, height: 6)
    private let profile = CalibrationProfile.esp32
    private let now = Date(timeIntervalSince1970: 1_000)

    private func observations(
        from anchors: [Point2D], truth: Point2D, bias: Double = 0, noise: Double = 0, seed: UInt64 = 1
    ) -> [RangeObservation] {
        var generator = SeededNoise(seed: seed)
        return anchors.enumerated().map { index, anchor in
            let exact = PathLossModel.predictedRSSI(
                distance: anchor.distance(to: truth), profile: profile, bias: bias
            )
            return RangeObservation(
                position: anchor, rssi: exact + generator.next(amplitude: noise), rssiSpread: 3,
                profile: profile, listener: ListenerRef(kind: .anchor, id: UInt8(index + 1))
            )
        }
    }

    private func estimate(_ observations: [RangeObservation]) -> LocationEstimate? {
        Trilateration.estimate(sosID: 7, observations: observations, geometry: geometry, now: now)
    }

    private let wellSpread = [
        Point2D(x: 0.5, y: 0.5), Point2D(x: 7.5, y: 0.5), Point2D(x: 7.5, y: 5.5),
        Point2D(x: 0.5, y: 5.5), Point2D(x: 4, y: 0.5), Point2D(x: 4, y: 5.5),
    ]

    // MARK: N >= 3

    @Test("three anchors with exact ranges locate the target to under 1 cm")
    func exactThreeAnchors() throws {
        let truth = Point2D(x: 3, y: 2.5)
        let anchors = [Point2D(x: 0.5, y: 0.5), Point2D(x: 7.5, y: 0.5), Point2D(x: 4, y: 5.5)]
        let result = try #require(estimate(observations(from: anchors, truth: truth)))
        #expect(result.center.distance(to: truth) < 0.01)
        #expect(result.method == .leastSquares)
        #expect(result.residualRMS < 0.01)
    }

    @Test("six anchors with deterministic +/-4 dB noise stay within 2.5 m", arguments: [UInt64(1), 2, 3, 4, 5])
    func noisySixAnchors(seed: UInt64) throws {
        let truth = Point2D(x: 5, y: 3.5)
        let result = try #require(estimate(observations(from: wellSpread, truth: truth, noise: 4, seed: seed)))
        #expect(result.center.distance(to: truth) < 2.5)
        #expect(result.contributors.count == 6)
    }

    @Test("a constant -10 dB bias is absorbed when four or more anchors are available")
    func biasRecovered() throws {
        let truth = Point2D(x: 2.5, y: 3)
        let result = try #require(estimate(observations(from: wellSpread, truth: truth, bias: -10)))
        #expect(result.center.distance(to: truth) < 0.5)
        #expect(result.method == .leastSquaresWithBias)
    }

    @Test("without bias handling the same data would be off, proving the bias term matters")
    func biasWouldHurtThreeAnchors() throws {
        let truth = Point2D(x: 2.5, y: 3)
        let three = Array(wellSpread.prefix(3))
        let result = try #require(estimate(observations(from: three, truth: truth, bias: -10)))
        #expect(result.method == .leastSquares)
        #expect(result.center.distance(to: truth) > 0.5)
    }

    @Test("collinear anchors give a larger radius than well-spread ones")
    func collinearInflatesRadius() throws {
        let truth = Point2D(x: 3, y: 3)
        let line = (0..<5).map { Point2D(x: 0.5 + Double($0) * 1.75, y: 0.5) }
        let spread = [
            Point2D(x: 0.5, y: 0.5), Point2D(x: 7.5, y: 0.5), Point2D(x: 7.5, y: 5.5),
            Point2D(x: 0.5, y: 5.5), Point2D(x: 4, y: 0.5),
        ]
        let onLine = try #require(estimate(observations(from: line, truth: truth, noise: 2, seed: 9)))
        let wide = try #require(estimate(observations(from: spread, truth: truth, noise: 2, seed: 9)))
        #expect(onLine.radius > wide.radius)
    }

    @Test("the estimate never leaves the room")
    func clampedToRoom() throws {
        let outside = Point2D(x: 14, y: -5)
        let result = try #require(estimate(observations(from: wellSpread, truth: outside)))
        #expect(result.center == geometry.clamped(result.center))
    }

    @Test("radius is at least 1.5 m even for perfect data")
    func radiusFloor() throws {
        let result = try #require(estimate(observations(from: wellSpread, truth: Point2D(x: 4, y: 3))))
        #expect(result.radius >= 1.5)
    }

    @Test("estimate carries the sosID, timestamp and contributors")
    func metadata() throws {
        let result = try #require(estimate(observations(from: wellSpread, truth: Point2D(x: 4, y: 3))))
        #expect(result.sosID == 7)
        #expect(result.computedAt == now)
        #expect(result.contributors.map(\.id) == [1, 2, 3, 4, 5, 6])
    }

    @Test("calling estimate twice gives identical results")
    func deterministic() {
        let input = observations(from: wellSpread, truth: Point2D(x: 5, y: 2), noise: 4, seed: 3)
        #expect(estimate(input) == estimate(input))
    }

    // MARK: N <= 2

    @Test("two observations place the point on the segment, nearer the stronger listener")
    func twoPoint() throws {
        let truth = Point2D(x: 3, y: 3)
        let anchors = [Point2D(x: 1, y: 3), Point2D(x: 7, y: 3)]
        let result = try #require(estimate(observations(from: anchors, truth: truth)))
        #expect(result.method == .twoPoint)
        #expect(result.center.distance(to: truth) < 0.01)
        #expect(result.radius >= 1.5)
    }

    @Test("two observations at the same spot fall back to that spot")
    func twoPointCoincident() throws {
        let spot = Point2D(x: 2, y: 2)
        let result = try #require(estimate(observations(from: [spot, spot], truth: Point2D(x: 3, y: 2))))
        #expect(result.center == spot)
    }

    @Test("one observation centres on the listener with the distance as radius")
    func singleRange() throws {
        let listener = Point2D(x: 2, y: 2)
        let truth = Point2D(x: 5, y: 2) // 3 m away
        let result = try #require(estimate(observations(from: [listener], truth: truth)))
        #expect(result.method == .singleRange)
        #expect(result.center == listener)
        #expect(abs(result.radius - 3) < 1e-6)
    }

    @Test("single range radius still honours the 1.5 m floor")
    func singleRangeFloor() throws {
        let listener = Point2D(x: 2, y: 2)
        let result = try #require(estimate(observations(from: [listener], truth: Point2D(x: 2.6, y: 2))))
        #expect(result.radius == 1.5)
    }

    @Test("no observations gives no estimate")
    func empty() {
        #expect(estimate([]) == nil)
    }
}
