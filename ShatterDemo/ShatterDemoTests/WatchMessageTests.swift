import Foundation
import Testing
@testable import ShatterDemo

@Suite("WatchMessageCodec")
struct WatchMessageTests {
    private static let cue = ShowCue(id: 2, at: 8.5, songID: 1, sceneID: "chorus_gold", hapticDrop: true, pollID: 1)

    private static let messages: [WatchMessage] = [
        .sosTriggered(sosID: 0xC0FFEE),
        .sosTriggered(sosID: .max),
        .sosCancelled(sosID: 42),
        .sosStateSync(activeID: 7),
        .sosStateSync(activeID: nil),
        .sosStateSync(activeID: 7, zoneName: "Bar"),
        .sosStateSync(activeID: 7, zoneName: "Café 🎵"),
        .medicNearby(sosID: 9),
        .niTokenFromMedic(Data([1, 2, 3, 4])),
        .niTokenFromWatch(Data()),
        .showCue(cue),
        .saveSong(songID: 3),
        .pollVote(pollID: 1, option: 1),
        .demoReset,
    ]

    @Test("every message case round-trips through the codec", arguments: messages)
    func roundTrip(message: WatchMessage) throws {
        let data = try WatchMessageCodec.encode(message)
        #expect(!data.isEmpty)
        let decoded = try WatchMessageCodec.decode(data)
        #expect(decoded == message)
    }

    @Test("distinct messages encode to distinct data")
    func distinctEncodings() throws {
        let a = try WatchMessageCodec.encode(.sosTriggered(sosID: 1))
        let b = try WatchMessageCodec.encode(.sosCancelled(sosID: 1))
        #expect(a != b)
    }

    @Test("garbage data throws", arguments: [
        Data(), Data([0x00]), Data("not json".utf8), Data("{}".utf8), Data([0xFF, 0xFE, 0xFD]),
    ])
    func garbageThrows(data: Data) {
        #expect(throws: (any Error).self) {
            try WatchMessageCodec.decode(data)
        }
    }

    @Test("a sosStateSync from an older phone, without a zone name, still decodes with a nil zone")
    func missingZoneDecodes() throws {
        let old = Data(#"{"sosStateSync":{"activeID":7}}"#.utf8)
        #expect(try WatchMessageCodec.decode(old) == .sosStateSync(activeID: 7, zoneName: nil))
    }

    @Test("the zone name travels in the encoded message")
    func zoneNameEncoded() throws {
        let data = try WatchMessageCodec.encode(.sosStateSync(activeID: 7, zoneName: "Bar"))
        #expect(String(decoding: data, as: UTF8.self).contains("Bar"))
        #expect(try WatchMessageCodec.encode(.sosStateSync(activeID: 7, zoneName: "Bar"))
            != WatchMessageCodec.encode(.sosStateSync(activeID: 7)))
    }
}
