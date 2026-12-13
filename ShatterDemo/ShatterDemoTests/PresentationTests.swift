import Foundation
import Testing
@testable import ShatterDemo

@Suite("SOSPresentation")
struct SOSPresentationTests {
    @Test("idle")
    func idle() {
        let p = SOSPresentation(state: .idle)
        #expect(p.title == "Hold for SOS")
        #expect(p.subtitle == "Hold 3 seconds")
        #expect(p.ringProgress == 0)
        #expect(p.tone == .neutral)
        #expect(p.showsCancel == false)
        #expect(p.showsImOK == false)
    }

    @Test("holding shows the live progress", arguments: [0.0, 0.25, 0.9])
    func holding(progress: Double) {
        let p = SOSPresentation(state: .holding(progress: progress))
        #expect(p.title == "Keep holding…")
        #expect(p.subtitle == "Release to stop")
        #expect(p.ringProgress == progress)
        #expect(p.tone == .arming)
        #expect(p.showsCancel == false)
        #expect(p.showsImOK == false)
    }

    @Test("countdown fills the ring as seconds run out and offers Cancel",
          arguments: [(5, 0.0), (4, 0.2), (3, 0.4), (2, 0.6), (1, 0.8)])
    func countdown(secondsLeft: Int, ring: Double) {
        let p = SOSPresentation(state: .countdown(secondsLeft: secondsLeft))
        #expect(p.title == "Sending in \(secondsLeft)")
        #expect(p.subtitle == "Tap Cancel if this was a mistake")
        #expect(abs(p.ringProgress - ring) < 1e-9)
        #expect(p.tone == .countdown)
        #expect(p.showsCancel)
        #expect(p.showsImOK == false)
    }

    @Test("active is a full alert ring with I'm OK")
    func active() {
        let p = SOSPresentation(state: .active(sosID: 5))
        #expect(p.title == "SOS Active")
        #expect(p.subtitle == "Help is on the way")
        #expect(p.ringProgress == 1)
        #expect(p.tone == .alert)
        #expect(p.showsCancel == false)
        #expect(p.showsImOK)
    }
}

@Suite("CompassPresentation")
struct CompassPresentationTests {
    @Test("distance is formatted with one decimal", arguments: [
        (Float(6.4), "6.4 m"), (0.44, "0.4 m"), (12, "12.0 m"), (0, "0.0 m"),
    ])
    func distanceFormatting(distance: Float, expected: String) {
        let p = CompassPresentation(reading: UWBReading(distance: distance, direction: Vector3(x: 0, y: 0, z: -1)))
        #expect(p.distanceText == expected)
    }

    @Test("a nil reading shows an em dash, no arrow and the sweep hint")
    func nilReading() {
        let p = CompassPresentation(reading: nil)
        #expect(p.distanceText == "—")
        #expect(p.arrowRadians == nil)
        #expect(p.hint == "Sweep phone slowly")
    }

    @Test("a reading without distance shows an em dash")
    func nilDistance() {
        let p = CompassPresentation(reading: UWBReading(distance: nil, direction: Vector3(x: 0, y: 0, z: -1)))
        #expect(p.distanceText == "—")
    }

    @Test("arrow angle is atan2(x, -z)", arguments: [
        (Vector3(x: 0, y: 0, z: -1), 0.0),
        (Vector3(x: 1, y: 0, z: 0), Double.pi / 2),
        (Vector3(x: -1, y: 0, z: 0), -Double.pi / 2),
        (Vector3(x: 0, y: 0, z: 1), Double.pi),
        (Vector3(x: 1, y: 0, z: -1), Double.pi / 4),
    ])
    func arrowAngle(direction: Vector3, expected: Double) throws {
        let p = CompassPresentation(reading: UWBReading(distance: 5, direction: direction))
        let angle = try #require(p.arrowRadians)
        #expect(abs(angle - expected) < 1e-6)
    }

    @Test("the y component does not affect the arrow")
    func yIgnored() {
        let flat = CompassPresentation(reading: UWBReading(distance: 5, direction: Vector3(x: 0.3, y: 0, z: -0.9)))
        let tilted = CompassPresentation(reading: UWBReading(distance: 5, direction: Vector3(x: 0.3, y: 0.7, z: -0.9)))
        #expect(flat.arrowRadians != nil)
        #expect(flat.arrowRadians == tilted.arrowRadians)
    }

    @Test("no direction shows the sweep hint and no arrow")
    func noDirection() {
        let p = CompassPresentation(reading: UWBReading(distance: 6.4, direction: nil))
        #expect(p.arrowRadians == nil)
        #expect(p.hint == "Sweep phone slowly")
        #expect(p.distanceText == "6.4 m")
    }

    @Test("under one metre with a direction says You're there")
    func closeHint() {
        let p = CompassPresentation(reading: UWBReading(distance: 0.4, direction: Vector3(x: 0, y: 0, z: -1)))
        #expect(p.hint == "You're there")
    }

    @Test("one metre or more with a direction has no hint", arguments: [Float(1.0), 6.4])
    func noHint(distance: Float) {
        let p = CompassPresentation(reading: UWBReading(distance: distance, direction: Vector3(x: 0, y: 0, z: -1)))
        #expect(p.hint == nil)
        #expect(p.arrowRadians != nil)
    }
}

@Suite("IncidentPresentation")
struct IncidentPresentationTests {
    private func incident(
        sosID: UInt32 = 0xFF, zone: UInt8 = 2, cancelled: Bool = false, hop: UInt8 = 1,
        finders: [Finder] = [Finder(name: "Steward 3", zone: 2, rssi: -62)]
    ) -> Incident {
        let t = MockRadioData.sampleTime
        return Incident(sosID: sosID, originZone: zone, isCancelled: cancelled, lowestHop: hop,
                        strongestDirectRSSI: nil, finders: finders, firstSeen: t, lastUpdated: t)
    }

    @Test("title is the last four hex digits, uppercase and zero padded", arguments: [
        (UInt32(0xFF), "SOS #00FF"), (0x1, "SOS #0001"), (0xC0FFEE, "SOS #FFEE"), (0xABCD_1234, "SOS #1234"),
        (0xdead_beef, "SOS #BEEF"),
    ])
    func title(sosID: UInt32, expected: String) {
        #expect(IncidentPresentation(incident: incident(sosID: sosID)).title == expected)
    }

    @Test("relayed incidents name the first finder")
    func relayLocation() {
        let p = IncidentPresentation(incident: incident(zone: 2, hop: 1))
        #expect(p.locationText == "near Steward 3 · Zone Pit B · hop 1")
    }

    @Test("only the first finder is named")
    func firstFinderOnly() {
        let finders = [Finder(name: "Steward 3", zone: 2, rssi: -62), Finder(name: "Steward 4", zone: 4, rssi: -70)]
        let p = IncidentPresentation(incident: incident(finders: finders))
        #expect(p.locationText.hasPrefix("near Steward 3"))
        #expect(!p.locationText.contains("Steward 4"))
    }

    @Test("direct incidents have no finder")
    func directLocation() {
        let p = IncidentPresentation(incident: incident(zone: 2, hop: 0, finders: []))
        #expect(p.locationText == "direct · Zone Pit B · hop 0")
    }

    @Test("active incident status and alerting")
    func activeStatus() {
        let p = IncidentPresentation(incident: incident(cancelled: false))
        #expect(p.statusText == "Red · Respond now")
        #expect(p.isAlerting)
    }

    @Test("cancelled incident status and alerting")
    func cancelledStatus() {
        let p = IncidentPresentation(incident: incident(cancelled: true))
        #expect(p.statusText == "Cancelled by attendee")
        #expect(p.isAlerting == false)
    }

    @Test("pin follows the origin zone coordinates", arguments: VenueMap.zones)
    func pinCoordinates(zone: Zone) {
        let p = IncidentPresentation(incident: incident(zone: zone.id))
        #expect(p.pinX == zone.x)
        #expect(p.pinY == zone.y)
    }

    @Test("an unknown zone pins to the centre", arguments: [UInt8(0), 9, 255])
    func unknownZone(zone: UInt8) {
        let p = IncidentPresentation(incident: incident(zone: zone))
        #expect(p.pinX == 0.5)
        #expect(p.pinY == 0.5)
    }
}

@Suite("StewardCardPresentation")
struct StewardCardPresentationTests {
    @Test("active packet card")
    func activeCard() {
        let packet = SOSPacket(sosID: 1, status: .active, timestamp: 0, originZone: 2,
                               hopCount: 1, finderZone: 2, finderRSSI: -62)
        let p = StewardCardPresentation(packet: packet)
        #expect(p.title == "Relayed SOS · hop 1")
        #expect(p.zoneText == "Zone Pit B")
        #expect(p.rssiText == "-62 dBm")
        #expect(p.isCancelled == false)
        #expect(p.statusText == "Active")
    }

    @Test("cancelled packet card")
    func cancelledCard() {
        let packet = SOSPacket(sosID: 1, status: .cancelled, timestamp: 0, originZone: 2,
                               hopCount: 3, finderZone: 4, finderRSSI: -90)
        let p = StewardCardPresentation(packet: packet)
        #expect(p.title == "Relayed SOS · hop 3")
        #expect(p.zoneText == "Zone Bar")
        #expect(p.rssiText == "-90 dBm")
        #expect(p.isCancelled)
        #expect(p.statusText == "Cancelled")
    }

    @Test("an unknown finder zone shows a question mark", arguments: [UInt8(0), 99])
    func unknownZone(zone: UInt8) {
        let packet = SOSPacket(sosID: 1, status: .active, timestamp: 0, originZone: 2,
                               hopCount: 2, finderZone: zone, finderRSSI: -70)
        #expect(StewardCardPresentation(packet: packet).zoneText == "Zone ?")
    }
}

@Suite("StatusPill")
struct StatusPillTests {
    @Test("all on")
    func allOn() {
        let pills = StatusPill.pills(bluetoothOn: true, watchReachable: true, uwbSupported: true)
        #expect(pills == [
            StatusPill(label: "BLE On", isOK: true),
            StatusPill(label: "Watch ✓", isOK: true),
            StatusPill(label: "UWB Ready", isOK: true),
        ])
    }

    @Test("all off")
    func allOff() {
        let pills = StatusPill.pills(bluetoothOn: false, watchReachable: false, uwbSupported: false)
        #expect(pills == [
            StatusPill(label: "BLE Off", isOK: false),
            StatusPill(label: "No Watch", isOK: false),
            StatusPill(label: "No UWB", isOK: false),
        ])
    }

    @Test("each pill is independent")
    func independent() {
        let pills = StatusPill.pills(bluetoothOn: false, watchReachable: true, uwbSupported: false)
        #expect(pills.map(\.isOK) == [false, true, false])
        #expect(pills.map(\.label) == ["BLE Off", "Watch ✓", "No UWB"])
    }
}

@Suite("AmbientPresentation")
struct AmbientPresentationTests {
    private let chorusCue = ShowCue(id: 2, at: 8.5, songID: 1, sceneID: "chorus_gold", hapticDrop: true, pollID: nil)

    @Test("no cue shows a dark waiting screen")
    func noCue() {
        let p = AmbientPresentation(cue: nil, isLuminanceReduced: false)
        #expect(p.colorHexes == ["#111111"])
        #expect(p.sceneName == "Waiting for show")
        #expect(p.ringOnly == false)
        #expect(p.opacity == 1)
    }

    @Test("a cue shows its scene colors and name at full brightness")
    func cueWristUp() {
        let p = AmbientPresentation(cue: chorusCue, isLuminanceReduced: false)
        // The Show Pack's own chorus colors (they were retuned to 3 colors; the old 2-color list went stale).
        #expect(p.colorHexes == ShowPackData.scene("chorus_gold")?.colorHexes)
        #expect(p.colorHexes == ["#F59E0B", "#FDE047", "#FEFCE8"])
        #expect(p.sceneName == "Chorus")
        #expect(p.ringOnly == false)
        #expect(p.opacity == 1)
    }

    @Test("reduced luminance dims to a ring")
    func cueWristDown() {
        let p = AmbientPresentation(cue: chorusCue, isLuminanceReduced: true)
        #expect(p.ringOnly)
        #expect(p.opacity == 0.35)
        #expect(p.colorHexes == ["#F59E0B", "#FDE047", "#FEFCE8"])
    }

    @Test("reduced luminance without a cue is still a ring")
    func noCueWristDown() {
        let p = AmbientPresentation(cue: nil, isLuminanceReduced: true)
        #expect(p.ringOnly)
        #expect(p.opacity == 0.35)
        #expect(p.colorHexes == ["#111111"])
    }
}

@Suite("NowPlayingPresentation")
struct NowPlayingPresentationTests {
    private let cue = ShowCue(id: 1, at: 0, songID: 1, sceneID: "intro_blue", hapticDrop: false, pollID: nil)

    @Test("no cue")
    func noCue() {
        let p = NowPlayingPresentation(cue: nil, savedSongIDs: [])
        #expect(p.title == "No song yet")
        #expect(p.artist == "")
        #expect(p.buttonTitle == "Save to Library")
        #expect(p.canSave == false)
    }

    @Test("no cue stays unsaveable even with saved songs")
    func noCueWithSaved() {
        let p = NowPlayingPresentation(cue: nil, savedSongIDs: [1])
        #expect(p.buttonTitle == "Save to Library")
        #expect(p.canSave == false)
    }

    @Test("a playing, unsaved song can be saved")
    func playingUnsaved() {
        let p = NowPlayingPresentation(cue: cue, savedSongIDs: [2])
        #expect(p.title == "Yellow")
        #expect(p.artist == "Coldplay")
        #expect(p.buttonTitle == "Save to Library")
        #expect(p.canSave)
    }

    @Test("a saved song shows Saved and cannot be saved again")
    func playingSaved() {
        let p = NowPlayingPresentation(cue: cue, savedSongIDs: [1])
        #expect(p.title == "Yellow")
        #expect(p.buttonTitle == "Saved")
        #expect(p.canSave == false)
    }
}
