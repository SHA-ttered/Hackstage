import Foundation
import Testing
@testable import ShatterDemo

private let now = Date(timeIntervalSince1970: 1_000_000)
private let ana = UserName("ANAA")!

@Suite("Station screen presentation")
struct StationScreenPresentationTests {
    @Test("counts other stations heard recently, never the own area")
    func otherStations() {
        let beats: [UInt8: Date] = [
            1: now.addingTimeInterval(-2), 2: now.addingTimeInterval(-3), 3: now.addingTimeInterval(-1),
            4: now.addingTimeInterval(-60),
        ]
        let line = StationConnectionPresentation(heartbeats: beats, ownZoneID: 3, now: now)
        #expect(line.text == "Connected to 2 stations")
        #expect(line.isConnected)
    }

    @Test("a station silent past the threshold is not counted; right at it still is")
    func threshold() {
        let atLimit = now.addingTimeInterval(-StationStatus.silentAfterSeconds)
        let past = now.addingTimeInterval(-StationStatus.silentAfterSeconds - 1)
        #expect(StationConnectionPresentation(heartbeats: [1: atLimit], ownZoneID: 3, now: now).isConnected)
        #expect(!StationConnectionPresentation(heartbeats: [1: past], ownZoneID: 3, now: now).isConnected)
    }

    @Test("no other station: orange line text")
    func none() {
        let line = StationConnectionPresentation(heartbeats: [3: now], ownZoneID: 3, now: now)
        #expect(line.text == "No other stations nearby")
        #expect(!line.isConnected)
    }

    @Test("zones outside the catalog and no own area are handled")
    func edge() {
        #expect(StationConnectionPresentation(heartbeats: [99: now], ownZoneID: nil, now: now).text == "No other stations nearby")
        #expect(StationConnectionPresentation(heartbeats: [1: now], ownZoneID: nil, now: now).text == "Connected to 1 station")
    }

    @Test("a heartbeat in the future counts as fresh")
    func future() {
        #expect(StationConnectionPresentation(heartbeats: [1: now.addingTimeInterval(30)], ownZoneID: 3, now: now).isConnected)
    }

    private func packet(zone: UInt8 = 2, cancelled: Bool = false) -> SOSPacket {
        let base = SOSPacket(sosID: 7, status: .active, timestamp: 100, originZone: zone)
        return cancelled ? base.cancelled(at: 200) : base
    }

    @Test("the SOS block names the person and their area")
    func sosBlockFull() {
        let block = StationSOSPresentation(packet: packet(), name: ana, checkInZoneID: 4, catalog: .standard)
        #expect(block.text == "SOS · ANAA · Bar")
        #expect(block.accessibilityLabel == "SOS. ANAA, at the Bar")
    }

    @Test("without a name it shows the area from the packet")
    func sosBlockNoName() {
        let block = StationSOSPresentation(packet: packet(zone: 2), name: nil, checkInZoneID: nil, catalog: .standard)
        #expect(block.text == "SOS · Pit B")
    }

    @Test("with nothing known it is just SOS")
    func sosBlockNothing() {
        let block = StationSOSPresentation(packet: packet(zone: 99), name: nil, checkInZoneID: nil, catalog: .standard)
        #expect(block.text == "SOS")
        #expect(block.accessibilityLabel == "SOS")
    }

    @Test("a name with an unknown area drops only the area")
    func sosBlockNameOnly() {
        let block = StationSOSPresentation(packet: packet(zone: 99), name: ana, checkInZoneID: 98, catalog: .standard)
        #expect(block.text == "SOS · ANAA")
    }

    @Test("only active packets are shown as SOS blocks")
    func activeOnly() {
        #expect(StationSOSPresentation.isShown(packet()))
        #expect(!StationSOSPresentation.isShown(packet(cancelled: true)))
    }
}
