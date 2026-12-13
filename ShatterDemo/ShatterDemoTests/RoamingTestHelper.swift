@testable import ShatterDemo

extension AppCoordinator {
    /// Test stand-in for the radio layer's roaming result: the phone is now in `zone`,
    /// so the SOS origin zone follows and the own name checks in there.
    func roam(to zone: UInt8) {
        select(zone: zone)
        checkInOwn(zoneID: zone)
    }
}
