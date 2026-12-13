import SwiftUI

/// The Station screen (an anchor phone, kept on): the area it marks, everyone by zone with that area first,
/// whether other stations are around, and any SOS it relays as a red block at the top.
/// Before an area is chosen it asks "Which area is this phone?". Plain words only: no signal or radio terms.
struct StationView: View {
    @EnvironmentObject private var coordinator: AppCoordinator

    var body: some View {
        if let zoneID = coordinator.stationZoneID {
            station(zoneID: zoneID)
        } else {
            StationAreaPicker(onSelect: coordinator.setStationZone)
        }
    }

    private func station(zoneID: UInt8) -> some View {
        let zoneName = ZoneCatalog.standard.zone(id: zoneID)?.name ?? ""
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(sosPackets, id: \.sosID) { sosBlock($0) }
                Text(zoneName)
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                connectionLine(zoneID: zoneID)
                ZoneDirectoryView(
                    store: coordinator.checkIns, preferredZoneID: zoneID, emptyText: "No one here yet"
                )
                Text("Keep this screen on")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .padding(.horizontal)
        }
    }

    private var sosPackets: [SOSPacket] {
        coordinator.relayedPackets.filter(StationSOSPresentation.isShown)
    }

    private func sosBlock(_ packet: SOSPacket) -> some View {
        let block = StationSOSPresentation(
            packet: packet, name: coordinator.name(forSOS: packet.sosID),
            checkInZoneID: coordinator.checkIn(forSOS: packet.sosID)?.zoneID, catalog: .standard
        )
        return Text(block.text)
            .font(.title2.bold())
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .padding(.horizontal, 16)
            .background(PhoneSOSButton.red, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(block.accessibilityLabel)
    }

    /// Green dot and text, or orange dot and text: never colour alone.
    private func connectionLine(zoneID: UInt8) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let line = StationConnectionPresentation(
                heartbeats: coordinator.stationHeartbeats, ownZoneID: zoneID, now: context.date
            )
            let color = line.isConnected ? Color(hex: "#30D158") : Color(hex: "#FF9F0A")
            HStack(spacing: 10) {
                Circle().fill(color).frame(width: 10, height: 10)
                Text(line.text).font(.body).foregroundStyle(color)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// "Which area is this phone?": the fixed zones as large rows. First open of the Station, and "Change area".
struct StationAreaPicker: View {
    let onSelect: (UInt8) -> Void
    var catalog: ZoneCatalog = .standard
    static let rowHeight: CGFloat = 56

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Which area is this phone?")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                ForEach(catalog.zones) { zone in
                    Button { onSelect(zone.id) } label: {
                        Label(zone.name, systemImage: "mappin.and.ellipse")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: Self.rowHeight, alignment: .leading)
                            .padding(.horizontal, 16)
                            .background(MedicView.cardColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(zone.name)
                }
            }
            .padding()
        }
    }
}
