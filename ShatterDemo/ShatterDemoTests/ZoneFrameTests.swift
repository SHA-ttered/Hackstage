import Foundation
import Testing
@testable import ShatterDemo

private func data(hex: String) -> Data {
    let digits = Array(hex.filter { !$0.isWhitespace })
    return Data(stride(from: 0, to: digits.count, by: 2).map { UInt8(String(digits[$0...$0 + 1]), radix: 16)! })
}

/// Golden vector shared with firmware/shatter-node/test/golden_vectors.md and test/test_zone_frame.
private enum Golden {
    /// Beacon from anchor 1, zone 4 (Bar), sequence 0x2A.
    static let beacon = "FFFF5A01 0101042A 02 000000000000000000000000000000"
}

@Suite("ZoneFrame")
struct ZoneFrameTests {
    private func golden(patching index: Int? = nil, to value: UInt8 = 0) -> Data {
        var bytes = [UInt8](data(hex: Golden.beacon))
        if let index { bytes[index] = value }
        return Data(bytes)
    }

    @Test("decodes the golden Beacon")
    func decodesGolden() throws {
        let frame = try ZoneFrame.decode(data(hex: Golden.beacon))
        #expect(frame.kind == .beacon)
        #expect(frame.anchorID == 1)
        #expect(frame.zoneID == 4)
        #expect(frame.sequence == 0x2A)
        #expect(frame.anchorKind == ListenerKind.anchor.rawValue)
    }

    @Test("encodes to the golden bytes (round trip)")
    func encodesGolden() throws {
        let frame = ZoneFrame(kind: .beacon, anchorID: 1, zoneID: 4, sequence: 0x2A, anchorKind: ListenerKind.anchor.rawValue)
        #expect(frame.encoded() == data(hex: Golden.beacon))
        #expect(try ZoneFrame.decode(frame.encoded()) == frame)
    }

    @Test("the golden bytes are 24 long and a NodeAdvertisement (21 bytes, magic 0x53) refuses them")
    func isNotANodeAdvertisement() {
        #expect(data(hex: Golden.beacon).count == ZoneFrame.byteCount)
        #expect(throws: NodeAdvertisementError.invalidLength(24)) { try NodeAdvertisement.decode(golden()) }
        #expect(throws: NodeAdvertisementError.badMagic(0x5A)) { try NodeAdvertisement.decode(golden().prefix(21)) }
    }

    @Test("the old 0x53 frame is rejected as a ZoneFrame, so mixed scan responses are harmless")
    func rejectsObservationMagic() {
        #expect(throws: ZoneFrameError.badMagic(0x53)) { try ZoneFrame.decode(golden(patching: 2, to: 0x53)) }
    }

    @Test("rejects a wrong length, company, version, kind and zone")
    func rejectsBadFrames() {
        #expect(throws: ZoneFrameError.invalidLength(0)) { try ZoneFrame.decode(Data()) }
        #expect(throws: ZoneFrameError.invalidLength(23)) { try ZoneFrame.decode(golden().dropLast()) }
        #expect(throws: ZoneFrameError.invalidLength(25)) { try ZoneFrame.decode(golden() + Data([0])) }
        #expect(throws: ZoneFrameError.wrongCompany(0xFF00)) { try ZoneFrame.decode(golden(patching: 0, to: 0x00)) }
        #expect(throws: ZoneFrameError.unsupportedVersion(2)) { try ZoneFrame.decode(golden(patching: 3, to: 2)) }
        #expect(throws: ZoneFrameError.unknownKind(3)) { try ZoneFrame.decode(golden(patching: 4, to: 3)) }
        #expect(throws: ZoneFrameError.unknownZone(0)) { try ZoneFrame.decode(golden(patching: 6, to: 0)) }
        #expect(throws: ZoneFrameError.unknownZone(6)) { try ZoneFrame.decode(golden(patching: 6, to: 6)) }
        #expect(throws: ZoneFrameError.unknownZone(255)) { try ZoneFrame.decode(golden(patching: 6, to: 255)) }
    }

    @Test("decodes a slice of a larger Data (startIndex is not 0)")
    func decodesSlice() throws {
        let padded = Data([0xAA, 0xBB]) + golden()
        #expect(try ZoneFrame.decode(padded.dropFirst(2)).zoneID == 4)
    }

    @Test("every catalog zone decodes")
    func everyZoneDecodes() throws {
        for zone in ZoneCatalog.standard.zones {
            let frame = ZoneFrame(kind: .beacon, anchorID: 9, zoneID: zone.id, sequence: 0, anchorKind: 2)
            #expect(try ZoneFrame.decode(frame.encoded()).zoneID == zone.id)
        }
    }
}
