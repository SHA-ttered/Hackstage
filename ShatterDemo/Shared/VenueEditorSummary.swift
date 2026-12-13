import Foundation

extension VenueEditor {
    /// What the Done step shows. It never blocks saving: problems are warnings only.
    struct Summary: Equatable, Sendable {
        let sizeLine: String
        let coverageLabel: String
        let warnings: [String]
        let canFinish = true

        /// One sentence per line for VoiceOver.
        var spokenText: String {
            ([sizeLine, coverageLabel] + warnings).joined(separator: ". ")
        }
    }

    func summary() -> Summary {
        Summary(sizeLine: sizeLine, coverageLabel: layout.coverageLabel, warnings: layout.warnings(catalog: catalog))
    }

    /// "13.5 × 12 m · 42 squares".
    var sizeLine: String { Self.sizeLine(for: layout) }

    static func sizeLine(for layout: VenueLayout) -> String {
        let squares = layout.columns * layout.rows
        return "\(metresText(layout.widthMetres)) × \(metresText(layout.lengthMetres)) m · \(squares) \(squares == 1 ? "square" : "squares")"
    }

    /// 12 → "12", 13.5 → "13.5".
    static func metresText(_ metres: Double) -> String {
        String(format: "%g", metres)
    }
}
