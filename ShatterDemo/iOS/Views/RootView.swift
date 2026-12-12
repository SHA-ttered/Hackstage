import SwiftUI
import CoreBluetooth

/// App shell: segmented role switcher, status pills, Demo Reset, and the role's screen.
struct RootView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @ObservedObject var engine: ShowTimelineEngine
    @ObservedObject var bridge: PresentationBridgeService

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                rolePicker
                StatusPillRow(pills: StatusPill.pills(
                    bluetoothOn: CBManager.authorization != .denied,
                    watchReachable: coordinator.watch.isReachable,
                    uwbSupported: coordinator.uwb.isSupported
                ))
                if coordinator.role != .medic { zonePicker }
                roleScreen
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal)
            .navigationTitle("Shatter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Demo Reset", role: .destructive) {
                    engine.reset()
                    coordinator.demoReset()
                }
            }
        }
    }

    private var rolePicker: some View {
        Picker("Role", selection: Binding(get: { coordinator.role }, set: { coordinator.select(role: $0) })) {
            ForEach(AppRole.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
    }

    private var zonePicker: some View {
        Picker("Zone", selection: Binding(get: { coordinator.zoneID }, set: { coordinator.select(zone: $0) })) {
            ForEach(VenueMap.zones) { Text($0.name).tag($0.id) }
        }
        .pickerStyle(.menu)
    }

    @ViewBuilder
    private var roleScreen: some View {
        switch coordinator.role {
        case .attendee:
            AttendeeView(engine: engine, bridge: bridge)
        case .steward:
            StewardView(
                packets: coordinator.relayedPackets,
                zoneName: VenueMap.zone(coordinator.zoneID)?.name ?? "?"
            )
        case .medic:
            MedicView()
        }
    }
}

/// BLE / Watch / UWB readiness chips.
struct StatusPillRow: View {
    let pills: [StatusPill]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(pills, id: \.label) { pill in
                Text(pill.label)
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(pill.isOK ? Color.green.opacity(0.2) : Color.red.opacity(0.2), in: Capsule())
                    .foregroundStyle(pill.isOK ? Color.green : Color.red)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
