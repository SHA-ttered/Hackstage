import Foundation

/// Runs `action` every `interval` seconds on the main actor; calling the returned closure stops it.
/// Injected into the coordinator and the replay player so tests can fire ticks by hand.
typealias RepeatingScheduler = @MainActor (_ interval: TimeInterval, _ action: @escaping @MainActor () -> Void) -> () -> Void

enum RepeatingTimer {
    /// The real scheduler: a `Timer` on the main run loop.
    @MainActor
    static func schedule(_ interval: TimeInterval, _ action: @escaping @MainActor () -> Void) -> () -> Void {
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
            MainActor.assumeIsolated { action() }
        }
        return { timer.invalidate() }
    }
}
