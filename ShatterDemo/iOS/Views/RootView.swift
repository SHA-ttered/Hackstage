import SwiftUI
import CoreBluetooth

/// App shell. Which shell depends on the build (`AppEdition`, set by `SHATTER_APP`):
/// - demo: one tab per role, with the zone and demo menus (the hackathon build);
/// - medic: the Medic app alone (SOS list, then one page per SOS), with a small operator menu;
/// - user: the attendee SOS screen alone, no menus and no technical status.
/// The full-screen SOS layer sits above the Attendee screen in every build that has one.
struct RootView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @ObservedObject var engine: ShowTimelineEngine
    @ObservedObject var bridge: PresentationBridgeService
    var edition: AppEdition = .current
    @State private var showingShowControls = false
    @State private var showingRSSITest = false
    @State private var showingListeners = false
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
                        onEvent: coordinator.handle,
                        onMedicNearbyTapped: coordinator.attendeeOpenedFromNotification
                    )
                }
            }
            .sheet(isPresented: $showingRSSITest) {
                RSSITestView(
                    recorder: coordinator.rssiRecorder, receiverName: coordinator.rssiReceiverName,
                    runsPlan: coordinator.role == .medic
                )
            }
            .sheet(isPresented: $showingShowControls) {
                ShowControlsSheet(engine: engine, bridge: bridge, deckURL: $deckURL)
                    .environmentObject(coordinator)
            }
            .sheet(isPresented: $showingListeners) {
                NavigationStack {
                    ScrollView {
                        ListenersPanel(heard: coordinator.heardRecords, venue: coordinator.venue)
                            .padding()
                    }
                    .navigationTitle("Listeners")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showingListeners = false }
                        }
                    }
                }
                .presentationDetents([.medium, .large])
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
                            .navigationBarTitleDisplayMode(role == .attendee ? .inline : .large)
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
        let pills = StatusPill.pills(
            bluetoothOn: CBManager.authorization != .denied,
            watchReachable: coordinator.watch.isReachable,
            uwbSupported: coordinator.uwb.isSupported
        )
        VStack(alignment: .leading, spacing: 8) {
            // Steward only: attendees see no technical status, and the Medic shows its own bottom line.
            if role == .steward {
                StatusPillRow(pills: pills)
                    .padding(.horizontal)
            }
            switch role {
            case .attendee:
                AttendeeView(engine: engine, bridge: bridge)
            case .steward:
                StewardView(
                    packets: coordinator.relayedPackets,
                    zoneName: VenueMap.zone(coordinator.zoneID)?.name ?? "?"
                )
                .padding(.horizontal)
            case .medic:
                MedicView(statusPills: pills.filter { !$0.label.contains("Watch") })
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ToolbarContentBuilder
    private func toolbar(for role: AppRole) -> some ToolbarContent {
        if role != .medic {
            ToolbarItem(placement: .topBarLeading) { zoneMenu }
        }
        ToolbarItem(placement: .topBarTrailing) { demoMenu(for: role) }
    }

    private var zoneMenu: some View {
        Menu {
            Picker("Zone", selection: Binding(get: { coordinator.zoneID }, set: { coordinator.select(zone: $0) })) {
                ForEach(VenueMap.zones) { Text($0.name).tag($0.id) }
            }
        } label: {
            Label(VenueMap.zone(coordinator.zoneID)?.name ?? "Zone", systemImage: "mappin.and.ellipse")
                .labelStyle(.titleAndIcon)
        }
        .accessibilityLabel("Zone")
        .accessibilityValue(VenueMap.zone(coordinator.zoneID)?.name ?? "")
    }

    private func demoMenu(for role: AppRole) -> some View {
        Menu {
            if role == .attendee {
                Button { showingShowControls = true } label: {
                    Label("Show controls", systemImage: "music.note.list")
                }
            }
            if role == .medic {
                Button { showingListeners = true } label: {
                    Label("Listeners", systemImage: "dot.radiowaves.left.and.right")
                }
            }
            if role != .attendee {
                Button { showingRSSITest = true } label: {
                    Label("RSSI test", systemImage: "antenna.radiowaves.left.and.right")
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
    /// Navigation title: the Medic screen is the list of emergencies; the Attendee screen has its own heading.
    var screenTitle: String {
        switch self {
        case .attendee: ""
        case .steward: title
        case .medic: "Emergencies"
        }
    }

    var tabSymbol: String {
        switch self {
        case .attendee: "person.fill"
        case .steward: "antenna.radiowaves.left.and.right"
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
