import Foundation
import Testing
@testable import ShatterDemo

private let now = Date(timeIntervalSince1970: 5_000)

private func heard(
    _ kind: ListenerKind, _ id: UInt8, rssi: Int8 = -67, spread: UInt8 = 3, samples: UInt8 = 12,
    waypoint: UInt8 = ObservationRecord.waypointNotApplicable, ago: TimeInterval = 0.4
) -> HeardRecord {
    HeardRecord(
        record: ObservationRecord(
            sosID: 0, listenerKind: kind, listenerID: id, rssi: rssi, rssiSpread: spread, sampleCount: samples,
            ageDeciseconds: 0, waypoint: waypoint
        ),
        receivedAt: now.addingTimeInterval(-ago)
    )
}

@Suite("ListenerStatus")
struct ListenerStatusTests {
    private let venue = VenueConfig.hackathonHalf

    private func rows(_ records: [HeardRecord]) -> [ListenerStatus] {
        ListenerStatus.rows(heard: records, venue: venue, now: now)
    }

    @Test("every anchor in the layout gets a row, even before it was ever heard")
    func expectedAnchors() {
        let r = rows([])
        #expect(r.map(\.label) == ["Anchor 1", "Anchor 2", "Anchor 3"])
        #expect(r.allSatisfy { $0.state == .silent && $0.detail == "Never heard" })
    }

    @Test("a node that hears the SOS shows rssi, spread and sample count")
    func hearing() {
        let row = try! #require(rows([heard(.anchor, 1)]).first)
        #expect(row.state == .hearing)
        #expect(row.detail == "-67 dBm ±3 · 12 samples")
    }

    @Test("a node online without enough SOS samples says so")
    func online() {
        let row = try! #require(rows([heard(.anchor, 2, samples: 0)]).first { $0.label == "Anchor 2" })
        #expect(row.state == .noSOS)
        #expect(row.detail == "Online · no SOS heard")
    }

    @Test("a node that is online but whose SOS reading is old says when it lost the SOS")
    func lostSOS() {
        let lost = HeardRecord(
            record: ObservationRecord(sosID: 0, listenerKind: .anchor, listenerID: 1, rssi: -56, rssiSpread: 2, sampleCount: 255, ageDeciseconds: 120),
            receivedAt: now
        )
        let row = try! #require(rows([lost]).first)
        #expect(row.state == .noSOS)
        #expect(row.detail == "Online · SOS lost 12 s ago")
    }

    @Test("a node not heard for more than 3 s is silent, with its age")
    func silent() {
        let row = try! #require(rows([heard(.anchor, 3, ago: 7.2)]).first { $0.label == "Anchor 3" })
        #expect(row.state == .silent)
        #expect(row.detail == "No signal for 7 s")
    }

    @Test("stewards and the drone follow the anchors; the drone row shows its waypoint, or moving")
    func others() {
        let r = rows([
            heard(.drone, 1, waypoint: 2), heard(.steward, 3),
        ])
        #expect(r.map(\.label) == ["Anchor 1", "Anchor 2", "Anchor 3", "Steward · Floor", "Drone"])
        #expect(r.last?.detail == "-67 dBm ±3 · 12 samples · WP 2")
        let moving = rows([heard(.drone, 1, samples: 0, waypoint: ObservationRecord.waypointInTransit)]).last
        #expect(moving?.detail == "Online · no SOS heard · moving")
    }

    @Test("a node whose id is not in the layout is flagged, so a mis-flashed board is obvious")
    func unknownID() {
        let row = try! #require(rows([heard(.anchor, 7)]).first { $0.label.hasPrefix("Anchor 7") })
        #expect(row.label == "Anchor 7 (not in layout)")
    }

    @Test("the summary counts nodes online and hearing")
    func summary() {
        let summary = ListenerStatus.summary(rows([heard(.anchor, 1), heard(.anchor, 2, samples: 0)]))
        #expect(summary == "2 of 3 online · 1 hears the SOS")
    }
}

@MainActor
@Suite("AppCoordinator listener status")
struct AppCoordinatorListenerStatusTests {
    @Test("every record is kept per listener, with or without an SOS, newest wins")
    func keepsLatest() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        let first = ObservationRecord(sosID: 0, listenerKind: .anchor, listenerID: 1, rssi: -80, rssiSpread: 3, sampleCount: 0, ageDeciseconds: 0)
        let second = ObservationRecord(sosID: 0, listenerKind: .anchor, listenerID: 1, rssi: -66, rssiSpread: 3, sampleCount: 9, ageDeciseconds: 0)
        f.nodes.onRecord?(first)
        f.clock.now = f.clock.now.addingTimeInterval(1)
        f.nodes.onRecord?(second)
        #expect(f.coordinator.heardRecords == [HeardRecord(record: second, receivedAt: f.clock.now)])
    }

    @Test("drone records at different waypoints share one row")
    func droneOneRow() {
        let f = CoordinatorFixture()
        for waypoint: UInt8 in [1, 2] {
            f.nodes.onRecord?(ObservationRecord(sosID: 0, listenerKind: .drone, listenerID: 1, rssi: -70, rssiSpread: 3, sampleCount: 9, ageDeciseconds: 0, waypoint: waypoint))
        }
        #expect(f.coordinator.heardRecords.map(\.record.waypoint) == [2])
    }

    @Test("demo reset forgets heard listeners")
    func reset() {
        let f = CoordinatorFixture()
        f.nodes.onRecord?(ObservationRecord(sosID: 0, listenerKind: .anchor, listenerID: 1, rssi: -70, rssiSpread: 3, sampleCount: 9, ageDeciseconds: 0))
        f.coordinator.demoReset()
        #expect(f.coordinator.heardRecords.isEmpty)
    }
}
