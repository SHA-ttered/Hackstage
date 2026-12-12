import SwiftUI

/// BLE RSSI hot/cold meter (works while the attendee's phone is locked).
struct RadarView: View {
    let level: ProximityLevel

    private var color: Color {
        switch level {
        case .lost: .gray
        case .cold: .blue
        case .warm: .yellow
        case .hot: .orange
        case .onTop: .red
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                ForEach(1...4, id: \.self) { ring in
                    Circle()
                        .stroke(ring <= level.rawValue ? color : Color.gray.opacity(0.25), lineWidth: 6)
                        .padding(CGFloat(4 - ring) * 24)
                }
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.largeTitle)
                    .foregroundStyle(color)
            }
            .frame(width: 220, height: 220)
            Text(level.label).font(.title.bold()).foregroundStyle(color)
            Text("Walk toward warmer").font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Signal \(level.label)")
    }
}
