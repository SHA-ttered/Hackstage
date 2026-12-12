import SwiftUI

/// Tab 1: buttonless, edge-to-edge show visuals.
/// Uses peak-luminance full-screen fills + additive white cores when awake so the OLED outputs
/// maximum brightness for the Watch's current backlight setting, and pure `#000000` during `.blackout` pauses.
struct AmbientVisualPage: View {
    static let ringWidth: CGFloat = 10

    let cue: ShowCue?
    let isLuminanceReduced: Bool

    var body: some View {
        let p = AmbientPresentation(cue: cue, isLuminanceReduced: isLuminanceReduced)
        let colors = p.colorHexes.map(Color.init(hex:))
        let isBlackout = scene?.style == .blackout

        ZStack {
            if isBlackout {
                Color.black
            } else if p.ringOnly {
                Color.black
                Circle()
                    .stroke(AngularGradient(colors: colors + [colors[0]], center: .center), lineWidth: Self.ringWidth)
                    .padding(Self.ringWidth)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                    visual(colors: colors, style: scene?.style, time: context.date.timeIntervalSinceReferenceDate)
                }
                .animation(.easeInOut(duration: 0.6), value: cue?.sceneID)
            }

            if !isBlackout {
                Text(p.sceneName)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.75))
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 6)
            }
        }
        .opacity(p.opacity)
        .ignoresSafeArea()
        .accessibilityLabel("Show visuals: \(p.sceneName)")
    }

    private var scene: ShowScene? { cue.flatMap { ShowPackData.scene($0.sceneID) } }

    @ViewBuilder
    private func visual(colors: [Color], style: ShowScene.Style?, time: TimeInterval) -> some View {
        let primary = colors.first ?? .black
        let mid = colors.dropFirst().first ?? primary
        let highlight = colors.last ?? mid

        switch style {
        case .blackout:
            Color.black

        case .pulse:
            let beat = 0.65 + 0.35 * pow(abs(sin(time * 2.4)), 1.4)
            let ring1 = (time * 0.6).truncatingRemainder(dividingBy: 1)
            let ring2 = (time * 0.6 + 0.5).truncatingRemainder(dividingBy: 1)
            ZStack {
                // Full-screen vivid base (no black vignette) for maximum OLED light output.
                RadialGradient(
                    colors: [.white.opacity(0.85 * beat), highlight, mid, primary],
                    center: .center,
                    startRadius: 2,
                    endRadius: 155 * beat
                )
                Circle()
                    .stroke(Color.white.opacity((1 - ring1) * 0.85), lineWidth: 3.5)
                    .scaleEffect(0.2 + ring1 * 1.2)
                    .blendMode(.plusLighter)
                Circle()
                    .stroke(highlight.opacity((1 - ring2) * 0.75), lineWidth: 3)
                    .scaleEffect(0.2 + ring2 * 1.2)
                    .blendMode(.plusLighter)
            }

        case .wave:
            let x1 = sin(time * 0.95) * 36
            let y1 = cos(time * 0.75) * 44
            let x2 = cos(time * 0.85) * 40
            let y2 = sin(time * 1.1) * 38
            ZStack {
                LinearGradient(
                    colors: [primary, mid, highlight],
                    startPoint: UnitPoint(x: 0.5 + 0.4 * sin(time * 0.8), y: 0),
                    endPoint: UnitPoint(x: 0.5 - 0.4 * sin(time * 0.8), y: 1)
                )
                Circle()
                    .fill(Color.white.opacity(0.45))
                    .frame(width: 140, height: 140)
                    .blur(radius: 26)
                    .offset(x: x1, y: y1)
                    .blendMode(.plusLighter)
                Circle()
                    .fill(highlight.opacity(0.6))
                    .frame(width: 125, height: 125)
                    .blur(radius: 22)
                    .offset(x: -x2, y: -y2)
                    .blendMode(.plusLighter)
            }

        case .flood, nil:
            let breath = 0.84 + 0.16 * sin(time * 1.6)
            let drift = sin(time * 0.65) * 0.25
            ZStack {
                LinearGradient(
                    colors: [primary, mid, highlight],
                    startPoint: UnitPoint(x: 0.5 + drift, y: 0),
                    endPoint: UnitPoint(x: 0.5 - drift, y: 1)
                )
                // Bright white-hot core pushes the OLED to maximum perceived brightness.
                RadialGradient(
                    colors: [.white.opacity(0.75 * breath), highlight.opacity(0.55 * breath), .clear],
                    center: .center,
                    startRadius: 6,
                    endRadius: 145 * breath
                )
                .blendMode(.plusLighter)
            }
        }
    }
}
