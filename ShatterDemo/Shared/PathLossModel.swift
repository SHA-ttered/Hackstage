import Foundation

/// Reference power at 1 m (`p0`, dBm) and path-loss exponent (`n`) for one kind of receiver.
struct CalibrationProfile: Equatable, Sendable {
    static let minExponent = 1.6
    static let maxExponent = 4.0
    /// A phone listening to a phone.
    static let phone = CalibrationProfile(p0: -59, n: 2.5)
    /// An ESP32 node (Plusivo ESP32-WROOM-32) listening to a foreground attendee iPhone.
    /// Measured 2026-12-11 in the team's apartment (median RSSI over 20 s): −64 dBm at 1 m,
    /// −66 at 2 m, −69 at 4 m. The fitted exponent (≈0.8) is below the physical range because of
    /// indoor multipath, so `n` sits at `minExponent`. Re-measure in the demo room.
    static let esp32 = CalibrationProfile(p0: -64, n: minExponent)

    let p0: Double
    let n: Double

    init(p0: Double, n: Double) {
        self.p0 = p0
        self.n = min(max(n, Self.minExponent), Self.maxExponent)
    }
}

/// Log-distance path-loss model: `rssi = p0 - 10 n log10(d) + bias`.
enum PathLossModel {
    static let minDistance = 0.5
    /// RSSI standard deviation never assumed below this (dB); real spread is noisier than a short window shows.
    static let rssiSigmaFloor = 3.0

    static func distance(rssi: Double, profile: CalibrationProfile, maxDistance: Double) -> Double {
        let raw = pow(10, (profile.p0 - rssi) / (10 * profile.n))
        return min(max(raw, minDistance), maxDistance)
    }

    /// Distance uncertainty (m) for an RSSI uncertainty of `max(3 dB, rssiSpread)`.
    static func sigma(distance: Double, rssiSpread: Double, n: Double) -> Double {
        let sigmaDB = max(rssiSigmaFloor, rssiSpread)
        return distance * log(10) / (10 * n) * sigmaDB
    }

    static func predictedRSSI(distance: Double, profile: CalibrationProfile, bias: Double) -> Double {
        profile.p0 - 10 * profile.n * log10(max(distance, minDistance)) + bias
    }
}
