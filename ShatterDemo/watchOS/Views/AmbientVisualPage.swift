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
        switch style {
        case .pulse:
            let beat = 0.6 + 0.4 * abs(sin(time * 2))
            RadialGradient(colors: colors, center: .center, startRadius: 0, endRadius: 140 * beat)
        case .wave:
            let shift = sin(time * 1.5)
            LinearGradient(colors: colors,
                           startPoint: UnitPoint(x: 0.5 + 0.5 * shift, y: 0),
                           endPoint: UnitPoint(x: 0.5 - 0.5 * shift, y: 1))
        case .flood, nil:
            LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
        }
    }
}
