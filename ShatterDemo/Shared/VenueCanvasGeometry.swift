import Foundation

/// Maps between points on screen and squares of the venue grid. The grid is scaled to fit the canvas and sits at
/// its top-left corner (the views frame the canvas to `gridSize`, so there is no offset).
struct VenueCanvasGeometry: Equatable, Sendable {
    let columns: Int
    let rows: Int
    let cellSize: CGFloat

    init(columns: Int, rows: Int, in size: CGSize) {
        self.columns = max(0, columns)
        self.rows = max(0, rows)
        guard self.columns > 0, self.rows > 0, size.width > 0, size.height > 0 else {
            cellSize = 0
            return
        }
        cellSize = min(size.width / CGFloat(self.columns), size.height / CGFloat(self.rows))
    }

    init(layout: VenueLayout, in size: CGSize) {
        self.init(columns: layout.columns, rows: layout.rows, in: size)
    }

    var gridSize: CGSize {
        CGSize(width: cellSize * CGFloat(columns), height: cellSize * CGFloat(rows))
    }

    /// The square under a point; nil outside the grid.
    func square(at point: CGPoint) -> GridSquare? {
        guard cellSize > 0, point.x >= 0, point.y >= 0 else { return nil }
        let column = Int((point.x / cellSize).rounded(.down))
        let row = Int((point.y / cellSize).rounded(.down))
        guard column < columns, row < rows else { return nil }
        return GridSquare(column: column, row: row)
    }

    /// The nearest square, for a drag that leaves the grid; nil when the grid is empty.
    func clampedSquare(at point: CGPoint) -> GridSquare? {
        guard cellSize > 0 else { return nil }
        let column = Int((point.x / cellSize).rounded(.down))
        let row = Int((point.y / cellSize).rounded(.down))
        return GridSquare(column: min(max(column, 0), columns - 1), row: min(max(row, 0), rows - 1))
    }

    func rect(of square: GridSquare) -> CGRect {
        CGRect(x: cellSize * CGFloat(square.column), y: cellSize * CGFloat(square.row), width: cellSize, height: cellSize)
    }

    func rect(of area: ZoneArea) -> CGRect {
        CGRect(x: cellSize * CGFloat(area.column), y: cellSize * CGFloat(area.row),
               width: cellSize * CGFloat(area.columns), height: cellSize * CGFloat(area.rows))
    }

    func center(of square: GridSquare) -> CGPoint {
        let r = rect(of: square)
        return CGPoint(x: r.midX, y: r.midY)
    }

    func points(forMetres metres: Double) -> CGFloat {
        CGFloat(metres / VenueLayout.squareMetres) * cellSize
    }

    func metres(forPoints points: CGFloat) -> Double {
        cellSize > 0 ? Double(points / cellSize) * VenueLayout.squareMetres : 0
    }
}
