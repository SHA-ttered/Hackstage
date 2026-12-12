import Foundation
import CoreBluetooth
import Testing
@testable import ShatterDemo

private let t0 = Date(timeIntervalSince1970: 9_000)

private func track(_ samples: [Int], from start: Date = t0, every step: TimeInterval = 0.1) -> RSSITrack {
    samples.enumerated().reduce(RSSITrack()) { $0.adding($1.element, at: start.addingTimeInterval(Double($1.offset) * step)) }
}

@Suite("RSSITrack (steward phone as a listener)")
struct RSSITrackTests {
    private func record(_ t: RSSITrack, at time: Date) -> ObservationRecord {
        t.record(kind: .steward, id: 3, now: time)
    }

    @Test("nothing heard: an online record with no samples, like an ESP32 without a target")
    func empty() {
        let r = record(RSSITrack(), at: t0)
        #expect(r.sampleCount == 0)
        #expect(r.listenerKind == .steward)
        #expect(r.listenerID == 3)
        #expect(r.sosID == 0)
    }

    @Test("the first sample becomes the value")
    func first() {
        let r = record(track([-61]), at: t0)
        #expect(r.rssi == -61)
        #expect(r.sampleCount == 1)
        #expect(r.rssiSpread == 0)
    }

    @Test("the median over the last 9 samples rejects a single outlier before smoothing")
    func outlier() {
        let r = record(track([-60, -60, -60, -60, -60, -97]), at: t0.addingTimeInterval(0.5))
        #expect(r.rssi == -60)
    }

    @Test("a level change is followed smoothly (EMA 0.3 over the medians)")
    func followsChange() {
        let r = record(track(Array(repeating: -60, count: 9) + Array(repeating: -70, count: 6)), at: t0.addingTimeInterval(1.4))
        #expect(r.rssi < -60)
        #expect(r.rssi > -70)
    }

    @Test("spread is the inter-quartile range of the window, as in the firmware")
    func spread() {
        let r = record(track([-60, -61, -62, -63, -64, -65, -66, -67, -68]), at: t0.addingTimeInterval(0.8))
        #expect(r.rssiSpread == 4)
    }

    @Test("age counts deciseconds since the last sample")
    func age() {
        let r = record(track([-60]), at: t0.addingTimeInterval(1.25))
        #expect(r.ageDeciseconds == 12)
    }

    @Test("after 5 s of silence the SOS counts as lost: no samples")
    func stale() {
        #expect(record(track([-60]), at: t0.addingTimeInterval(4.9)).sampleCount == 1)
        #expect(record(track([-60]), at: t0.addingTimeInterval(5)).sampleCount == 0)
    }

    @Test("iOS's 'RSSI unavailable' value 127 and other non-negative values are ignored")
    func ignoresInvalid() {
        #expect(track([127, 0]) == RSSITrack())
    }
}

@MainActor
@Suite("Steward observations over GATT")
struct StewardObservationsTests {
    @Test("a steward serves its own record as a one-record ObservationList")
    func payload() throws {
        let data = StewardRelayService.observationsPayload(track: track([-64]), zone: 3, now: t0)
        let list = try ObservationList.decode(data)
        #expect(list.records.count == 1)
        #expect(list.records[0].listenerKind == .steward)
        #expect(list.records[0].listenerID == 3)
        #expect(list.records[0].rssi == -64)
    }

    @Test("the Medic reads the observations characteristic from relays only")
    func readPlan() {
        let packet = CBUUID(string: GATTProfile.packetCharacteristic)
        let observations = CBUUID(string: GATTProfile.observationsCharacteristic)
        #expect(MedicScannerService.readCharacteristics(for: CBUUID(string: GATTProfile.sosRelayService)) == [packet, observations])
        #expect(MedicScannerService.readCharacteristics(for: CBUUID(string: GATTProfile.sosOriginService)) == [packet])
    }

    @Test("the Medic decodes a steward's list into records, ignoring malformed data")
    func decode() {
        let record = ObservationRecord(sosID: 0, listenerKind: .steward, listenerID: 3, rssi: -64, rssiSpread: 2, sampleCount: 9, ageDeciseconds: 1)
        let data = try! ObservationList(records: [record]).encoded()
        #expect(MedicScannerService.records(fromObservations: data) == [record])
        #expect(MedicScannerService.records(fromObservations: Data([0x01])) == nil)
    }

    @Test("a planned read the peripheral does not have is dropped, so the connection does not wait for it")
    func missingCharacteristic() {
        let packet = CBUUID(string: GATTProfile.packetCharacteristic)
        let observations = CBUUID(string: GATTProfile.observationsCharacteristic)
        #expect(BLEPacketReader.remainingReads(wanted: [packet, observations], discovered: [packet]) == [packet])
    }

    @Test("steward records the Medic reads are fed into the location")
    func coordinatorIngests() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        let record = ObservationRecord(sosID: 0, listenerKind: .steward, listenerID: 3, rssi: -64, rssiSpread: 2, sampleCount: 9, ageDeciseconds: 0)
        f.scanner.onObservations?([record])
        #expect(f.coordinator.heardRecords.map(\.record) == [record])
    }
}
