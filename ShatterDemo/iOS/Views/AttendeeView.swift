import SwiftUI

/// Attendee screen: phone SOS button, show controls (WebSocket + 1-tap backup), saved songs.
struct AttendeeView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @ObservedObject var engine: ShowTimelineEngine
    @ObservedObject var bridge: PresentationBridgeService
    @State private var deckURL = PresentationBridgeService.defaultURL

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                banners
                PhoneSOSButton(state: coordinator.sosState, onEvent: coordinator.handle)
                showControls
                savedSongs
            }
            .padding(.vertical)
        }
    }

    @ViewBuilder
    private var banners: some View {
        if coordinator.medicIsNearby {
            Button {
                coordinator.attendeeOpenedFromNotification()
            } label: {
                Label("Medic is close — tap so they can find you", systemImage: "cross.case.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
        }
        if coordinator.showCancelledBanner {
            HStack {
                Text("SOS cancelled — glad you're OK")
                Spacer()
                Button("Dismiss", action: coordinator.clearCancelledBanner)
            }
            .padding()
            .background(Color.gray.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
        }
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
struct PhoneSOSButton: View {
    static let diameter: CGFloat = 200

    let state: SOSState
    let onEvent: (SOSFlow.Event) -> Void

    var body: some View {
        let presentation = SOSPresentation(state: state)
        let tint = Color.sosTone(presentation.tone)
        VStack(spacing: 12) {
            ZStack {
                Circle().stroke(tint.opacity(0.25), lineWidth: 14)
                Circle()
                    .trim(from: 0, to: presentation.ringProgress)
                    .stroke(tint, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Circle().fill(tint.opacity(presentation.tone == .alert ? 0.9 : 0.15)).padding(18)
                Text(presentation.title)
                    .font(.title3.bold())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(presentation.tone == .alert ? .white : .primary)
                    .padding(30)
            }
            .frame(width: Self.diameter, height: Self.diameter)
            .contentShape(Circle())
            .sosHoldGesture(state: state, onEvent: onEvent)
            .accessibilityLabel(presentation.title)
            .accessibilityHint(presentation.subtitle)

            Text(presentation.subtitle).foregroundStyle(.secondary)
            if presentation.showsCancel {
                Button("Cancel") { onEvent(.cancelTapped) }
                    .buttonStyle(.borderedProminent).tint(.gray)
            }
            if presentation.showsImOK {
                Button("I'm OK") { onEvent(.imOKTapped) }
                    .buttonStyle(.borderedProminent).tint(.green)
            }
        }
    }
}
