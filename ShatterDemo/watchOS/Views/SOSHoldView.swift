import SwiftUI

/// Left page: 3s hold ring → 5s stop window (Cancel) → Active Red with "I'm OK".
struct SOSHoldView: View {
    static let ringWidth: CGFloat = 10

    let state: SOSState
    let medicIsNearby: Bool
    let showCancelledBanner: Bool
    let onEvent: (SOSFlow.Event) -> Void

    var body: some View {
        let p = SOSPresentation(state: state)
        let tint = Color.sosTone(p.tone)
        VStack(spacing: 6) {
            if medicIsNearby {
                Label("Medic close — open your phone", systemImage: "cross.case.fill")
                    .font(.caption2.bold())
                    .foregroundStyle(.green)
            } else if showCancelledBanner {
                Text("SOS cancelled").font(.caption2).foregroundStyle(.secondary)
            }
            ZStack {
                Circle().stroke(tint.opacity(0.25), lineWidth: Self.ringWidth)
                Circle()
                    .trim(from: 0, to: p.ringProgress)
                    .stroke(tint, style: StrokeStyle(lineWidth: Self.ringWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Circle().fill(tint.opacity(p.tone == .alert ? 0.9 : 0.15)).padding(Self.ringWidth + 2)
                Text(p.title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(p.tone == .alert ? .white : .primary)
                    .padding(18)
            }
            .contentShape(Circle())
            .sosHoldGesture(state: state, onEvent: onEvent)
            .accessibilityLabel(p.title)
            .accessibilityHint(p.subtitle)

            if p.showsCancel {
                Button("Cancel") { onEvent(.cancelTapped) }.tint(.gray)
            } else if p.showsImOK {
                Button("I'm OK") { onEvent(.imOKTapped) }.tint(.green)
            } else {
                Text(p.subtitle).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
