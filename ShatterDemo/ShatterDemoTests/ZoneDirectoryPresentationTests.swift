import Foundation
import Testing
@testable import ShatterDemo

private let now = Date(timeIntervalSince1970: 120_000)
private let catalog = ZoneCatalog.standard
private let ana = UserName("ANAA")!
private let bob = UserName("BOBO")!
private let carl = UserName("CARL")!

private func store(_ entries: [(UserName, UInt8, TimeInterval)]) -> CheckInStore {
    entries.reduce(CheckInStore()) {
        $0.merging(CheckIn(name: $1.0, zoneID: $1.1, time: now.addingTimeInterval(-$1.2))).store
    }
}

@Suite("ZoneDirectoryPresentation (Friends, Station, Who's where)")
struct ZoneDirectoryPresentationTests {
    @Test("sections follow catalog order and show zone name and count")
    func order() {
        let d = ZoneDirectoryPresentation(store: store([(ana, 4, 12), (bob, 1, 3), (carl, 4, 30)]), catalog: catalog, now: now)
        #expect(d.sections.map(\.zoneName) == ["Pit A", "Bar"])
        #expect(d.sections.map(\.count) == [1, 2])
        #expect(d.sections[1].header == "Bar · 2")
    }

    @Test("people read NAME · age")
    func rows() {
        let d = ZoneDirectoryPresentation(store: store([(ana, 4, 12)]), catalog: catalog, now: now)
        #expect(d.sections[0].people.map(\.text) == ["ANAA · 12 s ago"])
    }

    @Test("empty zones are omitted and an empty store has no sections")
    func empties() {
        #expect(ZoneDirectoryPresentation(store: CheckInStore(), catalog: catalog, now: now).sections.isEmpty)
        #expect(ZoneDirectoryPresentation(store: store([(ana, 5, 1)]), catalog: catalog, now: now).sections.count == 1)
    }

    @Test("a preferred zone comes first")
    func preferred() {
        let d = ZoneDirectoryPresentation(store: store([(ana, 1, 1), (bob, 4, 1)]), catalog: catalog, now: now, preferredZoneID: 4)
        #expect(d.sections.map(\.zoneName) == ["Bar", "Pit A"])
    }

    @Test("a preferred zone with nobody is not added")
    func preferredEmpty() {
        let d = ZoneDirectoryPresentation(store: store([(ana, 1, 1)]), catalog: catalog, now: now, preferredZoneID: 4)
        #expect(d.sections.map(\.zoneName) == ["Pit A"])
    }

    @Test("your own name is marked You")
    func you() {
        let d = ZoneDirectoryPresentation(store: store([(ana, 4, 5), (bob, 4, 7)]), catalog: catalog, now: now, ownName: ana)
        let people = d.sections[0].people
        #expect(people.first { $0.isYou }?.text == "ANAA (You) · 5 s ago")
        #expect(people.filter(\.isYou).count == 1)
    }

    @Test("people in a zone are sorted by name")
    func sorted() {
        let d = ZoneDirectoryPresentation(store: store([(carl, 4, 1), (ana, 4, 1), (bob, 4, 1)]), catalog: catalog, now: now)
        #expect(d.sections[0].people.map(\.name) == ["ANAA", "BOBO", "CARL"])
    }

    @Test("people in an unknown zone are not listed")
    func unknownZone() {
        let d = ZoneDirectoryPresentation(store: store([(ana, 99, 1), (bob, 4, 1)]), catalog: catalog, now: now)
        #expect(d.sections.map(\.zoneName) == ["Bar"])
    }

    @Test("a future time reads just now")
    func future() {
        let d = ZoneDirectoryPresentation(store: store([(ana, 4, -50)]), catalog: catalog, now: now)
        #expect(d.sections[0].people[0].text == "ANAA · just now")
    }

    @Test("station connection line: singular, plural, none")
    func connection() {
        #expect(StationConnectionPresentation(otherStations: 1).text == "Connected to 1 station")
        #expect(StationConnectionPresentation(otherStations: 3).text == "Connected to 3 stations")
        #expect(StationConnectionPresentation(otherStations: 3).isConnected)
        #expect(StationConnectionPresentation(otherStations: 0).text == "No other stations nearby")
        #expect(!StationConnectionPresentation(otherStations: 0).isConnected)
        #expect(StationConnectionPresentation(otherStations: -2).text == "No other stations nearby")
    }
}
