import Foundation
import Testing
@testable import ShatterDemo

@Suite("RelayRules")
struct RelayRulesTests {
    private static let t0 = Date(timeIntervalSince1970: 1_767_225_600 + 100)

    private func packet(
        id: UInt32 = 1, status: SOSPacketStatus = .active, timestamp: UInt32 = 100,
        origin: UInt8 = 2, hop: UInt8 = 0, finderZone: UInt8 = 0, finderRSSI: Int8 = 0
    ) -> SOSPacket {
        SOSPacket(sosID: id, status: status, timestamp: timestamp, originZone: origin,
                  hopCount: hop, finderZone: finderZone, finderRSSI: finderRSSI)
    }

    private func report(
        _ p: SOSPacket, via: ReportPath = .direct, rssi: Int8 = -70, at: Date = RelayRulesTests.t0
    ) -> PacketReport {
        PacketReport(packet: p, via: via, rssi: rssi, receivedAt: at)
    }

    // MARK: shouldRelay

    @Test("relays a packet whose sosID is unseen")
    func relaysUnseen() {
        #expect(RelayRules.shouldRelay(packet(), seen: [:]))
    }

    @Test("drops packets at or above maxHops", arguments: [UInt8(4), 5, 255])
    func dropsAtMaxHops(hop: UInt8) {
        #expect(RelayRules.maxHops == 4)
        #expect(RelayRules.shouldRelay(packet(hop: hop), seen: [:]) == false)
    }

    @Test("relays a packet one below maxHops")
    func relaysBelowMaxHops() {
        #expect(RelayRules.shouldRelay(packet(hop: 3), seen: [:]))
    }

    @Test("an active copy never replaces a seen cancelled one, even if newer")
    func activeNeverReplacesCancelled() {
        let seen = [UInt32(1): packet(status: .cancelled, timestamp: 100)]
        #expect(RelayRules.shouldRelay(packet(status: .active, timestamp: 999), seen: seen) == false)
    }

    @Test("a cancelled copy replaces a seen active one, even if older")
    func cancelledReplacesActive() {
        let seen = [UInt32(1): packet(status: .active, timestamp: 500)]
        #expect(RelayRules.shouldRelay(packet(status: .cancelled, timestamp: 10), seen: seen))
    }

    @Test("same status relays only a strictly newer timestamp",
          arguments: [SOSPacketStatus.active, .cancelled])
    func sameStatusNeedsNewerTimestamp(status: SOSPacketStatus) {
        let seen = [UInt32(1): packet(status: status, timestamp: 100)]

        #expect(RelayRules.shouldRelay(packet(status: status, timestamp: 101), seen: seen))
        #expect(RelayRules.shouldRelay(packet(status: status, timestamp: 100), seen: seen) == false)
        #expect(RelayRules.shouldRelay(packet(status: status, timestamp: 99), seen: seen) == false)
    }

    @Test("seen packets with a different sosID do not suppress relaying")
    func otherSeenIDsIgnored() {
        let seen = [UInt32(2): packet(id: 2, status: .cancelled, timestamp: 999)]
        #expect(RelayRules.shouldRelay(packet(id: 1), seen: seen))
    }

    @Test("maxHops wins over the cancel-replaces-active rule")
    func maxHopsBeatsCancel() {
        let seen = [UInt32(1): packet(status: .active)]
        #expect(RelayRules.shouldRelay(packet(status: .cancelled, hop: 4), seen: seen) == false)
    }

    // MARK: stamped

    @Test("stamped increments hopCount and stamps zone and RSSI on an unstamped packet")
    func stampsUnstampedPacket() {
        let result = RelayRules.stamped(packet(hop: 0), zone: 3, rssi: -58)

        #expect(result.hopCount == 1)
        #expect(result.finderZone == 3)
        #expect(result.finderRSSI == -58)
        #expect(result.isStamped)
    }

    @Test("stamped keeps an existing stamp and only bumps the hop")
    func keepsExistingStamp() {
        let original = packet(hop: 1, finderZone: 2, finderRSSI: -62)

        let result = RelayRules.stamped(original, zone: 5, rssi: -40)

        #expect(result.hopCount == 2)
        #expect(result.finderZone == 2)
        #expect(result.finderRSSI == -62)
    }

    @Test("stamped preserves every other field and does not mutate the input")
    func stampedPreservesRest() {
        let original = packet(id: 77, status: .cancelled, timestamp: 321, origin: 4)

        let result = RelayRules.stamped(original, zone: 3, rssi: -50)

        #expect(result.sosID == 77)
        #expect(result.status == .cancelled)
        #expect(result.timestamp == 321)
        #expect(result.originZone == 4)
        #expect(result.version == original.version)
        #expect(original.hopCount == 0)
        #expect(original.finderZone == SOSPacket.emptyZone)
    }

    // MARK: merge

    @Test("a new active sosID appends a red (not cancelled) incident")
    func newActiveAppendsIncident() {
        let r = report(packet(id: 9, origin: 2, hop: 0), rssi: -64)

        let result = RelayRules.merge([], r)

        #expect(result.count == 1)
        let incident = result.first
        #expect(incident?.sosID == 9)
        #expect(incident?.originZone == 2)
        #expect(incident?.isCancelled == false)
        #expect(incident?.lowestHop == 0)
        #expect(incident?.firstSeen == Self.t0)
        #expect(incident?.lastUpdated == Self.t0)
    }

    @Test("a new cancelled sosID is ignored")
    func newCancelledIgnored() {
        let result = RelayRules.merge([], report(packet(status: .cancelled)))
        #expect(result.isEmpty)
    }

    @Test("a direct report records the strongest direct RSSI")
    func directRSSIRecorded() {
        let result = RelayRules.merge([], report(packet(), via: .direct, rssi: -64))
        #expect(result.first?.strongestDirectRSSI == -64)
        #expect(result.first?.finders.isEmpty == true)
    }

    @Test("a relay report does not set the direct RSSI")
    func relayRSSIIsNotDirect() {
        let p = packet(hop: 1, finderZone: 3, finderRSSI: -60)
        let result = RelayRules.merge([], report(p, via: .relay(stewardName: "Steward 3"), rssi: -30))
        #expect(result.first?.strongestDirectRSSI == nil)
    }

    @Test("keeps the strongest direct RSSI across reports")
    func strongestDirectRSSIWins() {
        var incidents = RelayRules.merge([], report(packet(), rssi: -80))
        incidents = RelayRules.merge(incidents, report(packet(), rssi: -55))
        incidents = RelayRules.merge(incidents, report(packet(), rssi: -70))
        #expect(incidents.first?.strongestDirectRSSI == -55)
    }

    @Test("a relayed report with a strong RSSI never overrides the direct RSSI")
    func relayedRSSIDoesNotOverrideDirect() {
        var incidents = RelayRules.merge([], report(packet(), rssi: -80))
        let relayed = packet(hop: 1, finderZone: 3, finderRSSI: -40)
        incidents = RelayRules.merge(incidents, report(relayed, via: .relay(stewardName: "Steward 3"), rssi: -20))
        #expect(incidents.first?.strongestDirectRSSI == -80)
    }

    @Test("keeps the lowest hop count")
    func lowestHopWins() {
        var incidents = RelayRules.merge([], report(packet(hop: 2, finderZone: 3), via: .relay(stewardName: "A")))
        incidents = RelayRules.merge(incidents, report(packet(hop: 1, finderZone: 3), via: .relay(stewardName: "B")))
        incidents = RelayRules.merge(incidents, report(packet(hop: 3, finderZone: 3), via: .relay(stewardName: "C")))
        #expect(incidents.first?.lowestHop == 1)
    }

    @Test("adds a Finder from a stamped relay report")
    func addsFinderFromStampedRelay() {
        let p = packet(hop: 1, finderZone: 3, finderRSSI: -61)
        let result = RelayRules.merge([], report(p, via: .relay(stewardName: "Steward 3")))
        #expect(result.first?.finders == [Finder(name: "Steward 3", zone: 3, rssi: -61)])
    }

    @Test("does not add a Finder for an unstamped relay report")
    func noFinderWhenUnstamped() {
        let p = packet(hop: 1)
        let result = RelayRules.merge([], report(p, via: .relay(stewardName: "Steward 3")))
        #expect(result.first?.finders.isEmpty == true)
    }

    @Test("dedups finders by steward name")
    func finderDedupByName() {
        let p = packet(hop: 1, finderZone: 3, finderRSSI: -61)
        var incidents = RelayRules.merge([], report(p, via: .relay(stewardName: "Steward 3")))
        incidents = RelayRules.merge(incidents, report(p, via: .relay(stewardName: "Steward 3")))
        #expect(incidents.first?.finders.count == 1)
    }

    @Test("lists every distinct finder")
    func multipleFinders() {
        let a = packet(hop: 1, finderZone: 3, finderRSSI: -61)
        let b = packet(hop: 1, finderZone: 4, finderRSSI: -70)
        var incidents = RelayRules.merge([], report(a, via: .relay(stewardName: "Steward 3")))
        incidents = RelayRules.merge(incidents, report(b, via: .relay(stewardName: "Steward 4")))
        #expect(incidents.first?.finders.map(\.name) == ["Steward 3", "Steward 4"])
    }

    @Test("updates lastUpdated and keeps firstSeen")
    func timestampsUpdate() {
        let later = Self.t0.addingTimeInterval(30)
        var incidents = RelayRules.merge([], report(packet(), at: Self.t0))
        incidents = RelayRules.merge(incidents, report(packet(), at: later))
        #expect(incidents.first?.firstSeen == Self.t0)
        #expect(incidents.first?.lastUpdated == later)
    }

    @Test("a cancelled report marks a known incident cancelled")
    func cancelMarksIncident() {
        var incidents = RelayRules.merge([], report(packet(status: .active)))
        incidents = RelayRules.merge(incidents, report(packet(status: .cancelled, timestamp: 200)))
        #expect(incidents.count == 1)
        #expect(incidents.first?.isCancelled == true)
    }

    @Test("cancel wins over a later active copy")
    func cancelWinsOverLaterActive() {
        var incidents = RelayRules.merge([], report(packet(status: .active)))
        incidents = RelayRules.merge(incidents, report(packet(status: .cancelled, timestamp: 200)))
        incidents = RelayRules.merge(incidents, report(packet(status: .active, timestamp: 900)))
        #expect(incidents.first?.isCancelled == true)
    }

    @Test("reports for different sosIDs create separate incidents")
    func separateIncidents() {
        var incidents = RelayRules.merge([], report(packet(id: 1)))
        incidents = RelayRules.merge(incidents, report(packet(id: 2, origin: 3)))
        #expect(incidents.map(\.sosID) == [1, 2])
        #expect(incidents.last?.originZone == 3)
    }

    @Test("merge never mutates the input array")
    func mergeDoesNotMutateInput() {
        let original = RelayRules.merge([], report(packet(id: 1), rssi: -80))
        let snapshot = original

        _ = RelayRules.merge(original, report(packet(id: 1, hop: 0), rssi: -50))
        _ = RelayRules.merge(original, report(packet(id: 1, status: .cancelled)))
        _ = RelayRules.merge(original, report(packet(id: 2)))

        #expect(original == snapshot)
        #expect(original.count == 1)
    }
}
