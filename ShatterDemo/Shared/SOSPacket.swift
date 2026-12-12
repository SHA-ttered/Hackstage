import Foundation

enum SOSPacketStatus: UInt8, Sendable {
    case active = 1
    case cancelled = 2
}

enum SOSPacketError: Error, Equatable {
    case invalidLength(Int)
    case unsupportedVersion(UInt8)
    case invalidStatus(UInt8)
}

/// Fixed 16-byte little-endian packet served over the BLE GATT `packet` characteristic.
///
/// Layout: [0-3] sosID · [4] status · [5-8] timestamp · [9] originZone · [10] hopCount ·
/// [11] finderZone · [12] finderRSSI (Int8) · [13] version · [14-15] reserved (0).
struct SOSPacket: Equatable, Sendable {
    static let byteCount = 16
    static let currentVersion: UInt8 = 1
    /// `finderZone` value meaning "not stamped by a Steward yet".
    static let emptyZone: UInt8 = 0
    /// 2026-01-01T00:00:00Z — packet timestamps count seconds from here.
    static let epoch = Date(timeIntervalSince1970: 1_767_225_600)

    let sosID: UInt32
    let status: SOSPacketStatus
    let timestamp: UInt32
    let originZone: UInt8
    let hopCount: UInt8
    let finderZone: UInt8
    let finderRSSI: Int8
    let version: UInt8

    init(
        sosID: UInt32,
        status: SOSPacketStatus,
        timestamp: UInt32,
        originZone: UInt8,
        hopCount: UInt8 = 0,
        finderZone: UInt8 = SOSPacket.emptyZone,
        finderRSSI: Int8 = 0,
        version: UInt8 = SOSPacket.currentVersion
    ) {
        self.sosID = sosID
        self.status = status
        self.timestamp = timestamp
        self.originZone = originZone
        self.hopCount = hopCount
        self.finderZone = finderZone
        self.finderRSSI = finderRSSI
        self.version = version
    }

    /// True once a hop-1 Steward stamped its zone and RSSI.
    var isStamped: Bool {
        finderZone != Self.emptyZone
    }

    /// Exactly `byteCount` bytes, little-endian.
    func encoded() -> Data {
        var bytes = [UInt8](repeating: 0, count: Self.byteCount)
        Self.write(sosID, into: &bytes, at: 0)
        bytes[4] = status.rawValue
        Self.write(timestamp, into: &bytes, at: 5)
        bytes[9] = originZone
        bytes[10] = hopCount
        bytes[11] = finderZone
        bytes[12] = UInt8(bitPattern: finderRSSI)
        bytes[13] = version
        return Data(bytes)
    }

    /// Throws `invalidLength` (not 16 bytes), `unsupportedVersion`, or `invalidStatus`.
    static func decode(_ data: Data) throws -> SOSPacket {
        guard data.count == byteCount else { throw SOSPacketError.invalidLength(data.count) }
        let bytes = [UInt8](data)
        guard bytes[13] == currentVersion else { throw SOSPacketError.unsupportedVersion(bytes[13]) }
        guard let status = SOSPacketStatus(rawValue: bytes[4]) else { throw SOSPacketError.invalidStatus(bytes[4]) }
        return SOSPacket(
            sosID: readUInt32(bytes, at: 0),
            status: status,
            timestamp: readUInt32(bytes, at: 5),
            originZone: bytes[9],
            hopCount: bytes[10],
            finderZone: bytes[11],
            finderRSSI: Int8(bitPattern: bytes[12]),
            version: bytes[13]
        )
    }

    /// A new packet with `status = .cancelled` and the given timestamp; other fields unchanged.
    func cancelled(at timestamp: UInt32) -> SOSPacket {
        SOSPacket(
            sosID: sosID, status: .cancelled, timestamp: timestamp, originZone: originZone,
            hopCount: hopCount, finderZone: finderZone, finderRSSI: finderRSSI, version: version
        )
    }

    /// Whole seconds since `epoch`, clamped to 0 for earlier dates.
    static func timestamp(for date: Date) -> UInt32 {
        let seconds = date.timeIntervalSince(epoch)
        guard seconds > 0 else { return 0 }
        return UInt32(min(seconds, Double(UInt32.max)))
    }

    private static func write(_ value: UInt32, into bytes: inout [UInt8], at offset: Int) {
        for index in 0..<4 {
            bytes[offset + index] = UInt8(truncatingIfNeeded: value >> (8 * index))
        }
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        (0..<4).reduce(UInt32(0)) { result, index in
            result | UInt32(bytes[offset + index]) << (8 * index)
        }
    }
}
