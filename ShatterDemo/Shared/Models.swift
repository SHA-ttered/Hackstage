import Foundation

/// The three roles one installed app can play during the demo.
enum AppRole: String, CaseIterable, Codable, Identifiable, Sendable {
    case attendee, steward, medic

    var id: String { rawValue }
    /// What the person sees. The case stays `steward` (the radio relay and its anchor role keep that name);
    /// the screen is called "Station".
    var title: String {
        switch self {
        case .attendee: "Attendee"
        case .steward: "Station"
        case .medic: "Medic"
        }
    }
}

/// SOS flow state shared by the watch and the iPhone (see `SOSFlow`).
enum SOSState: Equatable, Sendable {
    case idle
    case holding(progress: Double)      // 0...1 over the 3s hold
    case countdown(secondsLeft: Int)    // 5s stop window
    case active(sosID: UInt32)
}

/// Platform-neutral haptic intents; each platform maps them to its own feedback API.
enum HapticKind: String, Codable, Equatable, Sendable {
    case click, start, notification, success, drop
}

struct Song: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let title: String
    let artist: String
    let artworkImageName: String?
    let artworkColors: [String]
    let artworkSymbol: String

    init(
        id: Int,
        title: String,
        artist: String,
        artworkImageName: String? = nil,
        artworkColors: [String] = ["#3B82F6", "#1E3A8A"],
        artworkSymbol: String = "music.note"
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.artworkImageName = artworkImageName
        self.artworkColors = artworkColors
        self.artworkSymbol = artworkSymbol
    }
}

struct ShowScene: Codable, Equatable, Identifiable, Sendable {
    enum Style: String, Codable, Sendable { case flood, pulse, wave, blackout }

    let id: String
    let name: String
    let colorHexes: [String]
    let style: Style
}

struct ShowCue: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let at: TimeInterval        // seconds from show start (matches the HTML deck's video time)
    let songID: Int
    let sceneID: String
    let hapticDrop: Bool
    let pollID: Int?
}

struct Poll: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let question: String
    let options: [String]
}

/// A simulated venue zone; `x`/`y` are normalized (0...1) floorplan coordinates.
struct Zone: Equatable, Identifiable, Sendable {
    let id: UInt8
    let name: String
    let x: Double
    let y: Double
}

enum VenueMap {
    static let zones: [Zone] = [
        Zone(id: 1, name: "Pit A", x: 0.30, y: 0.25),
        Zone(id: 2, name: "Pit B", x: 0.70, y: 0.25),
        Zone(id: 3, name: "Floor", x: 0.50, y: 0.55),
        Zone(id: 4, name: "Bar", x: 0.20, y: 0.85),
        Zone(id: 5, name: "Exit", x: 0.80, y: 0.85),
    ]

    static func zone(_ id: UInt8) -> Zone? {
        zones.first { $0.id == id }
    }
}

/// A Steward that heard the attendee's beacon directly (hop 1).
struct Finder: Equatable, Sendable {
    let name: String
    let zone: UInt8
    let rssi: Int8
}

enum ReportPath: Equatable, Sendable {
    case direct
    case relay(stewardName: String)
}

/// One packet as received by the Medic scanner.
struct PacketReport: Equatable, Sendable {
    let packet: SOSPacket
    let via: ReportPath
    let rssi: Int8
    let receivedAt: Date
}

/// Medic-side read model for one SOS, built only through `RelayRules.merge`.
struct Incident: Equatable, Identifiable, Sendable {
    let sosID: UInt32
    let originZone: UInt8
    let isCancelled: Bool
    let lowestHop: UInt8
    let strongestDirectRSSI: Int8?
    let finders: [Finder]
    let firstSeen: Date
    let lastUpdated: Date

    var id: UInt32 { sosID }
}

/// Platform-neutral 3D vector (keeps `Shared/` Foundation-only; mirrors `simd_float3`).
struct Vector3: Equatable, Sendable {
    let x: Float
    let y: Float
    let z: Float
}

/// One UWB ranging update.
struct UWBReading: Equatable, Sendable {
    let distance: Float?
    let direction: Vector3?
    /// Radians, 0 = straight ahead, positive = right. Fallback when `direction` is nil.
    let horizontalAngle: Float?

    init(distance: Float?, direction: Vector3?, horizontalAngle: Float? = nil) {
        self.distance = distance
        self.direction = direction
        self.horizontalAngle = horizontalAngle
    }

    var hasHeading: Bool { direction != nil || horizontalAngle != nil }
}
