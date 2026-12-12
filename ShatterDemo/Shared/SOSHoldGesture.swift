import SwiftUI
import Combine

/// Press-and-hold behaviour shared by the phone and watch SOS buttons: turns touches and a 20 Hz tick
/// into `SOSFlow` events through `SOSHoldDriver`.
struct SOSHoldGesture: ViewModifier {
    static let tickInterval: TimeInterval = 0.05

    let state: SOSState
    let onEvent: (SOSFlow.Event) -> Void

    @State private var driver = SOSHoldDriver()
    @State private var isPressed = false
    private let ticker = Timer.publish(every: tickInterval, on: .main, in: .common).autoconnect()

    func body(content: Content) -> some View {
        content
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !isPressed else { return }
                        isPressed = true
                        apply(driver.pressBegan(state: state, now: Date()))
                    }
                    .onEnded { _ in
                        isPressed = false
                        apply(driver.pressEnded(state: state))
                    }
            )
            .onReceive(ticker) { now in
                apply(driver.tick(state: state, now: now))
            }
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
