import AVFoundation
import Foundation
import NearbyInteraction
import os

/// Peer-to-peer UWB ranging. Tokens travel over BLE GATT as archived `NIDiscoveryToken` data.
@MainActor
final class UWBFinderService: NSObject, UWBFinding {
    var onUpdate: ((UWBReading) -> Void)?
    var onCoaching: ((UWBCoaching?) -> Void)?

    var onLost: (() -> Void)?

    private var session: NISession?
    /// The running configuration, kept so ranging can be resumed after a timeout or a suspension.
    private var config: NINearbyPeerConfiguration?
    /// This session's token as archived once. The bytes are served to the peer and compared to spot a new
    /// session, so they must not change while the session lives (a fresh archive is not guaranteed to match).
    private var archivedToken: Data?
    /// The peer token the live session runs with: running it again would restart ranging and direction.
    private var runningPeerToken: Data?
    /// Readings are arriving; false again once the peer is lost, the session is suspended or it ends.
    private var isRanging = false
    private let logger = UWBFinderService.log
    private nonisolated static let log = Logger(subsystem: "com.shatter.demo", category: "UWB")

    var isSupported: Bool {
        NISession.deviceCapabilities.supportsPreciseDistanceMeasurement
    }

    /// The archived discovery token of this device's session (created on first use).
    /// The same bytes for the whole session; a new session (after `stop` or an invalidation) has new ones.
    func localToken() -> Data? {
        guard isSupported else { return nil }
        let current = activeSession()
        if let archivedToken { return archivedToken }
        guard let token = current.discoveryToken else { return nil }
        do {
            let data = try NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
            archivedToken = data
            return data
        } catch {
            logger.error("Archiving UWB token failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    @discardableResult
    func run(peerToken: Data, findsDirection: Bool) -> Bool {
        guard isSupported, let token = Self.unarchiveToken(peerToken) else { return false }
        if Self.shouldSkipRun(
            peerToken: peerToken, runningPeerToken: runningPeerToken, hasSession: session != nil, isRanging: isRanging
        ) {
            logger.notice("UWB run skipped: already ranging with this peer token")
            return true
        }
        let config = NINearbyPeerConfiguration(peerToken: token)
        // Direction on newer iPhones needs camera assistance (ARKit); needs NSCameraUsageDescription.
        // Only the medic asks for it: the attendee's phone is in a hand or a pocket and needs distance only.
        if findsDirection, NISession.deviceCapabilities.supportsCameraAssistance {
            config.isCameraAssistanceEnabled = true
        }
        self.config = config
        runningPeerToken = peerToken
        logger.notice("UWB run: peer token \(peerToken.count) B, camera assistance \(config.isCameraAssistanceEnabled)")
        activeSession().run(config)
        return true
    }

    /// Camera assistance needs camera access. Asked when the Medic role starts, so the prompt never shows
    /// up later on a phone nobody is looking at (an unanswered prompt holds ranging back).
    func prepareDirection() {
        guard NISession.deviceCapabilities.supportsCameraAssistance,
              AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined else { return }
        AVCaptureDevice.requestAccess(for: .video) { granted in
            Self.log.notice("Camera access for UWB direction: \(granted ? "granted" : "denied", privacy: .public)")
        }
    }

    func stop() {
        session?.invalidate()
        forgetSession()
    }

    /// Whether a `run` would only restart what is already working: the live session is ranging (readings
    /// arrive) with this same peer token. A re-run would reset ranging and camera-assisted direction.
    /// Once ranging stopped (peer lost, suspended, ended) a run always goes through.
    nonisolated static func shouldSkipRun(peerToken: Data, runningPeerToken: Data?, hasSession: Bool, isRanging: Bool) -> Bool {
        hasSession && isRanging && runningPeerToken == peerToken
    }

    /// Unarchives a peer token; nil for anything that isn't a securely archived `NIDiscoveryToken`.
    /// Not for tests: putting `NIDiscoveryToken?` inside `#expect` segfaults the Simulator test host
    /// (Swift metadata for the NearbyInteraction type is unavailable there). Test `isValidToken` instead.
    static func unarchiveToken(_ data: Data) -> NIDiscoveryToken? {
        try? NSKeyedUnarchiver.unarchivedObject(ofClass: NIDiscoveryToken.self, from: data)
    }

    /// Whether `data` is a securely archived `NIDiscoveryToken`. Test-friendly wrapper around `unarchiveToken`.
    static func isValidToken(_ data: Data) -> Bool {
        unarchiveToken(data) != nil
    }

    /// Drops the session and everything tied to it, so the next one starts with a new token.
    private func forgetSession() {
        session = nil
        config = nil
        archivedToken = nil
        runningPeerToken = nil
        isRanging = false
    }

    private func activeSession() -> NISession {
        if let session { return session }
        let created = NISession()
        created.delegate = self
        session = created
        return created
    }
}

extension UWBFinderService: NISessionDelegate {
    nonisolated func session(_ session: NISession, didUpdate nearbyObjects: [NINearbyObject]) {
        guard let object = nearbyObjects.first else { return }
        let direction = object.direction.map { Vector3(x: $0.x, y: $0.y, z: $0.z) }
        let reading = UWBReading(distance: object.distance, direction: direction, horizontalAngle: object.horizontalAngle)
        Task { @MainActor in
            if self.session === session { self.isRanging = true }
            self.onUpdate?(reading)
        }
    }

    /// Camera Assistance status: until it converges there is distance but no direction, and Apple
    /// says what the user must do (sweep, move, more light). Forwarded so the finder can coach the medic.
    nonisolated func session(
        _ session: NISession,
        didUpdateAlgorithmConvergence convergence: NIAlgorithmConvergence,
        for object: NINearbyObject?
    ) {
        Self.log.notice("UWB convergence: \(String(describing: convergence.status), privacy: .public)")
        let coaching: UWBCoaching?
        switch convergence.status {
        case .notConverged(let reasons):
            coaching = UWBCoaching.from(
                lighting: reasons.contains(.insufficientLighting),
                horizontal: reasons.contains(.insufficientHorizontalSweep),
                vertical: reasons.contains(.insufficientVerticalSweep),
                movement: reasons.contains(.insufficientMovement)
            )
        default:
            coaching = nil
        }
        Task { @MainActor in self.onCoaching?(coaching) }
    }

    /// The peer stopped answering: its phone was locked (its session is suspended), it went out of
    /// range, or it ended. Report it so the stale reading is dropped, and after a timeout run the same
    /// configuration again so ranging resumes by itself when the peer is back.
    nonisolated func session(
        _ session: NISession,
        didRemove nearbyObjects: [NINearbyObject],
        reason: NINearbyObject.RemovalReason
    ) {
        let timedOut = reason == .timeout
        Self.log.notice("UWB peer removed: \(timedOut ? "timeout" : "peer ended", privacy: .public)")
        Task { @MainActor in
            if self.session === session { self.isRanging = false }
            self.onLost?()
            if timedOut, self.session === session, let config = self.config { session.run(config) }
        }
    }

    /// This phone was locked or the app left the foreground: ranging is paused.
    nonisolated func sessionWasSuspended(_ session: NISession) {
        Self.log.notice("UWB session suspended")
        Task { @MainActor in
            if self.session === session { self.isRanging = false }
            self.onLost?()
        }
    }

    /// Back in the foreground: a suspended session does not resume by itself.
    nonisolated func sessionSuspensionEnded(_ session: NISession) {
        Self.log.notice("UWB session suspension ended")
        Task { @MainActor in
            guard self.session === session, let config = self.config else { return }
            session.run(config)
        }
    }

    nonisolated func session(_ session: NISession, didInvalidateWith error: Error) {
        Task { @MainActor in
            self.logger.error("UWB session invalidated: \(error.localizedDescription, privacy: .public)")
            guard self.session === session else { return }
            // The next session gets a new token: report it so an attendee with an SOS on serves the new one.
            self.forgetSession()
            self.onLost?()
        }
    }
}
