import Foundation
import Combine

/// Transport to the paired iPhone (`WCWatchTransport` live; `MockWatchTransport` in tests/previews).
@MainActor
protocol WatchTransporting: AnyObject {
    var onMessage: ((WatchMessage) -> Void)? { get set }
    func send(_ message: WatchMessage)
}

/// Haptics sink (`HapticService` live; `MockHaptics` in tests/previews).
@MainActor
protocol HapticPlaying: AnyObject {
    func play(_ kind: HapticKind)
}

/// Watch-side hub: runs the watch half of `SOSFlow`, mirrors phone state, and drives the concert UI.
@MainActor
final class WatchConnectivityManager: ObservableObject {
    @Published private(set) var sosState: SOSState = .idle
    @Published private(set) var currentCue: ShowCue?
    @Published private(set) var medicIsNearby = false
    /// The attendee's zone name while an SOS is active (nil when unknown or idle).
    @Published private(set) var sosZoneName: String?
    @Published private(set) var showCancelledBanner = false
    @Published private(set) var savedSongIDs: Set<Int> = []
    @Published private(set) var activePoll: Poll?
    @Published private(set) var isMockConcertRunning = false

    let transport: WatchTransporting
    let haptics: HapticPlaying
    private let mockEngine: ShowTimelineEngine?
    private let idGenerator: () -> UInt32
    private var hasReceivedLiveCue = false

    init(
        transport: WatchTransporting,
        haptics: HapticPlaying,
        mockEngine: ShowTimelineEngine? = nil,
        idGenerator: @escaping () -> UInt32 = { UInt32.random(in: 1...UInt32.max) }
    ) {
        self.transport = transport
        self.haptics = haptics
        self.mockEngine = mockEngine
        self.idGenerator = idGenerator
        transport.onMessage = { [weak self] message in self?.receive(message) }
        mockEngine?.onCue = { [weak self] cue in self?.applyCue(cue) }
    }

    /// SOS hold-view events. Applies `SOSFlow`; effects: haptic → `haptics.play`,
    /// `.trigger(id)` → `send(.sosTriggered(sosID: id))`, `.cancel(id)` → `send(.sosCancelled(sosID: id))` + banner.
    func handle(_ event: SOSFlow.Event) {
        let result = SOSFlow.next(sosState, event, newID: idGenerator)
        sosState = result.state
        for effect in result.effects {
            switch effect {
            case .haptic(let kind):
                haptics.play(kind)
            case .trigger(let sosID):
                showCancelledBanner = false
                transport.send(.sosTriggered(sosID: sosID))
            case .cancel(let sosID):
                medicIsNearby = false
                showCancelledBanner = true
                transport.send(.sosCancelled(sosID: sosID))
            }
        }
    }

    /// From the phone: `.showCue` → `currentCue` (+ `.drop` haptic when `hapticDrop`; opens the poll when `pollID` set);
    /// `.sosStateSync(id)` → remote activate / remote cancel; `.medicNearby` → `medicIsNearby` + `.notification` haptic;
    /// `.demoReset` → reset everything.
    func receive(_ message: WatchMessage) {
        switch message {
        case .showCue(let cue):
            hasReceivedLiveCue = true
            stopMockConcert()
            applyCue(cue)
        case .sosStateSync(let activeID, let zoneName):
            syncSOS(activeID: activeID, zoneName: zoneName)
        case .medicNearby:
            medicIsNearby = true
            haptics.play(.notification)
        case .demoReset:
            stopMockConcert()
            mockEngine?.reset()
            hasReceivedLiveCue = false
            sosState = .idle
            sosZoneName = nil
            currentCue = nil
            medicIsNearby = false
            showCancelledBanner = false
            activePoll = nil
        case .sosTriggered, .sosCancelled, .saveSong, .pollVote, .niTokenFromMedic, .niTokenFromWatch:
            break   // watch → phone messages, or unused on the watch
        }
    }

    /// 1-tap save of the current song: `send(.saveSong)`, add to `savedSongIDs`, `.success` haptic. No-op without a song.
    func saveCurrentSong() {
        guard let songID = currentCue?.songID else { return }
        transport.send(.saveSong(songID: songID))
        savedSongIDs = savedSongIDs.union([songID])
        haptics.play(.success)
    }

    /// Votes in the active poll: `send(.pollVote)`, closes the poll, `.success` haptic. No-op without a poll.
    func vote(option: Int) {
        guard let poll = activePoll else { return }
        transport.send(.pollVote(pollID: poll.id, option: option))
        activePoll = nil
        haptics.play(.success)
    }

    /// Closes the poll without voting (sheet swiped away).
    func dismissPoll() {
        activePoll = nil
    }

    func clearCancelledBanner() {
        showCancelledBanner = false
    }

    // MARK: - Standalone Mock Concert Fallback

    /// Starts the local looping mock concert if no live iPhone cue has arrived yet.
    func startMockConcertIfNeeded() {
        guard let mockEngine, !hasReceivedLiveCue, !isMockConcertRunning else { return }
        mockEngine.start()
        mockEngine.tick()
        isMockConcertRunning = true
    }

    /// Stops the local mock concert (called automatically when a live cue arrives from iPhone).
    func stopMockConcert() {
        guard let mockEngine else { return }
        mockEngine.pause()
        isMockConcertRunning = false
    }

    /// Toggles the local mock concert on/off for Watch-only UI testing.
    func toggleMockConcert() {
        guard let mockEngine else { return }
        if isMockConcertRunning {
            stopMockConcert()
        } else {
            mockEngine.start()
            mockEngine.tick()
            isMockConcertRunning = true
        }
    }

    func nextMockCue() {
        mockEngine?.nextCue()
    }

    func triggerMockDrop() {
        mockEngine?.triggerDrop()
    }

    func triggerMockPoll() {
        activePoll = ShowPackData.polls.first
    }

    private func applyCue(_ cue: ShowCue) {
        currentCue = cue
        if cue.hapticDrop { haptics.play(.drop) }
        activePoll = cue.pollID.flatMap(ShowPackData.poll)
    }

    private func syncSOS(activeID: UInt32?, zoneName: String?) {
        sosZoneName = activeID == nil ? nil : zoneName
        if let activeID {
            sosState = SOSFlow.next(sosState, .remoteActivated(sosID: activeID), newID: idGenerator).state
            return
        }
        let wasActive: Bool = { if case .active = sosState { true } else { false } }()
        sosState = SOSFlow.next(sosState, .remoteCancelled, newID: idGenerator).state
        if wasActive {
            medicIsNearby = false
            showCancelledBanner = true
        }
    }
}
