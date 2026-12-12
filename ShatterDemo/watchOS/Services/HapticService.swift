import Foundation
import WatchKit
import UserNotifications
import Combine
import os

/// How a haptic is delivered on the watch.
enum HapticDelivery: Equatable {
    case none            // haptics disabled, or a minor cue while the wrist is down
    case taptic          // `WKInterfaceDevice.play` (wrist up)
    case notification    // local notification (wrist down / AOD: `play` is blocked)
}

/// Taptic Engine when the wrist is up; standard local notifications for important cues when it's down.
@MainActor
final class HapticService: ObservableObject, HapticPlaying {
    @Published var hapticsEnabled = true
    /// Set by the views from `@Environment(\.isLuminanceReduced)`.
    var isLuminanceReduced = false

    private let logger = Logger(subsystem: "com.shatter.demo.watchkitapp", category: "Haptics")

    func play(_ kind: HapticKind) {
        switch Self.delivery(for: kind, enabled: hapticsEnabled, isLuminanceReduced: isLuminanceReduced) {
        case .none:
            return
        case .taptic:
            WKInterfaceDevice.current().play(Self.wkType(for: kind))
        case .notification:
            postNotification(for: kind)
        }
    }

    func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [logger] _, error in
            guard let error else { return }
            logger.error("Notification authorization failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// disabled → none; wrist up → taptic; wrist down → notification for `.notification`/`.drop`, none otherwise.
    static func delivery(for kind: HapticKind, enabled: Bool, isLuminanceReduced: Bool) -> HapticDelivery {
        guard enabled else { return .none }
        guard isLuminanceReduced else { return .taptic }
        switch kind {
        case .notification, .drop: return .notification
        case .click, .start, .success: return .none
        }
    }

    /// click → .click, start → .start, notification → .notification, success → .success, drop → .directionUp.
    static func wkType(for kind: HapticKind) -> WKHapticType {
        switch kind {
        case .click: .click
        case .start: .start
        case .notification: .notification
        case .success: .success
        case .drop: .directionUp
        }
    }

    private func postNotification(for kind: HapticKind) {
        let content = UNMutableNotificationContent()
        content.title = kind == .drop ? "The drop is here" : "Shatter"
        content.body = kind == .drop ? "Raise your wrist for the show." : "Medic is close."
        content.sound = .default
        let request = UNNotificationRequest(identifier: "haptic-\(kind)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { [logger] error in
            guard let error else { return }
            logger.error("Haptic notification failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
