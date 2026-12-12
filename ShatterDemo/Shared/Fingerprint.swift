import Foundation

/// One calibrated direction across the room, measured by walking it.
///
/// In a reflective hall one listener's RSSI barely changes with distance, but the *difference* between
/// listeners does: `rssi(positive) - mean(rssi(negatives))`. The walk records that difference at known
/// fractions of the way from `start` (fraction 0) to `end` (fraction 1); a live difference is turned back
/// into a fraction by linear interpolation between those stops. Measuring with the real devices folds the
/// hall, the boards' different gains and the body into the calibration instead of fighting them.
struct AxisCalibration: Equatable, Sendable {
    struct Stop: Equatable, Sendable {
        let fraction: Double
        let difference: Double
    }

    struct Reading: Equatable, Sendable {
        /// 0...1 of the way from `start` to `end`.
        let value: Double
        /// One-sigma uncertainty, as a fraction of the axis.
        let sigma: Double
    }

    static let minSigma = 0.05
    static let maxSigma = 0.5
    /// Smoothed readings still wander about ±3 dB while the person stands still (measured 2026-12-12).
    static let noiseFloorDB = 3.0

    let positive: ListenerRef
    let negatives: [ListenerRef]
    let start: Point2D
    let end: Point2D
    /// Sorted by fraction; differences change in one direction only.
    let stops: [Stop]

    /// Nil unless there is at least one negative listener and two stops whose differences strictly
    /// rise or strictly fall with the fraction (a zig-zag cannot be inverted).
    init?(positive: ListenerRef, negatives: [ListenerRef], start: Point2D, end: Point2D, stops: [Stop]) {
        let sorted = stops.sorted { $0.fraction < $1.fraction }
        let steps = zip(sorted, sorted.dropFirst()).map { $1.difference - $0.difference }
        guard !negatives.isEmpty, sorted.count >= 2,
              steps.allSatisfy({ $0 > 0 }) || steps.allSatisfy({ $0 < 0 }) else { return nil }
        self.positive = positive
        self.negatives = negatives
        self.start = start
        self.end = end
        self.stops = sorted
    }

    var length: Double { start.distance(to: end) }

    var listeners: [ListenerRef] { [positive] + negatives }

    /// `rssi(positive) - mean(rssi(negatives))`, or nil when any of them is missing.
    func difference(in rssi: [ListenerRef: Double]) -> Double? {
        guard let top = rssi[positive] else { return nil }
        let others = negatives.compactMap { rssi[$0] }
        guard others.count == negatives.count else { return nil }
        return top - others.reduce(0, +) / Double(others.count)
    }

    /// The fraction for a measured difference (clamped to 0...1), with its uncertainty: the noise divided
    /// by the local slope (dB per unit fraction), so flat stretches of the axis are honestly vaguer.
    func fraction(forDifference difference: Double, noiseDB: Double = AxisCalibration.noiseFloorDB) -> Reading? {
        let segments = Array(zip(stops, stops.dropFirst()))
        guard let first = segments.first, let last = segments.last else { return nil }
        let rising = first.1.difference > first.0.difference
        let segment = segments.first { lower, upper in
            (min(lower.difference, upper.difference)...max(lower.difference, upper.difference)).contains(difference)
        } ?? (beyondStart(difference, rising: rising) ? first : last)
        let (lower, upper) = segment
        let span = upper.difference - lower.difference
        let t = min(max((difference - lower.difference) / span, 0), 1)
        let slope = abs(span) / (upper.fraction - lower.fraction)
        let sigma = min(max(noiseDB / slope, Self.minSigma), Self.maxSigma)
        return Reading(value: lower.fraction + t * (upper.fraction - lower.fraction), sigma: sigma)
    }

    /// Whether `difference` lies past the fraction-0 end of the calibrated range.
    private func beyondStart(_ difference: Double, rising: Bool) -> Bool {
        rising ? difference < stops[0].difference : difference > stops[0].difference
    }
}

/// The calibrated axes of one room: `x` along the two anchors, `y` (optional) from their line towards a
/// steward post. `y.start` must lie on the x line, so a y fraction shifts the x point across the room.
/// Both axes are assumed to run along the room's x and y directions (spreads are drawn axis-aligned).
struct FingerprintCalibration: Equatable, Sendable {
    let x: AxisCalibration
    let y: AxisCalibration?
}

extension FingerprintCalibration {
    /// Hall walk, 2026-12-12: attendee side-on, 10 s per stop, typical value from the Listeners panel.
    /// Raw data: firmware/shatter-node/test/calibration/hall-2026-12-12-axis-a1-a2.json. No y axis yet.
    static let hall: FingerprintCalibration = {
        let anchors = VenueConfig.hall.anchors
        let x = AxisCalibration(
            positive: ListenerRef(kind: .anchor, id: 1), negatives: [ListenerRef(kind: .anchor, id: 2)],
            start: HallLayout.oneMetreIn(from: anchors[0].position, towards: anchors[1].position),
            end: HallLayout.oneMetreIn(from: anchors[1].position, towards: anchors[0].position),
            stops: [
                .init(fraction: 0, difference: 14), .init(fraction: 0.25, difference: 4),
                .init(fraction: 0.5, difference: -3), .init(fraction: 0.75, difference: -7),
                .init(fraction: 1, difference: -11),
            ]
        )
        // Constant data, checked by FingerprintTests; a nil here is a programming error.
        guard let x else { preconditionFailure("hall calibration stops must be monotonic") }
        return FingerprintCalibration(x: x, y: nil)
    }()
}

/// Locates an SOS from the listeners' RSSI differences and a `FingerprintCalibration`.
enum FingerprintLocator {
    /// The dot is never claimed to be tighter than this along an axis.
    static let minSpreadMetres = 1.0
    /// The smoothed records' spread is an IQR; IQR / 1.35 ≈ one sigma.
    private static let iqrPerSigma = 1.35

    /// Nil when either x-axis listener is missing (the caller falls back to trilateration).
    /// Without a usable y axis the dot sits mid-room across, with a half-room spread.
    static func estimate(
        sosID: UInt32, observations: [RangeObservation], calibration: FingerprintCalibration,
        geometry: VenueGeometry, now: Date
    ) -> LocationEstimate? {
        let byListener = Dictionary(
            observations.map { (ListenerRef(kind: $0.listener.kind, id: $0.listener.id), $0) }
        ) { _, newest in newest }
        let rssi = byListener.mapValues(\.rssi)
        guard let x = reading(calibration.x, rssi: rssi, observations: byListener) else { return nil }
        let along = point(on: calibration.x, at: x.value)
        let spreadX = max(minSpreadMetres, x.sigma * calibration.x.length)
        var contributors = calibration.x.listeners
        let center: Point2D
        let spreadY: Double
        if let yAxis = calibration.y, let y = reading(yAxis, rssi: rssi, observations: byListener) {
            let offset = Point2D(x: yAxis.end.x - yAxis.start.x, y: yAxis.end.y - yAxis.start.y)
            center = Point2D(x: along.x + y.value * offset.x, y: along.y + y.value * offset.y)
            spreadY = max(minSpreadMetres, y.sigma * yAxis.length)
            contributors += yAxis.listeners.filter { !contributors.contains($0) }
        } else {
            center = Point2D(x: along.x, y: geometry.height / 2)
            spreadY = geometry.height / 2
        }
        return LocationEstimate(
            sosID: sosID, center: geometry.clamped(center), radius: max(spreadX, spreadY), method: .fingerprint,
            contributors: contributors, residualRMS: 0, computedAt: now, spread: Point2D(x: spreadX, y: spreadY)
        )
    }

    private static func reading(
        _ axis: AxisCalibration, rssi: [ListenerRef: Double], observations: [ListenerRef: RangeObservation]
    ) -> AxisCalibration.Reading? {
        guard let difference = axis.difference(in: rssi) else { return nil }
        let spreads = axis.listeners.compactMap { observations[$0]?.rssiSpread }
        let measured = sqrt(spreads.reduce(0) { $0 + $1 * $1 }) / iqrPerSigma
        return axis.fraction(forDifference: difference, noiseDB: max(AxisCalibration.noiseFloorDB, measured))
    }

    private static func point(on axis: AxisCalibration, at fraction: Double) -> Point2D {
        Point2D(
            x: axis.start.x + fraction * (axis.end.x - axis.start.x),
            y: axis.start.y + fraction * (axis.end.y - axis.start.y)
        )
    }
}
