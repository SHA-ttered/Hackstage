import SwiftUI

/// Step 2: drag a rectangle on the grid, then pick its zone from the fixed list. Empty squares are not part of the venue.
struct VenueZonesStep: View {
    @Binding var editor: VenueEditor
    @State private var pending: PendingArea?

    struct PendingArea: Equatable {
        let start: GridSquare
        let end: GridSquare
    }

    var body: some View {
        VenueZonesContent(
            editor: editor,
            onDrag: { pending = PendingArea(start: $0, end: $1) },
            onDelete: { editor = editor.removingArea(zoneID: $0) }
        )
        .confirmationDialog("Which zone is this?", isPresented: pendingBinding, titleVisibility: .visible, presenting: pending) { area in
            ForEach(editor.catalog.zones) { zone in
                Button(zone.name) { editor = editor.addingArea(zoneID: zone.id, from: area.start, to: area.end) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Drawing a zone again replaces its rectangle.")
        }
    }

    private var pendingBinding: Binding<Bool> {
        Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })
    }
}

/// The Zones step without its zone dialog: plain values and closures (rendered by the smoke tests).
struct VenueZonesContent: View {
    let editor: VenueEditor
    let onDrag: (GridSquare, GridSquare) -> Void
    let onDelete: (UInt8) -> Void

    var body: some View {
        VStack(spacing: 8) {
            Text("Drag on the plan to draw a zone, then pick its name.")
                .font(.footnote)
                .foregroundStyle(Color(red: 235 / 255, green: 235 / 255, blue: 245 / 255, opacity: 0.6))
                .padding(.horizontal)
            VenueCanvas(layout: editor.layout, catalog: editor.catalog,
                        onDrag: onDrag)
                .padding(.horizontal)
            areaList
        }
    }

    private var areaList: some View {
        List {
            ForEach(editor.layout.areas, id: \.zoneID) { area in
                Text(Self.rowText(area, catalog: editor.catalog))
                    .frame(minHeight: 44, alignment: .leading)
                    .swipeActions {
                        Button("Delete", role: .destructive) { onDelete(area.zoneID) }
                    }
            }
            if !editor.zonesWithoutArea.isEmpty {
                Text("Not drawn yet: " + editor.zonesWithoutArea.map(\.name).joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.plain)
    }

    /// "Bar · 3 × 2 squares".
    static func rowText(_ area: ZoneArea, catalog: ZoneCatalog) -> String {
        let name = catalog.zone(id: area.zoneID)?.name ?? "Zone \(area.zoneID)"
        return "\(name) · \(area.columns) × \(area.rows) squares"
    }
}
