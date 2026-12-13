import SwiftUI
import Testing
import UIKit
@testable import ShatterDemo

@MainActor
private func rendersImage<V: View>(_ view: V) -> Bool {
    let renderer = ImageRenderer(content: view.frame(width: 390, height: 844))
    renderer.scale = 1
    guard let image = renderer.uiImage else { return false }
    return image.size.width > 0 && image.size.height > 0
}

@MainActor
private func makeCoordinator() -> AppCoordinator {
    MockRadioData.coordinator(defaults: UserDefaults(suiteName: UUID().uuidString)!)
}

/// One direct SOS report, as the Medic scanner would publish it.
private let sampleReport = PacketReport(packet: MockRadioData.activePacket, via: .direct, rssi: -60, receivedAt: MockRadioData.sampleTime)

@Suite("AppEdition build flag")
struct AppEditionTests {
    @Test("SHATTER_APP values map to editions, case-insensitive", arguments: [
        ("MEDIC", AppEdition.medic), ("medic", .medic), (" User ", .user), ("USER", .user), ("DEMO", .demo),
    ])
    func parsesFlag(flag: String, edition: AppEdition) {
        #expect(AppEdition(flag: flag) == edition)
    }

    @Test("Missing, empty, unexpanded or unknown flags fall back to the demo build",
          arguments: [nil, "", "$(SHATTER_APP)", "medics", "attendee"] as [String?])
    func fallsBackToDemo(flag: String?) {
        #expect(AppEdition(flag: flag) == .demo)
    }

    @Test("Medic and User apps run one role; the demo build lets you switch")
    func fixedRoles() {
        #expect(AppEdition.demo.fixedRole == nil)
        #expect(AppEdition.medic.fixedRole == .medic)
        #expect(AppEdition.user.fixedRole == .attendee)
    }

    @Test("The app reads its edition from the SHATTER_APP build flag (any value, so a local MEDIC/USER build still passes)")
    func currentEditionFollowsFlag() {
        let flag = Bundle.main.object(forInfoDictionaryKey: AppEdition.infoKey) as? String
        #expect(AppEdition.current == AppEdition(flag: flag))
    }
}

@MainActor
@Suite("Two-app screens render")
struct TwoAppsViewTests {
    @Test("RootView renders as each app", arguments: AppEdition.allCases)
    func rootViewPerEdition(edition: AppEdition) {
        let coordinator = makeCoordinator()
        if let role = edition.fixedRole { coordinator.select(role: role) }
        let view = RootView(engine: ShowTimelineEngine(autoTick: false), bridge: PresentationBridgeService(), edition: edition)
            .environmentObject(coordinator)
        #expect(rendersImage(view))
    }

    @Test("Medic list renders empty and with an SOS")
    func medicList() {
        let empty = makeCoordinator()
        #expect(rendersImage(NavigationStack { MedicView() }.environmentObject(empty)))
        let coordinator = makeCoordinator()
        coordinator.select(role: .medic)
        coordinator.scanner.onReport?(sampleReport)
        #expect(rendersImage(NavigationStack { MedicView() }.environmentObject(coordinator)))
    }

    @Test("Medic SOS page renders while finding, with UWB, and for an unknown SOS", arguments: [false, true])
    func medicSOSPage(withUWB: Bool) {
        let coordinator = makeCoordinator()
        coordinator.select(role: .medic)
        coordinator.scanner.onReport?(sampleReport)
        let sosID = sampleReport.packet.sosID
        // Find already running for this SOS, as the page's own `.task` would leave it.
        coordinator.startFind(sosID: sosID)
        if withUWB { coordinator.uwb.onUpdate?(MockRadioData.sampleReading) }
        #expect(rendersImage(MedicSOSView(sosID: sosID).environmentObject(coordinator)))
        #expect(rendersImage(MedicSOSView(sosID: 0xDEAD).environmentObject(coordinator)))
    }

    @Test("Medic summary line")
    func summary() {
        #expect(MedicView.summary(activeCount: 0) == "No emergencies")
        #expect(MedicView.summary(activeCount: 1) == "1 person needs help")
        #expect(MedicView.summary(activeCount: 3) == "3 people need help")
    }

    @Test("User SOS page: distance to the medic in plain words")
    func distanceText() {
        #expect(SOSScreenOverlay.distanceText(nil) == nil)
        #expect(SOSScreenOverlay.distanceText(.nan) == nil)
        #expect(SOSScreenOverlay.distanceText(0.6) == "Here")
        #expect(SOSScreenOverlay.distanceText(2.6) == "About 3 m")
        #expect(SOSScreenOverlay.distanceText(8.2) == "About 8 m")
    }

    @Test("User SOS page renders waiting, medic close and ranging")
    func userSOSPage() {
        let states: [(Bool, Float?, Bool)] = [(false, nil, false), (true, nil, false), (false, 3.2, true)]
        for (nearby, distance, ranging) in states {
            let overlay = SOSScreenOverlay(
                state: .active(sosID: 7), buttonFrame: CGRect(x: 97, y: 300, width: 196, height: 196),
                medicIsNearby: nearby, medicDistance: distance, isRangingWithMedic: ranging,
                onEvent: { _ in }, onMedicNearbyTapped: {}
            )
            #expect(rendersImage(overlay))
        }
    }
}
