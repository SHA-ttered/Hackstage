import Foundation

/// A point in metres, as carried by the 16-byte record's x/y fields. Wire format only: the app no longer
/// computes or shows a position.
struct Point2D: Equatable, Hashable, Sendable {
    let x: Double
    let y: Double
}

/// Who heard the SOS beacon.
enum ListenerKind: UInt8, CaseIterable, Hashable, Sendable {
    case steward = 1
    case anchor = 2
    case drone = 3
}

struct ObservationFlags: OptionSet, Hashable, Sendable {
    let rawValue: UInt8
    /// Heard through the scanner's overflow path (reduced sampling quality).
    static let heardViaOverflow = ObservationFlags(rawValue: 1 << 0)
    /// The listener is still calibrating its reference power.
    static let calibrating = ObservationFlags(rawValue: 1 << 1)
    /// The record's x/y fields hold a trustworthy position.
    static let positionValid = ObservationFlags(rawValue: 1 << 2)
}

enum ObservationRecordError: Error, Equatable {
    case invalidLength(Int)
    case invalidListenerKind(UInt8)
}

/// One listener's smoothed view of an SOS beacon. Fixed 16 bytes, little-endian.
///
/// Layout: [0-3] sosID (0 = unbound) · [4] listenerKind · [5] listenerID · [6] rssi (Int8) ·
/// [7] rssiSpread · [8] sampleCount · [9] ageDeciseconds · [10-11] xDecimetres ·
/// [12-13] yDecimetres (0xFFFF = unknown) · [14] waypoint
/// (0xFE in transit, 0xFF not applicable) · [15] flags.
struct ObservationRecord: Equatable, Sendable {
    static let byteCount = 16
    static let positionUnknown: UInt16 = 0xFFFF
    static let waypointInTransit: UInt8 = 0xFE
    static let waypointNotApplicable: UInt8 = 0xFF
    private static let decimetresPerMetre = 10.0
    private static let decisecondsPerSecond = 10.0

    let sosID: UInt32
    let listenerKind: ListenerKind
    let listenerID: UInt8
    let rssi: Int8
    let rssiSpread: UInt8
    let sampleCount: UInt8
    let ageDeciseconds: UInt8
    let xDecimetres: UInt16
    let yDecimetres: UInt16
    let waypoint: UInt8
    let flags: ObservationFlags

    init(
        sosID: UInt32, listenerKind: ListenerKind, listenerID: UInt8, rssi: Int8, rssiSpread: UInt8,
        sampleCount: UInt8, ageDeciseconds: UInt8, xDecimetres: UInt16 = ObservationRecord.positionUnknown,
        yDecimetres: UInt16 = ObservationRecord.positionUnknown,
        waypoint: UInt8 = ObservationRecord.waypointNotApplicable, flags: ObservationFlags = []
    ) {
        self.sosID = sosID
        self.listenerKind = listenerKind
        self.listenerID = listenerID
        self.rssi = rssi
        self.rssiSpread = rssiSpread
        self.sampleCount = sampleCount
        self.ageDeciseconds = ageDeciseconds
        self.xDecimetres = xDecimetres
        self.yDecimetres = yDecimetres
        self.waypoint = waypoint
        self.flags = flags
    }

    var ageSeconds: Double { Double(ageDeciseconds) / Self.decisecondsPerSecond }
    var isInTransit: Bool { waypoint == Self.waypointInTransit }
    var hasUnknownPosition: Bool {
        xDecimetres == Self.positionUnknown || yDecimetres == Self.positionUnknown
    }

    /// The record's own x/y in metres, or nil when either coordinate is 0xFFFF.
    var explicitPosition: Point2D? {
        guard !hasUnknownPosition else { return nil }
        return Point2D(
            x: Double(xDecimetres) / Self.decimetresPerMetre,
            y: Double(yDecimetres) / Self.decimetresPerMetre
        )
    }

    func encoded() -> Data {
        var bytes = [UInt8]()
        bytes.reserveCapacity(Self.byteCount)
        bytes += Self.littleEndian(sosID)
        bytes += [listenerKind.rawValue, listenerID, UInt8(bitPattern: rssi), rssiSpread, sampleCount, ageDeciseconds]
        bytes += Self.littleEndian(xDecimetres)
        bytes += Self.littleEndian(yDecimetres)
        bytes += [waypoint, flags.rawValue]
        return Data(bytes)
    }

    /// Throws `invalidLength` (not 16 bytes) or `invalidListenerKind`.
    static func decode(_ data: Data) throws -> ObservationRecord {
        guard data.count == byteCount else { throw ObservationRecordError.invalidLength(data.count) }
        let b = [UInt8](data)
        guard let kind = ListenerKind(rawValue: b[4]) else { throw ObservationRecordError.invalidListenerKind(b[4]) }
        return ObservationRecord(
            sosID: UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24,
            listenerKind: kind, listenerID: b[5], rssi: Int8(bitPattern: b[6]), rssiSpread: b[7],
            sampleCount: b[8], ageDeciseconds: b[9],
            xDecimetres: UInt16(b[10]) | UInt16(b[11]) << 8,
            yDecimetres: UInt16(b[12]) | UInt16(b[13]) << 8,
            waypoint: b[14], flags: ObservationFlags(rawValue: b[15])
        )
    }

    private static func littleEndian<T: FixedWidthInteger>(_ value: T) -> [UInt8] {
        (0..<T.bitWidth / 8).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
    }
}

enum NodeAdvertisementError: Error, Equatable {
    case invalidLength(Int)
    case wrongCompany(UInt16)
    case badMagic(UInt8)
    case unsupportedVersion(UInt8)
    case invalidRecord(ObservationRecordError)
}

/// Manufacturer data broadcast by an ESP32 node:
/// `[FF FF] company · [0x53] magic · [1] protocol version · [seq] · [16-byte record]` (21 bytes).
struct NodeAdvertisement: Equatable, Sendable {
    static let magic: UInt8 = 0x53
    static let protocolVersion: UInt8 = 1
    private static let headerLength = 5
    static let byteCount = headerLength + ObservationRecord.byteCount

    let sequence: UInt8
    let record: ObservationRecord

    func encoded() -> Data {
        let company = GATTProfile.nodeManufacturerID
        let header = [UInt8(company & 0xFF), UInt8(company >> 8), Self.magic, Self.protocolVersion, sequence]
        return Data(header) + record.encoded()
    }

    static func decode(_ data: Data) throws -> NodeAdvertisement {
        let b = [UInt8](data)
        guard b.count == byteCount else { throw NodeAdvertisementError.invalidLength(b.count) }
        let company = UInt16(b[0]) | UInt16(b[1]) << 8
        guard company == GATTProfile.nodeManufacturerID else { throw NodeAdvertisementError.wrongCompany(company) }
        guard b[2] == magic else { throw NodeAdvertisementError.badMagic(b[2]) }
        guard b[3] == protocolVersion else { throw NodeAdvertisementError.unsupportedVersion(b[3]) }
        do {
            let record = try ObservationRecord.decode(Data(b[headerLength...]))
            return NodeAdvertisement(sequence: b[4], record: record)
        } catch let error as ObservationRecordError {
            throw NodeAdvertisementError.invalidRecord(error)
        }
    }
}

enum ObservationListError: Error, Equatable {
    case invalidLength(Int)
    case unsupportedVersion(UInt8)
    case tooManyRecords(Int)
    case invalidRecord(ObservationRecordError)
}

/// GATT payload: `[version 1][count][count x 16-byte record]`, at most 8 records.
struct ObservationList: Equatable, Sendable {
    static let version: UInt8 = 1
    static let maxRecords = 8
    private static let headerLength = 2

    let records: [ObservationRecord]

    init(records: [ObservationRecord]) throws {
        guard records.count <= Self.maxRecords else { throw ObservationListError.tooManyRecords(records.count) }
        self.records = records
    }

    func encoded() -> Data {
        records.reduce(Data([Self.version, UInt8(records.count)])) { $0 + $1.encoded() }
    }

    static func decode(_ data: Data) throws -> ObservationList {
        let b = [UInt8](data)
        guard b.count >= headerLength else { throw ObservationListError.invalidLength(b.count) }
        guard b[0] == version else { throw ObservationListError.unsupportedVersion(b[0]) }
        let count = Int(b[1])
        guard count <= maxRecords else { throw ObservationListError.tooManyRecords(count) }
        guard b.count == headerLength + count * ObservationRecord.byteCount else {
            throw ObservationListError.invalidLength(b.count)
        }
        do {
            let records = try (0..<count).map { index -> ObservationRecord in
                let start = headerLength + index * ObservationRecord.byteCount
                return try ObservationRecord.decode(Data(b[start..<start + ObservationRecord.byteCount]))
            }
            return try ObservationList(records: records)
        } catch let error as ObservationRecordError {
            throw ObservationListError.invalidRecord(error)
        }
    }
}
