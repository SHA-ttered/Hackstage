import SwiftUI
import Testing
import UIKit
@testable import ShatterDemo

@MainActor
private func expectRenders<V: View>(_ view: V, sourceLocation: SourceLocation = #_sourceLocation) {
    let renderer = ImageRenderer(content: view.frame(width: 390, height: 800))
    renderer.scale = 1
    let image = renderer.uiImage
    #expect(image != nil, sourceLocation: sourceLocation)
    #expect((image?.size.width ?? 0) > 0, sourceLocation: sourceLocation)
}

@MainActor
private func coordinator() -> AppCoordinator {
    MockRadioData.coordinator(defaults: UserDefaults(suiteName: UUID().uuidString)!)
}

@MainActor
@Suite("Venue setup views render")
struct VenueSetupViewTests {
    /// Smoke tests render the stateless step content only: containers with a NavigationStack, a dialog or a sheet
    /// have appearance effects that assert when ImageRenderer tears them down (see AGENTS.md).
    @MainActor
    private func render(_ editor: VenueEditor) {
        switch editor.step {
        case .size:
            expectRenders(VenueSizeStep(editor: .constant(editor)))
        case .zones:
            expectRenders(VenueZonesContent(editor: editor, onDrag: { _, _ in }, onDelete: { _ in }))
        case .anchors:
            expectRenders(VenueAnchorsContent(
                editor: editor, selected: editor.layout.anchors.first?.square, hint: "Draw a zone here first.",
                onTap: { _ in }, onSelect: { _ in }, onRadius: { _, _ in }, onZone: { _, _ in }, onDelete: { _ in }))
        }
    }

    @Test("each step renders", arguments: VenueEditor.Step.allCases)
    func steps(step: VenueEditor.Step) {
        let e = VenueEditor(layout: .standard())
            .placingAnchor(kind: .esp32(id: 1), at: GridSquare(column: 1, row: 1))
            .placingAnchor(kind: .stationPhone, at: GridSquare(column: 8, row: 8), zoneID: 5)
        render(e.withStep(step))
    }

    @Test("an empty venue renders on every step", arguments: VenueEditor.Step.allCases)
    func empty(step: VenueEditor.Step) {
        render(VenueEditor(layout: VenueLayout(widthMetres: 4, lengthMetres: 4)).withStep(step))
    }

    @Test("the largest venue renders")
    func large() {
        render(VenueEditor(layout: VenueLayout(widthMetres: 200, lengthMetres: 200)).withStep(.anchors))
        render(VenueEditor(layout: VenueLayout(widthMetres: 200, lengthMetres: 200)).withStep(.zones))
    }

    @Test("the Medic ⋯ menu shell renders with Venue setup available")
    func rootRenders() {
        let c = coordinator()
        c.select(role: .medic)
        expectRenders(RootView(engine: ShowTimelineEngine(autoTick: false), bridge: PresentationBridgeService())
            .environmentObject(c))
    }

    @Test("only the Medic role can edit the venue")
    func medicOnly() {
        #expect(VenueSetupAccess.canEdit(role: .medic, edition: .demo))
        #expect(VenueSetupAccess.canEdit(role: .medic, edition: .medic))
        #expect(!VenueSetupAccess.canEdit(role: .steward, edition: .demo))
        #expect(!VenueSetupAccess.canEdit(role: .attendee, edition: .demo))
        #expect(!VenueSetupAccess.canEdit(role: .medic, edition: .user))
    }
}
