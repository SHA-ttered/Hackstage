import Foundation
import Testing
@testable import ShatterDemo

private let t0 = Date(timeIntervalSince1970: 70_000)
private func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

private func reading(_ anchor: UInt8, zone: UInt8, _ rssi: Int) -> AnchorReading {
    AnchorReading(anchorID: anchor, zoneID: zone, rssi: rssi)
}

@Suite("ZoneRoaming (Wi-Fi-style hysteresis)")
struct ZoneRoamingTests {
    private let margin = Int(ZoneRoaming.switchMarginDB)

    @Test("the first reading picks the strongest anchor at once")
    func first() {
        let roaming = ZoneRoaming().observing([reading(1, zone: 1, -70), reading(2, zone: 2, -55)], at: t0)
        #expect(roaming.currentAnchorID == 2)
        #expect(roaming.currentZoneID == 2)
    }

    @Test("no readings keeps the state")
    func empty() {
        let roaming = ZoneRoaming().observing([reading(1, zone: 1, -60)], at: t0)
        #expect(roaming.observing([], at: at(30)) == roaming)
        #expect(ZoneRoaming().observing([], at: t0).currentZoneID == nil)
    }

    @Test("a slightly better anchor never wins")
    func belowMargin() {
        var roaming = ZoneRoaming().observing([reading(1, zone: 1, -70), reading(2, zone: 2, -80)], at: t0)
        roaming = roaming.observing([reading(1, zone: 1, -70), reading(2, zone: 2, -70 + margin - 1)], at: at(60))
        #expect(roaming.currentAnchorID == 1)
    }

    @Test("a much better anchor must stay better for the dwell time")
    func dwell() {
        var roaming = ZoneRoaming().observing([reading(1, zone: 1, -50), reading(2, zone: 2, -90)], at: t0)
        let moved = [reading(1, zone: 1, -80), reading(2, zone: 2, -80 + margin)]
        roaming = roaming.observing(moved, at: at(1))
        #expect(roaming.currentAnchorID == 1)
        roaming = roaming.observing(moved, at: at(1 + ZoneRoaming.dwellSeconds - 0.1))
        #expect(roaming.currentAnchorID == 1)
        roaming = roaming.observing(moved, at: at(1 + ZoneRoaming.dwellSeconds))
        #expect(roaming.currentAnchorID == 2)
        #expect(roaming.currentZoneID == 2)
    }

    @Test("losing the lead during the dwell restarts the clock")
    func interrupted() {
        var roaming = ZoneRoaming().observing([reading(1, zone: 1, -50), reading(2, zone: 2, -90)], at: t0)
        let ahead = [reading(1, zone: 1, -80), reading(2, zone: 2, -60)]
        let level = [reading(1, zone: 1, -60), reading(2, zone: 2, -60)]
        roaming = roaming.observing(ahead, at: at(1))
        roaming = roaming.observing(level, at: at(2))
        roaming = roaming.observing(ahead, at: at(1 + ZoneRoaming.dwellSeconds))
        #expect(roaming.currentAnchorID == 1)
    }

    @Test("a different challenger restarts the clock")
    func newChallenger() {
        var roaming = ZoneRoaming().observing([reading(1, zone: 1, -50), reading(2, zone: 2, -90), reading(3, zone: 3, -90)], at: t0)
        roaming = roaming.observing([reading(1, zone: 1, -90), reading(2, zone: 2, -60), reading(3, zone: 3, -90)], at: at(1))
        roaming = roaming.observing([reading(1, zone: 1, -90), reading(2, zone: 2, -90), reading(3, zone: 3, -60)], at: at(2))
        roaming = roaming.observing([reading(1, zone: 1, -90), reading(2, zone: 2, -90), reading(3, zone: 3, -60)], at: at(1 + ZoneRoaming.dwellSeconds))
        #expect(roaming.currentAnchorID == 1)
    }

    @Test("when the current anchor goes silent, the strongest heard one takes over after the dwell")
    func currentSilent() {
        var roaming = ZoneRoaming().observing([reading(1, zone: 1, -50)], at: t0)
        roaming = roaming.observing([reading(2, zone: 2, -85)], at: at(1))
        #expect(roaming.currentAnchorID == 1)
        roaming = roaming.observing([reading(2, zone: 2, -85)], at: at(1 + ZoneRoaming.dwellSeconds))
        #expect(roaming.currentAnchorID == 2)
    }

    @Test("the margin and dwell are a few dB and a few seconds")
    func constants() {
        #expect(ZoneRoaming.switchMarginDB == 6)
        #expect((2...10).contains(ZoneRoaming.dwellSeconds))
    }
}
