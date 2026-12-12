import Foundation
import Testing
@testable import ShatterDemo

@Suite("PathLossModel")
struct PathLossModelTests {
    private let phone = CalibrationProfile.phone

    @Test("default profiles use the documented reference powers and exponent")
    func defaultProfiles() {
        #expect(CalibrationProfile.phone.p0 == -59)
        #expect(CalibrationProfile.esp32.p0 == -64)
        #expect(CalibrationProfile.phone.n == 2.5)
        #expect(CalibrationProfile.esp32.n == CalibrationProfile.minExponent)
    }

    @Test("exponent is clamped to 1.6...4.0")
    func exponentClamped() {
        #expect(CalibrationProfile(p0: -59, n: 0.5).n == 1.6)
        #expect(CalibrationProfile(p0: -59, n: 9).n == 4.0)
        #expect(CalibrationProfile(p0: -59, n: 3).n == 3)
    }

    @Test("RSSI equal to p0 is one metre")
    func rssiAtP0IsOneMetre() {
        #expect(abs(PathLossModel.distance(rssi: -59, profile: phone, maxDistance: 30) - 1) < 1e-9)
    }

    @Test("distance grows monotonically as RSSI drops")
    func monotonic() {
        let distances = stride(from: -50.0, through: -95.0, by: -5.0).map {
            PathLossModel.distance(rssi: $0, profile: phone, maxDistance: 100)
        }
        #expect(zip(distances, distances.dropFirst()).allSatisfy { $0 < $1 })
    }

    @Test("distance is clamped to 0.5 m at the low end and maxDistance at the high end")
    func clamps() {
        #expect(PathLossModel.distance(rssi: 0, profile: phone, maxDistance: 30) == 0.5)
        #expect(PathLossModel.distance(rssi: -120, profile: phone, maxDistance: 12) == 12)
    }

    @Test("sigma grows with distance")
    func sigmaGrowsWithDistance() {
        let near = PathLossModel.sigma(distance: 1, rssiSpread: 2, n: 2.5)
        let far = PathLossModel.sigma(distance: 8, rssiSpread: 2, n: 2.5)
        #expect(far > near)
    }

    @Test("sigma uses a 3 dB floor so a tiny spread is not over-trusted")
    func sigmaFloor() {
        let tiny = PathLossModel.sigma(distance: 4, rssiSpread: 0, n: 2.5)
        let atFloor = PathLossModel.sigma(distance: 4, rssiSpread: 3, n: 2.5)
        let wide = PathLossModel.sigma(distance: 4, rssiSpread: 8, n: 2.5)
        #expect(tiny == atFloor)
        #expect(wide > atFloor)
        #expect(PathLossModel.rssiSigmaFloor == 3)
    }

    @Test("sigma is smaller for a larger exponent at the same distance")
    func sigmaShrinksWithExponent() {
        let low = PathLossModel.sigma(distance: 4, rssiSpread: 4, n: 2)
        let high = PathLossModel.sigma(distance: 4, rssiSpread: 4, n: 3.5)
        #expect(high < low)
    }

    @Test("predicted RSSI at one metre equals p0 plus bias")
    func predictedAtOneMetre() {
        #expect(abs(PathLossModel.predictedRSSI(distance: 1, profile: phone, bias: 0) - -59) < 1e-9)
        #expect(abs(PathLossModel.predictedRSSI(distance: 1, profile: phone, bias: -10) - -69) < 1e-9)
    }

    @Test("predictedRSSI and distance are inverses inside the clamp range", arguments: [0.6, 1.0, 2.5, 7.0, 20.0])
    func roundTrip(distance: Double) {
        let rssi = PathLossModel.predictedRSSI(distance: distance, profile: phone, bias: 0)
        let back = PathLossModel.distance(rssi: rssi, profile: phone, maxDistance: 50)
        #expect(abs(back - distance) < 1e-9)
    }

    @Test("predicted RSSI treats distances below 0.5 m as 0.5 m")
    func predictedFloor() {
        let atFloor = PathLossModel.predictedRSSI(distance: 0.5, profile: phone, bias: 0)
        #expect(PathLossModel.predictedRSSI(distance: 0, profile: phone, bias: 0) == atFloor)
    }
}
