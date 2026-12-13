import Foundation

enum CheckInRecordError: Error, Equatable {
    case invalidLength(Int)
    case invalidName
    case unknownZone(UInt8)
    case tooManyHops(UInt8)
}

/// A check-in on the wire (16 bytes, little-endian), shared with the ESP32 table
/// (`firmware/shatter-node/lib/shatter_proto/src/shatter_checkin.c`, golden bytes in `test/golden_vectors.md`):
/// `[0-3]` name A-Z · `[4]` zoneID (1...5) · `[5-8]` seconds since `SOSPacket.epoch` · `[9-12]` sosID or 0 ·
/// `[13]` hopCount (< 8) · `[14]` anchorID first checked in at · `[15]` 0.
struct CheckInRecord: Equatable, Sendable {
    static let byteCount = 16
    /// A record that has travelled this many hops is dropped.
    static let maxHops: UInt8 = 8

    let name: UserName
    let zoneID: UInt8
    /// Whole seconds since `SOSPacket.epoch`.
    let seconds: UInt32
    /// The sender's active SOS, or 0.
    let sosID: UInt32
    let hopCount: UInt8
    let anchorID: UInt8

    init(name: UserName, zoneID: UInt8, seconds: UInt32, sosID: UInt32 = 0, hopCount: UInt8 = 0, anchorID: UInt8 = 0) {
        self.name = name
        self.zoneID = zoneID
        self.seconds = seconds
        self.sosID = sosID
        self.hopCount = hopCount
        self.anchorID = anchorID
    }

    init(_ checkIn: CheckIn, sosID: UInt32 = 0, hopCount: UInt8 = 0, anchorID: UInt8 = 0) {
        self.init(
            name: checkIn.name, zoneID: checkIn.zoneID, seconds: SOSPacket.timestamp(for: checkIn.time),
            sosID: sosID, hopCount: hopCount, anchorID: anchorID
        )
    }

    var checkIn: CheckIn {
        CheckIn(name: name, zoneID: zoneID, time: SOSPacket.epoch.addingTimeInterval(TimeInterval(seconds)))
    }

    func encoded() -> Data {
        var bytes = name.bytes + [zoneID]
        bytes += Self.littleEndian(seconds) + Self.littleEndian(sosID)
        bytes += [hopCount, anchorID, 0]
        return Data(bytes)
    }

    static func decode(_ data: Data) throws -> CheckInRecord {
        let b = [UInt8](data)
        guard b.count == byteCount else { throw CheckInRecordError.invalidLength(b.count) }
        guard let name = UserName(bytes: Array(b[0..<4])) else { throw CheckInRecordError.invalidName }
        guard ZoneCatalog.standard.zone(id: b[4]) != nil else { throw CheckInRecordError.unknownZone(b[4]) }
        guard b[13] < maxHops else { throw CheckInRecordError.tooManyHops(b[13]) }
        return CheckInRecord(
            name: name, zoneID: b[4], seconds: readUInt32(b, at: 5), sosID: readUInt32(b, at: 9),
            hopCount: b[13], anchorID: b[14]
        )
    }

    private static func littleEndian(_ value: UInt32) -> [UInt8] {
        (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[offset + $1]) << (8 * $1) }
    }
}

/// Drops a record that is not newer than the last one seen for that name, before the coordinator is
/// touched (the ESP32s repeat every record every few seconds). Newer = later time, then higher zone.
struct CheckInDedupe: Equatable, Sendable {
    private let seen: [UserName: CheckIn]

    init() {
        seen = [:]
    }

    private init(seen: [UserName: CheckIn]) {
        self.seen = seen
    }

    func admitting(_ record: CheckInRecord) -> (dedupe: CheckInDedupe, admitted: Bool) {
        let incoming = record.checkIn
        if let last = seen[record.name], !CheckInStore.isNewer(incoming, than: last) {
            return (self, false)
        }
        return (CheckInDedupe(seen: seen.merging([record.name: incoming]) { _, new in new }), true)
    }
}
