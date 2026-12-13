import SwiftUI

/// Medic card: "where is the SOS" from the ESP32 anchors, drone and steward phones, until the radar and UWB take over.
/// Full: headline, room map with range rings, uncertainty circle and pulsing dot. Compact: one line, once UWB is running.
struct LocationMapCard: View {
    let snapshot: LocationSnapshot
    let venue: VenueConfig
    var compact: Bool = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let p = LocationPresentation(snapshot: snapshot, venue: venue, now: context.date)
            VStack(alignment: .leading, spacing: compact ? 4 : 12) {
                header(p)
                if !compact {
                    LocationMapView(presentation: p)
                    footer(p)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(MedicView.cardColor, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Estimated location. \(p.headline). \(p.subtitle)")
        }
    }

    private func header(_ p: LocationPresentation) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                LiveDot(isLive: p.dot != nil && !p.isStale)
                Text(p.isStale ? "LAST KNOWN LOCATION" : "LIVE LOCATION")
                    .font(.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(p.isStale ? Color.secondary : Color.red)
                Spacer()
                if let accuracy = p.accuracy {
                    Text(accuracy.label)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(accuracy.color.opacity(0.22), in: Capsule())
                        .foregroundStyle(accuracy.color)
                }
            }
            Text(p.headline)
                .font(compact ? .headline : .system(.title, design: .rounded).weight(.bold))
                .contentTransition(.numericText())
                .animation(.spring, value: p.headline)
            Text(p.subtitle)
                .font(compact ? .footnote : .subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func footer(_ p: LocationPresentation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                LegendItem(color: LocationStyle.anchor, symbol: "square.fill", text: "Anchor")
                LegendItem(color: LocationStyle.steward, symbol: "circle.fill", text: "Steward")
                LegendItem(color: LocationStyle.drone, symbol: "diamond.fill", text: "Drone")
            }
            if let droneText = p.droneText {
                Label(droneText, systemImage: "airplane")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(LocationStyle.drone)
            }
        }
    }
}

/// The room, to scale: listener markers (steward posts stand at their zones), range rings,
/// uncertainty circle and the SOS dot. The room is inset so edge markers keep their labels.
struct LocationMapView: View {
    static let inset: CGFloat = 18

    let presentation: LocationPresentation

    var body: some View {
        GeometryReader { geo in
            let room = MapFrame(size: geo.size, inset: Self.inset)
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.06))
                RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.12), lineWidth: 1)
                ForEach(presentation.rings) { ring in
                    let diameter = 2 * ring.radiusFraction * room.width
                    Circle()
                        .stroke(LocationStyle.color(for: ring.kind).opacity(LocationStyle.ringOpacity(for: ring.kind)),
                                style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
                        .frame(width: diameter, height: diameter)
                        .position(room.place(ring.center))
                }
                ForEach(presentation.markers) { marker in
                    ListenerMarker(marker: marker)
                        .position(room.place(marker.point))
                }
                if let dot = presentation.dot, let fractionX = presentation.radiusFraction,
                   let fractionY = presentation.radiusFractionY {
                    let color = presentation.accuracy?.color ?? .red
                    // A circle, or an ellipse when the estimate is tighter one way (fingerprint axes).
                    Ellipse()
                        .fill(color.opacity(presentation.isStale ? 0.08 : 0.18))
                        .overlay(Ellipse().stroke(color.opacity(0.7), lineWidth: 1.5))
                        .frame(width: 2 * fractionX * room.width, height: 2 * fractionY * room.height)
                        .position(room.place(dot))
                    SOSDot(isStale: presentation.isStale)
                        .position(room.place(dot))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .animation(.spring(response: 0.8, dampingFraction: 0.85), value: presentation.dot)
            .animation(.spring(response: 0.8, dampingFraction: 0.85), value: presentation.radiusFraction)
            .animation(.spring(response: 0.8, dampingFraction: 0.85), value: presentation.radiusFractionY)
            .animation(.easeInOut(duration: 0.4), value: presentation.rings.map(\.id))
        }
        .aspectRatio(presentation.aspectRatio, contentMode: .fit)
    }
}

// MARK: - Pieces

/// Maps 0...1 room coordinates into the view, leaving `inset` points free on every side.
private struct MapFrame {
    let size: CGSize
    let inset: CGFloat

    var width: CGFloat { max(size.width - 2 * inset, 1) }
    var height: CGFloat { max(size.height - 2 * inset, 1) }

    func place(_ point: Point2D) -> CGPoint {
        CGPoint(x: inset + point.x * width, y: inset + point.y * height)
    }
}

enum LocationStyle {
    static let anchor = Color(hex: "#64D2FF")
    static let steward = Color(hex: "#0A84FF")
    static let drone = Color(hex: "#BF5AF2")

    /// ESP32 rings (anchors, drone) stand out; steward rings stay in the background.
    static func ringOpacity(for kind: ListenerKind) -> Double {
        kind == .steward ? 0.2 : 0.55
    }

    static func color(for kind: ListenerKind) -> Color {
        switch kind {
        case .anchor: anchor
        case .steward: steward
        case .drone: drone
        }
    }
}

extension LocationAccuracy {
    var color: Color {
        switch self {
        case .good: Color(hex: "#30D158")
        case .fair: Color(hex: "#FF9F0A")
        case .rough: Color(white: 0.62)   // grey, not red: red only means an emergency (AGENTS.md UI rules)
        }
    }

    var label: String {
        switch self {
        case .good: "Precise"
        case .fair: "Close"
        case .rough: "Rough area"
        }
    }
}

private struct ListenerMarker: View {
    let marker: LocationPresentation.Marker

    var body: some View {
        let color = LocationStyle.color(for: marker.kind)
        let lit = marker.isHearing || marker.isCurrent
        VStack(spacing: 2) {
            shape
                .foregroundStyle(lit ? color : color.opacity(0.35))
                .frame(width: marker.isCurrent ? 14 : 10, height: marker.isCurrent ? 14 : 10)
                .shadow(color: lit ? color : .clear, radius: 5)
            Text(marker.label)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(lit ? Color.white.opacity(0.85) : Color.white.opacity(0.35))
                .fixedSize()
        }
        .offset(y: 6)
    }

    @ViewBuilder
    private var shape: some View {
        switch marker.kind {
        case .anchor: RoundedRectangle(cornerRadius: 2)
        case .steward: Circle()
        case .drone: Rectangle().rotationEffect(.degrees(45))
        }
    }
}

/// The SOS: a red dot with a ring that keeps pulsing outwards while the location is live.
private struct SOSDot: View {
    let isStale: Bool
    @State private var pulsing = false

    var body: some View {
        ZStack {
            if !isStale {
                Circle()
                    .stroke(Color.red, lineWidth: 2)
                    .frame(width: 18, height: 18)
                    .scaleEffect(pulsing ? 3 : 1)
                    .opacity(pulsing ? 0 : 0.9)
            }
            Circle()
                .fill(isStale ? Color.gray : Color.red)
                .frame(width: 18, height: 18)
                .overlay(Circle().stroke(.white, lineWidth: 2.5))
                .shadow(color: .red.opacity(isStale ? 0 : 0.8), radius: 8)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulsing = true }
        }
    }
}

private struct LiveDot: View {
    let isLive: Bool
    @State private var dim = false

    var body: some View {
        Circle()
            .fill(isLive ? Color.red : Color.gray)
            .frame(width: 8, height: 8)
            .opacity(isLive && dim ? 0.3 : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.8).repeatForever()) { dim = true }
            }
    }
}

private struct LegendItem: View {
    let color: Color
    let symbol: String
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 8)).foregroundStyle(color)
            Text(text).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

#Preview("Location card") {
    let venue = VenueConfig.hackathonHalf
    let replay = DemoReplay(venue: venue, victim: ReplayNodeListener.defaultVictim)
    let store = replay.records(at: 0).reduce(ObservationStore()) { $0.adding($1, receivedAt: .now) }
    let observations = store.observations(for: 1, activeSOSIDs: [1], venue: venue, now: .now)
    let estimate = Trilateration.estimate(sosID: 1, observations: observations, geometry: venue.geometry, now: .now)
    return LocationMapCard(
        snapshot: LocationSnapshot(sosID: 1, estimate: estimate, observations: observations, droneWaypoint: 1),
        venue: venue
    )
    .padding()
    .preferredColorScheme(.dark)
}
