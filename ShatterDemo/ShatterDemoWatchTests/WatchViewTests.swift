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

    @Test("ConcertTabView renders with an injected manager")
    func concertTabView() {
        expectRenders(ConcertTabView().environmentObject(makeManager()))
    }

    @Test("AmbientVisualPage renders wrist up and wrist down", arguments: [false, true])
    func ambient(reduced: Bool) {
        expectRenders(AmbientVisualPage(cue: chorusCue, isLuminanceReduced: reduced))
        expectRenders(AmbientVisualPage(cue: nil, isLuminanceReduced: reduced))
        let p = AmbientPresentation(cue: chorusCue, isLuminanceReduced: reduced)
        #expect(p.ringOnly == reduced)
        #expect(p.opacity == (reduced ? 0.35 : 1))
        #expect(p.sceneName == "Chorus")
    }

    @Test("NowPlayingPage renders unsaved and saved", arguments: [false, true])
    func nowPlaying(saved: Bool) {
        let ids: Set<Int> = saved ? [1] : []
        expectRenders(NowPlayingPage(cue: chorusCue, savedSongIDs: ids, onSave: {}))
        let p = NowPlayingPresentation(cue: chorusCue, savedSongIDs: ids)
        #expect(p.title == "Yellow Lights")
        #expect(p.buttonTitle == (saved ? "Saved" : "Save to Library"))
        #expect(p.canSave == !saved)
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

    @Test("PollSheetView renders the poll")
    func poll() throws {
        let poll = try #require(ShowPackData.polls.first)
        expectRenders(PollSheetView(poll: poll, onVote: { _ in }))
        #expect(poll.question == "Encore song?")
        #expect(poll.options.count == 2)
    }
}
