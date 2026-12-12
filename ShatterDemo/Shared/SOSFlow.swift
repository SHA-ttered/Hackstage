import Foundation

/// SOS flow rules shared by `AppCoordinator` (iPhone) and `WatchConnectivityManager` (watch).
/// A plain transition function — not a reducer store — so both sides behave identically and it is unit-testable.
enum SOSFlow {
    static let holdDuration: TimeInterval = 3
    static let stopWindowSeconds = 5

    enum Event: Equatable, Sendable {
        case pressBegan
        case holdProgress(Double)   // 0...1; >= 1 completes the hold
        case pressReleased
        case countdownTick          // once per second during the stop window
        case cancelTapped           // during the stop window
        case imOKTapped             // while active
        case remoteActivated(sosID: UInt32)
        case remoteCancelled
        case demoReset
    }

    enum Effect: Equatable, Sendable {
        case haptic(HapticKind)
        case trigger(sosID: UInt32)
        case cancel(sosID: UInt32)
    }

    /// Transition table (see docs/hackathon_implementation_plan.md §4.1):
    /// - idle + pressBegan → holding(0), [haptic(.click)]
    /// - holding(p) + holdProgress(q < 1) → holding(q); [haptic(.click)] each time q crosses 1/3 or 2/3, else []
    /// - holding + holdProgress(q >= 1) → countdown(5), [haptic(.start)]
    /// - holding + pressReleased → idle, []
    /// - countdown(n > 1) + countdownTick → countdown(n - 1), []
    /// - countdown(1) + countdownTick → active(newID()), [trigger(id), haptic(.notification)]
    /// - countdown + cancelTapped → idle, [] (nothing is ever sent)
    /// - active(id) + imOKTapped → idle, [cancel(id)]
    /// - non-active + remoteActivated(id) → active(id), []
    /// - active + remoteCancelled → idle, []
    /// - any + demoReset → idle, []
    /// - anything else → unchanged, []
    static func next(
        _ state: SOSState,
        _ event: Event,
        newID: () -> UInt32
    ) -> (state: SOSState, effects: [Effect]) {
        if event == .demoReset { return (.idle, []) }
        switch (state, event) {
        case (.idle, .pressBegan):
            return (.holding(progress: 0), [.haptic(.click)])
        case (.holding(let previous), .holdProgress(let progress)):
            guard progress < 1 else { return (.countdown(secondsLeft: stopWindowSeconds), [.haptic(.start)]) }
            let crossed = thresholdsCrossed(from: previous, to: progress)
            return (.holding(progress: progress), Array(repeating: .haptic(.click), count: crossed))
        case (.holding, .pressReleased):
            return (.idle, [])
        case (.countdown(let secondsLeft), .countdownTick):
            guard secondsLeft <= 1 else { return (.countdown(secondsLeft: secondsLeft - 1), []) }
            let sosID = newID()
            return (.active(sosID: sosID), [.trigger(sosID: sosID), .haptic(.notification)])
        case (.countdown, .cancelTapped):
            return (.idle, [])
        case (.active(let sosID), .imOKTapped):
            return (.idle, [.cancel(sosID: sosID)])
        case (.active, .remoteCancelled):
            return (.idle, [])
        case (.active, .remoteActivated):
            return (state, [])
        case (_, .remoteActivated(let sosID)):
            return (.active(sosID: sosID), [])
        default:
            return (state, [])
        }
    }

    /// Number of 1/3 and 2/3 hold thresholds crossed moving from `previous` to `progress`.
    private static func thresholdsCrossed(from previous: Double, to progress: Double) -> Int {
        [1.0 / 3.0, 2.0 / 3.0].filter { previous < $0 && progress >= $0 }.count
    }
}
