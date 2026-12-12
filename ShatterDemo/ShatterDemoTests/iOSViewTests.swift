import SwiftUI
import Testing
import UIKit
@testable import ShatterDemo

@MainActor
private func render<V: View>(_ view: V, width: CGFloat = 390, height: CGFloat = 700) -> UIImage? {
    let renderer = ImageRenderer(content: view.frame(width: width, height: height))
    renderer.scale = 1
    return renderer.uiImage
}

@MainActor
private func expectRenders<V: View>(_ view: V, sourceLocation: SourceLocation = #_sourceLocation) {
    let image = render(view)
    #expect(image != nil, "ImageRenderer produced no image", sourceLocation: sourceLocation)
    #expect((image?.size.width ?? 0) > 0, sourceLocation: sourceLocation)
    #expect((image?.size.height ?? 0) > 0, sourceLocation: sourceLocation)
}

@MainActor
private func makeCoordinator() -> AppCoordinator {
    MockRadioData.coordinator(defaults: UserDefaults(suiteName: UUID().uuidString)!)
}

@MainActor
@Suite("iOS views render")
struct IOSViewTests {
    private func rootView(_ coordinator: AppCoordinator) -> some View {
        RootView(engine: ShowTimelineEngine(autoTick: false), bridge: PresentationBridgeService())
            .environmentObject(coordinator)
    }

    // MARK: RootView

    @Test("RootView renders")
    func rootView() {
        expectRenders(rootView(makeCoordinator()))
    }

    @Test("RootView renders for each role", arguments: AppRole.allCases)
    func rootViewPerRole(role: AppRole) {
        let coordinator = makeCoordinator()
        coordinator.select(role: role)
        expectRenders(rootView(coordinator))
        #expect(coordinator.role == role)
    }

    @Test("RootView status pills reflect the services")
    func rootViewPills() {
        let pills = StatusPill.pills(bluetoothOn: true, watchReachable: true, uwbSupported: true)
        #expect(pills.map(\.label) == ["BLE On", "Watch ✓", "UWB Ready"])
        #expect(AppRole.allCases.map(\.title) == ["Attendee", "Steward", "Medic"])
    }

    // MARK: AttendeeView

    @Test("AttendeeView renders and depends on SOS and now-playing presentation")
    func attendeeView() {
        let coordinator = makeCoordinator()
        expectRenders(
            AttendeeView(engine: ShowTimelineEngine(autoTick: false), bridge: PresentationBridgeService())
                .environmentObject(coordinator)
        )
        #expect(SOSPresentation(state: coordinator.sosState).title == "Hold for SOS")
        #expect(NowPlayingPresentation(cue: nil, savedSongIDs: []).title == "No song yet")
    }

    // MARK: PhoneSOSButton

    private static let sosStates: [SOSState] = [
        .idle, .holding(progress: 0.5), .countdown(secondsLeft: 3), .active(sosID: 0xC0FFEE),
    ]

    @Test("PhoneSOSButton renders for each SOS state", arguments: sosStates)
    func phoneSOSButton(state: SOSState) {
        expectRenders(PhoneSOSButton(state: state, onEvent: { _ in }))
        let presentation = SOSPresentation(state: state)
        #expect(!presentation.title.isEmpty)
        #expect(!presentation.subtitle.isEmpty)
    }

    // MARK: StewardView

    @Test("StewardView renders with no packets")
    func stewardEmpty() {
        expectRenders(StewardView(packets: [], zoneName: "Pit B"))
    }

    @Test("StewardView renders relayed packet cards")
    func stewardWithPackets() {
        let packets = [MockRadioData.activePacket, MockRadioData.activePacket.cancelled(at: 4_000)]
        expectRenders(StewardView(packets: packets, zoneName: "Pit B"))
        let cards = packets.map(StewardCardPresentation.init(packet:))
        #expect(cards.map(\.statusText) == ["Active", "Cancelled"])
        #expect(cards.first?.title == "Relayed SOS · hop 1")
    }

    // MARK: Medic

    @Test("MedicView renders with no incidents")
    func medicEmpty() {
        expectRenders(MedicView().environmentObject(makeCoordinator()))
    }

    @Test("MedicView renders with an incident")
    func medicWithIncident() {
        let coordinator = makeCoordinator()
        coordinator.select(role: .medic)
        expectRenders(MedicView().environmentObject(coordinator))
        let p = IncidentPresentation(incident: MockRadioData.sampleIncident)
        #expect(p.title == "SOS #FFEE")
        #expect(p.isAlerting)
    }

    @Test("FloorplanView renders without and with incidents")
    func floorplan() {
        expectRenders(FloorplanView(incidents: []))
        expectRenders(FloorplanView(incidents: [MockRadioData.sampleIncident]))
        let p = IncidentPresentation(incident: MockRadioData.sampleIncident)
        #expect(p.pinX == 0.70)
        #expect(p.pinY == 0.25)
    }

    // MARK: Radar and compass

    @Test("RadarView renders for each proximity level", arguments: ProximityLevel.allCases)
    func radar(level: ProximityLevel) {
        expectRenders(RadarView(level: level))
        #expect(!level.label.isEmpty)
    }

    @Test("UWBCompassView renders with no reading")
    func compassNil() {
        expectRenders(UWBCompassView(reading: nil))
        let p = CompassPresentation(reading: nil)
        #expect(p.distanceText == "—")
        #expect(p.hint == "Sweep phone slowly")
    }

    @Test("UWBCompassView renders with a reading")
    func compassReading() {
        expectRenders(UWBCompassView(reading: MockRadioData.sampleReading))
        let p = CompassPresentation(reading: MockRadioData.sampleReading)
        #expect(p.distanceText == "6.4 m")
        #expect(p.arrowRadians != nil)
        #expect(p.hint == nil)
    }

    @Test("Camera Assistance coaching picks one instruction, most blocking first")
    func coachingPriority() {
        #expect(UWBCoaching.from(lighting: true, horizontal: true, vertical: true, movement: true) == .moreLight)
        #expect(UWBCoaching.from(lighting: false, horizontal: true, vertical: true, movement: false) == .sideToSide)
        #expect(UWBCoaching.from(lighting: false, horizontal: false, vertical: true, movement: true) == .upAndDown)
        #expect(UWBCoaching.from(lighting: false, horizontal: false, vertical: false, movement: true) == .moveAround)
        #expect(UWBCoaching.from(lighting: false, horizontal: false, vertical: false, movement: false) == .moveAround)
    }

    @Test("UWBCompassView shows the coaching text instead of the sweep hint while there is no heading")
    func compassCoaching() {
        let noHeading = UWBReading(distance: 4.2, direction: nil)
        expectRenders(UWBCompassView(reading: noHeading, coaching: .upAndDown))
        expectRenders(FinderReadout(proximity: .warm, reading: noHeading, coaching: .sideToSide, compact: true))
        let p = CompassPresentation(reading: noHeading)
        #expect(UWBCompassView.directionText(p, arrived: false, coaching: .upAndDown) == "Move your phone up and down")
        #expect(UWBCompassView.directionText(p, arrived: false) == "Sweep phone slowly")
    }
}
