import SwiftUI

/// Find My-style UWB arrow and live distance.
struct UWBCompassView: View {
    let reading: UWBReading?

    var body: some View {
        let p = CompassPresentation(reading: reading)
        VStack(spacing: 16) {
            ZStack {
                Circle().stroke(Color.gray.opacity(0.25), lineWidth: 4)
                if let angle = p.arrowRadians {
                    Image(systemName: "location.north.fill")
                        .font(.system(size: 96))
                        .foregroundStyle(.green)
                        .rotationEffect(.radians(angle))
                        .animation(.easeOut(duration: 0.2), value: angle)
                } else {
                    Image(systemName: "questionmark")
                        .font(.system(size: 64))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 220, height: 220)
            Text(p.distanceText).font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
            if let hint = p.hint {
                Text(hint).font(.headline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
