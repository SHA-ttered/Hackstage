import Foundation
import Testing
@testable import ShatterDemo

private let sq = GridSquare.init(column:row:)

/// 20 x 20 m, Floor (3) in the left 5 columns and Bar (4) in the right 5, rows 0-4.
private func editor() -> VenueEditor {
    VenueEditor(layout: VenueLayout(
        widthMetres: 20, lengthMetres: 20,
        areas: [ZoneArea(zoneID: 3, column: 0, row: 0, columns: 5, rows: 5),
                ZoneArea(zoneID: 4, column: 5, row: 0, columns: 5, rows: 5)]))
}

@Suite("VenueEditor steps")
struct VenueEditorStepTests {
    @Test("starts on the size step and walks size, zones, anchors")
    func steps() {
        var e = editor()
        #expect(e.step == .size)
        e = e.advancing(); #expect(e.step == .zones)
        e = e.advancing(); #expect(e.step == .anchors)
        e = e.advancing(); #expect(e.step == .anchors)
        e = e.goingBack().goingBack().goingBack()
        #expect(e.step == .size)
    }

    @Test("a missing layout starts from the standard one")
    func nilLayout() {
        #expect(VenueEditor(layout: nil).layout == .standard())
    }

    @Test("a stored layout outside the limits is clamped on entry")
    func clampsOnEntry() {
        let e = VenueEditor(layout: VenueLayout(widthMetres: 1, lengthMetres: 900))
        #expect(e.layout.widthMetres == VenueEditor.minSideMetres)
        #expect(e.layout.lengthMetres == VenueEditor.maxSideMetres)
    }
}

@Suite("VenueEditor size")
struct VenueEditorSizeTests {
    @Test("size is clamped to 4...200 m")
    func clamp() {
        let small = editor().settingSize(width: 0, length: -3)
        #expect(small.layout.widthMetres == 4 && small.layout.lengthMetres == 4)
        let big = editor().settingSize(width: 500, length: 201)
        #expect(big.layout.widthMetres == 200 && big.layout.lengthMetres == 200)
    }

    @Test("NaN keeps the old side")
    func nan() {
        let e = editor().settingSize(width: .nan, length: 10)
        #expect(e.layout.widthMetres == 20)
        #expect(e.layout.lengthMetres == 10)
    }

    @Test("shrinking clips an area that sticks out and drops one that is gone")
    func shrinkAreas() {
        let e = editor().settingSize(width: 14, length: 20)   // 7 columns
        #expect(e.layout.areas.count == 2)
        #expect(e.layout.areas[1] == ZoneArea(zoneID: 4, column: 5, row: 0, columns: 2, rows: 5))
        let gone = editor().settingSize(width: 8, length: 20)  // 4 columns: Bar (col 5+) is out
        #expect(gone.layout.areas.map(\.zoneID) == [3])
        #expect(gone.layout.areas[0].columns == 4)
    }

    @Test("shrinking drops anchors outside the grid and keeps the others")
    func shrinkAnchors() {
        let inside = VenueAnchor(kind: .esp32(id: 1), zoneID: 3, square: sq(1, 1))
        let outside = VenueAnchor(kind: .esp32(id: 2), zoneID: 4, square: sq(8, 1))
        var e = editor()
        e = e.placingAnchor(kind: inside.kind, at: inside.square)
        e = e.placingAnchor(kind: outside.kind, at: outside.square)
        let shrunk = e.settingSize(width: 10, length: 20)
        #expect(shrunk.layout.anchors.map(\.kind) == [.esp32(id: 1)])
    }

    @Test("growing keeps everything")
    func grow() {
        let e = editor().settingSize(width: 60, length: 60)
        #expect(e.layout.areas == editor().layout.areas)
    }

    @Test("size line reads 13.5 x 12 m, 42 squares")
    func sizeLine() {
        let e = editor().settingSize(width: 13.5, length: 12)
        #expect(e.sizeLine == "13.5 × 12 m · 42 squares")
        #expect(editor().settingSize(width: 4, length: 4).sizeLine == "4 × 4 m · 4 squares")
        #expect(VenueEditor.sizeLine(for: VenueLayout(widthMetres: 2, lengthMetres: 2)) == "2 × 2 m · 1 square")
    }
}

@Suite("VenueEditor zones")
struct VenueEditorZoneTests {
    @Test("a drag is normalised whatever its direction")
    func normalised() {
        let forward = VenueEditor(layout: VenueLayout(widthMetres: 20, lengthMetres: 20))
            .addingArea(zoneID: 4, from: sq(1, 2), to: sq(3, 3))
        let backward = VenueEditor(layout: VenueLayout(widthMetres: 20, lengthMetres: 20))
            .addingArea(zoneID: 4, from: sq(3, 3), to: sq(1, 2))
        #expect(forward.layout.areas == [ZoneArea(zoneID: 4, column: 1, row: 2, columns: 3, rows: 2)])
        #expect(backward.layout == forward.layout)
    }

    @Test("a single square is a valid area")
    func single() {
        let e = editor().addingArea(zoneID: 1, from: sq(7, 7), to: sq(7, 7))
        #expect(e.layout.areas.last == ZoneArea(zoneID: 1, column: 7, row: 7, columns: 1, rows: 1))
    }

    @Test("a drag past the grid edge is clamped to the grid")
    func clampedToGrid() {
        let e = editor().addingArea(zoneID: 1, from: sq(8, 8), to: sq(40, -5))
        #expect(e.layout.areas.last == ZoneArea(zoneID: 1, column: 8, row: 0, columns: 2, rows: 9))
    }

    @Test("one area per zone: drawing a zone again replaces its rectangle")
    func replaces() {
        let e = editor().addingArea(zoneID: 3, from: sq(0, 6), to: sq(1, 7))
        #expect(e.layout.areas.filter { $0.zoneID == 3 }.count == 1)
        #expect(e.layout.areas.last == ZoneArea(zoneID: 3, column: 0, row: 6, columns: 2, rows: 2))
    }

    @Test("a zone not in the catalog is ignored")
    func unknownZone() {
        #expect(editor().addingArea(zoneID: 99, from: sq(0, 0), to: sq(1, 1)) == editor())
    }

    @Test("removing an area removes only that zone, anchors stay")
    func remove() {
        let e = editor().placingAnchor(kind: .stationPhone, at: sq(1, 1)).removingArea(zoneID: 3)
        #expect(e.layout.areas.map(\.zoneID) == [4])
        #expect(e.layout.anchors.count == 1)
        #expect(editor().removingArea(zoneID: 77) == editor())
    }

    @Test("unused zones are the catalog zones without a rectangle")
    func unused() {
        #expect(editor().zonesWithoutArea.map(\.id) == [1, 2, 5])
    }
}

@Suite("VenueEditor anchors")
struct VenueEditorAnchorTests {
    @Test("an anchor defaults to the zone of its square and a 6 m radius")
    func defaults() {
        let e = editor().placingAnchor(kind: .esp32(id: 1), at: sq(6, 1))
        #expect(e.layout.anchors == [VenueAnchor(kind: .esp32(id: 1), zoneID: 4, square: sq(6, 1))])
        #expect(e.layout.anchors[0].radiusMetres == 6)
    }

    @Test("an explicit zone wins over the zone of the square")
    func explicitZone() {
        let e = editor().placingAnchor(kind: .esp32(id: 2), at: sq(6, 1), zoneID: 3)
        #expect(e.layout.anchors[0].zoneID == 3)
    }

    @Test("a square outside every zone needs an explicit zone")
    func emptySquare() {
        #expect(editor().placingAnchor(kind: .stationPhone, at: sq(8, 8)) == editor())
        let e = editor().placingAnchor(kind: .stationPhone, at: sq(8, 8), zoneID: 4)
        #expect(e.layout.anchors.count == 1)
    }

    @Test("squares outside the grid and ESP32 ids outside 1 to 3 are ignored")
    func invalid() {
        #expect(editor().placingAnchor(kind: .stationPhone, at: sq(-1, 0)) == editor())
        #expect(editor().placingAnchor(kind: .stationPhone, at: sq(10, 0)) == editor())
        #expect(editor().placingAnchor(kind: .esp32(id: 4), at: sq(1, 1)) == editor())
        #expect(editor().placingAnchor(kind: .esp32(id: 0), at: sq(1, 1)) == editor())
    }

    @Test("placing an ESP32 id again moves it")
    func movesEsp32() {
        let e = editor().placingAnchor(kind: .esp32(id: 1), at: sq(1, 1)).placingAnchor(kind: .esp32(id: 1), at: sq(7, 2))
        #expect(e.layout.anchors.map(\.square) == [sq(7, 2)])
    }

    @Test("a square holds one anchor: placing replaces it; station phones can be several")
    func onePerSquare() {
        var e = editor().placingAnchor(kind: .esp32(id: 1), at: sq(1, 1)).placingAnchor(kind: .stationPhone, at: sq(1, 1))
        #expect(e.layout.anchors.map(\.kind) == [.stationPhone])
        e = e.placingAnchor(kind: .stationPhone, at: sq(2, 2))
        #expect(e.layout.anchors.count == 2)
    }

    @Test("radius is clamped to 2...15 m")
    func radius() {
        let e = editor().placingAnchor(kind: .esp32(id: 1), at: sq(1, 1))
        #expect(e.settingRadius(40, forAnchorAt: sq(1, 1)).layout.anchors[0].radiusMetres == 15)
        #expect(e.settingRadius(0, forAnchorAt: sq(1, 1)).layout.anchors[0].radiusMetres == 2)
        #expect(e.settingRadius(9, forAnchorAt: sq(1, 1)).layout.anchors[0].radiusMetres == 9)
        #expect(e.settingRadius(9, forAnchorAt: sq(4, 4)) == e)
    }

    @Test("an anchor's zone can be changed")
    func changeZone() {
        let e = editor().placingAnchor(kind: .esp32(id: 1), at: sq(1, 1)).settingZone(4, forAnchorAt: sq(1, 1))
        #expect(e.layout.anchors[0].zoneID == 4)
        #expect(e.settingZone(99, forAnchorAt: sq(1, 1)) == e)
    }

    @Test("removing an anchor leaves areas alone")
    func remove() {
        let e = editor().placingAnchor(kind: .esp32(id: 1), at: sq(1, 1)).removingAnchor(at: sq(1, 1))
        #expect(e.layout.anchors.isEmpty)
        #expect(e.layout.areas.count == 2)
    }

    @Test("ESP32 ids still free")
    func freeIDs() {
        let e = editor().placingAnchor(kind: .esp32(id: 2), at: sq(1, 1))
        #expect(e.freeESP32IDs == [1, 3])
    }

    @Test("editing never changes the original editor")
    func immutable() {
        let original = editor()
        _ = original.placingAnchor(kind: .esp32(id: 1), at: sq(1, 1)).settingSize(width: 8, length: 8)
        #expect(original == editor())
    }
}

@Suite("VenueEditor summary")
struct VenueEditorSummaryTests {
    @Test("summary has size line, coverage and warnings, and never blocks")
    func summary() {
        let e = editor().placingAnchor(kind: .esp32(id: 1), at: sq(1, 1), zoneID: 4)
        let s = e.summary()
        #expect(s.sizeLine == "20 × 20 m · 100 squares")
        #expect(s.coverageLabel == e.layout.coverageLabel)
        #expect(s.warnings.contains("Anchor 1 is set to Bar but sits in Floor"))
        #expect(s.warnings.contains("Pit A has no anchor") == false)
        #expect(s.canFinish)
    }

    @Test("an empty layout can still be finished")
    func empty() {
        let s = VenueEditor(layout: VenueLayout(widthMetres: 10, lengthMetres: 10)).summary()
        #expect(s.canFinish)
        #expect(s.coverageLabel == "Venue 0% covered")
    }

    @Test("accessibility text joins coverage and warnings")
    func spoken() {
        let s = editor().summary()
        #expect(s.spokenText.contains("Venue 0% covered"))
        #expect(s.spokenText.contains("Floor has no anchor"))
    }
}
