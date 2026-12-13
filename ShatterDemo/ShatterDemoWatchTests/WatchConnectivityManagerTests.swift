import Foundation
import Testing
@testable import ShatterDemoWatch

@MainActor
private struct WatchFixture {
    let transport = MockWatchTransport()
    let haptics = MockHaptics()
    let manager: WatchConnectivityManager
    static let sosID: UInt32 = 0xBEEF

    init() {
        manager = WatchConnectivityManager(
            transport: transport, haptics: haptics, idGenerator: { WatchFixture.sosID })
    }

    func holdUntilCountdown() {
        manager.handle(.pressBegan)
        manager.handle(.holdProgress(1))
    }

    func runCountdown() {
        for _ in 0..<SOSFlow.stopWindowSeconds { manager.handle(.countdownTick) }
    }
}

private let dropCue = ShowCue(id: 2, at: 8.5, songID: 1, sceneID: "chorus_gold", hapticDrop: true, pollID: nil)
private let plainCue = ShowCue(id: 1, at: 0, songID: 1, sceneID: "intro_blue", hapticDrop: false, pollID: nil)
private let pollCue = ShowCue(id: 6, at: 40, songID: 3, sceneID: "outro_violet", hapticDrop: false, pollID: 1)

@MainActor
@Suite("WatchConnectivityManager")
struct WatchConnectivityManagerTests {
    // MARK: SOS flow

    @Test("a full hold and countdown triggers the SOS with the injected ID and haptics")
    func fullFlow() {
        let f = WatchFixture()
        f.holdUntilCountdown()
        #expect(f.manager.sosState == .countdown(secondsLeft: 5))
        #expect(f.transport.sent.isEmpty)

        f.runCountdown()

        #expect(f.manager.sosState == .active(sosID: WatchFixture.sosID))
        #expect(f.transport.sent == [.sosTriggered(sosID: WatchFixture.sosID)])
        #expect(f.haptics.played == [.click, .start, .notification])
    }

    @Test("cancelling in the stop window sends nothing")
    func cancelInWindow() {
        let f = WatchFixture()
        f.holdUntilCountdown()
        f.manager.handle(.countdownTick)
        f.manager.handle(.cancelTapped)

        #expect(f.manager.sosState == .idle)
        #expect(f.transport.sent.isEmpty)
        #expect(f.manager.showCancelledBanner == false)
    }

    @Test("releasing the hold early sends nothing")
    func releaseEarly() {
        let f = WatchFixture()
        f.manager.handle(.pressBegan)
        f.manager.handle(.holdProgress(0.4))
        f.manager.handle(.pressReleased)
        #expect(f.manager.sosState == .idle)
        #expect(f.transport.sent.isEmpty)
    }

    @Test("I'm OK sends sosCancelled and shows the banner")
    func imOK() {
        let f = WatchFixture()
        f.holdUntilCountdown()
        f.runCountdown()

        f.manager.handle(.imOKTapped)

        #expect(f.manager.sosState == .idle)
        #expect(f.transport.sent == [
            .sosTriggered(sosID: WatchFixture.sosID), .sosCancelled(sosID: WatchFixture.sosID),
        ])
        #expect(f.manager.showCancelledBanner)
    }

    @Test("clearCancelledBanner hides the banner")
    func clearBanner() {
        let f = WatchFixture()
        f.holdUntilCountdown()
        f.runCountdown()
        f.manager.handle(.imOKTapped)
        f.manager.clearCancelledBanner()
        #expect(f.manager.showCancelledBanner == false)
    }

    // MARK: receive

    @Test("showCue sets currentCue without a haptic for a plain cue")
    func showPlainCue() {
        let f = WatchFixture()
        f.manager.receive(.showCue(plainCue))
        #expect(f.manager.currentCue == plainCue)
        #expect(f.haptics.played.isEmpty)
        #expect(f.manager.activePoll == nil)
    }

    @Test("showCue plays the drop haptic only for hapticDrop cues")
    func showDropCue() {
        let f = WatchFixture()
        f.manager.receive(.showCue(dropCue))
        #expect(f.manager.currentCue == dropCue)
        #expect(f.haptics.played == [.drop])
    }

    @Test("a cue with a pollID opens the active poll and a later cue without pollID ends it")
    func showPollCue() {
        let f = WatchFixture()
        f.manager.receive(.showCue(pollCue))
        #expect(f.manager.activePoll == ShowPackData.polls.first)
        #expect(f.manager.activePoll?.id == 1)

        f.manager.receive(.showCue(plainCue))
        #expect(f.manager.activePoll == nil)
    }

    @Test("sosStateSync with an ID mirrors an active SOS without echoing")
    func syncActivate() {
        let f = WatchFixture()
        f.manager.receive(.sosStateSync(activeID: 7))
        #expect(f.manager.sosState == .active(sosID: 7))
        #expect(f.transport.sent.isEmpty)
    }

    @Test("sosStateSync with nil mirrors a cancel")
    func syncCancel() {
        let f = WatchFixture()
        f.manager.receive(.sosStateSync(activeID: 7))
        f.manager.receive(.sosStateSync(activeID: nil))
        #expect(f.manager.sosState == .idle)
        #expect(f.transport.sent.isEmpty)
    }

    @Test("sosStateSync carries the zone name, updates it in place and clears it on cancel")
    func syncZoneName() {
        let f = WatchFixture()
        #expect(f.manager.sosZoneName == nil)
        f.manager.receive(.sosStateSync(activeID: 7, zoneName: "Bar"))
        #expect(f.manager.sosState == .active(sosID: 7))
        #expect(f.manager.sosZoneName == "Bar")
        f.manager.receive(.sosStateSync(activeID: 7, zoneName: "Stage"))
        #expect(f.manager.sosState == .active(sosID: 7))
        #expect(f.manager.sosZoneName == "Stage")
        f.manager.receive(.sosStateSync(activeID: nil))
        #expect(f.manager.sosZoneName == nil)
    }

    @Test("a sync without a zone name hides the zone")
    func syncWithoutZone() {
        let f = WatchFixture()
        f.manager.receive(.sosStateSync(activeID: 7, zoneName: "Bar"))
        f.manager.receive(.sosStateSync(activeID: 7))
        #expect(f.manager.sosZoneName == nil)
    }

    @Test("demoReset clears the zone name")
    func resetClearsZone() {
        let f = WatchFixture()
        f.manager.receive(.sosStateSync(activeID: 7, zoneName: "Bar"))
        f.manager.receive(.demoReset)
        #expect(f.manager.sosZoneName == nil)
    }

    @Test("medicNearby sets the flag and plays a notification haptic")
    func medicNearby() {
        let f = WatchFixture()
        f.manager.receive(.medicNearby(sosID: 7))
        #expect(f.manager.medicIsNearby)
        #expect(f.haptics.played == [.notification])
    }

    @Test("demoReset resets all watch state")
    func demoReset() {
        let f = WatchFixture()
        f.manager.receive(.sosStateSync(activeID: 7))
        f.manager.receive(.medicNearby(sosID: 7))
        f.manager.receive(.showCue(pollCue))

        f.manager.receive(.demoReset)

        #expect(f.manager.sosState == .idle)
        #expect(f.manager.medicIsNearby == false)
        #expect(f.manager.currentCue == nil)
        #expect(f.manager.activePoll == nil)
        #expect(f.manager.showCancelledBanner == false)
    }

    // MARK: transport wiring

    @Test("messages delivered by the transport reach the manager")
    func transportDelivery() {
        let f = WatchFixture()
        f.transport.deliver(.showCue(dropCue))
        #expect(f.manager.currentCue == dropCue)

        f.transport.deliver(.sosStateSync(activeID: 11))
        #expect(f.manager.sosState == .active(sosID: 11))

        f.transport.deliver(.medicNearby(sosID: 11))
        #expect(f.manager.medicIsNearby)
    }

    // MARK: save song

    @Test("saveCurrentSong sends saveSong, records it and plays success")
    func saveSong() {
        let f = WatchFixture()
        f.manager.receive(.showCue(plainCue))

        f.manager.saveCurrentSong()

        #expect(f.transport.sent == [.saveSong(songID: 1)])
        #expect(f.manager.savedSongIDs == [1])
        #expect(f.haptics.played.last == .success)
    }

    @Test("saveCurrentSong without a cue does nothing")
    func saveSongNoCue() {
        let f = WatchFixture()
        f.manager.saveCurrentSong()
        #expect(f.transport.sent.isEmpty)
        #expect(f.manager.savedSongIDs.isEmpty)
        #expect(f.haptics.played.isEmpty)
    }

    // MARK: vote

    @Test("vote sends pollVote, closes the poll and plays success")
    func vote() {
        let f = WatchFixture()
        f.manager.receive(.showCue(pollCue))

        f.manager.vote(option: 1)

        #expect(f.transport.sent == [.pollVote(pollID: 1, option: 1)])
        #expect(f.manager.activePoll == nil)
        #expect(f.haptics.played.last == .success)
    }

    @Test("vote without an active poll does nothing")
    func voteNoPoll() {
        let f = WatchFixture()
        f.manager.vote(option: 0)
        #expect(f.transport.sent.isEmpty)
        #expect(f.haptics.played.isEmpty)
    }

    // MARK: mock concert fallback

    @Test("mock concert starts locally and yields immediately to a live iPhone cue")
    func mockConcertYieldsToLiveCue() {
        let transport = MockWatchTransport()
        let haptics = MockHaptics()
        let engine = ShowTimelineEngine(cues: ShowPackData.mockConcertCues, loops: true, autoTick: false)
        let manager = WatchConnectivityManager(transport: transport, haptics: haptics, mockEngine: engine)

        manager.startMockConcertIfNeeded()
        #expect(manager.isMockConcertRunning)
        #expect(manager.currentCue == ShowPackData.mockConcertCues.first)

        // Live cue from iPhone stops the mock engine and takes over.
        manager.receive(.showCue(dropCue))
        #expect(manager.isMockConcertRunning == false)
        #expect(engine.isPlaying == false)
        #expect(manager.currentCue == dropCue)

        // Calling startMockConcertIfNeeded again after a live cue does not restart mock playback.
        manager.startMockConcertIfNeeded()
        #expect(manager.isMockConcertRunning == false)
    }
}
