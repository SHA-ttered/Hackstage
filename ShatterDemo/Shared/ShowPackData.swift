import Foundation

/// The bundled Show Pack. Cue times match the HTML deck's Coldplay clip (0.0 / 8.5 / 16.0s, ...).
enum ShowPackData {
    static let songs: [Song] = [
        Song(
            id: 1,
            title: "Yellow",
            artist: "Coldplay",
            artworkImageName: "YellowCover",
            artworkColors: ["#FDE047", "#F59E0B", "#78350F"],
            artworkSymbol: "globe.americas.fill"
        ),
    ]

    static let scenes: [ShowScene] = [
        ShowScene(id: "intro_blue", name: "Intro", colorHexes: ["#2563EB", "#60A5FA", "#E0F2FE"], style: .wave),
        ShowScene(id: "chorus_gold", name: "Chorus", colorHexes: ["#F59E0B", "#FDE047", "#FEFCE8"], style: .flood),
        ShowScene(id: "bridge_red", name: "Bridge", colorHexes: ["#EF4444", "#FF6B6B", "#FFE4E6"], style: .pulse),
        ShowScene(id: "outro_violet", name: "Outro", colorHexes: ["#7C3AED", "#C084FC", "#F3E8FF"], style: .wave),
        ShowScene(id: "drop_emerald", name: "Drop", colorHexes: ["#10B981", "#34D399", "#D1FAE5"], style: .pulse),
        ShowScene(id: "finale_sunset", name: "Finale", colorHexes: ["#FF2E93", "#FF8A00", "#FFF066"], style: .flood),
        ShowScene(id: "pause_blackout", name: "Pause", colorHexes: ["#000000"], style: .blackout),
    ]

    static let polls: [Poll] = [
        Poll(id: 1, question: "Encore song?", options: ["Yellow", "Fix You"]),
    ]

    static let cues: [ShowCue] = [
        ShowCue(id: 1, at: 0.0, songID: 1, sceneID: "intro_blue", hapticDrop: false, pollID: nil),
        ShowCue(id: 2, at: 8.5, songID: 1, sceneID: "chorus_gold", hapticDrop: true, pollID: nil),
        ShowCue(id: 3, at: 16.0, songID: 1, sceneID: "bridge_red", hapticDrop: false, pollID: nil),
        ShowCue(id: 4, at: 24.0, songID: 1, sceneID: "intro_blue", hapticDrop: false, pollID: nil),
        ShowCue(id: 5, at: 32.0, songID: 1, sceneID: "chorus_gold", hapticDrop: true, pollID: nil),
        ShowCue(id: 6, at: 40.0, songID: 1, sceneID: "outro_violet", hapticDrop: false, pollID: 1),
    ]

    /// Expanded looping setlist for standalone Watch UI & AOD testing across all scene styles, drops, and polls.
    static let mockConcertCues: [ShowCue] = [
        ShowCue(id: 101, at: 0.0, songID: 1, sceneID: "intro_blue", hapticDrop: false, pollID: nil),
        ShowCue(id: 102, at: 6.0, songID: 1, sceneID: "chorus_gold", hapticDrop: true, pollID: nil),
        ShowCue(id: 103, at: 12.0, songID: 1, sceneID: "pause_blackout", hapticDrop: false, pollID: nil),
        ShowCue(id: 104, at: 16.0, songID: 1, sceneID: "bridge_red", hapticDrop: false, pollID: nil),
        ShowCue(id: 105, at: 22.0, songID: 1, sceneID: "drop_emerald", hapticDrop: true, pollID: nil),
        ShowCue(id: 106, at: 28.0, songID: 1, sceneID: "finale_sunset", hapticDrop: false, pollID: nil),
        ShowCue(id: 107, at: 34.0, songID: 1, sceneID: "outro_violet", hapticDrop: false, pollID: 1),
        ShowCue(id: 108, at: 40.0, songID: 1, sceneID: "pause_blackout", hapticDrop: false, pollID: nil),
        ShowCue(id: 109, at: 44.0, songID: 1, sceneID: "finale_sunset", hapticDrop: true, pollID: nil),
    ]

    static func song(_ id: Int) -> Song? { songs.first { $0.id == id } }
    static func scene(_ id: String) -> ShowScene? { scenes.first { $0.id == id } }
    static func poll(_ id: Int) -> Poll? { polls.first { $0.id == id } }
}
