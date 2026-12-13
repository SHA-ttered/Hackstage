import Foundation
import Testing
@testable import ShatterDemo

/// Mutable fake clock shared with the coordinator under test.
@MainActor
final class FakeClock {
    var now: Date
    init(_ now: Date = SOSPacket.epoch.addingTimeInterval(3_600)) { self.now = now }
}

/// Whether the fake app is on screen (the coordinator reads it when a medic token arrives).
@MainActor
final class FakeAppState {
    var isActive = false
}

/// A coordinator wired to fresh recording mocks.
@MainActor
struct CoordinatorFixture {
    let beacon = MockBeacon()
    let relay = MockRelay()
    let scanner = MockScanner()
    let uwb = MockUWB()
    let watch = MockWatchSync()
    let notifier = MockNotifier()
    let nodes = MockNodeListener()
    let clock = FakeClock()
    let appState = FakeAppState()
    let defaults: UserDefaults
    let coordinator: AppCoordinator

    static let sosID: UInt32 = 0xABCD
    static let attendeeToken = Data([0xAB, 0xCD])

    init(defaults: UserDefaults = UserDefaults(suiteName: UUID().uuidString)!) {
        self.defaults = defaults
        let clock = self.clock
        let appState = self.appState
        coordinator = AppCoordinator(
            beacon: beacon, relay: relay, scanner: scanner, uwb: uwb, watch: watch, notifier: notifier,
            nodes: nodes, venue: .hackathonHalf, defaults: defaults, idGenerator: { CoordinatorFixture.sosID }, clock: { clock.now },
            isAppActive: { appState.isActive }
        )
    }

    /// Runs the full phone hold + countdown until the SOS is active.
    func triggerSOSFromPhone() {
        coordinator.handle(.pressBegan)
        coordinator.handle(.holdProgress(1))
        for _ in 0..<SOSFlow.stopWindowSeconds { coordinator.handle(.countdownTick) }
    }

    var expectedActivePacket: SOSPacket {
        SOSPacket(sosID: Self.sosID, status: .active, timestamp: SOSPacket.timestamp(for: clock.now),
                  originZone: coordinator.zoneID)
    }

    func report(_ packet: SOSPacket, via: ReportPath = .direct, rssi: Int8 = -70) -> PacketReport {
        PacketReport(packet: packet, via: via, rssi: rssi, receivedAt: clock.now)
    }
}

@MainActor
@Suite("AppCoordinator")
struct AppCoordinatorTests {
    // MARK: roles

    @Test("starts as an idle attendee with nothing running")
    func initialState() {
        let f = CoordinatorFixture()
        #expect(f.coordinator.role == .attendee)
        #expect(f.coordinator.sosState == .idle)
        #expect(f.coordinator.incidents.isEmpty)
        #expect(f.coordinator.relayedPackets.isEmpty)
        #expect(f.coordinator.relayOnlyMode == false)
        #expect(f.relay.starts.isEmpty)
        #expect(f.scanner.starts.isEmpty)
    }

    @Test("selecting attendee starts no radio")
    func selectAttendee() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.coordinator.select(role: .attendee)
        #expect(f.coordinator.role == .attendee)
        #expect(f.beacon.startedPackets.isEmpty)
        #expect(f.relay.starts.isEmpty)
        #expect(f.scanner.starts.count == 1)   // only from the earlier medic selection
    }

    @Test("selecting steward starts the relay named after the zone")
    func selectSteward() {
        let f = CoordinatorFixture()
        f.coordinator.select(zone: 3)
        f.coordinator.select(role: .steward)

        #expect(f.coordinator.role == .steward)
        #expect(f.relay.starts.count == 1)
        #expect(f.relay.starts.first?.zone == 3)
        #expect(f.relay.starts.first?.name == "Steward 3")
        #expect(f.scanner.starts.isEmpty)
    }

    @Test("selecting medic starts the scanner hearing everyone, and relays like a steward")
    func selectMedic() {
        let f = CoordinatorFixture()
        f.coordinator.select(zone: 2)
        f.coordinator.select(role: .medic)
        #expect(f.coordinator.role == .medic)
        #expect(f.scanner.starts == [false])
        #expect(f.relay.starts.isEmpty)
        #expect(f.relay.forwardingStarts.count == 1)
        #expect(f.relay.forwardingStarts.first?.zone == 2)
        #expect(f.relay.forwardingStarts.first?.name == "Medic")
    }

    @Test("the medic relays every report its scanner hears, direct or relayed")
    func medicForwardsReports() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        let packet = SOSPacket(sosID: 0x42, status: .active, timestamp: 10, originZone: 1)

        f.scanner.onReport?(f.report(packet))
        f.scanner.onReport?(f.report(packet, via: .relay(stewardName: "Steward 3")))

        #expect(f.relay.forwarded.count == 2)
        #expect(f.relay.forwarded.first?.packet == packet)
        #expect(f.coordinator.incidents.count == 1)
    }

    @Test("selecting steward or attendee does not start medic forwarding")
    func onlyMedicForwards() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .steward)
        f.coordinator.select(role: .attendee)
        #expect(f.relay.forwardingStarts.isEmpty)
    }

    @Test("switching roles stops every radio first")
    func switchingStopsRadios() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .steward)
        let relayStops = f.relay.stopCount, scannerStops = f.scanner.stopCount
        let beaconStops = f.beacon.stopCount, uwbStops = f.uwb.stopCount

        f.coordinator.select(role: .medic)

        #expect(f.relay.stopCount > relayStops)
        #expect(f.scanner.stopCount > scannerStops)
        #expect(f.beacon.stopCount > beaconStops)
        #expect(f.uwb.stopCount > uwbStops)
    }

    @Test("select(zone:) updates the zone used for new SOS packets")
    func selectZone() {
        let f = CoordinatorFixture()
        f.coordinator.select(zone: 4)
        #expect(f.coordinator.zoneID == 4)
    }

    // MARK: phone SOS flow

    @Test("pressing and holding moves the phone through hold and countdown")
    func phoneHoldStates() {
        let f = CoordinatorFixture()
        f.coordinator.handle(.pressBegan)
        #expect(f.coordinator.sosState == .holding(progress: 0))
        f.coordinator.handle(.holdProgress(1))
        #expect(f.coordinator.sosState == .countdown(secondsLeft: 5))
        #expect(f.beacon.startedPackets.isEmpty)
    }

    @Test("the countdown trigger starts the beacon with the right packet")
    func phoneTriggerStartsBeacon() {
        let f = CoordinatorFixture()
        f.coordinator.select(zone: 3)

        f.triggerSOSFromPhone()

        #expect(f.coordinator.sosState == .active(sosID: CoordinatorFixture.sosID))
        #expect(f.beacon.startedPackets == [
            SOSPacket(sosID: CoordinatorFixture.sosID, status: .active, timestamp: 3_600, originZone: 3),
        ])
    }

    @Test("the trigger hands the attendee UWB token to the beacon")
    func phoneTriggerPassesToken() {
        let f = CoordinatorFixture()
        f.triggerSOSFromPhone()
        #expect(f.beacon.attendeeTokens == [CoordinatorFixture.attendeeToken])
    }

    @Test("the trigger syncs the watch with the active ID")
    func phoneTriggerSyncsWatch() {
        let f = CoordinatorFixture()
        f.triggerSOSFromPhone()
        #expect(f.watch.sent == [.sosStateSync(activeID: CoordinatorFixture.sosID)])
    }

    @Test("cancelling in the stop window sends nothing")
    func cancelInStopWindow() {
        let f = CoordinatorFixture()
        f.coordinator.handle(.pressBegan)
        f.coordinator.handle(.holdProgress(1))
        f.coordinator.handle(.countdownTick)
        f.coordinator.handle(.cancelTapped)

        #expect(f.coordinator.sosState == .idle)
        #expect(f.beacon.startedPackets.isEmpty)
        #expect(f.beacon.updatedPackets.isEmpty)
        #expect(f.watch.sent.isEmpty)
        #expect(f.coordinator.showCancelledBanner == false)
    }

    @Test("releasing early sends nothing")
    func releaseEarly() {
        let f = CoordinatorFixture()
        f.coordinator.handle(.pressBegan)
        f.coordinator.handle(.holdProgress(0.5))
        f.coordinator.handle(.pressReleased)
        #expect(f.coordinator.sosState == .idle)
        #expect(f.beacon.startedPackets.isEmpty)
        #expect(f.watch.sent.isEmpty)
    }

    @Test("I'm OK sends the cancelled packet, syncs the watch with nil and shows the banner")
    func imOK() {
        let f = CoordinatorFixture()
        f.triggerSOSFromPhone()
        f.clock.now = f.clock.now.addingTimeInterval(120)

        f.coordinator.handle(.imOKTapped)

        let cancelled = f.expectedActivePacket.cancelled(at: 3_720)
        #expect(f.coordinator.sosState == .idle)
        #expect(f.beacon.updatedPackets == [cancelled])
        #expect(f.watch.sent.last == .sosStateSync(activeID: nil))
        #expect(f.coordinator.showCancelledBanner)
    }

    @Test("clearCancelledBanner hides the banner")
    func clearBanner() {
        let f = CoordinatorFixture()
        f.triggerSOSFromPhone()
        f.coordinator.handle(.imOKTapped)
        f.coordinator.clearCancelledBanner()
        #expect(f.coordinator.showCancelledBanner == false)
    }

    // MARK: watch messages

    @Test("watch sosTriggered activates and starts the beacon without echoing to the watch")
    func watchTriggered() {
        let f = CoordinatorFixture()
        f.coordinator.select(zone: 3)

        f.coordinator.receive(.sosTriggered(sosID: 0x1234))

        #expect(f.coordinator.sosState == .active(sosID: 0x1234))
        #expect(f.beacon.startedPackets == [
            SOSPacket(sosID: 0x1234, status: .active, timestamp: 3_600, originZone: 3),
        ])
        #expect(f.watch.sent.isEmpty)
    }

    @Test("watch sosCancelled cancels the beacon, shows the banner and does not echo")
    func watchCancelled() {
        let f = CoordinatorFixture()
        f.coordinator.receive(.sosTriggered(sosID: 0x1234))
        f.clock.now = f.clock.now.addingTimeInterval(60)

        f.coordinator.receive(.sosCancelled(sosID: 0x1234))

        #expect(f.coordinator.sosState == .idle)
        #expect(f.beacon.updatedPackets.count == 1)
        #expect(f.beacon.updatedPackets.first?.status == .cancelled)
        #expect(f.beacon.updatedPackets.first?.sosID == 0x1234)
        #expect(f.beacon.updatedPackets.first?.timestamp == 3_660)
        #expect(f.coordinator.showCancelledBanner)
        #expect(f.watch.sent.isEmpty)
    }

    @Test("watch saveSong saves the song")
    func watchSaveSong() {
        let f = CoordinatorFixture()
        f.coordinator.receive(.saveSong(songID: 2))
        #expect(f.coordinator.savedSongIDs == [2])
    }

    @Test("watch pollVote records the last vote")
    func watchPollVote() {
        let f = CoordinatorFixture()
        f.coordinator.receive(.pollVote(pollID: 1, option: 1))
        #expect(f.coordinator.lastPollVote?.pollID == 1)
        #expect(f.coordinator.lastPollVote?.option == 1)
    }

    @Test("watch demoReset resets locally without echoing back")
    func watchDemoReset() {
        let f = CoordinatorFixture()
        f.coordinator.receive(.sosTriggered(sosID: 0x1234))

        f.coordinator.receive(.demoReset)

        #expect(f.coordinator.sosState == .idle)
        #expect(f.watch.sent.isEmpty)
    }

    @Test("messages delivered by the watch service reach the coordinator")
    func watchOnMessageIsWired() {
        let f = CoordinatorFixture()
        f.watch.onMessage?(.saveSong(songID: 3))
        #expect(f.coordinator.savedSongIDs == [3])
    }

    // MARK: medic nearby

    @Test("a medic token posts a notification, flags medicIsNearby and tells the watch")
    func medicTokenNotifies() {
        let f = CoordinatorFixture()
        f.triggerSOSFromPhone()

        f.beacon.onMedicToken?(Data([9, 9]))

        #expect(f.notifier.medicNearbyPosts == 1)
        #expect(f.coordinator.medicIsNearby)
        #expect(f.watch.sent.contains(.medicNearby(sosID: CoordinatorFixture.sosID)))
    }

    @Test("opening the notification runs UWB with the stored medic token")
    func attendeeOpensNotification() {
        let f = CoordinatorFixture()
        f.triggerSOSFromPhone()
        let medicToken = Data([9, 9])
        f.beacon.onMedicToken?(medicToken)

        f.coordinator.attendeeOpenedFromNotification()

        #expect(f.uwb.runTokens == [medicToken])
        #expect(f.coordinator.medicIsNearby == false)
    }

    @Test("the attendee ranges without camera assistance: only the medic needs a direction")
    func attendeeRunsWithoutDirection() {
        let f = CoordinatorFixture()
        f.triggerSOSFromPhone()
        f.beacon.onMedicToken?(Data([9, 9]))

        f.coordinator.attendeeOpenedFromNotification()

        #expect(f.uwb.runFindsDirection == [false])
    }

    @Test("with the app on screen, a medic token starts UWB at once, without banner or notification")
    func medicTokenAutoRunsWhenActive() {
        let f = CoordinatorFixture()
        f.appState.isActive = true
        f.triggerSOSFromPhone()
        let medicToken = Data([9, 9])

        f.beacon.onMedicToken?(medicToken)

        #expect(f.uwb.runTokens == [medicToken])
        #expect(f.coordinator.medicIsNearby == false)
        #expect(f.notifier.medicNearbyPosts == 0)
        #expect(f.watch.sent.contains(.medicNearby(sosID: CoordinatorFixture.sosID)))
    }

    @Test("the same medic token written twice doesn't restart UWB; a new one does")
    func medicTokenAutoRunOncePerToken() {
        let f = CoordinatorFixture()
        f.appState.isActive = true
        f.triggerSOSFromPhone()

        f.beacon.onMedicToken?(Data([9, 9]))
        f.beacon.onMedicToken?(Data([9, 9]))
        f.beacon.onMedicToken?(Data([7, 7]))

        #expect(f.uwb.runTokens == [Data([9, 9]), Data([7, 7])])
    }

    @Test("a long SOS whose UWB session was reset serves the new token and ranges again with the medic's")
    func attendeeTokenRefreshAfterReset() {
        let f = CoordinatorFixture()
        f.appState.isActive = true
        f.triggerSOSFromPhone()
        f.beacon.onMedicToken?(Data([9, 9]))
        let newToken = Data([0xEE, 0xFF])

        f.uwb.onLost?()                 // timeout: same session, nothing to do
        f.uwb.token = newToken
        f.uwb.onLost?()                 // invalidated: the next session has a new token

        #expect(f.beacon.attendeeTokens == [CoordinatorFixture.attendeeToken, newToken])
        #expect(f.uwb.runTokens == [Data([9, 9]), Data([9, 9])])
    }

    @Test("a reset UWB session in the background serves the new token; the notification tap ranges again")
    func attendeeTokenRefreshInBackground() {
        let f = CoordinatorFixture()
        f.triggerSOSFromPhone()
        f.beacon.onMedicToken?(Data([9, 9]))
        f.uwb.token = Data([0xEE, 0xFF])

        f.uwb.onLost?()
        #expect(f.beacon.attendeeTokens == [CoordinatorFixture.attendeeToken, Data([0xEE, 0xFF])])
        #expect(f.uwb.runTokens.isEmpty)

        f.coordinator.attendeeOpenedFromNotification()
        #expect(f.uwb.runTokens == [Data([9, 9])])
    }

    @Test("without an SOS on, a lost UWB peer doesn't touch the beacon")
    func noRefreshWithoutSOS() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.coordinator.startFind()
        f.uwb.token = Data([0xEE, 0xFF])

        f.uwb.onLost?()

        #expect(f.beacon.attendeeTokens.isEmpty)
    }

    // MARK: steward / medic

    @Test("steward onRelay upserts relayed packets by sosID")
    func stewardUpserts() {
        let f = CoordinatorFixture()
        let active = SOSPacket(sosID: 1, status: .active, timestamp: 10, originZone: 2, hopCount: 1,
                               finderZone: 2, finderRSSI: -60)
        let other = SOSPacket(sosID: 2, status: .active, timestamp: 11, originZone: 3, hopCount: 1,
                              finderZone: 3, finderRSSI: -65)

        f.relay.onRelay?(active)
        f.relay.onRelay?(other)
        f.relay.onRelay?(active.cancelled(at: 20))

        #expect(f.coordinator.relayedPackets.count == 2)
        #expect(f.coordinator.relayedPackets.first(where: { $0.sosID == 1 })?.status == .cancelled)
        #expect(f.coordinator.relayedPackets.first(where: { $0.sosID == 2 })?.status == .active)
    }

    @Test("medic onReport merges incidents")
    func medicMerges() {
        let f = CoordinatorFixture()
        let packet = SOSPacket(sosID: 5, status: .active, timestamp: 10, originZone: 2)

        f.scanner.onReport?(f.report(packet, rssi: -70))
        f.scanner.onReport?(f.report(packet, rssi: -50))

        #expect(f.coordinator.incidents.count == 1)
        #expect(f.coordinator.incidents.first?.strongestDirectRSSI == -50)

        f.scanner.onReport?(f.report(packet.cancelled(at: 30)))
        #expect(f.coordinator.incidents.first?.isCancelled == true)
    }

    @Test("toggling relay-only restarts the scanner with the new mode")
    func relayOnlyRestarts() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)

        f.coordinator.setRelayOnly(true)

        #expect(f.coordinator.relayOnlyMode == true)
        #expect(f.scanner.starts == [false, true])
        #expect(f.scanner.stopCount >= 1)
    }

    // MARK: find

    @Test("startFind enables find mode and hands the medic token to the scanner")
    func startFind() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)

        f.coordinator.startFind()

        #expect(f.coordinator.isFinding)
        #expect(f.scanner.findCount == 1)
        #expect(f.scanner.medicTokens == [CoordinatorFixture.attendeeToken])
    }

    @Test("scanner RSSI updates proximity through the EMA filter")
    func rssiUpdatesProximity() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.coordinator.startFind()

        f.scanner.onRSSI?(-60)
        #expect(f.coordinator.proximity == .hot)

        f.scanner.onRSSI?(-40)   // 0.3 * -40 + 0.7 * -60 = -54: just past -55, inside the 4 dB margin
        #expect(f.coordinator.proximity == .hot)

        f.scanner.onRSSI?(-30)   // 0.3 * -30 + 0.7 * -54 = -46.8: clearly past it
        #expect(f.coordinator.proximity == .onTop)
    }

    @Test("a weak first RSSI sample is cold")
    func weakRSSIIsCold() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.coordinator.startFind()
        f.scanner.onRSSI?(-92)
        #expect(f.coordinator.proximity == .cold)
    }

    @Test("an attendee token from the scanner starts UWB ranging")
    func attendeeTokenRunsUWB() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.coordinator.startFind()
        let token = Data([7, 7, 7])

        f.scanner.onAttendeeToken?(token)

        #expect(f.uwb.runTokens == [token])
    }

    @Test("the medic ranges with camera assistance, so the arrow can show a direction")
    func medicRunsWithDirection() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.coordinator.startFind()

        f.scanner.onAttendeeToken?(Data([7, 7, 7]))

        #expect(f.uwb.runFindsDirection == [true])
    }

    @Test("becoming the medic asks for the camera up front (direction needs it), the attendee never does")
    func medicPreparesDirection() {
        let f = CoordinatorFixture()
        f.triggerSOSFromPhone()
        #expect(f.uwb.prepareDirectionCount == 0)

        f.coordinator.select(role: .medic)

        #expect(f.uwb.prepareDirectionCount == 1)
    }

    @Test("UWB updates set the reading")
    func uwbUpdates() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.coordinator.startFind()

        f.uwb.onUpdate?(MockRadioData.sampleReading)

        #expect(f.coordinator.uwbReading == MockRadioData.sampleReading)
    }

    @Test("losing the UWB peer clears the reading, so the finder falls back to the radar")
    func uwbLostClearsReading() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.coordinator.startFind()
        f.uwb.onUpdate?(MockRadioData.sampleReading)

        f.uwb.onLost?()

        #expect(f.coordinator.uwbReading == nil)
        #expect(f.coordinator.uwbCoaching == nil)
    }

    @Test("a silent beacon resets the radar to searching, and the next sample starts fresh")
    func signalLostResetsProximity() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.coordinator.startFind()
        f.scanner.onRSSI?(-60)
        #expect(f.coordinator.proximity == .hot)

        f.scanner.onSignalLost?()
        #expect(f.coordinator.proximity == .lost)

        f.scanner.onRSSI?(-92)   // not averaged with the old -60
        #expect(f.coordinator.proximity == .cold)
    }

    @Test("UWB coaching is published, then cleared when Camera Assistance converges")
    func uwbCoaching() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.coordinator.startFind()

        f.uwb.onCoaching?(.sideToSide)
        #expect(f.coordinator.uwbCoaching == .sideToSide)

        f.uwb.onCoaching?(nil)
        #expect(f.coordinator.uwbCoaching == nil)
    }

    @Test("stopFind clears UWB coaching")
    func stopFindClearsCoaching() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.coordinator.startFind()
        f.uwb.onCoaching?(.moreLight)

        f.coordinator.stopFind()

        #expect(f.coordinator.uwbCoaching == nil)
    }

    @Test("stopFind clears find state, stops UWB and resumes normal scanning")
    func stopFind() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.coordinator.startFind()
        f.scanner.onRSSI?(-50)
        f.uwb.onUpdate?(MockRadioData.sampleReading)
        let uwbStops = f.uwb.stopCount

        f.coordinator.stopFind()

        #expect(f.coordinator.isFinding == false)
        #expect(f.coordinator.uwbReading == nil)
        #expect(f.coordinator.proximity == .lost)
        #expect(f.uwb.stopCount > uwbStops)
        #expect(f.scanner.starts.last == false)
        #expect(f.scanner.starts.count == 2)
    }

    @Test("startFind(sosID:) targets that SOS in the scanner")
    func startFindTargetsSOS() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)

        f.coordinator.startFind(sosID: 0xC0FFEE)

        #expect(f.coordinator.isFinding)
        #expect(f.coordinator.findTarget == 0xC0FFEE)
        #expect(f.scanner.findTargets == [0xC0FFEE])
    }

    @Test("startFind without an SOS follows any beacon")
    func startFindAny() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)

        f.coordinator.startFind()

        #expect(f.coordinator.findTarget == nil)
        #expect(f.scanner.findTargets == [nil])
    }

    @Test("switching to another SOS stops UWB and clears the old reading and heat")
    func switchFindTarget() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.coordinator.startFind(sosID: 1)
        f.scanner.onRSSI?(-50)
        f.uwb.onUpdate?(MockRadioData.sampleReading)
        let uwbStops = f.uwb.stopCount

        f.coordinator.startFind(sosID: 2)

        #expect(f.coordinator.isFinding)
        #expect(f.coordinator.findTarget == 2)
        #expect(f.scanner.findTargets == [1, 2])
        #expect(f.coordinator.uwbReading == nil)
        #expect(f.coordinator.proximity == .lost)
        #expect(f.uwb.stopCount > uwbStops)
    }

    @Test("stopFind clears the find target")
    func stopFindClearsTarget() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.coordinator.startFind(sosID: 1)

        f.coordinator.stopFind()

        #expect(f.coordinator.findTarget == nil)
    }

    // MARK: show cues and songs

    @Test("apply(cue:) stores the cue and forwards it to the watch")
    func applyCue() {
        let f = CoordinatorFixture()
        let cue = ShowPackData.cues[1]

        f.coordinator.apply(cue: cue)

        #expect(f.coordinator.currentCue == cue)
        #expect(f.watch.sent == [.showCue(cue)])
    }

    @Test("saveSong dedups and persists in order")
    func saveSongDedups() {
        let f = CoordinatorFixture()
        f.coordinator.saveSong(1)
        f.coordinator.saveSong(1)
        f.coordinator.saveSong(2)

        #expect(f.coordinator.savedSongIDs == [1, 2])
        #expect(f.defaults.array(forKey: AppCoordinator.savedSongsKey) as? [Int] == [1, 2])
    }

    @Test("a new coordinator with the same defaults loads the saved songs")
    func savedSongsReload() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let first = CoordinatorFixture(defaults: defaults)
        first.coordinator.saveSong(3)
        first.coordinator.saveSong(1)

        let second = CoordinatorFixture(defaults: defaults)

        #expect(second.coordinator.savedSongIDs == [3, 1])
    }

    @Test("a fresh defaults suite starts with no saved songs")
    func noSavedSongs() {
        #expect(CoordinatorFixture().coordinator.savedSongIDs.isEmpty)
    }

    // MARK: demo reset

    @Test("demoReset clears everything, stops beacon and UWB and tells the watch")
    func demoReset() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.triggerSOSFromPhone()
        f.beacon.onMedicToken?(Data([1]))
        f.relay.onRelay?(MockRadioData.activePacket)
        f.scanner.onReport?(f.report(MockRadioData.activePacket))
        f.coordinator.startFind()
        f.scanner.onRSSI?(-50)
        f.uwb.onUpdate?(MockRadioData.sampleReading)
        let beaconStops = f.beacon.stopCount, uwbStops = f.uwb.stopCount

        f.coordinator.demoReset()

        #expect(f.coordinator.sosState == .idle)
        #expect(f.coordinator.incidents.isEmpty)
        #expect(f.coordinator.relayedPackets.isEmpty)
        #expect(f.coordinator.uwbReading == nil)
        #expect(f.coordinator.isFinding == false)
        #expect(f.coordinator.findTarget == nil)
        #expect(f.coordinator.proximity == .lost)
        #expect(f.coordinator.medicIsNearby == false)
        #expect(f.coordinator.showCancelledBanner == false)
        #expect(f.beacon.stopCount > beaconStops)
        #expect(f.uwb.stopCount > uwbStops)
        #expect(f.watch.sent.last == .demoReset)
    }
}
