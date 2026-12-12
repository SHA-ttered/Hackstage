import SwiftUI
import Combine

/// Press-and-hold behaviour shared by the phone and watch SOS buttons: turns touches and a 20 Hz tick
/// into `SOSFlow` events through `SOSHoldDriver`.
struct SOSHoldGesture: ViewModifier {
    static let tickInterval: TimeInterval = 0.05

    let state: SOSState
    let onEvent: (SOSFlow.Event) -> Void

    @State private var driver = SOSHoldDriver()
    @State private var ticker = Timer.publish(every: tickInterval, on: .main, in: .common).autoconnect()

    func body(content: Content) -> some View {
        content
            // `onPressingChanged(false)` fires on finger lift AND when the system cancels the touch
            // (e.g. watch paging stealing the swipe). DragGesture.onEnded misses cancellation, which left
            // the press "held" and let the ticker run the ring to 100% after a single tap.
            // The infinite duration means `perform` never fires; the 3 s hold is timed by `SOSHoldDriver`.
            .onLongPressGesture(minimumDuration: .infinity, maximumDistance: .infinity, perform: {}) { pressing in
                if pressing {
                    apply(driver.pressBegan(state: state, now: Date()))
                } else {
                    release()
                }
            }
            .onReceive(ticker) { now in
                apply(driver.tick(state: state, now: now))
            }
    }

    /// Always cancels an in-flight hold, even if `state` hasn't re-rendered to `.holding` yet.
    private func release() {
        let hadPress = driver.pressStartedAt != nil
        let result = driver.pressEnded(state: state)
        apply(result)
        if hadPress && result.events.isEmpty { onEvent(.pressReleased) }
    }

    private func apply(_ result: (driver: SOSHoldDriver, events: [SOSFlow.Event])) {
        driver = result.driver
        result.events.forEach(onEvent)
    }
}

extension Animation {
    /// The red fill's growth over the whole hold, run by SwiftUI's render loop as ONE animation from
    /// `.pressBegan` to cover scale. Don't drive the fill from `holdProgress`: the 20 Hz ticker is jittery and
    /// re-animating every 50 ms (with an animation longer than the tick) made the growth visibly stutter.
    /// Control points (1/3, 0) and (2/3, 1) make this cubic Bézier exactly smoothstep `p² (3 − 2p)`.
    static var sosHoldFill: Animation {
        .timingCurve(1.0 / 3, 0, 2.0 / 3, 1, duration: SOSFlow.holdDuration)
    }
}

extension View {
    func sosHoldGesture(state: SOSState, onEvent: @escaping (SOSFlow.Event) -> Void) -> some View {
        modifier(SOSHoldGesture(state: state, onEvent: onEvent))
    }
}
