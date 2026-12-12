import SwiftUI

/// Medic screen (projected): floorplan with Red pins, Relay-Only toggle, Find → radar / UWB compass.
struct MedicView: View {
    @EnvironmentObject private var coordinator: AppCoordinator

    var body: some View {
        VStack(spacing: 12) {
            Toggle("Relay-only (prove the mesh)", isOn: Binding(
                get: { coordinator.relayOnlyMode },
                set: { coordinator.setRelayOnly($0) }
            ))
            if coordinator.isFinding {
                findPanel
            } else {
                FloorplanView(incidents: coordinator.incidents)
                    .frame(maxHeight: 280)
                incidentList
            }
        }
    }

    private var incidentList: some View {
        ScrollView {
            VStack(spacing: 10) {
                if coordinator.incidents.isEmpty {
                    Text("No active SOS").foregroundStyle(.secondary)
                }
                ForEach(coordinator.incidents) { incident in
                    let p = IncidentPresentation(incident: incident)
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(p.title).font(.headline)
                            Text(p.locationText).font(.subheadline)
                            Text(p.statusText).font(.caption.bold())
                                .foregroundStyle(p.isAlerting ? Color.red : Color.gray)
                        }
                        Spacer()
                        if p.isAlerting {
                            Button("Find", action: coordinator.startFind).buttonStyle(.borderedProminent).tint(.red)
                        }
                    }
                    .padding()
                    .background((p.isAlerting ? Color.red : Color.gray).opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private var findPanel: some View {
        VStack(spacing: 16) {
            if coordinator.uwbReading != nil {
                UWBCompassView(reading: coordinator.uwbReading)
            } else {
                RadarView(level: coordinator.proximity)
            }
            Button("Stop Finding", action: coordinator.stopFind).buttonStyle(.bordered)
        }
    }
}

/// Venue floorplan with one pin per incident.
struct FloorplanView: View {
    static let pinSize: CGFloat = 22

    let incidents: [Incident]

    var body: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 16).fill(Color.gray.opacity(0.12))
                ForEach(VenueMap.zones) { zone in
                    Text(zone.name)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .position(x: zone.x * geo.size.width, y: zone.y * geo.size.height + Self.pinSize)
                }
                ForEach(incidents) { incident in
                    let p = IncidentPresentation(incident: incident)
                    Circle()
                        .fill(p.isAlerting ? Color.red : Color.gray)
                        .frame(width: Self.pinSize, height: Self.pinSize)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .position(x: p.pinX * geo.size.width, y: p.pinY * geo.size.height)
                        .accessibilityLabel("\(p.title), \(p.statusText)")
                }
            }
        }
        .aspectRatio(1.4, contentMode: .fit)
    }
}
