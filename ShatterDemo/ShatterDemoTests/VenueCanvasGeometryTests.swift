import CoreGraphics
import Testing
@testable import ShatterDemo

/// 12 x 8 m = 6 x 4 squares.
private func geometry(in size: CGSize) -> VenueCanvasGeometry {
    VenueCanvasGeometry(columns: 6, rows: 4, in: size)
}

@Suite("VenueCanvasGeometry")
struct VenueCanvasGeometryTests {
    @Test("the grid scales to fit the shorter side")
    func fit() {
        let wide = geometry(in: CGSize(width: 600, height: 200))   // height limits: 50 pt
        #expect(wide.cellSize == 50)
        #expect(wide.gridSize == CGSize(width: 300, height: 200))
        let tall = geometry(in: CGSize(width: 120, height: 900))   // width limits: 20 pt
        #expect(tall.cellSize == 20)
    }

    @Test("points map to squares and back")
    func mapping() {
        let g = geometry(in: CGSize(width: 300, height: 200))      // 50 pt cells
        #expect(g.square(at: CGPoint(x: 1, y: 1)) == GridSquare(column: 0, row: 0))
        #expect(g.square(at: CGPoint(x: 149.9, y: 100)) == GridSquare(column: 2, row: 2))
        #expect(g.square(at: CGPoint(x: 299, y: 199)) == GridSquare(column: 5, row: 3))
        #expect(g.rect(of: GridSquare(column: 2, row: 1)) == CGRect(x: 100, y: 50, width: 50, height: 50))
        #expect(g.center(of: GridSquare(column: 0, row: 0)) == CGPoint(x: 25, y: 25))
    }

    @Test("points outside the grid have no square, but can be clamped for a drag")
    func outside() {
        let g = geometry(in: CGSize(width: 300, height: 200))
        #expect(g.square(at: CGPoint(x: -1, y: 10)) == nil)
        #expect(g.square(at: CGPoint(x: 300, y: 10)) == nil)
        #expect(g.square(at: CGPoint(x: 10, y: 200)) == nil)
        #expect(g.clampedSquare(at: CGPoint(x: -50, y: 900)) == GridSquare(column: 0, row: 3))
        #expect(g.clampedSquare(at: CGPoint(x: 900, y: -9)) == GridSquare(column: 5, row: 0))
    }

    @Test("metres convert to points at the cell scale (2 m per square)")
    func metres() {
        let g = geometry(in: CGSize(width: 300, height: 200))
        #expect(g.points(forMetres: 2) == 50)
        #expect(g.points(forMetres: 6) == 150)
        #expect(g.metres(forPoints: 25) == 1)
    }

    @Test("an empty or zero-size canvas is safe")
    func degenerate() {
        let g = VenueCanvasGeometry(columns: 0, rows: 0, in: CGSize(width: 100, height: 100))
        #expect(g.cellSize == 0)
        #expect(g.square(at: CGPoint(x: 5, y: 5)) == nil)
        #expect(g.clampedSquare(at: CGPoint(x: 5, y: 5)) == nil)
        let flat = VenueCanvasGeometry(columns: 3, rows: 3, in: .zero)
        #expect(flat.square(at: .zero) == nil)
    }

    @Test("a drag across the canvas gives the area the editor draws")
    func dragToArea() {
        let g = geometry(in: CGSize(width: 300, height: 200))
        let start = g.clampedSquare(at: CGPoint(x: 160, y: 120))!
        let end = g.clampedSquare(at: CGPoint(x: 20, y: 20))!
        let e = VenueEditor(layout: VenueLayout(widthMetres: 12, lengthMetres: 8)).addingArea(zoneID: 3, from: start, to: end)
        #expect(e.layout.areas == [ZoneArea(zoneID: 3, column: 0, row: 0, columns: 4, rows: 3)])
    }
}
