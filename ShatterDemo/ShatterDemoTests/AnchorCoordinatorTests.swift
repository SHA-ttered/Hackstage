import Combine
import Foundation
import Testing
@testable import ShatterDemo

private let ana = UserName("ANAA")!
private let barNear = AnchorSighting(anchorID: 1, zoneID: 4, rssi: -60)
private let floorFar = AnchorSighting(anchorID: 2, zoneID: 3, rssi: -80)
private let floorNear = AnchorSighting(anchorID: 2, zoneID: 3, rssi: -58)
private let barFar = AnchorSighting(anchorID: 1, zoneID: 4, rssi: -80)

@MainActor
private extension CoordinatorFixture {
    /// Both anchors every 0.5 s for `seconds`, advancing the fake clock like real time.
    func hear(_ sightings: [AnchorSighting], for seconds: TimeInterval) {
        let steps = Int(seconds / 0.5)
        for _ in 0..<steps {
            clock.now = clock.now.addingTimeInterval(0.5)
            for sighting in sightings { anchors.emit(sighting) }
        }
    }

    func startAttendee(named name: UserName? = ana) {
        if let name { coordinator.set(userName: name) }
        coordinator.setForeground(true)
    }
}

@MainActor
@Suite("Zone from the anchors: scanner lifecycle")
struct AnchorScannerLifecycleTests {
    @Test("nothing scans before the app is in the foreground")
    func idleBeforeForeground() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .attendee)
        #expect(f.anchors.starts == 0)
    }

    @Test("the attendee scans while in the foreground and stops in the background")
    func foregroundOnly() {
        let f = CoordinatorFixture()
        f.coordinator.setForeground(true)
        #expect(f.anchors.starts == 1)
        f.coordinator.setForeground(true)
        #expect(f.anchors.starts == 1)   // no restart for the same state
        f.coordinator.setForeground(false)
        #expect(f.anchors.stopCount >= 1)
        #expect(!f.anchors.isRunning)
    }

    @Test("medic and station scan too (heartbeats), and a role change keeps scanning in the foreground")
    func allRolesScan() {
        let f = CoordinatorFixture()
        f.coordinator.setForeground(true)
        for role in [AppRole.medic, .steward, .attendee] {
            f.coordinator.select(role: role)
            #expect(f.anchors.isRunning)
        }
    }

    @Test("selecting a role in the background does not start the scanner")
    func roleInBackground() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        #expect(!f.anchors.isRunning)
        f.coordinator.setForeground(true)
        #expect(f.anchors.isRunning)
    }
}

@MainActor
@Suite("Zone from the anchors: attendee check-in")
struct AnchorCheckInTests {
    @Test("the strongest anchor's zone becomes the zone and the own check-in")
    func checksIn() {
        let f = CoordinatorFixture()
        f.startAttendee()
        f.hear([barNear, floorFar], for: 4)
        #expect(f.coordinator.zoneID == 4)
        #expect(f.coordinator.ownCheckIn?.zoneID == 4)
        #expect(f.coordinator.ownLocation.attendeeLine == "You're at the Bar")
    }

    @Test("the check-in time is rounded down to whole seconds")
    func roundsTime() {
        let f = CoordinatorFixture()
        f.clock.now = SOSPacket.epoch.addingTimeInterval(3_600.7)
        f.startAttendee()
        f.hear([barNear], for: 2)
        let time = f.coordinator.ownCheckIn?.time
        #expect(time != nil)
        #expect(time!.timeIntervalSince1970 == time!.timeIntervalSince1970.rounded(.down))
        #expect(time! <= f.clock.now)
    }

    @Test("walking from the Bar to the Floor switches the zone after the margin and dwell")
    func roams() {
        let f = CoordinatorFixture()
        f.startAttendee()
        f.hear([barNear, floorFar], for: 5)
        #expect(f.coordinator.ownCheckIn?.zoneID == 4)
        f.hear([barFar, floorNear], for: 1)
        #expect(f.coordinator.ownCheckIn?.zoneID == 4)   // not yet: dwell
        f.hear([barFar, floorNear], for: 8)
        #expect(f.coordinator.ownCheckIn?.zoneID == 3)
        #expect(f.coordinator.zoneID == 3)
    }

    @Test("an SOS after the check-in carries that zone as its origin")
    func sosCarriesZone() {
        let f = CoordinatorFixture()
        f.startAttendee()
        f.hear([barNear], for: 3)
        f.triggerSOSFromPhone()
        #expect(f.beacon.startedPackets.first?.originZone == 4)
    }

    @Test("a phone without a name still follows the zone but stores no check-in")
    func withoutName() {
        let f = CoordinatorFixture()
        f.startAttendee(named: nil)
        f.hear([barNear], for: 3)
        #expect(f.coordinator.zoneID == 4)
        #expect(f.coordinator.checkIns.isEmpty)
    }

    @Test("many identical frames publish nothing after the first zone change")
    func publishesOnlyOnChange() {
        let f = CoordinatorFixture()
        f.startAttendee()
        var publishes = 0
        let sub = f.coordinator.objectWillChange.sink { publishes += 1 }
        f.hear([barNear, floorFar], for: 4)
        let afterFirst = publishes
        #expect(afterFirst >= 1)
        f.hear([barNear, floorFar], for: 60)   // 240 frames
        #expect(publishes == afterFirst)
        sub.cancel()
    }

    @Test("sightings are ignored while the app is in the background")
    func ignoredInBackground() {
        let f = CoordinatorFixture()
        f.startAttendee()
        f.coordinator.setForeground(false)
        f.hear([barNear], for: 4)
        #expect(f.coordinator.ownCheckIn == nil)
    }

    @Test("a second foreground session settles from scratch")
    func settlesAgain() {
        let f = CoordinatorFixture()
        f.startAttendee()
        f.hear([barNear], for: 3)
        f.coordinator.setForeground(false)
        f.coordinator.setForeground(true)
        f.anchors.emit(floorNear)
        #expect(f.coordinator.ownCheckIn?.zoneID == 4)   // one frame is not a decision
    }
}

@MainActor
@Suite("Zone from the anchors: SOS refresh and persistence")
struct AnchorRefreshTests {
    @Test("during an SOS the check-in is re-stamped only while an anchor was heard in the last 15 s")
    func refreshNeedsRecentAnchor() {
        let f = CoordinatorFixture()
        f.startAttendee()
        f.hear([barNear], for: 3)
        f.triggerSOSFromPhone()
        let stampedAt = f.coordinator.ownCheckIn?.time

        f.clock.now = f.clock.now.addingTimeInterval(10)
        f.anchors.emit(barNear)                              // heard just now
        f.scheduler.fire()
        let refreshed = f.coordinator.ownCheckIn?.time
        #expect(refreshed != nil && stampedAt != nil && refreshed! > stampedAt!)

        f.clock.now = f.clock.now.addingTimeInterval(AppCoordinator.anchorFreshSeconds + 1)
        f.scheduler.fire()                                   // nothing heard for more than 15 s
        #expect(f.coordinator.ownCheckIn?.time == refreshed)
    }

    @Test("the own check-in survives a relaunch, so a background SOS keeps its origin zone")
    func persists() {
        let f = CoordinatorFixture()
        f.startAttendee()
        f.hear([barNear], for: 3)
        let saved = f.coordinator.ownCheckIn
        let reopened = CoordinatorFixture(defaults: f.defaults)
        #expect(reopened.coordinator.ownCheckIn == saved)
        #expect(reopened.coordinator.zoneID == 4)
        reopened.triggerSOSFromPhone()
        #expect(reopened.beacon.startedPackets.first?.originZone == 4)
    }

    @Test("Demo Reset clears the saved check-in and the zone")
    func resetClears() {
        let f = CoordinatorFixture()
        f.startAttendee()
        f.hear([barNear], for: 3)
        f.coordinator.demoReset()
        #expect(f.coordinator.ownCheckIn == nil)
        #expect(f.coordinator.zoneID == nil)
        #expect(f.defaults.object(forKey: AppCoordinator.ownCheckInKey) == nil)
        #expect(CoordinatorFixture(defaults: f.defaults).coordinator.ownCheckIn == nil)
    }

    @Test("a saved check-in of another name or an unknown zone is ignored")
    func ignoresInvalidSaved() {
        let f = CoordinatorFixture()
        f.startAttendee()
        f.hear([barNear], for: 3)
        f.coordinator.set(userName: UserName("BOBB")!)
        #expect(CoordinatorFixture(defaults: f.defaults).coordinator.ownCheckIn == nil)
        f.defaults.set(["name": "BOBB", "zone": 99, "time": 1.0], forKey: AppCoordinator.ownCheckInKey)
        #expect(CoordinatorFixture(defaults: f.defaults).coordinator.ownCheckIn == nil)
        f.defaults.set("garbage", forKey: AppCoordinator.ownCheckInKey)
        #expect(CoordinatorFixture(defaults: f.defaults).coordinator.ownCheckIn == nil)
    }
}

@MainActor
@Suite("Zone from the anchors: heartbeats and relay zone")
struct AnchorHeartbeatTests {
    @Test("the medic counts every Beacon as that station's heartbeat, and does not check in")
    func medicHeartbeats() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.coordinator.select(role: .medic)
        f.coordinator.setForeground(true)
        f.anchors.emit(barNear)
        #expect(f.coordinator.stationHeartbeats[4] == f.clock.now)
        #expect(f.coordinator.ownCheckIn == nil)
        #expect(f.coordinator.zoneID == nil)
    }

    @Test("a station phone counts Beacons too")
    func stationHeartbeats() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .steward)
        f.coordinator.setForeground(true)
        f.anchors.emit(floorFar)
        #expect(f.coordinator.stationHeartbeats[3] == f.clock.now)
    }

    @Test("many Beacons in the same moment publish one heartbeat")
    func heartbeatsPublishOnce() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.coordinator.setForeground(true)
        var publishes = 0
        let sub = f.coordinator.objectWillChange.sink { publishes += 1 }
        for _ in 0..<200 { f.anchors.emit(barNear) }
        #expect(publishes == 1)
        sub.cancel()
    }

    @Test("the attendee does not record heartbeats (no needless redraws)")
    func attendeeNoHeartbeats() {
        let f = CoordinatorFixture()
        f.startAttendee()
        f.hear([barNear], for: 3)
        #expect(f.coordinator.stationHeartbeats.isEmpty)
    }

    @Test("the medic relay zone is the unknown zone, never a default, until a zone is known")
    func medicRelayZoneIsNotADefault() {
        let f = CoordinatorFixture()
        #expect(f.coordinator.zoneID == nil)
        f.coordinator.select(role: .medic)
        #expect(f.relay.forwardingStarts.last?.zone == SOSPacket.emptyZone)
    }

    @Test("the relay zone is the station area, else the own check-in zone")
    func relayZonePriority() {
        let f = CoordinatorFixture()
        f.coordinator.set(userName: ana)
        f.coordinator.checkInOwn(zoneID: 5)
        f.coordinator.select(role: .medic)
        #expect(f.relay.forwardingStarts.last?.zone == 5)
        f.coordinator.setStationZone(1)
        f.coordinator.select(role: .medic)
        #expect(f.relay.forwardingStarts.last?.zone == 1)
    }

    @Test("a steward with no zone relays as the unknown zone")
    func stewardWithoutZone() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .steward)
        #expect(f.relay.starts.last?.zone == SOSPacket.emptyZone)
    }
}
