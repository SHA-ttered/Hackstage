import Foundation
import Testing
@testable import ShatterDemo

private let now = Date(timeIntervalSince1970: 200_000)
private let catalog = ZoneCatalog.standard
private let ana = UserName("ANAA")!
private let bob = UserName("BOBO")!

private func incident(_ id: UInt32, zone: UInt8 = 4, ago: TimeInterval = 120, cancelled: Bool = false) -> Incident {
    Incident(
        sosID: id, originZone: zone, isCancelled: cancelled, lowestHop: 0, strongestDirectRSSI: nil, finders: [],
        firstSeen: now.addingTimeInterval(-ago), lastUpdated: now
    )
}

private func checkIn(_ name: UserName, zone: UInt8, ago: TimeInterval) -> CheckIn {
    CheckIn(name: name, zoneID: zone, time: now.addingTimeInterval(-ago))
}

@Suite("SOSCardPresentation")
struct SOSCardPresentationTests {
    @Test("a known name reads NAME · Zone · SOS age")
    func named() {
        let sos = incident(1)
        let card = SOSCardPresentation(incident: sos, among: [sos], name: ana, checkIn: checkIn(ana, zone: 4, ago: 8), now: now, catalog: catalog)
        #expect(card.title == "ANAA · Bar")
        #expect(card.subtitle == "SOS 2 min ago")
        #expect(card.line == "ANAA · Bar · SOS 2 min ago")
    }

    @Test("the card follows the newest check-in, not the origin zone")
    func followsCheckIn() {
        let sos = incident(1, zone: 4)
        let card = SOSCardPresentation(incident: sos, among: [sos], name: ana, checkIn: checkIn(ana, zone: 5, ago: 2), now: now, catalog: catalog)
        #expect(card.title == "ANAA · Exit")
    }

    @Test("a name without a check-in uses the origin zone")
    func nameWithoutCheckIn() {
        let sos = incident(1, zone: 3)
        let card = SOSCardPresentation(incident: sos, among: [sos], name: ana, checkIn: nil, now: now, catalog: catalog)
        #expect(card.title == "ANAA · Floor")
    }

    @Test("no name falls back to the zone label")
    func unnamed() {
        let sos = incident(1)
        let card = SOSCardPresentation(incident: sos, among: [sos], name: nil, checkIn: nil, now: now, catalog: catalog)
        #expect(card.title == "Bar")
        #expect(card.line == "Bar · SOS 2 min ago")
    }

    @Test("two unnamed SOS in one zone are told apart by number")
    func twoInOneZone() {
        let a = incident(0x00FF), b = incident(0x0100)
        let card = SOSCardPresentation(incident: a, among: [a, b], name: nil, checkIn: nil, now: now, catalog: catalog)
        #expect(card.title == "Bar #00FF")
        #expect(SOSCardPresentation.fallbackLabel(for: b, among: [a, b], catalog: catalog) == "Bar #0100")
    }

    @Test("two named SOS in one zone need no number")
    func twoNamedInOneZone() {
        let a = incident(1), b = incident(2)
        let card = SOSCardPresentation(incident: a, among: [a, b], name: ana, checkIn: nil, now: now, catalog: catalog)
        #expect(card.title == "ANAA · Bar")
    }

    @Test("an unknown zone is named plainly; a fresh SOS is just now")
    func unknownZone() {
        let sos = incident(1, zone: 99, ago: 1)
        let card = SOSCardPresentation(incident: sos, among: [sos], name: nil, checkIn: nil, now: now, catalog: catalog)
        #expect(card.title == "Unknown zone")
        #expect(card.subtitle == "SOS just now")
    }

    @Test("the spoken label carries name, zone and spoken age")
    func spoken() {
        let sos = incident(1)
        let card = SOSCardPresentation(incident: sos, among: [sos], name: ana, checkIn: nil, now: now, catalog: catalog)
        #expect(card.accessibilityLabel == "SOS from ANAA in Bar, 2 minutes ago")
        let anon = SOSCardPresentation(incident: sos, among: [sos], name: nil, checkIn: nil, now: now, catalog: catalog)
        #expect(anon.accessibilityLabel == "SOS in Bar, 2 minutes ago")
    }
}

@Suite("SOSZonePresentation")
struct SOSZonePresentationTests {
    @Test("uses the latest check-in with its age")
    func fromCheckIn() {
        let z = SOSZonePresentation(incident: incident(1, zone: 4), checkIn: checkIn(ana, zone: 5, ago: 8), now: now, catalog: catalog)
        #expect(z.zoneID == 5)
        #expect(z.location.headline == "Exit")
        #expect(z.location.subtitle == "Updated 8 s ago")
        #expect(z.compactLine == "Exit · 8 s ago")
    }

    @Test("without a check-in it falls back to the origin zone and the SOS time")
    func fromOrigin() {
        let z = SOSZonePresentation(incident: incident(1, zone: 3, ago: 30), checkIn: nil, now: now, catalog: catalog)
        #expect(z.zoneID == 3)
        #expect(z.location.headline == "Floor")
        #expect(z.location.subtitle == "Updated 30 s ago")
        #expect(z.compactLine == "Floor · 30 s ago")
    }

    @Test("an unknown zone says the area is not known and has no outline")
    func unknown() {
        let z = SOSZonePresentation(incident: incident(1, zone: 99), checkIn: nil, now: now, catalog: catalog)
        #expect(z.zoneID == nil)
        #expect(z.location.headline == "Area not known yet")
        #expect(z.compactLine == "Area not known yet")
    }

    @Test("a check-in from the future reads just now")
    func future() {
        let z = SOSZonePresentation(incident: incident(1), checkIn: checkIn(ana, zone: 4, ago: -30), now: now, catalog: catalog)
        #expect(z.compactLine == "Bar · just now")
        #expect(z.location.subtitle == "Updated just now")
    }

    @Test("compact only once UWB ranges")
    func compactMode() {
        #expect(!SOSZonePresentation.isCompact(uwbReading: nil))
        #expect(SOSZonePresentation.isCompact(uwbReading: UWBReading(distance: 3, direction: nil)))
    }

    @Test("before UWB the page says where to go, in plain words; with UWB the line is gone")
    func guidance() {
        let z = SOSZonePresentation(incident: incident(1), checkIn: checkIn(ana, zone: 4, ago: 8), now: now, catalog: catalog)
        #expect(z.guidanceLine(uwbReading: nil) == "Go to the Bar. The arrow appears when you're close.")
        #expect(z.guidanceLine(uwbReading: UWBReading(distance: 3, direction: nil)) == nil)
    }

    @Test("an unknown zone still gets a plain guidance line, with no technical words")
    func guidanceUnknownZone() {
        let z = SOSZonePresentation(incident: incident(1, zone: 99), checkIn: nil, now: now, catalog: catalog)
        let line = z.guidanceLine(uwbReading: nil)
        #expect(line == "Look around. The arrow appears when you're close.")
        for word in ["UWB", "Bluetooth", "RSSI", "Ultra"] { #expect(!(line ?? "").contains(word)) }
    }
}

@Suite("WhosWherePresentation")
struct WhosWherePresentationTests {
    private func store() -> CheckInStore {
        [checkIn(ana, zone: 4, ago: 12), checkIn(bob, zone: 4, ago: 3), checkIn(UserName("CARL")!, zone: 5, ago: 1)]
            .reduce(CheckInStore()) { $0.merging($1).store }
    }

    @Test("counts per zone and a list by zone")
    func counts() {
        let w = WhosWherePresentation(store: store(), catalog: catalog, now: now)
        #expect(w.zoneCounts == [4: 2, 5: 1])
        #expect(w.directory.sections.map(\.header) == ["Bar · 2", "Exit · 1"])
        #expect(w.directory.sections[0].people.map(\.text) == ["ANAA · 12 s ago", "BOBO · just now"])
        #expect(w.summary == "3 people in 2 areas")
        #expect(!w.isEmpty)
    }

    @Test("empty store")
    func empty() {
        let w = WhosWherePresentation(store: CheckInStore(), catalog: catalog, now: now)
        #expect(w.isEmpty)
        #expect(w.zoneCounts.isEmpty)
        #expect(w.summary == "No one has checked in yet")
    }

    @Test("singular summary")
    func singular() {
        let one = CheckInStore().merging(checkIn(ana, zone: 3, ago: 1)).store
        #expect(WhosWherePresentation(store: one, catalog: catalog, now: now).summary == "1 person in 1 area")
    }
}

@Suite("VenueLayout.standard")
struct StandardLayoutTests {
    private let layout = VenueLayout.standard(catalog: catalog)

    @Test("every catalog zone has exactly one area")
    func oneAreaEach() {
        #expect(layout.areas.map(\.zoneID).sorted() == catalog.zones.map(\.id).sorted())
    }

    @Test("areas stay inside the venue and never overlap")
    func inside() {
        for area in layout.areas {
            #expect(area.column >= 0 && area.row >= 0)
            #expect(area.column + area.columns <= layout.columns)
            #expect(area.row + area.rows <= layout.rows)
        }
        let squares = layout.areas.flatMap { a in
            (a.row..<a.row + a.rows).flatMap { r in (a.column..<a.column + a.columns).map { GridSquare(column: $0, row: r) } }
        }
        #expect(Set(squares).count == squares.count)
    }
}
