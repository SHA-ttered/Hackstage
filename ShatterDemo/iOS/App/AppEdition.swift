import Foundation

/// Which iPhone app this build is, set by the `SHATTER_APP` build setting (Signing.xcconfig /
/// LocalSigning.xcconfig) and read at launch from the Info.plist key `ShatterApp`.
enum AppEdition: String, CaseIterable, Sendable {
    /// All three roles in tabs (Attendee, Station, Medic), with the demo menus (the hackathon demo build).
    case demo
    /// The Medic app only: SOS list, then one page per SOS.
    case medic
    /// The attendee app only: the SOS button, without technical details.
    case user

    static let infoKey = "ShatterApp"

    /// The edition of this build; `.demo` when the key is missing or unknown.
    static let current = AppEdition(flag: Bundle.main.object(forInfoDictionaryKey: infoKey) as? String)

    /// "MEDIC" / "medic" → `.medic`, "USER" → `.user`; anything else (nil, "", "DEMO", a typo) → `.demo`.
    init(flag: String?) {
        let value = flag?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        self = AppEdition(rawValue: value) ?? .demo
    }

    /// The only role this app runs as, or nil when the user can switch roles (demo).
    var fixedRole: AppRole? {
        switch self {
        case .demo: nil
        case .medic: .medic
        case .user: .attendee
        }
    }
}
