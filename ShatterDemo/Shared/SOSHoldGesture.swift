import SwiftUI
import Combine

/// Press-and-hold behaviour shared by the phone and watch SOS buttons: turns touches and a 20 Hz tick
/// into `SOSFlow` events through `SOSHoldDriver`.
struct SOSHoldGesture: ViewModifier {
    static let tickInterval: TimeInterval = 0.05

    let state: SOSState
    let onEvent: (SOSFlow.Event) -> Void

    @State private var driver = SOSHoldDriver()
    private let ticker = Timer.publish(every: tickInterval, on: .main, in: .common).autoconnect()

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

extension View {
    func sosHoldGesture(state: SOSState, onEvent: @escaping (SOSFlow.Event) -> Void) -> some View {
        modifier(SOSHoldGesture(state: state, onEvent: onEvent))
    }
}
