import Foundation
import Testing
@testable import ShatterDemo

@MainActor
@Suite("PresentationBridgeService")
struct PresentationBridgeServiceTests {
    // MARK: validatedURL

    @Test("accepts ws and wss URLs with a host", arguments: [
        "ws://172.20.10.2:8765", "wss://example.com/show", "ws://localhost:8765",
    ])
    func acceptsWebSocketURLs(string: String) {
        let url = PresentationBridgeService.validatedURL(string)
        #expect(url?.absoluteString == string)
    }

    @Test("rejects non-websocket, empty and host-less URLs", arguments: [
        "http://172.20.10.2:8765", "https://example.com", "", "ws://", "ws:///path", "not a url", "172.20.10.2:8765",
    ])
    func rejectsInvalid(string: String) {
        #expect(PresentationBridgeService.validatedURL(string) == nil)
    }

    // MARK: parse

    private func parse(_ at: Double, _ scene: String) -> ShowCue? {
        PresentationBridgeService.parse(#"{"at": \#(at), "sceneId": "\#(scene)", "haptic": true}"#)
    }

    @Test("an exact match returns that cue", arguments: ShowPackData.cues)
    func exactMatch(cue: ShowCue) {
        #expect(parse(cue.at, cue.sceneID)?.id == cue.id)
    }

    @Test("the nearest time within 0.5s picks among cues with the same scene")
    func nearestMatch() {
        #expect(parse(31.8, "chorus_gold")?.id == 5)
        #expect(parse(8.9, "chorus_gold")?.id == 2)
    }

    @Test("falls back to the first cue with the scene when no time is close")
    func fallbackToFirstScene() {
        #expect(parse(20, "chorus_gold")?.id == 2)
        #expect(parse(32.5, "chorus_gold")?.id == 2)   // exactly 0.5s away is not "within"
    }

    @Test("an unknown scene returns nil")
    func unknownScene() {
        #expect(parse(8.5, "disco_ball") == nil)
    }

    @Test("a custom cue list is honoured")
    func customCues() {
        let cues = [ShowCue(id: 77, at: 3, songID: 1, sceneID: "x", hapticDrop: false, pollID: nil)]
        let cue = PresentationBridgeService.parse(#"{"at": 3.1, "sceneId": "x"}"#, cues: cues)
        #expect(cue?.id == 77)
    }

    @Test("malformed frames return nil", arguments: [
        "", "not json", "{}", "[]", #"{"at": "soon", "sceneId": "chorus_gold"}"#, #"{"at": 1, "sceneId": 5}"#,
    ])
    func malformed(text: String) {
        #expect(PresentationBridgeService.parse(text) == nil)
    }

    // MARK: connect

    @Test("an invalid URL sets lastError and stays disconnected", arguments: ["http://example.com", "", "ws://"])
    func invalidConnect(string: String) {
        let bridge = PresentationBridgeService()
        bridge.connect(to: string)
        #expect(bridge.lastError == "Invalid server URL")
        #expect(bridge.isConnected == false)
    }

    @Test("a new bridge has no error and is disconnected")
    func initialState() {
        let bridge = PresentationBridgeService()
        #expect(bridge.lastError == nil)
        #expect(bridge.isConnected == false)
        #expect(PresentationBridgeService.defaultURL == "ws://172.20.10.2:8765")
    }
}
