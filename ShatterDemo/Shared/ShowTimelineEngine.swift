import Foundation
import Combine

/// Runs a Show Pack cue list locally (iOS Attendee 1-tap backup, or watchOS standalone mock concert).
/// Time comes from an injected clock; `autoTick: false` lets tests drive `tick()` by hand.
@MainActor
final class ShowTimelineEngine: ObservableObject {
    static let tickInterval: TimeInterval = 0.1
    nonisolated static let defaultLoopPadding: TimeInterval = 6.0

    @Published private(set) var isPlaying = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var currentCue: ShowCue?

    var onCue: ((ShowCue) -> Void)?

    let cues: [ShowCue]
    let loops: Bool
    let loopPadding: TimeInterval

    private let autoTick: Bool
    private let now: () -> Date
    /// `elapsed` at `anchorDate`; while playing, elapsed = anchorElapsed + (now - anchorDate).
    private var anchorElapsed: TimeInterval = 0
    private var anchorDate: Date?
    /// Index (in `cues`) of the last cue fired; nothing fires twice until `reset()` or loop wrap.
    private var lastFiredIndex = -1
    private var timer: Timer?

    private var loopDuration: TimeInterval {
        max(0.1, (cues.last?.at ?? 0) + loopPadding)
    }

    init(
        cues: [ShowCue] = ShowPackData.cues,
        loops: Bool = false,
        loopPadding: TimeInterval = ShowTimelineEngine.defaultLoopPadding,
        autoTick: Bool = true,
        now: @escaping () -> Date = Date.init
    ) {
        self.cues = cues.sorted { ($0.at, $0.id) < ($1.at, $1.id) }
        self.loops = loops
        self.loopPadding = max(0, loopPadding)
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
        fireDueCues()

        if loops, !cues.isEmpty, lastFiredIndex == cues.count - 1, elapsed >= loopDuration {
            elapsed = elapsed.truncatingRemainder(dividingBy: loopDuration)
            anchorElapsed = elapsed
            self.anchorDate = now()
            lastFiredIndex = -1
            fireDueCues()
        }
    }

    /// Jumps to the next cue after `elapsed` and fires it (works paused or playing).
    /// When `loops` is true, wraps back to the first cue after the last cue.
    func nextCue() {
        let nextIndex = cues.indices.first { $0 > lastFiredIndex && cues[$0].at > elapsed }
            ?? cues.indices.first { $0 > lastFiredIndex }
            ?? (loops ? cues.indices.first : nil)
        jump(to: nextIndex)
    }

    /// Jumps to the next cue with `hapticDrop` and fires it.
    /// When `loops` is true, wraps around to the first drop cue if none remain.
    func triggerDrop() {
        let dropIndex = cues.indices.first { $0 > lastFiredIndex && cues[$0].hapticDrop }
            ?? (loops ? cues.indices.first { cues[$0].hapticDrop } : nil)
        jump(to: dropIndex)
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

    private func fireDueCues() {
        while lastFiredIndex + 1 < cues.count, cues[lastFiredIndex + 1].at <= elapsed {
            fire(index: lastFiredIndex + 1)
        }
    }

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
