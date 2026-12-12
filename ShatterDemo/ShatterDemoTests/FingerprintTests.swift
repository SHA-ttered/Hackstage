import Foundation
import Testing
@testable import ShatterDemo

private let t0 = Date(timeIntervalSince1970: 7_000)
private let a1 = ListenerRef(kind: .anchor, id: 1)
private let a2 = ListenerRef(kind: .anchor, id: 2)
private let steward3 = ListenerRef(kind: .steward, id: 3)

/// The hall walk of 2026-12-12: A1 - A2 at 0/25/50/75/100 % of the way from A1 to A2.
private let hallX = AxisCalibration(
    positive: a1, negatives: [a2],
    start: Point2D(x: 2.5, y: 1), end: Point2D(x: 10.5, y: 1),
    stops: [
        .init(fraction: 0, difference: 14), .init(fraction: 0.25, difference: 4), .init(fraction: 0.5, difference: -3),
        .init(fraction: 0.75, difference: -7), .init(fraction: 1, difference: -11),
    ]
)!

private func observation(_ listener: ListenerRef, rssi: Double, spread: Double = 0) -> RangeObservation {
    RangeObservation(
        position: Point2D(x: 0, y: 0), rssi: rssi, rssiSpread: spread, profile: .esp32, listener: listener
    )
}

@Suite("AxisCalibration")
struct AxisCalibrationTests {
    @Test("a difference measured at a stop maps back to that stop's fraction")
    func exactStops() {
        #expect(hallX.fraction(forDifference: 14)?.value == 0)
        #expect(hallX.fraction(forDifference: -3)?.value == 0.5)
        #expect(hallX.fraction(forDifference: -11)?.value == 1)
    }

    @Test("between two stops the fraction is interpolated linearly")
    func interpolates() {
        let value = try! #require(hallX.fraction(forDifference: 9)?.value)
        #expect(abs(value - 0.125) < 1e-9)
    }

    @Test("differences beyond the ends clamp to 0 and 1")
    func clamps() {
        #expect(hallX.fraction(forDifference: 25)?.value == 0)
        #expect(hallX.fraction(forDifference: -30)?.value == 1)
    }

    @Test("uncertainty is the noise over the local slope: steep near A1, flat near A2")
    func sigma() {
        let nearA1 = try! #require(hallX.fraction(forDifference: 9, noiseDB: 3)?.sigma)
        #expect(abs(nearA1 - 3.0 / 40) < 1e-9)       // 10 dB per 0.25
        let nearA2 = try! #require(hallX.fraction(forDifference: -9, noiseDB: 3)?.sigma)
        #expect(abs(nearA2 - 3.0 / 16) < 1e-9)       // 4 dB per 0.25
    }

    @Test("uncertainty stays within 5 % ... 50 % of the axis")
    func sigmaClamped() {
        #expect(hallX.fraction(forDifference: 9, noiseDB: 0.01)?.sigma == AxisCalibration.minSigma)
        #expect(hallX.fraction(forDifference: -9, noiseDB: 30)?.sigma == AxisCalibration.maxSigma)
    }

    @Test("stops must change in one direction only and there must be at least two")
    func validation() {
        let zigzag: [AxisCalibration.Stop] = [.init(fraction: 0, difference: 10), .init(fraction: 0.5, difference: 2), .init(fraction: 1, difference: 6)]
        #expect(AxisCalibration(positive: a1, negatives: [a2], start: .init(x: 0, y: 0), end: .init(x: 1, y: 0), stops: zigzag) == nil)
        #expect(AxisCalibration(positive: a1, negatives: [a2], start: .init(x: 0, y: 0), end: .init(x: 1, y: 0), stops: [.init(fraction: 0, difference: 3)]) == nil)
        #expect(AxisCalibration(positive: a1, negatives: [], start: .init(x: 0, y: 0), end: .init(x: 1, y: 0), stops: Array(hallX.stops)) == nil)
    }

    @Test("stops given out of order are sorted by fraction")
    func sorted() {
        let shuffled = AxisCalibration(positive: a1, negatives: [a2], start: hallX.start, end: hallX.end, stops: hallX.stops.reversed())
        #expect(shuffled == hallX)
    }

    @Test("the difference is the positive listener minus the mean of the negatives; nil when one is missing")
    func difference() {
        let y = AxisCalibration(
            positive: steward3, negatives: [a1, a2], start: .init(x: 6.5, y: 1), end: .init(x: 6.5, y: 10),
            stops: [.init(fraction: 0, difference: -10), .init(fraction: 1, difference: 10)]
        )!
        #expect(y.difference(in: [steward3: -60, a1: -70, a2: -74]) == 12)
        #expect(y.difference(in: [steward3: -60, a1: -70]) == nil)
    }
}

@Suite("FingerprintLocator")
struct FingerprintLocatorTests {
    private let geometry = VenueGeometry(width: 13, height: 12)

    @Test("x axis only: the dot sits at the fraction along A1 -> A2, mid-room across, in a tall ellipse")
    func xOnly() {
        let calibration = FingerprintCalibration(x: hallX, y: nil)
        let estimate = try! #require(FingerprintLocator.estimate(
            sosID: 7, observations: [observation(a1, rssi: -68), observation(a2, rssi: -72)],
            calibration: calibration, geometry: geometry, now: t0
        ))
        #expect(abs(estimate.center.x - 4.5) < 1e-9)          // 25 % of 2.5 ... 10.5
        #expect(estimate.center.y == 6)                        // unknown across: middle of the room
        let spread = try! #require(estimate.spread)
        #expect(spread.x == FingerprintLocator.minSpreadMetres) // sigma 0.075 of an 8 m axis = 0.6 m, floored to 1 m
        #expect(spread.y == 6)                                 // half the room height
        #expect(estimate.radius == 6)
        #expect(estimate.method == .fingerprint)
        #expect(Set(estimate.contributors) == [a1, a2])
    }

    @Test("the spread along the axis never drops below 1 m")
    func spreadFloor() {
        let wide = AxisCalibration(
            positive: a1, negatives: [a2], start: .init(x: 0, y: 1), end: .init(x: 13, y: 1),
            stops: [.init(fraction: 0, difference: 100), .init(fraction: 1, difference: -100)]
        )!
        let estimate = FingerprintLocator.estimate(
            sosID: 7, observations: [observation(a1, rssi: -60), observation(a2, rssi: -60)],
            calibration: FingerprintCalibration(x: wide, y: nil), geometry: geometry, now: t0
        )
        #expect(estimate?.spread?.x == FingerprintLocator.minSpreadMetres)
    }

    @Test("with the steward axis too, the dot moves across the room and the ellipse tightens")
    func xAndY() {
        let y = AxisCalibration(
            positive: steward3, negatives: [a1, a2], start: .init(x: 6.5, y: 1), end: .init(x: 6.5, y: 10),
            stops: [.init(fraction: 0, difference: -12), .init(fraction: 1, difference: 12)]
        )!
        let estimate = try! #require(FingerprintLocator.estimate(
            sosID: 7,
            observations: [observation(a1, rssi: -68), observation(a2, rssi: -72), observation(steward3, rssi: -70)],
            calibration: FingerprintCalibration(x: hallX, y: y), geometry: geometry, now: t0
        ))
        // y difference = -70 - (-70) = 0 -> 50 % of 1 ... 10 -> +4.5 m from the A1-A2 line
        #expect(abs(estimate.center.x - 4.5) < 1e-9)
        #expect(abs(estimate.center.y - 5.5) < 1e-9)
        #expect(try! #require(estimate.spread).y < 6)
        #expect(Set(estimate.contributors) == [a1, a2, steward3])
    }

    @Test("the steward axis is skipped when the steward does not hear the SOS")
    func yMissing() {
        let y = AxisCalibration(
            positive: steward3, negatives: [a1, a2], start: .init(x: 6.5, y: 1), end: .init(x: 6.5, y: 10),
            stops: [.init(fraction: 0, difference: -12), .init(fraction: 1, difference: 12)]
        )!
        let estimate = FingerprintLocator.estimate(
            sosID: 7, observations: [observation(a1, rssi: -68), observation(a2, rssi: -72)],
            calibration: FingerprintCalibration(x: hallX, y: y), geometry: geometry, now: t0
        )
        #expect(estimate?.center.y == 6)
    }

    @Test("no estimate without both x-axis listeners (the caller falls back to trilateration)")
    func missingAnchor() {
        #expect(FingerprintLocator.estimate(
            sosID: 7, observations: [observation(a1, rssi: -68)],
            calibration: FingerprintCalibration(x: hallX, y: nil), geometry: geometry, now: t0
        ) == nil)
    }

    @Test("the hall calibration from the 2026-12-12 walk is built in")
    func hallDefault() {
        #expect(FingerprintCalibration.hall.x.stops.map(\.difference) == [14, 4, -3, -7, -11])
        #expect(FingerprintCalibration.hall.x.positive == a1)
        #expect(FingerprintCalibration.hall.y == nil)
    }
}

@Suite("VenueConfig.hall")
struct HallVenueTests {
    @Test("half of the hall, two ESP32 anchors 10 m apart on one wall, the app's active layout")
    func layout() {
        let hall = VenueConfig.hall
        #expect(hall.geometry == VenueGeometry(width: 13, height: 12))
        #expect(hall.anchors.map(\.id) == [1, 2])
        #expect(hall.anchors[0].position.distance(to: hall.anchors[1].position) == 10)
        #expect(VenueConfig.active == hall)
    }

    @Test("the hall calibration axis lies inside the hall, 1 m in from each anchor")
    func axisInside() {
        let axis = FingerprintCalibration.hall.x
        let hall = VenueConfig.hall
        #expect(axis.start.distance(to: hall.anchors[0].position) == 1)
        #expect(axis.end.distance(to: hall.anchors[1].position) == 1)
    }
}

@MainActor
@Suite("AppCoordinator fingerprint")
struct AppCoordinatorFingerprintTests {
    private func record(_ id: UInt8, rssi: Int8) -> ObservationRecord {
        ObservationRecord(sosID: 0, listenerKind: .anchor, listenerID: id, rssi: rssi, rssiSpread: 0, sampleCount: 20, ageDeciseconds: 0)
    }

    private func medic(calibration: FingerprintCalibration?) -> (AppCoordinator, MockNodeListener, MockScanner) {
        let nodes = MockNodeListener()
        let scanner = MockScanner()
        let coordinator = AppCoordinator(
            beacon: MockBeacon(), relay: MockRelay(), scanner: scanner, uwb: MockUWB(), watch: MockWatchSync(),
            notifier: MockNotifier(), nodes: nodes, venue: .hall, calibration: calibration,
            defaults: UserDefaults(suiteName: UUID().uuidString)!
        )
        coordinator.select(role: .medic)
        let packet = SOSPacket(sosID: 9, status: .active, timestamp: SOSPacket.timestamp(for: Date()), originZone: 3)
        scanner.onReport?(PacketReport(packet: packet, via: .direct, rssi: -70, receivedAt: Date()))
        return (coordinator, nodes, scanner)
    }

    @Test("with a calibration, two anchors are located by fingerprint")
    func usesFingerprint() {
        let (coordinator, nodes, _) = medic(calibration: .hall)
        nodes.onRecord?(record(1, rssi: -68))
        nodes.onRecord?(record(2, rssi: -72))
        #expect(coordinator.location?.estimate?.method == .fingerprint)
        #expect(coordinator.calibration == .hall)
    }

    @Test("without a calibration it falls back to trilateration")
    func fallsBack() {
        let (coordinator, nodes, _) = medic(calibration: nil)
        nodes.onRecord?(record(1, rssi: -68))
        nodes.onRecord?(record(2, rssi: -72))
        #expect(coordinator.location?.estimate?.method == .twoPoint)
    }
}
