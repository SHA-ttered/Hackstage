import Foundation

/// Recording transport for tests and previews.
@MainActor
final class MockWatchTransport: WatchTransporting {
    var onMessage: ((WatchMessage) -> Void)?
    private(set) var sent: [WatchMessage] = []

    func send(_ message: WatchMessage) { sent.append(message) }

    /// Simulates a message arriving from the phone.
    func deliver(_ message: WatchMessage) { onMessage?(message) }
}

/// Recording haptics sink for tests and previews.
@MainActor
final class MockHaptics: HapticPlaying {
    private(set) var played: [HapticKind] = []

    func play(_ kind: HapticKind) { played.append(kind) }
}
