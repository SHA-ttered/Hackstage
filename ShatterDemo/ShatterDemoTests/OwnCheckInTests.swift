import Foundation
import Testing
@testable import ShatterDemo

private let ana = UserName("ANAA")!

@MainActor
@Suite("Own check-in and SOS zone link")
struct OwnCheckInTests {
    @Test("without a name there is nothing to check in")
    func noName() {
        let f = CoordinatorFixture()
        #expect(f.coordinator.checkInOwn(zoneID: 4) == nil)
        #expect(f.coordinator.checkIns.isEmpty)
    }

    @Test("checkInOwn records the own name at the zone and time now")
    func records() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        #expect(f.coordinator.checkInOwn(zoneID: 4) == .added)
        #expect(f.coordinator.ownCheckIn == CheckIn(name: ana, zoneID: 4, time: f.clock.now))
        f.clock.now = f.clock.now.addingTimeInterval(5)
        #expect(f.coordinator.checkInOwn(zoneID: 5) == .replaced)
        #expect(f.coordinator.ownCheckIn?.zoneID == 5)
    }

    @Test("an unknown zone is not checked in")
    func unknownZone() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        #expect(f.coordinator.checkInOwn(zoneID: 99) == nil)
        #expect(f.coordinator.ownCheckIn == nil)
    }

    @Test("roaming to a zone keeps the SOS origin zone in sync and checks in")
    func roamingChecksIn() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.coordinator.roam(to: 4)
        #expect(f.coordinator.zoneID == 4)
        #expect(f.coordinator.ownCheckIn?.zoneID == 4)
        f.triggerSOSFromPhone()
        #expect(f.beacon.startedPackets.first?.originZone == 4)
    }

    @Test("an SOS before any anchor was heard carries the unknown zone, not a default")
    func sosWithoutCheckInIsUnknown() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.triggerSOSFromPhone()
        #expect(f.beacon.startedPackets.first?.originZone == ZoneCatalog.unknownZoneID)
        #expect(ZoneCatalog.standard.zone(id: ZoneCatalog.unknownZoneID) == nil)
    }

    @Test("the SOS carries the zone of the closest anchor (the own check-in)")
    func sosCarriesClosestAnchorZone() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.coordinator.checkInOwn(zoneID: 5)
        f.triggerSOSFromPhone()
        #expect(f.beacon.startedPackets.first?.originZone == 5)
    }

    @Test("roaming still moves the SOS zone when there is no name yet")
    func roamingWithoutName() {
        let f = CoordinatorFixture()
        f.coordinator.roam(to: 3)
        #expect(f.coordinator.zoneID == 3)
        #expect(f.coordinator.checkIns.isEmpty)
    }

    @Test("starting an SOS links the own name to the SOS id")
    func linksSOS() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.triggerSOSFromPhone()
        #expect(f.coordinator.name(forSOS: CoordinatorFixture.sosID) == ana)
    }

    @Test("an SOS from the watch links the name too")
    func linksWatchSOS() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.coordinator.receive(.sosTriggered(sosID: 9))
        #expect(f.coordinator.name(forSOS: 9) == ana)
    }

    @Test("an SOS without a name links nothing")
    func noNoNameLink() {
        let f = CoordinatorFixture()
        f.triggerSOSFromPhone()
        #expect(f.coordinator.sosNames.isEmpty)
    }

    @Test("an active SOS refreshes the own check-in every 10 seconds")
    func refreshSchedule() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.coordinator.roam(to: 4)
        #expect(f.scheduler.activeCount == 0)
        f.triggerSOSFromPhone()
        #expect(f.scheduler.intervals == [AppCoordinator.sosCheckInInterval])
        #expect(AppCoordinator.sosCheckInInterval == 10)
        let first = f.coordinator.ownCheckIn?.time
        f.coordinator.setForeground(true)
        f.clock.now = f.clock.now.addingTimeInterval(10)
        f.anchors.emit(AnchorSighting(anchorID: 1, zoneID: 4, rssi: -60))   // an anchor is heard now
        f.scheduler.actions.first?()   // the SOS refresh (the 30 s push timer was scheduled after it)
        #expect(f.coordinator.ownCheckIn?.zoneID == 4)
        #expect(f.coordinator.ownCheckIn?.time == f.clock.now)
        #expect(f.coordinator.ownCheckIn?.time != first)
    }

    @Test("a refresh never invents an area the person has not checked in to")
    func refreshWithoutCheckIn() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.triggerSOSFromPhone()
        f.scheduler.fire()
        #expect(f.coordinator.ownCheckIn == nil)
    }

    @Test("the refresh stops when the SOS is cancelled, and on Demo Reset")
    func refreshStops() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.triggerSOSFromPhone()
        f.coordinator.handle(.imOKTapped)
        #expect(f.scheduler.activeCount == 0)
        f.triggerSOSFromPhone()
        #expect(f.scheduler.activeCount == 1)
        f.coordinator.demoReset()
        #expect(f.scheduler.activeCount == 0)
    }

    @Test("a second SOS start does not stack a second refresh")
    func noStacking() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.coordinator.receive(.sosTriggered(sosID: 1))
        f.coordinator.receive(.sosTriggered(sosID: 2))
        #expect(f.scheduler.activeCount == 1)
    }

    @Test("without a name no refresh is scheduled")
    func noNameNoRefresh() {
        let f = CoordinatorFixture()
        f.triggerSOSFromPhone()
        #expect(f.scheduler.intervals.isEmpty)
    }

    // MARK: watch zone sync

    @Test("the phone trigger tells the watch the own zone name")
    func triggerSendsZone() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.coordinator.roam(to: 4)
        f.triggerSOSFromPhone()
        let name = ZoneCatalog.standard.zone(id: 4)!.name
        #expect(f.watch.sent == [.sosStateSync(activeID: CoordinatorFixture.sosID, zoneName: name)])
    }

    @Test("the phone trigger without a check-in sends no zone name")
    func triggerWithoutZone() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.triggerSOSFromPhone()
        #expect(f.watch.sent == [.sosStateSync(activeID: CoordinatorFixture.sosID, zoneName: nil)])
    }

    @Test("a zone change during an SOS is sent once; refreshes in the same zone send nothing")
    func zoneChangeSentOnlyOnChange() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.coordinator.roam(to: 4)
        f.triggerSOSFromPhone()
        f.scheduler.fire()
        f.scheduler.fire()
        #expect(f.watch.sent.count == 1)

        f.clock.now = f.clock.now.addingTimeInterval(5)
        f.coordinator.roam(to: 5)
        let name = ZoneCatalog.standard.zone(id: 5)!.name
        #expect(f.watch.sent.count == 2)
        #expect(f.watch.sent.last == .sosStateSync(activeID: CoordinatorFixture.sosID, zoneName: name))
        f.scheduler.fire()
        #expect(f.watch.sent.count == 2)
    }

    @Test("a zone change without an SOS sends nothing to the watch")
    func zoneChangeIdle() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.coordinator.roam(to: 4)
        f.coordinator.roam(to: 5)
        #expect(f.watch.sent.isEmpty)
    }

    @Test("an SOS started on the watch sends the zone once it is known, and nothing when unknown")
    func watchTriggeredZone() {
        let unknown = CoordinatorFixture()
        unknown.coordinator.set(userName: ana)
        unknown.coordinator.receive(.sosTriggered(sosID: 9))
        #expect(unknown.watch.sent.isEmpty)

        let known = CoordinatorFixture()
        known.coordinator.set(userName: ana)
        known.coordinator.roam(to: 4)
        known.coordinator.receive(.sosTriggered(sosID: 9))
        let name = ZoneCatalog.standard.zone(id: 4)!.name
        #expect(known.watch.sent == [.sosStateSync(activeID: 9, zoneName: name)])
    }

    @Test("a second SOS after I'm OK sends the zone again")
    func zoneResentForNextSOS() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.coordinator.roam(to: 4)
        f.triggerSOSFromPhone()
        f.coordinator.handle(.imOKTapped)
        f.triggerSOSFromPhone()
        let name = ZoneCatalog.standard.zone(id: 4)!.name
        #expect(f.watch.sent.last == .sosStateSync(activeID: CoordinatorFixture.sosID, zoneName: name))
        #expect(f.watch.sent.count == 3)
    }
}
