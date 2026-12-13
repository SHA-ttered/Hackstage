import Testing
@testable import ShatterDemo

@Suite("Name field input")
struct NameInputTests {
    @Test("typing keeps only letters, uppercased, at most four", arguments: [
        ("ana", "ANA"), ("anaa", "ANAA"), ("anaab", "ANAA"), ("a1n-a", "ANA"), ("", ""),
        ("  a b ", "AB"), ("12", ""), ("ÀNA", "NA"), ("a😀na", "ANA"),
    ])
    func sanitizes(typed: String, expected: String) {
        #expect(NameInput.sanitized(typed) == expected)
    }

    @Test("Continue is enabled only for a valid name", arguments: [
        ("ANAA", true), ("ANA", false), ("", false), ("anaa", true),
    ])
    func canContinue(typed: String, expected: Bool) {
        #expect((NameInput.name(from: typed) != nil) == expected)
    }
}
