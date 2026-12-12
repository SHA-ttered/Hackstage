import Foundation

/// A point in the room, in metres from the origin corner.
struct Point2D: Equatable, Hashable, Sendable {
    let x: Double
    let y: Double

    func distance(to other: Point2D) -> Double {
        hypot(x - other.x, y - other.y)
    }
}

/// Room size in metres.
struct VenueGeometry: Equatable, Sendable {
    let width: Double
    let height: Double

    var diagonal: Double { hypot(width, height) }

    /// Metres to 0...1 floorplan coordinates (clamped), matching `Zone.x` / `Zone.y`.
    func normalised(_ point: Point2D) -> Point2D {
        let inside = clamped(point)
        return Point2D(x: inside.x / width, y: inside.y / height)
    }

    func clamped(_ point: Point2D) -> Point2D {
        Point2D(x: min(max(point.x, 0), width), y: min(max(point.y, 0), height))
    }
}

/// A fixed place where a listener sits.
struct ListenerSpot: Equatable, Sendable {
    let kind: ListenerKind
    let id: UInt8
    let name: String
    let position: Point2D
}

/// Where listeners are, how big the room is and how each receiver kind is calibrated.
struct VenueConfig: Equatable, Sendable {
    let geometry: VenueGeometry
    let anchors: [ListenerSpot]
    let stewardSpots: [ListenerSpot]
    let droneWaypoints: [UInt8: Point2D]
    let profiles: [ListenerKind: CalibrationProfile]

    /// Explicit profile for `kind`, else phone for stewards and esp32 for anchors and drones.
    func profile(for kind: ListenerKind) -> CalibrationProfile {
        if let profile = profiles[kind] { return profile }
        return kind == .steward ? .phone : .esp32
    }

    /// Resolves where a record's listener was.
    ///
    /// 1. A drone in transit (waypoint 0xFE) has no position.
    /// 2. Both coordinates present (not 0xFFFF) and `positionValid` set: decimetres / 10, clamped to the room.
    /// 3. Otherwise by kind: anchor by id, steward by id in `stewardSpots`, drone by waypoint.
    /// 4. Anything unknown is nil.
    func position(for record: ObservationRecord) -> Point2D? {
        if record.isInTransit { return nil }
        if record.flags.contains(.positionValid), let explicit = record.explicitPosition {
            return geometry.clamped(explicit)
        }
        switch record.listenerKind {
        case .anchor: return anchors.first { $0.id == record.listenerID }?.position
        case .steward: return stewardSpots.first { $0.id == record.listenerID }?.position
        case .drone: return droneWaypoints[record.waypoint]
        }
    }

    /// Name of the `VenueMap` zone closest to `point`, with zone positions scaled to this room.
    func nearestZoneName(to point: Point2D, zones: [Zone] = VenueMap.zones) -> String? {
        zones.min { lhs, rhs in
            scaledDistance(from: point, to: lhs) < scaledDistance(from: point, to: rhs)
        }?.name
    }

    private func scaledDistance(from point: Point2D, to zone: Zone) -> Double {
        point.distance(to: Point2D(x: zone.x * geometry.width, y: zone.y * geometry.height))
    }
}

extension VenueConfig {
    /// Placeholder apartment layout. These numbers are guesses: measure the real room and
    /// anchor positions on site and update the constants below before relying on accuracy.
    private enum DemoRoomLayout {
        static let widthMetres = 8.0
        static let heightMetres = 6.0
        static let wallInsetMetres = 0.5
    }

    static let demoRoom: VenueConfig = {
        let w = DemoRoomLayout.widthMetres
        let h = DemoRoomLayout.heightMetres
        let inset = DemoRoomLayout.wallInsetMetres
        let corners = [
            Point2D(x: inset, y: inset), Point2D(x: w - inset, y: inset),
            Point2D(x: w - inset, y: h - inset), Point2D(x: inset, y: h - inset),
        ]
        let anchors = corners.enumerated().map { index, point in
            ListenerSpot(kind: .anchor, id: UInt8(index + 1), name: "Anchor \(index + 1)", position: point)
        }
        let waypoints = [
            Point2D(x: w * 0.25, y: h * 0.25), Point2D(x: w * 0.75, y: h * 0.25),
            Point2D(x: w * 0.75, y: h * 0.75), Point2D(x: w * 0.25, y: h * 0.75),
        ]
        return VenueConfig(
            geometry: VenueGeometry(width: w, height: h),
            anchors: anchors,
            stewardSpots: [ListenerSpot(kind: .steward, id: 1, name: "Steward 1", position: Point2D(x: w / 2, y: h - inset))],
            droneWaypoints: Dictionary(uniqueKeysWithValues: waypoints.enumerated().map { (UInt8($0.offset + 1), $0.element) }),
            profiles: [:]
        )
    }()
}

extension VenueConfig {
    /// The layout the app uses.
    static let active = hall

    /// Half of the hackathon room: 38 x 17 steps (about 0.71 m a step) is roughly 27 m x 12 m; the demo uses half.
    /// Origin is the corner by anchor 1; x runs along the long wall. Measure on site and update these numbers:
    /// anchor ids must match the firmware `anchor`/`anchor2`/`anchor3` builds, waypoint keys `DRONE_WAYPOINT_COUNT`.
    private enum HackathonLayout {
        static let widthMetres = 13.5
        static let heightMetres = 12.0
        static let wallInsetMetres = 0.5
    }

    static let hackathonHalf: VenueConfig = {
        let w = HackathonLayout.widthMetres
        let h = HackathonLayout.heightMetres
        let inset = HackathonLayout.wallInsetMetres
        // A wide triangle: two corners of one wall and the middle of the opposite wall.
        let anchorPoints = [Point2D(x: inset, y: inset), Point2D(x: w - inset, y: inset), Point2D(x: w / 2, y: h - inset)]
        let anchors = anchorPoints.enumerated().map { index, point in
            ListenerSpot(kind: .anchor, id: UInt8(index + 1), name: "Anchor \(index + 1)", position: point)
        }
        // Steward posts stand at their zone's spot, so a steward's zone id is also its listener id.
        let stewards = VenueMap.zones.map { zone in
            ListenerSpot(kind: .steward, id: zone.id, name: zone.name, position: Point2D(x: zone.x * w, y: zone.y * h))
        }
        let waypoints = [
            Point2D(x: w * 0.25, y: h * 0.375), Point2D(x: w * 0.75, y: h * 0.375),
            Point2D(x: w * 0.75, y: h * 0.7), Point2D(x: w * 0.25, y: h * 0.7),
        ]
        return VenueConfig(
            geometry: VenueGeometry(width: w, height: h),
            anchors: anchors,
            stewardSpots: stewards,
            droneWaypoints: Dictionary(uniqueKeysWithValues: waypoints.enumerated().map { (UInt8($0.offset + 1), $0.element) }),
            profiles: [:]
        )
    }()
}

/// Half of the real hackathon hall (37 x 17 steps at ~0.71 m ≈ 26 m x 12 m), measured by pacing 2026-12-12.
/// Two ESP32 anchors 10 m apart along one long wall, steward posts across the room (id = zone id).
/// Origin: the corner behind A1. Positions are paced, not taped: re-measure if the setup moves.
enum HallLayout {
    static let widthMetres = 13.0
    static let heightMetres = 12.0
    static let anchorWallY = 1.0
    static let anchorSpacingMetres = 10.0
    static let firstAnchorX = 1.5

    /// The point 1 m from `from` towards `towards` (where the calibration walk's end stops were taken).
    static func oneMetreIn(from: Point2D, towards: Point2D) -> Point2D {
        let length = from.distance(to: towards)
        guard length > 0 else { return from }
        return Point2D(x: from.x + (towards.x - from.x) / length, y: from.y + (towards.y - from.y) / length)
    }
}

extension VenueConfig {
    static let hall: VenueConfig = {
        let w = HallLayout.widthMetres
        let h = HallLayout.heightMetres
        let anchors = [
            Point2D(x: HallLayout.firstAnchorX, y: HallLayout.anchorWallY),
            Point2D(x: HallLayout.firstAnchorX + HallLayout.anchorSpacingMetres, y: HallLayout.anchorWallY),
        ].enumerated().map { index, point in
            ListenerSpot(kind: .anchor, id: UInt8(index + 1), name: "Anchor \(index + 1)", position: point)
        }
        // Floor (zone 3) faces the anchors' midpoint from the far wall: the steward post for the y axis.
        let posts: [UInt8: Point2D] = [
            1: Point2D(x: w * 0.25, y: h / 2), 2: Point2D(x: w * 0.75, y: h / 2), 3: Point2D(x: w / 2, y: h - 1),
            4: Point2D(x: 1, y: h - 1), 5: Point2D(x: w - 1, y: h - 1),
        ]
        let stewards = VenueMap.zones.compactMap { zone in
            posts[zone.id].map { ListenerSpot(kind: .steward, id: zone.id, name: zone.name, position: $0) }
        }
        return VenueConfig(
            geometry: VenueGeometry(width: w, height: h), anchors: anchors, stewardSpots: stewards,
            droneWaypoints: [:], profiles: [:]
        )
    }()
}
