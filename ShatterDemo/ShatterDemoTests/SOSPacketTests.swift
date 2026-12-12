import Foundation
import Testing
@testable import ShatterDemo

@Suite("SOSPacket")
struct SOSPacketTests {
    private func sample(
        sosID: UInt32 = 0x1122_3344,
        status: SOSPacketStatus = .active,
        timestamp: UInt32 = 0x0102_0304,
        originZone: UInt8 = 2,
        hopCount: UInt8 = 1,
        finderZone: UInt8 = 3,
        finderRSSI: Int8 = -62,
        version: UInt8 = SOSPacket.currentVersion
    ) -> SOSPacket {
        SOSPacket(
            sosID: sosID, status: status, timestamp: timestamp, originZone: originZone,
            hopCount: hopCount, finderZone: finderZone, finderRSSI: finderRSSI, version: version
        )
    }

    // MARK: encoding

    @Test("encodes to exactly 16 bytes")
    func encodedLengthIsSixteen() {
        #expect(sample().encoded().count == SOSPacket.byteCount)
        #expect(SOSPacket.byteCount == 16)
    }

    @Test("writes every field at its documented offset, little-endian")
    func encodedByteLayout() {
        let bytes = [UInt8](sample().encoded())

        #expect(bytes.count == 16)
        guard bytes.count == 16 else { return }
        #expect(Array(bytes[0...3]) == [0x44, 0x33, 0x22, 0x11])   // sosID
        #expect(bytes[4] == 1)                                       // status active
        #expect(Array(bytes[5...8]) == [0x04, 0x03, 0x02, 0x01])   // timestamp
        #expect(bytes[9] == 2)                                       // originZone
        #expect(bytes[10] == 1)                                      // hopCount
        #expect(bytes[11] == 3)                                      // finderZone
        #expect(bytes[12] == UInt8(bitPattern: -62))                 // finderRSSI
        #expect(bytes[13] == 1)                                      // version
        #expect(Array(bytes[14...15]) == [0, 0])                     // reserved
    }

    @Test("cancelled status is byte value 2")
    func cancelledStatusByte() {
        let bytes = [UInt8](sample(status: .cancelled).encoded())
        #expect(bytes.count == 16)
        guard bytes.count == 16 else { return }
        #expect(bytes[4] == 2)
    }

    @Test("default optional fields encode as an unstamped packet")
    func unstampedDefaultsEncode() {
        let packet = SOSPacket(sosID: 1, status: .active, timestamp: 0, originZone: 4)
        let bytes = [UInt8](packet.encoded())
        #expect(bytes.count == 16)
        guard bytes.count == 16 else { return }
        #expect(bytes[10] == 0)
        #expect(bytes[11] == SOSPacket.emptyZone)
        #expect(bytes[12] == 0)
    }

    @Test("max sosID and timestamp values survive the little-endian layout")
    func extremeValuesRoundTrip() throws {
        let packet = sample(sosID: .max, timestamp: .max)
        let decoded = try SOSPacket.decode(packet.encoded())
        #expect(decoded == packet)
    }

    // MARK: decoding

    @Test("decode(encoded()) returns an equal packet")
    func roundTrip() throws {
        let packet = sample()
        let decoded = try SOSPacket.decode(packet.encoded())
        #expect(decoded == packet)
    }

    @Test("negative RSSI survives a round trip")
    func negativeRSSIRoundTrip() throws {
        for rssi: Int8 in [-128, -90, -1, 0, 127] {
            let decoded = try SOSPacket.decode(sample(finderRSSI: rssi).encoded())
            #expect(decoded.finderRSSI == rssi)
        }
    }

    @Test("rejects data that is not 16 bytes", arguments: [0, 1, 15, 17, 32])
    func invalidLength(count: Int) {
        let data = Data(repeating: 0, count: count)
        #expect(throws: SOSPacketError.invalidLength(count)) {
            try SOSPacket.decode(data)
        }
    }

    @Test("rejects an unsupported version")
    func unsupportedVersion() {
        var bytes = [UInt8](sample().encoded())
        #expect(bytes.count == 16)
        guard bytes.count == 16 else { return }
        bytes[13] = 9
        #expect(throws: SOSPacketError.unsupportedVersion(9)) {
            try SOSPacket.decode(Data(bytes))
        }
    }

    @Test("rejects an unknown status byte", arguments: [UInt8(0), 3, 255])
    func invalidStatus(raw: UInt8) {
        var bytes = [UInt8](sample().encoded())
        #expect(bytes.count == 16)
        guard bytes.count == 16 else { return }
        bytes[4] = raw
        #expect(throws: SOSPacketError.invalidStatus(raw)) {
            try SOSPacket.decode(Data(bytes))
        }
    }

    // MARK: cancelled(at:)

    @Test("cancelled(at:) changes only status and timestamp")
    func cancelledChangesOnlyStatusAndTimestamp() {
        let original = sample(status: .active, timestamp: 100)

        let cancelled = original.cancelled(at: 250)

        #expect(cancelled.status == .cancelled)
        #expect(cancelled.timestamp == 250)
        #expect(cancelled.sosID == original.sosID)
        #expect(cancelled.originZone == original.originZone)
        #expect(cancelled.hopCount == original.hopCount)
        #expect(cancelled.finderZone == original.finderZone)
        #expect(cancelled.finderRSSI == original.finderRSSI)
        #expect(cancelled.version == original.version)
    }

    @Test("cancelled(at:) does not mutate the original")
    func cancelledLeavesOriginalUntouched() {
        let original = sample(status: .active, timestamp: 100)
        _ = original.cancelled(at: 250)
        #expect(original.status == .active)
        #expect(original.timestamp == 100)
    }

    // MARK: timestamp(for:)

    @Test("timestamp(for:) maps the epoch to 0")
    func timestampAtEpoch() {
        #expect(SOSPacket.timestamp(for: SOSPacket.epoch) == 0)
    }

    @Test("timestamp(for:) counts whole seconds after the epoch")
    func timestampAfterEpoch() {
        #expect(SOSPacket.timestamp(for: SOSPacket.epoch.addingTimeInterval(3600)) == 3600)
        #expect(SOSPacket.timestamp(for: SOSPacket.epoch.addingTimeInterval(59.9)) == 59)
    }

    @Test("timestamp(for:) clamps dates before the epoch to 0")
    func timestampBeforeEpoch() {
        #expect(SOSPacket.timestamp(for: SOSPacket.epoch.addingTimeInterval(-1)) == 0)
        #expect(SOSPacket.timestamp(for: .distantPast) == 0)
    }

    @Test("epoch is 2026-01-01T00:00:00Z")
    func epochConstant() {
        #expect(SOSPacket.epoch.timeIntervalSince1970 == 1_767_225_600)
    }

    // MARK: isStamped

    @Test("isStamped is false until a Steward stamps a zone")
    func isStampedFalseWhenZoneEmpty() {
        let packet = SOSPacket(sosID: 1, status: .active, timestamp: 0, originZone: 2)
        #expect(packet.isStamped == false)
    }

    @Test("isStamped is true once finderZone is set")
    func isStampedTrueWhenZoneSet() {
        #expect(sample(finderZone: 3).isStamped)
    }
}
