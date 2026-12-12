import Foundation
import WatchKit
import Combine
import os

/// Keeps the watch app frontmost during Always-On Display (like the Workout app)
/// using a `WKExtendedRuntimeSession` (`mindfulness` background mode — 60 min, Free Apple ID compatible).
@MainActor
final class ExtendedSessionService: NSObject, ObservableObject {
    @Published private(set) var isActive = false

    private var session: WKExtendedRuntimeSession?
    private let logger = Logger(subsystem: "com.shatter.demo.watchkitapp", category: "ExtendedSession")

    /// Starts a frontmost extended runtime session if one isn't already running or scheduled.
    func startIfNeeded() {
        if let session, session.state == .running || session.state == .scheduled {
            return
        }
        let newSession = WKExtendedRuntimeSession()
        newSession.delegate = self
        session = newSession
        newSession.start()
    }

    /// Ends the current extended runtime session.
    func stop() {
        session?.invalidate()
        session = nil
        isActive = false
    }
}

extension ExtendedSessionService: WKExtendedRuntimeSessionDelegate {
    nonisolated func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        Task { @MainActor in
            self.isActive = true
            self.logger.info("Extended runtime session started (frontmost AOD active)")
        }
    }

    nonisolated func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        Task { @MainActor in
            self.logger.info("Extended runtime session expiring; renewing")
            self.session = nil
            self.isActive = false
            self.startIfNeeded()
        }
    }

    nonisolated func extendedRuntimeSession(
        _ extendedRuntimeSession: WKExtendedRuntimeSession,
        didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
        error: Error?
    ) {
        Task { @MainActor in
            if self.session === extendedRuntimeSession {
                self.session = nil
                self.isActive = false
            }
            if let error {
                self.logger.warning("Extended runtime session invalidated (\(reason.rawValue)): \(error.localizedDescription, privacy: .public)")
            } else {
                self.logger.info("Extended runtime session invalidated (\(reason.rawValue))")
            }
        }
    }
}
