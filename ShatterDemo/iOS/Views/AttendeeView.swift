import SwiftUI
import UIKit
import CoreHaptics

/// Attendee (User app) screen: a plain heading, the SOS button and the status banners. No technical words.
/// The full-screen hold / countdown / SOS page is drawn by `SOSScreenOverlay` (added by `RootView`),
/// and the show controls and saved songs live in `ShowControlsSheet` (demo menu, demo build only).
struct AttendeeView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @ObservedObject var engine: ShowTimelineEngine
    @ObservedObject var bridge: PresentationBridgeService

    @State private var showingFriends = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if coordinator.userName == nil {
            NameEntryView(onContinue: coordinator.set(userName:))
        } else {
            sosScreen
        }
    }

    private var sosScreen: some View {
        let isIdle = coordinator.sosState == .idle
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Need help?")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("Press and hold the button for 3 seconds. A medic will come to you.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 8)
            .opacity(isIdle ? 1 : 0)
            banners
            Spacer(minLength: 24)
            PhoneSOSButton(state: coordinator.sosState, onEvent: coordinator.handle)
                .frame(maxWidth: .infinity)
            zoneLine.opacity(isIdle ? 1 : 0)
                .accessibilityHidden(!isIdle)
            Spacer(minLength: 24)
            Text("Works without internet or mobile signal.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .opacity(isIdle ? 1 : 0)
                .padding(.bottom, 12)
        }
        .animation(.easeOut(duration: 0.25), value: isIdle)
        .sheet(isPresented: $showingFriends) { friendsSheet }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.45, dampingFraction: 0.9), value: coordinator.showCancelledBanner)
        .animation(.spring(response: 0.45, dampingFraction: 0.9), value: coordinator.medicIsNearby)
    }

    /// "You're at the Bar" (or "Finding your area…") and the way to the Friends page.
    private var zoneLine: some View {
        VStack(spacing: 8) {
            Text(coordinator.ownLocation.attendeeLine)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            safetyScoreLine
            Button { showingFriends = true } label: {
                Label("Friends", systemImage: "person.2")
                    .font(.headline)
                    .frame(minHeight: 44)
            }
            .disabled(coordinator.sosState != .idle)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 16)
    }

    /// "Safety score · 120" with a green shield, and how to earn points. Hidden with the zone line during an SOS.
    private var safetyScoreLine: some View {
        let score = coordinator.safetyScore
        return VStack(spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: "shield.checkered")
                    .foregroundStyle(Color(hex: "#30D158"))
                Text(score.line)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(score.points)))
            }
            .font(.subheadline.weight(.semibold))
            Text(SafetyScore.caption)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .animation(reduceMotion ? nil : .snappy, value: score.points)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(score.accessibilityLabel)
        .accessibilityHint(SafetyScore.caption)
    }

    private var friendsSheet: some View {
        NavigationStack {
            FriendsView()
                .navigationTitle("Friends")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showingFriends = false }
                    }
                }
        }
        .presentationDetents([.medium, .large])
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

/// Buzz pattern, played with Core Haptics: short buzzes rising linearly while held, then a clearly stronger
/// buzz each countdown second, rising from 5 to 1, then a strong buzz repeating every 1.5 s for as long as the
/// beacon is on (stops on I'm OK / cancel / reset). Nothing on release or cancel. Core Haptics plays even when Settings > System Haptics is off (UIKit's feedback generators
/// don't); the UIKit generators are only a fallback if the haptic engine can't start.
@MainActor
final class SOSHaptics {
    static let beaconPulseInterval: TimeInterval = 1.5

    private let hapticQueue = DispatchQueue(label: "com.shatter.demo.haptics", qos: .userInteractive)
    private var engine: CHHapticEngine?
    private let fallback = UIImpactFeedbackGenerator(style: .heavy)
    private var beaconPulse: Task<Void, Never>?

    func play(from old: SOSHapticBeat, to new: SOSHapticBeat) {
        if new != .active { stopBeaconPulse() }
        switch new {
        case .idle:
            return
        case .hold(let step):
            if case .idle = old { fallback.prepare() }
            // Short buzzes rising in a straight line, from 35% to 60%: always below the countdown's first second,
            // so the step into the countdown is clearly felt.
            let strength = Float(min(max(step, 0), 10)) / 10
            buzz([(0, 0.05 + Double(strength) * 0.03)], intensity: 0.35 + strength * 0.25, sharpness: 0.4 + strength * 0.2)
        case .countdown(let secondsLeft):
            // A clear jump up from the hold: 5 → 80% … 1 → 100%, longer buzzes, a little longer each second.
            let strength = Float(min(max(5 - secondsLeft, 0), 4)) / 4
            buzz([(0, 0.2 + Double(strength) * 0.1)], intensity: 0.8 + strength * 0.2, sharpness: 0.7 + strength * 0.25)
        case .active:
            startBeaconPulse()
        }
    }

    /// Strong buzz now and every `beaconPulseInterval` until `stopBeaconPulse()`.
    private func startBeaconPulse() {
        guard beaconPulse == nil else { return }
        beaconPulse = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.buzz([(0, 0.5)], intensity: 1, sharpness: 0.8)
                try? await Task.sleep(for: .seconds(Self.beaconPulseInterval))
            }
        }
    }

    private func stopBeaconPulse() {
        beaconPulse?.cancel()
        beaconPulse = nil
    }

    private func ensureEngine() -> CHHapticEngine? {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return nil }
        if engine == nil {
            let newEngine = try? CHHapticEngine()
            newEngine?.playsHapticsOnly = true
            newEngine?.isAutoShutdownEnabled = true
            newEngine?.resetHandler = { [weak newEngine] in try? newEngine?.start() }
            engine = newEngine
        }
        return engine
    }

    /// One continuous buzz per (start, duration) pair, in seconds.
    private func buzz(_ pulses: [(TimeInterval, TimeInterval)], intensity: Float, sharpness: Float) {
        let events = pulses.map { start, duration in
            CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ], relativeTime: start, duration: duration)
        }
        guard let engine = ensureEngine() else {
            fallback.impactOccurred(intensity: CGFloat(intensity))
            return
        }
        let fallback = self.fallback
        hapticQueue.async {
            do {
                try engine.start()
                let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
                try player.start(atTime: CHHapticTimeImmediate)
            } catch {
                Task { @MainActor in fallback.impactOccurred(intensity: CGFloat(intensity)) }
            }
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
/// then the countdown with Cancel, then the SOS page (beacon mode) with I'm OK. Sends the same
/// `SOSFlow` events the old inline buttons did.
/// The SOS page says only what the person needs: "SOS sent", then "Medic is close" (and roughly how far,
/// once UWB is ranging with the medic). No Bluetooth / UWB / hop details.
struct SOSScreenOverlay: View {
    let state: SOSState
    let buttonFrame: CGRect
    /// The medic's token arrived while the app was in the background: a tap starts UWB.
    let medicIsNearby: Bool
    /// Metres to the medic from this phone's own UWB reading (nil until ranging gives a distance).
    var medicDistance: Float? = nil
    /// UWB is ranging with the medic (the app was open, so it started by itself).
    var isRangingWithMedic: Bool = false
    /// "SOS sent · Bar" (just "SOS sent" until the area is known).
    var sosLine: String = "SOS sent"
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
            let cover = coverScale(center: center, size: geo.size)
            ZStack {
                SOSFillCircle(
                    isExpanded: phase != .idle,
                    isHolding: phase == .holding,
                    isVisible: phase != .idle && buttonFrame != .zero,
                    center: center,
                    cover: cover
                )
                .equatable()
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

    /// The medic is close: their token arrived (a tap is still needed) or UWB is already ranging with them.
    private var medicIsClose: Bool { medicIsNearby || isRangingWithMedic }

    private var beaconContent: some View {
        let close = medicIsClose
        return VStack(alignment: .leading, spacing: 0) {
            Label {
                Text(close ? "Medic is close" : "Help is on the way")
            } icon: {
                Image(systemName: "checkmark").fontWeight(.heavy)
            }
            .font(.headline)
            .foregroundStyle(close ? Color.black : Color(hex: "#C4170C"))
            .padding(.horizontal, 16)
            .frame(minHeight: 40)
            .background(close ? Color(hex: "#30D158") : Color.white, in: Capsule())
            .padding(.top, 40)
            .contentTransition(.opacity)

            Text(close ? "Look up and wave." : "Your phone is now a beacon.")
                .font(.largeTitle.bold())
                .padding(.top, 24)
                .contentTransition(.opacity)
            Text(close ? "A medic is walking to you. Keep your phone up." : "Keep it up so the medic can find you.")
                .font(.title3.weight(.medium))
                .padding(.top, 14)
                .contentTransition(.opacity)

            progressCard(close: close)
                .padding(.top, 32)

            Spacer(minLength: 16)

            if medicIsNearby {
                Button(action: onMedicNearbyTapped) {
                    Label("Tap so the medic can find you", systemImage: "cross.case.fill")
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
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
        .animation(.spring(response: 0.45, dampingFraction: 0.9), value: medicIsNearby)
        .animation(.spring(response: 0.45, dampingFraction: 0.9), value: close)
    }

    /// Two plain steps: "SOS sent" (always done), then "Waiting for a medic" → "Medic is close · About 3 m".
    private func progressCard(close: Bool) -> some View {
        VStack(spacing: 0) {
            stepRow(done: true, text: sosLine, detail: nil)
            Divider().overlay(Color.white.opacity(0.18))
            stepRow(
                done: close,
                text: close ? "Medic is close" : "Waiting for a medic",
                detail: close ? Self.distanceText(medicDistance) : nil
            )
        }
        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func stepRow(done: Bool, text: String, detail: String?) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().strokeBorder(Color.white, lineWidth: 2.5)
                if done {
                    Circle().fill(Color.white)
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .heavy))
                        .foregroundStyle(Color(hex: "#A3150B"))
                }
            }
            .frame(width: 28, height: 28)
            Text(text).font(.headline)
            Spacer(minLength: 8)
            if let detail {
                Text(detail)
                    .font(.headline)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 64)
        .animation(.snappy, value: detail)
    }

    /// "About 3 m" from the UWB distance (whole metres), "Here" under 1 m, nil without a distance.
    static func distanceText(_ meters: Float?) -> String? {
        guard let meters, meters.isFinite, meters >= 0 else { return nil }
        if meters < 1 { return "Here" }
        return "About \(Int(meters.rounded())) m"
    }
}

/// Core Animation (`CABasicAnimation` on `transform.scale`) red circle: runs in `renderd` at full
/// 60/120 Hz completely isolated from SwiftUI's 20 Hz `holdProgress` re-renders.
private struct SOSFillCircle: UIViewRepresentable, Equatable {
    let isExpanded: Bool
    let isHolding: Bool
    let isVisible: Bool
    let center: CGPoint
    let cover: CGFloat

    final class Coordinator {
        var wasExpanded = false
        var wasVisible = false
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .clear
        container.isUserInteractionEnabled = false

        let circle = UIView(frame: CGRect(x: 0, y: 0, width: PhoneSOSButton.diameter, height: PhoneSOSButton.diameter))
        circle.backgroundColor = UIColor(red: 0xD9 / 255.0, green: 0x30 / 255.0, blue: 0x1F / 255.0, alpha: 1)
        circle.layer.cornerRadius = PhoneSOSButton.diameter / 2
        circle.layer.allowsEdgeAntialiasing = true
        circle.alpha = 0
        circle.tag = 1
        container.addSubview(circle)
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        guard let circle = container.viewWithTag(1) else { return }
        let coord = context.coordinator

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        circle.center = center
        CATransaction.commit()

        if isExpanded != coord.wasExpanded {
            let currentScale = (circle.layer.presentation()?.value(forKeyPath: "transform.scale") as? CGFloat)
                ?? (coord.wasExpanded ? cover : 1)
            let targetScale: CGFloat = isExpanded ? cover : 1

            circle.layer.removeAnimation(forKey: "sosScale")
            circle.layer.removeAnimation(forKey: "sosOpacity")

            if isExpanded {
                circle.layer.opacity = 1
                let anim = CABasicAnimation(keyPath: "transform.scale")
                anim.fromValue = currentScale
                anim.toValue = targetScale
                anim.duration = isHolding ? SOSFlow.holdDuration : 0.3
                anim.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
                anim.timingFunction = isHolding
                    ? CAMediaTimingFunction(controlPoints: 1.0 / 3, 0, 2.0 / 3, 1)
                    : CAMediaTimingFunction(name: .easeOut)
                circle.layer.transform = CATransform3DMakeScale(targetScale, targetScale, 1)
                circle.layer.add(anim, forKey: "sosScale")
            } else {
                let spring = CASpringAnimation(keyPath: "transform.scale")
                spring.fromValue = currentScale
                spring.toValue = targetScale
                spring.damping = 22
                spring.stiffness = 140
                spring.mass = 1
                spring.duration = spring.settlingDuration
                spring.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
                circle.layer.transform = CATransform3DIdentity
                circle.layer.add(spring, forKey: "sosScale")

                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 1
                fade.toValue = 0
                fade.beginTime = CACurrentMediaTime() + 0.4
                fade.duration = 0.2
                fade.fillMode = .backwards
                circle.layer.opacity = 0
                circle.layer.add(fade, forKey: "sosOpacity")
            }
            coord.wasExpanded = isExpanded
            coord.wasVisible = isVisible
        } else if !isExpanded && !isVisible && coord.wasVisible {
            circle.layer.opacity = 0
            coord.wasVisible = false
        }
    }
}

/// Beacon mode background: dark red slowly breathing to SOS red and back. Both keep white text readable
/// (4.8:1 and 7.9:1); the old pale-red phase did not (AGENTS.md UI rules).
private struct BeaconPulse: View {
    let reduceMotion: Bool
    @State private var bright = true

    var body: some View {
        ZStack {
            Color(hex: "#A3150B")
            Color(hex: "#D9301F").opacity(!reduceMotion && bright ? 1 : 0)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { bright = false }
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
