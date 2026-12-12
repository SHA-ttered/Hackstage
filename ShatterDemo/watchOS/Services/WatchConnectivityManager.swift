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
    @Published private(set) var showCancelledBanner = false
    @Published private(set) var savedSongIDs: Set<Int> = []
    @Published private(set) var activePoll: Poll?

    let transport: WatchTransporting
    let haptics: HapticPlaying
    private let idGenerator: () -> UInt32

    init(
        transport: WatchTransporting,
        haptics: HapticPlaying,
        idGenerator: @escaping () -> UInt32 = { UInt32.random(in: 1...UInt32.max) }
    ) {
        self.transport = transport
        self.haptics = haptics
        self.idGenerator = idGenerator
        transport.onMessage = { [weak self] message in self?.receive(message) }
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
            currentCue = cue
            if cue.hapticDrop { haptics.play(.drop) }
            if let pollID = cue.pollID { activePoll = ShowPackData.poll(pollID) }
        case .sosStateSync(let activeID):
            syncSOS(activeID: activeID)
        case .medicNearby:
            medicIsNearby = true
            haptics.play(.notification)
        case .demoReset:
            sosState = .idle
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

    private func syncSOS(activeID: UInt32?) {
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
