import Foundation

/// The Medic's venue setup as a value: a draft layout plus the current step. Every action returns a new editor.
///
/// Decisions:
/// - One rectangle per zone: drawing a zone again replaces its rectangle (the map labels one rectangle per zone).
/// - Shrinking the venue clips areas to the new grid, drops areas and anchors that no longer fit.
/// - One anchor per square. ESP32 ids 1-3 are unique (placing one again moves it); station phones can be several.
/// - Done never blocks: problems are only reported as warnings.
struct VenueEditor: Equatable, Sendable {
    enum Step: Int, CaseIterable, Sendable {
        case size, zones, anchors

        var title: String {
            switch self {
            case .size: "Size"
            case .zones: "Zones"
            case .anchors: "Anchors"
            }
        }
    }

    static let minSideMetres = 4.0
    static let maxSideMetres = 200.0
    static let sizeStepMetres = 0.5
    static let esp32IDs = 1...3

    let layout: VenueLayout
    let step: Step
    let catalog: ZoneCatalog

    /// Starts from `layout`, or the standard one when none is saved. Sides are clamped to the limits.
    init(layout: VenueLayout?, step: Step = .size, catalog: ZoneCatalog = .standard) {
        let base = layout ?? .standard(catalog: catalog)
        self.layout = VenueLayout(
            widthMetres: Self.clampedSide(base.widthMetres, fallback: Self.minSideMetres),
            lengthMetres: Self.clampedSide(base.lengthMetres, fallback: Self.minSideMetres),
            areas: base.areas, anchors: base.anchors)
        self.step = step
        self.catalog = catalog
    }

    private static func clampedSide(_ metres: Double, fallback: Double) -> Double {
        guard !metres.isNaN else { return fallback }
        return min(maxSideMetres, max(minSideMetres, metres))
    }

    private func with(_ layout: VenueLayout) -> VenueEditor {
        VenueEditor(layout: layout, step: step, catalog: catalog)
    }

    // MARK: Steps

    func withStep(_ step: Step) -> VenueEditor {
        VenueEditor(layout: layout, step: step, catalog: catalog)
    }

    func advancing() -> VenueEditor {
        withStep(Step(rawValue: step.rawValue + 1) ?? step)
    }

    func goingBack() -> VenueEditor {
        withStep(Step(rawValue: step.rawValue - 1) ?? step)
    }

    // MARK: Size

    /// Sets the sides (clamped; NaN keeps the old side) and clips areas and anchors that no longer fit.
    func settingSize(width: Double, length: Double) -> VenueEditor {
        let resized = VenueLayout(
            widthMetres: Self.clampedSide(width, fallback: layout.widthMetres),
            lengthMetres: Self.clampedSide(length, fallback: layout.lengthMetres))
        let columns = resized.columns, rows = resized.rows
        let clippedAreas = layout.areas.compactMap { Self.clip($0, columns: columns, rows: rows) }
        let keptAnchors = layout.anchors.filter { Self.isInside($0.square, columns: columns, rows: rows) }
        return with(VenueLayout(widthMetres: resized.widthMetres, lengthMetres: resized.lengthMetres,
                                areas: clippedAreas, anchors: keptAnchors))
    }

    private static func clip(_ area: ZoneArea, columns: Int, rows: Int) -> ZoneArea? {
        let keptColumns = min(area.column + area.columns, columns) - area.column
        let keptRows = min(area.row + area.rows, rows) - area.row
        guard keptColumns > 0, keptRows > 0 else { return nil }
        return ZoneArea(zoneID: area.zoneID, column: area.column, row: area.row, columns: keptColumns, rows: keptRows)
    }

    private static func isInside(_ square: GridSquare, columns: Int, rows: Int) -> Bool {
        (0..<columns).contains(square.column) && (0..<rows).contains(square.row)
    }

    private func isInside(_ square: GridSquare) -> Bool {
        Self.isInside(square, columns: layout.columns, rows: layout.rows)
    }

    // MARK: Zones

    /// Draws a zone rectangle from a drag between two squares (any direction), clamped to the grid.
    /// Replaces the zone's earlier rectangle. Zones outside the catalog are ignored.
    func addingArea(zoneID: UInt8, from start: GridSquare, to end: GridSquare) -> VenueEditor {
        guard catalog.zone(id: zoneID) != nil, layout.columns > 0, layout.rows > 0 else { return self }
        let first = clamp(GridSquare(column: min(start.column, end.column), row: min(start.row, end.row)))
        let last = clamp(GridSquare(column: max(start.column, end.column), row: max(start.row, end.row)))
        let area = ZoneArea(zoneID: zoneID, column: first.column, row: first.row,
                            columns: last.column - first.column + 1, rows: last.row - first.row + 1)
        return with(rebuilt(areas: layout.areas.filter { $0.zoneID != zoneID } + [area]))
    }

    func removingArea(zoneID: UInt8) -> VenueEditor {
        guard layout.areas.contains(where: { $0.zoneID == zoneID }) else { return self }
        return with(rebuilt(areas: layout.areas.filter { $0.zoneID != zoneID }))
    }

    /// Catalog zones that still have no rectangle.
    var zonesWithoutArea: [Zone] {
        catalog.zones.filter { zone in !layout.areas.contains { $0.zoneID == zone.id } }
    }

    private func clamp(_ square: GridSquare) -> GridSquare {
        GridSquare(column: min(max(square.column, 0), layout.columns - 1),
                   row: min(max(square.row, 0), layout.rows - 1))
    }

    private func rebuilt(areas: [ZoneArea]? = nil, anchors: [VenueAnchor]? = nil) -> VenueLayout {
        VenueLayout(widthMetres: layout.widthMetres, lengthMetres: layout.lengthMetres,
                    areas: areas ?? layout.areas, anchors: anchors ?? layout.anchors)
    }

    // MARK: Anchors

    /// Places an anchor on a square. The zone defaults to the zone of the square; a square outside every zone
    /// needs an explicit zone. Invalid squares, ESP32 ids and zones are ignored.
    func placingAnchor(kind: VenueAnchor.Kind, at square: GridSquare, zoneID: UInt8? = nil) -> VenueEditor {
        guard isInside(square), isValid(kind),
              let zone = zoneID ?? layout.zoneID(at: square), catalog.zone(id: zone) != nil else { return self }
        let kept = layout.anchors.filter { $0.square != square && !Self.isSameESP32($0.kind, kind) }
        return with(rebuilt(anchors: kept + [VenueAnchor(kind: kind, zoneID: zone, square: square)]))
    }

    func settingRadius(_ metres: Double, forAnchorAt square: GridSquare) -> VenueEditor {
        replacingAnchor(at: square) {
            VenueAnchor(kind: $0.kind, zoneID: $0.zoneID, square: $0.square, radiusMetres: metres.isNaN ? $0.radiusMetres : metres)
        }
    }

    func settingZone(_ zoneID: UInt8, forAnchorAt square: GridSquare) -> VenueEditor {
        guard catalog.zone(id: zoneID) != nil else { return self }
        return replacingAnchor(at: square) {
            VenueAnchor(kind: $0.kind, zoneID: zoneID, square: $0.square, radiusMetres: $0.radiusMetres)
        }
    }

    func removingAnchor(at square: GridSquare) -> VenueEditor {
        with(layout.removingAnchor(at: square))
    }

    /// ESP32 ids 1-3 not placed yet.
    var freeESP32IDs: [Int] {
        Self.esp32IDs.filter { id in !layout.anchors.contains { $0.kind == .esp32(id: id) } }
    }

    private func replacingAnchor(at square: GridSquare, _ change: (VenueAnchor) -> VenueAnchor) -> VenueEditor {
        guard layout.anchors.contains(where: { $0.square == square }) else { return self }
        return with(rebuilt(anchors: layout.anchors.map { $0.square == square ? change($0) : $0 }))
    }

    private func isValid(_ kind: VenueAnchor.Kind) -> Bool {
        guard case .esp32(let id) = kind else { return true }
        return Self.esp32IDs.contains(id)
    }

    private static func isSameESP32(_ a: VenueAnchor.Kind, _ b: VenueAnchor.Kind) -> Bool {
        guard case .esp32 = a else { return false }
        return a == b
    }
}
