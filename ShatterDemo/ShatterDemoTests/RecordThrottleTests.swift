import Foundation
import Combine
import Testing
@testable import ShatterDemo

private let t0 = Date(timeIntervalSince1970: 12_000)

private func record(_ id: UInt8, rssi: Int8 = -60, samples: UInt8 = 9, kind: ListenerKind = .anchor) -> ObservationRecord {
    ObservationRecord(sosID: 0, listenerKind: kind, listenerID: id, rssi: rssi, rssiSpread: 2, sampleCount: samples, ageDeciseconds: 0)
}

@Suite("RecordThrottle (keeps the Medic UI responsive)")
struct RecordThrottleTests {
    @Test("the first record of a listener goes through")
    func first() {
        #expect(RecordThrottle().passing(record(1), at: t0).passes)
    }

    @Test("the same listener again within the interval is held back")
    func heldBack() {
        let (throttle, _) = RecordThrottle().passing(record(1), at: t0)
        #expect(!throttle.passing(record(1, rssi: -61), at: t0.addingTimeInterval(0.2)).passes)
    }

    @Test("after the interval it goes through again")
    func afterInterval() {
        let (throttle, _) = RecordThrottle().passing(record(1), at: t0)
        #expect(throttle.passing(record(1), at: t0.addingTimeInterval(RecordThrottle.minInterval)).passes)
    }

    @Test("listeners are throttled separately (anchor 1, anchor 2, steward 1)")
    func perListener() {
        let (a, _) = RecordThrottle().passing(record(1), at: t0)
        let (b, passesA2) = a.passing(record(2), at: t0.addingTimeInterval(0.1))
        #expect(passesA2)
        #expect(b.passing(record(1, kind: .steward), at: t0.addingTimeInterval(0.1)).passes)
    }

    @Test("hearing the SOS or losing it goes through at once")
    func stateChange() {
        let (heard, _) = RecordThrottle().passing(record(1), at: t0)
        let (lost, passesLost) = heard.passing(record(1, samples: 0), at: t0.addingTimeInterval(0.1))
        #expect(passesLost)
        #expect(lost.passing(record(1), at: t0.addingTimeInterval(0.2)).passes)
    }

    @Test("a held-back record does not restart the interval")
    func heldDoesNotRestart() {
        let (a, _) = RecordThrottle().passing(record(1), at: t0)
        let (b, _) = a.passing(record(1), at: t0.addingTimeInterval(0.4))
        #expect(b.passing(record(1), at: t0.addingTimeInterval(0.5)).passes)
    }
}

@MainActor
@Suite("Coordinator publishes only changes")
struct CoordinatorPublishTests {
    @Test("the same hot/cold level from every attendee advert does not re-render the screen")
    func proximityUnchanged() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.scanner.onRSSI?(-60)
        var publishes = 0
        let watcher = f.coordinator.objectWillChange.sink { publishes += 1 }
        for _ in 0..<20 { f.scanner.onRSSI?(-60) }
        #expect(publishes == 0)
        watcher.cancel()
    }
}
