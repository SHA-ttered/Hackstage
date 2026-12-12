import Foundation

/// The bundled Show Pack. Cue times match the HTML deck's Coldplay clip (0.0 / 8.5 / 16.0s, ...).
enum ShowPackData {
    static let songs: [Song] = [
        Song(id: 1, title: "Yellow Lights", artist: "The Shatter Band"),
        Song(id: 2, title: "Crowd Waves", artist: "The Shatter Band"),
        Song(id: 3, title: "Last Encore", artist: "The Shatter Band"),
    ]

    static let scenes: [ShowScene] = [
        ShowScene(id: "intro_blue", name: "Intro", colorHexes: ["#1E3A8A", "#3B82F6"], style: .wave),
        ShowScene(id: "chorus_gold", name: "Chorus", colorHexes: ["#F59E0B", "#FDE68A"], style: .flood),
        ShowScene(id: "bridge_red", name: "Bridge", colorHexes: ["#B91C1C", "#F87171"], style: .pulse),
        ShowScene(id: "outro_violet", name: "Outro", colorHexes: ["#6D28D9", "#C4B5FD"], style: .wave),
    ]

    static let polls: [Poll] = [
        Poll(id: 1, question: "Encore song?", options: ["Yellow Lights", "Crowd Waves"]),
    ]

    static let cues: [ShowCue] = [
        ShowCue(id: 1, at: 0.0, songID: 1, sceneID: "intro_blue", hapticDrop: false, pollID: nil),
        ShowCue(id: 2, at: 8.5, songID: 1, sceneID: "chorus_gold", hapticDrop: true, pollID: nil),
        ShowCue(id: 3, at: 16.0, songID: 1, sceneID: "bridge_red", hapticDrop: false, pollID: nil),
        ShowCue(id: 4, at: 24.0, songID: 2, sceneID: "intro_blue", hapticDrop: false, pollID: nil),
        ShowCue(id: 5, at: 32.0, songID: 2, sceneID: "chorus_gold", hapticDrop: true, pollID: nil),
        ShowCue(id: 6, at: 40.0, songID: 3, sceneID: "outro_violet", hapticDrop: false, pollID: 1),
    ]

    static func song(_ id: Int) -> Song? { songs.first { $0.id == id } }
    static func scene(_ id: String) -> ShowScene? { scenes.first { $0.id == id } }
    static func poll(_ id: Int) -> Poll? { polls.first { $0.id == id } }
}
