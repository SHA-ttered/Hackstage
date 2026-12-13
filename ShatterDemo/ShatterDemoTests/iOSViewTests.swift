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
        #expect(AppRole.allCases.map(\.title) == ["Attendee", "Station", "Medic"])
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

    // MARK: StationView

    @Test("StationView renders without an area, and with one and a relayed SOS")
    func stationView() {
        let coordinator = makeCoordinator()
        expectRenders(StationView().environmentObject(coordinator))
        coordinator.setStationZone(4)
        coordinator.relay.onRelay?(MockRadioData.activePacket)
        expectRenders(StationView().environmentObject(coordinator))
    }

    @Test("Attendee screens render: name entry, SOS screen with a zone line, Friends, area picker")
    func attendeeZoneScreens() {
        let coordinator = makeCoordinator()
        let engine = ShowTimelineEngine(autoTick: false)
        let bridge = PresentationBridgeService()
        expectRenders(AttendeeView(engine: engine, bridge: bridge).environmentObject(coordinator))
        expectRenders(NameEntryView(initial: "ana") { _ in })
        coordinator.set(userName: UserName("ANAA")!)
        coordinator.roam(to: 4)
        expectRenders(AttendeeView(engine: engine, bridge: bridge).environmentObject(coordinator))
        expectRenders(NavigationStack { FriendsView() }.environmentObject(coordinator))
        expectRenders(StationAreaPicker { _ in })
    }

    @Test("the attendee's zone lines follow the own check-in")
    func ownLocationLines() {
        let coordinator = makeCoordinator()
        #expect(coordinator.ownLocation.attendeeLine == "Finding your area…")
        coordinator.set(userName: UserName("ANAA")!)
        coordinator.roam(to: 4)
        #expect(coordinator.ownLocation.attendeeLine == "You're at the Bar")
        #expect(coordinator.ownLocation.sosLine == "SOS sent · Bar")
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

    // MARK: Compass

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
        expectRenders(UWBCompassView(reading: noHeading, compact: true, coaching: .sideToSide, showsFootnote: false))
        let p = CompassPresentation(reading: noHeading)
        #expect(UWBCompassView.directionText(p, arrived: false, coaching: .upAndDown) == "Move your phone up and down")
        #expect(UWBCompassView.directionText(p, arrived: false) == "Sweep phone slowly")
    }

    // MARK: Medic zone check-ins

    private func medicCoordinatorWithNamedSOS() -> AppCoordinator {
        let coordinator = makeCoordinator()
        coordinator.select(role: .medic)
        coordinator.scanner.onReport?(PacketReport(
            packet: MockRadioData.activePacket, via: .direct, rssi: -70, receivedAt: Date()
        ))
        let name = UserName("ANAA")!
        coordinator.link(sos: MockRadioData.activePacket.sosID, to: name)
        coordinator.ingest(checkIn: CheckIn(name: name, zoneID: 4, time: Date()))
        coordinator.stationHeard(zoneID: 4)
        return coordinator
    }

    @Test("Medic list and SOS page render with a named person, before and with UWB", arguments: [false, true])
    func medicNamed(withUWB: Bool) {
        let coordinator = medicCoordinatorWithNamedSOS()
        let sosID = MockRadioData.activePacket.sosID
        coordinator.startFind(sosID: sosID)
        expectRenders(NavigationStack { MedicView() }.environmentObject(coordinator))
        expectRenders(MedicSOSView(sosID: sosID).environmentObject(coordinator))
        if withUWB { coordinator.uwb.onUpdate?(MockRadioData.sampleReading) }
        expectRenders(MedicSOSView(sosID: sosID).environmentObject(coordinator))
    }

    @Test("ZoneCard renders full and compact, known and unknown zone, with and without a layout")
    func zoneCard() {
        let sos = MockRadioData.sampleIncident
        let checkIn = CheckIn(name: UserName("ANAA")!, zoneID: 4, time: Date())
        for compact in [false, true] {
            expectRenders(ZoneCard(incident: sos, checkIn: checkIn, layout: .standard(), compact: compact))
            expectRenders(ZoneCard(incident: sos, checkIn: nil, layout: VenueLayout(widthMetres: 0, lengthMetres: 0), compact: compact))
            expectRenders(ZoneCard(incident: sos, checkIn: CheckIn(name: UserName("ANAA")!, zoneID: 99, time: Date()), layout: .standard(), compact: compact))
        }
    }

    @Test("ZoneMapView renders and describes the map without colour alone")
    func zoneMap() {
        let layout = VenueLayout.standard()
        expectRenders(ZoneMapView(layout: layout, highlightedZoneID: 4, counts: [4: 2]))
        expectRenders(ZoneMapView(layout: VenueLayout(widthMetres: 0, lengthMetres: 0)))
        let label = ZoneMapView.accessibilityLabel(layout: layout, catalog: .standard, highlightedZoneID: 4, counts: [4: 2, 5: 1])
        #expect(label.contains("Bar, 2 people"))
        #expect(label.contains("Exit, 1 person"))
        #expect(label.hasSuffix("Selected: Bar"))
        #expect(ZoneMapView.aspectRatio(VenueLayout(widthMetres: 0, lengthMetres: 0)) == 1.4)
    }

    @Test("Venue overview and Stations render empty and filled")
    func venueOverviewAndStations() {
        let empty = makeCoordinator()
        expectRenders(MedicVenueOverview(layout: empty.displayLayout, store: empty.checkIns, heartbeats: [:]))
        expectRenders(StationsPanel(heartbeats: [:], expectedZoneIDs: [], store: empty.checkIns))
        let coordinator = medicCoordinatorWithNamedSOS()
        let anchored = VenueLayout.standard()
            .adding(VenueAnchor(kind: .esp32(id: 1), zoneID: 4, square: GridSquare(column: 1, row: 1)))
            .adding(VenueAnchor(kind: .stationPhone, zoneID: 3, square: GridSquare(column: 5, row: 5)))
        expectRenders(MedicVenueOverview(
            layout: anchored, store: coordinator.checkIns, heartbeats: [4: Date()], sosZoneIDs: [4]
        ))
        expectRenders(StationsPanel(heartbeats: coordinator.stationHeartbeats, expectedZoneIDs: [3], store: coordinator.checkIns))
    }

    @Test("Medic menu sheets render in the MEDIC edition shell")
    func medicEdition() {
        let coordinator = medicCoordinatorWithNamedSOS()
        expectRenders(RootView(engine: ShowTimelineEngine(autoTick: false), bridge: PresentationBridgeService(), edition: .medic)
            .environmentObject(coordinator))
    }
}
