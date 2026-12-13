import Foundation
import Testing
@testable import ShatterDemo

private let catalog = ZoneCatalog.standard

/// 12 x 8 m = 6 x 4 squares. Left half (cols 0-2) is Floor (3), right half (cols 3-5) is Bar (4).
private func layout(anchors: [VenueAnchor] = []) -> VenueLayout {
    VenueLayout(
        widthMetres: 12, lengthMetres: 8,
        areas: [ZoneArea(zoneID: 3, column: 0, row: 0, columns: 3, rows: 4),
                ZoneArea(zoneID: 4, column: 3, row: 0, columns: 3, rows: 4)],
        anchors: anchors)
}

@Suite("VenueLayout (pure planning data)")
struct VenueLayoutTests {
    @Test("squares are 2 m and the grid size rounds up")
    func grid() {
        #expect(VenueLayout.squareMetres == 2)
        let l = VenueLayout(widthMetres: 13, lengthMetres: 8)
        #expect(l.columns == 7)
        #expect(l.rows == 4)
    }

    @Test("an area snaps to the grid from metres")
    func snapping() {
        let a = ZoneArea.snapped(zoneID: 4, fromMetres: 2.9, 0.4, width: 4.2, length: 3.1)
        #expect(a.column == 1)
        #expect(a.row == 0)
        #expect(a.columns == 3)   // 2.9 m to 7.1 m spans squares 1, 2, 3
        #expect(a.rows == 2)
    }

    @Test("an area never has a zero size after snapping")
    func minimumArea() {
        let a = ZoneArea.snapped(zoneID: 1, fromMetres: 1, 1, width: 0, length: 0)
        #expect(a.columns >= 1 && a.rows >= 1)
    }

    @Test("zone lookup per square, nil outside any area")
    func zoneAtSquare() {
        let l = layout()
        #expect(l.zoneID(at: GridSquare(column: 0, row: 0)) == 3)
        #expect(l.zoneID(at: GridSquare(column: 5, row: 3)) == 4)
        #expect(l.zoneID(at: GridSquare(column: 6, row: 0)) == nil)
    }

    @Test("area squares outside the venue are not counted")
    func clipped() {
        let l = VenueLayout(widthMetres: 4, lengthMetres: 4, areas: [ZoneArea(zoneID: 1, column: 0, row: 0, columns: 5, rows: 5)])
        #expect(l.venueSquares.count == 4)
    }

    @Test("anchor radius is clamped to 2...15 m and defaults to 6 m")
    func radius() {
        let square = GridSquare(column: 0, row: 0)
        #expect(VenueAnchor(kind: .stationPhone, zoneID: 3, square: square).radiusMetres == 6)
        #expect(VenueAnchor(kind: .stationPhone, zoneID: 3, square: square, radiusMetres: 0.5).radiusMetres == 2)
        #expect(VenueAnchor(kind: .stationPhone, zoneID: 3, square: square, radiusMetres: 40).radiusMetres == 15)
        #expect(VenueAnchor.defaultRadiusMetres == 6)
    }

    @Test("no anchors means nothing is covered")
    func noAnchors() {
        let l = layout()
        #expect(l.coveredSquares.isEmpty)
        #expect(l.uncoveredSquares.count == 24)
        #expect(l.coveragePercent == 0)
    }

    @Test("a big anchor covers the whole venue")
    func fullCoverage() {
        let l = layout(anchors: [VenueAnchor(kind: .esp32(id: 1), zoneID: 3, square: GridSquare(column: 2, row: 1), radiusMetres: 15)])
        #expect(l.uncoveredSquares.isEmpty)
        #expect(l.coveragePercent == 100)
        #expect(l.coverageLabel == "Venue 100% covered")
    }

    @Test("coverage is measured centre to centre in metres")
    func centreToCentre() {
        // Anchor at square (0,0): centre (1,1). Radius 2 m reaches (0,0) and the squares whose centres are 2 m away.
        let l = layout(anchors: [VenueAnchor(kind: .esp32(id: 1), zoneID: 3, square: GridSquare(column: 0, row: 0), radiusMetres: 2)])
        #expect(l.coveredSquares.contains(GridSquare(column: 0, row: 0)))
        #expect(l.coveredSquares.contains(GridSquare(column: 1, row: 0)))
        #expect(l.coveredSquares.contains(GridSquare(column: 0, row: 1)))
        #expect(!l.coveredSquares.contains(GridSquare(column: 1, row: 1)))
        #expect(l.coveredSquares.count == 3)
    }

    @Test("squares outside every zone area are neither covered nor uncovered")
    func emptySquaresIgnored() {
        let l = VenueLayout(widthMetres: 12, lengthMetres: 8,
                            areas: [ZoneArea(zoneID: 3, column: 0, row: 0, columns: 1, rows: 1)],
                            anchors: [VenueAnchor(kind: .esp32(id: 1), zoneID: 3, square: GridSquare(column: 0, row: 0), radiusMetres: 15)])
        #expect(l.venueSquares.count == 1)
        #expect(l.coveragePercent == 100)
    }

    @Test("percentage rounds to the nearest whole number and an empty venue is 0")
    func percent() {
        let l = VenueLayout(widthMetres: 16, lengthMetres: 2,
                            areas: [ZoneArea(zoneID: 3, column: 0, row: 0, columns: 8, rows: 1)],
                            anchors: [VenueAnchor(kind: .esp32(id: 1), zoneID: 3, square: GridSquare(column: 0, row: 0), radiusMetres: 6)])
        // centres at 1,3,5,7,... from 1: reached when distance <= 6 -> 1,3,5,7 -> 4 of 8
        #expect(l.coveragePercent == 50)
        #expect(VenueLayout(widthMetres: 10, lengthMetres: 10).coveragePercent == 0)
    }

    @Test("a zone with an area but no anchor is warned about")
    func noAnchorWarning() {
        let anchor = VenueAnchor(kind: .esp32(id: 1), zoneID: 3, square: GridSquare(column: 0, row: 0))
        #expect(layout(anchors: [anchor]).warnings(catalog: catalog) == ["Bar has no anchor"])
        #expect(layout().warnings(catalog: catalog) == ["Floor has no anchor", "Bar has no anchor"])
    }

    @Test("an anchor whose zone differs from its square's zone is warned about")
    func mismatch() {
        let anchors = [VenueAnchor(kind: .esp32(id: 1), zoneID: 4, square: GridSquare(column: 0, row: 0)),
                       VenueAnchor(kind: .esp32(id: 2), zoneID: 4, square: GridSquare(column: 4, row: 0))]
        #expect(layout(anchors: anchors).warnings(catalog: catalog) == ["Floor has no anchor", "Anchor 1 is set to Bar but sits in Floor"])
    }

    @Test("a station phone is named in warnings")
    func stationName() {
        let anchors = [VenueAnchor(kind: .stationPhone, zoneID: 4, square: GridSquare(column: 0, row: 0))]
        #expect(layout(anchors: anchors).warnings(catalog: catalog).contains("Station phone is set to Bar but sits in Floor"))
    }

    @Test("a well-set-up venue has no warnings")
    func clean() {
        let anchors = [VenueAnchor(kind: .esp32(id: 1), zoneID: 3, square: GridSquare(column: 0, row: 0)),
                       VenueAnchor(kind: .stationPhone, zoneID: 4, square: GridSquare(column: 5, row: 0))]
        #expect(layout(anchors: anchors).warnings(catalog: catalog).isEmpty)
    }

    @Test("adding returns a new layout and leaves the original alone")
    func immutable() {
        let l = layout()
        let anchor = VenueAnchor(kind: .esp32(id: 1), zoneID: 3, square: GridSquare(column: 0, row: 0))
        let added = l.adding(anchor)
        #expect(l.anchors.isEmpty)
        #expect(added.anchors == [anchor])
        #expect(added.removingAnchor(at: GridSquare(column: 0, row: 0)).anchors.isEmpty)
    }

    @Test("the layout survives a JSON round trip, and a stored radius is clamped on load")
    func codable() throws {
        let l = layout(anchors: [VenueAnchor(kind: .esp32(id: 2), zoneID: 4, square: GridSquare(column: 3, row: 1), radiusMetres: 9),
                                 VenueAnchor(kind: .stationPhone, zoneID: 3, square: GridSquare(column: 0, row: 0))])
        let data = try JSONEncoder().encode(l)
        #expect(try JSONDecoder().decode(VenueLayout.self, from: data) == l)

        var json = String(decoding: data, as: UTF8.self)
        json = json.replacingOccurrences(of: "\"radiusMetres\":9", with: "\"radiusMetres\":99")
        let loaded = try JSONDecoder().decode(VenueLayout.self, from: Data(json.utf8))
        #expect(loaded.anchors.first?.radiusMetres == 15)
    }
}
