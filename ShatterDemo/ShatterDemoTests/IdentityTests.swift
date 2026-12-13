import Foundation
import Testing
@testable import ShatterDemo

private let ana = UserName("ANAA")!

@MainActor
@Suite("Identity: own name and station area")
struct IdentityTests {
    private func reopened(_ f: CoordinatorFixture) -> AppCoordinator {
        MockRadioData.coordinator(defaults: f.defaults)
    }

    @Test("a new install has no name and no station area")
    func startsEmpty() {
        let f = CoordinatorFixture()
        #expect(f.coordinator.userName == nil)
        #expect(f.coordinator.stationZoneID == nil)
    }

    @Test("the name survives a relaunch")
    func nameRoundTrip() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        #expect(f.coordinator.userName == ana)
        #expect(f.defaults.string(forKey: AppCoordinator.userNameKey) == "ANAA")
        #expect(reopened(f).userName == ana)
    }

    @Test("the station area survives a relaunch")
    func stationZoneRoundTrip() {
        let f = CoordinatorFixture()
        f.coordinator.setStationZone(4)
        #expect(f.coordinator.stationZoneID == 4)
        #expect(f.defaults.integer(forKey: AppCoordinator.stationZoneKey) == 4)
        #expect(reopened(f).stationZoneID == 4)
    }

    @Test("a stored name or area that is no longer valid is ignored")
    func invalidStoredValues() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        defaults.set("AB1", forKey: AppCoordinator.userNameKey)
        defaults.set(99, forKey: AppCoordinator.stationZoneKey)
        let coordinator = MockRadioData.coordinator(defaults: defaults)
        #expect(coordinator.userName == nil)
        #expect(coordinator.stationZoneID == nil)
    }

    @Test("an area outside the catalog is refused")
    func unknownZoneRefused() {
        let f = CoordinatorFixture()
        f.coordinator.setStationZone(99)
        #expect(f.coordinator.stationZoneID == nil)
        #expect(f.defaults.object(forKey: AppCoordinator.stationZoneKey) == nil)
    }

    @Test("setting the same name or area again does not republish")
    func publishesOnlyOnChange() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.coordinator.setStationZone(3)
        var publishes = 0
        let sub = f.coordinator.objectWillChange.sink { publishes += 1 }
        defer { sub.cancel() }
        f.coordinator.set(userName: ana)
        f.coordinator.setStationZone(3)
        #expect(publishes == 0)
    }

    @Test("Demo Reset clears the name and the station area, in memory and on disk")
    func resetClears() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.coordinator.setStationZone(4)
        f.coordinator.demoReset()
        #expect(f.coordinator.userName == nil)
        #expect(f.coordinator.stationZoneID == nil)
        #expect(reopened(f).userName == nil)
        #expect(reopened(f).stationZoneID == nil)
    }

    @Test("the relay starts in the station area, and restarts when the area changes")
    func stationAreaDrivesRelay() {
        let f = CoordinatorFixture()
        f.coordinator.select(zone: 2)
        f.coordinator.setStationZone(5)
        f.coordinator.select(role: .steward)
        #expect(f.relay.starts.last?.zone == 5)
        f.coordinator.setStationZone(1)
        #expect(f.relay.starts.last?.zone == 1)
        #expect(f.relay.starts.count == 2)
    }

    @Test("without a station area the relay keeps using the attendee zone")
    func relayFallsBackToZone() {
        let f = CoordinatorFixture()
        f.coordinator.select(zone: 3)
        f.coordinator.select(role: .steward)
        #expect(f.relay.starts.last?.zone == 3)
    }
}
