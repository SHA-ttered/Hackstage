import SwiftUI

/// UWB arrow and live distance, shown once the medic is in UWB range.
/// Under 1 m (with a heading) it turns into the "You've reached them" check.
/// The background that turns green lives in `MedicSOSView` (`FinderBackdrop`).
struct UWBCompassView: View {
    let reading: UWBReading?
    /// Smaller layout for the Medic card; the full-screen finder uses the default.
    var compact: Bool = false
    /// What the iPhone needs before it can show a direction; replaces "Sweep phone slowly" while there is no heading.
    var coaching: UWBCoaching? = nil
    /// The "Ultra Wideband · in range" line under the full layout; the Medic's SOS page leaves it out.
    var showsFootnote: Bool = true

    var body: some View {
        let p = CompassPresentation(reading: reading)
        let arrived = Self.hasArrived(reading)
        let distance = arrived ? "Here" : p.distanceText
        let direction = Self.directionText(p, arrived: arrived, coaching: reading?.hasHeading == true ? nil : coaching)
        Group {
            if compact {
                VStack(spacing: 12) {
                    pointer(p, arrived: arrived, size: 120)
                        .frame(height: 150)
                    VStack(spacing: 2) {
                        Text(distance)
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(direction)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 24) {
                    pointer(p, arrived: arrived, size: 230)
                        .frame(width: 300, height: 300)
                    VStack(spacing: 4) {
                        Text(distance)
                            .font(.system(size: 76, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .contentTransition(.numericText())
                        Text(direction)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    if showsFootnote {
                        Text("Ultra Wideband · in range")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.top, 8)
                    }
                }
            }
        }
        .animation(.snappy, value: distance)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func pointer(_ p: CompassPresentation, arrived: Bool, size: CGFloat) -> some View {
        ZStack {
            if arrived {
                ArrivedMark(size: size * 0.78)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            } else if let angle = p.arrowRadians {
                FinderArrow()
                    .fill(.primary)
                    .frame(width: size, height: size)
                    .rotationEffect(.radians(angle))
                    .animation(.spring(response: 0.5, dampingFraction: 0.85), value: angle)
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            } else {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: size * 0.3, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.5, dampingFraction: 0.9), value: arrived)
        .animation(.spring(response: 0.5, dampingFraction: 0.9), value: p.arrowRadians == nil)
    }

    /// Same rule as `CompassPresentation`'s "You're there" hint: under 1 m with a heading.
    static func hasArrived(_ reading: UWBReading?) -> Bool {
        guard let reading, let distance = reading.distance else { return false }
        return distance < CompassPresentation.closeEnoughMeters && reading.hasHeading
    }

    static func directionText(_ p: CompassPresentation, arrived: Bool, coaching: UWBCoaching? = nil) -> String {
        if arrived { return "You've reached them" }
        if let coaching { return coaching.text }
        if let hint = p.hint { return hint }
        guard let radians = p.arrowRadians else { return "" }
        var degrees = radians * 180 / .pi
        while degrees > 180 { degrees -= 360 }
        while degrees < -180 { degrees += 360 }
        let side = degrees >= 0 ? "right" : "left"
        switch abs(degrees) {
        case ..<15: return "Straight ahead"
        case ..<60: return "Ahead, to your \(side)"
        case ..<135: return "Turn \(side)"
        default: return "Behind you"
        }
    }
}

/// White disc with a green check and a soft halo: the medic has reached the person.
private struct ArrivedMark: View {
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var halo = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white, lineWidth: 3)
                .frame(width: size, height: size)
                .scaleEffect(halo ? 1.6 : 1)
                .opacity(halo ? 0 : 0.55)
            Circle()
                .fill(.white)
                .frame(width: size, height: size)
            Image(systemName: "checkmark")
                .font(.system(size: size * 0.45, weight: .bold))
                .foregroundStyle(Color(hex: "#1E7F3A"))
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.timingCurve(0.2, 0.6, 0.3, 1, duration: 1.8).repeatForever(autoreverses: false)) {
                halo = true
            }
        }
    }
}

/// The finder arrow from the approved mockups (rounded arrowhead with a notched tail), pointing up.
struct FinderArrow: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 120
        let originX = rect.midX - 60 * scale
        let originY = rect.midY - 60 * scale
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: originX + x * scale, y: originY + y * scale)
        }
        var path = Path()
        path.move(to: pt(60, 10))
        path.addQuadCurve(to: pt(65, 15), control: pt(63, 10))
        path.addLine(to: pt(101, 99))
        path.addQuadCurve(to: pt(96, 103), control: pt(103, 106))
        path.addLine(to: pt(63, 88))
        path.addQuadCurve(to: pt(57, 88), control: pt(60, 87))
        path.addLine(to: pt(24, 103))
        path.addQuadCurve(to: pt(19, 99), control: pt(17, 106))
        path.addLine(to: pt(55, 15))
        path.addQuadCurve(to: pt(60, 10), control: pt(57, 10))
        path.closeSubpath()
        return path
    }
}
