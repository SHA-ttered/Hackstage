import SwiftUI

/// Medic SOS page: where the person is. Full size (zone name, age, small map with their zone outlined and
/// named) while the radar hears nothing; one line ("Bar · 8 s ago") once the radar or UWB has taken over.
struct ZoneCard: View {
    static let cardRadius: CGFloat = 24
    static let minimumTapHeight: CGFloat = 44

    let incident: Incident
    let checkIn: CheckIn?
    let layout: VenueLayout
    var catalog: ZoneCatalog = .standard
    var compact = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let zone = SOSZonePresentation(incident: incident, checkIn: checkIn, now: context.date, catalog: catalog)
            Group {
                if compact { compactLine(zone) } else { full(zone) }
            }
            .padding(compact ? 12 : 16)
            .frame(maxWidth: .infinity, minHeight: Self.minimumTapHeight, alignment: .leading)
            .background(MedicView.cardColor, in: RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(zone.location.accessibilityLabel)
        }
    }

    private func compactLine(_ zone: SOSZonePresentation) -> some View {
        Label(zone.compactLine, systemImage: "mappin.and.ellipse")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
    }

    private func full(_ zone: SOSZonePresentation) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Label(zone.location.headline, systemImage: "mappin.and.ellipse")
                    .font(.title3.weight(.bold))
                if let subtitle = zone.location.subtitle {
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if !layout.areas.isEmpty {
                ZoneMapView(layout: layout, catalog: catalog, highlightedZoneID: zone.zoneID)
                    .frame(maxHeight: 220)
            }
        }
    }
}
