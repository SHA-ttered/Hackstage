import SwiftUI

/// Medic app, first screen: every active SOS as a card (tap one to open its page), then the always-on
/// Venue overview (map with anchors, names by zone; SOS zones outlined in red), the cancelled ones under
/// "Earlier", and a quiet "listening" line at the bottom.
/// (The Relay-only switch is gone: the Medic always hears SOS phones directly and relays them.)
struct MedicView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    /// Bluetooth / UWB readiness. Shown only when something is not ready, in the bottom line.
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
            VStack(alignment: .leading, spacing: 12) {
                Text(Self.summary(activeCount: alerting.count))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
                    .contentTransition(.numericText())
                if alerting.isEmpty {
                    emptyCard
                } else {
                    ForEach(alerting) { incident in
                        NavigationLink(value: MedicSOSRoute(sosID: incident.sosID)) {
                            MedicSOSCard(incident: incident, among: alerting)
                        }
                        .buttonStyle(CardPressStyle())
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                MedicVenueOverview(
                    layout: coordinator.displayLayout,
                    store: coordinator.checkIns,
                    heartbeats: coordinator.stationHeartbeats,
                    sosZoneIDs: VenueOverviewPresentation.sosZoneIDs(
                        incidents: alerting, checkIn: coordinator.checkIn(forSOS:)
                    )
                )
                .padding(.top, 12)
                if !cancelled.isEmpty {
                    Text("Earlier")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 4)
                        .padding(.top, 12)
                    VStack(spacing: 0) {
                        ForEach(Array(cancelled.enumerated()), id: \.element.id) { index, incident in
                            if index > 0 { Divider().padding(.leading, 52) }
                            CancelledSOSRow(incident: incident)
                        }
                    }
                    .background(Self.cardColor, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
            .padding(.horizontal)
            .padding(.top, 4)
            .padding(.bottom, 12)
            .animation(.spring(response: 0.5, dampingFraction: 0.9), value: coordinator.incidents.map(\.id))
            .animation(.spring(response: 0.5, dampingFraction: 0.9), value: cancelled.map(\.id))
        }
        .safeAreaInset(edge: .bottom) { listeningLine }
        .navigationDestination(for: MedicSOSRoute.self) { route in
            MedicSOSView(sosID: route.sosID)
        }
    }

    private var emptyCard: some View {
        VStack(spacing: 6) {
            Text("No emergencies").font(.headline)
            Text("An SOS shows up here as soon as someone nearby asks for help.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(Self.cardColor, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// "Listening for SOS nearby…" with a green dot, or what isn't ready (orange) when something is off.
    private var listeningLine: some View {
        let problems = statusPills.filter { !$0.isOK }.map(\.label)
        return HStack(spacing: 10) {
            Circle()
                .fill(problems.isEmpty ? Color(hex: "#30D158") : Color(hex: "#FF9F0A"))
                .frame(width: 8, height: 8)
            Text(problems.isEmpty ? "Listening for SOS nearby. Keep this screen on." : problems.joined(separator: " · "))
                .font(.footnote)
                .foregroundStyle(problems.isEmpty ? Color.secondary : Color(hex: "#FF9F0A"))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(.black)
        .accessibilityElement(children: .combine)
    }

    /// "No emergencies", "1 person needs help", "3 people need help".
    static func summary(activeCount: Int) -> String {
        switch activeCount {
        case 0: "No emergencies"
        case 1: "1 person needs help"
        default: "\(activeCount) people need help"
        }
    }

    /// Zone name, plus the SOS number when two active SOS share a zone.
    static func label(for incident: Incident, among incidents: [Incident]) -> String {
        SOSCardPresentation.fallbackLabel(for: incident, among: incidents, catalog: .standard)
    }

    static let cardColor = Color(white: 0.11)
}

/// Navigation value for one SOS page (its own type, so it can't clash with other destinations).
struct MedicSOSRoute: Hashable {
    let sosID: UInt32
}

/// One active SOS: red dot, "ANAA · Bar", how long ago, and a Go pill. The whole card opens the SOS page.
private struct MedicSOSCard: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    let incident: Incident
    let among: [Incident]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            content(SOSCardPresentation(
                incident: incident, among: among, name: coordinator.name(forSOS: incident.sosID),
                checkIn: coordinator.checkIn(forSOS: incident.sosID), now: context.date, catalog: .standard
            ))
        }
    }

    private func content(_ card: SOSCardPresentation) -> some View {
        HStack(spacing: 16) {
            Circle()
                .fill(Color(hex: "#FF453A"))
                .frame(width: 12, height: 12)
            VStack(alignment: .leading, spacing: 2) {
                Text(card.title)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)
                Text(card.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text("Go")
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                // #0071E3, not #0A84FF: white text needs 4.5:1 (AGENTS.md UI rules).
                .background(Color(hex: "#0071E3"), in: Capsule())
        }
        .padding(.leading, 20)
        .padding(.trailing, 16)
        .frame(minHeight: 92)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(MedicView.cardColor, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(card.accessibilityLabel)
        .accessibilityHint("Opens the finder for this SOS")
    }
}

/// A cancelled SOS: green check, zone, "Cancelled · they said they're OK".
private struct CancelledSOSRow: View {
    let incident: Incident

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "checkmark")
                .font(.body.weight(.bold))
                .foregroundStyle(Color(hex: "#30D158"))
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(VenueMap.zone(incident.originZone)?.name ?? "Unknown zone")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text("Cancelled · they said they're OK")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .frame(minHeight: 66)
        .accessibilityElement(children: .combine)
    }
}

/// Medic app, one SOS: the zone card (name, age, small map) with one plain line under it while walking,
/// then, once UWB answers, the card shrinks to one line and the arrow fills the page. The background turns
/// green as the medic closes in, bright green on arrival, with Done to go back to the list.
/// Opening the page starts finding this SOS; leaving it stops.
struct MedicSOSView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @Environment(\.dismiss) private var dismiss
    let sosID: UInt32

    private var incident: Incident? {
        coordinator.incidents.first { $0.sosID == sosID }
    }

    /// "Go to the Bar. The arrow appears when you're close." until UWB ranges.
    private var guidanceLine: String? {
        guard let incident else { return nil }
        return SOSZonePresentation(
            incident: incident, checkIn: coordinator.checkIn(forSOS: sosID), now: Date(), catalog: .standard
        ).guidanceLine(uwbReading: coordinator.uwbReading)
    }

    private var isCancelled: Bool {
        incident.map { !IncidentPresentation(incident: $0).isAlerting } ?? false
    }

    var body: some View {
        let reading = coordinator.uwbReading
        let backdrop = FinderBackdrop(reading: reading)
        let arrived = UWBCompassView.hasArrived(reading)
        let compact = SOSZonePresentation.isCompact(uwbReading: reading)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                subtitle
                if isCancelled {
                    cancelledCard
                } else {
                    if let incident {
                        ZoneCard(
                            incident: incident, checkIn: coordinator.checkIn(forSOS: sosID),
                            layout: coordinator.displayLayout, compact: compact
                        )
                    }
                    if reading != nil {
                        UWBCompassView(reading: reading, coaching: coordinator.uwbCoaching, showsFootnote: false)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 24)
                            .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    } else if let line = guidanceLine {
                        Text(line)
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 8)
                            .transition(.opacity)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
            .animation(.spring(response: 0.6, dampingFraction: 0.9), value: compact)
            .animation(.spring(response: 0.5, dampingFraction: 0.9), value: isCancelled)
        }
        .safeAreaInset(edge: .bottom) {
            if arrived || isCancelled {
                Button { dismiss() } label: {
                    Text("Done").font(.headline).frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(CapsuleFillButtonStyle(
                    background: arrived ? .black : .white, foreground: arrived ? .white : .black
                ))
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
        .foregroundStyle(.primary)
        .background(backdrop.color.ignoresSafeArea())
        .environment(\.colorScheme, backdrop.isBright ? .light : .dark)
        .animation(.easeInOut(duration: 0.9), value: backdrop)
        .animation(.spring(response: 0.45, dampingFraction: 0.9), value: arrived)
        // `.task`, not `.onAppear`: starting Find publishes coordinator state, which must not happen in the
        // middle of a view update (it crashed `ImageRenderer` in the tests).
        .task {
            if !coordinator.isFinding || coordinator.findTarget != sosID {
                coordinator.startFind(sosID: sosID)
            }
        }
        .onDisappear {
            if coordinator.findTarget == sosID { coordinator.stopFind() }
        }
    }

    /// The person's name when known, else the zone, else "SOS".
    private var title: String {
        if let name = coordinator.name(forSOS: sosID) { return name.letters }
        return ZoneCatalog.standard.zone(id: incident?.originZone ?? 0)?.name ?? "SOS"
    }

    @ViewBuilder
    private var subtitle: some View {
        if let incident {
            (Text("SOS · ") + Text(incident.firstSeen, format: .relative(presentation: .named)))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var cancelledCard: some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(Color(hex: "#30D158"))
            Text("They said they're OK").font(.title3.weight(.bold))
            Text("This SOS was cancelled.").font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(MedicView.cardColor, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// Background of the Medic's SOS page, from the UWB reading only (black until it ranges).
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
