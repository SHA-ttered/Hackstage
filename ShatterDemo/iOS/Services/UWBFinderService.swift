import Foundation
import NearbyInteraction
import os

/// Peer-to-peer UWB ranging. Tokens travel over BLE GATT as archived `NIDiscoveryToken` data.
@MainActor
final class UWBFinderService: NSObject, UWBFinding {
    var onUpdate: ((UWBReading) -> Void)?
    var onCoaching: ((UWBCoaching?) -> Void)?

    private var session: NISession?
    private let logger = Logger(subsystem: "com.shatter.demo", category: "UWB")

    var isSupported: Bool {
        NISession.deviceCapabilities.supportsPreciseDistanceMeasurement
    }

    /// The archived discovery token of this device's session (created on first use).
    func localToken() -> Data? {
        guard isSupported, let token = activeSession().discoveryToken else { return nil }
        do {
            return try NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
        } catch {
            logger.error("Archiving UWB token failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    @discardableResult
    func run(peerToken: Data) -> Bool {
        guard isSupported, let token = Self.unarchiveToken(peerToken) else { return false }
        let config = NINearbyPeerConfiguration(peerToken: token)
        // Direction on newer iPhones needs camera assistance (ARKit); needs NSCameraUsageDescription.
        if NISession.deviceCapabilities.supportsCameraAssistance {
            config.isCameraAssistanceEnabled = true
        }
        activeSession().run(config)
        return true
    }

    func stop() {
        session?.invalidate()
        session = nil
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
        Task { @MainActor in self.onUpdate?(reading) }
    }

    /// Camera Assistance status: until it converges there is distance but no direction, and Apple
    /// says what the user must do (sweep, move, more light). Forwarded so the finder can coach the medic.
    nonisolated func session(
        _ session: NISession,
        didUpdateAlgorithmConvergence convergence: NIAlgorithmConvergence,
        for object: NINearbyObject?
    ) {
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

    nonisolated func session(_ session: NISession, didInvalidateWith error: Error) {
        Task { @MainActor in
            self.logger.error("UWB session invalidated: \(error.localizedDescription, privacy: .public)")
            if self.session === session { self.session = nil }
        }
    }
}
