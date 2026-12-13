import SwiftUI

/// Left page: compact red SOS circle → expands to fill the screen while held → full-red 5s countdown
/// → calm dark-background Active state (never full-screen red once active) with "I'm OK".
struct SOSHoldView: View {
    static let sosRed = Color(hex: "#D9301F")

    let state: SOSState
    var zoneName: String?
    let medicIsNearby: Bool
    let showCancelledBanner: Bool
    let onEvent: (SOSFlow.Event) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulseBeacon = false

    private enum Phase: Equatable { case idle, holding, countdown, active }

    private var phase: Phase {
        switch state {
        case .idle: .idle
        case .holding: .holding
        case .countdown: .countdown
        case .active: .active
        }
    }

    var body: some View {
        GeometryReader { geo in
            let p = SOSPresentation(state: state)
            let diameter = Self.circleDiameter(for: geo.size)
            let cover = Self.coverScale(diameter: diameter, size: geo.size)
            let scale = Self.circleScale(for: state, cover: cover)

            ZStack {
                Color.black.ignoresSafeArea()

                // Expanding red fill: grows from the idle circle to cover the whole watch face
                // during hold & countdown, then retracts cleanly once SOS becomes active.
                if phase != .active {
                    Circle()
                        .fill(Self.sosRed)
                        .frame(width: diameter, height: diameter)
                        .scaleEffect(scale)
                        .animation(scaleAnimation, value: scale)
                        .allowsHitTesting(false)
                }

                // Keep `holdLayer` permanently mounted so `SOSHoldGesture`'s 20 Hz ticker and
                // `SOSHoldDriver` stay alive through `.holding` -> `.countdown` (5..1 -> `.active`).
                holdLayer(diameter: diameter, presentation: p)
                    .opacity(phase == .idle || phase == .holding ? 1 : 0)
                    .allowsHitTesting(phase == .idle || phase == .holding)

                if case .countdown(let secondsLeft) = state {
                    countdownLayer(secondsLeft)
                        .transition(.opacity)
                } else if case .active = state {
                    activeLayer
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.easeInOut(duration: 0.3), value: phase)
        }
        .ignoresSafeArea()
        .toolbar(phase == .countdown ? .hidden : .visible, for: .navigationBar)
    }

    // MARK: - Hold & Idle

    private func holdLayer(diameter: CGFloat, presentation: SOSPresentation) -> some View {
        let isIdle = phase == .idle
        return ZStack {
            // Invisible hit target matching the circle (expands hit area slightly while holding)
            Circle()
                .fill(Color.clear)
                .frame(width: diameter, height: diameter)
                .contentShape(Circle())
                .overlay {
                    Text("SOS")
                        .font(.system(size: diameter * 0.28, weight: .heavy))
                        .tracking(-0.5)
                        .foregroundStyle(.white)
                        .opacity(isIdle ? 1 : 0)
                        .animation(.easeOut(duration: 0.18), value: isIdle)
                }
                .sosHoldGesture(state: state, onEvent: onEvent)
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(presentation.title)
                .accessibilityHint(presentation.subtitle)

            VStack {
                if showCancelledBanner && isIdle {
                    Label("SOS cancelled", systemImage: "checkmark.circle.fill")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.green)
                        .padding(.top, 14)
                }
                Spacer()
                if isIdle {
                    Text("Hold for help")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 12)
                } else {
                    VStack(spacing: 2) {
                        Text("Keep holding")
                            .font(.headline)
                        Text("Release to cancel")
                            .font(.caption2)
                            .opacity(0.85)
                    }
                    .foregroundStyle(.white)
                    .padding(.bottom, 14)
                }
            }
            .allowsHitTesting(false)
        }
    }

    // MARK: - Countdown (full red screen)

    private func countdownLayer(_ secondsLeft: Int) -> some View {
        VStack(spacing: 2) {
            Text("Sending SOS in")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.88))
                .padding(.top, 20)

            Spacer(minLength: 0)

            Text("\(secondsLeft)")
                .font(.system(size: 62, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText(countsDown: true))
                .animation(.snappy, value: secondsLeft)

            Spacer(minLength: 0)

            Button {
                onEvent(.cancelTapped)
            } label: {
                Text("Cancel")
                    .font(.headline)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(.white, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
        }
    }

    // MARK: - Active (true black OLED background, NOT full red)

    private var activeLayer: some View {
        VStack(spacing: 8) {
            if medicIsNearby {
                Label("Medic is close", systemImage: "cross.case.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.green, in: Capsule())
                    .padding(.top, 16)
            } else {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Self.sosRed)
                        .frame(width: 8, height: 8)
                        .scaleEffect(pulseBeacon ? 1.25 : 0.85)
                        .opacity(pulseBeacon ? 1 : 0.55)
                    Text("SOS sent")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color(hex: "#FF453A"))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Self.sosRed.opacity(0.16), in: Capsule())
                .padding(.top, 16)
            }

            Spacer(minLength: 2)

            VStack(spacing: 4) {
                Text(medicIsNearby ? "Look up and wave" : "Help is on the way")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                if let caption = SOSPresentation.zoneCaption(zoneName: zoneName) {
                    Text(caption)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                }
                Text(medicIsNearby ? "Open your phone so they can find you" : "Keep your phone with you")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 10)

            Spacer(minLength: 4)

            Button {
                onEvent(.imOKTapped)
            } label: {
                Text("I'm OK")
                    .font(.headline)
                    .foregroundStyle(.black)   // black on green: white was 2:1 (AGENTS.md UI rules)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.green, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                pulseBeacon = true
            }
        }
        .onDisappear { pulseBeacon = false }
    }

    // MARK: - Geometry Helpers (tested)

    /// Compact idle diameter proportional to the watch face so it never overwhelms 40mm–49mm screens.
    static func circleDiameter(for size: CGSize) -> CGFloat {
        min(max(min(size.width, size.height) * 0.54, 86), 112)
    }

    /// Scale at which a centered circle of `diameter` covers the farthest corner of the watch screen.
    static func coverScale(diameter: CGFloat, size: CGSize) -> CGFloat {
        guard diameter > 0 else { return 1 }
        let cornerDistance = hypot(size.width / 2, size.height / 2)
        return max(1, (cornerDistance / (diameter / 2)) * 1.08)
    }

    /// Target scale per state. While holding it is already `cover`: the growth itself is the single
    /// `.sosHoldFill` animation started on press (smoothstep over the 3 s hold), not per-tick progress.
    static func circleScale(for state: SOSState, cover: CGFloat) -> CGFloat {
        switch state {
        case .idle, .active:
            return 1
        case .holding, .countdown:
            return cover
        }
    }

    private var scaleAnimation: Animation {
        switch phase {
        case .idle: .spring(response: 0.45, dampingFraction: 0.88)
        case .holding: .sosHoldFill
        case .countdown, .active: .easeOut(duration: 0.25)
        }
    }
}
