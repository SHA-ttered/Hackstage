import Foundation

/// Saves the Medic's venue layout on this phone (JSON in `UserDefaults`). Anything unreadable or out of range loads as nil,
/// so the app falls back to the standard layout instead of crashing.
enum VenueLayoutStorage {
    static let key = "venueLayout"

    static func load(from defaults: UserDefaults) -> VenueLayout? {
        guard let data = defaults.data(forKey: key),
              let layout = try? JSONDecoder().decode(VenueLayout.self, from: data),
              isUsable(layout) else { return nil }
        return layout
    }

    /// Saves the layout, or forgets it when nil.
    static func save(_ layout: VenueLayout?, to defaults: UserDefaults) {
        guard let layout, let data = try? JSONEncoder().encode(layout) else {
            defaults.removeObject(forKey: key)
            return
        }
        defaults.set(data, forKey: key)
    }

    /// The sides must be finite and within the editor's limits, so the grid size stays sane.
    private static func isUsable(_ layout: VenueLayout) -> Bool {
        let sides = VenueEditor.minSideMetres...VenueEditor.maxSideMetres
        return sides.contains(layout.widthMetres) && sides.contains(layout.lengthMetres)
    }
}
