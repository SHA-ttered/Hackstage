import Foundation
import Testing
@testable import ShatterDemo

// Device only: the Simulator has no UWB (`isSupported` is false there, so `localToken()` is nil).
#if !targetEnvironment(simulator)
@MainActor
@Suite("UWBFinderService token (device)")
struct UWBFinderServiceTests {
    @Test("localToken returns the same bytes for the whole session")
    func tokenIsStableWithinSession() throws {
        let uwb = UWBFinderService()
        try #require(uwb.isSupported)
        let first = try #require(uwb.localToken())
        let second = try #require(uwb.localToken())
        #expect(first == second)
    }

    @Test("a new session after stop has a new token")
    func tokenChangesAfterStop() throws {
        let uwb = UWBFinderService()
        try #require(uwb.isSupported)
        let before = try #require(uwb.localToken())
        uwb.stop()
        let after = try #require(uwb.localToken())
        #expect(before != after)
    }
}
#endif
