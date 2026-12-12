import SwiftUI

/// Medic card: which ESP32 nodes and steward phones are online and hearing the SOS. Tap to fold.
/// The first thing to look at when testing hardware: a board that never appears is not powered or not
/// in range; one marked "not in layout" was flashed with the wrong id.
struct ListenersPanel: View {
    let heard: [HeardRecord]
    let venue: VenueConfig
    @AppStorage("listenersPanelExpanded") private var isExpanded = true

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let rows = ListenerStatus.rows(heard: heard, venue: venue, now: context.date)
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { isExpanded.toggle() }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Listeners").font(.headline)
                            Text(ListenerStatus.summary(rows)).font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isExpanded ? 0 : -90))
                    }
                    .padding(16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(isExpanded ? "Hides the listener list" : "Shows the listener list")
                if isExpanded {
                    ForEach(rows) { row in
                        Divider().padding(.leading, 42)
                        ListenerRow(status: row)
                    }
                }
            }
            .background(MedicView.cardColor, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
}

private struct ListenerRow: View {
    let status: ListenerStatus

    var body: some View {
        HStack(spacing: 14) {
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)
                .padding(.leading, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(status.label).font(.subheadline.weight(.semibold))
                Text(status.detail)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch status.state {
        case .hearing: Color(hex: "#30D158")
        case .noSOS: Color(hex: "#FFD60A")
        case .silent: Color.gray
        }
    }
}
