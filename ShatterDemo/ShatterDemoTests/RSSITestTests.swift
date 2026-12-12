import Foundation
import Testing
@testable import ShatterDemo

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

@Suite("RSSILog")
struct RSSILogTests {
    @Test("samples and step marks become CSV rows the laptop analyzer reads")
    func csv() {
        let log = RSSILog()
            .marking(.start, label: "A-3m-p1", at: t0, receiver: "Medic")
            .adding(receiver: "Medic", kind: .raw, rssi: -61, at: t0.addingTimeInterval(0.25))
            .marking(.end, label: "A-3m-p1", at: t0.addingTimeInterval(60), receiver: "Medic")
        #expect(log.csv() == """
        t,receiver,kind,rssi,label
        1800000000.000,Medic,start,,A-3m-p1
        1800000000.250,Medic,raw,-61,
        1800000060.000,Medic,end,,A-3m-p1

        """)
    }

    @Test("raw packets are counted per receiver for the live display")
    func counts() {
        let log = RSSILog()
            .adding(receiver: "Medic", kind: .raw, rssi: -60, at: t0)
            .adding(receiver: "Medic", kind: .raw, rssi: -62, at: t0)
            .adding(receiver: "A1", kind: .smoothed, rssi: -70, at: t0)
        #expect(log.rawCounts == ["Medic": 2])
        #expect(log.lastRSSI == ["Medic": -62, "A1": -70])
    }
}

@Suite("RSSITestPlan")
struct RSSITestPlanTests {
    @Test("every step has a unique label the analyzer groups by (A-, B-, C-, D-, E-)")
    func labels() {
        let labels = RSSITestPlan.standard.map(\.label)
        #expect(Set(labels).count == labels.count)
        #expect(labels.allSatisfy { ["A-", "B-", "C-", "D-", "E-"].contains(String($0.prefix(2))) })
    }

    @Test("the whole plan takes under 20 minutes of measuring")
    func short() {
        #expect(RSSITestPlan.standard.map(\.seconds).reduce(0, +) < 20 * 60)
    }
}

@Suite("RSSITestRunner")
struct RSSITestRunnerTests {
    private let plan = [
        RSSITestStep(label: "A-1", instruction: "one", seconds: 60),
        RSSITestStep(label: "A-2", instruction: "two", seconds: 30),
    ]

    @Test("a step starts only when tapped, then counts down")
    func countdown() {
        let idle = RSSITestRunner(plan: plan)
        #expect(idle.remaining(at: t0) == nil)
        let running = idle.starting(at: t0)
        #expect(running.remaining(at: t0.addingTimeInterval(20)) == 40)
    }

    @Test("when time is up the step is finished and the next one waits for a tap")
    func finishes() {
        let running = RSSITestRunner(plan: plan).starting(at: t0)
        #expect(running.finishedStep(at: t0.addingTimeInterval(59)) == nil)
        #expect(running.finishedStep(at: t0.addingTimeInterval(60))?.label == "A-1")
        let next = running.advanced()
        #expect(next.current?.label == "A-2")
        #expect(next.remaining(at: t0.addingTimeInterval(61)) == nil)
    }

    @Test("after the last step the plan is done")
    func done() {
        let runner = RSSITestRunner(plan: plan).advanced().advanced()
        #expect(runner.current == nil)
        #expect(runner.isDone)
    }

    @Test("skipping and going back move between steps without running them")
    func skipBack() {
        let runner = RSSITestRunner(plan: plan).advanced()
        #expect(runner.current?.label == "A-2")
        #expect(runner.goingBack().current?.label == "A-1")
        #expect(RSSITestRunner(plan: plan).goingBack().current?.label == "A-1")
    }
}

@MainActor
@Suite("Coordinator RSSI recording")
struct CoordinatorRSSIRecordingTests {
    @Test("while recording, the Medic logs every attendee advert raw and every anchor record smoothed")
    func medic() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.coordinator.rssiRecorder.start()
        f.scanner.onOriginRSSI?(-58)
        f.nodes.onRecord?(ObservationRecord(sosID: 0, listenerKind: .anchor, listenerID: 2, rssi: -66, rssiSpread: 2, sampleCount: 9, ageDeciseconds: 0))
        #expect(f.coordinator.rssiRecorder.log.lastRSSI == ["Medic": -58, "A2": -66])
    }

    @Test("a steward logs its own raw readings under its zone")
    func steward() {
        let f = CoordinatorFixture()
        f.coordinator.select(zone: 3)
        f.coordinator.select(role: .steward)
        f.coordinator.rssiRecorder.start()
        f.relay.onOriginRSSI?(-71)
        #expect(f.coordinator.rssiRecorder.log.lastRSSI == ["Steward-3": -71])
    }

    @Test("nothing is logged unless recording")
    func off() {
        let f = CoordinatorFixture()
        f.coordinator.select(role: .medic)
        f.scanner.onOriginRSSI?(-58)
        #expect(f.coordinator.rssiRecorder.log.rawCounts.isEmpty)
    }
}
