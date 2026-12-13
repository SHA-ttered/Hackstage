import CoreBluetooth
import Foundation
import Testing
import UserNotifications
@testable import ShatterDemo

@MainActor
@Suite("SOSBeaconService helpers")
struct BeaconServiceHelperTests {
    private let packet = SOSPacket(sosID: 0xC0FFEE, status: .active, timestamp: 5, originZone: 2)

    @Test("makeService builds the primary SOS_ORIGIN service")
    func serviceIdentity() {
        let service = SOSBeaconService.makeService()
        #expect(service.uuid == CBUUID(string: GATTProfile.sosOriginService))
        #expect(service.isPrimary)
    }

    @Test("makeService exposes three characteristics with the right properties")
    func characteristics() {
        let characteristics = SOSBeaconService.makeService().characteristics ?? []
        #expect(characteristics.count == 3)

        func properties(_ uuid: String) -> CBCharacteristicProperties? {
            characteristics.first { $0.uuid == CBUUID(string: uuid) }?.properties
        }
        #expect(properties(GATTProfile.packetCharacteristic) == [.read, .notify])
        #expect(properties(GATTProfile.niTokenCharacteristic) == [.read, .notify])
        #expect(properties(GATTProfile.medicTokenCharacteristic) == .write)
    }

    @Test("readValue serves the encoded packet")
    func readPacket() {
        let value = SOSBeaconService.readValue(for: GATTProfile.packetCharacteristic, packet: packet, token: Data([1]))
        #expect(value == packet.encoded())
        #expect(value?.count == 16)
    }

    @Test("readValue serves the attendee token")
    func readToken() {
        let token = Data([1, 2, 3])
        #expect(SOSBeaconService.readValue(for: GATTProfile.niTokenCharacteristic, packet: packet, token: token) == token)
    }

    @Test("readValue is nil when the backing value is missing")
    func readMissing() {
        #expect(SOSBeaconService.readValue(for: GATTProfile.packetCharacteristic, packet: nil, token: Data([1])) == nil)
        #expect(SOSBeaconService.readValue(for: GATTProfile.niTokenCharacteristic, packet: packet, token: nil) == nil)
    }

    @Test("readValue is nil for the write-only medic token and unknown characteristics")
    func readOther() {
        #expect(SOSBeaconService.readValue(for: GATTProfile.medicTokenCharacteristic, packet: packet, token: Data([1])) == nil)
        #expect(SOSBeaconService.readValue(for: "FFFF", packet: packet, token: Data([1])) == nil)
    }

    @Test("cancel linger is 30 seconds")
    func linger() {
        #expect(SOSBeaconService.cancelLinger == 30)
    }
}

@MainActor
@Suite("StewardRelayService helpers")
struct StewardRelayHelperTests {
    private func packet(hop: UInt8 = 0, status: SOSPacketStatus = .active, timestamp: UInt32 = 10,
                        finderZone: UInt8 = 0, finderRSSI: Int8 = 0) -> SOSPacket {
        SOSPacket(sosID: 1, status: status, timestamp: timestamp, originZone: 2, hopCount: hop,
                  finderZone: finderZone, finderRSSI: finderRSSI)
    }

    @Test("a packet from the origin service is stamped with this Steward's zone and RSSI")
    func originIsStamped() {
        let result = StewardRelayService.relayed(
            packet(), fromService: GATTProfile.sosOriginService, rssi: -58, zone: 3, seen: [:])
        #expect(result?.hopCount == 1)
        #expect(result?.finderZone == 3)
        #expect(result?.finderRSSI == -58)
    }

    @Test("a packet from the relay service only gets hop + 1")
    func relayOnlyHops() {
        let incoming = packet(hop: 1, finderZone: 2, finderRSSI: -62)
        let result = StewardRelayService.relayed(
            incoming, fromService: GATTProfile.sosRelayService, rssi: -40, zone: 5, seen: [:])
        #expect(result?.hopCount == 2)
        #expect(result?.finderZone == 2)
        #expect(result?.finderRSSI == -62)
    }

    @Test("returns nil when the packet was already relayed")
    func nilWhenSeen() {
        let seen = [UInt32(1): packet()]
        #expect(StewardRelayService.relayed(
            packet(), fromService: GATTProfile.sosOriginService, rssi: -58, zone: 3, seen: seen) == nil)
    }

    @Test("returns nil at max hops")
    func nilAtMaxHops() {
        #expect(StewardRelayService.relayed(
            packet(hop: 4, finderZone: 2), fromService: GATTProfile.sosRelayService, rssi: -58, zone: 3, seen: [:]) == nil)
    }

    @Test("a cancel replaces a seen active packet")
    func cancelPropagates() {
        let seen = [UInt32(1): packet(status: .active, timestamp: 50)]
        let result = StewardRelayService.relayed(
            packet(status: .cancelled, timestamp: 40), fromService: GATTProfile.sosOriginService,
            rssi: -58, zone: 3, seen: seen)
        #expect(result?.status == .cancelled)
        #expect(result?.hopCount == 1)
    }

    @Test("backoff maps the unit range to 0...maxBackoff", arguments: [
        (0.0, 0.0), (0.5, 0.25), (1.0, 0.5), (0.2, 0.1),
    ])
    func backoff(unit: Double, expected: Double) {
        #expect(abs(StewardRelayService.backoff(unit: unit) - expected) < 1e-9)
        #expect(StewardRelayService.maxBackoff == 0.5)
    }
}

@MainActor
@Suite("MedicScannerService helpers")
struct MedicScannerHelperTests {
    private let packet = SOSPacket(sosID: 9, status: .active, timestamp: 5, originZone: 2,
                                   hopCount: 1, finderZone: 3, finderRSSI: -60)
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("relay-only and not finding scans only the relay service")
    func relayOnly() {
        #expect(MedicScannerService.scanServices(relayOnly: true, finding: false) == [GATTProfile.sosRelayService])
    }

    @Test("every other combination scans relay then origin", arguments: [
        (true, true), (false, false), (false, true),
    ])
    func both(relayOnly: Bool, finding: Bool) {
        #expect(MedicScannerService.scanServices(relayOnly: relayOnly, finding: finding)
                == [GATTProfile.sosRelayService, GATTProfile.sosOriginService])
    }

    @Test("a relay service read becomes a relay report named after the peer")
    func relayReport() {
        let report = MedicScannerService.report(
            from: packet.encoded(), service: GATTProfile.sosRelayService, peerName: "Steward 3", rssi: -61, at: date)
        #expect(report == PacketReport(packet: packet, via: .relay(stewardName: "Steward 3"), rssi: -61, receivedAt: date))
    }

    @Test("an origin service read becomes a direct report")
    func directReport() {
        let report = MedicScannerService.report(
            from: packet.encoded(), service: GATTProfile.sosOriginService, peerName: "iPhone", rssi: -70, at: date)
        #expect(report == PacketReport(packet: packet, via: .direct, rssi: -70, receivedAt: date))
    }

    @Test("an unknown service yields no report")
    func unknownService() {
        #expect(MedicScannerService.report(
            from: packet.encoded(), service: "FFFF", peerName: "x", rssi: -70, at: date) == nil)
    }

    @Test("undecodable data yields no report", arguments: [Data(), Data([1, 2, 3]), Data(repeating: 0xFF, count: 16)])
    func badData(data: Data) {
        #expect(MedicScannerService.report(
            from: data, service: GATTProfile.sosOriginService, peerName: "x", rssi: -70, at: date) == nil)
    }

    @Test("Find follows any origin beacon when no SOS is targeted, else only the targeted one", arguments: [
        (nil, nil, true), (UInt32(9), nil, true),
        (nil, UInt32(9), false), (UInt32(8), UInt32(9), false), (UInt32(9), UInt32(9), true),
    ] as [(UInt32?, UInt32?, Bool)])
    func followsInFind(known: UInt32?, target: UInt32?, expected: Bool) {
        #expect(MedicScannerService.followsInFind(knownSOSID: known, target: target) == expected)
    }

    @Test("token swap happens at or above -85 dBm smoothed (warm)", arguments: [
        (nil, false), (-85.0, true), (-84.9, true), (-60.0, true), (-85.1, false), (-95.0, false),
    ] as [(Double?, Bool)])
    func shouldSwap(rssi: Double?, expected: Bool) {
        #expect(MedicScannerService.shouldSwapTokens(smoothedRSSI: rssi) == expected)
        #expect(MedicScannerService.tokenSwapRSSI == -85)
    }

    @Test("a token swap that didn't complete is retried after 3 s, not before", arguments: [
        (nil, 0.0, true), (Optional(0.0), 1.0, false), (Optional(0.0), 2.9, false),
        (Optional(0.0), 3.0, true), (Optional(0.0), 10.0, true),
    ] as [(Double?, Double, Bool)])
    func swapRetry(lastAttempt: Double?, now: Double, expected: Bool) {
        let base = Date(timeIntervalSince1970: 1_000)
        #expect(MedicScannerService.canRetrySwap(
            lastAttempt: lastAttempt.map { base.addingTimeInterval($0) },
            now: base.addingTimeInterval(now)
        ) == expected)
    }

    @Test("after the swap, the followed SOS phone's UWB token is read again with the packet")
    func refreshReads() {
        let origin = CBUUID(string: GATTProfile.sosOriginService)
        let packet = CBUUID(string: GATTProfile.packetCharacteristic)
        let token = CBUUID(string: GATTProfile.niTokenCharacteristic)
        #expect(MedicScannerService.readCharacteristics(for: origin) == [packet])
        #expect(MedicScannerService.readCharacteristics(for: origin, refreshingToken: true) == [packet, token])
        #expect(MedicScannerService.readCharacteristics(for: CBUUID(string: GATTProfile.sosRelayService), refreshingToken: true)
                == [packet])
    }

    @Test("a planned read the peripheral does not have is dropped, so the connection does not wait for it")
    func missingCharacteristic() {
        let packet = CBUUID(string: GATTProfile.packetCharacteristic)
        let token = CBUUID(string: GATTProfile.niTokenCharacteristic)
        #expect(BLEPacketReader.remainingReads(wanted: [packet, token], discovered: [packet]) == [packet])
    }

    @Test("only a new, non-empty attendee token restarts UWB", arguments: [
        (Data([1, 2]), nil, true), (Data([1, 2]), Data([1, 2]), false),
        (Data([3, 4]), Data([1, 2]), true), (Data(), nil, false),
    ] as [(Data, Data?, Bool)])
    func newToken(value: Data, delivered: Data?, expected: Bool) {
        #expect(MedicScannerService.isNewAttendeeToken(value, delivered: delivered) == expected)
    }
}

@MainActor
@Suite("WatchSyncService helpers")
struct WatchSyncHelperTests {
    @Test("reachable watch gets a live message, otherwise the message is queued")
    func route() {
        #expect(WatchSyncService.route(isReachable: true) == .liveMessage)
        #expect(WatchSyncService.route(isReachable: false) == .queued)
    }
}

@MainActor
@Suite("LocalNotificationService helpers")
struct NotificationHelperTests {
    @Test("the medic-nearby request has the documented content")
    func request() {
        let request = LocalNotificationService.makeMedicNearbyRequest()
        #expect(request.identifier == LocalNotificationService.medicNearbyIdentifier)
        #expect(request.identifier == "medic-nearby")
        #expect(request.content.title == "Medic is close")
        #expect(request.content.body == "Tap so they can find you.")
        #expect(request.content.interruptionLevel == .active)
        #expect(request.content.sound == UNNotificationSound.default)
    }

    @Test("the request fires immediately (no trigger)")
    func noTrigger() {
        #expect(LocalNotificationService.makeMedicNearbyRequest().trigger == nil)
    }
}

@MainActor
@Suite("UWBFinderService helpers")
struct UWBHelperTests {
    @Test("isValidToken rejects garbage", arguments: [Data(), Data("garbage".utf8), Data([0, 1, 2, 3])])
    func rejectsGarbage(data: Data) {
        #expect(!UWBFinderService.isValidToken(data))
    }

    @Test("isValidToken rejects a validly archived non-token object")
    func rejectsOtherArchive() throws {
        let data = try NSKeyedArchiver.archivedData(withRootObject: "hello" as NSString, requiringSecureCoding: true)
        #expect(!UWBFinderService.isValidToken(data))
    }
}

@MainActor
@Suite("UWBFinderService run rule")
struct UWBRunRuleTests {
    private let token = Data([1, 2, 3])

    @Test("skips a run only while the live session is ranging with the same peer token")
    func skipsSameTokenWhileRanging() {
        #expect(UWBFinderService.shouldSkipRun(peerToken: token, runningPeerToken: token, hasSession: true, isRanging: true))
    }

    @Test("runs again once ranging stopped (peer lost, suspended), even with the same token")
    func rerunsAfterRangingStopped() {
        #expect(!UWBFinderService.shouldSkipRun(peerToken: token, runningPeerToken: token, hasSession: true, isRanging: false))
    }

    @Test("runs with a new peer token or without a session")
    func runsWithNewTokenOrNoSession() {
        #expect(!UWBFinderService.shouldSkipRun(peerToken: Data([9]), runningPeerToken: token, hasSession: true, isRanging: true))
        #expect(!UWBFinderService.shouldSkipRun(peerToken: token, runningPeerToken: token, hasSession: false, isRanging: true))
        #expect(!UWBFinderService.shouldSkipRun(peerToken: token, runningPeerToken: nil, hasSession: true, isRanging: false))
    }
}
