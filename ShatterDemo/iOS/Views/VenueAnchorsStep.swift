import SwiftUI

/// Step 3: tap a square to place an ESP32 (1-3) or a station phone, set the radius, see the coverage.
struct VenueAnchorsStep: View {
    @Binding var editor: VenueEditor
    @State private var tappedSquare: GridSquare?
    @State private var selected: GridSquare?
    @State private var hint: String?

    var body: some View {
        VenueAnchorsContent(
            editor: editor, selected: selected, hint: hint,
            onTap: tapped, onSelect: { selected = $0 },
            onRadius: { editor = editor.settingRadius($0, forAnchorAt: $1) },
            onZone: { editor = editor.settingZone($0, forAnchorAt: $1) },
            onDelete: { square in
                editor = editor.removingAnchor(at: square)
                if selected == square { selected = nil }
            }
        )
        .confirmationDialog("Place at this square", isPresented: dialogBinding, titleVisibility: .visible) {
            ForEach(Self.kinds.indices, id: \.self) { index in
                let kind = Self.kinds[index]
                Button(Self.title(kind, placed: editor.layout.anchors.contains { $0.kind == kind })) { place(kind) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    static let kinds: [VenueAnchor.Kind] = VenueEditor.esp32IDs.map { .esp32(id: $0) } + [.stationPhone]

    static func title(_ kind: VenueAnchor.Kind, placed: Bool) -> String {
        let name = VenueAnchor(kind: kind, zoneID: 0, square: GridSquare(column: 0, row: 0)).label
        return placed ? "\(name) (move here)" : name
    }

    // MARK: Actions

    private func tapped(_ square: GridSquare) {
        hint = nil
        if editor.layout.anchors.contains(where: { $0.square == square }) {
            selected = square
        } else if editor.layout.zoneID(at: square) == nil {
            hint = "Draw a zone here first (step Zones)."
        } else {
            tappedSquare = square
        }
    }

    private func place(_ kind: VenueAnchor.Kind) {
        guard let square = tappedSquare else { return }
        editor = editor.placingAnchor(kind: kind, at: square)
        selected = square
    }

    private var dialogBinding: Binding<Bool> {
        Binding(get: { tappedSquare != nil }, set: { if !$0 { tappedSquare = nil } })
    }
}

/// The Anchors step without its placement dialog: plain values and closures (rendered by the smoke tests).
struct VenueAnchorsContent: View {
    let editor: VenueEditor
    let selected: GridSquare?
    let hint: String?
    let onTap: (GridSquare) -> Void
    let onSelect: (GridSquare) -> Void
    let onRadius: (Double, GridSquare) -> Void
    let onZone: (UInt8, GridSquare) -> Void
    let onDelete: (GridSquare) -> Void

    var body: some View {
        let summary = editor.summary()
        VStack(spacing: 8) {
            VenueCanvas(layout: editor.layout, catalog: editor.catalog, showsAnchors: true,
                        selectedAnchorSquare: selected, onTap: onTap)
                .padding(.horizontal)
            legendAndSummary(summary)
            anchorList
        }
    }

    private func legendAndSummary(_ summary: VenueEditor.Summary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(summary.coverageLabel)
                .font(.headline)
                .foregroundStyle(summary.warnings.isEmpty && editor.layout.coveragePercent == 100
                                 ? VenueCanvas.coveredGreen : Color.white)
            if !editor.layout.uncoveredSquares.isEmpty {
                Label("Hatched squares: Not covered", systemImage: "square.dashed")
                    .font(.footnote)
            }
            ForEach(summary.warnings, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(VenueCanvas.warningOrange)
            }
            if let hint { Text(hint).font(.footnote).foregroundStyle(VenueCanvas.warningOrange) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
        .accessibilityElement(children: .combine)
    }

    private var anchorList: some View {
        List {
            ForEach(editor.layout.anchors, id: \.square) { anchor in
                VenueAnchorRow(anchor: anchor, catalog: editor.catalog, isSelected: anchor.square == selected,
                               onRadius: { onRadius($0, anchor.square) },
                               onZone: { onZone($0, anchor.square) })
                    .contentShape(Rectangle())
                    .onTapGesture { onSelect(anchor.square) }
                    .swipeActions {
                        Button("Delete", role: .destructive) { onDelete(anchor.square) }
                    }
            }
            if editor.layout.anchors.isEmpty {
                Text("Tap a square on the plan to place an anchor.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.plain)
    }
}

/// One anchor in the list: name, zone menu, and a radius slider (also the way to edit it with VoiceOver).
struct VenueAnchorRow: View {
    let anchor: VenueAnchor
    let catalog: ZoneCatalog
    let isSelected: Bool
    let onRadius: (Double) -> Void
    let onZone: (UInt8) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(anchor.label).font(.headline)
                Spacer()
                Menu {
                    ForEach(catalog.zones) { zone in Button(zone.name) { onZone(zone.id) } }
                } label: {
                    Text(catalog.zone(id: anchor.zoneID)?.name ?? "Zone \(anchor.zoneID)")
                        .frame(minHeight: 44)
                }
                .accessibilityLabel("\(anchor.label) zone")
                if isSelected { Image(systemName: "checkmark.circle.fill").accessibilityLabel("Selected") }
            }
            HStack {
                Slider(value: Binding(get: { anchor.radiusMetres }, set: onRadius),
                       in: VenueAnchor.minRadiusMetres...VenueAnchor.maxRadiusMetres, step: 1)
                    .frame(minHeight: 44)
                    .accessibilityLabel("\(anchor.label) radius")
                    .accessibilityValue("\(VenueEditor.metresText(anchor.radiusMetres)) metres")
                Text("\(VenueEditor.metresText(anchor.radiusMetres)) m").monospacedDigit()
            }
        }
    }
}
