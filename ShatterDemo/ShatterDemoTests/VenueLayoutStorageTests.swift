import Foundation
import Testing
@testable import ShatterDemo

private func defaults() -> UserDefaults { UserDefaults(suiteName: UUID().uuidString)! }

private let sample = VenueLayout(
    widthMetres: 13.5, lengthMetres: 12,
    areas: [ZoneArea(zoneID: 4, column: 0, row: 1, columns: 3, rows: 2)],
    anchors: [VenueAnchor(kind: .esp32(id: 2), zoneID: 4, square: GridSquare(column: 1, row: 1), radiusMetres: 8),
              VenueAnchor(kind: .stationPhone, zoneID: 4, square: GridSquare(column: 0, row: 2))])

@Suite("VenueLayoutStorage")
struct VenueLayoutStorageTests {
    @Test("round-trips a layout")
    func roundTrip() {
        let d = defaults()
        VenueLayoutStorage.save(sample, to: d)
        #expect(VenueLayoutStorage.load(from: d) == sample)
    }

    @Test("nothing stored loads nil")
    func empty() {
        #expect(VenueLayoutStorage.load(from: defaults()) == nil)
    }

    @Test("saving nil clears the stored layout")
    func clear() {
        let d = defaults()
        VenueLayoutStorage.save(sample, to: d)
        VenueLayoutStorage.save(nil, to: d)
        #expect(VenueLayoutStorage.load(from: d) == nil)
        #expect(d.object(forKey: VenueLayoutStorage.key) == nil)
    }

    @Test("corrupt data loads nil", arguments: ["not json", "{}", "{\"widthMetres\":1}", ""])
    func corrupt(text: String) {
        let d = defaults()
        d.set(Data(text.utf8), forKey: VenueLayoutStorage.key)
        #expect(VenueLayoutStorage.load(from: d) == nil)
    }

    @Test("wrong type stored loads nil")
    func wrongType() {
        let d = defaults()
        d.set("text", forKey: VenueLayoutStorage.key)
        #expect(VenueLayoutStorage.load(from: d) == nil)
    }

    @Test("a layout with an absurd size is ignored")
    func absurd() throws {
        let d = defaults()
        let huge = VenueLayout(widthMetres: 1e30, lengthMetres: 10)
        d.set(try JSONEncoder().encode(huge), forKey: VenueLayoutStorage.key)
        #expect(VenueLayoutStorage.load(from: d) == nil)
        let tiny = VenueLayout(widthMetres: 1, lengthMetres: 10)
        d.set(try JSONEncoder().encode(tiny), forKey: VenueLayoutStorage.key)
        #expect(VenueLayoutStorage.load(from: d) == nil)
    }
}

@MainActor
@Suite("AppCoordinator venue layout persistence")
struct CoordinatorVenueStorageTests {
    @Test("setVenueLayout saves and a new coordinator loads it")
    func saveAndLoad() {
        let d = defaults()
        MockRadioData.coordinator(defaults: d).setVenueLayout(sample)
        #expect(MockRadioData.coordinator(defaults: d).venueLayout == sample)
    }

    @Test("corrupt stored data falls back to nil and the standard layout")
    func corrupt() {
        let d = defaults()
        d.set(Data("garbage".utf8), forKey: VenueLayoutStorage.key)
        let c = MockRadioData.coordinator(defaults: d)
        #expect(c.venueLayout == nil)
        #expect(c.displayLayout == .standard())
    }

    @Test("setVenueLayout(nil) forgets the layout")
    func forget() {
        let d = defaults()
        let c = MockRadioData.coordinator(defaults: d)
        c.setVenueLayout(sample)
        c.setVenueLayout(nil)
        #expect(MockRadioData.coordinator(defaults: d).venueLayout == nil)
    }

    @Test("Demo Reset keeps the layout")
    func resetKeeps() {
        let d = defaults()
        let c = MockRadioData.coordinator(defaults: d)
        c.setVenueLayout(sample)
        c.demoReset()
        #expect(c.venueLayout == sample)
        #expect(MockRadioData.coordinator(defaults: d).venueLayout == sample)
    }
}
