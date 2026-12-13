import Foundation
import Testing
@testable import ShatterDemo

@Suite("ZoneCatalog (fixed zone list shared with the ESP32 flash)")
struct ZoneCatalogTests {
    @Test("the standard catalog is the venue's five zones, ids 1 to 5")
    func standardZones() {
        #expect(ZoneCatalog.standard.zones.map(\.id) == [1, 2, 3, 4, 5])
        #expect(ZoneCatalog.standard.zones.map(\.name) == ["Pit A", "Pit B", "Floor", "Bar", "Exit"])
    }

    @Test("lookup by id finds a zone and returns nil for an unknown id")
    func lookup() {
        #expect(ZoneCatalog.standard.zone(id: 4)?.name == "Bar")
        #expect(ZoneCatalog.standard.zone(id: 0) == nil)
        #expect(ZoneCatalog.standard.zone(id: 200) == nil)
    }

    @Test("every standard zone name fits the 16-character LCD")
    func namesFit() {
        #expect(ZoneCatalog.standard.hasOnlyValidNames)
        #expect(ZoneCatalog.maxNameLength == 16)
    }

    @Test("name validation: 16 characters pass, 17 and empty fail")
    func nameBoundary() {
        #expect(ZoneCatalog.isValidName(String(repeating: "a", count: 16)))
        #expect(!ZoneCatalog.isValidName(String(repeating: "a", count: 17)))
        #expect(!ZoneCatalog.isValidName(""))
    }

    @Test("a catalog with a too-long name reports it")
    func tooLong() {
        let long = Zone(id: 9, name: String(repeating: "x", count: 17), x: 0, y: 0)
        #expect(!ZoneCatalog(zones: [long]).hasOnlyValidNames)
    }
}
