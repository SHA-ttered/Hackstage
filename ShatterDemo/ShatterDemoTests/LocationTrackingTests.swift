import Foundation
import Testing
@testable import ShatterDemo

private let t0 = Date(timeIntervalSince1970: 2_000)

private func estimate(
    sosID: UInt32 = 7, x: Double, y: Double, radius: Double, at time: Date = t0,
    contributors: [ListenerRef] = [ListenerRef(kind: .anchor, id: 1)]
) -> LocationEstimate {
    LocationEstimate(
        sosID: sosID, center: Point2D(x: x, y: y), radius: radius, method: .leastSquares,
        contributors: contributors, residualRMS: 0.5, computedAt: time
    )
}

// MARK: - Venue

@Suite("VenueConfig.hackathonHalf")
struct HackathonVenueTests {
    private let venue = VenueConfig.hackathonHalf

    @Test("half of the hackathon room: about 13.5 m by 12 m")
    func size() {
        #expect(venue.geometry.width == 13.5)
        #expect(venue.geometry.height == 12)
    }

    @Test("three ESP32 anchors with ids 1...3, matching the firmware anchor builds")
    func anchors() {
        #expect(venue.anchors.map(\.id) == [1, 2, 3])
        #expect(venue.anchors.allSatisfy { $0.kind == .anchor })
    }

    @Test("one steward post per VenueMap zone, id = zone id, at the zone's spot in the room")
    func stewardPosts() {
        #expect(venue.stewardSpots.map(\.id) == VenueMap.zones.map(\.id))
        for (spot, zone) in zip(venue.stewardSpots, VenueMap.zones) {
            #expect(spot.name == zone.name)
            #expect(abs(spot.position.x - zone.x * 13.5) < 1e-9)
            #expect(abs(spot.position.y - zone.y * 12) < 1e-9)
        }
    }

    @Test("four drone waypoints, keys 1...4, matching DRONE_WAYPOINT_COUNT")
    func waypoints() {
        #expect(venue.droneWaypoints.keys.sorted() == [1, 2, 3, 4])
    }

    @Test("every listener sits inside the room")
    func inside() {
        for spot in venue.anchors + venue.stewardSpots {
            #expect(venue.geometry.clamped(spot.position) == spot.position)
        }
        for point in venue.droneWaypoints.values {
            #expect(venue.geometry.clamped(point) == point)
        }
    }

}

// MARK: - Smoother

@Suite("LocationSmoother")
struct LocationSmootherTests {
    @Test("the first estimate is taken as is")
    func first() {
        let next = estimate(x: 4, y: 3, radius: 5)
        #expect(LocationSmoother().updated(with: next).current == next)
    }

    @Test("an estimate as sharp as the current one moves only part of the way (exponential, time constant 2 s)")
    func glides() {
        let start = LocationSmoother().updated(with: estimate(x: 0, y: 0, radius: 3))
        let next = start.updated(with: estimate(x: 10, y: 0, radius: 3, at: t0.addingTimeInterval(1)))
        let alpha = 1 - exp(-1 / LocationSmoother.timeConstant)
        let current = try! #require(next.current)
        #expect(abs(current.center.x - 10 * alpha) < 1e-9)
        #expect(abs(current.radius - 3) < 1e-9)
        #expect(current.computedAt == t0.addingTimeInterval(1))
    }

    @Test("a much sharper estimate snaps most of the way at once, even at the same instant")
    func sharperSnaps() {
        let start = LocationSmoother().updated(with: estimate(x: 0, y: 0, radius: 12))
        let current = try! #require(start.updated(with: estimate(x: 10, y: 0, radius: 3)).current)
        let alpha = 1 - (3.0 * 3) / (12 * 12)
        #expect(abs(current.center.x - 10 * alpha) < 1e-9)
        #expect(abs(current.radius - (12 + (3 - 12) * alpha)) < 1e-9)
    }

    @Test("a vaguer estimate at the same instant does not move the dot")
    func vaguerWaits() {
        let start = LocationSmoother().updated(with: estimate(x: 0, y: 0, radius: 3))
        let current = try! #require(start.updated(with: estimate(x: 10, y: 0, radius: 9)).current)
        #expect(current.center == Point2D(x: 0, y: 0))
        #expect(current.radius == 3)
    }

    @Test("method, contributors and residual come from the newest estimate")
    func metadata() {
        let newer = LocationEstimate(
            sosID: 7, center: Point2D(x: 1, y: 1), radius: 2, method: .leastSquaresWithBias,
            contributors: [ListenerRef(kind: .drone, id: 1, waypoint: 2)], residualRMS: 0.9,
            computedAt: t0.addingTimeInterval(0.5)
        )
        let current = try! #require(LocationSmoother().updated(with: estimate(x: 0, y: 0, radius: 3)).updated(with: newer).current)
        #expect(current.method == .leastSquaresWithBias)
        #expect(current.contributors == newer.contributors)
        #expect(current.residualRMS == 0.9)
    }

    @Test("a different SOS restarts the smoothing")
    func otherSOS() {
        let other = estimate(sosID: 9, x: 8, y: 8, radius: 2, at: t0.addingTimeInterval(1))
        #expect(LocationSmoother().updated(with: estimate(x: 0, y: 0, radius: 3)).updated(with: other).current == other)
    }

    @Test("an estimate older than the current one does not move it backwards in time")
    func outOfOrder() {
        let start = LocationSmoother().updated(with: estimate(x: 0, y: 0, radius: 3, at: t0.addingTimeInterval(5)))
        #expect(start.updated(with: estimate(x: 9, y: 9, radius: 3, at: t0)) == start)
    }
}

// MARK: - Presentation

@Suite("LocationPresentation")
struct LocationPresentationTests {
    private let venue = VenueConfig(
        geometry: VenueGeometry(width: 10, height: 5),
        anchors: [ListenerSpot(kind: .anchor, id: 1, name: "Anchor 1", position: Point2D(x: 0, y: 0))],
        stewardSpots: [ListenerSpot(kind: .steward, id: 3, name: "Floor", position: Point2D(x: 5, y: 2.5))],
        droneWaypoints: [1: Point2D(x: 2, y: 4), 2: Point2D(x: 8, y: 4)],
        profiles: [:]
    )

    private func observation(_ kind: ListenerKind, _ id: UInt8, at point: Point2D, rssi: Double, waypoint: UInt8 = 0xFF) -> RangeObservation {
        RangeObservation(
            position: point, rssi: rssi, rssiSpread: 3, profile: venue.profile(for: kind),
            listener: ListenerRef(kind: kind, id: id, waypoint: waypoint)
        )
    }

    @Test("dot and circle are in 0...1 map units; the circle is a fraction of the room width")
    func dot() {
        let p = LocationPresentation(snapshot: LocationSnapshot(
            sosID: 7, estimate: estimate(x: 5, y: 1.25, radius: 2.5), observations: [], droneWaypoint: nil
        ), venue: venue, now: t0)
        #expect(p.dot == Point2D(x: 0.5, y: 0.25))
        #expect(p.radiusFraction == 0.25)
        #expect(p.aspectRatio == 2)
    }

    @Test("a fingerprint estimate draws an ellipse: half-width over the room width, half-height over its height")
    func ellipse() {
        let wide = LocationEstimate(
            sosID: 7, center: Point2D(x: 5, y: 2.5), radius: 2.5, method: .fingerprint,
            contributors: [], residualRMS: 0, computedAt: t0, spread: Point2D(x: 1, y: 2.5)
        )
        let p = LocationPresentation(snapshot: LocationSnapshot(sosID: 7, estimate: wide, observations: [], droneWaypoint: nil), venue: venue, now: t0)
        #expect(p.radiusFraction == 0.1)
        #expect(p.radiusFractionY == 0.5)
    }

    @Test("fingerprint estimates hide the path-loss range rings (they would contradict the walked calibration)")
    func fingerprintHidesRings() {
        let fix = LocationEstimate(
            sosID: 7, center: Point2D(x: 5, y: 2.5), radius: 2.5, method: .fingerprint,
            contributors: [ListenerRef(kind: .anchor, id: 1)], residualRMS: 0, computedAt: t0, spread: Point2D(x: 1, y: 1)
        )
        let snapshot = LocationSnapshot(
            sosID: 7, estimate: fix,
            observations: [observation(.anchor, 1, at: Point2D(x: 0, y: 0), rssi: -70)], droneWaypoint: nil
        )
        #expect(LocationPresentation(snapshot: snapshot, venue: venue, now: t0).rings.isEmpty)
    }

    @Test("when only the side-to-side position is known, the subtitle says so instead of guessing a zone")
    func sideToSideOnly() {
        let fix = LocationEstimate(
            sosID: 7, center: Point2D(x: 5, y: 2.5), radius: 2.5, method: .fingerprint,
            contributors: [ListenerRef(kind: .anchor, id: 1), ListenerRef(kind: .anchor, id: 2)], residualRMS: 0,
            computedAt: t0, spread: Point2D(x: 1, y: 2.5)
        )
        let p = LocationPresentation(snapshot: LocationSnapshot(sosID: 7, estimate: fix, observations: [], droneWaypoint: nil), venue: venue, now: t0)
        #expect(p.subtitle == "Side to side only · 2 listeners")
    }

    @Test("a circular estimate has the same radius in metres both ways")
    func circleBothWays() {
        let p = LocationPresentation(snapshot: LocationSnapshot(
            sosID: 7, estimate: estimate(x: 5, y: 2.5, radius: 2.5), observations: [], droneWaypoint: nil
        ), venue: venue, now: t0)
        #expect(p.radiusFraction == 0.25)
        #expect(p.radiusFractionY == 0.5)
    }

    @Test("headline rounds the radius: 'Within ~3 m'; subtitle names the nearest zone and listener count")
    func text() {
        let snapshot = LocationSnapshot(
            sosID: 7,
            estimate: estimate(x: 6.5, y: 1.25, radius: 2.6, contributors: [
                ListenerRef(kind: .anchor, id: 1), ListenerRef(kind: .steward, id: 3),
            ]),
            observations: [], droneWaypoint: nil
        )
        let p = LocationPresentation(snapshot: snapshot, venue: venue, now: t0)
        #expect(p.headline == "Within ~3 m")
        #expect(p.subtitle == "Near Pit B · 2 listeners")
    }

    @Test("one listener says 'listener', singular")
    func singular() {
        let p = LocationPresentation(snapshot: LocationSnapshot(
            sosID: 7, estimate: estimate(x: 5, y: 1.25, radius: 2), observations: [], droneWaypoint: nil
        ), venue: venue, now: t0)
        #expect(p.subtitle.hasSuffix("1 listener"))
    }

    @Test("accuracy: under 3 m good, under 6 m fair, otherwise rough")
    func accuracy() {
        #expect(LocationAccuracy(radius: 2.9) == .good)
        #expect(LocationAccuracy(radius: 3) == .fair)
        #expect(LocationAccuracy(radius: 5.9) == .fair)
        #expect(LocationAccuracy(radius: 6) == .rough)
    }

    @Test("no estimate yet: no dot, a waiting headline")
    func waiting() {
        let p = LocationPresentation(snapshot: LocationSnapshot(sosID: 7, estimate: nil, observations: [], droneWaypoint: nil), venue: venue, now: t0)
        #expect(p.dot == nil)
        #expect(p.radiusFraction == nil)
        #expect(p.headline == "Locating…")
        #expect(p.subtitle == "Waiting for anchors and stewards to hear the SOS")
    }

    @Test("an estimate older than 10 s is stale and says how old it is")
    func stale() {
        let snapshot = LocationSnapshot(sosID: 7, estimate: estimate(x: 5, y: 2, radius: 2), observations: [], droneWaypoint: nil)
        #expect(!LocationPresentation(snapshot: snapshot, venue: venue, now: t0.addingTimeInterval(10)).isStale)
        let old = LocationPresentation(snapshot: snapshot, venue: venue, now: t0.addingTimeInterval(14))
        #expect(old.isStale)
        #expect(old.subtitle.hasSuffix("· 14 s ago"))
    }

    @Test("a marker per anchor, steward post and waypoint; listeners that hear the SOS are marked")
    func markers() {
        let snapshot = LocationSnapshot(
            sosID: 7, estimate: estimate(x: 5, y: 2, radius: 2),
            observations: [observation(.anchor, 1, at: Point2D(x: 0, y: 0), rssi: -70)], droneWaypoint: 2
        )
        let p = LocationPresentation(snapshot: snapshot, venue: venue, now: t0)
        #expect(p.markers.map(\.label) == ["A1", "Floor", "1", "2"])
        #expect(p.markers.map(\.isHearing) == [true, false, false, false])
        #expect(p.markers.first { $0.kind == .drone && $0.label == "2" }?.isCurrent == true)
        #expect(p.markers.first { $0.kind == .drone && $0.label == "1" }?.isCurrent == false)
        #expect(p.markers[1].point == Point2D(x: 0.5, y: 0.5))
    }

    @Test("a range ring per hearing listener: radius from the path-loss model, as a fraction of the width")
    func rings() {
        let anchorObs = observation(.anchor, 1, at: Point2D(x: 0, y: 0), rssi: -70)
        let droneObs = observation(.drone, 1, at: Point2D(x: 8, y: 4), rssi: -75, waypoint: 2)
        let snapshot = LocationSnapshot(sosID: 7, estimate: nil, observations: [anchorObs, droneObs], droneWaypoint: 2)
        let p = LocationPresentation(snapshot: snapshot, venue: venue, now: t0)
        #expect(p.rings.count == 2)
        let expected = PathLossModel.distance(rssi: -70, profile: .esp32, maxDistance: venue.geometry.diagonal) / 10
        #expect(abs(p.rings[0].radiusFraction - expected) < 1e-9)
        #expect(p.rings[0].center == Point2D(x: 0, y: 0))
        #expect(p.rings[1].kind == .drone)
        #expect(p.rings[0].id != p.rings[1].id)
    }

    @Test("the drone chip shows the current waypoint, 'moving' in transit, nothing without a drone")
    func droneText() {
        func text(_ waypoint: UInt8?) -> String? {
            LocationPresentation(snapshot: LocationSnapshot(sosID: 7, estimate: nil, observations: [], droneWaypoint: waypoint), venue: venue, now: t0).droneText
        }
        #expect(text(2) == "Drone at waypoint 2")
        #expect(text(ObservationRecord.waypointInTransit) == "Drone moving")
        #expect(text(nil) == nil)
    }
}

// MARK: - Replay

@Suite("DemoReplay")
struct DemoReplayTests {
    private let venue = VenueConfig.hackathonHalf
    private let victim = Point2D(x: 9.6, y: 7.8)

    @Test("every anchor and steward post reports each tick, as an unbound, well-sampled record")
    func fixedListeners() {
        let records = DemoReplay(venue: venue, victim: victim).records(at: 0)
        let fixed = records.filter { $0.listenerKind != .drone }
        #expect(fixed.count == venue.anchors.count + venue.stewardSpots.count)
        #expect(fixed.allSatisfy { $0.sosID == 0 && $0.sampleCount >= ObservationStore.minimumSampleCount })
    }

    @Test("rssi follows the path-loss model for the listener's distance to the victim (within the noise)")
    func rssi() {
        let replay = DemoReplay(venue: venue, victim: victim, noiseDB: 0)
        let anchor = venue.anchors[0]
        let record = try! #require(replay.records(at: 0).first { $0.listenerKind == .anchor && $0.listenerID == anchor.id })
        let expected = PathLossModel.predictedRSSI(distance: anchor.position.distance(to: victim), profile: .esp32, bias: 0)
        #expect(abs(Double(record.rssi) - expected) <= 0.5)
    }

    @Test("the drone dwells at each waypoint, then is in transit, then the next one")
    func droneLoop() {
        let replay = DemoReplay(venue: venue, victim: victim)
        func waypoint(_ t: TimeInterval) -> UInt8? {
            replay.records(at: t).first { $0.listenerKind == .drone }?.waypoint
        }
        #expect(waypoint(0) == 1)
        #expect(waypoint(DemoReplay.dwellSeconds + 0.1) == ObservationRecord.waypointInTransit)
        #expect(waypoint(DemoReplay.dwellSeconds + DemoReplay.transitSeconds + 0.1) == 2)
        let lap = 4 * (DemoReplay.dwellSeconds + DemoReplay.transitSeconds)
        #expect(waypoint(lap + 0.1) == 1)
    }

    @Test("solving the replayed records lands near the victim")
    func solvable() {
        let replay = DemoReplay(venue: venue, victim: victim)
        let store = replay.records(at: 0).reduce(ObservationStore()) { $0.adding($1, receivedAt: t0) }
        let observations = store.observations(for: 7, activeSOSIDs: [7], venue: venue, now: t0)
        let fix = try! #require(Trilateration.estimate(sosID: 7, observations: observations, geometry: venue.geometry, now: t0))
        #expect(fix.center.distance(to: victim) < 3)
    }
}
