import SwiftUI

/// The Medic home's always-on "Venue" section: the plan with zone counts, name chips, anchors (online/silent)
/// and the SOS zones outlined in red, then everyone by zone with ages. A 1 s `TimelineView` refreshes only
/// ages and anchor silence; no appearance effects (it is rendered by the ImageRenderer smoke tests).
struct MedicVenueOverview: View {
    let layout: VenueLayout
    let store: CheckInStore
    let heartbeats: [UInt8: Date]
    var sosZoneIDs: Set<UInt8> = []
    var catalog: ZoneCatalog = .standard

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Venue")
                .font(.title3.weight(.bold))
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                mapCard(VenueOverviewPresentation(
                    layout: layout, store: store, heartbeats: heartbeats, sosZoneIDs: sosZoneIDs,
                    catalog: catalog, now: context.date
                ))
            }
            ZoneDirectoryView(store: store, catalog: catalog)
        }
    }

    private func mapCard(_ overview: VenueOverviewPresentation) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !overview.who.isEmpty {
                Text(overview.who.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if !layout.areas.isEmpty {
                ZoneMapView(
                    layout: layout, catalog: catalog, counts: overview.who.zoneCounts,
                    names: overview.namesByZone, anchors: overview.anchors, sosZoneIDs: overview.sosZoneIDs
                )
            }
            if let line = overview.anchorsLine {
                Text("Anchors: \(line)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(MedicView.cardColor, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
