import SwiftUI
import CoreBluetooth

/// App shell: one tab per role, a large title with the radio status line, the zone and demo menus,
/// and the full-screen SOS layer above the Attendee tab.
struct RootView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @ObservedObject var engine: ShowTimelineEngine
    @ObservedObject var bridge: PresentationBridgeService
    @State private var showingShowControls = false
    @State private var showingRSSITest = false
    @State private var deckURL = PresentationBridgeService.defaultURL
    @State private var sosButtonFrame: CGRect = .zero

    var body: some View {
        TabView(selection: Binding(get: { coordinator.role }, set: { coordinator.select(role: $0) })) {
            ForEach(AppRole.allCases) { role in
                NavigationStack {
                    roleScreen(role)
                        .navigationTitle(role.title)
                        .navigationBarTitleDisplayMode(.large)
                        .toolbar { toolbar(for: role) }
                }
                .tabItem { Label(role.title, systemImage: role.tabSymbol) }
                .tag(role)
            }
        }
        .environment(\.sosButtonFrameReporter, { sosButtonFrame = $0 })
        .overlay {
            if coordinator.role == .attendee {
                SOSScreenOverlay(
                    state: coordinator.sosState,
                    buttonFrame: sosButtonFrame,
                    medicIsNearby: coordinator.medicIsNearby,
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
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func roleScreen(_ role: AppRole) -> some View {
        let pills = StatusPill.pills(
            bluetoothOn: CBManager.authorization != .denied,
            watchReachable: coordinator.watch.isReachable,
            uwbSupported: coordinator.uwb.isSupported
        )
        VStack(alignment: .leading, spacing: 8) {
            // The Medic screen scrolls, so its status line lives inside the scroll view and moves with it.
            if role != .medic {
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
                MedicView(statusPills: pills)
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
