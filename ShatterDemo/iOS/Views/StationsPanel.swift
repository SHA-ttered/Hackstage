import SwiftUI

/// Medic ⋯ menu: is each station online or silent, and how many people it has. A dot plus text, never a dot alone.
struct StationsPanel: View {
    static let onlineColor = Color(hex: "#30D158")
    static let silentColor = Color(hex: "#FF9F0A")

    let heartbeats: [UInt8: Date]
    let expectedZoneIDs: [UInt8]
    let store: CheckInStore
    var catalog: ZoneCatalog = .standard

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let rows = StationStatus.rows(
                heartbeats: heartbeats, expectedZoneIDs: expectedZoneIDs, store: store, catalog: catalog, now: context.date
            )
            VStack(alignment: .leading, spacing: 0) {
                Text(StationStatus.summary(rows))
                    .font(.headline)
                    .padding(16)
                ForEach(rows) { row in
                    Divider().padding(.leading, 16)
                    StationRow(status: row)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(MedicView.cardColor, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
}

private struct StationRow: View {
    let status: StationStatus

    var body: some View {
        HStack(spacing: 14) {
            Circle()
                .fill(status.state == .online ? StationsPanel.onlineColor : StationsPanel.silentColor)
                .frame(width: 10, height: 10)
            Text(status.text).font(.body)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(status.accessibilityLabel)
    }
}
