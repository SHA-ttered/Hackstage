import Foundation
import Testing
@testable import ShatterDemo

/// Golden vectors shared with firmware/shatter-node/test/golden_vectors.md and test/test_checkin.
@Suite("CheckInRecord golden bytes")
struct CheckInRecordTests {
    private static let recordBytes: [UInt8] = [
        0x41, 0x4E, 0x4E, 0x41, 0x04, 0x10, 0x0E, 0x00, 0x00, 0xEE, 0xFF, 0xC0, 0x00, 0x02, 0x01, 0x00,
    ]
    private static let frameBytes: [UInt8] = [0xFF, 0xFF, 0x5A, 0x01, 0x02, 0x01, 0x04, 0x2A] + recordBytes

    @Test("ANNA, Bar, 3600 s, SOS 0xC0FFEE, hop 2, anchor 1 encodes to the golden record and the kind-2 frame")
    func goldenBytes() throws {
        let record = CheckInRecord(
            name: UserName("ANNA")!, zoneID: 4, seconds: 3600, sosID: 0xC0FFEE, hopCount: 2, anchorID: 1
        )
        #expect(record.encoded() == Data(Self.recordBytes))
        #expect(try CheckInRecord.decode(Data(Self.recordBytes)) == record)
        let frame = ZoneFrame(kind: .checkIn, anchorID: 1, zoneID: 4, sequence: 0x2A, checkIn: record)
        #expect(frame.encoded() == Data(Self.frameBytes))
        #expect(try ZoneFrame.decode(Data(Self.frameBytes)) == frame)
    }
}
