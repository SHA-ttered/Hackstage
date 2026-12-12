import SwiftUI

/// Tab 1: buttonless, edge-to-edge show visuals; a dim ring when the wrist is down.
struct AmbientVisualPage: View {
    static let ringWidth: CGFloat = 10

    let cue: ShowCue?
    let isLuminanceReduced: Bool

    var body: some View {
        let p = AmbientPresentation(cue: cue, isLuminanceReduced: isLuminanceReduced)
        let colors = p.colorHexes.map(Color.init(hex:))
        ZStack {
            if p.ringOnly {
                Color.black
                Circle()
                    .stroke(AngularGradient(colors: colors + [colors[0]], center: .center), lineWidth: Self.ringWidth)
                    .padding(Self.ringWidth)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                    visual(colors: colors, style: scene?.style, time: context.date.timeIntervalSinceReferenceDate)
                }
                .animation(.easeInOut(duration: 0.7), value: cue?.sceneID)
            }
            Text(p.sceneName)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.7))
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 6)
        }
        .opacity(p.opacity)
        .ignoresSafeArea()
        .accessibilityLabel("Show visuals: \(p.sceneName)")
    }

    private var scene: ShowScene? { cue.flatMap { ShowPackData.scene($0.sceneID) } }

    @ViewBuilder
    private func visual(colors: [Color], style: ShowScene.Style?, time: TimeInterval) -> some View {
        let primary = colors.first ?? .black
        let accent = colors.last ?? primary

        switch style {
        case .pulse:
            let beat = 0.55 + 0.45 * pow(abs(sin(time * 2.2)), 1.6)
            let ring1 = (time * 0.55).truncatingRemainder(dividingBy: 1)
            let ring2 = (time * 0.55 + 0.5).truncatingRemainder(dividingBy: 1)
            ZStack {
                RadialGradient(
                    colors: [accent, primary, .black],
                    center: .center,
                    startRadius: 4,
                    endRadius: 135 * beat
                )
                Circle()
                    .stroke(accent.opacity((1 - ring1) * 0.55), lineWidth: 2.5)
                    .scaleEffect(0.25 + ring1 * 1.15)
                Circle()
                    .stroke(primary.opacity((1 - ring2) * 0.45), lineWidth: 2)
                    .scaleEffect(0.25 + ring2 * 1.15)
            }

        case .wave:
            let x1 = sin(time * 0.9) * 34
            let y1 = cos(time * 0.7) * 42
            let x2 = cos(time * 0.8) * 38
            let y2 = sin(time * 1.1) * 36
            ZStack {
                LinearGradient(
                    colors: colors,
                    startPoint: UnitPoint(x: 0.5 + 0.4 * sin(time * 0.8), y: 0),
                    endPoint: UnitPoint(x: 0.5 - 0.4 * sin(time * 0.8), y: 1)
                )
                Circle()
                    .fill(accent.opacity(0.45))
                    .frame(width: 130, height: 130)
                    .blur(radius: 28)
                    .offset(x: x1, y: y1)
                Circle()
                    .fill(primary.opacity(0.4))
                    .frame(width: 110, height: 110)
                    .blur(radius: 24)
                    .offset(x: -x2, y: -y2)
            }

        case .flood, nil:
            let breath = 0.82 + 0.18 * sin(time * 1.4)
            let drift = sin(time * 0.6) * 0.25
            ZStack {
                LinearGradient(
                    colors: colors,
                    startPoint: UnitPoint(x: 0.5 + drift, y: 0),
                    endPoint: UnitPoint(x: 0.5 - drift, y: 1)
                )
                RadialGradient(
                    colors: [accent.opacity(0.55 * breath), .clear],
                    center: .center,
                    startRadius: 6,
                    endRadius: 115 * breath
                )
            }
        }
    }
}
