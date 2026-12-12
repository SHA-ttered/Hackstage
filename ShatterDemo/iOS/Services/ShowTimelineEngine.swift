import Foundation
import Combine

/// Runs the bundled Show Pack locally (Attendee → its own watch). It is the 1-tap backup for the HTML deck.
/// Time comes from an injected clock; `autoTick: false` lets tests drive `tick()` by hand.
@MainActor
final class ShowTimelineEngine: ObservableObject {
    static let tickInterval: TimeInterval = 0.1

    @Published private(set) var isPlaying = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var currentCue: ShowCue?

    var onCue: ((ShowCue) -> Void)?

    let cues: [ShowCue]

    private let autoTick: Bool
    private let now: () -> Date
    /// `elapsed` at `anchorDate`; while playing, elapsed = anchorElapsed + (now - anchorDate).
    private var anchorElapsed: TimeInterval = 0
    private var anchorDate: Date?
    /// Index (in `cues`) of the last cue fired; nothing fires twice until `reset()`.
    private var lastFiredIndex = -1
    private var timer: Timer?

    init(cues: [ShowCue] = ShowPackData.cues, autoTick: Bool = true, now: @escaping () -> Date = Date.init) {
        self.cues = cues.sorted { ($0.at, $0.id) < ($1.at, $1.id) }
        self.autoTick = autoTick
        self.now = now
    }

    /// Starts (or resumes) playback from `elapsed`. Starting at 0 fires the cue at 0.0 on the first tick.
    func start() {
        guard !isPlaying else { return }
        anchorElapsed = elapsed
        anchorDate = now()
        isPlaying = true
        scheduleTimer()
    }

    /// Freezes `elapsed`; ticks do nothing until `start()`.
    func pause() {
        guard isPlaying else { return }
        tick()
        isPlaying = false
        anchorDate = nil
        stopTimer()
    }

    /// While playing: advances `elapsed` from the clock and fires each cue in `[previous, elapsed)` exactly once.
    func tick() {
        guard isPlaying, let anchorDate else { return }
        elapsed = anchorElapsed + max(0, now().timeIntervalSince(anchorDate))
        while lastFiredIndex + 1 < cues.count, cues[lastFiredIndex + 1].at <= elapsed {
            fire(index: lastFiredIndex + 1)
        }
    }

    /// Jumps to the next cue after `elapsed` and fires it (works paused or playing).
    func nextCue() {
        jump(to: cues.indices.first { $0 > lastFiredIndex && cues[$0].at > elapsed }
            ?? cues.indices.first { $0 > lastFiredIndex })
    }

    /// Jumps to the next cue with `hapticDrop` and fires it.
    func triggerDrop() {
        jump(to: cues.indices.first { $0 > lastFiredIndex && cues[$0].hapticDrop })
    }

    /// Stops and rewinds to 0 with no current cue.
    func reset() {
        stopTimer()
        isPlaying = false
        anchorDate = nil
        anchorElapsed = 0
        elapsed = 0
        lastFiredIndex = -1
        currentCue = nil
    }

    // MARK: - Private

    private func jump(to index: Int?) {
        guard let index else { return }
        elapsed = cues[index].at
        anchorElapsed = elapsed
        if isPlaying { anchorDate = now() }
        fire(index: index)
    }

    private func fire(index: Int) {
        lastFiredIndex = index
        let cue = cues[index]
        currentCue = cue
        onCue?(cue)
    }

    private func scheduleTimer() {
        guard autoTick else { return }
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: Self.tickInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
}
