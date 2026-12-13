import SwiftUI

/// BLE RSSI hot/cold dartboard (works while the attendee's phone is locked).
/// Heat only, no distance: Cold = small blue fill, Warm = orange, Hot = red, around a white target dot.
struct RadarView: View {
    let level: ProximityLevel
    /// Smaller layout for the Medic card; the full-screen finder uses the default.
    var compact: Bool = false
    /// The "Bluetooth · …" line under the full layout; the Medic's SOS page leaves it out.
    var showsFootnote: Bool = true

    private var heat: Color {
        switch level {
        case .lost: Color(white: 0.35)
        case .cold: Color(hex: "#0A84FF")
        case .warm: Color(hex: "#FF9F0A")
        case .hot, .onTop: Color(hex: "#FF453A")
        }
    }

    private var heatScale: CGFloat {
        switch level {
        case .lost: 0.12
        case .cold: 0.3
        case .warm: 0.62
        case .hot: 0.95
        case .onTop: 1
        }
    }

    private var hint: String {
        switch level {
        case .lost: "Looking for the signal"
        case .cold: "Keep moving to find the signal"
        case .warm: "Getting warmer"
        case .hot: "Very close"
        case .onTop: "They're right here"
        }
    }

    var body: some View {
        VStack(spacing: compact ? 12 : 20) {
            dartboard(size: compact ? 150 : 300)
            if compact {
                // Word and hint centred under the dartboard, one under the other (not at opposite edges).
                VStack(spacing: 2) {
                    Text(level.label)
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(heat)
                    Text(hint)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 4) {
                    Text(level.label)
                        .font(.system(size: 64, weight: .bold, design: .rounded))
                        .foregroundStyle(heat)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(hint)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                if showsFootnote {
                    Text("Bluetooth · distance shows once you're in UWB range")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 8)
                }
            }
        }
        .animation(.easeInOut(duration: 0.4), value: level)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Signal \(level.label)")
        .accessibilityValue(hint)
    }

    private func dartboard(size: CGFloat) -> some View {
        let dot = size * 0.0933
        return ZStack {
            Circle()
                .fill(heat)
                .opacity(0.9)
                .scaleEffect(heatScale)
                .animation(.spring(response: 0.9, dampingFraction: 0.85), value: level)
            ForEach(0..<3, id: \.self) { ring in
                Circle()
                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 1.5)
                    .padding(CGFloat(ring) * size / 6)
            }
            Circle()
                .fill(Color.black.opacity(0.35))
                .frame(width: dot + 8, height: dot + 8)
            Circle()
                .fill(.white)
                .frame(width: dot, height: dot)
        }
        .frame(width: size, height: size)
    }
}
