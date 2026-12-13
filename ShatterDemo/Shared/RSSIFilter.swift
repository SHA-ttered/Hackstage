import Foundation

/// Exponential moving average over BLE RSSI samples (immutable). Smooths the token-swap range check and the anchor readings.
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
