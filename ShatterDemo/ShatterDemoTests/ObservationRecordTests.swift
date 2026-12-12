import Foundation
import Testing
@testable import ShatterDemo

private func data(hex: String) -> Data {
    let digits = Array(hex.filter { !$0.isWhitespace })
    let bytes = stride(from: 0, to: digits.count, by: 2).map {
        UInt8(String(digits[$0...$0 + 1]), radix: 16)!
    }
    return Data(bytes)
}

/// Golden vectors shared with firmware/shatter-node/test/golden_vectors.md.
private enum Golden {
    static let recordA = "443322110203C2040C0523001400FF04"
    static let recordB = "000000000107B5061400FFFFFFFFFF01"
    static let recordC = "EFBEADDE0301A60A05FFFFFFFFFFFE02"
    static let advertisementA = "FFFF53012A" + recordA
    static let listenerAB = "0102" + recordA + recordB

    static let parsedA = ObservationRecord(
        sosID: 0x1122_3344, listenerKind: .anchor, listenerID: 3, rssi: -62, rssiSpread: 4,
        sampleCount: 12, ageDeciseconds: 5, xDecimetres: 35, yDecimetres: 20,
        waypoint: ObservationRecord.waypointNotApplicable, flags: .positionValid
    )
    static let parsedB = ObservationRecord(
        sosID: 0, listenerKind: .steward, listenerID: 7, rssi: -75, rssiSpread: 6,
        sampleCount: 20, ageDeciseconds: 0, xDecimetres: ObservationRecord.positionUnknown,
        yDecimetres: ObservationRecord.positionUnknown,
        waypoint: ObservationRecord.waypointNotApplicable, flags: .heardViaOverflow
    )
    static let parsedC = ObservationRecord(
        sosID: 0xDEAD_BEEF, listenerKind: .drone, listenerID: 1, rssi: -90, rssiSpread: 10,
        sampleCount: 5, ageDeciseconds: 255, xDecimetres: ObservationRecord.positionUnknown,
        yDecimetres: ObservationRecord.positionUnknown,
        waypoint: ObservationRecord.waypointInTransit, flags: .calibrating
    )
}

@Suite("ObservationRecord")
struct ObservationRecordTests {
    @Test("is exactly 16 bytes")
    func byteCount() {
        #expect(ObservationRecord.byteCount == 16)
        #expect(Golden.parsedA.encoded().count == 16)
    }

    @Test("golden vectors encode to the documented bytes", arguments: [
        (Golden.parsedA, Golden.recordA), (Golden.parsedB, Golden.recordB), (Golden.parsedC, Golden.recordC),
    ])
    func goldenEncode(record: ObservationRecord, hex: String) {
        #expect(record.encoded() == data(hex: hex))
    }

    @Test("golden vectors decode to the documented fields", arguments: [
        (Golden.recordA, Golden.parsedA), (Golden.recordB, Golden.parsedB), (Golden.recordC, Golden.parsedC),
    ])
    func goldenDecode(hex: String, expected: ObservationRecord) throws {
        #expect(try ObservationRecord.decode(data(hex: hex)) == expected)
    }

    @Test("negative RSSI is stored as Int8 two's complement and survives a round trip")
    func negativeRSSI() throws {
        for rssi: Int8 in [-128, -90, -1, 0, 127] {
            var record = Golden.parsedA
            record = ObservationRecord(
                sosID: record.sosID, listenerKind: record.listenerKind, listenerID: record.listenerID,
                rssi: rssi, rssiSpread: record.rssiSpread, sampleCount: record.sampleCount,
                ageDeciseconds: record.ageDeciseconds, xDecimetres: record.xDecimetres,
                yDecimetres: record.yDecimetres, waypoint: record.waypoint, flags: record.flags
            )
            let bytes = [UInt8](record.encoded())
            #expect(bytes[6] == UInt8(bitPattern: rssi))
            #expect(try ObservationRecord.decode(record.encoded()).rssi == rssi)
        }
    }

    @Test("rejects data that is not 16 bytes", arguments: [0, 1, 15, 17, 32])
    func invalidLength(count: Int) {
        #expect(throws: ObservationRecordError.invalidLength(count)) {
            try ObservationRecord.decode(Data(repeating: 0, count: count))
        }
    }

    @Test("rejects an unknown listener kind", arguments: [UInt8(0), 4, 255])
    func invalidKind(raw: UInt8) {
        var bytes = [UInt8](data(hex: Golden.recordA))
        bytes[4] = raw
        #expect(throws: ObservationRecordError.invalidListenerKind(raw)) {
            try ObservationRecord.decode(Data(bytes))
        }
    }

    @Test("0xFFFF means position unknown and waypoint 0xFE means in transit")
    func sentinelSemantics() {
        #expect(!Golden.parsedA.hasUnknownPosition)
        #expect(Golden.parsedB.hasUnknownPosition)
        #expect(Golden.parsedC.isInTransit)
        #expect(!Golden.parsedA.isInTransit)
        #expect(ObservationRecord.positionUnknown == 0xFFFF)
        #expect(ObservationRecord.waypointInTransit == 0xFE)
        #expect(ObservationRecord.waypointNotApplicable == 0xFF)
    }

    @Test("flag bits map to bit0 overflow, bit1 calibrating, bit2 positionValid")
    func flags() {
        #expect(ObservationFlags.heardViaOverflow.rawValue == 0b001)
        #expect(ObservationFlags.calibrating.rawValue == 0b010)
        #expect(ObservationFlags.positionValid.rawValue == 0b100)
        #expect(Golden.parsedA.flags.contains(.positionValid))
        #expect(!Golden.parsedA.flags.contains(.heardViaOverflow))
        #expect(Golden.parsedB.flags.contains(.heardViaOverflow))
        #expect(Golden.parsedC.flags.contains(.calibrating))
    }

    @Test("age in seconds is deciseconds / 10")
    func ageSeconds() {
        #expect(Golden.parsedA.ageSeconds == 0.5)
        #expect(Golden.parsedC.ageSeconds == 25.5)
    }

    @Test("position helper converts decimetres to metres")
    func explicitPosition() {
        #expect(Golden.parsedA.explicitPosition == Point2D(x: 3.5, y: 2.0))
        #expect(Golden.parsedB.explicitPosition == nil)
    }
}

@Suite("NodeAdvertisement")
struct NodeAdvertisementTests {
    @Test("golden advertisement decodes to seq 42 plus record A")
    func goldenDecode() throws {
        let advertisement = try NodeAdvertisement.decode(data(hex: Golden.advertisementA))
        #expect(advertisement.sequence == 0x2A)
        #expect(advertisement.record == Golden.parsedA)
    }

    @Test("encodes to the golden bytes and is 21 bytes long")
    func goldenEncode() {
        let encoded = NodeAdvertisement(sequence: 0x2A, record: Golden.parsedA).encoded()
        #expect(encoded == data(hex: Golden.advertisementA))
        #expect(encoded.count == NodeAdvertisement.byteCount)
        #expect(NodeAdvertisement.byteCount == 21)
    }

    @Test("rejects the wrong company ID")
    func wrongCompany() {
        var bytes = [UInt8](data(hex: Golden.advertisementA))
        bytes[0] = 0x4C
        bytes[1] = 0x00
        #expect(throws: NodeAdvertisementError.wrongCompany(0x004C)) {
            try NodeAdvertisement.decode(Data(bytes))
        }
    }

    @Test("rejects a bad magic byte")
    func badMagic() {
        var bytes = [UInt8](data(hex: Golden.advertisementA))
        bytes[2] = 0x54
        #expect(throws: NodeAdvertisementError.badMagic(0x54)) {
            try NodeAdvertisement.decode(Data(bytes))
        }
    }

    @Test("rejects an unsupported protocol version")
    func unsupportedVersion() {
        var bytes = [UInt8](data(hex: Golden.advertisementA))
        bytes[3] = 2
        #expect(throws: NodeAdvertisementError.unsupportedVersion(2)) {
            try NodeAdvertisement.decode(Data(bytes))
        }
    }

    @Test("rejects the wrong length", arguments: [0, 2, 20, 22])
    func badLength(count: Int) {
        #expect(throws: NodeAdvertisementError.invalidLength(count)) {
            try NodeAdvertisement.decode(Data(repeating: 0xFF, count: count))
        }
    }

    @Test("propagates an invalid listener kind inside the record")
    func badRecord() {
        var bytes = [UInt8](data(hex: Golden.advertisementA))
        bytes[5 + 4] = 9
        #expect(throws: NodeAdvertisementError.invalidRecord(.invalidListenerKind(9))) {
            try NodeAdvertisement.decode(Data(bytes))
        }
    }
}

@Suite("ObservationList")
struct ObservationListTests {
    @Test("golden list decodes to records A and B")
    func goldenDecode() throws {
        let list = try ObservationList.decode(data(hex: Golden.listenerAB))
        #expect(list.records == [Golden.parsedA, Golden.parsedB])
    }

    @Test("encodes to the golden bytes")
    func goldenEncode() throws {
        let list = try ObservationList(records: [Golden.parsedA, Golden.parsedB])
        #expect(list.encoded() == data(hex: Golden.listenerAB))
    }

    @Test("empty list round trips as two bytes")
    func emptyList() throws {
        let list = try ObservationList(records: [])
        #expect(list.encoded() == Data([1, 0]))
        #expect(try ObservationList.decode(list.encoded()).records.isEmpty)
    }

    @Test("max of 8 records is accepted, 9 is rejected")
    func maxRecords() throws {
        let eight = Array(repeating: Golden.parsedA, count: 8)
        let list = try ObservationList(records: eight)
        #expect(list.encoded().count == 2 + 8 * 16)
        #expect(try ObservationList.decode(list.encoded()).records.count == 8)
        #expect(throws: ObservationListError.tooManyRecords(9)) {
            try ObservationList(records: eight + [Golden.parsedA])
        }
    }

    @Test("rejects an unsupported version")
    func unsupportedVersion() {
        #expect(throws: ObservationListError.unsupportedVersion(2)) {
            try ObservationList.decode(Data([2, 0]))
        }
    }

    @Test("rejects a count above 8 and a length that disagrees with the count")
    func badCountAndLength() {
        #expect(throws: ObservationListError.tooManyRecords(9)) {
            try ObservationList.decode(Data([1, 9]))
        }
        #expect(throws: ObservationListError.invalidLength(2 + 16)) {
            try ObservationList.decode(Data([1, 2]) + Data(repeating: 0, count: 16))
        }
        #expect(throws: ObservationListError.invalidLength(1)) {
            try ObservationList.decode(Data([1]))
        }
        #expect(throws: ObservationListError.invalidLength(0)) {
            try ObservationList.decode(Data())
        }
    }

    @Test("propagates an invalid listener kind inside a record")
    func badRecord() {
        var bytes = [UInt8](data(hex: Golden.listenerAB))
        bytes[2 + 4] = 0
        #expect(throws: ObservationListError.invalidRecord(.invalidListenerKind(0))) {
            try ObservationList.decode(Data(bytes))
        }
    }
}

@Suite("GATTProfile node UUIDs")
struct GATTProfileNodeTests {
    @Test("all UUIDs are valid and unique")
    func uuidsValidAndUnique() {
        let parsed = GATTProfile.allUUIDs.compactMap { UUID(uuidString: $0) }
        #expect(parsed.count == GATTProfile.allUUIDs.count)
        #expect(Set(parsed).count == GATTProfile.allUUIDs.count)
    }

    @Test("node service and observations characteristic are exposed")
    func nodeUUIDs() {
        #expect(GATTProfile.sosNodeService == "6E5A0003-5C7B-4D2A-9E61-3A8F0B2C4D10")
        #expect(GATTProfile.observationsCharacteristic == "6E5A0104-5C7B-4D2A-9E61-3A8F0B2C4D10")
        #expect(GATTProfile.allUUIDs.contains(GATTProfile.sosNodeService))
        #expect(GATTProfile.allUUIDs.contains(GATTProfile.observationsCharacteristic))
        #expect(GATTProfile.nodeManufacturerID == 0xFFFF)
    }
}
