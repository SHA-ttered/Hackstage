import Foundation
import WatchConnectivity
import os

/// Live watch transport: `sendMessageData` when reachable, `transferUserInfo` otherwise.
/// A live message wakes the locked iPhone app in the background.
@MainActor
final class WCWatchTransport: NSObject, WatchTransporting {
    static let userInfoKey = "message"

    var onMessage: ((WatchMessage) -> Void)?

    private let logger = Logger(subsystem: "com.shatter.demo.watchkitapp", category: "WatchTransport")

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ message: WatchMessage) {
        let session = WCSession.default
        guard session.activationState == .activated else {
            logger.notice("Session not active; dropping \(String(describing: message), privacy: .public)")
            return
        }
        let data: Data
        do {
            data = try WatchMessageCodec.encode(message)
        } catch {
            logger.error("Encoding failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        guard session.isReachable else {
            session.transferUserInfo([Self.userInfoKey: data])
            return
        }
        session.sendMessageData(data, replyHandler: nil) { [logger] error in
            logger.notice("Live send failed, queueing: \(error.localizedDescription, privacy: .public)")
            session.transferUserInfo([Self.userInfoKey: data])
        }
    }

    private func deliver(_ data: Data) {
        do {
            onMessage?(try WatchMessageCodec.decode(data))
        } catch {
            logger.error("Undecodable phone message: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension WCWatchTransport: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard let error else { return }
        Logger(subsystem: "com.shatter.demo.watchkitapp", category: "WatchTransport")
            .error("Activation failed: \(error.localizedDescription, privacy: .public)")
    }

    nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        Task { @MainActor in self.deliver(messageData) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo[Self.userInfoKey] as? Data else { return }
        Task { @MainActor in self.deliver(data) }
    }
}
