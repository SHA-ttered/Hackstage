import Foundation

/// What the Medic map needs for one SOS: the smoothed estimate (nil while still locating), the listeners
/// that currently hear it, and where the drone is (waypoint key, 0xFE in transit, nil without a drone).
struct LocationSnapshot: Equatable, Sendable {
    let sosID: UInt32
    let estimate: LocationEstimate?
    let observations: [RangeObservation]
    let droneWaypoint: UInt8?
}

/// Glides the shown estimate towards each new solve so the dot moves smoothly instead of jumping.
/// A new estimate moves the dot (and radius) by the larger of two fractions:
/// - time: `1 - exp(-dt / timeConstant)`, so fixes of the same quality glide;
/// - sharpness: `1 - (newRadius / oldRadius)²` when the new circle is tighter, so a much better fix
///   (one anchor → all listeners) snaps at once instead of waiting seconds behind the first rough guess.
struct LocationSmoother: Equatable, Sendable {
    static let timeConstant: TimeInterval = 2

    let current: LocationEstimate?

    init(current: LocationEstimate? = nil) {
        self.current = current
    }

    func updated(with next: LocationEstimate) -> LocationSmoother {
        guard let current, current.sosID == next.sosID else { return LocationSmoother(current: next) }
        let dt = next.computedAt.timeIntervalSince(current.computedAt)
        guard dt >= 0 else { return self }
        let timeAlpha = 1 - exp(-dt / Self.timeConstant)
        let ratio = next.radius / max(current.radius, .ulpOfOne)
        let sharpnessAlpha = max(0, 1 - ratio * ratio)
        let alpha = max(timeAlpha, sharpnessAlpha)
        func blend(_ from: Double, _ to: Double) -> Double { from + (to - from) * alpha }
        return LocationSmoother(current: LocationEstimate(
            sosID: next.sosID,
            center: Point2D(x: blend(current.center.x, next.center.x), y: blend(current.center.y, next.center.y)),
            radius: blend(current.radius, next.radius),
            method: next.method, contributors: next.contributors, residualRMS: next.residualRMS,
            computedAt: next.computedAt,
            spread: next.spread.map { target in
                let from = current.spread ?? Point2D(x: current.radius, y: current.radius)
                return Point2D(x: blend(from.x, target.x), y: blend(from.y, target.y))
            }
        ))
    }
}

/// How tight the uncertainty circle is (drives its colour).
enum LocationAccuracy: Equatable, Sendable {
    case good
    case fair
    case rough

    static let goodBelowMetres = 3.0
    static let fairBelowMetres = 6.0

    init(radius: Double) {
        if radius < Self.goodBelowMetres {
            self = .good
        } else if radius < Self.fairBelowMetres {
            self = .fair
        } else {
            self = .rough
        }
    }
}

/// Everything the map draws, in 0...1 map units (x across the room width, y down its height).
/// Radii are fractions of the room width, so a view of width W draws a radius of `fraction * W`.
struct LocationPresentation: Equatable, Sendable {
    static let staleAfterSeconds: TimeInterval = 10

    struct Marker: Equatable, Identifiable, Sendable {
        let id: String
        let kind: ListenerKind
        let label: String
        let point: Point2D
        let isHearing: Bool
        /// Drone waypoints only: the waypoint the drone is at now.
        let isCurrent: Bool
    }

    struct Ring: Equatable, Identifiable, Sendable {
        let id: String
        let kind: ListenerKind
        let center: Point2D
        let radiusFraction: Double
    }

    /// Room width / height.
    let aspectRatio: Double
    let dot: Point2D?
    /// Half-width of the uncertainty shape as a fraction of the room width.
    let radiusFraction: Double?
    /// Half-height of the uncertainty shape as a fraction of the room height (equal metres for a circle).
    let radiusFractionY: Double?
    let accuracy: LocationAccuracy?
    let headline: String
    let subtitle: String
    let isStale: Bool
    let droneText: String?
    let markers: [Marker]
    let rings: [Ring]

    init(snapshot: LocationSnapshot, venue: VenueConfig, now: Date) {
        let geometry = venue.geometry
        aspectRatio = geometry.width / geometry.height
        markers = Self.markers(venue: venue, snapshot: snapshot)
        // Range rings come from the path-loss model; a walked fingerprint does not use it, so they would mislead.
        let showsRings = snapshot.estimate?.method != .fingerprint
        rings = !showsRings ? [] : snapshot.observations.map { observation in
            let range = PathLossModel.distance(rssi: observation.rssi, profile: observation.profile, maxDistance: geometry.diagonal)
            return Ring(
                id: Self.ringID(observation.listener), kind: observation.listener.kind,
                center: geometry.normalised(observation.position), radiusFraction: range / geometry.width
            )
        }
        droneText = snapshot.droneWaypoint.map { waypoint in
            waypoint == ObservationRecord.waypointInTransit ? "Drone moving" : "Drone at waypoint \(waypoint)"
        }
        guard let estimate = snapshot.estimate else {
            dot = nil
            radiusFraction = nil
            radiusFractionY = nil
            accuracy = nil
            isStale = false
            headline = "Locating…"
            subtitle = "Waiting for anchors and stewards to hear the SOS"
            return
        }
        dot = geometry.normalised(estimate.center)
        let halfSize = estimate.spread ?? Point2D(x: estimate.radius, y: estimate.radius)
        radiusFraction = halfSize.x / geometry.width
        radiusFractionY = halfSize.y / geometry.height
        accuracy = LocationAccuracy(radius: estimate.radius)
        headline = Self.nextToName(estimate, venue: venue).map { "Right next to \($0)" }
            ?? "Within ~\(Int(estimate.radius.rounded())) m"
        let age = now.timeIntervalSince(estimate.computedAt)
        isStale = age > Self.staleAfterSeconds
        let count = estimate.contributors.count
        let parts = [
            Self.knowsAcross(estimate, geometry: geometry)
                ? venue.nearestZoneName(to: estimate.center).map { "Near \($0)" }
                : "Side to side only",
            "\(count) \(count == 1 ? "listener" : "listeners")",
            isStale ? "\(Int(age.rounded())) s ago" : nil,
        ]
        subtitle = parts.compactMap { $0 }.joined(separator: " · ")
    }

    /// The listener's spot name for a next-to fix ("Anchor 1", or the steward's zone, e.g. "Floor").
    private static func nextToName(_ estimate: LocationEstimate, venue: VenueConfig) -> String? {
        guard estimate.method == .nextTo, let listener = estimate.contributors.first else { return nil }
        let spots = listener.kind == .steward ? venue.stewardSpots : venue.anchors
        return spots.first { $0.id == listener.id }?.name ?? "\(listener.kind) \(listener.id)"
    }

    /// False when the estimate's front-to-back spread covers half the room or more (no y axis heard),
    /// so naming the nearest zone would be a guess.
    private static func knowsAcross(_ estimate: LocationEstimate, geometry: VenueGeometry) -> Bool {
        guard let spread = estimate.spread else { return true }
        return spread.y < geometry.height / 2
    }

    private static func markers(venue: VenueConfig, snapshot: LocationSnapshot) -> [Marker] {
        let hearing = Set(snapshot.observations.map(\.listener))
        let geometry = venue.geometry
        let fixed = (venue.anchors + venue.stewardSpots).map { spot in
            Marker(
                id: "\(spot.kind)-\(spot.id)", kind: spot.kind,
                label: spot.kind == .anchor ? "A\(spot.id)" : spot.name,
                point: geometry.normalised(spot.position),
                isHearing: hearing.contains { $0.kind == spot.kind && $0.id == spot.id },
                isCurrent: false
            )
        }
        let waypoints = venue.droneWaypoints.keys.sorted().compactMap { key -> Marker? in
            guard let point = venue.droneWaypoints[key] else { return nil }
            return Marker(
                id: "waypoint-\(key)", kind: .drone, label: "\(key)", point: geometry.normalised(point),
                isHearing: hearing.contains { $0.kind == .drone && $0.waypoint == key },
                isCurrent: snapshot.droneWaypoint == key
            )
        }
        return fixed + waypoints
    }

    private static func ringID(_ listener: ListenerRef) -> String {
        "\(listener.kind)-\(listener.id)-\(listener.waypoint)"
    }
}
