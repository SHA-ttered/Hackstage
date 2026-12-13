import Foundation

extension VenueLayout {
    /// Side of the default venue in metres (a 10 by 10 grid).
    static let standardSideMetres = 20.0
    private static let standardAreaColumns = 3
    private static let standardAreaRows = 2

    /// The layout the Medic shows until a venue is set up: each catalog zone as a small rectangle placed by its
    /// normalized position. Display only; the Medic's own layout replaces it.
    static func standard(catalog: ZoneCatalog = .standard) -> VenueLayout {
        let base = VenueLayout(widthMetres: standardSideMetres, lengthMetres: standardSideMetres)
        let cells = Int(standardSideMetres / squareMetres)
        let areas = catalog.zones.map { zone in
            ZoneArea(
                zoneID: zone.id,
                column: origin(zone.x, cells: cells, size: standardAreaColumns),
                row: origin(zone.y, cells: cells, size: standardAreaRows),
                columns: standardAreaColumns, rows: standardAreaRows
            )
        }
        return areas.reduce(base) { $0.adding($1) }
    }

    /// First cell so the area is centred on `fraction`, kept inside the grid.
    private static func origin(_ fraction: Double, cells: Int, size: Int) -> Int {
        let centred = Int((fraction * Double(cells) - Double(size) / 2).rounded())
        return min(max(0, centred), cells - size)
    }
}
