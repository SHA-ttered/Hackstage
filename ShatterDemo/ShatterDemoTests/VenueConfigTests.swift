import Foundation
import Testing
@testable import ShatterDemo

@Suite("VenueConfig")
struct VenueConfigTests {
    private let geometry = VenueGeometry(width: 10, height: 5)

    private func record(
        kind: ListenerKind = .anchor, id: UInt8 = 1, x: UInt16 = ObservationRecord.positionUnknown,
        y: UInt16 = ObservationRecord.positionUnknown, waypoint: UInt8 = ObservationRecord.waypointNotApplicable,
        flags: ObservationFlags = []
    ) -> ObservationRecord {
        ObservationRecord(
            sosID: 1, listenerKind: kind, listenerID: id, rssi: -70, rssiSpread: 3, sampleCount: 10,
            ageDeciseconds: 0, xDecimetres: x, yDecimetres: y, waypoint: waypoint, flags: flags
        )
    }

    private var venue: VenueConfig {
        VenueConfig(
            geometry: geometry,
            anchors: [ListenerSpot(kind: .anchor, id: 1, name: "A1", position: Point2D(x: 1, y: 1))],
            stewardSpots: [ListenerSpot(kind: .steward, id: 4, name: "S4", position: Point2D(x: 9, y: 4))],
            droneWaypoints: [2: Point2D(x: 5, y: 2.5)],
            profiles: [:]
        )
    }

    // MARK: geometry

    @Test("normalised maps metres into 0...1 and clamps outside points")
    func normalised() {
        #expect(geometry.normalised(Point2D(x: 5, y: 2.5)) == Point2D(x: 0.5, y: 0.5))
        #expect(geometry.normalised(Point2D(x: -3, y: 99)) == Point2D(x: 0, y: 1))
    }

    @Test("clamped keeps points inside the room")
    func clamped() {
        #expect(geometry.clamped(Point2D(x: -1, y: 7)) == Point2D(x: 0, y: 5))
        #expect(geometry.clamped(Point2D(x: 4, y: 2)) == Point2D(x: 4, y: 2))
    }

    @Test("diagonal is the room's longest straight line")
    func diagonal() {
        #expect(abs(VenueGeometry(width: 3, height: 4).diagonal - 5) < 1e-12)
    }

    @Test("distance between points is Euclidean")
    func pointDistance() {
        #expect(abs(Point2D(x: 0, y: 0).distance(to: Point2D(x: 3, y: 4)) - 5) < 1e-12)
    }

    // MARK: position(for:)

    @Test("explicit position with positionValid is decimetres / 10")
    func explicitPosition() {
        let r = record(kind: .steward, id: 9, x: 35, y: 20, flags: .positionValid)
        #expect(venue.position(for: r) == Point2D(x: 3.5, y: 2.0))
    }

    @Test("explicit position is clamped into the room")
    func explicitPositionClamped() {
        let r = record(kind: .steward, id: 9, x: 500, y: 20, flags: .positionValid)
        #expect(venue.position(for: r) == Point2D(x: 10, y: 2.0))
    }

    @Test("anchors without explicit position are looked up by id")
    func anchorLookup() {
        #expect(venue.position(for: record(kind: .anchor, id: 1)) == Point2D(x: 1, y: 1))
        #expect(venue.position(for: record(kind: .anchor, id: 77)) == nil)
    }

    @Test("stewards without explicit position fall back to the steward spot table")
    func stewardLookup() {
        #expect(venue.position(for: record(kind: .steward, id: 4)) == Point2D(x: 9, y: 4))
        #expect(venue.position(for: record(kind: .steward, id: 5)) == nil)
    }

    @Test("drones resolve through the waypoint table")
    func droneWaypointLookup() {
        #expect(venue.position(for: record(kind: .drone, id: 1, waypoint: 2)) == Point2D(x: 5, y: 2.5))
        #expect(venue.position(for: record(kind: .drone, id: 1, waypoint: 9)) == nil)
        #expect(venue.position(for: record(kind: .drone, id: 1)) == nil)
    }

    @Test("a drone in transit has no position even when coordinates are present")
    func inTransitIsNil() {
        let r = record(kind: .drone, id: 1, x: 10, y: 10, waypoint: ObservationRecord.waypointInTransit, flags: .positionValid)
        #expect(venue.position(for: r) == nil)
    }

    @Test("coordinates without the positionValid flag are ignored")
    func coordinatesNeedFlag() {
        #expect(venue.position(for: record(kind: .anchor, id: 1, x: 35, y: 20)) == Point2D(x: 1, y: 1))
    }

    @Test("a half-unknown coordinate pair falls back to lookup")
    func halfUnknown() {
        let r = record(kind: .anchor, id: 1, x: 35, y: ObservationRecord.positionUnknown, flags: .positionValid)
        #expect(venue.position(for: r) == Point2D(x: 1, y: 1))
    }

    // MARK: profiles

    @Test("profiles default to phone for stewards and esp32 for anchors and drones")
    func defaultProfilesPerKind() {
        #expect(venue.profile(for: .steward) == .phone)
        #expect(venue.profile(for: .anchor) == .esp32)
        #expect(venue.profile(for: .drone) == .esp32)
    }

    @Test("explicit profiles override the defaults")
    func profileOverride() {
        let custom = CalibrationProfile(p0: -70, n: 3)
        let configured = VenueConfig(
            geometry: geometry, anchors: [], stewardSpots: [], droneWaypoints: [:], profiles: [.anchor: custom]
        )
        #expect(configured.profile(for: .anchor) == custom)
        #expect(configured.profile(for: .steward) == .phone)
    }

    // MARK: zones

    @Test("nearestZoneName scales VenueMap.zones to the room")
    func nearestZone() {
        // Pit A is (0.30, 0.25) -> (3, 1.25) in a 10 x 5 room.
        #expect(venue.nearestZoneName(to: Point2D(x: 3, y: 1.25)) == "Pit A")
        // Exit is (0.80, 0.85) -> (8, 4.25).
        #expect(venue.nearestZoneName(to: Point2D(x: 9.5, y: 5)) == "Exit")
        // Bar is (0.20, 0.85) -> (2, 4.25).
        #expect(venue.nearestZoneName(to: Point2D(x: 0, y: 5)) == "Bar")
    }

    @Test("nearestZoneName returns nil when there are no zones")
    func noZones() {
        #expect(venue.nearestZoneName(to: Point2D(x: 1, y: 1), zones: []) == nil)
    }

    // MARK: demo room

    @Test("demoRoom has a positive size and every listener inside it")
    func demoRoomSanity() {
        let room = VenueConfig.demoRoom
        #expect(room.geometry.width > 0 && room.geometry.height > 0)
        #expect(room.anchors.count >= 4)
        for spot in room.anchors + room.stewardSpots {
            #expect(room.geometry.clamped(spot.position) == spot.position)
        }
        for point in room.droneWaypoints.values {
            #expect(room.geometry.clamped(point) == point)
        }
        #expect(Set(room.anchors.map(\.id)).count == room.anchors.count)
    }
}
