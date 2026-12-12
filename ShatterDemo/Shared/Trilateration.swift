import Foundation

/// Identifies one listener (and, for drones, the waypoint it hovered at).
struct ListenerRef: Equatable, Hashable, Sendable {
    let kind: ListenerKind
    let id: UInt8
    let waypoint: UInt8

    init(kind: ListenerKind, id: UInt8, waypoint: UInt8 = ObservationRecord.waypointNotApplicable) {
        self.kind = kind
        self.id = id
        self.waypoint = waypoint
    }
}

/// One listener at a known position that heard the SOS beacon at `rssi`.
struct RangeObservation: Equatable, Sendable {
    let position: Point2D
    let rssi: Double
    let rssiSpread: Double
    let profile: CalibrationProfile
    let listener: ListenerRef
}

enum EstimateMethod: Equatable, Sendable {
    /// Four or more listeners; position and a shared RSSI offset solved together.
    case leastSquaresWithBias
    /// Three listeners (distance domain), or four or more when the bias fit is unreliable.
    case leastSquares
    case twoPoint
    case singleRange
    /// RSSI differences mapped through a walked `FingerprintCalibration`.
    case fingerprint
    /// One fixed listener hears the SOS very strongly (`ProximityLocator`).
    case nextTo
}

struct LocationEstimate: Equatable, Sendable {
    let sosID: UInt32
    let center: Point2D
    /// Uncertainty radius in metres, never below `Trilateration.minRadius`.
    let radius: Double
    let method: EstimateMethod
    let contributors: [ListenerRef]
    /// RMS of `|center - listener| - measuredDistance` in metres.
    let residualRMS: Double
    let computedAt: Date
    /// Half-widths in metres along the room's x and y when the uncertainty is not round (fingerprint:
    /// tight along a calibrated axis, wide across it); nil means a circle of `radius`.
    let spread: Point2D?

    init(
        sosID: UInt32, center: Point2D, radius: Double, method: EstimateMethod, contributors: [ListenerRef],
        residualRMS: Double, computedAt: Date, spread: Point2D? = nil
    ) {
        self.sosID = sosID
        self.center = center
        self.radius = radius
        self.method = method
        self.contributors = contributors
        self.residualRMS = residualRMS
        self.computedAt = computedAt
        self.spread = spread
    }
}

enum Trilateration {
    static let minRadius = 1.5
    private static let sigmaMultiple = 2.0
    private static let collinearThreshold = 0.25
    private static let maxCollinearInflation = 3.0
    private static let minimumForBias = 4
    private static let minimumForSolver = 3

    static func estimate(
        sosID: UInt32, observations: [RangeObservation], geometry: VenueGeometry, now: Date
    ) -> LocationEstimate? {
        guard !observations.isEmpty else { return nil }
        let contributors = observations.map(\.listener)
        func make(_ center: Point2D, _ radius: Double, _ method: EstimateMethod, bias: Double = 0) -> LocationEstimate {
            LocationEstimate(
                sosID: sosID, center: center, radius: max(minRadius, min(radius, max(minRadius, geometry.diagonal))),
                method: method, contributors: contributors,
                residualRMS: residualRMS(at: center, observations, bias: bias, geometry: geometry), computedAt: now
            )
        }
        switch observations.count {
        case 1:
            let only = observations[0]
            let range = measuredRange(only, geometry: geometry)
            return make(geometry.clamped(only.position), range, .singleRange)
        case 2:
            let (center, radius) = twoPoint(observations, geometry: geometry)
            return make(center, radius, .twoPoint)
        default:
            return solved(observations, geometry: geometry, make: make)
        }
    }

    // MARK: 1 and 2 listeners

    private static func measuredRange(_ observation: RangeObservation, geometry: VenueGeometry) -> Double {
        PathLossModel.distance(rssi: observation.rssi, profile: observation.profile, maxDistance: geometry.diagonal)
    }

    private static func rangeSigma(_ observation: RangeObservation, range: Double) -> Double {
        PathLossModel.sigma(distance: range, rssiSpread: observation.rssiSpread, n: observation.profile.n)
    }

    /// Splits the segment between the two listeners in proportion to their measured ranges.
    private static func twoPoint(_ observations: [RangeObservation], geometry: VenueGeometry) -> (Point2D, Double) {
        let (a, b) = (observations[0], observations[1])
        let (da, db) = (measuredRange(a, geometry: geometry), measuredRange(b, geometry: geometry))
        let fraction = da / (da + db)
        let center = Point2D(
            x: a.position.x + (b.position.x - a.position.x) * fraction,
            y: a.position.y + (b.position.y - a.position.y) * fraction
        )
        let radius = max(rangeSigma(a, range: da), rangeSigma(b, range: db))
        return (geometry.clamped(center), radius)
    }

    // MARK: 3 or more listeners

    private static func solved(
        _ observations: [RangeObservation], geometry: VenueGeometry,
        make: (Point2D, Double, EstimateMethod, Double) -> LocationEstimate
    ) -> LocationEstimate {
        let start = weightedCentroid(observations, geometry: geometry)
        let ratio = spreadRatio(observations.map(\.position))
        let collinear = ratio < collinearThreshold
        if observations.count >= minimumForBias, !collinear {
            let fit = TrilaterationSolver(observations: observations, domain: .rssiWithBias, geometry: geometry).solve(from: start)
            if abs(fit.state.bias) < TrilaterationSolver.maxBiasDB - 0.01 {
                let radius = radius(for: fit, observations: observations, ratio: ratio, geometry: geometry)
                return make(fit.state.position, radius, .leastSquaresWithBias, fit.state.bias)
            }
        }
        let domain: SolverDomain = observations.count >= minimumForBias ? .rssi : .distance
        let fit = TrilaterationSolver(observations: observations, domain: domain, geometry: geometry).solve(from: start)
        return make(fit.state.position, radius(for: fit, observations: observations, ratio: ratio, geometry: geometry), .leastSquares, 0)
    }

    private static func radius(
        for fit: SolverSolution, observations: [RangeObservation], ratio: Double, geometry: VenueGeometry
    ) -> Double {
        let covariance = Matrix3.inverse(Matrix3.addingToDiagonal(fit.information, 1e-6))
        let trace = covariance.map { $0[0] + $0[4] } ?? Double.infinity
        let rms = residualRMS(at: fit.state.position, observations, bias: fit.state.bias, geometry: geometry)
        let base = max(minRadius, sigmaMultiple * trace.squareRoot(), rms)
        let inflation = ratio < collinearThreshold ? min(maxCollinearInflation, collinearThreshold / max(ratio, 1e-3)) : 1
        return base * inflation
    }

    private static func weightedCentroid(_ observations: [RangeObservation], geometry: VenueGeometry) -> Point2D {
        let weighted = observations.map { observation -> (Point2D, Double) in
            let range = measuredRange(observation, geometry: geometry)
            return (observation.position, 1 / (range * range))
        }
        let total = weighted.reduce(0) { $0 + $1.1 }
        return Point2D(
            x: weighted.reduce(0) { $0 + $1.0.x * $1.1 } / total,
            y: weighted.reduce(0) { $0 + $1.0.y * $1.1 } / total
        )
    }

    /// sqrt(λmin / λmax) of the listeners' position covariance: 1 for a round spread, 0 for a straight line.
    private static func spreadRatio(_ points: [Point2D]) -> Double {
        let n = Double(points.count)
        let mx = points.reduce(0) { $0 + $1.x } / n
        let my = points.reduce(0) { $0 + $1.y } / n
        let sxx = points.reduce(0) { $0 + ($1.x - mx) * ($1.x - mx) } / n
        let syy = points.reduce(0) { $0 + ($1.y - my) * ($1.y - my) } / n
        let sxy = points.reduce(0) { $0 + ($1.x - mx) * ($1.y - my) } / n
        let halfTrace = (sxx + syy) / 2
        let gap = (halfTrace * halfTrace - (sxx * syy - sxy * sxy)).squareRoot()
        let largest = halfTrace + gap
        guard largest > 1e-9 else { return 0 }
        return (max(halfTrace - gap, 0) / largest).squareRoot()
    }

    private static func residualRMS(
        at center: Point2D, _ observations: [RangeObservation], bias: Double, geometry: VenueGeometry
    ) -> Double {
        let squares = observations.map { observation -> Double in
            let corrected = observation.rssi - bias
            let measured = PathLossModel.distance(rssi: corrected, profile: observation.profile, maxDistance: geometry.diagonal)
            let error = center.distance(to: observation.position) - measured
            return error * error
        }
        return (squares.reduce(0, +) / Double(squares.count)).squareRoot()
    }
}
