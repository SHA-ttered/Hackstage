import Foundation
import Testing
@testable import ShatterDemo

private let t0 = Date(timeIntervalSince1970: 50_000)
private let ana = UserName("ANAA")!
private let bob = UserName("BOBO")!

private func checkIn(_ name: UserName, zone: UInt8, at offset: TimeInterval) -> CheckIn {
    CheckIn(name: name, zoneID: zone, time: t0.addingTimeInterval(offset))
}

@Suite("CheckInStore (the newest time wins)")
struct CheckInStoreTests {
    @Test("a first check-in is added")
    func added() {
        let (store, result) = CheckInStore().merging(checkIn(ana, zone: 4, at: 0))
        #expect(result == .added)
        #expect(store.checkIn(for: ana)?.zoneID == 4)
    }

    @Test("a newer check-in replaces the older one")
    func newer() {
        let (first, _) = CheckInStore().merging(checkIn(ana, zone: 4, at: 0))
        let (store, result) = first.merging(checkIn(ana, zone: 1, at: 10))
        #expect(result == .replaced)
        #expect(store.checkIn(for: ana)?.zoneID == 1)
        #expect(store.count == 1)
    }

    @Test("an older check-in is rejected as stale and carries the newest entry back")
    func stale() {
        let newest = checkIn(ana, zone: 1, at: 10)
        let (first, _) = CheckInStore().merging(newest)
        let (store, result) = first.merging(checkIn(ana, zone: 4, at: 0))
        #expect(result == .rejectedStale(newest: newest))
        #expect(store == first)
    }

    @Test("an equal time changes nothing, even with another zone")
    func equalTime() {
        let (first, _) = CheckInStore().merging(checkIn(ana, zone: 4, at: 5))
        let (store, result) = first.merging(checkIn(ana, zone: 1, at: 5))
        #expect(result == .unchanged)
        #expect(store == first)
    }

    @Test("merging does not mutate the original store")
    func immutable() {
        let original = CheckInStore()
        _ = original.merging(checkIn(ana, zone: 4, at: 0))
        #expect(original.isEmpty)
    }

    @Test("entries group by zone with counts and lookup by zone")
    func grouping() {
        var store = CheckInStore()
        for entry in [checkIn(ana, zone: 4, at: 0), checkIn(bob, zone: 4, at: 1), checkIn(UserName("CARL")!, zone: 2, at: 2)] {
            store = store.merging(entry).store
        }
        #expect(store.count(inZone: 4) == 2)
        #expect(store.count(inZone: 2) == 1)
        #expect(store.count(inZone: 3) == 0)
        #expect(store.checkIns(inZone: 4).map(\.name) == [ana, bob])
        #expect(store.zoneIDs == [2, 4])
    }

    @Test("lookup of an unknown name is nil")
    func unknown() {
        #expect(CheckInStore().checkIn(for: ana) == nil)
    }

    @Test("a location never expires, however old")
    func neverExpires() {
        let (store, _) = CheckInStore().merging(checkIn(ana, zone: 4, at: -86_400 * 365))
        #expect(store.checkIn(for: ana) != nil)
    }

    @Test("a moved person leaves the old zone's count")
    func moves() {
        var store = CheckInStore().merging(checkIn(ana, zone: 4, at: 0)).store
        store = store.merging(checkIn(ana, zone: 1, at: 1)).store
        #expect(store.count(inZone: 4) == 0)
        #expect(store.count(inZone: 1) == 1)
    }
}
