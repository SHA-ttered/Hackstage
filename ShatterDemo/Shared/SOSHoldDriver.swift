import Foundation

/// Turns wall-clock time into `SOSFlow` events for the hold ring and the stop-window countdown.
/// Views call `pressBegan`/`pressEnded` from the gesture and `tick` from a ~10 Hz timer.
/// Immutable: every call returns a new driver plus the events to feed into `SOSFlow`.
struct SOSHoldDriver: Equatable, Sendable {
    let pressStartedAt: Date?
    let lastCountdownTickAt: Date?

    init(pressStartedAt: Date? = nil, lastCountdownTickAt: Date? = nil) {
        self.pressStartedAt = pressStartedAt
        self.lastCountdownTickAt = lastCountdownTickAt
    }

    /// Only from `.idle`: records the start time and emits `[.pressBegan]`; otherwise no change, no events.
    func pressBegan(state: SOSState, now: Date) -> (driver: SOSHoldDriver, events: [SOSFlow.Event]) {
        guard state == .idle else { return (self, []) }
        return (SOSHoldDriver(pressStartedAt: now), [.pressBegan])
    }

    /// While `.holding`: clears the press and emits `[.pressReleased]`; otherwise clears the press with no events.
    func pressEnded(state: SOSState) -> (driver: SOSHoldDriver, events: [SOSFlow.Event]) {
        let released = SOSHoldDriver(pressStartedAt: nil, lastCountdownTickAt: lastCountdownTickAt)
        guard case .holding = state else { return (released, []) }
        return (released, [.pressReleased])
    }

    /// - `.holding` with a press: emits `[.holdProgress(min(1, elapsed / holdDuration))]`; on reaching 1 it
    ///   clears the press and starts countdown timing at `now`.
    /// - `.countdown` with countdown timing: emits one `.countdownTick` per full second elapsed since the
    ///   last tick (advancing `lastCountdownTickAt` by 1s per tick).
    /// - Any other state: resets the driver, no events.
    func tick(state: SOSState, now: Date) -> (driver: SOSHoldDriver, events: [SOSFlow.Event]) {
        switch state {
        case .holding:
            guard let pressStartedAt else { return (self, []) }
            let progress = min(1, now.timeIntervalSince(pressStartedAt) / SOSFlow.holdDuration)
            guard progress >= 1 else { return (self, [.holdProgress(progress)]) }
            return (SOSHoldDriver(pressStartedAt: nil, lastCountdownTickAt: now), [.holdProgress(1)])
        case .countdown:
            guard let lastTick = lastCountdownTickAt else {
                return (SOSHoldDriver(pressStartedAt: nil, lastCountdownTickAt: now), [])
            }
            let ticks = max(0, Int(now.timeIntervalSince(lastTick)))
            guard ticks > 0 else { return (self, []) }
            let advanced = lastTick.addingTimeInterval(TimeInterval(ticks))
            return (
                SOSHoldDriver(pressStartedAt: nil, lastCountdownTickAt: advanced),
                Array(repeating: .countdownTick, count: ticks)
            )
        case .idle, .active:
            return (SOSHoldDriver(), [])
        }
    }
}
