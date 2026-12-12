import Foundation
import Testing
@testable import ShatterDemo

@Suite("SOSFlow")
struct SOSFlowTests {
    private let fixedID: UInt32 = 0xC0FFEE

    private func step(_ state: SOSState, _ event: SOSFlow.Event) -> (state: SOSState, effects: [SOSFlow.Effect]) {
        SOSFlow.next(state, event, newID: { fixedID })
    }

    static let allStates: [SOSState] = [
        .idle, .holding(progress: 0.5), .countdown(secondsLeft: 3), .active(sosID: 42),
    ]

    @Test("constants match the spec")
    func constants() {
        #expect(SOSFlow.holdDuration == 3)
        #expect(SOSFlow.stopWindowSeconds == 5)
    }

    // MARK: press / hold

    @Test("idle + pressBegan starts holding at 0 with a click")
    func pressBeganFromIdle() {
        let result = step(.idle, .pressBegan)
        #expect(result.state == .holding(progress: 0))
        #expect(result.effects == [.haptic(.click)])
    }

    @Test("holding progress below 1/3 updates the ring without haptics")
    func holdProgressBelowFirstThreshold() {
        let result = step(.holding(progress: 0), .holdProgress(0.2))
        #expect(result.state == .holding(progress: 0.2))
        #expect(result.effects.isEmpty)
    }

    @Test("crossing 1/3 emits one click")
    func crossesFirstThird() {
        let result = step(.holding(progress: 0.30), .holdProgress(0.36))
        #expect(result.state == .holding(progress: 0.36))
        #expect(result.effects == [.haptic(.click)])
    }

    @Test("crossing 2/3 emits one click")
    func crossesSecondThird() {
        let result = step(.holding(progress: 0.60), .holdProgress(0.70))
        #expect(result.state == .holding(progress: 0.70))
        #expect(result.effects == [.haptic(.click)])
    }

    @Test("progress that stays between thresholds emits nothing",
          arguments: [(0.40, 0.50), (0.10, 0.20), (0.70, 0.95)])
    func noHapticBetweenThresholds(from: Double, to: Double) {
        let result = step(.holding(progress: from), .holdProgress(to))
        #expect(result.state == .holding(progress: to))
        #expect(result.effects.isEmpty)
    }

    @Test("each threshold clicks only once as progress keeps rising")
    func thresholdNotRepeated() {
        let first = step(.holding(progress: 0.30), .holdProgress(0.40))
        let second = step(first.state, .holdProgress(0.50))
        #expect(first.effects == [.haptic(.click)])
        #expect(second.effects.isEmpty)
    }

    @Test("completing the hold starts a 5 second countdown with the start haptic",
          arguments: [1.0, 1.2])
    func holdCompletes(progress: Double) {
        let result = step(.holding(progress: 0.9), .holdProgress(progress))
        #expect(result.state == .countdown(secondsLeft: 5))
        #expect(result.effects == [.haptic(.start)])
    }

    @Test("releasing while holding returns to idle and sends nothing")
    func releaseWhileHolding() {
        let result = step(.holding(progress: 0.8), .pressReleased)
        #expect(result.state == .idle)
        #expect(result.effects.isEmpty)
    }

    // MARK: countdown

    @Test("countdown ticks down by one with no effects", arguments: [5, 4, 3, 2])
    func countdownTick(n: Int) {
        let result = step(.countdown(secondsLeft: n), .countdownTick)
        #expect(result.state == .countdown(secondsLeft: n - 1))
        #expect(result.effects.isEmpty)
    }

    @Test("countdown reaching 0 activates with the generated ID and emits exactly one trigger")
    func countdownReachesZero() {
        let result = step(.countdown(secondsLeft: 1), .countdownTick)
        #expect(result.state == .active(sosID: fixedID))
        #expect(result.effects == [.trigger(sosID: fixedID), .haptic(.notification)])
        #expect(result.effects.filter { if case .trigger = $0 { true } else { false } }.count == 1)
    }

    @Test("the ID generator is the source of the sosID")
    func usesInjectedGenerator() {
        let result = SOSFlow.next(.countdown(secondsLeft: 1), .countdownTick, newID: { 777 })
        #expect(result.state == .active(sosID: 777))
        #expect(result.effects.contains(.trigger(sosID: 777)))
    }

    @Test("cancel during the stop window returns to idle and emits nothing",
          arguments: [5, 3, 1])
    func cancelInCountdown(n: Int) {
        let result = step(.countdown(secondsLeft: n), .cancelTapped)
        #expect(result.state == .idle)
        #expect(result.effects.isEmpty)
    }

    @Test("a full uninterrupted run triggers exactly once")
    func fullRunTriggersOnce() {
        var state = SOSState.idle
        var effects: [SOSFlow.Effect] = []
        let events: [SOSFlow.Event] = [.pressBegan, .holdProgress(0.4), .holdProgress(0.7), .holdProgress(1)]
            + Array(repeating: .countdownTick, count: SOSFlow.stopWindowSeconds)
        for event in events {
            let result = step(state, event)
            state = result.state
            effects += result.effects
        }
        #expect(state == .active(sosID: fixedID))
        #expect(effects.filter { $0 == .trigger(sosID: fixedID) }.count == 1)
    }

    // MARK: active

    @Test("I'm OK while active returns to idle and emits a cancel for that ID")
    func imOK() {
        let result = step(.active(sosID: 42), .imOKTapped)
        #expect(result.state == .idle)
        #expect(result.effects == [.cancel(sosID: 42)])
    }

    @Test("remoteCancelled while active returns to idle with no effects")
    func remoteCancelWhileActive() {
        let result = step(.active(sosID: 42), .remoteCancelled)
        #expect(result.state == .idle)
        #expect(result.effects.isEmpty)
    }

    // MARK: remote activation

    @Test("remoteActivated from any non-active state mirrors active with no effects",
          arguments: [SOSState.idle, .holding(progress: 0.4), .countdown(secondsLeft: 2)])
    func remoteActivated(from state: SOSState) {
        let result = step(state, .remoteActivated(sosID: 99))
        #expect(result.state == .active(sosID: 99))
        #expect(result.effects.isEmpty)
    }

    // MARK: demo reset

    @Test("demoReset returns to idle from every state with no effects", arguments: allStates)
    func demoReset(from state: SOSState) {
        let result = step(state, .demoReset)
        #expect(result.state == .idle)
        #expect(result.effects.isEmpty)
    }

    // MARK: unrelated events

    struct Unrelated: CustomTestStringConvertible, Sendable {
        let state: SOSState
        let event: SOSFlow.Event
        var testDescription: String { "\(state) + \(event)" }
    }

    static let unrelated: [Unrelated] = [
        Unrelated(state: .idle, event: .pressReleased),
        Unrelated(state: .idle, event: .holdProgress(0.5)),
        Unrelated(state: .idle, event: .countdownTick),
        Unrelated(state: .idle, event: .cancelTapped),
        Unrelated(state: .idle, event: .imOKTapped),
        Unrelated(state: .idle, event: .remoteCancelled),
        Unrelated(state: .holding(progress: 0.5), event: .pressBegan),
        Unrelated(state: .holding(progress: 0.5), event: .countdownTick),
        Unrelated(state: .holding(progress: 0.5), event: .cancelTapped),
        Unrelated(state: .holding(progress: 0.5), event: .imOKTapped),
        Unrelated(state: .holding(progress: 0.5), event: .remoteCancelled),
        Unrelated(state: .countdown(secondsLeft: 3), event: .pressBegan),
        Unrelated(state: .countdown(secondsLeft: 3), event: .pressReleased),
        Unrelated(state: .countdown(secondsLeft: 3), event: .holdProgress(0.5)),
        Unrelated(state: .countdown(secondsLeft: 3), event: .imOKTapped),
        Unrelated(state: .countdown(secondsLeft: 3), event: .remoteCancelled),
        Unrelated(state: .active(sosID: 42), event: .pressBegan),
        Unrelated(state: .active(sosID: 42), event: .pressReleased),
        Unrelated(state: .active(sosID: 42), event: .holdProgress(1)),
        Unrelated(state: .active(sosID: 42), event: .countdownTick),
        Unrelated(state: .active(sosID: 42), event: .cancelTapped),
        Unrelated(state: .active(sosID: 42), event: .remoteActivated(sosID: 7)),
    ]

    @Test("unrelated events leave the state unchanged with no effects", arguments: unrelated)
    func unrelatedEventsAreIgnored(case item: Unrelated) {
        let result = step(item.state, item.event)
        #expect(result.state == item.state)
        #expect(result.effects.isEmpty)
    }
}
