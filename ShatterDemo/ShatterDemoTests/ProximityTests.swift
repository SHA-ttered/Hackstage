import Foundation
import Testing
@testable import ShatterDemo

private let t0 = Date(timeIntervalSince1970: 11_000)
private let venue = VenueConfig.hall

private func heard(_ kind: ListenerKind, _ id: UInt8, rssi: Double, at position: Point2D) -> RangeObservation {
    RangeObservation(
        position: position, rssi: rssi, rssiSpread: 2, profile: venue.profile(for: kind),
        listener: ListenerRef(kind: kind, id: id)
    )
}

@Suite("ProximityLocator")
struct ProximityLocatorTests {
    private let a1 = venue.anchors[0].position
    private let a2 = venue.anchors[1].position
    private let floor = venue.stewardSpots.first { $0.id == 3 }!.position

    @Test("a listener hearing the SOS at -55 dBm or stronger puts it right next to that listener")
    func nextToAnchor() {
        let fix = try! #require(ProximityLocator.estimate(
            sosID: 7, observations: [heard(.anchor, 1, rssi: -48, at: a1), heard(.anchor, 2, rssi: -75, at: a2)],
            geometry: venue.geometry, now: t0
        ))
        #expect(fix.method == .nextTo)
        #expect(fix.contributors == [ListenerRef(kind: .anchor, id: 1)])
        #expect(fix.radius == ProximityLocator.radiusMetres)
        #expect(abs(fix.center.distance(to: a1) - ProximityLocator.offsetMetres) < 1e-9)
    }

    @Test("the dot is nudged from the listener towards the middle of the room")
    func nudgedInwards() {
        let fix = try! #require(ProximityLocator.estimate(
            sosID: 7, observations: [heard(.steward, 3, rssi: -50, at: floor)], geometry: venue.geometry, now: t0
        ))
        #expect(fix.center.y < floor.y)
    }

    @Test("with two strong listeners the strongest wins")
    func strongest() {
        let fix = ProximityLocator.estimate(
            sosID: 7, observations: [heard(.anchor, 1, rssi: -54, at: a1), heard(.anchor, 2, rssi: -45, at: a2)],
            geometry: venue.geometry, now: t0
        )
        #expect(fix?.contributors == [ListenerRef(kind: .anchor, id: 2)])
    }

    @Test("nobody above -55 dBm: no proximity fix")
    func noneClose() {
        #expect(ProximityLocator.estimate(
            sosID: 7, observations: [heard(.anchor, 1, rssi: -56, at: a1)], geometry: venue.geometry, now: t0
        ) == nil)
    }

    @Test("the drone is ignored: it moves, so 'next to it' says nothing about a fixed place")
    func ignoresDrone() {
        #expect(ProximityLocator.estimate(
            sosID: 7, observations: [heard(.drone, 1, rssi: -40, at: a1)], geometry: venue.geometry, now: t0
        ) == nil)
    }
}

@Suite("LocationPresentation next-to")
struct NextToPresentationTests {
    @Test("a next-to fix names the listener in the headline")
    func headline() {
        let fix = LocationEstimate(
            sosID: 7, center: Point2D(x: 2, y: 2), radius: 1.5, method: .nextTo,
            contributors: [ListenerRef(kind: .steward, id: 3)], residualRMS: 0, computedAt: t0
        )
        let p = LocationPresentation(snapshot: LocationSnapshot(sosID: 7, estimate: fix, observations: [], droneWaypoint: nil), venue: venue, now: t0)
        #expect(p.headline == "Right next to Floor")
        #expect(p.accuracy == .good)
        let anchorFix = LocationEstimate(
            sosID: 7, center: Point2D(x: 2, y: 2), radius: 1.5, method: .nextTo,
            contributors: [ListenerRef(kind: .anchor, id: 1)], residualRMS: 0, computedAt: t0
        )
        let q = LocationPresentation(snapshot: LocationSnapshot(sosID: 7, estimate: anchorFix, observations: [], droneWaypoint: nil), venue: venue, now: t0)
        #expect(q.headline == "Right next to Anchor 1")
    }
}

@MainActor
@Suite("AppCoordinator next-to")
struct AppCoordinatorNextToTests {
    @Test("a very strong listener beats the fingerprint estimate")
    func beatsFingerprint() {
        let nodes = MockNodeListener()
        let scanner = MockScanner()
        let coordinator = AppCoordinator(
            beacon: MockBeacon(), relay: MockRelay(), scanner: scanner, uwb: MockUWB(), watch: MockWatchSync(),
            notifier: MockNotifier(), nodes: nodes, venue: .hall, calibration: .hall,
            defaults: UserDefaults(suiteName: UUID().uuidString)!
        )
        coordinator.select(role: .medic)
        let packet = SOSPacket(sosID: 9, status: .active, timestamp: SOSPacket.timestamp(for: Date()), originZone: 3)
        scanner.onReport?(PacketReport(packet: packet, via: .direct, rssi: -70, receivedAt: Date()))
        for (id, rssi) in [(UInt8(1), Int8(-48)), (2, -76)] {
            nodes.onRecord?(ObservationRecord(sosID: 0, listenerKind: .anchor, listenerID: id, rssi: rssi, rssiSpread: 2, sampleCount: 20, ageDeciseconds: 0))
        }
        #expect(coordinator.location?.estimate?.method == .nextTo)
    }
}
