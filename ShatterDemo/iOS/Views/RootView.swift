import SwiftUI
import CoreBluetooth

/// App shell. Which shell depends on the build (`AppEdition`, set by `SHATTER_APP`):
/// - demo: one tab per role (Attendee, Station, Medic), with the demo menus (Change name, Change area, ...);
/// - medic: the Medic app alone (SOS list, then one page per SOS), with a small operator menu;
/// - user: the attendee SOS screen alone, no menus and no technical status.
/// The full-screen SOS layer sits above the Attendee screen in every build that has one.
struct RootView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @ObservedObject var engine: ShowTimelineEngine
    @ObservedObject var bridge: PresentationBridgeService
    var edition: AppEdition = .current
    @State private var showingShowControls = false
    @State private var showingStations = false
    @State private var showingVenueSetup = false
    @State private var showingAreaPicker = false
    @State private var showingNameChange = false
    @State private var deckURL = PresentationBridgeService.defaultURL
    @State private var sosButtonFrame: CGRect = .zero

    var body: some View {
        shell
            .environment(\.sosButtonFrameReporter, { sosButtonFrame = $0 })
            .overlay {
                if coordinator.role == .attendee {
                    SOSScreenOverlay(
                        state: coordinator.sosState,
                        buttonFrame: sosButtonFrame,
                        medicIsNearby: coordinator.medicIsNearby,
                        medicDistance: coordinator.uwbReading?.distance,
                        isRangingWithMedic: coordinator.uwbReading != nil,
                        sosLine: coordinator.ownLocation.sosLine,
                        onEvent: coordinator.handle,
                        onMedicNearbyTapped: coordinator.attendeeOpenedFromNotification
                    )
                }
            }
            .sheet(isPresented: $showingShowControls) {
                ShowControlsSheet(engine: engine, bridge: bridge, deckURL: $deckURL)
                    .environmentObject(coordinator)
            }
            .sheet(isPresented: $showingStations) {
                medicSheet(title: "Stations", isPresented: $showingStations) {
                    ScrollView {
                        StationsPanel(
                            heartbeats: coordinator.stationHeartbeats,
                            expectedZoneIDs: coordinator.displayLayout.anchors.map(\.zoneID),
                            store: coordinator.checkIns
                        )
                        .padding()
                    }
                }
            }
            .sheet(isPresented: $showingVenueSetup) {
                VenueSetupView(
                    editor: VenueEditor(layout: coordinator.displayLayout),
                    onSave: { layout in
                        coordinator.setVenueLayout(layout)
                        showingVenueSetup = false
                    },
                    onCancel: { showingVenueSetup = false }
                )
                .presentationDetents([.large])
            }
            .sheet(isPresented: $showingAreaPicker) {
                medicSheet(title: "Change area", isPresented: $showingAreaPicker) {
                    StationAreaPicker { zoneID in
                        coordinator.setStationZone(zoneID)
                        showingAreaPicker = false
                    }
                }
            }
            .sheet(isPresented: $showingNameChange) {
                NameEntryView(initial: coordinator.userName?.letters ?? "") { name in
                    coordinator.set(userName: name)
                    showingNameChange = false
                }
                .presentationDetents([.medium])
            }
            .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var shell: some View {
        switch edition {
        case .demo:
            TabView(selection: Binding(get: { coordinator.role }, set: { coordinator.select(role: $0) })) {
                ForEach(AppRole.allCases) { role in
                    NavigationStack {
                        roleScreen(role)
                            .navigationTitle(role.screenTitle)
                            .navigationBarTitleDisplayMode(role == .medic ? .large : .inline)
                            .toolbar { toolbar(for: role) }
                    }
                    .tabItem { Label(role.title, systemImage: role.tabSymbol) }
                    .tag(role)
                }
            }
        case .medic:
            NavigationStack {
                MedicView(statusPills: medicPills)
                    .navigationTitle(AppRole.medic.screenTitle)
                    .navigationBarTitleDisplayMode(.large)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) { demoMenu(for: .medic) }
                    }
            }
        case .user:
            AttendeeView(engine: engine, bridge: bridge)
        }
    }

    /// Medic readiness: Bluetooth and UWB only (the Medic has no watch).
    private var medicPills: [StatusPill] {
        StatusPill.pills(
            bluetoothOn: CBManager.authorization != .denied,
            watchReachable: true,
            uwbSupported: coordinator.uwb.isSupported
        ).filter { !$0.label.contains("Watch") }
    }

    @ViewBuilder
    private func roleScreen(_ role: AppRole) -> some View {
        // Attendees and Stations see no technical status; the Medic shows its own bottom line.
        VStack(alignment: .leading, spacing: 8) {
            switch role {
            case .attendee:
                AttendeeView(engine: engine, bridge: bridge)
            case .steward:
                StationView()
            case .medic:
                MedicView(statusPills: medicPills)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ToolbarContentBuilder
    private func toolbar(for role: AppRole) -> some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) { demoMenu(for: role) }
    }

    private func medicSheet<Content: View>(
        title: String, isPresented: Binding<Bool>, @ViewBuilder content: () -> Content
    ) -> some View {
        NavigationStack {
            content()
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { isPresented.wrappedValue = false }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }

    private func demoMenu(for role: AppRole) -> some View {
        Menu {
            if role == .attendee {
                Button { showingNameChange = true } label: {
                    Label("Change name", systemImage: "person.text.rectangle")
                }
                Button { showingShowControls = true } label: {
                    Label("Show controls", systemImage: "music.note.list")
                }
            }
            if role == .steward {
                Button { showingAreaPicker = true } label: {
                    Label("Change area", systemImage: "mappin.and.ellipse")
                }
            }
            if role == .medic {
                Button { showingStations = true } label: {
                    Label("Stations", systemImage: "dot.radiowaves.left.and.right")
                }
                if VenueSetupAccess.canEdit(role: role, edition: edition) {
                    Button { showingVenueSetup = true } label: {
                        Label("Venue setup", systemImage: "square.grid.3x3")
                    }
                }
            }
            Divider()
            Button(role: .destructive) {
                engine.reset()
                coordinator.demoReset()
            } label: {
                Label("Demo Reset", systemImage: "arrow.counterclockwise")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("Demo menu")
    }
}

private extension AppRole {
    /// Navigation title: the Medic screen is the list of emergencies; the Attendee and Station screens have their own heading.
    var screenTitle: String {
        switch self {
        case .attendee: ""
        case .steward: ""
        case .medic: "Emergencies"
        }
    }

    var tabSymbol: String {
        switch self {
        case .attendee: "person.fill"
        case .steward: "mappin.circle.fill"
        case .medic: "cross.case.fill"
        }
    }
}

/// BLE / Watch / UWB readiness as one quiet line under the title; anything not ready is orange.
struct StatusPillRow: View {
    let pills: [StatusPill]

    var body: some View {
        pills.enumerated().reduce(Text("")) { line, item in
            let separator = item.offset == 0 ? Text("") : Text("  ·  ")
            return line + separator + Text(item.element.label)
                .foregroundStyle(item.element.isOK ? Color.secondary : Color.orange)
        }
        .font(.footnote)
        .accessibilityElement(children: .combine)
    }
}
