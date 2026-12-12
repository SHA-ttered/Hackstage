import Foundation
import UserNotifications
import os

/// Standard `.active` local notifications (no paid Time Sensitive entitlement needed).
@MainActor
final class LocalNotificationService: NSObject, LocalNotifying {
    static let medicNearbyIdentifier = "medic-nearby"
    static let medicNearbyTitle = "Medic is close"
    static let medicNearbyBody = "Tap so they can find you."

    /// Called when the user taps the "Medic is close" notification.
    var onMedicNearbyTapped: (() -> Void)?

    private let center: UNUserNotificationCenter
    private let logger = Logger(subsystem: "com.shatter.demo", category: "Notifications")

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
        super.init()
        center.delegate = self
    }

    func requestAuthorization() {
        center.requestAuthorization(options: [.alert, .sound]) { [logger] granted, error in
            if let error {
                logger.error("Notification authorization failed: \(error.localizedDescription, privacy: .public)")
            } else if !granted {
                logger.notice("Notifications denied; the Medic-nearby alert will only show in-app")
            }
        }
    }

    func postMedicNearby() {
        center.add(Self.makeMedicNearbyRequest()) { [logger] error in
            guard let error else { return }
            logger.error("Posting medic-nearby failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The request posted by `postMedicNearby` (immediate, `.active` interruption level, default sound).
    static func makeMedicNearbyRequest() -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = medicNearbyTitle
        content.body = medicNearbyBody
        content.sound = .default
        content.interruptionLevel = .active
        return UNNotificationRequest(identifier: medicNearbyIdentifier, content: content, trigger: nil)
    }
}

extension LocalNotificationService: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let isMedicNearby = response.notification.request.identifier == Self.medicNearbyIdentifier
        Task { @MainActor in
            if isMedicNearby { self.onMedicNearbyTapped?() }
            completionHandler()
        }
    }
}
