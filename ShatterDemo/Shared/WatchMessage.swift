import Foundation

/// Messages between the Attendee iPhone and its paired watch (JSON over `WCSession`).
enum WatchMessage: Codable, Equatable, Sendable {
    case sosTriggered(sosID: UInt32)        // watch → phone (wakes the locked phone)
    case sosCancelled(sosID: UInt32)        // watch → phone
    /// phone → watch mirror (nil = idle). `zoneName` is the attendee's own zone while an SOS is active;
    /// a message without it (an older phone) decodes to nil.
    case sosStateSync(activeID: UInt32?, zoneName: String? = nil)
    case medicNearby(sosID: UInt32)         // phone → watch prompt
    case niTokenFromMedic(Data)             // Spike F only
    case niTokenFromWatch(Data)             // Spike F only
    case showCue(ShowCue)                   // phone → watch
    case saveSong(songID: Int)              // watch → phone
    case pollVote(pollID: Int, option: Int) // watch → phone
    case demoReset                          // both directions
}

enum WatchMessageCodec {
    static func encode(_ message: WatchMessage) throws -> Data {
        try JSONEncoder().encode(message)
    }

    static func decode(_ data: Data) throws -> WatchMessage {
        try JSONDecoder().decode(WatchMessage.self, from: data)
    }
}
