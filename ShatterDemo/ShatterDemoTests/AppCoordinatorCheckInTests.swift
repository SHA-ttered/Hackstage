import Foundation
import Testing
@testable import ShatterDemo

private let ana = UserName("ANAA")!

@MainActor
@Suite("AppCoordinator check-ins")
struct AppCoordinatorCheckInTests {
    private func checkIn(zone: UInt8 = 4, at offset: TimeInterval = 0, _ name: UserName = ana, f: CoordinatorFixture) -> CheckIn {
        CheckIn(name: name, zoneID: zone, time: f.clock.now.addingTimeInterval(offset))
    }

    @Test("ingest(checkIn:) stores the newest and reports the merge result")
    func ingest() {
        let f = CoordinatorFixture()
        #expect(f.coordinator.ingest(checkIn: checkIn(f: f)) == .added)
        #expect(f.coordinator.ingest(checkIn: checkIn(zone: 5, at: 10, f: f)) == .replaced)
        let stale = f.coordinator.ingest(checkIn: checkIn(zone: 3, at: -10, f: f))
        guard case .rejectedStale(let newest) = stale else { Issue.record("expected stale"); return }
        #expect(newest.zoneID == 5)
        #expect(f.coordinator.checkIns.checkIn(for: ana)?.zoneID == 5)
    }

    @Test("an unchanged or stale check-in does not republish")
    func publishesOnlyOnChange() {
        let f = CoordinatorFixture()
        var publishes = 0
        let sub = f.coordinator.objectWillChange.sink { publishes += 1 }
        defer { sub.cancel() }
        f.coordinator.ingest(checkIn: checkIn(f: f))
        #expect(publishes == 1)
        f.coordinator.ingest(checkIn: checkIn(f: f))
        f.coordinator.ingest(checkIn: checkIn(zone: 2, at: -5, f: f))
        #expect(publishes == 1)
    }

    @Test("link(sos:to:) names an SOS once and ignores repeats")
    func link() {
        let f = CoordinatorFixture()
        var publishes = 0
        let sub = f.coordinator.objectWillChange.sink { publishes += 1 }
        defer { sub.cancel() }
        f.coordinator.link(sos: 7, to: ana)
        f.coordinator.link(sos: 7, to: ana)
        #expect(publishes == 1)
        #expect(f.coordinator.name(forSOS: 7) == ana)
        #expect(f.coordinator.name(forSOS: 8) == nil)
    }

    @Test("the check-in for an SOS follows its linked name")
    func checkInForSOS() {
        let f = CoordinatorFixture()
        #expect(f.coordinator.checkIn(forSOS: 7) == nil)
        f.coordinator.ingest(checkIn: checkIn(f: f))
        #expect(f.coordinator.checkIn(forSOS: 7) == nil)
        f.coordinator.link(sos: 7, to: ana)
        #expect(f.coordinator.checkIn(forSOS: 7)?.zoneID == 4)
    }

    @Test("a station heartbeat is stored, ignores unknown zones and throttles rapid repeats")
    func heartbeat() {
        let f = CoordinatorFixture()
        f.coordinator.stationHeard(zoneID: 4)
        #expect(f.coordinator.stationHeartbeats == [4: f.clock.now])
        var publishes = 0
        let sub = f.coordinator.objectWillChange.sink { publishes += 1 }
        defer { sub.cancel() }
        f.clock.now = f.clock.now.addingTimeInterval(0.2)
        f.coordinator.stationHeard(zoneID: 4)
        #expect(publishes == 0)
        f.clock.now = f.clock.now.addingTimeInterval(5)
        f.coordinator.stationHeard(zoneID: 4)
        #expect(f.coordinator.stationHeartbeats[4] == f.clock.now)
        f.coordinator.stationHeard(zoneID: 99)
        #expect(f.coordinator.stationHeartbeats.keys.sorted() == [4])
    }

    @Test("Demo Reset clears check-ins, names and heartbeats but keeps the venue layout")
    func reset() {
        let f = CoordinatorFixture()
        f.coordinator.setVenueLayout(VenueLayout(widthMetres: 10, lengthMetres: 10))
        f.coordinator.ingest(checkIn: checkIn(f: f))
        f.coordinator.link(sos: 7, to: ana)
        f.coordinator.stationHeard(zoneID: 4)

        f.coordinator.demoReset()

        #expect(f.coordinator.checkIns.isEmpty)
        #expect(f.coordinator.name(forSOS: 7) == nil)
        #expect(f.coordinator.stationHeartbeats.isEmpty)
        #expect(f.coordinator.venueLayout != nil)
    }

    @Test("the display layout falls back to the standard one")
    func displayLayout() {
        let f = CoordinatorFixture()
        #expect(f.coordinator.displayLayout == VenueLayout.standard())
        let mine = VenueLayout(widthMetres: 8, lengthMetres: 8)
        f.coordinator.setVenueLayout(mine)
        #expect(f.coordinator.displayLayout == mine)
    }
}
