import SwiftUI

/// Medic screen: a card with the live finder (tap for full screen) and the zones that have an SOS.
/// (The old Relay-only switch was removed: the Medic always hears SOS phones directly and relays them.)
struct MedicView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @State private var showingFullFinder = false
    /// BLE / Watch / UWB line, drawn at the top of the scroll content so it scrolls with the rest.
    let statusPills: [StatusPill]

    init(statusPills: [StatusPill] = []) {
        self.statusPills = statusPills
    }

    private var alerting: [Incident] {
        coordinator.incidents.filter { IncidentPresentation(incident: $0).isAlerting }
    }

    private var cancelled: [Incident] {
        coordinator.incidents.filter { !IncidentPresentation(incident: $0).isAlerting }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !statusPills.isEmpty {
                    StatusPillRow(pills: statusPills)
                }
                if let location = coordinator.location {
                    // Biggest thing on screen while locating; one line once UWB gives a live arrow.
                    LocationMapCard(snapshot: location, venue: coordinator.venue, compact: coordinator.uwbReading != nil)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                finderCard
                incidentSection("Zones with emergencies", incidents: alerting, emptyText: "No active SOS")
                if !cancelled.isEmpty {
                    incidentSection("Cancelled", incidents: cancelled, emptyText: nil)
                }
                ListenersPanel(heard: coordinator.heardRecords, venue: coordinator.venue)
            }
            .padding(.horizontal)
            .padding(.top, statusPills.isEmpty ? 12 : 0)
            .padding(.bottom, 12)
            .animation(.spring(response: 0.5, dampingFraction: 0.9), value: coordinator.isFinding)
            .animation(.spring(response: 0.5, dampingFraction: 0.9), value: coordinator.location?.sosID)
            .animation(.spring(response: 0.5, dampingFraction: 0.9), value: coordinator.uwbReading != nil)
            .animation(.spring(response: 0.5, dampingFraction: 0.9), value: coordinator.incidents.map(\.id))
        }
        .fullScreenCover(isPresented: $showingFullFinder) {
            FullScreenFinder().environmentObject(coordinator)
        }
        .onChange(of: coordinator.isFinding) { _, isFinding in
            if !isFinding { showingFullFinder = false }
        }
    }

    // MARK: Finder card

    @ViewBuilder
    private var finderCard: some View {
        if coordinator.isFinding {
            VStack(spacing: 12) {
                Button { showingFullFinder = true } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(findingTitle(coordinator)).font(.headline)
                            Spacer()
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.subheadline.weight(.semibold))
                                .frame(width: 32, height: 32)
                                .background(Color.white.opacity(0.14), in: Circle())
                        }
                        FinderReadout(
                            proximity: coordinator.proximity, reading: coordinator.uwbReading,
                            coaching: coordinator.uwbCoaching, compact: true
                        )
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .background(Self.cardColor, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                .buttonStyle(CardPressStyle())
                .accessibilityHint("Opens the finder full screen")

                Button("Stop Finding", action: coordinator.stopFind)
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .tint(.gray)
            }
            .frame(maxWidth: .infinity)
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        } else {
            HStack(spacing: 14) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Not finding anyone yet").font(.headline)
                    Text(alerting.isEmpty ? "Emergencies will show up below." : "Tap Go on an emergency to start.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Self.cardColor, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
    }

    // MARK: Incident list

    private func incidentSection(_ title: String, incidents: [Incident], emptyText: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
            if incidents.isEmpty, let emptyText {
                Text(emptyText)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 66)
                    .background(Self.cardColor, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(incidents.enumerated()), id: \.element.id) { index, incident in
                        if index > 0 { Divider().padding(.leading, 42) }
                        IncidentRow(
                            incident: incident,
                            isTarget: coordinator.isFinding && coordinator.findTarget == incident.sosID,
                            onGo: { coordinator.startFind(sosID: incident.sosID) }
                        )
                    }
                }
                .background(Self.cardColor, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
    }

    static let cardColor = Color(white: 0.11)
}

/// One SOS row: zone, SOS number and how long ago, and Go (or "Finding" for the one being found).
private struct IncidentRow: View {
    let incident: Incident
    let isTarget: Bool
    let onGo: () -> Void

    var body: some View {
        let p = IncidentPresentation(incident: incident)
        HStack(spacing: 14) {
            Circle()
                .fill(p.isAlerting ? Color.red : Color.gray)
                .frame(width: 12, height: 12)
            VStack(alignment: .leading, spacing: 2) {
                Text(VenueMap.zone(incident.originZone)?.name ?? "Unknown zone")
                    .font(.headline)
                    .foregroundStyle(p.isAlerting ? .primary : .secondary)
                Group {
                    if p.isAlerting {
                        Text(p.title) + Text(" · ") + Text(incident.firstSeen, format: .relative(presentation: .named))
                    } else {
                        Text(p.title) + Text(" · ") + Text(p.statusText)
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if p.isAlerting && isTarget {
                Text("Finding")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.secondary)
            } else if p.isAlerting {
                Button("Go", action: onGo)
                    .font(.body.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 66)
        .accessibilityElement(children: .combine)
    }
}

/// Bluetooth heat until a UWB reading arrives, then the arrow (same switch as before).
struct FinderReadout: View {
    let proximity: ProximityLevel
    let reading: UWBReading?
    var coaching: UWBCoaching? = nil
    var compact: Bool = false

    var body: some View {
        ZStack {
            if reading != nil {
                UWBCompassView(reading: reading, compact: compact, coaching: coaching)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            } else {
                RadarView(level: proximity, compact: compact)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.9), value: reading != nil)
    }
}

/// Full-screen finder: black over Bluetooth, shifting to green as UWB closes in, bright green on arrival.
struct FullScreenFinder: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let backdrop = FinderBackdrop(reading: coordinator.uwbReading)
        VStack(spacing: 0) {
            ZStack {
                Text(findingTitle(coordinator)).font(.headline)
                HStack {
                    Button { dismiss() } label: {
                        Text("Done")
                            .font(.headline)
                            .padding(.horizontal, 18)
                            .frame(minHeight: 44)
                            .background(Color.primary.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            zoneChips
                .padding(.top, 16)
            if let location = coordinator.location, coordinator.uwbReading == nil {
                // Until UWB takes over, the map shows which way to walk.
                LocationMapCard(snapshot: location, venue: coordinator.venue)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .transition(.opacity)
            }
            Spacer(minLength: 16)
            FinderReadout(proximity: coordinator.proximity, reading: coordinator.uwbReading, coaching: coordinator.uwbCoaching)
                .padding(.horizontal, 24)
            Spacer(minLength: 16)
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(backdrop.color.ignoresSafeArea())
        .environment(\.colorScheme, backdrop.isBright ? .light : .dark)
        .animation(.easeInOut(duration: 0.9), value: backdrop)
    }
}

extension FullScreenFinder {
    /// One chip per active SOS; tapping one switches the search to it.
    private var zoneChips: some View {
        let alerting = coordinator.incidents.filter { IncidentPresentation(incident: $0).isAlerting }
        return HStack(spacing: 8) {
            ForEach(alerting) { incident in
                let isSelected = coordinator.findTarget == incident.sosID
                Button { coordinator.startFind(sosID: incident.sosID) } label: {
                    Text(chipLabel(incident, among: alerting))
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .frame(minHeight: 40)
                        .foregroundStyle(isSelected ? Color(uiColor: .systemBackground) : Color.primary)
                        .background(isSelected ? Color.primary : Color.primary.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.9), value: coordinator.findTarget)
    }

    /// Zone name, plus the SOS number when two active SOS share a zone.
    private func chipLabel(_ incident: Incident, among incidents: [Incident]) -> String {
        let zone = VenueMap.zone(incident.originZone)?.name ?? "?"
        let sameZone = incidents.filter { $0.originZone == incident.originZone }.count > 1
        return sameZone ? "\(zone) \(IncidentPresentation(incident: incident).title.replacingOccurrences(of: "SOS ", with: ""))" : zone
    }
}

/// "Finding SOS in Pit B" for a targeted SOS, "Finding SOS" otherwise.
@MainActor
private func findingTitle(_ coordinator: AppCoordinator) -> String {
    guard let target = coordinator.findTarget,
          let incident = coordinator.incidents.first(where: { $0.sosID == target }),
          let zone = VenueMap.zone(incident.originZone)
    else { return "Finding SOS" }
    return "Finding SOS in \(zone.name)"
}

/// Background of the full-screen finder, from the UWB reading only (Bluetooth stays black).
struct FinderBackdrop: Equatable {
    let color: Color
    let isBright: Bool

    init(reading: UWBReading?) {
        if UWBCompassView.hasArrived(reading) {
            color = Color(hex: "#30D158")
            isBright = true
        } else if let distance = reading?.distance {
            // 8 m and further: black. 1 m: deep green (#0C3F20).
            let t = Double(min(max((8 - distance) / 7, 0), 1))
            color = Color(red: 12 / 255 * t, green: 63 / 255 * t, blue: 32 / 255 * t)
            isBright = false
        } else {
            color = .black
            isBright = false
        }
    }
}

/// Card press feedback: a slight shrink.
private struct CardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

/// Venue floorplan with one pin per incident. (No longer on the Medic screen; `LocationMapView` replaced it.)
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
