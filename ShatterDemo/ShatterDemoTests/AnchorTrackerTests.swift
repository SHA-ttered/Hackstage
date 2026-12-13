import Foundation
import Testing
@testable import ShatterDemo

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

private let bar = AnchorSighting(anchorID: 1, zoneID: 4, rssi: -60)    // A1, Bar
private let floorNear = AnchorSighting(anchorID: 2, zoneID: 3, rssi: -60)   // A2, Floor

private func hear(_ tracker: AnchorTracker, _ s: AnchorSighting, rssi: Int? = nil, at time: TimeInterval)
    -> (tracker: AnchorTracker, zone: UInt8?) {
    let sighting = AnchorSighting(anchorID: s.anchorID, zoneID: s.zoneID, rssi: rssi ?? s.rssi)
    let result = tracker.hearing(sighting, at: at(time))
    return (result.tracker, result.changedZone)
}

/// Feeds both anchors every 0.5 s from `start` to `end` and returns the tracker and every zone it reported.
private func feed(
    _ tracker: AnchorTracker, bar barRSSI: Int?, floor floorRSSI: Int?, from start: TimeInterval, to end: TimeInterval
) -> (tracker: AnchorTracker, zones: [UInt8]) {
    var tracker = tracker
    var zones: [UInt8] = []
    var time = start
    while time <= end {
        for (sighting, rssi) in [(bar, barRSSI), (floorNear, floorRSSI)] {
            guard let rssi else { continue }
            let result = hear(tracker, sighting, rssi: rssi, at: time)
            tracker = result.tracker
            if let zone = result.zone { zones.append(zone) }
        }
        time += 0.5
    }
    return (tracker, zones)
}

@Suite("AnchorTracker")
struct AnchorTrackerTests {
    @Test("the first frame alone reports nothing: it waits for the settle time")
    func firstFrameSettles() {
        let result = hear(AnchorTracker(), bar, at: 0)
        #expect(result.zone == nil)
        #expect(hear(result.tracker, bar, at: AnchorTracker.settleSeconds - 0.1).zone == nil)
    }

    @Test("after the settle time the strongest anchor's zone is reported once")
    func reportsAfterSettle() {
        let result = feed(AnchorTracker(), bar: -60, floor: nil, from: 0, to: 6)
        #expect(result.zones == [4])
    }

    @Test("the first roaming batch is the whole snapshot, not just the first anchor heard")
    func snapshotNotFirstAnchor() {
        // The weaker Floor anchor is heard first; the stronger Bar anchor arrives 0.5 s later.
        var tracker = hear(AnchorTracker(), floorNear, rssi: -78, at: 0).tracker
        tracker = hear(tracker, bar, rssi: -58, at: 0.5).tracker
        let result = feed(tracker, bar: -58, floor: -78, from: 1, to: 4)
        #expect(result.zones == [4])
    }

    @Test("many identical frames report at most one change")
    func identicalFramesReportOnce() {
        let result = feed(AnchorTracker(), bar: -60, floor: -80, from: 0, to: 120)
        #expect(result.zones == [4])
    }

    @Test("walking to the other anchor switches the zone after the margin and dwell")
    func roamsAfterMarginAndDwell() {
        let settled = feed(AnchorTracker(), bar: -60, floor: -80, from: 0, to: 5)
        let walked = feed(settled.tracker, bar: -80, floor: -58, from: 5.5, to: 30)
        #expect(settled.zones == [4])
        #expect(walked.zones == [3])
    }

    @Test("a short lead for the other anchor does not switch the zone")
    func shortLeadDoesNotSwitch() {
        let settled = feed(AnchorTracker(), bar: -60, floor: -80, from: 0, to: 5)
        // Floor leads Bar by well over the margin, but only for about 2 s (less than the dwell time),
        // and the smoothed values need a moment to cross as well.
        let blip = feed(settled.tracker, bar: -75, floor: -55, from: 5.5, to: 6.5)
        let back = feed(blip.tracker, bar: -58, floor: -80, from: 7, to: 20)
        #expect(blip.zones.isEmpty)
        #expect(back.zones.isEmpty)
    }

    @Test("a lead smaller than the margin never switches")
    func smallLeadDoesNotSwitch() {
        let settled = feed(AnchorTracker(), bar: -60, floor: -80, from: 0, to: 5)
        let close = feed(settled.tracker, bar: -62, floor: -58, from: 5.5, to: 60)
        #expect(close.zones.isEmpty)
    }

    @Test("an anchor unheard for 5 s is dropped, so the one still heard takes over")
    func dropsSilentAnchor() {
        let settled = feed(AnchorTracker(), bar: -60, floor: -70, from: 0, to: 5)
        let after = feed(settled.tracker, bar: nil, floor: -70, from: 5.5, to: 30)
        #expect(settled.zones == [4])
        #expect(after.zones == [3])
        #expect(after.tracker.liveReadings(at: at(30)).map(\.anchorID) == [2])
    }

    @Test("an anchor is still live just before the silence limit and gone at it")
    func silenceBoundary() {
        let tracker = hear(AnchorTracker(), bar, at: 0).tracker
        #expect(tracker.liveReadings(at: at(AnchorTracker.silenceSeconds - 0.1)).count == 1)
        #expect(tracker.liveReadings(at: at(AnchorTracker.silenceSeconds)).isEmpty)
    }

    @Test("readings are smoothed: one outlier moves the value only part of the way")
    func smoothsRSSI() {
        var tracker = AnchorTracker()
        for i in 0..<10 { tracker = hear(tracker, bar, rssi: -60, at: Double(i) * 0.5).tracker }
        tracker = hear(tracker, bar, rssi: -90, at: 5).tracker
        let value = tracker.liveReadings(at: at(5)).first?.rssi
        #expect(value != nil && value! > -75 && value! < -60)
    }

    @Test("after a long silence the settle time starts over, and a changed zone is reported again")
    func settlesAgainAfterSilence() {
        let first = feed(AnchorTracker(), bar: -60, floor: nil, from: 0, to: 5)
        let returned = hear(first.tracker, floorNear, rssi: -50, at: 60)
        #expect(returned.zone == nil)
        let more = feed(returned.tracker, bar: nil, floor: -50, from: 60.5, to: 70)
        #expect(first.zones == [4])
        #expect(more.zones == [3])
    }
}

@Suite("AnchorSightingFilter")
struct AnchorSightingFilterTests {
    @Test("the first sighting of an anchor passes, repeats inside the interval do not")
    func throttlesPerAnchor() {
        var filter = AnchorSightingFilter()
        let first = filter.admits(bar, at: at(0))
        let repeated = filter.admits(bar, at: at(AnchorSightingFilter.minInterval - 0.05))
        let other = filter.admits(floorNear, at: at(0.05))      // another anchor has its own clock
        let later = filter.admits(bar, at: at(AnchorSightingFilter.minInterval))
        #expect([first, repeated, other, later] == [true, false, true, true])
    }

    @Test("an invalid RSSI never passes (0, positive, or the 127 'unavailable' value)")
    func rejectsInvalidRSSI() {
        var filter = AnchorSightingFilter()
        let invalid = [0, 1, 127].map { filter.admits(AnchorSighting(anchorID: 1, zoneID: 4, rssi: $0), at: at(0)) }
        let valid = filter.admits(bar, at: at(0))
        #expect(invalid == [false, false, false])
        #expect(valid)
    }

    @Test("reset forgets the throttle clocks")
    func resetForgets() {
        var filter = AnchorSightingFilter()
        _ = filter.admits(bar, at: at(0))
        filter.reset()
        let again = filter.admits(bar, at: at(0.01))
        #expect(again)
    }
}
