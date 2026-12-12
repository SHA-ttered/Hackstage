import Foundation
import Testing
@testable import ShatterDemo

@Suite("SOSHoldDriver")
struct SOSHoldDriverTests {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    // MARK: pressBegan

    @Test("pressBegan from idle records the start and emits pressBegan")
    func pressBeganFromIdle() {
        let result = SOSHoldDriver().pressBegan(state: .idle, now: t0)
        #expect(result.driver.pressStartedAt == t0)
        #expect(result.events == [.pressBegan])
    }

    @Test("pressBegan outside idle changes nothing",
          arguments: [SOSState.holding(progress: 0.2), .countdown(secondsLeft: 3), .active(sosID: 1)])
    func pressBeganOutsideIdle(state: SOSState) {
        let driver = SOSHoldDriver()
        let result = driver.pressBegan(state: state, now: t0)
        #expect(result.driver == driver)
        #expect(result.events.isEmpty)
    }

    // MARK: pressEnded

    @Test("pressEnded while holding clears the press and emits pressReleased")
    func pressEndedWhileHolding() {
        let driver = SOSHoldDriver(pressStartedAt: t0)
        let result = driver.pressEnded(state: .holding(progress: 0.4))
        #expect(result.driver.pressStartedAt == nil)
        #expect(result.events == [.pressReleased])
    }

    @Test("pressEnded in other states clears the press and emits nothing",
          arguments: [SOSState.idle, .countdown(secondsLeft: 2), .active(sosID: 1)])
    func pressEndedElsewhere(state: SOSState) {
        let driver = SOSHoldDriver(pressStartedAt: t0)
        let result = driver.pressEnded(state: state)
        #expect(result.driver.pressStartedAt == nil)
        #expect(result.events.isEmpty)
    }

    // MARK: hold progress

    @Test("tick while holding reports progress as elapsed / 3s",
          arguments: [(0.0, 0.0), (1.5, 0.5), (1.0, 1.0 / 3.0), (2.4, 0.8)])
    func holdProgressOverTime(elapsed: Double, expected: Double) throws {
        let driver = SOSHoldDriver(pressStartedAt: t0)
        let result = driver.tick(state: .holding(progress: 0), now: t0.addingTimeInterval(elapsed))

        #expect(result.events.count == 1)
        guard case let .holdProgress(progress)? = result.events.first else {
            Issue.record("expected a holdProgress event, got \(result.events)")
            return
        }
        // Date stores seconds since 2001 as a Double, so offsets carry ~1e-7 s of rounding.
        #expect(abs(progress - expected) < 1e-6)
        #expect(result.driver.pressStartedAt == t0)   // still pressing
    }

    @Test("progress is clamped to 1 and the hold completes at 3 seconds",
          arguments: [3.0, 3.4, 10.0])
    func holdCompletes(elapsed: Double) {
        let now = t0.addingTimeInterval(elapsed)
        let driver = SOSHoldDriver(pressStartedAt: t0)

        let result = driver.tick(state: .holding(progress: 0.9), now: now)

        #expect(result.events == [.holdProgress(1)])
        #expect(result.driver.pressStartedAt == nil)
        #expect(result.driver.lastCountdownTickAt == now)
    }

    @Test("tick while holding without a press records nothing and starts no countdown")
    func holdingWithoutPressEmitsNoCountdown() {
        let result = SOSHoldDriver().tick(state: .holding(progress: 0.2), now: t0)
        #expect(result.driver.lastCountdownTickAt == nil)
        #expect(result.events.allSatisfy { $0 != .countdownTick })
    }

    // MARK: countdown ticks

    @Test("no countdown tick before a full second has elapsed")
    func noTickBeforeOneSecond() {
        let driver = SOSHoldDriver(lastCountdownTickAt: t0)
        let result = driver.tick(state: .countdown(secondsLeft: 5), now: t0.addingTimeInterval(0.9))
        #expect(result.events.isEmpty)
        #expect(result.driver.lastCountdownTickAt == t0)
    }

    @Test("one tick per full second, advancing the reference by exactly 1s")
    func oneTickPerSecond() {
        let driver = SOSHoldDriver(lastCountdownTickAt: t0)
        let result = driver.tick(state: .countdown(secondsLeft: 5), now: t0.addingTimeInterval(1.3))
        #expect(result.events == [.countdownTick])
        #expect(result.driver.lastCountdownTickAt == t0.addingTimeInterval(1))
    }

    @Test("a late tick catches up with one event per missed second")
    func catchesUpMissedSeconds() {
        let driver = SOSHoldDriver(lastCountdownTickAt: t0)
        let result = driver.tick(state: .countdown(secondsLeft: 5), now: t0.addingTimeInterval(2.5))
        #expect(result.events == [.countdownTick, .countdownTick])
        #expect(result.driver.lastCountdownTickAt == t0.addingTimeInterval(2))
    }

    @Test("ticking at 10 Hz for 5 seconds yields exactly 5 countdown ticks")
    func tenHertzYieldsFiveTicks() {
        var driver = SOSHoldDriver(lastCountdownTickAt: t0)
        var ticks = 0
        for i in 1...50 {
            let result = driver.tick(state: .countdown(secondsLeft: 5), now: t0.addingTimeInterval(Double(i) * 0.1 + 0.001))
            driver = result.driver
            ticks += result.events.filter { $0 == .countdownTick }.count
        }
        #expect(ticks == 5)
    }

    // MARK: other states

    @Test("tick in idle or active resets the driver with no events",
          arguments: [SOSState.idle, .active(sosID: 5)])
    func tickInOtherStatesResets(state: SOSState) {
        let driver = SOSHoldDriver(pressStartedAt: t0, lastCountdownTickAt: t0)
        let result = driver.tick(state: state, now: t0.addingTimeInterval(10))
        #expect(result.driver == SOSHoldDriver())
        #expect(result.events.isEmpty)
    }

    @Test("hold then countdown works end to end through the driver")
    func holdThenCountdown() {
        var driver = SOSHoldDriver()
        var state = SOSState.idle
        var triggered: [SOSFlow.Effect] = []
        var now = t0

        func apply(_ events: [SOSFlow.Event]) {
            for event in events {
                let result = SOSFlow.next(state, event, newID: { 55 })
                state = result.state
                triggered += result.effects.filter { if case .trigger = $0 { true } else { false } }
            }
        }

        let began = driver.pressBegan(state: state, now: now)
        driver = began.driver
        apply(began.events)
        for _ in 0..<31 {
            now = now.addingTimeInterval(0.1)
            let result = driver.tick(state: state, now: now)
            driver = result.driver
            apply(result.events)
        }
        #expect(state == .countdown(secondsLeft: 5))

        for _ in 0..<52 {
            now = now.addingTimeInterval(0.1)
            let result = driver.tick(state: state, now: now)
            driver = result.driver
            apply(result.events)
        }
        #expect(state == .active(sosID: 55))
        #expect(triggered == [.trigger(sosID: 55)])
    }
}
