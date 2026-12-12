import Foundation

/// Which residual the Gauss-Newton solver minimises.
enum SolverDomain: Equatable, Sendable {
    /// Metres: `|x - p_i| - d_i` (used with three listeners).
    case distance
    /// dB, solving a shared RSSI offset together with the position.
    case rssiWithBias
    /// dB, position only.
    case rssi
}

/// 3x3 row-major matrix helpers (position x, position y, shared RSSI bias).
enum Matrix3 {
    static let size = 3

    static func inverse(_ m: [Double]) -> [Double]? {
        let c00 = m[4] * m[8] - m[5] * m[7]
        let c01 = m[5] * m[6] - m[3] * m[8]
        let c02 = m[3] * m[7] - m[4] * m[6]
        let det = m[0] * c00 + m[1] * c01 + m[2] * c02
        guard abs(det) > 1e-12 else { return nil }
        let inv = [
            c00, m[2] * m[7] - m[1] * m[8], m[1] * m[5] - m[2] * m[4],
            c01, m[0] * m[8] - m[2] * m[6], m[2] * m[3] - m[0] * m[5],
            c02, m[1] * m[6] - m[0] * m[7], m[0] * m[4] - m[1] * m[3],
        ]
        return inv.map { $0 / det }
    }

    static func multiply(_ m: [Double], _ v: [Double]) -> [Double] {
        (0..<size).map { row in (0..<size).reduce(0) { $0 + m[row * size + $1] * v[$1] } }
    }

    static func addingToDiagonal(_ m: [Double], _ value: Double) -> [Double] {
        m.enumerated().map { $0.offset % (size + 1) == 0 ? $0.element + value : $0.element }
    }
}

struct SolverState: Equatable, Sendable {
    let position: Point2D
    let bias: Double
}

struct SolverSolution: Equatable, Sendable {
    let state: SolverState
    /// Undamped normal matrix `JᵀJ` (3x3, row-major) at the solution; its inverse is the covariance in metres².
    let information: [Double]
}

/// Damped Gauss-Newton with step halving. Pure: every iteration produces a new state.
struct TrilaterationSolver {
    static let maxIterations = 15
    static let maxBiasDB = 15.0
    private static let biasPriorSigmaDB = 10.0
    private static let damping = 1e-6
    private static let maxStepMetres = 3.0
    private static let convergedStepMetres = 1e-6
    private static let maxHalvings = 6

    let observations: [RangeObservation]
    let domain: SolverDomain
    let geometry: VenueGeometry

    private struct Row {
        let residual: Double
        let jacobian: [Double]
    }

    func solve(from start: Point2D) -> SolverSolution {
        var state = SolverState(position: geometry.clamped(start), bias: 0)
        var cost = self.cost(state)
        for _ in 0..<Self.maxIterations {
            guard let next = advance(state, cost: cost) else { break }
            let moved = state.position.distance(to: next.state.position)
            state = next.state
            cost = next.cost
            if moved < Self.convergedStepMetres { break }
        }
        return SolverSolution(state: state, information: normal(state).matrix)
    }

    // MARK: iteration

    private func advance(_ state: SolverState, cost: Double) -> (state: SolverState, cost: Double)? {
        let system = normal(state)
        let damped = Matrix3.addingToDiagonal(system.matrix, Self.damping)
        guard let inverse = Matrix3.inverse(damped) else { return nil }
        let step = Matrix3.multiply(inverse, system.gradient.map { -$0 })
        var scale = min(1, Self.maxStepMetres / max(hypot(step[0], step[1]), 1e-12))
        for _ in 0..<Self.maxHalvings {
            let candidate = moved(state, by: step, scale: scale)
            let candidateCost = self.cost(candidate)
            if candidateCost <= cost { return (candidate, candidateCost) }
            scale /= 2
        }
        return nil
    }

    private func moved(_ state: SolverState, by step: [Double], scale: Double) -> SolverState {
        let position = geometry.clamped(Point2D(x: state.position.x + step[0] * scale, y: state.position.y + step[1] * scale))
        let bias = domain == .rssiWithBias
            ? min(max(state.bias + step[2] * scale, -Self.maxBiasDB), Self.maxBiasDB)
            : 0
        return SolverState(position: position, bias: bias)
    }

    // MARK: residuals

    private func cost(_ state: SolverState) -> Double {
        rows(at: state).reduce(0) { $0 + $1.residual * $1.residual }
    }

    private func normal(_ state: SolverState) -> (matrix: [Double], gradient: [Double]) {
        var matrix = [Double](repeating: 0, count: Matrix3.size * Matrix3.size)
        var gradient = [Double](repeating: 0, count: Matrix3.size)
        for row in rows(at: state) {
            for i in 0..<Matrix3.size {
                gradient[i] += row.jacobian[i] * row.residual
                for j in 0..<Matrix3.size { matrix[i * Matrix3.size + j] += row.jacobian[i] * row.jacobian[j] }
            }
        }
        return (matrix, gradient)
    }

    private func rows(at state: SolverState) -> [Row] {
        var result = observations.map { row(for: $0, at: state) }
        if domain == .rssiWithBias {
            let sigma = Self.biasPriorSigmaDB
            result.append(Row(residual: state.bias / sigma, jacobian: [0, 0, 1 / sigma]))
        }
        return result
    }

    private func row(for observation: RangeObservation, at state: SolverState) -> Row {
        let dx = state.position.x - observation.position.x
        let dy = state.position.y - observation.position.y
        let range = max(hypot(dx, dy), 1e-6)
        let profile = observation.profile
        if domain == .distance {
            let measured = PathLossModel.distance(rssi: observation.rssi, profile: profile, maxDistance: geometry.diagonal)
            let sigma = PathLossModel.sigma(distance: measured, rssiSpread: observation.rssiSpread, n: profile.n)
            return Row(residual: (range - measured) / sigma, jacobian: [dx / range / sigma, dy / range / sigma, 0])
        }
        let sigma = max(PathLossModel.rssiSigmaFloor, observation.rssiSpread)
        let predicted = PathLossModel.predictedRSSI(distance: range, profile: profile, bias: state.bias)
        let slope = range > PathLossModel.minDistance ? -10 * profile.n / log(10) / (range * range) : 0
        let biasTerm = domain == .rssiWithBias ? 1.0 : 0
        return Row(
            residual: (predicted - observation.rssi) / sigma,
            jacobian: [slope * dx / sigma, slope * dy / sigma, biasTerm / sigma]
        )
    }
}
