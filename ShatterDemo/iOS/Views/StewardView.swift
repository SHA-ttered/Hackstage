import SwiftUI

/// Steward screen (kept on, foreground): scanning status, zone tag, relayed SOS cards.
struct StewardView: View {
    let packets: [SOSPacket]
    let zoneName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ProgressView()
                Text("Relaying SOS beacons nearby").font(.headline)
                Spacer()
                Text("Zone \(zoneName)")
                    .font(.caption.bold())
                    .padding(6)
                    .background(Color.blue.opacity(0.15), in: Capsule())
            }
            Text("Keep this screen on.").font(.caption).foregroundStyle(.secondary)
            if packets.isEmpty {
                ContentUnavailableView("No SOS nearby", systemImage: "antenna.radiowaves.left.and.right")
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(packets, id: \.sosID) { StewardCard(presentation: StewardCardPresentation(packet: $0)) }
                    }
                }
            }
        }
    }
}

private struct StewardCard: View {
    let presentation: StewardCardPresentation

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(presentation.title).font(.headline)
                Text("\(presentation.zoneText) · \(presentation.rssiText)")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Text(presentation.statusText)
                .font(.caption.bold())
                .foregroundStyle(presentation.isCancelled ? Color.gray : Color.red)
        }
        .padding()
        .background(
            (presentation.isCancelled ? Color.gray : Color.red).opacity(0.12),
            in: RoundedRectangle(cornerRadius: 12)
        )
    }
}
