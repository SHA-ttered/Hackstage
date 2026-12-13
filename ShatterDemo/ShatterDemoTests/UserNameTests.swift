import Foundation
import Testing
@testable import ShatterDemo

@Suite("UserName (4 letters, 4 bytes on the wire)")
struct UserNameTests {
    @Test("four letters are accepted and uppercased")
    func accepts() {
        #expect(UserName("anaB")?.letters == "ANAB")
    }

    @Test("surrounding whitespace is trimmed")
    func trims() {
        #expect(UserName("  anax ")?.letters == "ANAX")
        #expect(UserName("\nbobo\n")?.letters == "BOBO")
    }

    @Test("wrong length is rejected")
    func length() {
        #expect(UserName("") == nil)
        #expect(UserName("ANA") == nil)
        #expect(UserName("ANABE") == nil)
    }

    @Test("digits, punctuation, inner spaces, accents and emoji are rejected")
    func invalid() {
        #expect(UserName("AN4A") == nil)
        #expect(UserName("AN-A") == nil)
        #expect(UserName("AN A") == nil)
        #expect(UserName("ÁNAA") == nil)
        #expect(UserName("ANA😀") == nil)
    }

    @Test("the wire form is the 4 ASCII bytes and round-trips")
    func wire() {
        let name = UserName("ana\u{62}")!
        #expect(name.bytes == [0x41, 0x4E, 0x41, 0x42])
        #expect(UserName(bytes: name.bytes) == name)
    }

    @Test("decoding bytes of the wrong count or value fails")
    func badBytes() {
        #expect(UserName(bytes: [0x41, 0x4E, 0x41]) == nil)
        #expect(UserName(bytes: [0x41, 0x4E, 0x41, 0x42, 0x43]) == nil)
        #expect(UserName(bytes: [0x41, 0x4E, 0x41, 0x30]) == nil)
        #expect(UserName(bytes: [0x41, 0x4E, 0x41, 0x61]) == nil)
    }
}
