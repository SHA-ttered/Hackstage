import Foundation

enum ZoneFrameError: Error, Equatable {
    case invalidLength(Int)
    case wrongCompany(UInt16)
    case badMagic(UInt8)
    case unsupportedVersion(UInt8)
    case unknownKind(UInt8)
    case unknownZone(UInt8)
    case invalidCheckIn
}

/// Manufacturer data an ESP32 anchor puts in its scan response:
/// `[FF FF] company · [5A] magic · [01] version · [kind] · [anchorID] · [zoneID] · [seq] · [16-byte body]`
/// (24 bytes). Kind 1 = Beacon: body `[0]` = anchor kind (2 = ESP32), the rest 0. Kind 2 = CheckIn: body = one `CheckInRecord`. Golden bytes in
/// `firmware/shatter-node/test/golden_vectors.md`; the firmware side is `lib/shatter_proto/src/shatter_zone_frame.c`.
struct ZoneFrame: Equatable, Sendable {
    enum Kind: UInt8, Sendable {
        case beacon = 1
        case checkIn = 2
    }

    static let magic: UInt8 = 0x5A
    static let protocolVersion: UInt8 = 1
    static let bodyLength = 16
    private static let headerLength = 8
    static let byteCount = headerLength + bodyLength

    let kind: Kind
    let anchorID: UInt8
    let zoneID: UInt8
    let sequence: UInt8
    /// Beacon body byte 0: what sent it (`ListenerKind.anchor` = ESP32).
    let anchorKind: UInt8
    /// The CheckIn body (kind 2 only).
    let checkIn: CheckInRecord?

    init(kind: Kind, anchorID: UInt8, zoneID: UInt8, sequence: UInt8, anchorKind: UInt8 = 0, checkIn: CheckInRecord? = nil) {
        self.kind = kind
        self.anchorID = anchorID
        self.zoneID = zoneID
        self.sequence = sequence
        self.anchorKind = anchorKind
        self.checkIn = checkIn
    }

    func encoded() -> Data {
        let company = GATTProfile.nodeManufacturerID
        let header: [UInt8] = [
            UInt8(company & 0xFF), UInt8(company >> 8), Self.magic, Self.protocolVersion,
            kind.rawValue, anchorID, zoneID, sequence,
        ]
        if let checkIn { return Data(header) + checkIn.encoded() }
        return Data(header + [anchorKind] + [UInt8](repeating: 0, count: Self.bodyLength - 1))
    }

    /// Decodes `CBAdvertisementDataManufacturerDataKey` bytes (company ID included). Rejects the wrong
    /// length, company, magic, version or kind, and a zone that is not in the catalog (0 = none).
    static func decode(_ data: Data) throws -> ZoneFrame {
        let b = [UInt8](data)
        guard b.count == byteCount else { throw ZoneFrameError.invalidLength(b.count) }
        let company = UInt16(b[0]) | UInt16(b[1]) << 8
        guard company == GATTProfile.nodeManufacturerID else { throw ZoneFrameError.wrongCompany(company) }
        guard b[2] == magic else { throw ZoneFrameError.badMagic(b[2]) }
        guard b[3] == protocolVersion else { throw ZoneFrameError.unsupportedVersion(b[3]) }
        guard let kind = Kind(rawValue: b[4]) else { throw ZoneFrameError.unknownKind(b[4]) }
        guard ZoneCatalog.standard.zone(id: b[6]) != nil else { throw ZoneFrameError.unknownZone(b[6]) }
        if kind == .checkIn {
            guard let record = try? CheckInRecord.decode(data.suffix(bodyLength)) else { throw ZoneFrameError.invalidCheckIn }
            return ZoneFrame(kind: kind, anchorID: b[5], zoneID: b[6], sequence: b[7], checkIn: record)
        }
        return ZoneFrame(kind: kind, anchorID: b[5], zoneID: b[6], sequence: b[7], anchorKind: b[headerLength])
    }
}
