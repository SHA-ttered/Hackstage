import Foundation

/// One 2 m square of the venue grid.
struct GridSquare: Codable, Hashable, Sendable {
    let column: Int
    let row: Int
}

/// A rectangle of grid squares assigned to one catalog zone.
struct ZoneArea: Codable, Equatable, Sendable {
    let zoneID: UInt8
    let column: Int
    let row: Int
    let columns: Int
    let rows: Int

    /// Snaps a rectangle given in metres to the grid: the origin rounds down, the far edge rounds up,
    /// and the area is at least one square.
    static func snapped(zoneID: UInt8, fromMetres x: Double, _ y: Double, width: Double, length: Double) -> ZoneArea {
        let size = VenueLayout.squareMetres
        let firstColumn = Int((x / size).rounded(.down))
        let firstRow = Int((y / size).rounded(.down))
        let endColumn = Int(((x + width) / size).rounded(.up))
        let endRow = Int(((y + length) / size).rounded(.up))
        return ZoneArea(zoneID: zoneID, column: firstColumn, row: firstRow,
                        columns: max(1, endColumn - firstColumn), rows: max(1, endRow - firstRow))
    }

    func contains(_ square: GridSquare) -> Bool {
        (column..<column + columns).contains(square.column) && (row..<row + rows).contains(square.row)
    }
}

/// An anchor placed on the plan: an ESP32 flashed with a zone, or a station phone assigned one.
struct VenueAnchor: Codable, Equatable, Sendable {
    enum Kind: Codable, Equatable, Sendable {
        case esp32(id: Int)
        case stationPhone
    }

    static let minRadiusMetres = 2.0
    static let maxRadiusMetres = 15.0
    static let defaultRadiusMetres = 6.0

    let kind: Kind
    let zoneID: UInt8
    let square: GridSquare
    let radiusMetres: Double

    init(kind: Kind, zoneID: UInt8, square: GridSquare, radiusMetres: Double = VenueAnchor.defaultRadiusMetres) {
        self.kind = kind
        self.zoneID = zoneID
        self.square = square
        self.radiusMetres = min(Self.maxRadiusMetres, max(Self.minRadiusMetres, radiusMetres))
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(kind: try c.decode(Kind.self, forKey: .kind),
                  zoneID: try c.decode(UInt8.self, forKey: .zoneID),
                  square: try c.decode(GridSquare.self, forKey: .square),
                  radiusMetres: try c.decode(Double.self, forKey: .radiusMetres))
    }

    /// "Anchor 1" or "Station phone".
    var label: String {
        switch kind {
        case .esp32(let id): "Anchor \(id)"
        case .stationPhone: "Station phone"
        }
    }
}

/// The Medic's venue plan. Pure planning data used for display only; it never decides a zone.
struct VenueLayout: Codable, Equatable, Sendable {
    static let squareMetres = 2.0

    let widthMetres: Double
    let lengthMetres: Double
    let areas: [ZoneArea]
    let anchors: [VenueAnchor]

    init(widthMetres: Double, lengthMetres: Double, areas: [ZoneArea] = [], anchors: [VenueAnchor] = []) {
        self.widthMetres = max(0, widthMetres)
        self.lengthMetres = max(0, lengthMetres)
        self.areas = areas
        self.anchors = anchors
    }

    var columns: Int { Int((widthMetres / Self.squareMetres).rounded(.up)) }
    var rows: Int { Int((lengthMetres / Self.squareMetres).rounded(.up)) }

    func adding(_ area: ZoneArea) -> VenueLayout {
        VenueLayout(widthMetres: widthMetres, lengthMetres: lengthMetres, areas: areas + [area], anchors: anchors)
    }

    func adding(_ anchor: VenueAnchor) -> VenueLayout {
        VenueLayout(widthMetres: widthMetres, lengthMetres: lengthMetres, areas: areas, anchors: anchors + [anchor])
    }

    func removingAnchor(at square: GridSquare) -> VenueLayout {
        VenueLayout(widthMetres: widthMetres, lengthMetres: lengthMetres, areas: areas,
                    anchors: anchors.filter { $0.square != square })
    }

    /// The zone of a square; where areas overlap, the one added last wins.
    func zoneID(at square: GridSquare) -> UInt8? {
        areas.last { $0.contains(square) }?.zoneID
    }

    /// Squares inside the venue that belong to a zone area. Empty squares are not part of the venue.
    var venueSquares: [GridSquare] {
        (0..<rows).flatMap { row in
            (0..<columns).map { GridSquare(column: $0, row: row) }
        }.filter { zoneID(at: $0) != nil }
    }

    // MARK: Coverage

    var coveredSquares: [GridSquare] {
        venueSquares.filter(isReachedByAnAnchor)
    }

    var uncoveredSquares: [GridSquare] {
        venueSquares.filter { !isReachedByAnAnchor($0) }
    }

    /// Whole percent of venue squares reached, rounded to nearest; 0 when the venue has no squares.
    var coveragePercent: Int {
        let total = venueSquares.count
        guard total > 0 else { return 0 }
        return Int((Double(coveredSquares.count) / Double(total) * 100).rounded())
    }

    var coverageLabel: String { "Venue \(coveragePercent)% covered" }

    private func isReachedByAnAnchor(_ square: GridSquare) -> Bool {
        anchors.contains { Self.distanceMetres($0.square, square) <= $0.radiusMetres }
    }

    /// Centre to centre.
    private static func distanceMetres(_ a: GridSquare, _ b: GridSquare) -> Double {
        let dx = Double(a.column - b.column) * squareMetres
        let dy = Double(a.row - b.row) * squareMetres
        return (dx * dx + dy * dy).squareRoot()
    }

    // MARK: Warnings

    /// "Bar has no anchor" for each zone area without an anchor (catalog order), then
    /// "Anchor 1 is set to Bar but sits in Floor" for each mismatched anchor.
    func warnings(catalog: ZoneCatalog) -> [String] {
        let mapped = Set(areas.map(\.zoneID))
        let missing = catalog.zones
            .filter { zone in mapped.contains(zone.id) && !anchors.contains { $0.zoneID == zone.id } }
            .map { "\($0.name) has no anchor" }
        let mismatched = anchors.compactMap { mismatchWarning($0, catalog: catalog) }
        return missing + mismatched
    }

    private func mismatchWarning(_ anchor: VenueAnchor, catalog: ZoneCatalog) -> String? {
        guard let sitsIn = zoneID(at: anchor.square), sitsIn != anchor.zoneID else { return nil }
        return "\(anchor.label) is set to \(name(anchor.zoneID, catalog)) but sits in \(name(sitsIn, catalog))"
    }

    private func name(_ id: UInt8, _ catalog: ZoneCatalog) -> String {
        catalog.zone(id: id)?.name ?? "zone \(id)"
    }
}
