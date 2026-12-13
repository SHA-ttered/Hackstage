import SwiftUI
import Testing
@testable import ShatterDemoWatch

@MainActor
private func expectRenders<V: View>(_ view: V, sourceLocation: SourceLocation = #_sourceLocation) {
    let renderer = ImageRenderer(content: view.frame(width: 184, height: 224))
    renderer.scale = 1
    let image = renderer.cgImage
    #expect(image != nil, "ImageRenderer produced no image", sourceLocation: sourceLocation)
    #expect((image?.width ?? 0) > 0, sourceLocation: sourceLocation)
    #expect((image?.height ?? 0) > 0, sourceLocation: sourceLocation)
}

@MainActor
private func makeManager() -> WatchConnectivityManager {
    WatchConnectivityManager(transport: MockWatchTransport(), haptics: MockHaptics())
}

private let chorusCue = ShowCue(id: 2, at: 8.5, songID: 1, sceneID: "chorus_gold", hapticDrop: true, pollID: nil)

@MainActor
@Suite("Watch views")
struct WatchViewTests {
    @Test("the concert opens on the main page, visuals tab")
    func initialPages() {
        #expect(ConcertTabView.initialPage == .main)
        #expect(ConcertTabView.initialVerticalPage == .visuals)
    }

    @Test("AOD switches to Now Playing and wake switches back to Concert visuals unless SOS is active")
    func aodTabSwitching() {
        let aod = ConcertTabView.targetPages(isLuminanceReduced: true, sosState: .idle)
        #expect(aod?.0 == .main)
        #expect(aod?.1 == .nowPlaying)

        let wake = ConcertTabView.targetPages(isLuminanceReduced: false, sosState: .idle)
        #expect(wake?.0 == .main)
        #expect(wake?.1 == .visuals)

        #expect(ConcertTabView.targetPages(isLuminanceReduced: true, sosState: .active(sosID: 7)) == nil)
        #expect(ConcertTabView.targetPages(isLuminanceReduced: false, sosState: .active(sosID: 7)) == nil)
    }

    @Test("polls never present on the SOS tab or during any active SOS flow")
    func pollsBlockedOnSOSTab() throws {
        let poll = try #require(ShowPackData.polls.first)
        #expect(ConcertTabView.shouldPresentPoll(activePoll: poll, page: .main, sosState: .idle) == true)
        #expect(ConcertTabView.shouldPresentPoll(activePoll: poll, page: .sos, sosState: .idle) == false)
        #expect(ConcertTabView.shouldPresentPoll(activePoll: poll, page: .main, sosState: .holding(progress: 0.5)) == false)
        #expect(ConcertTabView.shouldPresentPoll(activePoll: poll, page: .main, sosState: .countdown(secondsLeft: 4)) == false)
        #expect(ConcertTabView.shouldPresentPoll(activePoll: poll, page: .main, sosState: .active(sosID: 1)) == false)
        #expect(ConcertTabView.shouldPresentPoll(activePoll: poll, page: .main, sosState: .idle, isLuminanceReduced: true) == false)
        #expect(ConcertTabView.shouldPresentPoll(activePoll: nil, page: .main, sosState: .idle) == false)
    }

    @Test("ConcertTabView renders with an injected manager")
    func concertTabView() {
        expectRenders(ConcertTabView().environmentObject(makeManager()))
    }

    @Test("AmbientVisualPage renders wrist up and wrist down", arguments: [false, true])
    func ambient(reduced: Bool) {
        let blackoutCue = ShowCue(id: 99, at: 12, songID: 1, sceneID: "pause_blackout", hapticDrop: false, pollID: nil)
        expectRenders(AmbientVisualPage(cue: chorusCue, isLuminanceReduced: reduced))
        expectRenders(AmbientVisualPage(cue: blackoutCue, isLuminanceReduced: reduced))
        expectRenders(AmbientVisualPage(cue: nil, isLuminanceReduced: reduced))
        let p = AmbientPresentation(cue: chorusCue, isLuminanceReduced: reduced)
        #expect(p.ringOnly == reduced)
        #expect(p.opacity == (reduced ? 0.35 : 1))
        #expect(p.sceneName == "Chorus")
    }

    @Test("NowPlayingPage renders unsaved and saved, awake and AOD", arguments: [false, true])
    func nowPlaying(saved: Bool) {
        let ids: Set<Int> = saved ? [1] : []
        expectRenders(NowPlayingPage(cue: chorusCue, savedSongIDs: ids, isLuminanceReduced: false, onSave: {}))
        expectRenders(NowPlayingPage(cue: chorusCue, savedSongIDs: ids, isLuminanceReduced: true, onSave: {}))
        let p = NowPlayingPresentation(cue: chorusCue, savedSongIDs: ids)
        #expect(p.title == "Yellow")
        #expect(p.buttonTitle == (saved ? "Saved" : "Save to Library"))
        #expect(p.canSave == !saved)

        let watchSize = CGSize(width: 198, height: 242)
        let awakeThumb = NowPlayingPage.thumbnailSize(for: watchSize, isLuminanceReduced: false)
        let aodThumb = NowPlayingPage.thumbnailSize(for: watchSize, isLuminanceReduced: true)
        #expect(aodThumb > awakeThumb)
    }

    @Test("NowPlayingPage renders without a cue")
    func nowPlayingEmpty() {
        expectRenders(NowPlayingPage(cue: nil, savedSongIDs: [], onSave: {}))
        #expect(NowPlayingPresentation(cue: nil, savedSongIDs: []).title == "No song yet")
    }

    static let states: [SOSState] = [.idle, .holding(progress: 0.5), .countdown(secondsLeft: 3), .active(sosID: 9)]

    @Test("SOSHoldView renders for each state", arguments: states)
    func sosHold(state: SOSState) {
        expectRenders(SOSHoldView(state: state, medicIsNearby: false, showCancelledBanner: false, onEvent: { _ in }))
        let p = SOSPresentation(state: state)
        #expect(!p.title.isEmpty)
        #expect(p.showsCancel == { if case .countdown = state { true } else { false } }())
        #expect(p.showsImOK == { if case .active = state { true } else { false } }())
    }

    @Test("SOSHoldView renders the medic prompt and the cancelled banner")
    func sosHoldExtras() {
        expectRenders(SOSHoldView(state: .active(sosID: 9), medicIsNearby: true, showCancelledBanner: false, onEvent: { _ in }))
        expectRenders(SOSHoldView(state: .idle, medicIsNearby: false, showCancelledBanner: true, onEvent: { _ in }))
    }

    @Test("the zone caption reads \"At the <zone>\" and is hidden when the zone is unknown")
    func zoneCaption() {
        #expect(SOSPresentation.zoneCaption(zoneName: "Bar") == "At the Bar")
        #expect(SOSPresentation.zoneCaption(zoneName: nil) == nil)
        #expect(SOSPresentation.zoneCaption(zoneName: "") == nil)
        #expect(SOSPresentation.zoneCaption(zoneName: "  ") == nil)
    }

    @Test("SOSHoldView renders the zone caption in the active state")
    func sosHoldZone() {
        expectRenders(SOSHoldView(state: .active(sosID: 9), zoneName: "Bar", medicIsNearby: false, showCancelledBanner: false, onEvent: { _ in }))
        expectRenders(SOSHoldView(state: .active(sosID: 9), zoneName: nil, medicIsNearby: false, showCancelledBanner: false, onEvent: { _ in }))
    }

    @Test("SOSHoldView circle targets cover from the press on (one animated growth), and resets when active")
    func sosCircleExpansion() {
        let watchSize = CGSize(width: 198, height: 242)
        let diameter = SOSHoldView.circleDiameter(for: watchSize)
        #expect(diameter >= 86 && diameter <= 112)

        let cover = SOSHoldView.coverScale(diameter: diameter, size: watchSize)
        #expect(cover > 2)
        #expect(SOSHoldView.circleScale(for: .idle, cover: cover) == 1)
        // Progress must not change the target, or every 20 Hz tick would restart the animation (stutter).
        #expect(SOSHoldView.circleScale(for: .holding(progress: 0), cover: cover) == cover)
        #expect(SOSHoldView.circleScale(for: .holding(progress: 0.5), cover: cover) == cover)
        #expect(SOSHoldView.circleScale(for: .countdown(secondsLeft: 3), cover: cover) == cover)
        #expect(SOSHoldView.circleScale(for: .active(sosID: 1), cover: cover) == 1)
    }

    @Test("PollSheetView renders the poll")
    func poll() throws {
        let poll = try #require(ShowPackData.polls.first)
        expectRenders(PollSheetView(poll: poll, onVote: { _ in }))
        #expect(poll.question == "Encore song?")
        #expect(poll.options.count == 2)
    }
}
