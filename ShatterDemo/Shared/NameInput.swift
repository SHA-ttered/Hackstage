import Foundation

/// What the attendee's name field accepts: ASCII letters only, uppercased, at most `UserName.length`.
enum NameInput {
    private static let upperA = UInt8(ascii: "A")
    private static let upperZ = UInt8(ascii: "Z")

    /// The typed text reduced to what can become a name: other characters are dropped.
    static func sanitized(_ typed: String) -> String {
        let letters = typed.uppercased().utf8.filter { (upperA...upperZ).contains($0) }
        return String(decoding: letters.prefix(UserName.length), as: UTF8.self)
    }

    /// The name for Continue; nil keeps the button disabled.
    static func name(from typed: String) -> UserName? {
        UserName(typed)
    }
}
