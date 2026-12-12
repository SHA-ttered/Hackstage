import SwiftUI

extension Color {
    /// `#RRGGBB` → Color; malformed strings fall back to near-black so visuals never crash.
    init(hex: String) {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let value = digits.count == 6 ? UInt32(digits, radix: 16) ?? 0x111111 : 0x111111
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    static func sosTone(_ tone: SOSTone) -> Color {
        switch tone {
        case .neutral: .gray
        case .arming: .orange
        case .countdown: .yellow
        case .alert: .red
        }
    }
}
