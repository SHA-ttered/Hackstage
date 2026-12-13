import Foundation

/// A person's id: exactly four letters A-Z, four ASCII bytes on the wire.
struct UserName: Hashable, Comparable, Sendable {
    static let length = 4

    let letters: String

    /// Trims and uppercases; fails unless the result is exactly four ASCII letters.
    init?(_ text: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard Self.isValid(Array(cleaned.utf8)) else { return nil }
        letters = cleaned
    }

    init?(bytes: [UInt8]) {
        guard Self.isValid(bytes) else { return nil }
        letters = String(decoding: bytes, as: UTF8.self)
    }

    var bytes: [UInt8] { Array(letters.utf8) }

    static func < (lhs: UserName, rhs: UserName) -> Bool {
        lhs.letters < rhs.letters
    }

    private static let upperA = UInt8(ascii: "A")
    private static let upperZ = UInt8(ascii: "Z")

    private static func isValid(_ bytes: [UInt8]) -> Bool {
        bytes.count == length && bytes.allSatisfy { (upperA...upperZ).contains($0) }
    }
}
