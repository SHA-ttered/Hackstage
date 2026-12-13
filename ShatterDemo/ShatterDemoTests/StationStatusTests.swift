import Foundation
import Testing
@testable import ShatterDemo

private let now = Date(timeIntervalSince1970: 300_000)
private let catalog = ZoneCatalog.standard

private func people(_ counts: [UInt8: Int]) -> CheckInStore {
    var store = CheckInStore()
    var n = 0
    for (zone, count) in counts.sorted(by: { $0.key < $1.key }) {
        for _ in 0..<count {
            let letters = String(UnicodeScalar(UInt8(65 + n / 26))) + String(UnicodeScalar(UInt8(65 + n % 26)))
            store = store.merging(CheckIn(name: UserName("AB" + letters)!, zoneID: zone, time: now)).store
            n += 1
        }
    }
    return store
}

@Suite("StationStatus")
struct StationStatusTests {
    private func rows(_ beats: [UInt8: TimeInterval], expected: [UInt8] = [], store: CheckInStore = CheckInStore()) -> [StationStatus] {
        StationStatus.rows(
            heartbeats: beats.mapValues { now.addingTimeInterval(-$0) }, expectedZoneIDs: expected,
            store: store, catalog: catalog, now: now
        )
    }

    @Test("an online station shows its people count")
    func online() {
        let r = rows([4: 2], store: people([4: 4]))
        #expect(r.map(\.text) == ["Bar · online · 4 people"])
        #expect(r[0].state == .online)
    }

    @Test("one person is singular and zero is none")
    func counts() {
        #expect(rows([4: 1], store: people([4: 1])).first?.text == "Bar · online · 1 person")
        #expect(rows([4: 1]).first?.text == "Bar · online · 0 people")
    }

    @Test("a silent station shows how long")
    func silent() {
        let r = rows([4: 40])
        #expect(r.first?.text == "Bar · silent 40 s")
        #expect(r.first?.state == .silent)
        #expect(rows([4: 130]).first?.text == "Bar · silent 2 min")
    }

    @Test("the silence threshold")
    func threshold() {
        #expect(rows([4: StationStatus.silentAfterSeconds]).first?.state == .online)
        #expect(rows([4: StationStatus.silentAfterSeconds + 1]).first?.state == .silent)
    }

    @Test("an expected station never heard still gets a row")
    func neverHeard() {
        let r = rows([:], expected: [3])
        #expect(r.map(\.text) == ["Floor · never heard"])
        #expect(r[0].state == .neverHeard)
    }

    @Test("rows follow catalog order, merge expected and heard, and skip unknown zones")
    func ordering() {
        let r = rows([5: 1, 99: 1], expected: [4, 5])
        #expect(r.map(\.zoneName) == ["Bar", "Exit"])
    }

    @Test("a heartbeat from the future counts as online")
    func future() {
        #expect(rows([4: -20]).first?.state == .online)
    }

    @Test("summary counts online stations")
    func summary() {
        let r = rows([4: 1, 5: 60], expected: [3])
        #expect(StationStatus.summary(r) == "1 of 3 stations online")
        #expect(StationStatus.summary([]) == "No stations yet")
    }

    @Test("spoken label")
    func spoken() {
        #expect(rows([4: 40]).first?.accessibilityLabel == "Bar station, silent for 40 seconds")
        #expect(rows([4: 1], store: people([4: 2])).first?.accessibilityLabel == "Bar station, online, 2 people")
    }
}
