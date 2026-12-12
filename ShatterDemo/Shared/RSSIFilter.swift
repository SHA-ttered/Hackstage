import Foundation

/// Exponential moving average over BLE RSSI samples (immutable).
struct RSSIFilter: Equatable, Sendable {
    let alpha: Double
    let value: Double?

    init(alpha: Double = 0.3, value: Double? = nil) {
        self.alpha = alpha
        self.value = value
    }

    /// First sample becomes the value; later samples: `alpha * sample + (1 - alpha) * value`.
    func adding(_ sample: Double) -> RSSIFilter {
        guard let value else { return RSSIFilter(alpha: alpha, value: sample) }
        return RSSIFilter(alpha: alpha, value: alpha * sample + (1 - alpha) * value)
    }
}

/// Hot/cold radar buckets for the Medic's `RadarView`.
enum ProximityLevel: Int, Comparable, CaseIterable, Sendable {
    case lost, cold, warm, hot, onTop

    /// nil → lost; < -85 → cold; < -70 → warm; < -55 → hot; otherwise onTop.
    static func level(forRSSI rssi: Double?) -> ProximityLevel {
        guard let rssi else { return .lost }
        if rssi < -85 { return .cold }
        if rssi < -70 { return .warm }
        if rssi < -55 { return .hot }
        return .onTop
    }

    /// Like `level(forRSSI:)`, but sticky: leaving `previous` needs the RSSI to be `margin` dB past the
    /// boundary, so a signal hovering on a boundary doesn't flip between two levels. Losing the signal
    /// (nil) and the first reading (from `.lost`) apply at once.
    static func level(forRSSI rssi: Double?, previous: ProximityLevel, margin: Double = 4) -> ProximityLevel {
        let raw = level(forRSSI: rssi)
        guard let rssi, previous != .lost, raw != previous else { return raw }
        if raw > previous {
            let confirmed = level(forRSSI: rssi - margin)
            return confirmed > previous ? confirmed : previous
        }
        let confirmed = level(forRSSI: rssi + margin)
        return confirmed < previous ? confirmed : previous
    }

    /// "Searching…", "Cold", "Warm", "Hot", "Right here".
    var label: String {
        switch self {
        case .lost: "Searching…"
        case .cold: "Cold"
        case .warm: "Warm"
        case .hot: "Hot"
        case .onTop: "Right here"
        }
    }

    static func < (lhs: ProximityLevel, rhs: ProximityLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
