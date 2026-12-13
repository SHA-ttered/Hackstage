import Foundation
import Testing
@testable import ShatterDemo

private let now = Date(timeIntervalSince1970: 90_000)
private func ago(_ s: TimeInterval) -> Date { now.addingTimeInterval(-s) }
private let catalog = ZoneCatalog.standard

private func make(zone: UInt8? = 4, ago s: TimeInterval? = 8) -> ZoneLocationPresentation {
    ZoneLocationPresentation(zoneID: zone, checkInTime: s.map(ago), now: now, catalog: catalog)
}

@Suite("ZoneLocationPresentation")
struct ZoneLocationPresentationTests {
    @Test("headline is the zone name, subtitle the age, with a spoken label")
    func known() {
        let p = make()
        #expect(p.headline == "Bar")
        #expect(p.subtitle == "Updated 8 s ago")
        #expect(p.accessibilityLabel == "At the Bar, updated 8 seconds ago")
    }

    @Test("no zone yet reads Area not known yet with no subtitle")
    func none() {
        let p = make(zone: nil, ago: nil)
        #expect(p.headline == "Area not known yet")
        #expect(p.subtitle == nil)
        #expect(p.accessibilityLabel == "Area not known yet")
    }

    @Test("a zone id outside the catalog reads Area not known yet")
    func unknownZone() {
        let p = make(zone: 99)
        #expect(p.headline == "Area not known yet")
        #expect(p.subtitle == nil)
    }

    @Test("a zone without a time shows the headline and no subtitle")
    func noTime() {
        #expect(make(ago: nil).headline == "Bar")
        #expect(make(ago: nil).subtitle == nil)
    }

    @Test("ages: just now, seconds, minutes, hours")
    func ages() {
        #expect(make(ago: 0).subtitle == "Updated just now")
        #expect(make(ago: 59).subtitle == "Updated 59 s ago")
        #expect(make(ago: 60).subtitle == "Updated 1 min ago")
        #expect(make(ago: 120).subtitle == "Updated 2 min ago")
        #expect(make(ago: 7_200).subtitle == "Updated 2 h ago")
    }

    @Test("a time in the future clamps to just now")
    func future() {
        let p = make(ago: -300)
        #expect(p.subtitle == "Updated just now")
        #expect(p.accessibilityLabel == "At the Bar, updated just now")
    }

    @Test("spoken ages use singular and plural words")
    func spoken() {
        #expect(make(ago: 8).accessibilityLabel == "At the Bar, updated 8 seconds ago")
        #expect(make(ago: 59).accessibilityLabel.hasSuffix("59 seconds ago"))
        #expect(make(ago: 60).accessibilityLabel == "At the Bar, updated 1 minute ago")
        #expect(make(ago: 180).accessibilityLabel == "At the Bar, updated 3 minutes ago")
        #expect(make(ago: 3_600).accessibilityLabel == "At the Bar, updated 1 hour ago")
    }

    @Test("a very old location is still shown, never greyed out")
    func neverStale() {
        let p = make(ago: 86_400 * 3)
        #expect(p.headline == "Bar")
        #expect(p.subtitle != nil)
    }

    @Test("attendee lines")
    func attendee() {
        #expect(make().attendeeLine == "You're at the Bar")
        #expect(make(zone: nil, ago: nil).attendeeLine == "Finding your area…")
        #expect(make(zone: 99).attendeeLine == "Finding your area…")
    }

    @Test("SOS line")
    func sos() {
        #expect(make().sosLine == "SOS sent · Bar")
        #expect(make(zone: nil, ago: nil).sosLine == "SOS sent")
    }
}
