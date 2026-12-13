import SwiftUI

/// The editor's drawing of the venue: the zone map (`ZoneMapView`) with grid lines, anchors drawn to scale,
/// hatching on squares no anchor reaches, and the rectangle being dragged. Drag and tap points go through
/// `VenueCanvasGeometry`. Greys and white only, plus green (covered / ok) and orange (warning); never red.
struct VenueCanvas: View {
    static let coveredGreen = Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255)
    static let warningOrange = Color(red: 1, green: 0x9F / 255, blue: 0x0A / 255)
    static let gridLine = Color(white: 0.28)
    static let minGridLineCell: CGFloat = 5
    static let hatchSpacing: CGFloat = 5
    static let markerDiameter: CGFloat = 30

    let layout: VenueLayout
    var catalog: ZoneCatalog = .standard
    /// Draw anchors, their circles and the "Not covered" hatching.
    var showsAnchors = false
    var selectedAnchorSquare: GridSquare?
    /// Called with the first and last square of a drag (also a single square for a tap).
    var onDrag: ((GridSquare, GridSquare) -> Void)?
    var onTap: ((GridSquare) -> Void)?

    @State private var dragStart: GridSquare?
    @State private var dragEnd: GridSquare?

    var body: some View {
        GeometryReader { geo in
            let geometry = VenueCanvasGeometry(layout: layout, in: geo.size)
            ZStack(alignment: .topLeading) {
                gridLines(geometry)
                ZoneMapView(layout: layout, catalog: catalog)
                    .frame(width: geometry.gridSize.width, height: geometry.gridSize.height)
                if showsAnchors { anchorLayer(geometry) }
                dragPreview(geometry)
            }
            .frame(width: geometry.gridSize.width, height: geometry.gridSize.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(drawGesture(geometry))
        }
        .aspectRatio(ZoneMapView.aspectRatio(layout), contentMode: .fit)
        .accessibilityHidden(onDrag != nil || onTap != nil)
    }

    // MARK: Gesture

    private func drawGesture(_ geometry: VenueCanvasGeometry) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragStart == nil { dragStart = geometry.clampedSquare(at: value.startLocation) }
                let end = geometry.clampedSquare(at: value.location)
                if end != dragEnd { dragEnd = end }
            }
            .onEnded { value in
                defer { dragStart = nil; dragEnd = nil }
                guard let start = geometry.clampedSquare(at: value.startLocation),
                      let end = geometry.clampedSquare(at: value.location) else { return }
                if start == end { onTap?(start) }
                if let onDrag, onTap == nil || start != end { onDrag(start, end) }
            }
    }

    // MARK: Layers

    private func gridLines(_ g: VenueCanvasGeometry) -> some View {
        Canvas { context, _ in
            guard g.cellSize >= Self.minGridLineCell else { return }
            var path = Path()
            for column in 0...g.columns {
                let x = g.cellSize * CGFloat(column)
                path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: g.gridSize.height))
            }
            for row in 0...g.rows {
                let y = g.cellSize * CGFloat(row)
                path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: g.gridSize.width, y: y))
            }
            context.stroke(path, with: .color(Self.gridLine), lineWidth: 0.5)
        }
        .frame(width: g.gridSize.width, height: g.gridSize.height)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func dragPreview(_ g: VenueCanvasGeometry) -> some View {
        if let start = dragStart, let end = dragEnd {
            let rect = g.rect(of: Self.spanned(start, end))
            Rectangle()
                .fill(Color.white.opacity(0.18))
                .overlay(Rectangle().stroke(Color.white, style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
                .allowsHitTesting(false)
        }
    }

    static func spanned(_ a: GridSquare, _ b: GridSquare) -> ZoneArea {
        ZoneArea(zoneID: 0, column: min(a.column, b.column), row: min(a.row, b.row),
                 columns: abs(a.column - b.column) + 1, rows: abs(a.row - b.row) + 1)
    }

    private func anchorLayer(_ g: VenueCanvasGeometry) -> some View {
        ZStack(alignment: .topLeading) {
            hatching(g)
            ForEach(layout.anchors, id: \.square) { anchor in
                anchorCircle(anchor, g)
            }
            ForEach(layout.anchors, id: \.square) { anchor in
                anchorMarker(anchor, g)
            }
        }
        .allowsHitTesting(false)
    }

    /// Diagonal lines on every uncovered square: a pattern, not a colour, says "Not covered".
    private func hatching(_ g: VenueCanvasGeometry) -> some View {
        let uncovered = layout.uncoveredSquares
        return Canvas { context, _ in
            var path = Path()
            for square in uncovered {
                let r = g.rect(of: square)
                var offset: CGFloat = Self.hatchSpacing
                while offset < r.width + r.height {
                    path.move(to: CGPoint(x: r.minX + min(offset, r.width), y: r.minY + max(0, offset - r.width)))
                    path.addLine(to: CGPoint(x: r.minX + max(0, offset - r.height), y: r.minY + min(offset, r.height)))
                    offset += Self.hatchSpacing
                }
            }
            context.stroke(path, with: .color(Color.white.opacity(0.35)), lineWidth: 1)
        }
        .frame(width: g.gridSize.width, height: g.gridSize.height)
    }

    private func anchorCircle(_ anchor: VenueAnchor, _ g: VenueCanvasGeometry) -> some View {
        let radius = g.points(forMetres: anchor.radiusMetres)
        let center = g.center(of: anchor.square)
        let tint = isMismatched(anchor) ? Self.warningOrange : Self.coveredGreen
        return Circle()
            .fill(tint.opacity(0.12))
            .overlay(Circle().stroke(tint, lineWidth: anchor.square == selectedAnchorSquare ? 3 : 1.5))
            .frame(width: radius * 2, height: radius * 2)
            .position(x: center.x, y: center.y)
    }

    private func anchorMarker(_ anchor: VenueAnchor, _ g: VenueCanvasGeometry) -> some View {
        let center = g.center(of: anchor.square)
        return Text(Self.markerText(anchor))
            .font(.caption.weight(.bold))
            .foregroundStyle(Color.white)
            .frame(width: Self.markerDiameter, height: Self.markerDiameter)
            .background(Color(white: 0.1), in: Circle())
            .overlay(Circle().stroke(Color.white, lineWidth: anchor.square == selectedAnchorSquare ? 3 : 1))
            .position(x: center.x, y: center.y)
    }

    private func isMismatched(_ anchor: VenueAnchor) -> Bool {
        guard let sitsIn = layout.zoneID(at: anchor.square) else { return false }
        return sitsIn != anchor.zoneID
    }

    /// "A1" for an ESP32, "S" for a station phone.
    static func markerText(_ anchor: VenueAnchor) -> String {
        switch anchor.kind {
        case .esp32(let id): "A\(id)"
        case .stationPhone: "S"
        }
    }
}
