import SwiftUI
import UIKit

/// Attendee screen: the SOS button and the status banners.
/// The full-screen hold / countdown / beacon is drawn by `SOSScreenOverlay` (added by `RootView`),
/// and the show controls and saved songs moved to `ShowControlsSheet` (demo menu).
struct AttendeeView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @ObservedObject var engine: ShowTimelineEngine
    @ObservedObject var bridge: PresentationBridgeService

    var body: some View {
        let isIdle = coordinator.sosState == .idle
        VStack(spacing: 16) {
            banners
            Spacer(minLength: 24)
            PhoneSOSButton(state: coordinator.sosState, onEvent: coordinator.handle)
            Text("Press and hold for help")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .opacity(isIdle ? 1 : 0)
                .animation(.easeOut(duration: 0.25), value: isIdle)
            Spacer(minLength: 24)
        }
        .padding(.horizontal)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.45, dampingFraction: 0.9), value: coordinator.showCancelledBanner)
        .animation(.spring(response: 0.45, dampingFraction: 0.9), value: coordinator.medicIsNearby)
    }

    @ViewBuilder
    private var banners: some View {
        if coordinator.medicIsNearby {
            Button(action: coordinator.attendeeOpenedFromNotification) {
                Label("Medic is close — tap so they can find you", systemImage: "cross.case.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(.green)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
        if coordinator.showCancelledBanner {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("SOS cancelled — glad you're OK").font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Button("Dismiss", action: coordinator.clearCancelledBanner)
                    .font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

/// Show controls (WebSocket + 1-tap backup) and saved songs, opened from the demo menu.
/// Same controls and actions as before; only moved off the Attendee screen.
struct ShowControlsSheet: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @ObservedObject var engine: ShowTimelineEngine
    @ObservedObject var bridge: PresentationBridgeService
    @Binding var deckURL: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    showControls
                    savedSongs
                }
                .padding()
            }
            .navigationTitle("Show")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var showControls: some View {
        let nowPlaying = NowPlayingPresentation(cue: coordinator.currentCue, savedSongIDs: Set(coordinator.savedSongIDs))
        return GroupBox("Show") {
            VStack(alignment: .leading, spacing: 10) {
                Text(nowPlaying.title).font(.headline)
                if !nowPlaying.artist.isEmpty { Text(nowPlaying.artist).foregroundStyle(.secondary) }
                HStack {
                    TextField("Deck URL", text: $deckURL)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button(bridge.isConnected ? "Disconnect" : "Connect") {
                        bridge.isConnected ? bridge.disconnect() : bridge.connect(to: deckURL)
                    }
                }
                if let error = bridge.lastError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
                HStack {
                    Button(engine.isPlaying ? "Pause" : "Play Backup") {
                        engine.isPlaying ? engine.pause() : engine.start()
                    }
                    Button("Next Cue", action: engine.nextCue)
                    Button("Drop", action: engine.triggerDrop)
                }
                .buttonStyle(.bordered)
                Text(String(format: "%.1fs", engine.elapsed))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var savedSongs: some View {
        GroupBox("Saved songs") {
            VStack(alignment: .leading, spacing: 6) {
                if coordinator.savedSongIDs.isEmpty {
                    Text("Save a song from your watch").foregroundStyle(.secondary)
                }
                ForEach(coordinator.savedSongIDs.compactMap(ShowPackData.song)) { song in
                    Label("\(song.title) — \(song.artist)", systemImage: "music.note")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Phone-side SOS: same 3s hold → 5s stop window → active flow as the watch (via `SOSHoldDriver`).
/// Draws the idle red circle; while held, `SOSScreenOverlay` grows the same circle over the whole screen.
struct PhoneSOSButton: View {
    static let diameter: CGFloat = 196
    static let red = Color(hex: "#D9301F")

    let state: SOSState
    let onEvent: (SOSFlow.Event) -> Void

    @Environment(\.sosButtonFrameReporter) private var reportFrame
    @State private var haptics = SOSHaptics()

    var body: some View {
        let presentation = SOSPresentation(state: state)
        let isIdle = state == .idle
        ZStack {
            Circle().fill(Self.red)
            Text("SOS")
                .font(.system(size: 44, weight: .heavy))
                .tracking(-1)
                .foregroundStyle(.white)
                .opacity(isIdle ? 1 : 0)
                .animation(.easeOut(duration: 0.2), value: isIdle)
        }
        .frame(width: Self.diameter, height: Self.diameter)
        .contentShape(Circle())
        .sosHoldGesture(state: state, onEvent: onEvent)
        .onChange(of: SOSHapticBeat(state: state)) { old, new in haptics.play(from: old, to: new) }
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { reportFrame(geo.frame(in: .global)) }
                    .onChange(of: geo.frame(in: .global)) { _, frame in reportFrame(frame) }
            }
        }
        .accessibilityElement()
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(presentation.title)
        .accessibilityHint(presentation.subtitle)
    }
}

/// Buzz pattern, played with UIKit's feedback generators: ticks that get stronger while held, a firm buzz
/// when the countdown starts and a tick each second, a strong double buzz when the SOS is sent.
/// Nothing on release or cancel.
@MainActor
final class SOSHaptics {
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private let notification = UINotificationFeedbackGenerator()

    func play(from old: SOSHapticBeat, to new: SOSHapticBeat) {
        switch new {
        case .idle:
            return
        case .hold(let step):
            if case .idle = old { [light, medium, heavy].forEach { $0.prepare() }; notification.prepare() }
            let generator = step < 4 ? light : step < 8 ? medium : heavy
            generator.impactOccurred(intensity: min(1, 0.5 + CGFloat(step) * 0.05))
            generator.prepare()
        case .countdown:
            if case .countdown = old {
                medium.impactOccurred(intensity: 0.9)
                medium.prepare()
            } else {
                heavy.impactOccurred(intensity: 1)
                heavy.prepare()
            }
            notification.prepare()
        case .active:
            notification.notificationOccurred(.warning)
        }
    }
}

/// `SOSState` reduced to the moments that buzz: the hold in tenths, each countdown second, and sending.
enum SOSHapticBeat: Equatable {
    case idle
    case hold(step: Int)
    case countdown(secondsLeft: Int)
    case active

    init(state: SOSState) {
        switch state {
        case .idle: self = .idle
        case .holding(let progress): self = .hold(step: Int(min(max(progress, 0), 1) * 10))
        case .countdown(let secondsLeft): self = .countdown(secondsLeft: secondsLeft)
        case .active: self = .active
        }
    }
}

/// Full-screen SOS layer above the tab bar: the red circle growing from the button while held,
/// then the countdown with Cancel, then beacon mode with I'm OK. Sends the same `SOSFlow` events
/// the old inline buttons did.
struct SOSScreenOverlay: View {
    let state: SOSState
    let buttonFrame: CGRect
    let medicIsNearby: Bool
    let onEvent: (SOSFlow.Event) -> Void
    let onMedicNearbyTapped: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Phase: Equatable { case idle, holding, countdown, active }

    private var phase: Phase {
        switch state {
        case .idle: .idle
        case .holding: .holding
        case .countdown: .countdown
        case .active: .active
        }
    }

    private var isInteractive: Bool { phase == .countdown || phase == .active }

    var body: some View {
        ZStack {
            fill
                .ignoresSafeArea()
                .allowsHitTesting(false)
            if isInteractive {
                // Blocks taps on the tab bar and screen underneath while the SOS covers them.
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
            }
            content
                .animation(.spring(response: 0.45, dampingFraction: 0.9), value: phase)
        }
        .allowsHitTesting(isInteractive)
        .accessibilityAddTraits(isInteractive ? .isModal : [])
    }

    // MARK: Red fill

    private var fill: some View {
        GeometryReader { geo in
            let origin = geo.frame(in: .global).origin
            let center = CGPoint(x: buttonFrame.midX - origin.x, y: buttonFrame.midY - origin.y)
            let scale = circleScale(cover: coverScale(center: center, size: geo.size))
            ZStack {
                Circle()
                    .fill(PhoneSOSButton.red)
                    .frame(width: PhoneSOSButton.diameter, height: PhoneSOSButton.diameter)
                    .scaleEffect(scale)
                    .position(center)
                    .animation(scaleAnimation, value: scale)
                    .opacity(phase == .idle || buttonFrame == .zero ? 0 : 1)
                    .animation(phase == .idle ? .easeOut(duration: 0.2).delay(0.4) : nil, value: phase == .idle)
                if phase == .active {
                    BeaconPulse(reduceMotion: reduceMotion)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.4), value: phase == .active)
        }
    }

    /// Scale at which the circle, centred on the button, covers the farthest screen corner.
    private func coverScale(center: CGPoint, size: CGSize) -> CGFloat {
        let corners = [CGPoint.zero, CGPoint(x: size.width, y: 0), CGPoint(x: 0, y: size.height), CGPoint(x: size.width, y: size.height)]
        let farthest = corners.map { hypot($0.x - center.x, $0.y - center.y) }.max() ?? 0
        return max(1, farthest / (PhoneSOSButton.diameter / 2) * 1.04)
    }

    private func circleScale(cover: CGFloat) -> CGFloat {
        switch state {
        case .idle:
            return 1
        case .holding(let progress):
            let p = min(max(progress, 0), 1)
            let eased = p * p * (3 - 2 * p)   // gentle at both ends, steady in the middle
            return 1 + (cover - 1) * eased
        case .countdown, .active:
            return cover
        }
    }

    private var scaleAnimation: Animation {
        switch phase {
        case .idle: .spring(response: 0.55, dampingFraction: 0.9)
        case .holding: .linear(duration: 0.08)
        case .countdown, .active: .easeOut(duration: 0.3)
        }
    }

    // MARK: Text and buttons

    @ViewBuilder
    private var content: some View {
        switch state {
        case .idle:
            Color.clear
        case .holding:
            holdingText
                .transition(.opacity)
        case .countdown(let secondsLeft):
            countdown(secondsLeft)
                .transition(.opacity.combined(with: .offset(y: 24)))
        case .active:
            beaconContent
                .transition(.opacity.combined(with: .offset(y: 24)))
        }
    }

    private var holdingText: some View {
        GeometryReader { geo in
            let origin = geo.frame(in: .global).origin
            VStack(spacing: 4) {
                Text("Keep holding").font(.title.bold())
                Text("Let go to cancel the SOS").font(.body).opacity(0.85)
            }
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .frame(width: geo.size.width)
            .position(x: geo.size.width / 2, y: buttonFrame.maxY - origin.y + 74)
        }
    }

    private func countdown(_ secondsLeft: Int) -> some View {
        VStack(spacing: 0) {
            Text("Sending SOS in")
                .font(.title3.weight(.semibold))
                .opacity(0.85)
                .padding(.top, 40)
            Text("\(secondsLeft)")
                .font(.system(size: 180, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText(countsDown: true))
                .animation(.snappy, value: secondsLeft)
            Spacer()
            Button { onEvent(.cancelTapped) } label: {
                Text("Cancel").font(.headline).frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(CapsuleFillButtonStyle(background: .white, foreground: .black))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 28)
        .padding(.bottom, 24)
        .accessibilityElement(children: .contain)
    }

    private var beaconContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label {
                Text("Help is on the way")
            } icon: {
                Image(systemName: "checkmark").fontWeight(.heavy)
            }
            .font(.headline)
            .foregroundStyle(Color(hex: "#C4170C"))
            .padding(.horizontal, 16)
            .frame(minHeight: 40)
            .background(.white, in: Capsule())
            .padding(.top, 40)

            Text("Your phone is now a beacon.")
                .font(.largeTitle.bold())
                .padding(.top, 24)
            Text("Keep it up so the medic can see you easily.")
                .font(.title3.weight(.medium))
                .opacity(0.9)
                .padding(.top, 16)

            Spacer()

            if medicIsNearby {
                Button(action: onMedicNearbyTapped) {
                    Label("Medic is close — tap so they can find you", systemImage: "cross.case.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(CapsuleFillButtonStyle(background: .white, foreground: .black))
                .padding(.bottom, 12)
                .transition(.opacity.combined(with: .offset(y: 12)))
            }
            Button { onEvent(.imOKTapped) } label: {
                Text("I'm OK").font(.headline).frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(CapsuleFillButtonStyle(background: .black, foreground: .white))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 28)
        .padding(.bottom, 24)
        .animation(.spring(response: 0.45, dampingFraction: 0.9), value: medicIsNearby)
    }
}

/// Beacon mode background: bright red, slowly breathing to pale red and back.
private struct BeaconPulse: View {
    let reduceMotion: Bool
    @State private var pale = true

    var body: some View {
        ZStack {
            Color(hex: "#FF2A1A")
            Color(hex: "#FF9A90").opacity(!reduceMotion && pale ? 0.9 : 0)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { pale = false }
        }
    }
}

/// Filled capsule button that shrinks slightly while pressed.
struct CapsuleFillButtonStyle: ButtonStyle {
    let background: Color
    let foreground: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(foreground)
            .background(background, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

/// Lets `PhoneSOSButton` tell `RootView` where it sits, so the full-screen circle grows from it.
private struct SOSButtonFrameReporterKey: EnvironmentKey {
    static let defaultValue: (CGRect) -> Void = { _ in }
}

extension EnvironmentValues {
    var sosButtonFrameReporter: (CGRect) -> Void {
        get { self[SOSButtonFrameReporterKey.self] }
        set { self[SOSButtonFrameReporterKey.self] = newValue }
    }
}
