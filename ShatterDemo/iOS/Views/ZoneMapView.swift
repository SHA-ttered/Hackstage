import SwiftUI

/// A small plan of the venue drawn from a `VenueLayout`: one labelled rectangle per zone area.
/// The highlighted zone is outlined thick and white; zones differ by label (name, optional count), never by colour alone.
/// The Medic's Venue overview also passes anchors (online/silent), a few names per zone and the SOS zones
/// (outlined in SOS red and labelled "SOS"). Display only: it never decides a zone.
struct ZoneMapView: View {
    static let areaFill = Color(white: 0.17)
    static let areaStroke = Color(white: 0.4)
    static let highlightStroke = Color.white
    static let sosStroke = Color(hex: "#FF453A")
    static let onlineColor = Color(hex: "#30D158")
    static let silentColor = Color(white: 0.55)
    static let outlineWidth: CGFloat = 1
    static let highlightWidth: CGFloat = 3

    let layout: VenueLayout
    var catalog: ZoneCatalog = .standard
    var highlightedZoneID: UInt8?
    /// People per zone; a zone with people reads "Bar · 3".
    var counts: [UInt8: Int] = [:]
    /// Name chips per zone (a few, then "+N").
    var names: [UInt8: VenueOverviewPresentation.ZoneNames] = [:]
    /// Anchors drawn on their square.
    var anchors: [VenueOverviewPresentation.AnchorMarker] = []
    /// Zones with an active SOS: red outline plus "SOS" in the label.
    var sosZoneIDs: Set<UInt8> = []

    var body: some View {
        GeometryReader { geo in
            let cell = Self.cellSize(layout: layout, in: geo.size)
            ZStack(alignment: .topLeading) {
                ForEach(layout.areas, id: \.zoneID) { area in
                    areaView(area, cell: cell)
                }
                ForEach(Array(anchors.enumerated()), id: \.offset) { _, anchor in
                    anchorBadge(anchor)
                        .position(x: cell * (CGFloat(anchor.square.column) + 0.5),
                                  y: cell * (CGFloat(anchor.square.row) + 0.5))
                }
            }
            .frame(width: cell * CGFloat(layout.columns), height: cell * CGFloat(layout.rows), alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(Self.aspectRatio(layout), contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityLabel(
            layout: layout, catalog: catalog, highlightedZoneID: highlightedZoneID, counts: counts,
            anchors: anchors, sosZoneIDs: sosZoneIDs
        ))
    }

    /// Width over height of the plan; 1.4 when the layout is empty.
    static func aspectRatio(_ layout: VenueLayout) -> CGFloat {
        guard layout.columns > 0, layout.rows > 0 else { return 1.4 }
        return CGFloat(layout.columns) / CGFloat(layout.rows)
    }

    static func cellSize(layout: VenueLayout, in size: CGSize) -> CGFloat {
        guard layout.columns > 0, layout.rows > 0 else { return 0 }
        return min(size.width / CGFloat(layout.columns), size.height / CGFloat(layout.rows))
    }

    /// "Venue map. SOS in Bar. Bar, 3 people. Exit. Anchor 1 in Bar, online. Selected: Bar".
    static func accessibilityLabel(
        layout: VenueLayout, catalog: ZoneCatalog, highlightedZoneID: UInt8?, counts: [UInt8: Int],
        anchors: [VenueOverviewPresentation.AnchorMarker] = [], sosZoneIDs: Set<UInt8> = []
    ) -> String {
        let sos = layout.areas.filter { sosZoneIDs.contains($0.zoneID) }
            .compactMap { catalog.zone(id: $0.zoneID)?.name }.map { "SOS in \($0)" }
        let zones = layout.areas.compactMap { area -> String? in
            guard let name = catalog.zone(id: area.zoneID)?.name else { return nil }
            guard let count = counts[area.zoneID], count > 0 else { return name }
            return "\(name), \(count) \(count == 1 ? "person" : "people")"
        }
        let selected = highlightedZoneID.flatMap { catalog.zone(id: $0)?.name }.map { ". Selected: \($0)" } ?? ""
        return (["Venue map"] + sos + zones + anchors.map(\.accessibilityLabel)).joined(separator: ". ") + selected
    }

    private func areaView(_ area: ZoneArea, cell: CGFloat) -> some View {
        let isHighlighted = area.zoneID == highlightedZoneID
        let isSOS = sosZoneIDs.contains(area.zoneID)
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        let stroke = isSOS ? Self.sosStroke : (isHighlighted ? Self.highlightStroke : Self.areaStroke)
        return shape
            .fill(isHighlighted ? Color.white.opacity(0.22) : Self.areaFill)
            .overlay(shape.stroke(stroke, lineWidth: isHighlighted || isSOS ? Self.highlightWidth : Self.outlineWidth))
            .overlay { label(for: area, isHighlighted: isHighlighted, isSOS: isSOS) }
            .frame(width: cell * CGFloat(area.columns), height: cell * CGFloat(area.rows))
            .offset(x: cell * CGFloat(area.column), y: cell * CGFloat(area.row))
    }

    private func label(for area: ZoneArea, isHighlighted: Bool, isSOS: Bool) -> some View {
        let name = catalog.zone(id: area.zoneID)?.name ?? ""
        let count = counts[area.zoneID] ?? 0
        return VStack(spacing: 2) {
            if isSOS {
                Text("SOS")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(Self.sosStroke)
            }
            Text(count > 0 ? "\(name) · \(count)" : name)
                .font(.caption2.weight(isHighlighted || isSOS ? .bold : .regular))
                .foregroundStyle(isHighlighted ? Color.white : Color(white: 0.85))
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .multilineTextAlignment(.center)
            if let chips = names[area.zoneID]?.chips, !chips.isEmpty {
                nameChips(chips)
            }
        }
        .padding(2)
    }

    /// The chips in one row, else two rows, else left out (the count is in the label already).
    private func nameChips(_ chips: [String]) -> some View {
        ViewThatFits {
            HStack(spacing: 2) { chipViews(chips) }
            VStack(spacing: 2) {
                HStack(spacing: 2) { chipViews(Array(chips.prefix(2))) }
                HStack(spacing: 2) { chipViews(Array(chips.dropFirst(2))) }
            }
            Color.clear.frame(width: 0, height: 0)
        }
    }

    private func chipViews(_ chips: [String]) -> some View {
        ForEach(chips, id: \.self) { chip in
            Text(chip)
                .font(.system(size: 9, weight: .semibold).monospaced())
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 3)
                .padding(.vertical, 1)
                .background(Color(white: 0.3), in: Capsule())
        }
    }

    /// "A1" with a filled green dot when online, a grey ring when silent (shape and colour both differ).
    private func anchorBadge(_ anchor: VenueOverviewPresentation.AnchorMarker) -> some View {
        HStack(spacing: 3) {
            Circle()
                .fill(anchor.isOnline ? Self.onlineColor : Color.clear)
                .overlay(Circle().stroke(anchor.isOnline ? Self.onlineColor : Self.silentColor, lineWidth: 1.5))
                .frame(width: 7, height: 7)
            Text(anchor.label)
                .font(.system(size: 10, weight: .bold).monospaced())
                .foregroundStyle(anchor.isOnline ? Color.white : Self.silentColor)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(Color.black.opacity(0.85), in: Capsule())
        .overlay(Capsule().stroke(anchor.isOnline ? Self.onlineColor : Self.silentColor, lineWidth: 1))
        .fixedSize()
    }
}
