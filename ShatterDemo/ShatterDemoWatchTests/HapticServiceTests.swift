import Testing
import WatchKit
@testable import ShatterDemoWatch

@MainActor
@Suite("HapticService")
struct HapticServiceTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let kind: HapticKind
        let enabled: Bool
        let reduced: Bool
        let expected: HapticDelivery
        var testDescription: String { "\(kind) enabled=\(enabled) reduced=\(reduced) -> \(expected)" }
    }

    static let cases: [Case] = {
        let important: Set<HapticKind> = [.notification, .drop]
        var result: [Case] = []
        for kind in [HapticKind.click, .start, .notification, .success, .drop] {
            result.append(Case(kind: kind, enabled: false, reduced: false, expected: .none))
            result.append(Case(kind: kind, enabled: false, reduced: true, expected: .none))
            result.append(Case(kind: kind, enabled: true, reduced: false, expected: .taptic))
            result.append(Case(kind: kind, enabled: true, reduced: true,
                               expected: important.contains(kind) ? .notification : .none))
        }
        return result
    }()

    @Test("delivery depends on the enabled flag and wrist state", arguments: cases)
    func delivery(item: Case) {
        #expect(HapticService.delivery(for: item.kind, enabled: item.enabled,
                                       isLuminanceReduced: item.reduced) == item.expected)
    }

    @Test("haptic kinds map to WatchKit types", arguments: [
        (HapticKind.click, WKHapticType.click),
        (.start, .start),
        (.notification, .notification),
        (.success, .success),
        (.drop, .directionUp),
    ])
    func wkType(kind: HapticKind, expected: WKHapticType) {
        #expect(HapticService.wkType(for: kind) == expected)
    }

    @Test("haptics are enabled by default and wrist-up")
    func defaults() {
        let service = HapticService()
        #expect(service.hapticsEnabled)
        #expect(service.isLuminanceReduced == false)
    }
}
