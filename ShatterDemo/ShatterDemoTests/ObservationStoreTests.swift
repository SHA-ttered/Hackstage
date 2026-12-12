import Foundation
import Testing
@testable import ShatterDemo

@Suite("ObservationStore")
struct ObservationStoreTests {
    private let t0 = Date(timeIntervalSince1970: 10_000)
    private let venue = VenueConfig.demoRoom

    private func record(
        sosID: UInt32 = 1, kind: ListenerKind = .anchor, id: UInt8 = 1, rssi: Int8 = -70,
        samples: UInt8 = 10, age: UInt8 = 0, waypoint: UInt8 = ObservationRecord.waypointNotApplicable
    ) -> ObservationRecord {
        ObservationRecord(
            sosID: sosID, listenerKind: kind, listenerID: id, rssi: rssi, rssiSpread: 3,
            sampleCount: samples, ageDeciseconds: age, xDecimetres: ObservationRecord.positionUnknown,
            yDecimetres: ObservationRecord.positionUnknown, waypoint: waypoint, flags: []
        )
    }

    private func store(_ entries: [(ObservationRecord, Date)]) -> ObservationStore {
        entries.reduce(ObservationStore()) { $0.adding($1.0, receivedAt: $1.1) }
    }

    // MARK: adding / immutability

    @Test("adding returns a new store and leaves the original untouched")
    func immutability() {
        let empty = ObservationStore()
        let one = empty.adding(record(), receivedAt: t0)
        #expect(empty.count == 0)
        #expect(one.count == 1)
    }

    @Test("a newer record for the same listener replaces the older one")
    func newestWins() {
        let updated = store([(record(rssi: -80), t0), (record(rssi: -60), t0.addingTimeInterval(2))])
        #expect(updated.count == 1)
        let found = updated.observations(for: 1, activeSOSIDs: [1], venue: venue, now: t0.addingTimeInterval(3))
        #expect(found.map(\.rssi) == [-60])
    }

    @Test("an older record arriving late does not overwrite a newer one")
    func lateOlderRecordIgnored() {
        let updated = store([(record(rssi: -60), t0.addingTimeInterval(5)), (record(rssi: -80), t0)])
        let found = updated.observations(for: 1, activeSOSIDs: [1], venue: venue, now: t0.addingTimeInterval(6))
        #expect(found.map(\.rssi) == [-60])
    }

    @Test("effective time subtracts the record's age")
    func ageShiftsEffectiveTime() {
        // Received at t0 + 2 s but already 5 s old (50 ds): older than a record received at t0 + 1 s with age 0.
        let updated = store([(record(rssi: -60), t0.addingTimeInterval(1)), (record(rssi: -80, age: 50), t0.addingTimeInterval(2))])
        let found = updated.observations(for: 1, activeSOSIDs: [1], venue: venue, now: t0.addingTimeInterval(3))
        #expect(found.map(\.rssi) == [-60])
    }

    @Test("different waypoints of the same drone are kept separately")
    func keyedByWaypoint() {
        let two = store([
            (record(kind: .drone, id: 1, waypoint: 1), t0),
            (record(kind: .drone, id: 1, waypoint: 2), t0),
        ])
        #expect(two.count == 2)
    }

    // MARK: pruning

    @Test("pruned drops observations older than the window and keeps fresher ones")
    func expiry() {
        let s = store([(record(id: 1), t0), (record(id: 2), t0.addingTimeInterval(50))])
        let pruned = s.pruned(now: t0.addingTimeInterval(70))
        #expect(pruned.count == 1)
        #expect(s.count == 2)
    }

    @Test("an observation exactly at the window edge is kept")
    func windowBoundary() {
        let s = store([(record(), t0)])
        #expect(s.pruned(now: t0.addingTimeInterval(60)).count == 1)
        #expect(s.pruned(now: t0.addingTimeInterval(60.1)).count == 0)
    }

    @Test("queries ignore expired observations even before pruning")
    func queryIgnoresExpired() {
        let s = store([(record(), t0)])
        #expect(s.observations(for: 1, activeSOSIDs: [1], venue: venue, now: t0.addingTimeInterval(61)).isEmpty)
    }

    // MARK: binding

    @Test("unbound records bind to the single active SOS")
    func bindsToSingleActive() {
        let s = store([(record(sosID: 0), t0)])
        #expect(s.observations(for: 5, activeSOSIDs: [5], venue: venue, now: t0).count == 1)
    }

    @Test("unbound records are not used when no SOS or several SOSes are active")
    func ambiguousBinding() {
        let s = store([(record(sosID: 0), t0)])
        #expect(s.observations(for: 5, activeSOSIDs: [], venue: venue, now: t0).isEmpty)
        #expect(s.observations(for: 5, activeSOSIDs: [5, 6], venue: venue, now: t0).isEmpty)
    }

    @Test("unbound records are not used for an SOS that is not the active one")
    func unboundForOtherSOS() {
        let s = store([(record(sosID: 0), t0)])
        #expect(s.observations(for: 9, activeSOSIDs: [5], venue: venue, now: t0).isEmpty)
    }

    @Test("records for other SOS IDs are excluded, explicit matches are included")
    func explicitSOSID() {
        let s = store([(record(sosID: 1, id: 1), t0), (record(sosID: 2, id: 2), t0)])
        let found = s.observations(for: 1, activeSOSIDs: [1, 2], venue: venue, now: t0)
        #expect(found.map(\.listener.id) == [1])
    }

    // MARK: filtering

    @Test("in-transit drone observations are ignored")
    func inTransitIgnored() {
        let s = store([(record(kind: .drone, id: 1, waypoint: ObservationRecord.waypointInTransit), t0)])
        #expect(s.observations(for: 1, activeSOSIDs: [1], venue: venue, now: t0).isEmpty)
    }

    @Test("observations with fewer than 5 samples are ignored")
    func lowSampleCount() {
        let s = store([(record(id: 1, samples: 4), t0), (record(id: 2, samples: 5), t0)])
        let found = s.observations(for: 1, activeSOSIDs: [1], venue: venue, now: t0)
        #expect(found.map(\.listener.id) == [2])
    }

    @Test("observations whose position cannot be resolved are ignored")
    func unresolvablePosition() {
        let s = store([(record(kind: .anchor, id: 200), t0)])
        #expect(s.observations(for: 1, activeSOSIDs: [1], venue: venue, now: t0).isEmpty)
    }

    // MARK: resolution

    @Test("positions and profiles are resolved through the venue")
    func resolvesViaVenue() throws {
        let anchor = try #require(venue.anchors.first)
        let s = store([(record(kind: .anchor, id: anchor.id, rssi: -66), t0)])
        let found = try #require(s.observations(for: 1, activeSOSIDs: [1], venue: venue, now: t0).first)
        #expect(found.position == anchor.position)
        #expect(found.rssi == -66)
        #expect(found.profile == venue.profile(for: .anchor))
        #expect(found.listener == ListenerRef(kind: .anchor, id: anchor.id))
    }

    @Test("results are ordered by kind then id for deterministic estimates")
    func deterministicOrder() {
        let s = store([(record(id: 3), t0), (record(id: 1), t0), (record(id: 2), t0)])
        let found = s.observations(for: 1, activeSOSIDs: [1], venue: venue, now: t0)
        #expect(found.map(\.listener.id) == [1, 2, 3])
    }

    // MARK: fixed listeners must be current

    @Test("an anchor or steward last heard more than 5 s ago no longer counts towards the location")
    func fixedListenersGoStale() {
        let s = store([(record(kind: .anchor, id: 1), t0), (record(kind: .steward, id: 1), t0)])
        let at5 = s.observations(for: 1, activeSOSIDs: [1], venue: venue, now: t0.addingTimeInterval(ObservationStore.fixedListenerMaxAge))
        #expect(at5.count == 2)
        let at6 = s.observations(for: 1, activeSOSIDs: [1], venue: venue, now: t0.addingTimeInterval(6))
        #expect(at6.isEmpty)
    }

    @Test("a board still repeating an 8 s old reading is not used, even though the record just arrived")
    func repeatedOldReading() {
        let s = store([(record(kind: .anchor, id: 1, age: 80), t0)])
        #expect(s.observations(for: 1, activeSOSIDs: [1], venue: venue, now: t0).isEmpty)
    }

    @Test("drone waypoint readings stay valid after the drone moved on (the victim did not move)")
    func droneWaypointsLast() {
        let s = store([(record(kind: .drone, id: 1, waypoint: 2), t0)])
        #expect(s.observations(for: 1, activeSOSIDs: [1], venue: venue, now: t0.addingTimeInterval(40)).count == 1)
    }
}
