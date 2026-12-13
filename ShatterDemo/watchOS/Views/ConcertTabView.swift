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

    /// In AOD (wrist down) rest on the Now Playing tab; on wake (wrist up) jump straight to the concert visuals tab.
    /// Returns `nil` during an active SOS so the SOS screen stays frontmost.
    static func targetPages(isLuminanceReduced: Bool, sosState: SOSState) -> (ConcertPage, ConcertVerticalPage)? {
        if case .active = sosState { return nil }
        return (.main, isLuminanceReduced ? .nowPlaying : .visuals)
    }

    /// Polls must NEVER pop up while on the SOS tab, during any SOS flow, or while in AOD (wrist down).
    static func shouldPresentPoll(
        activePoll: Poll?,
        page: ConcertPage,
        sosState: SOSState,
        isLuminanceReduced: Bool = false
    ) -> Bool {
        activePoll != nil && page != .sos && sosState == .idle && !isLuminanceReduced
    }

    private var isCountdown: Bool {
        if case .countdown = manager.sosState { return true }
        return false
    }

    @EnvironmentObject private var manager: WatchConnectivityManager
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @State private var page = Self.initialPage
    @State private var verticalPage = Self.initialVerticalPage
    @State private var presentedPoll: Poll?
    #if DEBUG
    @State private var showMockControls = false
    #endif

    var body: some View {
        NavigationStack {
            TabView(selection: $page) {
                SOSHoldView(
                    state: manager.sosState,
                    zoneName: manager.sosZoneName,
                    medicIsNearby: manager.medicIsNearby,
                    showCancelledBanner: manager.showCancelledBanner,
                    onEvent: manager.handle
                )
                .tag(ConcertPage.sos)

                TabView(selection: $verticalPage) {
                    AmbientVisualPage(cue: manager.currentCue, isLuminanceReduced: isLuminanceReduced)
                        .tag(ConcertVerticalPage.visuals)
                    NowPlayingPage(
                        cue: manager.currentCue,
                        savedSongIDs: manager.savedSongIDs,
                        isLuminanceReduced: isLuminanceReduced,
                        onSave: manager.saveCurrentSong
                    )
                        #if DEBUG
                        .onLongPressGesture { showMockControls = true }
                        .sheet(isPresented: $showMockControls) {
                            MockConcertDebugSheet(manager: manager)
                        }
                        #endif
                        .tag(ConcertVerticalPage.nowPlaying)
                }
                .tabViewStyle(.verticalPage)
                .tag(ConcertPage.main)
            }
            .tabViewStyle(.page)
            .toolbar(isCountdown ? .hidden : .visible, for: .navigationBar)
            .sheet(item: $presentedPoll, onDismiss: {
                manager.dismissPoll()
            }) { poll in
                PollSheetView(poll: poll, onVote: manager.vote)
            }
        }
        .onChange(of: manager.activePoll) { _, _ in syncPresentedPoll() }
        .onChange(of: page) { _, _ in syncPresentedPoll() }
        .onChange(of: manager.sosState) { _, state in
            // An SOS from the phone (or an active one) brings the SOS page to the front.
            if case .active = state { page = .sos }
            syncPresentedPoll()
        }
        .onChange(of: isLuminanceReduced) { _, reduced in
            if let target = Self.targetPages(isLuminanceReduced: reduced, sosState: manager.sosState) {
                page = target.0
                verticalPage = target.1
            }
            syncPresentedPoll()
        }
    }

    private func syncPresentedPoll() {
        if Self.shouldPresentPoll(
            activePoll: manager.activePoll,
            page: page,
            sosState: manager.sosState,
            isLuminanceReduced: isLuminanceReduced
        ) {
            presentedPoll = manager.activePoll
        } else {
            presentedPoll = nil
        }
    }
}

#if DEBUG
/// Hidden debug sheet (long-press Now Playing) to step through mock concert cues on Watch without altering visible UI.
private struct MockConcertDebugSheet: View {
    @ObservedObject var manager: WatchConnectivityManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Button(manager.isMockConcertRunning ? "Pause Mock Show" : "Resume Mock Show") {
                manager.toggleMockConcert()
                dismiss()
            }
            Button("Next Cue") {
                manager.nextMockCue()
                dismiss()
            }
            Button("Trigger Drop") {
                manager.triggerMockDrop()
                dismiss()
            }
            Button("Trigger Poll") {
                dismiss()
                manager.triggerMockPoll()
            }
        }
        .navigationTitle("Mock Concert")
    }
}
#endif
