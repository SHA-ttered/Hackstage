import SwiftUI

/// Outer horizontal pages: SOS (left) and the main concert stack (default).
enum ConcertPage: Hashable, CaseIterable {
    case sos, main
}

/// Inner vertical pages of the main stack.
enum ConcertVerticalPage: Hashable, CaseIterable {
    case visuals, nowPlaying
}

/// Fitness/Workout-style 2D paging: swipe left for SOS; Digital Crown / swipe up-down between visuals and Now Playing.
struct ConcertTabView: View {
    static let initialPage: ConcertPage = .main
    static let initialVerticalPage: ConcertVerticalPage = .visuals

    @EnvironmentObject private var manager: WatchConnectivityManager
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @State private var page = Self.initialPage
    @State private var verticalPage = Self.initialVerticalPage

    var body: some View {
        TabView(selection: $page) {
            SOSHoldView(
                state: manager.sosState,
                medicIsNearby: manager.medicIsNearby,
                showCancelledBanner: manager.showCancelledBanner,
                onEvent: manager.handle
            )
            .tag(ConcertPage.sos)

            TabView(selection: $verticalPage) {
                AmbientVisualPage(cue: manager.currentCue, isLuminanceReduced: isLuminanceReduced)
                    .tag(ConcertVerticalPage.visuals)
                NowPlayingPage(cue: manager.currentCue, savedSongIDs: manager.savedSongIDs, onSave: manager.saveCurrentSong)
                    .tag(ConcertVerticalPage.nowPlaying)
            }
            .tabViewStyle(.verticalPage)
            .tag(ConcertPage.main)
        }
        .tabViewStyle(.page)
        .sheet(isPresented: Binding(get: { manager.activePoll != nil }, set: { if !$0 { manager.dismissPoll() } })) {
            if let poll = manager.activePoll {
                PollSheetView(poll: poll, onVote: manager.vote)
            }
        }
        .onChange(of: manager.sosState) { _, state in
            // An SOS from the phone (or an active one) brings the SOS page to the front.
            if case .active = state { page = .sos }
        }
    }
}
