import Foundation

/// "Right next to a listener": needs no calibration. In the hall a listener within ~1 m hears the SOS at
/// −30…−50 dBm, while from ~2 m on it stays below −60 (measured 2026-12-12), so a reading of
/// `strongDBm` or stronger pins the SOS to that listener whatever the room does to ranging.
enum ProximityLocator {
    static let strongDBm = -55.0
    /// The dot is drawn this far from the listener, towards the room's middle (people stand in front of it).
    static let offsetMetres = 1.0
    static let radiusMetres = 1.5

    /// The strongest fixed listener (anchor or steward) at `strongDBm` or above, or nil.
    /// The drone is ignored: it moves, so being next to it says nothing about a fixed place.
    static func estimate(
        sosID: UInt32, observations: [RangeObservation], geometry: VenueGeometry, now: Date
    ) -> LocationEstimate? {
        let strongest = observations
            .filter { $0.listener.kind != .drone && $0.rssi >= strongDBm }
            .max { $0.rssi < $1.rssi }
        guard let strongest else { return nil }
        let listener = ListenerRef(kind: strongest.listener.kind, id: strongest.listener.id)
        return LocationEstimate(
            sosID: sosID, center: geometry.clamped(nudgedInwards(strongest.position, geometry: geometry)),
            radius: radiusMetres, method: .nextTo, contributors: [listener], residualRMS: 0, computedAt: now
        )
    }

    private static func nudgedInwards(_ point: Point2D, geometry: VenueGeometry) -> Point2D {
        let middle = Point2D(x: geometry.width / 2, y: geometry.height / 2)
        let length = point.distance(to: middle)
        guard length > offsetMetres else { return middle }
        return Point2D(
            x: point.x + (middle.x - point.x) / length * offsetMetres,
            y: point.y + (middle.y - point.y) / length * offsetMetres
        )
    }
}
