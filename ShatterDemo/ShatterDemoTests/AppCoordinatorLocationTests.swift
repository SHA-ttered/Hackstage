import Foundation
import Testing
@testable import ShatterDemo

@MainActor
@Suite("AppCoordinator location")
struct AppCoordinatorLocationTests {
    private let victim = Point2D(x: 9.6, y: 7.8)

    private func activePacket(_ f: CoordinatorFixture, sosID: UInt32 = CoordinatorFixture.sosID) -> SOSPacket {
        SOSPacket(sosID: sosID, status: .active, timestamp: SOSPacket.timestamp(for: f.clock.now), originZone: 3)
    }

    /// Medic with one active SOS heard directly.
    private func medicWithSOS() -> CoordinatorFixture {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.scanner.onReport?(f.report(activePacket(f)))
        return f
    }

    private func replayAll(_ f: CoordinatorFixture) {
        DemoReplay(venue: .hackathonHalf, victim: victim).records(at: 0).forEach { f.nodes.onRecord?($0) }
    }

    @Test("the medic role starts the ESP32 node listener; leaving it stops it")
    func lifecycle() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        #expect(f.nodes.startCount == 1)
        f.coordinator.select(role: .steward)
        #expect(f.nodes.stopCount >= 1)
        #expect(f.nodes.startCount == 1)
    }

    @Test("records without an active SOS give no location")
    func noSOS() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        replayAll(f)
        #expect(f.coordinator.location == nil)
    }

    @Test("an active SOS before any record shows a snapshot that is still locating")
    func locating() {
        let f = medicWithSOS()
        let location = try! #require(f.coordinator.location)
        #expect(location.sosID == CoordinatorFixture.sosID)
        #expect(location.estimate == nil)
    }

    @Test("records from anchors and stewards place the single active SOS near the victim")
    func estimate() {
        let f = medicWithSOS()
        replayAll(f)
        let location = try! #require(f.coordinator.location)
        let estimate = try! #require(location.estimate)
        #expect(estimate.sosID == CoordinatorFixture.sosID)
        #expect(estimate.center.distance(to: victim) < 3)
        #expect(location.observations.count == VenueConfig.hackathonHalf.anchors.count + VenueConfig.hackathonHalf.stewardSpots.count + 1)
    }

    @Test("the latest drone record's waypoint is published, including in transit")
    func droneWaypoint() {
        let f = medicWithSOS()
        replayAll(f)
        #expect(f.coordinator.location?.droneWaypoint == 1)
        f.nodes.onRecord?(ObservationRecord(
            sosID: 0, listenerKind: .drone, listenerID: 1, rssi: -70, rssiSpread: 3, sampleCount: 0,
            ageDeciseconds: 0, waypoint: ObservationRecord.waypointInTransit
        ))
        #expect(f.coordinator.location?.droneWaypoint == ObservationRecord.waypointInTransit)
    }

    @Test("records fed by other sources (steward phones) count the same way")
    func ingest() {
        let f = medicWithSOS()
        f.coordinator.ingest(ObservationRecord(
            sosID: 0, listenerKind: .steward, listenerID: 3, rssi: -65, rssiSpread: 3, sampleCount: 10, ageDeciseconds: 0
        ))
        #expect(f.coordinator.location?.observations.map(\.listener.kind) == [.steward])
        #expect(f.coordinator.location?.estimate?.method == .singleRange)
    }

    @Test("cancelling the SOS removes the location")
    func cancelled() {
        let f = medicWithSOS()
        replayAll(f)
        f.scanner.onReport?(f.report(activePacket(f).cancelled(at: SOSPacket.timestamp(for: f.clock.now) + 1)))
        #expect(f.coordinator.location == nil)
    }

    @Test("with two active SOS, only the one being found is located")
    func twoSOS() {
        let f = medicWithSOS()
        f.scanner.onReport?(f.report(activePacket(f, sosID: 0x1234)))
        replayAll(f)
        #expect(f.coordinator.location == nil)
        f.coordinator.startFind(sosID: 0x1234)
        #expect(f.coordinator.location?.sosID == 0x1234)
    }

    @Test("demo reset clears the location and the stored records")
    func reset() {
        let f = medicWithSOS()
        replayAll(f)
        f.coordinator.demoReset()
        #expect(f.coordinator.location == nil)
        f.scanner.onReport?(f.report(activePacket(f)))
        #expect(f.coordinator.location?.estimate == nil)
    }

    @Test("records older than the store window stop counting")
    func expiry() {
        let f = medicWithSOS()
        replayAll(f)
        f.clock.now = f.clock.now.addingTimeInterval(ObservationStore.defaultWindow + 1)
        f.scanner.onReport?(f.report(activePacket(f)))
        #expect(f.coordinator.location?.estimate == nil)
    }
}

@Suite("NodeListenerService")
struct NodeListenerServiceTests {
    @Test("manufacturer data from a node decodes to its record")
    func decodes() {
        let record = ObservationRecord(
            sosID: 0, listenerKind: .anchor, listenerID: 2, rssi: -71, rssiSpread: 4, sampleCount: 9, ageDeciseconds: 1
        )
        let data = NodeAdvertisement(sequence: 5, record: record).encoded()
        #expect(NodeListenerService.record(fromManufacturerData: data) == record)
    }

    @Test("missing or foreign manufacturer data is ignored")
    func ignores() {
        #expect(NodeListenerService.record(fromManufacturerData: nil) == nil)
        #expect(NodeListenerService.record(fromManufacturerData: Data([0x4C, 0x00, 0x02, 0x15])) == nil)
    }
}

@MainActor
@Suite("Simulator replay")
struct SimulatorReplayTests {
    @Test("the replay scanner reports the sample SOS as heard directly when it starts")
    func scannerReportsSample() {
        let scanner = ReplayScanner()
        var reports: [PacketReport] = []
        scanner.onReport = { reports.append($0) }
        scanner.start(relayOnly: false)
        #expect(reports.map(\.packet) == [MockRadioData.activePacket])
        #expect(reports.first?.via == .direct)
    }

    @Test("a medic wired to the replay scanner and nodes sees a located SOS")
    func medicSeesLocation() {
        let nodes = MockNodeListener()
        let coordinator = AppCoordinator(
            beacon: MockBeacon(), relay: MockRelay(), scanner: ReplayScanner(), uwb: MockUWB(),
            watch: MockWatchSync(), notifier: MockNotifier(), nodes: nodes,
            defaults: UserDefaults(suiteName: UUID().uuidString)!
        )
        coordinator.select(role: .medic)
        DemoReplay(venue: .active, victim: ReplayNodeListener.defaultVictim).records(at: 0).forEach { nodes.onRecord?($0) }
        #expect(coordinator.location?.sosID == MockRadioData.activePacket.sosID)
        #expect(coordinator.location?.estimate != nil)
    }
}
