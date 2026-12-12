import Foundation
import WatchConnectivity
import os

/// How a message reaches the watch.
enum WatchDeliveryRoute: Equatable {
    case liveMessage   // sendMessageData (watch app reachable)
    case queued        // transferUserInfo (delivered later)
}

/// Phone side of WatchConnectivity. Receiving `sosTriggered` wakes the locked app in the background.
@MainActor
final class WatchSyncService: NSObject, WatchSyncing {
    static let userInfoKey = "message"

    var onMessage: ((WatchMessage) -> Void)?

    private let logger = Logger(subsystem: "com.shatter.demo", category: "WatchSync")
    private var session: WCSession? { WCSession.isSupported() ? WCSession.default : nil }

    var isReachable: Bool { session?.isReachable ?? false }

    func activate() {
        guard let session else { return }
        session.delegate = self
        session.activate()
    }

    func send(_ message: WatchMessage) {
        guard let session, session.activationState == .activated else {
            logger.notice("Watch session not active; dropping \(String(describing: message), privacy: .public)")
            return
        }
        let data: Data
        do {
            data = try WatchMessageCodec.encode(message)
        } catch {
            logger.error("Encoding watch message failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        switch Self.route(isReachable: session.isReachable) {
        case .liveMessage:
            session.sendMessageData(data, replyHandler: nil) { [logger] error in
                logger.notice("Live send failed, queueing: \(error.localizedDescription, privacy: .public)")
                session.transferUserInfo([Self.userInfoKey: data])
            }
        case .queued:
            session.transferUserInfo([Self.userInfoKey: data])
        }
    }

    static func route(isReachable: Bool) -> WatchDeliveryRoute {
        isReachable ? .liveMessage : .queued
    }

    private func deliver(_ data: Data) {
        do {
            onMessage?(try WatchMessageCodec.decode(data))
        } catch {
            logger.error("Undecodable watch message: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension WatchSyncService: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard let error else { return }
        Logger(subsystem: "com.shatter.demo", category: "WatchSync")
            .error("Activation failed: \(error.localizedDescription, privacy: .public)")
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()   // re-activate after switching watches
    }

    nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        Task { @MainActor in self.deliver(messageData) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo[Self.userInfoKey] as? Data else { return }
        Task { @MainActor in self.deliver(data) }
    }
}
