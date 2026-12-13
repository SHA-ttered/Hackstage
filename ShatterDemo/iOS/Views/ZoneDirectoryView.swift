import SwiftUI

/// Everyone by zone, one card per zone: "Bar · 3" and a row per person. Used by the Medic Venue overview,
/// Friends (attendee) and the Station screen, so they look the same.
struct ZoneDirectoryView: View {
    let store: CheckInStore
    var ownName: UserName?
    var preferredZoneID: UInt8?
    var catalog: ZoneCatalog = .standard
    var emptyText = "No one has checked in yet"

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let directory = ZoneDirectoryPresentation(
                store: store, catalog: catalog, now: context.date, ownName: ownName, preferredZoneID: preferredZoneID
            )
            VStack(alignment: .leading, spacing: 16) {
                if directory.sections.isEmpty {
                    Text(emptyText).font(.body).foregroundStyle(.secondary)
                }
                ForEach(directory.sections, id: \.zoneID) { sectionView($0) }
            }
        }
    }

    private func sectionView(_ section: ZoneDirectoryPresentation.Section) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(section.header)
                .font(.headline)
                .padding(16)
                .accessibilityAddTraits(.isHeader)
            ForEach(section.people, id: \.name) { person in
                Divider().padding(.leading, 16)
                Text(person.text)
                    .font(.body.monospacedDigit())
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.horizontal, 16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(MedicView.cardColor, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
